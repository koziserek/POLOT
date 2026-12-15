//! Closed-loop flight with real ArduPilot and PX4 firmware, each running as
//! its SITL build in a child process. They need `scripts/build-ardupilot.sh`
//! and `scripts/build-px4.sh` to have been run, so these are opt-in:
//! `cargo test -p polot-runtime --test autopilots -- --ignored --nocapture`

use std::path::PathBuf;
use std::sync::{Arc, Mutex, MutexGuard};
use std::thread::sleep;
use std::time::{Duration, Instant};

use polot_core::glam::Vec3;
use polot_core::{Airframe, DroneParams, FlightController, Sim, MAX_ROTORS};
use polot_runtime::{ArduPilotConfig, ArduPilotSitl, InputHub, Px4Config, Px4Sitl, Runtime, Snapshot};

/// The firmwares use fixed ports: one at a time.
static ONE_AT_A_TIME: Mutex<()> = Mutex::new(());

fn exclusive() -> MutexGuard<'static, ()> {
    ONE_AT_A_TIME.lock().unwrap_or_else(|e| e.into_inner())
}

fn third_party() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../third_party")
}

struct Workdir(PathBuf);

impl Workdir {
    fn new(tag: &str) -> Self {
        Self(std::env::temp_dir().join(format!("polot-{tag}-{}", std::process::id())))
    }
}

impl Drop for Workdir {
    fn drop(&mut self) {
        if std::env::var_os("POLOT_KEEP_WORKDIR").is_none() {
            let _ = std::fs::remove_dir_all(&self.0);
        } else {
            println!("kept {}", self.0.display());
        }
    }
}

fn wait_for(what: &str, timeout: Duration, rt: &Runtime, ok: impl Fn(&Snapshot) -> bool) -> Snapshot {
    let start = Instant::now();
    loop {
        let s = rt.snapshot();
        if ok(&s) {
            println!("{what}: after {:.2?}", start.elapsed());
            return s;
        }
        assert!(start.elapsed() < timeout, "timed out waiting for: {what}\n{s:#?}");
        sleep(Duration::from_millis(5));
    }
}

/// Mean body rates (rad/s) over a short window.
fn mean_rates(rt: &Runtime) -> Vec3 {
    let mut sum = Vec3::ZERO;
    for _ in 0..50 {
        sum += rt.snapshot().state.angular_velocity;
        sleep(Duration::from_millis(2));
    }
    sum / 50.0
}

/// A turn about one axis is allowed to bring a little of the others with
/// it: these autopilots steer an attitude, not bare rates.
fn off_axis(other: f32, main: f32) -> bool {
    other.abs() < 0.3 + 0.2 * main.abs()
}

/// Which firmware, and how its throttle stick reads.
#[derive(Clone, Copy, PartialEq)]
enum Firmware {
    /// Mid-stick hovers.
    ArduPilot,
    /// The stick is the motors' signal.
    Px4,
}

impl Firmware {
    fn launch(self, params: &DroneParams, dir: &Workdir) -> Box<dyn FlightController> {
        match self {
            Firmware::ArduPilot => Box::new(
                ArduPilotSitl::launch(&ArduPilotConfig {
                    binary: third_party().join("build/arducopter"),
                    defaults: third_party().join("build/arducopter-defaults.parm"),
                    workdir: dir.0.clone(),
                    params: params.clone(),
                })
                .expect("launch ArduPilot"),
            ),
            Firmware::Px4 => Box::new(
                Px4Sitl::launch(&Px4Config {
                    build: third_party().join("px4/build/px4_sitl_default"),
                    workdir: dir.0.clone(),
                    params: params.clone(),
                })
                .expect("launch PX4"),
            ),
        }
    }

    /// Throttle stick for `level` times the thrust of a hover.
    fn throttle(self, params: &DroneParams, level: f32) -> f32 {
        match self {
            Firmware::ArduPilot => (0.5 * level).min(1.0),
            // Thrust goes roughly with the square of the signal.
            Firmware::Px4 => (params.hover_signal() * level.sqrt()).min(1.0),
        }
    }
}

