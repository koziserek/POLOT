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
const Options := preload("res://options.gd")
const MapServer := preload("res://map_server.gd")
const Licences := preload("res://licences.gd")
const MenuCraft := preload("res://menu_craft.gd")
const Kit := preload("res://craft_kit.gd")
## How the start screen and its dialogs look: the colours, the typefaces,
## the Theme (ui/menu_theme.gd).
const Look := preload("res://ui/menu_theme.gd")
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
const NEEDS := Options.NEEDS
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
const HINT := "( and ) make all this smaller and larger  ·  Esc quits  ·  in flight, Esc comes back here"
## The same where the bar along the top has less room, and the least
## width at which it has room for all of it.
const HINT_SHORT := "( and ) resize  ·  Esc quits"
const HINT_ROOM := 1500.0
## In `_rows`: the row that folds the school's lessons away.
const SCHOOL_ROW := -2
## A window narrower than this (in the screen's own measure) has no room
## for three columns (`_fit`); and the least the map's print is high.
const NARROW := 1200.0
## The bar's buttons: the gap between two, and the padding either side of a
## button's words, as the Theme has it and at the least.
const BAR_GAP := 12.0
const BAR_PAD := 16.0
const BAR_PAD_LEAST := 6.0
const PRINT_LEAST := 120.0

var _maps: Array[String] = []
## The tracks offered for the chosen map, as `Settings.track` wants them.
var _tracks: Array[String] = []
var _track_list: ItemList
var _track_about: Label
var _gate_size: OptionButton
var _gate_style: OptionButton
var _list: ItemList
var _picture: TextureRect
## The drone chosen, drawn live over the map's picture (menu_craft.gd).
var _craft: Control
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
## The map server for QGroundControl (map_server.gd): its switch, its
## address while it serves, and why it does not when it cannot.
var _map_server: CheckButton
var _map_address: LineEdit
var _map_said: Label
## A drone that never flies: it reads the stick devices for the dialog in
## which one is chosen and mapped.
var _pad: Object
## Whose it is being chosen for: player 1 (and a pilot alone), or player 2.
var _pad_seat := 1
var _pad_title: Label
## What two players do together (versus.gd), chosen before they start.
var _versus_dialog: PopupPanel
var _versus_mode: OptionButton
var _versus_drone: OptionButton
var _versus_rows := {}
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
## With the radio receiver chosen: which flight controller's.
var _pad_board: OptionButton
var _pad_scroll: ScrollContainer
## The sticks' calibration: its buttons, and what it says of the device.
var _pad_calibrate: Button
var _pad_calibrated: Label
## While the sticks are being calibrated (`_calibrating`): the device, since
## when, the least and the most each axis has said, and since when and
## between what they have all been still.
var _cal_on := false
var _cal_device := ""
var _cal_since := 0
var _cal_low := PackedFloat32Array()
var _cal_high := PackedFloat32Array()
var _cal_still_since := 0
var _cal_still_low := PackedFloat32Array()
var _cal_still_high := PackedFloat32Array()
## How many flight logs there are, and where (`_show_logs`).
var _logs_said: Label
## What "Find" is waiting for: "" nothing, "axis0".."axis3", "arm", "reset",
## "hold";
## since when, and what the device said then.
var _finding := ""
var _finding_since := 0
var _finding_axes := PackedFloat32Array()
var _finding_buttons := 0
var _setups_dialog: PopupPanel
var _licences_dialog: PopupPanel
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
## The rows of the map list: for each its place in `_maps`, or `SCHOOL_ROW`.
## The school's lessons are rows only while it is open; `_lesson` is the
## one last shown (its place in `_maps`, -1: none yet).
var _rows: Array[int] = []
var _school_open := false
var _lesson := -1
## What is said at the right end of the rows of the two lists.
var _map_notes: Array[String] = []
## What the list calls each scenery pack, by its path; the patch shown for
## a map with no picture.
var _pack_names := {}
var _pack_pictures := {}
var _no_picture: Texture2D
var _track_notes: Array[String] = []
## The page's parts that `_fit` moves about, and whether the window is a
## narrow one now.
var _page: VBoxContainer
var _bar: HBoxContainer
## The bar's buttons, in a row as wide as the right column: the first one's
## left edge on the Craft card's.
var _bar_buttons: HBoxContainer
var _hint: Label
var _hint_below: Label
var _columns: HBoxContainer
var _left: VBoxContainer
var _left_room: MarginContainer
var _mid_scroll: ScrollContainer
var _mid_stack: VBoxContainer
var _print: Panel
var _side: VBoxContainer
var _side_scroll: ScrollContainer
var _cards: VBoxContainer
var _cards_room: MarginContainer
var _go_room: MarginContainer
var _narrow := false
var _map_name: Label
var _track_name: Label
var _map_state: Label
var _fly: Button
## Whether the settings have been read: only then are they written back.
var _loaded := false


