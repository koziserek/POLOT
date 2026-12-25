extends RefCounted
## What the start screen chose, kept between runs in `user://settings.cfg`.
## `main.gd` flies with these when it was started from the start screen;
## started directly (a `--map=` on the command line, a test) it uses the
## map's own defaults and whatever the command line says.

const FILE := "user://settings.cfg"

## The airframes of the sim (`Airframe` in crates/core), by its own names
## for them.
const DRONES := {
	"racer": "5\" racer, 6S, 0.65 kg",
	"whoop": "Tiny whoop, 65 mm, 1S, 23 g",
	"air75": "BetaFPV Air75 whoop, 75 mm, 1S, 35 g",
	"kayoumini": "Kayoumini 2.5\", 2S, 84 g",
	"three": "3\" quad, 4S, 0.22 kg",
	"longrange": "7\" long range, 6S, 0.95 kg",
	"heavy": "Heavy quad, 15\" props, 8 kg",
	"hexa": "Hexacopter, 10\" props, 2.8 kg",
	"x8": "Coaxial quad (4x2), 15\" props, 14 kg",
	"x12": "Coaxial hexa (6x2), 15\" props, 24 kg",
	"plane": "Plane, 1.5 m trainer, 1.8 kg",
	"wing": "Flying wing, 1.1 m, pusher, 4S, 1.0 kg: fast; catapult, belly landing",
	"glider": "Glider, 2.8 m, no motor, 2.4 kg: launched up a line; throttle = airbrakes",
	"tug": "Towplane, 2.0 m, 6S, 4.2 kg: as much thrust as weight, three big wheels",
	"aerobat": "Aerobatic plane, 1.2 m, 4S, 1.5 kg: rolls fast, hangs on its propeller",
	"heli": "Helicopter, 700 size, 12S, 3.8 kg",
}
## Those of them that fly on a wing (`Drone.is_plane()`): the trainer, the
## flying wing, the glider, the towplane and the aerobatic plane.
const PLANES := ["plane", "wing", "glider", "tug", "aerobat"]
## A tow flight (main.gd's `tow`): who the pilot is, and what can tow.
const TOW_ROLES := {
	"": "No tow: fly the drone chosen",
	"tug": "Tow: fly the tug, the glider follows",
	"glider": "Tow: fly the glider behind the tug",
	"watch": "Tow: watch the mission (both fly themselves)",
}
## (Not the 7 inch quad, though it has a hook: it is too light to get the
## glider off the ground.)
const TOW_TUGS := ["tug", "heavy", "hexa", "x8", "x12"]
const CONTROLLERS := ["builtin", "betaflight", "betaflight-sitl", "betaflight-hitl", "ardupilot-sitl", "px4-sitl", "px4-autonomy", "rotorflight-sitl"]
const CONTROLLER_NAMES := {
	"builtin": "Built-in (simple, no setup)",
	"betaflight": "Betaflight, in-process",
	"betaflight-sitl": "Betaflight SITL (separate process)",
	"betaflight-hitl": "Betaflight on your flight controller (hardware in the loop, USB)",
	"ardupilot-sitl": "ArduPilot SITL (ArduCopter, acro)",
	"px4-sitl": "PX4 SITL (acro)",
	"px4-autonomy": "PX4 SITL, autonomy setup (offboard, missions, failsafes)",
	"rotorflight-sitl": "Rotorflight SITL (helicopter)",
}

## The GPS a flight controller that navigates by it (PX4, ArduPilot, Betaflight) is
## given: the truth, or a receiver as real ones are, which wanders by a
## metre or two and loses its fix under a roof (`Drone.set_gps`).
const GPS_KINDS := {
	"ideal": "Ideal (the true position, always)",
	"realistic": "Realistic (wanders 1-2 m, lost under cover)",
}

## What a radio's switches do beyond the sticks (`radio_switches.gd`): the
## RadioMaster Boxer's layout (arm on SE, channel 9, and the switches and
## knobs set out there), or the usual one (arm on channel 5, nothing else).
const RADIO_LAYOUTS := {
	"auto": "Automatic: the Boxer's for a RadioMaster Boxer by USB, else the usual one",
	"boxer": "RadioMaster Boxer: arm SE (ch 9), modes SB, turtle SA, readout SC, camera SD, reset SF, camera angle S1, view S2",
	"usual": "Usual: arm on channel 5, the other switches unused",
}

## How the battery behaves (`Drone.set_battery_mode`).
const BATTERY_MODES := {
	"emptying": "Emptying (sags under load and runs down, as a real pack)",
	"sagging": "Sagging (sags under load, never runs down)",
	"infinite": "Infinite (always full)",
}

