//! An aerotow: a line between two craft, one pulling the other into the air.
//!
//! [`Tow`] is the line, [`Pair`] the two craft and the line between them,
//! stepped together. Who flies them is not decided here: see
//! [`crate::tow_pilot`].

use glam::{Quat, Vec3};

use crate::control::Controls;
use crate::dynamics::{Pull, State};
use crate::params::DroneParams;
use crate::sim::Sim;

/// What has become of the line.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Line {
    /// Made fast at both ends.
    Attached,
    /// Let go, from either end.
    Released,
    /// Its weak link broke.
    Broken,
}

/// Which of the two craft.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Craft {
    /// The one that pulls.
    Tug,
    /// The one that is pulled.
    Glider,
}

impl Craft {
    pub fn other(self) -> Craft {
        match self {
            Craft::Tug => Craft::Glider,
            Craft::Glider => Craft::Tug,
        }
    }

    pub fn index(self) -> usize {
        self as usize
    }
}

/// The tow line: slack while its ends are closer than it is long, a stiff
/// damped spring beyond that, with a weak link that parts at a set load.
/// It has no weight and no drag of its own.
#[derive(Clone, Copy, Debug)]
pub struct Tow {
    /// Its length unstretched, m.
    pub length: f32,
    /// N per metre of stretch, and N per m/s of stretching.
    pub stiffness: f32,
    pub damping: f32,
    /// The load its weak link parts at, N.
    pub weak_link: f32,
    pub line: Line,
    /// The pull in it at the latest step, N (none while slack).
    pub tension: f32,
    /// The most it has been since the tow began, N.
    pub peak: f32,
    /// How far apart its ends were at the latest step, m.
    pub span: f32,
}

impl Tow {
    /// How often a second the two craft swing against each other on the
    /// stretched line, Hz, and how much of critical the line damps that.
    ///
    /// Chosen, not measured: at 2 Hz the line of a 4.2 kg tug and a 2.4 kg
    /// glider gives 241 N/m, so it stretches 3 cm under a steady tow and
    /// 13 cm, 0.6 % of 20 m, where its weak link parts, about what braided
    /// nylon gives. Twice as stiff, the least slack taken up at the start
    /// parted the link (77 N from 0.4 m of slack; the pull of a line
    /// coming taut goes with the root of its stiffness). It is also slow
    /// for the sim's step: taken explicitly at 1000 Hz, a spring is steady
    /// while its angular frequency times the step stays well under 1; this
    /// is 0.013, and no more than three times that for a pull across a
    /// hook far from the centre of mass, which a craft answers by turning
    /// as well.
    pub const SWING_HZ: f32 = 2.0;
    pub const DAMPING: f32 = 0.7;
    /// The weak link's strength as a multiple of the towed craft's weight.
    /// From memory of full-size practice (the rule for a glider's tow line
    /// in the United States, 14 CFR 91.309, as I remember it: no weaker than
    /// 80 % of the glider's greatest weight and no stronger than twice it;
    /// clubs fit links near the low end for light gliders): a link of 1.3
    /// times the weight, inside that range. Model tow lines commonly have
    /// none; not measured.
    pub const WEAK_LINK: f32 = 1.3;

    /// A line of `length` m between a craft of `towing` kg and one of
    /// `towed` kg. Stiffness and damping go with the two masses' reduced
    /// mass (close to the lighter one's), which is what swings on the line.
    pub fn new(length: f32, towing: f32, towed: f32, gravity: f32) -> Self {
        let reduced = towing * towed / (towing + towed);
        let swing = std::f32::consts::TAU * Self::SWING_HZ;
        let stiffness = reduced * swing * swing;
        Self {
            length,
            stiffness,
            damping: 2.0 * Self::DAMPING * (stiffness * reduced).sqrt(),
            weak_link: Self::WEAK_LINK * towed * gravity,
            line: Line::Attached,
            tension: 0.0,
            peak: 0.0,
            span: length,
        }
    }

    pub fn attached(&self) -> bool {
        self.line == Line::Attached
    }

    /// How much longer the line is than the distance between its ends, m:
    /// what hangs slack (none while it pulls).
    pub fn slack(&self) -> f32 {
        (self.length - self.span).max(0.0)
    }

    /// Let go (by either craft). A line already gone stays as it went.
    pub fn release(&mut self) {
        if self.attached() {
            self.line = Line::Released;
            self.tension = 0.0;
        }
    }

