extends RefCounted
## The heavy lifter as it is drawn: an 850 mm industrial quad of the kind
## built on Tarot / Foxtech / Gryphon frames, carrying 15 inch props on big
## pancake motors. Made here from measures (millimetres) with craft_kit.gd;
## drone_model.gd puts it together (`_assemble`, as the Kayoumini).
##
## Modelled on a typical folding-arm heavy-lift quad (from memory, no one
## make copied): two 3 mm carbon centre plates 300 x 200 mm with a lug to
## each arm; 25 mm round carbon arm tubes held in black aluminium clamps
## between the plates, folding just outside them at a hinge under a red
## knurled locking sleeve; a clamp on each tube end carrying a 3 mm carbon
## motor plate; MN5008-class pancake motors (56 mm bell, 34 mm tall) with a
## machined bell ring and a four-screw prop clamp; 15 x 5 fixed carbon props
## (two blades, T-motor shape: 36 mm widest at a third of the radius, a rounded,
## slightly swept tip; pitch is the true 5 inch helix, flattened at the
## root); a finned ESC tied under each arm by the motor, its phase leads up
## into the mount and its power pair along the tube to the hub; a nav light
## on the end of each arm (port red, starboard green, white behind); a
## landing leg clamped under each arm (18 mm tube, splayed out to the sim's
## foot) with a brace to the bottom plate and a 150 mm T-foot with rubber
## caps; on top a battery tray on standoffs with two 6S 11 Ah packs
## (160 x 68 x 58 mm) side by side, two velcro straps, balance leads and
## XT90 plugs; the flight controller under a white dome at the front with
## its status light; a folding GPS/compass mast at the back (puck 80 mm,
## top 212 mm above the centre of mass) with its arrow forward; between the
## plates the power board, the receiver and the telemetry radio; an FPV
## camera in an aluminium bracket in the nose; underneath two 16 mm payload
## rails on four clamps with the tow release hung between them (a servo, its
## horn and pushrod, and a slotted bracket whose latch pin is the sim's tow
## hook); two telemetry antennae down at the back and the receiver's two
## wires along the rear legs.
##
## Everything comes from the sim (crates/core/src/airframe.rs, `heavy()`):
## the rotor hubs (`layout`), the prop radius, the height it stands at
## (`stance`: the rubber caps of the T-feet touch the ground there, the feet
## sit at 0.8 of the rotor radius as the sim's contact points do) and the
## tow hook. Hubs 50 mm above the centre of mass, so the plates come out
## around it and the packs above.
##
## Counts (built at the sim's measures): body 65,622 triangles / 62,588
## vertices (with LODs); the bell 3,184 / 3,224 (four of it); each prop
## 600 / 484 (two kinds); 80,758 triangles drawn in all. Draw calls: body 1, per rotor bell 1 + prop 1 + blur disc 1
## (13 in all, as the Kayoumini's).
##
## Colours: carbon black with the weave, black anodised clamps, red locking
## sleeves, gunmetal motors with a machined ring, silver heat sinks, a white
## dome and GPS puck, packs dark grey with a blue band, XT90s yellow. The
## props: the front pair orange (to tell the nose), the rear carbon black.
##
## What moves: the four bells with their props (spun by drone_model.gd's
## `update`, as on every quad: a negative turn about +Y for the layout's
## +1, the blades blurring into the disc). Nothing else moves.
##
## Integration (drone_model.gd), beside `setup_air75`:
##
##   const Heavy := preload("res://craft_heavy.gd")
##
##   ## The heavy lifter.
##   func setup_heavy(layout: PackedVector4Array, prop_radius: float, stance: float, tow_hook: Vector3) -> void:
##       _assemble(Heavy.build(layout, prop_radius, stance, tow_hook), layout, prop_radius)
##
## and in main.gd `build_model`, before the last `else`:
##
##   elif craft.get_airframe() == "heavy":
##       built.setup_heavy(craft.get_rotor_layout(), craft.get_prop_radius(), craft.get_stance(), craft.get_tow_hook())

const Kit := preload("res://craft_kit.gd")

# Colours (sRGB): change them here.
const CARBON := Color(0.035, 0.036, 0.04)
const TUBE := Color(0.03, 0.03, 0.034)
const ALU := Color(0.085, 0.085, 0.095)
const SLEEVE := Color(0.60, 0.06, 0.05)
const SCREW := Color(0.50, 0.51, 0.53)
const MOTOR_BASE := Color(0.08, 0.08, 0.09)
const MOTOR_BELL := Color(0.11, 0.11, 0.12)
const BELL_RING := Color(0.62, 0.63, 0.65)
const MOTOR_WINDING := Color(0.72, 0.38, 0.16)
const ESC := Color(0.05, 0.05, 0.055)
const HEATSINK := Color(0.55, 0.56, 0.58)
const WIRE := Color(0.03, 0.03, 0.03)
const WIRE_PLUS := Color(0.70, 0.05, 0.04)
const WIRE_SIGNAL := Color(0.85, 0.85, 0.80)
const TIE := Color(0.04, 0.04, 0.04)
const RUBBER := Color(0.05, 0.05, 0.05)
const DOME := Color(0.86, 0.87, 0.88)
const PACK := Color(0.10, 0.10, 0.11)
const PACK_LABEL := Color(0.10, 0.28, 0.62)
const STRAP := Color(0.06, 0.06, 0.07)
const XT90 := Color(0.93, 0.70, 0.08)
const PLUG := Color(0.90, 0.89, 0.84)
const GPS := Color(0.88, 0.88, 0.86)
const GPS_ARROW := Color(0.08, 0.08, 0.09)
const BOARD := Color(0.025, 0.03, 0.035)
const CHIP := Color(0.07, 0.07, 0.075)
const CAMERA := Color(0.03, 0.03, 0.035)
const GLASS := Color(0.03, 0.04, 0.08)
const ANTENNA := Color(0.04, 0.04, 0.045)
const SMA := Color(0.85, 0.66, 0.28)
const SERVO := Color(0.06, 0.06, 0.07)
const HORN := Color(0.90, 0.90, 0.88)
const NAV_PORT := Color(1.0, 0.06, 0.03)
const NAV_STARBOARD := Color(0.10, 1.0, 0.25)
const NAV_TAIL := Color(1.0, 1.0, 0.92)
const STATUS := Color(0.2, 0.65, 1.0)
const PROP_FRONT := Color(1.0, 0.42, 0.05)
const PROP_REAR := Color(0.045, 0.045, 0.05)

