//! Flies the quad with real Betaflight firmware, running as its SITL
//! (software-in-the-loop) build in a child process.
//!
//! Each sim step sends Betaflight the sensor readings over UDP and applies
//! the motor outputs it has sent back, so the firmware's own gyro filtering,
//! PID loop, rates and mixer are in the loop as on a real flight controller.
//!
//! The firmware runs its 1 kHz loop on its own clock, at an arbitrary phase
//! to ours, and answers each sensor packet 0..1 ms later. A step uses what
//! arrived since the previous one, so the sensor-to-motor delay is one step
//! (1 ms).
//!
//! The two clocks drift, a millisecond in some 15 to 20 s, and so the
//! answers' arrival creeps across our step boundary. Left alone, the
//! crossing takes a couple of seconds in which the answer comes now just
//! before a step, now just after: a third of the steps then fly on outputs a
//! step old and the next get two answers at once, which is felt as a rough
//! patch every quarter of a minute. So a step that finds no answer waits
//! for it, up to `WAIT_FOR_ANSWER`: through the crossing the answer is
//! always the fresh one, the wait growing from nothing to the limit, and
//! then a single step goes without. The sim is never stalled by a firmware
//! that has stopped answering for longer than that.
//!
//! Whether the firmware has armed, and if not why not, is asked over MSP on
//! its second serial port (TCP 5762, see [`MspWatch`]); the first is left to
//! Betaflight Configurator.
//!
//! Wire format and conventions follow `src/platform/SIMULATOR/sitl.c` and
//! `src/test/sitl/sitl_harness.py` in the Betaflight tree (default build,
//! i.e. the "Gazebo bridge" conventions).

use std::fs::{self, File};
use std::io::{self, ErrorKind, Read, Write};
use std::net::{TcpStream, UdpSocket};
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread::JoinHandle;
use std::time::{Duration, Instant};

use polot_core::glam::{Mat3, Quat, Vec3};
use polot_core::{
    FcInput, FcLinkStats, FcStatus, FlightController, FlightMode, Outputs, PerRotor, MAX_ROTORS,
};

const PORT_MOTORS: u16 = 9002; // SITL -> us
const PORT_STATE: u16 = 9003; // us -> SITL
const PORT_RC: u16 = 9004; // us -> SITL

/// How long a step waits for the firmware's answer when none has come.
/// Half a step: the rest is left for the step's own work and its wake-up.
const WAIT_FOR_ANSWER: Duration = Duration::from_micros(500);

/// With no answer for this long the firmware is taken to have hung or
/// ended, and the motors stop (as with a board, `betaflight_hitl`).
const QUIET: Duration = Duration::from_millis(100);

/// RC frames per second sent to the firmware: every other 1 kHz step, the
/// rate of a fast ExpressLRS link.
const RC_EVERY_N_STEPS: u64 = 2;

/// Settings applied on first run, when the firmware has no saved config yet.
/// Afterwards the config lives in `eeprom.bin` in the work directory and can
/// be edited with Betaflight Configurator (TCP 127.0.0.1:5761).
pub(crate) const DEFAULT_CLI: &[&str] = &[
    // Arm on AUX1 high.
    "aux 0 0 0 1700 2100 0 0",
    // AUX2: angle in its middle, horizon high, acro low (the '/' key).
    "aux 1 1 1 1300 1700 0 0",
    "aux 2 2 1 1700 2100 0 0",
    // The virtual accelerometer is ideal: mark it calibrated so arming isn't blocked.
    "set acc_calibration = 0,0,0,1",
    // Allow arming at any attitude (after a crash, say).
    "set small_angle = 180",
    // MSP on the second serial port too (TCP 5762), for the sim to ask
    // whether it has armed while the configurator has the first (`serial`,
    // which did this up to 4.5, is going: ports are set by function now).
    "set msp_2_uart = UART2",
    // The sim's GPS (Betaflight's virtual one, fed in the state packet, see
    // `NavFeed`): altitude and position hold, GPS rescue, the home arrow.
    "feature GPS",
];

pub struct BetaflightConfig {
    /// The SITL executable built from the Betaflight tree (`make TARGET=SITL`).
    pub binary: PathBuf,
    /// Where the firmware keeps `eeprom.bin` and where its log is written.
    pub workdir: PathBuf,
}

