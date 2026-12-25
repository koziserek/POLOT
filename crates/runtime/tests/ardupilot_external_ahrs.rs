//! Closed-loop flight with ArduPilot fed through its external AHRS port
//! (`ardupilot_hitl`): the way a real board would be flown in the loop, here
//! against the stock SITL build with its simulated sensors taken away. The
//! firmware keeps its own clock, so the sim runs in real time against it
//! (`Runtime` paces it by the wall clock, a thousand steps a second).
//!
//! They need `scripts/build-ardupilot.sh` to have been run, so these are
//! opt-in, and one at a time:
//! `cargo test -p polot-runtime --release --test ardupilot_external_ahrs -- --ignored --nocapture --test-threads=1`

use std::path::PathBuf;
use std::sync::{Arc, Mutex, MutexGuard};
use std::thread::sleep;
use std::time::{Duration, Instant};

use polot_core::glam::Vec3;
use polot_core::{Airframe, Sim};
use polot_runtime::ardupilot_hitl::{ArduPilotHitl, ArduPilotHitlConfig, Ground, Heard, MissionItem};
use polot_runtime::{ArduPilotConfig, ArduPilotSitl, InputHub, Runtime, Snapshot};

/// One firmware at a time: each wants the machine to itself to keep time.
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
        Self(std::env::temp_dir().join(format!("polot-eahrs-{tag}-{}", std::process::id())))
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

/// The firmware started, the sim running against it in real time, and the
/// ground station's side of it.
struct Flight {
    rt: Runtime,
    hub: Arc<InputHub>,
    ground: Ground,
    _dir: Workdir,
}

impl Flight {
    fn start(airframe: Airframe, tag: &str, lead: f32) -> Self {
        let params = airframe.params();
        let dir = Workdir::new(tag);
        let fc = ArduPilotHitl::launch_sitl(&ArduPilotHitlConfig {
            binary: third_party().join("build/arducopter"),
            defaults: third_party().join("build/arducopter-defaults.parm"),
            workdir: dir.0.clone(),
            params: params.clone(),
            lead,
        })
        .expect("launch ArduPilot");
        let ground = fc.ground();
        let hub = Arc::new(InputHub::default());
        let rt = Runtime::start(Sim::with_fc(params.clone(), Box::new(fc)), hub.clone(), Vec3::Y * params.stance(), 0.0);
        hub.set_sticks(0.0, 0.0, 0.0, 0.0);
        println!("--- {} flying the {}", rt.fc_name(), airframe.key());
        Self { rt, hub, ground, _dir: dir }
    }

    fn wait(&self, what: &str, timeout: Duration, ok: impl Fn(&Snapshot, &Heard) -> bool) -> Snapshot {
        let start = Instant::now();
        loop {
            let (s, heard) = (self.rt.snapshot(), self.ground.heard());
            if ok(&s, &heard) {
                println!("{what}: after {:.1?}", start.elapsed());
                return s;
            }
            if start.elapsed() > timeout {
                for (t, text) in &heard.texts {
                    println!("  {t:7.2} {text}");
                }
                panic!(
                    "timed out waiting for: {what}\n{:?}\nekf {:?} acks {:?} at {} up {}",
                    self.rt.fc_status(),
                    heard.ekf_flags,
                    heard.acks,
                    s.state.position,
                    s.state.rotation * Vec3::Y
                );
            }
            sleep(Duration::from_millis(10));
        }
    }

