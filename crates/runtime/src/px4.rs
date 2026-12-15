//! Flies the aircraft with real PX4 firmware, running as its SITL build in a
//! child process.
//!
//! PX4 connects to its simulator over TCP (port 4560) and speaks MAVLink:
//! we send it `HIL_SENSOR` (gyro, accelerometer, compass, barometer),
//! `HIL_GPS`, the downward rangefinder as `DISTANCE_SENSOR` and the pilot's
//! sticks as `RC_CHANNELS`; it answers with
//! `HIL_ACTUATOR_CONTROLS`, the motor outputs. PX4 takes its clock from the
//! time stamped on the sensor messages ("lockstep"), so it runs exactly as
//! fast as the sim does. See `src/modules/simulation/simulator_mavlink` in
//! its tree.
//!
//! As with Betaflight, a step does not wait for the answer: it uses the
//! outputs that have arrived since the last one.
//!
//! QGroundControl finds the firmware by itself (UDP 14550).

use std::fs::{self, File};
use std::io::{self, ErrorKind, Read, Write};
use std::net::{TcpListener, TcpStream};
use std::path::PathBuf;
use std::process::{Child, Command, Stdio};

use polot_core::{
    DroneParams, FcInput, FcLinkStats, FlightController, GpsReading, Outputs, PerRotor, Range, Surfaces, AILERON,
    ELEVATOR, MAX_ROTORS, MAX_SURFACES, RUDDER,
};

use polot_core::glam::Vec3;
use crate::betaflight::die_with_parent;
use crate::frames::{geodetic, magnetometer, ned, pressure_at};

const PORT: u16 = 4560;

const HIL_SENSOR: u32 = 107;
const HIL_GPS: u32 = 113;
const RC_CHANNELS: u32 = 65;
const HIL_ACTUATOR_CONTROLS: u32 = 93;
const DISTANCE_SENSOR: u32 = 132;

/// Compass and barometer readings go with every so many of the 1 kHz steps,
/// the sticks and the GPS likewise.
const SLOW_SENSORS_EVERY: u64 = 20;
const RC_EVERY: u64 = 10;
const GPS_EVERY: u64 = 100;
/// The firmware's motor outputs are expected at least this often, in steps.
const OUTPUTS_DUE_WITHIN: u32 = 6;

/// Settings laid over PX4's own for a simulated quad, the same for every
/// airframe: flown in acro from the sticks, armed by a switch, with nothing
/// that would take the sticks away from the pilot. Given to the firmware on
/// every start (its start-up script takes `PX4_PARAM_<name>` from the
/// environment).
const PARAMS: &[(&str, &str)] = &[
    // The sticks come from us as a radio's channels: roll, pitch, throttle,
    // yaw, the arm switch on 5 and a mode switch on 6 that is acro throughout.
    ("COM_RC_IN_MODE", "0"),
    ("RC_CHAN_CNT", "8"),
    ("RC_MAP_ROLL", "1"),
    ("RC_MAP_PITCH", "2"),
    ("RC_MAP_THROTTLE", "3"),
    ("RC_MAP_YAW", "4"),
    ("RC_MAP_ARM_SW", "5"),
    ("RC_MAP_FLTMODE", "6"),
    // Channel 7 stops the motors whatever PX4 thinks, and disarms after 5 s.
    ("RC_MAP_KILL_SW", "7"),
    ("COM_KILL_DISARM", "5"),
    ("COM_FLTMODE1", "6"),
    // Its second position: hold, where the craft keeps its place by itself
    // (the pilot only watching) until a ground station gives it a mission.
    ("COM_FLTMODE2", "4"),
    ("COM_FLTMODE3", "6"),
    // From the middle of the mode switch up: stabilized, PX4's angle mode
    // (the '/' key; it has no horizon mode, and gets stabilized for it).
    ("COM_FLTMODE4", "8"),
    ("COM_FLTMODE5", "8"),
    ("COM_FLTMODE6", "8"),
    ("MAN_ARM_GESTURE", "0"),
    ("MC_AIRMODE", "1"),
    // The throttle stick straight to the motors, not re-centred on a hover.
    ("MPC_THR_CURVE", "1"),
    // The rate loop at the sim's own rate.
    ("IMU_GYRO_RATEMAX", "1000"),
    // Nothing lands, returns or disarms the quad on its own.
    ("COM_DISARM_PRFLT", "-1"),
    ("COM_DISARM_LAND", "-1"),
    ("COM_LOW_BAT_ACT", "0"),
    ("NAV_DLL_ACT", "0"),
    ("NAV_RCL_ACT", "0"),
    ("GF_ACTION", "0"),
];

