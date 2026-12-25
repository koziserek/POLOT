extends SceneTree
## How the start screen looks and is laid out (menu.gd, ui/menu_theme.gd),
## headless:
##   godot --headless --path godot -s tests/menu_look_test.gd
## The Theme is on the start screen and reaches its dialogs; its typefaces
## load; every control the screen has is there and can be reached with the
## keyboard, in a sensible order; Fly alone has the accent colour; at 1920 x
## 1080 and at 1280 x 720 no control lies over another or outside the window,
## and Fly and Two players are in sight; a field that shows the short of a
## long choice keeps the choice whole; the school's lessons fold into one
## row; a two-player tow is written down and cleared again.
## Quits with 1 if a check failed.

const Settings := preload("res://settings.gd")
const Look := preload("res://ui/menu_theme.gd")

var _failed := 0


func _check(what: String, ok: bool, detail := "") -> void:
	print("%s  %s %s" % ["ok  " if ok else "FAIL", what, detail])
	if not ok:
		_failed += 1


func _initialize() -> void:
	_run.call_deferred()


func _frames(count: int) -> void:
	for k in count:
		await process_frame


## Every control the screen has, by what it is called here: those the
## keyboard goes through, in the order it should.
func _controls(menu: Control) -> Array:
	var found := [
		["the map list", menu._list], ["the track list", menu._track_list],
		["time of day", menu._time], ["wind", menu._wind], ["wind from", menu._from],
		["gate size", menu._gate_size], ["gate type", menu._gate_style],
		["drone", menu._drone], ["camera tilt", menu._tilt], ["battery", menu._battery],
		["pack", menu._battery_mah.get_line_edit()], ["tow flight", menu._tow], ["tug", menu._tow_tug],
		["release height", menu._tow_height.get_line_edit()],
		["flight controller", menu._controller], ["GPS", menu._gps], ["radio switches", menu._radio_layout],
	]
	for named: Array in [["quality", "Quality"], ["screen", "Screen"], ["smoothing", "Smoothing"], ["video", "Video"],
			["video range", "VideoRange"], ["map server", "MapServer"], ["logs kept", "LogsKept"],
			["two players", "TwoPlayers"], ["fly", "Fly"]]:
		found.append([named[0], menu.find_child(named[1], true, false)])
	return found


## The buttons in the bar along the top, by their words.
func _bar_buttons(menu: Control) -> Dictionary:
	var found := {}
	for button: Button in menu._bar.find_children("*", "Button", true, false):
		found[button.text] = button
	return found


## Where `control` is on the screen: what of it shows, if it is in one of
## the columns that scroll.
func _shown(menu: Control, control: Control) -> Rect2:
	var rect := control.get_global_rect()
	for scroll: ScrollContainer in [menu._side_scroll, menu._mid_scroll]:
		if scroll.is_ancestor_of(control) and scroll.clip_contents:
			rect = rect.intersection(scroll.get_global_rect())
	return rect


## No control over another, none outside the window, Fly and Two players
## whole.
func _check_layout(menu: Control, size: Vector2i) -> void:
	root.size = size
	await _frames(6)
	var window := Rect2(Vector2.ZERO, menu.size)
	var rects := []
	for entry: Array in _controls(menu):
		rects.append([entry[0], _shown(menu, entry[1])])
	var bar := _bar_buttons(menu)
	for words: String in bar:
		rects.append([words, _shown(menu, bar[words])])
	var outside := PackedStringArray()
	var over := PackedStringArray()
	for a in rects.size():
		var rect: Rect2 = rects[a][1]
		if rect.size.x <= 0.0 or rect.size.y <= 0.0:
			continue
		if not window.grow(0.5).encloses(rect):
			outside.append("%s %s" % [rects[a][0], rect])
		for b in range(a + 1, rects.size()):
			var other: Rect2 = rects[b][1]
			if other.size.x > 0.0 and other.size.y > 0.0 and rect.grow(-0.5).intersects(other.grow(-0.5)):
				over.append("%s / %s" % [rects[a][0], rects[b][0]])
	_check("at %d x %d no control is outside the window" % [size.x, size.y], outside.is_empty(), ", ".join(outside))
	_check("at %d x %d no control lies over another" % [size.x, size.y], over.is_empty(), ", ".join(over))
	for key: String in ["TwoPlayers", "Fly"]:
		var button := menu.find_child(key, true, false) as Control
		_check("at %d x %d %s is whole and in sight" % [size.x, size.y, key],
				button.is_visible_in_tree() and window.encloses(button.get_global_rect()) and button.size.y >= 60.0, str(button.get_global_rect()))
	_check("at %d x %d the three columns stand side by side" % [size.x, size.y], not menu._narrow and menu._side.visible)


