use std::sync::atomic::{AtomicU8, Ordering};
use std::sync::Mutex;
use std::time::Instant;

use polot_core::glam::Vec3;

/// What the pilot is asking for right now, whatever it came from.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct PilotInput {
    /// 0..1
    pub throttle: f32,
    /// -1..1, right positive.
    pub roll: f32,
    /// -1..1, nose-down (stick forward) positive.
    pub pitch: f32,
    /// -1..1, right positive.
    pub yaw: f32,
    /// Position of the arm switch. Whether the quad actually arms is decided
    /// by the sim loop (throttle must be low first).
    pub arm_switch: bool,
    /// A helicopter's throttle hold: the motor stopped, the craft armed.
    pub throttle_hold: bool,
}

/// What arms the craft, in a mapping of the pilot's own.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub enum ArmControl {
    /// Nothing on the device: the keyboard arms.
    #[default]
    None,
    /// A switch that reports as a button: armed while it is held on.
    HeldButton(usize),
    /// A push button: each press arms or disarms.
    PushButton(usize),
    /// A switch on an axis (a radio's channel): armed on its high side, or
    /// with `inverted` its low side.
    Axis { index: usize, inverted: bool },
}

/// The name under which a radio receiver read through a flight controller's
/// USB port can be chosen as the device (`InputMap::device`).
pub const RECEIVER: &str = "Radio receiver on a flight controller's USB port";
/// What the name of a receiver being flown with starts with
/// (`InputHub::device`); the link's quality follows.
pub(crate) const RECEIVER_FLYING: &str = "radio receiver over USB bridge";

/// Which device is flown with and what its axes and buttons do.
#[derive(Clone, Debug, PartialEq)]
pub struct InputMap {
    /// The device's name, or `RECEIVER`; empty for whichever is found (the
    /// receiver before a radio's USB joystick before a gamepad).
    pub device: String,
    /// False: the device's usual layout, as it has always been guessed
    /// (a gamepad in mode 2, a radio's channels as AETR with arm on `usual_arm_channel`).
    /// True: what follows.
    pub custom: bool,
    /// For throttle, roll, pitch and yaw: which of the device's axes (in the
    /// order it lists them; for a radio, its channels) and whether it runs
    /// the other way.
    pub axes: [(usize, bool); 4],
    /// Play round the centre of roll, pitch and yaw that counts as none.
    pub deadzone: f32,
    pub arm: ArmControl,
    /// The button that puts the craft back on its pad.
    pub reset_button: Option<usize>,
    /// A helicopter's throttle hold on a switch on an axis (a radio's
    /// channel): which, and whether it holds on its low side.
    pub hold: Option<(usize, bool)>,
    /// In the usual layout (`custom` off), the radio's channel that arms,
    /// counted from 0: 4 (channel 5) as most radios have it; the radio
    /// layout chosen on the start screen may put it elsewhere.
    pub usual_arm_channel: usize,
}

impl Default for InputMap {
    fn default() -> Self {
        Self {
            device: String::new(),
            custom: false,
            axes: [(2, false), (0, false), (1, false), (3, false)],
            deadzone: 0.0,
            arm: ArmControl::None,
            reset_button: None,
            hold: None,
            usual_arm_channel: 4,
        }
    }
}

/// The switches a receiver's channels move, as they last stood: each acts
/// when it moves, not continuously, so that the keyboard can still arm.
#[derive(Default)]
pub(crate) struct ReceiverSwitches {
    arm: Option<bool>,
    hold: Option<bool>,
}

impl ReceiverSwitches {
    /// Fly with a receiver's channels (roll, pitch, throttle, yaw, then the
    /// switches, each -1..1), as `map` has them.
    pub(crate) fn fly(&mut self, hub: &InputHub, map: &InputMap, channels: &[f32]) {
        let stick = |i: usize| channels.get(i).copied().unwrap_or(0.0);
        hub.set_raw(channels.iter().copied(), 0);
        let on = if map.custom {
            // The pilot's own mapping, the channels as its axes.
            let [throttle, roll, pitch, yaw] = map.sticks(stick);
            hub.set_sticks(throttle, roll, pitch, yaw);
            map.arm_axis(stick).unwrap_or(false)
        } else {
            // AETR, as a radio's USB joystick has them.
            hub.set_sticks((stick(2) + 1.0) * 0.5, stick(0), stick(1), stick(3));
            stick(map.usual_arm_channel) > 0.0
        };
        if self.arm != Some(on) {
            self.arm = Some(on);
            hub.set_arm_switch(on);
        }
        let hold = if map.custom { map.hold_axis(stick) } else { None };
        if let Some(on) = hold.filter(|&on| self.hold != Some(on)) {
            self.hold = Some(on);
            hub.set_throttle_hold(on);
        }
    }
}

impl InputMap {
    /// Whether the radio receiver may be flown with.
    pub fn takes_receiver(&self) -> bool {
        self.device.is_empty() || self.device == RECEIVER
    }

