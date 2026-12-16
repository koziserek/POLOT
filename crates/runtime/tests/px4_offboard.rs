//! PX4's autonomy setup flown by an offboard program, as a companion
//! computer or MAVSDK would: over MAVLink on PX4's offboard link (it sends to
//! UDP 14540, and listens where it sends from). Position, velocity and
//! attitude setpoints, a session of some minutes, and what PX4 does when the
//! setpoints stop or the radio is lost. Each check has a number to meet,
//! and prints what it measured.
//!
//! Needs `scripts/build-px4.sh`, and the ports to itself (no game, no other
//! PX4, no ground station on 14540):
//! `cargo test --release -p polot-runtime --test px4_offboard -- --ignored --nocapture --test-threads=1`
//! `OFFBOARD_FRAME` picks the airframe (the hexacopter), `OFFBOARD_MINUTES`
//! the long session's length (3).

use std::net::{SocketAddr, UdpSocket};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, MutexGuard};
use std::thread::{self, sleep};
use std::time::{Duration, Instant};

use polot_core::glam::Vec3;
use polot_core::{Airframe, FlightMode, Sim, MAX_ROTORS};
use polot_runtime::{InputHub, Px4Config, Px4Setup, Px4Sitl, Runtime, Snapshot};

/// The firmware uses fixed ports: one at a time.
static ONE_AT_A_TIME: Mutex<()> = Mutex::new(());

fn exclusive() -> MutexGuard<'static, ()> {
    ONE_AT_A_TIME.lock().unwrap_or_else(|e| e.into_inner())
}

// --- MAVLink, as much of it as is needed ------------------------------------

const HEARTBEAT: u32 = 0;
const LOCAL_POSITION_NED: u32 = 32;
const COMMAND_LONG: u32 = 76;
const COMMAND_ACK: u32 = 77;
const SET_ATTITUDE_TARGET: u32 = 82;
const SET_POSITION_TARGET_LOCAL_NED: u32 = 84;
const STATUSTEXT: u32 = 253;
const CURRENT_MODE: u32 = 436;

/// Each message's checksum seed, from PX4's generated MAVLink headers.
fn crc_extra(id: u32) -> u8 {
    match id {
        HEARTBEAT => 50,
        COMMAND_LONG => 152,
        SET_ATTITUDE_TARGET => 49,
        SET_POSITION_TARGET_LOCAL_NED => 143,
        _ => unreachable!("not sent: {id}"),
    }
}

const MAV_CMD_DO_SET_MODE: u16 = 176;
const MAV_CMD_COMPONENT_ARM_DISARM: u16 = 400;
const MAV_CMD_SET_MESSAGE_INTERVAL: u16 = 511;

/// PX4's modes as its heartbeat gives them: main mode, sub mode.
const OFFBOARD: (u8, u8) = (6, 0);
const HOLD: (u8, u8) = (4, 3);
const RETURN: (u8, u8) = (4, 5);
const LAND: (u8, u8) = (4, 6);

fn mode_name(mode: (u8, u8)) -> String {
    match mode {
        (1, _) => "manual".into(),
        (2, _) => "altitude".into(),
        (3, _) => "position".into(),
        (4, 2) => "takeoff".into(),
        (4, 3) => "hold".into(),
        (4, 4) => "mission".into(),
        (4, 5) => "return".into(),
        (4, 6) => "land".into(),
        (5, _) => "acro".into(),
        (6, _) => "offboard".into(),
        (7, _) => "stabilized".into(),
        (m, s) => format!("{m}/{s}"),
    }
}

/// MAVLink's checksum (CRC-16/MCRF4XX), carried on from `crc`.
fn checksum(data: &[u8], mut crc: u16) -> u16 {
    for &byte in data {
        let mut tmp = byte ^ (crc & 0xFF) as u8;
        tmp ^= tmp << 4;
        crc = (crc >> 8) ^ ((tmp as u16) << 8) ^ ((tmp as u16) << 3) ^ ((tmp as u16) >> 4);
    }
    crc
}

