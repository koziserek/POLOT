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
const Picture := preload("res://picture.gd")
const Quality := preload("res://quality.gd")
## Maps built with a course of their own, and what it is.
const CLASSIC := {
	"valley": "The valley's own course: 14 gates round the lake, with a dive tower.",
	"citadel": "The citadel's own lap: 12 gates through its streets and tunnels and round the tower.",
	"citadel_fancy": "The citadel's own lap: 12 gates through its streets and tunnels and round the tower.",
	"citadel_simple": "The citadel's own lap: 12 gates through its streets and tunnels and round the tower.",
	"citadel_v2": "The citadel's own lap: 12 gates through its streets and tunnels and round the tower.",
	"citadel_v2_night": "The citadel's own lap, by night: 12 gates through its lit streets and tunnels and round the tower.",
	"flat": "A slalom of eight gates and a ring of towers. No lap timing.",
	"bistro": "A course for the tiny whoop: 15 gates of 0.8 m, up the street past the terrace, twice through the archway, round the lamp posts and back. 170 m. Choose the tiny whoop as the drone.",
	"islands": "The island's own lap: 12 gates up the beach, round the sea stack, back over the bay on floats, over the pier and down a dive tower. 940 m.",
}
## Scenes in the maps folder that are not offered: they are another map
## with a track chosen.
const HIDDEN := ["citadel_race"]
const MAPS_DIR := "res://maps/"
## Maps that need something fetched first, and the file that shows it is
## there: they are offered only once it is.
const NEEDS := {"bistro": "res://bistro/MainScene.tscn", "citadel_v2": "res://maps/citadel_v2/fab/present.tres",
		"citadel_v2_night": "res://maps/citadel_v2/fab/present.tres"}
