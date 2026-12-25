extends Node3D
## Preview of the laundry family (laundry.gd), for comparing before it goes
## into a map. Builds a paved patch, the brief's lane (two 10 m house fronts
## 6 m apart with three washing lines across), the family's specimens for
## three seeds beside it, a 1.8 m pole (a person) and a 0.25 m box (a
## 5 inch quad), then saves pictures from three cameras and three frames
## 0.2 s apart, and quits.
##
##   godot --path godot --audio-driver Dummy res://maps/props/laundry_preview.tscn -- \
##       --out=/some/dir [--night] [--wind=0,5,15] [--wind-dir=60] [--seeds=1,2,3]
##
## --wind is the speed in m/s (the overview at the first; the pilot's view,
## the close look and the frames at each), --wind-dir the way it blows, degrees from +X
## towards +Z (the lanes run along X, so 0 blows along them).

const Laundry := preload("res://maps/props/laundry.gd")
const Soup := preload("res://maps/citadel_soup.gd")

var out_dir := "user://laundry_preview"
var night := false
var speeds: Array = [5.0]
var heading := 25.0
var seeds: Array = [1, 2, 3]
var view: SubViewport
var cam: Camera3D
## Where the cameras look: filled in as the scene is built.
var brief_z := 0.0
var brief_line_x := 0.0
var close_from := Vector3.ZERO
var close_at := Vector3.ZERO


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			out_dir = arg.get_slice("=", 1)
		elif arg == "--night":
			night = true
		elif arg.begins_with("--wind="):
			speeds = Array(arg.get_slice("=", 1).split(",")).map(func(s: String) -> float: return float(s))
		elif arg.begins_with("--wind-dir="):
			heading = float(arg.get_slice("=", 1))
		elif arg.begins_with("--seeds="):
			seeds = Array(arg.get_slice("=", 1).split(",")).map(func(s: String) -> int: return int(s))
	DirAccess.make_dir_recursive_absolute(out_dir)
	_sky()
	_build()
	var way := Vector3(cos(deg_to_rad(heading)), 0.0, sin(deg_to_rad(heading)))
	Laundry.set_wind(self, way * float(speeds[0]))
	view = SubViewport.new()
	view.size = Vector2i(1920, 1080)
	view.msaa_3d = Viewport.MSAA_4X
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(view)
	cam = Camera3D.new()
	cam.fov = 70.0
	cam.far = 800.0
	view.add_child(cam)
	cam.current = true
	var light := "night" if night else "day"
	# Overview: 25 m off, 30 degrees down, from the lanes' open end.
	var target := Vector3(-2.0, 3.0, 0.0)
	var down := deg_to_rad(30.0)
	var turn := deg_to_rad(16.0)
	_look(target + Vector3(-cos(down) * cos(turn), sin(down), -cos(down) * sin(turn)) * 25.0, target)
	await _settle(60)
	await _save("%s_w%d_overview" % [light, roundi(float(speeds[0]))])
	for speed in speeds:
		var tag := "%s_w%d" % [light, roundi(float(speed))]
		Laundry.set_wind(self, way * float(speed))
		# The pilot's eye: 2 m up, 6 m short of the first line of the brief's lane.
		_look(Vector3(brief_line_x - 6.0, 2.0, brief_z + 0.6), Vector3(brief_line_x + 4.0, 4.2, brief_z))
		await _settle(20)
		await _save("%s_pilot" % tag)
		# Close: a line of one of the specimens, from beside it.
		_look(close_from, close_at)
		await _settle(10)
		await _save("%s_close" % tag)
		for k in 3:
			if k > 0:
				await get_tree().create_timer(0.2).timeout
			await _save("%s_frame%d" % [tag, k])
	get_tree().quit()


func _look(from: Vector3, at: Vector3) -> void:
	cam.global_position = from
	cam.look_at(at, Vector3.UP)


func _settle(frames: int) -> void:
	for i in frames:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := view.get_texture().get_image()
	image.save_png(out_dir.path_join(name + ".png"))
	print("saved ", out_dir.path_join(name + ".png"))


