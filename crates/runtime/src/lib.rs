//! Runs a [`polot_core::Sim`] against the wall clock on its own thread and
//! feeds it stick input that never waits for a rendered frame.
//!
//! ```text
//! radio / pad --evdev thread--> InputHub --> sim thread (1 kHz) --> Snapshot --> renderer
//! ```

pub mod ardupilot;
mod ardupilot_gps;
pub mod betaflight;
pub mod betaflight_inprocess;
pub mod frames;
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
#[cfg(target_os = "linux")]
mod evdev_input;

pub use ardupilot::{ArduPilotConfig, ArduPilotSitl};
pub use betaflight::{BetaflightConfig, BetaflightSitl};
pub use betaflight_inprocess::{BetaflightInProcess, BetaflightInProcessConfig};
pub use input::{
    ArmControl, InputHub, InputMap, PilotInput, MAX_RAW_AXES, MAX_RAW_BUTTONS, RECEIVER,
};
pub use px4::{Px4Config, Px4Setup, Px4Sitl};
pub use realtime::{LoopStats, Runtime, Snapshot};
pub use rotorflight::{RotorflightConfig, RotorflightSitl};
pub use sched::Scheduling;
pub use sound::PropSound;

use std::sync::Arc;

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
        if std::env::var_os("POLOT_INPUT").is_some_and(|v| v == "off") {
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