/// Cycle the arm switch, as a pilot would, until the motors idle: the
/// firmware refuses to arm while it boots and its estimator settles.
fn arm(rt: &Runtime, hub: &InputHub, rotors: usize) {
    let start = Instant::now();
    loop {
        hub.set_arm_switch(true);
        sleep(Duration::from_millis(3500));
        let motors = rt.snapshot().motor_commands;
        // (PX4 lets single motors rest at zero while it idles.)
        if motors[..rotors].iter().any(|&m| m > 0.0) {
            println!("armed after {:.1?}, idling at {:?}", start.elapsed(), &motors[..rotors]);
            return;
        }
        println!("  not armed yet: motors {:?}", &motors[..rotors]);
        assert!(start.elapsed() < Duration::from_secs(90), "never armed");
        hub.set_arm_switch(false);
        sleep(Duration::from_millis(500));
    }
}

/// Arm, take off, and check every stick turns the aircraft the right way.
fn fly(firmware: Firmware, airframe: Airframe) {
    let _one = exclusive();
    let params = airframe.params();
    let dir = Workdir::new(airframe.key());
    let fc = firmware.launch(&params, &dir);
    let hub = Arc::new(InputHub::default());
    let stand = Vec3::Y * params.stance();
    let rt = Runtime::start(Sim::with_fc(params.clone(), fc), hub.clone(), stand, 0.0);
    println!("--- {} flying the {}", rt.fc_name(), airframe.key());
    arm(&rt, &hub, params.rotors());
    let throttle = |level: f32| firmware.throttle(&params, level);

    hub.set_sticks(throttle(1.6), 0.0, 0.0, 0.0);
    let s = wait_for("climb to 5 m", Duration::from_secs(12), &rt, |s| s.state.position.y > 5.0);
    let up = s.state.rotation * Vec3::Y;
    assert!(up.y > 0.97, "tipped over during takeoff: up = {up}");

    // Half stick asks for this much, give or take the firmware's expo.
    let asked = 0.5 * params.max_rate.to_radians();
    let turning = |w: f32| w < -0.25 * asked && w > -1.5 * asked;
    // Each stick in turn, held one way to measure and then as long the
    // other way, which leaves the aircraft about level again.
    // Long enough to get up to speed, short enough not to go over.
    let settle = Duration::from_secs_f32((0.9 / asked).clamp(0.15, 0.35));
    let turn = |roll: f32, pitch: f32, yaw: f32, longer: u32| {
        let began = Instant::now();
        hub.set_sticks(throttle(1.1), roll, pitch, yaw);
        sleep(settle * longer);
        let w = mean_rates(&rt);
        let held = began.elapsed();
        hub.set_sticks(throttle(1.1), -roll, -pitch, -yaw);
        sleep(held);
        hub.set_sticks(throttle(1.1), 0.0, 0.0, 0.0);
        sleep(Duration::from_millis(300));
        w
    };
    // Our body axes: +X nose-up, +Y nose-left, +Z roll-left.
    let w = turn(0.5, 0.0, 0.0, 1);
    println!("roll right 50%: {w}");
    assert!(turning(w.z) && off_axis(w.x, w.z) && off_axis(w.y, w.z), "roll: {w}");

    let w = turn(0.0, 0.5, 0.0, 1);
    println!("pitch forward 50%: {w}");
    assert!(turning(w.x) && off_axis(w.y, w.x) && off_axis(w.z, w.x), "pitch: {w}");

    let w = turn(0.0, 0.0, 0.5, 2);
    println!("yaw right 50%: {w}");
    assert!(w.y < -0.25 * 0.75 * asked && off_axis(w.x, w.y) && off_axis(w.z, w.y), "yaw: {w}");
    let up = rt.snapshot().state.rotation * Vec3::Y;
    println!("after the turns: up = {up}, height {:.1} m", rt.snapshot().state.position.y);
    assert!(up.y > 0.3, "did not come back upright: up = {up}");

    hub.set_sticks(throttle(1.0), 0.0, 0.0, 0.0);
    sleep(Duration::from_millis(1200));
    let w = mean_rates(&rt);
    println!("sticks centred: {w}");
    assert!(w.length() < 0.15, "not holding still: {w}");

    sleep(Duration::from_millis(700));
    let s = rt.snapshot();
    println!("loop: {:?}", s.stats);
    assert!(s.stats.rate_hz > 990.0, "sim loop slowed down: {:?}", s.stats);

    hub.set_arm_switch(false);
    wait_for("motors stop", Duration::from_secs(3), &rt, |s| s.motor_commands == [0.0; MAX_ROTORS]);
}

