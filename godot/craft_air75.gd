extends RefCounted
## BetaFPV's Air75 (the first one) as it is drawn: the 75 mm frame of four
## open ducts, 0802SE motors under 40 mm two-bladed props, the board on its
## four posts, the clear canopy holding the C03 camera, and a LAVA 550 mAh
## pack in its slot under the frame. Made here from measures (millimetres)
## with craft_kit.gd; drone_model.gd puts it together.
##
## The rotors' places and the prop's radius come from the sim
## (crates/core/src/airframe.rs, `air75()`). Each duct stays inside the
## ball the sim lets it collide with.

const Kit := preload("res://craft_kit.gd")

# Colours (sRGB): change them here. The frame is the stock light blue.
const FRAME := Color(0.38, 0.70, 0.90)
const CANOPY := Color(0.92, 0.96, 1.0, 0.36)
const BOARD := Color(0.025, 0.03, 0.035)
const CHIP := Color(0.07, 0.07, 0.075)
const PLUG := Color(0.88, 0.87, 0.82)
const SCREW := Color(0.55, 0.56, 0.58)
const MOTOR_BASE := Color(0.08, 0.42, 0.58)
const MOTOR_BELL := Color(0.80, 0.81, 0.83)
const MOTOR_WINDING := Color(0.72, 0.38, 0.16)
const WIRE := Color(0.03, 0.03, 0.03)
const LEAD_PLUS := Color(0.90, 0.90, 0.88)
const LEAD_MINUS := Color(0.45, 0.58, 0.88)
const BATTERY := Color(0.05, 0.05, 0.055)
const BATTERY_LABEL := Color(0.86, 0.20, 0.07)
const CAMERA := Color(0.03, 0.03, 0.035)
const CAMERA_BOARD := Color(0.03, 0.10, 0.06)
const CAMERA_WIRES := [Color(0.75, 0.08, 0.05), Color(0.90, 0.75, 0.10), Color(0.03, 0.03, 0.03)]
const GLASS := Color(0.03, 0.04, 0.08)
const ANTENNA := Color(0.04, 0.04, 0.045)
const TAIL_LIGHT := Color(1.0, 0.06, 0.03)
## The props are clear plastic; the front pair tells the nose from the tail.
const PROP_FRONT := Color(1.0, 0.45, 0.06)
const PROP_REAR := Color(0.90, 0.94, 0.97)
const PROP_ALPHA := 0.62

# Measures, mm.
## Between the blade tips and the duct, and the duct's wall.
const TIP_GAP := 0.9
const WALL := 1.35
const RIBS := 6
const BOARD_SIZE := 29.0
const BOARD_HOLES := 25.5
const PACK := Vector3(15.5, 6.7, 68.0)
const BELL_RADIUS := 5.3
## How far the camera looks up, degrees, and where its lens is.
const LENS_TILT := 35.0
const LENS := Vector3(0.0, 13.0, -10.0)


