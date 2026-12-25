extends SceneTree
## Flights of two craft, written down as one log and shown again, headless
## and off the clock:
##   godot --headless --path godot -s tests/pair_log_test.gd
## As the start screen starts them: a tow flown alone (its programs fly,
## the pilot marks a moment, goes over to the glider and lets the line go),
## a tow with two pilots on the split screen, a deathmatch to two kills, a
## race of one lap and the start of a chase. Each writes one log of both craft (pair_log.gd) and
## no flight log of either. Watched from inside the flight (F11: a tow
## alone on its one screen, the others over both halves) and again from
## the start screen's way in, both craft are where they were at the
## moments noted on the one clock, the line is there until it was let go
## and not after, the match's life and kills are what they were, also
## after going back over a kill; the flight underneath goes on afterwards.
## Two players flying on the clock show how far apart the two craft's
## clocks are. The recordings list each flight once, a pair cut short is
## read, one whose map or craft is not here is refused in words, and
## Remove takes all of it.
## Quits with 1 if a check failed.

const Settings := preload("res://settings.gd")
const Pilot := preload("res://tests/director_pilot.gd")
var Replay: GDScript
var Recordings: GDScript
## Sim seconds a frame.
const STEP := 0.05
## How far apart the two craft's clocks may be on a split screen, s.
const SKEW := 0.002

var _failed := 0
var _main: Node
var _split: Node
var _one: Node
var _two: Node
## The flight as it was flown: [the pair's clock, where craft 1 was, where
## craft 2 was, and whatever else was noted].
var _flown := []
## The logs written, by kind.
var _logs_written := {}


func _check(what: String, ok: bool, detail := "") -> void:
	print("%s  %s %s" % ["ok  " if ok else "FAIL", what, detail])
	if not ok:
		_failed += 1


func _initialize() -> void:
	_run.call_deferred()


func _press(code: Key, to: Node) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	to._unhandled_input(event)


func _logs() -> int:
	return Drone.flight_logs_in(ProjectSettings.globalize_path(Settings.FLIGHTS_DIR)).x


func _frames(count: int) -> void:
	for i in count:
		await process_frame


## The start screen's settings for a flight on the flat field.
func _settings() -> void:
	Settings.from_menu = true
	Settings.map = "res://maps/flat.tscn"
	Settings.track = ""
	Settings.drone = "racer"
	Settings.drone2 = ""
	Settings.time = "golden"
	Settings.wind_kmh = 0.0
	Settings.wind_from = 270.0
	Settings.controller = "builtin"
	Settings.tow = ""
	Settings.tow_two = ""
	Settings.tow_tug = "tug"
	Settings.tow_height = 150.0
	Settings.two_players = false
	Settings.versus = ""
	Settings.replay = {}


## The worst the two craft (`craft`, a function of which) are from where
## they were flown, over the moments noted that the replay has, m.
func _worst(replay: Node, craft: Callable) -> float:
	var worst := 0.0
	var start: float = replay.pair.clock_at_start()
	for noted: Array in _flown:
		# (The flight so far ends with its last row, a hundredth of a
		# second before now at the most.)
		if noted[0] < start or noted[0] - start > replay.length():
			continue
		replay.seek(noted[0] - start)
		for which in 2:
			worst = maxf(worst, (craft.call(which) as Vector3).distance_to((noted[1 + which] as Transform3D).origin))
	return worst


## Two players on the split screen as the start screen starts them.
func _start_split() -> void:
	Settings.two_players = true
	_split = (load("res://split.tscn") as PackedScene).instantiate()
	root.add_child(_split)
	_one = _split.flights[0]
	_two = _split.flights[1]
	for flight: Node in [_one, _two]:
		flight.scripted = true
		flight.drone.set_manual_clock(true)
		flight.drone.set_sticks(0.0, 0.0, 0.0, 0.0)
	_flown.clear()


## Both players' craft fly on by `seconds`; every frame is noted, but the
## first: a frame begins before the nodes have seen what was flown since
## the one before, so that only from the second on is what is noted here
## of the moment the clock says.
func _fly_two(seconds: float, step := 0.02, also := Callable()) -> void:
	for i in roundi(seconds / step):
		if also.is_valid():
			also.call()
		_one.drone.advance(step)
		if not _two.drone.is_riding_tow():
			_two.drone.advance(step)
		await process_frame
		var noted := [_split.pair_log.clock(), _one.drone.global_transform, _two.drone.global_transform]
		if _split.versus:
			noted.append_array([_split.versus.life.duplicate(), _split.versus.kills.duplicate(), _split.versus.dead.duplicate()])
		if i > 0:
			_flown.append(noted)


## Leave the flight; the log it wrote, closed.
func _end(kind: String, flight: Node, log: String) -> String:
	flight.queue_free()
	await _frames(5)
	_logs_written[kind] = log
	return FileAccess.get_file_as_string(log)


