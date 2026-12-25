extends SceneTree
## A deathmatch between two players, headless and off the clock:
##   godot --headless --path godot -s tests/versus_deathmatch_test.gd
## A racer against a whoop on the flat field. The countdown holds both; then
## the whoop is held in the racer's sights and loses a tenth of a racer's
## life with each ray, at the cooldown's pace, until it is shot down, comes
## back after three seconds and cannot be hurt for two. The ground and a
## tower stop a ray. The second kill ends the match; Enter starts another;
## and one against the clock ends when the time is up.
## Quits with 1 if a check failed.

## Sim seconds a frame.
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


func _press(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	_split._unhandled_input(event)


## Player 2's craft standing `ahead` metres in front of player 1's, on the
## ground, and player 1's camera looking level at it.
func _in_sights(ahead: float) -> void:
	var at: Transform3D = _one.drone.global_transform
	_versus._place(1, Transform3D(Basis(), Vector3(at.origin.x, 0.0, at.origin.z) - at.basis.z.slide(Vector3.UP).normalized() * ahead))
	_one.camera.rotation_degrees.x = 0.0
	await _fly(0.1)


func _run() -> void:
	_split = (load("res://split.tscn") as PackedScene).instantiate()
	_split.extra_args = PackedStringArray(["--map=res://maps/flat.tscn", "--versus=deathmatch", "--kills=2", "--drone2=whoop"])
	root.add_child(_split)
	_versus = _split.versus
	_check("the match is a deathmatch", _versus != null and _versus.mode == "deathmatch" and _versus.realism == "arcade")
	if _versus == null:
		quit(1)
		return
	_one = _split.flights[0]
	_two = _split.flights[1]
	for flight: Node in [_one, _two]:
		flight.scripted = true
		flight.drone.set_manual_clock(true)
		flight.drone.set_sticks(0.0, 0.0, 0.0, 0.0)
	await _fly(0.2)
	_check("each has the drone chosen", _one.drone.get_airframe() == "racer" and _two.drone.get_airframe() == "whoop")
	_check("life goes with the mass", _versus.life_full[0] == 100 and _versus.life_full[1] == 50 and _versus.life_for(0.65) == 100
			and _versus.life_for(24.0) == 200, "(%s)" % [_versus.life_full])
	_check("craft this small have the least sphere there is, a big one its own size",
			is_equal_approx(_versus.hit_radius[1], _versus.HIT_RADIUS_MIN) and is_equal_approx(_versus.hit_radius[0], _versus.HIT_RADIUS_MIN)
			and _versus.HIT_RADIUS_SCALE * _one.drone.get_reach() > 0.2,
			"(%.2f and %.2f m)" % [_versus.hit_radius[0], _versus.hit_radius[1]])

	# The countdown: armed and at full throttle nothing turns, and no ray.
	_one.drone.toggle_arm()
	await _fly(0.2)
	_one.drone.set_sticks(0.8, 0.0, 0.0, 0.0)
	_versus.fire_held[0] = true
	await _fly(1.0)
	_check("the countdown locks the motors", _versus.state == _versus.COUNTDOWN and _one.drone.is_motors_cut() and _one.drone.is_armed()
			and _one.drone.is_on_ground(), "(clock %.2f s)" % _versus.clock)
	_check("and the rays", _versus.shots[0] == 0)
	_check("it is counted down on the display", (_versus.huds[0].banner.text as String) in ["1", "2", "3"], "'%s'" % _versus.huds[0].banner.text)
	_versus.fire_held[0] = false
	_one.drone.set_sticks(0.0, 0.0, 0.0, 0.0)
	_one.drone.toggle_arm()
	await _fly(2.2)
	_check("then lets both go", _versus.state == _versus.RUNNING and not _one.drone.is_motors_cut() and not _two.drone.is_motors_cut())
	_check("with GO on the display", _versus.huds[1].banner.text == "GO", "'%s'" % _versus.huds[1].banner.text)

	# The ground stops a ray: the camera as it comes, 25 degrees up, sees
	# the sky; looking down, the ground.
	await _in_sights(12.0)
	_one.camera.rotation_degrees.x = -30.0
	_versus.fire_held[0] = true
	await _fly(STEP)
	_versus.fire_held[0] = false
	_check("a ray into the ground hits nothing", _versus.shots[0] == 1 and _versus.hits[0] == 0 and _versus.life[1] == 50)
	var beam: MeshInstance3D = _versus._beams[0]
	_check("its beam is drawn, and ends at the ground", beam.visible and beam.global_basis.y.length() < 1.0,
			"(%.2f m long)" % beam.global_basis.y.length())
	await _fly(1.0)
	_check("and is gone again", not beam.visible)

	# Held in the sights: a hit each time the ray is ready.
	_one.camera.rotation_degrees.x = 0.0
	var before: int = _versus.shots[0]
	var fired := PackedFloat32Array()
	var lives := PackedInt32Array()
	_versus.fire_held[0] = true
	while not _versus.dead[1] and fired.size() < 10:
		var shots: int = _versus.shots[0]
		await _fly(STEP)
		if _versus.shots[0] != shots:
			fired.append(_versus.clock)
			lives.append(_versus.life[1])
			if fired.size() == 1:
				# (It starts a little ahead of the lens and ends on the sphere.)
				var reach: float = beam.global_basis.y.length() + _versus.BEAM_AHEAD + _versus.hit_radius[1]
				_check("the beam reaches the other craft", absf(reach - 12.0) < 0.3, "(%.2f m long)" % beam.global_basis.y.length())
				_check("the one who fired sees the hit", _versus.huds[0]._tick > 0)
				var short: MeshInstance3D = _versus._beams_met[0]
				_check("the one hit sees it stop short of them", short.visible and short.layers == _versus.flights[1].MARK_LAYERS[2]
						and absf(beam.global_basis.y.length() - short.global_basis.y.length() - _versus.BEAM_SHORT) < 0.01,
						"(%.2f m long)" % short.global_basis.y.length())
				_check("the one hit sees where from", _versus.huds[1]._hurt > 0 and _versus._hurt[1] > 0.5)
				_check("the cooldown bar is full", _versus.huds[0]._cooldown == int(_versus.huds[0].STEPS))
	_versus.fire_held[0] = false
	_check("each hit takes ten points: a tenth of a racer's life", lives == PackedInt32Array([40, 30, 20, 10, 0]), str(lives))
	var slowest := 0.0
	var quickest := 10.0
	for k in range(1, fired.size()):
		slowest = maxf(slowest, fired[k] - fired[k - 1])
		quickest = minf(quickest, fired[k] - fired[k - 1])
	_check("at the cooldown's pace", quickest > _versus.COOLDOWN - 0.001 and slowest < _versus.COOLDOWN + 2.0 * STEP,
			"(%.2f to %.2f s apart)" % [quickest, slowest])
	_check("at no life it is shot down", _versus.dead[1] and _versus.kills[0] == 1 and _versus.shots[0] - before == 5 and _versus.hits[0] == 5)
	_check("its motors are cut", _two.drone.is_motors_cut())
	_check("its display says so", _versus.huds[1].banner.text == "SHOT DOWN" and (_versus.huds[1].under.text as String).begins_with("back in"))
	_check("the standing is on both", (_versus.huds[0].standing.text as String).begins_with("KILLS 1 : 0")
			and (_versus.huds[1].standing.text as String).begins_with("KILLS 0 : 1"), _versus.huds[0].standing.text.replace("\n", " / "))

	# Down for three seconds, rays going through it; then back, protected.
	var down_at: float = _versus.clock
	_versus.fire_held[0] = true
	await _fly(_versus.RESPAWN_AFTER - 0.2)
	_check("it stays down three seconds, and is not hit again", _versus.dead[1] and _versus.hits[0] == 5)
	_versus.fire_held[0] = false
	await _fly(0.3)
	_check("then it is back, whole", not _versus.dead[1] and _versus.life[1] == 50 and not _two.drone.is_motors_cut(),
			"(after %.2f s)" % (_versus.clock - down_at))
	_check("at its spawn point", Vector2(_two.drone.global_position.x, _two.drone.global_position.z).length() < 4.0, str(_two.drone.global_position))
	_check("and protected", _versus.clock < _versus.protected_until[1] and _versus.huds[1]._shielded
			and (_versus._names[1].text as String).ends_with("(protected)"))
	await _in_sights(12.0)
	_versus.cooldown[0] = 0.0
	_versus.fire_held[0] = true
	await _fly(STEP)
	_versus.fire_held[0] = false
	_check("a ray does nothing to it meanwhile", _versus.shots[0] == before + 5 + 5 and _versus.hits[0] == 5 and _versus.life[1] == 50,
			"(%d rays, %d hits)" % [_versus.shots[0], _versus.hits[0]])
	await _fly(_versus.PROTECTED)
	_check("two seconds on it can be hurt again", _versus.clock >= _versus.protected_until[1] and not _versus.huds[1]._shielded)

	# A tower between them stops the ray.
	_versus._place(0, Transform3D(Basis(), Vector3(60.0, 0.0, -66.0)))
	await _fly(0.1)
	_versus._place(1, Transform3D(Basis(), Vector3(60.0, 0.0, -94.0)))
	_one.camera.rotation_degrees.x = 0.0
	await _fly(0.1)
	var hits: int = _versus.hits[0]
	_versus.cooldown[0] = 0.0
	_versus.fire_held[0] = true
	await _fly(STEP)
	_versus.fire_held[0] = false
	_check("a tower in the way stops the ray", _versus.hits[0] == hits and absf(beam.global_basis.y.length() + _versus.BEAM_AHEAD - 11.0) < 0.5,
			"(the beam %.2f m long)" % beam.global_basis.y.length())
	await _fly(1.0)

	# The whoop fires back, with its key.
	var ctrl := InputEventKey.new()
	ctrl.keycode = KEY_CTRL
	ctrl.location = KEY_LOCATION_RIGHT
	ctrl.pressed = true
	_versus._place(0, Transform3D(Basis(), Vector3(0.0, 0.0, -40.0)))
	await _fly(0.1)
	_versus._place(1, Transform3D(Basis(), Vector3(0.0, 0.0, -30.0)))
	_two.camera.rotation_degrees.x = 0.0
	await _fly(0.1)
	_split._unhandled_input(ctrl)
	await _fly(STEP)
	ctrl.pressed = false
	_split._unhandled_input(ctrl)
	_check("Right Ctrl fires for player 2", _versus.shots[1] == 1 and _versus.hits[1] == 1 and _versus.life[0] == 90, "(life %d)" % _versus.life[0])
	_check("the keys are in the panel", _split._keys().any(func(line: Array) -> bool: return String(line[0]).begins_with("Left Ctrl")))

	# The second kill is the match.
	await _in_sights(12.0)
	_versus.fire_held[0] = true
	await _fly(4.0)
	_versus.fire_held[0] = false
	_check("the kills set end it", _versus.state == _versus.OVER and _versus.winner == 0 and _versus.kills[0] == 2)
	_check("the winner is on both displays", _versus.huds[0].banner.text == "YOU WIN" and _versus.huds[1].banner.text == "PLAYER 1 WINS"
			and (_versus.huds[0].under.text as String).contains("Enter: rematch"), "'%s' / '%s' / '%s'" % [_versus.huds[0].banner.text,
			_versus.huds[1].banner.text, _versus.huds[0].under.text])
	var shots: int = _versus.shots[0]
	_versus.cooldown[0] = 0.0
	_versus.fire_held[0] = true
	await _fly(0.5)
	_versus.fire_held[0] = false
	_check("no more rays once it is over", _versus.shots[0] == shots)

	_press(KEY_ENTER)
	await _fly(0.3)
	_check("Enter starts another", _versus.state == _versus.COUNTDOWN and _versus.kills == [0, 0] and _versus.life == [100, 50]
			and _one.drone.is_motors_cut() and _two.drone.is_motors_cut() and not _versus.dead[1])
	_press(KEY_X)
	_check("noclip is not for a match", not _one.drone.is_noclip())

	# Against the clock instead: the most kills when the time is up.
	_versus.win = "time"
	_versus.time_limit = 10.0
	_versus.start()
	await _fly(_versus.COUNTDOWN_S + 0.1)
	_check("the time left is on the display", (_versus.huds[0].standing.text as String).ends_with("0:10 left"), _versus.huds[0].standing.text.replace("\n", " / "))
	await _in_sights(12.0)
	_versus.fire_held[0] = true
	await _fly(4.0)
	_versus.fire_held[0] = false
	_check("a kill does not end it", _versus.kills[0] == 1 and _versus.state == _versus.RUNNING)
	await _fly(_versus.time_limit - (_versus.clock - _versus.COUNTDOWN_S) + 2.0 * STEP)
	_check("the time does, and the most kills have won", _versus.state == _versus.OVER and _versus.winner == 0 and _versus.huds[1].banner.text == "PLAYER 1 WINS",
			"(%.2f s in: %d : %d)" % [_versus.clock - _versus.COUNTDOWN_S, _versus.kills[0], _versus.kills[1]])
	_split.queue_free()
	await process_frame
	await process_frame
	quit(1 if _failed else 0)
