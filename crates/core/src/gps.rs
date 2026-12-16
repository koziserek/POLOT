//! What the GPS receiver reports to a flight controller that navigates by it
//! (PX4, ArduPilot).
//!
//! Two kinds:
//! - **ideal**: the true position and velocity every step, with a 3D fix on
//!   12 satellites claimed good to 30 cm. What the sim always gave, and still
//!   the default.
//! - **realistic**: a receiver of the u-blox M8/M9/M10 class, as fitted to
//!   most drones. Its position wanders slowly by a metre or two, it answers
//!   ten times a second and a little late, and it sees only the satellites
//!   that the world's geometry leaves in view: under a roof, in a tunnel or
//!   down a narrow street it loses them, its accuracy goes, then its fix,
//!   and coming back out it takes a moment to find them again.
//!
//! The figures, for a receiver in open sky (assumptions, not measurements):
//! - Horizontal accuracy: u-blox data sheets give 2.5 m CEP for the NEO-M8N
//!   on GPS alone, 2.0 m with GLONASS too, and 1.5 m for the NEO-M9N and
//!   the MAX-M10S on several constellations at once (CEP, 50 %, 24 hours
//!   static, open sky). Taken here: 1.2 m per axis of slow wander plus
//!   0.2 m of noise from fix to fix, about 1.4 m CEP.
//! - Vertical: the data sheets give none; receivers commonly do 1.5 to 2
//!   times worse up than across, for want of satellites below the horizon.
//!   Taken: 2.0 m of wander and 0.3 m of noise.
//! - The wander is a first-order Gauss-Markov process with a time constant
//!   of 100 s (the ionosphere, orbit and clock errors change over minutes).
//! - Velocity: 0.05 m/s (data sheets, "velocity accuracy 0.05 m/s"), 0.08 up.
//! - Rate and latency: 10 fixes a second, as PX4 sets up a u-blox receiver;
//!   each arrives 120 ms after the moment it describes (PX4 assumes 110 ms,
//!   `EKF2_GPS_DELAY`; ArduPilot 100 ms on its simulated one).
//! - Satellites: 18 in use above a 10 degree elevation mask (a multi-
//!   constellation receiver in open sky commonly reports 15 to 25), spread
//!   over the sky, drifting round at the 0.5 degree a minute of a real orbit.
//! - Accuracy degrades with the geometry of the satellites still in view:
//!   the error scales with the dilution of precision (HDOP, VDOP) worked out
//!   from their directions, against what all of them give in open sky.
//! - Fix: 3D with 5 satellites or more (4 if their geometry is good), 2D
//!   with 3 or 4, none below. A satellite found again is used after 1 s (the
//!   data sheets' "reacquisition: 1 s"), and a fix lost comes back 1 s after
//!   there are enough of them again, its error starting three times as
//!   large and settling over some seconds.
//! - Multipath, the signal arriving off a wall as well as straight: an
//!   extra error of up to 3 m that comes and goes over seconds, in
//!   proportion to the share of the sky that is blocked. Kept simple.
//!
//! The reported accuracy (eph, epv) is the standard deviation of the error
//! the model is applying, so a flight controller that trusts it is told the
//! truth. Everything random comes from a seeded generator: the same seed and
//! the same flight give the same readings.

use std::collections::VecDeque;

use glam::{DMat3, DMat4, DVec3, DVec4, Vec3};

use crate::dynamics::State;
use crate::world::World;

/// Which GPS the flight controller gets.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum GpsMode {
    /// The truth, always, with a 3D fix.
    #[default]
    Ideal,
    /// A u-blox class receiver with the sky in view as the world allows.
    Realistic,
}

impl GpsMode {
    /// "ideal" or "realistic", as the command line and settings name them.
    pub fn from_name(name: &str) -> Option<Self> {
        match name {
            "ideal" => Some(Self::Ideal),
            "realistic" => Some(Self::Realistic),
            _ => None,
        }
    }
}

/// What kind of position the receiver has.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum GpsFix {
    /// No position at all.
    #[default]
    None,
    /// Across only, the height held from before.
    Fix2d,
    Fix3d,
}

impl GpsFix {
    /// As MAVLink's `GPS_FIX_TYPE` and u-blox's own fix type number it:
    /// 0 none, 2 a 2D fix, 3 a 3D one.
    pub fn number(self) -> u8 {
        match self {
            Self::None => 0,
            Self::Fix2d => 2,
            Self::Fix3d => 3,
        }
    }
}

