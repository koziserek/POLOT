extends SceneTree
## A look at the siege engines and wall-top gear (siege.gd) away from the
## map: three seeds' specimens side by side (thrown trebuchet left, cocked
## in the middle and right), each on a 40 x 40 m patch of paving, with a
## 10 m house front, person-high poles and a 5 inch quad for scale, by day
## (or at night with --night), saved as pictures, then quits.
##
##   godot --path godot --resolution 1920x1080 --audio-driver Dummy \
##       -s res://maps/props/siege_preview.gd -- --out=/some/dir [--night] \
##       [--solids] [--stats]
##
## --solids draws the solid boxes in see-through red; --stats prints each
## piece's copies, triangles and draw calls.
##
## Pictures: overview (25 m off, 30 deg down), pilot (2 m up, 6 m off,
## through the trebuchet's A-frames), close (the ballista from 3 m); by
## day also the trebuchet side on, the thrown one, the hoarding, the siege
## tower, the mantlet line, all three seeds, a far look from 1.5 km, and
## three frames 0.2 s apart of the thrown sling in a 15 m/s gale.

const Siege := preload("res://maps/props/siege.gd")

var _out := "."
var _night := false
var _solids := false
var _camera: Camera3D
var _world: Node3D
var _spots := {}
var _spots_left := {}
const SEEDS: Array[int] = [2, 1, 3]
const STEP := 40.0


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.substr(6)
		elif arg == "--night":
			_night = true
		elif arg == "--solids":
			_solids = true
		elif arg == "--stats":
			print(Siege.piece_stats())
	DirAccess.make_dir_recursive_absolute(_out)
	_build()
	_run()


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
		sky_mat.sun_angle_max = 2.0
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.12, 0.16, 0.3)
		env.ambient_light_energy = 0.35
		sun.light_color = Color(0.6, 0.7, 1.0)
		sun.light_energy = 0.25
		sun.rotation_degrees = Vector3(-35.0, 140.0, 0.0)
	else:
		sky_mat.sky_top_color = Color(0.28, 0.45, 0.75)
		sky_mat.sky_horizon_color = Color(0.68, 0.75, 0.85)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		sun.light_color = Color(1.0, 0.95, 0.86)
		sun.light_energy = 1.3
		sun.rotation_degrees = Vector3(-38.0, -35.0, 0.0)
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	_world.add_child(we)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 140.0
	_world.add_child(sun)

	for i in 3:
		_box(Vector3((i - 1) * STEP, -0.05, 0.0), Vector3(STEP - 0.1, 0.1, 40.0), Color(0.42, 0.38, 0.32))
	# A far plain, for the look from afar.
	_box(Vector3(0.0, -0.2, 0.0), Vector3(4000.0, 0.1, 4000.0), Color(0.3, 0.34, 0.22))
	# The house front, 10 m high, beside the middle specimens.
	_box(Vector3(17.5, 5.0, 6.0), Vector3(1.0, 10.0, 10.0), Color(0.7, 0.66, 0.6))
	for i in 3:
		var group := Siege.specimens(SEEDS[i])
		group.position = Vector3((i - 1) * STEP, 0.0, 0.0)
		_world.add_child(group)
		if i == 1:
			_spots = group.get_meta("spots")
			print("specimens: draw calls %d, copies %d, triangles %d, solid boxes %d" % [group.get_meta("draw_calls"), group.get_meta("copies"), group.get_meta("triangles"), Siege.solids_of(group).size()])
		if i == 0:
			_spots_left = group.get_meta("spots")
			for k in _spots_left:
				if _spots_left[k] is Vector3:
					_spots_left[k] += group.position
		if _solids:
			_draw_solids(group)
	# People-high poles and a 5 inch quad by the trebuchet, the ballista,
	# the mantlets and the siege tower.
	for p: Vector3 in [Vector3(-3.0, 0.0, 9.0), Vector3(2.4, 6.0, -12.6), Vector3(-6.0, 0.0, 8.0), Vector3(4.0, 0.0, -3.5), Vector3(-40.0 - 3.0, 0.0, 9.0)]:
		_pole(p)
	_box(Vector3(-2.4, 1.2, 9.0), Vector3(0.25, 0.05, 0.25), Color(0.1, 0.1, 0.1))
	_box(Vector3(-8.0, 2.5, 3.5 + 2.0), Vector3(0.25, 0.05, 0.25), Color(0.1, 0.1, 0.1))
	_camera = Camera3D.new()
	_camera.fov = 70.0
	_camera.far = 6000.0
	_world.add_child(_camera)
	_camera.current = true