/// For flying by the rangefinder, not for acro, and so not in `PARAMS`: in
/// PX4's altitude and position modes the height the craft keeps is its
/// height above the ground under it, read by the rangefinder, so that it
/// rises over a hill and sinks into a dip (PX4's own default, 2, does so
/// only while it hovers in place). PX4 takes no mission waypoint at a
/// height above the terrain (`MAV_FRAME_GLOBAL_TERRAIN_ALT` is refused), so
/// this is how it follows the ground. For the autonomy settings.
pub const RANGEFINDER_TERRAIN_PARAMS: &[(&str, &str)] = &[
    ("MPC_ALT_MODE", "1"),
];

/// PX4's stock tune is for a mid-sized camera quad. These are the rate
/// loop's overall gain and integral gain found to fly the 5-inch racer
/// cleanly; every other airframe's are worked out from them, see
/// [`settings_for`].
const RACER_ROLL_PITCH: (f32, f32) = (0.5, 0.6);
const RACER_YAW_GAIN: f32 = 0.8;
/// The most rate-loop gain any airframe is given.
const MOST_GAIN: f32 = 1.6;

/// The parameters for one airframe: where its rotors are and which way they
/// turn, its rates, and the racer's gains scaled by how much less hard its
/// rotors can turn it and how much more slowly they answer.
pub fn settings_for(p: &DroneParams) -> Vec<(String, String)> {
    let mut out: Vec<(String, String)> =
        PARAMS.iter().map(|(name, value)| (name.to_string(), value.to_string())).collect();
    let mut set = |name: String, value: f32| out.push((name, value.to_string()));
    // The rangefinder (see `polot_core::Rangefinder`), halfway down from the
    // centre of mass to the ground: the estimator learns from it how high
    // the ground below is. Its own height it takes from the rangefinder
    // only within a metre of the ground and all but still (PX4 does so up
    // to 5 m and 1 m/s), so that hovering at a mission's waypoint over a
    // slope it does not take the ground's rise for its own sinking: a
    // plan's heights are over the take-off point. Acro uses none of it.
    let below = 0.5 * p.stance();
    set("EKF2_RNG_CTRL".into(), 1.0);
    set("EKF2_RNG_A_HMAX".into(), 1.0);
    set("EKF2_RNG_A_VMAX".into(), 0.1);
    set("EKF2_RNG_POS_Z".into(), below);
    set("EKF2_MIN_RNG".into(), (p.stance() - below).max(0.01));
    if p.is_plane() {
        // A plane, on top of PX4's own simulated one: the motor on output
        // 1, then one servo each for ailerons, elevator and rudder, a
        // positive signal rolling right, raising the nose, swinging it right.
        set("CA_AIRFRAME".into(), 1.0);
        set("CA_ROTOR_COUNT".into(), 1.0);
        set("CA_SV_CS_COUNT".into(), 3.0);
        for (i, (kind, torque)) in [(2.0, "TRQ_R"), (3.0, "TRQ_P"), (4.0, "TRQ_Y")].into_iter().enumerate() {
            set(format!("CA_SV_CS{i}_TYPE"), kind);
            for other in ["TRQ_R", "TRQ_P", "TRQ_Y"] {
                set(format!("CA_SV_CS{i}_{other}"), if other == torque { 1.0 } else { 0.0 });
            }
        }
        for (output, function) in [101.0, 201.0, 202.0, 203.0, 0.0, 0.0, 0.0, 0.0, 0.0].into_iter().enumerate() {
            set(format!("PWM_MAIN_FUNC{}", output + 1), function);
        }
        set("PWM_MAIN_REV".into(), 0.0);
        // Acro: the sticks ask for rates.
        set("FW_ACRO_X_MAX".into(), p.max_rate);
        set("FW_ACRO_Y_MAX".into(), 0.5 * p.max_rate);
        set("FW_ACRO_Z_MAX".into(), 45.0);
        set("FW_AIRSPD_STALL".into(), 8.0);
        set("FW_AIRSPD_MIN".into(), 10.0);
        set("FW_AIRSPD_TRIM".into(), 15.0);
        set("FW_AIRSPD_MAX".into(), 24.0);
        return out;
    }
    let racer = DroneParams::default();
    let weaker = racer.authority() / p.authority();
    let quicker = (racer.motor_lag() / p.motor_lag()).min(1.0);

    // The airframe, in PX4's body axes (forward, right, down), with the
    // rotors in our own order on outputs 1 and up.
    set("CA_AIRFRAME".into(), 0.0);
    set("CA_ROTOR_COUNT".into(), p.rotors() as f32);
    for (i, m) in p.motors.iter().enumerate() {
        set(format!("CA_ROTOR{i}_PX"), -m.position.z);
        set(format!("CA_ROTOR{i}_PY"), m.position.x);
        set(format!("CA_ROTOR{i}_PZ"), -m.position.y);
        // Positive for a propeller turning anticlockwise seen from above.
        set(format!("CA_ROTOR{i}_KM"), -0.05 * m.reaction);
        set(format!("PWM_MAIN_FUNC{}", i + 1), 101.0 + i as f32);
    }

    set("MC_ACRO_R_MAX".into(), p.max_rate);
    set("MC_ACRO_P_MAX".into(), p.max_rate);
    set("MC_ACRO_Y_MAX".into(), 0.75 * p.max_rate);
    let (gain, integral) = RACER_ROLL_PITCH;
    // Not beyond `MOST_GAIN`, though: a craft whose rotors turn it only a
    // tenth as hard as the racer's would get ten times the gain, and with
    // it ten times the gyro's noise on its motors. The hexacopter's ran
    // from stop to stop sixteen times a second, at three times the current.
    set("MC_ROLLRATE_K".into(), (gain * weaker.z * quicker).min(MOST_GAIN));
    set("MC_PITCHRATE_K".into(), (gain * weaker.x * quicker).min(MOST_GAIN));
    set("MC_YAWRATE_K".into(), (RACER_YAW_GAIN * weaker.y * quicker).min(1.5 * MOST_GAIN));
    set("MC_ROLLRATE_I".into(), integral * quicker);
    set("MC_PITCHRATE_I".into(), integral * quicker);
    set("IMU_GYRO_CUTOFF".into(), (80.0 * quicker).max(20.0));

    // For when PX4 flies by itself (hold, a mission, offboard); none of it
    // touches acro. Where this airframe hovers: PX4 takes half throttle and
    // will not learn a hover more than a fifth of the range from what it is
    // told, and the racer hovers at 22 %. And a waypoint's height counts as
    // reached within 3 m, not 0.8: on a slope PX4 comes to each waypoint
    // still settling from the climb, a metre or so off, and at 0.8 it flew
    // past every one, stopped and came back for it.
    set("MPC_THR_HOVER".into(), p.hover_signal().clamp(0.1, 0.8));
    set("NAV_MC_ALT_RAD".into(), 3.0);
    // PX4 keeps what it was once given, between runs: these are its own
    // values, said outright so that nothing tried earlier lingers. (A climb
    // limit of 15 m/s was tried for a fast mission: it shot 15 m over the
    // head of every ramp.)
    for (name, value) in [
        ("MPC_Z_VEL_MAX_UP", 3.0),
        ("MPC_Z_V_AUTO_UP", 3.0),
        ("MPC_Z_VEL_MAX_DN", 1.5),
        ("MPC_Z_V_AUTO_DN", 1.5),
        ("MPC_ACC_HOR", 3.0),
        ("MPC_JERK_AUTO", 4.0),
        ("THR_MDL_FAC", 0.0),
    ] {
        set(name.into(), value);
    }
    // Anything else, or anything otherwise: `POLOT_PX4_SET=NAME=value,NAME=value`.
    if let Ok(more) = std::env::var("POLOT_PX4_SET") {
        for pair in more.split(',') {
            if let Some((name, value)) = pair.split_once('=') {
                out.retain(|(n, _)| n != name.trim());
                out.push((name.trim().to_string(), value.trim().to_string()));
            }
        }
    }
    out
}

