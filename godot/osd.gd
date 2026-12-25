extends Control
## Flight displays drawn over the picture, one at a time (`mode`, the Y key):
##
## 1. analog: big blocky white characters with a black edge on a coarse
##    grid, the way a flight controller's on-screen display is burnt into
##    an analog video feed: battery, timer, a crosshair with a horizon bar,
##    speed, height, current, the way home.
## 2. digital: the small clean readouts of digital goggles, on dark rounded
##    plates along the bottom and the top, with a compass strip.
## 3. glass: the primary flight display of a business jet, laid over the
##    outside view the way its synthetic vision is: a pitch ladder that
##    lies on the real horizon, a roll scale, speed and altitude tapes, a
##    vertical speed scale, a compass tape, a flight path marker showing
##    where the craft is actually going, and a magenta diamond on the next
##    gate with a bug for it on the compass; with the flight director on
##    (F8, flight_director.gd), its command bars, speed and heading bugs.
##
## With the video to QGroundControl on (video_feed.gd), each of them shows
## the video link too: its signal as bars, the bitrate, and LOST or
## REACQUIRING when it goes, so that the pilot sees it fading first.
##
## Mode 0 is the plain text readout that main.gd keeps itself. main.gd sets
## the variables below every frame and this redraws.

const NAMES := ["plain text", "analog", "digital", "glass cockpit"]

var mode := 0
## The craft's attitude, and that of the camera when looking out of the
## craft (else the craft's again): the glass cockpit's ladder lies on the
## world as the camera sees it, the others show the craft itself.
var attitude := Basis()
var sight := Basis()
## The width the displays need, in pixels of a screen 1080 high.
const NEEDS_WIDTH := 1290.0

## Height of whatever else is written along the bottom of the screen, px.
var bottom := 0.0
## How far down from the top of the screen others write, px: the race
## readout in the middle, a match's standing in the right corner. What the
## display has there stands under them.
var top := 0.0
var top_right := 0.0
## And how far down a line written over the middle for a while reaches
## (the radio's, when it is that long), px: the glass cockpit's roll scale,
## which has no other place, is drawn smaller under it meanwhile.
var passing := 0.0
## What else stands over the display's bottom middle (the sticks,
## sticks.gd): the display's moving parts keep out of it.
var held := Rect2()
## For a test of the layout: while set, what is drawn is noted (`taken`).
var noting := false:
	set(on):
		noting = on
		if _still:
			_still.queue_redraw()
var _noted := []
var _noted_still := []
## Drawn now is something that moves about the picture (the pitch ladder,
## a mark on a gate): not noted.
var _loose := false
## Whether the gate's own marker is on the screen: then it is not named twice.
var target_marked := false
## The camera to project through for things that lie on the world (the
## flight path marker, the gate), or null when the view is not from on board.
var lens: Camera3D
## Vertical field of view of the picture, degrees.
var fov := 90.0
var armed := false
var state := ""
var paused := false
## A mode worth shouting about while flying: turtle, noclip.
var flag := ""
var throttle := 0.0
var velocity := Vector3.ZERO
var place := Vector3.ZERO
var above_ground := 0.0
var volts := 0.0
var amps := 0.0
var used_mah := 0.0
var home := Vector3.ZERO
var wind := Vector3.ZERO
var controller := ""
var craft := ""
var lap := ""
## The next gate of the race and what it is called, if there is a race.
var has_target := false
var target := Vector3.ZERO
var target_name := ""
## The flight director when on (glass cockpit only), else null.
var director: RefCounted
## The video link to the ground station (`VideoLink.get_stats()`) when the
## video is on, else empty: then nothing of it is shown.
var video := {}

var _cells := 0
var _flown := 0.0
var _load := 1.0
var _last_velocity := Vector3.ZERO
var _mono: Font
var _sans: Font
var _k := 1.0
var _frame := Basis()
## What does not move (plates, fixed scales, labels) is drawn once into its
## own canvas item behind the rest, and again only when the size, the mode
## or what it says changes: drawing it every frame cost the main thread
## about as much as all that moves.
var _still: Control
var _still_key := []
## Where the drawing helpers draw: this, or `_still` while it is drawn.
var _on: CanvasItem = self
## Plates by colour (a style box made once, not every frame).
var _plates := {}

const WHITE := Color(1, 1, 1)
const BLACK := Color(0, 0, 0)
const GREEN := Color(0.25, 1.0, 0.35)
const MAGENTA := Color(1.0, 0.25, 0.95)
const CYAN := Color(0.3, 0.95, 1.0)
const AMBER := Color(1.0, 0.75, 0.1)
const RED := Color(1.0, 0.2, 0.15)
const PLATE := Color(0.04, 0.05, 0.07, 0.55)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var mono := SystemFont.new()
	mono.font_names = PackedStringArray(["DejaVu Sans Mono", "Liberation Mono", "Noto Sans Mono", "monospace"])
	mono.font_weight = 700
	_mono = mono
	var sans := SystemFont.new()
	sans.font_names = PackedStringArray(["Inter", "Noto Sans", "DejaVu Sans", "sans-serif"])
	sans.font_weight = 500
	_sans = sans
	_still = Control.new()
	_still.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_still.show_behind_parent = true
	add_child(_still)
	_still.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_still.draw.connect(_draw_still)


## Call once a frame with the time flown since the last.
func advance(delta: float) -> void:
	var key := [mode, size, bottom, top, top_right, passing, controller, craft]
	if key != _still_key:
		_still_key = key
		_still.queue_redraw()
	if _cells == 0 and volts > 1.0:
		_cells = maxi(1, ceili(volts / 4.3))
	if delta > 0.0:
		if armed:
			_flown += delta
		# Load factor: what the pilot's seat would feel, in g.
		var felt := (velocity - _last_velocity) / delta + Vector3(0.0, 9.81, 0.0)
		_load = lerpf(_load, felt.dot(attitude.y) / 9.81, minf(1.0, delta * 8.0))
		_last_velocity = velocity
	queue_redraw()


func _draw() -> void:
	_k = _scale_for(size)
	_noted.clear()
	_frame = sight if mode == 3 else attitude
	match mode:
		1:
			_draw_analog()
		2:
			_draw_digital()
		3:
			_draw_glass()


func _draw_still() -> void:
	_k = _scale_for(size)
	_noted_still.clear()
	_on = _still
	match mode:
		1:
			_still_analog()
		2:
			_still_digital()
		3:
			_still_glass()
	_on = self


# --- What is shown ---------------------------------------------------------------

