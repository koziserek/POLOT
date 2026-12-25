//! The single-rotor helicopter: a main rotor whose blades change pitch
//! together (collective) and once a turn (cyclic, through a swashplate
//! moved by three servos), and a tail rotor on a boom, geared to the main
//! rotor, whose pitch the fourth servo sets. A governor in the ESC holds the
//! rotor's speed; the collective is what loads the motor.
//!
//! Both rotors are worked out by blade element and momentum theory with a
//! uniform inflow: thrust from the blade pitch and the air coming through
//! the disc, which the rotor's own induced velocity, climbing, descending
//! and flying across it change (translational lift comes out of it), and
//! torque from the induced and the profile power. Descending into its own
//! wake (the vortex ring state) the induced velocity follows the measured
//! curve, not momentum theory, which has no answer there; below it the
//! rotor is in the windmill state and the air coming up through it drives
//! it round: autorotation.
//!
//! The disc tilts after the swashplate with a first-order lag of under a
//! rotor turn (flybarless: no flybar, the flight controller damps it), and
//! lags behind the body when the body turns; tilted, it pulls the body
//! round through the stiffness of the hub and the thrust acting above the
//! centre of mass. Flying across, it blows back away from the wind and
//! leans to the advancing side, as rotors do.

use glam::Vec3;

use crate::control::Controls;
use crate::dynamics::State;
use crate::params::{DroneParams, Surfaces, MAX_SURFACES};

/// The output channels of a helicopter: the three swashplate servos (in
/// [`Surfaces`]) and the tail pitch servo. The ESC's throttle is the first
/// motor signal.
pub const SWASH_SERVOS: [usize; 3] = [0, 1, 2];
pub const TAIL_SERVO: usize = 3;

/// Induced power over the ideal of momentum theory: tip losses and a
/// wake that is not uniform.
const INDUCED_POWER_FACTOR: f32 = 1.15;
/// Time constant of the main rotor's inflow following its thrust, s
/// (dynamic inflow: the mass of air the rotor sets moving).
const INFLOW_LAG: f32 = 0.05;
const TAIL_INFLOW_LAG: f32 = 0.02;
/// The most the disc can flap away from the shaft, rad.
const MAX_FLAP: f32 = 0.3;

/// The helicopter's rotor system. Its main rotor's radius is
/// [`DroneParams::prop_radius`], its hub the first of
/// [`DroneParams::motors`] (the tail rotor's the second), the inertia of
/// all that turns with it [`DroneParams::rotor_inertia`], and the motor
/// and battery the usual ones, with the motor's KV taken at the rotor,
/// through the gearing.
#[derive(Clone, Copy, Debug)]
pub struct Heli {
    /// Seen from above, +1 for a main rotor turning clockwise (most model
    /// helicopters), -1 for anticlockwise (most full-size ones from the US).
    pub rotation: f32,
    /// Blade area over disc area.
    pub solidity: f32,
    /// Lift curve slope of the blades, per radian.
    pub lift_slope: f32,
    /// Profile drag coefficient of the blades at no lift.
    pub profile_drag: f32,
    /// Mean lift coefficient of the blades at which they stall.
    pub stall_lift: f32,
    /// Rotor speed it is flown at, rad/s.
    pub headspeed: f32,
    /// Rotor speed the governor holds at a full throttle signal, rad/s: a
    /// signal asks for that share of it.
    pub governor_top: f32,
    /// How quickly the governor brings the rotor up to speed from rest:
    /// share of `governor_top` a second (a soft start).
    pub spool_rate: f32,
    /// Moment the hub passes to the body per radian of disc tilt at
    /// `headspeed`, N·m/rad (the blade grips' offset from the shaft and the
    /// dampers).
    pub hub_stiffness: f32,
    /// Time constant of the disc following the swashplate at
    /// `headspeed`, s: 16 / (Lock number × rotor speed).
    pub flap_time: f32,
    /// Blade pitch for a full servo throw, rad.
    pub servo_pitch: f32,
    /// Where the swashplate servos push, clockwise from the nose seen from
    /// above, rad.
    pub servo_azimuth: [f32; 3],
    /// Most cyclic pitch the head allows, rad.
    pub max_cyclic: f32,
    /// Collective pitch at either end of the throttle stick, on the
    /// built-in controller, rad (the stick's middle is zero).
    pub collective_range: f32,
    /// Tail rotor radius, m.
    pub tail_radius: f32,
    pub tail_solidity: f32,
    /// Tail rotor turns per main rotor turn.
    pub tail_ratio: f32,
    /// Tail blade pitch for a full servo throw, rad, either side of
    /// `tail_offset`, the pitch at the servo's centre: set up, as on a real
    /// one, so that the servo sits near its centre in the hover. A positive
    /// servo signal pushes harder against the main rotor's torque.
    pub tail_pitch: f32,
    pub tail_offset: f32,
    /// How it hovers at the headspeed, out of ground effect: see
    /// [`Heli::hover`]. The built-in controller starts from it.
    pub trim: Hover,
}

/// What it takes to hover.
#[derive(Clone, Copy, Debug, Default)]
pub struct Hover {
    /// Collective pitch, rad.
    pub collective: f32,
    /// Tail servo position.
    pub tail: f32,
    /// Bank to the right that keeps it from drifting off before the tail
    /// rotor's push, rad.
    pub bank: f32,
    /// Power into the main rotor, W.
    pub power: f32,
}

/// What a helicopter adds to the state.
#[derive(Clone, Copy, Debug, Default)]
pub struct HeliState {
    /// How far the main rotor's disc is tilted from the shaft: a rotation
    /// vector in the body frame, square to the shaft.
    pub flap: Vec3,
    /// Induced velocity through the main rotor, m/s, down positive.
    pub inflow: f32,
    pub tail_inflow: f32,
    /// The rotor speed the governor is bringing the rotor to, rad/s.
    pub governor: f32,
    /// Its integral term, in ESC duty.
    pub governor_integral: f32,
    /// Collective pitch, rad, and power going into the main rotor, W, of
    /// the latest step: for the readouts.
    pub collective: f32,
    pub power: f32,
}