macro_rules! flies {
    ($($name:ident: $firmware:ident, $airframe:ident;)*) => {$(
        #[test]
        #[ignore = "needs scripts/build-ardupilot.sh and scripts/build-px4.sh"]
        fn $name() {
            fly(Firmware::$firmware, Airframe::$airframe);
        }
    )*};
}

flies! {
    ardupilot_flies_the_racer: ArduPilot, Racer;
    ardupilot_flies_the_3_inch: ArduPilot, Three;
    ardupilot_flies_the_7_inch: ArduPilot, LongRange;
    ardupilot_flies_the_heavy_quad: ArduPilot, Heavy;
    ardupilot_flies_the_hexa: ArduPilot, Hexa;
    ardupilot_flies_the_x8: ArduPilot, X8;
    ardupilot_flies_the_x12: ArduPilot, X12;
    px4_flies_the_racer: Px4, Racer;
    px4_flies_the_3_inch: Px4, Three;
    px4_flies_the_7_inch: Px4, LongRange;
    px4_flies_the_heavy_quad: Px4, Heavy;
    px4_flies_the_hexa: Px4, Hexa;
    px4_flies_the_x8: Px4, X8;
    px4_flies_the_x12: Px4, X12;
}

/// The plane: arm, take off from the runway, level off, and check it flies
/// on hands off and every stick turns it the right way.
fn fly_plane(firmware: Firmware) {
    let _one = exclusive();
    let params = Airframe::Plane.params();
    let dir = Workdir::new("plane");
    let fc = firmware.launch(&params, &dir);
    let hub = Arc::new(InputHub::default());
    let stand = Vec3::Y * params.stance();
    let rt = Runtime::start(Sim::with_fc(params.clone(), fc), hub.clone(), stand, 0.0);
    println!("--- {} flying the plane", rt.fc_name());

    // An armed plane's motor is still until the throttle comes up: cycle
    // the switch and try the throttle until it turns.
    let start = Instant::now();
    loop {
        hub.set_sticks(0.0, 0.0, 0.0, 0.0);
        hub.set_arm_switch(true);
        sleep(Duration::from_millis(3500));
        hub.set_sticks(1.0, 0.0, 0.0, 0.0);
        sleep(Duration::from_millis(300));
        if rt.snapshot().motor_commands[0] > 0.5 {
            break;
        }
        assert!(start.elapsed() < Duration::from_secs(90), "never armed");
        hub.set_arm_switch(false);
        sleep(Duration::from_millis(500));
    }
    println!("armed after {:.1?}", start.elapsed());

    // A pilot who holds the nose at a given height above the horizon, for
    // so long, at this throttle.
    let hold_nose = |wanted: f32, throttle: f32, seconds: f32, until: &dyn Fn(&Snapshot) -> bool| {
        let began = Instant::now();
        while began.elapsed().as_secs_f32() < seconds {
            let s = rt.snapshot();
            if until(&s) {
                break;
            }
            let nose = s.state.rotation * Vec3::NEG_Z;
            let fast_enough = s.state.velocity.length() > 11.0;
            let pitch = if fast_enough { ((nose.y - wanted) * 2.0).clamp(-0.3, 0.3) } else { 0.0 };
            hub.set_sticks(throttle, 0.0, pitch, 0.0);
            sleep(Duration::from_millis(20));
        }
        rt.snapshot()
    };
    let s = hold_nose(0.25, 1.0, 15.0, &|s| s.state.position.y > 12.0);
    println!(
        "after take-off: {:.0} m up, {:.0} m down the runway, {:.0} m to the side, {:.1} m/s",
        s.state.position.y,
        -s.state.position.z,
        s.state.position.x,
        s.state.velocity.length(),
    );
    assert!(s.state.position.y > 12.0, "did not climb away: {:?}", s.state.position);

    hold_nose(0.02, 0.65, 6.0, &|_| false);
    hub.set_sticks(0.65, 0.0, 0.0, 0.0);
    let before = rt.snapshot().state.position.y;
    sleep(Duration::from_millis(3000));
    let s = rt.snapshot();
    let up = s.state.rotation * Vec3::Y;
    let w = mean_rates(&rt);
    let speed = s.state.velocity.length();
    println!(
        "hands off: {speed:.1} m/s, climbing {:.2} m/s, up {up}, rates {w}, surfaces {:?}",
        (s.state.position.y - before) / 3.0,
        &s.surface_commands[..3],
    );
    assert!(!s.on_ground && (9.0..30.0).contains(&speed), "speed {speed}");
    assert!(up.y > 0.9, "not flying level: up = {up}");
    assert!(w.length() < 0.2, "not holding still: {w}");

    // Our body axes: +X nose-up, +Y nose-left, +Z roll-left.
    let turn = |roll: f32, pitch: f32, yaw: f32| {
        hub.set_sticks(0.65, roll, pitch, yaw);
        sleep(Duration::from_millis(400));
        let w = mean_rates(&rt);
        println!("  surfaces {:?}", &rt.snapshot().surface_commands[..3]);
        hub.set_sticks(0.65, -roll, -pitch, -yaw);
        sleep(Duration::from_millis(500));
        hub.set_sticks(0.65, 0.0, 0.0, 0.0);
        sleep(Duration::from_millis(1000));
        w
    };
    let asked = 0.5 * params.max_rate.to_radians();
    let w = turn(0.5, 0.0, 0.0);
    println!("roll right 50%: {w}");
    assert!(w.z < -0.3 * asked && w.z > -1.5 * asked, "roll: {w}");
    let w = turn(0.0, 0.3, 0.0);
    println!("pitch forward 30%: {w}");
    assert!(w.x < -0.1 && w.z.abs() < 0.3, "pitch: {w}");
    let w = turn(0.0, 0.0, 0.5);
    println!("rudder right 50%: {w}");
    // The rudder swings the nose right, and the dihedral then rolls the
    // plane the same way.
    assert!(w.y < -0.05 || w.z < -0.1, "yaw: {w}");

    let s = rt.snapshot();
    let up = s.state.rotation * Vec3::Y;
    println!("after the turns: up = {up}, {:.0} m up, loop {:?}", s.state.position.y, s.stats);
    assert!(up.y > 0.7 && !s.on_ground, "lost it: up = {up}");
    assert!(s.stats.rate_hz > 990.0, "sim loop slowed down: {:?}", s.stats);

    hub.set_sticks(0.0, 0.0, 0.0, 0.0);
    hub.set_arm_switch(false);
    wait_for("motor stops", Duration::from_secs(3), &rt, |s| s.motor_commands == [0.0; MAX_ROTORS]);
}

