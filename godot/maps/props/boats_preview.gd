extends SceneTree
## A preview of the boats family (maps/props/boats.gd) for comparing by eye:
## a quay at y = 0 (with a creek cut into it) and open water at y = -0.6,
## the specimens for three seeds side by side, a 10 m house front, a 1.8 m
## pole and a 5 inch quad for scale, and still pictures from fixed cameras.
##
##     godot --path godot --audio-driver Dummy -s res://maps/props/boats_preview.gd -- \
##         --out=/some/dir [--night] [--wind=2,0,8]
##
## By day it also saves the cog three times 0.2 s apart (sail and pennant
## moving), and calm and gale pictures of it. Then it quits.

const Boats := preload("res://maps/props/boats.gd")
const SEEDS := [3, 11, 27]
const SPACING := 34.0

var _vp: SubViewport
var _cam: Camera3D
var _out := "user://boats_preview"
var _night := false
var _wind := Vector3(2.0, 0.0, 6.0)


func _initialize() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
		elif a == "--night":
			_night = true
		elif a.begins_with("--wind="):
			var p := a.substr(7).split(",")
			_wind = Vector3(float(p[0]), float(p[1]), float(p[2]))
	DirAccess.make_dir_recursive_absolute(_out)
	_build()
	_run.call_deferred()


func _build() -> void:
	_vp = SubViewport.new()
	_vp.size = Vector2i(1920, 1080)
	_vp.msaa_3d = Viewport.MSAA_4X
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_vp)
	var world := Node3D.new()
	_vp.add_child(world)
	_cam = Camera3D.new()
	_cam.fov = 75.0
	_cam.far = 3000.0
	world.add_child(_cam)
	# Sky and light: a clear afternoon, or a moonlit night.
	var env := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 120.0
	if _night:
		sm.sky_top_color = Color(0.01, 0.015, 0.04)
		sm.sky_horizon_color = Color(0.03, 0.04, 0.08)
		sm.ground_horizon_color = Color(0.02, 0.025, 0.05)
		sm.ground_bottom_color = Color(0.0, 0.0, 0.01)
		sm.sun_angle_max = 2.0
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.1, 0.13, 0.25)
		env.ambient_light_energy = 0.5
		sun.light_color = Color(0.6, 0.7, 1.0)
		sun.light_energy = 0.25
		sun.rotation_degrees = Vector3(-35.0, 140.0, 0.0)
	else:
		sm.sky_top_color = Color(0.28, 0.45, 0.75)
		sm.sky_horizon_color = Color(0.68, 0.76, 0.85)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.ambient_light_energy = 0.7
		sun.light_color = Color(1.0, 0.95, 0.86)
		sun.light_energy = 1.4
		sun.rotation_degrees = Vector3(-38.0, -130.0, 0.0)
	sky.sky_material = sm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)
	world.add_child(sun)
	# The ground: water, the quay (with a creek for each seed), the house
	# fronts, the pole and the quad.
	var water := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(130.0, 110.0)
	water.mesh = plane
	water.position = Vector3(0.0, -0.6, 25.0)
	var wm := StandardMaterial3D.new()
	wm.albedo_color = Color(0.12, 0.24, 0.24)
	wm.roughness = 0.12
	wm.metallic_specular = 0.6
	water.material_override = wm
	world.add_child(water)
	var paving := StandardMaterial3D.new()
	paving.albedo_color = Color(0.46, 0.42, 0.36)
	paving.roughness = 0.9
	var plain := StandardMaterial3D.new()
	plain.albedo_color = Color(0.7, 0.68, 0.64)
	var xs: Array[float] = [-65.0]
	for i in SEEDS.size():
		var ox: float = (i - 1) * SPACING
		xs.append(ox + 12.0)
		xs.append(ox + 12.0 + Boats.CREEK_WIDE)
	xs.append(65.0)
	for k in range(0, xs.size(), 2):
		_box(world, Vector3(xs[k], -3.0, -30.0), Vector3(xs[k + 1], 0.0, 0.0), paving)
	for i in SEEDS.size():
		var ox: float = (i - 1) * SPACING
		var x0 := ox + 12.0
		_box(world, Vector3(x0, -3.0, -30.0), Vector3(x0 + Boats.CREEK_WIDE, 0.0, -Boats.CREEK_LONG), paving)
		_box(world, Vector3(ox - 6.0, 0.0, -16.0), Vector3(ox + 6.0, 10.0, -15.0), plain)
		var group := Boats.specimens(SEEDS[i])
		group.position.x = ox
		world.add_child(group)
	_box(world, Vector3(0.95, 0.0, -1.55), Vector3(1.05, 1.8, -1.45), plain)
	var quad := StandardMaterial3D.new()
	quad.albedo_color = Color(0.9, 0.2, 0.1)
	_box(world, Vector3(0.0, 0.0, -1.6), Vector3(0.25, 0.06, -1.35), quad)
	Boats.set_wind(null, _wind)
	var counts := Boats.triangle_counts()
	for k: String in counts:
		print("BOATS tris %s near solid/cloth %d/%d far %d/%d" % [k, counts[k][0], counts[k][1], counts[k][2], counts[k][3]])
	var draws := 0
	var stack: Array[Node] = [world]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MultiMeshInstance3D:
			draws += 1
		stack.append_array(n.get_children())
	print("BOATS multimesh instances (3 seeds) %d" % draws)


