extends SceneTree
## The three realism levels of a deathmatch, headless and off the clock:
##   godot --headless --path godot -s tests/versus_realism_test.gd
## Two racers on the flat field; player 2's hovers in player 1's sights with
## its height held, or is dropped from ten metres. What a hit and a hard
## crash cost at each level, measured on the craft: arcade, life alone and
## crashes free; standard, 15 % of the thrust for a second (it sinks, then
## holds again) and 20 points for a hard crash; realistic, a rotor or the
## video link damaged for good (the controller holds the craft all the
## same, that motor turning harder), and a crash or a reset is a kill.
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


## The match from its start at `level`, past the countdown.
func _begin(level: String) -> void:
	_versus.realism = level
	_versus.start()
	_two.drone.set_sticks(0.0, 0.0, 0.0, 0.0)
	await _fly(_versus.COUNTDOWN_S + 0.2)


## Player 2's craft hovering a few metres up, 12 m ahead of player 1's, its
## height held and levelled by the tutor.
func _hover() -> void:
	_versus._place(1, Transform3D(Basis(), _one.drone.global_position - _one.drone.global_basis.z.slide(Vector3.UP).normalized() * 12.0))
	_two.drone.set_sticks(0.0, 0.0, 0.0, 0.0)
	await _fly(0.1)
	_two.drone.set_tutor(17)
	_two.drone.toggle_arm()
	await _fly(0.2)
	_two.drone.set_sticks(0.9, 0.0, 0.0, 0.0)
	await _fly(1.5)
	_two.drone.set_sticks(0.5, 0.0, 0.0, 0.0)
	await _fly(3.0)


## One ray from player 1 at player 2's craft, wherever it is.
func _shoot() -> void:
	_one.camera.look_at(_two.drone.global_position)
	_versus.cooldown[0] = 0.0
	_versus.fire_held[0] = true
	await _fly(STEP)
	_versus.fire_held[0] = false


## Player 2's craft let fall from `height` metres, and what it met the
## ground at, km/h, by the height.
func _drop(height: float) -> void:
	_versus._place(1, Transform3D(Basis(), Vector3(20.0, height, -20.0)))
	_two.drone.set_sticks(0.0, 0.0, 0.0, 0.0)
	await _fly(2.5)


func _whole(drone: Node3D) -> bool:
	return drone.get_rotor_health() == PackedFloat32Array([1.0, 1.0, 1.0, 1.0])


