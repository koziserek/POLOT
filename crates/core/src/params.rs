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
/// the nose right) and [`SPOILER`] (0 in, 1 right out: airbrakes).
pub type Surfaces = [f32; MAX_SURFACES];
pub const AILERON: usize = 0;
pub const ELEVATOR: usize = 1;
pub const RUDDER: usize = 2;
pub const SPOILER: usize = 3;

/// What moves the control surface on a panel: one channel (an aileron, an
/// elevator, a rudder) or two added together (an elevon: elevator and
/// aileron), each with the change in angle of attack its full deflection
/// is worth, rad (signed).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Control {
    /// The channels and what each is worth; a worth of zero is no channel.
    pub mix: [(usize, f32); 2],
    /// The most the two together can change the angle of attack by, either
    /// way, rad: where the surface's travel ends.
    pub throw: f32,
}

impl Control {
    /// No control surface.
    pub const NONE: Control = Control { mix: [(0, 0.0); 2], throw: 0.0 };

    /// A surface on one channel.
    pub const fn one(channel: usize, worth: f32) -> Control {
        Control { mix: [(channel, worth), (0, 0.0)], throw: worth.abs() }
    }

    /// A surface that answers two channels, their deflections added and
    /// held to `throw`.
    pub const fn two(first: (usize, f32), second: (usize, f32), throw: f32) -> Control {
        Control { mix: [first, second], throw }
    }

    /// Whether there is a surface at all.
    pub fn is_some(&self) -> bool {
        self.mix[0].1 != 0.0
    }

    /// The channels it answers, with what each is worth.
    pub fn channels(&self) -> impl Iterator<Item = (usize, f32)> + '_ {
        self.mix.iter().copied().filter(|&(_, worth)| worth != 0.0)
    }

    /// What `channel` is worth on it (zero if it does not answer it).
    pub fn worth(&self, channel: usize) -> f32 {
        self.channels().find(|&(c, _)| c == channel).map_or(0.0, |(_, worth)| worth)
    }

    /// The change in angle of attack with the channels where `surfaces`
    /// has them, rad.
    pub fn deflection(&self, surfaces: &Surfaces) -> f32 {
        let [(first, worth), (second, also)] = self.mix;
        if worth == 0.0 {
            return 0.0;
        }
        let deflection = worth * surfaces[first].clamp(-1.0, 1.0);
        if also == 0.0 {
            return deflection;
        }
        (deflection + also * surfaces[second].clamp(-1.0, 1.0)).clamp(-self.throw, self.throw)
    }
}

/// A spoiler (an airbrake) that rises out of a panel's top.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Airbrake {
    /// Its channel: 0 is in, 1 right out.
    pub channel: usize,
    /// What it adds to the panel's drag coefficient right out.
    pub drag: f32,
    /// The share of the panel's lift it spoils right out, 0..1.
    pub lift: f32,
}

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
    /// How wide this piece is along its span, m: its chord is its area
    /// over this. For drawing it; the forces do not use it.
    pub span: f32,
    /// Aspect ratio of the whole surface it is a piece of (span² / area).
    pub aspect: f32,
    /// Angle of attack it makes lift at when the body flies level, rad:
    /// how it is set on the fuselage plus what its camber is worth.
    pub incidence: f32,
    /// Angle of attack at which it stalls, rad.
    pub stall: f32,
    /// Drag coefficient at zero lift.
    pub drag: f32,
    /// The control surface on it, if any.
    pub control: Control,
    /// The airbrake in it, if any.
    pub airbrake: Option<Airbrake>,
    /// How much of the propeller's wash blows over it, 0..1.
    pub wash: f32,
}

