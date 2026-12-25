extends SceneTree
## Pictures of the glider as drawn (craft_glider.gd), put together as
## drone_model.gd will put it together (the lines in craft_glider.gd's
## header, copied below in `_assemble`), standing on a grey studio floor
## with a 1 m grid beside a 1.8 m pole and a 0.25 m box:
##
##     godot --path godot --audio-driver Dummy -s tools/preview_craft_glider.gd -- --out=DIR [--night]
##
## Prints its measures against the sim's (span, length, standing height,
## the contact points, the surfaces and which way they move, triangles),
## then saves 1920x1080 stills and quits.

const Model := preload("res://drone_model.gd")
const Kit := preload("res://craft_kit.gd")
const Glider := preload("res://craft_glider.gd")

var _vp: SubViewport
var _cam: Camera3D
var _out := "user://preview_glider"
var _night := false
var _ground: MeshInstance3D
var _model: Node3D
var _onboard: Camera3D
var _sun: DirectionalLight3D


func _initialize() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
		elif a == "--night":
			_night = true
	DirAccess.make_dir_recursive_absolute(_out)
	_run.call_deferred()


## What drone_model.gd's `setup_glider` does (craft_glider.gd's header).
func _assemble(model: Node3D, shape: Dictionary) -> Dictionary:
	var made: Dictionary = Glider.build(shape)
	model.size = 0.5 * float(shape["span"]) / Model.RACER_REACH
	model.camera_at = made["camera_at"]
	model.camera_tilt = made["camera_tilt"]
	model._add(made["body"], Vector3.ZERO, Kit.paint_material())
	model._add(made["clear"], Vector3.ZERO, made["clear_material"])
	for part: Dictionary in made["surfaces"]:
		var frame := Node3D.new()
		frame.transform = part["frame"]
		model.add_child(frame)
		var hinge := Node3D.new()
		for key: String in ["axis", "mix", "throw", "sense"]:
			hinge.set_meta(key, part[key])
		frame.add_child(hinge)
		model._into = hinge
		model._add(part["mesh"], Vector3.ZERO, Kit.paint_material())
		model._flaps.append(hinge)
	for part: Dictionary in made["brakes"]:
		var frame := Node3D.new()
		frame.transform = part["frame"]
		model.add_child(frame)
		model._into = frame
		var blade: MeshInstance3D = model._add(part["mesh"], Vector3.ZERO, Kit.paint_material())
		for key: String in ["channel", "in", "rise"]:
			blade.set_meta(key, part[key])
		model._brakes.append(blade)
	model._into = model
	return made


func _check(what: String, ok: bool, detail := "") -> void:
	print("%s  %s %s" % ["ok  " if ok else "FAIL", what, detail])


