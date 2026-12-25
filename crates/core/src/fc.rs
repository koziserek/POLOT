//! The seam between the airframe and whatever is flying it.

use crate::control::{mix, Controls, FlightMode, RateController, Rates};
use crate::dynamics::State;
use crate::params::{DroneParams, PerRotor, Surfaces, AILERON, ELEVATOR, MAX_ROTORS, MAX_SURFACES, RUDDER, SPOILER};
use crate::gps::GpsReading;
use crate::sensors::{Reading, SensorNoise};

/// Everything a flight controller gets to see on one step.
pub struct FcInput<'a> {
    pub controls: &'a Controls,
    /// What the gyro and accelerometer report this step (noisy).
    pub imu: Reading,
    /// How noisy and shaken they are (`imu` is the result), and the rotor
    /// speed at which a rotor shakes them by the nominal amount
    /// (`Disturbances::vibration_reference`), for a controller that makes
    /// its own sensor readings at its own rate.
    pub noise: SensorNoise,
    pub vibration_reference: f32,
    /// True state of the airframe, for whatever the IMU doesn't cover
    /// (attitude, altitude, velocity).
    pub state: &'a State,
    pub on_ground: bool,
    /// Speed through the air along the nose, m/s: what a pitot tube reads.
    pub airspeed: f32,
    /// Simulated time at the start of this step, s.
    pub time: f64,
    /// Step length, s.
    pub dt: f32,
    /// The tutor asks for self-levelling: the roll and pitch stick set an
    /// angle of bank, not a rate, and centred sticks bring the craft level.
    /// Only the built-in controller heeds it.
    pub level: bool,
    /// A fresh reading of the downward rangefinder, on the steps it makes
    /// one (100 times a second); `None` in between.
    pub range: Option<crate::rangefinder::Range>,
    /// A fresh reading of the downward optical flow sensor, on the steps
    /// it makes one (50 times a second); `None` in between.
    pub flow: Option<crate::optical_flow::FlowReading>,
    /// What the GPS receiver reports (see `Sim::gps`), for the flight
    /// controllers that navigate by it.
    pub gps: GpsReading,
}

/// In horizon mode, how far out the roll or pitch stick is when levelling
/// starts to give way to plain rates, and where it has gone altogether.
const HORIZON_FROM: f32 = 0.35;
const HORIZON_TO: f32 = 0.75;

/// Bank at full stick when self-levelling, degrees.
pub const LEVEL_MAX_TILT: f32 = 30.0;

/// Health of the link to an out-of-process flight controller, accumulated
/// since the last call to [`FlightController::take_link_stats`].
#[derive(Clone, Copy, Debug, Default)]
pub struct FcLinkStats {
    pub steps: u32,
    /// Steps for which the controller sent no fresh motor outputs, so the
    /// previous ones were reused.
    pub missed: u32,
    /// For a controller that says so: how old the sensor readings its
    /// answers were made from were when they were flown, summed over the
    /// answers, and the oldest, us.
    pub answer_age_total_us: u64,
    pub answers: u32,
    pub answer_age_max_us: u32,
}

/// What a flight controller says of itself: whether it has armed, which
/// is not always what the pilot's arm switch says (a firmware may refuse
/// to arm, or be armed by a ground station), its flight mode, and its
/// latest complaint.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct FcStatus {
    /// Armed as the controller itself has it; `None` when it does not say,
    /// or has not said yet.
    pub armed: Option<bool>,
    /// Its flight mode in its own words ("ACRO", "MISSION"), or empty.
    pub mode: String,
    /// The latest warning it gave, such as why it will not arm ("Arming
    /// denied: ...", Betaflight's arming disable flags), or empty.
    pub message: String,
    /// The waypoint of its mission it is flying to, while it flies one.
    pub waypoint: Option<Waypoint>,
}

/// A firmware's active mission waypoint.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Waypoint {
    /// Its number in the mission, if the firmware said.
    pub seq: Option<u16>,
    /// Where it is, in the map's coordinates (X east, Y up, -Z north).
    pub position: glam::Vec3,
}

/// What a flight controller puts out on one step.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Outputs {
    /// An ESC signal for each rotor (0..1: the fraction of battery voltage
    /// driving the motor), in the order of the airframe's
    /// [`DroneParams::motors`].
    pub motors: PerRotor,
    /// Where the control surfaces are, each -1..1. Unused on a multirotor.
    pub surfaces: Surfaces,
}

impl Outputs {
    pub const OFF: Outputs = Outputs { motors: [0.0; MAX_ROTORS], surfaces: [0.0; MAX_SURFACES] };
}

