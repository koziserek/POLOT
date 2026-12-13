//! The airframes there are to fly.

use glam::Vec3;

use crate::params::{DroneParams, MotorMount};

/// Thrust the lower rotor of a coaxial pair keeps, working in the wash of
/// the upper one.
const LOWER_ROTOR: f32 = 0.85;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Airframe {
    /// A 5" FPV quad on 6S: 0.65 kg, about fifteen times its weight in thrust.
    Racer,
    /// A heavy-lift quad on 15" props: 8 kg.
    Heavy,
    /// A hexacopter on 10" props: 2.8 kg.
    Hexa,
    /// Eight 15" rotors in coaxial pairs on four arms: 14 kg.
    X8,
    /// Twelve 15" rotors in coaxial pairs on six arms ("6x2"): 24 kg.
    X12,
}

/// How the rotors are arranged, as the autopilots name it. All have a pair
/// of arms either side of the nose ("X").
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Layout {
    QuadX,
    HexaX,
    OctoQuadX,
    DodecaHexaX,
}

impl Airframe {
    pub const ALL: [Airframe; 5] = [
        Airframe::Racer,
        Airframe::Heavy,
        Airframe::Hexa,
        Airframe::X8,
        Airframe::X12,
    ];

    /// Short name, for the command line and for file names.
    pub fn key(self) -> &'static str {
        match self {
            Airframe::Racer => "racer",
            Airframe::Heavy => "heavy",
            Airframe::Hexa => "hexa",
            Airframe::X8 => "x8",
            Airframe::X12 => "x12",
        }
    }

    pub fn from_key(key: &str) -> Option<Airframe> {
        Self::ALL.into_iter().find(|a| a.key() == key)
    }

    pub fn layout(self) -> Layout {
        match self {
            Airframe::Racer | Airframe::Heavy => Layout::QuadX,
            Airframe::Hexa => Layout::HexaX,
            Airframe::X8 => Layout::OctoQuadX,
            Airframe::X12 => Layout::DodecaHexaX,
        }
    }

    pub fn params(self) -> DroneParams {
        match self {
            Airframe::Racer => DroneParams::default(),
            Airframe::Heavy => heavy(),
            Airframe::Hexa => hexa(),
            Airframe::X8 => x8(),
            Airframe::X12 => x12(),
        }
    }
}

/// A rotor at the end of an arm `radius` long, `bearing` degrees clockwise
/// from the nose seen from above, `height` above the centre of mass.
fn mount(bearing: f32, radius: f32, height: f32, clockwise: bool, efficiency: f32) -> MotorMount {
    let (sin, cos) = bearing.to_radians().sin_cos();
    MotorMount {
        position: Vec3::new(radius * sin, height, -radius * cos),
        reaction: if clockwise { 1.0 } else { -1.0 },
        efficiency,
    }
}

/// Feet under the arms, the body, and a ball at each rotor.
fn contacts(motors: &[MotorMount], feet_below: f32, feet_in: f32) -> Vec<Vec3> {
    let mut points = Vec::new();
    for m in motors {
        let foot = Vec3::new(m.position.x * feet_in, -feet_below, m.position.z * feet_in);
        if !points.contains(&foot) {
            points.push(foot);
        }
    }
    points.push(Vec3::ZERO);
    points.extend(motors.iter().map(|m| m.position));
    points
}

/// The 15" power unit the three big airframes share: a 380 KV motor on 6S
/// turning a 15x5 propeller, a little under 6 kg of thrust flat out.
fn with_15_inch_rotors(p: DroneParams) -> DroneParams {
    DroneParams {
        prop_radius: 0.19,
        thrust_coeff: 1.15e-4,
        torque_coeff: 0.036,
        pitch_per_radian: 0.0202,
        rotor_drag_coeff: 2.06e-3,
        rotor_inertia: 4.5e-4,
        motor_kv: 380.0 * std::f32::consts::TAU / 60.0,
        motor_resistance: 0.09,
        max_current: 80.0,
        brake_current: 30.0,
        rotor_friction: 1.0e-4,
        cells: 6,
        collision_radius: 0.08,
        restitution: 0.15,
        ..p
    }
}

