//! A downward optical flow sensor of the PMW3901 kind, as on a Matek
//! 3901-L0X or the flow boards PX4 and ArduPilot fly with: a small camera
//! fixed to the belly that reports how far the ground's image has moved,
//! as an angle, over each short interval. Flown with the rangefinder beside
//! it, it is what lets a flight controller hold its place where the GPS
//! fails: the angle over the distance to the ground is the speed over it.
//!
//! Nothing is rendered. The flow is worked out from the sim's own state:
//! the velocity of the sensor over the ground, across its line of sight,
//! divided by the distance to the surface along that line (a ray cast into
//! the world), plus the body's own rotation, which a real flow sensor sees
//! too (its image sweeps across the ground when the craft tilts; the flight
//! controller takes it out again with its gyro).
//!
//! Conventions, those of PX4's `HIL_OPTICAL_FLOW` and ArduPilot's flow
//! sensors (checked against PX4's EKF2, `EKF2::UpdateFlowSample` and
//! `optical_flow_control.cpp`, and ArduPilot's `AP_OpticalFlow_SITL`):
//! `x` is about the sensor's forward axis, `y` about its right axis, and
//! for a sensor moving at `v` (forward, right) at `d` from the ground while
//! turning at `w` (forward, right):
//!
//! ```text
//! flow x = (w_forward - v_right   / d) * dt
//! flow y = (w_right   + v_forward / d) * dt
//! ```
//!
//! so that turning over still ground it reads what its gyro does, and the
//! gyro taken away leaves the line-of-sight rates EKF2 expects.
//!
//! Its limits (assumptions from data sheets and the PX4 and ArduPilot
//! documentation, not measurements):
//! - 50 readings a second, each integrated over the 20 ms since the last
//!   (the PMW3901 makes frames at over 100 a second; PX4's driver passes
//!   them on at about this rate);
//! - 0.08 m (the lens's nearest focus) to 10 m: past 3 m the ground's
//!   texture shrinks to too few pixels, and its quality falls to a quarter
//!   by 10 m; beyond, or nearer than 0.08 m, quality 0;
//! - at most 7 rad/s of flow (PMW3901: 7.4 rad/s): faster, it saturates
//!   and says quality 0;
//! - noise of 0.05 rad/s RMS on each axis at full quality, more as the
//!   quality falls;
//! - quality 0..255, from what it looks at: the surface's texture (the
//!   world's, `World::TEXTURED`, `PLAIN`, `WATER`; maps mark plain floors
//!   and water), how brightly the scene is lit (`World::light`, from the
//!   time of day) and the distance. Below a tenth of full quality it finds
//!   nothing to track and reports no motion at all, as a real one over a
//!   blank floor or still water does: a flight controller must not trust
//!   such readings (PX4's `EKF2_OF_QMIN`).
//!
//! Everything random comes from a seeded generator: the same flight gives
//! the same readings.

use glam::{Quat, Vec2, Vec3};

use crate::dynamics::State;
use crate::world::World;

/// One reading of the flow sensor: what it saw over its last interval.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct FlowReading {
    /// Integrated flow, rad: `x` about the sensor's forward axis, `y` about
    /// its right axis (see the module's notes for the signs).
    pub flow: Vec2,
    /// What the gyro turned through over the same interval, rad, in the
    /// body frame (X right, Y up, -Z forward). Noisy as the IMU is.
    pub gyro: Vec3,
    /// Length of the interval, s.
    pub interval: f32,
    /// Distance to the surface along its axis, m, when within its reach.
    pub distance: Option<f32>,
    /// How sure it is of the flow, 0 (not at all) to 255.
    pub quality: u8,
}

impl FlowReading {
    /// The flow as a rate, rad/s (forward, right axes).
    pub fn rate(&self) -> Vec2 {
        if self.interval > 0.0 {
            self.flow / self.interval
        } else {
            Vec2::ZERO
        }
    }
}

#[derive(Clone, Debug)]
pub struct OpticalFlow {
    /// Where it sits on the airframe, body frame, m from the centre of mass.
    pub mount: Vec3,
    /// Nearest and farthest it works, m.
    pub min: f32,
    pub max: f32,
    /// Up to here its quality is full; it falls to a quarter at `max`.
    pub full_to: f32,
    /// The most flow it measures, rad/s.
    pub max_rate: f32,
    /// Noise on each axis at full quality, rad/s RMS.
    pub noise: f32,
    /// Readings a second.
    pub rate_hz: f32,
    /// The latest reading, if there has been one.
    pub last: Option<FlowReading>,
    /// Over the interval so far: the body's rotation (true, body frame),
    /// what the gyro read, and the sensor's velocity in the body frame, each
    /// integrated, and the time.
    turned: Vec3,
    gyro: Vec3,
    moved: Vec3,
    since: f32,
    seed: u64,
}

