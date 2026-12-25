extends RefCounted
## The coaxial hexa ("6x2", `x12`) as it is drawn: a 24 kg cinema and
## industrial dodecacopter of the kind built on a big carbon hub with six
## folding 30 mm arms, each ending in a coaxial pair of 62 mm pancake motors
## turning 15x5 carbon props opposite ways. Two 6S 22 Ah packs ride on a
## cradle on top behind the white avionics dome; two GPS masts, the radio
## antennae, an FPV camera in the nose. Underneath: payload rails, a heavy
## three-axis gimbal with a cinema camera on a damped plate at the front, and
## the servo tow release in the middle, where the sim has its hook. Six splayed
## legs, one under each arm, with T-feet. Made here from measures
## (millimetres) with craft_kit.gd; drone_model.gd puts it together.
##
## Modelled on no one make: on the common pattern of such craft (Freefly,
## DJI, Tarot, Aerialtronics coaxial heavy lifts), from memory. Real sizes:
## arms 30 mm tube on a 1100 mm motor-to-motor span; motors 62 x 32 mm
## (5212 class, 380 KV on 6S); props 15 x 5 two-bladed carbon, 40 mm widest
## chord at a third of the radius, round tips; packs 197 x 92 x 63 mm; hub
## plates 3 mm on a 450 mm hexagon, 64 mm apart; legs 18 mm tube to a 150 mm
## T-foot; gimbal of a Ronin 2 / Movi Pro's size with a 112 mm cube camera and
## a 90 mm lens.
##
## From the sim (crates/core/src/airframe.rs, `x12()`): every rotor's place
## (pairs 140 mm apart, the upper one of each pair first), its turning way,
## the prop's radius, the six feet (under the arms at 0.7 of the reach, 0.30 m
## down, their 80 mm balls: the T-feet's undersides are the ground it stands
## on, `stance` below the centre of mass), and the tow hook at 0.15 m below
## the middle: the release's hook holds the line there.
##
## Counts: body 100,700 triangles (96,500 vertices, with LODs); each bell
## 1,376; each prop 600 (480); 126,100 drawn in all. Draw calls:
## body 1, and per rotor bell 1, prop 1, blur disc 1: 37 in all. One material (craft_paint.gdshader) for body and bells; the
## props are drawn in drone_model.gd's blade material, orange at the front.
##
## Colours: carbon black, black anodised aluminium with red anodised
## accents (fold locks, posts, motor bands), white dome and GPS pucks, packs
## in black with a blue label, orange damper balls, nav lights red on the
## left, green on the right, white at the back, a white strobe on the dome
## and a red one underneath. Props orange on the two front arms, black behind.
##
## What moves: the twelve props with their bells (spun by drone_model.gd's
## `update`, as on the other drawn craft). The lower motor of each pair hangs
## upside down under the arm, so its bell is its own mesh ("bell_lower").
## The tow release is drawn closed; the line itself is tow.gd's.
##
## For drone_model.gd (the integrator's lines):
##   const X12 := preload("res://craft_x12.gd")
##   func setup_x12(layout: PackedVector4Array, prop_radius: float, stance: float) -> void:
##   	_assemble(X12.build(layout, prop_radius, stance), layout, prop_radius)
## and in `_assemble`, the bell line becomes
##   _add(made["bell_lower"] if layout[i].y < 0.0 and made.has("bell_lower") else made["bell"], Vector3.ZERO, Kit.paint_material())
## For main.gd `build_model`, before the last `else`:
##   elif craft.get_airframe() == "x12":
##   	built.setup_x12(craft.get_rotor_layout(), craft.get_prop_radius(), craft.get_stance())

const Kit := preload("res://craft_kit.gd")

# Colours (sRGB): change them here.
const CARBON := Color(0.035, 0.036, 0.04)
const ALU := Color(0.10, 0.10, 0.11)
const ACCENT := Color(0.62, 0.07, 0.05)
const STEEL := Color(0.58, 0.59, 0.61)
const SCREW := Color(0.30, 0.31, 0.33)
const DOME := Color(0.88, 0.89, 0.90)
const DOME_BASE := Color(0.20, 0.21, 0.23)
const BOARD := Color(0.03, 0.10, 0.06)
const COPPER := Color(0.78, 0.45, 0.22)
const CAPACITOR := Color(0.06, 0.07, 0.11)
const BOX := Color(0.05, 0.05, 0.055)
const MOTOR_BASE := Color(0.12, 0.12, 0.13)
const MOTOR_BELL := Color(0.16, 0.165, 0.18)
const MOTOR_WINDING := Color(0.72, 0.38, 0.16)
const WIRE := Color(0.03, 0.03, 0.03)
const WIRE_PLUS := Color(0.70, 0.05, 0.04)
const CONNECTOR := Color(0.93, 0.70, 0.08)
const PLUG := Color(0.88, 0.87, 0.82)
const PACK := Color(0.06, 0.06, 0.065)
const PACK_LABEL := Color(0.10, 0.36, 0.72)
const STRAP := Color(0.07, 0.07, 0.08)
const RUBBER := Color(0.08, 0.08, 0.085)
const DAMPER := Color(0.92, 0.45, 0.08)
const GPS := Color(0.92, 0.92, 0.90)
const CAMERA := Color(0.03, 0.03, 0.035)
const GLASS := Color(0.03, 0.04, 0.08)
const ANTENNA := Color(0.04, 0.04, 0.045)
const RED_LIGHT := Color(1.0, 0.06, 0.03)
const GREEN_LIGHT := Color(0.10, 1.0, 0.25)
const WHITE_LIGHT := Color(1.0, 0.97, 0.92)
const STATUS_LIGHT := Color(0.15, 0.55, 1.0)
## The props: the front pair of arms tells the nose from the tail.
const PROP_FRONT := Color(0.95, 0.40, 0.06)
const PROP_REAR := Color(0.07, 0.07, 0.075)

# Measures, mm.
const TUBE := 15.0
const HUB := 225.0
const PLATE := 3.0
## The plates' inner faces, above and below the arms' line.
const DECK := 32.0
const BELL_RADIUS := 31.0
## The prop's hub, its seat half this below and above the rotor's middle.
const PROP_HUB := 7.0
## Over the arm tube's middle, the motor plates' outer faces.
const MOUNT := 20.0
const PACK_SIZE := Vector3(92.0, 63.0, 197.0)
const LEG_AT := 262.0
## How far the camera in the nose looks up, degrees, and its lens.
const LENS_TILT := 10.0
const LENS := Vector3(0.0, 0.0, -214.0)
const HOOK := Vector3(0.0, -150.0, 0.0)