## What to say about the maps that come with the sim.
const ABOUT := {
	"valley": "A lake valley with a 14-gate course: forest edge, gates on the water, a dive tower.",
	"citadel": "A seven-tier white city on a mountain spur, a kilometre across. Eight places to start from.",
	"citadel_fancy": "The citadel under a photographed sky, with photographed stone, plaster, tiles and rock.",
	"citadel_simple": "The citadel for a weaker graphics card: plain houses and trees, a tenth of the triangles.",
	"citadel_v2": "The citadel as a fixed scene, to be changed by hand in the Godot editor: the whole city built once and saved, with its tracks laid out and stored in it. Needs its copies of the bought kits.",
	"citadel_v2_night": "Citadel v2 by night under a full moon: lanterns and lit windows, stars, mist in the valleys. Needs its copies of the bought kits.",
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
## Over the start screen while a dialog is open.
var _dim: ColorRect
var _about: Label
var _time: OptionButton
var _wind: HSlider
var _wind_label: Label
var _from: OptionButton
var _drone: OptionButton
## A tow flight: who the pilot is, what tows, and how high (Settings.tow).
var _tow: OptionButton
var _tow_tug: OptionButton
var _tow_height: SpinBox
var _controller: OptionButton
var _gps: OptionButton
var _battery: OptionButton
var _radio_layout: OptionButton
## The drop-downs set two to a row, for their tooltips.
var _choices: Array[OptionButton] = []
var _battery_mah: SpinBox
var _battery_mah_label: Label
var _tilt: HSlider
var _tilt_label: Label
var _curves_button: Button
## Two pilots side by side (split.gd); not in the flying school.
var _two_button: Button
## A drone that never flies: it reads the stick devices for the dialog in
## which one is chosen and mapped.
var _pad: Object
var _pad_dialog: PopupPanel
var _pad_device: OptionButton
var _pad_reading: Label
var _pad_custom: CheckBox
var _pad_axis: Array[SpinBox] = []
var _pad_turned: Array[CheckBox] = []
var _pad_bar: Array[ProgressBar] = []
var _pad_arm_kind: OptionButton
var _pad_arm_index: SpinBox
var _pad_reset: SpinBox
var _pad_hold_kind: OptionButton
var _pad_hold_index: SpinBox
var _pad_held: Label
var _pad_deadzone: SpinBox
var _pad_raw: Label
var _pad_armed: Label
var _pad_hint: Label
## What "Find" is waiting for: "" nothing, "axis0".."axis3", "arm", "reset",
## "hold";
## since when, and what the device said then.
var _finding := ""
var _finding_since := 0
var _finding_axes := PackedFloat32Array()
var _finding_buttons := 0
var _setups_dialog: PopupPanel
var _setups_list: ItemList
var _setups_name: LineEdit
var _setups_said: Label
var _curves: PopupPanel
var _curve_boxes: Array[SpinBox] = []
var _curve_graph: Control
## Whether the map chosen is one of the school's first lessons, which are
## flown with the camera and the stick curves as they come.
var _early_lesson := false
## Why some choices are shut, on a lesson of the flying school.
var _fixed_note: Label
## What the pilot had chosen for each choice a lesson has shut (by name: the
## place in its list, or the wind's speed), put back when a map leaves it open
## and saved as theirs whatever the lesson flies with.
var _own := {}
## The track last chosen on a map that has a choice of them.
var _wanted_track := ""


func _ready() -> void:
	# (A flight left through its help screen had the radio's messages hidden.)
	Radio.set_hidden(false)
	Radio.n_is_taken = false
	# `--bench`: the frame-rate benchmark in place of the game (bench_app.gd).
	if "--bench" in OS.get_cmdline_user_args():
		get_tree().root.add_child.call_deferred(preload("res://bench_app.gd").new())
		queue_free()
		return
	if "--borderless" in OS.get_cmdline_user_args():
		Settings.borderless(get_window())
	elif Quality.full_screen():
		Quality.fill(get_window(), true)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--map="):
			Settings.from_menu = false
			get_tree().change_scene_to_file.call_deferred("res://split.tscn" if "--two-players" in OS.get_cmdline_user_args() else "res://main.tscn")
			return
	Settings.load_saved()
	Settings.from_menu = false
	Settings.two_players = false
	# A flight controller named on the command line is offered ready chosen.
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--fc=") and Settings.CONTROLLERS.has(arg.trim_prefix("--fc=")):
			Settings.controller = arg.trim_prefix("--fc=")
		if arg.begins_with("--gps=") and Settings.GPS_KINDS.has(arg.trim_prefix("--gps=")):
			Settings.gps = arg.trim_prefix("--gps=")
	_apply_scale()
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

	var top := HBoxContainer.new()
	page.add_child(top)
	var title := Label.new()
	title.text = "POLOT"
	title.add_theme_font_size_override("font_size", 40)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	var sizes := Label.new()
	sizes.text = "( and ) make all this smaller and larger"
	sizes.add_theme_font_size_override("font_size", 14)
	sizes.modulate = Color(1, 1, 1, 0.5)
	sizes.size_flags_vertical = Control.SIZE_SHRINK_END
	top.add_child(sizes)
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
	# The choices scroll if the window is too low for them; the button to
	# fly stays in sight under them.
	var side := VBoxContainer.new()
	side.custom_minimum_size.x = 600
	side.add_theme_constant_override("separation", 8)
	columns.add_child(side)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	side.add_child(scroll)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 8)
	scroll.add_child(right)
	var when := _pair(right, "Time of day", "Drone")
	_time = _choice(when[0])
	for time in Daylight.TIMES:
		_time.add_item(Daylight.NAMES[time])
	_time.select(maxi(Daylight.TIMES.find(Settings.time), 0))
	_drone = _choice(when[1])
	for id in Settings.DRONES:
		_drone.add_item(Settings.DRONES[id])
	_drone.select(maxi(Settings.DRONES.keys().find(Settings.drone), 0))
	# A drone picked by hand is the pilot's choice from then on.
	_drone.item_selected.connect(func(_i: int) -> void: _own.erase("drone"))

	var air := _pair(right, "Wind", "Camera tilt (J, K in flight)")
	_wind_label = Label.new()
	air[0].add_child(_wind_label)
	_wind = HSlider.new()
	_wind.max_value = 60.0
	_wind.step = 1.0
	_wind.value = Settings.wind_kmh
	_wind.value_changed.connect(func(_v: float) -> void: _show_wind())
	air[0].add_child(_wind)
	_from = _choice(air[0])
	for point in COMPASS:
		_from.add_item("from the " + point)
	_from.select(posmod(roundi(Settings.wind_from / 45.0), 8))
	_show_wind()
	_tilt_label = Label.new()
	air[1].add_child(_tilt_label)
	_tilt = HSlider.new()
	# One notch under 0 stands for "as the airframe has it".
	_tilt.min_value = -5.0
	_tilt.max_value = 80.0
	_tilt.step = 5.0
	_tilt.value = Settings.camera_tilt if Settings.camera_tilt >= 0.0 else -5.0
	_tilt.value_changed.connect(func(_v: float) -> void: _show_tilt())
	air[1].add_child(_tilt)
	_show_tilt()

	# A tug and a glider on a line in place of the drone chosen: who the
	# pilot is; what tows, and the height it lets the glider go at.
	var towing := _pair(right, "Tow flight (Tab changes craft)", "Tow: tug, release height")
	_tow = _choice(towing[0])
	_tow.tooltip_text = "A glider towed up by a towplane or a multirotor, one pilot, the built-in flight controller, no race course. Tab goes over to the other craft, F5 releases the line."
	for id in Settings.TOW_ROLES:
		_tow.add_item(Settings.TOW_ROLES[id])
	_tow.select(maxi(Settings.TOW_ROLES.keys().find(Settings.tow), 0))
	_tow_tug = _choice(towing[1])
	for id in Settings.TOW_TUGS:
		_tow_tug.add_item(Settings.DRONES[id])
	_tow_tug.select(maxi(Settings.TOW_TUGS.find(Settings.tow_tug), 0))
	_tow_height = SpinBox.new()
	_tow_height.min_value = 30.0
	_tow_height.max_value = 600.0
	_tow_height.step = 10.0
	_tow_height.suffix = "m"
	_tow_height.value = Settings.tow_height
	towing[1].add_child(_tow_height)
	var show_tow := func(_i := 0) -> void:
		_tow_tug.disabled = _tow.selected == 0
		_tow_height.editable = _tow.selected != 0
	_tow.item_selected.connect(show_tow)
	show_tow.call()

	_fixed_note = Label.new()
	_fixed_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_fixed_note.add_theme_font_size_override("font_size", 14)
	_fixed_note.modulate = Color(1.0, 0.92, 0.6)
	right.add_child(_fixed_note)

	# Two columns from here: each pair of choices side by side.
	var gates := _pair(right, "Gates: size", "Gates: type")
	_gate_size = _choice(gates[0])
	for id in Tracks.GATE_SIZES:
		_gate_size.add_item(Tracks.GATE_SIZES[id][0])
	_gate_size.select(maxi(Tracks.GATE_SIZES.keys().find(Settings.gate_size), 0))
	_gate_style = _choice(gates[1])
	for id in Tracks.GATE_STYLES:
		_gate_style.add_item(Tracks.GATE_STYLES[id])
	_gate_style.select(maxi(Tracks.GATE_STYLES.keys().find(Settings.gate_style), 0))

	var control := _pair(right, "Radio switches", "Flight controller")
	_radio_layout = _choice(control[0])
	for id in Settings.RADIO_LAYOUTS:
		_radio_layout.add_item(Settings.RADIO_LAYOUTS[id])
	_radio_layout.select(maxi(Settings.RADIO_LAYOUTS.keys().find(Settings.radio_layout), 0))
	_radio_layout.item_selected.connect(func(i: int) -> void: Settings.radio_layout = Settings.RADIO_LAYOUTS.keys()[i])
	_controller = _choice(control[1])
	for id in Settings.CONTROLLERS:
		_controller.add_item(Settings.CONTROLLER_NAMES[id])
	if not Settings.controller_available(Settings.controller):
		Settings.controller = "builtin"
	_controller.select(maxi(Settings.CONTROLLERS.find(Settings.controller), 0))
	_controller.item_selected.connect(func(_i: int) -> void: _show_curves_button())
	_drone.item_selected.connect(func(_i: int) -> void: _suit_controllers())

	var realism := _pair(right, "Realism: GPS", "Realism: battery")
	_gps = _choice(realism[0])
	var gps_heading := realism[0].get_child(0) as Label
	gps_heading.mouse_filter = Control.MOUSE_FILTER_PASS
	gps_heading.tooltip_text = "For PX4, ArduPilot and Betaflight; the built-in controller flies without GPS"
	for id in Settings.GPS_KINDS:
		_gps.add_item(Settings.GPS_KINDS[id])
	_gps.select(maxi(Settings.GPS_KINDS.keys().find(Settings.gps), 0))
	_battery = _choice(realism[1])
	for id in Settings.BATTERY_MODES:
		_battery.add_item(Settings.BATTERY_MODES[id])
	_battery.select(maxi(Settings.BATTERY_MODES.keys().find(Settings.battery), 0))
	# The pack, for the drone chosen: its own unless given (0).
	_battery_mah_label = Label.new()
	_battery_mah_label.add_theme_font_size_override("font_size", 14)
	_battery_mah_label.clip_text = true
	realism[1].add_child(_battery_mah_label)
	_battery_mah = SpinBox.new()
	_battery_mah.max_value = 100000.0
	_battery_mah.step = 50.0
	_battery_mah.suffix = "mAh"
	_battery_mah.value_changed.connect(func(_v: float) -> void: _show_battery_mah())
	realism[1].add_child(_battery_mah)
	_drone.item_selected.connect(func(_i: int) -> void: _load_battery_mah())
	_load_battery_mah()

	# How edges are smoothed and at what resolution the world is drawn
	# (picture.gd); the on-board camera's picture to a ground station
	# (video_feed.gd) and how far the link reaches.
	var out := _pair(right, "Picture: quality, smoothing", "Video to QGroundControl")
	# How much the picture costs (quality.gd).
	var quality := _choice(out[0])
	var levels: Array = Quality.CHOICES.keys()
	for key: String in levels:
		quality.add_item(Quality.CHOICES[key])
	quality.select(maxi(0, levels.find(Quality.saved())))
	quality.item_selected.connect(func(i: int) -> void: Quality.keep(levels[i]))
	var screen := _choice(out[0])
	screen.add_item("In a window")
	screen.add_item("Full screen")
	screen.select(1 if Quality.full_screen() else 0)
	screen.item_selected.connect(func(i: int) -> void:
		Quality.keep_full_screen(i == 1)
		Quality.fill(get_window(), i == 1))
	var smoothing := _choice(out[0])
	var choices: Array = Picture.CHOICES.keys()
	for key: String in choices:
		smoothing.add_item(Picture.CHOICES[key])
	smoothing.select(maxi(0, choices.find(Picture.saved())))
	smoothing.item_selected.connect(func(i: int) -> void: Picture.keep(choices[i]))
	var video := _choice(out[1])
	video.add_item("Off")
	video.add_item("On: H.264 over UDP to 127.0.0.1:5600")
	video.select(1 if preload("res://video_feed.gd").saved_on() else 0)
	video.item_selected.connect(func(i: int) -> void: preload("res://video_feed.gd").keep_on(i == 1))
	var radios := _choice(out[1])
	var presets: PackedStringArray = VideoLink.range_names()
	for preset in presets:
		radios.add_item("Range: " + preset + ", " + VideoLink.describe_range(preset))
	radios.select(maxi(0, presets.find(preload("res://video_feed.gd").saved_range())))
	radios.item_selected.connect(func(i: int) -> void: preload("res://video_feed.gd").keep_range(presets[i]))

	var fly := Button.new()
	fly.text = "Fly  (Enter)"
	fly.custom_minimum_size.y = 56
	fly.add_theme_font_size_override("font_size", 24)
	fly.pressed.connect(_start)
	side.add_child(fly)
	# Under it, what opens a window of its own.
	var more := HBoxContainer.new()
	more.add_theme_constant_override("separation", 8)
	side.add_child(more)
	_two_button = Button.new()
	_two_button.text = "Two players"
	_two_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_two_button.pressed.connect(func() -> void: _start(true))
	more.add_child(_two_button)
	_curves_button = Button.new()
	_curves_button.pressed.connect(_open_curves)
	_curves_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	more.add_child(_curves_button)
	var pad_button := Button.new()
	pad_button.text = "Controller map"
	pad_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad_button.pressed.connect(_open_pad)
	more.add_child(pad_button)
	var setups_button := Button.new()
	setups_button.text = "Setups"
	setups_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	setups_button.pressed.connect(_open_setups)
	more.add_child(setups_button)
	var hint := Label.new()
	hint.text = "Esc quits. In flight, Esc comes back here."
	for choice in _choices:
		if choice.selected >= 0:
			choice.tooltip_text = choice.get_item_text(choice.selected)
	hint.modulate = Color(1, 1, 1, 0.55)
	side.add_child(hint)

	_wanted_track = Settings.track
	_find_maps()
	_list.grab_focus()


