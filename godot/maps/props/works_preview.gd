extends SceneTree
## A look at the building sites (works.gd) away from the map: three seeds'
## specimens side by side (each a wall 10 m long scaffolded on 4 lifts with
## a treadwheel crane before it, and a tower 5 m in radius scaffolded to
## 14 m), with a house front, a person-high pole and a 5 inch quad for
## scale, by day (or at night with --night), saved as pictures, then quits.
## --solids draws the boxes the drone should hit in red over everything.
##
##   godot --path godot --resolution 1920x1080 --audio-driver Dummy \
##       -s res://maps/props/works_preview.gd -- --out=/some/dir [--night] [--solids]
##
## Pictures: overview (25 m off, 30 deg down), all (the three seeds), pilot
## (2 m up, 6 m off the wall scaffold), close (the treadwheel from 4 m),
## corridor (a pilot's eye along the corridor behind the standards), tower,
## load (the crane's block), lodge, and three frames 0.2 s apart of the crane at work (move_0..2).

const Works := preload("res://maps/props/works.gd")

var _out := "."
var _night := false
var _solids := false
var _camera: Camera3D
var _world: Node3D
var _mid: Node3D


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.substr(6)
		elif arg == "--night":
			_night = true
		elif arg == "--solids":
			_solids = true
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
	sun.directional_shadow_max_distance = 120.0
	_world.add_child(sun)

	# Ground for three sites side by side (each at most 30 x 30 m).
	_box(Vector3(0.0, -0.05, 0.0), Vector3(116.0, 0.1, 40.0), Color(0.42, 0.38, 0.32))
	# The house front, 10 m high, beside the middle site's wall.
	_box(Vector3(-24.0, 5.0, -12.0), Vector3(12.0, 10.0, 1.0), Color(0.7, 0.66, 0.6))
	for i in 3:
		var group := Works.specimens(i + 1)
		group.position = Vector3(-38.0 + 38.0 * i, 0.0, 0.0)
		_world.add_child(group)
		if i == 1:
			_mid = group
			_tally(group)
		if _solids:
			_draw_solids(group)
	# A person's height and a 5 inch quad, before the middle wall scaffold.
	var wall: Vector3 = _mid.get_meta("wall")
	var person := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.04
	cyl.bottom_radius = 0.04
	cyl.height = 1.8
	person.mesh = cyl
	person.position = wall + Vector3(1.0, 0.9, 2.6)
	person.material_override = _mat(Color(0.9, 0.2, 0.8))
	_world.add_child(person)
	# The quad in a bay of the second lift, about to fly through it.
	_box(wall + Vector3(-1.0, 3.2, 2.2), Vector3(0.25, 0.05, 0.25), Color(0.1, 0.1, 0.1))
	_camera = Camera3D.new()
	_camera.fov = 70.0
	_world.add_child(_camera)
	_camera.current = true


## Print how many draw calls and triangles one site costs.
func _tally(group: Node3D) -> void:
	var draws := 0
	var pieces := 0
	var tris := 0
	for inst in group.find_children("*", "MultiMeshInstance3D", true, false):
		var mm: MultiMesh = (inst as MultiMeshInstance3D).multimesh
		var per := 0
		var mesh := mm.mesh
		for sidx in mesh.get_surface_count():
			per += mesh.surface_get_arrays(sidx)[Mesh.ARRAY_VERTEX].size() / 3 if mesh.surface_get_arrays(sidx)[Mesh.ARRAY_INDEX] == null else mesh.surface_get_arrays(sidx)[Mesh.ARRAY_INDEX].size() / 3
		draws += 1
		pieces += mm.instance_count
		tris += per * mm.instance_count
		print("  %s: %d x %d tris" % [inst.get_parent().name + "/" + inst.name, mm.instance_count, per])
	print("site: %d draw calls, %d pieces, %d triangles, %d solid boxes" % [draws, pieces, tris, (group.get_meta("solids") as Array).size()])


func _draw_solids(group: Node3D) -> void:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(1.0, 0.1, 0.1, 0.35)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var unit := BoxMesh.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = unit
	var list: Array = group.get_meta("solids")
	mm.instance_count = list.size()
	for i in list.size():
		var xf: Transform3D = list[i]["xf"]
		var size: Vector3 = list[i]["size"]
		mm.set_instance_transform(i, Transform3D(xf.basis.scaled_local(size), xf.origin))
	var inst := MultiMeshInstance3D.new()
	inst.multimesh = mm
	inst.material_override = m
	inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	group.add_child(inst)
	print("solid boxes: ", list.size())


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
	Works.set_wind(_world, Vector3(5.0, 0.0, -2.0))
	await create_timer(1.0).timeout
	var c := _mid.position
	var wall := c + (_mid.get_meta("wall") as Vector3)
	var tower := c + (_mid.get_meta("tower") as Vector3)
	var wheel := c + (_mid.get_meta("close") as Vector3)
	var down := deg_to_rad(30.0)
	_look(c + Vector3(0.0, 25.0 * sin(down) + 3.0, 25.0 * cos(down) + 2.0), c + Vector3(0.0, 3.0, 2.0))
	await _shot(tag + "overview")
	_look(Vector3(0.0, 45.0, 70.0), Vector3(0.0, 2.0, -2.0))
	await _shot(tag + "all")
	_look(wall + Vector3(4.0, 2.0, 6.0), wall + Vector3(-1.0, 3.5, 0.5))
	await _shot(tag + "pilot")
	_look(wheel + Vector3(3.0, 1.2, 2.6), wheel + Vector3(0.0, 0.0, -0.5))
	await _shot(tag + "close")
	_look(wall + Vector3(6.5, 3.3, 0.75), wall + Vector3(-6.0, 3.1, 0.6))
	await _shot(tag + "corridor")
	_look(tower + Vector3(-8.0, 6.0, 13.0), tower + Vector3(0.0, 7.0, 0.0))
	await _shot(tag + "tower")
	var load := c + (_mid.get_meta("load") as Vector3)
	_look(load + Vector3(3.0, 0.5, 3.0), load)
	await _shot(tag + "load")
	var lodge := c + (_mid.get_meta("lodge") as Vector3)
	_look(lodge + Vector3(-3.0, 3.5, -7.0), lodge)
	await _shot(tag + "lodge")
	if _night or _solids:
		quit()
		return
	# The crane at work: the wheel turning, the block going up and swaying.
	_look(wheel + Vector3(9.0, 4.0, -2.0), wheel + Vector3(0.0, 4.0, -9.0))
	for i in 3:
		await _shot(tag + "move_%d" % i)
		await create_timer(0.2).timeout
	quit()
