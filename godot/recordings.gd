extends PopupPanel
## The start screen's Recordings: the flights kept (the flight logs, see
## crates/runtime/src/flight_log.rs), newest first, and for the one chosen
## its facts, its path drawn in three dimensions (drag to turn it, wheel
## for distance), and a line of its time with the laps and the moments the
## pilot marked. Replay shows it again (replay.gd) from the moment chosen
## on that line; Copy keeps it under a name, in `flights/kept`, where the
## automatic tidying (which deletes the oldest logs of `flights` beyond the
## number kept, see `tidy`) never looks; Export writes the CSV and the path
## as a GPX file into the documents folder; Remove deletes it, once asked
## again.
##
## A flight of two craft (a tow, two players: one log of both, see
## pair_log.gd) is one line of the list, with its kind, both craft and how
## it ended. Its two paths are drawn together (the second craft's dashed),
## the line of its time has the first craft's marks and laps above it and
## the second's below, and what happened between them across it; Export
## writes the log, a GPX track of each craft and each craft as a flight log
## of its own; Copy and Remove take the one file it is.
##
## Plain controls throughout: what it looks like is the start screen's
## theme. `menu.gd` makes one and calls `open`.

const Settings := preload("res://settings.gd")
const Replay := preload("res://replay.gd")
const Kit := preload("res://craft_kit.gd")
const PairLog := preload("res://pair_log.gd")

## The recordings listed, as `Replay.facts` has them, and the one chosen
## with its log read.
var _found: Array[Dictionary] = []
var _chosen := {}
var _recording: RefCounted
## Of a flight of two craft: its log read (a `FlightPair`), else null, and
## the second craft's recording (`_recording` is the first's).
var _pair: RefCounted
var _second: RefCounted
## The moment a replay is to begin at, s.
var _at := 0.0

var _list: ItemList
var _facts: Label
var _path: PathView
var _colour: OptionButton
var _legend: Label
var _timeline: Timeline
var _at_said: Label
var _name: LineEdit
var _said: Label
var _actions: HBoxContainer
var _confirm: HBoxContainer
var _confirm_said: Label
var _whole: VBoxContainer


func _init() -> void:
	name = "Recordings"
	var whole := VBoxContainer.new()
	whole.add_theme_constant_override("separation", 8)
	whole.custom_minimum_size = Vector2(1170, 560)
	_whole = whole
	add_child(whole)
	var title := Label.new()
	title.text = "Recordings: every flight from the start screen is kept as a flight log"
	whole.add_child(title)
	var sides := HBoxContainer.new()
	sides.add_theme_constant_override("separation", 12)
	sides.size_flags_vertical = Control.SIZE_EXPAND_FILL
	whole.add_child(sides)

	_list = ItemList.new()
	# (Wide enough for a flight of two craft: its kind, both, how it ended;
	# narrower in a small window, see `_fit`.)
	_list.custom_minimum_size.x = 560
	_list.item_selected.connect(_choose)
	_list.item_activated.connect(func(_i: int) -> void: _replay())
	sides.add_child(_list)

	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 6)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sides.add_child(right)
	_facts = Label.new()
	# (Long lines, and the folder's path when nothing is recorded yet, go
	# on to the next line; a width of its own, as a label that wraps needs.)
	_facts.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_facts.custom_minimum_size.x = 300
	right.add_child(_facts)
	var framed := PanelContainer.new()
	framed.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(framed)
	_path = PathView.new()
	_path.custom_minimum_size = Vector2(560, 240)
	framed.add_child(_path)
	var under := HBoxContainer.new()
	under.add_theme_constant_override("separation", 8)
	right.add_child(under)
	var by := Label.new()
	by.text = "Path coloured by"
	under.add_child(by)
	_colour = OptionButton.new()
	_colour.add_item("speed")
	_colour.add_item("height")
	_colour.item_selected.connect(func(_i: int) -> void: _draw_path())
	under.add_child(_colour)
	_legend = Label.new()
	_legend.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# (On to the next line where it is longer than the room beside the
	# choice: with a width of its own, as a label that wraps needs.)
	_legend.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_legend.custom_minimum_size.x = 160
	under.add_child(_legend)
	_timeline = Timeline.new()
	_timeline.custom_minimum_size.y = 46
	_timeline.tooltip_text = "The flight from start to end. Triangles: moments marked; long ticks: laps begun or ended; short ticks: resets; the ring: where the replay starts. Click to choose that moment. Of two craft: the first one's above the line, the second's below; squares: hits, crosses: kills, bars across: GO, the tow line let go or broken, the end of a match."
	_timeline.picked.connect(_pick)
	right.add_child(_timeline)
	_at_said = Label.new()
	_at_said.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_at_said.custom_minimum_size.x = 300
	right.add_child(_at_said)

	_actions = HBoxContainer.new()
	_actions.add_theme_constant_override("separation", 8)
	right.add_child(_actions)
	for action: Array in [["Replay", _replay], ["Export", _export], ["Remove", _ask_remove], ["Copy as", _copy]]:
		var button := Button.new()
		button.text = action[0]
		button.pressed.connect(action[1])
		_actions.add_child(button)
	_name = LineEdit.new()
	_name.placeholder_text = "a name for the copy"
	_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_actions.add_child(_name)
	# Remove asks here, in the dialog, before anything goes.
	_confirm = HBoxContainer.new()
	_confirm.add_theme_constant_override("separation", 8)
	_confirm.visible = false
	right.add_child(_confirm)
	_confirm_said = Label.new()
	_confirm_said.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# (A width of its own: a label that wraps asks for no end of height
	# until it has one.)
	_confirm_said.custom_minimum_size.x = 400
	_confirm_said.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_confirm.add_child(_confirm_said)
	var yes := Button.new()
	yes.text = "Remove it for good"
	yes.pressed.connect(_remove)
	_confirm.add_child(yes)
	var no := Button.new()
	no.text = "Keep it"
	no.pressed.connect(func() -> void: _asking(false))
	_confirm.add_child(no)
	_said = Label.new()
	_said.custom_minimum_size.x = 560
	_said.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(_said)

	var done := Button.new()
	done.text = "Done"
	done.pressed.connect(hide)
	whole.add_child(done)