func _heading() -> float:
	var ahead := -_frame.z
	return fposmod(rad_to_deg(atan2(ahead.x, -ahead.z)), 360.0)


func _pitch() -> float:
	return rad_to_deg(asin(clampf(-_frame.z.y, -1.0, 1.0)))


func _roll() -> float:
	return atan2(-_frame.x.y, _frame.y.y)


func _bearing_to(point: Vector3) -> float:
	var to := point - place
	return fposmod(rad_to_deg(atan2(to.x, -to.z)), 360.0)


func _cell_volts() -> float:
	return volts / maxi(1, _cells)


func _clock(seconds: float) -> String:
	return "%02d:%02d" % [int(seconds) / 60, int(seconds) % 60]


func _warning() -> String:
	if paused:
		return "PAUSED"
	if not armed:
		return state.split("  |  ")[0] if flag == "" else (state.split(" (")[0] if flag.begins_with("TURTLE") else state.split("  |  ")[0] + " " + flag)
	if _cells > 0 and _cell_volts() < 3.3:
		return "LAND NOW"
	if _cells > 0 and _cell_volts() < 3.5:
		return "LOW BATTERY"
	return flag.strip_edges()


## Pixels a degree takes in the middle of the picture.
func _per_degree() -> float:
	return size.y * 0.5 / tan(deg_to_rad(fov) * 0.5) * deg_to_rad(1.0)


## Where a direction `aside` degrees right of the nose and `up` degrees above
## the horizon lies on the screen, for a display centred on `centre`.
func _on_horizon(centre: Vector2, aside: float, up: float, per_degree: float) -> Vector2:
	var roll := _roll()
	var along := Vector2(cos(roll), -sin(roll))
	var skyward := Vector2(-sin(roll), -cos(roll))
	return centre + along * aside * per_degree + skyward * (up - _pitch()) * per_degree


## Where a point of the world is on the screen, and whether it is ahead.
func _project(point: Vector3) -> Array:
	if lens == null or lens.is_position_behind(point):
		return [false, Vector2.ZERO]
	return [true, lens.unproject_position(point) * (size / get_viewport_rect().size)]


## The video link in short: [what it is doing ("off", "starting", "ideal",
## "lost", "reacquiring", "up"), signal bars 0 to 5, their colour].
## The bars stand for the margin over the receiver's sensitivity: five from
## the 18 dB the full bitrate needs, one in the last 3 dB before it goes.
func _link() -> Array:
	if str(video.get("failed", "")) != "":
		return ["off", 0, AMBER]
	var phase := str(video.get("phase", "starting"))
	if phase == "starting":
		return ["starting", 0, Color(1, 1, 1, 0.6)]
	if bool(video.get("ideal", false)):
		return ["ideal", 5, CYAN]
	if phase != "up":
		return [phase, 0, RED if phase == "lost" else AMBER]
	var margin := float(video.get("margin_db", 0.0))
	var bars := 1 + int(margin >= 3.0) + int(margin >= 6.0) + int(margin >= 10.0) + int(margin >= 18.0)
	return ["up", bars, GREEN if margin >= 10.0 else (AMBER if margin >= 3.0 else RED)]


## The bitrate in Mbit/s, as few figures as it takes.
func _mbit() -> String:
	var kbps := int(video.get("bitrate_kbps", 0))
	return "%d" % (kbps / 1000) if kbps % 1000 == 0 else "%.1f" % (kbps / 1000.0)


## Five signal bars rising to the right, their bottom left at `at`, `tall`
## px high: the first `lit` of them filled.
func _bars(at: Vector2, tall: float, lit: int, color: Color) -> void:
	var wide := tall * 0.22
	for i in 5:
		var h := tall * (i + 1) / 5.0
		var bar := Rect2(at + Vector2(i * wide * 1.45, -h), Vector2(wide, h))
		_on.draw_rect(bar.grow(_k), Color(0, 0, 0, 0.6))
		_on.draw_rect(bar, color if i < lit else Color(1, 1, 1, 0.22))


# --- Drawing helpers ------------------------------------------------------------

func _text(at: Vector2, text: String, points: float, color := WHITE, align := -1, font: Font = null, edge := 0.0) -> void:
	if font == null:
		font = _sans
	# (Never nothing: the engine will not draw a font of no size, and in a
	# window lower than what is written along its bottom, a test's of 64
	# px, the analog display's rows have no height.)
	var px := maxi(1, int(points * _k))
	var wide := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var from := at - Vector2(wide * (0.5 if align == 0 else (1.0 if align > 0 else 0.0)), 0.0)
	_note(text, Rect2(from.x, from.y - 0.75 * px, wide, 0.95 * px))
	if edge > 0.0:
		_on.draw_string_outline(font, from, text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, int(edge * _k), BLACK)
	_on.draw_string(font, from, text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, color)


## A line with a dark edge, so it shows against sky and ground alike.
func _stroke(a: Vector2, b: Vector2, color: Color, width := 2.0) -> void:
	_on.draw_line(a, b, Color(0, 0, 0, 0.7), (width + 2.0) * _k, true)
	_on.draw_line(a, b, color, width * _k, true)


func _plate(rect: Rect2, color := PLATE) -> void:
	var box: StyleBoxFlat = _plates.get(color)
	if box == null:
		box = StyleBoxFlat.new()
		box.bg_color = color
		_plates[color] = box
	if box.corner_radius_top_left != int(8 * _k):
		box.set_corner_radius_all(int(8 * _k))
	_on.draw_style_box(box, rect)
	_note("plate", rect)


## For `taken`: `what` is drawn in `rect`.
func _note(what: String, rect: Rect2) -> void:
	if noting and not _loose and what != "":
		(_noted_still if _on == _still else _noted).append(["osd:" + what, rect])


func _ring(centre: Vector2, radius: float, color: Color, width := 2.0, from := 0.0, to := TAU) -> void:
	_on.draw_arc(centre, radius, from, to, 48, Color(0, 0, 0, 0.7), (width + 2.0) * _k, true)
	_on.draw_arc(centre, radius, from, to, 48, color, width * _k, true)


# --- Analog ---------------------------------------------------------------------

## A grid of 30 columns by 16 rows of characters, as an analog display has:
## its cell, and a writer of text into it.
func _analog_grid() -> Array:
	var rows := _analog_rows()
	var cell := Vector2(size.x / 30.0, rows.y)
	var points := cell.y * 0.62 / _k
	var put := func(column: float, row: float, text: String, align := -1, color := WHITE) -> void:
		_text(Vector2(column * cell.x, rows.x + (row + 0.75) * cell.y), text, points, color, align, _mono, 5.0)
	return [cell, put, rows.x]


