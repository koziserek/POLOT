//! Closed-loop flight with real ArduPilot and PX4 firmware, each running as
//! its SITL build in a child process. They need `scripts/build-ardupilot.sh`
//! and `scripts/build-px4.sh` to have been run, so these are opt-in:
//! `cargo test -p dronesim-runtime --test autopilots -- --ignored --nocapture`

use std::path::PathBuf;
use std::sync::{Arc, Mutex, MutexGuard};
use std::thread::sleep;
use std::time::{Duration, Instant};

use dronesim_core::glam::Vec3;
use dronesim_core::{Airframe, DroneParams, FlightController, Sim, MAX_ROTORS};
use dronesim_runtime::{ArduPilotConfig, ArduPilotSitl, InputHub, Px4Config, Px4Sitl, Runtime, Snapshot};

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
        Self(std::env::temp_dir().join(format!("dronesim-{tag}-{}", std::process::id())))
    }
}

impl Drop for Workdir {
    fn drop(&mut self) {
        if std::env::var_os("DRONESIM_KEEP_WORKDIR").is_none() {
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
    ardupilot_flies_the_heavy_quad: ArduPilot, Heavy;
    ardupilot_flies_the_hexa: ArduPilot, Hexa;
    ardupilot_flies_the_x8: ArduPilot, X8;
    ardupilot_flies_the_x12: ArduPilot, X12;
    px4_flies_the_racer: Px4, Racer;
    px4_flies_the_heavy_quad: Px4, Heavy;
    px4_flies_the_hexa: Px4, Hexa;
    px4_flies_the_x8: Px4, X8;
    px4_flies_the_x12: Px4, X12;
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