pub struct Px4Config {
    /// PX4's SITL build directory (`build/px4_sitl_default` in its tree, see
    /// `scripts/build-px4.sh`), holding `bin/px4` and `etc`.
    pub build: PathBuf,
    /// Where the firmware keeps its saved parameters and logs, in a folder
    /// for each airframe.
    pub workdir: PathBuf,
    /// The airframe it is to fly.
    pub params: DroneParams,
}

pub struct Px4Sitl {
    child: Child,
    listener: TcpListener,
    link_to: Option<TcpStream>,
    /// Bytes received and not yet made sense of.
    pending: Vec<u8>,
    /// Last motor signals received, 0..1, in our order.
    motors: PerRotor,
    rotors: usize,
    /// Control surface positions, on a plane.
    surfaces: Surfaces,
    plane: bool,
    /// Our own clock for the firmware: sim time starts again on a reset.
    time: f64,
    steps: u64,
    sequence: u8,
    /// Steps since the firmware last sent motor outputs.
    since_outputs: u32,
    link: FcLinkStats,
    /// For the barometer's and the compass's noise.
    noise: u64,
    /// The accelerometer's and the gyro's last readings, newest last.
    recent: [(Vec3, Vec3); IMU_SPAN],
    /// With the pilot only watching: has it flown, and how many steps it
    /// has since stood still on the ground.
    flown: bool,
    down_for: u32,
    /// Was the pilot's arm switch on at the last step, and the steps left
    /// for which PX4's kill switch is held.
    was_armed: bool,
    kill: u32,
    /// Have the motors turned since the pilot armed: only then is there
    /// anything for the kill switch to stop.
    ran: bool,
    /// Steps left for which the arm switch is still sent low after the
    /// kill switch was let go, see `REARM_STEPS`.
    hold_arm: u32,
}

