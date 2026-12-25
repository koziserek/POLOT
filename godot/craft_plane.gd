extends RefCounted
## The trainer as it is drawn: a 1.5 m high-wing club trainer on three
## wheels, of the kind of the Sig Kadet, Great Planes PT and Hangar 9 Alpha
## trainers in their electric versions (no one kit: the class, from memory).
## A box fuselage with a rounded turtledeck behind the wing, a dark
## windscreen and side windows, the flat-bottomed (Clark Y) wing in two
## halves held on with rubber bands over two dowels, strip ailerons on the
## outer halves each worked by its own servo, a flat tail with a one-piece
## elevator and a rudder reaching down past the fuselage, a red cowl with
## the 3536-size outrunner seen through its front opening and cheek inlets,
## a spinner and a 10x7 electric prop, a bent aluminium main gear, a
## steerable nose wheel on a 4 mm wire leg with its coil, an FPV camera and
## transmitter on a tower over the wing, and a tow release on the turtledeck.
## Made here from measures (millimetres) with craft_kit.gd; drone_model.gd
## puts it together.
##
## What agrees with the sim (`plane()` in crates/core/src/airframe.rs): the
## wing's span (1.5 m, to the sim's wing-tip contacts; its panels end 2.5 mm
## short of them), chord (220 mm), its quarter chord 50 mm ahead of the
## centre of mass and 70 mm over it at the root, 4 degrees of dihedral; the
## inner panels set 0.09 rad and the outer 0.055 rad as the sim's panels are
## on average (0.09 out to the half span, then washed out to 0.02 at the tip;
## the drawn chord line is 0.038 rad flatter than the sim's number, which
## counts the camber of the section in: drawn, the root is set 3 degrees and
## the tip 1); ailerons on the outer panels (397 to 698 mm out); the
## tailplane 460 x 130 mm, its middle 20 mm up and 750 mm back, elevator
## hinge 807 mm back; the fin 190 mm high over its middle 110 mm up, rudder
## hinge 835 mm back; the fuselage 110 mm deep about the centre of mass; the
## propeller's hub 320 mm ahead (from `layout`) and 127 mm in radius (from
## `prop_radius`); the wheels' middles on the sim's three wheel contacts
## (nose 0, -160, -260; mains +-160, -160, 60) and 30 mm in radius, so the
## plane stands level, 190 mm over the ground, on what is drawn; the tow
## release's ring round the sim's tow hook (0, 80, 200).
##
## Real sizes (from memory, typical of the class): fuselage 98 mm wide;
## cowl 74 mm wide at its face; spinner 45 mm; 3536 outrunner (35 mm bell);
## wheels 60 x 22 mm (nose 60 x 20); aluminium gear 25 x 3 mm; nose leg 4 mm
## wire; pushrods 1.6 mm wire; 6 mm dowels; #64 rubber bands; standard
## servos for the tail (inside), mini servos in the wing; 19 mm micro FPV
## camera.
##
## Triangles / vertices: body 32,230 / 26,190; each aileron 590 / 540;
## elevator 790 / 550; rudder 420 / 310; nose wheel 3,870 / 3,060; bell
## (spinner and motor can) 2,480 / 2,300; prop 600 / 480 (printed by
## tools/preview_craft_plane.gd). Draw calls: body 1, the four surfaces 4,
## the nose wheel 1, the bell 1, the prop 1, its disc 1: 9.
##
## Colours (sRGB, change them below): white (0.93, 0.93, 0.91) with red
## (0.85, 0.20, 0.10) trim as the trainer was before (cowl, spinner, stripe,
## wing tips and the control surfaces), black windows and tyres, off-white
## nylon hubs, horns and bearing, bare aluminium gear, tan rubber bands, a
## dark grey prop. Lights: red on the left tip, green on the right, white on
## the fin, the transmitter's blue LED.
##
## What moves, and how it is driven: the left and right ailerons, the
## elevator and the rudder each turn about their hinge line (`surfaces`,
## in drone_model's order, each with the frame its hinge sits in and the
## axis it turns about there; `set_surfaces` turns them as it does today);
## the nose wheel and its leg turn about the leg with the rudder
## (`nose_wheel`); the prop, the spinner and the motor's can turn with the
## rotor (`props`, `bell`).
##
## To put it in the game, drone_model.gd:
##   const PlaneCraft := preload("res://craft_plane.gd")
##   var _nose_wheel: Node3D = null
##   func setup_plane(layout: PackedVector4Array, prop_radius: float) -> void:
##       var made: Dictionary = PlaneCraft.build(layout, prop_radius)
##       _assemble(made, layout, prop_radius)
##       size = 0.75 / RACER_REACH
##       for part: Dictionary in made["surfaces"]:
##           _hinges.append(_moving(part))
##       _nose_wheel = _moving(made["nose_wheel"])
##   ## A part that turns about `axis` in the frame `frame`.
##   func _moving(part: Dictionary) -> Node3D:
##       var frame := Node3D.new()
##       frame.transform = part["frame"]
##       add_child(frame)
##       var hinge := Node3D.new()
##       hinge.set_meta("axis", part["axis"])
##       frame.add_child(hinge)
##       _into = hinge
##       _add(part["mesh"], Vector3.ZERO, Kit.paint_material())
##       _into = self
##       return hinge
## in `_assemble`, after `mount.position = ...`, so that a plane's shaft
## points along the nose:
##       if made.get("forward", false):
##           mount.rotation_degrees.x = -90.0
## and at the end of `set_surfaces` (after the four hinges are turned):
##       if _nose_wheel != null:
##           _nose_wheel.basis = Basis(Vector3.UP, -deg_to_rad(NOSE_STEER) * surfaces[2])
## with `const NOSE_STEER := 20.0` (rudder right, the wheel turns right).

const Kit := preload("res://craft_kit.gd")

# Colours (sRGB): change them here.
const WHITE := Color(0.89, 0.89, 0.87)
const RED := Color(0.85, 0.20, 0.10)
const GLASS := Color(0.035, 0.045, 0.06)
const INSIDE := Color(0.16, 0.16, 0.17)
const PLY := Color(0.72, 0.58, 0.38)
const WOOD := Color(0.80, 0.64, 0.42)
const BAND := Color(0.78, 0.58, 0.34)
const ALUMINIUM := Color(0.78, 0.79, 0.81)
const STEEL := Color(0.56, 0.57, 0.60)
const TYRE := Color(0.045, 0.045, 0.05)
const HUB := Color(0.90, 0.89, 0.84)
const NYLON := Color(0.93, 0.91, 0.85)
const SERVO := Color(0.07, 0.07, 0.08)
const SERVO_ARM := Color(0.92, 0.92, 0.90)
const MOTOR_BELL := Color(0.72, 0.73, 0.76)
const MOTOR_BAND := Color(0.10, 0.10, 0.11)
const MOTOR_BASE := Color(0.12, 0.12, 0.13)
const WINDING := Color(0.72, 0.38, 0.16)
const WIRE := Color(0.03, 0.03, 0.03)
const CARBON := Color(0.035, 0.036, 0.04)
const TPU := Color(0.05, 0.05, 0.055)
const CAMERA := Color(0.03, 0.03, 0.035)
const LENS := Color(0.03, 0.04, 0.08)
const BOARD := Color(0.03, 0.10, 0.06)
const SHIELD := Color(0.62, 0.63, 0.65)
const ANTENNA := Color(0.06, 0.06, 0.07)
const LIGHT_LEFT := Color(1.0, 0.05, 0.03)
const LIGHT_RIGHT := Color(0.05, 1.0, 0.20)
const LIGHT_TAIL := Color(1.0, 1.0, 0.92)
const LIGHT_VTX := Color(0.10, 0.40, 1.0)
## The prop: dark grey, as most electric 10x7s are.
const PROP := Color(0.10, 0.10, 0.11)