/// One report of the receiver.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct GpsReading {
    /// Where it says it is, world frame (m). With no fix, where it last was.
    pub position: Vec3,
    /// How fast it says it is going, world frame (m/s).
    pub velocity: Vec3,
    pub fix: GpsFix,
    /// Satellites used in the fix.
    pub satellites: u8,
    /// Its own estimate of its error across and up, one standard deviation (m).
    pub eph: f32,
    pub epv: f32,
    /// A new report arrived at this step. An ideal receiver's is new on every
    /// step; a flight controller sends it on at its own rate.
    pub fresh: bool,
    /// From the realistic model.
    pub realistic: bool,
    /// How far `position` is from where the craft was when it was taken
    /// (m): for a firmware that makes its own GPS from the true position.
    pub error: Vec3,
}

impl GpsReading {
    /// The ideal receiver: the truth, as the sim always reported it (a 3D
    /// fix on 12 satellites, said to be good to 30 cm across and 40 up).
    pub fn ideal(state: &State) -> Self {
        Self {
            position: state.position,
            velocity: state.velocity,
            fix: GpsFix::Fix3d,
            satellites: 12,
            eph: 0.3,
            epv: 0.4,
            fresh: true,
            realistic: false,
            error: Vec3::ZERO,
        }
    }
}

/// Fixes a second.
pub const RATE_HZ: f64 = 10.0;
/// From the moment a fix describes to its arrival, s.
pub const LATENCY: f64 = 0.12;
/// Satellites above the elevation mask in open sky.
pub const SATELLITES: usize = 18;
const ELEVATION_MASK_DEG: f32 = 10.0;
/// Slow wander, one standard deviation per axis, m; and its time constant, s.
const WANDER_ACROSS: f32 = 1.2;
const WANDER_UP: f32 = 2.0;
const WANDER_TAU: f64 = 100.0;
/// Noise from one fix to the next, m.
const NOISE_ACROSS: f32 = 0.2;
const NOISE_UP: f32 = 0.3;
/// Velocity noise, m/s.
const VELOCITY_ACROSS: f32 = 0.05;
const VELOCITY_UP: f32 = 0.08;
/// Multipath with the whole sky blocked (it scales with the share that
/// is), m per axis across; and how long it takes to change, s.
const MULTIPATH: f32 = 3.0;
const MULTIPATH_TAU: f64 = 4.0;
/// A satellite that comes into view is used after this long, s.
pub const REACQUIRE: f64 = 1.0;
/// A fix lost comes back this long after it could be had again, s.
pub const REFIX: f64 = 1.0;
/// After a fix comes back, the error starts this many times larger and
/// settles with this time constant, s.
const RECOVERY_FACTOR: f32 = 3.0;
const RECOVERY_TAU: f64 = 8.0;
/// Most dilution of precision a fix is given at.
const DOP_LIMIT: f64 = 10.0;
/// The accuracy said with no fix, m (99.99 m, as receivers do).
const NO_FIX_ACCURACY: f32 = 99.99;
/// How far up a ray towards a satellite looks for something in the way, m.
const SKY_REACH: f32 = 2000.0;
/// The antenna, above the centre of the craft, m.
const ANTENNA_UP: f32 = 0.05;

/// Small, fast, repeatable random numbers (xorshift64*).
#[derive(Clone, Debug)]
struct Rng(u64);

impl Rng {
    fn new(seed: u64) -> Self {
        // Never zero, and the seed's bits well stirred.
        Self(seed.wrapping_mul(0x9E37_79B9_7F4A_7C15) | 1)
    }

    fn uniform(&mut self) -> f64 {
        self.0 ^= self.0 >> 12;
        self.0 ^= self.0 << 25;
        self.0 ^= self.0 >> 27;
        (self.0.wrapping_mul(0x2545_F491_4F6C_DD1D) >> 11) as f64 / (1u64 << 53) as f64
    }

    /// Normal, zero mean, unit variance (Box-Muller).
    fn normal(&mut self) -> f64 {
        let u = self.uniform().max(1e-300);
        let v = self.uniform();
        (-2.0 * u.ln()).sqrt() * (std::f64::consts::TAU * v).cos()
    }

    fn normal3(&mut self) -> DVec3 {
        DVec3::new(self.normal(), self.normal(), self.normal())
    }
}

