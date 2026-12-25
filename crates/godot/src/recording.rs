//! A flight read back from its log (`polot_runtime::flight_log`), for the
//! game to show again: `Drone.show_moment` draws the craft from it.

use godot::prelude::*;
use polot_runtime::flight_log::{self, Recording};
use polot_runtime::pair_log::{self, PairLog, PairRecording};

#[derive(GodotClass)]
#[class(no_init, base=RefCounted)]
pub struct FlightRecording {
    pub recording: Recording,
    /// Why the log could not be read, or empty.
    error: String,
}

fn about(pairs: &[(String, String)]) -> VarDictionary {
    let mut d = VarDictionary::new();
    for (key, value) in pairs {
        d.set(key.as_str(), value.as_str());
    }
    d
}

#[godot_api]
impl FlightRecording {
    /// The flight log at `path`, read whole. Always a recording: one that
    /// could not be read has no rows and says why (`error`).
    #[func]
    fn open(path: GString) -> Gd<FlightRecording> {
        let (recording, error) = match Recording::read(std::path::Path::new(&path.to_string())) {
            Ok(recording) => (recording, String::new()),
            Err(why) => (Recording::default(), why),
        };
        Gd::from_object(FlightRecording { recording, error })
    }

    #[func]
    fn error(&self) -> GString {
        GString::from(self.error.as_str())
    }

    /// What the log's first line says of the flight: each key and its
    /// value, as text. Empty of a log from before it said anything.
    #[func]
    fn about(&self) -> VarDictionary {
        about(&self.recording.about)
    }

    /// How long the flight is, s; its moments are counted from 0 to this,
    /// on through every reset.
    #[func]
    fn length(&self) -> f64 {
        self.recording.length()
    }

    #[func]
    fn rows(&self) -> i64 {
        self.recording.samples.len() as i64
    }

    /// The sim's clock at the first row, s.
    #[func]
    fn clock_at_start(&self) -> f64 {
        self.recording.clock_at_start
    }

    /// The moment of the first row, s: 0 of a flight alone; of a craft of
    /// a pair (`FlightPair`), how long after the pair's first row.
    #[func]
    fn begins(&self) -> f64 {
        self.recording.samples.first().map_or(0.0, |s| s.time)
    }

    /// How many rotors the craft has.
    #[func]
    fn rotors(&self) -> i64 {
        self.recording.rotors as i64
    }

    /// The rotors' speeds at `time`, rad/s, and where the control surfaces
    /// stand, -1..1 (as `Drone.get_rotor_speeds` and `get_surfaces`): for
    /// a model that is drawn without a `Drone` node.
    #[func]
    fn rotor_speeds_at(&self, time: f64) -> PackedFloat32Array {
        let Some(sample) = self.recording.at(time) else { return PackedFloat32Array::new() };
        PackedFloat32Array::from(&sample.state.rotor_speed[..self.recording.rotors.min(polot_core::MAX_ROTORS)])
    }

    #[func]
    fn surfaces_at(&self, time: f64) -> PackedFloat32Array {
        let Some(sample) = self.recording.at(time) else { return PackedFloat32Array::new() };
        PackedFloat32Array::from(&sample.surfaces[..])
    }

    /// The flight controller that flew it.
    #[func]
    fn controller(&self) -> GString {
        GString::from(self.recording.controller.as_str())
    }

    /// Whether the log has the attitude whole; if not it is put together
    /// from bank, pitch and heading, to a tenth of a degree.
    #[func]
    fn exact_attitude(&self) -> bool {
        self.recording.exact_attitude
    }

    /// When the pilot marked a moment.
    #[func]
    fn marks(&self) -> PackedFloat64Array {
        self.recording.marks.iter().map(|(t, _)| *t).collect()
    }

    /// When the craft was put back on its pad.
    #[func]
    fn resets(&self) -> PackedFloat64Array {
        self.recording.resets.iter().copied().collect()
    }

    /// The notes the game made during the flight, and when each was made.
    #[func]
    fn notes(&self) -> PackedStringArray {
        self.recording.notes.iter().map(|(_, n)| GString::from(n.as_str())).collect()
    }

    #[func]
    fn note_times(&self) -> PackedFloat64Array {
        self.recording.notes.iter().map(|(t, _)| *t).collect()
    }

    /// Where the craft is at `time`, and how it is turned.
    #[func]
    fn pose_at(&self, time: f64) -> Transform3D {
        let Some(sample) = self.recording.at(time) else { return Transform3D::IDENTITY };
        let (q, p) = (sample.state.rotation, sample.state.position);
        Transform3D::new(Basis::from_quaternion(Quaternion::new(q.x, q.y, q.z, q.w)), Vector3::new(p.x, p.y, p.z))
    }

