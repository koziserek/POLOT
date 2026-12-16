extends SceneTree
## The racing lines shipped with the game, headless:
##   godot --headless --path godot -s tests/racing_lines_test.gd
## They must be from the planner the game has (else they are stale: work
## them out again with tools/precompute_racing_lines.gd), and read back as
## lines. Prints each check and quits with 1 if any failed.

# Loaded once running: it names the Radio autoload, which a script run
# with -s does not know as it is compiled.
var RacingLine: GDScript

var _failed := 0


func _check(what: String, ok: bool, detail := "") -> void:
	print("%s  %s %s" % ["ok  " if ok else "FAIL", what, detail])
	if not ok:
		_failed += 1


func _initialize() -> void:
	RacingLine = load("res://racing_line.gd")
	_check("the planner's version is the game's", Drone.racing_line_version() == RacingLine.VERSION,
			"(planner %d, racing_line.gd %d)" % [Drone.racing_line_version(), RacingLine.VERSION])

	# Kept to the centimetre: what goes in comes back.
	var line := PackedVector4Array()
	for i in 500:
		var a := TAU * i / 500.0
		line.append(Vector4(-412.345 + 60.0 * cos(a), 31.2 + 4.0 * sin(3.0 * a), 870.5 + 40.0 * sin(a), 10.0 + 25.0 * absf(sin(a))))
	var back: Array = RacingLine.decode(RacingLine.encode(line, Vector2(23.4, 0.0)))
	var worst := 0.0
	for i in line.size():
		worst = maxf(worst, (back[0][i] - line[i]).abs().length())
	_check("a line comes back to the centimetre", back[0].size() == line.size() and worst < 0.01 and absf(back[1].x - 23.4) < 1e-4, "(off by %.4f)" % worst)

	_check("the shipped lines are there", ResourceLoader.exists(RacingLine.SHIPPED))
	var data: Resource = load(RacingLine.SHIPPED) if ResourceLoader.exists(RacingLine.SHIPPED) else null
	if data:
		var version: int = data.get_meta("version", 0)
		_check("they are from this planner", version == RacingLine.VERSION, "(shipped %d, planner %d)" % [version, RacingLine.VERSION])
		var lines: Dictionary = data.get_meta("lines", {})
		_check("there are some", lines.size() > 100, "(%d)" % lines.size())
		var bad := 0
		var shortest := INF
		for key: String in lines:
			var got: Array = RacingLine.decode(lines[key])
			var points: PackedVector4Array = got[0]
			var lap: Vector2 = got[1]
			if points.size() < 3 or not (lap.x > 0.0 and lap.x < 3600.0) or lap.y != 0.0:
				bad += 1
			shortest = minf(shortest, lap.x)
			# Each step a sensible length: nothing jumps.
			for i in points.size():
				if Vector3(points[i].x - points[i - 1].x, points[i].y - points[i - 1].y, points[i].z - points[i - 1].z).length() > 5.0:
					bad += 1
					break
		_check("each reads back as a clear lap", bad == 0, "(%d bad, shortest lap %.1f s)" % [bad, shortest])
		_check("found by key", not RacingLine.shipped(lines.keys()[0]).is_empty() if not lines.is_empty() else false)
	quit(1 if _failed > 0 else 0)
