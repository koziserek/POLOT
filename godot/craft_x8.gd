extends RefCounted
## The X8 as it is drawn: a 14 kg coaxial octocopter of the professional
## heavy-lift kind (the class of Acecore's Noa, Tarot's X8 and the like, from
## memory; no one maker's design): a carbon centre frame of two plates under
## a white avionics dome, four 35 mm carbon arms that fold down at a hinge by
## the frame, at each arm's end a coaxial mount with one motor on top and one
## hung under it turning the other way, 15x5 two-bladed carbon props, two
## 6S 16 Ah packs under the frame on a tray between the payload rails, a
## three-axis gimbal with a mirrorless camera at the rails' front, a servo
## tow release under the middle, two GPS masts, four splayed legs with skid
## feet, the video link's antennae on the rear legs, navigation lights and a
## strobe. Made here from measures (millimetres) with craft_kit.gd;
## drone_model.gd puts it together.
##
## From the sim (crates/core/src/airframe.rs, `x8()`): the eight rotors'
## places (arms 424 mm from the middle on the diagonals, the upper rotors
## 70 mm over the arm's axis and the lower ones 70 mm under it), their
## turning, the prop's radius (190 mm), the feet (under the arms at 0.8 of
## their reach, the sim's contact balls of 80 mm standing it 360 mm over the
## ground: the feet's rubber touches there) and the tow hook (150 mm under
## the middle: the hook's throat is there). Everything else is from memory
## of the class: 3 mm plates 270 mm across, 42 mm between them; 52 mm
## (5212-size) motors of 63 mm bell; packs 195 x 76 x 63; 20 mm payload
## rails 190 mm apart; a camera of 112 x 70 x 64 with a 90 mm lens. Nothing
## reaches into a prop's disc: the frame stays inside 234 mm of the middle at
## the props' heights, the legs cross the lower discs' height 40 mm inside
## them.
##
## Made: body 1 mesh, 86,000 triangles (80,000 vertices, with LODs); the
## upper and the lower bell (1,140 triangles each) and a prop for each way
## of turning (600) on every rotor: 101,000 triangles in all. Draw calls:
## 1 body + 8 bells + 8 props + 8 discs = 25, one material for body and
## bells. (The counts are printed by tools/preview_craft_x8.gd.)
##
## Colours: carbon; dark titanium-grey anodised hinges, clamps and mounts;
## red locking collars; a white dome with an orange band; black motors with
## a silver band; orange front props, black rear ones (the game's way to tell
## the nose). Lights: red on the front left arm, green on the front right,
## white on the rear two, a white strobe on the dome, a blue status light.
##
## What moves: the props with their motors' bells, eight of them, as on the
## other drawn craft (`_assemble`'s spinning and blur). The lower motors hang
## upside down, so their bell is the upper one mirrored: `bell_lower`.
## Integration in drone_model.gd:
##
##     const X8 := preload("res://craft_x8.gd")
##
##     ## The X8.
##     func setup_x8(layout: PackedVector4Array, prop_radius: float, stance: float, hook: Vector3) -> void:
##         _assemble(X8.build(layout, prop_radius, stance, hook), layout, prop_radius)
##
## and in `_assemble`, the bell line becomes
##
##         _add(made["bell_lower"] if layout[i].y < 0.0 and made.has("bell_lower") else made["bell"], Vector3.ZERO, Kit.paint_material())
##
## and in main.gd `build_model`, before the `else`:
##
##     elif craft.get_airframe() == "x8":
##         built.setup_x8(craft.get_rotor_layout(), craft.get_prop_radius(), craft.get_stance(), craft.get_tow_hook())

const Kit := preload("res://craft_kit.gd")

# Colours (sRGB): change them here.
const CARBON := Color(0.035, 0.036, 0.04)
const ANODISED := Color(0.13, 0.135, 0.15)
const LOCK := Color(0.62, 0.05, 0.04)
const SCREW := Color(0.55, 0.56, 0.58)
const STANDOFF := Color(0.10, 0.10, 0.11)
const DOME := Color(0.86, 0.87, 0.88)
const DOME_BAND := Color(0.95, 0.42, 0.06)
const GASKET := Color(0.05, 0.05, 0.055)
const MOTOR_BASE := Color(0.09, 0.09, 0.10)
const MOTOR_BELL := Color(0.06, 0.06, 0.07)
const BELL_BAND := Color(0.62, 0.63, 0.66)
const MOTOR_WINDING := Color(0.72, 0.38, 0.16)
const SHAFT := Color(0.70, 0.71, 0.73)
const ESC := Color(0.12, 0.12, 0.13)
const HEAT_SINK := Color(0.42, 0.43, 0.46)
const WIRE := Color(0.03, 0.03, 0.03)
const WIRE_PLUS := Color(0.70, 0.05, 0.04)
const CONNECTOR := Color(0.93, 0.70, 0.08)
const BALANCE := Color(0.90, 0.90, 0.88)
const BATTERY := Color(0.07, 0.07, 0.08)
const BATTERY_LABEL := Color(0.22, 0.36, 0.60)
const STRAP := Color(0.08, 0.08, 0.09)
const DAMPER := Color(0.90, 0.40, 0.08)
const GIMBAL := Color(0.09, 0.09, 0.10)
const CAMERA_BODY := Color(0.12, 0.12, 0.13)
const LENS := Color(0.03, 0.03, 0.035)
const LENS_RING := Color(0.75, 0.75, 0.76)
const GLASS := Color(0.03, 0.04, 0.08)
const GPS_TOP := Color(0.90, 0.90, 0.91)
const ANTENNA := Color(0.05, 0.05, 0.055)
const ANTENNA_TIP := Color(0.85, 0.85, 0.82)
const RUBBER := Color(0.04, 0.04, 0.04)
const HOOK := Color(0.70, 0.71, 0.73)
const SERVO := Color(0.07, 0.07, 0.08)
const NAV_RED := Color(1.0, 0.06, 0.03)
const NAV_GREEN := Color(0.10, 1.0, 0.25)
const NAV_WHITE := Color(1.0, 0.97, 0.90)
const STATUS := Color(0.15, 0.45, 1.0)
## The props: the front pair tells the nose from the tail.
const PROP_FRONT := Color(0.95, 0.42, 0.06)
const PROP_REAR := Color(0.07, 0.07, 0.08)

# Measures, mm.
const PLATE := 3.0
## From the middle to the plates' inner faces: the arms' clamps fill it.
const PLATE_IN := 21.0
## Half the plates' width, and how far out on the diagonals their corners
## are cut off square to the arm.
const HALF := 135.0
const CORNER := 150.0
## The arm's tube, and where the hinge and the locking collar are on it.
const TUBE := 17.5
const HINGE := 186.0
## From the arm's axis to the motor plates' inner faces.
const MOUNT_IN := 22.0
const BELL_RADIUS := 31.5
const PROP_HUB := 12.0
## The feet: under the arms at this share of their reach, as `contacts`
## in airframe.rs puts the sim's.
const FEET_IN := 0.8
const FOOT_TUBE := 12.0
const FOOT_CAP := 13.5
const LEG_TUBE := 10.0
const PACK := Vector3(76.0, 63.0, 195.0)
const RAIL := 10.0
const RAIL_X := 95.0
const RAIL_Y := -50.0
const TRAY_Y := -101.5
const DOME_RADIUS := 110.0
const DOME_HIGH := 75.0
## How far the pilot's camera looks up, degrees, and where it sits.
const LENS_TILT := 10.0
const FPV_AT := Vector3(0.0, 38.0, -123.0)


