extends SceneTree
## A preview of the smoke family (smoke.gd) on its own, for comparing
## before anything goes into the map. Saves still pictures and quits.
##
##   godot --path godot --audio-driver Dummy -s res://maps/props/smoke_preview.gd -- \
##       --out=/some/dir [--night] [--wind=5] [--tag=name] [--measure]
##
## Wind blows along +X (across the picture) at the given m/s. Pictures:
## overview (25 m off, 30 deg down), pilot (2 m up, 6 m from a bonfire),
## close (2.5 m from a chimney plume, at its height), inside (in the
## plume), and three frames 0.2 s apart from the close camera.
## `--measure` also prints how long the graphics card takes with and
## without the smoke, from 5 m off a plume, and how much of the picture it
## covers.

const Smoke := preload("res://maps/props/smoke.gd")
const SIZE := Vector2i(1920, 1080)

var out := "."
var tag := ""
var night := false
var wind := 0.0
var measure := false
var view: SubViewport
var cam: Camera3D
var smoke_groups: Array[Node3D] = []
## The house front's middle chimney mouth, for the close cameras.
var stack_mouth := Vector3.ZERO


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
		elif a.begins_with("--wind="):
			wind = a.substr(7).to_float()
		elif a.begins_with("--tag="):
			tag = a.substr(6)
		elif a == "--night":
			night = true
		elif a == "--measure":
			measure = true
	if tag == "":
		tag = ("night" if night else "day") + "_w%d" % int(wind)
	DirAccess.make_dir_recursive_absolute(out)
	_build()
	_run.call_deferred()


func _build() -> void:
	var world := Node3D.new()
	root.add_child(world)
	view = SubViewport.new()
	view.size = SIZE
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.msaa_3d = Viewport.MSAA_4X
	world.add_child(view)
	cam = Camera3D.new()
	cam.fov = 75.0
	cam.far = 2000.0
	view.add_child(cam)
	# Sky and light.
	var env := Environment.new()
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	if night:
		sky_mat.sky_top_color = Color(0.01, 0.015, 0.04)
		sky_mat.sky_horizon_color = Color(0.03, 0.04, 0.08)
		sky_mat.ground_horizon_color = Color(0.02, 0.025, 0.04)
		sky_mat.ground_bottom_color = Color(0.0, 0.0, 0.0)
		sky_mat.sun_angle_max = 1.0
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	if night:
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.05, 0.07, 0.14)
		env.ambient_light_energy = 0.6
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	if night:
		sun.light_color = Color(0.6, 0.7, 1.0)
		sun.light_energy = 0.12
		sun.rotation_degrees = Vector3(-50.0, 140.0, 0.0)
	else:
		sun.light_color = Color(1.0, 0.95, 0.86)
		sun.light_energy = 1.2
		sun.rotation_degrees = Vector3(-38.0, 35.0, 0.0)
	world.add_child(sun)
	# Ground, house front, a person's pole and a 5 inch quad.
	var ground := _box(world, Vector3(0.0, -0.05, 0.0), Vector3(40.0, 0.1, 40.0), Color(0.46, 0.42, 0.37))
	ground.name = "Ground"
	_box(world, Vector3(0.0, 5.0, -13.0), Vector3(16.0, 10.0, 4.0), Color(0.5, 0.47, 0.43))
	_box(world, Vector3(3.0, 0.9, 9.0), Vector3(0.06, 1.8, 0.06), Color(0.85, 0.2, 0.15))
	_box(world, Vector3(4.0, 0.06, 9.0), Vector3(0.25, 0.06, 0.25), Color(0.1, 0.1, 0.1))
	var cells := {}
	var xs := [-5.5, 0.5, 6.0]
	var strengths := [0.2, 0.7, 1.0]
	for i in 3:
		var mouth := Vector3(xs[i], 11.4, -12.2)
		_box(world, Vector3(xs[i], 10.75, -12.2), Vector3(0.6, 1.5, 0.6), Color(0.45, 0.36, 0.31))
		Smoke.add(cells, mouth, Smoke.Kind.CHIMNEY, strengths[i], 0.8 if i == 2 else 0.1, 0.37 * i, INF)
		if i == 1:
			stack_mouth = mouth
	smoke_groups.append(Smoke.commit(world, cells, "House_smoke"))
	# The family, three seeds side by side.
	for i in 3:
		var s := Smoke.specimens(i + 1)
		s.position = Vector3(-13.0 + 13.0 * i, 0.0, 0.0)
		world.add_child(s)
		smoke_groups.append(s.get_node("Smoke"))
	Smoke.set_wind(null, Vector3(wind, 0.0, 0.0))
	if night:
		# A lantern by the middle bonfire's spot and one under the eaves.
		var lamp := OmniLight3D.new()
		lamp.light_color = Color(1.0, 0.6, 0.3)
		lamp.light_energy = 3.0
		lamp.omni_range = 9.0
		lamp.position = Vector3(-2.0, 2.5, 4.0)
		world.add_child(lamp)
		var eaves := OmniLight3D.new()
		eaves.light_color = Color(1.0, 0.65, 0.35)
		eaves.light_energy = 4.0
		eaves.omni_range = 8.0
		eaves.position = Vector3(1.0, 9.0, -10.5)
		world.add_child(eaves)