    /// One step: the force on the towing craft's hook, world frame, N, from
    /// where the two hooks are and how they move; the towed craft's is the
    /// opposite. Breaks the weak link if the load is more than it holds.
    pub fn pull(&mut self, towing: (Vec3, Vec3), towed: (Vec3, Vec3)) -> Vec3 {
        let between = towed.0 - towing.0;
        self.span = between.length();
        if !self.attached() || self.span <= self.length || self.span < 1e-3 {
            self.tension = 0.0;
            return Vec3::ZERO;
        }
        let along = between / self.span;
        let stretching = (towed.1 - towing.1).dot(along);
        // A line pulls, never pushes.
        self.tension = (self.stiffness * (self.span - self.length) + self.damping * stretching).max(0.0);
        self.peak = self.peak.max(self.tension);
        if self.tension > self.weak_link {
            self.line = Line::Broken;
            self.tension = 0.0;
            return Vec3::ZERO;
        }
        along * self.tension
    }
}

/// Where a craft's tow hook is and how it moves, world frame.
pub fn hook(sim: &Sim) -> (Vec3, Vec3) {
    hook_of(&sim.state, sim.params.tow_hook.unwrap_or(Vec3::ZERO))
}

fn hook_of(s: &State, at: Vec3) -> (Vec3, Vec3) {
    (s.position + s.rotation * at, s.velocity + s.rotation * s.angular_velocity.cross(at))
}

/// Two craft and the line between them, stepped as one. Each is a whole
/// [`Sim`], with its own built-in controller; they share the world and the
/// wind. They pull on each other through the line only: they do not touch.
pub struct Pair {
    pub tug: Sim,
    pub glider: Sim,
    pub tow: Tow,
    /// Somebody still holds the glider's wing tip: see `RUNNER_SPEED`.
    runner: bool,
}

impl Pair {
    /// Airspeed, m/s, up to which a helper runs with the glider's wing tip
    /// in hand at the start of the tow, as at any gliding field: a glider
    /// stands on one skid or wheel and leans on a tip, and pulled off like
    /// that the tip drags and swings it round. From here its ailerons hold
    /// the wings level by themselves (its controller's throws are at their
    /// greatest below 6 m/s). The runner lets go once and for all.
    pub const RUNNER_SPEED: f32 = 5.0;
    /// How hard the runner holds: N·m per radian of bank and per rad/s of
    /// roll, for a glider with a moment of inertia of 1 kg·m² in roll. A
    /// hold that swings at about 1 Hz, damped; a hand does not do more.
    const RUNNER_HOLD: (f32, f32) = (36.0, 12.0);
    /// How taut the line lies at the start: the hooks this share of its
    /// length apart.
    const LAID_OUT: f32 = 0.995;

    /// A tug and what it tows, on a line of `length` m, both on the
    /// built-in controller.
    pub fn new(tug: DroneParams, glider: DroneParams, length: f32) -> Self {
        let tow = Tow::new(length, tug.mass, glider.mass, glider.gravity);
        Self { tug: Sim::new(tug), glider: Sim::new(glider), tow, runner: true }
    }

    /// Put the tug at rest at `position` with the heading `yaw`, the glider
    /// behind it on the same heading with the line laid out nearly taut,
    /// and the line whole. The ground between them is taken to be level
    /// (the glider stands as far below the tug's centre as their stances
    /// differ).
    pub fn reset(&mut self, position: Vec3, yaw: f32) {
        self.tug.reset(position, yaw);
        let turn = Quat::from_rotation_y(yaw);
        let (ahead, behind) = (self.tug.params.tow_hook.unwrap_or(Vec3::ZERO), self.glider.params.tow_hook.unwrap_or(Vec3::ZERO));
        let ground = position.y - self.tug.params.stance();
        // The hooks are not at one height: the line's run along the ground
        // is what is left of its length.
        let rise = (self.glider.params.stance() + behind.y) - (self.tug.params.stance() + ahead.y);
        let laid = Self::LAID_OUT * self.tow.length;
        let run = (laid * laid - rise * rise).max(0.0).sqrt();
        let back = ahead.z - behind.z + run;
        let at = Vec3::new(position.x, ground + self.glider.params.stance(), position.z) + turn * Vec3::new(ahead.x - behind.x, 0.0, back);
        self.glider.reset(at, yaw);
        self.tow = Tow::new(self.tow.length, self.tug.params.mass, self.glider.params.mass, self.glider.params.gravity);
        self.runner = true;
    }

    /// Let the line go.
    pub fn release(&mut self) {
        self.tow.release();
    }

    pub fn sim(&self, craft: Craft) -> &Sim {
        match craft {
            Craft::Tug => &self.tug,
            Craft::Glider => &self.glider,
        }
    }

    pub fn sim_mut(&mut self, craft: Craft) -> &mut Sim {
        match craft {
            Craft::Tug => &mut self.tug,
            Craft::Glider => &mut self.glider,
        }
    }