## Show the dialog, with the recording at `chosen` picked if it is there
## (else the newest).
func open(chosen := "") -> void:
	_said.text = ""
	_fill(chosen)
	_fit()
	reset_size()
	popup_centered()


## Every flight log in the flights folder and among the kept copies,
## newest first.
static func found() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for dir: String in [Settings.FLIGHTS_DIR, Replay.KEPT_DIR]:
		var folder := ProjectSettings.globalize_path(dir)
		if not DirAccess.dir_exists_absolute(folder):
			continue
		for file in DirAccess.get_files_at(folder):
			if file.get_extension().to_lower() == "csv":
				var facts := Replay.facts(folder.path_join(file))
				if not facts.is_empty():
					out.append(facts)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a["written"] > b["written"] or (a["written"] == b["written"] and a["name"] > b["name"]))
	return out


## One line of the list for a recording.
static func line(facts: Dictionary) -> String:
	var parts := PackedStringArray([facts["when"], Replay.map_name(facts["map"]) if facts["map"] != "" else "map not known",
			facts["craft"] if facts["craft"] != "" else "craft not known", clock(facts["length"])])
	if facts["pair"]:
		# One flight of two craft: what it was, both, and how it ended,
		# before the rest, which the end of a long line loses.
		parts = PackedStringArray([facts["when"], "%s: %s + %s" % [PairLog.SHORT.get(facts["kind"], "two craft"), facts["crafts"][0], facts["crafts"][1]]])
		if facts["result_short"] != "":
			parts.append(facts["result_short"])
		parts.append_array([clock(facts["length"]), Replay.map_name(facts["map"]) if facts["map"] != "" else "map not known"])
	if facts["best_lap"] > 0.0:
		parts.append("best lap " + clock(facts["best_lap"], 2))
	if facts["marks"] > 0:
		parts.append("%d marked" % facts["marks"])
	if facts["kept"]:
		parts.append("kept: " + facts["name"])
	return "   ".join(parts)


func _fill(chosen := "") -> void:
	_found = found()
	_list.clear()
	var pick := 0
	for i in _found.size():
		_list.add_item(line(_found[i]))
		# (The whole of a line too long for the list.)
		_list.set_item_tooltip(i, line(_found[i]))
		if _found[i]["path"] == chosen:
			pick = i
	_asking(false)
	if _found.is_empty():
		_chosen = {}
		_recording = null
		_pair = null
		_second = null
		_facts.text = "No flight has been recorded yet. Fly from the start screen: a flight is written down from its first arming, into\n%s" \
				% ProjectSettings.globalize_path(Settings.FLIGHTS_DIR)
		_path.show_path(null, PackedFloat64Array(), PackedFloat64Array(), 0)
		_timeline.show_flight(0.0, PackedFloat64Array(), PackedFloat64Array(), PackedFloat64Array())
		_legend.text = ""
		_at_said.text = ""
		_actions.visible = false
		return
	_actions.visible = true
	_list.select(pick)
	_list.ensure_current_is_visible()
	_choose(pick)


