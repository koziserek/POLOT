extends RefCounted
## The towplane as it is drawn: a 2 m electric club tug of the high-wing
## "bush plane" kind (PZL Wilga, Bidule, Pilatus Porter models of 1.8 to
## 2.2 m): a deep box fuselage with a big cabin, a round cowl open at the
## front round an aluminium spinner, the red can of a 340 KV outrunner seen
## in it, a 15x10 propeller; a thick flat-bottomed wing on V struts, set
## high on the cabin with its dihedral and its washout, big ailerons; a
## tailplane on top of the tail cone, a swept fin with a dorsal fillet;
## three big balloon wheels, the mains on a carbon bow, the nose wheel on a
## sprung wire leg; the tow release on a pylon behind the wing with its
## servo; yellow with navy trim, as PLANE_PAINT has the tug. Made here from
## measures (millimetres) with craft_kit.gd; drone_model.gd puts it
## together.
##
## Agrees with the sim (crates/core/src/airframe.rs, `tug()`), all read from
## `Drone.get_plane_shape()` at run time: the wing's root quarter-chord
## point (0, 110, -60), 330 chord, 2.0 m span, 3 degrees dihedral, inner
## halves set at 0.085 rad and outer at 0.05 (the twist runs between them
## 440 to 520 mm out); the ailerons on the outer panels, hinged 72 % back
## (the generic drawing's FLAP_CHORD), 527 to 953 mm out; the tailplane's
## two panels (quarter chord at y 30, z 1020, 162 chord, 740 across, set at
## 0.01 rad) with the elevator halves hinged 72 % back; the fin (quarter
## chord at y 170, z 1060, 211 chord, 36 to 302 mm up, its leading edge
## swept, the same area) with the rudder hinged at z 1159; the three wheels
## where the sim's contact points are, 90 mm tyres (the collision radius)
## standing level on the ground 285 mm under the centre of mass; the nose
## (spinner tip at -501 mm), the wing tips (1004 mm out), the fin's top and
## the tail skid at their contact points; the propeller's hub where the
## sim's motor is (-450 mm on the axis) and its radius; the tow line's ring
## on the release's pin at the sim's hook (0, 130, 220).
##
## From memory of the class, not measured: the fuselage's lines (63 mm
## half-width, cabin 200 mm deep, cowl 112 mm across at the front), the
## Clark Y section thickened to 13.5 %, the struts, the gear's shapes, the
## 15x10 blade (an APC-E like planform), the motor (a 50 mm can on a cross
## mount on four standoffs), the servos, the release.
##
## Parts and real sizes: spinner 64 mm (2.5"), propeller 15x10 (381 mm),
## motor can 50 x 48 mm, cowl 112 x 114 mm at the front, fuselage 1.65 m
## spinner to rudder, cabin windows and windscreen, wing 2.0 m x 330 mm
## (44 mm thick), V struts 24 x 7 mm streamline with jury struts, tailplane
## 740 x 162 mm, fin and rudder 270 mm high, mains 90 x 30 mm on a carbon
## bow (36 x 7 mm) 520 mm track, nose wheel 90 x 28 mm on a 5 mm wire leg
## with a coil, tail bumper, release pylon with a 5 mm pin and a mini servo,
## aileron servos under hatches with horns and pushrods, elevator and rudder
## horns and pushrods, FPV camera in a pod on the wing's centre section, a
## stubby video antenna, nav lights (red left, green right), a landing
## light in the left wing, a white strobe on the fin, a red beacon on the
## deck, the tug pilot's mirror under the left wing's root.
##
## Triangles (counted on build: `triangles` in the Dictionary, printed by
## tools/preview_craft_tug.gd): body 38,200 (25,900 vertices), the
## turning hub (spinner, can, collet) 2,200, the propeller 440, ailerons 714
## each, elevator halves 400 each, rudder 820: 44,000 in all. Draw calls:
## body, hub, propeller, its blur disc, five surfaces: nine.
##
## What moves: the propeller with the spinner and the motor's can (turned by
## `update` as every rotor is); the two ailerons, the two elevator halves
## and the rudder, each on its own hinge node, by the sim's own mixes and
## throws (`set_surfaces`, as `setup_plane_from` sets its `_flaps`).
##
## Colours: yellow (0.95, 0.72, 0.08) body and wing, navy (0.08, 0.12, 0.40)
## nose band, anti-glare panel, cheat line, wing tips and rudder; aluminium
## spinner, black propeller, red motor can.
##
## The integrator adds to drone_model.gd:
##
##   const Tug := preload("res://craft_tug.gd")
##
##   ## The towplane, drawn as it is (craft_tug.gd).
##   func setup_tug(shape: Dictionary, layout: PackedVector4Array, prop_radius: float) -> void:
##   	var made: Dictionary = Tug.build(shape, layout, prop_radius)
##   	_assemble(made, layout, prop_radius)
##   	size = 0.5 * float(shape["span"]) / RACER_REACH
##   	# Its propeller pulls along the nose.
##   	for prop in _props:
##   		(prop.get_parent() as Node3D).rotation_degrees.x = -90.0
##   	var panels: Array = shape["panels"]
##   	for surface: Dictionary in made["surfaces"]:
##   		var piece := Node3D.new()
##   		piece.transform = surface["frame"]
##   		add_child(piece)
##   		var panel: Dictionary = panels[int(surface["panel"])]
##   		var hinge := Node3D.new()
##   		hinge.set_meta("axis", surface["axis"])
##   		hinge.set_meta("mix", panel["mix"])
##   		hinge.set_meta("throw", panel["throw"])
##   		hinge.set_meta("sense", -1.0 if surface["upright"] else 1.0)
##   		piece.add_child(hinge)
##   		_into = hinge
##   		_add(surface["mesh"], Vector3.ZERO, Kit.paint_material())
##   		_flaps.append(hinge)
##   	_into = self
##
## and in main.gd's `build_model`, before the `elif craft.is_plane()`:
##
##   	elif craft.get_airframe() == "tug":
##   		built.setup_tug(craft.get_plane_shape(), craft.get_rotor_layout(), craft.get_prop_radius())

const Kit := preload("res://craft_kit.gd")

# Colours (sRGB): change them here. Yellow and navy are PLANE_PAINT's tug.
const YELLOW := Color(0.95, 0.72, 0.08)
const NAVY := Color(0.08, 0.12, 0.40)
const GLASS := Color(0.05, 0.07, 0.10)
const FRAME := Color(0.06, 0.06, 0.065)
const TYRE := Color(0.045, 0.045, 0.05)
const HUB := Color(0.90, 0.90, 0.87)
const CARBON := Color(0.035, 0.036, 0.04)
const ALU := Color(0.78, 0.79, 0.81)
const STEEL := Color(0.55, 0.56, 0.58)
const WOOD := Color(0.55, 0.42, 0.26)
const LINER := Color(0.05, 0.05, 0.055)
const MOTOR_CAN := Color(0.72, 0.09, 0.07)
const MOTOR_BASE := Color(0.10, 0.10, 0.11)
const WINDING := Color(0.72, 0.38, 0.16)
const SERVO := Color(0.07, 0.07, 0.08)
const NYLON := Color(0.93, 0.92, 0.87)
const HATCH := Color(0.12, 0.12, 0.13)
const CAMERA := Color(0.03, 0.03, 0.035)
const LENS_GLASS := Color(0.03, 0.04, 0.08)
const ANTENNA := Color(0.04, 0.04, 0.045)
const NAV_LEFT := Color(1.0, 0.06, 0.03)
const NAV_RIGHT := Color(0.05, 1.0, 0.15)
const STROBE := Color(1.0, 1.0, 0.95)
const PROP := Color(0.07, 0.07, 0.08)

# Measures, mm.
## The share of each surface's chord that moves (drone_model.gd's
## FLAP_CHORD), and the gap at its hinge.
const HINGE := 0.72
const GAP := 1.6
## The wing's section: Clark Y, thickened by this.
const THICKEN := 1.15
## Where the ailerons end, out from the middle.
const AILERON_IN := 527.0
const AILERON_OUT := 953.0
## Between the halves' settings, out from the middle.
const TWIST_FROM := 440.0
const TWIST_TO := 520.0
## The wing's tip, past the sim's half span.
const TIP_PAST := 4.5
## The tailplane's and fin's sections (thickness to chord).
const STAB_THICK := 0.085
const FIN_THICK := 0.075
## The fin's leading edge at its root and its top, and how high it goes.
const FIN_LE := Vector2(955.0, 1045.0)
const FIN_TOP := 302.0
## Where the fuselage's top is at the tail, on which the tailplane sits,
## and how low the rudder reaches behind it.
const TAIL_TOP := 23.5
const RUDDER_FOOT := -6.0
## Clark Y: x/c, upper, lower (from the flat bottom), in chords.
const CLARK := [
	[0.0, 0.035, 0.035], [0.0125, 0.0545, 0.0165], [0.025, 0.065, 0.011], [0.05, 0.079, 0.006],
	[0.075, 0.0885, 0.0035], [0.1, 0.096, 0.002], [0.15, 0.1068, 0.0005], [0.2, 0.114, 0.0],
	[0.3, 0.117, 0.0], [0.4, 0.1135, 0.0], [0.5, 0.104, 0.0], [0.6, 0.092, 0.0], [0.7, 0.076, 0.0],
	[0.8, 0.057, 0.0], [0.9, 0.035, 0.0], [0.95, 0.0225, 0.0], [1.0, 0.0025, 0.0],
]

