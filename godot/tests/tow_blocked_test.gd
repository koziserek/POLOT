extends SceneTree
## A tow where there is no room for it, headless and off the clock:
##   godot --headless --path godot -s tests/tow_blocked_test.gd
## Among the citadel's walls the programs' ways are blocked (the tug's
## oval is 580 m long and 120 m wide): the tug's program stays on the
## ground and the readout says why, where it used to fly into the walls.
## Quits with 1 if a check failed.

const MAP := "res://maps/citadel_simple.tscn"

var _failed := 0


func _check(what: String, ok: bool, detail := "") -> void:
	print("%s  %s %s" % ["ok  " if ok else "FAIL", what, detail])
	if not ok:
		_failed += 1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var main: Node = (load("res://main.tscn") as PackedScene).instantiate()
	main.extra_args = PackedStringArray(["--map=" + MAP, "--tow=watch,tug,100"])
	root.add_child(main)
	main.scripted = true
	var drone: Node3D = main.drone
	var tow: Node3D = main.tow
	_check("the flight is a tow", tow != null and drone.is_towing())
	if tow == null:
		quit(1)
		return
	drone.set_manual_clock(true)
	drone.advance(0.05)
	await process_frame
	await process_frame
	var start: Vector3 = drone.global_position
	var state: Dictionary = drone.get_tow()
	_check("the programs' way is blocked here", str(state.get("blocked", "")).contains("choose open ground"), "(%s)" % state.get("blocked", ""))
	# Ten seconds on, nobody at the sticks: nothing has moved.
	for i in 40:
		drone.advance(0.25)
		await process_frame
	state = drone.get_tow()
	var moved := drone.global_position.distance_to(start)
	_check("the tug's program has not set off", state["tug_phase"] == "blocked" and moved < 0.1, "(%s, %.2f m)" % [state["tug_phase"], moved])
	_check("the glider waits behind it", state["glider_phase"] == "on tow" and state["line"] == "attached")
	_check("the readout says why", (main.hud_race.text as String).contains("CHOOSE OPEN GROUND") and (main.hud_race.text as String).contains("tug: blocked"),
			main.hud_race.text.replace("\n", " / "))
	main.queue_free()
	await process_frame
	quit(1 if _failed else 0)
