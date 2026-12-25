//! The pair log: a flight of two craft written down as one file, on one
//! clock. A tow (the tug and the glider, flown by one pilot and a program
//! or by two pilots) and two players on a split screen (each for
//! themselves, or a race, a deathmatch, a chase) are written this way,
//! in place of the single flight logs (`flight_log`) such a flight would
//! otherwise leave: one file to list, replay, copy, export and delete,
//! with no sample in it twice. The single format is as it was, and is what
//! a flight of one craft is written in. A single log of either craft can
//! be made from a pair log whenever one is wanted (`single_from_pair`).
//!
//! # The file
//!
//! `<date>_<time>_<map>_pair-<kind>.csv` in the flights folder, text, one
//! line each of:
//!
//! 1. What it is: `# POLOT pair log 1; key=value; key=value; ...`. The
//!    number is the format's version. The keys the game writes:
//!    `kind` (`tow`: one pilot, a tug and a glider; `tow2`: two pilots, one
//!    with each; `free`: two players each for themselves; `race`,
//!    `deathmatch`, `chase`: a match), `map`, `time`, `wind` (km/h, from
//!    degrees), `track`, `gates` (as in a single log), `craft1` and
//!    `craft2` (the airframes; in a tow craft 1 is the tug and craft 2 the
//!    glider, on a split screen craft N is player N's), `flown1` and
//!    `flown2` (who has each at the start: `p1`, `p2` or `program`),
//!    `tilt` and `fov` (the on-board camera, degrees: of two players each
//!    one's, two numbers with a comma), and the flight's settings: a tow's `tug`,
//!    `release` (height, m), `fly` (`tug`, `glider`, `watch` or `two`); a
//!    match's `realism` and, of a race, `laps`, `fair`, `ghost`; of a
//!    deathmatch `win` (`kills` or `time`), `kills`, `seconds`, `life`
//!    (each player's whole life, points) and `hit_radius` (m); of a chase
//!    `chase_distance` (m), `chase_seconds`, `chase_turns`. The writer
//!    itself adds `rotors` (how many each craft has) and `controller`
//!    (what flew each), two values with a comma. A reader passes over keys
//!    it does not know.
//! 2. The column names: `t_s,craft,` and then the columns of a single log
//!    without its last (`controller`, which is in the first line here):
//!    `time_s,armed,mode,throttle,...,on_ground,mark`. There are as many
//!    `motorN` and `rpmN` columns as the craft with more rotors has; the
//!    other's are 0 beyond its own. A reader finds columns by their names
//!    and passes over those it does not know.
//! 3. Rows, 100 a second for each craft, each craft's in the order of
//!    their time: `t_s` is the moment on the pair's clock (s, to the
//!    millisecond), `craft` is 1 or 2, `time_s` is that craft's own sim
//!    clock (which starts again when it is put back on its pad: a step
//!    back in it, or one of more than a quarter of a second, is a reset),
//!    and the rest reads as in a single log: east, north and up in metres
//!    from the map's origin, the attitude as bank, pitch and heading and
//!    whole as the quaternion `qx,qy,qz,qw` (the body's axes in the
//!    world's: x right, y up, z back; the world's x east, y up, z south),
//!    sticks, motors, rotor speeds, surfaces, battery, GPS, `on_ground`,
//!    and `mark` (the number of the mark that craft's pilot made at this
//!    moment, else 0), which is always the last column: a column added
//!    later comes before it. A craft flown by its program has its sticks at 0
//!    (what the program asks for is not sticks; its motors and surfaces
//!    are in the row) and is armed once the tow has set off.
//! 4. Events: `# @<t_s> <kind> <key>=<value> ...`, on the pair's clock,
//!    wherever between the rows the writer got them (their time is in
//!    them: the place in the file is not it). Values have no spaces (`_`
//!    stands for one), lists have commas, places are `east,north,up` in
//!    metres. Players and craft are numbered 1 and 2. Every kind is the
//!    state of something from that moment on, or something that happened
//!    at it, so that a reader shows a moment by the last event of each
//!    kind before it, and never has to have seen the ones before:
//!    - `tow line=attached|released|broken by=p1|p2|program|- active=N
//!      flown=<tug>,<glider> phase=<tug>,<glider> blocked=<why or ->
//!      length=<m> weak_link=<N> spot=<place> tension=<N>`: the tow, when
//!      any of it changes. `by`: who let the line go; `active`: the craft
//!      the first pilot is with (Tab changes it); `flown`: who flies each
//!      craft, `p1`, `p2` or `program` (F10 hands over); `phase`: what
//!      each is doing; `blocked`: why the tug's program will not set off;
//!      `spot`: where the glider's program lands it.
//!    - `pull n=<N>`: the line's tension, ten times a second while it is
//!      attached.
//!    - `race p=N state=.. next=.. lap=.. lap_time=.. last_lap=..
//!      best_lap=.. split=.. gates_passed=.. gates_in_lap=..
//!      pieces_passed=..`: where player N's race stands, at every gate
//!      and restart (the single log's `race` note, with the player).
//!    - `match state=countdown|running|over clock=<s> go=<s>,<s>
//!      winner=<0: open, 1, 2, 3: a draw> ...`: a match, whenever what its
//!      displays show changes. `clock` is the match's own (the time flown
//!      since it was started; it starts again at a rematch), `go` when
//!      each player is let go by it. A race adds `passes=a,b` (pieces of
//!      the course flown through) and `finished=<s>,<s>` (by the match's
//!      clock, -1 while not); a deathmatch `life=a,b kills=a,b shots=a,b
//!      hits=a,b dead=a,b respawn=<s>,<s> safe=<s>,<s>` (shot down until,
//!      and cannot be hurt until, by the match's clock) and, at the
//!      realistic level, `rotors=<share>/<share>..,<share>/..` (the thrust
//!      each rotor has left) and `video=<dB>,<dB>` (what each video link
//!      has lost); a chase `leader=N held=<s>,<s> turn=<n> left=<s>`.
//!    - `shot p=N hit=0|1|2 from=<place> to=<place>`: player N's ray, from
//!      their lens to where it ended; 1: it hit the other craft, 2: it met
//!      them while they could not be hurt.
//!    - `hit p=N by=M cause=ray|crash life=<points left> [rotor=<n>
//!      left=<share>] [video=<dB lost>]`: player N was hit (`by=0`: by
//!      nobody, a crash), and what it did to a rotor or the video link.
//!    - `kill p=N by=M cause=ray|crash|given_up respawn=<s>`: player N is
//!      out, for that long.
//!    - `respawn p=N at=<place> safe=<s>`: back, and for how long they
//!      cannot be hurt.
//!    A reader passes over kinds it does not know, and over any other
//!    line that begins with `#`.
//! 5. The end: `# end; rows=N; marks=N; length=<s>` and then the last
//!    `match`, `race` (of each player) and `tow` event, `; ` before each,
//!    so that a list of flights need not read the file through. A log
//!    without it (the game went down) is whole up to its last whole line.
//!
//! # The clock
//!
//! `t_s` counts the time flown since the log was begun: it stands while
//! the game is paused and never starts again, whatever is reset. The two
//! craft of a tow are stepped in one loop: their rows are of the same
//! step, exactly. On a split screen each craft has a loop and a thread of
//! its own (`realtime`): each counts its own steps of a millisecond from
//! the moment the log was handed to it, and where a loop has fallen so
//! far behind that it drops steps, or comes out of a pause, it takes up
//! the time of the one further on. What is left between the two craft is
//! the phase between two loops that each wake once a millisecond: under a
//! millisecond as a rule, measured by the game's own test (the craft stand
//! within a few centimetres of where they stood at the same moment).
//! Events are stamped with the clock as it stood when the game made them:
//! those the sim's loop makes itself (`tow`, `pull`) to the step, the
//! game's (the rest) to the frame.

