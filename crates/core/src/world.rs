//! Static collision geometry: the ground and whatever the track is built
//! from. Queried by the sim every step, so it lives in the core and never
//! touches the game engine's physics.

use std::sync::Arc;

use glam::{Quat, Vec3};
use parry3d::bounding_volume::Aabb;
use parry3d::math::Pose;
use parry3d::query::{self, Ray, RayCast, ShapeCastOptions};
use parry3d::shape::{Ball, Cuboid, HalfSpace, Shape, TriMesh};

/// Where a sphere touches the world.
#[derive(Clone, Copy, Debug)]
pub struct Hit {
    /// Unit normal of the obstacle's surface, pointing at the sphere.
    pub normal: Vec3,
    /// How far the sphere has sunk into the obstacle, m.
    pub depth: f32,
}

/// Shapes are shared, so that a copy of a world (one map with each of its
/// race tracks, say) costs little.
#[derive(Clone)]
struct Solid {
    shape: Arc<dyn Shape>,
    pose: Pose,
    /// World-space bounds for a cheap first rejection; `None` for unbounded shapes.
    bounds: Option<Aabb>,
    /// How much a camera finds to track on its surface, 0..1 (see
    /// `World::TEXTURED`).
    texture: f32,
}

/// What a downward camera sees along a ray: how far, and how much there is
/// on that surface for it to track.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Seen {
    pub distance: f32,
    /// 0..1: `World::TEXTURED`, `PLAIN` or `WATER`, or what the map said.
    pub texture: f32,
}

#[derive(Clone)]
pub struct World {
    solids: Vec<Solid>,
    /// Surfaces that are seen but not solid: water, which the craft falls
    /// through to the bed beneath (the maps make it so).
    water: Vec<Solid>,
    /// The texture given to what is added next.
    texture: f32,
    /// How bright the scene is lit, 0 (dark) to 1 (daylight): set from the
    /// map's time of day. For the optical flow sensor.
    pub light: f32,
}

impl Default for World {
    fn default() -> Self {
        Self { solids: Vec::new(), water: Vec::new(), texture: Self::TEXTURED, light: 1.0 }
    }
}

impl World {
    /// Surface textures, as an optical flow sensor finds them: ground,
    /// grass, stone, anything with a pattern (the default)...
    pub const TEXTURED: f32 = 1.0;
    /// ...a plain painted floor or a smooth wall, little to track...
    pub const PLAIN: f32 = 0.2;
    /// ...and water, glossy and moving, nearly nothing.
    pub const WATER: f32 = 0.08;

    /// The texture of what is added from now on (0..1, see `TEXTURED`).
    pub fn set_texture(&mut self, texture: f32) {
        self.texture = texture.clamp(0.0, 1.0);
    }

    /// Nothing but level ground at y = 0.
    pub fn flat_ground() -> Self {
        let mut world = Self::default();
        world.add_ground(0.0);
        world
    }

    /// Infinite level ground at the given height.
    pub fn add_ground(&mut self, height: f32) {
        self.solids.push(Solid {
            shape: Arc::new(HalfSpace::new(Vec3::Y)),
            pose: Pose::from_translation(Vec3::new(0.0, height, 0.0)),
            bounds: None,
            texture: self.texture,
        });
    }

    /// Endless still water at the given height: seen, not solid.
    pub fn add_water_level(&mut self, height: f32) {
        self.water.push(Solid {
            shape: Arc::new(HalfSpace::new(Vec3::Y)),
            pose: Pose::from_translation(Vec3::new(0.0, height, 0.0)),
            bounds: None,
            texture: Self::WATER,
        });
    }

    /// A water surface as triangles in world coordinates (three vertices
    /// each): seen, not solid. False for degenerate input.
    pub fn add_water_triangles(&mut self, vertices: Vec<Vec3>) -> bool {
        let Some(mesh) = Self::mesh(vertices) else {
            return false;
        };
        let bounds = Some(mesh.compute_aabb(&Pose::IDENTITY));
        self.water.push(Solid { shape: Arc::new(mesh), pose: Pose::IDENTITY, bounds, texture: Self::WATER });
        true
    }

