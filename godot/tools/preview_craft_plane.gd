extends SceneTree
## Pictures of the drawn trainer (craft_plane.gd) in a plain studio, put
## together as drone_model.gd will (the lines in craft_plane.gd's header):
##   godot --path godot -s tools/preview_craft_plane.gd -- --out=DIR [--night]
## A mid-grey floor with a 1 m grid (and 10 cm lines), a soft sky and a sun,
## a 1.8 m pole and a 0.25 m box beside it for scale. Saves 1920x1080
## stills (three-quarter front and rear, side, front, top, underside, close
## looks at the nose and the tail, the pilot's view through its camera,
## the surfaces moved both ways, the prop at rest and spun) and prints its
## measures against the sim's. With `--night` the light is dark, to see the
## lights glow. Then quits.

const Model := preload("res://drone_model.gd")
const Kit := preload("res://craft_kit.gd")
const Trainer := preload("res://craft_plane.gd")

const SIZE := Vector2i(1920, 1080)
const NOSE_STEER := 20.0

var _view: SubViewport
var _camera: Camera3D
var _out := ""
var _nose_wheel: Node3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var night := false
	var only := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
		elif arg == "--night":
			night = true
		elif arg.begins_with("--only="):
			only = arg.trim_prefix("--only=")
	if _out.is_empty():
		push_error("preview_craft_plane: give --out=DIR")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(_out)

	# What the sim flies.
	var drone: Node3D = ClassDB.instantiate("Drone")
	drone.set_airframe("plane")
	var layout: PackedVector4Array = drone.get_rotor_layout()
	var prop_radius: float = drone.get_prop_radius()
	var stance: float = drone.get_stance()
	var shape: Dictionary = drone.get_plane_shape()
	drone.free()

	_view = SubViewport.new()
	_view.size = SIZE
	_view.own_world_3d = true
	_view.msaa_3d = Viewport.MSAA_4X
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_view)
	_studio(night)

	# The plane, put together as the game will, standing on its wheels.
	var t0 := Time.get_ticks_usec()
	var made: Dictionary = Trainer.build(layout, prop_radius)
	var built_ms := (Time.get_ticks_usec() - t0) / 1000.0
	var holder := Node3D.new()
	holder.position.y = stance
	_view.add_child(holder)
	var model: Node3D = Model.new()
	holder.add_child(model)
	model._assemble(made, layout, prop_radius)
	# (The integrator's lines: the mount turned along the nose, the size,
	# the hinged parts.)
	for node: Node in model.get_children():
		if node is Node3D and not node is MeshInstance3D:
			(node as Node3D).rotation_degrees.x = -90.0
	model.size = 0.75 / Model.RACER_REACH
	for part: Dictionary in made["surfaces"]:
		model._hinges.append(_moving(model, part))
	_nose_wheel = _moving(model, made["nose_wheel"])

	# The pole and the box beside it.
	var pole_mat := StandardMaterial3D.new()
	pole_mat.albedo_color = Color(0.85, 0.85, 0.82)
	var band_mat := StandardMaterial3D.new()
	band_mat.albedo_color = Color(0.75, 0.12, 0.08)
	for s in 9:
		var piece := MeshInstance3D.new()
		var cylinder := CylinderMesh.new()
		cylinder.top_radius = 0.015
		cylinder.bottom_radius = 0.015
		cylinder.height = 0.2
		piece.mesh = cylinder
		piece.material_override = band_mat if s % 2 == 0 else pole_mat
		piece.position = Vector3(0.75, 0.1 + 0.2 * s, -1.15)
		_view.add_child(piece)
	var box := MeshInstance3D.new()
	var box_mesh := BoxMesh.new()
	box_mesh.size = Vector3(0.25, 0.25, 0.25)
	box.mesh = box_mesh
	var box_mat := StandardMaterial3D.new()
	box_mat.albedo_color = Color(0.70, 0.55, 0.30)
	box.material_override = box_mat
	box.position = Vector3(1.05, 0.125, -0.6)
	_view.add_child(box)

	_measure(model, made, layout, prop_radius, stance, shape, built_ms)

	_camera = Camera3D.new()
	_camera.near = 0.01
	_camera.far = 200.0
	_view.add_child(_camera)
	_camera.make_current()

	var mid := Vector3(0.0, stance + 0.0, 0.2)
	var tag := "_night" if night else ""
	var front34 := Vector3(-1.75, stance + 0.85, -1.9)
	var rear34 := Vector3(1.9, stance + 1.0, 2.4)
	if night:
		await _shot("plane_34" + tag, front34, mid, 34.0)
		await _shot("plane_rear34" + tag, rear34, mid, 34.0)
		quit()
		return
	if only.is_empty() or only == "main":
		await _shot("plane_34", front34, mid, 27.0)
		await _shot("plane_rear34", rear34, mid, 27.0)
		await _shot("plane_side", Vector3(-7.0, stance + 0.05, 0.25), Vector3(0.0, stance + 0.0, 0.25), 15.0)
		await _shot("plane_front", Vector3(0.0, stance + 0.1, -7.0), Vector3(0.0, stance + 0.0, 0.0), 15.0)
		await _shot("plane_top", Vector3(0.0, 8.0, 0.25), Vector3(0.0, 0.0, 0.25), 13.0, Vector3.FORWARD)
		var floor_node: Node3D = _view.get_node("Floor")
		floor_node.visible = false
		await _shot("plane_below", Vector3(0.9, stance - 2.2, 1.2), Vector3(0.0, stance - 0.05, 0.2), 32.0)
		floor_node.visible = true
	if only.is_empty() or only == "close":
		await _shot("plane_close_nose", Vector3(-0.42, stance + 0.06, -0.62), Vector3(0.0, stance - 0.07, -0.25), 30.0)
		await _shot("plane_close_cowl", Vector3(-0.16, stance + 0.02, -0.55), Vector3(0.0, stance - 0.01, -0.3), 30.0)
		await _shot("plane_close_tail", Vector3(-0.55, stance + 0.3, 1.25), Vector3(0.0, stance + 0.05, 0.8), 30.0)
		await _shot("plane_close_tail_under", Vector3(0.45, stance - 0.05, 1.2), Vector3(0.0, stance + 0.02, 0.8), 30.0)
		await _shot("plane_close_camera", Vector3(-0.42, stance + 0.35, -0.42), Vector3(0.0, stance + 0.12, -0.02), 30.0)
		await _shot("plane_close_gear", Vector3(-0.5, stance - 0.12, -0.15), Vector3(-0.08, stance - 0.12, 0.05), 32.0)
		var floor_node: Node3D = _view.get_node("Floor")
		floor_node.visible = false
		await _shot("plane_close_tip", Vector3(-0.95, stance + 0.25, -0.35), Vector3(-0.68, stance + 0.1, -0.02), 30.0)
		await _shot("plane_close_aileron_under", Vector3(0.75, stance - 0.4, 0.05), Vector3(0.45, stance + 0.06, 0.03), 30.0)
		floor_node.visible = true
	if only.is_empty() or only == "move":
		# The surfaces moved: roll right, nose up, rudder right; then the
		# other way.
		var moved := Vector3(1.35, stance + 0.75, 1.9)
		_surfaces(model, PackedFloat32Array([1.0, 1.0, 1.0, 0.0]))
		await _shot("plane_moved_a", moved, mid, 36.0)
		await _shot("plane_moved_a_front", front34, mid, 34.0)
		_surfaces(model, PackedFloat32Array([-1.0, -1.0, -1.0, 0.0]))
		await _shot("plane_moved_b", moved, mid, 36.0)
		await _shot("plane_moved_b_front", front34, mid, 34.0)
		_surfaces(model, PackedFloat32Array([0.0, 0.0, 0.0, 0.0]))
		# The prop spun: as the game draws it at speed.
		var near34 := Vector3(-0.75, stance + 0.25, -1.05)
		await _shot("plane_prop_rest", near34, Vector3(0.0, stance - 0.02, -0.2), 30.0)
		model.update(PackedFloat32Array([900.0]), 0.0013)
		await _shot("plane_prop_spun", near34, Vector3(0.0, stance - 0.02, -0.2), 30.0)
		model.update(PackedFloat32Array([0.0]), 0.0)
	if only.is_empty() or only == "onboard":
		# The pilot's view: as the game shows it (only the shadow), and
		# with the plane drawn, to see what of it is in view.
		_camera.position = holder.position + (made["camera_at"] as Vector3)
		_camera.rotation_degrees = Vector3(float(made["camera_tilt"]), 0.0, 0.0)
		_camera.fov = 95.0
		_camera.near = 0.02
		model.set_shadow_only(true)
		await _frame("plane_onboard")
		model.set_shadow_only(false)
		_camera.near = 0.005
		await _frame("plane_onboard_drawn")
	quit()


