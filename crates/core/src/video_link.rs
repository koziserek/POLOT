//! A digital FPV video link, as a DJI O3, Walksnail Avatar or HDZero-class
//! system on 5.8 GHz delivers it: what reaches the pilot standing at the
//! home point, worked out from a link budget, and what the system does
//! with what reaches it (the bitrate it picks, the packets it loses, when
//! it gives up and when it finds the craft again).
//!
//! Assumptions, chosen to land where such systems are flown in practice
//! (several km in the open, gone behind a big wall or in a tunnel):
//! - 5.8 GHz, 27 dBm (500 mW) into a 2 dBi antenna on the craft, a 2 dBi
//!   antenna on the goggles, 2 dB lost in cables and the pilot's body;
//! - the lowest rate still decodes at -95 dBm (sensitivity), the link is
//!   dropped below it and taken up again 2 dB above it after 0.8 s;
//! - free-space loss, plus the plane-earth (two-ray) loss once the craft is
//!   low and far enough for the ground reflection to cancel the direct ray;
//! - every solid surface the line of sight passes through costs 12 dB (a
//!   wall, entered and left, about 24 dB; a building or a hill far more);
//! - slow fading (shadowing) of 2 dB around that, changing over half a second.
//!
//! With these, in the open, at 50 m up: 25 Mbit/s to about 800 m, a few
//! Mbit/s at 2-4 km, lost at about 6.5 km.

use crate::world::World;
use glam::Vec3;

/// Speed of light, m/s.
const C: f32 = 299_792_458.0;

/// What a link is made of: the radios at either end and what is in between.
#[derive(Clone, Debug)]
pub struct LinkBudget {
    pub frequency_hz: f32,
    /// Transmitter power on the craft, dBm.
    pub tx_dbm: f32,
    pub tx_gain_dbi: f32,
    pub rx_gain_dbi: f32,
    /// Cables, connectors, polarisation, the pilot's body, dB.
    pub misc_loss_db: f32,
    /// The weakest signal the lowest rate still decodes, dBm.
    pub sensitivity_dbm: f32,
    /// Lost at each solid surface on the line of sight, dB.
    pub surface_loss_db: f32,
    /// Surfaces counted at most (beyond them the link is long gone).
    pub max_surfaces: u32,
    /// Height of the goggles' antenna over the home point, m.
    pub home_antenna_m: f32,
}

impl Default for LinkBudget {
    fn default() -> Self {
        Self {
            frequency_hz: 5.8e9,
            tx_dbm: 27.0,
            tx_gain_dbi: 2.0,
            rx_gain_dbi: 2.0,
            misc_loss_db: 2.0,
            sensitivity_dbm: -95.0,
            surface_loss_db: 12.0,
            max_surfaces: 8,
            home_antenna_m: 1.5,
        }
    }
}

/// Free-space path loss over `distance_m` at `frequency_hz`, dB.
pub fn free_space_loss_db(distance_m: f32, frequency_hz: f32) -> f32 {
    let d = distance_m.max(1.0);
    20.0 * (4.0 * std::f32::consts::PI * d * frequency_hz / C).log10()
}

/// The plane-earth loss on top of free space: beyond the distance where the
/// ray reflected off the ground starts to cancel the direct one
/// (4 pi h1 h2 / wavelength), the signal falls with the fourth power of
/// distance instead of the square, dB. Heights over the ground, m.
pub fn ground_loss_db(distance_m: f32, height_a_m: f32, height_b_m: f32, frequency_hz: f32) -> f32 {
    let wavelength = C / frequency_hz;
    let crossover = 4.0 * std::f32::consts::PI * height_a_m.max(0.1) * height_b_m.max(0.1) / wavelength;
    (20.0 * (distance_m / crossover).log10()).max(0.0)
}

