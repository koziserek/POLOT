//! Flies the aircraft with real ArduPilot firmware (ArduCopter, or ArduPlane
//! for a plane), running as its SITL build in a child process.
//!
//! ArduPilot is started with `--model JSON`, its interface for outside
//! simulators (`libraries/SITL/SIM_JSON.cpp` in its tree): it sends its
//! motor outputs as a small binary packet over UDP and waits for a line of
//! JSON with the sensors' readings (the downward rangefinder's as `rng_1`),
//! the pilot's sticks and the time. Its
//! clock is the time we send, so it runs exactly as fast as the sim does.
//!
//! As with Betaflight, a step does not wait for the answer: it uses the
//! motor packet that has arrived since the last one, a steady delay of one
//! step.
//!
//! Its telemetry goes to UDP 127.0.0.1:14550, where QGroundControl and
//! Mission Planner listen by default. A second MAVLink link, its SERIAL1,
//! goes to UDP 14570, where we hear whether it has armed, its flight mode
//! and why it would not arm.

use std::fmt::Write as _;
use std::fs::{self, File};
use std::io::{self, ErrorKind};
use std::net::{SocketAddr, UdpSocket};
use std::path::PathBuf;
use std::process::{Child, Command, Stdio};

use polot_core::{
    DroneParams, FcInput, FcLinkStats, FcStatus, FlightController, Layout, Outputs, PerRotor, PlaneTune, Range, Surfaces,
    AILERON, ELEVATOR, MAX_ROTORS, MAX_SURFACES, RUDDER, SPOILER, SWASH_SERVOS, TAIL_SERVO,
};

use polot_core::glam::{EulerRot, Quat};
use crate::ardupilot_gps::GpsLink;

use crate::betaflight::die_with_parent;
use crate::mavlink::{Autopilot, Watch};
use crate::frames::{attitude_ned, ned, HOME_ALTITUDE, HOME_LATITUDE, HOME_LONGITUDE};

/// Where ArduPilot sends its motor outputs (its `--sim-port-out`).
const PORT: u16 = 9202;
const SERVO_MAGIC_16: u16 = 18458;
const SERVO_MAGIC_32: u16 = 29569;
/// Where its second MAVLink link sends: its heartbeat and warnings are
/// heard there.
const STATUS_PORT: u16 = 14570;
/// The mode and warnings are taken in every so many steps.
const STATUS_EVERY: u32 = 50;

/// Settings laid over ArduCopter's own defaults for a simulated copter, the
/// same for every airframe: flown in acro, armed by a switch, with nothing
/// that would take the sticks away from the pilot.
const DEFAULTS: &str = "\
# The mode switch (channel 5): acro low, then loiter (the pilot only
# watching: it keeps its place until a ground station says otherwise),
# stabilize from its middle up (the '/' key; ArduCopter has no horizon
# mode, and gets stabilize for it).
FLTMODE1 1
FLTMODE2 5
FLTMODE3 1
FLTMODE4 0
FLTMODE5 0
FLTMODE6 0
# Arm and disarm on channel 7.
RC7_OPTION 153
# The sim's sensors are ideal: no pre-arm checks to wait for.
ARMING_SKIPCHK -1
# Nothing lands or returns the aircraft on its own.
FS_THR_ENABLE 0
FS_GCS_ENABLE 0
FS_EKF_ACTION 0
FS_CRASH_CHECK 0
DISARM_DELAY 0
# Acro without self-levelling, rates held with the throttle low.
ACRO_TRAINER 0
ACRO_OPTIONS 1
ACRO_RP_EXPO 0.3
ACRO_Y_EXPO 0.3
# A low idle, and the ESC signal straight from the thrust asked for.
MOT_SPIN_ARM 0.04
MOT_SPIN_MIN 0.05
MOT_THST_EXPO 0
SCHED_LOOP_RATE 400
ATC_RATE_FF_ENAB 1
";

/// Settings laid over ArduPlane's own defaults for a simulated plane: flown
/// in acro (the sticks ask for rates of roll and pitch), armed by a switch, the throttle and the
/// rudder the pilot's own.
const PLANE_DEFAULTS: &str = "\
# Every position of the mode switch is acro.
FLTMODE1 4
FLTMODE2 4
FLTMODE3 4
FLTMODE4 4
FLTMODE5 4
FLTMODE6 4
# Rates alone: it does not steer back to an attitude it remembers, which
# off a catapult would be the one it stood in on the ground.
ACRO_LOCKING 0
# Arm and disarm on channel 7.
RC7_OPTION 153
ARMING_RUDDER 0
# The sim's sensors are ideal: no pre-arm checks to wait for.
ARMING_SKIPCHK -1
# Nothing turns the plane round or lands it on its own.
THR_FAILSAFE 0
FS_SHORT_ACTN 3
FS_LONG_ACTN 0
FS_GCS_ENABL 0
STALL_PREVENTION 0
# Aileron, elevator, throttle, rudder.
SERVO1_FUNCTION 4
SERVO2_FUNCTION 19
SERVO3_FUNCTION 70
SERVO4_FUNCTION 21
THR_MIN 0
THR_SLEWRATE 0
";

