extends Node
## A recorded flight shown again: the craft drawn where its flight log
## (crates/runtime/src/flight_log.rs) has it, moment by moment, in place of
## flying. Nothing is simulated: the `Drone` node stands still as when
## paused and is put where the log says (`Drone.show_recording`,
## `show_moment`), with its rotors, sticks, battery and sound, so that
## main.gd's views, readouts and sticks display show what they showed. A
## race is shown by the notes main.gd made in the log as its gates were
## passed (`race.gd`'s `note`).
##
## Two ways in. From the start screen's Recordings (recordings.gd): `begin`
## sets the map, the time of day, the wind, the track and the craft as the
## log's first line has them, and main.gd, finding `Settings.replay`, starts
## one of these instead of a flight; leaving goes back to the start screen.
## In a flight, F11: the flight so far, from ten seconds before its end,
## over the flight itself, which stands still meanwhile; leaving goes back
## to it, paused.
##
## A flight of two craft (a tow, two players on a split screen) is shown
## from its one log of both (pair_log.gd, crates/runtime/src/pair_log.rs):
## `pair` is then the log, and `crafts` the two recordings on its one
## clock. On one screen (from the start screen, and F11 in a tow flown
## alone) both craft are drawn by models of the replay's own, with the tow
## line while it held, the rays of a match and a flash where one hit, and a
## name over each; the `Drone` node, and with it the views, the readouts and
## the sound, is the craft followed, which X changes; the middle of the top
## reads how the two stood at the moment shown (`readout`). On a split
## screen (F11 there) it runs over both halves: each half's `Drone` is its
## own craft, the match's displays (versus.gd) show what the log had, and
## the time bar lies across the whole window. What happened is read as
## what stood at a moment (`FlightPair.state_at`), never as something to
## be set off: gone back over a kill, the craft is whole again.
##
## Keys: `HELP`. A pad or radio: the arm switch (or button) pauses and
## carries on, the reset button leaves.
##
## For a map in the corner or anything else that draws the flight (the
## node is in the group "replay", and is main.gd's `replay`):
##   `running`            true from `start` until it is left
##   `running_changed`    signal, with the new `running`
##   `time`, `length()`   the moment shown and the last one, s
##   `speed`, `paused`    how it is played: 1 as flown, negative backwards
##   `path()`             the whole path, a point every `PATH_EVERY` s
##   `path_times()`       the moment of each of those points, s
##   `marks()`            the moments the pilot marked, s
##   `lap_times()`        the moments a lap was begun or ended, s
##   `resets()`           the moments the craft was put back on its pad, s
##   `place()`            where the craft is now
##   `seek(t)`            show another moment
## Of two craft, all of those are the craft followed, and there is besides:
##   `craft_count()`      1, or 2 of a pair
##   `followed()`         which craft the view is with, 0 or 1 (X changes it)
##   `followed_changed`   signal, with the new one: `path()`, `marks()` and
##                        the rest are then that craft's
##   `craft_name(i)`      "player 1", "tug"...
##   `path_of(i)`, `path_times_of(i)`, `marks_of(i)`, `lap_times_of(i)`,
##   `resets_of(i)`       as the ones above, of craft `i`
##   `place_of(i)`        where craft `i` is now
##   `craft_of(flight)`   which craft that flight (main.gd) shows: its
##                        half's own on a split screen, else the followed
##   `happenings()`       what the time bar marks besides: [moment, what,
##                        player (1, 2; 0: both)] each, `what` one of "go",
##                        "hit", "kill", "release", "break", "over"

const Settings := preload("res://settings.gd")
const FabMap := preload("res://maps/fab_map.gd")
const PairLog := preload("res://pair_log.gd")
const Tow := preload("res://tow.gd")
const Hud := preload("res://versus_hud.gd")

## How fast it can be played, as a multiple of how it was flown; R turns it
## backwards at the same speed.
const SPEEDS := [0.25, 0.5, 1.0, 2.0, 4.0]
## Seconds between the points of `path()`.
const PATH_EVERY := 0.1
## A step with the arrows: while it stands still a row of the log; while
## it plays, a jump. With Shift, the longer one.
const STEP := 0.01
const STEP_LONG := 1.0
const JUMP := 5.0
const JUMP_LONG := 30.0
## The views C goes round: main.gd's three, then a camera of its own.
const VIEW_FREE := 3
const VIEW_NAMES := ["on board", "chase", "from the ground", "free camera: W A S D, Q and E down and up, drag to look, wheel for speed"]
## Kept copies of flight logs, which the tidying never looks into.
const KEPT_DIR := "user://flights/kept"
## The other craft's name fades out between these distances from the eye, m.
const NAME_NEAR := 4.0
const NAME_FAR := 12.0
## How long a ray's beam is seen, and the flash where one hit, s.
const BEAM_SHOWN := 0.12
const FLASH_SHOWN := 0.4
## What the time bar marks of a pair, and in what colour.
const HAPPENINGS := {"go": Color(0.4, 1.0, 0.5), "hit": Color(1.0, 0.45, 0.3), "kill": Color(1.0, 0.15, 0.1),
		"release": Color(1.0, 0.55, 0.1), "break": Color(1.0, 0.15, 0.1), "over": Color(1.0, 1.0, 1.0)}
## A race that has not begun, as `race.gd` notes it.
const NO_RACE := "race state=0 next=0 lap=0 lap_time=0 last_lap=0 best_lap=0 split=0 gates_passed=0 gates_in_lap=0 pieces_passed=0"

## What every key does while a replay runs, as main.gd's `HELP`.
const HELP := [
	["Replay", [
		["Space or P", "pause / carry on (at the end: from the start again)"],
		["R", "backwards / forwards"],
		["Up / Down", "faster / slower: a quarter, half, as flown, twice, four times"],
		["Left / Right", "paused: a step of 10 ms back / on (hold to scrub); playing: 5 s. With Shift: 1 s, 30 s"],
		["Home / End", "to the start / the end"],
		["Tab", "to the next moment marked (Shift: the one before)"],
		["Time bar", "click or drag to go to a moment; yellow: marked moments, white: laps, grey: resets"],
		["X", "two craft: follow the other one (one screen)"],
		["Time bar, two craft", "above the line player 1 (or the tug), below it player 2 (the glider); green: GO, red: hits and kills, orange: the line let go"],
		["C or V", "next view: on board, chase, from the ground, free camera"],
		["Free camera", "W A S D to move, Q / E down / up, Shift faster, drag to look, wheel for speed"],
		["Pad or radio", "arm switch: pause / carry on; reset: leave"],
		["Esc", "close this help; else leave the replay"],
	]],
	["Screen", [
		["U", "flight readout"],
		["Y", "next style of flight readout: text, analog, digital, glass cockpit"],
		["I", "race readout and the pointer to the next gate"],
		["O", "settings and system lines"],
		["F4 or ;", "the sticks, as they were"],
		["F1 or ?", "this help"],
		["( / )", "text smaller / larger"],
	]],
	[],
	["Camera", [
		["J / K", "tilt the on-board camera down / up"],
		["H / L", "narrow / widen the field of view"],
		["F", "fisheye lens"],
		["B", "the look of a small camera"],
		["G", "gimbal view: the camera keeps level (J / K tilt it)"],
		["E", "richer light (costs frame rate)"],
		["F9", "next picture quality"],
		["Mouse", "chase view: drag to look round, wheel for distance"],
	]],
	["Sound", [
		["- / =", "props quieter / louder"],
		["Shift+M", "prop sound on / off"],
	]],
	["Radio", [
		["M", "music on / off"],
		["N", "next station"],
		["< / >", "previous / next song"],
		["[ / ]", "music quieter / louder"],
	]],
]