## The fuselage's lines: half-width, bottom and the superellipse's power
## along it (its top is worked out from the wing, in `build`).
const HALF_WIDTH := [[-440.0, 56.0], [-420.0, 59.0], [-380.0, 61.0], [-336.0, 62.0], [0.0, 63.0], [200.0, 61.0], [350.0, 54.0],
	[550.0, 42.0], [750.0, 31.0], [950.0, 21.0], [1060.0, 15.0], [1120.0, 10.0], [1153.0, 5.0]]
const BOTTOM := [[-440.0, -60.0], [-420.0, -68.0], [-380.0, -79.0], [-336.0, -87.0], [-280.0, -94.0], [-150.0, -97.0], [100.0, -98.0],
	[280.0, -96.0], [450.0, -86.0], [650.0, -70.0], [850.0, -56.0], [1000.0, -46.0], [1100.0, -34.0], [1153.0, -14.0]]
const POWER := [[-440.0, 2.6], [-380.0, 3.0], [-336.0, 3.6], [-250.0, 4.6], [200.0, 4.6], [500.0, 3.8], [1153.0, 3.0]]
const FRONT := -440.0
const END := 1153.0
const COLS := 96

static var _top: Array = []
## The Clark Y section where it has been read so far, its upper side and
## its lower: chord share to height.
static var _clark_upper := {}
static var _clark_lower := {}


## The meshes of it: `shape` is `Drone.get_plane_shape()`, `layout`
## `Drone.get_rotor_layout()` and `prop_radius` in metres, as the sim
## gives them.
static func build(shape: Dictionary, layout: PackedVector4Array, prop_radius: float) -> Dictionary:
	var g := _measures(shape, layout, prop_radius)
	var k := Kit.new()
	_fuselage(k, g)
	_nose(k, g)
	_wing(k, g)
	_struts(k, g)
	_tail(k, g)
	# (The nose wheel and its leg turn with the rudder: a part of their own.)
	var steered := Kit.new()
	var leg_at := _gear(k, steered, g, shape)
	_release(k, g)
	var camera := _details(k, g)

	var surfaces: Array = []
	var triangles := {"body": k.triangles(), "nose_wheel": steered.triangles()}
	for side: float in [-1.0, 1.0]:
		surfaces.append(_aileron(g, side))
		surfaces.append(_elevator(g, side))
	surfaces.append(_rudder(g))
	for surface: Dictionary in surfaces:
		triangles[surface["name"]] = surface["triangles"]
		# (The hinge's frame in metres, as the meshes come out.)
		var frame: Transform3D = surface["frame"]
		surface["frame"] = Transform3D(frame.basis, frame.origin * 0.001)
	var hub := _hub(g)
	triangles["hub"] = hub.triangles()
	var props: Array[ArrayMesh] = []
	for lead: float in [1.0, -1.0]:
		var prop := _prop(g, lead)
		props.append(prop.mesh())
		triangles["prop"] = prop.triangles()
	return {
		"body": k.mesh(true),
		"bell": hub.mesh(),
		# Clockwise about the axis it pulls along first, as the layout's +1.
		"props": props,
		"front": PROP,
		"rear": PROP,
		"camera_at": camera * 0.001,
		"camera_tilt": 0.0,
		"surfaces": surfaces,
		# The nose wheel on its leg, turning about the leg where it comes
		# out of the steering block (drone_model.gd turns it by the sim's
		# `nose_wheel_steering`).
		"nose_wheel": {"mesh": steered.mesh(), "hinge": leg_at * 0.001, "axis": Vector3.UP},
		"triangles": triangles,
	}


## What the sim says, in millimetres.
static func _measures(shape: Dictionary, layout: PackedVector4Array, prop_radius: float) -> Dictionary:
	var g := {}
	var panels: Array = shape["panels"]
	g["prop"] = prop_radius * 1000.0
	g["motor"] = Vector3(layout[0].x, layout[0].y, layout[0].z) * 1000.0
	g["radius"] = float(shape["radius"]) * 1000.0
	g["hook"] = (shape["tow_hook"] as Vector3) * 1000.0 if shape.has("tow_hook") else Vector3(0.0, 130.0, 220.0)
	var contacts: PackedVector3Array = shape["contacts"]
	var wheels: Array[Vector3] = []
	for i in int(shape["wheels"]):
		wheels.append(contacts[i] * 1000.0)
	g["wheels"] = wheels
	g["ground"] = (contacts[0].y - float(shape["radius"])) * 1000.0
	for point in contacts:
		g["ground"] = minf(g["ground"], (point.y - float(shape["radius"])) * 1000.0)
	for i in panels.size():
		var panel: Dictionary = panels[i]
		var at: Vector3 = panel["at"] * 1000.0
		var normal: Vector3 = panel["normal"]
		var moves := not (panel["mix"] as PackedVector2Array).is_empty()
		if absf(normal.x) > 0.7:
			if moves:
				g["fin"] = at
				g["fin_chord"] = float(panel["chord"]) * 1000.0
				g["fin_span"] = float(panel["span"]) * 1000.0
				g["rudder_panel"] = i
		elif at.z > 400.0:
			g["stab"] = at
			g["stab_chord"] = float(panel["chord"]) * 1000.0
			g["stab_half"] = absf(at.x) + 0.5 * float(panel["span"]) * 1000.0
			g["stab_set"] = float(panel["incidence"])
			g["elevator_panel_%d" % signi(int(signf(at.x)))] = i
		elif moves:
			g["outer_set"] = float(panel["incidence"])
			g["half_span"] = absf(at.x) + 0.5 * float(panel["span"]) * 1000.0
			g["aileron_panel_%d" % signi(int(signf(at.x)))] = i
		else:
			g["inner_set"] = float(panel["incidence"])
			g["chord"] = float(panel["chord"]) * 1000.0
			g["dihedral"] = asin(absf(normal.x))
			g["joint"] = absf(at.x) + 0.5 * float(panel["span"]) * 1000.0
			g["root"] = Vector3(0.0, at.y - absf(at.x) * tan(asin(absf(normal.x))), at.z)
	# The fuselage's top: the cowl, the windscreen up to the wing's front,
	# under the wing along its flat bottom, up out of it as a deck behind,
	# down to the tail.
	var top: Array = [[-440.0, 54.0], [-420.0, 59.0], [-380.0, 63.0], [-336.0, 66.0], [-300.0, 70.0], [-250.0, 80.0], [-200.0, 93.0]]
	for s: float in [0.04, 0.12, 0.22, 0.32, 0.42]:
		var p := _wing_point(g, 1.0, 0.0, s, false)
		top.append([p.z, p.y + 2.0])
	top.append_array([[200.0, 104.0], [270.0, 104.5], [400.0, 93.0], [550.0, 76.0], [700.0, 58.0], [850.0, 40.0], [950.0, 28.0],
		[1000.0, TAIL_TOP], [END, TAIL_TOP - 1.0]])
	_top = top
	return g


# The wing.

## How the wing is set `x` mm out from the middle (rad).
static func _set_at(g: Dictionary, x: float) -> float:
	return lerpf(g["inner_set"], g["outer_set"], smoothstep(TWIST_FROM, TWIST_TO, x))


## The wing's frame `x` mm out on `side`: along the span, up, back along the
## chord; at the root's quarter-chord point.
static func _wing_frame(g: Dictionary, side: float, x: float) -> Transform3D:
	var turn := Basis(Vector3.BACK, side * float(g["dihedral"])) * Basis(Vector3.RIGHT, _set_at(g, x))
	return Transform3D(turn, g["root"])


## Thickness of a section at `s` along the chord: Clark Y (`tau` < 0) about
## the line through its quarter-chord middle, or symmetrical, in chords.
static func _thick(s: float, upper: bool, tau := -1.0) -> float:
	if tau > 0.0:
		var x := clampf(s, 0.0, 1.0)
		var half := 5.0 * tau * (0.2969 * sqrt(x) - 0.126 * x - 0.3516 * x * x + 0.2843 * x * x * x - 0.1036 * x * x * x * x)
		return half if upper else -half
	var middle := 0.5 * (_clark(0.25, true) + _clark(0.25, false))
	return (_clark(s, upper) - middle) * THICKEN


static func _clark(s: float, upper: bool) -> float:
	# Every ring of the wing asks for the same points of the section: each
	# is read off the table once. (Reading it anew for every point of
	# every ring was most of what building the towplane cost.)
	var known_side: Dictionary = _clark_upper if upper else _clark_lower
	var known: Variant = known_side.get(s)
	if known != null:
		return known
	var pairs: Array = []
	for row: Array in CLARK:
		pairs.append([row[0], row[1] if upper else row[2]])
	var read := Kit.table(pairs, clampf(s, 0.0, 1.0))
	known_side[s] = read
	return read


