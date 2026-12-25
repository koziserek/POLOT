extends SceneTree
## The frame-rate benchmark: the game as it is flown (main.tscn with its
## map, the default racer, its on-board camera and the flight display), the
## camera carried along fixed paths at flying speeds, every frame measured.
## Run it with `scripts/bench.sh` (see docs/testing.md, "Benchmark"), or directly:
##
##     godot --path godot --resolution 3840x2160 -s tools/bench.gd -- \
##         --map=res://maps/citadel_v2.tscn [--path=street,walls] \
##         [--render-scale=0.77] [--scaler=fsr2] [--toggle=sun_shadows,grass] \
##         [--hud=3] [--out=/some/file.json] [--label=text]
##
## `--split=near` or `--split=apart` draws two views side by side, each half
## the screen, as two players would have: the second camera 15 m behind the
## first, or flying the path from its other end. CPU and GPU times and draw
## calls are then the two views' together. (The map's trees, grass and
## lanterns still follow the first camera only, and there is one flight
## display.) `--split-fov=wide` gives each half the whole screen's
## horizontal field of view instead of its vertical one. `--fisheye=0` or
## `--fisheye=1` flies with the fisheye lens, occlusion culling off or on
## in its view.
##
## How the camera is moved: the drone itself is pinned. Every frame, after
## the drone has taken its pose from the sim and after main.gd has updated
## its displays, the drone node is put where the path says, so the picture
## comes from the game's own on-board camera (its tilt, field of view, near
## and far) with the craft's own model in front of it, and the flight
## display is drawn as in play. The sim keeps running on its own thread (the
## craft stands disarmed at the spawn in it) unless `--toggle=sim` pauses it.
##
## Each path is flown twice: once to warm up (shaders compiled, ground
## cover grown, caches filled), then once measured. Motion follows the
## clock, so a slow frame moves the camera further, as in play.
##
## Reported per path (and written as JSON to `--out`): average fps, 1 % and
## 0.1 % lows (the average frame time of the slowest 1 % / 0.1 % of frames,
## as fps), the worst frame, the main thread's process time (scripts and
## nodes, `Performance.TIME_PROCESS`), the CPU time spent recording the
## frame for the GPU (culling and draw lists: RenderingServer's frame setup
## plus the viewport's measured CPU time), the GPU time of the viewport
## (measured with timestamps), and draw calls, primitives and objects per
## frame, for the camera's pass and the shadow passes apart.

const MAIN := "res://main.tscn"

## Paths by map. Positions in metres in the map's frame. A "fly" path is a
## smooth curve through `points` at `speed` m/s, the camera looking along it
## and `look_down` degrees below the horizon; a "spin" turns the camera once
## round at `at` in `seconds`, `look_down` degrees below.
static func _paths(key: String) -> Dictionary:
	match key:
		"citadel":
			# Citadel, generated or v2: the same plan (maps/citadel/design).
			# Main streets: tier 1 at 429.5 m from the centre, tier 2 at
			# 364.5 m, tier 3 at 301.5 m (found by probing the colliders for
			# the 10 m street between rows A and B). South from the gate.
			var street: Array = []
			for b in range(15, -31, -5):
				street.append(_polar(429.5, b, 4.0))
			# Over tier 2's cliff and wall, as a pilot would hop it.
			street.append_array([_polar(421.0, -35.0, 18.0), _polar(402.0, -39.0, 56.0), _polar(378.0, -43.0, 52.0), _polar(364.5, -48.0, 39.6)])
			for b in range(-53, -96, -5):
				street.append(_polar(364.5, b, 39.6))
			# And over tier 3's.
			street.append_array([_polar(352.0, -100.0, 62.0), _polar(337.0, -104.0, 92.0), _polar(316.0, -108.0, 88.0), _polar(301.5, -114.0, 75.1)])
			for b in range(-118, -161, -5):
				street.append(_polar(301.5, b, 75.1))
			# In from the field over the barbican and the main gate, up over
			# the outer wall and along it above its towers, in over tier 1.
			var walls: Array = [Vector3(760.0, 50.0, 60.0), Vector3(620.0, 42.0, 15.0), Vector3(530.0, 38.0, 0.0), Vector3(485.0, 42.0, -2.0), _polar(470.0, 4.0, 56.0)]
			for i in 10:
				walls.append(_polar(470.0, 10.0 + 7.5 * i, 58.0 + 4.0 * (i % 2)))
			walls.append_array([_polar(455.0, 84.0, 60.0), _polar(435.0, 88.0, 52.0), _polar(415.0, 92.0, 46.0)])
			return {
				"street": {"mode": "fly", "speed": 20.0, "look_down": 4.0, "points": street},
				"walls": {"mode": "fly", "speed": 25.0, "look_down": 14.0, "points": walls},
				"fields": {"mode": "fly", "speed": 25.0, "look_down": 6.0, "points": FIELDS},
				# From the top of the keel, once round, a little down.
				"keel360": {"mode": "spin", "at": Vector3(352.0, 240.0, 0.0), "seconds": 16.0, "look_down": 20.0, "from_yaw": 180.0},
			}
		"valley":
			return {"course": {"mode": "fly", "speed": 16.0, "look_down": 3.0, "points": VALLEY}}
		"islands":
			return {"coast": {"mode": "fly", "speed": 22.0, "look_down": 8.0, "points": ISLANDS}}
	return {}


