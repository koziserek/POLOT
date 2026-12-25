//! The fastest line round a course for one airframe.
//!
//! The craft is treated as a point that can point its thrust any way it
//! likes: what it can do at each speed is measured from the flight model
//! itself ([`Envelope::measure`]), so a heavy hexacopter gets its own line,
//! wider and slower than a racer's. The line is a closed centripetal
//! Catmull-Rom spline through one point in each gate's opening and one free
//! point between each pair of gates; a pattern search moves those points to
//! shorten the lap, keeping the line out of anything solid. The lap time of
//! a line comes from the usual speed profile: the fastest each bend allows,
//! then as fast as the craft can speed up out of it and brake into the next.
//!
//! Not modelled: how long the craft takes to tip from one attitude to
//! another (only its turn rate caps the speed in a bend), wind, ground
//! effect, the battery sagging. Lap times are what the model allows, a
//! little faster than anyone flies.

use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{Duration, Instant};

use glam::{Quat, Vec3};

use crate::corridor;
use crate::dynamics::{State, Surroundings};
use crate::params::{DroneParams, MAX_ROTORS, MAX_SURFACES};
use crate::world::World;

/// The planner's version: bump it whenever a change to the planner would
/// give a different line, so that lines worked out before (kept by the
/// game, and the ones it ships, `godot/racing_lines.res`) are not used.
/// `godot/racing_line.gd` has the same number, and a test holds them equal.
pub const VERSION: u32 = 6;

/// A gate's opening: its middle, the way it is flown through (either way
/// counts), and half its width and half its height as vectors across it.
#[derive(Clone, Copy, Debug)]
pub struct Opening {
    pub center: Vec3,
    pub normal: Vec3,
    pub half_u: Vec3,
    pub half_v: Vec3,
}

/// Speeds the envelope is measured at, m/s.
const SPEED_STEP: f32 = 2.0;
const SPEEDS: usize = 46;
/// Directions of the force round the drag point, from straight ahead (0)
/// to straight back (π).
const ANGLES: usize = 37;
const G: f32 = 9.81;

/// What the craft can do: at each speed, the specific force (m/s², gravity
/// left out) it can make, in the plane of its velocity and any one
/// direction square to it.
pub struct Envelope {
    /// Specific drag with the motors off, per speed: a force straight back.
    drag: Vec<f32>,
    /// Per speed, how far from the drag point full thrust reaches in each
    /// direction (angle from straight ahead, 0..π in ANGLES steps).
    reach: Vec<[f32; ANGLES]>,
    /// Fastest it turns its flight path, rad/s.
    pub turn_rate: f32,
    /// Fastest it flies level, m/s.
    pub top_speed: f32,
}

impl Envelope {
    /// Fly the model at each speed with its thrust axis at each angle to
    /// the airflow, motors at full and then off, and see what force results.
    pub fn measure(p: &DroneParams) -> Envelope {
        let mut drag = Vec::with_capacity(SPEEDS);
        let mut reach = Vec::with_capacity(SPEEDS);
        for i in 0..SPEEDS {
            let v = i as f32 * SPEED_STEP;
            let off = force_at(p, v, 0.0, 0.0);
            let d = (-off.x).max(0.0);
            drag.push(d);
            // Full thrust with the thrust axis at each angle to the motion.
            let mut points: Vec<(f32, f32)> = Vec::new();
            for k in 0..=36 {
                let phi = std::f32::consts::PI * k as f32 / 36.0;
                let f = force_at(p, v, phi, 1.0);
                let r = (f.x + d, f.y);
                points.push((r.1.atan2(r.0), (r.0 * r.0 + r.1 * r.1).sqrt()));
            }
            points.sort_by(|a, b| a.0.total_cmp(&b.0));
            let mut row = [0.0; ANGLES];
            for (j, slot) in row.iter_mut().enumerate() {
                let psi = std::f32::consts::PI * j as f32 / (ANGLES - 1) as f32;
                *slot = interpolate(&points, psi);
            }
            reach.push(row);
        }
        let mut env = Envelope {
            drag,
            reach,
            turn_rate: (p.max_rate.to_radians() * 0.75).max(0.5),
            top_speed: 0.0,
        };
        // Level flight: the force square to the motion has to hold it up.
        let mut top = 0.0;
        for i in 1..SPEEDS {
            let v = i as f32 * SPEED_STEP;
            match env.along(v, G) {
                Some((_, most)) if most >= 0.0 => top = v,
                _ => break,
            }
        }
        env.top_speed = top;
        env
    }

    fn row(&self, v: f32) -> (f32, [f32; ANGLES]) {
        let x = (v / SPEED_STEP).clamp(0.0, (SPEEDS - 1) as f32);
        let i = (x.floor() as usize).min(SPEEDS - 2);
        let t = x - i as f32;
        let mut row = [0.0; ANGLES];
        for (j, slot) in row.iter_mut().enumerate() {
            *slot = self.reach[i][j] * (1.0 - t) + self.reach[i + 1][j] * t;
        }
        (self.drag[i] * (1.0 - t) + self.drag[i + 1] * t, row)
    }

    /// With `across` m/s² needed square to the motion, the least and most
    /// force along it, or None if that much cannot be made at speed `v`.
    pub fn along(&self, v: f32, across: f32) -> Option<(f32, f32)> {
        let (d, row) = self.row(v);
        let point = |j: usize| {
            let psi = std::f32::consts::PI * j as f32 / (ANGLES - 1) as f32;
            (-d + row[j] * psi.cos(), row[j] * psi.sin())
        };
        // The boundary runs from straight ahead over the top to straight
        // back; where it crosses the height `across` going up is the most,
        // coming down the least.
        let mut most = None;
        for j in 0..ANGLES - 1 {
            let (a, b) = (point(j), point(j + 1));
            if (a.1 - across) * (b.1 - across) <= 0.0 && a.1 != b.1 {
                let t = (across - a.1) / (b.1 - a.1);
                most = Some(a.0 + (b.0 - a.0) * t);
                break;
            }
            if j == 0 && a.1 > across {
                most = Some(a.0);
                break;
            }
        }
        let mut least = None;
        for j in (1..ANGLES).rev() {
            let (a, b) = (point(j), point(j - 1));
            if (a.1 - across) * (b.1 - across) <= 0.0 && a.1 != b.1 {
                let t = (across - a.1) / (b.1 - a.1);
                least = Some(a.0 + (b.0 - a.0) * t);
                break;
            }
            if j == ANGLES - 1 && a.1 > across {
                least = Some(a.0);
                break;
            }
        }
        match (least, most) {
            (Some(l), Some(m)) if l <= m => Some((l, m)),
            _ => None,
        }
    }
}

fn interpolate(points: &[(f32, f32)], x: f32) -> f32 {
    if x <= points[0].0 {
        return points[0].1;
    }
    for w in points.windows(2) {
        if x <= w[1].0 {
            let span = w[1].0 - w[0].0;
            let t = if span > 1e-6 { (x - w[0].0) / span } else { 0.0 };
            return w[0].1 + (w[1].1 - w[0].1) * t;
        }
    }
    points[points.len() - 1].1
}