pub struct BetaflightSitl {
    child: Child,
    state_tx: UdpSocket,
    rc_tx: UdpSocket,
    motors_rx: UdpSocket,
    /// Last motor signals received, 0..1.
    motors: PerRotor,
    /// Our own clock for packet timestamps: the firmware rejects time going
    /// backwards, which sim time does on every reset.
    time: f64,
    steps: u64,
    link: FcLinkStats,
    msp: MspWatch,
    /// What was last sent, for standing still while the sim is paused.
    last_state: Option<[f64; 18]>,
    last_rc: Option<[u16; 16]>,
    last_rotation: Quat,
    /// The GPS and the barometer.
    nav: NavFeed,
    /// When the firmware last answered.
    last_answer: Instant,
    /// How its process ended, once it has.
    ended: Option<String>,
}

impl BetaflightSitl {
    pub fn launch(config: &BetaflightConfig) -> io::Result<Self> {
        if !config.binary.is_file() {
            return Err(io::Error::new(
                ErrorKind::NotFound,
                format!(
                    "Betaflight SITL binary not found at {}",
                    config.binary.display()
                ),
            ));
        }
        fs::create_dir_all(&config.workdir)?;
        // On first run, and again when our settings have grown since the
        // config was made: they are laid over what is saved, so the pilot's
        // own changes stay.
        if needs_provision(&config.workdir) {
            provision(&config.binary, &config.workdir)?;
        }

        // Bind before starting the firmware so no motor packet is missed, and
        // so a second instance fails here rather than fighting over ports.
        let motors_rx = UdpSocket::bind(("127.0.0.1", PORT_MOTORS))?;
        motors_rx.set_nonblocking(true)?;
        let state_tx = UdpSocket::bind("127.0.0.1:0")?;
        state_tx.connect(("127.0.0.1", PORT_STATE))?;
        let rc_tx = UdpSocket::bind("127.0.0.1:0")?;
        rc_tx.connect(("127.0.0.1", PORT_RC))?;

        let log = File::create(config.workdir.join("sitl.log"))?;
        let mut command = Command::new(&config.binary);
        command
            .current_dir(&config.workdir)
            .stdin(Stdio::null())
            .stdout(log.try_clone()?)
            .stderr(log);
        die_with_parent(&mut command);
        let mut child = command.spawn()?;
        wait_until_booted(&mut child, &config.workdir.join("sitl.log"))?;
        // Its threads exist now: let none of them be kept waiting for a CPU.
        crate::sched::make_process_responsive(child.id());

        Ok(Self {
            child,
            state_tx,
            rc_tx,
            motors_rx,
            motors: [0.0; MAX_ROTORS],
            time: 0.0,
            steps: 0,
            link: FcLinkStats::default(),
            msp: MspWatch::spawn(),
            last_state: None,
            last_rc: None,
            last_rotation: Quat::IDENTITY,
            nav: NavFeed::default(),
            last_answer: Instant::now(),
            ended: None,
        })
    }

    fn send_rc(&mut self, channels: [u16; 16]) {
        let mut packet = [0u8; 8 + 16 * 2];
        packet[..8].copy_from_slice(&self.time.to_le_bytes());
        for (chunk, ch) in packet[8..].chunks_exact_mut(2).zip(channels) {
            chunk.copy_from_slice(&ch.to_le_bytes());
        }
        let _ = self.rc_tx.send(&packet);
        self.last_rc = Some(channels);
    }

    fn send_state(&mut self, state: [f64; 18]) {
        let mut packet = [0u8; 18 * 8];
        for (chunk, f) in packet.chunks_exact_mut(8).zip(state) {
            chunk.copy_from_slice(&f.to_le_bytes());
        }
        let _ = self.state_tx.send(&packet);
        self.last_state = Some(state);
    }

    /// Take the motor packets that have arrived, or failing any the one that
    /// arrives within `WAIT_FOR_ANSWER`; true if there was one.
    fn await_motors(&mut self) -> bool {
        if self.receive_motors() {
            return true;
        }
        // Sleep on the socket rather than spin: the loop's thread is woken
        // promptly when the packet lands. `ppoll`, because its timeout is
        // kept to the microsecond; a socket's own read timeout is rounded up
        // to the kernel's tick and stalled the loop for 10 to 20 ms.
        wait_readable(&self.motors_rx, WAIT_FOR_ANSWER) && self.receive_motors()
    }

    fn take_motors(&mut self, packet: &[u8]) -> bool {
        if packet.len() < 16 {
            return false;
        }
        for (m, chunk) in self.motors.iter_mut().zip(packet[..16].chunks_exact(4)) {
            *m = f32::from_le_bytes(chunk.try_into().unwrap()).clamp(0.0, 1.0);
        }
        // It answers each state packet it takes.
        self.nav.heard();
        true
    }

