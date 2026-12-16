extends RefCounted
## The flight director (F8): the bank and pitch to fly, and the speed, to
## follow a path, as a business jet's flight director gives them, drawn on
## the glass cockpit display by osd.gd.
##
## The path is taken from what there is, in this order:
##
## 1. the racing line (racing_line.gd), if it has been worked out for this
##    course and drone: followed from the gate before the next one to the
##    next, at the speeds the line was planned for;
## 2. the next gate of the race: a path along the gate's axis into its
##    opening, from the side the craft is on, closing in from the side as
##    a funnel when the craft is off to one side;
## 3. the waypoint of a mission PX4 or ArduPilot is flying, as the firmware
##    tells it (`get_fc_status`): along the leg from the waypoint before
##    (from where the craft was, for the first).
##
## Guidance: a point on the path some way ahead (the lookahead, longer at
## speed) is chased: the velocity wanted is the speed for the path towards
## that point, and the acceleration wanted closes the difference from the
## velocity flown in a time set by the lookahead (pure pursuit), plus what
## the path itself turns and speeds up by. With gravity added that is the
## thrust a multirotor or the helicopter must point, which gives the bank
## and the nose-down to fly at the craft's present heading, within its
## tilt limit; for the plane the bank is that of a level turn giving the
## sideways part, the pitch the climb wanted plus the wing's angle of
## attack. Everything put out is smoothed, the more so for a moment after
## the path changes source.
##
## The functions marked static are pure and tested headless
## (tests/flight_director_test.gd).

enum { NONE, LINE, GATE, WAYPOINT }
const SOURCE_NAMES := ["", "RACING LINE", "GATE", "WAYPOINT"]

const G := 9.81
## Shortest lookahead (m) and the lookahead per m/s of speed (s).
const LOOK_MIN := 5.0
const LOOK_MIN_PLANE := 30.0
const LOOK_TIME := 0.9
## How fast the commands follow (s), and after a change of source.
const SMOOTH := 0.08
const SMOOTH_SWITCH := 0.4
const SWITCH_TIME := 1.2
## Plane: the steepest bank and climb asked for, degrees.
const PLANE_BANK := 55.0
const PLANE_CLIMB := 20.0
## Speeds for gates and waypoints, m/s: a multirotor round gates takes
## what its tilt allows on a turn of this radius (m), within these.
const GATE_TURN := 14.0
const GATE_SPEED_MIN := 4.0
const GATE_SPEED_MAX := 15.0
const WAYPOINT_SPEED := 5.0
const PLANE_SPEED := 16.0
## Through a gate the line is followed this much nearer the middle of the
## opening than it runs, faded out over this distance (m) either side.
const GATE_HOLD_IN := 0.5
const GATE_HOLD_REACH := 10.0
## Braking into a waypoint, m/s².
const WAYPOINT_BRAKE := 1.5

## What the craft is: "multirotor", "heli" or "plane".
var kind := "multirotor"
## Steepest tilt (multirotor, heli), degrees.
var tilt_limit := 30.0
## Throttle stick that hovers (multirotor, heli): the throttle cue.
var hover_throttle := 0.5

# --- What it puts out, each update ------------------------------------------
var source := NONE
## The source as named on the display ("RACING LINE", "GATE 3", "WP 2").
var label := ""
## Commanded bank (right positive) and pitch (nose up positive), degrees.
var bank := 0.0
var pitch := 0.0
## The craft's own bank and pitch, measured the same way.
var now_bank := 0.0
var now_pitch := 0.0
## Thrust wanted, in g (multirotor, heli), and the throttle stick for it
## (-1 for the plane).
var thrust := 1.0
var throttle := -1.0
## Speed to fly, m/s.
var speed := 0.0
## Heading to point the nose, degrees from north, clockwise.
var heading := 0.0
## The point chased, and how far the craft is off the path, m.
var aim := Vector3.ZERO
var off_path := 0.0

