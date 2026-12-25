use glam::{Mat3, Quat, Vec3};

use crate::params::{DroneParams, PerRotor, Surfaces, MAX_ROTORS};

/// Full rigid-body, motor and battery state of the aircraft.
#[derive(Clone, Copy, Debug)]
pub struct State {
    /// World position of the centre of mass, m.
    pub position: Vec3,
    /// World velocity, m/s.
    pub velocity: Vec3,
    /// Body-to-world rotation.
    pub rotation: Quat,
    /// Angular velocity in the body frame, rad/s.
    pub angular_velocity: Vec3,
    /// Speed of each rotor, rad/s.
    pub rotor_speed: PerRotor,
    /// Specific force in the body frame, m/s²: what an ideal accelerometer
    /// reads. Zero in free fall, +g along body Y in a level hover.
    pub accel_body: Vec3,
    /// Charge drawn from the battery so far, amp-hours.
    pub battery_used_ah: f32,
    /// Battery terminal voltage under the present load, V.
    pub battery_voltage: f32,
    /// Current being drawn from the battery, A.
    pub battery_current: f32,
    /// A helicopter's rotor disc, inflow and governor.
    pub heli: crate::heli::HeliState,
}

impl Default for State {
    fn default() -> Self {
        Self {
            position: Vec3::ZERO,
            velocity: Vec3::ZERO,
            rotation: Quat::IDENTITY,
            angular_velocity: Vec3::ZERO,
            rotor_speed: [0.0; MAX_ROTORS],
            accel_body: Vec3::ZERO,
            battery_used_ah: 0.0,
            battery_voltage: 0.0,
            battery_current: 0.0,
            heli: Default::default(),
        }
    }
}

/// Thrust of a propeller turning backwards, as a fraction of its usual.
pub const REVERSED_THRUST: f32 = 0.6;

/// The most thrust a rotor gains from air coming up through its disc, as a
/// share of its static thrust. A fixed-pitch rotor sinking gains a little
/// at first, and then the wake comes back up through the disc and takes
/// more than that away again (see `DroneParams::wash_thrust_loss`).
const DESCENT_GAIN: f32 = 0.1;

/// Ground effect is worked out for a rotor this many times the size of the
/// real one. Cheeseman and Bennett's formula is for one rotor; four side by
/// side cushion each other, and measurements on quads show about a tenth
/// more thrust at a height of two rotor radii, which this gives.
const GROUND_EFFECT_RADIUS: f32 = 2.5;
/// The most `GROUND_EFFECT_RADIUS` rotor radii over four times the height
/// is taken to be: closer to the ground than that (1.4 radii) the thrust
/// rises no further, having gained a quarter.
const GROUND_EFFECT_MOST: f32 = 0.45;
/// Height, in rotor radii, at which ground effect has gone: it fades out
/// over the last quarter of it, so that nothing jumps where the sim stops
/// looking for the ground.
pub const GROUND_EFFECT_REACH: f32 = 8.0;

/// How much more thrust a rotor of `radius` makes `clearance` above a
/// surface than in free air, as a share of it: Cheeseman and Bennett's
/// formula for the effective radius, capped close to the ground and gone
/// `GROUND_EFFECT_REACH` radii up.
pub fn ground_effect_gain(radius: f32, clearance: f32) -> f32 {
    let ratio = (GROUND_EFFECT_RADIUS * radius / (4.0 * clearance.max(1e-6))).min(GROUND_EFFECT_MOST);
    let reach = GROUND_EFFECT_REACH * radius;
    (1.0 / (1.0 - ratio * ratio) - 1.0) * (1.0 - smoothstep(0.75 * reach, reach, clearance))
}

/// How the battery behaves, as the pilot chooses.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum BatteryMode {
    /// Always full: the voltage neither sags under load nor falls.
    Infinite,
    /// Sags under load and recovers, but never runs down.
    Sagging,
    /// Sags under load and runs down as charge is drawn: a real pack.
    #[default]
    Emptying,
}