fn heavy() -> DroneParams {
    // 850 mm wheelbase. Betaflight's order, as on the racer.
    let (a, h) = (0.30, 0.05);
    let radius = a * std::f32::consts::SQRT_2;
    let motors = vec![
        mount(135.0, radius, h, true, 1.0),
        mount(45.0, radius, h, false, 1.0),
        mount(-135.0, radius, h, false, 1.0),
        mount(-45.0, radius, h, true, 1.0),
    ];
    with_15_inch_rotors(DroneParams {
        airframe: Airframe::Heavy,
        mass: 8.0,
        inertia: Vec3::new(0.20, 0.35, 0.20),
        contact_points: contacts(&motors, 0.22, 0.8),
        motors,
        drag_area: Vec3::new(0.08, 0.15, 0.07),
        angular_drag: 0.02,
        capacity_ah: 22.0,
        battery_resistance: 0.008,
        max_rate: 220.0,
        ..DroneParams::default()
    })
}

fn hexa() -> DroneParams {
    // 550 mm across. ArduPilot's order for a hexa X.
    let (r, h) = (0.275, 0.03);
    let motors = vec![
        mount(90.0, r, h, true, 1.0),
        mount(-90.0, r, h, false, 1.0),
        mount(-30.0, r, h, true, 1.0),
        mount(150.0, r, h, false, 1.0),
        mount(30.0, r, h, false, 1.0),
        mount(-150.0, r, h, true, 1.0),
    ];
    DroneParams {
        airframe: Airframe::Hexa,
        mass: 2.8,
        inertia: Vec3::new(0.040, 0.070, 0.040),
        contact_points: contacts(&motors, 0.14, 0.7),
        motors,
        drag_area: Vec3::new(0.03, 0.06, 0.03),
        angular_drag: 0.004,
        // A 480 KV motor on 4S turning a 10x4.5 propeller.
        prop_radius: 0.127,
        thrust_coeff: 2.27e-5,
        torque_coeff: 0.024,
        pitch_per_radian: 0.0182,
        rotor_drag_coeff: 6.1e-4,
        rotor_inertia: 7.0e-5,
        motor_kv: 480.0 * std::f32::consts::TAU / 60.0,
        motor_resistance: 0.15,
        max_current: 30.0,
        brake_current: 15.0,
        rotor_friction: 2.0e-5,
        cells: 4,
        capacity_ah: 10.0,
        battery_resistance: 0.012,
        max_rate: 360.0,
        collision_radius: 0.06,
        restitution: 0.2,
        ..DroneParams::default()
    }
}

fn x8() -> DroneParams {
    // ArduPilot's order for an octo-quad X: the four upper rotors, then the
    // four lower ones.
    let (r, h) = (0.30 * std::f32::consts::SQRT_2, 0.07);
    let motors = vec![
        mount(45.0, r, h, false, 1.0),
        mount(-45.0, r, h, true, 1.0),
        mount(-135.0, r, h, false, 1.0),
        mount(135.0, r, h, true, 1.0),
        mount(-45.0, r, -h, false, LOWER_ROTOR),
        mount(45.0, r, -h, true, LOWER_ROTOR),
        mount(135.0, r, -h, false, LOWER_ROTOR),
        mount(-135.0, r, -h, true, LOWER_ROTOR),
    ];
    with_15_inch_rotors(DroneParams {
        airframe: Airframe::X8,
        mass: 14.0,
        inertia: Vec3::new(0.30, 0.48, 0.30),
        contact_points: contacts(&motors, 0.28, 0.8),
        motors,
        drag_area: Vec3::new(0.11, 0.17, 0.10),
        angular_drag: 0.025,
        capacity_ah: 32.0,
        battery_resistance: 0.006,
        max_rate: 180.0,
        ..DroneParams::default()
    })
}

