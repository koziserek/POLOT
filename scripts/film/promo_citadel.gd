extends "film_base.gd"
## The film of the citadel map: a fly-over and fly-through of the city on the
## mountain spur and of its medieval engineering.
##
##     scripts/film/render.sh scripts/film/promo_citadel.gd citadel
##     scripts/film/lay_music.sh citadel
##
## The second line lays the music under the finished film in one piece: the
## render records the radio, which jumps at every cut between shots.
##
## The film is the list `SHOTS` below: each a camera path at a time of day
## with a caption. While working on it:
##
##     FILM_MAP=res://maps/citadel_v2.tscn   the film on Citadel v2 (its bought
##                                kits drawn whole at every distance, as the
##                                rig draws everything: kit_lod.gd is off)
##     FILM_ONLY=gallery,trough   only these shots (a short test film)
##     FILM_SAMPLES=5             no film: 5 stills along each shot, written
##                                to FILM_STILLS (a directory) as <shot>_<n>.jpg
##     FILM_VIEWS=views.json      no film: one still for each view in the file,
##                                [{"n": name, "t": time, "e": [x, y, z],
##                                "l": [x, y, z], "f": fov}, ...], and for each
##                                {"ray": [x, y, z], "to": [x, y, z]} the place
##                                where that line first meets something solid.

var MAP: String = OS.get_environment("FILM_MAP") if OS.get_environment("FILM_MAP") != "" else "res://maps/citadel.tscn"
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
## A line of praise from the press, high on the screen.
var _quote: Label
var _time := ""


func shoot() -> void:
	# The rig draws every model whole at any distance (`best_picture`): the
	# kits' pieces as saved, not baked per square and faded by kit_lod.gd.
	OS.set_environment("POLOT_NO_KIT_LOD", "1")
	_fade = ColorRect.new()
	_fade.color = Color(0, 0, 0, 0)
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_fade)
	_layer.move_child(_fade, 0)
	# Words are laid out for a screen 1080 high at every size of picture, so
	# that a small test render shows them as the 4K film will (the rig only
	# scales them up, never down).
	root.content_scale_factor = root.size.y / 1080.0
	print("film: picture ", root.size, ", words scaled by ", root.content_scale_factor)
	_quote = _label(40, Control.PRESET_CENTER_TOP, 70.0)
	_quote.add_theme_constant_override("outline_size", 12)
	_quote.add_theme_color_override("font_color", Color(1.0, 0.93, 0.70))
	_quote.add_theme_constant_override("line_spacing", 6)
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


## A line of praise: its words in quotes, and who said so under them (when
## somebody did).
static func _press(press: Array) -> String:
	var words := "\u201c%s\u201d" % press[2]
	return words if String(press[3]) == "" else words + "\n\u2014 %s" % press[3]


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
	_quote.text = ""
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
		# The press: [from, to (parts of the shot), words, who said so].
		var press: Array = shot.get("quote", [])
		if press.is_empty():
			_quote.text = ""
		else:
			var q0 := float(press[0]) * (count - 1)
			var q1 := float(press[1]) * (count - 1)
			_quote.text = _press(press)
			_quote.modulate.a = clampf(minf(i - q0, q1 - i) / 18.0, 0.0, 1.0)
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
		var press: Array = shot.get("quote", [])
		_quote.text = "" if press.is_empty() else _press(press)
		_quote.modulate.a = 1.0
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


