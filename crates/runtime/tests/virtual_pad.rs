//! End-to-end input test with a virtual gamepad. Needs write access to
//! /dev/uinput, so it is opt-in: `cargo test -p polot-runtime -- --ignored`
#![cfg(target_os = "linux")]

use std::sync::{Arc, Mutex};
use std::thread::sleep;
use std::time::{Duration, Instant};

use polot_core::glam::Vec3;
use polot_core::Sim;
use polot_runtime::{spawn_device_reader, InputHub, InputMap, Runtime};
use evdev::uinput::VirtualDevice;
use evdev::{
    AbsInfo, AbsoluteAxisCode as Abs, AttributeSet, EventType, InputEvent, KeyCode, UinputAbsSetup,
};

fn abs(code: Abs, value: i32) -> InputEvent {
    InputEvent::new(EventType::ABSOLUTE.0, code.0, value)
}

fn key(code: KeyCode, value: i32) -> InputEvent {
    InputEvent::new(EventType::KEY.0, code.0, value)
}

/// A radio as EdgeTX shows itself: channels 1 to 8 as axes, 9 as a button.
fn virtual_radio(name: &str) -> VirtualDevice {
    let mut keys = AttributeSet::<KeyCode>::new();
    keys.insert(KeyCode::BTN_TRIGGER);
    let mut builder = VirtualDevice::builder().unwrap().name(name).with_keys(&keys).unwrap();
    for code in 0..8 {
        let setup = UinputAbsSetup::new(Abs(code), AbsInfo::new(1024, 0, 2047, 0, 0, 0));
        builder = builder.with_absolute_axis(&setup).unwrap();
    }
    builder.build().unwrap()
}

fn virtual_pad(name: &str) -> VirtualDevice {
    let mut keys = AttributeSet::<KeyCode>::new();
    keys.insert(KeyCode::BTN_SOUTH);
    keys.insert(KeyCode::BTN_EAST);
    let mut builder = VirtualDevice::builder()
        .unwrap()
        .name(name)
        .with_keys(&keys)
        .unwrap();
    for code in [Abs::ABS_X, Abs::ABS_Y, Abs::ABS_RX, Abs::ABS_RY] {
        let setup = UinputAbsSetup::new(code, AbsInfo::new(0, -32768, 32767, 0, 0, 0));
        builder = builder.with_absolute_axis(&setup).unwrap();
    }
    builder.build().unwrap()
}

/// The two tests' pads must not be found by one another's readers.
static ONE_AT_A_TIME: Mutex<()> = Mutex::new(());

/// These tests are about joysticks: a flight controller that happens to be
/// plugged in is not to be opened and put into passthrough to its receiver.
/// (Called with `ONE_AT_A_TIME` held.)
fn no_receiver() {
    std::env::set_var("POLOT_RECEIVER", "off");
}

#[test]
#[ignore = "needs /dev/uinput"]
fn gamepad_arms_and_flies() {
    let _alone = ONE_AT_A_TIME.lock().unwrap_or_else(|e| e.into_inner());
    no_receiver();
    let mut pad = virtual_pad("polot test pad");

    let hub = Arc::new(InputHub::default());
    spawn_device_reader(&hub);
    let rt = Runtime::start(Sim::default(), hub.clone(), Vec3::ZERO, 0.0);

    let until = Instant::now() + Duration::from_secs(5);
    while hub.device().is_none() {
        assert!(Instant::now() < until, "virtual pad was never picked up");
        sleep(Duration::from_millis(50));
    }
    assert_eq!(hub.device().as_deref(), Some("polot test pad"));

    // Centred left stick is 50 % throttle: the arm switch must not arm yet.
    pad.emit(&[key(KeyCode::BTN_SOUTH, 1), key(KeyCode::BTN_SOUTH, 0)])
        .unwrap();
    sleep(Duration::from_millis(50));
    assert!(!rt.snapshot().armed);

    // Stick down: arms. Measure how long a stick move takes to reach the sim.
    pad.emit(&[abs(Abs::ABS_Y, 32767)]).unwrap();
    sleep(Duration::from_millis(50));
    assert!(rt.snapshot().armed);

    let sent = Instant::now();
    pad.emit(&[abs(Abs::ABS_Y, -32768)]).unwrap();
    while rt.snapshot().input.throttle < 0.99 {
        assert!(
            sent.elapsed() < Duration::from_millis(100),
            "input never arrived"
        );
        std::hint::spin_loop();
    }
    let latency = sent.elapsed();
    println!("stick event -> sim step: {latency:?}");
    assert!(latency < Duration::from_millis(5));

    sleep(Duration::from_millis(500));
    assert!(rt.snapshot().state.position.y > 1.0);

    // B resets and disarms.
    pad.emit(&[key(KeyCode::BTN_EAST, 1), key(KeyCode::BTN_EAST, 0)])
        .unwrap();
    sleep(Duration::from_millis(50));
    let s = rt.snapshot();
    assert!(!s.armed && s.state.position.y < 0.1);
}