## The meshes of it: `layout` is `Drone.get_rotor_layout()`, `prop_radius`
## and `stance` in metres as the sim gives them.
static func build(layout: PackedVector4Array, prop_radius: float, stance: float) -> Dictionary:
	var k := Kit.new()
	var radius := prop_radius * 1000.0
	var floor_y := -stance * 1000.0
	var arms: Array[Vector3] = []
	var reach := 0.0
	for rotor in layout:
		var to := Vector3(rotor.x, 0.0, rotor.z) * 1000.0
		reach = maxf(reach, to.length())
		var known := false
		for arm in arms:
			known = known or arm.distance_to(to) < 5.0
		if not known:
			arms.append(to)

	_hub(k, arms)
	for arm in arms:
		_arm(k, arm, floor_y)
	for rotor in layout:
		_motor(k, Vector3(rotor.x, rotor.y, rotor.z) * 1000.0)
	_top(k)
	_under(k)

	var bell := Kit.new()
	_bell(bell, 1.0, absf(layout[0].y) * 1000.0)
	var bell_lower := Kit.new()
	_bell(bell_lower, -1.0, absf(layout[1].y) * 1000.0)

	# The props: two blades, widest a third of the way out and narrowing to
	# a round tip, pitched for five inches a turn.
	var props: Array[ArrayMesh] = []
	var triangles := k.triangles() + 6 * (bell.triangles() + bell_lower.triangles())
	for lead: float in [1.0, -1.0]:
		var prop := Kit.new()
		prop.lathe(PackedVector2Array([Vector2(4.0, -PROP_HUB), Vector2(16.0, -PROP_HUB), Vector2(17.0, -5.0), Vector2(17.0, 5.0), Vector2(16.0, PROP_HUB), Vector2(4.0, PROP_HUB)]), 24)
		for b in 2:
			prop.at = Transform3D(Basis(Vector3.UP, PI * b), Vector3.ZERO)
			prop.blade(14.0, radius,
				[[14.0, 22.0], [30.0, 32.0], [55.0, 39.0], [80.0, 38.0], [110.0, 33.0], [140.0, 26.0], [165.0, 20.0], [radius - 8.0, 14.0], [radius - 2.5, 9.0], [radius, 3.0]],
				[[14.0, 30.0], [40.0, 26.0], [70.0, 16.0], [100.0, 11.5], [140.0, 8.4], [radius, 6.3]],
				[[14.0, 0.0], [60.0, -2.5], [130.0, 0.0], [radius, 7.0]], lead)
		props.append(prop.mesh())
		triangles += 6 * prop.triangles()

	var tilt := deg_to_rad(LENS_TILT)
	var looks := Vector3(0.0, sin(tilt), -cos(tilt))
	return {
		"body": k.mesh(true),
		"bell": bell.mesh(),
		# For the lower rotor of each pair: its motor is above its prop.
		"bell_lower": bell_lower.mesh(),
		# Clockwise seen from above first, as the layout's +1.
		"props": props,
		"front": PROP_FRONT,
		"rear": PROP_REAR,
		"camera_at": (LENS + looks * 9.0) * 0.001,
		"camera_tilt": LENS_TILT,
		"tow_hook": HOOK * 0.001,
		"triangles": triangles,
	}


## Across the arm `d` (level), to its right seen from above going out.
static func _frame(d: Vector3) -> Basis:
	return Basis(Vector3(d.z, 0.0, -d.x), Vector3.UP, d)


## A plain round bar of `r` from `a` to `b`.
static func _rod(k: Kit, a: Vector3, b: Vector3, r: float, sides := 12) -> void:
	k.place(a, b - a)
	var length := a.distance_to(b)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(r, 0.0), Vector2(r, length), Vector2(0.0, length)]), sides)


## A socket-head screw at `at` whose head faces `up`.
static func _screw(k: Kit, at: Vector3, up: Vector3, r := 2.8) -> void:
	k.place(at, up)
	k.paint(SCREW, 0.35, 0.9)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(r, 0.0), Vector2(r, 0.75 * r), Vector2(0.55 * r, 0.75 * r), Vector2(0.55 * r, 0.45 * r), Vector2(0.0, 0.45 * r)]), 8)


## The hub: two hexagonal plates with their cut-outs, the arms' clamps and
## the posts between them, and inside the power board with its bus bars,
## capacitors, the autopilot and the leads out to the arms.
static func _hub(k: Kit, arms: Array[Vector3]) -> void:
	var corners := PackedVector2Array()
	for arm in arms:
		corners.append(Vector2(arm.x, arm.z).normalized() * HUB)
	var outline := Kit.grown(Kit.grown(corners, -34.0), 34.0)
	var holes: Array = [Kit.circle(Vector2.ZERO, 38.0, 24)]
	for i in arms.size():
		var a := Vector2(arms[i].x, arms[i].z).normalized()
		var b := Vector2(arms[(i + 1) % arms.size()].x, arms[(i + 1) % arms.size()].z).normalized()
		var m := (a + b).normalized()
		var tri := PackedVector2Array([m * 82.0, m.rotated(deg_to_rad(-17.0)) * 163.0, m.rotated(deg_to_rad(17.0)) * 163.0])
		holes.append(Kit.grown(Kit.grown(tri, -7.0), 7.0))
		var side := Vector2(-a.y, a.x)
		for r: float in [158.0, 194.0]:
			for s: float in [-1.0, 1.0]:
				holes.append(Kit.circle(a * r + side * s * 17.0, 2.7, 8))
	k.paint(CARBON, 0.36, 0.0, Kit.WEAVE)
	k.place()
	k.extrude(outline, DECK, DECK + PLATE, 0.5, holes)
	k.extrude(outline, -DECK - PLATE, -DECK, 0.5, holes)

	for i in arms.size():
		var d := arms[i].normalized()
		var basis := _frame(d)
		var t := basis.x
		# The clamp the arm sits in, its screws through both plates.
		k.at = Transform3D(basis, d * 176.0)
		k.paint(ALU, 0.4, 0.8)
		k.box(Vector3(52.0, 2.0 * DECK, 56.0), 6.0, 1.5)
		k.paint(ACCENT, 0.4, 0.7)
		k.at = Transform3D(basis, d * 207.0)
		k.box(Vector3(44.0, 46.0, 6.0), 2.5, 1.0)
		for r: float in [158.0, 194.0]:
			for s: float in [-1.0, 1.0]:
				_screw(k, d * r + t * s * 17.0 + Vector3.UP * (DECK + PLATE), Vector3.UP)
				_screw(k, d * r + t * s * 17.0 - Vector3.UP * (DECK + PLATE), Vector3.DOWN)
		# A post between this arm and the next.
		var n := (d + arms[(i + 1) % arms.size()].normalized()).normalized()
		k.place(n * 172.0)
		k.paint(ACCENT, 0.4, 0.7)
		k.lathe(PackedVector2Array([Vector2(0.0, -DECK), Vector2(5.5, -DECK), Vector2(5.5, DECK), Vector2(0.0, DECK)]), 12)
		_screw(k, n * 172.0 + Vector3.UP * (DECK + PLATE), Vector3.UP)
		_screw(k, n * 172.0 - Vector3.UP * (DECK + PLATE), Vector3.DOWN)
		# The arm's power leads from the board into its clamp.
		k.place()
		for s: float in [-1.0, 1.0]:
			k.paint(WIRE_PLUS if s < 0.0 else WIRE, 0.5)
			k.wire(Kit.smooth(PackedVector3Array([
				d * 95.0 + t * s * 8.0 + Vector3.UP * (-DECK + 4.0), d * 125.0 + t * s * 8.0 + Vector3.UP * (-DECK + 6.0),
				d * 146.0 + t * s * 8.0 + Vector3.UP * -8.0, d * 150.0 + t * s * 8.0 + Vector3.UP * -8.0,
			]), 3), 3.0, 6)

	# The power board on the lower plate, its bus bars and capacitors.
	k.place(Vector3(0.0, -DECK + 1.0, 0.0))
	k.paint(BOARD, 0.5)
	k.extrude(Kit.grown(Kit.grown(Kit.circle(Vector2.ZERO, 120.0, 6, PI / 6.0), -15.0), 15.0), -1.0, 1.0, 0.3)
	k.paint(COPPER, 0.35, 0.9)
	for z: float in [-26.0, 26.0]:
		k.place(Vector3(0.0, -DECK + 6.0, z))
		k.box(Vector3(150.0, 8.0, 12.0), 1.0)
	for at: Vector2 in [Vector2(-62.0, -62.0), Vector2(62.0, -62.0), Vector2(-62.0, 62.0), Vector2(62.0, 62.0)]:
		k.place(Vector3(at.x, -DECK + 2.0, at.y))
		k.paint(CAPACITOR, 0.35, 0.4)
		k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(9.0, 0.0), Vector2(9.0, 26.0), Vector2(8.0, 27.0), Vector2(0.0, 27.0)]), 14)
	# The autopilot on its damped plate in the middle.
	k.place(Vector3(0.0, -DECK + 12.0, 0.0))
	k.paint(BOX, 0.5, 0.2)
	k.box(Vector3(48.0, 4.0, 86.0), 4.0)
	k.place(Vector3(0.0, -DECK + 25.0, 0.0))
	k.paint(Color(0.85, 0.40, 0.08), 0.45)
	k.box(Vector3(40.0, 22.0, 78.0), 5.0, 1.5)
	k.place(Vector3(0.0, -DECK + 36.5, -30.0))
	k.paint(STATUS_LIGHT, 0.3, 0.0, Kit.GLOW)
	k.box(Vector3(6.0, 1.0, 4.0), 1.0)