/// Settings laid over ArduCopter's own for a simulated traditional
/// helicopter (`copter-heli.parm`), the same way as for the multirotors:
/// the mode switch, the arm switch on channel 7, nothing that takes the
/// aircraft away from the pilot. The rotor is started by the motor
/// interlock on channel 8, which we raise once the firmware has armed.
const HELI_DEFAULTS: &str = "\
# The mode switch (channel 5): acro low, loiter for watching, stabilize
# from its middle up.
FLTMODE1 1
FLTMODE2 5
FLTMODE3 1
FLTMODE4 0
FLTMODE5 0
FLTMODE6 0
# Arm and disarm on channel 7; the motor interlock (the rotor turning) on
# channel 8.
RC7_OPTION 153
RC8_OPTION 32
ARMING_SKIPCHK -1
FS_THR_ENABLE 0
FS_GCS_ENABLE 0
FS_EKF_ACTION 0
FS_CRASH_CHECK 0
DISARM_DELAY 0
ACRO_TRAINER 0
ACRO_OPTIONS 1
SCHED_LOOP_RATE 400
ATC_RATE_FF_ENAB 1
# Outputs 1 to 3 the swashplate servos (CCPM 120: left front, right front,
# behind), 4 the tail pitch servo, 8 the ESC with its governor.
SERVO1_FUNCTION 33
SERVO2_FUNCTION 34
SERVO3_FUNCTION 35
SERVO4_FUNCTION 36
SERVO8_FUNCTION 31
SERVO4_MIN 1000
SERVO4_MAX 2000
SERVO4_TRIM 1500
SERVO8_MIN 1000
SERVO8_MAX 2000
H_SW_TYPE 3
H_SW_COL_DIR 0
H_SW_LIN_SVO 0
H_FLYBAR_MODE 0
# The tail: a servo, no gyro of its own; the tail rotor is set up to hold
# the heading in the hover with the servo centred, so no collective to yaw
# mixing.
H_TAIL_TYPE 0
H_COL2YAW 0
# The ESC's governor holds the headspeed at the setpoint (75%: 1800 rpm).
H_RSC_MODE 2
H_RSC_SETPOINT 75
H_RSC_IDLE 0
H_RSC_RAMP_TIME 3
H_RSC_RUNUP_TIME 6
# The collective as the built-in controller has it: the stick from end to
# end, straight, in stabilize as in acro.
IM_STB_COL_1 0
IM_STB_COL_2 40
IM_STB_COL_3 60
IM_STB_COL_4 100
IM_ACRO_COL_EXP 0
";

/// The parameters for the helicopter: its collective and cyclic throws
/// (servo signal per degree of blade pitch, from the airframe), the hover,
/// and rate gains worked out from how the disc moves the body.
fn heli_settings(p: &DroneParams, h: &polot_core::Heli) -> String {
    let mut s = String::from(HELI_DEFAULTS);
    s.push_str(&rangefinder_settings(p));
    let mut set = |name: &str, value: f32| {
        let _ = writeln!(s, "{name} {value}");
    };
    set("FRAME_CLASS", 6.0);
    // A servo signal of +-500 us is +-servo_pitch of blade pitch.
    let range = h.collective_range;
    let us = |pitch: f32| 1500.0 + 500.0 * pitch / h.servo_pitch;
    set("H_COL_MIN", us(-range).round());
    set("H_COL_MAX", us(range).round());
    set("H_COL_ANG_MIN", -range.to_degrees());
    set("H_COL_ANG_MAX", range.to_degrees());
    set("H_COL_ZERO_THRST", 0.0);
    set("H_COL_LAND_MIN", -2.0);
    set("H_COL_HOVER", 0.5 + 0.5 * h.trim.collective / range);
    // A full roll or pitch output moves the servos by 0.9 of their throw
    // (ArduPilot's mixer): cap it at the head's most cyclic.
    let full = 0.9 * h.servo_pitch;
    set("H_CYC_MAX", (4500.0 * h.max_cyclic / full).round());
    // The tail rotor pushes the helicopter sideways: it hangs a little to
    // the right to hold its place (centidegrees).
    set("ATC_HOVR_ROL_TRM", (h.trim.bank.to_degrees() * 100.0).round());
    set("ACRO_RP_RATE", p.max_rate);
    set("ACRO_Y_RATE", 0.75 * p.max_rate);
    set("INS_GYRO_FILTER", 40.0);
    // Feed-forward: the disc tilt that the hub's lag takes away at a rate
    // of turn, in units of full cyclic; then the correction, scaled by the
    // body's inertia over the hub's stiffness, softer than the built-in
    // controller's for ArduPilot's slower loop.
    for (axis, inertia) in [("RLL", p.inertia.z), ("PIT", p.inertia.x)] {
        let per_unit = full;
        let kp = 12.0 * inertia / h.hub_stiffness / per_unit;
        set(&format!("ATC_RAT_{axis}_FF"), h.flap_time / per_unit);
        set(&format!("ATC_RAT_{axis}_P"), kp);
        set(&format!("ATC_RAT_{axis}_I"), 6.0 * kp);
        set(&format!("ATC_RAT_{axis}_D"), 0.0);
        set(&format!("ATC_RAT_{axis}_IMAX"), 0.4);
        set(&format!("ATC_RAT_{axis}_ILMI"), 0.0);
        set(&format!("ATC_RAT_{axis}_FLTT"), 20.0);
        set(&format!("ATC_RAT_{axis}_FLTE"), 0.0);
        set(&format!("ATC_RAT_{axis}_FLTD"), 0.0);
        set(&format!("ATC_ANG_{axis}_P"), 4.5);
    }
    set("ATC_RAT_YAW_P", 0.2);
    set("ATC_RAT_YAW_I", 0.4);
    set("ATC_RAT_YAW_D", 0.0);
    set("ATC_RAT_YAW_FF", 0.0);
    set("ATC_RAT_YAW_IMAX", 0.6);
    set("ATC_RAT_YAW_FLTT", 20.0);
    set("ATC_RAT_YAW_FLTE", 0.0);
    set("ATC_ANG_YAW_P", 4.5);
    set("ATC_INPUT_TC", 0.15);
    set("ATC_ACC_R_MAX", 0.0);
    set("ATC_ACC_P_MAX", 0.0);
    set("ATC_ACC_Y_MAX", 0.0);
    s
}

