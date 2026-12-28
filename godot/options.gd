extends RefCounted
## What the command line names, looked at before anything is built from it
## (menu.gd, the first scene, does): a map by its name alone or its whole
## path, and every option whose value is one of a list or a number. A value
## that is none of them used to be taken for the default without a word, or,
## for a map, to crash a build (GDScript in a build does not stop at a call
## on nothing: main.gd went on with no map, into the engine, which fell over
## it). Now it is one line saying what there is, and the game ends with
## `EXIT_CODE`. So does an option there is none of (`NAMES`), one whose
## value is set apart by a space, and one put before the `--`.

const Settings := preload("res://settings.gd")
const Daylight := preload("res://maps/daylight.gd")
const Tracks := preload("res://maps/tracks.gd")
const Quality := preload("res://quality.gd")

const MAPS_DIR := "res://maps/"
## Maps that need something fetched first, and the file that shows it is
## there.
const NEEDS := {"bistro": "res://bistro/MainScene.tscn", "citadel_v2": "res://maps/citadel_v2/fab/present.tres",
		"citadel_v2_night": "res://maps/citadel_v2/fab/present.tres"}
## What the game ends with when the command line is wrong.
const EXIT_CODE := 2

## Options that take one of a list, and what the list is of.
const ONE_OF := {
	"--drone": ["airframe", "drones"], "--drone2": ["airframe", "drones"], "--fc": ["flight controller", "controllers"],
	"--time": ["time of day", "times"], "--track": ["track", "tracks"], "--battery": ["battery", "batteries"],
	"--gps": ["GPS", "gps"], "--versus": ["match", "matches"], "--realism": ["realism", "realism"],
	"--ghost": ["ghost", "ghosts"], "--quality": ["picture quality", "qualities"], "--view": ["view", "views"],
	"--minimap": ["minimap", "minimaps"], "--tow-roles": ["pair of tow roles", "tow_roles"],
	"--video-range": ["video range", "video_ranges"],
}
## Options that take a number: whether it must be whole, and the least it
## may be.
const NUMBERS := {
	"--battery-mah": [false, 0.0], "--laps": [true, 1.0], "--kills": [true, 1.0], "--time-limit": [false, 0.0],
	"--chase-distance": [false, 0.0], "--chase-seconds": [false, 0.0], "--chase-turns": [true, 1.0],
	"--shot-after": [false, 0.0], "--minutes": [false, 0.0], "--hud": [true, 0.0], "--map-server": [true, 1.0],
}

