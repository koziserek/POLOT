extends SceneTree
## The pictures the minimap lays under a map that has no tiles
## (minimap_ground.gd, `PICTURES`): each map once from straight above,
## north up, at noon, 2048 pixels square, as `maps/minimap/<map>.jpg`.
##
##   godot --path godot -s tools/minimap_pictures.gd            every picture
##   godot --path godot -s tools/minimap_pictures.gd -- valley  that one
##
## Needs a window (it draws). Run it again when a map's ground changes; the
## part of the map a picture shows is in `PICTURES`, which the minimap reads
## too. The haze is taken out of the air. The camera is the one
## scripts/qgc/overhead.gd draws the citadel's
## tiles with: everything at its full detail whatever the distance, the
## stand-ins for the distance hidden.

const Ground := preload("res://minimap_ground.gd")
const Daylight := preload("res://maps/daylight.gd")
const SIDE := 2048
## The scene a picture is drawn from, where it is not the one of its name:
## the citadel's from the form of it that needs none of the bought kits.
const SCENES := {"citadel": "citadel_simple"}
const QUALITY := 0.82


func _everything(node: Node, out: Array) -> void:
	out.append(node)
	for child in node.get_children():
		_everything(child, out)


func _initialize() -> void:
	var only := OS.get_cmdline_user_args()
	var done := {}
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(Ground.PICTURES_DIR))
	for entry: Array in Ground.PICTURES.values():
		var file: String = entry[0]
		if done.has(file) or (not only.is_empty() and not file in only):
			continue
		done[file] = true
		await _draw_one(file, entry[1])
	print("minimap pictures: done")
	quit()


func _draw_one(file: String, part: Rect2) -> void:
	var map: Node3D = load("res://maps/%s.tscn" % SCENES.get(file, file)).instantiate()
	root.add_child(map)
	Daylight.apply(map, "noon")
	RenderingServer.global_shader_parameter_set("cloud_shade", 0.0)
	RenderingServer.global_shader_parameter_set("cloud_tex", load("res://maps/clouds.tres"))
	for i in 30:
		await process_frame
	var all: Array = []
	_everything(map, all)
	for node in all:
		# From two kilometres up the haze would be most of the picture.
		if node is WorldEnvironment and node.environment != null:
			node.environment.fog_enabled = false
			node.environment.volumetric_fog_enabled = false
		if node is GeometryInstance3D:
			if node.visibility_range_begin > 0.0:
				node.visible = false
			node.visibility_range_end = 0.0
			node.visibility_range_begin = 0.0
			node.lod_bias = 8.0
	var view := SubViewport.new()
	view.size = Vector2i(SIDE, SIDE)
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.msaa_3d = Viewport.MSAA_4X
	root.add_child(view)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = maxf(part.size.x, part.size.y)
	camera.near = 1.0
	camera.far = 4000.0
	view.add_child(camera)
	camera.make_current()
	var middle := part.get_center()
	camera.look_at_from_position(Vector3(middle.x, 2000.0, middle.y), Vector3(middle.x, 0.0, middle.y), Vector3(0, 0, -1))
	# Time for the shadows and whatever streams in to settle.
	for i in 90:
		await process_frame
	await RenderingServer.frame_post_draw
	var picture := view.get_texture().get_image()
	picture.convert(Image.FORMAT_RGB8)
	var path := ProjectSettings.globalize_path(Ground.PICTURES_DIR + file + ".jpg")
	var saved := picture.save_jpg(path, QUALITY)
	print("minimap picture %s: %s, %d bytes, %.2f m to the pixel" % [path, error_string(saved),
			FileAccess.get_file_as_bytes(path).size(), camera.size / SIDE])
	view.queue_free()
	map.queue_free()
	for i in 10:
		await process_frame