/// The rangefinder (see `polot_core::Rangefinder`): a lidar of 0.1 to 40 m
/// looking down, halfway from the centre of mass to the ground, read from
/// the `rng_1` we send (ArduPilot's simulated type 100). Copter's altitude
/// hold, loiter and position hold keep their height above the ground with it
/// (its `SURFTRAK_MODE`); acro has no use for it.
fn rangefinder_settings(p: &DroneParams) -> String {
    let below = 0.5 * p.stance();
    format!(
        "# The downward lidar.\nRNGFND1_TYPE 100\nRNGFND1_ORIENT 25\nRNGFND1_MIN 0.1\n\
         RNGFND1_MAX 40\nRNGFND1_POS_Z {below}\nRNGFND1_GNDCLR {}\n",
        (p.stance() - below).clamp(0.05, 1.5),
    )
}

/// The optical flow sensor (see `polot_core::OpticalFlow`) beside the
/// rangefinder, read from the `OPTICAL_FLOW` messages sent over SERIAL2
/// (`ardupilot_gps`). ArduPilot reads it, logs it and shows it to a ground
/// station, and its FLOWHOLD mode flies by it; its EKF3 keeps to the GPS
/// unless told otherwise (`EK3_SRC2_VELXY 5` and a source switch, or
/// `EK3_SRC_OPTIONS 1` to fuse both: see docs/autonomy.md).
fn flow_settings(p: &DroneParams) -> String {
    format!("# The downward optical flow sensor, over MAVLink.\nFLOW_TYPE 5\nFLOW_POS_Z {}\n", 0.5 * p.stance())
}

/// The parameters for a plane: its rates and the speeds it flies at.
fn plane_settings(p: &DroneParams) -> String {
    let mut s = String::from(PLANE_DEFAULTS);
    if p.has_elevons() {
        // A flying wing: outputs 1 and 2 are the left and the right elevon,
        // which ArduPlane mixes from its aileron and elevator; there is no
        // rudder.
        s = s
            .replace("# Aileron, elevator, throttle, rudder.", "# Left elevon, right elevon, throttle.")
            .replace("SERVO1_FUNCTION 4\n", "SERVO1_FUNCTION 77\n")
            .replace("SERVO2_FUNCTION 19\n", "SERVO2_FUNCTION 78\n")
            .replace("SERVO4_FUNCTION 21\n", "SERVO4_FUNCTION 0\n");
        let _ = writeln!(s, "MIXING_GAIN {ELEVON_MIXING}\nMIXING_OFFSET 0");
    }
    if p.is_glider() {
        // A glider: no motor on output 3, and the throttle stick passed
        // straight through to output 5 for the airbrakes.
        s = s.replace("SERVO3_FUNCTION 70\n", "SERVO3_FUNCTION 0\n");
        s.push_str("SERVO5_FUNCTION 53\nSERVO5_MIN 1000\nSERVO5_MAX 2000\nSERVO5_TRIM 1000\n");
    }
    s.push_str(&rangefinder_settings(p));
    s.push_str(&flow_settings(p));
    let mut set = |name: &str, value: f32| {
        let _ = writeln!(s, "{name} {value}");
    };
    set("ACRO_ROLL_RATE", p.max_rate);
    set("ACRO_PITCH_RATE", p.plane.pitch_share * p.max_rate);
    // Round the speed the airframe's surfaces are set up for (the
    // trainer's 15 m/s: 9, 15 and 24).
    let cruise = p.plane.reference_speed;
    set("AIRSPEED_MIN", cruise * 3.0 / 5.0);
    set("AIRSPEED_CRUISE", cruise);
    set("AIRSPEED_MAX", cruise * 8.0 / 5.0);
    // The speed its gains are right at; it scales them for others.
    set("SCALING_SPEED", cruise);
    // ArduPlane's own gains (its simulated plane's, `plane.parm`) fly the
    // trainer. Another plane's go with how much surface it takes for the
    // same rate of turn, as the built-in controller's do: more for the
    // glider's small ailerons, less than half for the aerobatic plane
    // (which, left with the trainer's, turned nearly twice as fast as it
    // was asked and was lost).
    let trainer = PlaneTune::default();
    if p.plane != trainer {
        let (roll, pitch) = (p.plane.roll.0 / trainer.roll.0, p.plane.pitch.0 / trainer.pitch.0);
        for (axis, more, (kp, ki, kd, ff)) in [("RLL", roll, PLANE_ROLL), ("PTCH", pitch, PLANE_PITCH)] {
            set(&format!("{axis}_RATE_P"), kp * more);
            set(&format!("{axis}_RATE_I"), ki * more);
            set(&format!("{axis}_RATE_D"), kd * more);
            set(&format!("{axis}_RATE_FF"), ff * more);
        }
    }
    s
}

