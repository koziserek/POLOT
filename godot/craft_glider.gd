extends RefCounted
## The glider as it is drawn: a 2.8 m scale sailplane of the kind of the
## ASW 28 and ASK 21 models of that span. A slender pod-and-boom fuselage in
## white gelcoat with a long one-piece canopy over a pilot, his seat and his
## panel; a tapered wing of a real cambered section with its twist, its
## dihedral and rounded tips; Schempp-Hirth airbrakes that rise out of the
## upper surface; ailerons, elevator halves and a rudder hung on straight
## hinge lines with their gaps; a main wheel half sunk in the belly, a
## rubber nose skid and a tail wheel in its skeg; the tow release in the
## nose; blue tips and nose, a competition number on the fin and under the
## right wing, a registration on the fin. No motor, no propeller. Made here
## from measures (millimetres) with craft_kit.gd; drone_model.gd puts it
## together (see "Integration" below).
##
## What agrees with the sim (crates/core/src/airframe.rs, `glider()`; all
## read at run time from `Drone.get_plane_shape()`, so the model follows the
## sim if its numbers change):
## - the wing: its root quarter-chord point, half span (1.40 m), root and
##   tip chords (220 and 152 mm, straight taper), unswept quarter-chord
##   line, 3 degrees of dihedral, and the incidence of each panel at its
##   middle (0.100 rad inboard, 0.074 at the middle of the outer third,
##   carried on as a straight washout to 0.061 at the tip);
## - the ailerons fill the outer third (946 to 1336 mm out), hinged at 72 %
##   of the chord as drone_model.gd's FLAP_CHORD has it;
## - the airbrakes: one blade on each inner third, 55 % of that third long
##   (257 mm), its middle where the panel's force acts, at 45 % of the chord,
##   rising 20.6 mm (drone_model.gd's blades rise 0.16 chord; these are
##   kept to what fits inside the closed wing, as real model brakes are);
## - the tailplane: two halves of 260 mm, their middles 160 mm out, 40 mm
##   up, quarter chord 950 mm back, 106 mm mean chord, set at 0.047 rad; the
##   elevator halves run from 31 to 261 mm out, hinged on a straight line at
##   1000 mm. NOTE: the sim puts the tailplane on the boom (40 mm up), not
##   on top of the fin: so this is a low-set tailplane through the fin root,
##   as on a Ka 6 or a Pilatus B4 model, not the T-tail of an ASW 28 or an
##   ASK 21. Move the sim's tailplane up the fin (to y 0.25) and the model
##   follows (the stabiliser is placed from the panels);
## - the fin: 220 mm tall from y 30 to 250 mm, 159 mm mean chord, quarter
##   chord at 1000 mm; the rudder hinge at 72 %, 1075 mm back;
## - what it stands on: the main wheel (66 mm, its bottom on the sim's belly
##   points 110 mm under the centre of mass, 60 mm ahead of it), the nose
##   skid under the nose (85 mm down at 300 mm ahead), the tail wheel (55 mm
##   down at 1020 mm back), the nose (545 mm ahead) and the fin top; a tip
##   skid under each tip. The sim's tip points are balls of 25 mm round a
##   point 23 mm under the chord line (at 1400 mm out: the point 100 mm
##   over the centre of mass, the ball's underside 75; the chord line 123,
##   the drawn skid's underside 112), so a glider resting on a tip in the
##   sim holds the drawn tip some 37 mm clear of the ground there: the
##   drawn tip is the real one, the sim's point hangs too low;
## - the tow release where the sim's tow hook is (in the nose, 540 mm ahead
##   and 20 mm under the centre of mass): tow.gd's line meets the release.
##
## From memory of those gliders, not measured: the fuselage's lines (pod 87
## mm wide, 160 mm deep at the cockpit, boom 26 mm at the fin), the canopy
## (330 mm long), the wing's section (11.5 % thick at the root and 9.5 % at
## the tip, 2.5 % camber at 40 %: of the HQ/W kind such models fly), the
## shapes of the tips and of the fin and stabiliser (tapered, keeping the
## sim's areas and hinge lines), the wheel sizes, the pilot (a 1:5.4 figure).
##
## Parts and sizes, mm: fuselage 1619 long (nose -548 to the rudder post
## 1071), 87 wide, 160 deep; canopy 328 long; wing 2800 span, 220/152 chord;
## airbrake blades 251 x 19.4 x 0.8, two to a brake under a 9 mm cap;
## stabiliser 580 span, 125/85 chord; fin 220 tall, 205 to 150 chord with
## the rudder; main wheel 66 x 22, tail wheel 24 x 8; FPV camera 11 mm cube
## on the panel's coaming.
##
## Triangles and vertices: printed by tools/preview_craft_glider.gd and
## returned in "triangles" (and part by part in "counts"); at the time of
## writing: body 41,400 triangles / 28,700 vertices (with LODs), canopy
## 2,000 / 1,100, each aileron 670 / 490, each elevator half 530 / 410, the
## rudder 630 / 470, each airbrake 1,270 / 1,360; 49,000 triangles in all.
## Draw calls: body 1, canopy 1, five control surfaces, two airbrakes: 9.
##
## Colours: white gelcoat (PLANE_PAINT's glider white), the blue trim of
## PLANE_PAINT on the nose, the wing tips, the stabiliser's tips and the fin
## top; black numbers; a dark grey interior, coaming and canopy frame.
##
## What moves, each on its own node, and how: the two ailerons, the two
## elevator halves and the rudder turn about their hinge lines as
## drone_model.gd's `set_surfaces` turns the surfaces of `setup_plane_from`
## (each hinge node carries "axis", "mix", "throw" and "sense"); the two
## airbrakes rise along the wing's normal as its brake blades do ("channel",
## "in", "rise"): with the throttle stick at the bottom they are right out.
##
## Integration: drone_model.gd needs, beside the other preloads,
##     const Glider := preload("res://craft_glider.gd")
## and this function (it is what tools/preview_craft_glider.gd does):
##     ## The glider, drawn as it is (craft_glider.gd), to the sim's measures:
##     ## `shape` is `Drone.get_plane_shape()`.
##     func setup_glider(shape: Dictionary) -> void:
##     	var made: Dictionary = Glider.build(shape)
##     	size = 0.5 * float(shape["span"]) / RACER_REACH
##     	camera_at = made["camera_at"]
##     	camera_tilt = made["camera_tilt"]
##     	_add(made["body"], Vector3.ZERO, Kit.paint_material())
##     	_add(made["clear"], Vector3.ZERO, made["clear_material"])
##     	for part: Dictionary in made["surfaces"]:
##     		var frame := Node3D.new()
##     		frame.transform = part["frame"]
##     		add_child(frame)
##     		var hinge := Node3D.new()
##     		for key: String in ["axis", "mix", "throw", "sense"]:
##     			hinge.set_meta(key, part[key])
##     		frame.add_child(hinge)
##     		_into = hinge
##     		_add(part["mesh"], Vector3.ZERO, Kit.paint_material())
##     		_flaps.append(hinge)
##     	for part: Dictionary in made["brakes"]:
##     		var frame := Node3D.new()
##     		frame.transform = part["frame"]
##     		add_child(frame)
##     		_into = frame
##     		var blade := _add(part["mesh"], Vector3.ZERO, Kit.paint_material())
##     		for key: String in ["channel", "in", "rise"]:
##     			blade.set_meta(key, part[key])
##     		_brakes.append(blade)
##     	_into = self
## main.gd's `build_model`, before the `elif craft.is_plane():` branch:
##     elif craft.get_airframe() == "glider":
##     	built.setup_glider(craft.get_plane_shape())
## and tests/plane_model_test.gd builds the glider with
## `model.setup_glider(shape)` where it calls `setup_plane_from`.
## (`_assemble` is not for it: it has no rotors.)

const Kit := preload("res://craft_kit.gd")

# Colours (sRGB): change them here. White and blue are PLANE_PAINT's.
const GELCOAT := Color(0.94, 0.94, 0.96)
const TRIM := Color(0.10, 0.30, 0.75)
const LETTERS := Color(0.04, 0.04, 0.05)
const GAP := Color(0.10, 0.10, 0.11)
const INTERIOR := Color(0.16, 0.16, 0.17)
const COAMING := Color(0.07, 0.07, 0.075)
const FRAME := Color(0.05, 0.05, 0.055)
const PANEL := Color(0.10, 0.10, 0.11)
const DIAL := Color(0.02, 0.02, 0.025)
const DIAL_RIM := Color(0.70, 0.71, 0.73)
const NEEDLE := Color(0.95, 0.95, 0.90)
const SKIN := Color(0.86, 0.64, 0.50)
const SHIRT := Color(0.22, 0.30, 0.38)
const TROUSERS := Color(0.12, 0.13, 0.16)
const HAT := Color(0.95, 0.95, 0.92)
const HEADSET := Color(0.06, 0.06, 0.07)
const TYRE := Color(0.035, 0.035, 0.04)
const HUB := Color(0.72, 0.73, 0.75)
const RUBBER := Color(0.05, 0.05, 0.055)
const METAL := Color(0.62, 0.63, 0.66)
const BLADE := Color(0.80, 0.81, 0.83)
const HATCH := Color(0.86, 0.86, 0.88)
const CAMERA := Color(0.03, 0.03, 0.035)
const GLASS := Color(0.03, 0.04, 0.08)
const ANTENNA := Color(0.05, 0.05, 0.055)
const CANOPY := Color(0.55, 0.62, 0.70, 0.28)

