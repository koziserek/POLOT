extends RefCounted
## "Hangar sheet": how the start screen and its dialogs look. A light
## grey-blue sheet, raised cards, one blue for what is selected, one ring for
## where the keyboard or the gamepad is, and one orange thing: Fly.
##
## All of it is one Theme, made here in code and set on the start screen's
## root (menu.gd), so that every dialog opened from there has it too. It is
## never set on the window: a flight's own panels keep the engine's look.
##
## The colours are named here once. A second set for a dark room would be a
## second table of these same names.

# --- The colours ---------------------------------------------------------------
const SHEET := Color("d9e0e6")
const CARD := Color("f1f4f6")
const FIELD := Color("fbfcfd")
const INK := Color("17212b")
const QUIET := Color("566472")
const LINE := Color("c3ccd4")
const HOVER := Color("e3e9ee")
const SELECTED := Color("1d4f91")
const SELECTED_INK := Color("ffffff")
const FOCUS := Color("2f7bea")
## Fly, and nothing else.
const ACCENT := Color("e8590c")
const ACCENT_HOVER := Color("f2671c")
const ACCENT_EDGE := Color("b74306")
## A note that something is shut or did not work; a switch that is live.
const WARN := Color("8a4a00")
const ALERT := Color("b42318")
## Behind the map's picture while there is none.
const SLATE := Color("8a97a4")
## Over the start screen while a dialog is open.
const DIM := Color(0.09, 0.13, 0.17, 0.56)
## A field that is switched off is drawn at this strength.
const OFF := 0.42
## Text that only says how to read what is beside it (a label's `modulate`).
const FAINT := Color(1, 1, 1, 0.72)
## The stick curves' graph: its ground, its lines, its figures, and roll,
## pitch and yaw.
const GRAPH_GROUND := Color(0.09, 0.13, 0.17, 0.05)
const GRAPH_LINE := Color(0.09, 0.13, 0.17, 0.14)
const GRAPH_LINE_FAINT := Color(0.09, 0.13, 0.17, 0.08)
const GRAPH_FIGURES := Color(0.09, 0.13, 0.17, 0.6)
const CURVES := [Color("c62f22"), Color("16803c"), Color("1d4f91")]

# --- The measures --------------------------------------------------------------
const RADIUS := 8
const CARD_RADIUS := 14
## A field's height, and a row's in the two lists.
const FIELD_HIGH := 34.0
const MAP_ROW := 44.0
const TRACK_ROW := 32.0
## Round every column, for the cards' shadows.
const SHADOW_ROOM := 12

const FONTS_DIR := "res://ui/fonts/"
## The typefaces (both under the SIL Open Font License; their texts lie beside
## them): IBM Plex Sans for what is read, Barlow Condensed for names.
const FILES := {
	"text": "IBMPlexSans-Regular.ttf", "value": "IBMPlexSans-Medium.ttf", "strong": "IBMPlexSans-SemiBold.ttf",
	"name-medium": "BarlowCondensed-Medium.ttf", "name": "BarlowCondensed-SemiBold.ttf", "name-bold": "BarlowCondensed-Bold.ttf",
}

## The typefaces while a Theme is being made (not kept after: the Theme
## holds them).
static var _fonts := {}


## The typeface `key` of `FILES`; with `spacing`, that many pixels more
## between its letters.
static func font(key: String, spacing := 0) -> Font:
	var id := "%s+%d" % [key, spacing]
	if _fonts.has(id):
		return _fonts[id]
	var made: Font
	if spacing != 0:
		var spaced := FontVariation.new()
		spaced.base_font = font(key)
		spaced.spacing_glyph = spacing
		made = spaced
	else:
		var path: String = FONTS_DIR + FILES[key]
		var file: FontFile = load(path) as FontFile if ResourceLoader.exists(path) else null
		if file == null:
			# (Not imported yet, as when the game is run straight from a fresh
			# copy of the source: read as the plain file it is.)
			file = FontFile.new()
			if file.load_dynamic_font(path) != OK:
				push_warning("menu_theme.gd: the typeface %s is missing" % path)
				file = null
		made = file if file != null else ThemeDB.fallback_font
	_fonts[id] = made
	return made


## Whether every typeface was found.
static func fonts_load() -> bool:
	var all := true
	for key: String in FILES:
		if not font(key) is FontFile or (font(key) as FontFile).get_font_name() == "":
			all = false
	_fonts.clear()
	return all


