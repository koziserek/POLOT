extends "film_base.gd"
## The film of the citadel map: a fly-over and fly-through of the city on the
## mountain spur and of its medieval engineering.
##
##     scripts/film/render.sh scripts/film/promo_citadel.gd citadel
##
## The film is the list `SHOTS` below: each a camera path at a time of day
## with a caption. While working on it:
##
##     FILM_ONLY=gallery,trough   only these shots (a short test film)
##     FILM_SAMPLES=5             no film: 5 stills along each shot, written
##                                to FILM_STILLS (a directory) as <shot>_<n>.jpg
##     FILM_VIEWS=views.json      no film: one still for each view in the file,
##                                [{"n": name, "t": time, "e": [x, y, z],
##                                "l": [x, y, z], "f": fov}, ...], and for each
##                                {"ray": [x, y, z], "to": [x, y, z]} the place
##                                where that line first meets something solid.

const MAP := "res://maps/citadel.tscn"
## Frames drawn and thrown away at the start of every shot, with the camera
## already in place: ground cover, shadows and shaders settle out of sight.
const SETTLE := 40
## What is kept is listed here by this script itself, not by the rig's
## `roll()` and `cut()`: those are out by a frame or two (they drop the first
## two pictures after `roll()` and keep one drawn after `cut()`, which showed
## as a single wrong frame at every cut). Measured on the movie file: the
## picture drawn by a `frame()` awaited when the counter stands at `_frame`
## is the movie's frame `_frame - 1`.

var _fade: ColorRect
var _time := ""


func shoot() -> void:
	_fade = ColorRect.new()
	_fade.color = Color(0, 0, 0, 0)
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_fade)
	_layer.move_child(_fade, 0)
	# The rig sets the scale of the words when it starts, before the window
	# has its size: at 4K they came out half as large as meant. Set it again.
	root.content_scale_factor = maxf(1.0, root.size.y / 1080.0)
	print("film: picture ", root.size, ", words scaled by ", root.content_scale_factor)
	_caption.add_theme_font_size_override("font_size", 40)
	_caption.add_theme_constant_override("outline_size", 12)
	# The name stands over the city, not on it.
	_title.position.y -= 330.0
	if OS.get_environment("FILM_VIEWS") != "":
		await _views(OS.get_environment("FILM_VIEWS"))
		await _strike()
		return
	var only := OS.get_environment("FILM_ONLY")
	var samples := int(OS.get_environment("FILM_SAMPLES")) if OS.get_environment("FILM_SAMPLES") != "" else 0
	for shot: Dictionary in shots():
		if only != "" and not (shot["name"] in only.split(",")):
			continue
		await _at_time(shot.get("time", "morning"))
		if samples > 0:
			await _sample(shot, samples)
		else:
			await _shot(shot)
	await _strike()


## Take the map down before the film ends. Godot quitting with the citadel
## still loaded after a long film never came back (every thread waiting, for
## half an hour); dropping the scene first, as `open` does between maps, and
## giving the plant workers a moment, lets it end.
func _strike() -> void:
	cut()
	if main != null:
		main.queue_free()
		main = null
		drone = null
		camera = null
	for i in 30:
		await process_frame
		OS.delay_msec(20)


func _at_time(time: String) -> void:
	if time == _time:
		return
	_time = time
	await open(MAP, "racer", "builtin", time)
	readouts(false, false, false)
	# The craft waits on its pad, unarmed and silent.
	sticks(0.0)


## Where shot `shot` has its camera at `f` (0..1) of its length:
## [eye, target, field of view].
func _pose(shot: Dictionary, f: float) -> Array:
	var soft: float = shot.get("ease", 0.35)
	var g := lerpf(f, f * f * (3.0 - 2.0 * f), soft)
	var fov: Variant = shot.get("fov", 60.0)
	var angle: float = lerpf(fov[0], fov[1], g) if fov is Array else float(fov)
	var u := _by_length(shot, g)
	return [_along(shot["eyes"], u), _along(shot["looks"], u), angle]


