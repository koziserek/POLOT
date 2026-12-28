extends Control
## A map in the corner of the flight: the ground from above, the craft on
## it as an arrow, and the line it has flown.
##
## Off unless asked for: an FPV pilot flies without one, and it never comes
## up by itself over the on-board view. The ' key takes it through off,
## small and large, " through the scales (100 m, 250 m, 500 m and 1 km
## across, and the whole map), \ turns it between north up and heading up;
## all three are kept for the next flight from the start screen
## (settings.gd). `--minimap=off`, `small` or `large` on the command line
## says it for one flight, with `--minimap-scale=<metres across>` (0: the
## whole map) and `--minimap-heading-up`. A replay shows it unless it was
## turned off in a replay (`set_recorded_path`).
##
## On it:
## - the ground (minimap_ground.gd): the citadel's map made for
##   QGroundControl, over Citadel v2 that map's own tiles, or one picture
##   of the map from above, or plain ground with a grid; darker and bluer
##   the less light the map has (Citadel v2 by night is its day's tiles
##   under that tint);
## - the craft, a white arrow, and the line flown since it last stood on
##   its pad, coloured by its height over the start (amber on the ground,
##   green by 30 m, blue from 120 m). The line is a point a metre, and at
##   most `PATH_POINTS` of them: a longer flight keeps every other point,
##   every fourth, and so on;
## - the course's gates as bars across the way through them, the next one
##   magenta; the start as a ring;
## - in a tow flight the other craft (orange) and the glider's landing spot
##   (an amber ring with a cross); on a split screen the other player, in
##   their colour;
## - whatever of those is off the map, as a smaller mark on its edge, the
##   way there;
## - in a replay the whole recorded line, dim, with the part already shown
##   in colour over it, the pilot's marked moments as amber diamonds and the
##   laps as white rings. Where the craft was put back on its pad the line
##   ends and begins again: none is drawn across the jump. Of two craft (a
##   tow, two players) the other's line is there as well, in its colour,
##   with the other craft where it was at the moment shown, and a dot
##   where the tow line was let go or broke, where a ray hit and where a
##   craft was shot down, in the time bar's colours.
##
## A replay (replay.gd, main.gd's `replay`) is read here, not the other way
## round: while it runs, its paths, marks, laps, resets and happenings are
## shown, and its `time` every frame (`_watch_replay`).
## Anything else that has a recording to show calls:
##     minimap.set_recorded_path(points, times, marks, laps, resets)
##         points: PackedVector3Array, the craft's places in the map's
##             metres, in order; times: PackedFloat32Array, the moment of
##             each, s, rising; marks, laps, resets: PackedFloat32Array,
##             the moments marked, the moments a lap was crossed and the
##             moments the craft was put back on its pad, s.
##     minimap.set_other_path(points, times, resets, colour)
##         a second craft's, after the first; and
##     minimap.set_happenings([[place (Vector3), colour], ...])
##     minimap.set_time(t)          the moment now shown, s; every frame
##     minimap.craft = <Node3D>     only if it is not main.gd's `drone`
##                                  that the replay moves
##     minimap.lift = <pixels>      room to leave under the map, for a time
##                                  bar along the bottom of the screen
##
## It stands in the bottom right corner, above whatever the flight display
## has there and beside the sticks (`_lay_out`, by what osd.gd's `corner`
## and main.gd's `taken_below` say). Beside the glass cockpit it can be no
## wider than the room right of the altitude tape, and in the analog
## display no higher than the rows between the height and the last two:
## the large map is smaller there, and where there is no room at all (the
## glass cockpit on half a screen) there is none: it says so when asked for.
##
## The cost is kept off the frames: nothing here draws the world a second
## time. The ground, the gates and the line are canvas items drawn once
## and then only moved: a frame sets where the map lies and where the
## marks are, and a layer is drawn again when what it shows changes (a
## tile came in, the view reached a new tile, the line gained a point).

const Ground := preload("res://minimap_ground.gd")
const Settings := preload("res://settings.gd")
const Daylight := preload("res://maps/daylight.gd")
const Osd := preload("res://osd.gd")
const MapServer := preload("res://map_server.gd")
const VersusHud := preload("res://versus_hud.gd")

const SIZES := ["off", "small", "large"]
## The map's side, px on a screen 1080 high.
const SIDES := {"small": 220.0, "large": 400.0}
## How many metres the map shows across; 0 is the whole map.
const SCALES := [100.0, 250.0, 500.0, 1000.0, 0.0]
## Off the screen's edge, and off whatever else is written there, px.
const MARGIN := 14.0
## Narrower than this (on a screen 1080 high) it is not shown at all.
const LEAST_SIDE := 120.0
## The line flown: a point every so many metres to begin with, and no more
## points than this.
const PATH_STEP := 1.0
const PATH_POINTS := 2048
## A recorded line is drawn with no more points than this.
const RECORDED_POINTS := 4096
## A jump of this many metres in one frame is a new start, not flying.
const JUMP := 60.0
const OPACITY := 0.92
const EDGE := Color(0.0, 0.0, 0.0, 0.8)
const INK := Color(1.0, 1.0, 1.0, 0.95)
const SHADE := Color(0.0, 0.0, 0.0, 0.7)
## The ground under a moonless night, against full daylight.
const NIGHT := Color(0.36, 0.42, 0.62)
const LOW := Color(1.0, 0.82, 0.25)
const MIDDLE := Color(0.45, 1.0, 0.55)
const HIGH := Color(0.45, 0.85, 1.0)
const MARKED := Color(1.0, 0.75, 0.1)
const TOWED := Color(1.0, 0.55, 0.1)