## The competition number (fin, under the right wing) and the registration.
const NUMBER := "28"
const REGISTRATION := "D-2828"

# Measures, mm.
## Where the hinge lines are on the wing and the tail, as drone_model.gd's
## FLAP_CHORD has them: the surface is the last 28 % of the chord.
const HINGE := 0.72
## From the hinge line: the fixed part's face, and the front of the moving
## surface's rounded nose (behind the hinge by this, forward of it by
## NOSE_REACH).
const FACE := 2.0
const NOSE := 1.5
const NOSE_REACH := 2.5
## Between a moving surface's end and the fixed wing beside it.
const END_GAP := 1.5
## The airbrake: where on the chord, blade height and travel, cap width.
const BRAKE_AT := 0.45
const BRAKE_HEIGHT := 19.4
const BRAKE_RISE := 20.6
## How far the cap reaches down into the wing.
const CAP_DEPTH := 0.8
const BRAKE_CAP := 0.044
## Sections: thickness at the root and the tip, camber at 40 %.
const ROOT_THICK := 0.115
const TIP_THICK := 0.095
const CAMBER := 0.025
## Where the wing's blue tip begins, from the tip.
const TIP_TRIM := 150.0
## The canopy, fore and aft, and where its sills are on the fuselage's
## section (degrees above the side's widest line).
const CANOPY_FROM := -440.0
const CANOPY_TO := -112.0
const SILL := 20.0
const PANEL_AT := -350.0
const WHEEL := Vector2(33.0, 22.0)
const TAIL_WHEEL := Vector2(12.0, 8.0)

## The fuselage, station by station along z: top, bottom, half width, and
## the height of its widest line.
const TOP := [[-548, -20], [-545, -14], [-538, -9], [-525, -2], [-505, 7], [-480, 16], [-450, 26], [-410, 40], [-360, 57],
	[-300, 71], [-240, 79], [-180, 80], [-120, 75], [-60, 74], [0, 73], [60, 69], [120, 60], [180, 50], [250, 43],
	[350, 39], [500, 36], [700, 33], [880, 33], [950, 36], [1010, 37], [1050, 35], [1071, 33]]
const BOTTOM := [[-548, -20], [-545, -26], [-538, -31], [-525, -38], [-505, -46], [-480, -54], [-450, -61], [-410, -68],
	[-360, -74], [-300, -78.5], [-240, -80], [-180, -80.5], [-120, -80], [-60, -79], [0, -75], [60, -67], [120, -55],
	[180, -42], [250, -31], [350, -23], [500, -19], [700, -15.5], [880, -13.5], [950, -13], [1010, -12.5], [1050, -11],
	[1071, -10]]
const HALF_WIDE := [[-548, 0.6], [-545, 6.0], [-538, 11.5], [-525, 17.5], [-505, 24], [-480, 29.5], [-450, 34], [-410, 38.5],
	[-360, 41.5], [-300, 43], [-240, 43.5], [-180, 43.5], [-120, 43], [-60, 42], [0, 40.5], [60, 38], [120, 34],
	[180, 29], [250, 24], [350, 20.5], [500, 17.5], [700, 15], [880, 13.5], [950, 13], [1010, 12], [1050, 10], [1071, 8]]
const WIDEST := [[-548, -20], [-450, -16], [-360, -12], [-300, -10], [-180, -6], [-60, -2], [0, 0], [120, 3], [250, 5],
	[500, 7], [880, 9], [1071, 11]]
const NOSE_Z := -548.0
const TAIL_Z := 1071.0
const NOSE_TRIM := -515.0

## The glyphs of the numbers: strokes in a cell 1 high and 0.6 wide.
const GLYPHS := {
	"2": [[[0.0, 0.78], [0.08, 0.93], [0.2, 1.0], [0.42, 1.0], [0.55, 0.91], [0.6, 0.76], [0.54, 0.6], [0.0, 0.0], [0.62, 0.0]]],
	"8": [[[0.3, 0.53], [0.08, 0.62], [0.04, 0.8], [0.12, 0.96], [0.3, 1.0], [0.48, 0.96], [0.56, 0.8], [0.52, 0.62], [0.3, 0.53],
		[0.04, 0.42], [0.0, 0.22], [0.1, 0.04], [0.3, 0.0], [0.5, 0.04], [0.6, 0.22], [0.56, 0.42], [0.3, 0.53]]],
	"D": [[[0.0, 0.0], [0.0, 1.0], [0.3, 1.0], [0.5, 0.9], [0.6, 0.7], [0.6, 0.3], [0.5, 0.1], [0.3, 0.0], [0.0, 0.0]]],
	"-": [[[0.1, 0.48], [0.5, 0.48]]],
}


## A lifting surface: where a point of its section is, from the span
## station `s` (mm out from `origin` along `span_dir`), the share of the
## chord `x` from the leading edge, and which face.
class Foil:
	var origin := Vector3.ZERO
	var span_dir := Vector3.RIGHT
	## The section's up (its thickness) and back (its chord).
	var normal := Vector3.UP
	var back := Vector3.BACK
	var chord: Callable
	## The leading edge, along `back` from `origin`, before the twist.
	var le: Callable
	## Nose-up twist, rad, about the share of the chord `pivot` gives.
	var twist: Callable
	var pivot: Callable
	var thick: Callable
	var camber := 0.0

	## What the section at a station is, by `s`: chord, leading edge,
	## twist, pivot along the chord, the twist's cosine and sine, thickness.
	## A sheet asks for hundreds of points at each station, and working
	## these out anew for every one was most of what building the wing cost.
	var _stations := {}

	func _station(s: float) -> Array:
		var known: Variant = _stations.get(s)
		if known != null:
			return known
		var c: float = chord.call(s)
		var lead: float = le.call(s)
		var turn: float = twist.call(s)
		var hub: float = lead + float(pivot.call(s)) * c
		var t: float = thick.call(s)
		var made := [c, lead, turn, hub, cos(turn), sin(turn), t]
		_stations[s] = made
		return made

	func y(x: float, upper: bool, s: float) -> float:
		var t: float = _station(s)[6]
		var xx := clampf(x, 0.0, 1.0)
		var half := 5.0 * t * (0.2969 * sqrt(xx) - 0.1260 * xx - 0.3516 * xx * xx + 0.2843 * xx * xx * xx - 0.1015 * xx * xx * xx * xx)
		var mean := 0.0
		if camber > 0.0:
			var p := 0.4
			mean = camber / (p * p) * (2.0 * p * xx - xx * xx) if xx < p else camber / ((1.0 - p) * (1.0 - p)) * ((1.0 - 2.0 * p) + 2.0 * p * xx - xx * xx)
		return mean + half if upper else mean - half

	func point(s: float, x: float, upper: bool) -> Vector3:
		var at := _station(s)
		var c: float = at[0]
		var lead: float = at[1]
		var hub: float = at[3]
		var cosine: float = at[4]
		var sine: float = at[5]
		var along := lead + x * c - hub
		var up := y(x, upper, s) * c
		var z := along * cosine + up * sine
		var h := up * cosine - along * sine
		return origin + span_dir * s + back * (hub + z) + normal * h

	func mid(s: float, x: float) -> Vector3:
		return 0.5 * (point(s, x, true) + point(s, x, false))


## The meshes of it: `shape` is `Drone.get_plane_shape()` (metres).
static func build(shape: Dictionary) -> Dictionary:
	var k := Kit.new()
	var clear := Kit.new()
	var panels: Array = shape["panels"]
	var contacts: PackedVector3Array = shape["contacts"]

	# What the sim says, in millimetres.
	var wing := {}
	var tail := []
	var fin := {}
	for panel: Dictionary in panels:
		var at: Vector3 = (panel["at"] as Vector3) * 1000.0
		var normal: Vector3 = panel["normal"]
		var mix: PackedVector2Array = panel["mix"]
		if normal.y > 0.7 and at.z < 400.0:
			var side := signf(at.x)
			if not wing.has(side):
				wing[side] = []
			wing[side].append(panel)
		elif normal.y > 0.7:
			tail.append(panel)
		elif not mix.is_empty():
			fin = panel

	var surfaces: Array = []
	var brakes: Array = []
	var counts := {}
	for side: float in [-1.0, 1.0]:
		_wing(k, side, wing[side], surfaces, brakes, counts)
	_tailplane(k, tail, surfaces, counts)
	_fin(k, fin, surfaces, counts)
	_fuselage(k, clear, contacts, shape)
	var camera := _cockpit(k)
	_letters(k, fin)

	var clear_material := StandardMaterial3D.new()
	clear_material.albedo_color = CANOPY
	clear_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	clear_material.roughness = 0.05
	clear_material.metallic_specular = 0.9
	# (Both sides, as the drawn craft's other clear parts.)
	clear_material.cull_mode = BaseMaterial3D.CULL_DISABLED

	_hull_lines.clear()
	var triangles := k.triangles() + clear.triangles()
	for part: Dictionary in surfaces + brakes:
		triangles += int(part["triangles"])
	counts["body"] = k.triangles()
	counts["canopy"] = clear.triangles()
	return {
		"body": k.mesh(true),
		"clear": clear.mesh(),
		"clear_material": clear_material,
		"surfaces": surfaces,
		"brakes": brakes,
		"camera_at": camera * 0.001,
		"camera_tilt": 0.0,
		"triangles": triangles,
		"counts": counts,
	}