## One arm: the tube from the clamp out past the motors, its fold and lock,
## the two speed controllers with their leads, the leg and its T-foot, the
## motors' mount with its light.
static func _arm(k: Kit, arm: Vector3, floor_y: float) -> void:
	var d := arm.normalized()
	var basis := _frame(d)
	var t := basis.x
	var reach := arm.length()
	var bearing := rad_to_deg(atan2(d.x, -d.z))

	# The tube.
	k.paint(CARBON, 0.32, 0.0, Kit.WEAVE)
	k.place(d * 150.0, d)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(TUBE, 0.0), Vector2(TUBE, reach + 24.0 - 150.0), Vector2(0.0, reach + 24.0 - 150.0)]), 20)

	# The fold: a sleeve each side of the joint, the hinge's knuckle on
	# top, the lever over it and the knurled lock ring.
	k.paint(ALU, 0.4, 0.8)
	k.place(d * 214.0, d)
	k.lathe(PackedVector2Array([Vector2(TUBE, 0.0), Vector2(20.0, 0.0), Vector2(20.5, 2.0), Vector2(20.5, 34.0), Vector2(20.0, 36.0), Vector2(TUBE, 36.0)]), 20)
	k.place(d * 232.0 + Vector3.UP * 21.0 - t * 16.0, t)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(6.0, 0.0), Vector2(6.0, 32.0), Vector2(0.0, 32.0)]), 12)
	k.paint(ACCENT, 0.4, 0.7)
	k.at = Transform3D(basis * Basis(Vector3.RIGHT, deg_to_rad(-6.0)), d * 222.0 + Vector3.UP * 25.0)
	k.box(Vector3(14.0, 5.0, 40.0), 2.5, 1.0)
	k.place(d * 250.0, d)
	k.lathe(PackedVector2Array([Vector2(TUBE, 0.0), Vector2(22.5, 0.0), Vector2(23.0, 1.0), Vector2(23.0, 11.0), Vector2(22.5, 12.0), Vector2(TUBE, 12.0)]), 18, true, true)
	_screw(k, d * 220.0 + t * 20.4, t, 2.4)
	_screw(k, d * 244.0 - t * 20.4, -t, 2.4)

	# The leg: a clamp on the arm, a tab, the splayed tube down to a T-foot
	# whose underside is the ground.
	k.paint(ALU, 0.4, 0.8)
	k.place(d * (LEG_AT - 13.0), d)
	k.lathe(PackedVector2Array([Vector2(TUBE, 0.0), Vector2(18.5, 0.0), Vector2(18.5, 26.0), Vector2(TUBE, 26.0)]), 16)
	k.at = Transform3D(basis, d * LEG_AT + Vector3.UP * -29.0)
	k.box(Vector3(18.0, 22.0, 26.0), 3.0, 1.0)
	_screw(k, d * LEG_AT + Vector3.UP * -33.0 + t * 9.0, t, 2.6)
	var foot_r := 9.0
	var top := d * (LEG_AT + 2.0) + Vector3.UP * -36.0
	var foot := d * (reach * 0.7) + Vector3.UP * (floor_y + foot_r)
	k.paint(CARBON, 0.32, 0.0, Kit.WEAVE)
	_rod(k, top, foot + (top - foot).normalized() * 6.0, 9.0, 16)
	k.paint(ALU, 0.4, 0.8)
	_rod(k, foot + (top - foot).normalized() * 4.0, foot + (top - foot).normalized() * 30.0, 11.5, 16)
	k.place(foot - t * 16.0, t)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(foot_r, 0.0), Vector2(foot_r, 32.0), Vector2(0.0, 32.0)]), 16)
	k.paint(CARBON, 0.32)
	_rod(k, foot - t * 75.0, foot + t * 75.0, 7.5, 14)
	k.paint(RUBBER, 0.9)
	for s: float in [-1.0, 1.0]:
		k.place(foot + t * s * 63.0, t * s)
		k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(foot_r, 0.0), Vector2(foot_r, 15.0), Vector2(foot_r - 3.0, 18.0), Vector2(0.0, 18.0)]), 14, true, false)

	# A speed controller over the arm and one under it, finned, with the
	# power leads in from the hub and the motor's three out along the tube.
	for s: float in [1.0, -1.0]:
		var up := Vector3.UP * s
		k.at = Transform3D(basis, d * 326.0 + up * (TUBE + 9.0))
		k.paint(ALU, 0.45, 0.8)
		k.box(Vector3(40.0, 18.0, 70.0), 4.0, 1.2)
		k.paint(BOX, 0.6)
		k.at = Transform3D(basis, d * 326.0 + up * (TUBE + 1.5))
		k.box(Vector3(30.0, 3.0, 66.0), 3.0)
		k.paint(ALU, 0.45, 0.8)
		for f in 5:
			k.at = Transform3D(basis, d * 326.0 + up * (TUBE + 21.0) + t * (f - 2) * 7.5)
			k.box(Vector3(2.0, 6.0, 64.0), 0.0, 0.5)
		k.place()
		for w: float in [-1.0, 1.0]:
			k.paint(WIRE_PLUS if w < 0.0 else WIRE, 0.5)
			var lift := sqrt(TUBE * TUBE - 36.0) + 2.4
			k.wire(PackedVector3Array([d * 207.0 + t * w * 6.0 + up * lift, d * 290.0 + t * w * 6.0 + up * lift, d * 292.0 + t * w * 6.0 + up * (TUBE + 6.0)]), 2.4, 6)
		k.paint(WIRE, 0.55)
		for w: float in [-1.0, 0.0, 1.0]:
			var off := t * w * 3.6
			var lift := sqrt(TUBE * TUBE - 13.0 * w * w) + 1.7
			k.wire(Kit.smooth(PackedVector3Array([
				d * 360.0 + off + up * (TUBE + 6.0), d * 366.0 + off + up * lift, d * (reach - 58.0) + off + up * lift,
				d * (reach - 44.0) + off + up * (MOUNT + 2.0), d * (reach - 34.0) + off + up * (MOUNT + 5.0),
			]), 3), 1.7, 6)
		# Ties round the leads.
		k.paint(WIRE, 0.7)
		for r: float in [400.0, 455.0]:
			k.place(d * r, d)
			k.lathe(PackedVector2Array([Vector2(TUBE + 0.3, 0.0), Vector2(TUBE + 1.4, 0.0), Vector2(TUBE + 1.4, 3.0), Vector2(TUBE + 0.3, 3.0)]), 16)
			k.at = Transform3D(basis, d * (r + 1.5) + up * (TUBE + 4.0))
			k.box(Vector3(12.0, 1.2, 3.0), 0.0)
			k.at = Transform3D(basis, d * (r + 1.5) + up * (TUBE + 1.0) - t * 6.6)
			k.box(Vector3(1.2, 6.0, 3.0), 0.0)
			k.at = Transform3D(basis, d * (r + 1.5) + up * (TUBE + 1.0) + t * 6.6)
			k.box(Vector3(1.2, 6.0, 3.0), 0.0)

	# The motors' mount: a clamp on the tube's end, a plate over and under
	# it for the two motors, pinch screws, the light on its outer face.
	var end := d * reach
	k.at = Transform3D(basis, end)
	k.paint(ALU, 0.4, 0.8)
	k.box(Vector3(46.0, 2.0 * (MOUNT - 4.0), 58.0), 6.0, 1.5)
	for r: float in [-16.0, 16.0]:
		_screw(k, end + d * r + t * 23.0, t, 2.6)
	var plate := Kit.joined([Kit.circle(Vector2(end.x, end.z), 40.0, 40), Kit.slot(Vector2(end.x, end.z), Vector2(end.x, end.z) - Vector2(d.x, d.z) * 48.0, 22.0)])
	var plate_holes: Array = []
	for h in 6:
		var turn := atan2(d.z, d.x) + TAU * (h + 0.5) / 6.0
		if absf(wrapf(turn - atan2(-d.z, -d.x), -PI, PI)) < 0.6:
			continue
		plate_holes.append(Kit.circle(Vector2(end.x, end.z) + Vector2.from_angle(turn) * 34.5, 2.6, 8))
	k.place()
	k.paint(CARBON, 0.36, 0.0, Kit.WEAVE)
	k.extrude(plate, MOUNT - 4.0, MOUNT, 0.5, plate_holes)
	k.extrude(plate, -MOUNT, -MOUNT + 4.0, 0.5, plate_holes)
	for s: float in [-1.0, 1.0]:
		var back := end - d * 40.0
		_screw(k, back + t * 12.0 + Vector3.UP * s * MOUNT, Vector3.UP * s)
		_screw(k, back - t * 12.0 + Vector3.UP * s * MOUNT, Vector3.UP * s)
	var light := WHITE_LIGHT
	if absf(bearing) < 120.0:
		light = GREEN_LIGHT if bearing > 0.0 else RED_LIGHT
	k.at = Transform3D(basis, end + d * 29.5)
	k.paint(BOX, 0.5)
	k.box(Vector3(26.0, 12.0, 2.0), 0.8)
	k.at = Transform3D(basis, end + d * 31.0)
	k.paint(light, 0.3, 0.0, Kit.GLOW)
	k.box(Vector3(22.0, 8.0, 1.6), 0.6, 0.3)


