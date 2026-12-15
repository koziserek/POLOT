extends Node
## A flying lesson: a list of steps, each with something to do and a test of
## whether it has been done, read from the map's metadata `lesson` (see
## maps/school.gd). `main.gd` makes one of these when the map has a lesson
## and calls `advance` every frame.
##
## The lesson is a Dictionary:
##   "title": String, "number": int, "of": int
##   "tutor": int      the help given unless a step says otherwise, as
##                     `Drone.set_tutor` takes it
##   "free": int       the help left on when the lesson is done
##   "view": int       the view to start in (main.gd's: 0 on board, 1 chase)
##   "steps": Array of Dictionaries:
##       "say": String       what to do
##       "ok": Callable      func(f: Dictionary) -> bool, see `_facts`;
##                           left out, being in the ball is enough
##       "at": Vector3, "r": float   a ball to be inside (optional)
##       "hold": float       seconds the test must stay true (default 0)
##       "tutor": int        the help for this step alone
##
## A step's test may keep what it needs between frames in `f["memo"]`,
## emptied when the step begins; a String it puts in `f["memo"]["note"]`
## is said once on the radio (a drill gone wrong, and starting again).

const LEVEL := 1
const LOCK_ROLL := 2
const LOCK_PITCH := 4
const LOCK_YAW := 8
const HOLD_HEIGHT := 16

var main: Node
var drone: Node3D
var race: Node
var lesson := {}
var steps: Array = []
var index := 0
var done := false

var _held := 0.0
var _time := 0.0
var _turned := 0.0
var _heading := 0.0
var _laps_before := 0
var _gates_before := 0
var _memo := {}
var _prev := Vector3.ZERO
var _said := ""
var _said_at := 0
var _panel: PanelContainer
var _back: StyleBoxFlat
var _column: VBoxContainer
var _head: Label
var _text: Label
var _bar: ProgressBar
var _ball: MeshInstance3D
var _beam: MeshInstance3D
var _skin: StandardMaterial3D
var _chime: AudioStreamPlayer


func setup(main_: Node, drone_: Node3D, race_: Node, layer: CanvasLayer, lesson_: Dictionary) -> void:
	main = main_
	drone = drone_
	race = race_
	lesson = lesson_
	steps = lesson.get("steps", [])

	# Along the bottom, over the settings lines (main.gd places it, see
	# `place_above`): out of the way of the flight display's middle, the
	# race line and the radio.
	_panel = PanelContainer.new()
	_back = StyleBoxFlat.new()
	_back.bg_color = Color(0.03, 0.04, 0.06, 0.72)
	_back.set_corner_radius_all(8)
	_panel.add_theme_stylebox_override("panel", _back)
	layer.add_child(_panel)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_column = VBoxContainer.new()
	_panel.add_child(_column)
	var column := _column
	_head = Label.new()
	_head.modulate = Color(0.65, 0.85, 1.0)
	column.add_child(_head)
	_text = Label.new()
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_text)
	_bar = ProgressBar.new()
	_bar.show_percentage = false
	_bar.max_value = 1.0
	column.add_child(_bar)

	# The ball to fly into, with a thin post down to the ground under it:
	# it is hard to tell how far off a ball in the air is without one.
	_skin = StandardMaterial3D.new()
	_skin.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_skin.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	# Seen from outside only: from inside it would tint the whole view.
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	_ball = MeshInstance3D.new()
	_ball.mesh = sphere
	_ball.material_override = _skin
	_ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ball)
	var post := CylinderMesh.new()
	post.top_radius = 0.04
	post.bottom_radius = 0.04
	post.height = 1.0
	_beam = MeshInstance3D.new()
	_beam.mesh = post
	_beam.material_override = _skin
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_beam)

	_chime = AudioStreamPlayer.new()
	var tone := AudioStreamWAV.new()
	tone.format = AudioStreamWAV.FORMAT_16_BITS
	tone.mix_rate = 22050
	var data := PackedByteArray()
	for i in 22050 * 22 / 100:
		var t := i / 22050.0
		var note := 990.0 if t < 0.1 else 1485.0
		var value := int(9000.0 * sin(TAU * note * t) * minf(1.0, (0.22 - t) * 20.0))
		data.append(value & 0xff)
		data.append((value >> 8) & 0xff)
	tone.data = data
	_chime.stream = tone
	add_child(_chime)
	_begin(0)


## Skip the step in hand (the N key).
func skip() -> void:
	if not done:
		_begin(index + 1)


## Back to the first step.
func again() -> void:
	done = false
	_begin(0)


func set_shown(on: bool) -> void:
	_panel.visible = on


## How large its text is written (`Settings.text_scale`).
func set_text_scale(scale: float) -> void:
	_back.set_content_margin_all(14.0 * scale)
	_column.custom_minimum_size.x = 760.0 * scale
	_head.add_theme_font_size_override("font_size", roundi(16.0 * scale))
	_text.add_theme_font_size_override("font_size", roundi(22.0 * scale))
	_bar.custom_minimum_size.y = 8.0 * scale


## Stand the panel with its foot `above` pixels over the bottom of the
## screen; what is then taken up along the bottom, in pixels.
func place_above(above: float) -> float:
	_panel.offset_bottom = -above
	_panel.offset_top = -above
	return above + _panel.size.y if _panel.visible else 0.0


