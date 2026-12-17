//! `OccluderBuilder.solid_columns()`: occluders for occlusion culling worked out
//! from a map's solid triangles (see `polot_core::occluder`), for
//! `maps/occluders.gd`.

use godot::prelude::*;
use polot_core::glam::Vec3;
use polot_core::occluder::{self, Settings};

#[derive(GodotClass)]
#[class(no_init, base=RefCounted)]
pub struct OccluderBuilder;

#[godot_api]
impl OccluderBuilder {
    /// The occluder for a soup of solid triangles (`faces`, three corners
    /// each, world space; clockwise fronts, as Godot's). `ground` has a byte
    /// per triangle, 1 for ground, which is solid down to `floor` when it
    /// has nothing under it. Built over `area` (x, z) in columns `cell` m
    /// across, heights rounded inward to `step`, slabs thinner than
    /// `min_height` left out. Returns {vertices, indices} for an
    /// ArrayOccluder3D.
    #[func]
    fn solid_columns(
        faces: PackedVector3Array,
        ground: PackedByteArray,
        area: Rect2,
        cell: f32,
        step: f32,
        min_height: f32,
        floor: f32,
    ) -> VarDictionary {
        let corners = faces.as_slice();
        let tris: Vec<[Vec3; 3]> = corners
            .chunks_exact(3)
            .map(|t| [0, 1, 2].map(|i| Vec3::new(t[i].x, t[i].y, t[i].z)))
            .collect();
        let flags: Vec<bool> = ground.as_slice().iter().map(|&b| b != 0).collect();
        let settings = Settings {
            min_x: area.position.x,
            min_z: area.position.y,
            max_x: area.position.x + area.size.x,
            max_z: area.position.y + area.size.y,
            cell: cell.max(0.1),
            step: step.max(0.01),
            min_height: min_height.max(0.0),
            floor,
        };
        let mesh = occluder::solid_columns(&tris, &flags, &settings);
        let vertices: Vec<Vector3> = mesh.vertices.iter().map(|v| Vector3::new(v.x, v.y, v.z)).collect();
        let indices: Vec<i32> = mesh.indices.iter().map(|&i| i as i32).collect();
        let mut out = VarDictionary::new();
        out.set("vertices", &PackedVector3Array::from(vertices.as_slice()).to_variant());
        out.set("indices", &PackedInt32Array::from(indices.as_slice()).to_variant());
        out
    }
}