/// Specific force (along the motion, square to it), gravity left out, of
/// the craft flying at `speed` with its thrust axis `phi` from the
/// direction of motion and every motor at `signal`, once the rotors have
/// settled.
fn force_at(p: &DroneParams, speed: f32, phi: f32, signal: f32) -> glam::Vec2 {
    let motion = Vec3::X;
    let axis = Vec3::new(phi.cos(), phi.sin(), 0.0);
    let rotation = Quat::from_rotation_arc(Vec3::Y, axis);
    let around = Surroundings::default();
    let signals = [signal; MAX_ROTORS];
    let surfaces = [0.0; MAX_SURFACES];
    let mut s = State {
        rotation,
        ..State::default()
    };
    let dt = 0.001;
    let mut accel = Vec3::ZERO;
    for step in 0..250 {
        s.position = Vec3::ZERO;
        s.velocity = motion * speed;
        s.rotation = rotation;
        s.angular_velocity = Vec3::ZERO;
        s.battery_used_ah = 0.0;
        s.integrate(p, signals, surfaces, &around, dt);
        if step >= 240 {
            accel += (s.velocity - motion * speed) / dt / 10.0;
        }
    }
    let f = accel + Vec3::Y * p.gravity;
    glam::Vec2::new(f.dot(motion), f.y)
}

/// A line found: points along it with the speed there, and the lap time.
#[derive(Clone, Debug, Default)]
pub struct Line {
    pub points: Vec<(Vec3, f32)>,
    pub lap: f32,
    /// Places the line is not clear by the craft's room (`clearance`),
    /// found by `check`: 0 for a clean line.
    pub blocked: u32,
    /// Where those are.
    pub stuck: Vec<Vec3>,
}

/// Where the closed line through `points` is not clear: looked at every
/// `step` m along it (no more than the radius, so that nothing as thin as a
/// sheet slips between two looks) for a ball of `radius`, and each stretch
/// between two looks for a surface crossed (a thick wall's inside is never
/// near a surface). One place per look that fails.
pub fn check(world: &World, points: &[Vec3], radius: f32, step: f32) -> Vec<Vec3> {
    let step = step.min(radius).max(0.01);
    let n = points.len();
    let mut out = Vec::new();
    let mut hits = Vec::new();
    for i in 0..n {
        let (a, b) = (points[i], points[(i + 1) % n]);
        let length = a.distance(b);
        let count = ((length / step).ceil() as usize).max(1);
        let mut last = a;
        for s in 0..count {
            let q = a.lerp(b, s as f32 / count as f32);
            hits.clear();
            world.sphere_hits(q, radius, &mut hits);
            if !hits.is_empty() || crosses(world, last, q) {
                out.push(q);
            }
            last = q;
        }
    }
    out
}

/// Whether the straight way from `a` to `b` goes through a surface.
fn crosses(world: &World, a: Vec3, b: Vec3) -> bool {
    let d = b - a;
    let length = d.length();
    length > 1e-4 && world.ray_blocked(a, d / length, length)
}

/// Room the craft needs round its middle, m.
pub fn clearance(p: &DroneParams) -> f32 {
    let (x, z) = p.reach();
    x.max(z) + p.prop_radius + 0.03
}

/// A point the line is drawn through: in a gate's opening, or free.
#[derive(Clone, Copy)]
enum Knot {
    /// Gate i; its place in the opening is parameters 2i and 2i+1.
    Gate(usize),
    /// A free point: where it started, and its first of three parameters
    /// (its offset from there).
    Free(Vec3, usize),
}

struct Planner<'a> {
    gates: Vec<Opening>,
    env: &'a Envelope,
    world: &'a World,
    radius: f32,
    spacing: f32,
    knots: Vec<Knot>,
    /// Which knot each parameter moves.
    owner: Vec<usize>,
    x: Vec<f32>,
    /// Whether an upright gate counts only if flown the way it faces.
    one_way: bool,
    /// Per segment of the spline, its samples and how many are blocked.
    cache: Vec<Option<(Vec<Vec3>, u32)>>,
}

/// Penalty per blocked sample, s.
const BLOCKED: f32 = 5.0;
/// How far out in a gate's opening its point may go, as the argument of
/// tanh: 0.987 of the way to the edge (kept the craft's room inside it).
const GATE_REACH: f32 = 2.5;
/// Farthest a free point may move from where it started, m.
const WANDER: f32 = 25.0;

impl<'a> Planner<'a> {
    fn new(gates: Vec<Opening>, legs: Vec<Vec<Vec3>>, env: &'a Envelope, world: &'a World, radius: f32) -> Self {
        let n = gates.len();
        let mut knots = Vec::new();
        let mut owner: Vec<usize> = Vec::new();
        let mut params = 2 * n;
        for (i, leg) in legs.iter().enumerate() {
            knots.push(Knot::Gate(i));
            for &base in leg {
                knots.push(Knot::Free(base, params));
                params += 3;
            }
        }
        owner.resize(params, 0);
        for (k, knot) in knots.iter().enumerate() {
            match *knot {
                Knot::Gate(i) => {
                    owner[2 * i] = k;
                    owner[2 * i + 1] = k;
                }
                Knot::Free(_, first) => {
                    for d in 0..3 {
                        owner[first + d] = k;
                    }
                }
            }
        }
        let count = knots.len();
        Planner {
            gates,
            env,
            world,
            radius,
            spacing: 0.75,
            knots,
            owner,
            x: vec![0.0; params],
            one_way: false,
            cache: vec![None; count],
        }
    }

    fn points(&self) -> Vec<Vec3> {
        self.knots
            .iter()
            .map(|k| match *k {
                Knot::Gate(i) => {
                    let g = &self.gates[i];
                    g.center + g.half_u * self.x[2 * i].tanh() + g.half_v * self.x[2 * i + 1].tanh()
                }
                Knot::Free(base, first) => {
                    let off = Vec3::new(self.x[first], self.x[first + 1], self.x[first + 2]);
                    base + off.clamp_length_max(WANDER)
                }
            })
            .collect()
    }

    fn segment(&self, k: &[Vec3], j: usize) -> Vec<Vec3> {
        let n = k.len();
        let p = [k[(j + n - 1) % n], k[j], k[(j + 1) % n], k[(j + 2) % n]];
        let length = p[1].distance(p[2]);
        let count = ((length / self.spacing).ceil() as usize).clamp(2, 400);
        (0..count)
            .map(|s| catmull_rom(&p, s as f32 / count as f32))
            .collect()
    }

    /// Segment j runs from knot j to j+1 and is shaped by j-1 to j+2.
    fn forget(&mut self, knot: usize) {
        let n = self.cache.len();
        for d in 0..4 {
            self.cache[(knot + n + 1 - d) % n] = None;
        }
    }

    fn samples(&mut self) -> (Vec<Vec3>, u32) {
        let k = self.points();
        let mut all = Vec::new();
        let mut blocked = 0;
        let mut hits = Vec::new();
        for j in 0..k.len() {
            if self.cache[j].is_none() {
                let seg = self.segment(&k, j);
                let mut b = 0;
                for (s, &q) in seg.iter().enumerate() {
                    let next = seg.get(s + 1).copied().unwrap_or(k[(j + 1) % k.len()]);
                    if self.blocked_at(q, next, &mut hits) {
                        b += 1;
                    }
                }
                self.cache[j] = Some((seg, b));
            }
            let (seg, b) = self.cache[j].as_ref().unwrap();
            all.extend_from_slice(seg);
            blocked += b;
        }
        (all, blocked)
    }

