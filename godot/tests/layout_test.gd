extends SceneTree
## What is written over a flight, headless and off the clock:
##   godot --headless --path godot -s tests/layout_test.gd
## Nothing may lie over anything, whatever is shown together. A flight
## alone on the flat field with a race, then two players on a split screen:
## a race, a deathmatch, a tow. In each, every flight display (plain text,
## analog, digital, glass cockpit) with the sticks shown, the minimap small
## and large and a line of the radio's as long as they come, in flight and
## in the replay of the flight so far (F11); on a split screen with the
## settings lines too. Each thing says where it is (main.gd's `taken`, the
## display's notes of what it drew, split.gd's, the radio's) and no two of
## different kinds may meet. At 1920x1080 and, for the flight alone, in a
## window of 1280x720.
## With a window and `POLOT_LAYOUT_SHOTS=<folder>`, a still of each case
## goes there.
## Quits with 1 if a check failed.

const Settings := preload("res://settings.gd")
const Pilot := preload("res://tests/director_pilot.gd")
const STEP := 0.02
const DISPLAYS := ["text", "analog", "digital", "glass"]

var _failed := 0
var _shots := OS.get_environment("POLOT_LAYOUT_SHOTS")
var _case := ""
var _top: Node
var _flights: Array = []
var _radio: Node
var _looked := 0


func _check(what: String, ok: bool, detail := "") -> void:
	print("%s  %s %s" % ["ok  " if ok else "FAIL", what, detail])
	if not ok:
		_failed += 1


func _initialize() -> void:
	_run.call_deferred()


