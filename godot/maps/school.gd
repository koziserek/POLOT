extends Node3D
## The flying school: twelve lessons from the first touch of the throttle
## to a championship course, and eight of drills to improve on after them,
## each a map of its own (school_01_... to school_20_...) made by this
## script with a different `lesson`.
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
## 12 are courses, timed by lap like any other. Lessons 13 to 20 are
## scripted drills in rate mode (see "The improvement drills" below).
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
## Lessons with a "part" are the improvement drills (13 on), for pilots who
## can fly already: part 1 the daily routine, part 2 the advanced one.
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
	{"id": "improve_hover", "title": "Improvement: height and compass", "part": 1,
		"about": "Drills, rate mode. Hover still at three heights, face each tower in turn without drifting, and turn slowly on the spot.",
		"from": 'Hucubama, "Stop Wasting Time in the Simulator. Do THIS Instead." (part 1), chapters "Stationary altitude mastery" and "Compass hover drills". The steps are how this sim reads them.'},
	{"id": "improve_lines", "title": "Improvement: lines and brakes", "part": 1,
		"about": "Drills, rate mode. Out and back flat out with hard stops on the mark, then the same sideways with the nose held north.",
		"from": 'Hucubama, "Stop Wasting Time in the Simulator. Do THIS Instead." (part 1), chapters "Linear movement and braking" and "Lateral flight control". The steps are how this sim reads them.'},
	{"id": "improve_orbits", "title": "Improvement: orbits and the eight", "part": 1,
		"about": "Drills, rate mode. Orbit a pole with the nose on it both ways, orbit it flying forward against the clock, then figure eights round two poles.",
		"from": 'Hucubama, "Stop Wasting Time in the Simulator. Do THIS Instead." (part 1), chapters "Orbit and figure eight". The steps are how this sim reads them.'},
	{"id": "improve_low", "title": "Improvement: drops, skims and gaps", "part": 1,
		"about": "Drills, rate mode. Drop from 25 m and catch it, skim a strip of grass under a metre, thread three narrow gaps, and fly home slowly.",
		"from": 'Hucubama, "Stop Wasting Time in the Simulator. Do THIS Instead." (part 1), chapters "Gravity and descent control", "Proximity and grass skimming", "Precision gap shooting" and "Slow-motion flow". The steps are how this sim reads them.'},
	{"id": "improve_spin", "title": "Improvement: trippy spin and reverse slalom", "part": 2,
		"about": "Drills, rate mode. Fly a lane while spinning round and round, then a slalom tail first, both ways.",
		"from": 'Hucubama, "Stop Wasting Time in the Simulator: The Advanced Routine" (part 2), chapters "Trippy Spin" and "Reverse Slalom". The steps are how this sim reads them.'},
	{"id": "improve_dive", "title": "Improvement: split-S thread and dive track", "part": 2,
		"about": "Drills, rate mode. Over a bar and back under it in one split-S, three times; then a track of three dives through ever smaller rings.",
		"from": 'Hucubama, "Stop Wasting Time in the Simulator: The Advanced Routine" (part 2), chapters "Split S Thread" and "Precision Dive Track". The steps are how this sim reads them.'},
	{"id": "improve_wall", "title": "Improvement: apex wall and wall stop", "part": 2,
		"about": "Drills, rate mode. Up a wall face, over the top close and down the other side; then fly at it flat out and stop just short.",
		"from": 'Hucubama, "Stop Wasting Time in the Simulator: The Advanced Routine" (part 2), chapters "Apex Wall" and "Aggressive Wall Stop". The steps are how this sim reads them.'},
	{"id": "improve_hang", "title": "Improvement: hang time and helix", "part": 2,
		"about": "Drills, rate mode. Hang upside down with the throttle off and catch it, then spiral up round a tall pole and back down.",
		"from": 'Hucubama, "Stop Wasting Time in the Simulator: The Advanced Routine" (part 2), chapters "Inverted Hang Time" and "Helix Climb Descend". The steps are how this sim reads them.'},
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
		13, 14, 15, 16, 17, 18, 19, 20:
			steps = _improve(which)
			after = "Drills done. Fly them again tomorrow: they are a routine, not a test." if which < 20 \
					else "All the drills done. Run them as a routine, the basic ones daily, and they will show in every other flight."
			if which < LESSONS.size():
				after += " Next, lesson %d: %s." % [which + 1, LESSONS[which]["title"]]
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


