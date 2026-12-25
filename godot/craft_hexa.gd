extends RefCounted
## The hexacopter as it is drawn: a 550-class hexa of the DJI Flame Wheel
## F550 kind. Two carbon centre plates clamp six moulded arms (the front
## pair red, to tell the nose from the tail) with a round power board
## between them; 3508-class motors under 10x4.5 two-bladed props; an ESC
## zip-tied under each arm, its leads in the arm's hollow; an LED strip on
## each arm's sides near the tip; tall legs under the arms with rubber
## feet. On top: the flight controller on its four-ball damping mount, a
## 4S 10 Ah pack strapped to a deck on four standoffs above it, the folding
## GPS mast at the back, the telemetry radio and the receiver with their
## antennae. Underneath: a servo tow release where the sim's hook is, and
## the video transmitter. The FPV camera sits between the plates at the
## front, in two side plates. Made here from measures (millimetres) with
## craft_kit.gd; drone_model.gd puts it together.
##
## From the sim (crates/core/src/airframe.rs, `hexa()`), as the game hands
## them over: the six rotors' places (275 mm out, 30 mm over the centre of
## mass, ArduPilot's hexa X order) and turning directions (`layout`), the
## prop radius (127 mm), the stance (the ground is 200 mm under the centre
## of mass: the feet's 140 mm plus the sim's 60 mm contact radius), the
## feet (under the arms at 0.7 of the reach, as `contacts(&motors, 0.14,
## 0.7)` puts them) and the tow hook (60 mm under the middle). Sizes of the
## real parts are from memory of the F550 and of the parts usual on one,
## not measured: plates 210 mm across the corners, 2 mm; arms 26 mm deep
## at the root, 32 mm wide, tapering to 22 mm and 17 mm deep at a 42 mm
## motor pad; 3508 motor (41.6 mm bell, 35 mm stator); 1045 prop, 17 mm
## hub, 23 mm widest chord at 40 % radius; pack 155 x 65 x 41 mm; Pixhawk
## 6C mini-sized controller 50 x 38 x 15 mm; GPS puck 60 mm on a 105 mm
## mast; SiK telemetry radio 44 x 22 x 11 mm with an 84 mm rubber duck;
## 9 g servo in the release. The arms' sides are drawn as open trusses,
## which the real moulded arm is not (it has solid sides, ribs under).
##
## Size: body 80,636 triangles, 75,627 vertices (with LODs); bell 1,164
## triangles, drawn six times; each prop 600 triangles, 484
## vertices (two meshes, clockwise and anticlockwise, three of each). Draw calls: one body, six bells and six props, and the six
## discs a turning prop blurs into, as `_assemble` makes them (19).
##
## Colours (sRGB) are the constants below: carbon plates, red and
## off-white arms, a dark green power board, black motors with a red band,
## blue ESCs, a black and orange pack, orange front props and dark grey
## rear ones. Lights (the kit's GLOW paint): green strips on the front arms,
## red on the four others, the controller's status light, the safety
## switch, the GPS light and the radios' lights.
##
## What moves: the six bells with their props (one mesh each), turned by
## `drone_model.gd`'s `update` from the sim's rotor speeds, blurred into a
## disc when fast. The tow release is drawn shut and does not move (the
## model is not told when the line lets go). Nothing else moves.
##
## The integrator's lines, in drone_model.gd:
##   const Hexa := preload("res://craft_hexa.gd")
##
##   ## The hexacopter.
##   func setup_hexa(layout: PackedVector4Array, prop_radius: float, stance: float, tow_hook: Vector3) -> void:
##   	_assemble(Hexa.build(layout, prop_radius, stance, tow_hook), layout, prop_radius)
## and in main.gd's `build_model`, before the last `else`:
##   elif craft.get_airframe() == "hexa":
##   	built.setup_hexa(craft.get_rotor_layout(), craft.get_prop_radius(), craft.get_stance(), craft.get_tow_hook())

const Kit := preload("res://craft_kit.gd")

# Colours (sRGB): change them here.
const CARBON := Color(0.035, 0.036, 0.04)
const ARM_FRONT := Color(0.72, 0.07, 0.05)
const ARM := Color(0.86, 0.86, 0.83)
const NYLON := Color(0.10, 0.10, 0.11)
const NYLON_WHITE := Color(0.85, 0.84, 0.78)
const SCREW := Color(0.32, 0.33, 0.35)
const ALUMINIUM := Color(0.66, 0.67, 0.70)
const STANDOFF := Color(0.12, 0.25, 0.62)
const BOARD := Color(0.03, 0.16, 0.08)
const COPPER := Color(0.86, 0.66, 0.32)
const CHIP := Color(0.07, 0.07, 0.075)
const MOTOR_BASE := Color(0.08, 0.08, 0.09)
const MOTOR_BELL := Color(0.10, 0.10, 0.11)
const MOTOR_BAND := Color(0.78, 0.08, 0.06)
const MOTOR_WINDING := Color(0.72, 0.38, 0.16)
const STATOR := Color(0.38, 0.39, 0.42)
const SHAFT := Color(0.70, 0.71, 0.74)
const ESC := Color(0.10, 0.26, 0.62)
const WIRE := Color(0.03, 0.03, 0.03)
const WIRE_PLUS := Color(0.70, 0.05, 0.04)
const WIRE_SIGNAL := Color(0.90, 0.90, 0.88)
const GOLD := Color(0.90, 0.72, 0.30)
const CONNECTOR := Color(0.93, 0.70, 0.08)
const CAPACITOR := Color(0.06, 0.07, 0.11)
const BATTERY := Color(0.07, 0.07, 0.08)
const BATTERY_LABEL := Color(0.92, 0.46, 0.08)
const BATTERY_PAD := Color(0.12, 0.12, 0.13)
const STRAP := Color(0.06, 0.06, 0.07)
const BALL := Color(0.95, 0.45, 0.10)
const FC_CASE := Color(0.06, 0.06, 0.07)
const FC_END := Color(0.55, 0.56, 0.60)
const PLUG := Color(0.88, 0.87, 0.82)
const GPS := Color(0.05, 0.05, 0.055)
const MARK := Color(0.92, 0.92, 0.90)
const RADIO := Color(0.12, 0.13, 0.15)
const ANTENNA := Color(0.04, 0.04, 0.045)
const ANTENNA_TUBE := Color(0.88, 0.88, 0.86)
const CAMERA := Color(0.03, 0.03, 0.035)
const GLASS := Color(0.03, 0.04, 0.08)
const SERVO := Color(0.12, 0.12, 0.13)
const HORN := Color(0.90, 0.90, 0.88)
const RUBBER := Color(0.05, 0.05, 0.05)
const LED_STRIP := Color(0.80, 0.80, 0.76)
const LIGHT_FRONT := Color(0.15, 1.0, 0.25)
const LIGHT_REAR := Color(1.0, 0.06, 0.03)
const STATUS := Color(0.2, 0.45, 1.0)
const SAFETY := Color(1.0, 0.10, 0.05)
## The props: the front pair tells the nose from the tail.
const PROP_FRONT := Color(1.0, 0.42, 0.05)
const PROP_REAR := Color(0.16, 0.17, 0.19)

