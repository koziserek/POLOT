extends Node
## The map server: a folder of map tiles (z/x/y.webp or z/x/y.png) served to
## QGroundControl over HTTP, so that the citadel is the map missions are
## planned on. It is what `scripts/qgc/serve.py` is, inside the game: the
## start screen has a switch for it, and it goes on through the flights,
## since QGroundControl asks for tiles while one flies.
##
## QGroundControl asks for every zoom up to 23 and shows nothing where a tile
## is missing. So, as serve.py: a zoom finer than the folder has is cut from
## the finest tile there and enlarged, and anywhere the map does not reach
## gets a plain green tile. Clear edges of the map are laid on that green.
##
## QGroundControl is handed PNG whatever the folder holds: its releases up
## to 5.1 show a tile only if it is PNG, JPEG or GIF (their `getImageFormat`
## knows no other, and the custom map names none). The tiles
## `scripts/qgc-map.sh` makes are WebP, a sixteenth of the size: each is
## turned into a PNG as it is asked for (5 ms, on the server's own thread). A PNG tile, which older sets
## are made of, goes out as it is.
##
## In QGroundControl the server's address is
## http://localhost:8123/{z}/{x}/{y}.png. It listens on this computer only
## (127.0.0.1), answers in HTTP/1.0 and closes after each answer, all as
## serve.py does.
##
## The tiles are drawn by `scripts/qgc-map.sh` and looked for in the folder
## `POLOT_QGC_TILES` names, then where that script puts them
## (dist/qgc/citadel/tiles in the source tree) or, in a build handed out, in
## `qgc-tiles` beside the game, then in `qgc-tiles` among the game's own
## files (user://). The first of them that has tiles is served, WebP or PNG.
##
## `--map-server` or `--map-server=PORT` on the command line starts it
## whatever the start screen's switch says.
##
## Everything is done on a thread of its own: the frames never wait for it,
## and with nobody asking it sleeps.

const FILE := "user://map_server.cfg"
const DEFAULT_PORT := 8123
## The ground under the map and round it, as serve.py has it.
const GRASS := Color8(62, 74, 40)
## How many zooms past the finest in the folder are still cut from it: one
## more and a tile would be made of fewer than 16 pixels across.
const FINER := 4
## The rim a part is enlarged with (`_enlarged`), pixels of the part.
const RIM := 2
## Made tiles (cut and enlarged, or laid on the green) kept ready.
const KEPT_TILES := 256
## A request's first line and headers may be this long, bytes.
const LONGEST_REQUEST := 65536
## Somebody connected who asks nothing is let go after this long, ms.
const PATIENCE := 10000
## How long the thread sleeps between looks: with nobody connected, and
## while there is something to do, ms.
const IDLE_SLEEP := 10
const BUSY_SLEEP := 1
## While not serving though wanted (no tiles yet, the port taken), it is
## tried again this often, s.
const TRY_AGAIN := 3.0

## serve.py's plain green tile, byte for byte (its `plain_png`: 256 x 256,
## RGB, compressed at zlib's level 9, which Godot's own PNG writer and
## `compress` do not give).
const PLAIN_BASE64 := "iVBORw0KGgoAAAANSUhEUgAAAQAAAAEACAIAAADTED8xAAACAUlEQVR42u3TQQ0AAAjEsJODCgTgXxBvNNCkCpYsPQVvRQIMAAYAA4ABwABgADAAGAAMAAYAA4ABwABgADAAGAAMAAYAA4ABwABgADAAGAAMAAYAA4ABwABgADAAGAAMAAYAA4ABwABgADAAGAAMAAYAA4ABwABgADAAGAAMAAYAA2AAFTAAGAAMAAYAA4ABwABgADAAGAAMAAYAA4ABwABgADAAGAAMAAYAA4ABwABgADAAGAAMAAYAA4ABwABgADAAGAAMAAYAA4ABwABgADAAGAAMAAYAA4ABwABgADAAGAAMgAHAAGAAMAAYAAwABgADgAHAAGAAMAAYAAwABgADgAHAAGAAMAAYAAwABgADgAHAAGAAMAAYAAwABgADgAHAAGAAMAAYAAwABgADgAHAAGAAMAAYAAwABgADgAHAAGAADKACBgADgAHAAGAAMAAYAAwABgADgAHAAGAAMAAYAAwABgADgAHAAGAAMAAYAAwABgADgAHAAGAAMAAYAAwABgADgAHAAGAAMAAYAAwABgADgAHAAGAAMAAYAAwABgADgAEwABgADAAGAAOAAcAAYAAwABgADAAGAAOAAcAAYAAwABgADAAGAAOAAcAAYAAwABgADAAGAAOAAcAAYAAwABgADAAGAAOAAcAAYAAwABgADAAGAAOAAcAAYAC4FhLZClGeH7z9AAAAAElFTkSuQmCC"