/// How the built-in controller flies a plane: the trainer's, unless the
/// airframe says otherwise. The surfaces' throws are for the reference
/// speed, and go with the inverse square of the airspeed from there.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct PlaneTune {
    /// Airspeed the gains are right at, m/s.
    pub reference_speed: f32,
    /// Pitch rate at full stick, as a share of the roll rate
    /// ([`DroneParams::max_rate`]).
    pub pitch_share: f32,
    /// Aileron for a roll rate asked for, for one it is short by, and how
    /// fast the aileron held against a lasting error grows; per rad/s.
    pub roll: (f32, f32, f32),
    /// The same for the elevator and the pitch rate.
    pub pitch: (f32, f32, f32),
    /// Rudder at full yaw stick, and rudder against a yaw rate, per rad/s.
    pub yaw: (f32, f32),
    /// Where the nose is held with the pitch stick centred when it levels
    /// itself, rad above the horizon: level with a motor to hold the speed;
    /// a glider's is below it, the glide it flies best at.
    pub level_nose: f32,
}

impl Default for PlaneTune {
    fn default() -> Self {
        Self { reference_speed: 15.0, pitch_share: 0.5, roll: (0.22, 0.10, 1.2), pitch: (0.30, 0.20, 0.8), yaw: (0.7, 0.25), level_nose: 0.0 }
    }
}

/// How a plane is sent into the air from the ground (`Sim::launch`): pushed
/// up a ramp, and then, a glider, pulled on up a line.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Launch {
    /// Acceleration along the ramp, m/s².
    pub push: f32,
    /// For how long, s.
    pub seconds: f32,
    /// The ramp's slope, rad.
    pub slope: f32,
    /// Seconds it is then pulled on at the speed it has, up the same slope,
    /// as a winch or a bungee pulls a glider up; the nose comes down to a
    /// shallow climb over the last of them. Zero: a catapult alone.
    pub line: f32,
    /// Whether the flight controller is told the plane stands on something
    /// while it is carried, which it does. The built-in controller then
    /// leaves its trim alone until the plane flies; told otherwise it
    /// takes the ramp's raising of the nose for something to undo, and
    /// lowers the nose again after the catapult. The trainer's is left as
    /// it always was (not told), its wing lifting it away all the same.
    pub carried: bool,
}

impl Default for Launch {
    fn default() -> Self {
        Self { push: 32.0, seconds: 0.4, slope: 0.2, line: 0.0, carried: false }
    }
}

/// One motor/propeller on the airframe.
#[derive(Clone, Copy, Debug)]
pub struct MotorMount {
    /// Position of the rotor hub relative to the centre of mass, body frame, metres.
    pub position: Vec3,
    /// Sign of the reaction torque the spinning prop puts on the body about +Y.
    /// A prop turning clockwise seen from above gives `+1.0`. (About its
    /// `axis`, where that is not up: a plane's, seen from ahead. The usual
    /// propeller, clockwise seen from the cockpit, is `-1.0`.)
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
    /// What the flight controller, receiver, video transmitter and camera
    /// draw from the pack, motors turning or not, W. Estimated from what
    /// such parts are sold as drawing, not measured.
    pub electronics_power: f32,

    // --- Rotor wake effects ---
    /// Mean thrust lost at the worst of descending through one's own wake,
    /// 0..1, before the little the rising air gives back: measurements of
    /// small rotors sinking at about the speed of their own downwash show
    /// up to three tenths less thrust than in the hover.
    pub wash_thrust_loss: f32,
    /// Size of the random thrust fluctuation there, as a fraction of thrust.
    pub wash_turbulence: f32,

    // --- Built-in flight controller ---
    /// ESC signal each motor is kept at while armed with the throttle stick
    /// at the bottom, 0..1. The stick goes from it to the full signal.
    pub idle: f32,
    /// Turn rate full stick asks for in roll and pitch, deg/s. The
    /// autopilots are set up for the same.
    pub max_rate: f32,
    /// A plane's: how the controller works its surfaces.
    pub plane: PlaneTune,
    /// A plane's: how it is launched from the ground.
    pub launch: Launch,
    /// Where a tow line is made fast, body frame, m: the nose of what is
    /// towed, the top or the belly of what tows. `None` for what neither
    /// tows nor is towed.
    pub tow_hook: Option<Vec3>,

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
    /// How far the first wheel (a nose wheel) turns with the rudder at its
    /// full throw, rad: linked to the rudder's servo, as a tricycle
    /// model's is. 0, as it is unless set: every wheel rolls the way the
    /// nose points.
    pub nose_wheel_steering: f32,
    /// Radius of each contact sphere, m.
    pub collision_radius: f32,
    /// Fraction of impact speed kept after bouncing off something.
    pub restitution: f32,
    /// Sliding friction coefficient against the world.
    pub friction: f32,
}

