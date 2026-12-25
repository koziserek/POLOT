//! Flies the aircraft with ArduPilot (ArduPlane or ArduCopter) that keeps its
//! own clock and takes every sensor from us over a serial port: the way a
//! real flight controller board would be flown in the loop.
//!
//! ArduPilot has a driver for outside attitude and heading reference systems
//! (`AP_ExternalAHRS`), and its InertialLabs backend takes a gyro, an
//! accelerometer, a barometer, a compass, a GPS and an airspeed sensor from
//! one stream of packets (`EAHRS_TYPE 5`, `EAHRS_SENSORS 15`, the serial
//! port's protocol 36, `GPS1_TYPE 21`, `ARSPD_TYPE 16`). Its own EKF3 fuses
//! them (`AHRS_EKF_TYPE 3`), so everything it knows of the flight it has from
//! here. We play that device: one packet a step for a copter, 200 a second
//! for a plane, laid out as ArduPilot's own simulated one
//! (`libraries/SITL/SIM_InertialLabs.cpp` in its tree).
//!
//! Its servo outputs come back over MAVLink, as `SERVO_OUTPUT_RAW` asked for
//! at every loop of its scheduler, and the sticks go to it as
//! `RC_CHANNELS_OVERRIDE`. The same MAVLink link carries what a ground
//! station would say: arming, modes, missions, parameters ([`Ground`]).
//!
//! Nothing here waits for the firmware: a step sends what it has and flies
//! the latest outputs heard, as with a Betaflight board in the loop
//! (`betaflight_hitl`). The firmware being on its own clock, the sim has to
//! run in real time against it.
//!
//! Today the firmware is the stock SITL build ([`ArduPilotHitl::launch_sitl`]),
//! with its simulated gyro, barometer, compass, rangefinder and battery
//! removed and its own model of an aircraft left running unheard. The packets
//! go to anything that takes bytes and the MAVLink to anything that passes
//! them, so that a board's two serial ports can take their place.

use std::collections::{HashMap, VecDeque};
use std::fmt::Write as _;
use std::fs::{self, File};
use std::io::{self, ErrorKind, Read, Write};
use std::net::{SocketAddr, TcpListener, TcpStream, UdpSocket};
use std::path::PathBuf;
use std::process::{Child, Command, Stdio};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use polot_core::glam::{EulerRot, Quat, Vec3};
use polot_core::{
    DroneParams, FcInput, FcLinkStats, FcStatus, FlightController, GpsFix, GpsReading, Outputs, PerRotor, Surfaces,
    Waypoint, AILERON, ELEVATOR, MAX_ROTORS, MAX_SURFACES, RUDDER, SPOILER,
};

use crate::ardupilot::{frame as airframe_outputs, from_elevons, rc_channels, settings_for, PlaneOutputs};
use crate::betaflight::die_with_parent;
use crate::frames::{attitude_ned, from_geodetic, geodetic, magnetometer, ned, pressure_at, HOME_ALTITUDE};
use crate::mavlink::{
    self, ardupilot_mode, heartbeat, mission_current, next_frame, position_target, statustext, Frame, COMMAND_LONG,
    HEARTBEAT, MISSION_ACK, MISSION_COUNT, MISSION_ITEM_INT, MISSION_REQUEST, MISSION_REQUEST_INT,
};

/// MAVLink messages the rest of the sim has no use for, with their checksum
/// seeds where we send them.
const SERVO_OUTPUT_RAW: u32 = 36;
const RC_CHANNELS_OVERRIDE: u32 = 70;
const RC_CHANNELS_OVERRIDE_EXTRA: u8 = 124;
const COMMAND_ACK: u32 = 77;
const PARAM_REQUEST_READ: u32 = 20;
const PARAM_REQUEST_READ_EXTRA: u8 = 214;
const PARAM_VALUE: u32 = 22;
const PARAM_SET: u32 = 23;
const PARAM_SET_EXTRA: u8 = 168;
const ATTITUDE: u32 = 30;
const GLOBAL_POSITION_INT: u32 = 33;
const EKF_STATUS_REPORT: u32 = 193;
/// The commands sent.
const SET_MESSAGE_INTERVAL: u16 = 511;
const DO_SET_MODE: u16 = 176;
const ARM_DISARM: u16 = 400;
const PREFLIGHT_CALIBRATION: u16 = 241;
const FIXED_MAG_CAL_YAW: u16 = 42006;
const RUN_PREARM_CHECKS: u16 = 401;
/// We speak as the ground station ArduPilot takes stick overrides from (its
/// `MAV_GCS_SYSID`, 255 unless changed).
const OUR_SYSTEM: u8 = 255;
const OUR_COMPONENT: u8 = 190;

/// What is asked of the firmware's telemetry, and how often (us): the servo
/// outputs as often as it will send them (it refuses an interval of fewer
/// milliseconds than its loop's period in microseconds over 800: the figure
/// here is put in once its `SCHED_LOOP_RATE` is known), the rest for
/// the status and for [`Heard`].
const STREAMS: [(u32, f32); 6] = [
    (SERVO_OUTPUT_RAW, 0.0),
    (EKF_STATUS_REPORT, 500_000.0),
    (GLOBAL_POSITION_INT, 100_000.0),
    (ATTITUDE, 100_000.0),
    (mavlink::MISSION_CURRENT, 500_000.0),
    (mavlink::POSITION_TARGET_GLOBAL_INT, 200_000.0),
];

/// With no servo outputs for this long the firmware is taken to have gone
/// quiet, and the motors stop.
const QUIET: Duration = Duration::from_millis(100);
/// A step for which the outputs flown are older than this counts as missed.
const LATE: Duration = Duration::from_millis(15);
/// The sticks are sent this many steps apart (50 times a second at 1 kHz).
const STICKS_EVERY: u32 = 20;
/// The most delay made up for by sending the craft's turning ahead, s, and
/// the rate of change of the body rates (rad/s/s) beyond which it is a
/// knock and not flight, as for a Betaflight board in the loop.
const MAX_LEAD: f32 = 0.004;
/// How long the servo outputs are watched for the answer to a probe's step, s.
const PROBE_WATCH: f32 = 0.3;
const MAX_RATE_CHANGE: f32 = 1000.0;

/// The InertialLabs driver's own figure for gravity, m/s².
const ILABS_GRAVITY: f32 = 9.8106;
/// A pitot tube's offset, Pa: ArduPilot takes an airspeed sensor that reads
/// nothing at all at rest for one that was never calibrated.
const PITOT_OFFSET: f32 = 12.0;
/// Air density at sea level, kg/m³.
const SEA_LEVEL_DENSITY: f32 = 1.225;
/// The GPS week and the time of it our clock starts from: any will do, the
/// firmware only wants it to move on.
const GPS_WEEK: u16 = 2400;
const GPS_WEEK_START_MS: f64 = 100_000.0;
/// Fixes a second, from the ideal receiver (the realistic one says when).
const GPS_EVERY: f32 = 0.1;

/// The accelerometer offsets written after ArduPilot's own calibration,
/// m/s²: ours has none, and a zero is taken for "never calibrated".
const NO_OFFSET: f32 = 1e-4;
const LOOP_RATE: &str = "SCHED_LOOP_RATE";
const ACCEL_OFFSETS: [&str; 3] = ["INS_ACCOFFS_X", "INS_ACCOFFS_Y", "INS_ACCOFFS_Z"];
const COMPASS_OFFSETS: [&str; 3] = ["COMPASS_OFS_X", "COMPASS_OFS_Y", "COMPASS_OFS_Z"];

/// The MAVLink link to the firmware: bytes out, and whatever has come in.
/// A UDP socket for the SITL build; a serial port for a board.
pub trait MavPort: Send {
    fn send(&mut self, bytes: &[u8]);
    /// Add everything that has arrived to `into`, without waiting.
    fn receive(&mut self, into: &mut Vec<u8>);
}

/// MAVLink over UDP, to a firmware that sends first (`udpclient:` on its side).
pub struct UdpPort {
    socket: UdpSocket,
    firmware: Option<SocketAddr>,
}

impl UdpPort {
    /// Listen on a port of the machine's choosing; `port` says which.
    pub fn bind() -> io::Result<Self> {
        let socket = UdpSocket::bind(("127.0.0.1", 0))?;
        socket.set_nonblocking(true)?;
        Ok(Self { socket, firmware: None })
    }