/// The plane off the catapult at full throttle, sticks alone: it climbs
/// away.
fn catapult_plane(firmware: Firmware) {
    let _one = exclusive();
    let params = Airframe::Plane.params();
    let dir = Workdir::new("catapult");
    let fc = firmware.launch(&params, &dir);
    let hub = Arc::new(InputHub::default());
    let stand = Vec3::Y * params.stance();
    let rt = Runtime::start(Sim::with_fc(params.clone(), fc), hub.clone(), stand, 0.0);
    println!("--- {} flying the plane off the catapult", rt.fc_name());
    let start = Instant::now();
    loop {
        hub.set_sticks(0.0, 0.0, 0.0, 0.0);
        hub.set_arm_switch(true);
        sleep(Duration::from_millis(3500));
        hub.set_sticks(1.0, 0.0, 0.0, 0.0);
        sleep(Duration::from_millis(300));
        if rt.snapshot().motor_commands[0] > 0.5 {
            break;
        }
        assert!(start.elapsed() < Duration::from_secs(90), "never armed");
        hub.set_arm_switch(false);
        sleep(Duration::from_millis(500));
    }
    hub.request_launch();
    sleep(Duration::from_millis(450));
    let mut lowest = f32::MAX;
    for tenth in 0..60 {
        sleep(Duration::from_millis(100));
        let s = rt.snapshot();
        lowest = lowest.min(s.state.position.y);
        if tenth % 5 == 4 {
            let nose = s.state.rotation * Vec3::NEG_Z;
            println!(
                "  {:.1} s: {:5.1} m up, {:4.1} m/s, nose {:5.2}, surfaces {:?}",
                (tenth + 1) as f32 / 10.0,
                s.state.position.y,
                s.state.velocity.length(),
                nose.y,
                &s.surface_commands[..3],
            );
        }
    }
    let s = rt.snapshot();
    let up = s.state.rotation * Vec3::Y;
    assert!(lowest > 0.5, "sank to {lowest} m");
    assert!(s.state.position.y > 4.0 && up.y > 0.9, "did not fly away: {:?}, up {up}", s.state.position);
}

