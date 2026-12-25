extends SceneTree
## Pictures of the field dressing (fields.gd) for comparing, then quits:
## the specimens for seeds 1-3 side by side on a patch of ground, a house
## front (10 m), a pole (1.8 m, a person) and a box (0.25 m, a 5 inch quad)
## for scale, and behind them a strip of rolling ground with a fence, a
## wall and hurdles run over it (posts upright, rails on the slope).
##
##     godot --path godot -s res://maps/props/fields_preview.gd -- --out=/some/dir
##         [--night] [--wind=5]
##
## Saves 1920x1080 PNGs: overview (25 m off, 30 deg down), wide (all
## three), pilot (2 m up, 6 m from the gate), close (stooks and the
## scarecrow), shed, slope; by day also wind-0/1/2 (the scarecrow 0.2 s
## apart in a 10 m/s wind) and calm.

const Fields := preload("res://maps/props/fields.gd")

var _vp: SubViewport
var _cam: Camera3D
var _out := "user://fields_preview"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	_out = args.get("out", _out)
	DirAccess.make_dir_recursive_absolute(_out)
	var night := args.has("night")
	var breeze := float(args.get("wind", "5"))
	_vp = SubViewport.new()
	_vp.size = Vector2i(1920, 1080)
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_vp.msaa_3d = Viewport.MSAA_4X
	_vp.own_world_3d = true
	root.add_child(_vp)
	var world := Node3D.new()
	_vp.add_child(world)
	_light(world, night)
	_scale_things(world)
	var groups: Array[Node3D] = []
	for i in 3:
		var s := Fields.specimens(i + 1)
		s.position.x = (i - 1) * 40.0
		world.add_child(s)
		groups.append(s)
		print("FIELDS seed %d: %d stooks, %d draw calls, triangles %s, %d solid boxes" % [i + 1, s.get_meta("stooks"),
				s.get_meta("draw_calls"), s.get_meta("triangles"), (s.get_meta("solids") as Array).size()])
	_slope(world)
	_cam = Camera3D.new()
	_cam.fov = 70.0
	_cam.far = 3000.0
	world.add_child(_cam)
	_cam.make_current()
	Fields.set_wind(world, Vector3(breeze, 0.0, breeze * 0.4))
	var mid: Node3D = groups[1]
	var crow: Vector3 = mid.get_meta("scarecrow")
	var shed: Transform3D = mid.get_meta("shed")
	await _shot("overview", Vector3(15.3, 12.5, 15.3), Vector3(0.0, 0.0, 0.0))
	await _shot("wide", Vector3(70.0, 48.0, -62.0), Vector3(0.0, 0.0, 8.0))
	await _shot("pilot", Vector3(6.0, 2.0, -19.0), Vector3(1.5, 0.9, -12.0))
	await _shot("close", crow + Vector3(2.2, 2.3, 2.6), crow + Vector3(-0.8, 0.6, -1.0))
	await _shot("shed", shed * Vector3(0.6, 2.0, 7.0), shed * Vector3(0.0, 1.0, 0.0))
	await _shot("slope", Vector3(-8.0, 3.5, 20.0), Vector3(2.0, 0.6, 30.0))
	if not night:
		Fields.set_wind(world, Vector3(10.0, 0.0, 4.0))
		var at := crow + Vector3(0.5, 1.6, 2.8)
		await _shot("wind-0", at, crow + Vector3(0.0, 1.2, 0.0))
		for k in [1, 2]:
			await create_timer(0.2).timeout
			await _shot("wind-%d" % k, at, crow + Vector3(0.0, 1.2, 0.0), 1)
		Fields.set_wind(world, Vector3.ZERO)
		await _shot("calm", at, crow + Vector3(0.0, 1.2, 0.0))
	quit()


func _shot(name: String, from: Vector3, to: Vector3, settle := 4) -> void:
	_cam.look_at_from_position(from, to)
	for i in settle:
		await process_frame
	await RenderingServer.frame_post_draw
	var path := "%s/%s.png" % [_out, name]
	_vp.get_texture().get_image().save_png(path)
	print("FIELDS saved ", path)


