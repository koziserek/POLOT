extends Node
## Two pilots on one screen, side by side: the left half is player 1's, the
## right player 2's. Each half is a flight of its own (main.gd, told which
## player it is) drawn into a viewport of its own; the two share one world.
## The map belongs to player 1's flight. The craft fly through one another.
##
## Each player flies with a gamepad or radio of their own (player 1's is
## chosen first, as in a flight alone); whoever has none has the keyboard,
## player 1 if neither has. One unplugged disarms its craft; the other
## flight goes on.
##
## The keys of main.gd act on one player at a time: the one flying by the
## keyboard, else player 1, until Tab picks the other. Space is always the
## keyboard pilot's, if there is one. For both at once: P pauses, Enter
## restarts the race, E is the richer light (it is the world's), Esc asks
## before leaving, F1 shows the keys.
##
## Started by the start screen's "Two players", or `-- --two-players
## --map=...` on the command line.
##
## The two may fly a match (versus.gd) instead of each for themselves: the
## start screen's choice, or `--versus=race`, `deathmatch` or `chase`, with
## `--drone2=<airframe>` (player 2's own drone), `--laps=<n>`, `--fair=off`
## (no head start for the slower model), `--ghost=own` or `other`,
## `--realism=arcade`, `standard` or `realistic`, `--kills=<n>` or
## `--time-limit=<seconds>`, `--chase-distance=<m>`, `--chase-seconds=<s>`,
## `--chase-turns=<n>`. In a match Enter starts it again, Left Ctrl fires
## for player 1 and Right Ctrl for player 2, and the keys that would spoil
## it (noclip, the jumps to a spawn point) do nothing.
##
## Or the two fly a tow, one at each end of the line (main.gd's `tow`):
## `--tow=two[,<tug>[,<height>]]` with `--tow-roles=tug,glider` or
## `glider,tug`, or the start screen's choice (`Settings.tow_two`). No match
## then. F5 lets the line go (the keyboard pilot's key, as Space is; each
## player's controller has a release of its own, which is its fire
## button); F10 hands the craft of the player the keys act on to its
## program, or takes it back; the number keys move the field, which is the
## tug's and so both players'.

const Settings := preload("res://settings.gd")
const Eyes := preload("res://maps/eyes.gd")
const Quality := preload("res://quality.gd")
const PairLog := preload("res://pair_log.gd")
const FLIGHT := preload("res://main.tscn")
## Of the line between the halves, px on a screen 1080 high.
const SEAM := 4.0
## How far to its player's side each craft's sound is, 0 to 1.
const PAN := 0.7
## Of the race readout, against a flight alone.
const RACE_TEXT := 0.65

const KEYS := [
	["Tab", "the keys act on the other player"],
	["Space, R", "arm / disarm, reset (gamepad: A, B)"],
	["W S A D, arrows", "fly, for a player without a controller"],
	["Enter", "restart the race, both players"],
	["V, F, J K, H L", "view, fisheye lens, camera tilt, field of view"],
	["Y, U, I, O", "flight display, and readouts on / off"],
	["/", "next flight mode: acro, view only, angle, horizon"],
	["F3", "racing line"],
	["' \" \\", "minimap: off / small / large, its scale, north up / heading up"],
	["P", "pause, both players"],
	["F11", "replay: the flight so far again over both halves, each on its own craft (Esc comes back to it, paused)"],
	["E", "richer light (costs frame rate)"],
	["F1 or ?", "these keys"],
	["Esc", "leave (Q confirms)"],
]

## The lines of `KEYS` a match adds or changes, by its kind.
const MATCH_KEYS := {
	"race": [
		["Enter", "rematch: both back to the start, motors locked until GO"],
		["R", "back to the start; the laps flown are kept"],
	],
	"deathmatch": [
		["Left Ctrl / Right Ctrl", "fire, player 1 / player 2 (gamepad: right bumper; Boxer radio: SF)"],
		["Enter", "rematch"],
		["R", "upright where you are (realistic: the craft is given up, a kill)"],
	],
	"chase": [
		["Enter", "rematch"],
		["R", "upright where you are; the leader's reset ends their turn"],
	],
}
const MATCH_NAMES := {"race": "race, head to head", "deathmatch": "deathmatch", "chase": "chase"}
## The lines of `KEYS` a tow with two pilots adds.
const TOW_KEYS := [
	["F5", "release the tow line (gamepad: right bumper; Boxer radio: SF)"],
	["F10", "let your craft fly itself / take it back (the player the keys act on)"],
	["1 - 9", "both to another spawn point"],
]