signal running_changed(running: bool)
signal followed_changed(which: int)

var running := false
## The moment shown, s from the log's first row.
var time := 0.0
## 1: as flown; negative: backwards.
var speed := 1.0
var paused := false
## The log, read (a `FlightRecording`: of two craft, the one followed),
## and where it is.
var recording: RefCounted
var log_path := ""
## Two craft: their log read (a `FlightPair`), else null; the craft's
## recordings (one, or two); the one the view is with; and whether both
## are drawn by models of the replay's own (on one screen).
var pair: RefCounted
var crafts: Array[RefCounted] = []
var follow := 0
var draws_craft := false
## The flights it is shown in: one, or both halves of a split screen, and
## which craft each one's `Drone` is.
var seats: Array[Node] = []
## The flight it is shown in (main.gd), and where leaving goes: "menu" or
## "flight".
var flight: Node
var back := "menu"
var view := 0

## The race's notes: when, and the line; and when a lap began or ended.
## Of the craft followed; `_per` has them of each craft.
var _race_times := PackedFloat64Array()
var _race_lines := PackedStringArray()
var _laps := PackedFloat64Array()
var _marks := PackedFloat64Array()
var _resets := PackedFloat64Array()
var _path := PackedVector3Array()
var _path_times := PackedFloat64Array()
var _per: Array[Dictionary] = []
var _seat_craft := [0, 1]
## Two craft on one screen: what both are drawn in, their models, where
## the tow hook is on each, the model the flight itself had, and how far
## the props turn this frame, s.
var _world: Node3D
var _models: Array[Node3D] = []
var _hooks: Array[Vector3] = []
var _own_model: Node3D
var _turned := 0.0
## What a pair has besides: its kind, the airframes, the tow line and the
## mark on the landing spot, each player's ray, flash and name, how the
## match and the tow stand at the moment shown, and what the bar marks.
var _kind := ""
var _airframes := ["", ""]
var _line: MeshInstance3D
var _spot: Node3D
var _beams: Array[MeshInstance3D] = []
var _flashes: Array[MeshInstance3D] = []
var _names: Array[Label3D] = []
var _match := {}
var _tow := {}
var _happenings := []
var _advanced := -1
var _bar: Control
var _layer: CanvasLayer
var _free: Camera3D
var _free_speed := 8.0
## Each seat's pad's or radio's arm switch and resets asked for, as last
## seen.
var _arm := []
var _reset_requests := []
## What each flight under it had, to be put back: its view, its race, its
## clock, the room along the bottom.
var _before := []
var _lifted := 0.0


# --- Before a replay: what a log says of its flight ---------------------------

## The first line of a flight log from what main.gd knows of the flight:
## `key=value` pairs, "; " between them.
static func about_line(about: Dictionary) -> String:
	var parts := PackedStringArray()
	for key: String in about:
		parts.append("%s=%s" % [key, str(about[key]).replace(";", ",").replace("\n", " ")])
	return "; ".join(parts)


## Whether the map `map` (a scene's path) is in this build.
static func map_exists(map: String) -> bool:
	if map == "":
		return false
	if map.begins_with(FabMap.PACKS_DIR):
		return FileAccess.file_exists(map) or FileAccess.file_exists(map + ".remap")
	return ResourceLoader.exists(map)


## "res://maps/citadel_v2_night.tscn" -> "Citadel v2 night".
static func map_name(map: String) -> String:
	var n := map.get_file().get_basename().replace("_", " ")
	return n.left(1).to_upper() + n.substr(1)


## What the flight log at `path` says of its flight, for a list and for
## `begin`; empty if the file is not a flight log. "name" (the file's,
## without ".csv"), "when" (as text) and "written" (the file's time),
## "map" (a scene's path, or "" if not known), "craft", "length" (s),
## "marks", "best_lap" (s, 0: none), "laps", "kept" (a copy the tidying
## leaves alone), "old" (from before logs said what was flown: the map and
## the craft are read from the file's name), and "about", the first line
## itself as a dictionary.
static func facts(path: String) -> Dictionary:
	var said: Dictionary = FlightRecording.summary(path)
	var of_two := false
	if said.is_empty():
		# A flight of two craft is one log of both.
		said = FlightPair.summary(path)
		of_two = true
	if said.is_empty():
		return {}
	var about: Dictionary = said["about"]
	var name := path.get_file().get_basename()
	var out := {"path": path, "name": name, "about": about, "length": float(said["length"]), "marks": int(said["marks"]), "pair": of_two,
			"old": about.is_empty(), "kept": path.get_base_dir().get_file() == KEPT_DIR.get_file(),
			"written": FileAccess.get_modified_time(path), "best_lap": 0.0, "laps": 0,
			"map": String(about.get("map", "")), "craft": String(about.get("craft", ""))}
	# The name main.gd gave it: date_time_map_craft, then perhaps _playerN
	# and -part.
	var parts := name.split("_")
	var dated := parts.size() >= 2 and parts[0].length() == 10 and parts[0].count("-") == 2 and parts[1].count("-") == 2
	out["when"] = "%s %s" % [parts[0], parts[1].replace("-", ":")] if dated \
			else Time.get_datetime_string_from_unix_time(int(out["written"]), true)
	if about.is_empty() and dated and parts.size() >= 4:
		var rest := Array(parts.slice(2))
		while not rest.is_empty() and not Settings.DRONES.has(String(rest[-1]).get_slice("-", 0)):
			rest.pop_back()
		if rest.size() >= 2:
			out["craft"] = String(rest[-1]).get_slice("-", 0)
			out["map"] = "res://maps/%s.tscn" % "_".join(PackedStringArray(rest.slice(0, -1)))
	for note: String in said["notes"]:
		if note.begins_with("race "):
			for word in note.split(" ", false):
				if word.begins_with("best_lap="):
					out["best_lap"] = float(word.get_slice("=", 1))
				elif word.begins_with("lap="):
					# (The lap being flown is not one flown.)
					out["laps"] = maxi(int(word.get_slice("=", 1)) - 1, 0)
	if of_two:
		out["kind"] = String(about.get("kind", ""))
		out["crafts"] = [String(about.get("craft1", "")), String(about.get("craft2", ""))]
		out["craft"] = out["crafts"][0]
		out["old"] = false
		out["result"] = result_of(out["kind"], said["notes"])
		out["result_short"] = result_of(out["kind"], said["notes"], true)
	return out


