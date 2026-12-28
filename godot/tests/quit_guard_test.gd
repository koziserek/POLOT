extends SceneTree
## What is on disk when the game has quit and the engine goes no further,
## headless:
##   godot --headless --path godot -s tests/quit_guard_test.gd
## Godot's Wayland display driver can wait for ever as it closes, after the
## game has shut down (polot_runtime::quit_guard). The library then wakes
## the engine's thread, and as the last resort ends the program. Here the
## game is run in processes of its own (tests/quit_flight.gd), in a data
## folder of their own: a flight alone and a tow of two craft, each quit in
## the middle with its log open, once as ever and once with
## POLOT_QUIT_GUARD=stuck, by which the engine stays where the Wayland
## fault leaves it and the last resort ends the program. Either way the
## program ends with 0, the log is whole to its last line, and the settings
## are as they were saved; only the ended one says what was done to it.
## And the other way Godot 4.7 does not end, on any display: quit while its
## worker threads still have low-priority work queued (the renderer's, on a
## map drawn for the first time). The library waits for that work first;
## with POLOT_QUIT_GUARD=off the program is seen never to end.
## Linux only, as the guard is. Quits with 1 if a check failed.

var _failed := 0


func _check(what: String, ok: bool, detail := "") -> void:
	print("%s  %s %s" % ["ok  " if ok else "FAIL", what, detail])
	if not ok:
		_failed += 1


func _initialize() -> void:
	_run.call_deferred()


## The game quit in the middle of a flight of `kind`, in the data folder
## `data`, with POLOT_QUIT_GUARD as `guard`: [how it ended, what it said,
## its log, its settings].
func _quit(kind: String, guard: String, data: String) -> Array:
	OS.set_environment("XDG_DATA_HOME", data)
	OS.set_environment("POLOT_QUIT_GUARD", guard)
	var said := []
	var code := OS.execute(OS.get_executable_path(), ["--headless", "--audio-driver", "Dummy", "--path",
			ProjectSettings.globalize_path("res://"), "-s", "tests/quit_flight.gd", "--", "--kind=" + kind], said, true)
	var user := data.path_join("godot/app_userdata/POLOT")
	var log := FileAccess.get_file_as_string(user.path_join("quit_flight.txt")).strip_edges()
	return [code, "\n".join(said), FileAccess.get_file_as_string(log) if log != "" else "", FileAccess.get_file_as_string(user.path_join("settings.cfg"))]


## The game quit with background work queued (tests/quit_backlog.gd), with
## POLOT_QUIT_GUARD as `guard`: [how it ended (-1: it had not after ten
## seconds, and was killed), what it said, how long it took (ms)].
func _backlog(guard: String) -> Array:
	OS.set_environment("POLOT_QUIT_GUARD", guard)
	var began := Time.get_ticks_msec()
	var run := OS.execute_with_pipe(OS.get_executable_path(), ["--headless", "--audio-driver", "Dummy", "--path",
			ProjectSettings.globalize_path("res://"), "-s", "tests/quit_backlog.gd"], false)
	var pid: int = run["pid"]
	while OS.is_process_running(pid) and Time.get_ticks_msec() - began < 10000:
		OS.delay_msec(50)
	var took := Time.get_ticks_msec() - began
	var code := -1
	if OS.is_process_running(pid):
		OS.kill(pid)
	else:
		code = OS.get_process_exit_code(pid)
	var said := (run["stderr"] as FileAccess).get_as_text() + (run["stdio"] as FileAccess).get_as_text()
	return [code, said, took]


## How many rows a log has, by its last line; -1 if it has no such line.
func _rows(log: String) -> int:
	var last := log.strip_edges().get_slice("\n", log.strip_edges().get_slice_count("\n") - 1)
	if not log.ends_with("\n") or not last.begins_with("# end; rows="):
		return -1
	return int(last.trim_prefix("# end; rows="))


func _remove(dir: String) -> void:
	for name in DirAccess.get_directories_at(dir):
		_remove(dir.path_join(name))
	for name in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(name))
	DirAccess.remove_absolute(dir)


func _run() -> void:
	if OS.get_name() != "Linux":
		print("skipped: the quit guard is for Linux, where Godot's Wayland driver is")
		quit(0)
		return
	var kept := {}
	for name: String in ["XDG_DATA_HOME", "POLOT_QUIT_GUARD"]:
		kept[name] = OS.get_environment(name) if OS.has_environment(name) else null
	var data := OS.get_cache_dir().path_join("polot-quit-guard-test-%d" % OS.get_process_id())
	for kind: String in ["one", "two"]:
		var what := "a flight alone" if kind == "one" else "a tow of two craft"
		var as_ever := _quit(kind, "", data.path_join(kind))
		var ended := _quit(kind, "stuck", data.path_join(kind + "-stuck"))
		_check("%s, quit as ever: ends with 0 and says nothing of a guard" % what, as_ever[0] == 0 and not (as_ever[1] as String).contains("POLOT: still running"), "(%d)" % as_ever[0])
		_check("%s: its log is whole" % what, _rows(as_ever[2]) > 50, "rows=%d" % _rows(as_ever[2]))
		_check("%s, the engine stuck after the game shut down: ended with 0, and said so" % what, ended[0] == 0 and (ended[1] as String).contains("POLOT: still running"), "(%d)" % ended[0])
		# (A tow's programs fly on the clock: its rows are not the same number twice.)
		_check("%s, ended: its log is as whole as the other" % what, _rows(ended[2]) > 50, "rows=%d against %d" % [_rows(ended[2]), _rows(as_ever[2])])
		_check("%s, ended: the settings are what was saved" % what, ended[3] != "" and ended[3] == as_ever[3] and (ended[3] as String).contains("[flight]"))
	# The other way Godot does not end: closed with background work queued.
	var waited := _backlog("say")
	_check("quit with the engine's background work queued: ends with 0, having waited for it",
			waited[0] == 0 and (waited[1] as String).contains("POLOT: waited "), "(%d) in %d ms" % [waited[0], waited[2]])
	var left := _backlog("off")
	_check("the same with the guard off: Godot never ends (when this fails, Godot has been mended and the wait can go)",
			left[0] == -1, "(%d) in %d ms" % [left[0], left[2]])
	for name: String in kept:
		if kept[name] == null:
			OS.unset_environment(name)
		else:
			OS.set_environment(name, kept[name])
	_remove(data)
	quit(1 if _failed > 0 else 0)
