extends SceneTree
## Pictures of the drawn flying wing (craft_wing.gd) in a plain studio:
##   godot --path godot -s tools/preview_craft_wing.gd -- --out=DIR [--night]
## Builds the wing from the sim's own measures of it, puts it together as
## drone_model.gd will (the integrator's lines from craft_wing.gd's header,
## copied below), stands it on a grey floor with a 0.1 m grid (1 m lines
## darker) beside a 1.8 m pole and a 0.25 m box, prints its measures
## against the sim's, and saves 1920 x 1080 stills to DIR. Then quits.
## `--night` darkens the studio, for the lights.

const Kit := preload("res://craft_kit.gd")
const Model := preload("res://drone_model.gd")
const Wing := preload("res://craft_wing.gd")

var _out := "."
var _night := false
var _view: SubViewport
var _eye: Camera3D
var _ground: MeshInstance3D
var _model: Node3D


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
		elif arg == "--night":
			_night = true
	DirAccess.make_dir_recursive_absolute(_out)
	_run.call_deferred()


## What drone_model.gd will do with what craft_wing.gd makes (its header's
## `setup_wing`, `_add_surfaces` and the line for `_assemble`).
func _setup_wing(model: Node3D, shape: Dictionary, layout: PackedVector4Array, prop_radius: float) -> Dictionary:
	var made := Wing.build(shape, layout, prop_radius)
	model._assemble(made, layout, prop_radius)
	# (The line in `_assemble`: the pusher's mount turned along the nose.)
	if made.get("pusher", false):
		for prop: Node3D in model._props:
			(prop.get_parent() as Node3D).rotation_degrees.x = -90.0
	model.size = 0.5 * float(shape["span"]) / Model.RACER_REACH
	for surface: Dictionary in made.get("surfaces", []):
		var hinge := Node3D.new()
		hinge.position = surface["hinge"]
		hinge.set_meta("axis", surface["axis"])
		hinge.set_meta("mix", surface["mix"])
		hinge.set_meta("throw", surface["throw"])
		hinge.set_meta("sense", 1.0)
		model.add_child(hinge)
		model._into = hinge
		model._add(surface["mesh"], -(surface["hinge"] as Vector3), Kit.paint_material())
		model._into = model
		for p in int(surface["panels"]):
			model._flaps.append(hinge)
	return made


func _run() -> void:
	var drone: Node3D = ClassDB.instantiate("Drone")
	if not drone.set_airframe("wing"):
		push_error("no wing in the sim")
		quit(1)
		return
	var shape: Dictionary = drone.get_plane_shape()
	var layout: PackedVector4Array = drone.get_rotor_layout()
	var prop_radius: float = drone.get_prop_radius()
	var stance: float = drone.get_stance()
	drone.free()

	var world := Node3D.new()
	_view = SubViewport.new()
	_view.size = Vector2i(1920, 1080)
	_view.msaa_3d = Viewport.MSAA_4X
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_view.own_world_3d = true
	root.add_child(_view)
	_view.add_child(world)
	_studio(world)

	_model = Model.new()
	world.add_child(_model)
	var made := _setup_wing(_model, shape, layout, prop_radius)
	_model.position.y = stance
	_measure(made, shape, layout, prop_radius, stance)

	_eye = Camera3D.new()
	_eye.near = 0.01
	world.add_child(_eye)
	_eye.current = true

	var middle := Vector3(0.0, stance + 0.02, 0.0)
	var shots := [
		["front34", Vector3(-1.25, 0.62, -1.45), middle, 34.0],
		["rear34", Vector3(1.3, 0.62, 1.5), middle, 34.0],
		["side", Vector3(2.6, stance + 0.02, 0.0), middle, 22.0],
		["top", Vector3(0.0, 3.2, 0.0001), Vector3(0.0, 0.0, 0.0), 24.0],
		["close_elevon", Vector3(0.52, stance + 0.24, -0.02), Vector3(0.25, stance + 0.03, 0.2), 30.0],
		["close_motor", Vector3(0.22, stance + 0.13, 0.48), Vector3(0.0, stance + 0.01, 0.16), 30.0],
		["close_nose", Vector3(-0.24, stance + 0.10, -0.62), Vector3(0.0, stance + 0.02, -0.25), 28.0],
		["close_tip", Vector3(-0.85, stance + 0.20, 0.55), Vector3(-0.52, stance + 0.07, 0.25), 30.0],
	]
	for shot: Array in shots:
		await _shoot(shot[0], shot[1], shot[2], shot[3])
	# Underneath: the floor out of the way.
	_ground.visible = false
	await _shoot("under", Vector3(0.0, -3.0, 0.0001), Vector3(0.0, 0.0, 0.0), 24.0)
	await _shoot("under34", Vector3(-1.0, -0.7, -1.2), middle, 34.0)
	_ground.visible = true

	# The elevons moved: roll right, then the nose up and down.
	for move: Array in [["roll_right", [1.0, 0.0, 0.0, 0.0]], ["pitch_up", [0.0, 1.0, 0.0, 0.0]], ["pitch_down", [0.0, -1.0, 0.0, 0.0]], ["roll_left_pitch_up", [-1.0, 1.0, 0.0, 0.0]]]:
		_model.set_surfaces(PackedFloat32Array(move[1]))
		await _shoot("elevons_" + move[0], Vector3(1.05, 0.38, 1.45), Vector3(0.0, stance + 0.03, 0.12), 36.0)
	_model.set_surfaces(PackedFloat32Array([0.0, 0.0, 0.0, 0.0]))

	# The propeller standing, and spun as the game shows it at speed.
	await _shoot("prop_rest", Vector3(0.36, stance + 0.10, 0.62), Vector3(0.0, stance, 0.18), 30.0)
	for i in 5:
		_model.update(PackedFloat32Array([1800.0]), 0.0137)
	await _shoot("prop_spun", Vector3(0.36, stance + 0.10, 0.62), Vector3(0.0, stance, 0.18), 30.0)
	_model.update(PackedFloat32Array([0.0]), 0.0137)

	# The pilot's view: through the camera at its tilt, the wing itself
	# drawn only as its shadow, as in the game.
	_model.set_shadow_only(true)
	_eye.fov = 95.0
	_eye.global_transform = _model.global_transform * Transform3D(Basis(Vector3.RIGHT, deg_to_rad(_model.camera_tilt)), _model.camera_at)
	await _frames()
	_save("onboard")
	# And with the wing drawn, to see that nothing of it is in the way.
	_model.set_shadow_only(false)
	await _frames()
	_save("onboard_drawn")
	quit(0)


