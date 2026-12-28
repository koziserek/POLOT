extends SceneTree
## The minimap (minimap.gd, minimap_ground.gd), headless:
##   godot --headless --path godot -s tests/minimap_test.gd
## The map lies on the globe where the tile maker (scripts/qgc/tiles.py)
## puts it, to the pixel, and where the tiles are there, the map's west edge
## is on the tile and the pixel worked out for it. Tiles are read by a
## thread of their own and never by the one that draws, WebP as they are
## made and PNG as older sets have them alike, a missing one is
## no error, a coarser one stands in, and no more are kept than the views
## need and a few; with no tiles folder the citadel has its picture, a map
## with neither has plain ground. Citadel v2, by day and by night, has
## tiles of its own, which are used before the citadel's wherever they are
## found, and the citadel's when they are not; the ones made here
## (`scripts/qgc-map.sh minimap`), where they are, are v2's and not a copy
## of the citadel's. In a flight the map is off unless asked
## for, the ' key takes it through its sizes and " through its scales, a
## place of the world goes to its pixel and back at every scale, north up
## and heading up; the line flown grows with the craft and stays bounded
## on a long flight; a recording brings the map up with the whole line,
## its marks and laps, and the moment shown.
## Quits with 1 if a check failed.

const Ground := preload("res://minimap_ground.gd")
const MapServer := preload("res://map_server.gd")
const Settings := preload("res://settings.gd")
## What tiles.py's own `pixel_of(latlon_of(x, z), zoom)` gives:
## [x, z, zoom, tile x, tile y, pixel x, pixel y].
const BY_THE_TILE_MAKER := [
	[0.0, 0.0, 21, 1098357, 734213, 177.46, 57.75],
	[0.0, 0.0, 13, 4290, 2868, 117.69, 5.23],
	[-560.0, -614.4, 21, 1098314, 734165, 102.48, 185.5],
	[873.6, 614.4, 18, 137303, 91782, 39.36, 151.09],
	[300.0, 60.0, 20, 549190, 367108, 113.38, 238.6],
]

var _failed := 0
var _tiles := ""
var _own := ""


func _check(what: String, ok: bool, detail := "") -> void:
	print("%s  %s %s" % ["ok  " if ok else "FAIL", what, detail])
	if not ok:
		_failed += 1


func _initialize() -> void:
	_run.call_deferred()


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func _type(main: Node, letter: String) -> void:
	var event := InputEventKey.new()
	event.unicode = letter.unicode_at(0)
	event.pressed = true
	main._unhandled_input(event)


## Until the ground has everything asked of it, or a few seconds are up.
func _settle(ground: RefCounted) -> void:
	for i in 600:
		ground.pump()
		if ground.settled():
			break
		await process_frame
	ground.pump()