## How a flight of two craft ended, in a few words, by the last events its
## log repeats in its last line: who won a match and by what, what became
## of a tow's line. "" where there is nothing to say. `short`: in as few
## letters as a line of a list has room for ("P1 won 2:0").
static func result_of(kind: String, notes: PackedStringArray, short := false) -> String:
	var last := {}
	for note in notes:
		last[note.get_slice(" ", 0)] = words(note.get_slice(" ", 0), note)
	if kind in ["tow", "tow2"]:
		var line := String((last.get("tow", {}) as Dictionary).get("line", ""))
		var by := String((last.get("tow", {}) as Dictionary).get("by", "-"))
		if short:
			return {"released": "let go" + {"p1": " by P1", "p2": " by P2", "program": " by the tug"}.get(by, ""), "broken": "line broke",
					"attached": "on tow"}.get(line, "")
		var who := {"p1": " by player 1", "p2": " by player 2", "program": " by the tug's program"}
		return {"released": "line let go" + who.get(by, ""), "broken": "line broken at the weak link", "attached": "on tow to the end"}.get(line, "")
	var stood: Dictionary = last.get("match", {})
	if stood.is_empty():
		return ""
	var winner := int(stood.get("winner", 0))
	var won: String = (["open", "P1 won", "P2 won", "draw"] if short else ["not decided", "player 1 won", "player 2 won", "a draw"])[clampi(winner, 0, 3)]
	match kind:
		"deathmatch":
			var kills := PairLog.both(String(stood.get("kills", "0,0")))
			return ("%s %d:%d" if short else "%s, kills %d : %d") % [won, kills[0], kills[1]]
		"chase":
			var held := PairLog.both(String(stood.get("held", "0,0")))
			return ("%s %.0f:%.0f s" if short else "%s, held %.1f s : %.1f s") % [won, held[0], held[1]]
		"race":
			var done := PairLog.both(String(stood.get("finished", "-1,-1")))
			var go := PairLog.both(String(stood.get("go", "0,0")))
			if winner in [1, 2] and done[winner - 1] >= 0.0:
				return ("%s %s" if short else "%s in %s") % [won, "%d:%05.2f" % [int((done[winner - 1] - go[winner - 1]) / 60.0), fmod(done[winner - 1] - go[winner - 1], 60.0)]]
	return won


## The `key=value` words of an event (after its `kind`, if it begins with
## it) as a dictionary.
static func words(kind: String, text: String) -> Dictionary:
	var out := {}
	for word in text.trim_prefix(kind + " ").split(" ", false):
		if word.contains("="):
			out[word.get_slice("=", 0)] = word.get_slice("=", 1)
	return out


## Set the flight up as the log at `path` says it was flown, to be shown
## from the moment `at` (s) by the main scene: the caller then changes to
## "res://loading.tscn". Returns "" or, with nothing changed, why the
## flight cannot be shown here.
static func begin(path: String, at := 0.0) -> String:
	var known := facts(path)
	if known.is_empty():
		return "That file is not a flight log of POLOT's."
	if known["length"] <= 0.0:
		return "Nothing was flown in that recording."
	var map: String = known["map"]
	if map == "":
		return "The recording does not say which map it was flown on, and its name does not either: it cannot be replayed."
	if not map_exists(map):
		return "This flight was flown on the map \"%s\", which is not in this build (%s): it cannot be replayed here." % [map_name(map), map]
	var craft: String = known["craft"]
	for flown: String in (known["crafts"] if known["pair"] else [craft]):
		if not Settings.DRONES.has(flown):
			return "This flight was flown with the craft \"%s\", which this build does not have: it cannot be replayed here." % flown
	var about: Dictionary = known["about"]
	Settings.map = map
	Settings.drone = craft
	Settings.time = String(about.get("time", "default"))
	var wind := String(about.get("wind", "0,270")).split(",")
	Settings.wind_kmh = float(wind[0])
	Settings.wind_from = float(wind[1]) if wind.size() > 1 else 270.0
	# (An old log does not say which track: the map as it is built.)
	Settings.track = String(about.get("track", "classic"))
	var gates := String(about.get("gates", "training,realistic")).split(",")
	Settings.gate_size = gates[0]
	Settings.gate_style = gates[1] if gates.size() > 1 else "realistic"
	Settings.controller = "builtin"
	Settings.gps = "ideal"
	Settings.tow = ""
	Settings.two_players = false
	Settings.from_menu = true
	Settings.replay = {"path": path, "at": at}
	return ""


## What a time line marks of the pair `of` (a `FlightPair`) besides marked
## moments and laps: the hits and kills, each player's GO and the end of a
## match, the line let go or broken. [moment (s), what (a key of
## `HAPPENINGS`), player (1 or 2; 0: both)] each.
static func happenings_of(of: RefCounted) -> Array:
	var out := []
	for kind: String in ["hit", "kill"]:
		var when: PackedFloat64Array = of.event_times(kind)
		var what: PackedStringArray = of.events(kind)
		for i in when.size():
			out.append([when[i], kind, int(words(kind, what[i]).get("p", 0))])
	var times: PackedFloat64Array = of.event_times("match")
	var said: PackedStringArray = of.events("match")
	var before := {}
	for i in times.size():
		var now := words("match", said[i])
		var go := PairLog.both(String(now.get("go", "0,0")))
		var clock := float(now.get("clock", 0.0))
		if now.get("state", "") != "countdown" and before.get("state", "countdown") == "countdown":
			for player in 2:
				out.append([maxf(times[i] - (clock - go[player]), 0.0), "go", player + 1])
		if now.get("state", "") == "over" and before.get("state", "") != "over":
			out.append([times[i], "over", 0])
		before = now
	times = of.event_times("tow")
	said = of.events("tow")
	var line := "attached"
	for i in times.size():
		var now := String(words("tow", said[i]).get("line", line))
		if now != line and now != "attached":
			out.append([times[i], "release" if now == "released" else "break", 0])
		line = now
	return out


## When a lap was begun or ended in `recording` (a `FlightRecording`), s:
## by the notes of its race.
static func laps_of(recording: RefCounted) -> PackedFloat64Array:
	var laps := PackedFloat64Array()
	var lines: PackedStringArray = recording.notes()
	var times: PackedFloat64Array = recording.note_times()
	var lap := 0
	for i in lines.size():
		if not lines[i].begins_with("race "):
			continue
		for word in lines[i].split(" ", false):
			if word.begins_with("lap="):
				if int(word.get_slice("=", 1)) > lap:
					laps.append(times[i])
				lap = int(word.get_slice("=", 1))
	return laps


