//! Video to a ground station (QGroundControl): the on-board camera's
//! picture, H.264 in RTP over UDP, as a digital FPV system would deliver
//! it, through the link of `polot_core::video_link`.
//!
//! ```text
//! frames (RGBA) --encoder thread--> gst-launch-1.0 (x264enc, rtph264pay) --UDP, loopback-->
//!   relay thread: the link drops, delays and stops packets --UDP--> 127.0.0.1:5600
//! ```
//!
//! GStreamer runs as a separate program fed raw frames on its stdin, so
//! nothing here links against it: where it is not installed the stream
//! says so and the game goes on. Its encoder's bitrate cannot be changed
//! from outside once it runs, so each bitrate has an encoder process of
//! its own, started ahead of need and idle until used: stepping to it (or
//! restarting from a keyframe when the link comes back) is switching which
//! process gets the frames. The relay hands the ground station one stream
//! throughout: one SSRC, sequence numbers that only skip where packets
//! were lost, and timestamps from the sim's clock.

use std::collections::{HashMap, VecDeque};
use std::io::{BufRead, BufReader, Write};
use std::net::{SocketAddr, ToSocketAddrs, UdpSocket};
use std::process::{Child, ChildStdin, Command, Stdio};
use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};
use std::sync::mpsc::{sync_channel, Receiver, RecvTimeoutError, SyncSender, TrySendError};
use std::sync::{Arc, Mutex};
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};

use polot_core::glam::Vec3;
use polot_core::video_link::{Link, LinkBudget, Phase, BITRATES_KBPS};
use polot_core::World;

/// Where the stream goes and what it is.
#[derive(Clone, Debug)]
pub struct VideoConfig {
    pub target: SocketAddr,
    pub width: u32,
    pub height: u32,
    pub fps: u32,
    pub budget: LinkBudget,
}

impl VideoConfig {
    /// `udp://host:port`, `host:port` or `:port` (host 127.0.0.1); 5600,
    /// QGroundControl's port, when none is given.
    pub fn parse_target(url: &str) -> Result<SocketAddr, String> {
        let rest = url.trim().trim_start_matches("udp://");
        let rest = if rest.is_empty() { "127.0.0.1:5600".to_owned() } else { rest.to_owned() };
        let with_port = if rest.starts_with(':') {
            format!("127.0.0.1{rest}")
        } else if rest.contains(':') {
            rest
        } else {
            format!("{rest}:5600")
        };
        with_port
            .to_socket_addrs()
            .ok()
            .and_then(|mut a| a.next())
            .ok_or_else(|| format!("not an address to send video to: '{url}' (udp://host:port)"))
    }
}

/// How the stream is doing, for showing.
#[derive(Clone, Debug, Default)]
pub struct VideoStatus {
    /// Why there is no stream, if there is none.
    pub failed: Option<String>,
    /// The encoder element in use, once one is.
    pub encoder: String,
    /// Frames are being encoded and sent.
    pub streaming: bool,
    pub phase: Option<Phase>,
    /// The link is ideal (`VideoStream::set_ideal`), whatever the budget says.
    pub ideal: bool,
    pub signal_dbm: f32,
    pub margin_db: f32,
    pub bitrate_kbps: u32,
    /// Chance of a packet being lost, now.
    pub loss: f32,
    pub latency_ms: f32,
    pub surfaces: u32,
    pub distance_m: f32,
    pub frames_in: u64,
    /// Frames not taken because the encoder had not caught up.
    pub frames_skipped: u64,
    pub packets_sent: u64,
    pub packets_lost: u64,
    pub bytes_sent: u64,
    /// From a frame handed over to its first packet sent on, ms (averaged):
    /// encoding and the air link.
    pub frame_latency_ms: f32,
}

struct Shared {
    stop: AtomicBool,
    status: Mutex<VideoStatus>,
    /// The craft and the home point, world coordinates.
    places: Mutex<(Vec3, Vec3)>,
    /// A margin over the sensitivity to use instead of the world's, dB.
    forced_margin: Mutex<Option<f32>>,
    /// An ideal link instead of the budget's.
    ideal: AtomicBool,
    /// What the link asks of the encoder: a bitrate, and a fresh start
    /// from a keyframe each time this count changes.
    wanted_kbps: AtomicU32,
    wanted_restart: AtomicU32,
    /// The encoder being fed now, by its SSRC.
    active_ssrc: AtomicU32,
    /// The sim time of each frame each encoder (by SSRC) was given, in order.
    times: Mutex<HashMap<u32, Vec<(f64, Instant)>>>,
}