#[test]
#[ignore = "needs scripts/build-ardupilot.sh"]
fn ardupilot_flies_the_plane_off_the_catapult() {
    catapult_plane(Firmware::ArduPilot);
}

#[test]
#[ignore = "needs scripts/build-px4.sh"]
fn px4_flies_the_plane_off_the_catapult() {
    catapult_plane(Firmware::Px4);
}

#[test]
#[ignore = "needs scripts/build-ardupilot.sh"]
fn ardupilot_flies_the_plane() {
    fly_plane(Firmware::ArduPilot);
}

#[test]
#[ignore = "needs scripts/build-px4.sh"]
fn px4_flies_the_plane() {
    fly_plane(Firmware::Px4);
}

/// What a firmware says of its GPS and its estimate on its telemetry: the
/// fix type and satellites of its `GPS_RAW_INT`, and whether its estimate
/// has an absolute position across (PX4's `ESTIMATOR_STATUS`, ArduPilot's
/// `EKF_STATUS_REPORT`).
#[derive(Clone, Copy, Debug, Default)]
struct Heard {
    fix: Option<u8>,
    satellites: u8,
    position_known: Option<bool>,
}

/// The firmware's telemetry, on PX4's offboard link (UDP 14540) or
/// ArduPilot's ground station link (UDP 14550).
struct Telemetry {
    socket: std::net::UdpSocket,
    pending: Vec<u8>,
    heard: Heard,
    asked: bool,
}

impl Telemetry {
    fn open(firmware: Firmware) -> Self {
        let port = if firmware == Firmware::Px4 { 14540 } else { 14550 };
        let socket = std::net::UdpSocket::bind(("127.0.0.1", port)).expect("the firmware's telemetry port");
        socket.set_nonblocking(true).unwrap();
        // PX4 streams by itself; ArduPilot is asked to.
        Self { socket, pending: Vec::new(), heard: Heard::default(), asked: firmware == Firmware::Px4 }
    }

