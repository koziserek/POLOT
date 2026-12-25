extends SceneTree
## A preview of the birds family (birds.gd) on its own, for comparing before
## anything goes into the map. Saves still pictures and quits.
##
##   godot --path godot --audio-driver Dummy -s res://maps/props/birds_preview.gd -- \
##       --out=/some/dir [--night] [--time=12.0]
##
## The birds' clock is set for every picture, so the same --time gives the
## same pictures. Pictures: overview (25 m up, 30 deg down), pilot (2 m up,
## 6 m from a row of held birds, the house front behind), close (2 m from
## the held birds: pigeon, crow, gull, swift), sky (looking up at the
## flocks), wall (birds against the lit house front), perch (the beam's row
## going up, three pictures 9 s apart), and three frames 0.04 s apart from
## the pilot's place. The paving is 100 x 40 m, so that all three seeds
## (each about 30 m across) stand on it.

const Birds := preload("res://maps/props/birds.gd")
const SIZE := Vector2i(1920, 1080)

var out := "."
var night := false
var time0 := 12.0
var view: SubViewport
var cam: Camera3D
var held: Vector3


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
		elif a.begins_with("--time="):
			time0 = a.substr(7).to_float()
		elif a == "--night":
			night = true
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
	var env := Environment.new()
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	if night:
		sky_mat.sky_top_color = Color(0.01, 0.015, 0.04)
		sky_mat.sky_horizon_color = Color(0.03, 0.04, 0.08)
		sky_mat.ground_horizon_color = Color(0.02, 0.025, 0.04)
		sky_mat.ground_bottom_color = Color(0.0, 0.0, 0.0)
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
		# Afternoon sun from behind the cameras' left, on the house front.
		sun.light_color = Color(1.0, 0.95, 0.86)
		sun.light_energy = 1.2
		sun.rotation_degrees = Vector3(-38.0, 35.0, 0.0)
	world.add_child(sun)
	_box(world, Vector3(0.0, -0.05, 0.0), Vector3(100.0, 0.1, 40.0), Color(0.46, 0.42, 0.37))
	_box(world, Vector3(0.0, 5.0, -19.0), Vector3(16.0, 10.0, 2.0), Color(0.62, 0.6, 0.56))
	_box(world, Vector3(-2.0, 0.9, 7.0), Vector3(0.06, 1.8, 0.06), Color(0.85, 0.2, 0.15))
	_box(world, Vector3(-1.4, 0.03, 7.0), Vector3(0.25, 0.06, 0.25), Color(0.1, 0.1, 0.1))
	# The family, three seeds side by side (30 m apart; each fills ~30 m).
	for i in 3:
		var s := Birds.specimens(i + 1)
		s.position = Vector3(-32.0 + 32.0 * i, 0.0, 0.0)
		world.add_child(s)
	# One bird of each species held in place at head height, for the shape.
	held = Vector3(0.0, 2.2, 7.0)
	var fl := Birds.Flocks.new(5)
	for i in 4:
		fl.hold(held + Vector3(-1.2 + 0.85 * i, 0.0, 0.0), Vector3(1.0, 0.0, 0.35), i)
	fl.commit(world, "Held")
	if night:
		var lamp := OmniLight3D.new()
		lamp.light_color = Color(1.0, 0.6, 0.3)
		lamp.light_energy = 3.0
		lamp.omni_range = 9.0
		lamp.position = Vector3(-1.0, 3.5, 9.0)
		world.add_child(lamp)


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


func _shot(name: String, from: Vector3, at: Vector3, t: float, fov := 75.0) -> void:
	cam.fov = fov
	cam.look_at_from_position(from, at, Vector3.UP)
	Birds.material().set_shader_parameter("clock", t)
	for i in 3:
		await RenderingServer.frame_post_draw
	var img := view.get_texture().get_image()
	var tag := "night" if night else "day"
	img.save_png("%s/birds_%s_%s.png" % [out, tag, name])


func _run() -> void:
	for i in 4:
		await process_frame
	await _shot("overview", Vector3(0.0, 25.0, 43.0), Vector3(0.0, 0.0, 0.0), time0, 60.0)
	var pilot := Vector3(1.0, 2.0, 13.0)
	var pilot_at := Vector3(0.0, 6.0, -12.0)
	await _shot("pilot", pilot, pilot_at, time0)
	await _shot("close", held + Vector3(1.0, 0.6, 2.0), held + Vector3(0.1, 0.0, 0.0), time0, 50.0)
	await _shot("sky", Vector3(4.0, 2.0, 18.0), Vector3(0.0, 16.0, 0.0), time0 + 3.0)
	await _shot("wall", Vector3(2.0, 4.0, 14.0), Vector3(0.0, 6.0, -19.0), time0 + 5.0, 60.0)
	# The middle seed's perch beam, its row seen from 9 m.
	var beam: Node3D = root.find_children("Perch_beam", "", true, false)[1]
	var bx := beam.global_transform
	var bat := bx.origin + Vector3.UP * 3.3
	for k in 3:
		await _shot("perch%d" % k, bat + bx.basis.z * 9.0 + bx.basis.x * 3.0 + Vector3.UP * 0.5, bat + bx.basis.z * 2.0, time0 + 9.0 * k, 65.0)
	for k in 3:
		await _shot("frame%d" % k, pilot, pilot_at, time0 + 0.04 * k)
	quit()