    pub fn port(&self) -> u16 {
        self.socket.local_addr().map_or(0, |a| a.port())
    }
}

impl MavPort for UdpPort {
    fn send(&mut self, bytes: &[u8]) {
        if let Some(to) = self.firmware {
            let _ = self.socket.send_to(bytes, to);
        }
    }

    fn receive(&mut self, into: &mut Vec<u8>) {
        let mut buf = [0u8; 2048];
        while let Ok((n, from)) = self.socket.recv_from(&mut buf) {
            self.firmware = Some(from);
            into.extend_from_slice(&buf[..n]);
        }
    }
}

/// The sensor packets over TCP, to a firmware that connects to us
/// (`tcpclient:` on its side). It never waits: a packet that will not go is
/// dropped whole, as a full serial port would lose it.
pub struct TcpFeed {
    listener: TcpListener,
    stream: Option<TcpStream>,
    /// The rest of a packet the socket took only the start of.
    rest: Vec<u8>,
}

impl TcpFeed {
    pub fn bind() -> io::Result<Self> {
        let listener = TcpListener::bind(("127.0.0.1", 0))?;
        listener.set_nonblocking(true)?;
        Ok(Self { listener, stream: None, rest: Vec::new() })
    }

    pub fn port(&self) -> u16 {
        self.listener.local_addr().map_or(0, |a| a.port())
    }
}

impl Write for TcpFeed {
    fn write(&mut self, packet: &[u8]) -> io::Result<usize> {
        if self.stream.is_none() {
            let (stream, _) = self.listener.accept()?;
            stream.set_nodelay(true)?;
            stream.set_nonblocking(true)?;
            self.stream = Some(stream);
        }
        let stream = self.stream.as_mut().unwrap();
        // The firmware says nothing on this port; whatever it does is dropped.
        let mut scrap = [0u8; 256];
        while matches!(stream.read(&mut scrap), Ok(n) if n > 0) {}
        let result: io::Result<usize> = (|| {
            while !self.rest.is_empty() {
                let n = stream.write(&self.rest)?;
                self.rest.drain(..n);
            }
            let n = stream.write(packet)?;
            self.rest.extend_from_slice(&packet[n..]);
            Ok(packet.len())
        })();
        if let Err(e) = &result {
            if e.kind() != ErrorKind::WouldBlock {
                // Gone: wait for it to connect again.
                self.stream = None;
                self.rest.clear();
            }
        }
        result
    }

    fn flush(&mut self) -> io::Result<()> {
        Ok(())
    }
}

/// What one InertialLabs packet says, in ArduPilot's frames: the body
/// forward-right-down, the world north-east-down.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Sample {
    /// Milliseconds into the GPS week, and the week.
    pub time_ms: u32,
    pub week: u16,
    /// Specific force, m/s², and rates of turn, rad/s.
    pub accel: [f32; 3],
    pub gyro: [f32; 3],
    /// Static pressure, Pa, and the height it stands for, m above sea level.
    pub pressure: f32,
    pub altitude: f32,
    /// The compass, gauss.
    pub field: [f32; 3],
    /// Roll, pitch, yaw, rad.
    pub attitude: [f32; 3],
    /// The GPS: velocity (m/s, north-east-down), latitude and longitude
    /// (degrees), height above sea level (m), the kind of fix (0 none, 2 a
    /// 2D one, 3 a 3D one), satellites, and whether it is a new fix.
    pub velocity: [f32; 3],
    pub latitude: f64,
    pub longitude: f64,
    pub gps_altitude: f32,
    pub fix: u8,
    pub satellites: u8,
    pub new_fix: bool,
    /// The pitot tube: differential pressure, Pa, and true airspeed, m/s.
    pub pitot: f32,
    pub airspeed: f32,
    /// The supply, V.
    pub voltage: f32,
}

/// The messages in one packet, in order, as ArduPilot's simulated device
/// sends them (`SIM_InertialLabs.h`).
const ILABS_MESSAGES: [u8; 32] = [
    0x01, 0x3C, 0x23, 0x21, 0x25, 0x24, 0x07, 0x12, 0x10, 0x58, 0x57, 0x53, 0x4a, 0x3b, 0x30, 0x32, 0x3e, 0x36, 0x41,
    0xc0, 0x28, 0x86, 0x8a, 0x8d, 0x50, 0x52, 0x5a, 0x33, 0x3a, 0x40, 0x42, 0x54,
];
/// A whole packet's length, bytes.
pub const ILABS_PACKET: usize = 197;

/// One packet of the InertialLabs protocol. The device's body axes are
/// right, forward, up and its world east, north, up; the scales are those of
/// `AP_ExternalAHRS_InertialLabs.cpp`, which reads it.
pub fn ilabs_packet(s: &Sample) -> Vec<u8> {
    let mut p = Vec::with_capacity(ILABS_PACKET);
    // The header: its length is the whole packet's less the two magic bytes.
    p.extend_from_slice(&[0xAA, 0x55, 0x01, 0x95]);
    p.extend_from_slice(&((ILABS_PACKET - 2) as u16).to_le_bytes());
    p.push(ILABS_MESSAGES.len() as u8);
    p.extend_from_slice(&ILABS_MESSAGES);
    let i32s = |p: &mut Vec<u8>, v: [f64; 3]| v.iter().for_each(|x| p.extend_from_slice(&(x.round() as i32).to_le_bytes()));
    let i16s = |p: &mut Vec<u8>, v: &[f64]| v.iter().for_each(|x| p.extend_from_slice(&(x.round() as i16).to_le_bytes()));
    let u16s = |p: &mut Vec<u8>, v: &[u16]| v.iter().for_each(|x| p.extend_from_slice(&x.to_le_bytes()));
    // Forward-right-down as right-forward-up, scaled.
    let rfu = |v: [f32; 3], scale: f64| [v[1] as f64 * scale, v[0] as f64 * scale, -v[2] as f64 * scale];
    p.extend_from_slice(&s.time_ms.to_le_bytes());
    p.extend_from_slice(&s.week.to_le_bytes());
    // The accelerometer in millionths of g, the gyro in 1e-5 deg/s.
    i32s(&mut p, rfu(s.accel, 1e6 / ILABS_GRAVITY as f64));
    i32s(&mut p, rfu(s.gyro, 1e5 * 180.0 / std::f64::consts::PI));
    // The barometer: half pascals, and centimetres.
    u16s(&mut p, &[(s.pressure * 0.5).round() as u16]);
    p.extend_from_slice(&((s.altitude * 100.0).round() as i32).to_le_bytes());
    // The compass in units of 10 nT (a gauss is 100,000 nT).
    i16s(&mut p, &rfu(s.field, 1e4));
    // Heading 0..360, pitch and roll, hundredths of a degree.
    let [roll, pitch, yaw] = s.attitude.map(|a| a.to_degrees() as f64 * 100.0);
    u16s(&mut p, &[yaw.rem_euclid(36000.0).round() as u16 % 36000]);
    i16s(&mut p, &[pitch, roll]);
    // Velocity east, north, up, cm/s; the position, 1e-7 degrees and cm.
    let [north, east, down] = s.velocity.map(|v| v as f64 * 100.0);
    i32s(&mut p, [east, north, -down]);
    let place = [s.latitude * 1e7, s.longitude * 1e7, s.gps_altitude as f64 * 100.0];
    i32s(&mut p, place);
    // How sure the device is of them (mm/s, mm), and its status: all well.
    p.extend_from_slice(&[10, 10, 10]);
    u16s(&mut p, &[20, 20, 20, 0]);
    // The fix (ArduPilot adds one: 2 is its 3D fix), no spoofing seen.
    p.extend_from_slice(&[s.fix.saturating_sub(1), 1, s.satellites]);
    i32s(&mut p, place);
    // Speed over the ground, its track, speed up.
    let track = east.atan2(north).to_degrees().rem_euclid(360.0) * 100.0;
    p.extend_from_slice(&(north.hypot(east).round() as i32).to_le_bytes());
    u16s(&mut p, &[track.round() as u16 % 36000]);
    p.extend_from_slice(&((-down).round() as i32).to_le_bytes());
    p.extend_from_slice(&s.time_ms.to_le_bytes());
    // The time is fine and steered; a new position and velocity or none; no jamming.
    p.extend_from_slice(&[0, 12, if s.new_fix { 3 } else { 0 }, 1]);
    // The pitot tube in 1e-4 mbar (a hundredth of a pascal), true airspeed, no wind told.
    p.extend_from_slice(&((s.pitot as f64 * 100.0).round() as i32).to_le_bytes());
    i16s(&mut p, &[s.airspeed as f64 * 100.0, 0.0, 0.0, 0.0]);
    // Air data well; the supply; 25 degrees; status; no second antenna.
    u16s(&mut p, &[0, (s.voltage * 100.0).round() as u16]);
    i16s(&mut p, &[250.0]);
    u16s(&mut p, &[0, 0]);
    i16s(&mut p, &[0.0]);
    p.push(0);
    p.extend_from_slice(&0u32.to_le_bytes());
    // Dilution of precision, thousandths; the solution is good.
    u16s(&mut p, &[1000; 5]);
    p.push(0);
    let sum = p[2..].iter().fold(0u16, |sum, &b| sum.wrapping_add(b as u16));
    p.extend_from_slice(&sum.to_le_bytes());
    debug_assert_eq!(p.len(), ILABS_PACKET);
    p
}