## A point by distance from the centre, bearing (degrees from east, positive
## to the north, as the citadel's plan gives them) and height.
static func _polar(radius: float, bearing_deg: float, height: float) -> Vector3:
	var b := deg_to_rad(bearing_deg)
	return Vector3(radius * cos(b), height, -radius * sin(b))


## Fields and orchards east of the citadel, about 10 m over the ground.
const FIELDS := [Vector3(720.0, 12.0, 250.0), Vector3(750.0, 11.0, 300.0), Vector3(900.0, 19.0, 600.0),
		Vector3(1100.0, 20.0, 800.0), Vector3(1300.0, 24.0, 700.0), Vector3(1250.0, 13.0, 1000.0)]
## The valley's course, 2 m over the ground through its gates (higher at
## the high gates).
const VALLEY := [Vector3(0.0, 2.0, 10.0), Vector3(0.0, 2.0, -14.0), Vector3(-4.0, 2.0, -52.0), Vector3(-34.0, 2.0, -88.0),
		Vector3(-26.0, 5.0, -132.0), Vector3(22.0, 2.5, -158.0), Vector3(72.0, 2.0, -150.0), Vector3(112.0, 2.0, -176.0),
		Vector3(160.0, 2.0, -204.0), Vector3(214.0, 5.0, -196.0), Vector3(236.0, 2.0, -148.0), Vector3(204.0, 2.0, -98.0),
		Vector3(176.0, 2.0, -52.0), Vector3(140.0, 2.0, -8.0), Vector3(104.0, 3.0, 34.0), Vector3(62.0, 2.0, 58.0),
		Vector3(18.0, 2.0, 74.0), Vector3(-22.0, 2.0, 52.0), Vector3(-10.0, 2.0, 20.0)]
## Islands: from the beach past the pier, out to the sand cay and back
## over the south hill, 8 to 15 m over land and sea.
const ISLANDS := [Vector3(-12.0, 8.0, 30.0), Vector3(-84.0, 10.0, 100.0), Vector3(-150.0, 10.0, 200.0), Vector3(-200.0, 10.0, 300.0),
		Vector3(-270.0, 10.0, 420.0), Vector3(-330.0, 14.0, 520.0), Vector3(-250.0, 12.0, 520.0), Vector3(-100.0, 10.0, 450.0),
		Vector3(0.0, 20.0, 380.0), Vector3(75.0, 48.0, 300.0), Vector3(100.0, 25.0, 200.0)]

## What `--toggle=` can switch off, one at a time or several. Those marked
## by node path patterns (relative to the map's root, `*` and `?` as in
## String.match) are hidden with their whole subtree; the patterns differ
## per map, see `_targets`.
const TOGGLES := {
	"sun_shadows": "the sun's shadows",
	"lights": "all omni and spot lights",
	"light_shadows": "the shadows of omni and spot lights",
	"kits": "the bought (Fab) kit layers",
	"houses": "houses and buildings (generated and kit)",
	"clutter": "street props, details, awnings, dirt, gardens",
	"trees": "trees and bushes",
	"grass": "the grass and flowers round the camera",
	"water": "water surfaces",
	"ssao": "ambient occlusion",
	"ssil": "screen-space indirect light",
	"ssr": "screen-space reflections",
	"glow": "glow",
	"fog": "depth fog",
	"vfog": "volumetric fog",
	"sdfgi": "SDFGI",
	"clouds": "cloud shadows",
	"msaa": "MSAA (2x in play)",
	"smaa": "SMAA",
	"hud": "the flight display and readouts",
	"sim": "the sim (paused)",
	"lod_off": "mesh LOD (every mesh at full detail)",
	"map_scripts": "the map's own _process (ground cover streaming, shader parameters)",
	"clutter_shadows": "the shadows of the clutter (it stays drawn)",
}

var _args := {}
var _main: Node3D
var _map: Node
var _drone: Node3D
var _camera: Camera3D
var _vp: RID
var _results := {}


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--") and "=" in arg:
			_args[arg.substr(2, arg.find("=") - 2)] = arg.substr(arg.find("=") + 1)
		elif arg.begins_with("--"):
			_args[arg.substr(2)] = ""
	_run()


