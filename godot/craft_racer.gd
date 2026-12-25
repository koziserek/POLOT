extends RefCounted
## The racer as it is drawn: a 5" freestyle quad on 6S, the game's default
## craft. Modelled on the common modern build rather than one product: a
## true-X frame with a 5 mm carbon unibody bottom plate and a 2 mm top plate
## on 25 mm standoffs (as ImpulseRC's Apex, TBS's Source One or iFlight's
## Nazgul are made), aluminium camera side plates, 2207 motors, three-bladed
## 5.1" props of the HQ Ethix S5 / Gemfan 51466 kind, a 30x30 stack (4-in-1
## ESC under the flight controller) with an O3-class digital video unit on
## top, an ELRS receiver with its T antenna in zip-tie tubes, the video
## antenna on a TPU mount at the tail, and a 6S 1300 mAh pack strapped on top
## with its XT60 and balance lead. Made here from measures (millimetres)
## with craft_kit.gd; drone_model.gd puts it together.
##
## The rotors' places, their turning and the prop's radius come from the sim
## (crates/core/src/airframe.rs, `Airframe::Racer` = `DroneParams::default()`
## in params.rs: motors at +-78 mm both ways, 220 mm diagonally, 15 mm above
## the centre of mass, props 63.5 mm in radius). Everything else is built
## down and up from the props' middle with the real parts' sizes, so the
## bottom plate's underside is 22.4 mm under the props' plane and the feet
## 24.9 mm. The sim stands the racer where these feet are: 15.4 mm under the
## centre of mass (`stands` below; `RACER_STANDS` in crates/core/src/params.rs
## is the same number, to be changed with it).
##
## Sizes (mm). Frame from memory of the class: bottom plate 5 thick, its
## body 38 x 128, arms 20 wide at the root tapering to 15 with 30 mm motor
## pads (16x16 M3 holes, a bore for the bearing's clip); top plate 2 thick,
## 46 x 116 with two strap slots. 2207 motor: bell 27.8 across, 13 high, a
## 22 mm stator, 5.5 mm base, M5 shaft, flanged nylock nut (8 across the
## flats). Prop: hub 13 across and 7.5 high, blades 16.8 at their widest,
## pitch 4.66" (21.6 degrees at three quarters of the radius). Stack 36 x 36
## boards on 30.5 holes. Video unit 32 x 32 x 8 with fins; camera 20 x 20
## x 16 with a 14.5 mm lens, between the side plates, tilted on a pivot.
## Pack 74 x 36 x 34 (a 6S 1300 is 72 to 76 x 35 to 37 x 33 to 38).
##
## Counts (racer layout, built at 25 degrees of tilt): body 33 506
## triangles / 30 102 vertices (with automatic LODs); each motor bell with
## its nut 2 232 triangles / 2 272 vertices; each prop 668 triangles / 494
## vertices, drawn from both sides (two meshes, one for each turning); 45 106
## triangles in all. In the game: one
## draw call for the body, and per rotor one for the bell, one for the prop
## and one for its blur disc: 13 in all (as the Kayoumini).
##
## Colours: carbon; aluminium parts (standoffs, camera plates, prop nuts)
## anodised red; motors dark with a bright machined edge; black TPU; the
## pack black with a yellow wrap, as the old drawn racer's yellow pack; the
## front props orange and the rear ones dark grey (the game's sign of the
## nose); a red tail light and the boards' small LEDs glow.
##
## What moves: the bells (with prop nut) and the props, spun by
## drone_model.gd's `update` from the sim's rotor speeds; the camera's tilt
## is built in (`lens_tilt`).
##
## Integration (drone_model.gd), as the Kayoumini:
##     const Racer := preload("res://craft_racer.gd")
##     func setup_racer(layout: PackedVector4Array, prop_radius: float, lens_tilt := 25.0) -> void:
##         _assemble(Racer.build(layout, prop_radius, lens_tilt), layout, prop_radius)
## and in main.gd `build_model`, before the last `else`:
##     elif craft.get_airframe() == "racer":
##         built.setup_racer(craft.get_rotor_layout(), craft.get_prop_radius(), 25.0)

const Kit := preload("res://craft_kit.gd")

