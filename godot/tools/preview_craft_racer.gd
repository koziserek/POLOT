extends SceneTree
## Pictures of the drawn racer (craft_racer.gd) in a plain studio, put
## together by drone_model.gd as the game does it:
##   godot --path godot -s tools/preview_craft_racer.gd -- --out=DIR [--night] [--tilt=25]
## A mid-grey floor with a 10 cm grid, a soft sky and a sun, a 50 mm
## matchbox beside it for scale. Saves 1920x1080 stills (three-quarter
## front and rear, side, top, underside, close looks at the nose and a
## motor, the pilot's view through its camera, the props at rest and spun)
## and prints its measures against the sim's. With `--night` the light is
## dark, to see the lights glow. Then quits.

const Model := preload("res://drone_model.gd")
const Racer := preload("res://craft_racer.gd")

const SIZE := Vector2i(1920, 1080)

var _view: SubViewport
var _camera: Camera3D
var _out := ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var night := false
	var tilt := 25.0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
		elif arg == "--night":
			night = true
		elif arg.begins_with("--tilt="):
			tilt = float(arg.trim_prefix("--tilt="))
	if _out.is_empty():
		push_error("preview_craft_racer: give --out=DIR")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(_out)

	# What the sim flies.
	var layout := PackedVector4Array([Vector4(0.078, 0.015, 0.078, 1.0), Vector4(0.078, 0.015, -0.078, -1.0), Vector4(-0.078, 0.015, 0.078, -1.0), Vector4(-0.078, 0.015, -0.078, 1.0)])
	var prop_radius := 0.0635
	var sim_stance := 0.06
	if ClassDB.class_exists("Drone"):
		var drone: Node3D = ClassDB.instantiate("Drone")
		if drone.set_airframe("racer"):
			layout = drone.get_rotor_layout()
			prop_radius = drone.get_prop_radius()
			sim_stance = drone.get_stance()
		drone.free()
	else:
		print("(no Drone class: the racer's layout as written in params.rs)")

	_view = SubViewport.new()
	_view.size = SIZE
	_view.own_world_3d = true
	_view.msaa_3d = Viewport.MSAA_4X
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_view)
	_studio(night)

	# The craft, put together as the game does, standing on its own feet.
	var t0 := Time.get_ticks_usec()
	var made: Dictionary = Racer.build(layout, prop_radius, tilt)
	var built_ms := (Time.get_ticks_usec() - t0) / 1000.0
	var stands: float = made["stands"]
	var holder := Node3D.new()
	holder.position.y = stands
	_view.add_child(holder)
	var model: Node3D = Model.new()
	holder.add_child(model)
	model._assemble(made, layout, prop_radius)

	# The matchbox beside it.
	var box := MeshInstance3D.new()
	var box_mesh := BoxMesh.new()
	box_mesh.size = Vector3(0.036, 0.015, 0.050)
	box.mesh = box_mesh
	var box_mat := StandardMaterial3D.new()
	box_mat.albedo_color = Color(0.80, 0.30, 0.15)
	box.material_override = box_mat
	box.position = Vector3(0.20, 0.0075, 0.05)
	_view.add_child(box)

	_measure(model, made, layout, prop_radius, stands, sim_stance, built_ms)

	_camera = Camera3D.new()
	_camera.near = 0.005
	_camera.far = 100.0
	_view.add_child(_camera)
	_camera.make_current()

	var mid := Vector3(0.0, stands + 0.01, 0.0)
	var tag := "_night" if night else ""
	await _shot("racer_34" + tag, Vector3(-0.36, stands + 0.22, -0.42), mid, 30.0)
	if night:
		await _shot("racer_rear34" + tag, Vector3(0.36, stands + 0.22, 0.42), mid, 30.0)
		quit()
		return
	await _shot("racer_rear34", Vector3(0.36, stands + 0.22, 0.42), mid, 30.0)
	await _shot("racer_side", Vector3(0.80, stands + 0.02, 0.0), Vector3(0.0, stands + 0.02, 0.0), 24.0)
	await _shot("racer_front", Vector3(0.0, stands + 0.05, -0.80), Vector3(0.0, stands + 0.02, 0.0), 24.0)
	await _shot("racer_top", Vector3(0.0, 0.95, 0.0), Vector3(0.0, 0.0, 0.0), 22.0, Vector3.FORWARD)
	await _shot("racer_close_nose", Vector3(-0.11, stands + 0.06, -0.15), Vector3(0.0, stands + 0.004, -0.045), 32.0)
	await _shot("racer_close_motor", Vector3(-0.05, stands + 0.075, -0.155), Vector3(-0.078, stands + 0.005, -0.078), 34.0)
	await _shot("racer_close_tail", Vector3(0.10, stands + 0.08, 0.17), Vector3(0.0, stands + 0.015, 0.055), 34.0)
	# From under, the floor taken away.
	var floor_node: Node3D = _view.get_node("Floor")
	floor_node.visible = false
	await _shot("racer_below", Vector3(0.30, stands - 0.55, 0.25), mid, 30.0)
	floor_node.visible = true
	# The props spun: as the game draws them at speed, and half way.
	var speeds := PackedFloat32Array([2500.0, 2500.0, 2500.0, 2500.0])
	model.update(speeds, 0.0013)
	await _shot("racer_34_spun", Vector3(-0.36, stands + 0.22, -0.42), mid, 30.0)
	speeds.fill(260.0)
	model.update(speeds, 0.4)
	await _shot("racer_34_half", Vector3(-0.36, stands + 0.22, -0.42), mid, 30.0)
	speeds.fill(0.0)
	model.update(speeds, 0.0)
	# The pilot's view: as the game shows it (the craft only as a shadow),
	# and with the craft drawn, to see what of it is in view.
	var onboard: Vector3 = holder.position + (made["camera_at"] as Vector3)
	_camera.position = onboard
	_camera.rotation_degrees = Vector3(float(made["camera_tilt"]), 0.0, 0.0)
	_camera.fov = 95.0
	_camera.near = 0.02
	model.set_shadow_only(true)
	await _frame("racer_onboard")
	model.set_shadow_only(false)
	_camera.near = 0.002
	await _frame("racer_onboard_drawn")
	quit()