# --- Kept between updates -----------------------------------------------------
var _line_points := PackedVector3Array()
var _line_speeds := PackedFloat32Array()
var _line_key := 0
var _line_tilt := -1.0
## Index of the line's point nearest each gate's opening.
var _gate_index := PackedInt32Array()
var _gate_key := ""
## The gate being flown to and the way through it chosen for it.
var _gate_at := Vector3.INF
var _gate_axis := Vector3.ZERO
## The waypoint, and where the leg to it starts.
var _wp_at := Vector3.INF
var _wp_from := Vector3.ZERO
var _since_switch := 100.0
var _last_label := ""
var _climb_trim := 0.0
var _alpha := 0.05
var _filled := false


## One update: `dt` the time flown, the craft's place, velocity and attitude;
## the racing line (points with speeds, empty if none), the race's gate
## openings (centres and the way through, in lap order), the next gate's
## index and name (-1 if no race), and the firmware's waypoint (null if none)
## with its number (-1 if not known).
func update(dt: float, place: Vector3, velocity: Vector3, attitude: Basis, line: PackedVector4Array,
		gate_centres: PackedVector3Array, gate_axes: PackedVector3Array, next_gate: int, gate_name: String,
		waypoint: Variant, waypoint_seq: int) -> void:
	var measured := measure(attitude)
	now_bank = measured.x
	now_pitch = measured.y
	var plane := kind == "plane"
	var v := velocity.length()
	var look := maxf(LOOK_MIN_PLANE if plane else LOOK_MIN, v * LOOK_TIME)
	var want_speed := 0.0
	var path_accel := Vector3.ZERO
	var target := Vector3.ZERO
	var new_label := ""
	var new_source := NONE
	## The velocity wanted, when the path gives it directly (the line).
	var follow := Vector3.INF

	var near := []
	if line.size() >= 3 and not plane:
		_take_line(line, tilt_limit)
		_map_gates(gate_centres)
		var from := 0
		var count := _line_points.size()
		var n := _line_points.size()
		var windowed := next_gate >= 0 and _gate_index.size() == gate_centres.size() and gate_centres.size() >= 2
		if windowed:
			# Between the gate before the next and the next.
			from = posmod(_gate_index[posmod(next_gate - 1, _gate_index.size())] - 10, n)
			count = posmod(_gate_index[next_gate] - from, n) + 6
		near = closest_on_line(_line_points, from, count, place)
		if windowed:
			# Past the next gate's opening without going through it: the
			# gate's own guidance brings the craft back to it.
			var at := _gate_index[next_gate]
			var through := (_line_points[(at + 1) % n] - _line_points[posmod(at - 1, n)]).normalized()
			if (place - gate_centres[next_gate]).dot(through) > 1.0 and posmod(int(near[0]) - at, n) < 8:
				near = []
	if not near.is_empty():
		off_path = near[2]
		var ahead := along_line(_line_points, near[0], near[1], look)
		target = ahead[2]
		var here_speed := speed_on_line(_line_speeds, near[0], near[1])
		var soon := along_line(_line_points, near[0], near[1], maxf(2.0, v * 0.5))
		want_speed = minf(here_speed, speed_on_line(_line_speeds, soon[0], soon[1]))
		# What the line's bends ask for at the speed actually flown.
		var slower := clampf(v / maxf(here_speed, 0.1), 0.0, 1.0)
		path_accel = line_acceleration(_line_points, _line_speeds, near[0], near[1]) * slower * slower
		follow = line_velocity(_line_points, near[0], near[1], place, want_speed, look / maxf(v, 1.0))
		new_source = LINE
		new_label = SOURCE_NAMES[LINE]
	elif next_gate >= 0 and next_gate < gate_centres.size():
		var centre := gate_centres[next_gate]
		if centre.distance_to(_gate_at) > 0.01:
			# A new gate: through it from the side the craft is on, or the
			# way it is going if it is in the gate's plane.
			_gate_at = centre
			var axis := gate_axes[next_gate].normalized()
			var side := axis.dot(centre - place)
			if absf(side) < 1.0 and v > 1.0:
				side = axis.dot(velocity)
			_gate_axis = axis if side >= 0.0 else -axis
		elif _gate_axis.dot(place - centre) > 2.0 and v > 0.5 and _gate_axis.dot(velocity) > -0.5:
			# Past its plane and the gate not counted: missed. Back through
			# it from this side.
			_gate_axis = -_gate_axis
		var through := gate_aim(centre, _gate_axis, place, look, 2.5 if plane else 0.8)
		target = through[0]
		off_path = through[1]
		want_speed = PLANE_SPEED if plane else gate_speed(tilt_limit)
		new_source = GATE
		new_label = gate_name
	elif waypoint != null:
		var wp: Vector3 = waypoint
		if wp.distance_to(_wp_at) > 0.5:
			# The leg from the waypoint before, as the firmware flies it; for
			# the first, from where the craft is.
			_wp_from = _wp_at if _wp_at.is_finite() and _wp_at.distance_to(place) < wp.distance_to(place) + 50.0 else place
			_wp_at = wp
		var leg := segment_aim(_wp_from, _wp_at, place, look)
		target = leg[0]
		off_path = leg[1]
		var cruise := PLANE_SPEED if plane else WAYPOINT_SPEED
		want_speed = cruise if plane else minf(cruise, sqrt(2.0 * WAYPOINT_BRAKE * place.distance_to(wp)))
		new_source = WAYPOINT
		new_label = "WP %d" % waypoint_seq if waypoint_seq >= 0 else "WAYPOINT"

	if new_source == NONE:
		source = NONE
		label = ""
		_filled = false
		return
	if new_source != source or new_label != _last_label:
		_since_switch = 0.0
	source = new_source
	label = new_label
	_last_label = new_label
	aim = target
	_since_switch += dt

	var tau := clampf(look / maxf(2.0 * maxf(v, want_speed), 1.0), 0.6, 1.5)
	var accel := (pursuit(place, velocity, target, want_speed, tau) if follow == Vector3.INF else (follow - velocity) / tau) + path_accel
	var to := target - place
	var head := fposmod(rad_to_deg(atan2(to.x, -to.z)), 360.0) if Vector2(to.x, to.z).length() > 0.5 else heading
	var cmd: Vector3
	if plane:
		# The wing's angle of attack: how far the nose is above the path flown.
		if v > 5.0:
			var gamma := rad_to_deg(asin(clampf(velocity.y / v, -1.0, 1.0)))
			_alpha = lerpf(_alpha, now_pitch - gamma, 1.0 - exp(-dt / 2.0))
		var p := plane_attitude(accel, velocity, place, target, want_speed)
		cmd = Vector3(p.x, p.y + clampf(_alpha, -5.0, 15.0), 1.0)
	else:
		# What gravity and a mistrimmed throttle leave: the climb rate not
		# made good, taken in slowly.
		if dt > 0.0:
			_climb_trim = clampf(_climb_trim * (1.0 - 0.1 * dt) + ((target - place).normalized().y * want_speed - velocity.y) * 0.4 * dt, -3.0, 3.0)
		cmd = thrust_attitude(accel + Vector3(0.0, _climb_trim, 0.0), attitude, tilt_limit, velocity if v > 1.0 else to)
	if not _filled:
		bank = cmd.x
		pitch = cmd.y
		thrust = cmd.z
		speed = want_speed
		heading = head
		_filled = true
	var k := 1.0 - exp(-dt / (SMOOTH_SWITCH if _since_switch < SWITCH_TIME else SMOOTH))
	bank = lerpf(bank, cmd.x, k)
	pitch = lerpf(pitch, cmd.y, k)
	thrust = lerpf(thrust, cmd.z, k)
	speed = lerpf(speed, want_speed, k)
	heading = fposmod(heading + wrapf(head - heading, -180.0, 180.0) * k, 360.0)
	throttle = -1.0 if plane else clampf(hover_throttle * thrust, 0.0, 1.0)