func _shoot(name: String, from: Vector3, to: Vector3, fov: float) -> void:
	_eye.fov = fov
	_eye.look_at_from_position(from, to, Vector3.UP if absf((to - from).normalized().y) < 0.99 else Vector3.FORWARD)
	await _frames()
	_save(name)


func _frames() -> void:
	for i in 4:
		await RenderingServer.frame_post_draw


func _save(name: String) -> void:
	var path := _out.path_join(("night_" if _night else "") + name + ".png")
	_view.get_texture().get_image().save_png(path)
	print("saved ", path)


## A grey floor with its grid, a soft sky, a sun; the pole and the box.
func _studio(world: Node3D) -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	if _night:
		sky_material.sky_top_color = Color(0.01, 0.012, 0.02)
		sky_material.sky_horizon_color = Color(0.02, 0.022, 0.03)
		sky_material.ground_bottom_color = Color(0.005, 0.005, 0.006)
		sky_material.ground_horizon_color = Color(0.02, 0.022, 0.03)
	else:
		sky_material.sky_top_color = Color(0.55, 0.66, 0.80)
		sky_material.sky_horizon_color = Color(0.80, 0.83, 0.86)
	sky.sky_material = sky_material
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.15 if _night else 1.0
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.ssao_enabled = true
	var environment := WorldEnvironment.new()
	environment.environment = env
	world.add_child(environment)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52.0, -35.0, 0.0)
	sun.light_energy = 0.04 if _night else 1.3
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 12.0
	world.add_child(sun)

	_ground = MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(40.0, 40.0)
	_ground.mesh = plane
	var grid := ShaderMaterial.new()
	grid.shader = Shader.new()
	grid.shader.code = """
shader_type spatial;
varying vec3 world;
void vertex() { world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
float lines(vec2 p, float step, float wide) {
	vec2 q = abs(fract(p / step - 0.5) - 0.5) * step;
	vec2 w = fwidth(p) * 0.75 + wide;
	vec2 l = 1.0 - smoothstep(vec2(wide), w, q);
	return max(l.x, l.y);
}
void fragment() {
	float minor = lines(world.xz, 0.1, 0.0008);
	float major = lines(world.xz, 1.0, 0.003);
	ALBEDO = vec3(0.34) * (1.0 - 0.28 * minor) * (1.0 - 0.45 * major);
	ROUGHNESS = 0.9;
}
"""
	_ground.material_override = grid
	world.add_child(_ground)

	var white := StandardMaterial3D.new()
	white.albedo_color = Color(0.85, 0.85, 0.82)
	var red := StandardMaterial3D.new()
	red.albedo_color = Color(0.75, 0.12, 0.08)
	# The pole, in 0.3 m bands, and the box.
	for b in 6:
		var band := MeshInstance3D.new()
		var rod := CylinderMesh.new()
		rod.top_radius = 0.015
		rod.bottom_radius = 0.015
		rod.height = 0.3
		band.mesh = rod
		band.material_override = red if b % 2 == 0 else white
		band.position = Vector3(1.0, 0.15 + 0.3 * b, -0.45)
		world.add_child(band)
	var box := MeshInstance3D.new()
	var cube := BoxMesh.new()
	cube.size = Vector3.ONE * 0.25
	box.mesh = cube
	box.material_override = white
	box.position = Vector3(0.95, 0.125, 0.45)
	world.add_child(box)