# --- The improvement drills ----------------------------------------------------------
#
# Lessons 13 to 20: rate mode, no help, for pilots who have finished the
# school. Each is two or more drills from Hucubama's two videos "Stop
# Wasting Time in the Simulator" (the chapters are named in LESSONS); what
# each drill asks for here is this sim's reading of the chapter's title.
# The tests keep count in f["memo"] (lesson.gd), and a drill that goes
# wrong starts again, saying why on the radio.

const RATE := "Rate mode, no help: these are drills for pilots who can fly. "


func _improve(which: int) -> Array:
	var steps: Array = [_step(RATE + "Throttle down, then arm. " + ARM, {"ok": func(f: Dictionary) -> bool: return f["armed"]})]
	match which:
		13: steps.append_array(_drill_hover())
		14: steps.append_array(_drill_lines())
		15: steps.append_array(_drill_orbits())
		16: steps.append_array(_drill_low())
		17: steps.append_array(_drill_spin())
		18: steps.append_array(_drill_dive())
		19: steps.append_array(_drill_wall())
		_: steps.append_array(_drill_hang())
	steps.append_array(_landing("Home, and land on the pad.", 5.0))
	return steps


## Forget the drill so far (a mistake): say why, if it had got going.
static func spoil(m: Dictionary, why: String) -> bool:
	var going: bool = m.get("going", false)
	m.clear()
	if going:
		m["note"] = why
	return false


## Compass bearing from `from` to `to`, degrees: 0 north, 90 east.
static func bearing(from: Vector3, to: Vector3) -> float:
	return fposmod(rad_to_deg(atan2(to.x - from.x, from.z - to.z)), 360.0)


## Degrees swept round `c` since the memo was emptied, clockwise seen from
## above positive. Round a point it does not go round, it comes back to 0.
static func sweep(m: Dictionary, key: String, c: Vector3, pos: Vector3) -> float:
	var now := bearing(c, pos)
	if m.has(key + "@"):
		m[key] = float(m.get(key, 0.0)) + wrapf(now - float(m[key + "@"]), -180.0, 180.0)
	m[key + "@"] = now
	return float(m.get(key, 0.0))


## Whether the drone went through an opening since the last frame: `c` its
## middle, `way` the direction it is to be flown through (DOWN for a level
## ring), `half` half its width and half its height.
static func through(f: Dictionary, c: Vector3, way: Vector3, half: Vector2) -> bool:
	var a: Vector3 = f["prev"] - c
	var b: Vector3 = f["pos"] - c
	var sa := a.dot(way)
	var sb := b.dot(way)
	if not (sa < 0.0 and sb >= 0.0):
		return false
	var hit := a.lerp(b, sa / (sa - sb))
	var across := Vector3.UP.cross(way)
	across = (across if across.length() > 0.1 else Vector3.RIGHT).normalized()
	var other := way.cross(across).normalized()
	return absf(hit.dot(across)) <= half.x and absf(hit.dot(other)) <= half.y


## Seconds since the last frame, for a test that times something itself.
static func tick(m: Dictionary, f: Dictionary) -> float:
	var dt: float = f["time"] - float(m.get("t", f["time"]))
	m["t"] = f["time"]
	return dt


# Part 1 ------------------------------------------------------------------------------

func _drill_hover() -> Array:
	_height_pole(P(4, 4), 7)
	var ball := P(0, 0, 3.0)
	var steps := [
		_step("Stationary altitude: hover in the ball at 2 m for 10 seconds. Eyes on the horizon, small early touches of the throttle, and every stick back to the centre.",
				{"at": P(0, 0, 2.0), "r": 0.9, "hold": 10.0}),
		_step("Down to 1 m, close over the ground, and 8 seconds there.", {"at": P(0, 0, 1.0), "r": 0.7, "hold": 8.0}),
		_step("Up to 4 m, and 10 seconds.", {"at": P(0, 0, 4.0), "r": 0.9, "hold": 10.0}),
	]
	var faces := [["the red tower, E", 90.0], ["the yellow tower, S", 180.0], ["the green tower, W", 270.0], ["the blue tower, N", 0.0],
			["the green tower, W, the other way round", 270.0], ["the yellow tower, S", 180.0], ["the red tower, E", 90.0], ["the blue tower, N", 0.0]]
	for i in faces.size():
		var wanted: float = faces[i][1]
		steps.append(_step(("Compass hover: stay in the ball and turn to face %s. Hold it 3 seconds without drifting: as the nose comes round, the roll and pitch stick have to keep you in place." if i == 0
				else "Stay in the ball and turn to %s; 3 seconds.") % faces[i][0],
				{"at": ball, "r": 1.2, "hold": 3.0, "ok": func(f: Dictionary) -> bool: return Lesson.off(f["heading"], wanted) < 8.0}))
	for sense: float in [1.0, -1.0]:
		steps.append(_step("A slow turn on the spot, all the way round to the %s, taking at least 10 seconds over it, and never leaving the ball." % ("right" if sense > 0.0 else "left"),
				{"at": ball, "r": 1.3, "ok": _pirouette(ball, 1.3, sense, 10.0)}))
	return steps