# Measures, mm. From memory of the F550 and its usual parts.
## The arms' top face and the plates on it and under it.
const ARM_TOP := -1.0
const FLANGE := 2.5
const PLATE := 2.0
const ARM_DEEP := 26.0
## Where the arm starts (between the plates) and where it narrows.
const ARM_ROOT := 40.0
const ARM_KNEE := 100.0
const ARM_WIDE := 32.0
const ARM_NARROW := 22.0
## The arm's depth at its tip, and the motor pad's radius.
const TIP_DEEP := 17.0
const PAD := 21.0
## The plates' corners, out along each arm.
const PLATE_CORNER := 105.0
const PDB_RADIUS := 36.0
## The motor: bell and stator radius; the prop's hub, half its height.
const BELL_RADIUS := 20.8
const STATOR_RADIUS := 17.5
const PROP_HUB := 4.5
const HUB_RADIUS := 8.5
## The pack (across, up, along), and the deck it lies on.
const PACK := Vector3(65.0, 41.0, 155.0)
const PACK_AT := -8.0
const DECK_LOW := 31.0
const DECK := Vector2(80.0, 120.0)
const DECK_AT := -8.0
## The flight controller's mount, its middle along the craft.
const FC_AT := -18.0
## The GPS mast: where it stands, how tall.
const MAST_AT := 80.0
const MAST_TOP := 118.0
## How far up the FPV camera looks, degrees.
const LENS_TILT := 10.0
## Where the feet are, out along the arm, as the sim's `contacts` has them.
const FEET_IN := 0.7


