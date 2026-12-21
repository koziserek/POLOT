//! Flies the quad with real Betaflight firmware loaded into this process.
//!
//! The firmware is built as a shared library (`scripts/build-betaflight.sh`)
//! whose clock only advances when we say so. Every sim step hands it the
//! sensor readings, lets it run for exactly one step of its own time, and
//! takes the motor outputs it produced: sensors in, motors out, within the
//! same step, with no sockets, no scheduling jitter and identical results on
//! every run.
//!
//! Compared with [`crate::BetaflightSitl`] (the firmware as a separate
//! process) this removes a step of delay. The price is the small patch to
//! Betaflight's simulator platform file kept in `patches/`.

use std::ffi::{c_char, c_int, CString};
use std::fs;
use std::io::{self, ErrorKind};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};

use polot_core::glam::Vec3;
use polot_core::{
    FcInput, FcStatus, FlightController, Outputs, ACCEL_SHAKE_COS, ACCEL_SHAKE_SIN, GYRO_SHAKE_COS, GYRO_SHAKE_SIN,
    MAX_ROTORS,
};
use libloading::Library;

use crate::betaflight::{needs_provision, provision, rc_channels, state_packet, MspWatch, NavFeed, DEFAULT_CLI};

const BFSIM_OK: c_int = 0;
const BFSIM_REBOOT: c_int = 1;

/// New RC frame every other 1 kHz step, the rate of a fast ExpressLRS link.
const RC_EVERY_N_STEPS: u64 = 2;

/// The firmware keeps its state in globals, so one copy of the library can
/// only be one flight controller. We allow a single one at a time (it also
/// owns the configurator's TCP port).
static IN_USE: AtomicBool = AtomicBool::new(false);
static BOOT_COUNT: AtomicU32 = AtomicU32::new(0);

pub struct BetaflightInProcessConfig {
    /// `libbetaflight_inprocess.so` from `scripts/build-betaflight.sh`.
    pub library: PathBuf,
    /// The stock SITL executable; only used on first run, to turn our default
    /// settings into the firmware's saved configuration.
    pub sitl_binary: PathBuf,
    /// Where the firmware keeps `eeprom.bin`. Shared with [`crate::BetaflightSitl`].
    pub workdir: PathBuf,
}

type InitFn = unsafe extern "C" fn(*const c_char) -> c_int;
type StepFn = unsafe extern "C" fn(*const f64, *const u16, u32, *mut f32) -> c_int;
type ShutdownFn = unsafe extern "C" fn();
type SetEscsFn = unsafe extern "C" fn(*const f32);
type ConfigureFn = unsafe extern "C" fn(*const c_char, *const c_char) -> c_int;

/// The settings this library made itself (`bfsimConfigure`): ours, so
/// marked, with the library's fingerprint. Settings made by the stock SITL,
/// or by another build of the library, may lack some of this one's
/// settings groups, and it would throw them all away for defaults: they are
/// made again (over what is saved, which stays where it can).
fn own_defaults(library: &[u8]) -> String {
    // FNV-1a over the library.
    let fingerprint = library.iter().fold(0xcbf2_9ce4_8422_2325u64, |h, &b| (h ^ b as u64).wrapping_mul(0x100_0000_01b3));
    DEFAULT_CLI.join("\n") + &format!("\n# made by the in-process library {fingerprint:016x}\n")
}