/// The surroundings of the quad for one step, supplied by the sim.
#[derive(Clone, Copy, Debug)]
pub struct Surroundings {
    /// Velocity of the air mass, world frame, m/s.
    pub wind: Vec3,
    /// Height of each rotor above whatever is beneath it, m (infinite if nothing near).
    pub clearance: PerRotor,
    /// Per-rotor wake turbulence signal, roughly unit variance.
    pub turbulence: PerRotor,
    /// The motors are turning backwards (turtle mode): the props push the
    /// other way, and poorly, being shaped for the usual direction.
    pub reversed: bool,
    /// How the battery behaves.
    pub battery: BatteryMode,
    /// Something outside pulling on the craft (a tow line), if anything is.
    pub pull: Option<Pull>,
    /// The share of its thrust each rotor makes, 0..1: 1 for a whole one,
    /// less for one that is damaged (a chipped propeller). The motor turns
    /// it as hard as ever; the flight controller is not told.
    pub health: PerRotor,
}

/// A force on the craft from outside it: a tow line made fast to it, and
/// a hand steadying it on the ground.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Pull {
    /// The force, world frame, N.
    pub force: Vec3,
    /// Where it acts, relative to the centre of mass, body frame, m.
    pub at: Vec3,
    /// A turning moment besides, world frame, N·m: what a helper holding a
    /// wing tip does to keep the wings level before the ailerons have air
    /// to work with.
    pub moment: Vec3,
}

impl Default for Surroundings {
    fn default() -> Self {
        Self {
            wind: Vec3::ZERO,
            clearance: [f32::INFINITY; MAX_ROTORS],
            turbulence: [0.0; MAX_ROTORS],
            reversed: false,
            battery: BatteryMode::default(),
            pull: None,
            health: [1.0; MAX_ROTORS],
        }
    }
}

/// The air's force on a panel moving through it at `v` (body frame), with
/// its control surface adding `deflection` to the angle of attack and its
/// airbrake `brake` of the way out (0..1).
///
/// Below the stall, lift grows in proportion to the angle of attack, at the
/// slope a wing of its aspect ratio has, with the drag that making lift
/// costs. Beyond it the panel is a flat plate broadside to the air; the two
/// are blended over a few degrees.
fn panel_force(panel: &crate::params::Panel, v: Vec3, deflection: f32, brake: f32, air_density: f32) -> Vec3 {
    let chord = Vec3::NEG_Z;
    let span = chord.cross(panel.normal);
    // Air sliding along the span does nothing.
    let v = v - span * v.dot(span);
    let speed = v.length();
    if speed < 0.05 {
        return Vec3::ZERO;
    }
    let heading = v / speed;
    let alpha = (-v.dot(panel.normal)).atan2(v.dot(chord)) + panel.incidence + deflection;
    // Past a right angle the panel flies backwards: fold the angle back.
    let alpha = if alpha > std::f32::consts::PI {
        alpha - std::f32::consts::TAU
    } else if alpha < -std::f32::consts::PI {
        alpha + std::f32::consts::TAU
    } else {
        alpha
    };
    let slope = std::f32::consts::TAU * panel.aspect / (panel.aspect + 2.0);
    let stalled = smoothstep(panel.stall - 0.035, panel.stall + 0.07, alpha.abs());
    let attached = slope * alpha.clamp(-panel.stall, panel.stall);
    let lift = (1.0 - stalled) * attached + stalled * (2.0 * alpha).sin();
    let induced = attached * attached / (std::f32::consts::PI * panel.aspect * 0.8);
    let drag = panel.drag
        + (1.0 - stalled) * induced
        + stalled * 2.0 * alpha.sin() * alpha.sin();
    // An airbrake out spoils some of the lift and stands in the wind.
    let (lift, drag) = match panel.airbrake {
        Some(airbrake) if brake > 0.0 => (lift * (1.0 - airbrake.lift * brake), drag + airbrake.drag * brake),
        _ => (lift, drag),
    };
    // Lift is square to the motion, on the side the normal is.
    let across = panel.normal - heading * panel.normal.dot(heading);
    let across = across.normalize_or_zero();
    0.5 * air_density * speed * speed * panel.area * (across * lift - heading * drag)
}