# Measures, mm.
## The wing: as `plane()` has it.
const DIHEDRAL := 0.06981317
const ROOT_Y := 70.0
const QUARTER_Z := -50.0
const CHORD := 220.0
const HALF := 750.0
## The sim's incidence counts the camber in; the drawn chord line is this
## much flatter.
const DATUM := 0.038
## The ailerons, along the span, and where their hinge (the middle of their
## round leading edge) is along the chord; where the wing ends before them.
const AILERON_IN := 397.0
const AILERON_OUT := 698.0
const HINGE_F := 0.785
const BAY_F := 0.75
## The tail: tailplane middle, elevator hinge, rudder hinge.
const STAB_Y := 20.0
const STAB_LE := 717.5
const STAB_TIP := 230.0
const ELEVATOR_HINGE := 807.0
const ELEVATOR_TE := 847.5
const RUDDER_HINGE := 835.0
const RUDDER_TE := 900.0
const FIN_TOP := 203.0
const TAIL_END := 831.0
## The cowl's face and the firewall.
const COWL_FACE := -298.0
const COWL_BACK := -200.0
const FIREWALL := -250.0
## The wheels, on the sim's contacts.
const WHEEL_RADIUS := 30.0
const NOSE_WHEEL := Vector3(0.0, -160.0, -260.0)
const MAIN_WHEEL := Vector3(160.0, -160.0, 60.0)
## The FPV camera's lens, where the game's on-board view has always been.
const LENS_AT := Vector3(0.0, 170.0, -20.0)
const TOW_HOOK := Vector3(0.0, 80.0, 200.0)

## Clark Y, upper and lower, over the chord (share of it).
const UPPER := [[0.0, 0.035], [0.0125, 0.0545], [0.025, 0.065], [0.05, 0.079], [0.075, 0.0885], [0.1, 0.096], [0.15, 0.1068], [0.2, 0.114],
	[0.3, 0.117], [0.4, 0.1145], [0.5, 0.1052], [0.6, 0.0915], [0.7, 0.0737], [0.8, 0.0522], [0.9, 0.0281], [0.95, 0.0147], [1.0, 0.0012]]
const LOWER := [[0.0, 0.035], [0.0125, 0.0165], [0.025, 0.011], [0.05, 0.0055], [0.075, 0.0025], [0.1, 0.0009], [0.15, 0.0], [0.3, 0.0],
	[0.6, 0.0], [1.0, 0.0]]

enum { FULL, BAY, AILERON }

## The tables over the root of the chord share, which is smooth round the
## leading edge.
static var _upper_s: Array = []
static var _lower_s: Array = []


## The meshes of it: `layout` is `Drone.get_rotor_layout()` and
## `prop_radius` in metres as the sim gives them.
static func build(layout: PackedVector4Array, prop_radius: float) -> Dictionary:
	_tables()
	var k := Kit.new()
	var hub := Vector3(layout[0].x, layout[0].y, layout[0].z) * 1000.0
	var radius := prop_radius * 1000.0

	_fuselage(k)
	_cowl(k, hub)
	_wing(k)
	_tail(k)
	_gear(k)
	_camera(k)

	# The tow release on the turtledeck: a servo-worked pin through a ring
	# round the sim's hook.
	var deck := _top_y(TOW_HOOK.z)
	k.place(Vector3(0.0, deck + 0.6, TOW_HOOK.z))
	k.paint(PLY, 0.7)
	k.box(Vector3(26.0, 1.6, 44.0), 3.0, 0.4)
	k.place(Vector3(0.0, 0.5 * (deck + TOW_HOOK.y - 4.0), TOW_HOOK.z + 6.0))
	k.paint(SERVO, 0.5)
	k.box(Vector3(12.0, TOW_HOOK.y - 4.0 - deck, 24.0), 1.5, 0.5)
	k.paint(NYLON, 0.6)
	k.place(Vector3(0.0, TOW_HOOK.y - 3.0, TOW_HOOK.z - 6.0))
	k.box(Vector3(8.0, 6.0, 6.0), 1.0, 0.5)
	k.place()
	k.paint(STEEL, 0.3, 0.9)
	var ring := PackedVector3Array()
	for s in 17:
		var a := TAU * s / 16.0
		ring.append(TOW_HOOK + Vector3(0.0, 5.5 * sin(a), 5.5 * cos(a)))
	k.wire(ring, 1.1, 6)
	k.wire(PackedVector3Array([TOW_HOOK + Vector3(0.0, 0.0, -9.0), TOW_HOOK + Vector3(0.0, 0.0, 11.0)]), 0.8, 6)

	var surfaces: Array = []
	for side: float in [-1.0, 1.0]:
		surfaces.append(_aileron(side))
	surfaces.append(_elevator())
	surfaces.append(_rudder())
	var nose := _nose_wheel()

	var bell := _bell(hub)
	var props: Array[ArrayMesh] = []
	var prop_counts: Array = []
	for lead: float in [1.0, -1.0]:
		var prop := _prop(radius, lead)
		props.append(prop.mesh())
		prop_counts.append([prop.triangles(), prop._v.size()])

	var counts := {"body": [k.triangles(), k._v.size()], "bell": [bell.triangles(), bell._v.size()], "prop": prop_counts[0]}
	var triangles: int = k.triangles() + bell.triangles() + prop_counts[0][0]
	var moving: Array = []
	for part: Dictionary in surfaces + [nose]:
		var kit: Kit = part["kit"]
		triangles += kit.triangles()
		moving.append([kit.triangles(), kit._v.size()])
		part["mesh"] = kit.mesh()
		part.erase("kit")
	counts["surfaces"] = moving

	return {
		"body": k.mesh(true),
		"bell": bell.mesh(),
		# Clockwise seen from above first, as the layout's +1. (For a prop
		# on the nose, turned to point along it, "above" is in front of the
		# plane: the sim's trainer turns its prop clockwise seen from in
		# front, the other way from a usual tractor prop, and the blades'
		# pitch here suits that.)
		"props": props,
		"front": PROP,
		"rear": PROP,
		# The rotor's axis along the nose: drone_model turns its mount.
		"forward": true,
		"surfaces": surfaces,
		"nose_wheel": nose,
		"camera_at": LENS_AT * 0.001,
		"camera_tilt": 0.0,
		"triangles": triangles,
		"counts": counts,
	}


# The fuselage.

## Its measures at `z`: half its width, its bottom, the top of its sides
## and how far its top is crowned over them.
static func _fus(z: float) -> PackedFloat32Array:
	var hw := _lin([[-250.0, 47.0], [-200.0, 49.0], [120.0, 49.0], [420.0, 34.0], [700.0, 18.0], [TAIL_END, 12.5]], z)
	var yb := _lin([[-250.0, -50.0], [-170.0, -55.0], [150.0, -55.0], [450.0, -41.0], [700.0, -27.0], [TAIL_END, -22.5]], z)
	var ys: float
	if z <= -100.0:
		ys = _lin([[-250.0, 27.0], [-200.0, 31.0], [-150.0, 37.0], [-100.0, _saddle(-100.0)]], z)
	elif z <= 113.0:
		ys = _saddle(z)
	else:
		ys = _lin([[113.0, _saddle(113.0)], [118.0, 55.0], [300.0, 45.0], [500.0, 33.0], [715.0, 16.5], [TAIL_END, 16.5]], z)
	var crown := _lin([[-250.0, 4.0], [-150.0, 4.0], [-104.0, 3.0], [-100.0, 0.0], [113.0, 0.0], [118.0, 6.0], [300.0, 10.0], [500.0, 10.0],
		[690.0, 8.0], [705.0, 5.0], [716.0, 0.0], [TAIL_END, 0.0]], z)
	return PackedFloat32Array([hw, yb, ys, crown])


## The top of the fuselage on its middle line at `z`.
static func _top_y(z: float) -> float:
	var f := _fus(z)
	return f[2] + f[3]


## Under the wing the fuselage's top is its saddle: just under the wing's
## underside at the root.
static func _saddle(z: float) -> float:
	var best := INF
	var last := Vector3.ZERO
	for s in 81:
		var f := pow(s / 80.0, 2.0)
		var p := _wing_at(0.001, f, false)
		if s > 0 and z >= last.z and z <= p.z:
			best = lerpf(last.y, p.y, (z - last.z) / maxf(p.z - last.z, 1.0e-4))
		last = p
	return (best if best < INF else last.y) - 0.3


## A section of a box with rounded corners and a crowned top, round from
## the top of its left side over the top and down the right: (x, y).
static func _section(hw: float, yb: float, ys: float, crown: float, rt := 6.0, rb := 7.0) -> PackedVector2Array:
	var loop := PackedVector2Array()
	var top := hw - rt
	for s in 4:
		var a := PI - s * PI / 8.0
		loop.append(Vector2(-top + rt * cos(a), ys - rt + rt * sin(a)))
	for s in 9:
		var x := lerpf(-top, top, s / 8.0)
		loop.append(Vector2(x, ys + crown * (1.0 - pow(x / top, 2.0))))
	for s in range(1, 5):
		var a := 0.5 * PI - s * PI / 8.0
		loop.append(Vector2(top + rt * cos(a), ys - rt + rt * sin(a)))
	for s in 5:
		var a := -s * PI / 8.0
		loop.append(Vector2(hw - rb + rb * cos(a), yb + rb + rb * sin(a)))
	for s in range(1, 4):
		loop.append(Vector2(lerpf(hw - rb, -(hw - rb), s / 4.0), yb))
	for s in 5:
		var a := -0.5 * PI - s * PI / 8.0
		loop.append(Vector2(-(hw - rb) + rb * cos(a), yb + rb + rb * sin(a)))
	return loop