var main: Node
## The craft the arrow shows.
var craft: Node3D
## "off", "small" or "large".
var shown := "off"
## Metres across (`SCALES`).
var across := 250.0
var heading_up := false
## Whether a recorded flight is shown.
var replaying := false
## Room left under the map, px.
var lift := 0.0
var ground: RefCounted
## It is asked for and there is no room for it.
var no_room := false

## Metres to the pixel, the place of the map at its middle, and how far
## the map is turned, radians clockwise.
var _mpp := 0.0
var _centre := Vector2.ZERO
var _theta := 0.0
var _k := 1.0
var _given := false
## How it was shown in the flight a replay was begun from, and the height
## its line is coloured from.
var _shown_flying := "off"
var _floor_flying := 0.0
## The replay being shown, if main.gd has one running.
var _replay: Node
var _split: Node
var _font: Font
var _tint := Color.WHITE

## What is drawn once and moved: everything under `_world` is in the map's
## own pixels, the map's origin at its own.
var _world: Node2D
var _ground_layer: Node2D
var _grid_layer: Node2D
var _fixed_layer: Node2D
var _path_layer: Node2D
var _head: Line2D
var _frame_layer: Control
var _arrow: Mark
var _other: Mark
var _gate_mark: Mark
var _home_mark: Mark
var _north: Mark

## The line flown: the places, the same in the map's pixels, their colours.
var _path := PackedVector3Array()
var _path_px := PackedVector2Array()
var _path_colours := PackedColorArray()
var _step := PATH_STEP
var _resets := -1
var _heading := 0.0
var _floor := 0.0

## A recorded flight: its line (thinned), in pixels, with the moments; how
## far it has been shown; the marks' and the laps' places.
var _recorded := PackedVector3Array()
var _recorded_px := PackedVector2Array()
var _recorded_colours := PackedColorArray()
var _recorded_times := PackedFloat32Array()
var _recorded_upto := 0
var _marks := PackedVector2Array()
var _laps := PackedVector2Array()
## Where each piece of the recorded line begins in `_recorded` (the first
## at 0, another after every reset).
var _recorded_starts := PackedInt32Array()
## A second craft's recorded line, likewise, in one colour; and what
## happened between the two: [place (x, z), colour] each.
var _second := PackedVector3Array()
var _second_px := PackedVector2Array()
var _second_times := PackedFloat32Array()
var _second_starts := PackedInt32Array()
var _second_upto := 0
var _second_colour := TOWED
var _dots := []
## Of the replay shown: which craft this flight's is, and whether the
## other one is placed by the replay's own line.
var _mine := -1

## The gates as they lie: the middle, the way across, half the width, m.
var _gates := PackedVector2Array()
var _gates_across := PackedVector2Array()
var _gates_half := PackedFloat32Array()
var _fixed_key := []
var _whole := Rect2()
var _tiles: Array[Vector3i] = []
var _tiles_key := []
var _grid_key := []
var _seen := -1
var _laid := []
var _lay_due := 0


## A mark that stands on the map: a shape with a dark edge, drawn once.
class Mark:
	extends Node2D
	var shape := PackedVector2Array()
	var colour := Color.WHITE
	var filled := true

	func _draw() -> void:
		var closed := shape.duplicate()
		closed.append(shape[0])
		if filled:
			draw_colored_polygon(shape, colour)
			draw_polyline(closed, Color(0.0, 0.0, 0.0, 0.9), 2.0, true)
		else:
			draw_polyline(closed, Color(0.0, 0.0, 0.0, 0.7), 4.0, true)
			draw_polyline(closed, colour, 2.0, true)


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	visible = false
	modulate.a = OPACITY
	# After the flight has put its craft and its readouts where they are
	# this frame (main.gd), and after whoever carries the craft about by
	# hand (the benchmark's pilot).
	process_priority = 2000


## Before the flight's first frame, by main.gd: `flight` is it, `args` its
## command line.
func setup(flight: Node, args: PackedStringArray) -> void:
	main = flight
	craft = flight.drone
	var sans := SystemFont.new()
	sans.font_names = PackedStringArray(["Inter", "Noto Sans", "DejaVu Sans", "sans-serif"])
	sans.font_weight = 600
	_font = sans
	if Settings.from_menu:
		shown = Settings.minimap if Settings.minimap in SIZES else "off"
		across = Settings.minimap_across if Settings.minimap_across in SCALES else 250.0
		heading_up = Settings.minimap_heading_up
	var tiles := ""
	for arg in args:
		if arg.begins_with("--minimap="):
			var which := arg.trim_prefix("--minimap=")
			if which in SIZES:
				shown = which
				_given = true
		elif arg.begins_with("--minimap-scale="):
			var metres := float(arg.trim_prefix("--minimap-scale="))
			across = metres if metres in SCALES else across
		elif arg == "--minimap-heading-up":
			heading_up = true
		elif arg.begins_with("--minimap-tiles="):
			# For a test: this folder of tiles and no other; "-" for none.
			tiles = arg.trim_prefix("--minimap-tiles=")
	ground = Ground.take(Ground.name_of(flight.map_node), tiles)
	var light: float = Daylight.light_level(flight.map_node)
	_tint = NIGHT.lerp(Color.WHITE, smoothstep(0.15, 0.6, light))
	_world = Node2D.new()
	add_child(_world)
	_grid_layer = _layer(_draw_grid)
	_ground_layer = _layer(_draw_ground)
	_ground_layer.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_ground_layer.modulate = _tint
	_fixed_layer = _layer(_draw_fixed)
	_path_layer = _layer(_draw_path)
	_head = Line2D.new()
	_head.points = PackedVector2Array([Vector2.ZERO, Vector2.ZERO])
	_head.antialiased = true
	_world.add_child(_head)
	_gate_mark = _mark([Vector2(0, -5), Vector2(5, 0), Vector2(0, 5), Vector2(-5, 0)], Osd.MAGENTA)
	_home_mark = _mark(_round(4.0), INK, false)
	var others := TOWED
	if flight.player > 0:
		others = VersusHud.COLORS[2 - flight.player]
	_other = _mark([Vector2(0, -8), Vector2(5.5, 6), Vector2(0, 3), Vector2(-5.5, 6)], others)
	_arrow = _mark([Vector2(0, -12), Vector2(8.5, 9.5), Vector2(0, 5), Vector2(-8.5, 9.5)], Color.WHITE)
	_frame_layer = Control.new()
	_frame_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame_layer.draw.connect(_draw_frame)
	add_child(_frame_layer)
	_north = _mark(_round(10.0), Color(0.0, 0.0, 0.0, 0.5))
	_north.draw.connect(_draw_north)


