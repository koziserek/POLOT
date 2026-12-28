use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};

use polot_core::glam::Vec3;
use polot_core::{Controls, Craft, FcLinkStats, FcStatus, FlowReading, GpsReading, Line, Range, Sim, State, PerRotor, Surfaces, TowFlight, MAX_ROTORS, MAX_SURFACES};

use crate::flight_log::{FlightLog, Row, STEPS_PER_ROW};
use crate::pair_log::PairLog;
use crate::input::{InputHub, PilotInput};
use crate::sched::{make_responsive, Scheduling};

/// Timing health of the sim loop over the last second.
#[derive(Clone, Copy, Debug, Default)]
pub struct LoopStats {
    /// Steps actually run per second.
    pub rate_hz: f32,
    /// Worst lateness of a step against its deadline, µs.
    pub max_late_us: f32,
    /// Steps that started more than 250 µs late.
    pub late_steps: u32,
    /// Longest a single step took to compute, µs.
    pub max_step_us: f32,
    /// Times the loop fell so far behind it had to drop simulated time.
    pub overruns: u32,
    /// Link health of an out-of-process flight controller, if one is in use.
    pub fc_link: Option<FcLinkStats>,
    /// How the loop's thread is scheduled; `None` until the first report.
    pub scheduling: Option<Scheduling>,
}

/// A consistent copy of the sim, published after every step.
#[derive(Clone, Copy, Debug)]
pub struct Snapshot {
    pub state: State,
    pub motor_commands: PerRotor,
    /// Control surface positions, -1..1.
    pub surface_commands: Surfaces,
    pub on_ground: bool,
    /// Height above whatever is straight below, m, as far as `HEIGHT_REACH`.
    /// For show (motion blur), not for flying: refreshed every 20 ms.
    pub height: f32,
    /// The downward rangefinder's latest reading, noise and all.
    pub range: Range,
    /// The optical flow sensor's latest reading, if it has made one.
    pub flow: Option<FlowReading>,
    pub armed: bool,
    /// Frozen by `Runtime::set_paused`: nothing moves until it is released.
    pub paused: bool,
    /// Stepped by hand: drawn exactly as it is, not coasted forward.
    pub manual: bool,
    pub input: PilotInput,
    /// Simulated time, s.
    pub sim_time: f64,
    /// How many times the craft has been put back on its pad, whoever asked
    /// (a key, a button on the radio, a change of flight controller).
    pub resets: u32,
    /// Wall-clock instant `state` is valid for.
    pub valid_at: Instant,
    pub stats: LoopStats,
    /// What the GPS receiver last reported.
    pub gps: GpsReading,
    /// In a tow flight: the other craft and the line. `None` flying alone.
    pub pair: Option<PairSnapshot>,
}

/// What a tow flight adds to a [`Snapshot`], whose own state, motors,
/// surfaces and the rest are the active craft's: the one the pilot is with.
/// With two pilots (`Runtime::start_pair_two`) the second's snapshot is of
/// their craft the same way, and `active` and the companion are as they
/// see it.
#[derive(Clone, Copy, Debug)]
pub struct PairSnapshot {
    /// Which of the two the pilot is with.
    pub active: Craft,
    /// The other one, for drawing it.
    pub companion: State,
    pub companion_motors: PerRotor,
    pub companion_surfaces: Surfaces,
    pub companion_on_ground: bool,
    /// The two ends of the line, the tug's first, world frame.
    pub hooks: (Vec3, Vec3),
    /// Whether the line is whole, let go or broken; the pull in it and the
    /// load its weak link parts at, N; its length, m.
    pub line: Line,
    pub tension: f32,
    pub weak_link: f32,
    pub line_length: f32,
    /// What the tug and the glider are doing, in a few words ("pilot" for
    /// the one the pilot flies).
    pub phases: [&'static str; 2],
    /// Flown by its program even while the pilot is with it, tug then glider.
    pub autonomous: [bool; 2],
    /// Two pilots, one with each craft.
    pub two_pilots: bool,
    /// Where the glider's program lands it.
    pub spot: Vec3,
    /// Why the tug's program will not set off, for the readout: what
    /// stands in the ways the programs fly (`TowFlight::survey`). Empty
    /// when they are clear.
    pub blocked: &'static str,
}

impl Snapshot {
    /// Longest gap in sim updates that drawing will bridge, s.
    pub(crate) const MAX_COAST: f32 = 0.025;

    /// The state as it should be drawn at `now`: the snapshot coasted
    /// forward over the fraction of a step since it was taken.
    pub fn state_at(&self, now: Instant) -> State {
        if self.paused || self.manual {
            return self.state;
        }
        let age = now.saturating_duration_since(self.valid_at).as_secs_f32();
        // Coasting also hides the odd late step on a busy machine. Past a
        // few frames' worth the loop has really stalled: freeze rather than
        // fly off.
        self.state.extrapolated(age.min(Self::MAX_COAST))
    }

    /// The other craft of a tow flight as it should be drawn at `now`,
    /// coasted as `state_at` coasts the pilot's.
    pub fn companion_at(&self, now: Instant) -> Option<State> {
        let pair = self.pair.as_ref()?;
        if self.paused || self.manual {
            return Some(pair.companion);
        }
        let age = now.saturating_duration_since(self.valid_at).as_secs_f32();
        Some(pair.companion.extrapolated(age.min(Self::MAX_COAST)))
    }

    /// The simulated time of what `state_at` gives for `now`, s: the
    /// snapshot's, and as far on as the state is coasted.
    pub fn sim_time_at(&self, now: Instant) -> f64 {
        if self.paused || self.manual {
            return self.sim_time;
        }
        let age = now.saturating_duration_since(self.valid_at).as_secs_f32();
        self.sim_time + age.min(Self::MAX_COAST) as f64
    }
}

struct Shared {
    running: AtomicBool,
    paused: AtomicBool,
    noclip: AtomicBool,
    turtle: AtomicBool,
    tutor: std::sync::atomic::AtomicU8,
    mode: std::sync::atomic::AtomicU8,
    /// Stepped by hand (`Runtime::advance`) rather than by the clock, and
    /// how many steps are still owed.
    manual: AtomicBool,
    owed: std::sync::atomic::AtomicU32,
    /// Steady wind the sim flies in, world frame, m/s.
    wind: Mutex<Vec3>,
    /// How the battery behaves.
    battery: Mutex<polot_core::BatteryMode>,
    /// The GPS the flight controller gets (`Sim::gps`'s mode).
    gps: Mutex<polot_core::GpsMode>,
    snapshot: Mutex<Snapshot>,
    /// What the flight controller last said of itself, refreshed every
    /// `FC_STATUS_EVERY` steps.
    fc_status: Mutex<FcStatus>,
    /// The flight log being written, if any (`Runtime::record_to`).
    log: Mutex<Option<FlightLog>>,
    /// Marks asked for so far (`Runtime::mark`).
    marks: std::sync::atomic::AtomicU32,
    /// The log of two craft this flight is written to, if any
    /// (`Runtime::record_pair`), counted up whenever it is another; the
    /// second pilot's marks in a tow with two; and who last asked for the
    /// tow line to be let go (1: the first pilot, 2: the second).
    pair_log: Mutex<Option<PairSeat>>,
    pair_logs: std::sync::atomic::AtomicU32,
    second_marks: std::sync::atomic::AtomicU32,
    released_by: std::sync::atomic::AtomicU8,
    /// A tow flight: changes of craft asked for so far, whether the line
    /// is to be let go, and which craft fly by their programs whoever is
    /// with them (tug, glider).
    switches: std::sync::atomic::AtomicU32,
    release: AtomicBool,
    autonomous: [AtomicBool; 2],
    /// A tow flight with two pilots: the second's flight mode and tutor,
    /// and what `snapshot` and `fc_status` are to the first, of the
    /// second's craft.
    second_mode: std::sync::atomic::AtomicU8,
    second_tutor: std::sync::atomic::AtomicU8,
    second_snapshot: Mutex<Snapshot>,
    second_fc_status: Mutex<FcStatus>,
    /// The motors cut by the game (`Sim::cut`), and the share of its thrust
    /// each rotor makes (`Sim::rotor_health`).
    cut: AtomicBool,
    rotor_health: Mutex<PerRotor>,
    /// The hardest blow since it was last asked for (`Sim::impact`), m/s,
    /// as the bits of an `f32`: for speeds, which are never negative, the
    /// greater number has the greater bits.
    hardest_hit: std::sync::atomic::AtomicU32,
}

/// A flight's place in a log of two craft (`pair_log`).
#[derive(Clone)]
struct PairSeat {
    log: PairLog,
    /// Which of the two a craft flown alone is, 0 or 1 (a tow is both:
    /// the tug 0, the glider 1).
    craft: usize,
    /// The pair's clock when the log was handed over, ms: the loop counts
    /// on from there.
    from_ms: u64,
}

/// What a tow was last said to be in its pair log.
#[derive(Clone, Copy, PartialEq)]
struct TowSaid {
    line: Line,
    by: u8,
    active: Craft,
    flown: [u8; 2],
    phases: [&'static str; 2],
    blocked: &'static str,
}

/// What the loop flies: one craft, or the two of a tow with their line.
enum Flown {
    Solo(Sim),
    Pair(Box<TowFlight>),
}

impl Flown {
    /// The craft the pilot is with.
    fn sim(&mut self) -> &mut Sim {
        match self {
            Flown::Solo(sim) => sim,
            Flown::Pair(flight) => {
                let active = flight.active;
                flight.pair.sim_mut(active)
            }
        }
    }

    /// Every craft there is.
    fn each(&mut self, mut f: impl FnMut(&mut Sim)) {
        match self {
            Flown::Solo(sim) => f(sim),
            Flown::Pair(flight) => {
                f(&mut flight.pair.tug);
                f(&mut flight.pair.glider);
            }
        }
    }

    fn reset(&mut self, spawn: Vec3, yaw: f32) {
        match self {
            Flown::Solo(sim) => sim.reset(spawn, yaw),
            // (The tug stands at the spawn, the glider behind it.)
            Flown::Pair(flight) => flight.reset(spawn, yaw),
        }
    }

    fn pair(&self) -> Option<PairSnapshot> {
        let Flown::Pair(flight) = self else { return None };
        Some(Self::pair_seen_from(flight, flight.active))
    }

    /// The second pilot's craft and the pair as they see it, if there is
    /// a second pilot.
    fn second(&mut self) -> Option<(&mut Sim, PairSnapshot)> {
        let Flown::Pair(flight) = self else { return None };
        if !flight.two_pilots {
            return None;
        }
        let with = flight.active.other();
        let pair = Self::pair_seen_from(flight, with);
        Some((flight.pair.sim_mut(with), pair))
    }