# Surfaces.

## A sheet over `f(u, v)` (model millimetres), `nu` by `nv` faces, its
## normals from `f` itself (so that sheets meeting along an edge shade as
## one), facing away from `inside`; or all facing `flat`, if given (a decal).
static func _patch(k: Kit, f: Callable, u0: float, u1: float, nu: int, v0: float, v1: float, nv: int, inside: Vector3, flat := Vector3.ZERO) -> void:
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var eu := absf(u1 - u0) / nu * 0.05
	var ev := absf(v1 - v0) / nv * 0.05
	var ulo := minf(u0, u1)
	var uhi := maxf(u0, u1)
	var vlo := minf(v0, v1)
	var vhi := maxf(v0, v1)
	for j in nv + 1:
		var v := lerpf(v0, v1, float(j) / nv)
		for i in nu + 1:
			var u := lerpf(u0, u1, float(i) / nu)
			var p: Vector3 = f.call(u, v)
			var tu: Vector3 = f.call(minf(u + eu, uhi), v) - f.call(maxf(u - eu, ulo), v)
			var tv: Vector3 = f.call(u, minf(v + ev, vhi)) - f.call(u, maxf(v - ev, vlo))
			points.append(p)
			normals.append(tv.cross(tu))
	# Which way is out: the middle of the sheet, or wherever it has a normal.
	var flip := false
	var middle := (nv / 2) * (nu + 1) + nu / 2
	for index in [middle] + range(points.size()):
		if normals[index].length_squared() > 1.0e-12:
			flip = normals[index].dot(points[index] - inside if flat == Vector3.ZERO else flat) < 0.0
			break
	for index in points.size():
		if flat != Vector3.ZERO:
			normals[index] = flat.normalized()
			continue
		var n := normals[index]
		if n.length_squared() < 1.0e-14:
			n = points[index] - inside
		normals[index] = (-n if flip else n).normalized()
	k._faces(points, nu + 1, false, flip)
	k._put(points, normals)


## The skin of `foil` from `s0` to `s1`, on the face `upper`, from the share
## of the chord `xa(s)` to `xb(s)`, its points crowded at `xa`.
static func _skin(k: Kit, foil: Foil, s0: float, s1: float, xa: Callable, xb: Callable, upper: bool, ns: int, nx: int) -> void:
	var f := func(u: float, s: float) -> Vector3:
		var a: float = xa.call(s)
		return foil.point(s, a + (float(xb.call(s)) - a) * (1.0 - cos(u * 0.5 * PI)), upper)
	var sm := 0.5 * (s0 + s1)
	_patch(k, f, 0.0, 1.0, nx, s0, s1, ns, foil.mid(sm, 0.5 * (float(xa.call(sm)) + float(xb.call(sm)))))


## A face across the section at the share of the chord `x(s)`: a trailing
## edge, or the face of the fixed part in front of a hinge.
static func _face(k: Kit, foil: Foil, s0: float, s1: float, x: Callable, inward: float, ns: int) -> void:
	var f := func(t: float, s: float) -> Vector3:
		var at: float = x.call(s)
		return foil.point(s, at, false).lerp(foil.point(s, at, true), t)
	var sm := 0.5 * (s0 + s1)
	_patch(k, f, 0.0, 1.0, 1, s0, s1, ns, foil.mid(sm, float(x.call(sm)) - inward))


## The section of `foil` at `s` filled from `xa` to `xb`: the end of a
## piece, facing away from `inside_s`.
static func _wall(k: Kit, foil: Foil, s: float, xa: float, xb: float, inside_s: float, nx: int) -> void:
	var f := func(u: float, t: float) -> Vector3:
		var x := xa + (xb - xa) * (1.0 - cos(u * 0.5 * PI))
		return foil.point(s, x, false).lerp(foil.point(s, x, true), t)
	_patch(k, f, 0.0, 1.0, nx, 0.0, 1.0, 1, foil.mid(inside_s, 0.5 * (xa + xb)))


## A moving surface of `foil` from `s0` to `s1`, behind the hinge line at
## the share `hinge(s)` of the chord, with its rounded nose: its mesh in its
## own frame, which turns about the hinge (+X, or +Y for the rudder).
static func _flap(foil: Foil, s0: float, s1: float, hinge: Callable, mark: float, panel: Dictionary, upright: bool) -> Dictionary:
	var m := Kit.new()
	# The hinge line, through the middle of the section.
	var h0 := foil.mid(s0, float(hinge.call(s0)))
	var h1 := foil.mid(s1, float(hinge.call(s1)))
	var axis := (h1 - h0).normalized()
	var frame := Transform3D.IDENTITY
	if upright:
		frame = Transform3D(Basis.IDENTITY, 0.5 * (h0 + h1))
	else:
		if axis.x < 0.0:
			axis = -axis
		var up := (foil.normal - axis * foil.normal.dot(axis)).normalized()
		frame = Transform3D(Basis(axis, up, axis.cross(up)), 0.5 * (h0 + h1))
	m.at = frame.affine_inverse()
	var nose := func(s: float) -> float: return float(hinge.call(s)) + NOSE / float(foil.chord.call(s))
	var one := func(_s: float) -> float: return 1.0
	# Painted in pieces along the span (s0 < s1): blue out of `mark`.
	var cuts: Array = [s0]
	if mark > s0 and mark < s1:
		cuts.append(mark)
	cuts.append(s1)
	for c in cuts.size() - 1:
		var a: float = cuts[c]
		var b: float = cuts[c + 1]
		m.paint(TRIM if 0.5 * (a + b) > mark else GELCOAT, 0.25)
		var ns := maxi(2, int(absf(b - a) / 40.0))
		for upper: bool in [true, false]:
			_skin(m, foil, a, b, nose, one, upper, ns, 12)
		_face(m, foil, a, b, one, 0.05, ns)
		var f := func(psi: float, s: float) -> Vector3:
			var x: float = nose.call(s)
			var top := foil.point(s, x, true)
			var bottom := foil.point(s, x, false)
			var centre := 0.5 * (top + bottom)
			var fore := (foil.mid(s, x - 0.05) - centre).normalized()
			return centre + 0.5 * (top - bottom) * cos(psi) + fore * NOSE_REACH * sin(psi)
		_patch(m, f, 0.0, PI, 8, a, b, ns, foil.mid(0.5 * (a + b), float(nose.call(0.5 * (a + b))) + 0.05))
	# The ends, the nose's half disc with them.
	for end: Array in [[s0, s1], [s1, s0]]:
		var s: float = end[0]
		var x0: float = nose.call(s)
		m.paint(TRIM if s > mark else GELCOAT, 0.25)
		if upright and s > end[1]:
			# A rudder's top, rounded as the fin's.
			var cap := func(u: float, t: float) -> Vector3:
				var x := x0 + (1.0 - x0) * u
				var lower := foil.point(s, x, false)
				var upper := foil.point(s, x, true)
				var half := 0.5 * (upper - lower)
				return 0.5 * (lower + upper) + half * cos(t) + foil.span_dir * half.length() * sin(t) * 1.2
			_patch(m, cap, 0.0, 1.0, 10, 0.0, PI, 6, foil.mid(end[1], 0.5 * (x0 + 1.0)))
		else:
			_wall(m, foil, s, x0, 1.0, end[1], 10)
		var g := func(psi: float, t: float) -> Vector3:
			var top := foil.point(s, x0, true)
			var bottom := foil.point(s, x0, false)
			var centre := 0.5 * (top + bottom)
			var fore := (foil.mid(s, x0 - 0.05) - centre).normalized()
			return centre.lerp(centre + 0.5 * (top - bottom) * cos(psi) + fore * NOSE_REACH * sin(psi), t)
		_patch(m, g, 0.0, PI, 8, 0.0, 1.0, 1, foil.mid(end[1], x0 + 0.05))
	var made := frame
	made.origin *= 0.001
	return {
		"mesh": m.mesh(),
		"frame": made,
		"axis": Vector3.UP if upright else Vector3.RIGHT,
		"mix": panel["mix"],
		"throw": panel["throw"],
		# A fin's surface swings the other way for the same change.
		"sense": -1.0 if upright else 1.0,
		"triangles": m.triangles(),
	}


# The wing.