    /// Whether the craft's room is not clear anywhere on the way from the
    /// sample `q` to the next: swept, not only looked at in the samples,
    /// which are far enough apart for a pole, a step or the inside of a
    /// thick wall to lie between two of them.
    fn blocked_at(&self, q: Vec3, next: Vec3, hits: &mut Vec<crate::world::Hit>) -> bool {
        hits.clear();
        self.world.sphere_hits(q, self.radius, hits);
        !hits.is_empty() || self.world.sweep_blocked(q, next, self.radius)
    }

    /// Where the search has settled with the line still through something
    /// (a corner of a house cut between two free points, which no move of
    /// one point at a time gets out of): a new start, with each stretch
    /// that is not clear replaced by free points along a clear way round it
    /// (`route`), from the clear sample before it to the one after. None if
    /// no stretch could be.
    fn unstuck(&self) -> Option<Planner<'a>> {
        let k = self.points();
        let nk = k.len();
        let mut hits = Vec::new();
        // Every sample: its segment, where it is, and whether it is blocked.
        let mut flat: Vec<(usize, Vec3, bool)> = Vec::new();
        for j in 0..nk {
            let seg = self.segment(&k, j);
            for (s, &q) in seg.iter().enumerate() {
                let next = seg.get(s + 1).copied().unwrap_or(k[(j + 1) % nk]);
                flat.push((j, q, self.blocked_at(q, next, &mut hits)));
            }
        }
        let m = flat.len();
        let start = flat.iter().position(|f| !f.2)?;
        let mut removed = vec![false; nk];
        let mut inserted: Vec<Vec<Vec3>> = vec![Vec::new(); nk];
        let mut changed = false;
        let mut i = 0;
        while i < m {
            let at = (start + i) % m;
            if !flat[at].2 {
                i += 1;
                continue;
            }
            // A run of blocked samples, between two clear ones.
            let mut end = i;
            while end < m && flat[(start + end) % m].2 {
                end += 1;
            }
            let before = flat[(start + i + m - 1) % m];
            let after = flat[(start + end) % m];
            i = end + 1;
            // The knots in between, which the way round replaces: never a gate.
            let mut inside = Vec::new();
            let mut j = before.0;
            while j != after.0 {
                j = (j + 1) % nk;
                inside.push(j);
            }
            if inside.iter().any(|&j| matches!(self.knots[j], Knot::Gate(_))) {
                continue;
            }
            let Some(way) = route(self.world, self.radius, before.1, after.1) else {
                continue;
            };
            let mut new = Vec::new();
            for w in way.windows(2) {
                let pieces = ((w[0].distance(w[1]) / 8.0).round() as usize).max(1);
                for s in 1..=pieces {
                    new.push(w[0].lerp(w[1], s as f32 / pieces as f32));
                }
            }
            new.pop();
            if new.is_empty() {
                continue;
            }
            for &j in &inside {
                removed[j] = true;
            }
            inserted[before.0].extend(new);
            changed = true;
        }
        if !changed {
            return None;
        }
        // The knots again, as legs after each gate.
        let mut legs: Vec<Vec<Vec3>> = vec![Vec::new(); self.gates.len()];
        let mut leg = 0;
        for j in 0..nk {
            match self.knots[j] {
                Knot::Gate(g) => leg = g,
                Knot::Free(..) if !removed[j] => legs[leg].push(k[j]),
                Knot::Free(..) => {}
            }
            legs[leg].extend_from_slice(&inserted[j]);
        }
        let mut next = Planner::new(self.gates.clone(), legs, self.env, self.world, self.radius);
        next.spacing = self.spacing;
        next.one_way = self.one_way;
        next.x[..2 * self.gates.len()].copy_from_slice(&self.x[..2 * self.gates.len()]);
        Some(next)
    }

    /// Lap time plus penalties.
    fn cost(&mut self) -> (f32, Line) {
        let (points, blocked) = self.samples();
        let (speeds, lap) = profile(&points, self.env);
        // Through each opening at a fair angle, not sliding along it: by
        // the line itself just before and just after its point there, one
        // either side of the opening. (The points drawn through before and
        // after say nothing of that: a line can come to the opening and
        // turn back between two that lie one after the other along the
        // way the gate faces.)
        let n = self.knots.len();
        let mut slant = 0.0;
        for (j, knot) in self.knots.iter().enumerate() {
            if let Knot::Gate(i) = *knot {
                let g = &self.gates[i];
                let normal = g.normal.normalize_or_zero();
                let before = *self.cache[(j + n - 1) % n].as_ref().unwrap().0.last().unwrap();
                let after = self.cache[j].as_ref().unwrap().0[1];
                let (behind, ahead) = ((before - g.center).dot(normal), (after - g.center).dot(normal));
                let square = (after - before).normalize_or_zero().dot(normal);
                let mut square = if self.one_way && corridor::one_way(g) { square } else { square.abs() };
                if behind * ahead >= 0.0 {
                    square = square.min(0.0);
                }
                if square < 0.6 {
                    slant += (0.6 - square) * 20.0;
                }
            }
        }
        let line = Line {
            points: points.into_iter().zip(speeds).collect(),
            lap,
            blocked,
            stuck: Vec::new(),
        };
        (lap + blocked as f32 * BLOCKED + slant, line)
    }
}

/// A way from `from` to `to` clear of everything for a ball of `radius`,
/// found on a grid: the points where it turns, or None if there is none
/// within the search's reach.
pub fn route(world: &World, radius: f32, from: Vec3, to: Vec3) -> Option<Vec<Vec3>> {
    let cell = (from.distance(to) / 60.0).clamp(1.0, 3.0);
    route_on(world, radius, from, to, cell, 60_000)
        // A grid that fine for a long way: through a tunnel or a gateway
        // narrower than the coarse cells.
        .or_else(|| if cell > 1.0 { route_on(world, radius, from, to, 1.0, 600_000) } else { None })
}

