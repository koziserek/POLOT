//! The hardware-in-the-loop bridge against a real board: a craft sitting
//! level, stepped in real time at 1 kHz for three seconds. Needs a
//! Betaflight board with a hardware-in-the-loop build plugged in, so it is
//! run by hand:
//!     cargo test -p polot-runtime --test hitl_board -- --ignored --nocapture
//! With POLOT_TEST_STICKS=1 the sticks the board reports go to an input
//! hub too, as in the game, and are printed.

#![cfg(any(target_os = "linux", windows))]

use std::time::{Duration, Instant};

use polot_core::glam::Vec3;
use polot_core::{Controls, FcInput, FlightController, GpsReading, Reading, State};
use polot_runtime::{BetaflightHitl, InputHub};

#[test]
#[ignore = "needs a flight controller with a hardware-in-the-loop build"]
fn a_board_keeps_up_at_a_kilohertz() {
    // POLOT_TEST_STICKS=1: the sticks asked for too, as in the game.
    let hub = std::env::var_os("POLOT_TEST_STICKS").map(|_| std::sync::Arc::new(InputHub::default()));
    let mut fc = BetaflightHitl::launch(None, hub.clone(), 4).expect("the board");
    let controls = Controls::default();
    let state = State { accel_body: Vec3::new(0.0, 9.80665, 0.0), ..State::default() };
    let dt = 0.001;
    let start = Instant::now();
    let (mut steps, mut missed, mut answers, mut age_total, mut age_max) = (0, 0, 0, 0u64, 0);
    let mut late = Duration::ZERO;
    for i in 0..3000u32 {
        let due = start + Duration::from_millis(i as u64);
        while Instant::now() < due {
            std::hint::spin_loop();
        }
        late = late.max(Instant::now() - due);
        fc.step(&FcInput {
            controls: &controls,
            imu: Reading { gyro: Vec3::ZERO, accel: Vec3::new(0.0, 9.80665, 0.0) },
            noise: polot_core::SensorNoise::default(),
            vibration_reference: 3400.0,
            state: &state,
            on_ground: true,
            airspeed: 0.0,
            time: i as f64 * dt as f64,
            dt,
            level: false,
            range: None,
            flow: None,
            gps: GpsReading::default(),
        });
        if let Some(link) = fc.take_link_stats() {
            steps += link.steps;
            missed += link.missed;
            answers += link.answers;
            age_total += link.answer_age_total_us;
            age_max = age_max.max(link.answer_age_max_us);
        }
    }
    let status = fc.status();
    println!(
        "{answers} answers; the motors flown {:.2} ms behind the sensors on average, {:.2} ms at worst",
        age_total as f64 / answers.max(1) as f64 / 1000.0,
        age_max as f64 / 1000.0
    );
    if let Some(hub) = &hub {
        let (input, _) = hub.latest();
        println!("sticks from the board: throttle {:.2} roll {:.2} pitch {:.2} yaw {:.2}, device {:?}",
            input.throttle, input.roll, input.pitch, input.yaw, hub.device());
    }
    println!(
        "{steps} steps, {missed} without a fresh answer ({:.1}%); worst step start {late:?} late; status {status:?}",
        100.0 * missed as f64 / steps as f64
    );
    assert_eq!(status.armed, Some(false));
    assert!(!status.message.contains("does not answer"), "{}", status.message);
    assert!(!status.mode.is_empty(), "the flight mode never came");
}