func _ready() -> void:
	# (A flight left through its help screen had the radio's messages hidden.)
	Radio.set_hidden(false)
	Radio.n_is_taken = false
	# (The flight's last words, "back in the flight, paused", are not ours.)
	Radio.hush()
	# A command line that names what there is not (an option, a map, a
	# drone, a number that is none), or has an option of the game's before
	# the `--`: one line saying what there is, and no game (options.gd).
	var wrong := Options.misplaced(OS.get_cmdline_args())
	if wrong == "":
		wrong = Options.wrong(OS.get_cmdline_user_args())
	if wrong != "":
		printerr("POLOT: " + wrong)
		get_tree().quit(Options.EXIT_CODE)
		return
	# `--bench`: the frame-rate benchmark in place of the game (bench_app.gd).
	if "--bench" in OS.get_cmdline_user_args():
		get_tree().root.add_child.call_deferred(preload("res://bench_app.gd").new())
		queue_free()
		return
	# The map server for QGroundControl, if it was left on or the command
	# line asks for it: from here on through every flight.
	MapServer.one().at_start(OS.get_cmdline_user_args())
	if "--borderless" in OS.get_cmdline_user_args():
		Settings.borderless(get_window())
	elif Quality.full_screen():
		Quality.fill(get_window(), true)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--map="):
			Settings.from_menu = false
			get_tree().change_scene_to_file.call_deferred("res://split.tscn" if "--two-players" in OS.get_cmdline_user_args() or _asks_tow_two(OS.get_cmdline_user_args()) else "res://main.tscn")
			return
	Settings.load_saved()
	_loaded = true
	Settings.from_menu = false
	Settings.two_players = false
	# Back from a replay: to the recordings it was chosen in.
	if Settings.replay.has("back"):
		_show_recordings.call_deferred()
	# The oldest flight logs beyond those the pilot keeps go now (never one
	# with a mark in it), away from this thread.
	var keep: Array = Settings.LOGS_KEEP[Settings.logs_keep]
	Drone.tidy_flight_logs(ProjectSettings.globalize_path(Settings.FLIGHTS_DIR), keep[0], keep[1])
	# A flight controller named on the command line is offered ready chosen.
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--fc=") and Settings.CONTROLLERS.has(arg.trim_prefix("--fc=")):
			Settings.controller = arg.trim_prefix("--fc=")
		if arg.begins_with("--gps=") and Settings.GPS_KINDS.has(arg.trim_prefix("--gps=")):
			Settings.gps = arg.trim_prefix("--gps=")
	_apply_scale()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# How all of it looks, and every dialog opened from here (ui/menu_theme.gd).
	theme = Look.theme()
	get_tree().node_added.connect(_dress)

	var back := ColorRect.new()
	back.color = Look.SHEET
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	# The page: a bar along the top, three columns under it. Each column
	# keeps a little room round its cards for their shadows (`_room`), which
	# with the page's own margin makes 28 to the window's edge.
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for edge in ["left", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + edge, 28 - Look.SHADOW_ROOM)
	margin.add_theme_constant_override("margin_top", 0)
	add_child(margin)
	_page = VBoxContainer.new()
	_page.add_theme_constant_override("separation", 0)
	margin.add_child(_page)

	# Along the top: the name, how to resize and to leave, and (added further
	# down) the buttons that open a window of their own.
	_bar = HBoxContainer.new()
	_bar.custom_minimum_size.y = 72
	_bar.add_theme_constant_override("separation", 12)
	_page.add_child(_room(_bar, 0, 0))
	var title := Label.new()
	title.text = "POLOT"
	title.theme_type_variation = &"WordMark"
	_bar.add_child(title)
	_hint = Label.new()
	_hint.text = HINT
	_hint.theme_type_variation = &"Hint"
	_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_hint.clip_text = true
	_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_bar.add_child(_hint)
	# Whose work POLOT is made with, and under which licences (licences.gd).
	var licences := Button.new()
	licences.text = "Licences"
	licences.theme_type_variation = &"QuietButton"
	licences.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	licences.pressed.connect(_open_licences)
	_bar.add_child(licences)
	# (In a narrow window the hints have a line of their own under the bar.)
	_hint_below = Label.new()
	_hint_below.text = HINT
	_hint_below.theme_type_variation = &"Hint"
	_hint_below.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_page.add_child(_room(_hint_below, 0, 0))
	_columns = HBoxContainer.new()
	_columns.add_theme_constant_override("separation", 0)
	_columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_page.add_child(_columns)

	# Left: the maps and the tracks, a card each. The maps' card is as tall
	# as its rows, the tracks' takes the rest (`_size_lists`).
	_left = VBoxContainer.new()
	_left.add_theme_constant_override("separation", 16)
	_left_room = _room(_left)
	_columns.add_child(_left_room)
	_left.resized.connect(_size_lists)
	var maps := _card(_left, "Map")
	(maps.get_parent() as Control).size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_list = ItemList.new()
	_list.name = "Maps"
	_list.theme_type_variation = &"MapList"
	_list.fixed_icon_size = Vector2i(60, 34)
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(func(_i: int) -> void: _show_map())
	_list.item_activated.connect(func(_i: int) -> void: _start())
	_list.draw.connect(func() -> void: _draw_notes(_list, _map_notes))
	maps.add_child(_list)
	var tracks := _card(_left, "Track")
	(tracks.get_parent() as Control).size_flags_vertical = Control.SIZE_EXPAND_FILL
	_track_list = ItemList.new()
	_track_list.name = "Tracks"
	_track_list.theme_type_variation = &"TrackList"
	_track_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_track_list.item_selected.connect(func(_i: int) -> void: _show_track())
	_track_list.item_activated.connect(func(_i: int) -> void: _start())
	_track_list.draw.connect(func() -> void: _draw_notes(_track_list, _track_notes))
	tracks.add_child(_track_list)

	# Middle: the chosen map as a framed print with the craft on it, its name
	# with what there is to say of it and of the track, and the air.
	# (It scrolls only in a narrow window, `_fit`; otherwise nothing is cut
	# off at its edge, so that the print's shadow shows.)
	_mid_scroll = ScrollContainer.new()
	_mid_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mid_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_mid_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_mid_scroll.clip_contents = false
	_columns.add_child(_mid_scroll)
	_mid_stack = VBoxContainer.new()
	_mid_stack.add_theme_constant_override("separation", 14)
	var mid_room := _room(_mid_stack)
	mid_room.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid_room.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_mid_scroll.add_child(mid_room)
	var middle := VBoxContainer.new()
	middle.size_flags_vertical = Control.SIZE_EXPAND_FILL
	middle.add_theme_constant_override("separation", 14)
	_mid_stack.add_child(middle)
	# The print: one panel for its shadow, one that cuts the picture and
	# the craft on it to round corners.
	_print = Panel.new()
	_print.theme_type_variation = &"PrintShadow"
	_print.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_print.custom_minimum_size.y = PRINT_LEAST
	_print.mouse_filter = Control.MOUSE_FILTER_IGNORE
	middle.add_child(_print)
	var cut := Panel.new()
	cut.theme_type_variation = &"Print"
	cut.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	cut.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_print.add_child(cut)
	cut.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_picture = TextureRect.new()
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_picture.clip_contents = true
	_picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cut.add_child(_picture)
	_picture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_craft = MenuCraft.new()
	_picture.add_child(_craft)
	_craft.set_quality(Quality.saved())
	# Under it the map's name, large, and beside that (under it, where there
	# is no room beside) what the map is, what the track is, and what a
	# lesson of the school has shut.
	var about := HFlowContainer.new()
	about.add_theme_constant_override("h_separation", 24)
	about.add_theme_constant_override("v_separation", 2)
	about.custom_minimum_size.y = 92
	middle.add_child(about)
	_map_name = Label.new()
	_map_name.theme_type_variation = &"MapName"
	_map_name.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	about.add_child(_map_name)
	var said := VBoxContainer.new()
	said.custom_minimum_size.x = 380
	said.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	said.add_theme_constant_override("separation", 3)
	about.add_child(said)
	# (The first line of this beside the large name, not above it.)
	var level := Control.new()
	level.custom_minimum_size.y = 3
	said.add_child(level)
	_about = Label.new()
	_about.theme_type_variation = &"About"
	_about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	said.add_child(_about)
	var track_line := HBoxContainer.new()
	track_line.add_theme_constant_override("separation", 6)
	said.add_child(track_line)
	_track_name = Label.new()
	_track_name.theme_type_variation = &"TrackName"
	_track_name.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	track_line.add_child(_track_name)
	_track_about = Label.new()
	_track_about.theme_type_variation = &"Quiet"
	_track_about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_track_about.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	track_line.add_child(_track_about)
	_fixed_note = Label.new()
	_fixed_note.theme_type_variation = &"Note"
	_fixed_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	said.add_child(_fixed_note)

	# The air and the course: the time of day, the wind, the gates of a
	# track that is fitted to the map.
	var air := _card(middle, "Air and course")
	var weather := _flow(air)
	_time = _choice(_field(weather, "Time of day", 170))
	_time.name = "Time"
	for time in Daylight.TIMES:
		_time.add_item(Daylight.NAMES[time])
	_time.select(maxi(Daylight.TIMES.find(Settings.time), 0))
	_time.item_selected.connect(func(_i: int) -> void: _show_craft())
	_wind_label = Label.new()
	_wind = HSlider.new()
	_wind.name = "Wind"
	_wind.max_value = 60.0
	_wind.step = 1.0
	_wind.value = Settings.wind_kmh
	_wind.value_changed.connect(func(_v: float) -> void: _show_wind())
	_slider(_field(weather, "Wind:", 170, _wind_label), _wind)
	_from = _choice(_field(weather, "Wind from", 170))
	_from.name = "WindFrom"
	for point in COMPASS:
		_from.add_item("the " + point)
	_from.select(posmod(roundi(Settings.wind_from / 45.0), 8))
	_show_wind()
	var gates := _flow(air)
	_gate_size = _choice(_field(gates, "Gates: size", 200))
	_gate_size.name = "GateSize"
	for id in Tracks.GATE_SIZES:
		_gate_size.add_item(Tracks.GATE_SIZES[id][0])
	_gate_size.select(maxi(Tracks.GATE_SIZES.keys().find(Settings.gate_size), 0))
	_gate_style = _choice(_field(gates, "Gates: type", 200))
	_gate_style.name = "GateStyle"
	for id in Tracks.GATE_STYLES:
		_gate_style.add_item(Tracks.GATE_STYLES[id])
	_gate_style.select(maxi(Tracks.GATE_STYLES.keys().find(Settings.gate_style), 0))

	# Right: the craft, how it is controlled, the picture and the links out,
	# a card each. They scroll if the window is too low for them; Fly and
	# Two players stay in sight under them.
	_side = VBoxContainer.new()
	_side.add_theme_constant_override("separation", 4)
	_columns.add_child(_side)
	_side_scroll = ScrollContainer.new()
	_side_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_side_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_side.add_child(_side_scroll)
	_cards = VBoxContainer.new()
	_cards.add_theme_constant_override("separation", 12)
	_cards_room = _room(_cards)
	_cards.resized.connect(_share_bar)
	_cards.item_rect_changed.connect(_share_bar)
	_cards_room.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_side_scroll.add_child(_cards_room)

	var craft := _card(_cards, "Craft")
	_drone = _choice(_field(_row(craft), "Drone"), _sentence)
	_drone.name = "Drone"
	_drone.theme_type_variation = &"BigChoice"
	_drone.custom_minimum_size.y = 46
	for id in Settings.DRONES:
		_drone.add_item(Settings.DRONES[id])
	_drone.select(maxi(Settings.DRONES.keys().find(Settings.drone), 0))
	# A drone picked by hand is the pilot's choice from then on.
	_drone.item_selected.connect(func(_i: int) -> void:
		_own.erase("drone")
		_show_craft())
	_tilt_label = Label.new()
	_tilt = HSlider.new()
	_tilt.name = "Tilt"
	# One notch under 0 stands for "as the airframe has it".
	_tilt.min_value = -5.0
	_tilt.max_value = 80.0
	_tilt.step = 5.0
	_tilt.value = Settings.camera_tilt if Settings.camera_tilt >= 0.0 else -5.0
	_tilt.value_changed.connect(func(_v: float) -> void: _show_tilt())
	_slider(_field(_row(craft), "Camera tilt (J, K in flight):", 0, _tilt_label), _tilt)
	_tilt.custom_minimum_size.y = 26
	_show_tilt()
	var power := _row(craft)
	_battery = _choice(_field(power, "Battery"), _sentence)
	_battery.name = "Battery"
	for id in Settings.BATTERY_MODES:
		_battery.add_item(Settings.BATTERY_MODES[id])
	_battery.select(maxi(Settings.BATTERY_MODES.keys().find(Settings.battery), 0))
	# The pack, for the drone chosen: its own unless given (0).
	_battery_mah_label = Label.new()
	_battery_mah_label.mouse_filter = Control.MOUSE_FILTER_PASS
	_battery_mah_label.tooltip_text = "The pack's capacity. 0 is the airframe's own pack; give yours in mAh to fly with another."
	_battery_mah = SpinBox.new()
	_battery_mah.name = "Pack"
	_battery_mah.max_value = 100000.0
	_battery_mah.step = 50.0
	_battery_mah.suffix = "mAh"
	_battery_mah.value_changed.connect(func(_v: float) -> void: _show_battery_mah())
	_number(_field(power, "Pack:", 0, _battery_mah_label), _battery_mah)
	_drone.item_selected.connect(func(_i: int) -> void: _load_battery_mah())
	_load_battery_mah()
	# A tug and a glider on a line in place of the drone chosen: who the
	# pilot is; what tows, and the height it lets the glider go at.
	_tow = _choice(_field(_row(craft), "Tow flight (Tab changes craft)"))
	_tow.name = "Tow"
	_tow.tooltip_text = "A glider towed up by a towplane or a multirotor, one pilot here (two pilots: Two players), the built-in flight controller, no race course. Tab goes over to the other craft, F5 releases the line."
	for id in Settings.TOW_ROLES:
		_tow.add_item(Settings.TOW_ROLES[id])
	_tow.select(maxi(Settings.TOW_ROLES.keys().find(Settings.tow), 0))
	var towing := _row(craft)
	_tow_tug = _choice(_field(towing, "Tug"), _two_parts)
	_tow_tug.name = "Tug"
	for id in Settings.TOW_TUGS:
		_tow_tug.add_item(Settings.DRONES[id])
	_tow_tug.select(maxi(Settings.TOW_TUGS.find(Settings.tow_tug), 0))
	_tow_height = SpinBox.new()
	_tow_height.name = "ReleaseHeight"
	_tow_height.min_value = 30.0
	_tow_height.max_value = 600.0
	_tow_height.step = 10.0
	_tow_height.suffix = "m"
	_tow_height.value = Settings.tow_height
	_number(_field(towing, "Release height"), _tow_height)
	var show_tow := func(_i := 0) -> void:
		_tow_tug.disabled = _tow.selected == 0
		_tow_height.editable = _tow.selected != 0
		_show_craft()
	_tow.item_selected.connect(show_tow)
	_tow_tug.item_selected.connect(func(_i: int) -> void: _show_craft())
	show_tow.call()

	var control := _card(_cards, "Control")
	_controller = _choice(_field(_row(control), "Flight controller"))
	_controller.name = "Controller"
	for id in Settings.CONTROLLERS:
		_controller.add_item(Settings.CONTROLLER_NAMES[id])
	if not Settings.controller_available(Settings.controller):
		Settings.controller = "builtin"
	_controller.select(maxi(Settings.CONTROLLERS.find(Settings.controller), 0))
	_controller.item_selected.connect(func(_i: int) -> void: _show_curves_button())
	_drone.item_selected.connect(func(_i: int) -> void: _suit_controllers())
	var aids := _row(control)
	var gps_field := _field(aids, "GPS")
	_gps = _choice(gps_field, _sentence)
	_gps.name = "Gps"
	var gps_heading := gps_field.get_child(0) as Label
	gps_heading.mouse_filter = Control.MOUSE_FILTER_PASS
	gps_heading.tooltip_text = "For PX4, ArduPilot and Betaflight; the built-in controller flies without GPS"
	for id in Settings.GPS_KINDS:
		_gps.add_item(Settings.GPS_KINDS[id])
	_gps.select(maxi(Settings.GPS_KINDS.keys().find(Settings.gps), 0))
	_radio_layout = _choice(_field(aids, "Radio switches"), _sentence)
	_radio_layout.name = "RadioSwitches"
	for id in Settings.RADIO_LAYOUTS:
		_radio_layout.add_item(Settings.RADIO_LAYOUTS[id])
	_radio_layout.select(maxi(Settings.RADIO_LAYOUTS.keys().find(Settings.radio_layout), 0))
	_radio_layout.item_selected.connect(func(i: int) -> void: Settings.radio_layout = Settings.RADIO_LAYOUTS.keys()[i])

	# What is set once and left, on a card that is only an outline: how
	# much the picture costs (quality.gd), the window, how edges are smoothed
	# and at what resolution the world is drawn (picture.gd); the on-board
	# camera's picture to a ground station (video_feed.gd) and how far the
	# link reaches; the map server; the flight logs.
	var links := _card(_cards, "Picture and links", true)
	var seen := _row(links)
	var quality := _choice(_field(seen, "Quality"), _sentence)
	quality.name = "Quality"
	var levels: Array = Quality.CHOICES.keys()
	for key: String in levels:
		quality.add_item(Quality.CHOICES[key])
	quality.select(maxi(0, levels.find(Quality.saved())))
	quality.item_selected.connect(func(i: int) -> void:
		Quality.keep(levels[i])
		_craft.set_quality(levels[i]))
	var screen := _choice(_field(seen, "Screen"))
	screen.name = "Screen"
	screen.add_item("In a window")
	screen.add_item("Full screen")
	screen.select(1 if Quality.full_screen() else 0)
	screen.item_selected.connect(func(i: int) -> void:
		Quality.keep_full_screen(i == 1)
		Quality.fill(get_window(), i == 1))
	var sent := _row(links)
	var smoothing := _choice(_field(sent, "Smoothing"), _sentence)
	smoothing.name = "Smoothing"
	var choices: Array = Picture.CHOICES.keys()
	for key: String in choices:
		smoothing.add_item(Picture.CHOICES[key])
	smoothing.select(maxi(0, choices.find(Picture.saved())))
	smoothing.item_selected.connect(func(i: int) -> void: Picture.keep(choices[i]))
	var video := _choice(_field(sent, "Video to QGroundControl"), _sentence)
	video.name = "Video"
	video.add_item("Off")
	video.add_item("On: H.264 over UDP to 127.0.0.1:5600")
	video.select(1 if preload("res://video_feed.gd").saved_on() else 0)
	video.item_selected.connect(func(i: int) -> void: preload("res://video_feed.gd").keep_on(i == 1))
	var reach := _row(links)
	var radios := _choice(_field(reach, "Video range"), _two_parts)
	radios.name = "VideoRange"
	var presets: PackedStringArray = VideoLink.range_names()
	for preset in presets:
		radios.add_item(preset.left(1).to_upper() + preset.substr(1) + ", " + VideoLink.describe_range(preset))
	radios.select(maxi(0, presets.find(preload("res://video_feed.gd").saved_range())))
	radios.item_selected.connect(func(i: int) -> void: preload("res://video_feed.gd").keep_range(presets[i]))
	# What goes on through the flights: the citadel's map served to
	# QGroundControl. Beside the switch, while it serves, the address to give
	# it, to be marked and copied; under the row, only when there is one, the
	# reason it is not serving.
	var map_row := HBoxContainer.new()
	map_row.add_theme_constant_override("separation", 10)
	map_row.custom_minimum_size.y = Look.FIELD_HIGH
	_field(reach, "Map server for QGroundControl").add_child(map_row)
	_map_server = CheckButton.new()
	_map_server.name = "MapServer"
	_map_server.tooltip_text = "Serves the citadel drawn from above (scripts/qgc-map.sh draws it) as map tiles, for planning missions in QGroundControl: there choose the map provider CustomURL, type Custom, and give this address. It goes on while you fly, until switched off here. The same as scripts/qgc-map.sh serve."
	_map_server.button_pressed = MapServer.one().wanted
	_map_server.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_map_server.toggled.connect(func(on: bool) -> void:
		MapServer.keep_on(on)
		MapServer.one().turn(on)
		_show_map_server())
	map_row.add_child(_map_server)
	_map_state = Label.new()
	_map_state.theme_type_variation = &"Quiet"
	map_row.add_child(_map_state)
	_map_address = LineEdit.new()
	_map_address.editable = false
	_map_address.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_map_address.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# (As clear as the rest, though it cannot be written in.)
	_map_address.theme_type_variation = &"ReadField"
	map_row.add_child(_map_address)
	_map_said = Label.new()
	_map_said.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_map_said.theme_type_variation = &"Note"
	links.add_child(_map_said)
	MapServer.one().changed.connect(_show_map_server)
	_show_map_server()

	# Every flight from here is written down: how many there are and
	# where, and how many are kept.
	var logs := _row(links)
	logs.add_theme_constant_override("separation", 8)
	_logs_said = Label.new()
	_logs_said.theme_type_variation = &"Small"
	_logs_said.mouse_filter = Control.MOUSE_FILTER_PASS
	_logs_said.tooltip_text = "Every flight from this screen is written down as a CSV file, 100 rows a second, from its first arming. Full stop in flight marks a moment in it."
	var logs_where := LineEdit.new()
	logs_where.name = "LogsFolder"
	logs_where.editable = false
	logs_where.text = ProjectSettings.globalize_path(Settings.FLIGHTS_DIR)
	logs_where.tooltip_text = logs_where.text
	logs_where.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	logs_where.theme_type_variation = &"ReadField"
	logs.add_child(_logs_said)
	logs.add_child(logs_where)
	var logs_keep := _choice(logs, _kept)
	logs_keep.name = "LogsKept"
	logs_keep.theme_type_variation = &"SmallChoice"
	logs_keep.size_flags_horizontal = Control.SIZE_SHRINK_END
	logs_keep.custom_minimum_size = Vector2(204, 0)
	logs_keep.tooltip_text = "How many flight logs are kept: the newest so many, or so many megabytes of them, whichever is reached first. Older ones are deleted each time the start screen opens; never one you marked a moment in (full stop in flight), nor any other file in the folder."
	# (Its tooltip stays what it is: not the choice's own words.)
	_choices.erase(logs_keep)
	var keeps: Array = Settings.LOGS_KEEP.keys()
	for key: String in keeps:
		logs_keep.add_item(Settings.LOGS_KEEP[key][2])
	logs_keep.select(maxi(0, keeps.find(Settings.logs_keep)))
	logs_keep.item_selected.connect(func(i: int) -> void: Settings.logs_keep = keeps[i])
	_show_logs()
	# (Again shortly: the old ones are being deleted meanwhile.)
	var logs_again := Timer.new()
	logs_again.wait_time = 2.0
	logs_again.timeout.connect(_show_logs)
	add_child(logs_again)
	logs_again.start()

	# Under the cards and always in sight: Two players, and Fly, the one
	# orange thing on the screen.
	var go := HBoxContainer.new()
	go.add_theme_constant_override("separation", 12)
	_go_room = _room(go, 0)
	_side.add_child(_go_room)
	_two_button = Button.new()
	_two_button.name = "TwoPlayers"
	_two_button.text = "Two players"
	_two_button.theme_type_variation = &"SideButton"
	_two_button.custom_minimum_size = Vector2(176, 74)
	_two_button.pressed.connect(_open_versus)
	go.add_child(_two_button)
	_fly = Button.new()
	_fly.name = "Fly"
	_fly.theme_type_variation = &"FlyButton"
	_fly.custom_minimum_size.y = 74
	_fly.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_fly.pressed.connect(_start)
	go.add_child(_fly)
	# (Its words are two: "Fly", and the key that does the same.)
	var words := HBoxContainer.new()
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.add_theme_constant_override("separation", 16)
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fly.add_child(words)
	words.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var word := Label.new()
	word.text = "FLY"
	word.theme_type_variation = &"FlyWord"
	words.add_child(word)
	var key_cap := Label.new()
	key_cap.text = "ENTER"
	key_cap.theme_type_variation = &"KeyCap"
	key_cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	words.add_child(key_cap)

	# In the bar along the top, what opens a window of its own.
	_bar_buttons = HBoxContainer.new()
	_bar_buttons.add_theme_constant_override("separation", 12)
	_bar_buttons.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_bar.add_child(_bar_buttons)
	var setups_button := Button.new()
	setups_button.name = "Setups"
	setups_button.text = "Setups"
	setups_button.theme_type_variation = &"BarButton"
	setups_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	setups_button.pressed.connect(_open_setups)
	setups_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bar_buttons.add_child(setups_button)
	var pad_button := Button.new()
	pad_button.name = "ControllerMap"
	pad_button.text = "Controller map"
	pad_button.theme_type_variation = &"BarButton"
	pad_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pad_button.pressed.connect(_open_pad)
	pad_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bar_buttons.add_child(pad_button)
	_curves_button = Button.new()
	_curves_button.name = "StickCurves"
	_curves_button.theme_type_variation = &"BarButton"
	_curves_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_curves_button.pressed.connect(_open_curves)
	_curves_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bar_buttons.add_child(_curves_button)
	var recordings_button := Button.new()
	recordings_button.text = "Recordings"
	recordings_button.theme_type_variation = &"BarButton"
	recordings_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	recordings_button.pressed.connect(_show_recordings)
	recordings_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bar_buttons.add_child(recordings_button)
	# The row is as wide as the right column, also where that is narrower
	# than the buttons like to be: each then gives up a little of its
	# padding, in proportion, and none its words.
	_share_bar()
	for choice in _choices:
		if choice.selected >= 0:
			choice.tooltip_text = choice.get_item_text(choice.selected)

	_wanted_track = Settings.track
	_find_maps()
	resized.connect(_fit)
	_fit()
	_list.grab_focus()