## Where the grid's rows begin, and how high one is, px. Its first row is
## empty, and others may write there (the race readout, a match's
## standing). Where they write further down, the rows begin a row above
## their end and are lower.
func _analog_rows() -> Vector2:
	var tall := maxf(1.0, (size.y - bottom) / 16.0)
	var under := maxf(top, top_right)
	if under <= tall:
		return Vector2(0.0, tall)
	tall = maxf(1.0, (size.y - bottom - under) / 15.0)
	return Vector2(under - tall, tall)


func _still_analog() -> void:
	var grid := _analog_grid()
	var cell: Vector2 = grid[0]
	var put: Callable = grid[1]
	put.call(15, 2, controller.to_upper().substr(0, 14), 0)
	put.call(1, 8, "KMH")
	put.call(29, 8, "ALT M", 1)
	put.call(15, 14, craft.to_upper(), 0)
	# The crosshair.
	var centre := size * 0.5
	var mark := cell.x * 0.35
	_stroke(centre - Vector2(mark * 2.2, 0), centre - Vector2(mark * 0.8, 0), WHITE, 3.0)
	_stroke(centre + Vector2(mark * 0.8, 0), centre + Vector2(mark * 2.2, 0), WHITE, 3.0)
	_stroke(centre - Vector2(0, mark * 0.5), centre + Vector2(0, mark * 0.5), WHITE, 3.0)


func _draw_analog() -> void:
	var grid := _analog_grid()
	var cell: Vector2 = grid[0]
	var put: Callable = grid[1]
	var low := _cells > 0 and _cell_volts() < 3.5
	var blink := fmod(Time.get_ticks_msec() / 1000.0, 1.0) < 0.5
	if not low or blink:
		put.call(1, 1, "%4.1fV" % volts)
	put.call(1, 2, "%4.2fV" % _cell_volts())
	put.call(29, 1, "FLY " + _clock(_flown), 1)
	put.call(1, 7, "%3d" % roundi(velocity.length() * 3.6))
	put.call(29, 7, "%5.1f" % place.y, 1)
	put.call(1, 13, "%4dMAH" % roundi(used_mah))
	put.call(1, 14, "%5.1fA" % amps)
	put.call(15, 13, "THR %3d" % roundi(throttle * 100.0), 0)
	# The way home: how far, and an arrow turned towards it.
	var away := Vector2(home.x - place.x, home.z - place.z).length()
	put.call(29, 14, "%4dM" % roundi(away), 1)
	var turn := deg_to_rad(_bearing_to(home) - _heading())
	var from: float = grid[2]
	var hub := Vector2(27.3 * cell.x, from + 13.5 * cell.y)
	var arm := cell.y * 0.38
	_note("way home", Rect2(hub - Vector2(arm, arm), 2.0 * Vector2(arm, arm)))
	var tip := hub + Vector2(sin(turn), -cos(turn)) * arm
	for side: float in [-2.5, 2.5]:
		_stroke(tip, hub + Vector2(sin(turn + side), -cos(turn + side)) * arm, WHITE, 3.0)
	# What is wrong, under the crosshair; over it where the sticks are shown
	# (they stand where it would be written).
	var wrong := 5 if held.has_area() else 10
	var warning := _warning()
	if warning != "" and (blink or not armed):
		put.call(15, wrong, warning, 0)
	if lap != "":
		put.call(15, 3, lap.to_upper().split("\n")[0], 0)
	if not video.is_empty():
		# The video link, below the cell voltage: bars and the bitrate.
		var link := _link()
		match link[0]:
			"up", "ideal":
				_bars(Vector2(1.1 * cell.x, from + 3.75 * cell.y), cell.y * 0.6, link[1], WHITE)
				put.call(2.4, 3, _mbit() + "M" + (" ID" if link[0] == "ideal" else ""))
			"lost":
				if blink:
					put.call(1, 3, "VID LOST")
					put.call(15, wrong + 1, "VIDEO LOST", 0)
			"reacquiring":
				put.call(1, 3, "VID ACQ")
			_:
				put.call(1, 3, "VID " + ("OFF" if link[0] == "off" else "..."))
	# A horizon bar that tilts and slides about the crosshair.
	var centre := size * 0.5
	var per_degree := cell.y * 0.12
	for piece in range(-4, 4):
		if piece == -1 or piece == 0:
			continue
		var a := _on_horizon(centre, (piece + 0.15) * cell.x / per_degree, 0.0, per_degree)
		var b := _on_horizon(centre, (piece + 0.85) * cell.x / per_degree, 0.0, per_degree)
		if absf(a.y - centre.y) < cell.y * 4.0:
			_stroke(a, b, WHITE, 3.0)


# --- Digital --------------------------------------------------------------------

## The compass strip in the middle of the top: under the race readout.
func _digital_compass_strip() -> Rect2:
	var k := _k
	return Rect2(size.x * 0.5 - 260 * k, maxf(18.0 * k + 74 * k, top + 12 * k), 520 * k, 34 * k)


func _still_digital() -> void:
	var k := _k
	var pad := 18.0 * k
	var tall := 46.0 * k
	var base := size.y - bottom - pad - tall
	# Bottom left: the battery.
	_plate(Rect2(pad, base, 330 * k, tall))
	var cell := Rect2(pad + 14 * k, base + 13 * k, 44 * k, 20 * k)
	_on.draw_rect(cell, WHITE, false, 2.0 * k)
	_on.draw_rect(Rect2(cell.end.x, cell.position.y + 6 * k, 4 * k, 8 * k), WHITE)
	# Bottom middle, bottom right, the compass strip, the armed state.
	var wide := 560.0 * k
	var mid := Rect2((size.x - wide) * 0.5, base, wide, tall)
	_plate(mid)
	var names := ["D", "H", "H.S", "V.S"]
	for i in names.size():
		_text(Vector2(mid.position.x + (i + 0.08) * wide / names.size(), base + 31 * k), names[i], 13, Color(1, 1, 1, 0.6))
	_plate(Rect2(size.x - pad - 250 * k, base, 250 * k, tall))
	var strip := _digital_compass_strip()
	_plate(strip)
	_on.draw_line(Vector2(strip.get_center().x, strip.position.y), Vector2(strip.get_center().x, strip.position.y + 8 * k), WHITE, 2.0 * k)
	_plate(Rect2(pad, pad, 250 * k, 34 * k))


