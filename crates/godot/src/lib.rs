//! Godot 4 bindings: a `Drone` node that shows a quad simulated on its own
//! real-time thread.

use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread::JoinHandle;
use std::time::{Duration, Instant};

use polot_core::glam::{Quat, Vec3};
use polot_core::racing_line::{self, Line, Opening};
use polot_core::{
    Airframe, AxisRate, BuiltinFc, DroneParams, FlightController, PerRotor, Rates, Sim, World, MAX_ROTORS,
};
use polot_core::{Craft, Gps, GpsMode, LandingSpot, TowFlight, TowPlan};
use polot_runtime::{
    spawn_device_reader, stick_device_names, ArmControl, AxisCalibration, ArduPilotConfig, InputMap, ArduPilotSitl, BetaflightConfig, BetaflightInProcess,
    BetaflightInProcessConfig, BetaflightSitl, InputHub, PropSound, Px4Config, Px4Setup, Px4Sitl, RotorflightConfig,
    RotorflightSitl, Runtime, Snapshot,
};
use godot::classes::{
    AudioServer, AudioStreamGenerator, AudioStreamGeneratorPlayback, AudioStreamPlayer, INode3D,
    Node3D,
};
use godot::prelude::*;

mod mesh_merge;
mod occluders;
mod recording;
mod video;

use recording::{FlightRecording, PairLogWriter};

struct PolotExtension;

#[gdextension]
unsafe impl ExtensionLibrary for PolotExtension {
    fn on_stage_init(stage: InitStage) {
        // Which display driver the game runs on is asked while the engine
        // is whole (see `on_stage_deinit`). Not in the editor, which sheds
        // the library's stages to load it anew and goes on living.
        if matches!(stage, InitStage::MainLoop) && !godot::classes::Engine::singleton().is_editor_hint() {
            let driver = godot::classes::DisplayServer::singleton().get_name().to_string();
            ON_WAYLAND.store(driver == "Wayland", Ordering::Relaxed);
            IN_GAME.store(true, Ordering::Relaxed);
        }
    }

    fn on_stage_deinit(stage: InitStage) {
        // The threads reading the sticks finish before the library they
        // run in is unloaded: one waking up after that crashed the game as
        // it closed.
        if matches!(stage, InitStage::MainLoop | InitStage::Scene) {
            // The watch over the main loop ends with the game: its thread
            // runs in this library.
            if let Some(FreezeWatch { watch: Some(watch), .. }) = FREEZE_WATCH.lock().unwrap().replace(FreezeWatch {
                watch: None,
                round: 0,
                drawn: 0,
                looked: None,
            }) {
                watch.stand_down();
            }
            polot_runtime::stop_device_readers();
            polot_runtime::flight_log::stop_tidying();
            stop_planners();
        }
        // First of all as the game closes, with the scene still standing:
        // the engine's background work is let finish, or Godot may never
        // end (`finish_background_work` says why). POLOT_QUIT_GUARD=off
        // leaves this out too; =say tells how long it took.
        let asked = std::env::var("POLOT_QUIT_GUARD").unwrap_or_default();
        if matches!(stage, InitStage::MainLoop) && IN_GAME.load(Ordering::Relaxed) && asked != "off" {
            let waited = finish_background_work(Duration::from_secs(60));
            if asked == "say" {
                eprintln!("POLOT: waited {} ms for the engine's background work before closing", waited.as_millis());
            }
        }
        if matches!(stage, InitStage::Scene) {
            release_retired_streams();
            // Last of all, with the flights closed, the settings saved and
            // every thread of the game's finished: Godot's Wayland driver,
            // closed next, can wait for ever for its events thread
            // (polot_runtime::quit_guard says why). The thread is woken
            // until it has gone. POLOT_QUIT_GUARD=off leaves the engine to
            // itself; =stuck is for the test of what is on disk by now
            // (godot/tests/quit_guard_test.gd): the engine never gets
            // further than here, on any display, and the watch soon gives up.
            let stuck = asked == "stuck";
            if stuck || (ON_WAYLAND.load(Ordering::Relaxed) && asked != "off") {
                let mut plan = polot_runtime::quit_guard::Plan::wayland();
                if stuck {
                    plan.give_up = Duration::from_millis(300);
                }
                // Never stood down: this is the last the engine tells the
                // library, and the watch ends with the process.
                std::mem::forget(polot_runtime::quit_guard::watch(plan));
                while stuck {
                    std::thread::park();
                }
            }
        }
    }
}

/// Run by the system the moment the library is loaded, which is before
/// Godot looks for a display: a build with none to draw on says what is
/// missing in one line and ends, where Godot would crash
/// (polot_runtime::display_check). The command line is taken as the system
/// hands it over here: Rust's own copy may not be made yet.
#[cfg(target_os = "linux")]
#[used]
#[link_section = ".init_array"]
static LOOK_FOR_A_DISPLAY: extern "C" fn(std::ffi::c_int, *const *const std::ffi::c_char, *const *const std::ffi::c_char) = {
    extern "C" fn look(count: std::ffi::c_int, words: *const *const std::ffi::c_char, _env: *const *const std::ffi::c_char) {
        if words.is_null() {
            return;
        }
        let args: Vec<String> = (0..count.max(0) as usize)
            .map(|i| unsafe { *words.add(i) })
            .take_while(|word| !word.is_null())
            .map(|word| unsafe { std::ffi::CStr::from_ptr(word) }.to_string_lossy().into_owned())
            .collect();
        polot_runtime::display_check::check_or_end(&args);
    }
    look
};

/// Whether the game (not the editor) draws through Godot's Wayland driver.
static ON_WAYLAND: AtomicBool = AtomicBool::new(false);
/// Whether this is the game and not the editor.
static IN_GAME: AtomicBool = AtomicBool::new(false);

/// The watch over the main loop that writes down what is known when the
/// picture stops in flight (polot_runtime::freeze_watch says why), and
/// what the loop last told it: the engine's count of times round, its
/// count of pictures, and when the window was last looked at.
/// POLOT_FREEZE_WATCH=off leaves it out; a number is the seconds without a
/// picture after which it writes, in place of five.
struct FreezeWatch {
    watch: Option<polot_runtime::freeze_watch::Watch>,
    round: u64,
    drawn: i32,
    looked: Option<Instant>,
}

static FREEZE_WATCH: Mutex<Option<FreezeWatch>> = Mutex::new(None);

/// Told by every craft every time round the main loop; counts once a time
/// round, however many craft there are. A second between looks at the
/// window: under X11 a look asks the server.
fn freeze_watch_beat() {
    let engine = godot::classes::Engine::singleton();
    let mut held = FREEZE_WATCH.lock().unwrap();
    let state = held.get_or_insert_with(|| {
        let asked = std::env::var("POLOT_FREEZE_WATCH").unwrap_or_default();
        let display = godot::classes::DisplayServer::singleton().get_name().to_string();
        // Not in the editor, and not where there is no window to stand still.
        let wanted = asked != "off" && IN_GAME.load(Ordering::Relaxed) && display != "headless";
        let watch = wanted
            .then(|| {
                let folder = godot::classes::Os::singleton().get_user_data_dir().to_string();
                let mut plan = polot_runtime::freeze_watch::Plan::game(Some(std::path::Path::new(&folder).join("freezes")));
                if let Some(seconds) = asked.parse::<f32>().ok().filter(|s| *s >= 0.5) {
                    plan.after = Duration::from_secs_f32(seconds);
                }
                polot_runtime::freeze_watch::Watch::start(plan)
            })
            .flatten();
        FreezeWatch { watch, round: 0, drawn: 0, looked: None }
    });
    let Some(watch) = &state.watch else { return };
    let round = engine.get_process_frames();
    if round == state.round {
        return;
    }
    state.round = round;
    let drawn = engine.get_frames_drawn();
    watch.beat(drawn != state.drawn);
    state.drawn = drawn;
    if state.looked.is_none_or(|then| then.elapsed() >= Duration::from_secs(1)) {
        state.looked = Some(Instant::now());
        let display = godot::classes::DisplayServer::singleton();
        let size = display.window_get_size();
        let about = format!(
            "display driver {}, window {}x{}, mode {:?}, {}, {:?}, frame cap {}, {} pictures so far",
            display.get_name(),
            size.x,
            size.y,
            display.window_get_mode(),
            if display.window_is_focused() { "focused" } else { "not focused" },
            display.window_get_vsync_mode(),
            engine.get_max_fps(),
            drawn
        );
        watch.seen(display.window_can_draw(), &about);
    }
}

/// The flight is left, or the game closes: the loop's silence from here
/// on is not a fault.
fn freeze_watch_rest() {
    if let Some(FreezeWatch { watch: Some(watch), .. }) = &*FREEZE_WATCH.lock().unwrap() {
        watch.rest();
    }
}

/// Wait until none of the engine's low-priority background tasks is still
/// queued, `limit` at most; how long that took. Called as the game closes,
/// while the engine is still whole.
///
/// Godot 4.7 never ends if it is closed with such tasks waiting their turn
/// (godotengine/godot#126038): its worker threads are woken once to say
/// they are idle, those that see a task still queued go back to sleep
/// without saying so, nothing wakes them again, and the main thread waits
/// for them for ever in `WorkerThreadPool::exit_languages_threads()`. The
/// tasks are the renderer's: every pipeline it has not compiled before is
/// compiled as one, a few at a time, so there are hundreds of them in the
/// first seconds of a big map on a computer that has not drawn it before.
///
/// The queue is served in order, so a task of our own put at its end has
/// run only when all that were there before it have been taken up, and by
/// then the queue is empty. Nothing draws any more, so nothing adds to it.
fn finish_background_work(limit: Duration) -> Duration {
    use godot::classes::{WorkerThreadPool, Os};
    let began = Instant::now();
    let mut pool = WorkerThreadPool::singleton();
    // (Any call that is safe on any thread and does nothing.)
    let last = Callable::from_object_method(&Os::singleton(), "get_processor_count");
    let task = pool.add_task_ex(&last).high_priority(false).description("POLOT: the last before closing").done();
    while !pool.is_task_completed(task) {
        if began.elapsed() >= limit {
            eprintln!(
                "POLOT: the engine's background work was not done {} s after the game was closed: \
                 closing without it (Godot may then never end, godotengine/godot#126038).",
                limit.as_secs()
            );
            return began.elapsed();
        }
        std::thread::sleep(Duration::from_millis(2));
    }
    // (Asked for, or the engine says at its end that nobody did.)
    pool.wait_for_task_completion(task);
    began.elapsed()
}

/// Racing lines being worked out, each on a thread of its own: told to
/// stop and waited for as the library is unloaded, like the stick readers
/// (a planner still running then would crash the game as it closes).
static PLANNERS: Mutex<Vec<JoinHandle<()>>> = Mutex::new(Vec::new());
static PLANNERS_STOP: AtomicBool = AtomicBool::new(false);