func _exit_tree() -> void:
	Ground.release(ground, self)
	ground = null


func _layer(drawn_by: Callable) -> Node2D:
	var layer := Node2D.new()
	layer.draw.connect(drawn_by)
	_world.add_child(layer)
	return layer


func _mark(shape: Array, colour: Color, filled := true) -> Mark:
	var mark := Mark.new()
	mark.shape = PackedVector2Array(shape)
	mark.colour = colour
	mark.filled = filled
	mark.visible = false
	add_child(mark)
	return mark


func _round(radius: float) -> Array:
	var ring := []
	for i in 16:
		ring.append(Vector2.from_angle(TAU * i / 16.0) * radius)
	return ring


# --- What the keys and a replay do --------------------------------------------------

## The ' key: off, small, large, and round again. Says what it now is.
func next_size() -> String:
	show_as(SIZES[(SIZES.find(shown) + 1) % SIZES.size()])
	_lay_out(true)
	if shown == "off":
		return "minimap off  ( ' )"
	if no_room:
		return "minimap %s: no room for it beside the %s display here (Y for another display)" % [shown, Osd.NAMES[main.osd.mode]]
	return "minimap %s  ( ' size, \" scale, \\ north up or heading up )" % shown


## Shown "off", "small" or "large", and kept for next time.
func show_as(which: String) -> void:
	shown = which if which in SIZES else "off"
	if Settings.from_menu:
		if replaying:
			Settings.minimap_replay = shown
			Settings.keep("minimap_replay", shown)
		else:
			Settings.minimap = shown
			Settings.keep("minimap", shown)


## The " key: the next scale. Says what it now is.
func next_scale() -> String:
	across = SCALES[(SCALES.find(across) + 1) % SCALES.size()]
	if Settings.from_menu:
		Settings.minimap_across = across
		Settings.keep("minimap_across", across)
	return "minimap: %s" % ("the whole map, north up" if across <= 0.0 else ("%d m across" % roundi(across)))


## The \ key: north up or heading up. Says what it now is.
func turn() -> String:
	heading_up = not heading_up
	if Settings.from_menu:
		Settings.minimap_heading_up = heading_up
		Settings.keep("minimap_heading_up", heading_up)
	return "minimap: heading up (the whole map stays north up)" if heading_up else "minimap: north up"


## A recorded flight to show whole: the craft's places in order, the moment
## of each (s, rising), the moments the pilot marked and the moments a lap
## was crossed. The map comes on with it, unless it was turned off in a
## replay before or the command line says otherwise. Empty `points`: no
## recording any more.
func set_recorded_path(points: PackedVector3Array, times: PackedFloat32Array, marks := PackedFloat32Array(), laps := PackedFloat32Array(),
		resets := PackedFloat32Array()) -> void:
	var count := mini(points.size(), times.size())
	_second.clear()
	_second_times.clear()
	_second_starts.clear()
	_dots.clear()
	if replaying and count == 0:
		# Back in the flight: as the map was shown there.
		shown = _shown_flying
		_floor = _floor_flying
	elif not replaying and count > 0:
		_shown_flying = shown
		_floor_flying = _floor
	_recorded.clear()
	_recorded_times.clear()
	_marks.clear()
	_laps.clear()
	_recorded_upto = 0
	replaying = count > 0
	_recorded_starts.clear()
	if replaying:
		_thin(points, times, count, resets, _recorded, _recorded_times, _recorded_starts)
		for moment in marks:
			_marks.append(_place_at(points, times, count, moment))
		for moment in laps:
			_laps.append(_place_at(points, times, count, moment))
		_floor = points[0].y
		if not _given:
			shown = Settings.minimap_replay if Settings.minimap_replay in SIZES else "small"
	_whole = Rect2()
	_rescale()


## A second craft's recorded line, beside the one `set_recorded_path` was
## given (call that first): its places, their moments, the moments it was
## put back on its pad, and the colour it is drawn in.
func set_other_path(points: PackedVector3Array, times: PackedFloat32Array, resets := PackedFloat32Array(), colour := TOWED) -> void:
	_second.clear()
	_second_times.clear()
	_second_starts.clear()
	_second_upto = 0
	_second_colour = colour
	if replaying:
		_thin(points, times, mini(points.size(), times.size()), resets, _second, _second_times, _second_starts)
	_whole = Rect2()
	_rescale()


## What happened in the recording, as dots on the map: [place (Vector3),
## colour] each.
func set_happenings(happened: Array) -> void:
	_dots.clear()
	for one: Array in happened:
		_dots.append([Vector2((one[0] as Vector3).x, (one[0] as Vector3).z), one[1]])
	if _fixed_layer != null:
		_fixed_layer.queue_redraw()