## A part that turns about `axis` in the frame `frame`, as drone_model's
## `_moving` will put it.
func _moving(model: Node3D, part: Dictionary) -> Node3D:
	var frame := Node3D.new()
	frame.transform = part["frame"]
	model.add_child(frame)
	var hinge := Node3D.new()
	hinge.set_meta("axis", part["axis"])
	frame.add_child(hinge)
	var mesh := MeshInstance3D.new()
	mesh.mesh = part["mesh"]
	mesh.material_override = Kit.paint_material()
	hinge.add_child(mesh)
	model._meshes.append(mesh)
	return hinge


func _surfaces(model: Node3D, surfaces: PackedFloat32Array) -> void:
	model.set_surfaces(surfaces)
	_nose_wheel.basis = Basis(Vector3.UP, -deg_to_rad(NOSE_STEER) * surfaces[2])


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
	env.ssao_radius = 0.1
	env.ssao_intensity = 1.0
	var world := WorldEnvironment.new()
	world.environment = env
	_view.add_child(world)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55.0, -35.0, 0.0)
	sun.light_energy = 0.05 if night else 1.4
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 8.0
	sun.shadow_bias = 0.02
	sun.shadow_normal_bias = 0.6
	sun.shadow_blur = 1.0
	_view.add_child(sun)

	var floor_node := MeshInstance3D.new()
	floor_node.name = "Floor"
	var plane := PlaneMesh.new()
	plane.size = Vector2(40.0, 40.0)
	floor_node.mesh = plane
	var grid := ShaderMaterial.new()
	grid.shader = Shader.new()
	grid.shader.code = """
shader_type spatial;
varying vec3 world;
void vertex() { world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
float lines(vec2 p, float width) {
	vec2 d = abs(fract(p - 0.5) - 0.5) / (fwidth(p) * width);
	return 1.0 - min(min(d.x, d.y), 1.0);
}
void fragment() {
	float major = lines(world.xz, 1.5);
	float minor = lines(world.xz * 10.0, 1.0) * 0.45;
	ALBEDO = mix(vec3(0.22), vec3(0.11), max(major, minor));
	ROUGHNESS = 0.92;
}
"""
	floor_node.material_override = grid
	_view.add_child(floor_node)


