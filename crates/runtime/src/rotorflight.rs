//! Flies the helicopter with real Rotorflight firmware (the Betaflight fork
//! for RC helicopters), running as its SITL build in a child process.
//!
//! The firmware runs in lockstep with the sim (`SITL_LOCKSTEP=1`): its clock
//! is the timestamp of the sensor packets we send it on UDP 9003, and it
//! answers each with one packet of outputs on UDP 9002, after one pass of its
//! scheduler. Its gyro and PID loop are built to run at 4 kHz, and in
//! lockstep a pass runs each task once however far the clock has moved: fed
//! once per 1 ms step its loop would run at 1 kHz while it reckons its
//! filters, integrators and the governor's ramps by a 4 kHz loop, four times
//! too slow. So each step sends [`SUBSTEPS`] packets a quarter of a step
//! apart and waits for each answer. The sensor data is the step's in all of
//! them; the outputs that come back with the last are flown this step, so
//! the sensor-to-servo delay is the firmware's own, not a step.
//!
//! The sticks go over MSP (`MSP_SET_RAW_RC`, the SITL's default receiver)
//! on the firmware's second serial port, TCP 5762, on a thread of its own
//! that also asks whether it has armed ([`MspRadio`]); the first port, TCP
//! 5761, is left to Rotorflight Configurator.
//!
//! The outputs: the main motor's throttle (M1), which the model's ESC takes
//! as the share of its top speed to hold, and the four servos in µs, S1 the
//! swashplate servo behind the shaft, S2 left front, S3 right front, S4 the
//! tail. Rotorflight's governor holds the headspeed from the motor's
//! electrical rpm, which goes back in the sensor packet's `motor_erpm[0]`.
//!
//! Wire format and frames follow `src/main/target/SITL/target.c` and
//! `target.h` in the Rotorflight tree: gyro in a forward-right-down frame as
//! Betaflight's Gazebo bridge has it, the accelerometer with all three axes
//! negated, the attitude as a forward-right-down body to north-east-down
//! world quaternion (not Betaflight's forward-left-up to north-west-up:
//! fed that, Rotorflight's self-levelling pitches the wrong way), and the
//! position north-east-down.

use std::fmt::Write as _;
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
    DroneParams, FcInput, FcLinkStats, FcStatus, FlightController, FlightMode, Heli, Outputs,
    SWASH_SERVOS, TAIL_SERVO,
};

use crate::betaflight::die_with_parent;

const PORT_OUTPUTS: u16 = 9002; // SITL -> us
const PORT_FDM: u16 = 9003; // us -> SITL
/// The CLI and MSP port left for the configurator, and used to provision.
const PORT_CLI: u16 = 5761;
/// The MSP port the sticks go to (UART2, MSP in the SITL's defaults).
const PORT_MSP: u16 = 5762;

/// Sensor packets per sim step: the firmware's loop runs at 4 kHz.
pub const SUBSTEPS: u32 = 4;
/// How long a step waits, all told, for the firmware's answers. Past it the
/// step flies on what it has: the sim is never held up by a firmware that
/// has stopped.
const STEP_BUDGET: Duration = Duration::from_micros(700);

/// The motor's gearing to the main rotor (pinion, main gear: 10.5 to 1, as
/// the airframe has it) and its poles: the governor reads electrical rpm.
const PINION: u32 = 2;
const MAIN_GEAR: u32 = 21;
const MOTOR_POLES: u32 = 10;

/// Rotorflight's unit of blade pitch on its mixer inputs: 1000 is 12°.
const PITCH_UNIT: f32 = 12.0;
/// And of tail pitch: 1000 is 24°.
const TAIL_UNIT: f32 = 24.0;

/// Settings that do not depend on the airframe: the arm and mode switches,
/// the swashplate and tail types, the governor's kind and timing.
const DEFAULTS_FILE: &str = include_str!("../../../scripts/rotorflight-defaults.cli");

pub struct RotorflightConfig {
    /// The SITL executable (`scripts/build-rotorflight.sh`).
    pub binary: PathBuf,
    /// Where the firmware keeps `eeprom.bin` and where its log is written.
    pub workdir: PathBuf,
    /// The airframe: must be the helicopter.
    pub params: DroneParams,
}

pub struct RotorflightSitl {
    child: Child,
    fdm_tx: UdpSocket,
    outputs_rx: UdpSocket,
    /// Latest outputs received.
    outputs: Outputs,
    /// Our own clock for packet timestamps: the firmware rejects time going
    /// backwards, which sim time does on every reset.
    time: f64,
    link: FcLinkStats,
    radio: MspRadio,
    /// Since when, by our clock, the arm switch has been on.
    arm_switch_on: Option<f64>,
}

impl RotorflightSitl {
    pub fn launch(config: &RotorflightConfig) -> io::Result<Self> {
        let Some(heli) = config.params.heli else {
            return Err(io::Error::new(
                ErrorKind::InvalidInput,
                "Rotorflight flies helicopters only: pick the helicopter",
            ));
        };
        if !config.binary.is_file() {
            return Err(io::Error::new(
                ErrorKind::NotFound,
                format!(
                    "Rotorflight SITL binary not found at {}",
                    config.binary.display()
                ),
            ));
        }
        fs::create_dir_all(&config.workdir)?;
        let settings = default_cli(&config.params, &heli);
        if needs_provision(&config.workdir, &settings) {
            provision(&config.binary, &config.workdir, &settings)?;
        }

        // Bind before starting the firmware so no answer is missed, and so a
        // second instance fails here rather than fighting over ports.
        let outputs_rx = UdpSocket::bind(("127.0.0.1", PORT_OUTPUTS))?;
        outputs_rx.set_nonblocking(true)?;
        let fdm_tx = UdpSocket::bind("127.0.0.1:0")?;
        fdm_tx.connect(("127.0.0.1", PORT_FDM))?;

        let log = config.workdir.join("sitl.log");
        let mut child = spawn(&config.binary, &config.workdir, &log, true)?;
        wait_until_booted(&mut child, &log)?;
        crate::sched::make_process_responsive(child.id());

        Ok(Self {
            child,
            fdm_tx,
            outputs_rx,
            outputs: Outputs::OFF,
            time: 0.0,
            link: FcLinkStats::default(),
            radio: MspRadio::spawn(),
            arm_switch_on: None,
        })
    }