## `count` places and their moments thinned into `into` and `into_times`,
## no more than `RECORDED_POINTS` of them, in pieces: a new one begins
## (`starts`) where the craft was put back on its pad (`resets`, the
## moments), or is all at once somewhere else. Each piece keeps its first
## and its last place.
func _thin(points: PackedVector3Array, times: PackedFloat32Array, count: int, resets: PackedFloat32Array,
		into: PackedVector3Array, into_times: PackedFloat32Array, starts: PackedInt32Array) -> void:
	var every := maxi(1, ceili(float(count) / RECORDED_POINTS))
	var begun := 0
	var reset := 0
	for i in count:
		var fresh := i == 0
		if i > 0:
			# (A reset between this place and the last one, or a leap no
			# craft makes in the time.)
			while reset < resets.size() and resets[reset] <= times[i - 1]:
				reset += 1
			fresh = (reset < resets.size() and resets[reset] <= times[i]) \
					or points[i].distance_to(points[i - 1]) > maxf(JUMP * (times[i] - times[i - 1]), 15.0)
		if fresh:
			if i > 0 and (i - 1 - begun) % every != 0:
				into.append(points[i - 1])
				into_times.append(times[i - 1])
			begun = i
			starts.append(into.size())
		if (i - begun) % every == 0:
			into.append(points[i])
			into_times.append(times[i])
	if count > 0 and (count - 1 - begun) % every != 0:
		into.append(points[count - 1])
		into_times.append(times[count - 1])


