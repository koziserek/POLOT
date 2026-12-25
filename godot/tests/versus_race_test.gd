extends SceneTree
## A head-to-head race between two players, headless and off the clock:
##   godot --headless --path godot -s tests/versus_race_test.gd
## A racer against a whoop over two laps of the "First laps" track on the
## flat field, both flown by the flight director's commands
## (director_pilot.gd), so at much the same speed. The whoop, far slower by
## its racing line, is let go earlier by what the lines say it loses; the
## racer cannot jump its start. On the way: who leads and by how much on
## both displays, a reset that keeps the laps flown, the whoop's ghost on
## its second lap, the finish with the winner on both halves, the rematch,
## and what happens when a model has no racing line.
## Quits with 1 if a check failed.

const Pilot := preload("res://tests/director_pilot.gd")
## Sim seconds a frame, and the longest the race may take.
const STEP := 0.02
const LONGEST := 260.0

var _failed := 0
var _split: Node
var _versus: Node
var _one: Node
var _two: Node
## Who the director flies at the moment.
var _flown := [false, false]


func _check(what: String, ok: bool, detail := "") -> void:
	print("%s  %s %s" % ["ok  " if ok else "FAIL", what, detail])
	if not ok:
		_failed += 1


func _initialize() -> void:
	_run.call_deferred()


func _fly(seconds: float) -> void:
	for step in roundi(seconds / STEP):
		for i in 2:
			if _flown[i]:
				Pilot.steer(_split.flights[i])
			_split.flights[i].drone.advance(STEP)
		await process_frame