## The meshes of it: `layout` is `Drone.get_rotor_layout()`, `prop_radius`
## and `stance` in metres as the sim gives them, `tow_hook` as
## `Drone.get_tow_hook()`.
static func build(layout: PackedVector4Array, prop_radius: float, stance: float, tow_hook := Vector3(0.0, -0.06, 0.0)) -> Dictionary:
	var k := Kit.new()
	var radius := prop_radius * 1000.0
	var hub := layout[0].y * 1000.0
	var floor_y := -stance * 1000.0
	var top_low := ARM_TOP
	var top_high := ARM_TOP + PLATE
	var bottom_high := ARM_TOP - ARM_DEEP
	var bottom_low := bottom_high - PLATE
	var reach := Vector2(layout[0].x, layout[0].z).length() * 1000.0
	# Each arm's own frame: +X out along it, +Y up.
	var frames: Array[Transform3D] = []
	var fronts: Array[bool] = []
	var dirs: Array[Vector2] = []
	for rotor in layout:
		var to := Vector2(rotor.x, rotor.z).normalized()
		frames.append(Transform3D(Basis(Vector3.UP, atan2(-to.y, to.x)), Vector3.ZERO))
		fronts.append(rotor.z < 0.0)
		dirs.append(to)

	# The two centre plates: a hexagon with a corner on each arm, the sides
	# scalloped, flat at the nose and the tail. Arm bolts through both.
	var sorted := dirs.duplicate()
	sorted.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.angle() < b.angle())
	var outline := PackedVector2Array()
	for d: Vector2 in sorted:
		outline.append(d * PLATE_CORNER)
	for i in sorted.size():
		var mid: Vector2 = ((sorted[i] as Vector2) + (sorted[(i + 1) % sorted.size()] as Vector2)).normalized()
		if absf(mid.x) > 0.3:
			outline = Kit.without(outline, Kit.circle(mid * 125.0, 45.0, 40))
	outline = Kit.grown(Kit.grown(Kit.filleted(outline, 6.0), -5.0), 5.0)
	var bolts: Array[Vector2] = []
	for frame in frames:
		for at: Vector2 in [Vector2(60.0, -10.0), Vector2(60.0, 10.0), Vector2(88.0, -10.0), Vector2(88.0, 10.0)]:
			bolts.append(_flat(frame, at))
	var lighten: Array = []
	for at: Vector2 in [Vector2(52.0, -30.0), Vector2(-52.0, -30.0), Vector2(52.0, 30.0), Vector2(-52.0, 30.0)]:
		lighten.append(Kit.circle(at, 9.0, 20))
	var top_holes: Array = lighten.duplicate()
	var bottom_holes: Array = lighten.duplicate()
	for at in bolts:
		top_holes.append(Kit.circle(at, 1.6, 8))
		bottom_holes.append(Kit.circle(at, 1.6, 8))
	for at: Vector2 in [Vector2(28.0, -60.0), Vector2(-28.0, -60.0), Vector2(28.0, 44.0), Vector2(-28.0, 44.0),
			Vector2(20.0, FC_AT - 20.0), Vector2(-20.0, FC_AT - 20.0), Vector2(20.0, FC_AT + 20.0), Vector2(-20.0, FC_AT + 20.0),
			Vector2(7.0, MAST_AT - 5.0), Vector2(-7.0, MAST_AT - 5.0), Vector2(7.0, MAST_AT + 5.0), Vector2(-7.0, MAST_AT + 5.0)]:
		top_holes.append(Kit.circle(at, 1.6, 8))
	top_holes.append(Kit.circle(Vector2(0.0, 14.0), 6.0, 16))
	for at: Vector2 in [Vector2(20.0, 20.0), Vector2(-20.0, 20.0), Vector2(20.0, -20.0), Vector2(-20.0, -20.0),
			Vector2(12.0, -80.0), Vector2(-12.0, -80.0), Vector2(10.0, 62.0), Vector2(-10.0, 62.0)]:
		bottom_holes.append(Kit.circle(at, 1.6, 8))
	k.paint(CARBON, 0.38, 0.0, Kit.WEAVE)
	k.extrude(outline, top_low, top_high, 0.35, top_holes)
	k.extrude(outline, bottom_low, bottom_high, 0.35, bottom_holes)
	for at in bolts:
		k.place(Vector3(at.x, 0.0, at.y))
		k.paint(SCREW, 0.35, 0.9)
		k.lathe(PackedVector2Array([Vector2(0.0, top_high), Vector2(2.8, top_high), Vector2(2.6, top_high + 0.8), Vector2(1.6, top_high + 1.5), Vector2(0.0, top_high + 1.6)]), 12, true, false)
		k.lathe(PackedVector2Array([Vector2(0.0, bottom_low - 2.4), Vector2(3.1, bottom_low - 2.4), Vector2(3.1, bottom_low), Vector2(0.0, bottom_low)]), 6)

	# The power board between the plates on four nylon posts: a pad pair
	# for each arm's ESC, the battery's pads in the middle, a capacitor.
	var pdb_low := bottom_high + 4.5
	var pdb_high := pdb_low + 1.6
	k.place()
	k.paint(BOARD, 0.5)
	k.extrude(Kit.circle(Vector2.ZERO, PDB_RADIUS, 48), pdb_low, pdb_high, 0.3)
	for at: Vector2 in [Vector2(20.0, 20.0), Vector2(-20.0, 20.0), Vector2(20.0, -20.0), Vector2(-20.0, -20.0)]:
		k.place(Vector3(at.x, 0.0, at.y))
		k.paint(NYLON_WHITE, 0.6)
		k.lathe(PackedVector2Array([Vector2(0.0, bottom_high), Vector2(2.5, bottom_high), Vector2(2.5, pdb_low), Vector2(0.0, pdb_low)]), 6)
		k.lathe(PackedVector2Array([Vector2(0.0, pdb_high), Vector2(2.8, pdb_high), Vector2(2.8, pdb_high + 2.0), Vector2(0.0, pdb_high + 2.0)]), 6)
	k.paint(COPPER, 0.35, 0.8)
	for frame in frames:
		for side: float in [-1.0, 1.0]:
			k.at = frame * Transform3D(Basis.IDENTITY, Vector3(29.0, pdb_high + 0.15, 4.0 * side))
			k.box(Vector3(7.0, 0.3, 5.0), 0.8)
	for side: float in [-1.0, 1.0]:
		k.place(Vector3(7.0 * side, pdb_high + 0.15, 4.0))
		k.box(Vector3(9.0, 0.3, 10.0), 1.0)
	k.place(Vector3(0.0, pdb_high + 5.0, -12.0), Vector3.RIGHT)
	k.paint(CAPACITOR, 0.35, 0.4)
	k.lathe(PackedVector2Array([Vector2(0.0, -8.0), Vector2(5.0, -8.0), Vector2(5.0, 7.5), Vector2(4.4, 8.0), Vector2(0.0, 8.0)]), 16)
	k.paint(WIRE, 0.5)
	k.place()
	for side: float in [-1.0, 1.0]:
		k.paint(WIRE_PLUS if side < 0.0 else WIRE, 0.5)
		k.wire(PackedVector3Array([Vector3(8.0 * side, pdb_high + 0.8, -4.0), Vector3(6.0 * side, pdb_high + 3.0, -8.0), Vector3(3.0 * side, pdb_high + 5.0, -10.0)]), 0.7, 5)

	# The arms.
	for i in frames.size():
		_arm(k, frames[i], fronts[i], reach, floor_y, pdb_high)

	# The motors' still parts on the pads: the base, the stator's steel and
	# its windings, which show under the bell and through its top.
	for frame in frames:
		k.at = frame * Transform3D(Basis.IDENTITY, Vector3(reach, 0.0, 0.0))
		k.paint(MOTOR_BASE, 0.4, 0.85)
		k.lathe(PackedVector2Array([Vector2(0.0, ARM_TOP), Vector2(19.5, ARM_TOP), Vector2(19.5, ARM_TOP + 1.8), Vector2(18.5, ARM_TOP + 3.0),
			Vector2(12.0, ARM_TOP + 3.6), Vector2(8.0, ARM_TOP + 5.5), Vector2(0.0, ARM_TOP + 5.5)]), 32)
		k.paint(MOTOR_WINDING, 0.45, 0.7)
		k.lathe(PackedVector2Array([Vector2(0.0, ARM_TOP + 4.0), Vector2(STATOR_RADIUS - 0.8, ARM_TOP + 4.0), Vector2(STATOR_RADIUS - 0.8, hub - PROP_HUB - 5.5), Vector2(0.0, hub - PROP_HUB - 5.5)]), 12)
		k.paint(STATOR, 0.4, 0.8)
		k.lathe(PackedVector2Array([Vector2(STATOR_RADIUS - 1.0, ARM_TOP + 8.5), Vector2(STATOR_RADIUS, ARM_TOP + 8.5), Vector2(STATOR_RADIUS, ARM_TOP + 16.5), Vector2(STATOR_RADIUS - 1.0, ARM_TOP + 16.5)]), 36)

	# The deck on four standoffs, the pack on it, two straps round both.
	var deck_high := DECK_LOW + PLATE
	var deck_holes: Array = []
	for side: float in [-1.0, 1.0]:
		for z: float in [-45.0, 25.0]:
			deck_holes.append(Kit.slot(Vector2(34.5 * side, z - 11.0), Vector2(34.5 * side, z + 11.0), 1.3, 4))
	k.place()
	k.paint(CARBON, 0.38, 0.0, Kit.WEAVE)
	k.extrude(Kit.rounded_rect(Vector2(0.0, DECK_AT), DECK, 7.0), DECK_LOW, deck_high, 0.3, deck_holes)
	for at: Vector2 in [Vector2(28.0, -60.0), Vector2(-28.0, -60.0), Vector2(28.0, 44.0), Vector2(-28.0, 44.0)]:
		k.place(Vector3(at.x, 0.0, at.y))
		k.paint(STANDOFF, 0.35, 0.8)
		k.lathe(PackedVector2Array([Vector2(0.0, top_high), Vector2(2.6, top_high), Vector2(2.6, DECK_LOW), Vector2(0.0, DECK_LOW)]), 6)
		k.paint(SCREW, 0.35, 0.9)
		k.lathe(PackedVector2Array([Vector2(0.0, deck_high), Vector2(2.8, deck_high), Vector2(2.6, deck_high + 0.8), Vector2(1.6, deck_high + 1.5), Vector2(0.0, deck_high + 1.6)]), 10, true, false)
	var pack_low := deck_high + 0.6
	var pack_high := pack_low + PACK.y
	var pack_back := PACK_AT + 0.5 * PACK.z
	k.place(Vector3(0.0, deck_high + 0.3, PACK_AT))
	k.paint(BATTERY_PAD, 0.9)
	k.box(Vector3(60.0, 0.6, 110.0), 2.0)
	var lengthwise := Basis(Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, -1, 0))
	k.at = Transform3D(lengthwise, Vector3(0.0, 0.5 * (pack_low + pack_high), PACK_AT))
	k.paint(BATTERY, 0.45, 0.2)
	k.box(Vector3(PACK.x, PACK.z, PACK.y), 3.5, 1.5)
	k.paint(BATTERY_LABEL, 0.5)
	k.box(Vector3(PACK.x + 0.4, 96.0, PACK.y + 0.4), 3.6)
	k.paint(BATTERY, 0.45, 0.2)
	k.at = Transform3D(lengthwise, Vector3(0.0, 0.5 * (pack_low + pack_high), PACK_AT - 6.0))
	k.box(Vector3(PACK.x + 0.8, 12.0, PACK.y + 0.8), 3.7)
	for z: float in [-45.0, 25.0]:
		k.place()
		k.paint(STRAP, 0.9)
		var loop := PackedVector3Array()
		var low := DECK_LOW - 0.55
		var high := pack_high + 0.55
		for p in Kit.rounded_rect(Vector2(0.0, 0.5 * (low + high)), Vector2(69.8, high - low), 2.5):
			loop.append(Vector3(p.x, p.y, z))
		k.sweep(loop, Kit.strip(1.0, 20.0), Vector3.BACK, true)
		k.place(Vector3(14.0, high + 1.0, z))
		k.paint(SCREW, 0.4, 0.6)
		k.box(Vector3(10.0, 1.6, 22.0), 1.0, 0.4)

	# The pack's leads at its back: the main lead round to the XT90 pair
	# behind the frame, whose other half the board's pigtail comes up to;
	# the balance lead up to its plug under the back strap.
	var plug := Vector3(8.0, 0.0, 103.0)
	k.paint(CONNECTOR, 0.5)
	k.place(plug + Vector3(0.0, 12.0, 0.0))
	k.box(Vector3(21.0, 22.0, 11.0), 2.0, 0.6)
	k.place(plug + Vector3(0.0, 33.0, 0.0))
	k.box(Vector3(20.0, 20.0, 10.0), 2.0, 0.6)
	k.place()
	for side: float in [-1.0, 1.0]:
		k.paint(WIRE_PLUS if side < 0.0 else WIRE, 0.5)
		var x := 4.5 * side
		k.wire(Kit.smooth(PackedVector3Array([
			Vector3(7.0 * side, pdb_high + 0.8, 4.0), Vector3(3.0 * side, pdb_high + 5.0, 18.0), Vector3(plug.x + x, pdb_high + 7.0, 60.0),
			Vector3(plug.x + x, pdb_high + 8.0, 94.0), Vector3(plug.x + x, -4.0, plug.z), Vector3(plug.x + x, plug.y + 1.5, plug.z),
		]), 3), 2.3, 8)
		k.wire(Kit.smooth(PackedVector3Array([
			Vector3(18.0 + x, pack_low + 18.0, pack_back - 1.0), Vector3(18.0 + x, pack_low + 18.0, pack_back + 8.0), Vector3(14.0 + x, pack_low + 16.0, 92.0),
			Vector3(plug.x + x, plug.y + 49.0, plug.z), Vector3(plug.x + x, plug.y + 43.0, plug.z),
		]), 3), 2.3, 8)
	k.paint(WIRE_PLUS, 0.5)
	k.wire(Kit.smooth(PackedVector3Array([
		Vector3(-20.0, pack_high - 4.0, pack_back - 1.0), Vector3(-20.0, pack_high + 1.0, pack_back + 4.0), Vector3(-20.0, pack_high + 1.8, pack_back - 8.0),
		Vector3(-20.0, pack_high + 1.8, 34.0),
	]), 3), 1.1, 5)
	k.place(Vector3(-20.0, pack_high + 2.5, 28.0))
	k.paint(PLUG, 0.6)
	k.box(Vector3(14.0, 5.0, 6.0), 0.6, 0.3)

	# The flight controller on its damping mount under the deck: two plates
	# and four silicone balls; the case with its arrow, plugs and light.
	var mount_low := top_high
	var mount_high := mount_low + 1.5
	var ball_top := mount_high + 9.5
	k.place(Vector3(0.0, 0.5 * (mount_low + mount_high), FC_AT))
	k.paint(CARBON, 0.38, 0.0, Kit.WEAVE)
	k.box(Vector3(52.0, 1.5, 52.0), 5.0, 0.3)
	k.place(Vector3(0.0, ball_top + 0.75, FC_AT))
	k.box(Vector3(52.0, 1.5, 52.0), 5.0, 0.3)
	for at: Vector2 in [Vector2(20.5, FC_AT - 20.5), Vector2(-20.5, FC_AT - 20.5), Vector2(20.5, FC_AT + 20.5), Vector2(-20.5, FC_AT + 20.5)]:
		k.place(Vector3(at.x, 0.0, at.y))
		k.paint(BALL, 0.75)
		var ball := PackedVector2Array([Vector2(0.0, mount_high - 0.3), Vector2(3.0, mount_high - 0.3), Vector2(3.0, mount_high + 1.2)])
		for s in 9:
			var a := PI * (s + 0.5) / 9.0
			ball.append(Vector2(3.0 + 2.6 * sin(a), 0.5 * (mount_high + ball_top) - 4.0 * cos(a)))
		ball.append_array([Vector2(3.0, ball_top - 1.2), Vector2(3.0, ball_top + 0.3), Vector2(0.0, ball_top + 0.3)])
		k.lathe(ball, 14, true, false)
	var fc_low := ball_top + 1.5
	var fc_high := fc_low + 15.0
	k.place(Vector3(0.0, 0.5 * (fc_low + fc_high), FC_AT))
	k.paint(FC_CASE, 0.4, 0.5)
	k.box(Vector3(38.0, 15.0, 50.0), 3.0, 1.2)
	for z: float in [-23.5, 23.5]:
		k.place(Vector3(0.0, 0.5 * (fc_low + fc_high), FC_AT + z))
		k.paint(FC_END, 0.35, 0.85)
		k.box(Vector3(38.6, 15.4, 3.4), 1.2, 0.6)
	k.place()
	k.paint(MARK, 0.5)
	k.extrude(PackedVector2Array([Vector2(0.0, FC_AT - 14.0), Vector2(6.0, FC_AT - 6.0), Vector2(2.2, FC_AT - 6.0), Vector2(2.2, FC_AT + 8.0),
		Vector2(-2.2, FC_AT + 8.0), Vector2(-2.2, FC_AT - 6.0), Vector2(-6.0, FC_AT - 6.0)]), fc_high, fc_high + 0.25)
	k.paint(PLUG, 0.6)
	for x: float in [-13.0, -6.5, 0.0, 6.5, 13.0]:
		k.place(Vector3(x, fc_low + 6.0, FC_AT + 25.6))
		k.box(Vector3(5.2, 3.6, 1.6), 0.4)
	for z: float in [-12.0, -4.0, 4.0]:
		k.place(Vector3(19.6, fc_low + 6.0, FC_AT + z))
		k.box(Vector3(1.6, 3.6, 6.0), 0.4)
	k.place(Vector3(12.0, fc_high + 0.2, FC_AT + 14.0))
	k.paint(STATUS, 0.4, 0.0, Kit.GLOW)
	k.box(Vector3(3.0, 0.6, 3.0), 0.5)
	# Its leads: the ESCs' signal bundle down through the plate, the GPS's.
	k.place()
	k.paint(WIRE, 0.6)
	k.wire(Kit.smooth(PackedVector3Array([Vector3(6.5, fc_low + 6.0, FC_AT + 26.5), Vector3(5.0, fc_low + 3.0, FC_AT + 30.0), Vector3(2.0, top_high + 4.0, 13.0),
		Vector3(0.0, top_low - 4.0, 14.0), Vector3(0.0, pdb_high + 3.0, 16.0)]), 3), 1.6, 6)

	# The GPS on its folding mast at the tail, its lead down to the
	# controller.
	k.place(Vector3(0.0, top_high + 4.0, MAST_AT))
	k.paint(NYLON, 0.7)
	k.box(Vector3(16.0, 8.0, 18.0), 2.0, 0.6)
	k.place(Vector3(0.0, top_high + 11.0, MAST_AT), Vector3.RIGHT)
	k.paint(ALUMINIUM, 0.35, 0.85)
	k.lathe(PackedVector2Array([Vector2(0.0, -7.5), Vector2(5.5, -7.5), Vector2(5.5, 7.5), Vector2(0.0, 7.5)]), 16)
	k.lathe(PackedVector2Array([Vector2(0.0, -8.5), Vector2(2.6, -8.5), Vector2(2.6, 8.5), Vector2(0.0, 8.5)]), 8)
	k.place(Vector3(0.0, 0.0, MAST_AT))
	k.paint(CARBON, 0.35)
	k.lathe(PackedVector2Array([Vector2(0.0, top_high + 13.0), Vector2(5.0, top_high + 13.0), Vector2(5.0, MAST_TOP), Vector2(0.0, MAST_TOP)]), 16)
	k.paint(NYLON, 0.7)
	k.lathe(PackedVector2Array([Vector2(0.0, MAST_TOP - 6.0), Vector2(6.5, MAST_TOP - 6.0), Vector2(6.5, MAST_TOP), Vector2(15.0, MAST_TOP), Vector2(15.0, MAST_TOP + 2.0), Vector2(0.0, MAST_TOP + 2.0)]), 24)
	k.paint(GPS, 0.45, 0.1)
	k.lathe(PackedVector2Array([Vector2(0.0, MAST_TOP + 2.0), Vector2(30.0, MAST_TOP + 2.0), Vector2(30.0, MAST_TOP + 8.0), Vector2(28.0, MAST_TOP + 12.0),
		Vector2(20.0, MAST_TOP + 15.5), Vector2(10.0, MAST_TOP + 17.0), Vector2(0.0, MAST_TOP + 17.3)]), 40, true, false)
	k.place()
	k.paint(MARK, 0.5)
	k.extrude(PackedVector2Array([Vector2(0.0, MAST_AT - 9.0), Vector2(5.0, MAST_AT - 2.0), Vector2(1.8, MAST_AT - 2.0), Vector2(1.8, MAST_AT + 6.0),
		Vector2(-1.8, MAST_AT + 6.0), Vector2(-1.8, MAST_AT - 2.0), Vector2(-5.0, MAST_AT - 2.0)]), MAST_TOP + 17.0, MAST_TOP + 17.55)
	k.place(Vector3(0.0, MAST_TOP + 16.3, MAST_AT + 13.0))
	k.paint(STATUS, 0.4, 0.0, Kit.GLOW)
	k.box(Vector3(4.0, 1.0, 2.5), 0.5)
	k.place()
	k.paint(WIRE, 0.6)
	k.wire(Kit.smooth(PackedVector3Array([Vector3(6.8, MAST_TOP - 2.0, MAST_AT), Vector3(6.8, top_high + 20.0, MAST_AT), Vector3(6.5, top_high + 12.0, MAST_AT - 12.0),
		Vector3(4.0, fc_low + 4.0, 40.0), Vector3(2.0, fc_low + 9.0, FC_AT + 26.0)]), 3), 1.3, 6)

	# The safety switch and the buzzer at the front, under the deck.
	k.place(Vector3(-14.0, 0.0, -60.0))
	k.paint(NYLON, 0.6)
	k.lathe(PackedVector2Array([Vector2(0.0, top_high), Vector2(6.5, top_high), Vector2(6.5, top_high + 7.0), Vector2(5.5, top_high + 8.0), Vector2(0.0, top_high + 8.0)]), 20)
	k.paint(SAFETY, 0.4, 0.0, Kit.GLOW)
	k.lathe(PackedVector2Array([Vector2(0.0, top_high + 8.0), Vector2(4.0, top_high + 8.0), Vector2(4.0, top_high + 10.0), Vector2(3.0, top_high + 10.8), Vector2(0.0, top_high + 10.8)]), 16)
	k.place(Vector3(14.0, 0.0, -60.0))
	k.paint(NYLON, 0.6)
	k.lathe(PackedVector2Array([Vector2(0.0, top_high), Vector2(6.0, top_high), Vector2(6.0, top_high + 8.0), Vector2(1.5, top_high + 8.0), Vector2(1.5, top_high + 6.5), Vector2(0.0, top_high + 6.5)]), 20)

	# The telemetry radio on the left rear arm's root, its rubber duck
	# leaning out; the receiver on the right one, two antennae in a V.
	var left := Transform3D(Basis(Vector3.UP, atan2(-0.866, -0.5)), Vector3.ZERO)
	var right := Transform3D(Basis(Vector3.UP, atan2(-0.866, 0.5)), Vector3.ZERO)
	k.at = left * Transform3D(Basis.IDENTITY, Vector3(62.0, top_high + 5.5, 0.0))
	k.paint(RADIO, 0.45, 0.4)
	k.box(Vector3(44.0, 11.0, 22.0), 2.0, 0.6)
	k.at = left * Transform3D(Basis.IDENTITY, Vector3(62.0, top_high + 11.1, 0.0))
	k.paint(FC_END, 0.4, 0.8)
	k.box(Vector3(34.0, 0.3, 16.0), 1.0)
	k.at = left * Transform3D(Basis.IDENTITY, Vector3(48.0, top_high + 11.4, 6.0))
	k.paint(LIGHT_FRONT, 0.4, 0.0, Kit.GLOW)
	k.box(Vector3(2.0, 0.5, 2.0), 0.3)
	k.at = left * Transform3D(Basis(Vector3.BACK, -0.5 * PI), Vector3(84.0, top_high + 5.5, 0.0))
	k.paint(GOLD, 0.3, 0.9)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(3.2, 0.0), Vector2(3.2, 6.0), Vector2(0.0, 6.0)]), 6)
	var leans := Vector3(sin(deg_to_rad(28.0)), cos(deg_to_rad(28.0)), 0.0)
	k.place(Vector3(91.0, top_high + 5.5, 0.0), leans)
	k.at = left * k.at
	k.paint(ANTENNA, 0.6)
	k.lathe(PackedVector2Array([Vector2(0.0, -4.0), Vector2(4.5, -4.0), Vector2(4.5, 12.0), Vector2(3.8, 15.0), Vector2(3.8, 70.0), Vector2(3.0, 80.0), Vector2(0.0, 82.0)]), 14, false, false)
	k.at = right * Transform3D(Basis.IDENTITY, Vector3(62.0, top_high + 5.0, 0.0))
	k.paint(RADIO, 0.45, 0.2)
	k.box(Vector3(38.0, 10.0, 24.0), 2.0, 0.6)
	k.at = right * Transform3D(Basis.IDENTITY, Vector3(58.0, top_high + 10.1, 0.0))
	k.paint(ARM_FRONT, 0.5)
	k.box(Vector3(22.0, 0.3, 18.0), 1.0)
	k.at = right * Transform3D(Basis.IDENTITY, Vector3(73.0, top_high + 10.4, -7.0))
	k.paint(LIGHT_FRONT, 0.4, 0.0, Kit.GLOW)
	k.box(Vector3(2.0, 0.5, 2.0), 0.3)
	k.at = right * Transform3D(Basis.IDENTITY, Vector3(84.0, top_high + 5.0, 0.0))
	k.paint(NYLON, 0.7)
	k.box(Vector3(8.0, 10.0, 14.0), 1.5, 0.4)
	for side: float in [-1.0, 1.0]:
		var out := Vector3(0.45, 0.8, 0.55 * side).normalized()
		k.place(Vector3(84.0, top_high + 9.0, 3.0 * side), out)
		k.at = right * k.at
		k.paint(ANTENNA_TUBE, 0.5)
		k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(1.9, 0.0), Vector2(1.9, 52.0), Vector2(1.2, 54.0), Vector2(0.0, 54.0)]), 8)
		k.at = right
		k.paint(ANTENNA, 0.6)
		k.wire(PackedVector3Array([Vector3(80.0, top_high + 5.0, 3.0 * side), Vector3(84.0, top_high + 9.0, 3.0 * side) + out * 20.0]), 0.9, 5)

	# The FPV camera between the plates at the nose, in two side plates.
	var tilt := deg_to_rad(LENS_TILT)
	var looks := Vector3(0.0, sin(tilt), -cos(tilt))
	var cam_at := Vector3(0.0, bottom_high + 10.5, -84.0)
	for side: float in [-1.0, 1.0]:
		k.paint(ALUMINIUM, 0.35, 0.85)
		_upright(k, Transform3D.IDENTITY, Vector2(11.5 * side, 0.0), Vector2(11.5 * side, 1.0),
			Kit.grown(Kit.grown(PackedVector2Array([Vector2(-94.0, bottom_high), Vector2(-74.0, bottom_high), Vector2(-74.0, bottom_high + 8.0), Vector2(-84.0, bottom_high + 20.0), Vector2(-94.0, bottom_high + 14.0)]), -2.0), 2.0), 2.0, 0.3)
		k.place(Vector3(13.0 * side, cam_at.y, cam_at.z), Vector3(side, 0.0, 0.0))
		k.paint(SCREW, 0.35, 0.9)
		k.lathe(PackedVector2Array([Vector2(0.0, -1.0), Vector2(2.6, -1.0), Vector2(2.4, 0.4), Vector2(0.0, 0.6)]), 10, true, false)
	k.at = Transform3D(Basis(Vector3.RIGHT, tilt), cam_at)
	k.paint(CAMERA, 0.35, 0.3)
	k.box(Vector3(19.0, 19.0, 19.0), 2.0, 0.6)
	var lens := cam_at + looks * 9.5
	k.place(lens, looks)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(7.0, 0.0), Vector2(7.0, 5.0), Vector2(6.0, 5.6), Vector2(6.0, 8.0), Vector2(0.0, 8.0)]), 24)
	k.paint(SCREW, 0.3, 0.6)
	k.lathe(PackedVector2Array([Vector2(5.0, 7.5), Vector2(6.5, 7.5), Vector2(6.5, 9.0), Vector2(5.0, 9.0)]), 24)
	k.paint(GLASS, 0.05, 0.7)
	k.lathe(PackedVector2Array([Vector2(0.0, 7.8), Vector2(5.0, 7.8), Vector2(4.5, 8.5), Vector2(3.0, 9.1), Vector2(0.0, 9.3)]), 20, true, false)
	k.place()
	k.paint(WIRE, 0.6)
	k.wire(Kit.smooth(PackedVector3Array([cam_at + Vector3(0.0, -3.0, 10.0), Vector3(0.0, bottom_high + 6.0, -66.0), Vector3(-4.0, pdb_high + 3.0, -30.0), Vector3(-10.0, pdb_high + 1.0, -16.0)]), 3), 1.0, 5)

	# Underneath: the video transmitter at the back with its antenna
	# leaning back, and the tow release at the sim's hook: a 9 g servo
	# pushing a gate pin through the throat of an aluminium hook.
	k.place(Vector3(0.0, bottom_low - 4.0, 62.0))
	k.paint(ALUMINIUM, 0.4, 0.7)
	k.box(Vector3(24.0, 7.0, 30.0), 1.5, 0.5)
	for x: float in [-8.0, -4.0, 0.0, 4.0, 8.0]:
		k.place(Vector3(x, bottom_low - 8.5, 60.0))
		k.box(Vector3(1.2, 2.5, 22.0), 0.3)
	var back := Vector3(0.0, -0.55, 0.835).normalized()
	k.place(Vector3(0.0, bottom_low - 4.0, 77.0), back)
	k.paint(GOLD, 0.3, 0.9)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(3.2, 0.0), Vector2(3.2, 7.0), Vector2(0.0, 7.0)]), 6)
	k.paint(ANTENNA, 0.6)
	k.lathe(PackedVector2Array([Vector2(0.0, 6.0), Vector2(2.4, 6.0), Vector2(2.4, 30.0), Vector2(8.0, 31.5), Vector2(11.0, 34.5), Vector2(10.0, 37.5), Vector2(5.0, 39.0), Vector2(0.0, 39.3)]), 18, true, false)
	k.place(Vector3(-1.0, bottom_low - 3.0, 0.0))
	k.paint(NYLON, 0.7)
	k.box(Vector3(34.0, 6.0, 28.0), 2.0, 0.6)
	k.place(Vector3(-13.0, bottom_low - 6.0 - 11.5, -1.0))
	k.paint(SERVO, 0.5)
	k.box(Vector3(12.5, 23.0, 22.5), 0.8, 0.4)
	k.place(Vector3(-13.0, bottom_low - 9.0, -1.0))
	k.box(Vector3(12.5, 2.5, 32.5), 0.8, 0.3)
	k.place(Vector3(-6.0, bottom_low - 13.0, -6.0), Vector3.RIGHT)
	k.paint(HORN, 0.6)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(3.0, 0.0), Vector2(3.0, 2.5), Vector2(0.0, 2.5)]), 12)
	k.at = Transform3D(Basis.IDENTITY, Vector3(-4.5, bottom_low - 13.0, -1.5))
	k.box(Vector3(1.6, 3.0, 12.0), 0.6)
	k.place()
	k.paint(SHAFT, 0.3, 0.9)
	var hook_y := tow_hook.y * 1000.0
	k.wire(PackedVector3Array([Vector3(-4.5, bottom_low - 13.0, 3.5), Vector3(-1.5, bottom_low - 13.0, 3.5), Vector3(0.0, bottom_low - 11.0, 0.0)]), 0.6, 5)
	k.wire(PackedVector3Array([Vector3(0.0, bottom_low - 10.0, 0.0), Vector3(0.0, hook_y - 1.6, 0.0)]), 1.0, 8)
	var hook := Kit.joined([
		Kit.rounded_rect(Vector2(4.75, 0.5 * (bottom_low - 6.0 + hook_y)), Vector2(7.0, bottom_low - 6.0 - hook_y), 1.0),
		Kit.circle(Vector2(0.0, hook_y), 6.5, 32),
		Kit.rounded_rect(Vector2(-4.75, hook_y + 3.0), Vector2(3.5, 6.5), 1.0),
	])
	hook = Kit.without(hook, Kit.circle(Vector2(0.0, hook_y), 2.2, 16))
	hook = Kit.without(hook, Kit.slot(Vector2(0.0, hook_y), Vector2(0.0, bottom_low - 9.0), 1.25, 4))
	for side: float in [-1.0, 1.0]:
		k.paint(ALUMINIUM, 0.35, 0.85)
		_upright(k, Transform3D.IDENTITY, Vector2(2.6 * side, 0.0), Vector2(2.6 * side, 1.0), hook, 2.4, 0.3)
	k.place(Vector3(0.0, 0.5 * (bottom_low - 6.0) + 0.5 * hook_y + 6.0, 4.75), Vector3.RIGHT)
	k.paint(SCREW, 0.35, 0.9)
	k.lathe(PackedVector2Array([Vector2(0.0, -4.0), Vector2(1.4, -4.0), Vector2(1.4, 4.0), Vector2(0.0, 4.0)]), 8)

	# What turns: the bell with its open top (the windings show through it
	# and under its rim), a red band, the shaft, the washer and the prop
	# nut, about the prop's middle. (Six are drawn, each its own draw call:
	# its rounds have as few sides as still look round from where the
	# craft is watched.)
	var bell := Kit.new()
	var seat := -PROP_HUB
	var bell_low := ARM_TOP + 4.3 - hub
	bell.paint(MOTOR_BELL, 0.32, 0.85)
	bell.lathe(PackedVector2Array([
		Vector2(BELL_RADIUS - 1.2, bell_low), Vector2(BELL_RADIUS, bell_low), Vector2(BELL_RADIUS, seat - 3.6),
		Vector2(BELL_RADIUS - 0.7, seat - 2.4), Vector2(BELL_RADIUS - 1.2, seat - 2.4),
	]), 20)
	bell.paint(MOTOR_BAND, 0.3, 0.8)
	bell.lathe(PackedVector2Array([Vector2(BELL_RADIUS - 0.2, bell_low + 7.0), Vector2(BELL_RADIUS + 0.25, bell_low + 7.0), Vector2(BELL_RADIUS + 0.25, bell_low + 11.0), Vector2(BELL_RADIUS - 0.2, bell_low + 11.0)]), 20)
	var openings: Array = []
	for s in 6:
		var opening := PackedVector2Array()
		for step in 4:
			opening.append(Vector2.from_angle(TAU * s / 6.0 + deg_to_rad(-20.0 + 13.33 * step)) * 17.0)
		for step in 3:
			opening.append(Vector2.from_angle(TAU * s / 6.0 + deg_to_rad(16.0 - 16.0 * step)) * 9.5)
		openings.append(opening)
	bell.paint(MOTOR_BELL, 0.32, 0.85)
	bell.extrude(Kit.circle(Vector2.ZERO, BELL_RADIUS - 0.6, 20), seat - 2.8, seat - 1.0, 0.0, openings)
	bell.lathe(PackedVector2Array([Vector2(0.0, seat - 3.0), Vector2(8.0, seat - 3.0), Vector2(8.0, seat - 0.6), Vector2(7.2, seat), Vector2(0.0, seat)]), 14)
	bell.paint(SHAFT, 0.3, 0.9)
	bell.lathe(PackedVector2Array([Vector2(0.0, bell_low + 2.0), Vector2(3.0, bell_low + 2.0), Vector2(3.0, -seat + 7.5), Vector2(0.0, -seat + 7.5)]), 10)
	bell.lathe(PackedVector2Array([Vector2(0.0, -seat), Vector2(7.5, -seat), Vector2(7.5, -seat + 0.8), Vector2(0.0, -seat + 0.8)]), 12)
	bell.lathe(PackedVector2Array([Vector2(0.0, -seat + 0.8), Vector2(6.4, -seat + 0.8), Vector2(6.4, -seat + 5.0), Vector2(0.0, -seat + 5.0)]), 6)
	bell.lathe(PackedVector2Array([Vector2(0.0, -seat + 5.0), Vector2(5.0, -seat + 5.0), Vector2(4.6, -seat + 6.4), Vector2(3.0, -seat + 7.3), Vector2(0.0, -seat + 7.7)]), 10, true, false)

	# The props: 1045 two-blades, broadest at two fifths of the radius,
	# round-tipped, pitched for 4.5 inches a turn out where that is not
	# too steep to mould.
	var props: Array[ArrayMesh] = []
	var triangles := k.triangles() + layout.size() * bell.triangles()
	for lead: float in [1.0, -1.0]:
		var prop := Kit.new()
		prop.lathe(PackedVector2Array([Vector2(0.0, seat), Vector2(HUB_RADIUS - 0.5, seat), Vector2(HUB_RADIUS, seat + 0.7),
			Vector2(HUB_RADIUS, -seat - 0.7), Vector2(HUB_RADIUS - 0.5, -seat), Vector2(0.0, -seat)]), 24)
		for b in 2:
			prop.at = Transform3D(Basis(Vector3.UP, PI * b), Vector3.ZERO)
			prop.blade(7.5, radius,
				[[7.5, 12.0], [16.0, 17.0], [30.0, 21.5], [48.0, 23.0], [65.0, 21.5], [85.0, 18.0], [103.0, 14.0], [116.0, 10.5], [radius - 3.0, 7.0], [radius - 0.8, 4.0], [radius, 1.5]],
				[[7.5, 30.0], [20.0, 30.0], [35.0, 26.0], [50.0, 20.0], [70.0, 14.5], [90.0, 11.5], [110.0, 9.3], [radius, 8.0]],
				[[7.5, 0.0], [45.0, -1.5], [95.0, 0.5], [radius, 4.0]], lead)
		props.append(prop.mesh())
		triangles += (layout.size() >> 1) * prop.triangles()

	return {
		"body": k.mesh(true),
		"bell": bell.mesh(),
		# Clockwise seen from above first, as the layout's +1.
		"props": props,
		"front": PROP_FRONT,
		"rear": PROP_REAR,
		"camera_at": (lens + looks * 9.3) * 0.001,
		"camera_tilt": LENS_TILT,
		"triangles": triangles,
	}