/// The settings laid over the airframe's own (`ardupilot::settings_for`) for
/// a firmware fed through its external AHRS port: `serial` is that port's
/// number, `rate` the packets a second. For the SITL build its simulated
/// sensors are taken away too.
pub fn external_ahrs_settings(p: &DroneParams, serial: u8, rate: u32, sitl: bool) -> String {
    let mut s = settings_for(p);
    // The rangefinder and the flow sensor of the SITL path are read from the
    // firmware's own simulator, which here models some other aircraft.
    s = s.replace("RNGFND1_TYPE 100\n", "RNGFND1_TYPE 0\n").replace("FLOW_TYPE 5\n", "FLOW_TYPE 0\n");
    let _ = write!(
        s,
        "# Every sensor from the external AHRS port, fused by its own EKF3.\n\
         AHRS_EKF_TYPE 3\nEK2_ENABLE 0\nEK3_ENABLE 1\nEAHRS_TYPE 5\nEAHRS_RATE {rate}\nEAHRS_SENSORS 15\n\
         SERIAL{serial}_PROTOCOL 36\nSERIAL{serial}_BAUD 460\nGPS1_TYPE 21\nINS_GYR_CAL 1\n\
         # Its checks before arming stay on: they are what says the fed sensors are good.\n\
         ARMING_SKIPCHK 0\n",
    );
    if p.is_plane() {
        // The pitot tube as physics has it: half the density times the
        // speed squared. The loop as fast as the packets come.
        let _ = writeln!(s, "ARSPD_TYPE 16\nARSPD_USE 1\nARSPD_RATIO {}\nSCHED_LOOP_RATE {rate}", 2.0 / SEA_LEVEL_DENSITY);
    }
    if sitl {
        s.push_str(
            "# The SITL build's own simulated sensors, taken away.\n\
             SIM_IMU_COUNT 0\nSIM_BARO_COUNT 0\nSIM_MAG1_DEVID 0\nSIM_MAG2_DEVID 0\nSIM_MAG3_DEVID 0\n\
             COMPASS_USE2 0\nCOMPASS_USE3 0\nBATT_MONITOR 0\n",
        );
    }
    s
}

/// One item of a mission, as [`Ground::fly_mission`] takes them.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct MissionItem {
    /// The `MAV_CMD`: 16 a waypoint, 22 a take-off, 20 return to launch,
    /// 21 land, 17 loiter for ever.
    pub command: u16,
    /// Its first four parameters (a take-off's first is the pitch, degrees).
    pub params: [f32; 4],
    /// Where, in the map's coordinates (X east, Y up from the home's height,
    /// -Z north).
    pub position: Vec3,
}

impl MissionItem {
    pub fn waypoint(position: Vec3) -> Self {
        Self { command: 16, params: [0.0; 4], position }
    }
}

/// What the firmware has said of itself lately, for whoever flies it as a
/// ground station would.
#[derive(Clone, Debug, Default)]
pub struct Heard {
    /// The one-time calibrations are done (or were not needed).
    pub ready: bool,
    /// Its estimator's flags (`EKF_STATUS_REPORT`): bit 0 attitude, 1 and 2
    /// velocity, 3 relative and 4 absolute position across, 5 height.
    pub ekf_flags: Option<u16>,
    /// Where its estimator has the craft, in the map's coordinates, and how
    /// fast (m/s, the map's axes).
    pub position: Option<Vec3>,
    pub velocity: Option<Vec3>,
    /// Its attitude: roll, pitch, yaw, rad.
    pub attitude: Option<[f32; 3]>,
    /// The result of the latest of each command it acknowledged (0 accepted).
    pub acks: HashMap<u16, u8>,
    /// Whether it took the mission sent last.
    pub mission_accepted: Option<bool>,
    /// The parameters it has told the value of.
    pub params: HashMap<String, f32>,
    /// Everything it said in words, with our clock's time, s.
    pub texts: Vec<(f64, String)>,
    /// From each [`Ground::probe_delay`]: microseconds from the packet that
    /// carried the step in the gyro to the first servo output that moved for
    /// it, or none if none did.
    pub delays_us: Vec<Option<u32>>,
    /// The servo outputs heard during the latest probe: microseconds since
    /// its step went out, and the first eight outputs, us.
    pub trace: Vec<(u32, [u16; 8])>,
    /// Servo output messages heard, and the longest wait between two, us.
    pub outputs: u64,
    pub longest_gap_us: u32,
    /// Sensor packets sent, and those the port would not take.
    pub packets: u64,
    pub dropped: u64,
}

enum Order {
    Command(u16, [f32; 7]),
    Mission(Vec<MissionItem>),
    Param(String, f32),
    Probe { rate: f32, length: f32 },
}

#[derive(Default)]
struct Shared {
    orders: VecDeque<Order>,
    heard: Heard,
}

/// The ground station's side of the firmware, for a test or the game to
/// hold while the sim's thread flies: orders in, what was heard out.
#[derive(Clone)]
pub struct Ground(Arc<Mutex<Shared>>);

impl Ground {
    fn order(&self, order: Order) {
        self.0.lock().unwrap().orders.push_back(order);
    }

    /// A `COMMAND_LONG` with its seven parameters.
    pub fn command(&self, command: u16, params: [f32; 7]) {
        self.0.lock().unwrap().heard.acks.remove(&command);
        self.order(Order::Command(command, params));
    }

    /// The firmware's own number of a flight mode (ArduPlane: 5 FBWA, 10
    /// AUTO, 11 RTL, 12 LOITER; ArduCopter: 4 GUIDED, 5 LOITER, 9 LAND).
    pub fn set_mode(&self, mode: u32) {
        self.command(DO_SET_MODE, [1.0, mode as f32, 0.0, 0.0, 0.0, 0.0, 0.0]);
    }

    pub fn arm(&self, armed: bool) {
        self.command(ARM_DISARM, [if armed { 1.0 } else { 0.0 }, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]);
    }

    /// Send a mission (heights above home); `heard().mission_accepted` says
    /// when it has it.
    pub fn fly_mission(&self, items: &[MissionItem]) {
        self.0.lock().unwrap().heard.mission_accepted = None;
        self.order(Order::Mission(items.to_vec()));
    }

    /// Set a parameter; it is sent again until the firmware says it has it.
    pub fn set_param(&self, name: &str, value: f32) {
        self.0.lock().unwrap().heard.params.remove(name);
        self.order(Order::Param(name.to_owned(), value));
    }

    /// Measure the delay round the loop: the roll gyro is fed `rate` (rad/s)
    /// more than the craft turns for `length` seconds, then as much less for
    /// as long, and the servo outputs are watched for the first that moves.
    /// The result is added to `heard().delays_us`.
    pub fn probe_delay(&self, rate: f32, length: f32) {
        self.order(Order::Probe { rate, length });
    }