#[derive(Clone, Debug)]
struct Satellite {
    /// Azimuth from north towards east at time zero, and its drift, rad, rad/s.
    azimuth: f64,
    drift: f64,
    elevation: f64,
    /// In view without a break since this time, s.
    seen_since: Option<f64>,
}

impl Satellite {
    /// Unit vector towards it, world frame (X east, Y up, -Z north).
    fn direction(&self, time: f64) -> Vec3 {
        let az = self.azimuth + self.drift * time;
        let (s, c) = self.elevation.sin_cos();
        Vec3::new((az.sin() * c) as f32, s as f32, (-az.cos() * c) as f32)
    }
}

/// Dilution of precision across and up for satellites in these directions,
/// and whether there are enough of them (and well enough spread) for a 3D
/// and for a 2D fix: (hdop, vdop) for 3D, hdop for 2D.
fn dilution(directions: &[Vec3]) -> (Option<(f64, f64)>, Option<f64>) {
    // Each satellite's row of the geometry matrix: minus the line of sight
    // as east, north, up, and one for the receiver's clock.
    let rows: Vec<DVec3> =
        directions.iter().map(|d| DVec3::new(-d.x as f64, d.z as f64, -d.y as f64)).collect();
    let three_d = (rows.len() >= 4)
        .then(|| {
            let mut normal = DMat4::ZERO;
            for r in &rows {
                let g = DVec4::new(r.x, r.y, r.z, 1.0);
                normal += DMat4::from_cols(g * g.x, g * g.y, g * g.z, g * g.w);
            }
            (normal.determinant().abs() > 1e-9).then(|| {
                let q = normal.inverse();
                ((q.x_axis.x + q.y_axis.y).sqrt(), q.z_axis.z.sqrt())
            })
        })
        .flatten()
        .filter(|(h, v)| h.is_finite() && v.is_finite() && h.hypot(*v) < DOP_LIMIT);
    // In 2D the height is held and only east, north and the clock are found.
    let two_d = (rows.len() >= 3)
        .then(|| {
            let mut normal = DMat3::ZERO;
            for r in &rows {
                let g = DVec3::new(r.x, r.y, 1.0);
                normal += DMat3::from_cols(g * g.x, g * g.y, g * g.z);
            }
            (normal.determinant().abs() > 1e-9).then(|| {
                let q = normal.inverse();
                (q.x_axis.x + q.y_axis.y).sqrt()
            })
        })
        .flatten()
        .filter(|h| h.is_finite() && *h < DOP_LIMIT);
    (three_d, two_d)
}

/// The GPS receiver of one craft. See the module's notes.
#[derive(Clone, Debug)]
pub struct Gps {
    mode: GpsMode,
    rng: Rng,
    satellites: Vec<Satellite>,
    /// Dilution of precision in open sky, across and up.
    open_sky: (f64, f64),
    /// The slow wander and the multipath, each of unit variance per axis
    /// (X east, Y up, Z south), scaled when used.
    wander: DVec3,
    multipath: DVec3,
    /// When the next fix is taken, s of sim time.
    next_fix: f64,
    /// Fixes taken, waiting out the latency: (when they arrive, the fix).
    on_the_way: VecDeque<(f64, GpsReading)>,
    /// The latest fix to have arrived.
    last: GpsReading,
    /// The latest one taken, with a fix: what is said with none.
    held: GpsReading,
    /// Fresh from a reset: the satellites in view are taken as found.
    fresh_start: bool,
    /// Since when the fix could have been had again after it was lost.
    could_fix_since: Option<f64>,
    /// When the fix came back, for the settling of the error.
    recovered_at: Option<f64>,
}

impl Default for Gps {
    fn default() -> Self {
        Self::new(GpsMode::Ideal)
    }
}

impl Gps {
    const SEED: u64 = 0x6A09_E667_F3BC_C908;

    pub fn new(mode: GpsMode) -> Self {
        Self::with_seed(mode, Self::SEED)
    }

