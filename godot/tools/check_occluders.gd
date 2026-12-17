extends SceneTree
## Checks a map's occluders (maps/occluders.gd): the camera is carried along
## the benchmark's paths (tools/bench.gd) and at every stop the picture is
## drawn with occlusion culling off, on, and off again. Anything an
## occluder wrongly hides shows as a difference between off and on beyond
## the one between the two offs (leaves in the wind, water, clouds). Prints,
## per stop, how many more pixels differ, and saves both pictures and a
## difference picture where many do.
##
##     godot --path godot --resolution 1920x1080 -s tools/check_occluders.gd -- \
##         --map=res://maps/citadel_v2.tscn [--path=street,walls] [--every=10] \
##         [--from=0 --to=1] [--out=/some/dir] [--frames=6]
##
## `--every` is the spacing of the stops along a path (m); `--from` and
## `--to` the part of the path to check (0..1). Spins stop every 10 degrees.
## Needs `rendering/occlusion_culling/use_occlusion_culling` on.

const Bench := preload("res://tools/bench.gd")

## A pixel differs when a colour channel changes by more than this.
const THRESHOLD := 0.12
## A stop is reported (and its pictures saved) with more differing pixels
## than this fraction of the picture.
const REPORT := 0.0005

var _args := {}


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--") and "=" in a:
			_args[a.substr(2, a.find("=") - 2)] = a.substr(a.find("=") + 1)
	_run.call_deferred()


func _run() -> void:
	var map_path: String = _args.get("map", "res://maps/citadel_v2.tscn")
	var out_dir: String = _args.get("out", OS.get_user_data_dir() + "/occluder_check")
	DirAccess.make_dir_recursive_absolute(out_dir)
	var map: Node3D = (load(map_path) as PackedScene).instantiate()
	root.add_child(map)
	# This tool switches the culling itself (maps/occluder_switch.gd would
	# switch it off out on the fields and high up).
	var switch := map.get_node_or_null("Occluders")
	if switch:
		switch.set_process(false)
	var camera := Camera3D.new()
	camera.fov = 95.0
	camera.near = 0.02
	camera.far = map.get_meta("view_distance", 8000.0)
	root.add_child(camera)
	camera.make_current()
	var vp := root.get_viewport()
	var key := "citadel" if map_path.get_file().begins_with("citadel") else map_path.get_file().get_basename()
	var paths: Dictionary = Bench._paths(key)
	var chosen: Array = String(_args.get("path", "all")).split(",")
	var every := float(_args.get("every", "10"))
	var frames := int(_args.get("frames", "6"))
	var from := float(_args.get("from", "0"))
	var to := float(_args.get("to", "1"))
	for i in 30:
		await process_frame
	var worst := 0.0
	var reported := 0
	var stops := 0
	var objects_off := 0
	var objects_on := 0
	for name: String in paths:
		if not ("all" in chosen or name in chosen):
			continue
		var poses := _poses(paths[name], every, from, to)
		for k in poses.size():
			camera.global_transform = poses[k]
			vp.use_occlusion_culling = false
			for i in frames:
				await process_frame
			var off := vp.get_texture().get_image()
			var drawn_off := vp.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_OBJECTS_IN_FRAME)
			vp.use_occlusion_culling = true
			for i in frames:
				await process_frame
			var on := vp.get_texture().get_image()
			var drawn_on := vp.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_OBJECTS_IN_FRAME)
			objects_off += drawn_off
			objects_on += drawn_on
			# And off once more: what changes by itself (wind in the leaves,
			# water, clouds) is the noise to compare with.
			vp.use_occlusion_culling = false
			for i in frames:
				await process_frame
			var again := vp.get_texture().get_image()
			var noise: float = _diff(again, off.duplicate())[0]
			var diff := _diff(off, on)
			var fraction: float = maxf(float(diff[0]) - noise, 0.0)
			worst = maxf(worst, fraction)
			stops += 1
			var tag := "%s-%03d" % [name, k]
			if fraction > REPORT:
				reported += 1
				off.save_jpg("%s/%s-off.jpg" % [out_dir, tag], 0.85)
				on.save_jpg("%s/%s-on.jpg" % [out_dir, tag], 0.85)
				(diff[1] as Image).save_png("%s/%s-diff.png" % [out_dir, tag])
			print("CHECK %s %.4f%% differ beyond the noise (%.4f%%), objects %d -> %d, at %s" % [tag, fraction * 100.0, noise * 100.0, drawn_off, drawn_on, poses[k].origin.snapped(Vector3.ONE * 0.1)])
	print("CHECK done: %d stops, %d over %.3f%%, worst %.4f%%, objects drawn %d -> %d, pictures in %s" % [stops, reported, REPORT * 100.0, worst * 100.0, objects_off / maxi(stops, 1), objects_on / maxi(stops, 1), out_dir])
	quit()


## Camera poses along a path: every `every` m of a fly path (looking along
## it, `look_down` below the horizon), every 10 degrees of a spin.
func _poses(path: Dictionary, every: float, from: float, to: float) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var down := deg_to_rad(float(path.get("look_down", 0.0)))
	if path["mode"] == "spin":
		var steps := 36
		for i in range(int(from * steps), int(to * steps)):
			var yaw := deg_to_rad(float(path.get("from_yaw", 0.0)) + i * 10.0)
			var basis := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -down)
			out.append(Transform3D(basis, path["at"]))
		return out
	var points: Array = path["points"]
	var length := 0.0
	for i in points.size() - 1:
		length += (points[i + 1] - points[i]).length()
	var s := from * length
	while s <= to * length:
		var walked := 0.0
		for i in points.size() - 1:
			var a: Vector3 = points[i]
			var b: Vector3 = points[i + 1]
			var seg := (b - a).length()
			if walked + seg >= s:
				var p := a.lerp(b, (s - walked) / seg)
				var dir := (b - a)
				dir.y = 0.0
				var yaw := atan2(-dir.x, -dir.z)
				var basis := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -down)
				out.append(Transform3D(basis, p))
				break
			walked += seg
		s += every
	return out


## The fraction of pixels that differ, and a picture of where (red).
func _diff(a: Image, b: Image) -> Array:
	a.convert(Image.FORMAT_RGB8)
	b.convert(Image.FORMAT_RGB8)
	var w := a.get_width()
	var h := a.get_height()
	var da := a.get_data()
	var db := b.get_data()
	var count := 0
	var marks := PackedByteArray()
	marks.resize(da.size())
	var t := int(THRESHOLD * 255.0)
	for i in range(0, da.size(), 3):
		var d := maxi(absi(da[i] - db[i]), maxi(absi(da[i + 1] - db[i + 1]), absi(da[i + 2] - db[i + 2])))
		var grey := (da[i] + da[i + 1] + da[i + 2]) / 12
		marks[i] = 255 if d > t else grey
		marks[i + 1] = 0 if d > t else grey
		marks[i + 2] = 0 if d > t else grey
		if d > t:
			count += 1
	var img := Image.create_from_data(w, h, false, Image.FORMAT_RGB8, marks)
	return [float(count) / (w * h), img]