var flights: Array[Node] = []
## The match being flown (versus.gd), or null: each for themselves.
var versus: Node
## Both players' flight written down as one log of two craft (pair_log.gd,
## a `PairLogWriter`), from the start screen; else null.
var pair_log: RefCounted
## What a test adds to the command line, before the node enters the tree.
var extra_args := PackedStringArray()
var views: Array[SubViewport] = []
var _screens: Array[TextureRect] = []
var _names: Array[Label] = []
var _seam: ColorRect
## Which player the keys act on, and whether Tab has picked them.
var _keys_on := 0
var _picked := false
var _panel_layer: CanvasLayer
var _leaving := false
var _paused_before := false


func _ready() -> void:
	var root := get_window()
	root.content_scale_factor = 1.0
	# The halves are the picture: the window draws no world of its own.
	root.disable_3d = true
	var screen := CanvasLayer.new()
	screen.layer = -1
	add_child(screen)
	for i in 2:
		var view := SubViewport.new()
		view.name = "Player%d" % (i + 1)
		view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		view.add_to_group(Eyes.VIEWS)
		for what in ["use_debanding", "use_occlusion_culling", "mesh_lod_threshold", "positional_shadow_atlas_size", "positional_shadow_atlas_16_bits",
				"positional_shadow_atlas_quad_0", "positional_shadow_atlas_quad_1", "positional_shadow_atlas_quad_2", "positional_shadow_atlas_quad_3"]:
			view.set(what, root.get(what))
		add_child(view)
		views.append(view)
		var picture := TextureRect.new()
		picture.texture = view.get_texture()
		picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
		screen.add_child(picture)
		_screens.append(picture)
	_seam = ColorRect.new()
	_seam.color = Color.BLACK
	_seam.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(_seam)
	_lay_out()
	root.size_changed.connect(_lay_out)
	for i in 2:
		var flight: Node = FLIGHT.instantiate()
		flight.player = i + 1
		flight.extra_args = extra_args
		flight.race_text = RACE_TEXT
		if i > 0:
			flight.first = flights[0]
		views[i].add_child(flight)
		flights.append(flight)
		# The long settings lines have no room in half a screen: O shows them.
		flight.hud_info.visible = false
		_put_sound(flight, i)
		var label := Label.new()
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.add_theme_color_override("font_outline_color", Color.BLACK)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		screen.add_child(label)
		_names.append(label)
	var args := OS.get_cmdline_user_args() + extra_args
	_start_match(args)
	_begin_pair_log()
	_lay_out()
	for arg in args:
		if arg.begins_with("--shot="):
			var after := 10.0
			for other in args:
				if other.begins_with("--shot-after="):
					after = float(other.trim_prefix("--shot-after="))
			_shoot_and_quit(arg.trim_prefix("--shot="), after)


## The match asked for, if any: by the start screen, or on the command line.
func _start_match(args: PackedStringArray) -> void:
	var kind := Settings.versus if Settings.from_menu else ""
	var options := {}
	if Settings.from_menu:
		options = {"laps": Settings.versus_laps, "fair": Settings.versus_fair, "realism": Settings.versus_realism,
			"win": Settings.versus_win, "kills": Settings.versus_kills, "seconds": Settings.versus_minutes * 60.0,
			"ghost": Settings.versus_ghost, "chase_distance": Settings.chase_distance,
			"chase_seconds": Settings.chase_seconds, "chase_turns": Settings.chase_turns}
	for arg in args:
		var value := arg.get_slice("=", 1)
		match arg.get_slice("=", 0):
			"--versus":
				kind = value
			"--laps":
				options["laps"] = int(value)
			"--fair":
				options["fair"] = not value in ["off", "no", "0"]
			"--realism":
				options["realism"] = value
			"--kills":
				options["win"] = "kills"
				options["kills"] = int(value)
			"--time-limit":
				options["win"] = "time"
				options["seconds"] = float(value)
			"--ghost":
				options["ghost"] = value
			"--chase-distance":
				options["chase_distance"] = float(value)
			"--chase-seconds":
				options["chase_seconds"] = float(value)
			"--chase-turns":
				options["chase_turns"] = int(value)
	if towing():
		if kind != "":
			Radio.say("a tow is flown: no match")
		return
	if kind == "":
		return
	if not MATCH_NAMES.has(kind) or not Settings.REALISM.has(options.get("realism", "arcade")) \
			or not Settings.GHOSTS.has(options.get("ghost", "")):
		push_warning("No match '%s' (there are race, deathmatch, chase; realism arcade, standard, realistic; ghost own, other): free flight" % kind)
		return
	if kind == "race" and (flights[0].race == null or flights[1].race == null):
		Radio.say("no course here to race round: each flies for themselves (pick a track on the start screen)")
		return
	versus = preload("res://versus.gd").new()
	versus.name = "Versus"
	add_child(versus)
	versus.setup(self, kind, options)


