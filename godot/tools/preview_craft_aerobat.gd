extends SceneTree
## Pictures of the drawn aerobatic plane (craft_aerobat.gd) in a plain
## studio, put together by drone_model.gd as `setup_aerobat` does it:
##   godot --path godot -s tools/preview_craft_aerobat.gd -- --out=DIR [--night]
## A mid-grey floor with a 1 m grid (and a faint 10 cm one), a soft sky and
## a sun, a 1.8 m pole and a 0.25 m box beside it for scale. The plane
## stands on its three wheels as the sim's contact points stand it, nose
## up. Saves 1920x1080 stills (three-quarter front and rear, side, front,
## top, underside, close looks at the nose and canopy, the tail and the
## gear, the surfaces moved both ways, the propeller at rest and spun, the
## pilot's view through its camera), prints its measures against the sim's
## and checks them as tests/plane_model_test.gd does. With `--night` the
## light is dark, to see the lights glow. Then quits.

const Model := preload("res://drone_model.gd")
const Aerobat := preload("res://craft_aerobat.gd")

const SIZE := Vector2i(1920, 1080)

var _view: SubViewport
var _camera: Camera3D
var _out := ""
var _failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var night := false
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
		elif arg == "--night":
			night = true
	if _out.is_empty():
		push_error("preview_craft_aerobat: give --out=DIR")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(_out)

	# What the sim flies.
	var drone: Node3D = ClassDB.instantiate("Drone")
	if not drone.set_airframe("aerobat"):
		push_error("no aerobat in the sim")
		quit(1)
		return
	var shape: Dictionary = drone.get_plane_shape()
	var layout: PackedVector4Array = drone.get_rotor_layout()
	var prop_radius: float = drone.get_prop_radius()
	var stance: float = drone.get_stance()
	drone.free()

	_view = SubViewport.new()
	_view.size = SIZE
	_view.own_world_3d = true
	_view.msaa_3d = Viewport.MSAA_4X
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_view)
	_studio(night)

	# Standing: the main wheels and the tail wheel on the ground at once.
	var contacts: PackedVector3Array = shape["contacts"]
	var radius: float = shape["radius"]
	var main := contacts[0]
	var tail := contacts[2]
	var pitch := atan2(tail.y - main.y, tail.z - main.z)
	var holder := Node3D.new()
	holder.rotation.x = pitch
	holder.position.y = radius - (main.y * cos(pitch) - main.z * sin(pitch))
	_view.add_child(holder)

	var t0 := Time.get_ticks_usec()
	var model: Node3D = Model.new()
	holder.add_child(model)
	model.size = 0.5 * float(shape["span"]) / Model.RACER_REACH
	model._blur_speed = Model.BLUR_SPEED / sqrt(prop_radius / Model.RACER_PROP)
	Aerobat.assemble(model, shape, layout, prop_radius)
	var built_ms := (Time.get_ticks_usec() - t0) / 1000.0
	_measure(model, shape, layout, prop_radius, stance, pitch, holder, built_ms)

	# The pole and the box beside it.
	var pole := MeshInstance3D.new()
	var pole_mesh := CylinderMesh.new()
	pole_mesh.top_radius = 0.015
	pole_mesh.bottom_radius = 0.015
	pole_mesh.height = 1.8
	pole.mesh = pole_mesh
	var pole_mat := StandardMaterial3D.new()
	pole_mat.albedo_color = Color(0.85, 0.55, 0.12)
	pole.material_override = pole_mat
	pole.position = Vector3(1.0, 0.9, 0.6)
	_view.add_child(pole)
	var box := MeshInstance3D.new()
	var box_mesh := BoxMesh.new()
	box_mesh.size = Vector3(0.25, 0.25, 0.25)
	box.mesh = box_mesh
	var box_mat := StandardMaterial3D.new()
	box_mat.albedo_color = Color(0.25, 0.45, 0.30)
	box.material_override = box_mat
	box.position = Vector3(0.9, 0.125, -0.5)
	_view.add_child(box)

	_camera = Camera3D.new()
	_camera.near = 0.01
	_camera.far = 200.0
	_view.add_child(_camera)
	_camera.make_current()

	var mid := Vector3(0.0, 0.22, 0.12)
	var tag := "_night" if night else ""
	if night:
		await _shot("aerobat_34" + tag, Vector3(-1.5, 0.8, -1.7), mid, 34.0)
		await _shot("aerobat_rear34" + tag, Vector3(1.5, 0.9, 1.9), mid, 34.0)
		quit(1 if _failed > 0 else 0)
		return
	await _shot("aerobat_34", Vector3(-1.5, 0.8, -1.7), mid, 34.0)
	await _shot("aerobat_rear34", Vector3(1.5, 0.9, 1.9), mid, 34.0)
	await _shot("aerobat_side", Vector3(3.0, 0.24, 0.15), Vector3(0.0, 0.24, 0.15), 28.0)
	await _shot("aerobat_front", Vector3(0.0, 0.28, -3.0), Vector3(0.0, 0.24, 0.0), 28.0)
	await _shot("aerobat_top", Vector3(0.0, 3.4, 0.15), Vector3(0.0, 0.0, 0.15), 28.0, Vector3.FORWARD)
	await _shot("aerobat_close_nose", Vector3(-0.42, 0.40, -0.62), Vector3(0.0, 0.26, -0.18), 34.0)
	await _shot("aerobat_close_cowl", Vector3(-0.16, 0.30, -0.62), Vector3(0.0, 0.25, -0.33), 34.0)
	await _shot("aerobat_close_tail", Vector3(0.55, 0.45, 1.3), Vector3(0.0, 0.18, 0.68), 34.0)
	await _shot("aerobat_close_gear", Vector3(-0.55, 0.12, -0.55), Vector3(-0.12, 0.07, -0.10), 34.0)
	var floor_node: Node3D = _view.get_node("Floor")
	floor_node.visible = false
	await _shot("aerobat_below", Vector3(0.7, -1.7, 0.5), mid, 34.0)
	floor_node.visible = true
	# The surfaces moved: roll right, nose up, nose right; then the other way.
	model.set_surfaces(PackedFloat32Array([1.0, 1.0, 1.0, 0.0]))
	await _shot("aerobat_moved_a", Vector3(1.4, 1.0, 1.9), mid, 34.0)
	model.set_surfaces(PackedFloat32Array([-1.0, -1.0, -1.0, 0.0]))
	await _shot("aerobat_moved_b", Vector3(1.4, 1.0, 1.9), mid, 34.0)
	await _shot("aerobat_moved_b_tail", Vector3(0.6, 0.55, 1.4), Vector3(0.0, 0.18, 0.68), 34.0)
	model.set_surfaces(PackedFloat32Array([0.0, 0.0, 0.0, 0.0]))
	# The propeller spun: as the game draws it at speed.
	model.update(PackedFloat32Array([900.0]), 0.0013)
	await _shot("aerobat_34_spun", Vector3(-1.5, 0.8, -1.7), mid, 34.0)
	model.update(PackedFloat32Array([0.0]), 0.0)
	# The pilot's view: as the game shows it (the plane only as a shadow),
	# and with the plane drawn, to see what of it is in view.
	_camera.position = holder.transform * (model.camera_at as Vector3)
	_camera.rotation = Vector3(pitch + deg_to_rad(model.camera_tilt), 0.0, 0.0)
	_camera.fov = 95.0
	_camera.near = 0.02
	model.set_shadow_only(true)
	await _frame("aerobat_onboard")
	model.set_shadow_only(false)
	_camera.near = 0.003
	await _frame("aerobat_onboard_drawn")
	quit(1 if _failed > 0 else 0)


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
	sun.directional_shadow_max_distance = 12.0
	sun.shadow_blur = 1.5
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
float lines(vec2 p) {
	vec2 d = abs(fract(p - 0.5) - 0.5) / fwidth(p);
	return 1.0 - min(min(d.x, d.y), 1.0);
}
void fragment() {
	float big = lines(world.xz);
	float small = lines(world.xz * 10.0) * 0.35;
	ALBEDO = mix(vec3(0.20), vec3(0.10), max(big, small));
	ROUGHNESS = 0.92;
}
"""
	floor_node.material_override = grid
	_view.add_child(floor_node)


func _check(what: String, ok: bool, detail := "") -> void:
	print("  %s  %s %s" % ["ok  " if ok else "FAIL", what, detail])
	if not ok:
		_failed += 1


## The model's measures beside the sim's, checked as the plane test checks
## them.
func _measure(model: Node3D, shape: Dictionary, layout: PackedVector4Array, prop_radius: float, stance: float, pitch: float, holder: Node3D, built_ms: float) -> void:
	var box := AABB()
	var first := true
	var lowest := INF
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh is CylinderMesh and (mesh.mesh as CylinderMesh).height < 0.004:
			continue
		var there: Transform3D = model.global_transform.affine_inverse() * mesh.global_transform
		var part: AABB = there * mesh.get_aabb()
		box = part if first else box.merge(part)
		first = false
		# How low it reaches standing, vertex by vertex.
		var arrays: Array = (mesh.mesh as Mesh).surface_get_arrays(0)
		var to_floor: Transform3D = holder.transform * there
		for v: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
			lowest = minf(lowest, (to_floor * v).y)
	var made := Aerobat.build(shape, layout, prop_radius)
	var counts: Dictionary = made["counts"]
	print("aerobat: built in %.0f ms; %d triangles in all" % [built_ms, made["triangles"]])
	for key: String in counts:
		print("  %s: %d triangles / %d vertices" % [key, counts[key].x, counts[key].y])
	var span: float = shape["span"]
	var contacts: PackedVector3Array = shape["contacts"]
	var nose := 0.0
	var tail := 0.0
	for point in contacts:
		nose = minf(nose, point.z)
		tail = maxf(tail, point.z)
	print("  model: %.1f wide, %.1f long (%.1f to %.1f), %.1f to %.1f high about the centre of mass (mm)" % [
		box.size.x * 1000.0, box.size.z * 1000.0, box.position.z * 1000.0, box.end.z * 1000.0, box.position.y * 1000.0, box.end.y * 1000.0])
	print("  sim: span %.1f, contacts from %.1f to %.1f, stands %.1f (mm); standing nose up %.2f degrees, centre of mass %.1f mm up" % [
		span * 1000.0, nose * 1000.0, tail * 1000.0, stance * 1000.0, rad_to_deg(pitch), holder.position.y * 1000.0])
	print("  lowest point standing: %.2f mm (0 is the floor)" % (lowest * 1000.0))
	_check("as wide as its wing", absf(box.size.x / span - 1.0) < 0.04, "(%.3f m drawn, %.3f m)" % [box.size.x, span])
	_check("stands on what is drawn", box.position.y > -stance - 0.012 and box.position.y < -stance + 0.03, "(lowest %.3f m, stands %.3f m)" % [box.position.y, -stance])
	_check("as long as it is", box.position.z < nose + 0.06 and box.end.z > tail - 0.12 and box.size.z < tail - nose + 0.35)
	_check("a propeller for each motor", model._props.size() == layout.size())
	_check("the size it is watched at", absf(model.size * Model.RACER_REACH / (0.5 * span) - 1.0) < 0.01)
	var surfaces := 0
	for panel: Dictionary in shape["panels"]:
		surfaces += int(not (panel["mix"] as PackedVector2Array).is_empty())
	_check("every control surface of the sim's", model._flaps.size() == surfaces, "(%d of %d)" % [model._flaps.size(), surfaces])
	var down := func(flap: Node3D) -> float: return -(flap.global_transform.basis.z.y - (flap.get_parent() as Node3D).global_transform.basis.z.y)
	model.set_surfaces(PackedFloat32Array([1.0, 0.0, 0.0, 0.0]))
	var rolled := 0
	for flap: Node3D in model._flaps:
		for part: Vector2 in (flap.get_meta("mix") as PackedVector2Array):
			if int(part.x) == 0:
				rolled += 1 if down.call(flap) * (1.0 if flap.global_position.x < 0.0 else -1.0) > 0.05 else -1
	_check("the ailerons move as the sim's", rolled >= 2, "(%d)" % rolled)
	model.set_surfaces(PackedFloat32Array([0.0, 1.0, 0.0, 0.0]))
	var raised := 0
	for flap: Node3D in model._flaps:
		for part: Vector2 in (flap.get_meta("mix") as PackedVector2Array):
			if int(part.x) == 1:
				raised += 1 if down.call(flap) < -0.05 else -1
	_check("the elevator moves as the sim's", raised >= 2, "(%d)" % raised)
	model.set_surfaces(PackedFloat32Array([0.0, 0.0, 1.0, 0.0]))
	var swung := 0
	for flap: Node3D in model._flaps:
		for part: Vector2 in (flap.get_meta("mix") as PackedVector2Array):
			if int(part.x) == 2:
				swung += 1 if flap.global_transform.basis.z.x > 0.05 else -1
	_check("the rudder moves as the sim's", swung == 1, "(%d)" % swung)
	model.set_surfaces(PackedFloat32Array([0.0, 0.0, 0.0, 0.0]))
	for surface: Dictionary in made["surfaces"]:
		print("  %s: hinge at %s m, axis %s, throw %.1f degrees, for %d of the sim's panels" % [
			surface["name"], surface["at"], surface["axis"], rad_to_deg(Model.FLAP_ANGLE * float(surface["throw"])), surface["panels"]])
	print("  propeller: hub %s m (sim %s), radius %.1f mm, turning %s" % [
		(model.get_child(model.get_child_count() - 1) as Node3D).position, Vector3(layout[0].x, layout[0].y, layout[0].z), prop_radius * 1000.0,
		"clockwise seen from ahead" if layout[0].w > 0.0 else "anticlockwise seen from ahead"])
	var spinner: ArrayMesh = made["spinner"]
	print("  spinner reaches %.1f mm ahead of the propeller" % (spinner.get_aabb().end.y * 1000.0))
	if shape.has("tow_hook"):
		print("  tow hook: sim %s m" % [shape["tow_hook"]])
	print("  camera at %s m, tilted %.0f degrees" % [model.camera_at, model.camera_tilt])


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