# Measures, mm. Typical of the class; the hub height and what hangs off it
# are fitted to the sim's.
const PLATE := 3.0
const PLATE_SIZE := Vector2(200.0, 300.0)
## Between the plates: the arm clamps fill it.
const GAP := 35.5
const ARM_RADIUS := 12.5
## Where the arm tube starts inside the hub, its clamp ends, the hinge is,
## the leg is clamped, the ESC sits, measured from the middle along the arm.
const ARM_FROM := 92.0
const CLAMP_TO := 168.0
const HINGE := 186.0
const SLEEVE_AT := 206.0
const LEG_AT := 275.0
const ESC_AT := 336.0
const BELL_RADIUS := 28.0
const PROP_HUB := 10.0
const PACK_SIZE := Vector3(68.0, 58.0, 160.0)
const FOOT_WIDE := 150.0
const RAIL_RADIUS := 8.0
const LENS_TILT := 10.0


## The meshes of it: `layout` is `Drone.get_rotor_layout()`, `prop_radius`,
## `stance` and `tow_hook` in metres as the sim gives them.
static func build(layout: PackedVector4Array, prop_radius: float, stance: float, tow_hook := Vector3(0.0, -0.12, 0.0)) -> Dictionary:
	var k := Kit.new()
	var radius := prop_radius * 1000.0
	var hub := layout[0].y * 1000.0
	var floor_y := -stance * 1000.0
	var hook := tow_hook * 1000.0
	# Down from the hubs: prop seat, bell, motor plate, tube, plates.
	var seat := hub - 0.5 * PROP_HUB
	var mount_top := seat - 32.5
	var tube_y := mount_top - PLATE - 13.5
	var top0 := tube_y + 18.0
	var top1 := top0 + PLATE
	var bot1 := top0 - GAP
	var bot0 := bot1 - PLATE
	var motors: Array[Vector2] = []
	for rotor in layout:
		motors.append(Vector2(rotor.x, rotor.z) * 1000.0)

	# The two centre plates: a long middle and a lug out to each arm clamp,
	# lightened, the bolts of the clamps through them.
	var shapes: Array = [Kit.rounded_rect(Vector2.ZERO, PLATE_SIZE, 34.0)]
	for motor in motors:
		var d := motor.normalized()
		shapes.append(Kit.slot(d * 60.0, d * (CLAMP_TO - 26.0), 33.0))
	var outline := Kit.filleted(Kit.joined(shapes), 14.0)
	var bolts: Array[Vector2] = []
	for motor in motors:
		var d := motor.normalized()
		var t := Vector2(d.y, -d.x)
		for r: float in [ARM_FROM + 22.0, CLAMP_TO - 14.0]:
			for s: float in [-1.0, 1.0]:
				bolts.append(d * r + t * s * 15.0)
	for top: bool in [false, true]:
		var holes: Array = []
		for b in bolts:
			holes.append(Kit.circle(b, 1.7, 8))
		for side: float in [-1.0, 1.0]:
			holes.append(Kit.slot(Vector2(-42.0, side * 118.0), Vector2(42.0, side * 118.0), 11.0))
			holes.append(Kit.slot(Vector2(side * 66.0, -38.0), Vector2(side * 66.0, 38.0), 9.0))
		if top:
			holes.append(Kit.rounded_rect(Vector2(0.0, 0.0), Vector2(46.0, 70.0), 10.0))
		else:
			holes.append(Kit.rounded_rect(Vector2(0.0, 0.0), Vector2(56.0, 56.0), 12.0))
			for s: float in [-1.0, 1.0]:
				holes.append(Kit.slot(Vector2(s * 30.0, -78.0), Vector2(s * 30.0, -58.0), 6.0))
				holes.append(Kit.slot(Vector2(s * 30.0, 58.0), Vector2(s * 30.0, 78.0), 6.0))
		k.place()
		k.paint(CARBON, 0.35, 0.0, Kit.WEAVE)
		if top:
			k.extrude(outline, top0, top1, 0.5, holes)
		else:
			k.extrude(outline, bot0, bot1, 0.5, holes)
	# Standoffs where no clamp holds the plates apart.
	for at: Vector2 in [Vector2(-74.0, -132.0), Vector2(74.0, -132.0), Vector2(-74.0, 132.0), Vector2(74.0, 132.0), Vector2(-90.0, 0.0), Vector2(90.0, 0.0)]:
		k.place(Vector3(at.x, 0.0, at.y))
		k.paint(ALU, 0.4, 0.8)
		k.lathe(PackedVector2Array([Vector2(0.0, bot1), Vector2(4.0, bot1), Vector2(4.0, top0), Vector2(0.0, top0)]), 6)
		_screw(k, top1, 1.0)
		_screw(k, bot0, -1.0)

	# Between the plates: the power board with the ESC leads soldered on,
	# the receiver and the telemetry radio, the bus to the dome.
	k.paint(ALU, 0.5, 0.6)
	for at: Vector2 in [Vector2(-38, -38), Vector2(38, -38), Vector2(-38, 38), Vector2(38, 38)]:
		k.place(Vector3(at.x, 0.0, at.y))
		k.lathe(PackedVector2Array([Vector2(0.0, bot1), Vector2(2.5, bot1), Vector2(2.5, bot1 + 6.0), Vector2(0.0, bot1 + 6.0)]), 6)
	k.place(Vector3(0.0, bot1 + 6.8, 0.0))
	k.paint(BOARD, 0.5)
	k.box(Vector3(90.0, 1.6, 90.0), 5.0)
	k.paint(CHIP, 0.4)
	for part: Array in [[Vector3(0.0, 2.2, -20.0), Vector3(36.0, 2.8, 14.0)], [Vector3(-24.0, 1.5, 22.0), Vector3(10.0, 1.4, 10.0)], [Vector3(24.0, 1.5, 22.0), Vector3(10.0, 1.4, 10.0)]]:
		k.place(Vector3(0.0, bot1 + 6.8, 0.0) + (part[0] as Vector3))
		k.box(part[1], 1.0)
	k.paint(SCREW, 0.35, 0.9)
	for motor in motors:
		var pad := motor.normalized() * 50.0
		for s: float in [-1.0, 1.0]:
			k.place(Vector3(pad.x + s * 5.0, bot1 + 8.2, pad.y))
			k.box(Vector3(7.0, 1.2, 9.0), 1.0)
	k.place(Vector3(-40.0, bot1 + 9.0, 70.0))
	k.paint(SERVO, 0.6)
	k.box(Vector3(26.0, 12.0, 40.0), 2.0, 0.6)
	k.place(Vector3(40.0, bot1 + 10.0, 70.0))
	k.paint(Color(0.05, 0.10, 0.18), 0.5)
	k.box(Vector3(30.0, 14.0, 46.0), 3.0, 0.8)
	k.place()
	k.paint(WIRE, 0.6)
	for x: float in [-4.0, 0.0, 4.0]:
		k.wire(Kit.smooth(PackedVector3Array([Vector3(x, bot1 + 10.0, -12.0), Vector3(x, bot1 + 18.0, -40.0), Vector3(x, top0 - 4.0, -70.0), Vector3(x, top1 + 4.0, -96.0)]), 3), 1.0, 5)

	# The arms, each with its clamp in the hub, the folding joint, the leg,
	# the ESC and its leads, the motor mount, the motor's still parts and
	# the nav light.
	var tube_section := Kit.circle(Vector2.ZERO, ARM_RADIUS, 28)
	var mid_y := 0.5 * (top0 + bot1)
	for motor in motors:
		var d2 := motor.normalized()
		var d := Vector3(d2.x, 0.0, d2.y)
		var t := Vector3(d.z, 0.0, -d.x)
		var reach := motor.length()
		var turn := Basis(Vector3.UP, atan2(d.x, d.z))
		var on_arm := func(r: float, y: float, across := 0.0) -> Vector3:
			return d * r + t * across + Vector3.UP * y

		k.place()
		k.paint(TUBE, 0.22, 0.0, Kit.WEAVE)
		k.sweep(PackedVector3Array([on_arm.call(ARM_FROM, tube_y), on_arm.call(reach + 22.0, tube_y)]), tube_section)

		# The clamp in the hub: a block from plate to plate, its bolts.
		k.at = Transform3D(turn, on_arm.call(0.5 * (ARM_FROM + CLAMP_TO), mid_y))
		k.paint(ALU, 0.42, 0.8)
		k.box(Vector3(44.0, GAP, CLAMP_TO - ARM_FROM), 3.0, 1.2)
		# The joint: two ears above and below the tube with the hinge pin
		# through them to one side, then the locking sleeve that holds it
		# straight.
		for s in [-1.0, 1.0]:
			k.at = Transform3D(turn, on_arm.call(HINGE, tube_y + s * (ARM_RADIUS + 2.5), 2.0))
			k.paint(ALU, 0.42, 0.8)
			k.box(Vector3(34.0, 5.0, 36.0), 5.0, 0.8)
		k.at = Transform3D(turn, on_arm.call(HINGE, tube_y, -ARM_RADIUS - 1.5))
		k.box(Vector3(3.0, 2.0 * ARM_RADIUS, 30.0), 1.0, 0.4)
		k.place(on_arm.call(HINGE + 8.0, tube_y - ARM_RADIUS - 6.0, 14.0))
		k.paint(SCREW, 0.3, 0.9)
		k.lathe(PackedVector2Array([Vector2(0.0, -1.5), Vector2(3.0, -1.5), Vector2(3.0, 2.0 * ARM_RADIUS + 13.5), Vector2(0.0, 2.0 * ARM_RADIUS + 13.5)]), 10)
		k.lathe(PackedVector2Array([Vector2(0.0, 2.0 * ARM_RADIUS + 12.0), Vector2(5.2, 2.0 * ARM_RADIUS + 12.0), Vector2(5.2, 2.0 * ARM_RADIUS + 15.0), Vector2(4.6, 2.0 * ARM_RADIUS + 15.6), Vector2(0.0, 2.0 * ARM_RADIUS + 15.6)]), 12)
		k.lathe(PackedVector2Array([Vector2(0.0, -4.0), Vector2(5.2, -4.0), Vector2(5.2, 0.0), Vector2(0.0, 0.0)]), 6)
		k.place()
		k.paint(SLEEVE, 0.35, 0.75)
		var knurl := PackedVector2Array()
		for s in 48:
			knurl.append(Vector2.from_angle(TAU * s / 48.0) * (18.6 if s % 2 == 0 else 17.6))
		k.sweep(PackedVector3Array([on_arm.call(SLEEVE_AT, tube_y), on_arm.call(SLEEVE_AT + 18.0, tube_y)]), knurl)
		k.place(on_arm.call(SLEEVE_AT + 18.0, tube_y), d)
		k.lathe(PackedVector2Array([Vector2(ARM_RADIUS, 0.0), Vector2(17.6, 0.0), Vector2(17.6, 8.0), Vector2(15.0, 12.0), Vector2(ARM_RADIUS, 12.0)]), 32)
		k.place(on_arm.call(SLEEVE_AT, tube_y), -d)
		k.lathe(PackedVector2Array([Vector2(ARM_RADIUS, 0.0), Vector2(17.6, 0.0), Vector2(17.6, 2.0), Vector2(16.0, 4.0), Vector2(ARM_RADIUS, 4.0)]), 32)

		# The leg: a clamp under the tube with its socket, the tube splayed
		# out to the foot, a brace in to the bottom plate, the T-foot.
		var foot := Vector3(motor.x * 0.8, floor_y + 11.0, motor.y * 0.8)
		k.at = Transform3D(turn, on_arm.call(LEG_AT, tube_y - 3.0))
		k.paint(ALU, 0.42, 0.8)
		k.box(Vector3(32.0, 33.0, 30.0), 5.0, 1.0)
		var leg_top: Vector3 = on_arm.call(LEG_AT, tube_y - 19.0)
		var leg_dir := (foot - leg_top).normalized()
		k.place(leg_top - leg_dir * 2.0, leg_dir)
		k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(12.5, 0.0), Vector2(12.5, 28.0), Vector2(10.5, 31.0), Vector2(0.0, 31.0)]), 20)
		k.place()
		k.paint(TUBE, 0.22, 0.0, Kit.WEAVE)
		k.wire(PackedVector3Array([leg_top, foot]), 9.0, 20)
		var brace_top: Vector3 = on_arm.call(CLAMP_TO - 22.0, bot0 - 6.0)
		var brace_low := leg_top.lerp(foot, 0.42)
		k.wire(PackedVector3Array([brace_top, brace_low]), 5.0, 12)
		k.paint(ALU, 0.42, 0.8)
		k.at = Transform3D(turn, brace_top + Vector3(0.0, 2.0, 0.0))
		k.box(Vector3(20.0, 10.0, 22.0), 3.0, 0.8)
		var brace_dir := (brace_low - brace_top).normalized()
		k.place(brace_low - brace_dir * 18.0, brace_dir)
		k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(7.5, 0.0), Vector2(7.5, 12.0), Vector2(0.0, 12.0)]), 12)
		k.place(brace_low - leg_dir * 12.0, leg_dir)
		k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(11.5, 0.0), Vector2(11.5, 24.0), Vector2(0.0, 24.0)]), 16)
		# The T-foot.
		k.place(foot - leg_dir * 26.0, leg_dir)
		k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(11.5, 0.0), Vector2(11.5, 26.0), Vector2(0.0, 26.0)]), 16)
		k.place(foot - t * 18.0, t)
		k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(10.5, 0.0), Vector2(10.5, 36.0), Vector2(0.0, 36.0)]), 20)
		k.place()
		k.paint(TUBE, 0.22, 0.0, Kit.WEAVE)
		k.wire(PackedVector3Array([foot - t * (0.5 * FOOT_WIDE - 6.0), foot + t * (0.5 * FOOT_WIDE - 6.0)]), 8.0, 18)
		k.paint(RUBBER, 0.95)
		for s: float in [-1.0, 1.0]:
			k.place(foot + t * s * (0.5 * FOOT_WIDE - 14.0), t * s)
			k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(11.0, 0.0), Vector2(11.0, 9.0), Vector2(10.0, 12.0), Vector2(7.0, 13.6), Vector2(0.0, 14.0)]), 20)

		# The ESC under the tube with its fins, tied on; the phase leads up
		# into the mount, the power pair and signal lead in to the hub.
		var esc_y := tube_y - ARM_RADIUS - 8.0
		k.at = Transform3D(turn, on_arm.call(ESC_AT, esc_y))
		k.paint(ESC, 0.7)
		k.box(Vector3(32.0, 14.0, 72.0), 4.0, 1.5)
		k.paint(HEATSINK, 0.45, 0.8)
		for f in 7:
			k.at = Transform3D(turn, on_arm.call(ESC_AT, esc_y - 9.5, -13.5 + 4.5 * f))
			k.box(Vector3(1.6, 6.0, 62.0), 0.0, 0.3)
		k.place()
		k.paint(TIE, 0.8)
		for r: float in [ESC_AT - 24.0, ESC_AT + 24.0]:
			var loop := PackedVector3Array()
			for p in Kit.rounded_rect(Vector2(0.0, 0.5 * (tube_y + ARM_RADIUS + esc_y - 7.0)), Vector2(34.4, tube_y + ARM_RADIUS - esc_y + 7.8), 8.0):
				loop.append(on_arm.call(r, p.y, p.x))
			k.sweep(loop, Kit.strip(1.2, 4.5), d, true)
		k.place()
		for w in 3:
			k.paint([Color(0.04, 0.04, 0.04), Color(0.12, 0.25, 0.55), Color(0.75, 0.60, 0.10)][w], 0.5)
			var a := -5.0 + 5.0 * w
			k.wire(Kit.smooth(PackedVector3Array([on_arm.call(ESC_AT + 36.0, esc_y, a), on_arm.call(ESC_AT + 48.0, esc_y + 1.0, a), on_arm.call(reach - 30.0, tube_y - 16.0, a * 0.6), on_arm.call(reach - 22.0, tube_y - 14.0, a * 0.6)]), 3), 1.6, 6)
		var wire_y := tube_y - ARM_RADIUS - 2.4
		var leads: Array = [[WIRE_PLUS, -3.0, 2.3], [WIRE, 3.0, 2.3], [WIRE_SIGNAL, 0.0, 0.9]]
		for lead: Array in leads:
			k.paint(lead[0], 0.5)
			var a: float = lead[1]
			var path := PackedVector3Array([
				on_arm.call(ESC_AT - 36.0, esc_y + 2.0, a), on_arm.call(ESC_AT - 48.0, wire_y, a), on_arm.call(SLEEVE_AT + 40.0, wire_y, a), on_arm.call(SLEEVE_AT + 30.0, wire_y - 6.0, a),
				on_arm.call(SLEEVE_AT, wire_y - 8.0, a), on_arm.call(CLAMP_TO + 6.0, wire_y - 6.0, a), on_arm.call(CLAMP_TO - 8.0, bot0 - 4.0, a), on_arm.call(70.0, bot0 - 3.0, a),
				on_arm.call(56.0, bot1 + 8.2, a),
			])
			k.wire(Kit.smooth(path, 3), lead[2], 6)
		k.paint(TIE, 0.8)
		for r: float in [LEG_AT - 28.0, ESC_AT - 52.0]:
			var loop := PackedVector3Array()
			for p in Kit.rounded_rect(Vector2(0.0, tube_y - 2.4), Vector2(2.0 * ARM_RADIUS + 1.2, 2.0 * ARM_RADIUS + 6.4), ARM_RADIUS - 1.0):
				loop.append(on_arm.call(r, p.y, p.x))
			k.sweep(loop, Kit.strip(1.2, 4.0), d, true)

		# The motor mount: a clamp on the tube's end, the carbon plate on
		# it, the pinch bolts; the end cap.
		k.at = Transform3D(turn, on_arm.call(reach, 0.5 * (mount_top - PLATE + tube_y - ARM_RADIUS - 5.0)))
		k.paint(ALU, 0.42, 0.8)
		k.box(Vector3(36.0, mount_top - PLATE - tube_y + ARM_RADIUS + 5.0, 46.0), 6.0, 1.2)
		for s: float in [-1.0, 1.0]:
			k.place(on_arm.call(reach + s * 14.0, tube_y - 10.0, -18.0), -t)
			k.paint(SCREW, 0.3, 0.9)
			k.lathe(PackedVector2Array([Vector2(0.0, -0.5), Vector2(2.8, -0.5), Vector2(2.8, 2.6), Vector2(0.0, 2.6)]), 10)
		var plate_holes: Array = [Kit.circle(Vector2.ZERO, 8.0, 16)]
		for s in 4:
			plate_holes.append(Kit.circle(Vector2.from_angle(PI * 0.25 + PI * 0.5 * s) * 15.0, 1.7, 8))
			plate_holes.append(Kit.slot(Vector2.from_angle(PI * 0.5 * s) * 17.0, Vector2.from_angle(PI * 0.5 * s) * 25.0, 3.0))
		k.at = Transform3D(turn, Vector3(motor.x, 0.0, motor.y))
		k.paint(CARBON, 0.35, 0.0, Kit.WEAVE)
		k.extrude(Kit.filleted(Kit.joined([Kit.circle(Vector2.ZERO, 33.0, 40), Kit.rounded_rect(Vector2(0.0, -24.0), Vector2(36.0, 30.0), 4.0)]), 4.0),
			mount_top - PLATE, mount_top, 0.4, plate_holes)
		k.place(on_arm.call(reach + 27.0, tube_y), d)
		k.paint(RUBBER, 0.7)
		k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(ARM_RADIUS + 0.5, 0.0), Vector2(ARM_RADIUS + 0.5, 3.0), Vector2(ARM_RADIUS - 1.5, 5.0), Vector2(0.0, 5.0)]), 24)
		# The nav light on the end of the mount, looking out and down.
		var light := NAV_TAIL
		if motor.y < 0.0:
			light = NAV_PORT if motor.x < 0.0 else NAV_STARBOARD
		k.at = Transform3D(turn, on_arm.call(reach + 30.0, tube_y - 18.0))
		k.paint(ALU, 0.5, 0.6)
		k.box(Vector3(32.0, 12.0, 10.0), 2.5, 0.5)
		k.at = Transform3D(turn, on_arm.call(reach + 35.6, tube_y - 18.0))
		k.paint(light, 0.3, 0.0, Kit.GLOW)
		k.box(Vector3(27.0, 8.0, 1.4), 0.6)
		k.at = Transform3D(turn, on_arm.call(reach + 30.0, tube_y - 24.6))
		k.box(Vector3(26.0, 1.4, 8.0), 0.6)
		# The motor's still parts: the base flange and its screws, the
		# windings inside the bell.
		k.place(Vector3(motor.x, 0.0, motor.y))
		k.paint(MOTOR_BASE, 0.4, 0.85)
		k.lathe(PackedVector2Array([Vector2(0.0, mount_top), Vector2(25.0, mount_top), Vector2(26.0, mount_top + 1.0), Vector2(26.0, mount_top + 3.0), Vector2(21.0, mount_top + 4.5), Vector2(0.0, mount_top + 4.5)]), 36)
		k.paint(MOTOR_WINDING, 0.45, 0.7)
		k.lathe(PackedVector2Array([Vector2(0.0, mount_top + 4.5), Vector2(23.5, mount_top + 4.5), Vector2(24.0, mount_top + 6.0), Vector2(24.0, seat - 5.0), Vector2(0.0, seat - 5.0)]), 24)

	# The battery tray on its standoffs, two packs side by side with their
	# leads, plugs and straps.
	var tray0 := top1 + 10.0
	var tray1 := tray0 + 2.5
	var tray_z := 38.0
	var tray_size := Vector2(150.0, 166.0)
	for at: Vector2 in [Vector2(-50, tray_z - 70.0), Vector2(50, tray_z - 70.0), Vector2(-50, tray_z + 70.0), Vector2(50, tray_z + 70.0)]:
		k.place(Vector3(at.x, 0.0, at.y))
		k.paint(ALU, 0.4, 0.8)
		k.lathe(PackedVector2Array([Vector2(0.0, top1), Vector2(3.5, top1), Vector2(3.5, tray0), Vector2(0.0, tray0)]), 6)
		_screw(k, tray1, 1.0)
	var tray_holes: Array = []
	for s: float in [-1.0, 1.0]:
		for z: float in [-40.0, 40.0]:
			tray_holes.append(Kit.slot(Vector2(s * 50.0, tray_z + z - 18.0), Vector2(s * 50.0, tray_z + z + 18.0), 7.0))
	k.place()
	k.paint(CARBON, 0.35, 0.0, Kit.WEAVE)
	k.extrude(Kit.rounded_rect(Vector2(0.0, tray_z), tray_size, 12.0), tray0, tray1, 0.4, tray_holes)
	var pack_y := tray1 + 1.0 + 0.5 * PACK_SIZE.y
	var pack_z := tray_z - 3.0
	var pack_back := pack_z + 0.5 * PACK_SIZE.z
	for s: float in [-1.0, 1.0]:
		var x := s * (0.5 * PACK_SIZE.x + 2.5)
		k.place(Vector3(x, pack_y, pack_z))
		k.paint(PACK, 0.45, 0.15)
		k.box(PACK_SIZE, 6.0, 2.5)
		k.paint(PACK_LABEL, 0.5)
		k.place(Vector3(x, pack_y, pack_z - 10.0))
		k.box(Vector3(PACK_SIZE.x + 0.4, PACK_SIZE.y + 0.4, 70.0), 6.2)
		k.place(Vector3(x, tray1 + 0.5, pack_z))
		k.paint(RUBBER, 0.9)
		k.box(Vector3(PACK_SIZE.x - 6.0, 1.0, PACK_SIZE.z - 20.0), 3.0)
		# The main leads out of the back, down to the XT90 pair, and the
		# harness from there in through the top plate.
		k.place()
		for w: float in [-1.0, 1.0]:
			k.paint(WIRE_PLUS if w < 0.0 else WIRE, 0.5)
			var lx := x + w * 7.0
			k.wire(Kit.smooth(PackedVector3Array([
				Vector3(lx, pack_y + 10.0, pack_back - 3.0), Vector3(lx, pack_y + 12.0, pack_back + 6.0), Vector3(lx, pack_y - 6.0, pack_back + 14.0),
				Vector3(lx * 0.9 + s * 2.0, tray1 + 10.0, pack_back + 17.0),
			]), 3), 3.0, 8)
		k.place(Vector3(x * 0.9 + s * 2.0, tray1 + 2.0, pack_back + 17.0))
		k.paint(XT90, 0.5)
		k.box(Vector3(22.0, 12.0, 18.0), 2.0, 0.6)
		k.place(Vector3(x * 0.9 + s * 2.0, tray1 + 2.0, pack_back + 33.0))
		k.box(Vector3(23.0, 13.0, 16.0), 2.5, 0.6)
		k.place()
		for w: float in [-1.0, 1.0]:
			k.paint(WIRE_PLUS if w < 0.0 else WIRE, 0.5)
			var lx := x * 0.9 + s * 2.0 + w * 6.0
			k.wire(Kit.smooth(PackedVector3Array([
				Vector3(lx, tray1 + 2.0, pack_back + 40.0), Vector3(lx, tray1 - 2.0, pack_back + 48.0), Vector3(lx * 0.5, top1 + 3.0, pack_back + 40.0),
				Vector3(w * 3.0, top1 + 2.0, 126.0), Vector3(w * 3.0, top0 - 6.0, 118.0),
			]), 3), 3.0, 8)
		# The balance lead: a ribbon of seven out of the back, tucked under
		# the strap, its plug.
		var ribbon := PackedVector3Array([
			Vector3(x - s * 20.0, pack_y + 22.0, pack_back - 1.0), Vector3(x - s * 20.0, pack_y + 30.0, pack_back + 4.0),
			Vector3(x - s * 20.0, pack_y + 0.5 * PACK_SIZE.y + 1.2, pack_back - 12.0), Vector3(x - s * 18.0, pack_y + 0.5 * PACK_SIZE.y + 1.2, pack_back - 40.0),
		])
		k.paint(Color(0.12, 0.12, 0.12), 0.6)
		k.sweep(Kit.smooth(ribbon, 3), Kit.strip(9.0, 1.4), Vector3.ZERO, false, true)
		k.place(Vector3(x - s * 18.0, pack_y + 0.5 * PACK_SIZE.y + 3.0, pack_back - 50.0))
		k.paint(PLUG, 0.6)
		k.box(Vector3(18.0, 5.0, 10.0), 0.8)
	k.paint(STRAP, 0.9)
	for z: float in [pack_z - 42.0, pack_z + 42.0]:
		k.place()
		var loop := PackedVector3Array()
		var low := tray0 - 0.6
		var high := pack_y + 0.5 * PACK_SIZE.y + 0.9
		for p in Kit.rounded_rect(Vector2(0.0, 0.5 * (low + high)), Vector2(2.0 * PACK_SIZE.x + 8.0, high - low), 5.0):
			loop.append(Vector3(p.x, p.y, z))
		k.sweep(loop, Kit.strip(1.4, 20.0), Vector3.BACK, true)
		k.place(Vector3(0.0, high + 1.0, z))
		k.paint(Color(0.55, 0.56, 0.58), 0.4, 0.8)
		k.box(Vector3(30.0, 2.0, 24.0), 2.0)
		k.paint(STRAP, 0.9)

	# The flight controller under its dome at the front, with its light.
	var dome_z := -102.0
	k.place(Vector3(0.0, 0.0, dome_z))
	k.paint(ALU, 0.45, 0.6)
	k.lathe(PackedVector2Array([Vector2(0.0, top1), Vector2(46.0, top1), Vector2(46.0, top1 + 4.0), Vector2(0.0, top1 + 4.0)]), 40)
	k.paint(DOME, 0.35, 0.0)
	var dome := PackedVector2Array([Vector2(0.0, top1 + 4.0), Vector2(44.0, top1 + 4.0)])
	for s in range(1, 10):
		var a := 0.5 * PI * s / 9.0
		dome.append(Vector2(44.0 * cos(a), top1 + 8.0 + 34.0 * sin(a)))
	k.lathe(dome, 40, true, false)
	k.place(Vector3(0.0, top1 + 14.0, dome_z - 42.6), Vector3.FORWARD)
	k.paint(STATUS, 0.3, 0.0, Kit.GLOW)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(4.0, 0.0), Vector2(4.0, 1.6), Vector2(0.0, 2.4)]), 12)

	# The GPS mast at the back: a folding base, the tube, the puck with its
	# arrow forward.
	var mast := Vector3(0.0, 0.0, 140.0)
	var puck_y := top1 + 178.0
	k.place(mast + Vector3(0.0, top1 + 6.0, 0.0))
	k.paint(ALU, 0.42, 0.8)
	k.box(Vector3(26.0, 12.0, 26.0), 4.0, 1.0)
	for s: float in [-1.0, 1.0]:
		k.place(mast + Vector3(s * 8.0, top1 + 20.0, 0.0))
		k.box(Vector3(4.0, 18.0, 18.0), 2.0, 0.5)
	k.place(mast + Vector3(-12.0, top1 + 22.0, 0.0), Vector3.RIGHT)
	k.paint(SCREW, 0.3, 0.9)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(3.0, 0.0), Vector2(3.0, 24.0), Vector2(0.0, 24.0)]), 10)
	k.place(mast)
	k.paint(TUBE, 0.22, 0.0, Kit.WEAVE)
	k.lathe(PackedVector2Array([Vector2(0.0, top1 + 14.0), Vector2(5.0, top1 + 14.0), Vector2(5.0, puck_y - 6.0), Vector2(0.0, puck_y - 6.0)]), 16)
	k.paint(ALU, 0.42, 0.8)
	k.lathe(PackedVector2Array([Vector2(0.0, puck_y - 14.0), Vector2(8.0, puck_y - 14.0), Vector2(8.0, puck_y - 4.0), Vector2(20.0, puck_y - 3.0), Vector2(20.0, puck_y), Vector2(0.0, puck_y)]), 24)
	k.paint(GPS, 0.5)
	var puck := PackedVector2Array([Vector2(0.0, puck_y), Vector2(38.0, puck_y), Vector2(40.0, puck_y + 3.0), Vector2(40.0, puck_y + 10.0)])
	for s in range(1, 7):
		var a := 0.5 * PI * s / 6.0
		puck.append(Vector2(40.0 - 8.0 * sin(a), puck_y + 10.0 + 6.0 * sin(a) - 2.0 * (1.0 - cos(a))))
	puck.append(Vector2(0.0, puck_y + 16.4))
	k.lathe(puck, 40, true, false)
	k.place(mast + Vector3(0.0, puck_y + 16.3, 0.0))
	k.paint(GPS_ARROW, 0.5)
	k.extrude(PackedVector2Array([Vector2(0.0, -18.0), Vector2(10.0, -2.0), Vector2(4.0, -2.0), Vector2(4.0, 14.0), Vector2(-4.0, 14.0), Vector2(-4.0, -2.0), Vector2(-10.0, -2.0)]), 0.0, 0.4)

	# The FPV camera in its bracket in the nose, between the plates.
	var tilt := deg_to_rad(LENS_TILT)
	var looks := Vector3(0.0, sin(tilt), -cos(tilt))
	var lens := Vector3(0.0, mid_y + 1.0, -PLATE_SIZE.y * 0.5 - 6.0)
	k.place(lens - looks * 20.0, looks)
	k.paint(CAMERA, 0.4, 0.3)
	k.box(Vector3(19.0, 19.0, 19.0), 2.0)
	k.place(lens - looks * 12.0, looks)
	k.paint(CAMERA, 0.3, 0.6)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(7.0, 0.0), Vector2(7.0, 8.0), Vector2(6.2, 11.0), Vector2(0.0, 11.0)]), 24)
	k.paint(GLASS, 0.05, 0.7)
	k.lathe(PackedVector2Array([Vector2(0.0, 10.8), Vector2(5.2, 10.8), Vector2(4.6, 11.6), Vector2(2.8, 12.1), Vector2(0.0, 12.3)]), 20, true, false)
	k.paint(ALU, 0.42, 0.8)
	for s: float in [-1.0, 1.0]:
		k.place(Vector3(s * 11.5, mid_y, lens.z + 16.0))
		k.box(Vector3(3.0, GAP, 30.0), 1.0, 0.4)
		k.place(Vector3(s * 13.0, mid_y + 1.0, lens.z + 9.0), Vector3(s, 0.0, 0.0))
		k.paint(SCREW, 0.3, 0.9)
		k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(2.8, 0.0), Vector2(2.8, 2.2), Vector2(0.0, 2.2)]), 10)
		k.paint(ALU, 0.42, 0.8)

	# Underneath: the payload rails on their clamps, the tow release hung
	# between them, the telemetry antennae at the back.
	var rail_y := bot0 - 26.0
	var rail_x := 46.0
	for x: float in [-rail_x, rail_x]:
		k.place()
		k.paint(TUBE, 0.22, 0.0, Kit.WEAVE)
		k.wire(PackedVector3Array([Vector3(x, rail_y, -170.0), Vector3(x, rail_y, 170.0)]), RAIL_RADIUS, 20)
		k.paint(RUBBER, 0.8)
		for s: float in [-1.0, 1.0]:
			k.place(Vector3(x, rail_y, s * 170.0), Vector3(0.0, 0.0, s))
			k.lathe(PackedVector2Array([Vector2(0.0, -2.0), Vector2(RAIL_RADIUS + 0.6, -2.0), Vector2(RAIL_RADIUS + 0.6, 4.0), Vector2(RAIL_RADIUS - 1.0, 6.0), Vector2(0.0, 6.0)]), 20)
		for z: float in [-112.0, 112.0]:
			k.place(Vector3(x, 0.5 * (bot0 + rail_y), z))
			k.paint(ALU, 0.42, 0.8)
			k.box(Vector3(22.0, bot0 - rail_y, 22.0), 4.0, 0.8)
			k.place(Vector3(x, rail_y, z - 10.0), Vector3.BACK)
			k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(12.0, 0.0), Vector2(12.0, 20.0), Vector2(0.0, 20.0)]), 24)
			k.place(Vector3(x, 0.0, z))
			_screw(k, rail_y - 12.0, -1.0)
	# The release's plate, clamped to the rails.
	var plate_y := rail_y - RAIL_RADIUS - 4.0
	for x: float in [-rail_x, rail_x]:
		for z: float in [-22.0, 22.0]:
			k.place(Vector3(x, rail_y, z - 7.0), Vector3.BACK)
			k.paint(ALU, 0.42, 0.8)
			k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(11.5, 0.0), Vector2(11.5, 14.0), Vector2(0.0, 14.0)]), 24)
			k.place(Vector3(x, rail_y - 9.0, z))
			k.box(Vector3(14.0, 10.0, 14.0), 2.0, 0.5)
	k.place()
	k.paint(CARBON, 0.35, 0.0, Kit.WEAVE)
	k.extrude(Kit.rounded_rect(Vector2(hook.x, hook.z), Vector2(2.0 * rail_x + 24.0, 64.0), 8.0), plate_y - 2.5, plate_y, 0.3,
		[Kit.rounded_rect(Vector2(hook.x - 30.0, hook.z), Vector2(14.0, 30.0), 4.0), Kit.rounded_rect(Vector2(hook.x + 34.0, hook.z), Vector2(10.0, 30.0), 4.0)])
	# The servo, upright under the plate, its output to the right; the
	# horn and the pushrod down to the latch.
	var servo_y := plate_y - 2.5 - 20.0
	k.place(Vector3(hook.x - 2.0, servo_y, hook.z))
	k.paint(SERVO, 0.6, 0.1)
	k.box(Vector3(20.0, 38.0, 40.0), 1.5, 0.5)
	k.place(Vector3(hook.x - 2.0, plate_y - 2.5 - 9.0, hook.z))
	k.box(Vector3(20.0, 2.5, 54.0), 1.0)
	k.place(Vector3(hook.x + 8.0, servo_y + 8.0, hook.z - 10.0), Vector3.RIGHT)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(6.0, 0.0), Vector2(6.0, 3.0), Vector2(0.0, 3.0)]), 16)
	k.at = Transform3D(Basis(Vector3.RIGHT, -0.35), Vector3(hook.x + 12.6, servo_y + 1.0, hook.z - 10.0))
	k.paint(HORN, 0.5)
	k.box(Vector3(2.0, 22.0, 6.0), 0.8)
	k.place()
	k.paint(SCREW, 0.3, 0.9)
	var rod_top := Vector3(hook.x + 14.0, servo_y - 8.0, hook.z - 6.0)
	var rod_low := Vector3(hook.x + 14.0, hook.y + 1.0, hook.z - 4.0)
	k.wire(PackedVector3Array([rod_top, rod_low, rod_low + Vector3(-8.0, 0.0, 0.0)]), 0.9, 6)
	k.paint(WIRE, 0.6)
	k.wire(Kit.smooth(PackedVector3Array([Vector3(hook.x - 2.0, servo_y + 12.0, hook.z + 20.0), Vector3(hook.x - 2.0, servo_y + 16.0, hook.z + 34.0), Vector3(hook.x - 20.0, plate_y + 2.0, hook.z + 40.0), Vector3(-20.0, bot0 - 3.0, 40.0), Vector3(-20.0, bot1 + 6.0, 30.0)]), 3), 1.4, 6)
	# The hook's bracket: two plates with a slot open at the back, the
	# latch pin across it at the sim's hook.
	var cheeks := Basis(Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0))
	var cheek := Kit.without(Kit.rounded_rect(Vector2(hook.z + 2.0, hook.y + 6.0), Vector2(36.0, 36.0), 5.0),
		Kit.slot(Vector2(hook.z, hook.y), Vector2(hook.z + 30.0, hook.y), 4.5))
	k.paint(ALU, 0.35, 0.85)
	for s: float in [-1.0, 1.0]:
		k.at = Transform3D(cheeks, Vector3.ZERO)
		k.extrude(cheek, hook.x + s * 6.0 - 1.5, hook.x + s * 6.0 + 1.5, 0.4)
	k.place(Vector3(hook.x, hook.y + 19.0, hook.z - 2.0))
	k.box(Vector3(15.0, 10.0, 30.0), 2.0, 0.5)
	k.place(hook + Vector3(-9.5, 0.0, 0.0), Vector3.RIGHT)
	k.paint(SCREW, 0.25, 0.95)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(2.6, 0.0), Vector2(2.6, 19.0), Vector2(0.0, 19.0)]), 12)
	k.lathe(PackedVector2Array([Vector2(0.0, -1.5), Vector2(4.2, -1.5), Vector2(4.2, 0.2), Vector2(0.0, 0.2)]), 12)
	# The telemetry antennae, down and out at the back.
	for s: float in [-1.0, 1.0]:
		var base := Vector3(s * 70.0, bot0, 138.0)
		var down := Vector3(s * 0.34, -0.94, 0.12).normalized()
		k.place(base, down)
		k.paint(SMA, 0.3, 0.9)
		k.lathe(PackedVector2Array([Vector2(0.0, -1.0), Vector2(5.5, -1.0), Vector2(5.5, 10.0), Vector2(0.0, 10.0)]), 6)
		k.paint(ANTENNA, 0.6)
		k.lathe(PackedVector2Array([Vector2(0.0, 10.0), Vector2(5.0, 10.0), Vector2(5.0, 22.0), Vector2(6.0, 24.0), Vector2(6.0, 112.0), Vector2(4.5, 118.0), Vector2(0.0, 119.0)]), 16)
	# The receiver's wires down the rear legs, tied on.
	for motor in motors:
		if motor.y < 0.0:
			continue
		var d := Vector3(motor.normalized().x, 0.0, motor.normalized().y)
		var foot := Vector3(motor.x * 0.8, floor_y + 11.0, motor.y * 0.8)
		var top: Vector3 = d * LEG_AT + Vector3.UP * (tube_y - 19.0)
		var along := (foot - top).normalized()
		var off := Vector3(d.z, 0.0, -d.x) * signf(motor.x) * -10.5
		k.place()
		k.paint(WIRE, 0.6)
		k.wire(Kit.smooth(PackedVector3Array([d * 120.0 + Vector3.UP * (bot0 - 2.0), top + off + along * 30.0, top + off + along * 130.0]), 4), 0.9, 5)
		k.paint(WIRE_SIGNAL, 0.6)
		k.wire(PackedVector3Array([top + off + along * 130.0, top + off + along * 160.0]), 0.6, 5)
		k.paint(TIE, 0.8)
		for at: float in [50.0, 110.0]:
			k.place(top + along * at, along)
			k.lathe(PackedVector2Array([Vector2(9.6, -2.0), Vector2(11.0, -2.0), Vector2(11.0, 2.0), Vector2(9.6, 2.0)]), 16)

	# What turns: the bell with its machined ring and open top, the shaft,
	# the prop clamp and its four screws, about the prop's middle.
	var bell := Kit.new()
	var s0 := -0.5 * PROP_HUB
	var rim := mount_top + 6.0 - hub
	var wall := BELL_RADIUS - 1.6
	bell.paint(MOTOR_BELL, 0.3, 0.85)
	bell.lathe(PackedVector2Array([Vector2(wall, rim), Vector2(BELL_RADIUS, rim), Vector2(BELL_RADIUS, rim + 8.0), Vector2(wall, rim + 8.0)]), 40)
	bell.paint(BELL_RING, 0.25, 0.95)
	bell.lathe(PackedVector2Array([Vector2(wall, rim + 8.0), Vector2(BELL_RADIUS, rim + 8.0), Vector2(BELL_RADIUS + 0.4, rim + 8.4), Vector2(BELL_RADIUS + 0.4, rim + 13.6), Vector2(BELL_RADIUS, rim + 14.0), Vector2(wall, rim + 14.0)]), 40)
	bell.paint(MOTOR_BELL, 0.3, 0.85)
	bell.lathe(PackedVector2Array([Vector2(wall, rim + 14.0), Vector2(BELL_RADIUS, rim + 14.0), Vector2(BELL_RADIUS, s0 - 4.0), Vector2(BELL_RADIUS - 1.5, s0 - 2.5), Vector2(wall - 1.0, s0 - 2.5), Vector2(wall - 1.0, s0 - 4.5), Vector2(wall, s0 - 4.5)]), 40)
	var openings: Array = [Kit.circle(Vector2.ZERO, 5.5, 12)]
	for s in 6:
		var opening := PackedVector2Array()
		for step in 6:
			opening.append(Vector2.from_angle(TAU * s / 6.0 + deg_to_rad(-20.0 + 8.0 * step)) * 22.5)
		for step in 4:
			opening.append(Vector2.from_angle(TAU * s / 6.0 + deg_to_rad(15.0 - 10.0 * step)) * 12.0)
		openings.append(opening)
	bell.extrude(Kit.circle(Vector2.ZERO, BELL_RADIUS - 2.4, 40), s0 - 4.5, s0 - 2.5, 0.3, openings)
	bell.lathe(PackedVector2Array([Vector2(5.5, s0 - 4.5), Vector2(11.0, s0 - 4.5), Vector2(11.0, s0), Vector2(5.5, s0)]), 24)
	bell.paint(SCREW, 0.3, 0.9)
	bell.lathe(PackedVector2Array([Vector2(0.0, s0 - 6.0), Vector2(5.0, s0 - 6.0), Vector2(5.0, -s0 + 6.0), Vector2(4.2, -s0 + 7.0), Vector2(0.0, -s0 + 7.0)]), 12)
	bell.lathe(PackedVector2Array([Vector2(0.0, -s0), Vector2(14.0, -s0), Vector2(14.0, -s0 + 2.0), Vector2(13.0, -s0 + 2.6), Vector2(0.0, -s0 + 2.6)]), 28)
	for s in 4:
		bell.place(Vector3(cos(PI * 0.25 + PI * 0.5 * s), 0.0, sin(PI * 0.25 + PI * 0.5 * s)) * 9.5)
		bell.lathe(PackedVector2Array([Vector2(0.0, -s0 + 2.6), Vector2(2.6, -s0 + 2.6), Vector2(2.6, -s0 + 4.8), Vector2(0.0, -s0 + 4.8)]), 8)

	# The props: 15 x 5 carbon, two blades: broad near the root, tapering to
	# a rounded tip, the true 5 inch helix flattened where it would be too
	# steep near the hub.
	var props: Array[ArrayMesh] = []
	var triangles := k.triangles() + 4 * bell.triangles()
	for lead: float in [1.0, -1.0]:
		var prop := Kit.new()
		prop.lathe(PackedVector2Array([Vector2(0.0, s0), Vector2(14.0, s0), Vector2(15.0, s0 + 1.0), Vector2(15.0, -s0 - 1.0), Vector2(14.0, -s0), Vector2(0.0, -s0)]), 24)
		for b in 2:
			prop.at = Transform3D(Basis(Vector3.UP, PI * b), Vector3.ZERO)
			prop.blade(12.0, radius,
				[[12.0, 18.0], [25.0, 28.0], [45.0, 35.5], [70.0, 36.5], [100.0, 32.5], [140.0, 25.5], [radius - 20.0, 19.0], [radius - 8.0, 14.0], [radius - 2.5, 8.0], [radius, 3.0]],
				[[12.0, 24.0], [28.0, 29.0], [50.0, 22.0], [80.0, 14.2], [120.0, 9.6], [160.0, 7.2], [radius, 6.1]],
				[[12.0, 0.0], [90.0, -0.5], [150.0, 1.5], [radius, 6.0]], lead)
		props.append(prop.mesh())
		triangles += 2 * prop.triangles()

	return {
		"body": k.mesh(true),
		"bell": bell.mesh(),
		# Clockwise seen from above first, as the layout's +1.
		"props": props,
		"front": PROP_FRONT,
		"rear": PROP_REAR,
		"camera_at": (lens + looks * 2.0) * 0.001,
		"camera_tilt": LENS_TILT,
		"triangles": triangles,
	}


## A socket-head screw's head on a plate face at `y`, facing `side` (+1 up).
static func _screw(k: Kit, y: float, side: float) -> void:
	k.paint(SCREW, 0.35, 0.9)
	k.lathe(PackedVector2Array([Vector2(0.0, y), Vector2(2.8, y), Vector2(2.8, y + side * 2.6), Vector2(1.4, y + side * 2.8), Vector2(0.0, y + side * 2.8)]), 8)
