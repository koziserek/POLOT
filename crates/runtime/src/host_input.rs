//! Sticks fed by the host, from the game engine's own joystick input, where
//! this crate has no direct backend (everywhere but Linux). The same
//! mapping as the direct readers: the device's usual layout, or the pilot's
//! own (`InputMap`).

use crate::input::{ArmControl, InputHub, MAX_RAW_BUTTONS};

const GAMEPAD_DEADZONE: f32 = 0.05;

/// Names under which RC transmitters show up as USB joysticks.
const RADIO_NAMES: [&str; 9] = [
    "opentx", "edgetx", "radiomaster", "frsky", "taranis", "jumper", "betafpv", "tbs ", "flysky",
];

/// Whether a joystick is a radio (channels as axes, AETR) rather than a
/// gamepad: by its name, or because the engine does not know it as a
/// gamepad.
pub fn is_radio(name: &str, known_gamepad: bool) -> bool {
    let name = name.to_lowercase();
    !known_gamepad || RADIO_NAMES.iter().any(|r| name.contains(r))
}

/// What one joystick fed by the host said last.
#[derive(Default)]
pub struct HostStick {
    device: Option<String>,
    buttons: u32,
    arm_channel: Option<bool>,
    arm_button: Option<bool>,
    hold_channel: Option<bool>,
}

impl HostStick {
    /// The joystick `name` (None: none is plugged in) as the engine reads
    /// it now: its axes, each -1..1 (a gamepad's in the engine's standard
    /// order: left x, left y, right x, right y, pushed away negative), and
    /// its buttons as bits (a gamepad's A first, then B).
    pub fn feed(&mut self, hub: &InputHub, name: Option<&str>, radio: bool, axes: &[f32], buttons: u32) {
        let Some(name) = name else {
            // (Not if a receiver has taken over from it meanwhile.)
            if self.device.take().is_some_and(|d| hub.device() == Some(d)) {
                hub.set_device(None);
            }
            *self = Self::default();
            return;
        };
        if self.device.as_deref() != Some(name) {
            *self = Self { device: Some(name.to_owned()), buttons, ..Self::default() };
            hub.set_device(Some(name.to_owned()));
        } else if hub.device().is_none() {
            // Whatever had taken over from it (a board flying the craft) has
            // let go: it flies again, its switches as they stand now.
            *self = Self { device: Some(name.to_owned()), buttons, ..Self::default() };
            hub.set_device(Some(name.to_owned()));
        }
        let buttons = buttons & ((1u64 << MAX_RAW_BUTTONS) - 1) as u32;
        let pressed = buttons & !self.buttons;
        self.buttons = buttons;
        hub.set_raw(axes.iter().copied(), buttons);
        let map = hub.map();
        // (Shown as the device reports them; flown with as calibrated.)
        let calibrated = map.calibrated(name, axes.iter().copied());
        let axes = calibrated.as_deref().unwrap_or(axes);
        let axis = |i: usize| axes.get(i).copied().unwrap_or(0.0);
        let held = |i: usize| i < 32 && buttons & (1 << i) != 0;
        let newly = |i: usize| i < 32 && pressed & (1 << i) != 0;
        // Switches act when they move, not continuously, so that the
        // keyboard can still arm and hold.
        let flip = |last: &mut Option<bool>, on: bool, set: &dyn Fn(bool)| {
            if *last != Some(on) {
                *last = Some(on);
                set(on);
            }
        };
        if map.custom {
            let [throttle, roll, pitch, yaw] = map.sticks(axis);
            hub.set_sticks(throttle, roll, pitch, yaw);
            match map.arm {
                ArmControl::Axis { .. } => {
                    if let Some(on) = map.arm_axis(axis) {
                        flip(&mut self.arm_channel, on, &|on| hub.set_arm_switch(on));
                    }
                }
                ArmControl::HeldButton(i) => flip(&mut self.arm_button, held(i), &|on| hub.set_arm_switch(on)),
                ArmControl::PushButton(i) if newly(i) => hub.toggle_arm_switch(),
                _ => {}
            }
            if let Some(on) = map.hold_axis(axis) {
                flip(&mut self.hold_channel, on, &|on| hub.set_throttle_hold(on));
            }
            if map.reset_button.is_some_and(newly) {
                hub.request_reset();
            }
        } else if radio {
            hub.set_sticks((axis(2) + 1.0) * 0.5, axis(0), axis(1), axis(3));
            // Channel 5 arms, if the radio has it; so does its first button.
            if axes.len() > 4 {
                flip(&mut self.arm_channel, axis(map.usual_arm_channel) > 0.0, &|on| hub.set_arm_switch(on));
            }
            // (Found off when first seen, it leaves the arming alone.)
            if self.arm_button.is_none() && !held(0) {
                self.arm_button = Some(false);
            }
            flip(&mut self.arm_button, held(0), &|on| hub.set_arm_switch(on));
        } else {
            // Mode 2: throttle and yaw on the left stick, the throttle over
            // its whole travel; pitch and roll on the right.
            hub.set_sticks((1.0 - axis(1)) * 0.5, deadzone(axis(2)), deadzone(-axis(3)), deadzone(axis(0)));
            if newly(0) {
                hub.toggle_arm_switch();
            }
            if newly(1) {
                hub.request_reset();
            }
        }
    }
}