    /// Start `heard().longest_gap_us` again from nothing.
    pub fn forget_gaps(&self) {
        self.0.lock().unwrap().heard.longest_gap_us = 0;
    }

    pub fn heard(&self) -> Heard {
        self.0.lock().unwrap().heard.clone()
    }
}

/// The one-time calibrations, in order.
#[derive(Clone, Copy, Debug, PartialEq)]
enum Setup {
    /// No heartbeat yet.
    Link,
    /// Asking for the offsets that say whether it was calibrated before.
    Offsets,
    /// Its checks before arming asked for, to hear what it complains of.
    Checks,
    Accelerometer,
    Compass,
    Done,
}

/// A step in the gyro under way, see [`Ground::probe_delay`].
struct Probe {
    rate: f32,
    length: f32,
    /// When the first packet with the step went, by our clock and the wall's.
    began: Option<(f64, Instant)>,
    /// Each output's mean before the step, and how far from it counts as moved.
    still: [(f32, f32); 8],
    found: bool,
}

pub struct ArduPilotHitlConfig {
    /// ArduCopter's SITL executable and its default parameters, as for
    /// `ArduPilotSitl`; ArduPlane's are taken from beside them.
    pub binary: PathBuf,
    pub defaults: PathBuf,
    /// Where the firmware keeps its saved parameters and logs.
    pub workdir: PathBuf,
    pub params: DroneParams,
    /// How far ahead the craft's turning is sent to make up for the delay
    /// round the loop, s (at most 4 ms); 0 for none.
    pub lead: f32,
}

pub struct ArduPilotHitl {
    /// The SITL build, when that is the firmware.
    child: Option<Child>,
    sensors: Box<dyn Write + Send>,
    mav: Box<dyn MavPort>,
    /// MAVLink bytes not yet a whole frame.
    pending: Vec<u8>,
    sequence: u8,
    /// The autopilot's system id, from its heartbeat, and when it first came.
    system: u8,
    heartbeat_at: Option<f64>,
    motors: PerRotor,
    surfaces: Surfaces,
    /// Which of the firmware's outputs drives each of our rotors.
    outputs: &'static [usize],
    plane: bool,
    surfaces_of: PlaneOutputs,
    /// Our own clock, s: sim time starts again on a reset.
    time: f64,
    steps: u32,
    /// Seconds between packets, since the last, and the gyro's and the
    /// accelerometer's readings added up since, to send their mean.
    period: f32,
    since_packet: f32,
    summed: (Vec3, Vec3, u32),
    lead: f32,
    last_rates: Option<Vec3>,
    /// The GPS's latest fix, held between fixes, and the time since.
    gps: GpsReading,
    since_fix: f32,
    /// For the barometer's noise.
    random: u32,
    last_output: Option<Instant>,
    /// The latest servo outputs, for a probe to know how still they were.
    recent: VecDeque<[u16; 8]>,
    probe: Option<Probe>,
    status: FcStatus,
    kept_text: Option<u16>,
    target: Option<(Vec3, f64)>,
    mission_seq: Option<u16>,
    greeted: f64,
    asked: f64,
    setup: Setup,
    setup_asked: f64,
    /// It has said its accelerometer, its compass wants calibrating; and
    /// each has been since.
    complains: [bool; 2],
    calibrated: [bool; 2],
    /// Parameters to set, each with when it was last sent.
    wanted: Vec<(String, f32, f64)>,
    /// The mission being sent.
    mission: Option<Vec<MissionItem>>,
    shared: Arc<Mutex<Shared>>,
    link: FcLinkStats,
}

impl ArduPilotHitl {
    /// A controller on the two links given: the sensor packets go to
    /// `sensors`, `rate` a second, and MAVLink passes over `mav`.
    pub fn new(params: &DroneParams, sensors: Box<dyn Write + Send>, mav: Box<dyn MavPort>, rate: u32, lead: f32) -> Self {
        let plane = params.is_plane();
        let (_, outputs) = airframe_outputs(params.airframe.layout());
        // (A glider has no motor for output 3 to drive.)
        let outputs = if params.motors.is_empty() { &[][..] } else { outputs };
        let surfaces_of = if !plane {
            PlaneOutputs::None
        } else if params.has_elevons() {
            PlaneOutputs::Elevons
        } else if params.is_glider() {
            PlaneOutputs::Glider
        } else {
            PlaneOutputs::Usual
        };
        Self {
            child: None,
            sensors,
            mav,
            pending: Vec::new(),
            sequence: 0,
            system: 1,
            heartbeat_at: None,
            motors: [0.0; MAX_ROTORS],
            surfaces: [0.0; MAX_SURFACES],
            outputs,
            plane,
            surfaces_of,
            time: 0.0,
            steps: 0,
            period: 1.0 / rate as f32,
            since_packet: 0.0,
            summed: (Vec3::ZERO, Vec3::ZERO, 0),
            lead: lead.clamp(0.0, MAX_LEAD),
            last_rates: None,
            gps: GpsReading::default(),
            since_fix: GPS_EVERY,
            random: 0x2545_F491,
            last_output: None,
            recent: VecDeque::new(),
            probe: None,
            status: FcStatus::default(),
            kept_text: None,
            target: None,
            mission_seq: None,
            greeted: -1.0,
            asked: -10.0,
            setup: Setup::Link,
            setup_asked: 0.0,
            complains: [false; 2],
            calibrated: [false; 2],
            wanted: Vec::new(),
            mission: None,
            shared: Arc::default(),
            link: FcLinkStats::default(),
        }
    }

    /// Packets a second for an airframe: every step for a multirotor, whose
    /// rate loop wants the gyro fresh; 200 for a plane.
    pub fn rate_for(params: &DroneParams) -> u32 {
        if params.is_plane() {
            200
        } else {
            1000
        }
    }

    /// Start the stock SITL build as the firmware. Its external AHRS port is
    /// its SERIAL4, which connects to us over TCP; its SERIAL0 sends MAVLink
    /// to us over UDP. It needs a model of its own to run at all: it gets its
    /// built-in one (`quad` or `plane`), which flies what it likes at
    /// ArduPilot's usual home in Australia with nothing listening: the
    /// simulated sensors that would read it are all taken away
    /// ([`external_ahrs_settings`]).
    pub fn launch_sitl(config: &ArduPilotHitlConfig) -> io::Result<Self> {
        let plane = config.params.is_plane();
        if config.params.is_heli() {
            return Err(io::Error::new(ErrorKind::Unsupported, "no helicopter through the external AHRS port yet"));
        }
        let (binary, defaults) = if plane {
            (config.binary.with_file_name("arduplane"), config.defaults.with_file_name("arduplane-defaults.parm"))
        } else {
            (config.binary.clone(), config.defaults.clone())
        };
        for file in [&binary, &defaults] {
            if !file.is_file() {
                return Err(io::Error::new(
                    ErrorKind::NotFound,
                    format!("ArduPilot SITL not found at {} (run scripts/build-ardupilot.sh)", file.display()),
                ));
            }
        }
        let workdir = config.workdir.join(format!("{}-hitl", config.params.airframe.key()));
        fs::create_dir_all(&workdir)?;
        let rate = Self::rate_for(&config.params);
        let ours = workdir.join("polot.parm");
        if !ours.exists() {
            fs::write(&ours, external_ahrs_settings(&config.params, 4, rate, true))?;
        }
        let feed = TcpFeed::bind()?;
        let mav = UdpPort::bind()?;
        // Its other serial ports listen on TCP from this port up: clear of
        // an ordinary SITL's 5760.
        let base = 25_760 + (std::process::id() % 400) as u16 * 10;
        let log = File::create(workdir.join("sitl.log"))?;
        let mut command = Command::new(&binary);
        command
            .current_dir(&workdir)
            .args(["--model", if plane { "plane" } else { "quad" }])
            .args(["--speedup", "1", "--instance", "7", "--base-port", &base.to_string()])
            .args(["--serial0", &format!("udpclient:127.0.0.1:{}", mav.port())])
            .args(["--serial4", &format!("tcpclient:127.0.0.1:{}", feed.port())])
            .arg("--defaults")
            .arg(format!("{},{}", defaults.display(), ours.display()))
            .stdin(Stdio::null())
            .stdout(log.try_clone()?)
            .stderr(log);
        die_with_parent(&mut command);
        let child = command.spawn()?;
        crate::sched::make_process_responsive(child.id());
        let mut fc = Self::new(&config.params, Box::new(feed), Box::new(mav), rate, config.lead);
        fc.child = Some(child);
        Ok(fc)
    }