/// One MAVLink 2 frame from a ground station's system and component (255,
/// 190), as MAVSDK and pymavlink send by default.
fn frame(sequence: u8, id: u32, payload: &[u8]) -> Vec<u8> {
    let mut out = Vec::with_capacity(12 + payload.len());
    out.extend_from_slice(&[0xFD, payload.len() as u8, 0, 0, sequence, 255, 190]);
    out.extend_from_slice(&id.to_le_bytes()[..3]);
    out.extend_from_slice(payload);
    let crc = checksum(&[crc_extra(id)], checksum(&out[1..], 0xFFFF));
    out.extend_from_slice(&crc.to_le_bytes());
    out
}

/// The frames in one datagram: system, component, message, payload (with
/// the zeros MAVLink 2 cuts off the end put back, to `pad` bytes).
fn frames(data: &[u8], pad: usize) -> Vec<(u8, u8, u32, Vec<u8>)> {
    let mut out = Vec::new();
    let mut at = 0;
    while at + 8 <= data.len() {
        let rest = &data[at..];
        let (header, sys, comp, id, signed) = match rest[0] {
            0xFD if rest.len() >= 10 => {
                (10, rest[5], rest[6], u32::from_le_bytes([rest[7], rest[8], rest[9], 0]), rest[2] & 1 != 0)
            }
            0xFE => (6, rest[3], rest[4], rest[5] as u32, false),
            _ => {
                at += 1;
                continue;
            }
        };
        let length = rest[1] as usize;
        let whole = header + length + 2 + if signed { 13 } else { 0 };
        if rest.len() < whole {
            break;
        }
        let mut payload = rest[header..header + length].to_vec();
        payload.resize(payload.len().max(pad), 0);
        out.push((sys, comp, id, payload));
        at += whole;
    }
    out
}

fn f32_at(p: &[u8], at: usize) -> f32 {
    f32::from_le_bytes([p[at], p[at + 1], p[at + 2], p[at + 3]])
}

/// What the program asks for, sent 50 times a second while it is not
/// `None`. Local NED, metres, m/s, radians.
#[derive(Clone, Copy, Debug)]
enum Setpoint {
    None,
    Position(Vec3),
    Velocity(Vec3),
    /// A place and the velocity through it (a path followed).
    Track(Vec3, Vec3),
    /// Roll and pitch (yaw north), and the collective thrust, 0..1.
    Attitude { roll: f32, pitch: f32, thrust: f32 },
}

/// What PX4 has said.
#[derive(Default)]
struct Heard {
    /// Its mode and whether it is armed, from its last heartbeat.
    mode: Option<(u8, u8)>,
    armed: bool,
    /// Every change of either, with when it was heard.
    changes: Vec<(Instant, (u8, u8), bool)>,
    /// Its own idea of where it is, local NED.
    position: Option<Vec3>,
    /// Answers to commands: command, result.
    acks: Vec<(u16, u8)>,
}

/// The offboard program: a link to PX4 and the threads that keep it up.
struct Offboard {
    socket: UdpSocket,
    peer: Arc<Mutex<Option<SocketAddr>>>,
    heard: Arc<Mutex<Heard>>,
    setpoint: Arc<Mutex<Setpoint>>,
    running: Arc<AtomicBool>,
    sequence: Arc<Mutex<u8>>,
    started: Instant,
}

