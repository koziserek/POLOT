//! The airframes there are to fly.

use glam::Vec3;

use crate::heli::Heli;
use crate::params::{Airbrake, Control, DroneParams, Launch, MotorMount, Panel, PlaneTune, AILERON, ELEVATOR, RUDDER, SPOILER};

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
    /// A 1.1 m flying wing for FPV with a pusher propeller, elevons and
    /// winglets, no tail: 1.0 kg. Thrown or catapulted, landed on its belly.
    Wing,
    /// A 2.8 m glider with no motor: ailerons, elevator, rudder and
    /// airbrakes, on a belly skid: 2.4 kg. Launched up a line.
    Glider,
    /// A 2.0 m high-wing towplane with as much thrust as it weighs, on
    /// three big wheels: 4.2 kg.
    Tug,
    /// A 1.2 m aerobatic plane with a symmetrical wing, big surfaces and
    /// more thrust than weight, on two wheels and a tail wheel: 1.5 kg.
    Aerobat,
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
    /// A plane: one motor or none, ailerons and elevator (or elevons
    /// that are both), and most have a rudder.
    Plane,
    /// A single-rotor helicopter: the ESC with its governor, three
    /// swashplate servos (120 degrees apart) and the tail pitch servo.
    Heli,
}

impl Airframe {
    pub const ALL: [Airframe; 16] = [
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
        Airframe::Wing,
        Airframe::Glider,
        Airframe::Tug,
        Airframe::Aerobat,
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
            Airframe::Wing => "wing",
            Airframe::Glider => "glider",
            Airframe::Tug => "tug",
            Airframe::Aerobat => "aerobat",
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
            Airframe::Plane | Airframe::Wing | Airframe::Glider | Airframe::Tug | Airframe::Aerobat => Layout::Plane,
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
            Airframe::Wing => wing(),
            Airframe::Glider => glider(),
            Airframe::Tug => tug(),
            Airframe::Aerobat => aerobat(),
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
    // meets a wall is a duct: a ball the size of one round each motor, its
    // underside where the drawn ducts' is, 8.8 mm below the centre of mass
    // (godot/craft_whoop.gd, `FEET`).
    let ball = 0.018;
    let mut contact_points: Vec<Vec3> =
        motors.iter().map(|m| Vec3::new(m.position.x, ball - 0.0088, m.position.z)).collect();
    // The battery's underside is level with the ducts': it stands flat.
    contact_points.push(Vec3::new(0.0, ball - 0.0088, 0.0));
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
        // it on a little under a third of its thrust: halfway up the
        // throttle stick, which is the motors' signal.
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
        // Too little: running free on 4 V the motor draws 0.16 A, where
        // the maker of an 0802 gives 0.49 A. That takes 3.2e-8 (2.2e-8 on
        // the Air75), which costs 5.7 % of the thrust flat out (2.6 %):
        // left until the motor's resistance is looked at with it.
        rotor_friction: 1.0e-8,
        cells: 1,
        capacity_ah: 0.3,
        battery_resistance: 0.07,
        // An all-in-one board with its receiver, an analog camera and a
        // 25 mW transmitter.
        electronics_power: 1.5,
        max_rate: 720.0,
        // The ducts keep some order in the wake it sinks into.
        wash_turbulence: 0.18,
        collision_radius: ball,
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
        // Its board, receiver, camera and a transmitter of up to 400 mW.
        electronics_power: 2.0,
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
        // The AIO15 with its HDZero transmitter, and the camera.
        electronics_power: 3.0,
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
    let (motors, _) = small_quad(0.0495, 0.012);
    // Its pack is strapped under the frame and it sits on that, 37.8 mm
    // below the centre of mass (godot/craft_three.gd, `stands`): a ball
    // round each motor and one round the middle, their undersides there, so
    // that it rests level as on the pack's flat.
    let ball = 0.04;
    let mut contact_points: Vec<Vec3> =
        motors.iter().map(|m| Vec3::new(m.position.x, ball - 0.0378, m.position.z)).collect();
    contact_points.push(Vec3::new(0.0, ball - 0.0378, 0.0));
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
        // A stack and an analog or small digital video set.
        electronics_power: 4.5,
        max_rate: 720.0,
        collision_radius: ball,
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
        // Digital video, a GPS and a long range receiver.
        electronics_power: 10.0,
        max_rate: 600.0,
        // Under the middle of the frame, for a tow line.
        tow_hook: Some(Vec3::new(0.0, -0.03, 0.0)),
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
        // An autopilot with its GPS and radios, a video link, a gimbal.
        electronics_power: 20.0,
        max_rate: 220.0,
        // Under the middle of the frame, for a tow line.
        tow_hook: Some(Vec3::new(0.0, -0.12, 0.0)),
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
        // An autopilot with its GPS and radios, and a video link.
        electronics_power: 15.0,
        max_rate: 360.0,
        // Under the middle of the frame, for a tow line.
        tow_hook: Some(Vec3::new(0.0, -0.06, 0.0)),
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
        // As the heavy quad, with a bigger gimbal.
        electronics_power: 25.0,
        max_rate: 180.0,
        // Under the middle of the frame, for a tow line.
        tow_hook: Some(Vec3::new(0.0, -0.15, 0.0)),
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
        electronics_power: 30.0,
        max_rate: 150.0,
        // Under the middle of the frame, for a tow line.
        tow_hook: Some(Vec3::new(0.0, -0.15, 0.0)),
        ..DroneParams::default()
    })
}