## Both players' flight is written down as one log of two craft
## (pair_log.gd), with what the match is and how it goes: a flight from
## the start screen, as a flight alone is written down. Craft 1 is player
## 1's and craft 2 player 2's; in a tow craft 1 is the tug, whoever has it.
func _begin_pair_log() -> void:
	if not Settings.from_menu or flights[0].log_about.is_empty():
		return
	var about := {}
	for key: String in ["map", "time", "wind", "track", "gates"]:
		about[key] = flights[0].log_about[key]
	for key: String in ["tilt", "fov"]:
		about[key] = "%s,%s" % [flights[0].log_about[key], flights[1].log_about[key]]
	var kind := "free"
	var craft := [String(flights[0].drone.get_airframe()), String(flights[1].drone.get_airframe())]
	if towing():
		kind = "tow2"
		var tow: Node3D = flights[0].tow
		var tug_is_first: bool = tow.craft_of(flights[0]) == "tug"
		if not tug_is_first:
			craft.reverse()
		about.merge({"craft1": craft[0], "craft2": craft[1], "flown1": "p1" if tug_is_first else "p2", "flown2": "p2" if tug_is_first else "p1",
				"tug": craft[0], "release": String(flights[0].log_about["tow"]).get_slice(",", 2), "fly": "two"})
	else:
		about.merge({"craft1": craft[0], "craft2": craft[1], "flown1": "p1", "flown2": "p2"})
		if versus:
			kind = versus.mode
			about.merge(versus.about())
	pair_log = PairLog.begin(kind, about, craft)
	for i in 2:
		flights[i].pair_log = pair_log
		# (A tow is one flight, player 1's: it writes both craft down.)
		flights[i].drone.record_pair(pair_log, i)
	if versus:
		versus.log = pair_log


## The replay of this flight so far (replay.gd, F11), while one runs: it
## is over both halves, each on its own craft.
func replay() -> Node:
	return flights[0].replay if flights.size() == 2 else null


func _exit_tree() -> void:
	# The window outlives the flight.
	get_window().disable_3d = false


## Each half's picture, and what is written over it, to the window's size.
func _lay_out() -> void:
	var window := Vector2i(get_window().get_visible_rect().size)
	var seam := maxi(2, roundi(SEAM * window.y / 1080.0))
	var half := Vector2i(maxi(2, (window.x - seam) / 2), maxi(2, window.y))
	for i in 2:
		views[i].size = half
		_screens[i].position = Vector2((window.x - half.x) * i, 0)
		_screens[i].size = half
	_seam.position = Vector2(half.x, 0)
	_seam.size = Vector2(window.x - 2 * half.x, window.y)
	var scale := Settings.text_scale()
	for i in _names.size():
		var label := _names[i]
		label.add_theme_font_size_override("font_size", roundi(16.0 * scale))
		label.add_theme_constant_override("outline_size", roundi(5.0 * scale))
		label.size = Vector2(half.x, 0)
		label.position = Vector2(_screens[i].position.x, window.y - 30.0 * scale)
		flights[i].bottom_room = 30.0 * scale
		if versus:
			# (What it stands on at the bottom, the flight says: main.gd.)
			versus.huds[i].lay_out()


## The craft's props, and its race's beeps, towards its player's side.
func _put_sound(flight: Node, i: int) -> void:
	var bus := "Player%d" % (i + 1)
	if AudioServer.get_bus_index(bus) < 0:
		var at := AudioServer.bus_count
		AudioServer.add_bus(at)
		AudioServer.set_bus_name(at, bus)
		var pan := AudioEffectPanner.new()
		pan.pan = PAN * (2 * i - 1)
		AudioServer.add_bus_effect(at, pan)
	for from: Node in [flight.drone, flight.race]:
		if from:
			for speaker: AudioStreamPlayer in from.find_children("*", "AudioStreamPlayer", true, false):
				speaker.bus = bus