impl Offboard {
    fn connect() -> Self {
        let socket = UdpSocket::bind("127.0.0.1:14540").expect("UDP 14540 (another PX4 or ground station on it?)");
        socket.set_read_timeout(Some(Duration::from_millis(50))).unwrap();
        let me = Offboard {
            socket,
            peer: Arc::default(),
            heard: Arc::default(),
            setpoint: Arc::new(Mutex::new(Setpoint::None)),
            running: Arc::new(AtomicBool::new(true)),
            sequence: Arc::default(),
            started: Instant::now(),
        };
        // Listening.
        let (socket, peer, heard, running) =
            (me.socket.try_clone().unwrap(), me.peer.clone(), me.heard.clone(), me.running.clone());
        let started = me.started;
        thread::spawn(move || {
            let mut buf = [0u8; 4096];
            while running.load(Ordering::Relaxed) {
                let Ok((n, from)) = socket.recv_from(&mut buf) else { continue };
                *peer.lock().unwrap() = Some(from);
                for (sys, comp, id, p) in frames(&buf[..n], 60) {
                    if sys != 1 {
                        continue;
                    }
                    let mut h = heard.lock().unwrap();
                    match id {
                        // The mode from either; its heartbeat comes once a
                        // second, CURRENT_MODE as often as it is asked for.
                        HEARTBEAT | CURRENT_MODE if comp == 1 => {
                            let custom = u32::from_le_bytes([p[0], p[1], p[2], p[3]]);
                            let mode = ((custom >> 16) as u8, (custom >> 24) as u8);
                            let armed = if id == HEARTBEAT { p[6] & 128 != 0 } else { h.armed };
                            if h.mode != Some(mode) || h.armed != armed {
                                println!(
                                    "  {:6.1} s  PX4: {}, {}",
                                    started.elapsed().as_secs_f32(),
                                    mode_name(mode),
                                    if armed { "armed" } else { "disarmed" }
                                );
                                h.changes.push((Instant::now(), mode, armed));
                            }
                            (h.mode, h.armed) = (Some(mode), armed);
                        }
                        LOCAL_POSITION_NED => h.position = Some(Vec3::new(f32_at(&p, 4), f32_at(&p, 8), f32_at(&p, 12))),
                        COMMAND_ACK => h.acks.push((u16::from_le_bytes([p[0], p[1]]), p[2])),
                        STATUSTEXT => {
                            let text: String =
                                p[1..51].iter().take_while(|&&b| b != 0).map(|&b| b as char).collect();
                            println!("  {:6.1} s  PX4 says: {text}", started.elapsed().as_secs_f32());
                        }
                        _ => {}
                    }
                }
            }
        });
        // Heartbeats once a second, as a ground station; setpoints 50 times.
        let me_sender = me.sender();
        let (setpoint, running) = (me.setpoint.clone(), me.running.clone());
        thread::spawn(move || {
            let mut tick = 0u32;
            while running.load(Ordering::Relaxed) {
                if tick.is_multiple_of(50) {
                    // A ground station (6), no autopilot (8), active.
                    me_sender(HEARTBEAT, vec![0, 0, 0, 0, 6, 8, 0, 4, 3]);
                }
                let time_ms = (tick * 20).to_le_bytes();
                match *setpoint.lock().unwrap() {
                    Setpoint::None => {}
                    Setpoint::Position(at) => me_sender(SET_POSITION_TARGET_LOCAL_NED, position_target(time_ms, at, Vec3::ZERO, 0b1001_1111_1000)),
                    Setpoint::Velocity(v) => me_sender(SET_POSITION_TARGET_LOCAL_NED, position_target(time_ms, Vec3::ZERO, v, 0b1001_1100_0111)),
                    Setpoint::Track(at, v) => me_sender(SET_POSITION_TARGET_LOCAL_NED, position_target(time_ms, at, v, 0b1001_1100_0000)),
                    Setpoint::Attitude { roll, pitch, thrust } => {
                        // Yaw north, then pitch, then roll; w, x, y, z.
                        let (sr, cr) = (0.5 * roll).sin_cos();
                        let (sp, cp) = (0.5 * pitch).sin_cos();
                        let q = [cr * cp, sr * cp, cr * sp, -sr * sp];
                        let mut p = Vec::with_capacity(39);
                        p.extend_from_slice(&time_ms);
                        for v in q.into_iter().chain([0.0, 0.0, 0.0, thrust]) {
                            p.extend_from_slice(&v.to_le_bytes());
                        }
                        // To PX4 (1, 1); body rates ignored.
                        p.extend_from_slice(&[1, 1, 0b111]);
                        me_sender(SET_ATTITUDE_TARGET, p);
                    }
                }
                tick += 1;
                sleep(Duration::from_millis(20));
            }
        });
        me
    }

