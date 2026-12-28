extends RefCounted
## The ground under the minimap (minimap.gd), seen from straight above.
##
## For the citadel it is the map made for QGroundControl: the tiles that
## `scripts/qgc-map.sh` draws (scripts/qgc/overhead.gd, cut by
## scripts/qgc/tiles.py) and map_server.gd serves. They are read here
## straight from their folder, the one the map server finds
## (`MapServer.places`), with no server running. A tile is `zoom/x/y.webp`
## (or `.png`, as older sets have them: `MapServer.tile_file`),
## 256 pixels square, numbered as web maps number them; the map's origin
## lies on the globe where the PX4 and ArduPilot links put it
## (crates/runtime/src/frames.rs, and `HOME_LAT`, `HOME_LON` in tiles.py),
## x east and z south.
##
## Those tiles are of the generated citadel. Citadel v2, which is that city
## changed by hand and dressed, has tiles of its own, made for the minimap
## alone (`scripts/qgc-map.sh minimap`: v2 drawn the same way at midday and
## cut the same way, to zoom 20, 10 cm to the pixel, 24 MB against the
## 59 MB of the others, which go a zoom finer): `OWN_TILES`, looked for in `own_places`. They
## are used where they are found, by day and by night (the night's map is
## the day's under the minimap's tint: drawn from above by night the city
## is haze and a few lamps); without them v2 has the generated citadel's.
##
## For a map with no tiles, or with their folder missing, it is one picture
## of the map from above, `maps/minimap/<map>.jpg`, drawn by
## `tools/minimap_pictures.gd` with the same camera overhead.gd has; which
## maps have one, and what part of the map each shows, is `PICTURES`. A map
## with neither has plain ground: the minimap rules a grid on it.
##
## Nothing is read by the thread that draws the frames: tiles are read and
## unpacked by a thread of their own, the newest asked for first, and the
## picture by Godot's own loader thread. What the frames do is hand over
## which tiles the view needs and make textures of the few that came in.
## One ground serves every minimap there is (two, on a split screen).

const MapServer := preload("res://map_server.gd")
## As crates/runtime/src/frames.rs and scripts/qgc/tiles.py have them.
const HOME_LATITUDE := 47.397742
const HOME_LONGITUDE := 8.545594
const EARTH_RADIUS := 6378137.0
const TILE := 256
## The maps the tiles are of: the citadel in all its forms, which are one
## city on one plan. (They are drawn from `citadel.tscn` at noon.)
const TILED := ["citadel", "citadel_simple", "citadel_fancy", "citadel_race", "citadel_v2", "citadel_v2_night"]
## The maps with tiles of their own, and the name of the set (its folder):
## the same plan, cover and numbering.
const OWN_TILES := {"citadel_v2": "citadel_v2", "citadel_v2_night": "citadel_v2"}
## What the tiles cover, in the map's metres (scripts/qgc-map.sh): tiles
## outside it are not asked for.
const TILES_COVER := Rect2(-560.0, -614.4, 1433.6, 1228.8)
const PICTURES_DIR := "res://maps/minimap/"
## The pictures: the file's name, and the part of the map it shows (x from
## the west, z from the north, m). The citadel's stands in for its tiles
## where they are missing.
const PICTURES := {
	"valley": ["valley", Rect2(-1024.0, -1024.0, 2048.0, 2048.0)],
	"islands": ["islands", Rect2(-1024.0, -1024.0, 2048.0, 2048.0)],
	"citadel": ["citadel", Rect2(-560.0, -716.8, 1433.6, 1433.6)],
	"citadel_simple": ["citadel", Rect2(-560.0, -716.8, 1433.6, 1433.6)],
	"citadel_fancy": ["citadel", Rect2(-560.0, -716.8, 1433.6, 1433.6)],
	"citadel_race": ["citadel", Rect2(-560.0, -716.8, 1433.6, 1433.6)],
	"citadel_v2": ["citadel", Rect2(-560.0, -716.8, 1433.6, 1433.6)],
	"citadel_v2_night": ["citadel", Rect2(-560.0, -716.8, 1433.6, 1433.6)],
}
## Textures made of tiles in one frame at most: a tile is a quarter of a
## megabyte to hand to the graphics card.
const PER_FRAME := 4
## Tiles kept ready beyond those the views need now.
const KEPT_SPARE := 48
## Zooms coarser than the view's whose tile stands in for one still on its way.
const STAND_IN := 4

enum Kind { PLAIN, PICTURE, TILES }

## For a test: the folder the maps' own sets are looked for in, in place of
## the usual ones.
static var own_root := ""
## The game's one ground and how many minimaps use it.
static var _one: RefCounted
static var _users := 0

