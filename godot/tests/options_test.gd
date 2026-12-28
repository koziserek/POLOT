extends SceneTree
## The command line looked at before anything is built (options.gd),
## headless:
##   godot --headless --path godot -s tests/options_test.gd
## A map is taken by its name alone as by its whole path; a map, a drone, a
## track or any other value there is none of, and a number that is none, is
## answered with one line that names what there is; every value the game's
## own lists hold passes. Then the game itself, in processes of its own:
## started on a map by its name alone it flies; started with a wrong map,
## drone or track it says its one line, ends with 2 and does not crash.
## An option there is none of (`--mpa=flat`), a value set apart by a space
## (`--map flat`) and an option put before the `--` are answered the same
## way; and every option any script of the game's reads is one the list
## knows (the scripts are read for them here), as every option of a tool's
## or a preview's is in the list of its own.
## Quits with 1 if a check failed.

const Options := preload("res://options.gd")
const Settings := preload("res://settings.gd")

var _failed := 0


func _check(what: String, ok: bool, detail := "") -> void:
	print("%s  %s %s" % ["ok  " if ok else "FAIL", what, detail])
	if not ok:
		_failed += 1


func _initialize() -> void:
	_run.call_deferred()


## The game started with `args` after `--`, for 30 frames: [how it ended,
## what it said].
func _game(args: Array) -> Array:
	var said := []
	var code := OS.execute(OS.get_executable_path(), ["--headless", "--audio-driver", "Dummy", "--path",
			ProjectSettings.globalize_path("res://"), "--quit-after", "30", "--"] + args, said, true)
	return [code, "\n".join(said)]


## The same with `before` put before the `--`, among Godot's own.
func _game_with(before: Array, args: Array) -> Array:
	var said := []
	var code := OS.execute(OS.get_executable_path(), ["--headless", "--audio-driver", "Dummy", "--path",
			ProjectSettings.globalize_path("res://"), "--quit-after", "30"] + before + ["--"] + args, said, true)
	return [code, "\n".join(said)]


## Godot's own options that the tests' scripts name, to start the game with.
const GODOTS := ["--headless", "--audio-driver", "--path", "--quit-after", "--verbose", "--fixed-fps", "--display-driver",
		"--resolution", "--windowed"]
## Folders of other people's scripts, and of none.
const NOT_OURS := ["res://addons", "res://.godot", "res://fab_assets", "res://.godotfab", "res://bistro", "res://maps/citadel_v2/fab"]


## Every script of ours under `folder`, as its path from res://.
func _scripts(folder: String, found: PackedStringArray) -> void:
	for file in DirAccess.get_files_at(folder):
		if file.ends_with(".gd"):
			found.append((folder.path_join(file)).trim_prefix("res://"))
	for sub in DirAccess.get_directories_at(folder):
		if not folder.path_join(sub) in NOT_OURS:
			_scripts(folder.path_join(sub), found)


## The options the script at `path` reads: every "--name" written in it,
## and every name looked up in the table a script makes of all it is given
## (`_args.get("name")`, bench_app.gd and some tools).
func _options_read(path: String) -> Array:
	var text := FileAccess.get_file_as_string("res://" + path)
	var names := {}
	var written := RegEx.create_from_string("\"--([a-z0-9][a-z0-9-]*)")
	var looked_up := RegEx.create_from_string("\\b_?args(?:\\.get|\\.has)?[\\(\\[]\"([a-z0-9-]+)\"")
	for found in written.search_all(text) + looked_up.search_all(text):
		names["--" + found.get_string(1)] = true
	var sorted := names.keys()
	sorted.sort()
	return sorted


