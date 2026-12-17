extends SceneTree
## The rig the promotional films are shot with. A film is a script that
## extends this one and overrides `shoot()`; `scripts/film/render.sh` runs
## it under Godot's movie writer, which draws one frame for every 1/60 s
## however long the frame takes, and then cuts and encodes what was kept.
##
##     extends "film_base.gd"
##     func shoot() -> void:
##         await open("res://maps/citadel.tscn", "racer", "builtin")
##         roll()
##         await fly_camera([Vector3(...), ...], [Vector3(...), ...], 8.0)
##         cut()
##
## What it does for a film:
## - loads the game's own main scene on a map with an airframe and a flight
##   controller (`open`), as often as the film changes them;
## - takes the sim off the clock and moves it on 1/60 s with every frame
##   (`frame`, `frames`, `seconds`), so that flight is drawn at its true
##   speed;
## - sets the picture to its best (`best_picture`, done by `open`): shadows
##   out to 4 km in a 16384 map, every model at full detail at any distance,
##   no simplified meshes;
## - has a camera of its own (`film_camera`, `fly_camera`, `look_from`), or
##   leaves the game's cameras alone;
## - writes captions (`caption`, `title`);
## - keeps or drops what is drawn (`roll`, `cut`): everything goes to the
##   movie file, and the kept stretches are listed for the encoder. While
##   not rolling nothing in 3D is drawn, so waiting is cheap.

const FPS := 60

var main: Node3D
var drone: Node3D
var camera: Camera3D
var _layer: CanvasLayer
var _caption: Label
var _title: Label
var _frame := 0
var _rolling := false
var _kept: Array[Vector2i] = []
var _from := 0


func _initialize() -> void:
	process_frame.connect(func() -> void: _frame += 1)
	root.disable_3d = true
	# Words and readouts are laid out for a screen 1080 high: at 4K they
	# are drawn twice the size, not half as legible.
	root.content_scale_factor = maxf(1.0, root.size.y / 1080.0)
	_layer = CanvasLayer.new()
	_layer.layer = 60
	root.add_child(_layer)
	_caption = _label(34, Control.PRESET_CENTER_BOTTOM, -150.0)
	_title = _label(96, Control.PRESET_CENTER, 0.0)
	_run()


func _run() -> void:
	await process_frame
	_scale_words()
	await shoot()
	cut()
	# Godot has been seen never to exit with a big map still loaded: drop
	# it and let a few frames go by first.
	if main != null and is_instance_valid(main):
		main.queue_free()
		main = null
		drone = null
	for i in 30:
		await process_frame
	var out := OS.get_environment("FILM_SEGMENTS")
	if out != "":
		var file := FileAccess.open(out, FileAccess.WRITE)
		for part in _kept:
			file.store_line("%d %d" % [part.x, part.y])
		file.close()
	var total := 0
	for part in _kept:
		total += part.y - part.x
	print("film: %d frames kept of %d drawn (%.1f s)" % [total, _frame, total / float(FPS)])
	quit()


## Words and readouts are laid out for a screen 1080 high: at 4K they are
## drawn twice the size, not half as legible. (Not known in `_initialize`:
## the window has not reached the film's size by then.)
func _scale_words() -> void:
	root.content_scale_factor = maxf(1.0, root.size.y / 1080.0)


## Override: the film itself.
func shoot() -> void:
	pass


# --- Scenes --------------------------------------------------------------------

## Load the game on `map` with `airframe` and `controller` (as the start
## screen would), at `time` of day, with the race track `track` ("" for
## none, "classic" for the map's own). The old scene, if any, is dropped.
## `spawn` picks one of the map's places to start from.
func open(map: String, airframe := "racer", controller := "builtin", time := "default", track := "", spawn := 0) -> void:
	if main != null:
		main.queue_free()
		await process_frame
		await process_frame
	var Settings = load("res://settings.gd")
	Settings.from_menu = true
	Settings.map = map
	Settings.time = time
	Settings.drone = airframe
	Settings.controller = controller
	Settings.track = track
	Settings.wind_kmh = 0.0
	main = load("res://main.tscn").instantiate()
	main.set("scripted", true)
	_scale_words()
	root.add_child(main)
	# The game puts the window's scale back to 1 as it starts (main.gd: its
	# own words are sized for the screen): the film's words are scaled again.
	_scale_words()
	drone = main.get("drone")
	drone.set_manual_clock(true)
	if spawn > 0:
		main.call("_go_to_spawn", spawn)
	camera = Camera3D.new()
	camera.near = 0.05
	camera.far = main.get("camera").far
	camera.fov = 70.0
	main.add_child(camera)
	best_picture()
	# Let the map settle: plants, shaders, the first shadows.
	await frames(20)


## The picture at its best, for a film: see the top of this file.
func best_picture() -> void:
	root.mesh_lod_threshold = 0.0
	RenderingServer.directional_shadow_atlas_set_size(16384, true)
	for sun: DirectionalLight3D in main.find_children("*", "DirectionalLight3D", true, false):
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
		sun.directional_shadow_max_distance = 4000.0
		sun.directional_shadow_split_1 = 0.02
		sun.directional_shadow_split_2 = 0.07
		sun.directional_shadow_split_3 = 0.25
		sun.directional_shadow_blend_splits = true
	for thing: GeometryInstance3D in main.find_children("*", "GeometryInstance3D", true, false):
		if thing.visibility_range_begin > 0.0:
			# The plain copy that stands in far off: never.
			thing.visible = false
		elif thing.visibility_range_end > 0.0:
			# The full one: always.
			thing.visibility_range_end = 0.0