## One half of the wing, `side` -1 left or +1 right, from its three panels.
static func _wing(k: Kit, side: float, pieces: Array, surfaces: Array, brakes: Array, counts: Dictionary) -> void:
	pieces.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return absf((a["at"] as Vector3).x) < absf((b["at"] as Vector3).x))
	var first: Dictionary = pieces[0]
	var last: Dictionary = pieces[-1]
	var normal: Vector3 = first["normal"]
	var dihedral := atan2(absf(normal.x), normal.y)
	var out0 := absf((first["at"] as Vector3).x) * 1000.0
	var out1 := absf((last["at"] as Vector3).x) * 1000.0
	var tip := out1 + 0.5 * float(last["span"]) * 1000.0
	var c0 := float(first["chord"]) * 1000.0
	var c1 := float(last["chord"]) * 1000.0
	var root_chord := c0 - (c1 - c0) / (out1 - out0) * out0
	var taper := (c1 - c0) / (out1 - out0)
	var root := (first["at"] as Vector3) * 1000.0 - Vector3(side * out0, out0 * tan(dihedral), 0.0)
	# The incidence: each panel's at its middle, straight between, carried
	# on past the last middle.
	var stations: Array = []
	for piece: Dictionary in pieces:
		stations.append([absf((piece["at"] as Vector3).x) * 1000.0, float(piece["incidence"])])
	var twist := func(s: float) -> float:
		if s <= stations[0][0]:
			return stations[0][1]
		for i in stations.size() - 1:
			if s <= stations[i + 1][0] or i == stations.size() - 2:
				return lerpf(stations[i][1], stations[i + 1][1], (s - stations[i][0]) / (stations[i + 1][0] - stations[i][0]))
		return stations[-1][1]
	# Straight taper, the last 60 mm rounded off at the trailing edge.
	var round_from := tip - 60.0
	var shrink := func(s: float) -> float:
		var q := clampf((s - round_from) / (tip - round_from), 0.0, 1.0)
		return sqrt(1.0 - 0.9 * q * q)
	var foil := Foil.new()
	foil.origin = root
	foil.span_dir = Vector3(side, tan(dihedral), 0.0)
	foil.normal = Vector3(-side * sin(dihedral), cos(dihedral), 0.0)
	# (What the foil keeps must not hold the foil itself: a function that
	# did kept it, and with it this script, from ever being let go.)
	var wing_chord := func(s: float) -> float: return (root_chord + taper * s) * float(shrink.call(s))
	var wing_le := func(s: float) -> float: return -0.25 * (root_chord + taper * s) + 0.1 * (root_chord + taper * s) * (1.0 - float(shrink.call(s)))
	foil.chord = wing_chord
	foil.le = wing_le
	foil.twist = twist
	foil.pivot = func(s: float) -> float: return -float(wing_le.call(s)) / float(wing_chord.call(s))
	foil.thick = func(s: float) -> float: return lerpf(ROOT_THICK, TIP_THICK, clampf(s / tip, 0.0, 1.0))
	foil.camber = CAMBER

	# The aileron's span and the airbrake's, from the panels.
	var ail0 := 0.0
	var ail1 := 0.0
	var aileron: Dictionary = {}
	var brake: Dictionary = {}
	for piece: Dictionary in pieces:
		var out := absf((piece["at"] as Vector3).x) * 1000.0
		var half := 0.5 * float(piece["span"]) * 1000.0
		if not (piece["mix"] as PackedVector2Array).is_empty():
			aileron = piece
			ail0 = out - half
			ail1 = minf(out + half, round_from - 4.0)
		if int(piece["airbrake"]) >= 0:
			brake = piece
	var trim_from := tip - TIP_TRIM
	var all := func(_s: float) -> float: return 0.0
	var full := func(_s: float) -> float: return 1.0
	var hinge := func(_s: float) -> float: return HINGE
	var face := func(s: float) -> float: return HINGE - FACE / float(foil.chord.call(s))

	# The inner part, full chord, with the airbrake's slot in the top.
	var b0 := 0.0
	var b1 := 0.0
	if not brake.is_empty():
		var bout := absf((brake["at"] as Vector3).x) * 1000.0
		var bhalf := 0.275 * float(brake["span"]) * 1000.0
		b0 = bout - bhalf
		b1 = bout + bhalf
	var slot_a := func(_s: float) -> float: return BRAKE_AT - 0.5 * BRAKE_CAP
	var slot_b := func(_s: float) -> float: return BRAKE_AT + 0.5 * BRAKE_CAP
	k.paint(GELCOAT, 0.25)
	var inner_end := ail0 if not aileron.is_empty() else round_from
	_skin(k, foil, 0.0, inner_end, all, full, false, 8, 26)
	_face(k, foil, 0.0, inner_end, full, 0.05, 8)
	if not brake.is_empty():
		_skin(k, foil, 0.0, b0, all, full, true, 3, 26)
		_skin(k, foil, b1, inner_end, all, full, true, 6, 26)
		_skin(k, foil, b0, b1, all, slot_a, true, 4, 16)
		_skin(k, foil, b0, b1, slot_b, full, true, 4, 14)
		k.paint(GAP, 0.7)
		_skin(k, foil, b0, b1, slot_a, slot_b, true, 4, 2)
		k.paint(GELCOAT, 0.25)
	else:
		_skin(k, foil, 0.0, inner_end, all, full, true, 8, 26)
	if not aileron.is_empty():
		# In front of the aileron: to the hinge's face, blue to the tip.
		for piece: Array in [[ail0, minf(trim_from, ail1), GELCOAT], [minf(trim_from, ail1), ail1, TRIM]]:
			if piece[1] - piece[0] < 1.0:
				continue
			k.paint(piece[2], 0.25)
			var ns := maxi(2, int((piece[1] - piece[0]) / 40.0))
			for upper: bool in [true, false]:
				_skin(k, foil, piece[0], piece[1], all, face, upper, ns, 24)
			k.paint(GAP, 0.7)
			_face(k, foil, piece[0], piece[1], face, 0.05, ns)
		# The ends of the cut-out.
		k.paint(GELCOAT, 0.25)
		_wall(k, foil, ail0, HINGE - FACE / float(foil.chord.call(ail0)), 1.0, ail0 - 20.0, 8)
		k.paint(TRIM, 0.25)
		_wall(k, foil, ail1, HINGE - FACE / float(foil.chord.call(ail1)), 1.0, ail1 + 10.0, 8)
	# The tip, full chord and rounded, blue, and its end.
	k.paint(TRIM, 0.25)
	var tip_from := ail1 if not aileron.is_empty() else round_from
	for upper: bool in [true, false]:
		_skin(k, foil, tip_from, tip, all, full, upper, 10, 26)
	_face(k, foil, tip_from, tip, full, 0.05, 10)
	_wall(k, foil, tip, 0.0, 1.0, tip - 5.0, 20)

	# A rubber skid under the tip, where the sim's tip point is.
	var skid_s := tip - 22.0
	var skid_x := 0.42
	var under := foil.point(skid_s, skid_x, false)
	var down := -foil.normal
	k.paint(RUBBER, 0.8)
	k.at = Transform3D(Basis(foil.span_dir.normalized(), -down, foil.span_dir.normalized().cross(-down)), under + down * 1.0)
	k.box(Vector3(26.0, 5.0, 9.0), 3.0, 1.2)
	k.at = Transform3D.IDENTITY

	# Servo hatches under the wing: the aileron's and the airbrake's.
	for hatch: Array in [[0.5 * (ail0 + ail1) - 120.0, 0.52, Vector2(46.0, 26.0)], [0.5 * (b0 + b1) + 40.0, 0.40, Vector2(40.0, 24.0)]]:
		var sd := foil.span_dir.normalized()
		var along := foil.point(hatch[0], hatch[1] + 0.02, false) - foil.point(hatch[0], hatch[1] - 0.02, false)
		var n := sd.cross(along).normalized()
		if n.dot(foil.normal) > 0.0:
			n = -n
		k.at = Transform3D(Basis(sd, n, sd.cross(n)), foil.point(hatch[0], hatch[1], false) + n * 0.15)
		k.paint(HATCH, 0.35)
		k.box(Vector3(hatch[2].x, 0.9, hatch[2].y), 3.0, 0.3)
		k.paint(GAP, 0.6)
		k.box(Vector3(hatch[2].x + 1.6, 0.45, hatch[2].y + 1.6), 3.4, 0.0)
		k.at = Transform3D.IDENTITY

	# Under the right wing the competition number, its top towards the
	# leading edge: read from below with the nose up, so from the tip in.
	if side > 0.0:
		var middle_s := 0.5 * (ail0 + b1) if not aileron.is_empty() else 0.5 * tip
		var c_mid: float = foil.chord.call(middle_s)
		var size := 0.42 * c_mid
		var wide := _text_width(NUMBER) * size
		var start_s := middle_s + 0.5 * wide
		var map := func(u: float, v: float) -> Vector3:
			var s := start_s - u
			var x := 0.5 + (0.5 * size - v) / float(foil.chord.call(s))
			var lower := foil.point(s, x, false)
			return lower + (lower - foil.point(s, x, true)).normalized() * 0.35
		k.paint(LETTERS, 0.35)
		_text(k, NUMBER, size, 0.13 * size, map, foil.mid(middle_s, 0.5), -foil.normal)

	# The aileron, painted blue out of `trim_from`.
	if not aileron.is_empty():
		var a0 := ail0 + END_GAP
		var a1 := ail1 - END_GAP
		var made := _flap(foil, a0, a1, hinge, trim_from, aileron, false)
		surfaces.append(made)
		counts["aileron"] = made["triangles"]

	# The airbrake: a cap flush with the top, two blades under it.
	if not brake.is_empty():
		var p0 := foil.point(b0, BRAKE_AT, true)
		var p1 := foil.point(b1, BRAKE_AT, true)
		var along := (p1 - p0).normalized()
		if along.x < 0.0:
			along = -along
		var bm := 0.5 * (b0 + b1)
		var surface_up := (foil.point(bm, BRAKE_AT + 0.01, true) - foil.point(bm, BRAKE_AT - 0.01, true)).cross(foil.span_dir).normalized()
		if surface_up.dot(foil.normal) < 0.0:
			surface_up = -surface_up
		var up := (surface_up - along * surface_up.dot(along)).normalized()
		var frame := Transform3D(Basis(along, up, along.cross(up)), 0.5 * (p0 + p1))
		var bk := Kit.new()
		var local := frame.affine_inverse()
		# The cap: the slot's own outline.
		var outline := PackedVector2Array()
		for corner: Vector2 in [Vector2(b0, BRAKE_AT - 0.5 * BRAKE_CAP), Vector2(b1, BRAKE_AT - 0.5 * BRAKE_CAP), Vector2(b1, BRAKE_AT + 0.5 * BRAKE_CAP), Vector2(b0, BRAKE_AT + 0.5 * BRAKE_CAP)]:
			var q := local * foil.point(corner.x, corner.y, true)
			outline.append(Vector2(q.x, q.z))
		bk.paint(GELCOAT, 0.25)
		bk.extrude(Kit.grown(outline, -0.25), -CAP_DEPTH, 0.35, 0.25)
		var length := absf(outline[1].x - outline[0].x) - 6.0
		# The blades, standing on edge: a row of holes in each.
		bk.paint(BLADE, 0.35, 0.85)
		for z: float in [-1.9, 1.9]:
			bk.at = Transform3D(Basis(Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, -1, 0)), Vector3(0.0, 0.0, z - 0.4))
			var plate := Kit.rounded_rect(Vector2(0.0, CAP_DEPTH + 0.5 * BRAKE_HEIGHT), Vector2(length, BRAKE_HEIGHT), 1.5)
			var holes: Array = []
			for h in 9:
				holes.append(Kit.circle(Vector2(-0.5 * length + 18.0 + h * (length - 36.0) / 8.0, 7.5), 2.6, 10))
			bk.extrude(plate, 0.0, 0.8, 0.0, holes)
		# The rocker that works them, between the blades at each end.
		bk.at = Transform3D.IDENTITY
		bk.paint(METAL, 0.4, 0.8)
		for x: float in [-0.5 * length + 10.0, 0.5 * length - 10.0]:
			bk.place(Vector3(x, -CAP_DEPTH - 0.5 * BRAKE_HEIGHT, 0.0))
			bk.box(Vector3(5.0, BRAKE_HEIGHT - 2.0, 3.0), 0.6)
		var made_frame := frame
		made_frame.origin *= 0.001
		brakes.append({
			"mesh": bk.mesh(),
			"frame": made_frame,
			"channel": int(brake["airbrake"]),
			"in": 0.0,
			"rise": BRAKE_RISE * 0.001,
			"triangles": bk.triangles(),
		})
		counts["airbrake"] = bk.triangles()
		# How much room the closed brake has under it: printed by the preview.
		var lowest := 1.0e9
		for s: float in [b0 + 3.0, bm, b1 - 3.0]:
			var top := foil.point(s, BRAKE_AT, true)
			var bottom := foil.point(s, BRAKE_AT, false)
			lowest = minf(lowest, top.distance_to(bottom) - (CAP_DEPTH + BRAKE_HEIGHT))
		counts["brake_room_mm"] = lowest