## Forget the gate and waypoint chosen (the race restarted).
func reset() -> void:
	_gate_at = Vector3.INF
	_wp_at = Vector3.INF
	_filled = false
	_climb_trim = 0.0
	source = NONE


func _take_line(line: PackedVector4Array, tilt: float) -> void:
	var key := hash(line)
	if key == _line_key and _line_points.size() == line.size() and tilt == _line_tilt:
		return
	_line_key = key
	_line_tilt = tilt
	_line_points = PackedVector3Array()
	var planned := PackedFloat32Array()
	for p in line:
		_line_points.append(Vector3(p.x, p.y, p.z))
		planned.append(p.w)
	# The line is planned for all the thrust the craft has at any tilt; held
	# to a tilt limit (angle mode), it takes its bends slower.
	_line_speeds = speed_profile(_line_points, planned, 0.8 * G * tan(deg_to_rad(minf(tilt, 85.0))))
	_gate_key = ""


func _map_gates(centres: PackedVector3Array) -> void:
	var key := "%d_%d" % [_line_key, hash(centres)]
	if key == _gate_key:
		return
	_gate_key = key
	_gate_index = PackedInt32Array()
	for c in centres:
		_gate_index.append(int(closest_on_line(_line_points, 0, _line_points.size(), c)[0]))
	# The line grazes the gates' edges, kept only the drone's own size
	# inside them: a craft a little off it would hit them or go by. Through
	# each opening it is followed half way in from where it runs.
	for k in centres.size():
		_line_points = hold_in(_line_points, _gate_index[k], centres[k], GATE_HOLD_IN, GATE_HOLD_REACH)