/// The way every plane's propeller turns: clockwise seen from the cockpit,
/// as the ordinary propeller of a model or of most full-size engines does.
/// Along its thrust that is anticlockwise seen from ahead, where a rotor's
/// "above" is: a `reaction` of -1. So the frame is turned to the left by its
/// propeller, and rolls left when the throttle is opened.
const PLANE_PROPELLER: f32 = -1.0;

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
        span: 0.375,
        aspect: 6.8,
        incidence: if aileron.is_some() { 0.055 } else { 0.09 },
        stall: 0.26,
        drag: 0.012,
        control: aileron.map_or(Control::NONE, |worth| Control::one(AILERON, worth)),
        airbrake: None,
        wash: 0.0,
    };
    // Tailplane and fin sit in the propeller's wash, which is what steers
    // the plane on the ground and at the stall.
    let tailplane = |x: f32| Panel {
        position: Vec3::new(x, 0.02, 0.75),
        normal: Vec3::Y,
        area: 0.03,
        span: 0.23,
        aspect: 4.0,
        // Set to carry a little: hands off, the plane trims at a speed
        // well clear of the stall.
        incidence: 0.012,
        stall: 0.24,
        drag: 0.012,
        control: Control::one(ELEVATOR, -0.22),
        airbrake: None,
        wash: 0.35,
    };
    let fin = Panel {
        position: Vec3::new(0.0, 0.11, 0.78),
        normal: Vec3::X,
        area: 0.035,
        span: 0.19,
        aspect: 2.5,
        incidence: 0.0,
        stall: 0.24,
        drag: 0.012,
        control: Control::one(RUDDER, -0.30),
        airbrake: None,
        wash: 0.35,
    };
    // The fuselage's side: a poor wing, but it resists a sideslip.
    let fuselage = Panel {
        position: Vec3::new(0.0, 0.0, 0.10),
        normal: Vec3::X,
        area: 0.07,
        span: 0.11,
        aspect: 0.3,
        incidence: 0.0,
        stall: 0.5,
        drag: 0.0,
        control: Control::NONE,
        airbrake: None,
        wash: 0.0,
    };
    DroneParams {
        airframe: Airframe::Plane,
        mass: 1.8,
        inertia: Vec3::new(0.12, 0.20, 0.09),
        motors: vec![MotorMount {
            position: Vec3::new(0.0, 0.0, -0.32),
            reaction: PLANE_PROPELLER,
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
        // A receiver, four servos at work, a flight controller and video.
        electronics_power: 6.0,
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
        // On top of the fuselage behind the wing: it can pull a light glider.
        tow_hook: Some(Vec3::new(0.0, 0.08, 0.20)),
        ..DroneParams::default()
    }
}

/// A wing with straight edges from root to tip, the same on both sides, to
/// be cut into pieces.
struct Planform {
    /// Where the root's quarter-chord point is, from the centre of mass, m.
    root: Vec3,
    /// From the root to a tip, m.
    half_span: f32,
    /// Chord at the root and at the tip, m.
    chords: (f32, f32),
    /// How far the quarter-chord line is swept back, and how far the
    /// halves are raised, rad.
    sweep: f32,
    dihedral: f32,
    stall: f32,
    drag: f32,
}

impl Planform {
    fn area(&self) -> f32 {
        (self.chords.0 + self.chords.1) * self.half_span
    }

    fn aspect(&self) -> f32 {
        4.0 * self.half_span * self.half_span / self.area()
    }

    /// The piece `i` of `n` from the root, on the left (`side` -1) or the
    /// right (+1): with no control surface, set at `incidence`.
    fn piece(&self, side: f32, i: usize, n: usize, incidence: f32) -> Panel {
        let width = self.half_span / n as f32;
        let out = (i as f32 + 0.5) * width;
        let chord = self.chords.0 + (self.chords.1 - self.chords.0) * out / self.half_span;
        Panel {
            position: self.root + Vec3::new(side * out, out * self.dihedral.tan(), out * self.sweep.tan()),
            normal: Vec3::new(-side * self.dihedral.sin(), self.dihedral.cos(), 0.0),
            area: chord * width,
            span: width,
            aspect: self.aspect(),
            incidence,
            stall: self.stall,
            drag: self.drag,
            control: Control::NONE,
            airbrake: None,
            wash: 0.0,
        }
    }
}

/// A fuselage's side: a poor wing, but it resists a sideslip.
fn fuselage_side(at: Vec3, area: f32, height: f32, aspect: f32) -> Panel {
    Panel {
        position: at,
        normal: Vec3::X,
        area,
        span: height,
        aspect,
        incidence: 0.0,
        stall: 0.5,
        drag: 0.0,
        control: Control::NONE,
        airbrake: None,
        wash: 0.0,
    }
}

/// A flying wing of the kind flown by FPV over long distances: the class of
/// the 1.0 to 1.2 m foam wings with a pusher motor behind the trailing edge
/// (Sonicmodell AR Wing Pro, ZOHD Dart XL, Reptile S1100), whose makers
/// give 0.9 to 1.3 kg flying, 23 to 27 dm² and a 2216-size motor of about
/// 1400 KV on 4S with a 7 or 8 inch propeller. The numbers are from memory
/// of those, not measured.
///
/// 1.1 m span, 0.27 m² (root chord 0.34 m, tip 0.15 m: aspect ratio 4.5),
/// 1.0 kg: 3.7 kg/m². The root stalls at a lift coefficient of 1.0 (4.35
/// per radian at this aspect ratio, to 0.23 rad), but the whole wing never
/// gets there: to hold the nose that high the elevons are up by what 0.08
/// rad of angle of attack is worth, and with the twist the middle third
/// of each half then carries 0.58 and the tip 0.49, on the whole wing 0.73:
/// 2 x 9.81 / (1.225 x 0.27 x 0.73) gives a stall at 9.0 m/s (a tailless
/// wing pays for its stability there). Drag at no lift: 0.011 on the wing,
/// the winglets, and 0.0035 m² of pod, 0.025 in all on the wing's area;
/// induced drag CL² / (pi x 4.5 x 0.8): the best glide is
/// 1 / (2 sqrt(0.025 x 0.0884)), 10.6 to 1, at CL 0.54 and 10.5 m/s. Flat
/// out it flies at about 31 m/s, and cruises at 17 on half throttle.
///
/// There is no tail. It is stable in pitch because the wing is swept back
/// 26 degrees and its centre of mass lies 8 % of the mean chord ahead of
/// where the whole wing's lift acts; and it trims because the wing is
/// twisted, the tips set 2.2 degrees lower than the root (which is what a
/// reflexed section does for a real one): the tips, behind the centre of
/// mass, carry less than their share, and that holds the nose up. With the
/// elevons at rest it glides at 15.5 m/s.
fn wing() -> DroneParams {
    let plan = Planform {
        // The centre of mass is 98 mm behind the root's quarter chord, the
        // wing's lift on the whole 119 mm.
        root: Vec3::new(0.0, 0.0, -0.098),
        half_span: 0.55,
        chords: (0.34, 0.15),
        sweep: 26.0f32.to_radians(),
        dihedral: 3.0f32.to_radians(),
        stall: 0.23,
        drag: 0.011,
    };
    // The outer two thirds of each half carry the elevons: a quarter of the
    // chord, 20 degrees either way, of which the elevator and the aileron
    // may each use two thirds.
    let twist = [0.050, 0.031, 0.011];
    let mut panels = Vec::new();
    for side in [-1.0, 1.0] {
        for (i, incidence) in twist.into_iter().enumerate() {
            let mut piece = plan.piece(side, i, 3, incidence);
            if i > 0 {
                piece.control = Control::two((ELEVATOR, -0.14), (AILERON, -side * 0.14), 0.21);
            }
            panels.push(piece);
        }
        // A winglet at the tip, behind the centre of mass: all the fin it has.
        panels.push(Panel {
            position: Vec3::new(side * 0.55, 0.085, 0.25),
            normal: Vec3::X,
            area: 0.016,
            span: 0.13,
            aspect: 1.6,
            incidence: 0.0,
            stall: 0.3,
            drag: 0.012,
            control: Control::NONE,
            airbrake: None,
            wash: 0.0,
        });
    }
    panels.push(fuselage_side(Vec3::new(0.0, 0.0, -0.06), 0.02, 0.07, 0.3));
    DroneParams {
        airframe: Airframe::Wing,
        mass: 1.0,
        // Battery, motor and camera sit in the middle: little to turn in
        // pitch, the foam wing's 0.35 kg in roll.
        inertia: Vec3::new(0.013, 0.036, 0.024),
        // A pusher behind the trailing edge, on the centre line. It turns
        // the way the tractors do: wings of this kind fly an ordinary
        // propeller put on to push, the motor run the other way round, far
        // more often than a left-handed one.
        motors: vec![MotorMount { position: Vec3::new(0.0, 0.0, 0.19), reaction: PLANE_PROPELLER, efficiency: 1.0, axis: Vec3::NEG_Z }],
        panels,
        drag_area: Vec3::new(0.012, 0.02, 0.0035),
        angular_drag: 0.001,
        // A 1400 KV motor on 4S turning a 7x6 propeller: 12 N standing
        // still, a little more than its weight, pitched for 45 m/s.
        prop_radius: 0.089,
        thrust_coeff: 3.1e-6,
        torque_coeff: 0.0198,
        pitch_per_radian: 0.0243,
        rotor_drag_coeff: 2.0e-4,
        rotor_inertia: 1.2e-5,
        motor_kv: 1400.0 * std::f32::consts::TAU / 60.0,
        motor_resistance: 0.08,
        max_current: 45.0,
        brake_current: 10.0,
        rotor_friction: 8.0e-6,
        cells: 4,
        capacity_ah: 3.0,
        battery_resistance: 0.025,
        // A flight controller, a receiver, two servos, a GPS and digital video.
        electronics_power: 9.0,
        max_rate: 240.0,
        plane: PlaneTune { reference_speed: 16.0, pitch_share: 0.5, roll: (0.18, 0.08, 1.0), pitch: (0.30, 0.12, 2.0), yaw: (0.0, 0.0), level_nose: 0.0 },
        launch: Launch { carried: true, ..Launch::default() },
        // The belly, its front corners and its back; the tips; then the
        // nose and the tops of the winglets. No wheels: it lands on its
        // belly.
        contact_points: vec![
            Vec3::new(-0.05, -0.035, -0.16),
            Vec3::new(0.05, -0.035, -0.16),
            Vec3::new(0.0, -0.035, 0.12),
            Vec3::new(-0.55, 0.0, 0.22),
            Vec3::new(0.55, 0.0, 0.22),
            Vec3::new(0.0, 0.0, -0.27),
            Vec3::new(-0.55, 0.15, 0.27),
            Vec3::new(0.55, 0.15, 0.27),
            // Halfway out along each half, and the motor.
            Vec3::new(-0.28, 0.01, 0.06),
            Vec3::new(0.28, 0.01, 0.06),
            Vec3::new(0.0, 0.0, 0.20),
        ],
        wheels: 0,
        collision_radius: 0.03,
        restitution: 0.1,
        // Foam on grass.
        friction: 0.45,
        // In the nose: it can be towed, and with its propeller behind it
        // cannot tow.
        tow_hook: Some(Vec3::new(0.0, 0.0, -0.28)),
        ..DroneParams::default()
    }
}

/// A glider with no motor, of the class of the 2.6 to 3 m scale and sport
/// gliders with ailerons and airbrakes (ASW 28, ASK 21 and Pilatus B4
/// models of that span, the heavier 3 m thermal gliders), which fly at 1.8
/// to 2.8 kg and 45 to 60 g/dm². The numbers are from memory of those, not
/// measured.
///
/// 2.8 m span, 0.52 m² (root chord 0.22 m, tip 0.152 m: aspect ratio 15.1),
/// 2.4 kg: 4.6 kg/m². The wing stalls at a lift coefficient of 1.2 (5.55
/// per radian to 0.22 rad), the outer thirds, set 1.5 degrees lower, a
/// little later: 2 x 23.5 / (1.225 x 0.52 x 1.17) gives a stall at 7.9 m/s.
/// Drag at no lift, on the wing's area: 0.020 of the wing itself (a small
/// wing's section at its Reynolds number of 150,000), 0.002 of the tail and
/// 0.005 of the fuselage, 0.027; induced drag CL² / (pi x 15.1 x 0.8). The
/// best glide is 1 / (2 sqrt(0.027 x 0.0264)), 18.7 to 1, at CL 1.0 and
/// 8.7 m/s; at 11 m/s (CL 0.63) it is 16.9 to 1, sinking 0.65 m/s; the
/// least sink is just above the stall, 0.45 m/s at 8.3 m/s.
///
/// Its airbrakes rise from the inner third of each half of the wing
/// (Schempp-Hirth brakes): right out they add 0.20 to that third's drag
/// coefficient and spoil a quarter of its lift, which at 11 m/s makes the
/// glide about 5.5 to 1, three times as steep. The built-in controller
/// works them with the throttle stick: at the bottom they are right out,
/// at the top right in.
///
/// It lands on a skid under the belly (a wheel with its brake on, to the
/// sim) and comes to rest leaning on a wing tip. It is launched up a line:
/// 0.7 s of 25 m/s² along the ground and up, then 6.5 s at the 17.5 m/s it
/// has up a slope of 40 degrees, which lets it go 69 m up, 96 m out.
fn glider() -> DroneParams {
    let plan = Planform {
        // The wing's lift acts 45 mm ahead of the centre of mass; the
        // tailplane, a long way behind, carries a little and holds it.
        root: Vec3::new(0.0, 0.05, -0.045),
        half_span: 1.4,
        chords: (0.22, 0.152),
        sweep: 0.0,
        dihedral: 3.0f32.to_radians(),
        stall: 0.22,
        drag: 0.020,
    };
    let mut panels = Vec::new();
    for side in [-1.0, 1.0] {
        let mut inner = plan.piece(side, 0, 3, 0.100);
        inner.airbrake = Some(Airbrake { channel: SPOILER, drag: 0.20, lift: 0.25 });
        let middle = plan.piece(side, 1, 3, 0.100);
        let mut outer = plan.piece(side, 2, 3, 0.074);
        outer.control = Control::one(AILERON, -side * 0.20);
        panels.extend([inner, middle, outer]);
        panels.push(Panel {
            position: Vec3::new(side * 0.16, 0.04, 0.95),
            normal: Vec3::Y,
            area: 0.0275,
            span: 0.26,
            aspect: 5.0,
            // Set to carry what trims it hands off at 11 m/s.
            incidence: 0.047,
            stall: 0.24,
            drag: 0.012,
            control: Control::one(ELEVATOR, -0.22),
            airbrake: None,
            wash: 0.0,
        });
    }
    panels.push(Panel {
        position: Vec3::new(0.0, 0.14, 1.00),
        normal: Vec3::X,
        area: 0.035,
        span: 0.22,
        aspect: 2.8,
        incidence: 0.0,
        stall: 0.24,
        drag: 0.012,
        control: Control::one(RUDDER, -0.30),
        airbrake: None,
        wash: 0.0,
    });
    panels.push(fuselage_side(Vec3::new(0.0, 0.0, 0.10), 0.06, 0.09, 0.2));
    DroneParams {
        airframe: Airframe::Glider,
        mass: 2.4,
        // Long wings (0.9 kg of the weight) and a long, light tail boom.
        inertia: Vec3::new(0.20, 0.62, 0.44),
        motors: Vec::new(),
        panels,
        drag_area: Vec3::new(0.03, 0.05, 0.0026),
        angular_drag: 0.004,
        // It has no motor or propeller. These stand for one that is not
        // there, where the sums want a number.
        prop_radius: 0.1,
        max_current: 0.0,
        brake_current: 0.0,
        // The receiver's own pack, two cells of 1000 mAh, feeding the
        // receiver, six servos at work and the video: some two hours.
        cells: 2,
        capacity_ah: 1.0,
        battery_resistance: 0.06,
        electronics_power: 6.0,
        max_rate: 60.0,
        plane: PlaneTune { reference_speed: 11.0, pitch_share: 0.75, roll: (0.80, 0.36, 4.0), pitch: (0.46, 0.30, 1.2), yaw: (0.7, 0.35), level_nose: -0.06 },
        launch: Launch { push: 25.0, seconds: 0.7, slope: 0.70, line: 6.5, carried: true },
        // The skid under the belly, a little ahead of the centre of mass
        // and as wide as the fuselage; the tail skid; the wing tips; then
        // the nose, under it, and the top of the fin. The tips' balls have
        // their undersides where a tip skid's is, 11 mm under the chord
        // line there, which 3 degrees of dihedral put 123 mm above the
        // centre of mass. (They hung 37 mm lower, 48 mm under the chord
        // line: a wing went down on to its tip at 7.7 degrees of bank,
        // where the wing as it is drawn and as its panels have it touches
        // at 9.3.)
        contact_points: vec![
            Vec3::new(-0.04, -0.085, -0.06),
            Vec3::new(0.04, -0.085, -0.06),
            Vec3::new(0.0, -0.03, 1.02),
            Vec3::new(-1.4, 0.137, -0.02),
            Vec3::new(1.4, 0.137, -0.02),
            Vec3::new(0.0, -0.02, -0.52),
            Vec3::new(0.0, -0.06, -0.30),
            Vec3::new(0.0, 0.26, 1.06),
        ],
        wheels: 0,
        collision_radius: 0.025,
        restitution: 0.1,
        // A skid on grass.
        friction: 0.35,
        // In the nose, where the tow line and the winch line go.
        tow_hook: Some(Vec3::new(0.0, -0.02, -0.54)),
        ..DroneParams::default()
    }
}

/// A towplane, of the class of the 2 m electric tugs that clubs pull 3 m
/// gliders up with (high-wing "bush" planes and purpose-built tugs of 1.8
/// to 2.2 m on 6S with a 15 or 16 inch propeller, 3.5 to 5 kg). The numbers
/// are from memory of those, not measured.
///
/// 2.0 m span, 0.33 m chord, 0.66 m² (aspect ratio 6.1), 4.2 kg: 6.4 kg/m².
/// The wing stalls at a lift coefficient of 1.3 (4.72 per radian to 0.275
/// rad), the outer halves, twisted 2 degrees down, later: on the whole wing
/// about 1.2, and 2 x 41.2 / (1.225 x 0.66 x 1.2) gives a stall at 9.2 m/s.
/// Drag at no lift on the wing's area: 0.014 of the wing, 0.003 of the tail
/// and 0.018 of the fuselage and its wheels, 0.035; induced drag
/// CL² / (pi x 6.1 x 0.8): the best glide is 1 / (2 sqrt(0.035 x 0.0655)),
/// 10.4 to 1, at CL 0.73 and 11.8 m/s.
///
/// A 340 KV motor on 6S turns a 15x10 propeller: 45 N standing still, a
/// little more than the plane weighs, and still 27 N at 13 m/s, where its
/// drag is 4 N: it climbs at 7 m/s there, and that is about its best,
/// which is the speed a glider of 2.4 kg wants to be towed at. Flat out
/// and level it reaches 26 m/s.
fn tug() -> DroneParams {
    let plan = Planform {
        root: Vec3::new(0.0, 0.11, -0.06),
        half_span: 1.0,
        chords: (0.33, 0.33),
        sweep: 0.0,
        dihedral: 3.0f32.to_radians(),
        stall: 0.275,
        drag: 0.014,
    };
    let mut panels = Vec::new();
    for side in [-1.0, 1.0] {
        let inner = plan.piece(side, 0, 2, 0.085);
        let mut outer = plan.piece(side, 1, 2, 0.050);
        outer.control = Control::one(AILERON, -side * 0.2);
        panels.extend([inner, outer]);
        // The tail sits in the propeller's wash, as the trainer's.
        panels.push(Panel {
            position: Vec3::new(side * 0.20, 0.03, 1.02),
            normal: Vec3::Y,
            area: 0.055,
            span: 0.34,
            aspect: 4.2,
            incidence: 0.010,
            stall: 0.24,
            drag: 0.012,
            control: Control::one(ELEVATOR, -0.24),
            airbrake: None,
            wash: 0.35,
        });
    }
    panels.push(Panel {
        position: Vec3::new(0.0, 0.17, 1.06),
        normal: Vec3::X,
        area: 0.055,
        span: 0.26,
        aspect: 2.5,
        incidence: 0.0,
        stall: 0.24,
        drag: 0.012,
        control: Control::one(RUDDER, -0.30),
        airbrake: None,
        wash: 0.35,
    });
    panels.push(fuselage_side(Vec3::new(0.0, 0.0, 0.13), 0.12, 0.16, 0.3));
    DroneParams {
        airframe: Airframe::Tug,
        mass: 4.2,
        inertia: Vec3::new(0.48, 0.80, 0.36),
        motors: vec![MotorMount { position: Vec3::new(0.0, 0.0, -0.45), reaction: PLANE_PROPELLER, efficiency: 1.0, axis: Vec3::NEG_Z }],
        panels,
        drag_area: Vec3::new(0.04, 0.06, 0.012),
        angular_drag: 0.006,
        prop_radius: 0.19,
        thrust_coeff: 6.5e-5,
        torque_coeff: 0.0364,
        pitch_per_radian: 0.0404,
        rotor_drag_coeff: 2.0e-3,
        rotor_inertia: 3.0e-4,
        motor_kv: 340.0 * std::f32::consts::TAU / 60.0,
        motor_resistance: 0.03,
        max_current: 80.0,
        brake_current: 15.0,
        rotor_friction: 5.0e-5,
        cells: 6,
        capacity_ah: 5.0,
        battery_resistance: 0.012,
        // A receiver, five big servos at work, a flight controller and video.
        electronics_power: 8.0,
        max_rate: 150.0,
        plane: PlaneTune { reference_speed: 15.0, pitch_share: 0.5, roll: (0.27, 0.12, 1.2), pitch: (0.42, 0.24, 1.0), yaw: (0.7, 0.3), level_nose: 0.0 },
        launch: Launch { carried: true, ..Launch::default() },
        // Three big wheels, the main pair just behind the centre of mass and
        // half a metre apart; then nose, wing tips, tail and belly.
        contact_points: vec![
            Vec3::new(0.0, -0.24, -0.36),
            Vec3::new(-0.26, -0.24, 0.09),
            Vec3::new(0.26, -0.24, 0.09),
            Vec3::new(0.0, 0.0, -0.47),
            Vec3::new(-1.0, 0.16, -0.06),
            Vec3::new(1.0, 0.16, -0.06),
            Vec3::new(0.0, 0.31, 1.10),
            Vec3::new(0.0, -0.02, 1.08),
            Vec3::new(0.0, -0.06, 0.28),
        ],
        wheels: 3,
        // The nose wheel steers with the rudder, a quarter of a radian
        // either way: what keeps it on a strip when the rudder has too
        // little air on it.
        nose_wheel_steering: 0.25,
        collision_radius: 0.045,
        restitution: 0.15,
        // On top of the fuselage just behind the wing, close above the
        // centre of mass: a glider pulling there does not steer the tug.
        tow_hook: Some(Vec3::new(0.0, 0.13, 0.22)),
        ..DroneParams::default()
    }
}

/// An aerobatic plane for "3D" flying, of the class of the 1.2 m Extra 300
/// and Edge 540 models in light wood or foam (1.2 to 1.6 kg, 35 to 40 dm²,
/// a 12 inch propeller on 4S, thrust half as much again as the weight and
/// more). The numbers are from memory of those, not measured. Chosen for
/// what none of the others does: it rolls twice as fast, flies as well on
/// its back, and hangs on its propeller, steered by the wash over its tail.
///
/// 1.2 m span, 0.36 m² (root chord 0.34 m, tip 0.26 m: aspect ratio 4.0),
/// 1.5 kg: 4.2 kg/m². A symmetrical wing, set at one degree, with no
/// dihedral; it stalls at a lift coefficient of 1.09 (4.19 per radian to
/// 0.26 rad): 2 x 14.7 / (1.225 x 0.36 x 1.09) gives a stall at 7.8 m/s.
/// Drag at no lift on the wing's area: 0.012 of the wing, 0.003 of the
/// tail, 0.019 of the fuselage and wheels, 0.034; induced drag
/// CL² / (pi x 4.0 x 0.8): the best glide is 1 / (2 sqrt(0.034 x 0.0995)),
/// 8.6 to 1, at CL 0.58 and 10.7 m/s.
///
/// A 650 KV motor on 4S turns a 12x6 propeller: 27 N standing still on a
/// full pack, 1.8 times the weight.
fn aerobat() -> DroneParams {
    let plan = Planform {
        // In the middle of the fuselage; its lift acts 60 mm ahead of the
        // centre of mass, which leaves the plane only just stable.
        root: Vec3::new(0.0, 0.0, -0.06),
        half_span: 0.6,
        chords: (0.34, 0.26),
        sweep: 0.0,
        dihedral: 0.0,
        stall: 0.26,
        drag: 0.012,
    };
    let mut panels = Vec::new();
    for side in [-1.0, 1.0] {
        // Ailerons from root to tip, a third of the chord, 30 degrees
        // either way. The inner half of each sits partly in the wash.
        for i in 0..2 {
            let mut piece = plan.piece(side, i, 2, 0.018);
            piece.control = Control::one(AILERON, -side * 0.24);
            piece.wash = if i == 0 { 0.35 } else { 0.0 };
            panels.push(piece);
        }
        // Half the tailplane is elevator, 40 degrees either way.
        panels.push(Panel {
            position: Vec3::new(side * 0.13, 0.0, 0.62),
            normal: Vec3::Y,
            area: 0.0375,
            span: 0.25,
            aspect: 3.3,
            incidence: -0.004,
            stall: 0.26,
            drag: 0.012,
            control: Control::one(ELEVATOR, -0.40),
            airbrake: None,
            wash: 0.6,
        });
    }
    panels.push(Panel {
        position: Vec3::new(0.0, 0.09, 0.66),
        normal: Vec3::X,
        area: 0.045,
        span: 0.24,
        aspect: 2.2,
        incidence: 0.0,
        stall: 0.26,
        drag: 0.012,
        control: Control::one(RUDDER, -0.42),
        airbrake: None,
        wash: 0.6,
    });
    // A deep, flat-sided fuselage: it flies on its side on that.
    panels.push(fuselage_side(Vec3::new(0.0, 0.0, 0.06), 0.12, 0.17, 0.5));
    DroneParams {
        airframe: Airframe::Aerobat,
        mass: 1.5,
        inertia: Vec3::new(0.060, 0.095, 0.038),
        motors: vec![MotorMount { position: Vec3::new(0.0, 0.0, -0.33), reaction: PLANE_PROPELLER, efficiency: 1.0, axis: Vec3::NEG_Z }],
        panels,
        drag_area: Vec3::new(0.02, 0.03, 0.007),
        angular_drag: 0.002,
        prop_radius: 0.152,
        thrust_coeff: 2.82e-5,
        torque_coeff: 0.0231,
        pitch_per_radian: 0.0243,
        rotor_drag_coeff: 1.0e-3,
        rotor_inertia: 1.0e-4,
        motor_kv: 650.0 * std::f32::consts::TAU / 60.0,
        motor_resistance: 0.05,
        max_current: 60.0,
        brake_current: 12.0,
        rotor_friction: 3.0e-5,
        cells: 4,
        capacity_ah: 2.2,
        battery_resistance: 0.03,
        // A receiver, four fast servos at work, a flight controller and video.
        electronics_power: 7.0,
        max_rate: 360.0,
        plane: PlaneTune { reference_speed: 15.0, pitch_share: 0.6, roll: (0.085, 0.03, 0.8), pitch: (0.14, 0.10, 1.5), yaw: (0.8, 0.2), level_nose: 0.0 },
        launch: Launch { carried: true, ..Launch::default() },
        // Two wheels ahead of the centre of mass and a tail wheel; then
        // nose, wing tips, the top of the fin and the belly.
        contact_points: vec![
            Vec3::new(-0.14, -0.17, -0.10),
            Vec3::new(0.14, -0.17, -0.10),
            Vec3::new(0.0, -0.045, 0.72),
            Vec3::new(0.0, 0.0, -0.35),
            Vec3::new(-0.6, 0.0, -0.02),
            Vec3::new(0.6, 0.0, -0.02),
            Vec3::new(0.0, 0.22, 0.74),
            Vec3::new(0.0, -0.07, 0.15),
        ],
        wheels: 3,
        collision_radius: 0.03,
        restitution: 0.15,
        // On top of the fuselage behind the wing.
        tow_hook: Some(Vec3::new(0.0, 0.07, 0.18)),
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
                span: 0.26,
                aspect: 2.8,
                incidence: 0.0,
                stall: 0.3,
                drag: 0.02,
                control: Control::NONE,
                airbrake: None,
                wash: 0.5,
            },
            Panel {
                position: Vec3::new(0.0, -0.02, 0.9),
                normal: Vec3::X,
                area: 0.02,
                span: 0.17,
                aspect: 1.5,
                incidence: 0.0,
                stall: 0.3,
                drag: 0.02,
                control: Control::NONE,
                airbrake: None,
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
        // The flybarless controller, receiver and four big servos at work.
        electronics_power: 10.0,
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
            // nose-left, +Z roll-left. Its height is held the while:
            // banked on the hover's throttle it sinks into its own wake
            // and stays there, and how that shakes it is not what is
            // looked at here (the whoop was left turning at 0.7 rad/s).
            sim.tutor = Sim::TUTOR_HOLD_HEIGHT;
            c.throttle = 0.5;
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

    /// Standing disarmed each draws what its electronics take and no more,
    /// and they cost it next to nothing of its thrust.
    #[test]
    fn the_electronics_draw_their_power_and_leave_the_thrust_alone() {
        use crate::dynamics::{State, Surroundings};
        for airframe in Airframe::ALL {
            let p = airframe.params();
            let volts = p.open_circuit_voltage(0.0);
            let bench = |p: &DroneParams, signal: f32| {
                let mut s = State { battery_voltage: volts, ..State::default() };
                let mut signals = [0.0; crate::MAX_ROTORS];
                signals[..p.rotors()].fill(signal);
                for _ in 0..1000 {
                    s.integrate(p, signals, [0.0; 4], &Surroundings::default(), 0.001);
                    (s.velocity, s.angular_velocity) = (Vec3::ZERO, Vec3::ZERO);
                }
                s
            };
            let resting = bench(&p, 0.0);
            let watts = resting.battery_current * resting.battery_voltage;
            assert!(p.electronics_power > 1.0 && (watts / p.electronics_power - 1.0).abs() < 0.01, "{airframe:?}: {watts} W");
            if p.is_heli() || p.motors.is_empty() {
                continue;
            }
            // Flat out, with them and without.
            let thrust = |p: &DroneParams| bench(p, 1.0).accel_body.length();
            let cost = 1.0 - thrust(&p) / thrust(&DroneParams { electronics_power: 0.0, ..p.clone() });
            println!("{:10} {:4.1} W, {:.2} A standing, costs {:.2} % of the thrust flat out", airframe.key(), p.electronics_power, resting.battery_current, 100.0 * cost);
            assert!((0.0..0.012).contains(&cost), "{airframe:?}: {cost}");
        }
    }

    fn multirotors() -> impl Iterator<Item = Airframe> {
        Airframe::ALL.into_iter().filter(|a| !a.params().is_plane() && !a.params().is_heli())
    }

    /// In the air and settled at a throttle, sensors ideal.
    fn in_the_air(airframe: Airframe, throttle: f32) -> (Sim, Controls) {
        let mut sim = Sim::new(airframe.params());
        sim.sensor_noise = SensorNoise::none();
        sim.reset(Vec3::new(0.0, 500.0, 0.0), 0.0);
        let c = Controls { armed: true, throttle, ..Controls::default() };
        run(&mut sim, 1.0, &c, |_, _| {});
        (sim, c)
    }

    /// With the sticks centred again after a turn, none goes on turning by
    /// itself, however much throttle it is given (the Kayoumini did, by 200
    /// deg/s and more from half throttle up, and the 3" by 66 flat out
    /// until the integral was made three times as strong).
    #[test]
    fn the_light_quads_do_not_wobble_with_the_throttle_up() {
        for airframe in multirotors() {
            let p = airframe.params();
            // Three tenths, 57 % and nine tenths of all the thrust there
            // is, and flat out.
            for thrust in [0.3f32, 0.57, 0.9, 1.0] {
                let throttle = (thrust.sqrt() - p.idle) / (1.0 - p.idle);
                let mut sim = Sim::new(p.clone());
                sim.reset(Vec3::new(0.0, 200.0, 0.0), 0.0);
                let mut c = Controls { armed: true, throttle, ..Controls::default() };
                let mut worst = 0.0f32;
                run(&mut sim, 1.0, &c, |_, _| {});
                c.roll = 0.4;
                run(&mut sim, 0.3, &c, |_, _| {});
                c.roll = 0.0;
                run(&mut sim, 1.5, &c, |_, _| {});
                run(&mut sim, 3.0, &c, |s, _| worst = worst.max(s.state.angular_velocity.length().to_degrees()));
                println!("{airframe:?} at {throttle:.2}: {worst:.1} deg/s");
                // What is left is the sensors' noise: 0.8 deg/s at the most.
                assert!(worst < 2.0, "{airframe:?} at throttle {throttle}: {worst} deg/s");
            }
        }
    }

    /// A full stick held for half a second and let go: how far the rate
    /// overshoots what was asked (as a fraction of it), and how far the
    /// craft swings back after it has stopped, degrees.
    fn step_and_stop(airframe: Airframe, throttle: f32, pitch: bool) -> (f32, f32) {
        let p = airframe.params();
        let (mut sim, mut c) = in_the_air(airframe, throttle);
        let axis = if pitch { 0 } else { 2 };
        (c.roll, c.pitch) = if pitch { (0.0, 1.0) } else { (1.0, 0.0) };
        let asked = p.max_rate.to_radians();
        let mut peak = 0.0f32;
        run(&mut sim, 0.5, &c, |s, _| peak = peak.max(-s.state.angular_velocity[axis]));
        (c.roll, c.pitch) = (0.0, 0.0);
        let (mut stopped, mut back, mut furthest) = (false, 0.0f32, 0.0f32);
        run(&mut sim, 1.0, &c, |s, _| {
            let rate = -s.state.angular_velocity[axis];
            stopped |= rate <= 0.0;
            if stopped {
                back -= rate * Sim::DT;
                furthest = furthest.max(back);
            }
        });
        (peak / asked - 1.0, furthest.to_degrees())
    }

    /// A flip stops where the stick is let go. (The integral, adding up
    /// through the flip what the craft was behind by, swung the racer back
    /// by 12 degrees, the Air75 and the 3" by 20 and the Kayoumini by 22,
    /// and they overshot the rate asked for by 8 to 18 %.)
    #[test]
    fn a_flip_stops_where_the_stick_is_let_go() {
        for airframe in multirotors() {
            let p = airframe.params();
            for pitch in [false, true] {
                let (over, back) = step_and_stop(airframe, p.hover_throttle(), pitch);
                println!("{:10} {}: overshoots by {:4.1} %, swings back {back:.1} degrees", airframe.key(), if pitch { "pitch" } else { "roll " }, 100.0 * over);
                // The Kayoumini's slow motors leave it the most: 4.6 degrees.
                let most = if airframe == Airframe::Kayoumini { 6.0 } else { 4.5 };
                assert!(over < 0.08 && back < most, "{airframe:?}: overshoots by {over}, swings back {back} degrees");
            }
        }
    }

    /// With the throttle shut too, where the rotors that give way are
    /// already at the idle and only the others can do the turning. (The
    /// racer overshot by 15 %, the whoop by 20, the others by 31.)
    #[test]
    fn a_roll_with_the_throttle_shut_does_not_overshoot_much() {
        for airframe in [Airframe::Racer, Airframe::Whoop, Airframe::Air75, Airframe::Kayoumini, Airframe::Three] {
            let (over, back) = step_and_stop(airframe, 0.0, false);
            println!("{:10}: overshoots by {:4.1} %, swings back {back:.1} degrees", airframe.key(), 100.0 * over);
            assert!(over < 0.2, "{airframe:?}: overshoots by {over}");
        }
    }

    /// The big craft too, in roll and in pitch. (Their rotors take 120 to
    /// 150 ms to bring them up to the rate from the idle; the integral, let
    /// in after the racer's 100, carried the heavy quad 11 and 13 % past it,
    /// the X8 14 and 9, the X12 12 and 19 and the hexa 5 and 4.)
    #[test]
    fn the_big_craft_do_not_overshoot_a_turn_with_the_throttle_shut() {
        for airframe in [Airframe::Heavy, Airframe::Hexa, Airframe::X8, Airframe::X12] {
            for pitch in [false, true] {
                let (over, back) = step_and_stop(airframe, 0.0, pitch);
                println!("{:10} {}: overshoots by {:4.1} %, swings back {back:.1} degrees", airframe.key(), if pitch { "pitch" } else { "roll " }, 100.0 * over);
                assert!(over < 0.06 && back < 4.0, "{airframe:?}: overshoots by {over}, swings back {back} degrees");
            }
        }
    }

    /// Each hovers where its throttle stick is said to, which is where the
    /// motors' signal is the hover's, and with the stick at the bottom the
    /// idle holds up little of it.
    #[test]
    fn every_multirotor_hovers_at_its_hover_throttle_and_falls_at_the_idle() {
        for airframe in multirotors() {
            let p = airframe.params();
            let hover = p.hover_throttle();
            assert!((p.idle + (1.0 - p.idle) * hover - p.hover_signal()).abs() < 1e-5, "{airframe:?}");
            assert_eq!(p.throttle_for_thrust(0.0), 0.0);
            let idling: f32 = p.motors.iter().map(|m| m.efficiency * p.static_thrust(p.idle)).sum();
            let held = idling / (p.mass * p.gravity);
            let (mut sim, c) = in_the_air(airframe, hover);
            run(&mut sim, 2.0, &c, |_, _| {});
            let climb = sim.state.velocity.y;
            println!("{:10} hovers at {:4.1} % of the stick (climbing {climb:5.2} m/s there); the idle holds up {:4.1} % of its weight", airframe.key(), 100.0 * hover, 100.0 * held);
            // The hover's signal is worked out for a pack that does not
            // sag: on one that does they sink a little, the whoop the most
            // at 0.85 m/s.
            assert!((-1.2..0.3).contains(&climb), "{airframe:?}: climbing {climb} m/s at the hover throttle");
            // The Kayoumini, with the most thrust for its weight, 10 %.
            assert!(held < 0.12, "{airframe:?}: the idle holds up {held} of its weight");
        }
        // A strong 5" hovers about a sixth of the way up, as on Betaflight.
        let racer = Airframe::Racer.params().hover_throttle();
        assert!((0.15..0.25).contains(&racer), "{racer}");
    }

    fn tilt(sim: &Sim) -> f32 {
        (sim.state.rotation * Vec3::Y).y.clamp(-1.0, 1.0).acos().to_degrees()
    }

    /// Bank to the right and nose down, as the levelling counts them, degrees.
    fn bank_and_nose(sim: &Sim) -> (f32, f32) {
        let up = sim.state.rotation.inverse() * Vec3::Y;
        ((-up.x).atan2(up.y).to_degrees(), up.z.atan2(up.y).to_degrees())
    }

    /// Angle mode rights a craft from any attitude and goes to the bank the
    /// stick asks without passing it.
    #[test]
    fn angle_mode_levels_from_any_attitude_and_holds_the_bank_asked() {
        use glam::Quat;
        for airframe in multirotors() {
            let p = airframe.params();
            let key = airframe.key();
            for (name, attitude) in [
                ("on its back", Quat::from_rotation_z(std::f32::consts::PI)),
                ("nose up", Quat::from_rotation_x(std::f32::consts::FRAC_PI_2)),
                ("on its side", Quat::from_rotation_z(-std::f32::consts::FRAC_PI_2)),
                ("rolled 135 degrees, pitched 20", Quat::from_rotation_z(-135f32.to_radians()) * Quat::from_rotation_x(20f32.to_radians())),
            ] {
                let (mut sim, c) = in_the_air(airframe, p.hover_throttle());
                sim.mode = FlightMode::Angle;
                sim.state.rotation = attitude;
                run(&mut sim, 2.0, &c, |_, _| {});
                assert!(tilt(&sim) < 3.0, "{key} {name}: tilted {} degrees after 2 s", tilt(&sim));
            }
            let (mut sim, mut c) = in_the_air(airframe, p.hover_throttle());
            sim.mode = FlightMode::Angle;
            c.roll = 1.0;
            let mut furthest = 0.0f32;
            run(&mut sim, 1.5, &c, |s, _| furthest = furthest.max(bank_and_nose(s).0));
            let (bank, nose) = bank_and_nose(&sim);
            c.roll = 0.0;
            let mut past = 0.0f32;
            run(&mut sim, 1.5, &c, |s, _| past = past.max(-bank_and_nose(s).0));
            println!("{key:10} full stick: bank {bank:.1} (at the most {furthest:.1}), nose down {nose:.1}; let go: {past:.1} past level, {:.1} left", tilt(&sim));
            assert!((bank - 30.0).abs() < 1.0 && furthest < 32.0 && nose.abs() < 1.0, "{key}: bank {bank}, most {furthest}, nose {nose}");
            assert!(past < 2.0 && tilt(&sim) < 1.0, "{key}: {past} degrees past level, {} left", tilt(&sim));
        }
    }

    /// Yawing with the roll stick held over, the bank stays the bank asked.
    /// (Yawed about its own mast the racer settled at 20 degrees of bank
    /// and 14 nose down.)
    #[test]
    fn angle_mode_holds_its_bank_while_yawing() {
        for airframe in multirotors() {
            let p = airframe.params();
            let (mut sim, mut c) = in_the_air(airframe, p.hover_throttle());
            sim.mode = FlightMode::Angle;
            (c.roll, c.yaw) = (1.0, 1.0);
            run(&mut sim, 1.5, &c, |_, _| {});
            let (bank, nose) = bank_and_nose(&sim);
            let turning = -sim.state.angular_velocity.y.to_degrees();
            println!("{:10} bank {bank:.1}, nose down {nose:.1}, yawing {turning:.0} deg/s", airframe.key());
            assert!((bank - 30.0).abs() < 2.0 && nose.abs() < 2.0, "{airframe:?}: bank {bank}, nose down {nose}");
            assert!(turning > 0.2 * p.max_rate, "{airframe:?}: yawing {turning} deg/s");
        }
    }

    /// Horizon mode rolls right over at full stick and levels when the
    /// stick is let go, without swinging past level.
    #[test]
    fn horizon_mode_rolls_at_full_stick_and_levels_when_let_go() {
        for airframe in multirotors() {
            let p = airframe.params();
            let (mut sim, mut c) = in_the_air(airframe, p.hover_throttle());
            sim.mode = FlightMode::Horizon;
            c.roll = 1.0;
            run(&mut sim, 0.4, &c, |_, _| {});
            let rolling = -sim.state.angular_velocity.z.to_degrees();
            c.roll = 0.0;
            // Let go banked to one side, how far it goes over to the other.
            let from = bank_and_nose(&sim).0;
            let mut past = 0.0f32;
            run(&mut sim, 2.0, &c, |s, t| {
                if t > 0.3 {
                    past = past.max(-from.signum() * bank_and_nose(s).0);
                }
            });
            println!("{:10} rolls at {rolling:.0} deg/s; let go at {from:.0}: {past:.1} degrees past level, {:.1} left", airframe.key(), tilt(&sim));
            assert!((rolling / p.max_rate - 1.0).abs() < 0.08, "{airframe:?}: rolling at {rolling} deg/s");
            // The Kayoumini's slow motors again: 4.1 degrees.
            let most = if airframe == Airframe::Kayoumini { 6.0 } else { 3.5 };
            assert!(past < most && tilt(&sim) < 1.0, "{airframe:?}: {past} degrees past level, {} left", tilt(&sim));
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

    /// Cruising in angle mode at two-thirds throttle, 300 m up.
    fn plane_cruising() -> (Sim, Controls) {
        let mut sim = Sim::new(Airframe::Plane.params());
        sim.sensor_noise = SensorNoise::none();
        sim.reset(Vec3::new(0.0, 300.0, 0.0), 0.0);
        sim.state.velocity = Vec3::new(0.0, 0.0, -15.0);
        sim.mode = FlightMode::Angle;
        let c = Controls { armed: true, throttle: 0.65, ..Controls::default() };
        run(&mut sim, 8.0, &c, |_, _| {});
        (sim, c)
    }

    /// Full roll stick in angle mode: the nose stays where the pitch stick
    /// has it all the way round. (Without the pitch rate the turn itself
    /// takes, it hung 5.7 degrees low and the plane lost 21 m in 10 s.)
    #[test]
    fn the_plane_keeps_its_nose_up_round_a_turn_in_angle_mode() {
        for stick in [1.0, -1.0, 0.5] {
            let (mut sim, mut c) = plane_cruising();
            let before = sim.state.position.y;
            c.roll = stick;
            run(&mut sim, 10.0, &c, |_, _| {});
            let lost = before - sim.state.position.y;
            let bank = bank_and_nose(&sim).0;
            let nose = (sim.state.rotation * Vec3::NEG_Z).y.asin().to_degrees();
            println!("roll stick {stick}: bank {bank:.1} degrees, nose {nose:.1} above the horizon, {lost:.1} m lost in 10 s, {:.1} m/s", sim.state.velocity.length());
            assert!((bank - stick * crate::fc::PLANE_LEVEL_BANK).abs() < 3.0, "bank {bank}");
            assert!(nose.abs() < 2.5, "nose {nose} degrees above the horizon");
            assert!(lost < 12.0, "lost {lost} m");
        }
    }

    /// Disarmed in the air the motor stops and the plane is still flown:
    /// it is a glider then, not a stone.
    #[test]
    fn a_plane_disarmed_in_the_air_still_answers_the_sticks() {
        let (mut sim, mut c) = plane_cruising();
        sim.mode = FlightMode::Acro;
        c.armed = false;
        c.roll = 1.0;
        run(&mut sim, 1.0, &c, |s, _| assert_eq!(s.motor_commands[0], 0.0));
        let rolling = -sim.state.angular_velocity.z.to_degrees();
        println!("disarmed, full roll stick: {rolling:.0} deg/s, aileron {:.2}", sim.surface_commands[crate::AILERON]);
        assert!(rolling > 120.0 && sim.surface_commands[crate::AILERON] > 0.3, "{rolling} deg/s");
        // On the ground it is off altogether.
        let mut sim = plane_on_the_runway();
        run(&mut sim, 0.5, &c, |_, _| {});
        assert_eq!(sim.surface_commands, [0.0; crate::MAX_SURFACES]);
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

    fn planes() -> impl Iterator<Item = Airframe> {
        Airframe::ALL.into_iter().filter(|a| a.layout() == Layout::Plane)
    }

    /// Area of the wing, m²: the panels that lift, less the tailplane.
    fn wing_area(p: &DroneParams) -> f32 {
        p.panels.iter().filter(|w| w.normal.y > 0.7 && w.position.z < 0.4).map(|w| w.area).sum()
    }

    /// A plane in the air at `speed`, level, 400 m up, in acro, its sensors
    /// ideal and the pack never sagging less than a real one does.
    fn plane_flying(airframe: Airframe, speed: f32) -> (Sim, Controls) {
        let mut sim = Sim::new(airframe.params());
        sim.sensor_noise = SensorNoise::none();
        sim.reset(Vec3::new(0.0, 400.0, 0.0), 0.0);
        sim.state.velocity = Vec3::new(0.0, 0.0, -speed);
        // (A glider's throttle stick is its airbrakes: at the top, in.)
        let throttle = if sim.params.is_glider() { 1.0 } else { 0.0 };
        (sim, Controls { armed: true, throttle, ..Controls::default() })
    }

    /// The nose above the horizon, rad.
    fn nose_up(sim: &Sim) -> f32 {
        (sim.state.rotation * Vec3::NEG_Z).y.clamp(-1.0, 1.0).asin()
    }

    /// A pilot flying in acro: the sticks that bring the nose to `nose` rad
    /// above the horizon and the wings to `bank` rad.
    fn steer(sim: &Sim, c: &mut Controls, nose: f32, bank: f32) {
        let rate = sim.params.max_rate.to_radians();
        let banked = bank_and_nose(sim).0.to_radians();
        c.roll = (3.0 * (bank - banked) / rate).clamp(-1.0, 1.0);
        c.pitch = -(3.0 * (nose - nose_up(sim)) / (sim.params.plane.pitch_share * rate)).clamp(-1.0, 1.0);
    }

    /// Flown for `seconds` with the nose where `nose` puts it each step
    /// (given the sim and the time), wings level.
    fn fly(sim: &mut Sim, c: &mut Controls, seconds: f32, mut nose: impl FnMut(&Sim, f32) -> f32, mut each: impl FnMut(&Sim, f32)) {
        for step in 0..(seconds * Sim::RATE_HZ) as u32 {
            let t = step as f32 * Sim::DT;
            let wanted = nose(sim, t);
            steer(sim, c, wanted, 0.0);
            sim.step(c);
            each(sim, t);
        }
    }

    /// Gliding with the nose held at `nose` rad: the speed and the sink it
    /// settles at, m/s.
    fn glide(airframe: Airframe, nose: f32, brakes: f32) -> (f32, f32) {
        let (mut sim, mut c) = plane_flying(airframe, 12.0);
        if sim.params.is_glider() {
            c.throttle = 1.0 - brakes;
        }
        fly(&mut sim, &mut c, 25.0, |_, _| nose, |_, _| {});
        let (mut speed, mut sink, mut n) = (0.0, 0.0, 0.0);
        fly(&mut sim, &mut c, 8.0, |_, _| nose, |s, _| {
            speed += s.state.velocity.length();
            sink -= s.state.velocity.y;
            n += 1.0;
        });
        (speed / n, sink / n)
    }

    /// The glide across the attitudes it can be held at: (speed, sink) from
    /// the steepest to the slowest that still flies.
    fn polar(airframe: Airframe, brakes: f32) -> Vec<(f32, f32)> {
        (-14..=10).map(|d| glide(airframe, (d as f32).to_radians(), brakes)).collect()
    }

    /// What a plane was measured to do.
    #[derive(Debug)]
    struct Measured {
        /// The most lift coefficient the whole plane made with the nose
        /// brought up slowly, the motor off, and the speed that stalls it
        /// at in level flight, m/s.
        most_lift: f32,
        stall: f32,
        /// The most it banked, degrees, and the height it lost, m, from
        /// the stall to flying level again with the stick let go.
        stall_bank: f32,
        stall_lost: f32,
        /// Best glide: its ratio and speed; least sink and its speed.
        glide: (f32, f32),
        sink: (f32, f32),
    }

    fn measure(airframe: Airframe) -> Measured {
        let p = airframe.params();
        let area = wing_area(&p);
        // The stall: gliding, then the nose brought up a degree and a half
        // a second until the plane no longer holds it up.
        let (mut sim, mut c) = plane_flying(airframe, 13.0);
        fly(&mut sim, &mut c, 6.0, |_, _| -0.08, |_, _| {});
        let mut most_lift = 0.0f32;
        let mut stall_bank = 0.0f32;
        fly(&mut sim, &mut c, 16.0, |_, t| -0.08 + 0.026 * t, |s, _| {
            let v = s.state.rotation.inverse() * s.state.velocity;
            let q = 0.5 * p.air_density * v.length_squared();
            // Lift: what holds it up, square to the way it goes.
            let lift = p.mass * (s.state.accel_body - v.normalize() * s.state.accel_body.dot(v.normalize())).length();
            most_lift = most_lift.max(lift / (q * area));
            stall_bank = stall_bank.max(bank_and_nose(s).0.abs());
        });
        let height = sim.state.position.y;
        // Stick let go, nose to the glide again: it flies.
        let mut lowest = height;
        fly(&mut sim, &mut c, 6.0, |_, _| -0.08, |s, _| {
            lowest = lowest.min(s.state.position.y);
            stall_bank = stall_bank.max(bank_and_nose(s).0.abs());
        });
        let stall = (2.0 * p.mass * p.gravity / (p.air_density * area * most_lift)).sqrt();
        let polar = polar(airframe, 0.0);
        let flying = polar.iter().filter(|(v, _)| *v > 0.97 * stall);
        let glide = flying.clone().map(|&(v, s)| (v / s, v)).fold((0.0, 0.0), |a, b| if b.0 > a.0 { b } else { a });
        let sink = flying.map(|&(v, s)| (s, v)).fold((f32::MAX, 0.0), |a, b| if b.0 < a.0 { b } else { a });
        Measured { most_lift, stall, stall_bank, stall_lost: height - lowest, glide, sink }
    }

    /// Level flight at a throttle: the speed it settles at, m/s.
    fn level_speed(airframe: Airframe, throttle: f32) -> f32 {
        let (mut sim, mut c) = plane_flying(airframe, 16.0);
        c.throttle = throttle;
        let hold = |s: &Sim, _: f32| (0.03 * (400.0 - s.state.position.y) - 0.06 * s.state.velocity.y).clamp(-0.3, 0.35);
        fly(&mut sim, &mut c, 40.0, hold, |_, _| {});
        sim.state.velocity.length()
    }

    /// Flat out, held at `speed` by the nose: how fast it climbs, m/s.
    fn climb_at(airframe: Airframe, speed: f32) -> f32 {
        let (mut sim, mut c) = plane_flying(airframe, speed);
        c.throttle = 1.0;
        let mut held = 0.0f32;
        let mut hold = |s: &Sim, _: f32| {
            let fast = s.state.velocity.length() - speed;
            held = (held + 0.02 * fast * Sim::DT).clamp(-0.5, 1.2);
            (held + 0.06 * fast).clamp(-0.5, 1.3)
        };
        fly(&mut sim, &mut c, 14.0, &mut hold, |_, _| {});
        let from = sim.state.position.y;
        fly(&mut sim, &mut c, 6.0, &mut hold, |_, _| {});
        (sim.state.position.y - from) / 6.0
    }

    /// A stick held right over for a second in acro at its reference
    /// speed, then let go: the rate it reaches as a share of the rate
    /// asked, the time to nine tenths of that, s, how far it overshoots (a
    /// share), and how much of the rate is left 0.4 s after letting go.
    fn step_response(airframe: Airframe, pitch: bool) -> (f32, f32, f32, f32) {
        let p = airframe.params();
        let speed = p.plane.reference_speed;
        let (mut sim, mut c) = plane_flying(airframe, speed);
        // Settled level at that speed first, then the stick.
        c.throttle = if p.is_glider() { 1.0 } else { 0.5 };
        fly(&mut sim, &mut c, 3.0, |_, _| 0.0, |_, _| {});
        // (A third of the pitch stick: the wing cannot hold more of a pull.)
        let asked = p.max_rate.to_radians() * if pitch { 0.3 * p.plane.pitch_share } else { 1.0 };
        (c.roll, c.pitch) = if pitch { (0.0, -0.3) } else { (1.0, 0.0) };
        let held = if pitch { 0.5 } else { 1.0 };
        let rate = |s: &Sim| if pitch { s.state.angular_velocity.x } else { -s.state.angular_velocity.z };
        let (mut peak, mut risen) = (0.0f32, None);
        let mut late = Vec::new();
        run(&mut sim, held, &c, |s, t| {
            peak = peak.max(rate(s));
            if risen.is_none() && rate(s) > 0.9 * asked {
                risen = Some(t);
            }
            if t > 0.6 * held {
                late.push(rate(s));
            }
        });
        let reached = late.iter().sum::<f32>() / late.len() as f32;
        (c.roll, c.pitch) = (0.0, 0.0);
        run(&mut sim, 0.4, &c, |_, _| {});
        (reached / asked, risen.unwrap_or(f32::NAN), peak / asked - 1.0, rate(&sim) / asked)
    }

    /// Standing on level ground, settled on whatever it stands on.
    fn on_the_ground(airframe: Airframe) -> (Sim, Controls) {
        let p = airframe.params();
        let mut sim = Sim::new(p.clone());
        sim.sensor_noise = SensorNoise::none();
        sim.reset(Vec3::new(0.0, p.stance(), 0.0), 0.0);
        let c = Controls { armed: true, throttle: if p.is_glider() { 1.0 } else { 0.0 }, ..Controls::default() };
        run(&mut sim, 2.0, &c, |_, _| {});
        (sim, c)
    }

    /// A landing: gliding in from `height` m at 1.3 times the stall, the
    /// nose raised just above the ground, then left to itself. Says the
    /// speed it touched at, how fast it was sinking, how far it went from
    /// there to where it stopped, how long that took, and the least "up"
    /// of its own that pointed up on the way (1 is level).
    fn land(airframe: Airframe, stall: f32) -> (f32, f32, f32, f32, f32) {
        let p = airframe.params();
        let mut sim = Sim::new(p.clone());
        sim.sensor_noise = SensorNoise::none();
        sim.reset(Vec3::new(0.0, 6.0 + p.stance(), 0.0), 0.0);
        sim.state.velocity = Vec3::new(0.0, -1.0, -1.3 * stall);
        let mut c = Controls { armed: true, throttle: if p.is_glider() { 0.5 } else { 0.0 }, ..Controls::default() };
        let mut touched: Option<(f32, f32, Vec3, f32)> = None;
        let mut least_up = 1.0f32;
        for step in 0..120_000 {
            let t = step as f32 * Sim::DT;
            let height = sim.state.position.y - p.stance();
            if touched.is_none() {
                // Held at the approach speed by the nose, and the nose
                // brought up over the last metre.
                let approach = (-0.07 + 0.05 * (sim.state.velocity.length() - 1.3 * stall)).clamp(-0.2, 0.05);
                let flare = 0.06 * (1.0 - (height / 1.0).clamp(0.0, 1.0));
                steer(&sim, &mut c, approach.max(-0.2) * (height / 1.0).clamp(0.0, 1.0) + flare, 0.0);
            } else {
                // Down: the stick let go, the brakes out.
                (c.roll, c.pitch, c.throttle) = (0.0, 0.0, 0.0);
            }
            let sinking = -sim.state.velocity.y;
            sim.step(&c);
            if sim.on_ground && touched.is_none() {
                touched = Some((sim.state.velocity.length(), sinking, sim.state.position, t));
            }
            if let Some((_, _, _, at)) = touched {
                least_up = least_up.min((sim.state.rotation * Vec3::Y).y);
                if sim.state.velocity.length() < 0.05 && t - at > 1.0 {
                    break;
                }
            }
        }
        let (speed, sinking, at, when) = touched.expect("never came down");
        assert!(sim.state.velocity.length() < 0.05, "{airframe:?} still moving at {} m/s", sim.state.velocity.length());
        (speed, sinking, sim.state.position.distance(at), sim.time as f32 - when, least_up)
    }

    /// Prints how each plane leaves the ground and comes back to it.
    #[test]
    #[ignore]
    fn how_every_plane_leaves_the_ground_and_lands() {
        for airframe in planes() {
            let p = airframe.params();
            let key = airframe.key();
            let (mut sim, mut c) = on_the_ground(airframe);
            let up = sim.state.rotation * Vec3::Y;
            println!("== {key}: stands with up {up}, nose {:.1} degrees up, moving {:.3} m/s", nose_up(&sim).to_degrees(), sim.state.velocity.length());
            sim.launch();
            let mut released = None;
            for step in 0..20_000 {
                steer(&sim, &mut c, if p.is_glider() { -0.06 } else { 0.2 }, 0.0);
                if !p.is_glider() {
                    c.throttle = 1.0;
                }
                sim.step(&c);
                if released.is_none() && sim.state.position.y > 1.0 && sim.state.angular_velocity.length() > 0.0 && step > 400 && (step as f32 * Sim::DT) > p.launch.seconds + p.launch.line {
                    released = Some((sim.state.position.y, sim.state.velocity.length(), nose_up(&sim).to_degrees()));
                }
            }
            println!("   launched: let go {released:?}; 20 s on {:.0} m up at {:.1} m/s", sim.state.position.y, sim.state.velocity.length());
            let m = measure(airframe);
            let (speed, sinking, roll, seconds, least) = land(airframe, m.stall);
            println!("   lands at {speed:.1} m/s sinking {sinking:.2}, stops after {roll:.1} m and {seconds:.1} s, least up {least:.3}");
        }
    }

    /// What each plane's numbers say it does, worked out in the comment on
    /// it: the speed it stalls at, m/s; its best glide and the speed of
    /// that; and the throttle it cruises at (a glider's: brakes in).
    fn by_its_numbers(airframe: Airframe) -> (f32, (f32, f32), f32) {
        match airframe {
            // (The trainer's, from its panels the same way: lift 1.18,
            // drag at no lift 0.034, aspect ratio 6.8.)
            Airframe::Plane => (8.6, (11.3, 10.7), 0.65),
            Airframe::Wing => (9.0, (10.6, 10.5), 0.5),
            Airframe::Glider => (7.9, (18.7, 8.7), 1.0),
            Airframe::Tug => (9.2, (10.4, 11.8), 0.65),
            Airframe::Aerobat => (7.8, (8.6, 10.7), 0.65),
            _ => unreachable!(),
        }
    }

    fn new_planes() -> impl Iterator<Item = Airframe> {
        planes().filter(|&a| a != Airframe::Plane)
    }

    /// Every plane stalls at about the speed its wing's area and lift say,
    /// straight ahead and without dropping a wing, flies again when the
    /// stick is let go, and glides at about the ratio and the speed its
    /// drag says.
    #[test]
    fn every_plane_stalls_and_glides_as_its_numbers_say() {
        for airframe in planes() {
            let (stall, (ratio, speed), _) = by_its_numbers(airframe);
            let m = measure(airframe);
            println!(
                "{:8} stalls at {:.1} m/s (lift {:.2}; by its numbers {stall:.1}), banking {:.1} degrees at the most and {:.0} m lower before it flies again; best glide {:.1} to 1 at {:.1} m/s (by its numbers {ratio:.1} at {speed:.1}); least sink {:.2} m/s at {:.1} m/s",
                airframe.key(), m.stall, m.most_lift, m.stall_bank, m.stall_lost, m.glide.0, m.glide.1, m.sink.0, m.sink.1
            );
            assert!((m.stall / stall - 1.0).abs() < 0.07, "{airframe:?} stalls at {} m/s, not {stall}", m.stall);
            assert!(m.stall_bank < 15.0 && m.stall_lost < 30.0, "{airframe:?}: {m:?}");
            assert!((m.glide.0 / ratio - 1.0).abs() < 0.08 && (m.glide.1 / speed - 1.0).abs() < 0.08, "{airframe:?} glides {:?}, not {ratio} at {speed}", m.glide);
        }
        // The glider: 16 to 1 and better at 11 m/s, and sinking less than
        // half a metre a second at its slowest.
        let (speed, sink) = glide(Airframe::Glider, -4.0f32.to_radians(), 0.0);
        let least = measure(Airframe::Glider).sink;
        println!("the glider at {speed:.1} m/s: {:.1} to 1; least sink {:.2} m/s", speed / sink, least.0);
        assert!((10.5..12.0).contains(&speed) && (15.0..20.0).contains(&(speed / sink)), "{speed} m/s, sinking {sink}");
        assert!((0.40..0.50).contains(&least.0), "least sink {least:?}");
    }

    /// A full roll stick and a third of the pitch stick, held and let go:
    /// each plane turns at the rate asked, soon, without passing it by
    /// much, and stops.
    #[test]
    fn every_plane_turns_at_the_rate_its_sticks_ask() {
        for airframe in planes() {
            let (reached, risen, over, left) = step_response(airframe, false);
            println!("{:8} roll: {:.0} deg/s asked, reaches {:.0} %, nine tenths in {risen:.2} s, overshoots {:.0} %, {:.0} % left 0.4 s after", airframe.key(), airframe.params().max_rate, 100.0 * reached, 100.0 * over, 100.0 * left);
            // (The trainer passes its rate by 18 %, as it always has.)
            assert!((reached - 1.0).abs() < 0.08 && risen < 0.2 && over < 0.2 && left.abs() < 0.1, "{airframe:?} roll: {reached} {risen} {over} {left}");
            let (reached, risen, over, left) = step_response(airframe, true);
            println!("{:8} pitch: reaches {:.0} %, nine tenths in {risen:.2} s, overshoots {:.0} %, {:.0} % left 0.4 s after", "", 100.0 * reached, 100.0 * over, 100.0 * left);
            // In pitch the wing's lift takes time to build: four fifths
            // of the rate and better within the half second.
            assert!((0.8..1.1).contains(&reached) && over < 0.2 && left.abs() < 0.1, "{airframe:?} pitch: {reached} {risen} {over} {left}");
        }
    }

    /// Cruising in angle mode, 300 m up, the sticks centred.
    fn cruising(airframe: Airframe) -> (Sim, Controls) {
        let p = airframe.params();
        let (mut sim, mut c) = plane_flying(airframe, p.plane.reference_speed);
        sim.mode = FlightMode::Angle;
        c.throttle = by_its_numbers(airframe).2;
        run(&mut sim, 10.0, &c, |_, _| {});
        (sim, c)
    }

    /// Left to itself in acro at its cruise, each plane flies on as it was:
    /// no wobble, no slow roll or dive.
    #[test]
    fn every_plane_flies_on_hands_off_without_wobbling() {
        for airframe in planes() {
            let (mut sim, c) = cruising(airframe);
            sim.mode = FlightMode::Acro;
            let (mut worst, mut tilted) = (0.0f32, 0.0f32);
            let before = sim.state.position.y;
            run(&mut sim, 10.0, &c, |s, _| {
                worst = worst.max(s.state.angular_velocity.length().to_degrees());
                tilted = tilted.max(tilt(s));
            });
            let climb = (sim.state.position.y - before) / 10.0;
            println!("{:8} hands off for 10 s: {:.1} m/s, climbing {climb:.2} m/s, turning {worst:.2} deg/s at the most, tilted {tilted:.1} degrees at the most", airframe.key(), sim.state.velocity.length());
            assert!(worst < 2.0 && tilted < 8.0, "{airframe:?}: {worst} deg/s, tilted {tilted}");
            assert!(climb.abs() < 1.5, "{airframe:?} climbing {climb} m/s");
        }
    }

    /// The roll stick held over in angle mode: each of the new planes holds
    /// the bank asked and its nose where the pitch stick has it all the way
    /// round, as the trainer does. Those with a motor lose no height to
    /// speak of; the glider goes on gliding.
    #[test]
    fn every_new_plane_holds_its_bank_and_its_nose_round_a_turn_in_angle_mode() {
        for airframe in new_planes() {
            let p = airframe.params();
            for stick in [1.0, -1.0, 0.5] {
                let (mut sim, mut c) = cruising(airframe);
                let before = sim.state.position.y;
                c.roll = stick;
                let mut furthest = 0.0f32;
                run(&mut sim, 10.0, &c, |s, _| furthest = furthest.max(bank_and_nose(s).0 * stick.signum()));
                let lost = before - sim.state.position.y;
                let bank = bank_and_nose(&sim).0;
                let nose = nose_up(&sim).to_degrees();
                let turned = sim.state.angular_velocity.length().to_degrees();
                println!("{:8} roll stick {stick}: bank {bank:.1} degrees ({furthest:.1} at the most), nose {nose:.1} above the horizon, {lost:.1} m lost in 10 s, {:.1} m/s, turning {turned:.0} deg/s", airframe.key(), sim.state.velocity.length());
                let asked = stick * crate::fc::PLANE_LEVEL_BANK;
                assert!((bank - asked).abs() < 3.0 && furthest < asked.abs() + 5.0, "{airframe:?}: bank {bank}, {furthest} at the most");
                assert!((nose - p.plane.level_nose.to_degrees()).abs() < 2.5, "{airframe:?}: nose {nose} degrees above the horizon");
                if p.is_glider() {
                    assert!((5.0..30.0).contains(&lost), "{airframe:?}: lost {lost} m");
                } else {
                    assert!(lost.abs() < 12.0, "{airframe:?}: lost {lost} m");
                }
            }
            // Let go, it comes back level.
            let (mut sim, mut c) = cruising(airframe);
            c.roll = 1.0;
            run(&mut sim, 4.0, &c, |_, _| {});
            c.roll = 0.0;
            run(&mut sim, 4.0, &c, |_, _| {});
            assert!(tilt(&sim) < 5.0, "{airframe:?}: {} degrees from level", tilt(&sim));
        }
    }

    /// Every plane levels itself in angle mode and in horizon mode: rolled
    /// to 60 degrees of bank by hand in acro and the sticks let go, each has
    /// its wings level within a few seconds, without losing much height
    /// (the glider sinks as it glides), and flies on level. In horizon mode
    /// full stick still rolls it right over, and let go it comes level.
    #[test]
    fn every_plane_levels_itself_from_a_steep_bank_in_angle_and_horizon_mode() {
        for airframe in planes() {
            let p = airframe.params();
            for mode in [FlightMode::Angle, FlightMode::Horizon] {
                for side in [1.0f32, -1.0] {
                    let (mut sim, mut c) = cruising(airframe);
                    // To 60 degrees of bank by hand, the nose held where
                    // it was.
                    sim.mode = FlightMode::Acro;
                    let nose = nose_up(&sim);
                    for _ in 0..2500 {
                        // (The hand stops a few degrees short of what it
                        // asks, the plane wanting out of the bank.)
                        steer(&sim, &mut c, nose, side * 65.0f32.to_radians());
                        sim.step(&c);
                    }
                    let banked = bank_and_nose(&sim).0;
                    assert!((banked - side * 60.0).abs() < 3.0, "{airframe:?}: banked {banked} degrees by hand");
                    let from = sim.state.position.y;
                    sim.mode = mode;
                    (c.roll, c.pitch) = (0.0, 0.0);
                    let (mut level_at, mut lowest) = (None, from);
                    run(&mut sim, 6.0, &c, |s, t| {
                        if level_at.is_none() && bank_and_nose(s).0.abs() < 5.0 {
                            level_at = Some(t);
                        }
                        lowest = lowest.min(s.state.position.y);
                    });
                    let lost = from - lowest;
                    let (bank, nose) = (bank_and_nose(&sim).0, nose_up(&sim).to_degrees());
                    println!("{:8} {mode:?} from {banked:5.1} degrees: level after {:.1?} s, {lost:.1} m lost at the most; 6 s on banked {bank:.1}, nose {nose:.1} degrees up, {:.1} m/s", airframe.key(), level_at, sim.state.velocity.length());
                    assert!(level_at.is_some_and(|t| t < 3.0), "{airframe:?} in {mode:?}: level after {level_at:?} s");
                    assert!(bank.abs() < 3.0 && (nose - p.plane.level_nose.to_degrees()).abs() < 4.0, "{airframe:?} in {mode:?}: banked {bank}, nose {nose}");
                    assert!(lost < if p.is_glider() { 12.0 } else { 6.0 }, "{airframe:?} in {mode:?}: lost {lost} m");
                }
            }
            // Horizon mode, the roll stick right over: round it goes, and
            // level again when the stick is let go.
            let (mut sim, mut c) = cruising(airframe);
            sim.mode = FlightMode::Horizon;
            c.roll = 1.0;
            let mut rolled = 0.0f32;
            run(&mut sim, 360.0 / p.max_rate + 0.5, &c, |s, _| rolled -= s.state.angular_velocity.z.to_degrees() * Sim::DT);
            c.roll = 0.0;
            run(&mut sim, 5.0, &c, |_, _| {});
            let bank = bank_and_nose(&sim).0;
            println!("{:8} Horizon, full stick: rolled {rolled:.0} degrees, then banked {bank:.1} degrees", airframe.key());
            // (The glider's long wing is slow to start rolling: 294.)
            assert!(rolled > 270.0 && bank.abs() < 3.0, "{airframe:?}: rolled {rolled} degrees, then banked {bank}");
        }
    }

    /// The flying wing has no tail and needs none: with its elevons at rest
    /// and its motor stopped it settles into a glide of its own, and when it
    /// is pushed off that it comes back. The elevons move together for the
    /// pitch stick and against each other for the roll stick, and stop
    /// where their travel ends.
    #[test]
    fn the_wing_trims_hands_off_and_its_elevons_answer_both_sticks() {
        let p = Airframe::Wing.params();
        assert!(p.has_elevons() && !p.has_surface(RUDDER) && !Airframe::Plane.params().has_elevons());
        let around = crate::dynamics::Surroundings::default();
        // Nobody flying, from too slow and from too fast.
        for start in [12.0, 20.0] {
            let mut s = crate::dynamics::State { position: Vec3::new(0.0, 800.0, 0.0), velocity: Vec3::new(0.0, 0.0, -start), ..Default::default() };
            let mut log = Vec::new();
            for step in 0..60_000 {
                s.integrate(&p, [0.0; crate::MAX_ROTORS], [0.0; 4], &around, 0.001);
                if step % 1000 == 999 {
                    log.push((s.velocity.length(), -s.velocity.y, (s.rotation * Vec3::Y).y));
                }
            }
            let late = &log[40..];
            let mean = |f: fn(&(f32, f32, f32)) -> f32| late.iter().map(f).sum::<f32>() / late.len() as f32;
            let (speed, sink) = (mean(|l| l.0), mean(|l| l.1));
            let swing = late.iter().map(|l| (l.0 - speed).abs()).fold(0.0, f32::max);
            let upright = log.iter().map(|l| l.2).fold(1.0, f32::min);
            println!("the wing left alone from {start} m/s: {speed:.1} m/s (+-{swing:.1}), sinking {sink:.2} m/s, {:.1} to 1", speed / sink);
            assert!(upright > 0.8, "{log:?}");
            assert!((14.0..18.0).contains(&speed) && swing < 1.0, "{speed} m/s, swinging {swing}: {log:?}");
            assert!(speed / sink > 6.5, "glide {}", speed / sink);
        }
        // The elevons: left then right, the two outer pieces of each half.
        let elevons: Vec<&Panel> = p.panels.iter().filter(|w| w.control.is_some()).collect();
        assert_eq!(elevons.len(), 4);
        for elevon in &elevons {
            let left = elevon.position.x < 0.0;
            let at = |aileron: f32, elevator: f32| elevon.control.deflection(&[aileron, elevator, 0.0, 0.0]);
            // Up elevator: both trailing edges up, less lift behind the
            // centre of mass. Roll right: the left one down, the right up.
            assert!(at(0.0, 1.0) < -0.1 && elevon.position.z > 0.0);
            assert!(at(1.0, 0.0) * if left { 1.0 } else { -1.0 } > 0.1);
            // Both at once: no further than the travel.
            assert_eq!(at(if left { -1.0 } else { 1.0 }, 1.0), -elevon.control.throw);
            assert!(elevon.control.throw < 0.14 + 0.14);
        }
        // And in the air: the pitch stick back raises the nose and does not
        // roll it, the roll stick rolls it and does not pitch it.
        let (mut sim, mut c) = cruising(Airframe::Wing);
        sim.mode = FlightMode::Acro;
        c.pitch = -0.4;
        run(&mut sim, 0.3, &c, |_, _| {});
        let w = sim.state.angular_velocity;
        let (left, right) = (elevons[0].control.deflection(&sim.surface_commands), elevons[3].control.deflection(&sim.surface_commands));
        println!("stick back: rates {w}, elevons {left:.3} and {right:.3} rad");
        assert!(w.x > 0.3 && w.z.abs() < 0.03 && left < 0.0 && (left - right).abs() < 0.01, "{w}");
        c.pitch = 0.0;
        run(&mut sim, 1.0, &c, |_, _| {});
        c.roll = 0.5;
        run(&mut sim, 0.3, &c, |_, _| {});
        let w = sim.state.angular_velocity;
        let (left, right) = (elevons[0].control.deflection(&sim.surface_commands), elevons[3].control.deflection(&sim.surface_commands));
        println!("stick right: rates {w}, elevons {left:.3} and {right:.3} rad");
        assert!(w.z < -1.5 && w.x.abs() < 0.1 && left > right, "{w}");
    }

    /// The glider's airbrakes, worked by its throttle stick: right out, the
    /// glide at 11 m/s is about three times as steep.
    #[test]
    fn the_gliders_airbrakes_steepen_its_glide_three_times() {
        // Held at the same speed, brakes in and out.
        let at_11 = |brakes: f32| {
            let (mut sim, mut c) = plane_flying(Airframe::Glider, 11.0);
            c.throttle = 1.0 - brakes;
            let mut held = -0.06f32;
            let mut hold = |s: &Sim, _: f32| {
                let fast = s.state.velocity.length() - 11.0;
                held = (held + 0.03 * fast * Sim::DT).clamp(-0.6, 0.2);
                (held + 0.08 * fast).clamp(-0.6, 0.2)
            };
            fly(&mut sim, &mut c, 25.0, &mut hold, |_, _| {});
            let (mut speed, mut sink, mut n) = (0.0, 0.0, 0.0);
            fly(&mut sim, &mut c, 6.0, &mut hold, |s, _| {
                speed += s.state.velocity.length();
                sink -= s.state.velocity.y;
                n += 1.0;
            });
            assert!((sim.surface_commands[SPOILER] - brakes).abs() < 1e-6);
            (speed / n, sink / n)
        };
        let (clean, half, out) = (at_11(0.0), at_11(0.5), at_11(1.0));
        let ratio = |(speed, sink): (f32, f32)| speed / sink;
        println!("brakes in: {:.1} m/s sinking {:.2} ({:.1} to 1); half out: sinking {:.2} ({:.1} to 1); right out: sinking {:.2} ({:.1} to 1)", clean.0, clean.1, ratio(clean), half.1, ratio(half), out.1, ratio(out));
        for (speed, _) in [clean, half, out] {
            assert!((speed - 11.0).abs() < 0.3, "{speed} m/s");
        }
        // By its numbers 16.9 to 1 and 5.5 to 1.
        let steeper = ratio(clean) / ratio(out);
        assert!((2.6..3.4).contains(&steeper), "{steeper} times as steep");
        assert!(ratio(half) < ratio(clean) && ratio(half) > ratio(out));
        assert!((4.5..6.5).contains(&ratio(out)), "{} to 1 with the brakes out", ratio(out));
    }

    /// The glider is the first airframe with no motor at all: nothing in
    /// the sim wants one of it.
    #[test]
    fn the_glider_has_no_motor_and_nothing_misses_it() {
        let p = Airframe::Glider.params();
        assert!(p.is_glider() && p.rotors() == 0 && p.has_surface(SPOILER));
        assert!(planes().filter(|a| a.params().is_glider()).count() == 1);
        // The sums that are a rotor's give numbers, not NaN.
        assert_eq!(p.hover_signal(), 1.0);
        assert!(p.hover_throttle().is_finite() && p.static_thrust(1.0).is_finite() && p.motor_lag().is_finite());
        assert!(p.authority().is_finite() && p.reach().0 > 0.0);
        // In the air, armed, the stick anywhere: no motor is driven, no
        // rotor turns, and the pack feeds the electronics alone.
        let (mut sim, mut c) = plane_flying(Airframe::Glider, 11.0);
        for throttle in [1.0, 0.3, 0.0] {
            c.throttle = throttle;
            run(&mut sim, 1.0, &c, |s, _| {
                assert_eq!(s.motor_commands, [0.0; crate::MAX_ROTORS]);
                assert_eq!(s.state.rotor_speed, [0.0; crate::MAX_ROTORS]);
            });
            assert!((sim.surface_commands[SPOILER] - (1.0 - throttle)).abs() < 1e-6);
            let watts = sim.state.battery_current * sim.state.battery_voltage;
            assert!((watts / p.electronics_power - 1.0).abs() < 0.01, "{watts} W");
        }
        assert!(sim.state.is_sound() && sim.recoveries == 0);
        // Watching only, the brakes stay in.
        sim.mode = FlightMode::ViewOnly;
        run(&mut sim, 0.1, &c, |_, _| {});
        assert_eq!(sim.surface_commands[SPOILER], 0.0);
        // Disarmed in the air it is flown as before; on the ground all is
        // at rest.
        sim.mode = FlightMode::Acro;
        (c.armed, c.roll, c.throttle) = (false, 1.0, 0.0);
        run(&mut sim, 1.0, &c, |_, _| {});
        assert!(-sim.state.angular_velocity.z.to_degrees() > 40.0 && sim.surface_commands[SPOILER] == 1.0);
        let (mut sim, mut c) = on_the_ground(Airframe::Glider);
        c.armed = false;
        run(&mut sim, 0.5, &c, |_, _| {});
        assert_eq!(sim.surface_commands, [0.0; crate::MAX_SURFACES]);
    }

    /// The glider's launch: along the ground and up a line as a winch pulls
    /// it, let go 60 to 100 m up in a shallow climb at a speed it can fly
    /// away at, with nothing but the stick let go.
    #[test]
    fn the_glider_is_pulled_up_a_line_and_flies_away() {
        for mode in [FlightMode::Angle, FlightMode::Acro] {
            let (mut sim, c) = on_the_ground(Airframe::Glider);
            let p = sim.params.clone();
            sim.mode = mode;
            sim.launch();
            let mut hardest = 0.0f32;
            run(&mut sim, p.launch.seconds + p.launch.line + 0.002, &c, |s, _| hardest = hardest.max(s.state.accel_body.length() / p.gravity));
            let (height, speed, nose) = (sim.state.position.y, sim.state.velocity.length(), nose_up(&sim).to_degrees());
            println!("{mode:?}: let go {height:.0} m up at {speed:.1} m/s, nose {nose:.1} degrees up, {:.0} m out, {hardest:.1} g at the most", -sim.state.position.z);
            assert!((60.0..100.0).contains(&height) && (14.0..20.0).contains(&speed) && (2.0..10.0).contains(&nose));
            assert!(hardest < 4.0);
            // Hands off: over the top and into its glide.
            let (mut highest, mut slowest, mut tilted) = (height, speed, 0.0f32);
            run(&mut sim, 15.0, &c, |s, _| {
                highest = highest.max(s.state.position.y);
                slowest = slowest.min(s.state.velocity.length());
                tilted = tilted.max(tilt(s));
            });
            println!("   then: {highest:.0} m at the top, never slower than {slowest:.1} m/s, 15 s on {:.0} m up at {:.1} m/s", sim.state.position.y, sim.state.velocity.length());
            // (By rates alone nobody lowers the nose for it: it flies on
            // up until it stalls, drops its nose and flies.)
            let most = if mode == FlightMode::Angle { 15.0 } else { 45.0 };
            assert!(highest >= height && tilted < most && sim.state.position.y > height - 15.0, "tilted {tilted}: {:?}", sim.state);
            if mode == FlightMode::Angle {
                // Levelling itself it settles in the glide it flies best at.
                assert!(slowest > 9.0 && (9.5..13.0).contains(&sim.state.velocity.length()), "{slowest} m/s at the slowest");
            }
        }
        // The other planes' catapult is as it was: 12.8 m/s after 0.4 s.
        assert_eq!(Airframe::Plane.params().launch, Launch::default());
        assert_eq!(Launch::default(), Launch { push: 32.0, seconds: 0.4, slope: 0.2, line: 0.0, carried: false });
    }

    /// From the catapult at full throttle with the sticks alone, each plane
    /// with a motor climbs away.
    #[test]
    fn every_new_plane_with_a_motor_flies_away_from_the_catapult() {
        for airframe in new_planes().filter(|a| !a.params().is_glider()) {
            let (mut sim, mut c) = on_the_ground(airframe);
            c.throttle = 1.0;
            sim.launch();
            run(&mut sim, 0.4, &c, |_, _| {});
            let off = (sim.state.position.y, sim.state.velocity.length());
            let mut lowest = f32::MAX;
            run(&mut sim, 6.0, &c, |sim, _| lowest = lowest.min(sim.state.position.y));
            let s = &sim.state;
            println!("{:8} off the catapult {:.1} m up at {:.1} m/s; lowest {lowest:.1} m, after 6 s {:.1} m up at {:.1} m/s", airframe.key(), off.0, off.1, s.position.y, s.velocity.length());
            assert!(lowest > off.0 - 0.2, "{airframe:?} sank to {lowest} m");
            assert!(s.position.y > 8.0 && (s.rotation * Vec3::Y).y > 0.9, "{airframe:?}: {s:?}");
        }
    }

    /// The towplane and the aerobatic plane stand on their wheels, run
    /// straight at full throttle, lift off within a few metres and climb.
    #[test]
    fn the_tug_and_the_aerobat_take_off_from_their_wheels() {
        for (airframe, longest) in [(Airframe::Tug, 25.0), (Airframe::Aerobat, 12.0)] {
            let (stall, _, _) = by_its_numbers(airframe);
            let (mut sim, mut c) = on_the_ground(airframe);
            assert!(sim.on_ground && sim.state.velocity.length() < 0.02 && tilt(&sim) < 10.0, "{airframe:?} not standing: {:?}", sim.state);
            c.throttle = 1.0;
            let mut lift_off = None;
            for step in 0..8000 {
                // The nose up once it is fast enough to fly.
                if sim.state.velocity.length() > 1.2 * stall {
                    steer(&sim, &mut c, 0.25, 0.0);
                } else {
                    (c.roll, c.pitch) = (0.0, 0.0);
                }
                sim.step(&c);
                if lift_off.is_none() && sim.state.position.y > sim.params.stance() + 0.5 {
                    lift_off = Some((step as f32 * Sim::DT, -sim.state.position.z, sim.state.velocity.length()));
                }
            }
            let (t, run_length, speed) = lift_off.expect("never left the ground");
            println!("{:8} lifts off after {t:.1} s and {run_length:.0} m at {speed:.1} m/s; 8 s from the start {:.0} m up at {:.1} m/s, {:.1} m to the side", airframe.key(), sim.state.position.y, sim.state.velocity.length(), sim.state.position.x);
            assert!(run_length < longest, "{airframe:?}: ground run {run_length} m");
            assert!(sim.state.position.x.abs() < 10.0 && sim.state.position.y > 15.0, "{airframe:?}: {}", sim.state.position);
        }
    }

    /// Each of the new planes comes down on what it has under it, stays the
    /// right way up and stops: the wing and the glider slide to a stop on
    /// their bellies within a few lengths, the others roll out on their
    /// wheels as the trainer does.
    #[test]
    fn every_new_plane_lands_and_stops_the_right_way_up() {
        for airframe in new_planes() {
            let p = airframe.params();
            let stall = measure(airframe).stall;
            let (speed, sinking, roll, seconds, least_up) = land(airframe, stall);
            println!("{:8} touches at {speed:.1} m/s ({:.2} of its stall) sinking {sinking:.2} m/s, stops {roll:.0} m on after {seconds:.1} s; never further over than {:.0} degrees", airframe.key(), speed / stall, least_up.clamp(-1.0, 1.0).acos().to_degrees());
            assert!(sinking < 1.5 && speed < 1.5 * stall, "{airframe:?}: touched at {speed} m/s sinking {sinking}");
            // Never on its nose or its back; a wing tip may come down.
            assert!(least_up > 0.94, "{airframe:?} went over: up {least_up}");
            if p.wheels == 0 {
                assert!((3.0..40.0).contains(&roll), "{airframe:?} slid {roll} m");
            } else {
                assert!(roll > 20.0, "{airframe:?} rolled {roll} m");
            }
        }
    }

    /// What the towplane is for: flat out it climbs at 5 m/s and more
    /// between 12 and 16 m/s, where a glider is towed, and its best climb
    /// is there; it has more than four fifths of its weight in thrust; and
    /// by the sums, with the glider's weight and drag on the line, the two
    /// would still climb at 3 m/s and more. (Towed for real, in `tow.rs`,
    /// they climb at 4 m/s.)
    #[test]
    fn the_tug_climbs_best_at_the_speed_a_glider_is_towed_at() {
        let p = Airframe::Tug.params();
        let thrust = p.static_thrust(1.0) / (p.mass * p.gravity);
        let climbs: Vec<(f32, f32)> = [10.5, 12.0, 14.0, 16.0, 19.0, 22.0].into_iter().map(|v| (v, climb_at(Airframe::Tug, v))).collect();
        println!("the tug: static thrust {thrust:.2} of its weight; climbing {climbs:?}; {:.1} m/s level flat out, {:.1} at 0.65", level_speed(Airframe::Tug, 1.0), level_speed(Airframe::Tug, 0.65));
        assert!(thrust > 0.8);
        let best = climbs.iter().fold((0.0, 0.0), |a, &b| if b.1 > a.1 { b } else { a });
        assert!((12.0..=16.0).contains(&best.0), "best climb at {best:?}");
        for &(speed, climb) in &climbs[1..4] {
            assert!(climb > 5.0, "{climb} m/s at {speed} m/s");
        }
        // The glider's stall is well below that, and its tow hook and the
        // tug's are there for the line.
        let glider = Airframe::Glider.params();
        assert!(1.4 * by_its_numbers(Airframe::Glider).0 < best.0);
        assert!(glider.tow_hook.is_some_and(|h| h.z < -0.4) && p.tow_hook.is_some_and(|h| h.z > 0.0 && h.y > 0.0));
        // With the glider's weight and drag on the line it would still
        // climb: what is left over at 14 m/s, for the two together.
        let both = (p.mass + glider.mass) * p.gravity;
        let spare = climbs[2].1 * p.mass * p.gravity / 14.0 - glider.mass * glider.gravity / 16.0;
        println!("   towing the glider at 14 m/s: about {:.1} m/s", spare * 14.0 / both);
        assert!(spare * 14.0 / both > 3.0);
    }

    /// Every plane, and every multirotor strong enough to pull one, has a
    /// place for a tow line.
    #[test]
    fn what_can_tow_or_be_towed_has_a_hook() {
        for airframe in Airframe::ALL {
            let p = airframe.params();
            let wanted = p.is_plane() || matches!(airframe, Airframe::LongRange | Airframe::Heavy | Airframe::Hexa | Airframe::X8 | Airframe::X12);
            assert_eq!(p.tow_hook.is_some(), wanted, "{airframe:?}");
            if let Some(hook) = p.tow_hook {
                // On the centre line, and within the airframe.
                let reach = p.contact_points.iter().map(|c| c.length()).fold(0.0, f32::max);
                assert!(hook.x == 0.0 && hook.length() <= reach + 0.05, "{airframe:?}: {hook}");
            }
        }
    }

    /// The flying wing is the fast one, and the aerobatic plane the one
    /// that turns: twice the trainer's rate of roll, as well on its back as
    /// the right way up, and it hangs on its propeller.
    #[test]
    fn the_wing_is_fast_and_the_aerobat_hangs_on_its_propeller() {
        let fast = level_speed(Airframe::Wing, 1.0);
        let cruise = level_speed(Airframe::Wing, 0.5);
        println!("the wing: {fast:.1} m/s flat out, {cruise:.1} at half throttle, climbing {:.1} m/s at 17 m/s", climb_at(Airframe::Wing, 17.0));
        assert!(fast > 28.0 && (14.0..20.0).contains(&cruise));

        let p = Airframe::Aerobat.params();
        let thrust = p.static_thrust(1.0) / (p.mass * p.gravity);
        assert!(thrust > 1.3 && p.max_rate >= 2.0 * Airframe::Plane.params().max_rate);
        // On its back, the stick forward: it holds its height.
        let (mut sim, mut c) = plane_flying(Airframe::Aerobat, 16.0);
        c.throttle = 0.75;
        fly(&mut sim, &mut c, 3.0, |_, _| 0.05, |_, _| {});
        c.roll = 1.0;
        c.pitch = 0.0;
        run(&mut sim, 0.5, &c, |_, _| {});
        let from = sim.state.position.y;
        let mut held = 0.0f32;
        for _ in 0..8000 {
            // Wings level upside down, the nose held on the horizon.
            // (Upside down the stick forward raises the nose.)
            held = (held + 0.03 * (from - sim.state.position.y).clamp(-3.0, 3.0) * Sim::DT).clamp(-0.3, 0.3);
            let nose = (0.12 + held + 0.04 * (from - sim.state.position.y) - 0.08 * sim.state.velocity.y).clamp(-0.2, 0.5);
            let banked = bank_and_nose(&sim).0;
            let short = (180.0 - banked + 180.0).rem_euclid(360.0) - 180.0;
            c.roll = (4.0 * short.to_radians() / p.max_rate.to_radians()).clamp(-1.0, 1.0);
            c.pitch = (3.0 * (nose - nose_up(&sim)) / (p.plane.pitch_share * p.max_rate.to_radians())).clamp(-1.0, 1.0);
            sim.step(&c);
        }
        let up = sim.state.rotation * Vec3::Y;
        println!("the aerobat on its back for 8 s: up {up}, {:.1} m from where it began, {:.1} m/s", sim.state.position.y - from, sim.state.velocity.length());
        assert!(up.y < -0.95 && (sim.state.position.y - from).abs() < 6.0 && sim.state.velocity.length() > 10.0);

        // Pulled up to the vertical and held there on the throttle.
        let (mut sim, mut c) = plane_flying(Airframe::Aerobat, 14.0);
        c.throttle = 1.0;
        c.pitch = -0.5;
        while nose_up(&sim) < 1.4 {
            sim.step(&c);
        }
        let from = sim.state.position.y;
        let (mut furthest, mut fastest) = (0.0f32, 0.0f32);
        let mut trim = 0.0f32;
        for step in 0..12_000 {
            // A pilot: the nose kept straight up with elevator and rudder,
            // the throttle holding the height.
            let nose = sim.state.rotation * Vec3::NEG_Z;
            let lean = sim.state.rotation.inverse() * Vec3::Y;
            // (How far "up" is from the nose, seen along the body's own up
            // and its own right.)
            let rate = p.max_rate.to_radians();
            c.pitch = -(2.5 * lean.y / (p.plane.pitch_share * rate)).clamp(-1.0, 1.0);
            c.yaw = (1.5 * lean.x).clamp(-1.0, 1.0);
            c.roll = 0.0;
            let sinking = -sim.state.velocity.y;
            trim = (trim + 0.1 * sinking * Sim::DT).clamp(-0.3, 0.3);
            c.throttle = (0.62 + trim + 0.15 * sinking + 0.05 * (from - sim.state.position.y)).clamp(0.0, 1.0);
            sim.step(&c);
            if step > 4000 {
                furthest = furthest.max(nose.y.clamp(-1.0, 1.0).acos().to_degrees());
                fastest = fastest.max(sim.state.velocity.length());
            }
        }
        let rolling = -sim.state.angular_velocity.z.to_degrees();
        println!("the aerobat hanging for 12 s: throttle {:.2}, never further than {furthest:.1} degrees from straight up nor faster than {fastest:.1} m/s after the first 4 s, {:.1} m from where it began, rolling {rolling:.0} deg/s", c.throttle, sim.state.position.y - from);
        assert!(furthest < 20.0 && fastest < 3.0, "{furthest} degrees, {fastest} m/s");
        assert!((0.3..0.95).contains(&c.throttle) && rolling.abs() < 30.0);
    }

    /// Prints what every plane does: for setting up their numbers.
    #[test]
    #[ignore]
    fn what_every_plane_does() {
        for airframe in planes() {
            let p = airframe.params();
            let key = airframe.key();
            let area = wing_area(&p);
            let thrust: f32 = p.motors.iter().map(|_| p.static_thrust(1.0)).sum();
            println!("== {key}: {:.2} kg, wing {area:.3} m2, {:.2} kg/m2, static thrust {thrust:.1} N ({:.2} of its weight)", p.mass, p.mass / area, thrust / (p.mass * p.gravity));
            if std::env::var("POLAR").is_ok() {
                for (v, s) in polar(airframe, 0.0) {
                    println!("   glide {v:5.1} m/s, sinking {s:5.2}: {:4.1} to 1", v / s);
                }
            }
            let m = measure(airframe);
            println!("   {m:?}");
            if !p.is_glider() {
                println!("   level: {:.1} m/s at half throttle, {:.1} at 0.65, {:.1} flat out", level_speed(airframe, 0.5), level_speed(airframe, 0.65), level_speed(airframe, 1.0));
                for v in [1.15, 1.3, 1.5, 1.8, 2.2] {
                    println!("   climb at {:.1} m/s: {:.1} m/s", v * m.stall, climb_at(airframe, v * m.stall));
                }
            } else {
                let (v, s) = glide(airframe, -0.12, 1.0);
                println!("   brakes out: {v:.1} m/s, sinking {s:.2}: {:.1} to 1", v / s);
            }
            // With nobody flying: what half the aileron and a third of
            // the elevator do at the reference speed.
            for (surfaces, axis, name) in [([0.5, 0.0, 0.0, 0.0], 2, "aileron"), ([0.0, 0.3, 0.0, 0.0], 0, "elevator")] {
                let mut st = crate::dynamics::State { position: Vec3::new(0.0, 500.0, 0.0), velocity: Vec3::new(0.0, 0.0, -p.plane.reference_speed), ..Default::default() };
                let around = crate::dynamics::Surroundings::default();
                // Trimmed first, as nearly as a second of it does.
                for _ in 0..300 {
                    st.integrate(&p, [0.0; crate::MAX_ROTORS], [0.0; 4], &around, 0.001);
                }
                let before = st.angular_velocity[axis];
                let mut peak = 0.0f32;
                let mut at = 0.0;
                for step in 0..500 {
                    st.integrate(&p, [0.0; crate::MAX_ROTORS], surfaces, &around, 0.001);
                    let rate = (st.angular_velocity[axis] - before).abs();
                    if rate > peak {
                        (peak, at) = (rate, step as f32 * 0.001);
                    }
                }
                let full = peak / surfaces[if axis == 2 { 0 } else { 1 }];
                println!("   full {name} alone: {:.2} rad/s ({:.0} deg/s), the most after {at:.2} s: 1 / that = {:.3}", full, full.to_degrees(), 1.0 / full);
            }
            for pitch in [false, true] {
                let (reached, risen, over, left) = step_response(airframe, pitch);
                println!("   {} step: reaches {:.0} % of the rate asked, nine tenths in {risen:.2} s, overshoots {:.0} %, {:.0} % left 0.4 s after", if pitch { "pitch" } else { "roll" }, 100.0 * reached, 100.0 * over, 100.0 * left);
            }
        }
    }

    /// The bare airframe with nobody and nothing holding it, level at its
    /// reference speed with its surfaces centred: how fast it is rolling,
    /// deg/s, and how far it has banked, degrees, a second after the
    /// throttle is opened full. Both to the left.
    fn roll_with_the_throttle_opened(airframe: Airframe) -> (f32, f32) {
        let p = airframe.params();
        let mut st = crate::dynamics::State { position: Vec3::new(0.0, 500.0, 0.0), velocity: Vec3::new(0.0, 0.0, -p.plane.reference_speed), ..Default::default() };
        let around = crate::dynamics::Surroundings::default();
        let mut signals = [0.0; crate::MAX_ROTORS];
        signals[0] = 1.0;
        for _ in 0..1000 {
            st.integrate(&p, signals, [0.0; 4], &around, 0.001);
        }
        let up = st.rotation.inverse() * Vec3::Y;
        (st.angular_velocity.z.to_degrees(), up.x.atan2(up.y).to_degrees())
    }

    /// Every plane's propeller turns clockwise seen from the cockpit, the
    /// one that pulls at the nose and the wing's that pushes alike: with the
    /// throttle opened and nobody holding it, the plane rolls to the left,
    /// against its propeller.
    #[test]
    fn every_planes_propeller_rolls_it_to_the_left() {
        for airframe in planes().filter(|a| !a.params().is_glider()) {
            let p = airframe.params();
            assert!(p.motors.len() == 1 && p.motors[0].axis == Vec3::NEG_Z && p.motors[0].reaction == -1.0, "{airframe:?}: {:?}", p.motors);
            let (rate, bank) = roll_with_the_throttle_opened(airframe);
            println!("{:8} a second after full throttle, nobody holding it: rolling {rate:.1} deg/s to the left, banked {bank:.1} degrees to the left", airframe.key());
            assert!(rate > 3.0 && bank > 3.0, "{airframe:?}: rolling {rate} deg/s, banked {bank} degrees to the left");
        }
        // (The glider has no propeller to turn it.)
        assert!(Airframe::Glider.params().motors.is_empty());
    }

    /// Prints what its propeller's turning does to every plane with a
    /// motor: the bare airframe's roll with the throttle opened and nobody
    /// holding it, what the controller lets through of that, and how far to
    /// the side a take-off from the wheels and one from the catapult go.
    /// (To the left is positive for the rolls, to the right for the metres.)
    #[test]
    #[ignore]
    fn how_the_propeller_turns_every_plane() {
        for airframe in planes().filter(|a| !a.params().is_glider()) {
            let p = airframe.params();
            let key = airframe.key();
            let (rate, bank) = roll_with_the_throttle_opened(airframe);
            println!("== {key}: nobody holding it, a second after full throttle at {:.0} m/s: rolling {rate:.1} deg/s, banked {bank:.1} degrees", p.plane.reference_speed);

            // Flown by the controller in acro, the sticks centred.
            let (mut sim, mut c) = plane_flying(airframe, p.plane.reference_speed);
            c.throttle = 1.0;
            let mut most = 0.0f32;
            run(&mut sim, 5.0, &c, |s, _| {
                let rate = s.state.angular_velocity.z.to_degrees();
                if rate.abs() > most.abs() {
                    most = rate;
                }
            });
            println!("   on the controller, hands off: rolling {most:.2} deg/s at the most, banked {:.2} degrees after 5 s", -bank_and_nose(&sim).0);

            if p.wheels > 0 {
                let (stall, _, _) = by_its_numbers(airframe);
                let (mut sim, mut c) = on_the_ground(airframe);
                c.throttle = 1.0;
                let (mut on_the_run, mut lift_off) = (0.0f32, None);
                for _ in 0..8000 {
                    // Nobody steers: the nose up once it is fast enough to fly.
                    c.pitch = if sim.state.velocity.length() > 1.2 * stall { -0.25 } else { 0.0 };
                    sim.step(&c);
                    if sim.on_ground && lift_off.is_none() {
                        if sim.state.position.x.abs() > on_the_run.abs() {
                            on_the_run = sim.state.position.x;
                        }
                    } else if lift_off.is_none() {
                        lift_off = Some((-sim.state.position.z, sim.state.position.x));
                    }
                }
                let (length, beside) = lift_off.expect("never left the ground");
                println!("   from its wheels, nobody steering: {on_the_run:.2} m to the side at the most on a run of {length:.0} m, {beside:.2} m at lift-off; 8 s from the start {:.1} m to the side, banked {:.1} degrees", sim.state.position.x, -bank_and_nose(&sim).0);
            }

            let (mut sim, mut c) = on_the_ground(airframe);
            c.throttle = 1.0;
            sim.launch();
            run(&mut sim, 0.4, &c, |_, _| {});
            let off = sim.state.position.x;
            run(&mut sim, 6.0, &c, |_, _| {});
            println!("   from the catapult: {off:.3} m to the side as it lets go, {:.2} m after 6 s, banked {:.2} degrees, {:.1} m up", sim.state.position.x, -bank_and_nose(&sim).0, sim.state.position.y);
        }
    }

    /// A fingerprint of a flight of the trainer, every bit of every step:
    /// a take-off from its wheels, sticks in acro, a turn in angle mode, a
    /// glide with the motor stopped onto the ground, and the catapult. For
    /// telling whether a change to the flight model or the controller has
    /// changed how the trainer flies at all (run it before and after).
    #[test]
    #[ignore]
    fn the_trainer_flies_bit_for_bit_as_it_did() {
        let mut sim = plane_on_the_runway();
        let mut hash = 0xcbf2_9ce4_8422_2325u64;
        let mut c = Controls { armed: true, ..Controls::default() };
        let mut fly = |sim: &mut Sim, seconds: f32, c: &Controls| {
            run(sim, seconds, c, |s, _| {
                let st = &s.state;
                let numbers = st.position.to_array().into_iter()
                    .chain(st.velocity.to_array())
                    .chain(st.rotation.to_array())
                    .chain(st.angular_velocity.to_array())
                    .chain(s.surface_commands)
                    .chain([st.rotor_speed[0], st.battery_voltage]);
                for x in numbers {
                    hash = (hash ^ x.to_bits() as u64).wrapping_mul(0x0000_0100_0000_01b3);
                }
            });
        };
        fly(&mut sim, 1.0, &c);
        c.throttle = 1.0;
        fly(&mut sim, 3.0, &c);
        c.pitch = -0.25;
        fly(&mut sim, 5.0, &c);
        (c.pitch, c.throttle) = (0.0, 0.65);
        fly(&mut sim, 3.0, &c);
        (c.roll, c.yaw) = (0.5, 0.3);
        fly(&mut sim, 0.6, &c);
        (c.roll, c.yaw, c.pitch) = (-0.5, -0.2, -0.3);
        fly(&mut sim, 0.6, &c);
        sim.mode = FlightMode::Angle;
        (c.roll, c.yaw, c.pitch) = (1.0, 0.0, -0.2);
        fly(&mut sim, 8.0, &c);
        (c.roll, c.pitch) = (0.0, 0.0);
        sim.mode = FlightMode::Horizon;
        fly(&mut sim, 3.0, &c);
        sim.mode = FlightMode::Acro;
        c.armed = false;
        fly(&mut sim, 30.0, &c);
        println!("after the glide: {:?} on the ground: {}", sim.state.position, sim.on_ground);
        let p = Airframe::Plane.params();
        sim.reset(Vec3::new(0.0, p.stance(), 0.0), 0.3);
        c.armed = true;
        c.throttle = 0.8;
        fly(&mut sim, 0.5, &c);
        sim.launch();
        fly(&mut sim, 5.0, &c);
        println!("the trainer's fingerprint: {hash:016x}, at the end {:?}", sim.state.position);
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
