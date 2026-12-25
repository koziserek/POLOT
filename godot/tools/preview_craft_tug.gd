extends SceneTree
## A look at the towplane as it is drawn (craft_tug.gd), away from the game:
## in a plain studio (mid-grey ground with a 1 m grid and fainter 10 cm
## lines, a soft sky, a sun), standing on its own wheels where the sim
## stands it, a 1.8 m pole and a 0.25 m box beside it. Saves 1920x1080
## pictures, prints its measures against the sim's, then quits.
##
##   godot --path godot --audio-driver Dummy -s tools/preview_craft_tug.gd -- --out=DIR [--night] [--only=NAME,NAME]
##
## Pictures: three-quarter front and rear, side, front, top, underside,
## close looks (nose, release, tail, main wheel), the pilot's view through
## its camera (as the game shows it, the craft drawn as shadow only, and with
## the craft drawn), the surfaces moved both ways, and the propeller at rest
## and turning. With --night, dark ambient to see the lights.

const Tug := preload("res://craft_tug.gd")
const Model := preload("res://drone_model.gd")
const Kit := preload("res://craft_kit.gd")

const GRID_SHADER := """
shader_type spatial;
varying vec3 world;
void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
float lines(vec2 p, float cell, float width) {
	vec2 q = p / cell;
	vec2 d = abs(fract(q - 0.5) - 0.5) / fwidth(q);
	return 1.0 - clamp(min(d.x, d.y) - width, 0.0, 1.0);
}
void fragment() {
	float big = lines(world.xz, 1.0, 0.6);
	float small = lines(world.xz, 0.1, 0.0) * 0.35;
	ALBEDO = mix(vec3(0.30), vec3(0.15), max(big, small));
	ROUGHNESS = 0.95;
}
"""

var _out := "."
var _night := false
var _only: PackedStringArray = []
var _camera: Camera3D
var _world: Node3D
var _ground: MeshInstance3D
var _model: Node3D
var _stance := 0.0
var _measures: Array = []


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.substr(6)
		elif arg == "--night":
			_night = true
		elif arg.begins_with("--only="):
			_only = arg.substr(7).split(",")
	DirAccess.make_dir_recursive_absolute(_out)
	_build()
	_run.call_deferred()


## What drone_model.gd's `setup_tug` does (the integrator's lines, see
## craft_tug.gd), done here on a model from outside.
static func setup_tug(model: Node3D, shape: Dictionary, layout: PackedVector4Array, prop_radius: float) -> Dictionary:
	var made: Dictionary = Tug.build(shape, layout, prop_radius)
	model._assemble(made, layout, prop_radius)
	model.size = 0.5 * float(shape["span"]) / Model.RACER_REACH
	for prop: Node3D in model._props:
		(prop.get_parent() as Node3D).rotation_degrees.x = -90.0
	model._nose_steer = float(shape.get("nose_wheel_steering", 0.0))
	model._nose_wheel = model._hinged(made["nose_wheel"])
	var panels: Array = shape["panels"]
	for surface: Dictionary in made["surfaces"]:
		var piece := Node3D.new()
		piece.transform = surface["frame"]
		model.add_child(piece)
		var panel: Dictionary = panels[int(surface["panel"])]
		var hinge := Node3D.new()
		hinge.set_meta("axis", surface["axis"])
		hinge.set_meta("mix", panel["mix"])
		hinge.set_meta("throw", panel["throw"])
		hinge.set_meta("sense", -1.0 if surface["upright"] else 1.0)
		piece.add_child(hinge)
		model._into = hinge
		model._add(surface["mesh"], Vector3.ZERO, Kit.paint_material())
		model._flaps.append(hinge)
	model._into = model
	return made