func _choose(which: int) -> void:
	_chosen = _found[which]
	_asking(false)
	_pair = FlightPair.open(_chosen["path"]) if _chosen["pair"] else null
	_recording = _pair.craft(0) if _pair else FlightRecording.open(_chosen["path"])
	_second = _pair.craft(1) if _pair else null
	var f := _chosen
	var lines := PackedStringArray()
	lines.append("%s   %s" % [f["when"], "a kept copy: \"%s\"" % f["name"] if f["kept"] else f["name"] + ".csv"])
	var map: String = f["map"]
	var where := "map not known" if map == "" else Replay.map_name(map)
	if map != "" and not Replay.map_exists(map):
		where += " (not in this build: cannot be replayed here)"
	var about: Dictionary = f["about"]
	var craft: String = Settings.DRONES.get(f["craft"], f["craft"])
	if String(about.get("tow", "")) != "":
		craft += ", a tow flight (the log has the pilot's craft only)"
	if String(about.get("versus", "")) != "":
		craft += ", player %s of a match" % about.get("player", "1")
	if f["pair"]:
		# Both craft, who had each, and how it ended.
		var tow: bool = f["kind"] in ["tow", "tow2"]
		var each := PackedStringArray()
		for i in 2:
			var flown := String(about.get("flown%d" % (i + 1), "p%d" % (i + 1)))
			var who: String = {"p1": "player 1" if f["kind"] != "tow" else "the pilot", "p2": "player 2", "program": "its program"}.get(flown, flown)
			each.append("%s%s (%s)" % [("the tug, " if i == 0 else "the glider, ") if tow else "", Settings.DRONES.get(f["crafts"][i], f["crafts"][i]), who])
		lines.append("Map: %s      %s%s" % [where, (PairLog.KINDS.get(f["kind"], "two craft") as String).capitalize(),
				": " + f["result"] if f["result"] != "" else ""])
		lines.append("Craft 1: %s\nCraft 2: %s" % [each[0], each[1]])
	else:
		lines.append("Map: %s      Craft: %s" % [where, craft])
	var race := "no lap flown"
	if f["laps"] > 0:
		race = "%d lap%s, best %s" % [f["laps"], "" if f["laps"] == 1 else "s", clock(f["best_lap"], 2)]
	lines.append("Length: %s      Race: %s      Marked moments: %d" % [clock(f["length"]), race, f["marks"]])
	var weather := ""
	if about.has("wind"):
		var wind := String(about["wind"]).split(",")
		weather = "calm" if float(wind[0]) < 0.5 else "wind %d km/h from %03d" % [roundi(float(wind[0])), roundi(float(wind[1])) if wind.size() > 1 else 270]
		weather = "Time of day: %s      %s      Track: %s" % [about.get("time", "default"), weather, about.get("track", "") if about.get("track", "") != "" else "none"]
	else:
		weather = "An old recording: it does not say the time of day, the wind or the track"
	lines.append(weather)
	if _recording.error() != "":
		lines.append("It cannot be read: " + _recording.error())
	_facts.text = "\n".join(lines)
	_name.text = ""
	_at = 0.0
	if _pair:
		_timeline.show_flight(_pair.length(), _recording.marks(), Replay.laps_of(_recording), _recording.resets(),
				{"marks": _second.marks(), "laps": Replay.laps_of(_second), "resets": _second.resets(), "happenings": Replay.happenings_of(_pair)})
	else:
		_timeline.show_flight(_recording.length(), _recording.marks(), Replay.laps_of(_recording), _recording.resets())
	_draw_path()
	_pick(0.0)


func _draw_path() -> void:
	if _recording == null or _recording.error() != "":
		_path.show_path(null, PackedFloat64Array(), PackedFloat64Array(), 0)
		_legend.text = ""
		return
	var span: Vector2 = _path.show_path(_recording, _recording.marks(), Replay.laps_of(_recording), _colour.selected, _second,
			_second.marks() if _second else PackedFloat64Array(), Replay.laps_of(_second) if _second else PackedFloat64Array())
	var what := "%d to %d km/h" % [roundi(span.x * 3.6), roundi(span.y * 3.6)] if _colour.selected == 0 \
			else "%d to %d m" % [roundi(span.x), roundi(span.y)]
	_legend.text = "%sblue to red: %s.  Squares of %s m." % ["Craft 2 dashed.  " if _second else "", what, str(_path.square).trim_suffix(".0")]
	_legend.tooltip_text = "Green dot: the start; red: the end; yellow: moments marked; white: laps begun or ended; the ring: where the replay starts. Drag to turn the path, the wheel for distance."
	_path.show_moment(_at)