impl From<PerRotor> for Outputs {
    fn from(motors: PerRotor) -> Self {
        Outputs { motors, ..Outputs::OFF }
    }
}

/// Turns pilot input and sensor readings into motor signals and control
/// surface positions.
pub trait FlightController: Send {
    fn step(&mut self, input: &FcInput) -> Outputs;
    fn reset(&mut self);
    /// Short label for the HUD.
    fn name(&self) -> &str;
    /// Link health since the last call, for controllers that live outside
    /// the sim loop. In-process controllers have none.
    fn take_link_stats(&mut self) -> Option<FcLinkStats> {
        None
    }
    /// Whether a craft left to this controller with centred sticks is flown
    /// by something else (a mission, a ground station). The built-in one is
    /// not: the sim helps it hover when the pilot only watches.
    fn takes_orders_from_elsewhere(&self) -> bool {
        true
    }
    /// Called instead of `step` while the sim is paused, at its rate: a
    /// controller with a life of its own can tell it so.
    fn hold(&mut self) {}
    /// Whether it has turned the motors backwards itself (Betaflight's flip
    /// over after crash, on a board in the loop): its outputs are flown
    /// with the props reversed, as the sim's own turtle mode does.
    fn motors_reversed(&self) -> bool {
        false
    }
    /// Told after a step in which the sim's turtle mode drove the motors
    /// and the controller, shown a disarmed craft, kept out of it: whether
    /// the craft is armed. For one that reports its arming from what it is
    /// shown.
    fn motors_taken(&mut self, _armed: bool) {}
    /// Its own idea of whether it is armed, its mode and its latest warning.
    /// One that does not say leaves the pilot's arm switch to stand for it.
    fn status(&self) -> FcStatus {
        FcStatus::default()
    }
}

/// The simple acro controller that ships with the core: rates, PID, mixer.
/// No external dependencies, fully deterministic.
pub struct BuiltinFc {
    pub rates: Rates,
    pub pid: RateController,
    params: DroneParams,
    /// Elevator the plane has been found to need to hold its pitch.
    plane_trim: f32,
    /// Aileron it has been found to need to hold its bank.
    plane_bank: f32,
    /// Whether it was armed on its last step.
    armed: bool,
    /// The swashplate and tail, on a helicopter.
    heli: crate::heli::HeliControl,
}

/// Below this mass, kg, a multirotor's gains are not turned down for motors
/// slower than the racer's.
const LIGHT: f32 = 0.3;
/// Cutoff of the light quads' relax, Hz: they have stopped within some
/// 50 ms of the stick's letting go, and an integral held any longer swings
/// them back (the Kayoumini by 6.3 degrees at 5 Hz, 4.6 at this). The
/// heavier ones take 85 to 190 ms and keep the rate controller's own.
const LIGHT_RELAX_CUTOFF: f32 = 10.0;
/// From this mass, kg, a multirotor's relax goes down with how much slower
/// its motors are than the racer's (the hexa, the heavy quad, the X8 and
/// the X12: to 4.1 Hz and 2.1 Hz). Rolled with the throttle shut, the
/// rotors that do the turning start from the idle and take 120 to 150 ms
/// to bring a big craft up to its rate, where from the hover they take 85
/// to 100: at the racer's 5 Hz the integral was let in half way there,
/// added up what the craft was still behind by and carried it 11 to 18 %
/// past the rate asked. (Betaflight's `iterm_relax_cutoff` is turned down
/// on big craft for the same reason.) The 7" long range is left at 5 Hz:
/// it overshot by 1.6 % and 8.9 % (roll, pitch) as it was, and at 4.1 Hz
/// swung back a degree more out of a roll at full throttle.
const BIG: f32 = 2.0;
/// The plane self-levelling: bank and pitch at full stick, degrees.
pub const PLANE_LEVEL_BANK: f32 = 45.0;
pub const PLANE_LEVEL_PITCH: f32 = 25.0;
/// The steepest bank, rad, and the least airspeed, m/s, the pitch rate of a
/// level turn is worked out for.
const TURN_BANK: f32 = 1.05;
const TURN_SPEED: f32 = 8.0;