/// Make the settings with the library itself, if it can (`bfsimConfigure`);
/// false if it is an older one, which takes the stock SITL's.
fn configure(config: &BetaflightInProcessConfig) -> io::Result<bool> {
    let cli = config.workdir.join("polot-defaults.cli");
    let applied = fs::read_to_string(&cli).unwrap_or_default();
    let ours = own_defaults(&fs::read(&config.library)?);
    if applied == ours && config.workdir.join("eeprom.bin").exists() {
        return Ok(true);
    }
    let copy = config.workdir.join(format!(".firmware-config-{}.so", std::process::id()));
    fs::copy(&config.library, &copy)?;
    // SAFETY: the library is our own build of Betaflight; its only load-time
    // code is ordinary C static initialisation.
    let library = unsafe { Library::new(&copy) };
    let _ = fs::remove_file(&copy);
    let library = library.map_err(io::Error::other)?;
    // SAFETY: the symbol types match their definitions in sitl.c.
    let (configure, shutdown) = unsafe {
        match (library.get::<ConfigureFn>(b"bfsimConfigure\0"), library.get::<ShutdownFn>(b"bfsimShutdown\0")) {
            (Ok(c), Ok(s)) => (*c, *s),
            _ => return Ok(false),
        }
    };
    fs::write(&cli, DEFAULT_CLI.join("\n") + "\n")?;
    let path = |p: PathBuf| {
        CString::new(p.to_string_lossy().as_bytes())
            .map_err(|_| io::Error::new(ErrorKind::InvalidInput, "work directory path contains NUL"))
    };
    let eeprom = path(config.workdir.join("eeprom.bin"))?;
    let cli_path = path(cli.clone())?;
    // SAFETY: valid NUL-terminated strings for the call; then the helper
    // thread is stopped before the library is unloaded.
    let status = unsafe {
        let status = configure(eeprom.as_ptr(), cli_path.as_ptr());
        shutdown();
        status
    };
    drop(library);
    if status != BFSIM_OK || !config.workdir.join("eeprom.bin").exists() {
        return Err(io::Error::other(format!("Betaflight could not write its settings (status {status})")));
    }
    fs::write(&cli, ours)?;
    Ok(true)
}
type SetBatteryFn = unsafe extern "C" fn(f32, f32);

/// Gyro samples a sim step is cut into for a library that has the host's
/// ESCs (`bfsimSetEscs`): its virtual gyro then runs at 8 kHz, as a real
/// one does.
const SUBSTEPS: u32 = 8;
/// A change of body rates beyond this (rad/s/s) is a knock or a reset, not
/// carried on across the sub-steps.
const MAX_RATE_CHANGE: f32 = 1000.0;

/// One booted copy of the firmware.
struct Firmware {
    step: StepFn,
    shutdown: ShutdownFn,
    /// The host's ESCs and battery, in a library built with them (which
    /// also samples its gyro at 8 kHz); `None` in an older one.
    escs: Option<(SetEscsFn, SetBatteryFn)>,
    /// Keeps the code mapped for as long as the function pointers are used.
    _library: Library,
}

impl Firmware {
    fn boot(config: &BetaflightInProcessConfig) -> io::Result<Self> {
        // Loading the same file twice gives the same, already-used globals.
        // A reboot needs pristine ones, so every boot loads its own copy.
        let n = BOOT_COUNT.fetch_add(1, Ordering::Relaxed);
        let copy = config
            .workdir
            .join(format!(".firmware-{}-{n}.so", std::process::id()));
        fs::copy(&config.library, &copy)?;
        // SAFETY: the library is our own build of Betaflight; its only load-time
        // code is ordinary C static initialisation.
        let library = unsafe { Library::new(&copy) };
        // Once mapped, the file itself is no longer needed.
        let _ = fs::remove_file(&copy);
        let library = library.map_err(io::Error::other)?;

        // SAFETY: the symbol types match the definitions in the patch
        // (`bfsimInit`, `bfsimStep`, `bfsimShutdown` in sitl.c).
        let (init, step, shutdown) = unsafe {
            (
                *library
                    .get::<InitFn>(b"bfsimInit\0")
                    .map_err(io::Error::other)?,
                *library
                    .get::<StepFn>(b"bfsimStep\0")
                    .map_err(io::Error::other)?,
                *library
                    .get::<ShutdownFn>(b"bfsimShutdown\0")
                    .map_err(io::Error::other)?,
            )
        };

        // SAFETY: as above (`bfsimSetEscs`, `bfsimSetBattery`).
        let escs = unsafe {
            match (library.get::<SetEscsFn>(b"bfsimSetEscs\0"), library.get::<SetBatteryFn>(b"bfsimSetBattery\0")) {
                (Ok(escs), Ok(battery)) => Some((*escs, *battery)),
                _ => None,
            }
        };

        let eeprom = config.workdir.join("eeprom.bin");
        let eeprom = CString::new(eeprom.to_string_lossy().as_bytes()).map_err(|_| {
            io::Error::new(ErrorKind::InvalidInput, "work directory path contains NUL")
        })?;
        // SAFETY: `eeprom` is a valid NUL-terminated string for the call.
        let status = unsafe { init(eeprom.as_ptr()) };
        if status != BFSIM_OK {
            return Err(io::Error::other(format!(
                "Betaflight failed to boot (status {status})"
            )));
        }
        Ok(Self {
            step,
            shutdown,
            escs,
            _library: library,
        })
    }
}

impl Drop for Firmware {
    fn drop(&mut self) {
        // SAFETY: stops the firmware's helper thread, after which nothing is
        // executing library code and it may be unloaded.
        unsafe { (self.shutdown)() }
    }
}