use std::fs::{self, File};
use std::io::{self, BufWriter, Write};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::mpsc::{sync_channel, Receiver, SyncSender, TrySendError};
use std::sync::{Arc, Mutex};
use std::thread::{self, JoinHandle};

use crate::flight_log::{self, header, line, one_line, pairs, Layout, Recording, Row, END, SAME_FLIGHT, STEPS_PER_ROW};

/// How the first line of a pair log begins; the number is the format's.
pub const ABOUT: &str = "# POLOT pair log 1";

/// How it begins in any version there may come to be.
pub const ABOUT_ANY: &str = "# POLOT pair log ";

/// How the line of column names begins.
pub const COLUMNS: &str = "t_s,craft,";

/// How an event's line begins.
const EVENT: &str = "# @";

/// Rows and events that may wait for the writer: ten seconds' worth.
const QUEUE: usize = 2200;

/// The kinds of event that say how something stands from then on: the
/// last of each is kept from before the file is made (it is made at the
/// first arming) and repeated in the last line.
const STATES: [&str; 3] = ["match", "race", "tow"];

enum Entry {
    Row { t: f64, craft: usize, row: Row },
    Event { t: f64, text: String },
    /// Everything handed over so far is to be in the file now.
    Flush(SyncSender<()>),
}

struct Shared {
    entries: Mutex<Option<SyncSender<Entry>>>,
    writer: Mutex<Option<JoinHandle<()>>>,
    path: PathBuf,
    /// The pair's clock as far as any craft has come, ms.
    clock_ms: AtomicU64,
    dropped: AtomicU64,
}

/// The writer of one pair log. Every loop that flies one of its craft, and
/// the game, has a handle on it (`clone`); the file is closed by `close`,
/// or when the last handle is gone.
#[derive(Clone)]
pub struct PairLog {
    shared: Arc<Shared>,
}

impl PairLog {
    /// A log to be written to `path` (its folder made if need be) once
    /// either craft first arms. `about`: what the game says of the flight
    /// for the first line, `key=value` pairs with "; " between them;
    /// `rotors` and `controllers`: of craft 1 and craft 2.
    pub fn new(path: PathBuf, about: &str, rotors: [usize; 2], controllers: [&str; 2]) -> Self {
        let (tx, rx) = sync_channel(QUEUE);
        let rotors = rotors.map(|n| n.clamp(1, polot_core::MAX_ROTORS));
        let mut first = String::from(ABOUT);
        for part in [one_line(about), format!("rotors={},{}", rotors[0], rotors[1]), format!("controller={},{}", controllers[0].replace([',', ';'], " "), controllers[1].replace([',', ';'], " "))] {
            if !part.is_empty() {
                first += "; ";
                first += &part;
            }
        }
        let writer = {
            let path = path.clone();
            let columns = rotors[0].max(rotors[1]);
            thread::Builder::new()
                .name("polot-pair-log".into())
                .spawn(move || {
                    if let Err(e) = write(&path, &first, columns, rx) {
                        eprintln!("pair log {}: {e}", path.display());
                    }
                })
                .ok()
        };
        Self { shared: Arc::new(Shared { entries: Mutex::new(Some(tx)), writer: Mutex::new(writer), path, clock_ms: AtomicU64::new(0), dropped: AtomicU64::new(0) }) }
    }

    /// Where the log goes.
    pub fn path(&self) -> &Path {
        &self.shared.path
    }

    /// The pair's clock as far as any craft has come, ms and s.
    pub fn clock_ms(&self) -> u64 {
        self.shared.clock_ms.load(Ordering::Relaxed)
    }

    pub fn clock(&self) -> f64 {
        self.clock_ms() as f64 / 1000.0
    }

    /// A craft's loop has come to `ms` on the pair's clock.
    pub fn advance_clock(&self, ms: u64) {
        self.shared.clock_ms.fetch_max(ms, Ordering::Relaxed);
    }

    fn send(&self, entry: Entry) {
        let mut entries = self.shared.entries.lock().unwrap();
        if let Some(tx) = entries.as_ref() {
            match tx.try_send(entry) {
                Ok(()) => {}
                Err(TrySendError::Full(_)) => {
                    self.shared.dropped.fetch_add(1, Ordering::Relaxed);
                }
                Err(TrySendError::Disconnected(_)) => *entries = None,
            }
        }
    }

