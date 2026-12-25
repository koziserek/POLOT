extends SceneTree
## A look at the heavy lifter as craft_heavy.gd draws it, away from the
## game: on a mid-grey floor with a 1 m grid (and faint 10 cm lines), a
## 1.8 m pole and a 0.25 m box beside it, under a soft sky and a sun; saved
## as 1920 x 1080 pictures, then quits.
##
##   godot --path godot --resolution 1920x1080 --audio-driver Dummy \
##       -s tools/preview_craft_heavy.gd -- --out=/some/dir [--night]
##
## Pictures: three-quarter front, three-quarter rear, side, top, underside,
## close looks at the arm (joint, ESC, motor) and at the tow release, the
## pilot's on-board view through the camera at its tilt (with the craft
## drawn, which the game leaves out but for its shadow), and the props at
## rest and blurred at speed. With --night: dark, to see the lights glow.
## Prints the model's measures beside the sim's.

const Heavy := preload("res://craft_heavy.gd")
const Model := preload("res://drone_model.gd")

var _out := "."
var _night := false
var _camera: Camera3D
var _world: Node3D
var _model: Node3D


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.substr(6)
		elif arg == "--night":
			_night = true
	DirAccess.make_dir_recursive_absolute(_out)
	_run.call_deferred()


func _studio() -> void:
	_world = Node3D.new()
	root.add_child(_world)
	var env := Environment.new()
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	var sun := DirectionalLight3D.new()
	if _night:
		sky_mat.sky_top_color = Color(0.01, 0.012, 0.03)
		sky_mat.sky_horizon_color = Color(0.02, 0.025, 0.05)
		sky_mat.ground_horizon_color = Color(0.02, 0.02, 0.04)
		sky_mat.ground_bottom_color = Color(0.01, 0.01, 0.02)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.12, 0.15, 0.28)
		env.ambient_light_energy = 0.25
		sun.light_color = Color(0.6, 0.7, 1.0)
		sun.light_energy = 0.08
	else:
		sky_mat.sky_top_color = Color(0.45, 0.55, 0.72)
		sky_mat.sky_horizon_color = Color(0.78, 0.80, 0.84)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.ambient_light_energy = 0.8
		sun.light_color = Color(1.0, 0.96, 0.9)
		sun.light_energy = 1.2
	sun.rotation_degrees = Vector3(-50.0, -40.0, 0.0)
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = _night
	env.ssao_enabled = true
	var we := WorldEnvironment.new()
	we.environment = env
	_world.add_child(we)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 20.0
	_world.add_child(sun)

	# The floor with its grid.
	var floor_mesh := PlaneMesh.new()
	floor_mesh.size = Vector2(40.0, 40.0)
	var grid := ShaderMaterial.new()
	grid.shader = Shader.new()
	grid.shader.code = """
shader_type spatial;
varying vec3 w;
void vertex() { w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
float line(vec2 p, float step, float width) {
	vec2 g = abs(fract(p / step - 0.5) - 0.5) * step;
	vec2 f = fwidth(p);
	vec2 l = 1.0 - smoothstep(vec2(0.0), f + width, g);
	return max(l.x, l.y);
}
void fragment() {
	float big = line(w.xz, 1.0, 0.004);
	float small = line(w.xz, 0.1, 0.0008);
	ALBEDO = vec3(0.30) - vec3(0.12) * big - vec3(0.04) * small;
	ROUGHNESS = 0.9;
}
"""
	var floor_node := MeshInstance3D.new()
	floor_node.mesh = floor_mesh
	floor_node.material_override = grid
	_world.add_child(floor_node)
	# For scale: a 1.8 m pole, a 0.25 m box.
	var pole := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.02
	cyl.bottom_radius = 0.02
	cyl.height = 1.8
	pole.mesh = cyl
	pole.position = Vector3(0.9, 0.9, 0.35)
	pole.material_override = _mat(Color(0.85, 0.25, 0.7))
	_world.add_child(pole)
	var box := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE * 0.25
	box.mesh = bm
	box.position = Vector3(-0.85, 0.125, 0.45)
	box.material_override = _mat(Color(0.75, 0.62, 0.40))
	_world.add_child(box)
	_camera = Camera3D.new()
	_camera.fov = 40.0
	_camera.near = 0.01
	_world.add_child(_camera)
	_camera.current = true


func _mat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.8
	return m