## Every figure in the captions is quoted from the design brief
## (godot/maps/citadel/design/DESIGN_BRIEF.md), as it gives it.
func shots() -> Array:
	return [
		{"name": "title", "time": "morning", "secs": 4.5, "fov": 45.0, "title": "Cake Citadel City", "fade_in": 1.0,
			"cap": "Seven tiers, room for about 15,263 people",
			"eyes": [Vector3(1500, 260, 520), Vector3(1050, 196, 350)],
			"looks": [Vector3(0, 130, 0), Vector3(0, 125, 0)]},
		{"name": "barbican", "secs": 4.3, "fov": 65.0, "cap": "The barbican: the only way in to the main gate",
			"quote": [0.12, 0.95, "Relatively safe from barbarian raids", "Druidstalker Monthly"],
			"eyes": [Vector3(590, 12, 8), Vector3(535, 5, 1), Vector3(490, 4.5, 0), Vector3(452, 5, 0), Vector3(434, 8, -6)],
			"looks": [Vector3(520, 6, 0), Vector3(490, 4.5, 0), Vector3(450, 5, 0), Vector3(415, 9, -30), Vector3(412, 12, -80)]},
		{"name": "wall", "secs": 3.3, "fov": 60.0, "cap": "The outer wall, 10 m thick: machicolations, and a wall-walk at 28 m",
			"quote": [0.1, 0.95, "Machicolations!!!", "Standard Deviant"],
			"eyes": [at(16, 505, 20), at(20, 490, 34), at(24, 468, 33), at(27, 465, 31)],
			"looks": [at(22, 470, 26), at(26, 468, 29), at(30, 465, 30), at(33, 465, 30)]},
		{"name": "fall", "secs": 4.2, "fov": 60.0, "cap": "The source: a waterfall into a basin at the head of the saddle\n4 m wide at the top, 13 m at the foot",
			"eyes": [Vector3(-690, 250, 40), Vector3(-712, 180, 30)],
			"looks": [Vector3(-800, 270, 0), Vector3(-752, 157, 0)]},
		{"name": "canal", "secs": 4.0, "fov": 60.0, "cap": "The canal: 6 m wide and 0.6 m deep, falling 1 in 200\non the order of 1 m3 a second, 283 times the city's need",
			"eyes": [Vector3(-730, 164, 31), Vector3(-640, 163, 31), Vector3(-550, 163, 31), Vector3(-470, 170, 40)],
			"looks": [Vector3(-500, 157, 31), Vector3(-420, 158, 28), Vector3(-300, 160, 20), Vector3(-100, 190, 0)]},
		{"name": "ledges", "secs": 3.3, "fov": 60.0, "cap": "The hanging gardens: 44 planted ledges on the sunny south face\nabout 0.7 ha of vegetables and salad",
			"eyes": [Vector3(-280, 165, 130), Vector3(-340, 148, 72)],
			"looks": [Vector3(-400, 70, 42), Vector3(-425, 40, 41)]},
		{"name": "glass", "secs": 3.3, "fov": 65.0, "cap": "On the shaded north face, the same 44 ledges under glass\nabout 0.7 ha: mushrooms, seedlings and winter greens",
			"eyes": [Vector3(-445, 28, -58), Vector3(-415, 45, -62)],
			"looks": [Vector3(-380, 60, -41), Vector3(-340, 75, -41)]},
		{"name": "trough", "secs": 3.3, "fov": 60.0, "cap": "The high channel on tier 5's wall: a trough 1.8 m wide\nfalling 1 in 200 from 155.7 m to 152.8 m",
			"eyes": arc(-134, -117, 214, 159, 159, 4),
			"looks": arc(-122, -103, 207.4, 153.5, 153.3, 4)},
		{"name": "healing", "secs": 3.8, "fov": 65.0, "cap": "The houses of healing on tier 6, and their garden\nlawn and trees, and herb beds for the healers",
			"eyes": [Vector3(17, 205, 113), Vector3(-3, 201, 106)],
			"looks": [Vector3(-50, 180, 120), Vector3(-60, 180, 118)]},
		{"name": "aqueduct", "secs": 4.0, "fov": 60.0, "cap": "The south aqueduct on tier 3's wall: 142 arches of 5.2 m span\nwater towers above the fountains of tiers 2 and 3",
			"eyes": [at(-50, 395, 80), at(-42, 372, 97), at(-34, 350, 106)],
			"looks": [at(-42, 333, 86), at(-36, 333, 88), at(-26, 333, 90)]},
		{"name": "cistern", "secs": 5.0, "fov": 70.0,
			"caps": [[0.0, "The craft market square on tier 2"], [0.42, "Under it, a cistern: about 2,480 m3\n60 days at 10 litres a head for the 4,133 people of this tier"]],
			"eyes": [cis(31, 41.5), cis(26, 39.6), cis(21, 37.5), cis(16.5, 35), cis(12, 31.8), cis(5, 30.6), cis(-3, 30.4)],
			"looks": [cis(10, 35), cis(13, 33.5), cis(12, 31), cis(8, 30), cis(0, 30), cis(-9.5, 30), cis(-9.5, 30)]},
		{"name": "gutter", "secs": 3.5, "fov": 60.0, "cap": "Street gutters fall 1 in 200 to a barred inlet every 48 m\nover a covered sewer in the rock",
			"quote": [0.08, 0.96, "The cleanest city in Bottomearth,\nremember this new term - sewers!", "Popular Séance"],
			"eyes": [at(4.2, 364, 37.3), at(7.1, 364, 36.6)],
			"looks": [at(7.66, 364, 35.6), at(7.66, 364, 35.6)]},
		{"name": "market", "secs": 5.4, "fov": 65.0,
			"caps": [[0.0, "Tier 1's canal: a channel 0.8 m wide on a stone bench"], [0.36, "The great market square, just inside the gate"]],
			"quote": [0.3, 0.97, "Never seen such big melons.\nThe markets and services of CCC are unmatched.", "Advancements in Staring at Things"],
			"eyes": [at(11.6, 405, 4.5), at(12, 409, 9), at(12, 418, 18)],
			"looks": [at(17, 402.3, 1.8), at(15.5, 410, 1), Vector3(420, 0, -112)]},
		{"name": "galleries", "secs": 3.5, "fov": 70.0, "cap": "Three galleries inside the outer wall\na water trough on the lowest sills, filled at every tower",
			"eyes": [sm(4, 9, 7), sm(2, 14, 16), sm(0, 24, 22)],
			"looks": [sm(4, -3, 8), sm(0, -5.6, 12.5), sm(0, -6, 15)]},
		{"name": "gate7", "secs": 4.4, "fov": 70.0, "cap": "The seventh gate: a tunnel up to the citadel and the white tower",
			"eyes": [Vector3(112, 183.3, 0), Vector3(85, 198.5, 0), Vector3(56, 214.9, 0), Vector3(40, 218.5, 0)],
			"looks": [Vector3(-15, 245, 0), Vector3(-15, 248, 0), Vector3(-15, 246, 0), Vector3(-15, 243, 0)]},
		{"name": "end", "time": "golden", "secs": 4.8, "fov": 45.0, "title": "Cake Citadel City", "fade_out": 1.2,
			"quote": [0.1, 0.95, "Very original.", ""],
			"eyes": [Vector3(600, 140, 560), Vector3(1000, 265, 935)],
			"looks": [Vector3(0, 110, 0), Vector3(0, 110, 0)]},
	]