/// Stopping PX4's motors for certain. Its arm switch going low only asks: in
/// a mission PX4 refuses until it has found for itself that it has landed
/// ("Disarming denied: not landed"), and standing armed on the ground it
/// winds itself up, goes to a failsafe and drags the craft away. Its kill
/// switch (channel 7) stops the motors whatever it thinks, and held for five
/// seconds disarms. It is held for `KILL_STEPS`:
/// - when the pilot's arm switch goes off, as on every other controller
///   here, in any mode and in the air too, until it goes on again;
/// - with the pilot only watching, `DISARM_LANDED_AFTER` steps after the
///   craft has come to rest on the ground from a flight: PX4 as it comes
///   disarms two seconds after a landing, which we have off so that a pilot
///   resting on the ground is not disarmed under their thumbs.
const DISARM_LANDED_AFTER: u32 = 2000;
const KILL_STEPS: u32 = 7000;
/// While the kill switch is held PX4 fails its checks before arming ("Kill
/// switch engaged"), and it takes a moment to see it let go: armed in the
/// same instant, it refuses. So the pilot's arm switch reaches it this many
/// steps after the kill switch is let go.
const REARM_STEPS: u32 = 500;

/// PX4 reads its inertial sensors 250 times a second and takes each reading
/// to stand for the whole 4 ms since the last; we step, and send, 1000 times
/// a second. So it saw one reading in four and never the other three: the
/// jolt of a touchdown, one step long, mostly passed it by, and it went on
/// believing it was sinking through the ground at the speed of its descent,
/// its estimate of speed and of level running away from there. What it is
/// sent is therefore the mean of the last four steps, which whichever
/// reading it takes sums to what the craft really did.
const IMU_SPAN: usize = 4;

/// How unsteady the barometer and the compass read: a real one is never
/// still. PX4 takes a sensor whose value does not change for dead ("BARO #0
/// failed: STALE!"), and with the craft standing on the ground ours did not
/// change at all: after a landing it lost its height, took the craft for
/// flying again and dragged it along the ground. Metres of height, and gauss.
const BARO_NOISE_M: f64 = 0.06;
const COMPASS_NOISE: f32 = 0.002;

impl Px4Sitl {
    pub fn launch(config: &Px4Config) -> io::Result<Self> {
        let binary = config.build.join("bin/px4");
        if !binary.is_file() {
            return Err(io::Error::new(
                ErrorKind::NotFound,
                format!("PX4 SITL not found at {} (run scripts/build-px4.sh)", binary.display()),
            ));
        }
        let workdir = config.workdir.join(config.params.airframe.key());
        fs::create_dir_all(&workdir)?;

        // Listen before starting the firmware, which connects to us: a
        // second instance fails here.
        let listener = TcpListener::bind(("127.0.0.1", PORT))?;
        listener.set_nonblocking(true)?;

        let log = File::create(workdir.join("sitl.log"))?;
        let mut command = Command::new(&binary);
        command
            .current_dir(&workdir)
            // No shell on the terminal: it runs as a daemon.
            .arg("-d")
            .arg(config.build.join("etc"))
            .args(["-s", "etc/init.d-posix/rcS"])
            .arg("-w")
            .arg(&workdir)
            .env("PX4_SIM_MODEL", if config.params.is_plane() { "gazebo-classic_plane" } else { "none_iris" })
            .stdin(Stdio::null())
            .stdout(log.try_clone()?)
            .stderr(log);
        for (name, value) in settings_for(&config.params) {
            command.env(format!("PX4_PARAM_{name}"), value);
        }
        die_with_parent(&mut command);
        let child = command.spawn()?;

        Ok(Self {
            child,
            listener,
            link_to: None,
            pending: Vec::with_capacity(4096),
            motors: [0.0; MAX_ROTORS],
            rotors: config.params.rotors(),
            surfaces: [0.0; MAX_SURFACES],
            plane: config.params.is_plane(),
            time: 1.0,
            steps: 0,
            sequence: 0,
            since_outputs: 0,
            link: FcLinkStats::default(),
            noise: 0x2545_F491_4F6C_DD1D,
            recent: [(Vec3::ZERO, Vec3::ZERO); IMU_SPAN],
            flown: false,
            down_for: 0,
            was_armed: false,
            kill: 0,
            ran: false,
            hold_arm: 0,
        })
    }

