extends "film_base.gd"
## The technical film: airframes, flight controllers, displays, the race,
## turtle mode, the radio. FILM_PART (a comma list) picks parts while testing.

const G := 9.81
var radio: Node
## Throttle that hovers, learnt as it flies.
var hover := 0.3
## Stick curve of the controller flying: rate per unit at centre, at full
## stick (deg/s), expo.
var rate_center := 150.0
var rate_max := 720.0
var rate_expo := 0.4
var att_gain := 7.0
## The fastest it is asked to turn, rad/s.
var max_turn := 6.0
var max_yaw := 1.6
var slew := 0.7
var _rate_was := Vector3.ZERO
var music_on := false


func shoot() -> void:
	radio = root.get_node("Radio")
	# The window had not its final size when the base worked this out: at
	# 3840x2160 words and readouts are drawn twice the size, as laid out for
	# a screen 1080 high (and smaller in a small test render, to match).
	root.content_scale_factor = root.size.y / 1080.0
	print("film: picture %s, words at %.2f" % [root.size, root.content_scale_factor])
	_caption.add_theme_font_size_override("font_size", 40)
	_caption.add_theme_constant_override("outline_size", 10)
	if OS.get_environment("PACE") != "":
		pace_usec = int(OS.get_environment("PACE"))
	_radio_quiet()
	var parts := OS.get_environment("FILM_PART").split(",", false)
	if parts.is_empty():
		parts = PackedStringArray(["film2"])
	for part in parts:
		await call("part_" + part)


# --- Time ------------------------------------------------------------------------

## A firmware in a process of its own answers each 1 ms step over the
## network: the steps of a frame are then taken one by one, a millisecond of
## real time apart, not in one burst (which leaves 9 in 10 unanswered).
var paced := false
var _owed_ms := 0.0

## One frame: the sim moves on exactly 1/60 s on average (16, 17, 17 steps).
func frame() -> void:
	if drone != null and is_instance_valid(drone):
		_owed_ms += 1000.0 / FPS
		var steps := int(_owed_ms)
		_owed_ms -= steps
		if paced:
			for i in steps:
				var t := Time.get_ticks_usec()
				drone.advance(0.001)
				while Time.get_ticks_usec() - t < pace_usec:
					pass
		else:
			drone.advance(steps / 1000.0)
	await process_frame

var pace_usec := 2500


# --- The radio -------------------------------------------------------------------

func _radio_quiet() -> void:
	radio.set("playing", false)
	radio.get("_player").stop()
	radio.set("_show_until", 0.0)


# --- The pilot -------------------------------------------------------------------

func heading_of() -> float:
	var forward := -drone.global_basis.z
	return atan2(-forward.x, -forward.z)


## Stick that asks for `rate` (rad/s) on the curve of control.rs.
func stick_for(rate: float) -> float:
	var want := clampf(absf(rad_to_deg(rate)), 0.0, rate_max)
	var lo := 0.0
	var hi := 1.0
	for i in 20:
		var s := 0.5 * (lo + hi)
		var got := s * rate_center + maxf(rate_max - rate_center, 0.0) * s * (pow(s, 5) * rate_expo + s * (1.0 - rate_expo))
		if got < want:
			lo = s
		else:
			hi = s
	return signf(rate) * 0.5 * (lo + hi)


## Hold the sticks so that the craft turns towards the attitude `want`
## with thrust `throttle`.
func hold_attitude(want: Basis, throttle: float, yaw_too := true) -> void:
	var now := drone.global_basis.orthonormalized()
	var turn := (now.inverse() * want).get_rotation_quaternion()
	var angle := turn.get_angle()
	if angle > PI:
		angle -= TAU
	var vec := Vector3.ZERO
	if absf(angle) > 1e-5:
		vec = turn.get_axis() * angle
	var rate := vec * att_gain
	rate.y = vec.y * 3.0
	rate.x = clampf(rate.x, -max_turn, max_turn)
	rate.z = clampf(rate.z, -max_turn, max_turn)
	rate.y = clampf(rate.y, -max_yaw, max_yaw)
	if not yaw_too:
		rate.y = 0.0
	# No sudden asks: the mixer lifts the throttle to make room for them.
	rate.x = clampf(rate.x, _rate_was.x - slew, _rate_was.x + slew)
	rate.z = clampf(rate.z, _rate_was.z - slew, _rate_was.z + slew)
	rate.y = clampf(rate.y, _rate_was.y - 0.12, _rate_was.y + 0.12)
	_rate_was = rate
	# Body rates are nose-up, nose-left, roll-left: each stick's opposite.
	sticks(clampf(throttle, 0.0, 1.0), -stick_for(rate.z), -stick_for(rate.x), -stick_for(rate.y))


## The attitude with its thrust along `up` and its nose towards `heading`.
func basis_for(up: Vector3, heading: float) -> Basis:
	var y := up.normalized()
	var back := Vector3(sin(heading), 0.0, cos(heading))
	var x := y.cross(back)
	if x.length() < 0.05:
		x = Vector3(cos(heading), 0.0, -sin(heading))
	x = x.normalized()
	var z := x.cross(y).normalized()
	return Basis(x, y, z)


## One frame's sticks towards being at `at` with velocity `vel`, nose to
## `heading`; `push` is acceleration known to be wanted besides (a turn).
var _v_was := Vector3.ZERO
var _thr_was := 0.0
var _lean_was := 1.0
## Throttle goes with thrust to this power: 1 on the built-in controller,
## 0.5 where the throttle is the motors' signal.
var thrust_power := 1.0

func steer(at: Vector3, vel: Vector3, heading: float, max_tilt := 0.6, gain := 1.6, damp := 2.2, push := Vector3.ZERO) -> void:
	var p := drone.global_position
	var v: Vector3 = drone.get_velocity()
	# What the last frame's throttle did says what throttle hovers.
	var rose := (v.y - _v_was.y) * FPS
	_v_was = v
	if not zero_is_mid and _thr_was > 0.04 and _thr_was < 0.98 and not drone.is_on_ground() and v.length() < 12.0:
		var ratio := (rose + G) / (G * maxf(_lean_was, 0.3))
		if ratio > 0.3 and ratio < 4.0:
			hover = lerpf(hover, clampf(_thr_was / pow(ratio, thrust_power), 0.03, 0.9), 0.05)
	if drone.is_on_ground() and at.y > p.y + 0.3 and not zero_is_mid:
		# Still standing: more.
		hover = minf(hover + 0.1 / FPS, 0.8)
	if zero_is_mid:
		hover = clampf(hover + 0.05 * clampf(at.y - p.y, -2.0, 2.0) / FPS, 0.3, 0.7)
	var a: Vector3 = (at - p) * gain + (vel - v) * damp + push
	var flat := Vector2(a.x, a.z).limit_length(G * tan(max_tilt))
	var up_acc := clampf((at.y - p.y) * 4.0 + (vel.y - v.y) * 3.5 + push.y, -9.0, 12.0)
	var thrust := Vector3(flat.x, G + up_acc, flat.y)
	var want := basis_for(thrust, heading)
	# The throttle is what holds the height at the tilt it really has.
	var upright := maxf(0.3, drone.global_basis.y.normalized().y)
	var need := (G + up_acc) / G / upright
	var throttle := hover * pow(need, thrust_power)
	if zero_is_mid:
		throttle = hover + 0.5 * (pow(need, 0.5) - 1.0)
	throttle = clampf(throttle, 0.0, 1.0)
	_thr_was = throttle
	_lean_was = drone.global_basis.y.normalized().y
	hold_attitude(want, throttle)