func _pirouette(ball: Vector3, r: float, sense: float, slowest: float) -> Callable:
	return func(f: Dictionary) -> bool:
		var m: Dictionary = f["memo"]
		if (f["pos"] as Vector3).distance_to(ball) > r:
			return spoil(m, "out of the ball: the turn starts again")
		if not m.has("from"):
			m["from"] = f["turned"]
			m["since"] = f["time"]
			m["going"] = true
		var turned: float = (f["turned"] - m["from"]) * sense
		if turned < -30.0:
			return spoil(m, "the other way round: start again")
		if turned >= 355.0 and f["time"] - m["since"] < slowest:
			return spoil(m, "too quick: take %d seconds over it" % slowest)
		return turned >= 355.0


func _drill_lines() -> Array:
	for north: float in [20.0, 60.0]:
		_cone(P(0, north))
	for east: float in [-15.0, 15.0]:
		_cone(P(east, 0))
	return [
		_step("Take off into the ball.", {"at": P(0, 0, 3.0), "r": 1.3, "hold": 1.0}),
		_step("Linear movement: straight out to the ball over the first cone, 20 m, and stop dead in it. Nose up to brake, and throttle to keep your height as it comes up.",
				{"at": P(0, 20, 3.0), "r": 1.8, "hold": 2.0, "ok": func(f: Dictionary) -> bool: return f["speed"] < 0.5}),
		_step("On to the far cone, 60 m, fast: over 10 m/s on the way. Then a hard brake, nose well up, and stop in the ball.",
				{"at": P(0, 60, 3.0), "r": 2.0, "hold": 2.0, "ok": _braked(10.0)}),
		_step("Turn round and come home nose first, over 10 m/s again, and stop over the pad.",
				{"at": P(0, 0, 3.0), "r": 2.0, "hold": 2.0, "ok": _braked(10.0)}),
		_step("Lateral flight: face north and slide right to the ball over the right-hand cone, the nose kept north all the way. Stop in it.",
				{"at": P(15, 0, 3.0), "r": 1.8, "hold": 2.0, "ok": _sideways_to(0.0)}),
		_step("Left, past the pad, to the other cone: faster, over 6 m/s sideways, still facing north, and stop in the ball.",
				{"at": P(-15, 0, 3.0), "r": 1.8, "hold": 2.0, "ok": _sideways_to(6.0)}),
		_step("Back right to the far cone, as fast, and stop.", {"at": P(15, 0, 3.0), "r": 1.8, "hold": 2.0, "ok": _sideways_to(6.0)}),
		_step("And left to the pad, stopping over it.", {"at": P(0, 0, 3.0), "r": 1.5, "hold": 2.0, "ok": _sideways_to(0.0)}),
	]


## Got faster than `fast` m/s since the step began, and stopped.
func _braked(fast: float) -> Callable:
	return func(f: Dictionary) -> bool:
		var m: Dictionary = f["memo"]
		m["top"] = maxf(float(m.get("top", 0.0)), f["speed"])
		return m["top"] > fast and f["speed"] < 0.6


## Slid there facing north (faster than `fast` m/s on the way), and stopped.
func _sideways_to(fast: float) -> Callable:
	return func(f: Dictionary) -> bool:
		var m: Dictionary = f["memo"]
		var north := Lesson.off(f["heading"], 0.0) < 20.0
		if north:
			m["top"] = maxf(float(m.get("top", 0.0)), absf((f["vel"] as Vector3).x))
		return north and m.get("top", 0.0) > fast and f["speed"] < 0.5