    /// Take every answer that has arrived; true if there was one.
    fn receive(&mut self) -> bool {
        let mut got = false;
        let mut buf = [0u8; 128];
        while let Ok(n) = self.outputs_rx.recv(&mut buf) {
            if let Some(o) = decode_outputs(&buf[..n]) {
                self.outputs = o;
                got = true;
            }
        }
        got
    }
}

impl FlightController for RotorflightSitl {
    fn step(&mut self, input: &FcInput) -> Outputs {
        let dt = input.dt as f64;
        self.link.steps += 1;

        // The radio: the throttle channel (the governor) goes up once the
        // firmware has armed, as it will not arm with it up; or a few
        // seconds after the switch if it does not say.
        let switch = input.controls.armed;
        self.arm_switch_on = match (switch, self.arm_switch_on) {
            (false, _) => None,
            (true, None) => Some(self.time),
            (true, since) => since,
        };
        let armed = self.radio.status().armed;
        let waited = self
            .arm_switch_on
            .is_some_and(|t| self.time - t > if armed.is_some() { 0.3 } else { 3.0 });
        self.radio.set(rc_channels(input, waited && armed != Some(false)));

        let erpm = motor_erpm(input.state.rotor_speed[0]);
        let deadline = Instant::now() + STEP_BUDGET;
        let mut answered = 0;
        for k in 1..=SUBSTEPS {
            let at = self.time + dt * k as f64 / SUBSTEPS as f64;
            // Anything still on its way from a step that ran late.
            self.receive();
            let _ = self.fdm_tx.send(&encode_fdm(input, at, erpm));
            loop {
                if self.receive() {
                    answered += 1;
                    break;
                }
                let left = deadline.saturating_duration_since(Instant::now());
                if left.is_zero() || !wait_readable(&self.outputs_rx, left) {
                    break;
                }
            }
        }
        self.time += dt;
        if answered < SUBSTEPS {
            self.link.missed += 1;
        }
        self.outputs
    }

    fn reset(&mut self) {
        // Firmware state survives a respawn, as it would if you carried the
        // helicopter back to the start. It is disarmed by the arm switch.
    }

    /// Rotorflight flies nothing by itself: watched only, it is helped to
    /// hover.
    fn takes_orders_from_elsewhere(&self) -> bool {
        false
    }

    fn name(&self) -> &str {
        "Rotorflight SITL"
    }

    fn take_link_stats(&mut self) -> Option<FcLinkStats> {
        Some(std::mem::take(&mut self.link))
    }

    fn status(&self) -> FcStatus {
        self.radio.status()
    }
}