# --- Pure functions ---------------------------------------------------------------

## The craft's bank (right positive) and pitch (nose up positive), degrees,
## measured as the built-in controller's angle mode measures them: from
## where "up" lies as the craft sees it.
static func measure(attitude: Basis) -> Vector2:
	var up := attitude.transposed() * Vector3.UP
	return Vector2(rad_to_deg(atan2(-up.x, up.y)), -rad_to_deg(atan2(up.z, up.y)))


## Speed for a multirotor round gates: what its tilt holds on a turn of
## GATE_TURN m.
static func gate_speed(tilt_deg: float) -> float:
	return clampf(sqrt(G * tan(deg_to_rad(minf(tilt_deg, 80.0))) * GATE_TURN), GATE_SPEED_MIN, GATE_SPEED_MAX)


## The acceleration that turns `velocity` into `speed` towards `target` in
## `tau` seconds: pure pursuit of the point.
static func pursuit(place: Vector3, velocity: Vector3, target: Vector3, speed: float, tau: float) -> Vector3:
	var to := target - place
	var want := to.normalized() * speed if to.length() > 0.01 else Vector3.ZERO
	return (want - velocity) / tau


## Bank, pitch (degrees) and thrust (g) that point a multirotor's thrust
## to give `accel` against gravity, at the heading of `attitude`, tilting
## no further than `limit` degrees, never pushing down. What lifts is kept;
## of the push across, turning (square to `going`, the way flown) comes
## before speeding up or braking along it.
static func thrust_attitude(accel: Vector3, attitude: Basis, limit: float, going := Vector3.ZERO) -> Vector3:
	var f := accel + Vector3(0.0, G, 0.0)
	f.y = maxf(f.y, 0.25 * G)
	var flat := Vector2(f.x, f.z)
	var most := f.y * tan(deg_to_rad(limit))
	if flat.length() > most:
		var way := Vector2(going.x, going.z)
		if way.length() > 0.1:
			way = way.normalized()
			var along := flat.dot(way)
			var side := flat - way * along
			if side.length() > most:
				side = side.normalized() * most
			along = signf(along) * minf(absf(along), sqrt(maxf(most * most - side.length_squared(), 0.0)))
			flat = side + way * along
		else:
			flat = flat.normalized() * most
		f.x = flat.x
		f.z = flat.y
	var up := f.normalized()
	# The nose kept at the present heading, as near as the tilt lets it.
	var forward := -attitude.z
	forward.y = 0.0
	if forward.length() < 0.1:
		forward = attitude.y
		forward.y = 0.0
	forward = forward.normalized()
	var nose := (forward - up * forward.dot(up)).normalized()
	var right := nose.cross(up)
	var wanted := Basis(right, up, -nose)
	var m := measure(wanted)
	return Vector3(m.x, m.y, f.length() / G)


