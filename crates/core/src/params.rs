use glam::Vec3;

use crate::airframe::Airframe;

/// The most rotors an airframe can have.
pub const MAX_ROTORS: usize = 12;
/// One value per rotor, in the order of [`DroneParams::motors`]. Entries past
/// the airframe's last rotor are zero.
pub type PerRotor = [f32; MAX_ROTORS];

/// The most control surface channels an airframe can have.
pub const MAX_SURFACES: usize = 4;
/// Control surface channels, each -1..1: [`AILERON`] (positive rolls right),
/// [`ELEVATOR`] (positive pitches the nose up), [`RUDDER`] (positive swings
/// the nose right) and a spare.
pub type Surfaces = [f32; MAX_SURFACES];
pub const AILERON: usize = 0;
pub const ELEVATOR: usize = 1;
pub const RUDDER: usize = 2;

/// One flat piece of wing, tail or fuselage. The air's force on it is worked
/// out from the air it meets there, so a wing in pieces rolls, damps, stalls
/// and drops a tip by itself.
#[derive(Clone, Copy, Debug)]
pub struct Panel {
    /// Where its lift acts (a quarter of the chord back from the leading
    /// edge), relative to the centre of mass, body frame, m.
    pub position: Vec3,
    /// Unit vector its lift points along when the air meets it from below:
    /// up for a wing, sideways for a fin. Its chord lies along body Z.
    pub normal: Vec3,
    /// Area, m².
    pub area: f32,
    /// Aspect ratio of the whole surface it is a piece of (span² / area).
    pub aspect: f32,
    /// Angle of attack it makes lift at when the body flies level, rad:
    /// how it is set on the fuselage plus what its camber is worth.
    pub incidence: f32,
    /// Angle of attack at which it stalls, rad.
    pub stall: f32,
    /// Drag coefficient at zero lift.
    pub drag: f32,
    /// The control surface on it, if any: its channel, and the change in
    /// angle of attack full deflection is worth, rad (signed).
    pub control: Option<(usize, f32)>,
    /// How much of the propeller's wash blows over it, 0..1.
    pub wash: f32,
}

/// One motor/propeller on the airframe.
#[derive(Clone, Copy, Debug)]
pub struct MotorMount {
    /// Position of the rotor hub relative to the centre of mass, body frame, metres.
    pub position: Vec3,
    /// Sign of the reaction torque the spinning prop puts on the body about +Y.
    /// A prop turning clockwise seen from above gives `+1.0`.
    pub reaction: f32,
    /// Share of its thrust this rotor makes where it sits, 0..1: less than
    /// one for the lower rotor of a coaxial pair, working in the wash of
    /// the one above.
    pub efficiency: f32,
    /// Unit vector its thrust points along, body frame: up on a
    /// multirotor, forward on a plane.
    pub axis: Vec3,
}

/// Physical description of a multirotor. Defaults model a typical 5" quad on
/// a 6S battery; [`Airframe::params`] has the others. The numbers are
/// estimates, not measurements of real aircraft.
#[derive(Clone, Debug)]
pub struct DroneParams {
    // --- Airframe ---
    /// Which of the airframes this describes.
    pub airframe: Airframe,
    /// All-up weight, kg.
    pub mass: f32,
    /// Principal moments of inertia about body X (pitch), Y (yaw), Z (roll), kg·m².
    pub inertia: Vec3,
    /// The rotors, at most [`MAX_ROTORS`]. A quad's are in Betaflight's
    /// order: rear-right, front-right, rear-left, front-left.
    pub motors: Vec<MotorMount>,
    /// Wing, tail and fuselage, on a plane; a helicopter's fins; none on a
    /// multirotor.
    pub panels: Vec<Panel>,
    /// The rotor system of a helicopter; `None` for everything else.
    pub heli: Option<crate::heli::Heli>,
    /// Drag area (Cd·A) of the frame seen along each body axis, m².
    pub drag_area: Vec3,
    /// Rotational drag, N·m per rad/s.
    pub angular_drag: f32,

