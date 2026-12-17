//! Occluders for the renderer's occlusion culling, worked out from the
//! solid triangles of a map.
//!
//! An occluder hides whatever is behind it, so one that is larger than the
//! solid it stands for makes things vanish. These are built so that they
//! never are: the ground is cut into square columns (`cell` metres), and a
//! slab of a column is kept only when no triangle passes through it at all
//! (so it is wholly inside or wholly outside the solid) and the surfaces
//! straight above and below it say it is inside (the one above faces up,
//! the one below faces down). Anything thinner than a cell, any opening (an
//! arrow loop, a gate, a gallery, a window) and anything not closed comes
//! out as empty space. The slabs of neighbouring columns are then merged
//! into a few large faces: the outside of the union of the columns.
//!
//! Faces are taken as Godot draws them: the front of a triangle is the side
//! from which its corners run clockwise.

use glam::Vec3;

/// What to build the occluder over.
#[derive(Clone, Debug)]
pub struct Settings {
    /// The area covered (x, z), m.
    pub min_x: f32,
    pub min_z: f32,
    pub max_x: f32,
    pub max_z: f32,
    /// Side of a column, m.
    pub cell: f32,
    /// Heights are rounded inward to steps of this, m (fewer, larger faces).
    pub step: f32,
    /// Slabs thinner than this are left out, m.
    pub min_height: f32,
    /// The lowest height an occluder goes down to (where ground that has
    /// nothing under it is taken to end), m.
    pub floor: f32,
}

/// A triangle mesh: corners and, three by three, the triangles' indices.
#[derive(Clone, Debug, Default)]
pub struct Mesh {
    pub vertices: Vec<Vec3>,
    pub indices: Vec<u32>,
}

/// One triangle of the input, with what the columns need of it.
struct Tri {
    p: [Vec3; 3],
    /// Outward normal (unit).
    n: Vec3,
    /// Ground (the hill, the land): may have nothing under it.
    ground: bool,
}

const FLAT: f32 = 0.05;

/// The occluder for the solids `tris` (three corners each, world space);
/// `ground[i]` marks triangle `i` as ground, whose underside need not be
/// modelled (ground that has no surface under it is solid down to
/// `floor`). Everything else is solid only where it is closed.
pub fn solid_columns(tris: &[[Vec3; 3]], ground: &[bool], s: &Settings) -> Mesh {
    let nx = (((s.max_x - s.min_x) / s.cell).ceil() as usize).max(1);
    let nz = (((s.max_z - s.min_z) / s.cell).ceil() as usize).max(1);
    let mut list: Vec<Tri> = Vec::with_capacity(tris.len());
    for (i, t) in tris.iter().enumerate() {
        let c = (t[1] - t[0]).cross(t[2] - t[0]);
        let len = c.length();
        if !(len > 1e-8) {
            continue;
        }
        let lo = t[0].min(t[1]).min(t[2]);
        let hi = t[0].max(t[1]).max(t[2]);
        if hi.x < s.min_x || lo.x > s.max_x || hi.z < s.min_z || lo.z > s.max_z {
            continue;
        }
        list.push(Tri { p: *t, n: -c / len, ground: ground.get(i).copied().unwrap_or(false) });
    }
    // Which triangles touch which column (counted, then filled in).
    let range = |t: &Tri| {
        let lo = t.p[0].min(t.p[1]).min(t.p[2]);
        let hi = t.p[0].max(t.p[1]).max(t.p[2]);
        let cx = |x: f32| (((x - s.min_x) / s.cell).floor().max(0.0) as usize).min(nx - 1);
        let cz = |z: f32| (((z - s.min_z) / s.cell).floor().max(0.0) as usize).min(nz - 1);
        (cx(lo.x), cx(hi.x), cz(lo.z), cz(hi.z))
    };
    let mut start = vec![0u32; nx * nz + 1];
    for t in &list {
        let (x0, x1, z0, z1) = range(t);
        for z in z0..=z1 {
            for x in x0..=x1 {
                start[z * nx + x + 1] += 1;
            }
        }
    }
    for i in 0..nx * nz {
        start[i + 1] += start[i];
    }
    let mut fill = start.clone();
    let mut items = vec![0u32; start[nx * nz] as usize];
    for (i, t) in list.iter().enumerate() {
        let (x0, x1, z0, z1) = range(t);
        for z in z0..=z1 {
            for x in x0..=x1 {
                let k = z * nx + x;
                items[fill[k] as usize] = i as u32;
                fill[k] += 1;
            }
        }
    }
    // The solid slabs of every column, rows shared out between threads.
    let threads = std::thread::available_parallelism().map(|n| n.get()).unwrap_or(4).min(32);
    let rows_each = nz.div_ceil(threads);
    let mut columns: Vec<Vec<(f32, f32)>> = vec![Vec::new(); nx * nz];
    std::thread::scope(|scope| {
        for (band, chunk) in columns.chunks_mut(rows_each * nx).enumerate() {
            let (list, start, items) = (&list, &start, &items);
            scope.spawn(move || {
                for (k, out) in chunk.iter_mut().enumerate() {
                    let cell = band * rows_each * nx + k;
                    let (x, z) = (cell % nx, cell / nx);
                    let near: Vec<&Tri> = items[start[cell] as usize..start[cell + 1] as usize]
                        .iter()
                        .map(|&i| &list[i as usize])
                        .collect();
                    *out = column(&near, s, s.min_x + x as f32 * s.cell, s.min_z + z as f32 * s.cell);
                }
            });
        }
    });
    surface(&columns, nx, nz, s)
}

