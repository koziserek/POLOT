extends RefCounted
## The 3" freestyle quad as it is drawn: a light open-prop X of 140 mm
## between opposite motors, with a 3 mm unibody bottom plate, a 2 mm top
## plate on four 20 mm standoffs, a 20x20 stack of three boards (4-in-1
## ESC, flight controller, analog video transmitter) on soft grommets, a
## 19 mm micro camera between two carbon side plates, 1404 motors under
## 3x3 three-bladed props, and a 4S 650 mAh pack strapped UNDER the frame,
## toothpick fashion, its XT30 hanging out behind. A teal TPU antenna mount
## on the top plate's tail carries the video antenna (a stubby RHCP cap)
## and the receiver's T dipole, with a red LED bar on its back. Not one
## product: the class as it is built (GEPRC, iFlight, Flywoo and home-cut
## 3" frames all look like this), sized from memory. Made here from
## measures (millimetres) with craft_kit.gd; drone_model.gd puts it
## together.
##
## From the sim (crates/core/src/airframe.rs, `three()`): the rotors' places
## (49.5 mm out on each diagonal, 12 mm above the centre of mass), their
## turning directions and the prop's radius (38.1 mm). Everything else is
## built down from the prop hubs: the prop's 6 mm hub, an M5 prop nut on the
## shaft, the 1404 motor (18.4 mm bell, 8 mm tall, a 2.6 mm collet), the
## 3 mm plate, the pack under it.
##
## Parts and sizes, mm (from memory unless the sim gives them):
## - bottom plate 3, body 38 x 80 with a 26 wide nose, arms 13 wide at the
##   root tapering to 9, round motor pads of 20.4 with a 9x9 M2 pattern and
##   a shaft hole, a lightening slot in each arm, slots for the strap;
## - top plate 2, 34 x 66, two windows over the stack, its front cut back
##   so that the camera can tilt;
## - standoffs M2 hex 20 tall, anodised blue, button heads both ends;
## - 20x20 stack: ESC 26 square (eight MOSFETs, MCU, shunt, motor and
##   battery pads), FC 26 square (QFP MCU, gyro, flash, USB-C, JST-SH
##   plugs, two status LEDs), VTX 24 square (shield can, u.FL, button,
##   LED), on soft grommets with nylon nuts;
## - motors 1404: base flange 17.2, stator with twelve coils, bell 18.4 x 8
##   with six windows in its top, M5 shaft and nylock nut;
## - props 3x3x3 (76 mm pitch, radius 38.1), a blade of 10.8 mm chord at
##   its widest, swept round tips (an HQProp T3x3x3 / Gemfan 3018 kind);
## - pack 4S 650 mAh, 30 x 27 x 57, on a 1.2 mm TPU pad, one 10 mm strap
##   with its buckle, XT30 on 18 AWG, balance lead with its JST-XH plug;
## - camera 19 x 19 x 14 micro with an M8 lens and focus ring, tilted up by
##   `lens_tilt` between 1.5 mm side plates (pivot screw, tilt slot);
## - receiver (ELRS, in heatshrink), 220 uF low-ESR capacitor, coax leads.
##
## Size (at the sim's measures, `tools/preview_craft_three.gd` prints them):
## body 39 730 triangles / 35 200 vertices (with generated LODs); each bell
## (with its magnets, collet, shaft and nut) 2 188 triangles; each prop 668
## triangles (a sheet drawn from both sides); with four of each 51 154. Draw calls: 1 body + 4 bells + 4 props (+ the 4
## blur discs drone_model.gd adds) = 13, all of the body in the one
## craft_paint material.
##
## Colours: carbon, teal TPU (antenna mount, battery pad), blue anodised
## bells and standoffs, a black pack with a white label, a red strap, orange front
## props and teal rear ones (front tells the nose), the red LED bar glows.
##
## What moves: the four props, each with its bell and prop nut, turned by
## drone_model.gd's `update` as for the Kayoumini (`_assemble`). Nothing
## else moves.
##
## Where it stands: the drawn craft's lowest point is the pack's underside,
## 37.8 mm under the centre of mass (`stands` below), and the sim stands it
## there: `three()` in crates/core/src/airframe.rs puts the undersides of
## its contact balls at that height (the same number, to be changed with
## this one), under the motors and the middle, so that it rests level.
##
## For the integrator, in drone_model.gd:
##     const Three := preload("res://craft_three.gd")
##     ## The 3" freestyle quad.
##     func setup_three(layout: PackedVector4Array, prop_radius: float, lens_tilt := 30.0) -> void:
##         _assemble(Three.build(layout, prop_radius, lens_tilt), layout, prop_radius)
## and in main.gd's `build_model`, before the final `else`:
##     elif craft.get_airframe() == "three":
##         built.setup_three(craft.get_rotor_layout(), craft.get_prop_radius(), 30.0)

const Kit := preload("res://craft_kit.gd")