impl Drop for RotorflightSitl {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

/// The motor's electrical rpm for a main rotor turning at `omega` (rad/s).
fn motor_erpm(omega: f32) -> f64 {
    let rpm = omega.max(0.0) as f64 * 60.0 / std::f64::consts::TAU;
    rpm * MAIN_GEAR as f64 / PINION as f64 * (MOTOR_POLES / 2) as f64
}

/// RC channels in µs, in Rotorflight's order (AETRC): roll, pitch, the
/// throttle (the governor: high spools up, low stops the motor), yaw, the
/// collective (our throttle stick), then AUX1 (arm) and AUX2 (the flight
/// mode, as for Betaflight).
pub(crate) fn rc_channels(input: &FcInput, spool: bool) -> [u16; 8] {
    let c = input.controls;
    let stick = |v: f32| (1500.0 + 500.0 * v.clamp(-1.0, 1.0)).round() as u16;
    [
        stick(c.roll),
        stick(c.pitch),
        if c.armed && spool { 2000 } else { 1000 },
        stick(c.yaw),
        stick(2.0 * c.throttle - 1.0),
        if c.armed { 2000 } else { 1000 },
        match c.mode {
            FlightMode::Acro => 1000,
            // Watched only, it holds itself level; the sim holds its height.
            FlightMode::Angle | FlightMode::ViewOnly => 1500,
            FlightMode::Horizon => 2000,
        },
        1000,
    ]
}

/// The firmware's `fdm_packet` with the motor eRPM tail: 21 doubles.
pub(crate) fn fdm_packet(input: &FcInput, time: f64, erpm: f64) -> [f64; 21] {
    let s = input.state;
    let (w, a) = (input.imu.gyro, input.imu.accel);
    let q = attitude_flu_nwu(s.rotation);
    [
        time,
        // Gyro forward-right-down: roll right, pitch nose-up and yaw
        // clockwise (seen from above) are positive.
        -w.z as f64,
        w.x as f64,
        -w.y as f64,
        // Accelerometer (specific force): the firmware negates all three of
        // what it is sent, and wants +1 g down when level.
        a.z as f64,
        a.x as f64,
        -a.y as f64,
        q[0],
        q[1],
        q[2],
        q[3],
        // Velocity and position north, east, down; the barometer reads the
        // height from the position.
        -s.velocity.z as f64,
        s.velocity.x as f64,
        -s.velocity.y as f64,
        -s.position.z as f64,
        s.position.x as f64,
        -s.position.y as f64,
        erpm,
        0.0,
        0.0,
        0.0,
    ]
}

fn encode_fdm(input: &FcInput, time: f64, erpm: f64) -> [u8; 21 * 8] {
    let mut packet = [0u8; 21 * 8];
    for (chunk, f) in packet.chunks_exact_mut(8).zip(fdm_packet(input, time, erpm)) {
        chunk.copy_from_slice(&f.to_le_bytes());
    }
    packet
}

/// The firmware's `servo_packet` (68 bytes: motors 0..1, servos in µs, the
/// mixer's inputs) as the helicopter's outputs: the ESC's throttle, and the
/// servos as the model has them, ±500 µs a full throw: the left front
/// swashplate servo is Rotorflight's S2, the right front S3, the one behind
/// S1, the tail S4. A servo the firmware does not drive (0 µs) is centred.
pub(crate) fn decode_outputs(packet: &[u8]) -> Option<Outputs> {
    if packet.len() < 48 {
        return None;
    }
    let f = |i: usize| f32::from_le_bytes(packet[4 * i..4 * i + 4].try_into().unwrap());
    let mut o = Outputs::OFF;
    let motor = f(0);
    o.motors[0] = if motor.is_finite() { motor.clamp(0.0, 1.0) } else { 0.0 };
    let servo = |n: usize| {
        let us = f(4 + n);
        if us.is_finite() && us > 0.0 {
            ((us - 1500.0) / 500.0).clamp(-1.0, 1.0)
        } else {
            0.0
        }
    };
    o.surfaces[SWASH_SERVOS[0]] = servo(1);
    o.surfaces[SWASH_SERVOS[1]] = servo(2);
    o.surfaces[SWASH_SERVOS[2]] = servo(0);
    o.surfaces[TAIL_SERVO] = servo(3);
    Some(o)
}

/// Our body-to-world rotation as the (w, x, y, z) quaternion the firmware
/// takes as its attitude: forward-left-up body axes to a north-west-up world.
/// We treat -Z as north and +X as east.
fn attitude_flu_nwu(rotation: Quat) -> [f64; 4] {
    // Columns are the images of the basis vectors.
    // Forward-left-up body axes expressed in our body axes (X right, Y up, -Z forward).
    let flu_to_ours = Mat3::from_cols(Vec3::NEG_Z, Vec3::NEG_X, Vec3::Y);
    // Our world axes (east, up, south) expressed in north-west-up.
    let ours_to_nwu = Mat3::from_cols(Vec3::NEG_Y, Vec3::Z, Vec3::NEG_X);
    let m = Quat::from_mat3(&(ours_to_nwu * Mat3::from_quat(rotation) * flu_to_ours));
    // Conjugated by a half turn about X (forward-right-down to
    // north-east-down), which negates the y and z parts: Rotorflight's
    // levelling reads the pitch the other way round from Betaflight's.
    [m.w as f64, m.x as f64, -m.y as f64, -m.z as f64]
}

/// The settings laid over the firmware's own: the fixed ones of
/// `scripts/rotorflight-defaults.cli`, then [`airframe_settings`].
pub(crate) fn default_cli(p: &DroneParams, h: &Heli) -> String {
    let mut s = String::new();
    for line in DEFAULTS_FILE.lines().map(str::trim) {
        if !line.is_empty() && !line.starts_with('#') {
            s.push_str(line);
            s.push('\n');
        }
    }
    s.push_str(&airframe_settings(p, h));
    s
}

/// The settings worked out from the airframe.
///
/// Throws: Rotorflight's mixer inputs count 1000 as 12° of blade pitch, its
/// servo outputs 1000 as 500 µs, which on the model is `servo_pitch` of
/// blade pitch. A 120° swash moves each servo by half the collective, and
/// the servo behind by all of the pitch cyclic: so the collective's rate is
/// 2000 · 12° / `servo_pitch` and the cyclic's half that. Pitch is reversed,
/// the servo behind rising for nose down; the tail too, our positive tail
/// servo turning the nose right, which Rotorflight counts negative.
///
/// Gains: the feed-forward is the disc tilt the hub's lag takes away at a
/// rate of turn; P and I scale with the body's inertia over the hub's
/// stiffness, as for ArduPilot (see `ardupilot.rs`), and the tail's are the
/// built-in controller's.
pub(crate) fn airframe_settings(p: &DroneParams, h: &Heli) -> String {
    let mut s = String::new();
    let mut line = |text: String| {
        s.push_str(&text);
        s.push('\n');
    };
    let servo_deg = h.servo_pitch.to_degrees();
    let unit = |rad: f32| (1000.0 * rad.to_degrees() / PITCH_UNIT).round() as i32;
    let collective_rate = (2000.0 * PITCH_UNIT / servo_deg).round() as i32;
    let cyclic_rate = (1000.0 * PITCH_UNIT / servo_deg).round() as i32;
    let tail_rate = (1000.0 * TAIL_UNIT / h.tail_pitch.to_degrees()).round() as i32;
    let (collective, cyclic) = (unit(h.collective_range), unit(h.max_cyclic));
    line(format!("mixer input SR {} {} {}", -cyclic, cyclic, cyclic_rate));
    line(format!("mixer input SP {} {} {}", -cyclic, cyclic, -cyclic_rate));
    line(format!("mixer input SY -1000 1000 {}", -tail_rate));
    line(format!("mixer input SC {} {} {}", -collective, collective, collective_rate));
    line(format!("set swash_pitch_limit = {}", collective + cyclic));
    // The tail servo's centre where it holds the heading in the hover.
    line(format!("set tail_center_trim = {}", (1000.0 * h.trim.tail).round() as i32));
    // The tail rotor pushes the helicopter sideways: self-levelling holds
    // the bank that stands against it (decidegrees, right positive).
    line(format!("set acc_trim_roll = {}", (10.0 * h.trim.bank.to_degrees()).round() as i32));
    // Servos (counted from 1): ±500 µs is the model's full throw.
    for i in 1..=4 {
        line(format!("servo {i} 1500 -500 500 500 500 333 0 0"));
    }

    // The governor's rpm: the motor's electrical rpm through the gearing.
    line(format!("set motor_poles = {MOTOR_POLES}"));
    line(format!("set main_rotor_gear_ratio = {PINION},{MAIN_GEAR}"));
    let rpm = |w: f32| (w * 60.0 / std::f32::consts::TAU).round() as i32;
    line(format!("set gov_headspeed = {}", rpm(h.headspeed)));

    // Rates: straight, full stick the airframe's rate (Rotorflight's rates
    // are five times the setting at full stick); the collective's stick end
    // to end is its range.
    let rate = |deg: f32| (deg / 5.0).round().clamp(1.0, 255.0) as i32;
    line("set rates_type = ROTORFLIGHT".into());
    for (axis, deg) in [("roll", p.max_rate), ("pitch", p.max_rate), ("yaw", 0.75 * p.max_rate)] {
        line(format!("set {axis}_rc_rate = {}", rate(deg)));
        line(format!("set {axis}_expo = 0"));
    }
    line("set collective_rc_rate = 100".into());
    line("set collective_expo = 0".into());

    // Gains, in Rotorflight's scales (`flight/pid.h`): the output per deg/s
    // is F · 0.000025 for the feed-forward, P · 0.00000667 for P, I · 0.0002
    // per degree for I, in units of 12°.
    let tilt_per_rate = h.flap_time / PITCH_UNIT;
    for (axis, inertia) in [("roll", p.inertia.z), ("pitch", p.inertia.x)] {
        let kp = 15.0 * inertia / h.hub_stiffness / PITCH_UNIT;
        line(format!("set {axis}_f_gain = {}", (tilt_per_rate / 0.000025).round() as i32));
        line(format!("set {axis}_p_gain = {}", (kp / 6.666_66e-6).round() as i32));
        line(format!("set {axis}_i_gain = {}", (8.0 * kp / 0.0002).round() as i32));
        line(format!("set {axis}_d_gain = 0"));
        line(format!("set {axis}_b_gain = 0"));
    }
    // The tail: servo per deg/s and per degree as the built-in controller,
    // in Rotorflight's units of the tail's throw.
    let per_unit = tail_rate as f32 / 1000.0;
    line(format!("set yaw_p_gain = {}", (0.25f32.to_radians() / per_unit / 6.666_666e-5).round() as i32));
    line(format!("set yaw_i_gain = {}", (2.5f32.to_radians() / per_unit / 0.0005).round() as i32));
    line("set yaw_d_gain = 0".into());
    line("set yaw_f_gain = 0".into());
    s
}

/// Whether our settings are still to be laid over the saved config: on
/// first run, and again when they have changed since it was made.
fn needs_provision(workdir: &Path, settings: &str) -> bool {
    let applied = fs::read_to_string(workdir.join("polot-defaults.cli")).unwrap_or_default();
    !workdir.join("eeprom.bin").exists() || applied != settings
}

fn spawn(binary: &Path, workdir: &Path, log: &Path, lockstep: bool) -> io::Result<Child> {
    let log = File::create(log)?;
    let mut command = Command::new(binary);
    command
        .current_dir(workdir)
        .stdin(Stdio::null())
        .stdout(log.try_clone()?)
        .stderr(log);
    if lockstep {
        command.env("SITL_LOCKSTEP", "1");
    }
    die_with_parent(&mut command);
    command.spawn()
}

fn wait_exit(child: &mut Child, limit: Duration) -> io::Result<Option<std::process::ExitStatus>> {
    let deadline = Instant::now() + limit;
    loop {
        if let Some(status) = child.try_wait()? {
            return Ok(Some(status));
        }
        if Instant::now() > deadline {
            let _ = child.kill();
            let _ = child.wait();
            return Ok(None);
        }
        std::thread::sleep(Duration::from_millis(20));
    }
}

/// Lay our settings over the firmware's config. The SITL has no option to
/// load a file: on first start it writes its defaults to `eeprom.bin` and
/// exits; started again, it takes the lines on its CLI, and `save` writes
/// them and ends the process.
fn provision(binary: &Path, workdir: &Path, settings: &str) -> io::Result<()> {
    let log_path = workdir.join("provision.log");
    let failed = |why: String| {
        io::Error::other(format!(
            "Rotorflight could not take its settings: {why}; see {}",
            log_path.display()
        ))
    };
    if !workdir.join("eeprom.bin").exists() {
        let mut first = spawn(binary, workdir, &workdir.join("first-start.log"), false)?;
        wait_exit(&mut first, Duration::from_secs(30))?;
        if !workdir.join("eeprom.bin").exists() {
            return Err(failed("no eeprom.bin after the first start".into()));
        }
    }
    let mut child = spawn(binary, workdir, &workdir.join("provision-sitl.log"), false)?;
    let mut transcript = Vec::new();
    let result = (|| -> io::Result<Vec<String>> {
        let mut cli = connect(PORT_CLI, Duration::from_secs(15))?;
        cli.set_read_timeout(Some(Duration::from_millis(50)))?;
        cli.write_all(b"#\r\n")?;
        read_until(&mut cli, &mut transcript, b"Entering CLI", Duration::from_secs(10))
            .then_some(())
            .ok_or_else(|| io::Error::other("its CLI did not answer"))?;
        let mut errors = Vec::new();
        for line in settings.lines() {
            let from = transcript.len();
            cli.write_all(line.as_bytes())?;
            cli.write_all(b"\r\n")?;
            // Each line is answered and then the prompt.
            read_until(&mut cli, &mut transcript, b"\n# ", Duration::from_secs(2));
            let reply = String::from_utf8_lossy(&transcript[from..]);
            if reply.contains("ERROR") || reply.contains("Invalid") || reply.contains("Unknown") {
                errors.push(line.to_owned());
            }
        }
        cli.write_all(b"save\r\n")?;
        read_until(&mut cli, &mut transcript, b"\0", Duration::from_secs(3));
        Ok(errors)
    })();
    let exited = wait_exit(&mut child, Duration::from_secs(15))?;
    fs::write(&log_path, &transcript)?;
    let errors = result.map_err(|e| failed(e.to_string()))?;
    if !errors.is_empty() {
        return Err(failed(format!("refused {}", errors.join("; "))));
    }
    if exited.is_none() {
        return Err(failed("it did not save".into()));
    }
    fs::write(workdir.join("polot-defaults.cli"), settings)?;
    Ok(())
}

fn connect(port: u16, limit: Duration) -> io::Result<TcpStream> {
    let deadline = Instant::now() + limit;
    loop {
        match TcpStream::connect(("127.0.0.1", port)) {
            Ok(tcp) => {
                let _ = tcp.set_nodelay(true);
                return Ok(tcp);
            }
            Err(e) if Instant::now() > deadline => return Err(e),
            Err(_) => std::thread::sleep(Duration::from_millis(100)),
        }
    }
}

/// Read into `seen` until `pattern` turns up in what this call read, the
/// connection closes or `limit` passes; true if it turned up.
fn read_until(tcp: &mut TcpStream, seen: &mut Vec<u8>, pattern: &[u8], limit: Duration) -> bool {
    let from = seen.len();
    let deadline = Instant::now() + limit;
    let mut buf = [0u8; 4096];
    while Instant::now() < deadline {
        match tcp.read(&mut buf) {
            Ok(0) => return false,
            Ok(n) => {
                seen.extend_from_slice(&buf[..n]);
                if seen[from..].windows(pattern.len()).any(|w| w == pattern) {
                    return true;
                }
            }
            Err(e) if matches!(e.kind(), ErrorKind::WouldBlock | ErrorKind::TimedOut) => {}
            Err(_) => return false,
        }
    }
    false
}

/// Wait for the firmware to open its serial ports, which comes after its
/// sensors are set up; it announces each in its log.
fn wait_until_booted(child: &mut Child, log: &Path) -> io::Result<()> {
    let deadline = Instant::now() + Duration::from_secs(5);
    loop {
        if fs::read(log).is_ok_and(|text| text.windows(9).any(|w| w == b"bind port")) {
            return Ok(());
        }
        if let Some(status) = child.try_wait()? {
            return Err(io::Error::other(format!(
                "Rotorflight SITL stopped while starting ({status}); see {}",
                log.display()
            )));
        }
        if Instant::now() > deadline {
            return Ok(());
        }
        std::thread::sleep(Duration::from_millis(5));
    }
}

/// Sleep until `socket` has something to read or `limit` has passed; true
/// if it has something. (`ppoll` keeps the timeout to the microsecond.)
#[cfg(target_os = "linux")]
fn wait_readable(socket: &UdpSocket, limit: Duration) -> bool {
    use std::os::fd::AsRawFd;
    let mut fd = libc::pollfd {
        fd: socket.as_raw_fd(),
        events: libc::POLLIN,
        revents: 0,
    };
    let timeout = libc::timespec {
        tv_sec: limit.as_secs() as _,
        tv_nsec: limit.subsec_nanos() as _,
    };
    // SAFETY: one valid pollfd and a valid timeout, no signal mask.
    unsafe { libc::ppoll(&mut fd, 1, &timeout, std::ptr::null()) > 0 }
}

#[cfg(not(target_os = "linux"))]
fn wait_readable(_socket: &UdpSocket, limit: Duration) -> bool {
    std::thread::sleep(limit);
    false
}

const MSP_STATUS: u8 = 101;
const MSP_SET_RAW_RC: u8 = 200;
/// How often the sticks are sent, and every how many of those the status
/// is asked for.
const RC_EVERY: Duration = Duration::from_millis(10);
const STATUS_EVERY_N: u32 = 10;

/// The radio: sends the sticks to the firmware over MSP, a hundred times a
/// second on a thread of its own, without waiting for its acknowledgements
/// (in lockstep the firmware answers only as the sim steps it), and asks ten
/// times a second whether it has armed, in which mode, and what keeps it
/// from arming.
struct MspRadio {
    channels: Arc<Mutex<[u16; 8]>>,
    status: Arc<Mutex<FcStatus>>,
    stop: Arc<AtomicBool>,
    thread: Option<JoinHandle<()>>,
}

impl MspRadio {
    fn spawn() -> Self {
        let channels = Arc::new(Mutex::new([1500, 1500, 1000, 1500, 1500, 1000, 1000, 1000]));
        let status = Arc::new(Mutex::new(FcStatus::default()));
        let stop = Arc::new(AtomicBool::new(false));
        let thread = {
            let (channels, status, stop) = (channels.clone(), status.clone(), stop.clone());
            std::thread::Builder::new()
                .name("polot-rf-radio".into())
                .spawn(move || radio_loop(&channels, &status, &stop))
                .ok()
        };
        Self { channels, status, stop, thread }
    }