fn spawn_planner(work: impl FnOnce(&'static AtomicBool) + Send + 'static) {
    let thread = std::thread::spawn(move || work(&PLANNERS_STOP));
    let mut planners = PLANNERS.lock().unwrap();
    planners.retain(|t| !t.is_finished());
    planners.push(thread);
}

fn stop_planners() {
    PLANNERS_STOP.store(true, Ordering::Relaxed);
    let planners: Vec<_> = PLANNERS.lock().unwrap().drain(..).collect();
    for t in planners {
        let _ = t.join();
    }
}

/// A racing line asked for with `plan_racing_line_for`: the line once
/// found, and how long it took (s).
type PlanJob = Arc<Mutex<Option<(Line, f32)>>>;

/// A simulated quadcopter.
///
/// Physics and the flight controller run at 1 kHz on a dedicated thread,
/// independent of the frame rate. A gamepad or radio is read directly from
/// the OS on another thread; the node only draws the newest state each frame.
/// Without such a device, feed it from script with `set_sticks()`.
#[derive(GodotClass)]
#[class(base=Node3D)]
struct Drone {
    hub: Arc<InputHub>,
    runtime: Option<Runtime>,
    last: Option<Snapshot>,
    spawn: (Vec3, f32),
    /// The airframe being flown.
    params: DroneParams,
    /// Collision geometry being assembled, until the node enters the tree.
    building: Option<World>,
    world: Arc<World>,
    sound: Option<Sound>,
    paused: bool,
    noclip: bool,
    turtle: bool,
    tutor: u8,
    mode: u8,
    /// The pilot's stick curves for the built-in controller, if not its own.
    rates: Option<Rates>,
    /// Whether the stick devices are being read already.
    reading_devices: bool,
    /// Whether they are read straight from the OS (Linux); if not, the
    /// game feeds its own joystick input (`feed_joystick`).
    direct_input: bool,
    host_stick: polot_runtime::host_input::HostStick,
    /// The simulated time of the pose last drawn, s (`get_sim_time`).
    drawn_time: f64,
    manual_clock: bool,
    wind: Vec3,
    battery: polot_core::BatteryMode,
    /// The flight log's path without its ".csv" (`start_flight_log`), and
    /// the part being written: a flight started afresh (another flight
    /// controller, say) after one written goes on in "-2", "-3"...
    log_stem: Option<String>,
    log_part: u32,
    /// What the game says of the flight for the log's first line.
    log_about: String,
    /// The log of two craft this one's flight is written to, and which of
    /// the two it is (`record_pair`).
    pair_log: Option<(polot_runtime::pair_log::PairLog, usize)>,
    /// A recorded flight is being shown (`show_recording`): the node is
    /// where `show_moment` last put it, the sim stands still. And whether
    /// the showing itself is paused.
    showing: bool,
    show_paused: bool,
    /// The airframe the node had before a showing made it another
    /// (`show_as`).
    shown_instead_of: Option<DroneParams>,
    /// Which GPS the flight controller gets.
    gps: GpsMode,
    /// A racing line being worked out on a thread of its own, and then the
    /// line found.
    racing_line: Option<Arc<Mutex<Option<Line>>>>,
    /// Racing lines asked for any airframe (`plan_racing_line_for`).
    plan_jobs: Vec<PlanJob>,
    /// A tow flight, if that is what is flown (`set_tow`).
    tow: Option<TowSetup>,
    /// A tow flight with two pilots (`ride_tow`). The first pilot's node
    /// leaves the second's handle on the flight here each time it starts
    /// one; the second pilot's node holds the first's `seat_offer` as
    /// `riding`, takes what is left there, and runs no flight of its own.
    seat_offer: Arc<Mutex<Option<Runtime>>>,
    riding: Option<Arc<Mutex<Option<Runtime>>>>,
    /// The motors cut by the game, and the share of its thrust each rotor
    /// makes (`set_motors_cut`, `set_rotor_health`).
    cut: bool,
    rotor_health: PerRotor,
    base: Base<Node3D>,
}

/// What a tow flight is made of: `Drone::params` is then the airframe of
/// the craft the pilot is with, and changes when they change craft.
struct TowSetup {
    /// The tug's and the glider's airframes.
    craft: [DroneParams; 2],
    /// Which of them the pilot is with.
    active: Craft,
    /// Flown by their programs whoever is with them.
    autonomous: [bool; 2],
    /// The line's length, m, and the height above the field the tug lets
    /// the glider go at.
    line: f32,
    release_height: f32,
    /// Where the glider's program lands it, and the strip's heading there
    /// if it has one; before it is given, a place beside the field.
    spot: Option<(Vec3, Option<f32>)>,
    /// The second pilot's input, with two (`ride_tow`): they are with the
    /// craft that is not `active`.
    second: Option<Arc<InputHub>>,
}

thread_local! {
    /// Streams of craft that have left the tree, and when. Never dropped by
    /// the thread's own end: the engine may be gone by then.
    static RETIRED_STREAMS: std::mem::ManuallyDrop<std::cell::RefCell<Vec<(Instant, Gd<AudioStreamGenerator>)>>> =
        const { std::mem::ManuallyDrop::new(std::cell::RefCell::new(Vec::new())) };
}

/// Keep a stopped player's stream alive for a while. The engine's mixer
/// may hold the playback for a mix step after the player is gone, and the
/// playback points at its stream without holding it: with the stream freed
/// at once, the audio thread read freed memory and could spin for good
/// (seen as a test that never ended). Streams retired a few seconds ago
/// are let go here; the last ones when the library is unloaded
/// (`release_retired_streams`).
fn retire_stream(stream: Gd<AudioStreamGenerator>) {
    RETIRED_STREAMS.with(|retired| {
        let mut retired = retired.borrow_mut();
        let now = Instant::now();
        retired.retain(|(since, _)| now.duration_since(*since) < Duration::from_secs(5));
        retired.push((now, stream));
    });
}

/// As the library is unloaded (the scene is gone, the engine and its audio
/// are still there): the streams kept by `retire_stream` are let go, so
/// that none is left over at exit, once the mixer has certainly done with
/// them. A stopped player's playback is read for one more mix step (its
/// fade out) and not after; two steps begun since now are waited for,
/// seen by the time since the last one starting again. If they do not come
/// (no audio thread any more, or a very slow one), the streams stay as
/// they are, never freed, which was safe before and is safe now.
fn release_retired_streams() {
    if RETIRED_STREAMS.with(|retired| retired.borrow().is_empty()) {
        return;
    }
    let audio = AudioServer::singleton();
    let begun = Instant::now();
    let mut steps = 0;
    let mut since = audio.get_time_since_last_mix();
    while steps < 2 && begun.elapsed() < Duration::from_millis(400) {
        std::thread::sleep(Duration::from_millis(2));
        let now = audio.get_time_since_last_mix();
        if now < since {
            steps += 1;
        }
        since = now;
    }
    if steps >= 2 {
        RETIRED_STREAMS.with(|retired| retired.borrow_mut().clear());
    }
}

/// Prop sound: synthesised here each frame and queued on a Godot player.
struct Sound {
    synth: PropSound,
    player: Gd<AudioStreamPlayer>,
    /// The stream the player plays: kept, to be retired with care when the
    /// craft leaves the tree (`retire_stream`).
    stream: Gd<AudioStreamGenerator>,
    playback: Gd<AudioStreamGeneratorPlayback>,
    samples: Vec<(f32, f32)>,
    /// Frames the player's queue holds when empty.
    capacity: usize,
    /// Frames to keep queued. Fewer reacts sooner to the sticks; too few and
    /// the queue runs dry between frames, which is heard as crackle.
    queue: usize,
    /// Times the queue ran dry, as last counted by the player.
    skips: i32,
}

/// Sound queued at the start, s. Grows by this much each time the queue
/// runs dry, up to `SOUND_QUEUE_MAX`.
const SOUND_QUEUE_STEP: f32 = 0.02;
const SOUND_QUEUE_MAX: f32 = 0.25;

#[godot_api]
impl INode3D for Drone {
    fn init(base: Base<Node3D>) -> Self {
        Self {
            hub: Arc::new(InputHub::default()),
            runtime: None,
            last: None,
            spawn: (Vec3::ZERO, 0.0),
            params: DroneParams::default(),
            building: Some(World::default()),
            world: Arc::new(World::default()),
            sound: None,
            paused: false,
            noclip: false,
            turtle: false,
            tutor: 0,
            mode: 0,
            rates: None,
            reading_devices: false,
            direct_input: false,
            host_stick: Default::default(),
            drawn_time: 0.0,
            manual_clock: false,
            wind: Vec3::ZERO,
            battery: polot_core::BatteryMode::default(),
            log_stem: None,
            log_part: 1,
            log_about: String::new(),
            pair_log: None,
            showing: false,
            show_paused: false,
            shown_instead_of: None,
            gps: GpsMode::Ideal,
            racing_line: None,
            plan_jobs: Vec::new(),
            tow: None,
            seat_offer: Arc::new(Mutex::new(None)),
            riding: None,
            cut: false,
            rotor_health: [1.0; MAX_ROTORS],
            base,
        }
    }

    fn ready(&mut self) {
        let (p, yaw) = {
            let node = self.base();
            (node.get_global_position(), node.get_global_rotation().y)
        };
        self.spawn = (Vec3::new(p.x, p.y, p.z), yaw);
        self.world = Arc::new(self.building.take().unwrap_or_default());
        self.read_devices();
        self.start(None);
        self.sound = self.start_sound();
    }

    fn exit_tree(&mut self) {
        freeze_watch_rest();
        self.runtime = None;
        *self.seat_offer.lock().unwrap() = None;
        if let Some(mut sound) = self.sound.take() {
            sound.player.stop();
            retire_stream(sound.stream);
        }
    }

    fn process(&mut self, _delta: f64) {
        freeze_watch_beat();
        if self.showing {
            // A recorded flight: the node is where `show_moment` put it;
            // what is heard is the recorded rotors.
            if let Some(shown) = self.last {
                self.play_sound(&shown, shown.state.velocity);
            }
            return;
        }
        // The second pilot of a tow: the flight is the first pilot's node's,
        // and may have been started anew since the last frame.
        let offered = self.riding.as_ref().and_then(|offer| offer.lock().unwrap().take());
        if let Some(seat) = offered {
            seat.set_tutor(self.tutor);
            seat.set_mode(polot_core::FlightMode::from_index(self.mode));
            self.runtime = Some(seat);
        }
        let Some(runtime) = &self.runtime else { return };
        // Take the newest state at the last moment before drawing.
        let snapshot = runtime.snapshot();
        let now = Instant::now();
        let s = snapshot.state_at(now);
        self.drawn_time = snapshot.sim_time_at(now);
        self.last = Some(snapshot);
        // In a tow flight the pilot may have gone over to the other craft:
        // the node is then that one, its airframe and its sound.
        if let (Some(tow), Some(pair)) = (&mut self.tow, snapshot.pair) {
            if tow.active != pair.active {
                tow.active = pair.active;
                self.params = tow.craft[pair.active.index()].clone();
                if let Some(sound) = &mut self.sound {
                    sound.synth = PropSound::for_airframe(sound.synth.sample_rate(), &self.params);
                }
            }
        }

        let q = s.rotation;
        let transform = Transform3D::new(
            Basis::from_quaternion(Quaternion::new(q.x, q.y, q.z, q.w)),
            Vector3::new(s.position.x, s.position.y, s.position.z),
        );
        self.base_mut().set_global_transform(transform);
        self.play_sound(&snapshot, s.velocity);
    }
}

impl Drone {
    /// Top up the prop sound's queue for the craft as `snapshot` has it,
    /// moving at `velocity`.
    fn play_sound(&mut self, snapshot: &Snapshot, velocity: Vec3) {
        if let Some(sound) = &mut self.sound {
            // Top up the queue with sound for the rotor speeds of this moment.
            let available = sound.playback.get_frames_available().max(0) as usize;
            let skips = sound.playback.get_skips();
            if skips != sound.skips {
                sound.skips = skips;
                let step = sound.capacity as f32 * SOUND_QUEUE_STEP / SOUND_QUEUE_MAX;
                sound.queue = (sound.queue + step as usize).min(sound.capacity);
            }
            let queued = sound.capacity.saturating_sub(available);
            let frames = sound.queue.saturating_sub(queued).min(available);
            sound.samples.resize(frames, (0.0, 0.0));
            // Paused: the props fall silent.
            let speeds = if snapshot.paused {
                [0.0; MAX_ROTORS]
            } else {
                snapshot.state.rotor_speed
            };
            // (All there is to hear of a glider: the air over it.)
            let airspeed = if snapshot.paused { 0.0 } else { (velocity - self.wind).length() };
            sound.synth.set_airspeed(airspeed);
            sound.synth.render(&speeds, &mut sound.samples);
            let buffer: PackedVector2Array = sound
                .samples
                .iter()
                .map(|&(left, right)| Vector2::new(left, right))
                .collect();
            sound.playback.push_buffer(&buffer);
        }
    }

    /// Gates as `plan_racing_line` takes them: four vectors each.
    fn openings(openings: &PackedVector3Array) -> Vec<Opening> {
        let v = |g: Vector3| Vec3::new(g.x, g.y, g.z);
        openings
            .as_slice()
            .chunks_exact(4)
            .map(|c| Opening {
                center: v(c[0]),
                normal: v(c[1]),
                half_u: v(c[2]),
                half_v: v(c[3]),
            })
            .collect()
    }

    /// Add a player for the prop sound. None if Godot gives no audio stream.
    fn start_sound(&mut self) -> Option<Sound> {
        let rate = AudioServer::singleton().get_mix_rate();
        let mut stream = AudioStreamGenerator::new_gd();
        stream.set_mix_rate(rate);
        stream.set_buffer_length(SOUND_QUEUE_MAX);
        let mut player = AudioStreamPlayer::new_alloc();
        player.set_name("PropSound");
        player.set_stream(&stream);
        self.base_mut().add_child(&player);
        player.play();
        let playback = player
            .get_stream_playback()?
            .try_cast::<AudioStreamGeneratorPlayback>()
            .ok()?;
        let capacity = playback.get_frames_available().max(0) as usize;
        Some(Sound {
            synth: PropSound::for_airframe(rate, &self.params),
            player,
            stream,
            skips: playback.get_skips(),
            playback,
            samples: Vec::new(),
            capacity,
            queue: (rate * SOUND_QUEUE_STEP) as usize,
        })
    }
}

impl Drone {
    /// (Re)start the sim at the spawn point, flown by `fc` or the built-in controller.
    fn start(&mut self, fc: Option<Box<dyn FlightController>>) {
        if self.riding.is_some() {
            // The second pilot of a tow: the flight is the other node's.
            return;
        }
        // Stop the old loop first: an external controller must release its
        // ports before a new one can claim them.
        self.runtime = None;
        self.hub.request_reset();
        if self.tow.is_some() {
            // Two craft and a line: both on the built-in controller,
            // whatever was asked for.
            return self.start_tow();
        }
        let params = self.params.clone();
        let mut sim = match (fc, self.rates) {
            (Some(fc), _) => Sim::with_fc(params, fc),
            (None, Some(rates)) => {
                let fc = Box::new(BuiltinFc::with_rates(params.clone(), rates));
                Sim::with_fc(params, fc)
            }
            (None, None) => Sim::new(params),
        };
        sim.world = self.world.clone();
        sim.gps = Gps::new(self.gps);
        let runtime =
            Runtime::start(sim, self.hub.clone(), self.spawn.0 + self.lift(), self.spawn.1);
        self.set_up(runtime);
    }

    /// Start the tow flight of `self.tow`: the tug at the spawn point, the
    /// glider behind it on the line.
    fn start_tow(&mut self) {
        let Some(tow) = &self.tow else { return };
        let [tug, glider] = tow.craft.clone();
        let (spot, runway) = tow.spot.unwrap_or((self.default_spot(), None));
        let plan = TowPlan {
            line: tow.line,
            release_height: tow.release_height,
            spot: LandingSpot { position: spot, runway },
        };
        let mut flight = TowFlight::new(tug, glider, plan);
        flight.active = tow.active;
        flight.autonomous = tow.autonomous;
        for sim in [&mut flight.pair.tug, &mut flight.pair.glider] {
            sim.world = self.world.clone();
            sim.gps = Gps::new(self.gps);
        }
        let at = self.spawn.0 + self.lift();
        let runtime = match &tow.second {
            Some(second) => Runtime::start_pair_two(flight, self.hub.clone(), second.clone(), at, self.spawn.1),
            None => Runtime::start_pair(flight, self.hub.clone(), at, self.spawn.1),
        };
        *self.seat_offer.lock().unwrap() = runtime.second_seat();
        self.set_up(runtime);
    }

    /// Where the glider lands unless told: 150 m to the left of the field
    /// and 250 m on from the start along the take-off heading, on the
    /// ground there. (To the left: the towplane's oval is on that side
    /// too, so both stay over the same ground.)
    fn default_spot(&self) -> Vec3 {
        let turn = Quat::from_rotation_y(self.spawn.1);
        let at = self.spawn.0 + turn * Vec3::new(-150.0, 0.0, -250.0);
        let above = at + Vec3::Y * 200.0;
        let ground = self.world.clearance_below(above, 1000.0).map_or(self.spawn.0.y, |drop| above.y - drop);
        Vec3::new(at.x, ground, at.z)
    }

    /// Give a runtime just started everything set so far, and keep it.
    fn set_up(&mut self, runtime: Runtime) {
        runtime.set_paused(self.paused || self.showing);
        runtime.set_noclip(self.noclip);
        runtime.set_turtle(self.turtle);
        runtime.set_tutor(self.tutor);
        runtime.set_mode(polot_core::FlightMode::from_index(self.mode));
        runtime.set_manual_clock(self.manual_clock);
        runtime.set_wind(self.wind);
        runtime.set_battery(self.battery);
        runtime.set_motors_cut(self.cut);
        runtime.set_rotor_health(self.rotor_health);
        if let Some(path) = self.next_log_path() {
            runtime.record_about(path, &self.log_about);
        }
        // (A flight started afresh goes on in the same log of two craft.)
        if let Some((log, craft)) = &self.pair_log {
            runtime.record_pair(log.clone(), *craft);
        }
        self.runtime = Some(runtime);
    }

    /// Where the flight log goes: the part after any already written.
    fn next_log_path(&mut self) -> Option<std::path::PathBuf> {
        let stem = self.log_stem.as_ref()?;
        loop {
            let path = if self.log_part <= 1 {
                std::path::PathBuf::from(format!("{stem}.csv"))
            } else {
                std::path::PathBuf::from(format!("{stem}-{}.csv", self.log_part))
            };
            if !path.exists() {
                return Some(path);
            }
            self.log_part += 1;
        }
    }
}

/// How far over the ground the maps' spawn points are, m: where the racer's
/// centre stood when they were placed. (Every map has them there; the
/// racer itself now stands lower, on what is drawn of it.)
const SPAWN_OVER_GROUND: f32 = 0.06;

impl Drone {
    /// Spawn points are placed `SPAWN_OVER_GROUND` above the ground they
    /// stand a craft on: how much higher (or lower) the centre of this
    /// airframe has to be to stand there.
    fn lift(&self) -> Vec3 {
        // (In a tow flight it is the tug that stands at the spawn point.)
        let stands = self.tow.as_ref().map_or(&self.params, |tow| &tow.craft[Craft::Tug.index()]);
        Vec3::Y * (stands.stance() - SPAWN_OVER_GROUND)
    }

    /// Betaflight flies the small quads, with its stock tune: the racer it
    /// is made for, the 3" and the 7", and the two whoops, whose rotors turn
    /// them as hard for their inertia as the racer's do. Anything else gets the
    /// built-in controller and this to say why.
    fn betaflight_cannot_fly(&mut self) -> Option<GString> {
        if matches!(
            self.params.airframe,
            Airframe::Racer | Airframe::Whoop | Airframe::Air75 | Airframe::Kayoumini | Airframe::Three | Airframe::LongRange
        ) {
            return None;
        }
        self.start(None);
        Some(GString::from(
            "Betaflight here flies the small quads only (the 5-inch racer, the 2.5-inch, the 3-inch, the 7-inch and the whoops): pick the built-in controller, ArduPilot or PX4 for this airframe",
        ))
    }

    fn start_or_fall_back<F: FlightController + 'static>(
        &mut self,
        fc: std::io::Result<F>,
    ) -> GString {
        match fc {
            Ok(fc) => {
                self.start(Some(Box::new(fc)));
                GString::new()
            }
            Err(e) => {
                self.start(None);
                GString::from(e.to_string().as_str())
            }
        }
    }
}