    /// The firmware up on the fed sensors alone: calibrated, its estimator
    /// with an attitude, a velocity, an absolute position and a height, and
    /// what it estimates agreeing with where the sim has the craft, which is
    /// half the world away from where its own simulator flies.
    fn ready(&self) {
        let needed = 1 | 2 | 16 | 32;
        self.wait("calibrated, the estimator has a position", Duration::from_secs(120), |_, h| {
            h.ready && h.ekf_flags.is_some_and(|f| f & needed == needed) && h.position.is_some() && h.attitude.is_some()
        });
        sleep(Duration::from_secs(3));
        let (s, heard) = (self.rt.snapshot(), self.ground.heard());
        let off = (heard.position.unwrap() - s.state.position).length();
        let up = s.state.rotation * Vec3::Y;
        let [roll, pitch, yaw] = heard.attitude.unwrap().map(f32::to_degrees);
        // Banked right and nose up, degrees, as the sim has them.
        let (banked, nosed) = ((-up.x).atan2(up.y).to_degrees(), (-up.z).atan2(up.y).to_degrees());
        println!(
            "standing: estimate {off:.2} m from the craft; roll {roll:.2} (true {banked:.2}), pitch {pitch:.2} (true {nosed:.2}), yaw {yaw:.2} deg; ekf flags {:#x}; packets {} sent, {} dropped",
            heard.ekf_flags.unwrap(),
            heard.packets,
            heard.dropped,
        );
        for (t, text) in &heard.texts {
            println!("  {t:7.2} {text}");
        }
        assert!(off < 5.0, "the estimate is {off} m from the craft");
        assert!((roll - banked).abs() < 1.5 && (pitch - nosed).abs() < 1.5 && yaw.abs() < 5.0, "attitude");
        assert!(heard.dropped * 100 < heard.packets, "packets dropped");
    }

    fn mode(&self, number: u32, name: &str) {
        self.ground.set_mode(number);
        self.wait(name, Duration::from_secs(5), |_, _| self.rt.fc_status().mode == name);
    }

    fn arm(&self) {
        let start = Instant::now();
        loop {
            self.ground.arm(true);
            sleep(Duration::from_secs(2));
            if self.rt.fc_status().armed == Some(true) {
                println!("armed after {:.1?}", start.elapsed());
                return;
            }
            let heard = self.ground.heard();
            println!("  not armed yet: {:?} {:?}", self.rt.fc_status().message, heard.texts.last());
            assert!(start.elapsed() < Duration::from_secs(60), "never armed: {:?}", self.rt.fc_status());
        }
    }

    /// The delay round the loop, measured `times` over: the roll gyro fed a
    /// step, the first servo output that moves for it timed. Milliseconds,
    /// sorted.
    fn delays(&self, times: usize, rate: f32) -> Vec<f32> {
        let had = self.ground.heard().delays_us.len();
        for _ in 0..times {
            self.ground.probe_delay(rate, 0.03);
            sleep(Duration::from_millis(1500));
        }
        let all = self.ground.heard().delays_us;
        let mut found: Vec<f32> = all[had..].iter().flatten().map(|us| *us as f32 * 1e-3).collect();
        found.sort_by(f32::total_cmp);
        println!("  delays, us: {:?}", &all[had..]);
        if found.len() * 2 <= times {
            for (us, outputs) in &self.ground.heard().trace {
                println!("    {us:7} {outputs:?}");
            }
        }
        assert!(found.len() * 2 > times, "the outputs did not answer the gyro: {:?}", &all[had..]);
        found
    }

    /// Servo output messages a second and the longest wait between two, ms,
    /// over a few seconds; and the sim loop's own rate.
    fn link(&self) -> String {
        self.ground.forget_gaps();
        let before = self.ground.heard();
        let began = Instant::now();
        sleep(Duration::from_secs(3));
        let after = self.ground.heard();
        let s = self.rt.snapshot();
        assert!(s.stats.rate_hz > 990.0, "sim loop slowed down: {:?}", s.stats);
        format!(
            "servo outputs {:.0} a second (longest wait {:.1} ms), sim loop {:.1} Hz, link {:?}",
            (after.outputs - before.outputs) as f32 / began.elapsed().as_secs_f32(),
            after.longest_gap_us as f32 * 1e-3,
            s.stats.rate_hz,
            s.stats.fc_link,
        )
    }

    fn disarm(&self) {
        // 21196: even in the air.
        self.ground.command(400, [0.0, 21196.0, 0.0, 0.0, 0.0, 0.0, 0.0]);
        self.wait("disarmed", Duration::from_secs(5), |_, _| self.rt.fc_status().armed == Some(false));
    }
}

fn median(sorted: &[f32]) -> f32 {
    sorted[sorted.len() / 2]
}

/// How far `p` is to the side of the line from `a` to `b`, m, heights left out.
fn off_track(p: Vec3, a: Vec3, b: Vec3) -> f32 {
    let (along, to) = ((b - a).with_y(0.0).normalize(), (p - a).with_y(0.0));
    (to - along * to.dot(along)).length()
}