/// ArduPlane's rate gains for its own simulated plane (P, I, D and feed
/// forward, from `Tools/autotest/default_params/plane.parm`), which the
/// trainer is flown with.
const PLANE_ROLL: (f32, f32, f32, f32) = (0.3, 0.25, 0.017430, 0.237212);
const PLANE_PITCH: (f32, f32, f32, f32) = (0.15, 0.11, 0.007265, 0.595723);

/// ArduPlane's share of the aileron and of the elevator in each elevon
/// (its `MIXING_GAIN`): a half, so that the two together never ask for
/// more than the servo's travel and nothing is lost in taking them apart
/// again.
const ELEVON_MIXING: f32 = 0.5;

/// What ArduPlane's servo outputs drive.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum PlaneOutputs {
    /// Not a plane.
    None,
    /// Aileron, elevator, throttle, rudder.
    Usual,
    /// Left elevon, right elevon, throttle: a flying wing.
    Elevons,
    /// Aileron, elevator, nothing, rudder, airbrakes: a glider.
    Glider,
}

/// The aileron and the elevator (each -1..1) that ArduPlane mixed into the
/// left and the right elevon's signals (each -1..1, up being positive): it
/// makes the left one (elevator - aileron) x `MIXING_GAIN` and the right
/// one (elevator + aileron) x `MIXING_GAIN`. The airframe's own elevons
/// then take the two channels together again (`Control::two`).
pub(crate) fn from_elevons(left: f32, right: f32) -> [f32; 2] {
    let aileron = (right - left) / (2.0 * ELEVON_MIXING);
    let elevator = (right + left) / (2.0 * ELEVON_MIXING);
    [aileron.clamp(-1.0, 1.0), elevator.clamp(-1.0, 1.0)]
}

/// ArduCopter's stock tune is for a mid-sized camera quad. These are the
/// rate gains found to fly the 5-inch racer cleanly; every other airframe's
/// are worked out from them, see [`settings_for`].
const RACER_ROLL_PITCH: (f32, f32, f32) = (0.05, 0.05, 0.0012);
const RACER_YAW: (f32, f32) = (0.35, 0.035);

/// ArduCopter's frame class for a layout, and which of its outputs drives
/// each of our rotors.
pub(crate) fn frame(layout: Layout) -> (u8, &'static [usize]) {
    match layout {
        // ArduCopter's quad X: motor 1 front right, 2 rear left, 3 front
        // left, 4 rear right. Ours: rear right, front right, rear left,
        // front left. The propellers turn the same way in both.
        Layout::QuadX => (1, &[3, 0, 1, 2]),
        // The other airframes are laid out in ArduCopter's own order.
        Layout::HexaX => (2, &[0, 1, 2, 3, 4, 5]),
        Layout::OctoQuadX => (4, &[0, 1, 2, 3, 4, 5, 6, 7]),
        Layout::DodecaHexaX => (12, &[0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]),
        // ArduPlane: aileron, elevator, throttle, rudder.
        Layout::Plane => (0, &[2]),
        // ArduCopter for a traditional helicopter: its RSC output (the
        // ESC, on output 8) drives the rotor; the servos are read apart.
        Layout::Heli => (6, &[7]),
    }
}

/// The parameters for one airframe: its frame, its rates, and the racer's
/// gains scaled by how much less hard its rotors can turn it and how much
/// more slowly they answer.
pub fn settings_for(p: &DroneParams) -> String {
    if p.is_plane() {
        return plane_settings(p);
    }
    if let Some(h) = &p.heli {
        return heli_settings(p, h);
    }
    let racer = DroneParams::default();
    let weaker = racer.authority() / p.authority();
    let quicker = (racer.motor_lag() / p.motor_lag()).min(1.0);
    let (class, _) = frame(p.airframe.layout());
    let (rp_p, rp_i, rp_d) = RACER_ROLL_PITCH;
    let (yaw_p, yaw_i) = RACER_YAW;
    let mut s = String::from(DEFAULTS);
    s.push_str(&rangefinder_settings(p));
    s.push_str(&flow_settings(p));
    let mut set = |name: &str, value: f32| {
        let _ = writeln!(s, "{name} {value}");
    };
    set("FRAME_CLASS", class as f32);
    set("FRAME_TYPE", 1.0);
    set("ACRO_RP_RATE", p.max_rate);
    set("ACRO_Y_RATE", 0.75 * p.max_rate);
    // Mid-stick hovers.
    set("MOT_THST_HOVER", p.hover_signal().clamp(0.125, 0.68));
    set("INS_GYRO_FILTER", (80.0 * quicker).max(20.0));
    let filter = (40.0 * quicker).max(10.0);
    for (axis, weaker) in [("RLL", weaker.z), ("PIT", weaker.x)] {
        set(&format!("ATC_RAT_{axis}_P"), rp_p * weaker * quicker);
        set(&format!("ATC_RAT_{axis}_I"), rp_i * weaker * quicker * quicker);
        set(&format!("ATC_RAT_{axis}_D"), rp_d * weaker);
        set(&format!("ATC_RAT_{axis}_FLTT"), filter);
        set(&format!("ATC_RAT_{axis}_FLTD"), filter);
        set(&format!("ATC_ANG_{axis}_P"), 4.5 * quicker.max(0.5));
    }
    set("ATC_RAT_YAW_P", yaw_p * weaker.y * quicker);
    set("ATC_RAT_YAW_I", yaw_i * weaker.y * quicker * quicker);
    set("ATC_RAT_YAW_FLTT", filter);
    set("ATC_RAT_YAW_FLTE", 10.0 * quicker.max(0.25));
    set("ATC_ANG_YAW_P", 4.5 * quicker.max(0.5));
    // The sticks' demands followed promptly, but no faster in yaw than the
    // props' torque can turn the airframe (centidegrees/s², none if beyond
    // what the firmware takes as a limit).
    set("ATC_INPUT_TC", (0.08 / quicker).min(0.2));
    set("ATC_ACC_R_MAX", 0.0);
    set("ATC_ACC_P_MAX", 0.0);
    let yaw_limit = 0.5 * p.authority().y.to_degrees() * 100.0;
    set("ATC_ACC_Y_MAX", if yaw_limit < 72_000.0 { yaw_limit } else { 0.0 });
    s
}