impl BuiltinFc {
    /// A plane flown by rates: the sticks ask for a rate of roll and of
    /// pitch, the rudder is the stick's with a little damping, and the
    /// throttle is the motor's. A glider has no motor: its throttle stick
    /// works the airbrakes, right out with the stick at the bottom and in
    /// with it at the top, as radio gliders are flown.
    ///
    /// The gains are the airframe's ([`crate::params::PlaneTune`]), right at
    /// its reference speed: the surfaces bite with the square of the speed,
    /// so their throws go with its inverse.
    fn fly_plane(&mut self, input: &FcInput) -> Outputs {
        let c = input.controls;
        let gyro = input.imu.gyro;
        let tune = self.params.plane;
        let roll_rate = self.params.max_rate.to_radians();
        let scale = (tune.reference_speed / input.airspeed.max(6.0)).powi(2).min(2.5);
        // Rates as the pilot counts them: roll right, nose up, nose right.
        let (p, q, r) = (-gyro.z, gyro.x, -gyro.y);
        let mut p_wanted = c.roll * roll_rate;
        let mut q_wanted = -c.pitch * tune.pitch_share * roll_rate;
        // Self-levelling, as on the multirotors (angle mode, the flying
        // school's help; horizon near the middle of the sticks): the sticks
        // set a bank and a pitch, centred they bring the wings and the nose
        // level, and the rates are asked for that close the difference.
        let levelling = if input.level || c.mode == FlightMode::Angle || c.mode == FlightMode::ViewOnly {
            1.0
        } else if c.mode == FlightMode::Horizon {
            let out = c.roll.abs().max(c.pitch.abs());
            (1.0 - (out - HORIZON_FROM) / (HORIZON_TO - HORIZON_FROM)).clamp(0.0, 1.0)
        } else {
            0.0
        };
        if levelling > 0.0 {
            let up = input.state.rotation.inverse() * glam::Vec3::Y;
            let banked = (-up.x).atan2(up.y);
            let nosed = up.z.atan2(up.y);
            let quick = 2.5;
            let roll_to = (quick * (c.roll.clamp(-1.0, 1.0) * PLANE_LEVEL_BANK.to_radians() - banked)).clamp(-roll_rate, roll_rate);
            let nose_to = -(quick * (c.pitch.clamp(-1.0, 1.0) * PLANE_LEVEL_PITCH.to_radians() - tune.level_nose - nosed))
                .clamp(-tune.pitch_share * roll_rate, tune.pitch_share * roll_rate);
            // A level turn at this bank pitches the nose round with it: left
            // out, the nose hung below where the stick put it and the plane
            // sank all the way round.
            let lean = banked.clamp(-TURN_BANK, TURN_BANK);
            let turning = self.params.gravity / input.airspeed.max(TURN_SPEED) * lean.tan() * lean.sin();
            p_wanted += levelling * (roll_to - p_wanted);
            q_wanted += levelling * (nose_to + turning - q_wanted);
        }
        // The rates' errors add up to how far the attitude is from where
        // the sticks have put it: holding that against the trim the plane
        // needs and the propeller's torque is what keeps it where it is left.
        let (p_error, q_error) = (p_wanted - p, q_wanted - q);
        let ((roll_for, roll_short, roll_held), (pitch_for, pitch_short, pitch_held)) = (tune.roll, tune.pitch);
        if !input.on_ground {
            self.plane_trim = (self.plane_trim + pitch_held * q_error * input.dt).clamp(-0.5, 0.5);
            self.plane_bank = (self.plane_bank + roll_held * p_error * input.dt).clamp(-0.4, 0.4);
        }
        let mut out = Outputs::OFF;
        out.surfaces[AILERON] = scale * (roll_for * p_wanted + roll_short * p_error + self.plane_bank);
        out.surfaces[ELEVATOR] = scale * (pitch_for * q_wanted + pitch_short * q_error + self.plane_trim);
        out.surfaces[RUDDER] = tune.yaw.0 * c.yaw - scale * tune.yaw.1 * r;
        for s in &mut out.surfaces {
            *s = s.clamp(-1.0, 1.0);
        }
        if self.params.motors.is_empty() {
            // Left to itself (the pilot only watching) the brakes stay in.
            let stick = if c.mode == FlightMode::ViewOnly { 1.0 } else { c.throttle.clamp(0.0, 1.0) };
            out.surfaces[SPOILER] = 1.0 - stick;
        } else {
            out.motors[0] = c.throttle.clamp(0.0, 1.0);
        }
        out
    }

    pub fn new(params: DroneParams) -> Self {
        Self::with_rates(params, Rates::default())
    }

