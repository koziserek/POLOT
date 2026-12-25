extends SceneTree
## Which joystick is flown with, the sticks' calibration and the keeping of
## flight logs, headless:
##   godot --headless --path godot -s tests/input_test.gd
## A joystick that only lies there is not the controller (the keyboard goes
## on flying), the one the pilot chose or moved is; a calibration is made
## from what the sticks said while they were moved, a calibrated device is
## read by it and an uncalibrated one bit for bit as it reports; of a
## made-up folder of flight logs the oldest go and the marked one stays; the
## start screen's controller page opens, calibrates and resets. Quits with 1
## if a check failed.

const Settings := preload("res://settings.gd")

var _failed := 0


func _check(what: String, ok: bool, detail := "") -> void:
	print("%s  %s %s" % ["ok  " if ok else "FAIL", what, detail])
	if not ok:
		_failed += 1


func _initialize() -> void:
	_run.call_deferred()


func _pad(id: int, name: String, known: bool, moved: bool) -> Dictionary:
	return {"id": id, "name": name, "known": known, "moved": moved}


func _choosing() -> void:
	var stray := [_pad(0, "Fancy Keyboard", false, false), _pad(1, "Gaming Mouse", true, false)]
	_check("devices that only lie there: none is the controller", Settings.pick_joypad(stray, "") == -1)
	var with_pad := stray + [_pad(2, "Pad", true, true)]
	_check("the one moved is", Settings.pick_joypad(with_pad, "") == 2)
	_check("the one chosen is, unmoved", Settings.pick_joypad(with_pad, "Gaming Mouse") == 1)
	_check("chosen but not plugged in: the one moved", Settings.pick_joypad(with_pad, "Radio") == 2)
	var both := [_pad(0, "Pad", true, true), _pad(1, "EdgeTX Radio", false, true)]
	_check("a radio before a gamepad", Settings.pick_joypad(both, "") == 1)
	_check("the one flown with is kept when another moves", Settings.pick_joypad(both, "", 0) == 0)
	_check("but not one that never moved", Settings.pick_joypad(stray + [_pad(2, "Pad", true, true)], "", 0) == 2)
	var rest := PackedFloat32Array([0.0, 0.02, -1.0, 0.3])
	_check("the same values for ever: not moved", not Settings.joypad_moved(rest, 0b10, rest, 0b10))
	_check("a little noise: not moved", not Settings.joypad_moved(rest, 0, PackedFloat32Array([0.05, -0.03, -0.95, 0.35]), 0))
	_check("a button let go: not moved", not Settings.joypad_moved(rest, 0b10, rest, 0))
	_check("a stick pushed: moved", Settings.joypad_moved(rest, 0, PackedFloat32Array([0.0, 0.02, -0.8, 0.3]), 0))
	_check("a button pressed: moved", Settings.joypad_moved(rest, 0b10, rest, 0b110))