pub struct ArduPilotConfig {
    /// ArduCopter's SITL executable (`scripts/build-ardupilot.sh`).
    pub binary: PathBuf,
    /// ArduCopter's own default parameters for a simulated quad
    /// (`Tools/autotest/default_params/copter.parm` in its tree).
    pub defaults: PathBuf,
    /// Where the firmware keeps its saved parameters and logs, in a folder
    /// for each airframe. Ours are written to `polot.parm` there on
    /// first run, to be edited at will.
    pub workdir: PathBuf,
    /// The airframe it is to fly.
    pub params: DroneParams,
}

pub struct ArduPilotSitl {
    child: Child,
    socket: UdpSocket,
    /// For the realistic GPS, see `ardupilot_gps`.
    gps: Option<GpsLink>,
    /// Where the firmware's packets come from: where the sensors go.
    firmware: Option<SocketAddr>,
    /// Last motor signals received, 0..1, in our order.
    motors: PerRotor,
    /// Which of the firmware's outputs drives each of our rotors.
    outputs: &'static [usize],
    /// Control surface positions, on a plane; the swashplate and tail
    /// servos on a helicopter.
    surfaces: Surfaces,
    plane: bool,
    /// What ArduPlane's servo outputs are, on a plane.
    surfaces_of: PlaneOutputs,
    heli: bool,
    /// When the arm switch went on, by our clock: the helicopter's motor
    /// interlock follows the firmware's arming.
    arm_switch_on: Option<f64>,
    /// Steps since the firmware last sent its outputs.
    since_outputs: u32,
    /// Our own clock for the firmware: sim time starts again on a reset.
    time: f64,
    line: String,
    link: FcLinkStats,
    /// The rangefinder's latest reading, sent with every line.
    range: Range,
    /// What it tells a ground station of itself, if the port was free.
    watch: Option<Watch>,
    steps: u32,
}