    /// The controller with the pilot's own stick curves, given as the 5-inch
    /// racer flies them. A plane does not use them.
    pub fn with_rates(params: DroneParams, rates: Rates) -> Self {
        if params.is_plane() {
            let (rates, pid) = (Rates::default(), RateController::default());
            return Self { rates, pid, params, plane_trim: 0.0, plane_bank: 0.0, armed: false, heli: Default::default() };
        }
        // The rates and gains are the racer's. Another airframe turns as
        // fast as it is built to, and its gains go with how hard its rotors
        // can turn it and how quickly they answer.
        let racer = DroneParams::default();
        let mut rates = rates;
        let slower = params.max_rate / racer.max_rate;
        for axis in [&mut rates.roll, &mut rates.pitch, &mut rates.yaw] {
            axis.center *= slower;
            axis.max *= slower;
        }
        let mut pid = RateController::default();
        if params.is_heli() {
            // The helicopter has a controller of its own; the rates are
            // the stick curves', scaled as above.
            return Self { rates, pid, params, plane_trim: 0.0, plane_bank: 0.0, armed: false, heli: Default::default() };
        }
        let weaker = racer.authority() / params.authority();
        // The light quads keep the racer's gains though their motors be slower:
        // climbing fast, the air on their props tips them over, and turned
        // down the controller could not hold that off (the Kayoumini rolled
        // to and fro by 200 deg/s at half throttle, sticks centred). Their
        // integral goes down with the square root of how much slower the
        // motors are: with all of it the Kayoumini shook a third more
        // sinking through its own wake (9.3 deg/s against 7.1), with this
        // 7.6, and it still holds the climb steady.
        let slower = (racer.motor_lag() / params.motor_lag()).min(1.0);
        let (quicker, steadier) = if params.mass < LIGHT { (1.0, slower.sqrt()) } else { (slower, slower * slower) };
        for (gains, weaker) in pid.gains.iter_mut().zip(weaker.to_array()) {
            gains.p *= weaker * quicker;
            gains.i *= weaker * steadier;
            gains.d *= weaker;
        }
        if params.mass < LIGHT {
            pid.relax_cutoff = LIGHT_RELAX_CUTOFF;
        } else if params.mass >= BIG {
            pid.relax_cutoff *= slower;
        }
        Self { rates, pid, params, plane_trim: 0.0, plane_bank: 0.0, armed: false, heli: Default::default() }
    }
}

impl FlightController for BuiltinFc {
    fn step(&mut self, input: &FcInput) -> Outputs {
        let c = input.controls;
        self.armed = c.armed;
        // A helicopter's controls keep working with the motor stopped (its
        // throttle hold), to land it in autorotation, and a plane's to
        // glide it down.
        let glides = self.params.is_heli() || self.params.is_plane();
        if !c.armed && !(glides && !input.on_ground) {
            self.pid.reset();
            self.heli.reset();
            // What the plane had found it needs is for the flight it was
            // found in.
            (self.plane_trim, self.plane_bank) = (0.0, 0.0);
            return Outputs::OFF;
        }
        if self.params.is_plane() {
            let mut out = self.fly_plane(input);
            if !c.armed {
                out.motors[0] = 0.0;
            }
            return out;
        }
        if input.on_ground && c.throttle < 0.03 {
            self.pid.reset_integral();
        }
        let mut setpoint = self.rates.body_setpoint(c);
        // How much of the turning is levelling: all of it at an angle, none
        // in acro; in horizon all with the sticks near centre, falling away
        // to none from a third of the way out to three quarters.
        let levelling = if input.level || c.mode == FlightMode::Angle || c.mode == FlightMode::ViewOnly {
            1.0
        } else if c.mode == FlightMode::Horizon {
            let out = c.roll.abs().max(c.pitch.abs());
            (1.0 - (out - HORIZON_FROM) / (HORIZON_TO - HORIZON_FROM)).clamp(0.0, 1.0)
        } else {
            0.0
        };
        if levelling > 0.0 {
            // Where "up" lies as the craft sees it tells how far it is
            // banked right and nose down; the sticks say how far it should
            // be, and the difference is turned at a rate that closes it.
            let up = input.state.rotation.inverse() * glam::Vec3::Y;
            let banked = (-up.x).atan2(up.y);
            let nosed = up.z.atan2(up.y);
            let most = LEVEL_MAX_TILT.to_radians();
            let quick = 7.0;
            let limit = 5.0;
            // A helicopter hangs a little to one side, its rotor leaning
            // against the tail rotor's push.
            let trim = self.params.heli.map_or(0.0, |h| h.trim.bank);
            let roll = (quick * (c.roll.clamp(-1.0, 1.0) * most + trim - banked)).clamp(-limit, limit);
            let pitch = (quick * (c.pitch.clamp(-1.0, 1.0) * most - nosed)).clamp(-limit, limit);
            setpoint.x += levelling * (-pitch - setpoint.x);
            setpoint.z += levelling * (-roll - setpoint.z);
            setpoint.y *= 1.0 - 0.5 * levelling;
            // Yawing about its own mast a tilted craft swings its bank
            // round into pitch, and the levelling, forever behind, holds
            // neither. Turned about "up" as the craft sees it, the tilt
            // stays where it is. (Not past 60 degrees over, where there is
            // little of the yaw left about "up".)
            let about_up = setpoint.y * up.y.max(0.0) / (up.y * up.y).max(0.25);
            setpoint.x += levelling * about_up * up.x;
            setpoint.z += levelling * about_up * up.z;
        }
        if let Some(h) = &self.params.heli {
            let (motors, surfaces) = self.heli.step(
                &self.params,
                h,
                c,
                setpoint,
                input.imu.gyro,
                input.state,
                input.on_ground,
                input.dt,
            );
            return Outputs { motors, surfaces };
        }
        let demand = self.pid.update(setpoint, input.imu.gyro, input.dt);
        // The mixer works in thrust; thrust goes roughly with the square of
        // the ESC signal, which is what the throttle stick sets.
        mix(&self.params, c.throttle, demand).map(f32::sqrt).into()
    }