    /// Where the two ends of the line are, the tug's first, world frame.
    pub fn hooks(&self) -> (Vec3, Vec3) {
        (hook(&self.tug).0, hook(&self.glider).0)
    }

    /// Whether the helper still holds the glider's wing tip.
    pub fn runner_holds(&self) -> bool {
        self.runner
    }

    /// One fixed step of both craft, the line pulling each as hard as the
    /// other, from where they were at its start.
    pub fn step(&mut self, tug: &Controls, glider: &Controls) {
        let force = self.tow.pull(hook(&self.tug), hook(&self.glider));
        let pulled = self.tow.attached() && self.tow.tension > 0.0;
        self.tug.pull = pulled.then(|| Pull { force, at: self.tug.params.tow_hook.unwrap_or(Vec3::ZERO), moment: Vec3::ZERO });
        let hand = self.runner_moment();
        self.glider.pull = (pulled || hand != Vec3::ZERO).then(|| Pull {
            force: if pulled { -force } else { Vec3::ZERO },
            at: self.glider.params.tow_hook.unwrap_or(Vec3::ZERO),
            moment: hand,
        });
        self.tug.step(tug);
        self.glider.step(glider);
    }

    /// What the wing runner's hand does this step, and whether it has let go.
    fn runner_moment(&mut self) -> Vec3 {
        if !self.runner {
            return Vec3::ZERO;
        }
        let g = &self.glider;
        let airspeed = -(g.state.rotation.inverse() * (g.state.velocity - g.wind_now)).z;
        if !self.tow.attached() || airspeed > Self::RUNNER_SPEED || !g.params.is_plane() {
            self.runner = false;
            return Vec3::ZERO;
        }
        // About the way the glider points: positive rolls it to the right.
        let ahead = g.state.rotation * Vec3::NEG_Z;
        let bank = (-(g.state.rotation * Vec3::X).y).clamp(-1.0, 1.0).asin();
        let rolling = -g.state.angular_velocity.z;
        let (hold, steady) = Self::RUNNER_HOLD;
        let roll_inertia = g.params.inertia.z;
        -ahead * (roll_inertia * (hold * bank + steady * rolling))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::sensors::SensorNoise;
    use crate::Airframe;

    fn pair(tug: Airframe) -> Pair {
        let mut pair = Pair::new(tug.params(), Airframe::Glider.params(), 20.0);
        for sim in [&mut pair.tug, &mut pair.glider] {
            sim.sensor_noise = SensorNoise::none();
            sim.gusts = false;
        }
        let stance = pair.tug.params.stance();
        pair.reset(Vec3::new(0.0, stance, 0.0), 0.0);
        pair
    }

    /// The line is slack until its ends are its length apart, pulls each
    /// end towards the other beyond that, as hard as it is stretched, and
    /// parts at its weak link.
    #[test]
    fn the_line_pulls_only_when_stretched_and_parts_at_its_weak_link() {
        let mut tow = Tow::new(20.0, 4.2, 2.4, 9.81);
        println!("the line: {:.0} N/m, {:.1} N per m/s, weak link {:.1} N", tow.stiffness, tow.damping, tow.weak_link);
        let still = |z: f32| (Vec3::new(0.0, 0.0, z), Vec3::ZERO);
        assert_eq!(tow.pull(still(0.0), still(19.9)), Vec3::ZERO);
        assert!(tow.slack() > 0.09 && tow.tension == 0.0);
        let f = tow.pull(still(0.0), still(20.01));
        assert!((f.z - 0.01 * tow.stiffness).abs() < 1e-3 && f.x == 0.0 && f.y == 0.0, "{f}");
        assert_eq!(tow.line, Line::Attached);
        // Stretched to more than the link holds: it parts, and stays parted.
        let far = 20.0 + 1.1 * tow.weak_link / tow.stiffness;
        assert_eq!(tow.pull(still(0.0), still(far)), Vec3::ZERO);
        assert_eq!(tow.line, Line::Broken);
        assert_eq!(tow.pull(still(0.0), still(20.01)), Vec3::ZERO);
        tow.release();
        assert_eq!(tow.line, Line::Broken);
    }

    /// Standing, nothing pulls and neither moves; the glider is held level
    /// by its wing runner, the line a little slack.
    #[test]
    fn the_pair_stands_on_the_field_with_the_line_laid_out() {
        let mut pair = pair(Airframe::Tug);
        let idle = Controls { armed: true, throttle: 0.0, ..Controls::default() };
        let brakes_in = Controls { armed: true, throttle: 1.0, ..Controls::default() };
        for _ in 0..4000 {
            pair.step(&idle, &brakes_in);
        }
        let (a, b) = pair.hooks();
        let bank = (-(pair.glider.state.rotation * Vec3::X).y).asin().to_degrees();
        println!("standing: hooks {:.2} m apart, tension {:.2} N, glider banked {bank:.2} degrees, moving {:.3} and {:.3} m/s", a.distance(b), pair.tow.tension, pair.tug.state.velocity.length(), pair.glider.state.velocity.length());
        assert!(pair.tow.attached() && pair.tow.tension == 0.0);
        assert!((a.distance(b) - 19.9).abs() < 0.08, "{}", a.distance(b));
        assert!(bank.abs() < 2.0, "banked {bank}");
        assert!(pair.tug.state.velocity.length() < 0.05 && pair.glider.state.velocity.length() < 0.05);
        assert!(pair.runner_holds());
    }

    /// The tug at full throttle, the glider's sticks let go: the line comes
    /// taut, the glider slides off behind the tug with its wings level, and
    /// the two pull on each other equally.
    #[test]
    fn the_glider_slides_off_behind_the_tug_wings_level() {
        let mut pair = pair(Airframe::Tug);
        let brakes_in = Controls { armed: true, throttle: 1.0, ..Controls::default() };
        let mut worst_bank = 0.0f32;
        let mut moved_at = None;
        for step in 0..2500 {
            // The throttle opened over two seconds, as a tow pilot does.
            let throttle = (step as f32 / 2000.0).min(1.0);
            pair.step(&Controls { armed: true, throttle, ..Controls::default() }, &brakes_in);
            if let (Some(t), Some(g)) = (pair.tug.pull, pair.glider.pull) {
                assert_eq!(t.force, -g.force);
            }
            worst_bank = worst_bank.max((-(pair.glider.state.rotation * Vec3::X).y).asin().abs().to_degrees());
            if moved_at.is_none() && pair.glider.state.velocity.length() > 0.5 {
                moved_at = Some(step as f32 * Sim::DT);
            }
        }
        let g = &pair.glider.state;
        println!("2.5 s on: the glider at {:.1} m/s after starting to move at {moved_at:?} s, {:.2} m to the side, banked {worst_bank:.1} degrees at the most; tension {:.1} N, {:.1} at the most (link {:.1})", g.velocity.length(), g.position.x, pair.tow.tension, pair.tow.peak, pair.tow.weak_link);
        assert!(moved_at.is_some() && g.velocity.length() > 3.0, "the glider is not moving: {}", g.velocity);
        assert!(worst_bank < 5.0 && g.position.x.abs() < 0.5);
        assert!(pair.tow.attached(), "the link broke at {} N", pair.tow.peak);
    }

    /// A jerk: the tug already at speed when the line comes taut. The weak
    /// link parts, and neither craft is thrown about.
    #[test]
    fn a_hard_jerk_breaks_the_weak_link() {
        let mut pair = pair(Airframe::Tug);
        pair.tug.state.velocity = Vec3::new(0.0, 0.0, -8.0);
        let brakes_in = Controls { armed: true, throttle: 1.0, ..Controls::default() };
        for _ in 0..1000 {
            pair.step(&Controls { armed: true, throttle: 1.0, ..Controls::default() }, &brakes_in);
        }
        println!("a jerk at 8 m/s: the line {:?}, {:.1} N at the most (link {:.1}); the glider left at {:.2} m/s", pair.tow.line, pair.tow.peak, pair.tow.weak_link, pair.glider.state.velocity.length());
        assert_eq!(pair.tow.line, Line::Broken);
        assert!(pair.tug.pull.is_none() && pair.glider.pull.map_or(true, |p| p.force == Vec3::ZERO));
        assert!(pair.glider.state.velocity.length() < 3.0);
    }

    /// Nothing set to pull, a sim flies exactly as one that never heard of
    /// towing: the same bits, step for step.
    #[test]
    fn a_craft_nothing_pulls_on_flies_as_before() {
        let p = Airframe::Tug.params();
        let fly = |pulled: bool| {
            let mut sim = Sim::new(p.clone());
            sim.sensor_noise = SensorNoise::none();
            sim.reset(Vec3::new(0.0, p.stance(), 0.0), 0.0);
            let c = Controls { armed: true, throttle: 1.0, pitch: -0.2, ..Controls::default() };
            for _ in 0..5000 {
                if pulled {
                    sim.pull = Some(Pull::default());
                }
                sim.step(&c);
            }
            sim.state
        };
        let (free, pulled) = (fly(false), fly(true));
        // (A pull of nothing is still nothing.)
        assert_eq!(free.position, pulled.position);
        assert_eq!(free.rotation, pulled.rotation);
    }
}