impl ArduPilotSitl {
    pub fn launch(config: &ArduPilotConfig) -> io::Result<Self> {
        // A plane is flown by ArduPlane, built beside ArduCopter.
        let plane = config.params.is_plane();
        // A helicopter by ArduCopter built for one.
        let heli = config.params.is_heli();
        let (binary, defaults) = if plane {
            (
                config.binary.with_file_name("arduplane"),
                config.defaults.with_file_name("arduplane-defaults.parm"),
            )
        } else if heli {
            (
                config.binary.with_file_name("arducopter-heli"),
                config.defaults.with_file_name("arducopter-heli-defaults.parm"),
            )
        } else {
            (config.binary.clone(), config.defaults.clone())
        };
        for file in [&binary, &defaults] {
            if !file.is_file() {
                return Err(io::Error::new(
                    ErrorKind::NotFound,
                    format!(
                        "ArduPilot SITL not found at {} (run scripts/build-ardupilot.sh)",
                        file.display()
                    ),
                ));
            }
        }
        let workdir = config.workdir.join(config.params.airframe.key());
        fs::create_dir_all(&workdir)?;
        let ours = workdir.join("polot.parm");
        if !ours.exists() {
            fs::write(&ours, settings_for(&config.params))?;
        } else if !plane && !heli {
            // A file from before the mode switch had modes on it, when every
            // position was acro: give it today's, and leave the rest alone.
            let had = fs::read_to_string(&ours)?;
            let old = "FLTMODE1 1\nFLTMODE2 1\nFLTMODE3 1\nFLTMODE4 1\nFLTMODE5 1\nFLTMODE6 1\n";
            if had.contains(old) {
                let new = "FLTMODE1 1\nFLTMODE2 5\nFLTMODE3 1\nFLTMODE4 0\nFLTMODE5 0\nFLTMODE6 0\n";
                fs::write(&ours, had.replace(old, new))?;
            }
        }
        // A file from before the rangefinder or the flow sensor: give it one.
        let had = fs::read_to_string(&ours)?;
        if !had.contains("RNGFND1_TYPE") {
            fs::write(&ours, had + "\n" + &rangefinder_settings(&config.params))?;
        }
        let had = fs::read_to_string(&ours)?;
        if !had.contains("FLOW_TYPE") {
            fs::write(&ours, had + "\n" + &flow_settings(&config.params))?;
        }
        let (_, outputs) = frame(config.params.airframe.layout());
        // (A glider has no motor for output 3 to drive.)
        let outputs = if config.params.motors.is_empty() { &[][..] } else { outputs };
        let surfaces_of = if !plane {
            PlaneOutputs::None
        } else if config.params.has_elevons() {
            PlaneOutputs::Elevons
        } else if config.params.is_glider() {
            PlaneOutputs::Glider
        } else {
            PlaneOutputs::Usual
        };

        // Bind before starting the firmware: a second instance fails here.
        let socket = UdpSocket::bind(("127.0.0.1", PORT))?;
        socket.set_nonblocking(true)?;
        // The realistic GPS's parameters go over a link of their own.
        let gps = GpsLink::open(&workdir);
        let watch = Watch::bind(STATUS_PORT, Autopilot::ArduPilot { plane })
            .inspect_err(|e| eprintln!("polot: ArduPilot's state will not be shown: UDP {STATUS_PORT}: {e}"))
            .ok();

        let log = File::create(workdir.join("sitl.log"))?;
        let mut command = Command::new(&binary);
        command
            .current_dir(&workdir)
            .args(["--model", "JSON", "--sim-address", "127.0.0.1"])
            .args(["--sim-port-out", &PORT.to_string()])
            .args(["--speedup", "1", "--instance", "0"])
            // Its telemetry goes out to a ground station on the usual UDP
            // port; the default, a TCP port, holds the firmware until
            // somebody connects.
            .args(["--serial0", "udpclient:127.0.0.1:14550"])
            .args(["--serial2", &GpsLink::serial()])
            .args(["--serial1", &format!("udpclient:127.0.0.1:{STATUS_PORT}")])
            .arg("--home")
            .arg(format!("{HOME_LATITUDE},{HOME_LONGITUDE},{HOME_ALTITUDE},0"))
            .arg("--defaults")
            .arg(format!("{},{}", defaults.display(), ours.display()))
            .stdin(Stdio::null())
            .stdout(log.try_clone()?)
            .stderr(log);
        die_with_parent(&mut command);
        let child = command.spawn()?;

        Ok(Self {
            child,
            socket,
            gps,
            firmware: None,
            motors: [0.0; MAX_ROTORS],
            outputs,
            surfaces: [0.0; MAX_SURFACES],
            plane,
            surfaces_of,
            heli,
            arm_switch_on: None,
            since_outputs: 0,
            time: 0.0,
            line: String::with_capacity(512),
            link: FcLinkStats::default(),
            range: Range::TooFar,
            watch,
            steps: 0,
        })
    }

    /// Take every motor packet that has arrived; true if there was one.
    fn receive_motors(&mut self) -> bool {
        let mut got = false;
        let mut buf = [0u8; 128];
        while let Ok((n, from)) = self.socket.recv_from(&mut buf) {
            if n < 8 + 16 * 2 {
                continue;
            }
            let magic = u16::from_le_bytes([buf[0], buf[1]]);
            if magic != SERVO_MAGIC_16 && magic != SERVO_MAGIC_32 {
                continue;
            }
            self.firmware = Some(from);
            let pwm = |i: usize| u16::from_le_bytes([buf[8 + i * 2], buf[9 + i * 2]]);
            for (motor, &output) in self.motors.iter_mut().zip(self.outputs) {
                *motor = ((pwm(output) as f32 - 1000.0) / 1000.0).clamp(0.0, 1.0);
            }
            if self.plane {
                let servo = |output: usize| ((pwm(output) as f32 - 1500.0) / 500.0).clamp(-1.0, 1.0);
                if self.surfaces_of == PlaneOutputs::Elevons {
                    let [aileron, elevator] = from_elevons(servo(0), servo(1));
                    self.surfaces[AILERON] = aileron;
                    self.surfaces[ELEVATOR] = elevator;
                } else {
                    // A high aileron signal rolls right, a high elevator signal
                    // raises the nose, a high rudder signal swings it right.
                    for (surface, output) in [(AILERON, 0), (ELEVATOR, 1), (RUDDER, 3)] {
                        self.surfaces[surface] = servo(output);
                    }
                }
                if self.surfaces_of == PlaneOutputs::Glider {
                    // The throttle stick, passed through to output 5: at the
                    // bottom the airbrakes are right out.
                    self.surfaces[SPOILER] = 1.0 - ((pwm(4) as f32 - 1000.0) / 1000.0).clamp(0.0, 1.0);
                }
            }
            if self.heli {
                // The swashplate servos on outputs 1 to 3 and the tail's on
                // 4, each +-500 us about the middle; the ESC on 8.
                for (surface, output) in SWASH_SERVOS.into_iter().chain([TAIL_SERVO]).zip([0, 1, 2, 3]) {
                    self.surfaces[surface] = ((pwm(output) as f32 - 1500.0) / 500.0).clamp(-1.0, 1.0);
                }
            }
            got = true;
        }
        got
    }