/// The solid slabs (bottom, top) of the column whose corner is (x0, z0).
fn column(near: &[&Tri], s: &Settings, x0: f32, z0: f32) -> Vec<(f32, f32)> {
    let (x1, z1) = (x0 + s.cell, z0 + s.cell);
    // The heights each triangle takes up within the column.
    let mut spans: Vec<(f32, f32)> = Vec::with_capacity(near.len());
    for t in near {
        if let Some(span) = clipped_heights(&t.p, x0, x1, z0, z1) {
            spans.push(span);
        }
    }
    if spans.is_empty() {
        return Vec::new();
    }
    spans.sort_by(|a, b| a.0.total_cmp(&b.0));
    // Merged: the stretches of height with some surface in them.
    let mut busy: Vec<(f32, f32)> = Vec::new();
    for (lo, hi) in spans {
        match busy.last_mut() {
            Some(last) if lo <= last.1 + s.min_height => last.1 = last.1.max(hi),
            _ => busy.push((lo, hi)),
        }
    }
    // The gaps between them, each free of any surface across the column.
    let mut out = Vec::new();
    let mut below = s.floor;
    for &(lo, hi) in &busy {
        if lo - below >= s.min_height && is_inside(near, s, x0, z0, below, lo) {
            let bottom = (below / s.step).ceil() * s.step;
            let top = (lo / s.step).floor() * s.step;
            if top - bottom >= s.min_height && out.len() < 32 {
                out.push((bottom, top));
            }
        }
        below = hi;
    }
    out
}

/// Is the free gap `lo..hi` of a column inside the solid? Asked at five
/// points across it, which must all agree: the first surface above faces
/// up, and the first below faces down (or there is none and the one above
/// is ground).
fn is_inside(near: &[&Tri], s: &Settings, x0: f32, z0: f32, lo: f32, hi: f32) -> bool {
    let c = s.cell;
    for (fx, fz) in [(0.5, 0.5), (0.2, 0.2), (0.8, 0.2), (0.2, 0.8), (0.8, 0.8)] {
        let (x, z) = (x0 + fx * c, z0 + fz * c);
        let mut above: Option<(f32, &Tri)> = None;
        let mut under: Option<(f32, &Tri)> = None;
        for t in near {
            if t.n.y.abs() < FLAT {
                continue;
            }
            let Some(y) = height_at(&t.p, x, z) else { continue };
            if y >= hi - 1e-3 {
                if above.is_none_or(|(h, _)| y < h) {
                    above = Some((y, t));
                }
            } else if y <= lo + 1e-3 {
                if under.is_none_or(|(h, _)| y > h) {
                    under = Some((y, t));
                }
            } else {
                // A surface in the gap: it is not free after all.
                return false;
            }
        }
        let Some((_, up)) = above else { return false };
        if up.n.y < FLAT {
            return false;
        }
        match under {
            Some((_, down)) => {
                if down.n.y > -FLAT {
                    return false;
                }
            }
            None => {
                if !up.ground {
                    return false;
                }
            }
        }
    }
    true
}