func _draw_digital() -> void:
	var k := _k
	var pad := 18.0 * k
	var tall := 46.0 * k
	var base := size.y - bottom - pad - tall
	var low := _cells > 0 and _cell_volts() < 3.5
	# Bottom left: the battery (its plate and outline are still).
	var cell := Rect2(pad + 14 * k, base + 13 * k, 44 * k, 20 * k)
	var left := clampf((_cell_volts() - 3.3) / 0.9, 0.0, 1.0)
	_on.draw_rect(Rect2(cell.position + Vector2(3, 3) * k, Vector2((cell.size.x - 6 * k) * left, cell.size.y - 6 * k)), RED if low else GREEN)
	_text(Vector2(pad + 72 * k, base + 31 * k), "%.1f V" % volts, 19, RED if low else WHITE)
	_text(Vector2(pad + 150 * k, base + 31 * k), "%.2f V" % _cell_volts(), 15, Color(1, 1, 1, 0.75))
	_text(Vector2(pad + 318 * k, base + 31 * k), "%d mAh" % roundi(used_mah), 15, Color(1, 1, 1, 0.75), 1)
	# Bottom middle: distance, height, speeds.
	var wide := 560.0 * k
	var mid := Rect2((size.x - wide) * 0.5, base, wide, tall)
	var away := Vector2(home.x - place.x, home.z - place.z).length()
	var items := [["D", "%d m" % roundi(away)], ["H", "%.1f m" % place.y], ["H.S", "%.0f km/h" % (Vector2(velocity.x, velocity.z).length() * 3.6)], ["V.S", "%+.1f m/s" % velocity.y]]
	for i in items.size():
		var x := mid.position.x + (i + 0.08) * wide / items.size()
		_text(Vector2(x + 40 * k, base + 31 * k), items[i][1], 19)
	# Bottom right: time flown and throttle.
	_text(Vector2(size.x - pad - 236 * k, base + 31 * k), _clock(_flown), 19)
	_text(Vector2(size.x - pad - 14 * k, base + 31 * k), "%d %%  %.0f A" % [roundi(throttle * 100.0), amps], 15, Color(1, 1, 1, 0.75), 1)
	# Top: a compass strip with home on it, the mode on the left.
	var strip := _digital_compass_strip()
	var heading := _heading()
	var per_degree := strip.size.x / 120.0
	for mark in range(0, 360, 15):
		var off := wrapf(mark - heading, -180.0, 180.0)
		if absf(off) > 56.0:
			continue
		var x := strip.get_center().x + off * per_degree
		if mark % 45 == 0:
			_text(Vector2(x, strip.position.y + 23 * k), ["N", "NE", "E", "SE", "S", "SW", "W", "NW"][mark / 45], 14, WHITE, 0)
		else:
			_on.draw_line(Vector2(x, strip.position.y + 12 * k), Vector2(x, strip.position.y + 22 * k), Color(1, 1, 1, 0.6), 1.5 * k)
	var to_home := clampf(wrapf(_bearing_to(home) - heading, -180.0, 180.0), -58.0, 58.0)
	var hx := strip.get_center().x + to_home * per_degree
	_on.draw_colored_polygon(PackedVector2Array([Vector2(hx, strip.end.y - 2 * k), Vector2(hx - 8 * k, strip.end.y + 11 * k), Vector2(hx + 8 * k, strip.end.y + 11 * k)]), AMBER)
	_note("home", Rect2(hx - 8 * k, strip.end.y, 16 * k, 11 * k))
	_text(Vector2(hx, strip.end.y + 28 * k), "H", 13, AMBER, 0, null, 3.0)
	_text(Vector2(pad + 14 * k, pad + 23 * k), ("ARMED" if armed else "DISARMED") + "  ·  " + controller, 14, GREEN if armed else AMBER)
	if lap != "":
		_text(Vector2(size.x - pad, pad + 23 * k), lap.split("\n")[0], 15, WHITE, 1, null, 4.0)
	if not video.is_empty():
		# The video link, under the armed state.
		var link := _link()
		var plate := Rect2(pad, pad + 42 * k, 250 * k, 34 * k)
		_plate(plate, Color(0.5, 0.05, 0.03, 0.7) if link[0] == "lost" else PLATE)
		_bars(Vector2(pad + 14 * k, plate.end.y - 8 * k), 18 * k, link[1], link[2])
		var said: String = {"lost": "VIDEO LOST", "reacquiring": "REACQUIRING", "off": "video off", "starting": "video starting"}.get(link[0], "")
		if said == "":
			said = "%s Mbps  ·  %.0f dBm" % [_mbit(), float(video.get("signal_dbm", 0.0))]
			if link[0] == "ideal":
				said = "%s Mbps  ·  ideal link" % _mbit()
		_text(Vector2(pad + 62 * k, pad + 65 * k), said, 14, WHITE if link[0] in ["up", "lost"] else link[2])
	var warning := _warning()
	if warning != "":
		var box := Rect2(size.x * 0.5 - 220 * k, size.y * 0.3, 440 * k, 44 * k)
		_plate(box, Color(0.5, 0.05, 0.03, 0.7) if armed else PLATE)
		_text(Vector2(size.x * 0.5, box.position.y + 30 * k), warning, 17, WHITE, 0)
	# A thin level line.
	var centre := size * 0.5
	var degree := 6.0 * k
	_stroke(_on_horizon(centre, -22.0, 0.0, degree), _on_horizon(centre, -6.0, 0.0, degree), Color(1, 1, 1, 0.85), 1.5)
	_stroke(_on_horizon(centre, 6.0, 0.0, degree), _on_horizon(centre, 22.0, 0.0, degree), Color(1, 1, 1, 0.85), 1.5)
	_on.draw_circle(centre, 2.5 * k, WHITE)


# --- Glass ----------------------------------------------------------------------

## The tapes' rectangles: speed, altitude, vertical speed.
func _glass_tape_rects(centre: Vector2) -> Array[Rect2]:
	var tall := size.y * 0.46
	var off := minf(size.x * 0.30, size.y * 0.55)
	var left := Rect2(centre.x - off - 92 * _k, centre.y - tall * 0.5, 92 * _k, tall)
	var right := Rect2(centre.x + off, centre.y - tall * 0.5, 104 * _k, tall)
	var scale := Rect2(right.end.x + 10 * _k, centre.y - tall * 0.32, 34 * _k, tall * 0.64)
	return [left, right, scale]