## A motor's still parts on its plate: the base, the windings, for the
## rotor at `hub` (its motor below an upper prop, above a lower one).
static func _motor(k: Kit, hub: Vector3) -> void:
	var s := signf(hub.y)
	var axis := Vector3(hub.x, 0.0, hub.z)
	var base := absf(hub.y) - MOUNT
	k.place(axis + Vector3.UP * s * MOUNT, Vector3.UP * s)
	k.paint(MOTOR_BASE, 0.4, 0.85)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(29.0, 0.0), Vector2(29.0, 4.5), Vector2(27.5, 6.5), Vector2(22.0, 7.5), Vector2(0.0, 7.5)]), 32)
	k.paint(MOTOR_WINDING, 0.45, 0.7)
	k.lathe(PackedVector2Array([Vector2(0.0, 7.5), Vector2(27.0, 7.5), Vector2(27.0, base - PROP_HUB - 7.6), Vector2(0.0, base - PROP_HUB - 7.6)]), 24)
	# The stator's teeth show as notches in the windings' rim.
	k.paint(MOTOR_BASE, 0.4, 0.85)
	k.lathe(PackedVector2Array([Vector2(0.0, base - PROP_HUB - 7.6), Vector2(9.0, base - PROP_HUB - 7.6), Vector2(9.0, base - PROP_HUB - 6.6), Vector2(0.0, base - PROP_HUB - 6.6)]), 12)


