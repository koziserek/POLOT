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
//! Mbit/s at 2-4 km, the picture unbroken to about 3.3 km
//! (`LinkBudget::range_m`) and the last of it lost at about 6.5 km
//! (`LinkBudget::last_contact_m`), the fading breaking it up in between.
//! The last contact is between what the makers give for their systems with
//! stock antennas in the open: DJI's O3 air unit 10 km at the FCC's power
//! (under 33 dBm radiated) and 2 km at Europe's (under 14 dBm), Walksnail's
//! Avatar HD 4 km.
//!
//! Other radios, as `PRESETS` (`LinkBudget::preset`): the same stock
//! antennas at Europe's 25 mW (unbroken to about 0.7 km, lost at about
//! 1.5 km), and a long range setup of 1 W with a directional antenna of
//! 10 dBi aimed at the craft from the ground (about 11.6 km and 20 km, the
//! latter as Walksnail claims for its 2 W Avatar GT). Low down all of them
//! reach less: at 2 m up the last contact is at 1, 2 and 4 km, the
//! ground's reflection cancelling the signal. Behind a building (two walls)
//! the stock link is gone beyond about 400 m. The range is what the signal
//! allows, never a distance cut off: each wall costs every preset the same,
//! so the long range setup goes further behind a building, not through any
//! number of them.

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

