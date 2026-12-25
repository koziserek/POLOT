extends RefCounted
## A flight of two craft written down as one log (the pair log, see
## crates/runtime/src/pair_log.rs for the format): a tow, and two players
## on a split screen, in place of a flight log each. main.gd begins a
## tow's, split.gd the two players'; versus.gd notes a match in it, and the
## sim itself what a tow's line and programs do. replay.gd shows it again,
## recordings.gd lists it as one flight.
##
## What is here: the log's name and first line, and the words its events
## are made of (places as east, north, up).

const Settings := preload("res://settings.gd")

## What the kinds are called where a pilot reads them.
const KINDS := {
	"tow": "tow", "tow2": "tow, two pilots", "free": "two players", "race": "race, head to head",
	"deathmatch": "deathmatch", "chase": "chase",
}

## And in a line of a list, where there is little room.
const SHORT := {"tow": "tow", "tow2": "tow, 2 pilots", "free": "2 players", "race": "race", "deathmatch": "deathmatch", "chase": "chase"}

## Where the pair log of a flight of `kind` on the map `map_file` goes: the
## flights folder, by date, map and kind.
static func path_for(map_file: String, kind: String) -> String:
	var when := Time.get_datetime_string_from_system(false, true).replace(":", "-").replace(" ", "_")
	var name := "%s_%s_pair-%s" % [when, map_file.get_file().get_basename(), kind]
	var stem := ProjectSettings.globalize_path(Settings.FLIGHTS_DIR).path_join(name.validate_filename())
	# (Two in one second: a flight left and begun again at once.)
	var path := stem + ".csv"
	var part := 2
	while FileAccess.file_exists(path):
		path = "%s-%d.csv" % [stem, part]
		part += 1
	return path


## How many rotors the airframe `airframe` has.
static func rotors_of(airframe: String) -> int:
	var donor: Drone = Drone.new()
	donor.set_airframe(airframe)
	var rotors: int = donor.get_rotor_layout().size()
	donor.free()
	return maxi(rotors, 1)


## Begin the pair log of a flight of `kind`: `about` is what its first
## line says (see the format), in its order, after the kind; `craft` the
## two airframes. Whoever flies them is then handed it
## (`Drone.record_pair`).
static func begin(kind: String, about: Dictionary, craft: Array) -> PairLogWriter:
	var parts := PackedStringArray(["kind=" + kind])
	for key: String in about:
		parts.append("%s=%s" % [key, str(about[key]).replace(";", ",").replace("\n", " ")])
	return PairLogWriter.begin(path_for(String(about.get("map", "")), kind), "; ".join(parts),
			rotors_of(craft[0]), rotors_of(craft[1]), "built-in", "built-in")


## A place as an event has it: east, north, up, m.
static func enu(at: Vector3) -> String:
	return "%.2f,%.2f,%.2f" % [at.x, -at.z, at.y]


## And back: where "east,north,up" is in the world.
static func place(text: String) -> Vector3:
	var n := text.split_floats(",")
	return Vector3(n[0], n[2], -n[1]) if n.size() >= 3 else Vector3.ZERO


## Two numbers with a comma, as an event has what both players have.
static func both(text: String) -> PackedFloat64Array:
	var n := text.split_floats(",")
	while n.size() < 2:
		n.append(0.0)
	return n