## A point of the wing's skin `x` mm out, `s` along the chord.
static func _wing_point(g: Dictionary, side: float, x: float, s: float, upper: bool) -> Vector3:
	var chord: float = g["chord"]
	var local := Vector3(side * x / cos(g["dihedral"]), _thick(s, upper) * chord, (s - 0.25) * chord)
	return _wing_frame(g, side, x) * local


## A section all round, from the trailing edge over the top and back under,
## (s, upper) per point: `cut` stops it there with a wall.
static func _section(count: int, cut := 1.0) -> Array:
	var points: Array = []
	if cut < 1.0:
		points.append([cut, true])
		for k in range(count, -1, -1):
			points.append([cut * (1.0 - cos(0.5 * PI * k / count)), true])
		for k in range(1, count + 1):
			points.append([cut * (1.0 - cos(0.5 * PI * k / count)), false])
		points.append([cut, false])
		return points
	for k in range(count, -1, -1):
		points.append([0.5 * (1.0 - cos(PI * k / count)), true])
	for k in range(1, count + 1):
		points.append([0.5 * (1.0 - cos(PI * k / count)), false])
	return points


## The ring of the wing's skin `x` mm out: `thin` and `short` close it up
## towards the tip (thickness and chord, about the section's middle).
static func _wing_ring(g: Dictionary, side: float, x: float, section: Array, thin := 1.0, short := 1.0) -> PackedVector3Array:
	var chord: float = g["chord"]
	var frame := _wing_frame(g, side, x)
	var ring := PackedVector3Array()
	for p: Array in section:
		var s: float = p[0]
		var mean := 0.5 * (_thick(s, true) + _thick(s, false))
		var t := mean + (_thick(s, p[1]) - mean) * thin
		var c := 0.42 + (s - 0.42) * short
		ring.append(frame * Vector3(side * x / cos(g["dihedral"]), t * chord, (c - 0.25) * chord))
	return ring


static func _wing(k: Kit, g: Dictionary) -> void:
	var full := _section(20)
	var cut := _section(18, HINGE - GAP / float(g["chord"]))
	var tip: float = g["half_span"] + TIP_PAST
	for side: float in [-1.0, 1.0]:
		k.place()
		k.paint(YELLOW, 0.45)
		var rings: Array = []
		var x := 0.0
		while x < AILERON_IN - GAP - 1.0:
			rings.append(_wing_ring(g, side, x, full))
			x += 40.0 if x < TWIST_FROM - 40.0 else 20.0
		rings.append(_wing_ring(g, side, AILERON_IN - GAP, full))
		_loft(k, rings, false, true)
		# The aileron's bay.
		rings = []
		for step in 12:
			rings.append(_wing_ring(g, side, lerpf(AILERON_IN - GAP, AILERON_OUT + GAP, step / 11.0), cut))
		_loft(k, rings, false, false)
		# The tip, in the trim.
		k.paint(NAVY, 0.45)
		rings = []
		var from := AILERON_OUT + GAP
		for step: Array in [[0.0, 1.0, 1.0], [0.3, 1.0, 1.0], [0.55, 0.97, 1.0], [0.72, 0.9, 0.99], [0.84, 0.78, 0.97], [0.92, 0.6, 0.93],
				[0.97, 0.38, 0.86], [1.0, 0.12, 0.76]]:
			rings.append(_wing_ring(g, side, lerpf(from, tip, step[0]), full, step[1], step[2]))
		_loft(k, rings, true, true)
		# The aileron's servo under its hatch, the arm out through it and
		# the pushrod back to the horn.
		var hatch_x := AILERON_IN + 45.0
		var frame := _wing_frame(g, side, hatch_x)
		var u := side * hatch_x / cos(g["dihedral"])
		var low := _thick(0.5, false) * float(g["chord"])
		var chord: float = g["chord"]
		k.at = frame * Transform3D(Basis(Vector3.RIGHT, PI), Vector3(u, low, (0.49 - 0.25) * chord))
		k.paint(HATCH, 0.35)
		k.box(Vector3(34.0, 1.2, 52.0), 3.0, 0.3)
		k.paint(NYLON, 0.5)
		k.at = frame * Transform3D(Basis.IDENTITY, Vector3(u + 6.0 * side, low - 6.0, (0.60 - 0.25) * chord))
		k.box(Vector3(3.0, 12.0, 5.0), 1.0)
		var horn := _aileron_horn_hole(g, side)
		k.place()
		k.paint(STEEL, 0.35, 0.9)
		k.wire(PackedVector3Array([frame * Vector3(u + 6.0 * side, low - 10.0, (0.60 - 0.25) * chord), horn]), 0.9, 6)
		# The strut's fittings under the wing.
		k.paint(ALU, 0.35, 0.85)
		for s: float in [0.25, 0.62]:
			k.at = frame * Transform3D(Basis.IDENTITY, Vector3(side * 600.0 / cos(g["dihedral"]), low - 2.0, (s - 0.25) * chord))
			k.box(Vector3(10.0, 6.0, 22.0), 2.0)
		# The navigation light in the tip's front.
		var light := _wing_point(g, side, tip - 3.0, 0.06, true).lerp(_wing_point(g, side, tip - 3.0, 0.06, false), 0.5)
		k.place(light, Vector3(side, 0.0, 0.0))
		k.paint(NAV_RIGHT if side > 0.0 else NAV_LEFT, 0.3, 0.0, Kit.GLOW)
		k.lathe(PackedVector2Array([Vector2(0.0, -3.0), Vector2(4.0, -3.0), Vector2(3.6, 1.0), Vector2(2.0, 3.2), Vector2(0.0, 3.8)]), 12, false, false)


## Where the aileron's horn takes its pushrod, the aileron at rest.
static func _aileron_horn_hole(g: Dictionary, side: float) -> Vector3:
	var hinge := _aileron_hinge(g, side)
	return (hinge["frame"] as Transform3D) * Vector3(side * (AILERON_IN + 45.0) / cos(g["dihedral"]) - (hinge["u"] as float) + 6.0 * side, float(hinge["low"]) - 20.0, 4.0)


## The aileron's hinge line: where it is, its frame, the radius of its nose.
static func _aileron_hinge(g: Dictionary, side: float) -> Dictionary:
	var chord: float = g["chord"]
	var radius := 0.5 * (_thick(HINGE + 0.04, true) - _thick(HINGE + 0.04, false)) * chord
	var s := HINGE + radius / chord
	radius = 0.5 * (_thick(s, true) - _thick(s, false)) * chord
	s = HINGE + radius / chord
	var middle := 0.5 * (AILERON_IN + AILERON_OUT)
	var frame := _wing_frame(g, side, middle)
	var u := side * middle / cos(g["dihedral"])
	var t := 0.5 * (_thick(s, true) + _thick(s, false)) * chord
	var at := frame * Vector3(u, t, (s - 0.25) * chord)
	return {"frame": Transform3D(frame.basis, at), "s": s, "t": t, "u": u, "radius": radius,
		"low": _thick(s, false) * chord - t}


## A moving surface's section about its hinge: its round nose, the skin back
## to the trailing edge, as (c, t) in mm from the hinge. `top`/`bottom`
## give the skin's thickness in mm at `s` of `chord`.
static func _leaf(chord: float, s_hinge: float, t_hinge: float, radius: float, tau: float, count: int, thin := 1.0) -> PackedVector2Array:
	var loop := PackedVector2Array()
	for j in range(count, 0, -1):
		var s := s_hinge + (1.0 - s_hinge) * j / count
		loop.append(Vector2((s - s_hinge) * chord, (_thick(s, true, tau) * chord - t_hinge) * thin))
	for a in 9:
		var turn := 0.5 * PI + PI * a / 8.0
		loop.append(Vector2(cos(turn), sin(turn) * thin) * radius)
	for j in range(1, count + 1):
		var s := s_hinge + (1.0 - s_hinge) * j / count
		loop.append(Vector2((s - s_hinge) * chord, (_thick(s, false, tau) * chord - t_hinge) * thin))
	return loop


static func _aileron(g: Dictionary, side: float) -> Dictionary:
	var k := Kit.new()
	var hinge := _aileron_hinge(g, side)
	var chord: float = g["chord"]
	var leaf := _leaf(chord, hinge["s"], hinge["t"], hinge["radius"], -1.0, 10)
	var half := 0.5 * (AILERON_OUT - AILERON_IN) / cos(g["dihedral"])
	var rings: Array = []
	for step in 10:
		var u := lerpf(-half, half, step / 9.0)
		var ring := PackedVector3Array()
		for p in leaf:
			ring.append(Vector3(u, p.y, p.x))
		rings.append(ring)
	k.paint(YELLOW, 0.45)
	_loft(k, rings, true, true)
	# The horn under it, by the servo, and the hinges' pins showing.
	var horn_u := side * (AILERON_IN + 45.0) / cos(g["dihedral"]) - float(hinge["u"]) + 6.0 * side
	var low: float = hinge["low"]
	k.paint(NYLON, 0.5)
	_yz_plate(k, Transform3D.IDENTITY, PackedVector2Array([Vector2(-4.0, low + 1.0), Vector2(24.0, low + 1.0), Vector2(10.0, low - 23.0), Vector2(2.0, low - 23.0)]),
		horn_u - 1.0, horn_u + 1.0, 0.0)
	k.paint(STEEL, 0.35, 0.9)
	k.at = Transform3D(Basis(Vector3.BACK, 0.5 * PI), Vector3(horn_u, low - 20.0, 4.0))
	k.lathe(PackedVector2Array([Vector2(0.0, -3.0), Vector2(1.2, -3.0), Vector2(1.2, 3.0), Vector2(0.0, 3.0)]), 8)
	return {"name": "aileron %s" % ("right" if side > 0.0 else "left"), "mesh": k.mesh(), "frame": hinge["frame"],
		"axis": Vector3.RIGHT, "upright": false, "panel": g["aileron_panel_%d" % int(side)], "triangles": k.triangles()}