# --- The replay ---------------------------------------------------------------

## Show the log at `path` in `flight` (main.gd) from the moment `at` (s;
## negative: that long before the end), leaving to `back` ("menu" or
## "flight"). A log that cannot be read is said, and left at once. In a
## half of a split screen it is shown over both halves.
func start(in_flight: Node, path: String, at: float, to: String) -> void:
	flight = in_flight
	back = to
	log_path = path
	add_to_group("replay")
	seats = [flight]
	var why := ""
	if not FlightPair.summary(path).is_empty():
		pair = FlightPair.open(path)
		why = pair.error()
		crafts = [pair.craft(0), pair.craft(1)]
	else:
		crafts = [FlightRecording.open(path)]
		why = crafts[0].error()
	recording = crafts[0]
	if why == "" and flight.player > 0 and pair == null:
		why = "a split screen is shown from its log of both craft"
	if why != "":
		Radio.say("no replay: " + why)
		_end.call_deferred()
		return
	var about: Dictionary = pair.about() if pair else recording.about()
	if flight.player > 0:
		# Both halves of the split screen, each on its own craft: player
		# N's is craft N, but in a tow, where craft 1 is the tug.
		seats.assign(flight.get_parent().get_parent().flights)
		if String(about.get("flown1", "p1")) == "p2":
			_seat_craft = [1, 0]
	draws_craft = pair != null and seats.size() == 1
	if pair:
		_kind = String(about.get("kind", ""))
		_airframes = [String(about.get("craft1", "")), String(about.get("craft2", ""))]
	if draws_craft and flight.tow:
		# The craft the pilot is with.
		follow = 0 if flight.tow.active == "tug" else 1
	elif not draws_craft:
		follow = _seat_craft[seats.find(flight)]
	recording = crafts[follow]
	for craft in crafts:
		var lines: PackedStringArray = craft.notes()
		var times: PackedFloat64Array = craft.note_times()
		# Where the race stood, note by note, and when its laps turned.
		var race_times := PackedFloat64Array()
		var race_lines := PackedStringArray()
		for i in lines.size():
			if lines[i].begins_with("race "):
				race_times.append(times[i])
				race_lines.append(lines[i])
		_per.append({"marks": craft.marks(), "resets": craft.resets(), "path": craft.path(PATH_EVERY), "path_times": craft.path_times(PATH_EVERY),
				"laps": laps_of(craft), "race_times": race_times, "race_lines": race_lines})
	_use(follow)
	for seat in seats:
		var drone: Node3D = seat.drone
		var race: Node = seat.race
		var before := {"view": seat.view, "race": {}, "clock": seat._sim_time_seen, "keys_aim": seat.keys_aim}
		if race:
			for what: String in race.NOTED + ["since_gate"]:
				before["race"][what] = race.get(what)
		_before.append(before)
		drone.show_recording(true)
		_arm.append(drone.get_arm_switch())
		_reset_requests.append(drone.get_reset_requests())
		# The arrows are the replay's, not the gimbal's.
		seat.keys_aim = false
		seat.forget_help()
		seat.replay = self
	if back == "menu":
		# The camera as the flight began with it (of two craft: the one followed).
		var tilt := String(about.get("tilt", "")).get_slice(",", follow if String(about.get("tilt", "")).contains(",") else 0)
		var fov := String(about.get("fov", "")).get_slice(",", follow if String(about.get("fov", "")).contains(",") else 0)
		if tilt != "" and not _is_plane(follow):
			flight.camera.rotation_degrees.x = clampf(float(tilt), 0.0, flight.CAMERA_TILT_MAX_DEG)
		if fov != "":
			flight.camera.fov = clampf(float(fov), flight.CAMERA_FOV_MIN_DEG, flight.CAMERA_FOV_MAX_DEG)
	view = flight.view
	if pair:
		_set_up_pair()

	_layer = CanvasLayer.new()
	_layer.layer = 5
	# (Across the whole window, not one half of it.)
	(seats[0].get_parent().get_parent() if seats.size() == 2 else self).add_child(_layer)
	_bar = Bar.new()
	_bar.replay = self
	_layer.add_child(_bar)
	# The settings lines stand on the bar, not under it.
	_lifted = bar_height()
	for seat in seats:
		seat.hud_info.offset_top -= _lifted
		seat.hud_info.offset_bottom -= _lifted

	time = clampf(at if at >= 0.0 else length() + at, 0.0, length())
	running = true
	running_changed.emit(true)
	var what := "replay"
	if pair:
		what = "replay of a %s: %s" % [PairLog.KINDS.get(_kind, "flight of two craft"),
				"both halves, each on its own craft" if not draws_craft else "both craft, X follows the other one"]
	elif String(about.get("tow", "")) != "":
		what = "replay of a tow flight from before both craft were written down: the craft the pilot began with alone"
	elif String(about.get("versus", "")) != "":
		what = "replay of player %s's flight in a match from before both players were written down: the other is not shown" % about.get("player", "1")
	elif about.is_empty():
		what = "replay of an old recording: it does not say the time of day, the wind or the track, and its attitude is to a tenth of a degree"
	if seats.size() > 1:
		# (Half a screen wide at the most: the match's standing is beside it.)
		Radio.say("replay over both halves: Space pause, Esc back, F1 keys")
	else:
		Radio.say(what + "  |  Space pause, R backwards, Up / Down speed, arrows step, C view, Esc leave, F1 all keys")
	_show()


## The marks, the path and the race of craft `which` are the ones `marks()`,
## `path()` and the rest give.
func _use(which: int) -> void:
	var of: Dictionary = _per[which]
	_marks = of["marks"]
	_resets = of["resets"]
	_path = of["path"]
	_path_times = of["path_times"]
	_laps = of["laps"]
	_race_times = of["race_times"]
	_race_lines = of["race_lines"]


func _is_plane(which: int) -> bool:
	return (_airframes[which] if pair else flight.drone.get_airframe()) in Settings.PLANES


