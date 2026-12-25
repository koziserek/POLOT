extends SceneTree
## Pictures of the drawn 3" freestyle quad (craft_three.gd) in a plain
## studio, for looking it over:
##   godot --path godot -s tools/preview_craft_three.gd -- --out=DIR [--night]
## A mid-grey floor with a 10 cm grid, a soft sky and a sun, the craft on
## the floor on its own lowest point, a 50 mm box beside it. Saves 1920x1080
## stills (three-quarter front and rear, side, top, underside, close looks,
## the pilot's view, the props still and spun) and prints the craft's
## measures against the sim's. `--night` turns the light down to see the
## LEDs glow. Not headless: it renders.

const Three := preload("res://craft_three.gd")
const Model := preload("res://drone_model.gd")
const SIZE := Vector2i(1920, 1080)

var _view: SubViewport
var _eye: Camera3D
var _out := "."
var _night := false


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.substr(6)
		elif arg == "--night":
			_night = true
	DirAccess.make_dir_recursive_absolute(_out)
	_run.call_deferred()


func _run() -> void:
	var drone: Node3D = ClassDB.instantiate("Drone")
	if not drone.set_airframe("three"):
		push_error("no airframe 'three'")
		quit(1)
		return
	var layout: PackedVector4Array = drone.get_rotor_layout()
	var prop_radius: float = drone.get_prop_radius()
	var stance: float = drone.get_stance()
	drone.free()

	_view = SubViewport.new()
	_view.size = SIZE
	_view.msaa_3d = Viewport.MSAA_4X
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_view.own_world_3d = true
	root.add_child(_view)
	var world := Node3D.new()
	_view.add_child(world)

	var env := Environment.new()
	var sky_mat := ProceduralSkyMaterial.new()
	if _night:
		sky_mat.sky_top_color = Color(0.01, 0.012, 0.02)
		sky_mat.sky_horizon_color = Color(0.02, 0.022, 0.03)
		sky_mat.ground_horizon_color = Color(0.02, 0.022, 0.03)
		sky_mat.ground_bottom_color = Color(0.01, 0.01, 0.01)
	else:
		sky_mat.sky_top_color = Color(0.45, 0.55, 0.70)
		sky_mat.sky_horizon_color = Color(0.70, 0.72, 0.74)
		sky_mat.ground_horizon_color = Color(0.70, 0.70, 0.70)
		sky_mat.ground_bottom_color = Color(0.45, 0.45, 0.45)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.15 if _night else 1.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.ssao_enabled = true
	env.ssao_radius = 0.02
	env.ssao_intensity = 1.0
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55.0, -35.0, 0.0)
	sun.light_energy = 0.03 if _night else 1.3
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 1.5
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	world.add_child(sun)

	# The floor: mid grey, a line every 10 cm and a finer one every 1 cm.
	var floor_mesh := PlaneMesh.new()
	floor_mesh.size = Vector2(6.0, 6.0)
	var floor_mat := ShaderMaterial.new()
	floor_mat.shader = Shader.new()
	floor_mat.shader.code = """
shader_type spatial;
varying vec3 w;
void vertex() { w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
float lines(vec2 p, float step, float wide) {
	vec2 g = abs(fract(p / step - 0.5) - 0.5) * step;
	vec2 f = fwidth(p);
	vec2 l = 1.0 - smoothstep(vec2(wide) - f, vec2(wide) + f, g);
	return max(l.x, l.y);
}
void fragment() {
	float big = lines(w.xz, 0.1, 0.0008);
	float small = lines(w.xz, 0.01, 0.00025) * 0.35;
	ALBEDO = vec3(0.16) * (1.0 - 0.5 * max(big, small));
	ROUGHNESS = 0.85;
}
"""
	var ground := MeshInstance3D.new()
	ground.mesh = floor_mesh
	ground.material_override = floor_mat
	world.add_child(ground)

	# The craft, put together as drone_model.gd puts the drawn ones.
	var made: Dictionary = Three.build(layout, prop_radius, 30.0)
	var model: Node3D = Model.new()
	world.add_child(model)
	model._assemble(made, layout, prop_radius)
	var box := _extent(model)
	model.position.y = -box.position.y
	var lift := model.position.y

	# A 50 mm box (a matchbox) beside it.
	var matchbox := MeshInstance3D.new()
	var mb := BoxMesh.new()
	mb.size = Vector3(0.05, 0.015, 0.035)
	matchbox.mesh = mb
	var mb_mat := StandardMaterial3D.new()
	mb_mat.albedo_color = Color(0.75, 0.12, 0.08)
	matchbox.material_override = mb_mat
	matchbox.position = Vector3(0.14, 0.0075, 0.10)
	world.add_child(matchbox)

	_eye = Camera3D.new()
	_eye.fov = 30.0
	_eye.near = 0.005
	world.add_child(_eye)

	# The measures, against the sim's.
	print("--- three: measures (m) ---")
	for i in layout.size():
		print("rotor %d at (%.4f, %.4f, %.4f) %s" % [i, layout[i].x, layout[i].y, layout[i].z, "CW" if layout[i].w > 0.0 else "CCW"])
	var diag := Vector2(layout[0].x - layout[3].x, layout[0].z - layout[3].z).length()
	print("between opposite motors (sim) %.4f, prop radius (sim) %.4f, tip to tip across %.4f" % [diag, prop_radius, diag + 2.0 * prop_radius])
	print("drawn: width %.4f, length %.4f, height %.4f (from %.4f to %.4f)" % [box.size.x, box.size.z, box.size.y, box.position.y, box.end.y])
	print("lowest drawn point %.4f under the centre of mass; the sim stands it %.4f up (gap %.4f)" % [-box.position.y, stance, stance + box.position.y])
	print("camera at %s, tilt %.1f" % [str(made["camera_at"]), made["camera_tilt"]])
	var body: ArrayMesh = made["body"]
	print("triangles: body %d (vertices %d), bell %d, prop %d; all %d" % [
		made["body_triangles"], body.surface_get_array_len(0),
		made["bell_triangles"], made["prop_triangles"], made["triangles"]])
	var draws := 0
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		draws += 1
	print("mesh instances (draw calls): %d" % draws)
	# Each prop and its bell are on the hub.
	var hubs_ok := true
	for i in layout.size():
		var p: Node3D = model._props[i]
		hubs_ok = hubs_ok and p.global_position.distance_to(Vector3(layout[i].x, layout[i].y + lift, layout[i].z)) < 1.0e-4
	print("props on the sim's hubs: %s" % hubs_ok)

	var tag := "_night" if _night else ""
	var look := Vector3(0.0, lift + 0.0, 0.0)
	await _shot("34" + tag, Vector3(0.24, lift + 0.17, -0.30), look)
	if _night:
		await _shot("rear34" + tag, Vector3(-0.24, lift + 0.17, 0.30), look)
		quit()
		return
	await _shot("rear34", Vector3(-0.24, lift + 0.15, 0.32), look)
	await _shot("front", Vector3(0.0, lift + 0.03, -0.45), look)
	await _shot("side", Vector3(0.45, lift + 0.01, 0.0), look)
	await _shot("top", Vector3(0.0, lift + 0.50, 0.0001), look, Vector3(0.0, 0.0, -1.0))
	ground.visible = false
	matchbox.visible = false
	await _shot("below", Vector3(0.12, lift - 0.38, -0.10), look)
	ground.visible = true
	matchbox.visible = true
	_eye.fov = 26.0
	await _shot("close_camera", Vector3(0.075, lift + 0.055, -0.13), Vector3(0.0, lift + 0.004, -0.03))
	await _shot("close_stack", Vector3(-0.09, lift + 0.09, 0.08), Vector3(0.0, lift + 0.005, 0.01))
	await _shot("close_motor", Vector3(0.10, lift + 0.07, -0.13), Vector3(0.0495, lift + 0.0, -0.0495))
	await _shot("close_tail", Vector3(-0.08, lift + 0.03, 0.16), Vector3(0.0, lift + 0.0, 0.035))
	_eye.fov = 30.0
	# The props spun as the game shows them at speed.
	var speeds := PackedFloat32Array([2200.0, 2200.0, 2200.0, 2200.0])
	model.update(speeds, 0.0123)
	await _shot("34_spinning", Vector3(0.24, lift + 0.17, -0.30), look)
	model.update(PackedFloat32Array([150.0, 150.0, 150.0, 150.0]), 0.3)
	await _shot("34_turned", Vector3(0.24, lift + 0.17, -0.30), look)
	model.update(PackedFloat32Array([0.0, 0.0, 0.0, 0.0]), 0.0)
	# The pilot's view, from where the game puts its camera.
	var cam_at: Vector3 = made["camera_at"]
	_eye.fov = 95.0
	_eye.near = 0.02
	_eye.position = model.position + cam_at
	_eye.rotation_degrees = Vector3(float(made["camera_tilt"]), 0.0, 0.0)
	matchbox.position = Vector3(0.05, 0.0075, -0.35)
	await _frames(6)
	_save("onboard")
	quit()


## The box round everything drawn of `model` (not the blur discs), in its
## own frame.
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


func _frames(count: int) -> void:
	for i in count:
		await RenderingServer.frame_post_draw


func _shot(name: String, from: Vector3, at: Vector3, up := Vector3.UP) -> void:
	_eye.position = from
	_eye.look_at(at, up)
	await _frames(5)
	_save(name)


func _save(name: String) -> void:
	var path := _out.path_join("three_%s.png" % name)
	_view.get_texture().get_image().save_png(path)
	print("saved ", path)
