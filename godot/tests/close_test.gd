extends SceneTree
## What is on disk when the window is closed by its close button, headless:
##   godot --headless --path godot -s tests/close_test.gd
## The start screen writes down what was set on it when its window is asked
## to close, as it does on Escape: the wind, the time of day and the drone
## chosen on the screen, and what a dialog had set. A start screen that has
## read no settings (a start straight into a flight) writes none over those
## that are there. In a flight everything the pilot changes is written the
## moment it is changed (the camera's tilt, the size of the text, the flight
## display, the minimap), so a close request finds it there already. The
## tree then quits by itself. And a game that has ended leaves nothing of
## its own behind for the engine to complain of (run with --verbose).
## Quits with 1 if a check failed.

const Settings := preload("res://settings.gd")
const Daylight := preload("res://maps/daylight.gd")

var _failed := 0


func _check(what: String, ok: bool, detail := "") -> void:
	print("%s  %s %s" % ["ok  " if ok else "FAIL", what, detail])
	if not ok:
		_failed += 1


func _initialize() -> void:
	_run.call_deferred()


func _frames(count: int) -> void:
	for k in count:
		await process_frame


## What the settings file says of `key`.
func _saved(key: String, section := "flight") -> Variant:
	var file := ConfigFile.new()
	file.load(Settings.FILE)
	return file.get_value(section, key, null)


## The window asked to close, as the display server asks it, without the
## quit that follows (the test goes on).
func _ask_to_close() -> void:
	root.propagate_notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)


func _run() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.FILE))
	Settings.from_menu = false
	var menu: Control = (load("res://menu.tscn") as PackedScene).instantiate()
	root.add_child(menu)
	await _frames(3)
	_check("nothing is written before anything is asked", not FileAccess.file_exists(Settings.FILE))
	# Set on the screen, and in a dialog.
	menu._wind.value = 17.0
	menu._time.select(Daylight.TIMES.find("golden"))
	menu._drone.select(Settings.DRONES.keys().find("whoop"))
	menu._drone.item_selected.emit(menu._drone.selected)
	Settings.logs_keep = Settings.LOGS_KEEP.keys()[1]
	await _frames(2)
	_ask_to_close()
	_check("the start screen's close button keeps the wind", _saved("wind_kmh") == 17.0, str(_saved("wind_kmh")))
	_check("and the time of day", _saved("time") == "golden", str(_saved("time")))
	_check("and the drone", _saved("drone") == "whoop", str(_saved("drone")))
	_check("and what a dialog set", _saved("logs_keep") == Settings.LOGS_KEEP.keys()[1], str(_saved("logs_keep")))
	# Escape keeps the same (its quit is the tree's last frame: seen at the end).
	menu._wind.value = 23.0
	menu.keep_all()
	_check("Escape keeps what is on the screen too", _saved("wind_kmh") == 23.0, str(_saved("wind_kmh")))
	menu.free()

	# A start screen that never read the settings leaves them be.
	var bare: Control = (load("res://menu.gd") as GDScript).new()
	Settings.wind_kmh = 55.0
	bare.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	_check("a start screen that read no settings writes none", _saved("wind_kmh") == 23.0, str(_saved("wind_kmh")))
	bare.free()

	# In a flight.
	Settings.load_saved()
	Settings.from_menu = true
	Settings.map = "res://maps/flat.tscn"
	Settings.drone = "racer"
	Settings.track = ""
	Settings.tow = ""
	Settings.controller = "builtin"
	Settings.replay = {}
	Settings.two_players = false
	Settings.camera_tilt = 20.0
	var main: Node = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	main.scripted = true
	await _frames(3)
	main._tilt_camera(5.0)
	var size := Settings.change_text_scale(1)
	main.minimap.shown = "small"
	for key: Key in [KEY_Y]:
		for pressed: bool in [true, false]:
			var event := InputEventKey.new()
			event.keycode = key
			event.physical_keycode = key
			event.pressed = pressed
			Input.parse_input_event(event)
		await _frames(2)
	var hud := ConfigFile.new()
	hud.load(main.HUD_FILE)
	var style: int = hud.get_value("hud", "style", -1)
	_ask_to_close()
	await _frames(1)
	hud.load(main.HUD_FILE)
	_check("a flight's close button finds the camera's tilt written", _saved("camera_tilt") == 25.0, str(_saved("camera_tilt")))
	_check("and the size of the text", _saved("ui_scale") == size, str(_saved("ui_scale")))
	_check("and the flight display chosen", style == main.osd.mode and hud.get_value("hud", "style", -1) == style, "%d, shown %d" % [style, main.osd.mode])
	_check("and the wind the start screen had", _saved("wind_kmh") == 23.0, str(_saved("wind_kmh")))
	var hud_file: String = main.HUD_FILE
	main.free()
	# (The tests after this one find the data folder as this one found it.)
	for file: String in [Settings.FILE, hud_file]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(file))
	# What the engine finds left over when the game has ended, in a process
	# of its own: nothing (a minimap's picture asked for and never shown
	# used to be, on the maps that have one).
	var said := []
	var code := OS.execute(OS.get_executable_path(), ["--headless", "--verbose", "--audio-driver", "Dummy", "--path",
			ProjectSettings.globalize_path("res://"), "--quit-after", "10", "--", "--map=valley"], said, true)
	_check("a flight over the valley ends with nothing left over", code == 0 and not "leaked at exit" in "\n".join(said)
			and not "Leaked instance" in "\n".join(said), "ended with %d" % code)
	if _failed > 0:
		quit(1)
		return
	# Asked to close for real: the tree quits by itself, and nothing here
	# runs again.
	root.close_requested.emit()
	await _frames(3)
	print("FAIL  the tree did not quit on a close request")
	quit(1)
