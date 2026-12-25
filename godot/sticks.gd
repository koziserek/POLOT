extends Control
## The sticks on screen (F4), as the sim has them: whatever flies it, a
## radio, a gamepad, the keyboard, or the radio through the flight
## controller in hardware in the loop. Mode 2: throttle and yaw on the
## left, pitch and roll on the right. At the bottom, in the middle, over
## whatever else is there (`lift`), or one to either side of it (`apart`).

var drone: Node
## How much of the bottom of the screen is taken up under it, px: the
## settings lines, a replay's time bar, the flight display's own bottom row
## (main.gd, `_lay_out_over`).
var lift := 0.0:
	set(to):
		if to != lift:
			lift = to
			queue_redraw()
## How far the two boxes stand apart, px; 0, as they come: close together.
var apart := 0.0:
	set(to):
		if to != apart:
			apart = to
			queue_redraw()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func _process(_delta: float) -> void:
	if visible:
		queue_redraw()


func _draw() -> void:
	if drone == null:
		return
	# (throttle, roll, pitch, yaw)
	var s: Vector4 = drone.get_sticks()
	var boxes := boxes()
	_gimbal(boxes[0], Vector2(s.w, s.x * 2.0 - 1.0))
	_gimbal(boxes[1], Vector2(s.y, s.z))


## The two sticks' boxes on the screen: the left one, the right one.
func boxes() -> Array[Rect2]:
	var screen := get_viewport_rect().size
	var side := side()
	var gap := maxf(side * 0.35, apart)
	var bottom := screen.y - maxf(side * 0.35, lift + side * 0.1)
	return [Rect2(Vector2(screen.x * 0.5 - gap * 0.5 - side, bottom - side), Vector2(side, side)),
			Rect2(Vector2(screen.x * 0.5 + gap * 0.5, bottom - side), Vector2(side, side))]


## How long a box's side is, px.
func side() -> float:
	return get_viewport_rect().size.y * 0.11


## What it takes up on the screen, with the dot of a stick at its end;
## nothing while it is not shown.
func taken() -> Rect2:
	if not visible:
		return Rect2()
	var boxes := boxes()
	return boxes[0].merge(boxes[1]).grow(boxes[0].size.x * 0.07)


## The same of each box by itself.
func taken_each() -> Array[Rect2]:
	if not visible:
		return []
	var boxes := boxes()
	return [boxes[0].grow(boxes[0].size.x * 0.07), boxes[1].grow(boxes[1].size.x * 0.07)]


## One stick's box and where it stands: `at` -1..1 right and up.
func _gimbal(box: Rect2, at: Vector2) -> void:
	var frame := Color(1, 1, 1, 0.55)
	draw_rect(box, Color(0, 0, 0, 0.3))
	draw_rect(box, frame, false, 2.0)
	var centre := box.get_center()
	draw_line(Vector2(box.position.x, centre.y), Vector2(box.end.x, centre.y), Color(1, 1, 1, 0.2), 1.0)
	draw_line(Vector2(centre.x, box.position.y), Vector2(centre.x, box.end.y), Color(1, 1, 1, 0.2), 1.0)
	var half := box.size * 0.5
	var dot := centre + Vector2(clampf(at.x, -1, 1) * half.x, -clampf(at.y, -1, 1) * half.y)
	draw_line(centre, dot, frame, 2.0)
	draw_circle(dot, box.size.x * 0.07, Color(1, 0.85, 0.3, 0.95))
	draw_arc(dot, box.size.x * 0.07, 0, TAU, 24, Color.BLACK, 1.5)