static func _fus_section(z: float, grow := 0.0) -> PackedVector2Array:
	var f := _fus(z)
	return _section(f[0] + grow, f[1] - grow, f[2] + grow, f[3])


static func _fuselage(k: Kit) -> void:
	var zs: Array[float] = [FIREWALL, -235.0, -215.0, -200.0, -185.0, -170.0, -150.0, -135.0, -120.0, -108.0, -100.0]
	for z in range(-90, 113, 10):
		zs.append(float(z))
	zs.append_array([113.0, 118.0, 125.0, 140.0, 170.0, 210.0, 260.0, 320.0, 390.0, 420.0, 460.0, 540.0, 620.0, 680.0, 700.0, 710.0, 716.0,
		730.0, 760.0, 800.0, 820.0, TAIL_END])
	var rings: Array = []
	for z in zs:
		rings.append(_ring3(_fus_section(z), z))
	k.paint(WHITE, 0.45)
	_loft(k, rings, true, true)

	# The firewall in front, the sternpost at the back.
	k.at = Transform3D(Basis(Vector3.RIGHT, Vector3(0.0, 0.0, -1.0), Vector3.UP), Vector3(0.0, 0.0, FIREWALL))
	k.paint(PLY, 0.75)
	k.extrude(_fus_section(FIREWALL, -1.0), 0.0, 3.0, 0.4)

	# The windscreen: over the top and down the sides between the hatch
	# and the wing, a little proud of the skin.
	var sheet := PackedVector3Array()
	var cols := 0
	for s in 13:
		var z := lerpf(-150.0, -100.5, s / 12.0)
		var f := _fus(z)
		var top := _section(f[0] + 0.5, f[1], f[2] + 0.5, f[3])
		var row := PackedVector2Array([Vector2(-f[0] - 0.5, f[2] - 18.0)])
		for c in 17:
			row.append(top[c])
		row.append(Vector2(f[0] + 0.5, f[2] - 18.0))
		cols = row.size()
		sheet.append_array(_ring3(row, z))
	k.place()
	k.paint(GLASS, 0.06, 0.3)
	k.grid(sheet, cols, false)
	# The windscreen's frame along its back edge, under the wing's front.
	# Side windows: two to a side under the wing.
	for side: float in [-1.0, 1.0]:
		for window: Vector2 in [Vector2(-96.0, -30.0), Vector2(-20.0, 58.0)]:
			var outline := PackedVector2Array()
			for z: float in [window.x, window.y]:
				outline.append(Vector2(z * side, 16.0))
			for z: float in [window.y, window.x]:
				outline.append(Vector2(z * side, _fus(z)[2] - 9.0))
			outline = Kit.grown(Kit.grown(outline, -7.0), 7.0)
			k.at = Transform3D(Basis(Vector3(0.0, 0.0, side), Vector3(side, 0.0, 0.0), Vector3.UP), Vector3.ZERO)
			k.extrude(outline, 49.15, 49.7, 0.2)

	# The red stripe along each side, from the cowl to the tail, under the
	# windows.
	for side: float in [-1.0, 1.0]:
		var path := PackedVector3Array()
		var scales := PackedFloat32Array()
		for z: float in [-201.0, -150.0, -100.0, 0.0, 120.0, 260.0, 420.0, 560.0, 700.0, 780.0, 826.0]:
			var f := _fus(z)
			var middle := 0.5 * (f[1] + minf(f[2], 16.0))
			path.append(Vector3(side * (f[0] + 0.35), middle, z))
			scales.append(clampf((minf(f[2], 16.0) - f[1]) / 60.0, 0.45, 1.0))
		k.place()
		k.paint(RED, 0.45)
		k.sweep(path, Kit.strip(0.7, 14.0), Vector3.UP, false, true, scales)

	# The hatch over the battery, its edge, its catch.
	k.paint(INSIDE, 0.6)
	var edge := PackedVector3Array()
	for p: Vector2 in Kit.rounded_rect(Vector2(0.0, -176.0), Vector2(74.0, 48.0), 6.0, 3):
		var f := _fus(p.y)
		var top := f[0] - 6.0
		edge.append(Vector3(p.x, f[2] + f[3] * (1.0 - pow(p.x / top, 2.0)) + 0.3, p.y))
	k.sweep(edge, Kit.strip(1.2, 0.5), Vector3.UP, true)
	k.place(Vector3(0.0, _top_y(-196.0) + 0.5, -196.0))
	k.paint(NYLON, 0.5)
	k.box(Vector3(12.0, 2.0, 5.0), 1.0, 0.4)

	# The dowels the rubber bands go round.
	k.paint(WOOD, 0.7)
	for at: Vector2 in [Vector2(-121.0, 54.0), Vector2(132.0, 43.0)]:
		k.place(Vector3(0.0, at.y, at.x), Vector3.RIGHT)
		k.lathe(PackedVector2Array([Vector2(0.0, -64.0), Vector2(3.0, -64.0), Vector2(3.0, 64.0), Vector2(0.0, 64.0)]), 10)

	# The pushrods' exits on the rear fuselage, the receiver's antennae out
	# of the sides behind the wing.
	for side: float in [-1.0, 1.0]:
		var f := _fus(640.0)
		k.place(Vector3(side * f[0], -3.0, 640.0), Vector3(side, 0.0, 0.0))
		k.paint(TPU, 0.6)
		k.lathe(PackedVector2Array([Vector2(0.0, -1.0), Vector2(3.6, -1.0), Vector2(3.0, 2.2), Vector2(0.0, 2.2)]), 10)
		var at := Vector3(side * (_fus(190.0)[0] - 0.5), 8.0, 190.0)
		k.place()
		k.paint(ANTENNA, 0.6)
		k.wire(PackedVector3Array([at, at + Vector3(side * 6.0, -6.0, 14.0), at + Vector3(side * 9.0, -18.0, 38.0)]), 0.9, 5)
		k.paint(SHIELD, 0.4, 0.6)
		k.wire(PackedVector3Array([at + Vector3(side * 9.0, -18.0, 38.0), at + Vector3(side * 10.0, -21.0, 48.0)]), 0.6, 5)


# The cowl and the motor.

static func _cowl_section(z: float, grow := 0.0) -> PackedVector2Array:
	var t := clampf((z - COWL_FACE) / (COWL_BACK - 40.0 - COWL_FACE), 0.0, 1.0)
	var ease := sin(0.5 * PI * t)
	var back := _fus(COWL_BACK)
	var hw := lerpf(37.0, back[0] + 1.2, ease)
	var yb := lerpf(-36.0, back[1] - 1.2, ease)
	var ys := lerpf(30.0, back[2] + 1.2, ease)
	var crown := lerpf(0.0, back[3], t)
	var rt := lerpf(15.0, 6.0, t)
	var rb := lerpf(15.0, 7.0, t)
	return _section(hw + grow, yb - grow, ys + grow, crown, rt, rb)