/// How high the racer's centre of mass is over the ground it stands on, m.
const RACER_STANDS: f32 = 0.0154;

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
            // A flight controller with its receiver, and a digital video
            // transmitter with its camera.
            electronics_power: 8.0,

            wash_thrust_loss: 0.27,
            wash_turbulence: 0.30,

            // Betaflight's own (its `motor_idle` of 5.5 %).
            idle: 0.055,
            max_rate: 720.0,
            plane: PlaneTune::default(),
            launch: Launch::default(),
            tow_hook: None,

            air_density: 1.225,
            gravity: 9.81,

            // A ball round each motor and one round the middle, as wide as
            // they were (the props reach further still), their undersides
            // where the drawn racer's feet are: the pads under its bottom
            // plate, 15.4 mm below the centre of mass (godot/craft_racer.gd,
            // `stands`). The balls' middles are that much short of their
            // radius above it.
            contact_points: vec![
                Vec3::new(a, 0.05 - RACER_STANDS, a),
                Vec3::new(a, 0.05 - RACER_STANDS, -a),
                Vec3::new(-a, 0.05 - RACER_STANDS, a),
                Vec3::new(-a, 0.05 - RACER_STANDS, -a),
                Vec3::new(0.0, 0.05 - RACER_STANDS, 0.0),
            ],
            wheels: 0,
            nose_wheel_steering: 0.0,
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
    /// (The firmwares have their own: see `hover_signal`.)
    pub fn hover_throttle(&self) -> f32 {
        self.throttle_for_thrust(1.0)
    }

    /// Throttle stick position (0..1) at which the built-in controller asks
    /// for `level` times the thrust of the hover.
    pub fn throttle_for_thrust(&self, level: f32) -> f32 {
        if let Some(h) = &self.heli {
            // The stick sets the collective, from one end of its range to
            // the other.
            let hover = (0.5 + 0.5 * h.trim.collective / h.collective_range).clamp(0.0, 1.0);
            return (hover * level).clamp(0.0, 1.0);
        }
        // The stick is the ESC signal from the idle up, and thrust goes
        // roughly with the square of the signal.
        let signal = self.hover_signal() * level.max(0.0).sqrt();
        ((signal - self.idle) / (1.0 - self.idle)).clamp(0.0, 1.0)
    }

    /// Thrust the built-in controller asks of each rotor at the idle, as a
    /// fraction of full.
    pub fn idle_thrust(&self) -> f32 {
        self.idle * self.idle
    }

    /// ESC signal (0..1) that hovers on a full battery, ignoring voltage sag.
    pub fn hover_signal(&self) -> f32 {
        let lifting: f32 = self.motors.iter().map(|m| m.efficiency).sum();
        if lifting <= 0.0 {
            // No motor (a glider): nothing hovers it.
            return 1.0;
        }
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

    /// Whether it is a plane without a motor.
    pub fn is_glider(&self) -> bool {
        self.is_plane() && self.motors.is_empty()
    }

    /// Whether it is a plane steered by elevons: surfaces that are elevator
    /// and aileron in one.
    pub fn has_elevons(&self) -> bool {
        self.panels.iter().any(|p| p.control.worth(AILERON) != 0.0 && p.control.worth(ELEVATOR) != 0.0)
    }

    /// Whether any of its surfaces answers `channel`.
    pub fn has_surface(&self, channel: usize) -> bool {
        self.panels.iter().any(|p| p.control.worth(channel) != 0.0 || p.airbrake.is_some_and(|a| a.channel == channel))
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