    /// Something that sends a message to PX4, from any thread.
    fn sender(&self) -> impl Fn(u32, Vec<u8>) + Send + 'static {
        let (socket, peer, sequence) = (self.socket.try_clone().unwrap(), self.peer.clone(), self.sequence.clone());
        move |id, payload| {
            // PX4 answers from the port it listens on; before it has
            // said anything, its usual one.
            let to = peer.lock().unwrap().unwrap_or_else(|| "127.0.0.1:14580".parse().unwrap());
            let mut s = sequence.lock().unwrap();
            let _ = socket.send_to(&frame(*s, id, &payload), to);
            *s = s.wrapping_add(1);
        }
    }

    fn command(&self, command: u16, params: [f32; 7]) {
        let mut p = Vec::with_capacity(33);
        for v in params {
            p.extend_from_slice(&v.to_le_bytes());
        }
        p.extend_from_slice(&command.to_le_bytes());
        p.extend_from_slice(&[1, 1, 0]);
        (self.sender())(COMMAND_LONG, p);
    }

    fn set_mode(&self, (main, sub): (u8, u8)) {
        self.command(MAV_CMD_DO_SET_MODE, [1.0, main as f32, sub as f32, 0.0, 0.0, 0.0, 0.0]);
    }

    fn arm(&self, on: bool) {
        self.command(MAV_CMD_COMPONENT_ARM_DISARM, [if on { 1.0 } else { 0.0 }, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]);
    }

    fn set(&self, setpoint: Setpoint) {
        *self.setpoint.lock().unwrap() = setpoint;
    }

    fn mode(&self) -> Option<(u8, u8)> {
        self.heard.lock().unwrap().mode
    }

    fn armed(&self) -> bool {
        self.heard.lock().unwrap().armed
    }

    fn position(&self) -> Option<Vec3> {
        self.heard.lock().unwrap().position
    }

    /// The first change of PX4's mode or arming after `since`.
    fn change_after(&self, since: Instant) -> Option<(Duration, (u8, u8), bool)> {
        let h = self.heard.lock().unwrap();
        h.changes.iter().find(|c| c.0 > since).map(|&(at, mode, armed)| (at - since, mode, armed))
    }
}

impl Drop for Offboard {
    fn drop(&mut self) {
        self.running.store(false, Ordering::Relaxed);
        sleep(Duration::from_millis(100));
    }
}

/// SET_POSITION_TARGET_LOCAL_NED to PX4 (1, 1), yaw north.
fn position_target(time_ms: [u8; 4], at: Vec3, v: Vec3, ignore: u16) -> Vec<u8> {
    let mut p = Vec::with_capacity(53);
    p.extend_from_slice(&time_ms);
    for x in [at.x, at.y, at.z, v.x, v.y, v.z, 0.0, 0.0, 0.0, 0.0, 0.0] {
        p.extend_from_slice(&x.to_le_bytes());
    }
    p.extend_from_slice(&ignore.to_le_bytes());
    // Local NED.
    p.extend_from_slice(&[1, 1, 1]);
    p
}

// --- The flight --------------------------------------------------------------

/// The sim and the program, and how the sim's world lies in PX4's local
/// frame.
struct Flight {
    rt: Runtime,
    hub: Arc<InputHub>,
    radio: Arc<AtomicBool>,
    link: Offboard,
    /// Where the craft stood in the sim and where PX4 had it then.
    sim_origin: Vec3,
    ned_origin: Vec3,
    hover: f32,
    _dir: Workdir,
}

struct Workdir(PathBuf);

