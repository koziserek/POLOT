//! A way from gate to gate for a ball of the craft's room, among the walls
//! and tunnels of a town as in open air: a grid search over the course's
//! whole box, cheap in the open (a map of where the surfaces are says which
//! cells need no look at the world at all), exact near surfaces. Each gate
//! is left and reached on its proper side: its opening is a wall that may
//! be crossed one way only, so the shortest way in at its back does not do.

use std::collections::{BinaryHeap, HashMap};
use std::hash::{BuildHasherDefault, Hasher};

use glam::{IVec3, Vec3};

use crate::racing_line::Opening;
use crate::world::{Hit, World};

/// Cell numbers scattered by a multiplication: the maps here are most of
/// the search's work.
#[derive(Default)]
struct Mul(u64);
impl Hasher for Mul {
    fn finish(&self) -> u64 {
        self.0
    }
    fn write(&mut self, _: &[u8]) {
        unreachable!()
    }
    fn write_u32(&mut self, i: u32) {
        self.0 = (i as u64 ^ 0x9E37_79B9).wrapping_mul(0x9E37_79B9_7F4A_7C15).rotate_left(29);
    }
}
type Map<V> = HashMap<u32, V, BuildHasherDefault<Mul>>;

const OPEN: u8 = 0;
const NEAR: u8 = 1;
const NEAR_FREE: u8 = 2;
const NEAR_BLOCKED: u8 = 3;
const SURFACE: u8 = 4;

/// Where the surfaces are, on cells of `h` m over a box.
pub struct Field {
    lo: Vec3,
    h: f32,
    dims: IVec3,
    /// Per cell: OPEN (no surface within `ring` cells: clear without
    /// looking), or NEAR (to be looked at in the world, once).
    cells: Vec<u8>,
    grounds: Vec<f32>,
    radius: f32,
}

impl Field {
    fn index(&self, c: IVec3) -> Option<u32> {
        if c.cmplt(IVec3::ZERO).any() || c.cmpge(self.dims).any() {
            return None;
        }
        Some((c.x + self.dims.x * (c.y + self.dims.y * c.z)) as u32)
    }

    fn cell(&self, i: u32) -> IVec3 {
        let i = i as i32;
        IVec3::new(i % self.dims.x, (i / self.dims.x) % self.dims.y, i / (self.dims.x * self.dims.y))
    }

    fn at(&self, c: IVec3) -> Vec3 {
        self.lo + (c.as_vec3() + 0.5) * self.h
    }

    fn cell_of(&self, p: Vec3) -> IVec3 {
        ((p - self.lo) / self.h).floor().as_ivec3()
    }

    /// The surfaces of `world` inside the box, and round them the cells
    /// that a ball of `radius` (and a little more) might touch.
    pub fn build(world: &World, lo: Vec3, hi: Vec3, h: f32, radius: f32) -> Field {
        let dims = ((hi - lo) / h).ceil().as_ivec3();
        let count = dims.x as usize * dims.y as usize * dims.z as usize;
        let mut f = Field { lo, h, dims, cells: vec![OPEN; count], grounds: Vec::new(), radius };
        let mut cells = std::mem::take(&mut f.cells);
        let grounds = {
            let fr = &f;
            world.surfaces(|a, b, c| {
                let (tlo, thi) = (a.min(b).min(c), a.max(b).max(c));
                if thi.cmplt(lo).any() || tlo.cmpgt(hi).any() {
                    return;
                }
                // Points over the triangle no more than half a cell apart.
                let longest = (b - a).length().max((c - a).length()).max((c - b).length());
                let n = ((longest / (0.5 * h)).ceil() as usize).max(1);
                for i in 0..=n {
                    for j in 0..=(n - i) {
                        let (u, v) = (i as f32 / n as f32, j as f32 / n as f32);
                        let p = a + (b - a) * u + (c - a) * v;
                        let cell = ((p - lo) / h).floor().as_ivec3();
                        if let Some(k) = fr.index(cell) {
                            cells[k as usize] = SURFACE;
                        }
                    }
                }
            })
        };
        f.grounds = grounds;
        // Cells within `ring` of a surface cell, along each axis in turn.
        let ring = ((radius + 0.25 * h) / h).ceil() as i32 + 1;
        let (nx, ny, nz) = (dims.x as usize, dims.y as usize, dims.z as usize);
        let strides = [(1usize, nx), (nx, ny), (nx * ny, nz)];
        for (axis, &(stride, len)) in strides.iter().enumerate() {
            let lines = count / len;
            let mut line = vec![0u8; len];
            for l in 0..lines {
                // The first cell of line l along this axis.
                let base = match axis {
                    0 => l * nx,
                    1 => (l / nx) * nx * ny + l % nx,
                    _ => l,
                };
                let mut any = false;
                for (k, slot) in line.iter_mut().enumerate() {
                    *slot = cells[base + k * stride];
                    any |= *slot != OPEN;
                }
                if !any {
                    continue;
                }
                let mut since = i32::MAX / 2;
                for k in 0..len {
                    since = if line[k] != OPEN { 0 } else { since + 1 };
                    if since <= ring && cells[base + k * stride] == OPEN {
                        cells[base + k * stride] = NEAR;
                    }
                }
                since = i32::MAX / 2;
                for k in (0..len).rev() {
                    since = if line[k] != OPEN { 0 } else { since + 1 };
                    if since <= ring && cells[base + k * stride] == OPEN {
                        cells[base + k * stride] = NEAR;
                    }
                }
            }
        }
        for c in cells.iter_mut() {
            if *c == SURFACE {
                *c = NEAR;
            }
        }
        f.cells = cells;
        f
    }