    /// Take every motor packet that has arrived; true if there was one.
    fn receive_motors(&mut self) -> bool {
        let mut got = false;
        let mut buf = [0u8; 64];
        while let Ok(n) = self.motors_rx.recv(&mut buf) {
            got |= self.take_motors(&buf[..n]);
        }
        if got {
            self.last_answer = Instant::now();
        }
        got
    }

    /// A firmware that has gone quiet flies no more: its last outputs
    /// would otherwise be flown on for ever. Its process may have ended.
    fn stop_if_quiet(&mut self) {
        if self.last_answer.elapsed() <= QUIET {
            return;
        }
        self.motors = [0.0; MAX_ROTORS];
        if self.ended.is_none() {
            if let Ok(Some(status)) = self.child.try_wait() {
                self.ended = Some(status.to_string());
            }
        }
    }
}

impl FlightController for BetaflightSitl {
    fn step(&mut self, input: &FcInput) -> Outputs {
        self.time += input.dt as f64;
        self.steps += 1;

        // The firmware answers every state packet with one motor packet, so
        // by now the answer to the previous step's packet should be here.
        self.link.steps += 1;
        if !self.await_motors() {
            self.link.missed += 1;
        }
        self.stop_if_quiet();
        if self.steps.is_multiple_of(RC_EVERY_N_STEPS) {
            self.send_rc(rc_channels(input));
        }
        let mut state = state_packet(input, self.time);
        self.nav.fill(&mut state, input);
        self.send_state(state);
        self.last_rotation = input.state.rotation;

        self.motors.into()
    }

    /// Paused: the firmware runs on its own clock, so it is kept fed with a
    /// craft that stands still (no rates; gravity, along its attitude, for
    /// the accelerometer) and centred sticks (arming, throttle and mode as
    /// they were), so that nothing builds up in it meanwhile and the flight
    /// goes on when the sim does.
    fn hold(&mut self) {
        let (Some(state), Some(rc)) = (self.last_state, self.last_rc) else { return };
        self.time += 0.001;
        self.steps += 1;
        self.receive_motors();
        if self.steps.is_multiple_of(RC_EVERY_N_STEPS) {
            let mut centred = rc;
            centred[0] = 1500;
            centred[1] = 1500;
            centred[3] = 1500;
            self.send_rc(centred);
        }
        self.send_state(standing_still(state, self.time, self.last_rotation));
    }

    fn reset(&mut self) {
        // Firmware state survives a respawn, as it would if you carried the
        // quad back to the start. It is disarmed by the arm switch going low.
    }

    /// Betaflight flies nothing by itself: watched only, it is helped to hover.
    fn takes_orders_from_elsewhere(&self) -> bool {
        false
    }

    fn name(&self) -> &str {
        "Betaflight SITL"
    }

    fn take_link_stats(&mut self) -> Option<FcLinkStats> {
        Some(std::mem::take(&mut self.link))
    }

    fn status(&self) -> FcStatus {
        let mut status = self.msp.status();
        if let Some(how) = &self.ended {
            status.armed = Some(false);
            status.message = format!("the firmware has stopped ({how})");
        } else if self.last_answer.elapsed() > QUIET {
            status.message = "the firmware does not answer".to_owned();
        }
        status
    }
}