impl LinkBudget {
    /// Received signal, dBm, over `distance_m`, through `surfaces` solid
    /// surfaces, with the two antennas `height_a_m` and `height_b_m` over
    /// the ground (no fading).
    pub fn received_dbm(&self, distance_m: f32, surfaces: u32, height_a_m: f32, height_b_m: f32) -> f32 {
        self.tx_dbm + self.tx_gain_dbi + self.rx_gain_dbi
            - self.misc_loss_db
            - free_space_loss_db(distance_m, self.frequency_hz)
            - ground_loss_db(distance_m, height_a_m, height_b_m, self.frequency_hz)
            - surfaces.min(self.max_surfaces) as f32 * self.surface_loss_db
    }

    /// The signal from a craft at `craft` to goggles at the home point
    /// `home` (on the ground; the antenna is `home_antenna_m` above it),
    /// through `world`: dBm, and the surfaces in the way.
    pub fn signal_in(&self, world: &World, craft: Vec3, home: Vec3) -> (f32, u32) {
        let antenna = home + Vec3::Y * self.home_antenna_m;
        let surfaces = world.surfaces_between(craft, antenna, self.max_surfaces);
        // Height over whatever is below; far up (or nothing below): no
        // ground term to speak of.
        let above = |p: Vec3| world.clearance_below(p, 2000.0).unwrap_or(2000.0);
        let dbm = self.received_dbm(craft.distance(antenna), surfaces, above(craft), above(antenna));
        (dbm, surfaces)
    }
}

/// Encoder bitrates the link steps through, kbit/s, highest first.
pub const BITRATES_KBPS: [u32; 6] = [25_000, 15_000, 8_000, 4_000, 2_000, 1_000];
/// The margin over the sensitivity (dB) each of `BITRATES_KBPS` needs.
/// Like the modulation and coding a real system picks for its signal.
pub const BITRATE_MARGINS_DB: [f32; 6] = [18.0, 14.0, 10.0, 6.0, 3.0, f32::NEG_INFINITY];

/// What a link with `margin_db` over the sensitivity carries.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Grade {
    /// Index into `BITRATES_KBPS`.
    pub tier: usize,
    /// Chance a packet is lost, after the system's own error correction.
    pub loss: f32,
    /// Mean length of a run of lost packets.
    pub burst: f32,
    /// Latency added by the air link, ms: retries take longer on a poor one.
    pub latency_ms: f32,
}

/// Latency over a clean link, ms (what the air adds; the encoder, the
/// network and the decoder add theirs).
pub const BASE_LATENCY_MS: f32 = 5.0;
/// Added at the edge of the range, ms.
pub const EDGE_LATENCY_MS: f32 = 40.0;

pub fn grade(margin_db: f32) -> Grade {
    let tier = BITRATE_MARGINS_DB.iter().position(|&m| margin_db >= m).unwrap_or(BITRATES_KBPS.len() - 1);
    // Forward error correction hides everything until the last few dB,
    // then losses climb fast, and come in longer runs.
    let loss = if margin_db >= 8.0 { 0.0 } else { (0.3 * (-margin_db.max(0.0) / 2.0).exp()).min(0.3) };
    let poor = ((10.0 - margin_db) / 10.0).clamp(0.0, 1.0);
    Grade {
        tier,
        loss,
        burst: 2.0 + 6.0 * poor,
        latency_ms: BASE_LATENCY_MS + EDGE_LATENCY_MS * poor,
    }
}

/// Where the link is.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Phase {
    Up,
    /// Below the sensitivity: nothing gets through.
    Lost,
    /// The signal is back; the receiver is locking on again (s left).
    Reacquiring(f32),
}

/// Margin over the sensitivity the link needs back before it is taken up
/// again, dB, and for how long, s.
pub const REACQUIRE_MARGIN_DB: f32 = 2.0;
pub const REACQUIRE_S: f32 = 0.8;
/// A higher bitrate is only stepped up to after the margin for it has
/// held this much longer, dB, for this long, s. Down is at once.
pub const STEP_UP_HYSTERESIS_DB: f32 = 2.0;
pub const STEP_UP_HOLD_S: f32 = 2.0;
/// Shadowing: how much the signal wanders, dB, and how fast, s.
pub const FADE_SIGMA_DB: f32 = 2.0;
pub const FADE_TIME_S: f32 = 0.5;