/// The trainer on ArduPlane: calibrated and armed on the fed sensors, off the
/// catapult in AUTO, round a mission of three waypoints at 40 m, and home to
/// loiter (RTL). Reported: the height held, how far off each leg's line, the
/// delay round the loop.
#[test]
#[ignore = "needs scripts/build-ardupilot.sh"]
fn arduplane_flies_a_mission_on_the_fed_sensors() {
    let _one = exclusive();
    let f = Flight::start(Airframe::Plane, "plane", 0.0);
    f.ready();

    // A parameter set over the link: home to loiter at the mission's height.
    let height = 40.0;
    f.ground.set_param("RTL_ALTITUDE", height);
    f.wait("RTL_ALTITUDE taken", Duration::from_secs(5), |_, h| h.params.get("RTL_ALTITUDE") == Some(&height));
    // North 400 m, east 300 m, back south, then home.
    let corners = [Vec3::new(0.0, height, -400.0), Vec3::new(300.0, height, -400.0), Vec3::new(300.0, height, 0.0)];
    let mut items = vec![MissionItem { command: 22, params: [12.0, 0.0, 0.0, 0.0], position: Vec3::new(0.0, height, 0.0) }];
    items.extend(corners.map(MissionItem::waypoint));
    items.push(MissionItem { command: 20, params: [0.0; 4], position: Vec3::ZERO });
    f.ground.fly_mission(&items);
    f.wait("mission taken", Duration::from_secs(10), |_, h| h.mission_accepted == Some(true));

    f.mode(10, "AUTO");
    f.arm();
    f.wait("take-off throttle", Duration::from_secs(10), |s, _| s.motor_commands[0] > 0.5);
    f.hub.request_launch();
    let s = f.wait("climbed to the mission's height", Duration::from_secs(40), |s, _| s.state.position.y > height - 3.0);
    println!("  {:.0} m north, {:.1} m/s", -s.state.position.z, s.state.velocity.length());

    // Round the waypoints: items 2 to 4 of the mission (1 is the take-off).
    // The first 150 m of a leg are the turn on to it and are not counted.
    let began = Instant::now();
    let (mut lowest, mut highest) = (f32::MAX, f32::MIN);
    let mut off = [0.0f32; 3];
    let mut slowest = f32::MAX;
    let mut delays = Vec::new();
    let mut seen = Vec::new();
    loop {
        let (s, status) = (f.rt.snapshot(), f.rt.fc_status());
        let p = s.state.position;
        assert!(!s.on_ground && began.elapsed() < Duration::from_secs(240), "at {p}, {status:?}");
        if status.mode == "RTL" {
            break;
        }
        (lowest, highest) = (lowest.min(p.y), highest.max(p.y));
        slowest = slowest.min(s.state.velocity.length());
        if let Some(seq) = status.waypoint.and_then(|w| w.seq).filter(|seq| (2..=4).contains(seq)) {
            if seen.last() != Some(&seq) {
                println!("  {:5.1} s: to item {seq}, at {p:.0}", began.elapsed().as_secs_f32());
                seen.push(seq);
            }
            let leg = seq as usize - 2;
            let from = if leg == 0 { Vec3::new(0.0, height, 0.0) } else { corners[leg - 1] };
            if (p - from).with_y(0.0).length() > 150.0 {
                off[leg] = off[leg].max(off_track(p, from, corners[leg]));
            }
            // On the last leg, level and straight: the delay round the loop.
            if seq == 4 && delays.is_empty() && (p - from).with_y(0.0).length() > 150.0 {
                delays = f.delays(5, 1.0);
            }
        }
        sleep(Duration::from_millis(20));
    }
    println!(
        "mission: height {lowest:.1} to {highest:.1} m (asked {height}), off the legs' lines {:.1}, {:.1}, {:.1} m, never under {slowest:.1} m/s; delay {delays:.1?} ms",
        off[0], off[1], off[2],
    );
    assert_eq!(seen, [2, 3, 4], "the waypoints flown to");
    assert!((lowest - height).abs() < 6.0 && (highest - height).abs() < 6.0, "height {lowest} to {highest}");
    // (The first leg starts wherever the take-off, which holds a heading
    // and no line, has left it: it is only reported.)
    assert!(off[1] < 10.0 && off[2] < 10.0, "off the track: {off:?}");

    // Home: it circles there at the same height.
    let home = Vec3::ZERO;
    f.wait("back over home", Duration::from_secs(60), |s, _| s.state.position.with_y(0.0).length() < 150.0);
    sleep(Duration::from_secs(10));
    let (mut nearest, mut furthest, mut low, mut high) = (f32::MAX, 0.0f32, f32::MAX, f32::MIN);
    for _ in 0..400 {
        let p = f.rt.snapshot().state.position;
        let away = (p - home).with_y(0.0).length();
        (nearest, furthest, low, high) = (nearest.min(away), furthest.max(away), low.min(p.y), high.max(p.y));
        sleep(Duration::from_millis(50));
    }
    println!("loiter over home for 20 s: {nearest:.0} to {furthest:.0} m from it, {low:.1} to {high:.1} m up");
    println!("{}", f.link());
    println!("RESULT plane: height {lowest:.1}..{highest:.1} m; legs off {:.1} {:.1} {:.1} m; loiter {nearest:.0}..{furthest:.0} m at {low:.1}..{high:.1} m; delay median {:.1} ms ({:.1}..{:.1})",
        off[0], off[1], off[2], median(&delays), delays[0], delays[delays.len() - 1]);
    assert!(furthest < 150.0 && (low - height).abs() < 6.0 && (high - height).abs() < 6.0, "the loiter");
    f.disarm();
}