# The struts from the cabin's lower sides to the wing.

static func _struts(k: Kit, g: Dictionary) -> void:
	var lens := PackedVector2Array()
	for a in 12:
		var turn := TAU * a / 12.0
		lens.append(Vector2(3.5 * sin(turn), 12.0 * cos(turn) - 1.5 * (1.0 - absf(cos(turn))) * signf(cos(turn))))
	var chord: float = g["chord"]
	for side: float in [-1.0, 1.0]:
		var foot := Vector3(side * (_half_width(20.0) - 2.0), -58.0, 20.0)
		var tops: Array[Vector3] = []
		for s: float in [0.25, 0.62]:
			var top := _wing_point(g, side, 600.0, s, false) - (_wing_frame(g, side, 600.0).basis.y) * 5.0
			tops.append(top)
			k.place()
			k.paint(YELLOW, 0.4)
			k.sweep(PackedVector3Array([foot + Vector3(0.0, 0.0, (s - 0.43) * 40.0), top]), lens, Vector3.BACK)
		# The jury struts, from half way up each to the wing above.
		for top in tops:
			var middle := (foot + top) * 0.5 + Vector3(0.0, 0.0, 0.0)
			var above := _wing_point(g, side, absf(middle.x), clampf((middle.z - float(g["root"].z)) / chord + 0.25, 0.0, 1.0), false)
			k.paint(ALU, 0.35, 0.8)
			k.wire(PackedVector3Array([middle, above]), 2.5, 6)
		# The fitting on the cabin's side.
		k.paint(ALU, 0.35, 0.85)
		k.at = Transform3D(Basis.IDENTITY, foot)
		k.box(Vector3(6.0, 16.0, 30.0), 2.0)
		k.paint(STEEL, 0.3, 0.9)
		for z: float in [-8.0, 8.0]:
			k.place(foot + Vector3(side * 3.0, 0.0, z), Vector3(side, 0.0, 0.0))
			k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(3.0, 0.0), Vector2(3.0, 2.0), Vector2(0.0, 2.6)]), 6)


# The fuselage.

static func _half_width(z: float) -> float:
	return Kit.table(HALF_WIDTH, z)


static func _top_at(z: float) -> float:
	return Kit.table(_top, z)


## The fuselage's section at `z`: a superellipse between its bottom and top,
## `scale` about its middle, drawn at `at` along it (`z` if NAN).
static func _fus_ring(z: float, scale := 1.0, at := NAN, from := 0.0, to := TAU, cols := COLS) -> PackedVector3Array:
	var half := _half_width(z)
	var top := _top_at(z)
	var bottom := Kit.table(BOTTOM, z)
	var power := 2.0 / Kit.table(POWER, z)
	var middle := 0.5 * (top + bottom)
	var high := 0.5 * (top - bottom)
	var ring := PackedVector3Array()
	var wrap := is_equal_approx(to - from, TAU)
	for c in cols:
		var t := lerpf(from, to, float(c) / (cols if wrap else cols - 1))
		var x := half * signf(cos(t)) * pow(absf(cos(t)), power)
		var y := high * signf(sin(t)) * pow(absf(sin(t)), power)
		ring.append(Vector3(x * scale, middle + y * scale, z if is_nan(at) else at))
	return ring


## The angle round the section at `z` where the side is at height `y`.
static func _angle_at(z: float, y: float, right: bool) -> float:
	var top := _top_at(z)
	var bottom := Kit.table(BOTTOM, z)
	var n := Kit.table(POWER, z)
	var f := clampf((y - 0.5 * (top + bottom)) / (0.5 * (top - bottom)), -0.999, 0.999)
	var t := asin(signf(f) * pow(absf(f), 0.5 * n))
	return t if right else PI - t


## A patch on the fuselage's skin `by` mm out: from `z0` to `z1`, between
## the angles that `edges` gives for each z, its points spread evenly along
## the skin.
static func _skin_patch(k: Kit, z0: float, z1: float, rows: int, cols: int, edges: Callable, by := 0.7) -> void:
	var points := PackedVector3Array()
	var fine := 120
	for r in rows:
		var z := lerpf(z0, z1, float(r) / (rows - 1))
		var span: Vector2 = edges.call(z)
		var ring := _fus_ring(z, 1.0, NAN, span.x, span.y, fine + 1)
		var lengths := PackedFloat32Array([0.0])
		for i in range(1, ring.size()):
			lengths.append(lengths[i - 1] + ring[i].distance_to(ring[i - 1]))
		var middle := Vector3(0.0, 0.5 * (_top_at(z) + Kit.table(BOTTOM, z)), z)
		var i := 0
		for c in cols:
			var want := lengths[-1] * c / (cols - 1)
			while i < ring.size() - 2 and lengths[i + 1] < want:
				i += 1
			var t := clampf((want - lengths[i]) / maxf(lengths[i + 1] - lengths[i], 1.0e-6), 0.0, 1.0)
			var p := ring[i].lerp(ring[i + 1], t)
			var along := ring[i + 1] - ring[i]
			var out := Vector3(along.y, -along.x, 0.0).normalized()
			if out.dot(p - middle) < 0.0:
				out = -out
			points.append(p + out * by)
	_sheet(k, points, cols)


static func _fuselage(k: Kit, g: Dictionary) -> void:
	var stations := PackedFloat32Array()
	var z := FRONT
	while z < END - 1.0:
		stations.append(z)
		if z < -336.0:
			z += 8.0 if z < -420.0 else 15.0
		elif z < -100.0:
			z += 20.0
		elif z < 300.0:
			z += 25.0
		elif z < 1100.0:
			z += 35.0
		else:
			z += 15.0
	stations.append(END)
	# The nose band in the trim, the lip of the cowl curling in.
	k.place()
	k.paint(NAVY, 0.4)
	var rings: Array = [_fus_ring(FRONT, 0.955, FRONT - 1.4), _fus_ring(FRONT, 0.985, FRONT - 0.8)]
	var split := 0
	for i in stations.size():
		if stations[i] <= -400.0:
			rings.append(_fus_ring(stations[i]))
			split = i
	_loft(k, rings, false, false)
	k.paint(YELLOW, 0.4)
	rings = []
	for i in range(split, stations.size()):
		rings.append(_fus_ring(stations[i]))
	_loft(k, rings, false, true)
	# The inside of the cowl, dark, and the firewall at its back.
	k.paint(LINER, 0.8)
	rings = []
	for zz: float in [FRONT, -425.0, -405.0, -380.0, -360.0, -336.0]:
		rings.append(_fus_ring(zz, 0.93))
	_loft(k, rings, false, false, true)
	k.paint(WOOD, 0.8)
	_xy_plate(k, Transform3D.IDENTITY, _flat(_fus_ring(-336.0, 0.94)), -336.0, -330.0)
	# The cowl's front: open round the spinner, a slot under it.
	k.paint(NAVY, 0.4)
	var hole := Kit.circle(Vector2.ZERO, 42.0, 40)
	var slot := Kit.slot(Vector2(-14.0, -50.0), Vector2(14.0, -50.0), 4.5, 6)
	_xy_plate(k, Transform3D.IDENTITY, _flat(_fus_ring(FRONT, 0.965)), FRONT - 1.0, FRONT + 3.0, 0.6, [hole, slot])

	# The trim: an anti-glare panel on the cowl, a cheat line along each
	# side; the windscreen and the cabin's windows.
	k.paint(NAVY, 0.4)
	_skin_patch(k, -400.0, -268.0, 8, 14, func(_z: float) -> Vector2: return Vector2(0.5 * PI - 0.62, 0.5 * PI + 0.62), 0.5)
	for right: bool in [true, false]:
		var band := func(zz: float) -> Vector2:
			var y := lerpf(-12.0, -6.0, (zz + 400.0) / 1490.0)
			var a := _angle_at(zz, y - 3.5, right)
			var b := _angle_at(zz, y + 3.5, right)
			return Vector2(minf(a, b), maxf(a, b))
		_skin_patch(k, -405.0, 1100.0, 60, 3, band, 0.5)
	k.paint(GLASS, 0.22, 0.1)
	var screen := func(zz: float) -> Vector2:
		var a := _angle_at(zz, _top_at(zz) - 19.0, true)
		return Vector2(a, PI - a)
	_skin_patch(k, -258.0, -150.0, 10, 24, screen, 0.8)
	for right: bool in [true, false]:
		# The door's window, its front edge leaning back as the windscreen
		# does, and the one behind it under the wing.
		for window: Vector2 in [Vector2(-226.0, -72.0), Vector2(-58.0, 92.0)]:
			var pane := func(zz: float) -> Vector2:
				var low := 6.0 if zz < -60.0 else 8.0
				var high := minf(_wing_low_at(g, zz) - 9.0, _top_at(zz) - 25.0)
				high = minf(high, low + 6.0 + 1.5 * (zz - window.x))
				high = minf(high, low + 6.0 + 9.0 * (window.y - zz))
				var a := _angle_at(zz, low, right)
				var b := _angle_at(zz, maxf(high, low + 0.5), right)
				return Vector2(minf(a, b), maxf(a, b))
			_skin_patch(k, window.x, window.y, 14, 6, pane, 0.8)
	# The cooling air's way out under the belly.
	k.paint(FRAME, 0.7)
	k.at = Transform3D(Basis.IDENTITY, Vector3(0.0, Kit.table(BOTTOM, -230.0) - 0.5, -230.0))
	k.box(Vector3(64.0, 2.0, 40.0), 6.0, 0.6)


