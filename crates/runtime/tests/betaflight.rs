//! Closed-loop flight with real Betaflight firmware, both as a separate SITL
//! process and loaded in-process. Needs `scripts/build-betaflight.sh` to have
//! been run, so these are opt-in:
//! `cargo test -p polot-runtime --test betaflight -- --ignored --nocapture`

use std::io::{Read, Write};
use std::net::TcpStream;
use std::path::PathBuf;
use std::sync::{Arc, Mutex, MutexGuard};
use std::thread::sleep;
use std::time::{Duration, Instant};

use polot_core::glam::{Quat, Vec3};
use polot_core::{Airframe, PerRotor, Controls, DroneParams, FcInput, FlightController, GpsReading, Reading, Sim, State};
use polot_runtime::{
    BetaflightConfig, BetaflightInProcess, BetaflightInProcessConfig, BetaflightSitl, InputHub,
    Runtime, Snapshot,
};

/// Both variants use the firmware's fixed TCP/UDP ports: one at a time.
static ONE_AT_A_TIME: Mutex<()> = Mutex::new(());

fn exclusive() -> MutexGuard<'static, ()> {
    ONE_AT_A_TIME.lock().unwrap_or_else(|e| e.into_inner())
}

fn build_dir() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../third_party/build")
}

struct Workdir(PathBuf);

impl Workdir {
    fn new(tag: &str) -> Self {
        Self(std::env::temp_dir().join(format!("polot-bf-{tag}-{}", std::process::id())))
    }
}