static func _cowl(k: Kit, hub: Vector3) -> void:
	var zs: Array[float] = [COWL_FACE, -294.0, -287.0, -278.0, -268.0, -256.0, -246.0, -240.0, -220.0, COWL_BACK]
	var outer: Array = []
	var inner: Array = []
	for z in zs:
		outer.append(_ring3(_cowl_section(z), z))
		inner.append(_ring3(_cowl_section(z, -1.6), z))
	k.paint(RED, 0.3, 0.0)
	_loft(k, outer, false, false)
	k.paint(INSIDE, 0.7)
	_loft(k, inner, false, false, true)
	# The face: an opening round the motor's can, a cheek inlet either side
	# below it.
	var face := _cowl_section(COWL_FACE)
	var holes: Array = [Kit.circle(Vector2(hub.x, hub.y), 21.0, 32)]
	for side: float in [-1.0, 1.0]:
		holes.append(Kit.rounded_rect(Vector2(side * 23.0, -23.0), Vector2(13.0, 10.0), 3.5, 3))
	k.at = Transform3D(Basis(Vector3.RIGHT, Vector3(0.0, 0.0, -1.0), Vector3.UP), Vector3(0.0, 0.0, COWL_FACE))
	k.paint(RED, 0.3, 0.0)
	k.extrude(face, 0.0, 3.5, 1.3, holes)
	# The screws that hold it.
	k.paint(STEEL, 0.35, 0.9)
	for side: float in [-1.0, 1.0]:
		for at: Vector2 in [Vector2(-212.0, 12.0), Vector2(-212.0, -30.0)]:
			var sec := _fus(COWL_BACK)
			k.place(Vector3(side * (sec[0] + 1.0), at.y, at.x), Vector3(side, 0.0, 0.0))
			k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(2.6, 0.0), Vector2(2.4, 0.8), Vector2(0.0, 1.3)]), 10)

	# The motor's still parts: the stator under the can, its base, the
	# cross mount on four posts from the firewall, the three leads.
	var forward := Vector3(0.0, 0.0, -1.0)
	k.place(Vector3(hub.x, hub.y, -268.0), forward)
	k.paint(WINDING, 0.45, 0.7)
	k.lathe(PackedVector2Array([Vector2(0.0, 9.0), Vector2(15.2, 9.0), Vector2(15.2, 35.0), Vector2(0.0, 35.0)]), 24)
	k.paint(MOTOR_BASE, 0.4, 0.8)
	k.lathe(PackedVector2Array([Vector2(0.0, 3.0), Vector2(15.0, 3.0), Vector2(15.0, 9.0), Vector2(5.0, 10.0), Vector2(0.0, 10.0)]), 24)
	var cross := Kit.joined([
		Kit.slot(Vector2(-20.0, -20.0), Vector2(20.0, 20.0), 5.0),
		Kit.slot(Vector2(-20.0, 20.0), Vector2(20.0, -20.0), 5.0),
		Kit.circle(Vector2.ZERO, 12.0, 20),
	])
	var cross_holes: Array = [Kit.circle(Vector2.ZERO, 4.0, 12)]
	for s in 4:
		cross_holes.append(Kit.circle(Vector2.from_angle(PI * (0.25 + 0.5 * s)) * 9.0, 1.4, 8))
	k.at = Transform3D(Basis(Vector3.RIGHT, forward, Vector3.UP), Vector3(hub.x, hub.y, -268.0))
	k.extrude(cross, 0.0, 3.0, 0.4, cross_holes)
	k.paint(ALUMINIUM, 0.35, 0.85)
	for s in 4:
		var at := Vector2.from_angle(PI * (0.25 + 0.5 * s)) * 25.0
		k.place(Vector3(hub.x + at.x, hub.y + at.y, FIREWALL - 3.0), forward)
		k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(3.0, 0.0), Vector2(3.0, 15.0), Vector2(0.0, 15.0)]), 10)
	k.place()
	for s in 3:
		k.paint([WIRE, Color(0.10, 0.20, 0.60), Color(0.80, 0.65, 0.08)][s] as Color, 0.55)
		var x := (s - 1) * 4.0
		k.wire(Kit.smooth(PackedVector3Array([Vector3(x, -13.0, -272.0), Vector3(x * 1.3, -22.0, -265.0), Vector3(x * 1.5, -26.0, -252.0)]), 3), 1.3, 6)
	# The nose leg's bearing on the firewall.
	k.place(Vector3(0.0, -19.0, NOSE_WHEEL.z + 3.5))
	k.paint(NYLON, 0.55)
	k.box(Vector3(18.0, 22.0, 13.0), 2.0, 0.6)
	k.paint(STEEL, 0.35, 0.9)
	for x: float in [-6.0, 6.0]:
		k.place(Vector3(x, -12.0, NOSE_WHEEL.z - 3.0), forward)
		k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(2.2, 0.0), Vector2(2.2, 1.6), Vector2(0.0, 1.6)]), 8)


## What turns with the prop, about the prop's middle, its axis +Y (along
## the nose): the spinner, the collet, and the motor's can with its open
## front, through which the windings show.
static func _bell(hub: Vector3) -> Kit:
	var b := Kit.new()
	# Up the axis from the prop is towards the nose; the body's z here.
	var face := -(-305.0 - hub.z)
	var rim := -(-277.0 - hub.z)
	b.paint(MOTOR_BELL, 0.28, 0.9)
	b.lathe(PackedVector2Array([Vector2(16.2, rim), Vector2(17.5, rim), Vector2(17.5, face - 1.5), Vector2(17.0, face - 1.1), Vector2(16.2, face - 1.1)]), 32)
	b.paint(MOTOR_BAND, 0.4, 0.6)
	b.lathe(PackedVector2Array([Vector2(17.5, rim + 7.0), Vector2(17.65, rim + 7.0), Vector2(17.65, rim + 15.0), Vector2(17.5, rim + 15.0)]), 32)
	var openings: Array = [Kit.circle(Vector2.ZERO, 4.0, 12)]
	for s in 6:
		var opening := PackedVector2Array()
		for step in 6:
			opening.append(Vector2.from_angle(TAU * s / 6.0 + deg_to_rad(-20.0 + 8.0 * step)) * 14.2)
		for step in 4:
			opening.append(Vector2.from_angle(TAU * s / 6.0 + deg_to_rad(15.0 - 10.0 * step)) * 7.5)
		openings.append(opening)
	b.paint(MOTOR_BELL, 0.28, 0.9)
	b.extrude(Kit.circle(Vector2.ZERO, 17.5, 32), face - 1.6, face, 0.4, openings)
	b.paint(STEEL, 0.3, 0.9)
	b.lathe(PackedVector2Array([Vector2(0.0, face - 30.0), Vector2(4.0, face - 30.0), Vector2(4.0, -9.0), Vector2(0.0, -9.0)]), 12)
	b.lathe(PackedVector2Array([Vector2(0.0, face), Vector2(7.0, face), Vector2(6.0, -9.0), Vector2(0.0, -9.0)]), 16)
	# The spinner: its back plate behind the prop, the cone over it.
	b.paint(RED, 0.25, 0.0)
	b.lathe(PackedVector2Array([Vector2(0.0, -9.5), Vector2(22.5, -9.5), Vector2(22.5, -6.5), Vector2(0.0, -6.5)]), 32)
	b.lathe(PackedVector2Array([Vector2(22.3, -6.5), Vector2(22.2, -2.0), Vector2(21.2, 5.0), Vector2(19.0, 12.5), Vector2(15.8, 20.0),
		Vector2(11.6, 27.0), Vector2(6.8, 33.0), Vector2(2.6, 37.0), Vector2(0.0, 38.5)]), 32, false, false)
	return b


## The prop: a 10x7 electric two-blade, narrow at the root, widest at
## two-fifths of its radius, its tips swept and rounded.
static func _prop(radius: float, lead: float) -> Kit:
	var p := Kit.new()
	p.paint(PROP, 0.45)
	p.lathe(PackedVector2Array([Vector2(3.2, -6.0), Vector2(10.5, -6.0), Vector2(11.5, -4.5), Vector2(11.5, 4.5), Vector2(10.5, 6.0), Vector2(3.2, 6.0)]), 24)
	var pitch := 177.8
	var pitches := [[8.0, 38.0], [20.0, 44.0], [30.0, 42.0]]
	for r: float in [40.0, 50.0, 65.0, 80.0, 100.0, radius]:
		pitches.append([r, rad_to_deg(atan(pitch / (TAU * r)))])
	for b in 2:
		p.at = Transform3D(Basis(Vector3.UP, PI * b), Vector3.ZERO)
		p.blade(8.0, radius,
			[[8.0, 11.0], [18.0, 14.5], [30.0, 19.0], [45.0, 22.0], [60.0, 21.5], [80.0, 18.5], [100.0, 14.5], [radius - 12.0, 11.0], [radius - 4.0, 7.5], [radius - 1.0, 4.0], [radius, 1.5]],
			pitches,
			[[8.0, 0.0], [60.0, -1.0], [100.0, 1.5], [radius, 5.0]], lead)
	return p


# The wing.

static func _tables() -> void:
	if not _upper_s.is_empty():
		return
	for pair: Array in UPPER:
		_upper_s.append([sqrt(pair[0]), pair[1]])
	for pair: Array in LOWER:
		_lower_s.append([sqrt(pair[0]), pair[1]])


## The section's surface over its chord line (leading to trailing edge) at
## the share `f` of the chord, as a share of the chord.
static func _surface(f: float, upper: bool) -> float:
	_tables()
	return Kit.table(_upper_s if upper else _lower_s, sqrt(clampf(f, 0.0, 1.0))) - 0.035 * (1.0 - f)