    fn set(&self, channels: [u16; 8]) {
        *self.channels.lock().unwrap() = channels;
    }

    fn status(&self) -> FcStatus {
        self.status.lock().unwrap().clone()
    }
}

impl Drop for MspRadio {
    fn drop(&mut self) {
        self.stop.store(true, Ordering::Relaxed);
        if let Some(t) = self.thread.take() {
            let _ = t.join();
        }
    }
}

fn radio_loop(channels: &Mutex<[u16; 8]>, status: &Mutex<FcStatus>, stop: &AtomicBool) {
    let address = ([127, 0, 0, 1], PORT_MSP).into();
    while !stop.load(Ordering::Relaxed) {
        let Ok(mut tcp) = TcpStream::connect_timeout(&address, Duration::from_millis(200)) else {
            std::thread::sleep(Duration::from_millis(300));
            continue;
        };
        let _ = tcp.set_nodelay(true);
        let _ = tcp.set_read_timeout(Some(RC_EVERY));
        // A firmware held still (the sim paused) stops reading: never wait
        // long on it.
        let _ = tcp.set_write_timeout(Some(Duration::from_millis(50)));
        let mut received = Vec::with_capacity(256);
        let mut buf = [0u8; 512];
        let mut n = 0u32;
        while !stop.load(Ordering::Relaxed) {
            let rc = *channels.lock().unwrap();
            let mut payload = [0u8; 16];
            for (chunk, ch) in payload.chunks_exact_mut(2).zip(rc) {
                chunk.copy_from_slice(&ch.to_le_bytes());
            }
            let mut out = msp_request(MSP_SET_RAW_RC, &payload);
            if n.is_multiple_of(STATUS_EVERY_N) {
                out.extend(msp_request(MSP_STATUS, &[]));
            }
            n += 1;
            match tcp.write_all(&out) {
                Ok(()) => {}
                Err(e) if matches!(e.kind(), ErrorKind::WouldBlock | ErrorKind::TimedOut) => {}
                Err(_) => break,
            }
            // The read's timeout paces the loop.
            match tcp.read(&mut buf) {
                Ok(0) => break,
                Ok(k) => {
                    received.extend_from_slice(&buf[..k]);
                    while let Some((command, payload, used)) = next_msp_reply(&received) {
                        if command == MSP_STATUS {
                            if let Some(s) = parse_status(payload) {
                                *status.lock().unwrap() = s;
                            }
                        }
                        received.drain(..used);
                    }
                    if received.len() > 4096 {
                        received.clear();
                    }
                }
                Err(e) if matches!(e.kind(), ErrorKind::WouldBlock | ErrorKind::TimedOut) => {}
                Err(_) => break,
            }
        }
    }
}

/// An MSP v1 request.
pub(crate) fn msp_request(command: u8, payload: &[u8]) -> Vec<u8> {
    let mut frame = vec![b'$', b'M', b'<', payload.len() as u8, command];
    frame.extend_from_slice(payload);
    let sum = frame[3..].iter().fold(0u8, |a, b| a ^ b);
    frame.push(sum);
    frame
}

/// The first whole MSP v1 reply in `data`: its command, its payload and how
/// many bytes it took up to its end (with whatever came before it). A frame
/// that does not add up is passed over.
pub(crate) fn next_msp_reply(data: &[u8]) -> Option<(u8, &[u8], usize)> {
    let mut at = 0;
    loop {
        let start = at + data[at..].windows(3).position(|w| w == b"$M>" || w == b"$M!")?;
        let length = *data.get(start + 3)? as usize;
        let end = start + 6 + length;
        if data.len() < end {
            return None;
        }
        let command = data[start + 4];
        let payload = &data[start + 5..start + 5 + length];
        let sum = payload.iter().fold(length as u8 ^ command, |a, b| a ^ b);
        if sum == data[end - 1] && data[start + 2] == b'>' {
            return Some((command, payload, end));
        }
        at = start + 1;
    }
}

/// Rotorflight's names for what keeps it from arming, by bit
/// (`armingDisableFlagNames` in `fc/runtime_config.c`).
const ARMING_DISABLED: [&str; 27] = [
    "NOGYRO", "FAILSAFE", "RXLOSS", "BADRX", "BOXFAILSAFE", "GOVERNOR", "RPM_SIGNAL", "THROTTLE",
    "ANGLE", "BOOTGRACE", "NOPREARM", "LOAD", "CALIB", "CLI", "CMS", "BST", "MSP", "PARALYZE", "GPS",
    "RESCUE_SW", "RPMFILTER", "REBOOT_REQD", "DSHOT_BBANG", "NO_ACC_CAL", "MOTOR_PROTO", "OVERRIDE",
    "ARMSWITCH",
];

/// What an `MSP_STATUS` reply says: the active modes from byte 6 (armed
/// first, then angle and horizon when there is an accelerometer), then past
/// the profile, the loads and the count of further mode bytes, the flags
/// that keep it from arming.
pub(crate) fn parse_status(p: &[u8]) -> Option<FcStatus> {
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
    let mut message = String::new();
    if !armed && disabled != 0 {
        message.push_str("arming disabled:");
        for (bit, name) in ARMING_DISABLED.iter().enumerate() {
            if disabled & (1 << bit) != 0 {
                let _ = write!(message, " {name}");
            }
        }
    }
    Some(FcStatus { armed: Some(armed), mode: mode.into(), message, waypoint: None })
}

#[cfg(test)]
mod tests {
    use super::*;
    use polot_core::{Airframe, Controls, GpsReading, Reading, State};

