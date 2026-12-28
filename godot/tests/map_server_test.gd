extends SceneTree
## The map server for QGroundControl (map_server.gd), headless:
##   godot --headless --path godot -s tests/map_server_test.gd
## A small folder of tiles at two zooms is made among the game's own files
## and served on a free port: a PNG tile there (an older set's) comes back
## byte for byte, a WebP one (as the tiles are made) as a PNG of exactly its
## picture, a finer zoom is the right quarter enlarged, a missing tile is
## the plain green one, a clear edge is laid on the green, a bad path is a
## 404; each answer
## closes its connection, several are answered at once; switching off
## closes the port, and a second server on a port in use says so.
## Where there is python3 with Pillow, scripts/qgc/serve.py is started on
## the same folder and asked the same: the two give the same bytes where a
## file goes out as it is, the same picture to the last bit for a WebP tile,
## and the same to within a step or two where one is made (laid on the
## green, enlarged). Where the citadel's real tiles are, a few of them are
## among those asked for.
## Quits with 1 if a check failed.

const MapServer := preload("res://map_server.gd")
const CORNERS := [Color8(200, 30, 30), Color8(30, 200, 30), Color8(30, 30, 200), Color8(220, 220, 40)]

var _failed := 0
var _tiles := ""


func _check(what: String, ok: bool, detail := "") -> void:
	print("%s  %s %s" % ["ok  " if ok else "FAIL", what, detail])
	if not ok:
		_failed += 1


func _initialize() -> void:
	_run.call_deferred()


func _seconds(s: float) -> void:
	await create_timer(s).timeout


## A tile of four plain quarters (top left, top right, bottom left, bottom
## right), with alpha or without.
func _quarters(colours: Array, alpha: bool) -> Image:
	var picture := Image.create_empty(256, 256, false, Image.FORMAT_RGBA8 if alpha else Image.FORMAT_RGB8)
	for k in 4:
		picture.fill_rect(Rect2i((k % 2) * 128, (k / 2) * 128, 128, 128), colours[k])
	return picture


func _save(picture: Image, zoom: int, x: int, y: int, ending := ".png") -> void:
	var folder := _tiles.path_join("%d/%d" % [zoom, x])
	DirAccess.make_dir_recursive_absolute(folder)
	if ending == ".webp":
		# (Lossy, as the tiles are.)
		picture.save_webp(folder.path_join("%d.webp" % y), true, 0.9)
	else:
		picture.save_png(folder.path_join("%d.png" % y))


## A tile with something in it for a lossy packing to lose: slopes of
## colour under a grid of dark lines. Its top left quarter clear, if asked.
func _slopes(clear_corner: bool) -> Image:
	var picture := Image.create_empty(256, 256, false, Image.FORMAT_RGBA8 if clear_corner else Image.FORMAT_RGB8)
	for y in 256:
		for x in 256:
			var lined := x % 32 == 7 or y % 48 == 11
			picture.set_pixel(x, y, Color8(20, 20, 20) if lined else Color8(x, y, (x * 3 + y * 5) % 256))
	if clear_corner:
		picture.fill_rect(Rect2i(0, 0, 128, 128), Color(0, 0, 0, 0))
	return picture


## How far apart the two pictures are at worst, of 255; 999 if they are not
## the same size.
func _apart(a: Image, b: Image) -> int:
	if a.get_size() != b.get_size():
		return 999
	var one := a.duplicate() as Image
	var other := b.duplicate() as Image
	one.convert(Image.FORMAT_RGBA8)
	other.convert(Image.FORMAT_RGBA8)
	var p := one.get_data()
	var q := other.get_data()
	var worst := 0
	for k in p.size():
		worst = maxi(worst, absi(p[k] - q[k]))
	return worst


## A port nobody listens on.
func _free_port() -> int:
	var probe := TCPServer.new()
	for port in range(18123, 18400):
		if probe.listen(port, "127.0.0.1") == OK:
			probe.stop()
			return port
	return 0


func _connect(port: int) -> StreamPeerTCP:
	var peer := StreamPeerTCP.new()
	if peer.connect_to_host("127.0.0.1", port) != OK:
		return null
	var until := Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < until:
		peer.poll()
		if peer.get_status() != StreamPeerTCP.STATUS_CONNECTING:
			break
		await process_frame
	return peer if peer.get_status() == StreamPeerTCP.STATUS_CONNECTED else null