## Whether the command line `args` asks for two players on one tow line
## (`--tow=two`): that is flown on the split screen, as every two-player
## flight is.
static func _asks_tow_two(args: PackedStringArray) -> bool:
	for arg in args:
		if arg == "--tow=two" or arg.begins_with("--tow=two,"):
			return true
	return false


## `inner` with the room its cards' shadows need round it (and a focus
## ring at a column's edge): `SHADOW_ROOM` left and right, `top` and
## `bottom` above and under.
func _room(inner: Control, top := Look.SHADOW_ROOM, bottom := Look.SHADOW_ROOM) -> MarginContainer:
	var room := MarginContainer.new()
	room.add_theme_constant_override("margin_left", Look.SHADOW_ROOM)
	room.add_theme_constant_override("margin_right", Look.SHADOW_ROOM)
	room.add_theme_constant_override("margin_top", top)
	room.add_theme_constant_override("margin_bottom", bottom)
	room.add_child(inner)
	return room


## A card in `parent` under its title (`quiet`: only an outline): what goes
## on it is put in the box returned.
func _card(parent: Control, title: String, quiet := false) -> VBoxContainer:
	var card := PanelContainer.new()
	card.theme_type_variation = &"QuietCard" if quiet else &"Card"
	parent.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	card.add_child(box)
	var label := Label.new()
	label.text = title
	label.uppercase = true
	label.theme_type_variation = &"CardTitle"
	box.add_child(label)
	return box