func _box(parent: Node3D, centre: Vector3, size: Vector3, colour: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = colour
	mat.roughness = 0.9
	bm.material = mat
	mi.mesh = bm
	mi.position = centre
	parent.add_child(mi)
	return mi


func _look(from: Vector3, at: Vector3) -> void:
	cam.position = from
	cam.look_at_from_position(from, at, Vector3.UP)


func _shot(name: String) -> void:
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := view.get_texture().get_image()
	img.save_png(out.path_join("%s_%s.png" % [tag, name]))


func _run() -> void:
	# Let the smoke get going (cards spread over their trip).
	for i in 30:
		await process_frame
	var target := Vector3(0.0, 4.0, -3.0)
	_look(target + Vector3(0.0, 25.0 * sin(deg_to_rad(30.0)), 25.0 * cos(deg_to_rad(30.0))), target)
	await _shot("overview")
	# The middle specimen's bonfire, from 2 m up and 6 m away.
	var fire := _bonfire(smoke_groups[2])
	_look(Vector3(fire.x - 2.0, 2.0, fire.z + 5.6), fire + Vector3(0.0, 2.2, 0.0))
	await _shot("pilot")
	var close_from := stack_mouth + Vector3(-1.0, 3.5, 2.3)
	var close_at := stack_mouth + Vector3(0.5 + wind * 0.3, 3.0, 0.0)
	_look(close_from, close_at)
	await _shot("close")
	_look(stack_mouth + Vector3(wind * 0.15, 2.0, 0.6), stack_mouth + Vector3(wind * 0.6 + 0.5, 6.0, -4.0))
	await _shot("inside")
	_look(close_from, close_at)
	for k in 3:
		await _shot("frame%d" % k)
		await create_timer(0.2).timeout
	if measure:
		await _measure()
	quit()


## The mouth of the ground fire in a smoke group (in world).
func _bonfire(group: Node3D) -> Vector3:
	for inst: MultiMeshInstance3D in group.get_children():
		var mm := inst.multimesh
		for i in mm.instance_count:
			var o := mm.get_instance_transform(i).origin
			if o.y < 0.5:
				return inst.global_transform * o
	return group.global_transform.origin


## Graphics-card time with and without smoke, 5 m from the house's middle
## plume, looking at it side-on; and the share of the picture it changes.
func _measure() -> void:
	var rid := view.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	_look(stack_mouth + Vector3(0.0, 4.0, 5.0), stack_mouth + Vector3(wind * 0.2, 4.5, 0.0))
	var times := []
	var pictures := []
	for on in [true, false]:
		for g in smoke_groups:
			g.visible = on
		for i in 20:
			await process_frame
		var sum := 0.0
		for i in 120:
			await process_frame
			sum += RenderingServer.viewport_get_measured_render_time_gpu(rid)
		times.append(sum / 120.0)
		await RenderingServer.frame_post_draw
		pictures.append(view.get_texture().get_image())
	var a: Image = pictures[0]
	var b: Image = pictures[1]
	var changed := 0
	for y in range(0, a.get_height(), 4):
		for x in range(0, a.get_width(), 4):
			var ca := a.get_pixel(x, y)
			var cb := b.get_pixel(x, y)
			if absf(ca.r - cb.r) + absf(ca.g - cb.g) + absf(ca.b - cb.b) > 0.01:
				changed += 1
	var share := float(changed) / float((a.get_width() / 4) * (a.get_height() / 4))
	a.save_png(out.path_join("%s_measure_5m.png" % tag))
	print("SMOKE MEASURE %s: gpu with %.3f ms, without %.3f ms, smoke %.3f ms at %dx%d; picture changed %.1f %%"
			% [tag, times[0], times[1], times[0] - times[1], SIZE.x, SIZE.y, share * 100.0])
