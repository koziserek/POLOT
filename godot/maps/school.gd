extends Node3D
## The flying school: twelve lessons from the first touch of the throttle
## to a championship course, each a map of its own (school_01_... to
## school_12_...) made by this script with a different `lesson`.
##
## The order is the one the best-known teaching material for FPV
## multirotors agrees on:
##   - Joshua Bardwell's lessons "How To Fly An FPV Multirotor": managing
##     altitude in hover, slow forward flight, turning, putting it all
##     together, low-altitude manoeuvring, flat 180 turns, coordinated
##     turns, the figure-8 drill, pylon turns, flips, rolls and the split-S;
##   - Oscar Liang's "Learn How to Fly FPV Drones": self-levelling to
##     begin with, rate ("acro") mode as soon as possible, then set
##     exercises with the camera level;
##   - the training programmes of the simulators (one stick at a time,
##     each step checked before the next);
##   - MultiGP's Universal Time Trial tracks: a few 5 ft by 5 ft gates and
##     flags that any club can set up, flown against the clock.
##
## Lessons 1 to 6 are scripted for someone who has never flown: the sim
## holds the sticks not yet learnt, levels the craft and holds its height
## (`Drone.set_tutor`), and each step is checked (lesson.gd). Lessons 7 to
## 12 are courses, timed by lap like any other.
##
## East is +X and north is -Z; every lesson starts at the pad facing north.

const Kit := preload("res://maps/course_kit.gd")
const Lesson := preload("res://lesson.gd")
const LEVEL := 1
const LOCK_ROLL := 2
const LOCK_PITCH := 4
const LOCK_YAW := 8
const HOLD_HEIGHT := 16
const ARM := "Arm the motors: Space on the keyboard, or the arm switch on your radio."

## What the start screen says: `id` is the scene's name after "school_NN_".
const LESSONS := [
	{"id": "throttle", "title": "Throttle and hover",
		"about": "Scripted, for the very first flight. Only the throttle is yours: take off, hold three heights, land.",
		"from": "Bardwell lesson 1, managing altitude in hover."},
	{"id": "yaw", "title": "Yaw: turning on the spot",
		"about": "Scripted. Height is held for you; turn to face four towers and make a full turn each way.",
		"from": "Bardwell's turning lesson; one stick at a time, as the simulators' training programmes do."},
	{"id": "forward", "title": "Forward, stop and back",
		"about": "Scripted. Height is held; fly out along a line, stop, and come back nose first and tail first.",
		"from": "Bardwell lesson 2, slow forward flight."},
	{"id": "sideways", "title": "Sideways",
		"about": "Scripted. Height is held; slide right and left of the pad and stop over it.",
		"from": "The roll half of the hover drills in every beginner's course."},
	{"id": "square", "title": "The square: all four sticks",
		"about": "Scripted. Fly a square nose first, once with your height held and once holding it yourself, and land on the pad.",
		"from": "Bardwell's 'putting it all together'; the square pattern of the beginner courses."},
	{"id": "acro", "title": "Rate mode: no more levelling",
		"about": "Scripted. The levelling is switched off: hover, fly out through three wide gates, turn round and land.",
		"from": "Oscar Liang: leave self-levelling for rate mode as soon as possible."},
	{"id": "circuit", "title": "The circuit: coordinated turns",
		"about": "A wide left-hand oval of seven gates. Roll and yaw together through each turn; three laps.",
		"from": "Bardwell's coordinated turns."},
	{"id": "figure_eight", "title": "The figure eight",
		"about": "Two loops, one to the left and one to the right, at a steady height.",
		"from": "Bardwell's figure-8 drill."},
	{"id": "heights", "title": "Up, down and low",
		"about": "A climb through rising gates, a descent, and a slalom at knee height on the way home.",
		"from": "Bardwell's low-altitude manoeuvring and pylon turns."},
	{"id": "acrobatics", "title": "Split-S, dive and power loop",
		"about": "A power loop over a gate, a dive through a ring on a tower, and a split-S over a bar and back under it.",
		"from": "Bardwell's flips, rolls and split-S lessons."},
	{"id": "time_trial", "title": "Club time trial",
		"about": "Five 5 ft gates and five flags in a small field, in the manner of a club's time-trial track. Fly it against the clock.",
		"from": "MultiGP's Universal Time Trial tracks (the layout here is this sim's own)."},
	{"id": "pro", "title": "Championship course",
		"about": "Thirteen championship gates: a slalom, a dive, a ladder with a split-S, a power loop. Everything before, at speed.",
		"from": "All of the above; gates 2.1 m by 1.8 m, as in championship racing."},
]

