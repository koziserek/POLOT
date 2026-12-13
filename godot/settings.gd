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
	"heavy": "Heavy quad, 15\" props, 8 kg",
	"hexa": "Hexacopter, 10\" props, 2.8 kg",
	"x8": "Coaxial quad (4x2), 15\" props, 14 kg",
	"x12": "Coaxial hexa (6x2), 15\" props, 24 kg",
	"plane": "Plane, 1.5 m trainer, 1.8 kg",
}
const CONTROLLERS := ["builtin", "betaflight", "betaflight-sitl", "ardupilot-sitl", "px4-sitl"]
const CONTROLLER_NAMES := {
	"builtin": "Built-in (simple, no setup)",
	"betaflight": "Betaflight, in-process",
	"betaflight-sitl": "Betaflight SITL (separate process)",
	"ardupilot-sitl": "ArduPilot SITL (ArduCopter, acro)",
	"px4-sitl": "PX4 SITL (acro)",
}

static var from_menu := false
static var map := "res://maps/valley.tscn"
static var time := "default"
## Wind speed, km/h, and the compass bearing it blows from, degrees
## (0 = from the north, which is -Z; 90 = from the east, +X).
static var wind_kmh := 0.0
static var wind_from := 270.0
static var drone := "racer"
static var controller := "builtin"
## The race track: "" for none, "classic" for the course a map was built
## with, or the id of one of the variants in maps/tracks.gd. And its gates.
static var track := "classic"
static var gate_size := "training"
static var gate_style := "realistic"


static func load_saved() -> void:
	var file := ConfigFile.new()
	if file.load(FILE) != OK:
		return
	map = file.get_value("flight", "map", map)
	time = file.get_value("flight", "time", time)
	wind_kmh = file.get_value("flight", "wind_kmh", wind_kmh)
	wind_from = file.get_value("flight", "wind_from", wind_from)
	drone = file.get_value("flight", "drone", drone)
	controller = file.get_value("flight", "controller", controller)
	track = file.get_value("flight", "track", track)
	gate_size = file.get_value("flight", "gate_size", gate_size)
	gate_style = file.get_value("flight", "gate_style", gate_style)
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
	file.set_value("flight", "controller", controller)
	file.set_value("flight", "track", track)
	file.set_value("flight", "gate_size", gate_size)
	file.set_value("flight", "gate_style", gate_style)
	file.save(FILE)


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