func _light(world: Node3D, night: bool) -> void:
	var sky := ProceduralSkyMaterial.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	env.sky.sky_material = sky
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 160.0
	if night:
		sky.sky_top_color = Color(0.01, 0.015, 0.04)
		sky.sky_horizon_color = Color(0.03, 0.04, 0.08)
		sky.ground_bottom_color = Color(0.01, 0.01, 0.02)
		sky.ground_horizon_color = Color(0.03, 0.04, 0.08)
		sky.sun_angle_max = 2.0
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.12, 0.15, 0.3)
		env.ambient_light_energy = 0.5
		sun.light_color = Color(0.6, 0.7, 1.0)
		sun.light_energy = 0.18
		sun.rotation_degrees = Vector3(-40.0, 130.0, 0.0)
	else:
		sky.sky_top_color = Color(0.32, 0.5, 0.78)
		sky.sky_horizon_color = Color(0.68, 0.74, 0.8)
		sun.light_energy = 1.25
		sun.light_color = Color(1.0, 0.95, 0.86)
		sun.rotation_degrees = Vector3(-36.0, -140.0, 0.0)
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)
	world.add_child(sun)


func _plain(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.95
	return m


func _scale_things(world: Node3D) -> void:
	var ground := MeshInstance3D.new()
	var gm := BoxMesh.new()
	gm.size = Vector3(130.0, 0.2, 44.0)
	gm.material = _plain(Color(0.45, 0.41, 0.35))
	ground.mesh = gm
	ground.position = Vector3(0.0, -0.1, 0.0)
	world.add_child(ground)
	var house := MeshInstance3D.new()
	var hm := BoxMesh.new()
	hm.size = Vector3(8.0, 10.0, 1.0)
	hm.material = _plain(Color(0.7, 0.68, 0.62))
	house.mesh = hm
	house.position = Vector3(-20.0, 5.0, 18.0)
	world.add_child(house)
	var pole := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.06
	pm.bottom_radius = 0.06
	pm.height = 1.8
	pm.material = _plain(Color(0.85, 0.2, 0.15))
	pole.mesh = pm
	pole.position = Vector3(2.0, 0.9, -15.5)
	world.add_child(pole)
	var quad := MeshInstance3D.new()
	var qm := BoxMesh.new()
	qm.size = Vector3(0.25, 0.06, 0.25)
	qm.material = _plain(Color(0.1, 0.1, 0.1))
	quad.mesh = qm
	quad.position = Vector3(2.6, 0.03, -15.5)
	world.add_child(quad)


## Rolling ground south of the patch, and a fence, a wall and hurdles run
## over it with fields.gd's line functions.
func _slope(world: Node3D) -> void:
	var height := func(p: Vector2) -> float:
		var amp := clampf((p.y - 22.0) / 4.0, 0.0, 1.0)
		return amp * (1.4 * sin(p.x * 0.16) + 0.5 * sin(p.x * 0.43 + p.y * 0.3) + 0.3)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for zi in 18:
		for xi in 70:
			var x0 := -35.0 + xi
			var z0 := 22.0 + zi
			var c := [Vector2(x0, z0), Vector2(x0 + 1.0, z0), Vector2(x0 + 1.0, z0 + 1.0), Vector2(x0, z0 + 1.0)]
			var v: Array[Vector3] = []
			for p: Vector2 in c:
				v.append(Vector3(p.x, float(height.call(p)), p.y))
			for tri: Array in [[0, 1, 2], [0, 2, 3]]:
				for k: int in tri:
					st.add_vertex(v[k])
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _plain(Color(0.42, 0.42, 0.3))
	world.add_child(mi)
	var f := Fields.new()
	f.fence(PackedVector2Array([Vector2(-33.0, 26.0), Vector2(33.0, 26.0)]), height, 41, PackedFloat32Array([40.0]), PackedFloat32Array([20.0]), 1.0)
	f.wall(PackedVector2Array([Vector2(-33.0, 31.0), Vector2(0.0, 31.5), Vector2(33.0, 31.0)]), height, 42, PackedFloat32Array([45.0]), PackedFloat32Array([15.0]), 0.0)
	f.hurdles(PackedVector2Array([Vector2(-33.0, 36.0), Vector2(33.0, 36.0)]), height, 43, PackedFloat32Array([30.0]))
	f.stooks(PackedVector2Array([Vector2(-30.0, 27.5), Vector2(30.0, 27.5), Vector2(30.0, 30.0), Vector2(-30.0, 30.0)]), height, 44, 0.0, 2.0, 3.5, 0.8)
	f.commit(world, "Slope")