## What a pair is shown with: on one screen a model of each craft, for the
## flight's own; the tow line and the landing spot; each player's ray,
## flash and name; what the time bar marks.
func _set_up_pair() -> void:
	_world = Node3D.new()
	_world.top_level = true
	add_child(_world)
	var towed := _kind in ["tow", "tow2"]
	var versus: Node = flight.versus
	if draws_craft:
		_own_model = flight.model
		if flight.tow:
			# (Its models and its line are put away: `shown_line` is no line.)
			for craft: Node3D in flight.tow.models.values():
				craft.visible = false
			flight.tow.shown_line = "put away"
		else:
			_own_model.visible = false
		for which in 2:
			var donor: Drone = Drone.new()
			donor.set_airframe(_airframes[which])
			_models.append(flight.build_model(donor, _world))
			_hooks.append(donor.get_tow_hook())
			donor.free()
		flight.drone.show_as(_airframes[follow])
		flight.look_from(_models[follow])
		if towed:
			_line = Tow.new_line()
			_world.add_child(_line)
			if flight.tow == null:
				_spot = Tow.new_spot()
				_world.add_child(_spot)
	elif versus:
		versus.show_recorded(true)
	for which in 2:
		var colour: Color = Hud.COLORS[which]
		var beam := Tow.new_line()
		var glow := StandardMaterial3D.new()
		glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		glow.albedo_color = colour.lerp(Color.WHITE, 0.4)
		glow.emission_enabled = true
		glow.emission = colour
		glow.emission_energy_multiplier = 4.0
		beam.material_override = glow
		beam.visible = false
		_world.add_child(beam)
		_beams.append(beam)
		# Where a ray or a crash hit this player's craft: a ball of light
		# that grows and fades.
		var flash := MeshInstance3D.new()
		var ball := SphereMesh.new()
		ball.radius = 0.5
		ball.height = 1.0
		ball.radial_segments = 16
		ball.rings = 8
		var light := StandardMaterial3D.new()
		light.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		light.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		light.albedo_color = Color(1.0, 0.5, 0.2, 0.6)
		ball.material = light
		flash.mesh = ball
		flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		flash.visible = false
		_world.add_child(flash)
		_flashes.append(flash)
		if draws_craft:
			# Its name over each craft (a match on a split screen has its own).
			var label := Label3D.new()
			label.text = craft_name(which).to_upper()
			label.font_size = 36
			label.outline_size = 10
			label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			label.fixed_size = true
			label.pixel_size = 0.0011
			label.modulate = colour
			_world.add_child(label)
			_names.append(label)
	_happenings = happenings_of(pair)


func length() -> float:
	if pair:
		return pair.length()
	return recording.length() if recording else 0.0


func path() -> PackedVector3Array:
	return _path


func path_times() -> PackedFloat64Array:
	return _path_times


func marks() -> PackedFloat64Array:
	return _marks


func lap_times() -> PackedFloat64Array:
	return _laps


func resets() -> PackedFloat64Array:
	return _resets


func place() -> Vector3:
	return flight.drone.global_position if flight else Vector3.ZERO


## How many craft are shown: 1, or the 2 of a pair.
func craft_count() -> int:
	return crafts.size()


## Which craft the view is with (the one `path()` and the rest are of).
func followed() -> int:
	return follow


## Which craft the flight `of` (main.gd) shows: on a split screen its
## half's own, else the one followed.
func craft_of(of: Node) -> int:
	var seat := seats.find(of)
	return int(_seat_craft[seat]) if seats.size() > 1 and seat >= 0 else follow


## What craft `which` is called: a player, or the tug and the glider.
func craft_name(which: int) -> String:
	if pair == null:
		return "the craft"
	if _kind in ["tow", "tow2"]:
		return "tug" if which == 0 else "glider"
	return "player %d" % (which + 1)


func path_of(which: int) -> PackedVector3Array:
	return _per[which]["path"]


func path_times_of(which: int) -> PackedFloat64Array:
	return _per[which]["path_times"]


func marks_of(which: int) -> PackedFloat64Array:
	return _per[which]["marks"]


func lap_times_of(which: int) -> PackedFloat64Array:
	return _per[which]["laps"]


func resets_of(which: int) -> PackedFloat64Array:
	return _per[which]["resets"]


## Where craft `which` is at the moment shown.
func place_of(which: int) -> Vector3:
	return crafts[which].pose_at(time).origin


## What the time bar marks of a pair besides marked moments and laps:
## [moment (s), what (a key of `HAPPENINGS`), player (1 or 2; 0: both)].
func happenings() -> Array:
	return _happenings


## The view goes over to craft `which` of a pair (X): the `Drone` node, the
## cameras, the readouts and the sound are that one from now on.
func follow_craft(which: int) -> void:
	if not draws_craft or which == follow or which < 0 or which > 1:
		return
	follow = which
	recording = crafts[which]
	_use(which)
	flight.drone.show_as(_airframes[which])
	flight.look_from(_models[which])
	if view == VIEW_FREE:
		_free.make_current()
	followed_changed.emit(which)
	Radio.say("with %s%s (%s)" % ["the " if _kind in ["tow", "tow2"] else "", craft_name(which), Settings.DRONES.get(_airframes[which], _airframes[which])])
	_show()


## The settings lines while a replay runs: `camera`, main.gd's line of the
## camera, then what is shown and the keys.
func info(camera: String) -> String:
	var about: Dictionary = pair.about() if pair else recording.about()
	var what := log_path.get_file().get_basename()
	if about.has("map"):
		var wind := String(about.get("wind", "0")).split(",")
		what = "%s, %s, time of day: %s, %s" % [map_name(about["map"]),
				"%s: %s and %s" % [PairLog.KINDS.get(_kind, "two craft"), _airframes[0], _airframes[1]] if pair else about.get("craft", ""),
				about.get("time", "default"),
				"calm" if float(wind[0]) < 0.5 else "wind %d km/h from %03d" % [roundi(float(wind[0])), roundi(float(wind[1])) if wind.size() > 1 else 270]]
	if back == "flight":
		what = "this flight so far"
	return "%s\nreplay of %s  |  flown by: %s  |  view: %s\nSpace pause, R backwards, Up / Down speed, Left / Right step, Tab marked moments, C view, %sEsc %s, F1 or ? all keys  |  radio: %s (M)" % [
			camera.get_slice(", view:", 0), what, recording.controller(), VIEW_NAMES[view].get_slice(":", 0),
			"X other craft, " if draws_craft else "",
			"back to the flight" if back == "flight" else "leave", Radio.status()]