## The meshes of it: `layout` is `Drone.get_rotor_layout()`, `prop_radius`
## and `stance` in metres as the sim gives them, `hook` its
## `get_tow_hook()`.
static func build(layout: PackedVector4Array, prop_radius: float, stance: float, hook := Vector3(0.0, -0.15, 0.0)) -> Dictionary:
	var k := Kit.new()
	var radius := prop_radius * 1000.0
	var hub := absf(layout[0].y) * 1000.0
	var floor_y := -stance * 1000.0
	var hook_at := hook * 1000.0 if hook.is_finite() else Vector3(0.0, -150.0, 0.0)
	var reach := Vector2(layout[0].x, layout[0].z).length() * 1000.0
	var arms: Array[Vector3] = []
	for rotor in layout:
		var out := Vector3(rotor.x, 0.0, rotor.z).normalized()
		var known := false
		for arm in arms:
			known = known or arm.distance_to(out) < 0.01
		if not known:
			arms.append(out)
	var plate_top := PLATE_IN + PLATE
	var mount_top := MOUNT_IN + 3.0

	# The two centre plates: an octagon, its corners cut square to the arms,
	# slots along the sides.
	var outline := Kit.grown(Kit.grown(_octagon(HALF, CORNER), -8.0), 8.0)
	var top_holes: Array = [
		Kit.slot(Vector2(122.0, -40.0), Vector2(122.0, 40.0), 6.0),
		Kit.slot(Vector2(-122.0, -40.0), Vector2(-122.0, 40.0), 6.0),
		Kit.slot(Vector2(-40.0, 122.0), Vector2(40.0, 122.0), 6.0),
	]
	var bottom_holes: Array = top_holes.duplicate()
	bottom_holes.append(Kit.slot(Vector2(-40.0, -122.0), Vector2(40.0, -122.0), 6.0))
	for at: Vector2 in [Vector2(62.0, 62.0), Vector2(-62.0, 62.0), Vector2(62.0, -62.0), Vector2(-62.0, -62.0)]:
		bottom_holes.append(Kit.circle(at, 16.0, 20))
	bottom_holes.append(Kit.rounded_rect(Vector2.ZERO, Vector2(44.0, 60.0), 8.0))
	k.paint(CARBON, 0.35, 0.0, Kit.WEAVE)
	k.extrude(outline, PLATE_IN, plate_top, 0.6, top_holes)
	k.extrude(outline, -plate_top, -PLATE_IN, 0.6, bottom_holes)

	# Standoffs round the edge, a screw through each plate into them.
	for at: Vector2 in [Vector2(120, 60), Vector2(120, -60), Vector2(-120, 60), Vector2(-120, -60), Vector2(60, 120), Vector2(-60, 120), Vector2(60, -120), Vector2(-60, -120)]:
		k.place(Vector3(at.x, 0.0, at.y))
		k.paint(STANDOFF, 0.4, 0.8)
		k.lathe(PackedVector2Array([Vector2(0.0, -PLATE_IN), Vector2(5.0, -PLATE_IN), Vector2(5.0, PLATE_IN), Vector2(0.0, PLATE_IN)]), 6)
		_screw(k, Vector3(at.x, plate_top, at.y), Vector3.UP, 4.6)
		_screw(k, Vector3(at.x, -plate_top, at.y), Vector3.DOWN, 4.6)

	# Each arm: its clamp between the plates, the hinge it folds down at,
	# the red collar that locks it, the tube, and the coaxial mount at its
	# end. Built in the arm's own frame: x out along it, y up.
	for arm in arms:
		var frame := Transform3D(Basis(arm, Vector3.UP, arm.cross(Vector3.UP)), Vector3.ZERO)
		var along := Basis(Quaternion(Vector3.UP, Vector3.RIGHT))
		k.paint(ANODISED, 0.4, 0.7)
		_at(k, frame, Vector3(128.0, 0.0, 0.0))
		k.box(Vector3(45.0, 2.0 * PLATE_IN, 46.0), 4.0, 1.0)
		for x: float in [113.0, 143.0]:
			for z: float in [-31.5, 31.5]:
				_screw(k, frame * Vector3(x, plate_top, z), Vector3.UP, 4.0)
				_screw(k, frame * Vector3(x, -plate_top, z), Vector3.DOWN, 4.0)
		# The hinge: two knuckles, the bolt it turns on low down (it folds
		# down), the collar over the joint.
		k.paint(ANODISED, 0.4, 0.7)
		_at(k, frame, Vector3(0.5 * (CORNER + HINGE), 0.0, 0.0))
		k.box(Vector3(HINGE - CORNER, 44.0, 46.0), 4.0, 1.5)
		_at(k, frame, Vector3(HINGE + 16.0, 0.0, 0.0))
		k.box(Vector3(30.0, 44.0, 46.0), 4.0, 1.5)
		k.paint(SCREW, 0.3, 0.9)
		_at(k, frame, Vector3(HINGE, -16.0, 0.0), Vector3.BACK)
		k.lathe(PackedVector2Array([Vector2(0.0, -26.0), Vector2(8.0, -26.0), Vector2(8.0, -23.0), Vector2(5.0, -23.0), Vector2(5.0, 23.0), Vector2(8.0, 23.0), Vector2(8.0, 26.0), Vector2(0.0, 26.0)]), 6)
		k.paint(LOCK, 0.35, 0.6)
		_at(k, frame, Vector3.ZERO, Vector3.RIGHT)
		var collar := PackedVector2Array([Vector2(TUBE + 0.1, HINGE + 28.0)])
		for ring in 4:
			var x0 := HINGE + 32.0 + 4.0 * ring
			collar.append_array([Vector2(23.5, x0), Vector2(23.5, x0 + 1.8), Vector2(22.9, x0 + 2.2), Vector2(22.9, x0 + 3.0)])
		collar.append_array([Vector2(23.5, HINGE + 49.0), Vector2(23.5, HINGE + 56.0), Vector2(TUBE + 0.1, HINGE + 58.0)])
		k.lathe(collar, 24)
		# The tube, and the clips that hold the wires to it.
		k.paint(CARBON, 0.3, 0.0, Kit.WEAVE)
		k.lathe(PackedVector2Array([Vector2(0.0, HINGE + 30.0), Vector2(TUBE, HINGE + 30.0), Vector2(TUBE, reach - 20.0), Vector2(0.0, reach - 20.0)]), 32)
		k.paint(STRAP, 0.8)
		for x: float in [255.0, 365.0]:
			k.lathe(PackedVector2Array([Vector2(TUBE - 0.2, x), Vector2(TUBE + 1.0, x), Vector2(TUBE + 1.0, x + 4.0), Vector2(TUBE - 0.2, x + 4.0)]), 20)

		# The coaxial mount: a clamp on the tube, the block, a plate over
		# and under it for the two motors, the light on its outer face.
		k.paint(ANODISED, 0.4, 0.7)
		k.lathe(PackedVector2Array([Vector2(TUBE, reach - 44.0), Vector2(22.0, reach - 44.0), Vector2(22.6, reach - 42.0), Vector2(22.6, reach - 28.0), Vector2(22.0, reach - 26.0), Vector2(TUBE, reach - 26.0)]), 32)
		_at(k, frame, Vector3(reach - 35.0, 0.0, -22.5))
		k.box(Vector3(12.0, 12.0, 9.0), 2.0, 0.6)
		_screw(k, frame * Vector3(reach - 35.0, 0.0, -27.0), frame.basis * Vector3.FORWARD, 3.2)
		k.paint(ANODISED, 0.4, 0.7)
		_at(k, frame, Vector3(reach, 0.0, 0.0))
		k.box(Vector3(52.0, 2.0 * MOUNT_IN, 50.0), 7.0, 1.5)
		var plate := Kit.filleted(Kit.joined([Kit.circle(Vector2(reach, 0.0), 40.0, 40), Kit.rounded_rect(Vector2(reach - 32.0, 0.0), Vector2(64.0, 48.0), 6.0)]), 6.0)
		var plate_holes: Array = [Kit.circle(Vector2(reach, 0.0), 8.5, 16)]
		for s in 4:
			plate_holes.append(Kit.circle(Vector2(reach, 0.0) + Vector2.from_angle(TAU * s / 4.0 + 0.25 * PI) * 35.5, 2.2, 10))
		plate_holes.append(Kit.slot(Vector2(reach - 52.0, -10.0), Vector2(reach - 52.0, 10.0), 3.5))
		k.paint(CARBON, 0.35, 0.0, Kit.WEAVE)
		k.at = frame
		k.extrude(plate, MOUNT_IN, mount_top, 0.5, plate_holes)
		k.extrude(plate, -mount_top, -MOUNT_IN, 0.5, plate_holes)
		for z: float in [-15.0, 15.0]:
			_screw(k, frame * Vector3(reach - 38.0, mount_top, z), Vector3.UP, 3.4)
			_screw(k, frame * Vector3(reach - 38.0, -mount_top, z), Vector3.DOWN, 3.4)
		k.paint(ANODISED, 0.4, 0.7)
		_at(k, frame, Vector3(reach + 29.0, 0.0, 0.0))
		k.box(Vector3(8.0, 16.0, 26.0), 2.0, 0.6)
		var light := NAV_WHITE
		if arm.z < 0.0:
			light = NAV_RED if arm.x < 0.0 else NAV_GREEN
		k.paint(light, 0.3, 0.0, Kit.GLOW)
		_at(k, frame, Vector3(reach + 33.5, 0.0, 0.0))
		k.box(Vector3(1.4, 10.0, 21.0), 0.6)

		# The motors' still parts, over and under the mount: base and
		# windings on their stator (the bell turns, see `_bell`).
		var motor := frame * Vector3(reach, 0.0, 0.0)
		for s: float in [1.0, -1.0]:
			k.place(motor)
			k.paint(MOTOR_BASE, 0.4, 0.85)
			k.lathe(_mirror(PackedVector2Array([Vector2(0.0, mount_top), Vector2(31.0, mount_top), Vector2(31.0, mount_top + 2.0), Vector2(30.0, mount_top + 3.2), Vector2(16.0, mount_top + 3.2), Vector2(16.0, mount_top + 4.0), Vector2(0.0, mount_top + 4.0)]), s), 36)
			k.paint(MOTOR_WINDING, 0.45, 0.7)
			var y0 := mount_top + 4.0
			var y1 := hub - 0.5 * PROP_HUB - 3.5
			k.extrude(_star(12, 27.5, 16.0), minf(s * y0, s * y1), maxf(s * y0, s * y1))

		# The speed controller for the pair under the arm, finned, in its
		# clamps; three leads to each motor, the power pair back in to the
		# frame past the hinge.
		k.paint(ESC, 0.5, 0.3)
		_at(k, frame, Vector3(310.0, -TUBE - 8.5, 0.0))
		k.box(Vector3(62.0, 17.0, 34.0), 3.0, 0.8)
		k.paint(HEAT_SINK, 0.4, 0.8)
		for f in 7:
			_at(k, frame, Vector3(310.0, -TUBE - 19.5, -13.5 + 4.5 * f))
			k.box(Vector3(56.0, 5.0, 1.6))
		k.paint(ANODISED, 0.4, 0.7)
		for x: float in [287.0, 329.0]:
			_at(k, frame, Vector3.ZERO, Vector3.RIGHT)
			k.lathe(PackedVector2Array([Vector2(TUBE - 0.2, x), Vector2(TUBE + 1.6, x), Vector2(TUBE + 1.6, x + 6.0), Vector2(TUBE - 0.2, x + 6.0)]), 24)
		k.paint(WIRE, 0.55)
		k.at = frame
		for o: float in [-4.5, 0.0, 4.5]:
			k.wire(Kit.smooth(PackedVector3Array([
				Vector3(340.0, -TUBE - 4.0, o), Vector3(360.0, -10.0, 21.0 + 0.2 * o), Vector3(380.0, 6.0, 27.0 + o),
				Vector3(reach - 34.0, mount_top + 3.0, 27.0 + o), Vector3(reach - 28.0, mount_top + 3.0, 10.0 + o),
			]), 3), 1.8, 6)
			k.wire(Kit.smooth(PackedVector3Array([
				Vector3(340.0, -TUBE - 13.0, o), Vector3(365.0, -mount_top - 3.0, o), Vector3(reach - 30.0, -mount_top - 3.0, o),
			]), 3), 1.8, 6)
		for side: float in [-1.0, 1.0]:
			k.paint(WIRE_PLUS if side > 0.0 else WIRE, 0.5)
			k.wire(Kit.smooth(PackedVector3Array([
				Vector3(281.0, -TUBE - 8.0, 8.0 * side), Vector3(258.0, -TUBE - 3.0, 16.0 * side), Vector3(238.0, -2.0, 27.5 * side),
				Vector3(HINGE, -2.0, 27.5 * side), Vector3(CORNER - 4.0, -2.0, 26.5 * side), Vector3(CORNER - 20.0, -2.0, 18.0 * side),
			]), 3), 3.0, 8)

		# The leg: a clamp under the hinge's inner knuckle, the tube splayed
		# out and down to its foot, a short skid across with rubber ends.
		var top := Vector3(HINGE - 14.0, -40.0, 0.0)
		var foot := Vector3(FEET_IN * reach, floor_y + FOOT_CAP, 0.0)
		var leg := foot - top
		k.paint(ANODISED, 0.4, 0.7)
		_at(k, frame, Vector3(HINGE - 18.0, -31.0, 0.0))
		k.box(Vector3(34.0, 18.0, 40.0), 3.0, 1.0)
		_at(k, frame, top, leg.normalized())
		k.lathe(PackedVector2Array([Vector2(LEG_TUBE - 0.2, -6.0), Vector2(13.0, -6.0), Vector2(13.0, 18.0), Vector2(LEG_TUBE - 0.2, 20.0)]), 24)
		k.paint(CARBON, 0.3, 0.0, Kit.WEAVE)
		k.lathe(PackedVector2Array([Vector2(0.0, -4.0), Vector2(LEG_TUBE, -4.0), Vector2(LEG_TUBE, leg.length() - 4.0), Vector2(0.0, leg.length() - 4.0)]), 24)
		_at(k, frame, foot, Vector3.BACK)
		k.lathe(PackedVector2Array([Vector2(0.0, -75.0), Vector2(FOOT_TUBE, -75.0), Vector2(FOOT_TUBE, 75.0), Vector2(0.0, 75.0)]), 24)
		k.paint(ANODISED, 0.4, 0.7)
		k.lathe(PackedVector2Array([Vector2(0.0, -17.0), Vector2(FOOT_CAP - 0.6, -17.0), Vector2(FOOT_CAP - 0.6, 17.0), Vector2(0.0, 17.0)]), 24)
		_at(k, frame, foot + leg.normalized() * -18.0, leg.normalized())
		k.lathe(PackedVector2Array([Vector2(0.0, -14.0), Vector2(12.6, -14.0), Vector2(12.6, 8.0), Vector2(0.0, 8.0)]), 20)
		k.paint(RUBBER, 0.9)
		for side: float in [-1.0, 1.0]:
			_at(k, frame, foot, Vector3.BACK * side)
			k.lathe(PackedVector2Array([Vector2(0.0, 72.0), Vector2(FOOT_CAP, 72.0), Vector2(FOOT_CAP, 86.0), Vector2(11.0, 92.0), Vector2(6.0, 94.0), Vector2(0.0, 94.5)]), 24, true, false)
		# On the rear legs the video link's two antennae, on the front ones
		# the receiver's, taped down the leg.
		if arm.z > 0.0:
			var on := top + leg * 0.42
			k.paint(ANODISED, 0.4, 0.7)
			_at(k, frame, on, leg.normalized())
			k.lathe(PackedVector2Array([Vector2(LEG_TUBE - 0.2, 0.0), Vector2(12.5, 0.0), Vector2(12.5, 12.0), Vector2(LEG_TUBE - 0.2, 12.0)]), 20)
			_at(k, frame, on + Vector3(0.0, 0.0, 17.0))
			k.box(Vector3(10.0, 10.0, 16.0), 2.0)
			k.paint(ANTENNA, 0.6)
			_at(k, frame, on + Vector3(0.0, -4.0, 24.0), Vector3.DOWN)
			k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(6.5, 0.0), Vector2(6.5, 14.0), Vector2(5.0, 16.0), Vector2(5.0, 96.0), Vector2(4.0, 104.0), Vector2(3.0, 112.0), Vector2(0.0, 113.0)]), 14, true, false)
			k.paint(SCREW, 0.3, 0.9)
			k.lathe(PackedVector2Array([Vector2(0.0, 13.0), Vector2(6.0, 13.0), Vector2(6.0, 16.5), Vector2(0.0, 16.5)]), 14)
		else:
			k.paint(WIRE, 0.6)
			k.at = frame
			for z: float in [-1.0, 1.0]:
				var path := PackedVector3Array()
				var side := Vector3(0.0, 0.0, (LEG_TUBE + 1.3) * z)
				for t: float in [0.05, 0.3, 0.55]:
					path.append(top + leg * t + side)
				k.wire(path, 1.3, 6)
				k.paint(ANTENNA_TIP, 0.6)
				k.wire(PackedVector3Array([top + leg * 0.55 + side, top + leg * 0.66 + side]), 1.5, 6)
				k.paint(WIRE, 0.6)
			k.paint(STRAP, 0.8)
			for t: float in [0.15, 0.4]:
				_at(k, frame, top + leg * t, leg.normalized())
				k.lathe(PackedVector2Array([Vector2(LEG_TUBE - 0.2, 0.0), Vector2(LEG_TUBE + 2.0, 0.0), Vector2(LEG_TUBE + 2.0, 4.0), Vector2(LEG_TUBE - 0.2, 4.0)]), 16)

	# The avionics dome on the top plate: a white shell on a dark gasket,
	# screwed round its flange, an orange band, the strobe on top and the
	# status light at the front.
	k.place()
	k.paint(GASKET, 0.8)
	k.lathe(PackedVector2Array([Vector2(0.0, plate_top), Vector2(DOME_RADIUS + 9.0, plate_top), Vector2(DOME_RADIUS + 9.0, plate_top + 1.5), Vector2(0.0, plate_top + 1.5)]), 48)
	k.paint(DOME, 0.25, 0.0)
	var base := plate_top + 1.5
	k.lathe(PackedVector2Array([Vector2(0.0, base), Vector2(DOME_RADIUS + 8.0, base), Vector2(DOME_RADIUS + 8.0, base + 2.5), Vector2(DOME_RADIUS + 6.5, base + 3.5), Vector2(0.0, base + 3.5)]), 48)
	var shell := PackedVector2Array()
	for step in 17:
		var a := 0.5 * PI * step / 16.0
		shell.append(_dome_point(a, base + 3.0))
	k.lathe(shell, 48, false, false)
	k.paint(DOME_BAND, 0.35, 0.0)
	var band := PackedVector2Array()
	for step in 5:
		band.append(_dome_point(deg_to_rad(14.0 + 2.5 * step), base + 3.0) + Vector2(0.6, 0.0))
	for step in 5:
		band.append(_dome_point(deg_to_rad(24.0 - 2.5 * step), base + 3.0) + Vector2(-1.0, 0.0))
	k.lathe(band, 48, true, false)
	for s in 12:
		var a := TAU * (s + 0.5) / 12.0
		_screw(k, Vector3(cos(a) * (DOME_RADIUS + 3.5), base + 3.5, sin(a) * (DOME_RADIUS + 3.5)), Vector3.UP, 2.6)
	var crown := base + 3.0 + DOME_HIGH
	k.place(Vector3(0.0, crown - 1.0, 0.0))
	k.paint(GASKET, 0.6)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(12.0, 0.0), Vector2(11.0, 5.0), Vector2(0.0, 5.0)]), 20)
	k.paint(NAV_WHITE, 0.2, 0.0, Kit.GLOW)
	k.lathe(PackedVector2Array([Vector2(0.0, 5.0), Vector2(8.0, 5.0), Vector2(7.6, 8.0), Vector2(5.5, 11.0), Vector2(0.0, 12.0)]), 16, true, false)
	var led := _dome_point(deg_to_rad(28.0), base + 3.0)
	k.at = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(28.0)), Vector3(0.0, led.y, -led.x - 0.5))
	k.paint(GASKET, 0.3)
	k.box(Vector3(26.0, 9.0, 1.6), 0.7)
	k.paint(STATUS, 0.2, 0.0, Kit.GLOW)
	k.at = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(28.0)), Vector3(0.0, led.y, -led.x - 1.4))
	k.box(Vector3(18.0, 4.0, 0.6), 0.25)

	# Two GPS masts at the rear corners, folding at their foot.
	for side: float in [-1.0, 1.0]:
		var foot := Vector3(92.0 * side, plate_top, 98.0)
		k.paint(ANODISED, 0.4, 0.7)
		k.place(foot + Vector3(0.0, 6.0, 0.0))
		k.box(Vector3(24.0, 12.0, 24.0), 3.0, 1.0)
		k.place(foot + Vector3(0.0, 17.0, 0.0))
		k.box(Vector3(14.0, 14.0, 12.0), 2.0, 0.6)
		k.paint(SCREW, 0.3, 0.9)
		k.place(foot + Vector3(-9.0, 17.0, 0.0), Vector3.RIGHT)
		k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(4.5, 0.0), Vector2(4.5, 2.5), Vector2(2.5, 2.5), Vector2(2.5, 18.0), Vector2(0.0, 18.0)]), 6)
		k.paint(CARBON, 0.3, 0.0, Kit.WEAVE)
		k.place(foot)
		k.lathe(PackedVector2Array([Vector2(0.0, 22.0), Vector2(5.0, 22.0), Vector2(5.0, 160.0), Vector2(0.0, 160.0)]), 16)
		k.lathe(PackedVector2Array([Vector2(0.0, 158.0), Vector2(26.0, 158.0), Vector2(26.0, 160.5), Vector2(0.0, 160.5)]), 28)
		k.paint(GASKET, 0.5)
		k.lathe(PackedVector2Array([Vector2(0.0, 160.5), Vector2(38.0, 160.5), Vector2(38.0, 166.0), Vector2(0.0, 166.0)]), 36)
		k.paint(GPS_TOP, 0.35)
		k.lathe(PackedVector2Array([Vector2(0.0, 166.0), Vector2(38.0, 166.0), Vector2(38.0, 170.0), Vector2(35.0, 176.0), Vector2(26.0, 180.0), Vector2(12.0, 182.0), Vector2(0.0, 182.3)]), 36, true, false)

	# The pilot's camera on the front of the top plate, in its bracket,
	# looking up by `LENS_TILT`; its lead back under the dome.
	var tilt := deg_to_rad(LENS_TILT)
	var looks := Vector3(0.0, sin(tilt), -cos(tilt))
	k.paint(ANODISED, 0.4, 0.7)
	k.place(Vector3(0.0, plate_top + 1.5, FPV_AT.z))
	k.box(Vector3(30.0, 3.0, 24.0), 2.0, 0.5)
	for side: float in [-1.0, 1.0]:
		k.place(Vector3(13.0 * side, FPV_AT.y - 2.0, FPV_AT.z))
		k.box(Vector3(3.0, 22.0, 20.0), 1.2, 0.5)
		_screw(k, Vector3(14.5 * side, FPV_AT.y, FPV_AT.z), Vector3.RIGHT * side, 2.4)
	k.at = Transform3D(Basis(Vector3.RIGHT, tilt), FPV_AT)
	k.paint(GASKET, 0.5, 0.2)
	k.box(Vector3(19.0, 19.0, 19.0), 2.0, 0.8)
	var lens := FPV_AT + looks * 9.5
	k.place(lens, looks)
	k.paint(GASKET, 0.4, 0.4)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(7.0, 0.0), Vector2(7.0, 6.0), Vector2(6.0, 7.5), Vector2(0.0, 7.5)]), 24)
	k.paint(GLASS, 0.05, 0.7)
	k.lathe(PackedVector2Array([Vector2(0.0, 7.3), Vector2(5.0, 7.3), Vector2(4.0, 8.3), Vector2(2.2, 8.8), Vector2(0.0, 9.0)]), 20, true, false)
	k.place()
	k.paint(WIRE, 0.6)
	k.wire(Kit.smooth(PackedVector3Array([FPV_AT + Vector3(0.0, -3.0, 10.0), FPV_AT + Vector3(0.0, -8.0, 16.0), Vector3(0.0, plate_top + 3.0, -DOME_RADIUS + 4.0)]), 3), 1.6, 6)

	# The payload rails under the frame, on four clamps; the battery tray
	# hung from them, the two packs on it in their straps.
	for side: float in [-1.0, 1.0]:
		var x := RAIL_X * side
		k.paint(CARBON, 0.3, 0.0, Kit.WEAVE)
		k.place(Vector3(x, RAIL_Y, 0.0), Vector3.BACK)
		k.lathe(PackedVector2Array([Vector2(0.0, -272.0), Vector2(RAIL, -272.0), Vector2(RAIL, 118.0), Vector2(0.0, 118.0)]), 20)
		k.paint(RUBBER, 0.85)
		for end: Array in [[-272.0, -1.0], [118.0, 1.0]]:
			k.place(Vector3(x, RAIL_Y, end[0]), Vector3.BACK * float(end[1]))
			k.lathe(PackedVector2Array([Vector2(0.0, -3.0), Vector2(RAIL + 0.8, -3.0), Vector2(RAIL + 0.8, 4.0), Vector2(7.0, 6.5), Vector2(0.0, 7.0)]), 20, true, false)
		k.paint(ANODISED, 0.4, 0.7)
		for z: float in [-60.0, 60.0]:
			k.place(Vector3(x, 0.5 * (RAIL_Y - plate_top), z))
			k.box(Vector3(22.0, -RAIL_Y - plate_top, 24.0), 3.0, 0.8)
			k.place(Vector3(x, RAIL_Y, z - 12.0), Vector3.BACK)
			k.lathe(PackedVector2Array([Vector2(RAIL, 0.0), Vector2(13.5, 0.0), Vector2(13.5, 24.0), Vector2(RAIL, 24.0)]), 24)
		for z: float in [-95.0, 95.0]:
			k.place(Vector3(x, RAIL_Y, z - 8.0), Vector3.BACK)
			k.lathe(PackedVector2Array([Vector2(RAIL, 0.0), Vector2(13.0, 0.0), Vector2(13.0, 16.0), Vector2(RAIL, 16.0)]), 24)
			k.place(Vector3(x, 0.5 * (RAIL_Y - RAIL + TRAY_Y), z))
			k.lathe(PackedVector2Array([Vector2(0.0, -0.5 * (RAIL_Y - RAIL - TRAY_Y)), Vector2(5.0, -0.5 * (RAIL_Y - RAIL - TRAY_Y)), Vector2(5.0, 0.5 * (RAIL_Y - RAIL - TRAY_Y)), Vector2(0.0, 0.5 * (RAIL_Y - RAIL - TRAY_Y))]), 8)
	k.place()
	k.paint(CARBON, 0.35, 0.0, Kit.WEAVE)
	var tray_holes: Array = []
	for at: Vector2 in [Vector2(-40.0, -50.0), Vector2(40.0, -50.0), Vector2(-40.0, 50.0), Vector2(40.0, 50.0)]:
		tray_holes.append(Kit.rounded_rect(at, Vector2(44.0, 60.0), 10.0))
	k.extrude(Kit.rounded_rect(Vector2.ZERO, Vector2(2.0 * RAIL_X + 12.0, 220.0), 10.0), TRAY_Y - 2.5, TRAY_Y, 0.4, tray_holes)
	for side: float in [-1.0, 1.0]:
		var middle := Vector3(40.0 * side, TRAY_Y + 0.5 * PACK.y, 0.0)
		k.place(middle)
		k.paint(BATTERY, 0.45, 0.2)
		k.box(Vector3(PACK.x, PACK.y, PACK.z), 4.0, 2.0)
		k.paint(BATTERY_LABEL, 0.5)
		k.box(Vector3(PACK.x + 0.6, PACK.y - 8.0, 120.0), 4.3)
		k.place()
		k.paint(STRAP, 0.9)
		for z: float in [-62.0, 62.0]:
			var loop := PackedVector3Array()
			for p in Kit.rounded_rect(Vector2(middle.x, middle.y - 1.5), Vector2(PACK.x + 2.4, PACK.y + 6.5), 4.0):
				loop.append(Vector3(p.x, p.y, z))
			k.sweep(loop, Kit.strip(1.2, 20.0), Vector3.BACK, true)
			k.place(Vector3(middle.x + side * (0.5 * PACK.x + 2.5), middle.y, z))
			k.paint(GASKET, 0.6)
			k.box(Vector3(3.0, 24.0, 24.0), 1.0)
			k.place()
			k.paint(STRAP, 0.9)
		# The leads out of the pack's end to an XT90 pair, and on up in to
		# the frame; the balance lead with its plug.
		var end := 0.5 * PACK.z
		for wire: float in [-1.0, 1.0]:
			k.paint(WIRE_PLUS if wire > 0.0 else WIRE, 0.5)
			var x := middle.x + 5.5 * wire
			k.wire(PackedVector3Array([Vector3(x, -48.0, end - 2.0), Vector3(x, -46.0, 106.0)]), 3.5, 8)
			k.wire(Kit.smooth(PackedVector3Array([Vector3(x, -46.0, 152.0), Vector3(x, -42.0, 166.0), Vector3(x, -14.0, 168.0), Vector3(x, 0.0, 152.0), Vector3(x, 0.0, 125.0)]), 4), 3.5, 8)
		k.paint(CONNECTOR, 0.5)
		k.place(Vector3(middle.x, -46.0, 117.0))
		k.box(Vector3(21.0, 11.0, 24.0), 2.0, 0.6)
		k.place(Vector3(middle.x, -46.0, 140.0))
		k.box(Vector3(22.0, 12.0, 24.0), 2.0, 0.6)
		k.place()
		k.paint(WIRE, 0.6)
		var lead_x := middle.x - 22.0 * side
		k.wire(Kit.smooth(PackedVector3Array([Vector3(lead_x, -82.0, end - 2.0), Vector3(lead_x, -86.0, end + 10.0), Vector3(lead_x, -90.0, end + 16.0)]), 3), 2.2, 6)
		k.paint(BALANCE, 0.5)
		k.place(Vector3(lead_x, -90.0, end + 22.0))
		k.box(Vector3(9.0, 4.5, 14.0), 0.8)

	# The tow release under the tray: a servo, the release's body and side
	# plates, the hook (its throat where the sim's tow hook is) with the
	# latch closing its mouth, and the servo's pushrod to the latch.
	k.paint(SERVO, 0.5, 0.1)
	k.place(Vector3(0.0, TRAY_Y - 2.5 - 10.0, -14.0))
	k.box(Vector3(40.0, 20.0, 22.0), 1.5, 0.5)
	for x: float in [-26.0, 26.0]:
		k.place(Vector3(x, TRAY_Y - 5.0, -14.0))
		k.box(Vector3(12.0, 2.5, 20.0), 1.0)
	k.paint(ANODISED, 0.4, 0.7)
	var release := hook_at + Vector3(0.0, 0.0, 0.0)
	var release_top := TRAY_Y - 2.5
	k.place(Vector3(release.x, 0.5 * (release_top + release.y + 22.0), release.z + 8.0))
	k.box(Vector3(18.0, release_top - release.y - 22.0, 26.0), 2.0, 0.6)
	for side: float in [-1.0, 1.0]:
		k.place(Vector3(release.x + 6.5 * side, release.y + 16.0, release.z + 2.0))
		k.box(Vector3(2.5, 22.0, 30.0), 1.0)
	k.paint(SCREW, 0.3, 0.9)
	k.place(Vector3(release.x - 9.0, release.y + 18.0, release.z - 6.0), Vector3.RIGHT)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(3.5, 0.0), Vector2(3.5, 2.0), Vector2(2.0, 2.0), Vector2(2.0, 18.0), Vector2(0.0, 18.0)]), 8)
	k.place()
	k.paint(HOOK, 0.25, 0.95)
	var hook_wire := 3.2
	k.wire(Kit.smooth(PackedVector3Array([
		release + Vector3(0.0, 18.0, -6.0), release + Vector3(0.0, 4.0, -10.0), release + Vector3(0.0, -hook_wire - 0.5, -4.0),
		release + Vector3(0.0, -hook_wire, 5.0), release + Vector3(0.0, 4.0, 11.0), release + Vector3(0.0, 11.0, 12.0),
	]), 4), hook_wire, 10)
	k.paint(SCREW, 0.3, 0.9)
	k.wire(PackedVector3Array([release + Vector3(0.0, 24.0, 12.0), release + Vector3(0.0, 13.0, 12.0)]), 2.0, 8)
	k.wire(Kit.smooth(PackedVector3Array([Vector3(20.0, TRAY_Y - 12.0, -2.0), Vector3(14.0, release.y + 26.0, release.z + 6.0), release + Vector3(2.0, 24.0, 12.0)]), 3), 0.8, 5)
	k.paint(SERVO, 0.5)
	k.place(Vector3(20.0, TRAY_Y - 12.0, -4.0))
	k.box(Vector3(4.0, 3.0, 18.0), 1.0)

	# The gimbal at the rails' front: a plate clamped to them, four orange
	# dampers, the pan motor, the yaw arm back and down to the roll motor,
	# the roll arm out to the tilt motor, the camera in it with its lens.
	var g := Vector3(0.0, 0.0, -225.0)
	k.paint(ANODISED, 0.4, 0.7)
	for side: float in [-1.0, 1.0]:
		for z: float in [-30.0, 30.0]:
			k.place(Vector3(RAIL_X * side, RAIL_Y, g.z + z - 8.0), Vector3.BACK)
			k.lathe(PackedVector2Array([Vector2(RAIL, 0.0), Vector2(13.0, 0.0), Vector2(13.0, 16.0), Vector2(RAIL, 16.0)]), 24)
	k.place()
	k.paint(CARBON, 0.35, 0.0, Kit.WEAVE)
	k.extrude(Kit.rounded_rect(Vector2(0.0, g.z), Vector2(2.0 * RAIL_X + 26.0, 80.0), 10.0), RAIL_Y - RAIL - 3.0, RAIL_Y - RAIL, 0.4,
		[Kit.circle(Vector2(0.0, g.z), 18.0, 20)])
	k.extrude(Kit.rounded_rect(Vector2(0.0, g.z), Vector2(150.0, 76.0), 10.0), RAIL_Y - RAIL - 26.0, RAIL_Y - RAIL - 23.0, 0.4)
	k.paint(DAMPER, 0.7)
	for x: float in [-60.0, 60.0]:
		for z: float in [-26.0, 26.0]:
			k.place(Vector3(x, RAIL_Y - RAIL - 13.0, g.z + z))
			var ball := PackedVector2Array()
			for step in 9:
				var a := -0.5 * PI + PI * step / 8.0
				ball.append(Vector2(maxf(cos(a) * 9.5, 0.0), sin(a) * 10.0))
			k.lathe(ball, 16, false, false)
	var pan_top := RAIL_Y - RAIL - 26.0
	k.place(Vector3(0.0, 0.0, g.z))
	k.paint(GIMBAL, 0.4, 0.6)
	k.lathe(PackedVector2Array([Vector2(0.0, pan_top), Vector2(30.0, pan_top), Vector2(30.0, pan_top - 10.0), Vector2(0.0, pan_top - 10.0)]), 36)
	k.paint(BELL_BAND, 0.3, 0.9)
	k.lathe(PackedVector2Array([Vector2(0.0, pan_top - 10.0), Vector2(30.0, pan_top - 10.0), Vector2(30.5, pan_top - 13.0), Vector2(0.0, pan_top - 13.0)]), 36)
	k.paint(GIMBAL, 0.4, 0.6)
	k.lathe(PackedVector2Array([Vector2(0.0, pan_top - 13.0), Vector2(30.0, pan_top - 13.0), Vector2(28.0, pan_top - 24.0), Vector2(0.0, pan_top - 24.0)]), 36)
	var arm_y := pan_top - 27.0
	k.place()
	k.sweep(Kit.smooth(PackedVector3Array([Vector3(0.0, arm_y, g.z - 20.0), Vector3(0.0, arm_y, g.z + 50.0), Vector3(0.0, arm_y - 12.0, g.z + 66.0), Vector3(0.0, arm_y - 52.0, g.z + 66.0)]), 4),
		Kit.strip(5.0, 40.0), Vector3.RIGHT)
	var roll := Vector3(0.0, arm_y - 66.0, g.z + 60.0)
	k.place(roll + Vector3(0.0, 0.0, 3.0), Vector3.FORWARD)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(27.0, 0.0), Vector2(27.0, 9.0), Vector2(0.0, 9.0)]), 32)
	k.paint(BELL_BAND, 0.3, 0.9)
	k.lathe(PackedVector2Array([Vector2(0.0, 9.0), Vector2(27.0, 9.0), Vector2(27.5, 12.0), Vector2(0.0, 12.0)]), 32)
	k.paint(GIMBAL, 0.4, 0.6)
	k.lathe(PackedVector2Array([Vector2(0.0, 12.0), Vector2(27.0, 12.0), Vector2(25.0, 20.0), Vector2(0.0, 20.0)]), 32)
	var camera := Vector3(0.0, roll.y - 8.0, g.z - 4.0)
	k.place(Vector3(44.0, roll.y, roll.z - 21.0))
	k.box(Vector3(92.0, 30.0, 8.0), 3.0, 0.8)
	k.place(Vector3(86.0, roll.y, 0.5 * (roll.z - 25.0 + camera.z)))
	k.box(Vector3(8.0, 30.0, roll.z - 25.0 - camera.z + 4.0), 3.0, 0.8)
	k.place(Vector3(62.0, camera.y, camera.z), Vector3.RIGHT)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(25.0, 0.0), Vector2(25.0, 8.0), Vector2(0.0, 8.0)]), 32)
	k.paint(BELL_BAND, 0.3, 0.9)
	k.lathe(PackedVector2Array([Vector2(0.0, 8.0), Vector2(25.5, 8.0), Vector2(25.5, 11.0), Vector2(0.0, 11.0)]), 32)
	k.paint(GIMBAL, 0.4, 0.6)
	k.lathe(PackedVector2Array([Vector2(0.0, 11.0), Vector2(25.0, 11.0), Vector2(25.0, 20.0), Vector2(0.0, 20.0)]), 32)
	k.place(Vector3(59.0, camera.y, camera.z))
	k.box(Vector3(4.0, 56.0, 64.0), 1.6, 0.6)
	k.place(Vector3(0.0, camera.y - 37.0, camera.z))
	k.box(Vector3(122.0, 4.0, 60.0), 4.0, 0.8)
	k.paint(CAMERA_BODY, 0.55, 0.1)
	k.place(camera)
	k.box(Vector3(112.0, 70.0, 64.0), 6.0, 2.5)
	k.place(camera + Vector3(-38.0, 0.0, -36.0))
	k.box(Vector3(34.0, 64.0, 12.0), 6.0, 2.5)
	k.place(camera + Vector3(-10.0, 39.0, 6.0))
	k.box(Vector3(46.0, 10.0, 40.0), 4.0, 1.5)
	k.paint(SCREW, 0.3, 0.9)
	k.place(camera + Vector3(-38.0, 35.0, -30.0))
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(5.0, 0.0), Vector2(5.0, 3.0), Vector2(0.0, 3.0)]), 12)
	var lens_at := camera + Vector3(8.0, -2.0, -32.0)
	k.place(lens_at, Vector3.FORWARD)
	k.paint(LENS_RING, 0.3, 0.9)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(30.0, 0.0), Vector2(30.0, 5.0), Vector2(0.0, 5.0)]), 36)
	k.paint(LENS, 0.45, 0.2)
	var barrel := PackedVector2Array([Vector2(0.0, 5.0), Vector2(32.0, 5.0), Vector2(32.0, 20.0)])
	for rib in 8:
		var y := 22.0 + 4.0 * rib
		barrel.append_array([Vector2(34.5, y), Vector2(34.5, y + 1.8), Vector2(33.6, y + 2.2)])
	barrel.append_array([Vector2(33.0, 56.0), Vector2(33.0, 80.0), Vector2(35.0, 82.0), Vector2(35.0, 90.0), Vector2(0.0, 90.0)])
	k.lathe(barrel, 36)
	k.paint(GLASS, 0.05, 0.7)
	k.lathe(PackedVector2Array([Vector2(0.0, 89.0), Vector2(29.0, 89.0), Vector2(26.0, 91.0), Vector2(16.0, 92.5), Vector2(0.0, 93.0)]), 28, true, false)
	k.place()
	k.paint(WIRE, 0.6)
	k.wire(Kit.smooth(PackedVector3Array([camera + Vector3(-30.0, 35.0, 30.0), Vector3(-36.0, arm_y - 20.0, g.z + 70.0), Vector3(-50.0, pan_top, g.z + 92.0), Vector3(-52.0, RAIL_Y - 12.0, g.z + 110.0), Vector3(-52.0, -plate_top - 2.0, g.z + 125.0)]), 4), 2.4, 6)

	# What turns: the bell over each upper rotor's motor, under each lower
	# one's, with its prop's clamp; the props, two carbon blades shaped as a
	# 15x5 multirotor prop is: broad near the root, tapering to a rounded tip,
	# set for five inches a turn.
	var bell := _bell(1.0, hub, mount_top)
	var bell_lower := _bell(-1.0, hub, mount_top)
	var props: Array[ArrayMesh] = []
	var pitches: Array = []
	for r: float in [15.0, 30.0, 50.0, 75.0, 105.0, 140.0, radius]:
		pitches.append([r, minf(rad_to_deg(atan(127.0 / (TAU * r))), 30.0)])
	var triangles := k.triangles() + 4 * bell.triangles() + 4 * bell_lower.triangles()
	var prop_triangles := 0
	for lead: float in [1.0, -1.0]:
		var prop := Kit.new()
		prop.paint(Color.WHITE, 0.4)
		prop.lathe(PackedVector2Array([Vector2(0.0, -0.5 * PROP_HUB), Vector2(15.0, -0.5 * PROP_HUB), Vector2(17.0, -0.5 * PROP_HUB + 1.5), Vector2(17.0, 0.5 * PROP_HUB - 1.5), Vector2(15.0, 0.5 * PROP_HUB), Vector2(0.0, 0.5 * PROP_HUB)]), 24)
		for b in 2:
			prop.at = Transform3D(Basis(Vector3.UP, PI * b), Vector3.ZERO)
			prop.blade(14.0, radius,
				[[14.0, 19.0], [30.0, 27.0], [55.0, 32.0], [85.0, 31.0], [120.0, 27.0], [155.0, 21.0], [radius - 12.0, 15.0], [radius - 4.0, 10.0], [radius, 3.0]],
				pitches,
				[[14.0, 0.0], [90.0, 0.5], [150.0, 1.5], [radius, 5.0]], lead)
		props.append(prop.mesh())
		prop_triangles = prop.triangles()
		triangles += 4 * prop.triangles()

	return {
		"body": k.mesh(true),
		"bell": bell.mesh(),
		"bell_lower": bell_lower.mesh(),
		# Clockwise seen from above first, as the layout's +1.
		"props": props,
		"front": PROP_FRONT,
		"rear": PROP_REAR,
		"camera_at": (lens + looks * 9.5) * 0.001,
		"camera_tilt": LENS_TILT,
		"tow_hook": hook_at * 0.001,
		"triangles": triangles,
		"body_triangles": k.triangles(),
		"body_vertices": k._v.size(),
		"bell_triangles": bell.triangles(),
		"prop_triangles": prop_triangles,
	}


