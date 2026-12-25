extends SceneTree
## A look at the coaxial hexa's drawn model (craft_x12.gd) away from the
## game: in a plain studio (grey floor with a 1 m grid, soft sky, a sun), on
## its own feet, beside a 1.8 m pole and a 0.25 m box, as the game would put
## it together (drone_model.gd's `_assemble`, with the lower bells as the
## integration lines in craft_x12.gd's header put them). Saves 1920x1080
## stills, prints its measures against the sim's, then quits.
##
##   godot --path godot --audio-driver Dummy -s tools/preview_craft_x12.gd -- --out=DIR [--night]
##
## Stills: three-quarter front and rear, side, top, underside, close looks
## at a coaxial pair and at the gimbal with the tow release, the on-board
## view at the camera's own tilt, and the props at rest and spun up.

const Craft := preload("res://craft_x12.gd")
const Model := preload("res://drone_model.gd")

var _out := "."
var _night := false
var _camera: Camera3D
var _world: Node3D
var _model: Node3D
var _holder: Node3D
var _layout: PackedVector4Array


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
		sky_mat.sky_top_color = Color(0.01, 0.015, 0.04)
		sky_mat.sky_horizon_color = Color(0.03, 0.04, 0.08)
		sky_mat.ground_horizon_color = Color(0.02, 0.025, 0.05)
		sky_mat.ground_bottom_color = Color(0.01, 0.01, 0.02)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.12, 0.16, 0.3)
		env.ambient_light_energy = 0.25
		sun.light_color = Color(0.6, 0.7, 1.0)
		sun.light_energy = 0.12
		env.glow_enabled = true
	else:
		sky_mat.sky_top_color = Color(0.45, 0.55, 0.72)
		sky_mat.sky_horizon_color = Color(0.75, 0.78, 0.82)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		sun.light_color = Color(1.0, 0.96, 0.9)
		sun.light_energy = 1.2
	sun.rotation_degrees = Vector3(-50.0, -35.0, 0.0)
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.ssao_enabled = true
	var we := WorldEnvironment.new()
	we.environment = env
	_world.add_child(we)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 20.0
	_world.add_child(sun)
	_box(Vector3(0.0, -0.05, 0.0), Vector3(30.0, 0.1, 30.0), Color(0.42, 0.42, 0.43))
	for i in range(-10, 11):
		_box(Vector3(i, 0.0005, 0.0), Vector3(0.008, 0.001, 20.0), Color(0.3, 0.3, 0.31))
		_box(Vector3(0.0, 0.0005, i), Vector3(20.0, 0.001, 0.008), Color(0.3, 0.3, 0.31))
	var pole := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.02
	cyl.bottom_radius = 0.02
	cyl.height = 1.8
	pole.mesh = cyl
	pole.position = Vector3(1.3, 0.9, 0.5)
	pole.material_override = _mat(Color(0.85, 0.2, 0.7))
	_world.add_child(pole)
	_box(Vector3(1.1, 0.125, -0.6), Vector3(0.25, 0.25, 0.25), Color(0.75, 0.62, 0.35))
	_camera = Camera3D.new()
	_camera.fov = 40.0
	_world.add_child(_camera)
	_camera.current = true


func _box(at: Vector3, size: Vector3, color: Color) -> void:
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	m.mesh = b
	m.position = at
	m.material_override = _mat(color)
	_world.add_child(m)


func _mat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.9
	return m


func _look(from: Vector3, to: Vector3, fov := 40.0) -> void:
	_camera.fov = fov
	_camera.position = from
	_camera.look_at(to, Vector3.UP if absf((to - from).normalized().y) < 0.99 else Vector3.FORWARD)


func _shot(name: String) -> void:
	for i in 4:
		await process_frame
	var img := root.get_texture().get_image()
	var path := _out.path_join(("night_" if _night else "") + name + ".png")
	img.save_png(path)
	print("saved ", path)