## Two choices side by side under their headings, in `parent`: the two
## columns to put them in.
func _pair(parent: Control, left_title: String, right_title: String) -> Array[VBoxContainer]:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	parent.add_child(row)
	var columns: Array[VBoxContainer] = []
	for title in [left_title, right_title]:
		var column := VBoxContainer.new()
		column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		column.add_theme_constant_override("separation", 6)
		column.add_child(_heading(title))
		row.add_child(column)
		columns.append(column)
	return columns


## A drop-down in a column of a pair: as wide as the column, its choice
## cut short there (whole in its list, and as a tooltip).
func _choice(column: Control) -> OptionButton:
	var choice := OptionButton.new()
	choice.fit_to_longest_item = false
	choice.clip_text = true
	choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	choice.custom_minimum_size.x = 120
	choice.item_selected.connect(func(i: int) -> void: choice.tooltip_text = choice.get_item_text(i))
	column.add_child(choice)
	_choices.append(choice)
	return choice


## The pack field for the drone now chosen.
func _load_battery_mah() -> void:
	var id: String = Settings.DRONES.keys()[_drone.selected]
	_battery_mah.set_value_no_signal(float(Settings.battery_mah.get(id, 0.0)))
	_show_battery_mah()


func _show_battery_mah() -> void:
	var id: String = Settings.DRONES.keys()[_drone.selected]
	var own := Drone.airframe_capacity_mah(id)
	if _battery_mah.value > 0.0:
		Settings.battery_mah[id] = _battery_mah.value
		_battery_mah_label.text = "Pack: your own (0: its %d mAh)" % roundi(own)
	else:
		Settings.battery_mah.erase(id)
		_battery_mah_label.text = "Pack: its own, %d mAh (or give yours)" % roundi(own)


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
		var part: int = School.LESSONS[school].get("part", 0)
		_about.text = "Flying school, lesson %d of %d%s. %s" % [school + 1, School.LESSONS.size(),
				(": improvement, part %d" % part) if part > 0 else "", School.LESSONS[school]["about"]]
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
	_two_button.disabled = school >= 0
	_two_button.tooltip_text = "The flying school is for one pilot" if school >= 0 else "Two pilots, the screen split side by side: a gamepad or radio each, or the keyboard for one of them. Both fly the drone chosen, with the built-in flight controller."
	_show_track()