## `colour` at the strength of a field that is switched off.
static func off(colour: Color) -> Color:
	return Color(colour, colour.a * OFF)


## A box: its fill, its edge (none if clear), how round and how thick.
static func box(fill: Color, edge := Color(0, 0, 0, 0), radius := RADIUS, width := 1) -> StyleBoxFlat:
	var made := StyleBoxFlat.new()
	made.bg_color = fill
	made.draw_center = fill.a > 0.0
	made.border_color = edge
	made.set_border_width_all(width if edge.a > 0.0 else 0)
	made.set_corner_radius_all(radius)
	made.corner_detail = 6
	return made


## `made` with room inside it: `across` left and right, `down` above, and
## `under` below (as above, unless given).
static func padded(made: StyleBox, across: float, down: float, under := -1.0) -> StyleBox:
	made.content_margin_left = across
	made.content_margin_right = across
	made.content_margin_top = down
	made.content_margin_bottom = down if under < 0.0 else under
	return made


static func shadowed(made: StyleBoxFlat, size: int, strength: float, drop: float, colour := INK) -> StyleBoxFlat:
	made.shadow_color = Color(colour, strength)
	made.shadow_size = size
	made.shadow_offset = Vector2(0, drop)
	return made


## The ring round whatever the keyboard or the gamepad is on: 3 px of blue,
## 2 px outside a control whose corners are `radius` round.
static func ring(radius := RADIUS) -> StyleBoxFlat:
	var made := StyleBoxFlat.new()
	made.draw_center = false
	made.border_color = FOCUS
	made.set_border_width_all(3)
	made.set_expand_margin_all(5)
	made.set_corner_radius_all(radius + 5)
	made.corner_detail = 6
	return made


static func nothing(across := 0.0, down := 0.0) -> StyleBox:
	return padded(StyleBoxEmpty.new(), across, down)


## A small drawing, sharp at any size of the screen's text.
static func drawn(wide: int, high: int, body: String) -> Texture2D:
	var svg := "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"%d\" height=\"%d\" viewBox=\"0 0 %d %d\">%s</svg>" % [wide, high, wide, high, body]
	return DPITexture.create_from_string(svg)


static func _hex(colour: Color) -> String:
	return "#" + colour.to_html(false)


static func _stroke(colour: Color, width: float, strength := 1.0) -> String:
	return "fill=\"none\" stroke=\"%s\" stroke-opacity=\"%.2f\" stroke-width=\"%.1f\" stroke-linecap=\"round\" stroke-linejoin=\"round\"" % [_hex(colour), colour.a * strength, width]


## The upper or the lower half of a number field's right end.
static func _spin_half(half: String, fill: Color, edge: Color) -> StyleBoxFlat:
	var made := box(fill, edge)
	made.set_corner_radius_all(0)
	made.border_width_left = 0
	if half == "up":
		made.corner_radius_top_right = RADIUS
		made.border_width_bottom = 0
	else:
		made.corner_radius_bottom_right = RADIUS
		made.border_width_top = 0
	return made


## A box to tick: `kind` "box" or "radio", ticked or not, at `strength`.
static func _tick(kind: String, on: bool, strength: float) -> Texture2D:
	var round := 10.0 if kind == "radio" else 4.5
	var body := "<g opacity=\"%.2f\"><rect x=\"1\" y=\"1\" width=\"18\" height=\"18\" rx=\"%.1f\" fill=\"%s\" stroke=\"%s\" stroke-width=\"1.5\"/>" % [
			strength, round - 1.0, _hex(SELECTED if on else FIELD), _hex(SELECTED if on else QUIET)]
	if on and kind == "radio":
		body += "<circle cx=\"10\" cy=\"10\" r=\"3.5\" fill=\"#fff\"/>"
	elif on:
		body += "<path d=\"M5.5 10.3 8.7 13.4 14.6 6.9\" %s/>" % _stroke(Color.WHITE, 2.0)
	return drawn(20, 20, body + "</g>")