## How the two craft of a pair stand at the moment shown, for the middle of
## the top of `of`'s screen (main.gd's race readout): a tow's line and who
## flies each craft; a match's score (on a split screen the match's own
## displays have it); and on one screen, which craft the view is with.
func readout(of: Node = null) -> String:
	if pair == null:
		return ""
	var lines := PackedStringArray()
	if _kind in ["tow", "tow2"] and not _tow.is_empty():
		var line := String(_tow.get("line", "attached"))
		if line == "attached":
			# The pull as last sampled, if that is newer than the tow's word.
			var pull: Dictionary = pair.state_at("pull", 0, time)
			var newton := float(pull["n"]) if pull.get("at", -1.0) > _tow["at"] else float(_tow.get("tension", 0.0))
			lines.append("ON TOW  %2.0f N of %2.0f N" % [newton, float(_tow.get("weak_link", 0.0))])
		elif line == "released":
			lines.append("RELEASED" + {"p1": " by player 1", "p2": " by player 2", "program": " by the tug's program"}.get(_tow.get("by", "-"), ""))
		else:
			lines.append("LINE BROKEN (weak link, %2.0f N)" % float(_tow.get("weak_link", 0.0)))
		var blocked := String(_tow.get("blocked", "-"))
		if blocked != "-":
			lines.insert(0, blocked.replace("_", " ").to_upper())
		var flown := String(_tow.get("flown", "program,program")).split(",")
		var phase := String(_tow.get("phase", ",")).split(",")
		var who := PackedStringArray()
		for which in 2:
			var by := {"p1": "player 1" if _kind == "tow2" else "the pilot", "p2": "player 2"}.get(flown[which], "itself: " + phase[which].replace("_", " ")) as String
			who.append("%s: %s" % [craft_name(which), by])
		lines.append("\n".join(who))
	elif draws_craft and not _match.is_empty():
		var state := String(_match.get("state", "countdown"))
		var clock := float(_match.get("clock", 0.0)) + (time - float(_match["at"]) if state != "over" else 0.0)
		var go := PairLog.both(String(_match.get("go", "3,3")))
		var winner := int(_match.get("winner", 0))
		match _kind:
			"deathmatch":
				var life := PairLog.both(String(_match.get("life", "0,0")))
				var whole := PairLog.both(String(pair.about().get("life", "100,100")))
				var kills := PairLog.both(String(_match.get("kills", "0,0")))
				var dead := PairLog.both(String(_match.get("dead", "0,0")))
				var back_at := PairLog.both(String(_match.get("respawn", "0,0")))
				var safe := PairLog.both(String(_match.get("safe", "0,0")))
				var each := PackedStringArray()
				for i in 2:
					var how := "life %d of %d" % [life[i], whole[i]]
					if dead[i] != 0.0:
						how = "SHOT DOWN, back in %d s" % ceili(maxf(back_at[i] - clock, 0.0))
					elif clock < safe[i]:
						how += " (protected)"
					each.append("PLAYER %d  %s  kills %d" % [i + 1, how, kills[i]])
				lines.append("\n".join(each))
			"race":
				var passes := PairLog.both(String(_match.get("passes", "0,0")))
				var done := PairLog.both(String(_match.get("finished", "-1,-1")))
				var each := PackedStringArray()
				for i in 2:
					each.append("PLAYER %d  %s" % [i + 1, "home in %s" % Bar.clock(done[i] - go[i]) if done[i] >= 0.0 and done[i] <= clock + 0.001
							else "%d gates" % maxi(int(passes[i]) - 1, 0)])
				lines.append("\n".join(each))
			"chase":
				var held := PairLog.both(String(_match.get("held", "0,0")))
				lines.append("PLAYER %s LEADS\nheld %.1f s : %.1f s\nturn %d, %s s left" % [_match.get("leader", "1"), held[0], held[1],
						int(_match.get("turn", 0)) + 1, _match.get("left", "0")])
		if state == "over":
			lines.append(["NOT DECIDED", "PLAYER 1 WINS", "PLAYER 2 WINS", "A DRAW"][clampi(winner, 0, 3)])
		elif clock < maxf(go[0], go[1]):
			lines.append("GO in %d" % ceili(maxf(go[0], go[1]) - clock) if is_equal_approx(go[0], go[1])
					else "GO: player 1 in %d s, player 2 in %d s" % [ceili(maxf(go[0] - clock, 0.0)), ceili(maxf(go[1] - clock, 0.0))])
	if draws_craft:
		lines.append("with %s%s  (X: the other)" % ["the " if _kind in ["tow", "tow2"] else "", craft_name(follow)])
	return "\n".join(lines)


## The height of the time bar along the bottom, px.
func bar_height() -> float:
	return 30.0 * Settings.text_scale() if running or _bar != null else 0.0


## Show the moment `to`, wherever it is played from.
func seek(to: float) -> void:
	time = clampf(to, 0.0, length())
	_turned = 0.0
	_show()


## A frame of the showing, `delta` seconds of the screen's time: called by
## main.gd before it draws anything (on a split screen by both halves:
## the first to ask moves it on).
func advance(delta: float) -> void:
	if not running or (seats.size() > 1 and Engine.get_process_frames() == _advanced):
		return
	_advanced = Engine.get_process_frames()
	# A pad or a radio: its arm switch pauses, its reset leaves.
	for k in seats.size():
		var drone: Node3D = seats[k].drone
		var arm: bool = drone.get_arm_switch()
		if arm != _arm[k]:
			_arm[k] = arm
			_toggle_pause()
		if drone.get_reset_requests() != _reset_requests[k]:
			leave()
			return
	_turned = 0.0
	if not paused:
		_turned = delta * speed
		time += delta * speed
		if time >= length() and speed > 0.0 or time <= 0.0 and speed < 0.0:
			# The end (or, backwards, the start): it stands there.
			time = clampf(time, 0.0, length())
			paused = true
	if view == VIEW_FREE and not (flight.help_layer and flight.help_layer.visible):
		var move := Vector3(float(Input.is_key_pressed(KEY_D)) - float(Input.is_key_pressed(KEY_A)),
				float(Input.is_key_pressed(KEY_E)) - float(Input.is_key_pressed(KEY_Q)),
				float(Input.is_key_pressed(KEY_S)) - float(Input.is_key_pressed(KEY_W)))
		var fast := 4.0 if Input.is_key_pressed(KEY_SHIFT) else 1.0
		_free.global_position += _free.global_basis * move * _free_speed * fast * delta
	_show()


## The craft, the race and the bar as they are at `time`.
func _show() -> void:
	for k in seats.size():
		var seat := seats[k]
		var which: int = _seat_craft[k] if seats.size() > 1 else follow
		seat.drone.show_moment(crafts[which], time, paused)
		var race: Node = seat.race
		if race:
			# The last note at or before this moment.
			var race_times: PackedFloat64Array = _per[which]["race_times"]
			var i := race_times.bsearch(time, false) - 1
			if i >= 0:
				race.show_noted(_per[which]["race_lines"][i], time - race_times[i])
			else:
				race.show_noted(NO_RACE, 1000.0)
			var eye: Camera3D = seat.get_viewport().get_camera_3d()
			race.point(eye.global_position if eye else seat.drone.global_position)
	if pair:
		_show_pair()
	_bar.queue_redraw()