    fn mesh(vertices: Vec<Vec3>) -> Option<TriMesh> {
        let indices: Vec<[u32; 3]> = (0..vertices.len() as u32 / 3)
            .map(|i| [3 * i, 3 * i + 1, 3 * i + 2])
            .collect();
        if indices.is_empty() {
            return None;
        }
        TriMesh::new(vertices, indices).ok()
    }

    /// A solid box with the given full `size`, centred on `center`.
    pub fn add_box(&mut self, center: Vec3, rotation: Quat, size: Vec3) {
        self.add_bounded(
            Arc::new(Cuboid::new(size * 0.5)),
            Pose::from_parts(center, rotation),
        );
    }

    /// A triangle mesh in world coordinates: every three vertices are one
    /// triangle. Degenerate input is ignored and reported as `false`.
    pub fn add_triangles(&mut self, vertices: Vec<Vec3>) -> bool {
        match Self::mesh(vertices) {
            Some(mesh) => {
                self.add_bounded(Arc::new(mesh), Pose::IDENTITY);
                true
            }
            None => false,
        }
    }

    fn add_bounded(&mut self, shape: Arc<dyn Shape>, pose: Pose) {
        let bounds = Some(shape.compute_aabb(&pose));
        self.solids.push(Solid {
            shape,
            pose,
            bounds,
            texture: self.texture,
        });
    }

    /// Distance straight down from `point` to the nearest surface, if there
    /// is one within `reach`.
    pub fn clearance_below(&self, point: Vec3, reach: f32) -> Option<f32> {
        let ray = Ray::new(point, Vec3::NEG_Y);
        let mut nearest: Option<f32> = None;
        for solid in &self.solids {
            if let Some(b) = &solid.bounds {
                let outside = point.x < b.mins.x
                    || point.x > b.maxs.x
                    || point.z < b.mins.z
                    || point.z > b.maxs.z
                    || point.y < b.mins.y
                    || point.y - reach > b.maxs.y;
                if outside {
                    continue;
                }
            }
            if let Some(d) = solid.shape.cast_ray(&solid.pose, &ray, reach, true) {
                nearest = Some(nearest.map_or(d, |n| n.min(d)));
            }
        }
        nearest
    }

    /// Distance from `origin` along the unit vector `direction` to the
    /// nearest surface, if there is one within `reach`. From inside a solid
    /// it is 0.
    pub fn ray_distance(&self, origin: Vec3, direction: Vec3, reach: f32) -> Option<f32> {
        Self::nearest(&self.solids, origin, direction, reach).map(|(d, _)| d)
    }

    /// What a camera at `origin` looking along the unit vector `direction`
    /// sees within `reach`: the nearest surface, solid or water, and its
    /// texture.
    pub fn look(&self, origin: Vec3, direction: Vec3, reach: f32) -> Option<Seen> {
        let solid = Self::nearest(&self.solids, origin, direction, reach);
        let reach = solid.map_or(reach, |(d, _)| d);
        let (distance, texture) = Self::nearest(&self.water, origin, direction, reach).or(solid)?;
        Some(Seen { distance, texture })
    }

    fn nearest(solids: &[Solid], origin: Vec3, direction: Vec3, reach: f32) -> Option<(f32, f32)> {
        let ray = Ray::new(origin, direction);
        let mut nearest: Option<(f32, f32)> = None;
        for solid in solids {
            let reach = nearest.map_or(reach, |n| n.0);
            if let Some(b) = &solid.bounds {
                if !b.intersects_local_ray(&ray, reach) {
                    continue;
                }
            }
            if let Some(d) = solid.shape.cast_ray(&solid.pose, &ray, reach, true) {
                if nearest.is_none_or(|n| d < n.0) {
                    nearest = Some((d, solid.texture));
                }
            }
        }
        nearest
    }

    /// Whether anything solid lies along the ray from `origin` in the unit
    /// direction `direction`, within `reach`: what stands between a GPS
    /// antenna and a satellite.
    pub fn ray_blocked(&self, origin: Vec3, direction: Vec3, reach: f32) -> bool {
        let ray = Ray::new(origin, direction);
        self.solids.iter().any(|solid| {
            if let Some(b) = &solid.bounds {
                if !b.intersects_local_ray(&ray, reach) {
                    return false;
                }
            }
            solid.shape.intersects_ray(&solid.pose, &ray, reach)
        })
    }