impl Drop for BetaflightSitl {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

/// RC channels in microseconds (1000..2000), in Betaflight's default channel
/// order: roll, pitch, throttle, yaw, then AUX1 (arm), AUX2 (the flight
/// mode) and unused AUX channels.
pub(crate) fn rc_channels(input: &FcInput) -> [u16; 16] {
    let c = input.controls;
    let stick = |v: f32| (1500.0 + 500.0 * v.clamp(-1.0, 1.0)).round() as u16;
    let mut channels = [1500u16; 16];
    channels[0] = stick(c.roll);
    channels[1] = stick(c.pitch);
    channels[2] = (1000.0 + 1000.0 * c.throttle.clamp(0.0, 1.0)).round() as u16;
    channels[3] = stick(c.yaw);
    channels[4] = if c.armed { 2000 } else { 1000 };
    channels[5] = match c.mode {
        FlightMode::Acro => 1000,
        // Watched only, it holds itself level; the sim holds its height.
        FlightMode::Angle | FlightMode::ViewOnly => 1500,
        FlightMode::Horizon => 2000,
    };
    channels
}

/// A state packet of the same craft standing still at `time`: no rates, and
/// for the accelerometer gravity alone, along its attitude (`rotation`,
/// body to world, the sim's axes).
pub(crate) fn standing_still(mut packet: [f64; 18], time: f64, rotation: Quat) -> [f64; 18] {
    packet[0] = time;
    packet[1..4].fill(0.0);
    // Specific force at rest: the world's up, 1 g, in the body's axes; then
    // as `state_packet` gives the accelerometer.
    let a = rotation.inverse() * Vec3::new(0.0, 9.80665, 0.0);
    packet[4] = -a.z as f64;
    packet[5] = a.x as f64;
    packet[6] = -a.y as f64;
    // Not moving either.
    packet[11..14].fill(0.0);
    packet
}

/// The firmware's `fdm_packet`: 18 doubles of simulated sensor data.
pub(crate) fn state_packet(input: &FcInput, time: f64) -> [f64; 18] {
    let s = input.state;
    let (w, a) = (input.imu.gyro, input.imu.accel);
    let q = attitude_for_sitl(s.rotation);
    [
        time,
        // Gyro in a forward-right-down frame: roll right, pitch nose-up and
        // yaw clockwise (seen from above) are positive.
        -w.z as f64,
        w.x as f64,
        -w.y as f64,
        // Accelerometer (specific force) as forward, right, down.
        -a.z as f64,
        a.x as f64,
        -a.y as f64,
        q[0],
        q[1],
        q[2],
        q[3],
        // Velocity east, north, up.
        s.velocity.x as f64,
        -s.velocity.z as f64,
        s.velocity.y as f64,
        // Longitude and latitude: out of range tells the virtual GPS it has
        // no fix (`NavFeed` puts a place on the globe here). Then altitude,
        // which also drives the barometer.
        999.0,
        999.0,
        s.position.y as f64,
        101_325.0,
    ]
}

/// How unsteady the barometer reads, metres of height: as PX4's
/// (`px4::BARO_NOISE_M`), a real one is never still.
pub(crate) const BARO_NOISE_M: f64 = 0.06;

/// The GPS and the barometer, for Betaflight's virtual ones (the SITL's and
/// the in-process library's): lays them into a state packet.
///
/// - **Position:** the GPS's report (`FcInput::gps`, ideal or realistic) as
///   longitude, latitude, with no fix out of range so that Betaflight's GPS
///   goes stale as a real one would.
/// - **Velocity:** the GPS's, east, north, up.
/// - **Altitude:** above sea level (`frames::HOME_ALTITUDE` at the map's
///   origin), the barometer's: the true height with its noise. Betaflight
///   makes the pressure from it, and the GPS's altitude is the same.
///
/// The firmware's default build (the "Gazebo bridge" one) mirrors the GPS's
/// position about the first one it is ever sent, which Gazebo needs and we
/// don't: so until the firmware has answered a few (`heard`), so surely
/// has taken one (it answers the first, and any after half a second's
/// silence, without taking it), the packets are sent at home (the map's origin), and the rest
/// mirrored about it, which Betaflight mirrors back. Whichever feed came
/// first, home is where it mirrors about, also in a library that stays
/// loaded from one flight to the next.
#[derive(Clone, Debug)]
pub(crate) struct NavFeed {
    /// Answers heard, up to `NavFeed::HOME_UNTIL`.
    answers: u8,
    noise: u64,
}

impl Default for NavFeed {
    fn default() -> Self {
        Self { answers: 0, noise: 0x9e37_79b9_7f4a_7c15 }
    }
}

impl NavFeed {
    const HOME_UNTIL: u8 = 3;

    pub(crate) fn fill(&mut self, packet: &mut [f64; 18], input: &FcInput) {
        use crate::frames::{geodetic, pressure_at, HOME_LATITUDE, HOME_LONGITUDE};
        let gps = &input.gps;
        let (latitude, longitude) = if self.answers < Self::HOME_UNTIL {
            (HOME_LATITUDE, HOME_LONGITUDE)
        } else if gps.fix == polot_core::GpsFix::None {
            (999.0, 999.0)
        } else {
            let (lat, lon, _) = geodetic(gps.position);
            (2.0 * HOME_LATITUDE - lat, 2.0 * HOME_LONGITUDE - lon)
        };
        let altitude = self.barometer(input);
        packet[11] = gps.velocity.x as f64;
        packet[12] = -gps.velocity.z as f64;
        packet[13] = gps.velocity.y as f64;
        packet[14] = longitude;
        packet[15] = latitude;
        packet[16] = altitude;
        packet[17] = pressure_at(altitude);
    }

