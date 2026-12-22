//! Direct stick input on Linux: a thread blocked on the device's event node,
//! woken by the kernel the moment a USB report arrives.

use std::sync::{Arc, Weak};
use std::thread;
use std::time::Duration;

use evdev::{AbsoluteAxisCode as Abs, Device, EventSummary, KeyCode};

use crate::input::{ArmControl, InputHub, InputMap, MAX_RAW_BUTTONS};

const GAMEPAD_DEADZONE: f32 = 0.05;
/// BTN_JOYSTICK up to (not including) BTN_DIGI: joystick and gamepad buttons.
const JOYSTICK_BUTTONS: std::ops::Range<u16> = 0x120..0x140;

pub fn spawn(hub: &Arc<InputHub>) {
    let hub = Arc::downgrade(hub);
    let thread = thread::Builder::new()
        .name("polot-input".into())
        .spawn(move || {
            // Stick reports should reach the sim without queueing behind other work.
            crate::sched::make_responsive();
            // Runs until the hub is gone (or the game is closing),
            // reconnecting across unplugs.
            while let Some(map) = hub.upgrade().map(|h| h.map()) {
                if crate::readers_stopping() {
                    break;
                }
                // With the radio receiver chosen, no joystick is read.
                match find_device(&map.device).filter(|_| map.takes_joystick()) {
                    Some(device) => read(device, &hub),
                    None => crate::reader_nap(Duration::from_secs(1)),
                }
            }
        })
        .expect("spawn input thread");
    crate::keep_reader(thread);
}

/// How a device's axes map onto the four sticks.
#[derive(Clone, Copy, PartialEq)]
enum Layout {
    /// Two self-centring sticks, mode 2: left = throttle/yaw, right = pitch/roll.
    Gamepad,
    /// RC transmitter over USB: axes are channels in AETR order. Channel 5
    /// arms, or the one the radio layout chosen has
    /// (`InputMap::usual_arm_channel`), and so does the radio's first button (where OpenTX and EdgeTX
    /// put a switch that is not on one of the axis channels).
    Radio,
}

/// Names under which RC transmitters show up as USB joysticks. They report
/// the same button codes as a gamepad, so the buttons alone can't tell.
const RADIO_NAMES: [&str; 9] = [
    "opentx", "edgetx", "radiomaster", "frsky", "taranis", "jumper", "betafpv", "tbs ", "flysky",
];

fn layout_of(device: &Device) -> Layout {
    let name = device.name().unwrap_or("").to_lowercase();
    let pad_buttons = device
        .supported_keys()
        .is_some_and(|k| k.contains(KeyCode::BTN_SOUTH));
    // Gamepads have a d-pad as a hat; radios have plain channels only.
    let hat = device
        .supported_absolute_axes()
        .is_some_and(|a| a.contains(Abs::ABS_HAT0X));
    let slider = device
        .supported_absolute_axes()
        .is_some_and(|a| a.contains(Abs::ABS_THROTTLE));
    if RADIO_NAMES.iter().any(|r| name.contains(r)) || !pad_buttons || (slider && !hat) {
        Layout::Radio
    } else {
        Layout::Gamepad
    }
}

/// The names of the stick devices plugged in, for choosing among.
pub fn device_names() -> Vec<String> {
    let mut names: Vec<String> = evdev::enumerate()
        .map(|(_, d)| d)
        .filter(is_stick_device)
        .filter_map(|d| d.name().map(str::to_owned))
        .collect();
    names.dedup();
    names
}

/// The stick device to fly with: the one named `wanted` if it is there.
/// Otherwise a radio wins over a gamepad: Steam, while it runs, adds a
/// pretend gamepad that mirrors the radio with the sticks rearranged, and
/// which of the two is listed first is a matter of chance.
fn find_device(wanted: &str) -> Option<Device> {
    let mut found: Vec<Device> = evdev::enumerate()
        .map(|(_, d)| d)
        .filter(is_stick_device)
        .collect();
    let named = found
        .iter()
        .position(|d| !wanted.is_empty() && d.name() == Some(wanted));
    let radio = found.iter().position(|d| layout_of(d) == Layout::Radio);
    if found.is_empty() {
        None
    } else {
        Some(found.swap_remove(named.or(radio).unwrap_or(0)))
    }
}