## A row of fields side by side on a card, each as wide as the others.
func _row(card: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	card.add_child(row)
	return row


## As `_row`, but those there is no room for go on a line under it.
func _flow(card: Control) -> HFlowContainer:
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 12)
	row.add_theme_constant_override("v_separation", 8)
	card.add_child(row)
	return row


## A field in `row`: its label (`title`, and after it in ink `value`, what
## the field stands at) over the control that is then put in the box
## returned. Never narrower than `least`.
func _field(row: Control, title: String, least := 0.0, value: Label = null) -> VBoxContainer:
	var field := VBoxContainer.new()
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.custom_minimum_size.x = least
	field.add_theme_constant_override("separation", 4)
	row.add_child(field)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 5)
	if title != "":
		var label := Label.new()
		label.text = title
		label.theme_type_variation = &"FieldLabel"
		if value == null:
			label.clip_text = true
			label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			field.add_child(label)
			line.free()
			return field
		line.add_child(label)
	field.add_child(line)
	value.theme_type_variation = &"FieldValue" if title != "" else &"FieldLabel"
	value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value.clip_text = true
	value.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	line.add_child(value)
	return field


## While `control` is shut, its field's label is as faint as it is.
func _dims(control: Control) -> void:
	var label := control.get_parent().get_child(0) as Control
	control.draw.connect(func() -> void:
		var shut: bool = control.get("disabled") if control is BaseButton else not control.get("editable")
		label.modulate.a = Look.OFF if shut else 1.0)


## A slider, a number field: into its `field`, as high as a drop-down.
func _slider(field: Control, slider: Slider) -> void:
	slider.custom_minimum_size.y = Look.FIELD_HIGH
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.add_child(slider)
	_dims(slider)


func _number(field: Control, number: SpinBox) -> void:
	number.custom_minimum_size.y = Look.FIELD_HIGH
	number.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.add_child(number)
	_dims(number)


## A drop-down in a field: as wide as the field. With `short`, the field
## shows only the short of what is chosen (`short` of the item's words: its
## name, without the sentence after it); the whole is in its list, and as a
## tooltip. What is kept of the choice is its place in the list, as ever.
func _choice(column: Control, short := Callable()) -> OptionButton:
	var choice := OptionButton.new()
	choice.fit_to_longest_item = false
	choice.clip_text = true
	choice.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	choice.custom_minimum_size = Vector2(120, Look.FIELD_HIGH)
	choice.item_selected.connect(func(i: int) -> void: choice.tooltip_text = choice.get_item_text(i))
	column.add_child(choice)
	_choices.append(choice)
	_dims(choice)
	if short.is_valid():
		choice.item_selected.connect(func(i: int) -> void: choice.text = short.call(choice.get_item_text(i)))
		# (And however else it came to be chosen: a lesson's, a setup's.)
		choice.draw.connect(func() -> void:
			if choice.selected >= 0 and choice.text != short.call(choice.get_item_text(choice.selected)):
				choice.set_deferred(&"text", short.call(choice.get_item_text(choice.selected))))
	return choice


## The short of a choice's words: up to its first colon or bracket.
static func _sentence(text: String) -> String:
	var cut := text.length()
	for mark: String in [": ", " ("]:
		var at := text.find(mark)
		if at > 0:
			cut = mini(cut, at)
	return text.left(cut)


## Its first two parts: "Stock, 500 mW" of "Stock, 500 mW, stock antennas".
static func _two_parts(text: String) -> String:
	return ", ".join(text.split(", ").slice(0, 2))


## Of "Keep the newest 200 or 500 MB": "Newest 200 or 500 MB".
static func _kept(text: String) -> String:
	var rest := _sentence(text.trim_prefix("Keep ").trim_prefix("the "))
	return rest.left(1).to_upper() + rest.substr(1)


## What a control added anywhere under the start screen (in a dialog too)
## needs beyond the Theme.
func _dress(node: Node) -> void:
	if is_ancestor_of(node):
		Look.dress(node)


## Lay the bar's buttons out so that the first one's left edge is on the
## Craft card's and the last one's right edge on the bar's: the row as wide
## as the cards are, the buttons sharing it by what each has to say (the
## stick curves' words change), with less padding where the column is
## narrower than they like. With more to say than fits even so, or in a
## narrow window (the cards under the picture), the row is as wide as it
## likes.
func _share_bar() -> void:
	if _bar_buttons == null or _cards == null:
		return
	var buttons := _bar_buttons.get_children()
	var letters := PackedFloat32Array()
	var said := 0.0
	for button: Button in buttons:
		var wide := button.get_theme_font("font").get_string_size(button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, button.get_theme_font_size("font_size")).x
		letters.append(ceilf(wide))
		said += ceilf(wide)
	var room := 0.0
	if not _narrow and _cards.is_visible_in_tree() and _cards.size.x > 0.0:
		room = roundf(_bar.global_position.x + _bar.size.x - _cards.global_position.x)
	var gaps := BAR_GAP * (buttons.size() - 1)
	var pad := BAR_PAD
	if room > 0.0:
		pad = clampf(floorf((room - said - gaps) / (2.0 * buttons.size())), BAR_PAD_LEAST, BAR_PAD)
	for k in buttons.size():
		var button: Button = buttons[k]
		for state: String in ["normal", "hover", "pressed", "disabled"]:
			var box: StyleBox = theme.get_stylebox(state, "BarButton").duplicate()
			box.content_margin_left = pad
			box.content_margin_right = pad
			button.add_theme_stylebox_override(state, box)
		button.size_flags_stretch_ratio = letters[k] + 2.0 * pad
	var wanted := room if said + gaps + 2.0 * pad * buttons.size() <= room else 0.0
	if not is_equal_approx(_bar_buttons.custom_minimum_size.x, wanted):
		_bar_buttons.custom_minimum_size.x = wanted


## The columns for the window as wide as it is (in the screen's own
## measure, after "( and )"): the outer two narrower in a narrower window;
## in one too narrow for three, the right column's cards go under the
## picture, all of that scrolls, and Fly is a bar along the bottom.
func _fit() -> void:
	var wide := size.x
	if _columns == null or wide <= 0.0:
		return
	var narrow := wide < NARROW
	_left_room.custom_minimum_size.x = roundf(clampf(0.19 * wide, 250.0, 320.0)) + 2.0 * Look.SHADOW_ROOM
	_side.custom_minimum_size.x = roundf(clampf(0.36 * wide, 460.0, 548.0)) + 2.0 * Look.SHADOW_ROOM
	if narrow != _narrow:
		_narrow = narrow
		var held := get_viewport().gui_get_focus_owner()
		_cards.reparent(_mid_stack if narrow else _cards_room, false)
		_go_room.reparent(_page if narrow else _side, false)
		_side.visible = not narrow
		_mid_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if narrow else ScrollContainer.SCROLL_MODE_DISABLED
		_mid_scroll.clip_contents = narrow
		if held != null and is_ancestor_of(held):
			held.grab_focus.call_deferred()
	_hint.text = "" if narrow else (HINT if wide >= HINT_ROOM else HINT_SHORT)
	(_hint_below.get_parent() as Control).visible = narrow
	_print.custom_minimum_size.y = roundf(0.5 * (wide - _left_room.custom_minimum_size.x - 56.0)) if narrow else PRINT_LEAST


## The two lists as tall as their rows where the column has room for both:
## the maps' card then ends under its last row and the tracks' takes the
## rest. Where it has not, the maps keep at least half and both scroll.
func _size_lists() -> void:
	if _list == null or _track_list == null:
		return
	var room := _left.size.y - 16.0
	for list: ItemList in [_list, _track_list]:
		var card := list.get_parent().get_parent() as PanelContainer
		room -= card.get_theme_stylebox("panel").get_minimum_size().y + (list.get_parent().get_child(0) as Control).get_combined_minimum_size().y + 8.0
	var maps := _list.item_count * Look.MAP_ROW
	var tracks := _track_list.item_count * Look.TRACK_ROW
	var mine := maps
	if maps + tracks > room:
		mine = clampf(room - tracks, minf(maps, 0.5 * room), maps)
	_list.custom_minimum_size.y = maxf(floorf(mine), 0.0)