## What turns with a prop: the bell with its open cap (the windings show
## through), the adapter it sits on, the clamp plate and nut over it, the
## shaft. `s` is +1 for an upper rotor (motor below), -1 for a lower one.
## (Twelve of them are drawn, each its own draw call: its rounds have as
## few sides as still look round at the distance the craft is watched from.)
static func _bell(b: Kit, s: float, hub: float) -> void:
	var f := func(points: Array) -> PackedVector2Array:
		var out := PackedVector2Array()
		for p: Vector2 in points:
			out.append(Vector2(p.x, p.y * s))
		return out
	# Just over the base's top.
	var rim := -(hub - MOUNT - 7.5)
	b.place()
	b.paint(MOTOR_BELL, 0.32, 0.85)
	b.lathe(f.call([
		Vector2(BELL_RADIUS - 1.4, rim + 1.0), Vector2(BELL_RADIUS, rim + 1.0), Vector2(BELL_RADIUS, -16.0),
		Vector2(BELL_RADIUS - 1.2, -13.6), Vector2(BELL_RADIUS - 2.4, -13.6),
	]), 20)
	b.paint(ACCENT, 0.35, 0.7)
	b.lathe(f.call([Vector2(BELL_RADIUS - 0.2, rim + 6.0), Vector2(BELL_RADIUS + 0.4, rim + 6.0), Vector2(BELL_RADIUS + 0.4, rim + 10.0), Vector2(BELL_RADIUS - 0.2, rim + 10.0)]), 20)
	var openings: Array = [Kit.circle(Vector2.ZERO, 4.0, 8)]
	for o in 6:
		var opening := PackedVector2Array()
		for step in 4:
			opening.append(Vector2.from_angle(TAU * o / 6.0 + deg_to_rad(-22.0 + 14.67 * step)) * 25.5)
		for step in 3:
			opening.append(Vector2.from_angle(TAU * o / 6.0 + deg_to_rad(16.0 - 16.0 * step)) * 13.5)
		openings.append(opening)
	b.paint(MOTOR_BELL, 0.32, 0.85)
	var y0 := -14.6 * s
	var y1 := -12.4 * s
	b.extrude(Kit.circle(Vector2.ZERO, BELL_RADIUS - 1.2, 20), minf(y0, y1), maxf(y0, y1), 0.0, openings)
	b.paint(STEEL, 0.3, 0.9)
	b.lathe(f.call([Vector2(0.0, -12.6), Vector2(13.0, -12.6), Vector2(13.0, -PROP_HUB), Vector2(0.0, -PROP_HUB)]), 12)
	b.lathe(f.call([Vector2(0.0, -15.0), Vector2(4.0, -15.0), Vector2(4.0, PROP_HUB + 12.0), Vector2(0.0, PROP_HUB + 12.0)]), 8)
	b.lathe(f.call([Vector2(0.0, PROP_HUB), Vector2(15.0, PROP_HUB), Vector2(15.0, PROP_HUB + 2.0), Vector2(13.5, PROP_HUB + 2.6), Vector2(0.0, PROP_HUB + 2.6)]), 12)
	b.paint(SCREW, 0.35, 0.9)
	b.lathe(f.call([Vector2(0.0, PROP_HUB + 2.6), Vector2(6.5, PROP_HUB + 2.6), Vector2(6.5, PROP_HUB + 8.0), Vector2(5.0, PROP_HUB + 9.0), Vector2(0.0, PROP_HUB + 9.0)]), 6)
	for h in 6:
		var at := Vector2.from_angle(TAU * h / 6.0) * 10.5
		b.place(Vector3(at.x, (PROP_HUB + 2.6) * s, at.y), Vector3.UP * s)
		b.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(1.8, 0.0), Vector2(1.8, 1.4), Vector2(0.0, 1.4)]), 6)