## The wing's underside at the middle, at `z` (or far up off it).
static func _wing_low_at(g: Dictionary, z: float) -> float:
	var chord: float = g["chord"]
	var s := (z - float(g["root"].z)) / chord + 0.25
	if s < 0.0 or s > 1.0:
		return 1.0e3
	return _wing_point(g, 1.0, 0.0, s, false).y


## The spinner, the motor's can and what joins them: what turns, about the
## propeller's hub with +Y along the axis (forward).
static func _hub(g: Dictionary) -> Kit:
	var k := Kit.new()
	k.paint(ALU, 0.22, 0.95)
	k.lathe(PackedVector2Array([Vector2(0.0, -11.0), Vector2(32.0, -11.0), Vector2(32.0, -7.2), Vector2(32.0, -7.2), Vector2(31.6, 0.0), Vector2(30.2, 9.0),
		Vector2(27.2, 19.0), Vector2(22.5, 30.0), Vector2(16.0, 40.0), Vector2(9.0, 47.0), Vector2(3.0, 50.4), Vector2(0.0, 51.0)]), 40, false, false)
	k.paint(STEEL, 0.3, 0.9)
	k.lathe(PackedVector2Array([Vector2(0.0, -21.0), Vector2(6.0, -21.0), Vector2(6.0, -10.0), Vector2(0.0, -10.0)]), 12)
	# The can, open at the front between five spokes.
	k.paint(MOTOR_CAN, 0.3, 0.75)
	k.lathe(PackedVector2Array([Vector2(23.4, -68.0), Vector2(25.0, -68.0), Vector2(25.0, -24.0), Vector2(24.2, -22.4), Vector2(23.4, -22.4)]), 36)
	var openings: Array = [Kit.circle(Vector2.ZERO, 4.0, 10)]
	for s in 5:
		var opening := PackedVector2Array()
		for step in 6:
			opening.append(Vector2.from_angle(TAU * s / 5.0 + deg_to_rad(-25.0 + 10.0 * step)) * 20.5)
		for step in 4:
			opening.append(Vector2.from_angle(TAU * s / 5.0 + deg_to_rad(20.0 - 13.3 * step)) * 9.0)
		openings.append(opening)
	k.extrude(Kit.circle(Vector2.ZERO, 24.2, 36), -25.0, -22.0, 0.6, openings)
	k.paint(STEEL, 0.3, 0.9)
	k.lathe(PackedVector2Array([Vector2(0.0, -24.0), Vector2(7.0, -24.0), Vector2(7.0, -21.0), Vector2(0.0, -21.0)]), 12)
	return k


## The cowl's insides: the motor's still parts on their mount and the
## firewall's standoffs.
static func _nose(k: Kit, g: Dictionary) -> void:
	var motor: Vector3 = g["motor"]
	k.place(motor, Vector3.BACK)
	k.paint(WINDING, 0.45, 0.7)
	k.lathe(PackedVector2Array([Vector2(0.0, 25.0), Vector2(22.0, 25.0), Vector2(22.0, 66.0), Vector2(0.0, 66.0)]), 24)
	k.paint(MOTOR_BASE, 0.4, 0.6)
	k.lathe(PackedVector2Array([Vector2(0.0, 68.5), Vector2(24.0, 68.5), Vector2(25.0, 70.0), Vector2(25.0, 73.0), Vector2(0.0, 73.0)]), 32)
	k.paint(ALU, 0.35, 0.85)
	var cross := Kit.joined([Kit.slot(Vector2(-31.0, -31.0), Vector2(31.0, 31.0), 7.0), Kit.slot(Vector2(-31.0, 31.0), Vector2(31.0, -31.0), 7.0),
		Kit.circle(Vector2.ZERO, 17.0, 24)])
	k.place(motor + Vector3(0.0, 0.0, 73.0), Vector3.BACK)
	k.extrude(cross, 0.0, 4.0, 0.5, [Kit.circle(Vector2.ZERO, 7.0, 16)])
	var wall := -336.0
	for a in 4:
		var turn := 0.25 * PI + 0.5 * PI * a
		var at := Vector2.from_angle(turn) * 31.0 * sqrt(2.0)
		k.place(motor + Vector3(at.x, at.y, 77.0), Vector3.BACK)
		k.paint(STEEL, 0.35, 0.85)
		k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(4.0, 0.0), Vector2(4.0, wall - motor.z - 77.0), Vector2(0.0, wall - motor.z - 77.0)]), 6)
		k.place(motor + Vector3(at.x, at.y, 71.0), Vector3.BACK)
		k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(3.6, 0.0), Vector2(3.6, 2.0), Vector2(2.6, 2.6), Vector2(0.0, 2.6)]), 6)


## A propeller: two blades of a 15x10 thin electric prop and their hub.
static func _prop(g: Dictionary, lead: float) -> Kit:
	var k := Kit.new()
	var radius: float = g["prop"]
	k.paint(PROP, 0.35)
	k.lathe(PackedVector2Array([Vector2(0.0, -7.0), Vector2(13.0, -7.0), Vector2(13.0, 7.0), Vector2(0.0, 7.0)]), 16)
	var pitch := 254.0
	var pitches: Array = [[12.0, 42.0], [40.0, 42.0]]
	for r: float in [60.0, 85.0, 110.0, 140.0, 170.0, radius]:
		pitches.append([r, rad_to_deg(atan(pitch / (TAU * r)))])
	for b in 2:
		k.at = Transform3D(Basis(Vector3.UP, PI * b), Vector3.ZERO)
		k.blade(12.0, radius,
			[[12.0, 17.0], [25.0, 24.0], [45.0, 31.0], [75.0, 33.5], [110.0, 30.5], [145.0, 25.0], [170.0, 19.0], [radius - 7.0, 13.5], [radius, 4.0]],
			pitches, [[12.0, 0.0], [100.0, 1.5], [radius, 6.0]], lead)
	return k


# The tail.

