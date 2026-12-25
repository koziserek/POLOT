extends RefCounted
## The tiny whoop as it is drawn: a 65 mm brushless whoop of the common
## kind (Happymodel's Mobula6 and Meteor65, BetaFPV's Meteor65 and their
## like), not one maker's in particular. A one-piece moulded frame of four
## closed ducts on a raised middle, 0802 motors of 19 000 KV each on a cup
## held by four struts at the bottom of its duct, 31 mm three-bladed props
## (Gemfan's 1210 is the pattern: 1.2" across, an inch of pitch), a 26 mm
## all-in-one board (flight controller, four ESCs, receiver, 25 mW video
## transmitter) on rubber grommets, a white moulded canopy with a hood over
## a nano camera held by its side screws, a 1S 300 mAh pack pushed into the
## slot underneath with its BT2.0 plug at the tail, and the video
## transmitter's whip out of the canopy's back. Made here from measures
## (millimetres) with craft_kit.gd; drone_model.gd puts it together.
##
## The rotors' places, the prop's radius and its three blades and their
## turning directions come from the sim (crates/core/src/airframe.rs,
## `whoop()`). The rest is from memory of the class, not from one drawing:
## ducts 0.9 mm walls, 13.4 mm deep with a rolled lip at the top; motor
## 10 mm across, 7.5 mm tall; board 26 x 26 x 1 mm; nano camera 14 x 14 mm
## with an M8 lens; pack 42 x 11.5 x 6.4 mm; the BT2.0 halves 7.8 / 8.2 mm
## wide; the whip 26 mm.
##
## Unlike the Air75 (open ribbed ducts of light blue, a clear strut
## canopy, a pack in two bands), this one is red, its ducts are closed
## walls, its middle stands on posts above a tray the pack slides into,
## and its canopy is a solid white shell.
##
## Size (as built for the sim's layout, printed by
## tools/preview_craft_whoop.gd): the body 27,500 triangles on 22,000
## vertices (with LODs), each bell 916 triangles, each prop 608; 32,300
## all told. Draw calls: 1 body + 4 bells + 4 props (+ the 4 blur discs
## drone_model.gd adds) = 13, as on the Air75 less its clear canopy.
##
## Colours: frame red, canopy white with a black hood lining and camera,
## board navy, motors dark titanium, pack dark grey with a yellow label,
## props orange in front and black behind. Lights: a red one at the tail
## and two blue on the board's sides (glow at night).
##
## What moves: each prop with its bell, turned by drone_model.gd's `update`
## as on the other drawn craft. Nothing else.
##
## The integrator's lines, in drone_model.gd:
##   const Whoop := preload("res://craft_whoop.gd")
##   func setup_whoop(layout: PackedVector4Array, prop_radius: float) -> void:
##       _assemble(Whoop.build(layout, prop_radius), layout, prop_radius)
## (replacing the old body of `setup_whoop`; main.gd already calls it).
##
## Where it stands: the drawn whoop stands on its ducts and its pack, 8.8
## mm below the centre of mass (`FEET`), and so does the sim's: `whoop()` in
## crates/core/src/airframe.rs puts the undersides of its contact balls
## there (the same number, to be changed with this one).

const Kit := preload("res://craft_kit.gd")

# Colours (sRGB): change them here.
const FRAME := Color(0.78, 0.07, 0.08)
const CANOPY := Color(0.93, 0.93, 0.91)
const HOOD := Color(0.05, 0.05, 0.055)
const BOARD := Color(0.03, 0.05, 0.14)
const CHIP := Color(0.07, 0.07, 0.075)
const MOSFET := Color(0.11, 0.11, 0.12)
const PAD := Color(0.85, 0.68, 0.30)
const PLUG := Color(0.92, 0.91, 0.86)
const SCREW := Color(0.55, 0.56, 0.58)
const GROMMET := Color(0.04, 0.04, 0.045)
const MOTOR_BASE := Color(0.16, 0.16, 0.18)
const MOTOR_BELL := Color(0.16, 0.16, 0.18)
const MOTOR_WINDING := Color(0.72, 0.38, 0.16)
const MOTOR_WIRES := [Color(0.05, 0.05, 0.05), Color(0.85, 0.85, 0.82), Color(0.05, 0.05, 0.05)]
const LEAD_PLUS := Color(0.75, 0.06, 0.05)
const LEAD_MINUS := Color(0.04, 0.04, 0.04)
const BATTERY := Color(0.14, 0.14, 0.15)
const BATTERY_LABEL := Color(0.95, 0.75, 0.10)
const CAMERA := Color(0.03, 0.03, 0.035)
const LENS_RING := Color(0.20, 0.20, 0.22)
const GLASS := Color(0.03, 0.04, 0.08)
const ANTENNA := Color(0.04, 0.04, 0.045)
const ANTENNA_TIP := Color(0.80, 0.55, 0.25)
const TAIL_LIGHT := Color(1.0, 0.06, 0.03)
const SIDE_LIGHT := Color(0.10, 0.35, 1.0)
## The props: the front pair tells the nose from the tail.
const PROP_FRONT := Color(1.0, 0.45, 0.06)
const PROP_REAR := Color(0.10, 0.10, 0.11)
const PROP_ALPHA := 0.92