    fn connect(&mut self) {
        if let Ok((stream, _)) = self.listener.accept() {
            let _ = stream.set_nodelay(true);
            let _ = stream.set_nonblocking(true);
            self.link_to = Some(stream);
            self.pending.clear();
        }
    }

    /// Read what the firmware has sent; true if there were motor outputs.
    fn receive_motors(&mut self) -> bool {
        let Some(stream) = self.link_to.as_mut() else {
            return false;
        };
        let mut buf = [0u8; 4096];
        loop {
            match stream.read(&mut buf) {
                Ok(0) => {
                    // The firmware has gone.
                    self.link_to = None;
                    self.motors = [0.0; MAX_ROTORS];
                    return false;
                }
                Ok(n) => self.pending.extend_from_slice(&buf[..n]),
                Err(_) => break,
            }
        }
        let mut got = false;
        let mut at = 0;
        while let Some((id, payload, next)) = next_frame(&self.pending, at) {
            if id == HIL_ACTUATOR_CONTROLS {
                // A time and flags, then sixteen outputs. MAVLink cuts
                // zeros off the end, so some may be missing.
                let control = |i: usize| match payload.get(16 + i * 4..20 + i * 4) {
                    Some(b) => f32::from_le_bytes([b[0], b[1], b[2], b[3]]),
                    None => 0.0,
                };
                for (i, motor) in self.motors.iter_mut().enumerate().take(self.rotors) {
                    let signal = control(i);
                    *motor = if signal.is_finite() { signal.clamp(0.0, 1.0) } else { 0.0 };
                }
                if self.plane {
                    for (surface, output) in [(AILERON, 1), (ELEVATOR, 2), (RUDDER, 3)] {
                        let signal = control(output);
                        self.surfaces[surface] = if signal.is_finite() { signal.clamp(-1.0, 1.0) } else { 0.0 };
                    }
                }
                got = true;
            }
            at = next;
        }
        self.pending.drain(..at);
        got
    }

    fn send(&mut self, id: u32, extra: u8, payload: &[u8]) {
        let frame = frame(self.sequence, id, extra, payload);
        self.sequence = self.sequence.wrapping_add(1);
        if let Some(stream) = self.link_to.as_mut() {
            // A full buffer means the firmware is not keeping up: the
            // message is dropped, and the next one carries the time on.
            let _ = stream.write(&frame);
        }
    }

    /// Roughly normal, zero mean, unit variance; the same run after run.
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

    fn send_sensors(&mut self, input: &FcInput) {
        let s = input.state;
        let time_us = (self.time * 1e6) as u64;
        let altitude = geodetic(s.position).2;

        let slow = self.steps.is_multiple_of(SLOW_SENSORS_EVERY);
        let mut p = Vec::with_capacity(65);
        p.extend_from_slice(&time_us.to_le_bytes());
        let mut mag = magnetometer(s.rotation);
        let mut heard = altitude;
        if slow {
            // The slow sensors, each time they are read afresh.
            for axis in &mut mag {
                *axis += COMPASS_NOISE * self.jitter() as f32;
            }
            heard += BARO_NOISE_M * self.jitter();
        }
        self.recent.rotate_left(1);
        self.recent[IMU_SPAN - 1] = (input.imu.accel, input.imu.gyro);
        // Before there are four of them, the newest stands for the rest.
        let have = (self.steps as usize).clamp(1, IMU_SPAN);
        let (mut accel, mut gyro) = (Vec3::ZERO, Vec3::ZERO);
        for (a, g) in &self.recent[IMU_SPAN - have..] {
            accel += *a / have as f32;
            gyro += *g / have as f32;
        }
        let values = [ned(accel), ned(gyro), mag];
        for value in values.iter().flatten() {
            p.extend_from_slice(&value.to_le_bytes());
        }
        // Pressure in hectopascal, the pressure across a pitot tube at this
        // airspeed, the height the pressure stands for, and the air's
        // temperature.
        let pitot = 0.5 * 1.225 * input.airspeed.max(0.0).powi(2) / 100.0;
        for value in [(pressure_at(heard) / 100.0) as f32, pitot, heard as f32, 25.0] {
            p.extend_from_slice(&value.to_le_bytes());
        }
        // Which of them are fresh: accelerometer and gyro always, compass
        // and barometer (pressure, its height, temperature) now and then,
        // and on a plane the pitot tube with them.
        let pitot_too = if self.plane { 0b100_0000_0000 } else { 0 };
        let fresh: u32 = if slow { 0b1_1011_1111_1111 | pitot_too } else { 0b11_1111 };
        p.extend_from_slice(&fresh.to_le_bytes());
        p.push(0);
        self.send(HIL_SENSOR, 108, &p);

        if let Some(range) = input.range {
            self.send(DISTANCE_SENSOR, 85, &distance_sensor(time_us, range));
        }

        // The GPS: the ideal one at our own rate, the realistic one as its
        // fixes arrive (see `polot_core::gps`), a lost fix said as none.
        let gps = input.gps;
        if if gps.realistic { gps.fresh } else { self.steps.is_multiple_of(GPS_EVERY) } {
            self.send(HIL_GPS, 124, &hil_gps(time_us, &gps));
        }

        if self.steps.is_multiple_of(RC_EVERY) {
            let mut p = Vec::with_capacity(42);
            p.extend_from_slice(&((time_us / 1000) as u32).to_le_bytes());
            let mut channels = rc_channels(input);
            if self.kill > 0 {
                channels[6] = 2000;
            }
            if self.kill > 0 || self.hold_arm > 0 {
                channels[4] = 1000;
            }
            for i in 0..18 {
                let value = channels.get(i).copied().unwrap_or(u16::MAX);
                p.extend_from_slice(&value.to_le_bytes());
            }
            p.extend_from_slice(&[channels.len() as u8, 200]);
            self.send(RC_CHANNELS, 118, &p);
        }
    }
}