    fn near(&self, i: u32) -> bool {
        self.cells[i as usize] != OPEN
    }

    /// Whether the craft's room (and a quarter of a cell) is clear at the
    /// middle of cell `i`.
    fn free(&mut self, world: &World, i: u32, hits: &mut Vec<Hit>) -> bool {
        match self.cells[i as usize] {
            OPEN | NEAR_FREE => {
                if self.grounds.is_empty() {
                    return true;
                }
                let y = self.at(self.cell(i)).y - self.radius - 0.25 * self.h;
                self.grounds.iter().all(|&g| y > g)
            }
            NEAR_BLOCKED => false,
            _ => {
                hits.clear();
                world.sphere_hits(self.at(self.cell(i)), self.radius + 0.25 * self.h, hits);
                let ok = hits.is_empty();
                self.cells[i as usize] = if ok { NEAR_FREE } else { NEAR_BLOCKED };
                ok && self.free(world, i, hits)
            }
        }
    }
}

/// Whether the way a gate faces is the way it is flown. One lying flat, to
/// be dived or climbed through, may be flown either way.
pub fn one_way(g: &Opening) -> bool {
    g.normal.normalize_or_zero().y.abs() < 0.7
}

/// A gate as a wall flown through one way only: its opening and `wing` m
/// round it. Whether the straight way from `a` to `b` goes through it,
/// other than into its middle or out of it the way it is flown.
fn through(g: &Opening, wing: f32, a: Vec3, b: Vec3) -> bool {
    let n = g.normal.normalize_or_zero();
    let (da, db) = ((a - g.center).dot(n), (b - g.center).dot(n));
    if !one_way(g) {
        return false;
    }
    let (lu, lv) = (g.half_u.length(), g.half_v.length());
    let across = |p: Vec3| ((p - g.center).dot(g.half_u) / lu, (p - g.center).dot(g.half_v) / lv);
    match (on_plane(da), on_plane(db)) {
        (false, false) => da * db < 0.0 && in_wall(g, wing, a + (b - a) * (da / (da - db))),
        // An end on the plane is on neither side of it, and every leg has
        // such ends, the middles of its gates. To the gate's middle from
        // the side it is flown out to, or from it to the side it is flown
        // in from, is through the wall; an end anywhere else on the plane
        // only touches it (the middle of the next gate, beside this one).
        (false, true) => da > 0.0 && b == g.center,
        (true, false) => db < 0.0 && a == g.center,
        // Along the plane: wherever that is in the wall.
        (true, true) => {
            let ((u, v), (bu, bv)) = (across(a), across(b));
            let (mut first, mut last) = (0.0f32, 1.0f32);
            for (p, d, half) in [(u, bu - u, lu + wing), (v, bv - v, lv + wing)] {
                if d.abs() < 1e-6 {
                    if p.abs() > half {
                        return false;
                    }
                } else {
                    let (t0, t1) = ((-half - p) / d, (half - p) / d);
                    first = first.max(t0.min(t1));
                    last = last.min(t0.max(t1));
                }
            }
            first <= last
        }
    }
}

/// Whether that far from a plane is on it.
fn on_plane(d: f32) -> bool {
    d.abs() < 1e-4
}