    fn heli() -> (DroneParams, Heli) {
        let p = Airframe::Heli.params();
        let h = p.heli.unwrap();
        (p, h)
    }

    fn input<'a>(controls: &'a Controls, state: &'a State) -> FcInput<'a> {
        FcInput {
            controls,
            imu: Reading { gyro: Vec3::new(0.1, 0.2, 0.3), accel: Vec3::new(0.5, 9.8, -1.5) },
            noise: polot_core::SensorNoise::default(),
            vibration_reference: 3400.0,
            state,
            on_ground: false,
            airspeed: 0.0,
            time: 0.0,
            dt: 0.001,
            level: false,
            range: None,
            flow: None,
            gps: GpsReading::default(),
        }
    }

    #[test]
    fn the_sensor_packet_is_in_the_firmwares_frames() {
        let controls = Controls::default();
        let mut state = State::default();
        state.position = Vec3::new(3.0, 10.0, -4.0); // 3 m east, 10 up, 4 north
        state.velocity = Vec3::new(1.0, 2.0, -5.0);
        let p = fdm_packet(&input(&controls, &state), 1.25, 94_500.0);
        assert_eq!(p[0], 1.25);
        // Gyro forward-right-down: our +Z is roll left, +X nose up, +Y nose left.
        assert!((p[1] + 0.3).abs() < 1e-6 && (p[2] - 0.1).abs() < 1e-6 && (p[3] + 0.2).abs() < 1e-6);
        // Level, the accelerometer's 1 g up becomes +1 g on the firmware's
        // Z once it has negated it: we send it negative.
        assert!((p[6] + 9.8).abs() < 1e-5, "{}", p[6]);
        // Level, nose north: no rotation.
        assert!((p[7] - 1.0).abs() < 1e-6 && p[8].abs() < 1e-6 && p[9].abs() < 1e-6 && p[10].abs() < 1e-6);
        // North, east, down.
        assert_eq!(&p[11..17], &[5.0, 1.0, -2.0, 4.0, 3.0, -10.0]);
        assert_eq!(p[17], 94_500.0);
        let bytes = encode_fdm(&input(&controls, &state), 1.25, 94_500.0);
        assert_eq!(bytes.len(), 168);
        assert_eq!(f64::from_le_bytes(bytes[136..144].try_into().unwrap()), 94_500.0);
    }

