extends SceneTree
## Replays, headless and off the clock:
##   godot --headless --path godot -s tests/replay_test.gd
## A racer flown from the start screen's settings round the start of the
## "First laps" track on the flat field by the flight director's commands
## (director_pilot.gd), with a moment marked. Then the flight so far is
## watched from inside it (F11): the craft is where it was at the moments
## noted, time runs at the speed chosen, backwards too, stands when paused,
## a moment gone to and come back to is the same, the race reads as it
## did, and the flight underneath has not moved when the replay is left.
## The flight ended, its log is found among the recordings and shown again
## from the start screen's way in, without a new log being written. An old
## log (tests/data, written by 0.11) is read and can be replayed; a log
## from a map that is not here is refused in words; a kept copy is out of
## the tidying's sight; the path is exported.
## Quits with 1 if a check failed.

const Settings := preload("res://settings.gd")
const Pilot := preload("res://tests/director_pilot.gd")
## (Loaded once the game's own nodes are there: they name the radio.)
var Replay: GDScript
var Recordings: GDScript
const OLD_LOG := "res://tests/data/2026-12-20_10-00-00_flat_racer.csv"
const STEP := 0.02

var _failed := 0
var _main: Node
## The flight as it was flown: [the sim's clock, where the craft was].
var _flown := []


func _check(what: String, ok: bool, detail := "") -> void:
	print("%s  %s %s" % ["ok  " if ok else "FAIL", what, detail])
	if not ok:
		_failed += 1


func _initialize() -> void:
	_run.call_deferred()


func _fly(seconds: float, steer := true) -> void:
	for step in roundi(seconds / STEP):
		if steer:
			Pilot.steer(_main)
		_main.drone.advance(STEP)
		await process_frame
		if step % 5 == 0:
			_flown.append([_main.drone.get_sim_time(), _main.drone.global_transform])


func _press(code: Key, shift := false) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	event.shift_pressed = shift
	_main._unhandled_input(event)


## How far `a` is from `b`: [metres, degrees].
func _apart(a: Transform3D, b: Transform3D) -> Array:
	return [a.origin.distance_to(b.origin), rad_to_deg(a.basis.get_rotation_quaternion().angle_to(b.basis.get_rotation_quaternion()))]


## The worst the craft is from where it was flown, over the moments noted,
## with `clock` the sim's clock at the replay's start: [metres, degrees].
func _worst(replay: Node, clock: float) -> Array:
	var worst := [0.0, 0.0]
	for noted: Array in _flown:
		replay.seek(noted[0] - clock)
		var off := _apart(_main.drone.global_transform, noted[1])
		worst = [maxf(worst[0], off[0]), maxf(worst[1], off[1])]
	return worst


func _logs() -> int:
	return Drone.flight_logs_in(ProjectSettings.globalize_path(Settings.FLIGHTS_DIR)).x