## One arm in its own `frame` (+X out to the motor at `reach`): the top
## face with its slots, the motor pad and its skirt; the two side walls
## with their truss openings; the diagonal ribs inside; the ESC zip-tied
## under it with its leads; the LED strips; the leg with its foot.
static func _arm(k: Kit, frame: Transform3D, front: bool, reach: float, floor_y: float, pdb_high: float) -> void:
	var flange_low := ARM_TOP - FLANGE
	var tip := reach - PAD + 2.5
	var knee_low := ARM_TOP - ARM_DEEP
	var tip_low := ARM_TOP - TIP_DEEP
	var top := Kit.filleted(Kit.joined([
		Kit.rounded_rect(Vector2(0.5 * (ARM_ROOT + ARM_KNEE), 0.0), Vector2(ARM_KNEE - ARM_ROOT + 2.0, ARM_WIDE), 2.0),
		PackedVector2Array([Vector2(ARM_KNEE - 2.0, -0.5 * ARM_WIDE), Vector2(tip, -0.5 * ARM_NARROW), Vector2(tip, 0.5 * ARM_NARROW), Vector2(ARM_KNEE - 2.0, 0.5 * ARM_WIDE)]),
		Kit.circle(Vector2(reach, 0.0), PAD, 48),
	]), 5.0)
	var holes: Array = [
		Kit.slot(Vector2(125.0, 0.0), Vector2(160.0, 0.0), 3.5, 6),
		Kit.slot(Vector2(182.0, 0.0), Vector2(222.0, 0.0), 3.0, 6),
		Kit.circle(Vector2(reach, 0.0), 4.5, 16),
	]
	for at: Vector2 in [Vector2(60.0, -10.0), Vector2(60.0, 10.0), Vector2(88.0, -10.0), Vector2(88.0, 10.0)]:
		holes.append(Kit.circle(at, 1.6, 8))
	for s in 4:
		holes.append(Kit.circle(Vector2(reach, 0.0) + Vector2.from_angle(0.25 * PI + 0.5 * PI * s) * 12.5, 1.6, 8))
	var colour := ARM_FRONT if front else ARM
	k.at = frame
	k.paint(colour, 0.45)
	k.extrude(top, flange_low, ARM_TOP, 0.6, holes)
	# The pad's skirt down to the arm's tip depth, the motor's screws in it.
	k.at = frame * Transform3D(Basis.IDENTITY, Vector3(reach, 0.0, 0.0))
	k.lathe(PackedVector2Array([Vector2(PAD - 2.0, tip_low), Vector2(PAD, tip_low), Vector2(PAD, flange_low + 0.5), Vector2(PAD - 2.0, flange_low + 0.5)]), 48)
	k.paint(SCREW, 0.35, 0.9)
	for s in 4:
		var at := Vector2.from_angle(0.25 * PI + 0.5 * PI * s) * 12.5
		k.at = frame * Transform3D(Basis.IDENTITY, Vector3(reach + at.x, 0.0, at.y))
		k.lathe(PackedVector2Array([Vector2(0.0, flange_low - 1.8), Vector2(2.7, flange_low - 1.8), Vector2(2.7, flange_low), Vector2(0.0, flange_low)]), 8)
	# The walls: straight between the plates, tapering out to the pad.
	k.paint(colour, 0.45)
	var knee_half := 0.5 * ARM_WIDE - 1.0
	var tip_half := lerpf(0.5 * ARM_WIDE, 0.5 * ARM_NARROW, (tip - ARM_KNEE) / (reach - PAD - ARM_KNEE)) - 1.0
	var length := Vector2(tip - ARM_KNEE, tip_half - knee_half).length()
	var bend := ARM_KNEE + 0.9 * (tip - ARM_KNEE)
	for side: float in [-1.0, 1.0]:
		_upright(k, frame, Vector2(ARM_ROOT, knee_half * side), Vector2(ARM_KNEE, knee_half * side),
			PackedVector2Array([Vector2(0.0, ARM_TOP - 0.5), Vector2(ARM_KNEE - ARM_ROOT, ARM_TOP - 0.5), Vector2(ARM_KNEE - ARM_ROOT, knee_low), Vector2(0.0, knee_low)]), 2.0, 0.3)
		var wall := PackedVector2Array([Vector2(0.0, ARM_TOP - 0.5), Vector2(length, ARM_TOP - 0.5), Vector2(length, tip_low), Vector2(bend - ARM_KNEE, tip_low), Vector2(0.0, knee_low)])
		var truss: Array = []
		var cells := 5
		var step := (length - 24.0) / cells
		var chord_top := flange_low - 3.2
		var bottom := func(s: float) -> float: return _low(ARM_KNEE + s) + 3.0
		for c in cells:
			var b0 := 10.0 + c * step
			var up := PackedVector2Array([Vector2(b0, bottom.call(b0)), Vector2(b0 + step, bottom.call(b0 + step)), Vector2(b0 + 0.5 * step, chord_top)])
			truss.append(Kit.grown(up, -1.7))
			if c < cells - 1:
				var down := PackedVector2Array([Vector2(b0 + 0.5 * step, chord_top), Vector2(b0 + 1.5 * step, chord_top), Vector2(b0 + step, bottom.call(b0 + step))])
				truss.append(Kit.grown(down, -1.7))
		_upright(k, frame, Vector2(ARM_KNEE, knee_half * side), Vector2(tip, tip_half * side), wall, 2.0, 0.3, truss)
	# Diagonal ribs inside, in their upper half, zigzag between the walls.
	var ribs := [108.0, 138.0, 168.0, 198.0, 228.0]
	for r in ribs.size() - 1:
		var x0: float = ribs[r]
		var x1: float = ribs[r + 1]
		var z0 := (_half(x0) - 2.4) * (1.0 if r % 2 == 0 else -1.0)
		var z1 := -(_half(x1) - 2.4) * (1.0 if r % 2 == 0 else -1.0)
		var run := Vector2(x1 - x0, z1 - z0).length()
		_upright(k, frame, Vector2(x0, z0), Vector2(x1, z1),
			PackedVector2Array([Vector2(0.0, ARM_TOP - 0.5), Vector2(run, ARM_TOP - 0.5), Vector2(run, ARM_TOP - 0.5 - 0.45 * (ARM_TOP - _low(x1))), Vector2(0.0, ARM_TOP - 0.5 - 0.45 * (ARM_TOP - _low(x0)))]), 1.6)

	# The ESC under the arm, sloped with it, in blue heat-shrink; two zip
	# ties round it and the arm.
	var slope := atan2(_low(160.0) - _low(114.0), 46.0)
	var esc_mid := Vector3(137.0, _low(137.0) - 4.3, 0.0)
	var esc_turn := Basis(Vector3.BACK, slope)
	k.at = frame * Transform3D(esc_turn, esc_mid)
	k.paint(ESC, 0.55)
	k.box(Vector3(46.0, 8.0, 20.0), 2.5, 1.2)
	k.at = frame * Transform3D(esc_turn, esc_mid + Vector3(0.0, -4.05, 3.0))
	k.paint(MARK, 0.6)
	k.box(Vector3(20.0, 0.2, 9.0), 0.5)
	for x: float in [124.0, 150.0]:
		k.at = frame
		k.paint(NYLON, 0.6)
		var loop := PackedVector3Array()
		var low := _low(x) - 8.6 - 0.45
		var high := ARM_TOP + 0.45
		for p in Kit.rounded_rect(Vector2(0.0, 0.5 * (low + high)), Vector2(2.0 * _half(x) + 0.9, high - low), 1.8):
			loop.append(Vector3(x, p.y, p.x))
		k.sweep(loop, Kit.strip(0.9, 3.6), Vector3.RIGHT, true)
		k.at = frame * Transform3D(Basis.IDENTITY, Vector3(x, high + 1.0, _half(x) - 1.0))
		k.box(Vector3(4.6, 2.2, 4.4), 0.6)
	# Its leads: power up into the arm's hollow and in to the board; the
	# signal lead alongside; the three motor leads from bullet plugs at its
	# outer end, up the hollow to the motor.
	var inner := esc_mid + esc_turn * Vector3(-23.0, 0.0, 0.0)
	var outer := esc_mid + esc_turn * Vector3(23.0, 0.0, 0.0)
	k.at = frame
	for side: float in [-1.0, 1.0]:
		k.paint(WIRE_PLUS if side < 0.0 else WIRE, 0.5)
		k.wire(Kit.smooth(PackedVector3Array([inner + Vector3(1.0, 0.0, 4.0 * side), inner + Vector3(-6.0, 1.5, 4.0 * side), Vector3(102.0, _low(102.0) + 4.0, 4.5 * side),
			Vector3(80.0, -15.0, 4.5 * side), Vector3(50.0, -14.0, 4.0 * side), Vector3(29.0, pdb_high + 1.3, 4.0 * side)]), 3), 1.3, 6)
	k.paint(WIRE_SIGNAL, 0.6)
	k.wire(Kit.smooth(PackedVector3Array([inner + Vector3(1.0, 1.0, -8.0), inner + Vector3(-5.0, 3.0, -8.0), Vector3(100.0, -18.0, -10.0), Vector3(60.0, -10.0, -9.0), Vector3(40.0, -6.0, -6.0)]), 3), 0.55, 5)
	for w in 3:
		var z := (w - 1) * 2.7
		k.paint(GOLD, 0.3, 0.9)
		k.at = frame * Transform3D(Basis(Vector3.BACK, slope - 0.5 * PI), outer + Vector3(1.0, 0.0, z))
		k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(1.6, 0.0), Vector2(1.6, 7.0), Vector2(0.0, 7.0)]), 8)
		k.at = frame
		k.paint(WIRE, 0.5)
		k.wire(Kit.smooth(PackedVector3Array([outer + Vector3(8.0, 0.0, z), outer + Vector3(14.0, 2.5, z), Vector3(182.0, _low(182.0) + 4.0, z),
			Vector3(238.0, -11.0, z), Vector3(reach - 14.0, -7.5, z)]), 3), 1.15, 6)

	# The LED strips on the walls' outer faces near the tip.
	var light := LIGHT_FRONT if front else LIGHT_REAR
	var taper := atan2(tip_half - knee_half, tip - ARM_KNEE)
	for side: float in [-1.0, 1.0]:
		var x := 234.0
		var mid_y := 0.5 * (flange_low - 1.0 + _low(x) + 1.0)
		var turn := Basis(Vector3.UP, -taper * side)
		k.at = frame * Transform3D(turn, Vector3(x, mid_y, (_half(x) + 0.5) * side))
		k.paint(LED_STRIP, 0.6)
		k.box(Vector3(36.0, 6.5, 1.0), 0.5)
		k.paint(light, 0.4, 0.0, Kit.GLOW)
		for s in 6:
			k.at = frame * Transform3D(turn, Vector3(x - 14.0 + 5.6 * s, mid_y, (_half(x) + 1.2) * side))
			k.box(Vector3(4.6, 4.2, 0.8), 0.4)

	# The leg under the arm, a clamp round the arm, a rubber foot.
	var leg := FEET_IN * reach
	k.at = frame * Transform3D(Basis.IDENTITY, Vector3(leg, _low(leg) + 1.5, 0.0))
	k.paint(NYLON, 0.65)
	k.box(Vector3(22.0, 9.0, 2.0 * _half(leg) + 5.0), 2.5, 0.8)
	k.at = frame * Transform3D(Basis.IDENTITY, Vector3(leg, 0.0, 0.0))
	k.lathe(PackedVector2Array([Vector2(0.0, _low(leg) - 9.0), Vector2(7.5, _low(leg) - 9.0), Vector2(7.5, _low(leg) - 3.0), Vector2(0.0, _low(leg) - 3.0)]), 16)
	k.paint(CARBON, 0.35)
	k.lathe(PackedVector2Array([Vector2(0.0, floor_y + 15.0), Vector2(5.0, floor_y + 15.0), Vector2(5.0, _low(leg) - 8.0), Vector2(0.0, _low(leg) - 8.0)]), 16)
	k.paint(RUBBER, 0.85)
	var foot := PackedVector2Array([Vector2(0.0, floor_y)])
	for s in 8:
		var a := 0.5 * PI * (s + 1) / 8.0
		foot.append(Vector2(9.0 * sin(a), floor_y + 9.0 - 9.0 * cos(a)))
	foot.append_array([Vector2(9.0, floor_y + 11.0), Vector2(6.5, floor_y + 18.0), Vector2(0.0, floor_y + 18.0)])
	k.lathe(foot, 20, false, false)