## What is said at the right end of a list's rows, small: `notes`, one for
## each row ("" for none).
func _draw_notes(list: ItemList, notes: Array[String]) -> void:
	var font := list.get_theme_default_font()
	var size := 13
	for row in mini(list.item_count, notes.size()):
		if notes[row] == "":
			continue
		var rect := list.get_item_rect(row)
		# (Where the row is drawn: the list may have been scrolled.)
		rect.position.y -= list.get_v_scroll_bar().value
		var colour := Color(Look.SELECTED_INK, 0.78) if list.is_selected(row) else Look.QUIET
		# Where the row's own words end: in a narrow list only the last part
		# of the note is said ("10 gates" of "medium · 10 gates"), or none.
		var taken := list.get_theme_font("font").get_string_size(list.get_item_text(row), HORIZONTAL_ALIGNMENT_LEFT, -1, list.get_theme_font_size("font_size")).x
		taken += 16.0 + (list.fixed_icon_size.x + 10.0 if list.get_item_icon(row) != null else 0.0)
		for note: String in [notes[row], notes[row].get_slice(" · ", notes[row].get_slice_count(" · ") - 1)]:
			var wide := font.get_string_size(note, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
			if taken + wide + 10.0 > rect.size.x:
				continue
			var line := rect.position.y + 0.5 * (rect.size.y + font.get_ascent(size) - font.get_descent(size))
			list.draw_string(font, Vector2(rect.end.x - wide - 10.0, line), note, HORIZONTAL_ALIGNMENT_LEFT, -1, size, colour)
			break


## How many flight logs there are and how much room they take.
func _show_logs() -> void:
	var there: Vector2i = Drone.flight_logs_in(ProjectSettings.globalize_path(Settings.FLIGHTS_DIR))
	var text := "%d flight log%s, %d MB, in" % [there.x, "" if there.x == 1 else "s", there.y]
	if _logs_said.text != text:
		_logs_said.text = text


## How the map server stands: its address while it serves; else, if it is
## switched on, why it does not.
func _show_map_server() -> void:
	var server := MapServer.one()
	var serving: bool = server.state == MapServer.State.RUNNING
	_map_address.visible = serving
	_map_state.visible = not serving
	_map_state.text = "On" if server.wanted else "Off"
	_map_address.text = server.address()
	_map_address.tooltip_text = server.said() if serving else ""
	_map_said.visible = server.wanted and not serving
	_map_said.text = server.said()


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
		_battery_mah_label.text = "your own (0: its %d mAh)" % roundi(own)
	else:
		Settings.battery_mah.erase(id)
		_battery_mah_label.text = "its own, %d mAh" % roundi(own)


## A dialog's title.
func _heading(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.theme_type_variation = &"DialogTitle"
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
		if path == Settings.map:
			chosen = _maps.size() - 1
	# And the demo level of each scenery pack converted from Fab.
	for found: Array in FabMap.levels():
		_maps.append(found[1])
		_pack_names[found[1]] = "Pack: " + found[0]
		if found[1] == Settings.map:
			chosen = _maps.size() - 1
	if not _maps.is_empty():
		_school_open = _is_lesson(chosen)
		_fill_maps(chosen)
		_show_map()


## Whether the map at `at` of `_maps` is a lesson of the flying school.
func _is_lesson(at: int) -> bool:
	return not _maps[at].begins_with(FabMap.PACKS_DIR) and School.find(_maps[at].get_file().get_basename()) >= 0


## The map list's rows, the one for the map at `chosen` of `_maps` picked:
## every map with its small picture, then one row for the flying school,
## and under that, only while the school is open, its lessons.
func _fill_maps(chosen: int) -> void:
	_list.clear()
	_rows.clear()
	_map_notes.clear()
	var lessons: Array[int] = []
	for at in _maps.size():
		if _is_lesson(at):
			lessons.append(at)
		else:
			_add_map_row(at)
	if not lessons.is_empty():
		_rows.append(SCHOOL_ROW)
		_map_notes.append("hide ‹" if _school_open else "%d lessons ›" % lessons.size())
		_list.add_item("School", _small_picture(lessons[0]))
		_list.set_item_custom_fg_color(_list.item_count - 1, Look.QUIET)
		_list.set_item_tooltip(_list.item_count - 1, "The flying school: %d lessons, from the first hover to the drills" % lessons.size())
		for at in lessons if _school_open else []:
			_add_map_row(at)
	var row := _rows.find(chosen)
	if row >= 0:
		_list.select(row)
		_list.ensure_current_is_visible()
	_size_lists()


func _add_map_row(at: int) -> void:
	var said: String = _pack_names.get(_maps[at], _maps[at].get_file().get_basename().capitalize())
	_rows.append(at)
	_map_notes.append("")
	_list.add_item(said.trim_prefix("School ") if _is_lesson(at) else said, _small_picture(at))


## The picture of the map at `at` for its row in the list (the same file
## as the large one, drawn small); a plain patch where there is none.
func _small_picture(at: int) -> Texture2D:
	var picture := MAPS_DIR + "thumbs/" + _maps[at].get_file().get_basename() + ".jpg"
	if not _maps[at].begins_with(FabMap.PACKS_DIR) and ResourceLoader.exists(picture):
		return load(picture)
	# A pack's picture lies in the pack's own folder, a plain file: read
	# once, and kept small.
	if _maps[at].begins_with(FabMap.PACKS_DIR):
		if not _pack_pictures.has(_maps[at]):
			var file := ProjectSettings.globalize_path(_maps[at].get_base_dir().path_join(FabMap.THUMB))
			var image := Image.load_from_file(file) if FileAccess.file_exists(file) else null
			if image != null:
				image.resize(120, 68, Image.INTERPOLATE_BILINEAR)
			_pack_pictures[_maps[at]] = ImageTexture.create_from_image(image) if image else null
		if _pack_pictures[_maps[at]] != null:
			return _pack_pictures[_maps[at]]
	if _no_picture == null:
		var patch := Image.create(16, 9, false, Image.FORMAT_RGB8)
		patch.fill(Look.LINE)
		_no_picture = ImageTexture.create_from_image(patch)
	return _no_picture


## The place in `_maps` of the map picked in the list; -1 with none
## picked, `SCHOOL_ROW` on the school's row.
func _picked_map() -> int:
	var picked := _list.get_selected_items() if _list else PackedInt32Array()
	if picked.is_empty() or picked[0] >= _rows.size():
		return -1
	return _rows[picked[0]]


## Pick the map `path` (as `Settings.map` has it) as if in the list, the
## school opened for a lesson of it. False if there is no such map.
func choose_map(path: String) -> bool:
	var at := _maps.find(path)
	if at < 0:
		return false
	if _is_lesson(at) != _school_open or _rows.find(at) < 0:
		_school_open = _is_lesson(at)
		_fill_maps(at)
	_list.select(_rows.find(at))
	_list.ensure_current_is_visible()
	_show_map()
	return true


## The school's row was picked: open it on the lesson last shown (the
## first, if none was), or shut it and go to the map above its row.
func _fold_school() -> void:
	if _picked_map() != SCHOOL_ROW:
		return
	var header := _rows.find(SCHOOL_ROW)
	var chosen := -1
	if _school_open and header > 0:
		chosen = _rows[header - 1]
	else:
		chosen = _lesson
		for at in _maps.size() if chosen < 0 else 0:
			if _is_lesson(at):
				chosen = at
				break
	_school_open = _is_lesson(chosen)
	_fill_maps(chosen)
	_show_map()


func _show_map() -> void:
	var at := _picked_map()
	if at == SCHOOL_ROW:
		# (Not from inside the list's own handling of the click or the key.)
		_fold_school.call_deferred()
		return
	if at < 0:
		return
	var picked := PackedInt32Array([at])
	var id := _maps[picked[0]].get_file().get_basename()
	_map_name.text = _pack_names.get(_maps[at], id.capitalize())
	if _is_lesson(at):
		_lesson = at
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
	_track_notes.clear()
	if school >= 0:
		_tracks.append("classic")
		_track_list.add_item("The lesson")
		_track_notes.append("")
	else:
		_tracks.append("")
		_track_list.add_item("No track: free flight")
		_track_notes.append("")
		if CLASSIC.has(id):
			_tracks.append("classic")
			_track_list.add_item("Classic course")
			# (How many gates it has is in what is said of it.)
			var gates := RegEx.create_from_string("(\\d+) gates").search(CLASSIC[id])
			_track_notes.append(gates.get_string() if gates else "")
		for variant: Dictionary in Tracks.VARIANTS:
			_tracks.append(variant["id"])
			_track_list.add_item(variant["name"])
			_track_notes.append("%s · %d gates" % [String(variant["level"]).to_lower(), variant["gates"]])
	_track_list.select(maxi(_tracks.find(_wanted_track), 0))
	_size_lists()
	_fix_for(school)
	_two_button.disabled = school >= 0
	_two_button.tooltip_text = "The flying school is for one pilot" if school >= 0 else "Two pilots, the screen split side by side: a gamepad or radio each, or the keyboard for one of them, with the built-in flight controller. Opens the choices: each for themselves, a race head to head, a deathmatch or a chase; player 2's drone and controller."
	_show_track()
	_show_craft()


## The craft over the map's picture: the drone chosen, or in a tow flight
## the tug with the glider behind it (a lesson of the school is flown with
## the drone alone), lit for the time of day chosen. Called from choices
## made while the screen is still being put together, too: then not yet.
func _show_craft() -> void:
	var at := _picked_map()
	if _craft == null or _tow_tug == null or at < 0:
		return
	var id := _maps[at].get_file().get_basename()
	var key: String = Settings.DRONES.keys()[_drone.selected]
	var names: Array[String] = [key]
	# What the list says of it, without what comes after its colon.
	var said := String(Settings.DRONES[key]).get_slice(":", 0)
	if _tow.selected != 0 and School.find(id) < 0:
		var tug: String = Settings.TOW_TUGS[_tow_tug.selected]
		names = [tug, "glider"]
		said = String(Settings.DRONES[tug]).get_slice(",", 0) + ", towing the glider"
	_craft.show_craft(names, said)
	# The citadel by night is night whatever is chosen; else the time
	# chosen, and as the map has it is taken for day.
	var time: String = Daylight.TIMES[_time.selected]
	var look := "day"
	if id == "citadel_v2_night":
		look = "night"
	elif time == "morning" or time == "golden":
		look = "warm"
	elif time == "dusk":
		look = "dusk"
	_craft.set_look(look)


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
	var at := _picked_map()
	var id := _maps[at].get_file().get_basename() if at >= 0 else ""
	# Its name, as the list has it (of "No track: free flight", "No track").
	_track_name.text = (_track_list.get_item_text(picked[0]).get_slice(":", 0) + ".") if not picked.is_empty() else ""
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

const VERSUS_TOW := "Tow: one tows, one is towed"
const PAD_FUNCTIONS := ["Throttle", "Roll", "Pitch", "Yaw"]
const PAD_ARM_KINDS := ["the keyboard only (Space)", "a switch that reports as a button", "a push button: press to arm, press to disarm",
	"a switch on an axis (a radio's channel)", "a switch on an axis, armed on its low side"]
const PAD_HOLD_KINDS := ["the keyboard only (C)", "a switch on an axis (a radio's channel)", "a switch on an axis, held on its low side"]


## The dialog's mapping: player 1's, or player 2's.
func _pad_input() -> Dictionary:
	return Settings.input2 if _pad_seat == 2 else Settings.input


func _set_pad_input(map: Dictionary) -> void:
	if _pad_seat == 2:
		Settings.input2 = map
	else:
		Settings.input = map


func _open_pad(seat := 1) -> void:
	_pad_seat = seat
	if _pad == null:
		_pad = ClassDB.instantiate("Drone")
		_pad.read_devices()
	Settings.apply_input(_pad, seat)
	if _pad_dialog == null:
		_pad_dialog = PopupPanel.new()
		add_child(_pad_dialog)
		_modal(_pad_dialog)
		# (On a low screen the page scrolls rather than run off it: `_fit_pad`.)
		# Its last row of buttons stays in sight under it.
		var whole := VBoxContainer.new()
		whole.add_theme_constant_override("separation", 8)
		_pad_dialog.add_child(whole)
		_pad_scroll = ScrollContainer.new()
		_pad_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		whole.add_child(_pad_scroll)
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 6)
		box.custom_minimum_size.x = 640
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_pad_scroll.add_child(box)
		_pad_title = _heading("")
		box.add_child(_pad_title)
		_pad_device = OptionButton.new()
		_pad_device.item_selected.connect(func(_i: int) -> void: _pad_changed())
		box.add_child(_pad_device)
		# Which flight controller's receiver: only that board is touched.
		_pad_board = OptionButton.new()
		_pad_board.fit_to_longest_item = false
		_pad_board.clip_text = true
		_pad_board.item_selected.connect(func(_i: int) -> void: _pad_changed())
		box.add_child(_pad_board)
		_pad_reading = Label.new()
		_pad_reading.modulate = Look.FAINT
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
			label.modulate = Look.FAINT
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
		# (White, so that its `modulate` is its colour: `_process`.)
		_pad_armed.add_theme_color_override("font_color", Color.WHITE)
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
		_pad_held.add_theme_color_override("font_color", Color.WHITE)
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
		# The sticks' ends, centres and play, found by moving them: kept
		# for the device, whatever the mapping.
		var cal_row := HBoxContainer.new()
		cal_row.add_theme_constant_override("separation", 10)
		box.add_child(cal_row)
		var cal_label := Label.new()
		cal_label.text = "Sticks"
		cal_row.add_child(cal_label)
		_pad_calibrate = Button.new()
		_pad_calibrate.text = "Calibrate"
		_pad_calibrate.tooltip_text = "Finds where each stick ends, where it rests and how much it wobbles there, and reads the device by that from then on, before any mapping. Kept for this device. A device never calibrated is read exactly as it reports."
		_pad_calibrate.pressed.connect(_calibrate)
		cal_row.add_child(_pad_calibrate)
		var cal_reset := Button.new()
		cal_reset.text = "Reset"
		cal_reset.tooltip_text = "Forget this device's calibration: it is read exactly as it reports again."
		cal_reset.pressed.connect(_uncalibrate)
		cal_row.add_child(cal_reset)
		_pad_calibrated = Label.new()
		_pad_calibrated.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_pad_calibrated.clip_text = true
		_pad_calibrated.mouse_filter = Control.MOUSE_FILTER_PASS
		_pad_calibrated.modulate = Look.FAINT
		cal_row.add_child(_pad_calibrated)
		_pad_hint = Label.new()
		_pad_hint.custom_minimum_size.y = 46
		_pad_hint.theme_type_variation = &"Note"
		_pad_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(_pad_hint)
		_pad_raw = Label.new()
		_pad_raw.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_pad_raw.add_theme_font_size_override("font_size", 14)
		_pad_raw.custom_minimum_size.y = 64
		box.add_child(_pad_raw)
		var buttons := HBoxContainer.new()
		buttons.add_theme_constant_override("separation", 10)
		whole.add_child(buttons)
		var stock := Button.new()
		stock.text = "Back to the usual"
		stock.pressed.connect(func() -> void:
			_set_pad_input(Settings.STOCK_INPUT.duplicate(true))
			_fill_pad())
		buttons.add_child(stock)
		var done := Button.new()
		done.text = "Done"
		done.pressed.connect(func() -> void:
			_pad_dialog.hide()
			Settings.save())
		buttons.add_child(done)
	_pad_title.text = "Player 2's gamepad or radio (another than player 1's)" if seat == 2 else "The gamepad or radio flown with"
	_fill_pad()
	_pad_dialog.popup_centered()
	_fit_pad()


## The dialog's controls from the mapping (`_pad_input`).
func _fill_pad() -> void:
	_pad_device.clear()
	_pad_device.add_item("Whichever you move first (a radio before a gamepad)")
	var names: PackedStringArray = Settings.stick_devices(_pad)
	var chosen := String(_pad_input()["device"])
	if chosen != "" and not names.has(chosen):
		names.append(chosen)
	for device in names:
		_pad_device.add_item(device)
	_pad_device.select(maxi(names.find(chosen) + 1, 0))
	_pad_custom.set_pressed_no_signal(bool(_pad_input()["custom"]))
	for k in 4:
		_pad_axis[k].set_value_no_signal(int(_pad_input()["axes"][k]) + 1)
		_pad_turned[k].set_pressed_no_signal(int(_pad_input()["inverted"][k]) != 0)
	_pad_arm_kind.select(clampi(int(_pad_input()["arm_kind"]), 0, PAD_ARM_KINDS.size() - 1))
	_pad_arm_index.set_value_no_signal(int(_pad_input()["arm_index"]) + 1)
	_pad_reset.set_value_no_signal(int(_pad_input()["reset_button"]) + 1)
	_pad_hold_kind.select(clampi(int(_pad_input()["hold_kind"]), 0, PAD_HOLD_KINDS.size() - 1))
	_pad_hold_index.set_value_no_signal(int(_pad_input()["hold_index"]) + 1)
	_pad_deadzone.set_value_no_signal(float(_pad_input()["deadzone"]))
	_cal_on = false
	_fill_boards()
	_pad_changed()


## The controller page as tall as what is on it, or as the screen has room
## for: then it scrolls. Twice, a frame apart: its long lines are broken to
## its width only once it has one.
func _fit_pad() -> void:
	var page := _pad_scroll.get_child(0) as Control
	for again in 2:
		var wanted := page.get_combined_minimum_size()
		var room := get_window().get_visible_rect().size.y - 110.0
		_pad_scroll.custom_minimum_size = Vector2(wanted.x + 14.0, minf(wanted.y, room))
		_pad_dialog.reset_size()
		if _pad_dialog.visible:
			_pad_dialog.move_to_center()
		await get_tree().process_frame
		await get_tree().process_frame
		if not is_instance_valid(_pad_dialog):
			return


## The flight controllers whose receiver can be chosen, the one remembered
## (by its serial number, wherever it is plugged in) picked; with none
## remembered, the first, which is then the one.
func _fill_boards() -> void:
	var known: PackedStringArray = Drone.list_receiver_boards()
	var chosen := String(_pad_input()["receiver_board"])
	_pad_board.clear()
	var pick := -1
	for i in range(0, known.size() - 1, 2):
		_pad_board.add_item("Board: " + known[i + 1])
		_pad_board.set_item_metadata(_pad_board.item_count - 1, known[i])
		if known[i] == chosen:
			pick = _pad_board.item_count - 1
	if pick < 0 and chosen != "":
		_pad_board.add_item("Board not plugged in: " + chosen)
		_pad_board.set_item_metadata(_pad_board.item_count - 1, chosen)
		pick = _pad_board.item_count - 1
	if _pad_board.item_count == 0:
		_pad_board.add_item("No Betaflight flight controller is plugged in")
		_pad_board.set_item_metadata(0, "")
	_pad_board.select(maxi(pick, 0))
	_pad_board.tooltip_text = "Only this board is opened and put into passthrough to its receiver (until it is next powered up), and only while the receiver is the device chosen here. It is remembered by its serial number, not by its port."


## The mapping from the dialog's controls, and on to the device reader.
func _pad_changed() -> void:
	var custom := _pad_custom.button_pressed
	var axes: Array = []
	var inverted: Array = []
	for k in 4:
		axes.append(int(_pad_axis[k].value) - 1)
		inverted.append(1 if _pad_turned[k].button_pressed else 0)
		_pad_axis[k].editable = custom
		_pad_turned[k].disabled = not custom
	var device := "" if _pad_device.selected <= 0 else _pad_device.get_item_text(_pad_device.selected)
	# The board is the pilot's choice only with the receiver chosen: what
	# was remembered stays otherwise.
	if _pad_board.visible != (device == Settings.RECEIVER):
		_pad_board.visible = device == Settings.RECEIVER
		_fit_pad()
	var board := String(_pad_input()["receiver_board"])
	if _pad_board.visible and _pad_board.selected >= 0:
		board = String(_pad_board.get_item_metadata(_pad_board.selected))
	_set_pad_input({
		"device": device, "receiver_board": board,
		"custom": custom, "axes": axes, "inverted": inverted, "deadzone": _pad_deadzone.value,
		"arm_kind": _pad_arm_kind.selected, "arm_index": int(_pad_arm_index.value) - 1,
		"reset_button": int(_pad_reset.value) - 1,
		"hold_kind": _pad_hold_kind.selected, "hold_index": int(_pad_hold_index.value) - 1,
	})
	_pad_arm_kind.disabled = not custom
	_pad_arm_index.editable = custom and _pad_arm_kind.selected > 0
	_pad_reset.editable = custom
	_pad_hold_kind.disabled = not custom
	_pad_hold_index.editable = custom and _pad_hold_kind.selected > 0
	_pad_deadzone.editable = custom
	Settings.apply_input(_pad, _pad_seat)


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
	Settings.feed_joypads(_pad, 0, _pad_seat)
	var device: String = _pad.get_stick_device()
	_pad_reading.text = ("Reading: " + device) if device != "" else "None is being read, so the keyboard flies. Move a stick of yours or choose it above (one that only lies there is left alone). A radio must be on, its USB mode joystick; a receiver on a flight controller is chosen above."
	var axes: PackedFloat32Array = _pad.get_raw_axes()
	var buttons: int = _pad.get_raw_buttons()
	var said := "The device says: axes  "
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
	_pad_armed.modulate = Look.ALERT
	_pad_held.text = "THROTTLE HOLD ON" if _pad.get_throttle_hold() else ""
	_pad_held.modulate = Look.WARN
	_show_calibration(device)
	if _cal_on:
		_finding = ""
		_calibrating(device, axes)
		return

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


## The device whose calibration the buttons are about: the one being read,
## or before there is one, the one chosen.
func _calibration_device(reading: String) -> String:
	if reading != "":
		return Settings.calibration_name(reading)
	return "" if _pad_device.selected <= 0 else _pad_device.get_item_text(_pad_device.selected)


## Whether the device is calibrated, and with what.
func _show_calibration(reading: String) -> void:
	var device := _calibration_device(reading)
	var text := "read as the device reports (not calibrated)"
	var detail := ""
	if Settings.calibrations.has(device):
		var values: PackedFloat32Array = Settings.calibrations[device]
		var axes := PackedStringArray()
		for i in range(0, values.size() - 3, 4):
			if values[i] != -1.0 or values[i + 1] != 0.0 or values[i + 2] != 1.0 or values[i + 3] != 0.0:
				axes.append(str(i / 4 + 1))
				detail += "axis %d: ends %+.3f and %+.3f, centre %+.3f, play %.3f\n" % [i / 4 + 1, values[i], values[i + 2], values[i + 1], values[i + 3]]
		text = "calibrated: axes " + ", ".join(axes)
	_pad_calibrate.text = "Cancel" if _cal_on else "Calibrate"
	if _pad_calibrated.text != text:
		_pad_calibrated.text = text
		_pad_calibrated.tooltip_text = detail.strip_edges()


## "Calibrate": begin watching the sticks (`_calibrating`), or give it up.
func _calibrate() -> void:
	_cal_on = not _cal_on
	_cal_device = ""
	_cal_since = Time.get_ticks_msec()


## "Reset": the device is read as it reports again.
func _uncalibrate() -> void:
	_cal_on = false
	var device := _calibration_device(_pad.get_stick_device())
	if device != "":
		Settings.calibrations.erase(device)
		_pad.set_calibration(device, PackedFloat32Array())


## How long the sticks must lie still, let go, for their rest to be read,
## ms; how far an axis may wander meanwhile; and when the wait is given up.
const CAL_STILL_MS := 1500
const CAL_STILL := 0.03
const CAL_GIVE_UP_MS := 40000


## While calibrating, every frame: `axes` as the device reports them. The
## least and the most each has said are its ends; once at least one has
## travelled far and all have lain still for a moment, where they lie is
## their rest, and the calibration is made of that (`Settings.calibration_from`),
## kept under the device's name and used at once.
func _calibrating(reading: String, axes: PackedFloat32Array) -> void:
	var now := Time.get_ticks_msec()
	var left := (CAL_GIVE_UP_MS - (now - _cal_since)) / 1000.0
	if left <= 0.0:
		_cal_on = false
		return
	var device := Settings.calibration_name(reading)
	if device == "" or axes.is_empty():
		_pad_hint.text = "Move a stick of the device to calibrate, so that it is the one read.  (%d s)" % ceili(left)
		return
	if device != _cal_device or axes.size() != _cal_low.size():
		_cal_device = device
		_cal_low = axes.duplicate()
		_cal_high = axes.duplicate()
		_cal_still_since = now
		_cal_still_low = axes.duplicate()
		_cal_still_high = axes.duplicate()
	var far := false
	var still := true
	for i in axes.size():
		_cal_low[i] = minf(_cal_low[i], axes[i])
		_cal_high[i] = maxf(_cal_high[i], axes[i])
		far = far or _cal_high[i] - _cal_low[i] >= Settings.CALIBRATION_MIN_TRAVEL
		_cal_still_low[i] = minf(_cal_still_low[i], axes[i])
		_cal_still_high[i] = maxf(_cal_still_high[i], axes[i])
		still = still and _cal_still_high[i] - _cal_still_low[i] <= CAL_STILL
	if not still:
		_cal_still_since = now
		_cal_still_low = axes.duplicate()
		_cal_still_high = axes.duplicate()
	_pad_hint.text = "Move both sticks through their full range, round the edges a few times, then let go of them (a throttle stick that does not spring back: leave it at the bottom). It is read when they lie still.  (%d s)" % ceili(left)
	if not far or now - _cal_still_since < CAL_STILL_MS:
		return
	var rests := PackedFloat32Array()
	var wobbles := PackedFloat32Array()
	for i in axes.size():
		rests.append((_cal_still_low[i] + _cal_still_high[i]) * 0.5)
		wobbles.append((_cal_still_high[i] - _cal_still_low[i]) * 0.5)
	var values: PackedFloat32Array = Settings.calibration_from(_cal_low, _cal_high, rests, wobbles)
	_cal_on = false
	if values.is_empty():
		return
	Settings.calibrations[device] = values
	_pad.set_calibration(device, values)


func _exit_tree() -> void:
	if get_tree().node_added.is_connected(_dress):
		get_tree().node_added.disconnect(_dress)
	if _pad:
		_pad.free()
		_pad = null


# --- Two players ------------------------------------------------------------------

## A row of the two players' dialog: its name and what is set on it.
func _versus_row(box: Control, key: String, title: String, control: Control) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var label := Label.new()
	label.text = title
	label.custom_minimum_size.x = 290
	row.add_child(label)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	box.add_child(row)
	_versus_rows[key] = [row, control]


func _versus_choice(names: Dictionary, chosen: String) -> OptionButton:
	var button := OptionButton.new()
	button.fit_to_longest_item = false
	button.clip_text = true
	for id: String in names:
		button.add_item(names[id])
	button.select(maxi(names.keys().find(chosen), 0))
	return button


func _versus_number(least: float, most: float, step: float, value: float, suffix := "") -> SpinBox:
	var box := SpinBox.new()
	box.min_value = least
	box.max_value = most
	box.step = step
	box.value = value
	box.suffix = suffix
	return box


## What two players do together, player 2's drone and controller, and the
## figures of a match (`Settings.VERSUS_MODES`); "Start" flies it.
func _open_versus() -> void:
	if _versus_dialog == null:
		_versus_dialog = PopupPanel.new()
		add_child(_versus_dialog)
		_modal(_versus_dialog)
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 6)
		box.custom_minimum_size.x = 780
		_versus_dialog.add_child(box)
		box.add_child(_heading("Two players"))
		_versus_mode = _versus_choice(Settings.VERSUS_MODES, Settings.versus)
		# And, not a match: the two at the two ends of one tow line.
		_versus_mode.add_item(VERSUS_TOW)
		if Settings.tow_two != "":
			_versus_mode.select(_versus_mode.item_count - 1)
		_versus_row(box, "mode", "They fly", _versus_mode)
		_versus_mode.item_selected.connect(func(_i: int) -> void: _show_versus())
		_versus_drone = OptionButton.new()
		_versus_drone.fit_to_longest_item = false
		_versus_drone.clip_text = true
		_versus_drone.add_item("The same as player 1's")
		for id: String in Settings.DRONES:
			_versus_drone.add_item(Settings.DRONES[id])
		_versus_drone.select(Settings.DRONES.keys().find(Settings.drone2) + 1)
		_versus_row(box, "drone2", "Player 2's drone", _versus_drone)
		var pads := HBoxContainer.new()
		pads.add_theme_constant_override("separation", 8)
		for seat: int in [1, 2]:
			var button := Button.new()
			button.text = "Player %d: controller map" % seat
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			button.pressed.connect(_open_pad.bind(seat))
			pads.add_child(button)
		_versus_row(box, "pads", "Gamepads and radios", pads)
		# A tow: who is at which end, what tows and how high (the tug and the
		# height are those of a tow flown alone).
		var roles := OptionButton.new()
		for id: String in Settings.TOW_TWO:
			if id != "":
				roles.add_item(Settings.TOW_TWO[id])
				roles.set_item_metadata(roles.item_count - 1, id)
				if id == Settings.tow_two:
					roles.select(roles.item_count - 1)
		_versus_row(box, "roles", "Who flies which", roles)
		var tug := OptionButton.new()
		tug.fit_to_longest_item = false
		tug.clip_text = true
		for id: String in Settings.TOW_TUGS:
			tug.add_item(Settings.DRONES[id])
		_versus_row(box, "tow_tug", "Tug", tug)
		_versus_row(box, "tow_height", "Release height", _versus_number(30, 600, 10, Settings.tow_height, "m"))
		_versus_row(box, "laps", "Laps", _versus_number(1, 50, 1, Settings.versus_laps))
		var fair := CheckBox.new()
		fair.text = "the slower model starts ahead"
		fair.tooltip_text = "By what the racing lines worked out for this track say it loses over the laps set. A model with no line here (a plane, a helicopter) makes it a straight fight."
		fair.button_pressed = Settings.versus_fair
		_versus_row(box, "fair", "Fair start for different models", fair)
		_versus_row(box, "ghost", "Ghost", _versus_choice(Settings.GHOSTS, Settings.versus_ghost))
		_versus_row(box, "realism", "Realism", _versus_choice(Settings.REALISM, Settings.versus_realism))
		_versus_row(box, "win", "Won by", _versus_choice(Settings.VERSUS_WINS, Settings.versus_win))
		_versus_row(box, "kills", "Kills to win", _versus_number(1, 99, 1, Settings.versus_kills))
		_versus_row(box, "minutes", "Time", _versus_number(0.5, 60, 0.5, Settings.versus_minutes, "min"))
		var button := _versus_number(0, 32, 1, Settings.fire_button)
		button.tooltip_text = "The gamepad's button that fires, counted from 1 as the controller map shows them; 0, its right bumper."
		_versus_row(box, "fire_button", "Fire: gamepad button (0: bumper)", button)
		var channel := _versus_number(0, 16, 1, Settings.fire_channel)
		channel.tooltip_text = "The radio's channel that fires while it is high, counted from 1; 0, none but SF on a radio with the Boxer layout (which then does not reset)."
		_versus_row(box, "fire_channel", "Fire: radio channel (0: Boxer SF)", channel)
		_versus_row(box, "chase_distance", "The chaser scores within", _versus_number(5, 500, 5, Settings.chase_distance, "m"))
		_versus_row(box, "chase_seconds", "Each leads for", _versus_number(10, 600, 5, Settings.chase_seconds, "s"))
		_versus_row(box, "chase_turns", "Times each leads", _versus_number(1, 20, 1, Settings.chase_turns))
		var said := Label.new()
		said.theme_type_variation = &"Note"
		said.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		said.add_theme_font_size_override("font_size", 14)
		said.custom_minimum_size = Vector2(780, 76)
		box.add_child(said)
		_versus_rows["said"] = [said, said]
		(_versus_rows["win"][1] as OptionButton).item_selected.connect(func(_i: int) -> void: _show_versus())
		(_versus_rows["realism"][1] as OptionButton).item_selected.connect(func(_i: int) -> void: _show_versus())
		var buttons := HBoxContainer.new()
		buttons.add_theme_constant_override("separation", 10)
		box.add_child(buttons)
		var go := Button.new()
		go.text = "Start"
		go.custom_minimum_size = Vector2(220, 44)
		go.pressed.connect(func() -> void:
			_keep_versus()
			_versus_dialog.hide()
			_start(true))
		buttons.add_child(go)
		var back := Button.new()
		back.text = "Back"
		back.pressed.connect(func() -> void:
			_keep_versus()
			Settings.save()
			_versus_dialog.hide())
		buttons.add_child(back)
	# The tug and the height as the start screen has them now.
	(_versus_rows["tow_tug"][1] as OptionButton).select(_tow_tug.selected)
	(_versus_rows["tow_height"][1] as SpinBox).value = _tow_height.value
	_show_versus()
	_versus_dialog.popup_centered()


