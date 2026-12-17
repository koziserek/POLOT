//! `MeshMerge`: many placed copies of mesh surfaces baked into one surface,
//! for drawing a square of the citadel's kit pieces as a few meshes instead
//! of thousands of small multimeshes (`godot/maps/kit_lod.gd`).

use godot::prelude::*;

/// Bakes copies of surfaces into one. Only static functions.
#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct MeshMerge {}

#[godot_api]
impl MeshMerge {
    /// One surface made of `parts`, each a Dictionary:
    ///
    /// - `vertex` (PackedVector3Array), `normal` (PackedVector3Array),
    ///   `tangent` (PackedFloat32Array, 4 a vertex, or empty), `uv`
    ///   (PackedVector2Array, or empty): a surface's arrays as
    ///   `surface_get_arrays` gives them;
    /// - `index` (PackedInt32Array): its triangles (any of its levels of
    ///   detail); only the vertices these use are copied;
    /// - `xforms` (PackedFloat32Array): where the copies stand, 12 floats
    ///   each as a MultiMesh's `buffer` has them (rows of the basis, each
    ///   followed by the origin's component);
    /// - `frame` (Transform3D, optional): put before every copy's place (the
    ///   multimesh node's place in the merged mesh's frame);
    /// - `color` (Color, optional): the vertex colour of this part's copies;
    /// - `lods` (Array of PackedInt32Array, optional): simpler forms of the
    ///   same surface (triangles of the same vertices), as many in every
    ///   part.
    ///
    /// Returns a Dictionary with `vertex`, `normal`, `tangent`, `uv`,
    /// `color` (empty if no part had one), `index` and `lods` (the parts'
    /// simpler forms merged alike, level by level). All parts must agree
    /// on having tangents and UVs; a part without them where others have
    /// them gets zeros.
    #[func]
    fn merge(parts: VarArray) -> VarDictionary {
        let mut vertex: Vec<Vector3> = Vec::new();
        let mut normal: Vec<Vector3> = Vec::new();
        let mut tangent: Vec<f32> = Vec::new();
        let mut uv: Vec<Vector2> = Vec::new();
        let mut color: Vec<Color> = Vec::new();
        let mut index: Vec<i32> = Vec::new();
        let mut lods: Vec<Vec<i32>> = Vec::new();
        let mut any_tangent = false;
        let mut any_uv = false;
        let mut any_color = false;
        for part in parts.iter_shared() {
            let Ok(d) = part.try_to::<VarDictionary>() else { continue };
            any_tangent |= d.get("tangent").and_then(|v| v.try_to::<PackedFloat32Array>().ok()).is_some_and(|t| !t.is_empty());
            any_uv |= d.get("uv").and_then(|v| v.try_to::<PackedVector2Array>().ok()).is_some_and(|t| !t.is_empty());
            any_color |= d.get("color").is_some();
        }
        let mut remap: Vec<u32> = Vec::new();
        let mut used: Vec<u32> = Vec::new();
        for part in parts.iter_shared() {
            let Ok(d) = part.try_to::<VarDictionary>() else { continue };
            let get_v3 = |k: &str| d.get(k).and_then(|v| v.try_to::<PackedVector3Array>().ok()).unwrap_or_default();
            let src_v = get_v3("vertex");
            let src_n = get_v3("normal");
            let src_t = d.get("tangent").and_then(|v| v.try_to::<PackedFloat32Array>().ok()).unwrap_or_default();
            let src_uv = d.get("uv").and_then(|v| v.try_to::<PackedVector2Array>().ok()).unwrap_or_default();
            let src_i = d.get("index").and_then(|v| v.try_to::<PackedInt32Array>().ok()).unwrap_or_default();
            let xforms = d.get("xforms").and_then(|v| v.try_to::<PackedFloat32Array>().ok()).unwrap_or_default();
            let frame = d.get("frame").and_then(|v| v.try_to::<Transform3D>().ok()).unwrap_or(Transform3D::IDENTITY);
            let part_color = d.get("color").and_then(|v| v.try_to::<Color>().ok()).unwrap_or(Color::WHITE);
            let part_lods: Vec<PackedInt32Array> = d
                .get("lods")
                .and_then(|v| v.try_to::<VarArray>().ok())
                .map(|a| a.iter_shared().filter_map(|l| l.try_to::<PackedInt32Array>().ok()).collect())
                .unwrap_or_default();
            if lods.len() < part_lods.len() {
                lods.resize(part_lods.len(), Vec::new());
            }
            let (sv, sn, st, suv, si) = (src_v.as_slice(), src_n.as_slice(), src_t.as_slice(), src_uv.as_slice(), src_i.as_slice());
            if sv.is_empty() {
                continue;
            }
            // Without an index the vertices are the triangles.
            let owned: Vec<i32>;
            let si: &[i32] = if si.is_empty() {
                owned = (0..sv.len() as i32).collect();
                &owned
            } else {
                si
            };
            // The vertices these triangles use, in order of first use.
            remap.clear();
            remap.resize(sv.len(), u32::MAX);
            used.clear();
            let mut lists: Vec<Vec<u32>> = Vec::with_capacity(1 + part_lods.len());
            let mut broken = false;
            for list in std::iter::once(si).chain(part_lods.iter().map(|l| l.as_slice())) {
                let mut local: Vec<u32> = Vec::with_capacity(list.len());
                for &i in list {
                    let i = i as usize;
                    if i >= sv.len() {
                        broken = true;
                        break;
                    }
                    if remap[i] == u32::MAX {
                        remap[i] = used.len() as u32;
                        used.push(i as u32);
                    }
                    local.push(remap[i]);
                }
                lists.push(local);
            }
            if broken || lists[0].is_empty() {
                continue;
            }
            for x in xforms.as_slice().chunks_exact(12) {
                let basis = Basis::from_rows(Vector3::new(x[0], x[1], x[2]), Vector3::new(x[4], x[5], x[6]), Vector3::new(x[8], x[9], x[10]));
                let place = frame * Transform3D::new(basis, Vector3::new(x[3], x[7], x[11]));
                let b = place.basis;
                let det = b.determinant();
                if det.abs() < 1e-12 {
                    continue;
                }
                let flip = if det < 0.0 { -1.0 } else { 1.0 };
                // Plain row-major matrices: the loop below runs for every
                // vertex of every copy.
                let m = rows(&b);
                let o = [place.origin.x, place.origin.y, place.origin.z];
                let nm = rows(&b.inverse().transposed());
                let base = vertex.len() as i32;
                vertex.reserve(used.len());
                normal.reserve(used.len());
                for &k in &used {
                    let k = k as usize;
                    let p = sv[k];
                    let p = mul(&m, [p.x, p.y, p.z]);
                    vertex.push(Vector3::new(p[0] + o[0], p[1] + o[1], p[2] + o[2]));
                    let n = sn.get(k).copied().unwrap_or(Vector3::UP);
                    let n = unit(mul(&nm, [n.x, n.y, n.z]), [0.0, 1.0, 0.0]);
                    normal.push(Vector3::new(n[0], n[1], n[2]));
                    if any_tangent {
                        if st.len() >= (k + 1) * 4 {
                            let t = unit(mul(&m, [st[k * 4], st[k * 4 + 1], st[k * 4 + 2]]), [1.0, 0.0, 0.0]);
                            tangent.extend_from_slice(&[t[0], t[1], t[2], st[k * 4 + 3] * flip]);
                        } else {
                            tangent.extend_from_slice(&[1.0, 0.0, 0.0, 1.0]);
                        }
                    }
                    if any_uv {
                        uv.push(suv.get(k).copied().unwrap_or(Vector2::ZERO));
                    }
                    if any_color {
                        color.push(part_color);
                    }
                }
                for (k, local) in lists.iter().enumerate() {
                    let target = if k == 0 { &mut index } else { &mut lods[k - 1] };
                    if det < 0.0 {
                        // A mirrored copy: wind its triangles the other way.
                        for tri in local.chunks_exact(3) {
                            target.extend_from_slice(&[base + tri[0] as i32, base + tri[2] as i32, base + tri[1] as i32]);
                        }
                    } else {
                        target.extend(local.iter().map(|&l| base + l as i32));
                    }
                }
            }
        }
        let mut out = VarDictionary::new();
        out.set("vertex", &PackedVector3Array::from(vertex.as_slice()));
        out.set("normal", &PackedVector3Array::from(normal.as_slice()));
        out.set("tangent", &PackedFloat32Array::from(tangent.as_slice()));
        out.set("uv", &PackedVector2Array::from(uv.as_slice()));
        out.set("color", &PackedColorArray::from(color.as_slice()));
        out.set("index", &PackedInt32Array::from(index.as_slice()));
        let mut levels = VarArray::new();
        for l in &lods {
            levels.push(&PackedInt32Array::from(l.as_slice()).to_variant());
        }
        out.set("lods", &levels.to_variant());
        out
    }
}

fn rows(b: &Basis) -> [f32; 9] {
    let r = &b.rows;
    [r[0].x, r[0].y, r[0].z, r[1].x, r[1].y, r[1].z, r[2].x, r[2].y, r[2].z]
}

#[inline(always)]
fn mul(m: &[f32; 9], v: [f32; 3]) -> [f32; 3] {
    [
        m[0] * v[0] + m[1] * v[1] + m[2] * v[2],
        m[3] * v[0] + m[4] * v[1] + m[5] * v[2],
        m[6] * v[0] + m[7] * v[1] + m[8] * v[2],
    ]
}

#[inline(always)]
fn unit(v: [f32; 3], fallback: [f32; 3]) -> [f32; 3] {
    let l = (v[0] * v[0] + v[1] * v[1] + v[2] * v[2]).sqrt();
    if l > 1e-12 {
        [v[0] / l, v[1] / l, v[2] / l]
    } else {
        fallback
    }
}