    fn send_state(&mut self, input: &FcInput) {
        let Some(firmware) = self.firmware else {
            return;
        };
        let s = input.state;
        let gyro = ned(input.imu.gyro);
        let accel = ned(input.imu.accel);
        // ArduPilot makes its GPS from this position: the realistic one's
        // error across goes into it (not up, which its barometer would read).
        let gps = &input.gps;
        let position = ned(if gps.realistic { s.position + gps.error.with_y(0.0) } else { s.position });
        let velocity = ned(s.velocity);
        let q = attitude_ned(s.rotation);
        let mut rc = rc_channels(input);
        if self.heli {
            // The motor interlock: up once the firmware has armed (it will
            // not arm with it up), or a few seconds after the switch if it
            // does not say.
            let since = match (input.controls.armed, self.arm_switch_on) {
                (false, _) => None,
                (true, None) => Some(self.time),
                (true, Some(t)) => Some(t),
            };
            self.arm_switch_on = since;
            let armed = self.watch.as_ref().and_then(|w| w.status().armed);
            let waited = since.is_some_and(|t| self.time - t > if armed.is_some() { 0.5 } else { 3.0 });
            // Down again with the throttle hold: the rotor's drive off, the
            // craft still armed, for autorotation.
            let hold = input.controls.throttle_hold;
            rc[7] = if waited && armed != Some(false) && !hold { 2000 } else { 1000 };
        }
        // Out of its reach the lidar reads beyond its limits.
        let rng = match self.range {
            Range::Measured(d) => d,
            Range::TooNear => 0.0,
            Range::TooFar => 41.0,
        };
        // The same attitude as angles (roll, pitch, yaw), which ArduPilot
        // passes over for the quaternion. It is sent for the rangefinder's
        // sake: ArduPilot 4.7 takes its first rangefinder's reading
        // (`rng_1`) only from a line that has "attitude" in it, counting the
        // keys from before it was given latitude, longitude and altitude.
        let (yaw, pitch, roll) =
            Quat::from_xyzw(q[1], q[2], q[3], q[0]).to_euler(EulerRot::ZYX);
        self.line.clear();
        let _ = write!(
            self.line,
            "\n{{\"timestamp\":{:.6},\"imu\":{{\"gyro\":[{},{},{}],\"accel_body\":[{},{},{}]}},\
             \"position\":[{},{},{}],\"quaternion\":[{},{},{},{}],\"attitude\":[{},{},{}],\"velocity\":[{},{},{}],\
             \"battery\":{{\"voltage\":{},\"current\":{}}},\"airspeed\":{},\"rng_1\":{:.3},\"rc\":{{",
            self.time,
            gyro[0], gyro[1], gyro[2],
            accel[0], accel[1], accel[2],
            position[0], position[1], position[2],
            q[0], q[1], q[2], q[3],
            roll, pitch, yaw,
            velocity[0], velocity[1], velocity[2],
            s.battery_voltage, s.battery_current,
            input.airspeed.max(0.0),
            rng,
        );
        for (i, channel) in rc.iter().enumerate() {
            let comma = if i == 0 { "" } else { "," };
            let _ = write!(self.line, "{comma}\"rc_{}\":{channel}", i + 1);
        }
        self.line.push_str("}}\n");
        let _ = self.socket.send_to(self.line.as_bytes(), firmware);
    }
}

impl FlightController for ArduPilotSitl {
    fn step(&mut self, input: &FcInput) -> Outputs {
        self.time += input.dt as f64;
        // The firmware answers each line of sensors with one motor packet,
        // and until the first of ours keeps sending its own to say it is up.
        // ArduPlane answers only every few of our steps: a step counts as
        // missed when an answer is overdue.
        self.link.steps += 1;
        if self.receive_motors() {
            self.since_outputs = 0;
        } else {
            self.since_outputs += 1;
            if self.since_outputs > if self.plane { 10 } else { 1 } {
                self.link.missed += 1;
            }
        }
        if let Some(range) = input.range {
            self.range = range;
        }
        self.send_state(input);
        if let Some(gps) = &mut self.gps {
            gps.step(&input.gps, self.time);
            if let Some(flow) = &input.flow {
                gps.send_flow(flow, self.time);
            }
        }
        self.steps = self.steps.wrapping_add(1);
        if self.steps.is_multiple_of(STATUS_EVERY) {
            if let Some(watch) = &mut self.watch {
                watch.poll();
            }
        }
        Outputs { motors: self.motors, surfaces: self.surfaces }
    }

    fn reset(&mut self) {
        // The firmware carries on, as if the quad were carried back to the
        // start: the arm switch going low disarms it.
    }

    fn name(&self) -> &str {
        if self.plane {
            return "ArduPilot SITL (ArduPlane)";
        }
        if self.heli {
            return "ArduPilot SITL (ArduCopter heli)";
        }
        "ArduPilot SITL"
    }

    fn take_link_stats(&mut self) -> Option<FcLinkStats> {
        Some(std::mem::take(&mut self.link))
    }