impl OpticalFlow {
    /// The PMW3901 class sensor `below` metres under the centre of mass,
    /// looking straight down out of the belly.
    pub fn pmw3901(below: f32) -> Self {
        Self {
            mount: Vec3::new(0.0, -below, 0.0),
            min: 0.08,
            max: 10.0,
            full_to: 3.0,
            max_rate: 7.0,
            noise: 0.05,
            rate_hz: 50.0,
            last: None,
            turned: Vec3::ZERO,
            gyro: Vec3::ZERO,
            moved: Vec3::ZERO,
            since: 0.0,
            seed: 0x3901_F10E_D00D_5EED,
        }
    }

    /// Height of the mount below the centre of mass, m.
    pub fn below(&self) -> f32 {
        -self.mount.y
    }

    /// Start afresh, with a fresh interval.
    pub fn reset(&mut self) {
        self.turned = Vec3::ZERO;
        self.gyro = Vec3::ZERO;
        self.moved = Vec3::ZERO;
        self.since = 0.0;
        self.last = None;
    }

    /// Advance by `dt` with the craft in `state` and the gyro reading
    /// `gyro` (body frame, rad/s): a reading at the end of each interval.
    pub fn step(&mut self, world: &World, state: &State, gyro: Vec3, dt: f32) -> Option<FlowReading> {
        let w = state.angular_velocity;
        // The sensor's own velocity, in the body frame: the craft's, and
        // its swing about the centre of mass.
        let v = state.rotation.inverse() * state.velocity + w.cross(self.mount);
        self.turned += w * dt;
        self.gyro += gyro * dt;
        self.moved += v * dt;
        self.since += dt;
        if self.since < 1.0 / self.rate_hz - 0.5 * dt {
            return None;
        }
        let reading = self.read(world, state.position, state.rotation);
        (self.turned, self.gyro, self.moved, self.since) = (Vec3::ZERO, Vec3::ZERO, Vec3::ZERO, 0.0);
        self.last = Some(reading);
        Some(reading)
    }

    /// What it reports for the interval just integrated, the craft now at
    /// `position`, `rotation`.
    fn read(&mut self, world: &World, position: Vec3, rotation: Quat) -> FlowReading {
        let interval = self.since;
        let origin = position + rotation * self.mount;
        let seen = world.look(origin, rotation * Vec3::NEG_Y, self.max);
        // Forward is -Z, right is +X.
        let (turned_fwd, turned_right) = (-self.turned.z, self.turned.x);
        let (moved_fwd, moved_right) = (-self.moved.z, self.moved.x);
        let rotation_only = Vec2::new(turned_fwd, turned_right);
        let (mut flow, distance, quality) = match seen {
            Some(s) if s.distance >= self.min => {
                let d = s.distance;
                let flow = rotation_only + Vec2::new(-moved_right, moved_fwd) / d;
                (flow, Some(d), self.quality(s.texture, world.light, d))
            }
            // Too near to focus, or nothing within reach: a blur.
            Some(s) => (rotation_only, Some(s.distance), 0.0),
            None => (rotation_only, None, 0.0),
        };
        let mut quality = quality;
        let rate = if interval > 0.0 { flow / interval } else { Vec2::ZERO };
        if rate.abs().max_element() > self.max_rate {
            // Faster than it can follow: it saturates, and knows it.
            flow = rate.clamp(Vec2::splat(-self.max_rate), Vec2::splat(self.max_rate)) * interval;
            quality = 0.0;
        }
        if quality < 0.1 {
            // Nothing to track: no motion seen at all.
            flow = Vec2::ZERO;
        }
        // Noise grows as the quality falls.
        let sigma = self.noise / quality.max(0.1).sqrt();
        flow += Vec2::new(self.normal(), self.normal()) * sigma * interval;
        FlowReading {
            flow,
            gyro: self.gyro,
            interval,
            distance,
            quality: (255.0 * quality).round() as u8,
        }
    }