## The meshes of it: `layout` is `Drone.get_rotor_layout()` and
## `prop_radius` in metres as the sim gives them.
static func build(layout: PackedVector4Array, prop_radius: float) -> Dictionary:
	var k := Kit.new()
	var radius := prop_radius * 1000.0
	var hub := layout[0].y * 1000.0
	var bore := radius + TIP_GAP
	var motors: Array[Vector2] = []
	for rotor in layout:
		motors.append(Vector2(rotor.x, rotor.z) * 1000.0)
	var up := Vector3(0.0, hub, 0.0)

	# The ducts: a ring round the prop, a hoop below, ribs from the ring
	# down through the hoop and in to the motor's seat.
	var rim := PackedVector2Array([
		Vector2(bore, -0.8), Vector2(bore + WALL - 0.25, -0.8), Vector2(bore + WALL, 1.6),
		Vector2(bore + WALL - 0.3, 2.3), Vector2(bore + 0.35, 2.3), Vector2(bore, 1.8),
	])
	var discs: Array = []
	for motor in motors:
		var at := Vector3(motor.x, hub, motor.y)
		k.place(at)
		k.paint(FRAME, 0.5)
		k.lathe(rim, 48, true, false)
		k.lathe(PackedVector2Array([Vector2(bore - 3.3, -8.9), Vector2(bore - 2.3, -8.9), Vector2(bore - 2.3, -7.7), Vector2(bore - 3.3, -7.7)]), 36)
		k.lathe(PackedVector2Array([Vector2(0.9, -9.9), Vector2(4.6, -9.9), Vector2(4.6, -8.7), Vector2(0.9, -8.7)]), 20)
		var inward := (-motor).angle()
		k.place()
		for r in RIBS:
			var turn := inward + TAU * r / RIBS
			var out := Vector3(cos(turn), 0.0, sin(turn))
			var path := PackedVector3Array()
			for p: Vector2 in [Vector2(bore + 0.6, -0.6), Vector2(bore + 0.4, -3.5), Vector2(bore - 0.5, -6.3), Vector2(bore - 2.3, -8.1), Vector2(bore - 5.4, -8.9), Vector2(10.0, -9.2), Vector2(4.2, -9.3)]:
				path.append(at + out * p.x + Vector3.UP * p.y)
			k.sweep(Kit.smooth(path, 2), Kit.strip(1.3, 1.0), Vector3(-sin(turn), 0.0, cos(turn)))
		k.paint(SCREW, 0.35, 0.9)
		for s in 3:
			k.place(at + Vector3(cos(inward + TAU * (s + 0.5) / 3.0), 0.0, sin(inward + TAU * (s + 0.5) / 3.0)) * 3.0)
			k.lathe(PackedVector2Array([Vector2(0.0, -10.4), Vector2(0.75, -10.4), Vector2(0.75, -9.9), Vector2(0.0, -9.9)]), 8)
		# The motor's still parts and its lead in to the board.
		k.place(at)
		k.paint(MOTOR_BASE, 0.4, 0.8)
		k.lathe(PackedVector2Array([Vector2(0.0, -8.7), Vector2(4.5, -8.7), Vector2(4.5, -7.9), Vector2(0.0, -7.9)]), 20)
		k.paint(MOTOR_WINDING, 0.45, 0.7)
		k.lathe(PackedVector2Array([Vector2(0.0, -7.9), Vector2(3.9, -7.9), Vector2(3.9, -3.7), Vector2(0.0, -3.7)]), 16)
		k.place()
		k.paint(WIRE, 0.55)
		var to_middle := Vector3(-motor.x, 0.0, -motor.y).normalized()
		var wire_path := PackedVector3Array()
		for p: Vector2 in [Vector2(4.6, -8.2), Vector2(12.0, -8.0), Vector2(19.3, -6.4), Vector2(23.4, -1.6), Vector2(motor.length() - 12.4, 1.9)]:
			wire_path.append(at + to_middle * p.x + Vector3.UP * p.y)
		k.wire(Kit.smooth(wire_path, 3), 0.6, 6)
		discs.append(Kit.circle(motor, bore + WALL - 0.1, 48))

	# What joins the ducts: all that lies within reach of two of them, less
	# the ducts themselves and the opening in the middle.
	var between: Array = []
	for motor in motors:
		between.append(Kit.grown(Kit.circle(motor, bore + WALL - 0.3, 48), 6.5))
	var web: Array = [Kit.grown(Kit.joined(between), -6.5)]
	discs.append(Kit.circle(Vector2.ZERO, 17.0, 40))
	for disc: PackedVector2Array in discs:
		var less: Array = []
		for piece: PackedVector2Array in web:
			less.append_array(Geometry2D.clip_polygons(piece, disc))
		web = less
	k.paint(FRAME, 0.5)
	k.place(up)
	for piece: PackedVector2Array in web:
		if absf(Kit._area(piece)) > 4.0:
			# (Shrunk and grown again: without the thin tips where the
			# rings meet, which a bevel cannot follow.)
			k.extrude(Kit.grown(Kit.grown(piece, -0.6), 0.6), -0.8, 1.9, 0.4)

	# The battery's slot under the middle: two bands round it, hung on two
	# rails that reach out to the frame.
	var pack_y := -10.0 + 0.5 * PACK.y
	for z: float in [-7.0, 7.0]:
		var band := PackedVector3Array()
		for p in Kit.rounded_rect(Vector2(0.0, 0.5 * (-10.5 - 2.6)), Vector2(PACK.x + 2.0, 7.9), 1.2):
			band.append(Vector3(p.x, p.y, z))
		k.sweep(band, Kit.strip(1.0, 3.2), Vector3.BACK, true)
	for x: float in [-1.0, 1.0]:
		k.place(up + Vector3(x * (0.5 * PACK.x + 1.0), -2.6, 0.0))
		k.box(Vector3(1.6, 1.4, 20.0), 0.5)
		k.place(up + Vector3(x * 12.6, -1.9, 0.0))
		k.box(Vector3(8.4, 2.4, 3.0), 0.5)
		k.place(up + Vector3(0.0, -1.9, x * 12.0))
		k.box(Vector3(3.0, 2.4, 9.0), 0.5)

	# The pack, lengthwise, its plug at the back mated with the board's
	# lead, which turns up and forward under the frame.
	var lengthwise := Basis(Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, -1, 0))
	k.at = Transform3D(lengthwise, up + Vector3(0.0, pack_y, 0.0))
	k.paint(BATTERY, 0.4, 0.2)
	k.box(Vector3(PACK.x, PACK.z, PACK.y), 1.5, 0.6)
	k.paint(BATTERY_LABEL, 0.45)
	k.box(Vector3(PACK.x + 0.2, 42.0, PACK.y + 0.2), 1.55)
	k.paint(PLUG, 0.5)
	k.place(up + Vector3(0.0, pack_y, 0.5 * PACK.z + 1.8))
	k.box(Vector3(6.6, 4.0, 4.0), 0.6)
	k.place(up + Vector3(0.0, pack_y, 0.5 * PACK.z + 7.8))
	k.box(Vector3(7.4, 4.8, 8.2), 0.8, 0.3)
	k.place(up)
	var back := 0.5 * PACK.z + 11.7
	for x: float in [-1.0, 1.0]:
		k.paint(LEAD_PLUS if x < 0.0 else LEAD_MINUS, 0.5)
		k.wire(Kit.smooth(PackedVector3Array([
			Vector3(1.3 * x, pack_y, back), Vector3(1.3 * x, pack_y + 3.2, back + 1.3), Vector3(1.3 * x, -1.7, back - 3.0),
			Vector3(1.3 * x, -1.8, 30.0), Vector3(1.3 * x, -1.5, 17.0),
		]), 3), 0.5, 6)

	# The board, turned an eighth so that its corners sit on the frame, with
	# a plug for each motor underneath.
	var board_y := 2.4
	var board_top := board_y + 1.0
	var turned := Basis(Vector3.UP, 0.25 * PI)
	k.at = Transform3D(turned, up + Vector3(0.0, board_y + 0.5, 0.0))
	k.paint(BOARD, 0.5)
	k.box(Vector3(BOARD_SIZE, 1.0, BOARD_SIZE), 3.2)
	var parts := [
		[CHIP, Vector3(0.0, board_top + 0.4, 2.5), Vector3(4.0, 0.8, 4.0)],
		[CHIP, Vector3(-6.0, board_top + 0.35, -5.5), Vector3(3.0, 0.7, 3.0)],
		[CHIP, Vector3(6.0, board_top + 0.35, -5.5), Vector3(3.0, 0.7, 3.0)],
		[CHIP, Vector3(-7.5, board_top + 0.35, 4.0), Vector3(2.5, 0.7, 3.0)],
		[CHIP, Vector3(7.5, board_top + 0.35, 4.0), Vector3(2.5, 0.7, 3.0)],
		[PLUG, Vector3(11.8, board_y - 0.8, 0.0), Vector3(2.6, 1.6, 3.6)],
		[PLUG, Vector3(-11.8, board_y - 0.8, 0.0), Vector3(2.6, 1.6, 3.6)],
		[PLUG, Vector3(0.0, board_y - 0.8, 11.8), Vector3(3.6, 1.6, 2.6)],
		[PLUG, Vector3(0.0, board_y - 0.8, -11.8), Vector3(3.6, 1.6, 2.6)],
	]
	for part in parts:
		k.paint(part[0], 0.5)
		k.at = Transform3D(turned, up + turned * (part[1] as Vector3))
		k.box(part[2], 0.3)
	var holes := BOARD_HOLES * 0.5 * sqrt(2.0)
	var feet: Array[Vector3] = [Vector3(-holes, 0.0, 0.0), Vector3(holes, 0.0, 0.0), Vector3(0.0, 0.0, holes), Vector3(0.0, 0.0, -holes)]
	for foot in feet:
		k.place(up + foot)
		k.paint(WIRE, 0.8)
		k.lathe(PackedVector2Array([Vector2(0.0, 1.9), Vector2(1.6, 1.9), Vector2(1.6, board_y), Vector2(0.0, board_y)]), 10)
		k.paint(SCREW, 0.35, 0.9)
		k.lathe(PackedVector2Array([Vector2(0.0, board_top + 0.9), Vector2(1.3, board_top + 0.9), Vector2(1.0, board_top + 1.6), Vector2(0.0, board_top + 1.6)]), 10)

	# The camera in the canopy's ring: its barrel, the glass, the little
	# board behind and three wires down to the big one.
	var tilt := deg_to_rad(LENS_TILT)
	var looks := Vector3(0.0, sin(tilt), -cos(tilt))
	var lens := up + LENS
	k.place(lens - looks * 4.6, looks)
	k.paint(CAMERA, 0.3, 0.6)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(3.9, 0.0), Vector2(3.9, 5.2), Vector2(3.3, 5.8), Vector2(0.0, 5.8)]), 20)
	k.paint(GLASS, 0.05, 0.7)
	k.lathe(PackedVector2Array([Vector2(0.0, 5.7), Vector2(3.0, 5.7), Vector2(2.6, 6.1), Vector2(1.6, 6.45), Vector2(0.0, 6.6)]), 16, true, false)
	k.place(lens - looks * 5.2, looks)
	k.paint(CAMERA_BOARD, 0.5)
	k.box(Vector3(9.6, 1.0, 9.6), 1.0)
	k.place()
	for w in 3:
		k.paint(CAMERA_WIRES[w], 0.5)
		var x := 0.8 * (w - 1)
		var from := lens - looks * 5.8 + Vector3(x, -3.0, 0.0)
		k.wire(Kit.smooth(PackedVector3Array([from, from + Vector3(0.0, -2.5, 3.5), up + Vector3(x, board_top + 2.0, 2.0), up + Vector3(x, board_top, -1.5)]), 3), 0.3, 4)
	# The receiver's antenna, leaning back, and the light at the tail.
	k.place(up + Vector3(4.5, board_top, 8.0), Vector3(0.0, sin(deg_to_rad(40.0)), cos(deg_to_rad(40.0))))
	k.paint(ANTENNA, 0.6)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 9.0), Vector2(0.28, 9.6), Vector2(0.28, 17.0), Vector2(0.0, 17.0)]), 8)
	k.place(up + Vector3(0.0, board_top + 0.2, holes + 2.4))
	k.paint(TAIL_LIGHT, 0.4, 0.0, Kit.GLOW)
	k.box(Vector3(4.6, 2.2, 0.9), 0.2)

	# The canopy, of clear plastic: a foot on each of the board's screws, a
	# hoop from side to side over the camera, a leg up to it from the back
	# and one from the front to the ring that holds the lens.
	var clear := Kit.new()
	var foot_y := board_top + 0.9
	for foot in feet:
		clear.place(up + foot)
		clear.lathe(PackedVector2Array([Vector2(0.0, board_top), Vector2(2.3, board_top), Vector2(2.3, foot_y), Vector2(0.0, foot_y)]), 12)
	clear.place(lens - looks * 5.0, looks)
	clear.lathe(PackedVector2Array([Vector2(3.95, 0.0), Vector2(5.0, 0.0), Vector2(5.0, 5.6), Vector2(3.95, 5.6)]), 24)
	clear.place(up)
	var top := Vector3(0.0, LENS.y + 3.9, LENS.z + 5.0)
	var hoop := PackedVector3Array()
	for s in 17:
		var turn := PI * s / 16.0
		hoop.append(Vector3(holes * cos(turn), foot_y - 0.4 + (top.y - foot_y + 0.4) * sin(turn), top.z * sin(turn)))
	clear.sweep(hoop, Kit.strip(0.9, 2.4), Vector3(0.0, -top.z, top.y - foot_y + 0.4))
	clear.sweep(Kit.smooth(PackedVector3Array([
		Vector3(0.0, foot_y - 0.4, holes), Vector3(0.0, 9.5, 14.5), Vector3(0.0, 14.0, 7.0), Vector3(0.0, top.y - 0.4, 0.0), top,
	]), 4), Kit.strip(0.9, 2.4), Vector3.RIGHT)
	clear.sweep(Kit.smooth(PackedVector3Array([
		Vector3(0.0, foot_y - 0.4, -holes), Vector3(0.0, 6.4, -16.6), Vector3(0.0, LENS.y - 4.6, LENS.z - 3.2),
	]), 4), Kit.strip(0.9, 2.4), Vector3.RIGHT)
	var clear_material := StandardMaterial3D.new()
	clear_material.albedo_color = CANOPY
	clear_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	clear_material.roughness = 0.12
	# (Both sides, as the props' materials: one shader for them all.)
	clear_material.cull_mode = BaseMaterial3D.CULL_DISABLED

	# What turns: the bell with its open top and the shaft, about the
	# prop's middle.
	var bell := Kit.new()
	bell.paint(MOTOR_BELL, 0.35, 0.75)
	bell.lathe(PackedVector2Array([Vector2(BELL_RADIUS - 0.7, -7.6), Vector2(BELL_RADIUS, -7.6), Vector2(BELL_RADIUS, -2.9), Vector2(BELL_RADIUS - 0.7, -2.9)]), 24)
	var openings: Array = [Kit.circle(Vector2.ZERO, 0.6, 8)]
	for s in 4:
		var opening := PackedVector2Array()
		for step in 5:
			opening.append(Vector2.from_angle(TAU * s / 4.0 + deg_to_rad(-28.0 + 14.0 * step)) * 4.0)
		for step in 3:
			opening.append(Vector2.from_angle(TAU * s / 4.0 + deg_to_rad(24.0 - 24.0 * step)) * 1.9)
		openings.append(opening)
	bell.extrude(Kit.circle(Vector2.ZERO, BELL_RADIUS, 24), -3.5, -2.6, 0.2, openings)
	bell.paint(SCREW, 0.3, 0.9)
	bell.lathe(PackedVector2Array([Vector2(0.0, -3.4), Vector2(0.6, -3.4), Vector2(0.6, 1.8), Vector2(0.0, 1.8)]), 8)

	# The props: two broad blades.
	var props: Array[ArrayMesh] = []
	var triangles := k.triangles() + clear.triangles() + 4 * bell.triangles()
	for lead: float in [1.0, -1.0]:
		var prop := Kit.new()
		prop.lathe(PackedVector2Array([Vector2(0.0, -2.6), Vector2(1.7, -2.6), Vector2(1.7, 1.1), Vector2(1.4, 1.4), Vector2(0.0, 1.4)]), 12)
		for b in 2:
			prop.at = Transform3D(Basis(Vector3.UP, PI * b), Vector3.ZERO)
			prop.blade(1.2, radius,
				[[1.2, 3.0], [5.0, 7.4], [10.0, 9.2], [15.0, 8.6], [18.5, 6.2], [radius, 1.4]],
				[[1.2, 30.0], [6.0, 30.0], [12.0, 22.0], [radius, 14.0]],
				[[1.2, 0.0], [radius, 1.0]], lead)
		props.append(prop.mesh())
		triangles += 2 * prop.triangles()

	return {
		"body": k.mesh(true),
		"clear": clear.mesh(),
		"clear_material": clear_material,
		"bell": bell.mesh(),
		# Clockwise seen from above first, as the layout's +1.
		"props": props,
		"front": PROP_FRONT,
		"rear": PROP_REAR,
		"blade_alpha": PROP_ALPHA,
		"camera_at": (lens + looks * 1.5) * 0.001,
		"camera_tilt": LENS_TILT,
		"triangles": triangles,
	}
