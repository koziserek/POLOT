//! `VideoLink`: the on-board camera's picture to a ground station, through
//! a simulated digital FPV link (see `polot_runtime::video`).

use godot::prelude::*;
use polot_core::glam::Vec3;
use polot_core::video_link::{LinkBudget, Phase, DEFAULT_PRESET, PRESETS};
use polot_runtime::video::{VideoConfig, VideoStream};

use crate::Drone;

/// Streams frames handed to it as H.264 over RTP/UDP (what QGroundControl's
/// "UDP h.264 Video Stream" takes), degraded by the link from the craft to
/// the home point. `video_feed.gd` renders the frames and hands them over.
#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct VideoLink {
    stream: Option<VideoStream>,
    drone: Option<Gd<Drone>>,
    width: u32,
    height: u32,
    fps: u32,
    target: String,
    /// Why there is no stream, if it could not even start.
    error: String,
    /// The sim's clock goes back to 0 when the sim restarts; the stream's
    /// must not.
    last_sim: f64,
    offset: f64,
    /// The radios (`video_link::PRESETS`), "" for the default.
    range: String,
    /// The link is ideal (F6), not the budget's.
    ideal: bool,
}

#[godot_api]
impl VideoLink {
    /// Start sending `width` x `height` frames at `fps` to `target`
    /// (`udp://host:port`), seen from `drone`. Returns what went wrong, or
    /// "" (GStreamer missing shows later, in `status_line`).
    #[func]
    fn start(&mut self, target: GString, drone: Gd<Drone>, width: i32, height: i32, fps: i32) -> GString {
        self.stream = None;
        let addr = match VideoConfig::parse_target(&target.to_string()) {
            Ok(a) => a,
            Err(e) => {
                self.error = e.clone();
                return GString::from(e.as_str());
            }
        };
        let world = drone.bind().world.clone();
        self.drone = Some(drone);
        (self.width, self.height, self.fps) = (width.max(16) as u32, height.max(16) as u32, fps.clamp(1, 120) as u32);
        self.target = addr.to_string();
        self.error.clear();
        let config = VideoConfig {
            target: addr,
            width: self.width,
            height: self.height,
            fps: self.fps,
            budget: LinkBudget::preset(&self.range).unwrap_or_default(),
        };
        let stream = VideoStream::start(config, world);
        stream.set_ideal(self.ideal);
        self.stream = Some(stream);
        GString::new()
    }

    /// Which radios the link is made of, one of `range_names` (before
    /// `start`). False if there is no such preset: the stock one then.
    #[func]
    fn set_range(&mut self, preset: GString) -> bool {
        let name = preset.to_string();
        let known = LinkBudget::preset(&name).is_some();
        self.range = if known { name } else { DEFAULT_PRESET.to_owned() };
        known
    }

    #[func]
    fn get_range(&self) -> GString {
        GString::from(if self.range.is_empty() { DEFAULT_PRESET } else { self.range.as_str() })
    }

    /// The presets' names, and what each is (`describe_range`).
    #[func]
    fn range_names() -> PackedStringArray {
        PRESETS.iter().map(|(n, _)| GString::from(*n)).collect()
    }

    /// What the preset `name` is, with how far it reaches in the open
    /// (the craft 50 m up).
    #[func]
    fn describe_range(name: GString) -> GString {
        let name = name.to_string();
        let Some(budget) = LinkBudget::preset(&name) else { return GString::new() };
        let what = PRESETS.iter().find(|(n, _)| *n == name).map_or("", |(_, w)| *w);
        // To the half km, or beyond 10 km to the 5 km.
        let km = budget.range_m(50.0) / 1000.0;
        let km = if km < 10.0 { (km * 2.0).round() / 2.0 } else { (km / 5.0).round() * 5.0 };
        GString::from(format!("{what}: about {km} km in the open").as_str())
    }

    /// An ideal link (true): full bitrate, nothing lost, whatever the
    /// distance and the walls. False: the link budget decides.
    #[func]
    fn set_ideal(&mut self, on: bool) {
        self.ideal = on;
        if let Some(s) = &self.stream {
            s.set_ideal(on);
        }
    }

    #[func]
    fn is_ideal(&self) -> bool {
        self.ideal
    }

    #[func]
    fn stop(&mut self) {
        self.stream = None;
    }