    // --- Propeller ---
    /// Prop radius, m.
    pub prop_radius: f32,
    /// Static thrust per (rad/s)², N·s².
    pub thrust_coeff: f32,
    /// Prop drag torque per newton of static thrust, m.
    pub torque_coeff: f32,
    /// How far the prop advances through still air per radian of rotation
    /// before it stops making thrust, m. Sets how thrust fades with airspeed
    /// along the thrust axis.
    pub pitch_per_radian: f32,
    /// Sideways drag of a spinning rotor moving edge-on through the air,
    /// N per (m/s) per (rad/s). The main drag on a quad at modest tilt.
    pub rotor_drag_coeff: f32,
    /// Moment of inertia of one prop plus motor bell, kg·m².
    pub rotor_inertia: f32,

    // --- Motor and ESC ---
    /// Motor velocity constant, rad/s per volt.
    pub motor_kv: f32,
    /// Winding plus ESC resistance, ohms.
    pub motor_resistance: f32,
    /// ESC current limit when driving, A.
    pub max_current: f32,
    /// ESC current limit when braking (slowing the prop actively), A.
    pub brake_current: f32,
    /// Bearing and windage loss, N·m per rad/s.
    pub rotor_friction: f32,

    // --- Battery ---
    /// Cells in series.
    pub cells: u32,
    /// A full cell's resting voltage: 4.20, or 4.35 for a high-voltage
    /// (LiHV) one charged as such.
    pub full_cell_voltage: f32,
    /// Capacity, amp-hours.
    pub capacity_ah: f32,
    /// Internal resistance of the whole pack plus wiring, ohms.
    pub battery_resistance: f32,

    // --- Rotor wake effects ---
    /// Mean thrust lost at the worst of descending through one's own wake, 0..1.
    pub wash_thrust_loss: f32,
    /// Size of the random thrust fluctuation there, as a fraction of thrust.
    pub wash_turbulence: f32,

    // --- Built-in flight controller ---
    /// Thrust fraction commanded while armed at zero throttle, 0..1.
    pub idle: f32,
    /// Turn rate full stick asks for in roll and pitch, deg/s. The
    /// autopilots are set up for the same.
    pub max_rate: f32,

    // --- Environment ---
    /// Air density, kg/m³.
    pub air_density: f32,
    /// Gravitational acceleration, m/s².
    pub gravity: f32,

    // --- Contact ---
    /// The airframe as the world sees it: spheres of `collision_radius`
    /// centred on these body-frame points: its feet, its body, and on the
    /// big airframes its rotors.
    pub contact_points: Vec<Vec3>,
    /// How many of them, from the first, are wheels: they roll freely fore
    /// and aft and grip sideways.
    pub wheels: usize,
    /// Radius of each contact sphere, m.
    pub collision_radius: f32,
    /// Fraction of impact speed kept after bouncing off something.
    pub restitution: f32,
    /// Sliding friction coefficient against the world.
    pub friction: f32,
}

impl Default for DroneParams {
    fn default() -> Self {
        // 220 mm wheelbase, true X; rotor discs a little above the centre of mass.
        let (a, h) = (0.078, 0.015);
        Self {
            airframe: Airframe::Racer,
            mass: 0.65,
            inertia: Vec3::new(0.0030, 0.0050, 0.0025),
            motors: vec![
                MotorMount {
                    position: Vec3::new(a, h, a),
                    reaction: 1.0,
                    efficiency: 1.0,
                    axis: Vec3::Y,
                },
                MotorMount {
                    position: Vec3::new(a, h, -a),
                    reaction: -1.0,
                    efficiency: 1.0,
                    axis: Vec3::Y,
                },
                MotorMount {
                    position: Vec3::new(-a, h, a),
                    reaction: -1.0,
                    efficiency: 1.0,
                    axis: Vec3::Y,
                },
                MotorMount {
                    position: Vec3::new(-a, h, -a),
                    reaction: 1.0,
                    efficiency: 1.0,
                    axis: Vec3::Y,
                },
            ],
            panels: Vec::new(),
            heli: None,
            drag_area: Vec3::new(0.010, 0.015, 0.008),
            angular_drag: 0.0005,

            prop_radius: 0.0635,
            thrust_coeff: 1.42e-6,
            torque_coeff: 0.012,
            pitch_per_radian: 0.0174,
            rotor_drag_coeff: 7.7e-5,
            rotor_inertia: 6.5e-6,

            // 1950 KV.
            motor_kv: 1950.0 * std::f32::consts::TAU / 60.0,
            motor_resistance: 0.075,
            max_current: 60.0,
            brake_current: 30.0,
            rotor_friction: 4.0e-6,

            cells: 6,

            full_cell_voltage: 4.20,
            capacity_ah: 1.3,
            battery_resistance: 0.030,

            wash_thrust_loss: 0.15,
            wash_turbulence: 0.30,

            idle: 0.01,
            max_rate: 720.0,

            air_density: 1.225,
            gravity: 9.81,

            contact_points: vec![
                Vec3::new(a, -0.01, a),
                Vec3::new(a, -0.01, -a),
                Vec3::new(-a, -0.01, a),
                Vec3::new(-a, -0.01, -a),
                Vec3::new(0.0, 0.01, 0.0),
            ],
            wheels: 0,
            collision_radius: 0.05,
            restitution: 0.25,
            friction: 0.6,
        }
    }
}