/// The link as time goes by: fading, the bitrate stepped down and back up,
/// lost and found again, and which packets get through.
#[derive(Clone, Debug)]
pub struct Link {
    pub budget: LinkBudget,
    pub phase: Phase,
    /// The signal received now, with fading, dBm.
    pub signal_dbm: f32,
    /// The bitrate tier in use (index into `BITRATES_KBPS`).
    pub tier: usize,
    pub grade: Grade,
    fade_db: f32,
    up_for: f32,
    /// In a run of lost packets (Gilbert-Elliott).
    bad: bool,
    rng: u64,
    /// Bumped each time the link is taken up again: the picture must
    /// restart from a keyframe.
    pub reacquired: u32,
}

impl Link {
    pub fn new(budget: LinkBudget, seed: u64) -> Self {
        Self {
            budget,
            phase: Phase::Up,
            signal_dbm: 0.0,
            tier: 0,
            grade: grade(100.0),
            fade_db: 0.0,
            up_for: 0.0,
            bad: false,
            rng: seed | 1,
            reacquired: 0,
        }
    }

    pub fn margin_db(&self) -> f32 {
        self.signal_dbm - self.budget.sensitivity_dbm
    }

    pub fn bitrate_kbps(&self) -> u32 {
        BITRATES_KBPS[self.tier]
    }

    pub fn is_up(&self) -> bool {
        self.phase == Phase::Up
    }

    fn uniform(&mut self) -> f32 {
        // xorshift64*
        self.rng ^= self.rng >> 12;
        self.rng ^= self.rng << 25;
        self.rng ^= self.rng >> 27;
        (self.rng.wrapping_mul(0x2545_f491_4f6c_dd1d) >> 40) as f32 / (1u64 << 24) as f32
    }

    fn gaussian(&mut self) -> f32 {
        let u = self.uniform().max(1e-7);
        let v = self.uniform();
        (-2.0 * u.ln()).sqrt() * (std::f32::consts::TAU * v).cos()
    }

    /// Move on by `dt` seconds with `path_dbm` the signal before fading.
    pub fn advance(&mut self, dt: f32, path_dbm: f32, fading: bool) {
        if fading {
            // First-order (Ornstein-Uhlenbeck) wander of FADE_SIGMA_DB.
            let a = (-dt / FADE_TIME_S).exp();
            self.fade_db = a * self.fade_db + (1.0 - a * a).sqrt() * FADE_SIGMA_DB * self.gaussian();
        } else {
            self.fade_db = 0.0;
        }
        self.signal_dbm = path_dbm + self.fade_db;
        let margin = self.margin_db();
        self.phase = match self.phase {
            Phase::Up | Phase::Reacquiring(_) if margin < 0.0 => Phase::Lost,
            Phase::Lost if margin >= REACQUIRE_MARGIN_DB => Phase::Reacquiring(REACQUIRE_S),
            Phase::Reacquiring(_) if margin < REACQUIRE_MARGIN_DB => Phase::Lost,
            Phase::Reacquiring(left) if left - dt <= 0.0 => {
                self.reacquired += 1;
                // Locked on again: from the bitrate the signal allows now.
                self.tier = grade(margin).tier;
                self.up_for = 0.0;
                Phase::Up
            }
            Phase::Reacquiring(left) => Phase::Reacquiring(left - dt),
            other => other,
        };
        self.grade = grade(margin);
        if self.grade.tier > self.tier {
            self.tier = self.grade.tier;
            self.up_for = 0.0;
        } else if self.grade.tier < self.tier
            && margin >= BITRATE_MARGINS_DB[self.tier - 1] + STEP_UP_HYSTERESIS_DB
        {
            self.up_for += dt;
            if self.up_for >= STEP_UP_HOLD_S {
                self.tier -= 1;
                self.up_for = 0.0;
            }
        } else {
            self.up_for = 0.0;
        }
    }