## A switch, on or off, at `strength`.
static func _switch(on: bool, strength: float) -> Texture2D:
	return drawn(44, 24, "<g opacity=\"%.2f\"><rect width=\"44\" height=\"24\" rx=\"12\" fill=\"%s\"/><circle cx=\"%d\" cy=\"12\" r=\"9\" fill=\"%s\"/></g>" % [
			strength, _hex(SELECTED if on else LINE.darkened(0.12)), 32 if on else 12, _hex(FIELD)])


## A slider's knob.
static func _knob(edge: Color, thick: float, strength: float) -> Texture2D:
	return drawn(24, 24, "<g opacity=\"%.2f\"><circle cx=\"12\" cy=\"12.6\" r=\"10.6\" fill=\"#17212b\" fill-opacity=\"0.14\"/><circle cx=\"12\" cy=\"12\" r=\"%.1f\" fill=\"%s\" stroke=\"%s\" stroke-width=\"%.1f\"/></g>" % [
			strength, 11.0 - 0.5 * thick, _hex(FIELD), _hex(edge), thick])


## A mark in a pop-up list beside what is chosen; `on` false: only its room.
static func _mark(on: bool) -> Texture2D:
	return drawn(16, 16, ("<path d=\"M3 8.4 6.4 11.6 13 4.6\" %s/>" % _stroke(SELECTED, 2.0)) if on else "")


## What a control that is added under the start screen needs beyond the
## Theme: a number field's two halves joined into one box, a slider's ring
## while the keyboard is on it, a pop-up's round corners left clear.
static func dress(node: Node) -> void:
	if node is SpinBox:
		var spin := node as SpinBox
		spin.get_line_edit().theme_type_variation = &"SpinField"
		# While it cannot be written in, its right end is as faint as the rest.
		if not spin.has_meta(&"dressed"):
			spin.set_meta(&"dressed", true)
			spin.draw.connect(func() -> void:
				if spin.has_theme_stylebox_override("up_background_disabled") == spin.editable:
					_shut_spin.call_deferred(spin))
	elif node is Slider:
		var slider := node as Slider
		if not slider.has_meta(&"ringed"):
			slider.set_meta(&"ringed", true)
			var round := ring(RADIUS)
			slider.draw.connect(func() -> void:
				if slider.has_focus():
					slider.draw_style_box(round, Rect2(Vector2.ZERO, slider.size)))
			slider.focus_entered.connect(slider.queue_redraw)
			slider.focus_exited.connect(slider.queue_redraw)
	elif node is Popup:
		(node as Popup).transparent_bg = true


static func _shut_spin(spin: SpinBox) -> void:
	for half: String in ["up", "down"]:
		if spin.editable:
			spin.remove_theme_stylebox_override(half + "_background_disabled")
		else:
			spin.add_theme_stylebox_override(half + "_background_disabled", _spin_half(half, off(FIELD), off(LINE)))