/// `route` on cells of `cell` m, looking at no more than `most` of them.
fn route_on(world: &World, radius: f32, from: Vec3, to: Vec3, cell: f32, most: usize) -> Option<Vec<Vec3>> {
    use std::cmp::Reverse;
    use std::collections::{BinaryHeap, HashMap};
    let span = from.distance(to);
    let lo = from.min(to) - Vec3::new(30.0, 12.0, 30.0);
    let hi = from.max(to) + Vec3::new(30.0, 25.0, 30.0);
    let size = ((hi - lo) / cell).ceil().as_ivec3();
    let at = |c: glam::IVec3| lo + (c.as_vec3() + 0.5) * cell;
    let cell_of = |p: Vec3| ((p - lo) / cell).floor().as_ivec3();
    let mut free: HashMap<glam::IVec3, bool> = HashMap::new();
    let mut hits = Vec::new();
    let mut clear = |c: glam::IVec3, hits: &mut Vec<crate::world::Hit>| -> bool {
        if c.cmplt(glam::IVec3::ZERO).any() || c.cmpge(size).any() {
            return false;
        }
        *free.entry(c).or_insert_with(|| {
            hits.clear();
            world.sphere_hits(at(c), radius + 0.25 * cell, hits);
            hits.is_empty()
        })
    };
    let start = cell_of(from);
    let goal = cell_of(to);
    let key = |d: f32| Reverse((d * 100.0) as u64);
    let mut open = BinaryHeap::new();
    let mut came: HashMap<glam::IVec3, glam::IVec3> = HashMap::new();
    let mut cost: HashMap<glam::IVec3, f32> = HashMap::new();
    cost.insert(start, 0.0);
    open.push((key(span), start.to_array()));
    let mut expanded = 0;
    let mut reached = None;
    while let Some((_, c)) = open.pop() {
        let c = glam::IVec3::from_array(c);
        // (The way starts at `from`, not at the middle of its cell.)
        let pc = if c == start { from } else { at(c) };
        // Close enough: the last cell or two may sit in the gate's frame.
        // Not with a surface between here and the end, though.
        if (c - goal).abs().max_element() <= 1 && !crosses(world, pc, to) {
            reached = Some(c);
            break;
        }
        expanded += 1;
        if expanded > most {
            return None;
        }
        let here = cost[&c];
        for dx in -1..=1 {
            for dy in -1..=1 {
                for dz in -1..=1 {
                    if dx == 0 && dy == 0 && dz == 0 {
                        continue;
                    }
                    let d = glam::IVec3::new(dx, dy, dz);
                    let next = c + d;
                    // The first cells may touch the gate it leaves, but
                    // none is reached through a surface.
                    let near_start = (next - start).abs().max_element() <= 1;
                    if (!near_start && !clear(next, &mut hits)) || crosses(world, pc, at(next)) {
                        continue;
                    }
                    let g = here + d.as_vec3().length() * cell;
                    if cost.get(&next).is_none_or(|&old| g < old) {
                        cost.insert(next, g);
                        came.insert(next, c);
                        open.push((key(g + at(next).distance(to)), next.to_array()));
                    }
                }
            }
        }
    }
    let mut c = reached?;
    let mut path = vec![to];
    while c != start {
        path.push(at(c));
        c = came[&c];
    }
    path.push(from);
    path.reverse();
    // Keep only the corners that matter: drop a point when the straight
    // way past it is clear, all of it (looks along it miss an edge that
    // comes between two of them), but for half a cell at the two ends of
    // the whole way, which may be in gates.
    let mut kept = vec![path[0]];
    let mut i = 0;
    while i < path.len() - 1 {
        let mut j = path.len() - 1;
        while j > i + 1 {
            let (a, b) = (path[i], path[j]);
            let end = (0.5 * cell / a.distance(b).max(1e-3)).min(0.5);
            let swept_from = if i == 0 { a.lerp(b, end) } else { a };
            let swept_to = if j == path.len() - 1 { b.lerp(a, end) } else { b };
            if !crosses(world, a, b) && !world.sweep_blocked(swept_from, swept_to, radius) {
                break;
            }
            j -= 1;
        }
        kept.push(path[j]);
        i = j;
    }
    Some(kept)
}

fn catmull_rom(p: &[Vec3; 4], t: f32) -> Vec3 {
    // Centripetal: knot spacing by the square root of the distance.
    let d = |a: Vec3, b: Vec3| a.distance(b).sqrt().max(1e-3);
    let t0 = 0.0;
    let t1 = t0 + d(p[0], p[1]);
    let t2 = t1 + d(p[1], p[2]);
    let t3 = t2 + d(p[2], p[3]);
    let u = t1 + (t2 - t1) * t;
    let a1 = p[0] * ((t1 - u) / (t1 - t0)) + p[1] * ((u - t0) / (t1 - t0));
    let a2 = p[1] * ((t2 - u) / (t2 - t1)) + p[2] * ((u - t1) / (t2 - t1));
    let a3 = p[2] * ((t3 - u) / (t3 - t2)) + p[3] * ((u - t2) / (t3 - t2));
    let b1 = a1 * ((t2 - u) / (t2 - t0)) + a2 * ((u - t0) / (t2 - t0));
    let b2 = a2 * ((t3 - u) / (t3 - t1)) + a3 * ((u - t1) / (t3 - t1));
    b1 * ((t2 - u) / (t2 - t1)) + b2 * ((u - t1) / (t2 - t1))
}

/// The speed at each point of a closed line, and the lap time.
pub fn profile(points: &[Vec3], env: &Envelope) -> (Vec<f32>, f32) {
    let n = points.len();
    if n < 3 {
        return (vec![0.0; n], f32::INFINITY);
    }
    // Direction, bend (curvature vector) and step length at each point.
    let mut tangent = vec![Vec3::ZERO; n];
    let mut bend = vec![Vec3::ZERO; n];
    let mut step = vec![0.0; n];
    for i in 0..n {
        let a = points[(i + n - 1) % n];
        let b = points[i];
        let c = points[(i + 1) % n];
        step[i] = b.distance(c).max(1e-3);
        let (ab, bc) = (b - a, c - b);
        tangent[i] = (ab.normalize_or_zero() + bc.normalize_or_zero()).normalize_or_zero();
        // Curvature from the circle through the three points, pointing to
        // the inside of the bend.
        let ca = a - c;
        let cross = ab.cross(bc);
        let denom = ab.length() * bc.length() * ca.length();
        let mut kappa = if denom > 1e-6 { 2.0 * cross.length() / denom } else { 0.0 };
        // Turning back: that circle grows again as the two stretches close
        // on each other, and is a straight line once they lie along each
        // other, a full turn round for nothing. No gentler than a turn
        // made within the shorter of the two.
        let short = ab.length().min(bc.length());
        if ab.dot(bc) <= 0.0 && short > 1e-6 {
            kappa = kappa.max(2.0 / short);
        }
        if kappa > 1e-6 {
            let turn = bc.normalize_or_zero() - ab.normalize_or_zero();
            let inward = turn - tangent[i] * turn.dot(tangent[i]);
            bend[i] = inward.normalize_or_zero() * kappa;
        }
    }
    // The force needed square to the motion at speed v, m/s².
    let across = |i: usize, v: f32| {
        let t = tangent[i];
        let up = Vec3::Y * G;
        (bend[i] * v * v + (up - t * up.dot(t))).length()
    };
    let limit: Vec<f32> = (0..n)
        .map(|i| {
            let mut lo = 0.0;
            let mut hi = env.top_speed.max(1.0) + 10.0;
            let kappa = bend[i].length();
            if kappa > 1e-6 {
                hi = hi.min(env.turn_rate / kappa);
            }
            if env.along(hi, across(i, hi)).is_some() {
                return hi;
            }
            for _ in 0..16 {
                let mid = 0.5 * (lo + hi);
                if env.along(mid, across(i, mid)).is_some() {
                    lo = mid;
                } else {
                    hi = mid;
                }
            }
            lo
        })
        .collect();
    // Speed up out of the bends, going round twice so that the start
    // knows how fast the end of the lap was.
    // Where drag beats the thrust left over, it slows down even flat out.
    let start = (0..n).min_by(|&a, &b| limit[a].total_cmp(&limit[b])).unwrap();
    let mut v = limit.clone();
    let mut speed = limit[start].min(env.top_speed);
    for s in 1..=2 * n {
        let i = (start + s) % n;
        let prev = (i + n - 1) % n;
        let gain = env
            .along(speed, across(prev, speed))
            .map_or(-G, |(_, most)| most - G * tangent[prev].y);
        speed = (speed * speed + 2.0 * gain * step[prev]).max(0.0).sqrt().min(limit[i]);
        v[i] = speed;
    }
    // And brake into them, backwards round the lap.
    let mut speed = v[start];
    for s in 1..=n {
        let i = (start + n - s) % n;
        let next = (i + 1) % n;
        let brake = env
            .along(speed, across(next, speed))
            .map_or(0.0, |(least, _)| (-(least - G * tangent[next].y)).max(0.0));
        speed = (speed * speed + 2.0 * brake * step[i]).sqrt().min(v[i]);
        v[i] = speed;
    }
    let mut lap = 0.0;
    for i in 0..n {
        let mean = 0.5 * (v[i] + v[(i + 1) % n]);
        lap += step[i] / mean.max(0.3);
    }
    (v, lap)
}