## The box round everything drawn of the model, in its own frame.
func _extent(model: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh is CylinderMesh:
			continue
		var there: Transform3D = model.global_transform.affine_inverse() * mesh.global_transform
		var part: AABB = there * mesh.get_aabb()
		box = part if first else box.merge(part)
		first = false
	return box


func _look(from: Vector3, to: Vector3) -> void:
	_camera.position = from
	_camera.look_at(to)


func _shot(name: String) -> void:
	for i in 4:
		await process_frame
	var img := root.get_texture().get_image()
	var path := _out.path_join(("night_" if _night else "") + name + ".png")
	img.save_png(path)
	print("saved ", path)


func _spin(speed: float) -> void:
	var speeds := PackedFloat32Array([speed, speed, speed, speed])
	_model.update(speeds, 0.0123)


func _run() -> void:
	root.size = Vector2i(1920, 1080)
	_studio()
	var drone: Node3D = ClassDB.instantiate("Drone")
	if not drone.set_airframe("heavy"):
		push_error("no heavy in the sim")
		quit(1)
		return
	var layout: PackedVector4Array = drone.get_rotor_layout()
	var prop_radius: float = drone.get_prop_radius()
	var stance: float = drone.get_stance()
	var hook: Vector3 = drone.get_tow_hook()
	drone.free()
	var made := Heavy.build(layout, prop_radius, stance, hook)
	_model = Model.new()
	_world.add_child(_model)
	_model._assemble(made, layout, prop_radius)
	_model.position = Vector3(0.0, stance, 0.0)
	_spin(0.0)

	# Measures against the sim's.
	var body: ArrayMesh = made["body"]
	var bell: ArrayMesh = made["bell"]
	var props: Array = made["props"]
	var count := func(mesh: ArrayMesh) -> Vector2i:
		var arrays := mesh.surface_get_arrays(0)
		return Vector2i((arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3, (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size())
	print("triangles (total as built): ", made["triangles"])
	print("body tris/verts ", count.call(body), "  bell ", count.call(bell), "  prop CW ", count.call(props[0]), "  prop CCW ", count.call(props[1]))
	var box := _extent(_model)
	print("drawn box (m, model frame): from %s size %s" % [box.position, box.size])
	print("standing: lowest drawn %.4f m, sim stance %.4f m (ground at %.4f)" % [box.position.y, stance, -stance])
	var reach := 0.0
	for rotor in layout:
		print("rotor at (%.3f, %.3f, %.3f) turning %s" % [rotor.x, rotor.y, rotor.z, "CW" if rotor.w > 0.0 else "CCW"])
		reach = maxf(reach, Vector2(rotor.x, rotor.z).length())
	print("diagonal wheelbase sim %.3f m; prop radius %.3f m; over the prop tips sim %.3f m, drawn width %.3f m, length %.3f m"
		% [2.0 * reach, prop_radius, 2.0 * (absf(layout[0].x) + prop_radius), box.size.x, box.size.z])
	print("tow hook sim ", hook, "; camera at ", made["camera_at"], " tilt ", made["camera_tilt"])
	await create_timer(0.5).timeout

	var c := Vector3(0.0, stance * 0.75, 0.0)
	if _night:
		_look(c + Vector3(-1.1, 0.65, -1.35), c)
		await _shot("heavy_34")
		_look(c + Vector3(1.05, 0.55, 1.3), c)
		await _shot("heavy_rear34")
		quit()
		return
	_look(c + Vector3(-1.1, 0.65, -1.35), c)
	await _shot("heavy_34")
	_look(c + Vector3(1.05, 0.55, 1.3), c)
	await _shot("heavy_rear34")
	_look(c + Vector3(2.1, 0.05, 0.0), c)
	await _shot("heavy_side")
	_look(c + Vector3(0.0, 0.05, -2.1), c)
	await _shot("heavy_front")
	_camera.position = c + Vector3(0.0, 2.2, 0.0)
	_camera.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	await _shot("heavy_top")
	# From below: the floor out of the way.
	(_world.get_child(2) as Node3D).visible = false
	_camera.position = Vector3(0.0, -1.7, 0.0)
	_camera.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(70.0, 20.0, 0.0)
	fill.light_energy = 0.9
	_world.add_child(fill)
	await _shot("heavy_below")
	fill.queue_free()
	(_world.get_child(2) as Node3D).visible = true
	# Close: the front right arm, joint to motor; the release.
	var arm := Vector3(layout[1].x, stance + layout[1].y, layout[1].z)
	_camera.fov = 30.0
	_look(arm * Vector3(0.55, 1.0, 0.55) + Vector3(0.25, 0.05, -0.45), arm * Vector3(0.6, 0.0, 0.6) + Vector3(0.0, stance - 0.03, 0.0))
	await _shot("heavy_close_arm")
	_look(Vector3(0.12, stance + 0.25, -0.32), Vector3(0.0, stance + 0.06, 0.0))
	await _shot("heavy_close_top")
	_look(Vector3(0.26, stance - 0.16, -0.10), Vector3(0.0, stance - 0.09, 0.0))
	await _shot("heavy_close_release")
	_camera.fov = 40.0
	# The pilot's view, as main.gd puts the camera.
	_camera.position = _model.position + (made["camera_at"] as Vector3)
	_camera.rotation_degrees = Vector3(made["camera_tilt"], 0.0, 0.0)
	_camera.fov = 95.0
	await _shot("heavy_onboard")
	_camera.fov = 40.0
	# The props at rest and at speed.
	_look(c + Vector3(-1.2, 1.1, -1.2), c)
	await _shot("heavy_props_rest")
	_spin(900.0)
	await _shot("heavy_props_spun")
	quit()