func _run() -> void:
	# --- Where the map lies on the globe.
	var worst := 0.0
	var right_tiles := true
	for known: Array in BY_THE_TILE_MAKER:
		var got: Array = Ground.tile_at(known[0], known[1], known[2])
		right_tiles = right_tiles and got[0] == Vector2i(known[3], known[4])
		worst = maxf(worst, (got[1] as Vector2).distance_to(Vector2(known[5], known[6])))
		var back: Vector2 = Ground.map_place(float(known[3]) * 256.0 + known[5], float(known[4]) * 256.0 + known[6], known[2])
		worst = maxf(worst, back.distance_to(Vector2(known[0], known[1])) / Ground.metres_per_pixel(known[2]))
	_check("the map lies on the globe where the tile maker puts it", right_tiles and worst < 0.02, "(%.3f px off at worst)" % worst)
	var one: Rect2 = Ground.tile_rect(Vector3i(1098357, 734213, 21))
	_check("a tile at zoom 21 shows 12.9 m of the map, the origin in it", one.has_point(Vector2.ZERO) and absf(one.size.x - 256.0 * Ground.metres_per_pixel(21)) < 0.01
			and absf(one.size.y - one.size.x) < 0.01 and absf(one.size.x - 12.93) < 0.02, "(%.2f m)" % one.size.x)
	# The tiles themselves, where they are: the map's west edge (x = -560).
	var real := ""
	for place in MapServer.places():
		if MapServer.finest_in(place) >= 0:
			real = place
			break
	if real.is_empty():
		print("      (no tiles here: the look at the real ones is left out)")
	else:
		var zoom := MapServer.finest_in(real)
		var edge: Array = Ground.tile_at(-560.0, 0.0, zoom)
		var edge_file := MapServer.tile_file(real, zoom, edge[0].x, edge[0].y)
		var picture := Image.load_from_file(edge_file) if not edge_file.is_empty() else null
		var at := Vector2i(edge[1])
		var ok := picture != null and at.x >= 3 and at.x <= 252
		if ok:
			picture.convert(Image.FORMAT_RGBA8)
			ok = picture.get_pixel(at.x - 3, at.y).a < 0.05 and picture.get_pixel(at.x + 3, at.y).a > 0.95
		_check("the real tiles end in the west on the tile and pixel worked out", ok, "(zoom %d, tile %s, pixel %s)" % [zoom, edge[0], at])

	# --- The ground: a folder of made-up tiles at two zooms round the origin.
	_tiles = ProjectSettings.globalize_path("user://minimap_test_tiles")
	var middle: Vector2i = Ground.tile_at(0.0, 0.0, 16)[0]
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			# (One of the nine is missing.)
			if dx == 1 and dy == 1:
				continue
			# (WebP, as the tiles are made; the west column PNG, as an older set's.)
			_save(Color8(60 + 60 * (dx + 1), 60 + 60 * (dy + 1), 90), 16, middle.x + dx, middle.y + dy, "", ".png" if dx == -1 else ".webp")
	var absent := Vector3i(middle.x + 1, middle.y + 1, 16)
	_save(Color8(200, 200, 40), 15, absent.x >> 1, absent.y >> 1)
	var ground: RefCounted = Ground.take("citadel", _tiles)
	_check("a folder of tiles is found, with its zooms", ground.kind == Ground.Kind.TILES and ground.coarsest == 15 and ground.finest == 16, "(%s)" % ground.said())
	_check("the zoom suits the scale", ground.zoom_for(Ground.metres_per_pixel(16)) == 16 and ground.zoom_for(100.0) == 15 and ground.zoom_for(0.01) == 16)
	var here: Rect2 = Ground.tile_rect(Vector3i(middle.x, middle.y, 16))
	var wanted: Array[Vector3i] = ground.tiles_in(here.grow(here.size.x * 0.5), 16)
	_check("a view takes the tiles under it", wanted.size() == 9 and Vector3i(middle.x, middle.y, 16) in wanted, "(%d)" % wanted.size())
	var coarse: Array[Vector3i] = [Vector3i(absent.x >> 1, absent.y >> 1, 15)]
	ground.want(self, coarse)
	await _settle(ground)
	var stand: Array = ground.stand_in(absent)
	_check("a coarser tile stands in for one not here", ground.tile(coarse[0]) != null and stand.size() == 2 and stand[0] == ground.tile(coarse[0])
			and (stand[1] as Rect2).size == Vector2(128, 128))
	ground.want(self, wanted)
	await _settle(ground)
	var came := 0
	for key in wanted:
		came += 1 if ground.tile(key) != null else 0
	_check("the tiles come, the missing one is no error", came == 8 and ground.tile(absent) == null and ground.settled(), "(%d of 9)" % came)
	var as_made := true
	for dx: int in [-1, 0]:
		var shown: Texture2D = ground.tile(Vector3i(middle.x + dx, middle.y, 16))
		var seen := shown.get_image().get_pixel(128, 128) if shown != null else Color.BLACK
		var meant := Color8(60 + 60 * (dx + 1), 120, 90)
		as_made = as_made and shown != null and absf(seen.r - meant.r) < 0.02 and absf(seen.g - meant.g) < 0.02 and absf(seen.b - meant.b) < 0.02
	_check("WebP tiles and an older set's PNG ones are read alike, each its own picture", as_made
			and MapServer.tile_file(_tiles, 16, middle.x, middle.y).ends_with(".webp") and MapServer.tile_file(_tiles, 16, middle.x - 1, middle.y).ends_with(".png")
			and MapServer.tile_file(_tiles, 16, absent.x, absent.y).is_empty())
	_check("read by a thread of their own, never by the frames", ground.read >= 9 and ground.read_on_main == 0, "(%d read)" % ground.read)
	# Far and wide, a view at a time: what is kept stays bounded.
	var most := 0
	for i in 40:
		var far: Array[Vector3i] = []
		for j in 12:
			far.append(Vector3i(middle.x + 10 + i * 12 + j, middle.y, 16))
		ground.want(self, far)
		await _settle(ground)
		most = maxi(most, ground.kept())
	_check("no more tiles are kept than the views need and a few", most <= 12 + Ground.KEPT_SPARE and most >= 12, "(%d at most)" % most)
	Ground.release(ground, self)
	# No folder: the citadel's picture; a map with neither: plain ground.
	ground = Ground.take("citadel", _tiles.path_join("none"))
	_check("without tiles the citadel has its picture", ground.kind == Ground.Kind.PICTURE and ground.cover().has_area(), "(%s)" % ground.said())
	await _settle(ground)
	_check("which is loaded off the frames", ground.picture != null and ground.read_on_main == 0)
	Ground.release(ground, self)
	ground = Ground.take("flat")
	_check("a map with neither has plain ground", ground.kind == Ground.Kind.PLAIN and not ground.cover().has_area(), "(%s)" % ground.said())
	Ground.release(ground, self)

	# --- Citadel v2's own tiles: a made-up set of them, in WebP as they are.
	_own = ProjectSettings.globalize_path("user://minimap_test_own")
	var v2_colour := Color8(200, 40, 160)
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			_save(v2_colour, 16, middle.x + dx, middle.y + dy, _own.path_join("citadel_v2"), ".webp")
	Ground.own_root = _own
	for map_name: String in ["citadel_v2", "citadel_v2_night"]:
		ground = Ground.take(map_name)
		var is_own: bool = ground.kind == Ground.Kind.TILES and ground.own and ground.folder == _own.path_join("citadel_v2") and ground.finest == 16
		var middle_key := Vector3i(middle.x, middle.y, 16)
		var keys: Array[Vector3i] = [middle_key]
		ground.want(self, keys)
		await _settle(ground)
		var shown: Texture2D = ground.tile(middle_key)
		var seen := shown.get_image().get_pixel(128, 128) if shown != null else Color.BLACK
		_check("%s has its own tiles, and shows them" % map_name, is_own and shown != null and absf(seen.r - v2_colour.r) < 0.05 and absf(seen.g - v2_colour.g) < 0.05
				and absf(seen.b - v2_colour.b) < 0.05 and ground.read_on_main == 0, "(%s; the pixel %s)" % [ground.said(), seen.to_html(false)])
		Ground.release(ground, self)
	ground = Ground.take("citadel")
	_check("the generated citadel does not take v2's", not ground.own and ground.folder != _own.path_join("citadel_v2"), "(%s)" % ground.said())
	Ground.release(ground, self)
	ground = Ground.take("citadel_v2", _tiles)
	_check("a folder given is used in place of v2's own too", ground.kind == Ground.Kind.TILES and not ground.own and ground.folder == _tiles, "(%s)" % ground.said())
	Ground.release(ground, self)
	ground = Ground.take("citadel_v2", "-")
	_check("and none at all leaves v2 the picture", ground.kind == Ground.Kind.PICTURE)
	Ground.release(ground, self)
	Ground.own_root = _own.path_join("none")
	ground = Ground.take("citadel_v2")
	_check("without its own v2 has the citadel's ground, as before", not ground.own and ground.kind != Ground.Kind.PLAIN
			and (ground.kind == Ground.Kind.PICTURE) == real.is_empty(), "(%s)" % ground.said())
	Ground.release(ground, self)
	Ground.own_root = ""
	# The set made here, where it is: v2's own, as fine as the minimap can
	# use, and not the citadel's tiles under another name.
	var made := ""
	for place in Ground.own_places("citadel_v2"):
		if MapServer.finest_in(place) >= 0:
			made = place
			break
	if made.is_empty():
		print("      (no tiles of Citadel v2 here: the look at the real ones is left out; scripts/qgc-map.sh minimap draws them)")
	else:
		ground = Ground.take("citadel_v2_night")
		_check("the real tiles of v2 are found, zoom 13 to 20", ground.own and ground.folder == made and ground.coarsest == 13 and ground.finest == 20, "(%s)" % ground.said())
		# The barbican, which v2 builds further out than the generated citadel.
		var gate: Array = Ground.tile_at(500.0, 0.0, 20)
		var gate_key := Vector3i(gate[0].x, gate[0].y, 20)
		var gate_keys: Array[Vector3i] = [gate_key]
		ground.want(self, gate_keys)
		await _settle(ground)
		var v2_tile: Texture2D = ground.tile(gate_key)
		var differs := -1.0
		if v2_tile != null and not real.is_empty() and MapServer.finest_in(real) >= 20:
			var their_file := MapServer.tile_file(real, 20, gate_key.x, gate_key.y)
			var theirs := Image.load_from_file(their_file) if not their_file.is_empty() else null
			var ours := v2_tile.get_image()
			if theirs != null:
				theirs.convert(Image.FORMAT_RGBA8)
				ours.convert(Image.FORMAT_RGBA8)
				differs = 0.0
				for y in range(0, 256, 8):
					for x in range(0, 256, 8):
						var a := ours.get_pixel(x, y)
						var b := theirs.get_pixel(x, y)
						differs += (absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b)) / 3.0 / 1024.0
		_check("a tile of them is a picture, and v2's: not the citadel's of the same place", v2_tile != null and v2_tile.get_width() == 256
				and (differs < 0.0 or differs > 0.02), "(mean difference %.3f of 1 at the barbican)" % differs)
		Ground.release(ground, self)

	# --- In a flight.
	root.size = Vector2i(1920, 1080)
	var main: Node = (load("res://main.tscn") as PackedScene).instantiate()
	main.extra_args = PackedStringArray(["--map=res://maps/flat.tscn"])
	root.add_child(main)
	main.scripted = true
	var drone: Node3D = main.drone
	drone.set_paused(true)
	await _frames(5)
	var minimap: Control = main.minimap
	_check("off unless asked for", minimap != null and minimap.shown == "off" and not minimap.visible)
	_check("its keys are in the help", main.HELP.any(func(section: Array) -> bool:
		return not section.is_empty() and section[1].any(func(line: Array) -> bool: return line[0] == "'")))
	_type(main, "'")
	await _frames(3)
	var small: Vector2 = minimap.size
	_check("' brings it up small, in the bottom right corner", minimap.shown == "small" and minimap.visible and small.x == small.y and small.x >= 120.0
			and minimap.position.x + small.x <= root.size.x and minimap.position.x > root.size.x * 0.5 and minimap.position.y > root.size.y * 0.4,
			"(%s at %s)" % [small, minimap.position])
	_type(main, "'")
	await _frames(3)
	_check("then large", minimap.shown == "large" and minimap.visible and minimap.size.x > small.x)
	# A place of the world to its pixel and back, at every scale and both ways up.
	var places := [Vector3(0, 3, 0), Vector3(37.5, 0, -12.25), Vector3(-80, 10, 140), Vector3(600, 0, -900)]
	var apart := 0.0
	var centred := true
	var scales := 0
	for turned in [false, true]:
		minimap.heading_up = turned
		for i in minimap.SCALES.size():
			minimap.across = minimap.SCALES[i]
			await _frames(2)
			scales += 1
			for place: Vector3 in places:
				var pixel: Vector2 = minimap.to_map(place)
				var back: Vector2 = minimap.to_world(pixel)
				apart = maxf(apart, back.distance_to(Vector2(place.x, place.z)) / minimap._mpp)
				# And the pixel is the right one: as far from the craft's as the place is from the craft.
				var from_craft: float = pixel.distance_to(minimap.to_map(drone.global_position)) * minimap._mpp
				apart = maxf(apart, absf(from_craft - Vector2(place.x - drone.global_position.x, place.z - drone.global_position.z).length()) / minimap._mpp)
			if minimap.across > 0.0:
				centred = centred and minimap.to_map(drone.global_position).distance_to(minimap.size * 0.5) < 0.5 \
						and is_equal_approx(minimap._mpp, minimap.across / minimap.size.x)
	_check("a place goes to its pixel and back at every scale, north up and heading up", scales == 10 and apart < 1.0, "(%.4f px off at worst)" % apart)
	_check("the craft is in the middle, the scale is as it says", centred)
	minimap.heading_up = false
	minimap.across = 100.0
	await _frames(2)
	var east: Vector2 = minimap.to_map(drone.global_position + Vector3(10, 0, 0)) - minimap.to_map(drone.global_position)
	var north: Vector2 = minimap.to_map(drone.global_position + Vector3(0, 0, -10)) - minimap.to_map(drone.global_position)
	_check("north up: east is to the right, north is up", east.x > 0.0 and absf(east.y) < 0.01 and north.y < 0.0 and absf(north.x) < 0.01
			and absf(east.x - 10.0 / minimap._mpp) < 0.01)
	_type(main, "\\")
	await _frames(2)
	var forward := -drone.global_basis.z
	var ahead: Vector2 = minimap.to_map(drone.global_position + Vector3(forward.x, 0, forward.z).normalized() * 10.0) - minimap.to_map(drone.global_position)
	_check("\\ turns it heading up: ahead is up", minimap.heading_up and ahead.y < 0.0 and absf(ahead.x) < 0.05, "(%s)" % ahead)
	_type(main, "\\")
	_type(main, "\"")
	_check("\" is the next scale", minimap.across == 250.0)
	_check("plain ground under it here", minimap.ground.kind == Ground.Kind.PLAIN)

	# The line flown: a craft carried along by hand.
	var carried := Node3D.new()
	main.add_child(carried)
	carried.global_position = drone.global_position
	minimap.craft = carried
	minimap._record()
	var before: int = minimap.path_points()
	for i in 40:
		carried.global_position += Vector3(0.5, 0.0, 0.0)
		minimap._record()
	var grown: int = minimap.path_points() - before
	_check("the line grows as the craft flies, a point a metre", grown >= 19 and grown <= 21, "(%d points in 20 m)" % grown)
	var longest := 0
	for i in 30000:
		carried.global_position += Vector3(0.6, 0.0, 0.3) if i % 2000 < 1000 else Vector3(-0.3, 0.01, 0.6)
		minimap._record()
		longest = maxi(longest, minimap.path_points())
	await _frames(2)
	_check("and is bounded on a long flight", longest <= minimap.PATH_POINTS + 1 and minimap.path_points() > minimap.PATH_POINTS / 2 - 2 and minimap._step > 1.0
			and minimap._path_px.size() == minimap.path_points(), "(%d points at most, now one every %d m, after %d km)" % [longest, roundi(minimap._step), roundi(30000 * 0.67 / 1000.0)])
	carried.global_position += Vector3(500.0, 0.0, 0.0)
	minimap._record()
	_check("a jump is a new start", minimap.path_points() == 1)

	# A recording.
	_type(main, "'")
	await _frames(2)
	_check("' again: off", minimap.shown == "off" and not minimap.visible)
	var points := PackedVector3Array()
	var times := PackedFloat32Array()
	for i in 20000:
		points.append(Vector3(i * 0.05, 5.0 + i * 0.001, sin(i * 0.002) * 80.0))
		times.append(i * 0.01)
	minimap.set_recorded_path(points, times, PackedFloat32Array([50.0]), PackedFloat32Array([100.0, 150.0]))
	minimap.across = 0.0
	await _frames(3)
	_check("a recording brings the map up", minimap.replaying and minimap.shown == "small" and minimap.visible)
	_check("its line is drawn thinned, whole", minimap._recorded.size() <= minimap.RECORDED_POINTS + 1 and minimap._recorded.size() > 2000
			and minimap._recorded[minimap._recorded.size() - 1] == points[points.size() - 1], "(%d points of %d)" % [minimap._recorded.size(), points.size()])
	var inside := true
	for at in [points[0], points[10000], points[19999]]:
		var pixel: Vector2 = minimap.to_map(at)
		inside = inside and Rect2(Vector2.ZERO, minimap.size).has_point(pixel)
	_check("the whole map holds the whole line", inside)
	_check("the mark and the laps lie where the craft was at their moments", minimap._marks.size() == 1 and minimap._laps.size() == 2
			and minimap._marks[0].distance_to(Vector2(points[5000].x, points[5000].z)) < 0.05 and minimap._laps[1].distance_to(Vector2(points[15000].x, points[15000].z)) < 0.05)
	minimap.set_time(120.0)
	var upto: int = minimap._recorded_upto
	_check("the moment shown is on the line", absf(minimap._recorded_times[upto] - 120.0) < 0.1 and minimap._recorded[upto].distance_to(points[12000]) < 1.0)
	minimap.set_time(20.0)
	_check("and goes back with it", minimap._recorded_upto < upto and absf(minimap._recorded_times[minimap._recorded_upto] - 20.0) < 0.1)
	# A recording with the craft put back on its pad half way, and a second
	# craft beside it.
	points.clear()
	times.clear()
	for i in 2000:
		points.append(Vector3(i * 0.5, 5.0, 40.0) if i < 1000 else Vector3((i - 1000) * 0.5, 5.0, -40.0))
		times.append(i * 0.1)
	minimap.set_recorded_path(points, times, PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array([99.95]))
	await _frames(3)
	var starts: PackedInt32Array = minimap._recorded_starts
	var leap := 0.0
	for piece: Vector2i in minimap._pieces(starts, minimap._recorded.size(), minimap._recorded.size()):
		for i in range(piece.x + 1, piece.y):
			leap = maxf(leap, minimap._recorded[i].distance_to(minimap._recorded[i - 1]))
	_check("a reset ends the line and begins it again: none is drawn across the jump", starts.size() == 2 and starts[0] == 0
			and minimap._recorded[starts[1]] == points[1000] and minimap._recorded[starts[1] - 1] == points[999] and leap < 5.0,
			"(%d pieces, longest step drawn %.1f m)" % [starts.size(), leap])
	minimap.set_time(120.0)
	var so_far: Array[Vector2i] = minimap._pieces(starts, minimap._recorded.size(), minimap._recorded_upto)
	_check("so far shown: the first piece whole, the second up to now", so_far.size() == 2 and so_far[0].y == starts[1] and so_far[1].y == minimap._recorded_upto + 1
			and absf(minimap._recorded_times[minimap._recorded_upto] - 120.0) < 0.2)
	var others := PackedVector3Array()
	for i in 2000:
		others.append(Vector3(i * 0.5, 9.0, 120.0))
	minimap.set_other_path(others, times, PackedFloat32Array(), Color.RED)
	minimap.set_happenings([[others[500], Color.ORANGE]])
	minimap.across = 0.0
	await _frames(3)
	_check("a second craft's line is kept beside it, and what happened as a dot", minimap._second.size() == 2000 and minimap._second_starts.size() == 1
			and minimap._second_px.size() == 2000 and minimap._dots.size() == 1 and (minimap._dots[0][0] as Vector2).distance_to(Vector2(250.0, 120.0)) < 0.01)
	_check("the whole map holds both lines", Rect2(Vector2.ZERO, minimap.size).has_point(minimap.to_map(others[1999]))
			and Rect2(Vector2.ZERO, minimap.size).has_point(minimap.to_map(points[999])))
	minimap.set_recorded_path(PackedVector3Array(), PackedFloat32Array())
	await _frames(2)
	_check("no recording any more: a flight again, the map off as it was", not minimap.replaying and minimap.shown == "off" and not minimap.visible
			and minimap._second.is_empty() and minimap._dots.is_empty())
	main.queue_free()
	await _frames(3)

	# --- A tow from the start screen, watched, replayed: both craft on the map.
	Settings.from_menu = true
	Settings.map = "res://maps/flat.tscn"
	Settings.track = ""
	Settings.drone = "racer"
	Settings.controller = "builtin"
	Settings.two_players = false
	Settings.tow = "watch"
	Settings.tow_tug = "tug"
	Settings.tow_height = 30.0
	Settings.replay = {}
	main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	main.scripted = true
	minimap = main.minimap
	main.drone.set_manual_clock(true)
	var flown := 0.0
	var let_go := -1.0
	while flown < 60.0 and (let_go < 0.0 or flown < let_go + 4.0):
		main.drone.advance(0.05)
		flown += 0.05
		await process_frame
		if let_go < 0.0 and main.drone.get_tow()["line"] != "attached":
			let_go = flown
	_check("the tug took the glider up and the line was let go", let_go > 0.0, "(after %.1f s)" % let_go)
	# Back on the field (R), and a little more of the next take-off.
	var back := InputEventKey.new()
	back.keycode = KEY_R
	back.pressed = true
	main._unhandled_input(back)
	for i in 80:
		main.drone.advance(0.05)
		await process_frame
	back.keycode = KEY_F11
	main._unhandled_input(back)
	await _frames(10)
	var replay: Node = main.replay
	_check("F11 replays the tow with both craft", replay != null and replay.running and replay.craft_count() == 2)
	if replay != null and replay.running:
		replay.paused = true
		replay.seek(let_go + 1.0)
		await _frames(4)
		var mine: int = replay.craft_of(main)
		_check("the map shows both craft's recorded lines", minimap.replaying and minimap.visible and minimap._mine == mine and minimap._recorded.size() > 50
				and minimap._second.size() > 50 and minimap._recorded[0].distance_to(replay.path_of(mine)[0]) < 0.01
				and minimap._second[0].distance_to(replay.path_of(1 - mine)[0]) < 0.01, "(%d and %d points)" % [minimap._recorded.size(), minimap._second.size()])
		_check("each ends and begins again where both were put back on the field", minimap._recorded_starts.size() == 2 and minimap._second_starts.size() == 2
				and replay.resets_of(mine).size() == 1, "(%d and %d pieces, %d resets)" % [minimap._recorded_starts.size(), minimap._second_starts.size(), replay.resets_of(mine).size()])
		var where: Vector3 = replay.place_of(1 - mine)
		_check("the other craft is on the map where it was then, this one under the arrow", minimap._other.visible
				and minimap._other.position.distance_to(minimap.to_map(where)) < 1.5 and minimap._arrow.position.distance_to(minimap.to_map(replay.place_of(mine))) < 1.5
				and where.distance_to(replay.place_of(mine)) > 5.0)
		var glider_then: Vector3 = replay.path_of(1)[clampi(replay.path_times_of(1).bsearch(let_go), 0, replay.path_of(1).size() - 1)]
		_check("a dot where the line was let go", minimap._dots.size() == 1 and (minimap._dots[0][0] as Vector2).distance_to(Vector2(glider_then.x, glider_then.z)) < 3.0
				and minimap._dots[0][1] == replay.HAPPENINGS["release"], "(%d dots)" % minimap._dots.size())
		back.keycode = KEY_X
		main._unhandled_input(back)
		await _frames(4)
		_check("X: with the other craft, the lines change places", replay.craft_of(main) == 1 - mine and minimap._mine == 1 - mine
				and minimap._recorded[0].distance_to(replay.path_of(1 - mine)[0]) < 0.01 and minimap._second[0].distance_to(replay.path_of(mine)[0]) < 0.01
				and minimap._arrow.position.distance_to(minimap.to_map(replay.place_of(1 - mine))) < 1.5)
		back.keycode = KEY_ESCAPE
		main._unhandled_input(back)
		await _frames(4)
		_check("the replay left: the flight's own line again", not minimap.replaying and minimap._second.is_empty() and minimap._dots.is_empty())
	Settings.tow = ""
	Settings.from_menu = false
	main.queue_free()
	await _frames(3)

	# --- A flight over tiles: asked for on the command line, read off the frames.
	main = (load("res://main.tscn") as PackedScene).instantiate()
	main.extra_args = PackedStringArray(["--map=res://maps/citadel_simple.tscn", "--minimap=large", "--minimap-scale=1000", "--minimap-tiles=" + _tiles])
	root.add_child(main)
	main.scripted = true
	main.drone.set_paused(true)
	minimap = main.minimap
	carried = Node3D.new()
	main.add_child(carried)
	minimap.craft = carried
	await _frames(3)
	_check("--minimap=large on the command line", minimap.shown == "large" and minimap.visible and minimap.across == 1000.0)
	for i in 60:
		carried.global_position = Vector3(-300.0 + i * 10.0, 30.0, sin(i * 0.2) * 100.0)
		await process_frame
	await _settle(minimap.ground)
	_check("over the citadel the ground is its tiles", minimap.ground.kind == Ground.Kind.TILES and minimap._tiles.size() > 0, "(%s)" % minimap.ground.said())
	_check("nothing was read by the frames in flight", minimap.ground.read > 0 and minimap.ground.read_on_main == 0, "(%d read)" % minimap.ground.read)
	main.queue_free()
	await _frames(3)

	# --- A flight over Citadel v2, by night: its own tiles, under the night's tint.
	if not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path("res://maps/citadel_v2/fab")):
		print("      (no maps/citadel_v2/fab here: the flight over Citadel v2 is left out)")
	else:
		Ground.own_root = _own
		main = (load("res://main.tscn") as PackedScene).instantiate()
		main.extra_args = PackedStringArray(["--map=res://maps/citadel_v2_night.tscn", "--minimap=large", "--minimap-scale=1000"])
		root.add_child(main)
		main.scripted = true
		main.drone.set_paused(true)
		minimap = main.minimap
		carried = Node3D.new()
		main.add_child(carried)
		minimap.craft = carried
		carried.global_position = Vector3(0.0, 200.0, 0.0)
		await _frames(5)
		await _settle(minimap.ground)
		_check("over Citadel v2 by night the ground is v2's own tiles", minimap.ground.kind == Ground.Kind.TILES and minimap.ground.own
				and minimap.ground.folder == _own.path_join("citadel_v2") and minimap._tiles.size() > 0 and minimap.ground.read > 0
				and minimap.ground.read_on_main == 0, "(%s, %d read)" % [minimap.ground.said(), minimap.ground.read])
		_check("shown darker and bluer, as the night is", minimap._tint.r < 0.6 and minimap._tint.b > minimap._tint.r, "(%s)" % minimap._tint)
		main.queue_free()
		await _frames(3)
		Ground.own_root = ""
	_forget(_tiles)
	_forget(_own)
	quit(1 if _failed > 0 else 0)


func _save(colour: Color, zoom: int, x: int, y: int, under := "", ending := ".png") -> void:
	var picture := Image.create_empty(256, 256, false, Image.FORMAT_RGB8)
	picture.fill(colour)
	var folder := (_tiles if under.is_empty() else under).path_join("%d/%d" % [zoom, x])
	DirAccess.make_dir_recursive_absolute(folder)
	if ending == ".webp":
		picture.save_webp(folder.path_join("%d.webp" % y), true, 0.9)
	else:
		picture.save_png(folder.path_join("%d.png" % y))


func _forget(folder: String) -> void:
	for name in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(name))
	for name in DirAccess.get_directories_at(folder):
		_forget(folder.path_join(name))
	DirAccess.remove_absolute(folder)