## The chord line's angle, drawn, at `x` out.
static func _incidence(x: float) -> float:
	x = absf(x)
	var sim := 0.09 if x <= 375.0 else lerpf(0.09, 0.02, (x - 375.0) / 375.0)
	return sim - DATUM


## A point of the wing: `u` back from the quarter chord, `v` up from the
## chord line, at `x` (the side by its sign).
static func _wing_point(x: float, u: float, v: float) -> Vector3:
	var i := _incidence(x)
	var side := 1.0 if x >= 0.0 else -1.0
	var uu := u * cos(i) + v * sin(i)
	var vv := v * cos(i) - u * sin(i)
	var normal := Vector3(-side * sin(DIHEDRAL), cos(DIHEDRAL), 0.0)
	return Vector3(x, ROOT_Y + absf(x) * tan(DIHEDRAL), QUARTER_Z) + normal * vv + Vector3(0.0, 0.0, uu)


static func _wing_at(x: float, f: float, upper: bool, lift := 0.0) -> Vector3:
	return _wing_point(x, (f - 0.25) * CHORD, _surface(f, upper) * CHORD + (lift if upper else -lift))


## The section of the kind given, (share of the chord along it, share up).
static func _profile(kind: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	if kind == AILERON:
		var r := 0.5 * (_surface(HINGE_F, true) - _surface(HINGE_F, false))
		var mid := 0.5 * (_surface(HINGE_F, true) + _surface(HINGE_F, false))
		for s in 9:
			var f := lerpf(1.0, HINGE_F, s / 8.0)
			out.append(Vector2(f, _surface(f, true)))
		for s in range(1, 10):
			var a := 0.5 * PI + PI * s / 10.0
			out.append(Vector2(HINGE_F + r * cos(a), mid + r * sin(a)))
		for s in 9:
			var f := lerpf(HINGE_F, 1.0, s / 8.0)
			out.append(Vector2(f, _surface(f, false)))
	else:
		var end := 1.0 if kind == FULL else BAY_F
		var n := 30
		for s in n + 1:
			var f := end * pow(1.0 - float(s) / n, 2.0)
			out.append(Vector2(f, _surface(f, true)))
		for s in range(1, n + 1):
			var f := end * pow(float(s) / n, 2.0)
			out.append(Vector2(f, _surface(f, false)))
	# Sharp at the trailing edge (or the back of the bay).
	out.insert(0, out[0])
	out.append(out[-1])
	return out


## The ring of the wing at `x` of the kind given; `k` shrinks it towards
## the tip: rounded back from the leading edge in plan, and thinner.
static func _wing_ring(x: float, kind: int, k := 1.0) -> PackedVector3Array:
	var ring := PackedVector3Array()
	for p in _profile(kind):
		var f := 0.8 + (p.x - 0.8) * k
		ring.append(_wing_point(x, (f - 0.25) * CHORD, p.y * CHORD * pow(k, 0.6)))
	return ring


static func _wing(k: Kit) -> void:
	for side: float in [-1.0, 1.0]:
		var inner: Array = []
		for x: float in [0.01, 60.0, 200.0, AILERON_IN - 2.0]:
			inner.append(_wing_ring(side * x, FULL))
		var bay: Array = []
		for x: float in [AILERON_IN - 2.0, 470.0, 550.0, 625.0, AILERON_OUT + 2.0]:
			bay.append(_wing_ring(side * x, BAY))
		var tip: Array = []
		for a: float in [0.0, 0.0, 20.0, 38.0, 54.0, 68.0, 79.0, 86.0, 89.5]:
			var x := AILERON_OUT + 2.0 if tip.is_empty() else 722.0 + 28.0 * sin(deg_to_rad(a))
			tip.append(_wing_ring(side * x, FULL, cos(deg_to_rad(a))))
		if side < 0.0:
			inner.reverse()
			bay.reverse()
			tip.reverse()
		k.place()
		k.paint(WHITE, 0.4)
		_loft(k, inner, side < 0.0, side > 0.0)
		_loft(k, bay, true, true)
		k.paint(RED, 0.4)
		_loft(k, tip, true, true)

		# The rubber bands, three straight on each side and two crossed.
		k.paint(BAND, 0.8)
		var bands: Array[Vector2] = [Vector2(50.0, 50.0), Vector2(55.0, 55.0), Vector2(60.0, 60.0), Vector2(57.0, -57.0), Vector2(53.0, -53.0)]
		for band in bands:
			var path := PackedVector3Array([Vector3(side * band.x, 57.5, -121.0), _wing_at(side * band.x, 0.0, true, -4.0) + Vector3(0.0, 0.0, -3.5)])
			for s in range(1, 15):
				var f := pow(s / 14.0, 1.6)
				path.append(_wing_at(side * lerpf(band.x, band.y, f), f, true, 0.9))
			path.append(Vector3(side * band.y, 46.5, 134.0))
			k.wire(Kit.smooth(path, 2), 1.0, 4)

		# The servo under the wing for each aileron, its hatch, its arm and
		# the pushrod to the horn.
		var at := _wing_at(side * 430.0, 0.5, false)
		var across := (_wing_at(side * 440.0, 0.5, false) - _wing_at(side * 420.0, 0.5, false)).normalized()
		var along := (_wing_at(side * 430.0, 0.6, false) - _wing_at(side * 430.0, 0.4, false)).normalized()
		var down := across.cross(along).normalized() * side
		var hatch := Basis(down.cross(along), down, along)
		k.at = Transform3D(hatch, at)
		k.paint(PLY, 0.65)
		k.box(Vector3(30.0, 1.4, 48.0), 3.0, 0.3)
		k.paint(STEEL, 0.35, 0.9)
		for c: Vector2 in [Vector2(-11.0, -20.0), Vector2(11.0, -20.0), Vector2(-11.0, 20.0), Vector2(11.0, 20.0)]:
			k.at = Transform3D(hatch, at + hatch * Vector3(c.x, 0.7, c.y))
			k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(1.6, 0.0), Vector2(1.2, 0.8), Vector2(0.0, 0.8)]), 8)
		k.at = Transform3D(hatch, at + hatch * Vector3(0.0, 1.5, 4.0))
		k.paint(SERVO, 0.5)
		k.box(Vector3(12.0, 3.0, 12.0), 2.0, 0.4)
		var arm := at + hatch * Vector3(0.0, 9.0, 8.0)
		k.place(at + hatch * Vector3(0.0, 2.0, 4.0), down)
		k.paint(SERVO_ARM, 0.5)
		k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(3.0, 0.0), Vector2(3.0, 3.5), Vector2(0.0, 3.5)]), 10)
		k.place()
		k.sweep(PackedVector3Array([at + hatch * Vector3(0.0, 4.0, 4.0), arm]), Kit.strip(4.0, 2.0), across, false)
		var horn := _horn_hole(side)
		k.paint(STEEL, 0.35, 0.9)
		k.wire(PackedVector3Array([arm, arm + (horn - arm) * 0.12 + down * 2.0, horn - (horn - arm).normalized() * 6.0]), 0.8, 5)
		k.paint(NYLON, 0.5)
		k.wire(PackedVector3Array([horn - (horn - arm).normalized() * 9.0, horn + (horn - arm).normalized() * 1.5]), 1.6, 6)

		# The light on the tip.
		k.place(_wing_at(side * 712.0, 0.18, true, -0.6), Vector3(-side * sin(DIHEDRAL), cos(DIHEDRAL), 0.0))
		k.paint(SHIELD, 0.4, 0.5)
		k.lathe(PackedVector2Array([Vector2(0.0, -0.5), Vector2(6.3, -0.5), Vector2(6.3, 1.0), Vector2(0.0, 1.0)]), 16)
		k.paint(LIGHT_LEFT if side < 0.0 else LIGHT_RIGHT, 0.3, 0.0, Kit.GLOW)
		k.lathe(PackedVector2Array([Vector2(0.0, 1.0), Vector2(5.0, 1.0), Vector2(4.4, 3.4), Vector2(2.4, 4.8), Vector2(0.0, 5.2)]), 16, false, false)