## Every option the game takes after `--`, and whether a value goes with
## it: "=" one must (--map=flat), "" none may (--bench), "?" one may
## (--video, --video=off). A name that is not here is a slip of the pen
## (--mpa=flat) and ends the game like a wrong value, with the nearest
## name there is. The game's scripts each read the command line for
## themselves; tests/options_test.gd reads all of them and fails on an
## option one of them takes that is not listed here.
const NAMES := {
	# The flight (main.gd).
	"--map": "=", "--drone": "=", "--fc": "=", "--time": "=", "--wind": "=", "--track": "=", "--gates": "=",
	"--battery": "=", "--battery-mah": "=", "--gps": "=", "--tow": "=", "--tow-spot": "=", "--tow-roles": "=",
	"--view": "=", "--hud": "=", "--shot": "=", "--shot-after": "=",
	# Two players (menu.gd, split.gd).
	"--two-players": "", "--drone2": "=", "--versus": "=", "--laps": "=", "--fair": "?", "--realism": "=",
	"--kills": "=", "--time-limit": "=", "--ghost": "=", "--chase-distance": "=", "--chase-seconds": "=",
	"--chase-turns": "=",
	# The picture and the screen (quality.gd, picture.gd, minimap.gd, maps/citadel_v2_props.gd).
	"--quality": "=", "--quality-set": "=", "--aa": "=", "--full-screen": "", "--windowed": "", "--borderless": "",
	"--minimap": "=", "--minimap-scale": "=", "--minimap-heading-up": "", "--minimap-tiles": "=", "--props": "=",
	# Links to other programs (video_feed.gd, map_server.gd).
	"--video": "?", "--video-range": "=", "--map-server": "?",
	# The build's own benchmark (bench_app.gd).
	"--bench": "", "--minutes": "=", "--label": "=", "--at": "=", "--max-fps": "=", "--out": "=", "--path": "=",
	"--shots": "=",
}
## Options of the game's that Godot has by the same name: before `--` they
## are Godot's.
const GODOTS_TOO := ["--path", "--windowed", "--borderless", "--max-fps"]
## The scripts that are programs of their own (run with `-s`, or as a
## scene of their own, never through the start screen) and the options
## each takes: not the game's, and not looked at by `wrong`. Kept whole by
## the same test.
const OWN := {
	"licences.gd": ["--write"],
	"maps/props/birds_preview.gd": ["--night", "--out", "--time"],
	"maps/props/boats_preview.gd": ["--night", "--out", "--wind"],
	"maps/props/fields_preview.gd": ["--night", "--out", "--wind"],
	"maps/props/fire_preview.gd": ["--bench", "--night", "--out"],
	"maps/props/flags_preview.gd": ["--night", "--out"],
	"maps/props/laundry_preview.gd": ["--night", "--out", "--seeds", "--wind", "--wind-dir"],
	"maps/props/mills_preview.gd": ["--night", "--out", "--wind"],
	"maps/props/siege_preview.gd": ["--night", "--out", "--solids", "--stats"],
	"maps/props/smoke_preview.gd": ["--measure", "--night", "--out", "--tag", "--wind"],
	"maps/props/street_preview.gd": ["--night", "--out", "--wind"],
	"maps/props/works_preview.gd": ["--night", "--out", "--solids"],
	"tests/quit_flight.gd": ["--kind"],
	"tools/bake_citadel_v2.gd": ["--no-kits"],
	"tools/bench.gd": ["--fisheye", "--hud", "--inventory", "--label", "--out", "--path", "--render-scale", "--scaler",
		"--series", "--shots", "--split", "--split-fov", "--toggle", "--warmup-speed"],
	"tools/build_citadel_v2_props.gd": ["--dry-run", "--list", "--only", "--probe"],
	"tools/build_citadel_v2_terrain.gd": ["--dry", "--preview"],
	"tools/build_citadel_v2_woodwork.gd": ["--dry-run", "--list", "--textures"],
	"tools/check_citadel_v2_courses.gd": ["--block", "--map"],
	"tools/check_occluders.gd": ["--every", "--frames", "--from", "--map", "--out", "--path", "--to"],
	"tools/flyin.gd": ["--every", "--from", "--hud", "--out", "--path", "--settle", "--step", "--to"],
	"tools/precompute_racing_lines.gd": ["--add", "--also", "--budget", "--drones", "--jobs", "--maps", "--pack", "--retry",
		"--routed", "--sizes", "--tracks", "--verify", "--work", "--world"],
	"tools/preview_craft_aerobat.gd": ["--night", "--out"],
	"tools/preview_craft_glider.gd": ["--night", "--out"],
	"tools/preview_craft_heavy.gd": ["--night", "--out"],
	"tools/preview_craft_heli.gd": ["--night", "--out"],
	"tools/preview_craft_hexa.gd": ["--night", "--out"],
	"tools/preview_craft_longrange.gd": ["--night", "--out"],
	"tools/preview_craft_plane.gd": ["--night", "--only", "--out"],
	"tools/preview_craft_racer.gd": ["--night", "--out", "--tilt"],
	"tools/preview_craft_three.gd": ["--night", "--out"],
	"tools/preview_craft_tug.gd": ["--night", "--only", "--out"],
	"tools/preview_craft_whoop.gd": ["--night", "--out"],
	"tools/preview_craft_wing.gd": ["--night", "--out"],
	"tools/preview_craft_x12.gd": ["--night", "--out"],
	"tools/preview_craft_x8.gd": ["--night", "--out"],
	"tools/rebuild_citadel_v2_ramparts.gd": ["--dry-run"],
	"tools/update_citadel_v2_far_pieces.gd": ["--dry-run"],
}


## The values a list of `ONE_OF` holds.
static func values(list: String) -> Array:
	match list:
		"drones":
			return Settings.DRONES.keys()
		"controllers":
			return Settings.CONTROLLERS
		"times":
			return Daylight.TIMES
		"tracks":
			var ids := []
			for variant: Dictionary in Tracks.VARIANTS:
				ids.append(variant["id"])
			return ids + ["classic", ""]
		"batteries":
			return Settings.BATTERY_MODES.keys()
		"gps":
			return Settings.GPS_KINDS.keys()
		"matches":
			return ["race", "deathmatch", "chase"]
		"realism":
			return Settings.REALISM.keys()
		"ghosts":
			return ["own", "other"]
		"qualities":
			return Quality.CHOICES.keys()
		"views":
			return ["chase", "ground"]
		"minimaps":
			return ["off", "small", "large"]
		"tow_roles":
			return ["tug,glider", "glider,tug"]
		"video_ranges":
			return Array(VideoLink.range_names())
		"gate_sizes":
			return Tracks.GATE_SIZES.keys()
		"gate_styles":
			return Tracks.GATE_STYLES.keys()
		"tow":
			return ["tug", "glider", "watch", "two"]
		"tugs":
			return Settings.TOW_TUGS
	return []