# --- Time ----------------------------------------------------------------------

## Draw one frame: the sim moves on 1/60 s first. The sim steps in whole
## milliseconds, so frames take 16, 17 and 17 of them in turn.
func frame() -> void:
	if drone != null and is_instance_valid(drone):
		drone.advance((0.016 if _frame % 3 == 0 else 0.017))
	await process_frame


func frames(count: int) -> void:
	for i in count:
		await frame()


func seconds(time: float) -> void:
	await frames(roundi(time * FPS))


## Keep what is drawn from here on.
func roll() -> void:
	if _rolling:
		return
	_rolling = true
	root.disable_3d = false
	# The picture drawn by the next `frame()` is number `_frame - 1` of the
	# movie (measured: the count runs two ahead of the movie writer).
	_from = _frame - 1


## Stop keeping it.
func cut() -> void:
	if not _rolling:
		return
	_rolling = false
	root.disable_3d = true
	if _frame - 1 > _from:
		_kept.append(Vector2i(_from, _frame - 1))


# --- The pilot -------------------------------------------------------------------

## Hold the sticks here: throttle 0..1, the others -1..1 (roll right, stick
## forward, yaw right are positive).
func sticks(throttle: float, roll_right := 0.0, forward := 0.0, yaw_right := 0.0) -> void:
	drone.set_sticks(throttle, roll_right, forward, yaw_right)


## Arm (throttle is put at zero first) and wait until the craft is armed: a
## firmware may take many seconds, during which nothing is kept unless the
## film is rolling. False if it never armed within `patience` seconds.
func arm(patience := 60.0) -> bool:
	sticks(0.0)
	await frames(10)
	if not drone.is_armed():
		drone.toggle_arm()
	for i in int(patience * FPS):
		await frame()
		if drone.is_armed():
			# With a firmware the switch being on is not yet the motors
			# turning (PX4 takes seconds more): wait for them, up to 10 s.
			for wait in 10 * FPS:
				for signal_: float in drone.get_motor_commands():
					if signal_ > 0.0:
						return true
				if drone.get_flight_controller() == "built-in":
					return true
				await frame()
			return true
		if i % (5 * FPS) == 5 * FPS - 1:
			# Firmwares refuse to arm until they are ready: switch off and on.
			drone.toggle_arm()
			await frames(10)
			drone.toggle_arm()
	return drone.is_armed()


## Press a key of the game's own (`KEY_Y` for the next display, say).
func press(key: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.physical_keycode = key
		event.pressed = down
		Input.parse_input_event(event)
		await frame()


# --- The camera ------------------------------------------------------------------

## Look through the film's own camera (true) or leave the game to its own
## views: on board, chase, from the ground (`main._set_view(0..2)`).
func film_camera(on := true) -> void:
	if on:
		camera.make_current()
	else:
		main.call("_set_view", main.get("view"))


func look_from(eye: Vector3, target: Vector3, fov := 70.0) -> void:
	film_camera(true)
	camera.fov = fov
	camera.look_at_from_position(eye, target)


## Fly the film's camera along a smooth path through `eyes`, looking at the
## matching point on the path through `targets`, over `time` seconds, easing
## in and out. Frames are drawn (and the sim moves) as it goes.
func fly_camera(eyes: Array, targets: Array, time: float, fov := 70.0, ease_ends := true) -> void:
	film_camera(true)
	camera.fov = fov
	var count := roundi(time * FPS)
	for i in count:
		var f := float(i) / maxf(1.0, count - 1.0)
		if ease_ends:
			f = f * f * (3.0 - 2.0 * f)
		camera.look_at_from_position(_along(eyes, f), _along(targets, f))
		await frame()


## A point `f` (0..1) of the way along a Catmull-Rom curve through `points`.
static func _along(points: Array, f: float) -> Vector3:
	if points.size() == 1:
		return points[0]
	var at := clampf(f, 0.0, 1.0) * (points.size() - 1)
	var i := mini(int(at), points.size() - 2)
	var t := at - i
	var p0: Vector3 = points[maxi(i - 1, 0)]
	var p1: Vector3 = points[i]
	var p2: Vector3 = points[i + 1]
	var p3: Vector3 = points[mini(i + 2, points.size() - 1)]
	return 0.5 * ((2.0 * p1) + (p2 - p0) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t * t + (3.0 * p1 - p0 - 3.0 * p2 + p3) * t * t * t)


# --- Words -----------------------------------------------------------------------

func _label(points: int, corner: Control.LayoutPreset, lift: float) -> Label:
	var label := Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", points)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", maxi(8, points / 5))
	_layer.add_child(label)
	label.set_anchors_and_offsets_preset(corner, Control.PRESET_MODE_MINSIZE)
	label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	label.grow_vertical = Control.GROW_DIRECTION_BOTH
	label.position.y += lift
	return label


## A line (or two) low on the screen; "" takes it away.
func caption(text: String) -> void:
	_caption.text = text


## Big words in the middle; "" takes them away.
func title(text: String) -> void:
	_title.text = text


## The game's own readouts: flight (top left or drawn), race, settings.
func readouts(flight: bool, race: bool, settings: bool) -> void:
	main.call("_show_flight", flight)
	main.get("hud_race").visible = race
	main.get("hud_info").visible = settings
	var marker = main.get("race")
	if marker != null:
		marker.call("set_marker_visible", race)