pub struct BetaflightInProcess {
    config: BetaflightInProcessConfig,
    /// `None` once the firmware has died and could not be restarted.
    firmware: Option<Firmware>,
    time: f64,
    steps: u64,
    /// Asks the firmware over MSP whether it has armed.
    msp: MspWatch,
    /// Makes the gyro and accelerometer samples between the sim's steps.
    sampler: SubSampler,
    /// The GPS and the barometer.
    nav: NavFeed,
}

impl BetaflightInProcess {
    pub fn launch(config: BetaflightInProcessConfig) -> io::Result<Self> {
        if !config.library.is_file() {
            return Err(io::Error::new(
                ErrorKind::NotFound,
                format!(
                    "Betaflight library not found at {}",
                    config.library.display()
                ),
            ));
        }
        if IN_USE.swap(true, Ordering::SeqCst) {
            return Err(io::Error::other(
                "an in-process Betaflight is already running",
            ));
        }
        let boot = || {
            fs::create_dir_all(&config.workdir)?;
            // Its settings made by itself, or else (an older library) by
            // the stock SITL.
            if !configure(&config)? && needs_provision(&config.workdir) {
                provision(&config.sitl_binary, &config.workdir)?;
            }
            Firmware::boot(&config)
        };
        match boot() {
            Ok(firmware) => Ok(Self {
                config,
                firmware: Some(firmware),
                time: 0.0,
                steps: 0,
                msp: MspWatch::spawn(),
                sampler: SubSampler::default(),
                nav: NavFeed::default(),
            }),
            Err(e) => {
                IN_USE.store(false, Ordering::SeqCst);
                Err(e)
            }
        }
    }
}

impl FlightController for BetaflightInProcess {
    fn step(&mut self, input: &FcInput) -> Outputs {
        let Some(firmware) = &self.firmware else {
            return Outputs::OFF;
        };
        self.time += input.dt as f64;
        self.steps += 1;

        let mut state = state_packet(input, self.time);
        self.nav.fill(&mut state, input);
        let rc = rc_channels(input);
        let rc_ptr = if self.steps.is_multiple_of(RC_EVERY_N_STEPS) {
            rc.as_ptr()
        } else {
            std::ptr::null()
        };
        let step_us = (input.dt * 1e6).round() as u32;
        let mut motors = [0.0f32; 4];
        let status = match firmware.escs {
            Some((set_escs, set_battery)) => {
                let rpm: [f32; 4] = std::array::from_fn(|i| input.state.rotor_speed[i] * 60.0 / std::f32::consts::TAU);
                // SAFETY: four floats, as the firmware expects.
                unsafe {
                    set_escs(rpm.as_ptr());
                    set_battery(input.state.battery_voltage, input.state.battery_current);
                }
                // Eight gyro samples in the step, each made at its moment.
                let samples = self.sampler.samples(input, SUBSTEPS);
                let mut status = BFSIM_OK;
                let sub_us = step_us / SUBSTEPS;
                for (k, (gyro, accel)) in samples.iter().enumerate() {
                    let mut packet = state;
                    packet[0] = self.time - input.dt as f64 + (k as f64 + 1.0) * input.dt as f64 / SUBSTEPS as f64;
                    // As `state_packet` lays them out: forward, right, down.
                    packet[1..4].copy_from_slice(&[-gyro.z as f64, gyro.x as f64, -gyro.y as f64]);
                    packet[4..7].copy_from_slice(&[-accel.z as f64, accel.x as f64, -accel.y as f64]);
                    let rc = if k == 0 { rc_ptr } else { std::ptr::null() };
                    let us = if k as u32 + 1 == SUBSTEPS { step_us - sub_us * (SUBSTEPS - 1) } else { sub_us };
                    // SAFETY: the pointers are to live arrays of the sizes the
                    // firmware expects (18 doubles, 16 channels, 4 floats); RC
                    // may be null.
                    status = unsafe { (firmware.step)(packet.as_ptr(), rc, us, motors.as_mut_ptr()) };
                    if status != BFSIM_OK {
                        break;
                    }
                }
                status
            }
            // An older library: one sample a step.
            // SAFETY: as above.
            None => unsafe { (firmware.step)(state.as_ptr(), rc_ptr, step_us, motors.as_mut_ptr()) },
        };
        // It has taken the packet, at home if it was the first.
        self.nav.heard();
        if status == BFSIM_OK {
            let mut out = [0.0; MAX_ROTORS];
            for (out, m) in out.iter_mut().zip(motors) {
                *out = m.clamp(0.0, 1.0);
            }
            return out.into();
        }

        // The firmware stopped. A reboot is routine (it follows every "save"
        // in the configurator): start a fresh copy, which re-reads its settings.
        self.firmware = None;
        if status == BFSIM_REBOOT {
            match Firmware::boot(&self.config) {
                Ok(firmware) => self.firmware = Some(firmware),
                Err(e) => eprintln!("polot: Betaflight did not come back after reboot: {e}"),
            }
        } else {
            eprintln!("polot: Betaflight stopped with a fatal error (status {status})");
        }
        Outputs::OFF
    }

