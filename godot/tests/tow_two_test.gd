extends SceneTree
## A tow flown by two players on the split screen, headless and off the clock:
##   godot --headless --path godot -s tests/tow_two_test.gd
## On the flat field player 1 has the towplane and player 2 the glider, both
## flown by the script as two pilots would: each from their own sticks, in
## angle mode. They take off on the line and climb; each half looks from its
## own craft and its readout names it; each hands their craft to its program
## and takes it back; the glider's pilot lets go and both fly on; then both
## hand over and the programs land them. And the other way round: player 1
## in the glider, player 2 in the tug.
## Quits with 1 if a check failed.

## Sim seconds a frame while flying by hand, and while the programs land.
const STEP := 0.05
const COARSE := 0.25
const LONGEST := 420.0

var _failed := 0
var _split: Node
var _one: Node
var _two: Node


func _check(what: String, ok: bool, detail := "") -> void:
	print("%s  %s %s" % ["ok  " if ok else "FAIL", what, detail])
	if not ok:
		_failed += 1


func _initialize() -> void:
	_run.call_deferred()


func _press(code: Key, to: Node = null) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	(to if to else _split)._unhandled_input(event)


## Fly on by `seconds`, the pilots' hands on the sticks (`hands`, called
## before every frame with the time flown so far).
func _fly(seconds: float, hands := Callable(), step := STEP) -> void:
	var t := 0.0
	while t < seconds - 1e-6:
		if hands.is_valid():
			hands.call(t)
		_one.drone.advance(step)
		t += step
		await process_frame


func _start(roles: String) -> void:
	_split = (load("res://split.tscn") as PackedScene).instantiate()
	_split.extra_args = PackedStringArray(["--map=res://maps/flat.tscn", "--tow=two,tug,150", "--tow-roles=" + roles, "--versus=race"])
	root.add_child(_split)
	_one = _split.flights[0]
	_two = _split.flights[1]
	for flight: Node in [_one, _two]:
		flight.scripted = true
		flight.drone.set_sticks(0.0, 0.0, 0.0, 0.0)
	_one.drone.set_manual_clock(true)
	_one.drone.advance(0.05)
	await process_frame
	await process_frame


## The half of `flight` looks from its own craft's model.
func _looks_from(flight: Node, model: Node3D) -> bool:
	return flight.model == model and flight.camera.is_current() and flight.camera.get_viewport() == flight.get_viewport() \
			and flight.camera.global_position.distance_to(model.global_transform * (model.camera_at as Vector3)) < 0.05


func _text(flight: Node) -> String:
	return (flight.hud_race.text as String).replace("\n", " / ")