## Every script's options against the lists of options.gd.
func _every_option_is_listed() -> void:
	var scripts := PackedStringArray()
	_scripts("res://", scripts)
	var of_tools := {}
	for own: String in Options.OWN:
		for name: String in Options.OWN[own]:
			of_tools[name] = true
	var read_by_game := {}
	var unlisted := []
	var own_wrong := []
	var seen_own := 0
	for path in scripts:
		# (The lists themselves, and this test's slips of the pen.)
		if path == "options.gd" or path == "tests/options_test.gd":
			continue
		var names := _options_read(path)
		if Options.OWN.has(path):
			seen_own += 1
			var listed: Array = Options.OWN[path].duplicate()
			listed.sort()
			if listed != names:
				own_wrong.append("%s reads %s, listed %s" % [path, names, listed])
		elif path.begins_with("tests/"):
			# A test names the game's options, Godot's, and a tool's it starts.
			for name: String in names:
				if not Options.NAMES.has(name) and not name in GODOTS and not of_tools.has(name):
					unlisted.append("%s in %s" % [name, path])
		elif path.begins_with("tools/") or path.ends_with("_preview.gd") or FileAccess.get_file_as_string("res://" + path).begins_with("extends SceneTree"):
			# A program of its own that options.gd has not heard of.
			if not names.is_empty():
				own_wrong.append("%s reads %s and is not in Options.OWN" % [path, names])
		else:
			for name: String in names:
				read_by_game[name] = true
				if not Options.NAMES.has(name):
					unlisted.append("%s in %s" % [name, path])
	_check("every option a script of the game's reads is in Options.NAMES", unlisted.is_empty() and read_by_game.size() > 40,
			"%d read; not listed: %s" % [read_by_game.size(), unlisted])
	var unread := []
	for name: String in Options.NAMES:
		if not read_by_game.has(name):
			unread.append(name)
	_check("every option in Options.NAMES is read by a script of the game's", unread.is_empty(), str(unread))
	_check("every tool's and preview's own options are those listed in Options.OWN", own_wrong.is_empty()
			and seen_own == Options.OWN.size(), "%d of %d scripts; %s" % [seen_own, Options.OWN.size(), own_wrong])


## The lines of `said` that are the game's own complaint.
func _complaints(said: String) -> PackedStringArray:
	var lines := PackedStringArray()
	for line in said.split("\n"):
		if line.begins_with("POLOT: "):
			lines.append(line)
	return lines