@export var lesson := 1
## Off when a track laid out by rule is flown over the field instead: the
## course lessons then leave their gates and their script out.
@export var race_course := true

var _number := 0


## Which lesson the map called `id` ("school_03_forward") is, or -1.
static func find(id: String) -> int:
	if not id.begins_with("school_"):
		return -1
	for i in LESSONS.size():
		if id.ends_with("_" + String(LESSONS[i]["id"])) and id.begins_with("school_%02d_" % (i + 1)):
			return i
	return -1


## A point on the ground `east` and `north` of the pad, `up` metres high.
static func P(east: float, north: float, up := 0.0) -> Vector3:
	return Vector3(east, up, -north)


func _ready() -> void:
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-50.0, -30.0, 0.0)
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 500.0
	sun.directional_shadow_blend_splits = true
	add_child(sun)
	var sky := Sky.new()
	sky.sky_material = ProceduralSkyMaterial.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world_env := WorldEnvironment.new()
	world_env.name = "Environment"
	world_env.environment = env
	add_child(world_env)

	var ground_mat := ShaderMaterial.new()
	ground_mat.shader = preload("res://maps/shaders/checker.gdshader")
	var plane := PlaneMesh.new()
	plane.size = Vector2(4000.0, 4000.0)
	var ground := MeshInstance3D.new()
	ground.mesh = plane
	ground.material_override = ground_mat
	ground.set_meta("ground_plane", 0.0)
	ground.add_to_group("no_collision")
	add_child(ground)

	var spawn := Marker3D.new()
	spawn.name = "Spawn"
	add_child(spawn)
	_pad(Vector3.ZERO)
	var which := clampi(lesson, 1, LESSONS.size())
	# Four towers to tell the directions by: 70 m off for the first hovers,
	# well clear of the gates (and taller) once there are gates.
	var off := 70.0 if which <= 5 else 190.0
	for mark: Array in [["N", P(0, off), Color(0.2, 0.45, 1.0)], ["E", P(off, 0), Color(0.95, 0.2, 0.15)],
			["S", P(0, -off), Color(1.0, 0.85, 0.1)], ["W", P(-off, 0), Color(0.2, 0.8, 0.3)]]:
		_tower(mark[1], mark[2], mark[0], off / 70.0)
	var steps: Array = []
	var help := 0
	var free := 0
	var after := "Lesson complete."
	match which:
		1:
			help = LEVEL | LOCK_ROLL | LOCK_PITCH | LOCK_YAW
			steps = _throttle()
			after = "Lesson complete: that was the hardest stick. Next, lesson 2: yaw."
		2:
			help = LEVEL | HOLD_HEIGHT | LOCK_ROLL | LOCK_PITCH
			steps = _yaw()
			after = "Lesson complete. Next, lesson 3: forward, stop and back."
		3:
			help = LEVEL | HOLD_HEIGHT | LOCK_ROLL | LOCK_YAW
			steps = _forward()
			after = "Lesson complete. Next, lesson 4: sideways."
		4:
			help = LEVEL | HOLD_HEIGHT | LOCK_PITCH | LOCK_YAW
			steps = _sideways()
			after = "Lesson complete. Next, lesson 5: all four sticks together."
		5:
			help = LEVEL | HOLD_HEIGHT
			free = LEVEL
			steps = _square()
			after = "Lesson complete: you can fly. Next, lesson 6 takes the levelling away."
		6:
			steps = _acro()
			after = "Lesson complete. From here on it is all rate mode, and all practice. Next, lesson 7: the circuit."
		_:
			if race_course:
				steps = _course(which)
				after = "Three laps: lesson complete. Fly on for a better time (the record is kept), or go on to the next lesson."
	if steps.is_empty():
		return
	set_meta("lesson", {"title": LESSONS[which - 1]["title"], "number": which, "of": LESSONS.size(),
			"tutor": help, "free": free, "after": after, "steps": steps,
			# The first hovers are learnt looking at the drone from behind;
			# from lesson 6 on it is flown from on board.
			"view": 1 if which <= 5 else 0})


# --- The scripted lessons --------------------------------------------------------

func _step(say: String, more := {}) -> Dictionary:
	var step := {"say": say}
	step.merge(more)
	return step