    /// Hand the writer a row of craft `craft` (0 or 1) at `ms` on the
    /// pair's clock; never waits. One it cannot take now is left out.
    pub fn push(&self, craft: usize, ms: u64, row: Row) {
        self.send(Entry::Row { t: ms as f64 / 1000.0, craft: craft.min(1), row });
    }

    /// An event at this moment of the pair's clock: its kind, then
    /// `key=value` words (see the top of this file). Never waits.
    pub fn event(&self, text: &str) {
        self.event_at(self.clock_ms(), text);
    }

    /// An event at `ms` on the pair's clock.
    pub fn event_at(&self, ms: u64, text: &str) {
        let text = one_line(text);
        if !text.is_empty() {
            self.send(Entry::Event { t: ms as f64 / 1000.0, text });
        }
    }

    /// Wait until everything handed over so far is in the file, for it to
    /// be read while the flight goes on.
    pub fn flush(&self) {
        let (done, wait) = sync_channel(1);
        let sent = self.shared.entries.lock().unwrap().as_ref().is_some_and(|tx| tx.send(Entry::Flush(done)).is_ok());
        if sent {
            let _ = wait.recv();
        }
    }

    /// Rows and events the writer could not keep up with.
    pub fn dropped(&self) -> u64 {
        self.shared.dropped.load(Ordering::Relaxed)
    }

    /// Write what is still waiting, and close the file. What is handed
    /// over afterwards goes nowhere.
    pub fn close(&self) {
        self.shared.close();
    }
}

impl Shared {
    fn close(&self) {
        *self.entries.lock().unwrap() = None;
        if let Some(writer) = self.writer.lock().unwrap().take() {
            let _ = writer.join();
        }
    }
}

impl Drop for Shared {
    fn drop(&mut self) {
        self.close();
    }
}

/// The line of column names for craft of up to `rotors` rotors.
pub fn pair_header(rotors: usize) -> String {
    let single = header(rotors);
    format!("{COLUMNS}{}", single.strip_suffix(",controller").unwrap_or(&single))
}

/// What an event is the latest of: its kind, and the player if it names
/// one first.
fn key(text: &str) -> &str {
    let mut words = text.splitn(3, ' ');
    let kind = words.next().unwrap_or("");
    match words.next() {
        Some(second) if second.starts_with("p=") => &text[..kind.len() + 1 + second.len()],
        _ => kind,
    }
}

fn is_state(text: &str) -> bool {
    STATES.contains(&text.split(' ').next().unwrap_or(""))
}

/// `text` is now the last of its kind among `last`.
fn remember<T>(last: &mut Vec<(T, String)>, with: T, text: &str) {
    match last.iter_mut().find(|(_, known)| key(known) == key(text)) {
        Some(known) => *known = (with, text.to_string()),
        None => last.push((with, text.to_string())),
    }
}

fn write(path: &Path, first: &str, rotors: usize, entries: Receiver<Entry>) -> io::Result<()> {
    let mut file: Option<BufWriter<File>> = None;
    let (mut rows, mut marks) = (0u64, 0u64);
    let (mut began, mut ended) = (0.0f64, 0.0f64);
    // How things stood before the file was made, and stand at its end.
    let mut before: Vec<(f64, String)> = Vec::new();
    let mut last: Vec<((), String)> = Vec::new();
    for entry in entries {
        let (t, craft, row) = match entry {
            Entry::Row { t, craft, row } => (t, craft, row),
            Entry::Event { t, text } => {
                if let Some(f) = file.as_mut() {
                    writeln!(f, "{EVENT}{t:.3} {text}")?;
                    if is_state(&text) {
                        remember(&mut last, (), &text);
                    }
                } else if is_state(&text) {
                    remember(&mut before, t, &text);
                }
                continue;
            }
            Entry::Flush(done) => {
                if let Some(f) = file.as_mut() {
                    f.flush()?;
                }
                let _ = done.send(());
                continue;
            }
        };
        if file.is_none() {
            if !row.armed {
                continue;
            }
            if let Some(dir) = path.parent() {
                fs::create_dir_all(dir)?;
            }
            let mut f = BufWriter::with_capacity(1 << 16, File::create(path)?);
            writeln!(f, "{first}")?;
            writeln!(f, "{}", pair_header(rotors))?;
            for (t, text) in before.drain(..) {
                writeln!(f, "{EVENT}{t:.3} {text}")?;
                remember(&mut last, (), &text);
            }
            began = t;
            file = Some(f);
        }
        let f = file.as_mut().unwrap();
        writeln!(f, "{t:.3},{},{}", craft + 1, line(&row, rotors))?;
        rows += 1;
        ended = ended.max(t);
        // A mark is on disk at once, should the game go down after it.
        if row.mark != 0 {
            marks += 1;
            f.flush()?;
        }
    }
    if let Some(mut f) = file {
        write!(f, "{END}; rows={rows}; marks={marks}; length={:.2}", (ended - began).max(0.0))?;
        for (_, state) in &last {
            write!(f, "; {}", state.replace(';', ","))?;
        }
        writeln!(f)?;
        f.flush()?;
    }
    Ok(())
}

/// Something the game or the sim noted in a pair log.
#[derive(Clone, Debug, PartialEq)]
pub struct Event {
    /// On the recording's clock, s (from nothing at its first row).
    pub time: f64,
    pub kind: String,
    /// The `key=value` words after the kind.
    pub text: String,
}

impl Event {
    /// What the event says under `key`, or "".
    pub fn said(&self, key: &str) -> &str {
        self.text.split(' ').filter_map(|w| w.split_once('=')).find(|(k, _)| *k == key).map_or("", |(_, v)| v)
    }
}

