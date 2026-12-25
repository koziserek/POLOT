//! Acro (rate mode) flight controller: stick rates, rate PID and motor mixer.

use glam::Vec3;

use crate::params::{DroneParams, PerRotor, MAX_ROTORS};

/// How the sticks are taken: what the pilot has asked of whichever
/// controller flies the craft.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum FlightMode {
    /// The roll and pitch stick set a rate of turn; nothing levels the craft.
    #[default]
    Acro,
    /// The pilot only watches: the sticks are not passed on. The controller
    /// is sent centred sticks and the throttle at its middle, to fly as it
    /// is told from elsewhere (a ground station's mission, a program). The
    /// built-in controller, which has nobody else to listen to, hovers.
    ViewOnly,
    /// The roll and pitch stick set an angle of bank, and centred sticks
    /// bring the craft level.
    Angle,
    /// Levels like `Angle` round the centre of the sticks and turns at a
    /// rate like `Acro` towards their ends, so it can still be rolled over.
    Horizon,
}

impl FlightMode {
    pub const ALL: [FlightMode; 4] =
        [FlightMode::Acro, FlightMode::ViewOnly, FlightMode::Angle, FlightMode::Horizon];

    pub fn from_index(index: u8) -> Self {
        Self::ALL[index as usize % Self::ALL.len()]
    }

    pub fn index(self) -> u8 {
        self as u8
    }
}

/// Pilot input. Sticks follow the usual convention: positive roll = right,
/// positive pitch = nose down (stick forward), positive yaw = nose right.
#[derive(Clone, Copy, Debug, Default)]
pub struct Controls {
    /// 0..1
    pub throttle: f32,
    /// -1..1
    pub roll: f32,
    /// -1..1
    pub pitch: f32,
    /// -1..1
    pub yaw: f32,
    pub armed: bool,
    /// A helicopter's throttle hold: armed, the controls working, the motor
    /// stopped (for autorotation). Nothing else heeds it.
    pub throttle_hold: bool,
    /// Set by the sim from `Sim::mode`, for the controller to read.
    pub mode: FlightMode,
}

/// Betaflight "Actual" rates for one axis.
#[derive(Clone, Copy, Debug)]
pub struct AxisRate {
    /// Rotation rate per unit of stick around centre, deg/s.
    pub center: f32,
    /// Rotation rate at full deflection, deg/s.
    pub max: f32,
    /// 0 = linear, 1 = very soft centre.
    pub expo: f32,
}

impl AxisRate {
    /// Commanded rate in rad/s for a stick position in -1..1.
    pub fn apply(&self, stick: f32) -> f32 {
        let s = stick.clamp(-1.0, 1.0);
        let a = s.abs();
        let curve = a * (s.powi(5) * self.expo + s * (1.0 - self.expo));
        let deg = s * self.center + (self.max - self.center).max(0.0) * curve;
        deg.to_radians()
    }
}

#[derive(Clone, Copy, Debug)]
pub struct Rates {
    pub roll: AxisRate,
    pub pitch: AxisRate,
    pub yaw: AxisRate,
}

impl Default for Rates {
    fn default() -> Self {
        let rp = AxisRate {
            center: 150.0,
            max: 720.0,
            expo: 0.4,
        };
        Self {
            roll: rp,
            pitch: rp,
            yaw: AxisRate {
                center: 150.0,
                max: 540.0,
                expo: 0.3,
            },
        }
    }
}

impl Rates {
    /// Desired angular velocity in the body frame (rad/s).
    ///
    /// Body axes are X right, Y up, -Z forward, so by the right-hand rule a
    /// positive rate about X is nose-up, about Y is nose-left and about Z is
    /// roll-left: the opposite of every stick's positive direction.
    pub fn body_setpoint(&self, c: &Controls) -> Vec3 {
        Vec3::new(
            -self.pitch.apply(c.pitch),
            -self.yaw.apply(c.yaw),
            -self.roll.apply(c.roll),
        )
    }
}

#[derive(Clone, Copy, Debug)]
pub struct AxisGains {
    pub p: f32,
    pub i: f32,
    pub d: f32,
    /// Clamp on this axis' total output (fraction of motor range).
    pub limit: f32,
}

const D_TERM_CUTOFF_HZ: f32 = 80.0;

/// Holds an integral back while the sticks are moving (Betaflight's
/// iterm_relax). A craft cannot follow a step of the sticks at once, and the
/// error while it catches up is no steady push to be leaned against: added
/// up, it has to be flown off again after the stop, as a bounce back.
#[derive(Clone, Copy, Debug, Default)]
pub struct Relax {
    /// The setpoint low-passed: what of it has stood for a while.
    slow: Vec3,
}

impl Relax {
    /// How far the setpoint is from its low-passed self, rad/s, where the
    /// integral stops altogether.
    const FULL: f32 = 0.7;