func _landing(say: String, reach := 4.0) -> Array:
	return [
		_step(say, {"ok": func(f: Dictionary) -> bool: return f["on_ground"] and f["throttle"] < 0.15 and Vector2(f["pos"].x, f["pos"].z).length() < reach, "hold": 0.6}),
		_step("Down. Disarm: Space, or the arm switch.", {"ok": func(f: Dictionary) -> bool: return not f["armed"]}),
	]


func _throttle() -> Array:
	_height_pole(P(4, 4), 7)
	var steps := [
		_step("You are looking at the drone from behind (V changes the view).\nThe throttle is the left stick, up and down (on a radio set up the usual way, 'mode 2'; W and S on the keyboard). It is the only stick in use in this lesson: the others are held for you.\nPull it right down.",
				{"ok": func(f: Dictionary) -> bool: return f["throttle"] < 0.05, "hold": 0.5}),
		_step(ARM, {"ok": func(f: Dictionary) -> bool: return f["armed"]}),
		_step("Raise the throttle slowly, a little at a time, until the drone lifts off. It takes less than you think.",
				{"ok": func(f: Dictionary) -> bool: return f["height"] > 0.4}),
		_step("Climb into the ball, 2 m up, and stay in it for 3 seconds. Small movements: too much and it shoots up, too little and it drops. The pole beside you is marked every metre.",
				{"at": P(0, 0, 2.0), "r": 1.0, "hold": 3.0}),
		_step("Now the ball at 5 m. Ease the throttle up, and take some off again before you get there.",
				{"at": P(0, 0, 5.0), "r": 1.2, "hold": 3.0}),
		_step("Back down to 2 m, and hold it for 5 seconds. Coming down is the hard part: lower the throttle a little and wait.",
				{"at": P(0, 0, 2.0), "r": 0.9, "hold": 5.0}),
	]
	steps.append_array(_landing("Land: lower the throttle slowly and let it sink to the pad, then pull the stick right down."))
	return steps


func _yaw() -> Array:
	var up := P(0, 0, 2.5)
	var steps := [
		_step("In this lesson your height is held for you: with the throttle in the middle the drone stays where it is, above the middle it climbs, below it sinks.\nPull the throttle down, then arm. " + ARM,
				{"ok": func(f: Dictionary) -> bool: return f["armed"]}),
		_step("Push the throttle above the middle to climb into the ball, then let it come back to the middle.", {"at": up, "r": 1.2, "hold": 1.5}),
		_step("Yaw is the left stick, left and right (A and D on the keyboard): it turns the nose. Turn right until you face the red tower, E, and stop on it.",
				{"at": up, "r": 2.5, "hold": 1.5, "ok": func(f: Dictionary) -> bool: return Lesson.off(f["heading"], 90.0) < 9.0}),
		_step("On round to the yellow tower, S.", {"at": up, "r": 2.5, "hold": 1.5, "ok": func(f: Dictionary) -> bool: return Lesson.off(f["heading"], 180.0) < 9.0}),
		_step("Now turn left, all the way back to the red tower, E.", {"at": up, "r": 2.5, "hold": 1.5, "ok": func(f: Dictionary) -> bool: return Lesson.off(f["heading"], 90.0) < 9.0 and f["turned"] < -60.0}),
		_step("A full turn to the right without stopping, as evenly as you can.", {"at": up, "r": 2.5, "ok": func(f: Dictionary) -> bool: return f["turned"] > 350.0}),
		_step("And a full turn to the left.", {"at": up, "r": 2.5, "ok": func(f: Dictionary) -> bool: return f["turned"] < -350.0}),
		_step("Finish facing the blue tower, N.", {"at": up, "r": 2.5, "hold": 1.5, "ok": func(f: Dictionary) -> bool: return Lesson.off(f["heading"], 0.0) < 8.0}),
	]
	steps.append_array(_landing("Land: throttle below the middle until it is down, then right down."))
	return steps


