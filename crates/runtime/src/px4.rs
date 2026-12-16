//! Flies the aircraft with real PX4 firmware, running as its SITL build in a
//! child process.
//!
//! PX4 connects to its simulator over TCP (port 4560) and speaks MAVLink:
//! we send it `HIL_SENSOR` (gyro, accelerometer, compass, barometer),
//! `HIL_GPS`, the downward rangefinder as `DISTANCE_SENSOR`, the optical
//! flow sensor as `HIL_OPTICAL_FLOW` and the pilot's sticks as
//! `RC_CHANNELS`; it answers with
//! `HIL_ACTUATOR_CONTROLS`, the motor outputs. PX4 takes its clock from the
//! time stamped on the sensor messages ("lockstep"), so it runs exactly as
//! fast as the sim does. See `src/modules/simulation/simulator_mavlink` in
//! its tree.
//!
//! As with Betaflight, a step does not wait for the answer: it uses the
//! outputs that have arrived since the last one.
//!
//! QGroundControl finds the firmware by itself (UDP 14550).
//!
//! Whether PX4 has armed comes with every motor output. Its flight mode
//! and its warnings ("Arming denied: ...") are heard on the MAVLink link
//! PX4 keeps for a gimbal (it sends to UDP 13280), which nothing here has
//! any other use for: QGroundControl's 14550 and the offboard programs'
//! 14540 are left to them.

use std::fs::{self, File};
use std::io::{self, ErrorKind, Read, Write};
use std::net::{TcpListener, TcpStream};
use std::path::PathBuf;
use std::process::{Child, Command, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;

use polot_core::{
    DroneParams, FcInput, FcLinkStats, FcStatus, FlightController, FlowReading, GpsReading, Outputs, PerRotor, Range, Surfaces, AILERON,
    ELEVATOR, MAX_ROTORS, MAX_SURFACES, RUDDER, SWASH_SERVOS, TAIL_SERVO,
};

use polot_core::glam::Vec3;
use crate::betaflight::die_with_parent;
use crate::frames::{geodetic, magnetometer, ned, pressure_at};
use crate::mavlink::{self, next_frame, Autopilot, Watch};

const PORT: u16 = 4560;
/// Where PX4's MAVLink link for a gimbal sends: its heartbeat and its
/// warnings are heard there.
const STATUS_PORT: u16 = 13280;
/// PX4's onboard payload link sends here: the waypoint of a mission is heard
/// on it (the gimbal link above takes no requests).
const MISSION_PORT: u16 = 14030;
/// The mode and warnings are taken in every so many steps.
const STATUS_EVERY: u64 = 50;

const HIL_SENSOR: u32 = 107;
const HIL_GPS: u32 = 113;
const RC_CHANNELS: u32 = 65;
const HIL_ACTUATOR_CONTROLS: u32 = 93;
const DISTANCE_SENSOR: u32 = 132;
const HIL_OPTICAL_FLOW: u32 = 114;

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
    // The optical flow sensor is sent, but not fused (PX4 would by
    // default): hold and missions here go by the GPS alone, as they always
    // did. The autonomy setup fuses it (`AUTONOMY_FLOW_PARAMS`).
    ("EKF2_OF_CTRL", "0"),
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

/// Which of two ways PX4 is set up. The pilot picks one on the start screen
/// (or `--fc=px4-sitl` / `--fc=px4-autonomy`); each keeps its saved
/// parameters in a folder of its own, so that nothing of one lingers in the
/// other.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Px4Setup {
    /// Flown from the sticks in acro, as an FPV quad: `PARAMS`.
    #[default]
    Fpv,
    /// Flown by a program or a ground station, PX4 much as it comes:
    /// `AUTONOMY_PARAMS`.
    Autonomy,
}

impl Px4Setup {
    pub fn from_key(key: &str) -> Option<Self> {
        match key {
            "fpv" => Some(Self::Fpv),
            "autonomy" => Some(Self::Autonomy),
            _ => None,
        }
    }

    pub fn key(self) -> &'static str {
        match self {
            Self::Fpv => "fpv",
            Self::Autonomy => "autonomy",
        }
    }
}