/// How a hover went: the furthest from where it began across, the heights,
/// and the root mean square of the body rates, deg/s.
#[derive(Debug)]
struct Hover {
    wandered: f32,
    lowest: f32,
    highest: f32,
    wobble: f32,
}

fn hover(rt: &Runtime, seconds: f32) -> Hover {
    let start = rt.snapshot().state.position;
    let mut h = Hover { wandered: 0.0, lowest: f32::MAX, highest: f32::MIN, wobble: 0.0 };
    let n = (seconds * 200.0) as usize;
    for _ in 0..n {
        let s = rt.snapshot().state;
        h.wandered = h.wandered.max((s.position - start).with_y(0.0).length());
        (h.lowest, h.highest) = (h.lowest.min(s.position.y), h.highest.max(s.position.y));
        h.wobble += s.angular_velocity.length_squared();
        sleep(Duration::from_millis(5));
    }
    h.wobble = (h.wobble / n as f32).sqrt().to_degrees();
    h
}

/// A multirotor on ArduCopter, fed: armed in GUIDED, a take-off to 10 m, held
/// 20 s, the delay round the loop measured in the hover, landed in LAND.
fn copter_hovers(airframe: Airframe, lead: f32) {
    let _one = exclusive();
    let f = Flight::start(airframe, airframe.key(), lead);
    f.ready();
    f.mode(4, "GUIDED");
    f.arm();
    f.ground.command(22, [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 10.0]);
    let s = f.wait("up at 10 m", Duration::from_secs(30), |s, _| (s.state.position.y - 10.0).abs() < 0.5);
    let up = s.state.rotation * Vec3::Y;
    assert!(up.y > 0.97, "tipped over on the way up: {up}");
    sleep(Duration::from_secs(3));
    let h = hover(&f.rt, 20.0);
    println!("hover for 20 s: {h:?}");
    println!("{}", f.link());
    let delays = f.delays(7, 5.0);
    println!("delay round the loop: {delays:.1?} ms");
    println!("{}", f.link());
    f.mode(9, "LAND");
    let s = f.wait("touchdown", Duration::from_secs(40), |s, _| s.on_ground);
    println!("touched down at {:.2} m/s, {:.1} m from where it took off", s.state.velocity.y, s.state.position.with_y(0.0).length());
    f.wait("disarmed by itself", Duration::from_secs(15), |_, _| f.rt.fc_status().armed == Some(false));
    println!(
        "RESULT {} (lead {} ms): hover wandered {:.2} m, height {:.2}..{:.2} m, wobble {:.2} deg/s rms; delay median {:.1} ms ({:.1}..{:.1})",
        airframe.key(), lead * 1e3, h.wandered, h.lowest, h.highest, h.wobble, median(&delays), delays[0], delays[delays.len() - 1]
    );
    assert!(h.wandered < 2.0 && (h.lowest - 10.0).abs() < 1.0 && (h.highest - 10.0).abs() < 1.0, "{h:?}");
    assert!((s.state.rotation * Vec3::Y).y > 0.95 && s.state.velocity.length() < 2.5, "the landing");
}