func _forward() -> Array:
	for north: float in [15.0, 40.0]:
		_cone(P(0, north))
	var steps := [
		_step("Height is held again, and the nose stays pointing north. Throttle down, then arm. " + ARM, {"ok": func(f: Dictionary) -> bool: return f["armed"]}),
		_step("Climb into the ball.", {"at": P(0, 0, 2.5), "r": 1.2, "hold": 1.0}),
		_step("Pitch is the right stick, forward and back (the up and down arrows). Forward tips the nose down and the drone flies forward. Push it a little and fly to the ball over the first cone.",
				{"at": P(0, 15, 2.5), "r": 2.0}),
		_step("Stop in the ball. Letting go is not enough, it coasts on: pull back a little to brake, then centre the stick.",
				{"at": P(0, 15, 2.5), "r": 2.0, "hold": 2.0, "ok": func(f: Dictionary) -> bool: return f["speed"] < 0.6}),
		_step("On to the far cone, and stop there.", {"at": P(0, 40, 2.5), "r": 2.0, "hold": 2.0, "ok": func(f: Dictionary) -> bool: return f["speed"] < 0.6}),
		_step("Now backwards: pull the stick back and fly tail first to the first cone. Stop there.",
				{"at": P(0, 15, 2.5), "r": 2.0, "hold": 2.0, "ok": func(f: Dictionary) -> bool: return f["speed"] < 0.6}),
		_step("Out to the far cone again without stopping on the way, faster this time, and brake in good time.",
				{"at": P(0, 40, 2.5), "r": 2.0, "hold": 2.0, "ok": func(f: Dictionary) -> bool: return f["speed"] < 0.6}),
		_step("Back to the pad, tail first, and stop over it.", {"at": P(0, 0, 2.5), "r": 1.8, "hold": 2.0, "ok": func(f: Dictionary) -> bool: return f["speed"] < 0.5}),
	]
	steps.append_array(_landing("Land on the pad."))
	return steps


func _sideways() -> Array:
	for east: float in [-14.0, 14.0]:
		_cone(P(east, 0))
	var steps := [
		_step("Height is held and the nose stays north. Throttle down, then arm. " + ARM, {"ok": func(f: Dictionary) -> bool: return f["armed"]}),
		_step("Climb into the ball.", {"at": P(0, 0, 2.5), "r": 1.2, "hold": 1.0}),
		_step("Roll is the right stick, left and right (the left and right arrows): it tips the drone to that side and it slides that way. Slide right to the ball over the cone and stop in it.",
				{"at": P(14, 0, 2.5), "r": 2.0, "hold": 2.0, "ok": func(f: Dictionary) -> bool: return f["speed"] < 0.6}),
		_step("Slide left, past the pad, to the other cone, and stop.", {"at": P(-14, 0, 2.5), "r": 2.0, "hold": 2.0, "ok": func(f: Dictionary) -> bool: return f["speed"] < 0.6}),
		_step("Right again, and this time stop over the pad: brake before you get there.", {"at": P(0, 0, 2.5), "r": 1.5, "hold": 2.5, "ok": func(f: Dictionary) -> bool: return f["speed"] < 0.5}),
	]
	steps.append_array(_landing("Land on the pad."))
	return steps


func _square() -> Array:
	var corners := [P(0, 22), P(22, 22), P(22, 0), P(0, 0)]
	for i in 3:
		var flag := Node3D.new()
		flag.position = corners[i]
		add_child(flag)
		Kit.flag(flag, Kit.lap_color(i / 3.0), 4.0)
	var faces := ["the red tower, E", "the yellow tower, S", "the green tower, W", "the blue tower, N"]
	var steps := [
		_step("All four sticks are yours now. The drone still levels itself and holds its height. Throttle down, then arm. " + ARM, {"ok": func(f: Dictionary) -> bool: return f["armed"]}),
		_step("Climb into the ball.", {"at": P(0, 0, 2.5), "r": 1.3, "hold": 1.0}),
	]
	for i in 4:
		var corner: Vector3 = corners[i] + Vector3(0, 2.5, 0)
		var wanted := fposmod(90.0 * (i + 1), 360.0)
		steps.append(_step("Fly forward to the ball at the %s, and stop in it." % ("flag" if i < 3 else "pad"),
				{"at": corner, "r": 2.2, "hold": 1.0, "ok": func(f: Dictionary) -> bool: return f["speed"] < 0.8}))
		steps.append(_step("Stay in the ball and turn right to face %s." % faces[i],
				{"at": corner, "r": 2.6, "hold": 1.0, "ok": func(f: Dictionary) -> bool: return Lesson.off(f["heading"], wanted) < 12.0}))
	steps.append(_step("Once more round, and now the height is yours as well: the throttle is the throttle again. Keep between the top of a flag and head height. First flag.",
			{"tutor": LEVEL, "at": corners[0] + Vector3(0, 3.0, 0), "r": 3.0}))
	for i in [1, 2, 3]:
		steps.append(_step("Turn as you go this time, without stopping: on to the %s." % ("next flag" if i < 3 else "pad"),
				{"tutor": LEVEL, "at": (corners[i] as Vector3) + Vector3(0, 3.0, 0), "r": 3.0}))
	var down := _landing("Land on the pad: over it, throttle gently down.", 3.0)
	for step: Dictionary in down:
		step["tutor"] = LEVEL
	steps.append_array(down)
	return steps


