//! The flight log: every flight written down as it is flown, 100 rows a
//! second, as a CSV file a spreadsheet or a plotting tool opens.
//!
//! The sim's loop hands each row over a bounded channel, which never makes
//! it wait: a writer thread of its own puts the rows in the file. The file
//! is made at the first arming, so that a flight never armed leaves none,
//! and holds everything from there until the flight ends (the level is
//! left): disarmed stretches, crashes and resets too. Paused, the sim's
//! time stands still, and nothing is written.
//!
//! A mark (`FlightLog::mark`, a key in the game) numbers the moment: its
//! row has the mark's number in its column, every other row 0. The last
//! column names the flight controller that flew the craft.
//!
//! Lines that begin with `#` are not rows. The first says what was flown
//! and where (`ABOUT`, then whatever the game gave: the map, the craft, the
//! time of day, the wind, the track), for the game to show the flight again
//! (`Recording`). A line in between is a note the game made at that moment
//! (`FlightLog::note`: where a race stands). The last says how many rows
//! and marks there are and repeats the last note of each kind, so that a
//! list of flights need not read them through (`summary`). A log written
//! before there were such lines begins with the column names, and is read
//! as well.
//!
//! A flight of two craft (a tow, two players on a split screen) is not
//! written as two of these but as one log of its own kind, with both craft
//! on one clock and what happened between them: see `pair_log`. Such a file
//! is in the same folder, counted and tidied away as one flight (`logs_in`,
//! `tidy`); `summary` and `Recording::read` say it is not a flight log of
//! this kind, `pair_log::summary` and `PairRecording::read` read it.

use std::fs::{self, File};
use std::io::{self, BufWriter, Write};
use std::path::{Path, PathBuf};
use std::sync::mpsc::{sync_channel, Receiver, SyncSender, TrySendError};
use std::thread::{self, JoinHandle};

use polot_core::glam::{Quat, Vec3};
use polot_core::{FlightMode, GpsFix, GpsReading, PerRotor, State, Surfaces, MAX_ROTORS, MAX_SURFACES};

use crate::input::PilotInput;

/// Sim steps (1 kHz) to a row.
pub const STEPS_PER_ROW: u32 = 10;

/// Rows that may wait for the writer: ten seconds' worth.
const QUEUE: usize = 1000;

/// How the first line of a log begins, before what the game says of the
/// flight; the number is the format's (a log without the line is 1).
pub const ABOUT: &str = "# POLOT flight log 2";

/// How the last line of a log that was closed begins.
pub(crate) const END: &str = "# end";

/// One row: the craft, the sticks and the controller at a moment.
#[derive(Clone, Copy, Debug)]
pub struct Row {
    pub time: f64,
    pub armed: bool,
    pub mode: FlightMode,
    pub input: PilotInput,
    pub state: State,
    pub motors: PerRotor,
    /// Where the control surfaces stand, -1..1.
    pub surfaces: Surfaces,
    /// Clearance over whatever is below, m (as far as the sim looks).
    pub height: f32,
    pub on_ground: bool,
    pub gps: GpsReading,
    /// The mark made at this moment, or 0.
    pub mark: u32,
}

/// What the writer is handed: a row, or a note for a line of its own.
enum Entry {
    Row(Row),
    Note(String),
    /// Everything handed over so far is to be in the file now: answered
    /// when it is.
    Flush(SyncSender<()>),
}

/// The writer of one flight's log.
pub struct FlightLog {
    rows: Option<SyncSender<Entry>>,
    writer: Option<JoinHandle<()>>,
    path: PathBuf,
    rotors: usize,
    /// Rows the writer could not keep up with.
    dropped: u64,
}

impl FlightLog {
    /// A log to be written to `path` (its folder made if need be) once the
    /// craft first arms, for a craft of `rotors` rotors flown by
    /// `controller`.
    pub fn new(path: PathBuf, rotors: usize, controller: &str) -> Self {
        Self::about(path, rotors, controller, "")
    }

    /// The same, with what the game says of the flight for the log's first
    /// line: `key=value` pairs, "; " between them.
    pub fn about(path: PathBuf, rotors: usize, controller: &str, about: &str) -> Self {
        let (tx, rx) = sync_channel(QUEUE);
        let rotors = rotors.clamp(1, MAX_ROTORS);
        let writer = {
            let path = path.clone();
            // (A comma would make two columns of it.)
            let controller = controller.replace(',', ";");
            let about = one_line(about);
            thread::Builder::new()
                .name("polot-flight-log".into())
                .spawn(move || {
                    if let Err(e) = write_rows(&path, rotors, &controller, &about, rx) {
                        eprintln!("flight log {}: {e}", path.display());
                    }
                })
                .ok()
        };
        Self {
            rows: Some(tx),
            writer,
            path,
            rotors,
            dropped: 0,
        }
    }

    /// Where the log goes.
    pub fn path(&self) -> &Path {
        &self.path
    }

    pub fn rotors(&self) -> usize {
        self.rotors
    }

    /// Hand a row to the writer; never waits. A row it cannot take now is
    /// left out (counted in `dropped`).
    pub fn push(&mut self, row: Row) {
        if let Some(tx) = &self.rows {
            match tx.try_send(Entry::Row(row)) {
                Ok(()) => {}
                Err(TrySendError::Full(_)) => self.dropped += 1,
                Err(TrySendError::Disconnected(_)) => self.rows = None,
            }
        }
    }

    /// A note on a line of its own after the rows written so far, such as
    /// where a race stands: its first word says what kind it is. Never
    /// waits; left out before the craft has armed, as the rows are.
    pub fn note(&mut self, text: &str) {
        if let Some(tx) = &self.rows {
            if let Err(TrySendError::Disconnected(_)) = tx.try_send(Entry::Note(one_line(text))) {
                self.rows = None;
            }
        }
    }

    /// Wait until every row handed over so far is in the file, for it to
    /// be read while the flight goes on (the game shows the flight so far).
    pub fn flush(&mut self) {
        if let Some(tx) = &self.rows {
            let (done, wait) = sync_channel(1);
            if tx.send(Entry::Flush(done)).is_ok() {
                let _ = wait.recv();
            }
        }
    }

    pub fn dropped(&self) -> u64 {
        self.dropped
    }
}

impl Drop for FlightLog {
    /// The rows still waiting are written, and the file closed.
    fn drop(&mut self) {
        self.rows = None;
        if let Some(writer) = self.writer.take() {
            let _ = writer.join();
        }
    }
}