# The tail.

## The stabiliser through the fin's root and the two elevator halves, from
## the sim's two tailplane panels.
static func _tailplane(k: Kit, pieces: Array, surfaces: Array, counts: Dictionary) -> void:
	for piece: Dictionary in pieces:
		var at: Vector3 = (piece["at"] as Vector3) * 1000.0
		var side := signf(at.x)
		var span := float(piece["span"]) * 1000.0
		var chord := float(piece["chord"]) * 1000.0
		var set_at := float(piece["incidence"])
		var inner := absf(at.x) - 0.5 * span
		var outer := absf(at.x) + 0.5 * span
		# The hinge line, straight across, where the sim's is; the chord
		# tapered about it, keeping the mean.
		var hinge_z := at.z - 0.25 * chord + HINGE * chord
		var behind := (1.0 - HINGE) * chord
		var root_fixed := HINGE * chord * 1.32
		var tip_fixed := HINGE * chord * 0.73
		var fixed := func(s: float) -> float: return lerpf(root_fixed, tip_fixed, clampf(s / outer, 0.0, 1.0))
		var round_from := outer - 24.0
		var shrink := func(s: float) -> float:
			var q := clampf((s - round_from) / (outer - round_from), 0.0, 1.0)
			return sqrt(1.0 - 0.88 * q * q)
		var foil := Foil.new()
		var hinge_y := at.y - (hinge_z - at.z) * sin(set_at)
		foil.origin = Vector3(0.0, hinge_y, hinge_z)
		foil.span_dir = Vector3(side, 0.0, 0.0)
		# (As the wing's: nothing the foil keeps holds the foil.)
		var tail_chord := func(s: float) -> float: return (float(fixed.call(s)) + behind) * float(shrink.call(s))
		var tail_le := func(s: float) -> float: return -float(fixed.call(s)) + 0.35 * (float(fixed.call(s)) + behind) * (1.0 - float(shrink.call(s)))
		foil.chord = tail_chord
		foil.le = tail_le
		foil.twist = func(_s: float) -> float: return set_at
		foil.pivot = func(s: float) -> float: return -float(tail_le.call(s)) / float(tail_chord.call(s))
		foil.thick = func(_s: float) -> float: return 0.09
		var all := func(_s: float) -> float: return 0.0
		var full := func(_s: float) -> float: return 1.0
		var hinge := func(s: float) -> float: return float(fixed.call(s)) / float(foil.chord.call(s))
		var face := func(s: float) -> float: return (float(fixed.call(s)) - FACE) / float(foil.chord.call(s))
		var e0 := inner + END_GAP
		var e1 := minf(outer - 28.0, round_from - 4.0)
		var trim_from := outer - 40.0
		# Full chord between the elevators, over the boom.
		k.paint(GELCOAT, 0.25)
		for upper: bool in [true, false]:
			_skin(k, foil, 0.0, inner, all, full, upper, 2, 16)
			_skin(k, foil, inner, trim_from, all, face, upper, 5, 16)
		_face(k, foil, 0.0, inner, full, 0.05, 2)
		_wall(k, foil, inner, float(face.call(inner)), 1.0, inner - 5.0, 6)
		k.paint(GAP, 0.7)
		_face(k, foil, inner, trim_from, face, 0.05, 5)
		k.paint(TRIM, 0.25)
		for upper: bool in [true, false]:
			_skin(k, foil, trim_from, e1 + END_GAP, all, face, upper, 2, 16)
			_skin(k, foil, e1 + END_GAP, outer, all, full, upper, 6, 16)
		k.paint(GAP, 0.7)
		_face(k, foil, trim_from, e1 + END_GAP, face, 0.05, 2)
		k.paint(TRIM, 0.25)
		_face(k, foil, e1 + END_GAP, outer, full, 0.05, 6)
		_wall(k, foil, e1 + END_GAP, float(face.call(e1 + END_GAP)), 1.0, e1 + END_GAP + 5.0, 6)
		_wall(k, foil, outer, 0.0, 1.0, outer - 3.0, 12)
		var made := _flap(foil, e0, e1, hinge, trim_from, piece, false)
		surfaces.append(made)
		counts["elevator"] = made["triangles"]