    /// Whether the next packet is lost: always while the link is down, else
    /// in runs (a two-state Gilbert-Elliott channel) averaging `grade.loss`.
    pub fn drop_packet(&mut self) -> bool {
        if !self.is_up() {
            return true;
        }
        let p = self.grade.loss;
        if p <= 0.0 {
            self.bad = false;
            return false;
        }
        let burst = self.grade.burst.max(1.0);
        // Leave a run with 1/burst; enter one so that the time spent in
        // runs is p of all.
        let enter = (p / (burst * (1.0 - p))).min(1.0);
        let r = self.uniform();
        self.bad = if self.bad { r >= 1.0 / burst } else { r < enter };
        self.bad
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use glam::Quat;

    fn open(budget: &LinkBudget, d: f32) -> f32 {
        budget.received_dbm(d, 0, 50.0, 1.5)
    }

    #[test]
    fn free_space_loss_at_5_8_ghz() {
        // 20 log10(4 pi d f / c): 107.7 dB at 1 km.
        assert!((free_space_loss_db(1000.0, 5.8e9) - 107.7).abs() < 0.1);
        assert!((free_space_loss_db(2000.0, 5.8e9) - free_space_loss_db(1000.0, 5.8e9) - 6.02).abs() < 0.01);
    }

    #[test]
    fn range_in_the_open_is_several_km() {
        let b = LinkBudget::default();
        let margin = |d| open(&b, d) - b.sensitivity_dbm;
        assert_eq!(grade(margin(300.0)).tier, 0, "full rate close by");
        assert!(margin(500.0) >= BITRATE_MARGINS_DB[0]);
        assert!(margin(2000.0) > 3.0 && margin(2000.0) < 18.0, "{}", margin(2000.0));
        assert!(margin(5000.0) > 0.0, "still up at 5 km: {}", margin(5000.0));
        assert!(margin(9000.0) < 0.0, "gone at 9 km: {}", margin(9000.0));
        assert_eq!(grade(margin(300.0)).loss, 0.0);
    }

    #[test]
    fn low_and_far_loses_to_the_ground() {
        let b = LinkBudget::default();
        // At 2 m and 1.5 m the reflection cancels from ~730 m on.
        assert_eq!(ground_loss_db(500.0, 2.0, 1.5, 5.8e9), 0.0);
        let low = b.received_dbm(2000.0, 0, 2.0, 1.5);
        let high = b.received_dbm(2000.0, 0, 50.0, 1.5);
        assert!(high - low > 8.0, "{high} {low}");
    }

    #[test]
    fn a_wall_costs_tens_of_db_and_a_building_the_link() {
        let mut world = World::flat_ground();
        // A wall 20 m high, 1 m thick, 100 m from home, across the line.
        world.add_box(Vec3::new(0.0, 10.0, -100.0), Quat::IDENTITY, Vec3::new(200.0, 20.0, 1.0));
        let b = LinkBudget::default();
        let home = Vec3::ZERO;
        let (clear, n0) = b.signal_in(&world, Vec3::new(0.0, 100.0, -300.0), home);
        let (behind, n2) = b.signal_in(&world, Vec3::new(0.0, 5.0, -300.0), home);
        assert_eq!(n0, 0);
        assert_eq!(n2, 2);
        assert!(clear - behind > 20.0, "{clear} {behind}");
        // Behind a wall the bitrate drops; behind two buildings it is gone.
        world.add_box(Vec3::new(0.0, 10.0, -150.0), Quat::IDENTITY, Vec3::new(200.0, 20.0, 10.0));
        world.add_box(Vec3::new(0.0, 10.0, -200.0), Quat::IDENTITY, Vec3::new(200.0, 20.0, 10.0));
        let (gone, n6) = b.signal_in(&world, Vec3::new(0.0, 5.0, -300.0), home);
        assert_eq!(n6, 6);
        assert!(gone < b.sensitivity_dbm, "{gone}");
        assert!(grade(behind - b.sensitivity_dbm).tier > 0);
    }

    #[test]
    fn grade_falls_off_with_the_margin() {
        let mut last = grade(30.0);
        assert_eq!(last, Grade { tier: 0, loss: 0.0, burst: 2.0, latency_ms: BASE_LATENCY_MS });
        for m in (0..30).rev() {
            let g = grade(m as f32);
            assert!(g.tier >= last.tier && g.loss >= last.loss && g.latency_ms >= last.latency_ms);
            last = g;
        }
        assert_eq!(last.tier, BITRATES_KBPS.len() - 1);
        assert!(last.loss > 0.2 && last.loss <= 0.3);
        assert!(grade(4.0).loss > 0.01 && grade(4.0).loss < 0.1);
    }

    #[test]
    fn steps_down_at_once_up_after_a_while_and_drops_and_reacquires() {
        let b = LinkBudget::default();
        let s = b.sensitivity_dbm;
        let mut link = Link::new(b, 7);
        link.advance(0.05, s + 30.0, false);
        assert_eq!((link.phase, link.tier), (Phase::Up, 0));
        link.advance(0.05, s + 7.0, false);
        assert_eq!(link.bitrate_kbps(), 4_000, "down at once");
        // Back to plenty: one tier up per STEP_UP_HOLD_S.
        for _ in 0..30 {
            link.advance(0.05, s + 30.0, false);
        }
        assert_eq!(link.bitrate_kbps(), 4_000, "not yet");
        for _ in 0..20 {
            link.advance(0.05, s + 30.0, false);
        }
        assert_eq!(link.bitrate_kbps(), 8_000, "one step after 2 s");
        // Below the sensitivity: lost, every packet with it.
        link.advance(0.05, s - 1.0, false);
        assert_eq!(link.phase, Phase::Lost);
        assert!(link.drop_packet());
        // Barely back is not enough; 2 dB back for 0.8 s is, with a keyframe.
        link.advance(0.05, s + 1.0, false);
        assert_eq!(link.phase, Phase::Lost);
        let before = link.reacquired;
        let mut steps = 0;
        while !link.is_up() && steps < 100 {
            link.advance(0.05, s + 5.0, false);
            steps += 1;
        }
        // One step to notice the signal, then REACQUIRE_S.
        assert!((17..=18).contains(&steps), "{steps}");
        assert_eq!(link.reacquired, before + 1);
        assert_eq!(link.bitrate_kbps(), 2_000);
    }

    #[test]
    fn packet_loss_matches_the_grade_and_comes_in_runs() {
        let b = LinkBudget::default();
        let s = b.sensitivity_dbm;
        let mut link = Link::new(b, 42);
        link.advance(0.05, s + 2.0, false);
        let p = link.grade.loss;
        let n = 200_000;
        let (mut lost, mut runs, mut was) = (0, 0, false);
        for _ in 0..n {
            let d = link.drop_packet();
            lost += d as u32;
            runs += (d && !was) as u32;
            was = d;
        }
        let rate = lost as f32 / n as f32;
        assert!((rate - p).abs() < 0.2 * p, "{rate} vs {p}");
        let mean_run = lost as f32 / runs as f32;
        assert!((mean_run - link.grade.burst).abs() < 0.5, "{mean_run}");
        // Clean link: nothing lost.
        link.advance(0.05, s + 20.0, false);
        assert!((0..10_000).all(|_| !link.drop_packet()));
    }

    #[test]
    fn fading_wanders_about_two_db() {
        let b = LinkBudget::default();
        let mut link = Link::new(b, 3);
        let (mut sum, mut sq, n) = (0.0f64, 0.0f64, 20_000);
        for _ in 0..n {
            link.advance(0.05, -60.0, true);
            let f = (link.signal_dbm + 60.0) as f64;
            sum += f;
            sq += f * f;
        }
        let mean = sum / n as f64;
        let sd = (sq / n as f64 - mean * mean).sqrt();
        assert!(mean.abs() < 0.3 && (sd - 2.0).abs() < 0.3, "{mean} {sd}");
    }
}