## The moment the replay starts at: where the time line was clicked (a
## click near a marked moment or a lap is that moment).
func _pick(at: float) -> void:
	_at = at
	_timeline.at = at
	_timeline.queue_redraw()
	var what := "the start" if at <= 0.0 else clock(at, 2)
	var marks: PackedFloat64Array = _recording.marks() if _recording else PackedFloat64Array()
	for i in marks.size():
		if absf(marks[i] - at) < 0.005:
			what += ", marked moment %d%s" % [i + 1, " of craft 1" if _second else ""]
	if _second:
		marks = _second.marks()
		for i in marks.size():
			if absf(marks[i] - at) < 0.005:
				what += ", marked moment %d of craft 2" % (i + 1)
	_at_said.text = "Replay starts at %s.  Click the line above for another moment." % what
	_path.show_moment(at)


## No larger than the window it opens in: in a small one the list and the
## path are narrower (a line too long for the list is its tooltip), and the
## path lower. As wide as it likes at once; what it is then larger than the
## window by is taken off over the next frames, when it has been laid out
## and the lines that wrap say how high they are.
func _fit() -> void:
	_widths(1170.0)
	_path.custom_minimum_size.y = 240.0
	size = Vector2i.ZERO
	_fit_to_window()


## The contents `wide` px across: the list, and the path with the lines
## under and over it.
func _widths(wide: float) -> void:
	_whole.custom_minimum_size = Vector2(wide, 0.0)
	_list.custom_minimum_size.x = clampf(wide - 610.0, 220.0, 560.0)
	_path.custom_minimum_size.x = clampf(wide - _list.custom_minimum_size.x - 36.0, 280.0, 560.0)
	# (A label that wraps is as high as its narrowest width would make it:
	# each is given the width it has here.)
	for label: Label in [_said, _facts, _at_said]:
		label.custom_minimum_size.x = _path.custom_minimum_size.x
	_legend.custom_minimum_size.x = maxf(100.0, _path.custom_minimum_size.x - 260.0)


func _fit_to_window() -> void:
	for what in ["width", "height"]:
		await get_tree().process_frame
		await get_tree().process_frame
		if not visible:
			return
		var view := Vector2(get_parent().get_viewport().get_visible_rect().size)
		var over := Vector2(get_contents_minimum_size()) - (view - Vector2(16.0, 16.0))
		if what == "width" and over.x > 0.0:
			_widths(maxf(540.0, _whole.custom_minimum_size.x - over.x))
		elif what == "height" and over.y > 0.0:
			_path.custom_minimum_size.y = maxf(90.0, _path.custom_minimum_size.y - over.y)
		size = Vector2i.ZERO
		position = Vector2i(((view - Vector2(size)) * 0.5).max(Vector2.ZERO))


func _replay() -> void:
	if _chosen.is_empty():
		return
	# What is chosen on the start screen is kept first, as when Fly is
	# pressed: the replay sets the map, the craft and the rest to the
	# recording's, and the start screen reads what was kept when it is back.
	if get_parent().has_method("keep_choices"):
		get_parent().keep_choices()
	var why := Replay.begin(_chosen["path"], _at)
	if why != "":
		_said.text = why
		return
	# As a flight is started: only the craft it draws are kept made.
	Kit.keep_only(_chosen["crafts"] if _chosen["pair"] else [Settings.drone])
	get_tree().change_scene_to_file("res://loading.tscn")


## Keep the recording under a name of its own, among the kept copies.
func _copy() -> void:
	if _chosen.is_empty():
		return
	var wanted := _name.text.strip_edges().validate_filename().trim_suffix(".csv")
	if wanted == "":
		_said.text = "Give the copy a name first (beside the button)."
		return
	var folder := ProjectSettings.globalize_path(Replay.KEPT_DIR)
	DirAccess.make_dir_recursive_absolute(folder)
	var to := folder.path_join(wanted + ".csv")
	if FileAccess.file_exists(to):
		_said.text = "There is a kept copy called \"%s\" already." % wanted
		return
	if DirAccess.copy_absolute(_chosen["path"], to) != OK:
		_said.text = "The copy could not be written to " + to
		return
	_fill(to)
	_said.text = "Kept as \"%s\" in %s. Copies there are never deleted by the automatic tidying, and do not count towards the number of logs kept." % [wanted, folder]


## Where exports go: POLOT in the documents folder, or, on a system that
## names none, in the game's own folder.
static func export_dir() -> String:
	var documents := OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	if documents == "":
		return ProjectSettings.globalize_path("user://exports")
	return documents.path_join("POLOT")


