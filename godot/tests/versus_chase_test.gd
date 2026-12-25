extends SceneTree
## A chase between two players, headless and off the clock:
##   godot --headless --path godot -s tests/versus_chase_test.gd
## Two racers on the flat field, hovering with their height held. The one
## chasing scores while both fly within the distance set and not beyond it;
## the turn ends on time, and when the leader comes down on the ground;
## after each has led once the longer time held has won.
## Quits with 1 if a check failed.

const STEP := 0.02

var _failed := 0
var _split: Node
var _versus: Node
var _one: Node
var _two: Node


func _check(what: String, ok: bool, detail := "") -> void:
	print("%s  %s %s" % ["ok  " if ok else "FAIL", what, detail])
	if not ok:
		_failed += 1


func _initialize() -> void:
	_run.call_deferred()


func _fly(seconds: float) -> void:
	for step in roundi(seconds / STEP):
		_one.drone.advance(STEP)
		_two.drone.advance(STEP)
		await process_frame


## `flight`'s craft up from where it stands, to hover with its height held.
func _take_off(flight: Node) -> void:
	flight.drone.set_tutor(17)
	flight.drone.set_sticks(0.0, 0.0, 0.0, 0.0)
	flight.drone.toggle_arm()
	await _fly(0.2)
	flight.drone.set_sticks(0.9, 0.0, 0.0, 0.0)
	await _fly(1.0)
	flight.drone.set_sticks(0.5, 0.0, 0.0, 0.0)


func _run() -> void:
	_split = (load("res://split.tscn") as PackedScene).instantiate()
	_split.extra_args = PackedStringArray(["--map=res://maps/flat.tscn", "--versus=chase", "--chase-distance=20", "--chase-seconds=12", "--chase-turns=1"])
	root.add_child(_split)
	_versus = _split.versus
	_check("the match is a chase", _versus != null and _versus.mode == "chase" and _versus.chase_distance == 20.0)
	if _versus == null:
		quit(1)
		return
	_one = _split.flights[0]
	_two = _split.flights[1]
	for flight: Node in [_one, _two]:
		flight.scripted = true
		flight.drone.set_manual_clock(true)
		flight.drone.set_sticks(0.0, 0.0, 0.0, 0.0)
	await _fly(_versus.COUNTDOWN_S + 0.1)
	_check("player 1 leads first", _versus.state == _versus.RUNNING and _versus.leader == 0 and (_versus.huds[0].standing.text as String).begins_with("LEADING")
			and (_versus.huds[1].standing.text as String).begins_with("CHASING"), _versus.huds[1].standing.text.replace("\n", " / "))
	await _fly(1.0)
	_check("nothing is scored on the ground", _versus.held == [0.0, 0.0])
	_take_off(_one)
	await _take_off(_two)
	await _fly(1.0)
	var began: float = _versus.clock
	var had: float = _versus.held[1]
	await _fly(2.0)
	_check("the chaser scores the time flown close behind", absf(_versus.held[1] - had - (_versus.clock - began)) < 0.001 and _versus.held[0] == 0.0,
			"(%.2f s in %.2f s)" % [_versus.held[1] - had, _versus.clock - began])
	# To the end of the turn.
	await _fly(_versus.turn_left + 2.0 * STEP)
	_check("when the time is up they change over", _versus.leader == 1 and _versus.turn == 1 and _versus.state == _versus.RUNNING)
	_check("each is told", _versus.huds[1].banner.text == "YOU LEAD" and _versus.huds[0].banner.text == "CHASE"
			and (_versus.huds[0].standing.text as String).contains("turn 2 of 2"), _versus.huds[0].standing.text.replace("\n", " / "))
	var first: float = _versus.held[1]
	_check("the first turn's score stands", first > 8.0 and first < 12.0, "(%.1f s)" % first)
	await _fly(1.0)
	_check("now player 1 scores", _versus.held[0] > 0.9 and _versus.held[1] == first, "(%.2f s)" % _versus.held[0])
	# Too far off, flying or not, nothing is scored.
	_versus._place(0, Transform3D(Basis(), Vector3(60.0, 0.0, 0.0)))
	await _fly(0.1)
	await _take_off(_one)
	await _fly(0.5)
	had = _versus.held[0]
	await _fly(1.0)
	_check("but not from 60 m, with 20 m set", _versus.held[0] == had and not _one.drone.is_on_ground() and not _two.drone.is_on_ground()
			and (_versus.huds[0].standing.text as String).contains("too far"), _versus.huds[0].standing.text.replace("\n", " / "))
	# The leader comes down: the turn is over, and with it the match.
	_two.drone.toggle_arm()
	await _fly(2.0)
	_check("the leader on the ground ends the turn", _versus.turn == 2 and _two.drone.is_on_ground())
	_check("after each has led, the longer time held has won", _versus.state == _versus.OVER and _versus.winner == 1 and _versus.held[1] > _versus.held[0])
	_check("it is on both displays", _versus.huds[1].banner.text == "YOU WIN" and _versus.huds[0].banner.text == "PLAYER 2 WINS"
			and (_versus.huds[1].under.text as String).begins_with("held ") and (_versus.huds[1].under.text as String).ends_with("Enter: rematch"),
			"'%s' / '%s'" % [_versus.huds[1].under.text, _versus.huds[0].under.text])
	_split.queue_free()
	await process_frame
	await process_frame
	quit(1 if _failed else 0)