    /// The barometer's height above sea level, m: the true one, unsteady.
    pub(crate) fn barometer(&mut self, input: &FcInput) -> f64 {
        crate::frames::geodetic(input.state.position).2 + BARO_NOISE_M * self.jitter()
    }

    /// The firmware has answered a packet.
    pub(crate) fn heard(&mut self) {
        self.answers = self.answers.saturating_add(1);
    }

    /// Unit-variance noise, roughly normal (a sum of four uniforms).
    fn jitter(&mut self) -> f64 {
        let mut sum = 0.0;
        for _ in 0..4 {
            self.noise ^= self.noise << 13;
            self.noise ^= self.noise >> 7;
            self.noise ^= self.noise << 17;
            sum += (self.noise >> 11) as f64 / (1u64 << 53) as f64 - 0.5;
        }
        sum * 1.732
    }
}

/// Whether our settings are still to be laid over the saved config: on
/// first run, and again when they have grown since it was made.
pub(crate) fn needs_provision(workdir: &Path) -> bool {
    let ours = DEFAULT_CLI.join("\n") + "\n";
    let applied = fs::read_to_string(workdir.join("polot-defaults.cli")).unwrap_or_default();
    !workdir.join("eeprom.bin").exists() || applied != ours
}

/// First run: have the firmware turn our default CLI settings into an
/// `eeprom.bin`. `--config` loads the file, saves and exits.
pub(crate) fn provision(binary: &Path, workdir: &Path) -> io::Result<()> {
    let cli = workdir.join("polot-defaults.cli");
    fs::write(&cli, DEFAULT_CLI.join("\n") + "\n")?;
    let output = Command::new(binary)
        .arg("--config")
        .arg(&cli)
        .current_dir(&workdir)
        .stdin(Stdio::null())
        .output()?;
    fs::write(
        workdir.join("provision.log"),
        [output.stdout, output.stderr].concat(),
    )?;
    if !output.status.success() || !workdir.join("eeprom.bin").exists() {
        return Err(io::Error::other(format!(
            "Betaflight could not write its initial config; see {}",
            workdir.join("provision.log").display()
        )));
    }
    Ok(())
}

/// Wait for the firmware to finish starting up. Its receive thread takes
/// state packets from the first moment, but hands them to a gyro driver that
/// only exists later in start-up: a packet arriving in between crashes it.
/// Opening the MSP port comes after the sensors, and is announced in the log.
/// Sleep until `socket` has something to read or `limit` has passed; true
/// if it has something.
#[cfg(target_os = "linux")]
fn wait_readable(socket: &UdpSocket, limit: Duration) -> bool {
    use std::os::fd::AsRawFd;
    let mut fd = libc::pollfd {
        fd: socket.as_raw_fd(),
        events: libc::POLLIN,
        revents: 0,
    };
    let timeout = libc::timespec {
        tv_sec: 0,
        tv_nsec: limit.subsec_nanos() as _,
    };
    // SAFETY: one valid pollfd and a valid timeout, no signal mask.
    unsafe { libc::ppoll(&mut fd, 1, &timeout, std::ptr::null()) > 0 }
}

#[cfg(not(target_os = "linux"))]
fn wait_readable(_socket: &UdpSocket, _limit: Duration) -> bool {
    false
}

fn wait_until_booted(child: &mut Child, log: &Path) -> io::Result<()> {
    let deadline = Instant::now() + Duration::from_secs(5);
    loop {
        if fs::read(log).is_ok_and(|text| text.windows(9).any(|w| w == b"bind port")) {
            return Ok(());
        }
        if let Some(status) = child.try_wait()? {
            return Err(io::Error::other(format!(
                "Betaflight SITL stopped while starting ({status}); see {}",
                log.display()
            )));
        }
        if Instant::now() > deadline {
            // No announcement: carry on as before rather than refuse to fly.
            return Ok(());
        }
        std::thread::sleep(Duration::from_millis(5));
    }
}

/// Make sure the firmware never outlives us, even if we crash.
pub(crate) fn die_with_parent(command: &mut Command) {
    #[cfg(target_os = "linux")]
    {
        use std::os::unix::process::CommandExt;
        // SAFETY: prctl is async-signal-safe and touches only the child.
        unsafe {
            command.pre_exec(|| {
                libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGKILL);
                Ok(())
            });
        }
    }
    #[cfg(not(target_os = "linux"))]
    let _ = command;
}