    /// The receiver with its own sky and errors drawn from `seed`.
    pub fn with_seed(mode: GpsMode, seed: u64) -> Self {
        let mut rng = Rng::new(seed);
        let mask = (ELEVATION_MASK_DEG as f64).to_radians().sin();
        // Spread round the sky by the golden angle, at elevations as on a
        // sphere (more of them low than high), each a little off.
        let golden = std::f64::consts::PI * (3.0 - 5f64.sqrt());
        let satellites: Vec<Satellite> = (0..SATELLITES)
            .map(|i| {
                let azimuth = i as f64 * golden + 0.3 * (rng.uniform() - 0.5);
                let height = mask + (1.0 - mask) * (i as f64 + rng.uniform()) / SATELLITES as f64;
                let drift = (0.5f64 / 60.0).to_radians() * (2.0 * rng.uniform() - 1.0);
                Satellite { azimuth, drift, elevation: height.asin(), seen_since: None }
            })
            .collect();
        let all: Vec<Vec3> = satellites.iter().map(|s| s.direction(0.0)).collect();
        let open_sky = dilution(&all).0.unwrap_or((1.0, 1.5));
        let wander = rng.normal3();
        let multipath = rng.normal3();
        Self {
            mode,
            rng,
            satellites,
            open_sky,
            wander,
            multipath,
            next_fix: 0.0,
            on_the_way: VecDeque::new(),
            last: GpsReading { realistic: mode == GpsMode::Realistic, ..GpsReading::default() },
            held: GpsReading::default(),
            fresh_start: true,
            could_fix_since: None,
            recovered_at: None,
        }
    }

    pub fn mode(&self) -> GpsMode {
        self.mode
    }

    /// Change to the other kind in flight (the F7 key). To the realistic
    /// one: the receiver is taken as having been on all along, its
    /// satellites found and its fix held, so the first fix comes one
    /// latency later and, till then, the last ideal report stands (as a
    /// realistic one, not fresh: nothing is sent on as new). To the ideal
    /// one: the truth from the next step. Either way the position moves by
    /// the receiver's error, a metre or two.
    pub fn set_mode(&mut self, mode: GpsMode) {
        if mode == self.mode {
            return;
        }
        self.mode = mode;
        self.on_the_way.clear();
        self.next_fix = 0.0;
        self.fresh_start = true;
        self.could_fix_since = None;
        self.recovered_at = None;
        for s in &mut self.satellites {
            s.seen_since = None;
        }
        self.held = self.last;
        self.last = GpsReading { realistic: mode == GpsMode::Realistic, fresh: false, ..self.last };
    }

    /// The latest report (for display).
    pub fn reading(&self) -> GpsReading {
        self.last
    }

    /// Start again with the sim, whose time starts again from zero: nothing
    /// on the way, and the satellites in view at the first fix taken as
    /// found already, as if the craft had stood there with its receiver on.
    pub fn reset(&mut self) {
        self.next_fix = 0.0;
        self.on_the_way.clear();
        self.fresh_start = true;
        self.could_fix_since = None;
        self.recovered_at = None;
        for s in &mut self.satellites {
            s.seen_since = None;
        }
        self.last = GpsReading { realistic: self.mode == GpsMode::Realistic, ..GpsReading::default() };
    }

    /// The report at sim time `time`, for the craft in `state` among `world`.
    pub fn update(&mut self, state: &State, world: &World, time: f64) -> GpsReading {
        if self.mode == GpsMode::Ideal {
            self.last = GpsReading::ideal(state);
            return self.last;
        }
        // Take a fix when one is due (a step late at most, as a receiver's
        // own clock is not the sim's).
        if time + 1e-9 >= self.next_fix {
            let taken = self.take_fix(state, world, time);
            self.on_the_way.push_back((time + LATENCY, taken));
            // On the beat, unless it has fallen behind (a reset, a pause).
            self.next_fix += 1.0 / RATE_HZ;
            if self.next_fix <= time {
                self.next_fix = time + 1.0 / RATE_HZ;
            }
        }
        self.last.fresh = false;
        while let Some(&(arrives, reading)) = self.on_the_way.front() {
            if arrives > time + 1e-9 {
                break;
            }
            self.on_the_way.pop_front();
            self.last = GpsReading { fresh: true, ..reading };
        }
        self.last
    }

