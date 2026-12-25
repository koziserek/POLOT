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
## Two players at the two ends of the line (`tow_two`).
const TOW_TWO := {
	"": "No tow: each flies their own drone",
	"tug,glider": "Tow: player 1 tows, player 2 is towed",
	"glider,tug": "Tow: player 1 is towed, player 2 tows",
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

## What two players do together (versus.gd): fly as they please, or a match.
const VERSUS_MODES := {
	"": "Free flight: each on their own, a race clock each",
	"race": "Race, head to head: one start, a set number of laps, first home wins",
	"deathmatch": "Deathmatch: laser rays, a hit takes a tenth of a racer's life",
	"chase": "Chase: one leads, the other scores while keeping close; they swap",
}
## How much a hit and a crash cost in a deathmatch.
const REALISM := {
	"arcade": "Arcade: a hit costs life only; crashes are free (reset: upright where you are)",
	"standard": "Standard: a hit also costs 15 % of the thrust for a second; a hard crash costs 20 % of the life",
	"realistic": "Realistic: each hit damages a motor or the video link; a hard crash is a kill",
}
## How a deathmatch is won.
const VERSUS_WINS := {
	"kills": "First to the kills set",
	"time": "Most kills when the time is up",
}
## A ghost to race in a head-to-head race: nobody's, each player's own
## best lap of the match, or the other player's.
const GHOSTS := {
	"": "No ghost",
	"own": "Ghost: your own best lap",
	"other": "Ghost: the other player's best lap",
}
## One of `VERSUS_MODES`.
static var versus := ""
## Player 2's drone, a key of `DRONES`; empty, the same as player 1's.
static var drone2 := ""
## Player 2's gamepad or radio and its mapping, as `input` is player 1's.
static var input2: Dictionary = STOCK_INPUT.duplicate(true)
## A race: its laps, and whether the slower model starts ahead by what the
## racing lines say it loses over them.
static var versus_laps := 3
static var versus_fair := true
## One of `REALISM`, and of `VERSUS_WINS` with its figures (kills; minutes).
static var versus_realism := "arcade"
static var versus_win := "kills"
static var versus_kills := 5
static var versus_minutes := 3.0
## One of `GHOSTS`.
static var versus_ghost := ""
## A chase: how near the chaser must keep, m; how long each leads, s; and
## how many times each leads.
static var chase_distance := 30.0
static var chase_seconds := 45.0
static var chase_turns := 2
## What fires in a deathmatch besides the keys: a gamepad's button (from 1;
## 0, its right bumper) and a radio's channel (from 1; 0, none but the
## Boxer layout's SF).
static var fire_button := 0
static var fire_channel := 0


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
## Two players, one tows and one is towed (`two_players` with this set): who
## flies which, one of `TOW_TWO`, player 1's craft first; "" for none. The
## tug and the height are `tow_tug` and `tow_height`.
static var tow_two := ""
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
## With the radio receiver on a flight controller as the device,
## `receiver_board` is which board's, by what the board is known by wherever
## it is plugged in (`Drone.list_receiver_boards`; empty: whichever is found).
const STOCK_INPUT := {"device": "", "custom": false, "axes": [2, 0, 1, 3], "inverted": [0, 0, 0, 0],
	"deadzone": 0.0, "arm_kind": 3, "arm_index": 4, "reset_button": -1, "hold_kind": 0, "hold_index": 5,
	"receiver_board": ""}
static var input: Dictionary = STOCK_INPUT.duplicate(true)
## The name the radio receiver on a flight controller is chosen by among the
## devices (polot_runtime's `RECEIVER`), and what the name of one being
## flown with starts with.
const RECEIVER := "Radio receiver on a flight controller's USB port"
const RECEIVER_FLYING := "radio receiver over USB bridge"
## The pilot's calibration of each device's sticks, by the device's name:
## for each of its axes in turn its low end, its centre, its high end and
## the play round its centre, in the device's own -1..1
## (`Drone.set_calibration`). A device not in here is read as it reports.
static var calibrations: Dictionary = {}
## How many flight logs are kept (`LOGS_KEEP`): the older ones are deleted
## when the game starts, never one with a mark in it.
static var logs_keep := "usual"
## For each choice: the newest so many flights, or so many megabytes,
## whichever is reached first (0, 0: all of them), and what to call it.
const LOGS_KEEP := {
	"usual": [200, 500, "Keep the newest 200 or 500 MB"],
	"few": [50, 100, "Keep the newest 50 or 100 MB"],
	"many": [1000, 2000, "Keep the newest 1000 or 2 GB"],
	"all": [0, 0, "Keep every log (none is deleted)"],
}
## The map in the corner of the flight (minimap.gd): "off", "small" or
## "large" in a flight and in a replay, how many metres it shows across (0:
## the whole map), and whether it is turned heading up. Its keys change
## them in flight.
static var minimap := "off"
static var minimap_replay := "small"
static var minimap_across := 250.0
static var minimap_heading_up := false
## Where every flight from the start screen is written down.
const FLIGHTS_DIR := "user://flights"
## A recorded flight to be shown in place of flying (replay.gd): "path",
## its log, and "at", the moment to begin at, s. Empty: none. Left by a
## replay that has ended as {"back": the log}, for the start screen to open
## its recordings again.
static var replay := {}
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
	tow_two = file.get_value("flight", "tow_two", tow_two)
	if not TOW_TWO.has(tow_two):
		tow_two = ""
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
	calibrations = _whole_calibrations(file.get_value("flight", "calibrations", {}))
	logs_keep = file.get_value("flight", "logs_keep", logs_keep)
	minimap = str(file.get_value("flight", "minimap", minimap))
	minimap_replay = str(file.get_value("flight", "minimap_replay", minimap_replay))
	minimap_across = float(file.get_value("flight", "minimap_across", minimap_across))
	minimap_heading_up = bool(file.get_value("flight", "minimap_heading_up", minimap_heading_up))
	if not LOGS_KEEP.has(logs_keep):
		logs_keep = "usual"
	versus = file.get_value("versus", "mode", versus)
	if not VERSUS_MODES.has(versus):
		versus = ""
	drone2 = file.get_value("versus", "drone2", drone2)
	if not DRONES.has(drone2):
		drone2 = ""
	input2 = _whole_input(file.get_value("versus", "input2", input2))
	versus_laps = clampi(int(file.get_value("versus", "laps", versus_laps)), 1, 50)
	versus_fair = bool(file.get_value("versus", "fair", versus_fair))
	versus_realism = file.get_value("versus", "realism", versus_realism)
	if not REALISM.has(versus_realism):
		versus_realism = "arcade"
	versus_win = file.get_value("versus", "win", versus_win)
	if not VERSUS_WINS.has(versus_win):
		versus_win = "kills"
	versus_kills = clampi(int(file.get_value("versus", "kills", versus_kills)), 1, 99)
	versus_minutes = clampf(float(file.get_value("versus", "minutes", versus_minutes)), 0.5, 60.0)
	versus_ghost = file.get_value("versus", "ghost", versus_ghost)
	if not GHOSTS.has(versus_ghost):
		versus_ghost = ""
	chase_distance = clampf(float(file.get_value("versus", "chase_distance", chase_distance)), 5.0, 500.0)
	chase_seconds = clampf(float(file.get_value("versus", "chase_seconds", chase_seconds)), 10.0, 600.0)
	chase_turns = clampi(int(file.get_value("versus", "chase_turns", chase_turns)), 1, 20)
	fire_button = clampi(int(file.get_value("versus", "fire_button", fire_button)), 0, 32)
	fire_channel = clampi(int(file.get_value("versus", "fire_channel", fire_channel)), 0, 16)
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
	file.set_value("flight", "tow_two", tow_two)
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
	file.set_value("flight", "calibrations", calibrations)
	file.set_value("flight", "logs_keep", logs_keep)
	file.set_value("flight", "minimap", minimap)
	file.set_value("flight", "minimap_replay", minimap_replay)
	file.set_value("flight", "minimap_across", minimap_across)
	file.set_value("flight", "minimap_heading_up", minimap_heading_up)
	file.set_value("versus", "mode", versus)
	file.set_value("versus", "drone2", drone2)
	file.set_value("versus", "input2", input2)
	file.set_value("versus", "laps", versus_laps)
	file.set_value("versus", "fair", versus_fair)
	file.set_value("versus", "realism", versus_realism)
	file.set_value("versus", "win", versus_win)
	file.set_value("versus", "kills", versus_kills)
	file.set_value("versus", "minutes", versus_minutes)
	file.set_value("versus", "ghost", versus_ghost)
	file.set_value("versus", "chase_distance", chase_distance)
	file.set_value("versus", "chase_seconds", chase_seconds)
	file.set_value("versus", "chase_turns", chase_turns)
	file.set_value("versus", "fire_button", fire_button)
	file.set_value("versus", "fire_channel", fire_channel)
	file.save(FILE)


## `kept` with whatever it lacks taken from the stock mapping.
static func _whole_input(kept: Variant) -> Dictionary:
	var whole: Dictionary = STOCK_INPUT.duplicate(true)
	if kept is Dictionary:
		for key: String in whole:
			if (kept as Dictionary).has(key) and typeof(kept[key]) == typeof(whole[key]):
				whole[key] = kept[key]
	return whole


## `kept` if it is calibrations as they are written (a name to a list of
## numbers, four to an axis); what is not, left out.
static func _whole_calibrations(kept: Variant) -> Dictionary:
	var whole := {}
	if kept is Dictionary:
		for device: Variant in kept:
			var values: Variant = kept[device]
			if device is String and (values is Array or values is PackedFloat32Array) and values.size() > 0 and values.size() % 4 == 0:
				whole[device] = PackedFloat32Array(values)
	return whole


## The name a device's calibration is kept under: the name it is being
## read by (`Drone.get_stick_device`), but for the radio receiver on a flight
## controller, which says its link quality there, the name it is chosen by.
static func calibration_name(device: String) -> String:
	return RECEIVER if device.begins_with(RECEIVER_FLYING) else device


## How little an axis must have travelled while the sticks were moved (of
## its 2) to be calibrated at all: a switch left alone, or a stick not
## moved, stays as the device reports it.
const CALIBRATION_MIN_TRAVEL := 1.0
## How near the middle of its travel (as a share of half of it) an axis
## must rest to be taken for one that springs back to its centre.
const CALIBRATION_CENTRED := 0.25


## A device's calibration (as `calibrations` keeps them) from what was seen
## of its axes while the pilot moved both sticks through their full range
## and let go: the least and the most each axis said, where it then rested,
## and how much it wobbled there. An axis that rests near the middle of its
## travel springs back: its rest is its centre, and twice its wobble (and a
## little) is play; none if it holds still, as a radio's does. One that
## rests elsewhere (a throttle stick left at the bottom) has the middle of
## its travel as its centre and no play. An axis that hardly moved is left
## as the device reports it. Empty if no axis moved.
static func calibration_from(lows: PackedFloat32Array, highs: PackedFloat32Array, rests: PackedFloat32Array, wobbles: PackedFloat32Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var any := false
	for i in lows.size():
		var low := lows[i]
		var high := highs[i]
		if high - low < CALIBRATION_MIN_TRAVEL:
			out.append_array([-1.0, 0.0, 1.0, 0.0])
			continue
		any = true
		var middle := (low + high) * 0.5
		var half := (high - low) * 0.5
		if absf(rests[i] - middle) <= CALIBRATION_CENTRED * half:
			var play := 0.0 if wobbles[i] < 0.004 else minf(wobbles[i] * 2.0 + 0.01, 0.2)
			out.append_array([low, rests[i], high, play])
		else:
			out.append_array([low, middle, high, 0.0])
	return out if any else PackedFloat32Array()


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


## Tell `drone` which device to read and how: player 1's (or a pilot
## alone), or with `seat` 2 player 2's.
static func apply_input(drone: Object, seat := 1) -> void:
	var map := input2 if seat == 2 else input
	# Where the radio arms when there is no mapping of the pilot's own.
	set_arm_channel(drone, "")
	drone.set_input_map(String(map["device"]), bool(map["custom"]), PackedInt32Array(map["axes"]),
			PackedInt32Array(map["inverted"]), float(map["deadzone"]), int(map["arm_kind"]),
			int(map["arm_index"]), int(map["reset_button"]), int(map["hold_kind"]), int(map["hold_index"]))
	drone.set_receiver_board(String(map["receiver_board"]))
	for device: String in calibrations:
		drone.set_calibration(device, PackedFloat32Array(calibrations[device]))


## Where the sticks are not read straight from the OS (on Windows): the
## engine's own joystick input passed on to `drone`, every frame. The device
## chosen if it is plugged in, else a radio (a joystick the engine does not
## know as a gamepad) before a gamepad.
##
## Two players: `seat` 1 or 2 keeps the joystick it has for as long as it is
## plugged in, and never takes the other's. `mapped_for` 2: the start
## screen's dialog, reading for player 2's mapping.
static func feed_joypads(drone: Object, seat := 0, mapped_for := 0) -> void:
	if drone.has_direct_input():
		return
	var chosen := String(input2["device"] if seat == 2 or mapped_for == 2 else input["device"])
	var pick := -1
	var connected := Input.get_connected_joypads()
	_watch_joypads(connected)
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
	var pads := []
	for id in connected:
		# (One a player already flies with is theirs while it is plugged in.)
		pads.append({"id": id, "name": Input.get_joy_name(id), "known": Input.is_joy_known(id),
				"moved": _joy_moved.has(id) or (seat > 0 and id == _seats[seat - 1])})
	pick = pick_joypad(pads, chosen, _seats[seat - 1] if seat > 0 else _solo)
	if seat > 0:
		_seats[seat - 1] = pick
	else:
		_solo = pick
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
## The joystick a pilot alone has.
static var _solo := -1
## What each joystick plugged in said when it was first seen (its name,
## its axes, its buttons), and those a pilot has moved since.
static var _joy_rest := {}
static var _joy_moved := {}
## How far an axis must move from where it stood when first seen (of its
## -1..1) for the joystick to count as moved by a pilot's hand.
const JOY_MOVED := 0.15


## Note which joysticks have been moved since they were plugged in. Many
## keyboards, mice and pretend devices list themselves as joysticks and say
## nothing, or the same thing for ever: none of them is the controller.
static func _watch_joypads(connected: Array[int]) -> void:
	for id: int in _joy_rest.keys():
		if not id in connected or _joy_rest[id][0] != Input.get_joy_name(id):
			_joy_rest.erase(id)
			_joy_moved.erase(id)
	for id in connected:
		if _joy_moved.has(id):
			continue
		var axes := PackedFloat32Array()
		for a in JOY_AXIS_MAX:
			axes.append(Input.get_joy_axis(id, a))
		var buttons := 0
		for b in 32:
			if Input.is_joy_button_pressed(id, b):
				buttons |= 1 << b
		if not _joy_rest.has(id):
			_joy_rest[id] = [Input.get_joy_name(id), axes, buttons]
		elif joypad_moved(_joy_rest[id][1], _joy_rest[id][2], axes, buttons):
			_joy_moved[id] = true


## Whether a joystick that said `rest_axes` and `rest_buttons` when first
## seen has been moved by somebody: an axis well away from where it stood,
## or a button newly held.
static func joypad_moved(rest_axes: PackedFloat32Array, rest_buttons: int, axes: PackedFloat32Array, buttons: int) -> bool:
	if buttons & ~rest_buttons != 0:
		return true
	for i in mini(rest_axes.size(), axes.size()):
		if absf(axes[i] - rest_axes[i]) > JOY_MOVED:
			return true
	return false


## The joystick to fly with, of `pads` (for each its `id`, its `name`,
## whether the engine knows it as a gamepad, and whether it has `moved`):
## the one named `chosen` if it is there, moved or not: the pilot chose it.
## Otherwise the one flown with already (`held`), so that another moved
## later does not take over; otherwise only one that has moved, a radio (a
## joystick the engine does not know as a gamepad) before a gamepad. -1:
## none, and the keyboard flies.
static func pick_joypad(pads: Array, chosen: String, held := -1) -> int:
	var pick := -1
	var pick_known := true
	for pad: Dictionary in pads:
		if chosen != "" and pad["name"] == chosen:
			return pad["id"]
	for pad: Dictionary in pads:
		if held >= 0 and pad["id"] == held and pad["moved"]:
			return held
	for pad: Dictionary in pads:
		if pad["moved"] and (pick < 0 or (not pad["known"] and pick_known)):
			pick = pad["id"]
			pick_known = pad["known"]
	return pick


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