## Everything `peer` is sent until the server closes: "closed" says whether
## it did, within five seconds.
func _read_all(peer: StreamPeerTCP) -> Dictionary:
	var raw := PackedByteArray()
	var closed := false
	var until := Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < until:
		peer.poll()
		var waiting := peer.get_available_bytes() if peer.get_status() == StreamPeerTCP.STATUS_CONNECTED else 0
		if waiting > 0:
			raw.append_array(peer.get_partial_data(waiting)[1])
		elif peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			closed = true
			break
		else:
			await process_frame
	# The status line, the headers by their names in small letters, the body.
	var answer := {"closed": closed, "status": 0, "headers": {}, "body": PackedByteArray(), "line": ""}
	var text := raw.get_string_from_ascii()
	var end := text.find("\r\n\r\n")
	if end < 0:
		return answer
	var lines := text.left(end).split("\r\n")
	answer["line"] = lines[0]
	answer["status"] = lines[0].get_slice(" ", 1).to_int()
	for k in range(1, lines.size()):
		answer["headers"][lines[k].get_slice(":", 0).to_lower()] = lines[k].get_slice(":", 1).strip_edges()
	answer["body"] = raw.slice(end + 4)
	return answer


func _fetch(port: int, path: String, method := "GET") -> Dictionary:
	var peer: StreamPeerTCP = await _connect(port)
	if peer == null:
		return {"closed": true, "status": -1, "headers": {}, "body": PackedByteArray(), "line": "no connection"}
	peer.put_data(("%s %s HTTP/1.1\r\nHost: localhost:%d\r\nConnection: keep-alive\r\n\r\n" % [method, path, port]).to_ascii_buffer())
	return await _read_all(peer)


func _picture(body: PackedByteArray) -> Image:
	var picture := Image.new()
	if picture.load_png_from_buffer(body) != OK:
		return Image.create_empty(1, 1, false, Image.FORMAT_RGB8)
	return picture


## Whether the two colours are the same to within `slack` of 255.
func _near(a: Color, b: Color, slack := 2) -> bool:
	return absi(a.r8 - b.r8) <= slack and absi(a.g8 - b.g8) <= slack and absi(a.b8 - b.b8) <= slack