## The fin with its rudder, from the sim's fin panel: the leading edge
## swept, the hinge line upright where the sim's is.
static func _fin(k: Kit, panel: Dictionary, surfaces: Array, counts: Dictionary) -> void:
	var at: Vector3 = (panel["at"] as Vector3) * 1000.0
	var height := float(panel["span"]) * 1000.0
	var chord := float(panel["chord"]) * 1000.0
	var base := at.y - 0.5 * height
	var hinge_z := at.z - 0.25 * chord + HINGE * chord
	var behind := (1.0 - HINGE) * chord
	# Fixed part 1.35 times the mean at the root, 0.65 at the top; the
	# rudder 1.25 and 0.72.
	var fixed := func(s: float) -> float: return HINGE * chord * lerpf(1.35, 0.65, s / height)
	var rudder := func(s: float) -> float: return behind * lerpf(1.25, 0.72, s / height)
	var top := height
	var round_from := height - 14.0
	var foil := Foil.new()
	foil.origin = Vector3(0.0, base, hinge_z)
	foil.span_dir = Vector3.UP
	foil.normal = Vector3.RIGHT
	foil.chord = func(s: float) -> float: return float(fixed.call(s)) + float(rudder.call(s))
	foil.le = func(s: float) -> float: return -float(fixed.call(s))
	foil.twist = func(_s: float) -> float: return 0.0
	foil.pivot = func(_s: float) -> float: return 0.0
	foil.thick = func(_s: float) -> float: return 0.10
	var all := func(_s: float) -> float: return 0.0
	var face := func(s: float) -> float: return (float(fixed.call(s)) - FACE) / float(foil.chord.call(s))
	var hinge := func(s: float) -> float: return float(fixed.call(s)) / float(foil.chord.call(s))
	var trim_from := height - 38.0
	var root := -10.0
	k.paint(GELCOAT, 0.25)
	for upper: bool in [true, false]:
		_skin(k, foil, root, trim_from, all, face, upper, 6, 22)
	k.paint(GAP, 0.7)
	_face(k, foil, root, top, face, 0.05, 8)
	k.paint(TRIM, 0.25)
	for upper: bool in [true, false]:
		_skin(k, foil, trim_from, top, all, face, upper, 3, 22)
	# A rounded cap on top.
	var cap := func(u: float, t: float) -> Vector3:
		var x: float = float(face.call(top)) * (1.0 - cos(u * 0.5 * PI))
		var lower := foil.point(top, x, false)
		var upper := foil.point(top, x, true)
		var middle := 0.5 * (lower + upper)
		var half := 0.5 * (upper - lower)
		return middle + half * cos(t) + Vector3.UP * half.length() * sin(t) * 1.2
	_patch(k, cap, 0.0, 1.0, 22, 0.0, PI, 8, foil.mid(top - 10.0, 0.3))
	_wall(k, foil, root, 0.0, float(face.call(root)), root + 10.0, 12)
	# The total-energy probe, forward from near the top of the fin.
	var probe_base := foil.point(top - 30.0, 0.02, true) - Vector3.RIGHT * foil.point(top - 30.0, 0.02, true).x
	k.paint(LETTERS, 0.4, 0.3)
	k.wire(Kit.smooth(PackedVector3Array([probe_base + Vector3(0, 0, 8), probe_base + Vector3(0.0, 2.0, -20.0), probe_base + Vector3(0.0, 6.0, -46.0), probe_base + Vector3(0.0, 6.0, -60.0)]), 4), 1.1, 6)
	# The rudder, from under the boom to the top, painted blue at the top.
	var made := _flap(foil, -46.0, top - 1.0, hinge, trim_from, panel, true)
	surfaces.append(made)
	counts["rudder"] = made["triangles"]


# The fuselage.

## A point of the fuselage's skin: `theta` round the section from the right
## side's widest line, counter-clockwise seen from behind, at `z`.
static func _hull(theta: float, z: float) -> Vector3:
	# The section's four measures at `z` are read off the tables once: a
	# sheet asks for a whole ring of points there, several times over, and
	# the tables were most of what building the glider cost.
	var lines: Variant = _hull_lines.get(z)
	if lines == null:
		lines = [Kit.table(TOP, z), Kit.table(BOTTOM, z), Kit.table(HALF_WIDE, z), Kit.table(WIDEST, z)]
		_hull_lines[z] = lines
	var top: float = lines[0]
	var bottom: float = lines[1]
	var wide: float = lines[2]
	var middle: float = lines[3]
	var c := cos(theta)
	var s := sin(theta)
	var n := 2.25 if s > 0.0 else 2.4
	var x := wide * signf(c) * pow(absf(c), 2.0 / n)
	var y := middle + (top - middle if s > 0.0 else middle - bottom) * signf(s) * pow(absf(s), 2.0 / n)
	return Vector3(x, y, z)


## The fuselage's lines at the stations asked for so far (`_hull`), kept
## while one glider is built.
static var _hull_lines := {}


static func _hull_middle(z: float) -> Vector3:
	return Vector3(0.0, Kit.table(WIDEST, z), z)


## The fuselage's shell, the canopy over the cockpit, the wheels, the skids
## and the tow release.
static func _fuselage(k: Kit, clear: Kit, contacts: PackedVector3Array, shape: Dictionary) -> void:
	var hull := func(theta: float, z: float) -> Vector3: return _hull(theta, z)
	var sill := deg_to_rad(SILL)
	var wheel_at := Vector3(0.0, 0.0, -60.0)
	var nose_skid := Vector3(0.0, -85.0, -300.0)
	var tail_wheel := Vector3(0.0, -55.0, 1020.0)
	var radius := float(shape["radius"]) * 1000.0
	# The sim's points: the lowest pair under the belly is the wheel's, the
	# one under the nose the skid's, the one under the tail the tail wheel's.
	var lowest := 1.0e9
	for point in contacts:
		var p := point * 1000.0
		if absf(p.x) < 60.0 and p.y < lowest - 0.1:
			lowest = p.y
			wheel_at = Vector3(0.0, p.y - radius, p.z)
		if absf(p.x) < 1.0 and p.z < -150.0 and p.z > -450.0 and p.y < -40.0:
			nose_skid = Vector3(0.0, p.y - radius, p.z)
		if absf(p.x) < 1.0 and p.z > 700.0 and p.y < 0.0:
			tail_wheel = Vector3(0.0, p.y - radius, p.z)
	var well := deg_to_rad(15.0)
	var wheel_from := wheel_at.z - 42.0
	var wheel_to := wheel_at.z + 42.0

	# The nose, blue, all round.
	k.paint(TRIM, 0.25)
	_patch(k, hull, 0.0, TAU, 56, NOSE_Z, NOSE_TRIM, 10, _hull_middle(NOSE_TRIM))
	k.paint(GELCOAT, 0.25)
	# Below the sills, nose to tail, with the wheel's well.
	var lower: Array = [[NOSE_TRIM, wheel_from, PI - sill, TAU + sill, 30], [wheel_to, TAIL_Z, PI - sill, TAU + sill, 120],
		[wheel_from, wheel_to, PI - sill, 1.5 * PI - well, 4], [wheel_from, wheel_to, 1.5 * PI + well, TAU + sill, 4]]
	for part: Array in lower:
		var cols := int(36 * (part[3] - part[2]) / (PI + 2.0 * sill))
		_patch(k, hull, part[2], part[3], maxi(cols, 6), part[0], part[1], part[4], _hull_middle(0.5 * (part[0] + part[1])))
	k.paint(GAP, 0.8)
	_patch(k, hull, 1.5 * PI - well, 1.5 * PI + well, 4, wheel_from, wheel_to, 4, _hull_middle(wheel_at.z))
	# Above them, ahead of the canopy and behind it.
	k.paint(GELCOAT, 0.25)
	_patch(k, hull, sill, PI - sill, 20, NOSE_TRIM, CANOPY_FROM, 8, _hull_middle(0.5 * (NOSE_TRIM + CANOPY_FROM)))
	_patch(k, hull, sill, PI - sill, 20, CANOPY_TO, TAIL_Z, 110, _hull_middle(400.0))
	# The rudder post: the boom's end.
	var post := func(theta: float, t: float) -> Vector3: return _hull_middle(TAIL_Z).lerp(_hull(theta, TAIL_Z), t)
	_patch(k, post, 0.0, TAU, 24, 0.0, 1.0, 2, _hull_middle(TAIL_Z - 10.0))

	# The canopy, of the fuselage's own line, and its frame seen through it.
	_patch(clear, hull, sill, PI - sill, 28, CANOPY_FROM, CANOPY_TO, 36, _hull_middle(-280.0))
	var inset := func(theta: float, z: float) -> Vector3:
		var p := _hull(theta, z)
		var m := _hull_middle(z)
		return p - (p - m).normalized() * 0.8
	k.paint(FRAME, 0.5)
	var band := deg_to_rad(5.0)
	_patch(k, inset, sill, sill + band, 1, CANOPY_FROM, CANOPY_TO, 36, _hull_middle(-280.0))
	_patch(k, inset, PI - sill - band, PI - sill, 1, CANOPY_FROM, CANOPY_TO, 36, _hull_middle(-280.0))
	_patch(k, inset, sill, PI - sill, 24, CANOPY_FROM, CANOPY_FROM + 9.0, 1, _hull_middle(-280.0))
	_patch(k, inset, sill, PI - sill, 24, CANOPY_TO - 7.0, CANOPY_TO, 1, _hull_middle(-280.0))

	# The main wheel, half in its well.
	k.place(Vector3(0.0, wheel_at.y + WHEEL.x, wheel_at.z), Vector3.RIGHT)
	k.paint(TYRE, 0.85)
	var w := 0.5 * WHEEL.y
	k.lathe(PackedVector2Array([Vector2(WHEEL.x - 11.0, -w), Vector2(WHEEL.x - 4.0, -w), Vector2(WHEEL.x - 0.5, -w + 3.0), Vector2(WHEEL.x, 0.0),
		Vector2(WHEEL.x - 0.5, w - 3.0), Vector2(WHEEL.x - 4.0, w), Vector2(WHEEL.x - 11.0, w)]), 40, true, false)
	k.paint(HUB, 0.35, 0.85)
	k.lathe(PackedVector2Array([Vector2(0.0, -w + 1.5), Vector2(WHEEL.x - 11.0, -w + 1.5), Vector2(WHEEL.x - 11.0, w - 1.5), Vector2(0.0, w - 1.5)]), 28)
	k.lathe(PackedVector2Array([Vector2(0.0, -w - 1.0), Vector2(4.0, -w - 1.0), Vector2(4.0, w + 1.0), Vector2(0.0, w + 1.0)]), 12)
	k.at = Transform3D.IDENTITY

	# The nose skid: a rubber strip under the nose, its lowest at the sim's
	# point.
	k.paint(RUBBER, 0.85)
	var skid := PackedVector3Array()
	for dz: float in [-95.0, -60.0, -25.0, 0.0, 25.0, 60.0, 90.0]:
		var belly := _hull(1.5 * PI, nose_skid.z + dz).y
		var drop := (nose_skid.y + 2.5) - belly
		skid.append(Vector3(0.0, belly + drop * (1.0 - pow(absf(dz) / 100.0, 2.0)), nose_skid.z + dz))
	k.sweep(Kit.smooth(skid, 4), Kit.rounded_rect(Vector2.ZERO, Vector2(5.0, 14.0), 2.4, 2), Vector3.RIGHT)

	# The tail wheel in its skeg under the fin.
	var skeg := PackedVector2Array([Vector2(925.0, 6.0), Vector2(TAIL_Z - 1.0, 6.0), Vector2(TAIL_Z - 1.0, 28.0), Vector2(tail_wheel.z + 32.0, -tail_wheel.y - 14.0),
		Vector2(tail_wheel.z - 22.0, -tail_wheel.y - 12.0), Vector2(955.0, 22.0)])
	k.paint(GELCOAT, 0.25)
	k.at = Transform3D(Basis(Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, -1, 0)), Vector3.ZERO)
	k.extrude(skeg, -5.0, 5.0, 1.8)
	k.place(Vector3(0.0, tail_wheel.y + TAIL_WHEEL.x, tail_wheel.z), Vector3.RIGHT)
	k.paint(TYRE, 0.85)
	var tw := 0.5 * TAIL_WHEEL.y
	k.lathe(PackedVector2Array([Vector2(TAIL_WHEEL.x - 4.0, -tw), Vector2(TAIL_WHEEL.x - 1.5, -tw), Vector2(TAIL_WHEEL.x, 0.0), Vector2(TAIL_WHEEL.x - 1.5, tw), Vector2(TAIL_WHEEL.x - 4.0, tw)]), 24, true, false)
	k.paint(HUB, 0.35, 0.85)
	k.lathe(PackedVector2Array([Vector2(0.0, -tw - 1.0), Vector2(TAIL_WHEEL.x - 4.0, -tw - 1.0), Vector2(TAIL_WHEEL.x - 4.0, tw + 1.0), Vector2(0.0, tw + 1.0)]), 16)
	k.at = Transform3D.IDENTITY

	# The tow release in the very nose, where the sim's hook is: a ring
	# round the hole the line's ring goes into.
	var hook := Vector3(0.0, -20.0, -540.0)
	if shape.has("tow_hook"):
		hook = (shape["tow_hook"] as Vector3) * 1000.0
	var tip_z := NOSE_Z
	k.place(Vector3(hook.x, hook.y, tip_z + 6.0), Vector3.FORWARD)
	k.paint(METAL, 0.3, 0.9)
	k.lathe(PackedVector2Array([Vector2(2.4, -2.0), Vector2(5.2, -2.0), Vector2(5.2, 4.5), Vector2(4.4, 6.6), Vector2(2.4, 6.6)]), 20)
	k.paint(GAP, 0.9)
	k.lathe(PackedVector2Array([Vector2(0.0, -2.0), Vector2(2.4, -2.0), Vector2(2.4, 5.0), Vector2(0.0, 5.0)]), 12)
	k.at = Transform3D.IDENTITY

	# The video antenna on the boom behind the wing.
	var mast := _hull(0.5 * PI, 300.0)
	k.place(mast)
	k.paint(ANTENNA, 0.5)
	k.lathe(PackedVector2Array([Vector2(0.0, -1.0), Vector2(4.0, -1.0), Vector2(4.0, 2.0), Vector2(1.6, 4.0), Vector2(1.6, 22.0), Vector2(3.6, 25.0), Vector2(3.6, 34.0), Vector2(0.0, 36.0)]), 12)
	k.at = Transform3D.IDENTITY