## Bank and pitch (degrees, the pitch of the path to fly: the wing's angle
## of attack is added by the caller) for a plane: a level turn giving the
## sideways part of `accel`, the climb from its velocity towards `target`.
static func plane_attitude(accel: Vector3, velocity: Vector3, place: Vector3, target: Vector3, speed: float) -> Vector2:
	var flat := Vector3(velocity.x, 0.0, velocity.z)
	if flat.length() < 1.0:
		return Vector2.ZERO
	var right := flat.normalized().cross(Vector3.UP)
	var bank_deg := clampf(rad_to_deg(atan2(accel.dot(right), G)), -PLANE_BANK, PLANE_BANK)
	var to := target - place
	var climb := clampf(rad_to_deg(atan2(to.y, Vector2(to.x, to.z).length())), -PLANE_CLIMB, PLANE_CLIMB)
	return Vector2(bank_deg, climb)


## The point chased into a gate at `centre`, flown through along `axis`
## (pointing the way through) from `place`, `look` m ahead; off to one side
## the point stays out in front of the gate, `funnel` times the distance off
## the axis, so the craft swings onto the axis before it reaches the gate.
## Returns [point, distance off the axis].
static func gate_aim(centre: Vector3, axis: Vector3, place: Vector3, look: float, funnel: float) -> Array:
	var rel := place - centre
	var s := rel.dot(axis)
	var off := (rel - axis * s).length()
	# Near the axis it is straight through; from 2 m off the point stays in
	# front of the opening, and in between it slides from one to the other.
	var cap := look * clampf(1.0 - off / 2.0, 0.0, 1.0) - funnel * maxf(off - 2.0, 0.0)
	var at := minf(s + look, cap) if s < 0.0 else s + look
	return [centre + axis * at, off]


## The point `look` m ahead on the leg from `from` to `to` of the nearest
## point to `place`, at most the end. Returns [point, distance off the leg].
static func segment_aim(from: Vector3, to: Vector3, place: Vector3, look: float) -> Array:
	var leg := to - from
	var length := leg.length()
	if length < 0.01:
		return [to, place.distance_to(to)]
	var dir := leg / length
	var s := clampf((place - from).dot(dir), 0.0, length)
	return [from + dir * minf(s + look, length), place.distance_to(from + dir * s)]


