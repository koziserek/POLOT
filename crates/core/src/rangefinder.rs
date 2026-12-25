//! A downward-looking rangefinder: a small lidar altimeter of the TF-Luna or
//! LightWare kind, fixed to the airframe and looking straight down out of
//! its belly. Banked or pitched, it looks down at a slant and reads the
//! slant range, as a real one does; past its reach, or too close to see,
//! it says so instead of giving a number.

use glam::{Quat, Vec3};

use crate::world::World;

/// One reading of the rangefinder.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Range {
    /// Distance along the beam to what it hit, m.
    Measured(f32),
    /// Something is closer than the sensor can measure (standing on the
    /// ground, say).
    TooNear,
    /// Nothing within its reach.
    TooFar,
}

impl Range {
    pub fn distance(self) -> Option<f32> {
        match self {
            Range::Measured(d) => Some(d),
            _ => None,
        }
    }
}

#[derive(Clone, Debug)]
pub struct Rangefinder {
    /// Where it sits on the airframe, body frame, m from the centre of mass.
    pub mount: Vec3,
    /// Closest and farthest it measures, m.
    pub min: f32,
    pub max: f32,
    /// Noise, m RMS: this much at any range, plus `noise_per_m` for each
    /// metre of it.
    pub noise: f32,
    pub noise_per_m: f32,
    /// Readings a second.
    pub rate_hz: f32,
    /// The latest reading.
    pub last: Range,
    since: f32,
    seed: u64,
}

impl Rangefinder {
    /// A TF-Luna class lidar, 0.1 to 40 m, 2 cm and half a percent of
    /// noise, 100 readings a second, `below` metres under the centre of mass.
    pub fn lidar(below: f32) -> Self {
        Self {
            mount: Vec3::new(0.0, -below, 0.0),
            min: 0.1,
            max: 40.0,
            noise: 0.02,
            noise_per_m: 0.005,
            rate_hz: 100.0,
            last: Range::TooFar,
            since: f32::INFINITY,
            seed: 0x51_7CC1_B727_220A_95,
        }
    }

    /// Height of the mount below the centre of mass, m.
    pub fn below(&self) -> f32 {
        -self.mount.y
    }

    /// What it measures from `position`, `rotation`, without noise: the
    /// range to the nearest surface, water included, whose surface a lidar
    /// of this kind gets its return from, as the optical flow camera
    /// beside it sees it. (It read the bed beneath.)
    pub fn measure(&self, world: &World, position: Vec3, rotation: Quat) -> Range {
        let origin = position + rotation * self.mount;
        let beam = rotation * Vec3::NEG_Y;
        match world.look(origin, beam, self.max).map(|seen| seen.distance) {
            None => Range::TooFar,
            Some(d) if d < self.min => Range::TooNear,
            Some(d) => Range::Measured(d),
        }
    }

    /// Advance by `dt`: a fresh reading, noise and all, when one is due.
    pub fn step(&mut self, world: &World, position: Vec3, rotation: Quat, dt: f32) -> Option<Range> {
        self.since += dt;
        if self.since < 1.0 / self.rate_hz - 0.5 * dt {
            return None;
        }
        self.since = 0.0;
        let range = match self.measure(world, position, rotation) {
            Range::Measured(d) => {
                let noisy = d + (self.noise + self.noise_per_m * d) * self.normal();
                if noisy > self.max {
                    Range::TooFar
                } else {
                    Range::Measured(noisy.max(self.min))
                }
            }
            other => other,
        };
        self.last = range;
        Some(range)
    }

    /// Start afresh: the next step gives a reading.
    pub fn reset(&mut self) {
        self.since = f32::INFINITY;
        self.last = Range::TooFar;
    }