impl FlightController for Px4Sitl {
    fn step(&mut self, input: &FcInput) -> Outputs {
        self.time += input.dt as f64;
        self.steps += 1;
        if self.link_to.is_none() {
            self.connect();
        }
        // PX4 puts out its motor signals every few of our steps (250 times
        // a second): a step counts as missed only when they are overdue.
        self.link.steps += 1;
        if self.receive_motors() {
            self.since_outputs = 0;
        } else {
            self.since_outputs += 1;
            if self.since_outputs > OUTPUTS_DUE_WITHIN {
                self.link.missed += 1;
            }
        }
        self.send_sensors(input);
        self.kill = self.kill.saturating_sub(1);
        self.hold_arm = self.hold_arm.saturating_sub(1);
        let armed = input.controls.armed;
        let turning = self.motors.iter().any(|m| *m > 0.0);
        self.ran |= armed && turning;
        if self.was_armed && !armed {
            // Only if PX4 had armed: switched off while it still boots and
            // refuses to arm, there is nothing to stop, and a kill switch
            // held would only make it refuse the next try too.
            if self.ran {
                self.kill = KILL_STEPS;
            }
            self.ran = false;
        } else if armed && !self.was_armed && self.kill > 0 {
            // The pilot arms again: let go of the kill switch, and arm a
            // moment later, once PX4 has seen it go.
            (self.kill, self.hold_arm) = (0, REARM_STEPS);
        }
        self.was_armed = armed;
        let watched = input.controls.mode == polot_core::FlightMode::ViewOnly;
        if !watched {
            (self.flown, self.down_for) = (false, 0);
        } else if !input.on_ground {
            (self.flown, self.down_for) = (true, 0);
        } else if self.flown && turning && self.kill == 0 && input.state.velocity.length() < 0.1 {
            self.down_for += 1;
            if self.down_for >= DISARM_LANDED_AFTER {
                (self.flown, self.down_for, self.kill) = (false, 0, KILL_STEPS);
            }
        } else {
            self.down_for = 0;
        }
        Outputs { motors: self.motors, surfaces: self.surfaces }
    }

    fn reset(&mut self) {
        // The firmware carries on, as if the quad were carried back to the
        // start: the arm switch going low disarms it.
    }

    fn name(&self) -> &str {
        "PX4 SITL"
    }

    fn take_link_stats(&mut self) -> Option<FcLinkStats> {
        Some(std::mem::take(&mut self.link))
    }
}