## The measures of what is drawn, against the sim's, and a check that the
## elevons move the way the sim's do (as tests/plane_model_test.gd does).
func _measure(made: Dictionary, shape: Dictionary, layout: PackedVector4Array, prop_radius: float, stance: float) -> void:
	var box := AABB()
	var first := true
	for mesh: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh is CylinderMesh and (mesh.mesh as CylinderMesh).height < 0.004:
			continue
		var there: Transform3D = _model.global_transform.affine_inverse() * mesh.global_transform
		var part: AABB = there * mesh.get_aabb()
		box = part if first else box.merge(part)
		if part.position.y < -stance - 0.003:
			print("below the floor: ", mesh.get_path(), " ", part)
		first = false
	var span: float = shape["span"]
	var nose := 0.0
	var tail := 0.0
	for point: Vector3 in shape["contacts"]:
		nose = minf(nose, point.z)
		tail = maxf(tail, point.z)
	print("counts: ", made["counts"], "  triangles in all: ", made["triangles"])
	print("draw calls: ", _model.find_children("*", "MeshInstance3D", true, false).size())
	print("width %.3f m drawn, span %.3f m (%+.1f %%)" % [box.size.x, span, 100.0 * (box.size.x / span - 1.0)])
	print("lowest %.4f m, the sim stands it at %.4f m" % [box.position.y, -stance])
	print("from %.3f to %.3f m drawn; contacts from %.3f to %.3f m" % [box.position.z, box.end.z, nose, tail])
	print("height %.3f m (top %.3f)" % [box.size.y, box.end.y])
	print("propeller at ", layout[0], ", radius ", prop_radius, ", turning ", layout[0].w)
	print("camera at ", made["camera_at"], " tilt ", made["camera_tilt"])
	print("tow hook ", shape.get("tow_hook", "none"))
	for surface: Dictionary in made["surfaces"]:
		print("elevon hinge ", surface["hinge"], " axis ", surface["axis"], " mix ", surface["mix"], " throw ", surface["throw"], " panels ", surface["panels"])
	var surfaces := 0
	for panel: Dictionary in shape["panels"]:
		surfaces += int(not (panel["mix"] as PackedVector2Array).is_empty())
	print("flaps %d, the sim's surfaces %d" % [_model._flaps.size(), surfaces])
	var down := func(flap: Node3D) -> float: return -(flap.global_transform.basis.z.y - (flap.get_parent() as Node3D).global_transform.basis.z.y)
	_model.set_surfaces(PackedFloat32Array([1.0, 0.0, 0.0, 0.0]))
	var line := "roll right:"
	for flap: Node3D in _model._flaps:
		line += " %s %+.2f" % ["left" if flap.global_position.x < 0.0 else "right", down.call(flap)]
	print(line, "  (left goes down, right up)")
	_model.set_surfaces(PackedFloat32Array([0.0, 1.0, 0.0, 0.0]))
	line = "nose up:"
	for flap: Node3D in _model._flaps:
		line += " %+.2f" % down.call(flap)
	print(line, "  (all up: negative)")
	_model.set_surfaces(PackedFloat32Array([1.0, 1.0, 0.0, 0.0]))
	var most := 0.0
	for flap: Node3D in _model._flaps:
		most = maxf(most, absf(down.call(flap)))
	print("both sticks: most %.3f, travel's end %.3f" % [most, sin(Model.FLAP_ANGLE * 0.21) + 0.01])
	_model.set_surfaces(PackedFloat32Array([0.0, 0.0, 0.0, 0.0]))
	print("as wide: ", absf(box.size.x / span - 1.0) < 0.04, "  stands: ", box.position.y > -stance - 0.012 and box.position.y < -stance + 0.03,
		"  as long: ", box.position.z < nose + 0.06 and box.end.z > tail - 0.12 and box.size.z < tail - nose + 0.35,
		"  size: ", absf(_model.size * Model.RACER_REACH / (0.5 * span) - 1.0) < 0.01)