## What the two fly, as the dialog stands: a key of `Settings.VERSUS_MODES`,
## or "tow".
func _versus_kind() -> String:
	if _versus_mode.selected >= Settings.VERSUS_MODES.size():
		return "tow"
	return Settings.VERSUS_MODES.keys()[_versus_mode.selected]


## Only what the kind of flight chosen uses can be set, and a line says
## what it is.
func _show_versus() -> void:
	var kind := _versus_kind()
	var timed := (_versus_rows["win"][1] as OptionButton).selected == 1
	var used := {"race": ["laps", "fair", "ghost"], "deathmatch": ["realism", "win", "minutes" if timed else "kills", "fire_button", "fire_channel"],
		"chase": ["chase_distance", "chase_seconds", "chase_turns"],
		"tow": ["roles", "tow_tug", "tow_height", "fire_button", "fire_channel"]}
	# (In a tow the craft are the tug and the glider, and what fires lets
	# the line go.)
	(_versus_rows["drone2"][0] as Control).visible = kind != "tow"
	for key: String in ["fire_button", "fire_channel"]:
		var label := (_versus_rows[key][0] as Control).get_child(0) as Label
		label.text = ("Release / fire: " if kind == "tow" else "Fire: ") + label.text.substr(label.text.find(": ") + 2)
	for key: String in _versus_rows:
		if key in ["mode", "drone2", "pads", "said"]:
			continue
		# (Only the rows of the kind chosen: all of them are taller than a
		# small window.)
		(_versus_rows[key][0] as Control).visible = key in used.get(kind, [])
	var realism: String = Settings.REALISM.values()[(_versus_rows["realism"][1] as OptionButton).selected]
	var said := {
		"": "Each flies for themselves, with a race clock of their own where the map has a course.",
		"race": "Both stand at the course's start, motors locked until GO (arm in the countdown); who leads and by how much is on both displays; the first home after the laps set wins. Enter: rematch. Needs a track (the list on the left of the start screen).",
		"deathmatch": "Left Ctrl fires for player 1, Right Ctrl for player 2 (gamepad: right bumper; Boxer radio: SF): a ray along the camera's centre line, every 0.7 s; walls stop it. A hit takes 10 points of life (a 5\" racer has 100, a whoop 50, the heavy ones 200). Shot down: back after 3 s, safe for 2 s. " + realism + ".",
		"chase": "One leads, the other scores each second flown within the distance set; they change over on time, or when the leader comes down on the ground. The longer time held wins.",
	}
	said["tow"] = "Built-in flight controller, no race course; open ground (the flat field). F5 or the controller's fire button releases, F10 lets your craft fly itself."
	(_versus_rows["said"][1] as Label).text = said[kind]
	if _versus_dialog.visible:
		# As tall as what is left in it, and in the middle again.
		_versus_dialog.reset_size()
		_versus_dialog.move_to_center()