/// The fastest line through `gates`, in order and round to the first
/// again, for the craft `p` among the solids of `world`. Searches for at
/// most `budget`.
pub fn plan(p: &DroneParams, world: &World, gates: &[Opening], budget: Duration) -> Line {
    plan_with(p, world, gates, budget, 0.0, &AtomicBool::new(false))
}

/// `plan`, keeping `margin` m more than the craft's room from everything,
/// and giving up (with the best line so far) as soon as `stop` is set.
pub fn plan_with(p: &DroneParams, world: &World, gates: &[Opening], budget: Duration, margin: f32, stop: &AtomicBool) -> Line {
    let began = Instant::now();
    let out_of_time = || began.elapsed() >= budget || stop.load(Ordering::Relaxed);
    let radius = clearance(p) + margin.max(0.0);
    let gates = inside(gates, radius);
    let n = gates.len();
    if n < 2 {
        return Line::default();
    }
    // Free points along each leg: on a clear way between the gates where
    // the straight one is blocked (about every 12 m), else evenly along it
    // (about every 25 m).
    let mut legs = Vec::with_capacity(n);
    for i in 0..n {
        if stop.load(Ordering::Relaxed) {
            return Line::default();
        }
        let (a, b) = (gates[i].center, gates[(i + 1) % n].center);
        let mut corners = vec![a, b];
        let mut every = 25.0;
        if blocked_between(world, radius, a, b) {
            if let Some(way) = route(world, radius, a, b) {
                corners = way;
                every = 12.0;
            }
        }
        legs.push(free_points(&corners, every));
    }
    refine(p, world, gates, legs, radius, false, &out_of_time)
}

/// The gates with the middle of a craft of `radius` kept its own size inside
/// each opening.
fn inside(gates: &[Opening], radius: f32) -> Vec<Opening> {
    gates
        .iter()
        .map(|g| {
            let shrink = |h: Vec3| {
                let l = h.length();
                h * ((l - radius).max(0.05 * l) / l.max(1e-6))
            };
            Opening {
                half_u: shrink(g.half_u),
                half_v: shrink(g.half_v),
                ..*g
            }
        })
        .collect()
}

/// Whether the straight way from `a` to `b` is blocked for a ball of
/// `radius` (but for its two ends, in the gates).
fn blocked_between(world: &World, radius: f32, a: Vec3, b: Vec3) -> bool {
    let mut hits = Vec::new();
    let steps = (a.distance(b) / 0.5).ceil().max(1.0) as usize;
    crosses(world, a, b)
        || (1..steps).any(|s| {
            hits.clear();
            world.sphere_hits(a.lerp(b, s as f32 / steps as f32), radius, &mut hits);
            !hits.is_empty()
        })
}

/// Free points along a leg that turns at `corners` (its gates first and
/// last, which are not among them): the corners, and one about every
/// `every` m.
fn free_points(corners: &[Vec3], every: f32) -> Vec<Vec3> {
    let mut leg = Vec::new();
    for (i, w) in corners.windows(2).enumerate() {
        let pieces = ((w[0].distance(w[1]) / every).round() as usize).max(1);
        for s in 0..pieces {
            leg.push(w[0].lerp(w[1], (s as f32 + 0.5) / pieces as f32));
        }
        if i + 2 < corners.len() {
            leg.push(w[1]);
        }
    }
    leg
}

/// More room than the craft needs that a way is looked for with first, m: a
/// shaft it only just fits is not a way anyone would fly. Then less of it,
/// and at last without the gates' walls reaching past their openings (a
/// proper way may pass right beside a gate): (room, wing).
const COMFORT: [(f32, f32); 4] = [(0.5, 5.0), (0.25, 5.0), (0.0, 5.0), (0.0, 0.0)];
/// Most cells of the course's box, and most looked at for one leg.
const MOST_CELLS: f32 = 1.5e8;
const MOST_LOOKED_AT: usize = 8_000_000;

/// `plan_with` for a course that is a labyrinth: the way from each gate to
/// the next is found over the course's whole box before anything else
/// (`corridor`), through each upright gate the way it faces, so that the
/// search starts from a line already clear. None if a leg has no way.
/// `greed`: see `corridor::leg`.
#[allow(clippy::too_many_arguments)]
pub fn plan_routed(
    p: &DroneParams,
    world: &World,
    gates: &[Opening],
    budget: Duration,
    margin: f32,
    greed: f32,
    stop: &AtomicBool,
) -> Option<Line> {
    let began = Instant::now();
    let out_of_time = || began.elapsed() >= budget || stop.load(Ordering::Relaxed);
    let radius = clearance(p) + margin.max(0.0);
    let gates = inside(gates, radius);
    let n = gates.len();
    if n < 2 {
        return None;
    }
    let lo = gates.iter().fold(Vec3::MAX, |m, g| m.min(g.center)) - Vec3::new(60.0, 15.0, 60.0);
    let hi = gates.iter().fold(Vec3::MIN, |m, g| m.max(g.center)) + Vec3::new(60.0, 40.0, 60.0);
    let cell = ((hi - lo).element_product() / MOST_CELLS).cbrt().max(1.0);
    // One for each comfort, made when first wanted.
    let mut fields: Vec<Option<corridor::Field>> = COMFORT.iter().map(|_| None).collect();
    let mut legs = Vec::with_capacity(n);
    for i in 0..n {
        let (from, to) = (&gates[i], &gates[(i + 1) % n]);
        let way = COMFORT.iter().enumerate().find_map(|(k, &(comfort, wing))| {
            if out_of_time() {
                return None;
            }
            // (The last two are the same but for the wing.)
            let k = k.min(COMFORT.len() - 2);
            let field = fields[k].get_or_insert_with(|| corridor::Field::build(world, lo, hi, cell, radius + comfort));
            corridor::leg(world, field, radius, from, to, wing, greed, MOST_LOOKED_AT, &out_of_time)
        })?;
        let every = if way.len() > 2 { 12.0 } else { 25.0 };
        legs.push(free_points(&way, every));
    }
    drop(fields);
    Some(refine(p, world, gates, legs, radius, true, &out_of_time))
}

/// The line for a course nobody has worked out ahead: by `plan_routed` if
/// anything is in the straight way between two gates, else (or if that finds
/// no way) by `plan_with`.
pub fn plan_live(p: &DroneParams, world: &World, gates: &[Opening], budget: Duration, stop: &AtomicBool) -> Line {
    let began = Instant::now();
    let n = gates.len();
    let radius = clearance(p);
    if (0..n).any(|i| blocked_between(world, radius, gates[i].center, gates[(i + 1) % n].center)) {
        if let Some(line) = plan_routed(p, world, gates, budget, 0.05, 1.3, stop) {
            if line.blocked == 0 {
                return line;
            }
        }
    }
    let left = budget.saturating_sub(began.elapsed()).max(budget / 4);
    plan_with(p, world, gates, left, 0.0, stop)
}