impl DroneParams {
    /// Motor torque per amp, N·m/A (the reciprocal of KV in SI units).
    pub fn motor_kt(&self) -> f32 {
        1.0 / self.motor_kv
    }

    /// Resting voltage of the pack with `used_ah` drawn from it. Past its
    /// capacity a spent LiPo has nothing left: the voltage collapses within
    /// another twentieth of it, and the motors with it.
    pub fn open_circuit_voltage(&self, used_ah: f32) -> f32 {
        const SPENT: f32 = 0.05;
        let over = used_ah / self.capacity_ah - 1.0;
        if over > 0.0 {
            return self.cells as f32 * 3.20 * (1.0 - over / SPENT).max(0.0);
        }
        // Typical LiPo cell: (fraction remaining, volts).
        const CURVE: [(f32, f32); 6] = [
            (0.0, 3.20),
            (0.1, 3.50),
            (0.2, 3.65),
            (0.5, 3.80),
            (0.9, 4.05),
            (1.0, 4.20),
        ];
        let left = (1.0 - used_ah / self.capacity_ah).clamp(0.0, 1.0);
        let i = CURVE
            .iter()
            .rposition(|&(f, _)| f <= left)
            .unwrap_or(0)
            .min(CURVE.len() - 2);
        let ((f0, v0), (f1, v1)) = (CURVE[i], CURVE[i + 1]);
        // A high-voltage cell's lead is greatest when full and gone by the
        // last fifth: estimated, not measured.
        let lead = (self.full_cell_voltage - 4.20) * ((left - 0.2) / 0.8).max(0.0);
        self.cells as f32 * (v0 + (v1 - v0) * (left - f0) / (f1 - f0) + lead)
    }

    /// Rotor speed (rad/s) a motor settles at in still air for an ESC signal
    /// (0..1) and battery voltage.
    pub fn steady_rotor_speed(&self, signal: f32, volts: f32) -> f32 {
        // Motor torque = load torque:  kt (u V - w / kv) / R = kq w² + f w
        let kt = self.motor_kt();
        let a = self.torque_coeff * self.thrust_coeff;
        let b = kt / (self.motor_kv * self.motor_resistance) + self.rotor_friction;
        let c = kt * signal * volts / self.motor_resistance;
        (-b + (b * b + 4.0 * a * c).sqrt()) / (2.0 * a)
    }

    /// Static thrust of one motor (N) for an ESC signal on a full, unloaded battery.
    pub fn static_thrust(&self, signal: f32) -> f32 {
        let w = self.steady_rotor_speed(signal, self.open_circuit_voltage(0.0));
        self.thrust_coeff * w * w
    }