## The camera keeps one speed along its path however its points are spaced:
## how far along the curve (0..1 of its points) lies `g` of its length.
func _by_length(shot: Dictionary, g: float) -> float:
	if not shot.has("_lengths"):
		var table := PackedFloat32Array([0.0])
		var last: Vector3 = _along(shot["eyes"], 0.0)
		for i in range(1, 801):
			var here: Vector3 = _along(shot["eyes"], i / 800.0)
			table.append(table[i - 1] + here.distance_to(last))
			last = here
		shot["_lengths"] = table
	var lengths: PackedFloat32Array = shot["_lengths"]
	var want := g * lengths[800]
	var i := clampi(lengths.bsearch(want) - 1, 0, 799)
	var span := lengths[i + 1] - lengths[i]
	return (i + (0.0 if span <= 0.0 else (want - lengths[i]) / span)) / 800.0


## The words under shot `shot` at `f` of its length: "cap", or the last of
## "caps" ([[from, words], ...]) that has begun.
func _words(shot: Dictionary, f: float) -> String:
	var words: String = shot.get("cap", "")
	for part: Array in shot.get("caps", []):
		if f >= float(part[0]):
			words = part[1]
	return words


func _aim(pose: Array) -> void:
	film_camera(true)
	camera.fov = pose[2]
	camera.look_at_from_position(pose[0], pose[1])


func _settle(count := SETTLE) -> void:
	root.disable_3d = false
	for i in count:
		await frame()
		# The ground-cover workers need time by the clock, not frames.
		OS.delay_msec(15)


func _shot(shot: Dictionary) -> void:
	var count := roundi(float(shot["secs"]) * FPS)
	caption("")
	title("")
	_fade.color.a = 0.0
	_aim(_pose(shot, 0.0))
	await _settle()
	var big: String = shot.get("title", "")
	var fade_in: int = roundi(float(shot.get("fade_in", 0.0)) * FPS)
	var fade_out: int = roundi(float(shot.get("fade_out", 0.0)) * FPS)
	# Words come in and go out over a third of a second, at the ends of the
	# shot and where they change.
	var changes: Array[int] = [0, count - 1]
	for part: Array in shot.get("caps", []):
		if float(part[0]) > 0.0:
			changes.append(roundi(float(part[0]) * (count - 1)))
	# The picture drawn by the next `frame()` is this one of the movie (see
	# the note on `_kept` at the top).
	var first := _frame - 1
	for i in count:
		var f := float(i) / maxf(1.0, count - 1.0)
		_aim(_pose(shot, f))
		var edge := 1000
		for at_frame in changes:
			edge = mini(edge, absi(i - at_frame))
		_caption.text = _words(shot, f)
		_caption.modulate.a = clampf(edge / 20.0 - 0.3, 0.0, 1.0)
		_title.text = big
		_title.modulate.a = clampf((minf(i - 30.0, count - 20.0 - i)) / 40.0, 0.0, 1.0)
		var dark := 0.0
		if fade_in > 0:
			dark = maxf(dark, 1.0 - float(i) / fade_in)
		if fade_out > 0:
			dark = maxf(dark, 1.0 - float(count - 1 - i) / fade_out)
		_fade.color.a = clampf(dark, 0.0, 1.0)
		await frame()
	_kept.append(Vector2i(first, first + count))
	root.disable_3d = true


func _still(name: String) -> void:
	await RenderingServer.frame_post_draw
	var dir := OS.get_environment("FILM_STILLS")
	if dir == "":
		dir = "/tmp"
	root.get_texture().get_image().save_jpg("%s/%s.jpg" % [dir, name], 0.9)


func _sample(shot: Dictionary, samples: int) -> void:
	for k in samples:
		caption(_words(shot, float(k) / maxf(1.0, samples - 1.0)))
		_aim(_pose(shot, float(k) / maxf(1.0, samples - 1.0)))
		await _settle(14)
		await _still("%s_%d" % [shot["name"], k])
	root.disable_3d = true