## Write the recording out where the pilot finds it: the log itself (CSV)
## and the path as a GPX track.
func _export() -> void:
	if _chosen.is_empty():
		return
	var folder := export_dir()
	if DirAccess.make_dir_recursive_absolute(folder) != OK:
		_said.text = "The folder %s could not be made." % folder
		return
	var stem := folder.path_join(String(_chosen["name"]))
	if DirAccess.copy_absolute(_chosen["path"], stem + ".csv") != OK:
		_said.text = "Nothing could be written to " + folder
		return
	var wrote := "%s.csv" % _chosen["name"]
	if _pair and _pair.error() == "":
		# Of two craft: the log of both, then each craft's path, and each
		# as a flight log of its own for whatever reads those.
		var tracks := 0
		var singles := 0
		for i in 2:
			var of := "%s_craft%d" % [stem, i + 1]
			tracks += int(write_gpx(_pair.craft(i), _chosen, of + ".gpx", "%s, craft %d (%s)" % [_chosen["name"], i + 1, _chosen["crafts"][i]]))
			singles += int(_pair.write_single(i, of + ".csv") == "")
		wrote += " (the log of both craft)"
		if tracks == 2:
			wrote += ", %s_craft1.gpx and _craft2.gpx (each path, as a GPS track where the maps lie on the earth)" % _chosen["name"]
		if singles == 2:
			wrote += ", %s_craft1.csv and _craft2.csv (each craft as a flight log of its own)" % _chosen["name"]
	elif _recording and _recording.error() == "" and write_gpx(_recording, _chosen, stem + ".gpx"):
		wrote += " and %s.gpx (the path, as a GPS track where the maps lie on the earth)" % _chosen["name"]
	_said.text = "Exported to %s: %s" % [folder, wrote]


## The path of `recording` as a GPX track at `to`: a point a second, where
## the maps' origin is on the earth. `called`: the track's name, if not the
## recording's.
static func write_gpx(recording: RefCounted, facts: Dictionary, to: String, called := "") -> bool:
	var file := FileAccess.open(to, FileAccess.WRITE)
	if file == null:
		return false
	var points: PackedFloat64Array = recording.path_on_earth(1.0)
	var times: PackedFloat64Array = recording.path_times(1.0)
	# When it was flown: by its name, else it ended when the file was written.
	var began: float = float(facts["written"]) - recording.length()
	var named: int = Time.get_unix_time_from_datetime_string(String(facts["when"]).replace(" ", "T"))
	if named > 0 and String(facts["when"]).length() == 19:
		began = float(named)
	file.store_line("<?xml version=\"1.0\" encoding=\"UTF-8\"?>")
	file.store_line("<gpx version=\"1.1\" creator=\"POLOT\" xmlns=\"http://www.topografix.com/GPX/1/1\">")
	file.store_line("<trk><name>%s</name><trkseg>" % (called if called != "" else String(facts["name"])).xml_escape())
	for i in times.size():
		file.store_line("<trkpt lat=\"%.7f\" lon=\"%.7f\"><ele>%.2f</ele><time>%sZ</time></trkpt>" % [points[i * 3], points[i * 3 + 1],
				points[i * 3 + 2], Time.get_datetime_string_from_unix_time(int(began + times[i]))])
	file.store_line("</trkseg></trk>")
	file.store_line("</gpx>")
	return true


func _asking(on: bool) -> void:
	_confirm.visible = on
	_actions.visible = not on and not _chosen.is_empty()


func _ask_remove() -> void:
	if _chosen.is_empty():
		return
	var what := "Remove \"%s\" (%s%s)?" % [_chosen["name"], clock(_chosen["length"]), ", both craft: it is one file" if _chosen["pair"] else ""]
	if _chosen["kept"]:
		what += " It is a kept copy."
	elif _chosen["marks"] > 0:
		what += " It has %d marked moment%s, which is why the tidying has kept it." % [_chosen["marks"], "" if _chosen["marks"] == 1 else "s"]
	_confirm_said.text = what + " The file is deleted; this cannot be undone."
	_asking(true)


func _remove() -> void:
	var gone: String = _chosen["name"]
	if DirAccess.remove_absolute(_chosen["path"]) != OK:
		_asking(false)
		_said.text = "\"%s\" could not be deleted." % gone
		return
	_fill()
	_said.text = "\"%s\" is gone." % gone


## "1:05" or, with `places`, "1:05.20".
static func clock(seconds: float, places := 0) -> String:
	if places > 0:
		return "%d:%05.2f" % [int(seconds / 60.0), fmod(seconds, 60.0)]
	return "%d:%02d" % [int(seconds / 60.0), int(fmod(seconds, 60.0))]