#[godot_api]
impl Drone {
    /// Collision geometry. The sim runs on its own thread and cannot use
    /// Godot's physics, so everything the quad can hit has to be registered
    /// here, in world coordinates, before the node enters the scene tree.
    /// Each call returns false (and does nothing) if made too late.
    ///
    /// Infinite level ground at the given height.
    #[func]
    fn add_ground_collider(&mut self, height: f32) -> bool {
        self.building
            .as_mut()
            .map(|w| w.add_ground(height))
            .is_some()
    }

    /// A solid box of the given full size. The transform's scale is ignored.
    #[func]
    fn add_box_collider(&mut self, transform: Transform3D, size: Vector3) -> bool {
        let q = transform.basis.get_quaternion();
        let o = transform.origin;
        self.building
            .as_mut()
            .map(|w| {
                w.add_box(
                    Vec3::new(o.x, o.y, o.z),
                    Quat::from_xyzw(q.x, q.y, q.z, q.w),
                    Vec3::new(size.x, size.y, size.z),
                )
            })
            .is_some()
    }

    /// A triangle mesh: `faces` holds three vertices per triangle in the
    /// mesh's local space (what `Mesh.get_faces()` returns), placed in the
    /// world by `transform`.
    #[func]
    fn add_mesh_collider(&mut self, faces: PackedVector3Array, transform: Transform3D) -> bool {
        let vertices = faces
            .as_slice()
            .iter()
            .map(|&v| {
                let v = transform * v;
                Vec3::new(v.x, v.y, v.z)
            })
            .collect();
        self.building
            .as_mut()
            .is_some_and(|w| w.add_triangles(vertices))
    }

    /// A height map (a Terrain3D region, say): `rows` rows of `cols` world
    /// heights, row after row, columns along +x and rows along +z,
    /// `spacing` m apart, the first sample at `origin`'s x and z. NaN makes
    /// a hole. See `polot_core::World::add_heightfield`.
    #[func]
    fn add_heightfield_collider(&mut self, heights: PackedFloat32Array, cols: i64, rows: i64, spacing: f32, origin: Vector3) -> bool {
        let (Ok(cols), Ok(rows)) = (usize::try_from(cols), usize::try_from(rows)) else {
            return false;
        };
        self.building.as_mut().is_some_and(|w| {
            w.add_heightfield(heights.as_slice(), cols, rows, spacing, Vec3::new(origin.x, origin.y, origin.z))
        })
    }

    /// What an optical flow camera makes of the surfaces added from now on,
    /// 0..1: 1 textured (the default), 0.2 plain (a painted floor, a smooth
    /// wall). See `polot_core::OpticalFlow`.
    #[func]
    fn set_surface_texture(&mut self, texture: f32) -> bool {
        self.building.as_mut().map(|w| w.set_texture(texture)).is_some()
    }

    /// Water, as triangles like `add_mesh_collider`'s: not solid, but what
    /// the optical flow sensor sees (and finds next to nothing on).
    #[func]
    fn add_water_surface(&mut self, faces: PackedVector3Array, transform: Transform3D) -> bool {
        let vertices = faces
            .as_slice()
            .iter()
            .map(|&v| {
                let v = transform * v;
                Vec3::new(v.x, v.y, v.z)
            })
            .collect();
        self.building.as_mut().is_some_and(|w| w.add_water_triangles(vertices))
    }

    /// Endless still water at `height`: not solid, seen by the flow sensor.
    #[func]
    fn add_water_level(&mut self, height: f32) -> bool {
        self.building.as_mut().map(|w| w.add_water_level(height)).is_some()
    }

    /// How brightly the map is lit, 0 (dark) to 1 (daylight), for the
    /// optical flow sensor; from the time of day.
    #[func]
    fn set_light_level(&mut self, light: f32) -> bool {
        self.building.as_mut().map(|w| w.light = light.clamp(0.0, 1.0)).is_some()
    }

    /// Is a ball of `radius` at `center` clear of everything solid (added
    /// so far, before the sim starts)? For laying out race tracks.
    #[func]
    fn space_is_free(&self, center: Vector3, radius: f32) -> bool {
        let world = self.building.as_ref().unwrap_or(&self.world);
        let mut hits = Vec::new();
        world.sphere_hits(Vec3::new(center.x, center.y, center.z), radius, &mut hits);
        hits.is_empty()
    }

    /// How far each ray goes before it meets something solid (added so far,
    /// before the sim starts): from `origins[i]` along the unit vector
    /// `directions[i]`, up to `reach` (which it gives where nothing is met).
    /// Worked out on all cores. For the night lanterns' light, kept from
    /// going through walls (maps/night_pools.gd).
    #[func]
    fn ray_distances(&self, origins: PackedVector3Array, directions: PackedVector3Array, reach: f32) -> PackedFloat32Array {
        let world = self.building.as_ref().unwrap_or(&self.world);
        let rays: Vec<(Vec3, Vec3)> = origins
            .as_slice()
            .iter()
            .zip(directions.as_slice())
            .map(|(o, d)| (Vec3::new(o.x, o.y, o.z), Vec3::new(d.x, d.y, d.z).normalize_or_zero()))
            .collect();
        let mut out = vec![reach; rays.len()];
        let threads = std::thread::available_parallelism().map_or(4, |n| n.get());
        let chunk = rays.len().div_ceil(threads).max(1);
        std::thread::scope(|scope| {
            for (part, slots) in rays.chunks(chunk).zip(out.chunks_mut(chunk)) {
                scope.spawn(move || {
                    for ((origin, direction), slot) in part.iter().zip(slots) {
                        if let Some(d) = world.ray_distance(*origin, *direction, reach) {
                            *slot = d;
                        }
                    }
                });
            }
        });
        PackedFloat32Array::from(out.as_slice())
    }

    /// Start working out the fastest line through a course for the airframe
    /// being flown, among everything solid. `openings` holds four vectors
    /// per gate, in the order flown: the middle of its opening, the way it
    /// is flown through, half its width and half its height (as vectors).
    /// Takes up to `seconds`, on a thread of its own; see
    /// `racing_line_ready`. False for a plane, which it does not suit.
    #[func]
    fn plan_racing_line(&mut self, openings: PackedVector3Array, seconds: f32) -> bool {
        if self.params.is_plane() || self.params.is_heli() {
            return false;
        }
        let gates = Self::openings(&openings);
        let slot = Arc::new(Mutex::new(None));
        self.racing_line = Some(slot.clone());
        let params = self.params.clone();
        let world = self.world.clone();
        let budget = Duration::from_secs_f32(seconds.max(0.5));
        spawn_planner(move |stop| {
            let line = racing_line::plan_live(&params, &world, &gates, budget, stop);
            *slot.lock().unwrap() = Some(line);
        });
        true
    }

    /// For working out racing lines ahead of time (tools/precompute_racing_lines.gd),
    /// on a drone that never enters the tree: the line for `airframe`
    /// through `openings` (as `plan_racing_line`), keeping `margin` m more
    /// than the craft's room from everything; `routed` for a course that is a
    /// labyrinth (`racing_line::plan_routed`: no points if there is no way
    /// round it). Everything solid added so far
    /// is taken as the world, and nothing can be added after. Returns the
    /// job's number for `racing_line_job`, or -1 for an unknown airframe,
    /// a plane or a helicopter.
    #[func]
    fn plan_racing_line_for(&mut self, airframe: GString, openings: PackedVector3Array, seconds: f32, margin: f32, routed: bool) -> i64 {
        let Some(params) = Airframe::from_key(&airframe.to_string()).map(|a| a.params()) else {
            return -1;
        };
        if params.is_plane() || params.is_heli() {
            return -1;
        }
        if let Some(building) = self.building.take() {
            self.world = Arc::new(building);
        }
        let gates = Self::openings(&openings);
        let job: PlanJob = Arc::new(Mutex::new(None));
        self.plan_jobs.push(job.clone());
        let world = self.world.clone();
        let budget = Duration::from_secs_f32(seconds.max(0.5));
        spawn_planner(move |stop| {
            let began = Instant::now();
            let line = if routed {
                racing_line::plan_routed(&params, &world, &gates, budget, margin, 1.0, stop).unwrap_or_default()
            } else {
                racing_line::plan_with(&params, &world, &gates, budget, margin, stop)
            };
            *job.lock().unwrap() = Some((line, began.elapsed().as_secs_f32()));
        });
        self.plan_jobs.len() as i64 - 1
    }

