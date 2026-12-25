extends RefCounted
## What a radio's switches and knobs do in the game, beyond the sticks and
## arming, for the radio layout chosen on the start screen (`Settings.
## RADIO_LAYOUTS`). Read from the radio's channels as the sim has them (a
## receiver, or the board in hardware in the loop), every frame. A switch
## acts when it moves to a new position, and once when the radio is first
## seen, so that the game starts as the switches stand; a knob acts when it
## turns, so that the keys still work between.
##
## The Boxer layout (channels counted from 1, as the radio has them):
##   5  SA     turtle mode, on high (on a board in the loop, Betaflight's
##             own flip over after crash, set on the board)
##   6  SB     flight mode: acro, angle, horizon
##   7  SC     flight readout: none, digital, glass cockpit
##   8  SD     camera: low, the realistic one (fisheye lens, richer light,
##             a small camera's look); high, the standard one
##   9  SE     arms (as the usual layout's arm channel, `Drone.
##             set_usual_arm_channel`)
##   10 SF     reset to the spawn point, on press; in a match with rays
##             (versus.gd) it fires them instead, for as long as it is held;
##             in a tow with two pilots it lets the line go instead
##   11 S1     camera angle: centred, the angle it starts at (the start
##             screen's, or the drone's own); 35 degrees either way
##   12 S2     field of view: centred 95 degrees, 50 to 140 at its ends
##
## Any radio: in such a match the channel chosen on the start screen
## (`Settings.fire_channel`) fires while it is high, and in a tow with two
## pilots lets the line go.

const Settings := preload("res://settings.gd")

## How far a knob must turn (of -1..1) before it counts as turned.
const KNOB_STEP := 0.02
## The camera angle's reach either side of its centre, degrees.
const TILT_REACH := 35.0

var main: Node
## Each switch's last position (-1, 0, 1) and each knob's last value.
var _switch := {}
var _knob := {}
var _tilt_centre := -1.0
var _device := ""
## Whether the radio's fire switch is held now, in a match that has one.
var fire := false


func _init(owner: Node) -> void:
	main = owner


## The device the switches were last read from; empty with none.
func device() -> String:
	return _device


## Whether the device flown with is a radio: its channels are switches and
## knobs. A gamepad's extra axes are triggers, and are left alone.
static func is_radio(device: String) -> bool:
	var d := device.to_lower()
	return d.begins_with("radio") or "boxer" in d or "edgetx" in d or "opentx" in d


func update() -> void:
	var device: String = main.drone.get_stick_device()
	if device != _device:
		_device = device
		if is_radio(device):
			Settings.set_arm_channel(main.drone, device)
	# (In a tow with two pilots the same switch lets the line go.)
	var firing: bool = ((main.versus != null and main.versus.takes_fire()) or (main.tow != null and main.tow.two)) and is_radio(device)
	fire = false
	if firing and Settings.fire_channel > 0:
		var all: PackedFloat32Array = main.drone.get_raw_axes()
		fire = all.size() >= Settings.fire_channel and all[Settings.fire_channel - 1] > 0.33
	if not Settings.boxer_layout(device) or not is_radio(device):
		_switch.clear()
		_knob.clear()
		return
	var ch: PackedFloat32Array = main.drone.get_raw_axes()
	if ch.size() < 10:
		return
	if firing and Settings.fire_channel == 0:
		# SF fires, and is seen where it stands when it resets again.
		fire = ch[9] > 0.33
		_switch[9] = 1 if fire else (-1 if ch[9] < -0.33 else 0)
	if _tilt_centre < 0.0:
		_tilt_centre = main.camera.rotation_degrees.x
	_on_switch(4, ch[4], func(p: int) -> void: _turtle(p > 0))
	_on_switch(5, ch[5], func(p: int) -> void: _flight_mode(p))
	_on_switch(6, ch[6], func(p: int) -> void: _readout(p))
	_on_switch(7, ch[7], func(p: int) -> void: _camera_realism(p < 0))
	if not (firing and Settings.fire_channel == 0):
		_on_switch(9, ch[9], func(p: int) -> void: _reset(p > 0))
	if ch.size() > 10:
		_on_knob(10, ch[10], func(v: float) -> void: _camera_angle(v))
	if ch.size() > 11:
		_on_knob(11, ch[11], func(v: float) -> void: _field_of_view(v))


func _on_switch(index: int, value: float, act: Callable) -> void:
	var position := -1 if value < -0.33 else (1 if value > 0.33 else 0)
	if _switch.get(index, 99) != position:
		var first := not _switch.has(index)
		_switch[index] = position
		# The momentary reset does not act on first sight.
		if not (first and index == 9):
			act.call(position)


func _on_knob(index: int, value: float, act: Callable) -> void:
	if not _knob.has(index) or absf(value - float(_knob[index])) >= KNOB_STEP:
		_knob[index] = value
		act.call(value)


func _turtle(on: bool) -> void:
	# On a board in the loop the switch is Betaflight's own flip over after
	# crash (`scripts/boxer-hitl.cli`): the board turns the motors.
	if main.current_fc == main.FC_BETAFLIGHT_HITL:
		return
	if main.drone.is_plane() or main.drone.is_heli() or main.drone.is_turtle() == on:
		return
	main.drone.set_turtle(on)
	Radio.say("turtle mode on: arm, then push the stick towards the side to lift" if on else "turtle mode off")


func _flight_mode(position: int) -> void:
	if main.lesson:
		return
	# Acro, angle, horizon (`main.FLIGHT_MODES`: 0, 2, 3); a plane on a
	# firmware has acro only of these.
	var mode: int = [0, 2, 3][position + 1]
	if not main.plane_levels(mode):
		mode = 0
	if main.drone.get_flight_mode() != mode:
		main.drone.set_flight_mode(mode)
		Radio.say(main.FLIGHT_MODES[mode][1])


func _readout(position: int) -> void:
	if position < 0:
		main._show_flight(false)
		return
	main.osd.mode = 2 if position == 0 else 3
	main._show_flight(true)


func _camera_realism(on: bool) -> void:
	main._set_fisheye(on)
	main._set_rich_light(on)
	main.camera_look = on
	main._apply_lens()


func _reset(pressed: bool) -> void:
	if not pressed:
		return
	main.key_throttle = 0.0
	main.drone.reset()
	main.director.reset()
	main._restart_race()


## The camera angle the knob turns about, or -1 before the knob is read.
func tilt_centre() -> float:
	return _tilt_centre


func move_tilt_centre(by_deg: float) -> float:
	_tilt_centre = clampf(_tilt_centre + by_deg, 0.0, main.CAMERA_TILT_MAX_DEG)
	return _tilt_centre


func _camera_angle(value: float) -> void:
	main.camera.rotation_degrees.x = clampf(_tilt_centre + value * TILT_REACH, 0.0, main.CAMERA_TILT_MAX_DEG)


func _field_of_view(value: float) -> void:
	var fov: float = main.CAMERA_FOV_DEG
	if value >= 0.0:
		fov = lerpf(main.CAMERA_FOV_DEG, main.CAMERA_FOV_MAX_DEG, value)
	else:
		fov = lerpf(main.CAMERA_FOV_DEG, main.CAMERA_FOV_MIN_DEG, -value)
	main.camera.fov = fov