    /// Throttle stick position (0..1) at which the built-in controller hovers.
    pub fn hover_throttle(&self) -> f32 {
        if let Some(h) = &self.heli {
            // The stick sets the collective, from one end of its range to
            // the other.
            return (0.5 + 0.5 * h.trim.collective / h.collective_range).clamp(0.0, 1.0);
        }
        // It commands thrust fractions and sends their square root to the ESCs.
        let fraction = self.hover_signal().powi(2);
        ((fraction - self.idle) / (1.0 - self.idle)).clamp(0.0, 1.0)
    }

    /// ESC signal (0..1) that hovers on a full battery, ignoring voltage sag.
    pub fn hover_signal(&self) -> f32 {
        let lifting: f32 = self.motors.iter().map(|m| m.efficiency).sum();
        let need = self.mass * self.gravity / lifting;
        let (mut lo, mut hi) = (0.0f32, 1.0f32);
        for _ in 0..30 {
            let mid = 0.5 * (lo + hi);
            if self.static_thrust(mid) < need {
                lo = mid;
            } else {
                hi = mid;
            }
        }
        0.5 * (lo + hi)
    }

    /// Whether it flies on a wing.
    pub fn is_plane(&self) -> bool {
        self.airframe.layout() == crate::airframe::Layout::Plane
    }

    /// Whether it is a helicopter.
    pub fn is_heli(&self) -> bool {
        self.heli.is_some()
    }

    /// How many rotors the airframe has.
    pub fn rotors(&self) -> usize {
        self.motors.len()
    }

    /// Height of the centre of mass above the ground it stands on, m.
    pub fn stance(&self) -> f32 {
        let lowest = self.contact_points.iter().map(|p| p.y).fold(f32::MAX, f32::min);
        self.collision_radius - lowest
    }

    /// How hard the rotors can turn the airframe: angular acceleration
    /// (rad/s² about body X, Y, Z) for a full-scale difference in thrust
    /// between the rotors on either side of the axis. Flight controllers'
    /// gains go with its inverse.
    pub fn authority(&self) -> Vec3 {
        let full = self.static_thrust(1.0);
        let (reach_x, reach_z) = self.reach();
        let mut torque = Vec3::ZERO;
        for m in &self.motors {
            let thrust = full * m.efficiency;
            // A mixer drives each rotor in proportion to its lever arm.
            torque.x += thrust * m.position.z * m.position.z / reach_z;
            torque.z += thrust * m.position.x * m.position.x / reach_x;
            torque.y += thrust * self.torque_coeff;
        }
        torque / self.inertia
    }

    /// Largest distance of a rotor from the centre of mass sideways (along
    /// X) and fore and aft (along Z), m.
    pub fn reach(&self) -> (f32, f32) {
        let far = |f: fn(&MotorMount) -> f32| self.motors.iter().map(f).fold(1e-3, f32::max);
        (far(|m| m.position.x.abs()), far(|m| m.position.z.abs()))
    }

    /// Time a rotor takes to follow a small change of its ESC signal around
    /// the hover, s.
    pub fn motor_lag(&self) -> f32 {
        let w = self.steady_rotor_speed(self.hover_signal(), self.open_circuit_voltage(0.0));
        let electrical = self.motor_kt() / (self.motor_kv * self.motor_resistance);
        let aerodynamic = 2.0 * self.torque_coeff * self.thrust_coeff * w;
        self.rotor_inertia / (electrical + self.rotor_friction + aerodynamic)
    }
}

#[cfg(test)]
mod tests {
    use crate::Airframe;

    #[test]
    fn a_high_voltage_pack_starts_higher_and_ends_the_same() {
        let hv = Airframe::Air75.params();
        let plain = super::DroneParams { full_cell_voltage: 4.20, ..hv.clone() };
        let at = |p: &super::DroneParams, used: f32| p.open_circuit_voltage(used * p.capacity_ah);
        assert!((at(&hv, 0.0) - 4.35).abs() < 1e-4 && (at(&plain, 0.0) - 4.20).abs() < 1e-4);
        assert!(at(&hv, 0.5) > at(&plain, 0.5));
        assert_eq!(at(&hv, 0.9), at(&plain, 0.9));
        // Never rising as it empties.
        assert!((0..100).all(|i| at(&hv, i as f32 * 0.01) >= at(&hv, (i + 1) as f32 * 0.01)));
    }
}