func _run() -> void:
	Replay = load("res://replay.gd")
	Recordings = load("res://recordings.gd")
	_check("the scripts compile", Replay.can_instantiate() and Recordings.can_instantiate() and (load("res://pair_log.gd") as GDScript).can_instantiate())
	var logs_before := _logs()
	await _tow_alone()
	await _tow_of_two()
	await _deathmatch()
	await _race()
	await _chase()
	await _on_the_clock()
	_check("six flights of two craft: six logs, one each", _logs() == logs_before + 6 and _logs_written.size() == 6, "(%d more)" % (_logs() - logs_before))
	await _recordings(logs_before)
	if _failed == 0:
		for log: String in _logs_written.values():
			DirAccess.remove_absolute(log)
	quit(1 if _failed else 0)


# --- A tow flown alone ---------------------------------------------------------

func _tow_alone() -> void:
	_settings()
	Settings.tow = "watch"
	_main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(_main)
	_main.scripted = true
	var drone: Node3D = _main.drone
	var tow: Node3D = _main.tow
	_check("a tow from the start screen is written as one log of two craft", tow != null and _main.pair_log != null and drone.get_flight_log_path() == "")
	if tow == null or _main.pair_log == null:
		quit(1)
		return
	var log: String = _main.pair_log.path()
	_check("named as a pair, in the flights folder", log.get_file().contains("_flat_pair-tow") and log.get_base_dir() == ProjectSettings.globalize_path(Settings.FLIGHTS_DIR), log)
	drone.set_manual_clock(true)
	drone.advance(STEP)
	await _frames(2)
	_flown.clear()
	var tug: Node3D = tow.models["tug"]
	var glider: Node3D = tow.models["glider"]
	var t := 0.0
	var marked_at := -1.0
	var over_at := -1.0
	var let_go_at := -1.0
	while t < 120.0 and (let_go_at < 0.0 or t < let_go_at + 4.0):
		drone.advance(STEP)
		t += STEP
		await process_frame
		# (Not the first frame: see `_fly_two`.)
		if t > 1.5 * STEP:
			_flown.append([_main.pair_log.clock(), tug.global_transform, glider.global_transform])
		if marked_at < 0.0 and glider.global_position.y > 10.0:
			marked_at = _main.pair_log.clock()
			_check("the pilot marks a moment", drone.mark_moment() == 1)
		elif marked_at >= 0.0 and over_at < 0.0 and glider.global_position.y > 16.0:
			over_at = _main.pair_log.clock()
			_press(KEY_TAB, _main)
		elif over_at >= 0.0 and let_go_at < 0.0 and glider.global_position.y > 24.0:
			_check("the line holds in the climb", tow.line() == "attached")
			let_go_at = t
			_press(KEY_F5, _main)
	_check("the tow climbed, the pilot went over to the glider and let the line go", let_go_at > 0.0 and tow.line() == "released" and tow.active == "glider",
			"(after %.1f s, the line %s)" % [t, tow.line()])
	var clock: float = _main.pair_log.clock()
	var stood: Transform3D = drone.global_transform

	# The flight so far, watched from inside it: both craft, on one screen.
	_press(KEY_F11, _main)
	var replay: Node = _main.replay
	_check("F11 in a tow starts a replay of both craft", replay != null and replay.running and replay.pair != null and replay.draws_craft and replay.craft_count() == 2)
	if replay == null or not replay.running:
		quit(1)
		return
	replay.paused = true
	var start: float = replay.pair.clock_at_start()
	_check("the whole flight is in it, on the pair's clock", absf(replay.length() - (clock - start)) < 0.03, "(%.2f s of %.2f)" % [replay.length(), clock - start])
	_check("the view is with the craft the pilot was with", replay.followed() == 1 and replay.craft_name(1) == "glider" and _main.model == replay._models[1]
			and drone.get_airframe() == "glider")
	var worst := _worst(replay, func(which: int) -> Vector3: return replay._models[which].global_position)
	_check("both craft are where they were, to centimetres", worst < 0.03 and _flown.size() > 200, "(%d moments: at worst %.1f mm)" % [_flown.size(), worst * 1000.0])
	_check("the flight's own models are put away meanwhile", not tug.visible and not glider.visible and not tow._line.visible)
	# The line: there until it was let go, and not after; backwards too.
	var let_go := -1.0
	for happened: Array in replay.happenings():
		if happened[1] == "release":
			let_go = happened[0]
	_check("the release is on the time bar, when it was", let_go > 0.0 and absf(let_go - (_flown[-1][0] - start - 4.0)) < 0.2, "(at %.2f s)" % let_go)
	replay.seek(let_go - 0.011)
	var hooks: float = (replay._models[0].global_transform * replay._hooks[0] as Vector3).distance_to(replay._models[1].global_transform * replay._hooks[1])
	_check("a row before it the line is drawn from hook to hook", replay._line.visible and absf(replay._line.global_basis.y.length() - hooks) < 0.01
			and hooks > 15.0 and replay.readout().contains("ON TOW"), "(%.2f m, %s)" % [hooks, replay.readout().get_slice("\n", 0)])
	replay.seek(let_go + 0.011)
	_check("a row after it there is none", not replay._line.visible and replay.readout().contains("RELEASED by player 1"), replay.readout().get_slice("\n", 0))
	replay.seek(let_go - 1.0)
	_check("gone back over it, the line is there again", replay._line.visible)
	_check("the mark is the craft's the pilot was with then", replay.marks_of(0).size() == 1 and replay.marks_of(1).is_empty()
			and absf(replay.marks_of(0)[0] - (marked_at - start)) < 0.06, str(replay.marks_of(0)))
	replay.seek(over_at - start + 1.0)
	_check("the readout says who flew what", replay.readout().contains("tug: itself") and replay.readout().contains("glider: itself")
			and replay.readout().contains("with the glider"), replay.readout().replace("\n", " / "))
	# X: the view goes over to the other craft.
	_press(KEY_X, _main)
	_check("X follows the tug", replay.followed() == 0 and _main.model == replay._models[0] and drone.get_airframe() == "tug"
			and drone.global_position.distance_to(replay._models[0].global_position) < 1e-4 and replay.place().distance_to(replay.place_of(0)) < 1e-4)
	_check("the path and the marks are then the tug's", replay.path() == replay.path_of(0) and replay.marks().size() == 1 and replay.path_of(1).size() > 50)
	_press(KEY_C, _main)
	_check("C goes to the chase view of it", _main.view == _main.VIEW_CHASE)
	replay.paused = false
	replay.speed = -1.0
	var before: float = replay.time
	replay.advance(0.5)
	_check("backwards it runs back", absf(replay.time - (before - 0.5)) < 1e-6)
	_press(KEY_ESCAPE, _main)
	await _frames(2)
	_check("Esc leaves: the flight's own craft again, paused where it stood", _main.replay == null and not drone.is_showing() and drone.is_paused()
			and tug.visible and glider.visible and _main.model == glider and drone.get_airframe() == "glider"
			and drone.global_transform.is_equal_approx(stood))
	drone.set_paused(false)
	drone.advance(1.0)
	await process_frame
	_check("the flight goes on from there", absf(_main.pair_log.clock() - (clock + 1.0)) < 0.002, "(%.3f s on)" % (_main.pair_log.clock() - clock))

	var text: String = await _end("tow", _main, log)
	var lines := text.strip_edges().split("\n")
	_check("the log says what was flown", lines[0].begins_with("# POLOT pair log 1; kind=tow; map=res://maps/flat.tscn; time=golden;")
			and lines[0].contains("; craft1=tug; craft2=glider; flown1=program; flown2=program; tug=tug; release=150.0; fly=watch; rotors=1,1; controller=built-in,built-in"), lines[0])
	_check("and ends, with how the tow stood", lines[-1].begins_with("# end; rows=") and lines[-1].contains("; marks=1; ") and lines[-1].contains("; tow line=released by=p1 active=2 "), lines[-1].left(160))
	_check("the pull in the line is in it ten times a second", text.count(" pull n=") > 100, "(%d)" % text.count(" pull n="))

	# From the start screen's way in: on one screen, without flying.
	var logs := _logs()
	_check("it can be replayed", Replay.begin(log, 2.0) == "" and Settings.tow == "" and Settings.drone == "tug" and not Settings.two_players)
	_main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(_main)
	replay = _main.replay
	_check("the main scene shows both craft instead of flying", replay != null and replay.running and replay.pair != null and replay.draws_craft
			and _main.tow == null and _main.drone.is_showing() and replay.back == "menu" and absf(replay.time - 2.0) < 1e-6)
	if replay == null or not replay.running:
		quit(1)
		return
	replay.paused = true
	worst = _worst(replay, func(which: int) -> Vector3: return replay._models[which].global_position)
	_check("both where they were", worst < 0.03, "(at worst %.1f mm)" % (worst * 1000.0))
	replay.seek(let_go - 0.5)
	var on_tow: bool = replay._line.visible and replay._spot.visible
	replay.seek(let_go + 0.5)
	_check("the line until the release, the landing spot marked", on_tow and not replay._line.visible)
	_check("no log is written of a replay", _logs() == logs and _main.pair_log == null)
	_main.queue_free()
	await _frames(5)
	Settings.replay = {}


