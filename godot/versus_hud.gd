extends Control
## What a match (versus.gd) shows one player, over their half of the
## screen: the countdown and the winner in the middle, the standing in the
## top right corner, a line of notice under the race readout; and for a
## match with rays a crosshair with the cooldown under it, the life of both
## craft, a tick when a ray hits and, for the one hit, a flash and a mark
## towards where it came from.
##
## Nothing here is written or drawn anew unless it has changed: versus.gd
## hands over numbers, the text is made when a number is another, and the
## drawing (`_draw`) is asked for when what it shows moves.

const Settings := preload("res://settings.gd")
## The two players' colours: their rays, bars and names.
const COLORS := [Color(0.3, 0.85, 1.0), Color(1.0, 0.6, 0.2)]
## Steps the cooldown bar and the fading marks are drawn in.
const STEPS := 24.0

## Which player's half this is, 0 or 1.
var seat := 0
var banner: Label
var under: Label
var standing: Label
var notice: Label
var _life_text: Label

## What `_draw` shows; set through the functions below.
var _crosshair := false
var _cooldown := 0
var _life := -1.0
var _life_points := -1
var _foe_life := -1.0
var _shielded := false
var _tick := 0
var _hurt := 0
var _hurt_from := 0.0
var _room := 0.0
var _scale := 1.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner = _label(HORIZONTAL_ALIGNMENT_CENTER)
	under = _label(HORIZONTAL_ALIGNMENT_CENTER)
	standing = _label(HORIZONTAL_ALIGNMENT_RIGHT)
	notice = _label(HORIZONTAL_ALIGNMENT_CENTER)
	_life_text = _label(HORIZONTAL_ALIGNMENT_CENTER)
	notice.modulate = Color(1.0, 0.92, 0.6)
	resized.connect(lay_out)
	lay_out()


func _label(align: HorizontalAlignment) -> Label:
	var label := Label.new()
	label.horizontal_alignment = align
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# (Half a screen is narrow: long lines go on to the next.)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	add_child(label)
	return label


## The labels' sizes and places, for the half's size and the text scale;
## `room` is what the line at the bottom of the half takes, px.
func lay_out(room := -1.0) -> void:
	if room >= 0.0:
		_room = room
	_scale = Settings.text_scale()
	var k := _scale
	var sizes := {banner: 64.0, under: 20.0, standing: 21.0, notice: 17.0, _life_text: 15.0}
	for label: Label in sizes:
		label.add_theme_font_size_override("font_size", roundi(sizes[label] * k))
		label.add_theme_constant_override("outline_size", roundi(maxf(5.0, sizes[label] * 0.18) * k))
		label.size = Vector2(size.x - 28.0, 0.0)
		label.position.x = 14.0
	# The countdown stands above the middle, where the crosshair and the
	# flight display's own marks are; the notice below what the race writes.
	banner.position.y = size.y * 0.22
	under.position.y = size.y * 0.22 + 84.0 * k
	standing.position.y = 12.0
	notice.position.y = size.y * 0.66
	_life_text.position.y = size.y - _room - 44.0 * k
	queue_redraw()


## Stand what is drawn along the bottom (the player's life) `room` px over
## the bottom of the half: over the settings lines when they are shown, a
## replay's time bar, the player's name. What it takes up over that, px.
func stand_on(room: float) -> float:
	if room != _room:
		lay_out(room)
	return 50.0 * _scale if _life >= 0.0 else 0.0


## How far down from the top of the half the standing reaches, with the
## other's life under it, px: the flight display's corner goes under that.
func taken_above() -> float:
	var most := standing.position.y + standing.get_combined_minimum_size().y if standing.text != "" else 0.0
	if _foe_life >= 0.0:
		most = maxf(most, 12.0 + 47.0 * _scale)
	return most


## What it has on the screen for good, each a name and its rectangle: for
## a test that nothing lies over anything.
func taken() -> Array:
	var all := []
	if standing.text != "":
		var wide := standing.get_theme_font("font").get_multiline_string_size(standing.text, HORIZONTAL_ALIGNMENT_LEFT, -1, standing.get_theme_font_size("font_size")).x
		all.append(["match:standing", Rect2(standing.position.x + standing.size.x - wide, standing.position.y, wide, standing.get_combined_minimum_size().y)])
	if _foe_life >= 0.0:
		all.append(["match:their life", Rect2(size.x - 14.0 - 150.0 * _scale, 12.0 + 38.0 * _scale, 150.0 * _scale, 7.0 * _scale).grow(1.5 * _scale)])
	if _life >= 0.0:
		var wide := minf(360.0 * _scale, size.x * 0.5)
		all.append(["match:life", Rect2(size.x * 0.5 - wide * 0.5, size.y - _room - 44.0 * _scale, wide, 40.0 * _scale)])
	return all


## The words of one of the labels, written only when they are others.
func say(label: Label, text: String, color := Color.WHITE) -> void:
	if label.text != text:
		label.text = text
	if label != notice and label.modulate != color:
		label.modulate = color


func show_crosshair(on: bool) -> void:
	if on != _crosshair:
		_crosshair = on
		queue_redraw()