func _begin(which: int) -> void:
	index = which
	_held = 0.0
	_time = 0.0
	_turned = 0.0
	_memo = {}
	_prev = drone.global_position
	_laps_before = _laps()
	_gates_before = race.gates_passed if race else 0
	if index >= steps.size():
		done = true
		drone.set_tutor(int(lesson.get("free", 0)))
		_ball.visible = false
		_beam.visible = false
		_show()
		return
	var step: Dictionary = steps[index]
	drone.set_tutor(int(step.get("tutor", lesson.get("tutor", 0))))
	var has_ball := step.has("at")
	_ball.visible = has_ball
	_beam.visible = has_ball
	if has_ball:
		var at: Vector3 = step["at"]
		var r: float = step.get("r", 1.5)
		_ball.position = at
		_ball.scale = Vector3.ONE * r
		_beam.position = Vector3(at.x, at.y * 0.5, at.z)
		_beam.scale = Vector3(1.0, maxf(at.y, 0.01), 1.0)
	_show()


func _laps() -> int:
	return maxi(race.lap - 1, 0) if race else 0


## What a step's test is told about the flight.
func _facts() -> Dictionary:
	var forward := -drone.global_transform.basis.z
	var heading := fposmod(rad_to_deg(atan2(forward.x, -forward.z)), 360.0)
	var velocity: Vector3 = drone.get_velocity()
	var sticks: Vector4 = drone.get_sticks()
	return {
		"pos": drone.global_position,
		# Where it was the frame before: to tell when it went through something.
		"prev": _prev,
		# Which way the nose points, and which way is up for the drone.
		"forward": forward,
		"up": drone.global_transform.basis.y,
		"height": drone.get_height(),
		"vel": velocity,
		"speed": Vector2(velocity.x, velocity.z).length(),
		"climb": velocity.y,
		# Compass heading of the nose: 0 north (-Z), 90 east (+X).
		"heading": heading,
		# Degrees turned since the step began: right is positive.
		"turned": _turned,
		"tilt": rad_to_deg(acos(clampf(drone.global_transform.basis.y.y, -1.0, 1.0))),
		"throttle": sticks.x, "roll": sticks.y, "pitch": sticks.z, "yaw": sticks.w,
		"armed": drone.is_armed(),
		"on_ground": drone.is_on_ground(),
		"time": _time,
		"laps": _laps() - _laps_before,
		"gates": (race.gates_passed if race else 0) - _gates_before,
		"memo": _memo,
	}


## How far `heading` is from `wanted`, degrees, 0..180.
static func off(heading: float, wanted: float) -> float:
	return absf(fposmod(heading - wanted + 180.0, 360.0) - 180.0)


func advance(delta: float) -> void:
	if done or steps.is_empty() or delta <= 0.0:
		return
	var step: Dictionary = steps[index]
	var forward := -drone.global_transform.basis.z
	var heading := rad_to_deg(atan2(forward.x, -forward.z))
	_turned += fposmod(heading - _heading + 180.0, 360.0) - 180.0 if _time > 0.0 else 0.0
	_heading = heading
	_time += delta
	var facts := _facts()
	var good := true
	if step.has("at"):
		var inside := drone.global_position.distance_to(step["at"]) <= float(step.get("r", 1.5))
		good = inside
		_skin.albedo_color = Color(0.3, 1.0, 0.4, 0.34) if inside else Color(1.0, 0.8, 0.2, 0.22)
	# The test runs every frame, in the ball or not: a drill may be keeping
	# count of something.
	if step.has("ok"):
		good = (step["ok"] as Callable).call(facts) and good
	_prev = drone.global_position
	if _memo.has("note"):
		# The same mistake over and over is said once every few seconds.
		var note := String(_memo["note"])
		_memo.erase("note")
		var now := Time.get_ticks_msec()
		if note != _said or now - _said_at > 3000:
			Radio.say(note)
			_said = note
			_said_at = now
	var hold: float = step.get("hold", 0.0)
	_held = _held + delta if good else 0.0
	_bar.visible = hold > 0.0
	_bar.value = clampf(_held / hold, 0.0, 1.0) if hold > 0.0 else 0.0
	if good and _held >= hold:
		_chime.play()
		_begin(index + 1)


func _show() -> void:
	var name_line := "FLYING SCHOOL  %d of %d:  %s" % [lesson.get("number", 1), lesson.get("of", 1), lesson.get("title", "")]
	if done:
		_head.text = name_line
		_text.text = String(lesson.get("after", "Lesson complete.")) + "\n(Backspace: the lesson again.  Esc, then Q: back to the start screen.)"
		_bar.visible = false
		return
	var step: Dictionary = steps[index]
	_head.text = "%s     step %d of %d   (N: skip the step)" % [name_line, index + 1, steps.size()]
	var words: String = step["say"]
	var bits := int(step.get("tutor", lesson.get("tutor", 0)))
	if bits & LEVEL and drone.get_flight_controller() != "built-in":
		words += "\n(This lesson levels the drone for you, which only the built-in flight controller does: choose it on the start screen.)"
	_text.text = words