# Colours (sRGB): change them here.
const CARBON := Color(0.035, 0.036, 0.04)
const TPU := Color(0.04, 0.58, 0.52)
const STANDOFF := Color(0.10, 0.22, 0.62)
const SCREW := Color(0.30, 0.31, 0.33)
const BOARD := Color(0.025, 0.03, 0.035)
const VTX_BOARD := Color(0.02, 0.07, 0.05)
const CHIP := Color(0.07, 0.07, 0.075)
const PINS := Color(0.55, 0.56, 0.58)
const SHIELD := Color(0.66, 0.67, 0.69)
const PAD := Color(0.80, 0.78, 0.72)
const PLUG := Color(0.88, 0.86, 0.80)
const GOLD := Color(0.85, 0.68, 0.30)
const GROMMET := Color(0.06, 0.06, 0.07)
const WIRE := Color(0.03, 0.03, 0.03)
const WIRE_PLUS := Color(0.72, 0.05, 0.04)
const CAMERA_WIRES := [Color(0.90, 0.75, 0.10), Color(0.72, 0.06, 0.04), Color(0.03, 0.03, 0.03)]
const BALANCE_WIRES := [Color(0.03, 0.03, 0.03), Color(0.72, 0.06, 0.04), Color(0.72, 0.06, 0.04), Color(0.72, 0.06, 0.04), Color(0.72, 0.06, 0.04)]
const CONNECTOR := Color(0.93, 0.70, 0.08)
const CAPACITOR := Color(0.10, 0.07, 0.18)
const RECEIVER := Color(0.10, 0.25, 0.70)
const MOTOR_BASE := Color(0.06, 0.06, 0.07)
const MOTOR_BELL := Color(0.09, 0.20, 0.58)
const MAGNET := Color(0.16, 0.16, 0.17)
const STATOR := Color(0.30, 0.30, 0.32)
const MOTOR_WINDING := Color(0.72, 0.38, 0.16)
const NYLON := Color(0.85, 0.86, 0.90)
const BATTERY := Color(0.07, 0.07, 0.08)
const BATTERY_LABEL := Color(0.80, 0.80, 0.77)
const STRAP := Color(0.55, 0.05, 0.05)
const BUCKLE := Color(0.40, 0.41, 0.43)
const CAMERA := Color(0.03, 0.03, 0.035)
const CAMERA_BOARD := Color(0.03, 0.10, 0.06)
const LENS_RING := Color(0.05, 0.05, 0.055)
const GLASS := Color(0.03, 0.04, 0.08)
const ANTENNA := Color(0.04, 0.04, 0.045)
const ANTENNA_TIP := Color(0.85, 0.85, 0.82)
const TAIL_LIGHT := Color(1.0, 0.06, 0.03)
const FC_LED := Color(0.10, 0.35, 1.0)
const FC_LED_2 := Color(0.15, 1.0, 0.25)
## The props: the front pair tells the nose from the tail.
const PROP_FRONT := Color(1.0, 0.45, 0.05)
const PROP_REAR := Color(0.05, 0.55, 0.50)

# Measures, mm.
const PLATE := 3.0
const TOP_PLATE := 2.0
const STANDOFFS := 20.0
const BODY_WIDE := 38.0
const BODY_TO := 38.0
const NOSE_FROM := -42.0
const TOP_FROM := -28.5
const TOP_TO := 38.0
const STANDOFF_X := 15.0
const STANDOFF_Z := [-24.5, 32.0]
const STACK_HOLES := 10.0
const PACK := Vector3(30.0, 27.0, 57.0)
const PACK_PAD := 1.2
const PROP_HUB := 6.0
const BELL_RADIUS := 9.2
const BELL_TALL := 8.0
const COLLET := 2.6
## Under the bell: the base and the gap to it.
const MOTOR_FOOT := 3.0
## The camera: its body, and its pivot's place (fore and aft, and up from
## the bottom plate's top).
const CAM := 19.0
const CAM_DEEP := 14.0
const CAM_Z := -36.0
const CAM_UP := 13.1