var kind := Kind.PLAIN
## The map it is the ground of (its scene file's name).
var map := ""
## Tiles: their folder, and the coarsest and finest zoom it has.
var folder := ""
## Whether they are the map's own set (`OWN_TILES`).
var own := false
var coarsest := 0
var finest := -1
## The picture, once loaded, and the part of the map it shows.
var picture: Texture2D
var picture_rect := Rect2()
## Goes up whenever there is something new to draw.
var version := 0
## What was read, and how much of it by the thread that draws the frames
## (none, ever: a test looks).
var read := 0
var read_on_main := 0

var _picture_path := ""
## The folder `take` was given, if any.
var _given := ""
## Tiles by Vector3i(x, y, zoom): a texture, or null where the folder has
## none. The one used longest ago is first.
var _tiles := {}
## What each minimap needs now, by the minimap.
var _needs := {}
var _thread: Thread
var _mutex := Mutex.new()
var _wake := Semaphore.new()
var _quit := false
## Asked of the thread (the last is read first), those it has taken up, and
## what it has read of them: [key, Image or null]. All three under `_mutex`.
var _queue: Array[Vector3i] = []
var _pending := {}
var _done: Array = []


# --- Where the map lies on the globe ---------------------------------------------

## The pixel of the whole world's picture at `zoom` that (x, z) of the map
## falls on: [across, down], both as wide numbers (a Vector2 could not hold
## them to the pixel).
static func globe_pixel(x: float, z: float, zoom: int) -> Array:
	var latitude := HOME_LATITUDE + rad_to_deg(-z / EARTH_RADIUS)
	var longitude := HOME_LONGITUDE + rad_to_deg(x / (EARTH_RADIUS * cos(deg_to_rad(HOME_LATITUDE))))
	var n := float(TILE) * float(1 << zoom)
	return [(longitude + 180.0) / 360.0 * n, (1.0 - asinh(tan(deg_to_rad(latitude))) / PI) / 2.0 * n]


## The map's (x, z) of that pixel.
static func map_place(across: float, down: float, zoom: int) -> Vector2:
	var n := float(TILE) * float(1 << zoom)
	var latitude := rad_to_deg(atan(sinh(PI * (1.0 - 2.0 * down / n))))
	var longitude := across / n * 360.0 - 180.0
	return Vector2(deg_to_rad(longitude - HOME_LONGITUDE) * EARTH_RADIUS * cos(deg_to_rad(HOME_LATITUDE)),
			-deg_to_rad(latitude - HOME_LATITUDE) * EARTH_RADIUS)


## The tile (x, y) at `zoom` that (x, z) of the map is on, and the pixel of
## it: [tile, pixel].
static func tile_at(x: float, z: float, zoom: int) -> Array:
	var at := globe_pixel(x, z, zoom)
	var tile := Vector2i(floori(at[0] / TILE), floori(at[1] / TILE))
	return [tile, Vector2(at[0] - float(tile.x) * TILE, at[1] - float(tile.y) * TILE)]


## The part of the map the tile (x, y, zoom) shows. (Within a tile the
## globe's curve is far less than a pixel: tiles.py cuts each as a straight
## piece too.)
static func tile_rect(key: Vector3i) -> Rect2:
	var a := map_place(float(key.x) * TILE, float(key.y) * TILE, key.z)
	var b := map_place(float(key.x + 1) * TILE, float(key.y + 1) * TILE, key.z)
	return Rect2(a, b - a)


## Metres to a tile's pixel at `zoom`.
static func metres_per_pixel(zoom: int) -> float:
	return TAU * EARTH_RADIUS * cos(deg_to_rad(HOME_LATITUDE)) / (float(TILE) * float(1 << zoom))


## The map's name as the tables here have it.
static func name_of(map_node: Node) -> String:
	return map_node.scene_file_path.get_file().get_basename() if map_node else ""


## The folders the set `named` of a map's own tiles is looked for in, in
## order: as the map server's (`MapServer.places`), under `minimap-tiles`.
static func own_places(named: String) -> PackedStringArray:
	var found := PackedStringArray()
	if not own_root.is_empty():
		found.append(own_root.path_join(named))
		return found
	if not OS.get_environment("POLOT_MINIMAP_TILES").is_empty():
		found.append(OS.get_environment("POLOT_MINIMAP_TILES").path_join(named))
	if OS.has_feature("editor"):
		# The source tree: where scripts/qgc-map.sh puts them.
		found.append(ProjectSettings.globalize_path("res://").path_join("../dist/minimap").simplify_path().path_join(named))
	else:
		# A build handed out: beside its executable, as the other tiles are.
		var here := OS.get_executable_path().get_base_dir()
		found.append(here.path_join("minimap-tiles").path_join(named))
		if OS.get_name() == "macOS":
			found.append(here.path_join("../Resources/minimap-tiles").simplify_path().path_join(named))
	found.append(ProjectSettings.globalize_path("user://minimap-tiles").path_join(named))
	return found