/// The file's first line.
pub fn header(rotors: usize) -> String {
    let mut columns: Vec<String> = [
        "time_s", "armed", "mode", "throttle", "roll_stick", "pitch_stick", "yaw_stick", "east_m",
        "north_m", "up_m", "height_m", "speed_ms", "east_ms", "north_ms", "up_ms", "roll_deg",
        "pitch_deg", "heading_deg", "roll_rate_dps", "pitch_rate_dps", "yaw_rate_dps",
    ]
    .iter()
    .map(|s| s.to_string())
    .collect();
    columns.extend((1..=rotors).map(|i| format!("motor{i}")));
    columns.extend((1..=rotors).map(|i| format!("rpm{i}")));
    // (What a replay draws the craft by, the attitude as a quaternion and
    // the control surfaces, came later: before the last three, which
    // stay where they were counted from the end.)
    columns.extend(
        [
            "battery_v", "battery_a", "used_mah", "gps_fix", "gps_sats", "gps_east_m", "gps_north_m", "gps_up_m", "qx", "qy", "qz",
            "qw", "aileron", "elevator", "rudder", "airbrake", "on_ground", "mark", "controller",
        ]
        .iter()
        .map(|s| s.to_string()),
    );
    columns.join(",")
}

/// Bank (right side down positive), pitch (nose up positive) and heading
/// (clockwise from north, 0..360), degrees.
pub fn attitude(state: &State) -> (f32, f32, f32) {
    let forward = state.rotation * Vec3::NEG_Z;
    let right = state.rotation * Vec3::X;
    let up = state.rotation * Vec3::Y;
    let pitch = forward.y.clamp(-1.0, 1.0).asin().to_degrees();
    let roll = (-right.y).atan2(up.y).to_degrees();
    let mut heading = forward.x.atan2(-forward.z).to_degrees();
    if heading < 0.0 {
        heading += 360.0;
    }
    (roll, pitch, heading)
}

/// One row as a line of the file (without the controller's name, which is
/// the same in all of them, and its newline).
pub fn line(row: &Row, rotors: usize) -> String {
    use std::fmt::Write as _;
    let s = &row.state;
    let (roll, pitch, heading) = attitude(s);
    let w = s.angular_velocity;
    let mode = match row.mode {
        FlightMode::Acro => "acro",
        FlightMode::ViewOnly => "watch",
        FlightMode::Angle => "angle",
        FlightMode::Horizon => "horizon",
    };
    let mut out = String::with_capacity(320);
    let _ = write!(
        out,
        "{:.3},{},{mode},{:.3},{:.3},{:.3},{:.3},{:.3},{:.3},{:.3},{:.2},{:.2},{:.2},{:.2},{:.2},{:.1},{:.1},{:.1},{:.1},{:.1},{:.1}",
        row.time,
        row.armed as u8,
        row.input.throttle,
        row.input.roll,
        row.input.pitch,
        row.input.yaw,
        s.position.x,
        -s.position.z,
        s.position.y,
        row.height,
        s.velocity.length(),
        s.velocity.x,
        -s.velocity.z,
        s.velocity.y,
        roll,
        pitch,
        heading,
        // About the body's axes: roll right, pitch nose up, yaw right.
        (-w.z).to_degrees(),
        w.x.to_degrees(),
        (-w.y).to_degrees(),
    );
    for m in &row.motors[..rotors] {
        let _ = write!(out, ",{m:.3}");
    }
    for w in &s.rotor_speed[..rotors] {
        let _ = write!(out, ",{:.0}", w * 60.0 / std::f32::consts::TAU);
    }
    let g = &row.gps;
    let fix = match g.fix {
        GpsFix::None => 0,
        GpsFix::Fix2d => 2,
        GpsFix::Fix3d => 3,
    };
    let q = s.rotation;
    let _ = write!(
        out,
        ",{:.2},{:.2},{:.1},{fix},{},{:.2},{:.2},{:.2},{:.5},{:.5},{:.5},{:.5}",
        s.battery_voltage,
        s.battery_current,
        s.battery_used_ah * 1000.0,
        g.satellites,
        g.position.x,
        -g.position.z,
        g.position.y,
        q.x,
        q.y,
        q.z,
        q.w,
    );
    for surface in &row.surfaces {
        // (A craft without them, and one flying straight: a single 0.)
        if *surface == 0.0 {
            out.push_str(",0");
        } else {
            let _ = write!(out, ",{surface:.2}");
        }
    }
    let _ = write!(out, ",{},{}", row.on_ground as u8, row.mark);
    out
}

/// `text` fit for a line of its own: on one line.
pub(crate) fn one_line(text: &str) -> String {
    text.replace(['\n', '\r'], " ").trim().to_string()
}

fn write_rows(path: &Path, rotors: usize, controller: &str, about: &str, entries: Receiver<Entry>) -> io::Result<()> {
    let mut file: Option<BufWriter<File>> = None;
    let (mut rows, mut marks) = (0u64, 0u64);
    // The last note of each kind (its first word), in the order they came.
    let mut last_notes: Vec<String> = Vec::new();
    for entry in entries {
        let row = match entry {
            Entry::Row(row) => row,
            Entry::Note(text) => {
                if let Some(f) = file.as_mut() {
                    writeln!(f, "# {text}")?;
                    let kind = text.split(' ').next().unwrap_or("");
                    last_notes.retain(|n| n.split(' ').next().unwrap_or("") != kind);
                    last_notes.push(text.replace(';', ","));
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
            if about.is_empty() {
                writeln!(f, "{ABOUT}")?;
            } else {
                writeln!(f, "{ABOUT}; {about}")?;
            }
            writeln!(f, "{}", header(rotors))?;
            file = Some(f);
        }
        let f = file.as_mut().unwrap();
        writeln!(f, "{},{controller}", line(&row, rotors))?;
        rows += 1;
        // A mark is on disk at once, should the game go down after it.
        if row.mark != 0 {
            marks += 1;
            f.flush()?;
        }
    }
    if let Some(mut f) = file {
        write!(f, "{END}; rows={rows}; marks={marks}")?;
        for note in &last_notes {
            write!(f, "; {note}")?;
        }
        writeln!(f)?;
        f.flush()?;
    }
    Ok(())
}

/// How the line of column names begins, in every log there has been.
const COLUMNS: &str = "time_s,armed,mode,";

/// How many flight logs are kept: the newest `flights` of them (0: any
/// number) that together take no more than `bytes` (0: any size).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Keeping {
    pub flights: usize,
    pub bytes: u64,
}

/// What a tidying of the flights folder did.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Tidied {
    /// Logs deleted, and the bytes they took.
    pub deleted: usize,
    pub freed: u64,
    /// Logs beyond the limit that stay because the pilot marked a moment
    /// in them.
    pub kept_for_their_marks: usize,
}