/// The height of triangle `p` straight above or below (x, z), if it is over
/// that point.
fn height_at(p: &[Vec3; 3], x: f32, z: f32) -> Option<f32> {
    let (a, b, c) = (p[0], p[1], p[2]);
    let d = (b.x - a.x) * (c.z - a.z) - (c.x - a.x) * (b.z - a.z);
    if d.abs() < 1e-9 {
        return None;
    }
    let u = ((x - a.x) * (c.z - a.z) - (c.x - a.x) * (z - a.z)) / d;
    let v = ((b.x - a.x) * (z - a.z) - (x - a.x) * (b.z - a.z)) / d;
    const E: f32 = -1e-5;
    if u < E || v < E || u + v > 1.0 - E {
        return None;
    }
    Some(a.y + u * (b.y - a.y) + v * (c.y - a.y))
}

/// The lowest and highest point of triangle `p` within the square column
/// x0..x1, z0..z1 (edges included), or None if it is not in it.
fn clipped_heights(p: &[Vec3; 3], x0: f32, x1: f32, z0: f32, z1: f32) -> Option<(f32, f32)> {
    let mut poly: Vec<Vec3> = p.to_vec();
    // Clip against each side in turn (Sutherland-Hodgman), keeping what is
    // on the side or inside.
    let planes: [(usize, f32, f32); 4] = [(0, x0, 1.0), (0, x1, -1.0), (2, z0, 1.0), (2, z1, -1.0)];
    for (axis, at, sign) in planes {
        if poly.is_empty() {
            return None;
        }
        let dist = |q: &Vec3| (q[axis] - at) * sign;
        let mut next = Vec::with_capacity(poly.len() + 2);
        for i in 0..poly.len() {
            let (a, b) = (poly[i], poly[(i + 1) % poly.len()]);
            let (da, db) = (dist(&a), dist(&b));
            if da >= 0.0 {
                next.push(a);
            }
            if (da >= 0.0) != (db >= 0.0) {
                let t = da / (da - db);
                next.push(a + (b - a) * t);
            }
        }
        poly = next;
    }
    if poly.is_empty() {
        return None;
    }
    let lo = poly.iter().map(|q| q.y).fold(f32::INFINITY, f32::min);
    let hi = poly.iter().map(|q| q.y).fold(f32::NEG_INFINITY, f32::max);
    Some((lo, hi))
}