## A motor's bell, about the prop's middle: over the motor (`s` 1) or, on
## a lower rotor hung upside down, under it (`s` -1). Its wall with a silver
## band, its top with six windows the windings show through, the shaft, and
## the prop's clamp plate with its bolts and nut on the prop's far side.
## (Eight of them are drawn, each its own draw call: its rounds have as few
## sides as still look round at the distance the craft is watched from.)
static func _bell(s: float, hub: float, mount_top: float) -> Kit:
	var b := Kit.new()
	var base := mount_top + 5.0 - hub
	var top := -0.5 * PROP_HUB - 2.0
	b.paint(MOTOR_BELL, 0.35, 0.85)
	b.lathe(_mirror(PackedVector2Array([Vector2(BELL_RADIUS - 2.0, base), Vector2(BELL_RADIUS, base), Vector2(BELL_RADIUS, top), Vector2(BELL_RADIUS - 2.0, top)]), s), 20)
	b.paint(BELL_BAND, 0.3, 0.9)
	b.lathe(_mirror(PackedVector2Array([Vector2(BELL_RADIUS - 0.1, base + 3.0), Vector2(BELL_RADIUS + 0.5, base + 3.0), Vector2(BELL_RADIUS + 0.5, base + 9.0), Vector2(BELL_RADIUS - 0.1, base + 9.0)]), s), 20)
	b.paint(MOTOR_BELL, 0.35, 0.85)
	var windows: Array = [Kit.circle(Vector2.ZERO, 5.2, 8)]
	for w in 6:
		var opening := PackedVector2Array()
		for step in 4:
			opening.append(Vector2.from_angle(TAU * w / 6.0 + deg_to_rad(-20.0 + 13.33 * step)) * 27.0)
		for step in 3:
			opening.append(Vector2.from_angle(TAU * w / 6.0 + deg_to_rad(14.0 - 14.0 * step)) * 18.0)
		windows.append(opening)
	b.extrude(Kit.circle(Vector2.ZERO, BELL_RADIUS, 20), minf(s * top, s * (top + 2.0)), maxf(s * top, s * (top + 2.0)), 0.0, windows)
	b.paint(SHAFT, 0.25, 0.95)
	b.lathe(_mirror(PackedVector2Array([Vector2(0.0, top - 4.0), Vector2(5.0, top - 4.0), Vector2(5.0, 0.5 * PROP_HUB + 9.0), Vector2(0.0, 0.5 * PROP_HUB + 9.0)]), s), 8)
	var clamp := 0.5 * PROP_HUB
	b.paint(ANODISED, 0.35, 0.8)
	b.lathe(_mirror(PackedVector2Array([Vector2(0.0, clamp), Vector2(15.0, clamp), Vector2(15.0, clamp + 2.5), Vector2(14.0, clamp + 3.0), Vector2(0.0, clamp + 3.0)]), s), 14)
	b.paint(SCREW, 0.3, 0.9)
	for bolt in 4:
		b.place(Vector3.ZERO)
		b.at = Transform3D(Basis.IDENTITY, Vector3(cos(TAU * bolt / 4.0 + 0.25 * PI), 0.0, sin(TAU * bolt / 4.0 + 0.25 * PI)) * 10.0)
		b.lathe(_mirror(PackedVector2Array([Vector2(0.0, clamp + 3.0), Vector2(2.6, clamp + 3.0), Vector2(2.2, clamp + 4.8), Vector2(0.0, clamp + 4.8)]), s), 6)
	b.at = Transform3D.IDENTITY
	b.lathe(_mirror(PackedVector2Array([Vector2(0.0, clamp + 3.0), Vector2(7.5, clamp + 3.0), Vector2(7.5, clamp + 8.0), Vector2(6.0, clamp + 9.5), Vector2(0.0, clamp + 9.5)]), s), 6)
	return b