func _run() -> void:
	# (The check's own word to the library, to say when it closes, is not
	# for the games started here: what they say is counted.)
	OS.set_environment("POLOT_QUIT_GUARD", "")
	_check("a map by its whole path", Options.map_path("res://maps/flat.tscn") == "res://maps/flat.tscn")
	for named: String in ["flat", "flat.tscn", "maps/flat.tscn"]:
		_check("a map by its name alone: " + named, Options.map_path(named) == "res://maps/flat.tscn", Options.map_path(named))
	_check("no map of that name", Options.map_path("flta") == "" and Options.map_path("res://flat") == "" and Options.map_path("") == "")
	var maps := Options.maps()
	_check("the maps there are", maps.has("flat") and maps.has("valley") and maps.has("school_01_throttle"), str(maps.size()))
	var no_map := Options.wrong(["--map=flta"])
	_check("a wrong map is answered with the maps there are", no_map.begins_with("No map 'flta'. There are: ") and "flat" in no_map
			and "valley" in no_map and "the flying school's 20 lessons" in no_map and not "\n" in no_map, no_map)
	_check("a map that is there is not complained of", Options.wrong(["--map=flat"]) == "" and Options.wrong(["--map=res://maps/valley.tscn"]) == "")

	# Every value of every list passes, and one that is in none does not.
	for option: String in Options.ONE_OF:
		var wrong := 0
		for value: String in Options.values(Options.ONE_OF[option][1]):
			if Options.wrong(["%s=%s" % [option, value]]) != "":
				wrong += 1
		var said := Options.wrong(["%s=nonesuch" % option])
		_check("%s: its own values pass, another is named with what there is" % option,
				wrong == 0 and said.begins_with("%s=nonesuch: no such " % option) and "There are: " in said, said)
	_check("every drone of the start screen is one for --drone", Options.values("drones") == Settings.DRONES.keys())
	_check("--track= (no track) passes", Options.wrong(["--track="]) == "")

	for good: String in ["--gates=training", "--gates=championship,virtual", "--tow=tug", "--tow=two,heavy,120", "--tow=watch,x8",
			"--wind=20,270", "--wind=0", "--tow-spot=-40.5,12", "--hud=0", "--hud=3", "--laps=3", "--battery-mah=1500",
			"--minimap-scale=250", "--minimap-scale=0", "--aa=off", "--aa=fsr2", "--aa=fsr2-0.77", "--aa=mfx-1080p", "--aa=8x",
			"--map-server=8123", "--shot=/tmp/x.png", "--quality-set=ssao=true,max_fps=0", "--video=udp://127.0.0.1:5600",
			"--two-players", "--bench", "--label=a=b", "--time-limit=90.5", "--props=flags,smoke"]:
		_check("passes: " + good, Options.wrong([good]) == "", Options.wrong([good]))
	for bad: String in ["--gates=huge", "--gates=training,ghostly", "--tow=push", "--tow=tug,racer", "--tow=tug,tug,high",
			"--wind=strong", "--wind=20,270,3", "--wind=-5", "--tow-spot=12", "--tow-spot=a,b", "--hud=4", "--hud=glass",
			"--laps=0", "--laps=2.5", "--battery-mah=big", "--minimap-scale=300", "--aa=fsr3", "--aa=fsr2-big", "--aa=",
			"--map-server=http", "--kills=", "--time-limit=nan"]:
		var said := Options.wrong([bad])
		_check("complained of: " + bad, said != "" and bad in said and not "\n" in said, said)
	_check("the first thing wrong is the one said", Options.wrong(["--drone=racer", "--time=midnight", "--map=flta"]).begins_with("--time=midnight"))

	# An option there is none of, by the nearest there is.
	for slip: Array in [["--mpa=flat", "--map"], ["--map-=flat", "--map"], ["--dron=racer", "--drone"], ["--tow_spot=1,2", "--tow-spot"],
			["--two-player", "--two-players"], ["--minimap-head", "--minimap-heading-up"], ["--fullscreen", "--full-screen"],
			["--quailty=low", "--quality"], ["--vidoe", "--video"], ["--Map=flat", "--map"]]:
		var said := Options.wrong(["--drone=racer", slip[0]])
		_check("no such option: %s, the nearest is %s" % slip, said == "%s: no option %s. The nearest is %s." % [slip[0],
				String(slip[0]).get_slice("=", 0), slip[1]], said)
	var far := Options.wrong(["--zeppelin=1"])
	_check("an option like none is answered with those there are", far.begins_with("--zeppelin=1: no option --zeppelin. There are: --aa, ")
			and "--map," in far and not "\n" in far, far.left(80))
	# A value after a space, a value that is wanted or not wanted, a word
	# that is no option.
	for put: Array in [[["--map", "flat"], "--map flat: write it --map=flat, with = and no space."],
			[["--video", "off"], "--video off: write it --video=off, with = and no space."],
			[["--map"], "--map: it takes a value, as --map=<value>."],
			[["--map", "--drone=racer"], "--map: it takes a value, as --map=<value>."],
			[["--bench=1"], "--bench=1: --bench takes no value."],
			[["flat"], "'flat' is not an option: the game's begin with two dashes."],
			[["-map=flat"], "'-map=flat' is not an option: the game's begin with two dashes, as --map."],
			[["--bench", "valley"], "'valley' is not an option: the game's begin with two dashes."]]:
		var said := Options.wrong(PackedStringArray(put[0]))
		_check("complained of: " + " ".join(put[0]), said == put[1], said)
	# Every option passes as it is meant to be written.
	var refused := []
	for name: String in Options.NAMES:
		var kind: String = Options.NAMES[name]
		if kind != "=" and Options.wrong_name([name], 0) != "":
			refused.append(name)
		if kind != "" and Options.wrong_name([name + "=x"], 0) != "":
			refused.append(name + "=x")
	_check("every option there is passes by its name", refused.is_empty(), str(refused))
	_check("--fair and --fair=off, --video and --video=off, --map-server and --map-server=8123 all pass",
			Options.wrong(["--fair", "--fair=off", "--video", "--video=off", "--map-server", "--map-server=8123"]) == "")
	# Before the `--` the game's options are nobody's.
	_check("an option of the game's before the -- is complained of", Options.misplaced(["--path", "x", "--map=flat", "--", "--drone=racer"])
			== "--map=flat is before the -- that the game's options come after: write  -- --map=flat", Options.misplaced(["--path", "x", "--map=flat"]))
	_check("Godot's own options before the --, and the game's after it, are not",
			Options.misplaced(["--headless", "--path", "x", "--windowed", "--max-fps", "60", "--quit-after", "3", "--", "--map=flat"]) == "")
	_every_option_is_listed()

	# The game itself.
	var flown := _game(["--map=flat"])
	_check("the game flies a map named alone", flown[0] == 0 and _complaints(flown[1]).is_empty()
			and not "ERROR" in flown[1], "ended with %d" % flown[0])
	for wrong: Array in [["--map=flta", "No map 'flta'"], ["--map=res://flat", "No map 'res://flat'"],
			["--map=flat --drone=rocket", "--drone=rocket: no such airframe"],
			["--map=flat --track=moon", "--track=moon: no such track"], ["--drone=rocket", "--drone=rocket: no such airframe"],
			["--map=flat --two-players --versus=duel", "--versus=duel: no such match"],
			["--bench --map=flta", "No map 'flta'"]]:
		var ended := _game(Array(String(wrong[0]).split(" ")))
		var lines := _complaints(ended[1])
		_check("the game with %s: one line, ended with %d, nothing else wrong" % [wrong[0], Options.EXIT_CODE],
				ended[0] == Options.EXIT_CODE and lines.size() == 1 and String(wrong[1]) in lines[0] and "There are: " in lines[0]
				and not "SCRIPT ERROR" in ended[1] and not "ERROR:" in ended[1], "ended with %d: %s" % [ended[0], lines])
	for wrong: Array in [["--mpa=flat", "--mpa=flat: no option --mpa. The nearest is --map."],
			["--map flat", "--map flat: write it --map=flat, with = and no space."],
			["--map=flat --two-player", "--two-player: no option --two-player. The nearest is --two-players."]]:
		var ended := _game(Array(String(wrong[0]).split(" ")))
		var lines := _complaints(ended[1])
		_check("the game with %s: one line, ended with %d, nothing else wrong" % [wrong[0], Options.EXIT_CODE],
				ended[0] == Options.EXIT_CODE and lines.size() == 1 and lines[0] == "POLOT: " + wrong[1]
				and not "SCRIPT ERROR" in ended[1] and not "ERROR:" in ended[1], "ended with %d: %s" % [ended[0], lines])
	var early := _game_with(["--map=flat"], [])
	_check("the game with --map=flat before the --: one line, ended with %d" % Options.EXIT_CODE, early[0] == Options.EXIT_CODE
			and _complaints(early[1]) == PackedStringArray(["POLOT: --map=flat is before the -- that the game's options come after: write  -- --map=flat"])
			and not "SCRIPT ERROR" in early[1], "ended with %d: %s" % [early[0], _complaints(early[1])])
	var both := _game_with(["--windowed", "--max-fps", "60"], ["--map=flat", "--windowed", "--fair", "--video=off"])
	_check("the game with Godot's options before the -- and its own after flies", both[0] == 0 and _complaints(both[1]).is_empty(),
			"ended with %d: %s" % [both[0], _complaints(both[1])])
	quit(1 if _failed > 0 else 0)