func _drill_orbits() -> Array:
	var pole := P(0, 30)
	var left := P(-15, 75)
	var right := P(15, 75)
	for at: Vector3 in [pole, left, right]:
		_pylon(at, 10.0)
	var eight := func(laps: int, within: float) -> Callable:
		return func(f: Dictionary) -> bool:
			var m: Dictionary = f["memo"]
			var pos: Vector3 = f["pos"]
			if pos.y < 1.5 or pos.y > 7.0:
				return spoil(m, "keep between 1.5 and 7 m: the eight starts again")
			if Vector2(pos.x, pos.z + 75.0).length() > 45.0:
				return spoil(m, "too far from the poles: the eight starts again")
			if not m.has("since"):
				m["since"] = f["time"]
				m["going"] = true
			if within > 0.0 and f["time"] - m["since"] > within:
				return spoil(m, "slower than %d seconds: again" % within)
			var a := sweep(m, "l", left, pos)
			var b := sweep(m, "r", right, pos)
			return a <= -360.0 * laps + 25.0 and b >= 360.0 * laps - 25.0
	return [
		_step("Fly to the ball, 15 m short of the pole.", {"at": P(0, 15, 3.0), "r": 1.8, "hold": 1.0}),
		_step("Orbit: once round the pole with the nose on it, sliding left: roll left, and yaw right to keep the pole in the middle of the picture. Keep 8 to 20 m from it and 2 to 6 m up.",
				{"ok": _orbit(pole, 1.0, true, 0.0)}),
		_step("The same the other way: slide right, yaw left, the nose on the pole.", {"ok": _orbit(pole, -1.0, true, 0.0)}),
		_step("Now orbit it flying forward, the pole on your right, once round in under 12 seconds: roll and yaw together, a little back stick to hold the nose up.",
				{"ok": _orbit(pole, 1.0, false, 12.0)}),
		_step("Figure eight, north of here: anticlockwise round the left-hand pole, across the middle, clockwise round the right-hand one and back across. 1.5 to 7 m up.",
				{"ok": eight.call(1, 0.0)}),
		_step("Two more figure eights without a break, smooth and steady: under 45 seconds for both.", {"ok": eight.call(2, 45.0)}),
	]


## Once round `c`, clockwise (`sense` 1) or not, 8 to 20 m off and 2 to 6 m
## up; the nose on the pole, or along the way flown; under `within` s.
func _orbit(c: Vector3, sense: float, nose_in: bool, within: float) -> Callable:
	return func(f: Dictionary) -> bool:
		var m: Dictionary = f["memo"]
		var pos: Vector3 = f["pos"]
		var d := Vector2(pos.x - c.x, pos.z - c.z).length()
		if d < 8.0 or d > 20.0 or pos.y < 2.0 or pos.y > 6.0:
			return spoil(m, "keep 8 to 20 m from the pole and 2 to 6 m up: the orbit starts again")
		var wanted := bearing(pos, c) if nose_in else fposmod(bearing(c, pos) + 90.0 * sense, 360.0)
		if Lesson.off(f["heading"], wanted) > 40.0:
			return spoil(m, "keep the nose %s: the orbit starts again" % ("on the pole" if nose_in else "along the circle"))
		if not m.has("since"):
			m["since"] = f["time"]
			m["going"] = true
		if within > 0.0 and f["time"] - m["since"] > within:
			return spoil(m, "slower than %d seconds: again" % within)
		var swept := sweep(m, "a", c, pos) * sense
		if swept < -45.0:
			return spoil(m, "the other way round")
		return swept >= 355.0


func _drill_low() -> Array:
	_height_pole(P(9, 6), 25)
	var strip := StandardMaterial3D.new()
	strip.albedo_color = Color(0.25, 0.55, 0.18)
	Kit.box(self, P(0, 65, 0.015), Vector3(6.0, 0.03, 100.0), strip, false)
	for north: float in [15.0, 115.0]:
		for east: float in [-3.5, 3.5]:
			_cone(P(east, north))
	var gaps := [P(0, 135), P(6, 152), P(-3, 170)]
	for g: Vector3 in gaps:
		for side: float in [-1.0, 1.0]:
			Kit.box(self, g + Vector3(side * 0.7, 4.0, 0.0), Vector3(0.4, 8.0, 0.4), Kit.paint(Color(0.95, 0.5, 0.1)))
	return [
		_step("Climb into the ball, 25 m over the pad.", {"at": P(0, 0, 25.0), "r": 3.0, "hold": 1.0}),
		_step("Gravity: throttle right off and let it fall, level, at least 15 m. Then catch it, throttle up smoothly, so that the fall stops between 3 and 8 m up. Do not touch the ground.",
				{"ok": _drop(15.0, 3.0, 8.0)}),
		_step("Climb again, and this time catch it lower: the fall to stop between 1 and 3 m.", {"ok": _drop(15.0, 1.0, 3.0)}),
		_step("Grass skimming: the green strip to the north, all 100 m of it from cone to cone, under 1 m high and faster than 5 m/s the whole way, without touching.",
				{"ok": _skim()}),
		_step("Precision gaps: beyond the strip, three gaps between orange pillars, a metre wide. Line up early, slow down if you must, and go through all three in order.",
				{"ok": _gaps(gaps)}),
		_step("Slow-motion flow: fly home and stop over the pad, smooth, and never faster than 5 m/s. Being slow and exact is the drill.",
				{"at": P(0, 0, 3.0), "r": 2.5, "hold": 2.0, "ok": _slow(5.0, 100.0)}),
	]