func _build() -> void:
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
		env.ambient_light_energy = 0.3
		sun.light_color = Color(0.6, 0.7, 1.0)
		sun.light_energy = 0.12
		env.glow_enabled = true
		env.glow_intensity = 1.0
	else:
		sky_mat.sky_top_color = Color(0.36, 0.5, 0.75)
		sky_mat.sky_horizon_color = Color(0.72, 0.77, 0.84)
		sky_mat.ground_horizon_color = Color(0.5, 0.5, 0.5)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.ambient_light_energy = 1.0
		sun.light_color = Color(1.0, 0.96, 0.9)
		sun.light_energy = 1.25
	sun.rotation_degrees = Vector3(-50.0, -30.0, 0.0)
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

	_ground = MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(40.0, 40.0)
	_ground.mesh = plane
	var grid := ShaderMaterial.new()
	grid.shader = Shader.new()
	grid.shader.code = GRID_SHADER
	_ground.material_override = grid
	_world.add_child(_ground)
	# A person's height and a 0.25 m box.
	var pole := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.02
	cyl.bottom_radius = 0.02
	cyl.height = 1.8
	pole.mesh = cyl
	pole.position = Vector3(1.55, 0.9, 0.5)
	pole.material_override = _mat(Color(0.85, 0.25, 0.2))
	_world.add_child(pole)
	var box := MeshInstance3D.new()
	var cube := BoxMesh.new()
	cube.size = Vector3.ONE * 0.25
	box.mesh = cube
	box.position = Vector3(-1.5, 0.125, 0.6)
	box.material_override = _mat(Color(0.25, 0.45, 0.8))
	_world.add_child(box)

	# The craft, as the game builds it.
	var drone: Node3D = ClassDB.instantiate("Drone")
	drone.set_airframe("tug")
	var shape: Dictionary = drone.get_plane_shape()
	var layout: PackedVector4Array = drone.get_rotor_layout()
	var prop_radius: float = drone.get_prop_radius()
	_stance = drone.get_stance()
	var hook: Vector3 = drone.get_tow_hook()
	drone.free()
	_model = Model.new()
	_world.add_child(_model)
	_model.position = Vector3(0.0, _stance, 0.0)
	var made := setup_tug(_model, shape, layout, prop_radius)
	_measures = [shape, layout, prop_radius, made, hook]

	_camera = Camera3D.new()
	_camera.fov = 40.0
	_camera.near = 0.02
	_world.add_child(_camera)
	_camera.current = true


func _mat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.8
	return m


## The model's measures against the sim's, printed.
func _measure(shape: Dictionary, layout: PackedVector4Array, prop_radius: float, made: Dictionary, hook: Vector3) -> void:
	var box := AABB()
	var first := true
	for mesh: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh is CylinderMesh and (mesh.mesh as CylinderMesh).height < 0.004:
			continue
		var there: Transform3D = _model.global_transform.affine_inverse() * mesh.global_transform
		var part: AABB = there * mesh.get_aabb()
		if OS.get_environment("TUG_DEBUG") != "":
			print("tug: part %s %s" % [mesh.get_parent().name, str(part)])
		box = part if first else box.merge(part)
		first = false
	var span: float = shape["span"]
	var nose := 0.0
	var tail := 0.0
	for point: Vector3 in shape["contacts"]:
		nose = minf(nose, point.z)
		tail = maxf(tail, point.z)
	print("tug: drawn %.3f m wide, the sim's span %.3f (%+.1f %%)" % [box.size.x, span, 100.0 * (box.size.x / span - 1.0)])
	print("tug: lowest drawn %.4f m, stands %.4f m (stance)" % [box.position.y, -_stance])
	print("tug: drawn from z %.3f to %.3f m (contacts %.3f to %.3f); top %.3f m" % [box.position.z, box.end.z, nose, tail, box.end.y])
	print("tug: propeller hub %s, radius %.3f m; motor in the sim %s" % [str(_model._props[0].global_position - _model.position), prop_radius, str(layout[0])])
	print("tug: camera at %s, tilt %.1f" % [str(_model.camera_at), _model.camera_tilt])
	print("tug: tow hook in the sim %s" % str(hook))
	print("tug: contacts %s, wheels %d, radius %.3f" % [str(shape["contacts"]), int(shape["wheels"]), float(shape["radius"])])
	print("tug: size %.3f (want %.3f)" % [_model.size, 0.5 * span / Model.RACER_REACH])
	print("tug: triangles %s" % str(made["triangles"]))
	var total := 0
	for key: String in made["triangles"]:
		total += int(made["triangles"][key])
	print("tug: triangles in all (one propeller) %d; draw calls %d" % [total, _model.find_children("*", "MeshInstance3D", true, false).size()])
	var counts := PackedStringArray()
	for mesh: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh is ArrayMesh:
			counts.append(str(mesh.mesh.surface_get_array_len(0)))
	print("tug: vertices per drawn part (body, hub, propeller, surfaces) %s" % ", ".join(counts))
	for flap: Node3D in _model._flaps:
		print("tug: surface at %s, mix %s, throw %.2f" % [str(flap.global_position - _model.position), str(flap.get_meta("mix")), float(flap.get_meta("throw"))])
	# The surfaces moving as the sim's (tests/plane_model_test.gd's checks).
	var down := func(flap: Node3D) -> float: return -(flap.global_transform.basis.z.y - (flap.get_parent() as Node3D).global_transform.basis.z.y)
	for channel in 3:
		var sticks := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
		sticks[channel] = 1.0
		_model.set_surfaces(sticks)
		var said := ""
		for flap: Node3D in _model._flaps:
			for part: Vector2 in (flap.get_meta("mix") as PackedVector2Array):
				if int(part.x) == channel:
					said += " x %+.2f: down %+.2f right %+.2f;" % [flap.global_position.x, down.call(flap), flap.global_transform.basis.z.x]
		print("tug: channel %d full:%s" % [channel, said])
	_model.set_surfaces(PackedFloat32Array([0.0, 0.0, 0.0, 0.0]))