    /// How many solid surfaces the straight line from `a` to `b` passes
    /// through, counting at most `max`: entering and leaving a box are two,
    /// a single-sided wall of triangles is one. For radio links, which lose
    /// so much at each.
    pub fn surfaces_between(&self, a: Vec3, b: Vec3, max: u32) -> u32 {
        let length = a.distance(b);
        if length < 1e-3 {
            return 0;
        }
        let dir = (b - a) / length;
        let (lo, hi) = (a.min(b), a.max(b));
        let mut count = 0;
        for solid in &self.solids {
            if let Some(bb) = &solid.bounds {
                if lo.cmpgt(bb.maxs).any() || hi.cmplt(bb.mins).any() {
                    continue;
                }
            }
            // Walk along the line from one surface of this solid to the next.
            let mut travelled = 0.0;
            while count < max {
                let ray = Ray::new(a + dir * travelled, dir);
                match solid.shape.cast_ray(&solid.pose, &ray, length - travelled, false) {
                    Some(d) => {
                        count += 1;
                        travelled += d + 0.01;
                        if travelled >= length {
                            break;
                        }
                    }
                    None => break,
                }
            }
        }
        count
    }

    /// Whether a ball of `radius` moved straight from `a` to `b` touches
    /// anything solid on the way (or at its start): the whole of the way,
    /// not points along it.
    pub fn sweep_blocked(&self, a: Vec3, b: Vec3, radius: f32) -> bool {
        let ball = Ball::new(radius);
        let pose = Pose::from_translation(a);
        let reach = Vec3::splat(radius);
        let (lo, hi) = (a.min(b) - reach, a.max(b) + reach);
        let mut options = ShapeCastOptions::with_max_time_of_impact(1.0);
        options.stop_at_penetration = true;
        self.solids.iter().any(|solid| {
            if let Some(bounds) = &solid.bounds {
                if hi.cmplt(bounds.mins).any() || lo.cmpgt(bounds.maxs).any() {
                    return false;
                }
            }
            matches!(
                query::cast_shapes(&pose, b - a, &ball, &solid.pose, Vec3::ZERO, solid.shape.as_ref(), options),
                Ok(Some(_))
            )
        })
    }

    /// Every obstacle a sphere overlaps, appended to `hits`.
    pub fn sphere_hits(&self, center: Vec3, radius: f32, hits: &mut Vec<Hit>) {
        let ball = Ball::new(radius);
        let ball_pose = Pose::from_translation(center);
        for solid in &self.solids {
            if let Some(b) = &solid.bounds {
                let reach = Vec3::splat(radius);
                if center.cmplt(b.mins - reach).any() || center.cmpgt(b.maxs + reach).any() {
                    continue;
                }
            }
            if let Ok(Some(c)) =
                query::contact(&solid.pose, solid.shape.as_ref(), &ball_pose, &ball, 0.0)
            {
                if c.dist < 0.0 {
                    hits.push(Hit {
                        normal: c.normal1,
                        depth: -c.dist,
                    });
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_swept_ball_touches_a_mesh_on_the_way() {
        let mut w = World::default();
        w.add_triangles(vec![Vec3::new(-10.0, 0.0, -10.0), Vec3::new(10.0, 0.0, -10.0), Vec3::new(0.0, 0.0, 10.0)]);
        // Along it, closer than the radius (either side), and clear above.
        assert!(w.sweep_blocked(Vec3::new(-1.0, 0.1, 0.0), Vec3::new(1.0, 0.1, 0.0), 0.3));
        assert!(w.sweep_blocked(Vec3::new(-1.0, -0.1, 0.0), Vec3::new(1.0, -0.1, 0.0), 0.3));
        assert!(!w.sweep_blocked(Vec3::new(-1.0, 0.4, 0.0), Vec3::new(1.0, 0.4, 0.0), 0.3));
        // Coming down onto it: only if it gets near enough.
        assert!(!w.sweep_blocked(Vec3::new(0.0, 1.0, 0.0), Vec3::new(0.0, 0.5, 0.0), 0.3));
        assert!(w.sweep_blocked(Vec3::new(0.0, 1.0, 0.0), Vec3::new(0.0, 0.2, 0.0), 0.3));
    }
}
