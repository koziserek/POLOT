extends SceneTree
## The planes' flight modes in the game, headless and off the clock:
##   godot --headless --path godot -s tests/plane_modes_test.gd
## Each of the five planes is sent off its catapult on the flat field and
## flown by the '/' key through view only, angle and horizon: the readout
## names the mode, and banked over by hand in acro with the stick let go
## the plane comes level in angle and in horizon mode. (The key gave a
## plane acro and view only and nothing else.)
## Quits with 1 if a check failed.

const PLANES := ["plane", "wing", "glider", "tug", "aerobat"]

var _failed := 0


func _check(what: String, ok: bool, detail := "") -> void:
	print("%s  %s %s" % ["ok  " if ok else "FAIL", what, detail])
	if not ok:
		_failed += 1


func _initialize() -> void:
	_run.call_deferred()


func _press_slash(main: Node) -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_SLASH
	event.unicode = 47
	event.pressed = true
	main._unhandled_input(event)


## Banked to the right, degrees, as the levelling counts it.
func _bank(drone: Node3D) -> float:
	var up := drone.global_basis.inverse() * Vector3.UP
	return rad_to_deg(atan2(-up.x, up.y))


func _fly(drone: Node3D, seconds: float, throttle: float, roll: float, pitch: float) -> void:
	var t := 0.0
	while t < seconds:
		drone.set_sticks(throttle, roll, pitch, 0.0)
		drone.advance(0.1)
		t += 0.1
		await process_frame


func _run() -> void:
	for key: String in PLANES:
		var main: Node = (load("res://main.tscn") as PackedScene).instantiate()
		main.extra_args = PackedStringArray(["--map=res://maps/flat.tscn", "--drone=" + key])
		root.add_child(main)
		main.scripted = true
		var drone: Node3D = main.drone
		drone.set_manual_clock(true)
		drone.advance(0.05)
		await process_frame
		await process_frame
		_check("%s: it is the plane asked for, in acro" % key, drone.get_airframe() == key and drone.is_plane() and drone.get_flight_mode() == 0)
		# Armed with the throttle shut, as the arm switch wants it.
		drone.set_sticks(0.0, 0.0, 0.0, 0.0)
		drone.toggle_arm()
		await _fly(drone, 0.3, 0.0, 0.0, 0.0)
		_check("%s: armed" % key, drone.is_armed())
		# Off the catapult (the glider up its line) and away in angle
		# mode, the key pressed twice: view only, then angle.
		var throttle := 1.0
		drone.set_sticks(throttle, 0.0, 0.0, 0.0)
		drone.launch()
		_press_slash(main)
		_check("%s: '/' once is view only" % key, drone.get_flight_mode() == 1 and main._mode_label() == "VIEW ONLY", "(%s)" % main._mode_label())
		_press_slash(main)
		_check("%s: twice is angle" % key, drone.get_flight_mode() == 2 and main._mode_label() == "ANGLE", "(%s)" % main._mode_label())
		await _fly(drone, 12.0, throttle, 0.0, -0.3)
		var height := drone.global_position.y
		_check("%s: it climbed away level in angle mode" % key, height > 15.0 and absf(_bank(drone)) < 5.0, "(%.0f m up, banked %.1f)" % [height, _bank(drone)])
		for mode: int in [2, 3]:
			# Round to acro by the key, a roll to the right by hand,
			# and back to the mode.
			while drone.get_flight_mode() != 0:
				_press_slash(main)
			var t := 0.0
			while _bank(drone) < 50.0 and t < 3.0:
				drone.set_sticks(throttle, 0.6, 0.0, 0.0)
				drone.advance(0.02)
				t += 0.02
				await process_frame
			var banked := _bank(drone)
			while drone.get_flight_mode() != mode:
				_press_slash(main)
			var before := drone.global_position.y
			await _fly(drone, 4.0, throttle, 0.0, 0.0)
			_check("%s: banked %.0f degrees and let go in %s, it comes level" % [key, banked, main._mode_label().to_lower()],
					banked > 45.0 and absf(_bank(drone)) < 4.0 and drone.global_position.y > before - 15.0,
					"(banked %.1f, %.1f m lower)" % [_bank(drone), before - drone.global_position.y])
		_check("%s: the last was horizon" % key, main._mode_label() == "HORIZON")
		_press_slash(main)
		_check("%s: and round to acro again" % key, drone.get_flight_mode() == 0 and main._mode_label() == "")
		main.queue_free()
		await process_frame
		await process_frame
	quit(1 if _failed else 0)