## The maps there are, by name: every scene in the maps folder that has
## what it needs.
static func maps() -> Array[String]:
	var names: Array[String] = []
	for file in DirAccess.get_files_at(MAPS_DIR):
		# Exported builds list scenes as "name.tscn.remap".
		var scene := file.trim_suffix(".remap")
		var name := scene.get_basename()
		if scene.ends_with(".tscn") and not names.has(name) and _has_what_it_needs(name):
			names.append(name)
	names.sort()
	return names


static func _has_what_it_needs(name: String) -> bool:
	var needs: String = NEEDS.get(name, "")
	return needs == "" or ResourceLoader.exists(needs)


## The scene of the map `named`: by its whole path ("res://maps/flat.tscn",
## or a scenery pack's level), or its name alone ("flat", "flat.tscn",
## "maps/flat.tscn"). Empty if there is none.
static func map_path(named: String) -> String:
	if named == "":
		return ""
	var at_all := named.begins_with("res://") or named.is_absolute_path()
	if at_all:
		return named if ResourceLoader.exists(named) else ""
	var path := MAPS_DIR + named.trim_prefix("maps/").trim_suffix(".tscn") + ".tscn"
	return path if ResourceLoader.exists(path) else ""


## What is wrong with the map `named`, in one line; empty if it can be flown.
static func wrong_map(named: String) -> String:
	var path := map_path(named)
	var there := maps()
	# (The school's twenty lessons are said as one.)
	var said: Array[String] = []
	var lessons := 0
	for name in there:
		if name.begins_with("school_"):
			lessons += 1
		else:
			said.append(name)
	var list := ", ".join(said) + (" and the flying school's %d lessons (school_01_throttle and on)" % lessons if lessons > 0 else "")
	if path == "":
		return "No map '%s'. There are: %s." % [named, list]
	var name := path.get_file().get_basename()
	if path.begins_with(MAPS_DIR) and not _has_what_it_needs(name):
		return "The map '%s' needs what is not here (%s). There are: %s." % [name, NEEDS[name], list]
	return ""


## What is wrong with the command line `args`, in one line (the first
## thing found); empty if nothing is.
static func wrong(args: PackedStringArray) -> String:
	for at in args.size():
		var arg := args[at]
		var named := wrong_name(args, at)
		if named != "":
			return named
		if not "=" in arg:
			continue
		var option := arg.get_slice("=", 0)
		var value := arg.substr(option.length() + 1)
		var parts := value.split(",")
		var said := ""
		if option == "--map":
			said = wrong_map(value)
		elif ONE_OF.has(option):
			said = _one_of(arg, value, ONE_OF[option][0], ONE_OF[option][1])
		elif NUMBERS.has(option):
			said = _number(arg, value, NUMBERS[option][0], NUMBERS[option][1])
			if said == "" and option == "--hud" and int(value) > 3:
				said = "--hud=%s: the flight displays are 0 to 3." % value
		elif option == "--gates":
			said = _one_of(arg, parts[0], "gate size", "gate_sizes")
			if said == "" and parts.size() > 1:
				said = _one_of(arg, parts[1], "gate style", "gate_styles")
		elif option == "--tow":
			said = _one_of(arg, parts[0], "tow", "tow")
			if said == "" and parts.size() > 1:
				said = _one_of(arg, parts[1], "tug", "tugs")
			if said == "" and parts.size() > 2:
				said = _number(arg, parts[2], false, 0.0)
		elif option == "--wind" or option == "--tow-spot":
			if parts.size() > 2 or (option == "--tow-spot" and parts.size() != 2):
				said = "%s=%s: two numbers with a comma between them." % [option, value]
			for part in parts:
				if said == "":
					said = _number(arg, part, false, 0.0 if option == "--wind" else -INF)
		elif option == "--minimap-scale":
			said = _number(arg, value, false, 0.0)
			if said == "" and not float(value) in [100.0, 250.0, 500.0, 1000.0, 0.0]:
				said = "--minimap-scale=%s: the minimap is 100, 250, 500 or 1000 metres across, or 0 for the whole map." % value
		elif option == "--aa":
			said = _smoothing(value)
		if said != "":
			return said
	return ""