func _glass_compass_strip(centre: Vector2) -> Rect2:
	return Rect2(centre.x - 300 * _k, size.y - bottom - 96 * _k, 600 * _k, 44 * _k)


## The radius of the roll scale's arc: under the race readout.
func _glass_arc() -> float:
	return maxf(60.0 * _k, minf(size.y * 0.36, size.y * 0.5 - maxf(top, passing) - 24.0 * _k))


## Where the lines in the top right corner begin: under a match's standing.
func _glass_top_right() -> float:
	return maxf(22.0 * _k, top_right + 2.0 * _k)


## Where the power ring is (bottom left).
func _glass_power_hub() -> Vector2:
	var pad := 22.0 * _k
	return Vector2(pad + 62 * _k, size.y - bottom - pad - 70 * _k)


func _still_glass() -> void:
	var k := _k
	var centre := size * 0.5
	var pad := 22.0 * k
	# The roll scale's arc and marks.
	var arc := _glass_arc()
	_note("roll scale", Rect2(centre.x - 30 * k, centre.y - arc - 16 * k, 60 * k, 20 * k))
	_ring(centre, arc, WHITE, 1.5, -PI * 0.5 - deg_to_rad(60.0), -PI * 0.5 + deg_to_rad(60.0))
	for mark: float in [-60.0, -45.0, -30.0, -20.0, -10.0, 0.0, 10.0, 20.0, 30.0, 45.0, 60.0]:
		var dir := Vector2(sin(deg_to_rad(mark)), -cos(deg_to_rad(mark)))
		_stroke(centre + dir * arc, centre + dir * (arc + (16.0 if fmod(absf(mark), 30.0) < 0.1 else 9.0) * k), WHITE, 1.5)
	# The tapes' plates and names, the vertical speed's scale.
	var tapes := _glass_tape_rects(centre)
	var left := tapes[0]
	var right := tapes[1]
	var scale := tapes[2]
	_plate(left, Color(0.04, 0.05, 0.07, 0.42))
	_text(Vector2(left.get_center().x, left.position.y - 10 * k), "KM/H", 13, CYAN, 0, null, 3.0)
	_plate(right, Color(0.04, 0.05, 0.07, 0.42))
	_text(Vector2(right.get_center().x, right.position.y - 10 * k), "ALT M", 13, CYAN, 0, null, 3.0)
	_plate(scale, Color(0.04, 0.05, 0.07, 0.42))
	for mark: float in [-10.0, -5.0, 0.0, 5.0, 10.0]:
		var y := scale.get_center().y - mark / 10.0 * scale.size.y * 0.46
		_on.draw_line(Vector2(scale.position.x, y), Vector2(scale.position.x + 9 * k, y), WHITE, 1.5 * k)
	_plate(_glass_compass_strip(centre), Color(0.04, 0.05, 0.07, 0.42))
	# The corners: what flies it, the power ring and its names, the craft.
	_text(Vector2(pad, pad + 16 * k), controller.to_upper(), 15, GREEN, -1, null, 3.0)
	var hub := _glass_power_hub()
	_note("power", Rect2(hub - Vector2(52, 52) * k, Vector2(104, 104) * k))
	_ring(hub, 50 * k, Color(1, 1, 1, 0.5), 2.0, PI * 0.75, PI * 2.25)
	_text(hub + Vector2(0, 30) * k, "THR %", 12, CYAN, 0, null, 3.0)
	var names := ["BAT", "CELL", "CUR", "USED"]
	for i in names.size():
		_text(Vector2(hub.x + 74 * k, hub.y - 34 * k + i * 24 * k), names[i], 12, CYAN, -1, null, 3.0)
	_text(Vector2(size.x - pad, size.y - bottom - pad - 8 * k), craft.to_upper(), 13, Color(1, 1, 1, 0.7), 1, null, 3.0)


func _draw_glass() -> void:
	var k := _k
	var centre := size * 0.5
	var per_degree := _per_degree()
	var pitch := _pitch()
	var roll := _roll()
	# The horizon and the pitch ladder, lying on the world.
	var step := 5.0 if per_degree > 14.0 * k else 10.0
	var reach := size.y * 0.30
	if held.has_area():
		# The ladder ends over the sticks.
		reach = clampf(held.position.y - centre.y - 24.0 * k, 60.0 * k, reach)
	_loose = true
	var horizon_a := _on_horizon(centre, -size.x / per_degree, 0.0, per_degree)
	var horizon_b := _on_horizon(centre, size.x / per_degree, 0.0, per_degree)
	if absf(pitch) * per_degree < size.y * 0.6:
		_stroke(horizon_a, horizon_b, Color(1, 1, 1, 0.9), 1.5)
	var rung := -90.0
	while rung <= 90.0:
		var middle := _on_horizon(centre, 0.0, rung, per_degree)
		if rung != 0.0 and middle.distance_to(centre) < reach:
			var half := (70.0 if fmod(absf(rung), 10.0) < 0.1 else 35.0) * k / per_degree
			var a := _on_horizon(centre, -half, rung, per_degree)
			var b := _on_horizon(centre, half, rung, per_degree)
			var gap := (b - a) * 0.3
			_stroke(a, a + gap, WHITE if rung > 0.0 else CYAN, 2.0)
			_stroke(b - gap, b, WHITE if rung > 0.0 else CYAN, 2.0)
			if fmod(absf(rung), 10.0) < 0.1:
				_text(a - Vector2(34, -6) * k, "%d" % absf(rung), 14, WHITE, -1, null, 3.0)
				_text(b + Vector2(8, 6) * k, "%d" % absf(rung), 14, WHITE, -1, null, 3.0)
		rung += step
	_loose = false
	# The craft's own mark: fixed in the middle.
	for hand: float in [-1.0, 1.0]:
		_stroke(centre + Vector2(hand * 70, 0) * k, centre + Vector2(hand * 26, 0) * k, AMBER, 4.0)
		_stroke(centre + Vector2(hand * 26, 0) * k, centre + Vector2(hand * 26, 12) * k, AMBER, 4.0)
	_on.draw_rect(Rect2(centre - Vector2(3, 3) * k, Vector2(6, 6) * k), AMBER)
	# The roll scale's pointer (its arc is still): it stays skyward.
	var arc := _glass_arc()
	var sky := Vector2(-sin(roll), -cos(roll))
	var across := Vector2(sky.y, -sky.x)
	_on.draw_colored_polygon(PackedVector2Array([centre + sky * (arc - 2 * k), centre + sky * (arc - 18 * k) + across * 9 * k, centre + sky * (arc - 18 * k) - across * 9 * k]), AMBER if absf(rad_to_deg(roll)) > 60.0 else WHITE)
	# Where the craft is going, and the next gate.
	if velocity.length() > 1.5:
		var going: Array = _project(place + velocity.normalized() * 200.0)
		if going[0]:
			var at: Vector2 = going[1]
			_ring(at, 9 * k, GREEN, 2.0)
			_stroke(at - Vector2(26, 0) * k, at - Vector2(9, 0) * k, GREEN, 2.0)
			_stroke(at + Vector2(9, 0) * k, at + Vector2(26, 0) * k, GREEN, 2.0)
			_stroke(at - Vector2(0, 9) * k, at - Vector2(0, 18) * k, GREEN, 2.0)
	if has_target:
		var gate: Array = _project(target)
		if gate[0]:
			var at: Vector2 = gate[1]
			var d := 13.0 * k
			for i in 4:
				var corners := [Vector2(0, -d), Vector2(d, 0), Vector2(0, d), Vector2(-d, 0)]
				_stroke(at + corners[i], at + corners[(i + 1) % 4], MAGENTA, 2.0)
			if not target_marked:
				_loose = true
				_text(at + Vector2(0, d + 20 * k), "%s  %d m" % [target_name, roundi(target.distance_to(place))], 14, MAGENTA, 0, null, 3.0)
				_loose = false
	if director:
		_glass_director(centre, per_degree)
	_glass_tapes(centre)
	_glass_compass(centre)
	_glass_corners()


