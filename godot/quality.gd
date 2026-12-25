extends RefCounted
## How much the picture costs: a level that sets, together, everything that
## trades looks for frame rate (the sun's shadow, ambient occlusion, how far
## plants are drawn, lantern light by night, the frame cap) and the
## smoothing that goes with it (picture.gd), for a pilot who has not chosen
## one there. Chosen on the start screen (kept in picture.gd's file), with
## `--quality=` on the command line, which wins, or in flight with F9, which
## goes to the next level at once.
##
## "high" is the picture as it was before there were levels: nothing in it
## differs from what the maps set up themselves.

const Picture := preload("res://picture.gd")

## The levels, the default first. What each value is, at `VALUES`.
const CHOICES := {
	"auto": "Automatic: chosen by the graphics card",
	"high": "High: everything, for a strong graphics card",
	"medium": "Medium: lighter shadows, no occlusion, plants not as far",
	"low": "Low: two shadow ranges, no occlusion, sparse plants, plain upscaling",
	"air": "MacBook Air (M3): as Low but smoothed in time, and held to 60 frames a second to stay cool",
}
const DEFAULT := "auto"

## smoothing: a key of picture.gd, used while the pilot's own choice there
##     is "auto".
## shadow_size: the sun's shadow map, pixels across (all its ranges share it).
## shadow_filter: RenderingServer.ShadowQuality, 0 hard to 5 ultra, for the
##     sun and the lanterns.
## shadow_ranges: 4, or 2 (sun_shadow.gd's simple form).
## shadow_reach: times the reach the map gave its sun.
## ssao: ambient occlusion where the map has it; ssao_quality:
##     RenderingServer.EnvironmentSSAOQuality, 0 very low to 4 ultra.
## glow: glow where the map has it.
## lod: Viewport.mesh_lod_threshold, pixels (1 is Godot's own).
## anisotropy: Viewport.AnisotropicFiltering, 0 off, 1 2x, 2 4x, 3 8x, 4 16x.
## cover_reach, cover_density: times vegetation.gd's reach and density of
##     ground cover.
## lanterns, lantern_shadows: night_lights.gd's pool and how many of it
##     cast shadows.
## max_fps: the frame cap, 0 for none.
const VALUES := {
	"high": {"smoothing": "fsr2-0.77", "shadow_size": 8192, "shadow_filter": 4, "shadow_ranges": 4, "shadow_reach": 1.0,
		"ssao": true, "ssao_quality": 2, "glow": true, "lod": 1.0, "anisotropy": 2, "cover_reach": 1.0, "cover_density": 1.0,
		"lanterns": 64, "lantern_shadows": 16, "max_fps": 0},
	"medium": {"smoothing": "fsr2-0.67", "shadow_size": 4096, "shadow_filter": 2, "shadow_ranges": 4, "shadow_reach": 0.75,
		"ssao": false, "ssao_quality": 0, "glow": true, "lod": 2.0, "anisotropy": 2, "cover_reach": 0.8, "cover_density": 0.75,
		"lanterns": 64, "lantern_shadows": 8, "max_fps": 0},
	"low": {"smoothing": "fsr1-0.67", "shadow_size": 4096, "shadow_filter": 1, "shadow_ranges": 2, "shadow_reach": 0.5,
		"ssao": false, "ssao_quality": 0, "glow": true, "lod": 3.0, "anisotropy": 1, "cover_reach": 0.6, "cover_density": 0.5,
		"lanterns": 32, "lantern_shadows": 0, "max_fps": 0},
	"air": {"smoothing": "mfx-1080p", "shadow_size": 4096, "shadow_filter": 1, "shadow_ranges": 2, "shadow_reach": 0.5,
		"ssao": false, "ssao_quality": 0, "glow": true, "lod": 3.0, "anisotropy": 2, "cover_reach": 0.6, "cover_density": 0.5,
		"lanterns": 32, "lantern_shadows": 4, "max_fps": 60},
}

## The level in force (a key of `VALUES`) and its values: what the maps'
## own scripts read (vegetation.gd, night_lights.gd, shore_sim.gd).
static var level := "high"
static var now: Dictionary = VALUES["high"]
## Values given on the command line over the level's (`chosen`).
static var tuned := {}


## Whether the game fills the screen: kept with the rest, by default on a Mac
## only (its window would open small on a Retina screen, and macOS gives a
## game its Game Mode only when it fills the screen). `--full-screen` and
## `--windowed` win over it.
static func full_screen() -> bool:
	var args := OS.get_cmdline_user_args()
	if "--windowed" in args or "--borderless" in args:
		return false
	if "--full-screen" in args:
		return true
	var file := ConfigFile.new()
	file.load(Picture.FILE)
	return bool(file.get_value("picture", "full_screen", OS.get_name() == "macOS"))


static func keep_full_screen(on: bool) -> void:
	var file := ConfigFile.new()
	file.load(Picture.FILE)
	file.set_value("picture", "full_screen", on)
	file.save(Picture.FILE)