## The floor, the sky and the sun.
func _studio(night: bool) -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	if night:
		sky_mat.sky_top_color = Color(0.01, 0.012, 0.02)
		sky_mat.sky_horizon_color = Color(0.02, 0.025, 0.035)
		sky_mat.ground_horizon_color = Color(0.02, 0.02, 0.025)
		sky_mat.ground_bottom_color = Color(0.0, 0.0, 0.0)
	else:
		sky_mat.sky_top_color = Color(0.55, 0.65, 0.80)
		sky_mat.sky_horizon_color = Color(0.80, 0.82, 0.85)
		sky_mat.ground_horizon_color = Color(0.55, 0.55, 0.55)
		sky_mat.ground_bottom_color = Color(0.3, 0.3, 0.3)
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.15 if night else 1.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_intensity = 0.6
	env.ssao_enabled = not night
	env.ssao_radius = 0.02
	env.ssao_intensity = 1.0
	var world := WorldEnvironment.new()
	world.environment = env
	_view.add_child(world)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55.0, -35.0, 0.0)
	sun.light_energy = 0.05 if night else 1.4
	sun.shadow_enabled = true
	# (At this scale the default split shadows and bias leave none.)
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 1.5
	sun.shadow_bias = 0.005
	sun.shadow_normal_bias = 0.3
	sun.shadow_blur = 1.0
	_view.add_child(sun)

	var floor_node := MeshInstance3D.new()
	floor_node.name = "Floor"
	var plane := PlaneMesh.new()
	plane.size = Vector2(6.0, 6.0)
	floor_node.mesh = plane
	var grid := ShaderMaterial.new()
	grid.shader = Shader.new()
	grid.shader.code = """
shader_type spatial;
uniform float cell = 0.1;
varying vec3 world;
void vertex() { world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 p = world.xz / cell;
	vec2 d = abs(fract(p - 0.5) - 0.5) / fwidth(p);
	float line = 1.0 - min(min(d.x, d.y), 1.0);
	ALBEDO = mix(vec3(0.20), vec3(0.11), line);
	ROUGHNESS = 0.92;
}
"""
	floor_node.material_override = grid
	_view.add_child(floor_node)


