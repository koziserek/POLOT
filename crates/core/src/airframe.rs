//! The airframes there are to fly.

use glam::Vec3;

use crate::heli::Heli;
use crate::params::{DroneParams, MotorMount, Panel, AILERON, ELEVATOR, RUDDER};

/// Thrust the lower rotor of a coaxial pair keeps, working in the wash of
/// the upper one.
const LOWER_ROTOR: f32 = 0.85;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Airframe {
    /// A 5" FPV quad on 6S: 0.65 kg, about fifteen times its weight in thrust.
    Racer,
    /// A 3" freestyle quad on 4S: 0.22 kg, about nine times its weight in
    /// thrust. Between the whoop and the racer.
    Three,
    /// A 7" long-range quad on 6S carrying a camera: 0.95 kg, about six
    /// times its weight in thrust. Between the racer and the hexa.
    LongRange,
    /// A tiny whoop: 65 mm across with ducts round its 31 mm props, on one
    /// cell, 23 g with its battery. For flying indoors and between things.
    Whoop,
    /// BetaFPV's Air75, a whoop of 75 mm on 40 mm props: 35 g with its
    /// 550 mAh battery.
    Air75,
    /// A 2.5" freestyle quad on 2S, the Kayoumini: 84 g.
    Kayoumini,
    /// A heavy-lift quad on 15" props: 8 kg.
    Heavy,
    /// A hexacopter on 10" props: 2.8 kg.
    Hexa,
    /// Eight 15" rotors in coaxial pairs on four arms: 14 kg.
    X8,
    /// Twelve 15" rotors in coaxial pairs on six arms ("6x2"): 24 kg.
    X12,
    /// A 1.5 m high-wing trainer with a propeller in the nose, ailerons,
    /// elevator and rudder, on three wheels: 1.8 kg.
    Plane,
    /// A 700-size model helicopter on 12S: one main rotor of 1.5 m with a
    /// swashplate, a tail rotor on a boom, skids: 3.8 kg.
    Heli,
}

/// How the rotors are arranged, as the autopilots name it. All have a pair
/// of arms either side of the nose ("X").
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Layout {
    QuadX,
    HexaX,
    OctoQuadX,
    DodecaHexaX,
    /// A plane: one motor, ailerons, elevator and rudder.
    Plane,
    /// A single-rotor helicopter: the ESC with its governor, three
    /// swashplate servos (120 degrees apart) and the tail pitch servo.
    Heli,
}

impl Airframe {
    pub const ALL: [Airframe; 12] = [
        Airframe::Racer,
        Airframe::Whoop,
        Airframe::Air75,
        Airframe::Kayoumini,
        Airframe::Three,
        Airframe::LongRange,
        Airframe::Heavy,
        Airframe::Hexa,
        Airframe::X8,
        Airframe::X12,
        Airframe::Plane,
        Airframe::Heli,
    ];