/// The outside of the union of all columns' slabs, as few faces as the
/// grid allows: tops and bottoms merged into rectangles of one height,
/// sides merged into strips.
fn surface(columns: &[Vec<(f32, f32)>], nx: usize, nz: usize, s: &Settings) -> Mesh {
    let mut mesh = Mesh::default();
    let key = |y: f32| (y / s.step).round() as i32;
    let at = |x: usize, z: usize| Vec3::new(s.min_x + x as f32 * s.cell, 0.0, s.min_z + z as f32 * s.cell);
    // Tops (facing up) and bottoms (facing down; none at the floor).
    for top in [true, false] {
        // Slabs already part of a face, one bit each (a column has at most 32).
        let mut used: Vec<u32> = vec![0; nx * nz];
        let face_y = |&(lo, hi): &(f32, f32)| if top { hi } else { lo };
        let wanted = |lo: f32| top || lo > s.floor + 1e-3;
        let find = |used: &[u32], cell: usize, k: i32| {
            columns[cell]
                .iter()
                .enumerate()
                .position(|(i, slab)| used[cell] & (1 << i) == 0 && wanted(slab.0) && key(face_y(slab)) == k)
        };
        for z in 0..nz {
            for x in 0..nx {
                let cell = z * nx + x;
                for i in 0..columns[cell].len() {
                    let slab = columns[cell][i];
                    if used[cell] & (1 << i) != 0 || !wanted(slab.0) {
                        continue;
                    }
                    let k = key(face_y(&slab));
                    used[cell] |= 1 << i;
                    let mut w = 1;
                    while x + w < nx {
                        match find(&used, cell + w, k) {
                            Some(j) => {
                                used[cell + w] |= 1 << j;
                                w += 1;
                            }
                            None => break,
                        }
                    }
                    let mut h = 1;
                    'grow: while z + h < nz {
                        let row = (z + h) * nx + x;
                        let mut found = Vec::with_capacity(w);
                        for d in 0..w {
                            match find(&used, row + d, k) {
                                Some(j) => found.push(j),
                                None => break 'grow,
                            }
                        }
                        for (d, j) in found.into_iter().enumerate() {
                            used[row + d] |= 1 << j;
                        }
                        h += 1;
                    }
                    let lift = Vec3::Y * (k as f32 * s.step);
                    let corners = [at(x, z) + lift, at(x + w, z) + lift, at(x + w, z + h) + lift, at(x, z + h) + lift];
                    quad(&mut mesh, corners, if top { Vec3::Y } else { Vec3::NEG_Y });
                }
            }
        }
    }
    // Sides: along x (faces between column x-1 and x, facing -x or +x) and
    // along z, each run of equal stretches merged.
    let empty: Vec<(f32, f32)> = Vec::new();
    for along_x in [true, false] {
        let (lines, len) = if along_x { (nx + 1, nz) } else { (nz + 1, nx) };
        for line in 0..lines {
            let cell = |i: usize, side: usize| -> &Vec<(f32, f32)> {
                // side 0: the column before the line, 1: after.
                let l = line as isize - 1 + side as isize;
                let max = if along_x { nx } else { nz };
                if l < 0 || l as usize >= max {
                    return &empty;
                }
                let l = l as usize;
                if along_x {
                    &columns[i * nx + l]
                } else {
                    &columns[l * nx + i]
                }
            };
            // For each position along the line: stretches solid only before
            // it (face facing forward) and only after it (facing back).
            let mut run: Option<(usize, Vec<(f32, f32, bool)>)> = None;
            for i in 0..=len {
                let here = if i < len {
                    let a = cell(i, 0);
                    let b = cell(i, 1);
                    let mut faces: Vec<(f32, f32, bool)> = Vec::new();
                    for (lo, hi) in minus(a, b) {
                        faces.push((lo, hi, true));
                    }
                    for (lo, hi) in minus(b, a) {
                        faces.push((lo, hi, false));
                    }
                    faces
                } else {
                    Vec::new()
                };
                let same = run.as_ref().is_some_and(|(_, f)| *f == here);
                if !same {
                    if let Some((from, faces)) = run.take() {
                        for (lo, hi, forward) in faces {
                            let (p, q) = if along_x {
                                (Vec3::new(s.min_x + line as f32 * s.cell, 0.0, s.min_z + from as f32 * s.cell),
                                 Vec3::new(s.min_x + line as f32 * s.cell, 0.0, s.min_z + i as f32 * s.cell))
                            } else {
                                (Vec3::new(s.min_x + from as f32 * s.cell, 0.0, s.min_z + line as f32 * s.cell),
                                 Vec3::new(s.min_x + i as f32 * s.cell, 0.0, s.min_z + line as f32 * s.cell))
                            };
                            let out = if along_x { Vec3::X } else { Vec3::Z } * if forward { 1.0 } else { -1.0 };
                            quad(&mut mesh, [p + Vec3::Y * lo, q + Vec3::Y * lo, q + Vec3::Y * hi, p + Vec3::Y * hi], out);
                        }
                    }
                    if !here.is_empty() {
                        run = Some((i, here));
                    }
                }
            }
        }
    }
    mesh
}

