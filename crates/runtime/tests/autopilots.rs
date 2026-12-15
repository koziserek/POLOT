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
/// 14550) is the lidar's.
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
    while began.elapsed() < Duration::from_secs(6) {
        while let Ok((n, from)) = gcs.recv_from(&mut buf) {
            if beat.elapsed() > Duration::from_secs(1) {
                let _ = gcs.send_to(&heartbeat, from);
                beat = Instant::now();
            }
            messages.clear();
            mavlink_messages(&buf[..n], &mut messages);
            for (id, p) in &messages {
                seen.insert(*id);
                if *id == 253 {
                    println!("  ArduPilot says: {}", String::from_utf8_lossy(&p[1..51]).trim_end_matches('\0'));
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
    hub.set_arm_switch(false);
}