static var from_menu := false
## Two pilots on a split screen (split.gd). Not kept: each flight starts by
## the one button or the other.
static var two_players := false


## Where the flight-controller firmwares built for the sim are: the folder
## `POLOT_BETAFLIGHT_DIR` names, else `third_party/build` in the source
## tree, else (a build handed out) `firmware` beside the executable.
static func firmware_dir() -> String:
	var named := OS.get_environment("POLOT_BETAFLIGHT_DIR")
	if not named.is_empty():
		return named
	if OS.has_feature("editor"):
		return ProjectSettings.globalize_path("res://").path_join("../third_party/build").simplify_path()
	return OS.get_executable_path().get_base_dir().path_join("firmware")


## Rotorflight's SITL: beside the others when handed out, else in its own
## build folder in the source tree (`POLOT_ROTORFLIGHT_DIR` names another).
static func rotorflight_binary() -> String:
	var named := OS.get_environment("POLOT_ROTORFLIGHT_DIR")
	if not named.is_empty():
		return named.path_join("rotorflight_SITL.elf")
	var beside := firmware_dir().path_join("rotorflight_SITL.elf")
	if FileAccess.file_exists(beside):
		return beside
	return firmware_dir().path_join("../rotorflight/build/rotorflight_SITL.elf").simplify_path()


## PX4 runs from its own build folder.
static func px4_dir() -> String:
	var named := OS.get_environment("POLOT_PX4_DIR")
	return named if not named.is_empty() else firmware_dir().path_join("../px4/build/px4_sitl_default").simplify_path()


## Whether the flight controller `id` flies the airframe `drone` (a key of
## `DRONES`). Betaflight, with its stock tune, flies the small quads
## only (`Drone.use_betaflight` says so too, and falls back to the built-in
## controller). The built-in controller and ArduPilot (ArduPlane for the
## planes: the flying wing by its two elevons, the glider with no motor and
## its airbrakes on the throttle stick) fly them all.
static func controller_flies(id: String, drone_id: String) -> bool:
	if id == "betaflight" or id == "betaflight-sitl" or id == "betaflight-hitl":
		return drone_id in ["racer", "whoop", "air75", "kayoumini", "three", "longrange"]
	if id == "px4-sitl" or id == "px4-autonomy":
		# The autonomy setup's modes and failsafes are for multirotors and
		# the helicopter, not the planes. Flown by hand PX4 has the planes
		# with a motor (it is given an aileron and an elevator; the flying
		# wing's own elevons take the two together); the glider, with no
		# motor and its airbrakes, it is not set up for.
		if drone_id in PLANES:
			return id == "px4-sitl" and drone_id != "glider"
		return true
	if id == "rotorflight-sitl":
		return drone_id == "heli"
	return true


## Whether the flight controller `id` (one of `CONTROLLERS`) can be flown
## with here: the built-in one always, a firmware if it has been built.
static func controller_available(id: String) -> bool:
	match id:
		"betaflight":
			return FileAccess.file_exists(firmware_dir().path_join("libbetaflight_inprocess.so"))
		"betaflight-sitl":
			return FileAccess.file_exists(firmware_dir().path_join("betaflight_SITL.elf"))
		"ardupilot-sitl":
			return FileAccess.file_exists(firmware_dir().path_join("arducopter"))
		"px4-sitl", "px4-autonomy":
			return DirAccess.dir_exists_absolute(px4_dir())
		"rotorflight-sitl":
			return FileAccess.file_exists(rotorflight_binary())
		"betaflight-hitl":
			# A flight controller plugged in (whether its build has hardware
			# in the loop is found out on starting it).
			return Drone.flight_controller_port_present()
	return true