## Width, length, height standing, the rotors' places and the props' reach
## of the model, beside the sim's numbers.
func _measure(model: Node3D, made: Dictionary, layout: PackedVector4Array, prop_radius: float, stands: float, sim_stance: float, built_ms: float) -> void:
	var box := AABB()
	var first := true
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh is CylinderMesh:
			continue
		var there: Transform3D = model.global_transform.affine_inverse() * mesh.global_transform
		var part: AABB = there * mesh.get_aabb()
		box = part if first else box.merge(part)
		first = false
	var counts: Dictionary = made["counts"]
	print("racer: built in %.0f ms" % built_ms)
	print("  body %d triangles / %d vertices; bell %d / %d; prop %d / %d; all %d" % [
		counts["body"][0], counts["body"][1], counts["bell"][0], counts["bell"][1], counts["prop"][0], counts["prop"][1], made["triangles"]])
	print("  model: %.1f wide, %.1f long, %.1f high standing (mm), lowest %.1f, highest %.1f above the centre of mass" % [
		box.size.x * 1000.0, box.size.z * 1000.0, (box.end.y + stands) * 1000.0, box.position.y * 1000.0, box.end.y * 1000.0])
	print("  stands: model %.1f mm, sim %.1f mm (centre of mass above the ground)" % [stands * 1000.0, sim_stance * 1000.0])
	var span := 0.0
	for rotor in layout:
		span = maxf(span, absf(rotor.x) + prop_radius)
	print("  sim: prop tips %.1f wide, %.1f long, prop radius %.1f, wheelbase %.1f (mm)" % [
		2000.0 * span, 2000.0 * (absf(layout[0].z) + prop_radius), prop_radius * 1000.0, 2000.0 * Vector2(layout[0].x, layout[0].z).length()])
	var prop_mesh: ArrayMesh = made["props"][0]
	var prop_box := prop_mesh.get_aabb()
	print("  model prop reach %.1f mm" % [maxf(prop_box.end.x, maxf(-prop_box.position.x, maxf(prop_box.end.z, -prop_box.position.z))) * 1000.0])
	var mounts: Array = []
	for node: Node in model.get_children():
		if node is Node3D and not node is MeshInstance3D:
			mounts.append(node)
	for i in layout.size():
		var at: Vector3 = (mounts[i] as Node3D).position
		print("  rotor %d: model (%.1f, %.1f, %.1f) sim (%.1f, %.1f, %.1f) turning %s" % [
			i + 1, at.x * 1000.0, at.y * 1000.0, at.z * 1000.0, layout[i].x * 1000.0, layout[i].y * 1000.0, layout[i].z * 1000.0,
			"clockwise" if layout[i].w > 0.0 else "anticlockwise"])
	print("  camera at %s m, tilted %.0f degrees" % [made["camera_at"], made["camera_tilt"]])


func _shot(name: String, from: Vector3, to: Vector3, fov: float, up := Vector3.UP) -> void:
	_camera.fov = fov
	_camera.look_at_from_position(from, to, up)
	await _frame(name)


func _frame(name: String) -> void:
	for i in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	var path := _out.path_join(name + ".png")
	_view.get_texture().get_image().save_png(path)
	print("saved ", path)