    /// Short name, for the command line and for file names.
    pub fn key(self) -> &'static str {
        match self {
            Airframe::Racer => "racer",
            Airframe::Whoop => "whoop",
            Airframe::Air75 => "air75",
            Airframe::Kayoumini => "kayoumini",
            Airframe::Three => "three",
            Airframe::LongRange => "longrange",
            Airframe::Heavy => "heavy",
            Airframe::Hexa => "hexa",
            Airframe::X8 => "x8",
            Airframe::X12 => "x12",
            Airframe::Plane => "plane",
            Airframe::Heli => "heli",
        }
    }

    pub fn from_key(key: &str) -> Option<Airframe> {
        Self::ALL.into_iter().find(|a| a.key() == key)
    }

    pub fn layout(self) -> Layout {
        match self {
            Airframe::Racer
            | Airframe::Whoop
            | Airframe::Air75
            | Airframe::Kayoumini
            | Airframe::Three
            | Airframe::LongRange
            | Airframe::Heavy => Layout::QuadX,
            Airframe::Hexa => Layout::HexaX,
            Airframe::X8 => Layout::OctoQuadX,
            Airframe::X12 => Layout::DodecaHexaX,
            Airframe::Plane => Layout::Plane,
            Airframe::Heli => Layout::Heli,
        }
    }

    pub fn params(self) -> DroneParams {
        match self {
            Airframe::Racer => DroneParams::default(),
            Airframe::Whoop => whoop(),
            Airframe::Air75 => air75(),
            Airframe::Kayoumini => kayoumini(),
            Airframe::Three => three(),
            Airframe::LongRange => long_range(),
            Airframe::Heavy => heavy(),
            Airframe::Hexa => hexa(),
            Airframe::X8 => x8(),
            Airframe::X12 => x12(),
            Airframe::Plane => plane(),
            Airframe::Heli => heli(),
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
        axis: Vec3::Y,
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
///
/// `pitch_per_radian` is where thrust runs out, not the pitch written on
/// the propeller. A cambered blade set as flat as this one (a third of its
/// diameter) still lifts at its geometric pitch; published tests of such
/// multirotor props put the end about 1.5 times further on. (The racer's
/// steep 5" blade is near enough its written pitch.)
fn with_15_inch_rotors(p: DroneParams) -> DroneParams {
    DroneParams {
        prop_radius: 0.19,
        thrust_coeff: 1.15e-4,
        torque_coeff: 0.036,
        pitch_per_radian: 0.030,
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

fn whoop() -> DroneParams {
    // 65 mm between opposite motors. Betaflight's order, as on the racer.
    // The battery hangs under the frame and the canopy sits on it, which
    // puts the centre of mass all but in the plane of the props.
    let (a, h) = (0.023, 0.001);
    let radius = a * std::f32::consts::SQRT_2;
    let motors = vec![
        mount(135.0, radius, h, true, 1.0),
        mount(45.0, radius, h, false, 1.0),
        mount(-135.0, radius, h, false, 1.0),
        mount(-45.0, radius, h, true, 1.0),
    ];
    // It stands on its battery and the bottoms of its ducts, and what
    // meets a wall is a duct: a ball the size of one round each motor.
    let mut contact_points: Vec<Vec3> = motors.iter().map(|m| m.position - Vec3::Y * 0.004).collect();
    // The battery's underside is level with the ducts': it stands flat.
    contact_points.push(Vec3::new(0.0, h - 0.004, 0.0));
    DroneParams {
        airframe: Airframe::Whoop,
        mass: 0.023,
        inertia: Vec3::new(6.5e-6, 1.2e-5, 6.0e-6),
        contact_points,
        motors,
        // Four ducts and a canopy: much to push through the air for its weight.
        drag_area: Vec3::new(0.0022, 0.0040, 0.0022),
        angular_drag: 2.0e-6,
        // An 0802 motor of 19 000 KV on one cell turning a three-bladed
        // 31 mm propeller in a duct: 19 g of thrust flat out, which hovers
        // it a little under a third of the way up the throttle stick.
        prop_radius: 0.0155,
        thrust_coeff: 3.2e-9,
        torque_coeff: 0.0048,
        pitch_per_radian: 0.0045,
        rotor_drag_coeff: 8.0e-7,
        // The bell (0.75 g, some 4.4 mm out) 1.4e-8, the propeller (0.2 g)
        // 1.0e-8. (A third of it, as it was, made the motors so quick that a
        // millisecond or two of delay, as a board on USB has, set the rate
        // loop shaking.)
        rotor_inertia: 2.4e-8,
        motor_kv: 19_000.0 * std::f32::consts::TAU / 60.0,
        motor_resistance: 0.2,
        max_current: 3.0,
        brake_current: 2.0,
        rotor_friction: 1.0e-8,
        cells: 1,
        capacity_ah: 0.3,
        battery_resistance: 0.07,
        max_rate: 720.0,
        // The ducts keep some order in the wake it sinks into.
        wash_turbulence: 0.18,
        collision_radius: 0.018,
        // Light plastic: it bounces off what it meets.
        restitution: 0.4,
        friction: 0.5,
        ..DroneParams::default()
    }
}

/// BetaFPV's Air75: 75 mm, 21 g by its maker, with a LAVA 550 mAh pack of
/// 14 g (its maker's figure too). Those, its 0802SE motors of 23 000 KV and
/// Gemfan's two-bladed 40 mm propellers are given; the rest is worked out
/// from them, so that it hovers near the third of the throttle that a review
/// measured on Betaflight with this pack.
fn air75() -> DroneParams {
    let (a, h) = (0.0265, 0.001);
    let small = whoop();
    let motors: Vec<MotorMount> = small
        .motors
        .iter()
        .map(|m| MotorMount { position: Vec3::new(m.position.x.signum() * a, h, m.position.z.signum() * a), ..*m })
        .collect();
    // A ball the size of a duct at each, its underside where the ducts' is,
    // 10 mm below the centre of mass.
    let ball = 0.0225;
    let mut contact_points: Vec<Vec3> =
        motors.iter().map(|m| Vec3::new(m.position.x, ball - 0.010, m.position.z)).collect();
    contact_points.push(Vec3::new(0.0, ball - 0.010, 0.0));
    DroneParams {
        airframe: Airframe::Air75,
        mass: 0.035,
        // Motors with their props (2 g each) at the corners, the battery
        // lying fore and aft (harder to pitch than to roll), the frame.
        inertia: Vec3::new(1.6e-5, 2.4e-5, 1.1e-5),
        contact_points,
        motors,
        drag_area: Vec3::new(0.0030, 0.0053, 0.0030),
        angular_drag: 4.0e-6,
        prop_radius: 0.020,
        thrust_coeff: 8.9e-9,
        torque_coeff: 0.0050,
        pitch_per_radian: 0.0058,
        rotor_drag_coeff: 1.7e-6,
        // The bell (0.75 g of the motor's 1.8, some 4.4 mm out) 1.4e-8, the
        // propeller (0.2 g) 2.0e-8.
        rotor_inertia: 3.4e-8,
        motor_kv: 23_000.0 * std::f32::consts::TAU / 60.0,
        motor_resistance: 0.3,
        max_current: 5.0,
        brake_current: 3.0,
        // LiHV, as LAVA's packs are.
        full_cell_voltage: 4.35,
        capacity_ah: 0.55,
        battery_resistance: 0.04,
        collision_radius: ball,
        ..small
    }
}

/// Four motors on a true X `a` either side of the middle, `h` above the
/// centre of mass, in Betaflight's order as on the racer; feet under the
/// motors and a point on top of the body, as the racer has.
fn small_quad(a: f32, h: f32) -> (Vec<MotorMount>, Vec<Vec3>) {
    let radius = a * std::f32::consts::SQRT_2;
    let motors = vec![
        mount(135.0, radius, h, true, 1.0),
        mount(45.0, radius, h, false, 1.0),
        mount(-135.0, radius, h, false, 1.0),
        mount(-45.0, radius, h, true, 1.0),
    ];
    let mut contact_points: Vec<Vec3> = motors
        .iter()
        .map(|m| Vec3::new(m.position.x, -0.01, m.position.z))
        .collect();
    contact_points.push(Vec3::new(0.0, 0.01, 0.0));
    (motors, contact_points)
}

/// The Kayoumini: Kayou's 2.5" open-prop freestyle frame, a squished X
/// (motors 86 mm apart across, 69 mm fore and aft, 110 mm diagonally) with
/// a long deck and the battery on top. 1103 motors of 11 000 KV, Gemfan
/// Hurricane 2520 three-bladed props, an HDZero AIO15, a 420 mAh 2S LiHV
/// pack. The layout, motors, props, board and pack are its owner's; the
/// rest is published or worked out, as marked. After a study of Fable's; not
/// compared with the real one in flight.
fn kayoumini() -> DroneParams {
    // Half the motor spacing across and fore and aft (given). The prop
    // discs' middle is 16.5 mm above the bottom plate's underside (3 mm
    // plate, 10.5 mm motor, half a 5.5 mm hub), the centre of mass 12.3 mm
    // (parts list below): the props turn 4 mm above the centre of mass.
    let (ax, az, h) = (0.043, 0.0345, 0.004);
    // Betaflight's order and props-in directions, as on the racer.
    let at = |x: f32, z: f32, reaction: f32| MotorMount {
        position: Vec3::new(x, h, z),
        reaction,
        efficiency: 1.0,
        axis: Vec3::Y,
    };
    let motors = vec![
        at(ax, az, 1.0),    // rear right
        at(ax, -az, -1.0),  // front right
        at(-ax, az, -1.0),  // rear left
        at(-ax, -az, 1.0),  // front left
    ];
    // A 16 mm ball at each motor reaches down to the plate's underside
    // (12.3 mm below the centre of mass) and up to the battery's top
    // (18 mm above it); two more for the deck's ends, camera and tail.
    let mut contact_points: Vec<Vec3> =
        motors.iter().map(|m| Vec3::new(m.position.x, 0.0037, m.position.z)).collect();
    contact_points.push(Vec3::new(0.0, 0.0037, -0.030));
    contact_points.push(Vec3::new(0.0, 0.0037, 0.030));
    DroneParams {
        airframe: Airframe::Kayoumini,
        // Part by part, g: frame 18 with its standoffs and screws (maker),
        // AIO15 7.2 (maker) and its screws 0.8, four motors with short
        // leads and screws 18.2 (3.8 a motor published), four props 4.0
        // (published) and screws 0.4, camera with cable 3.0 (HDZero Lux
        // 2.3), TPU mounts 3.7, antennas 0.8, XT30 lead and capacitor 3.0,
        // strap and pad 1.5, solder and heat-shrink 2.0: 62.7 dry. Pack
        // 21.6 (maker). A builder's like craft weighed 63 and 85.
        mass: 0.0843,
        // The same parts where they sit: the motors and props at the
        // corners make two thirds of the roll moment and four tenths of
        // the pitch moment; camera, tail and the pack lying fore and aft
        // add the rest to pitch.
        inertia: Vec3::new(6.3e-5, 1.04e-4, 5.3e-5),
        motors,
        contact_points,
        // Bluff parts added up, at a drag coefficient of 1.1 to 1.2 (the
        // Reynolds number of a 20 mm part at 20 m/s is some 3e4, below
        // the drag crisis): from the side 22 cm², from above 40 cm² of
        // plate, arms and motors, from ahead 15 cm².
        drag_area: Vec3::new(0.0024, 0.0046, 0.0016),
        angular_drag: 1.3e-5,
        // Gemfan Hurricane 2520: 63.5 mm, 2" pitch, three blades, 1.0 g.
        // No bench run of it on this motor is published. A static thrust
        // coefficient of 0.23, between a 2512 three-blade (0.19 from
        // 181 g at 11.4 A, 8 V) and a 2023 (0.35), and torque set so that
        // on a bench supply of 8.2 V it makes 174 g at 13 A and 36 800
        // rpm; the same motor of T-Motor's makes 174 g at 11.3 A on a
        // lighter two-bladed 65 mm prop and 131 g at 12.4 A on a 2023.
        prop_radius: 0.03175,
        thrust_coeff: 1.15e-7,
        torque_coeff: 0.0060,
        // 2" of pitch is 8.1 mm a radian; a blade this steep (pitch 0.8
        // of the diameter) stops lifting about 1.08 times further on.
        pitch_per_radian: 0.0087,
        // As the other open three-bladed props: 0.31 x radius cubed.
        rotor_drag_coeff: 1.0e-5,
        // The bell 6.8e-8 (magnets 0.74 g at 6.05 mm, steel ring 0.75 g
        // at 6.75 mm, cap and shaft), the prop 1.75e-7 (three blades of
        // 0.21 g, summed along the blade, and the hub).
        rotor_inertia: 2.4e-7,
        motor_kv: 11_000.0 * std::f32::consts::TAU / 60.0,
        // Not the winding's 0.15 ohm: what T-Motor's bench runs of an
        // 1103 of this KV show flat out (8.2 V, 11.3 A, 44 100 rpm), with
        // ESC, leads and what commutation at 4 kHz loses.
        motor_resistance: 0.37,
        // The board's ESCs: 15 A, 18 A for a moment.
        max_current: 18.0,
        brake_current: 10.0,
        // 0.52 A running free (T-Motor), taken as a steady drag of
        // 0.45 mN·m and matched at the hover's 13 000 rpm.
        rotor_friction: 3.0e-7,
        cells: 2,
        full_cell_voltage: 4.35,
        capacity_ah: 0.42,
        // Two cells of some 30 milliohm, as cells this size measure, with
        // their link, leads and an XT30.
        battery_resistance: 0.07,
        // Betaflight's own rates, which its settings leave alone.
        max_rate: 670.0,
        collision_radius: 0.016,
        // Carbon and a soft pack: it bounces less than a whoop.
        restitution: 0.3,
        friction: 0.6,
        ..DroneParams::default()
    }
}

fn three() -> DroneParams {
    // 140 mm between opposite motors.
    let (motors, contact_points) = small_quad(0.0495, 0.012);
    DroneParams {
        airframe: Airframe::Three,
        mass: 0.22,
        inertia: Vec3::new(4.1e-4, 6.8e-4, 3.4e-4),
        motors,
        contact_points,
        drag_area: Vec3::new(0.005, 0.008, 0.004),
        angular_drag: 1.0e-4,
        // A 1404 motor of 4600 KV on 4S turning a three-bladed 3x3
        // propeller: about half a kilo of thrust flat out.
        prop_radius: 0.0381,
        thrust_coeff: 1.95e-7,
        torque_coeff: 0.0072,
        pitch_per_radian: 0.0121,
        rotor_drag_coeff: 1.66e-5,
        rotor_inertia: 9.0e-7,
        motor_kv: 4600.0 * std::f32::consts::TAU / 60.0,
        motor_resistance: 0.11,
        max_current: 25.0,
        brake_current: 12.0,
        rotor_friction: 1.5e-6,
        cells: 4,
        capacity_ah: 0.65,
        battery_resistance: 0.045,
        max_rate: 720.0,
        collision_radius: 0.04,
        ..DroneParams::default()
    }
}

fn long_range() -> DroneParams {
    // 315 mm between opposite motors, a GoPro on top.
    let (motors, contact_points) = small_quad(0.111, 0.02);
    DroneParams {
        airframe: Airframe::LongRange,
        mass: 0.95,
        inertia: Vec3::new(8.9e-3, 1.48e-2, 7.4e-3),
        motors,
        contact_points,
        drag_area: Vec3::new(0.016, 0.026, 0.013),
        angular_drag: 1.0e-3,
        // A 2806.5 motor of 1300 KV on 6S turning a two-bladed 7x3.5
        // propeller: about 1.6 kg of thrust flat out. Its thrust runs out
        // about 1.3 times its pitch on (see `with_15_inch_rotors`).
        prop_radius: 0.0889,
        thrust_coeff: 3.1e-6,
        torque_coeff: 0.0169,
        pitch_per_radian: 0.0184,
        rotor_drag_coeff: 2.11e-4,
        rotor_inertia: 1.9e-5,
        motor_kv: 1300.0 * std::f32::consts::TAU / 60.0,
        motor_resistance: 0.07,
        max_current: 45.0,
        brake_current: 25.0,
        rotor_friction: 8.0e-6,
        cells: 6,
        capacity_ah: 2.2,
        battery_resistance: 0.035,
        max_rate: 600.0,
        collision_radius: 0.06,
        ..DroneParams::default()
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
        // A 480 KV motor on 4S turning a 10x4.5 propeller, whose thrust
        // runs out about 1.35 times its pitch on (see `with_15_inch_rotors`).
        prop_radius: 0.127,
        thrust_coeff: 2.27e-5,
        torque_coeff: 0.024,
        pitch_per_radian: 0.0246,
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

fn plane() -> DroneParams {
    // Wing: 1.5 m span, 0.22 m chord, set at 3 degrees with a cambered
    // section, 4 degrees of dihedral. In four pieces, the outer two with the
    // ailerons and twisted 2 degrees nose-down, so that the wing stalls from
    // the root and the ailerons keep working. Its lift acts a little ahead
    // of the centre of mass; the tail more than makes up for it.
    let dihedral = 4.0f32.to_radians();
    let wing = |x: f32, aileron: Option<f32>| Panel {
        position: Vec3::new(x, 0.07 + x.abs() * dihedral.tan(), -0.05),
        normal: Vec3::new(-x.signum() * dihedral.sin(), dihedral.cos(), 0.0),
        area: 0.0825,
        aspect: 6.8,
        incidence: if aileron.is_some() { 0.055 } else { 0.09 },
        stall: 0.26,
        drag: 0.012,
        control: aileron.map(|worth| (AILERON, worth)),
        wash: 0.0,
    };
    // Tailplane and fin sit in the propeller's wash, which is what steers
    // the plane on the ground and at the stall.
    let tailplane = |x: f32| Panel {
        position: Vec3::new(x, 0.02, 0.75),
        normal: Vec3::Y,
        area: 0.03,
        aspect: 4.0,
        // Set to carry a little: hands off, the plane trims at a speed
        // well clear of the stall.
        incidence: 0.012,
        stall: 0.24,
        drag: 0.012,
        control: Some((ELEVATOR, -0.22)),
        wash: 0.35,
    };
    let fin = Panel {
        position: Vec3::new(0.0, 0.11, 0.78),
        normal: Vec3::X,
        area: 0.035,
        aspect: 2.5,
        incidence: 0.0,
        stall: 0.24,
        drag: 0.012,
        control: Some((RUDDER, -0.30)),
        wash: 0.35,
    };
    // The fuselage's side: a poor wing, but it resists a sideslip.
    let fuselage = Panel {
        position: Vec3::new(0.0, 0.0, 0.10),
        normal: Vec3::X,
        area: 0.07,
        aspect: 0.3,
        incidence: 0.0,
        stall: 0.5,
        drag: 0.0,
        control: None,
        wash: 0.0,
    };
    DroneParams {
        airframe: Airframe::Plane,
        mass: 1.8,
        inertia: Vec3::new(0.12, 0.20, 0.09),
        motors: vec![MotorMount {
            position: Vec3::new(0.0, 0.0, -0.32),
            reaction: 1.0,
            efficiency: 1.0,
            axis: Vec3::NEG_Z,
        }],
        panels: vec![
            wing(-0.56, Some(0.2)),
            wing(-0.19, None),
            wing(0.19, None),
            wing(0.56, Some(-0.2)),
            tailplane(-0.15),
            tailplane(0.15),
            fin,
            fuselage,
        ],
        drag_area: Vec3::new(0.02, 0.03, 0.006),
        angular_drag: 0.002,
        // An 800 KV motor on 3S turning a 10x7 propeller: thrust a little
        // under the plane's weight.
        prop_radius: 0.127,
        thrust_coeff: 2.27e-5,
        torque_coeff: 0.032,
        pitch_per_radian: 0.0283,
        rotor_drag_coeff: 6.1e-4,
        rotor_inertia: 5.0e-5,
        motor_kv: 800.0 * std::f32::consts::TAU / 60.0,
        motor_resistance: 0.06,
        max_current: 50.0,
        brake_current: 10.0,
        rotor_friction: 2.0e-5,
        cells: 3,
        capacity_ah: 4.0,
        battery_resistance: 0.02,
        max_rate: 180.0,
        // Three wheels, the main pair just behind the centre of mass; then
        // nose, wing tips, tail and belly.
        contact_points: vec![
            Vec3::new(0.0, -0.16, -0.26),
            Vec3::new(-0.16, -0.16, 0.06),
            Vec3::new(0.16, -0.16, 0.06),
            Vec3::new(0.0, 0.0, -0.33),
            Vec3::new(-0.75, 0.12, -0.05),
            Vec3::new(0.75, 0.12, -0.05),
            Vec3::new(0.0, 0.22, 0.82),
            Vec3::new(0.0, -0.02, 0.80),
            Vec3::new(0.0, -0.04, 0.20),
        ],
        wheels: 3,
        collision_radius: 0.03,
        restitution: 0.15,
        ..DroneParams::default()
    }
}

fn heli() -> DroneParams {
    // A 700-size electric model as it is typically built: 690 mm main
    // blades on a 1.5 m rotor turning at 1800 rpm, 105 mm tail blades
    // geared 4.5 to 1, a 520 KV motor geared 10.5 to 1 on 12S (2 x 6S
    // 5000 mAh), a flybarless controller. 3.8 kg flying, on the light side.
    // The hub stands 0.26 m above the centre of mass, the tail rotor 0.93 m
    // behind it.
    let degrees = |d: f32| d.to_radians();
    let h = Heli {
        // Clockwise from above, as most model helicopters turn: the body
        // is pushed nose-left, and the tail rotor pushes the tail left.
        rotation: 1.0,
        // Two blades of 62 mm chord: blade area over disc area.
        solidity: 2.0 * 0.062 / (std::f32::consts::PI * 0.75),
        // A symmetrical section, less a little for the tips.
        lift_slope: 5.5,
        profile_drag: 0.011,
        stall_lift: 1.1,
        headspeed: 1800.0 * std::f32::consts::TAU / 60.0,
        // The ESC's governor: a full signal asks for 2400 rpm, which it
        // cannot quite reach under load; 75% holds 1800.
        governor_top: 2400.0 * std::f32::consts::TAU / 60.0,
        // From rest to the headspeed in about three seconds.
        spool_rate: 0.25,
        // Blade grips about 50 mm out and stiff dampers.
        hub_stiffness: 140.0,
        // Lock number about 4.5 (heavy blades): 16 / (4.5 x 188 rad/s).
        flap_time: 0.019,
        // A full servo throw is 24 degrees of blade pitch, of which the
        // collective uses half either way and the cyclic up to ten degrees.
        servo_pitch: degrees(24.0),
        // CCPM 120: servos left front, right front and behind, as
        // ArduPilot's H3-120 has them.
        servo_azimuth: [degrees(-60.0), degrees(60.0), degrees(180.0)],
        max_cyclic: degrees(10.0),
        collective_range: degrees(12.0),
        tail_radius: 0.125,
        tail_solidity: 2.0 * 0.028 / (std::f32::consts::PI * 0.125),
        tail_ratio: 4.5,
        // 25 degrees of tail pitch either way of the 7 at the servo's centre.
        tail_pitch: degrees(25.0),
        tail_offset: degrees(7.0),
        trim: Default::default(),
    };
    let mut p = DroneParams {
        airframe: Airframe::Heli,
        mass: 3.8,
        // Long and narrow: about the nose (pitch) and the shaft (yaw) the
        // boom and tail weigh in; in roll little but the blades do.
        inertia: Vec3::new(0.30, 0.28, 0.09),
        motors: vec![
            // The main rotor's hub, then the tail rotor's.
            MotorMount { position: Vec3::new(0.0, 0.26, 0.0), reaction: 1.0, efficiency: 1.0, axis: Vec3::Y },
            MotorMount { position: Vec3::new(0.0, 0.07, 0.93), reaction: 0.0, efficiency: 0.0, axis: Vec3::NEG_X },
        ],
        panels: vec![
            // The horizontal stabiliser halfway down the boom, in the
            // rotor's wash, and the vertical fin under the tail rotor.
            Panel {
                position: Vec3::new(0.0, 0.03, 0.62),
                normal: Vec3::Y,
                area: 0.022,
                aspect: 2.8,
                incidence: 0.0,
                stall: 0.3,
                drag: 0.02,
                control: None,
                wash: 0.5,
            },
            Panel {
                position: Vec3::new(0.0, -0.02, 0.9),
                normal: Vec3::X,
                area: 0.02,
                aspect: 1.5,
                incidence: 0.0,
                stall: 0.3,
                drag: 0.02,
                control: None,
                wash: 0.0,
            },
        ],
        // Canopy and frame: little from ahead, more from the side and below.
        drag_area: Vec3::new(0.09, 0.10, 0.025),
        angular_drag: 0.002,
        // What the generic sums want of a rotor, as a fixed-pitch rotor
        // that hovers it at the headspeed would have them.
        prop_radius: 0.75,
        thrust_coeff: 1.05e-3,
        torque_coeff: 0.087,
        pitch_per_radian: 0.03,
        rotor_drag_coeff: 0.0,
        // Two 160 g blades, grips, main gear and tail drive.
        rotor_inertia: 0.065,
        // 520 KV through the 10.5:1 gearing, taken at the rotor.
        motor_kv: 520.0 / 10.5 * std::f32::consts::TAU / 60.0,
        motor_resistance: 0.03,
        max_current: 150.0,
        brake_current: 0.0,
        // Gears, belt and bearings.
        rotor_friction: 1.0e-3,
        cells: 12,
        capacity_ah: 5.0,
        battery_resistance: 0.04,
        wash_thrust_loss: 0.1,
        wash_turbulence: 0.15,
        idle: 0.0,
        max_rate: 360.0,
        // Two skids 0.26 m apart, then the nose, the head, the tail fin,
        // the tail rotor and the four quarters of the main rotor.
        contact_points: vec![
            Vec3::new(-0.13, -0.22, -0.22),
            Vec3::new(0.13, -0.22, -0.22),
            Vec3::new(-0.13, -0.22, 0.18),
            Vec3::new(0.13, -0.22, 0.18),
            Vec3::new(0.0, 0.0, -0.45),
            Vec3::new(0.0, 0.30, 0.0),
            Vec3::new(0.0, -0.08, 0.95),
            Vec3::new(-0.13, 0.07, 0.93),
            Vec3::new(0.0, 0.26, -0.75),
            Vec3::new(0.0, 0.26, 0.75),
            Vec3::new(-0.75, 0.26, 0.0),
            Vec3::new(0.75, 0.26, 0.0),
        ],
        collision_radius: 0.02,
        restitution: 0.1,
        friction: 0.6,
        heli: Some(h),
        ..DroneParams::default()
    };
    p.heli = Some(Heli { trim: h.hover(&p), ..h });
    p
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::control::{Controls, FlightMode};
    use crate::sensors::SensorNoise;
    use crate::sim::Sim;

    #[test]
    fn every_airframe_is_balanced_and_can_fly() {
        for airframe in Airframe::ALL {
            let p = airframe.params();
            let key = airframe.key();
            assert_eq!(p.airframe, airframe);
            assert_eq!(Airframe::from_key(key), Some(airframe));
            if p.is_plane() || p.is_heli() {
                continue;
            }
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
            if p.is_plane() || p.is_heli() {
                continue;
            }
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
                let turning = w.length();
                run(&mut sim, 0.6, &c);
                let w = sim.state.angular_velocity;
                // At rest, or as good as: the last few hundredths die out
                // slower on slow motors (the Kayoumini's take 57 ms).
                let left = if p.motor_lag() > 0.05 { 0.06 } else { 0.03 };
                assert!(w.length() < 0.05f32.max(left * turning), "{key} after axis {axis}: {w} from {turning}");
                // And back the way it came, to be level for the next stick:
                // left banked it would slide off faster than the lightest
                // of them can fly, which is no test of its controller.
                (c.roll, c.pitch, c.yaw) = (-sticks.0, -sticks.1, -sticks.2);
                run(&mut sim, 0.3, &c);
                (c.roll, c.pitch, c.yaw) = (0.0, 0.0, 0.0);
                run(&mut sim, 0.6, &c);
            }
        }
    }

    /// With the sticks centred again after a turn, none goes on turning by
    /// itself, however much throttle it is given (the Kayoumini did, by 200
    /// deg/s and more from half throttle up).
    #[test]
    fn the_light_quads_do_not_wobble_with_the_throttle_up() {
        for airframe in [Airframe::Racer, Airframe::Air75, Airframe::Kayoumini, Airframe::Three] {
            for throttle in [0.3, 0.57, 0.9] {
                let mut sim = Sim::new(airframe.params());
                sim.reset(Vec3::new(0.0, 60.0, 0.0), 0.0);
                let mut c = Controls { armed: true, throttle, ..Controls::default() };
                let mut worst = 0.0f32;
                run(&mut sim, 1.0, &c, |_, _| {});
                c.roll = 0.4;
                run(&mut sim, 0.3, &c, |_, _| {});
                c.roll = 0.0;
                run(&mut sim, 1.5, &c, |_, _| {});
                run(&mut sim, 3.0, &c, |s, _| worst = worst.max(s.state.angular_velocity.length().to_degrees()));
                println!("{airframe:?} at {throttle}: {worst:.1} deg/s");
                // (Flat out the 3" still sways, by some 65 deg/s.)
                let most = if throttle < 0.6 { 15.0 } else { 80.0 };
                assert!(worst < most, "{airframe:?} at throttle {throttle}: {worst} deg/s");
            }
        }
    }

    fn run(sim: &mut Sim, seconds: f32, c: &Controls, mut each: impl FnMut(&Sim, f32)) {
        for step in 0..(seconds * Sim::RATE_HZ) as u32 {
            sim.step(c);
            each(sim, step as f32 * Sim::DT);
        }
    }

    fn plane_on_the_runway() -> Sim {
        let p = Airframe::Plane.params();
        let mut sim = Sim::new(p.clone());
        sim.sensor_noise = SensorNoise::none();
        sim.reset(Vec3::new(0.0, p.stance(), 0.0), 0.0);
        sim
    }

    /// Prints how the plane flies, hands off, across its speeds.
    #[test]
    fn the_plane_takes_off_flies_level_and_turns() {
        let mut sim = plane_on_the_runway();
        let mut c = Controls { armed: true, ..Controls::default() };
        run(&mut sim, 1.0, &c, |_, _| {});
        assert!(sim.on_ground);
        let up = sim.state.rotation * Vec3::Y;
        assert!(up.y > 0.99, "not standing on its wheels: up = {up}");
        assert!(sim.state.velocity.length() < 0.05, "rolling away: {}", sim.state.velocity);

        // A pilot who holds the nose at a given height above the horizon.
        let hold_nose = |sim: &Sim, wanted: f32| {
            let nose = sim.state.rotation * Vec3::NEG_Z;
            ((nose.y - wanted) * 2.0).clamp(-0.3, 0.3)
        };
        // Full throttle, and the nose up once it is fast enough to fly: it
        // runs straight, lifts off and climbs away.
        c.throttle = 1.0;
        let mut lift_off = None;
        for step in 0..6000 {
            c.pitch = if sim.state.velocity.length() > 11.0 { hold_nose(&sim, 0.25) } else { 0.0 };
            sim.step(&c);
            if lift_off.is_none() && sim.state.position.y > 1.0 {
                let t = step as f32 * Sim::DT;
                lift_off = Some((t, -sim.state.position.z, sim.state.velocity.length()));
            }
        }
        let (t, run_length, speed) = lift_off.expect("never left the ground");
        println!("lift-off after {t:.1} s and {run_length:.0} m at {speed:.1} m/s");
        println!("six seconds on: {:.0} m up, {:.1} m/s", sim.state.position.y, sim.state.velocity.length());
        assert!(run_length < 60.0, "ground run {run_length} m");
        assert!(sim.state.position.x.abs() < 15.0, "swung off the runway: {}", sim.state.position);
        assert!(sim.state.position.y > 8.0, "y = {}", sim.state.position.y);

        // Levelled off at two-thirds throttle, then hands off: it flies on.
        c.throttle = 0.65;
        for _ in 0..6000 {
            c.pitch = hold_nose(&sim, 0.02);
            sim.step(&c);
        }
        c.pitch = 0.0;
        let before = sim.state.position.y;
        run(&mut sim, 4.0, &c, |_, _| {});
        let speed = sim.state.velocity.length();
        let up = sim.state.rotation * Vec3::Y;
        let climb = (sim.state.position.y - before) / 4.0;
        println!("cruise: {speed:.1} m/s, climbing {climb:.2} m/s, up {up}");
        assert!(!sim.on_ground);
        assert!((10.0..30.0).contains(&speed), "speed {speed}");
        assert!(climb.abs() < 1.5, "climbing {climb} m/s");
        assert!(up.y > 0.97, "up = {up}");
        assert!(sim.state.angular_velocity.length() < 0.1, "{}", sim.state.angular_velocity);

        // Each stick turns it the right way: +X nose-up, +Y nose-left, +Z roll-left.
        for (sticks, axis) in [((0.5, 0.0, 0.0), 2), ((0.0, 0.3, 0.0), 0), ((0.0, 0.0, 0.5), 1)] {
            (c.roll, c.pitch, c.yaw) = sticks;
            run(&mut sim, 0.4, &c, |_, _| {});
            let w = sim.state.angular_velocity;
            println!("sticks {sticks:?}: rates {w}");
            assert!(w[axis] < -0.15, "axis {axis}: {w}");
            (c.roll, c.pitch, c.yaw) = (-sticks.0, -sticks.1, -sticks.2);
            run(&mut sim, 0.4, &c, |_, _| {});
            (c.roll, c.pitch, c.yaw) = (0.0, 0.0, 0.0);
            run(&mut sim, 1.0, &c, |_, _| {});
        }
    }

    /// In angle mode the plane levels itself: rolled and nosed down by hand,
    /// then sticks centred, it comes back to wings level and flies on; full
    /// roll stick holds a bank near the most it is allowed, not a roll.
    #[test]
    fn the_plane_levels_itself_in_angle_mode() {
        let mut sim = plane_on_the_runway();
        let mut c = Controls { armed: true, throttle: 1.0, ..Controls::default() };
        // Off the catapult and climbing away in angle mode, the stick
        // back.
        sim.launch();
        sim.mode = FlightMode::Angle;
        c.pitch = -0.6;
        run(&mut sim, 6.0, &c, |_, _| {});
        let up = sim.state.rotation * Vec3::Y;
        println!("climbed: {:.0} m up, {:.1} m/s, up {up}", sim.state.position.y, sim.state.velocity.length());
        assert!(sim.state.position.y > 12.0 && up.y > 0.95, "did not climb away level in angle mode");
        c.throttle = 0.7;
        // Banked and nose down by hand in acro...
        sim.mode = FlightMode::Acro;
        (c.roll, c.pitch) = (0.4, 0.2);
        run(&mut sim, 0.4, &c, |_, _| {});
        let up = sim.state.rotation * Vec3::Y;
        println!("banked: up {up}");
        assert!(up.y < 0.9, "not banked: {up}");
        // ...then angle mode, sticks centred: level again.
        sim.mode = FlightMode::Angle;
        (c.roll, c.pitch) = (0.0, 0.0);
        run(&mut sim, 4.0, &c, |_, _| {});
        let up = sim.state.rotation * Vec3::Y;
        println!("levelled: up {up}, {:.0} m up, {:.1} m/s", sim.state.position.y, sim.state.velocity.length());
        assert!(up.y > 0.98, "not level: {up}");
        assert!(!sim.on_ground);
        // Full roll stick: a steady bank, about the most allowed.
        c.roll = 1.0;
        run(&mut sim, 3.0, &c, |_, _| {});
        let up = sim.state.rotation * Vec3::Y;
        let bank = up.y.clamp(-1.0, 1.0).acos().to_degrees();
        println!("full stick: bank {bank:.0} degrees");
        assert!((30.0..60.0).contains(&bank), "bank {bank}");
    }

    /// With nobody flying it: the surfaces fixed a touch nose-up, the motor off. A stable
    /// plane settles into a glide and neither tumbles nor dives in.
    #[test]
    fn the_plane_glides_by_itself() {
        let p = Airframe::Plane.params();
        let mut s = crate::dynamics::State {
            position: Vec3::new(0.0, 500.0, 0.0),
            velocity: Vec3::new(0.0, 0.0, -14.0),
            ..Default::default()
        };
        let around = crate::dynamics::Surroundings::default();
        let surfaces = [0.0, 0.1, 0.0, 0.0];
        let mut log = Vec::new();
        for step in 0..40_000 {
            s.integrate(&p, [0.0; crate::MAX_ROTORS], surfaces, &around, 0.001);
            if step % 1000 == 999 {
                log.push((s.velocity.length(), -s.velocity.y, (s.rotation * Vec3::Y).y));
            }
        }
        // It porpoises gently: take the last twenty seconds together.
        let late = &log[20..];
        let mean = |f: fn(&(f32, f32, f32)) -> f32| late.iter().map(f).sum::<f32>() / late.len() as f32;
        let (speed, sink) = (mean(|l| l.0), mean(|l| l.1));
        let upright = late.iter().map(|l| l.2).fold(1.0, f32::min);
        println!("glide: {speed:.1} m/s, sinking {sink:.2} m/s, glide ratio {:.1}", speed / sink);
        assert!(upright > 0.95, "rolled over: {log:?}");
        assert!((8.0..20.0).contains(&speed), "speed {speed}: {log:?}");
        assert!(speed / sink > 4.0, "glide ratio {}", speed / sink);
    }

    /// Off the catapult at full throttle with the sticks alone, it climbs
    /// away.
    #[test]
    fn the_plane_flies_away_from_the_catapult() {
        let mut sim = plane_on_the_runway();
        let c = Controls { armed: true, throttle: 1.0, ..Controls::default() };
        run(&mut sim, 0.5, &c, |_, _| {});
        assert!(sim.on_ground);
        sim.launch();
        run(&mut sim, 0.4, &c, |_, _| {});
        println!("off the catapult: {:.1} m up at {:.1} m/s", sim.state.position.y, sim.state.velocity.length());
        let mut lowest = f32::MAX;
        run(&mut sim, 6.0, &c, |sim, _| lowest = lowest.min(sim.state.position.y));
        let s = &sim.state;
        println!("lowest {lowest:.1} m, after 6 s {:.1} m up at {:.1} m/s", s.position.y, s.velocity.length());
        assert!(lowest > 0.5, "sank to {lowest} m");
        assert!(s.position.y > 8.0 && (s.rotation * Vec3::Y).y > 0.9, "{s:?}");
    }
}