/// While a board flies the craft (hardware in the loop) its radio's sticks
/// are the sim's: a pad plugged in as well writes nothing over them, and
/// flies again once the board lets go.
#[test]
#[ignore = "needs /dev/uinput"]
fn a_pad_keeps_off_the_sticks_while_a_board_flies_and_has_them_back_after() {
    let _alone = ONE_AT_A_TIME.lock().unwrap_or_else(|e| e.into_inner());
    no_receiver();
    let mut pad = virtual_pad("polot quiet pad");
    let hub = Arc::new(InputHub::default());
    hub.set_map(InputMap { device: "polot quiet pad".into(), ..InputMap::default() });
    spawn_device_reader(&hub);
    let until = Instant::now() + Duration::from_secs(5);
    while hub.device().as_deref() != Some("polot quiet pad") {
        assert!(Instant::now() < until, "virtual pad was never picked up");
        sleep(Duration::from_millis(50));
    }
    pad.emit(&[abs(Abs::ABS_RX, 32767)]).unwrap();
    sleep(Duration::from_millis(50));
    assert!(hub.latest().0.roll > 0.9);

    // The board takes over, armed, its radio's roll stick to the left.
    hub.set_device(Some(polot_runtime::betaflight_hitl::DEVICE.into()));
    hub.set_sticks(0.3, -0.5, 0.0, 0.0);
    hub.set_arm_switch(true);
    // The pad's stick moved, A (arm) and B (reset) pressed: none of it heard.
    pad.emit(&[abs(Abs::ABS_RX, -32768)]).unwrap();
    pad.emit(&[key(KeyCode::BTN_SOUTH, 1), key(KeyCode::BTN_SOUTH, 0)]).unwrap();
    pad.emit(&[key(KeyCode::BTN_EAST, 1), key(KeyCode::BTN_EAST, 0)]).unwrap();
    sleep(Duration::from_millis(100));
    let (input, _) = hub.latest();
    assert_eq!((input.throttle, input.roll), (0.3, -0.5), "the pad wrote over the board's sticks");
    assert!(input.arm_switch, "the pad's buttons disarmed or reset the craft");
    assert_eq!(hub.device().as_deref(), Some(polot_runtime::betaflight_hitl::DEVICE));

    // The board lets go: the pad flies again, its stick where it now is,
    // without waiting for it to move.
    hub.set_device(None);
    let until = Instant::now() + Duration::from_secs(2);
    while hub.device().as_deref() != Some("polot quiet pad") {
        assert!(Instant::now() < until, "the pad did not take the sticks back");
        sleep(Duration::from_millis(20));
    }
    sleep(Duration::from_millis(20));
    assert!(hub.latest().0.roll < -0.9);
}

