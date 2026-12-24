//! What the flight controller's gyro and accelerometer report, and the
//! random disturbances of the rotor wake. Everything random here comes from
//! a fixed-seed generator, so runs are repeatable.

use glam::Vec3;

use crate::dynamics::State;
use crate::params::{PerRotor, MAX_ROTORS};

/// Rotor speed at which vibration reaches its nominal amplitude, rad/s, on
/// an airframe whose rotors turn no faster than the 5-inch racer's (which
/// reach it at four-fifths of their full speed). See
/// `Disturbances::for_rotors_of`.
const VIBRATION_REFERENCE_SPEED: f32 = 3400.0;
/// The share of its rotors' full speed at which a faster-turning airframe
/// shakes as much.
const VIBRATION_REFERENCE_SHARE: f32 = 0.816;
/// How many turns of a rotor one swing of its wake's turbulence takes: a
/// rotor sinking into its own wake loses and regains thrust every 20 to 50
/// turns, as measured on model rotors (Stack, Caradonna and Savas, 2005).
const TURBULENCE_TURNS: f32 = 35.0;
/// The slowest a rotor is taken to turn for that, rad/s.
const TURBULENCE_SLOWEST: f32 = 60.0;

/// How imperfect the sensors are.
#[derive(Clone, Copy, Debug)]
pub struct SensorNoise {
    /// Broadband gyro noise, rad/s RMS per sample.
    pub gyro_noise: f32,
    /// Gyro vibration from one rotor at full speed, rad/s. Grows with rotor
    /// speed squared, at the rotor's turning frequency.
    pub gyro_vibration: f32,
    /// Broadband accelerometer noise, m/s² RMS per sample.
    pub accel_noise: f32,
    /// Accelerometer vibration from one rotor at full speed, m/s².
    pub accel_vibration: f32,
}

impl Default for SensorNoise {
    fn default() -> Self {
        Self {
            gyro_noise: 0.3f32.to_radians(),
            gyro_vibration: 4.0f32.to_radians(),
            accel_noise: 0.3,
            accel_vibration: 3.0,
        }
    }
}

impl SensorNoise {
    /// Perfect sensors.
    pub fn none() -> Self {
        Self {
            gyro_noise: 0.0,
            gyro_vibration: 0.0,
            accel_noise: 0.0,
            accel_vibration: 0.0,
        }
    }
}

/// One sample from the inertial sensors, body frame.
#[derive(Clone, Copy, Debug, Default)]
pub struct Reading {
    /// Angular velocity, rad/s.
    pub gyro: Vec3,
    /// Specific force, m/s².
    pub accel: Vec3,
}

/// Small, fast, repeatable random numbers (xorshift64*).
#[derive(Clone, Debug)]
struct Rng(u64);

impl Rng {
    fn uniform(&mut self) -> f32 {
        self.0 ^= self.0 >> 12;
        self.0 ^= self.0 << 25;
        self.0 ^= self.0 >> 27;
        ((self.0.wrapping_mul(0x2545_F491_4F6C_DD1D) >> 40) as f32) / (1u64 << 24) as f32
    }

    /// Approximately normal, zero mean, unit variance.
    fn normal(&mut self) -> f32 {
        // Sum of 12 uniforms has variance 1.
        (0..12).map(|_| self.uniform()).sum::<f32>() - 6.0
    }

    fn normal3(&mut self) -> Vec3 {
        Vec3::new(self.normal(), self.normal(), self.normal())
    }
}

/// Generates sensor readings and wake turbulence for one quad.
/// Which way the rotors' vibration shakes the gyro (rad/s per rad/s of
/// `SensorNoise::gyro_vibration`) and the accelerometer, body axes: from
/// the sum over the rotors of each one's strength times the cosine of its
/// turning, and from the sum with the sine.
pub const GYRO_SHAKE_COS: Vec3 = Vec3::new(0.0, 0.3, 1.0);
pub const GYRO_SHAKE_SIN: Vec3 = Vec3::new(1.0, 0.0, 0.0);
pub const ACCEL_SHAKE_COS: Vec3 = Vec3::new(1.0, 0.0, 0.0);
pub const ACCEL_SHAKE_SIN: Vec3 = Vec3::new(0.0, 0.0, 1.0);

/// How much of a rotor turning at `w` (rad/s) a gyro sampled every `dt`
/// seconds shows: all of it up to 0.4 of its sample rate, fading to
/// nothing at half of it. A real gyro's anti-alias filter keeps out what
/// it cannot sample; without one, a 700 Hz rotor sampled at 1 kHz would
/// show as a 300 Hz one.
fn sampled(w: f32, dt: f32) -> f32 {
    if dt <= 0.0 {
        return 1.0;
    }
    let share = w / std::f32::consts::TAU * dt;
    let t = ((share - 0.4) / 0.1).clamp(0.0, 1.0);
    1.0 - t * t * (3.0 - 2.0 * t)
}