## Shut the choices that lesson `school` (from 0; -1: not a lesson) cannot be
## flown with, each showing what the lesson uses.
##   - Lessons 1 to 6 are scripted, with steps judged for the 5" racer in
##     still air.
##   - Lessons 1 to 5 level the drone, which only the built-in flight
##     controller does.
##   - The courses, 7 to 12, and the drills, 13 on, are laid out for
##     multirotors: no plane.
func _fix_for(school: int) -> void:
	var scripted := school >= 0 and school < 6
	_fix(_drone, "drone", Settings.DRONES.keys().find("racer") if scripted else -1)
	_fix(_controller, "controller", Settings.CONTROLLERS.find("builtin") if school >= 0 and school < 5 else -1)
	for key: String in Settings.PLANES:
		var plane := Settings.DRONES.keys().find(key)
		_drone.set_item_disabled(plane, school >= 0)
		if school >= 0 and not scripted and _drone.selected == plane:
			_own["drone"] = plane
			_drone.select(Settings.DRONES.keys().find("racer"))
	_suit_controllers()
	if scripted and not _own.has("wind"):
		_own["wind"] = _wind.value
		_wind.value = 0.0
	elif not scripted and _own.has("wind"):
		_wind.value = _own["wind"]
		_own.erase("wind")
	_wind.editable = not scripted
	_show_wind()
	# The first five lessons are flown level, seen from outside and judged
	# with the controller's own curves.
	_early_lesson = school >= 0 and school < 5
	_show_tilt()
	_show_curves_button()
	if school < 0:
		_fixed_note.text = ""
	elif school < 5:
		_fixed_note.text = "This lesson is flown in still air with the 5\" racer and the built-in flight controller, which levels the drone for you."
	elif scripted:
		_fixed_note.text = "This lesson is flown in still air with the 5\" racer."
	elif School.LESSONS[school].has("part"):
		_fixed_note.text = "Drills for multirotors, in rate mode: any of them, any flight controller, any wind."
	else:
		_fixed_note.text = "The school's courses are laid out for multirotors."
	# Room only when there is something to say.
	_fixed_note.visible = _fixed_note.text != ""


## Shut `button` on its item `forced`, or with -1 open it again on what the
## pilot had chosen.
## A flight controller that has not been built here, or that does not fly
## the drone chosen, is shown but cannot be chosen; if it was the one
## chosen, the built-in one is.
func _suit_controllers() -> void:
	var drone_id: String = Settings.DRONES.keys()[_drone.selected]
	for k in Settings.CONTROLLERS.size():
		var id: String = Settings.CONTROLLERS[k]
		var why := ""
		if not Settings.controller_available(id):
			why = "  (not installed)"
		elif not Settings.controller_flies(id, drone_id):
			why = "  (not for this drone)"
		_controller.set_item_disabled(k, why != "")
		_controller.set_item_text(k, Settings.CONTROLLER_NAMES[id] + why)
	if _controller.is_item_disabled(_controller.selected):
		_controller.select(Settings.CONTROLLERS.find("builtin"))
		_own.erase("controller")
		if _curves_button:
			_show_curves_button()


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


# --- The controller and its mapping --------------------------------------------

const PAD_FUNCTIONS := ["Throttle", "Roll", "Pitch", "Yaw"]
const PAD_ARM_KINDS := ["the keyboard only (Space)", "a switch that reports as a button", "a push button: press to arm, press to disarm",
	"a switch on an axis (a radio's channel)", "a switch on an axis, armed on its low side"]
const PAD_HOLD_KINDS := ["the keyboard only (C)", "a switch on an axis (a radio's channel)", "a switch on an axis, held on its low side"]


