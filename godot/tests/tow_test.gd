extends SceneTree
## A tow flight, headless and off the clock:
##   godot --headless --path godot -s tests/tow_test.gd
## The mission on the flat field, nobody at the sticks: the towplane takes
## the glider up to 60 m and lets it go, the glider flies to its spot and
## lands there, the tug lands back on the field. On the way: both craft and
## the line are drawn where the sim has them, Tab changes the craft the
## cameras look from and back, and the readout says what goes on.
## Quits with 1 if a check failed.

const RELEASE := 60.0
const SPOT := Vector2(-150.0, -250.0)
## Sim seconds a frame, and the longest the whole mission may take.
const STEP := 0.25
const LONGEST := 420.0

var _failed := 0
var _main: Node


func _check(what: String, ok: bool, detail := "") -> void:
	print("%s  %s %s" % ["ok  " if ok else "FAIL", what, detail])
	if not ok:
		_failed += 1


func _initialize() -> void:
	_run.call_deferred()


func _press(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	_main._unhandled_input(event)


func _run() -> void:
	_main = (load("res://main.tscn") as PackedScene).instantiate()
	_main.extra_args = PackedStringArray(["--map=res://maps/flat.tscn", "--tow=watch,tug,%d" % RELEASE, "--tow-spot=%d,%d" % [SPOT.x, SPOT.y]])
	root.add_child(_main)
	_main.scripted = true
	var drone: Node3D = _main.drone
	var tow: Node3D = _main.tow
	_check("the flight is a tow", tow != null and drone.is_towing())
	if tow == null:
		quit(1)
		return
	drone.set_manual_clock(true)
	drone.advance(0.05)
	await process_frame
	await process_frame
	var state: Dictionary = drone.get_tow()
	_check("the pilot starts with the towplane", state.get("active") == "tug" and drone.get_airframe() == "tug" and state.get("glider") == "glider")
	_check("the map has no course in the way", _main.race == null)
	var start: Vector3 = drone.global_position
	var tug: Node3D = tow.models["tug"]
	var glider: Node3D = tow.models["glider"]
	var behind: Vector3 = tug.global_transform.affine_inverse() * glider.global_position
	_check("the glider stands behind the tug on the line", absf(behind.x) < 0.5 and behind.z > 19.0 and behind.z < 22.0, "(%.1f m behind)" % behind.z)
	_check("the tug's model is where the craft is", tug.global_position.distance_to(drone.global_position) < 0.01)
	var hooks: PackedVector3Array = state["hooks"]
	var line: MeshInstance3D = tow._line
	_check("the line is drawn from hook to hook", line.visible and line.global_position.distance_to(0.5 * (hooks[0] + hooks[1])) < 0.1
			and absf(line.global_basis.y.length() - hooks[0].distance_to(hooks[1])) < 0.1, "(%.2f m long)" % line.global_basis.y.length())
	_check("the landing spot is marked", Vector2(tow.spot().x, tow.spot().z).distance_to(SPOT) < 0.01 and absf(tow.spot().y) < 0.01
			and tow._spot.global_position.distance_to(tow.spot()) < 0.01)
	_check("nothing stands in the programs' way on the flat field", tow.blocked() == "" and state.get("blocked") == "", "(%s)" % tow.blocked())
	_check("the keys are in the help", _main.HELP.any(func(section: Array) -> bool: return not section.is_empty() and section[0] == "Tow flight"))

	var t := 0.0
	var released_at := -1.0
	var release_height := 0.0
	var most := 0.0
	var tabbed := 0
	var phases := {}
	while t < LONGEST:
		drone.advance(STEP)
		t += STEP
		await process_frame
		state = drone.get_tow()
		most = maxf(most, state["tension"])
		for craft: String in ["tug", "glider"]:
			phases[state[craft + "_phase"]] = true
		if released_at < 0.0 and state["line"] != "attached":
			released_at = t
			release_height = glider.global_position.y
			_check("the line was let go, not broken", state["line"] == "released", "(%s)" % state["line"])
			_check("and is no longer drawn", not line.visible)
			_check("the readout says so", (_main.hud_race.text as String).contains("RELEASED"), _main.hud_race.text.replace("\n", " / "))
		if tabbed == 0 and glider.global_position.y > 20.0:
			# In the climb: over to the glider.
			_check("the readout shows the tow", (_main.hud_race.text as String).contains("ON TOW") and (_main.hud_race.text as String).contains("climbing on tow"),
					_main.hud_race.text.replace("\n", " / "))
			_check("on tow the glider's model follows the tug's", glider.global_position.distance_to(tug.global_position) < 22.0 and tug.global_position.y > 15.0)
			var camera_before: Vector3 = _main.camera.global_position
			_press(KEY_TAB)
			drone.advance(0.002)
			await process_frame
			await process_frame
			state = drone.get_tow()
			_check("Tab goes over to the glider", state["active"] == "glider" and tow.active == "glider" and drone.get_airframe() == "glider" and drone.is_glider())
			_check("the node is the glider now", drone.global_position.distance_to(glider.global_position) < 0.01 and _main.model == glider)
			_check("the camera looks from the glider", _main.camera.global_position.distance_to(glider.global_transform * (glider.camera_at as Vector3)) < 0.05
					and _main.camera.global_position.distance_to(camera_before) > 10.0)
			_check("the tug is drawn on, ahead", tug.global_position.distance_to(glider.global_position) > 15.0 and tug.global_position.distance_to(state["companion"].origin) < 0.01)
			_check("its program still flies it", state["glider_phase"] == "on tow" and state["line"] == "attached")
			tabbed = 1
		elif tabbed == 1 and glider.global_position.y > 35.0:
			_press(KEY_TAB)
			drone.advance(0.002)
			await process_frame
			await process_frame
			_check("Tab again goes back to the tug", drone.get_tow()["active"] == "tug" and _main.model == tug and drone.global_position.distance_to(tug.global_position) < 0.01)
			tabbed = 2
		if state["tug_phase"] == "landed" and state["glider_phase"] == "landed":
			break

	print("the mission took %.0f s; released at %.0f s, the glider %.1f m up; %.1f N at the most on a link of %.1f N; phases seen: %s" % [
			t, released_at, release_height, most, state["weak_link"], ", ".join(phases.keys())])
	_check("Tab was tried both ways", tabbed == 2)
	_check("the glider was let go at the height asked", released_at > 0.0 and absf(release_height - RELEASE) < 8.0, "(%.1f m)" % release_height)
	_check("the weak link was never near its load", most < 0.8 * float(state["weak_link"]), "(%.1f N)" % most)
	_check("both have landed", state["tug_phase"] == "landed" and state["glider_phase"] == "landed", "(%s, %s after %.0f s)" % [state["tug_phase"], state["glider_phase"], t])
	var off := Vector2(glider.global_position.x, glider.global_position.z).distance_to(SPOT)
	_check("the glider stopped by its spot", off < 25.0, "(%.1f m from it)" % off)
	_check("the right way up", glider.global_basis.y.y > 0.9 and glider.global_position.y < 0.5)
	var home := Vector2(tug.global_position.x - start.x, tug.global_position.z - start.z).length()
	_check("the tug stopped on the field it left", home < 60.0 and tug.global_position.y < 0.6 and tug.global_basis.y.y > 0.95, "(%.1f m from its start)" % home)
	_main.queue_free()
	await process_frame
	quit(1 if _failed else 0)