func _look(from: Vector3, to: Vector3, fov := 40.0) -> void:
	_camera.fov = fov
	_camera.position = from
	var up := Vector3.UP
	if absf((to - from).normalized().y) > 0.98:
		up = Vector3.FORWARD
	_camera.look_at(to, up)


func _shot(name: String) -> void:
	for i in 4:
		await process_frame
	var path := _out.path_join(name + ("_night" if _night else "") + ".png")
	root.get_texture().get_image().save_png(path)
	print("saved ", path)


func _wanted(name: String) -> bool:
	return _only.is_empty() or name in _only


func _run() -> void:
	root.size = Vector2i(1920, 1080)
	await create_timer(0.5).timeout
	_measure.callv(_measures)
	var c := Vector3(0.0, _stance, 0.0)
	var views := [
		["34_front", c + Vector3(2.3, 1.05, -2.6), c + Vector3(0.0, -0.05, 0.25), 40.0],
		["34_rear", c + Vector3(-2.5, 1.2, 3.3), c + Vector3(0.0, -0.05, 0.2), 40.0],
		["side", c + Vector3(-4.6, 0.05, 0.35), c + Vector3(0.0, 0.0, 0.35), 30.0],
		["front", c + Vector3(0.0, 0.1, -4.4), c + Vector3(0.0, 0.0, 0.0), 32.0],
		["top", c + Vector3(0.0, 5.2, 0.35), c + Vector3(0.0, 0.0, 0.35), 32.0],
		["close_nose", c + Vector3(0.42, 0.12, -0.95), c + Vector3(0.0, -0.06, -0.42), 40.0],
		["close_release", c + Vector3(0.38, 0.38, 0.62), c + Vector3(0.0, 0.11, 0.26), 40.0],
		["close_tail", c + Vector3(0.62, 0.35, 1.55), c + Vector3(0.0, 0.08, 1.07), 40.0],
		["close_cabin", c + Vector3(0.9, 0.12, -0.35), c + Vector3(0.0, 0.03, -0.12), 40.0],
		["close_wheel", c + Vector3(0.75, -0.1, -0.25), c + Vector3(0.22, -0.2, 0.08), 40.0],
	]
	for view: Array in views:
		if _wanted(view[0]):
			_look(view[1], view[2], view[3])
			await _shot(view[0])
	if _wanted("under"):
		_ground.visible = false
		_look(c + Vector3(1.4, -2.2, -1.2), c + Vector3(0.0, 0.0, 0.3), 45.0)
		await _shot("under")
		_ground.visible = true
	if _wanted("onboard"):
		# Through its own camera, as the game has it.
		_camera.position = _model.position + _model.camera_at
		_camera.rotation_degrees = Vector3(_model.camera_tilt, 0.0, 0.0)
		_camera.fov = 95.0
		_model.set_shadow_only(true)
		await _shot("onboard")
		_model.set_shadow_only(false)
		await _shot("onboard_drawn")
	if _wanted("surfaces"):
		_model.set_surfaces(PackedFloat32Array([1.0, 1.0, 1.0, 0.0]))
		_look(c + Vector3(-2.0, 0.9, 2.6), c + Vector3(0.0, 0.0, 0.3), 40.0)
		await _shot("surfaces_a")
		_model.set_surfaces(PackedFloat32Array([-1.0, -1.0, -1.0, 0.0]))
		await _shot("surfaces_b")
		_model.set_surfaces(PackedFloat32Array([0.0, 0.0, 0.0, 0.0]))
	if _wanted("spin"):
		_look(c + Vector3(1.1, 0.3, -1.6), c + Vector3(0.0, 0.0, -0.3), 40.0)
		await _shot("prop_rest")
		for i in 6:
			_model.update(PackedFloat32Array([900.0]), 0.0137)
			await process_frame
		await _shot("prop_spin")
	quit()