    /// A job of `plan_racing_line_for`: empty while it is being worked out,
    /// then `points` (x, y, z, speed), `lap` (s), `blocked` (places not
    /// clear), `stuck` (where) and `seconds` (how long it took).
    #[func]
    fn racing_line_job(&self, job: i64) -> VarDictionary {
        let mut out = VarDictionary::new();
        let Some(slot) = usize::try_from(job).ok().and_then(|j| self.plan_jobs.get(j)) else {
            return out;
        };
        if let Some((line, seconds)) = slot.lock().unwrap().as_ref() {
            let mut points = PackedVector4Array::new();
            for (p, speed) in &line.points {
                points.push(Vector4::new(p.x, p.y, p.z, *speed));
            }
            let mut stuck = PackedVector3Array::new();
            for p in &line.stuck {
                stuck.push(Vector3::new(p.x, p.y, p.z));
            }
            out.set("points", &points.to_variant());
            out.set("lap", &line.lap.to_variant());
            out.set("blocked", &(line.blocked as i64).to_variant());
            out.set("stuck", &stuck.to_variant());
            out.set("seconds", &seconds.to_variant());
        }
        out
    }

    /// Where the closed line through `points` (x, y, z) is not clear of
    /// everything solid by the room `airframe` needs, looked at every 0.1 m
    /// (`racing_line::check`). On a drone that has entered the tree, or that
    /// was handed to `plan_racing_line_for`.
    #[func]
    fn check_racing_line(&self, airframe: GString, points: PackedVector4Array) -> PackedVector3Array {
        let mut out = PackedVector3Array::new();
        let Some(params) = Airframe::from_key(&airframe.to_string()).map(|a| a.params()) else {
            return out;
        };
        let line: Vec<Vec3> = points.as_slice().iter().map(|p| Vec3::new(p.x, p.y, p.z)).collect();
        let world = self.building.as_ref().unwrap_or(&self.world);
        for p in racing_line::check(world, &line, racing_line::clearance(&params), 0.1) {
            out.push(Vector3::new(p.x, p.y, p.z));
        }
        out
    }

    /// The room round its middle `airframe` is kept, m (`racing_line::clearance`).
    #[func]
    fn racing_line_clearance(airframe: GString) -> f32 {
        Airframe::from_key(&airframe.to_string()).map_or(0.0, |a| racing_line::clearance(&a.params()))
    }

    /// The racing line planner's version (`racing_line::VERSION`).
    #[func]
    fn racing_line_version() -> i64 {
        racing_line::VERSION as i64
    }

    /// Before the sim starts: take everything solid `other` has been given
    /// so far as this drone's own (shared, so it costs little). For laying
    /// out one map with each of its tracks in turn.
    #[func]
    fn copy_colliders_from(&mut self, other: Gd<Drone>) -> bool {
        if self.building.is_none() {
            return false;
        }
        // (Once in the tree the other's is finished, and used by its sim.)
        let world = {
            let other = other.bind();
            other.building.clone().unwrap_or_else(|| (*other.world).clone())
        };
        self.building = Some(world);
        true
    }

    /// 0: no racing line asked for, 1: being worked out, 2: ready.
    #[func]
    fn racing_line_state(&self) -> i32 {
        match &self.racing_line {
            None => 0,
            Some(slot) => {
                if slot.lock().unwrap().is_some() {
                    2
                } else {
                    1
                }
            }
        }
    }

    /// The racing line found: points along it (x, y, z) with the speed
    /// there (w, m/s). Empty until it is ready.
    #[func]
    fn get_racing_line(&self) -> PackedVector4Array {
        let mut out = PackedVector4Array::new();
        if let Some(slot) = &self.racing_line {
            if let Some(line) = slot.lock().unwrap().as_ref() {
                for (p, speed) in &line.points {
                    out.push(Vector4::new(p.x, p.y, p.z, *speed));
                }
            }
        }
        out
    }

    /// Where the racing line could not keep clear of something solid.
    #[func]
    fn get_racing_line_stuck(&self) -> PackedVector3Array {
        let mut out = PackedVector3Array::new();
        if let Some(slot) = &self.racing_line {
            if let Some(line) = slot.lock().unwrap().as_ref() {
                for p in &line.stuck {
                    out.push(Vector3::new(p.x, p.y, p.z));
                }
            }
        }
        out
    }

    /// The racing line's lap time by the model (s), and how many of its
    /// points are inside something solid (0 when it is clear), as x and y.
    #[func]
    fn get_racing_line_lap(&self) -> Vector2 {
        self.racing_line
            .as_ref()
            .and_then(|slot| {
                slot.lock()
                    .unwrap()
                    .as_ref()
                    .map(|l| Vector2::new(l.lap, l.blocked as f32))
            })
            .unwrap_or(Vector2::ZERO)
    }

    /// Before the sim starts: how far below `point` the nearest solid
    /// surface is, or -1 if there is none within `reach`.
    #[func]
    fn drop_below(&self, point: Vector3, reach: f32) -> f32 {
        self.building
            .as_ref()
            .and_then(|w| w.clearance_below(Vec3::new(point.x, point.y, point.z), reach))
            .unwrap_or(-1.0)
    }

    /// A coarser copy of a triangle soup, for colliding with scenery whose
    /// meshes are far finer than a quad can feel: corners are snapped to a
    /// grid of `cell` metres (each to the average of the corners that share
    /// its cell), and triangles that collapse or repeat are dropped.
    #[func]
    fn simplify_faces(faces: PackedVector3Array, cell: f32) -> PackedVector3Array {
        use std::collections::{HashMap, HashSet};
        let cell = cell.max(1e-3);
        let points = faces.as_slice();
        let mut ids: HashMap<(i32, i32, i32), u32> = HashMap::new();
        let mut sums: Vec<(Vector3, f32)> = Vec::new();
        let mut index = Vec::with_capacity(points.len());
        for p in points {
            let key = (
                (p.x / cell).floor() as i32,
                (p.y / cell).floor() as i32,
                (p.z / cell).floor() as i32,
            );
            let id = *ids.entry(key).or_insert_with(|| {
                sums.push((Vector3::ZERO, 0.0));
                sums.len() as u32 - 1
            });
            let sum = &mut sums[id as usize];
            sum.0 += *p;
            sum.1 += 1.0;
            index.push(id);
        }
        let mut seen: HashSet<[u32; 3]> = HashSet::new();
        let mut out = Vec::new();
        for tri in index.chunks_exact(3) {
            if tri[0] == tri[1] || tri[1] == tri[2] || tri[0] == tri[2] {
                continue;
            }
            let mut key = [tri[0], tri[1], tri[2]];
            key.sort_unstable();
            if seen.insert(key) {
                out.extend(tri.iter().map(|&i| {
                    let (sum, n) = sums[i as usize];
                    sum / n
                }));
            }
        }
        PackedVector3Array::from(out.as_slice())
    }

    /// A grey picture (one byte a pixel) as RGBA8 in one colour, the grey
    /// becoming how opaque it is: for decals that came as masks.
    #[func]
    fn mask_to_alpha(grey: PackedByteArray, color: Color) -> PackedByteArray {
        let rgb = [color.r, color.g, color.b].map(|c| (c.clamp(0.0, 1.0) * 255.0).round() as u8);
        let mut out = Vec::with_capacity(grey.len() * 4);
        for &g in grey.as_slice() {
            out.extend_from_slice(&[rgb[0], rgb[1], rgb[2], g]);
        }
        PackedByteArray::from(out.as_slice())
    }

    /// The height of the highest triangle of a soup straight above or below
    /// (x, z), or NaN if there is none: for finding ground to stand on.
    #[func]
    fn highest_at(faces: PackedVector3Array, x: f32, z: f32) -> f32 {
        let mut best = f32::NAN;
        for tri in faces.as_slice().chunks_exact(3) {
            let (a, b, c) = (tri[0], tri[1], tri[2]);
            if (a.x < x && b.x < x && c.x < x)
                || (a.x > x && b.x > x && c.x > x)
                || (a.z < z && b.z < z && c.z < z)
                || (a.z > z && b.z > z && c.z > z)
            {
                continue;
            }
            // Barycentric coordinates of (x, z) in the triangle seen from above.
            let d = (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z);
            if d.abs() < 1e-9 {
                continue;
            }
            let u = ((b.z - c.z) * (x - c.x) + (c.x - b.x) * (z - c.z)) / d;
            let v = ((c.z - a.z) * (x - c.x) + (a.x - c.x) * (z - c.z)) / d;
            let w = 1.0 - u - v;
            if u < 0.0 || v < 0.0 || w < 0.0 {
                continue;
            }
            let y = u * a.y + v * b.y + w * c.y;
            if best.is_nan() || y > best {
                best = y;
            }
        }
        best
    }

    /// Which airframe to fly: "racer", "whoop", "air75", "kayoumini", "three", "longrange", "heavy", "hexa", "x8", "x12", "plane",
    /// "wing", "glider", "tug", "aerobat" or "heli". Best
    /// called before the node enters the tree; later it restarts the flight
    /// on the built-in controller. False if there is no such airframe.
    #[func]
    fn set_airframe(&mut self, key: GString) -> bool {
        let Some(airframe) = Airframe::from_key(&key.to_string()) else {
            return false;
        };
        self.params = airframe.params();
        // One airframe: flown alone, whatever tow was set up before.
        self.tow = None;
        if self.runtime.is_some() {
            self.start(None);
        }
        if let Some(sound) = &mut self.sound {
            sound.synth = PropSound::for_airframe(sound.synth.sample_rate(), &self.params);
        }
        true
    }

    /// The battery's capacity for this airframe, mAh: `mah`, or (0) the
    /// airframe's own. Set after `set_airframe` and before flying.
    #[func]
    fn set_battery_capacity_mah(&mut self, mah: f32) {
        let own = self.params.airframe.params().capacity_ah;
        self.params.capacity_ah = if mah > 0.0 { mah / 1000.0 } else { own };
        if self.runtime.is_some() {
            self.start(None);
        }
    }

    /// The battery capacity an airframe comes with, mAh (0 for an unknown key).
    #[func]
    fn airframe_capacity_mah(key: GString) -> f32 {
        Airframe::from_key(&key.to_string()).map_or(0.0, |a| a.params().capacity_ah * 1000.0)
    }

    #[func]
    fn get_airframe(&self) -> GString {
        GString::from(self.params.airframe.key())
    }

    /// Height of the centre of mass above the ground the aircraft stands on, m.
    #[func]
    fn get_stance(&self) -> f32 {
        self.params.stance()
    }

    /// Fly with the simple built-in rate controller (the default).
    #[func]
    fn use_builtin_fc(&mut self) {
        self.start(None);
    }

    /// Fly with real Betaflight firmware loaded into this process and
    /// stepped in lockstep with the physics: the lowest-latency option.
    /// `library` is `libbetaflight_inprocess.so`, `sitl_binary` the stock SITL
    /// executable (used once, to create the initial settings) and `workdir`
    /// where the firmware keeps its saved configuration.
    /// Returns an empty string on success, otherwise why it could not start
    /// (the built-in controller then takes over).
    #[func]
    fn use_betaflight(
        &mut self,
        library: GString,
        sitl_binary: GString,
        workdir: GString,
    ) -> GString {
        if let Some(why) = self.betaflight_cannot_fly() {
            return why;
        }
        self.runtime = None;
        let fc = BetaflightInProcess::launch(BetaflightInProcessConfig {
            library: library.to_string().into(),
            sitl_binary: sitl_binary.to_string().into(),
            workdir: workdir.to_string().into(),
        });
        self.start_or_fall_back(fc)
    }

    /// Fly with real Betaflight firmware running as a separate, unmodified
    /// SITL process. One sim step (1 ms) slower to react than `use_betaflight`.
    /// Arguments and return value as there.
    #[func]
    fn use_betaflight_sitl(&mut self, sitl_binary: GString, workdir: GString) -> GString {
        if let Some(why) = self.betaflight_cannot_fly() {
            return why;
        }
        self.runtime = None;
        let fc = BetaflightSitl::launch(&BetaflightConfig {
            binary: sitl_binary.to_string().into(),
            workdir: workdir.to_string().into(),
        });
        self.start_or_fall_back(fc)
    }

    /// Whether a flight controller may be plugged in for hardware in the
    /// loop: a serial port it could be on (whether it is one, and has a
    /// hardware-in-the-loop build, is found out on starting it).
    #[func]
    fn flight_controller_port_present() -> bool {
        #[cfg(any(target_os = "linux", target_os = "macos", windows))]
        {
            !polot_runtime::betaflight_hitl::board_ports().is_empty()
        }
        #[cfg(not(any(target_os = "linux", target_os = "macos", windows)))]
        {
            false
        }
    }