## On top: the avionics dome with its strobe, the battery cradle with two
## packs strapped on and their leads, the two GPS masts, the radio's
## antennae.
static func _top(k: Kit) -> void:
	var deck := DECK + PLATE
	# The dome.
	var dome := Vector3(0.0, deck, -90.0)
	k.place(dome)
	k.paint(DOME_BASE, 0.5, 0.3)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(96.0, 0.0), Vector2(96.0, 8.0), Vector2(94.0, 10.0), Vector2(0.0, 10.0)]), 48)
	k.paint(DOME, 0.25, 0.0)
	k.lathe(PackedVector2Array([Vector2(0.0, 10.0), Vector2(93.0, 10.0), Vector2(91.0, 26.0), Vector2(84.0, 44.0), Vector2(70.0, 60.0), Vector2(48.0, 71.0), Vector2(22.0, 75.0), Vector2(0.0, 76.0)]), 48, true, false)
	k.place(dome + Vector3(0.0, 75.0, 0.0))
	k.paint(DOME_BASE, 0.5, 0.3)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(13.0, 0.0), Vector2(13.0, 4.0), Vector2(0.0, 4.0)]), 20)
	k.paint(WHITE_LIGHT, 0.2, 0.0, Kit.GLOW)
	k.lathe(PackedVector2Array([Vector2(0.0, 4.0), Vector2(10.0, 4.0), Vector2(9.0, 10.0), Vector2(5.0, 13.0), Vector2(0.0, 14.0)]), 16, true, false)
	# The status light on its face.
	var face := Vector3(0.0, deck + 32.0, -90.0 - 87.0)
	k.at = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-30.0)), face)
	k.paint(STATUS_LIGHT, 0.3, 0.0, Kit.GLOW)
	k.box(Vector3(22.0, 3.0, 6.0), 1.4)

	# The cradle: a plate on four posts, the strap under it.
	var tray_y := deck + 10.0
	k.paint(ACCENT, 0.4, 0.7)
	for at: Vector2 in [Vector2(-80.0, 28.0), Vector2(80.0, 28.0), Vector2(-80.0, 180.0), Vector2(80.0, 180.0)]:
		k.place(Vector3(at.x, deck, at.y))
		k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(5.0, 0.0), Vector2(5.0, 10.0), Vector2(0.0, 10.0)]), 10)
		_screw(k, Vector3(at.x, tray_y + PLATE, at.y), Vector3.UP, 2.6)
		k.paint(ACCENT, 0.4, 0.7)
	k.place()
	k.paint(CARBON, 0.36, 0.0, Kit.WEAVE)
	var tray := Kit.rounded_rect(Vector2(0.0, 110.0), Vector2(204.0, 204.0), 10.0)
	var tray_holes: Array = []
	for z: float in [60.0, 150.0]:
		for x: float in [-1.0, 1.0]:
			tray_holes.append(Kit.rounded_rect(Vector2(x * 93.0, z), Vector2(4.0, 28.0), 1.5))
	for at: Vector2 in [Vector2(-50.0, 18.0), Vector2(50.0, 18.0), Vector2(-50.0, 200.0), Vector2(50.0, 200.0)]:
		tray_holes.append(Kit.circle(at, 5.0, 12))
	k.extrude(tray, tray_y, tray_y + PLATE, 0.4, tray_holes)
	var pack_bottom := tray_y + PLATE + 1.5
	k.place(Vector3(0.0, pack_bottom - 0.75, 110.0))
	k.paint(RUBBER, 0.9)
	k.box(Vector3(192.0, 1.5, 190.0), 4.0)
	var lengthwise := Basis(Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, -1, 0))
	var pack_y := pack_bottom + 0.5 * PACK_SIZE.y
	for x: float in [-49.0, 49.0]:
		k.at = Transform3D(lengthwise, Vector3(x, pack_y, 108.0))
		k.paint(PACK, 0.45, 0.2)
		k.box(Vector3(PACK_SIZE.x, PACK_SIZE.z, PACK_SIZE.y), 7.0, 2.0)
		k.paint(PACK_LABEL, 0.45)
		k.box(Vector3(PACK_SIZE.x + 0.4, 120.0, PACK_SIZE.y + 0.4), 7.1)
		k.paint(DOME, 0.5)
		k.at = Transform3D(Basis.IDENTITY, Vector3(x, pack_y + 0.5 * PACK_SIZE.y + 0.3, 108.0))
		k.box(Vector3(60.0, 0.6, 24.0), 2.0)
		# The leads out of the back to the big plugs, and the balance lead.
		var back := 108.0 + 0.5 * PACK_SIZE.z
		k.place()
		for w: float in [-1.0, 1.0]:
			k.paint(WIRE_PLUS if w < 0.0 else WIRE, 0.5)
			k.wire(Kit.smooth(PackedVector3Array([
				Vector3(x + w * 12.0, pack_y + 18.0, back - 1.0), Vector3(x + w * 12.0, pack_y + 18.0, back + 14.0),
				Vector3(x + w * 12.0, pack_y + 4.0, back + 24.0), Vector3(x * 0.55 + w * 12.0, pack_y - 6.0, back + 26.0),
			]), 3), 4.0, 8)
		k.paint(CONNECTOR, 0.5)
		k.at = Transform3D(Basis(Vector3.RIGHT, PI / 2.0), Vector3(x * 0.55, pack_y - 12.0, back + 30.0))
		k.box(Vector3(36.0, 18.0, 16.0), 3.0, 0.8)
		k.at = Transform3D(Basis(Vector3.RIGHT, PI / 2.0), Vector3(x * 0.55, pack_y - 32.0, back + 30.0))
		k.box(Vector3(38.0, 22.0, 18.0), 3.0, 0.8)
		k.place()
		for w: float in [-1.0, 1.0]:
			k.paint(WIRE_PLUS if w < 0.0 else WIRE, 0.5)
			k.wire(Kit.smooth(PackedVector3Array([
				Vector3(x * 0.55 + w * 9.0, pack_y - 43.0, back + 30.0), Vector3(x * 0.55 + w * 9.0, deck + 4.0, back + 22.0),
				Vector3(x * 0.4 + w * 9.0, deck - 6.0, back - 10.0), Vector3(x * 0.3 + w * 9.0, deck - 12.0, back - 40.0),
			]), 3), 4.0, 8)
		k.paint(PLUG, 0.5)
		k.place(Vector3(x + 26.0, pack_y + 8.0, back + 6.0))
		k.box(Vector3(22.0, 7.0, 6.0), 1.0)
		k.place()
		k.paint(WIRE, 0.5)
		for w in 4:
			k.wire(PackedVector3Array([Vector3(x + 18.0 + w * 5.0, pack_y + 20.0, back - 1.0), Vector3(x + 18.0 + w * 5.0, pack_y + 16.0, back + 2.0), Vector3(x + 18.0 + w * 5.0, pack_y + 9.0, back + 3.5)]), 0.8, 4)
	# Two straps round both packs and the cradle, each with its buckle.
	var low := tray_y - 1.6
	var high := pack_bottom + PACK_SIZE.y + 1.4
	for z: float in [60.0, 150.0]:
		var loop := PackedVector3Array()
		for p in Kit.rounded_rect(Vector2(0.0, 0.5 * (low + high)), Vector2(2.0 * 93.0 + 2.0, high - low), 5.0):
			loop.append(Vector3(p.x, p.y, z))
		k.place()
		k.paint(STRAP, 0.9)
		k.sweep(loop, Kit.strip(1.4, 25.0), Vector3.BACK, true)
		k.place(Vector3(30.0, high + 2.0, z))
		k.paint(ACCENT, 0.4, 0.7)
		k.box(Vector3(30.0, 4.0, 30.0), 3.0, 0.8)

	# The GPS masts, folding at their feet.
	for x: float in [-150.0, 150.0]:
		var foot := Vector3(x, deck, 62.0)
		k.place(foot + Vector3(0.0, 7.0, 0.0))
		k.paint(ALU, 0.4, 0.8)
		k.box(Vector3(22.0, 14.0, 24.0), 3.0, 1.0)
		k.paint(ACCENT, 0.4, 0.7)
		k.place(foot + Vector3(-12.0, 10.0, 0.0), Vector3.RIGHT)
		k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(6.0, 0.0), Vector2(6.0, 24.0), Vector2(0.0, 24.0)]), 12)
		k.paint(CARBON, 0.32)
		_rod(k, foot + Vector3(0.0, 14.0, 0.0), foot + Vector3(0.0, 170.0, 0.0), 6.0, 12)
		k.paint(ALU, 0.4, 0.8)
		k.place(foot + Vector3(0.0, 166.0, 0.0))
		k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(9.0, 0.0), Vector2(14.0, 6.0), Vector2(0.0, 6.0)]), 14)
		k.place(foot + Vector3(0.0, 172.0, 0.0))
		k.paint(DOME_BASE, 0.5, 0.2)
		k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(38.0, 0.0), Vector2(39.0, 2.0), Vector2(39.0, 6.0), Vector2(0.0, 6.0)]), 32)
		k.paint(GPS, 0.3)
		k.lathe(PackedVector2Array([Vector2(0.0, 6.0), Vector2(38.0, 6.0), Vector2(37.0, 12.0), Vector2(31.0, 17.0), Vector2(0.0, 18.0)]), 32, true, false)
		# The arrow on top, pointing at the nose.
		k.place(foot + Vector3(0.0, 172.0 + 18.0, -8.0))
		k.paint(ACCENT, 0.5)
		k.extrude(PackedVector2Array([Vector2(0.0, -14.0), Vector2(9.0, 0.0), Vector2(3.0, 0.0), Vector2(3.0, 12.0), Vector2(-3.0, 12.0), Vector2(-3.0, 0.0), Vector2(-9.0, 0.0)]), -0.4, 0.3)

	# The radio's two antennae at the back, leaning out.
	for x: float in [-1.0, 1.0]:
		var at := Vector3(x * 122.0, deck, 168.0)
		var lean := Vector3(x * sin(deg_to_rad(30.0)), cos(deg_to_rad(30.0)), 0.25).normalized()
		k.place(at)
		k.paint(ALU, 0.4, 0.8)
		k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(8.0, 0.0), Vector2(8.0, 8.0), Vector2(0.0, 8.0)]), 12)
		k.place(at + Vector3.UP * 8.0, lean)
		k.paint(ANTENNA, 0.6)
		k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(5.5, 0.0), Vector2(5.5, 16.0), Vector2(4.5, 18.0), Vector2(4.5, 108.0), Vector2(3.5, 112.0), Vector2(0.0, 113.0)]), 12)