    /// Quality 0..1 over a surface of `texture` lit at `light`, `d` away.
    pub fn quality(&self, texture: f32, light: f32, d: f32) -> f32 {
        if !(self.min..=self.max).contains(&d) {
            return 0.0;
        }
        let range = if d <= self.full_to {
            1.0
        } else {
            1.0 - 0.75 * (d - self.full_to) / (self.max - self.full_to)
        };
        // Dark below a twentieth of daylight; enough from two fifths.
        let t = ((light - 0.05) / 0.35).clamp(0.0, 1.0);
        let lit = t * t * (3.0 - 2.0 * t);
        (texture.clamp(0.0, 1.0) * lit * range).clamp(0.0, 1.0)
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

    fn quiet() -> OpticalFlow {
        OpticalFlow { noise: 0.0, ..OpticalFlow::pmw3901(0.05) }
    }

    /// One interval of steady flight: the reading at its end.
    fn fly(flow: &mut OpticalFlow, world: &World, state: &State) -> FlowReading {
        flow.reset();
        for _ in 0..1000 {
            if let Some(r) = flow.step(world, state, state.angular_velocity, 0.001) {
                return r;
            }
        }
        panic!("no reading");
    }

    fn hover(height: f32) -> State {
        State { position: Vec3::Y * height, ..State::default() }
    }

    #[test]
    fn it_reads_v_over_h_minus_the_turn_with_px4s_signs() {
        let world = World::flat_ground();
        let mut f = quiet();
        // 2 m over the ground (the sensor 1.95 m), forward at 1 m/s: the
        // image moves back, read as +y.
        let mut s = hover(2.0);
        s.velocity = Vec3::new(0.0, 0.0, -1.0);
        let r = fly(&mut f, &world, &s);
        assert_eq!(r.quality, 255);
        assert!((r.interval - 0.02).abs() < 1e-4, "{}", r.interval);
        assert!((r.distance.unwrap() - 1.95).abs() < 1e-3);
        let rate = r.rate();
        assert!(rate.x.abs() < 1e-4 && (rate.y - 1.0 / 1.95).abs() < 1e-3, "{rate}");
        // Right at 1 m/s: -x.
        s.velocity = Vec3::new(1.0, 0.0, 0.0);
        let rate = fly(&mut f, &world, &s).rate();
        assert!((rate.x + 1.0 / 1.95).abs() < 1e-3 && rate.y.abs() < 1e-4, "{rate}");
        // Rolling right at 1 rad/s in place (about the forward axis, -Z in
        // ours): +x, as the gyro reads it. Pitching up (about +X, the right
        // axis): +y. The swing of the mount about the centre of mass adds
        // a little: 0.05 m at 1 rad/s over 1.95 m.
        s.velocity = Vec3::ZERO;
        s.angular_velocity = Vec3::new(0.0, 0.0, -1.0);
        let r = fly(&mut f, &world, &s);
        let rate = r.rate();
        assert!((rate.x - (1.0 + 0.05 / 1.95)).abs() < 1e-3 && rate.y.abs() < 1e-4, "{rate}");
        // The integrated gyro is in the body frame: about -Z.
        assert!((r.gyro.z + 0.02).abs() < 1e-5, "{}", r.gyro);
        s.angular_velocity = Vec3::new(1.0, 0.0, 0.0);
        let rate = fly(&mut f, &world, &s).rate();
        assert!(rate.x.abs() < 1e-4 && (rate.y - (1.0 + 0.05 / 1.95)).abs() < 1e-3, "{rate}");
        // What PX4's EKF2 makes of it: it negates flow and gyro, takes the
        // gyro away, and reads the velocity as (-y, x) times the distance.
        s.angular_velocity = Vec3::new(0.3, 0.0, -0.2);
        s.velocity = Vec3::new(0.7, 0.0, -1.5);
        let r = fly(&mut f, &world, &s);
        let ekf_gyro = Vec2::new(0.2, 0.3) * -1.0;
        let compensated = -r.rate() - ekf_gyro;
        let d = r.distance.unwrap();
        let (fwd, right) = (-compensated.y * d, compensated.x * d);
        // The sensor's own velocity: the craft's and the mount's swing.
        let swing = s.angular_velocity.cross(f.mount);
        assert!((fwd - (1.5 - swing.z)).abs() < 1e-3 && (right - (0.7 + swing.x)).abs() < 1e-3, "{fwd} {right}");
    }

    #[test]
    fn banked_it_divides_by_the_slant_distance() {
        let world = World::flat_ground();
        let mut f = quiet();
        let tilt = 20f32.to_radians();
        // Rolled right, moving right along its own axis.
        let mut s = hover(3.0);
        s.rotation = Quat::from_rotation_z(-tilt);
        s.velocity = s.rotation * Vec3::new(1.0, 0.0, 0.0);
        let r = fly(&mut f, &world, &s);
        let slant = (3.0 + (s.rotation * f.mount).y) / tilt.cos();
        assert!((r.distance.unwrap() - slant).abs() < 1e-3);
        assert!((r.rate().x + 1.0 / slant).abs() < 1e-3, "{}", r.rate());
    }

    #[test]
    fn out_of_range_it_has_no_quality() {
        let world = World::flat_ground();
        let mut f = quiet();
        let mut s = hover(0.1);
        s.velocity = Vec3::new(0.5, 0.0, 0.0);
        // The sensor 5 cm over the ground: too near to focus.
        let r = fly(&mut f, &world, &s);
        assert_eq!((r.quality, r.flow), (0, Vec2::ZERO));
        // 12 m up: beyond its reach.
        let r = fly(&mut f, &world, &hover(12.0));
        assert_eq!((r.quality, r.distance), (0, None));
        // The quality falls with height before that.
        let mut q = |h: f32| fly(&mut f, &world, &hover(h)).quality;
        assert!(q(2.0) == 255 && q(5.0) < 255 && q(9.0) < q(5.0) && q(9.0) > 50, "{} {} {}", q(2.0), q(5.0), q(9.0));
        // Too fast: saturated.
        let mut s = hover(0.5);
        s.velocity = Vec3::new(0.0, 0.0, -5.0);
        let r = fly(&mut f, &world, &s);
        assert_eq!(r.quality, 0);
        assert!((r.rate().y - 7.0).abs() < 1e-3 || r.flow == Vec2::ZERO);
    }

    #[test]
    fn over_water_plain_floors_and_in_the_dark_it_loses_quality() {
        let mut f = quiet();
        let s = hover(2.0);
        let mut world = World::flat_ground();
        let good = fly(&mut f, &world, &s).quality;
        world.add_water_level(0.5);
        let r = fly(&mut f, &world, &s);
        assert!((r.distance.unwrap() - 1.45).abs() < 1e-3, "it sees the water, not the bed");
        assert!(r.quality < 30, "{}", r.quality);
        let mut plain = World::default();
        plain.set_texture(World::PLAIN);
        plain.add_ground(0.0);
        assert!(fly(&mut f, &plain, &s).quality < 60);
        let mut dark = World::flat_ground();
        dark.light = 0.15;
        let dusk = fly(&mut f, &dark, &s).quality;
        dark.light = 0.02;
        let night = fly(&mut f, &dark, &s).quality;
        assert!(good == 255 && dusk < 100 && night == 0, "{good} {dusk} {night}");
        // Over the water it reports no motion though it moves.
        let mut moving = hover(2.0);
        moving.velocity = Vec3::new(1.0, 0.0, 0.0);
        world.add_water_level(1.0);
        let r = fly(&mut f, &world, &moving);
        assert!(r.quality < 30 && r.flow == Vec2::ZERO, "{r:?}");
    }

    #[test]
    fn its_noise_is_as_set_and_the_same_every_run() {
        let world = World::flat_ground();
        let run = || {
            let mut f = OpticalFlow::pmw3901(0.05);
            let s = hover(1.0);
            let mut rates = Vec::new();
            for _ in 0..20_000 {
                if let Some(r) = f.step(&world, &s, Vec3::ZERO, 0.001) {
                    rates.push(r.rate());
                }
            }
            rates
        };
        let rates = run();
        // Twenty seconds at 50 a second.
        assert_eq!(rates.len(), 1000);
        let n = rates.len() as f32;
        let mean = rates.iter().copied().sum::<Vec2>() / n;
        let rms = (rates.iter().map(|r| (*r - mean) * (*r - mean)).sum::<Vec2>() / n).powf(0.5);
        assert!(mean.abs().max_element() < 0.006, "mean {mean}");
        assert!((0.045..0.055).contains(&rms.x) && (0.045..0.055).contains(&rms.y), "rms {rms}");
        assert_eq!(rates, run());
    }
}