## What is wrong with the name of the word at `at` of the command line
## `args`, or with how its value is given, in one line; empty if nothing is.
static func wrong_name(args: PackedStringArray, at: int) -> String:
	var arg := args[at]
	if not arg.begins_with("--"):
		# A value after a space: `--map flat`.
		var before := args[at - 1] if at > 0 else ""
		if NAMES.get(before, "") != "":
			return "%s %s: write it %s=%s, with = and no space." % [before, arg, before, arg]
		# (One dash for two: `-map=flat`.)
		var meant := nearest("-" + arg.get_slice("=", 0)) if arg.begins_with("-") else ""
		return "'%s' is not an option: the game's begin with two dashes%s." % [arg, ", as %s" % meant if meant != "" else ""]
	var name := arg.get_slice("=", 0)
	if not NAMES.has(name):
		var meant := nearest(name)
		if meant != "":
			return "%s: no option %s. The nearest is %s." % [arg, name, meant]
		var there := NAMES.keys()
		there.sort()
		return "%s: no option %s. There are: %s." % [arg, name, ", ".join(there)]
	if NAMES[name] == "=" and not "=" in arg:
		var next := args[at + 1] if at + 1 < args.size() else "--"
		if not next.begins_with("-"):
			return "%s %s: write it %s=%s, with = and no space." % [arg, next, arg, next]
		return "%s: it takes a value, as %s=<value>." % [arg, arg]
	if NAMES[name] == "" and "=" in arg:
		return "%s: %s takes no value." % [arg, name]
	return ""


## What is wrong with Godot's own part of the command line `args` (all of
## it, as OS.get_cmdline_args() gives it): an option of the game's put
## before the `--` that sets the two apart, where nobody reads it.
static func misplaced(args: PackedStringArray) -> String:
	for arg in args:
		if arg == "--" or arg == "++":
			break
		var name := arg.get_slice("=", 0)
		if NAMES.has(name) and not name in GODOTS_TOO:
			return "%s is before the -- that the game's options come after: write  -- %s" % [arg, arg]
	return ""


## The option nearest to `name` (as a slip of the pen would leave it: a few
## letters wrong, left out or swapped, or the name not finished); empty if
## none is near.
static func nearest(name: String) -> String:
	var best := ""
	var least := 1000
	for known: String in NAMES:
		var far := _distance(name, known)
		# (A name begun and not finished is nearer than its letters say.)
		if name.length() > 3 and known.begins_with(name):
			far = mini(far, 1)
		if far < least:
			least = far
			best = known
	return best if least <= maxi(2, (name.length() - 2) / 3) else ""


## How many letters are to be changed, added or dropped to make `b` of `a`;
## two swapped count as one.
static func _distance(a: String, b: String) -> int:
	var before := []
	var row := range(b.length() + 1)
	for i in range(1, a.length() + 1):
		var next := [i]
		for j in range(1, b.length() + 1):
			var cost := 0 if a[i - 1] == b[j - 1] else 1
			var least: int = mini(mini(row[j] + 1, next[j - 1] + 1), row[j - 1] + cost)
			if i > 1 and j > 1 and a[i - 1] == b[j - 2] and a[i - 2] == b[j - 1]:
				least = mini(least, before[j - 2] + 1)
			next.append(least)
		before = row
		row = next
	return row[b.length()]


## `given` is the option as it was written, `value` the part of it looked at.
static func _one_of(given: String, value: String, what: String, list: String) -> String:
	var there := values(list)
	if value in there:
		return ""
	var shown := []
	for name: String in there:
		shown.append(name if name != "" else "nothing (%s=)" % given.get_slice("=", 0))
	return "%s: no such %s%s. There are: %s." % [given, what, "" if given.ends_with("=" + value) else " as '%s'" % value, ", ".join(shown)]


static func _number(given: String, value: String, whole: bool, least: float) -> String:
	var valid := value.is_valid_int() if whole else value.is_valid_float()
	if valid and float(value) >= least and is_finite(float(value)):
		return ""
	var kind := "a whole number" if whole else "a number"
	return "%s: '%s' is not %s%s." % [given, value, kind, " of %d or more" % int(least) if least > -INF else ""]


## `--aa=`: what picture.gd takes.
static func _smoothing(value: String) -> String:
	if value in ["off", "smaa", "taa", "2x", "4x", "8x"]:
		return ""
	var kind := value.get_slice("-", 0)
	var size := value.substr(kind.length() + 1).trim_suffix("p")
	if kind in ["fsr2", "fsr1", "bilinear", "mfx", "mfxs"] and (not "-" in value or (size.is_valid_float() and float(size) > 0.0)):
		return ""
	return "--aa=%s: no such smoothing. There are: off, smaa, taa, 2x, 4x, 8x, and fsr2, fsr1, bilinear, mfx, mfxs, each alone or with a scale (fsr2-0.77) or a number of lines (fsr2-1080p)." % value