    /// The pair as the pilot with the craft `with` has it.
    fn pair_seen_from(flight: &TowFlight, with: Craft) -> PairSnapshot {
        let other = flight.pair.sim(with.other());
        PairSnapshot {
            active: with,
            companion: other.state,
            companion_motors: other.motor_commands,
            companion_surfaces: other.surface_commands,
            companion_on_ground: other.on_ground,
            hooks: flight.pair.hooks(),
            line: flight.pair.tow.line,
            tension: flight.pair.tow.tension,
            weak_link: flight.pair.tow.weak_link,
            line_length: flight.pair.tow.length,
            phases: [flight.phase(Craft::Tug), flight.phase(Craft::Glider)],
            autonomous: flight.autonomous,
            two_pilots: flight.two_pilots,
            spot: flight.plan.spot.position,
            blocked: flight.blocked().map_or("", |why| why.message()),
        }
    }
}

/// How often, in steps, the flight controller is asked how it is.
const FC_STATUS_EVERY: u32 = 50;

/// How far behind its schedule the loop may fall and still make up every
/// step; further (suspend, a debugger...) and the backlog is dropped. More
/// than `Snapshot::MAX_COAST`, which is kept of it.
const CATCH_UP: Duration = Duration::from_millis(40);

/// One step owed has been dealt with. Never below none: `set_manual_clock`
/// may have wiped the count meanwhile.
fn one_less_owed(shared: &Shared) {
    let mut owed = shared.owed.load(Ordering::Relaxed);
    while owed > 0 {
        match shared.owed.compare_exchange_weak(owed, owed - 1, Ordering::Relaxed, Ordering::Relaxed) {
            Ok(_) => break,
            Err(now) => owed = now,
        }
    }
}

/// Owns the thread that steps the sim in real time.
pub struct Runtime {
    shared: Arc<Shared>,
    hub: Arc<InputHub>,
    /// The second pilot's input in a tow flight with two.
    second_hub: Option<Arc<InputHub>>,
    /// This is the second pilot's handle on such a flight (`second_seat`):
    /// it owns no thread.
    second: bool,
    fc_name: String,
    rotors: usize,
    thread: Option<JoinHandle<()>>,
}

impl Runtime {
    /// Take ownership of `sim` and start flying it from `spawn`.
    pub fn start(sim: Sim, hub: Arc<InputHub>, spawn: Vec3, spawn_yaw: f32) -> Self {
        Self::start_flying(Flown::Solo(sim), hub, None, spawn, spawn_yaw)
    }

    /// Take ownership of a tow flight and start it with the tug standing
    /// at `spawn`, the glider behind it on the line.
    ///
    /// The pilot's sticks go to the craft they are with (`switch_craft`
    /// changes it) unless it is set to fly by itself (`set_autonomous`);
    /// the other is flown by its program. Both craft are on the built-in
    /// controller: Betaflight, ArduPilot, PX4 and a board in the loop fly
    /// one craft and are not used here. A catapult launch asked for is
    /// not made: the tow is the launch.
    pub fn start_pair(flight: TowFlight, hub: Arc<InputHub>, spawn: Vec3, spawn_yaw: f32) -> Self {
        Self::start_flying(Flown::Pair(Box::new(flight)), hub, None, spawn, spawn_yaw)
    }

    /// The same with two pilots: `hub`'s is with the craft `flight.active`
    /// and stays with it, `second`'s with the other. Each one's sticks,
    /// arm switch, flight mode and tutor are for their own craft; both
    /// craft and the line are stepped together, in this one loop. Either
    /// may let the line go (`release_tow`), hand their craft to its
    /// program and take it back (`set_autonomous`), and put both back on
    /// the field (a reset on either hub, which disarms both; only the
    /// first's can move the field). `switch_craft` does nothing.
    ///
    /// `second_seat` is what the second pilot holds of it.
    pub fn start_pair_two(mut flight: TowFlight, hub: Arc<InputHub>, second: Arc<InputHub>, spawn: Vec3, spawn_yaw: f32) -> Self {
        flight.two_pilots = true;
        Self::start_flying(Flown::Pair(Box::new(flight)), hub, Some(second), spawn, spawn_yaw)
    }

    /// The second pilot's handle on a tow flight with two, or `None` on
    /// any other flight. Its `snapshot` and `fc_status` are of their
    /// craft, its `set_mode` and `set_tutor` set their own; `release_tow`,
    /// `set_autonomous`, `set_paused` and `advance` are the flight's, as
    /// from the first. Everything else that is the whole flight's (wind,
    /// battery, GPS, noclip, the clock, the flight log, cut motors) is the
    /// first pilot's to set: asked here it does nothing. It stands still
    /// once the flight itself (the `Runtime` it came from) is dropped.
    pub fn second_seat(&self) -> Option<Runtime> {
        let hub = self.second_hub.clone()?;
        Some(Runtime {
            shared: self.shared.clone(),
            hub,
            second_hub: None,
            second: true,
            fc_name: self.fc_name.clone(),
            rotors: self.rotors,
            thread: None,
        })
    }

    fn start_flying(mut flown: Flown, hub: Arc<InputHub>, second_hub: Option<Arc<InputHub>>, spawn: Vec3, spawn_yaw: f32) -> Self {
        flown.reset(spawn, spawn_yaw);
        let autonomous = match &flown {
            Flown::Solo(_) => [false; 2],
            Flown::Pair(flight) => flight.autonomous,
        };
        let pair = flown.pair();
        let resets = hub.resets().wrapping_add(second_hub.as_ref().map_or(0, |h| h.resets()));
        // (What the second pilot sees before the first step.)
        let seconds = flown.second().map(|(sim, pair)| (sim.state, sim.gps.reading(), sim.fc.status(), sim.mode.index(), sim.tutor, pair));
        let sim = flown.sim();
        let fc_name = sim.fc.name().to_owned();
        let first = Snapshot {
            state: sim.state,
            motor_commands: [0.0; MAX_ROTORS],
            surface_commands: [0.0; MAX_SURFACES],
            on_ground: false,
            height: HEIGHT_REACH,
            range: Range::TooFar,
            flow: None,
            armed: false,
            paused: false,
            manual: false,
            input: PilotInput::default(),
            sim_time: 0.0,
            resets,
            valid_at: Instant::now(),
            stats: LoopStats::default(),
            gps: sim.gps.reading(),
            pair,
        };
        let shared = Arc::new(Shared {
            running: AtomicBool::new(true),
            paused: AtomicBool::new(false),
            noclip: AtomicBool::new(sim.noclip),
            turtle: AtomicBool::new(sim.turtle),
            tutor: std::sync::atomic::AtomicU8::new(sim.tutor),
            mode: std::sync::atomic::AtomicU8::new(sim.mode.index()),
            manual: AtomicBool::new(false),
            owed: std::sync::atomic::AtomicU32::new(0),
            wind: Mutex::new(sim.wind),
            battery: Mutex::new(sim.battery),
            gps: Mutex::new(sim.gps.mode()),
            snapshot: Mutex::new(first),
            fc_status: Mutex::new(sim.fc.status()),
            log: Mutex::new(None),
            marks: std::sync::atomic::AtomicU32::new(0),
            pair_log: Mutex::new(None),
            pair_logs: std::sync::atomic::AtomicU32::new(0),
            second_marks: std::sync::atomic::AtomicU32::new(0),
            released_by: std::sync::atomic::AtomicU8::new(0),
            switches: std::sync::atomic::AtomicU32::new(0),
            release: AtomicBool::new(false),
            autonomous: autonomous.map(AtomicBool::new),
            second_mode: std::sync::atomic::AtomicU8::new(seconds.as_ref().map_or(0, |s| s.3)),
            second_tutor: std::sync::atomic::AtomicU8::new(seconds.as_ref().map_or(0, |s| s.4)),
            second_snapshot: Mutex::new(match &seconds {
                Some((state, gps, .., pair)) => Snapshot { state: *state, gps: *gps, pair: Some(*pair), ..first },
                None => first,
            }),
            second_fc_status: Mutex::new(seconds.map(|s| s.2).unwrap_or_default()),
            cut: AtomicBool::new(sim.cut),
            rotor_health: Mutex::new(sim.rotor_health),
            hardest_hit: std::sync::atomic::AtomicU32::new(0),
        });
        let rotors = sim.params.rotors();
        let thread = {
            let (shared, hub, second_hub) = (shared.clone(), hub.clone(), second_hub.clone());
            thread::Builder::new()
                .name("polot-loop".into())
                .spawn(move || run(flown, &shared, &hub, second_hub.as_deref(), spawn, spawn_yaw))
                .expect("spawn sim thread")
        };
        Self {
            shared,
            hub,
            second_hub,
            second: false,
            fc_name,
            rotors,
            thread: Some(thread),
        }
    }

    /// Write this flight down, from its first arming, to a CSV file at
    /// `path` (see `flight_log`); any log being written is closed first.
    pub fn record_to(&self, path: std::path::PathBuf) {
        self.record_about(path, "");
    }

    /// The same, with what the game says of the flight for the log's first
    /// line (`FlightLog::about`).
    pub fn record_about(&self, path: std::path::PathBuf, about: &str) {
        if self.second {
            return;
        }
        let old = self.shared.log.lock().unwrap().take();
        drop(old);
        let log = FlightLog::about(path, self.rotors, &self.fc_name, about);
        *self.shared.log.lock().unwrap() = Some(log);
    }

    /// Have the flight log on the disk as far as it has come
    /// (`FlightLog::flush`).
    pub fn flush_recording(&self) {
        if let Some(log) = self.shared.log.lock().unwrap().as_mut() {
            log.flush();
        }
    }

    /// A note in the flight log at this moment (`FlightLog::note`), if one
    /// is being written.
    pub fn note(&self, text: &str) {
        if let Some(log) = self.shared.log.lock().unwrap().as_mut() {
            log.note(text);
        }
    }

    /// Close the flight log, if one is being written; where it went.
    pub fn stop_recording(&self) -> Option<std::path::PathBuf> {
        if self.second {
            return None;
        }
        let log = self.shared.log.lock().unwrap().take();
        log.map(|log| log.path().to_owned())
    }

    /// Where the flight log is being written, if it is.
    pub fn recording(&self) -> Option<std::path::PathBuf> {
        self.shared.log.lock().unwrap().as_ref().map(|log| log.path().to_owned())
    }

    /// Write this flight down as one of the two craft of `log` (see
    /// `pair_log`): `craft` 0 or 1. A tow flight is both of them, the tug
    /// 0 and the glider 1, and notes what its line and its programs do.
    /// The rows are stamped with the pair's clock, which this flight
    /// counts on from where it stands now. The second pilot's handle on a
    /// tow does nothing: the flight is the first's to write down.
    pub fn record_pair(&self, log: PairLog, craft: usize) {
        if self.second {
            return;
        }
        let from_ms = log.clock_ms();
        *self.shared.pair_log.lock().unwrap() = Some(PairSeat { log, craft: craft.min(1), from_ms });
        self.shared.pair_logs.fetch_add(1, Ordering::Relaxed);
    }

    /// Write no more of this flight into its pair log (which whoever made
    /// it closes).
    pub fn stop_pair(&self) {
        if !self.second {
            *self.shared.pair_log.lock().unwrap() = None;
            self.shared.pair_logs.fetch_add(1, Ordering::Relaxed);
        }
    }

    /// Mark this moment in the flight log: its number (from 1), or 0 if
    /// nothing is being written. In a log of two craft each pilot's marks
    /// are their own craft's, and numbered by themselves.
    pub fn mark(&self) -> u32 {
        let pair = self.shared.pair_log.lock().unwrap().is_some();
        if self.second {
            return if pair { self.shared.second_marks.fetch_add(1, Ordering::Relaxed) + 1 } else { 0 };
        }
        if !pair && self.shared.log.lock().unwrap().is_none() {
            return 0;
        }
        self.shared.marks.fetch_add(1, Ordering::Relaxed) + 1
    }