/// The stretches of `a` that `b` does not cover (both sorted, disjoint).
fn minus(a: &[(f32, f32)], b: &[(f32, f32)]) -> Vec<(f32, f32)> {
    let mut out = Vec::new();
    for &(lo, hi) in a {
        let mut from = lo;
        for &(blo, bhi) in b {
            if bhi <= from || blo >= hi {
                continue;
            }
            if blo > from {
                out.push((from, blo));
            }
            from = from.max(bhi);
            if from >= hi {
                break;
            }
        }
        if from < hi {
            out.push((from, hi));
        }
    }
    out
}

/// Add a quad (corners in order round it) facing `out`.
fn quad(mesh: &mut Mesh, mut p: [Vec3; 4], out: Vec3) {
    // Front faces run clockwise: their (b - a) x (c - a) points inward.
    if (p[1] - p[0]).cross(p[2] - p[0]).dot(out) > 0.0 {
        p.reverse();
    }
    let base = mesh.vertices.len() as u32;
    mesh.vertices.extend_from_slice(&p);
    mesh.indices.extend_from_slice(&[base, base + 1, base + 2, base, base + 2, base + 3]);
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A closed box as Godot's meshes have them (clockwise fronts).
    fn cube(lo: Vec3, hi: Vec3) -> Vec<[Vec3; 3]> {
        let mut m = Mesh::default();
        let c = |x: f32, y: f32, z: f32| Vec3::new(if x > 0.0 { hi.x } else { lo.x }, if y > 0.0 { hi.y } else { lo.y }, if z > 0.0 { hi.z } else { lo.z });
        quad(&mut m, [c(0., 1., 0.), c(1., 1., 0.), c(1., 1., 1.), c(0., 1., 1.)], Vec3::Y);
        quad(&mut m, [c(0., 0., 0.), c(1., 0., 0.), c(1., 0., 1.), c(0., 0., 1.)], Vec3::NEG_Y);
        quad(&mut m, [c(0., 0., 0.), c(0., 1., 0.), c(0., 1., 1.), c(0., 0., 1.)], Vec3::NEG_X);
        quad(&mut m, [c(1., 0., 0.), c(1., 1., 0.), c(1., 1., 1.), c(1., 0., 1.)], Vec3::X);
        quad(&mut m, [c(0., 0., 0.), c(1., 0., 0.), c(1., 1., 0.), c(0., 1., 0.)], Vec3::NEG_Z);
        quad(&mut m, [c(0., 0., 1.), c(1., 0., 1.), c(1., 1., 1.), c(0., 1., 1.)], Vec3::Z);
        tris(&m)
    }

    fn tris(m: &Mesh) -> Vec<[Vec3; 3]> {
        m.indices.chunks(3).map(|t| [m.vertices[t[0] as usize], m.vertices[t[1] as usize], m.vertices[t[2] as usize]]).collect()
    }

    fn settings() -> Settings {
        Settings { min_x: -20.0, min_z: -20.0, max_x: 20.0, max_z: 20.0, cell: 1.0, step: 0.25, min_height: 0.5, floor: -10.0 }
    }

    /// The occluder's extent.
    fn bounds(m: &Mesh) -> (Vec3, Vec3) {
        let lo = m.vertices.iter().fold(Vec3::splat(f32::INFINITY), |a, &b| a.min(b));
        let hi = m.vertices.iter().fold(Vec3::splat(f32::NEG_INFINITY), |a, &b| a.max(b));
        (lo, hi)
    }

    #[test]
    fn a_box_gives_a_box_no_larger() {
        let solid = cube(Vec3::new(-3.3, 0.0, -2.2), Vec3::new(4.6, 7.9, 5.5));
        let m = solid_columns(&solid, &vec![false; solid.len()], &settings());
        assert!(!m.indices.is_empty());
        let (lo, hi) = bounds(&m);
        assert!(lo.x >= -3.3 && lo.z >= -2.2 && lo.y >= 0.0, "{lo}");
        assert!(hi.x <= 4.6 && hi.z <= 5.5 && hi.y <= 7.9, "{hi}");
        // The columns wholly inside it: x -3..4, z -2..5, y 0..7.75.
        assert_eq!((lo.x, lo.z, hi.x, hi.z), (-3.0, -2.0, 4.0, 5.0));
        assert_eq!((lo.y, hi.y), (0.0, 7.75));
        // Merged: six faces.
        assert_eq!(m.indices.len(), 6 * 6);
    }

    #[test]
    fn open_or_thin_things_give_nothing() {
        // A box with its top missing.
        let mut open = cube(Vec3::new(0.0, 0.0, 0.0), Vec3::new(6.0, 6.0, 6.0));
        open.drain(0..2);
        assert!(solid_columns(&open, &vec![false; open.len()], &settings()).indices.is_empty());
        // A wall thinner than a column.
        let thin = cube(Vec3::new(0.2, 0.0, 0.0), Vec3::new(0.9, 6.0, 10.0));
        assert!(solid_columns(&thin, &vec![false; thin.len()], &settings()).indices.is_empty());
        // A floating roof plane over ground: not solid under it.
        let mut scene = cube(Vec3::new(-10.0, -5.0, -10.0), Vec3::new(10.0, 0.0, 10.0));
        let ground = vec![true; scene.len()];
        let mut roof = Mesh::default();
        quad(&mut roof, [Vec3::new(-3.0, 4.0, -3.0), Vec3::new(3.0, 4.0, -3.0), Vec3::new(3.0, 4.0, 3.0), Vec3::new(-3.0, 4.0, 3.0)], Vec3::Y);
        scene.extend(tris(&roof));
        let mut flags = ground.clone();
        flags.resize(scene.len(), false);
        let m = solid_columns(&scene, &flags, &settings());
        let (_, hi) = bounds(&m);
        assert!(hi.y <= 0.0, "{hi}");
    }

    #[test]
    fn a_gap_through_a_wall_stays_open() {
        // A wall 4 m thick with a passage 2 m wide and 3 m high through it
        // (along z): two piers and a lintel.
        let mut wall = cube(Vec3::new(-6.0, 0.0, 0.0), Vec3::new(-1.0, 8.0, 4.0));
        wall.extend(cube(Vec3::new(1.0, 0.0, 0.0), Vec3::new(6.0, 8.0, 4.0)));
        wall.extend(cube(Vec3::new(-1.0, 3.0, 0.0), Vec3::new(1.0, 8.0, 4.0)));
        let m = solid_columns(&wall, &vec![false; wall.len()], &settings());
        assert!(!m.indices.is_empty());
        // No occluder face reaches into the passage x -1..1, y 0..3.
        for t in tris(&m) {
            let lo = t[0].min(t[1]).min(t[2]);
            let hi = t[0].max(t[1]).max(t[2]);
            let in_passage = lo.x < 1.0 - 1e-4 && hi.x > -1.0 + 1e-4 && lo.y < 3.0 - 1e-4 && lo.z < 4.0 && hi.z > 0.0;
            assert!(!in_passage, "{t:?}");
        }
    }

    #[test]
    fn ground_is_solid_below_its_top() {
        // An open height field: a terrace 10 m up next to one at 0.
        let mut m = Mesh::default();
        quad(&mut m, [Vec3::new(-10.0, 0.0, -10.0), Vec3::new(0.0, 0.0, -10.0), Vec3::new(0.0, 0.0, 10.0), Vec3::new(-10.0, 0.0, 10.0)], Vec3::Y);
        quad(&mut m, [Vec3::new(0.0, 10.0, -10.0), Vec3::new(10.0, 10.0, -10.0), Vec3::new(10.0, 10.0, 10.0), Vec3::new(0.0, 10.0, 10.0)], Vec3::Y);
        quad(&mut m, [Vec3::new(0.0, 0.0, -10.0), Vec3::new(0.0, 10.0, -10.0), Vec3::new(0.0, 10.0, 10.0), Vec3::new(0.0, 0.0, 10.0)], Vec3::NEG_X);
        let t = tris(&m);
        let out = solid_columns(&t, &vec![true; t.len()], &settings());
        let (lo, hi) = bounds(&out);
        assert_eq!(hi.y, 10.0);
        assert_eq!(lo.y, -10.0);
        // The cliff face is kept where it is, not moved out.
        for v in &out.vertices {
            if v.y > 0.0 + 1e-4 {
                assert!(v.x >= 0.0, "{v}");
            }
        }
    }
}