static var map := "res://maps/valley.tscn"
static var time := "default"
## Wind speed, km/h, and the compass bearing it blows from, degrees
## (0 = from the north, which is -Z; 90 = from the east, +X).
static var wind_kmh := 0.0
static var wind_from := 270.0
static var drone := "racer"
## A tow flight in place of the drone chosen: "" for none, or who the pilot
## is, one of `TOW_ROLES`; what tows the glider, one of `TOW_TUGS`; and the
## height above the field it is let go at, m.
static var tow := ""
static var tow_tug := "tug"
static var tow_height := 150.0
static var controller := "builtin"
## One of `GPS_KINDS`.
static var gps := "ideal"
## One of `BATTERY_MODES`.
static var battery := "emptying"
## One of `RADIO_LAYOUTS`.
static var radio_layout := "auto"
## The pilot's own pack for each drone (keys of `DRONES`), mAh; a drone not
## here flies with the pack it comes with.
static var battery_mah := {}
## The race track: "" for none, "classic" for the course a map was built
## with, or the id of one of the variants in maps/tracks.gd. And its gates.
static var track := "classic"
static var gate_size := "training"
static var gate_style := "realistic"
## How far the on-board camera is tilted up, degrees; below 0, as the
## airframe has it. Multirotors only: a plane's camera looks along its nose.
static var camera_tilt := -1.0
## How large the start screen is drawn, and the text written over the flight
## (the race and settings lines, the lessons, the help; not the flight
## display): 1 as it was made, for a screen 1080 pixels high. Below zero:
## worked out from the screen's height. The ( and ) keys change it.
static var ui_scale := -1.0
const UI_SCALE_MIN := 0.75
const UI_SCALE_MAX := 3.0
const UI_SCALE_STEP := 0.125
## The built-in controller's stick curves as the 5-inch racer flies them:
## for roll, pitch and yaw in turn the rate of turn per unit of stick round
## its centre (deg/s), the rate at full stick (deg/s), and the expo (0 a
## straight line, 1 a very soft centre). Betaflight's "actual" rates.
const STOCK_RATES := [150.0, 720.0, 0.4, 150.0, 720.0, 0.4, 150.0, 540.0, 0.3]
static var rates: Array = STOCK_RATES.duplicate()
## Which gamepad or radio is flown with and what its axes and buttons do,
## as `Drone.set_input_map` takes it: `device` its name (empty: whichever is
## found); `custom` false for the device's usual layout; else `axes` and
## `inverted` for throttle, roll, pitch and yaw (axes from 0), `deadzone`,
## `arm_kind` (0 keyboard only, 1 a switch reporting as a button, 2 a push
## button, 3 a switch on an axis, 4 the same armed on its low side) with
## `arm_index`, `reset_button` (-1: none), and `hold_kind` (a helicopter's
## throttle hold: 0 the key only, 1 a switch on axis `hold_index`, 2 the same
## held on its low side).
const STOCK_INPUT := {"device": "", "custom": false, "axes": [2, 0, 1, 3], "inverted": [0, 0, 0, 0],
	"deadzone": 0.0, "arm_kind": 3, "arm_index": 4, "reset_button": -1, "hold_kind": 0, "hold_index": 5}
static var input: Dictionary = STOCK_INPUT.duplicate(true)
## Setups (stick curves, camera tilt, the controller and its mapping, the
## flight controller) are kept by name as files here.
const SETUPS_DIR := "user://setups/"


static func load_saved() -> void:
	var file := ConfigFile.new()
	if file.load(FILE) != OK:
		return
	map = file.get_value("flight", "map", map)
	time = file.get_value("flight", "time", time)
	wind_kmh = file.get_value("flight", "wind_kmh", wind_kmh)
	wind_from = file.get_value("flight", "wind_from", wind_from)
	drone = file.get_value("flight", "drone", drone)
	tow = file.get_value("flight", "tow", tow)
	tow_tug = file.get_value("flight", "tow_tug", tow_tug)
	tow_height = file.get_value("flight", "tow_height", tow_height)
	if not TOW_ROLES.has(tow) or not tow_tug in TOW_TUGS:
		tow = ""
		tow_tug = "tug"
	controller = file.get_value("flight", "controller", controller)
	gps = file.get_value("flight", "gps", gps)
	battery = file.get_value("flight", "battery", battery)
	battery_mah = file.get_value("flight", "battery_mah", battery_mah)
	radio_layout = file.get_value("flight", "radio_layout", radio_layout)
	if not RADIO_LAYOUTS.has(radio_layout):
		radio_layout = "auto"
	if not BATTERY_MODES.has(battery):
		battery = "emptying"
	if not GPS_KINDS.has(gps):
		gps = "ideal"
	track = file.get_value("flight", "track", track)
	gate_size = file.get_value("flight", "gate_size", gate_size)
	gate_style = file.get_value("flight", "gate_style", gate_style)
	camera_tilt = file.get_value("flight", "camera_tilt", camera_tilt)
	ui_scale = file.get_value("flight", "ui_scale", ui_scale)
	var kept: Variant = file.get_value("flight", "rates", rates)
	if kept is Array and (kept as Array).size() == STOCK_RATES.size():
		rates = kept
	input = _whole_input(file.get_value("flight", "input", input))
	if map == "res://maps/citadel_race.tscn":
		# Once a map of its own, now the citadel with its classic course.
		map = "res://maps/citadel.tscn"
		track = "classic"
	if not ResourceLoader.exists(map):
		map = "res://maps/valley.tscn"


