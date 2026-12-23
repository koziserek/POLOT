extends Node
## The frame-rate benchmark inside the game itself, for a build handed out
## (which cannot run `tools/bench.gd`: Godot's export templates take no
## script on the command line). The same flight: main.tscn on a map, the
## camera carried along bench.gd's paths by bench.gd's own Pilot.
##
##     POLOT --fullscreen -- --bench --map=res://maps/valley.tscn \
##         [--path=course] [--minutes=4] [--quality=air] [--aa=fsr2-0.67] \
##         [--label=text] [--out=/some/file.json]
##
## Unlike bench.gd it flies the path again and again until `--minutes` are
## up (one pass if not given), and reports every pass: a machine that slows
## down as it heats up shows in the passes. On a Mac each pass also notes
## what `pmset -g therm` says (the processor's speed limit, 100 when not
## throttled). Written to `--out`, or user://bench-<label>.json, and printed.

const Bench := preload("res://tools/bench.gd")
const Quality := preload("res://quality.gd")

var _args := {}


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--") and "=" in arg:
			_args[arg.substr(2, arg.find("=") - 2)] = arg.substr(arg.find("=") + 1)
	_run()


func _run() -> void:
	await get_tree().process_frame
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	preload("res://settings.gd").from_menu = false
	var root := get_tree().root
	var main: Node3D = load("res://main.tscn").instantiate()
	main.set("scripted", true)
	root.add_child(main)
	# The level's frame cap would hide what the machine can do.
	Engine.max_fps = int(_args.get("max-fps", "0"))
	var map: Node = main.get_child(0)
	(main.get("osd") as Control).set("mode", int(_args.get("hud", "3")))
	main.call("_show_flight", true)
	var vp := root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)

	var file := map.scene_file_path.get_file().get_basename()
	var paths: Dictionary = Bench._paths("citadel" if file.begins_with("citadel") else file)
	var names: PackedStringArray = _args.get("path", "all").split(",", false)
	var pilot := Bench.Pilot.new()
	pilot.drone = main.get("drone")
	pilot.camera = main.get("camera")
	var vps: Array[RID] = [vp]
	pilot.vps = vps
	pilot.process_priority = 1000
	pilot.clock = Bench.Clock.new()
	pilot.clock.process_priority = -1000000
	main.add_child(pilot.clock)
	main.add_child(pilot)
	var label: String = _args.get("label", Quality.level)
	var results := {"meta": {
		"map": map.scene_file_path, "label": label, "quality": Quality.level, "aa": _args.get("aa", ""),
		"window": "%dx%d" % [root.size.x, root.size.y], "screen_scale": DisplayServer.screen_get_scale(),
		"render_scale": root.scaling_3d_scale, "scaling_mode": root.scaling_3d_mode,
		"gpu": RenderingServer.get_video_adapter_name(), "driver": RenderingServer.get_current_rendering_driver_name(),
		"cpu": OS.get_processor_name(), "cores": OS.get_processor_count(), "os": OS.get_name() + " " + OS.get_version(),
		"arch": Engine.get_architecture_name(), "godot": Engine.get_version_info()["string"],
		"date": Time.get_datetime_string_from_system()}, "passes": []}
	print("BENCH ", JSON.stringify(results["meta"]))
	if _args.has("shots"):
		# Pictures in place of numbers: `--shots=DIR [--at=0.1,0.5]`, the camera
		# held still at those fractions of the way along each path, the
		# flight display and the readouts off.
		for layer: CanvasLayer in main.find_children("*", "CanvasLayer", true, false):
			layer.visible = false
		for name: String in paths:
			if not ("all" in names or name in names):
				continue
			pilot.begin(paths[name], false, 3.0)
			await pilot.done
			for at: String in _args.get("at", "0.1,0.45,0.8").split(","):
				pilot.begin(paths[name], false, 0.0, float(at))
				for i in 60:
					await get_tree().process_frame
				await RenderingServer.frame_post_draw
				root.get_texture().get_image().save_png("%s/%s-%s-%s-%s.png" % [_args["shots"], file, name, at, label])
				pilot.stop()
		OS.kill(OS.get_process_id())
	var started := Time.get_ticks_msec()
	var until := started + int(float(_args.get("minutes", "0")) * 60000.0)
	var first := true
	while first or Time.get_ticks_msec() < until:
		for name: String in paths:
			if not ("all" in names or name in names):
				continue
			if first:
				# Once along faster, unmeasured: shaders, ground cover, caches.
				pilot.begin(paths[name], false, 3.0)
				await pilot.done
			pilot.begin(paths[name], true)
			await pilot.done
			var s := pilot.summary()
			var row := {"path": name, "at_s": (Time.get_ticks_msec() - started) / 1000.0, "therm": _therm()}
			for key in ["frames", "fps_avg", "fps_1pct_low", "fps_01pct_low", "worst_ms", "frame_ms_p50", "frame_ms_p99", "scripts_ms_avg",
					"render_cpu_ms_avg", "gpu_ms_avg", "draw_calls", "shadow_draw_calls", "primitives", "shadow_primitives"]:
				row[key] = s.get(key, 0)
			results["passes"].append(row)
			print("BENCH %-8s at %5.0f s  avg %6.1f fps  1%% %6.1f  worst %6.1f ms | cpu %5.2f  gpu %5.2f ms | draws %d+%d  prims %.1fM+%.1fM | %s" % [
				name, row["at_s"], row["fps_avg"], row["fps_1pct_low"], row["worst_ms"], row["render_cpu_ms_avg"], row["gpu_ms_avg"],
				row["draw_calls"], row["shadow_draw_calls"], row["primitives"] / 1e6, row["shadow_primitives"] / 1e6, row["therm"]])
		first = false
	var out: String = _args.get("out", "user://bench-%s-%s.json" % [file, label])
	var store := FileAccess.open(out, FileAccess.WRITE)
	if store:
		store.store_string(JSON.stringify(results, "  "))
		store.close()
	print("BENCH wrote ", ProjectSettings.globalize_path(out))
	# (As bench.gd ends: Godot has hung on the way out with a big map loaded.)
	OS.kill(OS.get_process_id())


## A Mac's own word on whether it is holding its processor back for heat.
func _therm() -> String:
	if OS.get_name() != "macOS":
		return ""
	var out := []
	OS.execute("pmset", ["-g", "therm"], out)
	var said := ""
	for line: String in String(out[0] if out.size() > 0 else "").split("\n"):
		if "=" in line:
			said += line.strip_edges().replace(" ", "") + " "
	return said.strip_edges()