## The dialog's choices into `Settings`.
func _keep_versus() -> void:
	var number := func(key: String) -> float: return (_versus_rows[key][1] as SpinBox).value
	var choice := func(key: String, names: Dictionary) -> String: return names.keys()[(_versus_rows[key][1] as OptionButton).selected]
	# A tow is no match: the kind of match last chosen stays as it was, and
	# who flies which is kept only while a tow is what they fly (anything
	# kept there puts the match aside).
	var roles := _versus_rows["roles"][1] as OptionButton
	if _versus_kind() == "tow":
		Settings.tow_two = String(roles.get_item_metadata(maxi(roles.selected, 0)))
		# (On to the start screen's own tow fields, which `_start` reads.)
		_tow_tug.select((_versus_rows["tow_tug"][1] as OptionButton).selected)
		_tow_height.value = number.call("tow_height")
		Settings.tow_tug = Settings.TOW_TUGS[_tow_tug.selected]
		Settings.tow_height = _tow_height.value
	else:
		Settings.tow_two = ""
		Settings.versus = Settings.VERSUS_MODES.keys()[_versus_mode.selected]
	Settings.drone2 = "" if _versus_drone.selected <= 0 else String(Settings.DRONES.keys()[_versus_drone.selected - 1])
	Settings.versus_laps = int(number.call("laps"))
	Settings.versus_fair = (_versus_rows["fair"][1] as CheckBox).button_pressed
	Settings.versus_ghost = choice.call("ghost", Settings.GHOSTS)
	Settings.versus_realism = choice.call("realism", Settings.REALISM)
	Settings.versus_win = choice.call("win", Settings.VERSUS_WINS)
	Settings.versus_kills = int(number.call("kills"))
	Settings.versus_minutes = number.call("minutes")
	Settings.fire_button = int(number.call("fire_button"))
	Settings.fire_channel = int(number.call("fire_channel"))
	Settings.chase_distance = number.call("chase_distance")
	Settings.chase_seconds = number.call("chase_seconds")
	Settings.chase_turns = int(number.call("chase_turns"))