func _run() -> void:
	# The pilot's settings are as they were afterwards.
	var kept := FileAccess.get_file_as_bytes(Settings.FILE) if FileAccess.file_exists(Settings.FILE) else PackedByteArray()
	var had := FileAccess.file_exists(Settings.FILE)
	root.size = Vector2i(1920, 1080)
	var menu: Control = (load("res://menu.tscn") as PackedScene).instantiate()
	root.add_child(menu)
	current_scene = menu
	Settings.keep("ui_scale", 1.0)
	menu._apply_scale()
	await _frames(4)

	# The Theme and its typefaces.
	_check("the typefaces load", Look.fonts_load())
	_check("the start screen has the Theme", menu.theme != null and menu.get_theme_color("font_color", "Label") == Look.INK)
	var body := menu._about.get_theme_font("font") as FontFile
	var name_face := menu._map_name.get_theme_font("font") as FontFile
	_check("what is read is set in IBM Plex Sans", body != null and body.get_font_name() == "IBM Plex Sans", body.get_font_name() if body else "none")
	_check("names are set in Barlow Condensed", name_face != null and name_face.get_font_name().begins_with("Barlow Condensed"), name_face.get_font_name() if name_face else "none")
	var selected := menu._list.get_theme_stylebox("selected") as StyleBoxFlat
	_check("a selected row is filled blue", selected != null and selected.bg_color == Look.SELECTED)
	var ring := menu._drone.get_theme_stylebox("focus") as StyleBoxFlat
	_check("the focus ring is 3 px of blue outside the control",
			ring != null and not ring.draw_center and ring.border_color == Look.FOCUS and ring.border_width_top == 3 and ring.expand_margin_top >= 3.0)
	menu._open_setups()
	await _frames(2)
	var panel := menu._setups_dialog.get_theme_stylebox("panel") as StyleBoxFlat
	_check("a dialog has the Theme without being given it", panel != null and panel.bg_color == Look.CARD and menu._setups_list.get_theme_color("font_color") == Look.INK)
	menu._setups_dialog.hide()
	_check("the window itself has no Theme (a flight keeps the engine's look)", root.theme == null)

	# Everything is there, open, and the keyboard reaches it in order.
	menu.choose_map("res://maps/valley.tscn")
	menu._wind.value = 20.0
	menu._tow.select(1)
	menu._tow.item_selected.emit(1)
	menu._track_list.select(menu._tracks.find("sprint") if menu._tracks.has("sprint") else menu._tracks.size() - 1)
	menu._show_track()
	await _frames(3)
	var controls := _controls(menu)
	var missing := PackedStringArray()
	for entry: Array in controls:
		if entry[1] == null or not (entry[1] as Control).is_visible_in_tree():
			missing.append(entry[0])
	var bar := _bar_buttons(menu)
	for words: String in ["Licences", "Setups", "Controller map", "Recordings"]:
		if not bar.has(words):
			missing.append(words)
	if menu._curves_button == null or menu._curves_button.get_parent() != menu._bar_buttons:
		missing.append("stick curves")
	for member: String in ["_map_address", "_map_said", "_logs_said", "_fixed_note", "_about", "_track_about", "_picture", "_craft", "_wind_label", "_tilt_label", "_battery_mah_label"]:
		if menu.get(member) == null or not menu.is_ancestor_of(menu.get(member)):
			missing.append(member)
	if menu.find_child("LogsFolder", true, false) == null:
		missing.append("the logs' folder")
	_check("every control the screen had is there", missing.is_empty(), ", ".join(missing))
	menu._list.grab_focus()
	var order: Array[Control] = []
	var at: Control = menu._list
	for step in 200:
		order.append(at)
		at = at.find_next_valid_focus()
		if at == null or at == menu._list:
			break
	var unreached := PackedStringArray()
	var last := -1
	var in_order := true
	for entry: Array in controls:
		var place := order.find(entry[1])
		if place < 0:
			unreached.append(entry[0])
		in_order = in_order and place > last
		last = place
	for words: String in bar:
		if order.find(bar[words]) < 0:
			unreached.append(words)
	_check("the keyboard reaches every one of them", unreached.is_empty(), ", ".join(unreached))
	_check("in order: maps, tracks, the air, the right column down, Two players, Fly", in_order)
	var ringless := PackedStringArray()
	for control in order:
		if not (control is Slider and control.has_meta(&"ringed")) and not control.has_theme_stylebox("focus"):
			ringless.append(str(control.name))
	_check("each has a focus ring to show", ringless.is_empty(), ", ".join(ringless))

	# Fly alone is orange.
	var orange := PackedStringArray()
	for control: Control in menu.find_children("*", "Control", true, false):
		for key: String in ["normal", "panel", "selected", "fill", "grabber_area"]:
			var box := control.get_theme_stylebox(key) as StyleBoxFlat if control.has_theme_stylebox(key) else null
			if box != null and box.draw_center and box.bg_color.is_equal_approx(Look.ACCENT) and not orange.has(str(control.name)):
				orange.append(str(control.name))
	_check("Fly is the only thing in the accent colour", orange == PackedStringArray(["Fly"]), ", ".join(orange))

	# Nothing over anything else, nothing outside the window.
	await _check_layout(menu, Vector2i(1920, 1080))
	_check("at 1920 x 1080 the right column does not scroll", menu._cards.get_parent().size.y <= menu._side_scroll.size.y + 0.5,
			"%s in %s" % [menu._cards.get_parent().size.y, menu._side_scroll.size.y])
	await _check_layout(menu, Vector2i(1280, 720))
	_check("at 1280 x 720 the right column scrolls inside itself", menu._cards.get_parent().size.y > menu._side_scroll.size.y)
	root.size = Vector2i(960, 1080)
	await _frames(6)
	var fly := menu.find_child("Fly", true, false) as Control
	_check("960 wide: the right column's cards are under the picture, Fly along the bottom",
			menu._narrow and menu._mid_stack.is_ancestor_of(menu._drone) and fly.get_global_rect().end.y <= menu.size.y and fly.size.x > 0.6 * menu.size.x)
	root.size = Vector2i(1920, 1080)
	await _frames(6)
	_check("and back again at full width", not menu._narrow and menu._side.is_ancestor_of(menu._drone) and menu._side.is_ancestor_of(fly))

	# A field shows the short of what is chosen and keeps the whole.
	var battery: OptionButton = menu._battery
	battery.select(0)
	battery.item_selected.emit(0)
	await _frames(2)
	_check("a long choice is shown short", battery.text == "Emptying", battery.text)
	_check("and is whole in its list and its tooltip", battery.get_item_text(0) == Settings.BATTERY_MODES.values()[0] and battery.tooltip_text == battery.get_item_text(0))
	menu._drone.select(Settings.DRONES.keys().find("glider"))
	await _frames(3)
	_check("also when it was not chosen by hand", menu._drone.text == "Glider, 2.8 m, no motor, 2.4 kg", menu._drone.text)
	menu._drone.select(0)

	# The school is one row until it is opened.
	menu.choose_map("res://maps/valley.tscn")
	var shut: int = menu._list.item_count
	_check("the school's lessons are folded into one row", menu._rows.count(menu.SCHOOL_ROW) == 1 and not menu._school_open
			and shut < menu._maps.size())
	menu._list.select(menu._rows.find(menu.SCHOOL_ROW))
	menu._show_map()
	await _frames(3)
	_check("picking that row opens them on a lesson", menu._school_open and menu._list.item_count > shut and menu._picked_map() >= 0
			and menu._is_lesson(menu._picked_map()))
	_check("a lesson can be picked by its name", menu.choose_map("res://maps/school_07_circuit.tscn") and menu._maps[menu._picked_map()].ends_with("school_07_circuit.tscn")
			and menu._two_button.disabled)
	menu.choose_map("res://maps/valley.tscn")
	_check("and a map again, which shuts the school", not menu._school_open and menu._list.item_count == shut and not menu._two_button.disabled)

	# Two players on one tow line: written down while chosen, and not after.
	var tow_two := Settings.tow_two
	var versus := Settings.versus
	menu._open_versus()
	menu._versus_mode.select(menu._versus_mode.item_count - 1)
	menu._versus_mode.item_selected.emit(menu._versus_mode.item_count - 1)
	menu._keep_versus()
	_check("choosing the tow for two writes who flies which", Settings.TOW_TWO.has(Settings.tow_two) and Settings.tow_two != "", Settings.tow_two)
	_check("its rows show, the match's do not", (menu._versus_rows["roles"][0] as Control).visible and (menu._versus_rows["tow_height"][0] as Control).visible
			and not (menu._versus_rows["laps"][0] as Control).visible and not (menu._versus_rows["drone2"][0] as Control).visible)
	menu._versus_mode.select(0)
	menu._versus_mode.item_selected.emit(0)
	menu._keep_versus()
	_check("any other choice empties it", Settings.tow_two == "" and (menu._versus_rows["drone2"][0] as Control).visible)
	menu._versus_dialog.hide()
	Settings.tow_two = tow_two
	Settings.versus = versus

	# Recordings: its words stay inside it, also when nothing is recorded
	# and in a small window; and Replay keeps what is chosen on the start
	# screen first, as Fly does, for the replay sets the map and the craft
	# to the recording's and the start screen reads what was kept.
	for window: Vector2i in [Vector2i(1920, 1080), Vector2i(1280, 720), Vector2i(960, 720)]:
		root.size = window
		await _frames(6)
		menu._show_recordings()
		await _frames(6)
		var dialog: PopupPanel = menu.get_node("Recordings")
		var inside := Rect2(Vector2.ZERO, dialog.size).grow(1.0)
		var out := PackedStringArray()
		for control: Control in dialog.find_children("*", "Control", true, false):
			if control.is_visible_in_tree() and (control is Label or control is Button or control is ItemList or control is LineEdit) \
					and not inside.encloses(control.get_global_rect()):
				out.append("%s %s" % [control.get_class(), control.get_global_rect()])
		_check("Recordings at %d x %d: all of it in the dialog, the dialog in the window" % [window.x, window.y],
				out.is_empty() and Rect2(Vector2.ZERO, menu.size).grow(1.0).encloses(Rect2(dialog.position, dialog.size)),
				"(dialog %s at %s in %s) %s" % [dialog.size, dialog.position, menu.size, ", ".join(out)])
		dialog.hide()
	root.size = Vector2i(1920, 1080)
	await _frames(6)
	var chosen_before := Settings.drone
	var other_drone: int = Settings.DRONES.keys().find("whoop" if Settings.drone != "whoop" else "three")
	menu._drone.select(other_drone)
	menu._drone.item_selected.emit(other_drone)
	menu.keep_choices()
	Settings.drone = "none such"
	Settings.load_saved()
	_check("what is chosen is kept before a replay as before a flight", Settings.drone == Settings.DRONES.keys()[other_drone] and Settings.drone != chosen_before
			and (menu.get_node("Recordings") as Node).has_method("_replay"), Settings.drone)

	menu.queue_free()
	await _frames(2)
	if had:
		var file := FileAccess.open(Settings.FILE, FileAccess.WRITE)
		file.store_buffer(kept)
		file.close()
	elif FileAccess.file_exists(Settings.FILE):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.FILE))
	quit(1 if _failed > 0 else 0)