## The flight's time as a line: laps as long ticks, marked moments as
## triangles, resets as short ticks, and where the replay starts as a
## ring. A click picks a moment (`picked`): near a mark or a lap, that one.
class Timeline extends Control:
	signal picked(at: float)

	var length := 0.0
	var at := 0.0
	var marks := PackedFloat64Array()
	var laps := PackedFloat64Array()
	var resets := PackedFloat64Array()
	## Of a flight of two craft: the second craft's "marks", "laps" and
	## "resets", and the "happenings" between the two
	## (`Replay.happenings_of`); else empty.
	var second := {}

	func show_flight(long: float, marked: PackedFloat64Array, lapped: PackedFloat64Array, put_back: PackedFloat64Array, other := {}) -> void:
		length = long
		marks = marked
		laps = lapped
		resets = put_back
		second = other
		at = 0.0
		queue_redraw()

	func _x(t: float) -> float:
		return lerpf(10.0, size.x - 10.0, t / maxf(length, 0.001))

	func _draw() -> void:
		if length <= 0.0:
			return
		# (The theme's own text colour: light or dark as the dialog is.)
		var ink := get_theme_color("font_color", "Label")
		var y := size.y * 0.5 + 4.0
		draw_line(Vector2(_x(0.0), y), Vector2(_x(length), y), ink, 3.0)
		if second.is_empty():
			for t in resets:
				draw_line(Vector2(_x(t), y - 5.0), Vector2(_x(t), y + 5.0), Color(ink, 0.6), 2.0)
			for t in laps:
				draw_line(Vector2(_x(t), y - 13.0), Vector2(_x(t), y + 13.0), ink, 2.0)
			for t in marks:
				var x := _x(t)
				draw_colored_polygon(PackedVector2Array([Vector2(x - 7.0, y - 20.0), Vector2(x + 7.0, y - 20.0), Vector2(x, y - 6.0)]), ink)
		else:
			_draw_two(y, ink)
		draw_arc(Vector2(_x(at), y), 8.0, 0.0, TAU, 24, ink, 3.0)
		var font := get_theme_default_font()
		draw_string(font, Vector2(_x(0.0), size.y - 1.0), "0:00", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(ink, 0.7))
		var end := "%d:%02d" % [int(length / 60.0), int(fmod(length, 60.0))]
		draw_string(font, Vector2(_x(length) - 60.0, size.y - 1.0), end, HORIZONTAL_ALIGNMENT_RIGHT, 60, 12, Color(ink, 0.7))

	## Two craft: the first one's resets, laps and marked moments above the
	## line, the second's below it; a hit a small square and a kill a
	## cross on its player's side; what is both's a bar across.
	func _draw_two(y: float, ink: Color) -> void:
		var sides := [[resets, laps, marks], [second.get("resets", PackedFloat64Array()), second.get("laps", PackedFloat64Array()),
				second.get("marks", PackedFloat64Array())]]
		for which in 2:
			var way := -1.0 if which == 0 else 1.0
			for t: float in sides[which][0]:
				draw_line(Vector2(_x(t), y), Vector2(_x(t), y + way * 5.0), Color(ink, 0.6), 2.0)
			for t: float in sides[which][1]:
				draw_line(Vector2(_x(t), y), Vector2(_x(t), y + way * 11.0), ink, 2.0)
			for t: float in sides[which][2]:
				var x := _x(t)
				draw_colored_polygon(PackedVector2Array([Vector2(x - 6.0, y + way * 17.0), Vector2(x + 6.0, y + way * 17.0), Vector2(x, y + way * 5.0)]), ink)
		for happened: Array in second.get("happenings", []):
			var x := _x(happened[0])
			if happened[2] == 0:
				draw_line(Vector2(x, y - 14.0), Vector2(x, y + 14.0), ink, 4.0)
				continue
			var way := -1.0 if happened[2] == 1 else 1.0
			var middle := Vector2(x, y + way * 8.0)
			match happened[1]:
				"kill":
					draw_line(middle - Vector2(4.0, 4.0), middle + Vector2(4.0, 4.0), ink, 2.0)
					draw_line(middle - Vector2(4.0, -4.0), middle + Vector2(4.0, -4.0), ink, 2.0)
				"hit":
					draw_rect(Rect2(middle - Vector2(2.0, 2.0), Vector2(4.0, 4.0)), Color(ink, 0.8))
				_:
					draw_line(Vector2(x, y), Vector2(x, y + way * 14.0), ink, 4.0)

	func _gui_input(event: InputEvent) -> void:
		var pressed: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed
		var dragged: bool = event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT
		if length <= 0.0 or not (pressed or dragged):
			return
		var t := length * clampf((event.position.x - 10.0) / maxf(size.x - 20.0, 1.0), 0.0, 1.0)
		# Near a marked moment or a lap: that moment itself.
		var near := 9.0
		var to := t
		for known: PackedFloat64Array in [laps, marks, second.get("laps", PackedFloat64Array()), second.get("marks", PackedFloat64Array())]:
			for other in known:
				if absf(_x(other) - event.position.x) <= near:
					near = absf(_x(other) - event.position.x)
					to = other
		picked.emit(to)
		accept_event()


