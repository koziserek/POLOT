extends Control
## The start screen: pick the map, the time of day, the wind, the drone and
## the flight controller, then fly. The choices are remembered
## (`settings.gd`). Enter or the button starts, Esc quits.
##
## With a `--map=` on the command line this screen is skipped. A `--fc=`
## alone only sets which flight controller is offered ready chosen.

const Settings := preload("res://settings.gd")
const Daylight := preload("res://maps/daylight.gd")
const FabMap := preload("res://maps/fab_map.gd")
const Tracks := preload("res://maps/tracks.gd")
const School := preload("res://maps/school.gd")
## Maps built with a course of their own, and what it is.
const CLASSIC := {
	"valley": "The valley's own course: 14 gates round the lake, with a dive tower.",
	"citadel": "The citadel's own lap: 12 gates through its streets and tunnels and round the tower.",
	"citadel_fancy": "The citadel's own lap: 12 gates through its streets and tunnels and round the tower.",
	"citadel_simple": "The citadel's own lap: 12 gates through its streets and tunnels and round the tower.",
	"flat": "A slalom of eight gates and a ring of towers. No lap timing.",
}
## Scenes in the maps folder that are not offered: they are another map
## with a track chosen.
const HIDDEN := ["citadel_race"]
const MAPS_DIR := "res://maps/"
## Maps that need something fetched first, and the file that shows it is
## there: they are offered only once it is.
const NEEDS := {"bistro": "res://bistro/MainScene.tscn"}
## What to say about the maps that come with the sim.
const ABOUT := {
	"valley": "A lake valley with a 14-gate course: forest edge, gates on the water, a dive tower.",
	"citadel": "A seven-tier white city on a mountain spur, a kilometre across. Eight places to start from.",
	"citadel_fancy": "The citadel under a photographed sky, with photographed stone, plaster, tiles and rock.",
	"citadel_simple": "The citadel for a weaker graphics card: plain houses and trees, a tenth of the triangles.",
	"flat": "Level ground, a slalom and a few towers. For tuning.",
	"bistro": "A street corner in Paris: the Amazon Lumberyard Bistro (CC BY 4.0), tall houses, awnings, cafe tables and strings of lights to fly between. The lamps burn at dusk.",
	"islands": "An island in the open sea with a swell that really breaks: surf in the bay, a reef, sea stacks, a sandbar awash. More wind raises the swell. Needs a strong graphics card.",
}
const COMPASS := ["north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west"]

var _maps: Array[String] = []
## The tracks offered for the chosen map, as `Settings.track` wants them.
var _tracks: Array[String] = []
var _track_list: ItemList
var _track_about: Label
var _gate_size: OptionButton
var _gate_style: OptionButton
var _list: ItemList
var _picture: TextureRect
var _about: Label
var _time: OptionButton
var _wind: HSlider
var _wind_label: Label
var _from: OptionButton
var _drone: OptionButton
var _controller: OptionButton
## Why some choices are shut, on a lesson of the flying school.
var _fixed_note: Label
## What the pilot had chosen for each choice a lesson has shut (by name: the
## place in its list, or the wind's speed), put back when a map leaves it open
## and saved as theirs whatever the lesson flies with.
var _own := {}
## The track last chosen on a map that has a choice of them.
var _wanted_track := ""