    /// Fly with Betaflight on the pilot's own flight controller, plugged in
    /// by USB, in a hardware-in-the-loop build (`patches/betaflight-hitl.patch`):
    /// the sim sends it the craft's sensors and flies its motor outputs; the
    /// radio goes to the receiver on the board. Returns as `use_betaflight`
    /// does.
    #[func]
    fn use_betaflight_hitl(&mut self) -> GString {
        if let Some(why) = self.betaflight_cannot_fly() {
            return why;
        }
        self.runtime = None;
        #[cfg(any(target_os = "linux", target_os = "macos", windows))]
        {
            let fc = polot_runtime::BetaflightHitl::launch(None, Some(self.hub.clone()), self.params.rotors());
            self.start_or_fall_back(fc)
        }
        #[cfg(not(any(target_os = "linux", target_os = "macos", windows)))]
        {
            self.start(None);
            GString::from("Betaflight on a flight controller (hardware in the loop) works on Linux, macOS and Windows only")
        }
    }

    /// Fly the helicopter with real Rotorflight firmware running as a
    /// separate SITL process in lockstep with the sim. `sitl_binary` is
    /// `rotorflight_SITL.elf`, `workdir` where it keeps its `eeprom.bin`.
    /// Returns as `use_betaflight` does.
    #[func]
    fn use_rotorflight_sitl(&mut self, sitl_binary: GString, workdir: GString) -> GString {
        if !self.params.is_heli() {
            self.start(None);
            return GString::from("Rotorflight flies the helicopter only: pick the built-in controller, Betaflight, ArduPilot or PX4 for this airframe");
        }
        self.runtime = None;
        let fc = RotorflightSitl::launch(&RotorflightConfig {
            binary: sitl_binary.to_string().into(),
            workdir: workdir.to_string().into(),
            params: self.params.clone(),
        });
        self.start_or_fall_back(fc)
    }

    /// Fly with real ArduPilot firmware (ArduCopter) running as a separate
    /// SITL process. `sitl_binary` is the `arducopter` executable, `defaults`
    /// its stock parameters for a simulated quad, `workdir` where it keeps
    /// its saved parameters. Returns as `use_betaflight` does.
    #[func]
    fn use_ardupilot_sitl(&mut self, sitl_binary: GString, defaults: GString, workdir: GString) -> GString {
        self.runtime = None;
        let fc = ArduPilotSitl::launch(&ArduPilotConfig {
            binary: sitl_binary.to_string().into(),
            defaults: defaults.to_string().into(),
            workdir: workdir.to_string().into(),
            params: self.params.clone(),
        });
        self.start_or_fall_back(fc)
    }

    /// Fly with real PX4 firmware running as a separate SITL process.
    /// `build` is PX4's SITL build directory, `workdir` where it keeps its
    /// saved parameters and logs. Returns as `use_betaflight` does.
    #[func]
    fn use_px4_sitl(&mut self, build: GString, workdir: GString) -> GString {
        self.use_px4_sitl_setup(build, workdir, "fpv".into())
    }

    /// As `use_px4_sitl`, with PX4 set up one of two ways: `setup` is
    /// "fpv" (acro from the sticks, as `use_px4_sitl`) or "autonomy" (stock
    /// modes and failsafes, for offboard programs and missions).
    #[func]
    fn use_px4_sitl_setup(&mut self, build: GString, workdir: GString, setup: GString) -> GString {
        let Some(setup) = Px4Setup::from_key(&setup.to_string()) else {
            return GString::from(format!("no PX4 setup \"{setup}\": fpv or autonomy").as_str());
        };
        self.runtime = None;
        let fc = Px4Sitl::launch(&Px4Config {
            build: build.to_string().into(),
            workdir: workdir.to_string().into(),
            params: self.params.clone(),
            setup,
        });
        self.start_or_fall_back(fc)
    }

    /// Script-side input, for keyboards. Throttle is 0..1; roll, pitch and
    /// yaw are -1..1 (right / nose-down / right positive). Ignored by nothing:
    /// don't call it while `has_stick_device()` is true or the two will fight.
    #[func]
    fn set_sticks(&self, throttle: f32, roll: f32, pitch: f32, yaw: f32) {
        self.hub.set_sticks(throttle, roll, pitch, yaw);
    }

    /// Send a plane standing on the ground into the air as a catapult
    /// would: for where there is no room to take off. Nothing happens to a
    /// multirotor or in flight.
    #[func]
    fn launch(&self) {
        self.hub.request_launch();
    }

    /// Whether the airframe flies on a wing.
    #[func]
    fn is_plane(&self) -> bool {
        self.params.is_plane()
    }

    /// Whether the airframe is a helicopter. Its surfaces (`get_surfaces`)
    /// are then the three swashplate servos and the tail pitch servo.
    #[func]
    fn is_heli(&self) -> bool {
        self.params.is_heli()
    }

    /// Whether the airframe is a plane with no motor: its throttle stick
    /// works its airbrakes (at the bottom they are right out).
    #[func]
    fn is_glider(&self) -> bool {
        self.params.is_glider()
    }

    /// A plane's parts, for drawing it to its own measures (all in the
    /// node's frame, m and rad):
    /// - `panels`: one dictionary for each piece of wing, tail and fuselage
    ///   side: `at` (its quarter-chord point), `normal`, `span` (its width),
    ///   `chord`, `incidence`, `aspect` (the aspect ratio of the whole
    ///   surface it is a piece of: the pieces of one surface have the
    ///   same), `mix` (what moves its control surface: a
    ///   Vector2 of channel and the change in angle of attack full
    ///   deflection is worth, for each channel it answers; empty if it has
    ///   none), `throw` (the most the channels together are worth) and
    ///   `airbrake` (its channel, or -1);
    /// - `contacts`: the points it touches the world with, the first
    ///   `wheels` of them wheels, each a sphere of `radius`;
    /// - `span`: from tip to tip; `tow_hook`: where a tow line goes
    ///   (absent if nowhere).
    /// Empty for what is not a plane.
    #[func]
    fn get_plane_shape(&self) -> VarDictionary {
        let mut shape = VarDictionary::new();
        if !self.params.is_plane() {
            return shape;
        }
        let v = |p: Vec3| Vector3::new(p.x, p.y, p.z);
        let mut panels = VarArray::new();
        let mut span = 0.0f32;
        for panel in &self.params.panels {
            let mut d = VarDictionary::new();
            let mix: PackedVector2Array = panel.control.channels().map(|(channel, worth)| Vector2::new(channel as f32, worth)).collect();
            d.set("at", v(panel.position));
            d.set("normal", v(panel.normal));
            d.set("span", panel.span);
            d.set("chord", panel.area / panel.span);
            d.set("incidence", panel.incidence);
            d.set("aspect", panel.aspect);
            d.set("mix", &mix.to_variant());
            d.set("throw", panel.control.throw);
            d.set("airbrake", panel.airbrake.map_or(-1, |a| a.channel as i64));
            panels.push(&d.to_variant());
            if panel.normal.y > 0.7 {
                span = span.max(2.0 * (panel.position.x.abs() + 0.5 * panel.span));
            }
        }
        let contacts: PackedVector3Array = self.params.contact_points.iter().map(|&p| v(p)).collect();
        shape.set("panels", &panels.to_variant());
        shape.set("contacts", &contacts.to_variant());
        shape.set("wheels", self.params.wheels as i64);
        // How far the nose wheel turns with the rudder at its full throw,
        // rad (0: it does not): the drawn one turns as far.
        shape.set("nose_wheel_steering", self.params.nose_wheel_steering);
        shape.set("radius", self.params.collision_radius);
        shape.set("span", span);
        if let Some(hook) = self.params.tow_hook {
            shape.set("tow_hook", v(hook));
        }
        shape
    }

    /// Where a tow line is made fast on this airframe, in the node's
    /// frame, m; `Vector3.INF` if it has no place for one.
    #[func]
    fn get_tow_hook(&self) -> Vector3 {
        self.params.tow_hook.map_or(Vector3::INF, |h| Vector3::new(h.x, h.y, h.z))
    }

    /// Fly a tow: the airframe `tug` ("tug", or a multirotor with a hook:
    /// "heavy", "hexa", "x8", "x12"; the 7 inch "longrange" has one too but
    /// is too light to get the glider off the ground) pulls the airframe
    /// `glider` up on a line of `line` m (0: the usual 20 m) and lets it
    /// go `release_height` m above the field. The tug stands where the
    /// node is, the glider behind it. `fly` says who the pilot is: "tug"
    /// or "glider" (they fly that one, its program flies the other, and
    /// `switch_craft` changes over), or "watch" (both fly by their
    /// programs; the pilot starts with the tug and looks on).
    ///
    /// Call it before the node enters the tree, in place of
    /// `set_airframe`; later it restarts the flight. Both craft fly on
    /// the built-in controller: asking for a firmware (`use_betaflight`
    /// and the rest) restarts the tow on the built-in one all the same.
    /// False, and nothing changed, if either airframe is unknown or has
    /// no tow hook, or the towed one is no plane.
    #[func]
    fn set_tow(&mut self, tug: GString, glider: GString, line: f32, release_height: f32, fly: GString) -> bool {
        let (Some(tug), Some(glider)) = (Airframe::from_key(&tug.to_string()), Airframe::from_key(&glider.to_string())) else {
            return false;
        };
        let craft = [tug.params(), glider.params()];
        if craft.iter().any(|p| p.tow_hook.is_none() || p.is_heli()) || !craft[1].is_plane() {
            return false;
        }
        let fly = fly.to_string();
        let active = if fly == "glider" { Craft::Glider } else { Craft::Tug };
        self.params = craft[active.index()].clone();
        self.tow = Some(TowSetup {
            craft,
            active,
            autonomous: [fly == "watch"; 2],
            line: if line > 0.0 { line } else { TowFlight::LINE },
            release_height,
            spot: None,
            second: None,
        });
        if self.runtime.is_some() {
            self.start(None);
        }
        if let Some(sound) = &mut self.sound {
            sound.synth = PropSound::for_airframe(sound.synth.sample_rate(), &self.params);
        }
        true
    }

    /// Be the second pilot of the tow `first` flies (`set_tow` on it,
    /// with "tug" or "glider"): this node is then the other craft of that
    /// flight, flown from this node's own input (its device, map and
    /// `set_sticks`), with its own arm switch, flight mode and tutor. The
    /// two craft and the line stay in the one flight `first` runs, which
    /// is started anew with both pilots aboard; this node runs none.
    ///
    /// Everything this node reports is of its craft, `get_tow` as its
    /// pilot has it (`active` is theirs). `release_tow`,
    /// `set_tow_autonomous`, `reset` and `set_paused` act on the flight;
    /// `switch_craft` does nothing for either pilot. Wind, battery, GPS,
    /// noclip and the flight log are the first node's to set.
    ///
    /// Call it before the node enters the tree, in place of
    /// `set_airframe`. False, and nothing changed, if `first` flies no tow
    /// or has a second pilot already.
    #[func]
    fn ride_tow(&mut self, mut first: Gd<Drone>) -> bool {
        let mut first = first.bind_mut();
        let Some(theirs) = &mut first.tow else { return false };
        if theirs.second.is_some() {
            return false;
        }
        theirs.second = Some(self.hub.clone());
        let active = theirs.active.other();
        self.tow = Some(TowSetup {
            craft: theirs.craft.clone(),
            active,
            autonomous: theirs.autonomous,
            line: theirs.line,
            release_height: theirs.release_height,
            spot: theirs.spot,
            second: None,
        });
        self.params = theirs.craft[active.index()].clone();
        self.runtime = None;
        self.riding = Some(first.seat_offer.clone());
        if first.runtime.is_some() {
            first.start(None);
        }
        if let Some(sound) = &mut self.sound {
            sound.synth = PropSound::for_airframe(sound.synth.sample_rate(), &self.params);
        }
        true
    }

    /// Whether this node is the second pilot of another's tow (`ride_tow`).
    #[func]
    fn is_riding_tow(&self) -> bool {
        self.riding.is_some()
    }

    /// Whether a tow is being flown (`set_tow`).
    #[func]
    fn is_towing(&self) -> bool {
        self.tow.is_some()
    }

    /// Where the glider's program is to land it, on the ground, and the
    /// heading of the strip there (radians about +Y) if it can only be
    /// landed on along one line, else NAN: it then lands into the wind.
    /// Restarts a tow already begun.
    #[func]
    fn set_tow_spot(&mut self, position: Vector3, runway_yaw: f32) {
        let Some(tow) = &mut self.tow else { return };
        tow.spot = Some((Vec3::new(position.x, position.y, position.z), runway_yaw.is_finite().then_some(runway_yaw)));
        if self.runtime.is_some() {
            self.start(None);
        }
    }

    /// In a tow: the pilot goes over to the other craft. The node, its
    /// airframe and everything it reports are then that craft's; the one
    /// left is flown on by its program from what it was doing.
    #[func]
    fn switch_craft(&self) {
        if let Some(runtime) = &self.runtime {
            runtime.switch_craft();
        }
    }