## A clear afternoon, or night under a moon.
func _sky() -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	env.sky.sky_material = sky_mat
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.ssao_enabled = true
	var light := DirectionalLight3D.new()
	light.shadow_enabled = true
	light.directional_shadow_max_distance = 120.0
	if night:
		sky_mat.sky_top_color = Color(0.01, 0.015, 0.04)
		sky_mat.sky_horizon_color = Color(0.03, 0.04, 0.08)
		sky_mat.ground_horizon_color = Color(0.02, 0.025, 0.05)
		sky_mat.ground_bottom_color = Color(0.01, 0.01, 0.02)
		sky_mat.sun_angle_max = 2.0
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.10, 0.13, 0.25)
		env.ambient_light_energy = 0.5
		light.light_color = Color(0.62, 0.70, 0.95)
		light.light_energy = 0.28
		light.rotation_degrees = Vector3(-50.0, 130.0, 0.0)
		# One lantern by a door in the brief's lane.
		var lamp := OmniLight3D.new()
		lamp.light_color = Color(1.0, 0.62, 0.30)
		lamp.light_energy = 2.5
		lamp.omni_range = 9.0
		lamp.shadow_enabled = true
		lamp.name = "Lantern"
		add_child(lamp)
		lamp.set_meta("lantern", true)
	else:
		sky_mat.sky_top_color = Color(0.30, 0.48, 0.78)
		sky_mat.sky_horizon_color = Color(0.68, 0.76, 0.86)
		light.light_color = Color(1.0, 0.95, 0.86)
		light.light_energy = 1.3
		light.rotation_degrees = Vector3(-38.0, -140.0, 0.0)
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)
	add_child(light)


func _build() -> void:
	var stand := Soup.new(100000.0, 400.0, true)
	# Paving, 40 x 40 m.
	stand.box(Vector3(0.0, -0.05, 0.0), Vector3(40, 0, 0), Vector3(0, 0.1, 0), Vector3(0, 0, 40), Color(0.50, 0.45, 0.38))
	# The specimens first, to know how much room they take.
	var lanes: Array = []
	var total := 7.2
	for s in seeds:
		var lane := Laundry.specimens(s)
		lanes.append(lane)
		total += float(lane.get_meta("depth")) + 0.3
	var z := -total * 0.5
	# The brief's lane: two 10 m house fronts 6 m apart, three lines across.
	brief_z = z + 3.6
	var wall := Color(0.74, 0.70, 0.62)
	for side: float in [-1.0, 1.0]:
		stand.box(Vector3(0.0, 5.0, brief_z + side * 3.3), Vector3(22, 0, 0), Vector3(0, 10, 0), Vector3(0, 0, 0.6), wall)
	var b := Laundry.new_batch(7)
	var line_x := [-5.0, -0.5, 4.0]
	var heights := [5.0, 6.4, 5.6]
	for k in 3:
		var a := Vector3(line_x[k], heights[k], brief_z - 2.85)
		var c := Vector3(line_x[k] + 0.4, heights[k] + 0.2, brief_z + 2.85)
		Laundry.add_line(b, a, c, 1.0)
		for e in [a, c]:
			var ez: float = brief_z - 2.98 if e == a else brief_z + 2.98
			stand.box(Vector3(e.x, e.y - 0.55, ez), Vector3(0.8, 0, 0), Vector3(0, 1.2, 0), Vector3(0, 0, 0.04), Color(0.06, 0.05, 0.05))
	Laundry.commit(b, self, "BriefLane")
	brief_line_x = line_x[0]
	# The person and the quad, in the lane under the first line.
	stand.cyl(Vector3(brief_line_x - 1.5, 0.9, brief_z + 1.0), Vector3(0.12, 0, 0), Vector3(0, 1.8, 0), Vector3(0, 0, 0.12), Color(0.8, 0.2, 0.1))
	stand.box(Vector3(brief_line_x - 1.0, 2.2, brief_z - 0.5), Vector3(0.25, 0, 0), Vector3(0, 0.06, 0), Vector3(0, 0, 0.25), Color(0.1, 0.1, 0.1))
	var lamp := get_node_or_null("Lantern") as OmniLight3D
	if lamp:
		lamp.position = Vector3(brief_line_x + 2.0, 2.6, brief_z - 2.7)
		stand.box(lamp.position + Vector3(0, -0.05, 0.08), Vector3(0.2, 0, 0), Vector3(0, 0.3, 0), Vector3(0, 0, 0.2), Color(1.0, 0.7, 0.35), Soup.lamp(1.0))
	z += 7.2 + 0.3
	for k in lanes.size():
		var lane: Node3D = lanes[k]
		var depth: float = lane.get_meta("depth")
		lane.position = Vector3(0.0, 0.0, z + depth * 0.5)
		add_child(lane)
		if k == 1 or (k == 0 and lanes.size() == 1):
			var l: Array = lane.get_meta("lines")[0]
			var at := lane.position + Vector3(l[0], l[2], 0.0)
			close_at = at + Vector3(0.0, -0.6, 0.0)
			close_from = at + Vector3(-3.2, -1.2, 0.9)
		z += depth + 0.3
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.95
	stand.commit(self, "Stage", mat)