func _acro() -> Array:
	var line := [P(0, 22), P(0, 46), P(0, 70)]
	for i in 3:
		var piece := Node3D.new()
		piece.position = line[i]
		add_child(piece)
		Kit.gate(piece, Kit.lap_color(i / 3.0), 0.0, 0, 5.0, 3.6)
		# Gates to fly through, but no lap to time.
		piece.remove_from_group(Kit.GROUP)
	var steps := [
		_step("The levelling is off from here on. This is rate mode ('acro'), how FPV drones are flown: the right stick sets how fast the drone tips, not how far, and when you let go it stays tipped. To level it you bring it back yourself.\nThrottle down, then arm. " + ARM,
				{"ok": func(f: Dictionary) -> bool: return f["armed"]}),
		_step("Take off and hover in the ball for 5 seconds. Tiny corrections with the right stick, and always back to the centre. If it gets away from you: R puts it back on the pad.",
				{"at": P(0, 0, 2.5), "r": 2.2, "hold": 5.0}),
		_step("Tip the nose down a little, centre the stick, and add some throttle: it flies forward and keeps going. Fly through the first gate.",
				{"ok": func(f: Dictionary) -> bool: return f["pos"].z < -24.0 and absf(f["pos"].x) < 2.5 and f["pos"].y < 3.6}),
		_step("And the second.", {"ok": func(f: Dictionary) -> bool: return f["pos"].z < -48.0 and absf(f["pos"].x) < 2.5 and f["pos"].y < 3.6}),
		_step("And the third.", {"ok": func(f: Dictionary) -> bool: return f["pos"].z < -72.0 and absf(f["pos"].x) < 2.5 and f["pos"].y < 3.6}),
		_step("Bring the nose up to slow down, and stop in the ball beyond the last gate.", {"at": P(0, 86, 3.0), "r": 4.0, "hold": 2.0, "ok": func(f: Dictionary) -> bool: return f["speed"] < 1.5}),
		_step("Turn round with yaw to face the yellow tower, S.", {"at": P(0, 86, 3.0), "r": 6.0, "hold": 1.0, "ok": func(f: Dictionary) -> bool: return Lesson.off(f["heading"], 180.0) < 15.0}),
		_step("Fly home beside the gates or through them, and hover over the pad.", {"at": P(0, 0, 3.0), "r": 3.5, "hold": 2.0, "ok": func(f: Dictionary) -> bool: return f["speed"] < 1.5}),
	]
	steps.append_array(_landing("Land on the pad, or near it.", 6.0))
	return steps


# --- The course lessons ------------------------------------------------------------