## Throttle off for a fall of `fall` metres or more, caught between `low`
## and `high` metres up.
func _drop(fall: float, low: float, high: float) -> Callable:
	return func(f: Dictionary) -> bool:
		var m: Dictionary = f["memo"]
		var y: float = f["pos"].y
		if f["on_ground"]:
			return spoil(m, "it touched down: climb and drop again")
		if not m.has("top"):
			if f["throttle"] < 0.08 and f["climb"] < -1.0:
				m["top"] = y + 0.5 * f["climb"] * f["climb"] / 9.81
				m["going"] = true
			return false
		if f["climb"] < -0.3:
			return false
		# The fall has stopped.
		var dropped: float = m["top"] - y
		if dropped < fall:
			return spoil(m, "only %d m of fall: let it go further" % roundi(dropped))
		if y < low or y > high:
			return spoil(m, "caught at %.1f m: climb and drop again" % y)
		return true


func _skim() -> Callable:
	return func(f: Dictionary) -> bool:
		var m: Dictionary = f["memo"]
		var pos: Vector3 = f["pos"]
		var north := -pos.z
		var on := absf(pos.x) < 3.5 and north > 15.0 and north < 115.0
		if not m.get("going", false):
			if on and north < 22.0:
				m["going"] = true
			return false
		if not on:
			return north >= 115.0 and absf(pos.x) < 3.5 or spoil(m, "off the strip: back to its start")
		if f["on_ground"]:
			return spoil(m, "touched: back to the start of the strip")
		if f["height"] > 1.0:
			return spoil(m, "higher than 1 m: back to the start of the strip")
		if f["speed"] < 5.0:
			return spoil(m, "slower than 5 m/s: back to the start of the strip")
		return false


func _gaps(gaps: Array) -> Callable:
	return func(f: Dictionary) -> bool:
		var m: Dictionary = f["memo"]
		var next: int = m.get("next", 0)
		for i in gaps.size():
			var g: Vector3 = gaps[i]
			if through(f, g + Vector3(0, 4.0, 0), Vector3.FORWARD, Vector2(0.5, 4.0)):
				if i == next:
					m["next"] = next + 1
					m["going"] = true
				else:
					return spoil(m, "gap %d missed: from the first again" % (next + 1))
		return m.get("next", 0) >= gaps.size()


## Never over `fastest` m/s since flying `away` m from the pad.
func _slow(fastest: float, away: float) -> Callable:
	return func(f: Dictionary) -> bool:
		var m: Dictionary = f["memo"]
		var pos: Vector3 = f["pos"]
		if Vector2(pos.x, pos.z).length() > away:
			m["going"] = true
			m["far"] = true
		if f["speed"] > fastest and m.get("far", false):
			spoil(m, "faster than %d m/s: smooth and slow, from %d m out again" % [fastest, away])
			return false
		return m.get("far", false) and f["speed"] < 0.6


# Part 2 ------------------------------------------------------------------------------

func _drill_spin() -> Array:
	for north in range(10, 81, 10):
		for east: float in [-4.0, 4.0]:
			_cone(P(east, north))
	var poles: Array = []
	for i in 6:
		poles.append(P(40, 15 + 15 * i))
		_pylon(poles[-1], 5.0)
	var back := poles.duplicate()
	back.reverse()
	return [
		_step("Take off into the ball at the start of the lane of cones.", {"at": P(0, 5, 3.0), "r": 1.5, "hold": 1.0}),
		_step("Trippy spin: up the lane to its end, straight and level, while yawing to the right round and round: at least two full turns on the way. The right stick has to follow the nose round so that you keep going north. 1.5 to 5 m up, inside the cones.",
				{"ok": _spin(1.0)}),
		_step("And back down the lane to the south, spinning to the left.", {"ok": _spin(-1.0)}),
		_step("To the ball at the foot of the poles, east of here, and face the yellow tower, S.",
				{"at": P(40, 0, 3.0), "r": 2.0, "hold": 1.0, "ok": func(f: Dictionary) -> bool: return Lesson.off(f["heading"], 180.0) < 20.0}),
		_step("Reverse slalom: up the line of six poles tail first, the nose pointing south all the way. Pass the first pole on its east side, the next on its west, and so on.",
				{"ok": _slalom(poles, Vector3.FORWARD, 180.0)}),
		_step("Turn to face the blue tower, N, and slalom back down tail first, the first pole on its east side again.", {"ok": _slalom(back, Vector3.BACK, 0.0)}),
	]