# Measures, mm, about the prop's middle (its hub) unless said otherwise.
## Between the blade tips and the duct, and the duct's wall.
const TIP_GAP := 0.7
const WALL := 0.9
const DUCT_TOP := 3.6
## The ducts' and the pack's undersides: the ground it stands on.
const FLOOR := -9.8
## The raised middle the board stands on.
const WEB_LOW := -3.3
const WEB_HIGH := -2.1
const BOARD_SIZE := 26.0
## The board's holes from its middle, along its diagonals.
const BOARD_HOLES := 15.0
const BOARD_LOW := -0.3
const BOARD_THICK := 1.0
const PACK := Vector3(11.5, 6.4, 42.0)
const BELL_RADIUS := 5.0
## How far the camera looks up, degrees, and where its middle is.
const LENS_TILT := 20.0
const CAMERA_AT := Vector3(0.0, 9.6, -10.6)
## How far below the centre of mass it stands, m, as drawn: where the
## prop's middle is (1 mm up in `whoop()`) plus FLOOR.
const FEET := 0.0088


## The meshes of it: `layout` is `Drone.get_rotor_layout()` and
## `prop_radius` in metres as the sim gives them.
static func build(layout: PackedVector4Array, prop_radius: float) -> Dictionary:
	var k := Kit.new()
	var radius := prop_radius * 1000.0
	var hub := layout[0].y * 1000.0
	var bore := radius + TIP_GAP
	var outer := bore + WALL
	var motors: Array[Vector2] = []
	for rotor in layout:
		motors.append(Vector2(rotor.x, rotor.z) * 1000.0)
	var up := Vector3(0.0, hub, 0.0)

	# The ducts: a closed wall with a rolled lip at the inlet, a cup for the
	# motor at the bottom on four struts, the motor's still parts in it.
	var wall := PackedVector2Array([
		Vector2(bore, FLOOR + 0.4), Vector2(bore + 0.3, FLOOR), Vector2(outer, FLOOR), Vector2(outer, 1.4),
		Vector2(outer + 0.55, 2.6), Vector2(outer + 0.55, 3.2), Vector2(outer + 0.15, DUCT_TOP), Vector2(bore + 0.6, DUCT_TOP),
		Vector2(bore + 0.25, 3.0), Vector2(bore, 1.9),
	])
	for motor in motors:
		var at := Vector3(motor.x, hub, motor.y)
		var inward := (-motor).angle()
		k.place(at)
		k.paint(FRAME, 0.55)
		k.lathe(wall, 64, true, false)
		k.lathe(PackedVector2Array([Vector2(3.0, FLOOR + 0.3), Vector2(5.7, FLOOR + 0.3), Vector2(5.9, -9.0), Vector2(5.7, -8.4), Vector2(3.0, -8.4)]), 28)
		for s in 4:
			var turn := inward + 0.25 * PI + 0.5 * PI * s
			var length := bore + 0.3 - 5.4
			k.at = Transform3D(Basis(Vector3.UP, -turn), at + Vector3(cos(turn), 0.0, sin(turn)) * (5.4 + 0.5 * length) + Vector3(0.0, FLOOR + 1.1, 0.0))
			k.box(Vector3(length, 2.2, 0.9), 0.0, 0.25)
		# The motor's screws under the cup.
		k.paint(SCREW, 0.35, 0.9)
		for s in 3:
			var turn := inward + TAU * (s + 0.5) / 3.0
			k.place(at + Vector3(cos(turn), 0.0, sin(turn)) * 3.3)
			k.lathe(PackedVector2Array([Vector2(0.0, FLOOR + 0.05), Vector2(0.8, FLOOR + 0.05), Vector2(0.8, FLOOR + 0.3), Vector2(0.0, FLOOR + 0.3)]), 8)
		k.place(at)
		k.paint(MOTOR_BASE, 0.4, 0.8)
		k.lathe(PackedVector2Array([Vector2(0.0, -8.4), Vector2(5.0, -8.4), Vector2(5.0, -7.7), Vector2(4.3, -7.3), Vector2(0.0, -7.3)]), 24)
		k.paint(MOTOR_WINDING, 0.45, 0.7)
		k.lathe(PackedVector2Array([Vector2(0.0, -7.3), Vector2(4.1, -7.3), Vector2(4.1, -1.7), Vector2(0.0, -1.7)]), 9)
		# Its three leads: in along the floor of the duct, out through the
		# wall, up the outside, through the slot in the middle and over the
		# board's edge to its plug.
		var to_middle := Vector3(-motor.x, 0.0, -motor.y).normalized()
		var aside := Vector3(-to_middle.z, 0.0, to_middle.x)
		var reach := motor.length()
		k.place()
		for w in 3:
			k.paint(MOTOR_WIRES[w], 0.55)
			var off := aside * 0.5 * (w - 1)
			var path := PackedVector3Array()
			for p: Vector2 in [Vector2(4.4, -7.9), Vector2(6.6, -9.0), Vector2(bore - 0.5, -9.1), Vector2(outer + 0.5, -8.6),
					Vector2(reach - 13.6, -6.0), Vector2(reach - 12.6, WEB_LOW - 0.5), Vector2(reach - 12.5, WEB_HIGH + 0.5),
					Vector2(reach - 13.5, BOARD_LOW + 0.2), Vector2(reach - 13.4, BOARD_LOW + BOARD_THICK + 0.6), Vector2(reach - 11.6, BOARD_LOW + BOARD_THICK + 0.7)]:
				path.append(at + to_middle * p.x + Vector3.UP * p.y + off)
			k.wire(Kit.smooth(path, 3), 0.22, 5)

	# The frame between the ducts: a plate joining them all, with the
	# middle the board stands on. The bores, a hole in the middle, slots for
	# the motors' leads and to save weight.
	var span := absf(motors[0].x)
	var web := Kit.filleted(Kit.joined([
		Kit.circle(Vector2.ZERO, 19.0, 48),
		Kit.rounded_rect(Vector2(span - 1.0, 0.0), Vector2(8.0, 22.0), 1.5),
		Kit.rounded_rect(Vector2(1.0 - span, 0.0), Vector2(8.0, 22.0), 1.5),
		Kit.rounded_rect(Vector2(0.0, span - 1.0), Vector2(22.0, 8.0), 1.5),
		Kit.rounded_rect(Vector2(0.0, 1.0 - span), Vector2(22.0, 8.0), 1.5),
	]), 3.0)
	for motor in motors:
		web = Kit.without(web, Kit.circle(motor, bore + 0.4, 64))
	var holes: Array = [Kit.rounded_rect(Vector2.ZERO, Vector2(8.5, 8.5), 2.2)]
	for motor in motors:
		var way := motor.normalized()
		holes.append(Kit.slot(way * 11.4, way * 13.6, 1.1))
	for axis: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
		holes.append(Kit.slot(axis * 7.6, axis * 10.8, 1.5))
	k.paint(FRAME, 0.55)
	k.place(up)
	k.extrude(web, WEB_LOW, WEB_HIGH, 0.3, holes)

	# The tray the pack slides into: a side wall each way, slotted, and a
	# stop at the front.
	var upright := Basis(Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0))
	var pack_y := FLOOR + 0.5 * PACK.y
	for x: float in [-1.0, 1.0]:
		k.at = Transform3D(upright, up)
		var x0 := x * (0.5 * PACK.x + 0.15)
		var x1 := x * (0.5 * PACK.x + 1.05)
		var tray_low := FLOOR + 1.6
		k.extrude(Kit.rounded_rect(Vector2(0.0, 0.5 * (tray_low + WEB_LOW + 0.2)), Vector2(22.0, WEB_LOW + 0.2 - tray_low), 1.2),
			minf(x0, x1), maxf(x0, x1), 0.2, [Kit.slot(Vector2(-6.0, 0.5 * (tray_low + WEB_LOW)), Vector2(6.0, 0.5 * (tray_low + WEB_LOW)), 1.2)])
	k.place(up + Vector3(0.0, 0.5 * (FLOOR + 3.0 + WEB_LOW + 0.2), -0.5 * PACK.z - 0.6))
	k.box(Vector3(6.0, WEB_LOW + 0.2 - FLOOR - 3.0, 1.0), 0.4, 0.2)

	# The pack, lengthwise in its tray, its plug at the back mated with the
	# board's lead, which loops up over the rear wall and forward to its
	# pads.
	var lengthwise := Basis(Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, -1, 0))
	k.at = Transform3D(lengthwise, up + Vector3(0.0, pack_y, 0.0))
	k.paint(BATTERY, 0.45, 0.15)
	k.box(Vector3(PACK.x, PACK.z, PACK.y - 0.2), 1.4, 0.5)
	k.paint(BATTERY_LABEL, 0.5)
	k.box(Vector3(PACK.x + 0.2, 26.0, PACK.y), 1.5)
	var back := 0.5 * PACK.z
	var plug_y := FLOOR + 3.3
	k.place(up)
	for x: float in [-1.0, 1.0]:
		k.paint(LEAD_PLUS if x < 0.0 else LEAD_MINUS, 0.5)
		k.wire(PackedVector3Array([Vector3(1.6 * x, plug_y, back - 0.5), Vector3(1.6 * x, plug_y, back + 1.5)]), 0.45, 6)
	k.paint(PLUG, 0.5)
	k.place(up + Vector3(0.0, plug_y, back + 1.2 + 2.75))
	k.box(Vector3(7.8, 4.0, 5.5), 0.6, 0.25)
	k.place(up + Vector3(0.0, plug_y, back + 1.2 + 5.5 + 3.5))
	k.box(Vector3(8.2, 4.4, 7.0), 0.7, 0.3)
	k.place(up + Vector3(0.0, plug_y + 2.3, back + 1.2 + 5.5 + 2.0))
	k.box(Vector3(3.0, 0.6, 2.4), 0.3)
	var socket := back + 1.2 + 5.5 + 7.0
	var pad := Vector2(3.6, 13.6)
	var board_top := BOARD_LOW + BOARD_THICK
	k.place(up)
	for x: float in [-1.0, 1.0]:
		k.paint(LEAD_PLUS if x < 0.0 else LEAD_MINUS, 0.5)
		k.wire(Kit.smooth(PackedVector3Array([
			Vector3(1.4 * x, plug_y, socket - 0.2), Vector3(1.4 * x, plug_y + 0.4, socket + 1.8), Vector3(1.4 * x, plug_y + 3.6, socket + 2.8),
			Vector3(1.4 * x, 0.6, socket - 1.0), Vector3(1.4 * x, 2.5, 24.0), Vector3(1.8 * x, 2.3, 20.0), Vector3(3.2 * x, 1.4, 15.4),
			Vector3(pad.x * x, board_top + 0.25, pad.y),
		]), 3), 0.5, 6)

	# The board, turned an eighth so that its corners point fore, aft and to
	# the sides, between the ducts. Its chips, the eight MOSFETs of the four
	# ESCs, a plug at each edge for its motor, the pads of the pack's lead.
	var turned := Basis(Vector3.UP, 0.25 * PI)
	k.at = Transform3D(turned, up + Vector3(0.0, BOARD_LOW + 0.5 * BOARD_THICK, 0.0))
	k.paint(BOARD, 0.5)
	k.box(Vector3(BOARD_SIZE, BOARD_THICK, BOARD_SIZE), 3.0)
	var parts := [
		[CHIP, Vector3(0.0, 0.4, 0.0), Vector3(5.0, 0.8, 5.0)],
		[CHIP, Vector3(-3.8, 0.35, -5.0), Vector3(3.0, 0.7, 3.0)],
		[CHIP, Vector3(4.2, 0.35, 4.6), Vector3(3.2, 0.7, 3.2)],
		[CHIP, Vector3(5.0, 0.3, -4.0), Vector3(2.0, 0.6, 2.0)],
	]
	for edge: Vector3 in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]:
		var along := Vector3(edge.z, 0.0, edge.x)
		parts.append([PLUG, edge * 11.0 + Vector3(0.0, 0.7, 0.0), (Vector3(2.6, 1.4, 4.4) if edge.x != 0.0 else Vector3(4.4, 1.4, 2.6))])
		for m: float in [-1.0, 1.0]:
			parts.append([MOSFET, edge * 7.6 + along * 3.0 * m + Vector3(0.0, 0.35, 0.0), Vector3(2.0, 0.7, 2.0)])
	for part in parts:
		k.paint(part[0], 0.5)
		k.at = Transform3D(turned, up + Vector3(0.0, board_top, 0.0) + turned * (part[1] as Vector3))
		k.box(part[2], 0.25)
	k.paint(PAD, 0.3, 0.9)
	for x: float in [-1.0, 1.0]:
		k.place(up + Vector3(pad.x * x, board_top + 0.05, pad.y))
		k.box(Vector3(2.0, 0.1, 2.4), 0.4)
	# The posts it stands on, the rubber grommets, the screws.
	var feet: Array[Vector3] = [Vector3(-BOARD_HOLES, 0.0, 0.0), Vector3(BOARD_HOLES, 0.0, 0.0), Vector3(0.0, 0.0, BOARD_HOLES), Vector3(0.0, 0.0, -BOARD_HOLES)]
	var lug_low := board_top + 0.4
	var lug_high := lug_low + 0.8
	for foot in feet:
		k.place(up + foot)
		k.paint(FRAME, 0.55)
		k.lathe(PackedVector2Array([Vector2(0.0, WEB_HIGH - 0.1), Vector2(1.8, WEB_HIGH - 0.1), Vector2(1.8, -1.6), Vector2(1.5, -1.3), Vector2(0.0, -1.3)]), 14)
		k.paint(GROMMET, 0.85)
		k.lathe(PackedVector2Array([Vector2(0.0, -1.3), Vector2(1.7, -1.3), Vector2(1.7, -0.9), Vector2(1.2, -0.7), Vector2(1.2, BOARD_LOW + 0.1), Vector2(0.0, BOARD_LOW + 0.1)]), 12, true, false)
		k.lathe(PackedVector2Array([Vector2(0.0, board_top), Vector2(1.6, board_top), Vector2(1.6, lug_low), Vector2(0.0, lug_low)]), 12)
		k.paint(SCREW, 0.35, 0.9)
		k.lathe(PackedVector2Array([Vector2(0.0, lug_high), Vector2(1.1, lug_high), Vector2(1.1, lug_high + 0.3), Vector2(0.8, lug_high + 0.5), Vector2(0.0, lug_high + 0.5)]), 10)
	# The lights: red under the board's tail, blue at its sides.
	k.paint(TAIL_LIGHT, 0.4, 0.0, Kit.GLOW)
	k.place(up + Vector3(0.0, BOARD_LOW - 0.4, 16.7))
	k.box(Vector3(3.0, 0.8, 0.8), 0.25)
	k.paint(SIDE_LIGHT, 0.4, 0.0, Kit.GLOW)
	for x: float in [-1.0, 1.0]:
		k.place(up + Vector3(x * 14.0, board_top + 0.3, 3.6))
		k.box(Vector3(1.6, 0.6, 1.0), 0.2)

	# The canopy: a solid white shell over the board, a lug out to each of
	# the board's screws, cheeks either side of the camera with a hood over
	# it, black inside.
	var tilt := deg_to_rad(LENS_TILT)
	var looks := Vector3(0.0, sin(tilt), -cos(tilt))
	var cam_up := Vector3(0.0, cos(tilt), sin(tilt))
	var cam := up + CAMERA_AT
	k.paint(CANOPY, 0.45)
	var stations := [
		[-6.5, 8.4, 15.4], [-4.0, 9.2, 15.0], [-1.0, 9.5, 13.8], [2.5, 9.4, 12.0], [6.0, 8.9, 9.8],
		[9.0, 7.6, 7.4], [11.4, 5.8, 4.9], [12.8, 3.8, 2.8], [13.4, 2.0, 1.5],
	]
	_shell(k, stations, up + Vector3(0.0, lug_low, 0.0))
	var lugs: Array = [Kit.rounded_rect(Vector2(0.0, 3.5), Vector2(16.0, 18.0), 4.0)]
	var lug_holes: Array = []
	for foot in feet:
		var spot := Vector2(foot.x, foot.z)
		lug_holes.append(Kit.circle(spot, 0.7, 10))
		lugs.append(Kit.slot(spot * 0.4, spot, 2.4))
	k.place(up)
	k.extrude(Kit.filleted(Kit.joined(lugs), 1.5), lug_low, lug_high, 0.25, lug_holes)
	# The cheeks, each round the camera's side and down to the lug.
	var square := PackedVector2Array()
	for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		var p := cam + looks * corner.x * 4.0 + cam_up * corner.y * 6.0
		square.append(Vector2(p.z, p.y - hub))
	var cheek := Kit.filleted(Kit.joined([
		Kit.grown(square, 1.8),
		PackedVector2Array([Vector2(-13.5, lug_low), Vector2(-5.0, lug_low), Vector2(-5.0, 10.0), Vector2(-11.0, 9.0)]),
	]), 2.0)
	cheek = Kit._largest(Geometry2D.intersect_polygons(cheek, Kit.rounded_rect(Vector2(-10.0, lug_low + 20.0), Vector2(40.0, 40.0))))
	cheek = Kit.grown(Kit.grown(cheek, -0.6), 0.6)
	for x: float in [-1.0, 1.0]:
		k.at = Transform3D(upright, up)
		k.extrude(cheek, minf(6.95 * x, 8.6 * x), maxf(6.95 * x, 8.6 * x), 0.3)
	# The hood over the camera, and its black lining.
	k.place(cam + cam_up * 7.6 + looks * 0.6, cam_up)
	k.box(Vector3(17.2, 1.4, 11.6), 1.2, 0.45)
	k.paint(HOOD, 0.8)
	k.place(cam + cam_up * 7.05 + looks * 0.6, cam_up)
	k.box(Vector3(13.8, 0.15, 10.6), 0.6)

	# The nano camera between the cheeks: its body, the screw each side, the
	# M8 lens with its ring, the glass.
	k.place(cam, looks)
	k.paint(CAMERA, 0.35, 0.3)
	k.box(Vector3(13.8, 9.0, 13.8), 1.2, 0.4)
	k.place(cam + looks * 4.5, looks)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(5.4, 0.0), Vector2(5.4, 0.6), Vector2(4.6, 1.0), Vector2(0.0, 1.0)]), 24)
	k.paint(LENS_RING, 0.5, 0.6)
	k.lathe(PackedVector2Array([
		Vector2(0.0, 0.9), Vector2(4.0, 0.9), Vector2(4.0, 2.0), Vector2(4.3, 2.2), Vector2(4.3, 3.0), Vector2(4.0, 3.2),
		Vector2(4.0, 4.6), Vector2(3.4, 5.4), Vector2(0.0, 5.4),
	]), 24)
	k.paint(GLASS, 0.05, 0.7)
	k.lathe(PackedVector2Array([Vector2(0.0, 5.3), Vector2(3.0, 5.3), Vector2(2.6, 5.7), Vector2(1.6, 6.0), Vector2(0.0, 6.1)]), 20, true, false)
	k.paint(SCREW, 0.35, 0.9)
	for x: float in [-1.0, 1.0]:
		k.place(cam + Vector3(x * 8.6, 0.0, 0.0), Vector3(x, 0.0, 0.0))
		k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(1.3, 0.0), Vector2(1.3, 0.4), Vector2(1.0, 0.7), Vector2(0.0, 0.7)]), 12)

	# The video transmitter's whip out of the canopy's back, leaning back.
	k.place(up + Vector3(2.6, 6.8, 9.6), Vector3(0.0, cos(deg_to_rad(38.0)), sin(deg_to_rad(38.0))))
	k.paint(ANTENNA, 0.6)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(1.2, 0.0), Vector2(1.2, 4.0), Vector2(0.55, 4.8), Vector2(0.55, 16.0), Vector2(0.0, 16.0)]), 8)
	k.paint(ANTENNA_TIP, 0.4, 0.8)
	k.lathe(PackedVector2Array([Vector2(0.0, 15.8), Vector2(0.3, 15.8), Vector2(0.3, 26.0), Vector2(0.0, 26.0)]), 6)

	# What turns: the bell with its three windows over the windings, the
	# shaft, about the prop's middle.
	var bell := Kit.new()
	bell.paint(MOTOR_BELL, 0.3, 0.85)
	bell.lathe(PackedVector2Array([Vector2(BELL_RADIUS - 0.6, -6.9), Vector2(BELL_RADIUS, -6.9), Vector2(BELL_RADIUS, -1.8), Vector2(BELL_RADIUS - 0.4, -1.2), Vector2(BELL_RADIUS - 0.6, -1.2)]), 28)
	var openings: Array = [Kit.circle(Vector2.ZERO, 0.6, 8)]
	for s in 3:
		var opening := PackedVector2Array()
		for step in 6:
			opening.append(Vector2.from_angle(TAU * s / 3.0 + deg_to_rad(-36.0 + 14.4 * step)) * 3.7)
		for step in 4:
			opening.append(Vector2.from_angle(TAU * s / 3.0 + deg_to_rad(28.0 - 18.7 * step)) * 1.8)
		openings.append(opening)
	bell.extrude(Kit.circle(Vector2.ZERO, BELL_RADIUS - 0.45, 28), -1.7, -1.0, 0.2, openings)
	bell.paint(SCREW, 0.3, 0.9)
	bell.lathe(PackedVector2Array([Vector2(0.0, -2.0), Vector2(0.5, -2.0), Vector2(0.5, 2.2), Vector2(0.0, 2.2)]), 8)

	# The props: three blades, pressed onto the shaft, broad and rounded at
	# the tips as Gemfan's 1210.
	var props: Array[ArrayMesh] = []
	var triangles := k.triangles() + 4 * bell.triangles()
	for lead: float in [1.0, -1.0]:
		var prop := Kit.new()
		prop.lathe(PackedVector2Array([Vector2(0.0, -1.0), Vector2(2.2, -1.0), Vector2(2.2, 1.2), Vector2(1.8, 1.6), Vector2(0.0, 1.6)]), 14)
		for b in 3:
			prop.at = Transform3D(Basis(Vector3.UP, TAU * b / 3.0), Vector3.ZERO)
			prop.blade(1.9, radius,
				[[1.9, 3.0], [4.0, 5.2], [7.0, 6.4], [10.0, 6.6], [12.5, 6.0], [14.2, 4.8], [15.0, 3.4], [radius, 1.2]],
				[[1.9, 40.0], [4.0, 40.0], [8.0, 27.0], [12.0, 19.0], [radius, 15.0]],
				[[1.9, 0.0], [8.0, 0.3], [radius, 2.0]], lead)
		props.append(prop.mesh())
		triangles += 2 * prop.triangles()

	return {
		"body": k.mesh(true),
		"bell": bell.mesh(),
		# Clockwise seen from above first, as the layout's +1.
		"props": props,
		"front": PROP_FRONT,
		"rear": PROP_REAR,
		"blade_alpha": PROP_ALPHA,
		"camera_at": (cam + looks * 11.0) * 0.001,
		"camera_tilt": LENS_TILT,
		"triangles": triangles,
		"bell_triangles": bell.triangles(),
	}


