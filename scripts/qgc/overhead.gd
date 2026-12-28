extends SceneTree
## A map from straight above, north up, in square pieces for scripts/qgc/tiles.py:
##
##   godot --path godot -s ../scripts/qgc/overhead.gd -- <map.tscn> <out dir> <x0> <x1> <z0> <z1> <metres per pixel> [hour] [clear]
##
## x runs east and z south, in the map's own metres. Each piece is 2048 pixels
## square, `piece_<column>_<row>.png`, columns from the west and rows from the
## north. The window's own size does not matter: the pieces are drawn off screen.
## `hour` is a time of day of maps/daylight.gd ("noon"; anything else leaves
## the map's own light); `clear` takes the haze out of the air. Nothing
## casts a shadow, not the clouds either: the picture is a map.

const SIDE := 2048
const FromAbove := preload("res://tools/from_above.gd")


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() < 7:
		print("overhead.gd -- <map.tscn> <out dir> <x0> <x1> <z0> <z1> <metres per pixel> [hour]")
		quit(1)
		return
	var map: Node3D = load(a[0]).instantiate()
	root.add_child(map)
	var hour := a[7] if a.size() > 7 else "12"
	var daylight = load("res://maps/daylight.gd")
	daylight.apply(map, hour)
	var clear := a.size() > 8 and a[8] == "clear"
	RenderingServer.global_shader_parameter_set("cloud_shade", 0.0)
	RenderingServer.global_shader_parameter_set("cloud_tex", load("res://maps/clouds.tres"))
	for i in 10:
		await process_frame
	var x0 := float(a[2])
	var x1 := float(a[3])
	var z0 := float(a[4])
	var z1 := float(a[5])
	var per_pixel := float(a[6])
	var span := SIDE * per_pixel
	var view := SubViewport.new()
	view.size = Vector2i(SIDE, SIDE)
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.msaa_3d = Viewport.MSAA_4X
	root.add_child(view)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = span
	camera.near = 1.0
	camera.far = 3000.0
	view.add_child(camera)
	camera.make_current()
	# From this far up nothing would show its detail: everything is drawn
	# whatever the distance, and the stand-ins for the distance are not.
	FromAbove.show_whole(map, camera, clear)
	DirAccess.make_dir_recursive_absolute(a[1])
	var columns := int(ceil((x1 - x0) / span))
	var rows := int(ceil((z1 - z0) / span))
	print("overhead: %d x %d pieces of %d pixels, %.3f m to the pixel" % [columns, rows, SIDE, per_pixel])
	for row in rows:
		for column in columns:
			var cx := x0 + (column + 0.5) * span
			var cz := z0 + (row + 0.5) * span
			camera.look_at_from_position(Vector3(cx, 1500.0, cz), Vector3(cx, 0.0, cz), Vector3(0, 0, -1))
			# A map has no shadows, whatever the hour. (Asked each time: a
			# map sets its sun up over its first frames, shadow and all.)
			FromAbove.no_shadows(map)
			# Time for whatever streams in to settle.
			for i in 24:
				await process_frame
			await RenderingServer.frame_post_draw
			view.get_texture().get_image().save_png("%s/piece_%d_%d.png" % [a[1], column, row])
	print("overhead: done")
	quit()