/// The body rate `spin` (body frame) after `dt` of turning freely, with
/// principal moments `inertia` and the rotors' angular momentum `rotors`:
/// Euler's equations, I dω/dt = -ω × (Iω + h), taken one step of backward
/// Euler with one Newton iteration (as Box2D and Bullet do it). Taken
/// forward, as it was, each step adds a little energy, more the faster the
/// frame turns: a frame left tumbling at a few hundred rad/s, as a hard hit
/// on a steep slope leaves it, spun up without end and went to NaN within a
/// second. Taken this way it does not gain energy; it loses a little, the
/// more the faster it turns.
fn gyroscopic(spin: Vec3, inertia: Vec3, rotors: Vec3, dt: f32) -> Vec3 {
    let i = Mat3::from_diagonal(inertia);
    let momentum = inertia * spin + rotors;
    let residual = dt * spin.cross(momentum);
    let jacobian = i + dt * (skew(spin) * i - skew(momentum));
    let step = jacobian.inverse() * residual;
    if step.is_finite() {
        spin - step
    } else {
        spin
    }
}

/// The matrix that takes `b` to `a × b`.
fn skew(a: Vec3) -> Mat3 {
    Mat3::from_cols(Vec3::new(0.0, a.z, -a.y), Vec3::new(-a.z, 0.0, a.x), Vec3::new(a.y, -a.x, 0.0))
}