    fn listen(&mut self) -> Heard {
        let mut buf = [0u8; 4096];
        while let Ok((n, from)) = self.socket.recv_from(&mut buf) {
            self.pending.extend_from_slice(&buf[..n]);
            if !self.asked {
                // REQUEST_DATA_STREAM: all of them, four times a second.
                let mut frame = vec![0xFD, 6, 0, 0, 0, 255, 190, 66, 0, 0, 4, 0, 1, 1, 0, 1];
                let crc = mavlink_crc(&[148], mavlink_crc(&frame[1..], 0xFFFF));
                frame.extend_from_slice(&crc.to_le_bytes());
                let _ = self.socket.send_to(&frame, from);
                self.asked = true;
            }
        }
        let p = &mut self.pending;
        let mut at = 0;
        while at + 8 <= p.len() {
            // MAVLink 2 and 1; a byte that starts neither is skipped.
            let (header, id, signed) = match p[at] {
                0xFD if at + 10 <= p.len() => (10, u32::from_le_bytes([p[at + 7], p[at + 8], p[at + 9], 0]), p[at + 2] & 1 != 0),
                0xFE => (6, p[at + 5] as u32, false),
                0xFD => break,
                _ => {
                    at += 1;
                    continue;
                }
            };
            let length = p[at + 1] as usize;
            let whole = header + length + 2 + if signed { 13 } else { 0 };
            if at + whole > p.len() {
                break;
            }
            // MAVLink 2 leaves trailing zeros off: put them back.
            let mut payload = [0u8; 64];
            let n = length.min(64);
            payload[..n].copy_from_slice(&p[at + header..at + header + n]);
            let flags = |offset: usize| u16::from_le_bytes([payload[offset], payload[offset + 1]]);
            match id {
                24 => {
                    self.heard.fix = Some(payload[28]);
                    self.heard.satellites = payload[29];
                }
                // ESTIMATOR_POS_HORIZ_ABS in either.
                230 => self.heard.position_known = Some(flags(40) & 16 != 0),
                193 => self.heard.position_known = Some(flags(20) & 16 != 0),
                _ => {}
            }
            at += whole;
        }
        p.drain(..at);
        self.heard
    }
}

/// MAVLink's checksum (CRC-16/MCRF4XX), carried on from `crc`.
fn mavlink_crc(data: &[u8], mut crc: u16) -> u16 {
    for &byte in data {
        let mut tmp = byte ^ (crc & 0xFF) as u8;
        tmp ^= tmp << 4;
        crc = (crc >> 8) ^ ((tmp as u16) << 8) ^ ((tmp as u16) << 3) ^ ((tmp as u16) >> 4);
    }
    crc
}

/// A change in what the GPS sends or what the firmware says.
#[derive(Debug, PartialEq)]
enum GpsEvent {
    Sent(polot_core::GpsFix, u8),
    FirmwareFix(Option<u8>, u8),
    FirmwarePosition(Option<bool>),
}