    /// Roll and pitch as the firmware works them out of the quaternion
    /// (`imuUpdateEulerAngles`), in degrees.
    fn firmware_angles(q: [f64; 4]) -> (f32, f32) {
        let q = Quat::from_xyzw(q[1] as f32, q[2] as f32, q[3] as f32, q[0] as f32);
        let r = Mat3::from_quat(q);
        // rMat[i][j] is row i, column j.
        let m = |i: usize, j: usize| r.col(j)[i];
        let roll = m(2, 1).atan2(m(2, 2)).to_degrees();
        let pitch = (std::f32::consts::FRAC_PI_2 - (-m(2, 0)).acos()).to_degrees();
        (roll, pitch)
    }

    #[test]
    fn the_attitude_reads_as_rotorflights_levelling_wants_it() {
        // Level, nose east: no roll, no pitch.
        let (roll, pitch) = firmware_angles(attitude_flu_nwu(Quat::from_rotation_y(-1.2)));
        assert!(roll.abs() < 0.01 && pitch.abs() < 0.01, "{roll} {pitch}");
        // Banked 20° right (our +Z is roll left): roll +20.
        let (roll, pitch) = firmware_angles(attitude_flu_nwu(Quat::from_rotation_z(-20f32.to_radians())));
        assert!((roll - 20.0).abs() < 0.01 && pitch.abs() < 0.01, "{roll} {pitch}");
        // Nose 20° up (our +X): pitch +20, as found flying it in angle mode.
        let (roll, pitch) = firmware_angles(attitude_flu_nwu(Quat::from_rotation_x(20f32.to_radians())));
        assert!(roll.abs() < 0.01 && (pitch - 20.0).abs() < 0.01, "{roll} {pitch}");
    }