/// Whether `p`, on the plane of the gate's opening, is in its wall.
fn in_wall(g: &Opening, wing: f32, p: Vec3) -> bool {
    let p = p - g.center;
    let (lu, lv) = (g.half_u.length(), g.half_v.length());
    (p.dot(g.half_u) / lu).abs() <= lu + wing && (p.dot(g.half_v) / lv).abs() <= lv + wing
}

/// Whether `p` is in the gate's wall: no place for a point of the way,
/// which would come to it from one side and leave it to the other without
/// either stretch being through it.
fn walled(g: &Opening, wing: f32, p: Vec3) -> bool {
    one_way(g) && on_plane((p - g.center).dot(g.normal.normalize_or_zero())) && in_wall(g, wing, p)
}

/// From the middle of `from`, out of it the way it is flown, to the middle
/// of `to`, into it the way it is flown: the points where the way turns.
/// `craft` is the craft's own room, all that is kept in the gates; elsewhere
/// it is the field's. `greed` 1 finds the shortest way on the grid; more
/// looks at less and may find a longer one. None if there is no way among
/// the first `most` cells looked at, or `stop` says so.
#[allow(clippy::too_many_arguments)]
pub fn leg(
    world: &World,
    field: &mut Field,
    craft: f32,
    from: &Opening,
    to: &Opening,
    wing: f32,
    greed: f32,
    most: usize,
    stop: &dyn Fn() -> bool,
) -> Option<Vec<Vec3>> {
    let radius = field.radius;
    let h = field.h;
    let mut hits = Vec::new();
    // The cells a gate's middle is joined to, on the side `sign` of it.
    let mut portal = |field: &mut Field, g: &Opening, sign: f32| -> Vec<(u32, f32)> {
        let n = g.normal.normalize_or_zero() * sign;
        let mut out = Vec::new();
        let middle = field.cell_of(if one_way(g) { g.center + n * 1.5 * h } else { g.center });
        for dx in -3..=3 {
            for dy in -3..=3 {
                for dz in -3..=3 {
                    let c = middle + IVec3::new(dx, dy, dz);
                    let Some(i) = field.index(c) else { continue };
                    let q = field.at(c);
                    let ahead = (q - g.center).dot(n);
                    let ahead = if one_way(g) { ahead } else { ahead.abs() };
                    if ahead < 0.5 * h || q.distance(g.center) > 3.5 * h {
                        continue;
                    }
                    if field.free(world, i, &mut hits) && !world.sweep_blocked(g.center, q, craft) {
                        out.push((i, q.distance(g.center)));
                    }
                }
            }
        }
        out
    };
    let starts = portal(field, from, 1.0);
    let ends: Map<f32> = portal(field, to, -1.0).into_iter().collect();
    if starts.is_empty() || ends.is_empty() {
        return None;
    }
    const GOAL: u32 = u32::MAX;
    let goal = to.center;
    let key = |f: f32| std::cmp::Reverse(f.max(0.0).to_bits());
    let mut open = BinaryHeap::new();
    let mut cost: Map<f32> = Map::default();
    let mut came: Map<u32> = Map::default();
    let mut closed: Map<()> = Map::default();
    for &(i, d) in &starts {
        cost.insert(i, d);
        open.push((key(d + greed * field.at(field.cell(i)).distance(goal)), i));
    }
    let mut expanded = 0;
    let mut reached = false;
    while let Some((_, i)) = open.pop() {
        if i == GOAL {
            reached = true;
            break;
        }
        if closed.insert(i, ()).is_some() {
            continue;
        }
        expanded += 1;
        if expanded > most || (expanded % 4096 == 0 && stop()) {
            break;
        }
        let here = cost[&i];
        let c = field.cell(i);
        let pc = field.at(c);
        if let Some(&d) = ends.get(&i) {
            let g = here + d;
            if cost.get(&GOAL).is_none_or(|&old| g < old) {
                cost.insert(GOAL, g);
                came.insert(GOAL, i);
                open.push((key(g), GOAL));
            }
        }
        let near_here = field.near(i);
        for dx in -1..=1 {
            for dy in -1..=1 {
                for dz in -1..=1 {
                    if dx == 0 && dy == 0 && dz == 0 {
                        continue;
                    }
                    let d = IVec3::new(dx, dy, dz);
                    let Some(j) = field.index(c + d) else { continue };
                    if closed.contains_key(&j) {
                        continue;
                    }
                    let g = here + d.as_vec3().length() * h;
                    if cost.get(&j).is_some_and(|&old| g >= old) {
                        continue;
                    }
                    let pn = field.at(c + d);
                    if through(from, wing, pc, pn) || through(to, wing, pc, pn) || walled(from, wing, pn) || walled(to, wing, pn) {
                        continue;
                    }
                    if !field.free(world, j, &mut hits) {
                        continue;
                    }
                    if (near_here || field.near(j)) && world.sweep_blocked(pc, pn, radius) {
                        continue;
                    }
                    cost.insert(j, g);
                    came.insert(j, i);
                    open.push((key(g + greed * pn.distance(goal)), j));
                }
            }
        }
    }
    if !reached {
        return None;
    }
    let mut path = vec![to.center];
    let mut i = came[&GOAL];
    loop {
        path.push(field.at(field.cell(i)));
        match came.get(&i) {
            Some(&p) => i = p,
            None => break,
        }
    }
    path.push(from.center);
    path.reverse();
    // The corners that matter: a point is dropped when the craft's room and
    // some slack is clear straight past it (and no gate's wall is crossed).
    let slack = 0.3;
    let clear = |a: Vec3, b: Vec3, r: f32| !world.sweep_blocked(a, b, r) && !through(from, wing, a, b) && !through(to, wing, a, b);
    let mut kept = vec![path[0]];
    let mut i = 0;
    while i < path.len() - 1 {
        let mut j = (i + 80).min(path.len() - 1);
        // (The first and last stretch are through the gates: the craft's own room.)
        while j > i + 1 && !clear(path[i], path[j], if i == 0 || j == path.len() - 1 { craft } else { radius + slack }) {
            // Fewer looks: back off faster from far away.
            j -= ((j - i) / 8).max(1);
        }
        kept.push(path[j]);
        i = j;
    }
    Some(kept)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn gate(at: Vec3, n: Vec3) -> Opening {
        Opening { center: at, normal: n, half_u: n.cross(Vec3::Y).normalize() * 2.0, half_v: Vec3::Y * 1.6 }
    }

    #[test]
    fn a_stretch_with_an_end_in_a_gate_is_through_it_only_the_wrong_way() {
        let g = gate(Vec3::new(30.5, 3.0, 0.0), Vec3::NEG_X);
        let (before, after) = (Vec3::new(35.0, 3.0, 1.0), Vec3::new(26.0, 3.0, -1.0));
        // Into its middle and out of it the way it is flown.
        assert!(!through(&g, 5.0, before, g.center));
        assert!(!through(&g, 5.0, g.center, after));
        // In from the side it is flown out to, and out to the side it is
        // flown in from.
        assert!(through(&g, 5.0, after, g.center));
        assert!(through(&g, 5.0, g.center, before));
        // Along its plane in the wall, and past the wall's end.
        assert!(through(&g, 5.0, g.center + Vec3::Z * 8.0, g.center));
        assert!(through(&g, 5.0, g.center + Vec3::Z * 8.0, g.center - Vec3::Z * 8.0));
        assert!(!through(&g, 5.0, g.center + Vec3::Z * 8.0, g.center + Vec3::Z * 9.0));
        // To a point on its plane that is not its middle: only touched.
        assert!(!through(&g, 5.0, after, g.center + Vec3::Z * 4.0));
        assert!(walled(&g, 5.0, g.center + Vec3::Z * 4.0) && !walled(&g, 5.0, g.center + Vec3::Z * 8.0));
        // Right across, either way, as ever.
        assert!(through(&g, 5.0, before, after) && through(&g, 5.0, after, before));
    }

    #[test]
    fn a_gate_facing_the_one_before_is_gone_round_and_entered_the_way_it_is_flown() {
        // The grid's cells have their middles on the second gate's plane.
        let world = World::flat_ground();
        let from = gate(Vec3::new(0.0, 3.0, 0.0), Vec3::X);
        let to = gate(Vec3::new(30.5, 3.0, 0.0), Vec3::NEG_X);
        let mut field = Field::build(&world, Vec3::new(-60.0, -12.0, -60.0), Vec3::new(90.0, 43.0, 60.0), 1.0, 0.5);
        let way = leg(&world, &mut field, 0.45, &from, &to, 5.0, 1.0, 8_000_000, &|| false).expect("a way");
        let length: f32 = way.windows(2).map(|s| s[0].distance(s[1])).sum();
        assert!(length > 36.0, "{length} m: {way:?}");
        let last = way[way.len() - 2];
        assert!((last - to.center).dot(to.normal) < 0.0, "in from {last}");
    }
}