/// One rotor's air loads.
#[derive(Clone, Copy, Debug, Default)]
struct RotorLoads {
    /// Along the rotor's axis, N.
    thrust: f32,
    /// Aerodynamic torque resisting its turning, N·m (negative when the air
    /// drives it).
    torque: f32,
    /// In-plane drag, N, against the hub's motion across the disc.
    drag: f32,
    /// The induced velocity the rotor is heading for, m/s.
    inflow_target: f32,
    /// Advance ratio and inflow ratio, for the flapping.
    mu: f32,
    lambda: f32,
}

/// A rotor of `radius` and `solidity` turning at `omega`, its blades at
/// `pitch`, its hub moving through the air at `climb` along its axis and
/// `across` square to it, with `inflow` the induced velocity it has.
#[allow(clippy::too_many_arguments)]
fn rotor_loads(
    h: &Heli,
    radius: f32,
    solidity: f32,
    omega: f32,
    pitch: f32,
    climb: f32,
    across: f32,
    inflow: f32,
    rho: f32,
) -> RotorLoads {
    let area = std::f32::consts::PI * radius * radius;
    let tip = (omega * radius).max(1.0);
    let mu = (across / tip).min(0.6);
    let lambda = (climb + inflow) / tip;
    // Blade element: mean lift coefficient of the blades, held below
    // the stall.
    let ct_ideal = 0.5 * solidity * h.lift_slope * (pitch * (1.0 / 3.0 + 0.5 * mu * mu) - 0.5 * lambda);
    let lift = 6.0 * ct_ideal / solidity;
    let held = h.stall_lift * (lift / h.stall_lift).tanh();
    let ct = held * solidity / 6.0;
    // Profile drag grows with lift, and much more once stalled.
    let stalled = (lift.abs() - h.stall_lift).max(0.0);
    let cd = h.profile_drag + 0.01 * (held / 0.8).powi(2) + 0.5 * stalled;
    let dynamic = rho * area * tip * tip;
    let thrust = ct * dynamic;
    let induced_lambda = (climb + INDUCED_POWER_FACTOR * inflow) / tip;
    let cq = ct * induced_lambda + solidity * cd / 8.0 * (1.0 + 4.65 * mu * mu);
    let drag = solidity * cd * mu / 4.0 * dynamic;
    RotorLoads {
        thrust,
        torque: cq * dynamic * radius,
        drag,
        inflow_target: induced_velocity(thrust, climb, across, rho, area),
        mu,
        lambda,
    }
}

/// Induced velocity (m/s, along the thrust: down for an upward thrust) of
/// a rotor making `thrust` while climbing at `climb` along its axis and
/// moving `across` it.
///
/// Momentum theory (Glauert's) where it holds; descending slowly into its
/// own wake, the empirical curve of the measurements (Leishman,
/// "Principles of Helicopter Aerodynamics", 2nd ed., eq. 2.142), which
/// carries over to the windmill state below twice the hover inflow; moving
/// across, the wake is left behind and momentum theory takes over again.
pub fn induced_velocity(thrust: f32, climb: f32, across: f32, rho: f32, area: f32) -> f32 {
    let hover = (thrust.abs() / (2.0 * rho * area)).sqrt();
    if hover < 1e-3 {
        return 0.0;
    }
    // In units of the hover inflow, with the thrust taken as up.
    let x = climb * thrust.signum() / hover;
    let m = across / hover;
    let axial = if x >= 0.0 {
        -0.5 * x + (0.25 * x * x + 1.0).sqrt()
    } else if x > -2.0 {
        1.0 - 1.125 * x - 1.372 * x * x - 1.718 * x.powi(3) - 0.655 * x.powi(4)
    } else {
        -0.5 * x - (0.25 * x * x - 1.0).sqrt()
    };
    // v² (m² + (x + v)²) = 1, by Newton from the axial answer: it finds
    // the branch that answer is on.
    let mut v = axial.max(0.05);
    for _ in 0..5 {
        let s = x + v;
        let f = v * v * (m * m + s * s) - 1.0;
        let df = 2.0 * v * (m * m + s * s) + 2.0 * v * v * s;
        if df.abs() < 1e-4 {
            break;
        }
        v = (v - f / df).clamp(0.02, 6.0);
    }
    let wake = (-m * m).exp();
    thrust.signum() * hover * (wake * axial + (1.0 - wake) * v)
}

impl Heli {
    /// Collective and cyclic (blade pitch at the front and the right of the
    /// swashplate's tilt, rad) from the three servo positions (-1..1).
    pub fn unmix(&self, servos: [f32; 3]) -> (f32, f32, f32) {
        let mut collective = 0.0;
        let (mut forward, mut right) = (0.0, 0.0);
        for (s, a) in servos.iter().zip(self.servo_azimuth) {
            let s = s.clamp(-1.0, 1.0);
            collective += s / 3.0;
            forward -= 2.0 / 3.0 * s * a.cos();
            right -= 2.0 / 3.0 * s * a.sin();
        }
        (collective * self.servo_pitch, forward * self.servo_pitch, right * self.servo_pitch)
    }

    /// The three servo positions for a collective and a cyclic (rad): the
    /// swashplate's height at each servo.
    pub fn mix(&self, collective: f32, forward: f32, right: f32) -> [f32; 3] {
        self.servo_azimuth.map(|a| {
            ((collective - forward * a.cos() - right * a.sin()) / self.servo_pitch).clamp(-1.0, 1.0)
        })
    }

    /// The tail rotor's thrust axis: it pushes the tail the way that turns
    /// the nose against the main rotor's torque.
    fn tail_axis(&self) -> Vec3 {
        Vec3::NEG_X * self.rotation
    }

