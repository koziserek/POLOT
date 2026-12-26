extends SceneTree
## Run by quit_guard_test.gd in a process of its own, never by itself: a
## flight as the start screen starts it, written down, and the game quit in
## the middle of it with the log still open.
##   -- --kind=one   a racer alone, armed and climbing: a flight log
##   -- --kind=two   a tow watched, tug and glider: one log of both
## The settings are saved first, as the start screen saves them, and where
## the log is goes to `user://quit_flight.txt` (what is printed may never
## leave a process that is ended).

const Settings := preload("res://settings.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var kind := "one"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--kind="):
			kind = arg.trim_prefix("--kind=")
	Settings.from_menu = true
	Settings.map = "res://maps/flat.tscn"
	Settings.track = ""
	Settings.drone = "racer"
	Settings.drone2 = ""
	Settings.time = "golden"
	Settings.wind_kmh = 0.0
	Settings.controller = "builtin"
	Settings.tow = "watch" if kind == "two" else ""
	Settings.tow_two = ""
	Settings.tow_tug = "tug"
	Settings.two_players = false
	Settings.versus = ""
	Settings.replay = {}
	Settings.save()
	var main: Node = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	main.scripted = true
	var drone: Node3D = main.drone
	drone.set_manual_clock(true)
	if kind == "one":
		drone.set_sticks(0.0, 0.0, 0.0, 0.0)
		drone.toggle_arm()
		drone.advance(0.2)
		await process_frame
		drone.set_sticks(0.6, 0.0, 0.0, 0.0)
	for i in 100:
		drone.advance(0.02)
		await process_frame
	var log: String = main.pair_log.path() if main.pair_log else drone.get_flight_log_path()
	var note := FileAccess.open("user://quit_flight.txt", FileAccess.WRITE)
	note.store_line(log)
	note.close()
	# As Q in a flight not from the start screen does it: nothing closed by hand.
	quit()