func _open_pad() -> void:
	if _pad == null:
		_pad = ClassDB.instantiate("Drone")
		Settings.apply_input(_pad)
		_pad.read_devices()
	if _pad_dialog == null:
		_pad_dialog = PopupPanel.new()
		add_child(_pad_dialog)
		_modal(_pad_dialog)
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 8)
		box.custom_minimum_size.x = 640
		_pad_dialog.add_child(box)
		box.add_child(_heading("The gamepad or radio flown with"))
		_pad_device = OptionButton.new()
		_pad_device.item_selected.connect(func(_i: int) -> void: _pad_changed())
		box.add_child(_pad_device)
		_pad_reading = Label.new()
		_pad_reading.modulate = Color(1, 1, 1, 0.7)
		_pad_reading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(_pad_reading)
		_pad_custom = CheckBox.new()
		_pad_custom.text = "My own mapping (off: the device's usual layout, a gamepad in mode 2, a radio's channels as AETR with arm on 5, or a Boxer's on 9)"
		_pad_custom.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_pad_custom.toggled.connect(func(_on: bool) -> void: _pad_changed())
		box.add_child(_pad_custom)
		var grid := GridContainer.new()
		grid.columns = 5
		grid.add_theme_constant_override("h_separation", 12)
		box.add_child(grid)
		for head in ["", "axis", "", "", "as mapped"]:
			var label := Label.new()
			label.text = head
			label.modulate = Color(1, 1, 1, 0.7)
			grid.add_child(label)
		for k in 4:
			var label := Label.new()
			label.text = PAD_FUNCTIONS[k]
			grid.add_child(label)
			var axis := SpinBox.new()
			axis.min_value = 1
			axis.max_value = 16
			axis.value_changed.connect(func(_v: float) -> void: _pad_changed())
			grid.add_child(axis)
			_pad_axis.append(axis)
			var turned := CheckBox.new()
			turned.text = "the other way"
			turned.toggled.connect(func(_on: bool) -> void: _pad_changed())
			grid.add_child(turned)
			_pad_turned.append(turned)
			var find := Button.new()
			find.text = "Find"
			find.pressed.connect(_find.bind("axis%d" % k))
			grid.add_child(find)
			var bar := ProgressBar.new()
			bar.min_value = 0.0 if k == 0 else -1.0
			bar.max_value = 1.0
			bar.step = 0.001
			bar.show_percentage = false
			bar.custom_minimum_size = Vector2(200, 14)
			bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			grid.add_child(bar)
			_pad_bar.append(bar)
		var arm_row := HBoxContainer.new()
		arm_row.add_theme_constant_override("separation", 10)
		box.add_child(arm_row)
		var arm_label := Label.new()
		arm_label.text = "Arm with"
		arm_row.add_child(arm_label)
		_pad_arm_kind = OptionButton.new()
		for kind in PAD_ARM_KINDS:
			_pad_arm_kind.add_item(kind)
		_pad_arm_kind.item_selected.connect(func(_i: int) -> void: _pad_changed())
		arm_row.add_child(_pad_arm_kind)
		_pad_arm_index = SpinBox.new()
		_pad_arm_index.min_value = 1
		_pad_arm_index.max_value = 32
		_pad_arm_index.value_changed.connect(func(_v: float) -> void: _pad_changed())
		arm_row.add_child(_pad_arm_index)
		var find_arm := Button.new()
		find_arm.text = "Find"
		find_arm.pressed.connect(_find.bind("arm"))
		arm_row.add_child(find_arm)
		_pad_armed = Label.new()
		arm_row.add_child(_pad_armed)
		# A helicopter's throttle hold: the motor stopped, still armed.
		var hold_row := HBoxContainer.new()
		hold_row.add_theme_constant_override("separation", 10)
		box.add_child(hold_row)
		var hold_label := Label.new()
		hold_label.text = "Throttle hold (helicopter) with"
		hold_row.add_child(hold_label)
		_pad_hold_kind = OptionButton.new()
		for kind in PAD_HOLD_KINDS:
			_pad_hold_kind.add_item(kind)
		_pad_hold_kind.item_selected.connect(func(_i: int) -> void: _pad_changed())
		hold_row.add_child(_pad_hold_kind)
		_pad_hold_index = SpinBox.new()
		_pad_hold_index.min_value = 1
		_pad_hold_index.max_value = 32
		_pad_hold_index.value_changed.connect(func(_v: float) -> void: _pad_changed())
		hold_row.add_child(_pad_hold_index)
		var find_hold := Button.new()
		find_hold.text = "Find"
		find_hold.pressed.connect(_find.bind("hold"))
		hold_row.add_child(find_hold)
		_pad_held = Label.new()
		hold_row.add_child(_pad_held)
		var more := HBoxContainer.new()
		more.add_theme_constant_override("separation", 10)
		box.add_child(more)
		var reset_label := Label.new()
		reset_label.text = "Back to the pad with button (0: none)"
		more.add_child(reset_label)
		_pad_reset = SpinBox.new()
		_pad_reset.max_value = 32
		_pad_reset.value_changed.connect(func(_v: float) -> void: _pad_changed())
		more.add_child(_pad_reset)
		var find_reset := Button.new()
		find_reset.text = "Find"
		find_reset.pressed.connect(_find.bind("reset"))
		more.add_child(find_reset)
		var dead_label := Label.new()
		dead_label.text = "   Play round centre"
		more.add_child(dead_label)
		_pad_deadzone = SpinBox.new()
		_pad_deadzone.max_value = 0.3
		_pad_deadzone.step = 0.01
		_pad_deadzone.value_changed.connect(func(_v: float) -> void: _pad_changed())
		more.add_child(_pad_deadzone)
		_pad_hint = Label.new()
		_pad_hint.modulate = Color(1.0, 0.92, 0.6)
		_pad_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(_pad_hint)
		box.add_child(_heading("What the device says"))
		_pad_raw = Label.new()
		_pad_raw.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_pad_raw.add_theme_font_size_override("font_size", 14)
		_pad_raw.custom_minimum_size.y = 64
		box.add_child(_pad_raw)
		var buttons := HBoxContainer.new()
		buttons.add_theme_constant_override("separation", 10)
		box.add_child(buttons)
		var stock := Button.new()
		stock.text = "Back to the usual"
		stock.pressed.connect(func() -> void:
			Settings.input = Settings.STOCK_INPUT.duplicate(true)
			_fill_pad())
		buttons.add_child(stock)
		var done := Button.new()
		done.text = "Done"
		done.pressed.connect(func() -> void:
			_pad_dialog.hide()
			Settings.save())
		buttons.add_child(done)
	_fill_pad()
	_pad_dialog.popup_centered()


## The dialog's controls from `Settings.input`.
func _fill_pad() -> void:
	_pad_device.clear()
	_pad_device.add_item("Whichever is found (a radio receiver, then a radio, then a gamepad)")
	var names: PackedStringArray = Settings.stick_devices(_pad)
	var chosen := String(Settings.input["device"])
	if chosen != "" and not names.has(chosen):
		names.append(chosen)
	for device in names:
		_pad_device.add_item(device)
	_pad_device.select(maxi(names.find(chosen) + 1, 0))
	_pad_custom.set_pressed_no_signal(bool(Settings.input["custom"]))
	for k in 4:
		_pad_axis[k].set_value_no_signal(int(Settings.input["axes"][k]) + 1)
		_pad_turned[k].set_pressed_no_signal(int(Settings.input["inverted"][k]) != 0)
	_pad_arm_kind.select(clampi(int(Settings.input["arm_kind"]), 0, PAD_ARM_KINDS.size() - 1))
	_pad_arm_index.set_value_no_signal(int(Settings.input["arm_index"]) + 1)
	_pad_reset.set_value_no_signal(int(Settings.input["reset_button"]) + 1)
	_pad_hold_kind.select(clampi(int(Settings.input["hold_kind"]), 0, PAD_HOLD_KINDS.size() - 1))
	_pad_hold_index.set_value_no_signal(int(Settings.input["hold_index"]) + 1)
	_pad_deadzone.set_value_no_signal(float(Settings.input["deadzone"]))
	_pad_changed()