# --- A tow with two pilots ------------------------------------------------------

func _tow_of_two() -> void:
	_settings()
	Settings.tow_two = "tug,glider"
	_start_split()
	var tow: Node3D = _one.tow
	_check("two pilots' tow is one log of two craft, for both halves", tow != null and tow.two and _split.pair_log != null and _one.pair_log == _split.pair_log
			and _two.pair_log == _split.pair_log and _one.drone.get_flight_log_path() == "")
	if tow == null or _split.pair_log == null:
		quit(1)
		return
	await _fly_two(0.1, STEP)
	_flown.clear()
	# Each hands their craft to its program, which flies the tow.
	tow.toggle_autonomous(_one)
	tow.toggle_autonomous(_two)
	var marked_at := -1.0
	var let_go_at := -1.0
	var t := 0.0
	while t < 120.0 and (let_go_at < 0.0 or t < let_go_at + 3.0):
		await _fly_two(2.0 * STEP, STEP)
		t += 2.0 * STEP
		if marked_at < 0.0 and _two.drone.global_position.y > 10.0:
			marked_at = _split.pair_log.clock()
			_check("player 2 marks a moment", _two.drone.mark_moment() == 1)
		elif marked_at >= 0.0 and let_go_at < 0.0 and _two.drone.global_position.y > 18.0:
			let_go_at = t
			_two.release_tow()
	_check("the tow climbed and player 2 let the line go", let_go_at > 0.0 and tow.line() == "released", "(after %.1f s)" % t)
	var clock: float = _split.pair_log.clock()
	_press(KEY_F11, _split)
	var replay: Node = _split.replay()
	_check("F11 on the split screen starts one replay over both halves", replay != null and replay.running and _one.replay == replay and _two.replay == replay
			and replay.seats.size() == 2 and not replay.draws_craft and _one.drone.is_showing() and _two.drone.is_showing())
	if replay == null or not replay.running:
		quit(1)
		return
	replay.paused = true
	var worst := _worst(replay, func(which: int) -> Vector3: return (_one if which == 0 else _two).drone.global_position)
	_check("each half's craft is where it was", worst < 0.03, "(%d moments: at worst %.1f mm)" % [_flown.size(), worst * 1000.0])
	var let_go := -1.0
	for happened: Array in replay.happenings():
		if happened[1] == "release":
			let_go = happened[0]
	replay.seek(let_go - 0.5)
	await process_frame
	var on_tow: bool = tow._line.visible and (_one.hud_race.text as String).contains("ON TOW") and (_two.hud_race.text as String).contains("glider: itself")
	replay.seek(let_go + 0.5)
	await process_frame
	_check("the line is drawn until the release and not after, in both halves' readouts", let_go > 0.0 and on_tow and not tow._line.visible
			and (_one.hud_race.text as String).contains("RELEASED by player 2"), "(%s)" % (_one.hud_race.text as String).replace("\n", " / "))
	_check("player 2's mark is the glider's", replay.marks_of(1).size() == 1 and replay.marks_of(0).is_empty())
	_press(KEY_ESCAPE, _split)
	await _frames(2)
	_check("Esc leaves both halves, the flight paused", _split.replay() == null and _two.replay == null and not _one.drone.is_showing() and tow.shown_line == ""
			and _one.drone.is_paused())
	_split._pause(false)
	await _fly_two(0.5, STEP)
	_check("and it goes on", absf(_split.pair_log.clock() - (clock + 0.5)) < 0.002)
	var text: String = await _end("tow2", _split, _split.pair_log.path())
	_check("the log says who had which craft and who let go", text.begins_with("# POLOT pair log 1; kind=tow2;") and text.contains("; craft1=tug; craft2=glider; flown1=p1; flown2=p2; ")
			and text.contains(" tow line=released by=p2 "), text.left(200))


