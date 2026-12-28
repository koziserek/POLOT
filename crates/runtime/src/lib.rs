//! Runs a [`polot_core::Sim`] against the wall clock on its own thread and
//! feeds it stick input that never waits for a rendered frame.
//!
//! ```text
//! radio / pad --evdev thread--> InputHub --> sim thread (1 kHz) --> Snapshot --> renderer
//! ```

pub mod ardupilot;
pub mod ardupilot_hitl;
mod ardupilot_gps;
pub mod betaflight;
#[cfg(any(target_os = "linux", target_os = "macos", windows))]
pub mod betaflight_hitl;
pub mod betaflight_inprocess;
pub mod display_check;
pub mod flight_log;
pub mod frames;
pub mod freeze_watch;
pub mod host_input;
pub mod input;
pub mod mavlink;
pub mod pair_log;
pub mod px4;
pub mod quit_guard;
pub mod realtime;
pub mod rotorflight;
pub mod sched;
pub mod sound;
pub mod video;

#[cfg(any(target_os = "linux", target_os = "macos", windows))]
mod crsf_input;
#[cfg(any(target_os = "linux", target_os = "macos"))]
mod serial;
#[cfg(windows)]
#[path = "serial_windows.rs"]
mod serial;
#[cfg(any(target_os = "linux", target_os = "macos", windows))]
#[cfg_attr(not(test), allow(dead_code))]
mod usb_ports;
#[cfg(target_os = "linux")]
mod evdev_input;

pub use ardupilot::{ArduPilotConfig, ArduPilotSitl};
pub use betaflight::{BetaflightConfig, BetaflightSitl};
#[cfg(any(target_os = "linux", target_os = "macos", windows))]
pub use betaflight_hitl::BetaflightHitl;
pub use betaflight_inprocess::{BetaflightInProcess, BetaflightInProcessConfig};
pub use input::{
    ArmControl, AxisCalibration, InputHub, InputMap, PilotInput, MAX_RAW_AXES, MAX_RAW_BUTTONS, RECEIVER,
};
pub use px4::{Px4Config, Px4Setup, Px4Sitl};
pub use realtime::{LoopStats, PairSnapshot, Runtime, Snapshot};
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

fn keep_reader(thread: JoinHandle<()>) {
    let mut readers = READERS.lock().unwrap();
    readers.retain(|t| !t.is_finished());
    readers.push(thread);
}

pub(crate) fn readers_stopping() -> bool {
    READERS_STOP.load(Ordering::Relaxed)
}

/// A reader's wait between looks for a device, cut short when told to stop.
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
/// (`InputMap::device`), where they are read straight from the OS (on Linux;
/// elsewhere the host knows them), and `RECEIVER` if a flight controller
/// that could have a radio receiver on it is.
pub fn stick_device_names() -> Vec<String> {
    #[cfg(target_os = "linux")]
    let mut names = evdev_input::device_names();
    #[cfg(not(target_os = "linux"))]
    let mut names = Vec::new();
    #[cfg(any(target_os = "linux", target_os = "macos", windows))]
    if crsf_input::board_present() {
        names.push(RECEIVER.to_owned());
    }
    names
}

/// The flight controllers plugged in whose radio receiver could be flown
/// with, for the pilot to choose among: for each what it is known by
/// wherever it is plugged in (`InputMap::receiver_board`), and what to call
/// it (its name, serial number and port). None is opened to find out.
pub fn receiver_boards() -> Vec<(String, String)> {
    #[cfg(any(target_os = "linux", target_os = "macos", windows))]
    {
        crsf_input::boards().into_iter().map(|b| (b.id, b.label)).collect()
    }
    #[cfg(not(any(target_os = "linux", target_os = "macos", windows)))]
    {
        Vec::new()
    }
}

/// Start reading sticks straight from the OS, bypassing the game engine.
/// Returns false where no direct backend exists; the host should then feed
/// the hub its joysticks itself (a radio receiver on a flight controller is
/// read here all the same).
pub fn spawn_device_reader(hub: &Arc<InputHub>) -> bool {
    // `POLOT_INPUT=off`: no device is read at all, so that whatever drives
    // the sticks from the host (a film script, a test) is not disturbed by a
    // gamepad that happens to be plugged in.
    if std::env::var_os("POLOT_INPUT").is_some_and(|v| v == "off") || readers_stopping() {
        return false;
    }
    #[cfg(target_os = "linux")]
    evdev_input::spawn(hub);
    // And a radio receiver behind a flight controller's USB port: the first
    // player's, where there are two.
    #[cfg(any(target_os = "linux", target_os = "macos", windows))]
    if hub.seat() != 2 {
        crsf_input::spawn(hub);
    }
    cfg!(target_os = "linux")
}