/// A flight of two craft read back from its pair log, to be shown again.
#[derive(Clone, Debug, Default)]
pub struct PairRecording {
    /// The format's version.
    pub version: u32,
    /// What the first line says of the flight, in its order.
    pub about: Vec<(String, String)>,
    /// Each craft as a recording of its own, on the pair's clock: its
    /// samples, marks and resets, and as `notes` its player's race.
    pub craft: [Recording; 2],
    /// Everything noted, in the order of its time.
    pub events: Vec<Event>,
    /// The pair's clock at the first row, s.
    pub clock_at_start: f64,
}

impl PairRecording {
    /// The pair log at `path`, or why it cannot be shown.
    pub fn read(path: &Path) -> Result<Self, String> {
        let text = fs::read(path).map_err(|e| format!("{}: {e}", path.display()))?;
        // (A game that went down may have left half a character behind.)
        Self::parse(&String::from_utf8_lossy(&text))
    }

    /// A pair log's text, or why it cannot be shown.
    pub fn parse(text: &str) -> Result<Self, String> {
        const NOT: &str = "not a POLOT pair log";
        let mut lines = text.lines();
        let said = lines.next().and_then(|l| l.strip_prefix(ABOUT_ANY)).ok_or(NOT)?;
        let mut parts = said.split(';');
        let version: u32 = parts.next().and_then(|n| n.trim().parse().ok()).ok_or(NOT)?;
        let about = pairs(parts);
        let names: Vec<&str> = lines.next().unwrap_or("").split(',').collect();
        if !names.join(",").starts_with(COLUMNS) {
            return Err(NOT.into());
        }
        let layout = Layout::of(&names)?;
        let at = names.iter().position(|n| *n == "t_s").ok_or(NOT)?;
        let which = names.iter().position(|n| *n == "craft").ok_or(NOT)?;
        let both = |key: &str| -> Option<[String; 2]> {
            let value = &about.iter().find(|(k, _)| k == key)?.1;
            let (a, b) = value.split_once(',')?;
            Some([a.trim().to_string(), b.trim().to_string()])
        };
        let rotors = both("rotors").map(|r| r.map(|n| n.parse().unwrap_or(layout.rotors).clamp(1, layout.rotors)));
        let controllers = both("controller").unwrap_or_default();
        let mut craft = [0, 1].map(|i| Recording {
            version,
            about: about.clone(),
            rotors: rotors.map_or(layout.rotors, |r| r[i]),
            controller: controllers[i].clone(),
            exact_attitude: layout.exact_attitude,
            ..Recording::default()
        });
        // Each craft's own clock at its last row, and the pair's.
        let mut own = [0.0f64; 2];
        let mut start: Option<f64> = None;
        let mut noted: Vec<(f64, &str)> = Vec::new();
        let mut cells: Vec<&str> = Vec::with_capacity(names.len());
        for line in lines {
            if let Some(event) = line.strip_prefix(EVENT) {
                if let Some((t, rest)) = event.split_once(' ') {
                    if let Ok(t) = t.parse::<f64>() {
                        noted.push((t, rest.trim()));
                    }
                }
                continue;
            }
            if line.starts_with('#') {
                continue;
            }
            cells.clear();
            cells.extend(line.split(','));
            let Some((clock, mut sample, marked)) = layout.sample(&cells) else { continue };
            let (Ok(t), Ok(n)) = (cells[at].parse::<f64>(), cells[which].parse::<usize>()) else { continue };
            if !(1..=2).contains(&n) {
                continue;
            }
            let start = *start.get_or_insert(t);
            let of = &mut craft[n - 1];
            let now = since(start, t);
            // (A craft's rows are in the order of their time.)
            if of.samples.last().is_some_and(|before| now < before.time) || now < 0.0 {
                continue;
            }
            let first = of.samples.is_empty();
            sample.put = !first && !(0.0..=SAME_FLIGHT).contains(&(clock - own[n - 1]));
            if first {
                of.clock_at_start = clock;
            } else if sample.put {
                of.resets.push(now);
            }
            own[n - 1] = clock;
            if marked != 0 {
                of.marks.push((now, marked));
            }
            sample.time = now;
            of.samples.push(sample);
        }
        let Some(start) = start else { return Err("the log has no rows: nothing was flown".into()) };
        if let Some(none) = craft.iter().position(|c| c.samples.is_empty()) {
            return Err(format!("the log has no rows of craft {}", none + 1));
        }
        let mut events: Vec<Event> = noted
            .into_iter()
            .filter_map(|(t, rest)| {
                let (kind, text) = rest.split_once(' ').unwrap_or((rest, ""));
                (!kind.is_empty()).then(|| Event { time: since(start, t).max(0.0), kind: kind.to_string(), text: text.trim().to_string() })
            })
            .collect();
        events.sort_by(|a, b| a.time.total_cmp(&b.time));
        // Each player's race, as the notes of a single log have it.
        for event in events.iter().filter(|e| e.kind == "race") {
            if let Some((Ok(player), rest)) = event.text.strip_prefix("p=").and_then(|t| t.split_once(' ')).map(|(n, rest)| (n.parse::<usize>(), rest)) {
                if (1..=2).contains(&player) {
                    craft[player - 1].notes.push((event.time, format!("race {rest}")));
                }
            }
        }
        Ok(Self { version, about, craft, events, clock_at_start: start })
    }

    /// How long the recording is, s: to the last row of either craft.
    pub fn length(&self) -> f64 {
        self.craft[0].length().max(self.craft[1].length())
    }

    /// What the first line says under `key`, or "".
    pub fn said(&self, key: &str) -> &str {
        self.about.iter().find(|(k, _)| k == key).map_or("", |(_, v)| v.as_str())
    }

    /// The last event of `kind` at or before `time` (of player `player`,
    /// if one is named: those that begin `p=<player>`), if there is one.
    pub fn state_at(&self, kind: &str, player: Option<usize>, time: f64) -> Option<&Event> {
        let upto = self.events.partition_point(|e| e.time <= time);
        let whose = player.map(|p| format!("p={p}"));
        self.events[..upto].iter().rev().find(|e| e.kind == kind && whose.as_ref().is_none_or(|p| e.text.split(' ').next() == Some(p.as_str())))
    }
}