    /// The ground station's side, to keep when the controller goes to the sim.
    pub fn ground(&self) -> Ground {
        Ground(self.shared.clone())
    }

    fn send(&mut self, id: u32, extra: u8, payload: &[u8]) {
        let frame = mavlink::frame(OUR_SYSTEM, OUR_COMPONENT, self.sequence, id, extra, payload);
        self.sequence = self.sequence.wrapping_add(1);
        self.mav.send(&frame);
    }

    fn command(&mut self, command: u16, params: [f32; 7]) {
        let mut p = Vec::with_capacity(33);
        for param in params {
            p.extend_from_slice(&param.to_le_bytes());
        }
        p.extend_from_slice(&command.to_le_bytes());
        p.extend_from_slice(&[self.system, 1, 0]);
        self.send(COMMAND_LONG, mavlink::crc_extra(COMMAND_LONG), &p);
    }

    fn param_message(&mut self, id: u32, extra: u8, head: &[u8], name: &str, tail: &[u8]) {
        let mut p = head.to_vec();
        p.extend_from_slice(&[self.system, 1]);
        let mut id16 = [0u8; 16];
        id16[..name.len().min(16)].copy_from_slice(&name.as_bytes()[..name.len().min(16)]);
        p.extend_from_slice(&id16);
        p.extend_from_slice(tail);
        self.send(id, extra, &p);
    }

    /// Take in everything the firmware has said; true if servo outputs came.
    fn receive(&mut self) -> bool {
        let mut data = std::mem::take(&mut self.pending);
        self.mav.receive(&mut data);
        let (mut at, mut fresh) = (0, false);
        while let Some((f, next)) = next_frame(&data, at) {
            fresh |= self.take(&f);
            at = next;
        }
        // A start of a frame is kept for the rest of it; rubbish is not.
        data.drain(..at.min(data.len()));
        if data.len() > 4096 {
            data.clear();
        }
        self.pending = data;
        fresh
    }

    fn take(&mut self, f: &Frame) -> bool {
        // The autopilot itself, not something it passes on.
        if f.component != 1 {
            return false;
        }
        let byte = |i: usize| f.payload.get(i).copied().unwrap_or(0);
        let u16_at = |i: usize| u16::from_le_bytes([byte(i), byte(i + 1)]);
        let i32_at = |i: usize| i32::from_le_bytes([byte(i), byte(i + 1), byte(i + 2), byte(i + 3)]);
        let f32_at = |i: usize| f32::from_le_bytes([byte(i), byte(i + 1), byte(i + 2), byte(i + 3)]);
        if f.id == SERVO_OUTPUT_RAW {
            let mut pwm = [0u16; 16];
            for (i, value) in pwm.iter_mut().enumerate() {
                // Outputs 9 to 16 follow the port's number.
                *value = u16_at(if i < 8 { 4 + 2 * i } else { 21 + 2 * (i - 8) });
            }
            self.fly(&pwm);
            return true;
        }
        let mut shared = self.shared.lock().unwrap();
        let heard = &mut shared.heard;
        if let Some((armed, custom)) = heartbeat(f) {
            self.system = f.system;
            self.heartbeat_at.get_or_insert(self.time);
            if armed && self.status.armed != Some(true) {
                self.status.message.clear();
            }
            self.status.armed = Some(armed);
            self.status.mode = ardupilot_mode(custom, self.plane).to_string();
        } else if let Some(text) = statustext(f) {
            heard.texts.push((self.time, text.words.clone()));
            // Its checks before arming, on what it was never calibrated for.
            self.complains[0] |= text.words.contains("Accel calibration needed");
            self.complains[1] |= text.words.contains("Compass not calibrated");
            if text.piece > 0 {
                if self.kept_text == Some(text.id) {
                    self.status.message.push_str(&text.words);
                }
            } else if text.severity <= 4 && !text.words.trim().is_empty() {
                self.status.message = text.words;
                self.kept_text = Some(text.id);
            } else {
                self.kept_text = None;
            }
        } else if let Some(seq) = mission_current(f) {
            self.mission_seq = Some(seq);
        } else if let Some(at) = position_target(f) {
            self.target = Some((at, self.time));
        } else {
            match f.id {
                COMMAND_ACK => {
                    heard.acks.insert(u16_at(0), byte(2));
                }
                EKF_STATUS_REPORT => heard.ekf_flags = Some(u16_at(20)),
                GLOBAL_POSITION_INT => {
                    heard.position = Some(from_geodetic(i32_at(4) as f64 * 1e-7, i32_at(8) as f64 * 1e-7, i32_at(12) as f64 * 1e-3));
                    // North, east, down in cm/s.
                    let v = |i: usize| i16::from_le_bytes([byte(i), byte(i + 1)]) as f32 * 0.01;
                    heard.velocity = Some(Vec3::new(v(22), -v(24), -v(20)));
                }
                ATTITUDE => heard.attitude = Some([f32_at(4), f32_at(8), f32_at(12)]),
                PARAM_VALUE => {
                    let name: Vec<u8> = (8..24).map(byte).take_while(|&b| b != 0).collect();
                    heard.params.insert(String::from_utf8_lossy(&name).into_owned(), f32_at(0));
                }
                MISSION_REQUEST | MISSION_REQUEST_INT => {
                    let seq = u16_at(0);
                    drop(shared);
                    self.send_mission_item(seq);
                }
                MISSION_ACK => {
                    if self.mission.take().is_some() {
                        heard.mission_accepted = Some(byte(2) == 0);
                    }
                }
                _ => {}
            }
        }
        false
    }

    /// Item `seq` of the mission being sent. ArduPilot keeps its home as
    /// item 0, whatever is sent for it: ours start at 1.
    fn send_mission_item(&mut self, seq: u16) {
        let Some(items) = &self.mission else { return };
        let item = match seq.checked_sub(1).and_then(|i| items.get(i as usize)) {
            Some(item) => *item,
            None => MissionItem::waypoint(Vec3::ZERO),
        };
        let (lat, lon, _) = geodetic(item.position);
        let mut p = Vec::with_capacity(38);
        for param in item.params {
            p.extend_from_slice(&param.to_le_bytes());
        }
        p.extend_from_slice(&((lat * 1e7).round() as i32).to_le_bytes());
        p.extend_from_slice(&((lon * 1e7).round() as i32).to_le_bytes());
        p.extend_from_slice(&item.position.y.to_le_bytes());
        p.extend_from_slice(&seq.to_le_bytes());
        p.extend_from_slice(&item.command.to_le_bytes());
        // Its autopilot, heights over home, not current, go on, a mission.
        p.extend_from_slice(&[self.system, 1, 3, 0, 1, 0]);
        self.send(MISSION_ITEM_INT, mavlink::crc_extra(MISSION_ITEM_INT), &p);
    }