func _process(_delta: float) -> void:
	var keyboard := keyboard_pilot()
	if not _picked:
		_keys_on = maxi(keyboard, 0)
	for i in 2:
		flights[i].keys_fly = i == keyboard
		flights[i].keys_aim = i == _keys_on
		var with := String(flights[i].drone.get_stick_device())
		if with.is_empty():
			with = "keyboard" if i == keyboard else "NO CONTROLLER: plug one in, or move its sticks"
		var text := "PLAYER %d   %s%s" % [i + 1, with, "   [keys: Tab]" if i == _keys_on else ""]
		if towing():
			text = "PLAYER %d, %s   %s%s" % [i + 1, flights[i].tow.craft_of(flights[i]), with, "   [keys: Tab]" if i == _keys_on else ""]
		if _names[i].text != text:
			_names[i].text = text
		# (A replay's time bar lies where the names stand.)
		_names[i].visible = not flights[i].hud_info.visible and replay() == null
	if Radio.shown():
		# The radio's line is over both halves: under whatever either has
		# at the top where it stands.
		var span: Vector2 = Radio.span()
		var under := 0.0
		for i in 2:
			var left := _screens[i].position.x
			if span.y > left and span.x < left + _screens[i].size.x:
				under = maxf(under, flights[i].taken_above(span.x - left, span.y - left))
		Radio.keep_under(under)
	for i in 2:
		# (Over the middle of a half, the glass cockpit's roll scale makes way.)
		var middle := _screens[i].position.x + 0.5 * _screens[i].size.x
		var span: Vector2 = Radio.span()
		flights[i].osd.passing = Radio.reach() if Radio.shown() and span.x < middle + 40.0 and span.y > middle - 40.0 else 0.0


## What split.gd itself has written over both halves, each a name and its
## rectangle in the window: for a test that nothing lies over anything.
func taken() -> Array:
	var all := []
	for label in _names:
		if label.visible:
			var words := label.get_combined_minimum_size()
			all.append(["name", Rect2(label.position.x + 0.5 * (label.size.x - words.x), label.position.y, words.x, words.y)])
	if replay() != null:
		var window := get_window().get_visible_rect().size
		all.append(["time bar", Rect2(0.0, window.y - replay().bar_height(), window.x, replay().bar_height())])
	return all


## Whether the two fly a tow, one at each end of the line.
func towing() -> bool:
	return flights.size() == 2 and flights[1].tow != null and flights[1].tow.two


## Who flies by the keyboard (0 or 1), or -1.
func keyboard_pilot() -> int:
	var without := []
	for i in 2:
		if not flights[i].drone.has_stick_device():
			without.append(i)
	return without[0] if not without.is_empty() else -1


func _unhandled_input(event: InputEvent) -> void:
	if flights.size() == 2 and flights[0].waits_for_map():
		# (The map's loading screen is still over both halves.)
		return
	if event is InputEventMouse:
		# The chase view's: of the half the mouse is over.
		var over := 1 if (event as InputEventMouse).position.x > get_window().get_visible_rect().size.x * 0.5 else 0
		if not _panel_shown():
			flights[over]._unhandled_input(event)
		return
	var key := event as InputEventKey
	if replay() != null:
		# The keys are the replay's (it lets by the ones a flight still
		# takes): of the player the keys act on, whose view C changes.
		if key and key.pressed:
			if key.unicode == 40 or key.unicode == 41:
				Settings.change_text_scale(1 if key.unicode == 41 else -1)
				for flight in flights:
					flight._apply_text_scale()
				_lay_out()
			else:
				flights[_keys_on]._unhandled_input(event)
		return
	if key and key.keycode == KEY_CTRL and versus:
		# Held to fire: the left one is player 1's, the right one player 2's.
		versus.fire_held[1 if key.location == KEY_LOCATION_RIGHT else 0] = key.pressed and not _panel_shown()
		return
	if key == null or not key.pressed or key.echo:
		return
	if key.unicode == 40 or key.unicode == 41:
		var scale := Settings.change_text_scale(1 if key.unicode == 41 else -1)
		for flight in flights:
			flight._apply_text_scale()
		_lay_out()
		if _panel_shown():
			_show_panel(true)
		Radio.say("text size %d %%  ( and ) )" % roundi(scale * 100.0))
		return
	if _leaving:
		if key.keycode == KEY_Q:
			if Settings.from_menu:
				get_tree().change_scene_to_file("res://menu.tscn")
			else:
				get_tree().quit()
		elif key.keycode == KEY_ESCAPE:
			_ask_to_leave(false)
		return
	if key.keycode == KEY_F1 or key.keycode == KEY_QUESTION or key.unicode == 63:
		_show_panel(not _panel_shown())
		return
	match key.keycode:
		KEY_ESCAPE:
			if _panel_shown():
				_show_panel(false)
			else:
				_ask_to_leave(true)
		KEY_TAB:
			_keys_on = 1 - _keys_on
			_picked = true
			Radio.say("the keys act on player %d" % (_keys_on + 1))
		KEY_P:
			_pause(not flights[0].drone.is_paused())
		KEY_ENTER, KEY_KP_ENTER:
			if versus:
				versus.start()
				Radio.say("rematch")
			else:
				for flight in flights:
					flight._unhandled_input(event)
		KEY_E:
			flights[0]._unhandled_input(event)
		KEY_F9:
			# One quality for both views.
			var level := Quality.next(Quality.level)
			for flight in flights:
				flight._set_quality(level)
			Radio.say("picture quality: " + level)
		KEY_SPACE:
			var pilot := keyboard_pilot()
			flights[pilot if pilot >= 0 else _keys_on]._unhandled_input(event)
		KEY_F5:
			# The line's release, in a tow: the keyboard pilot's too.
			var pilot := keyboard_pilot()
			flights[pilot if pilot >= 0 else _keys_on]._unhandled_input(event)
		_:
			if towing() and key.keycode >= KEY_1 and key.keycode <= KEY_9:
				# The field is the tug's, and so both players'.
				flights[0]._unhandled_input(event)
				return
			if versus and (key.keycode in [KEY_X, KEY_F2] or (key.keycode >= KEY_1 and key.keycode <= KEY_9)):
				Radio.say("not in a match")
				return
			flights[_keys_on]._unhandled_input(event)


