//! Runs a [`polot_core::Sim`] against the wall clock on its own thread and
//! feeds it stick input that never waits for a rendered frame.
//!
//! ```text
//! radio / pad --evdev thread--> InputHub --> sim thread (1 kHz) --> Snapshot --> renderer
//! ```

pub mod ardupilot;
mod ardupilot_gps;
pub mod betaflight;
#[cfg(any(target_os = "linux", target_os = "macos", windows))]
pub mod betaflight_hitl;
pub mod betaflight_inprocess;
pub mod flight_log;
pub mod frames;
pub mod host_input;
pub mod input;
pub mod mavlink;
pub mod px4;
pub mod realtime;
pub mod rotorflight;
pub mod sched;
pub mod sound;
pub mod video;

#[cfg(target_os = "linux")]
mod crsf_input;
#[cfg(any(target_os = "linux", target_os = "macos"))]
mod serial;
#[cfg(windows)]
#[path = "serial_windows.rs"]
mod serial;
#[cfg(target_os = "linux")]
mod evdev_input;

pub use ardupilot::{ArduPilotConfig, ArduPilotSitl};
pub use betaflight::{BetaflightConfig, BetaflightSitl};
#[cfg(any(target_os = "linux", target_os = "macos", windows))]
pub use betaflight_hitl::BetaflightHitl;
pub use betaflight_inprocess::{BetaflightInProcess, BetaflightInProcessConfig};
pub use input::{
    ArmControl, InputHub, InputMap, PilotInput, MAX_RAW_AXES, MAX_RAW_BUTTONS, RECEIVER,
};
pub use px4::{Px4Config, Px4Setup, Px4Sitl};
pub use realtime::{LoopStats, Runtime, Snapshot};
pub use rotorflight::{RotorflightConfig, RotorflightSitl};
pub use sched::Scheduling;
pub use sound::PropSound;

use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread::JoinHandle;
use std::time::{Duration, Instant};

/// The threads reading the sticks, and whether they have been told to stop.
/// They outlive any one flight (they end when its hub goes, but only when
/// they next look), so the host stops them before it unloads this library:
/// a thread waking up in an unloaded library takes the whole game down.
static READERS: Mutex<Vec<JoinHandle<()>>> = Mutex::new(Vec::new());
static READERS_STOP: AtomicBool = AtomicBool::new(false);

#[cfg_attr(not(target_os = "linux"), allow(dead_code))]
fn keep_reader(thread: JoinHandle<()>) {
    let mut readers = READERS.lock().unwrap();
    readers.retain(|t| !t.is_finished());
    readers.push(thread);
}

#[cfg_attr(not(target_os = "linux"), allow(dead_code))]
pub(crate) fn readers_stopping() -> bool {
    READERS_STOP.load(Ordering::Relaxed)
}

/// A reader's wait between looks for a device, cut short when told to stop.
#[cfg_attr(not(target_os = "linux"), allow(dead_code))]
pub(crate) fn reader_nap(length: Duration) {
    let until = Instant::now() + length;
    while !readers_stopping() && Instant::now() < until {
        std::thread::sleep(Duration::from_millis(50));
    }
}

/// Tell the threads reading the sticks to finish, and wait for them (a
/// quarter of a second or so). For the host to call once, as it shuts down
/// and before this library is unloaded; no reader is started after it.
pub fn stop_device_readers() {
    READERS_STOP.store(true, Ordering::Relaxed);
    let readers: Vec<_> = READERS.lock().unwrap().drain(..).collect();
    for t in readers {
        let _ = t.join();
    }
}

/// The names of the gamepads and radios plugged in, for choosing among
/// (`InputMap::device`), and `RECEIVER` if a flight controller that could
/// have a radio receiver on it is. Empty where there is no direct backend.
pub fn stick_device_names() -> Vec<String> {
    #[cfg(target_os = "linux")]
    {
        let mut names = evdev_input::device_names();
        if crsf_input::board_present() {
            names.push(RECEIVER.to_owned());
        }
        names
    }
    #[cfg(not(target_os = "linux"))]
    {
        Vec::new()
    }
}

/// Start reading sticks straight from the OS, bypassing the game engine.
/// Returns false where no direct backend exists; the host should then feed
/// the hub itself.
pub fn spawn_device_reader(hub: &Arc<InputHub>) -> bool {
    #[cfg(target_os = "linux")]
    {
        // `POLOT_INPUT=off`: no device is read at all, so that whatever
        // drives the sticks from the host (a film script, a test) is not
        // disturbed by a gamepad that happens to be plugged in.
        if std::env::var_os("POLOT_INPUT").is_some_and(|v| v == "off") || readers_stopping() {
            return false;
        }
        evdev_input::spawn(hub);
        // And a radio receiver behind a flight controller's USB port.
        crsf_input::spawn(hub);
        true
    }
    #[cfg(not(target_os = "linux"))]
    {
        let _ = hub;
        false
    }
}