/// `t` on the recording's clock, which begins at `start`, s: to the
/// microsecond, so that a moment written to the millisecond is that one.
fn since(start: f64, t: f64) -> f64 {
    ((t - start) * 1e6).round() / 1e6
}

/// What a list of flights says of a pair log, without reading it into
/// memory.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Summary {
    /// What the first line says of the flight.
    pub about: Vec<(String, String)>,
    /// Rows of both craft, and marks of both pilots.
    pub rows: u64,
    pub marks: u64,
    /// How long the flight is, s.
    pub length: f64,
    /// The last `match`, `race` (of each player) and `tow` event.
    pub notes: Vec<String>,
}

/// What the pair log at `path` says of itself, by its first and last
/// lines; one that was never closed (the game went down) is read through.
/// `None` if the file is not a pair log.
pub fn summary(path: &Path) -> Option<Summary> {
    use std::io::{BufRead, BufReader, Read, Seek, SeekFrom};
    let mut file = File::open(path).ok()?;
    let mut summary = Summary::default();
    let mut first = String::new();
    let mut reader = BufReader::with_capacity(1 << 16, &mut file);
    reader.read_line(&mut first).ok()?;
    if !first.starts_with(ABOUT_ANY) {
        return None;
    }
    summary.about = pairs(first.trim_end().split(';').skip(1));
    first.clear();
    reader.read_line(&mut first).ok()?;
    if !first.starts_with(COLUMNS) {
        return None;
    }
    let columns = first.trim_end().split(',').count();
    // The last line, if it is the one a closed log ends with.
    let size = file.metadata().ok()?.len();
    let mut tail = Vec::new();
    file.seek(SeekFrom::Start(size.saturating_sub(4096))).ok()?;
    file.read_to_end(&mut tail).ok()?;
    let tail = String::from_utf8_lossy(&tail);
    if let Some(end) = tail.trim_end().rsplit('\n').next().and_then(|l| l.strip_prefix(END)) {
        for part in end.split(';').map(str::trim).filter(|p| !p.is_empty()) {
            match part.split_once('=') {
                Some(("rows", n)) => summary.rows = n.parse().unwrap_or(0),
                Some(("marks", n)) => summary.marks = n.parse().unwrap_or(0),
                Some(("length", n)) => summary.length = n.parse().unwrap_or(0.0),
                _ => summary.notes.push(part.to_string()),
            }
        }
        return Some(summary);
    }
    file.seek(SeekFrom::Start(0)).ok()?;
    let mut last: Vec<((), String)> = Vec::new();
    let mut span: Option<(f64, f64)> = None;
    for line in BufReader::with_capacity(1 << 16, file).split(b'\n').skip(2) {
        let line = line.ok()?;
        if line.starts_with(EVENT.as_bytes()) {
            let text = String::from_utf8_lossy(&line[EVENT.len()..]).into_owned();
            if let Some((_, rest)) = text.trim_end().split_once(' ') {
                if is_state(rest) {
                    remember(&mut last, (), rest);
                }
            }
            continue;
        }
        // (A note, or a row cut short: not a row.)
        if line.starts_with(b"#") || line.iter().filter(|b| **b == b',').count() + 1 < columns {
            continue;
        }
        summary.rows += 1;
        let t = line.split(|b| *b == b',').next().and_then(|c| std::str::from_utf8(c).ok()).and_then(|c| c.parse::<f64>().ok());
        if let Some(t) = t {
            span = Some(span.map_or((t, t), |(from, to)| (from, to.max(t))));
        }
        // The mark is the last column; every other row has 0 there.
        if line.rsplit(|&b| b == b',').next().is_some_and(|mark| mark.strip_suffix(b"\r").unwrap_or(mark) != b"0") {
            summary.marks += 1;
        }
    }
    summary.length = span.map_or(0.0, |(from, to)| to - from);
    summary.notes = last.into_iter().map(|(_, state)| state).collect();
    Some(summary)
}

/// Craft `craft` (0 or 1) of the pair log `text` as a single flight log
/// (`flight_log`, format 2) of its own: its rows on its own sim clock, its
/// marks, its player's race as the notes. For whatever reads single logs.
pub fn single_from_pair(text: &str, craft: usize) -> Result<String, String> {
    use std::fmt::Write as _;
    const NOT: &str = "not a POLOT pair log";
    let mut lines = text.lines();
    let said = lines.next().and_then(|l| l.strip_prefix(ABOUT_ANY)).ok_or(NOT)?;
    let about = pairs(said.split(';').skip(1));
    let of = |key: &str| about.iter().find(|(k, _)| k == key).map_or("", |(_, v)| v.as_str());
    let half = |key: &str| of(key).split(',').nth(craft).unwrap_or("").trim().to_string();
    let names: Vec<&str> = lines.next().unwrap_or("").split(',').collect();
    if !names.join(",").starts_with(COLUMNS) {
        return Err(NOT.into());
    }
    let which = names.iter().position(|n| *n == "craft").ok_or(NOT)?;
    let mark = names.iter().position(|n| *n == "mark");
    let most = (1..=polot_core::MAX_ROTORS).take_while(|i| names.contains(&format!("motor{i}").as_str())).count().max(1);
    let rotors = half("rotors").parse::<usize>().unwrap_or(most).clamp(1, most);
    let controller = half("controller");
    let wanted = header(rotors);
    // Where each column of the single log is among the pair's.
    let from: Vec<Option<usize>> = wanted.split(',').map(|name| names.iter().position(|n| *n == name)).collect();
    let mut out = format!("{}; map={}; craft={}", flight_log::ABOUT, of("map"), of(&format!("craft{}", craft + 1)));
    for key in ["time", "wind", "track", "gates"] {
        if !of(key).is_empty() {
            let _ = write!(out, "; {key}={}", of(key));
        }
    }
    let _ = writeln!(out, "; player={}; pair={}", craft + 1, of("kind"));
    let _ = writeln!(out, "{wanted}");
    let whose = format!("p={} ", craft + 1);
    let (mut rows, mut marks, mut race) = (0u64, 0u64, String::new());
    let number = (craft + 1).to_string();
    for line in lines {
        if let Some(event) = line.strip_prefix(EVENT) {
            let noted = event.split_once(' ').and_then(|(_, rest)| rest.strip_prefix("race ")).and_then(|rest| rest.strip_prefix(whose.as_str()));
            if let Some(noted) = noted.filter(|_| rows > 0) {
                race = format!("race {noted}");
                let _ = writeln!(out, "# {race}");
            }
            continue;
        }
        let cells: Vec<&str> = line.split(',').collect();
        if line.starts_with('#') || cells.len() < names.len() || cells[which] != number {
            continue;
        }
        for (i, at) in from.iter().enumerate() {
            if i > 0 {
                out.push(',');
            }
            match at {
                Some(at) => out.push_str(cells[*at]),
                // (The one column a pair log has in its first line.)
                None => out.push_str(if i + 1 == from.len() { &controller } else { "0" }),
            }
        }
        out.push('\n');
        rows += 1;
        marks += u64::from(mark.is_some_and(|at| cells[at] != "0"));
    }
    if rows == 0 {
        return Err(format!("the log has no rows of craft {}", craft + 1));
    }
    let _ = write!(out, "{END}; rows={rows}; marks={marks}");
    if !race.is_empty() {
        let _ = write!(out, "; {race}");
    }
    out.push('\n');
    Ok(out)
}