# --- A deathmatch ---------------------------------------------------------------

## Player 2's craft standing `ahead` metres in front of player 1's, on the
## ground, and player 1's camera looking level at it.
func _in_sights(ahead: float) -> void:
	var at: Transform3D = _one.drone.global_transform
	_split.versus._place(1, Transform3D(Basis(), Vector3(at.origin.x, 0.0, at.origin.z) - at.basis.z.slide(Vector3.UP).normalized() * ahead))
	_one.camera.rotation_degrees.x = 0.0
	await _fly_two(0.1)


func _deathmatch() -> void:
	_settings()
	Settings.versus = "deathmatch"
	Settings.versus_win = "kills"
	Settings.versus_kills = 2
	Settings.versus_realism = "arcade"
	Settings.drone2 = "whoop"
	_start_split()
	var versus: Node = _split.versus
	_check("a match is one log of two craft", versus != null and versus.mode == "deathmatch" and _split.pair_log != null and versus.log == _split.pair_log)
	if versus == null or _split.pair_log == null:
		quit(1)
		return
	await _fly_two(0.2)
	_one.drone.toggle_arm()
	await _fly_two(3.2)
	_check("the countdown is over", versus.state == versus.RUNNING)
	await _in_sights(12.0)
	versus.fire_held[0] = true
	var t := 0.0
	while t < 10.0 and versus.kills[0] < 1:
		await _fly_two(0.1)
		t += 0.1
	versus.fire_held[0] = false
	var killed_at: float = _split.pair_log.clock()
	_check("player 1 shoots player 2 down", versus.kills[0] == 1 and versus.dead[1] and versus.shots[0] == 5, "(%d rays in %.1f s)" % [versus.shots[0], t])
	await _fly_two(1.0)
	var stands := {"life": versus.life.duplicate(), "kills": versus.kills.duplicate(), "dead": versus.dead.duplicate(), "clock": versus.clock}
	var clock: float = _split.pair_log.clock()

	# Watched from inside the match: over both halves, the displays showing
	# what the log has.
	_press(KEY_F11, _split)
	var replay: Node = _split.replay()
	_check("F11 in a match starts one replay over both halves", replay != null and replay.running and replay.seats.size() == 2 and versus.showing)
	if replay == null or not replay.running:
		quit(1)
		return
	replay.paused = true
	var start: float = replay.pair.clock_at_start()
	var worst := _worst(replay, func(which: int) -> Vector3: return (_one if which == 0 else _two).drone.global_position)
	_check("each half's craft is where it was", worst < 0.03, "(%d moments: at worst %.1f mm)" % [_flown.size(), worst * 1000.0])
	var wrong := 0
	for noted: Array in _flown:
		if noted[0] >= start:
			replay.seek(noted[0] - start)
			wrong += int(versus.life != noted[3] or versus.kills != noted[4] or versus.dead != noted[5])
	_check("life, kills and who is down are what they were at every moment noted", wrong == 0, "(%d of %d wrong)" % [wrong, _flown.size()])
	replay.seek(killed_at - start + 0.5)
	await process_frame
	var down: bool = versus.kills[0] == 1 and versus.dead[1] and versus.life[1] == 0 and versus.huds[1].banner.text == "SHOT DOWN"
	replay.seek(killed_at - start - 0.5)
	await process_frame
	_check("gone back over the kill, the craft is alive again", down and versus.kills[0] == 0 and not versus.dead[1] and versus.life[1] == 10
			and versus.huds[1].banner.text != "SHOT DOWN", "(life %s, kills %s, '%s')" % [versus.life, versus.kills, versus.huds[1].banner.text])
	# The rays: each one's beam for a moment after it, from the log.
	var shots: PackedFloat64Array = replay.pair.event_times("shot")
	replay.seek(shots[2] + 0.05)
	var beam: MeshInstance3D = replay._beams[0]
	var seen: bool = beam.visible and absf(beam.global_basis.y.length() - 11.0) < 1.0 and replay._flashes[1].visible
	replay.seek(shots[2] + 0.5)
	_check("a ray's beam and the flash where it hit are shown, and gone again", shots.size() == 5 and seen and not beam.visible and not replay._flashes[1].visible,
			"(%.2f m long)" % beam.global_basis.y.length())
	var hits := 0
	var kills := 0
	for happened: Array in replay.happenings():
		hits += int(happened[1] == "hit" and happened[2] == 2)
		kills += int(happened[1] == "kill" and happened[2] == 2)
	_check("the hits, the kill and GO are on the time bar, player 2's on their side", hits == 5 and kills == 1
			and replay.happenings().any(func(h: Array) -> bool: return h[1] == "go" and absf(h[0] - (3.0 - start)) < 0.1), str(replay.happenings().size()))
	_press(KEY_ESCAPE, _split)
	await _frames(2)
	_check("Esc leaves: the match stands as it stood", _split.replay() == null and not versus.showing and versus.life == stands["life"] and versus.kills == stands["kills"]
			and versus.dead == stands["dead"] and is_equal_approx(versus.clock, stands["clock"]) and versus.state == versus.RUNNING)
	_split._pause(false)
	# The match to its end: back after three seconds, safe for two, then shot down again.
	await _fly_two(4.5)
	_check("the match goes on: player 2 is back", not versus.dead[1] and versus.life[1] == 50 and absf(_split.pair_log.clock() - (clock + 4.5)) < 0.005)
	await _in_sights(12.0)
	versus.fire_held[0] = true
	t = 0.0
	while t < 10.0 and versus.state != versus.OVER:
		await _fly_two(0.1)
		t += 0.1
	versus.fire_held[0] = false
	await _fly_two(0.5)
	_check("the second kill ends it", versus.state == versus.OVER and versus.winner == 0 and versus.kills[0] == 2)
	var log: String = _split.pair_log.path()
	var text: String = await _end("deathmatch", _split, log)
	_check("the log says what the match was", text.begins_with("# POLOT pair log 1; kind=deathmatch;") and text.contains("; craft1=racer; craft2=whoop; flown1=p1; flown2=p2; realism=arcade; win=kills; kills=2; ")
			and text.contains("; life=100,50; hit_radius=0.40,0.40; rotors=4,4;"), text.left(400))
	_check("and how it ended", text.strip_edges().get_slice("\n", text.strip_edges().count("\n")).contains("; match state=over ")
			and text.contains(" kill p=2 by=1 cause=ray respawn=3.0") and text.contains(" respawn p=2 at=") and text.count(" shot p=1 hit=1 ") == 10, text.right(300))

	# From the start screen: on one screen, with X for the other craft.
	_check("it can be replayed", Replay.begin(log, 0.0) == "" and Settings.drone == "racer" and not Settings.two_players and Settings.versus == "deathmatch")
	_main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(_main)
	replay = _main.replay
	_check("the main scene shows both players' craft", replay != null and replay.running and replay.pair != null and replay.draws_craft and replay._models.size() == 2)
	if replay == null or not replay.running:
		quit(1)
		return
	replay.paused = true
	worst = 0.0
	for noted: Array in _flown:
		if noted[0] >= start:
			replay.seek(noted[0] - start)
			for which in 2:
				worst = maxf(worst, replay._models[which].global_position.distance_to((noted[1 + which] as Transform3D).origin))
	_check("both where they were through the whole match", worst < 0.03 and _flown.size() > 500, "(%d moments: at worst %.1f mm)" % [_flown.size(), worst * 1000.0])
	replay.seek(killed_at - start - 0.5)
	await process_frame
	var text_before: String = _main.hud_race.text
	replay.seek(replay.length())
	await process_frame
	var text_after: String = _main.hud_race.text
	_check("the readout has both players' life and kills as they stood", text_before.contains("PLAYER 1  life 100 of 100  kills 0") and text_before.contains("PLAYER 2  life 10 of 50  kills 0")
			and text_after.contains("PLAYER 1  life 100 of 100  kills 2") and text_after.contains("PLAYER 1 WINS"), "%s  //  %s" % [text_before.replace("\n", " / "), text_after.replace("\n", " / ")])
	_press(KEY_X, _main)
	_check("X follows player 2's whoop, player 1's name over the other", replay.followed() == 1 and _main.drone.get_airframe() == "whoop" and _main.model == replay._models[1]
			and replay._names[0].text == "PLAYER 1" and replay._names[0].visible and not replay._names[1].visible)
	_main.queue_free()
	await _frames(5)
	Settings.replay = {}