## `Settings.input` from the dialog's controls, and on to the device reader.
func _pad_changed() -> void:
	var custom := _pad_custom.button_pressed
	var axes: Array = []
	var inverted: Array = []
	for k in 4:
		axes.append(int(_pad_axis[k].value) - 1)
		inverted.append(1 if _pad_turned[k].button_pressed else 0)
		_pad_axis[k].editable = custom
		_pad_turned[k].disabled = not custom
	Settings.input = {
		"device": "" if _pad_device.selected <= 0 else _pad_device.get_item_text(_pad_device.selected),
		"custom": custom, "axes": axes, "inverted": inverted, "deadzone": _pad_deadzone.value,
		"arm_kind": _pad_arm_kind.selected, "arm_index": int(_pad_arm_index.value) - 1,
		"reset_button": int(_pad_reset.value) - 1,
		"hold_kind": _pad_hold_kind.selected, "hold_index": int(_pad_hold_index.value) - 1,
	}
	_pad_arm_kind.disabled = not custom
	_pad_arm_index.editable = custom and _pad_arm_kind.selected > 0
	_pad_reset.editable = custom
	_pad_hold_kind.disabled = not custom
	_pad_hold_index.editable = custom and _pad_hold_kind.selected > 0
	_pad_deadzone.editable = custom
	Settings.apply_input(_pad)


## Wait for the pilot to move a stick, flip a switch or press a button, and
## take whichever it was for `what`.
func _find(what: String) -> void:
	if not _pad_custom.button_pressed:
		_pad_custom.button_pressed = true
	_finding = what
	_finding_since = Time.get_ticks_msec()
	_finding_axes = _pad.get_raw_axes()
	_finding_buttons = _pad.get_raw_buttons()


func _process(_delta: float) -> void:
	if _pad_dialog == null or not _pad_dialog.visible:
		_finding = ""
		return
	Settings.feed_joypads(_pad)
	var device: String = _pad.get_stick_device()
	_pad_reading.text = ("Reading: " + device) if device != "" else "No gamepad or radio is being read. Plug one in; a radio must be on, with its USB mode set to joystick. For the receiver on a flight controller choose it above, with the radio on."
	var axes: PackedFloat32Array = _pad.get_raw_axes()
	var buttons: int = _pad.get_raw_buttons()
	var said := "axes  "
	for i in axes.size():
		said += "%d: %+.2f   " % [i + 1, axes[i]]
	said += "\nbuttons held  "
	var any := false
	for i in 32:
		if buttons & (1 << i):
			said += "%d  " % (i + 1)
			any = true
	_pad_raw.text = said + ("" if any else "none")
	var sticks: Vector4 = _pad.get_mapped_sticks()
	for k in 4:
		_pad_bar[k].value = sticks[k]
	_pad_armed.text = "ARM SWITCH ON" if _pad.get_arm_switch() else ""
	_pad_armed.modulate = Color(1.0, 0.5, 0.4)
	_pad_held.text = "THROTTLE HOLD ON" if _pad.get_throttle_hold() else ""
	_pad_held.modulate = Color(1.0, 0.75, 0.3)

	if _finding == "":
		_pad_hint.text = "\"Find\" waits for you to move that stick fully, flip the switch or press the button."
		return
	var left := 6.0 - (Time.get_ticks_msec() - _finding_since) / 1000.0
	if left <= 0.0:
		_finding = ""
		return
	var wants_button := _finding == "reset" or (_finding == "arm" and _pad_arm_kind.selected in [1, 2])
	_pad_hint.text = ("Press the button now" if _finding == "reset" else ("Flip the throttle-hold switch to hold now" if _finding == "hold" else ("Flip the arm switch or press the arm button now" if _finding == "arm" else "Move the %s stick to its end now" % PAD_FUNCTIONS[int(_finding.right(1))].to_lower()))) + "  (%d s)" % ceili(left)
	# A button newly held.
	var fresh := buttons & ~_finding_buttons
	if fresh != 0 and (_finding == "reset" or _finding == "arm"):
		var index := 0
		while fresh & (1 << index) == 0:
			index += 1
		if _finding == "reset":
			_pad_reset.value = index + 1
		else:
			if not wants_button:
				_pad_arm_kind.select(1)
			_pad_arm_index.value = index + 1
		_finding = ""
		_pad_changed()
		return
	# The axis that has moved most, and far.
	if _finding != "reset" and axes.size() == _finding_axes.size():
		var most := 0.0
		var which := -1
		for i in axes.size():
			if absf(axes[i] - _finding_axes[i]) > most:
				most = absf(axes[i] - _finding_axes[i])
				which = i
		if most > 0.6:
			if _finding == "arm":
				# Armed on the side it was flipped to.
				_pad_arm_kind.select(3 if axes[which] > 0.0 else 4)
				_pad_arm_index.value = which + 1
			elif _finding == "hold":
				_pad_hold_kind.select(1 if axes[which] > 0.0 else 2)
				_pad_hold_index.value = which + 1
			else:
				var k := int(_finding.right(1))
				_pad_axis[k].value = which + 1
				# The way it was pushed is up, right, forward, right.
				_pad_turned[k].button_pressed = axes[which] < _finding_axes[which]
			_finding = ""
			_pad_changed()


func _exit_tree() -> void:
	if _pad:
		_pad.free()
		_pad = null


# --- Setups ----------------------------------------------------------------------

func _open_setups() -> void:
	if _setups_dialog == null:
		_setups_dialog = PopupPanel.new()
		add_child(_setups_dialog)
		_modal(_setups_dialog)
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 8)
		box.custom_minimum_size.x = 520
		_setups_dialog.add_child(box)
		box.add_child(_heading("Setups: stick curves, camera tilt, controller and mapping, flight controller"))
		_setups_list = ItemList.new()
		_setups_list.custom_minimum_size.y = 220
		_setups_list.item_selected.connect(func(i: int) -> void: _setups_name.text = _setups_list.get_item_text(i))
		_setups_list.item_activated.connect(func(_i: int) -> void: _load_setup())
		box.add_child(_setups_list)
		_setups_name = LineEdit.new()
		_setups_name.placeholder_text = "a name for the setup as it is now"
		box.add_child(_setups_name)
		var buttons := HBoxContainer.new()
		buttons.add_theme_constant_override("separation", 10)
		box.add_child(buttons)
		for action: Array in [["Save under this name", _save_setup], ["Load", _load_setup], ["Delete", _delete_setup], ["Where are these files?", _where_setups]]:
			var button := Button.new()
			button.text = action[0]
			button.pressed.connect(action[1])
			buttons.add_child(button)
		_setups_said = Label.new()
		_setups_said.modulate = Color(1.0, 0.92, 0.6)
		_setups_said.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(_setups_said)
		var done := Button.new()
		done.text = "Done"
		done.pressed.connect(func() -> void:
			_setups_dialog.hide()
			Settings.save())
		box.add_child(done)
	_setups_said.text = ""
	_list_setups()
	_setups_dialog.popup_centered()