func _box(parent: Node3D, lo: Vector3, hi: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = hi - lo
	mi.mesh = b
	mi.material_override = mat
	mi.position = (lo + hi) * 0.5
	parent.add_child(mi)


func _shot(name: String, from: Vector3, to: Vector3, frames := 4) -> void:
	_cam.position = from
	_cam.look_at(to, Vector3.UP)
	for i in frames:
		await process_frame
	var path := "%s/%s%s.png" % [_out, name, "-night" if _night else ""]
	_vp.get_texture().get_image().save_png(path)
	print("BOATS saved ", path)


func _run() -> void:
	# Let the shaders compile.
	_cam.position = Vector3(0.0, 25.0, 47.0)
	_cam.look_at(Vector3(0.0, 0.0, 4.0), Vector3.UP)
	for i in 30:
		await process_frame
	var jx := -2.0
	await _shot("overview", Vector3(-4.0, 25.0, 47.0), Vector3(-1.0, 0.0, 4.0))
	await _shot("pilot", Vector3(jx + 8.5, 1.4, 9.5), Vector3(jx + 2.0, -0.2, 4.5))
	await _shot("cog", Vector3(-1.0, 2.0, 27.0), Vector3(-6.0, 5.5, 10.0))
	if _night:
		quit()
		return
	await _shot("close", Vector3(-0.2, 1.1, 9.3), Vector3(2.0, -0.4, 5.5))
	await _shot("wide", Vector3(0.0, 45.0, 75.0), Vector3(0.0, 0.0, 0.0))
	await _shot("rigging", Vector3(-11.5, 2.4, 6.0), Vector3(-5.5, 8.0, 10.5))
	await _shot("quay", Vector3(-4.0, 2.6, 0.5), Vector3(-8.5, 0.8, -6.0))
	await _shot("creek", Vector3(9.5, 2.2, 1.8), Vector3(13.5, -0.2, -5.0))
	await _shot("slipway", Vector3(-8.5, 2.2, 7.5), Vector3(-13.5, -0.3, 2.5))
	# The middle group is seed 11; the others either side.
	await _shot("seed3", Vector3(-SPACING - 4.0, 18.0, 34.0), Vector3(-SPACING - 1.0, 0.0, 4.0))
	await _shot("seed27", Vector3(SPACING - 4.0, 18.0, 34.0), Vector3(SPACING - 1.0, 0.0, 4.0))
	# The cog moving: three frames 0.2 s apart, then calm and a gale.
	# Seed 3's cog has its sail set.
	var from := Vector3(-SPACING + 6.0, 4.0, 24.0)
	var to := Vector3(-SPACING - 6.0, 7.5, 10.0)
	_cam.position = from
	_cam.look_at(to, Vector3.UP)
	for k in 3:
		await create_timer(0.2).timeout
		_vp.get_texture().get_image().save_png("%s/motion-%d.png" % [_out, k])
	Boats.set_wind(null, Vector3.ZERO)
	await _shot("cog-calm", from, to, 6)
	Boats.set_wind(null, Vector3(-4.0, 0.0, 14.0))
	await _shot("cog-gale", from, to, 6)
	quit()
