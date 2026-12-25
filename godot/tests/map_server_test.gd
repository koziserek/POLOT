extends SceneTree
## The map server for QGroundControl (map_server.gd), headless:
##   godot --headless --path godot -s tests/map_server_test.gd
## A small folder of tiles at two zooms is made among the game's own files
## and served on a free port: a tile there comes back byte for byte, a finer
## zoom is the right quarter enlarged, a missing tile is the plain green
## one, a clear edge is laid on the green, a bad path is a 404; each answer
## closes its connection, several are answered at once; switching off
## closes the port, and a second server on a port in use says so.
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


func _save(picture: Image, zoom: int, x: int, y: int) -> void:
	var folder := _tiles.path_join("%d/%d" % [zoom, x])
	DirAccess.make_dir_recursive_absolute(folder)
	picture.save_png(folder.path_join("%d.png" % y))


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
	var again: Dictionary = await _fetch(port, "/6/21/24.png")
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


## Remove the folder and all in it.
func _wipe(folder: String) -> void:
	if not DirAccess.dir_exists_absolute(folder):
		return
	for sub in DirAccess.get_directories_at(folder):
		_wipe(folder.path_join(sub))
	for file in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(file))
	DirAccess.remove_absolute(folder)