    /// How it hovers out of ground effect at the headspeed: see [`Hover`].
    pub fn hover(&self, p: &DroneParams) -> Hover {
        let weight = p.mass * p.gravity;
        let solve = |pitch: f32, radius: f32, solidity: f32, omega: f32| {
            let mut inflow = 0.0;
            let mut loads = RotorLoads::default();
            for _ in 0..200 {
                loads = rotor_loads(self, radius, solidity, omega, pitch, 0.0, 0.0, inflow, p.air_density);
                inflow += 0.3 * (loads.inflow_target - inflow);
            }
            loads
        };
        let (mut lo, mut hi) = (-0.2f32, 0.4f32);
        for _ in 0..40 {
            let mid = 0.5 * (lo + hi);
            if solve(mid, p.prop_radius, self.solidity, self.headspeed).thrust < weight {
                lo = mid;
            } else {
                hi = mid;
            }
        }
        let collective = 0.5 * (lo + hi);
        let main = solve(collective, p.prop_radius, self.solidity, self.headspeed);
        let arm = p.motors.get(1).map_or(1.0, |m| m.position.z.abs().max(0.1));
        let needed = (main.torque + p.rotor_friction * self.headspeed) / arm;
        let tail_speed = self.headspeed * self.tail_ratio;
        let (mut lo, mut hi) = (-1.0f32, 1.0f32);
        for _ in 0..40 {
            let mid = 0.5 * (lo + hi);
            if solve(self.tail_offset + mid * self.tail_pitch, self.tail_radius, self.tail_solidity, tail_speed).thrust < needed {
                lo = mid;
            } else {
                hi = mid;
            }
        }
        Hover {
            collective,
            tail: 0.5 * (lo + hi),
            // The main rotor's thrust leans against the tail rotor's push.
            bank: self.rotation * (needed / weight).atan(),
            power: main.torque * self.headspeed,
        }
    }

    /// The governor's throttle signal that holds the headspeed.
    pub fn governed_signal(&self) -> f32 {
        (self.headspeed / self.governor_top).clamp(0.0, 1.0)
    }
}

/// The helicopter's forces and moments for one step, and its rotor speeds,
/// flapping, inflow and governor moved on. Returns force and torque on the
/// body (body frame, about the centre of mass), the battery current, and
/// the velocity of the main rotor's wash (body frame).
pub(crate) fn step(
    s: &mut State,
    p: &DroneParams,
    h: &Heli,
    throttle: f32,
    surfaces: Surfaces,
    air_velocity: Vec3,
    clearance: f32,
    turbulence: f32,
    open: f32,
    dt: f32,
) -> (Vec3, Vec3, f32, Vec3) {
    let spin = s.angular_velocity;
    let omega = s.rotor_speed[0].max(0.0);
    let shaft = Vec3::Y;
    let hub = p.motors[0].position;
    let tail_hub = p.motors.get(1).map_or(Vec3::new(0.0, 0.0, 1.0), |m| m.position);
    let area = std::f32::consts::PI * p.prop_radius * p.prop_radius;
    let mut hs = s.heli;

    // --- Swashplate and tail servo.
    let servos = [SWASH_SERVOS[0], SWASH_SERVOS[1], SWASH_SERVOS[2]].map(|i| surfaces[i]);
    let (collective, forward, right) = h.unmix(servos);
    let cyclic = Vec3::new(forward, 0.0, right);
    let cyclic = if cyclic.length() > h.max_cyclic { cyclic * (h.max_cyclic / cyclic.length()) } else { cyclic };
    let tail_pitch = h.tail_offset + surfaces[TAIL_SERVO].clamp(-1.0, 1.0) * h.tail_pitch;

    // --- Main rotor: the air at the hub, its loads.
    let hub_air = air_velocity + spin.cross(hub);
    let climb = hub_air.dot(shaft);
    let in_plane = hub_air - shaft * climb;
    let across = in_plane.length();
    let main = rotor_loads(h, p.prop_radius, h.solidity, omega, collective, climb, across, hs.inflow, p.air_density);
    hs.inflow += (main.inflow_target - hs.inflow) * (dt / INFLOW_LAG).min(1.0);
    // Close over the ground the wake is cushioned and thrust rises.
    let ratio = p.prop_radius / (4.0 * clearance.max(0.5 * p.prop_radius));
    let levelness = (s.rotation * shaft).y.max(0.0);
    let ground_effect = 1.0 + (1.0 / (1.0 - ratio * ratio) - 1.0) * levelness * levelness;
    // Sinking slowly into its own wake the rotor shakes.
    let hover_inflow = (main.thrust.abs() / (2.0 * p.air_density * area)).sqrt().max(0.3);
    let sink = -climb / hover_inflow;
    let in_wake = smoothstep(0.3, 0.9, sink) * (1.0 - smoothstep(1.5, 2.3, sink)) * (-(across / hover_inflow).powi(2)).exp();
    let thrust = main.thrust * ground_effect * (1.0 + p.wash_turbulence * turbulence * in_wake);

    // --- The disc: where the swashplate and the air put it, followed with
    // a lag, and left behind as the body turns.
    let fraction = (omega / h.headspeed).max(0.0);
    let lag = h.flap_time / fraction.max(0.2);
    let toward = |direction: Vec3, angle: f32| shaft.cross(direction) * angle;
    let mut wanted = toward(Vec3::NEG_Z, cyclic.x) + toward(Vec3::X, cyclic.z);
    if across > 0.1 {
        let downwind = in_plane / across;
        let mu = main.mu;
        // Blowback: the advancing blade lifts more and the disc flaps back
        // away from the motion.
        let back = 2.0 * mu * (4.0 / 3.0 * collective - main.lambda) / (1.0 - 0.5 * mu * mu);
        wanted += toward(-downwind, back);
        // Coning and the inflow being stronger at the back lean it to the
        // advancing side.
        let lock = 16.0 * h.flap_time.recip() / h.headspeed;
        let coning = lock * (collective / 8.0 - main.lambda / 6.0);
        let skew = (mu.atan2(main.lambda.abs().max(1e-3)) * 0.5).tan();
        let induced = hs.inflow / (omega * p.prop_radius).max(1.0);
        let lean = 4.0 / 3.0 * (mu * coning + skew * induced) / (1.0 + 0.5 * mu * mu);
        let advancing = shaft.cross(downwind) * -h.rotation;
        wanted += toward(advancing, lean);
    }
    let across_spin = spin - shaft * spin.dot(shaft);
    hs.flap += ((wanted - hs.flap) / lag - across_spin) * dt;
    hs.flap -= shaft * hs.flap.dot(shaft);
    if hs.flap.length() > MAX_FLAP {
        hs.flap *= MAX_FLAP / hs.flap.length();
    }
    let disc = (shaft + hs.flap.cross(shaft)).normalize();
    let stiffness = h.hub_stiffness * fraction * fraction;
    let in_plane_drag = if across > 0.1 { -in_plane / across * main.drag } else { Vec3::ZERO };
    let main_force = disc * thrust + in_plane_drag;

    // --- Tail rotor.
    let tail_axis = h.tail_axis();
    let tail_speed = omega * h.tail_ratio;
    let tail_air = air_velocity + spin.cross(tail_hub);
    let tail_climb = tail_air.dot(tail_axis);
    let tail_across = (tail_air - tail_axis * tail_climb).length();
    let tail = rotor_loads(
        h,
        h.tail_radius,
        h.tail_solidity,
        tail_speed,
        tail_pitch,
        tail_climb,
        tail_across,
        hs.tail_inflow,
        p.air_density,
    );
    hs.tail_inflow += (tail.inflow_target - hs.tail_inflow) * (dt / TAIL_INFLOW_LAG).min(1.0);
    let tail_force = tail_axis * tail.thrust;

    // --- The motor, through the governor in its ESC, and a one-way
    // bearing: it drives the rotor but never holds it back.
    let signal = throttle.clamp(0.0, 1.0);
    let duty = if signal < 0.05 {
        hs.governor = 0.0;
        hs.governor_integral = 0.0;
        0.0
    } else {
        let target = signal * h.governor_top;
        // A soft start, but a rotor still turning is picked up where it is.
        hs.governor = (hs.governor + h.spool_rate * h.governor_top * dt).max(omega.min(target)).min(target);
        let error = hs.governor - omega;
        let feed = hs.governor / (p.motor_kv * open.max(1.0));
        let unclamped = feed + 0.01 * error + hs.governor_integral;
        if (0.0..1.0).contains(&unclamped) || unclamped * error < 0.0 {
            hs.governor_integral = (hs.governor_integral + 0.04 * error * dt).clamp(-0.3, 0.5);
        }
        unclamped.clamp(0.0, 1.0)
    };
    // Battery voltage and motor current solved together, as for the
    // multirotors (see `State::battery_voltage_for`).
    let k = p.battery_resistance / p.motor_resistance;
    let volts = ((open + k * duty * omega / p.motor_kv) / (1.0 + k * duty * duty)).clamp(0.5 * open, 1.1 * open);
    let current = ((duty * volts - omega / p.motor_kv) / p.motor_resistance).clamp(0.0, p.max_current);
    let current = if duty > 0.0 { current } else { 0.0 };
    let motor_torque = current / p.motor_kv;
    let load = main.torque + h.tail_ratio * tail.torque + p.rotor_friction * omega;
    let new_omega = (omega + (motor_torque - load) / p.rotor_inertia * dt).max(0.0);
    let spin_up = p.rotor_inertia * (new_omega - omega) / dt;
    s.rotor_speed[0] = new_omega;
    s.rotor_speed[1] = new_omega * h.tail_ratio;

    // --- What it all does to the body. The main rotor's torque reaches it
    // through the motor and gearbox; the tail rotor's drive load is taken
    // up in the tail gearbox, about the tail's own axis, and is left out.
    let force = main_force + tail_force;
    let mut torque = hub.cross(main_force) + tail_hub.cross(tail_force);
    torque += hs.flap * stiffness;
    torque += shaft * (h.rotation * (main.torque + p.rotor_friction * omega + spin_up));

    hs.collective = collective;
    hs.power = main.torque * omega;
    s.heli = hs;
    let wash = -disc * 2.0 * hs.inflow.max(0.0);
    (force, torque, duty * current, wash)
}