# --- Setups ----------------------------------------------------------------------

func _open_licences() -> void:
	if _licences_dialog == null:
		_licences_dialog = Licences.dialog()
		add_child(_licences_dialog)
		_modal(_licences_dialog)
	_licences_dialog.popup_centered()


## The flights kept, to look at, replay, copy, export or remove
## (recordings.gd). Back from a replay, the one that was shown is chosen.
func _show_recordings() -> void:
	var dialog := get_node_or_null("Recordings")
	if dialog == null:
		dialog = preload("res://recordings.gd").new()
		add_child(dialog)
		_modal(dialog)
	dialog.open(String(Settings.replay.get("back", "")))
	Settings.replay = {}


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
		_setups_said.theme_type_variation = &"Note"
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
	_share_bar()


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
			label.modulate = Look.FAINT
			grid.add_child(label)
		var names := ["Roll", "Pitch", "Yaw"]
		for axis in 3:
			var label := Label.new()
			label.text = names[axis]
			label.add_theme_color_override("font_color", CURVE_COLOURS[axis])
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
		note.theme_type_variation = &"Small"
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


const CURVE_COLOURS := Look.CURVES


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
	_curve_graph.draw_rect(Rect2(Vector2.ZERO, size), Look.GRAPH_GROUND)
	var font := _curve_graph.get_theme_default_font()
	for line in range(0, int(most) + 1, 200):
		var y := size.y - size.y * line / most
		_curve_graph.draw_line(Vector2(0, y), Vector2(size.x, y), Look.GRAPH_LINE)
		_curve_graph.draw_string(font, Vector2(4, y - 3), "%d" % line, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Look.GRAPH_FIGURES)
	for quarter in range(1, 4):
		_curve_graph.draw_line(Vector2(size.x * quarter / 4.0, 0), Vector2(size.x * quarter / 4.0, size.y), Look.GRAPH_LINE_FAINT)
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
	var at := _picked_map()
	if at < 0:
		return
	var picked := PackedInt32Array([at])
	Settings.two_players = two_players
	keep_choices()
	var lesson_tow := Settings.tow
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
	# The craft over the picture goes, and of the crafts it has made only
	# those this flight draws are kept for it.
	if _craft:
		_craft.close()
		_craft = null
	var flown: Array = [Settings.drone]
	if two_players:
		flown.append(Settings.drone2 if Settings.drone2 != "" else Settings.drone)
	if Settings.tow != "" or (two_players and Settings.tow_two != ""):
		flown = [Settings.tow_tug, "glider"]
	Kit.keep_only(flown)
	# The map read with a bar on screen (loading.gd), then the flight.
	get_tree().change_scene_to_file("res://loading.tscn")


## What is chosen on the screen is kept for next time (settings.gd): when
## Fly is pressed, and before a recording is replayed (recordings.gd),
## which sets the map and the craft to its own.
func keep_choices() -> void:
	var at := _picked_map()
	if at < 0:
		return
	var picked := PackedInt32Array([at])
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
	Settings.tow_tug = Settings.TOW_TUGS[_tow_tug.selected]
	Settings.tow_height = _tow_height.value
	# What is remembered is the pilot's own choice, also where a lesson has
	# shut it; the flight then takes what is on the screen.
	Settings.wind_kmh = _own.get("wind", _wind.value)
	Settings.drone = Settings.DRONES.keys()[_own.get("drone", _drone.selected)]
	Settings.controller = Settings.CONTROLLERS[_own.get("controller", _controller.selected)]
	Settings.track = _wanted_track
	Settings.save()


## The whole start screen drawn at `Settings.text_scale`: its window's
## content is scaled, so the picture in the middle gives way to the rest.
func _apply_scale() -> void:
	get_window().content_scale_factor = Settings.text_scale()
	Radio.set_text_scale(1.0)


## A dialog over the start screen dimmed behind it. (How it is drawn is the
## Theme's: a card.)
func _modal(dialog: Window) -> void:
	if _dim == null:
		_dim = ColorRect.new()
		_dim.color = Look.DIM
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


## The window closed by its close button (or Alt+F4, or the desktop): what
## was set here is kept as Escape keeps it. The game then quits by itself.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		keep_all()


## Everything set on the start screen written down: what is chosen on it
## (`keep_choices`) and what its dialogs have set. Not before the settings
## were read (a start straight into a flight, or the benchmark): there is
## nothing of the pilot's here then, and the file would be written over
## with the defaults.
func keep_all() -> void:
	if not _loaded:
		return
	if _list != null and _picked_map() >= 0:
		keep_choices()
	else:
		Settings.save()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			# What was set here is kept, flown with or not.
			keep_all()
			get_tree().quit()
		elif event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER:
			_start()