func _run() -> void:
	_split = (load("res://split.tscn") as PackedScene).instantiate()
	_split.extra_args = PackedStringArray(["--map=res://maps/flat.tscn", "--versus=deathmatch", "--kills=9", "--realism=arcade"])
	root.add_child(_split)
	_versus = _split.versus
	_check("the match is a deathmatch", _versus != null and _versus.mode == "deathmatch")
	if _versus == null:
		quit(1)
		return
	_one = _split.flights[0]
	_two = _split.flights[1]
	for flight: Node in [_one, _two]:
		flight.scripted = true
		flight.drone.set_manual_clock(true)
		flight.drone.set_sticks(0.0, 0.0, 0.0, 0.0)

	# --- Arcade ---
	await _begin("arcade")
	await _hover()
	var height: float = _two.drone.global_position.y
	_check("the target hovers", height > 1.5 and absf(_two.drone.get_velocity().y) < 0.15, "(%.1f m up, %.2f m/s)" % [height, _two.drone.get_velocity().y])
	await _shoot()
	var sank := 0.0
	for step in 50:
		await _fly(STEP)
		sank = minf(sank, _two.drone.get_velocity().y)
	_check("arcade: a hit costs life alone", _versus.life[1] == 90 and _whole(_two.drone) and _versus.video_db[1] == 0.0 and sank > -0.15,
			"(life %d, sank at %.2f m/s at the most)" % [_versus.life[1], sank])
	# The pilot's reset: upright where the craft was, at no cost.
	var was: Vector3 = _two.drone.global_position
	_two.drone.reset()
	await _fly(2.0 * STEP)
	_check("arcade: a reset stands the craft where it was", _two.drone.global_position.distance_to(was + Vector3.UP * 0.3) < 0.2
			and not _two.drone.is_armed() and _versus.life[1] == 90 and _versus.kills[0] == 0, str(_two.drone.global_position))
	await _drop(10.0)
	_check("arcade: a hard crash is free", _versus.life[1] == 90 and not _versus.dead[1] and _two.drone.is_on_ground())

	# --- Standard ---
	await _begin("standard")
	await _hover()
	await _shoot()
	_check("standard: a hit takes its ten points", _versus.life[1] == 90)
	_check("and 15 % of every rotor's thrust", _two.drone.get_rotor_health() == PackedFloat32Array([0.85, 0.85, 0.85, 0.85]), str(_two.drone.get_rotor_health()))
	sank = 0.0
	var weak_for := 0.0
	for step in 100:
		await _fly(STEP)
		sank = minf(sank, _two.drone.get_velocity().y)
		if not _whole(_two.drone):
			weak_for += STEP
	_check("for a second", absf(weak_for - _versus.THRUST_LOSS_S) < 2.5 * STEP and _whole(_two.drone), "(%.2f s)" % weak_for)
	_check("the craft sinks for it", sank < -0.25, "(at %.2f m/s at the most)" % sank)
	await _fly(2.0)
	_check("and holds its height again after", absf(_two.drone.get_velocity().y) < 0.15 and _two.drone.global_position.y > 0.5,
			"(%.2f m/s, %.1f m up)" % [_two.drone.get_velocity().y, _two.drone.global_position.y])
	await _drop(0.6)
	_check("standard: coming down from a hand's height costs nothing", _versus.life[1] == 90, "(life %d)" % _versus.life[1])
	await _drop(10.0)
	_check("standard: a hard crash costs twenty points", _versus.life[1] == 70 and not _versus.dead[1]
			and (_versus.huds[1].notice.text as String).begins_with("hard crash at"), "(life %d: %s)" % [_versus.life[1], _versus.huds[1].notice.text])
	_check("and is felt on the display", _versus.huds[1]._hurt >= 0)

	# --- Realistic ---
	await _begin("realistic")
	await _hover()
	# (Where the hits go is by chance: this seed's go into rotor 2, then
	# the video link.)
	_versus.rng.seed = 12
	var rotor_hits := 0
	var video_hits := 0
	var one_thing_each := true
	for shot in 8:
		var health_before: PackedFloat32Array = _two.drone.get_rotor_health()
		var video_before: float = _versus.video_db[1]
		await _shoot()
		var health: PackedFloat32Array = _two.drone.get_rotor_health()
		var lost := 0.0
		for k in 4:
			lost += health_before[k] - health[k]
		var video: float = _versus.video_db[1] - video_before
		if absf(lost - _versus.ROTOR_DAMAGE) < 0.001 and video == 0.0:
			rotor_hits += 1
		elif lost == 0.0 and is_equal_approx(video, _versus.VIDEO_HIT_DB):
			video_hits += 1
		else:
			one_thing_each = false
		await _fly(0.8)
		if rotor_hits >= 1 and video_hits >= 1:
			break
	var health: PackedFloat32Array = _two.drone.get_rotor_health()
	_check("realistic: each hit damages one rotor or the video link", one_thing_each and rotor_hits >= 1 and video_hits >= 1,
			"(%d rotor hits, %d video hits: rotors %s, video %d dB down)" % [rotor_hits, video_hits, health, roundi(_versus.video_db[1])])
	_check("and takes its ten points", _versus.life[1] == 100 - 10 * (rotor_hits + video_hits) and _versus.hits[0] == rotor_hits + video_hits)
	_check("the pilot is told what was hit", (_versus.huds[1].notice.text as String).contains("damaged"), _versus.huds[1].notice.text)
	var layer: CanvasLayer = _versus._video_layers[1]
	var grade: Dictionary = Drone.video_grade(_versus.VIDEO_MARGIN - _versus.video_db[1])
	_check("the damaged link's picture is coarser, as the link model grades it", layer != null and layer.visible and int(grade["tier"]) >= 1
			and is_equal_approx(((layer.get_child(0) as ColorRect).material as ShaderMaterial).get_shader_parameter("coarse"), int(grade["tier"]) / 5.0),
			"(%d dB left: %d kbit/s)" % [roundi(_versus.VIDEO_MARGIN - _versus.video_db[1]), grade["bitrate_kbps"]])
	_check("player 1's picture is whole", _versus._video_layers[0] == null)
	# Flying on with what is left: the controller, not told, holds it.
	await _fly(3.0)
	var worst := 0
	for k in 4:
		if health[k] < health[worst]:
			worst = k
	var signals: PackedFloat32Array = _two.drone.get_motor_commands()
	var others := 0.0
	for k in 4:
		if k != worst:
			others += signals[k] / 3.0
	_check("the damaged craft still holds itself up and level", _two.drone.global_basis.y.y > 0.97 and absf(_two.drone.get_velocity().y) < 0.5
			and _two.drone.global_position.y > 0.5, "(%.1f m up, %.2f m/s, tilted %.1f degrees)" % [_two.drone.global_position.y,
			_two.drone.get_velocity().y, rad_to_deg(acos(clampf(_two.drone.global_basis.y.y, -1.0, 1.0)))])
	_check("its worst rotor's motor turning harder than the others", signals[worst] > 1.05 * others, "(rotor %d at %.3f, the others %.3f)" % [worst + 1, signals[worst], others])
	await _drop(10.0)
	_check("realistic: a hard crash is a kill", _versus.dead[1] and _versus.kills[0] == 1 and _two.drone.is_motors_cut()
			and (_versus.huds[1].notice.text as String).begins_with("crashed at"), _versus.huds[1].notice.text)
	await _fly(_versus.RESPAWN_AFTER)
	_check("back, the craft is mended", not _versus.dead[1] and _versus.life[1] == 100 and _whole(_two.drone) and _versus.video_db[1] == 0.0
			and not layer.visible)
	await _fly(_versus.PROTECTED)
	_two.drone.reset()
	await _fly(2.0 * STEP)
	_check("realistic: a reset gives the craft up, a kill", _versus.dead[1] and _versus.kills[0] == 2)
	_split.queue_free()
	await process_frame
	await process_frame
	quit(1 if _failed else 0)
