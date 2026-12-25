extends SceneTree
## A look at the flags (flags.gd) away from the map: three seeds' specimens
## side by side on a patch of paving with a house front, a person-high pole
## and a 5 inch quad for scale, by day (or at night with --night), saved as
## pictures, then quits.
##
##   godot --path godot --resolution 1920x1080 --audio-driver Dummy \
##       -s res://maps/props/flags_preview.gd -- --out=/some/dir [--night]
##
## Pictures: overview (25 m off, 30 deg down), pilot (2 m up, 6 m off),
## close (one flag from 3 m), all at a 6 m/s breeze; by day also the close
## look in a calm and in a 15 m/s gale, and three gale frames 0.2 s apart.

const Flags := preload("res://maps/props/flags.gd")

var _out := "."
var _night := false
var _camera: Camera3D
var _world: Node3D
var _close := Vector3.ZERO


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.substr(6)
		elif arg == "--night":
			_night = true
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
	sun.directional_shadow_max_distance = 80.0
	_world.add_child(sun)

	_box(Vector3(0.0, -0.05, 0.0), Vector3(40.0, 0.1, 40.0), Color(0.42, 0.38, 0.32))
	# The house front, 10 m high, behind the specimens.
	_box(Vector3(0.0, 5.0, -12.0), Vector3(30.0, 10.0, 1.0), Color(0.7, 0.66, 0.6))
	# A person's height and a 5 inch quad.
	var person := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.04
	cyl.bottom_radius = 0.04
	cyl.height = 1.8
	person.mesh = cyl
	person.position = Vector3(-1.5, 0.9, 6.0)
	person.material_override = _mat(Color(0.9, 0.2, 0.8))
	_world.add_child(person)
	_box(Vector3(-0.8, 1.2, 6.0), Vector3(0.25, 0.05, 0.25), Color(0.1, 0.1, 0.1))

	for i in 3:
		var group := Flags.specimens(i + 1)
		group.position = Vector3(-13.0 + 13.0 * i, 0.0, 0.0)
		_world.add_child(group)
		if i == 1:
			_close = group.position + (group.get_meta("close") as Vector3)
	_camera = Camera3D.new()
	_camera.fov = 70.0
	_world.add_child(_camera)
	_camera.current = true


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


func _wind(w: Vector3) -> void:
	Flags.set_wind(_world, w)


func _run() -> void:
	root.size = Vector2i(1920, 1080)
	var tag := "night_" if _night else "day_"
	# The breeze comes from the left-front, so flags fly away to the right.
	var breeze := Vector3(5.5, 0.0, -2.0)
	_wind(breeze)
	await create_timer(1.0).timeout
	var down := deg_to_rad(30.0)
	_look(Vector3(0.0, 25.0 * sin(down) + 2.0, 25.0 * cos(down)), Vector3(0.0, 2.0, 0.0))
	await _shot(tag + "overview")
	_look(Vector3(-4.0, 2.0, 8.0), Vector3(2.0, 3.0, 0.0))
	await _shot(tag + "pilot")
	_look(_close + Vector3(-0.5, 0.3, 3.4), _close + Vector3(1.2, -0.7, 0.0))
	await _shot(tag + "close")
	if _night:
		quit()
		return
	_wind(Vector3.ZERO)
	await create_timer(0.5).timeout
	await _shot(tag + "close_calm")
	_look(Vector3(-4.0, 2.0, 8.0), Vector3(2.0, 3.0, 0.0))
	await _shot(tag + "pilot_calm")
	_wind(Vector3(14.0, 0.0, -5.0))
	await create_timer(0.5).timeout
	await _shot(tag + "pilot_gale")
	_look(_close + Vector3(-0.5, 0.3, 3.4), _close + Vector3(1.2, -0.7, 0.0))
	for i in 3:
		await _shot(tag + "gale_%d" % i)
		await create_timer(0.2).timeout
	quit()
