extends RefCounted
## The Kayoumini as it is drawn: Kayou's 2.5" freestyle frame with an
## HDZero AIO15 board, 1103 motors, Gemfan Hurricane 2520 props, an HDZero
## camera in a TPU pod and a 420 mAh 2S pack strapped on top. Made here from
## measures (millimetres) with craft_kit.gd; drone_model.gd puts it together.
##
## The rotors' places, the prop's radius and the height it stands at come
## from the sim (crates/core/src/airframe.rs, `kayoumini()`), so that what
## is drawn is what flies and collides: the bottom plate's underside is the
## ground it stands on, and the rest is built up from there.

const Kit := preload("res://craft_kit.gd")

# Colours (sRGB): change them here.
const CARBON := Color(0.035, 0.036, 0.04)
const TPU := Color(0.045, 0.045, 0.05)
const STANDOFF := Color(0.06, 0.06, 0.065)
const SCREW := Color(0.32, 0.33, 0.35)
const BOARD := Color(0.025, 0.03, 0.035)
const CHIP := Color(0.07, 0.07, 0.075)
const SHIELD := Color(0.62, 0.63, 0.65)
const PLUG := Color(0.82, 0.78, 0.66)
const GROMMET := Color(0.10, 0.16, 0.30)
const WIRE := Color(0.03, 0.03, 0.03)
const WIRE_PLUS := Color(0.70, 0.05, 0.04)
const CONNECTOR := Color(0.93, 0.70, 0.08)
const CAPACITOR := Color(0.06, 0.07, 0.11)
const MOTOR_BASE := Color(0.10, 0.10, 0.11)
const MOTOR_BELL := Color(0.20, 0.205, 0.22)
const MOTOR_WINDING := Color(0.72, 0.38, 0.16)
const BATTERY := Color(0.09, 0.09, 0.10)
const BATTERY_LABEL := Color(0.85, 0.60, 0.10)
const BATTERY_PAD := Color(0.12, 0.12, 0.13)
const STRAP := Color(0.07, 0.07, 0.08)
const CAMERA := Color(0.03, 0.03, 0.035)
const GLASS := Color(0.03, 0.04, 0.08)
const ANTENNA := Color(0.04, 0.04, 0.045)
const ANTENNA_TIP := Color(0.85, 0.85, 0.82)
const TAIL_LIGHT := Color(1.0, 0.06, 0.03)
## The props: the front pair tells the nose from the tail.
const PROP_FRONT := Color(1.0, 0.42, 0.05)
const PROP_REAR := Color(0.16, 0.17, 0.19)

# Measures, mm. Given by the makers unless said otherwise.
const PLATE := 3.0
const DECK := 2.0
## Between the plates: what puts the pack's top where the sim has it.
const STANDOFFS := 12.3
const DECK_WIDE := 20.0
const DECK_FROM := -26.0
const DECK_TO := 30.0
const BOARD_SIZE := 31.3
const BOARD_HOLES := 25.5
const PACK := Vector3(17.0, 12.5, 55.0)
const PROP_HUB := 5.5
const BELL_RADIUS := 6.9