func _ready() -> void:
	if "--borderless" in OS.get_cmdline_user_args():
		Settings.borderless(get_window())
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--map="):
			Settings.from_menu = false
			get_tree().change_scene_to_file.call_deferred("res://main.tscn")
			return
	Settings.load_saved()
	Settings.from_menu = false
	# A flight controller named on the command line is offered ready chosen.
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--fc=") and Settings.CONTROLLERS.has(arg.trim_prefix("--fc=")):
			Settings.controller = arg.trim_prefix("--fc=")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var back := ColorRect.new()
	back.color = Color(0.055, 0.06, 0.075)
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 36)
	add_child(margin)
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 18)
	margin.add_child(page)

	var title := Label.new()
	title.text = "POLOT"
	title.add_theme_font_size_override("font_size", 40)
	page.add_child(title)
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 28)
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(columns)

	# Left: the maps.
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 300
	left.add_theme_constant_override("separation", 8)
	columns.add_child(left)
	left.add_child(_heading("Map"))
	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.add_theme_font_size_override("font_size", 20)
	_list.item_selected.connect(func(_i: int) -> void: _show_map())
	_list.item_activated.connect(func(_i: int) -> void: _start())
	left.add_child(_list)
	left.add_child(_heading("Track"))
	_track_list = ItemList.new()
	_track_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_track_list.add_theme_font_size_override("font_size", 17)
	_track_list.item_selected.connect(func(_i: int) -> void: _show_track())
	_track_list.item_activated.connect(func(_i: int) -> void: _start())
	left.add_child(_track_list)

	# Middle: what the chosen map looks like.
	var middle := VBoxContainer.new()
	middle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	middle.add_theme_constant_override("separation", 10)
	columns.add_child(middle)
	_picture = TextureRect.new()
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_picture.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_picture.clip_contents = true
	middle.add_child(_picture)
	_about = Label.new()
	_about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_about.custom_minimum_size.y = 56
	_about.add_theme_font_size_override("font_size", 18)
	middle.add_child(_about)
	_track_about = Label.new()
	_track_about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_track_about.custom_minimum_size.y = 56
	_track_about.add_theme_font_size_override("font_size", 17)
	_track_about.modulate = Color(1.0, 0.92, 0.6)
	middle.add_child(_track_about)

	# Right: the conditions.
	var right := VBoxContainer.new()
	right.custom_minimum_size.x = 340
	right.add_theme_constant_override("separation", 8)
	columns.add_child(right)
	right.add_child(_heading("Gates (for the tracks laid out by rule)"))
	_gate_size = OptionButton.new()
	for id in Tracks.GATE_SIZES:
		_gate_size.add_item(Tracks.GATE_SIZES[id][0])
	_gate_size.select(maxi(Tracks.GATE_SIZES.keys().find(Settings.gate_size), 0))
	right.add_child(_gate_size)
	_gate_style = OptionButton.new()
	for id in Tracks.GATE_STYLES:
		_gate_style.add_item(Tracks.GATE_STYLES[id])
	_gate_style.select(maxi(Tracks.GATE_STYLES.keys().find(Settings.gate_style), 0))
	right.add_child(_gate_style)

	right.add_child(_heading("Time of day"))
	_time = OptionButton.new()
	for time in Daylight.TIMES:
		_time.add_item(Daylight.NAMES[time])
	_time.select(maxi(Daylight.TIMES.find(Settings.time), 0))
	right.add_child(_time)

	right.add_child(_heading("Wind"))
	_wind_label = Label.new()
	right.add_child(_wind_label)
	_wind = HSlider.new()
	_wind.max_value = 60.0
	_wind.step = 1.0
	_wind.value = Settings.wind_kmh
	_wind.value_changed.connect(func(_v: float) -> void: _show_wind())
	right.add_child(_wind)
	_from = OptionButton.new()
	for point in COMPASS:
		_from.add_item("from the " + point)
	_from.select(posmod(roundi(Settings.wind_from / 45.0), 8))
	right.add_child(_from)
	_show_wind()

	right.add_child(_heading("Drone"))
	_drone = OptionButton.new()
	for id in Settings.DRONES:
		_drone.add_item(Settings.DRONES[id])
	_drone.select(maxi(Settings.DRONES.keys().find(Settings.drone), 0))
	# A drone picked by hand is the pilot's choice from then on.
	_drone.item_selected.connect(func(_i: int) -> void: _own.erase("drone"))
	right.add_child(_drone)

	right.add_child(_heading("Flight controller"))
	_controller = OptionButton.new()
	for id in Settings.CONTROLLERS:
		_controller.add_item(Settings.CONTROLLER_NAMES[id])
	_controller.select(maxi(Settings.CONTROLLERS.find(Settings.controller), 0))
	right.add_child(_controller)

	_fixed_note = Label.new()
	_fixed_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_fixed_note.add_theme_font_size_override("font_size", 14)
	_fixed_note.modulate = Color(1.0, 0.92, 0.6)
	right.add_child(_fixed_note)

	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(gap)
	var fly := Button.new()
	fly.text = "Fly  (Enter)"
	fly.custom_minimum_size.y = 56
	fly.add_theme_font_size_override("font_size", 24)
	fly.pressed.connect(_start)
	right.add_child(fly)
	var hint := Label.new()
	hint.text = "Esc quits. In flight, Esc comes back here."
	hint.modulate = Color(1, 1, 1, 0.55)
	right.add_child(hint)

	_wanted_track = Settings.track
	_find_maps()
	_list.grab_focus()


