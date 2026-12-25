use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};

use polot_core::glam::Vec3;
use polot_core::{Controls, Craft, FcLinkStats, FcStatus, FlowReading, GpsReading, Line, Range, Sim, State, PerRotor, Surfaces, TowFlight, MAX_ROTORS, MAX_SURFACES};

use crate::flight_log::{FlightLog, Row, STEPS_PER_ROW};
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
    /// Where the glider's program lands it.
    pub spot: Vec3,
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
    /// A tow flight: changes of craft asked for so far, whether the line
    /// is to be let go, and which craft fly by their programs whoever is
    /// with them (tug, glider).
    switches: std::sync::atomic::AtomicU32,
    release: AtomicBool,
    autonomous: [AtomicBool; 2],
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
        let other = flight.pair.sim(flight.active.other());
        Some(PairSnapshot {
            active: flight.active,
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
            spot: flight.plan.spot.position,
        })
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
    fc_name: String,
    rotors: usize,
    thread: Option<JoinHandle<()>>,
}

impl Runtime {
    /// Take ownership of `sim` and start flying it from `spawn`.
    pub fn start(sim: Sim, hub: Arc<InputHub>, spawn: Vec3, spawn_yaw: f32) -> Self {
        Self::start_flying(Flown::Solo(sim), hub, spawn, spawn_yaw)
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
        Self::start_flying(Flown::Pair(Box::new(flight)), hub, spawn, spawn_yaw)
    }

    fn start_flying(mut flown: Flown, hub: Arc<InputHub>, spawn: Vec3, spawn_yaw: f32) -> Self {
        flown.reset(spawn, spawn_yaw);
        let autonomous = match &flown {
            Flown::Solo(_) => [false; 2],
            Flown::Pair(flight) => flight.autonomous,
        };
        let pair = flown.pair();
        let sim = flown.sim();
        let fc_name = sim.fc.name().to_owned();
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
            snapshot: Mutex::new(Snapshot {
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
                resets: hub.resets(),
                valid_at: Instant::now(),
                stats: LoopStats::default(),
                gps: sim.gps.reading(),
                pair,
            }),
            fc_status: Mutex::new(sim.fc.status()),
            log: Mutex::new(None),
            marks: std::sync::atomic::AtomicU32::new(0),
            switches: std::sync::atomic::AtomicU32::new(0),
            release: AtomicBool::new(false),
            autonomous: autonomous.map(AtomicBool::new),
        });
        let rotors = sim.params.rotors();
        let thread = {
            let (shared, hub) = (shared.clone(), hub.clone());
            thread::Builder::new()
                .name("polot-loop".into())
                .spawn(move || run(flown, &shared, &hub, spawn, spawn_yaw))
                .expect("spawn sim thread")
        };
        Self {
            shared,
            hub,
            fc_name,
            rotors,
            thread: Some(thread),
        }
    }

    /// Write this flight down, from its first arming, to a CSV file at
    /// `path` (see `flight_log`); any log being written is closed first.
    pub fn record_to(&self, path: std::path::PathBuf) {
        let old = self.shared.log.lock().unwrap().take();
        drop(old);
        let log = FlightLog::new(path, self.rotors, &self.fc_name);
        *self.shared.log.lock().unwrap() = Some(log);
    }

    /// Close the flight log, if one is being written; where it went.
    pub fn stop_recording(&self) -> Option<std::path::PathBuf> {
        let log = self.shared.log.lock().unwrap().take();
        log.map(|log| log.path().to_owned())
    }

    /// Where the flight log is being written, if it is.
    pub fn recording(&self) -> Option<std::path::PathBuf> {
        self.shared.log.lock().unwrap().as_ref().map(|log| log.path().to_owned())
    }

    /// Mark this moment in the flight log: its number (from 1), or 0 if
    /// nothing is being written.
    pub fn mark(&self) -> u32 {
        if self.shared.log.lock().unwrap().is_none() {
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
        self.shared.noclip.store(on, Ordering::Relaxed);
    }

    /// Turtle mode on or off (`Sim::turtle`).
    pub fn set_turtle(&self, on: bool) {
        self.shared.turtle.store(on, Ordering::Relaxed);
    }

    /// The learner's help, a sum of `Sim::TUTOR_...` bits (`Sim::tutor`).
    pub fn set_tutor(&self, bits: u8) {
        self.shared.tutor.store(bits, Ordering::Relaxed);
    }

    /// How the sticks are taken (`Sim::mode`).
    pub fn set_mode(&self, mode: polot_core::FlightMode) {
        self.shared.mode.store(mode.index(), Ordering::Relaxed);
    }

    /// Steady wind, world frame, m/s: the velocity of the air.
    pub fn set_wind(&self, wind: Vec3) {
        *self.shared.wind.lock().unwrap() = wind;
    }

    /// How the battery behaves: never sagging or running down, sagging
    /// only, or as a real pack.
    pub fn set_battery(&self, mode: polot_core::BatteryMode) {
        *self.shared.battery.lock().unwrap() = mode;
    }

    /// The ideal GPS or the realistic one, changed in flight
    /// (`polot_core::Gps::set_mode`).
    pub fn set_gps(&self, mode: polot_core::GpsMode) {
        *self.shared.gps.lock().unwrap() = mode;
    }

    /// In a tow flight: the pilot goes over to the other craft. Its program
    /// takes the one left from what it is doing at that moment, and the
    /// one gone to flies on from the pilot's sticks as they are (unless it
    /// is set to fly by itself). Flying alone it does nothing.
    pub fn switch_craft(&self) {
        self.shared.switches.fetch_add(1, Ordering::Relaxed);
    }

    /// In a tow flight: let the line go.
    pub fn release_tow(&self) {
        self.shared.release.store(true, Ordering::Relaxed);
    }

    /// In a tow flight: whether `craft` is flown by its program even while
    /// the pilot is with it (they watch), or by the pilot when they are.
    pub fn set_autonomous(&self, craft: Craft, on: bool) {
        self.shared.autonomous[craft.index()].store(on, Ordering::Relaxed);
    }

    pub fn is_paused(&self) -> bool {
        self.shared.paused.load(Ordering::Relaxed)
    }

    pub fn snapshot(&self) -> Snapshot {
        *self.shared.snapshot.lock().unwrap()
    }

    /// The flight controller's own word on whether it is armed, its mode
    /// and its latest warning (`FlightController::status`), at most 50 ms
    /// old. Where it does not say, `armed` is `None` and the arm switch
    /// stands for it.
    pub fn fc_status(&self) -> FcStatus {
        self.shared.fc_status.lock().unwrap().clone()
    }
}