func _list_setups() -> void:
	_setups_list.clear()
	for setup in Settings.setups():
		_setups_list.add_item(setup)


func _save_setup() -> void:
	var setup := Settings.setup_name(_setups_name.text)
	if setup == "":
		_setups_said.text = "Give the setup a name first."
		return
	# What is on the screen now is what is kept.
	Settings.camera_tilt = _tilt.value if _tilt.value >= 0.0 else -1.0
	Settings.controller = Settings.CONTROLLERS[int(_own.get("controller", _controller.selected))]
	_setups_said.text = ("Kept as \"%s\"." % setup) if Settings.save_setup(setup) else "That could not be written."
	_list_setups()


func _load_setup() -> void:
	var setup := Settings.setup_name(_setups_name.text)
	if not Settings.load_setup(setup):
		_setups_said.text = "There is no setup \"%s\"." % setup
		return
	# On to the screen, and to the device reader if it is running.
	_tilt.value = Settings.camera_tilt if Settings.camera_tilt >= 0.0 else -5.0
	var flown := maxi(Settings.CONTROLLERS.find(Settings.controller), 0)
	if _own.has("controller"):
		_own["controller"] = flown
	else:
		_controller.select(flown)
	_show_tilt()
	_show_curves_button()
	if _pad:
		Settings.apply_input(_pad)
	_setups_said.text = "\"%s\" is in use." % setup


func _delete_setup() -> void:
	var setup := Settings.setup_name(_setups_name.text)
	if setup == "":
		return
	Settings.delete_setup(setup)
	_setups_said.text = "\"%s\" is gone." % setup
	_list_setups()


func _where_setups() -> void:
	var folder := ProjectSettings.globalize_path(Settings.SETUPS_DIR)
	var note := AcceptDialog.new()
	note.title = "Where the setups are kept"
	note.dialog_autowrap = true
	note.dialog_text = "Each setup is one small text file, named after the setup, in this folder:\n\n%s\n\nCopy a file there from another machine and it shows in the list; copy one out to keep or share it. The files can be read and edited as text.\n\nWhat is in use now, without a name, is in settings.cfg one folder up, with the map and the weather last chosen." % folder
	note.min_size = Vector2i(640, 0)
	note.add_button("Open the folder", true, "open")
	note.custom_action.connect(func(_action: StringName) -> void:
		DirAccess.make_dir_recursive_absolute(Settings.SETUPS_DIR)
		OS.shell_open(folder))
	note.confirmed.connect(note.queue_free)
	note.canceled.connect(note.queue_free)
	add_child(note)
	_modal(note)
	note.popup_centered()


func _show_tilt() -> void:
	if _early_lesson:
		_tilt_label.text = "as the lesson has it"
	elif _tilt.value < 0.0:
		_tilt_label.text = "as the airframe has it (the racer: 25 degrees)"
	else:
		_tilt_label.text = "%d degrees up" % roundi(_tilt.value)
	_tilt.editable = not _early_lesson


func _show_curves_button() -> void:
	var builtin: bool = Settings.CONTROLLERS[_controller.selected] == "builtin"
	_curves_button.disabled = not builtin or _early_lesson
	if _early_lesson:
		_curves_button.text = "Stick curves: as the lesson has them"
	elif builtin:
		_curves_button.text = "Stick curves..." if Settings.rates == Settings.STOCK_RATES else "Stick curves (your own)..."
	else:
		_curves_button.text = "Stick curves: set in the firmware"


## The dialog for the built-in controller's stick curves: for each of roll,
## pitch and yaw the rate round the centre, the rate at full stick and the
## expo, with the three curves drawn as they are changed.
func _open_curves() -> void:
	if _curves == null:
		_curves = PopupPanel.new()
		add_child(_curves)
		_modal(_curves)
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 10)
		_curves.add_child(box)
		var title := _heading("Stick curves of the built-in controller, as the 5\" racer flies them")
		box.add_child(title)
		var grid := GridContainer.new()
		grid.columns = 4
		grid.add_theme_constant_override("h_separation", 14)
		box.add_child(grid)
		for head in ["", "round the centre, deg/s", "at full stick, deg/s", "expo, 0 to 1"]:
			var label := Label.new()
			label.text = head
			label.modulate = Color(1, 1, 1, 0.7)
			grid.add_child(label)
		var names := ["Roll", "Pitch", "Yaw"]
		for axis in 3:
			var label := Label.new()
			label.text = names[axis]
			label.modulate = CURVE_COLOURS[axis]
			grid.add_child(label)
			for part in 3:
				var spin := SpinBox.new()
				spin.min_value = 0.0 if part == 2 else 20.0
				spin.max_value = 1.0 if part == 2 else 1800.0
				spin.step = 0.05 if part == 2 else 10.0
				spin.custom_minimum_size.x = 130
				spin.value_changed.connect(func(_v: float) -> void: _curves_changed())
				grid.add_child(spin)
				_curve_boxes.append(spin)
		_curve_graph = Control.new()
		_curve_graph.custom_minimum_size = Vector2(560, 300)
		_curve_graph.draw.connect(_draw_curves)
		box.add_child(_curve_graph)
		var note := Label.new()
		note.text = "Across: the stick, centre to full. Up: the rate of turn asked for.\nA bigger airframe turns slower in proportion. The plane does not use these."
		note.modulate = Color(1, 1, 1, 0.6)
		note.add_theme_font_size_override("font_size", 13)
		box.add_child(note)
		var buttons := HBoxContainer.new()
		buttons.add_theme_constant_override("separation", 10)
		box.add_child(buttons)
		var stock := Button.new()
		stock.text = "Back to the controller's own"
		stock.pressed.connect(func() -> void: _fill_curves(Settings.STOCK_RATES))
		buttons.add_child(stock)
		var done := Button.new()
		done.text = "Done"
		done.pressed.connect(func() -> void:
			_curves.hide()
			Settings.save())
		buttons.add_child(done)
		_curves.popup_hide.connect(_show_curves_button)
	_fill_curves(Settings.rates)
	_curves.popup_centered()