    /// The firmware's servo outputs (us) as our motors and surfaces, the way
    /// `ArduPilotSitl` reads the same outputs off its physics link.
    fn fly(&mut self, pwm: &[u16; 16]) {
        let now = Instant::now();
        let throttle = |output: usize| ((pwm[output] as f32 - 1000.0) / 1000.0).clamp(0.0, 1.0);
        let servo = |output: usize| ((pwm[output] as f32 - 1500.0) / 500.0).clamp(-1.0, 1.0);
        for (motor, &output) in self.motors.iter_mut().zip(self.outputs) {
            *motor = throttle(output);
        }
        match self.surfaces_of {
            PlaneOutputs::None => {}
            PlaneOutputs::Elevons => {
                let [aileron, elevator] = from_elevons(servo(0), servo(1));
                self.surfaces[AILERON] = aileron;
                self.surfaces[ELEVATOR] = elevator;
            }
            PlaneOutputs::Usual | PlaneOutputs::Glider => {
                // A high aileron signal rolls right, a high elevator signal
                // raises the nose, a high rudder signal swings it right.
                for (surface, output) in [(AILERON, 0), (ELEVATOR, 1), (RUDDER, 3)] {
                    self.surfaces[surface] = servo(output);
                }
            }
        }
        if self.surfaces_of == PlaneOutputs::Glider {
            // The throttle stick, passed through to output 5: at the bottom
            // the airbrakes are right out.
            self.surfaces[SPOILER] = 1.0 - throttle(4);
        }

        let mut first = [0u16; 8];
        first.copy_from_slice(&pwm[..8]);
        let mut shared = self.shared.lock().unwrap();
        let heard = &mut shared.heard;
        heard.outputs += 1;
        if let Some(last) = self.last_output {
            heard.longest_gap_us = heard.longest_gap_us.max((now - last).as_micros() as u32);
        }
        self.last_output = Some(now);
        match &mut self.probe {
            Some(Probe { began: Some((_, began)), still, found, .. }) => {
                let since = (now - *began).as_micros() as u32;
                heard.trace.push((since, first));
                let moved = first.iter().zip(still.iter()).any(|(&us, &(mean, far))| (us as f32 - mean).abs() > far);
                if moved && !*found {
                    *found = true;
                    heard.delays_us.push(Some(since));
                }
            }
            // Before the step and after its answer they are only kept.
            _ => {
                if self.recent.len() == 64 {
                    self.recent.pop_front();
                }
                self.recent.push_back(first);
            }
        }
    }

    /// One packet of sensors when it is due, made from this step and the
    /// ones since the last.
    fn feed(&mut self, input: &FcInput) {
        // The turning sent ahead by the lead, from how the true rates change.
        let rates = input.state.angular_velocity;
        let ahead = match self.last_rates.filter(|_| input.dt > 0.0) {
            Some(last) => ((rates - last) / input.dt).clamp_length_max(MAX_RATE_CHANGE),
            None => Vec3::ZERO,
        };
        self.last_rates = Some(rates);
        self.summed.0 += input.imu.gyro + ahead * self.lead;
        self.summed.1 += input.imu.accel;
        self.summed.2 += 1;
        if input.gps.fresh {
            self.gps = input.gps;
        }
        self.since_fix += input.dt;
        self.since_packet += input.dt;
        if self.since_packet + 1e-6 < self.period {
            return;
        }
        self.since_packet -= self.period;
        let (gyro, accel, n) = std::mem::take(&mut self.summed);
        let mut gyro = ned(gyro / n as f32);
        let mut began = false;
        let mut ended = false;
        if let Some(probe) = &mut self.probe {
            let since = probe.began.map_or(0.0, |(t, _)| (self.time - t) as f32);
            began = probe.began.is_none();
            // Up for its length, then down for as long: the angle the
            // firmware adds up from it comes back to nothing.
            if since < probe.length {
                gyro[0] += probe.rate;
            } else if since < 2.0 * probe.length {
                gyro[0] -= probe.rate;
            } else if since > PROBE_WATCH {
                ended = true;
            }
        }
        // A new fix when the realistic receiver has one, or ten times a
        // second from the ideal one.
        let new_fix = if self.gps.realistic { input.gps.fresh } else { self.since_fix >= GPS_EVERY };
        if new_fix {
            self.since_fix = 0.0;
        }
        let s = input.state;
        let q = attitude_ned(s.rotation);
        let (yaw, pitch, roll) = Quat::from_xyzw(q[1], q[2], q[3], q[0]).to_euler(EulerRot::ZYX);
        let altitude = HOME_ALTITUDE + s.position.y as f64;
        // A barometer is never quite still, and ArduPilot takes one that is
        // for a dead one: a quarter of a metre of noise, as its own
        // simulated device has.
        self.random = self.random.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
        let noise = ((self.random >> 8) as f64 / (1u32 << 24) as f64 - 0.5) * 0.5;
        // What the pitot tube feels goes with the air's density up here.
        let density = SEA_LEVEL_DENSITY * (1.0 - 2.255_77e-5 * altitude as f32).powf(4.255_88);
        let airspeed = input.airspeed.max(0.0);
        let (latitude, longitude, gps_altitude) = geodetic(self.gps.position);
        let sample = Sample {
            time_ms: ((GPS_WEEK_START_MS + self.time * 1000.0) % 604_800_000.0) as u32,
            week: GPS_WEEK,
            accel: ned(accel / n as f32),
            gyro,
            pressure: pressure_at(altitude + noise) as f32,
            altitude: altitude as f32,
            field: magnetometer(s.rotation),
            attitude: [roll, pitch, yaw],
            velocity: ned(self.gps.velocity),
            latitude,
            longitude,
            gps_altitude: gps_altitude as f32,
            fix: match self.gps.fix {
                GpsFix::None => 0,
                GpsFix::Fix2d => 2,
                GpsFix::Fix3d => 3,
            },
            satellites: self.gps.satellites,
            new_fix,
            pitot: PITOT_OFFSET + 0.5 * density * airspeed * airspeed,
            airspeed,
            voltage: s.battery_voltage,
        };
        let sent = self.sensors.write(&ilabs_packet(&sample)).is_ok();
        let mut shared = self.shared.lock().unwrap();
        if sent {
            shared.heard.packets += 1;
        } else {
            shared.heard.dropped += 1;
        }
        if let Some(probe) = &mut self.probe {
            if began && sent {
                probe.began = Some((self.time, Instant::now()));
                shared.heard.trace.clear();
            }
            if ended {
                if !probe.found {
                    shared.heard.delays_us.push(None);
                }
                self.probe = None;
            }
        }
    }

    /// A heartbeat of our own once a second, and every few seconds the
    /// streams asked for again (the firmware may have restarted).
    fn greet(&mut self) {
        if self.heartbeat_at.is_none() || self.time - self.greeted < 1.0 {
            return;
        }
        self.greeted = self.time;
        // Custom mode, a ground station, no autopilot, base mode, status, version 3.
        self.send(HEARTBEAT, mavlink::crc_extra(HEARTBEAT), &[0, 0, 0, 0, 6, 8, 0, 0, 3]);
        if self.time - self.asked >= 5.0 {
            let Some(loop_rate) = self.shared.lock().unwrap().heard.params.get(LOOP_RATE).copied() else {
                // How fast its scheduler runs: asked until it says.
                self.param_message(PARAM_REQUEST_READ, PARAM_REQUEST_READ_EXTRA, &(-1i16).to_le_bytes(), LOOP_RATE, &[]);
                return;
            };
            self.asked = self.time;
            for (id, every_us) in STREAMS {
                // (It takes whole milliseconds, and none under the loop's
                // period over 800.)
                let every_us = if id == SERVO_OUTPUT_RAW { (1250.0 / loop_rate.max(1.0)).ceil() * 1000.0 } else { every_us };
                self.command(SET_MESSAGE_INTERVAL, [id as f32, every_us, 0.0, 0.0, 0.0, 0.0, 0.0]);
            }
        }
    }

