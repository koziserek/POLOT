extends SceneTree
## Two players on a split screen, headless:
##   godot --headless --path godot -s tests/split_test.gd
## Both flights stand in one world, side by side on the ground; each arms and
## flies without the other; keys go to one player; pausing holds both.
## Quits with 1 if a check failed.

var _failed := 0
var _split: Node


func _check(what: String, ok: bool, detail := "") -> void:
	print("%s  %s %s" % ["ok  " if ok else "FAIL", what, detail])
	if not ok:
		_failed += 1


func _initialize() -> void:
	_run.call_deferred()


func _seconds(s: float) -> void:
	await create_timer(s).timeout


func _press(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	_split._unhandled_input(event)


func _run() -> void:
	_split = (load("res://split.tscn") as PackedScene).instantiate()
	root.add_child(_split)
	await _seconds(1.5)
	var one: Node = _split.flights[0]
	var two: Node = _split.flights[1]
	_check("both flights share a world", _split.views[0].find_world_3d() == _split.views[1].find_world_3d())
	_check("the map is there once", one.map_node == two.map_node and two.find_child("Spawn", true, false) == null)
	var apart: float = one.drone.position.distance_to(two.drone.position)
	_check("they start side by side", apart > 1.0 and apart < 4.0, "(%.2f m)" % apart)
	_check("both stand on the ground", one.drone.is_on_ground() and two.drone.is_on_ground())
	_check("each has a race of its own", one.race != null and two.race != null and one.race != two.race)

	# Flown by the script from here, not by keys.
	for flight in [one, two]:
		flight.scripted = true
		flight.drone.set_sticks(0.0, 0.0, 0.0, 0.0)
	two.drone.toggle_arm()
	await _seconds(0.3)
	two.drone.set_sticks(0.7, 0.0, 0.0, 0.0)
	await _seconds(1.0)
	_check("player 2 flies", two.drone.is_armed() and two.drone.get_height() > 1.0, "(%.1f m)" % two.drone.get_height())
	_check("player 1 does not", not one.drone.is_armed() and one.drone.is_on_ground())

	_press(KEY_P)
	await _seconds(0.1)
	var at: Vector3 = two.drone.position
	_check("P pauses both", one.drone.is_paused() and two.drone.is_paused())
	await _seconds(0.3)
	_check("and nothing moves", two.drone.position.distance_to(at) < 0.001)
	_press(KEY_P)

	_press(KEY_V)
	_check("a key acts on player 1", one.view == 1 and two.view == 0)
	_press(KEY_TAB)
	_press(KEY_V)
	_check("after Tab on player 2", one.view == 1 and two.view == 1)

	_press(KEY_ENTER)
	await _seconds(0.5)
	_check("Enter puts both back at the start", not two.drone.is_armed() and two.drone.is_on_ground()
			and one.drone.position.distance_to(two.drone.position) < 4.0)
	_press(KEY_ESCAPE)
	_check("Esc asks, paused", _split._leaving and one.drone.is_paused() and two.drone.is_paused())
	_press(KEY_ESCAPE)
	_check("and again goes on", not _split._leaving and not one.drone.is_paused())
	_split.queue_free()
	await _seconds(0.3)
	_check("the window draws a world again", not root.disable_3d)
	quit(1 if _failed else 0)