## Nearest point to `place` on the closed line through `points`, among the
## `count` segments from `from`: [segment, fraction along it, distance].
static func closest_on_line(points: PackedVector3Array, from: int, count: int, place: Vector3) -> Array:
	var n := points.size()
	var best := [from, 0.0, INF]
	for k in mini(count, n):
		var i := (from + k) % n
		var a := points[i]
		var b := points[(i + 1) % n]
		var ab := b - a
		var t := clampf((place - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
		var d := place.distance_to(a + ab * t)
		if d < best[2]:
			best = [i, t, d]
	return best


## `distance` m on along the closed line from segment `i`, fraction `t`:
## [segment, fraction, point].
static func along_line(points: PackedVector3Array, i: int, t: float, distance: float) -> Array:
	var n := points.size()
	var left := distance
	for k in n:
		var a := points[i]
		var b := points[(i + 1) % n]
		var length := a.distance_to(b)
		var rest := length * (1.0 - t)
		if rest >= left and length > 1e-6:
			t += left / length
			return [i, t, a.lerp(b, t)]
		left -= rest
		i = (i + 1) % n
		t = 0.0
	return [i, t, points[i]]


## The line's speeds held to what `accel` (m/s²) allows: round each bend
## (its curvature over a few points), and speeding up and braking between,
## all round the closed line.
static func speed_profile(points: PackedVector3Array, speeds: PackedFloat32Array, accel: float) -> PackedFloat32Array:
	var n := points.size()
	var out := speeds.duplicate()
	for i in n:
		var a := points[(i + n - 2) % n]
		var b := points[i]
		var c := points[(i + 2) % n]
		var chord := a.distance_to(c) * a.distance_to(b) * b.distance_to(c)
		var bend := 2.0 * (a - b).cross(c - b).length() / chord if chord > 1e-6 else 0.0
		if bend > 1e-4:
			out[i] = minf(out[i], sqrt(accel / bend))
	for _twice in 2:
		for i in n:
			var j := (i + 1) % n
			out[j] = minf(out[j], sqrt(out[i] * out[i] + 2.0 * accel * points[i].distance_to(points[j])))
		for k in n:
			var i := n - 1 - k
			var j := (i + 1) % n
			out[i] = minf(out[i], sqrt(out[j] * out[j] + 2.0 * accel * points[i].distance_to(points[j])))
	return out


## The line with the points round `index` moved towards `centre` by
## `fraction` of how far `index` is from it, the less the further along the
## line (to nothing at `reach` m).
static func hold_in(points: PackedVector3Array, index: int, centre: Vector3, fraction: float, reach: float) -> PackedVector3Array:
	var n := points.size()
	var out := points.duplicate()
	var shift := (centre - points[index]) * fraction
	for way: int in [-1, 1]:
		var gone := 0.0
		var i := index
		for k in n / 2:
			var w := 0.5 + 0.5 * cos(PI * gone / reach)
			if gone >= reach:
				break
			if k > 0 or way > 0:
				out[i] = points[i] + shift * w
			var j := posmod(i + way, n)
			gone += points[i].distance_to(points[j])
			i = j
	return out


## The velocity to fly near the line: along it at `speed`, and back onto it
## at the distance off it over `time` (s), the lookahead's time.
static func line_velocity(points: PackedVector3Array, i: int, t: float, place: Vector3, speed: float, time: float) -> Vector3:
	var n := points.size()
	var a := points[i]
	var b := points[(i + 1) % n]
	var along := (b - a).normalized()
	var back := (a.lerp(b, t) - place) / clampf(time, 0.5, 1.5)
	back -= along * back.dot(along)
	if back.length() > maxf(speed, 3.0):
		back = back.normalized() * maxf(speed, 3.0)
	return along * speed + back


static func speed_on_line(speeds: PackedFloat32Array, i: int, t: float) -> float:
	return lerpf(speeds[i], speeds[(i + 1) % speeds.size()], t)


## The acceleration of flying the line at its own speeds there: what its
## bends and its speeding up and braking ask for.
static func line_acceleration(points: PackedVector3Array, speeds: PackedFloat32Array, i: int, t: float) -> Vector3:
	var v0 := speed_on_line(speeds, i, t)
	var step := maxf(1.5, v0 * 0.15)
	var a := along_line(points, i, t, 0.0)
	var b := along_line(points, i, t, step)
	var c := along_line(points, b[0], b[1], step)
	var t0: Vector3 = (b[2] - a[2]).normalized()
	var t1: Vector3 = (c[2] - b[2]).normalized()
	var v1 := speed_on_line(speeds, b[0], b[1])
	var dt := step / maxf(0.5 * (v0 + v1), 1.0)
	return (t1 * v1 - t0 * v0) / dt