## The meshes of it: `layout` is `Drone.get_rotor_layout()`, `prop_radius`
## in metres as the sim gives them, `lens_tilt` in degrees.
static func build(layout: PackedVector4Array, prop_radius: float, lens_tilt := 30.0) -> Dictionary:
	var k := Kit.new()
	var radius := prop_radius * 1000.0
	var hub := layout[0].y * 1000.0
	var seat := hub - 0.5 * PROP_HUB
	var bell_top := seat - COLLET
	var bell_bottom := bell_top - BELL_TALL
	var plate_top := bell_bottom - MOTOR_FOOT
	var floor_y := plate_top - PLATE
	var top_bottom := plate_top + STANDOFFS
	var top_top := top_bottom + TOP_PLATE
	var motors: Array[Vector2] = []
	for rotor in layout:
		motors.append(Vector2(rotor.x, rotor.z) * 1000.0)

	# The bottom plate: body, nose and four tapered arms in one piece.
	var shapes: Array = [
		Kit.rounded_rect(Vector2(0.0, 0.5 * (BODY_TO - 30.0)), Vector2(BODY_WIDE, BODY_TO + 30.0), 4.0),
		Kit.rounded_rect(Vector2(0.0, 0.5 * (NOSE_FROM - 27.0)), Vector2(26.0, -27.0 - NOSE_FROM), 3.5),
	]
	var holes: Array = [
		Kit.rounded_rect(Vector2(0.0, -21.5), Vector2(12.0, 6.0), 2.0),
		Kit.slot(Vector2(0.0, 18.0), Vector2(0.0, 25.0), 2.4),
	]
	for side: float in [-1.0, 1.0]:
		holes.append(Kit.slot(Vector2(side * 15.8, -5.6), Vector2(side * 15.8, 5.6), 1.2))
		for z: float in STANDOFF_Z:
			holes.append(Kit.circle(Vector2(side * STANDOFF_X, z), 1.1, 10))
		for z: float in [-STACK_HOLES, STACK_HOLES]:
			holes.append(Kit.circle(Vector2(side * STACK_HOLES, z), 1.1, 10))
	for motor in motors:
		var root := Vector2(12.0 * signf(motor.x), 14.0 * signf(motor.y))
		var along := (motor - root).normalized()
		var across := Vector2(-along.y, along.x)
		shapes.append(PackedVector2Array([root + across * 6.5, motor + across * 4.6, motor - across * 4.6, root - across * 6.5]))
		shapes.append(Kit.circle(motor, 10.2, 36))
		holes.append(Kit.circle(motor, 2.8, 14))
		for s in 4:
			holes.append(Kit.circle(motor + Vector2.from_angle(along.angle() + PI * (0.25 + 0.5 * s)) * 6.36, 1.05, 8))
		holes.append(Kit.slot(root + along * 11.0, motor - along * 14.5, 1.7))
	k.paint(CARBON, 0.38, 0.0, Kit.WEAVE)
	k.extrude(Kit.filleted(Kit.joined(shapes), 3.0), floor_y, plate_top, 0.35, holes)

	# The top plate, cut back at the front for the camera.
	var top := Kit.joined([
		Kit.rounded_rect(Vector2(0.0, 0.5 * (TOP_TO - 26.0)), Vector2(36.0, TOP_TO + 26.0), 4.0),
		Kit.rounded_rect(Vector2(0.0, 0.5 * (TOP_FROM - 22.0)), Vector2(26.0, -22.0 - TOP_FROM), 3.5),
	])
	var top_holes: Array = [
		Kit.rounded_rect(Vector2(0.0, -10.0), Vector2(15.0, 8.5), 2.5),
		Kit.rounded_rect(Vector2(0.0, 10.0), Vector2(15.0, 8.5), 2.5),
	]
	for side: float in [-1.0, 1.0]:
		for z: float in STANDOFF_Z:
			top_holes.append(Kit.circle(Vector2(side * STANDOFF_X, z), 1.1, 10))
		top_holes.append(Kit.circle(Vector2(side * 7.0, 35.0), 1.1, 10))
	k.extrude(Kit.filleted(top, 2.0), top_bottom, top_top, 0.3, top_holes)

	# Four hex standoffs with a button head at each end.
	for side: float in [-1.0, 1.0]:
		for z: float in STANDOFF_Z:
			var at := Vector2(side * STANDOFF_X, z)
			k.place()
			k.paint(STANDOFF, 0.35, 0.85)
			k.extrude(Kit.circle(at, 2.0, 6, PI / 6.0), plate_top, top_bottom, 0.25)
			k.place(Vector3(at.x, 0.0, at.y))
			k.paint(SCREW, 0.35, 0.9)
			for end: Array in [[top_top, 1.0], [floor_y, -1.0]]:
				var y: float = end[0]
				var way: float = end[1]
				k.lathe(PackedVector2Array([Vector2(0.0, y), Vector2(1.9, y), Vector2(1.75, y + 0.5 * way), Vector2(1.1, y + 0.95 * way), Vector2(0.0, y + 1.05 * way)]) if way > 0.0 \
						else PackedVector2Array([Vector2(0.0, y - 0.9), Vector2(1.1, y - 0.85), Vector2(1.75, y - 0.45), Vector2(1.9, y), Vector2(0.0, y)]), 12)

	# The stack: ESC, FC and VTX on grommets round four M2 screws.
	var esc_y := plate_top + 3.8
	var esc_top := esc_y + 1.6
	var fc_y := esc_top + 4.0
	var fc_top := fc_y + 1.6
	var vtx_y := fc_top + 4.0
	var vtx_top := vtx_y + 1.0
	k.place(Vector3(0.0, esc_y + 0.8, 0.0))
	k.paint(BOARD, 0.5)
	k.box(Vector3(26.0, 1.6, 26.0), 2.0)
	k.place(Vector3(0.0, fc_y + 0.8, 0.0))
	k.box(Vector3(26.0, 1.6, 26.0), 2.0)
	k.place(Vector3(0.0, vtx_y + 0.5, 0.0))
	k.paint(VTX_BOARD, 0.5)
	k.box(Vector3(24.0, 1.0, 24.0), 2.0)
	# (colour, roughness, metallic, middle, size; the middle's height over
	# the board's top.)
	var parts: Array = []
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			for f in 2:
				parts.append([CHIP, 0.45, 0.1, Vector3(sx * (5.2 + 3.8 * f), esc_top + 0.5, sz * 3.0), Vector3(3.2, 1.0, 3.2)])
	parts.append_array([
		[CHIP, 0.45, 0.0, Vector3(0.0, esc_top + 0.4, -7.5), Vector3(4.0, 0.8, 4.0)],
		[PINS, 0.4, 0.8, Vector3(0.0, esc_top + 0.3, 3.0), Vector3(2.4, 0.6, 5.0)],
		[PAD, 0.4, 0.8, Vector3(-4.5, esc_top + 0.15, 11.6), Vector3(4.0, 0.3, 2.8)],
		[PAD, 0.4, 0.8, Vector3(4.5, esc_top + 0.15, 11.6), Vector3(4.0, 0.3, 2.8)],
		[CHIP, 0.4, 0.0, Vector3(0.0, fc_top + 0.6, 0.0), Vector3(7.0, 1.2, 7.0)],
		[PINS, 0.4, 0.8, Vector3(0.0, fc_top + 0.15, 0.0), Vector3(8.6, 0.3, 8.6)],
		[CHIP, 0.4, 0.0, Vector3(-5.5, fc_top + 0.45, -7.0), Vector3(3.0, 0.9, 3.0)],
		[CHIP, 0.4, 0.0, Vector3(5.5, fc_top + 0.4, -7.0), Vector3(3.0, 0.8, 4.0)],
		[CHIP, 0.4, 0.0, Vector3(6.5, fc_top + 0.35, 6.5), Vector3(2.5, 0.7, 2.0)],
		[SHIELD, 0.3, 0.9, Vector3(-10.3, fc_top + 1.6, 2.0), Vector3(7.4, 3.2, 8.9)],
		[PLUG, 0.6, 0.0, Vector3(0.0, fc_top + 0.9, -11.3), Vector3(6.4, 1.8, 2.8)],
		[PLUG, 0.6, 0.0, Vector3(0.0, fc_top + 0.9, 11.3), Vector3(8.4, 1.8, 2.8)],
		[PLUG, 0.6, 0.0, Vector3(11.3, fc_top + 0.9, 0.0), Vector3(2.8, 1.8, 8.4)],
		[SHIELD, 0.3, 0.9, Vector3(-4.0, fc_top + 0.5, 8.5), Vector3(2.6, 1.0, 3.4)],
		[SHIELD, 0.3, 0.9, Vector3(0.0, vtx_top + 1.1, -1.5), Vector3(14.0, 2.2, 14.0)],
		[GOLD, 0.3, 0.9, Vector3(6.0, vtx_top + 0.6, 8.5), Vector3(2.6, 1.2, 2.6)],
		[SHIELD, 0.3, 0.9, Vector3(-7.5, vtx_top + 0.7, 8.0), Vector3(3.0, 1.4, 3.0)],
		[CHIP, 0.4, 0.0, Vector3(9.0, vtx_top + 0.4, -6.0), Vector3(2.4, 0.8, 4.0)],
	])
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			for p in 3:
				parts.append([PAD, 0.4, 0.8, Vector3(sx * 11.8, esc_top + 0.15, sz * (2.5 + 2.0 * p)), Vector3(1.8, 0.3, 1.5)])
	for part: Array in parts:
		k.paint(part[0], part[1], part[2])
		k.place(part[3])
		k.box(part[4], 0.25)
	k.paint(FC_LED, 0.4, 0.0, Kit.GLOW)
	k.place(Vector3(5.5, fc_top + 0.3, 3.5))
	k.box(Vector3(1.6, 0.6, 1.0), 0.2)
	k.paint(FC_LED_2, 0.4, 0.0, Kit.GLOW)
	k.place(Vector3(5.5, fc_top + 0.3, 1.5))
	k.box(Vector3(1.6, 0.6, 1.0), 0.2)
	k.paint(FC_LED, 0.4, 0.0, Kit.GLOW)
	k.place(Vector3(-7.5, vtx_top + 0.3, 4.5))
	k.box(Vector3(1.6, 0.6, 1.0), 0.2)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			k.place(Vector3(sx * STACK_HOLES, 0.0, sz * STACK_HOLES))
			k.paint(GROMMET, 0.85)
			for gap: Vector2 in [Vector2(plate_top, esc_y), Vector2(esc_top, fc_y), Vector2(fc_top, vtx_y)]:
				k.lathe(PackedVector2Array([Vector2(0.0, gap.x), Vector2(1.9, gap.x), Vector2(2.2, 0.5 * (gap.x + gap.y)), Vector2(1.9, gap.y), Vector2(0.0, gap.y)]), 10)
			k.paint(NYLON, 0.7)
			k.extrude(Kit.circle(Vector2.ZERO, 2.0, 6, PI / 6.0), vtx_top, vtx_top + 1.6, 0.25)
			k.paint(SCREW, 0.35, 0.9)
			k.lathe(PackedVector2Array([Vector2(0.0, vtx_top + 1.6), Vector2(1.0, vtx_top + 1.6), Vector2(1.0, vtx_top + 2.3), Vector2(0.0, vtx_top + 2.3)]), 8)
			k.lathe(PackedVector2Array([Vector2(0.0, floor_y - 0.55), Vector2(1.5, floor_y - 0.5), Vector2(1.8, floor_y), Vector2(0.0, floor_y)]), 10)

	# The motors' still parts: base, stator, twelve coils. The base's screws
	# under the arm; three leads from each along its arm to the ESC.
	var coil_top := bell_top - 1.5
	var coil := PackedVector3Array()
	for p in Kit.rounded_rect(Vector2(0.0, 0.5 * (plate_top + 2.6 + coil_top)), Vector2(2.0, coil_top - plate_top - 2.6), 0.8, 2):
		coil.append(Vector3(0.0, p.y, p.x))
	for motor in motors:
		var at := Vector3(motor.x, 0.0, motor.y)
		var root := Vector2(12.0 * signf(motor.x), 14.0 * signf(motor.y))
		var along := (motor - root).normalized()
		k.place(at)
		k.paint(MOTOR_BASE, 0.4, 0.85)
		k.lathe(PackedVector2Array([
			Vector2(0.0, plate_top), Vector2(8.6, plate_top), Vector2(8.6, plate_top + 0.9), Vector2(7.8, plate_top + 1.5),
			Vector2(5.4, plate_top + 1.7), Vector2(5.0, bell_bottom + 1.0), Vector2(0.0, bell_bottom + 1.0),
		]), 32)
		k.paint(STATOR, 0.45, 0.8)
		k.lathe(PackedVector2Array([Vector2(0.0, plate_top + 2.4), Vector2(7.0, plate_top + 2.4), Vector2(7.0, coil_top - 0.6), Vector2(0.0, coil_top - 0.6)]), 24)
		k.paint(MOTOR_WINDING, 0.4, 0.75)
		for c in 12:
			var turn := TAU * c / 12.0
			k.at = Transform3D(Basis(Vector3.UP, -turn), at + Vector3(cos(turn), 0.0, sin(turn)) * 6.0)
			k.sweep(coil, Kit.circle(Vector2.ZERO, 0.6, 6), Vector3.ZERO, true)
		k.paint(SCREW, 0.35, 0.9)
		for s in 4:
			var hole := motor + Vector2.from_angle(along.angle() + PI * (0.25 + 0.5 * s)) * 6.36
			k.place(Vector3(hole.x, 0.0, hole.y))
			k.lathe(PackedVector2Array([Vector2(0.0, floor_y - 0.8), Vector2(1.0, floor_y - 0.75), Vector2(1.6, floor_y - 0.4), Vector2(1.7, floor_y), Vector2(0.0, floor_y)]), 10)
		k.place()
		k.paint(MOTOR_BASE, 0.5)
		var exit := motor - along * 8.3
		k.place(Vector3(exit.x, plate_top + 1.8, exit.y), Vector3(-along.x, 0.0, -along.y))
		k.lathe(PackedVector2Array([Vector2(0.0, -1.0), Vector2(1.8, -1.0), Vector2(1.6, 2.0), Vector2(0.0, 2.0)]), 10)
		k.place()
		k.paint(WIRE, 0.55)
		var sx := signf(motor.x)
		var sz := signf(motor.y)
		var across := Vector2(-along.y, along.x)
		for w in 3:
			var off := across * (w - 1) * 0.9
			var path := PackedVector3Array()
			var arm_length := (motor - root).length()
			for step: Array in [[arm_length - 9.5, plate_top + 1.8], [arm_length - 14.0, plate_top + 0.5], [8.0, plate_top + 0.5], [2.0, plate_top + 1.5]]:
				var p: Vector2 = root + along * step[0] + off
				path.append(Vector3(p.x, step[1], p.y))
			var pad_z := sz * (2.5 + 2.0 * (w if sx * sz > 0.0 else 2 - w))
			path.append(Vector3(sx * 15.0, esc_top + 0.5, pad_z))
			path.append(Vector3(sx * 12.2, esc_top + 0.45, pad_z))
			k.wire(Kit.smooth(path, 3), 0.42, 5)

	# The camera between its side plates, looking up by `lens_tilt`.
	var tilt := deg_to_rad(lens_tilt)
	var looks := Vector3(0.0, sin(tilt), -cos(tilt))
	var cam_up := Vector3(0.0, cos(tilt), sin(tilt))
	var cam_y := plate_top + CAM_UP
	var cam := Vector3(0.0, cam_y, CAM_Z)
	var side_plate := Kit.joined([
		Kit.circle(Vector2(CAM_Z, cam_y), 11.0, 36),
		Kit.rounded_rect(Vector2(CAM_Z + 4.0, 0.5 * (plate_top + cam_y)), Vector2(22.0, cam_y - plate_top), 1.5),
	])
	side_plate = Kit.without(side_plate, Kit.rounded_rect(Vector2(0.5 * (TOP_FROM - 1.0), top_bottom - 0.4 + 10.0), Vector2(1.0 - TOP_FROM, 20.0)))
	side_plate = Kit.grown(Kit.grown(side_plate, -1.0), 1.0)
	var arc := PackedVector2Array()
	for s in 9:
		arc.append(Vector2(CAM_Z, cam_y) + Vector2.from_angle(deg_to_rad(-12.0 - 6.5 * s)) * 9.1)
	for s in 9:
		arc.append(Vector2(CAM_Z, cam_y) + Vector2.from_angle(deg_to_rad(-64.0 + 6.5 * s)) * 6.9)
	var screw_at := Vector2(CAM_Z, cam_y) + Vector2.from_angle(deg_to_rad(-15.0 - clampf(lens_tilt, 0.0, 46.0))) * 8.0
	var sideways := Basis(Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0))
	for side: float in [-1.0, 1.0]:
		var inner := side * (0.5 * CAM + 0.2)
		var outer := inner + side * 1.5
		k.at = Transform3D(sideways, Vector3.ZERO)
		k.paint(CARBON, 0.38, 0.0, Kit.WEAVE)
		k.extrude(side_plate, minf(inner, outer), maxf(inner, outer), 0.3, [Kit.circle(Vector2(CAM_Z, cam_y), 1.1, 10), arc])
		k.paint(SCREW, 0.35, 0.9)
		for screw: Vector2 in [Vector2(CAM_Z, cam_y), screw_at]:
			k.place(Vector3(outer, screw.y, screw.x), Vector3(side, 0.0, 0.0))
			k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(1.9, 0.0), Vector2(1.75, 0.5), Vector2(1.1, 0.95), Vector2(0.0, 1.05)]), 12)
	k.place(cam, looks)
	k.paint(CAMERA, 0.45, 0.2)
	k.box(Vector3(CAM, CAM_DEEP, CAM), 2.0, 0.6)
	k.paint(CAMERA_BOARD, 0.5)
	k.place(cam - looks * (0.5 * CAM_DEEP + 0.5), looks)
	k.box(Vector3(CAM - 1.0, 1.0, CAM - 1.0), 1.5)
	k.paint(PLUG, 0.6)
	k.place(cam - looks * (0.5 * CAM_DEEP + 1.9) - cam_up * 5.0, looks)
	k.box(Vector3(6.0, 1.8, 3.0), 0.3)
	k.place(cam, looks)
	k.paint(CAMERA, 0.35, 0.4)
	var front := 0.5 * CAM_DEEP
	k.lathe(PackedVector2Array([Vector2(0.0, front - 0.2), Vector2(6.6, front - 0.2), Vector2(6.6, front + 2.0), Vector2(6.0, front + 2.5), Vector2(0.0, front + 2.5)]), 28)
	var ring := PackedVector2Array([Vector2(0.0, front + 2.5), Vector2(5.4, front + 2.5)])
	for g in 7:
		var y := front + 2.9 + 0.6 * g
		ring.append(Vector2(5.9, y - 0.2))
		ring.append(Vector2(5.9, y + 0.1))
		ring.append(Vector2(5.5, y + 0.3))
	ring.append_array(PackedVector2Array([Vector2(5.5, front + 7.6), Vector2(5.0, front + 8.0), Vector2(0.0, front + 8.0)]))
	k.paint(LENS_RING, 0.4, 0.5)
	k.lathe(ring, 28)
	k.paint(GLASS, 0.05, 0.7)
	k.lathe(PackedVector2Array([Vector2(0.0, front + 7.9), Vector2(4.1, front + 7.9), Vector2(3.7, front + 8.4), Vector2(2.6, front + 8.85), Vector2(1.3, front + 9.05), Vector2(0.0, front + 9.1)]), 24, true, false)
	k.place()
	for w in 3:
		k.paint(CAMERA_WIRES[w], 0.5)
		var x := 0.9 * (w - 1)
		var from := cam - looks * (0.5 * CAM_DEEP + 3.2) - cam_up * 5.0 + Vector3(x, 0.0, 0.0)
		k.wire(Kit.smooth(PackedVector3Array([from, from - looks * 2.5 + Vector3(0.0, -1.5, 0.0), Vector3(x, fc_top + 3.5, -15.5), Vector3(x, fc_top + 0.9, -12.6)]), 3), 0.32, 4)

	# The pack under the plate on its TPU pad, the strap round both, its
	# buckle underneath.
	var pack_y := floor_y - PACK_PAD - 0.5 * PACK.y
	var pack_bottom := pack_y - 0.5 * PACK.y
	var lengthwise := Basis(Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, -1, 0))
	k.place(Vector3(0.0, floor_y - 0.5 * PACK_PAD, 0.0))
	k.paint(TPU, 0.8)
	k.box(Vector3(25.0, PACK_PAD, 52.0), 2.5, 0.3)
	k.at = Transform3D(lengthwise, Vector3(0.0, pack_y, 0.0))
	k.paint(BATTERY, 0.45, 0.2)
	k.box(Vector3(PACK.x, PACK.z, PACK.y), 3.0, 1.2)
	k.paint(BATTERY_LABEL, 0.5)
	k.box(Vector3(PACK.x + 0.3, 34.0, PACK.y + 0.3), 3.1)
	k.paint(BATTERY, 0.5)
	k.box(Vector3(PACK.x + 0.4, 4.0, PACK.y + 0.4), 3.15)
	k.place()
	k.paint(STRAP, 0.9)
	var low := pack_bottom - 0.45
	var high := plate_top + 0.45
	var loop := PackedVector3Array()
	for p in Kit.rounded_rect(Vector2(0.0, 0.5 * (low + high)), Vector2(31.6, high - low), 1.5):
		loop.append(Vector3(p.x, p.y, 0.0))
	k.sweep(loop, Kit.strip(0.8, 10.0), Vector3.BACK, true)
	k.place(Vector3(-6.0, low - 0.6, 0.0))
	k.paint(BUCKLE, 0.35, 0.8)
	k.box(Vector3(8.0, 1.2, 12.0), 1.2, 0.3)
	k.place(Vector3(-6.0, low - 1.3, 0.0))
	k.paint(BATTERY, 0.5)
	k.box(Vector3(2.0, 0.4, 8.0), 0.5)

	# The power: the XT30 pigtail from the ESC's pads out over the tail, the
	# pair hanging behind, the pack's lead looping back down to it. The
	# capacitor on the pads, the balance lead round to its plug under the
	# strap.
	var plug_y := plate_top - 3.0
	k.paint(CONNECTOR, 0.5)
	k.place(Vector3(0.0, plug_y, 46.0))
	k.box(Vector3(10.2, 5.2, 10.0), 1.2, 0.4)
	k.place(Vector3(0.0, plug_y, 56.0))
	k.box(Vector3(10.6, 5.6, 10.0), 1.2, 0.4)
	for r in 3:
		k.place(Vector3(0.0, plug_y + 2.9, 53.5 + 2.2 * r))
		k.box(Vector3(8.0, 0.5, 1.0), 0.2)
	k.place()
	for side: float in [-1.0, 1.0]:
		k.paint(WIRE_PLUS if side < 0.0 else WIRE, 0.5)
		var x := 2.2 * side
		k.wire(Kit.smooth(PackedVector3Array([
			Vector3(4.5 * side, esc_top + 0.6, 11.6), Vector3(3.8 * side, esc_top + 0.9, 15.0), Vector3(x, plate_top + 1.2, 24.0),
			Vector3(x, plate_top + 1.0, 33.0), Vector3(x, plate_top + 0.9, 37.0), Vector3(x, plate_top + 0.2, 40.0), Vector3(x, plug_y, 42.5),
		]), 3), 0.95, 6)
		k.wire(Kit.smooth(PackedVector3Array([
			Vector3(x, plug_y, 61.0), Vector3(x, plug_y - 2.0, 64.5), Vector3(x, plug_y - 8.0, 64.0),
			Vector3(x, pack_y + 6.0, 40.0), Vector3(x, pack_y + 6.0, 32.0), Vector3(x, pack_y + 6.0, 28.0),
		]), 3), 0.95, 6)
	k.paint(CAPACITOR, 0.35, 0.3)
	k.place(Vector3(7.5, plate_top + 4.1, 17.0), Vector3.BACK)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(3.6, 0.0), Vector2(4.0, 0.4), Vector2(4.0, 10.6), Vector2(3.6, 11.0), Vector2(0.0, 11.0)]), 16)
	k.paint(SHIELD, 0.3, 0.9)
	k.lathe(PackedVector2Array([Vector2(0.0, 11.0), Vector2(3.6, 11.0), Vector2(3.6, 11.3), Vector2(0.0, 11.3)]), 16)
	k.place()
	for lead: float in [-1.0, 1.0]:
		k.paint(SHIELD, 0.3, 0.9)
		k.wire(PackedVector3Array([Vector3(7.5 + 1.4 * lead, plate_top + 4.1, 17.0), Vector3(5.5 + 1.0 * lead, esc_top + 0.4, 13.2), Vector3(4.5 + 1.2 * lead, esc_top + 0.3, 11.8)]), 0.3, 4)
	var plug_at := Vector3(0.5 * PACK.x + 3.0, pack_y, 9.0)
	for w in 5:
		k.paint(BALANCE_WIRES[w], 0.5)
		var yw := pack_y + 2.5 * (w - 2)
		k.wire(Kit.smooth(PackedVector3Array([
			Vector3(6.0 + 1.0 * w, pack_y + 5.0, 0.5 * PACK.z - 0.2), Vector3(9.0 + 0.9 * w, pack_y + 4.5, 0.5 * PACK.z + 3.0),
			Vector3(15.6 + 0.1 * w, pack_y + 1.2 * (w - 2) + 2.0, 0.5 * PACK.z - 1.0), Vector3(15.6, yw, 18.0), Vector3(16.5, yw, plug_at.z + 3.3),
		]), 3), 0.35, 4)
	k.paint(PLUG, 0.6)
	k.place(plug_at, Vector3.RIGHT)
	k.box(Vector3(14.9, 5.8, 7.0), 0.5, 0.3)

	# The receiver in its heatshrink behind the stack.
	k.place(Vector3(-8.5, plate_top + 1.75, 22.0))
	k.paint(RECEIVER, 0.35, 0.1)
	k.box(Vector3(9.0, 3.5, 13.0), 1.5, 0.5)

	# The antenna mount on the top plate's tail: the video antenna leaning
	# back, the receiver's dipole in a V, the LED bar on its back, the two
	# coax leads up to it from under the plate.
	var mount_y := top_top + 3.5
	k.place(Vector3(0.0, mount_y, 37.0))
	k.paint(TPU, 0.8)
	k.box(Vector3(18.0, 7.0, 14.0), 3.0, 0.8)
	k.paint(SCREW, 0.35, 0.9)
	for side: float in [-1.0, 1.0]:
		k.place(Vector3(side * 7.0, top_top + 7.0, 35.0))
		k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(1.9, 0.0), Vector2(1.75, 0.5), Vector2(1.1, 0.95), Vector2(0.0, 1.05)]), 12)
	var leans := Vector3(0.0, cos(deg_to_rad(35.0)), sin(deg_to_rad(35.0)))
	k.place(Vector3(0.0, top_top + 5.0, 38.5), leans)
	k.paint(TPU, 0.8)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(3.0, 0.0), Vector2(3.0, 9.0), Vector2(2.4, 11.0), Vector2(0.0, 11.0)]), 16)
	k.paint(ANTENNA, 0.5)
	k.lathe(PackedVector2Array([Vector2(0.0, 10.0), Vector2(1.1, 10.0), Vector2(1.1, 26.5), Vector2(0.0, 26.5)]), 10)
	k.lathe(PackedVector2Array([Vector2(0.0, 26.0), Vector2(2.6, 26.0), Vector2(5.0, 27.6), Vector2(5.4, 29.4), Vector2(5.2, 31.6), Vector2(4.3, 33.4), Vector2(2.7, 34.6), Vector2(0.0, 35.0)]), 24, true, false)
	for side: float in [-1.0, 1.0]:
		var out := Vector3(side * 0.62, 0.52, 0.58).normalized()
		k.place(Vector3(side * 6.5, top_top + 4.0, 41.5), out)
		k.paint(TPU, 0.8)
		k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(2.0, 0.0), Vector2(2.0, 8.5), Vector2(1.6, 10.0), Vector2(0.0, 10.0)]), 12)
		k.paint(ANTENNA, 0.55)
		k.lathe(PackedVector2Array([Vector2(0.0, 9.5), Vector2(0.6, 9.5), Vector2(0.6, 22.0), Vector2(0.45, 22.5), Vector2(0.45, 35.0), Vector2(0.0, 35.0)]), 8)
		k.paint(ANTENNA_TIP, 0.6)
		k.lathe(PackedVector2Array([Vector2(0.0, 34.5), Vector2(0.65, 34.5), Vector2(0.65, 36.5), Vector2(0.3, 37.0), Vector2(0.0, 37.0)]), 8)
	k.place()
	k.paint(ANTENNA, 0.55)
	k.wire(Kit.smooth(PackedVector3Array([
		Vector3(6.0, vtx_top + 1.0, 8.5), Vector3(5.0, vtx_top + 2.0, 14.0), Vector3(2.0, vtx_top + 2.2, 28.0),
		Vector3(0.0, vtx_top + 2.0, 38.5), Vector3(0.0, top_top - 1.5, 41.0), Vector3(0.0, top_top + 1.5, 41.0),
	]), 3), 0.6, 6)
	k.wire(Kit.smooth(PackedVector3Array([
		Vector3(-8.5, plate_top + 3.4, 26.0), Vector3(-7.5, plate_top + 5.0, 33.0), Vector3(-6.5, vtx_top, 39.5),
		Vector3(-6.5, top_top - 1.5, 41.5), Vector3(-6.5, top_top + 1.5, 41.5),
	]), 3), 0.5, 6)
	k.place(Vector3(0.0, mount_y, 44.4))
	k.paint(BOARD, 0.5)
	k.box(Vector3(16.0, 4.6, 0.8), 0.3)
	k.paint(TAIL_LIGHT, 0.4, 0.0, Kit.GLOW)
	for x: float in [-5.0, 0.0, 5.0]:
		k.place(Vector3(x, mount_y, 45.0))
		k.box(Vector3(2.6, 2.6, 0.6), 0.2)

	# What turns: the bell with its windowed top over the magnets, the
	# collet, the M5 shaft and its nylock nut, about the prop's middle.
	var bell := Kit.new()
	var bb := bell_bottom - hub
	var bt := bell_top - hub
	var s0 := seat - hub
	bell.paint(MAGNET, 0.5, 0.6)
	bell.lathe(PackedVector2Array([Vector2(7.4, bb + 0.6), Vector2(8.45, bb + 0.6), Vector2(8.45, bt - 1.2), Vector2(7.4, bt - 1.2)]), 28)
	bell.paint(MOTOR_BELL, 0.3, 0.85)
	bell.lathe(PackedVector2Array([
		Vector2(8.4, bb), Vector2(BELL_RADIUS - 0.35, bb), Vector2(BELL_RADIUS, bb + 0.4), Vector2(BELL_RADIUS, bt - 1.0),
		Vector2(BELL_RADIUS - 0.4, bt - 0.6), Vector2(8.4, bt - 0.6),
	]), 36)
	var openings: Array = []
	for s in 6:
		var opening := PackedVector2Array()
		for step in 6:
			opening.append(Vector2.from_angle(TAU * s / 6.0 + deg_to_rad(-21.0 + 8.4 * step)) * 7.5)
		for step in 4:
			opening.append(Vector2.from_angle(TAU * s / 6.0 + deg_to_rad(15.0 - 10.0 * step)) * 3.9)
		openings.append(opening)
	bell.extrude(Kit.circle(Vector2.ZERO, BELL_RADIUS - 0.3, 36), bt - 1.2, bt, 0.35, openings)
	bell.lathe(PackedVector2Array([Vector2(0.0, bt - 0.1), Vector2(3.9, bt - 0.1), Vector2(3.6, s0 - 0.8), Vector2(4.4, s0 - 0.6), Vector2(4.4, s0), Vector2(0.0, s0)]), 20)
	bell.paint(SCREW, 0.3, 0.9)
	var nut_y := s0 + PROP_HUB
	bell.lathe(PackedVector2Array([Vector2(0.0, s0), Vector2(2.45, s0), Vector2(2.45, nut_y + 4.6), Vector2(2.1, nut_y + 4.95), Vector2(0.0, nut_y + 4.95)]), 10)
	bell.extrude(Kit.circle(Vector2.ZERO, 4.6, 6), nut_y, nut_y + 3.2, 0.35)
	bell.lathe(PackedVector2Array([Vector2(2.5, nut_y + 3.1), Vector2(4.0, nut_y + 3.1), Vector2(4.0, nut_y + 4.0), Vector2(3.6, nut_y + 4.3), Vector2(2.5, nut_y + 4.3)]), 16)
	bell.paint(NYLON, 0.6)
	bell.lathe(PackedVector2Array([Vector2(2.48, nut_y + 4.25), Vector2(3.5, nut_y + 4.25), Vector2(3.5, nut_y + 4.4), Vector2(2.48, nut_y + 4.4)]), 16)

	# The props: three blades, widest a third of the way out, round tips
	# swept back, pitched for three inches a turn where that is not too
	# steep to mould.
	var props: Array[ArrayMesh] = []
	var prop_triangles := 0
	for lead: float in [1.0, -1.0]:
		var prop := Kit.new()
		prop.lathe(PackedVector2Array([Vector2(2.6, s0), Vector2(4.6, s0), Vector2(4.6, s0 + PROP_HUB - 0.4), Vector2(4.2, s0 + PROP_HUB), Vector2(2.6, s0 + PROP_HUB)]), 20)
		for b in 3:
			prop.at = Transform3D(Basis(Vector3.UP, TAU * b / 3.0), Vector3.ZERO)
			prop.blade(4.0, radius,
				[[4.0, 6.0], [8.0, 8.8], [13.0, 10.8], [19.0, 10.6], [26.0, 9.4], [radius - 5.0, 7.6], [radius - 1.6, 5.6], [radius - 0.5, 3.8], [radius, 1.6]],
				[[4.0, 34.0], [9.0, 40.0], [13.0, 41.0], [17.0, 35.4], [22.0, 28.8], [28.0, 23.4], [33.0, 20.1], [radius, 17.6]],
				[[4.0, 0.0], [15.0, -1.2], [26.0, 0.0], [radius - 3.0, 2.6], [radius, 4.4]], lead)
		props.append(prop.mesh())
		prop_triangles = prop.triangles()

	return {
		"body": k.mesh(true),
		"bell": bell.mesh(),
		# Clockwise seen from above first, as the layout's +1.
		"props": props,
		"front": PROP_FRONT,
		"rear": PROP_REAR,
		"camera_at": (cam + looks * (front + 9.2)) * 0.001,
		"camera_tilt": lens_tilt,
		"triangles": k.triangles() + 4 * bell.triangles() + 4 * prop_triangles,
		"body_triangles": k.triangles(),
		"bell_triangles": bell.triangles(),
		"prop_triangles": prop_triangles,
		# How far under the centre of mass its lowest point (the pack) is, m.
		"stands": -pack_bottom * 0.001,
	}