    /// The sim time, s, going on from where it was when the sim restarts.
    /// -1 while the sim is paused: no new frames then.
    #[func]
    fn media_time(&mut self) -> f64 {
        let Some(drone) = &self.drone else { return -1.0 };
        let Some(last) = drone.bind().last else { return -1.0 };
        if last.paused {
            return -1.0;
        }
        if last.sim_time + self.offset < self.last_sim {
            self.offset = self.last_sim - last.sim_time + 1.0 / self.fps.max(1) as f64;
        }
        self.last_sim = last.sim_time + self.offset;
        self.last_sim
    }

    /// Where the craft and the home point (on the ground, where the pilot
    /// stands) are.
    #[func]
    fn set_places(&self, craft: Vector3, home: Vector3) {
        if let Some(s) = &self.stream {
            s.set_places(Vec3::new(craft.x, craft.y, craft.z), Vec3::new(home.x, home.y, home.z));
        }
    }

    /// A frame (RGBA8, `width` x `height`), taken at `time` (`media_time`).
    #[func]
    fn push_frame(&self, rgba: PackedByteArray, time: f64) -> bool {
        self.stream.as_ref().is_some_and(|s| s.push_frame(rgba.to_vec(), time))
    }

    /// Hold the link at `margin_db` over the receiver's sensitivity
    /// whatever is in the way; NaN gives it back to the world. For tests.
    #[func]
    fn force_margin(&self, margin_db: f32) {
        if let Some(s) = &self.stream {
            s.force_margin((!margin_db.is_nan()).then_some(margin_db));
        }
    }

    /// One line for the flight readout.
    #[func]
    fn status_line(&self) -> GString {
        let Some(stream) = &self.stream else {
            return GString::from(format!("video off: {}", self.error).as_str());
        };
        let s = stream.status();
        let line = if let Some(why) = &s.failed {
            format!("video off: {why}")
        } else if s.phase.is_none() || !s.streaming {
            format!("video to {}: starting {}", self.target, s.encoder)
        } else {
            let shape = format!("{}p{}", self.height, self.fps);
            match s.phase.unwrap() {
                Phase::Up => {
                    let mut l = format!(
                        "video {shape} {} Mbit/s, signal {:.0} dBm",
                        fmt_mbit(s.bitrate_kbps),
                        s.signal_dbm
                    );
                    if s.ideal {
                        l += " (ideal link, F6)";
                    }
                    if s.loss > 0.0005 {
                        l += &format!(", {:.1}% lost", s.loss * 100.0);
                    }
                    l
                }
                Phase::Lost => format!("video LOST, signal {:.0} dBm", s.signal_dbm),
                Phase::Reacquiring(_) => format!("video reacquiring, signal {:.0} dBm", s.signal_dbm),
            }
        };
        GString::from(line.as_str())
    }

    /// Everything about the stream, for scripts and tests.
    #[func]
    fn get_stats(&self) -> VarDictionary {
        let mut d = VarDictionary::new();
        let Some(stream) = &self.stream else { return d };
        let s = stream.status();
        d.set("failed", s.failed.clone().unwrap_or_default());
        d.set("encoder", s.encoder.clone());
        d.set("streaming", s.streaming);
        d.set(
            "phase",
            match s.phase {
                None => "starting",
                Some(Phase::Up) => "up",
                Some(Phase::Lost) => "lost",
                Some(Phase::Reacquiring(_)) => "reacquiring",
            },
        );
        d.set("ideal", s.ideal);
        d.set("signal_dbm", s.signal_dbm);
        d.set("margin_db", s.margin_db);
        d.set("bitrate_kbps", s.bitrate_kbps as i64);
        d.set("loss", s.loss);
        d.set("latency_ms", s.latency_ms);
        d.set("surfaces", s.surfaces as i64);
        d.set("distance_m", s.distance_m);
        d.set("frames_in", s.frames_in as i64);
        d.set("frames_skipped", s.frames_skipped as i64);
        d.set("packets_sent", s.packets_sent as i64);
        d.set("packets_lost", s.packets_lost as i64);
        d.set("bytes_sent", s.bytes_sent as i64);
        d.set("frame_latency_ms", s.frame_latency_ms);
        d
    }
}

fn fmt_mbit(kbps: u32) -> String {
    if kbps % 1000 == 0 {
        format!("{}", kbps / 1000)
    } else {
        format!("{:.1}", kbps as f32 / 1000.0)
    }
}
