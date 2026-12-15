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
}