## The flight director's command bars, crossing the craft's mark where the
## craft flies as commanded: the level bar is above the mark for more nose
## up, the upright one right of it for more bank right. The point chased is
## a small ring on the view. Without a path to follow, only its label.
func _glass_director(centre: Vector2, per_degree: float) -> void:
	var k := _k
	var fd = director
	# Named under the armed state, top left.
	var label_at := Vector2(22, 86) * k
	if fd.source == 0:
		_text(label_at, "FD: NO PATH", 15, AMBER, -1, null, 3.0)
		return
	var reach := 150.0 * k
	var dx := clampf(wrapf(fd.bank - fd.now_bank, -180.0, 180.0) / 25.0, -1.0, 1.0) * reach
	var dy := -clampf((fd.pitch - fd.now_pitch) * per_degree, -reach, reach)
	var half := 110.0 * k
	_stroke(centre + Vector2(-half, dy), centre + Vector2(half, dy), MAGENTA, 3.0)
	_stroke(centre + Vector2(dx, -half), centre + Vector2(dx, half), MAGENTA, 3.0)
	_text(label_at, "FD  " + fd.label, 15, MAGENTA, -1, null, 3.0)
	var seen: Array = _project(fd.aim)
	if seen[0]:
		_ring(seen[1], 6 * k, MAGENTA, 2.0)


## A moving scale in `rect` (its plate is still): `value` stays level with
## the middle of it.
func _tape(rect: Rect2, value: float, span: float, minor: float, major: float, ticks_right: bool, lowest := -1e9) -> void:
	var per_unit := rect.size.y / span
	var mark := floorf((value - span * 0.5) / minor) * minor
	while mark <= value + span * 0.5:
		var y := rect.get_center().y - (mark - value) * per_unit
		if mark >= lowest and y > rect.position.y + 4 * _k and y < rect.end.y - 4 * _k:
			var big := absf(fmod(absf(mark) + major * 0.5, major) - major * 0.5) < minor * 0.1
			var edge := rect.end.x if ticks_right else rect.position.x
			var inward := -1.0 if ticks_right else 1.0
			_on.draw_line(Vector2(edge, y), Vector2(edge + inward * (14.0 if big else 7.0) * _k, y), WHITE, 1.5 * _k)
			if big:
				_text(Vector2(edge + inward * 20 * _k, y + 6 * _k), "%d" % roundi(mark), 15, WHITE, 1 if ticks_right else -1)
		mark += minor


## The box over a tape with the value itself in it.
func _tape_box(rect: Rect2, text: String, color: Color) -> void:
	var box := Rect2(rect.position.x - 4 * _k, rect.get_center().y - 19 * _k, rect.size.x + 8 * _k, 38 * _k)
	_on.draw_rect(box, Color(0, 0, 0, 0.85))
	_on.draw_rect(box, WHITE, false, 1.5 * _k)
	_text(Vector2(box.get_center().x, box.position.y + 28 * _k), text, 22, color, 0)


func _glass_tapes(centre: Vector2) -> void:
	var k := _k
	var tapes := _glass_tape_rects(centre)
	# Speed, km/h.
	var speed := velocity.length() * 3.6
	var left := tapes[0]
	_tape(left, speed, 80.0, 5.0, 20.0, true, 0.0)
	if director and director.source != 0:
		# The flight director's speed: a bug on the tape (at its end when
		# off it) and the number over it.
		var want: float = director.speed * 3.6
		var y := clampf(left.get_center().y - (want - speed) * left.size.y / 80.0, left.position.y, left.end.y)
		var x := left.end.x
		_on.draw_colored_polygon(PackedVector2Array([Vector2(x - 2 * k, y), Vector2(x + 12 * k, y - 9 * k), Vector2(x + 12 * k, y + 9 * k)]), MAGENTA)
		_text(Vector2(left.get_center().x, left.position.y - 34 * k), "%d" % roundi(want), 15, MAGENTA, 0, null, 3.0)
	_tape_box(left, "%d" % roundi(speed), GREEN)
	_text(Vector2(left.get_center().x, left.end.y + 22 * k), "GS %d" % roundi(Vector2(velocity.x, velocity.z).length() * 3.6), 14, WHITE, 0, null, 3.0)
	# Altitude, m, and the height over the ground below.
	var right := tapes[1]
	_tape(right, place.y, 60.0, 2.0, 10.0, false)
	_tape_box(right, "%.1f" % place.y, GREEN)
	_text(Vector2(right.get_center().x, right.end.y + 22 * k), "RA %.1f" % above_ground, 14, AMBER if above_ground < 2.0 and armed else WHITE, 0, null, 3.0)
	# Vertical speed: a pointer on a scale of +-10 m/s.
	var scale := tapes[2]
	var rate := clampf(velocity.y, -10.0, 10.0)
	var y_rate := scale.get_center().y - rate / 10.0 * scale.size.y * 0.46
	_on.draw_line(Vector2(scale.end.x, scale.get_center().y), Vector2(scale.position.x + 4 * k, y_rate), GREEN, 3.0 * k, true)
	_text(Vector2(scale.get_center().x, scale.position.y - 10 * k), "%+.1f" % velocity.y, 14, GREEN, 0, null, 3.0)