func _run() -> void:
	_tiles = ProjectSettings.globalize_path("user://map_server_test")
	_wipe(_tiles)
	# Zoom 4 is the finest; one tile at zoom 3 so that it is not the only one.
	_save(_quarters(CORNERS, false), 4, 5, 6)
	_save(_quarters(CORNERS, true), 4, 6, 6)
	_save(_quarters([Color(0, 0, 0, 0), Color(0, 0, 0, 0), Color8(200, 30, 30), Color8(200, 30, 30, 128)], true), 4, 5, 7)
	_save(_quarters([Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE], false), 3, 1, 1)
	# The same in WebP, as the tiles are made: one whole, one with a clear
	# corner, and one that is there in both (the WebP is the one served).
	_save(_slopes(false), 4, 7, 6, ".webp")
	_save(_slopes(true), 4, 7, 7, ".webp")
	_save(_quarters([Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE], false), 4, 7, 5)
	_save(_quarters(CORNERS, false), 4, 7, 5, ".webp")
	# A few of the citadel's real ones, where they are: one from the middle
	# of the finest zoom, one on the west edge, and the coarsest, whose
	# edges are half clear.
	var real := ""
	var real_paths: Array[String] = []
	for place in MapServer.places():
		if MapServer.finest_in(place) >= 0:
			real = place
			break
	if real.is_empty():
		print("      (no tiles of the citadel here: the look at real ones is left out)")
	else:
		var zooms := DirAccess.get_directories_at(real)
		var finest_real := MapServer.finest_in(real)
		var coarsest_real := finest_real
		for zoom in zooms:
			if zoom.is_valid_int():
				coarsest_real = mini(coarsest_real, zoom.to_int())
		var picked: Array[String] = []
		var columns := DirAccess.get_directories_at(real.path_join(str(finest_real)))
		columns.sort()
		for column: String in [columns[columns.size() / 2], columns[0]]:
			var files := DirAccess.get_files_at(real.path_join("%d/%s" % [finest_real, column]))
			files.sort()
			picked.append(real.path_join("%d/%s/%s" % [finest_real, column, files[files.size() / 2]]))
		var first := DirAccess.get_directories_at(real.path_join(str(coarsest_real)))[0]
		picked.append(real.path_join("%d/%s/%s" % [coarsest_real, first, DirAccess.get_files_at(real.path_join("%d/%s" % [coarsest_real, first]))[0]]))
		DirAccess.make_dir_recursive_absolute(_tiles.path_join("4/8"))
		for k in picked.size():
			DirAccess.copy_absolute(picked[k], _tiles.path_join("4/8/%d.%s" % [k, picked[k].get_extension()]))
			real_paths.append("/4/8/%d.png" % k)
	var there := FileAccess.get_file_as_bytes(_tiles.path_join("4/5/6.png"))
	var plain := Marshalls.base64_to_raw(MapServer.PLAIN_BASE64)

	_check("the finest zoom of the folder is found", MapServer.finest_in(_tiles) == 4)
	_check("a folder without tiles is told", MapServer.finest_in(_tiles.path_join("4/5")) == -1 and MapServer.finest_in("/nowhere/at/all") == -1)
	_check("the places looked in start with POLOT_QGC_TILES and end among the game's files",
			MapServer.places().size() >= 2 and MapServer.places()[MapServer.places().size() - 1].ends_with("qgc-tiles"), str(MapServer.places()))

	var port := _free_port()
	var server: Node = MapServer.new()
	root.add_child(server)
	var changes := [0]
	server.changed.connect(func() -> void: changes[0] += 1)
	server.turn(true, port, _tiles)
	_check("it serves", server.state == MapServer.State.RUNNING and changes[0] == 1, "port %d: %s" % [port, server.said()])
	_check("its address is the one QGroundControl is given", server.address() == "http://localhost:%d/{z}/{x}/{y}.png" % port)

	# A tile that is there.
	var got: Dictionary = await _fetch(port, "/4/5/6.png")
	_check("a tile there: 200", got["status"] == 200 and got["line"] == "HTTP/1.0 200 OK", got["line"])
	_check("a tile there: byte for byte", got["body"] == there and there.size() > 100, "%d bytes" % got["body"].size())
	_check("its headers are serve.py's", got["headers"].get("content-type") == "image/png"
			and got["headers"].get("content-length") == str(there.size()) and got["headers"].get("cache-control") == "no-cache",
			str(got["headers"]))
	_check("the connection is closed after the answer (HTTP/1.0, no keep-alive, as serve.py)", got["closed"])
	got = await _fetch(port, "/4/6/6.png")
	_check("a tile with alpha and nothing clear: byte for byte", got["body"] == FileAccess.get_file_as_bytes(_tiles.path_join("4/6/6.png")))
	for path: String in ["/4/5/6.png?fresh=1", "//4/5/6.png/", "/4/5/6.jpg", "/4/5/6"]:
		got = await _fetch(port, path)
		_check("the same tile as %s" % path, got["status"] == 200 and got["body"] == there)

	# A WebP tile: handed over as a PNG of exactly its picture.
	var again: Dictionary
	_check("a tile's file is the WebP, or the PNG of an older set, or none", MapServer.tile_file(_tiles, 4, 7, 6) == _tiles.path_join("4/7/6.webp")
			and MapServer.tile_file(_tiles, 4, 5, 6) == _tiles.path_join("4/5/6.png") and MapServer.tile_file(_tiles, 4, 7, 5).ends_with(".webp")
			and MapServer.tile_file(_tiles, 4, 9, 9).is_empty())
	var packed := Image.load_from_file(_tiles.path_join("4/7/6.webp"))
	got = await _fetch(port, "/4/7/6.png")
	var handed := _picture(got["body"])
	_check("a WebP tile: 200, a PNG", got["status"] == 200 and got["headers"].get("content-type") == "image/png"
			and got["body"].slice(0, 8) == PackedByteArray([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])
			and got["headers"].get("content-length") == str(got["body"].size()), "%d bytes for the WebP's %d" % [got["body"].size(),
			FileAccess.get_file_as_bytes(_tiles.path_join("4/7/6.webp")).size()])
	_check("a WebP tile: its picture to the last bit, without alpha", handed.detect_alpha() == Image.ALPHA_NONE and handed.get_format() == Image.FORMAT_RGB8
			and _apart(handed, packed) == 0 and _apart(packed, _slopes(false)) > 0, "%d apart; the packing lost %d" % [_apart(handed, packed), _apart(packed, _slopes(false))])
	again = await _fetch(port, "/4/7/6.png")
	_check("asked again it is the same", again["body"] == got["body"])
	got = await _fetch(port, "/4/7/5.png")
	_check("a tile there in both: the WebP is the one served", _near(_picture(got["body"]).get_pixel(60, 60), CORNERS[0], 3), str(_picture(got["body"]).get_pixel(60, 60)))
	got = await _fetch(port, "/4/7/7.png")
	var corner := _picture(got["body"])
	packed = Image.load_from_file(_tiles.path_join("4/7/7.webp"))
	_check("a WebP tile with a clear corner: green there, itself elsewhere, no alpha left", got["status"] == 200 and corner.detect_alpha() == Image.ALPHA_NONE
			and _near(corner.get_pixel(60, 60), MapServer.GRASS, 0) and _near(corner.get_pixel(200, 200), packed.get_pixel(200, 200), 0)
			and _near(corner.get_pixel(60, 200), packed.get_pixel(60, 200), 0), "%s, %s" % [corner.get_pixel(60, 60), corner.get_pixel(200, 200)])
	# (Its red and green, which slope: 100, 100 of the quarter is 178, 178 of the tile.)
	got = await _fetch(port, "/5/15/13.png")
	var finer_webp := _picture(got["body"])
	var its_place := finer_webp.get_pixel(100, 100)
	_check("a zoom finer than a WebP tile: its quarter enlarged", got["status"] == 200 and finer_webp.get_size() == Vector2i(256, 256)
			and finer_webp.detect_alpha() == Image.ALPHA_NONE and absi(its_place.r8 - 178) <= 6 and absi(its_place.g8 - 178) <= 6, str(its_place))

	# Clear parts are laid on the green.
	got = await _fetch(port, "/4/5/7.png")
	var laid := _picture(got["body"])
	_check("a tile with clear parts: no alpha left", got["status"] == 200 and laid.get_size() == Vector2i(256, 256) and laid.detect_alpha() == Image.ALPHA_NONE,
			"format %d" % laid.get_format())
	_check("a tile with clear parts: green where it was clear", _near(laid.get_pixel(60, 60), MapServer.GRASS, 0), str(laid.get_pixel(60, 60)))
	_check("a tile with clear parts: itself where it was not", _near(laid.get_pixel(60, 200), CORNERS[0], 0), str(laid.get_pixel(60, 200)))
	var half := CORNERS[0].lerp(MapServer.GRASS, 1.0 - 128.0 / 255.0)
	_check("a tile with clear parts: mixed where it was half clear", _near(laid.get_pixel(200, 200), half, 1), "%s for %s" % [laid.get_pixel(200, 200), half])

	# Finer zooms: the right part of the finest tile, enlarged.
	for finer: Array in [["/5/10/12.png", 0, "one zoom finer, top left"], ["/5/11/12.png", 1, "one zoom finer, top right"],
			["/5/10/13.png", 2, "one zoom finer, bottom left"], ["/5/11/13.png", 3, "one zoom finer, bottom right"],
			["/6/23/27.png", 3, "two zooms finer, the bottom right corner"], ["/6/20/24.png", 0, "two zooms finer, the top left corner"],
			["/8/95/111.png", 3, "four zooms finer"]]:
		got = await _fetch(port, finer[0])
		var part := _picture(got["body"])
		var right := true
		# (To its very edges: Godot's enlarging alone brightens the top and the left.)
		for at: Vector2i in [Vector2i(0, 0), Vector2i(255, 0), Vector2i(0, 255), Vector2i(128, 128), Vector2i(255, 255)]:
			right = right and _near(part.get_pixelv(at), CORNERS[finer[1]], 0)
		_check("%s: 256 x 256 of the right colour" % finer[2], got["status"] == 200 and part.get_size() == Vector2i(256, 256) and right
				and part.detect_alpha() == Image.ALPHA_NONE, "%s %s" % [part.get_size(), part.get_pixel(128, 128)])
	got = await _fetch(port, "/6/21/24.png")
	again = await _fetch(port, "/6/21/24.png")
	_check("asked again it is the same, from those kept", again["body"] == got["body"] and server._made.has(Vector3i(6, 21, 24)))
	got = await _fetch(port, "/6/22/28.png")
	var edge := _picture(got["body"])
	_check("a finer tile of a clear part is green", got["status"] == 200 and _near(edge.get_pixel(128, 128), MapServer.GRASS, 0))

	# Where there is no tile: the plain green one.
	for missing: String in ["/4/0/0.png", "/3/9/9.png", "/5/0/0.png", "/9/160/192.png", "/23/1/1.png", "/0/0/0.png", "/4/-1/6.png"]:
		got = await _fetch(port, missing)
		_check("no tile at %s: the plain green one, 200" % missing, got["status"] == 200 and got["body"] == plain
				and got["headers"].get("content-type") == "image/png")
	var green := _picture(plain)
	_check("the plain tile is 256 x 256 of serve.py's green", plain.size() == 570 and green.get_size() == Vector2i(256, 256)
			and _near(green.get_pixel(0, 0), MapServer.GRASS, 0) and _near(green.get_pixel(255, 255), MapServer.GRASS, 0))

	# The real ones, and how long a tile takes to hand over.
	for path in real_paths:
		var file := MapServer.tile_file(_tiles, 4, 8, path.get_file().get_basename().to_int())
		got = await _fetch(port, path)
		var real_tile := _picture(got["body"])
		var as_packed := Image.load_from_file(file)
		var clear := as_packed.detect_alpha() != Image.ALPHA_NONE
		_check("a real tile (%s%s): its picture%s" % [file.get_extension(), ", clear in parts" if clear else "", " on the green" if clear else " to the last bit"],
				got["status"] == 200 and real_tile.detect_alpha() == Image.ALPHA_NONE and (clear or _apart(real_tile, as_packed) == 0),
				"%d bytes for the file's %d" % [got["body"].size(), FileAccess.get_file_as_bytes(file).size()])
	var took := Time.get_ticks_usec()
	for k in 50:
		server._tile(4, 7, 6)
	print("      (a WebP tile is made a PNG in %.1f ms)" % (float(Time.get_ticks_usec() - took) / 50000.0))

	# serve.py beside it, asked the same.
	await _beside_serve_py(port, real_paths)

	# What is not a tile's path.
	for bad: String in ["/", "/foo", "/4/5", "/4/5/6/7.png", "/a/b/c.png", "/4/5/x.png", "/4.0/5/6.png", "/../../etc/passwd"]:
		got = await _fetch(port, bad)
		_check("%s: 404" % bad, got["status"] == 404 and got["line"] == "HTTP/1.0 404 Not Found"
				and got["headers"].get("content-type") == "text/html;charset=utf-8" and got["headers"].get("connection") == "close"
				and got["body"].get_string_from_utf8().contains("Error code: 404") and got["closed"], got["line"])
	got = await _fetch(port, "/4/5/6.png", "POST")
	_check("POST: 501", got["status"] == 501 and got["body"].get_string_from_utf8().contains("Unsupported method ('POST')"), got["line"])
	got = await _fetch(port, "/4/5/6.png", "HEAD")
	_check("HEAD: 501, as serve.py", got["status"] == 501, got["line"])

	# A request in two pieces; a second one sent after the first on one
	# connection is not answered, the connection being closed.
	var slow: StreamPeerTCP = await _connect(port)
	slow.put_data("GET /4/5/6.png HT".to_ascii_buffer())
	await _seconds(0.3)
	slow.put_data("TP/1.1\r\nHost: x\r\n\r\n".to_ascii_buffer())
	got = await _read_all(slow)
	_check("a request that comes in two pieces", got["status"] == 200 and got["body"] == there)
	var twice: StreamPeerTCP = await _connect(port)
	twice.put_data("GET /4/5/6.png HTTP/1.1\r\nHost: x\r\n\r\n".to_ascii_buffer())
	got = await _read_all(twice)
	_check("one answer to a connection: exactly the tile, then closed", got["closed"] and got["body"] == there)

	# Several at once: all connected and asking before any is read.
	var peers: Array[StreamPeerTCP] = []
	for k in 12:
		var peer: StreamPeerTCP = await _connect(port)
		peers.append(peer)
	var idle: StreamPeerTCP = await _connect(port)
	for k in peers.size():
		peers[k].put_data(("GET /%d/%d/%d.png HTTP/1.1\r\n\r\n" % [6, 20 + k % 4, 24 + k / 4]).to_ascii_buffer())
	var all := true
	for k in peers.size():
		got = await _read_all(peers[k])
		all = all and got["status"] == 200 and _picture(got["body"]).get_size() == Vector2i(256, 256)
	_check("twelve connections at once, beside one that asks nothing", all)
	got = await _fetch(port, "/4/5/6.png")
	_check("and it still answers", got["body"] == there)

	# A second server on the port.
	var second: Node = MapServer.new()
	root.add_child(second)
	second.turn(true, port, _tiles)
	_check("a second server on the port: in use", second.state == MapServer.State.PORT_IN_USE and second.wanted, second.said())
	_check("and says so", second.said().contains("in use") and second.said().contains(str(port)))

	# Off: the port is closed.
	server.turn(false)
	_check("switched off", server.state == MapServer.State.OFF and not server.wanted and server._thread == null)
	var nobody: StreamPeerTCP = await _connect(port)
	_check("switched off, the port is closed", nobody == null)
	_check("the one that asked nothing was let go", (await _read_all(idle))["closed"])
	# The second one takes the port by itself within a few seconds.
	var until := Time.get_ticks_msec() + int(MapServer.TRY_AGAIN * 1000.0) + 2000
	while second.state != MapServer.State.RUNNING and Time.get_ticks_msec() < until:
		await process_frame
	got = await _fetch(port, "/4/5/6.png")
	_check("the second server takes the port once it is free", second.state == MapServer.State.RUNNING and got["body"] == there)
	second.turn(false)
	second.turn(true, port, _tiles)
	got = await _fetch(port, "/4/5/6.png")
	_check("off and on again", second.state == MapServer.State.RUNNING and got["body"] == there)
	second.turn(false)

	# No tiles.
	var empty := _tiles.path_join("none")
	DirAccess.make_dir_recursive_absolute(empty)
	server.turn(true, port, empty)
	_check("no tiles: not serving, and it says where it looked and how to make them", server.state == MapServer.State.NO_TILES
			and server.said().contains(empty) and server.said().contains("scripts/qgc-map.sh"), server.said())
	_check("no tiles: the port is not taken", (await _connect(port)) == null)
	# They are served once they are there.
	_save(_quarters(CORNERS, false), 2, 1, 1)
	DirAccess.rename_absolute(_tiles.path_join("2"), empty.path_join("2"))
	until = Time.get_ticks_msec() + int(MapServer.TRY_AGAIN * 1000.0) + 2000
	while server.state != MapServer.State.RUNNING and Time.get_ticks_msec() < until:
		await process_frame
	got = await _fetch(port, "/2/1/1.png")
	_check("tiles drawn meanwhile are served", server.state == MapServer.State.RUNNING and server.finest == 2 and got["status"] == 200)

	# What the start screen keeps.
	var was: bool = MapServer.saved_on()
	MapServer.keep_on(true)
	var kept: bool = MapServer.saved_on()
	MapServer.keep_on(false)
	_check("the switch is kept", kept and not MapServer.saved_on())
	MapServer.keep_on(was)

	# Leaving the tree stops it.
	server.queue_free()
	second.queue_free()
	await process_frame
	await process_frame
	_check("freed, the port is closed", (await _connect(port)) == null)
	_wipe(_tiles)
	print("%d failed" % _failed)
	quit(1 if _failed else 0)