## Put the next parts at `origin` in `frame`, their up turned to `up` there.
static func _at(k: Kit, frame: Transform3D, origin: Vector3, up := Vector3.UP) -> void:
	k.place(origin, up)
	k.at = frame * k.at


## A button-head screw seated at `at`, its head towards `up`.
static func _screw(k: Kit, at: Vector3, up: Vector3, radius: float) -> void:
	k.place(at, up)
	k.paint(SCREW, 0.35, 0.9)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(radius, 0.0), Vector2(radius * 0.85, radius * 0.4), Vector2(radius * 0.5, radius * 0.6), Vector2(0.0, radius * 0.62)]), 8)


## A profile (radius, height) turned upside down when `s` is -1.
static func _mirror(profile: PackedVector2Array, s: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in profile:
		out.append(Vector2(p.x, p.y * s))
	return out


## The plates' outline: a square of `half` its side's half, its corners cut
## off square to the diagonals `corner` from the middle.
static func _octagon(half: float, corner: float) -> PackedVector2Array:
	var cut := corner * sqrt(2.0) - half
	return PackedVector2Array([
		Vector2(half, -cut), Vector2(half, cut), Vector2(cut, half), Vector2(-cut, half),
		Vector2(-half, cut), Vector2(-half, -cut), Vector2(-cut, -half), Vector2(cut, -half),
	])


## A stator's outline seen from above: `teeth` teeth out to `outer`, the
## slots between them down to `inner`.
static func _star(teeth: int, outer: float, inner: float) -> PackedVector2Array:
	var loop := PackedVector2Array()
	var w := TAU / teeth
	for t in teeth:
		var a := w * t
		loop.append_array([
			Vector2.from_angle(a - 0.32 * w) * outer, Vector2.from_angle(a) * (outer + 0.3), Vector2.from_angle(a + 0.32 * w) * outer,
			Vector2.from_angle(a + 0.36 * w) * (inner + 3.0), Vector2.from_angle(a + 0.5 * w) * inner, Vector2.from_angle(a + 0.64 * w) * (inner + 3.0),
		])
	return loop


## A point of the dome's profile (radius, height) at `a` up from its rim.
static func _dome_point(a: float, base: float) -> Vector2:
	return Vector2(DOME_RADIUS * pow(cos(a), 0.8), base + DOME_HIGH * sin(a))