## The two craft and what is between them as they are at `time`: every
## bit of it read from how things stood then, whichever way the moment was
## come to.
func _show_pair() -> void:
	for which in _models.size():
		var craft: Node3D = _models[which]
		craft.global_transform = crafts[which].pose_at(time)
		craft.set_surfaces(crafts[which].surfaces_at(time))
		craft.update(crafts[which].rotor_speeds_at(time), _turned)
	_tow = pair.state_at("tow", 0, time)
	_match = pair.state_at("match", 0, time)
	var line := String(_tow.get("line", "attached"))
	if _line:
		Tow.lay_line(_line, _models[0].global_transform * _hooks[0], _models[1].global_transform * _hooks[1], line == "attached")
		# The line let go or broken, a release that can open is open.
		for craft in _models:
			craft.set_release(line != "attached")
		if _spot:
			_spot.visible = _tow.has("spot")
			if _spot.visible:
				_spot.global_position = PairLog.place(_tow["spot"])
	elif not draws_craft and seats[0].tow:
		seats[0].tow.shown_line = line
	if not draws_craft and flight.versus:
		flight.versus.show_noted(_match, time - float(_match.get("at", time)))
	for which in _beams.size():
		# The player's last ray, while its beam is seen.
		var shot: Dictionary = pair.state_at("shot", which + 1, time)
		var seen: bool = not shot.is_empty() and time - float(shot["at"]) <= BEAM_SHOWN and shot.has("from") and shot.has("to")
		_beams[which].visible = seen
		if seen:
			var from := PairLog.place(shot["from"])
			var to := PairLog.place(shot["to"])
			# (From just under the lens, as it was drawn in the match.)
			Tow.lay_line(_beams[which], from + (to - from).normalized() * 0.6 - Vector3.UP * 0.1, to, true)
		# The last blow this player's craft took.
		var hit: Dictionary = pair.state_at("hit", which + 1, time)
		var since := time - float(hit.get("at", -1000.0))
		var flash := _flashes[which]
		flash.visible = since >= 0.0 and since <= FLASH_SHOWN
		if flash.visible:
			var f := since / FLASH_SHOWN
			flash.global_position = crafts[which].pose_at(time).origin
			flash.scale = Vector3.ONE * lerpf(0.6, 2.2, f)
			((flash.mesh as SphereMesh).material as StandardMaterial3D).albedo_color.a = 0.7 * (1.0 - f)
	var eye := get_viewport().get_camera_3d()
	for which in _names.size():
		# The other craft's name over it, fading out as it comes near the
		# eye (as in a match); the craft followed needs none.
		var label := _names[which]
		var at: Vector3 = _models[which].global_position
		var alpha := clampf((at.distance_to(eye.global_position) - NAME_NEAR) / (NAME_FAR - NAME_NEAR), 0.0, 1.0) if eye else 1.0
		label.visible = which != follow and alpha > 0.0
		label.modulate.a = alpha
		label.outline_modulate.a = alpha
		label.global_position = at + Vector3.UP * (0.25 + 0.6 * float(_models[which].size))


func _toggle_pause() -> void:
	paused = not paused
	if not paused and speed > 0.0 and time >= length():
		time = 0.0
	elif not paused and speed < 0.0 and time <= 0.0:
		time = length()


## The next view of `of` (the flight whose key it was): main.gd's three,
## then on one screen the free camera, which starts from where the
## picture was looked at.
func _next_view(of: Node) -> void:
	if seats.size() > 1:
		of._set_view((of.view + 1) % VIEW_FREE)
		Radio.say("view: " + VIEW_NAMES[of.view])
		return
	var from := get_viewport().get_camera_3d()
	view = (view + 1) % (VIEW_FREE + 1)
	if view == VIEW_FREE:
		if _free == null:
			_free = Camera3D.new()
			_free.fov = flight.OUTSIDE_FOV_DEG
			_free.near = 0.05
			_free.far = flight.outside.far
			add_child(_free)
		# (Seen from outside: the craft is drawn whole.)
		flight._set_view(flight.VIEW_CHASE)
		if from:
			_free.global_transform = from.global_transform
		_free.make_current()
	else:
		flight._set_view(view)
	Radio.say("view: " + VIEW_NAMES[view])


## A key pressed while the replay runs (main.gd asks first, `from` the
## flight asking): true if it was the replay's, or one of the flight's that
## means nothing here; false for those main.gd still takes (the readouts,
## the camera, the help).
func key(event: InputEventKey, from: Node = null) -> bool:
	if not running:
		return true
	var of: Node = from if from != null else flight
	var helping: bool = of.help_layer != null and of.help_layer.visible
	# ( ) and ?, wherever the keyboard has them.
	if event.unicode in [40, 41, 63] or event.keycode in [KEY_F1, KEY_QUESTION]:
		return false
	if helping:
		return event.keycode != KEY_ESCAPE
	var long := event.shift_pressed
	match event.keycode:
		KEY_LEFT, KEY_RIGHT:
			var way := 1.0 if event.keycode == KEY_RIGHT else -1.0
			if paused:
				seek(time + way * (STEP_LONG if long else STEP))
			else:
				seek(time + way * (JUMP_LONG if long else JUMP))
			return true
	if event.echo:
		return true
	match event.keycode:
		KEY_SPACE, KEY_P:
			_toggle_pause()
		KEY_R:
			speed = -speed
			paused = false
			Radio.say("replay backwards" if speed < 0.0 else "replay forwards")
		KEY_UP, KEY_DOWN:
			var i := clampi(SPEEDS.find(absf(speed)) + (1 if event.keycode == KEY_UP else -1), 0, SPEEDS.size() - 1)
			speed = signf(speed) * SPEEDS[i]
		KEY_HOME:
			seek(0.0)
		KEY_END:
			seek(length())
		KEY_TAB:
			_to_mark(-1 if long else 1)
		KEY_C, KEY_V:
			_next_view(of)
		KEY_X:
			if draws_craft:
				follow_craft(1 - follow)
			elif pair:
				Radio.say("each half is with its own craft")
		KEY_ESCAPE:
			leave()
		KEY_E:
			# (The free camera's way up; else main.gd's richer light.)
			return view == VIEW_FREE
		KEY_U, KEY_Y, KEY_I, KEY_O, KEY_F4, KEY_SEMICOLON, KEY_J, KEY_K, KEY_H, KEY_L, KEY_F, KEY_B, KEY_G, KEY_F9, KEY_MINUS, KEY_EQUAL:
			return false
		KEY_M:
			# Shift+M: the prop sound. (Plain M is the radio's.)
			return not event.shift_pressed
	return true


## To the marked moment after (`way` 1) or before (-1) this one: of two
## craft, either pilot's.
func _to_mark(way: int) -> void:
	var all := PackedFloat64Array()
	for of in _per:
		all.append_array(of["marks"])
	all.sort()
	var to := -1.0
	for at in all:
		if way > 0 and at > time + 0.05 and to < 0.0:
			to = at
		elif way < 0 and at < time - 0.05:
			to = at
	if to < 0.0:
		Radio.say("no moment marked %s this one" % ("after" if way > 0 else "before"))
	else:
		seek(to)