func _run() -> void:
	await process_frame
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var Settings = load("res://settings.gd")
	Settings.from_menu = false
	var started := Time.get_ticks_msec()
	_main = load(MAIN).instantiate()
	_main.set("scripted", true)
	root.add_child(_main)
	# (A quality level may have capped the frame rate, quality.gd.)
	Engine.max_fps = 0
	_drone = _main.get("drone")
	_camera = _main.get("camera")
	_map = _find_map()
	print("BENCH loaded %s in %.1f s" % [_map.scene_file_path if _map.scene_file_path != "" else _map.name, (Time.get_ticks_msec() - started) / 1000.0])
	# The flight display the pilot flies with: glass cockpit unless told.
	var osd: Control = _main.get("osd")
	osd.mode = int(_args.get("hud", "3"))
	_main.call("_show_flight", true)

	_vp = root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_vp, true)
	var scale := float(_args.get("render-scale", "1.0"))
	if scale < 0.999:
		root.scaling_3d_scale = scale
		root.scaling_3d_mode = {"fsr2": Viewport.SCALING_3D_MODE_FSR2, "fsr": Viewport.SCALING_3D_MODE_FSR,
				"bilinear": Viewport.SCALING_3D_MODE_BILINEAR}.get(_args.get("scaler", "fsr2"), Viewport.SCALING_3D_MODE_FSR2)
	var toggles: PackedStringArray = _args.get("toggle", "").split(",", false)
	for name in toggles:
		_switch_off(name)
	_vps = [_vp]
	if _args.has("fisheye"):
		_lens()
	if _args.has("split"):
		_split()

	if _args.has("inventory"):
		_inventory()
		await _finish()
		return

	var key := _map_key()
	var paths: Dictionary = _paths(key)
	if paths.is_empty():
		push_error("BENCH no paths for map '%s'" % key)
		await _finish()
		return
	var chosen: PackedStringArray = _args.get("path", "all").split(",", false)
	var meta := {
		"map": _map.scene_file_path,
		"label": _args.get("label", ""),
		"resolution": "%dx%d" % [root.size.x, root.size.y],
		"render_scale": scale,
		"scaler": _args.get("scaler", "fsr2") if scale < 0.999 else "none",
		"toggles": toggles,
		"split": _args.get("split", ""),
		"split_fov": _args.get("split-fov", ""),
		"fisheye": _args.get("fisheye", ""),
		"msaa_3d": root.msaa_3d,
		"godot": Engine.get_version_info()["string"],
		"gpu": RenderingServer.get_video_adapter_name(),
		"thread_model": ProjectSettings.get_setting("rendering/driver/threads/thread_model"),
		"vsync_mode": DisplayServer.window_get_vsync_mode(),
		"swapchain_images": ProjectSettings.get_setting("rendering/rendering_device/vsync/swapchain_image_count"),
		"frame_queue": ProjectSettings.get_setting("rendering/rendering_device/vsync/frame_queue_size"),
		"debug_build": OS.is_debug_build(),
		"date": Time.get_datetime_string_from_system(),
	}
	_results = {"meta": meta, "paths": {}}
	var pilot := Pilot.new()
	pilot.drone = _drone
	pilot.camera = _camera
	pilot.vps = _vps
	pilot.views = _views
	pilot.apart = _args.get("split", "") == "apart"
	pilot.occluders = _map.find_child("Occluders", true, false)
	pilot.cull = _args.get("fisheye", "1") != "0"
	pilot.process_priority = 1000
	pilot.clock = Clock.new()
	pilot.clock.process_priority = -1000000
	_main.add_child(pilot.clock)
	_main.add_child(pilot)
	# The warm-up flies the same path this many times faster.
	var warm := float(_args.get("warmup-speed", "3"))
	var shots: String = _args.get("shots", "")
	for name in paths:
		if not ("all" in chosen or name in chosen):
			continue
		var path: Dictionary = paths[name]
		if warm > 0.0:
			pilot.begin(path, false, warm)
			await pilot.done
		if shots != "":
			# Pictures along the path (from the warm-up's point of view: the
			# measured pass is not disturbed by saving them).
			for k in 5:
				pilot.begin(path, false, 0.0, k / 4.0 * 0.999)
				for i in 3:
					await process_frame
				root.get_viewport().get_texture().get_image().save_jpg("%s/%s-%d.jpg" % [shots, name, k], 0.85)
				pilot.stop()
		pilot.begin(path, true)
		await pilot.done
		var summary := pilot.summary()
		# How busy the rest of the machine was (other programs skew the CPU
		# numbers): the load average over the last minute, as the path ended.
		var load := FileAccess.open("/proc/loadavg", FileAccess.READ)
		if load:
			summary["loadavg_1min"] = float(load.get_line().split(" ")[0])
		if _args.has("series"):
			# Every frame: time, scripts, render CPU, GPU (ms), draw calls (all,
			# of them in shadows), where the camera was (x, y, z).
			var series: Array = []
			for k in pilot.frames.size():
				var f: Dictionary = pilot.frames[k]
				var at: Vector3 = pilot.places[k]
				series.append([snappedf(f["frame"], 0.01), snappedf(f["scripts"], 0.01), snappedf(f["render_cpu"] + f["setup"], 0.01), snappedf(f["gpu"], 0.01), f["draws"] + f["sh_draws"], f["sh_draws"],
						snappedf(at.x, 0.1), snappedf(at.y, 0.1), snappedf(at.z, 0.1)])
			summary["series"] = series
		_results["paths"][name] = summary
		_print_row(name, summary)
	var out: String = _args.get("out", "")
	if out != "":
		var file := FileAccess.open(out, FileAccess.WRITE)
		file.store_string(JSON.stringify(_results, "  "))
		file.close()
		print("BENCH wrote ", out)
	await _finish()