func _course(which: int) -> Array:
	var say := ""
	match which:
		7:
			say = "The circuit, to the left. In a turn, roll into it and yaw the same way together, with a little back stick to keep the nose from dropping: the nose should follow the line, not slide across it. Hold one height all the way round."
			var ring: Array = []
			for i in 7:
				var a := TAU * i / 7.0
				ring.append({"kind": "arch" if i == 0 else "gate", "p": P(-34.0 + 34.0 * cos(a), 12.0 + 50.0 * sin(a)), "size": Vector2(4.0, 3.2)})
			_lay(ring)
		8:
			say = "The figure eight: a left turn, then a right. The change from one to the other, in the middle, is the lesson: roll and yaw go over together. Hold one height; the crossing has no gate."
			var eight: Array = []
			for t: float in [-0.42, 0.45, 1.1, 1.57, 2.05, 2.7, 3.6, 4.25, 4.71, 5.2]:
				eight.append({"kind": "arch" if eight.is_empty() else "gate", "p": P(24.0 * sin(2.0 * t), 62.0 + 50.0 * sin(t)), "size": Vector2(4.0, 3.2)})
			_lay(eight)
			_move_spawn(P(-24.0, 28.0), 35.0)
		9:
			say = "Height is part of the line. Climb through the rising gates with throttle, not by pulling the nose up; come down early enough to be level at the low ones; then the slalom at knee height, where every bit of throttle shows."
			var lifts := [0.0, 0.0, 2.5, 5.0, 8.0, 8.0, 4.0, 1.0, 0.0, 0.0, 0.0, 0.0]
			var weave := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 5.0, -5.0, 5.0, -5.0]
			var loop: Array = []
			for i in 12:
				var a := TAU * i / 12.0
				var out := 36.0 + float(weave[i])
				loop.append({"kind": "arch" if i == 0 else "gate", "p": P(-36.0 + out * cos(a), 14.0 + (62.0 + float(weave[i])) * sin(a), lifts[i]),
						"size": Vector2(4.0, 3.2) if i < 8 else Vector2(3.0, 2.4)})
			_lay(loop)
		10:
			say = "Three figures. Gate 2: through it, pull up and over the top on your back through the ring of light, and through it again: a power loop. The tower: over it and drop through the ring. The bar: over it through the ring of light, half a roll onto your back, pull through, and back under: a split-S. Height first: each of them wants more than you think."
			_lay([
				{"kind": "arch", "p": P(0, 8), "yaw": 0.0},
				{"kind": "gate", "p": P(0, 34), "yaw": 0.0, "size": Vector2(4.0, 3.2)},
				{"kind": "gate", "p": P(0, 62), "yaw": 0.0, "size": Vector2(4.0, 3.2)},
				{"kind": "hoop", "p": P(0, 62, 6.5), "yaw": 0.0, "size": Vector2(8.0, 5.0)},
				{"kind": "again", "p": P(0, 62), "yaw": 0.0, "size": Vector2(4.0, 3.2)},
				{"kind": "dive", "p": P(0, 100, 9.0), "yaw": 0.0, "size": Vector2(4.5, 4.5)},
				{"kind": "gate", "p": P(-22, 114), "yaw": 270.0, "size": Vector2(4.0, 3.2)},
				{"kind": "hoop", "p": P(-44, 96, 9.0), "yaw": 180.0, "size": Vector2(8.0, 5.0)},
				{"kind": "hoop", "p": P(-44, 68, 7.0), "yaw": 180.0, "size": Vector2(8.0, 5.0), "bar": true},
				{"kind": "gate", "p": P(-44, 68), "yaw": 0.0, "size": Vector2(4.0, 3.2)},
				{"kind": "gate", "p": P(-64, 92), "yaw": 270.0, "size": Vector2(4.0, 3.2)},
				{"kind": "gate", "p": P(-80, 58), "yaw": 180.0, "size": Vector2(4.0, 3.2)},
				{"kind": "gate", "p": P(-62, 12), "yaw": 135.0, "size": Vector2(4.0, 3.2)},
				{"kind": "gate", "p": P(-26, -8), "yaw": 80.0, "size": Vector2(4.0, 3.2)},
			])
		11:
			say = "A club time trial: five 5 ft gates, five flags to go round on the outside, one small field. Nothing here is new; the clock is. Fly it clean before you fly it fast: a missed gate costs more than a slow one."
			var field := [P(0, 8), P(0, 40), P(-18, 60), P(-42, 46), P(-28, 24), P(-46, 4)]
			var gates: Array = []
			for i in field.size():
				gates.append({"kind": "arch" if i == 0 else "gate", "p": field[i] + Vector3(0, 1.2 if i == 4 else 0.0, 0), "size": Vector2(1.5, 1.5)})
			_lay(gates)
			for at: Vector3 in [P(8, 58), P(-34, 68), P(-52, 28), P(-18, 16), P(-30, -12)]:
				var flag := Node3D.new()
				flag.position = at
				add_child(flag)
				Kit.flag(flag, Color(1.0, 0.45, 0.1))
		_:
			say = "The championship course. Gates 2.1 m by 1.8 m. A slalom; a climb and a dive through the tower; the ladder (through the low gate, up and back through the high one, split-S, and through the low one again); a power loop over gate 11. Learn it slowly, in pieces."
			var size := Vector2(2.1, 1.8)
			_lay([
				{"kind": "arch", "p": P(0, 8), "yaw": 0.0},
				{"kind": "gate", "p": P(0, 30), "yaw": 0.0, "size": size},
				{"kind": "gate", "p": P(6, 46), "yaw": 0.0, "size": size},
				{"kind": "gate", "p": P(-6, 60), "yaw": 0.0, "size": size},
				{"kind": "gate", "p": P(6, 74), "yaw": 0.0, "size": size},
				{"kind": "gate", "p": P(0, 96, 3.0), "yaw": 350.0, "size": size},
				{"kind": "dive", "p": P(-14, 120, 10.0), "yaw": 315.0, "size": Vector2(4.0, 4.0)},
				{"kind": "gate", "p": P(-36, 124), "yaw": 250.0, "size": size},
				{"kind": "gate", "p": P(-56, 108), "yaw": 180.0, "size": size},
				{"kind": "gate", "p": P(-56, 84), "yaw": 180.0, "size": size},
				{"kind": "gate", "p": P(-56, 84, 4.6), "yaw": 0.0, "size": size},
				{"kind": "again", "p": P(-56, 84), "yaw": 180.0, "size": size},
				{"kind": "gate", "p": P(-56, 56), "yaw": 180.0, "size": size},
				{"kind": "gate", "p": P(-56, 30), "yaw": 180.0, "size": size},
				{"kind": "hoop", "p": P(-56, 30, 5.5), "yaw": 180.0, "size": Vector2(7.0, 4.5)},
				{"kind": "again", "p": P(-56, 30), "yaw": 180.0, "size": size},
				{"kind": "gate", "p": P(-40, 2, 1.5), "yaw": 110.0, "size": size},
				{"kind": "gate", "p": P(-18, -10), "yaw": 80.0, "size": size},
			])
	return [
		_step(say + "\nThrottle down, then arm, and fly through the start.", {"ok": func(f: Dictionary) -> bool: return f["gates"] > 0 or f["laps"] > 0}),
		_step(say + "\nThree laps, every gate in order (the pointer shows the next).", {"ok": func(f: Dictionary) -> bool: return f["laps"] >= 3}),
	]