fn smoothstep(lo: f32, hi: f32, x: f32) -> f32 {
    let t = ((x - lo) / (hi - lo)).clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

/// The built-in flight controller's helicopter part: the governor on while
/// armed, collective from the throttle stick, the swashplate's tilt from
/// the roll and pitch rates asked for, the tail from the yaw rate. With the
/// arm switch off in the air, or the throttle hold on, the motor stops but
/// the controls keep working, to land in autorotation.
#[derive(Clone, Debug, Default)]
pub struct HeliControl {
    /// Integral terms: disc tilt about body X and Z (rad), tail servo.
    integral: Vec3,
    /// Holds them back while the sticks move.
    relax: crate::control::Relax,
    /// The gyro's last reading and its rate of change, low-passed, for the
    /// damping; `None` until it has run.
    last_gyro: Option<Vec3>,
    gyro_rate: Vec3,
}

/// Cutoff of the low-pass the integrals' relax takes the rates wanted
/// through, Hz.
const RELAX_CUTOFF: f32 = 3.0;
/// How well damped the roll and the pitch loop are made (1 is critical),
/// and the cutoff of the low-pass on the gyro's rate of change, Hz. The
/// disc following the swashplate after `flap_time` and the hub's stiffness
/// on the body make a loop that rings by itself: in roll, about the
/// helicopter's least inertia, its damping was 0.49 and a roll overshot
/// the rate asked by 16 %. A flybarless unit's D gain is for this. (The
/// cutoff is well above the loop's 8 Hz and no higher: at the multirotors'
/// 80 Hz the gyro's noise worked the servos six times as much as without
/// the damping, at this three times, a fifth of a percent of a throw a
/// step.)
const DAMPING: f32 = 0.8;
const DAMPING_CUTOFF_HZ: f32 = 25.0;
/// Tail servo ahead of the rotor's torque, per rad² of collective beyond
/// the hover's: with more collective, and with it pushed below nothing.
const TAIL_AHEAD: f32 = 12.0;
const TAIL_AHEAD_NEGATIVE: f32 = 6.0;

impl HeliControl {
    pub fn reset(&mut self) {
        self.integral = Vec3::ZERO;
        self.relax = Default::default();
        self.last_gyro = None;
        self.gyro_rate = Vec3::ZERO;
    }

    /// Outputs for body rates `wanted` (rad/s, the axes of
    /// `Rates::body_setpoint`), with the gyro reading `gyro`.
    #[allow(clippy::too_many_arguments)]
    pub fn step(
        &mut self,
        p: &DroneParams,
        h: &Heli,
        c: &Controls,
        wanted: Vec3,
        gyro: Vec3,
        state: &State,
        on_ground: bool,
        dt: f32,
    ) -> ([f32; crate::params::MAX_ROTORS], Surfaces) {
        let omega = state.rotor_speed[0];
        let fraction = (omega / h.headspeed).clamp(0.0, 1.5);
        let collective = (2.0 * c.throttle.clamp(0.0, 1.0) - 1.0) * h.collective_range;
        let error = wanted - gyro;
        // Sitting on the ground with the collective low, nothing to hold.
        let resting = on_ground && collective < 0.5 * h.trim.collective;
        if resting || fraction < 0.3 {
            self.integral = Vec3::ZERO;
        }

        // The disc tilt that turns the body at the rate wanted: as much as
        // the hub's lag takes away at that rate, and a correction on the
        // error, scaled to the body's inertia over the hub's stiffness.
        let lag = h.flap_time / fraction.max(0.3);
        let stiffness = h.hub_stiffness * fraction.max(0.3).powi(2);
        let bandwidth = 25.0;
        // The integrals wait while the sticks move, as the multirotors' do.
        let relax = self.relax.update(wanted, RELAX_CUTOFF, dt);
        // How fast the body's turning changes, smoothed as the
        // multirotors' D term is; nothing on the first step.
        let blend = dt / (dt + 1.0 / (std::f32::consts::TAU * DAMPING_CUTOFF_HZ));
        self.gyro_rate += ((gyro - self.last_gyro.unwrap_or(gyro)) / dt - self.gyro_rate) * blend;
        self.last_gyro = Some(gyro);
        let mut tilt = Vec3::ZERO;
        for axis in [0, 2] {
            let kp = bandwidth * p.inertia[axis] / stiffness;
            let ki = 10.0 * kp;
            // The loop of the disc's lag and the hub's stiffness swings at
            // `natural` rad/s and is damped by the lag alone, 1 / (2 lag
            // natural): what is short of `DAMPING` is made up against the
            // rate's change.
            let natural = (stiffness / p.inertia[axis] + bandwidth / lag).sqrt();
            let kd = (2.0 * DAMPING * natural * lag - 1.0).max(0.0) * p.inertia[axis] / stiffness;
            self.integral[axis] = (self.integral[axis] + ki * error[axis] * relax[axis] * dt).clamp(-0.1, 0.1);
            tilt[axis] = lag * wanted[axis] + kp * error[axis] + self.integral[axis] - kd * self.gyro_rate[axis];
        }
        // A rotation vector about X (nose up) is the disc tilted back;
        // about Z (roll left), tilted left.
        let (forward, right) = (-tilt.x, -tilt.z);

        // Tail: the pitch that holds the heading against the rotor's torque
        // at hover, and the yaw rate error. A positive servo turns the nose
        // against the rotor's torque: right, a negative rate about +Y, on a
        // rotor turning clockwise.
        let kp = 0.25;
        self.integral.y = (self.integral.y - h.rotation * 2.5 * error.y * relax.y * dt).clamp(-0.8, 0.8);
        // The rotor's torque goes up with the collective either way from
        // flat, and the tail goes with it at once: not after the nose has
        // swung and the yaw rate's error has seen it. Only while the motor
        // drives the rotor: freewheeling, it turns the body with nothing.
        let driven = c.armed && !c.throttle_hold;
        let beyond = collective * collective - h.trim.collective * h.trim.collective;
        let ahead = if !driven {
            0.0
        } else if collective > 0.0 {
            TAIL_AHEAD * beyond
        } else {
            TAIL_AHEAD_NEGATIVE * beyond
        };
        let tail = (h.trim.tail * fraction * fraction + ahead - h.rotation * kp * error.y + self.integral.y).clamp(-1.0, 1.0);

        let mut surfaces = [0.0; MAX_SURFACES];
        let servos = h.mix(collective, forward, right);
        for (i, s) in SWASH_SERVOS.into_iter().zip(servos) {
            surfaces[i] = s;
        }
        surfaces[TAIL_SERVO] = tail;
        let mut motors = [0.0; crate::params::MAX_ROTORS];
        if c.armed && !c.throttle_hold {
            motors[0] = h.governed_signal();
        }
        (motors, surfaces)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::airframe::Airframe;
    use crate::control::FlightMode;
    use crate::sensors::SensorNoise;
    use crate::sim::Sim;

    fn run(sim: &mut Sim, seconds: f32, c: &Controls, mut each: impl FnMut(&Sim)) {
        for _ in 0..(seconds * Sim::RATE_HZ) as u32 {
            sim.step(c);
            each(sim);
        }
    }

    fn rpm(w: f32) -> f32 {
        w * 60.0 / std::f32::consts::TAU
    }

    fn heli() -> (DroneParams, Heli) {
        let p = Airframe::Heli.params();
        let h = p.heli.unwrap();
        (p, h)
    }

    /// In the air at `height` with the rotor up to speed and the inflow
    /// settled, on the built-in controller, sensors ideal.
    fn flying(height: f32, mode: FlightMode) -> Sim {
        let (p, h) = heli();
        let mut sim = Sim::new(p.clone());
        sim.sensor_noise = SensorNoise::none();
        sim.reset(Vec3::new(0.0, height, 0.0), 0.0);
        sim.mode = mode;
        sim.state.rotor_speed[0] = h.headspeed;
        sim.state.heli.governor = h.headspeed;
        let area = std::f32::consts::PI * p.prop_radius * p.prop_radius;
        sim.state.heli.inflow = induced_velocity(p.mass * p.gravity, 0.0, 0.0, p.air_density, area);
        sim
    }

    fn up(sim: &Sim) -> f32 {
        (sim.state.rotation * Vec3::Y).y
    }

    #[test]
    fn the_swashplate_mixes_and_unmixes() {
        let (_, h) = heli();
        let (c, f, r) = h.unmix(h.mix(0.05, -0.03, 0.08));
        assert!((c - 0.05).abs() < 1e-5 && (f + 0.03).abs() < 1e-5 && (r - 0.08).abs() < 1e-5, "{c} {f} {r}");
        // As ArduPilot's H3-120 mixer has it: roll right raises servo 1
        // (left front) and lowers servo 2, pitch up raises both front
        // servos and lowers the back one.
        let s = h.mix(0.0, 0.0, 0.05);
        assert!(s[0] > 0.1 && s[1] < -0.1 && s[2].abs() < 1e-6, "{s:?}");
        let s = h.mix(0.0, -0.05, 0.0);
        assert!(s[0] > 0.0 && s[1] > 0.0 && s[2] < -0.1, "{s:?}");
    }

    /// Momentum theory in hover and climb, the measured curve in the
    /// vortex ring state, the windmill below it, and translational lift.
    #[test]
    fn the_induced_velocity_follows_the_flight_state() {
        let (rho, area, thrust) = (1.225, 1.767, 37.3);
        let hover = induced_velocity(thrust, 0.0, 0.0, rho, area);
        assert!((hover - (thrust / (2.0 * rho * area)).sqrt()).abs() < 1e-3);
        assert!(induced_velocity(thrust, 2.0 * hover, 0.0, rho, area) < hover);
        // Sinking at the hover inflow the wake piles up under the rotor.
        assert!(induced_velocity(thrust, -hover, 0.0, rho, area) > 1.5 * hover);
        // Fast down, air comes up through the disc: windmill.
        let windmill = induced_velocity(thrust, -3.0 * hover, 0.0, rho, area);
        assert!(windmill < 3.0 * hover && windmill > 0.0, "{windmill}");
        // Flying across, the rotor meets fresh air and needs less of it.
        assert!(induced_velocity(thrust, 0.0, 10.0, rho, area) < 0.3 * hover);
        // Upside down it blows the other way.
        assert!((induced_velocity(-thrust, 0.0, 0.0, rho, area) + hover).abs() < 1e-3);
    }

    /// Armed on the ground the governor brings the rotor up to speed; at
    /// the collective worked out for it the helicopter hovers, the tail
    /// holding the heading with the pitch worked out for it.
    #[test]
    fn it_spools_up_and_hovers_at_the_collective_and_tail_pitch_it_needs() {
        let (p, h) = heli();
        println!(
            "hover: collective {:.2} deg (stick {:.3}), tail servo {:.3}, main rotor {:.0} W at {:.0} rpm",
            h.trim.collective.to_degrees(),
            p.hover_throttle(),
            h.trim.tail,
            h.trim.power,
            rpm(h.headspeed)
        );
        assert!((2.0..6.0).contains(&h.trim.collective.to_degrees()));
        assert!(h.trim.tail.abs() < 0.2, "tail servo {}", h.trim.tail);

        let mut sim = Sim::new(p.clone());
        sim.sensor_noise = SensorNoise::none();
        sim.reset(Vec3::new(0.0, p.stance(), 0.0), 0.0);
        let mut c = Controls { armed: true, throttle: 0.5, ..Controls::default() };
        let mut half = None;
        let mut t = 0.0;
        run(&mut sim, 6.0, &c, |sim| {
            t += Sim::DT;
            if half.is_none() && sim.state.rotor_speed[0] > 0.5 * h.headspeed {
                half = Some(t);
            }
        });
        let spun = sim.state.rotor_speed[0];
        println!("spool-up: half speed after {:.1} s, {:.0} rpm after 6 s", half.unwrap(), rpm(spun));
        assert!(sim.on_ground);
        assert!((spun - h.headspeed).abs() < 0.02 * h.headspeed, "{} rpm", rpm(spun));
        assert!(half.unwrap() > 1.0, "no soft start");

        // A little more than hover collective: it lifts off, level.
        c.throttle = p.hover_throttle() + 0.05;
        run(&mut sim, 2.0, &c, |_| {});
        assert!(sim.state.position.y > 1.0, "y = {}", sim.state.position.y);

        // Self-levelling, at the hover collective: it holds its height and heading.
        let mut sim = flying(30.0, FlightMode::Angle);
        let c = Controls { armed: true, throttle: p.hover_throttle(), ..Controls::default() };
        run(&mut sim, 6.0, &c, |_| {});
        let s = &sim.state;
        let tail = sim.surface_commands[TAIL_SERVO];
        println!(
            "hovering: climb {:.2} m/s, yaw rate {:.3}, tail servo {tail:.3}, {:.0} rpm, {:.1} A at {:.1} V = {:.0} W, collective {:.2} deg",
            s.velocity.y,
            s.angular_velocity.y,
            rpm(s.rotor_speed[0]),
            s.battery_current,
            s.battery_voltage,
            s.battery_current * s.battery_voltage,
            s.heli.collective.to_degrees(),
        );
        assert!(s.velocity.y.abs() < 0.4, "climbing {}", s.velocity.y);
        assert!(s.angular_velocity.length() < 0.02, "{}", s.angular_velocity);
        assert!((tail - h.trim.tail).abs() < 0.1, "tail {tail}, worked out {}", h.trim.tail);
        assert!(s.velocity.length() < 0.5, "drifting {}", s.velocity);
        assert!((s.rotor_speed[0] - h.headspeed).abs() < 0.02 * h.headspeed);
        assert!(up(&sim) > 0.99);
    }

    /// Each stick turns it the right way: our body axes are +X nose up,
    /// +Y nose left, +Z roll left.
    #[test]
    fn each_stick_turns_it_the_right_way() {
        let (p, _) = heli();
        let mut sim = flying(50.0, FlightMode::Acro);
        let mut c = Controls { armed: true, throttle: p.hover_throttle(), ..Controls::default() };
        run(&mut sim, 1.0, &c, |_| {});
        for (sticks, axis) in [((0.5, 0.0, 0.0), 2), ((0.0, 0.5, 0.0), 0), ((0.0, 0.0, 0.5), 1)] {
            (c.roll, c.pitch, c.yaw) = sticks;
            run(&mut sim, 0.4, &c, |_| {});
            let w = sim.state.angular_velocity;
            println!("sticks {sticks:?}: rates {w}");
            assert!(w[axis] < -0.5, "axis {axis}: {w}");
            for other in (0..3).filter(|&o| o != axis) {
                assert!(w[other].abs() < 0.25, "axis {axis}: {w}");
            }
            (c.roll, c.pitch, c.yaw) = (0.0, 0.0, 0.0);
            run(&mut sim, 0.5, &c, |_| {});
            assert!(sim.state.angular_velocity.length() < 0.1, "after axis {axis}: {}", sim.state.angular_velocity);
            (c.roll, c.pitch, c.yaw) = (-sticks.0, -sticks.1, -sticks.2);
            run(&mut sim, 0.4, &c, |_| {});
            (c.roll, c.pitch, c.yaw) = (0.0, 0.0, 0.0);
            run(&mut sim, 0.5, &c, |_| {});
        }
        // Full right roll stick: the rate asked for.
        c.roll = 1.0;
        run(&mut sim, 0.5, &c, |_| {});
        let rolling = -sim.state.angular_velocity.z.to_degrees();
        println!("full roll stick: {rolling:.0} deg/s");
        assert!((rolling - p.max_rate).abs() < 0.1 * p.max_rate, "{rolling}");
    }

    /// A full stick held and let go: the rate asked for is not overshot by
    /// much, and the helicopter stops where the stick is let go. (Its
    /// integrals adding up all through the turn, roll, pitch and yaw
    /// overshot by 27, 20 and 20 % and swung back 6.8, 10.4 and 11.9
    /// degrees. And before the roll and pitch loops were damped, the roll
    /// overshot by 16 % yet.)
    #[test]
    fn a_turn_stops_where_the_stick_is_let_go() {
        let (p, _) = heli();
        let rates = crate::fc::BuiltinFc::new(p.clone()).rates;
        for (name, axis, most_over, most_back) in [("roll", 2, 0.05, 1.5), ("pitch", 0, 0.05, 1.5), ("yaw", 1, 0.08, 5.0)] {
            for stick in [1.0, -1.0] {
                let mut sim = flying(200.0, FlightMode::Acro);
                let mut c = Controls { armed: true, throttle: p.hover_throttle(), ..Controls::default() };
                run(&mut sim, 2.0, &c, |_| {});
                match axis {
                    2 => c.roll = stick,
                    0 => c.pitch = stick,
                    _ => c.yaw = stick,
                }
                let asked = rates.body_setpoint(&c)[axis];
                let mut peak = 0.0f32;
                run(&mut sim, 0.6, &c, |s| peak = peak.max(s.state.angular_velocity[axis] / asked));
                (c.roll, c.pitch, c.yaw) = (0.0, 0.0, 0.0);
                let (mut stopped, mut back, mut furthest) = (false, 0.0f32, 0.0f32);
                run(&mut sim, 1.0, &c, |s| {
                    let rate = s.state.angular_velocity[axis] * asked.signum();
                    stopped |= rate <= 0.0;
                    if stopped {
                        back -= rate * Sim::DT;
                        furthest = furthest.max(back);
                    }
                });
                let (over, back) = (peak - 1.0, furthest.to_degrees());
                println!("{name:5} stick {stick:4}: overshoots by {:4.1} %, swings back {back:.1} degrees", 100.0 * over);
                assert!(over < most_over && back < most_back, "{name} stick {stick}: overshoots by {over}, swings back {back} degrees");
            }
        }
    }

    /// The collective pulled or pushed all the way from the hover: the tail
    /// goes with it and the nose stays about where it was. (Left to the yaw
    /// rate's error it swung 20 degrees on the way up and 14 on the way
    /// down.)
    #[test]
    fn a_collective_punch_leaves_the_heading_where_it_was() {
        let (p, _) = heli();
        for (name, to, most) in [("up", 1.0, 9.0), ("to 8 degrees", 0.5 + 8.0 / 24.0, 4.0), ("down", 0.0, 11.0)] {
            let mut sim = flying(300.0, FlightMode::Acro);
            let mut c = Controls { armed: true, throttle: p.hover_throttle(), ..Controls::default() };
            run(&mut sim, 2.0, &c, |_| {});
            let before = sim.state.yaw();
            c.throttle = to;
            let mut swing = 0.0f32;
            run(&mut sim, 1.0, &c, |s| swing = swing.max((s.state.yaw() - before).abs().to_degrees()));
            println!("collective {name}: the nose swings {swing:.1} degrees");
            assert!(swing < most, "collective {name}: the nose swings {swing} degrees");
        }
        // With the motor stopped the rotor turns the body with nothing,
        // and the tail is left where it was.
        let (_, h) = heli();
        let mut sim = flying(300.0, FlightMode::Acro);
        let mut c = Controls { armed: true, throttle: p.hover_throttle(), ..Controls::default() };
        run(&mut sim, 2.0, &c, |_| {});
        c.throttle_hold = true;
        sim.step(&c);
        let held = sim.surface_commands[TAIL_SERVO];
        c.throttle = 1.0;
        sim.step(&c);
        assert!((sim.surface_commands[TAIL_SERVO] - held).abs() < 0.01 && held.abs() < 0.1, "tail {held} to {}; trim {}", sim.surface_commands[TAIL_SERVO], h.trim.tail);
    }

    /// Stick forward with the height held: it flies off nose down and
    /// settles at a speed.
    #[test]
    fn it_flies_forward() {
        let mut sim = flying(50.0, FlightMode::Angle);
        sim.tutor = Sim::TUTOR_HOLD_HEIGHT;
        let c = Controls { armed: true, throttle: 0.5, pitch: 1.0, ..Controls::default() };
        run(&mut sim, 20.0, &c, |_| {});
        let s = &sim.state;
        let speed = -(s.rotation.inverse() * s.velocity).z;
        println!(
            "forward flight at full stick: {speed:.1} m/s ({:.0} km/h), height {:.1} m, {:.0} rpm, {:.0} W, collective {:.1} deg",
            speed * 3.6,
            s.position.y,
            rpm(s.rotor_speed[0]),
            s.battery_current * s.battery_voltage,
            s.heli.collective.to_degrees()
        );
        assert!(speed > 15.0, "{speed}");
        assert!((s.position.y - 50.0).abs() < 5.0, "height {}", s.position.y);
        assert!(s.position.x.abs() < 0.3 * -s.position.z, "flew off sideways: {}", s.position);
    }

    /// Motor off (the arm switch is a model's throttle hold) in forward
    /// flight: lowered collective keeps the rotor turning from the air
    /// coming up through it, and a flare at the bottom turns the speed and
    /// the rotor's energy into a soft landing.
    #[test]
    fn it_autorotates_and_flares_to_a_landing() {
        let (p, h) = heli();
        let mut sim = flying(60.0, FlightMode::Angle);
        sim.state.velocity = Vec3::new(0.0, 0.0, -10.0);
        let mut c = Controls { armed: true, throttle: p.hover_throttle(), ..Controls::default() };
        run(&mut sim, 1.0, &c, |_| {});
        // Power off, collective down to three degrees negative.
        c.armed = false;
        let entry = sim.state.position.y;
        let (mut slowest, mut fastest) = (f32::MAX, 0.0f32);
        let mut gliding = (f32::MAX, 0.0f32);
        let mut sink = Vec::new();
        let mut touchdown = None;
        let mut t = 0.0;
        for _ in 0..40_000 {
            let s = &sim.state;
            let height = s.position.y - p.stance();
            let forward = -(s.rotation.inverse() * s.velocity).z;
            if height > 12.0 {
                // Gliding: a little nose down holds the speed.
                c.pitch = (0.05 * (10.0 - forward) + 0.1).clamp(-0.3, 0.4);
                c.throttle = 0.5 - 3.0 / 24.0;
                if t > 4.0 {
                    sink.push(-s.velocity.y);
                    gliding = (gliding.0.min(s.rotor_speed[0]), gliding.1.max(s.rotor_speed[0]));
                }
            } else if height > 2.5 {
                // The flare: nose up, which slows it and speeds the rotor.
                c.pitch = -0.7;
                c.throttle = 0.5 - 1.0 / 24.0;
            } else {
                // Level, and the collective pulled to cushion the landing.
                c.pitch = 0.0;
                c.throttle = (c.throttle + 0.6 * Sim::DT).min(1.0);
            }
            sim.step(&c);
            t += Sim::DT;
            let w = sim.state.rotor_speed[0];
            slowest = slowest.min(w);
            fastest = fastest.max(w);
            if sim.on_ground {
                touchdown = Some((sim.state.velocity, w, t));
                break;
            }
        }
        let (velocity, w, t) = touchdown.expect("never came down");
        let descent = sink.iter().sum::<f32>() / sink.len().max(1) as f32;
        println!(
            "autorotation from {entry:.0} m: {descent:.1} m/s down at {:.0}..{:.0} rpm; touchdown after {t:.1} s at {velocity:.2?} m/s, rotor {:.0} rpm (lowest {:.0}, highest {:.0})",
            rpm(gliding.0),
            rpm(gliding.1),
            rpm(w),
            rpm(slowest),
            rpm(fastest),
        );
        assert!((3.0..12.0).contains(&descent), "descent {descent} m/s");
        assert!(fastest < 1.2 * h.headspeed, "{} rpm", rpm(fastest));
        assert!(gliding.0 > 0.55 * h.headspeed, "rotor slowed to {} rpm in the glide", rpm(gliding.0));
        assert!(slowest > 0.4 * h.headspeed, "rotor slowed to {} rpm", rpm(slowest));
        assert!(velocity.y > -2.0, "landed hard: {velocity}");
        assert!(velocity.length() < 4.0, "landed fast: {velocity}");
        assert!(up(&sim) > 0.9);
    }

    /// The throttle hold stops the motor with the craft still armed and its
    /// controls working; let go, the governor brings the rotor back (a
    /// bailout from a practice autorotation).
    #[test]
    fn the_throttle_hold_stops_the_motor_and_lets_go_again() {
        let (p, h) = heli();
        let mut sim = flying(80.0, FlightMode::Angle);
        let mut c = Controls { armed: true, throttle: p.hover_throttle(), ..Controls::default() };
        run(&mut sim, 0.5, &c, |_| {});
        assert!(sim.motor_commands[0] > 0.5);
        c.throttle_hold = true;
        c.throttle = 0.5 - 2.0 / 24.0;
        let mut worked = false;
        run(&mut sim, 3.0, &c, |s| {
            assert_eq!(s.motor_commands[0], 0.0, "motor driven in the hold");
            worked |= s.surface_commands[SWASH_SERVOS[0]] != 0.0;
        });
        assert!(worked, "the swashplate stopped working in the hold");
        let held = sim.state.rotor_speed[0];
        println!("after 3 s held: {:.0} rpm, sinking {:.1} m/s", rpm(held), -sim.state.velocity.y);
        assert!(held > 0.5 * h.headspeed, "rotor slowed to {} rpm", rpm(held));
        c.throttle_hold = false;
        c.throttle = p.hover_throttle();
        run(&mut sim, 6.0, &c, |_| {});
        let back = sim.state.rotor_speed[0];
        println!("6 s after letting go: {:.0} rpm, at {:.1} m", rpm(back), sim.state.position.y);
        assert!(sim.motor_commands[0] > 0.5);
        assert!(back > 0.9 * h.headspeed, "rotor only back to {} rpm", rpm(back));
        assert!(up(&sim) > 0.9);
    }
}