    /// The rows the path is drawn from: one every `every` seconds or so,
    /// and both sides of every reset.
    fn path_rows(&self, every: f64) -> impl Iterator<Item = &flight_log::Sample> {
        let mut due = f64::NEG_INFINITY;
        let last = self.recording.samples.len().saturating_sub(1);
        let samples = &self.recording.samples;
        samples.iter().enumerate().filter_map(move |(i, s)| {
            let around_reset = s.put || samples.get(i + 1).is_some_and(|next| next.put);
            (s.time >= due || around_reset || i == last).then(|| {
                due = s.time + every;
                s
            })
        })
    }

    /// The whole path flown, a point every `every` seconds or so (and both
    /// sides of every reset): for drawing it as a line or on a map.
    /// `path_times` and `path_speeds` (m/s) have a number for each point.
    #[func]
    fn path(&self, every: f64) -> PackedVector3Array {
        self.path_rows(every).map(|s| Vector3::new(s.state.position.x, s.state.position.y, s.state.position.z)).collect()
    }

    #[func]
    fn path_times(&self, every: f64) -> PackedFloat64Array {
        self.path_rows(every).map(|s| s.time).collect()
    }

    #[func]
    fn path_speeds(&self, every: f64) -> PackedFloat32Array {
        self.path_rows(every).map(|s| s.state.velocity.length()).collect()
    }

    /// The path's points as a GPS would have them, where the maps' origin
    /// is on the earth (`polot_runtime::frames`): latitude, longitude
    /// (degrees) and height above sea level (m) for each, one after another.
    #[func]
    fn path_on_earth(&self, every: f64) -> PackedFloat64Array {
        self.path_rows(every)
            .flat_map(|s| {
                let (latitude, longitude, altitude) = polot_runtime::frames::geodetic(s.state.position);
                [latitude, longitude, altitude]
            })
            .collect()
    }

    /// What the log at `path` says of itself, for a list of flights,
    /// without reading it whole where its last line says it: `about` (as
    /// `about()`), `length` (s), `marks`, and `notes`, the last note of
    /// each kind. Empty if the file is not a flight log.
    #[func]
    fn summary(path: GString) -> VarDictionary {
        let mut d = VarDictionary::new();
        if let Some(summary) = flight_log::summary(std::path::Path::new(&path.to_string())) {
            d.set("about", &about(&summary.about));
            d.set("length", summary.length());
            d.set("marks", summary.marks as i64);
            let notes: PackedStringArray = summary.notes.iter().map(|n| GString::from(n.as_str())).collect();
            d.set("notes", &notes);
        }
        d
    }
}

/// A flight of two craft read back from its pair log
/// (`polot_runtime::pair_log`): each craft is a `FlightRecording` on the
/// pair's clock, which `Drone.show_moment` and a replay take as they take
/// a flight alone; what happened between them is its events.
#[derive(GodotClass)]
#[class(no_init, base=RefCounted)]
pub struct FlightPair {
    pair: PairRecording,
    craft: [Gd<FlightRecording>; 2],
    /// The file's text, for a single log to be made of either craft.
    path: String,
    error: String,
}

#[godot_api]
impl FlightPair {
    /// The pair log at `path`, read whole. Always a pair: one that could
    /// not be read has no rows and says why (`error`).
    #[func]
    fn open(path: GString) -> Gd<FlightPair> {
        let path = path.to_string();
        let (pair, error) = match PairRecording::read(std::path::Path::new(&path)) {
            Ok(pair) => (pair, String::new()),
            Err(why) => (PairRecording::default(), why),
        };
        let craft = [0, 1].map(|i| Gd::from_object(FlightRecording { recording: pair.craft[i].clone(), error: error.clone() }));
        Gd::from_object(FlightPair { pair, craft, path, error })
    }

    #[func]
    fn error(&self) -> GString {
        GString::from(self.error.as_str())
    }

    /// What the log's first line says of the flight.
    #[func]
    fn about(&self) -> VarDictionary {
        about(&self.pair.about)
    }

    /// How long the flight is, s: to the last row of either craft.
    #[func]
    fn length(&self) -> f64 {
        self.pair.length()
    }

    /// The pair's clock at the first row, s.
    #[func]
    fn clock_at_start(&self) -> f64 {
        self.pair.clock_at_start
    }

    /// Craft `which` (0 or 1) as a recording of its own, on the pair's
    /// clock; its `notes` are its player's race.
    #[func]
    fn craft(&self, which: i64) -> Gd<FlightRecording> {
        self.craft[which.clamp(0, 1) as usize].clone()
    }