# --- A race ---------------------------------------------------------------------

func _race() -> void:
	_settings()
	Settings.track = "first_laps"
	Settings.versus = "race"
	Settings.versus_laps = 1
	Settings.versus_ghost = ""
	_start_split()
	var versus: Node = _split.versus
	_check("a race head to head is one log of two craft", versus != null and versus.mode == "race" and _split.pair_log != null and _one.race != null)
	if versus == null or _split.pair_log == null or _one.race == null:
		quit(1)
		return
	for flight: Node in [_one, _two]:
		Pilot.take(flight)
	await _fly_two(0.2)
	_one.drone.toggle_arm()
	_two.drone.toggle_arm()
	# (Armed in the countdown, the sticks down; flown from GO.)
	await _fly_two(3.2)
	var steer := func() -> void:
		Pilot.steer(_one)
		Pilot.steer(_two)
	var t := 0.0
	while t < 90.0 and (_one.race.gates_passed < 2 or _two.race.gates_passed < 2):
		await _fly_two(0.5, 0.02, steer)
		t += 0.5
	_check("both flew through the start and two gates", _one.race.lap == 1 and _two.race.lap == 1 and _one.race.gates_passed >= 2 and _two.race.gates_passed >= 2,
			"(after %.1f s: %d and %d gates)" % [t, _one.race.gates_passed, _two.race.gates_passed])
	var raced := [[_one.race.lap, _one.race.gates_in_lap, _one.race.lap_time], [_two.race.lap, _two.race.gates_in_lap, _two.race.lap_time]]
	var passes: Array = versus.passes.duplicate()
	var log: String = _split.pair_log.path()
	var text: String = await _end("race", _split, log)
	_check("the log has each player's race and the match", text.begins_with("# POLOT pair log 1; kind=race;") and text.contains("; track=first_laps; ")
			and text.contains("; realism=arcade; laps=1; fair=") and text.contains(" race p=1 state=1 ") and text.contains(" race p=2 state=1 ")
			and text.contains(" match state=running ") and text.contains(" passes=%d,%d " % passes), text.left(300))
	_check("it can be replayed, on its track", Replay.begin(log, 0.0) == "" and Settings.track == "first_laps")
	_main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(_main)
	var replay: Node = _main.replay
	_check("the main scene shows it, the track laid again", replay != null and replay.running and replay.pair != null and _main.race != null)
	if replay == null or not replay.running or _main.race == null:
		quit(1)
		return
	replay.paused = true
	var start: float = replay.pair.clock_at_start()
	var worst := _worst(replay, func(which: int) -> Vector3: return replay._models[which].global_position)
	_check("both where they were", worst < 0.03, "(%d moments: at worst %.1f mm)" % [_flown.size(), worst * 1000.0])
	_check("each player's lap is on the time bar", replay.lap_times_of(0).size() == 1 and replay.lap_times_of(1).size() == 1 and replay.lap_times() == replay.lap_times_of(0))
	replay.seek(replay.length())
	var mine: bool = _main.race.lap == raced[0][0] and _main.race.gates_in_lap == raced[0][1] and absf(_main.race.lap_time - raced[0][2]) < 0.1
	_press(KEY_X, _main)
	_check("the race shown is the followed player's", mine and _main.race.lap == raced[1][0] and _main.race.gates_in_lap == raced[1][1] and absf(_main.race.lap_time - raced[1][2]) < 0.1,
			"(lap %d, gate %d, %.2f s against %.2f)" % [_main.race.lap, _main.race.gates_in_lap, _main.race.lap_time, raced[1][2]])
	replay.seek(0.0)
	_check("at the start neither has begun, and the readout counts down", _main.race.state == _main.race.WAITING and replay.readout().contains("GO in 3") and start < 0.5, replay.readout().replace("\n", " / "))
	_main.queue_free()
	await _frames(5)
	Settings.replay = {}