/// Our body-to-world rotation as the (w, x, y, z) quaternion the SITL's
/// default bridge expects.
///
/// That is `Rx(180°) · M · Rx(180°)`, where `M` takes a forward-left-up body
/// frame to an east-north-up world. We treat -Z as north and +X as east.
fn attitude_for_sitl(rotation: Quat) -> [f64; 4] {
    // Columns are the images of the basis vectors.
    // Forward-left-up body axes expressed in our body axes (X right, Y up, -Z forward).
    let flu_to_ours = Mat3::from_cols(Vec3::NEG_Z, Vec3::NEG_X, Vec3::Y);
    // Our world axes expressed in east-north-up.
    let ours_to_enu = Mat3::from_cols(Vec3::X, Vec3::Z, Vec3::NEG_Y);
    let m = Quat::from_mat3(&(ours_to_enu * Mat3::from_quat(rotation) * flu_to_ours));
    // Conjugating by a half turn about X negates the y and z parts.
    [m.w as f64, m.x as f64, -m.y as f64, -m.z as f64]
}

/// The firmware's MSP port kept for us (`serial UART2` in `DEFAULT_CLI`).
const MSP_PORT: u16 = 5762;
const MSP_STATUS_EX: u8 = 150;
/// How often the firmware is asked.
const MSP_EVERY: Duration = Duration::from_millis(100);

/// Asks Betaflight over MSP, ten times a second on a thread of its own,
/// whether it has armed, in which mode, and what keeps it from arming.
pub(crate) struct MspWatch {
    status: Arc<Mutex<FcStatus>>,
    stop: Arc<AtomicBool>,
    thread: Option<JoinHandle<()>>,
}

impl MspWatch {
    pub(crate) fn spawn() -> Self {
        let status = Arc::new(Mutex::new(FcStatus::default()));
        let stop = Arc::new(AtomicBool::new(false));
        let thread = {
            let (status, stop) = (status.clone(), stop.clone());
            std::thread::Builder::new()
                .name("polot-msp".into())
                .spawn(move || ask_msp(&status, &stop))
                .ok()
        };
        Self { status, stop, thread }
    }

    pub(crate) fn status(&self) -> FcStatus {
        self.status.lock().unwrap().clone()
    }
}

impl Drop for MspWatch {
    fn drop(&mut self) {
        self.stop.store(true, Ordering::Relaxed);
        if let Some(t) = self.thread.take() {
            let _ = t.join();
        }
    }
}

fn ask_msp(status: &Mutex<FcStatus>, stop: &AtomicBool) {
    let address = ([127, 0, 0, 1], MSP_PORT).into();
    let request = [b'$', b'M', b'<', 0, MSP_STATUS_EX, MSP_STATUS_EX];
    while !stop.load(Ordering::Relaxed) {
        let Ok(mut tcp) = TcpStream::connect_timeout(&address, Duration::from_millis(200)) else {
            // Not up yet, or rebooting.
            std::thread::sleep(Duration::from_millis(300));
            continue;
        };
        let _ = tcp.set_nodelay(true);
        let _ = tcp.set_read_timeout(Some(Duration::from_millis(300)));
        let mut reply = Vec::with_capacity(64);
        while !stop.load(Ordering::Relaxed) {
            if tcp.write_all(&request).is_err() {
                break;
            }
            match read_msp_reply(&mut tcp, &mut reply) {
                Ok(Some(payload)) => {
                    if let Some(s) = parse_status_ex(payload) {
                        *status.lock().unwrap() = s;
                    }
                }
                // Something else, or a frame gone wrong: ask again.
                Ok(None) => {}
                // A firmware held still (paused) answers late: keep what we
                // had and ask again.
                Err(e) if matches!(e.kind(), ErrorKind::WouldBlock | ErrorKind::TimedOut) => {}
                Err(_) => break,
            }
            std::thread::sleep(MSP_EVERY);
        }
    }
}

/// Read one MSP v1 reply; its payload if it is one to `MSP_STATUS_EX`.
fn read_msp_reply<'a>(tcp: &mut TcpStream, buf: &'a mut Vec<u8>) -> io::Result<Option<&'a [u8]>> {
    let mut header = [0u8; 5];
    // Find the start of a reply.
    loop {
        tcp.read_exact(&mut header[..1])?;
        if header[0] == b'$' {
            break;
        }
    }
    tcp.read_exact(&mut header[1..])?;
    let (length, command) = (header[3] as usize, header[4]);
    buf.resize(length + 1, 0);
    tcp.read_exact(buf)?;
    let sum = buf[..length].iter().fold(header[3] ^ command, |a, b| a ^ b);
    if &header[1..3] != b"M>" || command != MSP_STATUS_EX || sum != buf[length] {
        return Ok(None);
    }
    Ok(Some(&buf[..length]))
}