fn deadzone(v: f32) -> f32 {
    if v.abs() < GAMEPAD_DEADZONE {
        0.0
    } else {
        v.signum() * (v.abs() - GAMEPAD_DEADZONE) / (1.0 - GAMEPAD_DEADZONE)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::input::InputMap;

    #[test]
    fn a_gamepad_flies_in_mode_2_and_a_radio_by_its_channels() {
        let hub = InputHub::default();
        let mut pad = HostStick::default();
        // Plugged in, then: left stick pushed up, right stick right and
        // forward, A pressed (one held as it was plugged in does not count).
        pad.feed(&hub, Some("Xbox Controller"), false, &[0.0; 4], 0);
        pad.feed(&hub, Some("Xbox Controller"), false, &[0.0, -1.0, 1.0, -1.0], 0b1);
        let (input, _) = hub.latest();
        assert_eq!(hub.device().as_deref(), Some("Xbox Controller"));
        assert_eq!((input.throttle, input.roll, input.pitch, input.yaw), (1.0, 1.0, 1.0, 0.0));
        assert!(input.arm_switch, "A arms");
        // Still held: no second toggle.
        pad.feed(&hub, Some("Xbox Controller"), false, &[0.0, 1.0, 0.0, 0.0], 0b1);
        assert!(hub.latest().0.arm_switch);
        assert_eq!(hub.latest().0.throttle, 0.0);

        let mut radio = HostStick::default();
        assert!(is_radio("EdgeTX RadioMaster TX16S Joystick", true));
        assert!(is_radio("Some joystick", false));
        // AETR, channel 5 high.
        radio.feed(&hub, Some("EdgeTX Radio"), true, &[0.5, -0.5, 0.0, 0.25, 1.0], 0);
        let (input, _) = hub.latest();
        assert_eq!((input.throttle, input.roll, input.pitch, input.yaw), (0.5, 0.5, -0.5, 0.25));
        assert!(input.arm_switch);
        // Unplugged: failsafe.
        radio.feed(&hub, None, true, &[], 0);
        assert_eq!(hub.device(), None);
        assert!(!hub.latest().0.arm_switch);
    }

    #[test]
    fn a_receiver_that_takes_over_is_not_cut_off_with_the_joystick() {
        let hub = InputHub::default();
        let mut pad = HostStick::default();
        pad.feed(&hub, Some("Pad"), false, &[0.0; 4], 0);
        let receiver = Some(format!("{} (test)", crate::input::RECEIVER_FLYING));
        hub.set_device(receiver.clone());
        assert!(hub.flies_by_receiver());
        // The host then passes on no joystick.
        pad.feed(&hub, None, true, &[], 0);
        assert_eq!(hub.device(), receiver);
    }

    #[cfg(any(target_os = "linux", target_os = "macos", windows))]
    #[test]
    fn a_radio_by_cable_flies_again_after_a_board_did() {
        let hub = InputHub::default();
        let mut radio = HostStick::default();
        let channels = [0.5, 0.0, 0.0, 0.0, 1.0];
        radio.feed(&hub, Some("Radio"), true, &channels, 0);
        // A board flies the craft: no joystick is asked for.
        hub.set_device(Some(crate::betaflight_hitl::DEVICE.into()));
        assert!(hub.flies_by_receiver());
        // It lets go: the radio is the device again, its arm switch heard,
        // whether or not it went on being fed meanwhile.
        for asked in [true, false] {
            if !asked {
                radio.feed(&hub, None, true, &[], 0);
            }
            hub.set_device(None);
            radio.feed(&hub, Some("Radio"), true, &channels, 0);
            assert_eq!(hub.device().as_deref(), Some("Radio"));
            let (input, _) = hub.latest();
            assert!(input.arm_switch && input.roll == 0.5);
        }
    }

    #[test]
    fn a_mapping_of_the_pilots_own_arms_and_holds_on_its_switches() {
        let hub = InputHub::default();
        hub.set_map(InputMap {
            custom: true,
            arm: ArmControl::Axis { index: 5, inverted: false },
            hold: Some((6, true)),
            reset_button: Some(2),
            ..InputMap::default()
        });
        let mut radio = HostStick::default();
        let mut channels = [0.0, 0.0, 0.0, 0.0, 0.0, 1.0, -1.0];
        radio.feed(&hub, Some("Radio"), true, &channels, 0);
        let (input, _) = hub.latest();
        assert!(input.arm_switch && input.throttle_hold);
        channels[6] = 1.0;
        radio.feed(&hub, Some("Radio"), true, &channels, 0);
        assert!(!hub.latest().0.throttle_hold);
        // The keyboard's toggle is not undone while the switch stays put.
        hub.toggle_throttle_hold();
        radio.feed(&hub, Some("Radio"), true, &channels, 0);
        assert!(hub.latest().0.throttle_hold);
        // The reset button, pressed: back on the pad, disarmed.
        radio.feed(&hub, Some("Radio"), true, &channels, 0b100);
        assert!(!hub.latest().0.arm_switch);
    }
}