/// Sleep until `device` has a report or a fifth of a second has passed:
/// true if it has one. The pause lets a change of the chosen device be
/// noticed while this one lies untouched.
fn wait_for_report(device: &Device) -> bool {
    use std::os::fd::AsRawFd;
    let mut fd = libc::pollfd {
        fd: device.as_raw_fd(),
        events: libc::POLLIN,
        revents: 0,
    };
    // SAFETY: one valid pollfd.
    unsafe { libc::poll(&mut fd, 1, 200) != 0 }
}

fn is_stick_device(d: &Device) -> bool {
    {
        let sticks = d
            .supported_absolute_axes()
            .is_some_and(|a| a.contains(Abs::ABS_X) && a.contains(Abs::ABS_Y));
        // Joystick/gamepad buttons tell real sticks apart from tablets and
        // touchpads, which also report ABS_X/ABS_Y.
        let buttons = d
            .supported_keys()
            .is_some_and(|k| k.iter().any(|k| JOYSTICK_BUTTONS.contains(&k.0)));
        sticks && buttons
    }
}

struct Axis {
    code: Abs,
    min: f32,
    span: f32,
    /// -1..1
    value: f32,
}

fn read(mut device: Device, hub: &Weak<InputHub>) {
    let name = device.name().unwrap_or("unknown device").to_owned();
    let layout = layout_of(&device);
    // A radio's first button: a switch, so held down while it is on.
    let arm_button = device
        .supported_keys()
        .and_then(|k| k.iter().find(|k| JOYSTICK_BUTTONS.contains(&k.0)))
        .filter(|_| layout == Layout::Radio);
    let arm_button_on = arm_button
        .is_some_and(|b| device.get_key_state().is_ok_and(|keys| keys.contains(b)));

    // Axes in code order, which for a radio is channel order.
    let Ok(info) = device.get_absinfo() else {
        return;
    };
    let mut axes: Vec<Axis> = info
        .map(|(code, i)| {
            let (min, max) = (i.minimum() as f32, i.maximum() as f32);
            let span = (max - min).max(1.0);
            Axis {
                code,
                min,
                span,
                value: (i.value() as f32 - min) / span * 2.0 - 1.0,
            }
        })
        .collect();
    axes.sort_by_key(|a| a.code.0);

    // The device's joystick buttons in the order of their codes: that is
    // their numbering in a mapping of the pilot's own.
    let mut buttons: Vec<KeyCode> = device
        .supported_keys()
        .map(|k| k.iter().filter(|k| JOYSTICK_BUTTONS.contains(&k.0)).collect())
        .unwrap_or_default();
    buttons.sort_by_key(|b| b.0);
    buttons.truncate(MAX_RAW_BUTTONS);
    let mut pressed: u32 = 0;
    if let Ok(keys) = device.get_key_state() {
        for (i, b) in buttons.iter().enumerate() {
            if keys.contains(*b) {
                pressed |= 1 << i;
            }
        }
    }

    // Position of the arm switch on an axis when last looked at.
    let mut arm_channel = None;
    let mut hold_channel = None;
    match hub.upgrade() {
        Some(hub) => {
            hub.set_device(Some(name.clone()));
            let map = hub.map();
            publish(&hub, &map, layout, &axes, pressed, &mut arm_channel, &mut hold_channel);
            if map.custom {
                if let ArmControl::HeldButton(i) = map.arm {
                    hub.set_arm_switch(pressed & (1 << i) != 0);
                }
            } else if arm_button_on {
                hub.set_arm_switch(true);
            }
        }
        None => return,
    }

    loop {
        // Sleeps until the kernel has a report for us, looking up now and
        // then for a change of device.
        let ready = wait_for_report(&device);
        if crate::readers_stopping() {
            return;
        }
        let Some(hub) = hub.upgrade() else { return };
        let map = hub.map();
        if !map.takes_joystick()
            || (!map.device.is_empty() && map.device != name && device_names().contains(&map.device))
        {
            // Another device has been chosen: let go of this one.
            hub.set_device(None);
            return;
        }
        if hub.device().is_none() {
            // The receiver had the say and has gone quiet, or was unchosen.
            hub.set_device(Some(name.clone()));
        }
        if !ready {
            continue;
        }
        let events = device.fetch_events().map(|e| e.collect::<Vec<_>>());
        let Ok(events) = events else {
            hub.set_device(None);
            return;
        };
        for event in events {
            match event.destructure() {
                EventSummary::AbsoluteAxis(_, code, raw) => {
                    if let Some(a) = axes.iter_mut().find(|a| a.code == code) {
                        a.value = (raw as f32 - a.min) / a.span * 2.0 - 1.0;
                    }
                }
                EventSummary::Key(_, code, state @ (0 | 1)) => {
                    let index = buttons.iter().position(|b| *b == code);
                    if let Some(i) = index {
                        pressed = (pressed & !(1 << i)) | ((state as u32) << i);
                    }
                    if map.custom {
                        match map.arm {
                            ArmControl::HeldButton(i) if index == Some(i) => {
                                hub.set_arm_switch(state == 1)
                            }
                            ArmControl::PushButton(i) if index == Some(i) && state == 1 => {
                                hub.toggle_arm_switch()
                            }
                            _ => {}
                        }
                        if state == 1 && index.is_some() && index == map.reset_button {
                            hub.request_reset();
                        }
                    } else if Some(code) == arm_button {
                        hub.set_arm_switch(state == 1)
                    } else if layout == Layout::Gamepad && state == 1 {
                        match code {
                            KeyCode::BTN_SOUTH => hub.toggle_arm_switch(),
                            KeyCode::BTN_EAST => hub.request_reset(),
                            _ => {}
                        }
                    }
                }
                _ => {}
            }
        }
        publish(&hub, &map, layout, &axes, pressed, &mut arm_channel, &mut hold_channel);
    }
}