static func save() -> void:
	var file := ConfigFile.new()
	file.set_value("flight", "map", map)
	file.set_value("flight", "time", time)
	file.set_value("flight", "wind_kmh", wind_kmh)
	file.set_value("flight", "wind_from", wind_from)
	file.set_value("flight", "drone", drone)
	file.set_value("flight", "tow", tow)
	file.set_value("flight", "tow_tug", tow_tug)
	file.set_value("flight", "tow_height", tow_height)
	file.set_value("flight", "controller", controller)
	file.set_value("flight", "gps", gps)
	file.set_value("flight", "battery", battery)
	file.set_value("flight", "battery_mah", battery_mah)
	file.set_value("flight", "radio_layout", radio_layout)
	file.set_value("flight", "track", track)
	file.set_value("flight", "gate_size", gate_size)
	file.set_value("flight", "gate_style", gate_style)
	file.set_value("flight", "camera_tilt", camera_tilt)
	file.set_value("flight", "ui_scale", ui_scale)
	file.set_value("flight", "rates", rates)
	file.set_value("flight", "input", input)
	file.save(FILE)


## `kept` with whatever it lacks taken from the stock mapping.
static func _whole_input(kept: Variant) -> Dictionary:
	var whole: Dictionary = STOCK_INPUT.duplicate(true)
	if kept is Dictionary:
		for key: String in whole:
			if (kept as Dictionary).has(key) and typeof(kept[key]) == typeof(whole[key]):
				whole[key] = kept[key]
	return whole


## Whether the switches of `device`, the radio flown with, are laid out as
## the Boxer's (`RADIO_LAYOUTS`). Another radio's channel 5 is its arm switch,
## not turtle mode, and its channel 8 is nobody's camera.
static func boxer_layout(device: String) -> bool:
	return radio_layout == "boxer" or (radio_layout == "auto" and "boxer" in device.to_lower())


## Where a radio with no mapping of the pilot's own arms: `device`, or before
## there is one, whatever is plugged in.
static func set_arm_channel(drone: Object, device: String) -> void:
	var boxer := boxer_layout(device)
	if device.is_empty():
		for name in stick_devices(drone):
			boxer = boxer or boxer_layout(name)
	drone.set_usual_arm_channel(9 if boxer else 5)


## Tell `drone` which device to read and how.
static func apply_input(drone: Object) -> void:
	# Where the radio arms when there is no mapping of the pilot's own.
	set_arm_channel(drone, "")
	drone.set_input_map(String(input["device"]), bool(input["custom"]), PackedInt32Array(input["axes"]),
			PackedInt32Array(input["inverted"]), float(input["deadzone"]), int(input["arm_kind"]),
			int(input["arm_index"]), int(input["reset_button"]), int(input["hold_kind"]), int(input["hold_index"]))


## Where the sticks are not read straight from the OS (on Windows): the
## engine's own joystick input passed on to `drone`, every frame. The device
## chosen if it is plugged in, else a radio (a joystick the engine does not
## know as a gamepad) before a gamepad.
##
## Two players: `seat` 1 or 2 keeps the joystick it has for as long as it is
## plugged in, and never takes the other's.
static func feed_joypads(drone: Object, seat := 0) -> void:
	if drone.has_direct_input():
		return
	var chosen := String(input["device"]) if seat != 2 else ""
	var pick := -1
	var connected := Input.get_connected_joypads()
	if drone.flies_by_receiver():
		# The radio through a flight controller: the joysticks are the other
		# player's.
		connected.clear()
	if seat > 0:
		var held: int = _seats[seat - 1]
		if held in connected:
			connected = [held]
		else:
			connected.erase(_seats[2 - seat])
	for id in connected:
		if chosen != "" and Input.get_joy_name(id) == chosen:
			pick = id
			break
		if pick < 0 or (not Input.is_joy_known(id) and Input.is_joy_known(pick)):
			pick = id
	if seat > 0:
		_seats[seat - 1] = pick
	if pick < 0:
		drone.feed_joystick("", false, PackedFloat32Array(), 0)
		return
	var axes := PackedFloat32Array()
	for a in JOY_AXIS_MAX:
		axes.append(Input.get_joy_axis(pick, a))
	var buttons := 0
	for b in 32:
		if Input.is_joy_button_pressed(pick, b):
			buttons |= 1 << b
	drone.feed_joystick(Input.get_joy_name(pick), Input.is_joy_known(pick), axes, buttons)


## The joysticks the two players have (`feed_joypads`), by the engine's
## numbers; -1 none.
static var _seats := [-1, -1]