    /// The one-time calibrations: a firmware that has never had its
    /// accelerometer or its compass calibrated (their offsets are all zero,
    /// or its checks before arming say so) will not arm. Its own quick
    /// calibrations are run while the craft stands still: the
    /// accelerometer's, which takes the craft to be level, and after it the
    /// offsets are written as the next to nothing they are (a plane on its
    /// wheels is not level); the compass's from the heading we know it
    /// stands at.
    fn calibrate(&mut self, input: &FcInput) {
        let Some(up_since) = self.heartbeat_at else { return };
        // Asked at most once a second, and not while its parameters load.
        if self.time - up_since < 3.0 || self.time - self.setup_asked < 1.0 {
            return;
        }
        let (heard, ekf_attitude) = {
            let shared = self.shared.lock().unwrap();
            (shared.heard.clone(), shared.heard.ekf_flags.is_some_and(|f| f & 1 != 0))
        };
        let zero = |names: &[&str; 3]| -> bool {
            let values: Option<Vec<f32>> = names.iter().map(|n| heard.params.get(*n).copied()).collect();
            values.is_some_and(|v| v.iter().all(|x| *x == 0.0))
        };
        let still = input.on_ground
            && self.status.armed == Some(false)
            && input.state.angular_velocity.length() < 0.02
            && input.state.velocity.length() < 0.05;
        self.setup_asked = self.time;
        match self.setup {
            Setup::Link => self.setup = Setup::Offsets,
            Setup::Offsets => {
                let missing: Vec<&str> =
                    ACCEL_OFFSETS.iter().chain(&COMPASS_OFFSETS).filter(|n| !heard.params.contains_key(**n)).copied().collect();
                for name in &missing {
                    self.param_message(PARAM_REQUEST_READ, PARAM_REQUEST_READ_EXTRA, &(-1i16).to_le_bytes(), name, &[]);
                }
                if missing.is_empty() {
                    self.setup = Setup::Checks;
                }
            }
            Setup::Checks => {
                // Once its estimator is up, or it complains of that alone.
                if ekf_attitude {
                    self.command(RUN_PREARM_CHECKS, [0.0; 7]);
                    self.setup = Setup::Accelerometer;
                    self.setup_asked = self.time + 2.0;
                    let mut shared = self.shared.lock().unwrap();
                    shared.heard.acks.remove(&PREFLIGHT_CALIBRATION);
                    shared.heard.acks.remove(&FIXED_MAG_CAL_YAW);
                }
            }
            Setup::Accelerometer => {
                let needed = !self.calibrated[0] && (zero(&ACCEL_OFFSETS) || self.complains[0]);
                if !self.wanted.is_empty() {
                    // The offsets are on their way.
                } else if !needed {
                    self.setup = Setup::Compass;
                } else if heard.acks.get(&PREFLIGHT_CALIBRATION) == Some(&0) {
                    self.calibrated[0] = true;
                    for name in ACCEL_OFFSETS {
                        self.shared.lock().unwrap().heard.params.remove(name);
                        self.wanted.push((name.to_owned(), NO_OFFSET, -1.0));
                    }
                } else if still && ekf_attitude {
                    // Its simple accelerometer calibration, every few seconds
                    // until it takes it.
                    self.status.message = "calibrating the accelerometer: keep the craft still".to_owned();
                    self.command(PREFLIGHT_CALIBRATION, [0.0, 0.0, 0.0, 0.0, 4.0, 0.0, 0.0]);
                    self.setup_asked = self.time + 3.0;
                }
            }
            Setup::Compass => {
                let needed = !self.calibrated[1] && (zero(&COMPASS_OFFSETS) || self.complains[1]);
                if needed && heard.acks.get(&FIXED_MAG_CAL_YAW) == Some(&0) {
                    self.calibrated[1] = true;
                } else if needed {
                    if still && ekf_attitude {
                        // Its compass calibration from a known heading, at the
                        // place we say (it would wait for its GPS otherwise).
                        self.status.message = "calibrating the compass: keep the craft still".to_owned();
                        let q = attitude_ned(input.state.rotation);
                        let (yaw, _, _) = Quat::from_xyzw(q[1], q[2], q[3], q[0]).to_euler(EulerRot::ZYX);
                        let (latitude, longitude, _) = geodetic(input.state.position);
                        let heading = yaw.to_degrees().rem_euclid(360.0);
                        self.command(FIXED_MAG_CAL_YAW, [heading, 0.0, latitude as f32, longitude as f32, 0.0, 0.0, 0.0]);
                        self.setup_asked = self.time + 3.0;
                    }
                } else {
                    // Its checks once more: what it still complains of is
                    // heard before the craft is said to be ready.
                    self.complains = [false; 2];
                    self.command(RUN_PREARM_CHECKS, [0.0; 7]);
                    self.setup = Setup::Done;
                    self.setup_asked = self.time + 2.0;
                }
            }
            Setup::Done => {
                if (self.complains[0] && !self.calibrated[0]) || (self.complains[1] && !self.calibrated[1]) {
                    self.setup = Setup::Accelerometer;
                } else if !heard.ready {
                    self.status.message.clear();
                    self.shared.lock().unwrap().heard.ready = true;
                }
            }
        }
    }

    /// What the ground station's side has asked for, one order a step, and
    /// the parameters not yet confirmed, each again twice a second.
    fn obey(&mut self) {
        let order = self.shared.lock().unwrap().orders.pop_front();
        match order {
            Some(Order::Command(command, params)) => self.command(command, params),
            Some(Order::Mission(items)) => {
                // Home and the items: the firmware asks for each in turn.
                let count = items.len() as u16 + 1;
                self.mission = Some(items);
                let mut p = count.to_le_bytes().to_vec();
                p.extend_from_slice(&[self.system, 1, 0]);
                self.send(MISSION_COUNT, mavlink::crc_extra(MISSION_COUNT), &p);
            }
            Some(Order::Param(name, value)) => self.wanted.push((name, value, -1.0)),
            Some(Order::Probe { rate, length }) => {
                // How still each output has been lately: a quarter further
                // from its mean than it has been, and 3 us more, counts as
                // moved (a copter's swing to and fro when its loop rings).
                let mut still = [(0.0f32, 0.0f32); 8];
                let n = self.recent.len().max(1) as f32;
                for (i, (mean, far)) in still.iter_mut().enumerate() {
                    *mean = self.recent.iter().map(|o| o[i] as f32).sum::<f32>() / n;
                    let furthest = self.recent.iter().map(|o| (o[i] as f32 - *mean).abs()).fold(0.0, f32::max);
                    *far = 1.25 * furthest + 3.0;
                }
                self.probe = Some(Probe { rate, length, began: None, still, found: false });
            }
            None => {}
        }
        if self.wanted.is_empty() {
            return;
        }
        let confirmed = self.shared.lock().unwrap().heard.params.clone();
        self.wanted.retain(|(name, value, _)| confirmed.get(name).is_none_or(|v| (v - value).abs() > 1e-6 * value.abs().max(1.0)));
        let time = self.time;
        let due: Vec<(String, f32)> =
            self.wanted.iter_mut().filter(|w| time - w.2 >= 0.5).map(|w| (w.2 = time, (w.0.clone(), w.1)).1).collect();
        for (name, value) in due {
            // A 32-bit float (`MAV_PARAM_TYPE_REAL32`).
            self.param_message(PARAM_SET, PARAM_SET_EXTRA, &value.to_le_bytes(), &name, &[9]);
        }
    }
}

impl FlightController for ArduPilotHitl {
    fn step(&mut self, input: &FcInput) -> Outputs {
        self.time += input.dt as f64;
        self.steps = self.steps.wrapping_add(1);
        self.link.steps += 1;
        self.receive();
        let age = self.last_output.map(|t| t.elapsed());
        if age.is_none_or(|a| a > LATE) {
            self.link.missed += 1;
        }
        if age.is_none_or(|a| a > QUIET) {
            self.motors = [0.0; MAX_ROTORS];
        }
        self.feed(input);
        if self.steps.is_multiple_of(STICKS_EVERY) && self.heartbeat_at.is_some() {
            let mut p = Vec::with_capacity(18);
            for channel in rc_channels(input) {
                p.extend_from_slice(&channel.to_le_bytes());
            }
            p.extend_from_slice(&[self.system, 1]);
            self.send(RC_CHANNELS_OVERRIDE, RC_CHANNELS_OVERRIDE_EXTRA, &p);
        }
        self.greet();
        self.calibrate(input);
        self.obey();
        Outputs { motors: self.motors, surfaces: self.surfaces }
    }

    fn reset(&mut self) {
        // The firmware carries on, as if the craft were carried back to the
        // start; the jump in the rates is not sent ahead.
        self.last_rates = None;
    }

    fn name(&self) -> &str {
        if self.plane {
            "ArduPlane fed as an external AHRS"
        } else {
            "ArduCopter fed as an external AHRS"
        }
    }

    fn take_link_stats(&mut self) -> Option<FcLinkStats> {
        Some(std::mem::take(&mut self.link))
    }

    fn status(&self) -> FcStatus {
        let mut status = self.status.clone();
        if self.heartbeat_at.is_none() {
            status.message = "waiting for ArduPilot".to_owned();
        } else if self.last_output.is_some_and(|t| t.elapsed() > QUIET) {
            status.message = "ArduPilot does not answer".to_owned();
        }
        // The waypoint only while it flies a mission and has said where to lately.
        status.waypoint = self
            .target
            .filter(|(_, when)| status.mode == "AUTO" && self.time - when < 5.0)
            .map(|(position, _)| Waypoint { seq: self.mission_seq, position });
        status
    }
}

