extends SceneTree
## The flight log, headless:
##   godot --headless --path godot -s tests/flight_log_test.gd
## A drone armed and flown for two seconds with its flight written down,
## a moment marked: the file is there, with its header, a row every 10 ms
## from the arming on, the mark in its column and the controller in the last,
## and the lines that are not rows (what was flown, a note, the end). Also that main.gd
## (which starts the log and marks on full stop) still compiles. Quits with 1 if a
## check failed.

var _failed := 0


func _check(what: String, ok: bool, detail := "") -> void:
	print("%s  %s %s" % ["ok  " if ok else "FAIL", what, detail])
	if not ok:
		_failed += 1


func _initialize() -> void:
	_run.call_deferred()


func _seconds(s: float) -> void:
	await create_timer(s).timeout


func _run() -> void:
	_check("main.gd compiles", (load("res://main.gd") as GDScript).can_instantiate())
	var stem := OS.get_cache_dir().path_join("polot-flight-log-test-%d" % OS.get_process_id())
	var drone: Node3D = ClassDB.instantiate("Drone")
	drone.set_flight_log_about("map=res://maps/nowhere.tscn; craft=racer")
	drone.start_flight_log(stem)
	root.add_child(drone)
	await _seconds(0.3)
	_check("no file before arming", not FileAccess.file_exists(stem + ".csv"))
	drone.set_sticks(0.0, 0.0, 0.0, 0.0)
	drone.toggle_arm()
	await _seconds(0.2)
	drone.set_sticks(0.6, 0.0, 0.0, 0.0)
	await _seconds(1.0)
	drone.note_in_flight_log("race lap=1")
	var mark: int = drone.mark_moment()
	_check("the first mark is number 1", mark == 1)
	await _seconds(1.0)
	_check("the log is where it was asked for", drone.get_flight_log_path() == stem + ".csv", drone.get_flight_log_path())
	drone.stop_flight_log()
	var text := FileAccess.get_file_as_string(stem + ".csv")
	var all := text.strip_edges().split("\n")
	# Lines that begin with # are not rows: the first says what the file is
	# (and, from the game, what was flown), the last that it was closed.
	_check("what it is first", all.size() > 0 and all[0] == "# POLOT flight log 2; map=res://maps/nowhere.tscn; craft=racer", all[0])
	_check("how much there is last", all[all.size() - 1].begins_with("# end; rows=") and all[all.size() - 1].ends_with("; marks=1; race lap=1"), all[all.size() - 1])
	var lines := PackedStringArray()
	for line in all:
		if not line.begins_with("#"):
			lines.append(line)
	_check("a note is on a line of its own", all.size() == lines.size() + 3 and all.has("# race lap=1"))
	_check("the header next", lines.size() > 0 and all[1] == lines[0] and lines[0].begins_with("time_s,armed,mode,") and lines[0].ends_with(",on_ground,mark,controller"))
	var rows := lines.size() - 1
	# About 2.2 s armed, at 100 rows a second.
	_check("a row every 10 ms", rows > 180 and rows < 260, "(%d rows)" % rows)
	var marked := []
	var columns := lines[0].split(",").size()
	var ragged := 0
	for i in range(1, lines.size()):
		var cells := lines[i].split(",")
		ragged += int(cells.size() != columns)
		if cells[cells.size() - 2] != "0":
			marked.append(cells[cells.size() - 2])
	_check("every row has every column", ragged == 0)
	_check("every row names the controller", lines[1].ends_with(",built-in"))
	_check("the mark is in the file once", marked == ["1"], str(marked))
	var climbed := float(lines[lines.size() - 1].split(",")[9]) - float(lines[1].split(",")[9])
	_check("the flight is in it: the craft climbed", climbed > 0.5, "(%.1f m)" % climbed)
	drone.queue_free()
	if _failed == 0:
		DirAccess.remove_absolute(stem + ".csv")
	quit(1 if _failed else 0)
