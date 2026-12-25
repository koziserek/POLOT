extends SceneTree
## Pictures of the drawn hexacopter (craft_hexa.gd) in a plain studio:
##   godot --path godot -s tools/preview_craft_hexa.gd -- --out=DIR [--night]
## A mid-grey floor with a 1 m grid (and faint 10 cm lines), a soft sky and
## a sun; a 1.8 m pole and a 0.25 m box beside it for scale. The craft is
## built from the sim's own measures as the game will build it, stood on
## its feet, measured against the sim (printed), and photographed at
## 1920x1080 from all round, close up, through its own camera, and with its
## props at rest and spinning. `--night` makes it dark, to see the lights.

const Hexa := preload("res://craft_hexa.gd")
const Model := preload("res://drone_model.gd")

var _out := ""
var _night := false
var _view: SubViewport
var _eye: Camera3D
var _ground: MeshInstance3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
		elif arg == "--night":
			_night = true
	if _out == "":
		push_error("preview_craft_hexa: give --out=DIR")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(_out)
	_studio()

	var drone: Node3D = ClassDB.instantiate("Drone")
	drone.set_airframe("hexa")
	var layout: PackedVector4Array = drone.get_rotor_layout()
	var prop_radius: float = drone.get_prop_radius()
	var stance: float = drone.get_stance()
	var hook: Vector3 = drone.get_tow_hook()
	drone.free()
	var holder := Node3D.new()
	holder.position.y = stance
	_view.add_child(holder)
	var model: Node3D = Model.new()
	holder.add_child(model)
	var made := Hexa.build(layout, prop_radius, stance, hook)
	model._assemble(made, layout, prop_radius)
	_measure(model, made, layout, prop_radius, stance, hook)

	var speeds := PackedFloat32Array()
	speeds.resize(layout.size())
	model.update(speeds, 0.0)
	var mid := Vector3(0.0, stance, 0.0)
	var night := "_night" if _night else ""
	await _shot("front34" + night, Vector3(-1.25, stance + 0.75, -1.35), mid, 32.0)
	await _shot("rear34" + night, Vector3(1.3, stance + 0.85, 1.3), mid, 32.0)
	await _shot("top" + night, Vector3(0.0, stance + 2.2, 0.001), mid, 26.0)
	_ground.visible = false
	await _shot("under" + night, Vector3(0.7, stance - 1.6, 0.9), mid, 30.0)
	_ground.visible = true
	if _night:
		quit()
		return
	await _shot("side", Vector3(-2.0, stance + 0.05, 0.0), Vector3(0.0, stance - 0.05, 0.0), 28.0)
	await _shot("front", Vector3(0.0, stance + 0.05, -2.0), Vector3(0.0, stance - 0.05, 0.0), 28.0)
	# Close: the front right motor, its arm, ESC and leg; the middle.
	var rotor := Vector3(layout[2].x, layout[2].y + stance, layout[2].z)
	await _shot("close_motor", rotor + Vector3(0.22, 0.10, -0.20), rotor + Vector3(-0.06, -0.04, 0.03), 30.0)
	await _shot("close_arm_under", rotor + Vector3(0.05, -0.30, -0.28), rotor + Vector3(-0.08, -0.05, 0.06), 34.0)
	await _shot("close_middle", Vector3(-0.42, stance + 0.26, -0.40), Vector3(0.0, stance + 0.02, 0.0), 30.0)
	await _shot("close_back", Vector3(0.30, stance + 0.30, 0.45), Vector3(0.0, stance + 0.03, 0.04), 30.0)
	await _shot("close_release", Vector3(0.20, stance - 0.12, -0.22), Vector3(0.0, stance - 0.045, 0.0), 26.0)
	# Through its own camera, the craft drawn (in the game only its shadow).
	_eye.fov = 95.0
	_eye.near = 0.005
	_eye.global_transform = holder.global_transform * Transform3D(Basis(Vector3.RIGHT, deg_to_rad(made["camera_tilt"])), made["camera_at"])
	await _frames()
	_save("onboard")
	_eye.near = 0.02
	# The props at rest and spinning, as the game shows them.
	await _shot("props_rest", Vector3(0.75, stance + 0.85, -0.85), mid + Vector3(0.0, 0.03, -0.05), 34.0)
	for s in speeds.size():
		speeds[s] = 900.0
	model.update(speeds, 0.0123)
	await _shot("props_spun", Vector3(0.75, stance + 0.85, -0.85), mid + Vector3(0.0, 0.03, -0.05), 34.0)
	for s in speeds.size():
		speeds[s] = 300.0
	model.update(speeds, 0.0)
	await _shot("props_slow", Vector3(0.75, stance + 0.85, -0.85), mid + Vector3(0.0, 0.03, -0.05), 34.0)
	quit()