impl Drop for Px4Sitl {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

/// The rangefinder's reading as `DISTANCE_SENSOR`: a lidar of 0.1 to 40 m
/// looking down (`MAV_SENSOR_ROTATION_PITCH_270`). Out of its reach it
/// sends a distance outside those limits and no signal, as a real one does.
fn distance_sensor(time_us: u64, range: Range) -> Vec<u8> {
    const MIN_CM: u16 = 10;
    const MAX_CM: u16 = 4000;
    let (cm, quality) = match range {
        Range::Measured(d) => (((d * 100.0).round() as u16).clamp(MIN_CM, MAX_CM), 100u8),
        Range::TooNear => (0, 1),
        Range::TooFar => (MAX_CM + 100, 1),
    };
    let mut p = Vec::with_capacity(39);
    p.extend_from_slice(&((time_us / 1000) as u32).to_le_bytes());
    for value in [MIN_CM, MAX_CM, cm] {
        p.extend_from_slice(&value.to_le_bytes());
    }
    // A laser, the first, looking down, and its variance in cm² (3 cm).
    p.extend_from_slice(&[0, 0, 25, 9]);
    // A beam two degrees wide, no quaternion (the orientation says it all).
    let beam = 2f32.to_radians();
    for value in [beam, beam, 0.0, 0.0, 0.0, 0.0] {
        p.extend_from_slice(&value.to_le_bytes());
    }
    p.push(quality);
    p
}

/// A `HIL_GPS` message's payload: what the receiver reports at `time_us`.
fn hil_gps(time_us: u64, gps: &GpsReading) -> Vec<u8> {
    let (latitude, longitude, altitude) = geodetic(gps.position);
    let v = ned(gps.velocity);
    let cm = |x: f32| (x * 100.0).round().clamp(-32000.0, 32000.0) as i16;
    let ground = (v[0] * v[0] + v[1] * v[1]).sqrt();
    let course = v[1].atan2(v[0]).to_degrees().rem_euclid(360.0);
    let mut p = Vec::with_capacity(39);
    p.extend_from_slice(&time_us.to_le_bytes());
    p.extend_from_slice(&((latitude * 1e7).round() as i32).to_le_bytes());
    p.extend_from_slice(&((longitude * 1e7).round() as i32).to_le_bytes());
    p.extend_from_slice(&((altitude * 1e3).round() as i32).to_le_bytes());
    // Accuracy across and up, cm.
    let accuracy = |m: f32| (m * 100.0).round().clamp(0.0, 9999.0) as u16;
    p.extend_from_slice(&accuracy(gps.eph).to_le_bytes());
    p.extend_from_slice(&accuracy(gps.epv).to_le_bytes());
    p.extend_from_slice(&((ground * 100.0).round().min(65000.0) as u16).to_le_bytes());
    for value in v {
        p.extend_from_slice(&cm(value).to_le_bytes());
    }
    p.extend_from_slice(&((course * 100.0).round() as u16).to_le_bytes());
    // The fix (3D, 2D or none) and the satellites it is on.
    p.extend_from_slice(&[gps.fix.number(), gps.satellites, 0]);
    p.extend_from_slice(&0u16.to_le_bytes());
    p
}

/// RC channels in microseconds: roll, pitch, throttle, yaw, the arm switch,
/// and a mode switch left in the middle.
fn rc_channels(input: &FcInput) -> [u16; 8] {
    let c = input.controls;
    let stick = |v: f32| (1500.0 + 500.0 * v.clamp(-1.0, 1.0)).round() as u16;
    let mut channels = [1500u16; 8];
    channels[0] = stick(c.roll);
    channels[1] = stick(c.pitch);
    channels[2] = (1000.0 + 1000.0 * c.throttle.clamp(0.0, 1.0)).round() as u16;
    channels[3] = stick(c.yaw);
    channels[4] = if c.armed { 2000 } else { 1000 };
    // The mode switch: its first position of six, its second or its fourth.
    // PX4 takes a mode from the switch only when the switch moves, so a
    // mode set from a ground station while the pilot only watches stands.
    channels[5] = match c.mode {
        polot_core::FlightMode::Acro => 1083,
        polot_core::FlightMode::ViewOnly => 1250,
        polot_core::FlightMode::Angle | polot_core::FlightMode::Horizon => 1583,
    };
    channels
}

/// MAVLink's checksum (CRC-16/MCRF4XX), carried on from `crc`.
pub(crate) fn checksum(data: &[u8], mut crc: u16) -> u16 {
    for &byte in data {
        let mut tmp = byte ^ (crc & 0xFF) as u8;
        tmp ^= tmp << 4;
        crc = (crc >> 8) ^ ((tmp as u16) << 8) ^ ((tmp as u16) << 3) ^ ((tmp as u16) >> 4);
    }
    crc
}

/// One MAVLink 2 frame from system 1, component 51 (a simulator's).
fn frame(sequence: u8, id: u32, extra: u8, payload: &[u8]) -> Vec<u8> {
    let mut out = Vec::with_capacity(12 + payload.len());
    out.extend_from_slice(&[0xFD, payload.len() as u8, 0, 0, sequence, 1, 51]);
    out.extend_from_slice(&id.to_le_bytes()[..3]);
    out.extend_from_slice(payload);
    let crc = checksum(&[extra], checksum(&out[1..], 0xFFFF));
    out.extend_from_slice(&crc.to_le_bytes());
    out
}

/// The next whole MAVLink frame (of either version) in `data` from `at`:
/// its message, its payload, and where the one after it starts. `None` when
/// what is left is not a whole frame yet.
pub(crate) fn next_frame(data: &[u8], mut at: usize) -> Option<(u32, &[u8], usize)> {
    loop {
        // Anything that is not the start of a frame is skipped.
        while at < data.len() && data[at] != 0xFD && data[at] != 0xFE {
            at += 1;
        }
        let rest = &data[at..];
        if rest.len() < 8 {
            return None;
        }
        let length = rest[1] as usize;
        let (header, id, signed) = if rest[0] == 0xFD {
            if rest.len() < 10 {
                return None;
            }
            let id = u32::from_le_bytes([rest[7], rest[8], rest[9], 0]);
            (10, id, rest[2] & 1 != 0)
        } else {
            (6, rest[5] as u32, false)
        };
        let whole = header + length + 2 + if signed { 13 } else { 0 };
        if rest.len() < whole {
            return None;
        }
        return Some((id, &rest[header..header + length], at + whole));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_frame_reads_back() {
        let payload = [7u8; 81];
        let sent = frame(3, HIL_ACTUATOR_CONTROLS, 47, &payload);
        let mut stream = vec![0x00, 0x11];
        stream.extend_from_slice(&sent);
        let (id, got, next) = next_frame(&stream, 0).expect("a whole frame");
        assert_eq!(id, HIL_ACTUATOR_CONTROLS);
        assert_eq!(got, &payload);
        assert_eq!(next, stream.len());
        // Half a frame is left for later.
        assert!(next_frame(&stream[..stream.len() - 3], 0).is_none());
    }

    /// The ideal GPS is sent exactly as it was before there was a choice:
    /// the payload built here as it then was.
    #[test]
    fn the_ideal_gps_is_sent_as_it_always_was() {
        let state = polot_core::State {
            position: Vec3::new(12.5, 31.25, -250.75),
            velocity: Vec3::new(-3.5, 1.25, 7.0),
            ..polot_core::State::default()
        };
        let time_us = 123_456_789u64;
        let (latitude, longitude, altitude) = geodetic(state.position);
        let v = ned(state.velocity);
        let cm = |x: f32| (x * 100.0).round().clamp(-32000.0, 32000.0) as i16;
        let ground = (v[0] * v[0] + v[1] * v[1]).sqrt();
        let course = v[1].atan2(v[0]).to_degrees().rem_euclid(360.0);
        let mut p = Vec::with_capacity(39);
        p.extend_from_slice(&time_us.to_le_bytes());
        p.extend_from_slice(&((latitude * 1e7).round() as i32).to_le_bytes());
        p.extend_from_slice(&((longitude * 1e7).round() as i32).to_le_bytes());
        p.extend_from_slice(&((altitude * 1e3).round() as i32).to_le_bytes());
        p.extend_from_slice(&30u16.to_le_bytes());
        p.extend_from_slice(&40u16.to_le_bytes());
        p.extend_from_slice(&((ground * 100.0).round().min(65000.0) as u16).to_le_bytes());
        for value in v {
            p.extend_from_slice(&cm(value).to_le_bytes());
        }
        p.extend_from_slice(&((course * 100.0).round() as u16).to_le_bytes());
        p.extend_from_slice(&[3, 12, 0]);
        p.extend_from_slice(&0u16.to_le_bytes());
        assert_eq!(hil_gps(time_us, &GpsReading::ideal(&state)), p);
    }

    #[test]
    fn a_lost_fix_is_sent_as_none() {
        let lost = GpsReading { eph: 99.99, epv: 99.99, satellites: 2, realistic: true, ..GpsReading::default() };
        let p = hil_gps(0, &lost);
        // Fix type, satellites; accuracy across and up, cm.
        assert_eq!(&p[34..36], &[0, 2]);
        assert_eq!(u16::from_le_bytes([p[20], p[21]]), 9999);
        assert_eq!(u16::from_le_bytes([p[22], p[23]]), 9999);
    }

    #[test]
    fn the_rangefinder_reads_in_centimetres() {
        let p = distance_sensor(2_500_000, Range::Measured(3.456));
        assert_eq!(p.len(), 39);
        assert_eq!(u32::from_le_bytes([p[0], p[1], p[2], p[3]]), 2500);
        assert_eq!(u16::from_le_bytes([p[8], p[9]]), 346);
        assert_eq!(p[12], 25);
        assert_eq!(p[38], 100);
        let far = distance_sensor(0, Range::TooFar);
        assert!(u16::from_le_bytes([far[8], far[9]]) > 4000 && far[38] == 1);
    }

    #[test]
    fn the_checksum_is_mavlinks() {
        // A heartbeat (MAVLink 1, sequence 0, system 1, component 1) and
        // its checksum with the message's seed of 50, as worked out by the
        // reference routine that also gives the published seeds of the
        // messages used here.
        let body = [9u8, 0, 1, 1, 0, 0, 0, 0, 0, 2, 3, 81, 4, 3];
        let crc = checksum(&[50], checksum(&body, 0xFFFF));
        assert_eq!(crc.to_le_bytes(), [0x7D, 0xDD]);
    }
}