/// A running stream. Dropping it stops everything.
pub struct VideoStream {
    shared: Arc<Shared>,
    frames: SyncSender<(Vec<u8>, f64, Instant)>,
    threads: Vec<JoinHandle<()>>,
    frame_bytes: usize,
}

/// Frames waiting for the encoder at most; more are skipped, so that the
/// game never waits for the encoder.
const QUEUED_FRAMES: usize = 2;
/// How often the link is worked out again, s.
const LINK_PERIOD: f32 = 0.05;
/// The SSRC the ground station sees.
const OUT_SSRC: u32 = 0x504f_4c54;
/// RTP clock for video, Hz.
const RTP_CLOCK: f64 = 90_000.0;

impl VideoStream {
    /// Start streaming; never fails here: what goes wrong shows in `status`.
    /// `world` is what the line of sight to the home point can be blocked by.
    pub fn start(config: VideoConfig, world: Arc<World>) -> Self {
        // An encoder that dies must not take the game with it: writing to
        // its closed pipe is then an error, not the end (as in any Rust
        // program; a library loaded into the game has to ask).
        #[cfg(target_os = "linux")]
        unsafe {
            libc::signal(libc::SIGPIPE, libc::SIG_IGN);
        }
        let shared = Arc::new(Shared {
            stop: AtomicBool::new(false),
            status: Mutex::new(VideoStatus::default()),
            places: Mutex::new((Vec3::ZERO, Vec3::ZERO)),
            forced_margin: Mutex::new(None),
            ideal: AtomicBool::new(false),
            wanted_kbps: AtomicU32::new(BITRATES_KBPS[0]),
            wanted_restart: AtomicU32::new(0),
            active_ssrc: AtomicU32::new(0),
            times: Mutex::new(HashMap::new()),
        });
        let (frames, rx) = sync_channel(QUEUED_FRAMES);
        let frame_bytes = (config.width * config.height * 4) as usize;
        let mut threads = Vec::new();
        match UdpSocket::bind("127.0.0.1:0").and_then(|s| {
            s.set_read_timeout(Some(Duration::from_millis(5)))?;
            let port = s.local_addr()?.port();
            Ok((s, port))
        }) {
            Ok((from_encoder, port)) => {
                let (s, c) = (shared.clone(), config.clone());
                threads.push(
                    thread::Builder::new()
                        .name("polot-video-relay".into())
                        .spawn(move || relay(s, c, world, from_encoder))
                        .expect("spawn video relay"),
                );
                let s = shared.clone();
                threads.push(
                    thread::Builder::new()
                        .name("polot-video-encode".into())
                        .spawn(move || encode(s, config, rx, port))
                        .expect("spawn video encoder"),
                );
            }
            Err(e) => shared.status.lock().unwrap().failed = Some(format!("no local UDP socket: {e}")),
        }
        Self { shared, frames, threads, frame_bytes }
    }

    /// Where the craft and the home point (where the pilot stands, on the
    /// ground) are now.
    pub fn set_places(&self, craft: Vec3, home: Vec3) {
        *self.shared.places.lock().unwrap() = (craft, home);
    }

    /// Hold the link at this margin over the sensitivity, dB, whatever is
    /// in the way (`None`: work it out from the world again). For tests.
    pub fn force_margin(&self, margin_db: Option<f32>) {
        *self.shared.forced_margin.lock().unwrap() = margin_db;
    }

    /// An ideal link (true): full bitrate, nothing lost, the base latency,
    /// whatever the distance and the walls. False: the budget again.
    pub fn set_ideal(&self, on: bool) {
        self.shared.ideal.store(on, Ordering::Relaxed);
    }