impl Drop for ArduPilotHitl {
    fn drop(&mut self) {
        if let Some(child) = &mut self.child {
            let _ = child.kill();
            let _ = child.wait();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use polot_core::Airframe;

    /// A packet as ArduPilot's driver takes it apart: the header, the
    /// length, the sum, and each reading back in its own frame and unit.
    #[test]
    fn a_packet_reads_back_as_the_driver_reads_it() {
        let s = Sample {
            time_ms: 123_456,
            week: 2400,
            accel: [0.5, -1.0, -9.8106],
            gyro: [0.1, -0.2, 0.3],
            pressure: 95_600.0,
            altitude: 488.5,
            field: [0.2, 0.01, 0.43],
            attitude: [0.1, -0.05, -0.5],
            velocity: [3.0, -4.0, 1.5],
            latitude: 47.397_742,
            longitude: 8.545_594,
            gps_altitude: 490.0,
            fix: 3,
            satellites: 12,
            new_fix: true,
            pitot: 150.0,
            airspeed: 15.0,
            voltage: 16.0,
        };
        let p = ilabs_packet(&s);
        assert_eq!(p.len(), ILABS_PACKET);
        assert_eq!(&p[..4], &[0xAA, 0x55, 0x01, 0x95]);
        assert_eq!(u16::from_le_bytes([p[4], p[5]]) as usize, p.len() - 2);
        let sum = p[2..p.len() - 2].iter().fold(0u16, |s, &b| s.wrapping_add(b as u16));
        assert_eq!(sum.to_le_bytes(), [p[p.len() - 2], p[p.len() - 1]]);
        // The readings start after the list of 32 messages.
        let at = 7 + 32;
        let i32_at = |i: usize| i32::from_le_bytes([p[i], p[i + 1], p[i + 2], p[i + 3]]) as f32;
        let i16_at = |i: usize| i16::from_le_bytes([p[i], p[i + 1]]) as f32;
        // The driver's `rfu_to_frd`: (x, y, z) becomes (y, x, -z).
        let frd = |v: [f32; 3]| [v[1], v[0], -v[2]];
        let accel = frd([i32_at(at + 6), i32_at(at + 10), i32_at(at + 14)]).map(|g| g * 9.8106e-6);
        let gyro = frd([i32_at(at + 18), i32_at(at + 22), i32_at(at + 26)]).map(|d| (d * 1e-5).to_radians());
        for i in 0..3 {
            assert!((accel[i] - s.accel[i]).abs() < 1e-4, "{accel:?}");
            assert!((gyro[i] - s.gyro[i]).abs() < 1e-5, "{gyro:?}");
        }
        assert_eq!(u16::from_le_bytes([p[at + 30], p[at + 31]]) as f32 * 2.0, 95_600.0);
        assert_eq!(i32_at(at + 32), 48_850.0);
        // Milligauss from units of 10 nT.
        let field = frd([i16_at(at + 36), i16_at(at + 38), i16_at(at + 40)]).map(|t| t * 0.1 * 0.001);
        assert!((field[0] - 0.2).abs() < 1e-4 && (field[1] - 0.01).abs() < 1e-4 && (field[2] - 0.43).abs() < 1e-4);
        // A heading west of north comes round to under 360.
        let yaw = u16::from_le_bytes([p[at + 42], p[at + 43]]) as f32 * 0.01;
        assert!((yaw - (360.0 - 0.5f32.to_degrees())).abs() < 0.01, "{yaw}");
        assert!((i16_at(at + 44) * 0.01 - (-0.05f32).to_degrees()).abs() < 0.01);
        assert!((i16_at(at + 46) * 0.01 - 0.1f32.to_degrees()).abs() < 0.01);
        // East, north, up becomes north, east, down.
        let velocity = frd([i32_at(at + 48), i32_at(at + 52), i32_at(at + 56)]).map(|v| v * 0.01);
        assert_eq!(velocity, [3.0, -4.0, 1.5]);
        assert_eq!(i32::from_le_bytes([p[at + 60], p[at + 61], p[at + 62], p[at + 63]]), 473_977_420);
        // The fix type less one, and the satellites.
        assert_eq!((p[at + 83], p[at + 85]), (2, 12));
        // A new fix is flagged, and the pitot tube's hundredths of a pascal follow.
        let new = at + 86 + 12 + 10 + 4 + 2;
        assert_eq!(p[new], 3);
        assert_eq!(i32_at(new + 2), 15_000.0);
        assert_eq!(i16_at(new + 6), 1500.0);
    }

    /// The settings keep the airframe's own, take the SITL path's simulated
    /// rangefinder and flow sensor away, and name the port.
    #[test]
    fn the_settings_feed_every_sensor_from_the_port() {
        let plane = external_ahrs_settings(&Airframe::Plane.params(), 4, 200, true);
        for line in ["SERIAL4_PROTOCOL 36", "EAHRS_TYPE 5", "EAHRS_RATE 200", "GPS1_TYPE 21", "ARSPD_TYPE 16", "RNGFND1_TYPE 0", "FLOW_TYPE 0", "SIM_IMU_COUNT 0", "SERVO3_FUNCTION 70"] {
            assert!(plane.lines().any(|l| l == line), "the plane's has no '{line}'");
        }
        assert!(!plane.contains("RNGFND1_TYPE 100") && !plane.contains("FLOW_TYPE 5"));
        // The last word on a parameter is the one that counts.
        let last = |s: &str, name: &str| s.lines().rev().find_map(|l| l.strip_prefix(name)).map(str::trim).map(str::to_owned);
        assert_eq!(last(&plane, "ARMING_SKIPCHK").as_deref(), Some("0"));
        let board = external_ahrs_settings(&Airframe::Racer.params(), 2, 1000, false);
        assert!(board.contains("SERIAL2_PROTOCOL 36") && !board.contains("SIM_") && !board.contains("ARSPD_TYPE"));
    }

    /// A port that keeps what is sent and hands out what a test puts in.
    #[derive(Clone, Default)]
    struct Loop(Arc<Mutex<(Vec<u8>, Vec<u8>)>>);

    impl MavPort for Loop {
        fn send(&mut self, bytes: &[u8]) {
            self.0.lock().unwrap().0.extend_from_slice(bytes);
        }
        fn receive(&mut self, into: &mut Vec<u8>) {
            into.append(&mut self.0.lock().unwrap().1);
        }
    }

    /// Servo outputs heard become the airframe's motors and surfaces, in
    /// pieces as a serial port would bring them, and go quiet with the link.
    #[test]
    fn servo_outputs_fly_the_airframe() {
        let servo_output = |pwm: [u16; 8]| {
            let mut p = 0u32.to_le_bytes().to_vec();
            pwm.iter().for_each(|us| p.extend_from_slice(&us.to_le_bytes()));
            mavlink::frame(1, 1, 0, SERVO_OUTPUT_RAW, 222, &p)
        };
        let port = Loop::default();
        let mut fc = ArduPilotHitl::new(&Airframe::Plane.params(), Box::new(io::sink()), Box::new(port.clone()), 200, 0.0);
        let frame = servo_output([1750, 1250, 1600, 1500, 0, 0, 0, 0]);
        port.0.lock().unwrap().1.extend_from_slice(&frame[..9]);
        assert!(!fc.receive());
        port.0.lock().unwrap().1.extend_from_slice(&frame[9..]);
        assert!(fc.receive());
        assert_eq!((fc.surfaces[AILERON], fc.surfaces[ELEVATOR], fc.surfaces[RUDDER]), (0.5, -0.5, 0.0));
        assert!((fc.motors[0] - 0.6).abs() < 1e-6);

        // The quad's motors in our order: ArduCopter's 4, 1, 2, 3.
        let mut fc = ArduPilotHitl::new(&Airframe::Racer.params(), Box::new(io::sink()), Box::new(port.clone()), 1000, 0.0);
        port.0.lock().unwrap().1.extend(servo_output([1100, 1200, 1300, 1400, 0, 0, 0, 0]));
        assert!(fc.receive());
        for (motor, wanted) in fc.motors.iter().zip([0.4, 0.1, 0.2, 0.3]) {
            assert!((motor - wanted).abs() < 1e-6, "{:?}", fc.motors);
        }
    }
}