    #[test]
    fn the_rotor_speed_goes_as_electrical_rpm() {
        let (_, h) = heli();
        // 1800 rpm at the rotor, 18 900 at the motor, five pole pairs.
        assert!((motor_erpm(h.headspeed) - 94_500.0).abs() < 1.0);
        assert_eq!(motor_erpm(-1.0), 0.0);
    }

    #[test]
    fn the_sticks_go_in_rotorflights_channel_order() {
        let state = State::default();
        let mut c = Controls { throttle: 0.75, roll: 1.0, pitch: -0.5, yaw: 0.2, armed: false, mode: FlightMode::Acro, ..Controls::default() };
        let rc = rc_channels(&input(&c, &state), true);
        assert_eq!(rc, [2000, 1250, 1000, 1600, 1750, 1000, 1000, 1000]);
        c.armed = true;
        c.mode = FlightMode::Angle;
        // Armed: the throttle (the governor) only once the firmware has.
        assert_eq!(rc_channels(&input(&c, &state), false)[2..7], [1000, 1600, 1750, 2000, 1500]);
        assert_eq!(rc_channels(&input(&c, &state), true)[2], 2000);
    }

    fn servo_packet(motor: f32, servos: [f32; 4]) -> Vec<u8> {
        let mut values = vec![motor, 0.0, 0.0, 0.0];
        values.extend(servos);
        values.extend([0.0; 4 + 5]);
        values.iter().flat_map(|v| v.to_le_bytes()).collect()
    }

    #[test]
    fn the_outputs_map_onto_the_helis_servos() {
        let o = decode_outputs(&servo_packet(0.75, [1400.0, 1750.0, 1500.0, 1300.0])).unwrap();
        assert_eq!(o.motors[0], 0.75);
        // S1 behind, S2 left front, S3 right front, S4 the tail.
        assert_eq!(o.surfaces[SWASH_SERVOS[0]], 0.5);
        assert_eq!(o.surfaces[SWASH_SERVOS[1]], 0.0);
        assert!((o.surfaces[SWASH_SERVOS[2]] + 0.2).abs() < 1e-6);
        assert!((o.surfaces[TAIL_SERVO] + 0.4).abs() < 1e-6);
        // Absent servos stay centred; nothing goes past a full throw.
        let o = decode_outputs(&servo_packet(2.0, [0.0, 2500.0, 0.0, 0.0])).unwrap();
        assert_eq!(o.motors[0], 1.0);
        assert_eq!(o.surfaces[SWASH_SERVOS[0]], 1.0);
        assert_eq!(o.surfaces[SWASH_SERVOS[2]], 0.0);
        assert!(decode_outputs(&[0; 20]).is_none());
    }