#[test]
#[ignore = "needs scripts/build-ardupilot.sh"]
fn arducopter_hovers_the_hexa_on_the_fed_sensors() {
    copter_hovers(Airframe::Hexa, 0.0);
}

#[test]
#[ignore = "needs scripts/build-ardupilot.sh"]
fn arducopter_hovers_the_racer_on_the_fed_sensors() {
    copter_hovers(Airframe::Racer, 0.0);
}

/// The hexa and the racer again with the gyro sent 4 ms ahead, for what the
/// lead buys.
#[test]
#[ignore = "needs scripts/build-ardupilot.sh"]
fn arducopter_hovers_the_hexa_with_the_gyro_sent_ahead() {
    copter_hovers(Airframe::Hexa, 0.004);
}

#[test]
#[ignore = "needs scripts/build-ardupilot.sh"]
fn arducopter_hovers_the_racer_with_the_gyro_sent_ahead() {
    copter_hovers(Airframe::Racer, 0.004);
}

/// The same hover on the ordinary SITL path (the firmware's clock ours, its
/// sensors made from the true state), for the wobble to set the fed one's
/// against.
#[test]
#[ignore = "needs scripts/build-ardupilot.sh"]
fn arducopter_hovers_the_hexa_on_the_ordinary_sitl_path() {
    let _one = exclusive();
    let params = Airframe::Hexa.params();
    let dir = Workdir::new("hexa-sitl");
    let fc = ArduPilotSitl::launch(&ArduPilotConfig {
        binary: third_party().join("build/arducopter"),
        defaults: third_party().join("build/arducopter-defaults.parm"),
        workdir: dir.0.clone(),
        params: params.clone(),
    })
    .expect("launch ArduPilot");
    let hub = Arc::new(InputHub::default());
    let rt = Runtime::start(Sim::with_fc(params.clone(), Box::new(fc)), hub.clone(), Vec3::Y * params.stance(), 0.0);
    hub.set_sticks(0.0, 0.0, 0.0, 0.0);
    // The same flight, asked for the same way: GUIDED, armed, a take-off to
    // 10 m, over its ground station link (it sends to UDP 14550).
    let link = std::net::UdpSocket::bind(("127.0.0.1", 14550)).expect("the firmware's telemetry port");
    link.set_read_timeout(Some(Duration::from_secs(30))).unwrap();
    let mut buf = [0u8; 2048];
    let (_, firmware) = link.recv_from(&mut buf).expect("the firmware's telemetry");
    let command = |sequence: u8, command: u16, params: [f32; 7]| {
        let mut p = Vec::new();
        params.iter().for_each(|x| p.extend_from_slice(&x.to_le_bytes()));
        p.extend_from_slice(&command.to_le_bytes());
        p.extend_from_slice(&[1, 1, 0]);
        let frame = polot_runtime::mavlink::frame(255, 190, sequence, polot_runtime::mavlink::COMMAND_LONG, 152, &p);
        link.send_to(&frame, firmware).unwrap();
    };
    let start = Instant::now();
    let mut sequence = 0u8;
    while rt.snapshot().state.position.y < 1.0 {
        // (It refuses until its estimator knows where it is.)
        assert!(start.elapsed() < Duration::from_secs(90), "never took off: {:?}", rt.fc_status());
        for (number, params) in [(176, [1.0, 4.0, 0.0, 0.0, 0.0, 0.0, 0.0]), (400, [1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]), (22, [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 10.0])] {
            command(sequence, number, params);
            sequence = sequence.wrapping_add(1);
            sleep(Duration::from_millis(700));
        }
        sleep(Duration::from_secs(2));
    }
    let start = Instant::now();
    while (rt.snapshot().state.position.y - 10.0).abs() > 0.5 {
        assert!(start.elapsed() < Duration::from_secs(30), "did not climb: {:?}", rt.snapshot().state.position);
        sleep(Duration::from_millis(5));
    }
    sleep(Duration::from_secs(3));
    let h = hover(&rt, 20.0);
    println!("RESULT hexa on the ordinary SITL path: hover wandered {:.2} m, height {:.2}..{:.2} m, wobble {:.2} deg/s rms", h.wandered, h.lowest, h.highest, h.wobble);
    assert!(h.wandered < 2.0 && h.highest - h.lowest < 1.0 && h.lowest > 4.0, "{h:?}");
    hub.set_arm_switch(false);
}