## The box round everything drawn of `model`, in its own frame.
func _extent(model: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh is CylinderMesh and (mesh.mesh as CylinderMesh).height < 0.004:
			continue
		var there: Transform3D = model.global_transform.affine_inverse() * mesh.global_transform
		var part: AABB = there * mesh.get_aabb()
		box = part if first else box.merge(part)
		first = false
	return box


func _counts(name: String, mesh: Mesh) -> void:
	var arrays := mesh.surface_get_arrays(0)
	print("%-11s %7d triangles %7d vertices" % [name, (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3, (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()])


func _spin(speed: float) -> void:
	var speeds := PackedFloat32Array()
	speeds.resize(_layout.size())
	speeds.fill(speed)
	_model.update(speeds, 0.0137)


func _run() -> void:
	root.size = Vector2i(1920, 1080)
	_studio()
	var drone: Node3D = ClassDB.instantiate("Drone")
	if not drone.set_airframe("x12"):
		push_error("no x12 in the sim")
		quit(1)
		return
	_layout = drone.get_rotor_layout()
	var prop_radius: float = drone.get_prop_radius()
	var stance: float = drone.get_stance()
	var hook: Vector3 = drone.get_tow_hook()
	drone.free()

	var started := Time.get_ticks_msec()
	var made: Dictionary = Craft.build(_layout, prop_radius, stance)
	print("built in %d ms" % (Time.get_ticks_msec() - started))
	_holder = Node3D.new()
	_holder.position = Vector3(0.0, stance, 0.0)
	_world.add_child(_holder)
	_model = Model.new()
	_holder.add_child(_model)
	_model._assemble(made, _layout, prop_radius)
	# As the integration line in `_assemble` has it: the lower motors' bells.
	for i in _layout.size():
		if _layout[i].y < 0.0:
			var bell: MeshInstance3D = _model._props[i].get_child(0)
			bell.mesh = made["bell_lower"]

	# Measures against the sim's.
	_counts("body", made["body"])
	_counts("bell", made["bell"])
	_counts("bell_lower", made["bell_lower"])
	_counts("prop cw", made["props"][0])
	_counts("prop ccw", made["props"][1])
	print("triangles all told: %d" % made["triangles"])
	var draws := 0
	for mesh: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		draws += mesh.mesh.get_surface_count()
	print("draw calls: %d" % draws)
	await process_frame
	var box := _extent(_model)
	print("drawn: x %.3f .. %.3f (%.3f wide), z %.3f .. %.3f (%.3f long), y %.3f .. %.3f" % [box.position.x, box.end.x, box.size.x, box.position.z, box.end.z, box.size.z, box.position.y, box.end.y])
	var reach := 0.0
	for rotor in _layout:
		reach = maxf(reach, Vector2(rotor.x, rotor.z).length())
	print("sim: rotors reach %.3f, props %.3f: %.3f across the discs; stance %.3f (lowest drawn %.3f)" % [reach, prop_radius, 2.0 * (reach + prop_radius), stance, box.position.y])
	for i in _layout.size():
		print("  rotor %2d at (%.3f, %.3f, %.3f) %s" % [i, _layout[i].x, _layout[i].y, _layout[i].z, "cw" if _layout[i].w > 0.0 else "ccw"])
	print("tow hook: sim %s, drawn %s" % [hook, made["tow_hook"]])
	print("camera at %s tilt %.1f" % [made["camera_at"], made["camera_tilt"]])

	var mid := Vector3(0.0, 0.33, 0.0)
	_look(Vector3(-2.4, 1.6, -3.0), mid, 27.0)
	await _shot("x12_34")
	if _night:
		_spin(900.0)
		await _shot("x12_34_spun")
		_look(Vector3(2.8, 1.0, 2.6), mid, 27.0)
		await _shot("x12_rear34")
		quit()
		return
	_look(Vector3(2.8, 1.5, 2.6), mid, 27.0)
	await _shot("x12_rear34")
	_look(Vector3(-4.2, 0.36, 0.0), mid, 23.0)
	await _shot("x12_side")
	_look(Vector3(0.0, 4.6, 0.001), mid, 30.0)
	await _shot("x12_top")
	_holder.position.y = stance + 1.4
	_look(Vector3(-0.8, 0.3, 1.1), Vector3(0.0, 1.45, -0.05), 55.0)
	await _shot("x12_under")
	_holder.position.y = stance
	# A coaxial pair, the front right.
	var pair := Vector3(_layout[0].x, stance, _layout[0].z)
	_look(pair + Vector3(0.35, 0.12, -0.42), pair + Vector3(-0.04, 0.0, 0.0), 35.0)
	await _shot("x12_close_pair")
	_look(Vector3(-0.75, 0.22, -0.75), Vector3(0.0, stance - 0.17, -0.12), 35.0)
	await _shot("x12_close_gimbal")
	_look(Vector3(0.45, 0.55, 0.5), Vector3(0.0, stance + 0.06, 0.06), 35.0)
	await _shot("x12_close_top")
	_look(Vector3(0.0, 0.95, 0.45), Vector3(0.0, stance + 0.08, 0.1), 35.0)
	await _shot("x12_close_packs")
	# On board: as main.gd sets the camera up.
	var eye := Camera3D.new()
	eye.position = made["camera_at"]
	eye.rotation_degrees.x = made["camera_tilt"]
	eye.fov = 95.0
	eye.near = 0.02
	_model.add_child(eye)
	_holder.position.y = stance + 1.5
	eye.current = true
	await _shot("x12_onboard")
	_camera.current = true
	_holder.position.y = stance
	# Props at rest and spun.
	_look(Vector3(-1.6, 1.1, -2.0), mid, 36.0)
	await _shot("x12_props_rest")
	_spin(250.0)
	await _shot("x12_props_slow")
	_spin(900.0)
	await _shot("x12_props_spun")
	quit()