## Build the pieces of a course, numbered in the order given. Each is a
## Dictionary: "kind" ("arch", "gate", "hoop": a ring of light in the air
## with nothing to hit, "dive": a level ring on a tower, "again": a second
## pass through the piece that stands there already), "p": where, its
## height being the clear air under the opening (for a hoop and a dive, the
## height of the opening itself), "size" of the opening, and "yaw": the
## compass heading it is flown on; left out, it is taken from its neighbours.
func _lay(pieces: Array) -> void:
	var count := pieces.size()
	for i in count:
		var spec: Dictionary = pieces[i]
		var at: Vector3 = spec["p"]
		var heading: Vector3
		if spec.has("yaw"):
			var h := deg_to_rad(float(spec["yaw"]))
			heading = Vector3(sin(h), 0.0, -cos(h))
		else:
			var before: Vector3 = pieces[(i - 1 + count) % count]["p"]
			var after: Vector3 = pieces[(i + 1) % count]["p"]
			heading = Vector3(after.x - before.x, 0.0, after.z - before.z).normalized()
		var piece := Node3D.new()
		piece.position = Vector3(at.x, 0.0, at.z)
		piece.rotation.y = atan2(heading.x, heading.z)
		add_child(piece)
		var size: Vector2 = spec.get("size", Vector2(4.0, 3.2))
		var color := Kit.lap_color(float(i) / count)
		match String(spec["kind"]):
			"arch":
				Kit.arch(piece)
			"gate":
				Kit.gate(piece, color, at.y, i, size.x, size.y)
			"again":
				Kit.mark(piece, i, Vector3(0.0, at.y + size.y * 0.5, 0.0), size)
				Kit.add_number(piece, i, Vector3(1.6, at.y + size.y + 1.4, 0.0), color, 0.7)
			"hoop":
				_hoop(piece, color, i, at.y, size, spec.get("bar", false))
			"dive":
				_dive(piece, color, i, at.y, size.x)


## A ring of light standing in the air, `height` to its middle: to fly
## through on the way over something. Nothing in it is solid, except the bar
## under it when it has one.
func _hoop(piece: Node3D, color: Color, number: int, height: float, size: Vector2, bar: bool) -> void:
	Kit.mark(piece, number, Vector3(0.0, height, 0.0), size)
	var light := Kit.glow(color.lerp(Color.WHITE, 0.3), 3.0)
	for side: float in [-1.0, 1.0]:
		Kit.box(piece, Vector3(side * size.x * 0.5, height, 0.0), Vector3(0.12, size.y, 0.12), light, false)
		Kit.box(piece, Vector3(0.0, height + side * size.y * 0.5, 0.0), Vector3(size.x, 0.12, 0.12), light, false)
	Kit.add_number(piece, number, Vector3(0.0, height + size.y * 0.5 + 1.0, 0.0), color)
	if bar:
		var top := height - size.y * 0.5 - 0.4
		for side: float in [-1.0, 1.0]:
			Kit.box(piece, Vector3(side * (size.x * 0.5 + 0.6), top * 0.5, 0.0), Vector3(0.25, top, 0.25), Kit.dark())
		Kit.box(piece, Vector3(0.0, top, 0.0), Vector3(size.x + 1.45, 0.3, 0.3), Kit.paint(color))


