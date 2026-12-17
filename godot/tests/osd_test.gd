extends SceneTree
## The flight displays (osd.gd), headless, at 3840x2160:
##   godot --headless --path godot -s tests/osd_test.gd
## Each mode is drawn for 600 frames with everything moving as in flight.
## What does not move must be drawn once, not every frame; prints what the
## script's drawing costs a frame (the main thread's share before the
## renderer) and quits with 1 if a check failed.

class Timed extends "res://osd.gd":
	var spent := 0
	var calls := 0
	var still_calls := 0

	func _ready() -> void:
		super._ready()
		_still.draw.connect(func() -> void: still_calls += 1)

	func _draw() -> void:
		var t := Time.get_ticks_usec()
		super._draw()
		spent += Time.get_ticks_usec() - t
		calls += 1


var _failed := 0


func _check(what: String, ok: bool, detail := "") -> void:
	print("%s  %s %s" % ["ok  " if ok else "FAIL", what, detail])
	if not ok:
		_failed += 1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var holder := Control.new()
	holder.size = Vector2(3840, 2160)
	root.add_child(holder)
	var osd := Timed.new()
	holder.add_child(osd)
	osd.controller = "built-in"
	osd.craft = "racer"
	osd.volts = 16.4
	osd.armed = true
	osd.has_target = true
	osd.target_name = "GATE 3"
	osd.lap = "LAP 1   0:12.30   gate 3 / 9"
	osd.wind = Vector3(3, 0, 1)
	osd.fov = 90.0
	for mode in [3, 2, 1]:
		osd.mode = mode
		for i in 30:
			_animate(osd, i)
			await process_frame
		osd.spent = 0
		osd.calls = 0
		osd.still_calls = 0
		for i in 600:
			_animate(osd, i)
			await process_frame
		_check("mode %d drawn every frame" % mode, osd.calls >= 590, "(%d)" % osd.calls)
		_check("mode %d still parts drawn once" % mode, osd.still_calls == 0, "(again %d times)" % osd.still_calls)
		print("     mode %d (%s): %.3f ms a frame" % [mode, osd.NAMES[mode], osd.spent / 1000.0 / maxi(1, osd.calls)])
	# What the still parts say changes: they are drawn again.
	osd.still_calls = 0
	osd.controller = "Betaflight SITL"
	_animate(osd, 0)
	await process_frame
	await process_frame
	_check("still parts drawn again for a new controller", osd.still_calls == 1, "(%d)" % osd.still_calls)
	print("osd: %s" % ("all good" if _failed == 0 else "%d FAILED" % _failed))
	quit(1 if _failed > 0 else 0)


## Values that change every frame, as in flight.
func _animate(osd: Control, i: int) -> void:
	var t := i / 120.0
	osd.attitude = Basis.from_euler(Vector3(0.2 * sin(t), t * 0.7, 0.4 * sin(t * 1.3)))
	osd.sight = osd.attitude
	osd.velocity = Vector3(12.0 * sin(t), 1.5 * cos(t * 2.0), -18.0)
	osd.place = Vector3(100.0 * sin(t * 0.1), 20.0 + 5.0 * sin(t), -30.0 * t)
	osd.above_ground = 3.0 + sin(t)
	osd.throttle = 0.5 + 0.4 * sin(t * 3.0)
	osd.amps = 20.0 + 10.0 * sin(t * 3.0)
	osd.used_mah += 0.1
	osd.advance(1.0 / 120.0)