# --- A chase --------------------------------------------------------------------

func _chase() -> void:
	_settings()
	Settings.versus = "chase"
	_start_split()
	var versus: Node = _split.versus
	_check("a chase is one log of two craft", versus != null and versus.mode == "chase" and _split.pair_log != null)
	if versus == null or _split.pair_log == null:
		quit(1)
		return
	await _fly_two(0.2)
	_one.drone.toggle_arm()
	_two.drone.toggle_arm()
	await _fly_two(3.2)
	# Both up and near each other: the chaser's time counts.
	for flight: Node in [_one, _two]:
		flight.drone.set_flight_mode(2)
		flight.drone.set_sticks(0.7, 0.0, 0.0, 0.0)
	await _fly_two(3.0)
	var held: Array = versus.held.duplicate()
	var clock: float = _split.pair_log.clock()
	_check("player 1 leads and player 2's time counts", versus.leader == 0 and held[1] > 1.0 and held[0] == 0.0, "(%s)" % [held])
	_press(KEY_F11, _split)
	var replay: Node = _split.replay()
	if replay == null or not replay.running:
		_check("F11 in a chase starts a replay", false)
		quit(1)
		return
	replay.paused = true
	replay.seek(clock - replay.pair.clock_at_start() - 1.0)
	await process_frame
	var earlier: float = versus.held[1]
	replay.seek(replay.length())
	await process_frame
	_check("the time held is what it was at the moment shown", versus.showing and absf(earlier - (held[1] - 1.0)) < 0.15 and absf(versus.held[1] - held[1]) < 0.15
			and (versus.huds[1].standing.text as String).contains("CHASING"), "(%.1f s then %.1f s, held %.1f s)" % [earlier, versus.held[1], held[1]])
	_press(KEY_ESCAPE, _split)
	await _frames(2)
	_check("and stands as it stood afterwards", not versus.showing and versus.held == held)
	var log: String = _split.pair_log.path()
	var text: String = await _end("chase", _split, log)
	_check("the log has the chase", text.begins_with("# POLOT pair log 1; kind=chase;") and text.contains("; chase_distance=") and text.contains(" leader=1 held=0.0,"), text.left(300))
	_check("it can be replayed", Replay.begin(log, 0.0) == "")
	_main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(_main)
	replay = _main.replay
	if replay == null or not replay.running:
		_check("the main scene shows it", false)
		quit(1)
		return
	replay.paused = true
	replay.seek(replay.length())
	_check("the readout has who leads and the time held", replay.readout().contains("PLAYER 1 LEADS") and replay.readout().contains("held 0.0 s : %.1f s" % held[1]),
			replay.readout().replace("\n", " / "))
	_main.queue_free()
	await _frames(5)
	Settings.replay = {}


