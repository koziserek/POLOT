//! Closed-loop flight with real ArduPilot and PX4 firmware, each running as
//! its SITL build in a child process. They need `scripts/build-ardupilot.sh`
//! and `scripts/build-px4.sh` to have been run, so these are opt-in:
//! `cargo test -p polot-runtime --test autopilots -- --ignored --nocapture`

use std::net::{SocketAddr, UdpSocket};
use std::path::PathBuf;
use std::sync::{Arc, Mutex, MutexGuard};
use std::thread::sleep;
use std::time::{Duration, Instant};

use polot_core::glam::Vec3;
use polot_core::{Airframe, DroneParams, FcStatus, FlightController, FlightMode, Sim, MAX_ROTORS};
use polot_runtime::{
    ArduPilotConfig, ArduPilotSitl, InputHub, Px4Config, Px4Setup, Px4Sitl, RotorflightConfig, RotorflightSitl, Runtime,
    Snapshot,
};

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
    /// Helicopters only (`scripts/build-rotorflight.sh`).
    Rotorflight,
}

impl Firmware {
    fn launch(self, params: &DroneParams, dir: &Workdir) -> Box<dyn FlightController> {
        match self {
            Firmware::ArduPilot => Box::new(
                // (The plane's and the helicopter's builds sit beside it.)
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
                    setup: Px4Setup::Fpv,
                })
                .expect("launch PX4"),
            ),
            Firmware::Rotorflight => Box::new(
                RotorflightSitl::launch(&RotorflightConfig {
                    binary: third_party().join("rotorflight/build/rotorflight_SITL.elf"),
                    workdir: dir.0.clone(),
                    params: params.clone(),
                })
                .expect("launch Rotorflight"),
            ),
        }
    }

    /// Throttle stick for `level` times the thrust of a hover.
    fn throttle(self, params: &DroneParams, level: f32) -> f32 {
        if params.is_heli() {
            // The stick is the collective: from the hover's, a few degrees
            // more for each tenth of the hover's thrust.
            return (params.hover_throttle() + 0.15 * (level - 1.0)).clamp(0.0, 1.0);
        }
        match self {
            Firmware::ArduPilot => (0.5 * level).min(1.0),
            // Thrust goes roughly with the square of the signal.
            Firmware::Px4 | Firmware::Rotorflight => (params.hover_signal() * level.sqrt()).min(1.0),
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
    if let Some(h) = &params.heli {
        spool_up(&rt, h);
    }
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
    if firmware == Firmware::Rotorflight {
        // In lockstep every step should be answered in full.
        let link = s.stats.fc_link.expect("link stats");
        assert!(link.missed * 100 < link.steps, "firmware misses steps: {link:?}");
    }

    hub.set_arm_switch(false);
    wait_for("motors stop", Duration::from_secs(3), &rt, |s| s.motor_commands == [0.0; MAX_ROTORS]);
}

/// Wait for a helicopter's governor to bring the rotor up to speed.
fn spool_up(rt: &Runtime, h: &polot_core::Heli) {
    let s = wait_for("rotor up to speed", Duration::from_secs(20), rt, |s| s.state.rotor_speed[0] > 0.97 * h.headspeed);
    println!("  rotor at {:.0} rpm", s.state.rotor_speed[0] * 60.0 / std::f32::consts::TAU);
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
    ardupilot_flies_the_heli: ArduPilot, Heli;
    px4_flies_the_racer: Px4, Racer;
    px4_flies_the_3_inch: Px4, Three;
    px4_flies_the_7_inch: Px4, LongRange;
    px4_flies_the_heavy_quad: Px4, Heavy;
    px4_flies_the_hexa: Px4, Hexa;
    px4_flies_the_x8: Px4, X8;
    px4_flies_the_x12: Px4, X12;
    px4_flies_the_heli: Px4, Heli;
}

/// The helicopter on Rotorflight: its governor spools the rotor up, then
/// the take-off, the sticks and the hover as for the others.
#[test]
#[ignore = "needs scripts/build-rotorflight.sh"]
fn rotorflight_flies_the_heli() {
    fly(Firmware::Rotorflight, Airframe::Heli);
}

/// The helicopter on Rotorflight, measured: the firmware's own word on
/// arming, how long its governor takes to bring the rotor up (in sim time:
/// the firmware runs in lockstep), how well it holds the headspeed, and a
/// hover in angle mode at the hover collective.
#[test]
#[ignore = "needs scripts/build-rotorflight.sh"]
fn rotorflight_spools_up_and_hovers_the_heli() {
    let _one = exclusive();
    let params = Airframe::Heli.params();
    let h = params.heli.unwrap();
    let dir = Workdir::new("heli-rf-hover");
    let fc = Firmware::Rotorflight.launch(&params, &dir);
    let hub = Arc::new(InputHub::default());
    let stand = Vec3::Y * params.stance();
    let rt = Runtime::start(Sim::with_fc(params.clone(), fc), hub.clone(), stand, 0.0);
    rt.set_mode(FlightMode::Angle);
    let rpm = |s: &Snapshot| s.state.rotor_speed[0] * 60.0 / std::f32::consts::TAU;
    let s = wait_for_status("firmware ready to arm", Duration::from_secs(30), &rt, |s| s.message.is_empty() && s.armed == Some(false));
    println!("  {s:?}");

    let start = Instant::now();
    loop {
        hub.set_arm_switch(true);
        if rt.fc_status().armed == Some(true) || start.elapsed() > Duration::from_secs(5) {
            break;
        }
        sleep(Duration::from_millis(20));
    }
    let s = wait_for_status("firmware armed", Duration::from_secs(5), &rt, |s| s.armed == Some(true));
    // Rotorflight levels only once it reckons itself airborne.
    assert_eq!(s.mode, "ACRO");
    let armed_at = rt.snapshot().sim_time;
    // (The sim arms only with the stick low.) The collective at zero while
    // it spools up.
    hub.set_sticks(0.5, 0.0, 0.0, 0.0);
    let s = wait_for("rotor at 97 % of the headspeed", Duration::from_secs(20), &rt, |s| {
        s.state.rotor_speed[0] > 0.97 * h.headspeed
    });
    let spool = s.sim_time - armed_at;
    println!("spool-up: {spool:.1} s of sim time from armed to 97 %");
    assert!((2.0..10.0).contains(&spool), "spool-up took {spool:.1} s");
    // Overshoot, then the hold on the ground.
    let mut highest = 0.0f32;
    let until = Instant::now() + Duration::from_secs(6);
    while Instant::now() < until {
        highest = highest.max(rpm(&rt.snapshot()));
        sleep(Duration::from_millis(5));
    }
    let ground = rpm(&rt.snapshot());
    println!("headspeed on the ground {ground:.0} rpm (highest {highest:.0}), ESC signal {:.3}", rt.snapshot().motor_commands[0]);
    assert!((ground - 1800.0).abs() < 30.0, "{ground} rpm");

    // Take off and hover at the hover collective.
    hub.set_sticks(params.hover_throttle() + 0.08, 0.0, 0.0, 0.0);
    wait_for("climb to 4 m", Duration::from_secs(10), &rt, |s| s.state.position.y > 4.0);
    hub.set_sticks(params.hover_throttle(), 0.0, 0.0, 0.0);
    sleep(Duration::from_secs(4));
    let a = rt.snapshot();
    sleep(Duration::from_secs(4));
    let b = rt.snapshot();
    let up = b.state.rotation * Vec3::Y;
    let drift = (b.state.position - a.state.position).with_y(0.0).length() / 4.0;
    let w = mean_rates(&rt);
    println!(
        "hover: climb {:.2} m/s, drifting {drift:.2} m/s, {:.0} rpm, up {up}, rates {w}, collective {:.1} deg, tail servo {:.3}, {:?}",
        b.state.velocity.y,
        rpm(&b),
        b.state.heli.collective.to_degrees(),
        b.surface_commands[polot_core::TAIL_SERVO],
        b.stats
    );
    assert!(b.state.velocity.y.abs() < 0.5, "climbing {}", b.state.velocity.y);
    assert!(w.length() < 0.1, "turning {w}");
    assert!(up.y > 0.98, "not level: {up}");
    assert!((rpm(&b) - 1800.0).abs() < 40.0, "{} rpm", rpm(&b));
    assert_eq!(rt.fc_status().mode, "ANGLE");

    // In angle mode a stick held out banks it and holds the bank.
    for (roll, pitch, what) in [(0.4, 0.0, "right"), (0.0, 0.4, "forward")] {
        hub.set_sticks(params.hover_throttle() + 0.02, roll, pitch, 0.0);
        sleep(Duration::from_millis(1500));
        let up = rt.snapshot().state.rotation * Vec3::Y;
        let w = mean_rates(&rt);
        println!("angle mode, stick {what}: up {up}, rates {w}");
        let tilt = if roll > 0.0 { up.x } else { -up.z };
        assert!(tilt > 0.15 && w.length() < 0.3, "{what}: up {up}, rates {w}");
        hub.set_sticks(params.hover_throttle(), 0.0, 0.0, 0.0);
        sleep(Duration::from_millis(1500));
        let up = rt.snapshot().state.rotation * Vec3::Y;
        assert!(up.y > 0.98, "not level again: {up}");
    }

    // The configurator's port answers while it flies: MSP_API_VERSION.
    {
        use std::io::{Read, Write};
        let mut tcp = std::net::TcpStream::connect("127.0.0.1:5761").expect("configurator port");
        tcp.set_read_timeout(Some(Duration::from_secs(2))).unwrap();
        tcp.write_all(&[b'$', b'M', b'<', 0, 1, 1]).unwrap();
        let mut reply = [0u8; 9];
        tcp.read_exact(&mut reply).expect("MSP reply on 5761");
        assert_eq!(&reply[..5], b"$M>\x03\x01");
        println!("configurator port: MSP API {}.{}", reply[6], reply[7]);
    }

    hub.set_arm_switch(false);
    wait_for_status("firmware disarmed", Duration::from_secs(3), &rt, |s| s.armed == Some(false));
    wait_for("motor stops", Duration::from_secs(1), &rt, |s| s.motor_commands[0] == 0.0);
}

/// The helicopter on ArduCopter: arm, the rotor spun up through the motor
/// interlock, a take-off in stabilize, then loiter holding its place on GPS
/// with the sticks left alone, and a landing in stabilize.
#[test]
#[ignore = "needs scripts/build-ardupilot.sh"]
fn ardupilot_hovers_the_heli_in_loiter_and_lands_it() {
    let _one = exclusive();
    let params = Airframe::Heli.params();
    let h = params.heli.unwrap();
    let dir = Workdir::new("heli-loiter");
    let fc = Firmware::ArduPilot.launch(&params, &dir);
    let hub = Arc::new(InputHub::default());
    let rt = Runtime::start(Sim::with_fc(params.clone(), fc), hub.clone(), Vec3::Y * params.stance(), 0.0);
    rt.set_mode(FlightMode::Angle);
    // The collective down to arm, as ArduCopter wants it.
    hub.set_sticks(0.0, 0.0, 0.0, 0.0);
    println!("--- {} flying the heli", rt.fc_name());
    // Loiter needs its estimate to know where it is.
    let mut telemetry = Telemetry::open(Firmware::ArduPilot);
    let start = Instant::now();
    while telemetry.listen().position_known != Some(true) {
        assert!(start.elapsed() < Duration::from_secs(90), "never had a position: {:?}", telemetry.heard);
        sleep(Duration::from_millis(50));
    }
    println!("position known after {:.1?}", start.elapsed());
    arm(&rt, &hub, 1);
    spool_up(&rt, &h);
    let hover = params.hover_throttle();
    hub.set_sticks(hover + 0.06, 0.0, 0.0, 0.0);
    let s = wait_for("climb to 8 m", Duration::from_secs(15), &rt, |s| s.state.position.y > 8.0);
    let up = s.state.rotation * Vec3::Y;
    println!("  up {up}, drifted {:.1} m", s.state.position.with_y(0.0).length());
    assert!(up.y > 0.97, "tipped over during takeoff: up = {up}");
    hub.set_sticks(hover, 0.0, 0.0, 0.0);
    sleep(Duration::from_secs(2));

    // Loiter: the sticks centred, the throttle in the middle.
    rt.set_mode(FlightMode::ViewOnly);
    wait_for_status("loiter", Duration::from_secs(5), &rt, |s| s.mode.to_uppercase().contains("LOITER"));
    sleep(Duration::from_secs(3));
    let start = rt.snapshot().state.position;
    let mut furthest = 0.0f32;
    for _ in 0..100 {
        sleep(Duration::from_millis(100));
        let s = rt.snapshot();
        furthest = furthest.max((s.state.position - start).length());
    }
    let s = rt.snapshot();
    println!(
        "loiter: furthest {furthest:.2} m in 10 s, at {:.1} m up, {:.0} rpm, {:.1} A",
        s.state.position.y,
        s.state.rotor_speed[0] * 60.0 / std::f32::consts::TAU,
        s.state.battery_current
    );
    assert!(furthest < 3.0, "wandered {furthest} m");
    assert!(s.state.position.y > 4.0);

    // Down again in stabilize, a little under the hover's collective.
    rt.set_mode(FlightMode::Angle);
    hub.set_sticks(hover - 0.06, 0.0, 0.0, 0.0);
    let s = wait_for("touchdown", Duration::from_secs(30), &rt, |s| s.on_ground);
    println!("touched down at {:.2} m/s", s.state.velocity.y);
    assert!(s.state.velocity.length() < 2.5, "landed hard: {}", s.state.velocity);
    hub.set_sticks(0.0, 0.0, 0.0, 0.0);
    sleep(Duration::from_secs(1));
    let s = rt.snapshot();
    assert!((s.state.rotation * Vec3::Y).y > 0.95);
    println!("loop: {:?}", s.stats);
    assert!(s.stats.rate_hz > 990.0, "sim loop slowed down: {:?}", s.stats);
    hub.set_arm_switch(false);
    wait_for("ESC off", Duration::from_secs(3), &rt, |s| s.motor_commands[0] == 0.0);
}

/// The helicopter's throttle hold on ArduCopter: up to 40 m in stabilize,
/// the hold on (the motor interlock down, the firmware still armed), the
/// collective lowered so that the rotor keeps turning in the descent, then
/// the hold off at 15 m and the governor's ramp brings the rotor back in
/// time to catch it (a practice autorotation with a power recovery).
#[test]
#[ignore = "needs scripts/build-ardupilot.sh"]
fn ardupilot_heli_throttle_hold_autorotates_and_recovers() {
    let _one = exclusive();
    let params = Airframe::Heli.params();
    let h = params.heli.unwrap();
    let dir = Workdir::new("heli-hold");
    let fc = Firmware::ArduPilot.launch(&params, &dir);
    let hub = Arc::new(InputHub::default());
    let rt = Runtime::start(Sim::with_fc(params.clone(), fc), hub.clone(), Vec3::Y * params.stance(), 0.0);
    rt.set_mode(FlightMode::Angle);
    hub.set_sticks(0.0, 0.0, 0.0, 0.0);
    println!("--- {} throttle hold", rt.fc_name());
    arm(&rt, &hub, 1);
    spool_up(&rt, &h);
    let hover = params.hover_throttle();
    hub.set_sticks(hover + 0.12, 0.0, 0.0, 0.0);
    wait_for("climb to 40 m", Duration::from_secs(40), &rt, |s| s.state.position.y > 40.0);
    hub.set_sticks(hover, 0.0, 0.0, 0.0);
    sleep(Duration::from_secs(2));

    // The hold: three degrees of negative collective.
    hub.set_throttle_hold(true);
    hub.set_sticks(0.5 - 3.0 / 24.0, 0.0, 0.0, 0.0);
    wait_for("ESC off in the hold", Duration::from_secs(5), &rt, |s| s.motor_commands[0] == 0.0);
    assert_eq!(rt.fc_status().armed, Some(true), "the hold disarmed it");
    let (mut slowest, mut sink) = (f32::MAX, 0.0f32);
    let s = loop {
        sleep(Duration::from_millis(20));
        let s = rt.snapshot();
        assert_eq!(s.motor_commands[0], 0.0, "motor driven in the hold");
        slowest = slowest.min(s.state.rotor_speed[0]);
        sink = sink.max(-s.state.velocity.y);
        if s.state.position.y < 15.0 || s.on_ground {
            break s;
        }
    };
    let rpm = |w: f32| w * 60.0 / std::f32::consts::TAU;
    println!(
        "held from {:.0} m to {:.1} m: rotor slowest {:.0} rpm, sinking up to {sink:.1} m/s, up {}",
        40.0,
        s.state.position.y,
        rpm(slowest),
        s.state.rotation * Vec3::Y
    );
    assert!(slowest > 0.6 * h.headspeed, "rotor slowed to {:.0} rpm", rpm(slowest));
    assert!((s.state.rotation * Vec3::Y).y > 0.9, "tipped in the descent");

    // Power back: the interlock up, the governor ramps the rotor up.
    hub.set_throttle_hold(false);
    hub.set_sticks(hover + 0.1, 0.0, 0.0, 0.0);
    let back = wait_for("rotor back to speed", Duration::from_secs(10), &rt, |s| {
        s.state.rotor_speed[0] > 0.95 * h.headspeed
    });
    println!("rotor back at {:.1} m", back.state.position.y);
    let mut lowest = back.state.position.y;
    for _ in 0..150 {
        sleep(Duration::from_millis(20));
        let s = rt.snapshot();
        lowest = lowest.min(s.state.position.y);
        assert!(!s.on_ground || s.state.velocity.length() < 3.0, "hit the ground at {}", s.state.velocity);
    }
    let s = rt.snapshot();
    println!("lowest {lowest:.1} m, then climbing at {:.1} m/s", s.state.velocity.y);
    assert!(s.state.velocity.y > -0.5, "still sinking at {} m/s", s.state.velocity.y);

    // Down and off.
    hub.set_sticks(hover - 0.06, 0.0, 0.0, 0.0);
    wait_for("touchdown", Duration::from_secs(60), &rt, |s| s.on_ground);
    hub.set_sticks(0.0, 0.0, 0.0, 0.0);
    sleep(Duration::from_secs(1));
    hub.set_arm_switch(false);
    wait_for("ESC off", Duration::from_secs(3), &rt, |s| s.motor_commands[0] == 0.0);
}

/// The helicopter on PX4's autonomy setup: arm in position mode, wait for
/// PX4 to wind the rotor up, climb on the stick, hold its place with the
/// sticks centred, and land on the stick (PX4 disarms by itself).
#[test]
#[ignore = "needs scripts/build-px4.sh"]
fn px4_hovers_the_heli_in_position_mode() {
    let _one = exclusive();
    let params = Airframe::Heli.params();
    let h = params.heli.unwrap();
    let dir = Workdir::new("heli-position");
    let fc = Px4Sitl::launch(&Px4Config {
        build: third_party().join("px4/build/px4_sitl_default"),
        workdir: dir.0.clone(),
        params: params.clone(),
        setup: Px4Setup::Autonomy,
    })
    .expect("launch PX4");
    let hub = Arc::new(InputHub::default());
    let rt = Runtime::start(Sim::with_fc(params.clone(), Box::new(fc)), hub.clone(), Vec3::Y * params.stance(), 0.0);
    // The autonomy setup's first mode-switch position: position mode.
    rt.set_mode(FlightMode::Acro);
    println!("--- {} autonomy flying the heli", rt.fc_name());
    let mut telemetry = Telemetry::open(Firmware::Px4);
    let start = Instant::now();
    while telemetry.listen().position_known != Some(true) {
        assert!(start.elapsed() < Duration::from_secs(90), "never had a position: {:?}", telemetry.heard);
        sleep(Duration::from_millis(50));
    }
    println!("position known after {:.1?}", start.elapsed());
    hub.set_sticks(0.0, 0.0, 0.0, 0.0);
    arm(&rt, &hub, 1);
    wait_for_status("position mode", Duration::from_secs(5), &rt, |s| s.mode == "POSITION");
    spool_up(&rt, &h);
    // Up at most 3 m/s on the stick, then centred.
    hub.set_sticks(0.8, 0.0, 0.0, 0.0);
    let s = wait_for("climb to 6 m", Duration::from_secs(20), &rt, |s| s.state.position.y > 6.0);
    let up = s.state.rotation * Vec3::Y;
    println!("  up {up}, drifted {:.1} m", s.state.position.with_y(0.0).length());
    assert!(up.y > 0.97, "tipped over during takeoff: up = {up}");
    hub.set_sticks(0.5, 0.0, 0.0, 0.0);
    sleep(Duration::from_secs(4));
    let start = rt.snapshot().state.position;
    let (mut furthest, mut collective) = (0.0f32, Vec::new());
    for _ in 0..100 {
        sleep(Duration::from_millis(100));
        let s = rt.snapshot();
        furthest = furthest.max((s.state.position - start).length());
        collective.push(s.state.heli.collective.to_degrees());
    }
    let s = rt.snapshot();
    let mean = collective.iter().sum::<f32>() / collective.len() as f32;
    println!(
        "position hold: furthest {furthest:.2} m in 10 s, at {:.1} m up, collective {mean:.2} deg, {:.0} rpm, rates {}",
        s.state.position.y,
        s.state.rotor_speed[0] * 60.0 / std::f32::consts::TAU,
        mean_rates(&rt),
    );
    assert!(furthest < 2.0, "wandered {furthest} m");
    assert!(s.state.position.y > 4.0);

    // Down on the stick; PX4 disarms two seconds after landing.
    hub.set_sticks(0.2, 0.0, 0.0, 0.0);
    let s = wait_for("touchdown", Duration::from_secs(30), &rt, |s| s.on_ground);
    println!("touched down at {:.2} m/s", s.state.velocity.y);
    assert!(s.state.velocity.length() < 2.0, "landed hard: {}", s.state.velocity);
    hub.set_sticks(0.0, 0.0, 0.0, 0.0);
    wait_for_status("disarmed after landing", Duration::from_secs(10), &rt, |s| s.armed == Some(false));
    let s = rt.snapshot();
    assert!((s.state.rotation * Vec3::Y).y > 0.95);
    println!("loop: {:?}", s.stats);
    assert!(s.stats.rate_hz > 990.0, "sim loop slowed down: {:?}", s.stats);
    hub.set_arm_switch(false);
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
    // The most steps of one second for which the firmware sent nothing
    // new, and of how many.
    let mut behind = (0, 1000);
    for tenth in 0..60 {
        sleep(Duration::from_millis(100));
        let s = rt.snapshot();
        lowest = lowest.min(s.state.position.y);
        if let Some(link) = s.stats.fc_link {
            if link.missed > behind.0 {
                behind = (link.missed, link.steps);
            }
        }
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
    println!("never lower than {lowest:.2} m; the firmware sent nothing new for at most {} of {} steps of a second", behind.0, behind.1);
    // A firmware that is not given the processor answers late, the nose
    // drops further after the catapult than it steers it, and the plane
    // touches the ground before it climbs (measured: alone, never under
    // 0.85 m in twenty flights and no step missed; beside 72 busy
    // processes, down on its wheels in two of three, a tenth of the
    // steps missed). Said with the failure, so that it is not taken for
    // the plane's.
    let starved = if behind.0 * 50 > behind.1 {
        format!(
            " (the firmware sent nothing new for {} of {} steps of one second: it was not given the processor. \
             Run this again with the machine to itself)",
            behind.0, behind.1
        )
    } else {
        String::new()
    };
    assert!(lowest > 0.5, "sank to {lowest} m{starved}");
    assert!(s.state.position.y > 4.0 && up.y > 0.9, "did not fly away: {:?}, up {up}{starved}", s.state.position);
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

/// One of the other planes (the flying wing, the glider, the towplane, the
/// aerobatic plane): armed, sent off its catapult (the glider up its
/// line), flown level, and each stick tried: it flies on hands off and
/// turns the right way. The glider's throttle stick works its airbrakes.
fn launched_plane(firmware: Firmware, airframe: Airframe) {
    let _one = exclusive();
    let params = airframe.params();
    let glider = params.is_glider();
    let dir = Workdir::new(airframe.key());
    let fc = firmware.launch(&params, &dir);
    let hub = Arc::new(InputHub::default());
    let stand = Vec3::Y * params.stance();
    let rt = Runtime::start(Sim::with_fc(params.clone(), fc), hub.clone(), stand, 0.0);
    println!("--- {} flying the {}", rt.fc_name(), airframe.key());

    // Armed when the motor answers the throttle; the glider, which has
    // none, when the firmware says so.
    let start = Instant::now();
    loop {
        hub.set_sticks(0.0, 0.0, 0.0, 0.0);
        hub.set_arm_switch(true);
        sleep(Duration::from_millis(3500));
        hub.set_sticks(1.0, 0.0, 0.0, 0.0);
        sleep(Duration::from_millis(300));
        let armed = if glider { rt.fc_status().armed == Some(true) } else { rt.snapshot().motor_commands[0] > 0.5 };
        if armed {
            break;
        }
        assert!(start.elapsed() < Duration::from_secs(90), "never armed");
        hub.set_arm_switch(false);
        sleep(Duration::from_millis(500));
    }
    println!("armed after {:.1?}", start.elapsed());
    hub.request_launch();
    sleep(Duration::from_secs_f32(params.launch.seconds + params.launch.line + 0.05));
    let s = rt.snapshot();
    println!("let go {:.1} m up at {:.1} m/s", s.state.position.y, s.state.velocity.length());

    // A pilot who holds the nose at a given height above the horizon and
    // the wings level, for so long, at this throttle.
    let cruise = if glider { 1.0 } else { 0.6 };
    // (`level`: the nose a little higher the faster it sinks, to stay
    // at the height it has.)
    let hold_nose = |wanted: f32, level: bool, throttle: f32, seconds: f32| {
        let began = Instant::now();
        let mut lowest = f32::MAX;
        while began.elapsed().as_secs_f32() < seconds {
            let s = rt.snapshot();
            lowest = lowest.min(s.state.position.y);
            let nose = s.state.rotation * Vec3::NEG_Z;
            let right = s.state.rotation * Vec3::X;
            let wanted = if level { (wanted - 0.05 * s.state.velocity.y).clamp(-0.1, 0.25) } else { wanted };
            let pitch = ((nose.y - wanted) * 2.0).clamp(-0.3, 0.3);
            let roll = (right.y * 2.0).clamp(-0.3, 0.3);
            hub.set_sticks(throttle, roll, pitch, 0.0);
            sleep(Duration::from_millis(20));
        }
        lowest
    };
    // Away from the ground first, then level at the cruise (the glider:
    // nose down into its glide).
    let lowest = hold_nose(if glider { -0.06 } else { 0.25 }, false, 1.0, 7.0);
    let s = rt.snapshot();
    println!("7 s on: {:.1} m up at {:.1} m/s, never lower than {lowest:.1} m", s.state.position.y, s.state.velocity.length());
    assert!(lowest > 0.2 && s.state.position.y > if glider { 40.0 } else { 12.0 }, "did not fly away: {:?}", s.state.position);
    hold_nose(if glider { -0.06 } else { 0.02 }, !glider, cruise, 5.0);
    hub.set_sticks(cruise, 0.0, 0.0, 0.0);
    let before = rt.snapshot().state.position.y;
    sleep(Duration::from_millis(3000));
    let s = rt.snapshot();
    let up = s.state.rotation * Vec3::Y;
    let w = mean_rates(&rt);
    let speed = s.state.velocity.length();
    println!(
        "hands off: {speed:.1} m/s, climbing {:.2} m/s, up {up}, rates {w}, surfaces {:?}",
        (s.state.position.y - before) / 3.0,
        s.surface_commands,
    );
    assert!(!s.on_ground && (7.0..35.0).contains(&speed), "speed {speed}");
    assert!(up.y > 0.9, "not flying level: up = {up}");
    assert!(w.length() < 0.2, "not holding still: {w}");

    // Our body axes: +X nose-up, +Y nose-left, +Z roll-left.
    let turn = |roll: f32, pitch: f32, yaw: f32| {
        hub.set_sticks(cruise, roll, pitch, yaw);
        sleep(Duration::from_millis(400));
        let w = mean_rates(&rt);
        let surfaces = rt.snapshot().surface_commands;
        println!("  surfaces {surfaces:?}");
        hub.set_sticks(cruise, -roll, -pitch, -yaw);
        sleep(Duration::from_millis(500));
        // Level again, at the height it has, for the next stick.
        hold_nose(if glider { -0.06 } else { 0.02 }, !glider, cruise, 2.0);
        hub.set_sticks(cruise, 0.0, 0.0, 0.0);
        (w, surfaces)
    };
    let asked = 0.5 * params.max_rate.to_radians();
    let (w, surfaces) = turn(0.5, 0.0, 0.0);
    println!("roll right 50%: {w}");
    assert!(w.z < -0.3 * asked && w.z > -1.6 * asked, "roll: {w}");
    assert!(surfaces[polot_core::AILERON] > 0.0, "aileron: {surfaces:?}");
    let (w, surfaces) = turn(0.0, 0.3, 0.0);
    println!("pitch forward 30%: {w}");
    assert!(w.x < -0.05 && w.z.abs() < 0.3, "pitch: {w}");
    assert!(surfaces[polot_core::ELEVATOR] < 0.0, "elevator: {surfaces:?}");
    if params.has_surface(polot_core::RUDDER) {
        let (w, _) = turn(0.0, 0.0, 0.5);
        println!("rudder right 50%: {w}");
        assert!(w.y < -0.03 || w.z < -0.1, "yaw: {w}");
    } else {
        // No rudder to move: whatever the firmware puts on that output
        // (PX4 a few millionths) does nothing.
        assert!(surfaces[polot_core::RUDDER].abs() < 1e-3);
    }
    if glider {
        // The throttle stick at the bottom: the airbrakes right out, and
        // it comes down faster; at the top, in again.
        assert!(rt.snapshot().surface_commands[polot_core::SPOILER] < 0.02);
        hub.set_sticks(0.0, 0.0, 0.0, 0.0);
        sleep(Duration::from_millis(1500));
        let s = rt.snapshot();
        println!("brakes out: {:?}, sinking {:.2} m/s", s.surface_commands, -s.state.velocity.y);
        assert!(s.surface_commands[polot_core::SPOILER] > 0.98 && s.motor_commands == [0.0; MAX_ROTORS]);
        hub.set_sticks(1.0, 0.0, 0.0, 0.0);
        sleep(Duration::from_millis(500));
        assert!(rt.snapshot().surface_commands[polot_core::SPOILER] < 0.02);
    }

    let s = rt.snapshot();
    let up = s.state.rotation * Vec3::Y;
    println!("after the turns: up = {up}, {:.0} m up, loop {:?}", s.state.position.y, s.stats);
    assert!(up.y > 0.7 && !s.on_ground, "lost it: up = {up}");
    assert!(s.stats.rate_hz > 990.0, "sim loop slowed down: {:?}", s.stats);
    hub.set_sticks(0.0, 0.0, 0.0, 0.0);
    hub.set_arm_switch(false);
}

#[test]
#[ignore = "needs scripts/build-ardupilot.sh"]
fn ardupilot_flies_the_flying_wing_by_its_elevons() {
    launched_plane(Firmware::ArduPilot, Airframe::Wing);
}

#[test]
#[ignore = "needs scripts/build-ardupilot.sh"]
fn ardupilot_flies_the_glider_with_no_motor() {
    launched_plane(Firmware::ArduPilot, Airframe::Glider);
}

#[test]
#[ignore = "needs scripts/build-ardupilot.sh"]
fn ardupilot_flies_the_towplane() {
    launched_plane(Firmware::ArduPilot, Airframe::Tug);
}

#[test]
#[ignore = "needs scripts/build-ardupilot.sh"]
fn ardupilot_flies_the_aerobatic_plane() {
    launched_plane(Firmware::ArduPilot, Airframe::Aerobat);
}

/// (PX4 is given an aileron and an elevator, as for the trainer: the wing's
/// own elevons take the two together.)
#[test]
#[ignore = "needs scripts/build-px4.sh"]
fn px4_flies_the_flying_wing() {
    launched_plane(Firmware::Px4, Airframe::Wing);
}

#[test]
#[ignore = "needs scripts/build-px4.sh"]
fn px4_flies_the_towplane() {
    launched_plane(Firmware::Px4, Airframe::Tug);
}

#[test]
#[ignore = "needs scripts/build-px4.sh"]
fn px4_flies_the_aerobatic_plane() {
    launched_plane(Firmware::Px4, Airframe::Aerobat);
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

/// MAVLink messages as PX4 sends them to an offboard program (UDP 14540):
/// each message's id and its payload, zeros cut off the end put back.
fn mavlink_messages(data: &[u8], out: &mut Vec<(u32, Vec<u8>)>) {
    let mut at = 0;
    while at + 8 <= data.len() {
        let (header, id, signed) = match data[at] {
            0xFD if at + 12 <= data.len() => {
                (10, u32::from_le_bytes([data[at + 7], data[at + 8], data[at + 9], 0]), data[at + 2] & 1 != 0)
            }
            0xFE => (6, data[at + 5] as u32, false),
            _ => {
                at += 1;
                continue;
            }
        };
        let length = data[at + 1] as usize;
        let end = at + header + length;
        if end + 2 > data.len() {
            return;
        }
        let mut payload = data[at + header..end].to_vec();
        payload.resize(64, 0);
        out.push((id, payload));
        at = end + 2 + if signed { 13 } else { 0 };
    }
}

fn f32_at(p: &[u8], at: usize) -> f32 {
    f32::from_le_bytes([p[at], p[at + 1], p[at + 2], p[at + 3]])
}

/// The rangefinder and terrain following with PX4: a quad flown in PX4's
/// position mode across level ground, up a slope of 4 m and over a terrace,
/// with `RANGEFINDER_TERRAIN_PARAMS` (it keeps its height over the ground).
/// PX4's own reports of the lidar's distance (`DISTANCE_SENSOR`) and of its
/// height over the ground (`ALTITUDE.bottom_clearance`) must agree with the
/// truth, and the height over the ground must hold while the ground rises.
#[test]
#[ignore = "needs scripts/build-px4.sh"]
fn px4_follows_the_terrain_by_the_rangefinder() {
    use polot_core::glam::Quat;
    use polot_core::{FlightMode, World};
    use polot_runtime::px4::RANGEFINDER_TERRAIN_PARAMS;
    use std::net::UdpSocket;

    let _one = exclusive();
    let params = Airframe::Racer.params();
    let dir = Workdir::new("terrain");
    // Position mode on the upper half of the mode switch (our angle mode).
    let mut set: Vec<String> =
        RANGEFINDER_TERRAIN_PARAMS.iter().map(|(n, v)| format!("{n}={v}")).collect();
    set.extend((4..=6).map(|i| format!("COM_FLTMODE{i}=2")));
    std::env::set_var("POLOT_PX4_SET", set.join(","));
    let fc = Firmware::Px4.launch(&params, &dir);
    std::env::remove_var("POLOT_PX4_SET");

    // Level ground, then from 15 m ahead a slope up 4 m over 20 m, and a
    // terrace 4 m high from 35 m to 80 m ahead (ahead is -z).
    let mut world = World::flat_ground();
    let (w, a, b) = (15.0, -15.0, -35.0);
    let ramp = [
        Vec3::new(-w, 0.0, a), Vec3::new(w, 0.0, a), Vec3::new(w, 4.0, b),
        Vec3::new(-w, 0.0, a), Vec3::new(w, 4.0, b), Vec3::new(-w, 4.0, b),
    ];
    assert!(world.add_triangles(ramp.to_vec()));
    world.add_box(Vec3::new(0.0, 2.0, -57.5), Quat::IDENTITY, Vec3::new(2.0 * w, 4.0, 45.0));
    let mut sim = Sim::with_fc(params.clone(), fc);
    sim.world = Arc::new(world);

    let offboard = UdpSocket::bind("127.0.0.1:14540").expect("bind 14540");
    offboard.set_nonblocking(true).unwrap();
    let hub = Arc::new(InputHub::default());
    let rt = Runtime::start(sim, hub.clone(), Vec3::Y * params.stance(), 0.0);
    rt.set_mode(FlightMode::Angle);
    println!("--- {} following the terrain", rt.fc_name());
    hub.set_sticks(0.0, 0.0, 0.0, 0.0);
    arm(&rt, &hub, params.rotors());

    // PX4's latest lidar distance and height over the ground, m.
    let mut px4_range = f32::NAN;
    let mut px4_clearance = f32::NAN;
    let mut buf = [0u8; 65536];
    let mut messages = Vec::new();
    let mut listen = |range: &mut f32, clearance: &mut f32| {
        while let Ok(n) = offboard.recv(&mut buf) {
            messages.clear();
            mavlink_messages(&buf[..n], &mut messages);
            for (id, p) in &messages {
                match id {
                    132 => *range = u16::from_le_bytes([p[8], p[9]]) as f32 / 100.0,
                    141 => *clearance = f32_at(p, 28),
                    _ => {}
                }
            }
        }
    };

    // Up to about 3 m over the ground, then hold.
    hub.set_sticks(0.8, 0.0, 0.0, 0.0);
    wait_for("climb to 3 m", Duration::from_secs(20), &rt, |s| s.height > 3.0);
    hub.set_sticks(0.5, 0.0, 0.0, 0.0);
    let hover_until = Instant::now() + Duration::from_secs(6);
    while Instant::now() < hover_until {
        listen(&mut px4_range, &mut px4_clearance);
        sleep(Duration::from_millis(20));
    }
    let s = rt.snapshot();
    let start = s.state.position.y;
    let lidar = s.range.distance().expect("a lidar reading");
    println!(
        "hovering: {:.2} m over the ground, lidar {lidar:.2} m; PX4: lidar {px4_range:.2} m, over the ground {px4_clearance:.2} m",
        s.height
    );
    assert!((px4_range - lidar).abs() < 0.2, "PX4's lidar {px4_range} vs ours {lidar}");
    assert!((px4_clearance - s.height).abs() < 0.5, "PX4's height over the ground {px4_clearance} vs {}", s.height);
    let hover = s.height;

    // Forward across the slope and the terrace.
    hub.set_sticks(0.5, 0.0, 0.6, 0.0);
    let began = Instant::now();
    let (mut lowest, mut highest) = (f32::MAX, f32::MIN);
    let mut worst_px4 = 0.0f32;
    loop {
        listen(&mut px4_range, &mut px4_clearance);
        let s = rt.snapshot();
        let ahead = -s.state.position.z;
        if (5.0..65.0).contains(&ahead) {
            lowest = lowest.min(s.height);
            highest = highest.max(s.height);
            if px4_clearance.is_finite() {
                worst_px4 = worst_px4.max((px4_clearance - s.height).abs());
            }
        }
        if began.elapsed().as_millis() % 1000 < 20 {
            println!(
                "  {ahead:5.1} m ahead: {:5.2} m up, {:4.2} m over the ground; PX4 lidar {px4_range:5.2}, over the ground {px4_clearance:5.2}",
                s.state.position.y, s.height,
            );
        }
        if ahead > 65.0 {
            break;
        }
        assert!(began.elapsed() < Duration::from_secs(90), "never got across: {:?}", s.state.position);
        sleep(Duration::from_millis(20));
    }
    hub.set_sticks(0.5, 0.0, 0.0, 0.0);
    let s = rt.snapshot();
    println!(
        "across: climbed {:.2} m with the ground; over the ground {lowest:.2}..{highest:.2} m (hovered at {hover:.2}); PX4's estimate off by up to {worst_px4:.2} m; loop {:?}",
        s.state.position.y - start,
        s.stats
    );
    assert!(s.state.position.y - start > 3.0, "did not rise with the ground");
    assert!(lowest > hover - 1.5 && highest < hover + 1.5, "height over the ground {lowest}..{highest}");
    hub.set_arm_switch(false);
    wait_for("motors stop", Duration::from_secs(3), &rt, |s| s.motor_commands == [0.0; MAX_ROTORS]);
}

/// ArduCopter reads the rangefinder (`rng_1`): hovering over level ground,
/// the distance it reports to a ground station (`DISTANCE_SENSOR`, UDP
/// 14550) is the lidar's. And it reads the optical flow sensor (sent as
/// `OPTICAL_FLOW` over its SERIAL2): asked for it, it reports the flow
/// with our quality.
#[test]
#[ignore = "needs scripts/build-ardupilot.sh"]
fn ardupilot_reads_the_rangefinder() {
    use std::net::UdpSocket;

    let _one = exclusive();
    let params = Airframe::Racer.params();
    let dir = Workdir::new("ardupilot-range");
    // Our settings, and the stream that carries the rangefinder at 5 Hz.
    let own = dir.0.join(params.airframe.key());
    std::fs::create_dir_all(&own).unwrap();
    let settings = polot_runtime::ardupilot::settings_for(&params) + "MAV1_EXTRA3 5\n";
    std::fs::write(own.join("polot.parm"), settings).unwrap();
    let gcs = UdpSocket::bind("127.0.0.1:14550").expect("bind 14550");
    gcs.set_nonblocking(true).unwrap();
    let fc = Firmware::ArduPilot.launch(&params, &dir);
    let hub = Arc::new(InputHub::default());
    let rt = Runtime::start(Sim::with_fc(params.clone(), fc), hub.clone(), Vec3::Y * params.stance(), 0.0);
    arm(&rt, &hub, params.rotors());
    hub.set_sticks(Firmware::ArduPilot.throttle(&params, 1.4), 0.0, 0.0, 0.0);
    wait_for("climb to 2 m", Duration::from_secs(12), &rt, |s| s.height > 2.0);
    hub.set_sticks(Firmware::ArduPilot.throttle(&params, 1.0), 0.0, 0.0, 0.0);

    let mut buf = [0u8; 65536];
    let mut messages = Vec::new();
    let began = Instant::now();
    let mut compared = 0;
    let mut seen = std::collections::BTreeSet::new();
    // A ground station's heartbeat (MAVLink 1, system 255), once a second.
    let heartbeat = {
        let body = [9u8, 0, 255, 190, 0, 0, 0, 0, 0, 6, 8, 0, 0, 3];
        let mut crc = 0xFFFFu16;
        for &byte in body.iter().chain(&[50u8]) {
            let mut t = byte ^ (crc & 0xFF) as u8;
            t ^= t << 4;
            crc = (crc >> 8) ^ ((t as u16) << 8) ^ ((t as u16) << 3) ^ ((t as u16) >> 4);
        }
        let mut frame = vec![0xFE];
        frame.extend_from_slice(&body);
        frame.extend_from_slice(&crc.to_le_bytes());
        frame
    };
    let mut beat = Instant::now() - Duration::from_secs(2);
    let mut flows = Vec::new();
    while began.elapsed() < Duration::from_secs(6) {
        while let Ok((n, from)) = gcs.recv_from(&mut buf) {
            if beat.elapsed() > Duration::from_secs(1) {
                let _ = gcs.send_to(&heartbeat, from);
                beat = Instant::now();
                // MAV_CMD_SET_MESSAGE_INTERVAL: OPTICAL_FLOW, 5 a second.
                let mut p = Vec::new();
                for v in [100.0f32, 200_000.0, 0.0, 0.0, 0.0, 0.0, 0.0] {
                    p.extend_from_slice(&v.to_le_bytes());
                }
                p.extend_from_slice(&511u16.to_le_bytes());
                p.extend_from_slice(&[1, 1, 0]);
                use polot_runtime::mavlink::{self, crc_extra};
                let frame = mavlink::frame(255, 190, 0, mavlink::COMMAND_LONG, crc_extra(mavlink::COMMAND_LONG), &p);
                let _ = gcs.send_to(&frame, from);
            }
            messages.clear();
            mavlink_messages(&buf[..n], &mut messages);
            for (id, p) in &messages {
                seen.insert(*id);
                if *id == 253 {
                    println!("  ArduPilot says: {}", String::from_utf8_lossy(&p[1..51]).trim_end_matches('\0'));
                }
                if *id == 100 {
                    // Its quality, and the flow less the body's rates, rad/s.
                    flows.push((p[25], f32_at(p, 8), f32_at(p, 12)));
                }
                if *id == 132 {
                    let theirs = u16::from_le_bytes([p[8], p[9]]) as f32 / 100.0;
                    let s = rt.snapshot();
                    let ours = s.range.distance().unwrap_or(f32::NAN);
                    println!("ArduPilot's rangefinder {theirs:.2} m, ours {ours:.2} m, {:.2} m over the ground", s.height);
                    if (theirs - ours).abs() < 0.3 {
                        compared += 1;
                    }
                }
            }
        }
        sleep(Duration::from_millis(10));
    }
    assert!(compared >= 5, "{compared} of ArduPilot's DISTANCE_SENSOR readings agreed with ours; it sent {seen:?}");
    println!("ArduPilot's optical flow (quality, compensated x, y): {flows:?}, ours {:?}", rt.snapshot().flow);
    assert!(flows.iter().filter(|f| f.0 > 100).count() >= 5, "ArduPilot's OPTICAL_FLOW: {flows:?}");
    hub.set_arm_switch(false);
}

/// Wait for the flight controller's own word to come round to `ok`.
fn wait_for_status(what: &str, timeout: Duration, rt: &Runtime, ok: impl Fn(&FcStatus) -> bool) -> FcStatus {
    let start = Instant::now();
    loop {
        let s = rt.fc_status();
        if ok(&s) {
            println!("{what}: after {:.2?} ({s:?})", start.elapsed());
            return s;
        }
        assert!(start.elapsed() < timeout, "timed out waiting for: {what}\n{s:?}");
        sleep(Duration::from_millis(20));
    }
}

/// The firmware's own arming, as against the switch: armed after arming,
/// disarmed after the switch goes off, and its mode named.
fn reports_its_own_arming(firmware: Firmware, dir: &Workdir) -> (Runtime, Arc<InputHub>) {
    let params = Airframe::Racer.params();
    let fc = firmware.launch(&params, dir);
    let hub = Arc::new(InputHub::default());
    let stand = Vec3::Y * params.stance();
    let rt = Runtime::start(Sim::with_fc(params.clone(), fc), hub.clone(), stand, 0.0);
    wait_for_status("disarmed, in acro", Duration::from_secs(60), &rt, |s| {
        s.armed == Some(false) && s.mode == "ACRO"
    });
    arm(&rt, &hub, params.rotors());
    wait_for_status("armed", Duration::from_secs(3), &rt, |s| s.armed == Some(true));
    hub.set_arm_switch(false);
    // PX4's kill switch disarms it in five seconds.
    wait_for_status("disarmed", Duration::from_secs(10), &rt, |s| s.armed == Some(false));
    (rt, hub)
}

#[test]
#[ignore = "needs scripts/build-ardupilot.sh"]
fn ardupilot_reports_its_own_arming() {
    let _one = exclusive();
    reports_its_own_arming(Firmware::ArduPilot, &Workdir::new("arming"));
}

/// PX4 as above, then flying a mission given over MAVLink with the pilot's
/// switch off: armed, says PX4, and flying it.
#[test]
#[ignore = "needs scripts/build-px4.sh"]
fn px4_reports_its_own_arming() {
    use polot_runtime::mavlink::{self, crc_extra, next_frame};
    let _one = exclusive();
    let dir = Workdir::new("arming");
    let (rt, hub) = reports_its_own_arming(Firmware::Px4, &dir);

    // Only watching, the switch off; the kill switch let go after 7 s. What
    // PX4 said while it was held is not taken for a refusal.
    rt.set_mode(FlightMode::ViewOnly);
    hub.set_arm_switch(false);
    wait_for_status("hold", Duration::from_secs(5), &rt, |s| s.mode == "HOLD");
    sleep(Duration::from_secs(9));
    assert_eq!(rt.fc_status().message, "", "the kill switch's doing");

    // A ground station on PX4's offboard link.
    let gcs = UdpSocket::bind("127.0.0.1:14540").expect("UDP 14540");
    gcs.set_read_timeout(Some(Duration::from_millis(200))).unwrap();
    let mut sequence = 0u8;
    let mut send = |to: SocketAddr, id: u32, payload: &[u8]| {
        let frame = mavlink::frame(255, 190, sequence, id, crc_extra(id), payload);
        sequence = sequence.wrapping_add(1);
        gcs.send_to(&frame, to).unwrap();
    };
    let mut buf = [0u8; 2048];
    // The next of these messages from PX4: where from, which, its payload.
    let mut receive = |want: &[u32]| -> Option<(SocketAddr, u32, Vec<u8>)> {
        let give_up = Instant::now() + Duration::from_secs(5);
        while Instant::now() < give_up {
            let Ok((n, from)) = gcs.recv_from(&mut buf) else { continue };
            let mut at = 0;
            while let Some((f, next)) = next_frame(&buf[..n], at) {
                if f.component == 1 && want.contains(&f.id) {
                    return Some((from, f.id, f.payload.to_vec()));
                }
                at = next;
            }
        }
        None
    };
    let (px4, ..) = receive(&[mavlink::HEARTBEAT]).expect("PX4's heartbeat on 14540");
    // COMMAND_LONG to PX4's autopilot.
    let command = |command: u16, params: [f32; 7]| {
        let mut p = Vec::new();
        for v in params {
            p.extend_from_slice(&v.to_le_bytes());
        }
        p.extend_from_slice(&command.to_le_bytes());
        p.extend_from_slice(&[1, 1, 0]);
        p
    };
    let (set_mission_mode, arm) = (
        command(176, [1.0, 4.0, 4.0, 0.0, 0.0, 0.0, 0.0]),
        command(400, [1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]),
    );

    // Told to fly a mission it does not have, it refuses, and says why.
    send(px4, mavlink::COMMAND_LONG, &set_mission_mode);
    sleep(Duration::from_millis(500));
    send(px4, mavlink::COMMAND_LONG, &arm);
    let s = wait_for_status("a refusal", Duration::from_secs(5), &rt, |s| s.message.starts_with("Arming denied"));
    assert_eq!(s.armed, Some(false));

    // Take off to 5 m where it stands, then fly 15 m north.
    let (latitude, longitude, _) = polot_runtime::frames::geodetic(rt.snapshot().state.position);
    let north = latitude + 15.0 / 111_320.0;
    let items = [(22u16, latitude, 5.0f32), (16, north, 5.0)];
    send(px4, mavlink::MISSION_COUNT, &[items.len() as u8, 0, 1, 1, 0]);
    loop {
        let (_, id, p) = receive(&[mavlink::MISSION_REQUEST_INT, mavlink::MISSION_REQUEST, mavlink::MISSION_ACK])
            .expect("PX4 asks for the mission");
        if id == mavlink::MISSION_ACK {
            assert_eq!(p.get(2).copied().unwrap_or(0), 0, "mission refused");
            break;
        }
        let seq = u16::from_le_bytes([p[0], p.get(1).copied().unwrap_or(0)]);
        let (command, lat, alt) = items[seq as usize];
        let mut item = Vec::new();
        for param in [0.0f32, 0.0, 0.0, f32::NAN] {
            item.extend_from_slice(&param.to_le_bytes());
        }
        item.extend_from_slice(&((lat * 1e7).round() as i32).to_le_bytes());
        item.extend_from_slice(&((longitude * 1e7).round() as i32).to_le_bytes());
        item.extend_from_slice(&alt.to_le_bytes());
        item.extend_from_slice(&seq.to_le_bytes());
        item.extend_from_slice(&command.to_le_bytes());
        // PX4, its autopilot, heights over home, not current, go on, a mission.
        item.extend_from_slice(&[1, 1, 3, 0, 1, 0]);
        send(px4, mavlink::MISSION_ITEM_INT, &item);
    }
    // Auto, mission; then arm.
    send(px4, mavlink::COMMAND_LONG, &set_mission_mode);
    wait_for_status("mission mode", Duration::from_secs(5), &rt, |s| s.mode == "MISSION");
    send(px4, mavlink::COMMAND_LONG, &arm);
    let s = wait_for_status("armed by the ground station", Duration::from_secs(5), &rt, |s| s.armed == Some(true));
    assert_eq!(s.mode, "MISSION");
    assert_eq!(s.message, "", "the refusal is past");
    let up = wait_for("flying the mission", Duration::from_secs(20), &rt, |s| s.state.position.y > 3.0);
    assert!(!up.armed && !up.input.arm_switch, "the pilot's switch is off");
    assert_eq!(rt.fc_status().armed, Some(true));

    // The waypoint it flies to is heard (for the flight director): the one
    // 15 m north, 5 m up, item 1 of the mission.
    let start = polot_runtime::frames::from_geodetic(latitude, longitude, polot_runtime::frames::HOME_ALTITUDE);
    let north_wp = start + Vec3::new(0.0, 5.0, -15.0);
    let s = wait_for_status("the waypoint north", Duration::from_secs(30), &rt, |s| {
        // The number comes in its own message, which can trail the
        // position by a moment.
        s.waypoint.is_some_and(|w| w.position.distance(north_wp) < 1.0 && w.seq == Some(1))
    });
    assert_eq!(s.waypoint.unwrap().seq, Some(1));
}

/// How a hold under the roof went.
#[derive(Debug)]
struct RoofHold {
    /// Furthest the craft went from where it stopped, and where it was at
    /// the end, m across.
    worst: f32,
    last: f32,
    /// PX4's modes over the hold, and whether its estimate kept a position
    /// across (relative, `ESTIMATOR_STATUS`) all through it.
    modes: Vec<String>,
    kept_position: bool,
}

/// PX4's autonomy setup with the realistic GPS and a wind of 2 m/s from
/// the west: up 4 m in position mode, north under a roof 10 m up (from 30
/// to 90 m north, where the GPS fix goes) to 60 m, sticks centred, and held
/// there for `HOLD` seconds. `flow`: with the optical flow sensor fused, or
/// with EKF2 told not to (`EKF2_OF_CTRL=0`).
fn px4_holds_under_a_roof(flow: bool) -> RoofHold {
    use polot_core::glam::Quat;
    use polot_core::{Gps, GpsFix, GpsMode, World};
    const HOLD: f32 = 30.0;
    let params = Airframe::Hexa.params();
    let dir = Workdir::new(if flow { "flow-roof" } else { "noflow-roof" });
    if flow {
        std::env::remove_var("POLOT_PX4_SET");
    } else {
        std::env::set_var("POLOT_PX4_SET", "EKF2_OF_CTRL=0");
    }
    let fc = Px4Sitl::launch(&Px4Config {
        build: third_party().join("px4/build/px4_sitl_default"),
        workdir: dir.0.clone(),
        params: params.clone(),
        setup: Px4Setup::Autonomy,
    })
    .expect("launch PX4");
    std::env::remove_var("POLOT_PX4_SET");
    let mut world = World::flat_ground();
    world.add_box(Vec3::new(0.0, 10.0, -60.0), Quat::IDENTITY, Vec3::new(100.0, 0.5, 60.0));
    let mut sim = Sim::with_fc(params.clone(), Box::new(fc));
    sim.world = Arc::new(world);
    sim.gps = Gps::new(GpsMode::Realistic);
    sim.wind = Vec3::new(2.0, 0.0, 0.0);
    // (A steady wind, as this was tried with: the gusts are their own matter.)
    sim.gusts = false;
    let hub = Arc::new(InputHub::default());
    let rt = Runtime::start(sim, hub.clone(), Vec3::Y * params.stance(), 0.0);
    // The autonomy setup's first mode-switch position: position mode.
    rt.set_mode(FlightMode::Acro);
    println!("--- {} autonomy, realistic GPS, optical flow {}", rt.fc_name(), if flow { "fused" } else { "not fused" });

    // ESTIMATOR_STATUS on PX4's offboard link: a position across, relative
    // (8) or absolute (16).
    let link = UdpSocket::bind("127.0.0.1:14540").expect("UDP 14540");
    link.set_nonblocking(true).unwrap();
    let mut buf = [0u8; 65536];
    let mut messages = Vec::new();
    let mut flags = 0u16;
    let mut listen = |flags: &mut u16| {
        while let Ok(n) = link.recv(&mut buf) {
            messages.clear();
            mavlink_messages(&buf[..n], &mut messages);
            for (id, p) in &messages {
                if *id == 230 {
                    *flags = u16::from_le_bytes([p[40], p[41]]);
                }
            }
        }
    };
    let start = Instant::now();
    while flags & 16 == 0 {
        listen(&mut flags);
        assert!(start.elapsed() < Duration::from_secs(90), "never had a position");
        sleep(Duration::from_millis(50));
    }
    println!("a position after {:.1?}", start.elapsed());
    hub.set_sticks(0.0, 0.0, 0.0, 0.0);
    arm(&rt, &hub, params.rotors());
    hub.set_sticks(0.8, 0.0, 0.0, 0.0);
    wait_for("up 4 m", Duration::from_secs(15), &rt, |s| s.state.position.y > 4.0);
    hub.set_sticks(0.5, 0.0, 0.35, 0.0);
    let s = wait_for("60 m north, under the roof", Duration::from_secs(60), &rt, |s| s.state.position.z < -60.0);
    listen(&mut flags);
    println!("  on the way: GPS {:?}, PX4 {:?}, flags {flags:#06x}", s.gps.fix, rt.fc_status().mode);
    hub.set_sticks(0.5, 0.0, 0.0, 0.0);
    sleep(Duration::from_secs(3));

    let s = rt.snapshot();
    assert_eq!(s.gps.fix, GpsFix::None, "the fix should be gone under the roof");
    let here = s.state.position;
    let across = |p: Vec3| Vec3::new(p.x - here.x, 0.0, p.z - here.z).length();
    let mut hold = RoofHold { worst: 0.0, last: 0.0, modes: Vec::new(), kept_position: true };
    let began = Instant::now();
    let mut said = Instant::now();
    while began.elapsed().as_secs_f32() < HOLD {
        listen(&mut flags);
        let s = rt.snapshot();
        let off = across(s.state.position);
        hold.worst = hold.worst.max(off);
        hold.last = off;
        hold.kept_position &= flags & 8 != 0;
        let mode = rt.fc_status().mode;
        if hold.modes.last() != Some(&mode) {
            hold.modes.push(mode.clone());
        }
        if said.elapsed() > Duration::from_secs(5) {
            said = Instant::now();
            let f = s.flow.unwrap_or_default();
            println!(
                "  {:4.1} s: {off:5.2} m off, {:4.2} m up, {mode}, estimator flags {flags:#06x}, GPS {:?}, flow quality {}",
                began.elapsed().as_secs_f32(),
                s.state.position.y,
                s.gps.fix,
                f.quality,
            );
        }
        if s.state.position.y < 0.5 || off > 40.0 {
            println!("  gave up: {off:.1} m off, {:.1} m up", s.state.position.y);
            break;
        }
        sleep(Duration::from_millis(20));
    }
    hub.set_arm_switch(false);
    println!("held: {hold:?}, loop {:?}", rt.snapshot().stats);
    hold
}

/// GPS-denied flight on the optical flow sensor: PX4 holds its place under
/// a roof, where the GPS fix is lost, in position mode, with the flow fused
/// and without. Prints the drift of each.
#[test]
#[ignore = "needs scripts/build-px4.sh"]
fn px4_holds_its_place_on_optical_flow_without_gps() {
    let _one = exclusive();
    let with = px4_holds_under_a_roof(true);
    let without = px4_holds_under_a_roof(false);
    println!(
        "drift over the hold under the roof: with optical flow {:.2} m at most, {:.2} m at the end, modes {:?}; \
         without {:.2} m at most, {:.2} m at the end, modes {:?}",
        with.worst, with.last, with.modes, without.worst, without.last, without.modes,
    );
    assert!(with.kept_position && with.modes == ["POSITION"], "with flow: {with:?}");
    assert!(with.worst < 2.0, "with flow it drifted {:.2} m", with.worst);
    assert!(without.worst > 2.0 * with.worst, "without flow it drifted only {:.2} m", without.worst);
}