func _views(path: String) -> void:
	var views: Array = JSON.parse_string(FileAccess.get_file_as_string(path))
	var times := {}
	for view: Dictionary in views:
		times[view.get("t", "morning")] = true
	for time: String in times:
		await _at_time(time)
		await frames(4)
		for view: Dictionary in views:
			if view.get("t", "morning") != time:
				continue
			if view.has("ray"):
				var a := _v(view["ray"])
				var b := _v(view["to"])
				var hit := main.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(a, b))
				print("film: ray %s -> %s: %s" % [a, b, hit.get("position", "nothing")])
				continue
			caption(view["n"])
			_aim([_v(view["e"]), _v(view["l"]), float(view.get("f", 60.0))])
			await _settle(14)
			await _still(view["n"])
		root.disable_3d = true


static func _v(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])


## A place in the city by its bearing (degrees from east, positive to the
## north) and radius, at height `y`.
static func at(bearing: float, radius: float, y: float) -> Vector3:
	var b := deg_to_rad(bearing)
	return Vector3(radius * cos(b), y, -radius * sin(b))


## Places `at` every `step` degrees from bearing `from` to `to`: a path
## round the city.
static func arc(from: float, to: float, radius: float, y0: float, y1: float, pieces := 6) -> Array:
	var out := []
	for i in pieces + 1:
		var f := float(i) / pieces
		out.append(at(lerpf(from, to, f), radius, lerpf(y0, y1, f)))
	return out


## Along tier 2's cistern, `a` metres from its middle towards the north-east.
static func cis(a: float, y: float) -> Vector3:
	return Vector3(112.48 + 0.951 * a, y, 346.18 - 0.309 * a)


## About the northern smithy's lot: `along` metres round the wall (towards
## the west), `inward` metres from the lot's middle towards the city.
static func sm(along: float, inward: float, y: float) -> Vector3:
	return Vector3(-23.565 - 0.99866 * along + 0.05179 * inward, y, -454.389 + 0.05179 * along + 0.99866 * inward)