impl Drop for Workdir {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

fn ned(v: Vec3) -> Vec3 {
    Vec3::new(-v.z, v.x, -v.y)
}

fn wait_for(what: &str, timeout: Duration, mut ok: impl FnMut() -> bool) -> Duration {
    let start = Instant::now();
    while !ok() {
        assert!(start.elapsed() < timeout, "timed out after {timeout:?} waiting for: {what}");
        sleep(Duration::from_millis(10));
    }
    start.elapsed()
}

impl Flight {
    /// PX4 in its autonomy setup, booted, with the program in offboard and
    /// armed on the ground (the pilot only watching, arm switch off).
    fn start(tag: &str) -> Self {
        let frame = std::env::var("OFFBOARD_FRAME").unwrap_or_else(|_| "hexa".into());
        let params = Airframe::from_key(&frame).expect("airframe").params();
        let dir = Workdir(std::env::temp_dir().join(format!("polot-offboard-{tag}-{}", std::process::id())));
        let fc = Px4Sitl::launch(&Px4Config {
            build: PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../third_party/px4/build/px4_sitl_default"),
            workdir: dir.0.clone(),
            params: params.clone(),
            setup: Px4Setup::Autonomy,
        })
        .expect("launch PX4");
        let radio = fc.radio_link();
        let hub = Arc::new(InputHub::default());
        let stand = Vec3::Y * params.stance();
        let rt = Runtime::start(Sim::with_fc(params.clone(), Box::new(fc)), hub.clone(), stand, 0.0);
        rt.set_mode(FlightMode::ViewOnly);
        let link = Offboard::connect();
        println!("--- PX4 (autonomy setup) flying the {frame} from an offboard program");
        wait_for("PX4's heartbeat", Duration::from_secs(60), || link.mode().is_some());
        // Its mode as it changes, not with the heartbeat once a second.
        link.command(MAV_CMD_SET_MESSAGE_INTERVAL, [CURRENT_MODE as f32, 20_000.0, 0.0, 0.0, 0.0, 0.0, 0.0]);
        wait_for("PX4's local position", Duration::from_secs(60), || link.position().is_some());
        let mut flight = Flight {
            sim_origin: rt.snapshot().state.position,
            ned_origin: Vec3::ZERO,
            rt,
            hub,
            radio,
            link,
            // The helicopter's pitch curve puts its hover at half thrust
            // (`heli_settings` in px4.rs).
            hover: if params.is_heli() { 0.5 } else { params.hover_signal() },
            _dir: dir,
        };
        flight.take_off_in_offboard(5.0);
        flight
    }

    /// Stream a setpoint over where it stands, switch to offboard and arm,
    /// cycling as a program does while PX4 still settles, then climb.
    fn take_off_in_offboard(&mut self, height: f32) {
        let start = Instant::now();
        loop {
            // Where PX4 thinks it stands now: the origin of every setpoint.
            self.ned_origin = self.link.position().unwrap();
            self.sim_origin = self.rt.snapshot().state.position;
            self.link.set(Setpoint::Position(self.ned_origin));
            sleep(Duration::from_millis(500));
            self.link.set_mode(OFFBOARD);
            sleep(Duration::from_millis(500));
            self.link.arm(true);
            sleep(Duration::from_millis(1500));
            if self.link.armed() && self.link.mode() == Some(OFFBOARD) {
                break;
            }
            assert!(start.elapsed() < Duration::from_secs(120), "PX4 never armed in offboard");
        }
        println!("armed in offboard after {:.1?}", start.elapsed());
        let target = Vec3::new(0.0, 0.0, -height);
        self.link.set(Setpoint::Position(self.ned_origin + target));
        let took = wait_for("the take-off", Duration::from_secs(20), || {
            let s = self.rt.snapshot();
            if self.link.mode() != Some(OFFBOARD) || !self.link.armed() {
                panic!("left offboard taking off: {:?}, at {}", self.link.mode().map(mode_name), self.truth(&s));
            }
            self.error(target) < 1.0
        });
        sleep(Duration::from_secs(2));
        println!("took off to {height} m in {took:.1?}, then {:.2} m off", self.error(target));
    }

    /// Where the craft really is, in PX4's local frame relative to where it
    /// stood: the sim's truth.
    fn truth(&self, s: &Snapshot) -> Vec3 {
        ned(s.state.position - self.sim_origin)
    }

    /// How far it really is from `target` (relative to where it stood).
    fn error(&self, target: Vec3) -> f32 {
        (self.truth(&self.rt.snapshot()) - target).length()
    }

    /// Mean of `f` over `seconds`, sampled every 10 ms.
    fn mean(&self, seconds: f32, f: impl Fn(&Snapshot) -> f32) -> f32 {
        let n = (seconds * 100.0) as usize;
        let mut sum = 0.0;
        for _ in 0..n {
            sum += f(&self.rt.snapshot());
            sleep(Duration::from_millis(10));
        }
        sum / n as f32
    }