const CURVE_COLOURS := [Color(1.0, 0.45, 0.4), Color(0.45, 0.9, 0.5), Color(0.5, 0.7, 1.0)]


func _fill_curves(values: Array) -> void:
	for k in _curve_boxes.size():
		_curve_boxes[k].set_value_no_signal(values[k])
	_curves_changed()


func _curves_changed() -> void:
	var values: Array = []
	for spin in _curve_boxes:
		values.append(spin.value)
	for axis in 3:
		# The rate at full stick is never under the rate round the centre.
		values[axis * 3 + 1] = maxf(values[axis * 3 + 1], values[axis * 3])
	Settings.rates = values
	_curve_graph.queue_redraw()


func _draw_curves() -> void:
	var size := _curve_graph.size
	var most := 100.0
	for axis in 3:
		most = maxf(most, Settings.rates[axis * 3 + 1])
	most = ceilf(most / 200.0) * 200.0
	_curve_graph.draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.35))
	var font := ThemeDB.fallback_font
	for line in range(0, int(most) + 1, 200):
		var y := size.y - size.y * line / most
		_curve_graph.draw_line(Vector2(0, y), Vector2(size.x, y), Color(1, 1, 1, 0.12))
		_curve_graph.draw_string(font, Vector2(4, y - 3), "%d" % line, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.5))
	for quarter in range(1, 4):
		_curve_graph.draw_line(Vector2(size.x * quarter / 4.0, 0), Vector2(size.x * quarter / 4.0, size.y), Color(1, 1, 1, 0.08))
	for axis in 3:
		var points := PackedVector2Array()
		for k in 61:
			var stick := k / 60.0
			var rate := Settings.rate_at(stick, Settings.rates[axis * 3], Settings.rates[axis * 3 + 1], Settings.rates[axis * 3 + 2])
			points.append(Vector2(size.x * stick, size.y - size.y * rate / most))
		_curve_graph.draw_polyline(points, CURVE_COLOURS[axis], 2.0, true)


func _show_wind() -> void:
	_wind_label.text = "calm" if _wind.value < 0.5 else "%d km/h  (%.1f m/s)" % [roundi(_wind.value), _wind.value / 3.6]
	_from.disabled = _wind.value < 0.5 or not _wind.editable


func _start(two_players := false) -> void:
	var picked := _list.get_selected_items()
	if picked.is_empty():
		return
	Settings.two_players = two_players
	Settings.map = _maps[picked[0]]
	Settings.time = Daylight.TIMES[_time.selected]
	Settings.wind_from = _from.selected * 45.0
	Settings.gate_size = Tracks.GATE_SIZES.keys()[_gate_size.selected]
	Settings.gate_style = Tracks.GATE_STYLES.keys()[_gate_style.selected]
	Settings.camera_tilt = _tilt.value if _tilt.value >= 0.0 else -1.0
	Settings.gps = Settings.GPS_KINDS.keys()[_gps.selected]
	Settings.battery = Settings.BATTERY_MODES.keys()[_battery.selected]
	# (A lesson of the school is flown with the drone alone.)
	Settings.tow = Settings.TOW_ROLES.keys()[_tow.selected]
	var lesson_tow := Settings.tow
	Settings.tow_tug = Settings.TOW_TUGS[_tow_tug.selected]
	Settings.tow_height = _tow_height.value
	# What is remembered is the pilot's own choice, also where a lesson has
	# shut it; the flight then takes what is on the screen.
	Settings.wind_kmh = _own.get("wind", _wind.value)
	Settings.drone = Settings.DRONES.keys()[_own.get("drone", _drone.selected)]
	Settings.controller = Settings.CONTROLLERS[_own.get("controller", _controller.selected)]
	Settings.track = _wanted_track
	Settings.save()
	if School.find(_maps[picked[0]].get_file().get_basename()) >= 0 or two_players:
		Settings.tow = ""
	else:
		Settings.tow = lesson_tow
	Settings.wind_kmh = _wind.value
	Settings.drone = Settings.DRONES.keys()[_drone.selected]
	Settings.controller = Settings.CONTROLLERS[_controller.selected]
	var track_picked := _track_list.get_selected_items()
	Settings.track = _tracks[track_picked[0]] if not track_picked.is_empty() else ""
	Settings.from_menu = true
	# The map read with a bar on screen (loading.gd), then the flight.
	get_tree().change_scene_to_file("res://loading.tscn")


## The whole start screen drawn at `Settings.text_scale`: its window's
## content is scaled, so the picture in the middle gives way to the rest.
func _apply_scale() -> void:
	get_window().content_scale_factor = Settings.text_scale()
	Radio.set_text_scale(1.0)


## A dialog drawn solid, over the start screen dimmed behind it.
func _modal(dialog: Window) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.105, 0.115, 0.14)
	box.border_color = Color(0.36, 0.42, 0.52)
	box.set_border_width_all(1)
	box.set_corner_radius_all(6)
	box.set_content_margin_all(16)
	dialog.add_theme_stylebox_override("panel", box)
	if _dim == null:
		_dim = ColorRect.new()
		_dim.color = Color(0.0, 0.0, 0.0, 0.62)
		_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_dim.visible = false
		add_child(_dim)
		_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dialog.visibility_changed.connect(_dim_behind_dialogs)


func _dim_behind_dialogs() -> void:
	var any := false
	for child in get_children():
		if child is Window and child.visible:
			any = true
	_dim.visible = any
	move_child(_dim, -1)


func _a_dialog_is_open() -> bool:
	return _dim != null and _dim.visible


func _input(event: InputEvent) -> void:
	# ( and ): before a list takes them for a search.
	if event is InputEventKey and event.pressed and (event.unicode == 40 or event.unicode == 41) and not _a_dialog_is_open():
		var scale := Settings.change_text_scale(1 if event.unicode == 41 else -1)
		_apply_scale()
		Radio.say("size %d %%  ( and ) )" % roundi(scale * 100.0))
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			# What was set here is kept, flown with or not.
			Settings.save()
			get_tree().quit()
		elif event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER:
			_start()