## Under the canopy: the tub, the coaming and the panel with its dials, the
## pilot, the stick, and the FPV camera on the coaming. Returns where the
## camera's lens looks out from.
static func _cockpit(k: Kit) -> Vector3:
	var sill := deg_to_rad(SILL)
	var floor_y := -44.0
	var hull := func(theta: float, z: float) -> Vector3: return _hull(theta, z)
	# Points across the cockpit from the right sill (u 0) to the left (u 1).
	var outer := func(u: float, z: float) -> Vector3: return _hull(lerpf(sill, PI - sill, u), z)
	var coaming := func(u: float, z: float) -> Vector3:
		var p := _hull(lerpf(sill, PI - sill, u), z)
		var edge := _hull(sill, z).y
		return Vector3(p.x * 0.985, edge + (p.y - edge) * 0.5, z)
	var tub := func(u: float, z: float) -> Vector3:
		var edge := _hull(sill, z)
		var inner := edge.x - 3.0
		if u < 0.05:
			return Vector3(lerpf(edge.x, inner, u / 0.05), edge.y, z)
		if u > 0.95:
			return Vector3(lerpf(-inner, -edge.x, (u - 0.95) / 0.05), edge.y, z)
		var phi := PI * (u - 0.05) / 0.9
		return Vector3(inner * cos(phi), edge.y - (edge.y - floor_y) * pow(sin(phi), 0.6), z)
	var inside := Vector3(0.0, -60.0, -250.0)
	k.paint(COAMING, 0.85)
	_patch(k, coaming, 0.0, 1.0, 20, CANOPY_FROM, PANEL_AT, 8, inside)
	var front := func(u: float, t: float) -> Vector3: return (outer.call(u, CANOPY_FROM) as Vector3).lerp(coaming.call(u, CANOPY_FROM), t)
	_patch(k, front, 0.0, 1.0, 20, 0.0, 1.0, 1, Vector3(0.0, -60.0, CANOPY_FROM - 30.0))
	k.paint(PANEL, 0.7)
	var panel := func(u: float, t: float) -> Vector3: return (coaming.call(u, PANEL_AT) as Vector3).lerp(tub.call(u, PANEL_AT), t)
	_patch(k, panel, 0.0, 1.0, 20, 0.0, 1.0, 2, Vector3(0.0, -60.0, PANEL_AT - 30.0))
	k.paint(INTERIOR, 0.8)
	_patch(k, tub, 0.0, 1.0, 24, PANEL_AT, CANOPY_TO, 24, Vector3(0.0, -90.0, -250.0))
	var rear := func(u: float, t: float) -> Vector3: return (tub.call(u, CANOPY_TO) as Vector3).lerp(outer.call(u, CANOPY_TO), t)
	_patch(k, rear, 0.0, 1.0, 20, 0.0, 1.0, 2, Vector3(0.0, -60.0, CANOPY_TO + 30.0))

	# The dials on the panel, facing the pilot.
	var dials := [Vector3(-17.0, 10.0, 0.0), Vector3(0.0, 13.0, 0.0), Vector3(17.0, 10.0, 0.0), Vector3(-9.0, -4.0, 0.0), Vector3(9.0, -4.0, 0.0)]
	for d: Vector3 in dials:
		var at := Vector3(d.x, d.y, PANEL_AT + 0.6)
		k.place(at, Vector3.BACK)
		k.paint(DIAL_RIM, 0.3, 0.8)
		k.lathe(PackedVector2Array([Vector2(4.2, -0.6), Vector2(5.4, -0.6), Vector2(5.4, 0.9), Vector2(4.2, 0.9)]), 16)
		k.paint(DIAL, 0.3)
		k.lathe(PackedVector2Array([Vector2(0.0, -0.6), Vector2(4.2, -0.6), Vector2(4.2, 0.4), Vector2(0.0, 0.4)]), 16)
		k.paint(NEEDLE, 0.4)
		k.at = Transform3D(Basis(Vector3.BACK, 0.6 * d.x / 17.0), at + Vector3(0.0, 0.0, 0.5))
		k.box(Vector3(0.7, 3.4, 0.3), 0.0, 0.0)
	k.at = Transform3D.IDENTITY

	# The pilot: lying back, his head under the canopy's highest point.
	var hip := Vector3(0.0, -30.0, -272.0)
	var shoulder := Vector3(0.0, 18.0, -200.0)
	var head := Vector3(0.0, 45.0, -186.0)
	k.paint(SHIRT, 0.8)
	_body(k, hip, shoulder + (shoulder - hip).normalized() * 6.0, [[0.0, 24.0], [0.5, 28.0], [0.85, 33.0], [1.0, 18.0]], [[0.0, 15.0], [0.5, 16.0], [0.85, 15.0], [1.0, 9.0]])
	k.paint(SKIN, 0.6)
	_body(k, shoulder, head + Vector3(0.0, -10.0, 0.0), [[0.0, 7.0], [1.0, 6.5]], [[0.0, 7.0], [1.0, 6.5]])
	_body(k, head + Vector3(0.0, -18.0, -2.0), head + Vector3(0.0, 17.0, 0.0), [[0.0, 3.0], [0.15, 11.0], [0.5, 15.0], [0.8, 13.0], [1.0, 3.0]],
		[[0.0, 3.0], [0.15, 13.0], [0.5, 17.0], [0.8, 15.0], [1.0, 3.0]])
	k.paint(HAT, 0.6)
	_body(k, head + Vector3(0.0, 4.0, 0.5), head + Vector3(0.0, 19.0, 0.5), [[0.0, 15.6], [0.5, 14.0], [1.0, 2.0]], [[0.0, 17.6], [0.5, 15.5], [1.0, 2.0]])
	k.place(head + Vector3(0.0, 4.5, -15.0), Vector3(0.0, 1.0, 0.2))
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(13.0, 0.0), Vector2(13.0, 1.0), Vector2(0.0, 1.0)]), 16)
	k.paint(HEADSET, 0.3, 0.4)
	k.place(head + Vector3(0.0, 2.0, -16.0))
	k.box(Vector3(22.0, 4.5, 2.0), 0.8, 0.3)
	for x: float in [-1.0, 1.0]:
		k.place(head + Vector3(14.5 * x, -1.0, 1.0), Vector3(x, 0.0, 0.0))
		k.lathe(PackedVector2Array([Vector2(0.0, -2.0), Vector2(5.5, -2.0), Vector2(5.0, 2.0), Vector2(0.0, 2.5)]), 12)
	k.at = Transform3D.IDENTITY
	k.wire(Kit.smooth(PackedVector3Array([head + Vector3(-15.0, -1.0, 1.0), head + Vector3(-11.0, 14.0, 1.0), head + Vector3(0.0, 19.5, 1.0), head + Vector3(11.0, 14.0, 1.0), head + Vector3(15.0, -1.0, 1.0)]), 3), 1.3, 6)
	# Arms to the stick, legs to the pedals under the panel.
	var stick := Vector3(0.0, -6.0, -282.0)
	for x: float in [-1.0, 1.0]:
		k.paint(SHIRT, 0.8)
		k.wire(Kit.smooth(PackedVector3Array([shoulder + Vector3(27.0 * x, -4.0, 0.0), Vector3(29.0 * x, -14.0, -228.0), Vector3(15.0 * x, -12.0, -262.0)]), 4), 6.5, 10)
		k.paint(SKIN, 0.6)
		k.wire(Kit.smooth(PackedVector3Array([Vector3(15.0 * x, -12.0, -262.0), Vector3(5.0 * x, -6.0, -278.0), stick + Vector3(2.0 * x, 0.0, 0.0)]), 3), 4.5, 8)
		k.paint(TROUSERS, 0.8)
		k.wire(Kit.smooth(PackedVector3Array([hip + Vector3(13.0 * x, 0.0, -5.0), Vector3(13.0 * x, -14.0, -320.0), Vector3(12.0 * x, -30.0, -400.0)]), 4), 9.0, 10)
	k.paint(LETTERS, 0.5, 0.2)
	k.wire(PackedVector3Array([Vector3(0.0, floor_y + 2.0, -286.0), stick]), 1.6, 6)
	k.place(stick + Vector3(0.0, 2.0, 0.0))
	k.lathe(PackedVector2Array([Vector2(0.0, -4.0), Vector2(3.0, -4.0), Vector2(3.0, 6.0), Vector2(0.0, 7.5)]), 10)
	k.at = Transform3D.IDENTITY

	# The FPV camera: a nano camera on the coaming, looking ahead through
	# the canopy, its lead down behind the panel.
	var seat := coaming.call(0.5, PANEL_AT - 14.0) as Vector3
	var body_at := seat + Vector3(0.0, 5.8, 0.0)
	k.place(body_at)
	k.paint(CAMERA, 0.4, 0.3)
	k.box(Vector3(11.0, 11.0, 11.0), 1.5, 0.4)
	var lens := body_at + Vector3(0.0, 0.0, -5.5)
	k.place(lens, Vector3.FORWARD)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(4.6, 0.0), Vector2(4.6, 4.0), Vector2(3.8, 5.0), Vector2(0.0, 5.0)]), 18)
	k.paint(GLASS, 0.05, 0.6)
	k.lathe(PackedVector2Array([Vector2(0.0, 4.9), Vector2(3.2, 4.9), Vector2(2.4, 5.6), Vector2(0.0, 5.9)]), 14, true, false)
	k.at = Transform3D.IDENTITY
	k.paint(LETTERS, 0.6)
	k.wire(Kit.smooth(PackedVector3Array([body_at + Vector3(0.0, -2.0, 5.5), body_at + Vector3(0.0, -6.0, 10.0), Vector3(0.0, seat.y - 12.0, PANEL_AT + 4.0)]), 3), 0.9, 5)
	return lens + Vector3(0.0, 0.0, -7.0)