    /// Rotorflight's 120° mixer (`mixerUpdateSwash`) with our settings and
    /// servo mapping, against the model's swashplate: full collective is the
    /// collective range, a cyclic input of `max_cyclic` tilts the disc by
    /// that much, the right way.
    #[test]
    fn rotorflights_swash_mix_gives_the_models_throws() {
        let (p, h) = heli();
        let cli = airframe_settings(&p, &h);
        let input = |name: &str| -> (f32, f32, f32) {
            let line = cli.lines().find(|l| l.starts_with(&format!("mixer input {name} "))).unwrap();
            let v: Vec<f32> = line.split(' ').skip(3).map(|x| x.parse().unwrap()).collect();
            (v[0], v[1], v[2])
        };
        let mix = |roll: f32, pitch: f32, coll: f32| {
            // Inputs are clamped to their limits, then scaled by their rates.
            let value = |name: &str, x: f32| {
                let (lo, hi, rate) = input(name);
                (x * 1000.0).clamp(lo, hi) * rate / 1e6
            };
            let (sr, sp, sc) = (value("SR", roll), value("SP", pitch), value("SC", coll));
            let s = [0.5 * sc - sp, 0.5 * sc + 0.866_025_4 * sr + 0.5 * sp, 0.5 * sc - 0.866_025_4 * sr + 0.5 * sp];
            // Servo µs, then the model's servo positions.
            let us = s.map(|x| 1500.0 + 500.0 * x);
            let packet = servo_packet(0.0, [us[0], us[1], us[2], 1500.0]);
            let o = decode_outputs(&packet).unwrap();
            h.unmix(SWASH_SERVOS.map(|i| o.surfaces[i]))
        };
        let (c, f, r) = mix(0.0, 0.0, 1.0);
        assert!((c - h.collective_range).abs() < 0.002 && f.abs() < 1e-4 && r.abs() < 1e-4, "{c} {f} {r}");
        let (c, ..) = mix(0.0, 0.0, -2.0);
        assert!((c + h.collective_range).abs() < 0.002, "{c}");
        // Roll right (positive in Rotorflight) tilts the disc right; past
        // the limit, no more than the head's most.
        let (c, f, r) = mix(2.0, 0.0, 0.0);
        assert!(c.abs() < 1e-4 && f.abs() < 1e-4 && (r - h.max_cyclic).abs() < 0.002, "{c} {f} {r}");
        // Pitch positive is nose down: the disc tilts forward.
        let (c, f, r) = mix(0.0, 0.5, 0.0);
        assert!(c.abs() < 1e-4 && r.abs() < 1e-4 && (f - 6f32.to_radians()).abs() < 0.002, "{c} {f} {r}");
    }

    #[test]
    fn the_settings_follow_the_airframe() {
        let (p, h) = heli();
        let cli = default_cli(&p, &h);
        for want in [
            "aux 0 0 0 1700 2100 0 0",
            "feature GOVERNOR",
            "mixer input SC -1000 1000 1000",
            "mixer input SR -833 833 500",
            "mixer input SP -833 833 -500",
            "mixer input SY -1000 1000 -960",
            "set swash_pitch_limit = 1833",
            "set gov_headspeed = 1800",
            "set main_rotor_gear_ratio = 2,21",
            "set roll_rc_rate = 72",
            "set yaw_rc_rate = 54",
        ] {
            assert!(cli.lines().any(|l| l == want), "missing {want:?} in\n{cli}");
        }
        assert!(!cli.contains('#'), "comments are not sent");
        println!("{cli}");
    }

    #[test]
    fn msp_frames_go_out_and_come_back() {
        let rc = msp_request(MSP_SET_RAW_RC, &[0xdc, 0x05]);
        assert_eq!(rc, [b'$', b'M', b'<', 2, 200, 0xdc, 0x05, 2 ^ 200 ^ 0xdc ^ 0x05]);
        // An acknowledgement, a broken frame, then a status reply.
        let mut data = vec![b'$', b'M', b'>', 0, 200, 200, b'$', b'M', b'>', 1, 9, 9, 0];
        let reply = [b'$', b'M', b'>', 2, MSP_STATUS, 7, 8, 2 ^ MSP_STATUS ^ 7 ^ 8];
        data.extend(reply);
        let (command, payload, used) = next_msp_reply(&data).unwrap();
        assert_eq!((command, payload, used), (200, &[][..], 6));
        let (command, payload, used) = next_msp_reply(&data[6..]).unwrap();
        assert_eq!((command, payload, used), (MSP_STATUS, &[7, 8][..], data.len() - 6));
        assert!(next_msp_reply(&reply[..5]).is_none());
    }

    fn status_payload(sensors: u16, modes: u32, disabled: u32) -> Vec<u8> {
        let mut p = Vec::new();
        p.extend_from_slice(&250u16.to_le_bytes()); // PID loop time
        p.extend_from_slice(&250u16.to_le_bytes()); // gyro loop time
        p.extend_from_slice(&sensors.to_le_bytes());
        p.extend_from_slice(&modes.to_le_bytes());
        p.push(0); // compat: profile
        p.extend_from_slice(&3u16.to_le_bytes()); // load
        p.extend_from_slice(&2u16.to_le_bytes()); // CPU load
        p.push(0); // no more mode bytes
        p.push(27);
        p.extend_from_slice(&disabled.to_le_bytes());
        p.extend_from_slice(&[0, 0, 0, 6, 0, 6, 1, 4]);
        p
    }

    #[test]
    fn msp_status_says_armed_mode_and_why_not() {
        let gyro_acc = 0b10_0001;
        let s = parse_status(&status_payload(gyro_acc, 0b011, 0)).unwrap();
        assert_eq!(s, FcStatus { armed: Some(true), mode: "ANGLE".into(), message: String::new(), waypoint: None });
        let s = parse_status(&status_payload(gyro_acc, 0, 1 << 3 | 1 << 9 | 1 << 26)).unwrap();
        assert_eq!(s.armed, Some(false));
        assert_eq!(s.mode, "ACRO");
        assert_eq!(s.message, "arming disabled: BADRX BOOTGRACE ARMSWITCH");
        assert!(parse_status(&[0; 12]).is_none());
    }
}