## Underneath: the payload rails on their clamps, the gimbal with the camera
## on its damped plate at the front, the tow release in the middle, the video
## link's antennae and the strobe at the back; the FPV camera in the nose.
static func _under(k: Kit) -> void:
	var deck := -DECK - PLATE
	var rail_y := deck - 26.0
	var rail_r := 11.0
	# The rails and their clamps.
	for x: float in [-60.0, 60.0]:
		for z: float in [-130.0, 110.0]:
			k.place(Vector3(x, deck - 7.0, z))
			k.paint(ALU, 0.4, 0.8)
			k.box(Vector3(26.0, 14.0, 24.0), 3.0, 1.0)
			k.place(Vector3(x, rail_y, z - 12.0), Vector3.FORWARD * -1.0)
			k.lathe(PackedVector2Array([Vector2(rail_r, 0.0), Vector2(rail_r + 5.0, 0.0), Vector2(rail_r + 5.0, 24.0), Vector2(rail_r, 24.0)]), 16)
			_screw(k, Vector3(x, deck - PLATE * 0.0, z), Vector3.UP, 2.6)
		k.paint(CARBON, 0.32, 0.0, Kit.WEAVE)
		_rod(k, Vector3(x, rail_y, -268.0), Vector3(x, rail_y, 150.0), rail_r, 16)
		k.paint(ACCENT, 0.4, 0.7)
		for z: float in [-274.0, 150.0]:
			k.place(Vector3(x, rail_y, z), Vector3.BACK)
			k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(rail_r + 0.6, 0.0), Vector2(rail_r + 0.6, 5.0), Vector2(rail_r - 1.5, 6.0), Vector2(0.0, 6.0)]), 16)

	# The gimbal's damped plate: clamps on both rails, the upper plate, the
	# four rubber balls, the lower plate and the quick-release dovetail.
	var gz := -200.0
	var top_plate := rail_y - rail_r - 2.0
	for z: float in [gz - 45.0, gz + 45.0]:
		for x: float in [-60.0, 60.0]:
			k.place(Vector3(x, rail_y, z - 9.0), Vector3.BACK)
			k.paint(ALU, 0.4, 0.8)
			k.lathe(PackedVector2Array([Vector2(rail_r, 0.0), Vector2(rail_r + 4.5, 0.0), Vector2(rail_r + 4.5, 18.0), Vector2(rail_r, 18.0)]), 16)
	k.place(Vector3(0.0, top_plate, gz))
	k.paint(CARBON, 0.36, 0.0, Kit.WEAVE)
	var damper_holes: Array = [Kit.rounded_rect(Vector2.ZERO, Vector2(50.0, 40.0), 8.0)]
	k.extrude(Kit.rounded_rect(Vector2.ZERO, Vector2(156.0, 120.0), 12.0), -PLATE, 0.0, 0.4, damper_holes)
	k.paint(DAMPER, 0.75)
	for at: Vector2 in [Vector2(-55.0, -42.0), Vector2(55.0, -42.0), Vector2(-55.0, 42.0), Vector2(55.0, 42.0)]:
		k.place(Vector3(at.x, top_plate - PLATE, gz + at.y))
		k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(6.0, 0.0), Vector2(11.0, -5.0), Vector2(12.0, -10.0), Vector2(11.0, -15.0), Vector2(6.0, -20.0), Vector2(0.0, -20.0)]), 16, true, false)
	var low_plate := top_plate - PLATE - 20.0
	k.place(Vector3(0.0, low_plate, gz))
	k.paint(CARBON, 0.36, 0.0, Kit.WEAVE)
	k.extrude(Kit.rounded_rect(Vector2.ZERO, Vector2(140.0, 104.0), 10.0), -PLATE, 0.0, 0.4, [Kit.rounded_rect(Vector2.ZERO, Vector2(40.0, 30.0), 6.0)])
	k.place(Vector3(0.0, low_plate - PLATE - 5.0, gz))
	k.paint(ALU, 0.4, 0.8)
	k.box(Vector3(64.0, 10.0, 84.0), 4.0, 1.5)
	k.paint(ACCENT, 0.4, 0.7)
	k.place(Vector3(36.0, low_plate - PLATE - 5.0, gz + 20.0), Vector3.RIGHT)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(7.0, 0.0), Vector2(7.0, 10.0), Vector2(0.0, 10.0)]), 12)

	# The yaw motor, the arm back and down to the roll motor, the roll frame
	# round to the pitch motors either side of the camera.
	var yaw_top := low_plate - PLATE - 10.0
	k.place(Vector3(0.0, yaw_top, gz), Vector3.DOWN)
	k.paint(BOX, 0.4, 0.6)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(40.0, 0.0), Vector2(42.0, 3.0), Vector2(42.0, 34.0), Vector2(40.0, 38.0), Vector2(0.0, 38.0)]), 32)
	k.paint(ACCENT, 0.4, 0.7)
	k.lathe(PackedVector2Array([Vector2(41.0, 15.0), Vector2(42.6, 15.0), Vector2(42.6, 19.0), Vector2(41.0, 19.0)]), 32)
	var arm_y := yaw_top - 46.0
	var cam_y := -240.0
	k.paint(ALU, 0.4, 0.8)
	k.place(Vector3(0.0, arm_y, 0.5 * (gz - 62.0)))
	k.box(Vector3(40.0, 16.0, -62.0 - gz + 40.0), 6.0, 2.0)
	k.place(Vector3(0.0, 0.5 * (arm_y + cam_y) - 6.0, -62.0))
	k.box(Vector3(40.0, arm_y - cam_y + 28.0, 16.0), 6.0, 2.0)
	k.place(Vector3(0.0, cam_y, -70.0), Vector3.FORWARD)
	k.paint(BOX, 0.4, 0.6)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(38.0, 0.0), Vector2(40.0, 3.0), Vector2(40.0, 28.0), Vector2(38.0, 31.0), Vector2(0.0, 31.0)]), 32)
	k.paint(ACCENT, 0.4, 0.7)
	k.lathe(PackedVector2Array([Vector2(39.0, 12.0), Vector2(40.6, 12.0), Vector2(40.6, 16.0), Vector2(39.0, 16.0)]), 32)
	k.paint(ALU, 0.4, 0.8)
	k.place(Vector3(0.0, cam_y, -107.0))
	k.box(Vector3(226.0, 22.0, 14.0), 6.0, 2.0)
	for x: float in [-103.0, 103.0]:
		k.place(Vector3(x, cam_y, -160.0))
		k.box(Vector3(14.0, 22.0, 120.0), 5.0, 2.0)
		k.place(Vector3(x - signf(x) * 7.0, cam_y, -200.0), Vector3(-signf(x), 0.0, 0.0))
		k.paint(BOX, 0.4, 0.6)
		k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(34.0, 0.0), Vector2(36.0, 3.0), Vector2(36.0, 24.0), Vector2(34.0, 27.0), Vector2(0.0, 27.0)]), 32)
		k.paint(ACCENT, 0.4, 0.7)
		k.lathe(PackedVector2Array([Vector2(35.0, 10.0), Vector2(36.6, 10.0), Vector2(36.6, 14.0), Vector2(35.0, 14.0)]), 32)
		k.paint(ALU, 0.4, 0.8)
		k.place(Vector3(signf(x) * 60.0, cam_y, -200.0))
		k.box(Vector3(6.0, 70.0, 90.0), 3.0, 1.0)

	# The camera: its body, the media module at the back, the lens with its
	# focus ring and glass, the record light, a cable to the gimbal.
	var body := Vector3(0.0, cam_y, -200.0)
	k.place(body)
	k.paint(CAMERA, 0.45, 0.3)
	k.box(Vector3(112.0, 112.0, 150.0), 8.0, 3.0)
	k.place(body + Vector3(0.0, 0.0, 80.0))
	k.paint(BOX, 0.5, 0.4)
	k.box(Vector3(96.0, 96.0, 14.0), 6.0, 1.5)
	k.place(body + Vector3(0.0, 58.0, 10.0))
	k.box(Vector3(60.0, 6.0, 100.0), 3.0, 1.0)
	k.place(body + Vector3(-40.0, 56.6, -60.0))
	k.paint(RED_LIGHT, 0.3, 0.0, Kit.GLOW)
	k.box(Vector3(10.0, 2.0, 5.0), 1.0)
	k.place(body + Vector3(0.0, 0.0, -75.0), Vector3.FORWARD)
	k.paint(ALU, 0.4, 0.8)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(36.0, 0.0), Vector2(36.0, 6.0), Vector2(0.0, 6.0)]), 32)
	k.paint(CAMERA, 0.5, 0.2)
	k.lathe(PackedVector2Array([Vector2(0.0, 6.0), Vector2(40.0, 6.0), Vector2(40.0, 34.0), Vector2(43.0, 36.0), Vector2(43.0, 70.0), Vector2(40.0, 72.0), Vector2(42.0, 74.0), Vector2(46.0, 96.0), Vector2(46.0, 112.0), Vector2(0.0, 112.0)]), 32)
	k.paint(Color(0.85, 0.85, 0.82), 0.4)
	k.lathe(PackedVector2Array([Vector2(43.0, 46.0), Vector2(43.6, 46.0), Vector2(43.6, 50.0), Vector2(43.0, 50.0)]), 32)
	k.paint(GLASS, 0.05, 0.7)
	k.lathe(PackedVector2Array([Vector2(0.0, 108.0), Vector2(38.0, 108.0), Vector2(32.0, 113.0), Vector2(18.0, 116.0), Vector2(0.0, 117.0)]), 32, true, false)
	k.place()
	k.paint(WIRE, 0.5)
	k.wire(Kit.smooth(PackedVector3Array([
		body + Vector3(40.0, 40.0, 87.0), body + Vector3(40.0, 55.0, 110.0), Vector3(10.0, arm_y + 20.0, -62.0 + 10.0), Vector3(0.0, arm_y - 2.0, -100.0),
	]), 4), 3.0, 8)

	# The tow release: a plate across the rails, the servo's case, the hook
	# whose throat holds the line where the sim's hook is, and its keeper.
	var plate_y := rail_y - rail_r
	for x: float in [-60.0, 60.0]:
		k.place(Vector3(x, rail_y, -16.0), Vector3.BACK)
		k.paint(ALU, 0.4, 0.8)
		k.lathe(PackedVector2Array([Vector2(rail_r, 0.0), Vector2(rail_r + 4.5, 0.0), Vector2(rail_r + 4.5, 32.0), Vector2(rail_r, 32.0)]), 16)
	k.place(Vector3(0.0, plate_y, 0.0))
	k.paint(CARBON, 0.36, 0.0, Kit.WEAVE)
	k.extrude(Kit.rounded_rect(Vector2.ZERO, Vector2(150.0, 44.0), 6.0), -PLATE, 0.0, 0.4)
	var case_top := plate_y - PLATE
	k.place(Vector3(0.0, case_top - 19.0, 0.0))
	k.paint(ALU, 0.4, 0.8)
	k.box(Vector3(30.0, 38.0, 44.0), 4.0, 1.5)
	k.place(Vector3(19.0, case_top - 16.0, -4.0))
	k.paint(BOX, 0.5)
	k.box(Vector3(10.0, 24.0, 32.0), 2.0, 0.6)
	k.place(Vector3(24.0, case_top - 10.0, -12.0), Vector3.RIGHT)
	k.paint(PLUG, 0.5)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(4.0, 0.0), Vector2(4.0, 3.0), Vector2(0.0, 3.0)]), 10)
	k.at = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-20.0)), Vector3(28.0, case_top - 10.0, -4.0))
	k.box(Vector3(2.0, 4.0, 22.0), 1.0)
	k.place()
	k.paint(WIRE, 0.5)
	k.wire(Kit.smooth(PackedVector3Array([Vector3(19.0, case_top - 4.0, 12.0), Vector3(19.0, case_top + 2.0, 24.0), Vector3(10.0, plate_y + 6.0, 40.0), Vector3(0.0, deck - 2.0, 60.0)]), 3), 1.6, 6)
	var case_bottom := case_top - 38.0
	# The hook, a steel jaw in the fore-and-aft plane, open to the back.
	var throat := HOOK.y + 7.0
	var hook := PackedVector3Array()
	hook.append(Vector3(0.0, case_bottom + 2.0, -10.0))
	hook.append(Vector3(0.0, throat, -10.0))
	for a in 9:
		var turn := PI + PI * a / 8.0
		hook.append(Vector3(0.0, throat + 10.0 * sin(turn), 10.0 * cos(turn)))
	hook.append(Vector3(0.0, throat + 8.0, 10.0))
	k.paint(STEEL, 0.3, 0.9)
	k.sweep(hook, Kit.rounded_rect(Vector2.ZERO, Vector2(6.0, 8.0), 1.5), Vector3.RIGHT)
	k.place(Vector3(0.0, case_bottom - 4.0, -6.0))
	k.box(Vector3(12.0, 8.0, 18.0), 2.0, 0.6)
	# The keeper the servo pulls back to let go.
	k.at = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-62.0)), Vector3(0.0, case_bottom - 8.5, 9.0))
	k.box(Vector3(5.0, 3.0, 22.0), 1.2)

	# The video link's two antennae and the strobe at the back.
	for x: float in [-1.0, 1.0]:
		var at := Vector3(x * 112.0, deck, 150.0)
		var lean := Vector3(x * sin(deg_to_rad(20.0)), -cos(deg_to_rad(20.0)), 0.15).normalized()
		k.place(at, Vector3.DOWN)
		k.paint(ALU, 0.4, 0.8)
		k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(8.0, 0.0), Vector2(8.0, 8.0), Vector2(0.0, 8.0)]), 12)
		k.at = Transform3D(Basis(Quaternion(Vector3.UP, lean)), at + Vector3.DOWN * 8.0 + lean * 52.0)
		k.paint(ANTENNA, 0.6)
		k.box(Vector3(18.0, 96.0, 7.0), 3.0, 1.0)
	k.place(Vector3(0.0, deck, 168.0), Vector3.DOWN)
	k.paint(DOME_BASE, 0.5, 0.3)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(13.0, 0.0), Vector2(13.0, 4.0), Vector2(0.0, 4.0)]), 20)
	k.paint(RED_LIGHT, 0.2, 0.0, Kit.GLOW)
	k.lathe(PackedVector2Array([Vector2(0.0, 4.0), Vector2(10.0, 4.0), Vector2(9.0, 10.0), Vector2(5.0, 13.0), Vector2(0.0, 14.0)]), 16, true, false)

	# The FPV camera in the nose, between the plates, in its bracket.
	var tilt := deg_to_rad(LENS_TILT)
	var looks := Vector3(0.0, sin(tilt), -cos(tilt))
	k.paint(ALU, 0.4, 0.8)
	for x: float in [-13.0, 13.0]:
		k.place(Vector3(x, 0.0, -196.0))
		k.box(Vector3(3.0, 2.0 * DECK, 26.0), 1.0)
	k.place(LENS - looks * 18.0, looks)
	k.paint(CAMERA, 0.4, 0.4)
	k.box(Vector3(19.0, 20.0, 19.0), 2.0, 0.6)
	k.place(LENS - looks * 8.0, looks)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(7.5, 0.0), Vector2(7.5, 6.0), Vector2(6.5, 7.5), Vector2(0.0, 7.5)]), 20)
	k.paint(GLASS, 0.05, 0.7)
	k.lathe(PackedVector2Array([Vector2(0.0, 7.4), Vector2(5.8, 7.4), Vector2(5.0, 8.2), Vector2(3.0, 8.8), Vector2(0.0, 9.0)]), 16, true, false)