#[derive(Clone, Debug)]
pub struct Disturbances {
    rng: Rng,
    /// Rotation angle of each rotor, rad: the phase of its vibration.
    rotor_angle: PerRotor,
    turbulence: PerRotor,
    /// The same, smoothed once more: what the rotors feel.
    turbulence_felt: PerRotor,
    /// Rotor speed at which vibration reaches its nominal amplitude, rad/s.
    vibration_reference: f32,
}

impl Default for Disturbances {
    fn default() -> Self {
        Self {
            rng: Rng(0x9E37_79B9_7F4A_7C15),
            rotor_angle: [0.0; MAX_ROTORS],
            turbulence: [0.0; MAX_ROTORS],
            turbulence_felt: [0.0; MAX_ROTORS],
            vibration_reference: VIBRATION_REFERENCE_SPEED,
        }
    }
}

impl Disturbances {
    /// For an airframe whose rotors reach `full_speed` rad/s flat out.
    ///
    /// How hard a rotor shakes the frame goes with how well it is balanced
    /// for the speed it is made to turn at, not with that speed itself: a
    /// tiny whoop's props turn twice as fast as the racer's and shake it no
    /// harder. Measured against the racer's speed alone, its gyro was fed
    /// three to four times the vibration, and the controller twitched and
    /// threw thrust away answering it.
    pub fn for_rotors_of(full_speed: f32) -> Self {
        Self {
            vibration_reference: VIBRATION_REFERENCE_SPEED
                .max(VIBRATION_REFERENCE_SHARE * full_speed),
            ..Self::default()
        }
    }

    /// Advance by one step; returns what the sensors read for `state`.
    /// Rotor speed (rad/s) at which one rotor shakes the craft by the
    /// nominal vibration amplitude; the shaking grows with speed squared.
    pub fn vibration_reference(&self) -> f32 {
        self.vibration_reference
    }

    pub fn sample(&mut self, state: &State, noise: &SensorNoise, dt: f32) -> Reading {
        // An out-of-balance rotor shakes the frame once per turn, in the
        // plane of the disc, harder the faster it spins.
        let (mut cos, mut sin) = (0.0, 0.0);
        for (angle, w) in self.rotor_angle.iter_mut().zip(state.rotor_speed) {
            *angle = (*angle + w * dt) % std::f32::consts::TAU;
            let strength = (w / self.vibration_reference).powi(2) * sampled(w, dt);
            cos += strength * angle.cos();
            sin += strength * angle.sin();
        }
        Reading {
            // Sideways shaking of the arms rocks the frame about the same axes.
            gyro: state.angular_velocity
                + noise.gyro_vibration * (cos * GYRO_SHAKE_COS + sin * GYRO_SHAKE_SIN)
                + noise.gyro_noise * self.rng.normal3(),
            accel: state.accel_body
                + noise.accel_vibration * (cos * ACCEL_SHAKE_COS + sin * ACCEL_SHAKE_SIN)
                + noise.accel_noise * self.rng.normal3(),
        }
    }

    /// Advance the per-rotor wake turbulence: smooth random signals of
    /// roughly unit variance, each as slow as its rotor (turning at
    /// `rotor_speed`, rad/s) makes it: a swing every `TURBULENCE_TURNS`
    /// turns, some 6 Hz for a small quad in the hover and 1 Hz for a
    /// helicopter. Smoothed twice over, so that little is left above that.
    /// (It was 12 Hz for all and smoothed once: a light quad's controller
    /// rang with what was left near its own 20 Hz, and with the throttle
    /// shut that alone held the craft up, sinking at 2.5 m/s.)
    pub fn turbulence(&mut self, rotor_speed: &PerRotor, dt: f32) -> PerRotor {
        let mut out = [0.0; MAX_ROTORS];
        for i in 0..MAX_ROTORS {
            // A swing of 2 pi * tau seconds.
            let tau = TURBULENCE_TURNS / rotor_speed[i].max(TURBULENCE_SLOWEST);
            let keep = (-dt / tau).exp();
            let kick = (1.0 - keep * keep).sqrt();
            self.turbulence[i] = self.turbulence[i] * keep + kick * self.rng.normal();
            self.turbulence_felt[i] += (self.turbulence[i] - self.turbulence_felt[i]) * (1.0 - keep);
            // Two equal stages leave half the variance.
            out[i] = self.turbulence_felt[i] * std::f32::consts::SQRT_2;
        }
        out
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_rotor_faster_than_the_gyro_can_sample_does_not_fold_back() {
        let quiet = SensorNoise { gyro_noise: 0.0, accel_noise: 0.0, ..SensorNoise::default() };
        let shaking = |hz: f32| {
            let mut d = Disturbances::default();
            let mut state = State::default();
            state.rotor_speed = [hz * std::f32::consts::TAU; MAX_ROTORS];
            (0..200).map(|_| d.sample(&state, &quiet, 0.001).gyro.length()).fold(0.0, f32::max)
        };
        assert!(shaking(300.0) > 0.0);
        assert_eq!(shaking(700.0), 0.0);
        assert!(shaking(450.0) < shaking(350.0));
    }
}