    pub fn hub(&self) -> &Arc<InputHub> {
        &self.hub
    }

    pub fn fc_name(&self) -> &str {
        &self.fc_name
    }

    /// Freeze the sim where it is, or let it carry on from there. While
    /// paused no time passes for the physics or the flight controller;
    /// a reset still takes effect.
    pub fn set_paused(&self, paused: bool) {
        self.shared.paused.store(paused, Ordering::Relaxed);
    }

    /// Take the sim off the clock, or put it back. Off the clock it stands
    /// still until `advance` says how far to go: for rendering a film
    /// frame by frame, where a frame may take far longer to draw than the
    /// time it shows.
    pub fn set_manual_clock(&self, on: bool) {
        if self.second {
            return;
        }
        self.shared.owed.store(0, Ordering::Relaxed);
        self.shared.manual.store(on, Ordering::Relaxed);
    }

    /// Off the clock: run `steps` more steps, and wait until they are done
    /// (or two seconds have gone by, should a flight controller hang).
    pub fn advance(&self, steps: u32) {
        self.shared.owed.fetch_add(steps, Ordering::Relaxed);
        let give_up = Instant::now() + Duration::from_secs(2);
        while self.shared.owed.load(Ordering::Relaxed) > 0 && Instant::now() < give_up {
            thread::sleep(Duration::from_micros(50));
        }
    }

    /// Nothing is solid any more, or everything is again (`Sim::noclip`).
    pub fn set_noclip(&self, on: bool) {
        if !self.second {
            self.shared.noclip.store(on, Ordering::Relaxed);
        }
    }

    /// Turtle mode on or off (`Sim::turtle`).
    pub fn set_turtle(&self, on: bool) {
        if !self.second {
            self.shared.turtle.store(on, Ordering::Relaxed);
        }
    }

    /// The learner's help, a sum of `Sim::TUTOR_...` bits (`Sim::tutor`).
    pub fn set_tutor(&self, bits: u8) {
        let theirs = if self.second { &self.shared.second_tutor } else { &self.shared.tutor };
        theirs.store(bits, Ordering::Relaxed);
    }

    /// How the sticks are taken (`Sim::mode`).
    pub fn set_mode(&self, mode: polot_core::FlightMode) {
        let theirs = if self.second { &self.shared.second_mode } else { &self.shared.mode };
        theirs.store(mode.index(), Ordering::Relaxed);
    }

    /// Steady wind, world frame, m/s: the velocity of the air.
    pub fn set_wind(&self, wind: Vec3) {
        if !self.second {
            *self.shared.wind.lock().unwrap() = wind;
        }
    }

    /// How the battery behaves: never sagging or running down, sagging
    /// only, or as a real pack.
    pub fn set_battery(&self, mode: polot_core::BatteryMode) {
        if !self.second {
            *self.shared.battery.lock().unwrap() = mode;
        }
    }

    /// The ideal GPS or the realistic one, changed in flight
    /// (`polot_core::Gps::set_mode`).
    pub fn set_gps(&self, mode: polot_core::GpsMode) {
        if !self.second {
            *self.shared.gps.lock().unwrap() = mode;
        }
    }

    /// In a tow flight: the pilot goes over to the other craft. Its program
    /// takes the one left from what it is doing at that moment, and the
    /// one gone to flies on from the pilot's sticks as they are (unless it
    /// is set to fly by itself). Flying alone it does nothing.
    pub fn switch_craft(&self) {
        if !self.second {
            self.shared.switches.fetch_add(1, Ordering::Relaxed);
        }
    }

    /// In a tow flight: let the line go.
    pub fn release_tow(&self) {
        self.shared.released_by.store(if self.second { 2 } else { 1 }, Ordering::Relaxed);
        self.shared.release.store(true, Ordering::Relaxed);
    }

    /// In a tow flight: whether `craft` is flown by its program even while
    /// the pilot is with it (they watch), or by the pilot when they are.
    pub fn set_autonomous(&self, craft: Craft, on: bool) {
        self.shared.autonomous[craft.index()].store(on, Ordering::Relaxed);
    }

    /// Cut the motors, or give them back (`Sim::cut`): the pilot's arm
    /// switch stays theirs, and does nothing while they are cut.
    pub fn set_motors_cut(&self, on: bool) {
        if !self.second {
            self.shared.cut.store(on, Ordering::Relaxed);
        }
    }

    /// The share of its thrust each rotor makes from now on, 0..1
    /// (`Sim::rotor_health`): 1 for a whole one.
    pub fn set_rotor_health(&self, health: PerRotor) {
        if !self.second {
            *self.shared.rotor_health.lock().unwrap() = health.map(|h| h.clamp(0.0, 1.0));
        }
    }

    /// The hardest blow the craft has taken since this was last asked, m/s
    /// along the normal of what it hit (`Sim::impact`); 0 if none. Asking
    /// starts the count afresh.
    pub fn take_hardest_hit(&self) -> f32 {
        if self.second {
            return 0.0;
        }
        f32::from_bits(self.shared.hardest_hit.swap(0, Ordering::Relaxed))
    }

    pub fn is_paused(&self) -> bool {
        self.shared.paused.load(Ordering::Relaxed)
    }

    pub fn snapshot(&self) -> Snapshot {
        *if self.second { &self.shared.second_snapshot } else { &self.shared.snapshot }.lock().unwrap()
    }

    /// Whether this is a tow flight with two pilots (either one's handle).
    pub fn has_two_pilots(&self) -> bool {
        self.second || self.second_hub.is_some()
    }