func _pole(at: Vector3) -> void:
	var person := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.04
	cyl.bottom_radius = 0.04
	cyl.height = 1.8
	person.mesh = cyl
	person.position = at + Vector3(0.0, 0.9, 0.0)
	person.material_override = _mat(Color(0.9, 0.2, 0.8))
	_world.add_child(person)


func _draw_solids(group: Node3D) -> void:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(1.0, 0.1, 0.1, 0.3)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	for s: Array in Siege.solids_of(group):
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = s[1]
		mi.mesh = bm
		mi.material_override = m
		mi.transform = group.transform * (s[0] as Transform3D)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_world.add_child(mi)


func _box(at: Vector3, size: Vector3, color: Color) -> void:
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	m.mesh = b
	m.position = at
	m.material_override = _mat(color)
	_world.add_child(m)


func _mat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.9
	return m


func _look(from: Vector3, to: Vector3) -> void:
	_camera.position = from
	_camera.look_at(to)


func _shot(name: String) -> void:
	for i in 3:
		await process_frame
	var img := root.get_texture().get_image()
	var path := _out.path_join(name + ".png")
	img.save_png(path)
	print("saved ", path)


func _run() -> void:
	root.size = Vector2i(1920, 1080)
	var tag := "night_" if _night else "day_"
	if _solids:
		tag += "solids_"
	Siege.set_wind(_world, Vector3(4.0, 0.0, -2.0))
	await create_timer(1.0).timeout
	var tre: Vector3 = _spots["trebuchet"]
	var down := deg_to_rad(30.0)
	var az := deg_to_rad(35.0)
	var centre := Vector3(0.0, 3.0, 0.0)
	_look(centre + Vector3(sin(az) * cos(down), sin(down), cos(az) * cos(down)) * 25.0, centre)
	await _shot(tag + "overview")
	# Through both A-frames, under the axle.
	_look(Vector3(tre.x + 0.8, 2.0, tre.z - 1.45 - 6.0), Vector3(tre.x, 2.6, tre.z))
	await _shot(tag + "pilot")
	var bal: Vector3 = _spots["ballista"]
	_look(bal + Vector3(-2.3, 0.5, -1.1), bal + Vector3(0.0, -0.1, 0.3))
	await _shot(tag + "close")
	if _night:
		quit()
		return
	if _solids:
		_look(Vector3(tre.x + 14.0, 7.0, tre.z + 16.0), tre)
		await _shot(tag + "trebuchet")
		quit()
		return
	_look(Vector3(tre.x + 2.0, 8.0, tre.z + 19.0), tre + Vector3(0.0, 0.5, 0.0))
	await _shot(tag + "trebuchet_side")
	var tl: Vector3 = _spots_left["trebuchet"]
	_look(Vector3(tl.x + 6.0, 6.0, tl.z + 22.0), tl + Vector3(0.0, 3.5, 0.0))
	await _shot(tag + "trebuchet_thrown")
	var h: Vector3 = _spots["hoarding"]
	_look(h + Vector3(5.0, -3.2, 8.5), h + Vector3(0.0, -0.5, 0.0))
	await _shot(tag + "hoarding")
	var st: Vector3 = _spots["siege_tower"]
	_look(st + Vector3(-2.5, -4.0, 14.8), st)
	await _shot(tag + "siege_tower")
	var mt: Vector3 = _spots["mantlets"]
	_look(mt + Vector3(1.5, 0.9, -6.0), mt)
	await _shot(tag + "mantlets")
	_look(Vector3(0.0, 45.0, 80.0), Vector3(0.0, 0.0, 0.0))
	await _shot(tag + "three_seeds")
	_look(Vector3(600.0, 60.0, 1400.0), Vector3(0.0, 6.0, 0.0))
	_camera.fov = 4.0
	await _shot(tag + "far_1500m")
	_camera.fov = 70.0
	# The thrown sling in a gale, three frames 0.2 s apart.
	Siege.set_wind(_world, Vector3(15.0, 0.0, 0.0))
	var sling := tl + Vector3(2.7, 8.5, 0.0)
	_look(sling + Vector3(-1.0, -2.0, 9.0), sling)
	await create_timer(0.5).timeout
	for i in 3:
		await _shot(tag + "gale_%d" % i)
		await create_timer(0.2).timeout
	Siege.set_wind(_world, Vector3.ZERO)
	await create_timer(0.3).timeout
	await _shot(tag + "calm")
	quit()