func shots() -> Array:
	return [
		{"name": "title", "time": "morning", "secs": 5.5, "fov": 45.0, "title": "Cake Citadel City", "fade_in": 1.0,
			"eyes": [Vector3(1500, 260, 520), Vector3(1000, 190, 330)],
			"looks": [Vector3(0, 130, 0), Vector3(0, 125, 0)]},
		{"name": "barbican", "secs": 5.0, "fov": 65.0, "cap": "The barbican and the main gate",
			"eyes": [Vector3(590, 12, 8), Vector3(535, 5, 1), Vector3(490, 4.5, 0), Vector3(452, 5, 0), Vector3(434, 8, -6)],
			"looks": [Vector3(520, 6, 0), Vector3(490, 4.5, 0), Vector3(450, 5, 0), Vector3(415, 9, -30), Vector3(412, 12, -80)]},
		{"name": "walk", "secs": 4.0, "fov": 60.0, "cap": "The outer wall: machicolations and the wall-walk",
			"eyes": [at(16, 505, 20), at(20, 490, 34), at(24, 468, 33), at(27, 465, 31)],
			"looks": [at(22, 470, 26), at(26, 468, 29), at(30, 465, 30), at(33, 465, 30)]},
		{"name": "forge", "secs": 7.0, "fov": 70.0,
			"caps": [[0.0, "A smithy against the outer wall"], [0.55, "Three galleries inside the wall, a water trough on the lowest sills"]],
			"eyes": [sm(-12, 10, 3), sm(2, 9, 2.5), sm(4, 9, 7), sm(2, 14, 16), sm(0, 24, 22)],
			"looks": [sm(4, 0, 2), sm(5, 0, 2), sm(4, -3, 8), sm(0, -5.6, 12.5), sm(0, -6, 15)]},
		{"name": "gallery", "secs": 4.0, "fov": 70.0, "cap": "The lowest gallery: slits to the field, arches to the city",
			"eyes": arc(94, 101, 464.3, 12.4, 12.4, 7),
			"looks": arc(95.5, 102.5, 464.3, 12.2, 12.2, 7)},
		{"name": "rise", "secs": 6.0, "fov": 60.0, "cap": "Gatehouses, aqueducts and water towers",
			"eyes": [at(-52, 440, 22), at(-49.5, 437, 52), at(-41, 372, 97), at(-36, 352, 106)],
			"looks": [at(-45, 400, 42), at(-45, 400, 44), at(-40, 333, 84), at(-30, 333, 90)]},
		{"name": "cistern", "secs": 4.5, "fov": 70.0, "cap": "Cisterns under the squares",
			"eyes": [cis(30, 40), cis(21, 37.5), cis(16.5, 35), cis(12, 31.8), cis(5, 30.6), cis(-3, 30.4)],
			"looks": [cis(15, 33), cis(12, 31), cis(8, 30), cis(0, 30), cis(-9.5, 30), cis(-9.5, 30)]},
		{"name": "sewer", "secs": 5.0, "fov": 75.0, "ease": 0.2,
			"caps": [[0.0, "A barred inlet in the street"], [0.4, "Sewers under every main street"]],
			"eyes": [at(6.9, 364, 40.5), at(7.45, 364, 37.5), at(7.66, 364, 34.5), at(7.66, 364, 27), at(7.66, 364, 23.6), at(7.85, 364, 22.9), at(8.6, 364, 22.85),
				at(9.6, 364, 22.8), at(10.6, 364, 22.75), at(11.6, 364, 22.7), at(12.6, 364, 22.65)],
			"looks": [at(7.7, 364, 35), at(7.72, 364, 30), at(7.74, 364, 26), at(7.8, 364, 21.5), at(8.3, 364, 21.6), at(9.2, 364, 22.3), at(10.2, 364, 22.6),
				at(11.2, 364, 22.55), at(12.2, 364, 22.5), at(13.2, 364, 22.45), at(14.2, 364, 22.4)]},
		{"name": "cavern", "secs": 3.5, "fov": 75.0, "cap": "The cavern where the sewers end",
			"eyes": [Vector3(-670, -44, 6), Vector3(-620, -38, -6)],
			"looks": [Vector3(-580, -30, 0), Vector3(-580, -28, 0)]},
		{"name": "gate7", "secs": 5.5, "fov": 70.0, "cap": "The seventh gate: a tunnel up to the citadel",
			"eyes": [Vector3(112, 183.3, 0), Vector3(85, 198.5, 0), Vector3(56, 214.9, 0), Vector3(40, 218.5, 0)],
			"looks": [Vector3(-15, 245, 0), Vector3(-15, 248, 0), Vector3(-15, 246, 0), Vector3(-15, 243, 0)]},
		{"name": "tower", "secs": 4.0, "fov": 60.0, "cap": "The white tower and the fountain court",
			"eyes": [Vector3(60, 222, 40), Vector3(70, 232, 0), Vector3(58, 240, -40)],
			"looks": [Vector3(-5, 245, 0), Vector3(-5, 245, 0), Vector3(-5, 245, 0)]},
		{"name": "country", "secs": 4.0, "fov": 60.0, "cap": "Stone bridges and villages in the townlands",
			"eyes": [Vector3(1930, 22, -880), Vector3(1990, 16, -935), Vector3(2060, 24, -1000), Vector3(2150, 34, -1085)],
			"looks": [Vector3(2012, 2, -969), Vector3(2100, 0, -1045), Vector3(2200, 0, -1130), Vector3(2282, 2, -1199)]},
		{"name": "end", "time": "golden", "secs": 5.5, "fov": 45.0, "title": "Cake Citadel City", "fade_out": 1.2,
			"eyes": [Vector3(600, 140, 560), Vector3(1050, 280, 980)],
			"looks": [Vector3(0, 110, 0), Vector3(0, 110, 0)]},
	]