    /// The flight controller's own word on whether it is armed, its mode
    /// and its latest warning (`FlightController::status`), at most 50 ms
    /// old. Where it does not say, `armed` is `None` and the arm switch
    /// stands for it.
    pub fn fc_status(&self) -> FcStatus {
        if self.second { &self.shared.second_fc_status } else { &self.shared.fc_status }.lock().unwrap().clone()
    }
}

impl Drop for Runtime {
    fn drop(&mut self) {
        // (The second pilot's handle owns no loop: the flight goes on.)
        if let Some(t) = self.thread.take() {
            self.shared.running.store(false, Ordering::Relaxed);
            let _ = t.join();
        }
    }
}

/// How far down `Snapshot::height` looks, m.
const HEIGHT_REACH: f32 = 400.0;

fn run(mut flown: Flown, shared: &Shared, hub: &InputHub, second_hub: Option<&InputHub>, mut spawn: Vec3, mut spawn_yaw: f32) {
    let period = Duration::from_secs_f64(Sim::DT as f64);
    let scheduling = make_responsive();

    let mut armed = false;
    let mut height = HEIGHT_REACH;
    // The second pilot's, in a tow flight with two.
    let mut second_armed = false;
    let mut second_height = HEIGHT_REACH;
    let mut steps = 0u32;
    let mut logged_marks = 0u32;
    let mut stats = LoopStats::default();
    let mut window = Window::new();
    let mut deadline = Instant::now() + period;
    let mut switched = 0u32;
    // The log of two craft being written (`Runtime::record_pair`): which
    // one, the pair's clock here (ms), the time not flown since its last
    // row (steps dropped, a pause) and what has been written of the rest.
    let mut pair_seat: Option<PairSeat> = None;
    let mut pair_logs = 0u32;
    let mut pair_ms = 0u64;
    let mut pair_dropped_ms = 0u64;
    let mut pair_resumed = false;
    let mut pair_marks = [0u32; 2];
    let mut tow_said: Option<TowSaid> = None;
    let mut tow_let_go_by = 0u8;
    let mut tow_going = false;
    let mut other_height = HEIGHT_REACH;

    while shared.running.load(Ordering::Relaxed) {
        let manual = shared.manual.load(Ordering::Relaxed);
        if manual {
            if shared.owed.load(Ordering::Relaxed) == 0 {
                thread::sleep(Duration::from_micros(50));
                continue;
            }
            deadline = Instant::now();
        }
        wait_until(deadline);
        let started = Instant::now();
        let late = started - deadline;
        if late > CATCH_UP {
            // Hopelessly behind (suspend, debugger...): drop the backlog,
            // but for as far as the picture has coasted on meanwhile
            // (`Snapshot::state_at`). That much is made up, so that the
            // craft is not drawn stepping back to where the sim stopped.
            let coasted = Duration::from_secs_f32(Snapshot::MAX_COAST).saturating_sub(period);
            deadline = started.checked_sub(coasted).unwrap_or(started);
            window.overruns += 1;
            // (The pair's clock goes on over what is not flown.)
            pair_dropped_ms += late.saturating_sub(coasted).as_millis() as u64;
        }

        let (mut reset, moved) = hub.take_reset();
        if let Some(to) = moved {
            (spawn, spawn_yaw) = to;
        }
        if let Some(second) = second_hub {
            // Either pilot puts both back on the field, disarmed (where
            // the field is stays the first's to say); and no catapult.
            let (theirs, _) = second.take_reset();
            if theirs {
                hub.set_arm_switch(false);
            }
            if reset {
                second.set_arm_switch(false);
            }
            reset |= theirs;
            second.take_launch();
        }
        // (Counted by whichever hub was asked.)
        let resets = hub.resets().wrapping_add(second_hub.map_or(0, |h| h.resets()));
        if reset {
            flown.reset(spawn, spawn_yaw);
            armed = false;
            second_armed = false;
            tow_going = false;
        }
        let launch = hub.take_launch();
        if let (Flown::Solo(sim), true) = (&mut flown, launch) {
            sim.launch();
        }
        if let Flown::Pair(flight) = &mut flown {
            // What the game has asked of the tow since the last step.
            let asked = shared.switches.load(Ordering::Relaxed);
            if asked.wrapping_sub(switched) % 2 == 1 {
                flight.switch();
            }
            switched = asked;
            if shared.release.swap(false, Ordering::Relaxed) {
                if flight.pair.tow.attached() {
                    tow_let_go_by = shared.released_by.swap(0, Ordering::Relaxed);
                }
                flight.release();
            }
            flight.autonomous = [0, 1].map(|i| shared.autonomous[i].load(Ordering::Relaxed));
        }
        let paused = shared.paused.load(Ordering::Relaxed);
        if paused {
            pair_resumed = true;
            // (Held up while it stands, the loop has dropped nothing that
            // was to be flown: the pair's clock stands through it.)
            pair_dropped_ms = 0;
            flown.each(|sim| sim.hold_fc());
            let pair = flown.pair();
            let sim = flown.sim();
            // Keep the beat, so the loop picks up on time when released.
            let mut snapshot = shared.snapshot.lock().unwrap();
            snapshot.paused = true;
            if reset {
                snapshot.state = sim.state;
                snapshot.armed = false;
                snapshot.on_ground = sim.on_ground;
                snapshot.resets = resets;
            }
            // (A change of craft shows while paused too.)
            if pair.is_some() {
                snapshot.state = sim.state;
                snapshot.motor_commands = sim.motor_commands;
                snapshot.surface_commands = sim.surface_commands;
                snapshot.on_ground = sim.on_ground;
                snapshot.pair = pair;
            }
            drop(snapshot);
            if let Some((sim, pair)) = flown.second() {
                let mut snapshot = shared.second_snapshot.lock().unwrap();
                snapshot.paused = true;
                snapshot.state = sim.state;
                snapshot.motor_commands = sim.motor_commands;
                snapshot.surface_commands = sim.surface_commands;
                snapshot.on_ground = sim.on_ground;
                snapshot.pair = Some(pair);
                if reset {
                    snapshot.armed = false;
                    snapshot.resets = resets;
                }
            }
            if manual {
                // Paused as well: the step asked for is not taken.
                one_less_owed(shared);
            }
            deadline += period;
            continue;
        }
        let wind = *shared.wind.lock().unwrap();
        let battery = *shared.battery.lock().unwrap();
        let gps = *shared.gps.lock().unwrap();
        let noclip = shared.noclip.load(Ordering::Relaxed);
        let turtle = shared.turtle.load(Ordering::Relaxed);
        let cut = shared.cut.load(Ordering::Relaxed);
        let rotor_health = *shared.rotor_health.lock().unwrap();
        flown.each(|sim| {
            sim.cut = cut;
            sim.rotor_health = rotor_health;
            sim.wind = wind;
            sim.battery = battery;
            if gps != sim.gps.mode() {
                sim.gps.set_mode(gps);
            }
            sim.noclip = noclip;
            sim.turtle = turtle;
        });
        let tutor = shared.tutor.load(Ordering::Relaxed);
        let mode = polot_core::FlightMode::from_index(shared.mode.load(Ordering::Relaxed));
        match &mut flown {
            Flown::Solo(sim) => (sim.tutor, sim.mode) = (tutor, mode),
            // The pilot's own, for whichever craft they fly.
            Flown::Pair(flight) => {
                (flight.tutor, flight.mode) = (tutor, mode);
                flight.second_tutor = shared.second_tutor.load(Ordering::Relaxed);
                flight.second_mode = polot_core::FlightMode::from_index(shared.second_mode.load(Ordering::Relaxed));
            }
        }
        // Sample the sticks as late as possible, right before they are used.
        let (input, _) = hub.latest();
        // Like a real FC: the switch arms only once throttle is low, and
        // disarms immediately.
        armed = input.arm_switch && (armed || input.throttle < 0.1);

        let controls = Controls {
            throttle: input.throttle,
            roll: input.roll,
            pitch: input.pitch,
            yaw: input.yaw,
            armed,
            throttle_hold: input.throttle_hold,
            ..Controls::default()
        };
        // The second pilot's, taken and armed the same way.
        let second_input = second_hub.map(|hub| hub.latest().0);
        match (&mut flown, second_input) {
            (Flown::Solo(sim), _) => sim.step(&controls),
            (Flown::Pair(flight), None) => flight.step(&controls),
            (Flown::Pair(flight), Some(theirs)) => {
                second_armed = theirs.arm_switch && (second_armed || theirs.throttle < 0.1);
                flight.step_two(&controls, &Controls {
                    throttle: theirs.throttle,
                    roll: theirs.roll,
                    pitch: theirs.pitch,
                    yaw: theirs.yaw,
                    armed: second_armed,
                    throttle_hold: theirs.throttle_hold,
                    ..Controls::default()
                });
            }
        }
        let pair = flown.pair();
        let sim = flown.sim();

        if let Some(s) = window.record(late, started.elapsed()) {
            stats = LoopStats {
                fc_link: sim.fc.take_link_stats(),
                scheduling: Some(scheduling),
                ..s
            };
        }
        if sim.impact > 0.0 {
            shared.hardest_hit.fetch_max(sim.impact.to_bits(), Ordering::Relaxed);
        }
        steps = steps.wrapping_add(1);
        if steps.is_multiple_of(FC_STATUS_EVERY) {
            *shared.fc_status.lock().unwrap() = sim.fc.status();
        }
        if steps.is_multiple_of(20) {
            height = sim
                .world
                .clearance_below(sim.state.position, HEIGHT_REACH)
                .unwrap_or(HEIGHT_REACH);
        }
        // The flight log: a row every `STEPS_PER_ROW` steps, and one at
        // once for a mark.
        let marks = shared.marks.load(Ordering::Relaxed);
        if steps.is_multiple_of(STEPS_PER_ROW) || marks != logged_marks {
            if let Some(log) = shared.log.lock().unwrap().as_mut() {
                let mark = if marks != logged_marks { marks } else { 0 };
                logged_marks = marks;
                log.push(Row {
                    time: sim.time,
                    armed,
                    mode: sim.mode,
                    input,
                    state: sim.state,
                    motors: sim.motor_commands,
                    surfaces: sim.surface_commands,
                    height,
                    on_ground: sim.on_ground,
                    gps: sim.gps.reading(),
                    mark,
                });
            }
        }
        let published = Snapshot {
            state: sim.state,
            motor_commands: sim.motor_commands,
            surface_commands: sim.surface_commands,
            on_ground: sim.on_ground,
            height,
            range: sim.rangefinder.last,
            flow: sim.flow.last,
            armed,
            paused: false,
            manual,
            input,
            sim_time: sim.time,
            resets,
            // Stamp with the schedule, not the jittery wake-up, so display
            // extrapolation stays smooth.
            valid_at: deadline,
            stats,
            gps: sim.gps.reading(),
            pair,
        };
        *shared.snapshot.lock().unwrap() = published;
        if let (Some((sim, pair)), Some(input)) = (flown.second(), second_input) {
            if steps.is_multiple_of(FC_STATUS_EVERY) {
                *shared.second_fc_status.lock().unwrap() = sim.fc.status();
            }
            if steps.is_multiple_of(20) {
                second_height = sim
                    .world
                    .clearance_below(sim.state.position, HEIGHT_REACH)
                    .unwrap_or(HEIGHT_REACH);
            }
            *shared.second_snapshot.lock().unwrap() = Snapshot {
                state: sim.state,
                motor_commands: sim.motor_commands,
                surface_commands: sim.surface_commands,
                on_ground: sim.on_ground,
                height: second_height,
                range: sim.rangefinder.last,
                flow: sim.flow.last,
                armed: second_armed,
                input,
                gps: sim.gps.reading(),
                pair: Some(pair),
                ..published
            };
        }
        // The log of two craft: the pair's clock a step on, and every
        // `STEPS_PER_ROW` of its milliseconds (and at once for a mark) a
        // row of each craft flown here.
        let handed = shared.pair_logs.load(Ordering::Relaxed);
        if handed != pair_logs {
            pair_logs = handed;
            pair_seat = shared.pair_log.lock().unwrap().clone();
            pair_ms = pair_seat.as_ref().map_or(0, |seat| seat.from_ms);
            pair_marks = [shared.marks.load(Ordering::Relaxed), shared.second_marks.load(Ordering::Relaxed)];
            tow_said = None;
        }
        if let Some(seat) = &pair_seat {
            if !manual {
                // On the clock the other craft's loop may have gone on
                // while this one stood (a pause seen a step apart) or
                // dropped steps: take up its time.
                if pair_resumed {
                    pair_ms = pair_ms.max(seat.log.clock_ms().saturating_sub(1));
                }
                pair_ms += pair_dropped_ms;
            }
            pair_ms += 1;
            seat.log.advance_clock(pair_ms);
            let marks = [shared.marks.load(Ordering::Relaxed), shared.second_marks.load(Ordering::Relaxed)];
            let marked = [0, 1].map(|i| if marks[i] != pair_marks[i] { marks[i] } else { 0 });
            let due = pair_ms.is_multiple_of(STEPS_PER_ROW as u64) || marked != [0, 0];
            match &flown {
                Flown::Solo(sim) if due => {
                    pair_marks = marks;
                    seat.log.push(seat.craft, pair_ms, Row {
                        time: sim.time,
                        armed,
                        mode: sim.mode,
                        input,
                        state: sim.state,
                        motors: sim.motor_commands,
                        surfaces: sim.surface_commands,
                        height,
                        on_ground: sim.on_ground,
                        gps: sim.gps.reading(),
                        mark: marked[0],
                    });
                }
                Flown::Solo(_) => {}
                Flown::Pair(flight) => {
                    let two = flight.two_pilots;
                    // Who flies each: 0 its program, else the pilot.
                    let who = |craft: Craft| if !flight.piloted(craft) { 0u8 } else if craft == flight.active { 1 } else { 2 };
                    tow_going |= armed || second_armed || (who(Craft::Tug) == 0 && who(Craft::Glider) == 0);
                    if !two && steps.is_multiple_of(20) {
                        let other = flight.pair.sim(flight.active.other());
                        other_height = other.world.clearance_below(other.state.position, HEIGHT_REACH).unwrap_or(HEIGHT_REACH);
                    }
                    if due {
                        pair_marks = marks;
                        for craft in [Craft::Tug, Craft::Glider] {
                            let sim = flight.pair.sim(craft);
                            // The sticks of the pilot with it, if one is.
                            let (input, armed, height, mark) = if craft == flight.active {
                                (input, armed, height, marked[0])
                            } else if two {
                                (second_input.unwrap_or_default(), second_armed, second_height, marked[1])
                            } else {
                                (PilotInput::default(), false, other_height, 0)
                            };
                            // Flown by its program it is armed once the tow
                            // has set off.
                            let armed = if who(craft) == 0 { tow_going } else { armed };
                            seat.log.push(craft.index(), pair_ms, Row {
                                time: sim.time,
                                armed,
                                mode: sim.mode,
                                input,
                                state: sim.state,
                                motors: sim.motor_commands,
                                surfaces: sim.surface_commands,
                                height,
                                on_ground: sim.on_ground,
                                gps: sim.gps.reading(),
                                mark,
                            });
                        }
                    }
                    // The tow, whenever any of it is another; the pull in
                    // the line ten times a second.
                    let tow = &flight.pair.tow;
                    let by = match tow.line {
                        Line::Attached => 0,
                        // (Let go by a program: 3.)
                        Line::Released => tow_said.filter(|said| said.line == Line::Released).map_or(if tow_let_go_by == 0 { 3 } else { tow_let_go_by }, |said| said.by),
                        Line::Broken => 0,
                    };
                    let now = TowSaid {
                        line: tow.line,
                        by,
                        active: flight.active,
                        flown: [who(Craft::Tug), who(Craft::Glider)],
                        phases: [flight.phase(Craft::Tug), flight.phase(Craft::Glider)],
                        blocked: flight.blocked().map_or("", |why| why.message()),
                    };
                    if tow_said != Some(now) {
                        tow_said = Some(now);
                        tow_let_go_by = 0;
                        let names = ["program", "p1", "p2"];
                        let words = |text: &str| if text.is_empty() { "-".to_string() } else { text.replace(' ', "_") };
                        let spot = flight.plan.spot.position;
                        seat.log.event_at(pair_ms, &format!(
                            "tow line={} by={} active={} flown={},{} phase={},{} blocked={} length={:.1} weak_link={:.0} spot={:.1},{:.1},{:.1} tension={:.0}",
                            match now.line {
                                Line::Attached => "attached",
                                Line::Released => "released",
                                Line::Broken => "broken",
                            },
                            ["-", "p1", "p2", "program"][now.by as usize],
                            now.active.index() + 1,
                            names[now.flown[0] as usize],
                            names[now.flown[1] as usize],
                            words(now.phases[0]),
                            words(now.phases[1]),
                            words(now.blocked),
                            tow.length,
                            tow.weak_link,
                            spot.x,
                            -spot.z,
                            spot.y,
                            tow.tension,
                        ));
                    } else if now.line == Line::Attached && pair_ms.is_multiple_of(100) {
                        seat.log.event_at(pair_ms, &format!("pull n={:.0}", tow.tension));
                    }
                }
            }
        }
        pair_dropped_ms = 0;
        pair_resumed = false;
        if manual {
            one_less_owed(shared);
        }
        deadline += period;
    }
}

/// Accumulates one second of loop timing.
struct Window {
    since: Instant,
    steps: u32,
    max_late: Duration,
    max_step: Duration,
    late_steps: u32,
    overruns: u32,
}

impl Window {
    fn new() -> Self {
        Self {
            since: Instant::now(),
            steps: 0,
            max_late: Duration::ZERO,
            max_step: Duration::ZERO,
            late_steps: 0,
            overruns: 0,
        }
    }