/// How many flight logs there are in `dir` and how many bytes they take:
/// its `.csv` files, by what the folder says of them (none is opened).
pub fn logs_in(dir: &Path) -> (usize, u64) {
    let sizes = csv_files(dir).into_iter().map(|(_, _, size)| size);
    sizes.fold((0, 0), |(count, bytes), size| (count + 1, bytes + size))
}

/// The `.csv` files in `dir`: path, when last written, size.
fn csv_files(dir: &Path) -> Vec<(PathBuf, std::time::SystemTime, u64)> {
    let Ok(entries) = fs::read_dir(dir) else { return Vec::new() };
    entries
        .filter_map(|e| e.ok())
        .filter_map(|e| {
            let path = e.path();
            let meta = e.metadata().ok()?;
            let csv = path.extension().is_some_and(|x| x.eq_ignore_ascii_case("csv"));
            (csv && meta.is_file()).then(|| (path, meta.modified().unwrap_or(std::time::UNIX_EPOCH), meta.len()))
        })
        .collect()
}

/// How many columns from the end a row's mark is, by the line of column
/// names: the last but one since the `controller` column came after it
/// (0.10.1), the last in the logs of 0.9.2 and 0.10.0, which end with it.
/// (Taken for the last but one there, `on_ground` was read as the mark and
/// every row on the ground counted as a marked moment.)
fn mark_from_end(names: &[u8]) -> usize {
    let names = names.strip_suffix(b"\n").unwrap_or(names);
    let names = names.strip_suffix(b"\r").unwrap_or(names);
    usize::from(!names.ends_with(b",mark"))
}

/// Whether the file is a flight log of ours (by its first line), and
/// whether the pilot marked a moment in it. `None` if it is not one, or
/// cannot be read, or `stop` came true meanwhile: such a file is left alone.
fn marked(path: &Path, stop: &dyn Fn() -> bool) -> Option<bool> {
    use std::io::{BufRead, BufReader};
    let mut lines = BufReader::with_capacity(1 << 16, File::open(path).ok()?).split(b'\n');
    let mut first = lines.next()?.ok()?;
    // A log of two craft (`pair_log`) is one file, and kept or deleted as
    // one: its mark is the last column.
    let pair = first.starts_with(crate::pair_log::ABOUT_ANY.as_bytes());
    if pair || first.starts_with(ABOUT.as_bytes()) {
        first = lines.next()?.ok()?;
    }
    if !first.starts_with(if pair { crate::pair_log::COLUMNS.as_bytes() } else { COLUMNS.as_bytes() }) {
        return None;
    }
    let from_end = if pair { 0 } else { mark_from_end(&first) };
    for (number, line) in lines.enumerate() {
        let line = line.ok()?;
        // (A note, or the last line: not a row.)
        if line.starts_with(b"#") {
            continue;
        }
        // Every other row has 0 in the mark's column.
        let mut cells = line.rsplitn(3, |&b| b == b',');
        let mark = cells.nth(from_end)?;
        if mark != b"0" {
            return Some(true);
        }
        if number % 4096 == 0 && stop() {
            return None;
        }
    }
    Some(false)
}