## The pieces of a line of `size` points that begin at `starts`, up to and
## with point `upto`: [from, to) each, those of two points or more.
func _pieces(starts: PackedInt32Array, size: int, upto: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var end := mini(size, upto + 1)
	for k in starts.size():
		var from := starts[k]
		var to := mini(starts[k + 1] if k + 1 < starts.size() else size, end)
		if to - from >= 2:
			out.append(Vector2i(from, to))
	return out


## The moment of the recording now shown, s.
func set_time(moment: float) -> void:
	if _recorded_times.is_empty():
		return
	var upto := clampi(_recorded_times.bsearch(moment, false) - 1, 0, _recorded_times.size() - 1)
	var second := clampi(_second_times.bsearch(moment, false) - 1, 0, maxi(_second_times.size() - 1, 0))
	if upto != _recorded_upto or second != _second_upto:
		_recorded_upto = upto
		_second_upto = second
		_path_layer.queue_redraw()


## Where the recording has the craft at `moment`, on the map (x, z).
func _place_at(points: PackedVector3Array, times: PackedFloat32Array, count: int, moment: float) -> Vector2:
	var after := clampi(times.bsearch(moment), 1, count - 1) if count > 1 else 0
	var before := maxi(after - 1, 0)
	var span := times[after] - times[before]
	var at := points[before].lerp(points[after], clampf((moment - times[before]) / span, 0.0, 1.0) if span > 0.0 else 0.0)
	return Vector2(at.x, at.z)


# --- Between the map and the screen ---------------------------------------------------

## Where a place of the world is on the minimap, px from its top left corner.
func to_map(place: Vector3) -> Vector2:
	return _world.position + (Vector2(place.x, place.z) / _mpp).rotated(_theta)


## The place (x, z) of the world under a pixel of the minimap.
func to_world(pixel: Vector2) -> Vector2:
	return (pixel - _world.position).rotated(-_theta) * _mpp


## The part of the world the map shows now, with what is just off it.
func _view() -> Rect2:
	var reach := 0.5 * size.x * _mpp * (1.42 if _theta != 0.0 else 1.0) * 1.12
	return Rect2(_centre - Vector2(reach, reach), 2.0 * Vector2(reach, reach))


# --- Every frame ------------------------------------------------------------------------

func _process(_delta: float) -> void:
	if main == null or craft == null:
		return
	_watch_replay()
	_record()
	if shown == "off" or _covered():
		visible = false
		return
	_lay_out()
	visible = not no_room
	if no_room:
		return
	_follow()


## A replay begun in this flight (replay.gd, main.gd's `replay`) is shown
## as it stands: its line, marks and laps when it begins, its moment every
## frame, and the flight's own line again when it has ended.
func _watch_replay() -> void:
	var replay: Node = main.get("replay")
	var on: bool = replay != null and is_instance_valid(replay) and replay.running
	if on and (replay != _replay or replay.craft_of(main) != _mine):
		# (Begun, or gone over to the other craft of two: X.)
		_replay = replay
		_mine = replay.craft_of(main)
		set_recorded_path(replay.path_of(_mine), PackedFloat32Array(Array(replay.path_times_of(_mine))),
				PackedFloat32Array(Array(replay.marks_of(_mine))), PackedFloat32Array(Array(replay.lap_times_of(_mine))),
				PackedFloat32Array(Array(replay.resets_of(_mine))))
		if replay.craft_count() == 2:
			var other := 1 - _mine
			var tow: bool = replay.craft_name(0) == "tug"
			set_other_path(replay.path_of(other), PackedFloat32Array(Array(replay.path_times_of(other))),
					PackedFloat32Array(Array(replay.resets_of(other))), TOWED if tow else VersusHud.COLORS[other])
			# What happened, where the craft it happened to was (the tow
			# line's: where the glider was).
			var dots := []
			for happened: Array in replay.happenings():
				if happened[1] in ["release", "break", "hit", "kill"]:
					var whose: int = int(happened[2]) - 1 if int(happened[2]) > 0 else 1
					var times: PackedFloat64Array = replay.path_times_of(whose)
					var places: PackedVector3Array = replay.path_of(whose)
					if not places.is_empty():
						dots.append([places[clampi(times.bsearch(happened[0]), 0, places.size() - 1)], replay.HAPPENINGS[happened[1]]])
			set_happenings(dots)
			_other.colour = _second_colour
			_other.queue_redraw()
	elif not on and _replay != null:
		_replay = null
		_mine = -1
		set_recorded_path(PackedVector3Array(), PackedFloat32Array())
	if on:
		set_time(replay.time)


## Whether the keys' panel is up over the flight.
func _covered() -> bool:
	if main.help_layer != null and main.help_layer.visible:
		return true
	return _split != null and _split._panel_shown()


## The line flown grows, whether the map is shown or not.
func _record() -> void:
	var forward := -craft.global_basis.z
	if Vector2(forward.x, forward.z).length() > 0.2:
		_heading = atan2(forward.x, -forward.z)
	if replaying:
		return
	var at := craft.global_position
	var resets: int = main.drone.get_reset_count()
	if resets != _resets or (not _path.is_empty() and at.distance_to(_path[_path.size() - 1]) > JUMP):
		# Back on a pad, or put somewhere else: a new flight.
		_resets = resets
		_path.clear()
		_path_px.clear()
		_path_colours.clear()
		_step = PATH_STEP
		_floor = at.y
		_path_layer.queue_redraw()
	if not _path.is_empty() and at.distance_to(_path[_path.size() - 1]) < _step:
		return
	_path.append(at)
	if _mpp > 0.0:
		_path_px.append(Vector2(at.x, at.z) / _mpp)
		_path_colours.append(_height_colour(at.y - _floor))
	if _path.size() > PATH_POINTS:
		# Every other point goes, and from now on they come half as often.
		var thinned := PackedVector3Array()
		for i in range(0, _path.size(), 2):
			thinned.append(_path[i])
		_path = thinned
		_step *= 2.0
		if _mpp > 0.0:
			_path_to_pixels()
	_path_layer.queue_redraw()


func _height_colour(height: float) -> Color:
	if height < 30.0:
		return LOW.lerp(MIDDLE, clampf(height / 30.0, 0.0, 1.0))
	return MIDDLE.lerp(HIGH, clampf((height - 30.0) / 90.0, 0.0, 1.0))


func _path_to_pixels() -> void:
	_path_px.resize(_path.size())
	_path_colours.resize(_path.size())
	for i in _path.size():
		_path_px[i] = Vector2(_path[i].x, _path[i].z) / _mpp
		_path_colours[i] = _height_colour(_path[i].y - _floor)


## How long the flown line is kept, points (a test looks that it is bounded).
func path_points() -> int:
	return _path.size()


## Where the map lies now, and the marks on it.
func _follow() -> void:
	var at := craft.global_position
	_read_gates()
	var whole := across <= 0.0
	if whole:
		_whole = _whole_map(at)
	var metres := maxf(_whole.size.x, _whole.size.y) if whole else across
	var mpp := metres / size.x
	if not is_equal_approx(mpp, _mpp):
		_mpp = mpp
		_rescale()
	_theta = -_heading if heading_up and not whole else 0.0
	_centre = _whole.get_center() if whole else Vector2(at.x, at.z)
	_world.rotation = _theta
	_world.position = 0.5 * size - (_centre / _mpp).rotated(_theta)
	_arrow.position = to_map(at)
	_arrow.rotation = _heading + _theta
	_arrow.visible = true
	# The last of the line, from its last point to the craft.
	var line := _recorded_px if replaying else _path_px
	var last := mini(_recorded_upto, line.size() - 1) if replaying else line.size() - 1
	# (Not across a jump: the craft just put back on its pad.)
	_head.visible = last >= 0 and (line[last] * _mpp).distance_to(Vector2(at.x, at.z)) < JUMP
	if _head.visible:
		_head.set_point_position(0, line[last])
		_head.set_point_position(1, Vector2(at.x, at.z) / _mpp)
		_head.default_color = _height_colour(at.y - _floor)
	_show_other()
	_show_fixed()
	_north.position = 0.5 * size + Vector2(0.0, -1.0).rotated(_theta) * (0.5 * size.x - 15.0 * _k)
	_north.visible = true
	_show_ground()


## The other craft of a tow, or the other player.
func _show_other() -> void:
	var other: Node3D
	if _replay != null and not _second.is_empty() and _replay.draws_craft:
		# A replay of two craft on one screen: the other one where its own
		# line has it now, heading the way it goes.
		var at: Vector3 = _replay.place_of(1 - _mine)
		_other.visible = true
		_put(_other, at)
		var ahead := _second[mini(_second_upto + 1, _second.size() - 1)] - _second[_second_upto]
		if Vector2(ahead.x, ahead.z).length() > 0.05:
			_other.rotation = atan2(ahead.x, -ahead.z) + _theta
		return
	if main.tow != null:
		# (Two may fly it, one with each craft: `tow.active` is player 1's.)
		other = main.tow.models.get(main.tow.other_of(main))
	elif main.player > 0:
		if _split == null:
			var holder := main.get_viewport().get_parent()
			if holder != null and "flights" in holder and holder.flights.size() == 2:
				_split = holder
		if _split != null:
			other = _split.flights[2 - main.player].drone
	_other.visible = other != null
	if other == null:
		return
	var ahead := -other.global_basis.z
	_put(_other, other.global_position)
	_other.rotation = atan2(ahead.x, -ahead.z) + _theta


## Put `mark` on the map at `place`, or on the map's edge towards it,
## smaller, if that is off the map. True if it is on the map.
func _put(mark: Mark, place: Vector3) -> bool:
	var at := to_map(place)
	var half := 0.5 * size
	var room := half - Vector2(9.0, 9.0) * _k
	var off := at - half
	var inside := absf(off.x) <= room.x and absf(off.y) <= room.y
	if not inside:
		off *= minf(room.x / maxf(absf(off.x), 0.001), room.y / maxf(absf(off.y), 0.001))
	mark.position = half + off
	mark.scale = Vector2(_k, _k) * (1.0 if inside else 0.7)
	return inside


## The course's gates as they lie, read once (and again should their number
## change).
func _read_gates() -> void:
	var race: Node = main.race
	var count: int = race.gates.size() if race != null else 0
	if count != _gates.size():
		_gates.clear()
		_gates_across.clear()
		_gates_half.clear()
		for i in count:
			var piece: Node3D = race.gates[i]
			var opening: Array = piece.get_meta("course_opening")
			var middle: Vector3 = piece.global_transform * (opening[0] as Vector3)
			var side := piece.global_basis.x.normalized()
			_gates.append(Vector2(middle.x, middle.z))
			_gates_across.append(Vector2(side.x, side.z).normalized() if Vector2(side.x, side.z).length() > 0.05 else Vector2.RIGHT)
			_gates_half.append(0.5 * (opening[1] as Vector2).x * piece.global_basis.x.length())


## The gates, the start and the landing spot: drawn again when one of them
## is another, and the next gate and the start marked on the edge when off
## the map.
func _show_fixed() -> void:
	var race: Node = main.race
	var count := _gates.size()
	var home: Vector3 = main.spawns[main.current_spawn].global_position if not main.spawns.is_empty() else Vector3.ZERO
	var spot: Vector3 = main.tow.spot() if main.tow != null else Vector3.ZERO
	var next: int = race.next if count > 0 else -1
	var key := [count, next, home, spot]
	if key != _fixed_key:
		_fixed_key = key
		_fixed_layer.queue_redraw()
	_gate_mark.visible = next >= 0 and next < count and not replaying
	if _gate_mark.visible:
		# On the map it is drawn with the gates; the mark is for the edge.
		_gate_mark.visible = not _put(_gate_mark, Vector3(_gates[next].x, 0.0, _gates[next].y))
	_home_mark.visible = not main.spawns.is_empty() and not _put(_home_mark, home)


## What the map shows whole: the recording, else what the ground's picture
## covers, else the course, the start and the line flown; grown to hold
## the craft wherever it goes.
func _whole_map(at: Vector3) -> Rect2:
	var here := Vector2(at.x, at.z)
	if _whole.has_area():
		if _whole.grow(-0.02 * _whole.size.x).has_point(here):
			return _whole
		return _whole.expand(here).grow(0.2 * maxf(_whole.size.x, _whole.size.y))
	var all := Rect2(here, Vector2.ZERO)
	if replaying:
		for place in _recorded:
			all = all.expand(Vector2(place.x, place.z))
		for place in _second:
			all = all.expand(Vector2(place.x, place.z))
	elif ground.cover().has_area():
		return ground.cover().expand(here)
	else:
		for gate in _gates:
			all = all.expand(gate)
		for place in _path:
			all = all.expand(Vector2(place.x, place.z))
		if not main.spawns.is_empty():
			var home: Vector3 = main.spawns[main.current_spawn].global_position
			all = all.expand(Vector2(home.x, home.z))
	all = all.grow(maxf(0.08 * maxf(all.size.x, all.size.y), 10.0))
	var side := maxf(maxf(all.size.x, all.size.y), 200.0)
	return Rect2(all.get_center() - 0.5 * Vector2(side, side), Vector2(side, side))


## Another scale: everything kept in the map's pixels is worked out again.
func _rescale() -> void:
	if _mpp <= 0.0 or _world == null:
		return
	_path_to_pixels()
	_recorded_px.resize(_recorded.size())
	_recorded_colours.resize(_recorded.size())
	for i in _recorded.size():
		_recorded_px[i] = Vector2(_recorded[i].x, _recorded[i].z) / _mpp
		_recorded_colours[i] = _height_colour(_recorded[i].y - _floor)
	_second_px.resize(_second.size())
	for i in _second.size():
		_second_px[i] = Vector2(_second[i].x, _second[i].z) / _mpp
	_tiles_key = []
	_grid_key = []
	for layer: CanvasItem in [_ground_layer, _grid_layer, _fixed_layer, _path_layer, _frame_layer]:
		layer.queue_redraw()


## The ground under the view: which tiles it takes now, asked for when
## they are others, and drawn again when one has come.
func _show_ground() -> void:
	var view := _view()
	if ground.kind == Ground.Kind.TILES:
		var zoom: int = ground.zoom_for(_mpp)
		var part := view.intersection(Ground.TILES_COVER)
		var key := [zoom, Ground.tile_at(part.position.x, part.position.y, zoom)[0], Ground.tile_at(part.end.x, part.end.y, zoom)[0]]
		if key != _tiles_key:
			_tiles_key = key
			_tiles = ground.tiles_in(view, zoom)
			# A few coarse ones first: they stand in for the rest at once.
			var wanted: Array[Vector3i] = []
			if zoom > ground.coarsest:
				wanted = ground.tiles_in(view, maxi(zoom - 3, ground.coarsest))
			wanted.append_array(_tiles)
			ground.want(self, wanted)
			_ground_layer.queue_redraw()
	ground.pump()
	if ground.version != _seen:
		_seen = ground.version
		_ground_layer.queue_redraw()
	# The grid, where the view reaches past the ground's picture.
	var cover: Rect2 = ground.cover()
	var step := _grid_step()
	var grid := [] if cover.encloses(view) else [step, floori(view.position.x / step), floori(view.position.y / step), ceili(view.end.x / step), ceili(view.end.y / step)]
	if grid != _grid_key:
		_grid_key = grid
		_grid_layer.queue_redraw()


## The grid's lines are this far apart, m: a round number, 24 px or more.
func _grid_step() -> float:
	for step: float in [10.0, 50.0, 100.0, 500.0, 1000.0, 5000.0]:
		if step / _mpp >= 24.0 * _k:
			return step
	return 10000.0


# --- Where it stands ----------------------------------------------------------------------

## The map's size and place: the bottom right corner, above what else is
## there. Worked out when something it goes by is another, and a few times
## a second besides (the settings lines change their width).
func _lay_out(now := false) -> void:
	var screen := get_viewport_rect().size
	var osd: Control = main.osd
	var mode: int = osd.mode if osd.visible else 0
	var sticks: Rect2 = main.sticks_view.taken()
	var key := [screen, shown, mode, main._bottom, lift, main.hud_info.visible, osd.bottom, osd.top, osd.top_right, sticks]
	var due := Time.get_ticks_msec() >= _lay_due
	if key == _laid and not due and not now:
		return
	_laid = key
	_lay_due = Time.get_ticks_msec() + 250
	_k = Osd._scale_for(screen)
	var k := _k
	var side: float = roundf(SIDES.get(shown, SIDES["small"]) * k)
	# The room the flight display leaves in the corner (osd.gd: over its
	# bottom rows, under what it has at the top, beside the glass
	# cockpit's altitude tape); with the plain text, all of the screen.
	var room: Rect2 = osd.corner() if mode != 0 else Rect2(Vector2.ZERO, screen)
	var from := room.position.x
	if sticks.has_area():
		# Beside the sticks, not over them.
		from = maxf(from, sticks.end.x + MARGIN)
	side = minf(side, floorf(minf(screen.x - MARGIN - from, room.size.y - 2.0 * MARGIN)))
	var left := screen.x - MARGIN - side
	# What is written along the bottom, where it reaches under the map: a
	# time bar, the settings lines, a lesson, a player's name and life.
	var under: float = maxf(lift, main.taken_below(left - MARGIN, screen.x))
	if _replay != null:
		under = maxf(under, _replay.bar_height())
	under = maxf(under, screen.y - room.end.y)
	# And under what the top has there, with room for two lines of the
	# radio's between: in a low window the map is smaller for it.
	var over: float = maxf(room.position.y, main.taken_above(left - MARGIN, screen.x) + 64.0 * Settings.text_scale())
	if screen.y - MARGIN - under - side < over:
		side = floorf(screen.y - MARGIN - under - over)
		left = screen.x - MARGIN - side
	no_room = side < LEAST_SIDE * k
	if no_room:
		return
	var at := Vector2(left, screen.y - MARGIN - under - side)
	if at != position or size != Vector2(side, side):
		position = at
		size = Vector2(side, side)
		_frame_layer.size = size
		_frame_layer.queue_redraw()
		queue_redraw()
		for mark: Mark in [_arrow, _north]:
			mark.scale = Vector2(k, k)
		_head.width = 2.0 * k


# --- Drawing ------------------------------------------------------------------------------

func _draw() -> void:
	# The ground where no picture reaches, as the map server has it.
	draw_rect(Rect2(Vector2.ZERO, size), Color(MapServer.GRASS.r, MapServer.GRASS.g, MapServer.GRASS.b) * _tint)


func _draw_ground() -> void:
	if _mpp <= 0.0:
		return
	var on := _ground_layer
	if ground.kind == Ground.Kind.PICTURE:
		if ground.picture != null:
			on.draw_texture_rect(ground.picture, Rect2(ground.picture_rect.position / _mpp, ground.picture_rect.size / _mpp), false)
		return
	for key in _tiles:
		var part: Rect2 = Ground.tile_rect(key)
		# A hair over its neighbours: turned, two tiles side by side can
		# leave a pixel of the ground between them.
		var rect := Rect2(part.position / _mpp, part.size / _mpp).grow(0.3)
		var texture: Texture2D = ground.tile(key)
		if texture != null:
			on.draw_texture_rect(texture, rect, false)
		else:
			var coarser: Array = ground.stand_in(key)
			if not coarser.is_empty():
				on.draw_texture_rect_region(coarser[0], rect, coarser[1])


func _draw_grid() -> void:
	if _grid_key.is_empty() or _mpp <= 0.0:
		return
	var step: float = _grid_key[0]
	var faint := Color(1.0, 1.0, 1.0, 0.13)
	var from := Vector2(_grid_key[1], _grid_key[2]) * step / _mpp
	var to := Vector2(_grid_key[3], _grid_key[4]) * step / _mpp
	for i in range(_grid_key[1], _grid_key[3] + 1):
		var x := i * step / _mpp
		_grid_layer.draw_line(Vector2(x, from.y), Vector2(x, to.y), faint, _k)
	for i in range(_grid_key[2], _grid_key[4] + 1):
		var y := i * step / _mpp
		_grid_layer.draw_line(Vector2(from.x, y), Vector2(to.x, y), faint, _k)


func _draw_fixed() -> void:
	if _mpp <= 0.0:
		return
	var on := _fixed_layer
	var k := _k
	if replaying:
		# The whole of what was flown, dim: each craft's line in its pieces.
		for line: Array in [[_second_px, _second_starts, Color(_second_colour, 0.45)], [_recorded_px, _recorded_starts, Color(1.0, 1.0, 1.0, 0.5)]]:
			for piece in _pieces(line[1], (line[0] as PackedVector2Array).size(), (line[0] as PackedVector2Array).size()):
				var part: PackedVector2Array = (line[0] as PackedVector2Array).slice(piece.x, piece.y)
				on.draw_polyline(part, Color(0.0, 0.0, 0.0, 0.45), 3.5 * k, true)
				on.draw_polyline(part, line[2], 1.5 * k, true)
	var next: int = _fixed_key[1] if _fixed_key.size() > 1 else -1
	for i in _gates.size():
		var middle := _gates[i] / _mpp
		var half := _gates_across[i] * maxf(_gates_half[i] / _mpp, 4.0 * k)
		on.draw_line(middle - half, middle + half, SHADE, 5.0 * k, true)
		on.draw_line(middle - half, middle + half, Osd.MAGENTA if i == next else INK, (3.5 if i == next else 2.5) * k, true)
	if _fixed_key.size() > 3:
		if not main.spawns.is_empty():
			var home := Vector2(_fixed_key[2].x, _fixed_key[2].z) / _mpp
			on.draw_arc(home, 5.0 * k, 0.0, TAU, 24, SHADE, 4.0 * k, true)
			on.draw_arc(home, 5.0 * k, 0.0, TAU, 24, INK, 2.0 * k, true)
		if main.tow != null:
			var spot := Vector2(_fixed_key[3].x, _fixed_key[3].z) / _mpp
			on.draw_arc(spot, 6.0 * k, 0.0, TAU, 24, SHADE, 4.0 * k, true)
			on.draw_arc(spot, 6.0 * k, 0.0, TAU, 24, MARKED, 2.0 * k, true)
			on.draw_line(spot - Vector2(9, 0) * k, spot + Vector2(9, 0) * k, MARKED, 1.5 * k, true)
			on.draw_line(spot - Vector2(0, 9) * k, spot + Vector2(0, 9) * k, MARKED, 1.5 * k, true)
	for place in _laps:
		on.draw_arc(place / _mpp, 4.0 * k, 0.0, TAU, 16, SHADE, 4.0 * k, true)
		on.draw_arc(place / _mpp, 4.0 * k, 0.0, TAU, 16, INK, 2.0 * k, true)
	for place in _marks:
		var at := place / _mpp
		var diamond := PackedVector2Array([at + Vector2(0, -5) * k, at + Vector2(5, 0) * k, at + Vector2(0, 5) * k, at + Vector2(-5, 0) * k])
		on.draw_colored_polygon(diamond, MARKED)
		diamond.append(diamond[0])
		on.draw_polyline(diamond, Color(0.0, 0.0, 0.0, 0.85), 1.5 * k, true)
	for dot: Array in _dots:
		on.draw_circle((dot[0] as Vector2) / _mpp, 4.5 * k, Color(0.0, 0.0, 0.0, 0.85))
		on.draw_circle((dot[0] as Vector2) / _mpp, 3.0 * k, dot[1])


func _draw_path() -> void:
	var line := _path_px
	var colours := _path_colours
	if replaying:
		# What has been shown so far, in colour: the other craft's line
		# under this one's, each in its pieces.
		if _mpp <= 0.0:
			return
		for piece in _pieces(_second_starts, _second_px.size(), _second_upto):
			_path_layer.draw_polyline(_second_px.slice(piece.x, piece.y), SHADE, 4.0 * _k, true)
			_path_layer.draw_polyline(_second_px.slice(piece.x, piece.y), _second_colour, 2.0 * _k, true)
		for piece in _pieces(_recorded_starts, _recorded_px.size(), _recorded_upto):
			_path_layer.draw_polyline(_recorded_px.slice(piece.x, piece.y), SHADE, 4.0 * _k, true)
			_path_layer.draw_polyline_colors(_recorded_px.slice(piece.x, piece.y), _recorded_colours.slice(piece.x, piece.y), 2.0 * _k, true)
		return
	if line.size() < 2 or _mpp <= 0.0:
		return
	_path_layer.draw_polyline(line, SHADE, 4.0 * _k, true)
	_path_layer.draw_polyline_colors(line, colours, 2.0 * _k, true)


## The edge, and the scale: a bar of a round number of metres with its
## length written over it.
func _draw_frame() -> void:
	var on := _frame_layer
	var k := _k
	on.draw_rect(Rect2(Vector2.ONE * k, size - 2.0 * Vector2.ONE * k), EDGE, false, 2.0 * k)
	if _mpp <= 0.0:
		return
	var metres := 1.0
	for round_one: float in [1.0, 2.0, 5.0, 10.0, 20.0, 50.0, 100.0, 200.0, 500.0, 1000.0, 2000.0, 5000.0, 10000.0]:
		if round_one / _mpp <= 0.42 * size.x:
			metres = round_one
	var long := metres / _mpp
	var from := Vector2(10.0 * k, size.y - 11.0 * k)
	var bar := PackedVector2Array([from + Vector2(0, -5) * k, from, from + Vector2(long, 0), from + Vector2(long, -5 * k)])
	on.draw_polyline(bar, SHADE, 4.0 * k)
	on.draw_polyline(bar, INK, 2.0 * k)
	var text := "%d m" % roundi(metres) if metres < 1000.0 else "%d km" % roundi(metres / 1000.0)
	var tall := maxi(16, roundi(16.0 * k))
	on.draw_string_outline(_font, from + Vector2(1.0 * k, -9.0 * k), text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, tall, roundi(5.0 * k), Color.BLACK)
	on.draw_string(_font, from + Vector2(1.0 * k, -9.0 * k), text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, tall, INK)


## North: the letter on its dark disc (the disc is the mark's own shape),
## on the map's rim the way north is. The mark is not turned with the map,
## so the letter stays upright.
func _draw_north() -> void:
	var tall := 16
	var wide := _font.get_string_size("N", HORIZONTAL_ALIGNMENT_LEFT, -1.0, tall).x
	_north.draw_string(_font, Vector2(-0.5 * wide, 5.5), "N", HORIZONTAL_ALIGNMENT_LEFT, -1.0, tall, INK)