func _unhandled_input(event: InputEvent) -> void:
	if not running or view != VIEW_FREE:
		return
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_free.rotation.y -= event.relative.x * 0.005
		_free.rotation.x = clampf(_free.rotation.x - event.relative.y * 0.005, -1.5, 1.5)
		_free.rotation.z = 0.0
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_free_speed = minf(_free_speed * 1.25, 400.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_free_speed = maxf(_free_speed / 1.25, 0.5)


## Leave: back to the start screen, or to the flight it was started in,
## which is then paused where it stood.
func leave() -> void:
	if not running:
		return
	_end()


func _end() -> void:
	var was_running := running
	running = false
	if was_running:
		running_changed.emit(false)
	if back == "menu":
		# The start screen opens its recordings again.
		Settings.replay = {"back": log_path}
		get_tree().change_scene_to_file("res://menu.tscn")
		return
	if draws_craft and was_running:
		# The flight's own craft again, in place of the replay's models.
		if flight.tow:
			for craft: Node3D in flight.tow.models.values():
				craft.visible = true
			flight.tow.shown_line = ""
		else:
			_own_model.visible = true
	for k in seats.size():
		var seat := seats[k]
		var drone: Node3D = seat.drone
		drone.show_recording(false)
		if was_running:
			var before: Dictionary = _before[k]
			drone.set_paused(true)
			seat.hud_info.offset_top += _lifted
			seat.hud_info.offset_bottom += _lifted
			seat.keys_aim = before["keys_aim"]
			seat._sim_time_seen = before["clock"]
			if seat.race:
				for what: String in before["race"]:
					seat.race.set(what, before["race"][what])
				seat.race.moved()
			if draws_craft:
				seat.look_from(seat.tow.active_model() if seat.tow else _own_model)
			seat._set_view(before["view"])
		seat.replay = null
		seat.forget_help()
	if was_running:
		if seats.size() > 1:
			if seats[0].tow:
				seats[0].tow.shown_line = ""
			if flight.versus:
				flight.versus.show_recorded(false)
		Radio.say("back in the flight, paused: P carries on")
	flight.replay = null
	if _layer and _layer.get_parent() != self:
		_layer.queue_free()
	queue_free()


## The time bar along the bottom: how it is played and the moment, then the
## flight from end to end with the moments marked, the laps and the resets
## (of two craft: each one's on its side of the line, and what happened
## between them).
## A click or a drag on it goes to that moment.
class Bar extends Control:
	var replay: Node

	func _init() -> void:
		set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _process(_delta: float) -> void:
		var tall: float = replay.bar_height()
		if size.y != tall:
			offset_top = -tall
			offset_bottom = 0.0

	## Where the line of the flight begins and ends, px.
	func _line() -> Vector2:
		var k: float = size.y / 30.0
		return Vector2(minf(400.0 * k, size.x * 0.45), size.x - 16.0 * k)

	func _x(at: float) -> float:
		var line := _line()
		return lerpf(line.x, line.y, at / maxf(replay.length(), 0.001))

	func _draw() -> void:
		if size.y < 1.0:
			return
		var k: float = size.y / 30.0
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.03, 0.04, 0.06, 0.78))
		var font := get_theme_default_font()
		var how := "PAUSED" if replay.paused else ("%sx" % str(absf(replay.speed)).trim_suffix(".0") + (" BACKWARDS" if replay.speed < 0.0 else ""))
		var text := "REPLAY  %s   %s / %s" % [how, clock(replay.time), clock(replay.length())]
		draw_string(font, Vector2(14.0 * k, size.y * 0.5 + 6.0 * k), text, HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(16.0 * k), Color(1.0, 0.86, 0.45))
		var line := _line()
		var y := size.y * 0.5
		draw_line(Vector2(line.x, y), Vector2(line.y, y), Color(1, 1, 1, 0.35), 4.0 * k)
		draw_line(Vector2(line.x, y), Vector2(_x(replay.time), y), Color(1.0, 0.86, 0.45), 4.0 * k)
		if replay.craft_count() > 1:
			_draw_two(y, k)
		else:
			for at: float in replay.resets():
				draw_line(Vector2(_x(at), y - 6.0 * k), Vector2(_x(at), y + 6.0 * k), Color(0.7, 0.7, 0.7, 0.9), 2.0 * k)
			for at: float in replay.lap_times():
				draw_line(Vector2(_x(at), y - 9.0 * k), Vector2(_x(at), y + 9.0 * k), Color.WHITE, 2.0 * k)
			for at: float in replay.marks():
				var x := _x(at)
				draw_colored_polygon(PackedVector2Array([Vector2(x - 5.0 * k, y - 12.0 * k), Vector2(x + 5.0 * k, y - 12.0 * k), Vector2(x, y - 3.0 * k)]), Color(1.0, 0.9, 0.2))
		draw_circle(Vector2(_x(replay.time), y), 7.0 * k, Color(1.0, 0.86, 0.45))
		draw_arc(Vector2(_x(replay.time), y), 7.0 * k, 0, TAU, 24, Color.BLACK, 1.5)

	## Two craft: player 1's (or the tug's) resets, laps, marked moments,
	## hits and kills above the line, player 2's (the glider's) below it;
	## what is both's (the line let go, the end of a match) across it.
	func _draw_two(y: float, k: float) -> void:
		for which in 2:
			var way := -1.0 if which == 0 else 1.0
			for at: float in replay.resets_of(which):
				draw_line(Vector2(_x(at), y), Vector2(_x(at), y + way * 6.0 * k), Color(0.7, 0.7, 0.7, 0.9), 2.0 * k)
			for at: float in replay.lap_times_of(which):
				draw_line(Vector2(_x(at), y), Vector2(_x(at), y + way * 9.0 * k), Color.WHITE, 2.0 * k)
			for at: float in replay.marks_of(which):
				var x := _x(at)
				draw_colored_polygon(PackedVector2Array([Vector2(x - 5.0 * k, y + way * 12.0 * k), Vector2(x + 5.0 * k, y + way * 12.0 * k),
						Vector2(x, y + way * 3.0 * k)]), Color(1.0, 0.9, 0.2))
		for happened: Array in replay.happenings():
			var x := _x(happened[0])
			var colour: Color = replay.HAPPENINGS[happened[1]]
			if happened[2] == 0:
				draw_line(Vector2(x, y - 11.0 * k), Vector2(x, y + 11.0 * k), colour, 3.0 * k)
				continue
			var way := -1.0 if happened[2] == 1 else 1.0
			draw_line(Vector2(x, y + way * 2.0 * k), Vector2(x, y + way * (11.0 if happened[1] == "kill" else 7.0) * k), colour, 2.0 * k)
			if happened[1] == "kill":
				draw_circle(Vector2(x, y + way * 11.0 * k), 3.0 * k, colour)

	func _gui_input(event: InputEvent) -> void:
		var pressed: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed
		var dragged: bool = event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT
		if pressed or dragged:
			var line := _line()
			replay.seek(replay.length() * clampf((event.position.x - line.x) / maxf(line.y - line.x, 1.0), 0.0, 1.0))
			accept_event()

	static func clock(seconds: float) -> String:
		return "%d:%05.2f" % [int(seconds / 60.0), fmod(seconds, 60.0)]