func _near(a: PackedFloat32Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		if absf(a[i] - b[i]) > 1e-5:
			return false
	return true


func _calibration() -> void:
	# A pad's stick that rests a little off centre and wobbles; a radio's
	# stick, exact; a throttle stick left at the bottom; a switch not moved.
	var made: PackedFloat32Array = Settings.calibration_from(
			PackedFloat32Array([-0.8, -1.0, -0.95, -1.0]), PackedFloat32Array([0.9, 1.0, 0.97, -1.0]),
			PackedFloat32Array([0.1, 0.0, -0.95, -1.0]), PackedFloat32Array([0.02, 0.0, 0.0, 0.0]))
	_check("a calibration from what the sticks said", _near(made, [
			-0.8, 0.1, 0.9, 0.05,
			-1.0, 0.0, 1.0, 0.0,
			-0.95, 0.01, 0.97, 0.0,
			-1.0, 0.0, 1.0, 0.0]), str(made))
	_check("nothing moved: no calibration", Settings.calibration_from(
			PackedFloat32Array([0.0, -1.0]), PackedFloat32Array([0.3, -1.0]),
			PackedFloat32Array([0.1, -1.0]), PackedFloat32Array([0.0, 0.0])).is_empty())
	_check("the receiver's is kept under the name it is chosen by",
			Settings.calibration_name(Settings.RECEIVER_FLYING + " (link 100%)") == Settings.RECEIVER
			and Settings.calibration_name("Some Pad") == "Some Pad")

	# Through the device reader: a radio's channels, AETR.
	var drone: Object = ClassDB.instantiate("Drone")
	var channels := PackedFloat32Array([0.45, -0.123456789, -0.9, 1e-7, 1.0])
	drone.feed_joystick("Test Radio", false, channels, 0)
	var before: Vector4 = drone.get_mapped_sticks()
	_check("uncalibrated: as the device reports", before == Vector4((channels[2] + 1.0) * 0.5, channels[0], channels[1], channels[3]), str(before))
	# Another device's calibration changes nothing for this one.
	drone.set_calibration("Another Pad", PackedFloat32Array([-0.5, 0.0, 0.5, 0.1]))
	drone.feed_joystick("Test Radio", false, channels, 0)
	_check("another device's calibration leaves it bit for bit", drone.get_mapped_sticks() == before)
	# Its own: roll ends at 0.9, the throttle at -0.9 and 0.9.
	drone.set_calibration("Test Radio", PackedFloat32Array([-0.9, 0.0, 0.9, 0.0, -1.0, 0.0, 1.0, 0.0, -0.9, 0.0, 0.9, 0.0]))
	drone.feed_joystick("Test Radio", false, channels, 0)
	var after: Vector4 = drone.get_mapped_sticks()
	_check("calibrated: from end to end", absf(after.y - 0.5) < 1e-6 and after.x == 0.0 and after.z == before.z and after.w == before.w, str(after))
	_check("what the device says is shown as it reports", drone.get_raw_axes() == channels)
	# The mapping changed: the calibration stays.
	drone.set_input_map("", false, PackedInt32Array([2, 0, 1, 3]), PackedInt32Array([0, 0, 0, 0]), 0.0, 3, 4, -1, 0, 5)
	drone.feed_joystick("Test Radio", false, channels, 0)
	_check("it outlives a change of mapping", drone.get_mapped_sticks() == after)
	# Reset.
	drone.set_calibration("Test Radio", PackedFloat32Array())
	drone.feed_joystick("Test Radio", false, channels, 0)
	_check("reset: bit for bit as before", drone.get_mapped_sticks() == before)
	drone.free()


func _log(dir: String, name: String, age_s: int, mark: bool) -> void:
	var file := FileAccess.open(dir.path_join(name), FileAccess.WRITE)
	file.store_line("time_s,armed,mode,throttle,up_m,mark,controller")
	for i in 50:
		file.store_line("%.2f,1,acro,0.5,2.0,%d,built-in" % [i * 0.01, 1 if mark and i == 20 else 0])
	file.close()
	# (Older by its date, as the folder says.)
	OS.execute("touch", ["-d", "@%d" % (int(Time.get_unix_time_from_system()) - age_s), dir.path_join(name)])


func _logs() -> void:
	var dir := OS.get_cache_dir().path_join("polot-input-test-%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(dir)
	_log(dir, "a.csv", 0, false)
	_log(dir, "b.csv", 60, false)
	_log(dir, "c.csv", 120, true)
	_log(dir, "d.csv", 180, false)
	_log(dir, "e.csv", 240, false)
	var other := FileAccess.open(dir.path_join("mine.csv"), FileAccess.WRITE)
	other.store_line("lap,time")
	other.close()
	OS.execute("touch", ["-d", "@%d" % (int(Time.get_unix_time_from_system()) - 3600), dir.path_join("mine.csv")])
	_check("the logs are counted", Drone.flight_logs_in(dir).x == 6, str(Drone.flight_logs_in(dir)))
	Drone.tidy_flight_logs(dir, 0, 0)
	Drone.tidy_flight_logs(dir, 2, 0)
	var began := Time.get_ticks_msec()
	while DirAccess.get_files_at(dir).size() > 4 and Time.get_ticks_msec() - began < 3000:
		await process_frame
	var left := Array(DirAccess.get_files_at(dir))
	left.sort()
	_check("the oldest go; the marked one and what is no log stay", left == ["a.csv", "b.csv", "c.csv", "mine.csv"], str(left))
	for file: String in left:
		DirAccess.remove_absolute(dir.path_join(file))
	DirAccess.remove_absolute(dir)


func _frames(count: int) -> void:
	for k in count:
		await process_frame


func _page() -> void:
	var kept_map := Settings.input.duplicate(true)
	var kept_cal := Settings.calibrations.duplicate(true)
	var menu: Control = (load("res://menu.tscn") as PackedScene).instantiate()
	root.add_child(menu)
	await _frames(3)
	_check("the start screen says how many flight logs there are", menu._logs_said.text.contains("MB, in"), menu._logs_said.text)
	menu._open_pad()
	await _frames(2)
	_check("the controller page opens", menu._pad_dialog.visible)
	_check("no board is shown unless the receiver is chosen", not menu._pad_board.visible)
	# Calibrate: the sticks moved through their range, then let go.
	menu._calibrate()
	_check("calibrating", menu._cal_on)
	var name := "Test Pad"
	for step in 40:
		var turn := step / 40.0 * TAU * 2.0
		menu._calibrating(name, PackedFloat32Array([0.9 * cos(turn), 0.8 * sin(turn), -1.0]))
	# Let go: read once they have lain still long enough, not before.
	menu._calibrating(name, PackedFloat32Array([0.05, 0.0, -1.0]))
	menu._calibrating(name, PackedFloat32Array([0.05, 0.0, -1.0]))
	_check("not while they have only just come to rest", menu._cal_on)
	menu._cal_still_since -= menu.CAL_STILL_MS + 1
	menu._calibrating(name, PackedFloat32Array([0.05, 0.0, -1.0]))
	_check("it ends when the sticks lie still", not menu._cal_on)
	_check("and is kept for the device", Settings.calibrations.has(name) and _near(Settings.calibrations.get(name, PackedFloat32Array()),
			[-0.9, 0.05, 0.9, 0.0, -0.8, 0.0, 0.8, 0.0, -1.0, 0.0, 1.0, 0.0]), str(Settings.calibrations.get(name)))
	menu._pad_device.add_item(name)
	menu._pad_device.select(menu._pad_device.item_count - 1)
	menu._show_calibration("")
	_check("the page says so", menu._pad_calibrated.text == "calibrated: axes 1, 2", menu._pad_calibrated.text)
	menu._uncalibrate()
	menu._show_calibration("")
	_check("reset forgets it", not Settings.calibrations.has(name) and menu._pad_calibrated.text.contains("not calibrated"))
	# The receiver chosen: its board is asked for.
	menu._pad_device.add_item(Settings.RECEIVER)
	menu._pad_device.select(menu._pad_device.item_count - 1)
	menu._pad_changed()
	_check("with the receiver chosen the board is shown", menu._pad_board.visible and menu._pad_board.item_count >= 1)
	menu._pad_dialog.hide()
	Settings.input = kept_map
	Settings.calibrations = kept_cal
	menu.queue_free()
	await _frames(2)


func _run() -> void:
	_choosing()
	_calibration()
	await _logs()
	await _page()
	quit(1 if _failed else 0)