## The frame an aileron turns in: its hinge line from end to end, along +X.
static func _aileron_frame(side: float) -> Transform3D:
	var r := 0.5 * (_surface(HINGE_F, true) - _surface(HINGE_F, false))
	var mid := 0.5 * (_surface(HINGE_F, true) + _surface(HINGE_F, false))
	var a := _wing_point(side * AILERON_IN, (HINGE_F - 0.25) * CHORD, mid * CHORD)
	var b := _wing_point(side * AILERON_OUT, (HINGE_F - 0.25) * CHORD, mid * CHORD)
	var x_axis := (b - a).normalized() * side
	var up := Vector3(-side * sin(DIHEDRAL), cos(DIHEDRAL), 0.0)
	var y_axis := (up - x_axis * up.dot(x_axis)).normalized()
	return Transform3D(Basis(x_axis, y_axis, x_axis.cross(y_axis)), 0.5 * (a + b))


## Where the pushrod meets the aileron's horn, the aileron at rest.
static func _horn_hole(side: float) -> Vector3:
	return _aileron_frame(side) * Vector3(side * (450.0 - 0.5 * (AILERON_IN + AILERON_OUT)), -22.0, 0.5)


static func _aileron(side: float) -> Dictionary:
	var frame := _aileron_frame(side)
	var m := Kit.new()
	var to_frame := frame.affine_inverse()
	var rings: Array = []
	for x: float in [AILERON_IN, 470.0, 550.0, 625.0, AILERON_OUT]:
		rings.append(_wing_ring(side * x, AILERON))
	if side < 0.0:
		rings.reverse()
	m.at = to_frame
	m.paint(RED, 0.4)
	_loft(m, rings, true, true)
	# The horn under it, its hole in line with the hinge.
	# (In the hinge's own frame: across the span is X, back is Z.)
	var x := side * (450.0 - 0.5 * (AILERON_IN + AILERON_OUT))
	m.at = Transform3D(Basis(Vector3(0.0, 0.0, 1.0), Vector3(1.0, 0.0, 0.0), Vector3(0.0, 1.0, 0.0)), Vector3(x, 0.0, 0.0))
	m.paint(NYLON, 0.5)
	var plate := PackedVector2Array([Vector2(-1.5, -4.0), Vector2(18.0, -4.0), Vector2(16.0, -7.5), Vector2(3.0, -21.0), Vector2(-1.0, -24.5), Vector2(-3.5, -21.5)])
	m.extrude(plate, -1.0, 1.0, 0.3, [Kit.circle(Vector2(0.5, -22.0), 0.9, 8)])
	m.extrude(Kit.rounded_rect(Vector2(8.0, -4.6), Vector2(22.0, 1.2), 0.5).duplicate(), -5.0, 5.0, 0.2)
	return {"kit": m, "frame": _metres(frame), "axis": Vector3(side, 0.0, 0.0)}


# The tail.

static func _tail(k: Kit) -> void:
	# The tailplane: a flat sheet with a rounded leading edge, sitting on
	# the fuselage.
	var back := ELEVATOR_HINGE - 4.0
	var r := 34.0
	var stab := PackedVector2Array([Vector2(-STAB_TIP, back), Vector2(STAB_TIP, back)])
	for s in 9:
		var a := 0.5 * PI * s / 8.0
		stab.append(Vector2(STAB_TIP - r + r * cos(a), STAB_LE + r - r * sin(a)))
	for s in 9:
		var a := 0.5 * PI + 0.5 * PI * s / 8.0
		stab.append(Vector2(-STAB_TIP + r + r * cos(a), STAB_LE + r - r * sin(a)))
	k.place()
	k.paint(WHITE, 0.4)
	k.extrude(stab, STAB_Y - 3.5, STAB_Y + 3.5, 2.6)
	# The fin, and a little fillet ahead of it on the turtledeck.
	var fin := PackedVector2Array([Vector2(690.0, 16.5), Vector2(TAIL_END, 16.5), Vector2(TAIL_END, FIN_TOP), Vector2(800.0, FIN_TOP), Vector2(770.0, 190.0)])
	fin = Kit.grown(Kit.grown(fin, -5.0), 5.0)
	k.at = Transform3D(Basis(Vector3(0.0, 0.0, 1.0), Vector3(1.0, 0.0, 0.0), Vector3(0.0, 1.0, 0.0)), Vector3.ZERO)
	k.extrude(fin, -3.0, 3.0, 2.2)
	k.extrude(PackedVector2Array([Vector2(610.0, 18.0), Vector2(700.0, 18.0), Vector2(700.0, 34.0)]), -2.0, 2.0, 1.2)
	# The light on top of the fin.
	k.place(Vector3(0.0, FIN_TOP - 1.0, 812.0))
	k.paint(LIGHT_TAIL, 0.3, 0.0, Kit.GLOW)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(3.2, 0.0), Vector2(3.2, 3.0), Vector2(2.0, 4.6), Vector2(0.0, 5.0)]), 12, false, false)
	# The pushrods from the exits to the horns: the rudder's on the left,
	# the elevator's on the right; their clevises.
	k.place()
	for side: float in [-1.0, 1.0]:
		var f := _fus(640.0)
		var from := Vector3(side * (f[0] + 2.0), -3.0, 640.0)
		var to := _rudder_hole() if side < 0.0 else _elevator_hole()
		k.paint(STEEL, 0.35, 0.9)
		k.wire(PackedVector3Array([from, to - (to - from).normalized() * 6.0]), 0.8, 5)
		k.paint(NYLON, 0.5)
		k.wire(PackedVector3Array([to - (to - from).normalized() * 9.0, to + (to - from).normalized() * 1.5]), 1.6, 6)


static func _elevator_hole() -> Vector3:
	return Vector3(32.0, -1.0, ELEVATOR_HINGE + 0.5)


static func _rudder_hole() -> Vector3:
	return Vector3(-21.0, -6.0, RUDDER_HINGE + 0.5)


## The elevator: two halves on a wire joiner, a rounded leading edge on its
## hinge line, tapering to the trailing edge, its outer corners rounded.
static func _elevator() -> Dictionary:
	var frame := Transform3D(Basis.IDENTITY, Vector3(0.0, STAB_Y, ELEVATOR_HINGE))
	var m := Kit.new()
	m.at = frame.affine_inverse()
	var chord := ELEVATOR_TE - ELEVATOR_HINGE
	var section := PackedVector2Array()
	for s in 9:
		var a := 0.5 * PI + PI * s / 8.0
		section.append(Vector2(-3.0 * cos(a), 3.0 * sin(a)))
	section.append(Vector2(-chord, -0.6))
	section.append(Vector2(-chord, 0.6))
	m.paint(RED, 0.4)
	for side: float in [-1.0, 1.0]:
		var path := PackedVector3Array()
		var scales := PackedFloat32Array()
		for s in 13:
			var a := 0.5 * PI * maxf(s - 8, 0) / 4.0
			var x := lerpf(20.0, STAB_TIP - 34.0, s / 8.0) if s < 9 else STAB_TIP - 34.0 + 32.0 * sin(a)
			path.append(Vector3(side * x, STAB_Y, ELEVATOR_HINGE))
			scales.append(maxf(cos(0.92 * a), 0.12))
		if side < 0.0:
			path.reverse()
			scales.reverse()
		m.sweep(path, section, Vector3.UP, false, true, scales)
	# The joiner across behind the fuselage.
	m.paint(STEEL, 0.35, 0.9)
	m.wire(PackedVector3Array([Vector3(-24.0, STAB_Y, ELEVATOR_HINGE + 6.0), Vector3(-15.0, STAB_Y, ELEVATOR_HINGE + 6.0),
		Vector3(15.0, STAB_Y, ELEVATOR_HINGE + 6.0), Vector3(24.0, STAB_Y, ELEVATOR_HINGE + 6.0)]), 1.2, 6)
	# The horn under the right half.
	var hole := _elevator_hole()
	m.at = frame.affine_inverse() * Transform3D(Basis(Vector3(0.0, 0.0, 1.0), Vector3(1.0, 0.0, 0.0), Vector3(0.0, 1.0, 0.0)), Vector3(hole.x, 0.0, 0.0))
	m.paint(NYLON, 0.5)
	var plate := PackedVector2Array([Vector2(ELEVATOR_HINGE + 2.0, STAB_Y - 2.0), Vector2(ELEVATOR_HINGE + 22.0, STAB_Y - 2.0),
		Vector2(ELEVATOR_HINGE + 19.0, STAB_Y - 6.0), Vector2(hole.z + 3.5, hole.y - 1.0), Vector2(hole.z - 0.5, hole.y - 3.0), Vector2(hole.z - 2.5, hole.y + 1.5)])
	m.extrude(plate, -1.0, 1.0, 0.3, [Kit.circle(Vector2(hole.z, hole.y), 0.9, 8)])
	return {"kit": m, "frame": _metres(frame), "axis": Vector3.RIGHT}