func _pause(on: bool) -> void:
	for flight in flights:
		flight.drone.set_paused(on)


func _ask_to_leave(on: bool) -> void:
	_leaving = on
	if on:
		_paused_before = flights[0].drone.is_paused()
		_pause(true)
	elif not _paused_before:
		_pause(false)
	_show_panel(on)


func _panel_shown() -> bool:
	return _panel_layer != null


## The keys, over both halves; with the question whether to leave when asked.
func _show_panel(on: bool) -> void:
	if _panel_layer:
		_panel_layer.queue_free()
		_panel_layer = null
	if versus:
		versus.set_covered(on)
	if not on:
		return
	var k := Settings.text_scale()
	_panel_layer = CanvasLayer.new()
	_panel_layer.layer = 10
	add_child(_panel_layer)
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.03, 0.05, 0.8)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel_layer.add_child(shade)
	var centre := CenterContainer.new()
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel_layer.add_child(centre)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", roundi(22 * k))
	centre.add_child(box)
	var title := Label.new()
	title.text = "CONFIRM EXIT (Q)\nEsc: back to the flight" if _leaving else ("Two players: " + MATCH_NAMES[versus.mode] if versus else ("Two players: one tows, one is towed" if towing() else "Two players"))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", roundi(32 * k))
	if _leaving:
		title.modulate = Color(1.0, 0.6, 0.5)
	box.add_child(title)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", roundi(28 * k))
	box.add_child(grid)
	for line: Array in _keys():
		for column in 2:
			var label := Label.new()
			label.text = line[column]
			label.add_theme_font_size_override("font_size", roundi(19 * k))
			if column == 0:
				label.modulate = Color(1.0, 0.86, 0.45)
			grid.add_child(label)


## The keys as the panel lists them: in a match, with what it changes.
func _keys() -> Array:
	if towing():
		# (No course on the field: nothing to race round or to draw a line for.)
		return TOW_KEYS + KEYS.filter(func(line: Array) -> bool: return not line[0] in ["Enter", "F3"])
	if versus == null:
		return KEYS
	var lines: Array = MATCH_KEYS[versus.mode].duplicate()
	var changed := lines.map(func(line: Array) -> String: return line[0])
	for line: Array in KEYS:
		if not line[0] in changed and not (line[0] == "Space, R" and "R" in changed):
			lines.append(line)
		elif line[0] == "Space, R":
			lines.append(["Space", "arm / disarm (gamepad: A)"])
	return lines


func _shoot_and_quit(file: String, after: float) -> void:
	await get_tree().create_timer(after).timeout
	await RenderingServer.frame_post_draw
	var picture := get_window().get_texture().get_image()
	print("shot %s: %s, %d fps" % [file, error_string(picture.save_png(file)), Engine.get_frames_per_second()])
	get_tree().quit()