## The gamepads and radios to choose among: as the OS lists them, or where
## they are not read from it, as the engine does.
static func stick_devices(drone: Object) -> PackedStringArray:
	if drone.has_direct_input():
		return drone.list_stick_devices()
	var names := PackedStringArray()
	for id in Input.get_connected_joypads():
		names.append(Input.get_joy_name(id))
	# A radio receiver on a flight controller, which is read from the OS.
	names.append_array(drone.list_stick_devices())
	return names


## The names of the setups kept, in order.
static func setups() -> PackedStringArray:
	var names := PackedStringArray()
	if not DirAccess.dir_exists_absolute(SETUPS_DIR):
		return names
	for file in DirAccess.get_files_at(SETUPS_DIR):
		if file.ends_with(".cfg"):
			names.append(file.get_basename())
	names.sort()
	return names


## A name as it can be a file's: letters, digits, spaces, dashes.
static func setup_name(wanted: String) -> String:
	var clean := ""
	for c in wanted.strip_edges():
		clean += c if (c.to_lower() != c.to_upper() or c.is_valid_int() or c in " -_") else "_"
	return clean.left(40)


## Keep the stick curves, the camera tilt, the controller with its mapping
## and the flight controller under `name`. False if it could not be written.
static func save_setup(name: String) -> bool:
	DirAccess.make_dir_recursive_absolute(SETUPS_DIR)
	var file := ConfigFile.new()
	file.set_value("setup", "rates", rates)
	file.set_value("setup", "camera_tilt", camera_tilt)
	file.set_value("setup", "input", input)
	file.set_value("setup", "controller", controller)
	return file.save(SETUPS_DIR + setup_name(name) + ".cfg") == OK


## Take the setup kept under `name`. False if there is none to read.
static func load_setup(name: String) -> bool:
	var file := ConfigFile.new()
	if file.load(SETUPS_DIR + setup_name(name) + ".cfg") != OK:
		return false
	var kept: Variant = file.get_value("setup", "rates", rates)
	if kept is Array and (kept as Array).size() == STOCK_RATES.size():
		rates = kept
	camera_tilt = float(file.get_value("setup", "camera_tilt", camera_tilt))
	input = _whole_input(file.get_value("setup", "input", input))
	var flown: String = file.get_value("setup", "controller", controller)
	if CONTROLLERS.has(flown):
		controller = flown
	return true


static func delete_setup(name: String) -> void:
	DirAccess.remove_absolute(SETUPS_DIR + setup_name(name) + ".cfg")


## Keep one setting without touching the others in the file: for what is
## changed in flight, when the rest may be standing in for a lesson.
## The scale the start screen and the text over the flight are drawn at.
static func text_scale() -> float:
	if ui_scale > 0.0:
		return ui_scale
	var tall := DisplayServer.screen_get_size(DisplayServer.window_get_current_screen()).y
	return clampf(snappedf(tall / 1080.0, 0.25), 1.0, UI_SCALE_MAX)


## One step larger (`steps` 1) or smaller (-1), kept for next time.
static func change_text_scale(steps: int) -> float:
	ui_scale = clampf(snappedf(text_scale() + steps * UI_SCALE_STEP, UI_SCALE_STEP), UI_SCALE_MIN, UI_SCALE_MAX)
	keep("ui_scale", ui_scale)
	return ui_scale


static func keep(key: String, value: Variant) -> void:
	var file := ConfigFile.new()
	file.load(FILE)
	file.set_value("flight", key, value)
	file.save(FILE)


## The rate of turn (deg/s) the curve (centre, full, expo) asks for at stick
## position `stick`, -1..1: as `AxisRate::apply` in crates/core has it.
static func rate_at(stick: float, centre: float, full: float, expo: float) -> float:
	var a := absf(stick)
	var curve := a * (pow(stick, 5.0) * expo + stick * (1.0 - expo))
	return stick * centre + maxf(full - centre, 0.0) * curve


## The wind as the velocity of the air, m/s, in world coordinates.
static func wind_velocity() -> Vector3:
	var from := deg_to_rad(wind_from)
	return -Vector3(sin(from), 0.0, -cos(from)) * wind_kmh / 3.6


## Takes the title bar off `window`, keeping the picture the size it was.
## The desktop settles the window's size a little after it opens, and gives
## the bar's height to the picture a little after the bar goes: both are
## waited for.
static var _bar_taken := false

static func borderless(window: Window) -> void:
	if _bar_taken:
		return
	_bar_taken = true
	var tree := window.get_tree()
	for wait in 40:
		await tree.process_frame
	var size := window.size
	window.borderless = true
	for wait in 240:
		await tree.process_frame
		if window.size != size:
			window.size = size