## The rudder: down past the fuselage's end to its bottom, its top rounded
## into the fin's.
static func _rudder() -> Dictionary:
	var frame := Transform3D(Basis.IDENTITY, Vector3(0.0, 90.0, RUDDER_HINGE))
	var m := Kit.new()
	m.at = frame.affine_inverse()
	var chord := RUDDER_TE - RUDDER_HINGE
	var section := PackedVector2Array()
	for s in 9:
		var a := 0.5 * PI + PI * s / 8.0
		section.append(Vector2(3.0 * cos(a), 3.0 * sin(a)))
	section.append(Vector2(chord, -0.6))
	section.append(Vector2(chord, 0.6))
	var path := PackedVector3Array()
	var scales := PackedFloat32Array()
	for y: float in [-20.5, -17.5, 20.0, 60.0, 100.0, 140.0, 170.0]:
		path.append(Vector3(0.0, y, RUDDER_HINGE))
		scales.append(0.9 if y < -20.0 else 1.0)
	for s in range(1, 7):
		var a := 0.5 * PI * s / 6.0
		path.append(Vector3(0.0, 170.0 + (FIN_TOP - 170.0) * sin(a), RUDDER_HINGE))
		scales.append(maxf(cos(a * 0.96), 0.1))
	m.paint(RED, 0.4)
	m.sweep(path, section, Vector3.RIGHT, false, true, scales)
	# The horn on its left side, its hole in line with the hinge.
	var hole := _rudder_hole()
	m.at = frame.affine_inverse() * Transform3D(Basis.IDENTITY, Vector3(0.0, hole.y - 1.0, 0.0))
	m.paint(NYLON, 0.5)
	var plate := PackedVector2Array([Vector2(-1.0, RUDDER_HINGE + 2.0), Vector2(-1.0, RUDDER_HINGE + 22.0), Vector2(-5.0, RUDDER_HINGE + 19.0),
		Vector2(hole.x - 1.0, hole.z + 3.5), Vector2(hole.x - 3.0, hole.z - 0.5), Vector2(hole.x + 1.5, hole.z - 2.5)])
	m.extrude(plate, 0.0, 2.0, 0.3, [Kit.circle(Vector2(hole.x, hole.z), 0.9, 8)])
	return {"kit": m, "frame": _metres(frame), "axis": Vector3.UP}


# What it stands on.

## A wheel round its axle along X: a tyre with a tread, a dished hub.
static func _wheel(k: Kit, at: Transform3D, wide: float) -> void:
	var h := 0.5 * wide
	k.at = at * Transform3D(Basis(Quaternion(Vector3.UP, Vector3.RIGHT)), Vector3.ZERO)
	k.paint(TYRE, 0.85)
	var tyre := PackedVector2Array([Vector2(18.0, -h + 1.5), Vector2(23.0, -h), Vector2(27.0, -h + 0.6), Vector2(29.0, -h + 2.2), Vector2(29.8, -h + 4.5)])
	for s in 5:
		var y := lerpf(-h + 5.5, h - 5.5, s / 4.0)
		tyre.append(Vector2(30.0 if s % 2 == 0 else 29.3, y))
	tyre.append_array(PackedVector2Array([Vector2(29.8, h - 4.5), Vector2(29.0, h - 2.2), Vector2(27.0, h - 0.6), Vector2(23.0, h), Vector2(18.0, h - 1.5)]))
	k.lathe(tyre, 36, true, false)
	k.paint(HUB, 0.45)
	k.lathe(PackedVector2Array([Vector2(2.4, -h - 1.0), Vector2(6.0, -h - 1.0), Vector2(7.5, -h + 3.5), Vector2(17.0, -h + 2.0), Vector2(18.6, -h + 1.0),
		Vector2(18.6, h - 1.0), Vector2(17.0, h - 2.0), Vector2(7.5, h - 3.5), Vector2(6.0, h + 1.0), Vector2(2.4, h + 1.0)]), 24)
	for s in 6:
		var a := TAU * s / 6.0
		for face: float in [-1.0, 1.0]:
			k.at = at * Transform3D(Basis(Vector3.RIGHT, a), Vector3(face * (h - 2.6), 0.0, 0.0)) * Transform3D(Basis.IDENTITY, Vector3(0.0, 12.0, 0.0))
			k.box(Vector3(1.6, 8.0, 2.4), 0.5)


## A wheel collar on the axle at `x`.
static func _collar(k: Kit, at: Transform3D, x: float) -> void:
	k.at = at * Transform3D(Basis(Quaternion(Vector3.UP, Vector3.RIGHT)), Vector3(x, 0.0, 0.0))
	k.paint(STEEL, 0.3, 0.9)
	k.lathe(PackedVector2Array([Vector2(2.0, -2.0), Vector2(4.5, -2.0), Vector2(4.5, 2.0), Vector2(2.0, 2.0)]), 14)
	k.at = at * Transform3D(Basis.IDENTITY, Vector3(x, 4.2, 0.0))
	k.paint(Color(0.15, 0.15, 0.16), 0.4, 0.8)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(1.2, 0.0), Vector2(1.2, 0.9), Vector2(0.0, 0.9)]), 6)


static func _gear(k: Kit) -> void:
	# The main gear: one bent aluminium strap across the fuselage's bottom
	# and down to the axles, bolted on.
	var belly := _fus(MAIN_WHEEL.z)[1]
	var y := belly - 1.5
	var leg := PackedVector3Array()
	for side: float in [-1.0, 1.0]:
		var path := PackedVector3Array([
			Vector3(-side * 146.0, MAIN_WHEEL.y - 6.0, MAIN_WHEEL.z), Vector3(-side * 120.0, MAIN_WHEEL.y + 21.0, MAIN_WHEEL.z),
			Vector3(-side * 56.0, y - 5.0, MAIN_WHEEL.z), Vector3(-side * 42.0, y, MAIN_WHEEL.z)])
		if side < 0.0:
			leg = path
		else:
			path.reverse()
			leg.append_array(PackedVector3Array([Vector3(20.0, y, MAIN_WHEEL.z), Vector3(-20.0, y, MAIN_WHEEL.z)]))
			leg.append_array(path)
	k.place()
	k.paint(ALUMINIUM, 0.5, 0.75)
	k.sweep(Kit.smooth(leg, 4), Kit.strip(3.0, 25.0), Vector3.BACK)
	k.paint(NYLON, 0.5)
	for x: float in [-24.0, 24.0]:
		k.place(Vector3(x, y - 1.5, MAIN_WHEEL.z), Vector3.DOWN)
		k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(4.5, 0.0), Vector2(4.5, 2.5), Vector2(0.0, 2.5)]), 6)
	for side: float in [-1.0, 1.0]:
		var at := Transform3D(Basis.IDENTITY, Vector3(side * MAIN_WHEEL.x, MAIN_WHEEL.y, MAIN_WHEEL.z))
		_wheel(k, at, 22.0)
		# The axle bolt from inside the leg, collars either side, the nut.
		k.at = at * Transform3D(Basis(Quaternion(Vector3.UP, Vector3.RIGHT * side)), Vector3.ZERO)
		k.paint(STEEL, 0.3, 0.9)
		k.lathe(PackedVector2Array([Vector2(0.0, -19.0), Vector2(4.4, -19.0), Vector2(4.4, -15.5), Vector2(2.0, -15.5), Vector2(2.0, 19.0), Vector2(0.0, 19.0)]), 12)
		k.lathe(PackedVector2Array([Vector2(1.5, 16.2), Vector2(3.9, 16.2), Vector2(3.9, 19.0), Vector2(1.5, 19.0)]), 6)
		_collar(k, at, side * 14.0)
	# The nose: nothing still under the cowl but the bearing (see `_cowl`).