    fn reset(&mut self) {
        // Firmware state survives a respawn, as it would if you carried the
        // quad back to the start. It is disarmed by the arm switch going low.
        // The jump in the rates is not carried on.
        self.sampler.last_rates = None;
    }

    fn name(&self) -> &str {
        "Betaflight (in-process)"
    }

    fn status(&self) -> FcStatus {
        if self.firmware.is_none() {
            return FcStatus { armed: Some(false), message: "the firmware has stopped".into(), ..FcStatus::default() };
        }
        self.msp.status()
    }
}

/// Makes gyro and accelerometer samples at a finer rate than the sim's
/// steps, as a real gyro gives them: the true rates carried on by their rate
/// of change, each rotor's vibration at the moment of the sample (at its
/// true frequency, which a 1 kHz sample could not show), and white noise of
/// the same strength per hertz as the sim's own sensors.
#[derive(Default)]
pub(crate) struct SubSampler {
    rotor_angle: [f32; MAX_ROTORS],
    pub(crate) last_rates: Option<Vec3>,
    rng: u64,
}

impl SubSampler {
    /// `count` samples (gyro, rad/s; accelerometer, m/s²) evenly through
    /// the step, the last at its end.
    pub(crate) fn samples(&mut self, input: &FcInput, count: u32) -> Vec<(Vec3, Vec3)> {
        let state = input.state;
        let dt = input.dt;
        let rates = state.angular_velocity;
        let change = match self.last_rates {
            Some(last) if dt > 0.0 => {
                let c = (rates - last) / dt;
                if c.length() > MAX_RATE_CHANGE { Vec3::ZERO } else { c }
            }
            _ => Vec3::ZERO,
        };
        self.last_rates = Some(rates);
        let noise = input.noise;
        let sub = dt / count as f32;
        // The same noise per root hertz at the finer rate.
        let scale = if sub > 0.0 { (dt / sub).sqrt() } else { 1.0 };
        (1..=count)
            .map(|k| {
                let (mut cos, mut sin) = (0.0, 0.0);
                for (angle, w) in self.rotor_angle.iter_mut().zip(state.rotor_speed) {
                    *angle = (*angle + w * sub) % std::f32::consts::TAU;
                    let strength = (w / input.vibration_reference.max(1.0)).powi(2);
                    cos += strength * angle.cos();
                    sin += strength * angle.sin();
                }
                // Back from the step's end to this sample's moment.
                let before = dt - k as f32 * sub;
                let gyro = rates - change * before
                    + noise.gyro_vibration * (cos * GYRO_SHAKE_COS + sin * GYRO_SHAKE_SIN)
                    + noise.gyro_noise * scale * self.normal3();
                let accel = state.accel_body
                    + noise.accel_vibration * (cos * ACCEL_SHAKE_COS + sin * ACCEL_SHAKE_SIN)
                    + noise.accel_noise * scale * self.normal3();
                (gyro, accel)
            })
            .collect()
    }

    fn uniform(&mut self) -> f32 {
        if self.rng == 0 {
            self.rng = 0x9E37_79B9_7F4A_7C15;
        }
        self.rng ^= self.rng >> 12;
        self.rng ^= self.rng << 25;
        self.rng ^= self.rng >> 27;
        ((self.rng.wrapping_mul(0x2545_F491_4F6C_DD1D) >> 40) as f32) / (1u64 << 24) as f32
    }

    fn normal3(&mut self) -> Vec3 {
        let mut n = || (0..12).map(|_| self.uniform()).sum::<f32>() - 6.0;
        Vec3::new(n(), n(), n())
    }
}

impl Drop for BetaflightInProcess {
    fn drop(&mut self) {
        self.firmware = None;
        IN_USE.store(false, Ordering::SeqCst);
    }
}
