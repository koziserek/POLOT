//! Flies the quad with real ArduPilot firmware (ArduCopter), running as its
//! SITL build in a child process.
//!
//! ArduPilot is started with `--model JSON`, its interface for outside
//! simulators (`libraries/SITL/SIM_JSON.cpp` in its tree): it sends its
//! motor outputs as a small binary packet over UDP and waits for a line of
//! JSON with the sensors' readings, the pilot's sticks and the time. Its
//! clock is the time we send, so it runs exactly as fast as the sim does.
//!
//! As with Betaflight, a step does not wait for the answer: it uses the
//! motor packet that has arrived since the last one, a steady delay of one
//! step.
//!
//! Its telemetry goes to UDP 127.0.0.1:14550, where QGroundControl and
//! Mission Planner listen by default.

use std::fmt::Write as _;
use std::fs::{self, File};
use std::io::{self, ErrorKind};
use std::net::{SocketAddr, UdpSocket};
use std::path::PathBuf;
use std::process::{Child, Command, Stdio};

use dronesim_core::{FcInput, FcLinkStats, FlightController};

use crate::betaflight::die_with_parent;
use crate::frames::{attitude_ned, ned, HOME_ALTITUDE, HOME_LATITUDE, HOME_LONGITUDE};

/// Where ArduPilot sends its motor outputs (its `--sim-port-out`).
const PORT: u16 = 9202;
const SERVO_MAGIC_16: u16 = 18458;
const SERVO_MAGIC_32: u16 = 29569;

/// Settings laid over ArduCopter's own defaults for a simulated quad: an FPV
/// quad flown in acro, armed by a switch, with nothing that would take the
/// sticks away from the pilot.
const DEFAULTS: &str = "\
# Every position of the mode switch is acro.
FLTMODE1 1
FLTMODE2 1
FLTMODE3 1
FLTMODE4 1
FLTMODE5 1
FLTMODE6 1
# Arm and disarm on channel 7.
RC7_OPTION 153
# The sim's sensors are ideal: no pre-arm checks to wait for.
ARMING_SKIPCHK -1
# Nothing lands or returns the quad on its own.
FS_THR_ENABLE 0
FS_GCS_ENABLE 0
FS_EKF_ACTION 0
FS_CRASH_CHECK 0
DISARM_DELAY 0
# Acro as on a racing quad: no self-levelling, rates held with the throttle low.
ACRO_TRAINER 0
ACRO_OPTIONS 1
ACRO_RP_RATE 667
ACRO_Y_RATE 667
ACRO_RP_EXPO 0.3
ACRO_Y_EXPO 0.3
# The motors: a low idle, and the ESC signal straight from the throttle as
# on a racing firmware (the airframe is far too strong for ArduCopter's
# usual hover-at-a-third assumption).
MOT_SPIN_ARM 0.04
MOT_SPIN_MIN 0.05
MOT_THST_EXPO 0
MOT_THST_HOVER 0.35
# ArduCopter's stock tune is for a big, slow quad and shakes this one: the
# filters opened up and the gains brought down to suit a 5-inch racer.
SCHED_LOOP_RATE 400
INS_GYRO_FILTER 80
ATC_RAT_RLL_P 0.05
ATC_RAT_RLL_I 0.05
ATC_RAT_RLL_D 0.0012
ATC_RAT_RLL_FLTT 40
ATC_RAT_RLL_FLTD 40
ATC_RAT_PIT_P 0.05
ATC_RAT_PIT_I 0.05
ATC_RAT_PIT_D 0.0012
ATC_RAT_PIT_FLTT 40
ATC_RAT_PIT_FLTD 40
ATC_RAT_YAW_P 0.35
ATC_RAT_YAW_I 0.035
ATC_RAT_YAW_FLTT 40
ATC_RAT_YAW_FLTE 10
# The sticks' demands followed promptly.
ATC_INPUT_TC 0.08
ATC_ACC_R_MAX 0
ATC_ACC_P_MAX 0
ATC_ACC_Y_MAX 0
ATC_RATE_FF_ENAB 1
";

pub struct ArduPilotConfig {
    /// ArduCopter's SITL executable (`scripts/build-ardupilot.sh`).
    pub binary: PathBuf,
    /// ArduCopter's own default parameters for a simulated quad
    /// (`Tools/autotest/default_params/copter.parm` in its tree).
    pub defaults: PathBuf,
    /// Where the firmware keeps its saved parameters and logs. Ours are
    /// written to `dronesim.parm` there on first run, to be edited at will.
    pub workdir: PathBuf,
}

pub struct ArduPilotSitl {
    child: Child,
    socket: UdpSocket,
    /// Where the firmware's packets come from: where the sensors go.
    firmware: Option<SocketAddr>,
    /// Last motor signals received, 0..1, in our order (RR, FR, RL, FL).
    motors: [f32; 4],
    /// Our own clock for the firmware: sim time starts again on a reset.
    time: f64,
    line: String,
    link: FcLinkStats,
}