# Colours (sRGB): change them here.
const CARBON := Color(0.035, 0.036, 0.04)
const ANODISED := Color(0.62, 0.07, 0.05)
const TPU := Color(0.05, 0.05, 0.055)
const SCREW := Color(0.34, 0.35, 0.37)
const NYLON := Color(0.06, 0.06, 0.065)
const BOARD := Color(0.025, 0.03, 0.035)
const CHIP := Color(0.07, 0.07, 0.075)
const FET := Color(0.10, 0.10, 0.11)
const SOLDER := Color(0.70, 0.71, 0.72)
const PLUG := Color(0.88, 0.86, 0.80)
const GROMMET := Color(0.32, 0.12, 0.45)
const SHELL := Color(0.16, 0.165, 0.18)
const WIRE := Color(0.03, 0.03, 0.03)
const WIRE_PLUS := Color(0.70, 0.05, 0.04)
const MOTOR_WIRES := [Color(0.03, 0.03, 0.03), Color(0.03, 0.03, 0.03), Color(0.03, 0.03, 0.03)]
const SLEEVE := Color(0.05, 0.05, 0.055)
const XT60 := Color(0.95, 0.74, 0.10)
const CAPACITOR := Color(0.06, 0.07, 0.11)
const CAPACITOR_STRIPE := Color(0.70, 0.72, 0.75)
const MOTOR_BASE := Color(0.08, 0.08, 0.09)
const MOTOR_BELL := Color(0.10, 0.10, 0.11)
const MOTOR_EDGE := Color(0.72, 0.73, 0.75)
const MOTOR_WINDING := Color(0.72, 0.38, 0.16)
const BATTERY := Color(0.05, 0.05, 0.055)
const BATTERY_LABEL := Color(0.90, 0.66, 0.08)
const BATTERY_PAD := Color(0.10, 0.10, 0.11)
const BALANCE := Color(0.92, 0.92, 0.88)
const STRAP := Color(0.07, 0.07, 0.08)
const STRAP_GRIP := Color(0.62, 0.07, 0.05)
const BUCKLE := Color(0.45, 0.46, 0.48)
const CAMERA := Color(0.03, 0.03, 0.035)
const LENS_RING := Color(0.12, 0.12, 0.13)
const GLASS := Color(0.03, 0.04, 0.08)
const RIBBON := Color(0.10, 0.10, 0.11)
const RECEIVER := Color(0.10, 0.25, 0.55)
const ANTENNA := Color(0.04, 0.04, 0.045)
const RADOME := Color(0.85, 0.85, 0.82)
const GOLD := Color(0.85, 0.65, 0.25)
const TAIL_LIGHT := Color(1.0, 0.06, 0.03)
const LED_BLUE := Color(0.10, 0.35, 1.0)
const LED_GREEN := Color(0.10, 1.0, 0.25)
## The props: the front pair tells the nose from the tail.
const PROP_FRONT := Color(1.0, 0.42, 0.05)
const PROP_REAR := Color(0.16, 0.17, 0.19)

# Measures, mm.
const PLATE := 5.0
const TOP := 2.0
const STANDOFFS := 25.0
const FEET := 2.5
const PROP_HUB := 7.5
const BELL_RADIUS := 13.9
const BELL_HEIGHT := 13.0
const BASE_HEIGHT := 5.5
const STATOR := 11.0
const STACK_HOLES := 30.5
const BOARD_SIZE := 36.0
const PACK := Vector3(36.0, 34.0, 74.0)
## The pack's middle, fore and aft: a little back, for the camera's weight.
const PACK_AT := 3.0
## Where the camera turns on its side plates (z) and how far its face is
## ahead of that.
const PIVOT_Z := -51.0
const CAMERA_DEEP := 16.0
const LENS_RADIUS := 7.25
## The props' widest chord and how they are pitched: HQ Ethix S5 / Gemfan
## 51466 class, 4.66" a turn.
const PITCH := 118.4