static func _tail(k: Kit, g: Dictionary) -> void:
	var stab: Vector3 = g["stab"]
	var chord: float = g["stab_chord"]
	var half: float = g["stab_half"]
	var frame := Transform3D(Basis(Vector3.RIGHT, g["stab_set"]), Vector3(0.0, stab.y, stab.z))
	# The tailplane's fixed part, across, round at its tips.
	var cut := HINGE - GAP / chord
	var section := _section(10, cut)
	var rings: Array = []
	for step: Array in [[-1.0, 0.25, 0.8], [-0.995, 0.6, 0.9], [-0.98, 0.9, 0.97], [-0.95, 1.0, 1.0], [-0.6, 1.0, 1.0], [-0.2, 1.0, 1.0], [0.2, 1.0, 1.0],
			[0.6, 1.0, 1.0], [0.95, 1.0, 1.0], [0.98, 0.9, 0.97], [0.995, 0.6, 0.9], [1.0, 0.25, 0.8]]:
		var ring := PackedVector3Array()
		for p: Array in section:
			var s: float = p[0]
			var c := cut * 0.5 + (s - cut * 0.5) * float(step[2])
			ring.append(frame * Vector3(float(step[0]) * (half + 2.0), _thick(s, p[1], STAB_THICK) * chord * float(step[1]), (c - 0.25) * chord))
		rings.append(ring)
	k.place()
	k.paint(YELLOW, 0.45)
	_loft(k, rings, true, true)

	# The fin and its fillet, swept: the rudder hangs on a straight hinge.
	var fin: Vector3 = g["fin"]
	var hinge_z := _rudder_hinge_z(g)
	var bottom := TAIL_TOP + 12.0
	rings = []
	var fin_cols := 13
	for step: Array in [[0.0, 1.0], [0.25, 1.0], [0.5, 1.0], [0.75, 1.0], [0.88, 0.99], [0.93, 0.94], [0.965, 0.82], [0.985, 0.62], [0.996, 0.38], [1.0, 0.15]]:
		var y := lerpf(bottom, FIN_TOP, step[0])
		var le := _fin_le(y)
		var full := _fin_te() - le
		var rudder_r := _rudder_radius(g, y)
		var stop := (hinge_z - rudder_r - GAP - le) / full
		var ring := PackedVector3Array()
		var round_off := float(step[1])
		var middle := le + 0.5 * stop * full
		for p: Array in _section(fin_cols, stop):
			var s: float = p[0]
			var z := middle + (le + s * full - middle) * (0.55 + 0.45 * round_off)
			ring.append(Vector3(_thick(s, p[1], FIN_THICK) * full * round_off, y, z))
		rings.append(ring)
	k.paint(YELLOW, 0.45)
	_loft(k, rings, true, true)
	# The fillet along the deck into the fin's front.
	var fillet := PackedVector2Array()
	for zz: float in [820.0, 860.0, 900.0, 940.0, 980.0]:
		fillet.append(Vector2(zz, _top_at(zz) - 3.0))
	fillet.append(Vector2(_fin_le(bottom + 30.0) + 12.0, bottom + 30.0))
	fillet.append(Vector2(_fin_le(bottom + 30.0) - 4.0, bottom + 30.0))
	_yz_plate(k, Transform3D.IDENTITY, fillet, -4.0, 4.0, 2.5)
	# The strobe on the fin's top.
	k.place(Vector3(0.0, FIN_TOP - 3.0, _fin_le(FIN_TOP) + 0.45 * (hinge_z - _fin_le(FIN_TOP))))
	k.paint(STROBE, 0.3, 0.0, Kit.GLOW)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(4.0, 0.0), Vector2(3.4, 4.0), Vector2(0.0, 5.5)]), 10, false, false)

	# Horns' pushrods out of the fuselage's sides: the elevator's on the
	# left, the rudder's on the right.
	k.place()
	k.paint(CARBON, 0.4, 0.2, Kit.WEAVE)
	var elevator_horn := _elevator_horn_hole(g)
	var exit := Vector3(-(_half_width(880.0) - 1.0), lerpf(Kit.table(BOTTOM, 880.0), _top_at(880.0), 0.75), 880.0)
	k.wire(PackedVector3Array([exit, elevator_horn]), 1.0, 6)
	var rudder_horn := _rudder_horn_hole(g)
	exit = Vector3(_half_width(900.0) - 1.0, lerpf(Kit.table(BOTTOM, 900.0), _top_at(900.0), 0.8), 900.0)
	k.wire(PackedVector3Array([exit, rudder_horn]), 1.0, 6)
	k.paint(FRAME, 0.6)
	for at: Vector3 in [Vector3(-(_half_width(880.0) - 1.0), lerpf(Kit.table(BOTTOM, 880.0), _top_at(880.0), 0.75), 880.0),
			Vector3(_half_width(900.0) - 1.0, lerpf(Kit.table(BOTTOM, 900.0), _top_at(900.0), 0.8), 900.0)]:
		k.at = Transform3D(Basis.IDENTITY, at)
		k.box(Vector3(5.0, 7.0, 22.0), 2.5, 1.0)

	# The tail bumper: a wire loop under the tail, where the sim's tail
	# contact is.
	k.place()
	k.paint(STEEL, 0.35, 0.9)
	var low := -64.0
	k.wire(Kit.smooth(PackedVector3Array([
		Vector3(0.0, Kit.table(BOTTOM, 1030.0) + 2.0, 1030.0), Vector3(0.0, low + 6.0, 1062.0), Vector3(0.0, low + 2.0, 1085.0),
		Vector3(0.0, Kit.table(BOTTOM, 1112.0) + 2.0, 1112.0)]), 4), 1.6, 6)


static func _fin_le(y: float) -> float:
	return lerpf(FIN_LE.x, FIN_LE.y, clampf((y - TAIL_TOP - 12.0) / (FIN_TOP - TAIL_TOP - 12.0), 0.0, 1.0))


## Where the fin's trailing edge would be, the rudder's: its quarter chord
## where the sim's fin panel's is, its chord as deep.
static func _fin_te() -> float:
	return 1218.6


static func _rudder_hinge_z(g: Dictionary) -> float:
	var fin: Vector3 = g["fin"]
	var chord: float = g["fin_chord"]
	return fin.z + (HINGE - 0.25) * chord


## The rudder's nose radius at height `y`: half its section's thickness.
static func _rudder_radius(g: Dictionary, y: float) -> float:
	var le := _fin_le(y)
	var full := _fin_te() - le
	var s := (_rudder_hinge_z(g) - le) / full
	return _thick(s, true, FIN_THICK) * full


static func _elevator_hinge(g: Dictionary, side: float) -> Dictionary:
	var stab: Vector3 = g["stab"]
	var chord: float = g["stab_chord"]
	var radius := _thick(HINGE + 0.03, true, STAB_THICK) * chord
	var s := HINGE + radius / chord
	radius = _thick(s, true, STAB_THICK) * chord
	s = HINGE + radius / chord
	var basis := Basis(Vector3.RIGHT, g["stab_set"])
	var middle := side * 0.5 * (14.0 + float(g["stab_half"]) - 8.0)
	var at := Transform3D(basis, Vector3(0.0, stab.y, stab.z)) * Vector3(middle, 0.0, (s - 0.25) * chord)
	return {"frame": Transform3D(basis, at), "s": s, "radius": radius, "middle": middle, "half": 0.5 * (float(g["stab_half"]) - 8.0 - 14.0)}


static func _elevator_horn_hole(g: Dictionary) -> Vector3:
	var hinge := _elevator_hinge(g, -1.0)
	return (hinge["frame"] as Transform3D) * Vector3(-30.0 - float(hinge["middle"]), -float(hinge["radius"]) - 18.0, 3.0)


static func _elevator(g: Dictionary, side: float) -> Dictionary:
	var k := Kit.new()
	var hinge := _elevator_hinge(g, side)
	var chord: float = g["stab_chord"]
	var leaf := _leaf(chord, hinge["s"], 0.0, hinge["radius"], STAB_THICK, 8)
	var half: float = hinge["half"]
	var rings: Array = []
	for step: Array in [[-1.0, 1.0], [-0.5, 1.0], [0.0, 1.0], [0.5, 1.0], [0.93, 1.0], [0.975, 0.8], [1.0, 0.45]]:
		var u: float = side * float(step[0]) * half
		var shorten: float = step[1]
		var ring := PackedVector3Array()
		for p in leaf:
			ring.append(Vector3(u, p.y * (0.4 + 0.6 * shorten), p.x * shorten if p.x > 0.0 else p.x))
		rings.append(ring)
	if side < 0.0:
		rings.reverse()
	k.paint(YELLOW, 0.45)
	_loft(k, rings, true, true)
	if side < 0.0:
		# The horn under the left half, by the fuselage.
		var horn_u := -30.0 - float(hinge["middle"])
		var r: float = hinge["radius"]
		k.paint(NYLON, 0.5)
		_yz_plate(k, Transform3D.IDENTITY, PackedVector2Array([Vector2(-3.0, -r + 2.0), Vector2(20.0, -r * 0.6), Vector2(8.0, -r - 21.0), Vector2(1.0, -r - 21.0)]),
			horn_u - 1.0, horn_u + 1.0, 0.0)
	return {"name": "elevator %s" % ("right" if side > 0.0 else "left"), "mesh": k.mesh(), "frame": hinge["frame"],
		"axis": Vector3.RIGHT, "upright": false, "panel": g["elevator_panel_%d" % int(side)], "triangles": k.triangles()}


static func _rudder_horn_hole(g: Dictionary) -> Vector3:
	var y := TAIL_TOP + 16.0
	return Vector3(_rudder_radius(g, y) + 18.0, y, _rudder_hinge_z(g) + 3.0)


static func _rudder(g: Dictionary) -> Dictionary:
	var k := Kit.new()
	var hinge_z := _rudder_hinge_z(g)
	var y0 := RUDDER_FOOT
	var rings: Array = []
	var bottom := TAIL_TOP + 12.0
	for step: Array in [[0.0, 0.45], [0.012, 0.7], [0.035, 0.88], [0.07, 0.97], [0.12, 1.0], [0.3, 1.0], [0.5, 1.0], [0.66, 1.0], [0.77, 0.97],
			[0.86, 0.9], [0.92, 0.79], [0.96, 0.63], [0.985, 0.45], [1.0, 0.25]]:
		var y := lerpf(y0, FIN_TOP, step[0])
		var yy := maxf(y, bottom)
		var le := _fin_le(yy)
		var full := _fin_te() - le
		var r := _rudder_radius(g, yy)
		var s := (hinge_z - le) / full
		var shorten: float = step[1]
		var ring := PackedVector3Array()
		for p in _leaf(full, s, 0.0, r, FIN_THICK, 9):
			ring.append(Vector3(p.y * (0.5 + 0.5 * shorten), y, p.x * shorten if p.x > 0.0 else p.x))
		rings.append(ring)
	k.paint(NAVY, 0.45)
	_loft(k, rings, true, true)
	# The horn on its right side, low down.
	var y := TAIL_TOP + 16.0
	var r := _rudder_radius(g, y)
	k.paint(NYLON, 0.5)
	k.place(Vector3(0.0, y, 0.0))
	k.extrude(PackedVector2Array([Vector2(r - 2.0, -3.0), Vector2(r - 2.0, 20.0), Vector2(r + 21.0, 8.0), Vector2(r + 21.0, 1.0)]), -1.0, 1.0)
	return {"name": "rudder", "mesh": k.mesh(), "frame": Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, hinge_z)),
		"axis": Vector3.UP, "upright": true, "panel": g["rudder_panel"], "triangles": k.triangles()}


