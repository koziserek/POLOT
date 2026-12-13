//! Closed-loop flight with real ArduPilot and PX4 firmware, each running as
//! its SITL build in a child process. They need `scripts/build-ardupilot.sh`
//! and `scripts/build-px4.sh` to have been run, so these are opt-in:
//! `cargo test -p dronesim-runtime --test autopilots -- --ignored --nocapture`

use std::path::PathBuf;
use std::sync::{Arc, Mutex, MutexGuard};
use std::thread::sleep;
use std::time::{Duration, Instant};

use dronesim_core::glam::Vec3;
use dronesim_core::{DroneParams, FlightController, Sim};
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

/// Arm, take off, and check every stick turns the quad the right way.
fn fly(fc: Box<dyn FlightController>, boot: Duration) {
    let hub = Arc::new(InputHub::default());
    let rt = Runtime::start(Sim::with_fc(DroneParams::default(), fc), hub.clone(), Vec3::ZERO, 0.0);
    println!("--- {}", rt.fc_name());

    // The firmware refuses to arm while it boots and its estimator settles.
    // Like a pilot, cycle the switch until the motors start idling.
    let start = Instant::now();
    loop {
        hub.set_arm_switch(true);
        sleep(Duration::from_millis(3500));
        if rt.snapshot().motor_commands.iter().all(|&m| m > 0.0) {
            break;
        }
        println!("  not armed yet: motors {:?}", rt.snapshot().motor_commands);
        assert!(start.elapsed() < boot, "never armed");
        hub.set_arm_switch(false);
        sleep(Duration::from_millis(500));
    }
    println!("armed after {:.1?}, idling at {:?}", start.elapsed(), rt.snapshot().motor_commands);

    hub.set_sticks(0.6, 0.0, 0.0, 0.0);
    let s = wait_for("climb to 5 m", Duration::from_secs(8), &rt, |s| s.state.position.y > 5.0);
    let up = s.state.rotation * Vec3::Y;
    assert!(up.y > 0.97, "tipped over during takeoff: up = {up}");

    // Our body axes: +X nose-up, +Y nose-left, +Z roll-left.
    hub.set_sticks(0.4, 0.5, 0.0, 0.0);
    sleep(Duration::from_millis(250));
    let w = mean_rates(&rt);
    println!("roll right 50%: {w}");
    assert!(w.z < -0.5 && off_axis(w.x, w.z) && off_axis(w.y, w.z), "roll: {w}");

    hub.set_sticks(0.4, 0.0, 0.5, 0.0);
    sleep(Duration::from_millis(250));
    let w = mean_rates(&rt);
    println!("pitch forward 50%: {w}");
    assert!(w.x < -0.5 && off_axis(w.y, w.x) && off_axis(w.z, w.x), "pitch: {w}");

    hub.set_sticks(0.4, 0.0, 0.0, 0.5);
    sleep(Duration::from_millis(400));
    let w = mean_rates(&rt);
    println!("yaw right 50%: {w}");
    assert!(w.y < -0.5 && off_axis(w.x, w.y) && off_axis(w.z, w.y), "yaw: {w}");

    hub.set_sticks(0.3, 0.0, 0.0, 0.0);
    sleep(Duration::from_millis(1000));
    let w = mean_rates(&rt);
    println!("sticks centred: {w}");
    assert!(w.length() < 0.15, "not holding still: {w}");

    sleep(Duration::from_millis(700));
    let s = rt.snapshot();
    println!("loop: {:?}", s.stats);
    assert!(s.stats.rate_hz > 990.0, "sim loop slowed down: {:?}", s.stats);

    hub.set_arm_switch(false);
    wait_for("motors stop", Duration::from_secs(3), &rt, |s| s.motor_commands == [0.0; 4]);
}

#[test]
#[ignore = "needs scripts/build-ardupilot.sh"]
fn ardupilot_flies() {
    let _one = exclusive();
    let dir = Workdir::new("ardupilot");
    let fc = ArduPilotSitl::launch(&ArduPilotConfig {
        binary: third_party().join("build/arducopter"),
        defaults: third_party().join("build/arducopter-defaults.parm"),
        workdir: dir.0.clone(),
    })
    .expect("launch ArduPilot");
    fly(Box::new(fc), Duration::from_secs(90));
}

#[test]
#[ignore = "needs scripts/build-px4.sh"]
fn px4_flies() {
    let _one = exclusive();
    let dir = Workdir::new("px4");
    let fc = Px4Sitl::launch(&Px4Config {
        build: third_party().join("px4/build/px4_sitl_default"),
        workdir: dir.0.clone(),
    })
    .expect("launch PX4");
    fly(Box::new(fc), Duration::from_secs(90));
}

/// Not a check: prints what the quad does on a gentle take-off, for tuning.
#[test]
#[ignore = "diagnostic"]
fn trace() {
    let _one = exclusive();
    let which = std::env::var("TRACE_FC").unwrap_or_else(|_| "ardupilot".into());
    let dir = Workdir::new("trace");
    let fc: Box<dyn FlightController> = if which == "px4" {
        Box::new(
            Px4Sitl::launch(&Px4Config {
                build: third_party().join("px4/build/px4_sitl_default"),
                workdir: dir.0.clone(),
            })
            .expect("launch PX4"),
        )
    } else {
        Box::new(
            ArduPilotSitl::launch(&ArduPilotConfig {
                binary: third_party().join("build/arducopter"),
                defaults: third_party().join("build/arducopter-defaults.parm"),
                workdir: dir.0.clone(),
            })
            .expect("launch ArduPilot"),
        )
    };
    let hub = Arc::new(InputHub::default());
    let rt = Runtime::start(Sim::with_fc(DroneParams::default(), fc), hub.clone(), Vec3::ZERO, 0.0);
    let start = Instant::now();
    loop {
        hub.set_arm_switch(true);
        sleep(Duration::from_millis(3500));
        if rt.snapshot().motor_commands.iter().all(|&m| m > 0.0) {
            break;
        }
        assert!(start.elapsed() < Duration::from_secs(90), "never armed");
        hub.set_arm_switch(false);
        sleep(Duration::from_millis(500));
    }
    let throttle: f32 = std::env::var("TRACE_THROTTLE").ok().and_then(|t| t.parse().ok()).unwrap_or(0.3);
    let stick: Vec<f32> = std::env::var("TRACE_STICK")
        .map(|t| t.split(',').map(|v| v.parse().unwrap()).collect())
        .unwrap_or_else(|_| vec![0.0, 0.0, 0.0]);
    for step in 0..30 {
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
        println!(
            "t {t:.1} alt {:6.2} up ({:5.2} {:5.2} {:5.2}) rates ({:6.2} {:6.2} {:6.2}) shake {shake:5.2} motors [{:.2} {:.2} {:.2} {:.2}]",
            s.state.position.y, up.x, up.y, up.z, mean.x, mean.y, mean.z,
            s.motor_commands[0], s.motor_commands[1], s.motor_commands[2], s.motor_commands[3],
        );
    }
}