# --- Two players on the clock ---------------------------------------------------

func _on_the_clock() -> void:
	_settings()
	Settings.two_players = true
	_split = (load("res://split.tscn") as PackedScene).instantiate()
	root.add_child(_split)
	_one = _split.flights[0]
	_two = _split.flights[1]
	for flight: Node in [_one, _two]:
		flight.scripted = true
		flight.drone.set_sticks(0.0, 0.0, 0.0, 0.0)
		flight.drone.toggle_arm()
	_check("two players each for themselves are one log of two craft", _split.versus == null and _split.pair_log != null)
	# Each loop's own clock, as far on as its craft is drawn, frame by frame;
	# with a pause in the middle, as P makes one.
	var seen := []
	for i in 240:
		await process_frame
		if i == 80:
			_split._pause(true)
		elif i == 120:
			_split._pause(false)
		elif i > 130 or i < 80:
			seen.append([_one.drone.get_sim_time(), _two.drone.get_sim_time()])
	var log: String = _split.pair_log.path()
	var text: String = await _end("free", _split, log)
	var pair: RefCounted = FlightPair.open(log)
	_check("the log is read", text.begins_with("# POLOT pair log 1; kind=free;") and pair.error() == "" and pair.length() > 0.2, pair.error())
	if pair.error() != "":
		return
	# What each craft's own clock is behind the pair's: by its first row.
	var behind := [0.0, 0.0]
	for which in 2:
		behind[which] = pair.clock_at_start() + pair.craft(which).begins() - pair.craft(which).clock_at_start()
	var apart := PackedFloat64Array()
	for both: Array in seen:
		apart.append(absf((both[0] + behind[0]) - (both[1] + behind[1])))
	apart.sort()
	var median := apart[apart.size() / 2]
	print("clock skew between the two craft over %d frames, a pause among them: median %.3f ms, at most %.3f ms" % [apart.size(), median * 1000.0, apart[-1] * 1000.0])
	_check("the two craft's clocks are within %d ms of each other" % roundi(SKEW * 1000.0), median < SKEW and apart.size() > 100, "(median %.3f ms)" % (median * 1000.0))


# --- The recordings -------------------------------------------------------------