# --- The game's one ground --------------------------------------------------------

## The ground of `map_name` for one more minimap; `release` it when done.
## `tiles`, for a test: the folder to look in, in place of the usual ones,
## the map's own set among them ("-" for none at all).
static func take(map_name: String, tiles := "") -> RefCounted:
	if _one == null or _one.map != map_name or _one._given != tiles:
		# (An old ground still in use is closed by whoever lets go of it.)
		if _one != null and _users <= 0:
			_one._close()
		_one = new()
		_one._given = tiles
		_one._open(map_name, tiles)
		_users = 0
	_users += 1
	return _one


static func release(ground: RefCounted, user: Object) -> void:
	if ground == null:
		return
	ground._needs.erase(user)
	if ground == _one:
		_users -= 1
		if _users <= 0:
			_one._close()
			_one = null
	else:
		ground._close()


func _open(map_name: String, tiles: String) -> void:
	map = map_name
	if map_name in TILED and tiles != "-":
		# The map's own set first, then the citadel's.
		var places := PackedStringArray()
		var of_its_own := 0
		if tiles.is_empty():
			if OWN_TILES.has(map_name):
				places = own_places(OWN_TILES[map_name])
				of_its_own = places.size()
			places.append_array(MapServer.places())
		else:
			places.append(tiles)
		for i in places.size():
			var place := places[i]
			if MapServer.finest_in(place) >= 0:
				folder = place
				own = i < of_its_own
				finest = MapServer.finest_in(place)
				coarsest = finest
				for zoom in DirAccess.get_directories_at(place):
					if zoom.is_valid_int() and not zoom.begins_with("-") and not zoom.begins_with("+"):
						coarsest = mini(coarsest, zoom.to_int())
				break
	if finest >= 0:
		kind = Kind.TILES
		_thread = Thread.new()
		_thread.start(_read_tiles)
	elif PICTURES.has(map_name) and ResourceLoader.exists(PICTURES_DIR + PICTURES[map_name][0] + ".jpg"):
		kind = Kind.PICTURE
		picture_rect = PICTURES[map_name][1]
		_picture_path = PICTURES_DIR + PICTURES[map_name][0] + ".jpg"
		# Godot's own loader thread reads and unpacks it.
		ResourceLoader.load_threaded_request(_picture_path)


func _close() -> void:
	if _thread != null:
		_mutex.lock()
		_quit = true
		_mutex.unlock()
		_wake.post()
		_thread.wait_to_finish()
		_thread = null
	if kind == Kind.PICTURE and picture == null and not _picture_path.is_empty():
		# The picture was asked of Godot's loader and never taken (no
		# minimap was shown): taken now, or what the loader holds for the
		# asking is still there when the game ends (one RefCounted leaked).
		ResourceLoader.load_threaded_get(_picture_path)
		_picture_path = ""
	_tiles.clear()
	_needs.clear()


## What the ground reaches to, in the map's metres; nothing for plain ground.
func cover() -> Rect2:
	match kind:
		Kind.TILES:
			return TILES_COVER
		Kind.PICTURE:
			return picture_rect
	return Rect2()


## One line on what it is, for the report and whoever asks.
func said() -> String:
	match kind:
		Kind.TILES:
			return "%s from %s, zoom %d to %d" % ["the map's own tiles" if own else "tiles", folder, coarsest, finest]
		Kind.PICTURE:
			return "the picture %s" % _picture_path
	return "plain ground with a grid"


## The zoom whose tiles suit a view of `metres` to the screen's pixel: the
## coarsest that is not enlarged by more than a fifth.
func zoom_for(metres: float) -> int:
	return clampi(ceili(log(metres_per_pixel(0) / maxf(metres, 0.0001)) / log(2.0) - 0.25), coarsest, finest)


## The tiles at `zoom` that the part `view` of the map takes, as
## Vector3i(x, y, zoom): those within what the tiles cover.
func tiles_in(view: Rect2, zoom: int) -> Array[Vector3i]:
	var keys: Array[Vector3i] = []
	var part := view.intersection(TILES_COVER)
	if not part.has_area():
		return keys
	var a: Vector2i = tile_at(part.position.x, part.position.y, zoom)[0]
	var b: Vector2i = tile_at(part.end.x, part.end.y, zoom)[0]
	for y in range(a.y, b.y + 1):
		for x in range(a.x, b.x + 1):
			keys.append(Vector3i(x, y, zoom))
	return keys