impl Drop for Workdir {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

fn sitl(dir: &Workdir) -> Box<dyn FlightController> {
    let config = BetaflightConfig {
        binary: build_dir().join("betaflight_SITL.elf"),
        workdir: dir.0.clone(),
    };
    Box::new(BetaflightSitl::launch(&config).expect("launch SITL"))
}

fn in_process(dir: &Workdir) -> Box<dyn FlightController> {
    Box::new(
        BetaflightInProcess::launch(BetaflightInProcessConfig {
            library: build_dir().join("libbetaflight_inprocess.so"),
            sitl_binary: build_dir().join("betaflight_SITL.elf"),
            workdir: dir.0.clone(),
        })
        .expect("load in-process Betaflight"),
    )
}

fn wait_for(
    what: &str,
    timeout: Duration,
    rt: &Runtime,
    ok: impl Fn(&Snapshot) -> bool,
) -> Snapshot {
    let start = Instant::now();
    loop {
        let s = rt.snapshot();
        if ok(&s) {
            println!("{what}: after {:.2?}", start.elapsed());
            return s;
        }
        assert!(
            start.elapsed() < timeout,
            "timed out waiting for: {what}\n{s:#?}"
        );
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

/// Arm, take off, and check every stick turns the quad the right way.
fn fly(fc: Box<dyn FlightController>) {
    fly_airframe(fc, DroneParams::default());
}

/// The same with another of the quads Betaflight flies, on its stock tune.
fn fly_airframe(fc: Box<dyn FlightController>, params: DroneParams) {
    let hub = Arc::new(InputHub::default());
    let rt = Runtime::start(
        Sim::with_fc(params, fc),
        hub.clone(),
        Vec3::ZERO,
        0.0,
    );
    println!("--- {}", rt.fc_name());

    // The firmware refuses to arm while it boots and calibrates its gyro.
    // Like a pilot, cycle the switch until the motors start idling.
    let start = Instant::now();
    loop {
        hub.set_arm_switch(true);
        sleep(Duration::from_millis(700));
        if rt.snapshot().motor_commands[..4].iter().all(|&m| m > 0.0) {
            break;
        }
        assert!(start.elapsed() < Duration::from_secs(40), "never armed: {:?}", rt.fc_status());
        hub.set_arm_switch(false);
        sleep(Duration::from_millis(300));
    }
    println!("armed after {:.1?}", start.elapsed());

    hub.set_sticks(0.5, 0.0, 0.0, 0.0);
    let s = wait_for("climb to 5 m", Duration::from_secs(5), &rt, |s| {
        s.state.position.y > 5.0
    });
    let up = s.state.rotation * Vec3::Y;
    assert!(up.y > 0.97, "tipped over during takeoff: up = {up}");

    // Our body axes: +X nose-up, +Y nose-left, +Z roll-left.
    hub.set_sticks(0.4, 0.5, 0.0, 0.0);
    sleep(Duration::from_millis(250));
    let w = mean_rates(&rt);
    println!("roll right 50%: {w}");
    assert!(
        w.z < -0.5 && w.x.abs() < 0.3 && w.y.abs() < 0.3,
        "roll: {w}"
    );

    hub.set_sticks(0.4, 0.0, 0.5, 0.0);
    sleep(Duration::from_millis(250));
    let w = mean_rates(&rt);
    println!("pitch forward 50%: {w}");
    assert!(
        w.x < -0.5 && w.y.abs() < 0.3 && w.z.abs() < 0.3,
        "pitch: {w}"
    );

    hub.set_sticks(0.4, 0.0, 0.0, 0.5);
    sleep(Duration::from_millis(400));
    let w = mean_rates(&rt);
    println!("yaw right 50%: {w}");
    assert!(w.y < -0.5 && w.x.abs() < 0.3 && w.z.abs() < 0.3, "yaw: {w}");

    hub.set_sticks(0.3, 0.0, 0.0, 0.0);
    sleep(Duration::from_millis(400));
    let w = mean_rates(&rt);
    println!("sticks centred: {w}");
    assert!(w.length() < 0.1, "not holding still: {w}");

    sleep(Duration::from_millis(700));
    let s = rt.snapshot();
    println!("loop: {:?}", s.stats);
    assert!(
        s.stats.rate_hz > 990.0,
        "sim loop slowed down: {:?}",
        s.stats
    );
    if let Some(link) = s.stats.fc_link {
        assert!(
            link.missed * 20 < link.steps,
            "firmware misses too many steps: {link:?}"
        );
    }

    hub.set_arm_switch(false);
    wait_for("motors stop", Duration::from_secs(1), &rt, |s| {
        s.motor_commands[..4] == [0.0; 4]
    });
}

/// Ask the firmware for its attitude estimate over MSP: (roll, pitch) in
/// degrees, roll right and pitch nose-down positive.
fn msp_attitude() -> (f32, f32) {
    const MSP_ATTITUDE: u8 = 108;
    let mut tcp = TcpStream::connect("127.0.0.1:5761").expect("connect MSP");
    tcp.set_read_timeout(Some(Duration::from_secs(2))).unwrap();
    // MSP v1 request with no payload; the checksum is length ^ command.
    tcp.write_all(&[b'$', b'M', b'<', 0, MSP_ATTITUDE, MSP_ATTITUDE])
        .unwrap();
    let mut reply = [0u8; 5 + 6 + 1];
    tcp.read_exact(&mut reply).expect("MSP reply");
    assert_eq!(&reply[..5], &[b'$', b'M', b'>', 6, MSP_ATTITUDE]);
    let field = |i: usize| i16::from_le_bytes([reply[5 + i], reply[6 + i]]) as f32 / 10.0;
    (field(0), field(2))
}

/// Ask the firmware over MSP (v1, no payload) and return the reply's payload.
fn msp(command: u8) -> Vec<u8> {
    let mut tcp = TcpStream::connect("127.0.0.1:5761").expect("connect MSP");
    tcp.set_read_timeout(Some(Duration::from_secs(2))).unwrap();
    tcp.write_all(&[b'$', b'M', b'<', 0, command, command]).unwrap();
    let mut head = [0u8; 5];
    tcp.read_exact(&mut head).expect("MSP reply");
    assert_eq!((&head[..3], head[4]), (&b"$M>"[..], command));
    let mut payload = vec![0u8; head[3] as usize + 1];
    tcp.read_exact(&mut payload).unwrap();
    payload.pop();
    payload
}

/// Step the firmware in real time for `seconds`, then ask it over MSP while
/// still stepping (the in-process one only answers while stepped).
fn hold_and_ask(fc: &mut dyn FlightController, state: &State, seconds: f32, command: u8) -> Vec<u8> {
    let mut next = Instant::now();
    for _ in 0..(seconds * 1000.0) as u32 {
        step(fc, state, &Controls::default());
        next += Duration::from_millis(1);
        sleep(next.saturating_duration_since(Instant::now()));
    }
    let asker = std::thread::spawn(move || msp(command));
    while !asker.is_finished() {
        step(fc, state, &Controls::default());
        sleep(Duration::from_millis(1));
    }
    asker.join().unwrap()
}

/// The sim's GPS and barometer reach Betaflight's virtual ones: a 3D fix at
/// the place of the map the craft is at, and the barometer's height
/// following the craft's.
fn gps_and_barometer_arrive(mut fc: Box<dyn FlightController>) {
    const MSP_RAW_GPS: u8 = 106;
    const MSP_ALTITUDE: u8 = 109;
    let mut state = held_at(Quat::IDENTITY);
    state.position = Vec3::new(120.0, 10.0, -250.0);
    let gps = hold_and_ask(fc.as_mut(), &state, 4.0, MSP_RAW_GPS);
    let (fix, sats) = (gps[0], gps[1]);
    let lat = i32::from_le_bytes(gps[2..6].try_into().unwrap()) as f64 * 1e-7;
    let lon = i32::from_le_bytes(gps[6..10].try_into().unwrap()) as f64 * 1e-7;
    let (want_lat, want_lon, _) = polot_runtime::frames::geodetic(state.position);
    // Metres apart, north and east.
    let north = (lat - want_lat).to_radians() * 6_378_137.0;
    let east = (lon - want_lon).to_radians() * 6_378_137.0 * want_lat.to_radians().cos();
    println!("{}: GPS fix {fix}, {sats} satellites, {north:.2} m north and {east:.2} m east of the craft", fc.name());
    assert!(fix > 0 && sats >= 5, "no GPS fix");
    assert!(north.abs() < 1.0 && east.abs() < 1.0, "GPS in the wrong place");

    let altitude = |reply: Vec<u8>| i32::from_le_bytes(reply[0..4].try_into().unwrap()) as f32 / 100.0;
    let low = altitude(hold_and_ask(fc.as_mut(), &state, 1.0, MSP_ALTITUDE));
    state.position.y += 20.0;
    let high = altitude(hold_and_ask(fc.as_mut(), &state, 6.0, MSP_ALTITUDE));
    println!("{}: altitude {low:.2} m, then 20 m higher {high:.2} m", fc.name());
    assert!((high - low - 20.0).abs() < 2.0, "the barometer did not follow");
}

fn held_at(rotation: Quat) -> State {
    State {
        position: Vec3::new(0.0, 10.0, 0.0),
        rotation,
        // Held still: the accelerometer feels only the support force.
        accel_body: rotation.inverse() * (Vec3::Y * 9.81),
        ..State::default()
    }
}

fn step(fc: &mut dyn FlightController, state: &State, controls: &Controls) -> PerRotor {
    let imu = Reading {
        gyro: state.angular_velocity,
        accel: state.accel_body,
    };
    fc.step(&FcInput {
        controls,
        imu,
        noise: polot_core::SensorNoise::default(),
        vibration_reference: 3400.0,
        state,
        on_ground: false,
        level: false,
        airspeed: 0.0,
        time: 0.0,
        dt: Sim::DT,
        range: None,
        flow: None,
        gps: GpsReading::ideal(state),
    })
    .motors
}

/// Hold the quad still at a known tilt and check the firmware's own attitude
/// estimate agrees. This pins down the accelerometer axis mapping, which
/// acro flight never exercises but self-levelling modes depend on.
fn attitude_estimate_matches(mut fc: Box<dyn FlightController>) {
    // (rotation, expected roll, expected pitch)
    let cases = [
        (Quat::from_rotation_z(-20f32.to_radians()), 20.0, 0.0), // right side down
        (Quat::from_rotation_x(20f32.to_radians()), 0.0, -20.0), // nose up
    ];
    for (rotation, roll, pitch) in cases {
        let state = held_at(rotation);
        let mut next = Instant::now();
        for _ in 0..4000 {
            step(fc.as_mut(), &state, &Controls::default());
            // Real time, so the firmware's TCP thread can serve MSP below.
            next += Duration::from_millis(1);
            sleep(next.saturating_duration_since(Instant::now()));
        }
        // The in-process firmware only answers while it is being stepped.
        let asker = std::thread::spawn(msp_attitude);
        while !asker.is_finished() {
            step(fc.as_mut(), &state, &Controls::default());
            sleep(Duration::from_millis(1));
        }
        let (got_roll, got_pitch) = asker.join().unwrap();
        println!("{}: held at roll {roll}, pitch {pitch}: firmware says roll {got_roll}, pitch {got_pitch}", fc.name());
        assert!((got_roll - roll).abs() < 2.0 && (got_pitch - pitch).abs() < 2.0);
    }
}

/// Betaflight's outputs a few steps late, as from a board on USB.
struct Late(Box<dyn FlightController>, std::collections::VecDeque<polot_core::Outputs>, usize);

impl FlightController for Late {
    fn step(&mut self, input: &FcInput) -> polot_core::Outputs {
        self.1.push_back(self.0.step(input));
        if self.1.len() > self.2 { self.1.pop_front().unwrap() } else { polot_core::Outputs::OFF }
    }
    fn reset(&mut self) {
        self.0.reset();
    }
    fn name(&self) -> &str {
        self.0.name()
    }
}

/// Climbing steadily with its orders 2 ms late, none of the smallest shakes (the
/// 65 mm whoop did, by 36 deg/s, while its motors were too quick).
fn shakes_no_whoop_late() {
    let _guard = exclusive();
    for (airframe, throttle) in [(Airframe::Whoop, 0.62), (Airframe::Air75, 0.45), (Airframe::Kayoumini, 0.27)] {
        let dir = Workdir::new("inproc-late");
        let mut sim = Sim::with_fc(airframe.params(), Box::new(Late(in_process(&dir), Default::default(), 2)));
        sim.reset(Vec3::ZERO, 0.0);
        let (mut slow, mut shake, mut n) = (Vec3::ZERO, 0.0, 0);
        for i in 0..14_000u32 {
            let t = i as f32 * Sim::DT;
            sim.step(&Controls {
                armed: t > 8.0,
                throttle: if t > 9.0 { throttle } else { 0.0 },
                ..Controls::default()
            });
            let w = sim.state.angular_velocity;
            slow += (w - slow) * (Sim::DT * 60.0);
            if t > 11.0 {
                shake += (w - slow).length_squared();
                n += 1;
            }
        }
        let shake = (shake / n as f32).sqrt().to_degrees();
        println!("{airframe:?}: shakes {shake:.2} deg/s, {:.1} m up", sim.state.position.y);
        assert!(sim.state.position.y > 1.0, "{airframe:?} never flew");
        assert!(shake < 3.0, "{airframe:?} shakes: {shake} deg/s");
    }
}

#[test]
#[ignore = "needs scripts/build-betaflight.sh"]
fn sitl_flies_the_quad() {
    let _guard = exclusive();
    let dir = Workdir::new("sitl-fly");
    fly(sitl(&dir));
}

#[test]
#[ignore = "needs scripts/build-betaflight.sh"]
fn sitl_attitude_estimate_matches() {
    let _guard = exclusive();
    let dir = Workdir::new("sitl-att");
    attitude_estimate_matches(sitl(&dir));
}

#[test]
#[ignore = "needs scripts/build-betaflight.sh"]
fn in_process_flies_the_quad() {
    let _guard = exclusive();
    let dir = Workdir::new("inproc-fly");
    fly(in_process(&dir));
}

#[test]
#[ignore = "needs scripts/build-betaflight.sh"]
fn in_process_flies_the_3_inch() {
    let _guard = exclusive();
    let dir = Workdir::new("inproc-three");
    fly_airframe(in_process(&dir), Airframe::Three.params());
}

#[test]
#[ignore = "needs scripts/build-betaflight.sh"]
fn in_process_flies_the_air75() {
    let _guard = exclusive();
    let dir = Workdir::new("inproc-air75");
    fly_airframe(in_process(&dir), Airframe::Air75.params());
}

#[test]
#[ignore = "needs scripts/build-betaflight.sh"]
fn in_process_flies_the_kayoumini() {
    let _guard = exclusive();
    let dir = Workdir::new("inproc-kayoumini");
    fly_airframe(in_process(&dir), Airframe::Kayoumini.params());
}

#[test]
#[ignore = "needs scripts/build-betaflight.sh"]
fn in_process_does_not_shake_the_whoops_a_little_late() {
    shakes_no_whoop_late();
}

#[test]
#[ignore = "needs scripts/build-betaflight.sh"]
fn in_process_flies_the_7_inch() {
    let _guard = exclusive();
    let dir = Workdir::new("inproc-longrange");
    fly_airframe(in_process(&dir), Airframe::LongRange.params());
}

#[test]
#[ignore = "needs scripts/build-betaflight.sh"]
fn in_process_attitude_estimate_matches() {
    let _guard = exclusive();
    let dir = Workdir::new("inproc-att");
    attitude_estimate_matches(in_process(&dir));
}

/// Saving settings in Betaflight Configurator reboots the firmware. In-process
/// that must restart the firmware, not take the host down with it.
#[test]
#[ignore = "needs scripts/build-betaflight.sh"]
fn in_process_survives_reboot() {
    const MSP_REBOOT: u8 = 68;
    let _guard = exclusive();
    let dir = Workdir::new("inproc-reboot");
    let mut fc = in_process(&dir);
    let state = held_at(Quat::IDENTITY);
    let run = |fc: &mut dyn FlightController, ms: u32| {
        for _ in 0..ms {
            step(fc, &state, &Controls::default());
            sleep(Duration::from_millis(1));
        }
    };

    run(fc.as_mut(), 500);
    let mut tcp = TcpStream::connect("127.0.0.1:5761").expect("connect MSP");
    tcp.write_all(&[b'$', b'M', b'<', 0, MSP_REBOOT, MSP_REBOOT])
        .unwrap();
    run(fc.as_mut(), 1500);
    drop(tcp);

    // A fresh firmware is listening again and answers.
    let asker = std::thread::spawn(msp_attitude);
    while !asker.is_finished() {
        run(fc.as_mut(), 1);
    }
    let (roll, pitch) = asker.join().unwrap();
    println!("after reboot the firmware answers: roll {roll}, pitch {pitch}");
}

/// With its clock under our control the firmware must be a pure function of
/// its inputs: two boots fed the same flight produce bit-identical motors.
/// Also reports what one firmware step costs.
#[test]
#[ignore = "needs scripts/build-betaflight.sh"]
fn in_process_is_deterministic() {
    let _guard = exclusive();
    let dir = Workdir::new("inproc-det");

    let run = || {
        let mut sim = Sim::with_fc(DroneParams::default(), in_process(&dir));
        sim.reset(Vec3::ZERO, 0.0);
        let mut trace = Vec::new();
        let started = Instant::now();
        // 12 simulated seconds, as fast as it will go: boot, arm, fly a pattern.
        for i in 0..12_000u32 {
            let t = i as f32 * Sim::DT;
            let controls = Controls {
                armed: t > 8.0,
                throttle: if t > 9.0 { 0.45 } else { 0.0 },
                roll: if t > 10.0 { (t * 7.0).sin() * 0.4 } else { 0.0 },
                pitch: if t > 10.0 { (t * 5.0).cos() * 0.3 } else { 0.0 },
                yaw: if t > 10.5 { 0.3 } else { 0.0 },
                ..Controls::default()
            };
            sim.step(&controls);
            trace.push(sim.motor_commands);
        }
        (trace, started.elapsed() / 12_000, sim.state.position)
    };

    let (first, per_step, end) = run();
    let (second, _, _) = run();
    println!("one sim step with in-process Betaflight: {per_step:?}; flight ended at {end}");
    assert!(
        first.iter().any(|m| m.iter().any(|&v| v > 0.05)),
        "never flew"
    );
    assert!(first == second, "two identical runs diverged");
}

#[test]
#[ignore = "needs scripts/build-betaflight.sh"]
fn sitl_gets_gps_and_barometer() {
    let _one = exclusive();
    let dir = Workdir::new("sitl-gps");
    gps_and_barometer_arrive(sitl(&dir));
}

#[test]
#[ignore = "needs scripts/build-betaflight.sh"]
fn in_process_gets_gps_and_barometer() {
    let _one = exclusive();
    let dir = Workdir::new("inproc-gps");
    gps_and_barometer_arrive(in_process(&dir));
}
