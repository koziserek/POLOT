extends Node3D
## A still-picture preview of the fire props (fire.gd), to compare before
## anything goes into the map. Builds a patch of paving, a plain 10 m house
## front, a 1.8 m pole and a 5" quad for scale, the specimens for three
## seeds side by side, then saves pictures at 1920x1080 and quits.
##
##   godot --path godot res://maps/props/fire_preview.tscn -- \
##       --out=<dir> [--night] [--bench]
##
## Day: overview, pilot's pass, close looks, the close brazier at 0, 5 and
## 15 m/s of wind, three frames 0.2 s apart. Night: the same views, and the
## pilot's pass four ways: no fire light, glow discs only, real lights
## only, both. `--bench` also times the GPU for each (night only).

const Fire := preload("res://maps/props/fire.gd")
const SEEDS := [3, 17, 42]
const SPACING := 22.0

var _out := "."
var _night := false
var _bench := false
var _view: SubViewport
var _cam: Camera3D
var _groups: Array[Node3D] = []
var _middle: Node3D


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.substr(6)
		elif arg == "--night":
			_night = true
		elif arg == "--bench":
			_bench = true
	DirAccess.make_dir_recursive_absolute(_out)
	_view = SubViewport.new()
	_view.size = Vector2i(1920, 1080)
	_view.own_world_3d = true
	_view.msaa_3d = Viewport.MSAA_4X
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_view)
	_build()
	await _shoot_all()
	get_tree().quit()


func _build() -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	if _night:
		sky_mat.sky_top_color = Color(0.01, 0.015, 0.04)
		sky_mat.sky_horizon_color = Color(0.03, 0.04, 0.08)
		sky_mat.ground_horizon_color = Color(0.03, 0.035, 0.06)
		sky_mat.ground_bottom_color = Color(0.01, 0.01, 0.02)
		sky_mat.sun_angle_max = 1.0
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.13, 0.16, 0.26)
		env.ambient_light_energy = 0.6
		env.tonemap_exposure = 1.35
		env.glow_hdr_threshold = 0.8
		sun.light_color = Color(0.7, 0.78, 1.0)
		sun.light_energy = 0.18
		sun.rotation_degrees = Vector3(-35.0, 150.0, 0.0)
	else:
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.glow_hdr_threshold = 1.0
		sun.light_energy = 1.3
		sun.rotation_degrees = Vector3(-38.0, 210.0, 0.0)
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_intensity = 1.0
	env.glow_bloom = 0.1
	var we := WorldEnvironment.new()
	we.environment = env
	_view.add_child(we)
	_view.add_child(sun)

	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(72.0, 44.0)
	ground.mesh = plane
	ground.material_override = _plain(Color(0.42, 0.38, 0.33))
	ground.position = Vector3(0.0, 0.0, -2.0)
	_view.add_child(ground)
	var house := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(10.0, 10.0, 1.0)
	house.mesh = box
	house.material_override = _plain(Color(0.68, 0.64, 0.57))
	house.position = Vector3(-1.0, 5.0, -12.0)
	_view.add_child(house)
	var pole := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.03
	cyl.bottom_radius = 0.03
	cyl.height = 1.8
	pole.mesh = cyl
	pole.material_override = _plain(Color(0.8, 0.15, 0.1))
	pole.position = Vector3(1.5, 0.9, 5.5)
	_view.add_child(pole)
	var quad := MeshInstance3D.new()
	var qbox := BoxMesh.new()
	qbox.size = Vector3(0.25, 0.05, 0.25)
	quad.mesh = qbox
	quad.material_override = _plain(Color(0.1, 0.5, 0.9))
	quad.position = Vector3(2.1, 1.2, 5.5)
	_view.add_child(quad)

	for k in SEEDS.size():
		var spec := Fire.specimens(SEEDS[k], _night)
		spec.position = Vector3((k - 1) * SPACING, 0.0, 0.0)
		_view.add_child(spec)
		var group: Node3D = spec.get_node("Fires")
		Fire.set_lamp(group, 1.0 if _night else 0.0)
		_groups.append(group)
		var draws := 0
		for n in group.find_children("*", "MultiMeshInstance3D", true, false):
			draws += 1
		print("seed %d: %d multimesh draws, %d fires" % [SEEDS[k], draws, (spec.get_meta("fire_lights") as Array).size()])
		if k == 1:
			_middle = spec
	_cam = Camera3D.new()
	_cam.fov = 70.0
	_cam.far = 2000.0
	_view.add_child(_cam)