/// The firmware with the realistic GPS, flown in its angle mode north
/// under a roof and out again: the fix it is sent goes to none under the
/// roof and comes back after, the firmware says so on its telemetry, and
/// its estimate of where it is is lost and found again.
fn gps_under_a_roof(firmware: Firmware) {
    use polot_core::{FlightMode, Gps, GpsFix, GpsMode, World};
    use GpsEvent::*;
    let _one = exclusive();
    let params = Airframe::LongRange.params();
    let dir = Workdir::new("gps-roof");
    let fc = firmware.launch(&params, &dir);
    // A roof 10 m up, from 30 m to 90 m north of the start and 100 m wide.
    let mut world = World::flat_ground();
    world.add_box(Vec3::new(0.0, 10.0, -60.0), polot_core::glam::Quat::IDENTITY, Vec3::new(100.0, 0.5, 60.0));
    let mut sim = Sim::with_fc(params.clone(), fc);
    sim.world = Arc::new(world);
    sim.gps = Gps::new(GpsMode::Realistic);
    let hub = Arc::new(InputHub::default());
    let rt = Runtime::start(sim, hub.clone(), Vec3::Y * params.stance(), 0.0);
    let mut telemetry = Telemetry::open(firmware);
    println!("--- {} with the realistic GPS, under a roof", rt.fc_name());

    // Its estimate needs a good GPS for a while before it trusts it.
    let start = Instant::now();
    while telemetry.listen().position_known != Some(true) {
        assert!(start.elapsed() < Duration::from_secs(90), "never had a position: {:?}", telemetry.heard);
        sleep(Duration::from_millis(50));
    }
    println!("on the ground: {:?}, sent {:?} after {:.1?}", telemetry.heard, rt.snapshot().gps.fix, start.elapsed());
    // 3D, or better: ArduPilot's simulated u-blox says RTK fixed (6).
    assert!(telemetry.heard.fix >= Some(3), "{:?}", telemetry.heard);
    arm(&rt, &hub, params.rotors());
    rt.set_mode(FlightMode::Angle);

    // A pilot holding 4 m up and flying north at `speed`, straight.
    let hover = firmware.throttle(&params, 1.0);
    let fly = |speed: f32, until: &mut dyn FnMut(&Snapshot) -> bool| loop {
        let s = rt.snapshot();
        if until(&s) {
            return s;
        }
        let v = s.state.velocity;
        let climb = (0.25 * (4.0 - s.state.position.y) - 0.5 * v.y).clamp(-0.5, 0.5);
        let throttle = (hover * (1.0 + climb)).clamp(0.0, 1.0);
        let pitch = (0.06 * (speed + v.z)).clamp(-0.25, 0.25);
        let roll = (-0.06 * v.x - 0.01 * s.state.position.x).clamp(-0.2, 0.2);
        hub.set_sticks(throttle, roll, pitch, 0.0);
        sleep(Duration::from_millis(20));
    };
    // Every change: (sim time, how far north, what).
    let mut events: Vec<(f64, f32, GpsEvent)> = Vec::new();
    let mut was = (rt.snapshot().gps.fix, telemetry.heard);
    let mut track = |s: &Snapshot| {
        let heard = telemetry.listen();
        let at = (s.sim_time, -s.state.position.z);
        if s.gps.fix != was.0 {
            events.push((at.0, at.1, Sent(s.gps.fix, s.gps.satellites)));
        }
        if heard.fix != was.1.fix {
            events.push((at.0, at.1, FirmwareFix(heard.fix, heard.satellites)));
        }
        if heard.position_known != was.1.position_known {
            events.push((at.0, at.1, FirmwarePosition(heard.position_known)));
        }
        was = (s.gps.fix, heard);
        heard
    };
    // North under the roof and out the far side, then hold still until
    // the firmware has its position again.
    let s = fly(4.0, &mut |s| {
        track(s);
        s.state.position.z < -110.0
    });
    assert!(s.state.position.y > 1.5, "came down: {:?}", s.state.position);
    let out = Instant::now();
    fly(0.0, &mut |s| {
        let heard = track(s);
        (heard.fix >= Some(3) && heard.position_known == Some(true)) || out.elapsed() > Duration::from_secs(60)
    });
    hub.set_arm_switch(false);
    for (time, north, what) in &events {
        println!("  {time:6.1} s, {north:5.1} m north: {what:?}");
    }
    let find = |first: bool, what: &dyn Fn(&GpsEvent) -> bool| {
        let mut all = events.iter().filter(|e| what(&e.2)).map(|e| (e.0, e.1));
        if first { all.next() } else { all.last() }
    };
    let lost = find(true, &|e| matches!(e, Sent(GpsFix::None, _))).expect("the fix was never lost");
    let back = find(false, &|e| matches!(e, Sent(GpsFix::Fix3d, _))).expect("the fix never came back");
    // A firmware says "no fix" as 0 (PX4, as u-blox numbers it) or 1
    // (ArduPilot, as MAVLink's "no fix" has it).
    let said_lost = find(true, &|e| matches!(e, FirmwareFix(Some(0 | 1), _))).expect("the firmware never said its fix was lost");
    let said_back = find(false, &|e| matches!(e, FirmwareFix(Some(3..), _))).expect("the firmware never said its fix was back");
    let unknown = find(true, &|e| *e == FirmwarePosition(Some(false))).expect("its estimate never lost its position");
    let known = find(false, &|e| *e == FirmwarePosition(Some(true))).expect("its estimate never found its position again");
    println!(
        "fix lost {:.1} m under the roof and back {:.1} m past it; the firmware said so {:.1} s and {:.1} s later; \
         its estimate lost its position {:.1} s after the fix went and found it {:.1} s after it came back",
        lost.1 - 30.0,
        back.1 - 90.0,
        said_lost.0 - lost.0,
        said_back.0 - back.0,
        unknown.0 - lost.0,
        known.0 - back.0,
    );
    // The roof is from 30 m to 90 m north, 6 m over the craft: a few
    // metres in, the sky past its edge is still low in view.
    assert!((30.0..45.0).contains(&lost.1), "fix lost at {lost:?}");
    assert!((80.0..100.0).contains(&back.1) && back.0 - lost.0 > 10.0, "fix back at {back:?}");
    assert!(said_lost.0 >= lost.0 && said_lost.0 - lost.0 < 2.0, "said lost at {said_lost:?}");
    assert!(said_back.0 >= back.0 && said_back.0 - back.0 < 2.0, "said back at {said_back:?}");
    assert!(unknown.0 > lost.0 && known.0 > back.0, "position lost at {unknown:?}, found at {known:?}");
}