    /// One fix, as the receiver works it out from what it sees at `time`.
    fn take_fix(&mut self, state: &State, world: &World, time: f64) -> GpsReading {
        let dt = 1.0 / RATE_HZ;
        let antenna = state.position + Vec3::Y * ANTENNA_UP;
        let mut used = Vec::with_capacity(self.satellites.len());
        let mut blocked = 0usize;
        for s in &mut self.satellites {
            let direction = s.direction(time);
            if world.ray_blocked(antenna, direction, SKY_REACH) {
                s.seen_since = None;
                blocked += 1;
                continue;
            }
            let since = *s.seen_since.get_or_insert(if self.fresh_start { f64::NEG_INFINITY } else { time });
            if time - since >= REACQUIRE - 1e-9 {
                used.push(direction);
            }
        }
        let start = std::mem::take(&mut self.fresh_start);
        let blocked_share = blocked as f32 / self.satellites.len() as f32;

        // The errors move on, whether there is a fix or not.
        let keep = (-dt / WANDER_TAU).exp();
        self.wander = self.wander * keep + self.rng.normal3() * (1.0 - keep * keep).sqrt();
        let keep = (-dt / MULTIPATH_TAU).exp();
        self.multipath = self.multipath * keep + self.rng.normal3() * (1.0 - keep * keep).sqrt();
        let noise = self.rng.normal3();
        let velocity_noise = self.rng.normal3();

        // 3D with five or more, or four well spread; 2D with three or four.
        let (three_d, two_d) = dilution(&used);
        let mut fix = match (used.len(), three_d, two_d) {
            (n, Some(_), _) if n >= 5 => GpsFix::Fix3d,
            (4, Some((h, v)), _) if h.hypot(v) < 6.0 => GpsFix::Fix3d,
            (n, _, Some(_)) if n >= 3 => GpsFix::Fix2d,
            _ => GpsFix::None,
        };
        // A fix lost comes back only after it could be had for a while.
        if self.held.fix == GpsFix::None && fix != GpsFix::None && !start {
            let since = *self.could_fix_since.get_or_insert(time);
            if time - since < REFIX - 1e-9 {
                fix = GpsFix::None;
            } else {
                self.could_fix_since = None;
                self.recovered_at = Some(time);
                // A new solution: the slow error is drawn afresh.
                self.wander = self.rng.normal3();
            }
        } else if fix == GpsFix::None {
            self.could_fix_since = None;
        }

        let reading = match fix {
            GpsFix::None => GpsReading {
                position: self.held.position,
                velocity: Vec3::ZERO,
                fix,
                satellites: used.len() as u8,
                eph: NO_FIX_ACCURACY,
                epv: NO_FIX_ACCURACY,
                fresh: false,
                realistic: true,
                error: self.held.error,
            },
            _ => {
                let (hdop, vdop) = match (fix, three_d, two_d) {
                    (GpsFix::Fix3d, Some(dop), _) => dop,
                    // Height held: say it is no better than three times
                    // what it was.
                    (_, _, Some(h)) => (h, 3.0 * self.open_sky.1),
                    _ => self.open_sky,
                };
                let settling = self.recovered_at.map_or(1.0, |at| {
                    1.0 + (RECOVERY_FACTOR - 1.0) * (-(time - at) / RECOVERY_TAU).exp() as f32
                });
                let across = settling * (hdop / self.open_sky.0) as f32;
                let up = settling * (vdop / self.open_sky.1) as f32;
                let multipath = MULTIPATH * blocked_share;
                let w = self.wander.as_vec3();
                let m = self.multipath.as_vec3();
                let n = noise.as_vec3();
                let error = Vec3::new(
                    across * (WANDER_ACROSS * w.x + NOISE_ACROSS * n.x) + multipath * m.x,
                    up * (WANDER_UP * w.y + NOISE_UP * n.y) + 1.5 * multipath * m.y,
                    across * (WANDER_ACROSS * w.z + NOISE_ACROSS * n.z) + multipath * m.z,
                );
                let v = velocity_noise.as_vec3();
                let velocity_error = Vec3::new(
                    across * VELOCITY_ACROSS * v.x,
                    up * VELOCITY_UP * v.y,
                    across * VELOCITY_ACROSS * v.z,
                ) * (1.0 + blocked_share);
                let sigma_across = (across * WANDER_ACROSS.hypot(NOISE_ACROSS)).hypot(multipath);
                let sigma_up = (up * WANDER_UP.hypot(NOISE_UP)).hypot(1.5 * multipath);
                let mut position = state.position + error;
                if fix == GpsFix::Fix2d {
                    position.y = self.held.position.y;
                }
                let error = position - state.position;
                GpsReading {
                    position,
                    velocity: state.velocity + velocity_error,
                    fix,
                    satellites: used.len() as u8,
                    // The standard deviation across, both axes together.
                    eph: sigma_across * std::f32::consts::SQRT_2,
                    epv: if fix == GpsFix::Fix3d { sigma_up } else { 3.0 * sigma_up },
                    fresh: false,
                    realistic: true,
                    error,
                }
            }
        };
        // Kept for when the fix goes: where it was last, and that it has gone.
        if fix != GpsFix::None {
            self.held = reading;
        }
        self.held.fix = fix;
        reading
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use glam::Quat;

    fn standing_at(position: Vec3) -> State {
        State { position, ..State::default() }
    }

    /// Fixes taken every tenth of a second for `seconds`, with the craft at
    /// `at(time)`.
    fn run(gps: &mut Gps, world: &World, seconds: f64, at: impl Fn(f64) -> Vec3) -> Vec<(f64, GpsReading)> {
        let mut out = Vec::new();
        for i in 0..(seconds * 1000.0) as u64 {
            let time = i as f64 * 0.001;
            let state = standing_at(at(time));
            let r = gps.update(&state, world, time);
            if r.fresh {
                out.push((time, r));
            }
        }
        out
    }

    #[test]
    fn ideal_is_the_truth_every_step() {
        let mut gps = Gps::new(GpsMode::Ideal);
        let world = World::flat_ground();
        let state = State {
            position: Vec3::new(3.0, 7.0, -2.0),
            velocity: Vec3::new(1.0, 0.5, -4.0),
            ..State::default()
        };
        let r = gps.update(&state, &world, 0.123);
        assert_eq!(r, GpsReading::ideal(&state));
        assert_eq!((r.position, r.velocity), (state.position, state.velocity));
        assert_eq!((r.fix, r.satellites, r.eph, r.epv), (GpsFix::Fix3d, 12, 0.3, 0.4));
        assert!(r.fresh && !r.realistic);
    }

    #[test]
    fn open_sky_errors_are_as_stated() {
        let world = World::flat_ground();
        let mut horizontal = Vec::new();
        let (mut up2, mut eph2, mut epv2, mut speed2, mut n) = (0.0f64, 0.0f64, 0.0f64, 0.0f64, 0.0f64);
        // Several receivers, each for an hour: many times the wander's
        // time constant.
        for seed in 1..=6u64 {
            let mut gps = Gps::with_seed(GpsMode::Realistic, seed);
            let state = standing_at(Vec3::new(0.0, 1.0, 0.0));
            let mut time = 0.0;
            for _ in 0..36_000 {
                // Straight to each fix: one in, one out, a tenth of a second apart.
                let r = gps.update(&state, &world, time);
                time += 0.1;
                if !r.fresh {
                    continue;
                }
                assert_eq!(r.fix, GpsFix::Fix3d);
                assert_eq!(r.satellites as usize, SATELLITES);
                let e = r.position - state.position;
                horizontal.push(e.x.hypot(e.z) as f64);
                up2 += (e.y as f64).powi(2);
                speed2 += r.velocity.length_squared() as f64;
                eph2 += (r.eph as f64).powi(2);
                epv2 += (r.epv as f64).powi(2);
                n += 1.0;
            }
        }
        horizontal.sort_by(f64::total_cmp);
        let cep = horizontal[horizontal.len() / 2];
        let drms = (horizontal.iter().map(|h| h * h).sum::<f64>() / n).sqrt();
        let up = (up2 / n).sqrt();
        println!("CEP {cep:.2} m, DRMS {drms:.2} m, up {up:.2} m, eph {:.2}, epv {:.2}, speed noise {:.3}",
            (eph2 / n).sqrt(), (epv2 / n).sqrt(), (speed2 / n).sqrt());
        // About 1.4 m CEP: within the 1 to 2.5 m of the receivers modelled.
        assert!((1.0..2.0).contains(&cep), "CEP {cep} m");
        assert!((1.5..3.5).contains(&up), "vertical {up} m");
        assert!(up > 1.3 * drms / std::f64::consts::SQRT_2, "worse up than across");
        // What it says of itself is what it does.
        let eph = (eph2 / n).sqrt();
        let epv = (epv2 / n).sqrt();
        assert!((eph / drms - 1.0).abs() < 0.25, "eph {eph}, error {drms}");
        assert!((epv / up - 1.0).abs() < 0.25, "epv {epv}, error {up}");
        let speed = (speed2 / n).sqrt();
        assert!((0.05..0.2).contains(&speed), "velocity noise {speed}");
    }

    #[test]
    fn the_error_wanders_slowly() {
        let world = World::flat_ground();
        let mut gps = Gps::with_seed(GpsMode::Realistic, 3);
        let fixes = run(&mut gps, &world, 20.0, |_| Vec3::ZERO);
        // Ten a second, each 120 ms late.
        assert!((198..=201).contains(&fixes.len()), "{} fixes", fixes.len());
        assert!((fixes[0].0 - LATENCY).abs() < 0.0015, "first at {}", fixes[0].0);
        // From one to the next it hardly moves.
        let jumps: Vec<f32> = fixes.windows(2).map(|w| (w[1].1.position - w[0].1.position).length()).collect();
        let mean = jumps.iter().sum::<f32>() / jumps.len() as f32;
        assert!(mean < 0.6, "jumps {mean} m between fixes");
    }

    /// Switched in flight (F7): a 3D fix throughout, the first realistic
    /// one a latency later, and the truth again at once on the way back.
    #[test]
    fn switches_in_flight_without_losing_the_fix() {
        let world = World::flat_ground();
        let mut gps = Gps::with_seed(GpsMode::Ideal, 5);
        let at = |t: f64| standing_at(Vec3::new(2.0 * t as f32, 20.0, 0.0));
        let mut time = 0.0;
        for _ in 0..3000 {
            gps.update(&at(time), &world, time);
            time += 0.001;
        }
        gps.set_mode(GpsMode::Realistic);
        assert_eq!(gps.mode(), GpsMode::Realistic);
        let mut first = None;
        for _ in 0..3000 {
            let r = gps.update(&at(time), &world, time);
            assert!(r.realistic);
            assert_eq!(r.fix, GpsFix::Fix3d, "at {time}");
            if r.fresh {
                first.get_or_insert(time);
                assert!(r.error.length() < 6.0, "{:?}", r.error);
            }
            time += 0.001;
        }
        let first = first.expect("a fresh fix") - 3.0;
        assert!((LATENCY - 0.002..LATENCY + 0.002).contains(&first), "first after {first} s");
        gps.set_mode(GpsMode::Ideal);
        let r = gps.update(&at(time), &world, time);
        assert_eq!(r, GpsReading::ideal(&at(time)));
    }

    /// The same seed and the same flight give the same readings.
    #[test]
    fn runs_repeat() {
        let world = World::flat_ground();
        let path = |t: f64| Vec3::new(t as f32, 5.0, 0.0);
        let a = run(&mut Gps::with_seed(GpsMode::Realistic, 9), &world, 5.0, path);
        let b = run(&mut Gps::with_seed(GpsMode::Realistic, 9), &world, 5.0, path);
        let c = run(&mut Gps::with_seed(GpsMode::Realistic, 10), &world, 5.0, path);
        assert_eq!(a, b);
        assert_ne!(a, c);
    }

    /// A flat roof 6 m up over the square from -30 to 30 m.
    fn under_a_roof() -> World {
        let mut world = World::flat_ground();
        world.add_box(Vec3::new(0.0, 6.0, 0.0), Quat::IDENTITY, Vec3::new(60.0, 0.5, 60.0));
        world
    }

    #[test]
    fn under_a_roof_the_fix_is_lost_and_comes_back_after_a_moment() {
        let world = under_a_roof();
        let mut gps = Gps::with_seed(GpsMode::Realistic, 5);
        // Out in the open, then under the middle of the roof from 5 s to
        // 15 s, then out again.
        let out = Vec3::new(200.0, 2.0, 0.0);
        let under = Vec3::new(0.0, 2.0, 0.0);
        let fixes = run(&mut gps, &world, 30.0, |t| if (5.0..15.0).contains(&t) { under } else { out });
        let at = |t: f64| fixes.iter().rev().find(|(time, _)| *time <= t).unwrap().1;
        assert_eq!(at(4.9).fix, GpsFix::Fix3d);
        // Lost within a fix and its latency of going in.
        let lost = fixes.iter().find(|(t, r)| *t > 5.0 && r.fix == GpsFix::None).unwrap().0;
        assert!(lost - 5.0 <= 1.0 / RATE_HZ + LATENCY + 0.002, "lost after {} s", lost - 5.0);
        let under_roof = at(14.0);
        assert_eq!((under_roof.fix, under_roof.satellites), (GpsFix::None, 0));
        assert!(under_roof.eph > 50.0);
        // Out again: back only after the satellites are found again and
        // the fix is worked out, a second or two.
        let back = fixes.iter().find(|(t, r)| *t > 15.0 && r.fix == GpsFix::Fix3d).unwrap().0;
        let delay = back - 15.0;
        println!("fix lost {:.2} s after going under, back {delay:.2} s after coming out", lost - 5.0);
        assert!((REACQUIRE + REFIX..REACQUIRE + REFIX + 0.5).contains(&delay), "back after {delay} s");
        // At first it says it is worse than usual, then settles.
        let first = at(back + 0.01);
        let later = at(29.9);
        assert!(first.eph > 1.5 * later.eph, "eph {} then {}", first.eph, later.eph);
    }

    #[test]
    fn even_a_short_dip_under_cover_loses_the_fix() {
        // In and out within half a second: the fix still goes, and still
        // takes its time to come back.
        let world = under_a_roof();
        let mut gps = Gps::with_seed(GpsMode::Realistic, 6);
        let fixes = run(&mut gps, &world, 6.0, |t| {
            if (2.0..2.5).contains(&t) { Vec3::new(0.0, 2.0, 0.0) } else { Vec3::new(100.0, 2.0, 0.0) }
        });
        assert!(fixes.iter().any(|(t, r)| (2.0..3.0).contains(t) && r.fix == GpsFix::None));
        assert!(fixes.iter().all(|(t, r)| !(2.7..4.4).contains(t) || r.fix == GpsFix::None));
        assert_eq!(fixes.last().unwrap().1.fix, GpsFix::Fix3d);
    }

    #[test]
    fn inside_a_box_there_is_no_fix_from_the_start() {
        let mut world = World::flat_ground();
        world.add_box(Vec3::new(0.0, 6.0, 0.0), Quat::IDENTITY, Vec3::new(20.0, 0.5, 20.0));
        for (x, z, w, d) in [(10.0, 0.0, 0.5, 20.0), (-10.0, 0.0, 0.5, 20.0), (0.0, 10.0, 20.0, 0.5), (0.0, -10.0, 20.0, 0.5)] {
            world.add_box(Vec3::new(x, 3.0, z), Quat::IDENTITY, Vec3::new(w, 6.0, d));
        }
        let mut gps = Gps::with_seed(GpsMode::Realistic, 7);
        let fixes = run(&mut gps, &world, 3.0, |_| Vec3::new(0.0, 1.0, 0.0));
        assert!(!fixes.is_empty());
        assert!(fixes.iter().all(|(_, r)| r.fix == GpsFix::None && r.satellites == 0));
    }

    #[test]
    fn beside_a_tall_wall_fewer_satellites_and_worse_accuracy() {
        // A wall 60 m high and long just south of the craft: the southern
        // half of the sky, low down, is gone.
        let mut world = World::flat_ground();
        world.add_box(Vec3::new(0.0, 30.0, 4.0), Quat::IDENTITY, Vec3::new(200.0, 60.0, 1.0));
        let mut open = Gps::with_seed(GpsMode::Realistic, 8);
        let mut walled = Gps::with_seed(GpsMode::Realistic, 8);
        let a = run(&mut open, &World::flat_ground(), 5.0, |_| Vec3::new(0.0, 1.0, 0.0));
        let b = run(&mut walled, &world, 5.0, |_| Vec3::new(0.0, 1.0, 0.0));
        let (a, b) = (a.last().unwrap().1, b.last().unwrap().1);
        println!("open sky {} satellites eph {:.2}; by the wall {} eph {:.2}", a.satellites, a.eph, b.satellites, b.eph);
        assert!(b.satellites < a.satellites && b.satellites >= 5);
        assert!(b.eph > 1.3 * a.eph);
    }

    #[test]
    fn dilution_of_precision_is_as_expected() {
        // Four satellites, one overhead and three spread round low down:
        // the textbook good geometry.
        let el = 20f32.to_radians();
        let mut d = vec![Vec3::Y];
        for k in 0..3 {
            let az = k as f32 * std::f32::consts::TAU / 3.0;
            d.push(Vec3::new(az.sin() * el.cos(), el.sin(), -az.cos() * el.cos()));
        }
        let (three, two) = dilution(&d);
        let (h, v) = three.unwrap();
        assert!((1.0..2.0).contains(&h) && (1.0..3.0).contains(&v), "hdop {h}, vdop {v}");
        assert!(two.is_some());
        // All in one direction: no fix.
        let bunched = vec![Vec3::Y; 6];
        assert!(dilution(&bunched).0.is_none());
    }
}
