extends SceneTree
## The flight director's pure functions, headless:
##   godot --headless --path godot -s tests/flight_director_test.gd
## Prints each check and quits with 1 if any failed.

const FD := preload("res://flight_director.gd")

var _failed := 0


func _check(what: String, ok: bool, detail := "") -> void:
	print("%s  %s %s" % ["ok  " if ok else "FAIL", what, detail])
	if not ok:
		_failed += 1


func _initialize() -> void:
	# Level, facing north: no bank, no pitch.
	var m := FD.measure(Basis())
	_check("level measures level", m.length() < 1e-3, str(m))
	# Nose down 20 degrees (a turn about the right-hand X axis).
	m = FD.measure(Basis(Vector3.RIGHT, deg_to_rad(-20.0)))
	_check("nose down reads as negative pitch", absf(m.y + 20.0) < 0.1 and absf(m.x) < 0.1, str(m))
	# Banked right 30 degrees (about the nose, -Z, clockwise seen from behind).
	m = FD.measure(Basis(Vector3.FORWARD, deg_to_rad(30.0)))
	_check("bank right reads as positive bank", absf(m.x - 30.0) < 0.1 and absf(m.y) < 0.1, str(m))

	# Hover: no acceleration wanted, level at 1 g.
	var c := FD.thrust_attitude(Vector3.ZERO, Basis(), 30.0)
	_check("hover is level at 1 g", absf(c.x) < 0.01 and absf(c.y) < 0.01 and absf(c.z - 1.0) < 0.01, str(c))
	# Speed up northwards (straight ahead) at 3 m/s²: nose down.
	c = FD.thrust_attitude(Vector3(0, 0, -3.0), Basis(), 60.0)
	_check("forward is nose down", c.y < -15.0 and c.y > -18.5 and absf(c.x) < 0.1, str(c))
	# East (to the right) at 9.81 m/s²: 45 degrees right, clipped to 30.
	c = FD.thrust_attitude(Vector3(G(), 0, 0), Basis(), 60.0)
	_check("to the right is bank right", absf(c.x - 45.0) < 0.5 and absf(c.y) < 0.5, str(c))
	c = FD.thrust_attitude(Vector3(G(), 0, 0), Basis(), 30.0)
	_check("bank kept within the tilt limit", absf(c.x - 30.0) < 0.5, str(c))
	# Flying north, asked to speed up and turn right beyond the tilt: the turn first.
	c = FD.thrust_attitude(Vector3(4.0, 0, -9.0), Basis(), 30.0, Vector3(0, 0, -5))
	_check("turning comes before speeding up", c.x > 20.0 and c.x < 26.0 and c.y < -10.0 and c.y > -25.0, str(c))
	# Facing east, the same push east is nose down instead.
	c = FD.thrust_attitude(Vector3(3.0, 0, 0), Basis(Vector3.UP, deg_to_rad(-90.0)), 60.0)
	_check("heading turns the commands", c.y < -15.0 and absf(c.x) < 0.5, str(c))
	# A dive asks for no less than a quarter g.
	c = FD.thrust_attitude(Vector3(0, -20.0, 0), Basis(), 30.0)
	_check("never pushes down", c.z > 0.24, str(c))

	# Plane: flying north, a push to the right banks right; above, climbs.
	var p := FD.plane_attitude(Vector3(5.0, 0, 0), Vector3(0, 0, -15.0), Vector3.ZERO, Vector3(0, 10, -40), 15.0)
	_check("plane banks into the turn and climbs", p.x > 20.0 and p.x < 35.0 and p.y > 10.0, str(p))

	# A gate 30 m north, flown through northwards.
	var gate := Vector3(0, 2, -30)
	var a: Array = FD.gate_aim(gate, Vector3.FORWARD, Vector3(0, 2, 0), 10.0, 0.8)
	_check("on the axis the aim is on it ahead", (a[0] as Vector3).distance_to(Vector3(0, 2, -10)) < 0.01, str(a))
	a = FD.gate_aim(gate, Vector3.FORWARD, Vector3(20, 2, -28), 10.0, 0.8)
	_check("off to the side the aim stays in front", (a[0] as Vector3).z > -30.0 + 0.8 * 18.0 - 0.01 and absf(a[1] - 20.0) < 0.01, str(a))
	a = FD.gate_aim(gate, Vector3.FORWARD, Vector3(0.5, 2, -27), 10.0, 0.8)
	_check("close and lined up it goes through", (a[0] as Vector3).z < -30.0, str(a))

	# A leg to a waypoint: the aim never passes the waypoint.
	a = FD.segment_aim(Vector3.ZERO, Vector3(0, 0, -20), Vector3(1, 0, -15), 10.0)
	_check("a leg's aim stops at its end", (a[0] as Vector3).distance_to(Vector3(0, 0, -20)) < 0.01 and absf(a[1] - 1.0) < 0.01, str(a))

	# A circle of radius 20 at 10 m/s: the line's acceleration is v²/r inwards.
	var points := PackedVector3Array()
	var speeds := PackedFloat32Array()
	for i in 200:
		var t := TAU * i / 200.0
		points.append(Vector3(20.0 * cos(t), 3.0, 20.0 * sin(t)))
		speeds.append(10.0)
	var near: Array = FD.closest_on_line(points, 0, points.size(), Vector3(25, 3, 0))
	_check("nearest on the line", near[0] == 0 or near[0] == 199, str(near))
	_check("distance off the line", absf(near[2] - 5.0) < 0.05, str(near))
	var on: Array = FD.along_line(points, 0, 0.0, 20.0 * PI)
	_check("half way round the line", (on[2] as Vector3).distance_to(Vector3(-20, 3, 0)) < 0.2, str(on))
	var acc := FD.line_acceleration(points, speeds, 0, 0.0)
	_check("bend's acceleration", absf(acc.length() - 5.0) < 0.5 and acc.x < -4.0, str(acc))
	# Held to 2 m/s² the circle (r 20) is flown at most at sqrt(40).
	var held := FD.speed_profile(points, speeds, 2.0)
	_check("speed held to the bend", absf(held[17] - sqrt(40.0)) < 0.1, str(held[17]))
	# Through a gate at (25, 3, 0) the line (at x 20) is held half way in.
	var held_in := FD.hold_in(points, 0, Vector3(25, 3, 0), 0.5, 10.0)
	_check("held in at the gate", held_in[0].distance_to(Vector3(22.5, 3, 0)) < 0.01, str(held_in[0]))
	_check("not held in further on", held_in[50].distance_to(points[50]) < 0.01 and held_in[150].distance_to(points[150]) < 0.01)
	_check("held in a little nearby", held_in[5].distance_to(points[5]) > 0.3 and held_in[195].distance_to(points[195]) > 0.3, "%s %s" % [held_in[5], points[5]])
	# Window: searching only from a quarter round finds nothing nearer than there.
	near = FD.closest_on_line(points, 50, 50, Vector3(25, 3, 0))
	_check("search window", near[0] == 50 and near[1] == 0.0, str(near))

	# The whole of it: a craft hovering south of the circle, line source.
	var fd := FD.new()
	fd.tilt_limit = 60.0
	var line := PackedVector4Array()
	for i in points.size():
		line.append(Vector4(points[i].x, points[i].y, points[i].z, speeds[i]))
	fd.update(0.02, Vector3(0, 3, 30), Vector3.ZERO, Basis(), line, PackedVector3Array(), PackedVector3Array(), -1, "", null, -1)
	_check("line source", fd.source == FD.LINE and fd.label == "RACING LINE", fd.label)
	_check("speed cue from the line", absf(fd.speed - 10.0) < 0.01, str(fd.speed))
	_check("towards the line: nose down", fd.pitch < -5.0, "pitch %.1f bank %.1f" % [fd.pitch, fd.bank])
	# No source.
	fd.update(0.02, Vector3.ZERO, Vector3.ZERO, Basis(), PackedVector4Array(), PackedVector3Array(), PackedVector3Array(), -1, "", null, -1)
	_check("no source", fd.source == FD.NONE)
	# Waypoint, off to the east: bank right, named by its number.
	fd.update(0.02, Vector3.ZERO, Vector3.ZERO, Basis(), PackedVector4Array(), PackedVector3Array(), PackedVector3Array(), -1, "", Vector3(30, 0, 0), 2)
	_check("waypoint source", fd.source == FD.WAYPOINT and fd.label == "WP 2" and fd.bank > 5.0, "%s bank %.1f" % [fd.label, fd.bank])
	# A gate beats the waypoint, and switching is smoothed.
	var before: float = fd.bank
	fd.update(0.02, Vector3.ZERO, Vector3.ZERO, Basis(), PackedVector4Array(), PackedVector3Array([Vector3(-30, 0, 0)]), PackedVector3Array([Vector3.LEFT]), 0, "GATE 1", Vector3(30, 0, 0), 2)
	_check("gate source", fd.source == FD.GATE and fd.label == "GATE 1")
	_check("switch is smooth", absf(fd.bank - before) < 8.0, "%.1f -> %.1f" % [before, fd.bank])
	print("flight director: %s" % ("all passed" if _failed == 0 else "%d failed" % _failed))
	quit(1 if _failed > 0 else 0)


func G() -> float:
	return 9.81