## The box round everything drawn of `model`, in its own frame.
func _extent(model: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var there: Transform3D = model.global_transform.affine_inverse() * mesh.global_transform
		var part: AABB = there * mesh.get_aabb()
		box = part if first else box.merge(part)
		first = false
	return box


func _run() -> void:
	var drone: Node3D = ClassDB.instantiate("Drone")
	drone.set_airframe("glider")
	var shape: Dictionary = drone.get_plane_shape()
	var stance: float = drone.get_stance()
	var hook: Vector3 = drone.get_tow_hook()
	drone.free()

	_build_studio()
	_model = Model.new()
	_vp.get_child(0).add_child(_model)
	_model.position = Vector3(0.0, stance, 0.0)
	var made := _assemble(_model, shape)
	await process_frame

	# Measures against the sim's.
	var box := _extent(_model)
	var span: float = shape["span"]
	print("glider: span drawn %.3f m, sim %.3f m" % [box.size.x, span])
	_check("as wide as its wing", absf(box.size.x / span - 1.0) < 0.04)
	_check("stands on what is drawn", box.position.y > -stance - 0.012 and box.position.y < -stance + 0.03, "(lowest %.4f m, stands %.4f m)" % [box.position.y, -stance])
	var nose := 0.0
	var tail := 0.0
	for point: Vector3 in shape["contacts"]:
		nose = minf(nose, point.z)
		tail = maxf(tail, point.z)
	_check("as long as it is", box.position.z < nose + 0.06 and box.end.z > tail - 0.12 and box.size.z < tail - nose + 0.35,
		"(%.3f to %.3f m drawn, contacts %.3f to %.3f)" % [box.position.z, box.end.z, nose, tail])
	print("height drawn %.3f m (top %.3f, fin top point %.3f + %.3f)" % [box.size.y, box.end.y, shape["contacts"][7].y, shape["radius"]])
	print("tow hook %s m; nose tip drawn at z %.3f" % [hook, box.position.z])
	var surfaces := 0
	var brakes := 0
	for panel: Dictionary in shape["panels"]:
		surfaces += int(not (panel["mix"] as PackedVector2Array).is_empty())
		brakes += int(int(panel["airbrake"]) >= 0)
	_check("every control surface", _model._flaps.size() == surfaces, "(%d of %d)" % [_model._flaps.size(), surfaces])
	_check("every airbrake", _model._brakes.size() == brakes, "(%d of %d)" % [_model._brakes.size(), brakes])
	var down := func(flap: Node3D) -> float: return -(flap.global_transform.basis.z.y - (flap.get_parent() as Node3D).global_transform.basis.z.y)
	_model.set_surfaces(PackedFloat32Array([1.0, 0.0, 0.0, 0.0]))
	var rolled := 0
	for flap: Node3D in _model._flaps:
		for part: Vector2 in (flap.get_meta("mix") as PackedVector2Array):
			if int(part.x) == 0:
				var left := flap.global_position.x < 0.0
				rolled += 1 if down.call(flap) * (1.0 if left else -1.0) > 0.05 else -1
	_check("ailerons: roll right, left one down", rolled == 2, "(%d)" % rolled)
	_model.set_surfaces(PackedFloat32Array([0.0, 1.0, 0.0, 0.0]))
	var raised := 0
	for flap: Node3D in _model._flaps:
		for part: Vector2 in (flap.get_meta("mix") as PackedVector2Array):
			if int(part.x) == 1:
				raised += 1 if down.call(flap) < -0.05 else -1
	_check("elevator: nose up, trailing edge up", raised == 2, "(%d)" % raised)
	_model.set_surfaces(PackedFloat32Array([0.0, 0.0, 1.0, 0.0]))
	var swung := 0
	for flap: Node3D in _model._flaps:
		for part: Vector2 in (flap.get_meta("mix") as PackedVector2Array):
			if int(part.x) == 2:
				swung += 1 if flap.global_transform.basis.z.x > 0.05 else -1
	_check("rudder: nose right, trailing edge right", swung == 1, "(%d)" % swung)
	var blade: Node3D = _model._brakes[0]
	var before := blade.position.y
	_model.set_surfaces(PackedFloat32Array([0.0, 0.0, 0.0, 1.0]))
	_check("airbrakes rise out of the wing", blade.position.y > before + 0.02, "(%.4f m)" % (blade.position.y - before))
	_model.set_surfaces(PackedFloat32Array([0.0, 0.0, 0.0, 0.0]))
	print("hinge lines (model m):")
	for flap: Node3D in _model._flaps:
		var frame := flap.get_parent() as Node3D
		print("  %s axis %s mix %s" % [frame.position, frame.basis * (flap.get_meta("axis") as Vector3), flap.get_meta("mix")])
	for b: Node3D in _model._brakes:
		print("  brake at %s rise %.3f" % [(b.get_parent() as Node3D).position, b.get_meta("rise")])
	var counts: Dictionary = made["counts"]
	print("triangles: %s, all %d" % [counts, made["triangles"]])
	var verts := 0
	for mesh: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		var arrays := mesh.mesh.surface_get_arrays(0)
		print("  mesh %s: %d vertices, %d triangles" % [mesh.get_parent().name, (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(), (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3])
		verts += (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	print("draw calls: %d, vertices %d" % [_model.find_children("*", "MeshInstance3D", true, false).size(), verts])
	print("camera at %s tilt %.1f" % [_model.camera_at, _model.camera_tilt])

	# The pictures.
	var target := Vector3(0.0, stance + 0.05, 0.15)
	var suffix := "_night" if _night else ""
	await _shot("34front" + suffix, Vector3(1.25, stance + 0.62, -1.45), target, 55.0)
	if _night:
		quit()
		return
	await _shot("34rear", Vector3(-1.3, stance + 0.66, 1.75), target, 55.0)
	await _shot("side", Vector3(5.2, stance + 0.15, 0.25), Vector3(0.0, stance + 0.05, 0.25), 21.0)
	await _shot("top", Vector3(0.0, stance + 4.4, 0.25), Vector3(0.0, stance, 0.25), 40.0, Vector3.FORWARD)
	_ground.visible = false
	_sun.rotation_degrees = Vector3(50.0, -140.0, 0.0)
	await _shot("under", Vector3(0.0, stance - 4.4, 0.25), Vector3(0.0, stance, 0.25), 40.0, Vector3.FORWARD)
	await _shot("wing_under", Vector3(0.75, stance - 0.9, 0.1), Vector3(0.75, stance, 0.0), 55.0, Vector3.FORWARD)
	_sun.rotation_degrees = Vector3(-50.0, -140.0, 0.0)
	_ground.visible = true
	await _shot("cockpit", Vector3(0.38, stance + 0.30, -0.62), Vector3(0.0, stance + 0.02, -0.28), 40.0)
	await _shot("nose", Vector3(0.22, stance + 0.02, -0.80), Vector3(0.0, stance - 0.04, -0.45), 40.0)
	await _shot("tail", Vector3(0.55, stance + 0.30, 1.45), Vector3(0.0, stance + 0.08, 1.0), 40.0)
	await _shot("fin_left", Vector3(-0.75, stance + 0.15, 1.0), Vector3(0.0, stance + 0.12, 1.0), 40.0)
	# Moved: right stick right and back, rudder right, brakes in; then the
	# other way with the brakes out.
	_model.set_surfaces(PackedFloat32Array([1.0, 1.0, 1.0, 0.0]))
	await _shot("moved_a", Vector3(-1.5, stance + 0.8, 2.0), target, 55.0)
	await _shot("tail_a", Vector3(0.55, stance + 0.30, 1.45), Vector3(0.0, stance + 0.08, 1.0), 40.0)
	_model.set_surfaces(PackedFloat32Array([-1.0, -1.0, -1.0, 1.0]))
	await _shot("moved_b", Vector3(-1.5, stance + 0.8, 2.0), target, 55.0)
	await _shot("tail_b", Vector3(0.55, stance + 0.30, 1.45), Vector3(0.0, stance + 0.08, 1.0), 40.0)
	await _shot("brake_out", Vector3(0.75, stance + 0.35, -0.35), Vector3(0.2, stance + 0.06, 0.0), 40.0)
	await _shot("aileron_out", Vector3(1.5, stance + 0.35, 0.55), Vector3(1.15, stance + 0.1, 0.05), 40.0)
	_model.set_surfaces(PackedFloat32Array([0.0, 0.0, 0.0, 0.0]))
	await _shot("brake_in", Vector3(0.75, stance + 0.35, -0.35), Vector3(0.2, stance + 0.06, 0.0), 40.0)
	# On board, as the game shows it: the craft only as its shadow.
	_onboard = Camera3D.new()
	_onboard.position = _model.camera_at
	_onboard.rotation_degrees.x = _model.camera_tilt
	_onboard.fov = 115.0
	_onboard.near = 0.02
	_model.add_child(_onboard)
	_model.set_shadow_only(true)
	_onboard.current = true
	await _frames()
	_save("onboard")
	_model.set_shadow_only(false)
	await _frames()
	_save("onboard_seen")
	quit()


func _shot(name: String, from: Vector3, at: Vector3, fov: float, up := Vector3.UP) -> void:
	_cam.current = true
	_cam.fov = fov
	_cam.position = from
	_cam.look_at(at, up)
	await _frames()
	_save(name)


func _frames() -> void:
	for i in 4:
		await RenderingServer.frame_post_draw


func _save(name: String) -> void:
	var path := _out.path_join("glider_%s.png" % name)
	_vp.get_texture().get_image().save_png(path)
	print("saved ", path)


func _build_studio() -> void:
	_vp = SubViewport.new()
	_vp.size = Vector2i(1920, 1080)
	_vp.msaa_3d = Viewport.MSAA_4X
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_vp.own_world_3d = true
	root.add_child(_vp)
	var world := Node3D.new()
	_vp.add_child(world)
	_cam = Camera3D.new()
	_cam.near = 0.02
	_cam.far = 500.0
	world.add_child(_cam)
	var env := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	var sun := DirectionalLight3D.new()
	_sun = sun
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 30.0
	if _night:
		sm.sky_top_color = Color(0.01, 0.015, 0.04)
		sm.sky_horizon_color = Color(0.03, 0.04, 0.08)
		sm.ground_horizon_color = Color(0.02, 0.025, 0.05)
		sm.ground_bottom_color = Color(0.0, 0.0, 0.01)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.1, 0.13, 0.25)
		env.ambient_light_energy = 0.4
		sun.light_color = Color(0.6, 0.7, 1.0)
		sun.light_energy = 0.15
	else:
		sm.sky_top_color = Color(0.35, 0.50, 0.75)
		sm.sky_horizon_color = Color(0.72, 0.78, 0.86)
		sm.ground_horizon_color = Color(0.5, 0.5, 0.52)
		sm.ground_bottom_color = Color(0.3, 0.3, 0.32)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.ambient_light_energy = 0.8
		sun.light_color = Color(1.0, 0.96, 0.9)
		sun.light_energy = 1.1
	sun.rotation_degrees = Vector3(-50.0, -140.0, 0.0)
	sky.sky_material = sm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.ssao_enabled = true
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)
	world.add_child(sun)
	# The floor, grey with a 1 m grid and fainter 0.1 m lines.
	_ground = MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(60.0, 60.0)
	_ground.mesh = plane
	var grid := ShaderMaterial.new()
	grid.shader = Shader.new()
	grid.shader.code = """
shader_type spatial;
varying vec3 w;
void vertex() { w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
float lines(vec2 p, float cell, float width) {
	vec2 q = p / cell;
	vec2 g = abs(fract(q - 0.5) - 0.5) / (fwidth(q) * width);
	return 1.0 - min(min(g.x, g.y), 1.0);
}
void fragment() {
	float big = lines(w.xz, 1.0, 1.5);
	float small = lines(w.xz, 0.1, 1.0) * 0.35;
	ALBEDO = mix(vec3(0.20), vec3(0.09), max(big, small));
	ROUGHNESS = 0.92;
}
"""
	_ground.material_override = grid
	world.add_child(_ground)
	var plain := StandardMaterial3D.new()
	plain.albedo_color = Color(0.75, 0.72, 0.66)
	var pole := MeshInstance3D.new()
	var rod := CylinderMesh.new()
	rod.top_radius = 0.02
	rod.bottom_radius = 0.02
	rod.height = 1.8
	pole.mesh = rod
	pole.material_override = plain
	pole.position = Vector3(1.9, 0.9, -0.9)
	world.add_child(pole)
	var cube := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE * 0.25
	cube.mesh = bm
	cube.material_override = plain
	cube.position = Vector3(-1.2, 0.125, -0.9)
	world.add_child(cube)