#[test]
#[ignore = "needs scripts/build-px4.sh"]
fn px4_loses_its_gps_under_a_roof_and_finds_it_again() {
    gps_under_a_roof(Firmware::Px4);
}

#[test]
#[ignore = "needs scripts/build-ardupilot.sh"]
fn ardupilot_loses_its_gps_under_a_roof_and_finds_it_again() {
    gps_under_a_roof(Firmware::ArduPilot);
}

/// Not a check: prints what the aircraft does on a gentle take-off, for
/// tuning. `TRACE_FC` is `ardupilot` or `px4`, `TRACE_FRAME` an airframe,
/// `TRACE_LEVEL` the thrust as a multiple of the hover's, `TRACE_STICK`
/// roll, pitch and yaw held from 1.5 s on.
#[test]
#[ignore = "diagnostic"]
fn trace() {
    let _one = exclusive();
    let env = |name: &str, default: &str| std::env::var(name).unwrap_or_else(|_| default.into());
    let firmware = if env("TRACE_FC", "ardupilot") == "px4" { Firmware::Px4 } else { Firmware::ArduPilot };
    let airframe = Airframe::from_key(&env("TRACE_FRAME", "racer")).expect("airframe");
    let params = airframe.params();
    let dir = Workdir::new("trace");
    let fc = firmware.launch(&params, &dir);
    let hub = Arc::new(InputHub::default());
    let stand = Vec3::Y * params.stance();
    let rt = Runtime::start(Sim::with_fc(params.clone(), fc), hub.clone(), stand, 0.0);
    arm(&rt, &hub, params.rotors());
    let throttle = firmware.throttle(&params, env("TRACE_LEVEL", "1.3").parse().unwrap());
    let stick: Vec<f32> = env("TRACE_STICK", "0,0,0").split(',').map(|v| v.parse().unwrap()).collect();
    for step in 0..40 {
        let t = step as f32 * 0.1;
        if t < 1.5 {
            hub.set_sticks(throttle, 0.0, 0.0, 0.0);
        } else {
            hub.set_sticks(throttle, stick[0], stick[1], stick[2]);
        }
        // Mean rates over the tenth of a second, and how much they shake
        // about it.
        let mut samples = Vec::new();
        for _ in 0..50 {
            samples.push(rt.snapshot().state.angular_velocity);
            sleep(Duration::from_millis(2));
        }
        let mean = samples.iter().copied().sum::<Vec3>() / samples.len() as f32;
        let shake = (samples.iter().map(|w| (*w - mean).length_squared()).sum::<f32>() / samples.len() as f32).sqrt();
        let s = rt.snapshot();
        let up = s.state.rotation * Vec3::Y;
        let m = &s.motor_commands[..params.rotors()];
        let (lo, hi) = m.iter().fold((1.0f32, 0.0f32), |(lo, hi), &v| (lo.min(v), hi.max(v)));
        println!(
            "t {t:.1} alt {:6.2} up ({:5.2} {:5.2} {:5.2}) rates ({:6.2} {:6.2} {:6.2}) shake {shake:5.2} motors {lo:.2}..{hi:.2}",
            s.state.position.y, up.x, up.y, up.z, mean.x, mean.y, mean.z,
        );
    }
}