enum State { OFF, RUNNING, NO_TILES, PORT_IN_USE }

## Raised when `state` changes.
signal changed

## Whether it is meant to serve: it may be and still not, for want of tiles
## or of the port.
var wanted := false
var state := State.OFF
var port := DEFAULT_PORT
## The folder the tiles are served from, and the finest zoom it has.
var folder := ""
var finest := 0

## The folder `turn` was given, if any, in place of the usual places.
var _given_folder := ""
var _server: TCPServer
var _thread: Thread
## Set for the thread to end.
var _quit := false
var _again: Timer
var _plain := Marshalls.base64_to_raw(PLAIN_BASE64)
## Made tiles by Vector3i(zoom, x, y): [when the file it was made from was
## written, its PNG]. The thread's own. The one used longest ago is first.
var _made := {}

## The game's one server (`one`).
static var _one: Node


## Somebody connected: what has come in, what goes back and how much of it
## has gone.
class Link:
	var peer: StreamPeerTCP
	var asked := PackedByteArray()
	var answer := PackedByteArray()
	var sent := 0
	var since := 0
	var over := false


## The game's one server, made (switched off) the first time it is asked
## for. It hangs under the root, so it outlives the start screen and each
## flight.
static func one() -> Node:
	if not is_instance_valid(_one):
		_one = new()
		_one.name = "MapServer"
		# (The root may be in the middle of adding the first scene.)
		(Engine.get_main_loop() as SceneTree).root.add_child.call_deferred(_one)
	return _one


## Whether the start screen has the server switched on.
static func saved_on() -> bool:
	var file := ConfigFile.new()
	return file.load(FILE) == OK and bool(file.get_value("server", "on", false))


static func keep_on(on: bool) -> void:
	var file := ConfigFile.new()
	file.load(FILE)
	file.set_value("server", "on", on)
	file.save(FILE)


## The folders the tiles are looked for in, in order.
static func places() -> PackedStringArray:
	var found := PackedStringArray()
	if not OS.get_environment("POLOT_QGC_TILES").is_empty():
		found.append(OS.get_environment("POLOT_QGC_TILES"))
	if OS.has_feature("editor"):
		# The source tree: where scripts/qgc-map.sh puts them.
		found.append(ProjectSettings.globalize_path("res://").path_join("../dist/qgc/citadel/tiles").simplify_path())
	else:
		# A build handed out: beside its executable, as the music is.
		var here := OS.get_executable_path().get_base_dir()
		found.append(here.path_join("qgc-tiles"))
		if OS.get_name() == "macOS":
			# Inside the app (POLOT.app/Contents/MacOS is where the program is).
			found.append(here.path_join("../Resources/qgc-tiles").simplify_path())
	found.append(ProjectSettings.globalize_path("user://qgc-tiles"))
	return found


## The tile's file in the folder `tiles`: WebP, or PNG as older sets are.
## Empty if there is neither. (The minimap's ground reads its tiles by this
## too.)
static func tile_file(tiles: String, zoom: int, x: int, y: int) -> String:
	var path := tiles.path_join("%d/%d/%d" % [zoom, x, y])
	for ending: String in [".webp", ".png"]:
		if FileAccess.file_exists(path + ending):
			return path + ending
	return ""


## The finest zoom `tiles` has a folder for; -1 if it has none, which is to
## say no tiles.
static func finest_in(tiles: String) -> int:
	var most := -1
	if DirAccess.dir_exists_absolute(tiles):
		for zoom in DirAccess.get_directories_at(tiles):
			if zoom.is_valid_int() and not zoom.begins_with("-") and not zoom.begins_with("+"):
				most = maxi(most, zoom.to_int())
	return most


func _init() -> void:
	# It serves on while a flight is paused.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_again = Timer.new()
	_again.wait_time = TRY_AGAIN
	_again.timeout.connect(_try)
	add_child(_again)


func _ready() -> void:
	_wait_or_not()


func _exit_tree() -> void:
	_close()


## What the game does with it on starting: on if the command line says so
## (`--map-server`, `--map-server=PORT`), else as the start screen left it.
func at_start(args: PackedStringArray) -> void:
	if wanted:
		return
	for arg in args:
		if arg == "--map-server" or arg.begins_with("--map-server="):
			var at := arg.trim_prefix("--map-server").trim_prefix("=")
			turn(true, at.to_int() if at.is_valid_int() else DEFAULT_PORT)
			# For whoever runs it without a window.
			print("map server: ", said())
			return
	if saved_on():
		turn(true)