func _press(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	_split._unhandled_input(event)


func _start(args: Array) -> void:
	_split = (load("res://split.tscn") as PackedScene).instantiate()
	_split.extra_args = PackedStringArray(["--map=res://maps/flat.tscn", "--track=first_laps", "--versus=race"] + args)
	root.add_child(_split)
	_versus = _split.versus
	_one = _split.flights[0]
	_two = _split.flights[1]
	_flown = [false, false]
	for flight: Node in [_one, _two]:
		Pilot.take(flight)
		flight.drone.set_manual_clock(true)
		flight.drone.set_sticks(0.0, 0.0, 0.0, 0.0)


func _run() -> void:
	_start(["--laps=2", "--drone2=whoop", "--ghost=own"])
	_check("the match is a race", _versus != null and _versus.mode == "race" and _versus.laps == 2)
	if _versus == null:
		quit(1)
		return
	await _fly(0.2)
	var pieces: int = _one.race.gates.size()
	var start: Vector3 = _one.race.gates[0].global_position
	_check("both stand by the start, side by side", _one.drone.global_position.distance_to(start) < 40.0
			and _one.drone.global_position.distance_to(_two.drone.global_position) < 4.0 and _one.drone.is_on_ground() and _two.drone.is_on_ground())
	_check("each has the drone chosen", _one.drone.get_airframe() == "racer" and _two.drone.get_airframe() == "whoop")
	var laps := [_versus.line_lap(_one), _versus.line_lap(_two)]
	_check("both have a racing line shipped for this track", laps[0] > 2.0 and laps[1] > laps[0] + 2.0, "(%.1f and %.1f s a lap)" % laps)
	_check("the slower one is given what it loses over the race", _versus.ahead == 1 and absf(_versus.head_start - 2.0 * (laps[1] - laps[0])) < 0.01
			and absf(_versus.go_at[0] - _versus.go_at[1] - _versus.head_start) < 0.01 and is_equal_approx(_versus.go_at[1], _versus.COUNTDOWN_S),
			"(%.1f s)" % _versus.head_start)
	_check("and both are told", (_versus.huds[0].notice.text as String).contains("PLAYER 2 (whoop") and _versus.huds[0].notice.text == _versus.huds[1].notice.text,
			_versus.huds[0].notice.text.replace("\n", " / "))
	_check("the laps are on the race readout", _one.race.laps_total == 2)

	# Both arm in the countdown; the whoop goes at "GO".
	_one.drone.toggle_arm()
	_two.drone.toggle_arm()
	await _fly(1.0)
	_check("armed, the motors are still locked", _one.drone.is_armed() and _two.drone.is_armed() and _one.drone.is_motors_cut() and _two.drone.is_motors_cut())
	await _fly(_versus.COUNTDOWN_S - _versus.clock + 2.0 * STEP)
	_check("GO lets the whoop go", _versus.released[1] and not _two.drone.is_motors_cut() and _versus.huds[1].banner.text == "GO")
	_check("and not the racer", not _versus.released[0] and _one.drone.is_motors_cut()
			and (_versus.huds[0].under.text as String).contains("you go in"), _versus.huds[0].under.text.replace("\n", " / "))
	_flown[1] = true
	# The racer's pilot opens the throttle long before their turn.
	_one.drone.set_sticks(1.0, 0.0, 0.0, 0.0)
	await _fly(6.0)
	_check("the racer cannot jump its start", _one.drone.is_on_ground() and _one.drone.get_motor_commands()[0] == 0.0
			and _one.drone.global_position.distance_to(start) < 40.0)
	_check("the whoop is on its way", _two.drone.get_height() > 0.5 and _two.drone.global_position.distance_to(_one.drone.global_position) > 5.0)
	_one.drone.set_sticks(0.0, 0.0, 0.0, 0.0)

	var t := 0.0
	var led := false
	var gap_shown := false
	var racer_reset := false
	var ghost_checked := false
	var lap_one := {}
	var counted_down := false
	while t < LONGEST and (_versus.finished[0] < 0.0 or _versus.finished[1] < 0.0):
		await _fly(STEP)
		t += STEP
		var left: float = _versus.go_at[0] - _versus.clock
		if not counted_down and left > 0.0 and left < _versus.COUNTDOWN_S:
			counted_down = true
			_check("the racer gets its own countdown", (_versus.huds[0].banner.text as String) in ["1", "2", "3"], "'%s'" % _versus.huds[0].banner.text)
		if _versus.released[0] and not _flown[0]:
			_flown[0] = true
			_check("the racer goes when its time comes", absf(_versus.clock - _versus.go_at[0]) < 2.0 * STEP and not _one.drone.is_motors_cut())
		if not led and _versus.passes[1] >= 2 and _versus.passes[0] == 0:
			led = true
			_check("the whoop leads", (_versus.huds[1].standing.text as String).begins_with("1st") and (_versus.huds[0].standing.text as String).begins_with("2nd"),
					"'%s' / '%s'" % [_versus.huds[1].standing.text, _versus.huds[0].standing.text])
		if not gap_shown and _versus.passes[0] >= 2 and _versus.winner < 0:
			gap_shown = true
			var gap: float = _versus.times[0][1] - _versus.times[1][1]
			_check("the gap at the last gate both passed is on both displays", _versus.huds[1].standing.text == "1st\n+%.2f s" % gap
					and _versus.huds[0].standing.text == "2nd\n-%.2f s" % gap and gap > 5.0,
					"'%s' / '%s'" % [_versus.huds[1].standing.text.replace("\n", " "), _versus.huds[0].standing.text.replace("\n", " ")])
		if not racer_reset and _versus.passes[0] == 1:
			# The racer's pilot resets: back at the start, the laps kept.
			racer_reset = true
			_press(KEY_R)
			await _fly(0.1)
			_check("a reset puts the craft back by the start", _one.drone.is_on_ground() and _one.drone.global_position.distance_to(start) < 40.0
					and not _one.drone.is_armed())
			_check("and keeps the laps flown", _versus.passes[0] == 1 and _one.race.pieces_passed == 1 and _one.race.lap == 1 and _one.race.next == 1
					and _one.race.state == _one.race.RUNNING)
			_one.drone.set_sticks(0.0, 0.0, 0.0, 0.0)
			_flown[0] = false
			_one.drone.toggle_arm()
			await _fly(0.2)
			_flown[0] = true
		# The whoop's first lap, then its ghost on the second.
		if _two.race.lap == 1 and _two.race.state == _two.race.RUNNING:
			var second := int(_two.race.lap_time)
			if second > 0 and not lap_one.has(second) and _two.race.lap_time - second < STEP * 1.5:
				lap_one[second] = [_two.race.lap_time, _two.drone.global_position]
		if _two.race.lap == 2 and not ghost_checked and _two.race.lap_time > 8.0:
			ghost_checked = true
			var ghost: Node3D = _versus.ghost_of(1)
			_check("the whoop races the ghost of its first lap", ghost != null and _versus.best_laps[1] > 10.0, "(%.2f s)" % _versus.best_laps[1])
			_check("the racer, a lap behind, has none yet", _versus.ghost_of(0) == null)
			if ghost:
				# Where the whoop itself was this long into its first lap.
				var then: Array = lap_one[8]
				var moved: float = ghost.global_position.distance_to(then[1])
				_check("the ghost is where the craft was then", moved < 12.0 * (absf(_two.race.lap_time - float(then[0])) + 2.0 * STEP) + 0.3,
						"(%.2f m off, %.2f s apart)" % [moved, _two.race.lap_time - float(then[0])])
				var parts := ghost.find_children("*", "MeshInstance3D", true, false)
				_check("drawn pale, for its own player only", not parts.is_empty() and (parts[0] as MeshInstance3D).transparency > 0.3
						and (parts[0] as MeshInstance3D).layers == _two.MARK_LAYERS[2])
		if _versus.winner >= 0 and _versus.finished[1 - _versus.winner] < 0.0 and not _split.has_meta("seen_end"):
			_split.set_meta("seen_end", true)
			# (Whichever it is: with the head start it is a close thing.)
			var w: int = _versus.winner
			_check("the first home after the laps set has won", _versus.state == _versus.OVER
					and _versus.passes[w] == 1 + 2 * pieces and _split.flights[w].race.lap == 3 and _versus.passes[1 - w] < 1 + 2 * pieces,
					"(player %d)" % (w + 1))
			_check("the winner is on both halves", _versus.huds[w].banner.text == "YOU WIN" and _versus.huds[1 - w].banner.text == "PLAYER %d WINS" % (w + 1),
					"'%s' / '%s'" % [_versus.huds[w].banner.text, _versus.huds[1 - w].banner.text])
			_check("with the time, and the key for another", (_versus.huds[w].under.text as String).contains("over 2 laps")
					and (_versus.huds[w].under.text as String).ends_with("Enter: rematch") and (_versus.huds[1 - w].under.text as String).begins_with("still on lap"),
					"'%s' / '%s'" % [_versus.huds[w].under.text, _versus.huds[1 - w].under.text])
	print("the race took %.0f s: the whoop home at %.1f s, the racer at %.1f s" % [_versus.clock, _versus.finished[1], _versus.finished[0]])
	_check("everything on the way was seen", led and gap_shown and racer_reset and ghost_checked and counted_down and _split.has_meta("seen_end"),
			"%s" % [[led, gap_shown, racer_reset, ghost_checked, counted_down]])
	var last: int = 1 - _versus.winner
	_check("the other came home too", _versus.finished[last] > _versus.finished[1 - last], "(%.1f s)" % _versus.finished[last])
	_check("and is told how far behind", (_versus.huds[last].under.text as String).contains("s behind")
			and _versus.huds[last].banner.text == "PLAYER %d WINS" % (2 - last), _versus.huds[last].under.text)

	# Another, without the head start.
	_versus.fair = false
	_press(KEY_ENTER)
	_flown = [false, false]
	for flight: Node in [_one, _two]:
		flight.drone.set_sticks(0.0, 0.0, 0.0, 0.0)
	await _fly(0.3)
	_check("Enter starts another: both back by the start, locked", _versus.state == _versus.COUNTDOWN and _versus.passes == [0, 0] and _versus.winner == -1
			and _one.drone.is_motors_cut() and _two.drone.is_motors_cut() and _one.drone.global_position.distance_to(_two.drone.global_position) < 4.0
			and _one.race.lap == 0 and _two.race.state == _two.race.WAITING and _versus.huds[0].banner.text == "3")
	_check("a straight fight lets both go together", _versus.go_at[0] == _versus.go_at[1] and _versus.head_start == 0.0 and _versus.huds[0].notice.text == "")
	_split.queue_free()
	await process_frame
	await process_frame

	# A model the planner has no line for: said, and a straight fight.
	_start(["--drone2=heli"])
	await _fly(0.2)
	_check("no line for a helicopter: no head start, and it is said", _versus.head_start == 0.0 and _versus.go_at[0] == _versus.go_at[1]
			and (_versus.huds[0].notice.text as String).contains("no racing line for the heli"), _versus.huds[0].notice.text.replace("\n", " "))
	_split.queue_free()
	await process_frame
	await process_frame
	quit(1 if _failed else 0)