/// Betaflight's names for what keeps it from arming, by bit
/// (`armingDisableFlagNames` in `fc/runtime_config.c`).
const ARMING_DISABLED: [&str; 30] = [
    "NOGYRO", "FAILSAFE", "RXLOSS", "NOT_DISARMED", "BOXFAILSAFE", "RUNAWAY", "CRASH", "THROTTLE",
    "ANGLE", "BOOTGRACE", "NOPREARM", "LOAD", "CALIB", "CLI", "CMS", "BST", "MSP", "PARALYZE", "GPS",
    "RESCUE_SW", "DSHOT_TELEM", "REBOOT_REQD", "DSHOT_BBANG", "NO_ACC_CAL", "MOTOR_PROTO",
    "FLIP_SWITCH", "ALT_HOLD_SW", "POS_HOLD_SW", "AUTOPILOT_SW", "ARM_SWITCH",
];

/// Why Betaflight will not arm, from its arming disable flags; empty when
/// nothing stops it.
pub(crate) fn arming_disabled_message(disabled: u32) -> String {
    if disabled == 0 {
        return String::new();
    }
    let names: Vec<&str> = ARMING_DISABLED
        .iter()
        .enumerate()
        .filter(|(bit, _)| disabled & (1 << bit) != 0)
        .map(|(_, name)| *name)
        .collect();
    format!("arming disabled: {}", names.join(" "))
}