/// The search for the fastest line, from free points (`legs`) that make a
/// first one.
#[allow(clippy::too_many_arguments)]
fn refine(
    p: &DroneParams,
    world: &World,
    gates: Vec<Opening>,
    legs: Vec<Vec<Vec3>>,
    radius: f32,
    one_way: bool,
    out_of_time: &dyn Fn() -> bool,
) -> Line {
    let env = Envelope::measure(p);
    let mut planner = Planner::new(gates, legs, &env, world, radius);
    planner.one_way = one_way;
    // Long courses: fewer samples, so that the search gets far enough.
    let (first, _) = planner.samples();
    let length: f32 = first.windows(2).map(|w| w[0].distance(w[1])).sum();
    planner.spacing = (length / 1200.0).max(0.75);
    planner.cache.iter_mut().for_each(|c| *c = None);
    let (mut best, mut line) = planner.cost();
    let mut restarts = 0;
    loop {
        search(&mut planner, &mut best, &mut line, out_of_time);
        // Settled with the line still through something: start again from
        // a way round each such stretch, keeping the better of the two.
        if line.blocked == 0 || out_of_time() || restarts >= 4 {
            break;
        }
        restarts += 1;
        let Some(mut next) = planner.unstuck() else {
            break;
        };
        let (c, l) = next.cost();
        let (mut next_best, mut next_line) = (c, l);
        search(&mut next, &mut next_best, &mut next_line, out_of_time);
        if next_best >= best {
            break;
        }
        (planner, best, line) = (next, next_best, next_line);
    }
    // What the craft itself needs, without the margin: looked at closely.
    let points: Vec<Vec3> = line.points.iter().map(|q| q.0).collect();
    line.stuck = check(world, &points, clearance(p), 0.1);
    line.blocked = line.stuck.len() as u32;
    line
}