## Along the lane (north if `sense` is 1, south if -1) yawing round twice.
func _spin(sense: float) -> Callable:
	var start := 10.0 if sense > 0.0 else 80.0
	var finish := 80.0 if sense > 0.0 else 10.0
	return func(f: Dictionary) -> bool:
		var m: Dictionary = f["memo"]
		var pos: Vector3 = f["pos"]
		var north := -pos.z
		var on := absf(pos.x) < 4.0 and north > 10.0 and north < 80.0
		if not m.get("going", false):
			if on and absf(north - start) < 8.0:
				m["going"] = true
				m["from"] = f["turned"]
			return false
		if not on:
			if absf(pos.x) < 4.0 and (north - finish) * sense >= 0.0:
				if (f["turned"] - m["from"]) * sense >= 715.0:
					return true
				return spoil(m, "under two turns: from the start of the lane again")
			return spoil(m, "out of the lane: from its start again")
		if pos.y < 1.5 or pos.y > 5.0:
			return spoil(m, "keep 1.5 to 5 m up: from the start of the lane again")
		return false


## Past `poles` in order, flying along `way` tail first with the nose on
## `nose`, the first on its east side and then alternately.
func _slalom(poles: Array, way: Vector3, nose: float) -> Callable:
	return func(f: Dictionary) -> bool:
		var m: Dictionary = f["memo"]
		var next: int = m.get("next", 0)
		if next >= poles.size():
			return true
		var p: Vector3 = poles[next]
		if through(f, p + Vector3(0, 4.0, 0), way, Vector2(8.0, 4.0)):
			var east: bool = f["pos"].x > p.x
			if east != (next % 2 == 0):
				return spoil(m, "wrong side of pole %d: from the first again" % (next + 1))
			if Lesson.off(f["heading"], nose) > 50.0 or (f["vel"] as Vector3).dot(f["forward"]) > 0.0:
				return spoil(m, "nose first at pole %d: it is tail first, from the first again" % (next + 1))
			m["next"] = next + 1
			m["going"] = true
		return m.get("next", 0) >= poles.size()


## Through each opening, [middle, way, half size], in order; all within
## `within` seconds of the first if that is above 0.
func _openings(list: Array, within: float, repeats := 1) -> Callable:
	return func(f: Dictionary) -> bool:
		var m: Dictionary = f["memo"]
		var next: int = m.get("next", 0)
		var one: Array = list[next]
		if through(f, one[0], one[1], one[2]):
			if next == 0:
				m["since"] = f["time"]
				m["going"] = true
			next += 1
			m["next"] = next
			if next == list.size():
				m["done"] = int(m.get("done", 0)) + 1
				m["next"] = 0
				if m["done"] < repeats:
					m["note"] = "%d of %d" % [m["done"], repeats]
		if m.get("going", false) and within > 0.0 and m.get("next", 0) > 0 and f["time"] - m["since"] > within:
			var done: int = m.get("done", 0)
			spoil(m, "too slow: round and again")
			m["done"] = done
		return int(m.get("done", 0)) >= repeats