## The nose wheel on its leg, turning about the leg: the leg from its
## steering arm in the cowl down through the bearing, a coil, the axle.
static func _nose_wheel() -> Dictionary:
	var frame := Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, NOSE_WHEEL.z))
	var m := Kit.new()
	var axle_y := NOSE_WHEEL.y
	var path := PackedVector3Array([Vector3(0.0, -2.0, 0.0), Vector3(0.0, -86.0, 0.0)])
	var coil_y := -95.0
	for s in range(1, 41):
		var a := TAU * 2.5 * s / 40.0
		path.append(Vector3(13.5 * s / 40.0, coil_y + 9.0 * cos(a), -9.0 * sin(a)))
	path.append(Vector3(13.5, -112.0, 0.0))
	path.append(Vector3(13.5, axle_y + 8.0, 0.0))
	path.append(Vector3(12.5, axle_y + 1.0, 0.0))
	path.append(Vector3(7.5, axle_y, 0.0))
	path.append(Vector3(-13.5, axle_y, 0.0))
	m.at = Transform3D.IDENTITY
	m.paint(STEEL, 0.3, 0.9)
	m.wire(path, 2.0, 8)
	# The collar and the steering arm at its top, in the cowl.
	m.place(Vector3(0.0, -6.0, 0.0))
	m.lathe(PackedVector2Array([Vector2(2.0, -2.5), Vector2(5.0, -2.5), Vector2(5.0, 2.5), Vector2(2.0, 2.5)]), 14)
	m.place(Vector3(0.0, -1.0, 0.0))
	m.paint(NYLON, 0.5)
	m.extrude(Kit.joined([Kit.circle(Vector2.ZERO, 5.0, 16), Kit.slot(Vector2.ZERO, Vector2(-20.0, 0.0), 3.5)]), -1.5, 1.5, 0.3, [Kit.circle(Vector2(-17.0, 0.0), 0.9, 8)])
	var at := Transform3D(Basis.IDENTITY, Vector3(0.0, axle_y, 0.0))
	_wheel(m, at, 20.0)
	_collar(m, at, -13.0)
	m.at = at * Transform3D(Basis(Quaternion(Vector3.UP, Vector3.LEFT)), Vector3(-15.0, 0.0, 0.0))
	m.paint(STEEL, 0.3, 0.9)
	m.lathe(PackedVector2Array([Vector2(0.0, -1.0), Vector2(2.6, -1.0), Vector2(2.6, 0.8), Vector2(1.6, 1.4), Vector2(0.0, 1.4)]), 10)
	return {"kit": m, "frame": _metres(frame), "axis": Vector3.UP}


# The FPV camera.

static func _camera(k: Kit) -> void:
	# A pad on the wing's middle, two carbon side plates, the camera at the
	# top in a TPU cage, the transmitter between the plates and its
	# antenna behind.
	var pad_top := _wing_at(0.001, 0.32, true).y + 2.0
	k.place(Vector3(0.0, pad_top - 5.0, -16.0))
	k.paint(TPU, 0.75)
	k.box(Vector3(40.0, 10.0, 58.0), 4.0, 1.2)
	var plate := Kit.grown(Kit.grown(PackedVector2Array([Vector2(-40.0, pad_top - 1.0), Vector2(4.0, pad_top - 1.0), Vector2(8.0, LENS_AT.y + 12.0),
		Vector2(-14.0, LENS_AT.y + 12.0), Vector2(-24.0, LENS_AT.y - 20.0)]), -3.0), 3.0)
	var lightening: Array = [Kit.slot(Vector2(-16.0, pad_top + 34.0), Vector2(-6.0, LENS_AT.y - 28.0), 4.0)]
	k.paint(CARBON, 0.4, 0.0, Kit.WEAVE)
	for side: float in [-1.0, 1.0]:
		k.at = Transform3D(Basis(Vector3(0.0, 0.0, 1.0), Vector3(1.0, 0.0, 0.0), Vector3(0.0, 1.0, 0.0)), Vector3(side * 12.5, 0.0, 0.0))
		k.extrude(plate, -1.0, 1.0, 0.3, lightening)
	k.paint(Color(0.10, 0.10, 0.11), 0.4, 0.7)
	for at: Vector2 in [Vector2(-34.0, pad_top + 3.0), Vector2(0.0, pad_top + 3.0), Vector2(LENS_AT.z + 17.5, LENS_AT.y)]:
		k.place(Vector3(0.0, at.y, at.x), Vector3.RIGHT)
		k.lathe(PackedVector2Array([Vector2(0.0, -14.4), Vector2(2.1, -14.4), Vector2(2.1, 14.4), Vector2(0.0, 14.4)]), 8)
	# The camera.
	var body := Vector3(LENS_AT.x, LENS_AT.y, LENS_AT.z + 8.0 + 9.5)
	k.place(body)
	k.paint(TPU, 0.75)
	k.box(Vector3(23.0, 21.0, 16.0), 3.0, 0.8)
	k.paint(CAMERA, 0.4, 0.3)
	k.place(body + Vector3(0.0, 0.0, 0.5))
	k.box(Vector3(19.0, 19.0, 19.0), 2.0, 0.5)
	var forward := Vector3(0.0, 0.0, -1.0)
	k.place(body + Vector3(0.0, 0.0, -9.0), forward)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(7.0, 0.0), Vector2(7.0, 4.0), Vector2(6.0, 5.0), Vector2(6.0, 8.0), Vector2(0.0, 8.0)]), 24)
	k.paint(LENS, 0.05, 0.7)
	k.lathe(PackedVector2Array([Vector2(0.0, 7.6), Vector2(4.8, 7.6), Vector2(4.2, 8.2), Vector2(2.4, 8.6), Vector2(0.0, 8.75)]), 20, true, false)
	# The transmitter, its shield, its light, the antenna on its lead.
	var vtx := Vector3(0.0, pad_top + 24.0, -18.0)
	k.place(vtx)
	k.paint(BOARD, 0.5)
	k.box(Vector3(22.0, 1.4, 30.0), 1.5)
	k.place(vtx + Vector3(0.0, 2.2, -1.0))
	k.paint(SHIELD, 0.35, 0.9)
	k.box(Vector3(16.0, 3.0, 20.0), 0.6, 0.3)
	k.place(vtx + Vector3(7.5, 1.1, 12.0))
	k.paint(LIGHT_VTX, 0.3, 0.0, Kit.GLOW)
	k.box(Vector3(2.0, 0.9, 1.4), 0.3)
	k.paint(Color(0.85, 0.70, 0.20), 0.3, 0.9)
	k.place(vtx + Vector3(0.0, 0.0, 15.0), Vector3.BACK)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(3.2, 0.0), Vector2(3.2, 9.0), Vector2(0.0, 9.0)]), 6)
	k.place()
	k.paint(ANTENNA, 0.55)
	var foot := vtx + Vector3(0.0, 0.0, 24.0)
	var tip := Vector3(0.0, LENS_AT.y + 18.0, foot.z + 6.0)
	k.wire(Kit.smooth(PackedVector3Array([foot, foot + Vector3(0.0, 4.0, 6.0), Vector3(0.0, foot.y + 22.0, foot.z + 7.0), tip]), 4), 1.4, 8)
	k.place(tip)
	k.paint(ANTENNA, 0.5)
	k.lathe(PackedVector2Array([Vector2(0.0, -1.0), Vector2(8.0, 2.0), Vector2(10.5, 5.0), Vector2(9.0, 8.5), Vector2(4.0, 10.5), Vector2(0.0, 11.0)]), 20, false, false)


# Helpers.

## Rings of points joined into a skin, each end closed if asked.
static func _loft(k: Kit, rings: Array, cap_first: bool, cap_last: bool, flip := false) -> void:
	var all: Array = rings.duplicate()
	if cap_first:
		all.push_front(all[0])
		all.push_front(_shrunk(all[0]))
	if cap_last:
		all.append(all[-1])
		all.append(_shrunk(all[-1]))
	var points := PackedVector3Array()
	for ring: PackedVector3Array in all:
		points.append_array(ring)
	k.grid(points, (rings[0] as PackedVector3Array).size(), true, flip)


static func _shrunk(ring: PackedVector3Array) -> PackedVector3Array:
	var middle := Vector3.ZERO
	for p in ring:
		middle += p
	middle /= ring.size()
	var small := PackedVector3Array()
	for p in ring:
		small.append(middle + (p - middle) * 1.0e-4)
	return small


static func _ring3(section: PackedVector2Array, z: float) -> PackedVector3Array:
	var ring := PackedVector3Array()
	for p in section:
		ring.append(Vector3(p.x, p.y, z))
	return ring


## A value off a table of (x, y) pairs, straight between them.
static func _lin(pairs: Array, x: float) -> float:
	if x <= pairs[0][0]:
		return pairs[0][1]
	for i in pairs.size() - 1:
		if x <= pairs[i + 1][0]:
			return lerpf(pairs[i][1], pairs[i + 1][1], (x - pairs[i][0]) / (pairs[i + 1][0] - pairs[i][0]))
	return pairs[-1][1]


static func _metres(frame: Transform3D) -> Transform3D:
	return Transform3D(frame.basis, frame.origin * 0.001)