    /// The moments of the events of `kind` ("": of every kind), s, and
    /// what each says: its `key=value` words (of every kind: its kind
    /// first).
    #[func]
    fn event_times(&self, kind: GString) -> PackedFloat64Array {
        let kind = kind.to_string();
        self.pair.events.iter().filter(|e| kind.is_empty() || e.kind == kind).map(|e| e.time).collect()
    }

    #[func]
    fn events(&self, kind: GString) -> PackedStringArray {
        let kind = kind.to_string();
        self.pair
            .events
            .iter()
            .filter(|e| kind.is_empty() || e.kind == kind)
            .map(|e| if kind.is_empty() { GString::from(format!("{} {}", e.kind, e.text).as_str()) } else { GString::from(e.text.as_str()) })
            .collect()
    }

    /// The last event of `kind` at or before `time`, as a dictionary of
    /// its words, with "at" the moment it was noted; empty if there is
    /// none yet. `player` 1 or 2: of that player (`p=`); 0: whoever.
    #[func]
    fn state_at(&self, kind: GString, player: i64, time: f64) -> VarDictionary {
        let mut d = VarDictionary::new();
        let whose = (1..=2).contains(&player).then_some(player as usize);
        if let Some(event) = self.pair.state_at(&kind.to_string(), whose, time) {
            for (key, value) in event.text.split(' ').filter_map(|w| w.split_once('=')) {
                d.set(key, value);
            }
            d.set("at", event.time);
        }
        d
    }

    /// Write craft `which` (0 or 1) as a single flight log of its own to
    /// `to`, for whatever reads those. Why it could not be, or empty.
    #[func]
    fn write_single(&self, which: i64, to: GString) -> GString {
        let done = std::fs::read(&self.path)
            .map_err(|e| e.to_string())
            .and_then(|text| pair_log::single_from_pair(&String::from_utf8_lossy(&text), which.clamp(0, 1) as usize))
            .and_then(|single| std::fs::write(to.to_string(), single).map_err(|e| e.to_string()));
        GString::from(done.err().unwrap_or_default().as_str())
    }

    /// What the pair log at `path` says of itself, for a list of flights,
    /// without reading it whole where its last line says it: `about`,
    /// `length` (s), `marks` (of both pilots), and `notes`, the last
    /// `match`, `race` and `tow` events. Empty if the file is not a pair
    /// log.
    #[func]
    fn summary(path: GString) -> VarDictionary {
        let mut d = VarDictionary::new();
        if let Some(summary) = pair_log::summary(std::path::Path::new(&path.to_string())) {
            d.set("about", &about(&summary.about));
            d.set("length", summary.length);
            d.set("marks", summary.marks as i64);
            let notes: PackedStringArray = summary.notes.iter().map(|n| GString::from(n.as_str())).collect();
            d.set("notes", &notes);
        }
        d
    }
}

/// A pair log being written (`polot_runtime::pair_log`): the game makes
/// one for a flight of two craft, hands it to the `Drone` nodes that fly
/// them (`Drone.record_pair`) and notes in it what happens between them.
#[derive(GodotClass)]
#[class(no_init, base=RefCounted)]
pub struct PairLogWriter {
    pub log: PairLog,
}

#[godot_api]
impl PairLogWriter {
    /// A log to be written to `path` from the first arming of either
    /// craft. `about`: the first line's `key=value` pairs, "; " between
    /// them; then how many rotors craft 1 and craft 2 have and what flies
    /// each.
    #[func]
    fn begin(path: GString, about: GString, rotors1: i64, rotors2: i64, controller1: GString, controller2: GString) -> Gd<PairLogWriter> {
        let rotors = [rotors1, rotors2].map(|n| n.max(1) as usize);
        let log = PairLog::new(path.to_string().into(), &about.to_string(), rotors, [&controller1.to_string(), &controller2.to_string()]);
        Gd::from_object(PairLogWriter { log })
    }

    /// Where it is written; the file is there once a craft has armed.
    #[func]
    fn path(&self) -> GString {
        GString::from(self.log.path().to_string_lossy().as_ref())
    }

    /// The pair's clock now, s.
    #[func]
    fn clock(&self) -> f64 {
        self.log.clock()
    }

    /// An event at this moment: its kind, then `key=value` words.
    #[func]
    fn event(&self, text: GString) {
        self.log.event(&text.to_string());
    }

    /// Have the log on the disk as far as the flight has come.
    #[func]
    fn flush(&self) {
        self.log.flush();
    }

    /// Rows and events that were left out because the disk did not keep up.
    #[func]
    fn dropped(&self) -> i64 {
        self.log.dropped() as i64
    }

    /// Close the file. (It is also closed when nothing holds the log any
    /// more.)
    #[func]
    fn close(&self) {
        self.log.close();
    }
}