## Switch it on or off. `at_port` 0: the usual port; `tiles` empty: the
## folder found in the usual places.
func turn(on: bool, at_port := 0, tiles := "") -> void:
	wanted = on
	if on:
		port = at_port if at_port > 0 else DEFAULT_PORT
		_given_folder = tiles
		_try()
	else:
		_close()
		_set_state(State.OFF)
	_wait_or_not()


## The address QGroundControl is given.
func address() -> String:
	return "http://localhost:%d/{z}/{x}/{y}.png" % port


## One line on how it stands.
func said() -> String:
	match state:
		State.RUNNING:
			return "%s  (tiles from %s, finest zoom %d)" % [address(), folder, finest]
		State.PORT_IN_USE:
			return "Port %d is in use: another map server (scripts/qgc-map.sh serve?) is running already. QGroundControl has its map from that one." % port
		State.NO_TILES:
			var where := _given_folder if not _given_folder.is_empty() else places()[0]
			if OS.has_feature("editor") or not _given_folder.is_empty():
				return "No map tiles in %s. Draw them with scripts/qgc-map.sh (some minutes); they are served as soon as they are there." % where
			return "No map tiles. scripts/qgc-map.sh in POLOT's source draws them into dist/qgc/citadel/tiles: put that folder here as %s." % where
	return "off"


## Start serving if it can; else `state` says why not.
func _try() -> void:
	if not wanted or state == State.RUNNING:
		return
	var tiles := _given_folder
	if tiles.is_empty():
		for place in places():
			if finest_in(place) >= 0:
				tiles = place
				break
	if tiles.is_empty() or finest_in(tiles) < 0:
		_set_state(State.NO_TILES)
		return
	var server := TCPServer.new()
	# This computer only, as serve.py.
	if server.listen(port, "127.0.0.1") != OK:
		_set_state(State.PORT_IN_USE)
		return
	folder = tiles
	finest = finest_in(tiles)
	_server = server
	_quit = false
	_made.clear()
	_thread = Thread.new()
	_thread.start(_serve)
	_set_state(State.RUNNING)
	_wait_or_not()


func _close() -> void:
	if _thread != null:
		_quit = true
		_thread.wait_to_finish()
		_thread = null
	if _server != null:
		_server.stop()
		_server = null


func _set_state(now: State) -> void:
	if now != state:
		state = now
		changed.emit()


## Try again every few seconds while it is wanted and not serving: tiles
## may be drawn meanwhile, or the script's server stopped.
func _wait_or_not() -> void:
	if not is_inside_tree():
		return
	if wanted and state != State.RUNNING:
		if _again.is_stopped():
			_again.start()
	else:
		_again.stop()


# --- The thread ------------------------------------------------------------------

func _serve() -> void:
	var links: Array[Link] = []
	var busy_until := 0
	while not _quit:
		var now := Time.get_ticks_msec()
		var worked := false
		while _server.is_connection_available():
			var link := Link.new()
			link.peer = _server.take_connection()
			link.peer.set_no_delay(true)
			link.since = now
			links.append(link)
			worked = true
		for link in links:
			if _attend(link, now):
				worked = true
		links = links.filter(func(link: Link) -> bool: return not link.over)
		if worked:
			busy_until = now + 500
		OS.delay_msec(BUSY_SLEEP if now < busy_until else IDLE_SLEEP)
	for link in links:
		link.peer.disconnect_from_host()


## Read what `link` asks, or send on what it is answered, as far as either
## goes without waiting. True if anything was done.
func _attend(link: Link, now: int) -> bool:
	link.peer.poll()
	if link.peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		link.over = true
		return false
	var worked := false
	if link.answer.is_empty():
		var waiting := link.peer.get_available_bytes()
		if waiting > 0:
			var got: Array = link.peer.get_partial_data(waiting)
			if got[0] != OK:
				link.over = true
				return false
			link.asked.append_array(got[1])
			worked = true
			# The request is whole at its empty line.
			var text := link.asked.get_string_from_ascii()
			if text.contains("\r\n\r\n") or text.contains("\n\n"):
				link.answer = _answer(text)
				if link.answer.is_empty():
					link.over = true
			elif link.asked.size() > LONGEST_REQUEST:
				link.answer = _error(414, "Request-URI Too Long", "URI is too long")
		elif now - link.since > PATIENCE:
			link.over = true
	if not link.answer.is_empty() and not link.over:
		var put: Array = link.peer.put_partial_data(link.answer.slice(link.sent) if link.sent > 0 else link.answer)
		if put[0] != OK:
			link.over = true
		else:
			link.sent += put[1]
			worked = worked or put[1] > 0
			# One answer to a connection, then it is closed (HTTP/1.0).
			link.over = link.sent >= link.answer.size()
	if link.over:
		link.peer.disconnect_from_host()
	return worked