fn smoothstep(lo: f32, hi: f32, x: f32) -> f32 {
    let t = ((x - lo) / (hi - lo)).clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

impl State {
    /// Heading in radians about +Y (positive = nose to the left).
    pub fn yaw(&self) -> f32 {
        let mut f = self.rotation * Vec3::NEG_Z;
        if f.x.abs() + f.z.abs() < 1e-4 {
            // Nose pointing straight up or down: fall back to the belly/top axis.
            f = self.rotation * Vec3::Y;
        }
        (-f.x).atan2(-f.z)
    }

    /// The state `dt` seconds on, assuming it keeps coasting at its current
    /// linear and angular velocity. For display between simulation steps.
    pub fn extrapolated(&self, dt: f32) -> State {
        State {
            position: self.position + self.velocity * dt,
            rotation: (self.rotation * Quat::from_scaled_axis(self.angular_velocity * dt))
                .normalize(),
            ..*self
        }
    }

    /// Every number finite and the rotation a unit quaternion: a state the
    /// sim can go on from.
    pub fn is_sound(&self) -> bool {
        let h = &self.heli;
        self.position.is_finite()
            && self.velocity.is_finite()
            && self.rotation.is_finite()
            && (self.rotation.length_squared() - 1.0).abs() < 1e-4
            && self.angular_velocity.is_finite()
            && self.rotor_speed.iter().all(|w| w.is_finite())
            && self.accel_body.is_finite()
            && [self.battery_used_ah, self.battery_voltage, self.battery_current].iter().all(|x| x.is_finite())
            && h.flap.is_finite()
            && [h.inflow, h.tail_inflow, h.governor, h.governor_integral, h.collective, h.power]
                .iter()
                .all(|x| x.is_finite())
    }

    /// Advance the state by `dt` seconds. `signals` are the ESC inputs, 0..1:
    /// the fraction of battery voltage each motor is driven with; `surfaces`
    /// where the control surfaces are, -1..1.
    /// Semi-implicit Euler; intended for dt around 1 ms.
    pub fn integrate(
        &mut self,
        p: &DroneParams,
        signals: PerRotor,
        surfaces: Surfaces,
        around: &Surroundings,
        dt: f32,
    ) {
        let to_body = self.rotation.inverse();
        let air_velocity = to_body * (self.velocity - around.wind);
        let spin = self.angular_velocity;
        let disc_area = std::f32::consts::PI * p.prop_radius * p.prop_radius;

        let signals = signals.map(|s| s.clamp(0.0, 1.0));
        // The flight controller, receiver and video draw their power
        // whatever the motors do, for as long as the pack has any to give.
        let open = self.open_circuit_voltage(p, around.battery);
        let electronics = if open > 1.0 { p.electronics_power / open } else { 0.0 };
        let volts = self.battery_voltage_for(p, signals, electronics, around.battery);
        let kt = p.motor_kt();

        let mut force = Vec3::ZERO;
        let mut torque = Vec3::ZERO;
        let mut rotor_momentum = Vec3::ZERO;
        // Speed of the air the first propeller throws back, for what sits
        // in its wash.
        let mut wash = Vec3::ZERO;
        let mut battery_current = 0.0;
        if let Some(h) = &p.heli {
            let (f, t, current, w) = crate::heli::step(
                self,
                p,
                h,
                signals[0],
                surfaces,
                air_velocity,
                around.clearance[0],
                around.turbulence[0],
                self.open_circuit_voltage(p, around.battery),
                dt,
            );
            // (A damaged rotor: the main one makes its share of the force.)
            force += f * around.health[0];
            torque += t;
            battery_current = current;
            wash = w;
        }
        for (i, mount) in p.motors.iter().enumerate().filter(|_| p.heli.is_none()) {
            let w = self.rotor_speed[i];

            // --- Motor: current from the voltage left over after back-EMF.
            let current = if signals[i] > 0.0 {
                ((signals[i] * volts - w / p.motor_kv) / p.motor_resistance)
                    .clamp(-p.brake_current, p.max_current)
            } else {
                0.0 // ESC off: the rotor coasts
            };
            battery_current += signals[i] * current;

            // --- Rotor aerodynamics, from the air's velocity at this hub.
            let hub = air_velocity + spin.cross(mount.position);
            let axis = mount.axis;
            let axial = hub.dot(axis); // positive: climbing along the thrust axis
            let edge_on = hub - axis * axial;
            // How level the disc is; ground effect needs it facing down.
            let levelness = (self.rotation * axis).y.max(0.0);
            let static_thrust = p.thrust_coeff * w * w;

            // Thrust fades as the air comes down through the disc (climbing),
            // and grows a little when it comes up through it: at first by
            // as much as it fades, levelling off at `DESCENT_GAIN`.
            let advance = axial / (p.pitch_per_radian * w.max(50.0));
            let inflow = if advance < 0.0 {
                1.0 + DESCENT_GAIN * (-advance / DESCENT_GAIN).tanh()
            } else {
                (1.0 - advance).max(0.0)
            };
            // Air crossing the disc edge-on adds lift ("translational lift").
            let across = (edge_on.length() / (w * p.prop_radius).max(1.0)).min(0.5);
            let translational = 1.0 + 1.5 * across * across;

            // Descending into its own wake, a rotor recirculates dirty air:
            // thrust drops and fluctuates. Worst when sinking at about the
            // speed the rotor blows air down; sideways motion leaves the wake behind.
            // The loss there is more than the gain above: held at its speed,
            // a rotor makes less thrust in its wake than in the hover.
            let downwash = (static_thrust / (2.0 * p.air_density * disc_area))
                .sqrt()
                .max(0.5);
            let sink = -axial / downwash;
            let in_wake = smoothstep(0.2, 0.8, sink)
                * (1.0 - smoothstep(1.4, 2.2, sink))
                * (1.0 - edge_on.length() / (2.5 * downwash)).max(0.0);
            // The fluctuation is a share of the thrust that is left.
            let wake = (1.0 - in_wake * p.wash_thrust_loss)
                * (1.0 - in_wake * p.wash_turbulence * around.turbulence[i]);

            // Close to a surface the downwash is cushioned and thrust rises.
            let ground_effect = 1.0
                + ground_effect_gain(p.prop_radius, around.clearance[i]) * levelness * levelness;

            let thrust = static_thrust
                * mount.efficiency
                * inflow
                * translational
                * wake.max(0.0)
                * ground_effect
                * around.health[i];
            // A prop moving into its own airflow is easier to turn.
            let load_torque = p.torque_coeff * static_thrust * (0.4 + 0.6 * inflow.min(1.0));
            // A spinning rotor dragged edge-on through the air resists it.
            let rotor_drag = -p.rotor_drag_coeff * w * edge_on;

            // Backwards, a prop makes a little over half its thrust.
            let turn = if around.reversed { -1.0 } else { 1.0 };
            let thrust = if around.reversed { -REVERSED_THRUST * thrust } else { thrust };
            let rotor_force = axis * thrust + rotor_drag;
            if i == 0 {
                // Momentum theory: far behind the disc the air has gained
                // this much speed.
                let through = axial.max(0.0);
                let gained = (through * through
                    + 2.0 * thrust.max(0.0) / (p.air_density * disc_area))
                    .sqrt()
                    - through;
                wash = -axis * gained;
            }
            force += rotor_force;
            torque += mount.position.cross(rotor_force);

            // --- Rotor speed, and what turning the rotor does to the frame.
            let shaft_torque = kt * current - p.rotor_friction * w;
            let new_w = (w + (shaft_torque - load_torque) / p.rotor_inertia * dt).max(0.0);
            // The frame feels the opposite of what the motor does to the rotor:
            // holding it against prop drag, and spinning it up or down.
            torque += axis
                * (turn * mount.reaction * (load_torque + p.rotor_inertia * (new_w - w) / dt));
            self.rotor_speed[i] = new_w;
            // Clockwise props (reaction +1) spin about the axis backwards.
            rotor_momentum -= axis * (turn * mount.reaction * p.rotor_inertia * new_w);
        }

        let battery_current = battery_current + electronics;
        self.battery_current = battery_current;
        self.battery_voltage = self.open_circuit_voltage(p, around.battery)
            - battery_current * battery_resistance(p, around.battery);
        // Counted whatever the mode, for the flight readout's mAh used.
        self.battery_used_ah = (self.battery_used_ah + battery_current * dt / 3600.0).max(0.0);

        // Airframe drag.
        force -= 0.5 * p.air_density * p.drag_area * air_velocity.length() * air_velocity;
        torque -= p.angular_drag * spin;
        // The gyroscopic reaction of the frame and of its spinning rotors to
        // the frame turning is taken below, implicitly.

        // Wing, tail and fuselage.
        for panel in &p.panels {
            // The panel's own velocity through the air it sits in.
            let v = air_velocity + spin.cross(panel.position) - wash * panel.wash;
            let deflection = panel.control.deflection(&surfaces);
            let brake = panel.airbrake.map_or(0.0, |a| surfaces[a.channel].clamp(0.0, 1.0));
            let f = panel_force(panel, v, deflection, brake, p.air_density);
            force += f;
            torque += panel.position.cross(f);
        }

        // What pulls on it from outside: felt by the accelerometer as any
        // other force is, and turning the craft about where it acts.
        if let Some(pull) = around.pull {
            let f = to_body * pull.force;
            force += f;
            torque += pull.at.cross(f) + to_body * pull.moment;
        }

        self.accel_body = force / p.mass;
        let accel = self.rotation * self.accel_body - Vec3::Y * p.gravity;

        self.velocity += accel * dt;
        self.position += self.velocity * dt;
        self.angular_velocity =
            gyroscopic(spin + torque / p.inertia * dt, p.inertia, rotor_momentum, dt);
        self.rotation =
            (self.rotation * Quat::from_scaled_axis(self.angular_velocity * dt)).normalize();
    }

    /// Battery voltage with the motors drawing what these signals ask for.
    /// Voltage and current depend on each other; ignoring the ESC current
    /// limits there is an exact solution, used here. The steady current
    /// of the `electronics` sags it a little besides.
    fn battery_voltage_for(&self, p: &DroneParams, signals: PerRotor, electronics: f32, mode: BatteryMode) -> f32 {
        let open = self.open_circuit_voltage(p, mode) - electronics * battery_resistance(p, mode);
        // I = sum u (u V - e) / R  and  V = open - I Rb
        let (mut uu, mut ue) = (0.0, 0.0);
        for (u, w) in signals.iter().zip(self.rotor_speed).take(p.rotors()) {
            uu += u * u;
            ue += u * w / p.motor_kv;
        }
        let k = battery_resistance(p, mode) / p.motor_resistance;
        ((open + k * ue) / (1.0 + k * uu)).clamp(0.5 * open, 1.1 * open)
    }

    /// The pack's voltage at no load: falling as charge is drawn, unless it
    /// never runs down.
    fn open_circuit_voltage(&self, p: &DroneParams, mode: BatteryMode) -> f32 {
        match mode {
            BatteryMode::Emptying => p.open_circuit_voltage(self.battery_used_ah),
            BatteryMode::Infinite | BatteryMode::Sagging => p.open_circuit_voltage(0.0),
        }
    }
}

/// The pack's internal resistance, which makes it sag under load: none for
/// a battery that never sags.
fn battery_resistance(p: &DroneParams, mode: BatteryMode) -> f32 {
    match mode {
        BatteryMode::Infinite => 0.0,
        BatteryMode::Sagging | BatteryMode::Emptying => p.battery_resistance,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn energy(spin: Vec3, inertia: Vec3) -> f32 {
        0.5 * (inertia * spin * spin).element_sum()
    }

    #[test]
    fn a_tumbling_frame_does_not_spin_itself_up() {
        // A whoop's, a racer's and a heavy-lift quad's moments; spins from
        // a gentle tumble to what a hard hit leaves a whoop with, about all
        // three axes, near the unstable middle one too.
        for inertia in [
            Vec3::new(1.2e-5, 2.0e-5, 1.0e-5),
            Vec3::new(0.0030, 0.0050, 0.0025),
            Vec3::new(0.12, 0.22, 0.12),
        ] {
            for start in [
                Vec3::new(20.0, 0.1, 15.0),
                Vec3::new(0.2, 80.0, 0.3),
                Vec3::new(300.0, -200.0, 250.0),
                Vec3::new(-2000.0, 1500.0, 800.0),
            ] {
                let mut spin = start;
                let mut e = energy(spin, inertia);
                for _ in 0..20_000 {
                    spin = gyroscopic(spin, inertia, Vec3::ZERO, 0.001);
                    let now = energy(spin, inertia);
                    assert!(spin.is_finite() && now <= e * (1.0 + 1e-5), "{inertia} {start}: {spin}");
                    e = now;
                }
            }
        }
    }

    #[test]
    fn a_frame_turning_slowly_keeps_its_momentum() {
        // At flying rates the implicit step changes nothing to speak of:
        // the angular momentum keeps its size over ten seconds.
        let inertia = Vec3::new(0.0030, 0.0050, 0.0025);
        let mut spin = Vec3::new(6.0, 0.5, 4.0);
        let start = (inertia * spin).length();
        for _ in 0..10_000 {
            spin = gyroscopic(spin, inertia, Vec3::ZERO, 0.001);
        }
        let end = (inertia * spin).length();
        assert!((end / start - 1.0).abs() < 0.01, "{start} -> {end}");
    }
}