fn publish(
    hub: &InputHub,
    map: &InputMap,
    layout: Layout,
    axes: &[Axis],
    pressed: u32,
    arm_channel: &mut Option<bool>,
    hold_channel: &mut Option<bool>,
) {
    hub.set_raw(axes.iter().map(|a| a.value), pressed);
    if map.custom {
        let axis = |i: usize| axes.get(i).map_or(0.0, |a| a.value);
        let [throttle, roll, pitch, yaw] = map.sticks(axis);
        hub.set_sticks(throttle, roll, pitch, yaw);
        // Acts when the switch moves, not continuously, so that the
        // keyboard can still arm.
        if let Some(on) = map.arm_axis(axis) {
            if *arm_channel != Some(on) {
                *arm_channel = Some(on);
                hub.set_arm_switch(on);
            }
        }
        // The same for the throttle hold, so that its key still works.
        if let Some(on) = map.hold_axis(axis) {
            if *hold_channel != Some(on) {
                *hold_channel = Some(on);
                hub.set_throttle_hold(on);
            }
        }
        return;
    }
    let by_code = |code: Abs| {
        axes.iter()
            .find(|a| a.code == code)
            .map_or(0.0, |a| a.value)
    };
    let channel = |i: usize| axes.get(i).map_or(0.0, |a| a.value);
    match layout {
        Layout::Gamepad => hub.set_sticks(
            // Pushing a stick away reads negative. Throttle spans the whole
            // travel: bottom = 0, centre = 50 %, top = 100 %.
            (1.0 - by_code(Abs::ABS_Y)) * 0.5,
            deadzone(by_code(Abs::ABS_RX)),
            deadzone(-by_code(Abs::ABS_RY)),
            deadzone(by_code(Abs::ABS_X)),
        ),
        Layout::Radio => {
            hub.set_sticks((channel(2) + 1.0) * 0.5, channel(0), channel(1), channel(3));
            // The channel the radio layout arms on, if the radio has it as
            // an axis (EdgeTX has eight; its channel 9 is the first button,
            // see `read`). Acts when the channel changes, not continuously,
            // so that a radio with nothing on it can still be armed from
            // the keyboard.
            if axes.len() > map.usual_arm_channel {
                let on = channel(map.usual_arm_channel) > 0.0;
                if *arm_channel != Some(on) {
                    *arm_channel = Some(on);
                    hub.set_arm_switch(on);
                }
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