## The path flown, drawn in three dimensions in a small view of its own
## (not the map: a floor of squares at the lowest point gives the scale).
## Drag with the left button to turn it, the wheel for distance.
class PathView extends SubViewportContainer:
	## The side of the floor's squares, m.
	var square := 10.0

	var _view: SubViewport
	var _eye: Camera3D
	var _drawn: Node3D
	var _ring: MeshInstance3D
	var _recording: RefCounted
	var _centre := Vector3.ZERO
	var _reach := 10.0
	var _yaw := 0.6
	var _pitch := 0.5
	var _distance := 1.0

	func _init() -> void:
		stretch = true
		_view = SubViewport.new()
		_view.own_world_3d = true
		_view.world_3d = World3D.new()
		_view.transparent_bg = true
		_view.msaa_3d = Viewport.MSAA_4X
		_view.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
		add_child(_view)
		_eye = Camera3D.new()
		_eye.fov = 45.0
		_view.add_child(_eye)
		# (Lit by nothing: every colour is the one given.)
		var env := Environment.new()
		env.background_mode = Environment.BG_CLEAR_COLOR
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color.WHITE
		_eye.environment = env

	static func _plain(colour: Color, from_vertices := false) -> StandardMaterial3D:
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = colour
		material.vertex_color_use_as_albedo = from_vertices
		return material

	func _dot(at: Vector3, radius: float, colour: Color) -> void:
		var ball := SphereMesh.new()
		ball.radius = radius
		ball.height = radius * 2.0
		ball.radial_segments = 12
		ball.rings = 6
		ball.material = _plain(colour)
		var node := MeshInstance3D.new()
		node.mesh = ball
		node.position = at
		_drawn.add_child(node)

	## Blue (least) through green and yellow to red (most).
	static func _shade(f: float) -> Color:
		return Color.from_hsv(lerpf(0.62, 0.0, clampf(f, 0.0, 1.0)), 0.85, 0.95)

	## Draw `recording`'s path (null: nothing), coloured by speed (`by` 0)
	## or height (1), with dots at `marks` and `laps` (s). Of a flight of
	## two craft, `second` is the other one's recording, drawn dashed and
	## in the same colours, with its own marks and laps. Gives back the
	## least and the most of what it is coloured by.
	func show_path(recording: RefCounted, marks: PackedFloat64Array, laps: PackedFloat64Array, by: int, second: RefCounted = null,
			second_marks := PackedFloat64Array(), second_laps := PackedFloat64Array()) -> Vector2:
		if _drawn:
			_drawn.queue_free()
		_drawn = Node3D.new()
		_view.add_child(_drawn)
		_ring = null
		_recording = recording
		if recording == null:
			return Vector2.ZERO
		# Each craft's points, moments and speeds, with its marks and laps.
		var flown := []
		for craft: Array in [[recording, marks, laps], [second, second_marks, second_laps]]:
			if craft[0] != null and not (craft[0].path(Replay.PATH_EVERY) as PackedVector3Array).is_empty():
				flown.append({"of": craft[0], "points": craft[0].path(Replay.PATH_EVERY), "times": craft[0].path_times(Replay.PATH_EVERY),
						"speeds": craft[0].path_speeds(Replay.PATH_EVERY), "marks": craft[1], "laps": craft[2]})
		if flown.is_empty():
			return Vector2.ZERO
		var box := AABB(flown[0]["points"][0], Vector3.ZERO)
		var least := INF
		var most := -INF
		for craft: Dictionary in flown:
			var points: PackedVector3Array = craft["points"]
			var speeds: PackedFloat32Array = craft["speeds"]
			for i in points.size():
				box = box.expand(points[i])
				var value := speeds[i] if by == 0 else points[i].y
				least = minf(least, value)
				most = maxf(most, value)
		_centre = box.get_center()
		_reach = maxf(box.get_longest_axis_size(), 4.0)
		_distance = _reach * 1.5
		var dot := _reach * 0.012
		for which in flown.size():
			var craft: Dictionary = flown[which]
			var points: PackedVector3Array = craft["points"]
			var times: PackedFloat64Array = craft["times"]
			var speeds: PackedFloat32Array = craft["speeds"]
			# The path: a line from point to point, not across a reset; the
			# second craft's dashed (two pieces drawn, two left out).
			var resets: PackedFloat64Array = craft["of"].resets()
			var vertices := PackedVector3Array()
			var colours := PackedColorArray()
			var reset := 0
			for i in range(1, points.size()):
				var across := false
				while reset < resets.size() and resets[reset] <= times[i]:
					across = across or resets[reset] > times[i - 1]
					reset += 1
				if across or (which == 1 and i % 4 >= 2):
					continue
				for j: int in [i - 1, i]:
					vertices.append(points[j])
					colours.append(_shade(((speeds[j] if by == 0 else points[j].y) - least) / maxf(most - least, 0.001)))
			if not vertices.is_empty():
				var arrays := []
				arrays.resize(Mesh.ARRAY_MAX)
				arrays[Mesh.ARRAY_VERTEX] = vertices
				arrays[Mesh.ARRAY_COLOR] = colours
				var mesh := ArrayMesh.new()
				mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
				mesh.surface_set_material(0, _plain(Color.WHITE, true))
				var line := MeshInstance3D.new()
				line.mesh = mesh
				_drawn.add_child(line)
			# Start and end, the laps and the marked moments.
			_dot(points[0], dot * 1.4, Color(0.2, 0.85, 0.3))
			_dot(points[points.size() - 1], dot * 1.4, Color(0.95, 0.2, 0.2))
			for t: float in craft["laps"]:
				_dot(craft["of"].pose_at(t).origin, dot, Color.WHITE)
			for t: float in craft["marks"]:
				_dot(craft["of"].pose_at(t).origin, dot * 1.2, Color(1.0, 0.9, 0.2))
		# The floor: squares of a round size at the lowest point flown.
		square = pow(10.0, floorf(log(_reach / 3.0) / log(10.0)))
		var floor_y := box.position.y
		var from := Vector2(floorf((box.position.x - square) / square), floorf((box.position.z - square) / square)) * square
		var to := Vector2(ceilf((box.end.x + square) / square), ceilf((box.end.z + square) / square)) * square
		var grid := PackedVector3Array()
		var x := from.x
		while x <= to.x + 0.001:
			grid.append_array([Vector3(x, floor_y, from.y), Vector3(x, floor_y, to.y)])
			x += square
		var z := from.y
		while z <= to.y + 0.001:
			grid.append_array([Vector3(from.x, floor_y, z), Vector3(to.x, floor_y, z)])
			z += square
		var floor_arrays := []
		floor_arrays.resize(Mesh.ARRAY_MAX)
		floor_arrays[Mesh.ARRAY_VERTEX] = grid
		var floor_mesh := ArrayMesh.new()
		floor_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, floor_arrays)
		floor_mesh.surface_set_material(0, _plain(Color(0.5, 0.5, 0.5, 0.6)))
		(floor_mesh.surface_get_material(0) as StandardMaterial3D).transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		var floor_node := MeshInstance3D.new()
		floor_node.mesh = floor_mesh
		_drawn.add_child(floor_node)
		# Where the replay starts: a ring round the point (of two craft,
		# round the first one's).
		var ring := TorusMesh.new()
		ring.inner_radius = dot * 1.9
		ring.outer_radius = dot * 2.6
		ring.material = _plain(Color(1.0, 0.45, 0.9))
		_ring = MeshInstance3D.new()
		_ring.mesh = ring
		_drawn.add_child(_ring)
		_aim()
		return Vector2(least, most)

	## Put the ring where the craft is at the moment `at`.
	func show_moment(at: float) -> void:
		if _ring and _recording:
			_ring.position = _recording.pose_at(at).origin

	func _aim() -> void:
		var back := Basis(Vector3.UP, _yaw) * Basis(Vector3.RIGHT, -_pitch) * Vector3(0.0, 0.0, _distance)
		_eye.position = _centre + back
		_eye.near = maxf(_distance * 0.01, 0.05)
		_eye.far = _distance * 6.0 + _reach * 4.0
		_eye.look_at(_centre, Vector3.UP)
		if _ring:
			# (Facing the eye, so that it is a ring from wherever.)
			_ring.basis = Basis.looking_at(-back.normalized(), Vector3.UP) * Basis(Vector3.RIGHT, PI * 0.5)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_yaw -= event.relative.x * 0.01
			_pitch = clampf(_pitch + event.relative.y * 0.01, -0.2, 1.5)
			_aim()
			accept_event()
		elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_distance = clampf(_distance * (1.0 / 1.15 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.15), _reach * 0.1, _reach * 8.0)
			_aim()
			accept_event()