## `user` (a minimap) needs these tiles now, and no others: those not here
## yet are read, the first in the list first.
func want(user: Object, keys: Array[Vector3i]) -> void:
	if kind != Kind.TILES:
		return
	_needs[user] = keys
	var ask: Array[Vector3i] = []
	for needed: Array[Vector3i] in _needs.values():
		for i in range(needed.size() - 1, -1, -1):
			if not _tiles.has(needed[i]):
				ask.append(needed[i])
	_mutex.lock()
	# (One being read, or read and not yet taken, is not asked for twice.)
	_queue.clear()
	for key in ask:
		if not _pending.has(key):
			_queue.append(key)
	var some := not _queue.is_empty()
	_mutex.unlock()
	if some:
		_wake.post()


## The tile's texture; null if it is not here (yet, or at all).
func tile(key: Vector3i) -> Texture2D:
	return _tiles.get(key)


## A coarser tile that shows where `key` lies, for while it is on its way:
## [texture, the part of it], or empty.
func stand_in(key: Vector3i) -> Array:
	for up in range(1, STAND_IN + 1):
		if key.z - up < coarsest:
			break
		var above: Texture2D = _tiles.get(Vector3i(key.x >> up, key.y >> up, key.z - up))
		if above != null:
			var side := float(TILE >> up)
			var mask := (1 << up) - 1
			return [above, Rect2((key.x & mask) * side, (key.y & mask) * side, side, side)]
	return []


## Once a frame, by any minimap: what the threads have read is made ready
## to draw, a few tiles at a time. `version` says whether anything came.
func pump() -> void:
	if kind == Kind.PICTURE and picture == null and not _picture_path.is_empty():
		var status := ResourceLoader.load_threaded_get_status(_picture_path)
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			picture = ResourceLoader.load_threaded_get(_picture_path) as Texture2D
			version += 1
		elif status != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			# No such picture after all: plain ground.
			_picture_path = ""
			kind = Kind.PLAIN
			version += 1
		return
	if kind != Kind.TILES:
		return
	var came: Array = []
	_mutex.lock()
	if not _done.is_empty():
		came = _done.slice(0, PER_FRAME)
		_done = _done.slice(PER_FRAME)
		for entry: Array in came:
			_pending.erase(entry[0])
	_mutex.unlock()
	if came.is_empty():
		return
	for entry: Array in came:
		var image: Image = entry[1]
		_tiles.erase(entry[0])
		_tiles[entry[0]] = ImageTexture.create_from_image(image) if image != null else null
	version += 1
	_forget()


## Drop the tiles used longest ago that no view needs, down to a few spare.
func _forget() -> void:
	var needed := {}
	for keys: Array[Vector3i] in _needs.values():
		for key in keys:
			needed[key] = true
	var most := needed.size() + KEPT_SPARE
	if _tiles.size() <= most:
		return
	for key: Vector3i in _tiles.keys():
		if _tiles.size() <= most:
			break
		if not needed.has(key):
			_tiles.erase(key)


## How many tiles are kept now (a test looks that it stays bounded).
func kept() -> int:
	return _tiles.size()


## Whether everything asked for has come.
func settled() -> bool:
	if kind == Kind.PICTURE:
		return picture != null
	if kind != Kind.TILES:
		return true
	_mutex.lock()
	var idle := _pending.is_empty() and _queue.is_empty()
	_mutex.unlock()
	return idle


# --- The thread -------------------------------------------------------------------

func _read_tiles() -> void:
	while true:
		_wake.wait()
		while true:
			_mutex.lock()
			var over := _quit
			var key := Vector3i(-1, -1, -1)
			if not _queue.is_empty():
				key = _queue.pop_back()
				_pending[key] = true
			_mutex.unlock()
			if over:
				return
			if key.z < 0:
				break
			var image := _read(key)
			_mutex.lock()
			_done.append([key, image])
			_mutex.unlock()


## The tile's picture, with its smaller forms for where it is drawn below
## its size; null if the folder has none.
func _read(key: Vector3i) -> Image:
	read += 1
	if OS.get_thread_caller_id() == OS.get_main_thread_id():
		read_on_main += 1
	var path := MapServer.tile_file(folder, key.z, key.x, key.y)
	if path.is_empty():
		return null
	var image := Image.load_from_file(path)
	if image == null or image.is_empty():
		return null
	if image.get_format() != Image.FORMAT_RGBA8 and image.get_format() != Image.FORMAT_RGB8:
		image.convert(Image.FORMAT_RGBA8)
	image.generate_mipmaps()
	return image