    /// In a tow: let the line go.
    #[func]
    fn release_tow(&self) {
        if let Some(runtime) = &self.runtime {
            runtime.release_tow();
        }
    }

    /// In a tow: whether `craft` ("tug" or "glider") flies by its program
    /// even while the pilot is with it.
    #[func]
    fn set_tow_autonomous(&mut self, craft: GString, on: bool) {
        let which = if craft.to_string() == "glider" { Craft::Glider } else { Craft::Tug };
        if let Some(tow) = &mut self.tow {
            tow.autonomous[which.index()] = on;
        }
        if let Some(runtime) = &self.runtime {
            runtime.set_autonomous(which, on);
        }
    }

    /// The tow as it is now, or empty when none is flown:
    /// - `active`: the craft the pilot is with, "tug" or "glider"; `tug`
    ///   and `glider`: their airframes;
    /// - `line`: "attached", "released" or "broken"; `tension` and
    ///   `weak_link`: the pull in it and the load it parts at, N; `length`, m;
    /// - `hooks`: its two ends, the tug's first, world frame;
    /// - `tug_phase`, `glider_phase`: what each is doing, in a few words
    ///   ("pilot" for the one the pilot flies);
    /// - `tug_autonomous`, `glider_autonomous`: flown by its program
    ///   whoever is with it; `two_pilots`: one with each craft (`ride_tow`);
    /// - `companion`: where the other craft is (a Transform3D), with
    ///   `companion_rotor_speeds` (rad/s), `companion_surfaces` (as
    ///   `get_surfaces`) and `companion_on_ground`;
    /// - `spot`: where the glider's program lands it; `release_height`, m;
    /// - `blocked`: why the tug's program will not set off (something
    ///   stands in the tug's pattern or round the glider's spot), or empty.
    #[func]
    fn get_tow(&self) -> VarDictionary {
        let mut d = VarDictionary::new();
        let (Some(tow), Some(snapshot)) = (&self.tow, &self.last) else { return d };
        let Some(pair) = snapshot.pair else { return d };
        let v = |p: Vec3| Vector3::new(p.x, p.y, p.z);
        let name = |craft: Craft| if craft == Craft::Tug { "tug" } else { "glider" };
        d.set("active", name(pair.active));
        d.set("tug", tow.craft[0].airframe.key());
        d.set("glider", tow.craft[1].airframe.key());
        d.set("line", match pair.line {
            polot_core::tow::Line::Attached => "attached",
            polot_core::tow::Line::Released => "released",
            polot_core::tow::Line::Broken => "broken",
        });
        d.set("tension", pair.tension);
        d.set("weak_link", pair.weak_link);
        d.set("length", pair.line_length);
        let hooks: PackedVector3Array = [v(pair.hooks.0), v(pair.hooks.1)].into_iter().collect();
        d.set("hooks", &hooks.to_variant());
        d.set("tug_phase", pair.phases[0]);
        d.set("glider_phase", pair.phases[1]);
        d.set("tug_autonomous", pair.autonomous[0]);
        d.set("glider_autonomous", pair.autonomous[1]);
        d.set("two_pilots", pair.two_pilots);
        let other = snapshot.companion_at(Instant::now()).unwrap_or(pair.companion);
        let q = other.rotation;
        d.set("companion", Transform3D::new(Basis::from_quaternion(Quaternion::new(q.x, q.y, q.z, q.w)), v(other.position)));
        let rotors = tow.craft[pair.active.other().index()].rotors();
        d.set("companion_rotor_speeds", &PackedFloat32Array::from(&pair.companion.rotor_speed[..rotors]).to_variant());
        d.set("companion_surfaces", &PackedFloat32Array::from(&pair.companion_surfaces[..]).to_variant());
        d.set("companion_on_ground", pair.companion_on_ground);
        d.set("spot", v(pair.spot));
        d.set("release_height", tow.release_height);
        d.set("blocked", pair.blocked);
        d
    }

    /// Where the control surfaces are, each -1..1: aileron (positive rolls
    /// right), elevator (positive raises the nose), rudder (positive swings
    /// the nose right), and the airbrakes (0 in, 1 right out).
    #[func]
    fn get_surfaces(&self) -> PackedFloat32Array {
        let s = self.last.map_or([0.0; 4], |s| s.surface_commands);
        PackedFloat32Array::from(&s[..])
    }

    /// Flip the arm switch. The quad arms once throttle is below 10 %.
    #[func]
    fn toggle_arm(&self) {
        self.hub.toggle_arm_switch();
    }

    /// Flip a helicopter's throttle hold: the motor stopped, the craft
    /// still armed and its controls working (for autorotation).
    #[func]
    fn toggle_throttle_hold(&self) {
        self.hub.toggle_throttle_hold();
    }

    /// Whether the throttle hold is on.
    #[func]
    fn get_throttle_hold(&self) -> bool {
        self.hub.latest().0.throttle_hold
    }

    /// Disarm and return to where the node was when the scene started.
    #[func]
    fn reset(&self) {
        self.hub.request_reset();
    }

    /// Disarm and respawn at `position` facing `yaw` (radians about +Y),
    /// which also becomes where `reset` returns to.
    #[func]
    fn respawn_at(&mut self, position: Vector3, yaw: f32) {
        self.spawn = (Vec3::new(position.x, position.y, position.z), yaw);
        self.hub.request_reset_at(self.spawn.0 + self.lift(), yaw);
    }

    /// Freeze the flight where it is, or let it carry on. A reset or a
    /// change of flight controller while paused still happens.
    #[func]
    fn set_paused(&mut self, paused: bool) {
        self.paused = paused;
        if let Some(runtime) = &self.runtime {
            runtime.set_paused(paused || self.showing);
        }
    }

    /// Take the sim off the clock (or put it back): it then stands still
    /// until `advance` is called. For rendering a film frame by frame.
    #[func]
    fn set_manual_clock(&mut self, on: bool) {
        self.manual_clock = on;
        if let Some(runtime) = &self.runtime {
            runtime.set_manual_clock(on);
        }
    }

    /// Off the clock: fly on by `seconds`, and come back when that is done.
    #[func]
    fn advance(&self, seconds: f32) {
        if let Some(runtime) = &self.runtime {
            runtime.advance((seconds * 1000.0).round().max(0.0) as u32);
        }
    }

    /// Cut the motors, or give them back: while cut the flight controller
    /// is shown a disarmed craft and the motors get nothing, whatever the
    /// pilot's arm switch says (which stays theirs). For a race's
    /// countdown and a craft shot down. A reset does not give them back.
    #[func]
    fn set_motors_cut(&mut self, on: bool) {
        self.cut = on;
        if let Some(runtime) = &self.runtime {
            runtime.set_motors_cut(on);
        }
    }

    #[func]
    fn is_motors_cut(&self) -> bool {
        self.cut
    }

    /// The share of its thrust each rotor makes from now on, 0..1, in the
    /// order of `get_rotor_layout` (rotors not given are whole): a damaged
    /// rotor makes less at the speed it turns, and the flight controller
    /// is not told. A reset does not mend them: an empty array does.
    #[func]
    fn set_rotor_health(&mut self, health: PackedFloat32Array) {
        let mut all = [1.0; MAX_ROTORS];
        for (slot, share) in all.iter_mut().zip(health.as_slice()) {
            *slot = share.clamp(0.0, 1.0);
        }
        self.rotor_health = all;
        if let Some(runtime) = &self.runtime {
            runtime.set_rotor_health(all);
        }
    }

    #[func]
    fn get_rotor_health(&self) -> PackedFloat32Array {
        self.rotor_health[..self.params.rotors()].iter().copied().collect()
    }

    /// The hardest blow the craft has taken since this was last asked: the
    /// speed at which a part of it met what it hit, along the normal
    /// there, m/s; 0 if it hit nothing. Asking starts the count afresh.
    #[func]
    fn take_hardest_hit(&self) -> f32 {
        self.runtime.as_ref().map_or(0.0, |runtime| runtime.take_hardest_hit())
    }

    /// The airframe's mass, kg.
    #[func]
    fn get_mass(&self) -> f32 {
        self.params.mass
    }

    /// How far the craft reaches from its centre, m: to the tip of its
    /// farthest propeller or the farthest point it can touch the ground with.
    #[func]
    fn get_reach(&self) -> f32 {
        let p = &self.params;
        let rotors = p.motors.iter().map(|m| m.position.length() + p.prop_radius);
        let points = p.contact_points.iter().map(|c| c.length() + p.collision_radius);
        rotors.chain(points).fold(0.0, f32::max)
    }

    /// What a video link with `margin_db` over its sensitivity carries
    /// (`polot_core::video_link::grade`): `tier` (0 the highest bitrate),
    /// `bitrate_kbps`, `loss` (the chance a packet is lost), `latency_ms`.
    #[func]
    fn video_grade(margin_db: f32) -> VarDictionary {
        let grade = polot_core::video_link::grade(margin_db);
        let mut out = VarDictionary::new();
        out.set("tier", &(grade.tier as i64).to_variant());
        out.set("bitrate_kbps", &(polot_core::video_link::BITRATES_KBPS[grade.tier] as i64).to_variant());
        out.set("loss", &grade.loss.to_variant());
        out.set("latency_ms", &grade.latency_ms.to_variant());
        out
    }

    /// Fly through everything, the ground included, or make it all solid
    /// again.
    #[func]
    fn set_noclip(&mut self, on: bool) {
        self.noclip = on;
        if let Some(runtime) = &self.runtime {
            runtime.set_noclip(on);
        }
    }

    #[func]
    fn is_noclip(&self) -> bool {
        self.noclip
    }

    /// Turtle mode: while armed, the roll and pitch stick turns the motors
    /// on that side backwards to flip a multirotor off its back. The flight
    /// controller is left out of it, whichever one is flying.
    #[func]
    fn set_turtle(&mut self, on: bool) {
        self.turtle = on;
        if let Some(runtime) = &self.runtime {
            runtime.set_turtle(on);
        }
    }

    #[func]
    fn is_turtle(&self) -> bool {
        self.turtle
    }

    /// Help for a learner, as a sum of: 1 self-levelling (built-in
    /// controller only), 2 roll stick held at centre, 4 pitch stick held,
    /// 8 yaw stick held, 16 height held (the throttle stick sets a rate of
    /// climb and its middle hovers). 0 is none.
    #[func]
    fn set_tutor(&mut self, bits: i32) {
        self.tutor = bits.clamp(0, 31) as u8;
        if let Some(runtime) = &self.runtime {
            runtime.set_tutor(self.tutor);
        }
    }

    /// The stick curves of the built-in controller, as the 5-inch racer
    /// flies them: for roll, pitch and yaw in turn the rate of turn per unit
    /// of stick round its centre (deg/s), the rate at full stick (deg/s) and
    /// the expo (0 a straight line, 1 a very soft centre). Nine numbers;
    /// anything else goes back to the controller's own. Takes effect when
    /// the built-in controller next starts: call it before the drone enters
    /// the tree.
    #[func]
    fn set_rates(&mut self, values: PackedFloat32Array) {
        let v = values.as_slice();
        if v.len() != 9 {
            self.rates = None;
            return;
        }
        let axis = |k: usize| AxisRate {
            center: v[k].clamp(10.0, 2000.0),
            max: v[k + 1].clamp(10.0, 2000.0),
            expo: v[k + 2].clamp(0.0, 1.0),
        };
        self.rates = Some(Rates { roll: axis(0), pitch: axis(3), yaw: axis(6) });
    }

    /// Which GPS a flight controller that navigates by it (PX4, ArduPilot)
    /// gets: "ideal" (the truth, the default) or "realistic" (a u-blox
    /// class receiver that wanders by a metre or two and loses its fix
    /// under cover, see `polot_core::gps`). False if there is no such kind.
    /// Before the drone enters the tree, or in flight (F7): the flight
    /// controller goes on with the other kind, see `Gps::set_mode`.
    #[func]
    fn set_gps(&mut self, kind: GString) -> bool {
        match GpsMode::from_name(&kind.to_string()) {
            Some(mode) => {
                self.gps = mode;
                if let Some(runtime) = &self.runtime {
                    runtime.set_gps(mode);
                }
                true
            }
            None => false,
        }
    }

    /// What the GPS last reported: (fix: 0 none, 2 2D, 3 3D; satellites;
    /// accuracy across and up, m). The ideal one's is always a 3D fix.
    #[func]
    fn get_gps(&self) -> Vector4 {
        self.last.map_or(Vector4::ZERO, |s| {
            let g = s.gps;
            Vector4::new(g.fix.number() as f32, g.satellites as f32, g.eph, g.epv)
        })
    }

    #[func]
    fn is_gps_realistic(&self) -> bool {
        self.gps == GpsMode::Realistic
    }

    #[func]
    fn get_tutor(&self) -> i32 {
        self.tutor as i32
    }

    /// How the sticks are taken: 0 acro, 1 view only (the sticks are not
    /// passed on: a firmware gets them centred and flies as a ground
    /// station tells it, the built-in controller hovers), 2 angle, 3 horizon.
    /// PX4 and ArduPilot have no horizon mode and fly their angle mode for it.
    #[func]
    fn set_flight_mode(&mut self, mode: i32) {
        self.mode = mode.clamp(0, 3) as u8;
        if let Some(runtime) = &self.runtime {
            runtime.set_mode(polot_core::FlightMode::from_index(self.mode));
        }
    }

