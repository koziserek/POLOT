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

use std::fs::{self, File};
use std::io::{self, BufWriter, Write};
use std::path::{Path, PathBuf};
use std::sync::mpsc::{sync_channel, Receiver, SyncSender, TrySendError};
use std::thread::{self, JoinHandle};

use polot_core::glam::Vec3;
use polot_core::{FlightMode, GpsFix, GpsReading, PerRotor, State, MAX_ROTORS};

use crate::input::PilotInput;

/// Sim steps (1 kHz) to a row.
pub const STEPS_PER_ROW: u32 = 10;

/// Rows that may wait for the writer: ten seconds' worth.
const QUEUE: usize = 1000;

/// One row: the craft, the sticks and the controller at a moment.
#[derive(Clone, Copy, Debug)]
pub struct Row {
    pub time: f64,
    pub armed: bool,
    pub mode: FlightMode,
    pub input: PilotInput,
    pub state: State,
    pub motors: PerRotor,
    /// Clearance over whatever is below, m (as far as the sim looks).
    pub height: f32,
    pub on_ground: bool,
    pub gps: GpsReading,
    /// The mark made at this moment, or 0.
    pub mark: u32,
}

/// The writer of one flight's log.
pub struct FlightLog {
    rows: Option<SyncSender<Row>>,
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
        let (tx, rx) = sync_channel(QUEUE);
        let rotors = rotors.clamp(1, MAX_ROTORS);
        let writer = {
            let path = path.clone();
            // (A comma would make two columns of it.)
            let controller = controller.replace(',', ";");
            thread::Builder::new()
                .name("polot-flight-log".into())
                .spawn(move || {
                    if let Err(e) = write_rows(&path, rotors, &controller, rx) {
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
            match tx.try_send(row) {
                Ok(()) => {}
                Err(TrySendError::Full(_)) => self.dropped += 1,
                Err(TrySendError::Disconnected(_)) => self.rows = None,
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
    columns.extend(
        ["battery_v", "battery_a", "used_mah", "gps_fix", "gps_sats", "gps_east_m", "gps_north_m", "gps_up_m", "on_ground", "mark", "controller"]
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
        "{:.3},{},{mode},{:.3},{:.3},{:.3},{:.3},{:.2},{:.2},{:.2},{:.2},{:.2},{:.2},{:.2},{:.2},{:.1},{:.1},{:.1},{:.1},{:.1},{:.1}",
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
    let _ = write!(
        out,
        ",{:.2},{:.2},{:.1},{fix},{},{:.2},{:.2},{:.2},{},{}",
        s.battery_voltage,
        s.battery_current,
        s.battery_used_ah * 1000.0,
        g.satellites,
        g.position.x,
        -g.position.z,
        g.position.y,
        row.on_ground as u8,
        row.mark,
    );
    out
}

fn write_rows(path: &Path, rotors: usize, controller: &str, rows: Receiver<Row>) -> io::Result<()> {
    let mut file: Option<BufWriter<File>> = None;
    for row in rows {
        if file.is_none() {
            if !row.armed {
                continue;
            }
            if let Some(dir) = path.parent() {
                fs::create_dir_all(dir)?;
            }
            let mut f = BufWriter::with_capacity(1 << 16, File::create(path)?);
            writeln!(f, "{}", header(rotors))?;
            file = Some(f);
        }
        let f = file.as_mut().unwrap();
        writeln!(f, "{},{controller}", line(&row, rotors))?;
        // A mark is on disk at once, should the game go down after it.
        if row.mark != 0 {
            f.flush()?;
        }
    }
    if let Some(mut f) = file {
        f.flush()?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use polot_core::glam::Quat;

    fn row(armed: bool, mark: u32) -> Row {
        Row {
            time: 1.5,
            armed,
            mode: FlightMode::Angle,
            input: PilotInput { throttle: 0.5, ..PilotInput::default() },
            state: State { position: Vec3::new(3.0, 2.0, -4.0), ..State::default() },
            motors: [0.25; MAX_ROTORS],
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
        assert!(l.contains(",3.00,4.00,2.00,"));
        assert!(l.ends_with(",0,7"));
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
        assert_eq!(lines.len(), 3, "the header, then the armed row and what follows");
        assert!(lines[2].ends_with(",1,built-in"));
        let _ = fs::remove_dir_all(&dir);
    }
}