## The views measured, and those of them drawn beside the window's own.
var _vps: Array[RID] = []
var _views: Array[SubViewport] = []


## Two views side by side in place of the window's one, set up as it is.
func _split() -> void:
	var half := Vector2i(root.size.x / 2, root.size.y)
	var layer := CanvasLayer.new()
	layer.layer = -1
	_main.add_child(layer)
	for i in 2:
		var view := SubViewport.new()
		view.size = half
		view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		for what in ["msaa_3d", "screen_space_aa", "use_taa", "scaling_3d_mode", "scaling_3d_scale", "fsr_sharpness", "texture_mipmap_bias",
				"use_debanding", "use_hdr_2d", "mesh_lod_threshold", "positional_shadow_atlas_size", "positional_shadow_atlas_16_bits",
				"positional_shadow_atlas_quad_0", "positional_shadow_atlas_quad_1", "positional_shadow_atlas_quad_2", "positional_shadow_atlas_quad_3"]:
			view.set(what, root.get(what))
		_main.add_child(view)
		var eye := Camera3D.new()
		for what in ["fov", "near", "far", "keep_aspect", "cull_mask", "attributes", "environment"]:
			eye.set(what, _camera.get(what))
		if _args.get("split-fov", "") == "wide":
			var full := float(root.size.x) / root.size.y
			eye.fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(_camera.fov) / 2.0) * full / (float(half.x) / half.y)))
		view.add_child(eye)
		eye.make_current()
		var screen := TextureRect.new()
		screen.texture = view.get_texture()
		screen.position = Vector2(half.x * i, 0)
		layer.add_child(screen)
		_views.append(view)
		RenderingServer.viewport_set_measure_render_time(view.get_viewport_rid(), true)
		_vps.append(view.get_viewport_rid())
		print("BENCH view %d: %s, vertical field of view %.1f, same world %s" % [i, half, eye.fov, view.find_world_3d() == root.find_world_3d()])
	root.disable_3d = true


## The game's own fisheye lens, its view measured too.
func _lens() -> void:
	_main.set("fisheye", true)
	_main.call("_apply_lens")
	var view: SubViewport = _main.get("fisheye_view")
	print("BENCH fisheye view: %s, occlusion culling as the game leaves it: %s" % [view.size, view.use_occlusion_culling])
	_views.append(view)
	RenderingServer.viewport_set_measure_render_time(view.get_viewport_rid(), true)
	_vps.append(view.get_viewport_rid())


func _finish() -> void:
	print("BENCH done")
	# Godot has been seen to hang on the way out with a big map loaded (see
	# scripts/film/film_base.gd); everything is written, so just stop.
	OS.kill(OS.get_process_id())


func _find_map() -> Node:
	# main.gd adds the map first, before the drone.
	return _main.get_child(0)


func _map_key() -> String:
	var file := _map.scene_file_path.get_file().get_basename()
	if file.begins_with("citadel"):
		return "citadel"
	return file


# --- Switching things off -------------------------------------------------------