    /// Start from a setpoint as if it had always stood.
    pub fn seed(&mut self, setpoint: Vec3) {
        self.slow = setpoint;
    }

    /// The share of its step each axis' integral takes, 0..1, the setpoint
    /// low-passed at `cutoff_hz`.
    pub fn update(&mut self, setpoint: Vec3, cutoff_hz: f32, dt: f32) -> Vec3 {
        self.slow += (setpoint - self.slow) * (dt / (dt + 1.0 / (std::f32::consts::TAU * cutoff_hz)));
        (Vec3::ONE - (setpoint - self.slow).abs() / Self::FULL).max(Vec3::ZERO)
    }
}

/// Rate PID, one loop per body axis. Output is a normalised torque demand.
#[derive(Clone, Debug)]
pub struct RateController {
    /// Gains for body X (pitch), Y (yaw), Z (roll).
    pub gains: [AxisGains; 3],
    /// Cutoff of the low-pass the integrals' relax takes the setpoint
    /// through, Hz: lower holds them back for longer after a stick moves.
    pub relax_cutoff: f32,
    integral: Vec3,
    last_gyro: Vec3,
    /// Low-passed rate of change of the gyro, for the D term.
    gyro_rate: Vec3,
    relax: Relax,
    /// Whether it has run since it was last reset.
    running: bool,
}

impl Default for RateController {
    fn default() -> Self {
        Self {
            gains: [
                AxisGains {
                    p: 0.060,
                    i: 0.90,
                    d: 0.0008,
                    limit: 0.5,
                },
                AxisGains {
                    p: 0.110,
                    i: 0.90,
                    d: 0.0,
                    limit: 0.4,
                },
                AxisGains {
                    p: 0.050,
                    i: 0.75,
                    d: 0.0006,
                    limit: 0.5,
                },
            ],
            relax_cutoff: 5.0,
            integral: Vec3::ZERO,
            last_gyro: Vec3::ZERO,
            gyro_rate: Vec3::ZERO,
            relax: Relax::default(),
            running: false,
        }
    }
}

impl RateController {
    pub fn reset(&mut self) {
        self.integral = Vec3::ZERO;
        self.last_gyro = Vec3::ZERO;
        self.gyro_rate = Vec3::ZERO;
        self.running = false;
    }

    pub fn reset_integral(&mut self) {
        self.integral = Vec3::ZERO;
    }

    pub fn update(&mut self, setpoint: Vec3, gyro: Vec3, dt: f32) -> Vec3 {
        if !self.running {
            // Armed while turning, the gyro has not jumped from nothing to
            // what it reads, and the sticks have not just been moved.
            self.last_gyro = gyro;
            self.relax.seed(setpoint);
            self.running = true;
        }
        let error = setpoint - gyro;
        // Derivative on measurement, so stick steps don't kick the motors.
        // Differentiating a noisy gyro amplifies the noise, so smooth it.
        let blend = dt / (dt + 1.0 / (std::f32::consts::TAU * D_TERM_CUTOFF_HZ));
        self.gyro_rate += ((gyro - self.last_gyro) / dt - self.gyro_rate) * blend;
        self.last_gyro = gyro;
        let gyro_rate = self.gyro_rate;
        // Roll and pitch only, as Betaflight has it.
        let mut relax = self.relax.update(setpoint, self.relax_cutoff, dt);
        relax.y = 1.0;

        let mut out = Vec3::ZERO;
        for axis in 0..3 {
            let g = self.gains[axis];
            let pd = g.p * error[axis] - g.d * gyro_rate[axis];
            // Anti-windup: while the output is pinned at its limit, only let
            // the integral move back towards zero.
            let sum = pd + self.integral[axis];
            let saturated = sum.abs() >= g.limit && sum * error[axis] > 0.0;
            if !saturated {
                self.integral[axis] =
                    (self.integral[axis] + g.i * error[axis] * relax[axis] * dt).clamp(-g.limit, g.limit);
            }
            out[axis] = (pd + self.integral[axis]).clamp(-g.limit, g.limit);
        }
        out
    }
}

