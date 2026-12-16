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

use std::time::{Duration, Instant};

use glam::{Quat, Vec3};

use crate::dynamics::{State, Surroundings};
use crate::params::{DroneParams, MAX_ROTORS, MAX_SURFACES};
use crate::world::World;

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
    /// Points of the line inside something solid: 0 for a clean line.
    pub blocked: u32,
    /// Where those are.
    pub stuck: Vec<Vec3>,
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
    /// Per segment of the spline, its samples and how many are blocked.
    cache: Vec<Option<(Vec<Vec3>, u32)>>,
}

/// Penalty per blocked sample, s.
const BLOCKED: f32 = 5.0;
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
                for &q in &seg {
                    hits.clear();
                    self.world.sphere_hits(q, self.radius, &mut hits);
                    if !hits.is_empty() {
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

    /// Lap time plus penalties.
    fn cost(&mut self) -> (f32, Line) {
        let (points, blocked) = self.samples();
        let (speeds, lap) = profile(&points, self.env);
        // Through each opening at a fair angle, not sliding along it.
        let k = self.points();
        let n = k.len();
        let mut slant = 0.0;
        for (j, knot) in self.knots.iter().enumerate() {
            if let Knot::Gate(i) = *knot {
                let t = (k[(j + 1) % n] - k[(j + n - 1) % n]).normalize_or_zero();
                let square = t.dot(self.gates[i].normal.normalize_or_zero()).abs();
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
    use std::cmp::Reverse;
    use std::collections::{BinaryHeap, HashMap};
    let span = from.distance(to);
    let cell = (span / 60.0).clamp(1.0, 3.0);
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
        // Close enough: the last cell or two may sit in the gate's frame.
        if (c - goal).abs().max_element() <= 1 {
            reached = Some(c);
            break;
        }
        expanded += 1;
        if expanded > 60_000 {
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
                    // The first cells may touch the gate it leaves.
                    let near_start = (next - start).abs().max_element() <= 1;
                    if !near_start && !clear(next, &mut hits) {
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
    // way past it is clear.
    let mut kept = vec![path[0]];
    let mut i = 0;
    while i < path.len() - 1 {
        let mut j = path.len() - 1;
        while j > i + 1 {
            let (a, b) = (path[i], path[j]);
            let steps = (a.distance(b) / (0.5 * cell)).ceil() as usize;
            let ok = (1..steps).all(|s| {
                hits.clear();
                world.sphere_hits(a.lerp(b, s as f32 / steps as f32), radius, &mut hits);
                hits.is_empty()
            });
            if ok {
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
        if denom > 1e-6 && cross.length() > 1e-6 {
            let kappa = 2.0 * cross.length() / denom;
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
    let began = Instant::now();
    let env = Envelope::measure(p);
    let radius = clearance(p);
    // Keep the middle of the craft its own size inside each opening.
    let gates: Vec<Opening> = gates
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
        .collect();
    let n = gates.len();
    if n < 2 {
        return Line::default();
    }
    // Free points along each leg: on a clear way between the gates where
    // the straight one is blocked (about every 12 m), else evenly along it
    // (about every 25 m).
    let mut hits = Vec::new();
    let mut blocked_between = |a: Vec3, b: Vec3| {
        let steps = (a.distance(b) / 0.5).ceil().max(1.0) as usize;
        (1..steps).any(|s| {
            hits.clear();
            world.sphere_hits(a.lerp(b, s as f32 / steps as f32), radius, &mut hits);
            !hits.is_empty()
        })
    };
    let mut legs = Vec::with_capacity(n);
    for i in 0..n {
        let (a, b) = (gates[i].center, gates[(i + 1) % n].center);
        let mut corners = vec![a, b];
        let mut every = 25.0;
        if blocked_between(a, b) {
            if let Some(way) = route(world, radius, a, b) {
                corners = way;
                every = 12.0;
            }
        }
        let mut leg = Vec::new();
        for w in corners.windows(2) {
            let pieces = ((w[0].distance(w[1]) / every).round() as usize).max(1);
            for s in 0..pieces {
                leg.push(w[0].lerp(w[1], (s as f32 + 0.5) / pieces as f32));
            }
            if w[1] != b {
                leg.push(w[1]);
            }
        }
        legs.push(leg);
    }
    let mut planner = Planner::new(gates, legs, &env, world, radius);
    // Long courses: fewer samples, so that the search gets far enough.
    let (first, _) = planner.samples();
    let length: f32 = first.windows(2).map(|w| w[0].distance(w[1])).sum();
    planner.spacing = (length / 1200.0).max(0.75);
    planner.cache.iter_mut().for_each(|c| *c = None);
    let (mut best, mut line) = planner.cost();
    let params = planner.x.len();
    let mut steps: Vec<f32> = (0..params)
        .map(|i| if i < 2 * n { 0.6 } else { 3.0 })
        .collect();
    while began.elapsed() < budget {
        let mut better = false;
        for param in 0..params {
            for sign in [1.0, -1.0] {
                let old = planner.x[param];
                planner.x[param] = old + sign * steps[param];
                let knot = planner.owner[param];
                planner.forget(knot);
                let (c, l) = planner.cost();
                if c < best - 1e-4 {
                    best = c;
                    line = l;
                    better = true;
                    break;
                }
                planner.x[param] = old;
                planner.forget(knot);
            }
            if began.elapsed() >= budget {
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
    let mut hits = Vec::new();
    line.stuck = line
        .points
        .iter()
        .map(|p| p.0)
        .filter(|&q| {
            hits.clear();
            world.sphere_hits(q, radius, &mut hits);
            !hits.is_empty()
        })
        .collect();
    line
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
        assert_eq!(laps.len(), Airframe::ALL.len() - 2);
    }
}
