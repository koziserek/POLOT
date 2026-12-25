extends SceneTree
## Pictures of the drawn tiny whoop (craft_whoop.gd) in a plain studio:
##   godot --path godot -s tools/preview_craft_whoop.gd -- --out=DIR [--night]
## Builds it as drone_model.gd will (`_assemble`), stands it on its own feet
## on a grey floor with a 10 cm grid beside a 50 mm box, prints its measures
## against the sim's, saves 1920x1080 stills to DIR and quits.

const Whoop := preload("res://craft_whoop.gd")
const Model := preload("res://drone_model.gd")

var _out := "."
var _night := false
var _studio: Node3D
var _camera: Camera3D
var _floor: MeshInstance3D


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.substr(6)
		elif arg == "--night":
			_night = true
	DirAccess.make_dir_recursive_absolute(_out)
	_run.call_deferred()


func _run() -> void:
	root.size = Vector2i(1920, 1080)
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	_studio = Node3D.new()
	root.add_child(_studio)
	_light_studio()

	var drone: Node3D = ClassDB.instantiate("Drone")
	if not drone.set_airframe("whoop"):
		push_error("no whoop in the sim")
		quit(1)
		return
	var layout: PackedVector4Array = drone.get_rotor_layout()
	var prop_radius: float = drone.get_prop_radius()
	var stance: float = drone.get_stance()
	drone.free()

	var started := Time.get_ticks_msec()
	var made := Whoop.build(layout, prop_radius)
	print("built in %d ms" % (Time.get_ticks_msec() - started))
	var model: Node3D = Model.new()
	_studio.add_child(model)
	model._assemble(made, layout, prop_radius)

	# Measures.
	var body: ArrayMesh = made["body"]
	var box := body.get_aabb()
	var bell: ArrayMesh = made["bell"]
	var prop: ArrayMesh = made["props"][0]
	var vertices := 0
	for s in body.get_surface_count():
		vertices += (body.surface_get_arrays(s)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	print("triangles all told %d, body vertices %d, bell triangles %d, prop triangles %d" % [
		made["triangles"], vertices, made["bell_triangles"],
		(prop.surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3])
	print("body %.1f wide x %.1f long x %.1f high mm; lowest %.1f mm, highest %.1f mm about the centre of mass" % [
		box.size.x * 1000.0, box.size.z * 1000.0, box.size.y * 1000.0, box.position.y * 1000.0, box.end.y * 1000.0])
	print("stands %.1f mm under the centre of mass as drawn; the sim's stance %.1f mm (FEET %.1f)" % [-box.position.y * 1000.0, stance * 1000.0, Whoop.FEET * 1000.0])
	print("prop radius %.1f mm, %d rotors:" % [prop_radius * 1000.0, layout.size()])
	for r in layout:
		print("  at (%.1f, %.1f, %.1f) mm, %s" % [r.x * 1000.0, r.y * 1000.0, r.z * 1000.0, "clockwise" if r.w > 0.0 else "anticlockwise"])
	var diagonal := Vector2(layout[0].x - layout[3].x, layout[0].z - layout[3].z).length()
	print("between opposite motors %.1f mm; camera at %s m, tilted %.0f deg" % [diagonal * 1000.0, made["camera_at"], made["camera_tilt"]])

	# Stand it on its feet, a 50 mm box beside it.
	model.position.y = -box.position.y
	var matchbox := MeshInstance3D.new()
	var box_mesh := BoxMesh.new()
	box_mesh.size = Vector3(0.05, 0.015, 0.035)
	matchbox.mesh = box_mesh
	var box_mat := StandardMaterial3D.new()
	box_mat.albedo_color = Color(0.75, 0.62, 0.40)
	matchbox.material_override = box_mat
	matchbox.position = Vector3(-0.08, 0.0075, 0.05)
	_studio.add_child(matchbox)

	_camera = Camera3D.new()
	_camera.fov = 28.0
	_camera.near = 0.005
	_studio.add_child(_camera)
	_camera.make_current()
	var middle := Vector3(0.0, model.position.y + 0.004, 0.0)
	var suffix := "_night" if _night else ""
	var shots := [
		["34", Vector3(-0.12, 0.09, -0.16), middle],
		["rear34", Vector3(0.12, 0.09, 0.16), middle],
		["side", Vector3(0.22, 0.012, 0.0), middle],
		["front", Vector3(0.0, 0.03, -0.22), middle],
		["top", Vector3(0.0, 0.24, 0.0001), middle],
		["close", Vector3(-0.05, 0.06, -0.10), middle + Vector3(0.0, 0.008, -0.008)],
		["duct", Vector3(0.07, 0.07, -0.08), Vector3(0.023, model.position.y, -0.023)],
	]
	for shot: Array in shots:
		await _shoot(shot[0] + suffix, shot[1], shot[2])
	# Underneath, without the floor.
	_floor.visible = false
	matchbox.visible = false
	await _shoot("below" + suffix, Vector3(0.03, -0.22, -0.05), middle)
	_floor.visible = true
	matchbox.visible = true
	# The props turning fast, as the game blurs them.
	var speeds := PackedFloat32Array([3000.0, 3000.0, 3000.0, 3000.0])
	model.update(speeds, 0.0021)
	await _shoot("34_spinning" + suffix, shots[0][1], middle)
	model.update(PackedFloat32Array([0.0, 0.0, 0.0, 0.0]), 0.0)
	# The pilot's view: through its camera, at its tilt, the craft drawn.
	_camera.fov = 95.0
	_camera.near = 0.002
	_camera.position = model.position + (made["camera_at"] as Vector3)
	_camera.rotation_degrees = Vector3(made["camera_tilt"], 0.0, 0.0)
	await _frames(4)
	_save("onboard" + suffix)
	quit()


func _shoot(name: String, from: Vector3, at: Vector3) -> void:
	var up := Vector3.UP if absf((at - from).normalized().y) < 0.95 else Vector3.FORWARD
	_camera.look_at_from_position(from, at, up)
	await _frames(4)
	_save(name)


func _frames(count: int) -> void:
	for f in count:
		await process_frame


func _save(name: String) -> void:
	var image := root.get_texture().get_image()
	image.save_png(_out.path_join("whoop_%s.png" % name))
	print("saved ", name)


func _light_studio() -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.03, 0.035, 0.06) if _night else Color(0.55, 0.63, 0.75)
	sky_mat.sky_horizon_color = Color(0.05, 0.05, 0.07) if _night else Color(0.80, 0.82, 0.85)
	sky_mat.ground_horizon_color = sky_mat.sky_horizon_color
	sky_mat.ground_bottom_color = Color(0.02, 0.02, 0.02) if _night else Color(0.35, 0.35, 0.35)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.15 if _night else 0.7
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.ssao_enabled = true
	env.ssao_radius = 0.01
	var world := WorldEnvironment.new()
	world.environment = env
	_studio.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52.0, -35.0, 0.0)
	sun.light_energy = 0.03 if _night else 1.4
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 1.5
	sun.shadow_blur = 1.5
	_studio.add_child(sun)
	# The floor: mid grey, a line every 10 cm.
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
varying vec3 world;
void vertex() { world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 p = world.xz / 0.1;
	vec2 g = abs(fract(p - 0.5) - 0.5) / fwidth(p);
	float line = 1.0 - clamp(min(g.x, g.y), 0.0, 1.0);
	ALBEDO = mix(vec3(0.2), vec3(0.09), line);
	ROUGHNESS = 0.9;
}
"""
	var floor_mat := ShaderMaterial.new()
	floor_mat.shader = shader
	var plane := PlaneMesh.new()
	plane.size = Vector2(4.0, 4.0)
	_floor = MeshInstance3D.new()
	_floor.mesh = plane
	_floor.material_override = floor_mat
	_studio.add_child(_floor)