/// Turn a throttle and a body torque demand into a thrust command for each
/// rotor, 0..1 (fractions of full thrust).
///
/// The throttle stick is the ESC signal, as Betaflight has it: from the
/// airframe's idle at the bottom to all of it at the top, and thrust goes
/// roughly with its square.
///
/// Behaves like Betaflight's airmode: the torque demand keeps full authority
/// at any throttle, and throttle is shifted to make room for it.
///
/// No rotor is asked for less than the idle: one turning has thrust to give
/// at once, and a signal of nothing at all turns the ESC off and the rotor
/// coasts, which is for a craft that is disarmed. Armed, the ESC brakes a
/// rotor down to the speed asked.
pub fn mix(p: &DroneParams, throttle: f32, demand: Vec3) -> PerRotor {
    let mut m = [0.0f32; MAX_ROTORS];
    let n = p.rotors().min(MAX_ROTORS);
    let (reach_x, reach_z) = p.reach();
    let (mut lo, mut hi) = (f32::MAX, f32::MIN);
    for (out, mount) in m.iter_mut().zip(&p.motors) {
        // Thrust at this mount pushes the body about X by -z and about Z by
        // +x: each rotor does its share in proportion to its lever arm.
        *out = -mount.position.z / reach_z * demand.x
            + mount.reaction * demand.y
            + mount.position.x / reach_x * demand.z;
        lo = lo.min(*out);
        hi = hi.max(*out);
    }

    // What there is between the idle and flat out is the room to turn in.
    let idle = p.idle_thrust().max(LEAST_THRUST);
    let room = 1.0 - idle;
    let range = hi - lo;
    let scale = if range > room { room / range } else { 1.0 };
    let (lo, hi) = (lo * scale, hi * scale);

    let signal = p.idle + (1.0 - p.idle) * throttle.clamp(0.0, 1.0);
    let base = (signal * signal).max(idle - lo).min(1.0 - hi);
    for out in &mut m[..n] {
        *out = (base + *out * scale).clamp(idle, 1.0);
    }
    m
}

/// The least thrust the mixer asks of a rotor on an airframe with no idle,
/// as a fraction of full: an ESC signal of a thousandth, which holds no
/// rotor up and keeps the ESC driving it. (Making room for a turn put the
/// slowest rotor on exactly nothing, and it coasted: the racer's thrust
/// there took 181 ms to fall to 37 % from the hover, where braked it takes
/// 18 ms.)
pub const LEAST_THRUST: f32 = 1.0e-6;

#[cfg(test)]
mod tests {
    use super::*;
    use crate::dynamics::{State, Surroundings};
    use crate::Airframe;

    #[test]
    fn the_mixer_keeps_every_rotor_of_an_armed_craft_at_the_idle_or_above() {
        for airframe in Airframe::ALL {
            let p = airframe.params();
            let idle = p.idle_thrust().max(LEAST_THRUST);
            // No throttle and as hard a turn as there is, each way.
            for demand in [Vec3::new(0.5, 0.4, 0.5), Vec3::new(-0.5, -0.4, -0.5), Vec3::new(0.0, 0.0, 0.5)] {
                let m = mix(&p, 0.0, demand);
                assert!(m[..p.rotors()].iter().all(|&m| (idle..=1.0).contains(&m)), "{airframe:?}: {m:?}");
                // The rotors it has not got stay at nothing.
                assert!(m[p.rotors()..].iter().all(|&m| m == 0.0), "{airframe:?}: {m:?}");
            }
        }
    }

    #[test]
    fn the_throttle_stick_is_the_motors_signal_from_the_idle_up() {
        for airframe in Airframe::ALL {
            let p = airframe.params();
            if p.is_plane() || p.is_heli() {
                continue;
            }
            for (stick, signal) in [(0.0, p.idle), (0.5, 0.5 * (1.0 + p.idle)), (1.0, 1.0)] {
                let m = mix(&p, stick, Vec3::ZERO);
                assert!(m[..p.rotors()].iter().all(|&m| (m.sqrt() - signal).abs() < 1e-5), "{airframe:?} at {stick}: {m:?}");
            }
            // A turn asked for with the throttle shut is all there, on top
            // of the idle: the slowest rotor at the idle, the others as far
            // above it as was asked.
            let m = mix(&p, 0.0, Vec3::new(0.0, 0.0, 0.2));
            let (lo, hi) = m[..p.rotors()].iter().fold((f32::MAX, f32::MIN), |(lo, hi), &m| (lo.min(m), hi.max(m)));
            assert!((lo - p.idle_thrust()).abs() < 1e-6 && (hi - lo - 0.4).abs() < 1e-5, "{airframe:?}: {m:?}");
            // And one too big for the room between the idle and flat out
            // is scaled to fit it.
            let m = mix(&p, 0.5, Vec3::new(0.5, 0.4, 0.5));
            let (lo, hi) = m[..p.rotors()].iter().fold((f32::MAX, f32::MIN), |(lo, hi), &m| (lo.min(m), hi.max(m)));
            assert!((lo - p.idle_thrust()).abs() < 1e-5 && (hi - 1.0).abs() < 1e-5, "{airframe:?}: {m:?}");
        }
    }