/// The pattern search: each parameter in turn moved a step either way, kept
/// if that is better; the steps halved once nothing is, until they are
/// small. `best` and `line` are the planner's cost and line as it is.
fn search(planner: &mut Planner, best: &mut f32, line: &mut Line, out_of_time: &dyn Fn() -> bool) {
    let n = planner.gates.len();
    let params = planner.x.len();
    let mut steps: Vec<f32> = (0..params)
        .map(|i| if i < 2 * n { 0.6 } else { 3.0 })
        .collect();
    while !out_of_time() {
        let mut better = false;
        for param in 0..params {
            for sign in [1.0, -1.0] {
                let old = planner.x[param];
                let mut new = old + sign * steps[param];
                if param < 2 * n {
                    // A point in a gate's opening goes as tanh of this: far
                    // out, a step would hardly move it, and it could not come
                    // back from an edge.
                    new = new.clamp(-GATE_REACH, GATE_REACH);
                }
                if new == old {
                    continue;
                }
                planner.x[param] = new;
                let knot = planner.owner[param];
                planner.forget(knot);
                let (c, l) = planner.cost();
                if c < *best - 1e-4 {
                    *best = c;
                    *line = l;
                    better = true;
                    break;
                }
                planner.x[param] = old;
                planner.forget(knot);
            }
            if out_of_time() {
                break;
            }
        }
        if !better {
            for s in &mut steps {
                *s *= 0.5;
            }
            if steps[params - 1] < 0.05 {
                break;
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::Airframe;

    pub fn ring(radius: f32, count: usize) -> Vec<Opening> {
        (0..count)
            .map(|i| {
                let a = std::f32::consts::TAU * i as f32 / count as f32;
                let center = Vec3::new(radius * a.cos(), 3.0, radius * a.sin());
                let normal = Vec3::new(-a.sin(), 0.0, a.cos());
                Opening {
                    center,
                    normal,
                    half_u: normal.cross(Vec3::Y).normalize() * 2.0,
                    half_v: Vec3::Y * 1.6,
                }
            })
            .collect()
    }

    #[test]
    fn the_racer_can_do_more_than_the_heavy_quad() {
        let racer = Envelope::measure(&Airframe::Racer.params());
        let heavy = Envelope::measure(&Airframe::Heavy.params());
        assert!(racer.top_speed > heavy.top_speed, "{} {}", racer.top_speed, heavy.top_speed);
        let (_, racer_most) = racer.along(0.0, G).unwrap();
        let (_, heavy_most) = heavy.along(0.0, G).unwrap();
        assert!(racer_most > 3.0 * heavy_most, "{racer_most} {heavy_most}");
        // Hovering: no more force across than gravity is always possible.
        for env in [&racer, &heavy] {
            assert!(env.along(0.0, G).is_some());
            assert!(env.along(0.0, 1000.0).is_none());
        }
    }

    #[test]
    fn a_circle_takes_as_long_as_its_bend_allows() {
        let env = Envelope::measure(&Airframe::Racer.params());
        let points: Vec<Vec3> = (0..400)
            .map(|i| {
                let a = std::f32::consts::TAU * i as f32 / 400.0;
                Vec3::new(30.0 * a.cos(), 5.0, 30.0 * a.sin())
            })
            .collect();
        let (v, lap) = profile(&points, &env);
        let even = v.iter().cloned().fold(f32::MAX, f32::min);
        assert!((v.iter().cloned().fold(0.0, f32::max) - even) < 0.5);
        assert!((lap - std::f32::consts::TAU * 30.0 / even).abs() < 0.5, "{lap}");
        assert!(even > 10.0 && even < env.top_speed + 10.0, "{even}");
    }

    #[test]
    fn the_plan_cuts_corners_and_stays_in_the_openings() {
        let world = World::flat_ground();
        let gates = ring(30.0, 6);
        let p = Airframe::Racer.params();
        let start = {
            let env = Envelope::measure(&p);
            let pts: Vec<Vec3> = (0..600)
                .map(|i| {
                    let a = std::f32::consts::TAU * i as f32 / 600.0;
                    Vec3::new(30.0 * a.cos(), 3.0, 30.0 * a.sin())
                })
                .collect();
            profile(&pts, &env).1
        };
        let line = plan(&p, &world, &gates, Duration::from_secs(5));
        assert_eq!(line.blocked, 0);
        assert!(line.lap < start + 0.2, "{} vs {}", line.lap, start);
        // It passes within each opening.
        for g in &gates {
            let near = line
                .points
                .iter()
                .map(|(q, _)| q.distance(g.center))
                .fold(f32::MAX, f32::min);
            assert!(near < 2.6, "{near}");
        }
        let heavy = plan(&Airframe::Heavy.params(), &world, &gates, Duration::from_secs(5));
        eprintln!("racer {:.2} s, heavy {:.2} s", line.lap, heavy.lap);
        assert!(heavy.lap > line.lap * 1.3, "{} {}", heavy.lap, line.lap);
    }

    #[test]
    fn the_line_goes_round_a_wall() {
        let mut world = World::flat_ground();
        let gates = ring(30.0, 6);
        // A wall across the straight from gate 0 to gate 1, tall and wide
        // enough that the line has to bend round its end.
        let mid = (gates[0].center + gates[1].center) * 0.5;
        world.add_box(Vec3::new(mid.x * 0.97, 5.0, mid.z * 0.97), Quat::IDENTITY, Vec3::new(1.0, 10.0, 1.0));
        world.add_box(Vec3::new(mid.x, 5.0, mid.z), Quat::IDENTITY, Vec3::new(4.0, 10.0, 4.0));
        let line = plan(&Airframe::Racer.params(), &world, &gates, Duration::from_secs(8));
        assert_eq!(line.blocked, 0, "lap {}", line.lap);
    }

    #[test]
    fn the_line_does_not_go_through_a_sheet() {
        // A sheet with no thickness (an awning, a sign) across the straight
        // from gate 0 to gate 1, which samples either side of it would miss.
        let mut world = World::flat_ground();
        let gates = ring(30.0, 6);
        let mid = (gates[0].center + gates[1].center) * 0.5;
        let along = (gates[1].center - gates[0].center).normalize();
        let across = along.cross(Vec3::Y).normalize() * 6.0;
        let (a, b) = (mid - across, mid + across);
        let up = Vec3::Y * 8.0;
        world.add_triangles(vec![a, b, b + up, a, b + up, a + up]);
        let line = plan(&Airframe::Whoop.params(), &world, &gates, Duration::from_secs(8));
        assert_eq!(line.blocked, 0, "lap {}", line.lap);
        let points: Vec<Vec3> = line.points.iter().map(|q| q.0).collect();
        assert!(check(&world, &points, clearance(&Airframe::Whoop.params()), 0.05).is_empty());
    }

    /// A hollow hill across the straight way to a gate that stands in a tunnel
    /// and is flown towards the hill: the way is over the hill, past the
    /// tunnel, round and in at its far mouth.
    fn labyrinth() -> (World, Vec<Opening>) {
        let mut w = World::flat_ground();
        // The hill: a closed box of triangles, hollow as every mesh is.
        let (lo, hi) = (Vec3::new(15.0, -1.0, -45.0), Vec3::new(35.0, 30.0, 45.0));
        let c = |i: usize| Vec3::new(if i & 1 == 0 { lo.x } else { hi.x }, if i & 2 == 0 { lo.y } else { hi.y }, if i & 4 == 0 { lo.z } else { hi.z });
        let mut tris = Vec::new();
        for q in [[0, 1, 3, 2], [4, 5, 7, 6], [0, 1, 5, 4], [2, 3, 7, 6], [0, 2, 6, 4], [1, 3, 7, 5]] {
            tris.extend([c(q[0]), c(q[1]), c(q[2]), c(q[0]), c(q[2]), c(q[3])]);
        }
        w.add_triangles(tris);
        // The tunnel, x 50 to 80, 8 m wide and 8 m high inside, open at both ends.
        for z in [-5.0, 5.0] {
            w.add_box(Vec3::new(65.0, 5.0, z), Quat::IDENTITY, Vec3::new(30.0, 10.0, 2.0));
        }
        w.add_box(Vec3::new(65.0, 9.0, 0.0), Quat::IDENTITY, Vec3::new(30.0, 2.0, 12.0));
        let gate = |at: Vec3, n: Vec3| Opening { center: at, normal: n, half_u: n.cross(Vec3::Y).normalize() * 2.0, half_v: Vec3::Y * 1.6 };
        let gates = vec![
            gate(Vec3::new(0.0, 3.0, 0.0), Vec3::X),
            gate(Vec3::new(62.0, 3.0, 0.0), Vec3::NEG_X),
            gate(Vec3::new(42.0, 3.0, 30.0), Vec3::Z),
            gate(Vec3::new(-20.0, 3.0, 40.0), Vec3::NEG_Z),
        ];
        (w, gates)
    }

    #[test]
    fn a_labyrinth_is_flown_round_its_walls_and_through_each_gate_the_way_it_faces() {
        let (world, gates) = labyrinth();
        let p = DroneParams::default();
        let stop = AtomicBool::new(false);
        let line = plan_routed(&p, &world, &gates, Duration::from_secs(8), 0.05, 1.0, &stop).expect("a way");
        assert_eq!(line.blocked, 0, "first at {:?}", line.stuck.first());
        let m = line.points.len();
        for (i, g) in gates.iter().enumerate() {
            let k = (0..m).min_by(|&a, &b| line.points[a].0.distance(g.center).total_cmp(&line.points[b].0.distance(g.center))).unwrap();
            let along = (line.points[(k + 1) % m].0 - line.points[(k + m - 1) % m].0).normalize();
            assert!(along.dot(g.normal) > 0.5, "gate {i} flown {along}");
        }
        // And the game, asked for it, gets one as clear.
        assert_eq!(plan_live(&p, &world, &gates, Duration::from_secs(8), &stop).blocked, 0);
    }

    #[test]
    fn a_walled_up_gate_has_no_way() {
        let (mut world, gates) = labyrinth();
        // The tunnel's mouths bricked up, and its floor is the ground.
        for x in [51.0, 79.0] {
            world.add_box(Vec3::new(x, 5.0, 0.0), Quat::IDENTITY, Vec3::new(2.0, 10.0, 12.0));
        }
        let stop = AtomicBool::new(false);
        assert!(plan_routed(&DroneParams::default(), &world, &gates, Duration::from_secs(30), 0.05, 1.0, &stop).is_none());
    }

    #[test]
    fn every_multirotor_gets_a_line_of_its_own() {
        let world = World::flat_ground();
        let gates = ring(30.0, 6);
        let mut laps = Vec::new();
        for a in Airframe::ALL {
            let p = a.params();
            if p.is_plane() || p.is_heli() {
                continue;
            }
            let line = plan(&p, &world, &gates, Duration::from_secs(2));
            let env = Envelope::measure(&p);
            eprintln!("{:?} {:.2} kg: lap {:.2} s, top {} m/s, blocked {}", a, p.mass, line.lap, env.top_speed, line.blocked);
            assert!(line.lap.is_finite() && line.lap > 0.0 && line.blocked == 0, "{a:?}");
            laps.push(line.lap);
        }
        // Racing lines are for multirotors: one each, and none for what
        // flies on a wing or is a helicopter.
        let multirotors = Airframe::ALL.into_iter().filter(|a| !matches!(a.layout(), crate::airframe::Layout::Plane | crate::airframe::Layout::Heli)).count();
        assert_eq!(laps.len(), multirotors);
        assert!(multirotors >= 10);
    }

    #[test]
    fn the_check_finds_a_wall_crossed_between_two_points() {
        // A wall 6 m thick; the line's points either side of it and in its
        // middle are all far from any of its faces.
        let mut world = World::default();
        world.add_triangles(vec![
            Vec3::new(-3.0, -10.0, -10.0), Vec3::new(-3.0, 10.0, -10.0), Vec3::new(-3.0, 0.0, 10.0),
            Vec3::new(3.0, -10.0, -10.0), Vec3::new(3.0, 10.0, -10.0), Vec3::new(3.0, 0.0, 10.0),
        ]);
        let points = [Vec3::new(-6.0, 0.0, 0.0), Vec3::new(0.0, 0.0, 0.0), Vec3::new(6.0, 0.0, 0.0), Vec3::new(0.0, 0.0, 30.0)];
        let mut hits = Vec::new();
        for q in points {
            world.sphere_hits(q, 0.3, &mut hits);
        }
        assert!(hits.is_empty(), "no point touches the wall");
        assert!(!check(&world, &points, 0.3, 0.1).is_empty());
        // A ball swept along sees the wall too, and a pole between two
        // points of a line that miss it.
        assert!(world.sweep_blocked(points[0], points[2], 0.3));
        let mut pole = World::default();
        pole.add_box(Vec3::new(0.0, 0.0, 0.0), Quat::IDENTITY, Vec3::new(0.05, 10.0, 0.05));
        hits.clear();
        pole.sphere_hits(Vec3::new(-1.0, 0.0, 0.2), 0.3, &mut hits);
        pole.sphere_hits(Vec3::new(1.0, 0.0, 0.2), 0.3, &mut hits);
        assert!(hits.is_empty());
        assert!(pole.sweep_blocked(Vec3::new(-1.0, 0.0, 0.2), Vec3::new(1.0, 0.0, 0.2), 0.3));
        assert!(!pole.sweep_blocked(Vec3::new(-1.0, 0.0, 0.4), Vec3::new(1.0, 0.0, 0.4), 0.3));
        // Past its end, it is clear.
        let round = [Vec3::new(-6.0, 0.0, 15.0), Vec3::new(6.0, 0.0, 15.0), Vec3::new(6.0, 0.0, 25.0), Vec3::new(-6.0, 0.0, 25.0)];
        assert!(check(&world, &round, 0.3, 0.1).is_empty());
    }

    fn gate(at: Vec3, n: Vec3) -> Opening {
        Opening { center: at, normal: n, half_u: n.cross(Vec3::Y).normalize() * 2.0, half_v: Vec3::Y * 1.6 }
    }

    /// What `cost` adds to the lap for gates not flown through properly, on
    /// a line through two gates and the free points `after` each.
    fn slant(after: [Vec<Vec3>; 2]) -> f32 {
        let world = World::flat_ground();
        let env = Envelope::measure(&Airframe::Racer.params());
        let gates = vec![gate(Vec3::new(0.0, 3.0, 0.0), Vec3::X), gate(Vec3::new(40.0, 3.0, 0.0), Vec3::X)];
        let mut planner = Planner::new(gates, after.to_vec(), &env, &world, 0.3);
        planner.one_way = true;
        let (cost, line) = planner.cost();
        cost - line.lap - line.blocked as f32 * BLOCKED
    }

    #[test]
    fn a_line_that_touches_a_gate_and_turns_back_is_not_through_it() {
        let out = vec![Vec3::new(20.0, 3.0, 0.0)];
        // Round behind the first gate and through it.
        let round = vec![Vec3::new(50.0, 3.0, 10.0), Vec3::new(20.0, 3.0, 20.0), Vec3::new(-10.0, 3.0, 10.0), Vec3::new(-10.0, 3.0, -3.0)];
        assert_eq!(slant([out.clone(), round]), 0.0);
        // To its opening from the side it is flown out to, and away again:
        // the points before and after it are still one after the other
        // along the way it faces.
        let back = vec![Vec3::new(50.0, 3.0, 10.0), Vec3::new(20.0, 3.0, 20.0), Vec3::new(10.0, 3.0, -3.0)];
        assert!(slant([out, back]) > 1.0);
    }

    #[test]
    fn a_gate_facing_the_one_before_is_flown_from_behind_and_right_through() {
        let world = World::flat_ground();
        let gates = vec![
            gate(Vec3::new(0.0, 3.0, 0.0), Vec3::X),
            gate(Vec3::new(30.5, 3.0, 0.0), Vec3::NEG_X),
            gate(Vec3::new(15.0, 3.0, 40.3), Vec3::NEG_X),
        ];
        let stop = AtomicBool::new(false);
        let line = plan_routed(&DroneParams::default(), &world, &gates, Duration::from_secs(6), 0.05, 1.0, &stop).expect("a way");
        assert_eq!(line.blocked, 0);
        let m = line.points.len();
        for (i, g) in gates.iter().enumerate() {
            // Every crossing of its plane within 4 m of its middle is the
            // way it faces, and the line is behind it before and ahead of
            // it after, not only at it.
            let side = |k: usize| (line.points[k % m].0 - g.center).dot(g.normal);
            let near: Vec<usize> = (0..m).filter(|&k| line.points[k].0.distance(g.center) < 4.0).collect();
            let crossings: Vec<usize> = near.iter().copied().filter(|&k| (side(k) < 0.0) != (side(k + 1) < 0.0)).collect();
            assert!(!crossings.is_empty() && crossings.iter().all(|&k| side(k) < 0.0), "gate {i}: {crossings:?}");
            let sides = near.iter().map(|&k| side(k));
            let (behind, ahead) = (sides.clone().fold(f32::MAX, f32::min), sides.fold(f32::MIN, f32::max));
            assert!(behind < -0.3 && ahead > 0.3, "gate {i}: from {behind} m to {ahead} m");
        }
    }

    #[test]
    fn turning_right_round_takes_the_speed_off() {
        // Out along a straight and back along it, 30 m each way.
        let env = Envelope::measure(&Airframe::Racer.params());
        let mut points: Vec<Vec3> = (0..40).map(|i| Vec3::new(i as f32 * 0.75, 3.0, 0.0)).collect();
        points.extend((1..40).rev().map(|i| Vec3::new(i as f32 * 0.75 + 0.3, 3.0, 0.0)));
        let (v, lap) = profile(&points, &env);
        assert!(v[39] < 8.0 && v[0] < 8.0, "round at {} and {} m/s", v[39], v[0]);
        assert!(v[20] > 15.0, "{}", v[20]);
        assert!(lap > 1.8, "{lap} s");
    }

    #[test]
    fn a_way_does_not_go_through_a_sheet_close_by() {
        // A sheet 12 m wide and 8 m high, and the ends of the way either
        // side of it, from right at it to well away.
        let mut world = World::flat_ground();
        let up = Vec3::Y * 8.0;
        let (a, b) = (Vec3::new(0.0, 0.0, -6.0), Vec3::new(0.0, 0.0, 6.0));
        world.add_triangles(vec![a, b, b + up, a, b + up, a + up]);
        for half in [0.8, 1.2, 1.7, 2.5, 4.0, 10.0] {
            for z in [0.0, 0.3] {
                let (from, to) = (Vec3::new(-half, 3.0, z), Vec3::new(half + 0.1, 3.0, z));
                let way = route(&world, 0.3, from, to).expect("a way");
                assert!(way.len() > 2, "from {from}: {way:?}");
                for (i, s) in way.windows(2).enumerate() {
                    assert!(!crosses(&world, s[0], s[1]), "from {from}: {way:?}");
                    // A stretch left by dropping corners (longer than any
                    // step of the grid) is clear all along, between the ends.
                    if s[0].distance(s[1]) > 2.0 && i > 0 && i + 2 < way.len() {
                        assert!(!world.sweep_blocked(s[0], s[1], 0.3), "from {from}: {way:?}");
                    }
                }
            }
        }
    }

    #[test]
    fn a_plan_stops_when_told() {
        let world = World::flat_ground();
        let gates = ring(30.0, 6);
        let stop = AtomicBool::new(true);
        let began = Instant::now();
        let _ = plan_with(&Airframe::Racer.params(), &world, &gates, Duration::from_secs(30), 0.0, &stop);
        assert!(began.elapsed() < Duration::from_secs(2), "{:?}", began.elapsed());
    }

    /// The game keeps lines worked out by this planner, and ships some:
    /// its version number must be this one, or it would use stale ones.
    #[test]
    fn the_game_knows_the_planner_version() {
        let script = include_str!("../../../godot/racing_line.gd");
        let line = script
            .lines()
            .find(|l| l.starts_with("const VERSION"))
            .expect("racing_line.gd has a VERSION");
        let number: u32 = line.rsplit(' ').next().unwrap().trim().parse().unwrap();
        assert_eq!(number, VERSION, "godot/racing_line.gd's VERSION is not racing_line::VERSION");
    }
}
