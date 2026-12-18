extends MultiMeshInstance3D
## Spray where the waterfall lands (citadel_water.gd builds it with the
## waterfall; v2's stored scene gets it as it loads, citadel_v2.gd): soft
## puffs round the foot, one multimesh, one draw (shaders/spray.gdshader).

const SHADER := preload("res://maps/shaders/spray.gdshader")
const PUFFS := 72
## How far round the foot the puffs lie (m, along the stream and across it).
const SPREAD := Vector2(9.0, 13.0)


## Spray round `foot`, torn by `noise`.
static func make(foot: Vector3, noise: Texture2D) -> MultiMeshInstance3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7311
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	mat.set_shader_parameter("noise_tex", noise)
	quad.material = mat
	mm.mesh = quad
	mm.instance_count = PUFFS
	for i in PUFFS:
		# Thickest close to where it strikes, thinning out round it.
		var r := pow(rng.randf(), 1.6)
		var a := rng.randf() * TAU
		var at := foot + Vector3(cos(a) * SPREAD.x * r, rng.randf_range(0.0, 2.5), sin(a) * SPREAD.y * r)
		mm.set_instance_transform(i, Transform3D(Basis(), at))
		var near := 1.0 - r
		# Phase, size (m), rise (m), pace (cycles a second).
		mm.set_instance_custom_data(i, Color(rng.randf(), lerpf(7.0, 14.0, near) * rng.randf_range(0.8, 1.25),
				lerpf(6.0, 16.0, near), rng.randf_range(0.08, 0.18)))
	var inst := MultiMeshInstance3D.new()
	inst.name = "Waterfall_spray"
	inst.multimesh = mm
	inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var reach := Vector3(SPREAD.x + 12.0, 0.0, SPREAD.y + 12.0)
	inst.custom_aabb = AABB(foot - reach - Vector3(0.0, 4.0, 0.0), reach * 2.0 + Vector3(0.0, 20.0, 0.0))
	inst.visibility_range_end = 1500.0
	inst.add_to_group("no_collision")
	return inst


## The foot of the waterfall in the stored mesh of falling water (which
## holds the chutes and cascades too): the lowest point of the stream where
## it meets the saddle (x `face_x`, z round 0), a little out from the face
## (where citadel_water.gd lays it).
static func foot_of(mesh: Mesh, face_x: float) -> Vector3:
	var verts: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var foot := Vector3(face_x, INF, 0.0)
	for v in verts:
		if absf(v.x - face_x) < 1.5 and absf(v.z) < 8.0 and v.y < foot.y:
			foot.y = v.y
	return foot + Vector3(1.5, 0.0, 0.0)