    fn reset(&mut self) {
        self.heli.reset();
        self.plane_trim = 0.0;
        self.plane_bank = 0.0;
        self.pid.reset();
    }

    fn name(&self) -> &str {
        "built-in"
    }

    fn takes_orders_from_elsewhere(&self) -> bool {
        false
    }

    fn motors_taken(&mut self, armed: bool) {
        self.armed = armed;
    }

    /// Armed whenever it is given the arm: it never refuses.
    fn status(&self) -> FcStatus {
        FcStatus { armed: Some(self.armed), ..FcStatus::default() }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_builtin_controller_reports_its_own_arming() {
        let mut fc = BuiltinFc::new(DroneParams::default());
        // Before its first step it has not been armed.
        assert_eq!(fc.status().armed, Some(false));
        let state = State::default();
        let mut step = |armed: bool| {
            let controls = Controls { throttle: 0.3, armed, ..Controls::default() };
            fc.step(&FcInput {
                controls: &controls,
                imu: Reading::default(),
                noise: crate::sensors::SensorNoise::default(),
                vibration_reference: 3400.0,
                state: &state,
                on_ground: true,
                airspeed: 0.0,
                time: 0.0,
                dt: 0.001,
                level: false,
                range: None,
                flow: None,
                gps: crate::GpsReading::ideal(&state),
            });
            fc.status()
        };
        assert_eq!(step(true), FcStatus { armed: Some(true), ..FcStatus::default() });
        assert_eq!(step(false).armed, Some(false));
    }

    /// What the plane has found it needs to hold its attitude goes with the
    /// flight: disarmed on the ground it is forgotten, not carried into
    /// the next take-off.
    #[test]
    fn a_plane_forgets_its_trim_when_disarmed_on_the_ground() {
        let mut fc = BuiltinFc::new(crate::Airframe::Plane.params());
        let state = State::default();
        let step = |fc: &mut BuiltinFc, armed: bool, on_ground: bool, pitch: f32| {
            let controls = Controls { throttle: 0.6, pitch, armed, ..Controls::default() };
            fc.step(&FcInput {
                controls: &controls,
                imu: Reading::default(),
                noise: crate::sensors::SensorNoise::default(),
                vibration_reference: 3400.0,
                state: &state,
                on_ground,
                airspeed: 15.0,
                time: 0.0,
                dt: 0.001,
                level: false,
                range: None,
                flow: None,
                gps: crate::GpsReading::ideal(&state),
            })
        };
        // A second of stick it does not answer, in the air.
        for _ in 0..1000 {
            step(&mut fc, true, false, -0.5);
        }
        assert!(fc.plane_trim > 0.1, "{}", fc.plane_trim);
        // Disarmed in the air it keeps it, and its surfaces, the motor off.
        let out = step(&mut fc, false, false, -0.5);
        assert!(fc.plane_trim > 0.1 && out.surfaces[ELEVATOR] > 0.1 && out.motors[0] == 0.0, "{out:?}");
        // Down and disarmed: gone, and everything off.
        assert_eq!(step(&mut fc, false, true, -0.5), Outputs::OFF);
        assert_eq!((fc.plane_trim, fc.plane_bank), (0.0, 0.0));
    }

    /// A controller that says nothing of itself leaves it to the switch.
    #[test]
    fn a_controller_that_does_not_say_is_unknown() {
        struct Quiet;
        impl FlightController for Quiet {
            fn step(&mut self, _: &FcInput) -> Outputs {
                Outputs::OFF
            }
            fn reset(&mut self) {}
            fn name(&self) -> &str {
                "quiet"
            }
        }
        assert_eq!(Quiet.status().armed, None);
    }
}