## ArduCopter: mid-stick hovers.
var zero_is_mid := false


## Fly towards `at` (still there) for `time` seconds.
func fly_to(at: Vector3, heading: float, time: float, max_tilt := 0.5) -> void:
	for i in roundi(time * FPS):
		steer(at, Vector3.ZERO, heading, max_tilt)
		await frame()


## The smooth path through `points` as a point every half metre.
func path_of(points: Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	var last: Vector3 = points[0]
	out.append(last)
	var n := (points.size() - 1) * 400
	for i in n + 1:
		var q := _along(points, float(i) / n)
		if q.distance_to(last) >= 0.5:
			out.append(q)
			last = q
	return out


var path_at := 0

## Fly along `path` (see `path_of`) at `speed` m/s for `time` seconds, nose
## along the way, from where `path_at` stands. False once the end is reached.
func fly_path(path: PackedVector3Array, speed: float, time: float, max_tilt := 1.0) -> bool:
	for n in roundi(time * FPS):
		var p := drone.global_position
		var best := path_at
		for i in range(path_at, mini(path_at + 40, path.size())):
			if path[i].distance_squared_to(p) < path[best].distance_squared_to(p):
				best = i
		path_at = best
		if path_at >= path.size() - 3:
			return false
		var i0 := maxi(path_at - 5, 0)
		var i1 := mini(path_at + 5, path.size() - 1)
		var ia := mini(path_at + 6, path.size() - 1)
		var t0 := (path[mini(i0 + 1, path.size() - 1)] - path[i0]).normalized()
		var t1 := (path[i1] - path[i1 - 1]).normalized()
		var tangent := (path[mini(path_at + 1, path.size() - 1)] - path[path_at]).normalized()
		var bend := (t1 - t0) / maxf(0.5, path[i1].distance_to(path[i0]))
		var ahead := (path[ia] - path[maxi(ia - 1, 0)]).normalized()
		var heading := heading_of()
		if Vector2(ahead.x, ahead.z).length() > 0.3:
			heading = atan2(-ahead.x, -ahead.z)
		steer(path[mini(path_at + 1, path.size() - 1)], tangent * speed, heading, max_tilt, 3.0, 2.5, (bend * speed * speed).limit_length(7.0))
		await frame()
	return true


## A path from where the craft is through the gates `from` to `to` of the
## map's course: straight through each, a smooth bend from one to the next.
func gate_path(from: int, to: int, run := 5.0, nose := Vector3.ZERO) -> PackedVector3Array:
	var gates: Array = main.get("race").get("gates")
	var out := PackedVector3Array()
	var at: Vector3 = drone.global_position + Vector3(0, 0.6, 0)
	var way := nose if nose != Vector3.ZERO else -drone.global_basis.z
	out.append(at)
	for i in range(from, to + 1):
		var g: Node3D = gates[i % gates.size()]
		var o: Array = g.get_meta("course_opening")
		var c: Vector3 = g.global_transform * (o[0] as Vector3)
		var level: bool = g.get_meta("course_level", false)
		var n: Vector3 = (g.global_basis.y if level else g.global_basis.z).normalized()
		if n.dot(c - at) < 0.0:
			n = -n
		var straight := (c - at) * Vector3(1, 0, 1)
		if i == from and straight.length() < 25.0 and straight.normalized().dot(n) > 0.9:
			# The first one, close by: straight at it.
			n = straight.normalized()
		_bend(out, at, way, c - n * run, n)
		_bend(out, c - n * run, n, c + n * run, n)
		at = c + n * run
		way = n
	return out


## Add to `out` the curve from `a` (leaving along `ta`) to `b` (arriving
## along `tb`), a point every half metre.
func _bend(out: PackedVector3Array, a: Vector3, ta: Vector3, b: Vector3, tb: Vector3) -> void:
	var reach := a.distance_to(b)
	var m0 := ta.normalized() * reach
	var m1 := tb.normalized() * reach
	var last := out[out.size() - 1]
	var n := maxi(8, int(reach * 8.0))
	for i in range(1, n + 1):
		var t := float(i) / n
		var q := (2 * t * t * t - 3 * t * t + 1) * a + (t * t * t - 2 * t * t + t) * m0 + (-2 * t * t * t + 3 * t * t) * b + (t * t * t - t * t) * m1
		if q.distance_to(last) >= 0.5 or i == n:
			out.append(q)
			last = q


func set_rates(center: float, top: float, expo: float) -> void:
	rate_center = center
	rate_max = top
	rate_expo = expo


# --- Probes ----------------------------------------------------------------------

func part_probe() -> void:
	var Settings = load("res://settings.gd")
	for map in ["res://maps/valley.tscn", "res://maps/flat.tscn"]:
		await open(map, "racer", "builtin", "default", "classic")
		print("film: MAP ", map, " spawns ", main.get("spawns").size(), " drone at ", drone.global_position, " heading ", heading_of())
		for s in main.get("spawns"):
			print("film:   spawn ", s.name, " ", s.global_position, " yaw ", s.global_transform.basis.get_euler().y)
		var race = main.get("race")
		if race != null:
			for g in race.get("gates"):
				var o: Array = g.get_meta("course_opening")
				print("film:   gate ", g.get_meta("course_number"), " at ", g.global_transform * (o[0] as Vector3), " size ", o[1], " level ", g.get_meta("course_level", false), " facing ", -g.global_basis.z)
	# Hover throttle and a climb for each airframe.
	for craft in ["racer", "heavy", "hexa", "x8", "x12"]:
		await open("res://maps/flat.tscn", craft, "builtin")
		var ok: bool = await arm()
		var start := drone.global_position
		hover = 0.3
		var h0 := heading_of()
		for i in 6 * FPS:
			steer(start + Vector3(0, 5, 0), Vector3.ZERO, h0)
			await frame()
			if i % 30 == 29:
				print("film: %s armed %s t %.1f y %.2f hover %.3f thr %.3f size %.2f chase %.2f" % [craft, ok, i / 60.0, drone.global_position.y - start.y, hover, drone.get_sticks().x, main.get("model").size, main.get("chase_distance")])
		for i in 4 * FPS:
			steer(start + Vector3(0, 5, -30), Vector3.ZERO, h0)
			await frame()
			if i % 30 == 29:
				print("film: %s fwd t %.1f pos %s vel %s" % [craft, i / 60.0, drone.global_position - start, drone.get_velocity()])


func part_lap() -> void:
	await open("res://maps/valley.tscn", "racer", "builtin", "default", "classic")
	var ok: bool = await arm()
	hover = 0.12
	var path := gate_path(0, 6)
	path_at = 0
	var race = main.get("race")
	for i in 40:
		var more: bool = await fly_path(path, 10.0, 0.5)
		print("film: lap t %.1f at %s speed %.1f hover %.3f next %d passed %d h %.1f | %s" % [i * 0.5, drone.global_position, (drone.get_velocity() as Vector3).length(), hover, race.get("next"), race.get("gates_passed"), drone.get_height(), race.call("readout").replace("\n", " / ")])
		if not more:
			break


## Set the pilot up for the controller that is flying.
func pilot_for(controller: String, craft := "racer") -> void:
	zero_is_mid = controller == "ardupilot-sitl"
	_rate_was = Vector3.ZERO
	_v_was = Vector3.ZERO
	_thr_was = 0.0
	if controller == "builtin":
		thrust_power = 1.0
		set_rates(150.0, 720.0, 0.4)
		hover = 0.05 if craft == "racer" else 0.25
		att_gain = 7.0
	else:
		thrust_power = 0.5
		set_rates(250.0, 600.0, 0.0)
		hover = 0.5 if zero_is_mid else 0.21
		att_gain = 5.0


func part_fw() -> void:
	for fc in OS.get_environment("FW").split(",", false):
		await open("res://maps/valley.tscn", "racer", fc)
		pilot_for(fc)
		paced = fc.ends_with("-sitl")
		print("film: FW %s -> '%s' error '%s'" % [fc, drone.get_flight_controller(), main.get("fc_error")])
		var t0 := _frame
		var ok: bool = await arm_really(90.0)
		print("film: FW %s armed %s after %.1f s" % [fc, ok, (_frame - t0) / 60.0])
		var start := drone.global_position
		var h0 := heading_of()
		for i in 16:
			var goal := start + Vector3(0, 3, 0) if i < 8 else start + Vector3(0, 4, -25)
			await fly_to(goal, h0, 0.5)
			print("film: FW %s t %.1f rel %s hover %.3f thr %.3f missed %.2f armed %s motors %s" % [fc, i * 0.5, drone.global_position - start, hover, drone.get_sticks().x, drone.get_fc_missed_fraction(), drone.is_armed(), drone.get_motor_commands()])


## Arm and wait until the motors really turn: with a firmware the switch
## is on at once (`is_armed`) but the firmware may refuse for a while.
func arm_really(patience := 90.0) -> bool:
	sticks(0.0)
	await frames(10)
	if not drone.is_armed():
		drone.toggle_arm()
	for i in int(patience * FPS):
		await frame()
		if drone.is_armed() and motors_turn():
			return true
		if i % (4 * FPS) == 4 * FPS - 1:
			drone.toggle_arm()
			await frames(15)
			drone.toggle_arm()
	return false


func motors_turn() -> bool:
	for m in drone.get_motor_commands():
		if m > 0.0:
			return true
	return false


# --- Scouting and tests ------------------------------------------------------------

func part_scout() -> void:
	await open("res://maps/valley.tscn", "racer", "builtin", "default", "classic")
	readouts(false, false, false)
	var views := [
		[Vector3(0, 150, 150), Vector3(80, 0, -80)],
		[Vector3(-30, 6, 25), Vector3(0, 1, -14)],
		[Vector3(0, 3, 12), Vector3(0, 1.5, -14)],
		[Vector3(0, 3, -12), Vector3(0, 1.5, 30)],
		[Vector3(250, 120, -350), Vector3(80, 0, -80)],
		[Vector3(-150, 60, -150), Vector3(100, 0, -100)],
	]
	for v in views:
		look_from(v[0], v[1])
		caption(str(v[0]))
		roll()
		await frames(30)
		cut()
	await open("res://maps/flat.tscn", "plane", "builtin", "default", "gauntlet")
	readouts(false, false, false)
	for v in [[Vector3(0, 60, 80), Vector3(0, 0, -40)], [Vector3(6, 1.5, 3), Vector3(0, 0.3, 0)]]:
		look_from(v[0], v[1])
		roll()
		await frames(30)
		cut()
	var race = main.get("race")
	if race != null:
		for g in race.get("gates"):
			print("film: flat gate ", g.get_meta("course_number"), " ", g.global_position)
	print("film: flat spawn now ", drone.global_position, " h ", heading_of())


func part_planetest() -> void:
	await open("res://maps/flat.tscn", "plane", "builtin")
	readouts(true, false, false)
	main.get("osd").mode = 0
	main.call("_show_flight", true)
	var ok: bool = await arm()
	var start := drone.global_position
	sticks(1.0)
	await seconds(0.8)
	look_from(start + Vector3(14, 2.0, -10), start)
	roll()
	await seconds(0.4)
	drone.launch()
	for i in 150:
		camera.look_at_from_position(start + Vector3(14, 2.0, -10), drone.global_position)
		await frame()
		if i % 15 == 0:
			print("film: plane t %.2f rel %s vel %s" % [i / 60.0, drone.global_position - start, drone.get_velocity()])
	main.call("_set_view", 1)
	for i in 120:
		await frame()
	print("film: plane end rel %s vel %s" % [drone.global_position - start, drone.get_velocity()])
	cut()


## A whole roll to the right, from a hover.
func flip() -> void:
	var up_was: Vector3 = drone.global_basis.y
	var turned := 0.0
	for i in 90:
		sticks(hover * 0.6, 1.0, 0.0, 0.0)
		await frame()
		var up: Vector3 = drone.global_basis.y
		turned += up_was.angle_to(up)
		up_was = up
		if turned > deg_to_rad(325.0):
			break
	_rate_was = Vector3.ZERO


func part_fliptest() -> void:
	await open("res://maps/valley.tscn", "racer", "builtin")
	pilot_for("builtin")
	readouts(false, false, false)
	main.call("_set_view", 1)
	main.set("chase_distance", 3.0)
	var ok: bool = await arm()
	var start := drone.global_position
	var h0 := heading_of()
	roll()
	await fly_to(start + Vector3(0, 4, 0), h0, 1.5)
	for i in 15:
		steer(start + Vector3(0, 9, 0), Vector3(0, 6, 0), h0)
		await frame()
	print("film: flip from ", drone.global_position - start, " vel ", drone.get_velocity())
	await flip()
	print("film: flip done at ", drone.global_position - start, " up ", drone.global_basis.y)
	for i in 6:
		await fly_to(start + Vector3(0, 5, 0), h0, 0.25)
		print("film: after flip ", drone.global_position - start, " up.y ", drone.global_basis.y.y)
	cut()


## Put the racer on its back: a half roll low down, and the motors off.
func on_its_back(start: Vector3, h0: float, settle := 150) -> bool:
	await fly_to(start + Vector3(0, 2.2, 0), h0, 1.6)
	for i in 60:
		sticks(hover * 0.5, 1.0, 0.0, 0.0)
		await frame()
		if drone.global_basis.y.y < -0.9:
			break
	sticks(0.0)
	drone.toggle_arm()
	for i in settle:
		await frame()
	return drone.global_basis.y.y < -0.8


func part_turtletest() -> void:
	await open("res://maps/flat.tscn", "racer", "builtin")
	pilot_for("builtin")
	readouts(true, false, false)
	main.get("osd").mode = 0
	main.call("_show_flight", true)
	var ok: bool = await arm()
	var start := drone.global_position
	var h0 := heading_of()
	look_from(start + Vector3(1.5, 0.7, 2.5), start + Vector3(0, 0.3, 0), 50.0)
	roll()
	var down: bool = await on_its_back(start, h0)
	print("film: turtle on its back ", down, " at ", drone.global_position - start, " up ", drone.global_basis.y, " ground ", drone.is_on_ground())
	camera.look_at_from_position(drone.global_position + Vector3(1.5, 0.7, 2.5), drone.global_position)
	drone.set_turtle(true)
	drone.toggle_arm()
	await frames(20)
	print("film: turtle armed ", drone.is_armed())
	for i in 180:
		sticks(0.0, 1.0, 0.0, 0.0)
		await frame()
		if i % 10 == 0:
			print("film: turtle t %.2f up.y %.2f pos %s" % [i / 60.0, drone.global_basis.y.y, drone.global_position - start])
		if drone.global_basis.y.y > 0.5:
			break
	sticks(0.0)
	await frames(40)
	drone.set_turtle(false)
	print("film: turtle upright ", drone.global_basis.y.y, " armed ", drone.is_armed())
	await frames(20)
	var p := drone.global_position
	hover = 0.05
	await fly_to(p + Vector3(0, 2, 0), heading_of(), 2.0)
	print("film: turtle after takeoff ", drone.global_position - p, " armed ", drone.is_armed())
	cut()


# --- The film ----------------------------------------------------------------------

const VALLEY := "res://maps/valley.tscn"
const FLAT := "res://maps/flat.tscn"
## The music is laid under the finished film afterwards, in one piece (see
## scripts/film/tech_sound.sh): with FILM_NO_MUSIC set the radio is shown
## but not heard, and the render carries the craft's own sound alone.
var MUSIC: float = 0.0 if OS.has_environment("FILM_NO_MUSIC") else 0.8
const PROPS := 0.45
var day := "noon"


func roll() -> void:
	super()
	radio.get("_player").stream_paused = false


func cut() -> void:
	super()
	# The music waits while nothing is kept, and so runs on across the cuts.
	if radio != null:
		radio.get("_player").stream_paused = true


## Tune the radio to `station` (by name) without touching what it remembers.
func tune(station: String) -> void:
	var stations: Array = radio.get("stations")
	for i in stations.size():
		if stations[i]["name"] == station:
			radio.set("station", i)
	radio.set("volume", MUSIC)
	radio.get("_player").volume_linear = MUSIC * MUSIC
	radio.set("playing", true)
	radio.call("_play")
	radio.get("_player").stream_paused = not _rolling
	radio.set("_show_until", 0.0)


## The radio's own line, top right: shown or not (it times itself by the
## real clock, which a film does not keep).
func radio_line(on: bool) -> void:
	radio.set("_show_until", 1e12 if on else 0.0)


func scene(map: String, craft: String, fc: String, time := "", track := "") -> void:
	await open(map, craft, fc, day if time == "" else time, track)
	root.content_scale_factor = root.size.y / 1080.0
	pilot_for(fc, craft)
	paced = fc.ends_with("-sitl")
	readouts(false, false, false)
	drone.set_sound_volume(PROPS)
	radio_line(false)


func display(mode: int, on := true) -> void:
	main.get("osd").mode = mode
	main.call("_show_flight", on)


func chase(distance: float, pitch := 0.3, yaw := 0.0) -> void:
	main.call("_set_view", 1)
	main.set("chase_distance", distance)
	main.set("chase_pitch", pitch)
	main.set("chase_yaw", yaw)


func part_film() -> void:
	tune("Jazz Electro")
	await shot_title()
	await shot_airframe("racer", "5\" racer, 0.65 kg", 3.3, 1.1, true)
	await shot_airframe("heavy", "Heavy quad, 15\" props, 8 kg", 2.4, 3.4)
	await shot_airframe("hexa", "Hexacopter, 2.8 kg", 2.4, 2.4)
	await shot_airframe("x8", "Coaxial quad, 14 kg", 2.4, 3.4)
	await shot_airframe("x12", "Coaxial hexa, 24 kg", 2.6, 4.4)
	await shot_plane()
	await shot_controller("builtin", "Flight controller: built-in", "noon")
	await shot_controller("betaflight", "Flight controller: Betaflight, in-process", "morning")
	await shot_controller("betaflight-sitl", "Flight controller: Betaflight SITL", "noon")
	await shot_controller("ardupilot-sitl", "Flight controller: ArduPilot SITL", "golden")
	await shot_controller("px4-sitl", "Flight controller: PX4 SITL", "noon")
	await shot_lap()
	await shot_turtle()
	await shot_tracks()
	await shot_citadel()
	await shot_radio()
	await shot_end()


func part_a() -> void:
	tune("Jazz Electro")
	await shot_controller("builtin", "Flight controller: built-in", "noon")
	await shot_lap()
	await shot_turtle()
	await shot_tracks()


func part_b() -> void:
	tune("Jazz Electro")
	await shot_controller("betaflight-sitl", "Flight controller: Betaflight SITL", "noon")
	await shot_controller("ardupilot-sitl", "Flight controller: ArduPilot SITL", "golden")
	await shot_controller("px4-sitl", "Flight controller: PX4 SITL", "noon")
	await shot_turtle()


func part_c() -> void:
	tune("Jazz Electro")
	await shot_lap()
	await shot_turtle()


func part_d() -> void:
	tune("Jazz Electro")
	await shot_tracks()
	await shot_citadel()
	await shot_radio()
	await shot_end()


func shot_title() -> void:
	await scene(VALLEY, "racer", "builtin", "", "classic")
	title("POLOT")
	caption("Multirotor and fixed-wing flight simulator")
	roll()
	await fly_camera([Vector3(-170, 70, -170), Vector3(-120, 45, -150)], [Vector3(100, 0, -100), Vector3(110, 0, -110)], 3.0)
	cut()
	title("")


func shot_airframe(craft: String, text: String, time: float, distance: float, with_flip := false) -> void:
	await scene(VALLEY, craft, "builtin", "", "classic")
	var ok: bool = await arm()
	print("film: airframe %s armed %s" % [craft, ok])
	var start := drone.global_position
	var h0 := heading_of()
	chase(distance, 0.22, 2.5)
	caption(text)
	sticks(0.0)
	await frames(20)
	roll()
	var n := roundi(time * FPS)
	var i := 0
	while i < n:
		var t := i / float(FPS)
		main.set("chase_yaw", 2.5 + 0.35 * t)
		if t < 0.3:
			sticks(0.0)
		elif with_flip and t > 1.5 and t < 1.52:
			for k in 14:
				steer(start + Vector3(0, 9, 0), Vector3(0, 6, 0), h0)
				await frame()
			await flip()
			i += 14 + 30
			start.y += 2.0
			continue
		elif with_flip:
			steer(start + Vector3(0, 3.0, 0), Vector3.ZERO, h0)
		else:
			var along := maxf(0.0, t - 0.8) * 7.0
			steer(start + Vector3(0, 6.0, -along), Vector3(0, 0, -7.0 if t > 0.8 else 0.0), h0, 0.45)
		await frame()
		i += 1
	print("film: airframe %s ends at %s" % [craft, drone.global_position - start])
	cut()


func shot_plane() -> void:
	await scene(VALLEY, "plane", "builtin", "", "classic")
	# The open end of the field, nose to the south.
	drone.respawn_at(Vector3(0, 0.3, 30), PI)
	await seconds(1.5)
	await arm()
	var start := drone.global_position
	print("film: plane stands at %s, on the ground %s" % [start, drone.is_on_ground()])
	caption("Plane, 1.5 m trainer: off the catapult")
	drone.set_sound_volume(PROPS * 0.6)
	sticks(1.0)
	await seconds(0.8)
	main.call("_set_view", 1)
	var eye := start + Vector3(-6, 1.0, 9)
	look_from(eye, start + Vector3(0, 0.3, 0), 55.0)
	roll()
	await seconds(0.5)
	drone.launch()
	for i in 75:
		camera.look_at_from_position(eye, drone.global_position)
		await frame()
	chase(4.5, 0.2, 0.5)
	for i in 118:
		main.set("chase_yaw", 0.5 + i * 0.004)
		await frame()
		if i % 30 == 0:
			print("film: plane at %s, %.1f m above the ground" % [drone.global_position - start, drone.get_height()])
	cut()


func shot_controller(fc: String, text: String, time: String) -> void:
	for take in 3:
		var good: bool = await take_controller(fc, text, time, take)
		print("film: controller %s: take %d %s" % [fc, take + 1, "kept" if good else "dropped"])
		if good:
			return


func take_controller(fc: String, text: String, time: String, take: int) -> bool:
	await scene(VALLEY, "racer", fc, time, "classic")
	var name: String = drone.get_flight_controller()
	var t0 := _frame
	var ok: bool = await arm_really(90.0)
	print("film: controller %s is '%s' error '%s' armed %s after %.1f s" % [fc, name, main.get("fc_error"), ok, (_frame - t0) / 60.0])
	if not ok:
		return false
	# A firmware that has only just armed gets a moment more each take.
	sticks(0.0)
	await seconds(1.0 + 4.0 * take if fc != "builtin" else 0.2)
	var start := drone.global_position
	var race = main.get("race")
	display(2)
	chase(1.3, 0.25, 0.0)
	caption(text)
	var path := gate_path(0, 1)
	path_at = 0
	var music: float = radio.get("_player").get_playback_position()
	roll()
	await frames(10)
	await fly_path(path, 9.0, 2.25, 0.7)
	var went := drone.global_position.distance_to(start)
	print("film: controller %s went %.1f m to %s, unanswered %.2f, armed %s, motors %s, throttle %.2f" % [fc, went, drone.global_position, drone.get_fc_missed_fraction(), drone.is_armed(), drone.get_motor_commands(), drone.get_sticks().x])
	if went < 5.0 or drone.global_position.y < start.y + 0.5:
		discard()
		radio.get("_player").seek(music)
		return false
	cut()
	return true


func shot_lap() -> void:
	await scene(VALLEY, "racer", "builtin", "", "classic")
	await arm()
	var race = main.get("race")
	var path := gate_path(0, 5)
	path_at = 0
	main.call("_set_view", 0)
	readouts(true, true, false)
	var steps := [
		[2, -1, "Lap timing on a 14-gate course  ·  view: from the ground", 2.3],
		[1, -1, "View: chase", 2.4],
		[0, 0, "View: on board  ·  flight display: plain text", 2.6],
		[0, 1, "Flight display: analog", 2.5],
		[0, 2, "Flight display: digital", 2.5],
		[0, 3, "Flight display: glass cockpit", 2.8],
	]
	main.call("_set_view", 2)
	await fly_path(path, 11.0, 0.45)
	roll()
	for step in steps:
		race.call("set_marker_visible", step[0] != 2)
		if step[0] == 1:
			chase(1.4, 0.3, 0.0)
		else:
			main.call("_set_view", step[0])
		display(maxi(step[1], 0), step[1] >= 0)
		caption(step[2])
		await fly_path(path, 11.0, step[3])
		print("film: lap %s: at %s, next gate %d, %s" % [step[2], drone.global_position, race.get("next"), race.call("readout").split("\n")[0]])
	cut()


## Drop what has been kept since `roll`: the take went wrong.
func discard() -> void:
	_rolling = false
	root.disable_3d = true
	radio.get("_player").stream_paused = true


func shot_turtle() -> void:
	for take in 12:
		var good: bool = await take_turtle([1.8, 2.3, 1.4, 1.75, 1.85, 2.2, 1.1, 2.6, 1.6, 2.0, 1.25, 1.9][take])
		print("film: turtle: take %d %s" % [take + 1, "kept" if good else "dropped"])
		if good:
			return


var brisk := false

func take_turtle(height := 1.4) -> bool:
	await scene(VALLEY, "racer", "builtin")
	print("film: diag before arm: armed %s pending %s" % [drone.is_armed(), drone.is_arm_pending()])
	var armed_ok: bool = await arm()
	print("film: diag arm() %s armed %s" % [armed_ok, drone.is_armed()])
	var h0 := heading_of()
	# Over the grass, clear of the pad it starts from.
	var start := drone.global_position + Vector3(4.0, 0.0, 1.5)
	display(0)
	caption("Turtle mode: back on its feet after a crash")
	main.call("_set_view", 1)
	var eye := start + Vector3(1.0, 0.3, 1.3)
	look_from(eye, start + Vector3(0, height, 0), 55.0)
	await fly_to(start + Vector3(0, height, 0), h0, 3.5, 0.3)
	print("film: diag after climb: armed %s motors %s sticks %s at %s ground %s" % [drone.is_armed(), drone.get_motor_commands(), drone.get_sticks(), drone.global_position - start, drone.is_on_ground()])
	var music: float = radio.get("_player").get_playback_position()
	roll()
	for i in (6 if brisk else 20):
		steer(start + Vector3(0, height, 0), Vector3.ZERO, h0)
		camera.look_at_from_position(eye, drone.global_position)
		await frame()
	for i in 60:
		sticks(hover * 0.5, 1.0, 0.0, 0.0)
		camera.look_at_from_position(eye, drone.global_position)
		await frame()
		if drone.global_basis.y.y < -0.9:
			break
	print("film: diag rolled to up %s at %s" % [drone.global_basis.y, drone.global_position - start])
	sticks(0.0)
	drone.toggle_arm()
	var aim := drone.global_position
	print("film: diag motors off with up %s at %s armed %s" % [drone.global_basis.y, drone.global_position - start, drone.is_armed()])
	for i in (42 if brisk else 55):
		aim = aim.lerp(drone.global_position, 0.2)
		camera.look_at_from_position(eye, aim)
		await frame()
		if i % 6 == 0:
			print("film: diag fall %d up.y %.2f y %.2f armed %s" % [i, drone.global_basis.y.y, drone.global_position.y - start.y, drone.is_armed()])
	var lay: float = drone.global_basis.y.y
	print("film: turtle: lies with up.y %.2f" % lay)
	if lay > -0.7:
		discard()
		radio.get("_player").seek(music)
		return false
	drone.set_turtle(true)
	drone.toggle_arm()
	for i in (14 if brisk else 30):
		camera.look_at_from_position(eye, aim)
		await frame()
	var took := -1
	for i in 240:
		sticks(0.0, 0.6, 0.0, 0.0)
		aim = aim.lerp(drone.global_position, 0.2)
		camera.look_at_from_position(eye, aim)
		await frame()
		if drone.global_basis.y.y > 0.2:
			took = i + 1
			break
	sticks(0.0)
	# Until it stands still on its feet, and a moment more.
	var still := 0
	for i in 90:
		aim = aim.lerp(drone.global_position, 0.2)
		camera.look_at_from_position(eye, aim)
		await frame()
		still = still + 1 if drone.global_basis.y.y > 0.97 else 0
		if still >= (10 if brisk else 25):
			break
	var stands: float = drone.global_basis.y.y
	print("film: turtle: stick held %d frames, then up.y %.2f with the mode still on, armed %s" % [took, stands, drone.is_armed()])
	if took < 8 or stands < 0.9:
		discard()
		radio.get("_player").seek(music)
		return false
	drone.set_turtle(false)
	var p := drone.global_position
	var h := heading_of()
	pilot_for("builtin")
	for i in (48 if brisk else 75):
		steer(p + Vector3(0, 1.0, 0), Vector3.ZERO, h)
		aim = aim.lerp(drone.global_position, 0.2)
		camera.look_at_from_position(eye, aim)
		await frame()
	print("film: turtle: flew again to %s" % [drone.global_position - p])
	cut()
	return true


func shot_tracks() -> void:
	await scene(VALLEY, "racer", "builtin", "", "figure_eight")
	var race = main.get("race")
	print("film: track '%s'" % main.get("track_name"))
	if race == null:
		return
	var mid := Vector3.ZERO
	var gates: Array = race.get("gates")
	for g in gates:
		mid += g.global_position / gates.size()
	var wide := 0.0
	for g in gates:
		wide = maxf(wide, g.global_position.distance_to(mid))
	print("film: track middle %s, reach %.0f m" % [mid, wide])
	caption("Generated race tracks: ten layouts")
	var eyes := []
	for i in 5:
		var a := 0.6 + i * 0.2
		eyes.append(mid + Vector3(sin(a), 0.0, cos(a)) * (wide * 1.5 + 20.0) + Vector3(0, wide * 0.35 + 8.0, 0))
	roll()
	await fly_camera(eyes, [mid], 2.3, 50.0, false)
	cut()


func shot_citadel() -> void:
	await scene("res://maps/citadel.tscn", "racer", "builtin", "morning")
	caption("Maps: the Citadel")
	roll()
	await fly_camera([Vector3(700, 120, 300), Vector3(640, 90, 120)], [Vector3(0, 120, 0), Vector3(0, 110, 0)], 2.5, 70.0, false)
	cut()


func shot_radio() -> void:
	await scene(VALLEY, "racer", "builtin", "golden", "classic")
	await arm()
	var start := drone.global_position
	var h0 := heading_of()
	chase(1.3, 0.2, 2.6)
	await fly_to(start + Vector3(0, 12, -20), h0, 3.0)
	caption("Radio: folders of your own music are the stations")
	# What is on, as the radio says it when it starts a song.
	var now: Dictionary = radio.get("stations")[radio.get("station")]
	radio.call("_say", "%s  (%d of %d)\n%s" % [now["name"], now["at"] + 1, now["songs"].size(), radio.call("_title", now["songs"][now["at"]])])
	radio_line(true)
	roll()
	for i in 245:
		if i == 105:
			tune("Rave")
			radio_line(true)
		main.set("chase_yaw", 2.6 + i * 0.006)
		steer(start + Vector3(0, 12, -20 - i * 0.08), Vector3(0, 0, -4.8), h0, 0.4)
		await frame()
	cut()
	radio_line(false)


func shot_end() -> void:
	await scene(VALLEY, "racer", "builtin", "noon", "classic")
	title("POLOT")
	caption("")
	roll()
	await fly_camera([Vector3(260, 110, -360), Vector3(230, 80, -330)], [Vector3(80, 0, -80), Vector3(90, 10, -90)], 3.2)
	cut()
	title("")


func part_turtlevariants() -> void:
	for push in [1.0, 0.6, 0.4]:
		for until in [0.0, 0.4]:
			await scene(VALLEY, "racer", "builtin")
			pilot_for("builtin")
			await arm()
			var start := drone.global_position
			var h0 := heading_of()
			await fly_to(start + Vector3(0, 1.4, 0), h0, 1.6)
			for i in 60:
				sticks(hover * 0.5, 1.0, 0.0, 0.0)
				await frame()
				if drone.global_basis.y.y < -0.9:
					break
			sticks(0.0)
			drone.toggle_arm()
			await frames(75)
			var lay: float = drone.global_basis.y.y
			var side: Vector3 = drone.global_basis.y
			drone.set_turtle(true)
			drone.toggle_arm()
			await frames(30)
			var took := -1
			for i in 300:
				sticks(0.0, push, 0.0, 0.0)
				await frame()
				if drone.global_basis.y.y > until:
					took = i
					break
			sticks(0.0)
			var p1 := drone.global_position
			await frames(60)
			print("film: variant push %.2f until %.1f: lay %.2f (up %s), took %d frames, after 1 s up.y %.2f, moved %.2f m" % [push, until, lay, side, took, drone.global_basis.y.y, drone.global_position.distance_to(p1)])


func part_t() -> void:
	tune("Jazz Electro")
	await shot_turtle()


func part_scout2() -> void:
	await scene(VALLEY, "racer", "builtin", "noon", "classic")
	var c := Vector3(104, 8, 34)
	for a in 8:
		var ang := a * TAU / 8.0
		look_from(c + Vector3(sin(ang) * 55.0, 12.0, cos(ang) * 55.0), c, 60.0)
		caption("from angle %d deg (x+ = 90)" % roundi(rad_to_deg(ang)))
		roll()
		await frames(20)
		cut()
	look_from(c + Vector3(0, 160, 1), c, 60.0)
	caption("from above, north (-z) up")
	roll()
	await frames(20)
	cut()


# --- The second cut: 40 seconds ------------------------------------------------------

## The dive tower of the valley's course, at the edge of the wood, and the
## half circle flown round it on its open side: from the north by the west
## to the south, a fifth of it by each multirotor.
const TOWER := Vector3(104.0, 0.0, 34.0)
const ORBIT_RADIUS := 30.0
const ORBIT_HEIGHT := 13.5
const ORBIT_FROM := 170.0
const ORBIT_SHARE := 36.0
const ORBIT_TIME := 3.0


func orbit_point(angle: float) -> Vector3:
	return TOWER + Vector3(sin(angle) * ORBIT_RADIUS, ORBIT_HEIGHT, cos(angle) * ORBIT_RADIUS)


## How many frames have been kept so far.
func kept_frames() -> int:
	var total := 0
	for part in _kept:
		total += part.y - part.x
	if _rolling:
		total += _frame - 1 - _from
	return total


## Fly in a straight line to `to` at `speed`, speeding up and slowing down
## gently, nose to `heading`.
func glide_to(to: Vector3, speed: float, heading: float) -> void:
	var from := drone.global_position
	var way := to - from
	var length := way.length()
	if length < 0.5:
		return
	var dir := way / length
	const ACC := 2.5
	var gone := 0.0
	var v := 0.0
	while gone < length:
		var brake := sqrt(2.0 * ACC * maxf(length - gone, 0.0))
		v = minf(minf(v + ACC / FPS, speed), maxf(brake, 0.3))
		gone += v / FPS
		steer(from + dir * minf(gone, length), dir * v, heading, 0.5)
		await frame()
	await fly_to(to, heading, 1.0)


func shot_orbit(index: int, craft: String, text: String, distance: float) -> void:
	await scene(VALLEY, craft, "builtin", "noon", "classic")
	var ok: bool = await arm()
	var from := deg_to_rad(ORBIT_FROM + ORBIT_SHARE * index)
	var pace := deg_to_rad(ORBIT_SHARE) / ORBIT_TIME * ORBIT_RADIUS
	var enter := from - deg_to_rad(22.0)
	var heading_at := func(angle: float) -> float: return atan2(-cos(angle), sin(angle))
	var start := drone.global_position
	var h0 := heading_of()
	# Up, over to where it joins the circle, and round.
	await glide_to(start + Vector3(0, 17.0, 0), 5.0, h0)
	var join := orbit_point(enter)
	var over := atan2(-(join.x - start.x), -(join.z - start.z))
	await glide_to(join, 10.0, over)
	await fly_to(join, heading_at.call(enter), 2.0)
	print("film: orbit %s armed %s, joins the circle at %s, %.2f m from the place, %.1f m above the ground" % [craft, ok, drone.global_position, drone.global_position.distance_to(join), drone.get_height()])
	caption(text)
	main.call("_set_view", 1)
	film_camera(true)
	camera.fov = 55.0
	var shot := roundi(ORBIT_TIME * FPS)
	var worst := 0.0
	var lowest := 1000.0
	var angle_first := 0.0
	var trim := 0.0
	var rolled := -1
	for i in 20 * FPS:
		var t := i / float(FPS)
		var p := drone.global_position
		var v: Vector3 = drone.get_velocity()
		# Where it is on the circle; it is held to the circle and to its
		# height there, and to its pace along it.
		var angle := atan2(p.x - TOWER.x, p.z - TOWER.z)
		var along := Vector3(cos(angle), 0.0, -sin(angle))
		var out := Vector3(sin(angle), 0.0, cos(angle))
		var going := v.dot(along)
		var wanted := pace * minf(t / 1.5, 1.0)
		if t > 0.8:
			trim = clampf(trim + 0.04 * (wanted - going), -3.0, 3.0)
		steer(orbit_point(angle), along * (wanted + trim), heading_at.call(angle), 0.5, 2.2, 2.6, -out * going * going / ORBIT_RADIUS)
		# The camera: outside the circle and behind the craft, the tower beyond.
		var eye := p + out * distance * 0.75 - along * distance * 0.65 + Vector3(0, distance * 0.22, 0)
		var top := TOWER + Vector3(0, 8.0, 0)
		var look := ((p - eye).normalized() * 0.7 + (top - eye).normalized() * 0.3).normalized()
		camera.look_at_from_position(eye, eye + look)
		if rolled < 0 and wrapf(angle - from, -PI, PI) >= 0.0:
			roll()
			rolled = i
			angle_first = angle
			print("film: orbit %s rolls %.1f s after joining, at %.1f degrees and %.2f m/s (wanted %.2f)" % [craft, t, rad_to_deg(angle), going, pace])
		if rolled >= 0:
			worst = maxf(worst, absf(Vector2(p.x - TOWER.x, p.z - TOWER.z).length() - ORBIT_RADIUS))
			lowest = minf(lowest, drone.get_height())
			if i - rolled >= shot:
				break
		await frame()
	cut()
	var q := drone.global_position
	var swept := rad_to_deg(wrapf(atan2(q.x - TOWER.x, q.z - TOWER.z) - angle_first, -PI, PI))
	print("film: orbit %s flew %.1f degrees of the circle from %.1f, at most %.2f m off its radius, never lower than %.1f m above what is below" % [craft, swept, rad_to_deg(angle_first), worst, lowest])


func part_orbits() -> void:
	tune("Jazz Electro")
	await shot_orbits()


func shot_orbits() -> void:
	await shot_orbit(0, "racer", "5\" racer, 0.65 kg", 1.2)
	await shot_orbit(1, "heavy", "Heavy quad, 15\" props, 8 kg", 3.4)
	await shot_orbit(2, "hexa", "Hexacopter, 2.8 kg", 2.6)
	await shot_orbit(3, "x8", "Coaxial quad, 14 kg", 3.4)
	await shot_orbit(4, "x12", "Coaxial hexa, 24 kg", 4.2)


func part_film2() -> void:
	brisk = true
	tune("Jazz Electro")
	await shot2_title()
	await shot_orbits()
	await shot2_plane()
	await shot2_controller("builtin", "Flight controller: built-in", "noon")
	await shot2_controller("betaflight", "Flight controller: Betaflight, in-process", "morning")
	await shot2_controller("betaflight-sitl", "Flight controller: Betaflight SITL", "noon")
	await shot2_controller("ardupilot-sitl", "Flight controller: ArduPilot SITL", "golden")
	await shot2_controller("px4-sitl", "Flight controller: PX4 SITL", "noon")
	await shot2_lap()
	await shot_turtle()
	await shot2_radio()
	await shot2_end()


func part_rest2() -> void:
	brisk = true
	tune("Jazz Electro")
	await shot2_title()
	await shot2_plane()
	await shot2_controller("builtin", "Flight controller: built-in", "noon")
	await shot2_controller("betaflight", "Flight controller: Betaflight, in-process", "morning")
	await shot2_controller("betaflight-sitl", "Flight controller: Betaflight SITL", "noon")
	await shot2_controller("ardupilot-sitl", "Flight controller: ArduPilot SITL", "golden")
	await shot2_controller("px4-sitl", "Flight controller: PX4 SITL", "noon")
	await shot2_lap()
	await shot_turtle()
	await shot2_radio()
	await shot2_end()


func shot2_title() -> void:
	await scene(VALLEY, "racer", "builtin", "", "classic")
	title("POLOT")
	caption("Multirotor and fixed-wing flight simulator")
	roll()
	await fly_camera([Vector3(-170, 70, -170), Vector3(-135, 52, -156)], [Vector3(100, 0, -100), Vector3(108, 0, -108)], 2.0, 70.0, false)
	cut()
	title("")


func shot2_plane() -> void:
	await scene(VALLEY, "plane", "builtin", "", "classic")
	# The open end of the field, nose to the south.
	drone.respawn_at(Vector3(0, 0.3, 30), PI)
	await seconds(1.5)
	await arm()
	var start := drone.global_position
	caption("Plane, 1.5 m trainer: off the catapult")
	drone.set_sound_volume(PROPS * 0.6)
	sticks(1.0)
	await seconds(0.8)
	main.call("_set_view", 1)
	var eye := start + Vector3(-6, 1.0, 9)
	look_from(eye, start + Vector3(0, 0.3, 0), 55.0)
	roll()
	await seconds(0.3)
	drone.launch()
	for i in 62:
		camera.look_at_from_position(eye, drone.global_position)
		await frame()
	chase(4.5, 0.2, 0.5)
	for i in 88:
		main.set("chase_yaw", 0.5 + i * 0.004)
		await frame()
	print("film: plane ends %s from where it stood, %.1f m above the ground" % [drone.global_position - start, drone.get_height()])
	cut()


func shot2_controller(fc: String, text: String, time: String) -> void:
	for take in 3:
		var good: bool = await take2_controller(fc, text, time, take)
		print("film: controller %s: take %d %s" % [fc, take + 1, "kept" if good else "dropped"])
		if good:
			return


func take2_controller(fc: String, text: String, time: String, take: int) -> bool:
	await scene(VALLEY, "racer", fc, time, "classic")
	var name: String = drone.get_flight_controller()
	var t0 := _frame
	var ok: bool = await arm_really(90.0)
	print("film: controller %s is '%s' error '%s' armed %s after %.1f s" % [fc, name, main.get("fc_error"), ok, (_frame - t0) / 60.0])
	if not ok:
		return false
	# A firmware that has only just armed gets a moment more each take.
	sticks(0.0)
	await seconds(1.0 if fc != "builtin" else 0.2)
	var start := drone.global_position
	display(2)
	chase(1.3, 0.25, 0.0)
	caption(text)
	var path := gate_path(0, 1)
	path_at = 0
	# Off the ground first; the shot is of it flying.
	await fly_path(path, 9.0, 0.7, 0.7)
	if drone.global_position.y < start.y + 0.25:
		print("film: controller %s did not lift: motors %s, throttle %.2f" % [fc, drone.get_motor_commands(), drone.get_sticks().x])
		return false
	roll()
	await fly_path(path, 9.0, 1.3, 0.7)
	var went := drone.global_position.distance_to(start)
	print("film: controller %s went %.1f m to %s, unanswered %.2f, armed %s, throttle %.2f" % [fc, went, drone.global_position, drone.get_fc_missed_fraction(), drone.is_armed(), drone.get_sticks().x])
	if went < 4.0 or drone.global_position.y < start.y + 0.5:
		discard()
		return false
	cut()
	return true


func shot2_lap() -> void:
	await scene(VALLEY, "racer", "builtin", "", "classic")
	await arm()
	var race = main.get("race")
	var path := gate_path(0, 2)
	path_at = 0
	main.call("_set_view", 0)
	readouts(true, true, false)
	var steps := [
		[0, "Lap timing  ·  flight display: plain text", 1.4],
		[1, "Flight display: analog", 1.4],
		[2, "Flight display: digital", 1.4],
		[3, "Flight display: glass cockpit", 1.5],
	]
	display(0)
	await fly_path(path, 12.5, 0.6)
	roll()
	for step in steps:
		display(step[0])
		caption(step[1])
		await fly_path(path, 12.5, step[2])
		print("film: lap %s: at %s, next gate %d, %s" % [step[1], drone.global_position, race.get("next"), race.call("readout").split("\n")[0]])
	cut()


func shot2_radio() -> void:
	await scene(VALLEY, "racer", "builtin", "golden", "classic")
	await arm()
	var start := drone.global_position
	var h0 := heading_of()
	chase(1.3, 0.2, 2.6)
	await fly_to(start + Vector3(0, 12, -20), h0, 3.0)
	caption("Radio: folders of your own music are the stations")
	var now: Dictionary = radio.get("stations")[radio.get("station")]
	radio.call("_say", "%s  (%d of %d)\n%s" % [now["name"], now["at"] + 1, now["songs"].size(), radio.call("_title", now["songs"][now["at"]])])
	radio_line(true)
	roll()
	for i in 170:
		if i == 72:
			tune("Rave")
			radio_line(true)
			print("film: station changes at %.3f" % (kept_frames() / float(FPS)))
		main.set("chase_yaw", 2.6 + i * 0.006)
		steer(start + Vector3(0, 12, -20 - i * 0.08), Vector3(0, 0, -4.8), h0, 0.4)
		await frame()
	cut()
	radio_line(false)


func shot2_end() -> void:
	await scene(VALLEY, "racer", "builtin", "noon", "classic")
	title("POLOT")
	caption("")
	roll()
	await fly_camera([Vector3(260, 110, -360), Vector3(240, 90, -340)], [Vector3(80, 0, -80), Vector3(86, 6, -86)], 2.0, 70.0, false)
	cut()
	title("")


func part_fc2() -> void:
	brisk = true
	tune("Jazz Electro")
	await shot2_controller("betaflight", "Flight controller: Betaflight, in-process", "morning")
	await shot2_controller("betaflight-sitl", "Flight controller: Betaflight SITL", "noon")
	await shot2_controller("px4-sitl", "Flight controller: PX4 SITL", "noon")
	await shot2_lap()


func part_t2() -> void:
	brisk = true
	tune("Jazz Electro")
	await shot_turtle()