    /// Go to `target` (relative to where it stood): how long it took to come
    /// within 1 m, and its mean distance over two seconds after settling.
    fn go_to(&self, target: Vec3) -> (Duration, f32) {
        self.link.set(Setpoint::Position(self.ned_origin + target));
        let took = wait_for("a position setpoint", Duration::from_secs(25), || self.error(target) < 1.0);
        sleep(Duration::from_secs(3));
        (took, self.mean(2.0, |s| (self.truth(s) - target).length()))
    }

    fn check_loop(&self) {
        let stats = self.rt.snapshot().stats;
        println!("loop: {stats:?}");
        assert!(stats.rate_hz > 990.0, "sim loop slowed down: {stats:?}");
    }
}

/// Roll and pitch (rad, right wing down and nose up positive) of a
/// snapshot.
fn roll_pitch(s: &Snapshot) -> (f32, f32) {
    let right = s.state.rotation * Vec3::X;
    let nose = s.state.rotation * Vec3::NEG_Z;
    ((-right.y).asin(), nose.y.asin())
}

#[test]
#[ignore = "needs scripts/build-px4.sh"]
fn px4_offboard_setpoints_and_failsafes() {
    let _one = exclusive();
    let f = Flight::start("setpoints");

    // Position: a box, and up and back, each within half a metre.
    for target in [
        Vec3::new(10.0, 0.0, -5.0),
        Vec3::new(10.0, 10.0, -8.0),
        Vec3::new(0.0, 10.0, -5.0),
        Vec3::new(0.0, 0.0, -6.0),
    ] {
        let (took, error) = f.go_to(target);
        println!("position {target}: within 1 m after {took:.1?}, then {error:.2} m off on average");
        assert!(error < 0.5, "position setpoint {target}: {error:.2} m off; loop {:?}", f.rt.snapshot().stats);
    }

    // Velocity: north, then west and up; the mean of the last two seconds.
    for (v, seconds) in [(Vec3::new(2.0, 0.0, 0.0), 6.0), (Vec3::new(0.0, -1.5, -0.5), 5.0)] {
        f.link.set(Setpoint::Velocity(v));
        sleep(Duration::from_secs_f32(seconds - 2.0));
        let mut got = Vec3::ZERO;
        for _ in 0..200 {
            got += ned(f.rt.snapshot().state.velocity) / 200.0;
            sleep(Duration::from_millis(10));
        }
        let error = (got - v).length();
        println!("velocity {v} m/s: flew {got} m/s, {error:.2} m/s off");
        assert!(error < 0.35, "velocity setpoint {v}: flew {got}");
    }
    let (_, error) = f.go_to(Vec3::new(0.0, 0.0, -8.0));
    println!("back over the start at 8 m: {error:.2} m off");

    // Attitude and thrust: level at the hover's thrust, then banked right
    // 10 degrees, then nose down 10 degrees, each for two seconds.
    let level = Setpoint::Attitude { roll: 0.0, pitch: 0.0, thrust: f.hover };
    f.link.set(level);
    sleep(Duration::from_secs(1));
    let climb = f.mean(1.0, |s| s.state.velocity.y);
    println!("level at thrust {:.2}: climbing {climb:.2} m/s", f.hover);
    assert!(climb.abs() < 1.5, "the hover's thrust does not hover: {climb:.2} m/s");
    for (roll, pitch) in [(10f32, 0f32), (0.0, -10.0)] {
        f.link.set(Setpoint::Attitude { roll: roll.to_radians(), pitch: pitch.to_radians(), thrust: f.hover * 1.02 });
        sleep(Duration::from_millis(1500));
        let got_roll = f.mean(0.5, |s| roll_pitch(s).0.to_degrees());
        let got_pitch = f.mean(0.5, |s| roll_pitch(s).1.to_degrees());
        println!("attitude roll {roll}, pitch {pitch}: flew roll {got_roll:.1}, pitch {got_pitch:.1} degrees");
        assert!(
            (got_roll - roll).abs() < 2.5 && (got_pitch - pitch).abs() < 2.5,
            "attitude setpoint ({roll}, {pitch}): flew ({got_roll:.1}, {got_pitch:.1})"
        );
        f.link.set(level);
        sleep(Duration::from_millis(500));
    }
    let (took, error) = f.go_to(Vec3::new(0.0, 0.0, -6.0));
    println!("back to position setpoints: within 1 m after {took:.1?}, {error:.2} m off");
    assert_eq!(f.link.mode(), Some(OFFBOARD));

    // The setpoints stop (the program hangs; its heartbeats go on): PX4
    // holds where it is once `COM_OF_LOSS_T` (1 s) has passed.
    let before = f.truth(&f.rt.snapshot());
    let lost = Instant::now();
    f.link.set(Setpoint::None);
    wait_for("PX4 to leave offboard", Duration::from_secs(5), || f.link.mode() != Some(OFFBOARD));
    let (after, mode, armed) = f.link.change_after(lost).unwrap();
    println!("setpoints stopped: PX4 went to {} after {after:.2?}", mode_name(mode));
    assert!(mode == HOLD && armed, "offboard loss: went to {}", mode_name(mode));
    assert!(after > Duration::from_millis(900) && after < Duration::from_millis(1500), "offboard loss after {after:?}");
    sleep(Duration::from_secs(5));
    let drift = (f.truth(&f.rt.snapshot()) - before).length();
    println!("held for 5 s: {drift:.2} m from where the setpoints stopped, in {}", mode_name(f.link.mode().unwrap()));
    assert!(drift < 1.5 && f.link.mode() == Some(HOLD), "did not hold: {drift:.2} m");

    // The program comes back: the hold was only a fallback for as long as
    // the setpoints were missing, and PX4 goes back to offboard by itself.
    let back = Instant::now();
    f.link.set(Setpoint::Position(f.ned_origin + Vec3::new(0.0, 0.0, -6.0)));
    let took = wait_for("offboard again", Duration::from_secs(3), || f.link.mode() == Some(OFFBOARD));
    println!("setpoints back: offboard again by itself after {took:.2?}");
    assert!(f.link.change_after(back).is_some_and(|c| c.1 == OFFBOARD), "not back in offboard by itself");
    sleep(Duration::from_secs(2));

    // The radio is lost (setpoints still coming): after `COM_RC_LOSS_T`
    // (0.5 s) PX4 holds for `COM_FAIL_ACT_T` (5 s), then returns, lands
    // and disarms by itself.
    let lost = Instant::now();
    f.radio.store(false, Ordering::Relaxed);
    wait_for("PX4 to see the radio gone", Duration::from_secs(4), || f.link.mode() != Some(OFFBOARD));
    let (first, mode, _) = f.link.change_after(lost).unwrap();
    println!("radio lost: PX4 went to {} after {first:.2?}", mode_name(mode));
    assert!(mode == HOLD && first < Duration::from_millis(1000), "radio loss: {} after {first:?}", mode_name(mode));
    wait_for("return", Duration::from_secs(10), || f.link.mode() == Some(RETURN));
    let returned = lost.elapsed();
    println!("radio lost: returning after {returned:.2?}");
    assert!(returned > Duration::from_secs(5) && returned < Duration::from_secs(7), "return after {returned:?}");
    wait_for("the landing", Duration::from_secs(120), || !f.link.armed());
    let s = f.rt.snapshot();
    let home = f.truth(&s);
    println!(
        "radio lost: landed and disarmed {:.1?} after the loss, {:.2} m from where it took off",
        lost.elapsed(),
        Vec3::new(home.x, home.y, 0.0).length()
    );
    assert!(s.on_ground && Vec3::new(home.x, home.y, 0.0).length() < 2.0, "landed at {home}");
    assert_eq!(s.motor_commands, [0.0; MAX_ROTORS]);
    f.radio.store(true, Ordering::Relaxed);
    f.check_loop();
}

#[test]
#[ignore = "needs scripts/build-px4.sh"]
fn px4_offboard_long_session() {
    let _one = exclusive();
    let minutes: f32 = std::env::var("OFFBOARD_MINUTES").ok().and_then(|m| m.parse().ok()).unwrap_or(3.0);
    let mut f = Flight::start("long");

    // A circle of 8 m at 2 m/s, 5 m up, flown as a path: the place and the
    // velocity through it, 50 times a second.
    let (radius, speed, height) = (8.0f32, 2.0f32, 5.0f32);
    let rate = speed / radius;
    let on_circle = |t: f32| {
        let a = rate * t;
        (
            Vec3::new(radius * a.cos() - radius, radius * a.sin(), -height),
            Vec3::new(-speed * a.sin(), speed * a.cos(), 0.0),
        )
    };
    let began = Instant::now();
    let lap = std::f32::consts::TAU / rate;
    let (mut sum, mut n, mut worst) = (0.0f64, 0u64, 0.0f32);
    let mut minute = 1;
    while began.elapsed().as_secs_f32() < 60.0 * minutes {
        let t = began.elapsed().as_secs_f32();
        let (at, v) = on_circle(t);
        f.link.set(Setpoint::Track(f.ned_origin + at, v));
        sleep(Duration::from_millis(20));
        // The first lap is for getting onto the circle.
        if t > lap {
            let error = (f.truth(&f.rt.snapshot()) - on_circle(began.elapsed().as_secs_f32()).0).length();
            sum += (error * error) as f64;
            n += 1;
            worst = worst.max(error);
        }
        if t > 60.0 * minute as f32 {
            println!(
                "  {minute} min: {:.2} m off on average (rms), {worst:.2} at most, in {}",
                (sum / n.max(1) as f64).sqrt(),
                mode_name(f.link.mode().unwrap())
            );
            minute += 1;
        }
    }
    let rms = (sum / n as f64).sqrt() as f32;
    let changes = f.link.change_after(began);
    println!(
        "{minutes} min on the circle ({:.0} laps): {rms:.2} m off (rms), {worst:.2} m at most, mode changes: {changes:?}",
        began.elapsed().as_secs_f32() / lap
    );
    assert!(changes.is_none(), "left offboard: {changes:?}");
    assert!(rms < 1.0 && worst < 2.0, "followed the circle {rms:.2} m off (rms), {worst:.2} m at most");
    f.check_loop();

    // Land by command; PX4 disarms by itself after touching down
    // (`COM_DISARM_LAND`, 2 s, after its land detector is sure).
    let (took, _) = f.go_to(Vec3::new(0.0, 0.0, -height));
    println!("back over the start after {took:.1?}");
    f.link.set_mode(LAND);
    wait_for("the landing", Duration::from_secs(40), || f.rt.snapshot().on_ground);
    let down = Instant::now();
    // The motors stop the moment it disarms.
    wait_for("PX4 to disarm by itself", Duration::from_secs(15), || f.rt.snapshot().motor_commands == [0.0; MAX_ROTORS]);
    let after = down.elapsed();
    wait_for("PX4 to say it has disarmed", Duration::from_secs(2), || !f.link.armed());
    println!("landed: disarmed by itself {after:.2?} after touching down");
    assert!(after < Duration::from_secs(6), "disarmed {after:?} after touching down");
    f.link.set(Setpoint::None);

    // Armed again by the program, up to 2 m; the pilot's arm switch on and
    // off stops the motors at once, whatever PX4 is doing.
    f.take_off_in_offboard(2.0);
    f.hub.set_arm_switch(true);
    sleep(Duration::from_millis(500));
    let off = Instant::now();
    f.hub.set_arm_switch(false);
    let stopped = wait_for("the motors to stop", Duration::from_secs(1), || f.rt.snapshot().motor_commands == [0.0; MAX_ROTORS]);
    wait_for("PX4 to disarm", Duration::from_secs(8), || !f.link.armed());
    println!("arm switch off: motors stopped after {stopped:.2?}, PX4 disarmed after {:.1?}", off.elapsed());
    assert!(stopped < Duration::from_millis(100), "motors stopped after {stopped:?}");
}