/// How many rows a second each craft has.
pub const ROWS_A_SECOND: u32 = 1000 / STEPS_PER_ROW;

#[cfg(test)]
mod tests {
    use super::*;
    use crate::flight_log::{attitude, from_attitude, logs_in, tidy, Keeping};
    use crate::input::PilotInput;
    use polot_core::glam::Vec3;
    use polot_core::{FlightMode, GpsReading, State, MAX_ROTORS};

    /// A row of a flight: at `time` on the craft's own clock, `east`
    /// metres east and `up` up, turned `heading` degrees.
    fn flown(time: f64, east: f32, up: f32, heading: f32, mark: u32) -> Row {
        let mut state = State { position: Vec3::new(east, up, -4.0), ..State::default() };
        state.rotation = from_attitude(10.0, -5.0, heading);
        state.velocity = Vec3::new(1.0, 0.0, 0.0);
        state.rotor_speed = [900.0; MAX_ROTORS];
        Row {
            time,
            armed: true,
            mode: FlightMode::Angle,
            input: PilotInput { throttle: 0.5, ..PilotInput::default() },
            state,
            motors: [0.25; MAX_ROTORS],
            surfaces: [0.0, 0.25, 0.0, 0.0],
            height: up,
            on_ground: false,
            gps: GpsReading::default(),
            mark,
        }
    }