/// The radios the link can be made of, by the names the command line
/// (`--video-range=`) and the start screen use, and what each is.
pub const PRESETS: [(&str, &str); 3] = [
    ("low", "25 mW, stock antennas (Europe's limit)"),
    ("stock", "500 mW, stock antennas"),
    ("long", "1 W, a 10 dBi patch aimed from the ground"),
];
/// The preset `LinkBudget::default` is.
pub const DEFAULT_PRESET: &str = "stock";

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
    /// One of `PRESETS` by name: its power and antennas, the rest as the
    /// default.
    pub fn preset(name: &str) -> Option<Self> {
        let stock = Self::default();
        match name {
            "low" => Some(Self { tx_dbm: 14.0, ..stock }),
            "stock" => Some(stock),
            "long" => Some(Self { tx_dbm: 30.0, rx_gain_dbi: 10.0, ..stock }),
            _ => None,
        }
    }

    /// How far the link carries video without a break, in the open with
    /// the craft `height_m` over flat ground (no walls), m: to where the
    /// signal is `CONTINUOUS_MARGIN_DB` above the sensitivity, which the
    /// fading seldom uses up. This is the range to quote. Further out the
    /// picture comes and goes, up to `last_contact_m`.
    pub fn range_m(&self, height_m: f32) -> f32 {
        self.reach_m(height_m, CONTINUOUS_MARGIN_DB)
    }

    /// The furthest anything gets through at all, in the open with the
    /// craft `height_m` over flat ground, m: where the signal without its
    /// fading falls to the sensitivity. There the fading has the link down
    /// most of the time.
    pub fn last_contact_m(&self, height_m: f32) -> f32 {
        self.reach_m(height_m, 0.0)
    }

    /// The distance at which the signal in the open, without fading, is
    /// `margin_db` over the sensitivity, m.
    fn reach_m(&self, height_m: f32, margin_db: f32) -> f32 {
        let (mut near, mut far) = (1.0f32, 200_000.0f32);
        for _ in 0..60 {
            let mid = (near * far).sqrt();
            if self.received_dbm(mid, 0, height_m, self.home_antenna_m) >= self.sensitivity_dbm + margin_db {
                near = mid;
            } else {
                far = mid;
            }
        }
        near
    }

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
        // Height over whatever is below, water as much as land (it
        // reflects as well); far up (or nothing below): no ground term to
        // speak of.
        let above = |p: Vec3| world.look(p, Vec3::NEG_Y, 2000.0).map_or(2000.0, |seen| seen.distance);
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
/// The margin over the sensitivity at which video is as good as
/// continuous, dB: three times the fading, which then leaves the link up
/// 98 % of the time, dropping for a second about once a minute. With 1 dB
/// it is up 7 % of the time, with 3 dB half of it.
pub const CONTINUOUS_MARGIN_DB: f32 = 3.0 * FADE_SIGMA_DB;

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
    /// An ideal link (`set_ideal`): the signal is still worked out, for
    /// showing, but nothing is made of it.
    ideal: bool,
    /// What the craft's own transmitter or antenna has lost to damage, dB:
    /// taken off the signal whatever the path. 0 for a whole one.
    pub penalty_db: f32,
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
            ideal: false,
            penalty_db: 0.0,
        }
    }

    /// An ideal link (true): up whatever the distance and the walls, at the
    /// highest bitrate, losing nothing, with the base latency. False: the
    /// budget decides again, from the next `advance` on. A link that was
    /// down comes up at once, from a keyframe.
    pub fn set_ideal(&mut self, on: bool) {
        if on && !self.ideal && !self.is_up() {
            self.reacquired += 1;
        }
        self.ideal = on;
        if on {
            self.phase = Phase::Up;
            self.tier = 0;
            self.up_for = 0.0;
            self.bad = false;
            self.grade = grade(f32::INFINITY);
        }
    }

    pub fn is_ideal(&self) -> bool {
        self.ideal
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
        self.signal_dbm = path_dbm + self.fade_db - self.penalty_db;
        if self.ideal {
            return;
        }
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
    fn presets_reach_as_the_systems_they_stand_for() {
        let km = |name: &str| LinkBudget::preset(name).unwrap().last_contact_m(50.0) / 1000.0;
        assert_eq!(LinkBudget::preset(DEFAULT_PRESET).unwrap().tx_dbm, LinkBudget::default().tx_dbm);
        assert!(PRESETS.iter().all(|(n, _)| LinkBudget::preset(n).is_some()));
        assert!(LinkBudget::preset("far").is_none());
        let (low, stock, long) = (km("low"), km("stock"), km("long"));
        // DJI O3 in Europe 2 km, Walksnail Avatar HD 4 km, O3 at the FCC's
        // power 10 km, Walksnail's 2 W Avatar GT 20 km.
        assert!((1.0..2.0).contains(&low), "{low}");
        assert!((5.0..8.0).contains(&stock), "{stock}");
        assert!((12.0..25.0).contains(&long), "{long}");
        // Low down the ground takes its share.
        assert!(LinkBudget::default().last_contact_m(2.0) < 0.5 * stock * 1000.0);
        // Behind a building (two walls) 300 m away the stock link is barely
        // up, the low one gone, the long range one still at a few Mbit/s.
        let behind = |n: &str| {
            let b = LinkBudget::preset(n).unwrap();
            b.received_dbm(300.0, 2, 50.0, 1.5) - b.sensitivity_dbm
        };
        assert!(behind("stock") > 0.0 && behind("stock") < 6.0, "{}", behind("stock"));
        assert!(behind("low") < 0.0, "{}", behind("low"));
        assert_eq!(grade(behind("long")).tier, 2, "{}", behind("long"));
    }

    #[test]
    fn the_range_given_is_as_far_as_the_picture_holds() {
        // 0.73, 3.27 and 11.6 km at 50 m up, where the last contact is at
        // 1.46, 6.52 and 20.5 km.
        for (name, km, last_km) in [("low", 0.73, 1.46), ("stock", 3.27, 6.52), ("long", 11.6, 20.5)] {
            let b = LinkBudget::preset(name).unwrap();
            let (range, last) = (b.range_m(50.0), b.last_contact_m(50.0));
            assert!((range / 1000.0 / km - 1.0).abs() < 0.01, "{name}: {range} m");
            assert!((last / 1000.0 / last_km - 1.0).abs() < 0.01, "{name}: {last} m");
            // At the range given the signal is three times the fading
            // over the sensitivity; at the last contact, on it.
            let margin = |d: f32| b.received_dbm(d, 0, 50.0, b.home_antenna_m) - b.sensitivity_dbm;
            assert!((margin(range) - 3.0 * FADE_SIGMA_DB).abs() < 0.01 && margin(last).abs() < 0.01);
        }
        // Flown at that range with the fading on, the link is up nearly
        // all the time; at the last contact, hardly ever.
        let up_at = |margin: f32| {
            let b = LinkBudget::default();
            let signal = b.sensitivity_dbm + margin;
            let mut link = Link::new(b, 5);
            let steps = 180_000;
            (0..steps).filter(|_| { link.advance(0.02, signal, true); link.is_up() }).count() as f32 / steps as f32
        };
        let (held, lost) = (up_at(CONTINUOUS_MARGIN_DB), up_at(0.0));
        println!("up {:.1} % of an hour at the range given, {:.1} % at the last contact", 100.0 * held, 100.0 * lost);
        assert!(held > 0.96 && lost < 0.05, "{held} {lost}");
    }

    #[test]
    fn over_water_the_height_is_the_height_over_its_surface() {
        // 50 m over a lake whose bed lies 30 m under it, 3 km out: the
        // signal is what it is 50 m over land, not 80 m.
        let mut lake = World::default();
        lake.add_ground(-30.0);
        lake.add_water_level(0.0);
        let b = LinkBudget::default();
        let (craft, home) = (Vec3::new(0.0, 50.0, -3000.0), Vec3::new(0.0, 0.0, 0.0));
        let (over_lake, _) = b.signal_in(&lake, craft, home);
        let (over_land, _) = b.signal_in(&World::flat_ground(), craft, home);
        assert!((over_lake - over_land).abs() < 1e-3, "{over_lake} {over_land}");
        // Low over the water, far out, the reflection takes what it takes
        // over land: 12.3 dB at 2 m up and 3 km. (With the height taken
        // from the bed, 32 m, it took nothing.)
        let low = Vec3::new(0.0, 2.0, -3000.0);
        let clear = b.received_dbm(low.distance(home + Vec3::Y * b.home_antenna_m), 0, 2000.0, 2000.0);
        let lost = clear - b.signal_in(&lake, low, home).0;
        assert!((lost - 12.3).abs() < 0.1, "{lost}");
        let from_the_bed = b.received_dbm(3000.0, 0, 32.0, 31.5);
        assert!((clear - from_the_bed).abs() < 0.01, "{clear} {from_the_bed}");
    }

    #[test]
    fn an_ideal_link_ignores_the_budget_and_gives_it_back() {
        let b = LinkBudget::default();
        let s = b.sensitivity_dbm;
        let mut link = Link::new(b, 11);
        link.advance(0.05, s - 20.0, true);
        assert_eq!(link.phase, Phase::Lost);
        assert!(link.drop_packet());
        let before = link.reacquired;
        link.set_ideal(true);
        assert!(link.is_ideal());
        assert_eq!(link.reacquired, before + 1, "restarts from a keyframe");
        for _ in 0..100 {
            link.advance(0.05, s - 40.0, true);
            assert_eq!((link.phase, link.bitrate_kbps()), (Phase::Up, BITRATES_KBPS[0]));
            assert_eq!(link.grade.latency_ms, BASE_LATENCY_MS);
            assert!(!link.drop_packet());
        }
        // The signal is still worked out, for showing.
        assert!(link.signal_dbm < s - 30.0);
        // Back to the budget: lost again at once.
        link.set_ideal(false);
        link.advance(0.05, s - 40.0, false);
        assert_eq!(link.phase, Phase::Lost);
        // Going ideal while up is no restart.
        let mut steps = 0;
        while !link.is_up() && steps < 100 {
            link.advance(0.05, s + 30.0, false);
            steps += 1;
        }
        assert!(link.is_up());
        let before = link.reacquired;
        link.set_ideal(true);
        assert_eq!(link.reacquired, before);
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
    #[test]
    fn a_damaged_transmitter_costs_its_decibels_whatever_the_path() {
        let b = LinkBudget::default();
        let path = b.sensitivity_dbm + 20.0;
        let mut link = Link::new(b, 5);
        link.advance(0.05, path, false);
        assert!((link.margin_db() - 20.0).abs() < 1e-3);
        assert_eq!((link.tier, link.grade.loss), (0, 0.0));
        // 12 dB gone: a lower bitrate, at once.
        link.penalty_db = 12.0;
        link.advance(0.05, path, false);
        assert!((link.margin_db() - 8.0).abs() < 1e-3);
        assert_eq!(link.tier, 3);
        // 22 dB gone: below the sensitivity, nothing gets through.
        link.penalty_db = 22.0;
        link.advance(0.05, path, false);
        assert!(!link.is_up() && link.drop_packet());
    }

}