    /// As its heartbeat has it, once a second.
    fn status(&self) -> FcStatus {
        self.watch.as_ref().map(|w| w.status().clone()).unwrap_or_default()
    }
}

impl Drop for ArduPilotSitl {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

/// RC channels in microseconds, ArduPilot's default order: roll, pitch,
/// throttle, yaw; channel 7 arms. ArduPilot takes a low pitch channel as
/// stick forward.
pub(crate) fn rc_channels(input: &FcInput) -> [u16; 8] {
    let c = input.controls;
    let stick = |v: f32| (1500.0 + 500.0 * v.clamp(-1.0, 1.0)).round() as u16;
    let mut channels = [1500u16; 8];
    channels[0] = stick(c.roll);
    channels[1] = stick(-c.pitch);
    channels[2] = (1000.0 + 1000.0 * c.throttle.clamp(0.0, 1.0)).round() as u16;
    channels[3] = stick(c.yaw);
    channels[4] = match c.mode {
        polot_core::FlightMode::Acro => 1000,
        polot_core::FlightMode::ViewOnly => 1300,
        polot_core::FlightMode::Angle | polot_core::FlightMode::Horizon => 1550,
    };
    channels[6] = if c.armed { 2000 } else { 1000 };
    channels
}

#[cfg(test)]
mod tests {
    use super::*;
    use polot_core::Airframe;

    /// What ArduPlane mixes into two elevons comes apart again as the
    /// aileron and the elevator it was.
    #[test]
    fn the_elevons_signals_are_taken_apart_as_arduplane_mixed_them() {
        for (aileron, elevator) in [(0.0, 0.0), (1.0, 0.0), (0.0, 1.0), (-0.6, 0.3), (1.0, 1.0), (-1.0, 1.0)] {
            // ArduPlane's `channel_function_mixer`.
            let left = (elevator - aileron) * ELEVON_MIXING;
            let right = (elevator + aileron) * ELEVON_MIXING;
            let [a, e] = from_elevons(left, right);
            assert!((a - aileron).abs() < 1e-6 && (e - elevator).abs() < 1e-6, "{aileron} {elevator}: {a} {e}");
        }
        // Up elevator alone: both up. Roll right alone: the right one up.
        assert_eq!(from_elevons(0.5, 0.5), [0.0, 1.0]);
        assert_eq!(from_elevons(-0.5, 0.5), [1.0, 0.0]);
    }

    /// Each kind of plane is given the outputs it has, and the trainer's
    /// settings are what they were.
    #[test]
    fn every_plane_gets_the_servo_outputs_it_has() {
        let function = |settings: &str, servo: u8| {
            let name = format!("SERVO{servo}_FUNCTION ");
            let found: Vec<&str> = settings.lines().filter_map(|l| l.strip_prefix(name.as_str())).collect();
            assert!(found.len() <= 1, "{name} set {} times", found.len());
            found.first().map_or(-1, |v| v.parse::<i32>().unwrap())
        };
        let trainer = settings_for(&Airframe::Plane.params());
        assert!(trainer.starts_with(PLANE_DEFAULTS) && !trainer.contains("_RATE_FF"));
        // The others' gains go with their surfaces: the aerobatic plane's
        // are well under half the trainer's, the glider's ailerons' more
        // than three times.
        let gain = |airframe: Airframe, name: &str| -> f32 {
            let settings = settings_for(&airframe.params());
            settings.lines().find_map(|l| l.strip_prefix(name)).expect(name).trim().parse().unwrap()
        };
        assert!(gain(Airframe::Aerobat, "RLL_RATE_FF ") < 0.45 * PLANE_ROLL.3 && gain(Airframe::Aerobat, "PTCH_RATE_P ") < 0.5 * PLANE_PITCH.0);
        assert!(gain(Airframe::Glider, "RLL_RATE_FF ") > 3.0 * PLANE_ROLL.3);
        for line in ["ACRO_ROLL_RATE 180", "ACRO_PITCH_RATE 90", "AIRSPEED_MIN 9", "AIRSPEED_CRUISE 15", "AIRSPEED_MAX 24", "SCALING_SPEED 15"] {
            assert!(trainer.lines().any(|l| l == line), "the trainer's has no '{line}'");
        }
        assert_eq!([1, 2, 3, 4, 5].map(|n| function(&trainer, n)), [4, 19, 70, 21, -1]);
        for airframe in [Airframe::Tug, Airframe::Aerobat] {
            assert_eq!([1, 2, 3, 4, 5].map(|n| function(&settings_for(&airframe.params()), n)), [4, 19, 70, 21, -1]);
        }
        // The wing: two elevons and the motor. The glider: no motor, and
        // the throttle stick straight through to the airbrakes.
        let wing = settings_for(&Airframe::Wing.params());
        assert_eq!([1, 2, 3, 4, 5].map(|n| function(&wing, n)), [77, 78, 70, 0, -1]);
        assert!(wing.contains("MIXING_GAIN 0.5\n"));
        let glider = settings_for(&Airframe::Glider.params());
        assert_eq!([1, 2, 3, 4, 5].map(|n| function(&glider, n)), [4, 19, 0, 21, 53]);
        assert!(glider.lines().any(|l| l == "ACRO_ROLL_RATE 60") && glider.lines().any(|l| l == "SCALING_SPEED 11"));
    }
}
