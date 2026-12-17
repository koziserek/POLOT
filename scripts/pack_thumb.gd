extends SceneTree
## Photographs a scenery pack for the start screen.
##
##   godot --path godot --resolution 1920x1080 -s ../scripts/pack_thumb.gd -- \
##       <folder for the pictures> res://fab_assets/<pack>/<L_level>.tscn [time] [views]
##
## Without views it takes candidates: from behind and above each spawn point
## (s1.., h1..) and from four sides high up (o0..o3), and prints each as a
## view. Copy the one that shows the pack best to
## `godot/fab_assets/<pack>/polot_thumb.jpg`, or give views of your own as
## `name:x,y,z:tx,ty,tz[:fov]` (camera position, what it looks at).
func v3(s: String) -> Vector3:
	var p := s.split_floats(",")
	return Vector3(p[0], p[1], p[2])
func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var out := args[0]
	DirAccess.make_dir_recursive_absolute(out)
	var FabMap = load("res://maps/fab_map.gd")
	var Daylight = load("res://maps/daylight.gd")
	var map: Node3D = FabMap.new()
	map.level = args[1]
	root.add_child(map)
	for i in 3:
		await process_frame
	var time := args[2] if args.size() > 2 else "default"
	Daylight.apply(map, time)
	RenderingServer.global_shader_parameter_set("cloud_shade", Daylight.cloud_shadows(map, time))
	RenderingServer.global_shader_parameter_set("cloud_tex", load("res://maps/clouds.tres"))
	root.msaa_3d = Viewport.MSAA_4X
	root.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA
	var cam := Camera3D.new()
	cam.near = 0.05
	cam.far = 12000.0
	root.add_child(cam)
	cam.make_current()
	var middle: Vector3 = map.get("_middle")
	var views := []
	for spec in args.slice(3):
		var parts := spec.split(":")
		views.append([parts[0], v3(parts[1]), v3(parts[2]), float(parts[3]) if parts.size() > 3 else 70.0])
	if views.is_empty():
		var n := 0
		for spawn in map.get_children():
			if String(spawn.name).begins_with("Spawn"):
				n += 1
				var at: Vector3 = spawn.global_position
				var back: Vector3 = spawn.global_transform.basis.z
				views.append(["s%d" % n, at + back * 4.0 + Vector3.UP * 2.2, at - back * 30.0 + Vector3.UP * 4.0, 75.0])
				views.append(["h%d" % n, at + back * 14.0 + Vector3.UP * 12.0, at - back * 20.0 + Vector3.UP * 2.0, 70.0])
		# The collider cache does not keep the middle: the spawn points' own.
		middle = Vector3.ZERO
		for spawn in map.get_children():
			if String(spawn.name).begins_with("Spawn"):
				middle += spawn.global_position / maxf(n, 1.0)
		for k in 4:
			var a := TAU * k / 4.0 + 0.5
			views.append(["o%d" % k, middle + Vector3(cos(a) * 70.0, 40.0, sin(a) * 70.0), middle + Vector3.UP * 4.0, 65.0])
		print("middle ", middle, " spawns ", n)
		for view in views:
			print("VIEW ", view[0], ":", view[1].x, ",", view[1].y, ",", view[1].z, ":", view[2].x, ",", view[2].y, ",", view[2].z, ":", view[3])
	for i in 40:
		await process_frame
	for view in views:
		cam.fov = view[3]
		cam.look_at_from_position(view[1], view[2])
		for i in 24:
			await process_frame
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		image.resize(960, 540, Image.INTERPOLATE_LANCZOS)
		image.save_jpg(out.path_join(view[0] + ".jpg"), 0.9)
	quit()