func _press(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	_top._unhandled_input(event)


## Everything on the screen now, in the window's pixels: [player, name,
## rectangle] each.
func _everything() -> Array:
	var all := []
	for flight: Node in _flights:
		var from := Vector2.ZERO
		if flight.player > 0:
			from = _top._screens[flight.player - 1].position
		for part: Array in flight.taken():
			all.append([flight.player, part[0], Rect2((part[1] as Rect2).position + from, (part[1] as Rect2).size)])
	if _top.has_method("taken") and not _top in _flights:
		for part: Array in _top.taken():
			all.append([0, part[0], part[1]])
	all.append([0, "radio", _radio.taken()])
	return all


## What lies over what: the pairs' names. Two things of one kind (the
## display's own parts, a match's own) are each other's business.
func _meeting() -> PackedStringArray:
	var all := _everything()
	var met := PackedStringArray()
	for i in all.size():
		for j in range(i + 1, all.size()):
			var a: Rect2 = all[i][2]
			var b: Rect2 = all[j][2]
			if all[i][0] == all[j][0] and String(all[i][1]).get_slice(":", 0) == String(all[j][1]).get_slice(":", 0):
				continue
			if a.has_area() and b.has_area() and a.grow(-1.0).intersects(b.grow(-1.0)):
				met.append("%s (player %d) %s over %s (player %d) %s" % [all[i][1], all[i][0], a, all[j][1], all[j][0], b])
	return met


## A few frames on, nothing lies over anything, and everything is on the
## screen.
func _look(what: String) -> void:
	for i in 6:
		await process_frame
	_looked += 1
	var met := _meeting()
	var window := Rect2(Vector2.ZERO, root.size).grow(1.0)
	var off := PackedStringArray()
	for part: Array in _everything():
		if (part[2] as Rect2).has_area() and not window.encloses(part[2]):
			off.append("%s %s" % [part[1], part[2]])
	_check("%s %s: nothing over anything, all of it on the screen" % [_case, what], met.is_empty() and off.is_empty(),
			"" if met.is_empty() and off.is_empty() else "\n      " + "\n      ".join(met + off))
	if _shots != "" and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(_shots.path_join("%s_%s.png" % [_case, what.replace(", ", "_").replace(" ", "_")]))


## Every display with the sticks, the minimap small and large and a line of
## the radio's.
func _every_display(when: String) -> void:
	var drawn := 0
	for mode in 4:
		for flight: Node in _flights:
			flight.osd.mode = mode
			flight._show_flight(true)
			flight.osd.noting = true
			flight.sticks_view.visible = true
		for size: String in ["small", "large"]:
			for flight: Node in _flights:
				flight.minimap.show_as(size)
			_radio.say("flight display: %s, a line of the radio's as long as they come in a flight" % _flights[0].osd.NAMES[mode])
			await _look("%s, %s, minimap %s" % [when, DISPLAYS[mode], size])
			if mode > 0:
				drawn += int(_flights[0].osd.taken().size() > 4)
	_check("%s %s: the displays said what they drew" % [_case, when], drawn == 6, "(%d of 6)" % drawn)


func _begin(which: String) -> void:
	_case = which
	Settings.ui_scale = 1.0
	Settings.from_menu = true
	Settings.map = "res://maps/flat.tscn"
	Settings.track = "first_laps"
	Settings.drone = "racer"
	Settings.drone2 = ""
	Settings.controller = "builtin"
	Settings.time = "golden"
	Settings.replay = {}
	Settings.tow = ""
	Settings.tow_two = ""
	Settings.versus = ""
	Settings.two_players = which != "alone"
	if which == "alone":
		_top = (load("res://main.tscn") as PackedScene).instantiate()
		root.add_child(_top)
		_flights = [_top]
	else:
		Settings.versus = which if which in ["race", "deathmatch"] else ""
		if which == "tow":
			Settings.tow_two = "tug,glider"
			Settings.tow_tug = "tug"
		_top = (load("res://split.tscn") as PackedScene).instantiate()
		root.add_child(_top)
		_flights = [_top.flights[0], _top.flights[1]]
	var drones := []
	for flight: Node in _flights:
		if which == "tow":
			flight.scripted = true
		else:
			Pilot.take(flight)
		if not flight.drone.is_riding_tow():
			drones.append(flight.drone)
			flight.drone.set_manual_clock(true)
		flight.drone.set_sticks(0.0, 0.0, 0.0, 0.0)
	for drone: Node in drones:
		drone.advance(0.1)
	await process_frame
	for flight: Node in _flights:
		flight.drone.toggle_arm()
	for i in 25:
		for drone: Node in drones:
			drone.advance(STEP)
		await process_frame
	var t := 0.0
	while t < 9.0:
		for flight: Node in _flights:
			if which == "tow":
				flight.drone.set_sticks(minf(1.0, t / 1.5), 0.0, 0.25 if t > 3.0 else 0.0, 0.0)
			else:
				Pilot.steer(flight)
		for drone: Node in drones:
			drone.advance(STEP)
		t += STEP
		await process_frame


func _end() -> void:
	_top.queue_free()
	for i in 6:
		await process_frame
	Settings.replay = {}


## One case from end to end.
func _whole(which: String) -> void:
	await _begin(which)
	await _every_display("in flight")
	if which != "alone":
		# The settings lines on half a screen (O), where they go on to the
		# next line.
		for flight: Node in _flights:
			flight.hud_info.visible = true
			flight.osd.mode = 2
		await _look("in flight, digital, minimap large, the settings lines")
		for flight: Node in _flights:
			flight.hud_info.visible = false
	_press(KEY_F11)
	for i in 10:
		await process_frame
	var replay: Node = _flights[0].replay
	_check("%s: F11 replays the flight so far" % which, replay != null and replay.running)
	if replay != null:
		replay.seek(replay.length() * 0.6)
		await _every_display("in a replay")
		if which != "alone":
			for flight: Node in _flights:
				flight.hud_info.visible = true
				flight.osd.mode = 2
			await _look("in a replay, digital, minimap large, the settings lines")
	await _end()


func _run() -> void:
	_radio = root.get_node("Radio")
	root.size = Vector2i(1920, 1080)
	for which: String in ["alone", "race", "deathmatch", "tow"]:
		await _whole(which)
	# A small window: the flight alone.
	root.size = Vector2i(1280, 720)
	await process_frame
	await _begin("alone")
	_case = "alone at 1280x720"
	await _every_display("in flight")
	await _end()
	_check("every case was looked at", _looked == 4 * 16 + 3 * 2 + 8, "(%d)" % _looked)
	print("layout: %s" % ("all good" if _failed == 0 else "%d FAILED" % _failed))
	quit(1 if _failed > 0 else 0)