## The meshes of it: `layout` is `Drone.get_rotor_layout()` and
## `prop_radius` in metres as the sim gives them, `lens_tilt` in degrees.
static func build(layout: PackedVector4Array, prop_radius: float, lens_tilt := 25.0) -> Dictionary:
	var k := Kit.new()
	var radius := prop_radius * 1000.0
	var hub := layout[0].y * 1000.0
	var seat := hub - 0.5 * PROP_HUB
	var bell_bottom := seat - BELL_HEIGHT
	var plate_top := bell_bottom - 0.6 - BASE_HEIGHT
	var floor_y := plate_top - PLATE
	var top_bottom := plate_top + STANDOFFS
	var top_top := top_bottom + TOP
	var motors: Array[Vector2] = []
	for rotor in layout:
		motors.append(Vector2(rotor.x, rotor.z) * 1000.0)

	# The bottom plate, one piece: a body and four tapered arms with round
	# motor pads, filleted where they meet; the stack's and the standoffs'
	# holes, three pockets, each pad's bore and its four M3 holes.
	var shapes: Array = [Kit.rounded_rect(Vector2.ZERO, Vector2(38.0, 128.0), 6.0)]
	var holes: Array = [
		Kit.rounded_rect(Vector2(0.0, -40.0), Vector2(14.0, 10.0), 3.0),
		Kit.rounded_rect(Vector2(0.0, 36.0), Vector2(14.0, 12.0), 3.0),
		Kit.rounded_rect(Vector2.ZERO, Vector2(12.0, 12.0), 3.0),
	]
	var stack := STACK_HOLES * 0.5
	var stack_at: Array[Vector2] = [Vector2(stack, stack), Vector2(-stack, stack), Vector2(stack, -stack), Vector2(-stack, -stack)]
	var standoffs: Array[Vector2] = [Vector2(17.0, -32.0), Vector2(-17.0, -32.0), Vector2(14.0, 54.0), Vector2(-14.0, 54.0)]
	var plate_screws: Array[Vector2] = [Vector2(11.3, -58.0), Vector2(-11.3, -58.0), Vector2(11.3, -45.5), Vector2(-11.3, -45.5)]
	for at in stack_at + standoffs:
		holes.append(Kit.circle(at, 1.6, 10))
	for at in plate_screws:
		holes.append(Kit.circle(at, 1.1, 8))
	for motor in motors:
		var along := motor.normalized()
		var across := Vector2(-along.y, along.x)
		var reach := motor.length()
		shapes.append(PackedVector2Array([
			along * 12.0 + across * 10.0, along * reach + across * 7.5, along * reach - across * 7.5, along * 12.0 - across * 10.0,
		]))
		shapes.append(Kit.circle(motor, 15.0, 36))
		holes.append(Kit.circle(motor, 4.5, 16))
		for s in 4:
			holes.append(Kit.circle(motor + Vector2.from_angle(along.angle() + PI * (0.25 + 0.5 * s)) * 8.0 * sqrt(2.0), 1.6, 10))
	k.paint(CARBON, 0.38, 0.0, Kit.WEAVE)
	k.extrude(Kit.filleted(Kit.joined(shapes), 6.0), floor_y, plate_top, 0.5, holes)

	# The top plate, with two slots for each strap and pockets under the
	# pack.
	var top_shape := Kit.joined([
		Kit.rounded_rect(Vector2(0.0, 1.0), Vector2(34.0, 116.0), 5.0),
		Kit.rounded_rect(Vector2(0.0, -2.0), Vector2(46.0, 96.0), 6.0),
	])
	var straps: Array[float] = [PACK_AT - 19.0, PACK_AT + 18.0]
	var top_holes: Array = [
		Kit.rounded_rect(Vector2(0.0, -40.0), Vector2(14.0, 10.0), 3.0),
		Kit.rounded_rect(Vector2(-8.5, 1.0), Vector2(9.0, 22.0), 3.0),
		Kit.rounded_rect(Vector2(8.5, 1.0), Vector2(9.0, 22.0), 3.0),
	]
	for z in straps:
		for side: float in [-1.0, 1.0]:
			top_holes.append(Kit.rounded_rect(Vector2(19.5 * side, z), Vector2(3.0, 18.0), 1.0))
	for at in standoffs:
		top_holes.append(Kit.circle(at, 1.6, 10))
	for at in plate_screws:
		top_holes.append(Kit.circle(at, 1.1, 8))
	k.extrude(top_shape, top_bottom, top_top, 0.35, top_holes)

	# Standoffs, anodised, with a button-head screw at each end.
	for at in standoffs:
		k.place(Vector3(at.x, 0.0, at.y))
		k.paint(ANODISED, 0.35, 0.85)
		k.lathe(PackedVector2Array([Vector2(0.0, plate_top), Vector2(2.6, plate_top), Vector2(2.6, top_bottom), Vector2(0.0, top_bottom)]), 6)
		k.paint(SCREW, 0.35, 0.9)
		_button(k, top_top, 1.0)
		_button(k, floor_y, -1.0)

	# Under the arms, a soft foot each; under the pads, the motors' screws.
	for motor in motors:
		var along := motor.normalized()
		var foot := along * 56.0
		k.place(Vector3(foot.x, 0.0, foot.y))
		k.paint(TPU, 0.85)
		k.lathe(PackedVector2Array([Vector2(0.0, floor_y - FEET), Vector2(4.0, floor_y - FEET), Vector2(5.5, floor_y - FEET + 1.2), Vector2(5.5, floor_y), Vector2(0.0, floor_y)]), 16, true, false)
		k.paint(SCREW, 0.35, 0.9)
		for s in 4:
			var at := motor + Vector2.from_angle(along.angle() + PI * (0.25 + 0.5 * s)) * 8.0 * sqrt(2.0)
			k.place(Vector3(at.x, 0.0, at.y))
			k.lathe(PackedVector2Array([Vector2(0.0, floor_y), Vector2(2.75, floor_y), Vector2(2.75, floor_y - 1.4), Vector2(0.0, floor_y - 1.4)]), 6)

	# The stack: the 4-in-1 ESC on grommets, the flight controller over it,
	# the video unit on top; the bolts through them all.
	var esc_y := plate_top + 3.5
	var esc_top := esc_y + 1.6
	var fc_y := esc_top + 7.0
	var fc_top := fc_y + 1.6
	var vtx_y := fc_top + 2.2
	var vtx_top := top_bottom - 1.0
	k.place(Vector3(0.0, esc_y + 0.8, 0.0))
	k.paint(BOARD, 0.5)
	k.box(Vector3(BOARD_SIZE, 1.6, BOARD_SIZE), 3.0)
	# Six FETs and a driver to a motor, in its corner.
	for corner: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
		for f in 6:
			@warning_ignore("integer_division")
			var at := corner * Vector2(5.5 + 5.6 * (f % 3), 4.0 + 5.4 * (f / 3))
			if at.length() > 19.0:
				continue
			k.place(Vector3(at.x, esc_top + 0.5, at.y))
			k.paint(FET, 0.45)
			k.box(Vector3(4.6, 1.0, 4.2), 0.3)
		k.place(Vector3(corner.x * 12.0, esc_top + 0.4, corner.y * 2.0))
		k.paint(CHIP, 0.4)
		k.box(Vector3(3.0, 0.8, 3.0), 0.2)
		# The motor's three pads, soldered.
		k.paint(SOLDER, 0.3, 0.9)
		for p in 3:
			var pad := corner * Vector2(16.0, 16.0) + Vector2(-corner.x * 2.6 * (p - 1), corner.y * 2.6 * (p - 1)) * 0.7
			k.place(Vector3(pad.x, esc_top, pad.y))
			k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(1.2, 0.0), Vector2(0.8, 0.7), Vector2(0.0, 0.9)]), 8, true, false)
	k.place(Vector3(0.0, esc_top + 0.6, 0.0))
	k.paint(CHIP, 0.4)
	k.box(Vector3(5.0, 1.0, 5.0), 0.3)
	# The battery's pads at the back.
	k.paint(SOLDER, 0.3, 0.9)
	for side: float in [-1.0, 1.0]:
		k.place(Vector3(4.5 * side, esc_top + 0.6, 15.5))
		k.box(Vector3(5.5, 1.2, 4.0), 1.0)
	# Grommets between the plate and the ESC, the ESC and the FC.
	for at in stack_at:
		k.place(Vector3(at.x, 0.0, at.y))
		k.paint(GROMMET, 0.8)
		k.lathe(PackedVector2Array([Vector2(0.0, plate_top), Vector2(2.8, plate_top), Vector2(2.2, plate_top + 1.0), Vector2(2.2, esc_y - 1.0), Vector2(2.8, esc_y), Vector2(0.0, esc_y)]), 10)
		k.lathe(PackedVector2Array([Vector2(0.0, esc_top), Vector2(2.8, esc_top), Vector2(2.2, esc_top + 1.0), Vector2(2.2, fc_y - 1.0), Vector2(2.8, fc_y), Vector2(0.0, fc_y)]), 10)
		k.paint(SCREW, 0.35, 0.9)
		_button(k, floor_y, -1.0)
		k.lathe(PackedVector2Array([Vector2(0.0, fc_top), Vector2(1.4, fc_top), Vector2(1.4, fc_top + 4.5), Vector2(0.0, fc_top + 4.5)]), 8)
		k.paint(NYLON, 0.6)
		k.lathe(PackedVector2Array([Vector2(0.0, fc_top), Vector2(3.2, fc_top), Vector2(3.2, fc_top + 2.4), Vector2(2.4, fc_top + 3.2), Vector2(0.0, fc_top + 3.2)]), 6)
	# The flight controller: its MCU, gyro, connectors, USB-C on the left.
	k.place(Vector3(0.0, fc_y + 0.8, 0.0))
	k.paint(BOARD, 0.5)
	k.box(Vector3(BOARD_SIZE, 1.6, BOARD_SIZE), 3.0)
	var fc_parts := [
		[CHIP, 0.4, 0.0, Vector3(0.0, 0.5, -3.0), Vector3(7.0, 1.0, 7.0)],
		[CHIP, 0.4, 0.0, Vector3(0.0, 0.45, 6.0), Vector3(3.0, 0.9, 3.0)],
		[CHIP, 0.4, 0.0, Vector3(-8.0, 0.4, 6.5), Vector3(4.0, 0.8, 4.0)],
		[CHIP, 0.4, 0.0, Vector3(8.0, 0.4, -9.0), Vector3(3.0, 0.8, 5.0)],
		[PLUG, 0.6, 0.0, Vector3(-10.5, 1.2, -10.0), Vector3(3.0, 2.4, 7.0)],
		[PLUG, 0.6, 0.0, Vector3(10.5, 1.2, 9.0), Vector3(3.0, 2.4, 8.0)],
		[PLUG, 0.6, 0.0, Vector3(-2.0, 1.2, 13.0), Vector3(9.0, 2.4, 3.0)],
		[SHELL, 0.3, 0.9, Vector3(-15.6, 1.6, 0.5), Vector3(7.2, 3.2, 9.0)],
	]
	for part in fc_parts:
		k.paint(part[0], part[1], part[2])
		k.place(Vector3(0.0, fc_top, 0.0) + (part[3] as Vector3))
		k.box(part[4], 0.4)
	k.paint(LED_BLUE, 0.4, 0.0, Kit.GLOW)
	k.place(Vector3(6.0, fc_top + 0.3, 2.0))
	k.box(Vector3(1.6, 0.6, 1.0))
	k.paint(LED_GREEN, 0.4, 0.0, Kit.GLOW)
	k.place(Vector3(6.0, fc_top + 0.3, 4.4))
	k.box(Vector3(1.6, 0.6, 1.0))
	# The video unit: a finned shell on four rubber posts over the FC's nuts.
	for at in stack_at:
		k.place(Vector3(at.x * 0.82, 0.0, at.y * 0.82))
		k.paint(WIRE, 0.85)
		k.lathe(PackedVector2Array([Vector2(0.0, fc_top), Vector2(2.0, fc_top), Vector2(2.0, vtx_y), Vector2(0.0, vtx_y)]), 8)
	k.place(Vector3(0.0, 0.5 * (vtx_y + vtx_top - 3.0), 1.0))
	k.paint(SHELL, 0.45, 0.8)
	k.box(Vector3(32.0, vtx_top - 3.0 - vtx_y, 32.0), 3.0, 0.6)
	for f in 7:
		k.place(Vector3(-12.0 + 4.0 * f, vtx_top - 1.5, 2.0))
		k.box(Vector3(1.6, 3.0, 26.0), 0.0, 0.3)
	k.paint(GOLD, 0.3, 0.9)
	for side: float in [-1.0, 1.0]:
		k.place(Vector3(8.0 * side, vtx_top - 2.0, 16.5), Vector3.BACK)
		k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(1.2, 0.0), Vector2(1.2, 1.6), Vector2(0.0, 1.6)]), 8)

	# The camera between its side plates, turned up by `lens_tilt` about its
	# pivot; the plates with the slot it slides in, its screws.
	var tilt := deg_to_rad(lens_tilt)
	var looks := Vector3(0.0, sin(tilt), -cos(tilt))
	var pivot := Vector3(0.0, 0.5 * (plate_top + top_bottom), PIVOT_Z)
	var aimed := Basis(Vector3.RIGHT, tilt)
	k.at = Transform3D(aimed, pivot)
	k.paint(CAMERA, 0.45, 0.3)
	k.box(Vector3(19.8, 19.8, CAMERA_DEEP), 2.2, 0.8)
	var face := pivot + looks * 0.5 * CAMERA_DEEP
	k.place(face, looks)
	k.paint(LENS_RING, 0.35, 0.6)
	k.lathe(PackedVector2Array([Vector2(0.0, -0.2), Vector2(LENS_RADIUS, -0.2), Vector2(LENS_RADIUS, 2.0), Vector2(LENS_RADIUS - 0.4, 2.4), Vector2(0.0, 2.4)]), 32)
	k.paint(CAMERA, 0.3, 0.5)
	var grip := PackedVector2Array([Vector2(0.0, 2.4)])
	for g in 9:
		grip.append(Vector2(LENS_RADIUS - 0.9 - (0.35 if g % 2 == 1 else 0.0), 2.4 + 0.5 * g))
	grip.append_array(PackedVector2Array([Vector2(LENS_RADIUS - 1.6, 6.6), Vector2(4.8, 6.6), Vector2(0.0, 6.6)]))
	k.lathe(grip, 32)
	k.paint(GLASS, 0.05, 0.7)
	k.lathe(PackedVector2Array([Vector2(0.0, 6.0), Vector2(4.8, 6.0), Vector2(4.4, 6.6), Vector2(3.2, 7.2), Vector2(1.6, 7.5), Vector2(0.0, 7.6)]), 24, true, false)
	var lens := face + looks * 7.6
	# The plates: from the bottom plate to the top, a slot round the pivot.
	var plate_outline := Kit.filleted(PackedVector2Array([
		Vector2(-63.0, plate_top), Vector2(-40.5, plate_top), Vector2(-40.5, top_bottom), Vector2(-60.0, top_bottom), Vector2(-63.0, top_bottom - 7.0),
	]), 2.5)
	var centre := Vector2(PIVOT_Z, pivot.y)
	var plate_holes: Array = [Kit.circle(centre, 1.1, 10), _arc_slot(centre, 7.5, 1.1)]
	# (Its own x across the plate is the world's z, its z the world's y.)
	var sideways := Basis(Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0))
	k.paint(ANODISED, 0.35, 0.85)
	for side: float in [-1.0, 1.0]:
		k.at = Transform3D(sideways, Vector3.ZERO)
		var inner := 10.1 * side
		k.extrude(plate_outline, minf(inner, inner + 2.0 * side), maxf(inner, inner + 2.0 * side), 0.3, plate_holes)
	# The pivot's screw and the one in the slot, which swings forward as
	# the camera tilts up.
	k.paint(SCREW, 0.35, 0.9)
	var low_screw := pivot + aimed * Vector3(0.0, -7.5, 0.0)
	for side: float in [-1.0, 1.0]:
		for at: Vector3 in [pivot, low_screw]:
			k.place(at + Vector3(12.1 * side, 0.0, 0.0), Vector3(side, 0.0, 0.0))
			k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(2.0, 0.0), Vector2(1.6, 1.1), Vector2(0.0, 1.3)]), 10, true, false)
		for z: float in [-58.0, -45.5]:
			k.place(Vector3(11.3 * side, 0.0, z))
			_button(k, top_top, 1.0, 1.9)
			_button(k, floor_y, -1.0, 1.9)
	# Its cable: a flat coax from its back down and back to the video unit.
	k.place()
	k.paint(RIBBON, 0.5, 0.3)
	var back := pivot - looks * 0.5 * CAMERA_DEEP
	k.sweep(Kit.smooth(PackedVector3Array([
		back + Vector3(0.0, -2.0, 0.0), back + Vector3(0.0, -4.0, 5.0), Vector3(0.0, fc_top + 3.0, -24.0), Vector3(0.0, vtx_y + 2.0, -16.5),
	]), 4), Kit.strip(8.0, 0.4), Vector3.RIGHT)

	# The motors' still parts: the base with its arms, the windings. Three
	# leads from each in a sleeve along its arm to the ESC's corner.
	for motor in motors:
		k.place(Vector3(motor.x, 0.0, motor.y))
		k.paint(MOTOR_BASE, 0.4, 0.85)
		k.lathe(PackedVector2Array([Vector2(0.0, plate_top), Vector2(12.6, plate_top), Vector2(12.6, plate_top + 1.4), Vector2(11.4, plate_top + 2.0), Vector2(8.0, plate_top + 2.6), Vector2(8.0, plate_top + BASE_HEIGHT), Vector2(0.0, plate_top + BASE_HEIGHT)]), 32)
		k.paint(MOTOR_WINDING, 0.45, 0.7)
		var windings := PackedVector2Array([Vector2(0.0, plate_top + BASE_HEIGHT - 1.0)])
		for s in 7:
			windings.append(Vector2(STATOR - (0.8 if s % 2 == 1 else 0.0), plate_top + BASE_HEIGHT + 0.6 + 1.6 * s))
		windings.append_array(PackedVector2Array([Vector2(STATOR - 2.0, seat - 1.4), Vector2(3.0, seat - 1.4), Vector2(0.0, seat - 1.4)]))
		k.lathe(windings, 24, true, false)
		k.place()
		var along := motor.normalized()
		var across := Vector2(-along.y, along.x)
		var corner := Vector2(signf(motor.x), signf(motor.y)) * 16.0
		var reach := motor.length()
		for w in 3:
			k.paint(MOTOR_WIRES[w], 0.55)
			var off := across * (w - 1) * 1.7
			var path := PackedVector3Array()
			for step: Array in [[reach - 11.0, plate_top + 1.0, 1.0], [reach - 22.0, plate_top + 1.1, 1.0], [40.0, plate_top + 1.1, 1.0], [30.0, plate_top + 1.6, 0.8], [-1.0, esc_top + 0.8, 0.35]]:
				var p: Vector2 = (corner + across * (w - 1) * 0.35 * 2.6 - along * 1.5) if step[0] < 0.0 else along * step[0] + off * step[2]
				path.append(Vector3(p.x, step[1], p.y))
			k.wire(Kit.smooth(path, 3), 0.8, 6)
		# The heat-shrink sleeve over the three on the arm.
		k.paint(SLEEVE, 0.7)
		var sleeve := PackedVector3Array()
		for r: float in [reach - 26.0, 44.0]:
			var p := along * r
			sleeve.append(Vector3(p.x, plate_top + 1.15, p.y))
		k.sweep(sleeve, Kit.rounded_rect(Vector2.ZERO, Vector2(6.6, 2.5), 1.1, 2), Vector3.UP)

	# The tail: a TPU block round the rear standoffs carrying the video
	# antenna and the tail light; the receiver and its T antenna in tubes;
	# the capacitor; the XT60 lead out of the back and up to the pack's.
	var tail_y := plate_top + 6.0
	k.place(Vector3(0.0, tail_y, 54.5))
	k.paint(TPU, 0.85)
	k.box(Vector3(36.0, 12.0, 9.0), 3.0, 1.0)
	k.place(Vector3(0.0, tail_y + 6.8, 57.0), Vector3(0.0, cos(deg_to_rad(30.0)), sin(deg_to_rad(30.0))))
	k.lathe(PackedVector2Array([Vector2(0.0, -2.0), Vector2(5.0, -2.0), Vector2(4.5, 4.0), Vector2(0.0, 4.0)]), 16)
	k.place(Vector3(0.0, tail_y, 59.2))
	k.paint(TAIL_LIGHT, 0.4, 0.0, Kit.GLOW)
	k.box(Vector3(14.0, 4.0, 0.9), 0.4)
	# The video antenna: a gold base, a length of coax, the radome.
	var leans := Vector3(0.0, cos(deg_to_rad(30.0)), sin(deg_to_rad(30.0)))
	var base := Vector3(0.0, tail_y + 6.8, 57.0) + leans * 4.0
	k.place(base, leans)
	k.paint(GOLD, 0.3, 0.9)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(3.0, 0.0), Vector2(3.0, 3.0), Vector2(2.2, 3.0), Vector2(2.2, 6.0), Vector2(0.0, 6.0)]), 6)
	k.paint(ANTENNA, 0.6)
	k.lathe(PackedVector2Array([Vector2(0.0, 6.0), Vector2(2.6, 6.0), Vector2(2.0, 9.0), Vector2(1.1, 10.0), Vector2(1.1, 36.0), Vector2(0.0, 36.0)]), 10)
	k.paint(RADOME, 0.5)
	k.lathe(PackedVector2Array([Vector2(0.0, 35.0), Vector2(4.2, 35.0), Vector2(4.2, 47.0), Vector2(3.4, 48.6), Vector2(0.0, 49.2)]), 16, true, false)
	# The receiver on the plate behind the stack, its antenna's two halves
	# out to the sides and back in their tubes.
	k.place(Vector3(0.0, plate_top + 1.6, 26.5))
	k.paint(RECEIVER, 0.35, 0.1)
	k.box(Vector3(11.0, 3.2, 17.0), 1.4, 0.6)
	k.place()
	for side: float in [-1.0, 1.0]:
		k.paint(ANTENNA, 0.6)
		k.wire(Kit.smooth(PackedVector3Array([
			Vector3(2.0 * side, plate_top + 2.5, 34.0), Vector3(4.0 * side, plate_top + 3.0, 44.0), Vector3(14.0 * side, tail_y - 4.0, 52.0),
		]), 3), 0.55, 6)
		var tube_from := Vector3(16.5 * side, tail_y - 4.0, 56.0)
		var out := Vector3(0.60 * side, -0.06, 0.80).normalized()
		k.paint(ANTENNA, 0.55)
		k.wire(PackedVector3Array([tube_from, tube_from + out * 42.0]), 1.7, 8)
		k.paint(BALANCE, 0.5)
		k.wire(PackedVector3Array([tube_from + out * 41.5, tube_from + out * 44.0]), 1.75, 8)
		# The zip tie holding it to the standoff.
		k.paint(ANTENNA, 0.6)
		k.place(Vector3(14.0 * side, tail_y - 4.0, 54.0))
		k.lathe(PackedVector2Array([Vector2(2.6, -1.3), Vector2(3.6, -1.3), Vector2(3.6, 1.3), Vector2(2.6, 1.3)]), 12)
		k.place()
	# The capacitor across the plate behind the receiver.
	k.place(Vector3(-11.0, plate_top + 5.2, 40.5), Vector3.RIGHT)
	k.paint(CAPACITOR, 0.35, 0.4)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(5.0, 0.0), Vector2(5.0, 19.0), Vector2(4.4, 20.0), Vector2(0.0, 20.0)]), 16)
	k.paint(CAPACITOR_STRIPE, 0.4)
	k.place(Vector3(-11.0, plate_top + 5.2, 40.5), Vector3.RIGHT)
	k.lathe(PackedVector2Array([Vector2(5.05, 2.0), Vector2(5.1, 2.0), Vector2(5.1, 18.0), Vector2(5.05, 18.0)]), 16)
	# The pack's XT60 lying on the top plate's tail, the board's lead from
	# the ESC's pads out of the back and round up into it.
	var plug_y := top_top + 4.2
	var pack_bottom := top_top + 1.0
	var pack_back := PACK_AT + 0.5 * PACK.z
	k.paint(XT60, 0.5)
	k.place(Vector3(0.0, plug_y, pack_back + 11.0))
	k.box(Vector3(15.8, 8.2, 12.0), 1.4, 0.4)
	k.place(Vector3(0.0, plug_y, pack_back + 22.0))
	k.box(Vector3(16.0, 8.4, 10.0), 1.4, 0.4)
	k.place()
	for side: float in [-1.0, 1.0]:
		k.paint(WIRE_PLUS if side < 0.0 else WIRE, 0.5)
		var x := 3.8 * side
		k.wire(Kit.smooth(PackedVector3Array([
			Vector3(4.5 * side, esc_top + 1.4, 15.0), Vector3(x, esc_top + 2.4, 24.0), Vector3(x, plate_top + 9.0, 44.0), Vector3(x, plate_top + 11.0, 62.0),
			Vector3(x, top_top + 1.0, 70.0), Vector3(x, plug_y, 70.0), Vector3(x, plug_y, pack_back + 27.0),
		]), 3), 1.7, 8)
		k.wire(Kit.smooth(PackedVector3Array([
			Vector3(x, plug_y, pack_back + 5.0), Vector3(x, plug_y + 3.0, pack_back + 1.0), Vector3(x, pack_bottom + 24.0, pack_back + 2.5), Vector3(x, pack_bottom + 26.0, pack_back - 1.0),
		]), 3), 1.7, 8)
	k.paint(CAPACITOR, 0.35, 0.4)
	k.wire(PackedVector3Array([Vector3(-1.0, plate_top + 5.2, 40.5), Vector3(-3.8, plate_top + 9.0, 44.0)]), 0.5, 5)

	# The pack on its grip pad, lying fore and aft, its end caps and wrap;
	# the balance lead on its top under the rear strap; two straps through
	# the plate with their buckles.
	k.place(Vector3(0.0, top_top + 0.5, PACK_AT))
	k.paint(BATTERY_PAD, 0.95)
	k.box(Vector3(30.0, 1.0, 66.0), 2.0)
	var pack_y := pack_bottom + 0.5 * PACK.y
	var lengthwise := Basis(Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, -1, 0))
	k.at = Transform3D(lengthwise, Vector3(0.0, pack_y, PACK_AT))
	k.paint(BATTERY, 0.45, 0.2)
	k.box(Vector3(PACK.x, PACK.z, PACK.y), 3.5, 1.2)
	k.paint(BATTERY_LABEL, 0.5)
	k.box(Vector3(PACK.x + 0.3, PACK.z - 10.0, PACK.y + 0.3), 3.6)
	k.paint(BATTERY, 0.5)
	k.box(Vector3(PACK.x + 0.4, 6.0, PACK.y + 0.4), 3.7)
	k.place()
	k.paint(WIRE, 0.6)
	var lead_from := Vector3(10.0, pack_y + 12.0, pack_back)
	var balance := PackedVector3Array([lead_from, lead_from + Vector3(0.0, 4.0, 3.0), Vector3(9.0, pack_y + 0.5 * PACK.y + 1.2, pack_back - 4.0), Vector3(9.0, pack_y + 0.5 * PACK.y + 1.2, PACK_AT + 2.0)])
	k.sweep(Kit.smooth(balance, 3), Kit.rounded_rect(Vector2.ZERO, Vector2(7.0, 1.1), 0.5, 2), Vector3.UP)
	k.place(Vector3(9.0, pack_y + 0.5 * PACK.y + 1.8, PACK_AT - 4.0))
	k.paint(BALANCE, 0.5)
	k.box(Vector3(17.0, 3.6, 6.0), 0.6)
	for z in straps:
		k.place()
		k.paint(STRAP, 0.9)
		var loop := PackedVector3Array()
		var low := top_bottom - 0.6
		var high := pack_y + 0.5 * PACK.y + (2.6 if z > PACK_AT else 0.6)
		for p in Kit.rounded_rect(Vector2(0.0, 0.5 * (low + high)), Vector2(39.0, high - low), 2.0):
			loop.append(Vector3(p.x, p.y, z))
		k.sweep(loop, Kit.strip(1.2, 16.0), Vector3.BACK, true)
		k.paint(STRAP_GRIP, 0.9)
		for g: float in [-4.5, 4.5]:
			k.place(Vector3(0.0, high + 0.6, z + g))
			k.box(Vector3(26.0, 0.4, 1.6), 0.0)
		k.paint(BUCKLE, 0.35, 0.85)
		k.place(Vector3(-9.0, high + 0.9, z))
		k.box(Vector3(5.0, 1.2, 18.0), 1.0, 0.3)

	# What turns: the bell, open at the top between six spokes (the windings
	# show through) with a bright machined rim, and the shaft, the washer and
	# the flanged nylock nut, about the prop's middle.
	var bell := Kit.new()
	var top := -0.5 * PROP_HUB
	var low := bell_bottom - hub
	bell.paint(MOTOR_BELL, 0.32, 0.85)
	bell.lathe(PackedVector2Array([
		Vector2(BELL_RADIUS - 1.2, low), Vector2(BELL_RADIUS - 0.3, low), Vector2(BELL_RADIUS, low + 0.4),
		Vector2(BELL_RADIUS, top - 2.2), Vector2(BELL_RADIUS - 1.2, top - 2.2),
	]), 40)
	bell.paint(MOTOR_EDGE, 0.25, 0.95)
	bell.lathe(PackedVector2Array([
		Vector2(BELL_RADIUS - 1.2, top - 2.2), Vector2(BELL_RADIUS, top - 2.2), Vector2(BELL_RADIUS - 1.0, top - 1.2), Vector2(BELL_RADIUS - 1.2, top - 1.2),
	]), 40)
	bell.paint(MOTOR_BELL, 0.32, 0.85)
	var openings: Array = []
	for s in 6:
		var opening := PackedVector2Array()
		for step in 6:
			opening.append(Vector2.from_angle(TAU * s / 6.0 + deg_to_rad(-22.0 + 8.8 * step)) * 10.6)
		for step in 4:
			opening.append(Vector2.from_angle(TAU * s / 6.0 + deg_to_rad(15.0 - 10.0 * step)) * 5.6)
		openings.append(opening)
	openings.append(Kit.circle(Vector2.ZERO, 2.6, 12))
	bell.extrude(Kit.circle(Vector2.ZERO, BELL_RADIUS - 1.0, 40), top - 1.6, top, 0.3, openings)
	# The prop adapter's boss round the shaft.
	bell.lathe(PackedVector2Array([Vector2(2.5, top - 1.6), Vector2(4.6, top - 1.6), Vector2(4.6, top), Vector2(2.5, top)]), 16)
	bell.paint(SCREW, 0.3, 0.9)
	bell.lathe(PackedVector2Array([Vector2(0.0, top - 2.0), Vector2(2.5, top - 2.0), Vector2(2.5, -top + 6.4), Vector2(2.1, -top + 6.8), Vector2(0.0, -top + 6.8)]), 10)
	bell.lathe(PackedVector2Array([Vector2(2.5, -top), Vector2(5.4, -top), Vector2(5.4, -top + 0.6), Vector2(2.5, -top + 0.6)]), 16)
	bell.paint(ANODISED, 0.35, 0.85)
	bell.lathe(PackedVector2Array([Vector2(2.5, -top + 0.6), Vector2(6.2, -top + 0.6), Vector2(6.2, -top + 1.6), Vector2(4.62, -top + 2.0), Vector2(4.62, -top + 5.2), Vector2(4.0, -top + 5.6), Vector2(2.5, -top + 5.6)]), 6)
	bell.paint(WIRE, 0.6)
	bell.lathe(PackedVector2Array([Vector2(2.5, -top + 5.6), Vector2(3.9, -top + 5.6), Vector2(3.6, -top + 6.0), Vector2(2.5, -top + 6.0)]), 12)

	# The props: three blades, widest at a third of the way out, tapering to
	# a rounded tip swept a little back, pitched for 4.66" a turn where that
	# is not too steep to mould.
	var props: Array[ArrayMesh] = []
	var prop_triangles := 0
	var prop_vertices := 0
	var chords := [[6.5, 10.0], [10.0, 13.5], [16.0, 16.0], [24.0, 16.8], [32.0, 16.2], [40.0, 15.0], [48.0, 13.2],
		[radius - 9.5, 11.4], [radius - 5.5, 9.6], [radius - 2.5, 7.6], [radius - 0.7, 4.8], [radius, 1.6]]
	var pitches := [[6.5, 36.0], [12.0, 36.0], [20.0, 33.0]]
	for r: float in [30.0, 40.0, 50.0, radius]:
		pitches.append([r, rad_to_deg(atan(PITCH / (TAU * r)))])
	var sweeps := [[6.5, 0.0], [25.0, -0.8], [45.0, 0.6], [radius, 2.6]]
	for lead: float in [1.0, -1.0]:
		var prop := Kit.new()
		prop.lathe(PackedVector2Array([Vector2(2.5, top), Vector2(6.5, top), Vector2(6.5, -top - 0.6), Vector2(5.9, -top), Vector2(2.5, -top), Vector2(2.5, top)]), 20, false)
		for b in 3:
			prop.at = Transform3D(Basis(Vector3.UP, TAU * b / 3.0), Vector3.ZERO)
			prop.blade(6.0, radius, chords, pitches, sweeps, lead)
		props.append(prop.mesh())
		prop_triangles = prop.triangles()
		prop_vertices = prop._v.size()

	return {
		"body": k.mesh(true),
		"bell": bell.mesh(),
		# Clockwise seen from above first, as the layout's +1.
		"props": props,
		"front": PROP_FRONT,
		"rear": PROP_REAR,
		"camera_at": lens * 0.001,
		"camera_tilt": lens_tilt,
		"triangles": k.triangles() + 4 * bell.triangles() + 4 * prop_triangles,
		# (Not used by `_assemble`: for the preview and the report.)
		"counts": {"body": [k.triangles(), k._v.size()], "bell": [bell.triangles(), bell._v.size()], "prop": [prop_triangles, prop_vertices]},
		## How high the centre of mass stands above the model's own feet, m.
		"stands": -(floor_y - FEET) * 0.001,
	}


## A button-head screw under (`way` -1) or on (+1) a plate's face at `y`.
static func _button(k: Kit, y: float, way: float, head := 2.8) -> void:
	k.lathe(PackedVector2Array([Vector2(0.0, y), Vector2(head, y), Vector2(head * 0.85, y + 0.9 * way), Vector2(head * 0.4, y + 1.4 * way), Vector2(0.0, y + 1.5 * way)]), 10, true, false)


## The slot in a camera side plate the camera's lower screw runs in: an arc
## of `radius` round `centre` (z, y), `half` wide, across the tilts from 0
## to 50 degrees: straight under the pivot at none, swung forward (-z) as
## the camera tilts up.
static func _arc_slot(centre: Vector2, radius: float, half: float) -> PackedVector2Array:
	var loop := PackedVector2Array()
	for s in 9:
		var a := deg_to_rad(-85.0 - 60.0 * s / 8.0)
		loop.append(centre + Vector2(cos(a), sin(a)) * (radius + half))
	for s in 9:
		var a := deg_to_rad(-145.0 + 60.0 * s / 8.0)
		loop.append(centre + Vector2(cos(a), sin(a)) * (radius - half))
	return loop