func _drill_dive() -> Array:
	var gate := Node3D.new()
	gate.position = P(0, 50)
	add_child(gate)
	Kit.gate(gate, Kit.lap_color(0.0), 0.0, 0, 4.0, 3.2)
	_hoop(gate, Kit.lap_color(0.15), 0, 9.0, Vector2(6.0, 4.0), true)
	gate.remove_from_group(Kit.GROUP)
	var track: Array = []
	var rings := [[P(0, 100, 14.0), 4.0], [P(0, 140, 11.0), 3.0], [P(0, 180, 8.0), 2.5]]
	for i in rings.size():
		var ring := Node3D.new()
		ring.position = Vector3(rings[i][0].x, 0.0, rings[i][0].z)
		add_child(ring)
		_dive(ring, Kit.lap_color(0.3 + 0.2 * i), 0, rings[i][0].y, rings[i][1])
		ring.remove_from_group(Kit.GROUP)
		var after := Node3D.new()
		after.position = rings[i][0] + Vector3(0, 0, -14.0)
		after.position.y = 0.0
		after.rotation.y = PI
		add_child(after)
		Kit.gate(after, Kit.lap_color(0.4 + 0.2 * i), 0.0, 0, 3.0, 2.4)
		after.remove_from_group(Kit.GROUP)
		track.append([rings[i][0], Vector3.DOWN, Vector2(rings[i][1], rings[i][1]) * 0.5])
		track.append([after.position + Vector3(0, 1.2, 0), Vector3.FORWARD, Vector2(1.5, 1.2)])
	var thread := [[P(0, 50, 9.0), Vector3.FORWARD, Vector2(3.0, 2.0)], [P(0, 50, 1.6), Vector3.BACK, Vector2(2.0, 1.6)]]
	return [
		_step("Up to the ball, south of the gate with the bar.", {"at": P(0, 25, 6.0), "r": 2.0, "hold": 1.0}),
		_step("Split-S thread: north through the ring of light over the bar, half a roll onto your back, pull through, and back south through the gate under it, within 5 seconds of the ring. Throttle off over the top, on again as you pull out.",
				{"ok": _openings(thread, 5.0)}),
		_step("Twice more, each one tighter.", {"ok": _openings(thread, 5.0, 2)}),
		_step("Precision dive track, to the north: over each tower and down through its ring, then pull out through the gate beyond. The rings get smaller and lower. All six in order.",
				{"ok": _openings(track, 0.0)}),
		_step("The track again, all of it within 25 seconds of the first ring.", {"ok": _openings(track, 25.0)}),
	]


func _drill_wall() -> Array:
	var face := 59.5
	Kit.box(self, P(0, 60, 6.0), Vector3(24.0, 12.0, 1.0), Kit.paint(Color(0.55, 0.52, 0.5)))
	for east: float in [-12.0, 12.0]:
		Kit.box(self, P(east, 60, 6.0), Vector3(0.3, 12.2, 1.2), Kit.paint(Color(0.95, 0.5, 0.1)))
	return [
		_step("Take off into the ball, the wall ahead of you.", {"at": P(0, 10, 3.0), "r": 1.5, "hold": 1.0}),
		_step("Apex wall: fly at the wall, pull up its face, go over the top with less than 3 m to spare, and down the far side close: under 4 m high within 8 m of it. Throttle off over the apex.",
				{"ok": _apex(1.0)}),
		_step("And back over it to the south, the same way.", {"ok": _apex(-1.0)}),
		_step("Aggressive wall stop: back off from the wall, then fly at the wall faster than 12 m/s and stop with less than 3 m to spare, not touching it. Hold it there a second.",
				{"hold": 1.0, "ok": _wall_stop(face, 12.0, 3.0)}),
		_step("Again, and stop closer: under 1.5 m.", {"hold": 1.0, "ok": _wall_stop(face, 12.0, 1.5)}),
		_step("Flat out now: faster than 18 m/s, and stop under 3 m.", {"hold": 1.0, "ok": _wall_stop(face, 18.0, 3.0)}),
	]


## Over the wall, north (`sense` 1) or south, low over the top and low
## behind it.
func _apex(sense: float) -> Callable:
	return func(f: Dictionary) -> bool:
		var m: Dictionary = f["memo"]
		var pos: Vector3 = f["pos"]
		var way := Vector3.FORWARD * sense
		if absf(pos.x) < 12.0 and through(f, P(0, 60, 0.0), way, Vector2(12.0, 1000.0)):
			if pos.y > 15.0:
				m.clear()
				m["note"] = "%.0f m over the top: closer, under 3 m to spare" % (pos.y - 12.0)
				return false
			m["over"] = f["time"]
			m["going"] = true
			return false
		if not m.has("over"):
			return false
		var beyond := (-pos.z - 60.0) * sense
		if beyond > 0.5 and beyond < 8.0 and pos.y < 4.0:
			return true
		if beyond > 8.0 or f["time"] - m["over"] > 4.0:
			return spoil(m, "too far from the wall on the way down: again")
		return false