# What it stands on.

## The wheels: the mains on their bow into `k`, the nose wheel with the
## part of its leg that turns into `steered`. Returns where the leg's own
## axis is (upright, through the steering block), mm.
static func _gear(k: Kit, steered: Kit, g: Dictionary, shape: Dictionary) -> Vector3:
	var radius: float = g["radius"]
	var wheels: Array = g["wheels"]
	var leg_at := Vector3.ZERO
	for i in wheels.size():
		var at: Vector3 = wheels[i]
		var nose := absf(at.x) < 1.0
		var wide := 28.0 if nose else 31.0
		var into := steered if nose else k
		into.place(at, Vector3.RIGHT)
		_wheel(into, radius, wide)
		if nose:
			_nose_leg(k, steered, g, at, wide)
			leg_at = Vector3(0.0, 0.0, at.z + 18.0)
	# The mains' carbon bow, bolted under the cabin.
	var mains: Array[Vector3] = []
	for at: Vector3 in wheels:
		if absf(at.x) > 1.0:
			mains.append(at)
	if mains.size() == 2:
		var z := 0.5 * (mains[0].z + mains[1].z)
		var belly := Kit.table(BOTTOM, z) - 3.4
		var reach := absf(mains[0].x) - 17.0
		var y: float = mains[0].y + 3.0
		var path := PackedVector3Array()
		for p: Vector2 in [Vector2(-reach, y), Vector2(-reach + 26.0, y + 30.0), Vector2(-reach + 130.0, belly - 52.0), Vector2(-70.0, belly - 4.0),
				Vector2(-40.0, belly), Vector2(40.0, belly), Vector2(70.0, belly - 4.0), Vector2(reach - 130.0, belly - 52.0), Vector2(reach - 26.0, y + 30.0),
				Vector2(reach, y)]:
			path.append(Vector3(p.x, p.y, z))
		k.place()
		k.paint(CARBON, 0.5, 0.15, Kit.WEAVE)
		k.sweep(Kit.smooth(path, 4), Kit.strip(7.0, 36.0), Vector3.BACK)
		k.paint(STEEL, 0.3, 0.9)
		for x: float in [-22.0, 22.0]:
			for dz: float in [-10.0, 10.0]:
				k.place(Vector3(x, belly - 3.5, z + dz), Vector3.DOWN)
				k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(4.5, 0.0), Vector2(4.5, 2.5), Vector2(0.0, 2.5)]), 6)
		# The axles through the wheels, their nuts outside.
		for at: Vector3 in mains:
			var out := signf(at.x)
			k.place(Vector3(at.x - out * 22.0, at.y, at.z), Vector3(out, 0.0, 0.0))
			k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(3.0, 0.0), Vector2(3.0, 44.0), Vector2(0.0, 44.0)]), 8)
			k.place(Vector3(at.x + out * 17.5, at.y, at.z), Vector3(out, 0.0, 0.0))
			k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(6.0, 0.0), Vector2(6.0, 4.0), Vector2(0.0, 4.0)]), 6)
			k.place(Vector3(at.x - out * 20.0, at.y, at.z), Vector3(out, 0.0, 0.0))
			k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(6.0, 0.0), Vector2(6.0, 3.5), Vector2(0.0, 3.5)]), 6)
	return leg_at


## A balloon tyre on a white hub, about the place, across its axis +Y.
static func _wheel(k: Kit, radius: float, wide: float) -> void:
	var half := 0.5 * wide
	var hub := 0.48 * radius
	var profile := PackedVector2Array([Vector2(hub, -half * 0.8)])
	for a in range(1, 16):
		var turn := -0.5 * PI + PI * a / 16.0
		var r := hub + (radius - hub) * (0.35 + 0.65 * pow(cos(turn), 0.55))
		profile.append(Vector2(r, half * sin(turn) * (0.92 + 0.08 * cos(turn))))
	profile.append(Vector2(hub, half * 0.8))
	k.paint(TYRE, 0.85)
	k.lathe(profile, 40, true, false)
	k.paint(HUB, 0.5)
	k.lathe(PackedVector2Array([Vector2(0.0, -half * 0.72), Vector2(hub + 1.0, -half * 0.72), Vector2(hub + 1.0, -half * 0.55), Vector2(hub * 0.55, -half * 0.45),
		Vector2(hub * 0.4, -half * 0.62), Vector2(hub * 0.25, -half * 0.62), Vector2(hub * 0.25, half * 0.62), Vector2(hub * 0.4, half * 0.62),
		Vector2(hub * 0.55, half * 0.45), Vector2(hub + 1.0, half * 0.55), Vector2(hub + 1.0, half * 0.72), Vector2(0.0, half * 0.72)]), 24, false)


## The nose wheel's leg: a wire from the steering block under the cowl,
## round a coil, down past the wheel's left and in to its axle. The wire
## and the wheel's collars turn with the wheel (`steered`); the block, its
## arm and the pushrod are the airframe's (`fixed`).
static func _nose_leg(fixed: Kit, k: Kit, g: Dictionary, at: Vector3, wide: float) -> void:
	var z0 := at.z + 18.0
	var block_y := Kit.table(BOTTOM, z0) - 2.0
	var path := PackedVector3Array([Vector3(0.0, block_y + 20.0, z0), Vector3(0.0, block_y - 22.0, z0)])
	var coil := Vector3(0.0, block_y - 36.0, z0 + 2.0)
	for s in 37:
		var turn := TAU * 2.25 * s / 36.0
		path.append(coil + Vector3(-5.0 + 10.0 * s / 36.0, 12.0 * cos(turn), -12.0 * sin(turn)) + Vector3(0.0, 0.0, 0.0))
	var side := -(0.5 * wide + 6.0)
	for p: Vector3 in [Vector3(0.0, block_y - 58.0, z0 - 4.0), Vector3(0.0, at.y + 56.0, at.z + 10.0), Vector3(side * 0.6, at.y + 40.0, at.z + 4.0),
			Vector3(side, at.y + 24.0, at.z), Vector3(side, at.y + 5.0, at.z), Vector3(side + 4.0, at.y, at.z), Vector3(0.5 * wide + 4.0, at.y, at.z)]:
		path.append(p)
	k.place()
	k.paint(STEEL, 0.3, 0.9)
	k.wire(path, 2.5, 8)
	# The collars either side of the wheel.
	for x: float in [-0.5 * wide - 3.5, 0.5 * wide + 0.5]:
		k.place(Vector3(x, at.y, at.z), Vector3.RIGHT)
		k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(5.5, 0.0), Vector2(5.5, 3.0), Vector2(0.0, 3.0)]), 8)
	# The steering block and its arm, the pushrod back into the belly.
	fixed.paint(NYLON, 0.55)
	fixed.at = Transform3D(Basis.IDENTITY, Vector3(0.0, block_y - 3.0, z0))
	fixed.box(Vector3(22.0, 9.0, 16.0), 2.5, 0.6)
	fixed.at = Transform3D(Basis.IDENTITY, Vector3(9.0, block_y - 11.0, z0))
	fixed.box(Vector3(24.0, 4.0, 7.0), 2.0)
	fixed.paint(STEEL, 0.3, 0.9)
	fixed.place()
	fixed.wire(PackedVector3Array([Vector3(18.0, block_y - 11.0, z0), Vector3(18.0, block_y - 8.0, z0 + 30.0), Vector3(18.0, Kit.table(BOTTOM, z0 + 60.0) + 2.0, z0 + 60.0)]), 1.0, 6)


# The tow release.

static func _release(k: Kit, g: Dictionary) -> void:
	var hook: Vector3 = g["hook"]
	var deck := _top_at(hook.z)
	# The pylon, its slot open to the back, the pin across it.
	var outline := PackedVector2Array([
		Vector2(hook.z - 26.0, deck - 4.0), Vector2(hook.z + 34.0, deck - 4.0), Vector2(hook.z + 30.0, hook.y - 4.5), Vector2(hook.z - 2.0, hook.y - 4.5),
		Vector2(hook.z - 2.0, hook.y + 4.5), Vector2(hook.z + 26.0, hook.y + 4.5), Vector2(hook.z + 22.0, hook.y + 11.0), Vector2(hook.z - 6.0, hook.y + 12.5),
		Vector2(hook.z - 18.0, hook.y + 6.0),
	])
	k.paint(ALU, 0.3, 0.85)
	_yz_plate(k, Transform3D.IDENTITY, outline, -5.0, 5.0, 1.2)
	k.paint(STEEL, 0.25, 0.95)
	k.place(Vector3(0.0, hook.y - 7.0, hook.z + 3.0))
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(2.5, 0.0), Vector2(2.5, 18.0), Vector2(0.0, 18.0)]), 10)
	# The servo that pulls the pin, on the deck behind, its arm and rod.
	var servo := Vector3(0.0, _top_at(hook.z + 62.0) + 6.0, hook.z + 62.0)
	k.paint(SERVO, 0.5)
	k.at = Transform3D(Basis.IDENTITY, servo)
	k.box(Vector3(12.5, 20.0, 23.0), 1.0, 0.4)
	k.at = Transform3D(Basis.IDENTITY, servo + Vector3(0.0, 4.0, 0.0))
	k.box(Vector3(12.5, 1.5, 32.0), 0.8)
	k.paint(NYLON, 0.5)
	k.place(servo + Vector3(0.0, 10.0, -6.0))
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(3.0, 0.0), Vector2(3.0, 2.5), Vector2(0.0, 2.5)]), 10)
	k.at = Transform3D(Basis.IDENTITY, servo + Vector3(0.0, 13.2, -10.0))
	k.box(Vector3(5.0, 1.6, 14.0), 1.5)
	k.paint(STEEL, 0.3, 0.9)
	k.place()
	k.wire(PackedVector3Array([servo + Vector3(0.0, 14.5, -16.0), Vector3(0.0, deck + 7.0, hook.z + 31.0)]), 0.8, 6)