## Four posts with a level ring on top, `top` metres up: over it, and down
## through the ring.
func _dive(piece: Node3D, color: Color, number: int, top: float, width: float) -> void:
	var t := 0.3
	Kit.mark(piece, number, Vector3(0.0, top, 0.0), Vector2(width, width), true)
	var paint := Kit.paint(color)
	var half := (width + t) * 0.5
	for x: float in [-half, half]:
		for z: float in [-half, half]:
			Kit.box(piece, Vector3(x, top * 0.5, z), Vector3(0.2, top, 0.2), Kit.dark())
	for side: float in [-1.0, 1.0]:
		Kit.box(piece, Vector3(side * half, top, 0.0), Vector3(t, t, width + 2.0 * t), paint)
		Kit.box(piece, Vector3(0.0, top, side * half), Vector3(width, t, t), paint)
	Kit.add_number(piece, number, Vector3(0.0, top + 1.6, 0.0), color)
	Kit.add_lamp(piece, Vector3(0.0, top - 1.0, 0.0), color)


func _move_spawn(to: Vector3, heading: float) -> void:
	var spawn := get_node("Spawn") as Node3D
	spawn.position = to
	spawn.rotation.y = -deg_to_rad(heading)
	_pad(to)


# --- Furniture -----------------------------------------------------------------------

## A landing pad: a painted square with a cross, not solid (it is the ground).
func _pad(at: Vector3) -> void:
	var pad := Node3D.new()
	pad.position = at
	add_child(pad)
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.12, 0.13, 0.15)
	var bright := StandardMaterial3D.new()
	bright.albedo_color = Color(1.0, 0.8, 0.1)
	Kit.box(pad, Vector3(0, 0.01, 0), Vector3(3.0, 0.02, 3.0), dark, false)
	Kit.box(pad, Vector3(0, 0.02, 0), Vector3(2.4, 0.02, 0.3), bright, false)
	Kit.box(pad, Vector3(0, 0.02, 0), Vector3(0.3, 0.02, 2.4), bright, false)


func _tower(at: Vector3, color: Color, letter: String, bigger := 1.0) -> void:
	var holder := Node3D.new()
	holder.position = at
	holder.scale = Vector3.ONE * bigger
	add_child(holder)
	Kit.box(holder, Vector3(0, 9.0, 0), Vector3(5.0, 18.0, 5.0), Kit.paint(color))
	var label := Label3D.new()
	label.text = letter
	label.font_size = 200
	label.pixel_size = 0.03
	label.outline_size = 40
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position = Vector3(0, 22.0, 0)
	holder.add_child(label)


## A pole marked every metre, to judge height against.
func _height_pole(at: Vector3, metres: int) -> void:
	var holder := Node3D.new()
	holder.position = at
	add_child(holder)
	var white := StandardMaterial3D.new()
	white.albedo_color = Color(0.92, 0.92, 0.92)
	var red := StandardMaterial3D.new()
	red.albedo_color = Color(0.85, 0.12, 0.1)
	for m in metres:
		Kit.box(holder, Vector3(0, m + 0.5, 0), Vector3(0.14, 1.0, 0.14), white if m % 2 == 0 else red)
		var label := Label3D.new()
		label.text = "%d m" % (m + 1)
		label.font_size = 64
		label.pixel_size = 0.006
		label.outline_size = 14
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.position = Vector3(0.6, m + 1.0, 0)
		holder.add_child(label)


func _cone(at: Vector3) -> void:
	var cone := CylinderMesh.new()
	cone.top_radius = 0.03
	cone.bottom_radius = 0.28
	cone.height = 0.7
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.4, 0.05)
	var node := MeshInstance3D.new()
	node.mesh = cone
	node.material_override = mat
	node.position = at + Vector3(0, 0.35, 0)
	node.add_to_group("no_collision")
	add_child(node)