    fn scratch(tag: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!("polot-pair-{tag}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    /// A deathmatch of a few rows: craft 1 flies east, craft 2 above it;
    /// player 2 marks a moment, player 1 shoots and is put back.
    fn written(path: &Path) -> String {
        let log = PairLog::new(path.to_owned(), "kind=deathmatch; map=res://maps/flat.tscn; craft1=racer; craft2=whoop; kills=2", [4, 2], ["built-in", "built-in"]);
        // Before either has armed: how things stand is kept, the rest not.
        log.event_at(100, "match state=countdown clock=0.100 go=3,3 winner=0 life=100,50 kills=0,0");
        log.event_at(200, "match state=countdown clock=0.200 go=3,3 winner=0 life=100,50 kills=0,0");
        log.event_at(200, "shot p=1 hit=0 from=0,0,0 to=1,1,1");
        let mut unarmed = flown(0.9, 0.0, 1.0, 0.0, 0);
        unarmed.armed = false;
        log.push(0, 990, unarmed);
        for i in 0..5u64 {
            let ms = 1000 + i * 10;
            log.advance_clock(ms);
            log.push(0, ms, flown(5.0 + i as f64 * 0.01, 1.0 + i as f32, 2.0, 350.0 + 10.0 * i as f32, 0));
            log.push(1, ms, flown(7.0 + i as f64 * 0.01, 1.0 + i as f32, 12.0, 90.0, if i == 2 { 1 } else { 0 }));
            if i == 1 {
                log.event("shot p=1 hit=1 from=1.0,4.0,2.0 to=1.0,4.0,12.0");
                log.event("hit p=2 by=1 cause=ray life=40");
                log.event("match state=running clock=1.010 go=3,3 winner=0 life=100,40 kills=0,0");
                log.event("race p=2 state=1 lap=1 best_lap=0.000");
            }
        }
        log.flush();
        assert_eq!(PairRecording::read(path).unwrap().craft[0].samples.len(), 5, "read while it is written");
        // Craft 1 is put back on its pad: its own clock starts again.
        log.push(0, 1050, flown(0.01, 50.0, 2.0, 90.0, 0));
        log.push(1, 1050, flown(7.05, 6.0, 12.0, 90.0, 0));
        log.event_at(1050, "match state=over clock=1.050 go=3,3 winner=1 life=100,0 kills=2,0");
        assert_eq!(log.path(), path);
        log.close();
        // Closed: nothing more goes in.
        log.push(0, 1060, flown(0.02, 51.0, 2.0, 90.0, 0));
        fs::read_to_string(path).unwrap()
    }

    #[test]
    fn a_pair_written_is_read_back_with_both_craft_and_what_happened() {
        let dir = scratch("read");
        let path = dir.join("sub/2026-12-25_10-00-00_flat_pair-deathmatch.csv");
        let text = written(&path);
        let lines: Vec<&str> = text.lines().collect();
        assert_eq!(lines[0], "# POLOT pair log 1; kind=deathmatch; map=res://maps/flat.tscn; craft1=racer; craft2=whoop; kills=2; rotors=4,2; controller=built-in,built-in");
        assert!(lines[1].starts_with("t_s,craft,time_s,armed,mode,") && lines[1].ends_with(",on_ground,mark") && lines[1].contains(",motor4,rpm1,"), "{}", lines[1]);
        // How the match stood before the first arming, once; no shot from then.
        assert_eq!(lines[2], "# @0.200 match state=countdown clock=0.200 go=3,3 winner=0 life=100,50 kills=0,0");
        assert!(lines[3].starts_with("1.000,1,5.000,1,angle,") && lines[4].starts_with("1.000,2,7.000,1,angle,"), "{}", lines[3]);
        assert_eq!(lines[3].split(',').count(), lines[1].split(',').count());
        assert_eq!(*lines.last().unwrap(), "# end; rows=12; marks=1; length=0.05; match state=over clock=1.050 go=3,3 winner=1 life=100,0 kills=2,0; race p=2 state=1 lap=1 best_lap=0.000");

        let r = PairRecording::read(&path).unwrap();
        assert_eq!((r.version, r.said("kind"), r.said("craft2"), r.said("nothing")), (1, "deathmatch", "whoop", ""));
        assert!((r.clock_at_start - 1.0).abs() < 1e-9 && (r.length() - 0.05).abs() < 1e-9);
        let [one, two] = &r.craft;
        assert_eq!((one.samples.len(), two.samples.len(), one.rotors, two.rotors), (6, 6, 4, 2));
        assert_eq!((one.controller.as_str(), one.exact_attitude, one.said("map")), ("built-in", true, "res://maps/flat.tscn"));
        assert!((one.clock_at_start - 5.0).abs() < 1e-9 && (two.clock_at_start - 7.0).abs() < 1e-9);
        // Each pilot's marks and resets are their own craft's.
        assert!(one.marks.is_empty() && two.marks.len() == 1 && (two.marks[0].0 - 0.02).abs() < 1e-9 && two.marks[0].1 == 1);
        assert!(two.resets.is_empty() && one.resets.len() == 1 && (one.resets[0] - 0.05).abs() < 1e-9);
        // Both craft at a moment between two rows, each between its own:
        // half way.
        let (a, b) = (one.at(0.005).unwrap(), two.at(0.005).unwrap());
        assert!((a.state.position - Vec3::new(1.5, 2.0, -4.0)).length() < 1e-3 && (b.state.position - Vec3::new(1.5, 12.0, -4.0)).length() < 1e-3);
        let heading = attitude(&a.state).2;
        assert!((heading - 355.0).abs() < 0.2 && (attitude(&b.state).2 - 90.0).abs() < 0.2, "{heading}");
        assert!((a.state.rotor_speed[0] - 900.0).abs() < 1.0 && (a.surfaces[1] - 0.25).abs() < 1e-6 && a.armed);
        // Over the reset nothing is drawn in between; the other flies on.
        assert!((one.at(0.045).unwrap().state.position.x - 5.0).abs() < 1e-3 && (one.at(0.05).unwrap().state.position.x - 50.0).abs() < 1e-3);
        assert!((two.at(0.045).unwrap().state.position.x - 5.5).abs() < 1e-3);
        // What happened, on the same clock, in the order of its time.
        let kinds: Vec<&str> = r.events.iter().map(|e| e.kind.as_str()).collect();
        assert_eq!(kinds, ["match", "shot", "hit", "match", "race", "match"]);
        assert!(r.events[0].time == 0.0 && (r.events[1].time - 0.01).abs() < 1e-9);
        assert_eq!((r.events[1].said("hit"), r.events[1].said("to"), r.events[2].said("life")), ("1", "1.0,4.0,12.0", "40"));
        // How things stood at a moment: the last of its kind before it,
        // whichever way the moment was come to.
        assert_eq!(r.state_at("match", None, 0.0).unwrap().said("state"), "countdown");
        assert_eq!(r.state_at("match", None, 0.03).unwrap().said("life"), "100,40");
        assert_eq!(r.state_at("match", None, 9.0).unwrap().said("winner"), "1");
        assert_eq!(r.state_at("match", None, 0.005).unwrap().said("life"), "100,50");
        assert!(r.state_at("race", Some(1), 9.0).is_none() && r.state_at("race", Some(2), 9.0).is_some() && r.state_at("race", Some(2), 0.0).is_none());
        // A player's race is their craft's notes, as in a single log.
        assert_eq!(two.notes, [(0.01, "race state=1 lap=1 best_lap=0.000".to_string())]);
        assert!(one.notes.is_empty());

        // The list's line of it, from the first and the last line alone.
        let s = summary(&path).unwrap();
        assert_eq!((s.rows, s.marks, s.notes.len()), (12, 1, 2));
        assert!((s.length - 0.05).abs() < 1e-9 && s.notes[0].starts_with("match state=over") && s.about[0] == ("kind".to_string(), "deathmatch".to_string()));
        // Neither a single log nor read as one.
        assert_eq!(flight_log::summary(&path), None);
        assert!(Recording::read(&path).is_err());
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn a_pair_cut_short_is_read_up_to_its_last_whole_row() {
        let dir = scratch("cut");
        let path = dir.join("pair.csv");
        let text = written(&path);
        // The game went down in the middle of craft 2's last row.
        let whole = text.rsplit_once("# end").unwrap().0;
        let rows: Vec<&str> = whole.lines().collect();
        let last = rows[rows.len() - 2];
        let cut = whole.rsplit_once(last).unwrap().0.to_string() + &last[..last.len() / 2];
        fs::write(&path, &cut).unwrap();
        let r = PairRecording::read(&path).unwrap();
        assert_eq!((r.craft[0].samples.len(), r.craft[1].samples.len()), (6, 5));
        assert!((r.length() - 0.05).abs() < 1e-9 && r.craft[1].marks.len() == 1);
        assert_eq!(r.state_at("match", None, 9.0).unwrap().said("state"), "running");
        // The list reads it through: the same rows, marks and standing.
        let s = summary(&path).unwrap();
        assert_eq!((s.rows, s.marks), (11, 1));
        assert!((s.length - 0.05).abs() < 1e-9 && s.notes.iter().any(|n| n.starts_with("match state=running")), "{:?}", s.notes);
        // Cut in the first line of rows: one craft only, said in words.
        let one = cut.lines().take(4).collect::<Vec<_>>().join("\n");
        assert_eq!(PairRecording::parse(&one).unwrap_err(), "the log has no rows of craft 2");
        assert!(PairRecording::parse(&cut.lines().take(3).collect::<Vec<_>>().join("\n")).unwrap_err().contains("no rows"));
        assert!(PairRecording::parse("# POLOT flight log 2\ntime_s,armed,mode,\n").is_err());
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn lines_and_columns_not_known_are_passed_over() {
        let dir = scratch("grow");
        let path = dir.join("pair.csv");
        let text = written(&path);
        // As a later version may write it: another number, a key, a
        // column before the mark, a kind of event and a comment of its own.
        let mut later = String::new();
        for (i, line) in text.lines().enumerate() {
            let line = match i {
                0 => line.replace("pair log 1;", "pair log 7; weather=rain;"),
                1 => line.replace(",mark", ",fuel_l,mark"),
                _ if line.starts_with('#') => line.to_string(),
                _ => {
                    let (rest, mark) = line.rsplit_once(',').unwrap();
                    format!("{rest},3.5,{mark}")
                }
            };
            later += &line;
            later.push('\n');
            if i == 4 {
                later += "# @1.000 thunder at=1,2,3\n# written by a later POLOT\n#\n";
            }
        }
        let (a, b) = (PairRecording::parse(&text).unwrap(), PairRecording::parse(&later).unwrap());
        assert_eq!((b.version, b.said("weather")), (7, "rain"));
        assert_eq!(b.events.len(), a.events.len() + 1);
        assert_eq!(b.events.iter().filter(|e| e.kind == "thunder").count(), 1);
        for i in 0..2 {
            assert_eq!(a.craft[i].samples.len(), b.craft[i].samples.len());
            assert_eq!(a.craft[i].marks, b.craft[i].marks);
            assert_eq!(a.craft[i].at(0.033).unwrap().state.position, b.craft[i].at(0.033).unwrap().state.position);
        }
        fs::write(&path, &later).unwrap();
        assert_eq!(summary(&path).unwrap().marks, 1);
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn either_craft_can_be_had_as_a_single_log() {
        let dir = scratch("single");
        let path = dir.join("pair.csv");
        let text = written(&path);
        let pair = PairRecording::parse(&text).unwrap();
        for craft in 0..2 {
            let single = single_from_pair(&text, craft).unwrap();
            let r = Recording::parse(&single).unwrap();
            assert_eq!((r.version, r.rotors, r.controller.as_str()), (2, [4, 2][craft], "built-in"));
            assert_eq!((r.said("map"), r.said("craft"), r.said("pair")), ("res://maps/flat.tscn", ["racer", "whoop"][craft], "deathmatch"));
            assert_eq!(r.samples.len(), 6);
            assert_eq!(r.marks.len(), craft);
            assert_eq!(r.notes.len(), craft);
            // The same flight, on its own clock.
            for (mine, theirs) in r.samples.iter().zip(&pair.craft[craft].samples) {
                assert_eq!(mine.state.position, theirs.state.position);
                assert_eq!(mine.state.rotation, theirs.state.rotation);
            }
            fs::write(dir.join("single.csv"), &single).unwrap();
            let s = flight_log::summary(&dir.join("single.csv")).unwrap();
            assert_eq!((s.rows, s.marks), (6, craft as u64));
        }
        assert!(single_from_pair("time_s,armed,mode,\n", 0).is_err());
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn a_pair_is_one_flight_to_the_tidying() {
        let never = || false;
        let dir = scratch("tidy");
        // Newest first: a single log, a pair with a mark in it, a pair
        // without, a single log; and a kept copy of a pair in its folder.
        let single = format!("{}; map=res://maps/flat.tscn\n{}\n{},built-in\n# end; rows=1; marks=0\n", flight_log::ABOUT, header(4), line(&flown(1.0, 0.0, 1.0, 0.0, 0), 4));
        let marked = written(&dir.join("b_pair-deathmatch.csv"));
        let plain: String = marked.lines().map(|l| if l.starts_with('#') { l.to_string() } else { l.rsplit_once(',').unwrap().0.to_string() + ",0" }).collect::<Vec<_>>().join("\n") + "\n";
        fs::write(dir.join("a.csv"), &single).unwrap();
        fs::write(dir.join("c_pair-race.csv"), &plain).unwrap();
        fs::write(dir.join("d.csv"), &single).unwrap();
        fs::create_dir_all(dir.join("kept")).unwrap();
        fs::write(dir.join("kept/mine.csv"), &plain).unwrap();
        let now = std::time::SystemTime::now();
        for (age, name) in ["a.csv", "b_pair-deathmatch.csv", "c_pair-race.csv", "d.csv"].iter().enumerate() {
            File::options().write(true).open(dir.join(name)).unwrap().set_modified(now - std::time::Duration::from_secs(60 * age as u64)).unwrap();
        }
        // Four flights, the pairs counted once each and with their whole size.
        let size = |name: &str| fs::metadata(dir.join(name)).unwrap().len();
        assert_eq!(logs_in(&dir), (4, 2 * size("a.csv") + size("b_pair-deathmatch.csv") + size("c_pair-race.csv")));
        // The newest alone is to stay: the pair with a mark stays whole,
        // the one without goes whole, the kept copy is not looked at.
        let done = tidy(&dir, Keeping { flights: 1, bytes: 0 }, &never);
        assert_eq!((done.deleted, done.kept_for_their_marks), (2, 1));
        assert_eq!(done.freed, plain.len() as u64 + single.len() as u64);
        let mut left: Vec<String> = fs::read_dir(&dir).unwrap().map(|e| e.unwrap().file_name().into_string().unwrap()).collect();
        left.sort();
        assert_eq!(left, ["a.csv", "b_pair-deathmatch.csv", "kept"]);
        assert_eq!(fs::read_to_string(dir.join("b_pair-deathmatch.csv")).unwrap(), marked);
        assert!(dir.join("kept/mine.csv").exists());
        let _ = fs::remove_dir_all(&dir);
    }
}