func _heading(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.modulate = Color(0.62, 0.78, 1.0)
	label.add_theme_font_size_override("font_size", 15)
	return label


## Every scene in the maps folder is a map.
func _find_maps() -> void:
	var names: Array[String] = []
	for file in DirAccess.get_files_at(MAPS_DIR):
		# Exported builds list scenes as "name.tscn.remap".
		var scene := file.trim_suffix(".remap")
		if scene.ends_with(".tscn") and not names.has(scene) and not HIDDEN.has(scene.get_basename()):
			var needs: String = NEEDS.get(scene.get_basename(), "")
			if needs == "" or ResourceLoader.exists(needs):
				names.append(scene)
	names.sort()
	var chosen := 0
	for scene in names:
		var path := MAPS_DIR + scene
		_maps.append(path)
		_list.add_item(scene.get_basename().capitalize())
		if path == Settings.map:
			chosen = _maps.size() - 1
	# And the demo level of each scenery pack converted from Fab.
	for found: Array in FabMap.levels():
		_maps.append(found[1])
		_list.add_item("Pack: " + found[0])
		if found[1] == Settings.map:
			chosen = _maps.size() - 1
	if not _maps.is_empty():
		_list.select(chosen)
		_show_map()


func _show_map() -> void:
	var picked := _list.get_selected_items()
	if picked.is_empty():
		return
	var id := _maps[picked[0]].get_file().get_basename()
	_about.text = ABOUT.get(id, "")
	var school := School.find(id)
	if school >= 0:
		_about.text = "Flying school, lesson %d of %d. %s" % [school + 1, School.LESSONS.size(), School.LESSONS[school]["about"]]
	if _maps[picked[0]].begins_with(FabMap.PACKS_DIR):
		id = _maps[picked[0]].get_base_dir().get_file()
		_about.text = "A scenery pack converted from Fab. The first start takes a minute or so while its colliders are worked out; after that it loads in some ten seconds."
	var picture := MAPS_DIR + "thumbs/" + id + ".jpg"
	_picture.texture = load(picture) if ResourceLoader.exists(picture) else null
	if _maps[picked[0]].begins_with(FabMap.PACKS_DIR):
		# A pack's picture lives in the pack's own folder, which like the
		# pack is not part of the repository. Read as a plain file: it need
		# not have been imported.
		var file := ProjectSettings.globalize_path(_maps[picked[0]].get_base_dir().path_join(FabMap.THUMB))
		var image := Image.load_from_file(file) if FileAccess.file_exists(file) else null
		_picture.texture = ImageTexture.create_from_image(image) if image else null

	# The tracks this map can be flown with; keep the one chosen if it has it.
	# A lesson of the school is flown as it is laid out, and nothing else.
	_tracks.clear()
	_track_list.clear()
	if school >= 0:
		_tracks.append("classic")
		_track_list.add_item("The lesson")
	else:
		_tracks.append("")
		_track_list.add_item("No track: free flight")
		if CLASSIC.has(id):
			_tracks.append("classic")
			_track_list.add_item("Classic course")
		for variant: Dictionary in Tracks.VARIANTS:
			_tracks.append(variant["id"])
			_track_list.add_item("%s  (%s, %d gates)" % [variant["name"], String(variant["level"]).to_lower(), variant["gates"]])
	_track_list.select(maxi(_tracks.find(_wanted_track), 0))
	_fix_for(school)
	_show_track()


## Shut the choices that lesson `school` (from 0; -1: not a lesson) cannot be
## flown with, each showing what the lesson uses.
##   - Lessons 1 to 6 are scripted, with steps judged for the 5" racer in
##     still air.
##   - Lessons 1 to 5 level the drone, which only the built-in flight
##     controller does.
##   - The courses, 7 to 12, are laid out for multirotors: no plane.
func _fix_for(school: int) -> void:
	var scripted := school >= 0 and school < 6
	var plane := Settings.DRONES.keys().find("plane")
	_fix(_drone, "drone", Settings.DRONES.keys().find("racer") if scripted else -1)
	_fix(_controller, "controller", Settings.CONTROLLERS.find("builtin") if school >= 0 and school < 5 else -1)
	_drone.set_item_disabled(plane, school >= 0)
	if school >= 0 and not scripted and _drone.selected == plane:
		_own["drone"] = plane
		_drone.select(Settings.DRONES.keys().find("racer"))
	if scripted and not _own.has("wind"):
		_own["wind"] = _wind.value
		_wind.value = 0.0
	elif not scripted and _own.has("wind"):
		_wind.value = _own["wind"]
		_own.erase("wind")
	_wind.editable = not scripted
	_show_wind()
	if school < 0:
		_fixed_note.text = ""
	elif school < 5:
		_fixed_note.text = "This lesson is flown in still air with the 5\" racer and the built-in flight controller, which levels the drone for you."
	elif scripted:
		_fixed_note.text = "This lesson is flown in still air with the 5\" racer."
	else:
		_fixed_note.text = "The school's courses are laid out for multirotors."


## Shut `button` on its item `forced`, or with -1 open it again on what the
## pilot had chosen.
func _fix(button: OptionButton, key: String, forced: int) -> void:
	if forced >= 0:
		if not _own.has(key):
			_own[key] = button.selected
		button.select(forced)
	elif _own.has(key):
		button.select(_own[key])
		_own.erase(key)
	button.disabled = forced >= 0


func _show_track() -> void:
	var picked := _track_list.get_selected_items()
	var track: String = _tracks[picked[0]] if not picked.is_empty() else ""
	var map_picked := _list.get_selected_items()
	var id := _maps[map_picked[0]].get_file().get_basename() if not map_picked.is_empty() else ""
	var variant := Tracks.find(track)
	if School.find(id) < 0:
		_wanted_track = track
	if track == "":
		_track_about.text = "No gates: just the map."
	elif track == "classic" and School.find(id) >= 0:
		_track_about.text = "The lesson as it is meant to be flown. From: %s" % School.LESSONS[School.find(id)]["from"]
	elif track == "classic":
		_track_about.text = CLASSIC.get(id, "")
	elif variant >= 0:
		_track_about.text = "%s. %s  It is fitted to this map when the flight starts; the gates are as chosen on the right." % [Tracks.VARIANTS[variant]["level"], Tracks.VARIANTS[variant]["about"]]
	var ruled := variant >= 0
	_gate_size.disabled = not ruled
	_gate_style.disabled = not ruled


func _show_wind() -> void:
	_wind_label.text = "calm" if _wind.value < 0.5 else "%d km/h  (%.1f m/s)" % [roundi(_wind.value), _wind.value / 3.6]
	_from.disabled = _wind.value < 0.5 or not _wind.editable


func _start() -> void:
	var picked := _list.get_selected_items()
	if picked.is_empty():
		return
	Settings.map = _maps[picked[0]]
	Settings.time = Daylight.TIMES[_time.selected]
	Settings.wind_from = _from.selected * 45.0
	Settings.gate_size = Tracks.GATE_SIZES.keys()[_gate_size.selected]
	Settings.gate_style = Tracks.GATE_STYLES.keys()[_gate_style.selected]
	# What is remembered is the pilot's own choice, also where a lesson has
	# shut it; the flight then takes what is on the screen.
	Settings.wind_kmh = _own.get("wind", _wind.value)
	Settings.drone = Settings.DRONES.keys()[_own.get("drone", _drone.selected)]
	Settings.controller = Settings.CONTROLLERS[_own.get("controller", _controller.selected)]
	Settings.track = _wanted_track
	Settings.save()
	Settings.wind_kmh = _wind.value
	Settings.drone = Settings.DRONES.keys()[_drone.selected]
	Settings.controller = Settings.CONTROLLERS[_controller.selected]
	var track_picked := _track_list.get_selected_items()
	Settings.track = _tracks[track_picked[0]] if not track_picked.is_empty() else ""
	Settings.from_menu = true
	get_tree().change_scene_to_file("res://main.tscn")


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			get_tree().quit()
		elif event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER:
			_start()