func _plain(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.9
	return m


func _look(from: Vector3, at: Vector3) -> void:
	_cam.global_position = from
	_cam.look_at(at, Vector3.UP)


func _wind(w: Vector3) -> void:
	for g in _groups:
		Fire.set_wind(g, w)


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := _view.get_texture().get_image()
	var tag := "night" if _night else "day"
	var path := "%s/fire-%s-%s.png" % [_out, tag, name]
	img.save_png(path)
	print("saved ", path)


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _shoot_all() -> void:
	await _wait(0.6)
	var brazier := Vector3(0.0, 0.0, 0.0)
	var beacon := Vector3.ZERO
	var forge := Vector3.ZERO
	var mid_lights: Array = _middle_lights()
	for l: Array in mid_lights:
		if l[1] == Fire.Kind.BRAZIER and brazier == Vector3.ZERO:
			brazier = l[0]
		elif l[1] == Fire.Kind.BEACON:
			beacon = l[0]
		elif l[1] == Fire.Kind.FORGE:
			forge = l[0]
	_wind(Vector3(1.5, 0.0, 0.5))
	# Overview: 25 m off at 30 deg down.
	var target := Vector3(0.0, 1.5, -1.5)
	_look(target + Vector3(0.0, 12.5, 21.65), target)
	await _save("overview")
	# The pilot's pass: 2 m up, about 6 m from the fires.
	_look(Vector3(-9.0, 2.0, 3.5), Vector3(2.0, 1.6, -3.5))
	await _save("pilot")
	# Close looks: a brazier, the wall torches, the beacon, the forge.
	_look(brazier + Vector3(1.6, 0.3, 2.0), brazier + Vector3(0.0, -0.2, 0.0))
	await _save("close-brazier")
	_look(Vector3(-4.0, 2.6, 0.5), Vector3(-4.0, 2.4, -4.0))
	await _save("close-torches")
	_look(beacon + Vector3(-3.0, 1.0, 5.0), beacon + Vector3(0.0, 0.2, 0.0))
	await _save("close-beacon")
	_look(forge + Vector3(3.5, 0.6, 2.5), forge + Vector3(0.0, -0.5, 0.0))
	await _save("close-forge")
	# Looking straight down on the beacon from above, as a drone would.
	_look(beacon + Vector3(0.5, 9.0, 0.6), beacon)
	await _save("above-beacon")
	# Wind: calm, a breeze, a gale (from the west, blowing to +X).
	var side := beacon + Vector3(-2.0, 1.0, 9.0)
	for w in [0.0, 5.0, 15.0]:
		_wind(Vector3(w, 0.0, 0.0))
		await _wait(0.4)
		_look(side, beacon + Vector3(-2.5, -0.5, 0.0))
		await _save("wind%02d" % int(w))
	# Three frames 0.2 s apart, close on the brazier, in a light breeze.
	_wind(Vector3(2.0, 0.0, 0.0))
	_look(brazier + Vector3(1.6, 0.3, 2.0), brazier + Vector3(0.0, -0.2, 0.0))
	for k in 3:
		await _save("frame%d" % k)
		await _wait(0.2)
	if _night:
		_look(Vector3(-9.0, 2.0, 3.5), Vector3(2.0, 1.6, -3.5))
		for mode in [["dark", false, false], ["discs", true, false], ["lights", false, true], ["both", true, true]]:
			for gr in _groups:
				Fire.show_light(gr, mode[1], mode[2])
			await _save("light-" + mode[0])
		_look(target + Vector3(0.0, 12.5, 21.65), target)
		for mode in [["dark", false, false], ["discs", true, false], ["lights", false, true]]:
			for gr in _groups:
				Fire.show_light(gr, mode[1], mode[2])
			await _save("overview-" + mode[0])
		if _bench:
			await _time_all(target)


func _middle_lights() -> Array:
	var out: Array = []
	for l: Array in _middle.get_meta("fire_lights", []):
		out.append([(l[0] as Vector3) + _middle.position, l[1]])
	return out


func _time_all(target: Vector3) -> void:
	var rid := _view.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	var n_lights := 0
	for gr in _groups:
		var lit := gr.get_node_or_null("Lights")
		if lit:
			n_lights += lit.get_child_count() - 1
	for view in [["overview", target + Vector3(0.0, 12.5, 21.65), target], ["pilot", Vector3(-9.0, 2.0, 3.5), Vector3(2.0, 1.6, -3.5)]]:
		_look(view[1], view[2])
		for mode in [["no fires", false, false, false], ["fires, no light", true, false, false], ["+discs", true, true, false], ["+lights", true, false, true], ["+both", true, true, true]]:
			for gr in _groups:
				gr.visible = mode[1]
				Fire.show_light(gr, mode[2], mode[3])
			for k in 30:
				await RenderingServer.frame_post_draw
			var total := 0.0
			for k in 200:
				await RenderingServer.frame_post_draw
				total += RenderingServer.viewport_get_measured_render_time_gpu(rid)
			print("bench %s %s: %.3f ms GPU (1920x1080, %d real lights)" % [view[0], mode[0], total / 200.0, n_lights])