    #[func]
    fn get_flight_mode(&self) -> i32 {
        self.mode as i32
    }

    /// Throttle stick position (0..1) at which the built-in controller
    /// hovers this airframe.
    #[func]
    fn get_hover_throttle(&self) -> f32 {
        self.params.hover_throttle()
    }

    /// Throttle stick position (0..1) at which the built-in controller asks
    /// for `level` times the thrust of the hover: its stick is the motors'
    /// signal, which goes with the square root of the thrust.
    #[func]
    fn get_throttle_for_thrust(&self, level: f32) -> f32 {
        self.params.throttle_for_thrust(level)
    }

    /// The share of all its thrust a multirotor hovers on, 0..1 (the
    /// helicopter: where its collective stick hovers).
    #[func]
    fn get_hover_thrust(&self) -> f32 {
        if self.params.is_heli() {
            return self.params.hover_throttle();
        }
        let lift: f32 = self.params.motors.iter().map(|m| m.efficiency * self.params.static_thrust(1.0)).sum();
        (self.params.mass * self.params.gravity / lift).clamp(0.0, 1.0)
    }

    /// How the battery behaves: "infinite" (never sags or runs down),
    /// "sagging" (sags under load, never runs down) or "emptying" (a real
    /// pack; anything else).
    #[func]
    fn set_battery_mode(&mut self, mode: GString) {
        self.battery = match mode.to_string().as_str() {
            "infinite" => polot_core::BatteryMode::Infinite,
            "sagging" => polot_core::BatteryMode::Sagging,
            _ => polot_core::BatteryMode::Emptying,
        };
        if let Some(runtime) = &self.runtime {
            runtime.set_battery(self.battery);
        }
    }

    /// Write the flights down (`polot_runtime::flight_log`): to `stem`
    /// + ".csv", from the first arming; a flight started afresh after that
    /// (another flight controller) goes on in `stem` + "-2.csv" and so on.
    #[func]
    fn start_flight_log(&mut self, stem: GString) {
        self.log_stem = Some(stem.to_string());
        self.log_part = 1;
        if let Some(path) = self.next_log_path() {
            if let Some(runtime) = &self.runtime {
                runtime.record_about(path, &self.log_about);
            }
        }
    }

    /// What the log's first line says of the flight, for showing it again:
    /// `key=value` pairs, "; " between them (the map, the craft, the time
    /// of day, the wind, the track). Before `start_flight_log`.
    #[func]
    fn set_flight_log_about(&mut self, about: GString) {
        self.log_about = about.to_string();
    }

    /// A note in the flight log at this moment, on a line of its own; its
    /// first word says what kind it is ("race": where the race stands).
    #[func]
    fn note_in_flight_log(&self, text: GString) {
        if let Some(runtime) = &self.runtime {
            runtime.note(&text.to_string());
        }
    }

    /// Have the flight log on the disk as far as the flight has come, to
    /// be read while it goes on.
    #[func]
    fn flush_flight_log(&self) {
        if let Some(runtime) = &self.runtime {
            runtime.flush_recording();
        }
    }

    /// Write this flight down as craft `craft` (0 or 1) of the two in
    /// `writer`'s log (`PairLogWriter`), in place of a flight log of its
    /// own. A tow (`set_tow`) is both craft, the tug 0 and the glider 1,
    /// and its line and programs are noted with it; the second pilot of a
    /// tow (`ride_tow`) is written by the first's node, and only marks
    /// moments (`mark_moment`).
    #[func]
    fn record_pair(&mut self, writer: Gd<PairLogWriter>, craft: i64) {
        let log = writer.bind().log.clone();
        if self.riding.is_some() {
            return;
        }
        if let Some(runtime) = &self.runtime {
            runtime.record_pair(log.clone(), craft.clamp(0, 1) as usize);
        }
        self.pair_log = Some((log, craft.clamp(0, 1) as usize));
    }

    /// Write no more into the log of two craft.
    #[func]
    fn stop_pair_log(&mut self) {
        self.pair_log = None;
        if let Some(runtime) = &self.runtime {
            runtime.stop_pair();
        }
    }

    /// While a recording is shown: be the airframe `airframe` (its sound,
    /// its measures, whether it is a plane), which the craft shown is,
    /// whatever this node flies. `show_recording(false)` makes it what it
    /// was. False if nothing is shown or there is no such airframe.
    #[func]
    fn show_as(&mut self, airframe: GString) -> bool {
        let Some(shown) = Airframe::from_key(&airframe.to_string()).filter(|_| self.showing) else { return false };
        let before = std::mem::replace(&mut self.params, shown.params());
        self.shown_instead_of.get_or_insert(before);
        if let Some(sound) = &mut self.sound {
            sound.synth = PropSound::for_airframe(sound.synth.sample_rate(), &self.params);
        }
        true
    }

    /// Show a recorded flight in place of the one flown (or stop): the sim
    /// stands still meanwhile, as paused, and the node, its rotors, sticks,
    /// battery and sound are what `show_moment` last gave. Stopped, the
    /// flight is where it was, paused or not as it was.
    #[func]
    fn show_recording(&mut self, on: bool) {
        self.showing = on;
        self.show_paused = false;
        if let (false, Some(before)) = (on, self.shown_instead_of.take()) {
            self.params = before;
            if let Some(sound) = &mut self.sound {
                sound.synth = PropSound::for_airframe(sound.synth.sample_rate(), &self.params);
            }
        }
        if let Some(runtime) = &self.runtime {
            runtime.set_paused(on || self.paused);
            if !on {
                self.last = Some(runtime.snapshot());
            }
        }
    }

    #[func]
    fn is_showing(&self) -> bool {
        self.showing
    }

    /// The craft as `recording` has it at `time` on its clock (s), drawn
    /// at once. `paused`: the showing stands still (the props fall silent).
    #[func]
    fn show_moment(&mut self, recording: Gd<FlightRecording>, time: f64, paused: bool) {
        if !self.showing {
            return;
        }
        let Some(sample) = recording.bind().recording.at(time) else { return };
        self.show_paused = paused;
        self.drawn_time = sample.time;
        // (The rangefinder's reading is not in the log: the height stands
        // in for it within its reach.)
        let range = if sample.on_ground {
            polot_core::Range::TooNear
        } else if sample.height < 40.0 {
            polot_core::Range::Measured(sample.height)
        } else {
            polot_core::Range::TooFar
        };
        self.last = Some(Snapshot {
            state: sample.state,
            motor_commands: sample.motors,
            surface_commands: sample.surfaces,
            on_ground: sample.on_ground,
            height: sample.height,
            range,
            flow: None,
            armed: sample.armed,
            paused,
            manual: true,
            input: sample.input,
            sim_time: sample.time,
            // (The flight under it has not been reset by this.)
            resets: self.last.map_or(0, |s| s.resets),
            valid_at: Instant::now(),
            stats: Default::default(),
            gps: Default::default(),
            pair: None,
        });
        let (q, p) = (sample.state.rotation, sample.state.position);
        let transform = Transform3D::new(Basis::from_quaternion(Quaternion::new(q.x, q.y, q.z, q.w)), Vector3::new(p.x, p.y, p.z));
        self.base_mut().set_global_transform(transform);
    }

    /// How many times a reset has been asked for so far, by a key, a
    /// button or a switch, whether or not the sim has done it yet.
    #[func]
    fn get_reset_requests(&self) -> i64 {
        self.hub.resets() as i64
    }

    /// Stop writing the flights down, and close the file.
    #[func]
    fn stop_flight_log(&mut self) {
        self.log_stem = None;
        if let Some(runtime) = &self.runtime {
            runtime.stop_recording();
        }
    }

    /// The file the flight is being written to ("" if none); it exists
    /// once the craft has armed.
    #[func]
    fn get_flight_log_path(&self) -> GString {
        self.runtime
            .as_ref()
            .and_then(|r| r.recording())
            .map(|p| GString::from(p.to_string_lossy().as_ref()))
            .unwrap_or_default()
    }

    /// How many flight logs there are in the folder `dir` and how many
    /// bytes they take: (logs, bytes).
    #[func]
    fn flight_logs_in(dir: GString) -> Vector2i {
        let (logs, bytes) = polot_runtime::flight_log::logs_in(std::path::Path::new(&dir.to_string()));
        Vector2i::new(logs.min(i32::MAX as usize) as i32, (bytes / 1_000_000).min(i32::MAX as u64) as i32)
    }

    /// Delete the oldest flight logs in `dir` beyond the newest `flights`
    /// (0: any number) and `megabytes` (0: any size), whichever is reached
    /// first; never one with a mark in it, nor a file that is not a flight
    /// log (`polot_runtime::flight_log::tidy`). On a thread of its own.
    #[func]
    fn tidy_flight_logs(dir: GString, flights: i64, megabytes: i64) {
        if flights <= 0 && megabytes <= 0 {
            return;
        }
        let keeping = polot_runtime::flight_log::Keeping {
            flights: flights.max(0) as usize,
            bytes: megabytes.max(0) as u64 * 1_000_000,
        };
        polot_runtime::flight_log::tidy_in_background(dir.to_string().into(), keeping);
    }

    /// Mark this moment in the flight log: the mark's number, from 1, or 0
    /// if the flight is not being written.
    #[func]
    fn mark_moment(&self) -> i64 {
        self.runtime.as_ref().map_or(0, |r| r.mark() as i64)
    }

    /// Steady wind: the velocity of the air in world coordinates, m/s.
    #[func]
    fn set_wind(&mut self, wind: Vector3) {
        self.wind = Vec3::new(wind.x, wind.y, wind.z);
        if let Some(runtime) = &self.runtime {
            runtime.set_wind(self.wind);
        }
    }

    #[func]
    fn get_wind(&self) -> Vector3 {
        Vector3::new(self.wind.x, self.wind.y, self.wind.z)
    }

    #[func]
    fn is_paused(&self) -> bool {
        if self.showing {
            self.show_paused
        } else {
            self.paused
        }
    }

    /// Speed of each rotor, rad/s, in the order of `get_rotor_layout` (a
    /// quad's is Betaflight's: RR, FR, RL, FL).
    #[func]
    fn get_rotor_speeds(&self) -> PackedFloat32Array {
        let w = self.last.map_or([0.0; MAX_ROTORS], |s| s.state.rotor_speed);
        PackedFloat32Array::from(&w[..self.params.rotors()])
    }

    /// Where the rotors are, for drawing the aircraft: per rotor
    /// the hub position relative to the node in x, y, z and, in w, which
    /// way the prop turns: +1 clockwise seen from above, -1 the other way.
    #[func]
    fn get_rotor_layout(&self) -> PackedVector4Array {
        self.params
            .motors
            .iter()
            .map(|m| Vector4::new(m.position.x, m.position.y, m.position.z, m.reaction))
            .collect()
    }

    /// Prop radius, m.
    #[func]
    fn get_prop_radius(&self) -> f32 {
        self.params.prop_radius
    }

    /// Loudness of the prop sound: 1 is the default, 0 is silent.
    #[func]
    fn set_sound_volume(&mut self, volume: f32) {
        if let Some(sound) = &mut self.sound {
            sound.player.set_volume_linear(volume.max(0.0));
        }
    }

    /// How much prop sound is kept queued ahead of the speakers, in
    /// milliseconds: the delay between a rotor changing speed and hearing it.
    #[func]
    fn get_sound_delay_ms(&self) -> f32 {
        self.sound.as_ref().map_or(0.0, |s| {
            1000.0 * s.queue as f32 / AudioServer::singleton().get_mix_rate()
        })
    }

    /// The names of the gamepads and radios plugged in.
    #[func]
    fn list_stick_devices(&self) -> PackedStringArray {
        stick_device_names().iter().map(GString::from).collect()
    }

    /// Start reading the stick devices without starting a flight: for a
    /// screen where the device is chosen and its axes are mapped. A drone
    /// that enters the tree reads them anyway.
    #[func]
    fn read_devices(&mut self) {
        if !self.reading_devices {
            self.reading_devices = true;
            self.direct_input = spawn_device_reader(&self.hub);
        }
    }

    /// Two players on a split screen: this drone is player `seat`'s, 1 or 2
    /// (0: a flight alone). Each reads a device of its own, the first
    /// player's chosen first. Before the drone enters the tree.
    #[func]
    fn set_seat(&mut self, seat: i64) {
        self.hub.set_seat(seat.clamp(0, 2) as u8);
    }

    /// Whether the gamepads and radios are read straight from the OS (on
    /// Linux). Where not, the game passes on its own joystick input with
    /// `feed_joystick` every frame.
    #[func]
    fn has_direct_input(&self) -> bool {
        self.direct_input
    }

    /// Whether a radio receiver on a flight controller is flying the craft,
    /// or is the only thing chosen to: no joystick is to be passed on.
    #[func]
    fn flies_by_receiver(&self) -> bool {
        self.hub.flies_by_receiver()
    }