func _glass_compass(centre: Vector2) -> void:
	var k := _k
	var heading := _heading()
	var strip := _glass_compass_strip(centre)
	var per_degree := strip.size.x / 90.0
	for mark in range(0, 360, 5):
		var off := wrapf(mark - heading, -180.0, 180.0)
		if absf(off) > 43.0:
			continue
		var x := strip.get_center().x + off * per_degree
		var big := mark % 10 == 0
		_on.draw_line(Vector2(x, strip.position.y), Vector2(x, strip.position.y + (12.0 if big else 6.0) * k), WHITE, 1.5 * k)
		if mark % 30 == 0:
			var name: String = {0: "N", 90: "E", 180: "S", 270: "W"}.get(mark, "%d" % (mark / 10))
			_text(Vector2(x, strip.position.y + 34 * k), name, 16, WHITE, 0)
	var box := Rect2(strip.get_center().x - 36 * k, strip.position.y - 34 * k, 72 * k, 32 * k)
	_note("heading", box)
	_on.draw_rect(box, Color(0, 0, 0, 0.85))
	_on.draw_rect(box, WHITE, false, 1.5 * k)
	_text(Vector2(box.get_center().x, box.position.y + 24 * k), "%03d" % (roundi(heading) % 360), 19, GREEN, 0)
	if director and director.source != 0:
		# The flight director's heading: a hollow bug under the strip.
		var off := clampf(wrapf(director.heading - heading, -180.0, 180.0), -44.0, 44.0)
		var x := strip.get_center().x + off * per_degree
		var y := strip.end.y
		_stroke(Vector2(x, y - 2 * k), Vector2(x - 8 * k, y + 11 * k), MAGENTA, 2.0)
		_stroke(Vector2(x - 8 * k, y + 11 * k), Vector2(x + 8 * k, y + 11 * k), MAGENTA, 2.0)
		_stroke(Vector2(x + 8 * k, y + 11 * k), Vector2(x, y - 2 * k), MAGENTA, 2.0)
	# Bugs: magenta for the next gate, cyan for home.
	for bug: Array in [[has_target, target, MAGENTA], [true, home, CYAN]]:
		if not bug[0]:
			continue
		var off := clampf(wrapf(_bearing_to(bug[1]) - heading, -180.0, 180.0), -44.0, 44.0)
		var x := strip.get_center().x + off * per_degree
		_on.draw_colored_polygon(PackedVector2Array([Vector2(x, strip.position.y + 2 * k), Vector2(x - 8 * k, strip.position.y - 11 * k), Vector2(x + 8 * k, strip.position.y - 11 * k)]), bug[2])


func _glass_corners() -> void:
	var k := _k
	var pad := 22.0 * k
	# Top left: whether it is live (under what flies it, which is still).
	_text(Vector2(pad, pad + 40 * k), "ARMED" if armed else "DISARMED", 15, GREEN if armed else AMBER, -1, null, 3.0)
	var warning := _warning()
	if warning != "" and armed:
		_text(Vector2(size.x * 0.5, size.y * 0.2), warning, 22, RED, 0, null, 4.0)
	elif warning != "" and warning != "DISARMED":
		_text(Vector2(size.x * 0.5, size.y * 0.2), warning, 18, AMBER, 0, null, 4.0)
	var corner := _glass_top_right()
	if lap != "":
		_text(Vector2(size.x - pad, corner + 16 * k), lap.split("\n")[0], 15, WHITE, 1, null, 3.0)
	_text(Vector2(size.x - pad, corner + 40 * k), "T+ " + _clock(_flown), 15, WHITE, 1, null, 3.0)
	if not video.is_empty():
		# The video link, under the clock: bars, bitrate and signal; when it
		# goes, said in the middle as well.
		var link := _link()
		var line := ""
		match link[0]:
			"up":
				line = "VID %s MBPS  %.0f DBM" % [_mbit(), float(video.get("signal_dbm", 0.0))]
			"ideal":
				line = "VID %s MBPS  IDEAL" % _mbit()
			"lost":
				line = "VIDEO LOST"
			"reacquiring":
				line = "VIDEO REACQ"
			"off":
				line = "VIDEO OFF"
			_:
				line = "VIDEO ..."
		_text(Vector2(size.x - pad, corner + 64 * k), line, 15, link[2], 1, null, 3.0)
		var wide := _sans.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, int(15 * k)).x
		_bars(Vector2(size.x - pad - wide - 36 * k, corner + 64 * k), 16 * k, link[1], link[2])
		if link[0] in ["lost", "reacquiring"] and fmod(Time.get_ticks_msec() / 1000.0, 1.0) < 0.6:
			_text(Vector2(size.x * 0.5, size.y * 0.27), "VIDEO LINK LOST" if link[0] == "lost" else "VIDEO REACQUIRING", 20, link[2], 0, null, 4.0)
	# Bottom left: power, as an engine page has it (the ring's track and
	# the names are still).
	var hub := _glass_power_hub()
	var from := PI * 0.75
	var sweep := PI * 1.5
	if throttle > 0.005:
		_ring(hub, 50 * k, AMBER if throttle > 0.9 else GREEN, 5.0, from, from + sweep * clampf(throttle, 0.0, 1.0))
	if director and director.source != 0 and director.throttle >= 0.0:
		# The flight director's throttle: a tick across the ring.
		var a: float = from + sweep * clampf(director.throttle, 0.0, 1.0)
		var dir := Vector2(cos(a), sin(a))
		_stroke(hub + dir * 40 * k, hub + dir * 60 * k, MAGENTA, 3.0)
	_text(hub + Vector2(0, 8) * k, "%d" % roundi(throttle * 100.0), 22, WHITE, 0, null, 3.0)
	var low := _cells > 0 and _cell_volts() < 3.5
	var column := hub.x + 74 * k
	var rows := [["BAT", "%.1f V" % volts, RED if low else WHITE], ["CELL", "%.2f V" % _cell_volts(), RED if low else WHITE], ["CUR", "%.0f A" % amps, WHITE], ["USED", "%d mAh" % roundi(used_mah), WHITE]]
	for i in rows.size():
		var y := hub.y - 34 * k + i * 24 * k
		_text(Vector2(column + 52 * k, y), rows[i][1], 16, rows[i][2], -1, null, 3.0)
	# Bottom right: wind, load, the way home.
	var right := size.x - pad
	var floor_y := size.y - bottom - pad
	var blows := Vector2(wind.x, wind.z)
	if blows.length() > 0.05:
		var hub_w := Vector2(right - 40 * k, floor_y - 122 * k)
		_note("wind", Rect2(hub_w - Vector2(24, 24) * k, Vector2(48, 48) * k))
		# Turned so that up is the way the nose points.
		var turn := atan2(blows.x, -blows.y) - deg_to_rad(_heading())
		var dir := Vector2(sin(turn), -cos(turn))
		_stroke(hub_w - dir * 22 * k, hub_w + dir * 22 * k, CYAN, 2.0)
		for side: float in [-2.6, 2.6]:
			_stroke(hub_w + dir * 22 * k, hub_w + dir * 22 * k + Vector2(sin(turn + side), -cos(turn + side)) * 12 * k, CYAN, 2.0)
		_text(Vector2(right - 80 * k, floor_y - 114 * k), "WIND %d" % roundi(blows.length() * 3.6), 14, CYAN, 1, null, 3.0)
	_text(Vector2(right, floor_y - 58 * k), "G %.1f" % _load, 16, AMBER if absf(_load) > 6.0 else WHITE, 1, null, 3.0)
	_text(Vector2(right, floor_y - 32 * k), "HOME %03d  %d m" % [roundi(_bearing_to(home)) % 360, roundi(Vector2(home.x - place.x, home.z - place.z).length())], 14, CYAN, 1, null, 3.0)