# Odds and ends: the camera, the antenna, the beacon.

static func _details(k: Kit, g: Dictionary) -> Vector3:
	# The FPV camera in its pod on the wing's middle, looking out level.
	var seat := _wing_point(g, 1.0, 0.0, 0.11, true)
	var pod := seat + Vector3(0.0, 10.0, 0.0)
	k.paint(FRAME, 0.6)
	k.at = Transform3D(Basis.IDENTITY, pod + Vector3(0.0, -2.0, 10.0))
	k.box(Vector3(26.0, 22.0, 34.0), 6.0, 3.0)
	k.paint(CAMERA, 0.4, 0.3)
	k.at = Transform3D(Basis.IDENTITY, pod + Vector3(0.0, 2.0, -6.0))
	k.box(Vector3(19.0, 19.0, 6.0), 1.5, 0.5)
	var lens := pod + Vector3(0.0, 2.0, -9.0)
	k.place(lens, Vector3.FORWARD)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(7.0, 0.0), Vector2(7.0, 6.0), Vector2(6.0, 7.0), Vector2(0.0, 7.0)]), 20)
	k.paint(LENS_GLASS, 0.05, 0.7)
	k.lathe(PackedVector2Array([Vector2(0.0, 6.9), Vector2(5.0, 6.9), Vector2(4.2, 7.6), Vector2(2.5, 8.1), Vector2(0.0, 8.3)]), 16, true, false)
	# The video antenna on the deck, a stubby, and the red beacon ahead of it.
	var mast := Vector3(0.0, _top_at(430.0) - 1.0, 430.0)
	k.place(mast)
	k.paint(ANTENNA, 0.6)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(5.5, 0.0), Vector2(5.5, 9.0), Vector2(4.0, 10.0), Vector2(4.0, 12.0),
		Vector2(6.5, 13.0), Vector2(6.5, 34.0), Vector2(5.0, 37.0), Vector2(0.0, 37.5)]), 16)
	k.place(Vector3(0.0, _top_at(340.0) - 1.0, 340.0))
	k.paint(FRAME, 0.5)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(7.0, 0.0), Vector2(7.0, 3.0), Vector2(0.0, 3.0)]), 14)
	k.paint(NAV_LEFT, 0.3, 0.0, Kit.GLOW)
	k.lathe(PackedVector2Array([Vector2(0.0, 3.0), Vector2(5.5, 3.0), Vector2(5.0, 7.0), Vector2(3.0, 9.5), Vector2(0.0, 10.2)]), 14, false, false)
	# A landing light in the left wing's leading edge.
	var lamp := _wing_point(g, -1.0, 330.0, 0.0, true)
	k.place(lamp + Vector3(0.0, 0.0, 1.5), Vector3.FORWARD)
	k.paint(FRAME, 0.4)
	k.lathe(PackedVector2Array([Vector2(0.0, -4.0), Vector2(11.0, -4.0), Vector2(11.0, 0.0), Vector2(0.0, 0.0)]), 20)
	k.paint(STROBE, 0.1, 0.0, Kit.GLOW)
	k.lathe(PackedVector2Array([Vector2(0.0, -0.5), Vector2(9.0, -0.5), Vector2(8.0, 1.0), Vector2(0.0, 1.8)]), 20, false, false)
	# The tug pilot's mirror, to watch the glider: on a stalk under the left
	# wing's root, by the windscreen.
	var stalk := _wing_point(g, -1.0, 95.0, 0.1, false)
	var glass := stalk + Vector3(-34.0, -30.0, -26.0)
	k.place()
	k.paint(FRAME, 0.5)
	k.wire(Kit.smooth(PackedVector3Array([stalk + Vector3(0.0, 2.0, 0.0), stalk + Vector3(-12.0, -14.0, -8.0), glass + Vector3(0.0, 0.0, 3.0)]), 3), 1.6, 6)
	k.place(glass, Vector3.BACK)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(17.0, 0.0), Vector2(17.0, 4.0), Vector2(0.0, 4.0)]), 20)
	k.paint(ALU, 0.04, 1.0)
	k.lathe(PackedVector2Array([Vector2(0.0, 4.0), Vector2(15.5, 4.0), Vector2(15.5, 4.4), Vector2(0.0, 4.4)]), 20)
	return lens + Vector3(0.0, 0.0, -12.0)


# Helpers.

## A closed skin through `rings` (each a loop, all of as many points),
## facing out from their middles (in with `inward`); `start`/`end` close it
## with a flat end.
static func _loft(k: Kit, rings: Array, start: bool, end: bool, inward := false) -> void:
	var cols: int = (rings[0] as PackedVector3Array).size()
	var all: Array = rings.duplicate()
	if start:
		all.push_front(rings[0])
		all.push_front(_shrunk(rings[0]))
	if end:
		all.append(rings[-1])
		all.append(_shrunk(rings[-1]))
	var points := PackedVector3Array()
	for ring: PackedVector3Array in all:
		points.append_array(ring)
	# Which way is out: at a point in the middle, against its ring's middle.
	@warning_ignore("integer_division")
	var m := rings.size() / 2
	var ring: PackedVector3Array = rings[m]
	var before: PackedVector3Array = rings[maxi(m - 1, 0)]
	var after: PackedVector3Array = rings[mini(m + 1, rings.size() - 1)]
	var centre := Vector3.ZERO
	for p in ring:
		centre += p
	centre /= ring.size()
	var best := 0.0
	var flip := false
	for c in cols:
		var n := (after[c] - before[c]).cross(ring[(c + 1) % cols] - ring[(c + cols - 1) % cols])
		var out := ring[c] - centre
		var d := n.normalized().dot(out.normalized())
		if absf(d) > absf(best):
			best = d
	flip = (best < 0.0) != inward
	k.grid(points, cols, true, flip)


## A sheet of rows of `cols` points, facing away from the fuselage's axis.
static func _sheet(k: Kit, points: PackedVector3Array, cols: int) -> void:
	@warning_ignore("integer_division")
	var r := points.size() / cols / 2
	var c := cols / 2
	var p := points[r * cols + c]
	var n := (points[(r + 1) * cols + c] - points[(r - 1) * cols + c]).cross(points[r * cols + c + 1] - points[r * cols + c - 1])
	var out := p - Vector3(0.0, 0.5 * (_top_at(p.z) + Kit.table(BOTTOM, p.z)), p.z)
	k.place()
	k.grid(points, cols, false, n.dot(out) < 0.0)


static func _shrunk(ring: PackedVector3Array) -> PackedVector3Array:
	var centre := Vector3.ZERO
	for p in ring:
		centre += p
	centre /= ring.size()
	var small := PackedVector3Array()
	for p in ring:
		small.append(centre + (p - centre) * 1.0e-3)
	return small


static func _flat(ring: PackedVector3Array) -> PackedVector2Array:
	var loop := PackedVector2Array()
	for p in ring:
		loop.append(Vector2(p.x, p.y))
	return loop


## A plate square to X: `outline` as (z, y), from `x0` to `x1`, in `frame`.
static func _yz_plate(k: Kit, frame: Transform3D, outline: PackedVector2Array, x0: float, x1: float, bevel := 0.0, holes: Array = []) -> void:
	var flat := PackedVector2Array()
	for p in outline:
		flat.append(Vector2(-p.y, p.x))
	var cut: Array = []
	for hole: PackedVector2Array in holes:
		var h := PackedVector2Array()
		for p in hole:
			h.append(Vector2(-p.y, p.x))
		cut.append(h)
	k.at = frame * Transform3D(Basis(Vector3(0, -1, 0), Vector3(1, 0, 0), Vector3(0, 0, 1)), Vector3.ZERO)
	k.extrude(flat, x0, x1, bevel, cut)


## A plate square to Z: `outline` as (x, y), from `z0` to `z1`, in `frame`.
static func _xy_plate(k: Kit, frame: Transform3D, outline: PackedVector2Array, z0: float, z1: float, bevel := 0.0, holes: Array = []) -> void:
	k.at = frame * Transform3D(Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0)), Vector3.ZERO)
	k.extrude(outline, -z1, -z0, bevel, holes)