    /// The joystick `name` (empty: none) as the engine reads it: `known`
    /// whether the engine knows it as a gamepad (its axes then in the
    /// standard order), `axes` each -1..1, `buttons` as bits.
    #[func]
    fn feed_joystick(&mut self, name: GString, known: bool, axes: PackedFloat32Array, buttons: i64) {
        let name = name.to_string();
        let radio = polot_runtime::host_input::is_radio(&name, known);
        let named = (!name.is_empty()).then_some(name.as_str());
        self.host_stick.feed(&self.hub, named, radio, axes.as_slice(), buttons as u32);
    }

    /// Which device to fly with and what its axes and buttons do.
    /// `device`: its name, or empty for whichever is found. `custom` false:
    /// its usual layout, and the rest is ignored. Otherwise `axes` and
    /// `inverted` say for throttle, roll, pitch and yaw which of the
    /// device's axes (from 0; a radio's channels) and whether it runs the
    /// other way; `deadzone` is the play round centre; `arm_kind` is 0 for
    /// nothing, 1 a switch reporting as button `arm_index`, 2 a push button,
    /// 3 a switch on axis `arm_index`, 4 the same armed on its low side;
    /// `reset_button` puts the craft back on its pad (-1 for none);
    /// `hold_kind` 1 puts a helicopter's throttle hold on the high side of
    /// axis `hold_index`, 2 on its low side, 0 leaves it to the key.
    #[func]
    #[allow(clippy::too_many_arguments)]
    fn set_input_map(
        &mut self,
        device: GString,
        custom: bool,
        axes: PackedInt32Array,
        inverted: PackedInt32Array,
        deadzone: f32,
        arm_kind: i32,
        arm_index: i32,
        reset_button: i32,
        hold_kind: i32,
        hold_index: i32,
    ) {
        let mut map = InputMap {
            device: device.to_string(),
            custom,
            deadzone: deadzone.clamp(0.0, 0.5),
            usual_arm_channel: self.hub.map().usual_arm_channel,
            receiver_board: self.hub.map().receiver_board,
            calibrations: self.hub.map().calibrations,
            ..InputMap::default()
        };
        for k in 0..4 {
            if let (Some(axis), Some(turned)) = (axes.get(k), inverted.get(k)) {
                map.axes[k] = (axis.max(0) as usize, turned != 0);
            }
        }
        let index = arm_index.max(0) as usize;
        map.arm = match arm_kind {
            1 => ArmControl::HeldButton(index),
            2 => ArmControl::PushButton(index),
            3 => ArmControl::Axis { index, inverted: false },
            4 => ArmControl::Axis { index, inverted: true },
            _ => ArmControl::None,
        };
        map.reset_button = (reset_button >= 0).then_some(reset_button as usize);
        map.hold = match hold_kind {
            1 | 2 if custom => Some((hold_index.max(0) as usize, hold_kind == 2)),
            _ => None,
        };
        self.hub.set_map(map);
    }

    /// The flight controllers plugged in whose radio receiver could be
    /// flown with (the device `RECEIVER`), two strings for each: what the
    /// board is known by wherever it is plugged in (`set_receiver_board`),
    /// and what to call it (its name, serial number and port). None is
    /// opened to find out.
    #[func]
    fn list_receiver_boards() -> PackedStringArray {
        polot_runtime::receiver_boards().iter().flat_map(|(id, label)| [GString::from(id.as_str()), GString::from(label.as_str())]).collect()
    }

    /// With the radio receiver chosen as the device: which board's, by what
    /// `list_receiver_boards` knows it by; empty for whichever is found. No
    /// other board is then touched.
    #[func]
    fn set_receiver_board(&mut self, id: GString) {
        let mut map = self.hub.map();
        map.receiver_board = id.to_string();
        self.hub.set_map(map);
    }

    /// The pilot's calibration of the sticks of the device called `device`
    /// (as `get_stick_device` and the list of devices name it): for each of
    /// its axes in turn four numbers in the device's own -1..1, its low
    /// end, its centre, its high end and the play round its centre that
    /// counts as centre (-1, 0, 1, 0: the axis as it reports). Applied to
    /// the axes before any mapping; `get_raw_axes` stays as reported. Empty
    /// `values`: the device is read as it reports, as it was before.
    #[func]
    fn set_calibration(&mut self, device: GString, values: PackedFloat32Array) {
        let device = device.to_string();
        let mut map = self.hub.map();
        let mut all: Vec<_> = map.calibrations.iter().filter(|(name, _)| *name != device).cloned().collect();
        let axes: Vec<AxisCalibration> = values
            .as_slice()
            .chunks_exact(4)
            .map(|c| AxisCalibration { low: c[0], centre: c[1], high: c[2], dead: c[3] })
            .collect();
        if !axes.is_empty() {
            all.push((device, axes));
        }
        map.calibrations = std::sync::Arc::new(all);
        self.hub.set_map(map);
    }

    /// The radio's channel (1 to 16) that arms in its usual layout (no
    /// mapping of the pilot's own): 5 as most radios have it, or where the
    /// radio layout chosen puts it.
    #[func]
    fn set_usual_arm_channel(&mut self, channel: i64) {
        let mut map = self.hub.map();
        map.usual_arm_channel = (channel.clamp(1, 16) - 1) as usize;
        self.hub.set_map(map);
    }

    /// The device's axes as it reports them, each -1..1 (a radio's
    /// channels), before any mapping.
    #[func]
    fn get_raw_axes(&self) -> PackedFloat32Array {
        PackedFloat32Array::from(self.hub.raw().0.as_slice())
    }

    /// Its buttons, bit 0 the first.
    #[func]
    fn get_raw_buttons(&self) -> i64 {
        self.hub.raw().1 as i64
    }

    /// The four sticks and the arm switch as the mapping gives them:
    /// (throttle 0..1, roll, pitch, yaw -1..1), for a screen without a flight.
    #[func]
    fn get_mapped_sticks(&self) -> Vector4 {
        let (input, _) = self.hub.latest();
        Vector4::new(input.throttle, input.roll, input.pitch, input.yaw)
    }

    #[func]
    fn get_arm_switch(&self) -> bool {
        self.hub.latest().0.arm_switch
    }

    /// True while a gamepad or radio is being read directly.
    #[func]
    fn has_stick_device(&self) -> bool {
        self.hub.device().is_some()
    }

    #[func]
    fn get_stick_device(&self) -> GString {
        GString::from(self.hub.device().unwrap_or_default().as_str())
    }

    #[func]
    fn get_flight_controller(&self) -> GString {
        GString::from(self.runtime.as_ref().map_or("", |r| r.fc_name()))
    }

    #[func]
    fn is_armed(&self) -> bool {
        self.last.is_some_and(|s| s.armed)
    }

    /// What the flight controller says of itself, which is not always what
    /// the arm switch says: `armed` 1 or 0 as the firmware has it, -1 when
    /// it does not say (the switch stands for it then); `mode`, its flight
    /// mode in its own words or empty; `message`, its latest warning, such
    /// as why it will not arm, or empty; `waypoint`, where the waypoint of
    /// a mission it is flying lies (map coordinates), or null, and
    /// `waypoint_seq`, its number in the mission or -1.
    #[func]
    fn get_fc_status(&self) -> VarDictionary {
        // (A recorded flight shown: the controller under it has no say.)
        let status = self.runtime.as_ref().filter(|_| !self.showing).map(|r| r.fc_status()).unwrap_or_default();
        let mut d = VarDictionary::new();
        d.set("armed", status.armed.map_or(-1, i64::from));
        d.set("mode", &GString::from(status.mode.as_str()).to_variant());
        d.set("message", &GString::from(status.message.as_str()).to_variant());
        match status.waypoint {
            Some(w) => d.set("waypoint", Vector3::new(w.position.x, w.position.y, w.position.z)),
            None => d.set("waypoint", &Variant::nil()),
        }
        d.set("waypoint_seq", status.waypoint.and_then(|w| w.seq).map_or(-1, i64::from));
        d
    }

    /// Arm switch is on but the quad is waiting for low throttle.
    #[func]
    fn is_arm_pending(&self) -> bool {
        self.last.is_some_and(|s| s.input.arm_switch && !s.armed)
    }

    #[func]
    fn is_on_ground(&self) -> bool {
        self.last.is_some_and(|s| s.on_ground)
    }

    /// How many times the craft has been put back on its pad so far, whoever
    /// asked: `reset` and `respawn_at`, but also a button on the radio or
    /// the pad, and every change of flight controller. For the game to
    /// notice the ones it did not ask for (a lap being timed is over).
    #[func]
    fn get_reset_count(&self) -> i64 {
        self.last.map_or(0, |s| s.resets as i64)
    }

    /// The simulated time of the pose now drawn, s: it stands while the sim
    /// is paused and starts from nothing at every reset. What a lap is
    /// timed by, rather than by the frames drawn.
    #[func]
    fn get_sim_time(&self) -> f64 {
        self.drawn_time
    }

    /// Sticks as the sim last saw them: (throttle, roll, pitch, yaw).
    #[func]
    fn get_sticks(&self) -> Vector4 {
        self.last.map_or(Vector4::ZERO, |s| {
            Vector4::new(s.input.throttle, s.input.roll, s.input.pitch, s.input.yaw)
        })
    }

    /// Height above whatever is straight below, m (at most 400).
    #[func]
    fn get_height(&self) -> f32 {
        self.last.map_or(400.0, |s| s.height)
    }

    /// The downward rangefinder's reading, m: 0 when something is too near
    /// for it to measure, -1 when nothing is within its 40 m.
    #[func]
    fn get_rangefinder(&self) -> f32 {
        self.last.map_or(-1.0, |s| match s.range {
            polot_core::Range::Measured(d) => d,
            polot_core::Range::TooNear => 0.0,
            polot_core::Range::TooFar => -1.0,
        })
    }

    /// The optical flow sensor's latest reading: (quality 0..255, flow
    /// rate in rad/s with the body's rotation in it, as the sensor sees it,
    /// distance m or -1 when out of its reach, 1 if it has read at all).
    #[func]
    fn get_optical_flow(&self) -> Vector4 {
        match self.last.and_then(|s| s.flow) {
            Some(f) => Vector4::new(f.quality as f32, f.rate().length(), f.distance.unwrap_or(-1.0), 1.0),
            None => Vector4::ZERO,
        }
    }

    /// World velocity, m/s.
    #[func]
    fn get_velocity(&self) -> Vector3 {
        self.last.map_or(Vector3::ZERO, |s| {
            Vector3::new(s.state.velocity.x, s.state.velocity.y, s.state.velocity.z)
        })
    }

    /// Battery: (volts under load, amps being drawn, milliamp-hours used).
    #[func]
    fn get_battery(&self) -> Vector3 {
        self.last.map_or(Vector3::ZERO, |s| {
            let b = s.state;
            Vector3::new(
                b.battery_voltage,
                b.battery_current,
                b.battery_used_ah * 1000.0,
            )
        })
    }

    /// Current ESC signals (0..1), per rotor as in `get_rotor_layout`.
    #[func]
    fn get_motor_commands(&self) -> PackedFloat32Array {
        let m = self.last.map_or([0.0; MAX_ROTORS], |s| s.motor_commands);
        PackedFloat32Array::from(&m[..self.params.rotors()])
    }

    /// For an external flight controller: fraction of sim steps in the last
    /// second that got no fresh motor outputs from it. Zero otherwise.
    #[func]
    fn get_fc_missed_fraction(&self) -> f32 {
        self.last
            .and_then(|s| s.stats.fc_link)
            .map_or(0.0, |l| l.missed as f32 / l.steps.max(1) as f32)
    }

    /// For a flight controller that says: how old, on average and at most
    /// over the last second, the sensor readings were whose motor outputs
    /// were flown, ms. Zero otherwise.
    #[func]
    fn get_fc_answer_age_ms(&self) -> Vector2 {
        self.last.and_then(|s| s.stats.fc_link).filter(|l| l.answers > 0).map_or(Vector2::ZERO, |l| {
            Vector2::new(
                l.answer_age_total_us as f32 / l.answers as f32 / 1000.0,
                l.answer_age_max_us as f32 / 1000.0,
            )
        })
    }

    /// Fraction of sim steps in the last second that started more than
    /// 250 µs late, because the OS did not wake the loop in time.
    #[func]
    fn get_late_step_fraction(&self) -> f32 {
        self.last.map_or(0.0, |s| {
            s.stats.late_steps as f32 / s.stats.rate_hz.max(1.0)
        })
    }

    /// How the OS schedules the sim loop: "real-time" (never kept waiting by
    /// ordinary programs), "short-slice" (best effort without privileges) or
    /// "default".
    #[func]
    fn get_loop_scheduling(&self) -> GString {
        let label = self
            .last
            .and_then(|s| s.stats.scheduling)
            .map_or("", |s| s.label());
        GString::from(label)
    }

    /// Sim loop health over the last second:
    /// (rate in Hz, worst wake-up lateness in µs, worst step time in µs, overruns).
    #[func]
    fn get_loop_stats(&self) -> Vector4 {
        self.last.map_or(Vector4::ZERO, |s| {
            let t = s.stats;
            Vector4::new(t.rate_hz, t.max_late_us, t.max_step_us, t.overruns as f32)
        })
    }
}