## The arm's underside, out at `x` from the middle.
static func _low(x: float) -> float:
	return ARM_TOP - ARM_DEEP + (ARM_DEEP - TIP_DEEP) * clampf((x - ARM_KNEE) / 145.0, 0.0, 1.0)


## Half the arm's width at `x`.
static func _half(x: float) -> float:
	return lerpf(0.5 * ARM_WIDE, 0.5 * ARM_NARROW, clampf((x - ARM_KNEE) / (275.0 - PAD - ARM_KNEE), 0.0, 1.0))


## `at` (x, z) in `frame`, in the craft's own (x, z).
static func _flat(frame: Transform3D, at: Vector2) -> Vector2:
	var p := frame * Vector3(at.x, 0.0, at.y)
	return Vector2(p.x, p.z)


## A plate standing on edge in `frame`: `outline` (along, up), along the
## line from `a` to `b` (x, z), `thick` across it.
static func _upright(k: Kit, frame: Transform3D, a: Vector2, b: Vector2, outline: PackedVector2Array, thick: float, bevel := 0.0, holes: Array = []) -> void:
	var d := Vector3(b.x - a.x, 0.0, b.y - a.y).normalized()
	k.at = frame * Transform3D(Basis(d, Vector3.UP.cross(d), Vector3.UP), Vector3(a.x, 0.0, a.y))
	k.extrude(outline, -0.5 * thick, 0.5 * thick, bevel, holes)
