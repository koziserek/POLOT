extends Node3D
## Preview of the street dressing (street.gd): three specimens round a small
## square, with a person-high pole and a 5 inch quad for scale. Saves still
## pictures and quits.
##
##   godot --path godot res://maps/props/street_preview.tscn -- --out=<dir> [--night] [--wind=8]

const Street := preload("res://maps/props/street.gd")

var out_dir := "user://street_preview"
var night := false
var wind_speed := 6.0
var cam: Camera3D
var north: Node3D
var west: Node3D
var east: Node3D


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			out_dir = arg.substr(6)
		elif arg == "--night":
			night = true
		elif arg.begins_with("--wind="):
			wind_speed = float(arg.substr(7))
	DirAccess.make_dir_recursive_absolute(out_dir)
	_build_world()
	cam = Camera3D.new()
	cam.fov = 70.0
	add_child(cam)
	cam.current = true
	# Wind from the west, along the north row's fronts: its signs swing.
	Street.set_wind(self, Vector3(wind_speed, 0, 0))
	if night:
		Street.material().set_shader_parameter("lamp", 1.0)
	await _shoots()
	get_tree().quit()


func _build_world() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	if night:
		sm.sky_top_color = Color(0.01, 0.015, 0.04)
		sm.sky_horizon_color = Color(0.03, 0.04, 0.08)
		sm.ground_horizon_color = Color(0.02, 0.025, 0.04)
		sm.ground_bottom_color = Color(0.005, 0.005, 0.01)
		sm.sun_angle_max = 2.0
	sky.sky_material = sm
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR if night else Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_color = Color(0.1, 0.13, 0.25)
	e.ambient_light_energy = 0.6 if night else 1.0
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.ssao_enabled = true
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	if night:
		sun.light_color = Color(0.6, 0.7, 1.0)
		sun.light_energy = 0.12
		sun.rotation_degrees = Vector3(-50, -30, 0)
	else:
		sun.light_color = Color(1.0, 0.95, 0.86)
		sun.light_energy = 1.3
		sun.rotation_degrees = Vector3(-38, -35, 0)
	add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(40, 40)
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.5, 0.46, 0.4)
	gm.roughness = 0.95
	pm.material = gm
	ground.mesh = pm
	add_child(ground)
	var pole := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.03
	cm.bottom_radius = 0.03
	cm.height = 1.8
	var pmat := StandardMaterial3D.new()
	pmat.albedo_color = Color(0.9, 0.1, 0.1)
	cm.material = pmat
	pole.mesh = cm
	pole.position = Vector3(1.5, 0.9, -7.5)
	add_child(pole)
	var quad := MeshInstance3D.new()
	var qm := BoxMesh.new()
	qm.size = Vector3(0.25, 0.06, 0.25)
	var qmat := StandardMaterial3D.new()
	qmat.albedo_color = Color(0.1, 0.1, 0.1)
	qm.material = qmat
	quad.mesh = qm
	quad.position = Vector3(2.5, 2.0, -8.0)
	add_child(quad)
	# Three specimens: the north row facing south, the west and east rows
	# facing into the square.
	north = Street.specimens(1)
	north.position = Vector3(0, 0, -12)
	add_child(north)
	west = Street.specimens(2)
	west.position = Vector3(-12, 0, 0)
	west.rotation_degrees = Vector3(0, 90, 0)
	add_child(west)
	east = Street.specimens(3)
	east.position = Vector3(12, 0, 0)
	east.rotation_degrees = Vector3(0, -90, 0)
	add_child(east)
	# A chart of every emblem on boards facing the square, for checking.
	var chart := Street.new_set()
	var frame := Transform3D(Basis(Vector3.LEFT, Vector3.UP, Vector3.BACK * -1.0), Vector3(0, 0, 16))
	for i in Street.EMBLEMS.size():
		var x := -8.45 + i * 1.3
		Street._box(chart["near"], frame, Vector3(x, 1.6, 0.0), Vector3(1.0, 0, 0) * 0.85, Vector3(0, 0.6, 0), Vector3(0, 0, 0.04),
			Street.SIGN_PAINTS[i % Street.SIGN_PAINTS.size()], Street.fin(Street.F.SIGN, float(i), 0.0, 0.25 + 0.5 * (i % 2)))
		Street._blk(chart["near"], frame, Vector3(x, 0.65, -0.05), Vector3(0.05, 1.3, 0.05), Street.DARK_WOOD, Street.fin(Street.F.WOOD))
	Street.commit(chart, self, "EmblemChart")


func _look(from: Vector3, at: Vector3) -> void:
	cam.global_position = from
	cam.look_at(at, Vector3.UP)


func _shot(name: String, settle := 8) -> void:
	for i in settle:
		await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := out_dir.path_join(("night_" if night else "") + name + ".png")
	img.save_png(path)
	print("SHOT ", path, " ", img.get_size())


func _shoots() -> void:
	# Overview: 25 m off, 30 degrees down, into the square.
	var target := Vector3(0, 1.5, -5)
	_look(target + Vector3(0, sin(deg_to_rad(30.0)), cos(deg_to_rad(30.0))) * 25.0, target)
	await _shot("overview", 20)
	# A pilot's eye: 2 m up, 6 m off the north row, along it.
	_look(Vector3(-9, 2.0, -6.0), Vector3(2, 2.3, -12.5))
	await _shot("pilot")
	# The same from the west row toward the north-west corner.
	_look(Vector3(-6.0, 2.0, 6.0), Vector3(-12, 2.0, -4.0))
	await _shot("pilot_west")
	# Close: the north shop's sign, seen along the wall, so its face shows.
	var signs: Array = north.get_meta("signs")
	var s: Vector3 = north.to_global(signs[0]) if not signs.is_empty() else Vector3(-5, 2.6, -11.5)
	_look(s + Vector3(2.6, -0.7, 1.4), s + Vector3(0, -0.2, -0.1))
	await _shot("close_sign")
	# Close: the north dwelling's water butt and its foot.
	var b := Vector3(5, 0.6, -11.5)
	var out := Vector3.BACK
	for spec: Node3D in [north, west, east]:
		var butts: Array = spec.get_meta("butts")
		if not butts.is_empty():
			b = spec.to_global(butts[0])
			out = spec.global_basis.z
			break
	var along := Vector3.UP.cross(out)
	_look(b + out * 3.2 + along * 1.6 + Vector3(0, 1.0, 0), b + along * 0.8 - Vector3(0, 0.1, 0))
	await _shot("close_dwelling")
	_look(Vector3(-4.5, 1.6, -7.5), Vector3(-5.0, 0.6, -12.0))
	await _shot("close_yard")
	_look(Vector3(0, 1.7, 8.5), Vector3(0, 1.5, 16))
	await _shot("emblems")
	# Three frames 0.2 s apart at the sign in a 12 m/s wind, to see it swing.
	Street.set_wind(self, Vector3(12.0, 0, 0))
	_look(s + Vector3(1.8, -0.8, 2.6), s + Vector3(0, -0.3, 0))
	for i in 3:
		await _shot("swing_%d" % i, 2)
		await get_tree().create_timer(0.2).timeout