## The floor, the sky, the sun, the pole and the box, in a viewport of
## our own.
func _studio() -> void:
	_view = SubViewport.new()
	_view.size = Vector2i(1920, 1080)
	_view.own_world_3d = true
	_view.msaa_3d = Viewport.MSAA_4X
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_view)
	var sky_mat := ProceduralSkyMaterial.new()
	if _night:
		sky_mat.sky_top_color = Color(0.01, 0.012, 0.025)
		sky_mat.sky_horizon_color = Color(0.03, 0.035, 0.05)
		sky_mat.ground_bottom_color = Color(0.01, 0.01, 0.01)
		sky_mat.ground_horizon_color = Color(0.03, 0.035, 0.05)
		sky_mat.energy_multiplier = 0.4
	else:
		sky_mat.sky_top_color = Color(0.55, 0.65, 0.80)
		sky_mat.sky_horizon_color = Color(0.82, 0.85, 0.88)
		sky_mat.ground_horizon_color = Color(0.70, 0.70, 0.70)
		sky_mat.ground_bottom_color = Color(0.45, 0.45, 0.45)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.15 if _night else 1.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.ssao_enabled = true
	env.glow_enabled = _night
	env.glow_intensity = 1.0
	var world := WorldEnvironment.new()
	world.environment = env
	_view.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52.0, -35.0, 0.0)
	sun.light_energy = 0.04 if _night else 1.3
	sun.light_color = Color(0.6, 0.7, 1.0) if _night else Color(1.0, 0.97, 0.92)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 12.0
	_view.add_child(sun)

	var floor_shader := Shader.new()
	floor_shader.code = """
shader_type spatial;
varying vec3 world;
void vertex() { world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
float lines(vec2 p, float spacing, float half_width) {
	vec2 g = abs(fract(p / spacing + 0.5) - 0.5) * spacing;
	vec2 w = fwidth(p);
	vec2 l = 1.0 - smoothstep(vec2(half_width), vec2(half_width) + w, g);
	return max(l.x, l.y);
}
void fragment() {
	float major = lines(world.xz, 1.0, 0.006);
	float minor = lines(world.xz, 0.1, 0.0015);
	ALBEDO = vec3(0.32) * (1.0 - 0.10 * minor) * (1.0 - 0.45 * major);
	ROUGHNESS = 0.9;
}
"""
	var floor_mat := ShaderMaterial.new()
	floor_mat.shader = floor_shader
	var plane := PlaneMesh.new()
	plane.size = Vector2(40.0, 40.0)
	_ground = MeshInstance3D.new()
	_ground.mesh = plane
	_ground.material_override = floor_mat
	_view.add_child(_ground)
	# The pole, in fifths of a metre of red and white, and the box.
	for s in 9:
		var piece := CylinderMesh.new()
		piece.top_radius = 0.015
		piece.bottom_radius = 0.015
		piece.height = 0.2
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.8, 0.1, 0.08) if s % 2 == 0 else Color(0.92, 0.92, 0.9)
		var node := MeshInstance3D.new()
		node.mesh = piece
		node.material_override = mat
		node.position = Vector3(0.8, 0.1 + 0.2 * s, 0.55)
		_view.add_child(node)
	var box := BoxMesh.new()
	box.size = Vector3.ONE * 0.25
	var box_mat := StandardMaterial3D.new()
	box_mat.albedo_color = Color(0.75, 0.6, 0.38)
	var box_node := MeshInstance3D.new()
	box_node.mesh = box
	box_node.material_override = box_mat
	box_node.position = Vector3(-0.75, 0.125, 0.5)
	_view.add_child(box_node)
	_eye = Camera3D.new()
	_view.add_child(_eye)
	_eye.current = true


## The model's measures against the sim's, printed.
func _measure(model: Node3D, made: Dictionary, layout: PackedVector4Array, prop_radius: float, stance: float, hook: Vector3) -> void:
	var box := AABB()
	var first := true
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh is CylinderMesh:
			continue
		var part: AABB = model.global_transform.affine_inverse() * mesh.global_transform * mesh.get_aabb()
		box = part if first else box.merge(part)
		first = false
	var reach := 0.0
	for rotor in layout:
		reach = maxf(reach, Vector2(rotor.x, rotor.z).length())
		print("rotor at (%.4f, %.4f, %.4f) turning %s" % [rotor.x, rotor.y, rotor.z, "clockwise" if rotor.w > 0.0 else "anticlockwise"])
	print("sim: reach %.3f m, prop radius %.3f m, tip to tip %.3f m, stands %.3f m, hook %s" % [reach, prop_radius, 2.0 * (reach + prop_radius), stance, hook])
	print("drawn: x %.3f to %.3f (%.3f wide), z %.3f to %.3f (%.3f long), y %.3f to %.3f (%.3f tall)" % [box.position.x, box.end.x, box.size.x, box.position.z, box.end.z, box.size.z, box.position.y, box.end.y, box.size.y])
	print("drawn lowest %.4f m against the ground at %.4f m" % [box.position.y, -stance])
	for key: String in ["body", "bell"]:
		var mesh: ArrayMesh = made[key]
		print("%s: %d triangles, %d vertices" % [key, mesh.surface_get_array_index_len(0) / 3, mesh.surface_get_array_len(0)])
	for p: ArrayMesh in made["props"]:
		print("prop: %d triangles, %d vertices, reaches %.4f m" % [p.surface_get_array_index_len(0) / 3, p.surface_get_array_len(0), maxf(p.get_aabb().end.x, -p.get_aabb().position.x)])
	print("triangles as drawn (all rotors): %d; camera at %s tilted %.0f" % [made["triangles"], made["camera_at"], made["camera_tilt"]])


func _shot(name: String, from: Vector3, to: Vector3, fov: float) -> void:
	_eye.fov = fov
	_eye.global_position = from
	_eye.look_at(to, Vector3.UP if absf((to - from).normalized().y) < 0.99 else Vector3.FORWARD)
	await _frames()
	_save(name)


func _frames() -> void:
	for f in 4:
		await RenderingServer.frame_post_draw


func _save(name: String) -> void:
	var path := _out.path_join(name + ".png")
	_view.get_texture().get_image().save_png(path)
	print("saved ", path)