## A round body from `a` to `b` (a torso, a neck, a head): `widths` and
## `depths` are tables over the share of the way.
static func _body(k: Kit, a: Vector3, b: Vector3, widths: Array, depths: Array) -> void:
	var along := (b - a).normalized()
	var across := Vector3.RIGHT
	var deep := along.cross(across).normalized()
	var f := func(theta: float, t: float) -> Vector3:
		var centre := a.lerp(b, t)
		return centre + across * Kit.table(widths, t) * cos(theta) + deep * Kit.table(depths, t) * sin(theta)
	_patch(k, f, 0.0, TAU, 16, 0.0, 1.0, 10, 0.5 * (a + b))


## The competition number on both sides of the fin with the registration
## under it. (The number under the right wing is drawn with the wing.)
static func _letters(k: Kit, fin: Dictionary) -> void:
	k.paint(LETTERS, 0.35)
	var at: Vector3 = (fin["at"] as Vector3) * 1000.0
	var height := float(fin["span"]) * 1000.0
	var chord := float(fin["chord"]) * 1000.0
	var base := at.y - 0.5 * height
	var hinge_z := at.z - 0.25 * chord + HINGE * chord
	var le_at := func(y: float) -> float: return hinge_z - HINGE * chord * lerpf(1.35, 0.65, (y - base) / height)
	# The fin's side at height y and z: its section is 10 % thick.
	var fin_side := func(side: float, y: float, z: float) -> Vector3:
		var c := HINGE * chord * lerpf(1.35, 0.65, (y - base) / height) + (1.0 - HINGE) * chord * lerpf(1.25, 0.72, (y - base) / height)
		var x := clampf((z - float(le_at.call(y))) / c, 0.0, 1.0)
		var half := 5.0 * 0.10 * (0.2969 * sqrt(x) - 0.1260 * x - 0.3516 * x * x + 0.2843 * x * x * x - 0.1015 * x * x * x * x) * c
		return Vector3(side * (half + 0.35), y, z)
	for side: float in [-1.0, 1.0]:
		# Read towards the nose on the right side, towards the tail on the
		# left.
		var big := 46.0
		var reg := 11.0
		for line: Array in [[NUMBER, base + 82.0, big, 6.5], [REGISTRATION, base + 56.0, reg, 1.8]]:
			var text: String = line[0]
			var size: float = line[2]
			var wide := _text_width(text) * size
			var middle_z := float(le_at.call(line[1] + 0.5 * size)) + 0.42 * (hinge_z - float(le_at.call(line[1] + 0.5 * size)))
			var start := middle_z + side * 0.5 * wide
			var y0: float = line[1]
			var map := func(u: float, v: float) -> Vector3: return fin_side.call(side, y0 + v, start - side * u)
			_text(k, text, size, line[3], map, Vector3(0.0, y0, middle_z), Vector3(side, 0.0, 0.0))


static func _text_width(text: String) -> float:
	return 0.82 * text.length() - 0.22


## `text` in strokes `stroke` wide, `size` high, laid on a surface by
## `map(u, v)` (u along the line, v up the letters, mm), facing away from
## `inside`.
static func _text(k: Kit, text: String, size: float, stroke: float, map: Callable, inside: Vector3, facing: Vector3) -> void:
	for i in text.length():
		var glyph: Array = GLYPHS.get(text[i], [])
		var x0 := 0.82 * i * size
		for line: Array in glyph:
			var points: Array[Vector2] = []
			for p: Array in line:
				points.append(Vector2(x0 + p[0] * size, p[1] * size))
			for j in points.size() - 1:
				var a := points[j]
				var b := points[j + 1]
				var side := (b - a).normalized().orthogonal()
				var f := func(t: float, w: float) -> Vector3:
					var q := a.lerp(b, t) + side * stroke * (w - 0.5)
					return map.call(q.x, q.y)
				_patch(k, f, 0.0, 1.0, maxi(1, int((b - a).length() / (2.0 * stroke))), 0.0, 1.0, 1, inside, facing)
			# Round where the strokes meet and end.
			for p in points:
				var g := func(theta: float, r: float) -> Vector3:
					var q := p + Vector2.from_angle(theta) * 0.5 * stroke * r
					return map.call(q.x, q.y)
				_patch(k, g, 0.0, TAU, 10, 0.0, 1.0, 1, inside, facing)