func _run() -> void:
	await _start("tug,glider")
	var tow: Node3D = _one.tow
	_check("both halves fly the one tow", tow != null and _two.tow == tow and tow.two and _split.towing())
	if tow == null or _two.tow != tow:
		quit(1)
		return
	_check("in player 1's flight, player 2 riding", _one.drone.is_towing() and not _one.drone.is_riding_tow() and _two.drone.is_riding_tow())
	_check("no match is flown, and no course stands on the field", _split.versus == null and _one.race == null and _two.race == null)
	_check("player 1 has the towplane, player 2 the glider", _one.drone.get_airframe() == "tug" and _two.drone.get_airframe() == "glider"
			and _two.drone.is_glider() and tow.craft_of(_one) == "tug" and tow.craft_of(_two) == "glider")
	var tug: Node3D = tow.models["tug"]
	var glider: Node3D = tow.models["glider"]
	var behind: Vector3 = _one.drone.global_transform.affine_inverse() * _two.drone.global_position
	_check("the glider stands behind the tug on the line", absf(behind.x) < 0.5 and behind.z > 19.0 and behind.z < 22.0, "(%.1f m behind)" % behind.z)
	_check("each model is where its player's craft is", tug.global_position.distance_to(_one.drone.global_position) < 0.01
			and glider.global_position.distance_to(_two.drone.global_position) < 0.01)
	_check("each craft is drawn once", _one.find_children("*", "MeshInstance3D", true, false).size() > 0
			and _two.get_children().all(func(child: Node) -> bool: return child != tow) and tow.get_parent() == _one)
	_check("each half looks from its own craft", _looks_from(_one, tug) and _looks_from(_two, glider),
			"(%.1f m apart)" % _one.camera.global_position.distance_to(_two.camera.global_position))
	var state: Dictionary = _one.drone.get_tow()
	var theirs: Dictionary = _two.drone.get_tow()
	_check("each pilot's tow is told from their end", state["active"] == "tug" and theirs["active"] == "glider" and state["two_pilots"] and theirs["two_pilots"]
			and (state["companion"] as Transform3D).origin.distance_to(_two.drone.global_position) < 0.05
			and (theirs["companion"] as Transform3D).origin.distance_to(_one.drone.global_position) < 0.05)
	var line: MeshInstance3D = tow._line
	var hooks: PackedVector3Array = state["hooks"]
	_check("the line is drawn from hook to hook", line.visible and line.global_position.distance_to(0.5 * (hooks[0] + hooks[1])) < 0.1)
	_check("player 1's readout names the tug and who is behind", _text(_one).contains("ON TOW") and _text(_one).contains("YOU: tug") and _text(_one).contains("PLAYER 2: glider"), _text(_one))
	_check("player 2's names the glider and who tows", _text(_two).contains("ON TOW") and _text(_two).contains("YOU: glider") and _text(_two).contains("PLAYER 1: tug"), _text(_two))
	_check("the name lines say who flies what", (_split._names[0].text as String).contains("PLAYER 1, tug") and (_split._names[1].text as String).contains("PLAYER 2, glider"))
	_check("the keys' panel has the tow's", _split._keys().any(func(l: Array) -> bool: return l[0] == "F5") and _split._keys().any(func(l: Array) -> bool: return l[0] == "F10"))
	_press(KEY_F2)
	_check("a firmware is refused: both on the built-in controller", _one.current_fc == _one.FC_BUILTIN and String(_one.drone.get_flight_controller()).begins_with("built-in"),
			"(%s)" % _one.drone.get_flight_controller())

	# Nobody has armed: nothing moves, whatever the sticks say.
	_one.drone.set_sticks(1.0, 0.0, 0.0, 0.0)
	await _fly(1.0)
	_check("nothing moves until a pilot arms", _one.drone.get_velocity().length() < 0.01 and _two.drone.get_velocity().length() < 0.01)
	_one.drone.set_sticks(0.0, 0.0, 0.0, 0.0)
	for flight: Node in [_one, _two]:
		flight.drone.set_flight_mode(2)
		flight.drone.toggle_arm()
	await _fly(0.3)
	_check("each arms their own craft", _one.drone.is_armed() and _two.drone.is_armed())
	# Each one's stick moves their own ailerons only.
	_one.drone.set_sticks(0.0, 1.0, 0.0, 0.0)
	_two.drone.set_sticks(1.0, -1.0, 0.0, 0.0)
	await _fly(0.3)
	var mine: float = _one.drone.get_surfaces()[0]
	var others: float = _two.drone.get_surfaces()[0]
	_check("each one's stick moves their own ailerons", mine > 0.5 and others < -0.5, "(%.2f and %.2f)" % [mine, others])
	_check("and reads as theirs", _one.drone.get_sticks().y == 1.0 and _two.drone.get_sticks().y == -1.0)

	# The take-off and the climb: the tug's pilot opens the throttle over
	# two seconds and holds the nose up; the glider's keeps the wings level
	# and the glider at the tug's height.
	var climb := func(t: float) -> void:
		_one.drone.set_sticks(minf(t / 2.0, 1.0), 0.0, -0.5, 0.0)
		var above: float = _two.drone.global_position.y - _one.drone.global_position.y
		_two.drone.set_sticks(1.0, 0.0, clampf(0.15 * above, -0.6, 0.6), 0.0)
	var most := 0.0
	var t := 0.0
	while t < 40.0 and _two.drone.global_position.y < 30.0:
		await _fly(0.5, func(now: float) -> void: climb.call(t + now))
		t += 0.5
		most = maxf(most, _one.drone.get_tow()["tension"])
	state = _one.drone.get_tow()
	print("after %.1f s: the tug %.1f m up at %.1f m/s, the glider %.1f m up at %.1f m/s, %.1f m apart; %.1f N at the most on a link of %.1f N" % [t,
			_one.drone.global_position.y, _one.drone.get_velocity().length(), _two.drone.global_position.y, _two.drone.get_velocity().length(),
			_one.drone.global_position.distance_to(_two.drone.global_position), most, state["weak_link"]])
	_check("both are up on the line", state["line"] == "attached" and _one.drone.global_position.y > 25.0 and _two.drone.global_position.y >= 30.0)
	_check("flown by their pilots", state["tug_phase"] == "pilot" and state["glider_phase"] == "pilot")
	_check("the weak link held", most < float(state["weak_link"]), "(%.1f N)" % most)
	_check("in the climb each half still looks from its own craft", _looks_from(_one, tug) and _looks_from(_two, glider)
			and _one.camera.global_position.distance_to(_two.camera.global_position) > 10.0)
	_check("each model is still its player's craft", tug.global_position.distance_to(_one.drone.global_position) < 0.01
			and glider.global_position.distance_to(_two.drone.global_position) < 0.01)
	_check("the readouts show the pull", _text(_one).contains("ON TOW") and _text(_two).contains("ON TOW"), _text(_two))

	# Tab is the split screen's: the keys go to player 2, who hands the
	# glider to its program and takes it back.
	_press(KEY_TAB)
	_press(KEY_F10)
	await _fly(0.5, func(now: float) -> void: climb.call(t + now))
	state = _one.drone.get_tow()
	_check("Tab changes nobody's craft", state["active"] == "tug" and _two.drone.get_tow()["active"] == "glider" and _one.drone.get_airframe() == "tug")
	_check("F10 hands player 2's glider to its program", state["glider_phase"] == "on tow" and state["tug_phase"] == "pilot", "(%s, %s)" % [state["tug_phase"], state["glider_phase"]])
	_check("player 2's readout says so", _text(_two).contains("YOU: glider (itself") and _text(_two).contains("take it back"), _text(_two))
	_check("and player 1's", _text(_one).contains("PLAYER 2: glider (itself"), _text(_one))
	_press(KEY_F10)
	await _fly(0.5, func(now: float) -> void: climb.call(t + now))
	state = _one.drone.get_tow()
	_check("F10 again gives it back", state["glider_phase"] == "pilot" and _text(_two).contains("YOU: glider"))
	_press(KEY_TAB)

	# The glider's pilot lets go (their own F5).
	_press(KEY_F5, _two)
	await _fly(0.2, func(now: float) -> void: climb.call(t + now))
	state = _one.drone.get_tow()
	_check("the glider's pilot lets the line go", state["line"] == "released" and _two.drone.get_tow()["line"] == "released", "(%s)" % state["line"])
	_check("it is no longer drawn", not line.visible)
	_check("both readouts say so", _text(_one).contains("RELEASED") and _text(_two).contains("RELEASED"), _text(_one))
	# Both fly on: the tug climbs away, the glider glides, wings level.
	_two.drone.set_sticks(1.0, 0.0, 0.0, 0.0)
	_one.drone.set_sticks(1.0, 0.0, -0.3, 0.0)
	await _fly(6.0)
	print("6 s after the release: the tug %.1f m up at %.1f m/s, the glider %.1f m up at %.1f m/s, %.0f m apart" % [_one.drone.global_position.y,
			_one.drone.get_velocity().length(), _two.drone.global_position.y, _two.drone.get_velocity().length(),
			_one.drone.global_position.distance_to(_two.drone.global_position)])
	_check("both fly on", _one.drone.global_position.y > 30.0 and _two.drone.global_position.y > 20.0
			and _one.drone.get_velocity().length() > 8.0 and _two.drone.get_velocity().length() > 6.0)
	_check("each half looks from its own craft still", _looks_from(_one, tug) and _looks_from(_two, glider))

	# Each hands over: the programs bring both down.
	_press(KEY_F10)
	_press(KEY_F10, _two)
	t = 0.0
	while t < LONGEST:
		await _fly(COARSE, Callable(), COARSE)
		t += COARSE
		state = _one.drone.get_tow()
		if state["tug_phase"] == "landed" and state["glider_phase"] == "landed":
			break
	_check("handed over, the programs land both", state["tug_phase"] == "landed" and state["glider_phase"] == "landed",
			"(%s, %s after %.0f s)" % [state["tug_phase"], state["glider_phase"], t])
	_check("the right way up", tug.global_basis.y.y > 0.9 and glider.global_basis.y.y > 0.9 and glider.global_position.y < 0.5)
	# Player 2's reset puts both back on the field, the line whole.
	_press(KEY_TAB)
	_press(KEY_R)
	_press(KEY_TAB)
	await _fly(0.2)
	state = _one.drone.get_tow()
	behind = _one.drone.global_transform.affine_inverse() * _two.drone.global_position
	_check("player 2's R puts both back on the line", state["line"] == "attached" and behind.z > 19.0 and behind.z < 22.0 and not _one.drone.is_armed() and not _two.drone.is_armed(),
			"(%s, %.1f m behind)" % [state["line"], behind.z])
	_split.queue_free()
	await process_frame
	await process_frame

	# The other way round.
	await _start("glider,tug")
	tow = _one.tow
	_check("the other way round: player 1 the glider, player 2 the tug", tow != null and _two.tow == tow and _one.drone.get_airframe() == "glider"
			and _two.drone.get_airframe() == "tug" and tow.craft_of(_one) == "glider" and tow.craft_of(_two) == "tug")
	if tow and _two.tow == tow:
		behind = _two.drone.global_transform.affine_inverse() * _one.drone.global_position
		_check("the glider behind the tug", absf(behind.x) < 0.5 and behind.z > 19.0 and behind.z < 22.0, "(%.1f m behind)" % behind.z)
		_check("each half looks from its own craft", _looks_from(_one, tow.models["glider"]) and _looks_from(_two, tow.models["tug"]))
		_check("the readouts name them", _text(_one).contains("YOU: glider") and _text(_one).contains("PLAYER 2: tug")
				and _text(_two).contains("YOU: tug") and _text(_two).contains("PLAYER 1: glider"), _text(_one) + " // " + _text(_two))
		# The tug's pilot (player 2) lets go from their end, by the switch
		# on their radio that fires in a match.
		var radio: RefCounted = (load("res://radio_switches.gd") as GDScript).new(_two)
		_two.switches = radio
		_two.scripted = false
		_two._release_by_button()
		await _fly(0.1)
		_check("nothing lets go while the switch is off", _one.drone.get_tow()["line"] == "attached")
		radio.fire = true
		_two._release_by_button()
		_two.scripted = true
		await _fly(0.1)
		_check("the tug's pilot lets go by their radio's switch", _one.drone.get_tow()["line"] == "released" and _text(_one).contains("RELEASED"), _text(_one))
	_split.queue_free()
	await process_frame
	quit(1 if _failed else 0)