## Width, length, height standing and the parts' places on the model,
## beside the sim's numbers.
func _measure(model: Node3D, made: Dictionary, layout: PackedVector4Array, prop_radius: float, stance: float, shape: Dictionary, built_ms: float) -> void:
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
	print("plane: built in %.0f ms" % built_ms)
	var moving: Array = counts["surfaces"]
	print("  body %d triangles / %d vertices; bell %d / %d; prop %d / %d" % [
		counts["body"][0], counts["body"][1], counts["bell"][0], counts["bell"][1], counts["prop"][0], counts["prop"][1]])
	var names := ["left aileron", "right aileron", "elevator", "rudder", "nose wheel"]
	for i in moving.size():
		print("  %s %d / %d" % [names[i], moving[i][0], moving[i][1]])
	print("  all %d triangles" % made["triangles"])
	print("  model: %.1f wide (sim span %.1f), %.1f long (%.1f to %.1f), lowest %.1f (sim stands %.1f), highest %.1f (mm)" % [
		box.size.x * 1000.0, float(shape["span"]) * 1000.0, box.size.z * 1000.0, box.position.z * 1000.0, box.end.z * 1000.0,
		box.position.y * 1000.0, -stance * 1000.0, box.end.y * 1000.0])
	print("  stands %.1f mm high (top of the antenna)" % [(box.end.y + stance) * 1000.0])
	print("  rotor: sim (%.1f, %.1f, %.1f) w %+.0f, prop radius %.1f mm" % [layout[0].x * 1000.0, layout[0].y * 1000.0, layout[0].z * 1000.0, layout[0].w, prop_radius * 1000.0])
	var prop_box := (made["props"][0] as ArrayMesh).get_aabb()
	print("  model prop reach %.1f mm" % [maxf(prop_box.end.x, maxf(-prop_box.position.x, maxf(prop_box.end.z, -prop_box.position.z))) * 1000.0])
	var contacts: PackedVector3Array = shape["contacts"]
	for i in int(shape["wheels"]):
		print("  wheel %d: sim contact (%.1f, %.1f, %.1f) r %.1f, bottom %.1f" % [i, contacts[i].x * 1000.0, contacts[i].y * 1000.0, contacts[i].z * 1000.0,
			float(shape["radius"]) * 1000.0, (contacts[i].y - float(shape["radius"])) * 1000.0])
	for panel: Dictionary in shape["panels"]:
		var at: Vector3 = panel["at"]
		print("  panel at (%.0f, %.1f, %.0f) span %.0f chord %.0f incidence %.3f normal %s mix %s" % [at.x * 1000.0, at.y * 1000.0, at.z * 1000.0,
			float(panel["span"]) * 1000.0, float(panel["chord"]) * 1000.0, float(panel["incidence"]), panel["normal"], panel["mix"]])
	print("  tow hook sim %s" % [shape.get("tow_hook", "none")])
	for i in 5:
		var part: Dictionary = made["surfaces"][i] if i < 4 else made["nose_wheel"]
		print("  %s hinge at %s m, axis %s in a frame of X %s" % [names[i], (part["frame"] as Transform3D).origin, part["axis"], (part["frame"] as Transform3D).basis.x])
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