## scripts/qgc/serve.py on the same folder, where there is python3 with
## Pillow: what it answers against what the game's server at `port` does.
func _beside_serve_py(port: int, real_paths: Array[String]) -> void:
	var script := ProjectSettings.globalize_path("res://").path_join("../scripts/qgc/serve.py").simplify_path()
	if not FileAccess.file_exists(script) or OS.execute("python3", ["-c", "import PIL.features, sys; sys.exit(0 if PIL.features.check('webp') else 1)"]) != 0:
		print("      (no scripts/qgc/serve.py, or no python3 with Pillow here: the look at the two servers side by side is left out)")
		return
	var its_port := 0
	var probe := TCPServer.new()
	for candidate in range(port + 1, port + 200):
		if probe.listen(candidate, "127.0.0.1") == OK:
			probe.stop()
			its_port = candidate
			break
	var pid := OS.create_process("python3", [script, _tiles, str(its_port)])
	var up: StreamPeerTCP = null
	var until := Time.get_ticks_msec() + 15000
	while up == null and Time.get_ticks_msec() < until:
		await _seconds(0.2)
		up = await _connect(its_port)
	_check("serve.py serves the same folder", pid > 0 and up != null, "port %d" % its_port)
	if up != null:
		up.disconnect_from_host()
		# What goes out as it is: the same bytes.
		for path: String in ["/4/5/6.png", "/4/6/6.png", "/3/1/1.png", "/4/0/0.png", "/9/160/192.png", "/23/1/1.png"]:
			var ours: Dictionary = await _fetch(port, path)
			var theirs: Dictionary = await _fetch(its_port, path)
			_check("both servers, %s: the same bytes" % path, ours["status"] == 200 and theirs["status"] == 200 and ours["body"] == theirs["body"]
					and ours["headers"].get("content-type") == theirs["headers"].get("content-type"))
		# A WebP tile: the same picture to the last bit.
		var whole: Array[String] = ["/4/7/6.png", "/4/7/5.png"]
		var made: Array[String] = ["/4/7/7.png", "/4/5/7.png"]
		for path in real_paths:
			var file := MapServer.tile_file(_tiles, 4, 8, path.get_file().get_basename().to_int())
			if Image.load_from_file(file).detect_alpha() == Image.ALPHA_NONE:
				whole.append(path)
			else:
				made.append(path)
		for path in whole:
			var ours: Dictionary = await _fetch(port, path)
			var theirs: Dictionary = await _fetch(its_port, path)
			var apart := _apart(_picture(ours["body"]), _picture(theirs["body"]))
			_check("both servers, %s: the same picture to the last bit" % path, theirs["status"] == 200 and theirs["headers"].get("content-type") == "image/png"
					and _picture(theirs["body"]).detect_alpha() == Image.ALPHA_NONE and apart == 0, "%d apart" % apart)
		# Laid on the green: the same to a step (the two round differently).
		for path in made:
			var ours: Dictionary = await _fetch(port, path)
			var theirs: Dictionary = await _fetch(its_port, path)
			var apart := _apart(_picture(ours["body"]), _picture(theirs["body"]))
			_check("both servers, %s: laid on the green alike" % path, theirs["status"] == 200 and apart <= 1, "%d apart" % apart)
		# Enlarged: the same but for how each enlarges (flat colour is the same).
		for path: String in ["/5/10/12.png", "/6/23/27.png", "/8/95/111.png", "/6/22/28.png"]:
			var ours: Dictionary = await _fetch(port, path)
			var theirs: Dictionary = await _fetch(its_port, path)
			var apart := _apart(_picture(ours["body"]), _picture(theirs["body"]))
			_check("both servers, %s: enlarged alike" % path, theirs["status"] == 200 and apart <= 1, "%d apart" % apart)
		for path: String in ["/", "/4/5", "/a/b/c.png"]:
			var ours: Dictionary = await _fetch(port, path)
			var theirs: Dictionary = await _fetch(its_port, path)
			_check("both servers, %s: %d" % [path, ours["status"]], ours["status"] == theirs["status"] and ours["body"] == theirs["body"])
	if pid > 0:
		OS.kill(pid)


## Remove the folder and all in it.
func _wipe(folder: String) -> void:
	if not DirAccess.dir_exists_absolute(folder):
		return
	for sub in DirAccess.get_directories_at(folder):
		_wipe(folder.path_join(sub))
	for file in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(file))
	DirAccess.remove_absolute(folder)
