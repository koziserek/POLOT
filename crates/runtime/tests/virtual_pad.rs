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

/// The two tests' pads must not be found by one another's readers.
static ONE_AT_A_TIME: Mutex<()> = Mutex::new(());

#[test]
#[ignore = "needs /dev/uinput"]
fn gamepad_arms_and_flies() {
    let _alone = ONE_AT_A_TIME.lock().unwrap_or_else(|e| e.into_inner());
    let mut keys = AttributeSet::<KeyCode>::new();
    keys.insert(KeyCode::BTN_SOUTH);
    keys.insert(KeyCode::BTN_EAST);
    let mut builder = VirtualDevice::builder()
        .unwrap()
        .name("polot test pad")
        .with_keys(&keys)
        .unwrap();
    for code in [Abs::ABS_X, Abs::ABS_Y, Abs::ABS_RX, Abs::ABS_RY] {
        let setup = UinputAbsSetup::new(code, AbsInfo::new(0, -32768, 32767, 0, 0, 0));
        builder = builder.with_absolute_axis(&setup).unwrap();
    }
    let mut pad = builder.build().unwrap();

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

/// With the Boxer's layout channel 9 arms (its switch SE, the radio's first
/// button) and channel 5 (SA) does not; with the usual one channel 5 does.
#[test]
#[ignore = "needs /dev/uinput"]
fn a_radio_arms_on_its_layouts_channel() {
    let _alone = ONE_AT_A_TIME.lock().unwrap_or_else(|e| e.into_inner());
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