func _switch_off(name: String) -> void:
	var env: Environment = null
	var holder := _main.find_child("Environment", true, false) as WorldEnvironment
	if holder:
		env = holder.environment
	match name:
		"sun_shadows":
			for sun: DirectionalLight3D in _main.find_children("*", "DirectionalLight3D", true, false):
				sun.shadow_enabled = false
		"lights":
			for light: Light3D in _main.find_children("*", "Light3D", true, false):
				if not light is DirectionalLight3D:
					light.visible = false
		"light_shadows":
			for light: Light3D in _main.find_children("*", "Light3D", true, false):
				if not light is DirectionalLight3D:
					light.shadow_enabled = false
		"ssao", "ssil", "ssr", "glow", "fog", "sdfgi":
			if env:
				env.set(name + "_enabled", false)
		"vfog":
			if env:
				env.volumetric_fog_enabled = false
		"clouds":
			_main.set("cloud_shade", 0.0)
			RenderingServer.global_shader_parameter_set("cloud_shade", 0.0)
		"msaa":
			root.msaa_3d = Viewport.MSAA_DISABLED
		"smaa":
			root.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
		"hud":
			for layer in _main.find_children("*", "CanvasLayer", true, false):
				layer.visible = false
		"sim":
			_drone.call("set_paused", true)
		"lod_off":
			root.mesh_lod_threshold = 0.0
		"map_scripts":
			# The map's own per-frame work (ground cover streaming, shader
			# parameters): its picture freezes as it is.
			for node in [_map] + _all_under(_map):
				node.set_process(false)
		"clutter_shadows":
			var off := 0
			for node in _all_under(_map):
				var rel := String(_map.get_path_to(node))
				if node is GeometryInstance3D and _targets("clutter").any(func(p: String) -> bool: return rel.match(p) or rel.match(p + "/*")):
					(node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					off += 1
			print("BENCH toggle clutter_shadows: %d nodes cast no shadow" % off)
		_:
			var patterns: Array = _targets(name)
			if patterns.is_empty():
				push_error("BENCH unknown toggle '%s' (there are %s)" % [name, ", ".join(TOGGLES.keys())])
				return
			var hidden := 0
			# Ground cover and other things grown at run time land under
			# nodes that exist now, so hiding those keeps them hidden.
			for node in _all_under(_map):
				if not node is Node3D:
					continue
				var rel := String(_map.get_path_to(node))
				for pattern: String in patterns:
					if rel.match(pattern) or (pattern.begins_with("group:") and node.is_in_group(pattern.trim_prefix("group:"))):
						(node as Node3D).visible = false
						hidden += 1
						break
			print("BENCH toggle %s: %d nodes hidden" % [name, hidden])


func _all_under(node: Node) -> Array[Node]:
	var out: Array[Node] = []
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for child in n.get_children():
			out.append(child)
			stack.append(child)
	return out


## Node path patterns (relative to the map root) for the toggles that hide
## parts of a map.
func _targets(name: String) -> Array:
	var table := {}
	match _map_key():
		"citadel":
			# The generated citadel and v2 (baked from it) name their parts
			# alike. The kits: everything placed from the bought packs (houses
			# and roofs over the greybox blocks, props, trees).
			table = {
				"kits": ["Dressing/Kit_*", "Dressing/Woodwork/Kit"],
				"houses": ["Model/Tier*/*", "Dressing/Kit_houses", "Dressing/Kit_roofs", "Dressing/*_solid", "Dressing/village_*", "Dressing/farmsteads*"],
				"clutter": ["Dressing/Street_life", "Dressing/Kit_props", "Dressing/House_*", "Dressing/Garden_*", "Dressing/Works/Small_things", "Dressing/Works/Street_drains", "Dressing/Wall_openings", "Dressing/Woodwork"],
				"trees": ["Vegetation/Trees", "Vegetation/Hedges", "Vegetation/Trunks", "Vegetation/Elder*", "Vegetation/Fixed", "Dressing/Kit_trees", "Dressing/Kit_trees_far", "*Terrace_trees*"],
				"grass": ["Ground_cover", "Vegetation/Cover"],
				"water": ["group:water"],
			}
		"valley":
			table = {"trees": ["Forest"], "water": ["Water", "group:water"], "grass": ["*Cover*"]}
		"islands":
			table = {"trees": ["Plants/Trees"], "grass": ["Plants/Cover", "*/Cover"], "water": ["Sea", "Water", "WindSea", "group:water"]}
	return table.get(name, [])


# --- What is in a map ----------------------------------------------------------

## Print, for each node down to three levels under the map, how many
## instances, surfaces and triangles it holds and how many cast shadows.
func _inventory() -> void:
	var rows := {}
	for node in _all_under(_map):
		if not node is GeometryInstance3D:
			continue
		var gi := node as GeometryInstance3D
		var rel := String(_map.get_path_to(node)).split("/")
		var key := "/".join(rel.slice(0, mini(rel.size() - 1, 3))) if rel.size() > 1 else "(root)"
		var row: Dictionary = rows.get(key, {"nodes": 0, "instances": 0, "surfaces": 0, "triangles": 0, "casters": 0, "ranged": 0, "multimesh": 0})
		var mesh: Mesh = null
		var count := 1
		if gi is MeshInstance3D:
			mesh = (gi as MeshInstance3D).mesh
		elif gi is MultiMeshInstance3D and (gi as MultiMeshInstance3D).multimesh:
			var mm := (gi as MultiMeshInstance3D).multimesh
			mesh = mm.mesh
			count = mm.visible_instance_count if mm.visible_instance_count >= 0 else mm.instance_count
			row["multimesh"] += 1
		row["nodes"] += 1
		row["instances"] += count
		if gi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			row["casters"] += count
		if gi.visibility_range_end > 0.0:
			row["ranged"] += 1
		if mesh:
			row["surfaces"] += mesh.get_surface_count() * count
			row["triangles"] += _triangles(mesh) * count
		rows[key] = row
	var keys := rows.keys()
	keys.sort()
	print("BENCH inventory %-70s %6s %8s %8s %11s %8s %6s %4s" % ["node", "nodes", "inst", "surf", "tris", "casters", "ranged", "mm"])
	for key in keys:
		var r: Dictionary = rows[key]
		print("BENCH inventory %-70s %6d %8d %8d %11d %8d %6d %4d" % [key.left(70), r["nodes"], r["instances"], r["surfaces"], r["triangles"], r["casters"], r["ranged"], r["multimesh"]])
	var lights := 0
	var shadowed := 0
	for light: Light3D in _main.find_children("*", "Light3D", true, false):
		if not light is DirectionalLight3D:
			lights += 1
			shadowed += int(light.shadow_enabled)
	print("BENCH inventory lights: %d omni/spot, %d with shadows" % [lights, shadowed])


var _tri_cache := {}
func _triangles(mesh: Mesh) -> int:
	if _tri_cache.has(mesh):
		return _tri_cache[mesh]
	var total := 0
	if mesh is ArrayMesh or mesh is PrimitiveMesh:
		for s in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(s)
			if arrays.is_empty():
				continue
			var index: Variant = arrays[Mesh.ARRAY_INDEX]
			if index is PackedInt32Array and (index as PackedInt32Array).size() > 0:
				total += (index as PackedInt32Array).size() / 3
			else:
				total += (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	_tri_cache[mesh] = total
	return total


# --- Report --------------------------------------------------------------------

func _print_row(name: String, s: Dictionary) -> void:
	print("BENCH %-9s frames %5d  avg %6.1f fps  1%% %6.1f  0.1%% %6.1f  worst %6.2f ms | frame %5.2f ms  scripts %5.2f/%5.2f  render-cpu %5.2f/%5.2f  gpu %5.2f/%5.2f ms | draws %5d+%5d sh  prims %6.2fM+%5.2fM sh  objects %5d+%5d sh | main thread %5.2f ms | %s" % [
		name, s["frames"], s["fps_avg"], s["fps_1pct_low"], s["fps_01pct_low"], s["worst_ms"],
		s["frame_ms_avg"], s["scripts_ms_avg"], s["scripts_ms_max"], s["render_cpu_ms_avg"], s["render_cpu_ms_max"],
		s["gpu_ms_avg"], s["gpu_ms_max"], s["draw_calls"], s["shadow_draw_calls"],
		s["primitives"] / 1e6, s["shadow_primitives"] / 1e6, s["objects"], s["shadow_objects"], s["main_thread_cpu_ms_per_frame"], s["bound"]])


## Notes when the frame's processing starts: it runs before every other node.
class Clock extends Node:
	var first_us := 0

	func _process(_delta: float) -> void:
		first_us = Time.get_ticks_usec()


## Moves the drone along a path every frame, after everything else, and
## measures each frame.
class Pilot extends Node:
	signal done
	var drone: Node3D
	var camera: Camera3D
	var vps: Array[RID] = []
	var views: Array[SubViewport] = []
	var apart := false
	var cull := true
	var occluders: Node
	var path := {}
	var measuring := false
	var clock: Clock
	var _t := 0.0
	var _length := 0.0
	var _dense: PackedVector3Array
	var _along: PackedFloat32Array
	var _last_us := 0
	var _running := false
	var frames: Array[Dictionary] = []
	var _cpu0 := Vector2i.ZERO
	var _wall0 := 0

	## Fly `p` from the start (or from `from`, a fraction of the way),
	## `pace` times as fast as it says; measured or not.
	func begin(p: Dictionary, measure: bool, pace := 1.0, from := 0.0) -> void:
		path = p
		measuring = measure
		_pace = pace
		frames.clear()
		places.clear()
		_last_us = 0
		if path["mode"] == "fly":
			_build(path["points"])
		_t = from * _duration()
		_running = true
		_place()
		if measure:
			_cpu0 = Pilot.thread_cpu_ticks()
			_wall0 = Time.get_ticks_usec()

	func _process(delta: float) -> void:
		if not _running:
			return
		var now := Time.get_ticks_usec()
		if _last_us != 0 and measuring:
			var sample := _sample((now - _last_us) / 1000.0)
			places.append(_eye)
			# Every node's _process this frame, the game's scripts and the
			# sim's hand-over: from the first (Clock) to this, the last.
			sample["scripts"] = (now - clock.first_us) / 1000.0
			frames.append(sample)
		_last_us = now
		_t += minf(delta, 0.1) * _pace
		if _t >= _duration():
			_running = false
			if measuring:
				var cpu := Pilot.thread_cpu_ticks() - _cpu0
				_main_busy = float(cpu.x) * 10.0 / maxf(1.0, frames.size())
				_proc_busy = float(cpu.y) * 10.0 / maxf(1.0, frames.size())
				_wall = (Time.get_ticks_usec() - _wall0) / 1e6
			done.emit.call_deferred()
			return
		_place()

	var _main_busy := 0.0
	var _proc_busy := 0.0
	var _wall := 0.0
	var _pace := 1.0

	## Hold still where it is (and say nothing).
	func stop() -> void:
		_running = false

	func _duration() -> float:
		if path["mode"] == "spin":
			return path["seconds"]
		return _length / float(path["speed"])

	func _sample(frame_ms: float) -> Dictionary:
		var R := RenderingServer
		var out := {
			"frame": frame_ms,
			"process": Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
			"setup": R.get_frame_setup_time_cpu(),
			"render_cpu": 0.0, "gpu": 0.0, "draws": 0, "prims": 0, "objects": 0, "sh_draws": 0, "sh_prims": 0, "sh_objects": 0,
		}
		for vp in vps:
			out["render_cpu"] += R.viewport_get_measured_render_time_cpu(vp)
			out["gpu"] += R.viewport_get_measured_render_time_gpu(vp)
			for kind in [["", R.VIEWPORT_RENDER_INFO_TYPE_VISIBLE], ["sh_", R.VIEWPORT_RENDER_INFO_TYPE_SHADOW]]:
				out[kind[0] + "draws"] += R.viewport_get_render_info(vp, kind[1], R.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)
				out[kind[0] + "prims"] += R.viewport_get_render_info(vp, kind[1], R.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)
				out[kind[0] + "objects"] += R.viewport_get_render_info(vp, kind[1], R.VIEWPORT_RENDER_INFO_OBJECTS_IN_FRAME)
		return out

	## CPU time used so far in clock ticks (1/100 s): x by this thread (the
	## main thread), y by the whole process.
	static func thread_cpu_ticks() -> Vector2i:
		var out := Vector2i.ZERO
		for i in 2:
			var file := FileAccess.open("/proc/thread-self/stat" if i == 0 else "/proc/self/stat", FileAccess.READ)
			if file == null:
				continue
			# (A file in /proc has no length: read it by line.)
			var text := file.get_line()
			var fields := text.substr(text.rfind(")") + 2).split(" ")
			# utime and stime are fields 14 and 15, i.e. 11 and 12 after the name.
			var ticks := int(fields[11]) + int(fields[12])
			if i == 0:
				out.x = ticks
			else:
				out.y = ticks
		return out

	func summary() -> Dictionary:
		var n := frames.size()
		var s := {"frames": n, "seconds": _wall}
		if n == 0:
			return s
		var times: Array[float] = []
		var sums := {}
		var maxes := {}
		for f in frames:
			times.append(f["frame"])
			for k in f:
				sums[k] = sums.get(k, 0.0) + float(f[k])
				maxes[k] = maxf(maxes.get(k, 0.0), float(f[k]))
		times.sort()
		var avg_ms: float = sums["frame"] / n
		s["frame_ms_avg"] = avg_ms
		s["fps_avg"] = 1000.0 * n / sums["frame"]
		s["fps_1pct_low"] = 1000.0 / _tail_mean(times, 0.01)
		s["fps_01pct_low"] = 1000.0 / _tail_mean(times, 0.001)
		s["worst_ms"] = times[n - 1]
		s["frame_ms_p50"] = times[n / 2]
		s["frame_ms_p99"] = times[mini(n - 1, int(n * 0.99))]
		s["scripts_ms_avg"] = sums["scripts"] / n
		s["scripts_ms_max"] = maxes["scripts"]
		s["engine_process_ms_avg"] = sums["process"] / n
		s["setup_ms_avg"] = sums["setup"] / n
		s["render_cpu_ms_avg"] = (sums["render_cpu"] + sums["setup"]) / n
		s["render_cpu_ms_max"] = maxes["render_cpu"] + 0.0
		s["gpu_ms_avg"] = sums["gpu"] / n
		s["gpu_ms_max"] = maxes["gpu"]
		s["draw_calls"] = roundi(sums["draws"] / n)
		s["primitives"] = roundi(sums["prims"] / n)
		s["objects"] = roundi(sums["objects"] / n)
		s["shadow_draw_calls"] = roundi(sums["sh_draws"] / n)
		s["shadow_primitives"] = roundi(sums["sh_prims"] / n)
		s["shadow_objects"] = roundi(sums["sh_objects"] / n)
		s["draw_calls_max"] = roundi(maxes["draws"])
		s["main_thread_cpu_ms_per_frame"] = _main_busy
		s["process_cpu_ms_per_frame"] = _proc_busy
		# GPU-bound when the GPU is busy for nearly the whole frame. Otherwise
		# say which of the main thread's CPU time and the GPU time is the
		# larger. (Drawn as a Wayland client of weston, `bench.sh
		# --offscreen=wayland`, the two add up, frame ~ main thread + GPU;
		# through XWayland, `--offscreen`, they overlap.)
		var gpu_share: float = s["gpu_ms_avg"] / avg_ms
		s["gpu_share"] = gpu_share
		if gpu_share > 0.85:
			s["bound"] = "GPU"
		else:
			s["bound"] = "CPU>GPU" if _main_busy >= s["gpu_ms_avg"] else "GPU>CPU"
		return s

	static func _tail_mean(sorted: Array[float], fraction: float) -> float:
		var k := maxi(1, int(ceil(sorted.size() * fraction)))
		var total := 0.0
		for i in k:
			total += sorted[sorted.size() - 1 - i]
		return total / k

	func _build(points: Array) -> void:
		# Catmull-Rom through the points, sampled finely, then measured.
		_dense = PackedVector3Array()
		_along = PackedFloat32Array()
		var pts: Array[Vector3] = []
		for p in points:
			pts.append(p)
		for i in pts.size() - 1:
			var p0 := pts[maxi(i - 1, 0)]
			var p1 := pts[i]
			var p2 := pts[i + 1]
			var p3 := pts[mini(i + 2, pts.size() - 1)]
			var steps := maxi(4, int(p1.distance_to(p2) / 1.0))
			for k in steps:
				var t := float(k) / steps
				_dense.append(0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t * t + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t * t * t))
		_dense.append(pts[pts.size() - 1])
		_length = 0.0
		_along.append(0.0)
		for i in range(1, _dense.size()):
			_length += _dense[i - 1].distance_to(_dense[i])
			_along.append(_length)

	func _at(d: float) -> Vector3:
		d = clampf(d, 0.0, _length)
		var i := _along.bsearch(d)
		if i <= 0:
			return _dense[0]
		if i >= _dense.size():
			return _dense[_dense.size() - 1]
		var a := _along[i - 1]
		var b := _along[i]
		return _dense[i - 1].lerp(_dense[i], 0.0 if b <= a else (d - a) / (b - a))

	## Where the camera was put last, and for each frame measured (for the
	## series).
	var _eye := Vector3.ZERO
	var places: Array[Vector3] = []

	func _place() -> void:
		var d := _t * float(path.get("speed", 0.0))
		var eye := _pose(d, 0.0)
		_eye = eye.origin
		# The camera hangs on the drone tilted up: the drone is pitched so
		# that the camera looks where it should.
		var body := eye.basis * camera.transform.basis.inverse()
		drone.global_transform = Transform3D(body, eye.origin - body * camera.position)
		if views.size() == 2:
			views[0].get_camera_3d().global_transform = eye
			views[1].get_camera_3d().global_transform = _pose(_length - d, PI) if apart else _pose(maxf(d - 15.0, 0.0), 0.0)
		for view in views:
			# As maps/occluder_switch.gd does for the window's own view.
			var at := view.get_camera_3d().global_position
			view.use_occlusion_culling = cull and occluders != null and (occluders.area as Rect2).has_point(Vector2(at.x, at.z)) and at.y < occluders.ceiling

	## Where the camera is `d` metres along (a spin: `turn` further round).
	func _pose(d: float, turn: float) -> Transform3D:
		var eye: Vector3
		var forward: Vector3
		if path["mode"] == "spin":
			eye = path["at"]
			var yaw := turn + deg_to_rad(float(path.get("from_yaw", 0.0))) + TAU * _t / float(path["seconds"])
			forward = Vector3(cos(yaw), 0.0, -sin(yaw))
		else:
			eye = _at(d)
			var ahead := _at(d + 10.0) - eye
			if ahead.length() < 0.5:
				ahead = eye - _at(d - 10.0)
			forward = Vector3(ahead.x, 0.0, ahead.z).normalized() if Vector2(ahead.x, ahead.z).length() > 0.01 else Vector3.FORWARD
		var down := deg_to_rad(float(path.get("look_down", 5.0)))
		return Transform3D(Basis.looking_at(forward, Vector3.UP) * Basis(Vector3.RIGHT, -down), eye)