## The answer to a request, headers and all, as Python's http.server gives
## it for serve.py. Empty: none, just close.
func _answer(request: String) -> PackedByteArray:
	var line := request.get_slice("\n", 0).strip_edges()
	var words := line.replace("\t", " ").split(" ", false)
	if words.is_empty():
		return PackedByteArray()
	if words.size() >= 3:
		var version := words[words.size() - 1]
		var numbers := version.trim_prefix("HTTP/").split(".")
		if not version.begins_with("HTTP/") or numbers.size() != 2 or not numbers[0].is_valid_int() or not numbers[1].is_valid_int():
			return _error(400, "Bad request version ('%s')" % version, "Bad request syntax or unsupported method")
		if numbers[0].to_int() >= 2:
			return _error(505, "Invalid HTTP version (%s)" % version.trim_prefix("HTTP/"), "Cannot fulfill request")
	if words.size() > 3 or words.size() < 2:
		return _error(400, "Bad request syntax ('%s')" % line, "Bad request syntax or unsupported method")
	# Two words: a request as HTTP/0.9 made them, answered with the tile alone.
	var bare := words.size() == 2
	if bare and words[0] != "GET":
		return _error(400, "Bad HTTP/0.9 request type ('%s')" % words[0], "Bad request syntax or unsupported method")
	if words[0] != "GET":
		return _error(501, "Unsupported method ('%s')" % words[0], "Server does not support this operation")
	# /zoom/x/y.png, whatever follows a question mark or y's first full stop.
	var parts := _strip_slashes(words[1].get_slice("?", 0)).split("/")
	if parts.size() != 3:
		return _error(404, "Not Found", "Nothing matches the given URI")
	var y := parts[2].get_slice(".", 0)
	if not parts[0].is_valid_int() or not parts[1].is_valid_int() or not y.is_valid_int():
		return _error(404, "Not Found", "Nothing matches the given URI")
	var data := _tile(parts[0].to_int(), parts[1].to_int(), y.to_int())
	if data.is_empty():
		# A file that is there and cannot be read as a picture.
		return _error(404, "Not Found", "Nothing matches the given URI")
	if bare:
		return data
	var head := "HTTP/1.0 200 OK\r\nServer: POLOT\r\nDate: %s\r\nContent-Type: image/png\r\nContent-Length: %d\r\nCache-Control: no-cache\r\n\r\n" % [_date(), data.size()]
	var whole := head.to_ascii_buffer()
	whole.append_array(data)
	return whole


func _strip_slashes(path: String) -> String:
	return path.lstrip("/").rstrip("/")


## An error as http.server's `send_error` words it.
func _error(code: int, message: String, explain: String) -> PackedByteArray:
	var body := """<!DOCTYPE HTML>
<html lang="en">
    <head>
        <meta charset="utf-8">
        <style type="text/css">
            :root {
                color-scheme: light dark;
            }
        </style>
        <title>Error response</title>
    </head>
    <body>
        <h1>Error response</h1>
        <p>Error code: %d</p>
        <p>Message: %s.</p>
        <p>Error code explanation: %d - %s.</p>
    </body>
</html>
""" % [code, message.xml_escape(), code, explain.xml_escape()]
	var text := body.to_utf8_buffer()
	# (The status line has the message as it is, cut at its first line.)
	var head := "HTTP/1.0 %d %s\r\nServer: POLOT\r\nDate: %s\r\nConnection: close\r\nContent-Type: text/html;charset=utf-8\r\nContent-Length: %d\r\n\r\n" % [
			code, message.get_slice("\n", 0), _date(), text.size()]
	var whole := head.to_utf8_buffer()
	whole.append_array(text)
	return whole