impl Drop for Runtime {
    fn drop(&mut self) {
        self.shared.running.store(false, Ordering::Relaxed);
        if let Some(t) = self.thread.take() {
            let _ = t.join();
        }
    }
}

/// How far down `Snapshot::height` looks, m.
const HEIGHT_REACH: f32 = 400.0;

fn run(mut flown: Flown, shared: &Shared, hub: &InputHub, mut spawn: Vec3, mut spawn_yaw: f32) {
    let period = Duration::from_secs_f64(Sim::DT as f64);
    let scheduling = make_responsive();

    let mut armed = false;
    let mut height = HEIGHT_REACH;
    let mut steps = 0u32;
    let mut logged_marks = 0u32;
    let mut stats = LoopStats::default();
    let mut window = Window::new();
    let mut deadline = Instant::now() + period;
    let mut switched = 0u32;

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
        }

        let (reset, moved) = hub.take_reset();
        if let Some(to) = moved {
            (spawn, spawn_yaw) = to;
        }
        if reset {
            flown.reset(spawn, spawn_yaw);
            armed = false;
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
                flight.release();
            }
            flight.autonomous = [0, 1].map(|i| shared.autonomous[i].load(Ordering::Relaxed));
        }
        let paused = shared.paused.load(Ordering::Relaxed);
        if paused {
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
                snapshot.resets = hub.resets();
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
        flown.each(|sim| {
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
            Flown::Pair(flight) => (flight.tutor, flight.mode) = (tutor, mode),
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
        match &mut flown {
            Flown::Solo(sim) => sim.step(&controls),
            Flown::Pair(flight) => flight.step(&controls),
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
                    height,
                    on_ground: sim.on_ground,
                    gps: sim.gps.reading(),
                    mark,
                });
            }
        }
        *shared.snapshot.lock().unwrap() = Snapshot {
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
            resets: hub.resets(),
            // Stamp with the schedule, not the jittery wake-up, so display
            // extrapolation stays smooth.
            valid_at: deadline,
            stats,
            gps: sim.gps.reading(),
            pair,
        };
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

    #[test]
    fn pause_freezes_the_sim_and_release_carries_on() {
        let hub = Arc::new(InputHub::default());
        let runtime = Runtime::start(
            Sim::new(DroneParams::default()),
            hub.clone(),
            Vec3::new(0.0, 5.0, 0.0),
            0.0,
        );
        // Falling, disarmed.
        thread::sleep(Duration::from_millis(60));
        runtime.set_paused(true);
        thread::sleep(Duration::from_millis(20));
        let a = runtime.snapshot();
        thread::sleep(Duration::from_millis(80));
        let b = runtime.snapshot();
        assert!(a.paused && b.paused);
        assert_eq!(a.sim_time, b.sim_time);
        assert_eq!(a.state.position, b.state.position);
        // Drawn exactly where it stopped, however long ago that was.
        assert_eq!(b.state_at(Instant::now()).position, b.state.position);

        runtime.set_paused(false);
        thread::sleep(Duration::from_millis(60));
        let c = runtime.snapshot();
        assert!(!c.paused);
        // Carried on from where it was: no jump for the time spent paused.
        let ran = c.sim_time - b.sim_time;
        assert!(ran > 0.03 && ran < 0.09, "ran {ran} s after release");
        assert!(c.state.position.y < b.state.position.y);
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
        thread::sleep(Duration::from_millis(100));
        assert_eq!(runtime.fc_status().armed, Some(false));
        hub.set_arm_switch(true);
        thread::sleep(Duration::from_millis(150));
        assert_eq!(runtime.fc_status().armed, Some(true));
        hub.set_arm_switch(false);
        thread::sleep(Duration::from_millis(150));
        assert_eq!(runtime.fc_status().armed, Some(false));
    }

    /// A flight controller that holds the loop up once, at its step `at`.
    struct Staller {
        steps: u32,
        at: u32,
        stall: Duration,
    }

    impl polot_core::FlightController for Staller {
        fn step(&mut self, _input: &polot_core::FcInput) -> polot_core::Outputs {
            self.steps += 1;
            if self.steps == self.at {
                thread::sleep(self.stall);
            }
            polot_core::Outputs::OFF
        }

        fn reset(&mut self) {}

        fn name(&self) -> &str {
            "staller"
        }
    }

    #[test]
    fn the_craft_is_never_drawn_stepping_back_after_the_loop_stalls() {
        // One stall the loop makes up step by step, one whose backlog it drops.
        for stall_ms in [22, 60] {
            let fc = Box::new(Staller { steps: 0, at: 600, stall: Duration::from_millis(stall_ms) });
            let runtime = Runtime::start(
                Sim::with_fc(DroneParams::default(), fc),
                Arc::new(InputHub::default()),
                Vec3::new(0.0, 2000.0, 0.0),
                0.0,
            );
            // Falling, disarmed, some 6 m/s by the stall: what would be
            // drawn, looked at four thousand times a second.
            let began = Instant::now();
            let mut last: Option<(f32, f64)> = None;
            let (mut back, mut time_back, mut still) = (0.0f32, 0.0f64, Duration::ZERO);
            let mut still_since = None;
            while began.elapsed() < Duration::from_millis(900) {
                let now = Instant::now();
                let snapshot = runtime.snapshot();
                let (y, time) = (snapshot.state_at(now).position.y, snapshot.sim_time_at(now));
                if let Some((last_y, last_time)) = last {
                    // It falls: a rise is a step back.
                    back = back.max(y - last_y);
                    time_back = time_back.max(last_time - time);
                    if y == last_y {
                        still = still.max(now - *still_since.get_or_insert(now));
                    } else {
                        still_since = None;
                    }
                }
                last = Some((y, time));
                thread::sleep(Duration::from_micros(250));
            }
            // (It did stall: the picture stood once the coasting ran out.)
            assert!(still > Duration::from_millis(stall_ms.saturating_sub(40)), "stalled {stall_ms} ms, stood {still:?}");
            // A stall of 60 ms used to put it back 14 cm; coasting alone is
            // out by a millimetre or so.
            assert!(back < 0.01, "after a stall of {stall_ms} ms the craft was drawn {:.1} cm back", back * 100.0);
            assert!(time_back < 0.002, "after a stall of {stall_ms} ms the time shown went {time_back} s back");
        }
    }

    #[test]
    fn resets_are_counted_whoever_asks_and_across_a_new_loop() {
        let hub = Arc::new(InputHub::default());
        let start = || Runtime::start(Sim::new(DroneParams::default()), hub.clone(), Vec3::new(0.0, 5.0, 0.0), 0.0);
        let runtime = start();
        thread::sleep(Duration::from_millis(30));
        assert_eq!(runtime.snapshot().resets, 0);
        // As a button on the device does it.
        hub.request_reset();
        thread::sleep(Duration::from_millis(30));
        assert_eq!(runtime.snapshot().resets, 1);
        // Paused, it still happens and is still told.
        runtime.set_paused(true);
        thread::sleep(Duration::from_millis(30));
        hub.request_reset_at(Vec3::new(0.0, 9.0, 0.0), 0.0);
        thread::sleep(Duration::from_millis(30));
        assert_eq!(runtime.snapshot().resets, 2);
        // Another flight controller: a new loop, started with a reset.
        drop(runtime);
        hub.request_reset();
        let runtime = start();
        thread::sleep(Duration::from_millis(30));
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
        runtime.set_manual_clock(true);
        thread::sleep(Duration::from_millis(20));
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
        thread::sleep(Duration::from_millis(20));
        let s = runtime.snapshot();
        assert!(s.pair.is_none() && s.companion_at(Instant::now()).is_none());
        // What a tow flight is asked does nothing to it.
        runtime.switch_craft();
        runtime.release_tow();
        thread::sleep(Duration::from_millis(20));
        assert!(runtime.snapshot().pair.is_none());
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

    #[test]
    fn wind_carries_a_falling_quad_along() {
        let hub = Arc::new(InputHub::default());
        let runtime = Runtime::start(
            Sim::new(DroneParams::default()),
            hub,
            Vec3::new(0.0, 50.0, 0.0),
            0.0,
        );
        runtime.set_wind(Vec3::new(12.0, 0.0, 0.0));
        thread::sleep(Duration::from_millis(400));
        let s = runtime.snapshot();
        assert!(s.state.velocity.x > 0.3, "drift {} m/s", s.state.velocity.x);
        assert!(s.state.velocity.z.abs() < 0.05);
    }
}