/// The autonomy setup, laid over PX4's own settings instead of `PARAMS`:
/// what someone writing an offboard program or flying missions expects of
/// stock PX4, with failsafes on. Every name checked against PX4's own
/// parameter list (`the_autonomy_setup_names_only_parameters_px4_has`).
const AUTONOMY_PARAMS: &[(&str, &str)] = &[
    // The same radio as the FPV setup: sticks on 1 to 4, the arm switch on
    // 5, the mode switch on 6, the kill switch on 7.
    ("COM_RC_IN_MODE", "0"),
    ("RC_CHAN_CNT", "8"),
    ("RC_MAP_ROLL", "1"),
    ("RC_MAP_PITCH", "2"),
    ("RC_MAP_THROTTLE", "3"),
    ("RC_MAP_YAW", "4"),
    ("RC_MAP_ARM_SW", "5"),
    ("RC_MAP_FLTMODE", "6"),
    ("RC_MAP_KILL_SW", "7"),
    ("MAN_ARM_GESTURE", "0"),
    // A six-way mode switch laid out as on a stock setup. The '/' key sends
    // positions 1, 2, 4 and 6 (see `rc_channels`), all of them safe to pass
    // through; mission (3) and offboard (5) are for a real six-way switch,
    // and are otherwise entered from a ground station or the program, which
    // stands as long as the switch does not move.
    ("COM_FLTMODE1", "2"), // position: '/' on acro, the safety pilot's
    ("COM_FLTMODE2", "4"), // hold: view only
    ("COM_FLTMODE3", "3"), // mission
    ("COM_FLTMODE4", "1"), // altitude: angle
    ("COM_FLTMODE5", "7"), // offboard
    ("COM_FLTMODE6", "8"), // stabilized: horizon
    // Sticks moved quickly in an automatic mode or offboard hand the craft
    // to the pilot in position mode (PX4's own threshold).
    ("MAN_OVERRIDE_SPD", "1"),
    // PX4's own: no airmode, the throttle stick round the hover.
    ("MC_AIRMODE", "0"),
    ("MPC_THR_CURVE", "0"),
    // The rate loop at the sim's own rate, as in the FPV setup.
    ("IMU_GYRO_RATEMAX", "1000"),
    // It disarms by itself two seconds after landing, and ten seconds
    // after arming if it has not taken off.
    ("COM_DISARM_LAND", "2"),
    ("COM_DISARM_PRFLT", "10"),
    // A failsafe first holds for this long (the pilot may take over), then
    // acts. Offboard loss does not wait.
    ("COM_FAIL_ACT_T", "5"),
    // The radio lost for half a second, in any mode: return.
    ("COM_RC_LOSS_T", "0.5"),
    ("NAV_RCL_ACT", "2"),
    ("COM_RCL_EXCEPT", "0"),
    // Offboard setpoints missing for a second: hold where it is.
    ("COM_OF_LOSS_T", "1"),
    ("COM_OBL_RC_ACT", "5"),
    // A ground station (anything that sends heartbeats as one, an offboard
    // program too) once heard and then silent for ten seconds, armed: return.
    ("COM_DL_LOSS_T", "10"),
    ("NAV_DLL_ACT", "2"),
    ("COM_DLL_EXCEPT", "0"),
    // Battery critical: return; emergency: land. (PX4's simulated battery.)
    ("COM_LOW_BAT_ACT", "5"),
    // Return straight home at 30 m over it, or higher if it already is,
    // within a cone of 45 degrees over home lower; descend to 10 m and land.
    ("RTL_TYPE", "0"),
    ("RTL_RETURN_ALT", "30"),
    ("RTL_DESCEND_ALT", "10"),
    ("RTL_CONE_ANG", "45"),
    ("RTL_LAND_DELAY", "0"),
    // No fence: a breach would only be warned of, and none is set.
    ("GF_ACTION", "1"),
    ("GF_MAX_HOR_DIST", "0"),
    ("GF_MAX_VER_DIST", "0"),
    // Height from the barometer, not the GPS (PX4's default here): a real
    // receiver's height wanders by metres (`--gps=realistic`), and missions
    // are planned in heights over home.
    ("EKF2_HGT_REF", "0"),
];

/// Terrain following for the autonomy setup, laid over `AUTONOMY_PARAMS`:
/// in altitude and position mode it keeps its height over the ground by the
/// rangefinder (`RANGEFINDER_TERRAIN_PARAMS`). The rangefinder itself is
/// read in every setup (`PARAMS`' `EKF2_RNG_*`).
const AUTONOMY_TERRAIN_PARAMS: &[(&str, &str)] = RANGEFINDER_TERRAIN_PARAMS;