fn x12() -> DroneParams {
    // ArduPilot's order for a dodeca-hexa X: arm by arm clockwise from the
    // right of the nose, the upper rotor of each pair first.
    let (r, h) = (0.55, 0.07);
    let mut motors = Vec::new();
    for (i, bearing) in [30.0, 90.0, 150.0, -150.0, -90.0, -30.0].into_iter().enumerate() {
        let upper_clockwise = i % 2 == 1;
        motors.push(mount(bearing, r, h, upper_clockwise, 1.0));
        motors.push(mount(bearing, r, -h, !upper_clockwise, LOWER_ROTOR));
    }
    with_15_inch_rotors(DroneParams {
        airframe: Airframe::X12,
        mass: 24.0,
        inertia: Vec3::new(0.95, 1.60, 0.95),
        contact_points: contacts(&motors, 0.30, 0.7),
        motors,
        drag_area: Vec3::new(0.16, 0.30, 0.16),
        angular_drag: 0.05,
        capacity_ah: 44.0,
        battery_resistance: 0.004,
        max_rate: 150.0,
        ..DroneParams::default()
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::control::Controls;
    use crate::sensors::SensorNoise;
    use crate::sim::Sim;

    #[test]
    fn every_airframe_is_balanced_and_can_fly() {
        for airframe in Airframe::ALL {
            let p = airframe.params();
            let key = airframe.key();
            assert_eq!(p.airframe, airframe);
            assert_eq!(Airframe::from_key(key), Some(airframe));
            // As many props turning one way as the other, and thrust
            // centred on the centre of mass.
            let spin: f32 = p.motors.iter().map(|m| m.reaction).sum();
            assert_eq!(spin, 0.0, "{key}");
            let centre: Vec3 = p.motors.iter().map(|m| m.position * m.efficiency).sum();
            assert!(centre.x.abs() < 1e-4 && centre.z.abs() < 1e-4, "{key}: {centre}");

            let lift: f32 = p.motors.iter().map(|m| m.efficiency * p.static_thrust(1.0)).sum();
            let ratio = lift / (p.mass * p.gravity);
            println!(
                "{key:6} rotors {:2}  thrust/weight {ratio:5.2}  hover signal {:.2}  motor lag {:4.1} ms  authority {:?}",
                p.rotors(),
                p.hover_signal(),
                p.motor_lag() * 1e3,
                p.authority(),
            );
            assert!(ratio > 2.0, "{key}: thrust/weight {ratio}");
        }
    }

    /// With the built-in controller each one lifts off, holds level, turns
    /// the way the sticks say and comes to rest again.
    #[test]
    fn every_airframe_flies_on_the_builtin_controller() {
        for airframe in Airframe::ALL {
            let key = airframe.key();
            let p = airframe.params();
            let mut sim = Sim::new(p.clone());
            sim.sensor_noise = SensorNoise::none();
            sim.reset(Vec3::new(0.0, p.stance(), 0.0), 0.0);
            let mut c = Controls { armed: true, ..Controls::default() };
            let run = |sim: &mut Sim, seconds: f32, c: &Controls| {
                for _ in 0..(seconds * Sim::RATE_HZ) as u32 {
                    sim.step(c);
                }
            };
            run(&mut sim, 0.5, &c);
            assert!(sim.on_ground, "{key}");

            c.throttle = (p.hover_throttle() * 1.5).min(1.0);
            run(&mut sim, 2.0, &c);
            let up = sim.state.rotation * Vec3::Y;
            assert!(sim.state.position.y > 1.0, "{key}: y = {}", sim.state.position.y);
            assert!(up.y > 0.995, "{key}: up = {up}");

            // Each stick in turn: our body axes are +X nose-up, +Y
            // nose-left, +Z roll-left.
            c.throttle = p.hover_throttle();
            for (sticks, axis) in [((0.5, 0.0, 0.0), 2), ((0.0, 0.5, 0.0), 0), ((0.0, 0.0, 0.5), 1)] {
                (c.roll, c.pitch, c.yaw) = sticks;
                run(&mut sim, 0.3, &c);
                let w = sim.state.angular_velocity;
                assert!(w[axis] < -0.3, "{key} axis {axis}: {w}");
                for other in (0..3).filter(|&o| o != axis) {
                    assert!(w[other].abs() < 0.15, "{key} axis {axis}: {w}");
                }
                (c.roll, c.pitch, c.yaw) = (0.0, 0.0, 0.0);
                run(&mut sim, 0.6, &c);
                let w = sim.state.angular_velocity;
                assert!(w.length() < 0.05, "{key} after axis {axis}: {w}");
            }
        }
    }
}