## Now, as an HTTP header gives the time.
func _date() -> String:
	var now := Time.get_datetime_dict_from_system(true)
	return "%s, %02d %s %d %02d:%02d:%02d GMT" % [["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][now["weekday"]], now["day"],
			["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][now["month"] - 1], now["year"],
			now["hour"], now["minute"], now["second"]]


## The tile's PNG. Empty if its file is there and is no picture.
func _tile(zoom: int, x: int, y: int) -> PackedByteArray:
	var key := Vector3i(zoom, x, y)
	var path := tile_file(folder, zoom, x, y)
	if not path.is_empty():
		var data := FileAccess.get_file_as_bytes(path)
		var webp := path.ends_with(".webp")
		# Only a PNG of colour and alpha (type 6 in its header) can have
		# clear parts: any other PNG goes out as it is.
		if not webp and (data.size() < 26 or data[25] != 6):
			return data
		var written := FileAccess.get_modified_time(path)
		if _made.has(key) and _made[key][0] == written:
			var ready := _kept(key)
			if not ready.is_empty():
				return ready
			if not webp:
				return data
		var picture := Image.new()
		if (picture.load_webp_from_buffer(data) if webp else picture.load_png_from_buffer(data)) != OK:
			return PackedByteArray()
		# Clear edges of the map are laid on the green; a tile with none
		# goes out as it is (and is remembered as that: empty), a WebP one
		# as the PNG of it, which is made anew each time: QGroundControl
		# keeps what it is sent, and a set's worth kept here would be large.
		if picture.detect_alpha() == Image.ALPHA_NONE:
			if not webp:
				_keep(key, written, PackedByteArray())
				return data
			picture.convert(Image.FORMAT_RGB8)
			return picture.save_png_to_buffer()
		picture.convert(Image.FORMAT_RGBA8)
		var made := _on_grass(picture).save_png_to_buffer()
		_keep(key, written, made)
		return made
	if zoom > finest and zoom - finest <= FINER:
		# Finer than the folder has: the part of its finest tile, enlarged.
		var shift := zoom - finest
		path = tile_file(folder, finest, x >> shift, y >> shift)
		if not path.is_empty():
			var written := FileAccess.get_modified_time(path)
			if _made.has(key) and _made[key][0] == written:
				return _kept(key)
			var picture := Image.load_from_file(path)
			if picture == null or picture.is_empty():
				return PackedByteArray()
			picture.convert(Image.FORMAT_RGBA8)
			var side := 256 >> shift
			var corner := Vector2i(x & ((1 << shift) - 1), y & ((1 << shift) - 1)) * side
			var made := _enlarged(_on_grass(picture.get_region(Rect2i(corner, Vector2i(side, side))))).save_png_to_buffer()
			_keep(key, written, made)
			return made
	return _plain


## `picture` (colour and alpha) over the green, without alpha.
func _on_grass(picture: Image) -> Image:
	var under := Image.create_empty(picture.get_width(), picture.get_height(), false, Image.FORMAT_RGBA8)
	under.fill(GRASS)
	under.blend_rect(picture, Rect2i(Vector2i.ZERO, picture.get_size()), Vector2i.ZERO)
	under.convert(Image.FORMAT_RGB8)
	return under


## `part`, square, enlarged to a tile of 256.
##
## Godot's cubic enlarging brightens the first half pixel along the top and
## the left of what it is given, which would draw a line along every tile.
## So the part goes in with a rim of `RIM` pixels, its own edge repeated,
## and the rim is cut off again.
func _enlarged(part: Image) -> Image:
	var side := part.get_width()
	var wide := side + 2 * RIM
	var rimmed := Image.create_empty(wide, wide, false, part.get_format())
	rimmed.blit_rect(part, Rect2i(0, 0, side, side), Vector2i(RIM, RIM))
	for k in RIM:
		rimmed.blit_rect(part, Rect2i(0, 0, 1, side), Vector2i(k, RIM))
		rimmed.blit_rect(part, Rect2i(side - 1, 0, 1, side), Vector2i(RIM + side + k, RIM))
	var top := rimmed.get_region(Rect2i(0, RIM, wide, 1))
	var bottom := rimmed.get_region(Rect2i(0, RIM + side - 1, wide, 1))
	for k in RIM:
		rimmed.blit_rect(top, Rect2i(0, 0, wide, 1), Vector2i(0, k))
		rimmed.blit_rect(bottom, Rect2i(0, 0, wide, 1), Vector2i(0, RIM + side + k))
	var times := 256 / side
	rimmed.resize(wide * times, wide * times, Image.INTERPOLATE_CUBIC)
	return rimmed.get_region(Rect2i(RIM * times, RIM * times, 256, 256))


func _keep(key: Vector3i, written: int, made: PackedByteArray) -> void:
	_made.erase(key)
	_made[key] = [written, made]
	if _made.size() > KEPT_TILES:
		_made.erase(_made.keys()[0])


## A tile kept ready, moved to the end of the queue to be dropped. Empty
## stands for the file as it is.
func _kept(key: Vector3i) -> PackedByteArray:
	var entry: Array = _made[key]
	_made.erase(key)
	_made[key] = entry
	return entry[1]