# --- For what else is written over the flight ------------------------------------

## How high over the bottom of the screen the display reaches between `from`
## and `to` px across it: what stands over the display there (the sticks)
## stands above that. `bottom` where it has nothing.
func taken_below(from: float, to: float) -> float:
	var k := _scale_for(size)
	if not visible:
		return bottom
	match mode:
		1:
			# Its two last rows of characters: the current on the left,
			# the throttle and the craft in the middle, the way home on
			# the right.
			var rows := _analog_rows()
			var cell := size.x / 30.0
			var letter := _analog_letter()
			if from < cell + 8.0 * letter or to > minf(27.3, 29.0 - 6.0 * letter / cell) * cell - 0.4 * rows.y \
					or (to > 0.5 * (size.x - middle()) and from < 0.5 * (size.x + middle())):
				return size.y - rows.x - 13.0 * rows.y
		2:
			var pad := 18.0 * k
			for plate: Vector2 in [Vector2(pad, pad + 330 * k), Vector2((size.x - 560 * k) * 0.5, (size.x + 560 * k) * 0.5), Vector2(size.x - pad - 250 * k, size.x - pad)]:
				if to > plate.x and from < plate.y:
					return bottom + pad + 46.0 * k
		3:
			var pad := 22.0 * k
			var most := bottom
			# The power ring and its numbers, the compass with the heading
			# over it, the wind and the way home.
			if from < pad + 300 * k:
				most = maxf(most, bottom + pad + 124 * k)
			if to > size.x * 0.5 - 300 * k and from < size.x * 0.5 + 300 * k:
				most = maxf(most, bottom + (132 if to > size.x * 0.5 - 36 * k and from < size.x * 0.5 + 36 * k else 109) * k)
			if to > size.x - pad - 210 * k:
				most = maxf(most, bottom + pad + 150 * k)
			return most
	return bottom


## How wide what the display has in the middle of its bottom is, px (the
## sticks may stand to either side of it); 0, nothing.
func middle() -> float:
	if not visible:
		return 0.0
	match mode:
		1:
			return maxi(7, craft.length()) * _analog_letter()
		2:
			return 560.0 * _scale_for(size)
		3:
			return 600.0 * _scale_for(size)
	return 0.0


## How wide a character of the analog display is, px.
func _analog_letter() -> float:
	return _mono.get_string_size("0", HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(1, int(_analog_rows().y * 0.62))).x


## How far down from the top of the screen the display reaches between
## `from` and `to` px across it: a line written there for a while (the
## radio's) goes under that.
func taken_above(from: float, to: float) -> float:
	var k := _scale_for(size)
	_k = k
	if not visible:
		return 0.0
	match mode:
		1:
			# Its rows down to the second, all the way across.
			var rows := _analog_rows()
			return rows.x + 3.0 * rows.y
		2:
			var pad := 18.0 * k
			var most := 0.0
			if from < pad + 250 * k:
				most = pad + (76 if not video.is_empty() else 34) * k
			var strip := _digital_compass_strip()
			if to > strip.position.x - 10 * k and from < strip.end.x + 10 * k:
				most = maxf(most, strip.end.y + 30 * k)
			return most
		3:
			var most := 0.0
			if from < 22 * k + 260 * k:
				most = 92 * k
			if to > size.x - 22 * k - 260 * k:
				most = maxf(most, _glass_top_right() + (68 if not video.is_empty() else 44) * k)
			return most
	return 0.0


## The room a map in the bottom right corner may have beside the display:
## it stands in the bottom right corner of this.
func corner() -> Rect2:
	var k := _scale_for(size)
	_k = k
	if visible:
		match mode:
			1:
				# Between the height's rows and the last two.
				var rows := _analog_rows()
				return Rect2(0.0, rows.x + 9.0 * rows.y, size.x, 4.0 * rows.y)
			2:
				# Under the top's plates, over the bottom's.
				var from := _digital_compass_strip().end.y + 30 * k
				return Rect2(0.0, from, size.x, size.y - bottom - 64 * k - from)
			3:
				# Right of the altitude tape and the vertical speed beside
				# it, under the clock, over the wind and the way home.
				var tapes := _glass_tape_rects(size * 0.5)
				var from := _glass_top_right() + 70 * k
				return Rect2(tapes[2].end.x + 14 * k, from, size.x - tapes[2].end.x - 14 * k, size.y - bottom - 172 * k - from)
	return Rect2(0.0, 0.0, size.x, size.y - bottom)


## What the display has drawn, each a name and its rectangle on the
## screen, while `noting` is on: for a test that nothing lies over anything.
func taken() -> Array:
	return _noted_still + _noted if visible else []


## How large the displays are drawn: by the screen's height, or where that
## is too large for its width (half of a split screen), by the width.
static func _scale_for(screen: Vector2) -> float:
	return maxf(0.6, minf(maxf(1.0, screen.y / 1080.0), screen.x / NEEDS_WIDTH))