## The meshes of it: `layout` is `Drone.get_rotor_layout()`, `prop_radius`
## and `stance` in metres as the sim gives them, `lens_tilt` in degrees.
static func build(layout: PackedVector4Array, prop_radius: float, stance: float, lens_tilt: float) -> Dictionary:
	var k := Kit.new()
	var radius := prop_radius * 1000.0
	var hub := layout[0].y * 1000.0
	var floor_y := -stance * 1000.0
	var plate_top := floor_y + PLATE
	var deck_bottom := plate_top + STANDOFFS
	var deck_top := deck_bottom + DECK
	var motors: Array[Vector2] = []
	for rotor in layout:
		motors.append(Vector2(rotor.x, rotor.z) * 1000.0)

	# The bottom plate: a spine, the middle the board sits on and an arm to
	# each motor, in one piece.
	var shapes: Array = [
		Kit.rounded_rect(Vector2(0.0, 0.5), Vector2(21.0, 63.0), 3.5),
		Kit.rounded_rect(Vector2.ZERO, Vector2(43.0, 9.0), 3.0),
		PackedVector2Array([Vector2(15, -7), Vector2(15, 7), Vector2(9, 14), Vector2(-9, 14), Vector2(-15, 7), Vector2(-15, -7), Vector2(-9, -14), Vector2(9, -14)]),
	]
	var holes: Array = [
		Kit.rounded_rect(Vector2.ZERO, Vector2(10.0, 10.0), 2.5),
		Kit.slot(Vector2(0.0, -27.5), Vector2(0.0, -24.5), 1.6),
		Kit.slot(Vector2(0.0, 27.0), Vector2(0.0, 29.0), 1.4),
	]
	var board_holes := BOARD_HOLES * 0.5 * sqrt(2.0)
	for at: Vector2 in [Vector2(board_holes, 0.0), Vector2(-board_holes, 0.0), Vector2(0.0, board_holes), Vector2(0.0, -board_holes)]:
		holes.append(Kit.circle(at, 1.0, 8))
	for motor in motors:
		var root := Vector2(7.0 * signf(motor.x), 6.0 * signf(motor.y))
		shapes.append(Kit.slot(root, motor, 3.6))
		shapes.append(Kit.circle(motor, 7.1, 32))
		holes.append(Kit.circle(motor, 2.1, 12))
		for s in 4:
			holes.append(Kit.circle(motor + Vector2.from_angle((motor - root).angle() + PI * (0.25 + 0.5 * s)) * 4.5, 0.85, 8))
	k.paint(CARBON, 0.38, 0.0, Kit.WEAVE)
	k.extrude(Kit.filleted(Kit.joined(shapes), 3.0), floor_y, plate_top, 0.3, holes)

	# The deck, waisted where the strap goes round it.
	var deck := Kit.rounded_rect(Vector2(0.0, 0.5 * (DECK_FROM + DECK_TO)), Vector2(DECK_WIDE, DECK_TO - DECK_FROM), 2.5)
	for side: float in [-1.0, 1.0]:
		deck = Kit.without(deck, Kit.rounded_rect(Vector2(side * (0.5 * DECK_WIDE + 0.3), 0.5), Vector2(3.0, 11.5), 1.0))
	k.extrude(deck, deck_bottom, deck_top, 0.25)

	# Four standoffs with their screws, flush under the bottom plate.
	for at: Vector2 in [Vector2(-7.5, -22.0), Vector2(7.5, -22.0), Vector2(-7.5, 26.0), Vector2(7.5, 26.0)]:
		k.place(Vector3(at.x, 0.0, at.y))
		k.paint(STANDOFF, 0.45, 0.8)
		k.lathe(PackedVector2Array([Vector2(0.0, plate_top), Vector2(1.9, plate_top), Vector2(1.9, deck_bottom), Vector2(0.0, deck_bottom)]), 12)
		k.paint(SCREW, 0.35, 0.9)
		k.lathe(PackedVector2Array([Vector2(0.0, deck_top), Vector2(1.6, deck_top), Vector2(1.3, deck_top + 0.3), Vector2(0.0, deck_top + 0.3)]), 10)
		k.lathe(PackedVector2Array([Vector2(0.0, floor_y + 0.25), Vector2(1.5, floor_y + 0.25), Vector2(1.5, floor_y + 0.6), Vector2(0.0, floor_y + 0.6)]), 10)

	# The board, turned an eighth, on its grommets; its chips, the shield
	# over the video transmitter and a plug for each motor.
	var board_y := plate_top + 3.5
	var board_top := board_y + 1.2
	var turned := Basis(Vector3.UP, 0.25 * PI)
	k.at = Transform3D(turned, Vector3(0.0, board_y + 0.6, 0.0))
	k.paint(BOARD, 0.5)
	k.box(Vector3(BOARD_SIZE, 1.2, BOARD_SIZE), 2.5)
	var parts := [
		[CHIP, 0.4, 0.0, Vector3(0.0, 0.45, -3.5), Vector3(5.0, 0.9, 5.0)],
		[SHIELD, 0.4, 0.9, Vector3(0.0, 0.8, 6.0), Vector3(10.0, 1.6, 8.0)],
		[CHIP, 0.4, 0.0, Vector3(-8.0, 0.4, -8.0), Vector3(3.2, 0.8, 3.2)],
		[CHIP, 0.4, 0.0, Vector3(8.0, 0.4, -8.0), Vector3(3.2, 0.8, 3.2)],
		[CHIP, 0.4, 0.0, Vector3(-8.5, 0.4, 2.0), Vector3(3.0, 0.8, 3.0)],
		[CHIP, 0.4, 0.0, Vector3(8.5, 0.4, 2.0), Vector3(3.0, 0.8, 3.0)],
		[PLUG, 0.6, 0.0, Vector3(13.4, 1.1, 0.0), Vector3(3.6, 2.2, 5.0)],
		[PLUG, 0.6, 0.0, Vector3(-13.4, 1.1, 0.0), Vector3(3.6, 2.2, 5.0)],
		[PLUG, 0.6, 0.0, Vector3(0.0, 1.1, 13.4), Vector3(5.0, 2.2, 3.6)],
		[PLUG, 0.6, 0.0, Vector3(0.0, 1.1, -13.4), Vector3(5.0, 2.2, 3.6)],
	]
	for part in parts:
		k.paint(part[0], part[1], part[2])
		k.at = Transform3D(turned, Vector3(0.0, board_top, 0.0) + turned * (part[3] as Vector3))
		k.box(part[4], 0.3)
	for at: Vector2 in [Vector2(board_holes, 0.0), Vector2(-board_holes, 0.0), Vector2(0.0, board_holes), Vector2(0.0, -board_holes)]:
		k.place(Vector3(at.x, 0.0, at.y))
		k.paint(GROMMET, 0.8)
		k.lathe(PackedVector2Array([Vector2(0.0, plate_top), Vector2(1.9, plate_top), Vector2(1.9, board_y), Vector2(0.0, board_y)]), 10)
		k.paint(SCREW, 0.35, 0.9)
		k.lathe(PackedVector2Array([Vector2(0.0, board_top), Vector2(1.5, board_top), Vector2(1.2, board_top + 0.9), Vector2(0.0, board_top + 0.9)]), 10)

	# The motors' still parts: base and windings. Three leads from each
	# along its arm to its plug.
	var stator_top := hub - 0.5 * PROP_HUB - 1.6
	for motor in motors:
		k.place(Vector3(motor.x, 0.0, motor.y))
		k.paint(MOTOR_BASE, 0.4, 0.85)
		k.lathe(PackedVector2Array([Vector2(0.0, plate_top), Vector2(6.3, plate_top), Vector2(6.3, plate_top + 0.9), Vector2(5.4, plate_top + 1.4), Vector2(0.0, plate_top + 1.4)]), 24)
		k.paint(MOTOR_WINDING, 0.45, 0.7)
		k.lathe(PackedVector2Array([Vector2(0.0, plate_top + 1.4), Vector2(5.2, plate_top + 1.4), Vector2(5.2, stator_top), Vector2(0.0, stator_top)]), 18)
		k.place()
		k.paint(WIRE, 0.55)
		var side := Vector2(signf(motor.x), signf(motor.y))
		var root := Vector2(7.0, 6.0) * side
		var along := (motor - root).normalized()
		var plug := Vector2(1.0, 1.0) * side * 13.4 * sqrt(0.5)
		for wire: float in [-1.0, 0.0, 1.0]:
			var off := Vector2(-along.y, along.x) * wire * 0.95
			var path := PackedVector3Array()
			for step: Array in [[-1.0, board_top + 1.1], [9.0, plate_top + 2.2], [18.0, plate_top + 0.5], [30.0, plate_top + 0.5], [(motor - root).length() - 5.6, plate_top + 1.0]]:
				var p: Vector2 = (plug if step[0] < 0.0 else root + along * step[0]) + off
				path.append(Vector3(p.x, step[1], p.y))
			k.wire(Kit.smooth(path, 3), 0.42, 5)

	# The camera in its TPU pod on the nose, looking up by `lens_tilt`.
	var tilt := deg_to_rad(lens_tilt)
	var face := Vector2(-40.0, -1.5)
	var up_face := Vector2(sin(tilt), cos(tilt))
	var pod := PackedVector2Array([
		face - up_face * 8.2, face + up_face * 8.2, Vector2(face.x + up_face.x * 8.2 + 1.8, deck_top + 2.3),
		Vector2(-26.5, deck_top + 2.3), Vector2(-26.5, floor_y + 1.0), Vector2(-42.0, floor_y + 1.0),
	])
	k.at = Transform3D(Basis(Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0)), Vector3.ZERO)
	k.paint(TPU, 0.8)
	k.extrude(Kit.grown(Kit.grown(pod, -1.6), 1.6), -9.5, 9.5, 1.2)
	var looks := Vector3(0.0, sin(tilt), -cos(tilt))
	var lens := Vector3(0.0, face.y, face.x)
	k.place(lens, looks)
	k.lathe(PackedVector2Array([Vector2(4.6, -0.5), Vector2(6.7, -0.5), Vector2(6.2, 1.6), Vector2(4.6, 1.6)]), 24)
	k.paint(CAMERA, 0.3, 0.6)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(4.6, 0.0), Vector2(4.6, 3.0), Vector2(4.0, 3.6), Vector2(0.0, 3.6)]), 24)
	k.paint(GLASS, 0.05, 0.7)
	k.lathe(PackedVector2Array([Vector2(0.0, 3.5), Vector2(3.7, 3.5), Vector2(3.3, 4.0), Vector2(2.4, 4.4), Vector2(1.2, 4.6), Vector2(0.0, 4.65)]), 20, true, false)

	# The pack on its pad, lying fore and aft, and the strap round it and
	# the deck.
	var pack_y := deck_top + 0.5 + 0.5 * PACK.y
	var lengthwise := Basis(Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, -1, 0))
	k.at = Transform3D(lengthwise, Vector3(0.0, pack_y, 0.5))
	k.paint(BATTERY, 0.45, 0.2)
	k.box(Vector3(PACK.x, PACK.z, PACK.y), 2.5, 1.0)
	k.paint(BATTERY_LABEL, 0.5)
	k.box(Vector3(PACK.x + 0.3, 30.0, PACK.y + 0.3), 2.6)
	k.place(Vector3(0.0, deck_top + 0.25, 0.5))
	k.paint(BATTERY_PAD, 0.9)
	k.box(Vector3(16.0, 0.5, 44.0), 1.0)
	k.place()
	k.paint(STRAP, 0.9)
	var loop := PackedVector3Array()
	var low := deck_bottom - 0.5
	var high := pack_y + 0.5 * PACK.y + 0.55
	for p in Kit.rounded_rect(Vector2(0.0, 0.5 * (low + high)), Vector2(18.4, high - low), 2.0):
		loop.append(Vector3(p.x, p.y, 0.5))
	k.sweep(loop, Kit.strip(0.8, 10.0), Vector3.BACK, true)

	# The tail: a TPU bar under the deck's end holding the video antenna,
	# the receiver's antenna tied to the plate, the capacitor, the XT30 pair
	# and the leads to the board and up to the pack. The red light.
	k.place(Vector3(0.0, deck_bottom - 1.8, 27.5))
	k.paint(TPU, 0.8)
	k.box(Vector3(20.0, 3.6, 8.0), 2.0, 0.4)
	var leans := Vector3(0.0, sin(deg_to_rad(52.0)), cos(deg_to_rad(52.0)))
	k.place(Vector3(-6.0, deck_bottom - 1.0, 31.0), leans)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(2.3, 0.0), Vector2(2.3, 5.0), Vector2(1.8, 5.6), Vector2(0.0, 5.6)]), 12)
	k.paint(ANTENNA, 0.6)
	k.lathe(PackedVector2Array([Vector2(0.0, 5.0), Vector2(1.4, 5.0), Vector2(1.4, 14.0), Vector2(0.5, 14.6), Vector2(0.5, 20.5), Vector2(0.0, 20.5)]), 10)
	k.paint(ANTENNA_TIP, 0.6)
	k.lathe(PackedVector2Array([Vector2(0.0, 20.0), Vector2(0.9, 20.0), Vector2(0.9, 21.6), Vector2(0.5, 22.0), Vector2(0.0, 22.0)]), 10)
	k.place(Vector3(0.0, plate_top + 0.8, 31.0))
	k.paint(ANTENNA, 0.6)
	k.box(Vector3(7.0, 1.6, 2.4), 0.6)
	k.place()
	for side: float in [-1.0, 1.0]:
		k.wire(PackedVector3Array([Vector3(3.0 * side, plate_top + 0.8, 31.0), Vector3(21.0 * side, plate_top + 0.8, 31.0)]), 0.45, 5)
	k.place(Vector3(-3.5, plate_top + 2.1, 24.6), Vector3.RIGHT)
	k.paint(CAPACITOR, 0.35, 0.4)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(2.0, 0.0), Vector2(2.0, 6.6), Vector2(1.6, 7.0), Vector2(0.0, 7.0)]), 12)
	var plug_y := deck_bottom - 6.4
	k.paint(CONNECTOR, 0.5)
	k.place(Vector3(0.0, plug_y, 31.2))
	k.box(Vector3(9.6, 4.6, 7.5), 1.0, 0.4)
	k.place(Vector3(0.0, plug_y, 38.7))
	k.box(Vector3(10.0, 5.0, 7.5), 1.0, 0.4)
	k.place()
	for side: float in [-1.0, 1.0]:
		k.paint(WIRE_PLUS if side < 0.0 else WIRE, 0.5)
		var x := 1.7 * side
		k.wire(PackedVector3Array([Vector3(x, plug_y, 27.6), Vector3(x, plug_y - 0.3, 23.0), Vector3(0.7 * x, board_top + 0.4, 18.5)]), 0.8, 6)
		k.wire(Kit.smooth(PackedVector3Array([
			Vector3(x, plug_y, 42.3), Vector3(x, plug_y + 1.5, 44.6), Vector3(x, plug_y + 7.0, 45.0),
			Vector3(x, pack_y - 2.5, 42.0), Vector3(x, pack_y, 35.0), Vector3(x, pack_y, 28.2),
		]), 3), 0.8, 6)
	k.place(Vector3(5.8, deck_bottom - 1.8, 31.7))
	k.paint(TAIL_LIGHT, 0.4, 0.0, Kit.GLOW)
	k.box(Vector3(6.5, 1.8, 0.9), 0.2)

	# What turns: the bell with its open top (the windings show under its
	# rim and through the top), the shaft and the prop's two screws, about
	# the prop's middle.
	var bell := Kit.new()
	var seat := -0.5 * PROP_HUB
	bell.paint(MOTOR_BELL, 0.32, 0.9)
	bell.lathe(PackedVector2Array([
		Vector2(BELL_RADIUS - 0.9, plate_top + 3.0 - hub), Vector2(BELL_RADIUS, plate_top + 3.0 - hub),
		Vector2(BELL_RADIUS, seat - 0.9), Vector2(BELL_RADIUS - 0.5, seat - 0.3), Vector2(BELL_RADIUS - 0.9, seat - 0.3),
	]), 28)
	var openings: Array = [Kit.circle(Vector2.ZERO, 0.9, 10)]
	for s in 5:
		var opening := PackedVector2Array()
		for step in 6:
			opening.append(Vector2.from_angle(TAU * s / 5.0 + deg_to_rad(-21.0 + 8.4 * step)) * 5.2)
		for step in 4:
			opening.append(Vector2.from_angle(TAU * s / 5.0 + deg_to_rad(18.0 - 12.0 * step)) * 2.7)
		openings.append(opening)
	bell.extrude(Kit.circle(Vector2.ZERO, BELL_RADIUS, 28), seat - 1.1, seat, 0.25, openings)
	bell.paint(SCREW, 0.3, 0.9)
	bell.lathe(PackedVector2Array([Vector2(0.0, seat - 1.0), Vector2(0.9, seat - 1.0), Vector2(0.9, -seat + 0.5), Vector2(0.0, -seat + 0.5)]), 8)
	for side: float in [-1.0, 1.0]:
		bell.place(Vector3(2.0 * side, 0.0, 0.0))
		bell.lathe(PackedVector2Array([Vector2(0.0, -seat), Vector2(0.8, -seat), Vector2(0.8, -seat + 0.6), Vector2(0.0, -seat + 0.6)]), 8)

	# The props: three blades, wide in the middle and swept at the tips,
	# pitched for two inches a turn where that is not too steep to mould.
	var props: Array[ArrayMesh] = []
	var triangles := k.triangles() + 4 * bell.triangles()
	for lead: float in [1.0, -1.0]:
		var prop := Kit.new()
		prop.lathe(PackedVector2Array([Vector2(0.0, seat), Vector2(3.3, seat), Vector2(3.3, -seat - 0.5), Vector2(2.8, -seat), Vector2(0.0, -seat)]), 16)
		for b in 3:
			prop.at = Transform3D(Basis(Vector3.UP, TAU * b / 3.0), Vector3.ZERO)
			prop.blade(2.4, radius,
				[[2.4, 4.6], [7.0, 8.2], [13.0, 10.4], [20.0, 10.2], [26.0, 9.2], [radius - 1.6, 7.4], [radius - 0.5, 5.2], [radius, 2.2]],
				[[2.4, 33.0], [8.0, 33.0], [14.0, 29.0], [20.0, 22.0], [26.0, 17.0], [radius, 13.0]],
				[[2.4, 0.0], [13.0, -1.0], [23.0, 0.3], [radius, 3.4]], lead)
		props.append(prop.mesh())
		triangles += 2 * prop.triangles()

	return {
		"body": k.mesh(true),
		"bell": bell.mesh(),
		# Clockwise seen from above first, as the layout's +1.
		"props": props,
		"front": PROP_FRONT,
		"rear": PROP_REAR,
		"camera_at": (lens + looks * 4.7) * 0.001,
		"camera_tilt": lens_tilt,
		"triangles": triangles,
	}