## Fill the screen with `window`, or go back to a window. One that does as
## it should already is left alone.
static func fill(window: Window, on: bool) -> void:
	var filled := window.mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]
	if filled != on:
		window.mode = Window.MODE_FULLSCREEN if on else Window.MODE_WINDOWED


## The start screen's choice.
static func saved() -> String:
	var file := ConfigFile.new()
	var key := String(file.get_value("picture", "quality", DEFAULT)) if file.load(Picture.FILE) == OK else DEFAULT
	return key if CHOICES.has(key) else DEFAULT


static func keep(key: String) -> void:
	var file := ConfigFile.new()
	file.load(Picture.FILE)
	file.set_value("picture", "quality", key)
	file.save(Picture.FILE)


## The level for this flight: `--quality=` if given, else the start
## screen's; "auto" told by the graphics card.
static func chosen(args: PackedStringArray) -> String:
	var key := saved()
	for arg in args:
		if arg.begins_with("--quality="):
			key = arg.trim_prefix("--quality=")
	if not VALUES.has(key):
		key = for_adapter(RenderingServer.get_video_adapter_name())
	# `--quality-set=ssao=true,shadow_ranges=4`: single values over the
	# level's, to compare.
	tuned = {}
	for arg in args:
		if arg.begins_with("--quality-set="):
			for pair in arg.trim_prefix("--quality-set=").split(",", false):
				tuned[pair.get_slice("=", 0)] = str_to_var(pair.get_slice("=", 1))
	return key


## The level for a graphics card by its name: Apple's M chips without
## "Pro", "Max" or "Ultra" (the MacBook Air's, and the small MacBook Pro's
## and Mac mini's, which have the same GPU) get "air"; their bigger ones
## and graphics built into Intel and AMD processors "medium"; the rest
## "high".
static func for_adapter(adapter: String) -> String:
	var name := adapter.to_lower()
	if name.begins_with("apple"):
		return "medium" if name.contains("pro") or name.contains("max") or name.contains("ultra") else "air"
	if name.contains("intel") and not name.contains("arc"):
		return "low"
	if name.contains("radeon(tm) graphics") or name.contains("radeon graphics") or name.match("*radeon ???m*"):
		return "medium"
	return "high"


## Make `key` the level, for what reads `now` (the maps' scripts).
static func choose(key: String) -> void:
	level = key if VALUES.has(key) else "high"
	now = VALUES[level].merged(tuned, true)


## Put level `key` in force for the flight under `main` (main.gd: its map,
## its window's view). Can be called again in flight.
static func apply(main: Node, key: String, args := PackedStringArray()) -> void:
	choose(key)
	var view := main.get_viewport()
	var smoothing := Picture.chosen(args)
	Picture.apply(view, String(now["smoothing"]) if smoothing == "auto" else smoothing)
	view.mesh_lod_threshold = now["lod"]
	view.anisotropic_filtering_level = now["anisotropy"]
	Engine.max_fps = now["max_fps"]

	RenderingServer.directional_shadow_atlas_set_size(now["shadow_size"], true)
	RenderingServer.directional_soft_shadow_filter_set_quality(now["shadow_filter"])
	RenderingServer.positional_soft_shadow_filter_set_quality(mini(now["shadow_filter"], RenderingServer.SHADOW_QUALITY_SOFT_LOW))
	# Ambient occlusion at half resolution, as Godot's own setting has it;
	# the rest of the call is its defaults.
	RenderingServer.environment_set_ssao_quality(now["ssao_quality"], true, 0.5, 2, 50.0, 300.0)
	for sun: DirectionalLight3D in main.find_children("*", "DirectionalLight3D", true, false):
		if not sun.shadow_enabled:
			continue
		# What the map gave it, to come back to.
		if not sun.has_meta("quality_shadow"):
			sun.set_meta("quality_shadow", [sun.directional_shadow_max_distance, sun.directional_shadow_mode, sun.directional_shadow_split_1])
		var own: Array = sun.get_meta("quality_shadow")
		sun.directional_shadow_max_distance = float(own[0]) * float(now["shadow_reach"])
		if int(now["shadow_ranges"]) == 2 and int(own[1]) == DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS:
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
			sun.directional_shadow_split_1 = 0.15
		else:
			sun.directional_shadow_mode = own[1]
			sun.directional_shadow_split_1 = own[2]
	for holder: WorldEnvironment in main.find_children("*", "WorldEnvironment", true, false):
		var env := holder.environment
		if env == null:
			continue
		if not holder.has_meta("quality_env"):
			holder.set_meta("quality_env", [env.ssao_enabled, env.glow_enabled])
		var own: Array = holder.get_meta("quality_env")
		env.ssao_enabled = own[0] and now["ssao"]
		env.glow_enabled = own[1] and now["glow"]


## The level after `key`, for F9 ("auto" is not one of them).
static func next(key: String) -> String:
	var keys := VALUES.keys()
	return keys[(keys.find(key) + 1) % keys.size()]