/// Delete the oldest flight logs in `dir` beyond what `keeping` allows:
/// going from the newest back, a log is kept while there are fewer than
/// `flights` before it and they and it take no more than `bytes`; from the
/// first that is not, every older one goes. Never deleted: the newest log,
/// a log in which the pilot marked a moment (it stays, and counts towards
/// the limits), and whatever is not a flight log of ours (another file
/// somebody put there). Gives up, leaving the rest, when `stop` comes true.
pub fn tidy(dir: &Path, keeping: Keeping, stop: &dyn Fn() -> bool) -> Tidied {
    let mut logs = csv_files(dir);
    // Newest first; logs of one moment (two players') in the order of
    // their names.
    logs.sort_by(|a, b| b.1.cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
    let mut done = Tidied::default();
    let (mut count, mut bytes) = (0usize, 0u64);
    let mut beyond = false;
    for (path, _, size) in logs {
        beyond |= count > 0
            && ((keeping.flights > 0 && count >= keeping.flights) || (keeping.bytes > 0 && bytes + size > keeping.bytes));
        if beyond {
            if stop() {
                break;
            }
            match marked(&path, stop) {
                Some(false) => {
                    if fs::remove_file(&path).is_ok() {
                        done.deleted += 1;
                        done.freed += size;
                        continue;
                    }
                }
                Some(true) => done.kept_for_their_marks += 1,
                None => {}
            }
        }
        count += 1;
        bytes += size;
    }
    done
}

/// The tidying started by `tidy_in_background`, and whether it is to stop.
static TIDYING: std::sync::Mutex<Option<JoinHandle<()>>> = std::sync::Mutex::new(None);
static STOP_TIDYING: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

/// `tidy` on a thread of its own, so that a folder of many large logs does
/// not hold the game's start up (logs beyond the limit are read through for
/// marks before they are deleted). One at a time: asked again while one
/// runs, nothing is started.
pub fn tidy_in_background(dir: PathBuf, keeping: Keeping) {
    use std::sync::atomic::Ordering;
    let mut tidying = TIDYING.lock().unwrap();
    if tidying.as_ref().is_some_and(|t| !t.is_finished()) || STOP_TIDYING.load(Ordering::Relaxed) {
        return;
    }
    *tidying = thread::Builder::new()
        .name("polot-flight-logs".into())
        .spawn(move || {
            let done = tidy(&dir, keeping, &|| STOP_TIDYING.load(Ordering::Relaxed));
            if done.deleted > 0 {
                eprintln!(
                    "polot: {} old flight logs deleted from {} ({} MB); {} beyond the limit kept for their marks",
                    done.deleted,
                    dir.display(),
                    done.freed / 1_000_000,
                    done.kept_for_their_marks
                );
            }
        })
        .ok();
}

/// End the tidying, and wait for it: for the host to call as it shuts
/// down, before this library is unloaded. None is started afterwards.
pub fn stop_tidying() {
    STOP_TIDYING.store(true, std::sync::atomic::Ordering::Relaxed);
    if let Some(tidying) = TIDYING.lock().unwrap().take() {
        let _ = tidying.join();
    }
}

/// The craft at a moment of a flight read back from its log.
#[derive(Clone, Copy, Debug)]
pub struct Sample {
    /// On the recording's own clock, s: from nothing at its first row, and
    /// on through every reset (where the sim's clock starts again).
    pub time: f64,
    pub armed: bool,
    pub mode: FlightMode,
    pub input: PilotInput,
    /// Place, velocity, attitude, rates of turn, rotor speeds, battery.
    pub state: State,
    pub motors: PerRotor,
    pub surfaces: Surfaces,
    pub height: f32,
    pub on_ground: bool,
    /// The craft was put here, not flown here from the sample before (a
    /// reset): nothing is drawn in between.
    pub put: bool,
}

/// A flight read back from its log, to be shown again.
#[derive(Clone, Debug, Default)]
pub struct Recording {
    /// The format: 1, a log from before the first line said anything.
    pub version: u32,
    /// What the first line says of the flight, in its order.
    pub about: Vec<(String, String)>,
    pub rotors: usize,
    pub controller: String,
    pub samples: Vec<Sample>,
    /// The sim's clock at the first row, s.
    pub clock_at_start: f64,
    /// The marks the pilot made: when, and the mark's number.
    pub marks: Vec<(f64, u32)>,
    /// The notes the game made: when, and what.
    pub notes: Vec<(f64, String)>,
    /// When the craft was put back on its pad.
    pub resets: Vec<f64>,
    /// Whether the log has the attitude whole (else it is put together
    /// from bank, pitch and heading, to a tenth of a degree).
    pub exact_attitude: bool,
}

/// Rows further apart than this on the sim's clock, s, or going back on
/// it, are a reset's two sides: the clock starts again there.
pub(crate) const SAME_FLIGHT: f64 = 0.25;

/// A rotor at full signal in a log without rotor speeds, rad/s: for the
/// look of the propellers only.
const GUESSED_TOP_SPEED: f32 = 2600.0;

/// Where a log's rows have what, by the names of its columns: those a
/// log does not have are left out, those it has beyond these are passed
/// over, so that a log from before a column came and one from after
/// another has come are both read.
pub(crate) struct Layout {
    /// How many columns a whole row has.
    columns: usize,
    time: usize,
    place: [usize; 3],
    whole: [Option<usize>; 4],
    angles: [Option<usize>; 3],
    motors: Vec<usize>,
    rpms: Vec<usize>,
    surfaces: [Option<usize>; 4],
    armed: Option<usize>,
    mode: Option<usize>,
    on_ground: Option<usize>,
    mark: Option<usize>,
    sticks: [Option<usize>; 4],
    speed: [Option<usize>; 3],
    rates: [Option<usize>; 3],
    battery: [Option<usize>; 3],
    height: Option<usize>,
    controller: Option<usize>,
    pub(crate) exact_attitude: bool,
    pub(crate) rotors: usize,
}

impl Layout {
    /// The layout of rows under the column names `names`, or what is
    /// missing for the craft to be drawn from them.
    pub(crate) fn of(names: &[&str]) -> Result<Self, String> {
        let column = |name: &str| names.iter().position(|n| *n == name);
        let need = |name: &str| column(name).ok_or(format!("the log has no column {name}"));
        let time = need("time_s")?;
        let place = [need("east_m")?, need("up_m")?, need("north_m")?];
        let whole = [column("qx"), column("qy"), column("qz"), column("qw")];
        let angles = [column("roll_deg"), column("pitch_deg"), column("heading_deg")];
        let exact_attitude = whole.iter().all(|c| c.is_some());
        if !exact_attitude && angles.iter().any(|c| c.is_none()) {
            return Err("the log has no attitude".into());
        }
        let numbered = |stem: &str| -> Vec<usize> { (1..=MAX_ROTORS).map_while(|i| column(&format!("{stem}{i}"))).collect() };
        let (motors, rpms) = (numbered("motor"), numbered("rpm"));
        let rotors = motors.len().max(rpms.len()).max(1);
        Ok(Self {
            columns: names.len(),
            time,
            place,
            whole,
            angles,
            motors,
            rpms,
            surfaces: [column("aileron"), column("elevator"), column("rudder"), column("airbrake")],
            armed: column("armed"),
            mode: column("mode"),
            on_ground: column("on_ground"),
            mark: column("mark"),
            sticks: [column("throttle"), column("roll_stick"), column("pitch_stick"), column("yaw_stick")],
            speed: [column("east_ms"), column("up_ms"), column("north_ms")],
            rates: [column("roll_rate_dps"), column("pitch_rate_dps"), column("yaw_rate_dps")],
            battery: [column("battery_v"), column("battery_a"), column("used_mah")],
            height: column("height_m"),
            controller: column("controller"),
            exact_attitude,
            rotors,
        })
    }

    /// A row's cells as the craft at that moment: the sim's clock, the
    /// craft (its `time` and `put` are the caller's to say) and the mark
    /// made, or 0. `None` of a row cut short, as the last of a game that
    /// went down may be, or without a time.
    pub(crate) fn sample(&self, cells: &[&str]) -> Option<(f64, Sample, u32)> {
        if cells.len() < self.columns {
            return None;
        }
        let number = |c: usize| cells[c].parse::<f32>().unwrap_or(0.0);
        let maybe = |c: Option<usize>| c.map_or(0.0, number);
        let t = cells[self.time].parse::<f64>().ok()?;
        let (place, speed, rates, battery, whole, angles) = (self.place, self.speed, self.rates, self.battery, self.whole, self.angles);
        let mut state = State {
            position: Vec3::new(number(place[0]), number(place[1]), -number(place[2])),
            velocity: Vec3::new(maybe(speed[0]), maybe(speed[1]), -maybe(speed[2])),
            // About the body's axes, as `line` wrote them.
            angular_velocity: Vec3::new(maybe(rates[1]), -maybe(rates[2]), -maybe(rates[0])) * (std::f32::consts::PI / 180.0),
            battery_voltage: maybe(battery[0]),
            battery_current: maybe(battery[1]),
            battery_used_ah: maybe(battery[2]) / 1000.0,
            ..State::default()
        };
        state.rotation = if self.exact_attitude {
            let q = Quat::from_xyzw(maybe(whole[0]), maybe(whole[1]), maybe(whole[2]), maybe(whole[3]));
            if q.length_squared() > 0.5 { q.normalize() } else { Quat::IDENTITY }
        } else {
            from_attitude(maybe(angles[0]), maybe(angles[1]), maybe(angles[2]))
        };
        let mut signals = [0.0; MAX_ROTORS];
        for (i, c) in self.motors.iter().enumerate() {
            signals[i] = number(*c);
        }
        for i in 0..self.rotors {
            state.rotor_speed[i] = match self.rpms.get(i) {
                Some(c) => number(*c) * std::f32::consts::TAU / 60.0,
                None => signals[i] * GUESSED_TOP_SPEED,
            };
        }
        let is_armed = self.armed.is_none_or(|c| cells[c] == "1");
        let mut moved = [0.0; MAX_SURFACES];
        for (i, c) in self.surfaces.iter().enumerate() {
            moved[i] = maybe(*c);
        }
        let marked = self.mark.and_then(|c| cells[c].parse::<u32>().ok()).unwrap_or(0);
        let sticks = self.sticks;
        Some((
            t,
            Sample {
                time: 0.0,
                armed: is_armed,
                mode: match self.mode.map_or("", |c| cells[c]) {
                    "watch" => FlightMode::ViewOnly,
                    "angle" => FlightMode::Angle,
                    "horizon" => FlightMode::Horizon,
                    _ => FlightMode::Acro,
                },
                input: PilotInput {
                    throttle: maybe(sticks[0]),
                    roll: maybe(sticks[1]),
                    pitch: maybe(sticks[2]),
                    yaw: maybe(sticks[3]),
                    arm_switch: is_armed,
                    ..PilotInput::default()
                },
                state,
                motors: signals,
                surfaces: moved,
                height: maybe(self.height),
                on_ground: self.on_ground.is_some_and(|c| cells[c] == "1"),
                put: false,
            },
            marked,
        ))
    }
}

impl Recording {
    /// The log at `path`, or why it cannot be shown.
    pub fn read(path: &Path) -> Result<Self, String> {
        let text = fs::read_to_string(path).map_err(|e| format!("{}: {e}", path.display()))?;
        Self::parse(&text)
    }

    /// A log's text, or why it cannot be shown.
    pub fn parse(text: &str) -> Result<Self, String> {
        let mut lines = text.lines().peekable();
        let mut recording = Recording { version: 1, ..Recording::default() };
        if let Some(first) = lines.peek().filter(|l| l.starts_with('#')) {
            let said = first.strip_prefix(ABOUT.trim_end_matches(|c: char| c.is_ascii_digit())).ok_or("not a POLOT flight log")?;
            let mut parts = said.split(';');
            recording.version = parts.next().and_then(|n| n.trim().parse().ok()).ok_or("not a POLOT flight log")?;
            recording.about = pairs(parts);
            lines.next();
        }
        let names: Vec<&str> = lines.next().unwrap_or("").split(',').collect();
        if !names.join(",").starts_with(COLUMNS) {
            return Err("not a POLOT flight log".into());
        }
        let layout = Layout::of(&names)?;
        recording.exact_attitude = layout.exact_attitude;
        recording.rotors = layout.rotors;

        let mut cells: Vec<&str> = Vec::with_capacity(names.len());
        let mut clock = 0.0f64;
        let mut now = 0.0f64;
        for line in lines {
            if let Some(note) = line.strip_prefix('#') {
                let note = note.trim();
                if !note.starts_with(END.trim_start_matches("# ")) && !note.is_empty() {
                    recording.notes.push((now, note.to_string()));
                }
                continue;
            }
            cells.clear();
            cells.extend(line.split(','));
            let Some((t, mut sample, marked)) = layout.sample(&cells) else { continue };
            let first = recording.samples.is_empty();
            let step = t - clock;
            let put = !first && !(0.0..=SAME_FLIGHT).contains(&step);
            if first {
                recording.clock_at_start = t;
                recording.controller = layout.controller.map_or("", |c| cells[c]).to_string();
            } else if put {
                // The moment after: a row's length on.
                now += STEPS_PER_ROW as f64 / 1000.0;
                recording.resets.push(now);
            } else {
                now += step;
            }
            clock = t;
            if marked != 0 {
                recording.marks.push((now, marked));
            }
            sample.time = now;
            sample.put = put;
            recording.samples.push(sample);
        }
        if recording.samples.is_empty() {
            return Err("the log has no rows: nothing was flown".into());
        }
        Ok(recording)
    }

    /// How long the recording is, s.
    pub fn length(&self) -> f64 {
        self.samples.last().map_or(0.0, |s| s.time)
    }

    /// What the first line says under `key`, or "".
    pub fn said(&self, key: &str) -> &str {
        self.about.iter().find(|(k, _)| k == key).map_or("", |(_, v)| v.as_str())
    }

    /// The craft at `time` (kept within the recording): between two rows,
    /// what lies between them, the attitude turned the short way round.
    /// What is one thing or the other (armed, the flight mode, on the
    /// ground) is the earlier row's. `None` of a recording without rows.
    pub fn at(&self, time: f64) -> Option<Sample> {
        let time = time.clamp(0.0, self.length());
        let after = self.samples.partition_point(|s| s.time <= time);
        let a = *self.samples.get(after.saturating_sub(1))?;
        let Some(b) = self.samples.get(after).filter(|b| after > 0 && !b.put && b.time > a.time) else {
            return Some(Sample { time, ..a });
        };
        let f = ((time - a.time) / (b.time - a.time)) as f32;
        let mix = |x: f32, y: f32| x + (y - x) * f;
        let (sa, sb) = (&a.state, &b.state);
        let mut state = State {
            position: sa.position.lerp(sb.position, f),
            velocity: sa.velocity.lerp(sb.velocity, f),
            rotation: sa.rotation.slerp(sb.rotation, f),
            angular_velocity: sa.angular_velocity.lerp(sb.angular_velocity, f),
            battery_voltage: mix(sa.battery_voltage, sb.battery_voltage),
            battery_current: mix(sa.battery_current, sb.battery_current),
            battery_used_ah: mix(sa.battery_used_ah, sb.battery_used_ah),
            ..*sa
        };
        let mut motors = a.motors;
        for i in 0..MAX_ROTORS {
            state.rotor_speed[i] = mix(sa.rotor_speed[i], sb.rotor_speed[i]);
            motors[i] = mix(a.motors[i], b.motors[i]);
        }
        let mut surfaces = a.surfaces;
        for i in 0..MAX_SURFACES {
            surfaces[i] = mix(a.surfaces[i], b.surfaces[i]);
        }
        let input = PilotInput {
            throttle: mix(a.input.throttle, b.input.throttle),
            roll: mix(a.input.roll, b.input.roll),
            pitch: mix(a.input.pitch, b.input.pitch),
            yaw: mix(a.input.yaw, b.input.yaw),
            ..a.input
        };
        Some(Sample { time, input, state, motors, surfaces, height: mix(a.height, b.height), ..a })
    }
}

/// The attitude that `attitude` reads as this bank, pitch and heading,
/// degrees.
pub fn from_attitude(roll: f32, pitch: f32, heading: f32) -> Quat {
    Quat::from_rotation_y(-heading.to_radians()) * Quat::from_rotation_x(pitch.to_radians()) * Quat::from_rotation_z(-roll.to_radians())
}

/// `key=value` parts as pairs, each trimmed; a part without `=` is left out.
pub(crate) fn pairs<'a>(parts: impl Iterator<Item = &'a str>) -> Vec<(String, String)> {
    parts.filter_map(|p| p.split_once('=')).map(|(k, v)| (k.trim().to_string(), v.trim().to_string())).collect()
}