    /// Hand over a frame, RGBA rows top to bottom, taken at sim time
    /// `time` s. False if it was skipped (the encoder is behind, or there is
    /// no stream) or is not the size the stream is.
    pub fn push_frame(&self, rgba: Vec<u8>, time: f64) -> bool {
        if rgba.len() != self.frame_bytes {
            return false;
        }
        let taken = match self.frames.try_send((rgba, time, Instant::now())) {
            Ok(()) => true,
            Err(TrySendError::Full(_)) | Err(TrySendError::Disconnected(_)) => false,
        };
        let mut status = self.shared.status.lock().unwrap();
        status.frames_in += 1;
        status.frames_skipped += (!taken) as u64;
        taken
    }

    pub fn status(&self) -> VideoStatus {
        self.shared.status.lock().unwrap().clone()
    }
}

impl Drop for VideoStream {
    fn drop(&mut self) {
        self.shared.stop.store(true, Ordering::Relaxed);
        for t in self.threads.drain(..) {
            let _ = t.join();
        }
    }
}

/// One `gst-launch-1.0` encoding at one bitrate.
struct Encoder {
    child: Child,
    stdin: Option<ChildStdin>,
    ssrc: u32,
    kbps: u32,
    /// The last lines it wrote to stderr.
    said: Arc<Mutex<VecDeque<String>>>,
}

impl Encoder {
    fn said(&self) -> String {
        self.said.lock().unwrap().iter().cloned().collect::<Vec<_>>().join(" / ")
    }

    /// Close its input: it finishes what it has and quits.
    fn retire(mut self) -> (Child, Instant) {
        self.stdin = None;
        (self.child, Instant::now())
    }
}

/// The H.264 encoder elements tried, best first, with their settings for
/// `{kbps}`: low latency (no B-frames, no look-ahead), a keyframe every
/// second so that a picture smeared by lost packets heals.
fn encoder_element(name: &str, kbps: u32, fps: u32) -> String {
    match name {
        "x264enc" => format!(
            "x264enc tune=zerolatency speed-preset=ultrafast bitrate={kbps} key-int-max={fps} vbv-buf-capacity=300"
        ),
        _ => format!(
            "openh264enc bitrate={} gop-size={fps} rate-control=bitrate complexity=low usage-type=camera",
            kbps * 1000
        ),
    }
}
const ENCODERS: [&str; 2] = ["x264enc", "openh264enc"];

/// Whether GStreamer has `element`; Err if GStreamer is not there at all.
fn gst_has(element: &str) -> std::io::Result<bool> {
    Command::new("gst-inspect-1.0")
        .args(["--exists", element])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map(|s| s.success())
}

/// Find an encoder, or say what is missing.
fn probe() -> Result<&'static str, String> {
    for needed in ["rawvideoparse", "videoconvert", "rtph264pay", "udpsink", "fdsrc"] {
        match gst_has(needed) {
            Err(_) => {
                return Err("GStreamer not found (gst-launch-1.0 and gst-inspect-1.0 on the PATH; see docs/autonomy.md, \"Video to QGroundControl\")".into())
            }
            Ok(false) => return Err(format!("GStreamer has no '{needed}' (install its base and good plugins)")),
            Ok(true) => {}
        }
    }
    ENCODERS
        .into_iter()
        .find(|e| gst_has(e).unwrap_or(false))
        .ok_or_else(|| "GStreamer has no H.264 encoder (x264enc from gst-plugins-ugly, or openh264enc)".into())
}

fn spawn_encoder(config: &VideoConfig, element: &str, kbps: u32, ssrc: u32, port: u16) -> std::io::Result<Encoder> {
    let pipeline = format!(
        "fdsrc fd=0 blocksize={bytes} ! rawvideoparse width={w} height={h} format=rgba framerate={fps}/1 \
         ! videoconvert ! video/x-raw,format=I420 ! {enc} \
         ! rtph264pay config-interval=1 pt=96 mtu=1200 ssrc={ssrc} timestamp-offset=0 \
         ! udpsink host=127.0.0.1 port={port} sync=false async=false",
        bytes = config.width * config.height * 4,
        w = config.width,
        h = config.height,
        fps = config.fps,
        enc = encoder_element(element, kbps, config.fps),
    );
    let mut child = Command::new("gst-launch-1.0")
        .arg("-q")
        .args(pipeline.split_whitespace())
        .stdin(Stdio::piped())
        .stdout(Stdio::null())
        .stderr(Stdio::piped())
        .spawn()?;
    let said = Arc::new(Mutex::new(VecDeque::new()));
    if let Some(err) = child.stderr.take() {
        let said = said.clone();
        thread::spawn(move || {
            for line in BufReader::new(err).lines().map_while(Result::ok) {
                let mut s = said.lock().unwrap();
                s.push_back(line);
                if s.len() > 4 {
                    s.pop_front();
                }
            }
        });
    }
    Ok(Encoder { stdin: child.stdin.take(), child, ssrc, kbps, said })
}

