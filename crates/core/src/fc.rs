//! The seam between the airframe and whatever is flying it.

use crate::control::{mix, Controls, RateController, Rates};
use crate::dynamics::State;
use crate::params::{DroneParams, PerRotor, MAX_ROTORS};
use crate::sensors::Reading;

/// Everything a flight controller gets to see on one step.
pub struct FcInput<'a> {
    pub controls: &'a Controls,
    /// What the gyro and accelerometer report this step (noisy).
    pub imu: Reading,
    /// True state of the airframe, for whatever the IMU doesn't cover
    /// (attitude, altitude, velocity).
    pub state: &'a State,
    pub on_ground: bool,
    /// Simulated time at the start of this step, s.
    pub time: f64,
    /// Step length, s.
    pub dt: f32,
}

/// Health of the link to an out-of-process flight controller, accumulated
/// since the last call to [`FlightController::take_link_stats`].
#[derive(Clone, Copy, Debug, Default)]
pub struct FcLinkStats {
    pub steps: u32,
    /// Steps for which the controller sent no fresh motor outputs, so the
    /// previous ones were reused.
    pub missed: u32,
}

/// Turns pilot input and sensor readings into an ESC signal for each rotor
/// (0..1: the fraction of battery voltage driving the motor), in the order
/// of the airframe's [`DroneParams::motors`].
pub trait FlightController: Send {
    fn step(&mut self, input: &FcInput) -> PerRotor;
    fn reset(&mut self);
    /// Short label for the HUD.
    fn name(&self) -> &str;
    /// Link health since the last call, for controllers that live outside
    /// the sim loop. In-process controllers have none.
    fn take_link_stats(&mut self) -> Option<FcLinkStats> {
        None
    }
}

/// The simple acro controller that ships with the core: rates, PID, mixer.
/// No external dependencies, fully deterministic.
pub struct BuiltinFc {
    pub rates: Rates,
    pub pid: RateController,
    params: DroneParams,
}

impl BuiltinFc {
    pub fn new(params: DroneParams) -> Self {
        // The rates and gains are the racer's. Another airframe turns as
        // fast as it is built to, and its gains go with how hard its rotors
        // can turn it and how quickly they answer.
        let racer = DroneParams::default();
        let mut rates = Rates::default();
        let slower = params.max_rate / racer.max_rate;
        for axis in [&mut rates.roll, &mut rates.pitch, &mut rates.yaw] {
            axis.center *= slower;
            axis.max *= slower;
        }
        let mut pid = RateController::default();
        let weaker = racer.authority() / params.authority();
        let quicker = (racer.motor_lag() / params.motor_lag()).min(1.0);
        for (gains, weaker) in pid.gains.iter_mut().zip(weaker.to_array()) {
            gains.p *= weaker * quicker;
            gains.i *= weaker * quicker * quicker;
            gains.d *= weaker;
        }
        Self { rates, pid, params }
    }
}

impl FlightController for BuiltinFc {
    fn step(&mut self, input: &FcInput) -> PerRotor {
        let c = input.controls;
        if !c.armed {
            self.pid.reset();
            return [0.0; MAX_ROTORS];
        }
        if input.on_ground && c.throttle < 0.03 {
            self.pid.reset_integral();
        }
        let setpoint = self.rates.body_setpoint(c);
        let demand = self.pid.update(setpoint, input.imu.gyro, input.dt);
        // The mixer works in thrust; thrust goes roughly with the square of
        // the ESC signal.
        mix(&self.params, c.throttle, demand).map(f32::sqrt)
    }

    fn reset(&mut self) {
        self.pid.reset();
    }

    fn name(&self) -> &str {
        "built-in"
    }
}