func _run() -> void:
	Replay = load("res://replay.gd")
	Recordings = load("res://recordings.gd")
	_check("replay.gd and recordings.gd compile", Replay.can_instantiate() and Recordings.can_instantiate())
	# A flight as the start screen starts one: it is written down.
	Settings.from_menu = true
	Settings.map = "res://maps/flat.tscn"
	Settings.track = "first_laps"
	Settings.drone = "racer"
	Settings.time = "golden"
	Settings.wind_kmh = 7.0
	Settings.wind_from = 90.0
	Settings.controller = "builtin"
	Settings.tow = ""
	Settings.two_players = false
	Settings.replay = {}
	var logs_before := _logs()
	_main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(_main)
	var drone: Node3D = _main.drone
	var race: Node = _main.race
	Pilot.take(_main)
	drone.set_manual_clock(true)
	drone.set_sticks(0.0, 0.0, 0.0, 0.0)
	drone.advance(0.1)
	await process_frame
	_check("there is a course to fly", race != null)
	_press(KEY_F11)
	_check("nothing to replay before the first arming", _main.replay == null)
	drone.toggle_arm()
	await _fly(0.5, false)
	_flown.clear()
	var t := 0.0
	var marked := false
	while t < 60.0 and (race.lap < 1 or race.gates_in_lap < 2):
		await _fly(0.2)
		t += 0.2
		if not marked and t > 3.0:
			marked = true
			_check("a moment is marked", drone.mark_moment() == 1)
	_check("the craft flew through the start and two gates", race.lap == 1 and race.gates_in_lap >= 2, "(lap %d, gate %d, %.1f s)" % [race.lap, race.gates_in_lap, t])
	await _fly(1.0)
	var log: String = drone.get_flight_log_path()
	_check("the flight is being written down", log != "" and FileAccess.file_exists(log), log)

	# The flight so far, watched from inside it.
	var stood: Transform3D = drone.global_transform
	var clock: float = drone.get_sim_time()
	var raced := [race.lap, race.gates_in_lap, race.next, race.lap_time]
	var armed: bool = drone.is_armed()
	_press(KEY_F11)
	var replay: Node = _main.replay
	_check("F11 starts a replay of the flight so far", replay != null and replay.running and drone.is_showing())
	if replay == null or not replay.running:
		quit(1)
		return
	_check("from ten seconds before its end", absf(replay.time - (replay.length() - 10.0)) < 0.01, "(%.2f of %.2f s)" % [replay.time, replay.length()])
	_check("the whole flight is in it", absf(replay.length() - (clock - replay.recording.clock_at_start())) < 0.03,
			"(%.2f s, flown %.2f)" % [replay.length(), clock - replay.recording.clock_at_start()])
	var worst := _worst(replay, replay.recording.clock_at_start())
	_check("the craft is where it was, to centimetres and a degree", worst[0] < 0.03 and worst[1] < 1.0 and _flown.size() > 50,
			"(%d moments: at worst %.1f mm, %.3f deg)" % [_flown.size(), worst[0] * 1000.0, worst[1]])
	_check("the log has the attitude whole", replay.recording.exact_attitude())
	# Between two rows: between them.
	var a: Transform3D = replay.recording.pose_at(4.00)
	var b: Transform3D = replay.recording.pose_at(4.01)
	var between: Transform3D = replay.recording.pose_at(4.005)
	_check("between two rows the craft is between them", between.origin.distance_to(a.origin.lerp(b.origin, 0.5)) < 0.002
			and a.origin.distance_to(b.origin) > 0.001, "(%.1f mm apart)" % (a.origin.distance_to(b.origin) * 1000.0))

	# Time: at the speed chosen, backwards, and not at all.
	replay.seek(2.0)
	replay.paused = false
	replay.speed = 1.0
	for i in 5:
		replay.advance(0.1)
	_check("time runs as it was flown", absf(replay.time - 2.5) < 1e-6, "(%.3f)" % replay.time)
	_press(KEY_UP)
	for i in 5:
		replay.advance(0.1)
	_check("Up: twice as fast", replay.speed == 2.0 and absf(replay.time - 3.5) < 1e-6, "(%.3f)" % replay.time)
	_press(KEY_DOWN)
	_press(KEY_DOWN)
	_press(KEY_DOWN)
	_press(KEY_DOWN)
	replay.advance(0.4)
	_check("Down: to a quarter, and no slower", replay.speed == 0.25 and absf(replay.time - 3.6) < 1e-6, "(%.3f)" % replay.time)
	_press(KEY_R)
	replay.advance(0.4)
	_check("R: backwards", replay.speed == -0.25 and absf(replay.time - 3.5) < 1e-6, "(%.3f)" % replay.time)
	replay.speed = -4.0
	replay.advance(0.25)
	_check("backwards four times as fast", absf(replay.time - 2.5) < 1e-6, "(%.3f)" % replay.time)
	replay.advance(5.0)
	_check("backwards it stops at the start", replay.time == 0.0 and replay.paused)
	_press(KEY_R)
	replay.seek(2.5)
	var switch: bool = drone.get_arm_switch()
	_press(KEY_SPACE)
	replay.advance(0.5)
	_check("Space pauses: time stands", replay.paused and drone.is_paused() and absf(replay.time - 2.5) < 1e-6)
	_check("and does not touch the arm switch", drone.get_arm_switch() == switch)
	_press(KEY_RIGHT)
	_check("paused, Right steps a row on", absf(replay.time - 2.51) < 1e-6, "(%.3f)" % replay.time)
	_press(KEY_LEFT, true)
	_check("Shift+Left a second back", absf(replay.time - 1.51) < 1e-6, "(%.3f)" % replay.time)
	_press(KEY_SPACE)
	_press(KEY_RIGHT)
	_check("playing, Right jumps five seconds", not replay.paused and absf(replay.time - 6.51) < 1e-6, "(%.3f)" % replay.time)
	# Through the frames themselves: a second of the screen's time is two.
	replay.seek(1.0)
	replay.speed = 2.0
	var shown := [0.0]
	var count := func() -> void: shown[0] += root.get_process_delta_time()
	process_frame.connect(count)
	for i in 30:
		await process_frame
	process_frame.disconnect(count)
	_check("frame by frame it runs at the speed chosen", shown[0] > 0.0 and absf((replay.time - 1.0) / shown[0] - 2.0) < 0.3,
			"(%.3f s shown in %.3f s)" % [replay.time - 1.0, shown[0]])
	replay.speed = 1.0
	replay.paused = true

	# A moment gone to, left and come back to is the same.
	replay.seek(5.3371)
	var there: Transform3D = drone.global_transform
	var sticks: Vector4 = drone.get_sticks()
	var rotors: PackedFloat32Array = drone.get_rotor_speeds()
	replay.seek(1.2)
	_check("another moment is another place", drone.global_transform.origin.distance_to(there.origin) > 0.5)
	replay.seek(5.3371)
	_check("back at a moment, the same pose, sticks and rotors", drone.global_transform == there and drone.get_sticks() == sticks
			and drone.get_rotor_speeds() == rotors)
	_check("the rotors turn and the readout reads as flown", rotors.size() == 4 and rotors[0] > 100.0 and drone.get_velocity().length() > 0.5
			and drone.get_battery().x > 10.0 and drone.is_armed(), "(%d rad/s, %.1f m/s, %.1f V)" % [rotors[0], drone.get_velocity().length(), drone.get_battery().x])

	# The race, the marks, and what a map in the corner reads.
	replay.seek(0.0)
	_check("at the start the race has not begun", race.state == race.WAITING and race.lap == 0)
	replay.seek(replay.length())
	_check("at the end the race stands as it stood", race.lap == raced[0] and race.gates_in_lap == raced[1] and race.next == raced[2]
			and absf(race.lap_time - raced[3]) < 0.1, "(lap %d, gate %d, %.2f s against %.2f)" % [race.lap, race.gates_in_lap, race.lap_time, raced[3]])
	_check("the lap's start is on the time bar", replay.lap_times().size() == 1 and replay.lap_times()[0] > 0.0)
	replay.seek(replay.lap_times()[0] - 0.2)
	_check("just before it the race is still waiting", race.state == race.WAITING)
	_check("the marked moment is there", replay.marks().size() == 1 and absf(replay.marks()[0] - (3.2 + 0.5)) < 0.5, str(replay.marks()))
	replay.seek(0.0)
	_press(KEY_TAB)
	_check("Tab goes to it", absf(replay.time - replay.marks()[0]) < 1e-6)
	_check("the path is there for a map", replay.path().size() == replay.path_times().size() and replay.path().size() > 50
			and replay.place().distance_to(drone.global_position) < 1e-4 and root.get_tree().get_nodes_in_group("replay") == [replay])
	_press(KEY_C)
	_press(KEY_C)
	_press(KEY_C)
	_check("C goes round the views to a free camera", replay.view == replay.VIEW_FREE and root.get_camera_3d() == replay._free)
	_press(KEY_F1)
	_check("F1 shows the replay's keys", _main.help_layer != null and _main.help_layer.visible)
	_press(KEY_ESCAPE)
	_check("Esc closes the help first", not _main.help_layer.visible and _main.replay == replay)

	# The sim under it has stood still all the while.
	drone.advance(0.5)
	for i in 5:
		await process_frame
	_press(KEY_ESCAPE)
	await process_frame
	await process_frame
	_check("Esc leaves, back to the flight, paused", _main.replay == null and not drone.is_showing() and drone.is_paused())
	_check("the sim did not step during the replay", is_equal_approx(drone.get_sim_time(), clock) and drone.global_transform.is_equal_approx(stood),
			"(clock %.3f, was %.3f)" % [drone.get_sim_time(), clock])
	_check("the race and the arming are as they were", race.lap == raced[0] and race.gates_in_lap == raced[1] and race.next == raced[2]
			and is_equal_approx(race.lap_time, raced[3]) and drone.is_armed() == armed)
	drone.set_paused(false)
	await _fly(1.0)
	_check("the flight goes on from there", drone.get_sim_time() > clock + 0.9)

	# The flight over: among the recordings, and shown from the start screen.
	_main.queue_free()
	for i in 5:
		await process_frame
	var text := FileAccess.get_file_as_string(log)
	_check("the log says what was flown, and ends", text.begins_with("# POLOT flight log 2; map=res://maps/flat.tscn; craft=racer; time=golden; wind=7.0,90.0; track=first_laps;")
			and text.strip_edges().get_slice("\n", text.strip_edges().count("\n")).begins_with("# end; rows="), text.left(140))
	_check("one log was written", _logs() == logs_before + 1)
	var found: Array = Recordings.found()
	var facts: Dictionary = found[0] if not found.is_empty() else {}
	_check("it is the first of the recordings", facts.get("path", "") == log and facts["map"] == "res://maps/flat.tscn" and facts["craft"] == "racer"
			and facts["marks"] == 1 and absf(facts["length"] - (clock + 1.0 - 0.6)) < 1.0 and not facts["old"] and not facts["kept"], Recordings.line(facts) if not facts.is_empty() else "")
	Settings.map = "res://maps/valley.tscn"
	Settings.time = "default"
	_check("it can be replayed", Replay.begin(log, 2.0) == "" and Settings.replay.get("path", "") == log)
	_check("on its map, at its time of day, in its wind, on its track", Settings.map == "res://maps/flat.tscn" and Settings.time == "golden"
			and Settings.wind_kmh == 7.0 and Settings.wind_from == 90.0 and Settings.track == "first_laps" and Settings.drone == "racer")
	_main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(_main)
	drone = _main.drone
	replay = _main.replay
	_check("the main scene shows it instead of flying", replay != null and replay.running and drone.is_showing() and replay.back == "menu"
			and absf(replay.time - 2.0) < 1e-6)
	if replay == null or not replay.running:
		quit(1)
		return
	replay.paused = true
	worst = _worst(replay, replay.recording.clock_at_start())
	_check("the craft is where it was", worst[0] < 0.03 and worst[1] < 1.0, "(at worst %.1f mm, %.3f deg)" % [worst[0] * 1000.0, worst[1]])
	replay.paused = false
	replay.seek(1.0)
	for i in 30:
		await process_frame
	_check("it plays", replay.time > 1.05)
	_check("the track is laid again and the race is shown by the log", _main.race != null and _main.race.gates.size() == race_gates(log))
	replay.seek(replay.length())
	_check("with the lap begun at its end", _main.race.lap == 1 and _main.race.gates_in_lap >= 2)
	_check("no log is written of a replay", _logs() == logs_before + 1 and drone.get_flight_log_path() == "")
	drone.set_paused(true)
	drone.show_recording(false)
	await process_frame
	await process_frame
	_check("the sim never stepped", drone.get_sim_time() < 0.05, "(%.3f s)" % drone.get_sim_time())
	_main.queue_free()
	for i in 5:
		await process_frame
	Settings.replay = {}

	# A log from before logs said what was flown.
	var dir := OS.get_cache_dir().path_join("polot-replay-test-%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(dir)
	var old := dir.path_join(OLD_LOG.get_file())
	DirAccess.copy_absolute(ProjectSettings.globalize_path(OLD_LOG), old)
	var old_facts: Dictionary = Replay.facts(old)
	_check("an old log is known by its name", not old_facts.is_empty() and old_facts["old"] and old_facts["map"] == "res://maps/flat.tscn"
			and old_facts["craft"] == "racer" and old_facts["marks"] == 1 and absf(old_facts["length"] - 1.83) < 0.02 and old_facts["when"] == "2026-12-20 10:00:00",
			str(old_facts))
	var recording: RefCounted = FlightRecording.open(old)
	_check("and is read", recording.error() == "" and recording.rows() == 183 and not recording.exact_attitude() and recording.marks().size() == 1
			and recording.pose_at(1.8).origin.y > 0.5, "(%s, %d rows)" % [recording.error(), recording.rows()])
	_check("and can be replayed", Replay.begin(old) == "" and Settings.map == "res://maps/flat.tscn" and Settings.track == "classic")
	Settings.replay = {}

	# A map that is not here, and a file that is no log.
	var elsewhere := dir.path_join("elsewhere.csv")
	var moved := FileAccess.open(elsewhere, FileAccess.WRITE)
	moved.store_string(text.replace("map=res://maps/flat.tscn", "map=res://maps/bought_kit_level.tscn"))
	moved.close()
	Settings.map = "res://maps/valley.tscn"
	var why: String = Replay.begin(elsewhere)
	_check("a log from a map that is not here is refused in words", why.contains("Bought kit level") and why.contains("not in this build")
			and Settings.replay.is_empty() and Settings.map == "res://maps/valley.tscn", why)
	var other := dir.path_join("notes.csv")
	var notes := FileAccess.open(other, FileAccess.WRITE)
	notes.store_string("lap,time\n1,34.2\n")
	notes.close()
	_check("a file that is no flight log too", Replay.begin(other) != "" and Replay.facts(other).is_empty() and FlightRecording.open(other).error() != "")

	# A kept copy is where the tidying does not look; the path goes out as GPX.
	var kept := ProjectSettings.globalize_path(Replay.KEPT_DIR)
	DirAccess.make_dir_recursive_absolute(kept)
	DirAccess.copy_absolute(log, kept.path_join("my best.csv"))
	_check("a kept copy does not count among the logs tidied", _logs() == logs_before + 1)
	found = Recordings.found()
	var copies: Array = found.filter(func(f: Dictionary) -> bool: return f["kept"])
	_check("and is among the recordings", found.size() >= 2 and copies.size() == 1 and copies[0]["name"] == "my best")
	var gpx := dir.path_join("path.gpx")
	recording = FlightRecording.open(log)
	_check("the path is written as a GPX track", Recordings.write_gpx(recording, facts, gpx)
			and FileAccess.get_file_as_string(gpx).count("<trkpt lat=\"47.39") > 10, FileAccess.get_file_as_string(gpx).left(200).replace("\n", " "))
	var dialog: Variant = Recordings.new()
	_check("recordings.gd makes its dialog", dialog is PopupPanel)
	root.add_child(dialog)
	dialog.open(log)
	_check("which lists the recordings and has the one asked for chosen", dialog._list.item_count == found.size() and dialog._chosen.get("path", "") == log
			and dialog._timeline.marks.size() == 1 and dialog._timeline.laps.size() == 1 and dialog._path.square > 0.0)
	dialog._timeline.picked.emit(dialog._timeline.marks[0])
	_check("a marked moment picked is where its replay starts", absf(dialog._at - 3.5) < 0.5 and (dialog._at_said.text as String).contains("marked moment 1"), dialog._at_said.text)
	dialog._ask_remove()
	_check("Remove asks first, and nothing is gone", dialog._confirm.visible and not dialog._actions.visible and FileAccess.file_exists(log))
	dialog.hide()
	dialog.free()

	if _failed == 0:
		for file: String in [old, elsewhere, other, gpx, kept.path_join("my best.csv"), log]:
			DirAccess.remove_absolute(file)
		DirAccess.remove_absolute(dir)
	quit(1 if _failed else 0)


## How many pieces the course of the flight in `log` had: the most its race
## went on to, and one.
func race_gates(log: String) -> int:
	var most := 0
	for note: String in FlightRecording.open(log).notes():
		for word in note.split(" ", false):
			if word.begins_with("next="):
				most = maxi(most, int(word.get_slice("=", 1)))
	return maxi(most + 1, _main.race.gates.size() if most > 0 else 0)