    #[test]
    fn arming_while_turning_does_not_kick_the_motors() {
        // Rolling at 3 rad/s as it is armed, the sticks centred: the gyro
        // has not jumped from nothing, and what comes out is the rate's
        // error and one step of its integral.
        let mut pid = RateController::default();
        let gyro = Vec3::new(0.0, 0.0, -3.0);
        let g = pid.gains[2];
        let calm = g.p * 3.0 + g.i * 3.0 * 0.001;
        let first = pid.update(Vec3::ZERO, gyro, 0.001);
        assert!((first.z - calm).abs() < 1e-5 && first.z < 0.9 * g.limit, "{first}");
        // The same after a reset (disarmed and armed again).
        pid.reset();
        let again = pid.update(Vec3::ZERO, gyro, 0.001);
        assert!((again.z - calm).abs() < 1e-5, "{again}");
        // Turning faster a step later, the D term does answer.
        let next = pid.update(Vec3::ZERO, Vec3::new(0.0, 0.0, -3.1), 0.001);
        assert!(next.z > again.z + 0.02, "{next}");
    }

    #[test]
    fn the_integral_waits_while_the_sticks_move() {
        // A step of the roll, pitch and yaw sticks to 2 rad/s that the
        // craft does not answer at all.
        let mut pid = RateController::default();
        pid.update(Vec3::ZERO, Vec3::ZERO, 0.001);
        let wanted = Vec3::splat(2.0);
        let mut out = Vec3::ZERO;
        for _ in 0..20 {
            out = pid.update(wanted, Vec3::ZERO, 0.001);
        }
        // 20 ms on, roll and pitch have added nothing up; yaw has.
        let p = Vec3::from_array(pid.gains.map(|g| g.p)) * 2.0;
        assert_eq!(out.x, p.x);
        assert_eq!(out.z, p.z);
        assert!(out.y > p.y + 0.03, "{out}");
        // The stick held, the integral comes in and pushes as hard as it may.
        for _ in 0..1000 {
            out = pid.update(wanted, Vec3::ZERO, 0.001);
        }
        assert_eq!((out.x, out.z), (pid.gains[0].limit, pid.gains[2].limit));
    }

    /// Milliseconds a rotor's thrust takes to fall to 37 % from the hover,
    /// the craft held still, at the ESC signal `to`.
    fn thrust_falls_in(p: &DroneParams, to: f32) -> u32 {
        let signals = |u: f32| {
            let mut s = [0.0; MAX_ROTORS];
            s[..p.rotors()].fill(u);
            s
        };
        let mut s = State { battery_voltage: p.open_circuit_voltage(0.0), ..State::default() };
        let step = |s: &mut State, u: f32| {
            s.integrate(p, signals(u), [0.0; 4], &Surroundings::default(), 0.001);
            (s.velocity, s.angular_velocity) = (Vec3::ZERO, Vec3::ZERO);
            s.accel_body.y
        };
        let mut hover = 0.0;
        for _ in 0..1000 {
            hover = step(&mut s, p.hover_signal());
        }
        (1..3000).find(|_| step(&mut s, to) < 0.37 * hover).unwrap_or(3000)
    }

    #[test]
    fn the_mixers_least_signal_brakes_a_rotor_where_none_lets_it_coast() {
        for airframe in [Airframe::Racer, Airframe::Kayoumini, Airframe::Air75, Airframe::Whoop] {
            let p = airframe.params();
            let (braked, coasting) = (thrust_falls_in(&p, LEAST_THRUST.sqrt()), thrust_falls_in(&p, 0.0));
            println!("{airframe:?}: thrust falls to 37 % in {braked} ms braked, {coasting} ms coasting");
            assert!(braked < 60 && coasting > 2 * braked, "{airframe:?}: {braked} ms braked, {coasting} ms coasting");
        }
    }

    #[test]
    fn stopping_a_roll_leaves_no_rotor_coasting() {
        // A full roll at the hover's throttle, then the stick let go: the
        // rotors on the side that has to give way are braked, not let go.
        let p = Airframe::Kayoumini.params();
        let mut sim = crate::Sim::new(p.clone());
        sim.sensor_noise = crate::SensorNoise::none();
        sim.reset(Vec3::new(0.0, 200.0, 0.0), 0.0);
        let mut c = Controls { armed: true, throttle: p.hover_throttle(), ..Controls::default() };
        let fly = |sim: &mut crate::Sim, c: &Controls, steps: u32| {
            let mut back = 0.0f32;
            for _ in 0..steps {
                sim.step(c);
                assert!(sim.motor_commands[..4].iter().all(|&m| m > 0.0), "{:?}", sim.motor_commands);
                back = back.max(sim.state.angular_velocity.z.to_degrees());
            }
            back
        };
        fly(&mut sim, &c, 1000);
        c.roll = 1.0;
        fly(&mut sim, &c, 300);
        c.roll = 0.0;
        let back = fly(&mut sim, &c, 600);
        println!("swings back by {back:.0} deg/s");
        assert!(back < 120.0, "swings back by {back} deg/s");
    }
}