## How much of the cooldown is left, 1 just fired to 0 ready.
func set_cooldown(left: float) -> void:
	var step := ceili(clampf(left, 0.0, 1.0) * STEPS)
	if step != _cooldown:
		_cooldown = step
		queue_redraw()


## The player's own life as a share, with its points; below 0, no bar.
func set_life(share: float, points: int) -> void:
	if points != _life_points or (share < 0.0) != (_life < 0.0):
		_life = share
		_life_points = points
		_write_life()
		queue_redraw()


func _write_life() -> void:
	_life_text.text = "" if _life < 0.0 else ("LIFE %d   PROTECTED" % _life_points if _shielded else "LIFE %d" % _life_points)


func set_foe_life(share: float) -> void:
	if absf(share - _foe_life) > 0.001:
		_foe_life = share
		queue_redraw()


func set_shielded(on: bool) -> void:
	if on != _shielded:
		_shielded = on
		_write_life()
		queue_redraw()


## The tick on the crosshair for a ray that hit, 1 fresh to 0 gone.
func set_tick(left: float) -> void:
	var step := ceili(clampf(left, 0.0, 1.0) * STEPS)
	if step != _tick:
		_tick = step
		queue_redraw()


## Hit: 1 fresh to 0 gone, and where from, in radians clockwise from
## straight ahead, as seen from above.
func set_hurt(left: float, from: float) -> void:
	var step := ceili(clampf(left, 0.0, 1.0) * STEPS)
	if step != _hurt or (step > 0 and absf(from - _hurt_from) > 0.02):
		_hurt = step
		_hurt_from = from
		queue_redraw()


func _draw() -> void:
	var k := _scale
	var mine: Color = COLORS[seat]
	var foe: Color = COLORS[1 - seat]
	var middle := size * 0.5
	if _hurt > 0:
		# Red in from the edges, fainter inwards, and a wedge towards the
		# one who fired (not through what is written in the middle).
		var strength := _hurt / STEPS
		var band := 0.012 * size.y
		for ring in 3:
			var red := Color(1.0, 0.1, 0.05, (0.55 - 0.17 * ring) * strength)
			var inset := band * ring
			draw_rect(Rect2(inset, inset, size.x - 2.0 * inset, band), red)
			draw_rect(Rect2(inset, size.y - inset - band, size.x - 2.0 * inset, band), red)
			draw_rect(Rect2(inset, inset + band, band, size.y - 2.0 * (inset + band)), red)
			draw_rect(Rect2(size.x - inset - band, inset + band, band, size.y - 2.0 * (inset + band)), red)
		if banner.text == "":
			var out := Vector2(sin(_hurt_from), -cos(_hurt_from))
			var across := Vector2(-out.y, out.x)
			var at := middle + out * 120.0 * k
			draw_colored_polygon(PackedVector2Array([at + out * 34.0 * k, at + across * 30.0 * k, at - across * 30.0 * k]),
					Color(1.0, 0.2, 0.1, 0.35 + 0.65 * strength))
	if _crosshair:
		var light := Color(1.0, 1.0, 1.0, 0.9)
		var dark := Color(0.0, 0.0, 0.0, 0.6)
		for way: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
			draw_line(middle + way * 7.0 * k, middle + way * 19.0 * k, dark, 4.0 * k)
			draw_line(middle + way * 8.0 * k, middle + way * 18.0 * k, light, 2.0 * k)
		if _tick > 0:
			# The ray hit: a cross between the crosshair's arms.
			var bright := Color(mine, _tick / STEPS)
			for way: Vector2 in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1)]:
				draw_line(middle + way * 9.0 * k, middle + way * 20.0 * k, bright, 3.0 * k)
		# The cooldown: a bar under the crosshair that empties as the ray
		# comes back; none when it is ready.
		if _cooldown > 0:
			var wide := 56.0 * k
			var bar := Rect2(middle.x - wide * 0.5, middle.y + 30.0 * k, wide, 5.0 * k)
			draw_rect(bar.grow(1.5 * k), dark)
			draw_rect(Rect2(bar.position, Vector2(wide * _cooldown / STEPS, bar.size.y)), mine)
	if _life >= 0.0:
		# The player's own life along the bottom, over their name.
		var wide := minf(360.0 * k, size.x * 0.5)
		var bar := Rect2(middle.x - wide * 0.5, size.y - _room - 20.0 * k, wide, 12.0 * k)
		draw_rect(bar.grow(2.0 * k), Color(0.0, 0.0, 0.0, 0.65))
		var colour := mine if _life > 0.3 else Color(1.0, 0.25, 0.15)
		draw_rect(Rect2(bar.position, Vector2(wide * clampf(_life, 0.0, 1.0), bar.size.y)), colour)
		if _shielded:
			draw_rect(bar.grow(4.0 * k), Color(1.0, 1.0, 1.0, 0.9), false, 2.0 * k)
	if _foe_life >= 0.0:
		# The other's, small, under the standing.
		var wide := 150.0 * k
		var bar := Rect2(size.x - 14.0 - wide, 12.0 + 38.0 * k, wide, 7.0 * k)
		draw_rect(bar.grow(1.5 * k), Color(0.0, 0.0, 0.0, 0.65))
		draw_rect(Rect2(bar.position, Vector2(wide * clampf(_foe_life, 0.0, 1.0), bar.size.y)), foe)