## Fly at the wall faster than `fast`, stop under `near` m from its face.
func _wall_stop(face: float, fast: float, near: float) -> Callable:
	return func(f: Dictionary) -> bool:
		var m: Dictionary = f["memo"]
		var pos: Vector3 = f["pos"]
		var gap := face - (-pos.z)
		if absf(pos.x) > 12.0 or pos.y > 11.0:
			return false
		if gap < 0.35:
			return spoil(m, "touched the wall: back out and again")
		if gap > 40.0 or f["vel"].z > 1.0:
			# Too far off to count, or backing away: a new run.
			m.erase("top")
		elif f["vel"].z < 0.0 and gap > 0.0:
			m["top"] = maxf(float(m.get("top", 0.0)), f["speed"])
			if m["top"] > fast:
				m["going"] = true
		if f["speed"] < 0.5 and m.has("top") and gap < near + 4.0:
			if m["top"] <= fast:
				return spoil(m, "only %.0f m/s at the wall: faster" % m["top"])
			if gap > near:
				return spoil(m, "stopped %.1f m short: closer" % gap)
		return m.get("top", 0.0) > fast and gap < near and f["speed"] < 0.5


func _drill_hang() -> Array:
	var pole := P(0, 45)
	_pylon(pole, 30.0)
	_height_pole(P(9, 6), 10)
	var helix := func(up: bool) -> Callable:
		return func(f: Dictionary) -> bool:
			var m: Dictionary = f["memo"]
			var pos: Vector3 = f["pos"]
			var d := Vector2(pos.x - pole.x, pos.z - pole.z).length()
			var near := d > 5.0 and d < 16.0
			if not m.get("going", false):
				if near and (pos.y < 3.0 if up else pos.y > 20.0):
					m["going"] = true
				return false
			if not near:
				return spoil(m, "keep 5 to 16 m from the pole: start the helix again")
			var turns := absf(sweep(m, "a", pole, pos)) / 360.0
			return turns >= 2.9 and (pos.y > 20.0 if up else pos.y < 3.0)
	return [
		_step("Climb into the ball, 25 m up.", {"at": P(0, 0, 25.0), "r": 3.0, "hold": 1.0}),
		_step("Inverted hang time: flip onto your back and stop the rotation there, throttle right off, and hang upside down for a full second. Then roll upright, throttle up, and catch it above 3 m.",
				{"ok": _hang(1.0)}),
		_step("Two seconds of hang falls some 20 m: climb into the ball at 40 m first.", {"at": P(0, 0, 40.0), "r": 3.0, "hold": 1.0}),
		_step("Hang for two seconds this time, and catch it firmly: it comes down fast.", {"ok": _hang(2.0)}),
		_step("Helix climb: round the tall pole to the north, flying forward, three full turns rising from under 3 m to over 20 m. Keep 5 to 16 m from it.",
				{"ok": helix.call(true)}),
		_step("Helix descent: from over 20 m, three turns round the pole down to under 3 m, without stopping the turn.", {"ok": helix.call(false)}),
	]


## Upside down with the throttle off for `seconds`, then caught upright
## above 3 m.
func _hang(seconds: float) -> Callable:
	return func(f: Dictionary) -> bool:
		var m: Dictionary = f["memo"]
		var dt := tick(m, f)
		var y: float = f["pos"].y
		if f["on_ground"]:
			return spoil(m, "it touched down: climb and again")
		var upside: bool = (f["up"] as Vector3).y < -0.8
		if not m.has("hung"):
			if upside and f["throttle"] < 0.1:
				m["hang"] = float(m.get("hang", 0.0)) + dt
				m["going"] = true
				if m["hang"] >= seconds:
					m["hung"] = true
			elif m.get("hang", 0.0) > 0.0:
				var short: float = m["hang"]
				spoil(m, "%.1f seconds: hang longer, the throttle right off" % short)
				m["t"] = f["time"]
			return false
		if y < 3.0:
			return spoil(m, "caught too low: climb and again")
		return (f["up"] as Vector3).y > 0.9 and f["climb"] > -1.0


## A tall round post, striped every 2.5 m, to orbit and to judge height by.
func _pylon(at: Vector3, height: float) -> void:
	var holder := Node3D.new()
	holder.position = at
	add_child(holder)
	var red := Kit.paint(Color(0.9, 0.15, 0.1))
	var white := Kit.paint(Color(0.93, 0.93, 0.93))
	var stripes := ceili(height / 2.5)
	for i in stripes:
		var mesh := CylinderMesh.new()
		mesh.top_radius = 0.3
		mesh.bottom_radius = 0.3
		mesh.height = 2.5
		var part := MeshInstance3D.new()
		part.mesh = mesh
		part.material_override = red if i % 2 == 0 else white
		part.position = Vector3(0.0, 1.25 + 2.5 * i, 0.0)
		holder.add_child(part)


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
