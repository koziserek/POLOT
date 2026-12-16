//! The threads reading the sticks stop promptly when told to, as the game
//! does before it unloads the library: one still asleep in it then woke up in
//! unloaded code and crashed the game as it closed.
//! (A test file of its own: stopping them is for good, for the process.)

use polot_runtime::{spawn_device_reader, stop_device_readers, InputHub};
use std::sync::Arc;
use std::time::{Duration, Instant};

#[test]
fn the_stick_readers_stop_when_told() {
    let hub = Arc::new(InputHub::default());
    let started = spawn_device_reader(&hub);
    // Let them get into their wait for a device.
    std::thread::sleep(Duration::from_millis(300));
    let asked = Instant::now();
    stop_device_readers();
    let took = asked.elapsed();
    assert!(took < Duration::from_millis(900), "the readers took {took:?} to stop (started: {started})");
    // None is started afterwards, even with the hub still there.
    assert!(!spawn_device_reader(&hub));
}
