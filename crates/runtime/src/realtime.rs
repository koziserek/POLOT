use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};

use polot_core::glam::Vec3;
use polot_core::{Controls, FcLinkStats, FcStatus, FlowReading, GpsReading, Range, Sim, State, PerRotor, Surfaces, MAX_ROTORS, MAX_SURFACES};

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
    /// Wall-clock instant `state` is valid for.
    pub valid_at: Instant,
    pub stats: LoopStats,
    /// What the GPS receiver last reported.
    pub gps: GpsReading,
}

impl Snapshot {
    /// Longest gap in sim updates that drawing will bridge, s.
    const MAX_COAST: f32 = 0.025;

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
}

/// How often, in steps, the flight controller is asked how it is.
const FC_STATUS_EVERY: u32 = 50;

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
    pub fn start(mut sim: Sim, hub: Arc<InputHub>, spawn: Vec3, spawn_yaw: f32) -> Self {
        sim.reset(spawn, spawn_yaw);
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
                valid_at: Instant::now(),
                stats: LoopStats::default(),
                gps: sim.gps.reading(),
            }),
            fc_status: Mutex::new(sim.fc.status()),
            log: Mutex::new(None),
            marks: std::sync::atomic::AtomicU32::new(0),
        });
        let rotors = sim.params.rotors();
        let thread = {
            let (shared, hub) = (shared.clone(), hub.clone());
            thread::Builder::new()
                .name("polot-loop".into())
                .spawn(move || run(sim, &shared, &hub, spawn, spawn_yaw))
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

fn run(mut sim: Sim, shared: &Shared, hub: &InputHub, mut spawn: Vec3, mut spawn_yaw: f32) {
    let period = Duration::from_secs_f64(Sim::DT as f64);
    let scheduling = make_responsive();

    let mut armed = false;
    let mut height = HEIGHT_REACH;
    let mut steps = 0u32;
    let mut logged_marks = 0u32;
    let mut stats = LoopStats::default();
    let mut window = Window::new();
    let mut deadline = Instant::now() + period;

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
        if late > period * 20 {
            // Hopelessly behind (suspend, debugger...): drop the backlog.
            deadline = started;
            window.overruns += 1;
        }

        let (reset, moved) = hub.take_reset();
        if let Some(to) = moved {
            (spawn, spawn_yaw) = to;
        }
        if reset {
            sim.reset(spawn, spawn_yaw);
            armed = false;
        }
        if hub.take_launch() {
            sim.launch();
        }
        let paused = shared.paused.load(Ordering::Relaxed);
        if paused {
            sim.hold_fc();
            // Keep the beat, so the loop picks up on time when released.
            let mut snapshot = shared.snapshot.lock().unwrap();
            snapshot.paused = true;
            if reset {
                snapshot.state = sim.state;
                snapshot.armed = false;
                snapshot.on_ground = sim.on_ground;
            }
            drop(snapshot);
            if manual {
                // Paused as well: the step asked for is not taken.
                shared.owed.fetch_sub(1, Ordering::Relaxed);
            }
            deadline += period;
            continue;
        }
        sim.wind = *shared.wind.lock().unwrap();
        sim.battery = *shared.battery.lock().unwrap();
        let gps = *shared.gps.lock().unwrap();
        if gps != sim.gps.mode() {
            sim.gps.set_mode(gps);
        }
        sim.noclip = shared.noclip.load(Ordering::Relaxed);
        sim.turtle = shared.turtle.load(Ordering::Relaxed);
        sim.tutor = shared.tutor.load(Ordering::Relaxed);
        sim.mode = polot_core::FlightMode::from_index(shared.mode.load(Ordering::Relaxed));
        // Sample the sticks as late as possible, right before they are used.
        let (input, _) = hub.latest();
        // Like a real FC: the switch arms only once throttle is low, and
        // disarms immediately.
        armed = input.arm_switch && (armed || input.throttle < 0.1);

        sim.step(&Controls {
            throttle: input.throttle,
            roll: input.roll,
            pitch: input.pitch,
            yaw: input.yaw,
            armed,
            throttle_hold: input.throttle_hold,
            ..Controls::default()
        });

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
            // Stamp with the schedule, not the jittery wake-up, so display
            // extrapolation stays smooth.
            valid_at: deadline,
            stats,
            gps: sim.gps.reading(),
        };
        if manual {
            shared.owed.fetch_sub(1, Ordering::Relaxed);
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