    fn record(&mut self, late: Duration, step: Duration) -> Option<LoopStats> {
        self.steps += 1;
        self.max_late = self.max_late.max(late);
        self.late_steps += (late > Duration::from_micros(250)) as u32;
        self.max_step = self.max_step.max(step);
        let elapsed = self.since.elapsed();
        if elapsed < Duration::from_secs(1) {
            return None;
        }
        let stats = LoopStats {
            rate_hz: self.steps as f32 / elapsed.as_secs_f32(),
            max_late_us: self.max_late.as_secs_f32() * 1e6,
            max_step_us: self.max_step.as_secs_f32() * 1e6,
            late_steps: self.late_steps,
            overruns: self.overruns,
            fc_link: None,
            scheduling: None,
        };
        *self = Self::new();
        Some(stats)
    }
}

/// Sleep for most of the wait, then spin the last stretch: the OS wakes
/// sleepers tens of microseconds late, which is too coarse for a 1 ms period.
fn wait_until(deadline: Instant) {
    const SPIN: Duration = Duration::from_micros(80);
    let now = Instant::now();
    if deadline > now + SPIN {
        thread::sleep(deadline - now - SPIN);
    }
    while Instant::now() < deadline {
        std::hint::spin_loop();
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use polot_core::DroneParams;

    // What the loop does with a step is tested off the clock: the loop is
    // told how many steps to take (`advance`) and has taken exactly those
    // when it is looked at, however busy the machine. A test that slept a
    // while and then looked for what the loop "must have done by now" failed
    // whenever the machine left the loop's thread or the test's waiting
    // longer than the sleep: about one run in thirty under builds.
    //
    // What only the clock can show is tested on it, in three tests named
    // for it. Two hold on any machine: they wait for the thing itself and
    // not for a length of time (`wait_for`), and what they bound in time
    // they bound from one side only, the side a slow machine cannot reach
    // (see each). The third measures milliseconds and is left out unless
    // asked for (`--ignored`): scripts/check.sh asks.

    /// Take the loop off the clock, standing: from here on it goes as far
    /// as `advance` says and no further. (A loop begins on the clock. The
    /// step it may be in the middle of when it is told is over by the time
    /// a step asked for has been taken, which is when `advance` returns.)
    fn off_the_clock(runtime: &Runtime) {
        runtime.set_manual_clock(true);
        runtime.advance(1);
    }

    /// Wait for something the loop does on the clock: for the thing, not
    /// for a time by which it ought to have been done.
    fn wait_for(what: &str, mut there: impl FnMut() -> bool) {
        let give_up = Instant::now() + Duration::from_secs(30);
        while !there() {
            assert!(Instant::now() < give_up, "{what}: not in thirty seconds");
            thread::sleep(Duration::from_micros(500));
        }
    }

    #[test]
    fn pause_freezes_the_sim_and_release_carries_on() {
        let hub = Arc::new(InputHub::default());
        let runtime = Runtime::start(
            Sim::new(DroneParams::default()),
            hub.clone(),
            Vec3::new(0.0, 5.0, 0.0),
            0.0,
        );
        off_the_clock(&runtime);
        // Falling, disarmed.
        runtime.advance(60);
        let before = runtime.snapshot();
        runtime.set_paused(true);
        runtime.advance(20);
        let a = runtime.snapshot();
        runtime.advance(80);
        let b = runtime.snapshot();
        assert!(!before.paused && a.paused && b.paused);
        // Not one of the hundred steps asked for meanwhile was taken.
        assert_eq!((before.sim_time, a.sim_time), (a.sim_time, b.sim_time));
        assert_eq!((before.state.position, a.state.position), (a.state.position, b.state.position));
        // Drawn exactly where it stopped, however long ago that was: as a
        // loop on the clock shows it, an hour on.
        let shown = Snapshot { manual: false, ..b };
        let later = b.valid_at + Duration::from_secs(3600);
        assert_eq!((shown.state_at(later).position, shown.sim_time_at(later)), (b.state.position, b.sim_time));

        runtime.set_paused(false);
        runtime.advance(60);
        let c = runtime.snapshot();
        assert!(!c.paused);
        // Carried on from where it was, a step for each step asked.
        let ran = c.sim_time - b.sim_time;
        assert!((ran - 0.060).abs() < 1e-6, "ran {ran} s in 60 steps after release");
        assert!(c.state.position.y < b.state.position.y);
    }

    /// On the clock. It waits for the pause to take hold and for the sim
    /// to carry on, however long they take. The one bound in time is from
    /// above: the sim is never ahead of the clock by more than the backlog
    /// the loop makes up (`CATCH_UP`), so the time flown since the release
    /// is no more than the time gone by since just before it, and that. A
    /// busy machine flies less in the time, never more; a loop that made
    /// up the 300 ms it was paused would be 300 ms over.
    #[test]
    fn on_the_clock_a_pause_holds_and_its_time_is_not_made_up() {
        let runtime = Runtime::start(
            Sim::new(DroneParams::default()),
            Arc::new(InputHub::default()),
            Vec3::new(0.0, 2000.0, 0.0),
            0.0,
        );
        wait_for("the loop's first steps", || runtime.snapshot().sim_time > 0.02);
        runtime.set_paused(true);
        wait_for("the pause to take hold", || runtime.snapshot().paused);
        let a = runtime.snapshot();
        thread::sleep(Duration::from_millis(300));
        let b = runtime.snapshot();
        assert!(b.paused);
        assert_eq!((a.sim_time, a.state.position), (b.sim_time, b.state.position));
        assert_eq!(b.state_at(Instant::now()).position, b.state.position);

        let released = Instant::now();
        runtime.set_paused(false);
        wait_for("the sim to carry on", || runtime.snapshot().sim_time > b.sim_time + 0.03);
        let c = runtime.snapshot();
        let gone_by = released.elapsed().as_secs_f64();
        assert!(!c.paused && c.state.position.y < b.state.position.y);
        let ran = c.sim_time - b.sim_time;
        assert!(ran <= gone_by + CATCH_UP.as_secs_f64() + 0.005, "flew {ran} s in the {gone_by} s since the release");
    }

    #[test]
    fn the_flight_controllers_own_arming_is_passed_on() {
        let hub = Arc::new(InputHub::default());
        let runtime = Runtime::start(
            Sim::new(DroneParams::default()),
            hub.clone(),
            Vec3::new(0.0, 0.1, 0.0),
            0.0,
        );
        // (The flight controller is asked how it is every 50 steps.)
        off_the_clock(&runtime);
        runtime.advance(100);
        assert_eq!(runtime.fc_status().armed, Some(false));
        hub.set_arm_switch(true);
        runtime.advance(150);
        assert_eq!(runtime.fc_status().armed, Some(true));
        hub.set_arm_switch(false);
        runtime.advance(150);
        assert_eq!(runtime.fc_status().armed, Some(false));
    }

    /// A flight controller that holds the loop up once, at its step `at`
    /// or, while the sim is paused, at its `hold_at`th turn standing (none
    /// for 0), and says when it has.
    struct Staller {
        steps: u32,
        at: u32,
        holds: u32,
        hold_at: u32,
        stall: Duration,
        stalled: Arc<AtomicBool>,
    }

    impl polot_core::FlightController for Staller {
        fn step(&mut self, _input: &polot_core::FcInput) -> polot_core::Outputs {
            self.steps += 1;
            if self.steps == self.at {
                thread::sleep(self.stall);
                self.stalled.store(true, Ordering::Relaxed);
            }
            polot_core::Outputs::OFF
        }

        fn hold(&mut self) {
            self.holds += 1;
            if self.holds == self.hold_at {
                thread::sleep(self.stall);
                self.stalled.store(true, Ordering::Relaxed);
            }
        }

        fn reset(&mut self) {}

        fn name(&self) -> &str {
            "staller"
        }
    }

    /// On the clock, and it holds on a busy one. What is asserted is that
    /// the picture never goes back, by more than coasting is out, whatever
    /// holds the loop up and for however long: the stall made here, and as
    /// many more as the machine adds by leaving the loop's thread waiting
    /// (each is a stall like the one made, and must be drawn as well). The
    /// test's own thread held up only looks less often. It watches until
    /// the stall has happened and a while more, not for a fixed time.
    #[test]
    fn the_craft_is_never_drawn_stepping_back_after_the_loop_stalls() {
        // One stall the loop makes up step by step, one whose backlog it drops.
        for stall_ms in [22, 60] {
            let stalled = Arc::new(AtomicBool::new(false));
            let fc = Box::new(Staller { steps: 0, at: 600, holds: 0, hold_at: 0, stall: Duration::from_millis(stall_ms), stalled: stalled.clone() });
            let runtime = Runtime::start(
                Sim::with_fc(DroneParams::default(), fc),
                Arc::new(InputHub::default()),
                Vec3::new(0.0, 2000.0, 0.0),
                0.0,
            );
            // (Watched from the loop's first step on. What there is to draw
            // before it is the start itself, coasted on from the moment the
            // flight was made; on a busy machine the loop's thread comes up
            // some milliseconds after that, and its first step is then that
            // much behind: a craft standing at its start, not a stall.)
            let made = Instant::now();
            while runtime.snapshot().sim_time == 0.0 && made.elapsed() < Duration::from_secs(2) {
                thread::sleep(Duration::from_micros(250));
            }
            // Falling, disarmed, some 6 m/s by the stall: what would be
            // drawn, looked at four thousand times a second.
            let began = Instant::now();
            let mut last: Option<(f32, f64)> = None;
            let (mut back, mut time_back) = (0.0f32, 0.0f64);
            let mut over: Option<Instant> = None;
            while over.is_none_or(|over| over.elapsed() < Duration::from_millis(300)) {
                assert!(began.elapsed() < Duration::from_secs(30), "the loop never came to its step 600");
                if over.is_none() && stalled.load(Ordering::Relaxed) {
                    over = Some(Instant::now());
                }
                // (As the game draws: the newest state first, then the
                // moment it is drawn for. The other way round, a test
                // thread held up between the two asked an older moment of
                // a newer state, and saw the time go back by its own delay.)
                let snapshot = runtime.snapshot();
                let now = Instant::now();
                let (y, time) = (snapshot.state_at(now).position.y, snapshot.sim_time_at(now));
                if let Some((last_y, last_time)) = last {
                    // It falls: a rise is a step back.
                    back = back.max(y - last_y);
                    time_back = time_back.max(last_time - time);
                }
                last = Some((y, time));
                thread::sleep(Duration::from_micros(250));
            }
            // A stall of 60 ms used to put it back 14 cm; coasting alone is
            // out by a millimetre or so.
            assert!(back < 0.01, "after a stall of {stall_ms} ms the craft was drawn {:.1} cm back", back * 100.0);
            assert!(time_back < 0.002, "after a stall of {stall_ms} ms the time shown went {time_back} s back");
        }
    }

    #[test]
    fn the_picture_coasts_so_far_and_then_stands() {
        // (What the stall above shows on the clock, asked of a snapshot
        // for moments of our choosing: through a stall longer than the
        // coast the picture stands where the coasting ran out.)
        let runtime = Runtime::start(Sim::new(DroneParams::default()), Arc::new(InputHub::default()), Vec3::new(0.0, 2000.0, 0.0), 0.0);
        off_the_clock(&runtime);
        runtime.advance(600);
        // Falling at some 6 m/s, as a loop on the clock shows it.
        let shown = Snapshot { manual: false, ..runtime.snapshot() };
        let at = |ms: u64| (shown.state_at(shown.valid_at + Duration::from_millis(ms)).position.y, shown.sim_time_at(shown.valid_at + Duration::from_millis(ms)));
        assert_eq!(at(0), (shown.state.position.y, shown.sim_time));
        // Coasting on: lower, and as much later as the moment asked for.
        assert!(at(10).0 < at(0).0 - 0.03 && at(20).0 < at(10).0 - 0.03, "{:?} {:?} {:?}", at(0), at(10), at(20));
        assert!((at(10).1 - shown.sim_time - 0.010).abs() < 1e-6);
        // Past the coast it stands, in place and in time.
        let most = at(40);
        assert!(most.0 < at(20).0);
        assert_eq!((at(60), at(60_000)), (most, most));
        assert!((most.1 - shown.sim_time - Snapshot::MAX_COAST as f64).abs() < 1e-6);
    }

    #[test]
    fn resets_are_counted_whoever_asks_and_across_a_new_loop() {
        let hub = Arc::new(InputHub::default());
        let start = || {
            let runtime = Runtime::start(Sim::new(DroneParams::default()), hub.clone(), Vec3::new(0.0, 5.0, 0.0), 0.0);
            off_the_clock(&runtime);
            runtime
        };
        let runtime = start();
        runtime.advance(30);
        assert_eq!(runtime.snapshot().resets, 0);
        // As a button on the device does it: told with the very next step.
        hub.request_reset();
        runtime.advance(1);
        assert_eq!(runtime.snapshot().resets, 1);
        // Paused, it still happens and is still told.
        runtime.set_paused(true);
        runtime.advance(30);
        hub.request_reset_at(Vec3::new(0.0, 9.0, 0.0), 0.0);
        runtime.advance(1);
        let s = runtime.snapshot();
        assert!(s.paused && s.resets == 2 && (s.state.position.y - 9.0).abs() < 0.01, "paused {}, {} resets, {} m up", s.paused, s.resets, s.state.position.y);
        // Another flight controller: a new loop, started with a reset.
        drop(runtime);
        hub.request_reset();
        let runtime = start();
        assert_eq!(runtime.snapshot().resets, 3);
    }

    #[test]
    fn steps_owed_never_go_below_none() {
        let hub = Arc::new(InputHub::default());
        let runtime = Runtime::start(Sim::new(DroneParams::default()), hub, Vec3::new(0.0, 5.0, 0.0), 0.0);
        // The count wiped while a step asked for is being taken.
        runtime.shared.owed.store(0, Ordering::Relaxed);
        one_less_owed(&runtime.shared);
        assert_eq!(runtime.shared.owed.load(Ordering::Relaxed), 0);
        // Off the clock nothing moves unless asked, and then just so far.
        // (The wait is for nothing to happen: a longer one on a busy
        // machine is no different.)
        off_the_clock(&runtime);
        let before = runtime.snapshot().sim_time;
        thread::sleep(Duration::from_millis(20));
        assert_eq!(runtime.snapshot().sim_time, before);
        runtime.advance(5);
        let ran = runtime.snapshot().sim_time - before;
        assert!((ran - 0.005).abs() < 1e-6, "ran {ran} s");
    }

    fn tow_flight(autonomous: bool) -> TowFlight {
        use polot_core::{Airframe, LandingSpot, TowPlan};
        let plan = TowPlan {
            line: TowFlight::LINE,
            release_height: 80.0,
            spot: LandingSpot { position: Vec3::new(-150.0, 0.0, -150.0), runway: None },
        };
        let mut flight = TowFlight::new(Airframe::Tug.params(), Airframe::Glider.params(), plan);
        flight.autonomous = [autonomous; 2];
        for sim in [&mut flight.pair.tug, &mut flight.pair.glider] {
            sim.gusts = false;
        }
        flight
    }

    /// A tow flight, off the clock so that it runs as fast as it computes.
    fn tow_runtime(autonomous: bool) -> (Runtime, Arc<InputHub>) {
        let hub = Arc::new(InputHub::default());
        let stance = polot_core::Airframe::Tug.params().stance();
        let runtime = Runtime::start_pair(tow_flight(autonomous), hub.clone(), Vec3::new(0.0, stance, 0.0), 0.0);
        runtime.set_manual_clock(true);
        (runtime, hub)
    }

    /// (`advance` gives up after two seconds: a little at a time.)
    fn run_for(runtime: &Runtime, seconds: f32) {
        for _ in 0..(seconds * 20.0) as u32 {
            runtime.advance(50);
        }
    }

    #[test]
    fn a_craft_alone_has_no_companion() {
        let runtime = Runtime::start(Sim::new(DroneParams::default()), Arc::new(InputHub::default()), Vec3::new(0.0, 5.0, 0.0), 0.0);
        off_the_clock(&runtime);
        runtime.advance(20);
        let s = runtime.snapshot();
        assert!(s.pair.is_none() && s.companion_at(Instant::now()).is_none());
        // What a tow flight is asked does nothing to it: it flies on.
        runtime.switch_craft();
        runtime.release_tow();
        runtime.advance(20);
        let after = runtime.snapshot();
        assert!(after.pair.is_none() && (after.sim_time - s.sim_time - 0.020).abs() < 1e-6);
    }

    #[test]
    fn a_tow_flight_flies_both_and_the_pilot_goes_from_one_to_the_other() {
        let (runtime, _hub) = tow_runtime(true);
        run_for(&runtime, 0.1);
        let s = runtime.snapshot();
        let pair = s.pair.expect("a tow flight has a companion");
        // The pilot starts with the tug; the glider is behind it on the line.
        assert_eq!((pair.active, pair.line), (Craft::Tug, Line::Attached));
        assert!((pair.companion.position.z - s.state.position.z - 20.6).abs() < 0.5, "{} behind", pair.companion.position.z - s.state.position.z);
        assert!((pair.hooks.0.distance(pair.hooks.1) - pair.line_length).abs() < 0.3);
        // Nobody at the sticks: the programs take it up.
        run_for(&runtime, 14.0);
        let s = runtime.snapshot();
        let pair = s.pair.unwrap();
        assert_eq!(pair.phases, ["climbing on tow", "on tow"]);
        assert!(s.state.position.y > 5.0 && pair.companion.position.y > 5.0, "{} and {} m up", s.state.position.y, pair.companion.position.y);
        assert!(pair.tension > 1.0 && pair.tension < pair.weak_link);
        // Over to the glider: what was the companion is now the pilot's.
        let (tug, glider) = (s.state.position, pair.companion.position);
        runtime.switch_craft();
        runtime.advance(1);
        let s = runtime.snapshot();
        let pair = s.pair.unwrap();
        assert_eq!(pair.active, Craft::Glider);
        assert!(s.state.position.distance(glider) < 0.1 && pair.companion.position.distance(tug) < 0.1);
        // Still watching: the program still flies it.
        assert_eq!(pair.phases[1], "on tow");
        // The line let go: both fly on, the glider to its spot.
        runtime.release_tow();
        run_for(&runtime, 5.0);
        let s = runtime.snapshot();
        let pair = s.pair.unwrap();
        assert_eq!(pair.line, Line::Released);
        assert_eq!(pair.tension, 0.0);
        assert!(pair.phases[0] == "descending" && pair.phases[1] != "on tow", "{:?}", pair.phases);
        assert!(s.state.position.y > 5.0 && pair.companion.position.y > 5.0);
        // Back on the field: the line is whole again, the tug the pilot's.
        runtime.hub().request_reset();
        runtime.advance(1);
        let pair = runtime.snapshot().pair.unwrap();
        assert_eq!(pair.line, Line::Attached);
    }

    #[test]
    fn the_pilots_sticks_fly_the_craft_they_are_with() {
        let (runtime, hub) = tow_runtime(false);
        // With a pilot aboard nothing moves until they arm.
        run_for(&runtime, 1.0);
        let s = runtime.snapshot();
        assert_eq!(s.pair.unwrap().phases, ["pilot", "on tow"]);
        assert!(s.state.velocity.length() < 0.01);
        // In the glider: the tug's program waits for the arm switch, then goes.
        runtime.switch_craft();
        run_for(&runtime, 1.0);
        assert_eq!(runtime.snapshot().pair.unwrap().phases, ["waiting", "pilot"]);
        hub.set_arm_switch(true);
        run_for(&runtime, 3.0);
        let s = runtime.snapshot();
        let pair = s.pair.unwrap();
        assert!(s.armed && pair.phases[0] == "ground run" && pair.companion.velocity.length() > 1.0, "{:?} {}", pair.phases, pair.companion.velocity);
        // Set to fly by itself, the glider is its program's though the
        // pilot is with it.
        runtime.set_autonomous(Craft::Glider, true);
        runtime.advance(1);
        assert_eq!(runtime.snapshot().pair.unwrap().phases[1], "on tow");
    }

    /// A tow flight with two pilots, the first with `first`, off the clock.
    fn tow_runtime_for_two(first: Craft) -> (Runtime, Runtime, Arc<InputHub>, Arc<InputHub>) {
        let (hub, second_hub) = (Arc::new(InputHub::default()), Arc::new(InputHub::default()));
        let stance = polot_core::Airframe::Tug.params().stance();
        let mut flight = tow_flight(false);
        flight.active = first;
        let runtime = Runtime::start_pair_two(flight, hub.clone(), second_hub.clone(), Vec3::new(0.0, stance, 0.0), 0.0);
        runtime.set_manual_clock(true);
        let second = runtime.second_seat().expect("a flight with two has a second seat");
        (runtime, second, hub, second_hub)
    }

    #[test]
    fn a_flight_with_one_pilot_has_no_second_seat() {
        let (runtime, _hub) = tow_runtime(false);
        assert!(runtime.second_seat().is_none() && !runtime.has_two_pilots());
        assert!(!runtime.snapshot().pair.unwrap().two_pilots);
    }

    #[test]
    fn two_pilots_fly_their_own_craft_from_their_own_sticks() {
        for first in [Craft::Tug, Craft::Glider] {
            let (runtime, second, hub, second_hub) = tow_runtime_for_two(first);
            for seat in [&runtime, &second] {
                seat.set_mode(polot_core::FlightMode::Angle);
            }
            run_for(&runtime, 0.5);
            let (a, b) = (runtime.snapshot(), second.snapshot());
            let (pa, pb) = (a.pair.unwrap(), b.pair.unwrap());
            // Each one's snapshot is of their own craft, the other the companion.
            assert_eq!((pa.active, pb.active), (first, first.other()));
            assert!(pa.two_pilots && pb.two_pilots);
            assert_eq!(pa.phases, ["pilot", "pilot"]);
            assert!(a.state.position.distance(pb.companion.position) < 1e-3 && b.state.position.distance(pa.companion.position) < 1e-3);
            let behind = if first == Craft::Tug { b.state.position.z - a.state.position.z } else { a.state.position.z - b.state.position.z };
            assert!((behind - 20.6).abs() < 0.5, "the glider {behind} m behind the tug");
            // Nobody has armed: nothing moves.
            assert!(!a.armed && !b.armed && a.state.velocity.length() < 0.01 && b.state.velocity.length() < 0.01);
            // The first arms and holds right aileron, the second left: each
            // craft answers its own pilot.
            hub.set_arm_switch(true);
            hub.set_sticks(0.0, 1.0, 0.0, 0.0);
            second_hub.set_sticks(0.0, -1.0, 0.0, 0.0);
            run_for(&runtime, 0.5);
            let (a, b) = (runtime.snapshot(), second.snapshot());
            assert!(a.armed && !b.armed, "the first's arm switch armed {} and {}", a.armed, b.armed);
            assert!(a.surface_commands[0] > 0.5, "the first's aileron {}", a.surface_commands[0]);
            assert_eq!((a.input.roll, b.input.roll), (1.0, -1.0));
            // (Disarmed, the second's surfaces stand still.)
            assert_eq!(b.surface_commands[0], 0.0);
            assert_eq!(b.pair.unwrap().companion_surfaces[0], a.surface_commands[0]);
            second_hub.set_arm_switch(true);
            run_for(&runtime, 0.3);
            let (a, b) = (runtime.snapshot(), second.snapshot());
            assert!(b.armed);
            assert!(a.surface_commands[0] > 0.5 && b.surface_commands[0] < -0.5, "ailerons {} and {}", a.surface_commands[0], b.surface_commands[0]);
            // Tab is nobody's.
            runtime.switch_craft();
            second.switch_craft();
            run_for(&runtime, 0.1);
            assert_eq!(runtime.snapshot().pair.unwrap().active, first);
            // The second hands their craft to its program and takes it back;
            // the first's stays theirs throughout.
            second.set_autonomous(first.other(), true);
            run_for(&runtime, 0.1);
            let phases = runtime.snapshot().pair.unwrap().phases;
            assert_eq!(phases[first.index()], "pilot");
            assert_ne!(phases[first.other().index()], "pilot");
            second.set_autonomous(first.other(), false);
            run_for(&runtime, 0.1);
            assert_eq!(second.snapshot().pair.unwrap().phases, ["pilot", "pilot"]);
            // Either one's reset puts both back, disarmed, the line whole.
            second_hub.request_reset();
            run_for(&runtime, 0.1);
            let (a, b) = (runtime.snapshot(), second.snapshot());
            assert!(!a.armed && !b.armed);
            assert_eq!((a.resets, b.resets), (1, 1));
            // Dropping the second's handle leaves the flight flying.
            drop(second);
            let before = runtime.snapshot().sim_time;
            run_for(&runtime, 0.1);
            assert!(runtime.snapshot().sim_time > before);
        }
    }

    #[test]
    fn either_of_two_pilots_lets_the_line_go() {
        for by_second in [false, true] {
            let (runtime, second, hub, second_hub) = tow_runtime_for_two(Craft::Tug);
            // The glider's pilot leaves it to its program for the climb.
            second.set_autonomous(Craft::Glider, true);
            second.set_mode(polot_core::FlightMode::Angle);
            runtime.set_mode(polot_core::FlightMode::Angle);
            hub.set_arm_switch(true);
            second_hub.set_arm_switch(true);
            run_for(&runtime, 0.2);
            // The tug's pilot: the throttle opened over two seconds (opened
            // at once it parts the weak link), the nose held up.
            for i in 0..=20 {
                hub.set_sticks(i as f32 / 20.0, 0.0, -0.5, 0.0);
                run_for(&runtime, 0.1);
            }
            run_for(&runtime, 12.0);
            let s = runtime.snapshot();
            let pair = s.pair.unwrap();
            assert_eq!(pair.line, Line::Attached, "{} N of {}", pair.tension, pair.weak_link);
            assert!(s.state.position.y > 10.0 && pair.companion.position.y > 5.0, "{} and {} m up", s.state.position.y, pair.companion.position.y);
            assert!(pair.tension < pair.weak_link);
            // The glider's pilot takes it back and one of them lets go.
            second.set_autonomous(Craft::Glider, false);
            second_hub.set_sticks(1.0, 0.0, 0.0, 0.0);
            if by_second { second.release_tow() } else { runtime.release_tow() }
            run_for(&runtime, 3.0);
            let (a, b) = (runtime.snapshot(), second.snapshot());
            assert_eq!((a.pair.unwrap().line, b.pair.unwrap().line), (Line::Released, Line::Released));
            assert_eq!(b.pair.unwrap().phases, ["pilot", "pilot"]);
            assert!(a.state.position.y > 10.0 && b.state.position.y > 5.0, "{} and {} m up after the release", a.state.position.y, b.state.position.y);
            // The tug's pilot hands over: its program brings it down.
            runtime.set_autonomous(Craft::Tug, true);
            run_for(&runtime, 1.0);
            let phases = runtime.snapshot().pair.unwrap().phases;
            assert!(phases[0] != "pilot" && phases[1] == "pilot", "{phases:?}");
        }
    }

    #[test]
    fn the_game_cuts_the_motors_weakens_a_rotor_and_hears_of_a_crash() {
        let hub = Arc::new(InputHub::default());
        let runtime = Runtime::start(Sim::new(DroneParams::default()), hub.clone(), Vec3::new(0.0, 0.2, 0.0), 0.0);
        runtime.set_manual_clock(true);
        runtime.advance(300);
        // Settling on its feet from a hand's height is no blow to speak of.
        assert!(runtime.take_hardest_hit() < 2.5);
        assert_eq!(runtime.take_hardest_hit(), 0.0, "asked again, nothing new");
        // Cut, the arm switch and full throttle lift nothing.
        runtime.set_motors_cut(true);
        hub.set_arm_switch(true);
        runtime.advance(100);
        hub.set_sticks(1.0, 0.0, 0.0, 0.0);
        runtime.advance(1000);
        let s = runtime.snapshot();
        assert!(s.armed && s.on_ground, "the switch is still the pilot's");
        assert_eq!(s.motor_commands, [0.0; MAX_ROTORS]);
        // Given back, the craft is off at once: the pilot was armed, with
        // the throttle open.
        runtime.set_motors_cut(false);
        runtime.advance(1000);
        let up = runtime.snapshot().state;
        assert!(up.position.y > 5.0, "{} m up", up.position.y);
        // A twentieth of the thrust from every rotor: too little to hold
        // it up, full throttle or not, and it slows.
        runtime.set_rotor_health([0.05; MAX_ROTORS]);
        runtime.advance(1000);
        let weak = runtime.snapshot().state;
        assert!(weak.velocity.y < up.velocity.y - 5.0, "{} then {} m/s", up.velocity.y, weak.velocity.y);
        // Cut again from up there: it comes down hard, and the game is told.
        runtime.set_motors_cut(true);
        for _ in 0..20 {
            runtime.advance(1000);
        }
        assert!(runtime.snapshot().on_ground);
        let hit = runtime.take_hardest_hit();
        assert!(hit > 8.0, "came down at {hit} m/s");
    }

    #[test]
    fn wind_carries_a_falling_quad_along() {
        let hub = Arc::new(InputHub::default());
        let runtime = Runtime::start(
            Sim::new(DroneParams::default()),
            hub,
            Vec3::new(0.0, 50.0, 0.0),
            0.0,
        );
        off_the_clock(&runtime);
        runtime.set_wind(Vec3::new(12.0, 0.0, 0.0));
        runtime.advance(400);
        let s = runtime.snapshot();
        assert!(s.state.velocity.x > 0.3, "drift {} m/s", s.state.velocity.x);
        assert!(s.state.velocity.z.abs() < 0.05);
    }
    /// The rows of a pair log just closed: (the pair's clock, the craft's
    /// own, east, north, up) of each craft, and its events.
    fn pair_rows(path: &std::path::Path) -> ([Vec<(f64, f64, Vec3)>; 2], Vec<String>) {
        let text = std::fs::read_to_string(path).unwrap();
        let mut rows = [Vec::new(), Vec::new()];
        let mut events = Vec::new();
        for line in text.lines().skip(2) {
            if let Some(event) = line.strip_prefix("# @") {
                events.push(event.to_string());
            } else if !line.starts_with('#') {
                let cells: Vec<f64> = line.split(',').map(|c| c.parse().unwrap_or(0.0)).collect();
                rows[cells[1] as usize - 1].push((cells[0], cells[2], Vec3::new(cells[9] as f32, cells[10] as f32, cells[11] as f32)));
            }
        }
        (rows, events)
    }

    fn pair_path(tag: &str) -> std::path::PathBuf {
        std::env::temp_dir().join(format!("polot-pair-{tag}-{}.csv", std::process::id()))
    }

    #[test]
    fn a_tow_is_written_down_as_two_craft_in_step_with_what_its_line_did() {
        // Flown by hand, nothing is written before the pilot arms; and a
        // tug at full throttle from standing parts the weak link.
        let (runtime, hub) = tow_runtime(false);
        let path = pair_path("tow-by-hand");
        let log = PairLog::new(path.clone(), "kind=tow", [1, 1], ["built-in", "built-in"]);
        runtime.record_pair(log.clone(), 0);
        runtime.advance(200);
        log.flush();
        assert!(!path.exists());
        hub.set_arm_switch(true);
        runtime.advance(100);
        hub.set_sticks(1.0, 0.0, 0.0, 0.0);
        runtime.advance(1500);
        drop(runtime);
        log.close();
        let (rows, events) = pair_rows(&path);
        assert!(rows[0].len() > 100 && rows[0].len() == rows[1].len());
        assert!(events[0].contains(" tow line=attached by=- active=1 flown=p1,program"), "{}", events[0]);
        assert!(events.iter().any(|e| e.contains(" tow line=broken by=- ")), "{events:#?}");
        let _ = std::fs::remove_file(&path);

        // Flown by its programs, which the pilot watches.
        let (runtime, _hub) = tow_runtime(true);
        let path = pair_path("tow");
        let log = PairLog::new(path.clone(), "kind=tow", [1, 1], ["built-in", "built-in"]);
        runtime.record_pair(log.clone(), 0);
        runtime.advance(3000);
        assert_eq!(runtime.mark(), 1);
        runtime.advance(500);
        runtime.switch_craft();
        runtime.advance(500);
        runtime.release_tow();
        runtime.advance(500);
        runtime.stop_pair();
        runtime.advance(100);
        log.close();
        let (rows, events) = pair_rows(&path);
        // Both craft at every moment written, of the same step.
        assert!(rows[0].len() > 400 && rows[0].len() == rows[1].len(), "{} and {}", rows[0].len(), rows[1].len());
        for (tug, glider) in rows[0].iter().zip(&rows[1]) {
            assert_eq!((tug.0, tug.1), (glider.0, glider.1));
        }
        // A hundred rows a second on the pair's clock, which the craft's
        // own runs with.
        let (first, last) = (rows[0][0], *rows[0].last().unwrap());
        assert!((rows[0][1].0 - first.0 - 0.01).abs() < 1e-9 && ((last.0 - first.0) - (last.1 - first.1)).abs() < 1e-6);
        // The glider behind the tug on the line.
        assert!((rows[1][0].2.distance(first.2) - 20.6).abs() < 1.0, "{}", rows[1][0].2.distance(first.2));
        // What the tow was at the start, then the change of craft and the
        // release, to the step.
        let tows: Vec<&String> = events.iter().filter(|e| e.contains(" tow ")).collect();
        assert!(tows[0].contains("line=attached by=- active=1 flown=program,program") && tows[0].contains(" length=20.0 "), "{}", tows[0]);
        let over = tows.iter().find(|e| e.contains("active=2")).expect("the pilot went over");
        assert!(over.contains("line=attached"), "{over}");
        let let_go = tows.iter().find(|e| e.contains("line=released")).expect("the line was let go");
        assert!(let_go.contains("by=p1"), "{let_go}");
        let at = |event: &str| event.split(' ').next().unwrap().parse::<f64>().unwrap();
        assert!((at(let_go) - at(over) - 0.5).abs() < 0.002, "{} after the change of craft", at(let_go) - at(over));
        // The pull in the line ten times a second while it held.
        let pulls = events.iter().filter(|e| e.contains(" pull n=")).count();
        assert!((30..=45).contains(&pulls), "{pulls} pulls");
        assert!(events.iter().all(|e| !e.contains(" pull ") || at(e) < at(let_go)));
        // The mark is the pilot's craft's.
        let text = std::fs::read_to_string(&path).unwrap();
        assert!(text.contains("; rows=") && text.lines().filter(|l| !l.starts_with('#') && l.ends_with(",1") && l.split(',').nth(1) == Some("1")).count() == 1);
        let _ = std::fs::remove_file(&path);
    }

    /// Two craft each in a loop of its own, written to one pair log.
    fn two_runtimes(log: &PairLog, by_hand: bool) -> [(Runtime, Arc<InputHub>); 2] {
        [0, 1].map(|craft| {
            let hub = Arc::new(InputHub::default());
            let runtime = Runtime::start(Sim::new(DroneParams::default()), hub.clone(), Vec3::new(craft as f32 * 5.0, 0.1, 0.0), 0.0);
            // (A step begun on the clock is over before the log is there:
            // by hand for certain, on the clock as good as.)
            if by_hand {
                off_the_clock(&runtime);
            } else {
                thread::sleep(Duration::from_millis(5));
            }
            runtime.record_pair(log.clone(), craft);
            (runtime, hub)
        })
    }

    #[test]
    fn two_loops_stepped_by_hand_write_one_clock() {
        let path = pair_path("hand");
        let log = PairLog::new(path.clone(), "kind=free", [4, 4], ["built-in", "built-in"]);
        let both = two_runtimes(&log, true);
        for (_, hub) in &both {
            hub.set_arm_switch(true);
        }
        // As the game's tests fly them: one a frame's worth, then the other.
        for _ in 0..40 {
            for (runtime, _) in &both {
                runtime.advance(20);
            }
        }
        assert_eq!(log.clock_ms(), 800);
        log.event("match state=running");
        for (runtime, _) in &both {
            runtime.advance(20);
            runtime.stop_pair();
        }
        log.close();
        let (rows, events) = pair_rows(&path);
        // The same moments of both, each as many steps of its own clock on
        // from its first row. (Not at the same reading of it: a loop begins
        // on the clock, and on a busy machine one of the two has taken a
        // step or two by the time it is told to wait for a hand.)
        assert!(rows[0].len() >= 80 && rows[0].len() == rows[1].len(), "{} and {}", rows[0].len(), rows[1].len());
        for (a, b) in rows[0].iter().zip(&rows[1]) {
            assert_eq!(a.0, b.0);
            assert!(((a.1 - rows[0][0].1) - (b.1 - rows[1][0].1)).abs() < 1e-9 && (a.0 - a.1 - (rows[0][0].0 - rows[0][0].1)).abs() < 1e-9);
        }
        assert_eq!(events, ["0.800 match state=running"]);
        let _ = std::fs::remove_file(&path);
    }

    /// How far apart in time the two craft's rows of the same moment of
    /// the pair's clock were flown, s: by each loop's own word on when its
    /// newest state is for (`Snapshot::valid_at`).
    fn skew(both: &[(Runtime, Arc<InputHub>); 2], rows: &[Vec<(f64, f64, Vec3)>; 2], seen: [Snapshot; 2], origin: Instant) -> f64 {
        // The last moment both have a row of.
        let last = rows[0].last().unwrap().0.min(rows[1].last().unwrap().0);
        let _ = both;
        let when = |craft: usize| {
            let row = rows[craft].iter().rev().find(|row| (row.0 - last).abs() < 1e-9).expect("a row of each at the same moment");
            seen[craft].valid_at.duration_since(origin).as_secs_f64() - (seen[craft].sim_time - row.1)
        };
        (when(0) - when(1)).abs()
    }

    /// On the clock, and it holds on a busy machine. Two loops, each
    /// paused and released in turn as the game does it: the pair's one
    /// clock stands while both stand. It waits for rows, not for a time,
    /// and the bound is from above: the pair's clock has gone no further
    /// than the time gone by less the 300 ms both loops stood (give the
    /// backlog a loop makes up, `CATCH_UP`). A busy machine flies less in
    /// the time, never more; a pause counted on the clock is 300 ms over.
    /// One of the two is held up for 150 ms while it stands (a machine put
    /// to sleep during a pause): that is not time of the pair's either,
    /// and used to be added to its clock at the release.
    /// How closely the two keep together is the next test's.
    #[test]
    fn two_loops_on_the_clock_leave_a_pause_out_of_their_one_clock() {
        let path = pair_path("clock-pause");
        let log = PairLog::new(path.clone(), "kind=free", [4, 4], ["built-in", "built-in"]);
        let began = Instant::now();
        let held_up = Arc::new(AtomicBool::new(false));
        let both = [0, 1].map(|craft| {
            let hub = Arc::new(InputHub::default());
            let sim = if craft == 0 {
                let fc = Staller { steps: 0, at: 0, holds: 0, hold_at: 50, stall: Duration::from_millis(150), stalled: held_up.clone() };
                Sim::with_fc(DroneParams::default(), Box::new(fc))
            } else {
                Sim::new(DroneParams::default())
            };
            let runtime = Runtime::start(sim, hub.clone(), Vec3::new(craft as f32 * 5.0, 0.1, 0.0), 0.0);
            runtime.record_pair(log.clone(), craft);
            (runtime, hub)
        });
        for (_, hub) in &both {
            hub.set_arm_switch(true);
        }
        wait_for("both to have flown a while", || log.clock_ms() >= 200);
        for (runtime, _) in &both {
            runtime.set_paused(true);
        }
        wait_for("both to stand", || both.iter().all(|(runtime, _)| runtime.snapshot().paused));
        let stood = log.clock_ms();
        thread::sleep(Duration::from_millis(300));
        wait_for("the one held up to be let go", || held_up.load(Ordering::Relaxed));
        assert_eq!(log.clock_ms(), stood, "the pair's clock went on while both stood");
        for (runtime, _) in &both {
            runtime.set_paused(false);
        }
        wait_for("both to fly on", || log.clock_ms() >= stood + 200);
        let clock = log.clock_ms() as f64 / 1000.0;
        let gone_by = began.elapsed().as_secs_f64();
        for (runtime, _) in &both {
            runtime.stop_pair();
        }
        thread::sleep(Duration::from_millis(5));
        log.close();
        assert!(clock <= gone_by - 0.3 + CATCH_UP.as_secs_f64() + 0.005, "the pair's clock at {clock} s after {gone_by} s with 0.3 s of them stood still");
        // Both wrote, before the pause and after it, on the one clock.
        let (rows, _) = pair_rows(&path);
        for craft in &rows {
            assert!(craft.iter().any(|row| row.0 < stood as f64 / 1000.0) && craft.iter().any(|row| row.0 > stood as f64 / 1000.0 + 0.1), "{} rows", craft.len());
            assert!(craft.windows(2).all(|two| two[1].0 > two[0].0 && two[1].1 > two[0].1));
        }
        let _ = std::fs::remove_file(&path);
    }

    /// Real time, to the millisecond: for a machine with nothing else to
    /// do. Held up for more than `CATCH_UP` a loop drops steps, and one
    /// dropped between its last row and the look at it here is taken for
    /// skew; the test's own sleeps run long too. `cargo test -- --ignored
    /// quiet_machine` runs it, and scripts/check.sh does.
    #[test]
    #[ignore = "real time to the millisecond: needs a quiet machine"]
    fn on_a_quiet_machine_two_loops_on_the_clock_stay_within_two_milliseconds_of_each_other() {
        let origin = Instant::now();
        let path = pair_path("clock");
        let log = PairLog::new(path.clone(), "kind=free", [4, 4], ["built-in", "built-in"]);
        let both = two_runtimes(&log, false);
        for (_, hub) in &both {
            hub.set_arm_switch(true);
        }
        thread::sleep(Duration::from_millis(400));
        // A pause, as the game makes one: one after the other.
        for on in [true, false] {
            for (runtime, _) in &both {
                runtime.set_paused(on);
            }
            thread::sleep(Duration::from_millis(60));
        }
        thread::sleep(Duration::from_millis(400));
        let seen = [both[0].0.snapshot(), both[1].0.snapshot()];
        for (runtime, _) in &both {
            runtime.stop_pair();
        }
        thread::sleep(Duration::from_millis(5));
        log.close();
        let (rows, _) = pair_rows(&path);
        assert!(rows[0].len() > 60 && rows[1].len() > 60, "{} and {}", rows[0].len(), rows[1].len());
        // The pause is not on the pair's clock.
        let length = rows[0].last().unwrap().0 - rows[0][0].0;
        assert!(length > 0.6 && length < 1.0, "{length} s");
        let apart = skew(&both, &rows, seen, origin);
        println!("skew between the two craft's rows: {:.3} ms", apart * 1000.0);
        assert!(apart < 0.002, "{} ms apart", apart * 1000.0);
        let _ = std::fs::remove_file(&path);
    }

}