/// Two pads of the same make: each player gets one of them; one pulled out
/// fails safe for its player alone, and is not made up for with the other's.
#[test]
#[ignore = "needs /dev/uinput"]
fn two_players_never_share_a_pad() {
    let _alone = ONE_AT_A_TIME.lock().unwrap_or_else(|e| e.into_inner());
    no_receiver();
    let mut pads = vec![virtual_pad("polot twin pad"), virtual_pad("polot twin pad")];
    // Until the system has made them readable.
    sleep(Duration::from_millis(500));
    let hubs = [Arc::new(InputHub::default()), Arc::new(InputHub::default())];
    for (i, hub) in hubs.iter().enumerate() {
        hub.set_seat(i as u8 + 1);
        hub.set_map(InputMap { device: "polot twin pad".into(), ..InputMap::default() });
        spawn_device_reader(hub);
    }
    let until = Instant::now() + Duration::from_secs(5);
    while hubs.iter().any(|h| h.device().is_none()) {
        assert!(Instant::now() < until, "a player was left without a pad");
        sleep(Duration::from_millis(20));
    }
    let rolls = || [hubs[0].latest().0.roll, hubs[1].latest().0.roll];
    pads[0].emit(&[abs(Abs::ABS_RX, 32767)]).unwrap();
    sleep(Duration::from_millis(50));
    let first = rolls().iter().position(|&r| r > 0.9).expect("nobody has the first pad");
    assert!(rolls()[1 - first].abs() < 0.1, "both read the first pad");
    pads[1].emit(&[abs(Abs::ABS_RX, -32768)]).unwrap();
    sleep(Duration::from_millis(50));
    assert!(rolls()[first] > 0.9 && rolls()[1 - first] < -0.9);

    // The first pad unplugged: its player is left without for good.
    drop(pads.remove(0));
    sleep(Duration::from_millis(1500));
    assert_eq!(hubs[first].device(), None);
    assert_eq!(rolls()[first], 0.0);
    assert!(rolls()[1 - first] < -0.9, "the other player lost theirs too");

    // Plugged in again: it is found again.
    let _back = virtual_pad("polot twin pad");
    let until = Instant::now() + Duration::from_secs(5);
    while hubs[first].device().is_none() {
        assert!(Instant::now() < until, "the pad was not found again");
        sleep(Duration::from_millis(20));
    }
}

/// With the Boxer's layout channel 9 arms (its switch SE, the radio's first
/// button) and channel 5 (SA) does not; with the usual one channel 5 does.
#[test]
#[ignore = "needs /dev/uinput"]
fn a_radio_arms_on_its_layouts_channel() {
    let _alone = ONE_AT_A_TIME.lock().unwrap_or_else(|e| e.into_inner());
    no_receiver();
    let mut radio = virtual_radio("EdgeTX polot test radio");
    let channel_5 = Abs(4);
    for (usual_arm_channel, arms_on_5) in [(8, false), (4, true)] {
        radio.emit(&[abs(channel_5, 0), key(KeyCode::BTN_TRIGGER, 0)]).unwrap();
        let hub = Arc::new(InputHub::default());
        hub.set_map(InputMap { usual_arm_channel, ..InputMap::default() });
        spawn_device_reader(&hub);
        let until = Instant::now() + Duration::from_secs(5);
        while hub.device().is_none() {
            assert!(Instant::now() < until, "the radio was never picked up");
            sleep(Duration::from_millis(20));
        }
        assert_eq!(hub.device().as_deref(), Some("EdgeTX polot test radio"));
        let armed = || {
            sleep(Duration::from_millis(50));
            hub.latest().0.arm_switch
        };
        assert!(!armed());
        radio.emit(&[abs(channel_5, 2047)]).unwrap();
        assert_eq!(armed(), arms_on_5, "channel 5 high, arming on channel {}", usual_arm_channel + 1);
        radio.emit(&[abs(channel_5, 0)]).unwrap();
        assert!(!armed());
        radio.emit(&[key(KeyCode::BTN_TRIGGER, 1)]).unwrap();
        assert!(armed(), "channel 9 arms");
        if !arms_on_5 {
            radio.emit(&[abs(channel_5, 2047)]).unwrap();
            radio.emit(&[abs(channel_5, 0)]).unwrap();
            assert!(armed(), "channel 5 leaves it armed");
        }
        radio.emit(&[key(KeyCode::BTN_TRIGGER, 0)]).unwrap();
        assert!(!armed());
    }
}