/// The encoder thread: keeps an encoder running at the bitrate the link
/// wants (and idle ones ready at the bitrates next to it) and feeds it.
fn encode(shared: Arc<Shared>, config: VideoConfig, frames: Receiver<(Vec<u8>, f64, Instant)>, port: u16) {
    let fail = |why: String| {
        let mut status = shared.status.lock().unwrap();
        status.failed = Some(why);
        status.streaming = false;
    };
    let element = match probe() {
        Ok(e) => e,
        Err(why) => return fail(why),
    };
    shared.status.lock().unwrap().encoder = element.to_owned();
    let mut next_ssrc = 1u32;
    let mut active: Option<Encoder> = None;
    let mut spares: Vec<Encoder> = Vec::new();
    let mut retiring: Vec<(Child, Instant)> = Vec::new();
    let mut restarts_seen = shared.wanted_restart.load(Ordering::Relaxed);
    let mut failures = 0;
    let mut sent_to_active = 0usize;
    while !shared.stop.load(Ordering::Relaxed) {
        let frame = match frames.recv_timeout(Duration::from_millis(50)) {
            Ok(f) => Some(f),
            Err(RecvTimeoutError::Timeout) => None,
            Err(RecvTimeoutError::Disconnected) => break,
        };
        let kbps = shared.wanted_kbps.load(Ordering::Relaxed);
        let restart = shared.wanted_restart.load(Ordering::Relaxed);
        let fresh = restart != restarts_seen;
        if active.as_ref().is_none_or(|a| a.kbps != kbps) || fresh {
            restarts_seen = restart;
            // A spare at that bitrate if there is one (it starts with a
            // keyframe, like any new encoder), else a new one.
            let next = match spares.iter().position(|e| e.kbps == kbps) {
                Some(i) => Ok(spares.swap_remove(i)),
                None => {
                    next_ssrc += 1;
                    spawn_encoder(&config, element, kbps, next_ssrc, port)
                }
            };
            match next {
                Ok(e) => {
                    shared.times.lock().unwrap().insert(e.ssrc, Vec::new());
                    shared.active_ssrc.store(e.ssrc, Ordering::Relaxed);
                    if let Some(old) = active.replace(e) {
                        retiring.push(old.retire());
                    }
                    sent_to_active = 0;
                }
                Err(e) => return fail(format!("could not start gst-launch-1.0: {e}")),
            }
        }
        // Spares at the bitrates either side and at this one (for a restart
        // from a keyframe), one started per turn so as not to stall.
        let tier = BITRATES_KBPS.iter().position(|&b| b == kbps).unwrap_or(0);
        let wanted: Vec<u32> = [tier.checked_sub(1), Some(tier), Some(tier + 1)]
            .into_iter()
            .flatten()
            .filter_map(|t| BITRATES_KBPS.get(t).copied())
            .collect();
        spares.retain_mut(|e| {
            let keep = wanted.contains(&e.kbps);
            if !keep {
                let _ = e.child.kill();
                let _ = e.child.wait();
            }
            keep
        });
        if let Some(&missing) = wanted.iter().find(|&&b| !spares.iter().any(|e| e.kbps == b)) {
            next_ssrc += 1;
            if let Ok(e) = spawn_encoder(&config, element, missing, next_ssrc, port) {
                spares.push(e);
            }
        }
        retiring.retain_mut(|(child, since)| {
            if matches!(child.try_wait(), Ok(Some(_))) {
                return false;
            }
            if since.elapsed() > Duration::from_secs(2) {
                let _ = child.kill();
                let _ = child.wait();
                return false;
            }
            true
        });
        let Some((rgba, time, pushed)) = frame else { continue };
        let Some(enc) = active.as_mut() else { continue };
        shared.times.lock().unwrap().entry(enc.ssrc).or_default().push((time, pushed));
        let written = enc.stdin.as_mut().map(|s| s.write_all(&rgba));
        if let Some(Err(e)) = written {
            // It died: say why, and start another (unless they all do).
            thread::sleep(Duration::from_millis(100));
            let said = enc.said();
            failures += 1;
            if failures >= 3 || sent_to_active == 0 {
                fail(format!("the encoder stopped ({e}): {said}"));
                break;
            }
            if let Some(old) = active.take() {
                retiring.push(old.retire());
            }
            continue;
        }
        sent_to_active += 1;
        shared.status.lock().unwrap().streaming = true;
    }
    for mut e in spares.into_iter().chain(active) {
        let _ = e.child.kill();
        let _ = e.child.wait();
    }
    for (mut child, _) in retiring {
        let _ = child.kill();
        let _ = child.wait();
    }
}