func _recordings(logs_before: int) -> void:
	var found: Array = Recordings.found()
	var pairs: Array = found.filter(func(f: Dictionary) -> bool: return f["pair"] and _logs_written.values().has(f["path"]))
	var lines := {}
	for f: Dictionary in pairs:
		lines[f["kind"]] = Recordings.line(f)
	_check("each flight of two craft is one recording", pairs.size() == 6 and lines.size() == 6, "(%d)" % pairs.size())
	_check("with its kind, both craft and how it ended", String(lines.get("tow", "")).contains("   tow: tug + glider   let go by P1   ")
			and String(lines.get("tow2", "")).contains("   tow, 2 pilots: tug + glider   let go by P2   ")
			and String(lines.get("deathmatch", "")).contains("   deathmatch: racer + whoop   P1 won 2:0   0:1") and String(lines.get("deathmatch", "")).ends_with("   Flat")
			and String(lines.get("race", "")).contains("   race: racer + racer   open   ") and String(lines.get("free", "")).contains("   2 players: racer + racer   "),
			"\n      " + "\n      ".join(PackedStringArray(lines.values())))
	var match_log: String = _logs_written["deathmatch"]
	var dir := OS.get_cache_dir().path_join("polot-pair-test-%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(dir)
	var text := FileAccess.get_file_as_string(match_log)
	var write := func(name: String, what: String) -> String:
		var file := FileAccess.open(dir.path_join(name), FileAccess.WRITE)
		file.store_string(what)
		file.close()
		return dir.path_join(name)
	# The game went down in the middle of a row.
	var cut: String = write.call("cut.csv", text.left(text.length() * 3 / 5))
	var whole: RefCounted = FlightPair.open(match_log)
	var half: RefCounted = FlightPair.open(cut)
	_check("a log cut short is read up to its last whole row", half.error() == "" and half.length() > 0.5 * whole.length() and half.length() < 0.65 * whole.length()
			and absf(half.craft(1).length() - half.length()) < 0.02 and not Replay.facts(cut).is_empty() and absf(Replay.facts(cut)["length"] - half.length()) < 0.02
			and Replay.facts(cut)["result"] == "not decided, kills 1 : 0", "(%.2f of %.2f s: %s)" % [half.length(), whole.length(), Replay.facts(cut).get("result", "")])
	Settings.map = "res://maps/valley.tscn"
	var why: String = Replay.begin(write.call("elsewhere.csv", text.replace("map=res://maps/flat.tscn", "map=res://maps/bought_kit_level.tscn")))
	_check("a pair from a map that is not here is refused in words", why.contains("Bought kit level") and why.contains("not in this build") and Settings.replay.is_empty()
			and Settings.map == "res://maps/valley.tscn", why)
	why = Replay.begin(write.call("other.csv", text.replace("craft2=whoop", "craft2=zeppelin")))
	_check("and one whose second craft is not here", why.contains("zeppelin") and Settings.replay.is_empty(), why)
	_check("a single log is no pair, and a pair no single log", FlightPair.summary(ProjectSettings.globalize_path("res://tests/data/2026-12-20_10-00-00_flat_racer.csv")).is_empty()
			and FlightRecording.summary(match_log).is_empty() and FlightRecording.open(match_log).error() != "")
	# Each craft as a flight log of its own, and its path as a GPX track.
	var single := dir.path_join("craft2.csv")
	var alone: RefCounted = null
	if whole.write_single(1, single) == "":
		alone = FlightRecording.open(single)
	_check("either craft can be had as a single flight log", alone != null and alone.error() == "" and alone.rows() == whole.craft(1).rows()
			and alone.about().get("craft", "") == "whoop" and Replay.facts(single).get("craft", "") == "whoop" and not Replay.facts(single)["pair"],
			alone.error() if alone else "not written")
	var gpx := dir.path_join("craft1.gpx")
	_check("and its path as a GPX track", Recordings.write_gpx(whole.craft(0), Replay.facts(match_log), gpx, "player 1")
			and FileAccess.get_file_as_string(gpx).count("<trkpt lat=\"47.39") > 10 and FileAccess.get_file_as_string(gpx).contains("<name>player 1</name>"))

	# The dialog: one line, both paths, both players' marks and what happened.
	var dialog: Variant = Recordings.new()
	root.add_child(dialog)
	dialog.open(match_log)
	_check("the dialog has the match chosen, as one flight", dialog._chosen.get("path", "") == match_log and dialog._pair != null and dialog._second != null
			and (dialog._facts.text as String).contains("Deathmatch: player 1 won, kills 2 : 0") and (dialog._facts.text as String).contains("Craft 2: Tiny whoop"), dialog._facts.text)
	var marked: Array = dialog._timeline.second.get("happenings", [])
	_check("its time line has both players' events", marked.filter(func(h: Array) -> bool: return h[1] == "kill").size() == 2
			and marked.filter(func(h: Array) -> bool: return h[1] == "hit").size() == 10 and marked.any(func(h: Array) -> bool: return h[1] == "over"), "(%d)" % marked.size())
	_check("and both paths are drawn", dialog._path._drawn.get_child_count() >= 7 and (dialog._legend.text as String).begins_with("Craft 2 dashed."), "(%d pieces)" % dialog._path._drawn.get_child_count())
	var listed: int = dialog._list.item_count
	dialog._ask_remove()
	_check("Remove asks first", dialog._confirm.visible and FileAccess.file_exists(match_log) and (dialog._confirm_said.text as String).contains("both craft"))
	dialog._remove()
	_check("then all of the pair is gone: one file, one line, one log less", not FileAccess.file_exists(match_log) and dialog._list.item_count == listed - 1
			and _logs() == logs_before + 5 and Recordings.found().filter(func(f: Dictionary) -> bool: return f["path"] == match_log).is_empty())
	_logs_written.erase("deathmatch")
	dialog.hide()
	dialog.free()
	if _failed == 0:
		for file: String in ["cut.csv", "elsewhere.csv", "other.csv", "craft2.csv", "craft1.gpx"]:
			DirAccess.remove_absolute(dir.path_join(file))
		DirAccess.remove_absolute(dir)