    /// Roughly normal, zero mean, unit variance, the same run after run.
    fn normal(&mut self) -> f32 {
        let mut sum = 0.0;
        for _ in 0..12 {
            self.seed ^= self.seed >> 12;
            self.seed ^= self.seed << 25;
            self.seed ^= self.seed >> 27;
            sum += ((self.seed.wrapping_mul(0x2545_F491_4F6C_DD1D) >> 40) as f32) / (1u64 << 24) as f32;
        }
        sum - 6.0
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn quiet() -> Rangefinder {
        Rangefinder { noise: 0.0, noise_per_m: 0.0, ..Rangefinder::lidar(0.05) }
    }

    #[test]
    fn over_flat_ground_it_reads_the_height_less_its_mount() {
        let world = World::flat_ground();
        let r = quiet();
        let got = r.measure(&world, Vec3::new(3.0, 7.0, -2.0), Quat::IDENTITY);
        let d = got.distance().expect("a reading");
        assert!((d - (7.0 - 0.05)).abs() < 1e-4, "{d}");
    }

    #[test]
    fn banked_it_reads_the_slant_range() {
        let world = World::flat_ground();
        let r = quiet();
        let tilt = 30f32.to_radians();
        for rotation in [Quat::from_rotation_z(tilt), Quat::from_rotation_x(-tilt)] {
            let mount = rotation * r.mount;
            let d = r.measure(&world, Vec3::Y * 10.0, rotation).distance().unwrap();
            let slant = (10.0 + mount.y) / tilt.cos();
            assert!((d - slant).abs() < 1e-3, "{d} vs {slant}");
        }
        // On its side it sees nothing.
        let side = Quat::from_rotation_z(90f32.to_radians());
        assert_eq!(r.measure(&world, Vec3::Y * 10.0, side), Range::TooFar);
    }

    #[test]
    fn out_of_reach_is_said_so() {
        let world = World::flat_ground();
        let r = quiet();
        assert_eq!(r.measure(&world, Vec3::Y * 40.5, Quat::IDENTITY), Range::TooFar);
        assert!(r.measure(&world, Vec3::Y * 39.0, Quat::IDENTITY).distance().is_some());
        assert_eq!(r.measure(&world, Vec3::Y * 0.1, Quat::IDENTITY), Range::TooNear);
    }

    #[test]
    fn it_sees_what_stands_below() {
        let mut world = World::flat_ground();
        world.add_box(Vec3::new(0.0, 1.5, 0.0), Quat::IDENTITY, Vec3::new(4.0, 3.0, 4.0));
        let r = quiet();
        let on_top = r.measure(&world, Vec3::Y * 5.0, Quat::IDENTITY).distance().unwrap();
        let beside = r.measure(&world, Vec3::new(5.0, 5.0, 0.0), Quat::IDENTITY).distance().unwrap();
        assert!((on_top - 1.95).abs() < 1e-3 && (beside - 4.95).abs() < 1e-3, "{on_top} {beside}");
    }

    #[test]
    fn over_water_it_reads_the_height_over_the_surface() {
        // A lake's bed 6 m under its surface, which is at 10 m.
        let mut world = World::default();
        world.add_ground(4.0);
        world.add_water_level(10.0);
        let r = quiet();
        let d = r.measure(&world, Vec3::new(0.0, 13.0, 0.0), Quat::IDENTITY).distance().unwrap();
        assert!((d - 2.95).abs() < 1e-4, "{d}");
        // Land that stands out of the water is seen before it.
        world.add_box(Vec3::new(0.0, 10.0, 0.0), Quat::IDENTITY, Vec3::new(4.0, 2.0, 4.0));
        let d = r.measure(&world, Vec3::new(0.0, 13.0, 0.0), Quat::IDENTITY).distance().unwrap();
        assert!((d - 1.95).abs() < 1e-4, "{d}");
    }

    #[test]
    fn it_reads_at_its_rate_with_a_few_cm_of_noise() {
        let world = World::flat_ground();
        let mut r = Rangefinder::lidar(0.05);
        let mut readings = Vec::new();
        for _ in 0..10_000 {
            if let Some(range) = r.step(&world, Vec3::Y * 5.05, Quat::IDENTITY, 0.001) {
                readings.push(range.distance().unwrap());
            }
        }
        // Ten seconds at 100 Hz.
        assert!((99..=101).contains(&(readings.len() / 10)), "{}", readings.len());
        let mean = readings.iter().sum::<f32>() / readings.len() as f32;
        let rms = (readings.iter().map(|d| (d - mean).powi(2)).sum::<f32>() / readings.len() as f32).sqrt();
        assert!((mean - 5.0).abs() < 0.01, "mean {mean}");
        assert!((0.03..0.07).contains(&rms), "rms {rms}");
    }
}