/// What an `MSP_STATUS_EX` reply says: armed is the first of the active
/// modes, angle and horizon the next two when there is an accelerometer;
/// then, past the profile numbers and any further mode bytes, the flags
/// that keep it from arming.
pub(crate) fn parse_status_ex(p: &[u8]) -> Option<FcStatus> {
    let sensors = u16::from_le_bytes([*p.get(4)?, *p.get(5)?]);
    let modes = u32::from_le_bytes(p.get(6..10)?.try_into().ok()?);
    let more = *p.get(15)? as usize;
    let at = 16 + more + 1;
    let disabled = u32::from_le_bytes(p.get(at..at + 4)?.try_into().ok()?);
    let armed = modes & 1 != 0;
    let accelerometer = sensors & 1 != 0;
    let mode = if accelerometer && modes & 0b010 != 0 {
        "ANGLE"
    } else if accelerometer && modes & 0b100 != 0 {
        "HORIZON"
    } else {
        "ACRO"
    };
    let message = if armed { String::new() } else { arming_disabled_message(disabled) };
    Some(FcStatus { armed: Some(armed), mode: mode.into(), message, waypoint: None })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn status_ex(sensors: u16, modes: u32, disabled: u32) -> Vec<u8> {
        let mut p = Vec::new();
        p.extend_from_slice(&125u16.to_le_bytes()); // cycle time
        p.extend_from_slice(&0u16.to_le_bytes()); // I2C errors
        p.extend_from_slice(&sensors.to_le_bytes());
        p.extend_from_slice(&modes.to_le_bytes());
        p.push(0); // PID profile
        p.extend_from_slice(&3u16.to_le_bytes()); // load
        p.extend_from_slice(&[4, 0]); // profiles, rate profile
        p.extend_from_slice(&[1, 0]); // one more byte of modes
        p.push(30);
        p.extend_from_slice(&disabled.to_le_bytes());
        p.extend_from_slice(&[0, 0, 0]);
        p
    }

    /// A firmware played by the test: a process that only sleeps, and the
    /// test's own socket for its motor packets.
    #[cfg(unix)]
    #[test]
    fn a_firmware_that_stops_answering_stops_the_motors_and_says_so() {
        let motors_rx = UdpSocket::bind("127.0.0.1:0").unwrap();
        motors_rx.set_nonblocking(true).unwrap();
        // Where the state and the sticks go: nowhere.
        let sink = UdpSocket::bind("127.0.0.1:0").unwrap();
        let to_sink = || {
            let socket = UdpSocket::bind("127.0.0.1:0").unwrap();
            socket.connect(sink.local_addr().unwrap()).unwrap();
            socket
        };
        let firmware = UdpSocket::bind("127.0.0.1:0").unwrap();
        firmware.connect(motors_rx.local_addr().unwrap()).unwrap();
        let mut fc = BetaflightSitl {
            child: Command::new("sleep").arg("30").spawn().unwrap(),
            state_tx: to_sink(),
            rc_tx: to_sink(),
            motors_rx,
            motors: [0.0; MAX_ROTORS],
            time: 0.0,
            steps: 0,
            link: FcLinkStats::default(),
            // (Nothing asked over MSP.)
            msp: MspWatch { status: Arc::default(), stop: Arc::default(), thread: None },
            last_state: None,
            last_rc: None,
            last_rotation: Quat::IDENTITY,
            nav: NavFeed::default(),
            last_answer: Instant::now(),
            ended: None,
        };
        let (controls, state) = (polot_core::Controls::default(), polot_core::State::default());
        let step = |fc: &mut BetaflightSitl| {
            fc.step(&FcInput {
                controls: &controls,
                imu: polot_core::Reading { gyro: Vec3::ZERO, accel: Vec3::new(0.0, 9.80665, 0.0) },
                noise: polot_core::SensorNoise::default(),
                vibration_reference: 3400.0,
                state: &state,
                on_ground: false,
                airspeed: 0.0,
                time: 0.0,
                dt: 0.001,
                level: false,
                range: None,
                flow: None,
                gps: polot_core::GpsReading::default(),
            });
        };
        let half: Vec<u8> = [0.5f32; 4].iter().flat_map(|m| m.to_le_bytes()).collect();
        let quiet = QUIET + Duration::from_millis(20);

        firmware.send(&half).unwrap();
        step(&mut fc);
        assert_eq!(fc.motors[..4], [0.5; 4]);
        assert_eq!(fc.status().message, "");
        // A step or two without an answer flies on what it last said.
        step(&mut fc);
        assert_eq!(fc.motors[..4], [0.5; 4]);
        // Hung: the motors stop, and it is said.
        std::thread::sleep(quiet);
        step(&mut fc);
        assert_eq!(fc.motors, [0.0; MAX_ROTORS]);
        assert_eq!(fc.status().message, "the firmware does not answer");
        // It answers again: it flies again.
        firmware.send(&half).unwrap();
        step(&mut fc);
        assert_eq!(fc.motors[..4], [0.5; 4]);
        assert_eq!(fc.status().message, "");
        // Its process ended.
        fc.child.kill().unwrap();
        std::thread::sleep(quiet);
        step(&mut fc);
        assert_eq!(fc.motors, [0.0; MAX_ROTORS]);
        let status = fc.status();
        assert!(status.message.starts_with("the firmware has stopped"), "{}", status.message);
        assert_eq!(status.armed, Some(false));
    }

    #[test]
    fn standing_still_reads_as_level_gravity_when_level() {
        let p = standing_still([1.0; 18], 2.0, Quat::IDENTITY);
        assert_eq!(p[0], 2.0);
        assert_eq!(&p[1..4], &[0.0, 0.0, 0.0]);
        // Forward-right-down: level and still, the accelerometer reads -1 g
        // on down (as `state_packet` gives a level hover).
        assert!((p[6] + 9.80665).abs() < 1e-4 && p[4].abs() < 1e-6 && p[5].abs() < 1e-6, "{:?}", &p[4..7]);
        // Rolled 90 degrees right: gravity along the body's right.
        let rolled = Quat::from_rotation_z(-std::f32::consts::FRAC_PI_2);
        let p = standing_still([1.0; 18], 2.0, rolled);
        assert!((p[5].abs() - 9.80665).abs() < 1e-3 && p[6].abs() < 1e-3, "{:?}", &p[4..7]);
    }

    #[test]
    fn msp_status_says_armed_mode_and_why_not() {
        let gyro_acc = 0b10_0001;
        let s = parse_status_ex(&status_ex(gyro_acc, 0b011, 0)).unwrap();
        assert_eq!(s, FcStatus { armed: Some(true), mode: "ANGLE".into(), message: String::new(), waypoint: None });
        let s = parse_status_ex(&status_ex(gyro_acc, 0, 1 << 7 | 1 << 29)).unwrap();
        assert_eq!(s.armed, Some(false));
        assert_eq!(s.mode, "ACRO");
        assert_eq!(s.message, "arming disabled: THROTTLE ARM_SWITCH");
        assert!(parse_status_ex(&[0; 12]).is_none());
    }
}