impl ArduPilotSitl {
    pub fn launch(config: &ArduPilotConfig) -> io::Result<Self> {
        for file in [&config.binary, &config.defaults] {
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
        fs::create_dir_all(&config.workdir)?;
        let ours = config.workdir.join("dronesim.parm");
        if !ours.exists() {
            fs::write(&ours, DEFAULTS)?;
        }

        // Bind before starting the firmware: a second instance fails here.
        let socket = UdpSocket::bind(("127.0.0.1", PORT))?;
        socket.set_nonblocking(true)?;

        let log = File::create(config.workdir.join("sitl.log"))?;
        let mut command = Command::new(&config.binary);
        command
            .current_dir(&config.workdir)
            .args(["--model", "JSON", "--sim-address", "127.0.0.1"])
            .args(["--sim-port-out", &PORT.to_string()])
            .args(["--speedup", "1", "--instance", "0"])
            // Its telemetry goes out to a ground station on the usual UDP
            // port; the default, a TCP port, holds the firmware until
            // somebody connects.
            .args(["--serial0", "udpclient:127.0.0.1:14550"])
            .arg("--home")
            .arg(format!("{HOME_LATITUDE},{HOME_LONGITUDE},{HOME_ALTITUDE},0"))
            .arg("--defaults")
            .arg(format!("{},{}", config.defaults.display(), ours.display()))
            .stdin(Stdio::null())
            .stdout(log.try_clone()?)
            .stderr(log);
        die_with_parent(&mut command);
        let child = command.spawn()?;

        Ok(Self {
            child,
            socket,
            firmware: None,
            motors: [0.0; 4],
            time: 0.0,
            line: String::with_capacity(512),
            link: FcLinkStats::default(),
        })
    }

    /// Take every motor packet that has arrived; true if there was one.
    fn receive_motors(&mut self) -> bool {
        let mut got = false;
        let mut buf = [0u8; 128];
        while let Ok((n, from)) = self.socket.recv_from(&mut buf) {
            if n < 8 + 4 * 2 {
                continue;
            }
            let magic = u16::from_le_bytes([buf[0], buf[1]]);
            if magic != SERVO_MAGIC_16 && magic != SERVO_MAGIC_32 {
                continue;
            }
            self.firmware = Some(from);
            let pwm = |i: usize| u16::from_le_bytes([buf[8 + i * 2], buf[9 + i * 2]]);
            // ArduCopter's quad X: motor 1 front right, 2 rear left, 3 front
            // left, 4 rear right. Ours: rear right, front right, rear left,
            // front left. The propellers turn the same way in both.
            for (motor, output) in self.motors.iter_mut().zip([3, 0, 1, 2]) {
                *motor = ((pwm(output) as f32 - 1000.0) / 1000.0).clamp(0.0, 1.0);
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
        let position = ned(s.position);
        let velocity = ned(s.velocity);
        let q = attitude_ned(s.rotation);
        let rc = rc_channels(input);
        self.line.clear();
        let _ = write!(
            self.line,
            "\n{{\"timestamp\":{:.6},\"imu\":{{\"gyro\":[{},{},{}],\"accel_body\":[{},{},{}]}},\
             \"position\":[{},{},{}],\"quaternion\":[{},{},{},{}],\"velocity\":[{},{},{}],\
             \"battery\":{{\"voltage\":{},\"current\":{}}},\"rc\":{{",
            self.time,
            gyro[0], gyro[1], gyro[2],
            accel[0], accel[1], accel[2],
            position[0], position[1], position[2],
            q[0], q[1], q[2], q[3],
            velocity[0], velocity[1], velocity[2],
            s.battery_voltage, s.battery_current,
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
    fn step(&mut self, input: &FcInput) -> [f32; 4] {
        self.time += input.dt as f64;
        // The firmware answers each line of sensors with one motor packet,
        // and until the first of ours keeps sending its own to say it is up.
        self.link.steps += 1;
        if !self.receive_motors() {
            self.link.missed += 1;
        }
        self.send_state(input);
        self.motors
    }

    fn reset(&mut self) {
        // The firmware carries on, as if the quad were carried back to the
        // start: the arm switch going low disarms it.
    }

    fn name(&self) -> &str {
        "ArduPilot SITL"
    }

    fn take_link_stats(&mut self) -> Option<FcLinkStats> {
        Some(std::mem::take(&mut self.link))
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
fn rc_channels(input: &FcInput) -> [u16; 8] {
    let c = input.controls;
    let stick = |v: f32| (1500.0 + 500.0 * v.clamp(-1.0, 1.0)).round() as u16;
    let mut channels = [1500u16; 8];
    channels[0] = stick(c.roll);
    channels[1] = stick(-c.pitch);
    channels[2] = (1000.0 + 1000.0 * c.throttle.clamp(0.0, 1.0)).round() as u16;
    channels[3] = stick(c.yaw);
    channels[6] = if c.armed { 2000 } else { 1000 };
    channels
}