## A closed shell through `stations` ([z, half width, height] each, front
## to back) standing on the level of `base`: each section flat underneath
## and squarish-round over the top, the ends closed.
static func _shell(k: Kit, stations: Array, base: Vector3) -> void:
	var rings: Array[PackedVector3Array] = []
	for station: Array in stations:
		var ring := PackedVector3Array()
		var z: float = station[0]
		var half: float = station[1]
		var high: float = station[2]
		for s in 17:
			var turn := PI * s / 16.0
			var c := cos(turn)
			var n := sin(turn)
			ring.append(base + Vector3(half * signf(c) * pow(absf(c), 0.62), high * pow(absf(n), 0.62), z))
		for s in range(1, 6):
			ring.append(base + Vector3(-half + 2.0 * half * s / 6.0, 0.0, z))
		rings.append(ring)
	var points := PackedVector3Array()
	var middle := func(ring: PackedVector3Array) -> PackedVector3Array:
		var centre := Vector3.ZERO
		for p in ring:
			centre += p
		centre /= ring.size()
		var small := PackedVector3Array()
		for p in ring:
			small.append(centre + (p - centre) * 1.0e-4)
		return small
	points.append_array(middle.call(rings[0]))
	points.append_array(rings[0])
	for ring in rings:
		points.append_array(ring)
	points.append_array(rings[-1])
	points.append_array(middle.call(rings[-1]))
	k.place()
	k.grid(points, rings[0].size(), true, true)