/// The optical flow sensor (`polot_core::OpticalFlow`) for the autonomy
/// setup, laid over `AUTONOMY_PARAMS`: EKF2 fuses its flow beside the GPS
/// (`EKF2_GPS_CTRL` stays as PX4 has it), and where the GPS fix goes, under
/// a roof or in a tunnel, the flow alone keeps its velocity and so its
/// position across from running away, and position mode goes on holding.
/// The sensor is sent in every setup (`HIL_OPTICAL_FLOW`); the FPV setup
/// does not fuse it (`PARAMS`).
pub const AUTONOMY_FLOW_PARAMS: &[(&str, &str)] = &[
    ("EKF2_OF_CTRL", "1"),
    // The sensor finds nothing to track below a tenth of its quality (25)
    // and then reports no motion: water, and a dark scene. Plain floors
    // and dusk (about 50) are still taken, as noisier.
    ("EKF2_OF_QMIN", "40"),
    // 0.08 m to 10 m, its quality a third of full by 8 m; 7 rad/s at most.
    ("SENS_FLOW_MINHGT", "0.08"),
    ("SENS_FLOW_MAXHGT", "8"),
    ("SENS_FLOW_MAXR", "7"),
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
    settings_for_setup(p, Px4Setup::Fpv)
}

/// The parameters for one airframe in either setup: `settings_for` with
/// `AUTONOMY_PARAMS` (and `AUTONOMY_TERRAIN_PARAMS`) in place of `PARAMS`
/// for the autonomy setup. What is worked out for the airframe is the same.
pub fn settings_for_setup(p: &DroneParams, setup: Px4Setup) -> Vec<(String, String)> {
    let base: Vec<&(&str, &str)> = match setup {
        Px4Setup::Fpv => PARAMS.iter().collect(),
        Px4Setup::Autonomy => {
            AUTONOMY_PARAMS.iter().chain(AUTONOMY_TERRAIN_PARAMS).chain(AUTONOMY_FLOW_PARAMS).collect()
        }
    };
    let mut out: Vec<(String, String)> =
        base.iter().map(|(name, value)| (name.to_string(), value.to_string())).collect();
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
    // The optical flow sensor sits beside it. Its readings are integrated
    // up to the moment they are sent, so none of PX4's 20 ms of delay.
    set("EKF2_OF_POS_Z".into(), below);
    set("EKF2_OF_DELAY".into(), 0.0);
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
    if let Some(h) = &p.heli {
        heli_settings(p, h, setup, &mut out);
        return with_overrides(out);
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
    for (name, value) in AUTO_LIMITS {
        set(name.to_string(), *value);
    }
    with_overrides(out)
}

/// PX4's own limits for flying by itself, see `settings_for_setup`.
const AUTO_LIMITS: &[(&str, f32)] = &[
    ("MPC_Z_VEL_MAX_UP", 3.0),
    ("MPC_Z_V_AUTO_UP", 3.0),
    ("MPC_Z_VEL_MAX_DN", 1.5),
    ("MPC_Z_V_AUTO_DN", 1.5),
    ("MPC_ACC_HOR", 3.0),
    ("MPC_JERK_AUTO", 4.0),
    ("THR_MDL_FAC", 0.0),
];

/// The helicopter in PX4's own helicopter airframe (its control allocator's
/// `ActuatorEffectivenessHelicopter`, the tail on a servo), flown by the
/// multicopter rate, attitude and position controllers as any multirotor:
/// - the ESC on output 1 (`Motor 1`), held at the governor's headspeed
///   signal by a flat throttle curve once PX4 has wound it up over
///   `COM_SPOOLUP_TIME`;
/// - the tail servo on output 2 (`Servo 1`), the swashplate's three on 3
///   to 5 (`Servo 2..4`), in PX4's order: servo 1 is the tail;
/// - the thrust setpoint (in acro the throttle stick) to the collective by
///   the pitch curve: in the FPV setup from -12 to +12 degrees with zero at
///   mid-stick, as on the built-in controller; in the autonomy setup from
///   zero, the hover at half, so that thrust goes about with the setpoint
///   as PX4's position controller takes it to.
fn heli_settings(p: &DroneParams, h: &polot_core::Heli, setup: Px4Setup, out: &mut Vec<(String, String)>) {
    let mut set = |name: String, value: f32| out.push((name, value.to_string()));
    set("CA_AIRFRAME".into(), 11.0);
    set("MAV_TYPE".into(), 4.0);
    // The swashplate: PX4 measures its servos' angles clockwise from the
    // nose seen from above, as we do; a positive output raises the servo,
    // and with it the blades' pitch, by `servo_pitch` for a full one. A
    // roll torque of one is then one `servo_pitch` of cyclic to the right,
    // a pitch torque of one as much to the back (`px4_mixes_the_swashplate_as_the_model_unmixes_it`).
    set("CA_SP0_COUNT".into(), 3.0);
    for (i, azimuth) in h.servo_azimuth.iter().enumerate() {
        set(format!("CA_SP0_ANG{i}"), azimuth.to_degrees().rem_euclid(360.0).round());
        set(format!("CA_SP0_ARM_L{i}"), 1.0);
        set(format!("CA_SV_CS{i}_TRIM"), 0.0);
    }
    set("CA_MAX_SVO_THROW".into(), 0.0);
    for (output, function) in [101.0, 201.0, 202.0, 203.0, 204.0, 0.0, 0.0, 0.0, 0.0].into_iter().enumerate() {
        set(format!("PWM_MAIN_FUNC{}", output + 1), function);
    }
    set("PWM_MAIN_REV".into(), 0.0);
    // The ESC's governor holds the headspeed whatever the collective.
    let governed = h.governed_signal();
    let unit = h.servo_pitch;
    for i in 0..5 {
        set(format!("CA_HELI_THR_C{i}"), governed);
        let at = i as f32 / 4.0;
        let pitch = match setup {
            Px4Setup::Fpv => (2.0 * at - 1.0) * h.collective_range,
            Px4Setup::Autonomy => 2.0 * at * h.trim.collective,
        };
        set(format!("CA_HELI_PITCH_C{i}"), pitch / unit);
    }
    // The tail's pitch against the rotor's torque: what it takes with the
    // blades flat, from the throttle (which is constant once spooled up),
    // and what more the hover's collective takes.
    let flat = h.hover(&DroneParams { mass: 1e-3, ..p.clone() }).tail;
    set("CA_HELI_YAW_CCW".into(), if h.rotation < 0.0 { 1.0 } else { 0.0 });
    set("CA_HELI_YAW_CP_O".into(), 0.0);
    set("CA_HELI_YAW_CP_S".into(), (h.trim.tail - flat) / (h.trim.collective / unit));
    set("CA_HELI_YAW_TH_S".into(), flat / governed);
    // Wound up over a second more than the ESC's own soft start takes;
    // position mode takes off only after it.
    set("COM_SPOOLUP_TIME".into(), (governed / h.spool_rate + 1.0).ceil());
    set("MPC_MANTHR_MIN".into(), 0.0);

    set("MC_ACRO_R_MAX".into(), p.max_rate);
    set("MC_ACRO_P_MAX".into(), p.max_rate);
    set("MC_ACRO_Y_MAX".into(), 0.75 * p.max_rate);
    // A torque of one is a full `servo_pitch` of cyclic. Feed-forward: the
    // disc tilt that the hub's lag takes away at a rate of turn; then the
    // correction, scaled by the body's inertia over the hub's stiffness (as
    // the built-in controller and ArduPilot's tune, see `heli.rs`).
    for (axis, inertia) in [("ROLL", p.inertia.z), ("PITCH", p.inertia.x)] {
        let kp = 15.0 * inertia / h.hub_stiffness / unit;
        set(format!("MC_{axis}RATE_K"), 1.0);
        set(format!("MC_{axis}RATE_P"), kp);
        set(format!("MC_{axis}RATE_I"), 5.0 * kp);
        set(format!("MC_{axis}RATE_D"), 0.0);
        set(format!("MC_{axis}RATE_FF"), h.flap_time / unit);
    }
    // The integral up to six degrees of cyclic.
    set("MC_RR_INT_LIM".into(), 0.25);
    set("MC_PR_INT_LIM".into(), 0.25);
    // The tail: a torque of one is a full tail servo.
    set("MC_YAWRATE_K".into(), 1.0);
    set("MC_YAWRATE_P".into(), 0.25);
    set("MC_YAWRATE_I".into(), 1.0);
    set("MC_YAWRATE_D".into(), 0.0);
    set("MC_YAWRATE_FF".into(), 0.0);
    set("MC_YR_INT_LIM".into(), 0.8);
    set("MC_YAW_TQ_CUTOFF".into(), 10.0);
    set("IMU_GYRO_CUTOFF".into(), 40.0);

    // Where it hovers, for hold, position and missions. In the FPV setup
    // the pitch curve puts no thrust at half the setpoint, so a change of
    // setpoint changes the thrust some five times as much as PX4 takes it
    // to: its climb-rate loop gets the least gain it allows.
    match setup {
        Px4Setup::Fpv => {
            set("MPC_THR_HOVER".into(), p.hover_throttle());
            set("MPC_Z_VEL_P_ACC".into(), 2.0);
            set("MPC_Z_VEL_I_ACC".into(), 0.4);
        }
        Px4Setup::Autonomy => set("MPC_THR_HOVER".into(), 0.5),
    }
    set("NAV_MC_ALT_RAD".into(), 3.0);
    for (name, value) in AUTO_LIMITS {
        set(name.to_string(), *value);
    }
}

/// Anything else, or anything otherwise: `POLOT_PX4_SET=NAME=value,NAME=value`.
fn with_overrides(mut out: Vec<(String, String)>) -> Vec<(String, String)> {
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
    /// Flown from the sticks, or by a program or a ground station.
    pub setup: Px4Setup,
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
    /// A helicopter: its ESC on output 1, the tail servo on 2, the
    /// swashplate's on 3 to 5 (`heli_settings`).
    heli: bool,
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
    /// Whether PX4 is armed, as its last motor outputs said.
    armed: Option<bool>,
    /// What it tells a ground station of itself, if the port was free.
    watch: Option<Watch>,
    /// Steps for which what PX4 complains of is our own kill switch.
    ours: u32,
    setup: Px4Setup,
    /// Whether the radio's channels reach PX4 (`radio_link`).
    radio: Arc<AtomicBool>,
    /// Steps for which the motors have all stood still.
    still_for: u32,
}

/// What PX4 says while the kill switch is held, and for a second after
/// (its words come a little late), is of our doing, not a refusal.
const OUR_WORDS_STEPS: u32 = 1000;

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
/// In the autonomy setup PX4 disarms by itself after a landing, and an
/// offboard program arms it again over MAVLink, the pilot's switch staying
/// on. So there the motors standing still this long means PX4 has
/// disarmed, and the pilot's switch going off after that has nothing to
/// stop: the kill switch is not held, which would only refuse the
/// program's next arming for `KILL_STEPS`.
const DISARMED_AFTER_STILL: u32 = 1000;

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
        if config.setup == Px4Setup::Autonomy && config.params.is_plane() {
            return Err(io::Error::new(
                ErrorKind::Unsupported,
                "PX4's autonomy setup is for multirotors: fly the plane with the FPV setup",
            ));
        }
        // Each setup keeps its own saved parameters.
        let folder = match config.setup {
            Px4Setup::Fpv => config.params.airframe.key().to_string(),
            Px4Setup::Autonomy => format!("{}-autonomy", config.params.airframe.key()),
        };
        let workdir = config.workdir.join(folder);
        fs::create_dir_all(&workdir)?;

        // Listen before starting the firmware, which connects to us: a
        // second instance fails here.
        let listener = TcpListener::bind(("127.0.0.1", PORT))?;
        listener.set_nonblocking(true)?;
        let mut watch = Watch::bind(STATUS_PORT, Autopilot::Px4)
            .inspect_err(|e| eprintln!("polot: PX4's mode and warnings will not be shown: UDP {STATUS_PORT}: {e}"))
            .ok();
        if let Some(w) = watch.as_mut() {
            // The waypoint of a mission from PX4's onboard payload link.
            let _ = w
                .add_mission_link(MISSION_PORT)
                .inspect_err(|e| eprintln!("polot: PX4's mission waypoint will not be shown: UDP {MISSION_PORT}: {e}"));
        }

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
        for (name, value) in settings_for_setup(&config.params, config.setup) {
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
            // A helicopter's tail rotor is geared to the main one.
            rotors: if config.params.is_heli() { 1 } else { config.params.rotors() },
            surfaces: [0.0; MAX_SURFACES],
            plane: config.params.is_plane(),
            heli: config.params.is_heli(),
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
            armed: None,
            watch,
            ours: 0,
            setup: config.setup,
            radio: Arc::new(AtomicBool::new(true)),
            still_for: 0,
        })
    }

    /// Whether the radio's channels reach PX4, shared: set it false and
    /// they stop, as when a real radio's link is lost (PX4 goes to its
    /// radio-loss failsafe); true again and they come back.
    pub fn radio_link(&self) -> Arc<AtomicBool> {
        self.radio.clone()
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
        while let Some((f, next)) = next_frame(&self.pending, at) {
            let payload = f.payload;
            if f.id == HIL_ACTUATOR_CONTROLS {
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
                if self.heli {
                    // Each servo -1..1 about its middle, as ours.
                    for (surface, output) in [TAIL_SERVO].into_iter().chain(SWASH_SERVOS).zip(1..) {
                        let signal = control(output);
                        self.surfaces[surface] = if signal.is_finite() { signal.clamp(-1.0, 1.0) } else { 0.0 };
                    }
                }
                // Then its mode flags, armed among them.
                let mode = payload.get(80).copied().unwrap_or(0);
                let armed = mode & mavlink::MODE_FLAG_ARMED != 0;
                if armed && self.armed != Some(true) {
                    // Whatever kept it from arming is past.
                    if let Some(watch) = &mut self.watch {
                        watch.clear_message();
                    }
                }
                self.armed = Some(armed);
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
        if let Some(flow) = input.flow {
            self.send(HIL_OPTICAL_FLOW, 237, &hil_optical_flow(time_us, &flow));
        }

        // The GPS: the ideal one at our own rate, the realistic one as its
        // fixes arrive (see `polot_core::gps`), a lost fix said as none.
        let gps = input.gps;
        if if gps.realistic { gps.fresh } else { self.steps.is_multiple_of(GPS_EVERY) } {
            self.send(HIL_GPS, 124, &hil_gps(time_us, &gps));
        }

        if self.steps.is_multiple_of(RC_EVERY) && self.radio.load(Ordering::Relaxed) {
            let mut p = Vec::with_capacity(42);
            p.extend_from_slice(&((time_us / 1000) as u32).to_le_bytes());
            let mut channels = rc_channels(input, self.setup);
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
        if self.kill > 0 || self.hold_arm > 0 {
            self.ours = OUR_WORDS_STEPS;
        }
        self.ours = self.ours.saturating_sub(1);
        if self.steps.is_multiple_of(STATUS_EVERY) {
            if let Some(watch) = &mut self.watch {
                watch.poll();
                if self.ours > 0 {
                    watch.clear_message();
                }
            }
        }
        self.kill = self.kill.saturating_sub(1);
        self.hold_arm = self.hold_arm.saturating_sub(1);
        let armed = input.controls.armed;
        let turning = self.motors.iter().any(|m| *m > 0.0);
        self.ran |= armed && turning;
        if self.setup == Px4Setup::Autonomy {
            self.still_for = if turning { 0 } else { self.still_for.saturating_add(1) };
            if self.still_for >= DISARMED_AFTER_STILL {
                self.ran = false;
            }
        }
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
        // In the autonomy setup PX4 disarms after a landing by itself
        // (`COM_DISARM_LAND`).
        let watched = input.controls.mode == polot_core::FlightMode::ViewOnly && self.setup == Px4Setup::Fpv;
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

    fn status(&self) -> FcStatus {
        let mut status = self.watch.as_ref().map(|w| w.status().clone()).unwrap_or_default();
        // The motor outputs say it at once, the heartbeat once a second.
        status.armed = self.armed.or(status.armed);
        if status.armed == Some(true) {
            if self.kill > 0 {
                status.message = "kill switch on: motors stopped, PX4 disarms within 5 s".into();
            }
        }
        status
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

/// The optical flow sensor's reading as `HIL_OPTICAL_FLOW`. PX4's sign
/// conventions are the sensor's (see `polot_core::optical_flow`): x about
/// the forward axis, y about the right axis; the gyro turned through in
/// forward-right-down; the distance negative when it has none.
fn hil_optical_flow(time_us: u64, flow: &FlowReading) -> Vec<u8> {
    let mut p = Vec::with_capacity(44);
    p.extend_from_slice(&time_us.to_le_bytes());
    p.extend_from_slice(&((flow.interval * 1e6).round() as u32).to_le_bytes());
    let gyro = ned(flow.gyro);
    for value in [flow.flow.x, flow.flow.y, gyro[0], gyro[1], gyro[2]] {
        p.extend_from_slice(&value.to_le_bytes());
    }
    // The distance, taken this moment.
    p.extend_from_slice(&0u32.to_le_bytes());
    p.extend_from_slice(&flow.distance.unwrap_or(-1.0).to_le_bytes());
    // 25 C, the first sensor, and the quality.
    p.extend_from_slice(&2500i16.to_le_bytes());
    p.extend_from_slice(&[0, flow.quality]);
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
fn rc_channels(input: &FcInput, setup: Px4Setup) -> [u16; 8] {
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
    channels[5] = mode_switch(c.mode, setup);
    channels
}

/// The mode switch's channel: positions 1, 2 and 4 of six; in the autonomy
/// setup horizon has the sixth (position, hold, altitude, stabilized, see
/// `AUTONOMY_PARAMS`).
fn mode_switch(mode: polot_core::FlightMode, setup: Px4Setup) -> u16 {
    use polot_core::FlightMode::*;
    match (setup, mode) {
        (_, Acro) => 1083,
        (_, ViewOnly) => 1250,
        (_, Angle) | (Px4Setup::Fpv, Horizon) => 1583,
        (Px4Setup::Autonomy, Horizon) => 1917,
    }
}

/// One MAVLink 2 frame from system 1, component 51 (a simulator's).
fn frame(sequence: u8, id: u32, extra: u8, payload: &[u8]) -> Vec<u8> {
    mavlink::frame(1, 51, sequence, id, extra, payload)
}

#[cfg(test)]
mod tests {
    use super::*;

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
    fn the_flow_sensor_is_sent_as_px4_reads_it() {
        let reading = FlowReading {
            flow: polot_core::glam::Vec2::new(0.01, -0.02),
            // Rolling right, pitching up, yawing right (body frame: about
            // -Z, +X and -Y).
            gyro: Vec3::new(0.2, -0.3, -0.1),
            interval: 0.02,
            distance: Some(1.5),
            quality: 200,
        };
        let p = hil_optical_flow(7_000_000, &reading);
        assert_eq!(p.len(), 44);
        assert_eq!(u64::from_le_bytes(p[0..8].try_into().unwrap()), 7_000_000);
        assert_eq!(u32::from_le_bytes(p[8..12].try_into().unwrap()), 20_000);
        let floats: Vec<f32> = (0..5).map(|i| f32_at(&p, 12 + 4 * i)).collect();
        assert_eq!(floats, [0.01, -0.02, 0.1, 0.2, 0.3]);
        assert_eq!(f32_at(&p, 36), 1.5);
        assert_eq!(p[43], 200);
        let none = hil_optical_flow(0, &FlowReading { distance: None, ..reading });
        assert!(f32_at(&none, 36) < 0.0);
    }

    fn f32_at(p: &[u8], at: usize) -> f32 {
        f32::from_le_bytes(p[at..at + 4].try_into().unwrap())
    }

    #[test]
    fn the_autonomy_setup_fuses_the_optical_flow() {
        let p = polot_core::Airframe::Hexa.params();
        let s = settings_for_setup(&p, Px4Setup::Autonomy);
        for (name, wanted) in AUTONOMY_FLOW_PARAMS {
            assert_eq!(&value(&s, name), wanted, "{name}");
        }
        // The GPS stays on beside it; the sensor sits by the rangefinder.
        assert!(!s.iter().any(|(n, _)| n == "EKF2_GPS_CTRL"));
        assert_eq!(value(&s, "EKF2_OF_POS_Z"), value(&s, "EKF2_RNG_POS_Z"));
    }

    fn value(settings: &[(String, String)], name: &str) -> String {
        settings.iter().rev().find(|(n, _)| n == name).map(|(_, v)| v.clone()).unwrap_or_default()
    }

    #[test]
    fn the_fpv_setup_is_as_it_was() {
        let p = polot_core::Airframe::Racer.params();
        let fpv = settings_for(&p);
        assert_eq!(fpv, settings_for_setup(&p, Px4Setup::Fpv));
        for (name, v) in PARAMS {
            assert_eq!(&value(&fpv, name), v, "{name}");
        }
        for mode in polot_core::FlightMode::ALL {
            let slot = (mode_switch(mode, Px4Setup::Fpv) - 1000) / 167 + 1;
            // Acro, hold, or stabilized from the middle up.
            assert_eq!(value(&fpv, &format!("COM_FLTMODE{slot}")), ["6", "4", "8", "8"][mode.index() as usize]);
        }
    }

    #[test]
    fn the_autonomy_setup_has_its_modes_and_failsafes() {
        let p = polot_core::Airframe::Hexa.params();
        let s = settings_for_setup(&p, Px4Setup::Autonomy);
        // The '/' key: position, hold, altitude, stabilized; mission and
        // offboard on the switch's other two positions.
        let slots: Vec<String> = (1..=6).map(|i| value(&s, &format!("COM_FLTMODE{i}"))).collect();
        assert_eq!(slots, ["2", "4", "3", "1", "7", "8"]);
        for (mode, wanted) in polot_core::FlightMode::ALL.into_iter().zip(["2", "4", "1", "8"]) {
            let slot = (mode_switch(mode, Px4Setup::Autonomy) - 1000) / 167 + 1;
            assert_eq!(value(&s, &format!("COM_FLTMODE{slot}")), wanted, "{mode:?}");
        }
        for (name, wanted) in [
            ("COM_DISARM_LAND", "2"),
            ("NAV_RCL_ACT", "2"),
            ("NAV_DLL_ACT", "2"),
            ("COM_OF_LOSS_T", "1"),
            ("COM_OBL_RC_ACT", "5"),
            ("COM_LOW_BAT_ACT", "5"),
            ("MC_AIRMODE", "0"),
        ] {
            assert_eq!(value(&s, name), wanted, "{name}");
        }
        // Still the airframe's own geometry and hover.
        assert_eq!(value(&s, "CA_ROTOR_COUNT"), "6");
        assert_eq!(value(&s, "MPC_THR_HOVER"), value(&settings_for(&p), "MPC_THR_HOVER"));
    }

    /// PX4's helicopter mixing (`ActuatorEffectivenessHelicopter::updateSetpoint`)
    /// worked through with the settings given to it, unmixed by the model.
    #[test]
    fn px4_mixes_the_swashplate_as_the_model_unmixes_it() {
        let p = polot_core::Airframe::Heli.params();
        let h = p.heli.unwrap();
        for setup in [Px4Setup::Fpv, Px4Setup::Autonomy] {
            let s = settings_for_setup(&p, setup);
            let num = |name: &str| value(&s, name).parse::<f32>().unwrap_or_else(|_| panic!("{name}"));
            assert_eq!(num("CA_AIRFRAME"), 11.0);
            // Outputs: the ESC, the tail servo, the three swashplate servos.
            let functions: Vec<f32> = (1..=5).map(|i| num(&format!("PWM_MAIN_FUNC{i}"))).collect();
            assert_eq!(functions, [101.0, 201.0, 202.0, 203.0, 204.0]);
            let curve = |name: &str, thrust: f32| {
                let points: Vec<f32> = (0..5).map(|i| num(&format!("{name}{i}"))).collect();
                let at = (thrust.clamp(0.0, 1.0) * 4.0).min(3.999);
                let i = at as usize;
                points[i] + (points[i + 1] - points[i]) * (at - i as f32)
            };
            let mix = |thrust: f32, roll: f32, pitch: f32, yaw: f32| {
                let collective = curve("CA_HELI_PITCH_C", thrust);
                let throttle = curve("CA_HELI_THR_C", thrust);
                let servos: [f32; 3] = std::array::from_fn(|i| {
                    let a = num(&format!("CA_SP0_ANG{i}")).to_radians();
                    collective + pitch * a.cos() - roll * a.sin()
                });
                let tail = yaw
                    + (collective - num("CA_HELI_YAW_CP_O")).abs() * num("CA_HELI_YAW_CP_S")
                    + throttle * num("CA_HELI_YAW_TH_S");
                (throttle, servos, tail)
            };
            let hover = num("MPC_THR_HOVER");
            let (throttle, servos, tail) = mix(hover, 0.0, 0.0, 0.0);
            let (collective, forward, right) = h.unmix(servos);
            println!("{setup:?}: hover at {hover:.3}: collective {:.2} deg, tail {tail:.3}", collective.to_degrees());
            assert!((throttle - h.governed_signal()).abs() < 1e-6);
            assert!((collective - h.trim.collective).abs() < 0.05f32.to_radians(), "{setup:?}: {collective}");
            assert!(forward.abs() < 1e-5 && right.abs() < 1e-5);
            assert!((tail - h.trim.tail).abs() < 0.01, "{setup:?}: tail {tail}, wanted {}", h.trim.tail);
            // A roll torque tilts the disc right, a pitch torque back (nose up).
            let (_, servos, _) = mix(hover, 0.1, 0.0, 0.0);
            let (c, forward, right) = h.unmix(servos);
            assert!((c - collective).abs() < 1e-5 && forward.abs() < 1e-5, "{c} {forward}");
            assert!((right - 0.1 * h.servo_pitch).abs() < 1e-4, "{right}");
            let (_, servos, _) = mix(hover, 0.0, 0.1, 0.0);
            let (c, forward, right) = h.unmix(servos);
            assert!((c - collective).abs() < 1e-5 && right.abs() < 1e-5, "{c} {right}");
            assert!((forward + 0.1 * h.servo_pitch).abs() < 1e-4, "{forward}");
        }
        // In the FPV setup mid-stick is flat pitch, the ends the built-in
        // controller's range, and hover where the built-in one hovers.
        let s = settings_for(&p);
        let num = |name: &str| value(&s, name).parse::<f32>().unwrap();
        assert!(num("CA_HELI_PITCH_C2").abs() < 1e-6);
        assert!((num("CA_HELI_PITCH_C4") * h.servo_pitch - h.collective_range).abs() < 1e-5);
        assert!((num("MPC_THR_HOVER") - p.hover_throttle()).abs() < 1e-6);
    }

    /// PX4 renames parameters between versions, and one it does not know is
    /// only complained of in its log. Checked against the list of the build
    /// in `third_party` when there is one.
    #[test]
    fn the_autonomy_setup_names_only_parameters_px4_has() {
        let list = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("../../third_party/px4/build/px4_sitl_default/parameters.xml");
        let Ok(xml) = fs::read_to_string(&list) else {
            println!("no {}: not checked", list.display());
            return;
        };
        for airframe in polot_core::Airframe::ALL.into_iter().filter(|a| !a.params().is_plane()) {
            for (name, _) in settings_for_setup(&airframe.params(), Px4Setup::Autonomy) {
                assert!(xml.contains(&format!("<parameter name=\"{name}\"")), "PX4 has no parameter {name}");
            }
        }
    }
}