/// The relay thread: the link between the craft and the ground station.
fn relay(shared: Arc<Shared>, config: VideoConfig, world: Arc<World>, from_encoder: UdpSocket) {
    let out = match UdpSocket::bind(if config.target.is_ipv4() { "0.0.0.0:0" } else { "[::]:0" }) {
        Ok(s) => s,
        Err(e) => {
            shared.status.lock().unwrap().failed = Some(format!("no UDP socket to send from: {e}"));
            return;
        }
    };
    let seed = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_or(1, |d| d.as_nanos() as u64);
    let mut link = Link::new(config.budget.clone(), seed);
    let mut last_link = Instant::now() - Duration::from_secs(1);
    let mut restarts = 0u32;
    // Packets on their way, when they are due, and for the first packet of
    // each frame when that frame was handed over.
    let mut queue: VecDeque<(Instant, Vec<u8>, Option<Instant>)> = VecDeque::new();
    let mut last_ts_seen: Option<u32> = None;
    let mut frame_latency_ms = 0.0f32;
    let mut last_due = Instant::now();
    let mut seq: u16 = 0;
    // The encoder whose packets are passed on: the one being fed, once its
    // first packet is here; till then the one before, finishing.
    let mut current_ssrc = 0u32;
    let mut last_time = 0.0f64;
    let mut buf = vec![0u8; 65536];
    let (mut sent, mut lost, mut bytes) = (0u64, 0u64, 0u64);
    let ts_step = RTP_CLOCK / config.fps as f64;
    while !shared.stop.load(Ordering::Relaxed) {
        let now = Instant::now();
        let dt = now.duration_since(last_link).as_secs_f32();
        if dt >= LINK_PERIOD {
            last_link = now;
            let (craft, home) = *shared.places.lock().unwrap();
            let forced = *shared.forced_margin.lock().unwrap();
            let (path_dbm, surfaces) = match forced {
                Some(m) => (link.budget.sensitivity_dbm + m, 0),
                None => link.budget.signal_in(&world, craft, home),
            };
            let ideal = shared.ideal.load(Ordering::Relaxed);
            if ideal != link.is_ideal() {
                link.set_ideal(ideal);
            }
            link.advance(dt.min(0.5), path_dbm, forced.is_none());
            shared.wanted_kbps.store(link.bitrate_kbps(), Ordering::Relaxed);
            if link.reacquired != restarts {
                restarts = link.reacquired;
                shared.wanted_restart.fetch_add(1, Ordering::Relaxed);
            }
            let mut status = shared.status.lock().unwrap();
            status.phase = Some(link.phase);
            status.ideal = link.is_ideal();
            status.signal_dbm = link.signal_dbm;
            status.margin_db = link.margin_db();
            status.bitrate_kbps = link.bitrate_kbps();
            status.loss = if link.is_up() { link.grade.loss } else { 1.0 };
            status.latency_ms = link.grade.latency_ms;
            status.surfaces = surfaces;
            status.distance_m = craft.distance(home + Vec3::Y * link.budget.home_antenna_m);
            status.packets_sent = sent;
            status.packets_lost = lost;
            status.bytes_sent = bytes;
            status.frame_latency_ms = frame_latency_ms;
        }
        // Packets whose time has come.
        while queue.front().is_some_and(|(due, _, _)| *due <= now) {
            let (_, packet, pushed) = queue.pop_front().unwrap();
            if let Some(pushed) = pushed {
                let ms = now.saturating_duration_since(pushed).as_secs_f32() * 1000.0;
                frame_latency_ms += 0.1 * (ms - frame_latency_ms);
            }
            if out.send_to(&packet, config.target).is_ok() {
                sent += 1;
                bytes += packet.len() as u64;
            }
        }
        let wait = queue
            .front()
            .map(|(due, _, _)| due.saturating_duration_since(now))
            .unwrap_or(Duration::from_millis(5))
            .clamp(Duration::from_micros(200), Duration::from_millis(5));
        let _ = from_encoder.set_read_timeout(Some(wait));
        let Ok(n) = from_encoder.recv(&mut buf) else { continue };
        if n < 12 || buf[0] >> 6 != 2 {
            continue;
        }
        let packet = &mut buf[..n];
        let ssrc = u32::from_be_bytes([packet[8], packet[9], packet[10], packet[11]]);
        if ssrc == shared.active_ssrc.load(Ordering::Relaxed) {
            current_ssrc = ssrc;
        } else if ssrc != current_ssrc {
            continue;
        }
        let ts = u32::from_be_bytes([packet[4], packet[5], packet[6], packet[7]]);
        let index = ((ts as f64 + ts_step / 2.0) / ts_step) as usize;
        let mut pushed = None;
        if let Some(&(t, at)) = shared.times.lock().unwrap().get(&ssrc).and_then(|v| v.get(index)) {
            last_time = t;
            if last_ts_seen != Some(ts) {
                pushed = Some(at);
            }
        }
        last_ts_seen = Some(ts);
        seq = seq.wrapping_add(1);
        if link.drop_packet() {
            lost += 1;
            continue;
        }
        packet[2..4].copy_from_slice(&seq.to_be_bytes());
        packet[4..8].copy_from_slice(&((last_time * RTP_CLOCK).round() as u64 as u32).to_be_bytes());
        packet[8..12].copy_from_slice(&OUT_SSRC.to_be_bytes());
        // A poorer link takes longer; packets never overtake each other.
        let due = (Instant::now() + Duration::from_secs_f32(link.grade.latency_ms / 1000.0)).max(last_due);
        last_due = due;
        queue.push_back((due, packet.to_vec(), pushed));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn targets() {
        assert_eq!(VideoConfig::parse_target("udp://127.0.0.1:5600").unwrap(), "127.0.0.1:5600".parse().unwrap());
        assert_eq!(VideoConfig::parse_target("").unwrap(), "127.0.0.1:5600".parse().unwrap());
        assert_eq!(VideoConfig::parse_target(":5700").unwrap(), "127.0.0.1:5700".parse().unwrap());
        assert_eq!(VideoConfig::parse_target("10.0.0.2").unwrap(), "10.0.0.2:5600".parse().unwrap());
        assert!(VideoConfig::parse_target("udp://nowhere.invalid:x").is_err());
    }

    /// Frames in, one RTP stream out with the sim's timestamps; a poor link
    /// steps the bitrate down and loses packets, a lost one sends nothing.
    /// Needs GStreamer with x264enc: `cargo test -p polot-runtime video -- --ignored`.
    #[test]
    #[ignore]
    fn streams_through_gstreamer() {
        let ground = UdpSocket::bind("127.0.0.1:0").unwrap();
        ground.set_read_timeout(Some(Duration::from_millis(20))).unwrap();
        let config = VideoConfig {
            target: ground.local_addr().unwrap(),
            width: 320,
            height: 240,
            fps: 30,
            budget: LinkBudget::default(),
        };
        let stream = VideoStream::start(config, Arc::new(World::flat_ground()));
        stream.set_places(Vec3::new(0.0, 20.0, -100.0), Vec3::ZERO);
        let mut packets: Vec<Vec<u8>> = Vec::new();
        let mut buf = [0u8; 2048];
        let mut run = |stream: &VideoStream, from: usize, frames: usize, packets: &mut Vec<Vec<u8>>| {
            for i in from..from + frames {
                // Something that moves, so that every frame costs bits.
                let rgba: Vec<u8> = (0..320 * 240 * 4).map(|p| ((p / 4 + i * 7) % 251) as u8 ^ (p as u8)).collect();
                stream.push_frame(rgba, i as f64 / 30.0);
                let until = Instant::now() + Duration::from_millis(33);
                while Instant::now() < until {
                    if let Ok(n) = ground.recv(&mut buf) {
                        packets.push(buf[..n].to_vec());
                    }
                }
            }
        };
        run(&stream, 0, 60, &mut packets);
        let status = stream.status();
        assert!(status.failed.is_none(), "{:?}", status.failed);
        assert!(packets.len() > 60, "{} packets", packets.len());
        assert_eq!(status.bitrate_kbps, 25_000);
        let ts = |p: &[u8]| u32::from_be_bytes([p[4], p[5], p[6], p[7]]);
        let seq = |p: &[u8]| u16::from_be_bytes([p[2], p[3]]);
        assert!(packets.iter().all(|p| p[8..12] == OUT_SSRC.to_be_bytes()));
        assert!(packets.windows(2).all(|w| ts(&w[1]) >= ts(&w[0]) && seq(&w[1]) == seq(&w[0]).wrapping_add(1)));
        // Timestamps are the frames' times at 90 kHz.
        assert!(packets.iter().all(|p| ts(p) % 3000 == 0));
        // The edge of the range: a low rate, and packets lost.
        stream.force_margin(Some(2.0));
        packets.clear();
        run(&stream, 60, 60, &mut packets);
        let status = stream.status();
        assert_eq!(status.bitrate_kbps, 1_000);
        assert!(status.packets_lost > 0);
        let gaps = packets.windows(2).filter(|w| seq(&w[1]) != seq(&w[0]).wrapping_add(1)).count();
        assert!(gaps > 0);
        // Gone: nothing at all.
        stream.force_margin(Some(-10.0));
        run(&stream, 120, 5, &mut Vec::new());
        packets.clear();
        run(&stream, 125, 20, &mut packets);
        assert!(packets.is_empty(), "{}", packets.len());
        // An ideal link, still far out of reach: full rate, nothing lost.
        // (Taken up at the link's next turn, within 50 ms.)
        stream.set_ideal(true);
        run(&stream, 145, 3, &mut Vec::new());
        packets.clear();
        let lost_before = stream.status().packets_lost;
        run(&stream, 148, 27, &mut packets);
        let status = stream.status();
        assert!(status.ideal);
        assert_eq!((status.phase, status.bitrate_kbps), (Some(Phase::Up), 25_000));
        assert_eq!(status.packets_lost, lost_before);
        assert!(packets.len() > 30, "{}", packets.len());
        assert!(packets.windows(2).all(|w| seq(&w[1]) == seq(&w[0]).wrapping_add(1)));
        // Realistic again: gone again.
        stream.set_ideal(false);
        run(&stream, 175, 5, &mut Vec::new());
        packets.clear();
        run(&stream, 180, 10, &mut packets);
        assert!(packets.is_empty(), "{}", packets.len());
        assert_eq!(stream.status().phase, Some(Phase::Lost));
        // Back: after the receiver locks on again, from a keyframe (SPS, 7).
        stream.force_margin(Some(30.0));
        packets.clear();
        run(&stream, 190, 45, &mut packets);
        assert!(!packets.is_empty());
        let nal = |p: &[u8]| p[12] & 31;
        let first_sps = packets.iter().position(|p| nal(p) == 7).expect("an SPS");
        assert!(first_sps < 10, "{first_sps}");
        // A spare encoder, idle until now, still says which frame is which.
        let frames: Vec<u32> = packets.iter().map(|p| ts(p) / 3000).collect();
        assert!(frames.windows(2).all(|w| w[1] >= w[0]));
        assert!(frames.iter().all(|&f| (195..235).contains(&f)), "{frames:?}");
        assert!(frames.last().unwrap() - frames[first_sps] > 10, "{frames:?}");
    }
}