    /// Whether a gamepad or a radio's USB joystick may be.
    pub fn takes_joystick(&self) -> bool {
        self.device != RECEIVER
    }

    /// The four sticks from a device's axes, each -1..1.
    pub fn sticks(&self, axis: impl Fn(usize) -> f32) -> [f32; 4] {
        let read = |k: usize| {
            let (index, inverted) = self.axes[k];
            axis(index) * if inverted { -1.0 } else { 1.0 }
        };
        let dead = |v: f32| {
            let d = self.deadzone.clamp(0.0, 0.9);
            if v.abs() < d {
                0.0
            } else {
                v.signum() * (v.abs() - d) / (1.0 - d)
            }
        };
        // The throttle's axis is used over its whole travel.
        [(read(0) + 1.0) * 0.5, dead(read(1)), dead(read(2)), dead(read(3))]
    }

    /// Where the throttle-hold switch stands, if there is one.
    pub fn hold_axis(&self, axis: impl Fn(usize) -> f32) -> Option<bool> {
        self.hold.map(|(index, inverted)| (axis(index) > 0.0) != inverted)
    }

    /// Where an arm switch on an axis stands, if that is what arms.
    pub fn arm_axis(&self, axis: impl Fn(usize) -> f32) -> Option<bool> {
        match self.arm {
            ArmControl::Axis { index, inverted } => Some((axis(index) > 0.0) != inverted),
            _ => None,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_mapping_of_the_pilots_own_picks_turns_and_quiets_the_axes() {
        let map = InputMap {
            custom: true,
            // Throttle on the fourth axis, roll on the first the other way round.
            axes: [(3, false), (0, true), (1, false), (2, false)],
            deadzone: 0.1,
            arm: ArmControl::Axis { index: 5, inverted: true },
            ..InputMap::default()
        };
        let device = [0.5, 0.05, -1.0, 0.0, 0.0, -0.8];
        let axis = |i: usize| device.get(i).copied().unwrap_or(0.0);
        let [throttle, roll, pitch, yaw] = map.sticks(axis);
        assert_eq!(throttle, 0.5);
        assert!((roll + 0.4444).abs() < 1e-3, "roll {roll}");
        assert_eq!(pitch, 0.0, "inside the dead zone");
        assert_eq!(yaw, -1.0);
        assert_eq!(map.arm_axis(axis), Some(true), "low side arms when inverted");
        assert_eq!(map.hold_axis(axis), None);
        let held = InputMap { hold: Some((0, false)), ..map.clone() };
        assert_eq!(held.hold_axis(axis), Some(true));
        // An axis the device does not have reads as centred.
        let far = InputMap { axes: [(9, false); 4], ..map };
        assert_eq!(far.sticks(axis), [0.5, 0.0, 0.0, 0.0]);
    }
}

/// Most axes and buttons of a device that are shown and can be mapped.
pub const MAX_RAW_AXES: usize = 16;
pub const MAX_RAW_BUTTONS: usize = 32;

struct HubState {
    map: InputMap,
    raw_axes: [f32; MAX_RAW_AXES],
    raw_axis_count: usize,
    raw_buttons: u32,
    input: PilotInput,
    changed: Instant,
    reset_requested: bool,
    /// Resets the sim has made (`InputHub::resets`).
    resets: u32,
    launch_requested: bool,
    /// A new place to respawn at (position, heading), not yet picked up.
    move_spawn: Option<(Vec3, f32)>,
    device: Option<String>,
}

/// The single place every input source writes to and the sim loop reads
/// from. Writers are a device thread or the host's keyboard handling.
pub struct InputHub {
    state: Mutex<HubState>,
    /// Which player of a split screen reads its stick device through this
    /// (1 or 2), 0 for a flight alone: see `set_seat`.
    seat: AtomicU8,
}

impl Default for InputHub {
    fn default() -> Self {
        Self {
            state: Mutex::new(HubState {
                map: InputMap::default(),
                raw_axes: [0.0; MAX_RAW_AXES],
                raw_axis_count: 0,
                raw_buttons: 0,
                input: PilotInput::default(),
                changed: Instant::now(),
                reset_requested: false,
                resets: 0,
                launch_requested: false,
                move_spawn: None,
                device: None,
            }),
            seat: AtomicU8::new(0),
        }
    }
}

impl InputHub {
    /// Two players at once: each hub has a seat, 1 or 2, and no device is
    /// read for both. Seat 1 chooses first. To be set before the reading
    /// starts (`spawn_device_reader`).
    pub fn set_seat(&self, seat: u8) {
        self.seat.store(seat.min(2), Ordering::Relaxed);
    }

    pub fn seat(&self) -> u8 {
        self.seat.load(Ordering::Relaxed)
    }

    fn update(&self, f: impl FnOnce(&mut HubState)) {
        let mut s = self.state.lock().unwrap();
        let before = s.input;
        f(&mut s);
        if s.input != before {
            s.changed = Instant::now();
        }
    }

    pub fn set_sticks(&self, throttle: f32, roll: f32, pitch: f32, yaw: f32) {
        self.update(|s| {
            s.input.throttle = throttle.clamp(0.0, 1.0);
            s.input.roll = roll.clamp(-1.0, 1.0);
            s.input.pitch = pitch.clamp(-1.0, 1.0);
            s.input.yaw = yaw.clamp(-1.0, 1.0);
        });
    }

    pub fn set_arm_switch(&self, on: bool) {
        self.update(|s| s.input.arm_switch = on);
    }

    pub fn toggle_arm_switch(&self) {
        self.update(|s| s.input.arm_switch = !s.input.arm_switch);
    }

    pub fn set_throttle_hold(&self, on: bool) {
        self.update(|s| s.input.throttle_hold = on);
    }

    pub fn toggle_throttle_hold(&self) {
        self.update(|s| s.input.throttle_hold = !s.input.throttle_hold);
    }

    /// Ask the sim to respawn. Also flips the arm switch off, so the quad
    /// stays disarmed until the pilot arms again.
    pub fn request_reset(&self) {
        self.update(|s| {
            s.reset_requested = true;
            s.input.arm_switch = false;
        });
    }

    /// Respawn at a new place, which becomes where later resets return to.
    /// `yaw` is the heading in radians about +Y.
    pub fn request_reset_at(&self, position: Vec3, yaw: f32) {
        self.update(|s| {
            s.move_spawn = Some((position, yaw));
            s.reset_requested = true;
            s.input.arm_switch = false;
        });
    }

    /// Ask the sim to send the plane off its catapult (see `Sim::launch`).
    pub fn request_launch(&self) {
        self.update(|s| s.launch_requested = true);
    }

    pub(crate) fn take_launch(&self) -> bool {
        std::mem::take(&mut self.state.lock().unwrap().launch_requested)
    }

    /// Latest input, and when it last changed.
    pub fn latest(&self) -> (PilotInput, Instant) {
        let s = self.state.lock().unwrap();
        (s.input, s.changed)
    }

    /// Whether a respawn was asked for, and the new spawn point if it moved.
    pub(crate) fn take_reset(&self) -> (bool, Option<(Vec3, f32)>) {
        let mut s = self.state.lock().unwrap();
        let reset = std::mem::take(&mut s.reset_requested);
        s.resets = s.resets.wrapping_add(reset as u32);
        (reset, s.move_spawn.take())
    }

    /// How many resets the sim has made of those asked for, whoever asked
    /// (the game, a button on the device). Kept here, not by the sim's loop:
    /// it goes on counting when the loop is started anew (another flight
    /// controller), which is itself a reset.
    pub fn resets(&self) -> u32 {
        self.state.lock().unwrap().resets
    }

    /// Which device to fly with and how (`InputMap`).
    pub fn set_map(&self, map: InputMap) {
        self.state.lock().unwrap().map = map;
    }

    pub fn map(&self) -> InputMap {
        self.state.lock().unwrap().map.clone()
    }

    /// What the device says before any mapping: its axes, each -1..1 (for a
    /// radio its channels), and its buttons as bits. For showing while a
    /// mapping is made.
    pub fn raw(&self) -> (Vec<f32>, u32) {
        let s = self.state.lock().unwrap();
        (s.raw_axes[..s.raw_axis_count].to_vec(), s.raw_buttons)
    }

    pub fn set_raw(&self, axes: impl Iterator<Item = f32>, buttons: u32) {
        let mut s = self.state.lock().unwrap();
        let mut count = 0;
        for (slot, value) in s.raw_axes.iter_mut().zip(axes) {
            *slot = value;
            count += 1;
        }
        s.raw_axis_count = count;
        s.raw_buttons = buttons;
    }

    /// Whether a radio receiver on a flight controller is flying the craft,
    /// or is the only thing chosen to: joysticks are then left alone.
    /// So they are while the sticks come through a board that flies the craft.
    pub fn flies_by_receiver(&self) -> bool {
        !self.map().takes_joystick() || self.receiver_flies() || self.board_flies()
    }

    /// Whether a board that flies the craft passes its radio's sticks on.
    #[cfg(any(target_os = "linux", target_os = "macos", windows))]
    pub(crate) fn board_flies(&self) -> bool {
        self.device().as_deref() == Some(crate::betaflight_hitl::DEVICE)
    }

    #[cfg(not(any(target_os = "linux", target_os = "macos", windows)))]
    pub(crate) fn board_flies(&self) -> bool {
        false
    }

    /// Whether a radio receiver on a flight controller is flying the craft.
    pub(crate) fn receiver_flies(&self) -> bool {
        self.device().is_some_and(|d| d.starts_with(RECEIVER_FLYING))
    }

    /// Name of the stick device being read directly, if any.
    pub fn device(&self) -> Option<String> {
        self.state.lock().unwrap().device.clone()
    }

    pub fn set_device(&self, device: Option<String>) {
        self.update(|s| {
            if device.is_none() {
                // Lost the link: failsafe.
                s.input = PilotInput::default();
                s.raw_axis_count = 0;
                s.raw_buttons = 0;
            }
            s.device = device;
        });
    }
}