/// What a list of flights says of one, without reading it into memory.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Summary {
    /// What the first line says of the flight; empty of an old log.
    pub about: Vec<(String, String)>,
    pub rows: u64,
    pub marks: u64,
    /// The last note of each kind.
    pub notes: Vec<String>,
}

impl Summary {
    /// How long the flight is, s: its rows, at 100 a second.
    pub fn length(&self) -> f64 {
        self.rows as f64 * STEPS_PER_ROW as f64 / 1000.0
    }
}

/// What the log at `path` says of itself, by its first and last lines; one
/// that was never closed (the game went down), or from before there was a
/// last line, is read through for its rows and marks. `None` if the file
/// is not a flight log of ours.
pub fn summary(path: &Path) -> Option<Summary> {
    use std::io::{BufRead, BufReader, Read, Seek, SeekFrom};
    let mut file = File::open(path).ok()?;
    let mut summary = Summary::default();
    let mut first = String::new();
    let mut reader = BufReader::with_capacity(1 << 16, &mut file);
    reader.read_line(&mut first).ok()?;
    if first.starts_with(ABOUT) {
        summary.about = pairs(first.trim_end().split(';').skip(1));
        first.clear();
        reader.read_line(&mut first).ok()?;
    }
    if !first.starts_with(COLUMNS) {
        return None;
    }
    // The last line, if it is the one a closed log ends with.
    let size = file.metadata().ok()?.len();
    let mut tail = Vec::new();
    file.seek(SeekFrom::Start(size.saturating_sub(2048))).ok()?;
    file.read_to_end(&mut tail).ok()?;
    let tail = String::from_utf8_lossy(&tail);
    if let Some(end) = tail.trim_end().rsplit('\n').next().and_then(|l| l.strip_prefix(END)) {
        for part in end.split(';').map(str::trim).filter(|p| !p.is_empty()) {
            match part.split_once('=') {
                Some(("rows", n)) => summary.rows = n.parse().unwrap_or(0),
                Some(("marks", n)) => summary.marks = n.parse().unwrap_or(0),
                _ => summary.notes.push(part.to_string()),
            }
        }
        return Some(summary);
    }
    file.seek(SeekFrom::Start(0)).ok()?;
    let from_end = mark_from_end(first.as_bytes());
    let mut columns = false;
    for line in BufReader::with_capacity(1 << 16, file).split(b'\n') {
        let line = line.ok()?;
        if line.starts_with(b"#") {
            continue;
        }
        if !columns {
            columns = true;
            continue;
        }
        summary.rows += 1;
        // Every other row has 0 in the mark's column.
        let line = line.strip_suffix(b"\r").unwrap_or(&line);
        if line.rsplitn(3, |&b| b == b',').nth(from_end).is_some_and(|mark| mark != b"0") {
            summary.marks += 1;
        }
    }
    Some(summary)
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A log of 0.9.2 or 0.10.0 ends its rows with the mark, not with the
    /// controller: time on the ground is not a marked moment in it.
    #[test]
    fn a_log_from_before_the_controller_column_has_only_its_own_marks() {
        let dir = std::env::temp_dir().join(format!("polot-old-marks-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let (plain, marked_once) = (dir.join("2026-12-22_10-00-00_flat_racer.csv"), dir.join("2026-12-22_10-01-00_flat_racer.csv"));
        let head = "time_s,armed,mode,on_ground,mark\n";
        std::fs::write(&plain, format!("{head}0.00,0,acro,1,0\n0.01,1,acro,1,0\n0.02,1,acro,0,0\n")).unwrap();
        std::fs::write(&marked_once, format!("{head}0.00,0,acro,1,0\n0.01,1,acro,0,1\n0.02,1,acro,0,0\n")).unwrap();
        let of = |path: &Path| summary(path).map(|s| (s.rows, s.marks));
        assert_eq!(of(&plain), Some((3, 0)));
        assert_eq!(of(&marked_once), Some((3, 1)));
        assert_eq!(marked(&plain, &|| false), Some(false));
        assert_eq!(marked(&marked_once, &|| false), Some(true));
        let _ = std::fs::remove_dir_all(&dir);
    }
    use polot_core::glam::Quat;

    /// A made-up flights folder: each log named, of `rows` rows, with or
    /// without a mark, each a minute older than the one before.
    fn folder(tag: &str, logs: &[(&str, usize, bool)]) -> PathBuf {
        let dir = std::env::temp_dir().join(format!("polot-flights-{tag}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        let now = std::time::SystemTime::now();
        for (age, (name, rows, mark)) in logs.iter().enumerate() {
            let mut text = header(4) + "\n";
            for i in 0..*rows {
                let marked = *mark && i == rows / 2;
                text += &format!("{},built-in\n", line(&row(true, marked as u32), 4));
            }
            // (As the game writes them now: what it is first, the end last.)
            text = format!("{ABOUT}; map=res://maps/valley.tscn\n{text}{END}; rows={rows}; marks={}\n", *mark as u8);
            let path = dir.join(name);
            fs::write(&path, text).unwrap();
            let when = now - std::time::Duration::from_secs(60 * age as u64);
            File::options().write(true).open(&path).unwrap().set_modified(when).unwrap();
        }
        dir
    }

    fn names(dir: &Path) -> Vec<String> {
        let mut names: Vec<String> =
            fs::read_dir(dir).unwrap().map(|e| e.unwrap().file_name().into_string().unwrap()).collect();
        names.sort();
        names
    }

    #[test]
    fn the_oldest_logs_go_and_marked_ones_never() {
        let never = || false;
        // Newest first: e is the oldest. c has a mark in it.
        let logs = [("a.csv", 10, false), ("b.csv", 10, false), ("c.csv", 10, true), ("d.csv", 10, false), ("e.csv", 10, false)];
        let dir = folder("count", &logs);
        // Something else in the folder: not ours to delete, whatever its age.
        fs::write(dir.join("notes.csv"), "lap,time\n1,34.2\n").unwrap();
        fs::write(dir.join("readme.txt"), "mine").unwrap();
        let old = std::time::SystemTime::now() - std::time::Duration::from_secs(86_400);
        File::options().write(true).open(dir.join("notes.csv")).unwrap().set_modified(old).unwrap();
        assert_eq!(logs_in(&dir).0, 6);
        // The newest two: c stays for its mark, and counts.
        let done = tidy(&dir, Keeping { flights: 2, bytes: 0 }, &never);
        assert_eq!((done.deleted, done.kept_for_their_marks), (2, 1));
        assert_eq!(names(&dir), ["a.csv", "b.csv", "c.csv", "notes.csv", "readme.txt"]);
        // Done again, nothing more goes.
        assert_eq!(tidy(&dir, Keeping { flights: 2, bytes: 0 }, &never).deleted, 0);
        // No limit at all: nothing goes.
        assert_eq!(tidy(&dir, Keeping { flights: 0, bytes: 0 }, &never), Tidied::default());
        // The newest always stays.
        assert_eq!(tidy(&dir, Keeping { flights: 1, bytes: 1 }, &never).deleted, 1);
        assert_eq!(names(&dir), ["a.csv", "c.csv", "notes.csv", "readme.txt"]);
        let _ = fs::remove_dir_all(&dir);
        // A folder that is not there.
        assert_eq!(tidy(&dir, Keeping { flights: 1, bytes: 1 }, &never), Tidied::default());
        assert_eq!(logs_in(&dir), (0, 0));
    }

    #[test]
    fn logs_go_by_their_size_too_whichever_limit_comes_first() {
        let never = || false;
        let logs = [("a.csv", 100, false), ("b.csv", 100, false), ("c.csv", 100, false), ("d.csv", 2, false)];
        let dir = folder("size", &logs);
        let one = fs::metadata(dir.join("a.csv")).unwrap().len();
        let small = fs::metadata(dir.join("d.csv")).unwrap().len();
        // Room for two and a half of the large ones: from the third on
        // they go, the small old one too (no gaps are left in the past).
        let done = tidy(&dir, Keeping { flights: 200, bytes: one * 5 / 2 }, &never);
        assert_eq!(names(&dir), ["a.csv", "b.csv"]);
        assert_eq!((done.deleted, done.freed), (2, one + small));
        assert_eq!(logs_in(&dir), (2, one * 2));
        // The count comes first here.
        assert_eq!(tidy(&dir, Keeping { flights: 1, bytes: one * 10 }, &never).deleted, 1);
        assert_eq!(names(&dir), ["a.csv"]);
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn a_tidying_told_to_stop_deletes_nothing_more() {
        let dir = folder("stop", &[("a.csv", 5, false), ("b.csv", 5, false), ("c.csv", 5, false)]);
        assert_eq!(tidy(&dir, Keeping { flights: 1, bytes: 0 }, &|| true), Tidied::default());
        assert_eq!(names(&dir).len(), 3);
        let _ = fs::remove_dir_all(&dir);
    }

    fn row(armed: bool, mark: u32) -> Row {
        Row {
            time: 1.5,
            armed,
            mode: FlightMode::Angle,
            input: PilotInput { throttle: 0.5, ..PilotInput::default() },
            state: State { position: Vec3::new(3.0, 2.0, -4.0), ..State::default() },
            motors: [0.25; MAX_ROTORS],
            surfaces: [0.0, 0.25, 0.0, 0.0],
            height: 2.0,
            on_ground: false,
            gps: GpsReading::default(),
            mark,
        }
    }

    #[test]
    fn a_line_has_a_value_for_every_column() {
        let columns = header(4).split(',').count();
        let l = line(&row(true, 7), 4);
        assert_eq!(l.split(',').count() + 1, columns);
        assert!(l.starts_with("1.500,1,angle,0.500,"));
        // East 3, north 4, up 2.
        assert!(l.contains(",3.000,4.000,2.000,"));
        // Level, the elevator a quarter up, in the air, mark 7.
        assert!(l.ends_with(",0.00000,0.00000,0.00000,1.00000,0,0.25,0,0,0,7"), "{l}");
    }

    #[test]
    fn attitude_reads_as_a_pilot_would() {
        let level = State::default();
        assert_eq!(attitude(&level), (0.0, 0.0, 0.0));
        // Turned to face east: a quarter turn clockwise seen from above.
        let east = State { rotation: Quat::from_rotation_y(-90f32.to_radians()), ..State::default() };
        assert!((attitude(&east).2 - 90.0).abs() < 0.01);
        // Nose up 10 degrees: a turn about the right-hand axis.
        let up = State { rotation: Quat::from_rotation_x(10f32.to_radians()), ..State::default() };
        assert!((attitude(&up).1 - 10.0).abs() < 0.01);
        // Right side down 20 degrees: a turn about the nose, -Z.
        let banked = State { rotation: Quat::from_rotation_z(-20f32.to_radians()), ..State::default() };
        assert!((attitude(&banked).0 - 20.0).abs() < 0.01);
    }

    #[test]
    fn nothing_is_written_until_the_craft_arms() {
        let dir = std::env::temp_dir().join(format!("polot-flight-log-{}", std::process::id()));
        let path = dir.join("sub/flight.csv");
        {
            let mut log = FlightLog::new(path.clone(), 4, "built-in");
            log.push(row(false, 0));
        }
        assert!(!path.exists());
        {
            let mut log = FlightLog::new(path.clone(), 4, "built-in");
            log.push(row(false, 0));
            log.push(row(true, 0));
            log.push(row(false, 1));
        }
        let text = fs::read_to_string(&path).unwrap();
        let lines: Vec<&str> = text.lines().collect();
        assert_eq!(lines.len(), 5, "what it is, the header, the armed row and what follows, the end");
        assert_eq!(lines[0], ABOUT);
        assert!(lines[1].starts_with(COLUMNS));
        assert!(lines[3].ends_with(",1,built-in"));
        assert_eq!(lines[4], "# end; rows=2; marks=1");
        let _ = fs::remove_dir_all(&dir);
    }

    /// A row of a flight: at `time` on the sim's clock, `east` metres
    /// east, turned `heading` degrees.
    fn flown(time: f64, east: f32, heading: f32, mark: u32) -> Row {
        let mut state = State { position: Vec3::new(east, 2.0, -4.0), ..State::default() };
        state.rotation = from_attitude(10.0, -5.0, heading);
        state.velocity = Vec3::new(1.0, 0.0, 0.0);
        state.rotor_speed = [900.0; MAX_ROTORS];
        Row { time, state, ..row(true, mark) }
    }

    #[test]
    fn a_log_written_is_read_back_as_it_was_flown() {
        let dir = std::env::temp_dir().join(format!("polot-flight-read-{}", std::process::id()));
        let path = dir.join("flight.csv");
        {
            let mut log = FlightLog::about(path.clone(), 4, "built-in", "map=res://maps/valley.tscn; craft=racer; wind=12,270");
            log.note("race before the first arming: not written");
            log.push(flown(5.00, 1.0, 350.0, 0));
            log.push(flown(5.01, 2.0, 10.0, 0));
            log.note("race lap=1; best=0");
            log.push(flown(5.02, 3.0, 30.0, 3));
            // Asked to be on the disk now: read while still being written.
            log.flush();
            assert_eq!(Recording::read(&path).unwrap().samples.len(), 3);
            log.note("race lap=2; best=31.5");
            // A reset: the sim's clock starts again, somewhere else.
            log.push(flown(0.01, 50.0, 90.0, 0));
            log.push(flown(0.02, 51.0, 90.0, 0));
        }
        let text = fs::read_to_string(&path).unwrap();
        assert!(text.starts_with("# POLOT flight log 2; map=res://maps/valley.tscn; craft=racer; wind=12,270\ntime_s,"));
        assert!(text.ends_with("# end; rows=5; marks=1; race lap=2, best=31.5\n"), "{text}");
        let r = Recording::read(&path).unwrap();
        assert_eq!((r.version, r.rotors, r.controller.as_str(), r.exact_attitude), (2, 4, "built-in", true));
        assert_eq!((r.said("map"), r.said("craft"), r.said("wind"), r.said("track")), ("res://maps/valley.tscn", "racer", "12,270", ""));
        assert_eq!(r.samples.len(), 5);
        assert!((r.clock_at_start - 5.0).abs() < 1e-9);
        // Its own clock: from nothing, and on through the reset.
        assert!((r.length() - 0.04).abs() < 1e-9, "{}", r.length());
        assert_eq!(r.resets.len(), 1);
        assert!((r.resets[0] - 0.03).abs() < 1e-9);
        assert_eq!(r.marks.len(), 1);
        assert_eq!(r.marks[0].1, 3);
        assert_eq!(r.notes.len(), 2);
        assert!((r.notes[0].0 - 0.01).abs() < 1e-9 && r.notes[0].1 == "race lap=1; best=0");
        // Half way between two rows: half way, and turned the short way
        // round through north.
        let s = r.at(0.005).unwrap();
        assert!((s.state.position - Vec3::new(1.5, 2.0, -4.0)).length() < 1e-3, "{:?}", s.state.position);
        let (roll, pitch, heading) = attitude(&s.state);
        assert!((roll - 10.0).abs() < 0.2 && (pitch + 5.0).abs() < 0.2 && heading.abs().min((heading - 360.0).abs()) < 0.2, "{roll} {pitch} {heading}");
        assert!((s.state.rotor_speed[0] - 900.0).abs() < 1.0 && s.state.rotor_speed[4] == 0.0);
        assert!((s.surfaces[1] - 0.25).abs() < 1e-6 && (s.input.throttle - 0.5).abs() < 1e-6 && s.armed);
        // On a row, the row; over the reset nothing is drawn in between.
        assert!((r.at(0.01).unwrap().state.position.x - 2.0).abs() < 1e-3);
        assert!((r.at(0.025).unwrap().state.position.x - 3.0).abs() < 1e-3);
        assert!((r.at(0.03).unwrap().state.position.x - 50.0).abs() < 1e-3);
        // Before the start and after the end: the first and the last.
        assert!((r.at(-1.0).unwrap().state.position.x - 1.0).abs() < 1e-3);
        assert!((r.at(99.0).unwrap().state.position.x - 51.0).abs() < 1e-3);
        // The same moment asked for twice is the same.
        assert_eq!(r.at(0.0123).unwrap().state.position, r.at(0.0123).unwrap().state.position);

        // The list's line of it, from the first and the last line alone.
        let s = summary(&path).unwrap();
        assert_eq!((s.rows, s.marks), (5, 1));
        assert_eq!(s.notes, ["race lap=2, best=31.5"]);
        assert_eq!(s.about[0], ("map".to_string(), "res://maps/valley.tscn".to_string()));
        // Never closed (the game went down): counted through.
        let cut = text.rsplit_once("# end").unwrap().0;
        fs::write(&path, cut).unwrap();
        let s = summary(&path).unwrap();
        assert_eq!((s.rows, s.marks, s.notes.len()), (5, 1, 0));
        assert_eq!(marked(&path, &|| false), Some(true));
        fs::write(dir.join("other.csv"), "lap,time\n1,34.2\n").unwrap();
        assert_eq!(summary(&dir.join("other.csv")), None);
        assert!(Recording::read(&dir.join("other.csv")).is_err());
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn a_log_from_before_the_first_line_is_read_too() {
        // As 0.11 wrote them: the column names first, the attitude as
        // bank, pitch and heading only, places to the centimetre.
        let old = "time_s,armed,mode,throttle,roll_stick,pitch_stick,yaw_stick,east_m,north_m,up_m,height_m,speed_ms,east_ms,north_ms,up_ms,roll_deg,pitch_deg,heading_deg,roll_rate_dps,pitch_rate_dps,yaw_rate_dps,motor1,motor2,motor3,motor4,rpm1,rpm2,rpm3,rpm4,battery_v,battery_a,used_mah,gps_fix,gps_sats,gps_east_m,gps_north_m,gps_up_m,on_ground,mark,controller\n\
0.190,1,angle,0.400,0.000,0.100,0.000,1.00,4.00,2.00,2.00,3.00,3.00,0.00,0.00,20.0,10.0,90.0,0.0,0.0,0.0,0.5,0.5,0.5,0.5,6000,6000,6000,6000,16.00,6.54,1.5,3,12,1.00,4.00,2.00,0,0,built-in\n\
0.200,1,angle,0.400,0.000,0.100,0.000,1.03,4.00,2.00,2.00,3.00,3.00,0.00,0.00,20.0,10.0,90.0,0.0,0.0,0.0,0.5,0.5,0.5,0.5,6000,6000,6000,6000,16.00,6.54,1.5,3,12,1.03,4.00,2.00,0,2,built-in\n";
        let r = Recording::parse(old).unwrap();
        assert_eq!((r.version, r.rotors, r.samples.len(), r.exact_attitude), (1, 4, 2, false));
        assert!(r.about.is_empty() && r.said("map").is_empty());
        let s = r.at(0.0).unwrap();
        assert_eq!(s.state.position, Vec3::new(1.0, 2.0, -4.0));
        assert_eq!(s.mode, FlightMode::Angle);
        let (roll, pitch, heading) = attitude(&s.state);
        assert!((roll - 20.0).abs() < 0.01 && (pitch - 10.0).abs() < 0.01 && (heading - 90.0).abs() < 0.01);
        assert!((s.state.rotor_speed[0] - 628.3).abs() < 0.1);
        assert!((s.state.battery_used_ah - 0.0015).abs() < 1e-6);
        assert_eq!(r.marks.len(), 1);
        // Without rotor speeds: guessed from the motors' signals.
        let bare = old.replace("rpm", "was");
        let r = Recording::parse(&bare).unwrap();
        assert!((r.at(0.0).unwrap().state.rotor_speed[0] - 0.5 * GUESSED_TOP_SPEED).abs() < 0.1);
        assert!(Recording::parse(old.lines().next().unwrap()).is_err(), "no rows");
    }
}