## The Theme, made anew: the start screen keeps the one it is given.
static func theme() -> Theme:
	var t := Theme.new()
	t.default_font = font("text")
	t.default_font_size = 16

	# --- What is read ---
	t.set_color("font_color", "Label", INK)
	t.set_constant("line_spacing", "Label", 2)
	_label(t, "FieldLabel", font("value"), 14, QUIET)
	_label(t, "FieldValue", font("value"), 14, INK)
	_label(t, "CardTitle", font("name", 2), 19, INK)
	_label(t, "DialogTitle", font("name"), 26, INK)
	_label(t, "WordMark", font("name-bold", 3), 46, INK)
	_label(t, "MapName", font("name"), 44, INK)
	_label(t, "About", font("text"), 18, INK)
	_label(t, "TrackName", font("strong"), 16, SELECTED)
	_label(t, "Quiet", font("text"), 16, QUIET)
	_label(t, "Hint", font("text"), 15, QUIET)
	_label(t, "Small", font("text"), 14, QUIET)
	_label(t, "Note", font("value"), 14, WARN)
	_label(t, "Chip", font("value"), 16, INK)
	_label(t, "FlyWord", font("name-bold", 4), 36, SELECTED_INK)
	_label(t, "KeyCap", font("name-bold", 1), 20, Color(1, 1, 1, 0.86))
	t.set_color("default_color", "RichTextLabel", INK)
	t.set_font("normal_font", "RichTextLabel", font("text"))
	t.set_font("bold_font", "RichTextLabel", font("strong"))
	t.set_stylebox("normal", "RichTextLabel", nothing())
	t.set_stylebox("focus", "RichTextLabel", ring())

	# --- Buttons ---
	var field := padded(box(FIELD, LINE), 16, 5, 6)
	var field_hover := padded(box(FIELD, QUIET), 16, 5, 6)
	var field_pressed := padded(box(HOVER, QUIET), 16, 5, 6)
	var field_off := padded(box(off(FIELD), off(LINE)), 16, 5, 6)
	for type: String in ["Button", "OptionButton", "MenuButton"]:
		t.set_stylebox("normal", type, field)
		t.set_stylebox("hover", type, field_hover)
		t.set_stylebox("pressed", type, field_pressed)
		t.set_stylebox("hover_pressed", type, field_pressed)
		t.set_stylebox("disabled", type, field_off)
		t.set_stylebox("focus", type, ring())
		_button_ink(t, type, INK)
		t.set_font("font", type, font("value"))
		t.set_font_size("font_size", type, 17)
	# A drop-down: its text from the left, its arrow in the text's colour.
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		var made := (t.get_stylebox(state, "OptionButton") as StyleBoxFlat).duplicate() as StyleBoxFlat
		made.content_margin_left = 12
		made.content_margin_right = 12
		t.set_stylebox(state, "OptionButton", made)
		t.set_stylebox(state + "_mirrored", "OptionButton", made)
	t.set_icon("arrow", "OptionButton", drawn(14, 9, "<path d=\"M2 2 7 7l5-5\" %s/>" % _stroke(Color.WHITE, 2.0, 0.66)))
	t.set_constant("modulate_arrow", "OptionButton", 1)
	t.set_constant("arrow_margin", "OptionButton", 12)
	t.set_constant("h_separation", "OptionButton", 8)
	# The drone: larger than the rest.
	t.set_type_variation("BigChoice", "OptionButton")
	t.set_font("font", "BigChoice", font("strong"))
	t.set_font_size("font_size", "BigChoice", 20)
	# In a line of small print.
	t.set_type_variation("SmallChoice", "OptionButton")
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		var made := (t.get_stylebox(state, "OptionButton") as StyleBoxFlat).duplicate() as StyleBoxFlat
		padded(made, 10, 4)
		t.set_stylebox(state, "SmallChoice", made)
	t.set_font("font", "SmallChoice", font("text"))
	t.set_font_size("font_size", "SmallChoice", 14)
	# In the bar along the top: no fill.
	t.set_type_variation("BarButton", "Button")
	t.set_stylebox("normal", "BarButton", padded(box(Color(FIELD, 0.0), LINE), 16, 6))
	t.set_stylebox("hover", "BarButton", padded(box(Color(FIELD, 0.0), QUIET), 16, 6))
	t.set_stylebox("pressed", "BarButton", padded(box(HOVER, QUIET), 16, 6))
	t.set_stylebox("disabled", "BarButton", padded(box(Color(FIELD, 0.0), off(LINE)), 16, 6))
	t.set_font_size("font_size", "BarButton", 16)
	# And one that is only words.
	t.set_type_variation("QuietButton", "Button")
	t.set_stylebox("normal", "QuietButton", padded(box(Color(FIELD, 0.0)), 10, 6))
	t.set_stylebox("hover", "QuietButton", padded(box(HOVER), 10, 6))
	t.set_stylebox("pressed", "QuietButton", padded(box(HOVER), 10, 6))
	t.set_font("font", "QuietButton", font("text"))
	t.set_font_size("font_size", "QuietButton", 15)
	_button_ink(t, "QuietButton", QUIET)
	# Beside Fly.
	t.set_type_variation("SideButton", "Button")
	t.set_stylebox("normal", "SideButton", padded(box(CARD, LINE, 12), 16, 5, 6))
	t.set_stylebox("hover", "SideButton", padded(box(CARD, QUIET, 12), 16, 5, 6))
	t.set_stylebox("pressed", "SideButton", padded(box(HOVER, QUIET, 12), 16, 5, 6))
	t.set_stylebox("disabled", "SideButton", padded(box(off(CARD), off(LINE), 12), 16, 5, 6))
	t.set_stylebox("focus", "SideButton", ring(12))
	t.set_font_size("font_size", "SideButton", 18)
	# Fly: the one orange thing, with a hard lower edge and a glow under it.
	t.set_type_variation("FlyButton", "Button")
	for state: Array in [["normal", ACCENT], ["hover", ACCENT_HOVER], ["pressed", ACCENT_EDGE], ["hover_pressed", ACCENT_EDGE], ["disabled", off(ACCENT)]]:
		var made := box(state[1], Color(0, 0, 0, 0), 12)
		made.border_color = ACCENT_EDGE
		made.border_width_bottom = 3 if state[0] in ["normal", "hover"] else 0
		if state[0] in ["normal", "hover"]:
			shadowed(made, 14, 0.3, 7, ACCENT)
		t.set_stylebox(state[0], "FlyButton", padded(made, 16, 8))
	t.set_stylebox("focus", "FlyButton", ring(12))
	_button_ink(t, "FlyButton", SELECTED_INK)

	# --- Boxes to tick and switches ---
	for type: String in ["CheckBox", "CheckButton"]:
		for state: String in ["normal", "pressed", "disabled", "hover", "hover_pressed"]:
			t.set_stylebox(state, type, nothing(4, 4))
		t.set_stylebox("focus", type, ring(4))
		_button_ink(t, type, INK)
		t.set_font("font", type, font("text"))
		t.set_font_size("font_size", type, 16)
		t.set_constant("h_separation", type, 10)
	for kind: String in ["box", "radio"]:
		var prefix := "" if kind == "box" else "radio_"
		for type: String in ["CheckBox", "PopupMenu"] if kind == "box" else ["CheckBox"]:
			t.set_icon(prefix + "checked", type, _tick(kind, true, 1.0))
			t.set_icon(prefix + "unchecked", type, _tick(kind, false, 1.0))
			t.set_icon(prefix + "checked_disabled", type, _tick(kind, true, OFF))
			t.set_icon(prefix + "unchecked_disabled", type, _tick(kind, false, OFF))
	for mirrored: String in ["", "_mirrored"]:
		t.set_icon("checked" + mirrored, "CheckButton", _switch(true, 1.0))
		t.set_icon("unchecked" + mirrored, "CheckButton", _switch(false, 1.0))
		t.set_icon("checked_disabled" + mirrored, "CheckButton", _switch(true, OFF))
		t.set_icon("unchecked_disabled" + mirrored, "CheckButton", _switch(false, OFF))
	t.set_font("font", "CheckButton", font("value"))
	t.set_font_size("font_size", "CheckButton", 17)

	# --- Fields to write in ---
	t.set_stylebox("normal", "LineEdit", padded(box(FIELD, LINE), 12, 5, 6))
	t.set_stylebox("read_only", "LineEdit", padded(box(off(FIELD), off(LINE)), 12, 5, 6))
	t.set_stylebox("focus", "LineEdit", ring())
	_field_ink(t, "LineEdit")
	# One that only shows what can be marked and copied.
	t.set_type_variation("ReadField", "LineEdit")
	t.set_stylebox("read_only", "ReadField", padded(box(Color(FIELD, 0.5), LINE), 10, 5))
	t.set_color("font_uneditable_color", "ReadField", INK)
	t.set_font("font", "ReadField", font("text"))
	t.set_font_size("font_size", "ReadField", 14)
	# A number field: the left of one box, its two arrows the right of it.
	t.set_type_variation("SpinField", "LineEdit")
	for state: Array in [["normal", FIELD, LINE], ["read_only", off(FIELD), off(LINE)]]:
		var made := padded(box(state[1], state[2]), 12, 5, 6) as StyleBoxFlat
		made.corner_radius_top_right = 0
		made.corner_radius_bottom_right = 0
		made.border_width_right = 0
		t.set_stylebox(state[0], "SpinField", made)
	for half: String in ["up", "down"]:
		# (An arrow that can go no further is shut while the field is not:
		# its half is then drawn as ever. A field that is shut: `dress`.)
		for state: Array in [["", FIELD, LINE], ["_hovered", HOVER, LINE], ["_pressed", LINE, LINE], ["_disabled", FIELD, LINE]]:
			t.set_stylebox(half + "_background" + state[0], "SpinBox", _spin_half(half, state[1], state[2]))
		var path := "M1.5 4.5 5 1.5l3.5 3" if half == "up" else "M1.5 1.5 5 4.5l3.5-3"
		for state: Array in [["", QUIET], ["_hover", INK], ["_pressed", INK], ["_disabled", off(QUIET)]]:
			t.set_icon(half + state[0], "SpinBox", drawn(10, 6, "<path d=\"%s\" %s/>" % [path, _stroke(state[1], 1.6)]))
			t.set_color("%s%s_icon_modulate" % [half, state[0]], "SpinBox", Color.WHITE)
	t.set_stylebox("field_and_buttons_separator", "SpinBox", nothing())
	t.set_stylebox("up_down_buttons_separator", "SpinBox", nothing())
	t.set_constant("buttons_vertical_separation", "SpinBox", 0)
	t.set_constant("field_and_buttons_separation", "SpinBox", 0)
	t.set_constant("buttons_width", "SpinBox", 26)
	t.set_constant("set_min_buttons_width_from_icons", "SpinBox", 1)
	# Many lines to read.
	t.set_stylebox("normal", "TextEdit", padded(box(FIELD, LINE), 12, 10))
	t.set_stylebox("read_only", "TextEdit", padded(box(FIELD, LINE), 12, 10))
	t.set_stylebox("focus", "TextEdit", ring())
	t.set_color("background_color", "TextEdit", Color(0, 0, 0, 0))
	t.set_color("font_color", "TextEdit", INK)
	t.set_color("font_readonly_color", "TextEdit", INK)
	t.set_color("font_selected_color", "TextEdit", INK)
	t.set_color("selection_color", "TextEdit", Color(FOCUS, 0.3))
	t.set_color("caret_color", "TextEdit", INK)
	t.set_color("current_line_color", "TextEdit", Color(0, 0, 0, 0))

	# --- Lists ---
	t.set_stylebox("panel", "ItemList", padded(box(FIELD, LINE), 5, 5))
	t.set_stylebox("focus", "ItemList", ring())
	for state: String in ["selected", "selected_focus", "hovered_selected", "hovered_selected_focus"]:
		t.set_stylebox(state, "ItemList", box(SELECTED))
	t.set_stylebox("hovered", "ItemList", box(HOVER))
	t.set_stylebox("cursor", "ItemList", nothing())
	t.set_stylebox("cursor_unfocused", "ItemList", nothing())
	t.set_color("font_color", "ItemList", INK)
	t.set_color("font_hovered_color", "ItemList", INK)
	t.set_color("font_selected_color", "ItemList", SELECTED_INK)
	t.set_color("font_hovered_selected_color", "ItemList", SELECTED_INK)
	t.set_color("guide_color", "ItemList", Color(0, 0, 0, 0))
	t.set_font("font", "ItemList", font("text"))
	t.set_font_size("font_size", "ItemList", 16)
	t.set_constant("v_separation", "ItemList", 10)
	t.set_constant("h_separation", "ItemList", 10)
	t.set_constant("icon_margin", "ItemList", 10)
	# The maps and the tracks: rows straight on their card.
	for list: Array in [["MapList", font("value"), 18], ["TrackList", font("text"), 16]]:
		t.set_type_variation(list[0], "ItemList")
		t.set_stylebox("panel", list[0], nothing())
		t.set_font("font", list[0], list[1])
		t.set_font_size("font_size", list[0], list[2])
	for type: String in ["Tree"]:
		t.set_stylebox("panel", type, padded(box(FIELD, LINE), 5, 5))
		t.set_stylebox("focus", type, ring())
		for state: String in ["selected", "selected_focus", "hovered_selected", "hovered_selected_focus"]:
			t.set_stylebox(state, type, box(SELECTED, Color(0, 0, 0, 0), 6))
		t.set_stylebox("hovered", type, box(HOVER, Color(0, 0, 0, 0), 6))
		t.set_stylebox("hovered_dimmed", type, box(HOVER, Color(0, 0, 0, 0), 6))
		t.set_stylebox("cursor", type, nothing())
		t.set_stylebox("cursor_unfocused", type, nothing())
		t.set_stylebox("title_button_normal", type, padded(box(CARD, LINE, 0), 8, 5))
		t.set_stylebox("title_button_hover", type, padded(box(HOVER, LINE, 0), 8, 5))
		t.set_stylebox("title_button_pressed", type, padded(box(HOVER, LINE, 0), 8, 5))
		for colour: Array in [["font_color", INK], ["font_hovered_color", INK], ["font_hovered_dimmed_color", INK], ["font_selected_color", SELECTED_INK],
				["font_hovered_selected_color", SELECTED_INK], ["font_disabled_color", off(INK)], ["title_button_color", QUIET],
				["guide_color", Color(LINE, 0.5)], ["relationship_line_color", LINE]]:
			t.set_color(colour[0], type, colour[1])
		t.set_constant("v_separation", type, 8)
	# A drop-down's list: a white sheet, the row under the pointer grey, a
	# mark beside what is chosen.
	t.set_stylebox("panel", "PopupMenu", padded(shadowed(box(FIELD, LINE), 12, 0.16, 5), 6, 6))
	t.set_stylebox("hover", "PopupMenu", box(HOVER, Color(0, 0, 0, 0), 6))
	var rule := StyleBoxLine.new()
	rule.color = LINE
	t.set_stylebox("separator", "PopupMenu", rule)
	t.set_color("font_color", "PopupMenu", INK)
	t.set_color("font_hover_color", "PopupMenu", INK)
	t.set_color("font_disabled_color", "PopupMenu", off(INK))
	t.set_color("font_separator_color", "PopupMenu", QUIET)
	t.set_color("font_accelerator_color", "PopupMenu", QUIET)
	t.set_font("font", "PopupMenu", font("text"))
	t.set_font_size("font_size", "PopupMenu", 16)
	t.set_constant("v_separation", "PopupMenu", 10)
	t.set_constant("h_separation", "PopupMenu", 8)
	t.set_constant("item_start_padding", "PopupMenu", 8)
	t.set_constant("item_end_padding", "PopupMenu", 14)
	for state: String in ["", "_disabled"]:
		t.set_icon("radio_checked" + state, "PopupMenu", _mark(true))
		t.set_icon("radio_unchecked" + state, "PopupMenu", _mark(false))

	# --- Sliders, bars ---
	for type: String in ["HSlider", "VSlider"]:
		t.set_stylebox("slider", type, padded(box(LINE, Color(0, 0, 0, 0), 3), 3, 3))
		t.set_stylebox("grabber_area", type, padded(box(SELECTED, Color(0, 0, 0, 0), 3), 3, 3))
		t.set_stylebox("grabber_area_highlight", type, padded(box(SELECTED, Color(0, 0, 0, 0), 3), 3, 3))
		t.set_icon("grabber", type, _knob(SELECTED, 2.0, 1.0))
		t.set_icon("grabber_highlight", type, _knob(SELECTED, 3.0, 1.0))
		t.set_icon("grabber_disabled", type, _knob(QUIET, 2.0, OFF))
	t.set_stylebox("background", "ProgressBar", box(LINE, Color(0, 0, 0, 0), 4))
	t.set_stylebox("fill", "ProgressBar", box(SELECTED, Color(0, 0, 0, 0), 4))
	t.set_color("font_color", "ProgressBar", INK)
	for type: String in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", type, nothing(4, 4))
		t.set_stylebox("scroll_focus", type, nothing(4, 4))
		t.set_stylebox("grabber", type, box(Color(QUIET, 0.38), Color(0, 0, 0, 0), 4))
		t.set_stylebox("grabber_highlight", type, box(Color(QUIET, 0.62), Color(0, 0, 0, 0), 4))
		t.set_stylebox("grabber_pressed", type, box(QUIET, Color(0, 0, 0, 0), 4))
	for type: String in ["HSeparator", "VSeparator"]:
		var line := StyleBoxLine.new()
		line.color = LINE
		line.vertical = type == "VSeparator"
		t.set_stylebox("separator", type, line)

	# --- Surfaces ---
	t.set_stylebox("panel", "Panel", box(CARD, LINE))
	t.set_stylebox("panel", "PanelContainer", padded(box(CARD, LINE), 12, 12))
	t.set_stylebox("focus", "ScrollContainer", ring())
	t.set_stylebox("panel", "ScrollContainer", nothing())
	# A card: raised a little, lit along its top edge.
	var card := shadowed(box(CARD, Color(0, 0, 0, 0), CARD_RADIUS), 10, 0.09, 4)
	card.border_color = Color(1, 1, 1, 0.9)
	card.border_width_top = 1
	card.content_margin_left = 16
	card.content_margin_right = 16
	card.content_margin_top = 12
	card.content_margin_bottom = 14
	t.set_type_variation("Card", "PanelContainer")
	t.set_stylebox("panel", "Card", card)
	# One set once and left: only an outline.
	var quiet := box(Color(CARD, 0.0), LINE, CARD_RADIUS)
	quiet.content_margin_left = 16
	quiet.content_margin_right = 16
	quiet.content_margin_top = 12
	quiet.content_margin_bottom = 14
	t.set_type_variation("QuietCard", "PanelContainer")
	t.set_stylebox("panel", "QuietCard", quiet)
	# The map's picture: a print with a shadow under it. The shadow is one
	# panel, the print's round corners another that cuts the picture to them.
	t.set_type_variation("PrintShadow", "Panel")
	t.set_stylebox("panel", "PrintShadow", shadowed(box(SLATE, Color(0, 0, 0, 0), 16), 22, 0.2, 9))
	t.set_type_variation("Print", "Panel")
	t.set_stylebox("panel", "Print", box(SLATE, Color(0, 0, 0, 0), 16))
	# The craft's name on the picture, and "Enter" on Fly.
	t.set_stylebox("normal", "Chip", padded(box(Color(FIELD, 0.92), Color(0, 0, 0, 0), 17), 16, 6))
	t.set_stylebox("normal", "KeyCap", padded(box(Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.8), 6, 2), 9, 0))
	# A dialog, and a window with a bar of its own.
	t.set_stylebox("panel", "PopupPanel", padded(shadowed(box(CARD, Color(0, 0, 0, 0), CARD_RADIUS), 24, 0.28, 10), 22, 20))
	t.set_stylebox("panel", "AcceptDialog", padded(box(CARD, Color(0, 0, 0, 0), 0), 14, 12))
	for state: String in ["embedded_border", "embedded_unfocused_border"]:
		var edge := shadowed(box(CARD, LINE, 10), 22, 0.26, 9)
		edge.expand_margin_left = 8
		edge.expand_margin_right = 8
		edge.expand_margin_bottom = 8
		edge.expand_margin_top = 40
		t.set_stylebox(state, "Window", edge)
	t.set_color("title_color", "Window", INK)
	t.set_font("title_font", "Window", font("strong"))
	t.set_font_size("title_font_size", "Window", 16)
	t.set_constant("title_height", "Window", 40)
	t.set_constant("title_outline_size", "Window", 0)
	t.set_constant("close_h_offset", "Window", 22)
	t.set_constant("close_v_offset", "Window", 27)
	var cross := drawn(14, 14, "<path d=\"M2 2 12 12M12 2 2 12\" %s/>" % _stroke(QUIET, 2.0))
	t.set_icon("close", "Window", cross)
	t.set_icon("close_pressed", "Window", cross)
	# What a control says of itself under the pointer: dark, so that it
	# stands off the sheet.
	t.set_stylebox("panel", "TooltipPanel", padded(box(INK, Color(0, 0, 0, 0), 6), 10, 6))
	t.set_color("font_color", "TooltipLabel", FIELD)
	t.set_color("font_shadow_color", "TooltipLabel", Color(0, 0, 0, 0))
	t.set_font("font", "TooltipLabel", font("text"))
	t.set_font_size("font_size", "TooltipLabel", 14)
	_fonts.clear()
	return t


static func _label(t: Theme, variation: String, face: Font, size: int, colour: Color) -> void:
	t.set_type_variation(variation, "Label")
	t.set_font("font", variation, face)
	t.set_font_size("font_size", variation, size)
	t.set_color("font_color", variation, colour)


static func _button_ink(t: Theme, type: String, colour: Color) -> void:
	for state: String in ["font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color", "font_focus_color"]:
		t.set_color(state, type, colour)
	t.set_color("font_disabled_color", type, off(colour))


static func _field_ink(t: Theme, type: String) -> void:
	t.set_color("font_color", type, INK)
	t.set_color("font_uneditable_color", type, off(INK))
	t.set_color("font_placeholder_color", type, Color(QUIET, 0.7))
	t.set_color("font_selected_color", type, INK)
	t.set_color("selection_color", type, Color(FOCUS, 0.3))
	t.set_color("caret_color", type, INK)
	t.set_color("clear_button_color", type, QUIET)
	t.set_color("clear_button_color_pressed", type, INK)
	t.set_font("font", type, font("value"))
	t.set_font_size("font_size", type, 17)
