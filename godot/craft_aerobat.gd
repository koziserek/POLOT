extends RefCounted
## The aerobatic plane as it is drawn: a 1.2 m "3D" model of the Extra 300 /
## Edge 540 kind (from memory of the 48 in Extra 300s and Edge 540s in light
## ply and balsa: nothing measured). A slim built-up fuselage, flat-sided
## with a rounded deck, a long bubble canopy with the pilot's helmet in it,
## a round cowl with two cheek inlets and the outrunner seen through them, a
## white and red spinner on a 12x6 propeller, a thick symmetrical wing in the
## middle of the fuselage with ailerons from root to tip, a big elevator and
## a big rudder with balance horns at their tips, a carbon bow of main gear
## with wheel pants, a steel-wire tail wheel, the FPV camera on the deck in
## front of the windscreen, a tow release behind the canopy and a little
## video antenna. Painted in the airframe's colours of `PLANE_PAINT` in
## drone_model.gd: a red fuselage with a white belly between blue lines, a
## white wing and tail with red tips behind a blue line. Made here from
## measures (millimetres) with craft_kit.gd.
##
## What the sim flies (`aerobat()` in crates/core/src/airframe.rs, as
## `Drone.get_plane_shape()` hands it over) is drawn exactly: the wing from
## its panels (root chord 340, tip 260, 1200 span, quarter-chord line 60 mm
## ahead of the centre of mass, set at one degree, no dihedral), the
## ailerons a third of the chord from x 62 to the tip, the tailplane's two
## panels (150 chord, 510 span, quarter chord 620 behind the centre of mass)
## with half of it elevator, the fin's panel (187.5 chord, from 30 below the
## centre of mass to 210 above) with half of it rudder, the wheels where the
## contact points are (60 mm main wheels on axles at x 140, y -170, z -100,
## the tail wheel's lowest point where the sim's 30 mm ball at (0, -45, 720)
## touches), the propeller's disc (304 mm) at the motor's place 330 mm ahead
## and the tow hook at (0, 70, 180). Standing, it sits on its three wheels
## nose up by 8.7 degrees, as the sim's contact points put it.
##
## The rest is from memory: fuselage 1180 long from the spinner's tip to
## the rudder's trailing edge, 122 wide and 158 deep at the cockpit, the
## cowl 98 across at its lip, a 57 mm spinner, a 42 mm outrunner (650 KV),
## a 12x6 electric propeller's blade (29 mm at its widest, 9 degrees at the
## tip), a pilot's head of 29 mm (1:6), a 19 mm camera.
##
## Triangles and vertices: body 41,046 / 27,092 (with simpler versions for
## when it is small on the screen); canopy 1,632 / 875; each aileron
## 2,008 / 1,249; elevator halves 1,508 / 1,147 and 1,544 / 1,187 (the
## right one has the horn); rudder 1,694 / 1,337; spinner with the motor's
## bell 2,132 / 1,928; propeller 440 / 324. 54,012 in all. Draw calls:
## body, canopy, five control surfaces, spinner, propeller (and its blurred
## disc at speed): ten.
##
## What moves: the propeller with the spinner and the motor's bell, turning
## as the layout's direction says; the two ailerons (each one moving part,
## and each counted for both of the sim's panels it spans), the two elevator
## halves and the rudder, each about its own hinge line, as far as
## `set_surfaces` in drone_model.gd turns them from the sim's throws (25
## degrees for the ailerons, 41 for the elevator, 43 for the rudder). The
## horns move with their surfaces; the pushrods and the rudder's pull-pull
## wires stay with the body, so at full throw their ends stand a little off
## the horns.
##
## Put together by `assemble` below. The integrator adds to drone_model.gd:
##   const Aerobat := preload("res://craft_aerobat.gd")
##   ## The aerobatic plane, drawn part by part (craft_aerobat.gd).
##   func setup_aerobat(shape: Dictionary, layout: PackedVector4Array, prop_radius: float) -> void:
##   	size = 0.5 * float(shape["span"]) / RACER_REACH
##   	_blur_speed = BLUR_SPEED / sqrt(prop_radius / RACER_PROP)
##   	Aerobat.assemble(self, shape, layout, prop_radius)
## and ahead of the `setup_plane_from` call for the other planes, in
## main.gd's `build_model`:
##   elif craft.get_airframe() == "aerobat":
##   	built.setup_aerobat(craft.get_plane_shape(), craft.get_rotor_layout(), craft.get_prop_radius())
## and in tests/plane_model_test.gd:
##   elif key == "aerobat":
##   	model.setup_aerobat(shape, layout, drone.get_prop_radius())

const Kit := preload("res://craft_kit.gd")

# Colours (sRGB): change them here. The first three are the aerobat's in
# drone_model.gd's PLANE_PAINT: body, wing, trim.
const RED := Color(0.80, 0.08, 0.08)
const WHITE := Color(0.93, 0.93, 0.93)
const BLUE := Color(0.10, 0.20, 0.65)
const CARBON := Color(0.035, 0.036, 0.04)
const INSIDE := Color(0.035, 0.035, 0.04)
const COCKPIT := Color(0.10, 0.10, 0.11)
const SUIT := Color(0.13, 0.17, 0.30)
const HELMET := Color(0.95, 0.95, 0.93)
const VISOR := Color(0.03, 0.035, 0.05)
const TYRE := Color(0.04, 0.04, 0.045)
const WHEEL := Color(0.80, 0.80, 0.78)
const METAL := Color(0.62, 0.63, 0.66)
const STEEL := Color(0.40, 0.41, 0.43)
const COPPER := Color(0.72, 0.38, 0.16)
const BELL := Color(0.12, 0.12, 0.13)
const PLYWOOD := Color(0.20, 0.15, 0.10)
const SERVO := Color(0.06, 0.06, 0.07)
const HORN := Color(0.10, 0.10, 0.11)
const CAMERA := Color(0.03, 0.03, 0.035)
const GLASS := Color(0.03, 0.04, 0.08)
const ANTENNA := Color(0.04, 0.04, 0.045)
const NAV_LEFT := Color(1.0, 0.06, 0.03)
const NAV_RIGHT := Color(0.06, 1.0, 0.25)
const TAIL_LIGHT := Color(1.0, 1.0, 0.95)
## The propeller: black glass-filled nylon.
const PROP := Color(0.07, 0.07, 0.075)
const CANOPY := Color(0.18, 0.24, 0.32, 0.40)

# Measures, mm.
## The fuselage, station by station: how far behind the centre of mass, how
## high its deck is, how deep its belly, how wide each side, and how square
## its section (2 round, more for flat sides).
const FUSE_TOP := [[-316, 46], [-300, 52], [-270, 59], [-240, 64], [-212, 67], [-150, 70], [-60, 72], [40, 72], [130, 70], [220, 64], [320, 57], [420, 50], [520, 43], [610, 37], [660, 34], [698, 32]]
const FUSE_BELLY := [[-316, 52], [-300, 59], [-270, 68], [-240, 74], [-212, 78], [-150, 83], [-60, 86], [40, 86], [130, 81], [220, 69], [320, 56], [420, 45], [520, 35], [610, 27], [660, 24], [698, 21]]
const FUSE_WIDE := [[-316, 49], [-300, 54], [-270, 58], [-240, 60], [-212, 61], [-150, 61], [-60, 61], [40, 60], [130, 57], [220, 49], [320, 40], [420, 31], [520, 22], [610, 14], [660, 10.5], [698, 7]]
const FUSE_SQUARE := [[-316, 2.0], [-300, 2.1], [-270, 2.3], [-240, 2.6], [-212, 2.9], [-150, 3.3], [-60, 3.6], [40, 3.6], [130, 3.5], [220, 3.3], [320, 3.1], [420, 2.9], [520, 2.7], [610, 2.5], [660, 2.3], [698, 2.2]]
const COWL_FRONT := -316.0
const COWL_BACK := -212.0
const TAIL_END := 698.0
## Points round a section of the fuselage.
const RING := 72
## The canopy: from, to, how high over the deck along it, and how far round
## the deck its sill lies (a share of the way round from the top).
const CANOPY_FROM := -150.0
const CANOPY_TO := 150.0
const CANOPY_LIFT := [[-150, 0], [-125, 22], [-95, 42], [-60, 53], [-20, 57], [30, 53], [80, 38], [120, 17], [150, 0]]
const SILL := 0.11
## Thickness of the wing at root and tip, of the tail, of the fin (of the
## chord), and the gap between a surface and what it hangs on.
const WING_THICK := Vector2(0.14, 0.12)
const TAIL_THICK := 0.09
const FIN_THICK := 0.075
const GAP := 1.5
## Where the control surfaces hinge, as a share of the chord from the
## leading edge: the ailerons a third of the chord as the sim has them,
## half of the tail.
const AILERON_HINGE := 2.0 / 3.0
const ELEVATOR_HINGE := 0.5
const RUDDER_HINGE := 0.5
const AILERON_IN := 62.0
## The elevator's inner end, and where it is cut back to clear the rudder.
const ELEVATOR_IN := 12.0
const ELEVATOR_NOTCH := 32.0
## Where the balance horns begin (out along the tailplane, up the fin).
const ELEVATOR_HORN := 207.0
const RUDDER_HORN := 182.0
## Pieces along a span.
const STEP := 18.0
## The wheel pants, from the axle along the wheel: how high over it, how
## deep under it, how wide each side, how far the middle is raised.
const PANT_HIGH := [[-58, 1], [-50, 18], [-36, 29], [-12, 35], [14, 34], [40, 26], [62, 15], [84, 1]]
const PANT_LOW := [[-58, 1], [-50, 11], [-36, 16], [-12, 18], [14, 17], [40, 11], [62, 6], [84, 1]]
const PANT_WIDE := [[-58, 1], [-50, 9], [-36, 13.5], [-12, 15.5], [14, 15], [40, 11], [62, 6.5], [84, 1]]
const PANT_RAISE := [[-58, -3], [0, 0], [40, 3], [84, 9]]
const SPINNER := 28.5
const FIREWALL := -215.0
## The camera's lens, looking straight ahead.
const LENS := Vector3(0.0, 86.0, -181.5)


## The meshes of it: `shape` is `Drone.get_plane_shape()`, `layout`
## `Drone.get_rotor_layout()` and `prop_radius` in metres, as the sim gives
## them.
static func build(shape: Dictionary, layout: PackedVector4Array, prop_radius: float) -> Dictionary:
	var k := Kit.new()
	var panels: Array = shape["panels"]

	# The sim's surfaces.
	var wing: Array = []
	var tail: Array = []
	var fin: Dictionary = {}
	for panel: Dictionary in panels:
		var normal: Vector3 = panel["normal"]
		var at: Vector3 = panel["at"]
		if normal.y > 0.7:
			(wing if at.z < 0.3 else tail).append(panel)
		elif not (panel["mix"] as PackedVector2Array).is_empty():
			fin = panel
	# The wing: its chord along the span from two of its pieces on one side.
	var right: Array = wing.filter(func(p: Dictionary) -> bool: return (p["at"] as Vector3).x > 0.0)
	right.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return (a["at"] as Vector3).x < (b["at"] as Vector3).x)
	var inner_at: Vector3 = (right[0]["at"] as Vector3) * 1000.0
	var outer_at: Vector3 = (right[-1]["at"] as Vector3) * 1000.0
	var taper := (float(right[-1]["chord"]) - float(right[0]["chord"])) * 1000.0 / (outer_at.x - inner_at.x)
	var root_chord := float(right[0]["chord"]) * 1000.0 - taper * inner_at.x
	var half_span := outer_at.x + 500.0 * float(right[-1]["span"])
	var wing_frame := Transform3D(Basis(Vector3.RIGHT, float(right[0]["incidence"])), Vector3(0.0, inner_at.y, inner_at.z))
	var chord := func(s: float) -> float: return root_chord + taper * minf(absf(s), half_span)
	var thick := func(s: float) -> float:
		var t := lerpf(WING_THICK.x, WING_THICK.y, minf(absf(s), half_span) / half_span)
		return t * lerpf(1.0, 0.45, clampf((absf(s) - half_span) / 2.0, 0.0, 1.0))
	# The tailplane, a half on each side, and the fin.
	var tail_panel: Dictionary = tail[0]
	var tail_at: Vector3 = (tail_panel["at"] as Vector3) * 1000.0
	var tail_chord := float(tail_panel["chord"]) * 1000.0
	var tail_tip := absf(tail_at.x) + 500.0 * float(tail_panel["span"])
	var tail_frame := Transform3D(Basis(Vector3.RIGHT, float(tail_panel["incidence"])), Vector3(0.0, tail_at.y, tail_at.z))
	var tail_thick := func(s: float) -> float: return TAIL_THICK * lerpf(1.0, 0.45, clampf((absf(s) - tail_tip) / 2.0, 0.0, 1.0))
	var fin_at: Vector3 = (fin["at"] as Vector3) * 1000.0
	var fin_chord := float(fin["chord"]) * 1000.0
	var fin_top := 500.0 * float(fin["span"])
	# (Along the fin's span is up; its "top" side is the left.)
	var fin_frame := Transform3D(Basis(Vector3.UP, Vector3.LEFT, Vector3.BACK), fin_at)
	var fin_thick := func(s: float) -> float: return FIN_THICK * lerpf(1.0, 0.45, clampf((s - fin_top - 3.0) / 2.0, 0.0, 1.0))

	# The fuselage's skin, in pieces of its colours: red, the belly white
	# between two blue lines; the cowl red all round. The deck is left open
	# under the canopy.
	var zs_cowl := _range(COWL_FRONT, COWL_BACK, 12)
	var zs_front := _range(COWL_BACK, CANOPY_FROM, 8)
	var zs_cockpit := _range(CANOPY_FROM, CANOPY_TO, 34)
	var zs_back := _range(CANOPY_TO, TAIL_END, 58)
	var zs_all := zs_front.duplicate()
	zs_all.append_array(zs_cockpit.slice(1))
	zs_all.append_array(zs_back.slice(1))
	var arcs := [
		[SILL, 0.355, RED], [0.355, 0.385, BLUE], [0.385, 0.615, WHITE], [0.615, 0.645, BLUE], [0.645, 1.0 - SILL, RED],
	]
	k.paint(RED, 0.35, 0.0)
	_arc(k, zs_cowl, -SILL, 1.0 - SILL)
	for zs: PackedFloat32Array in [zs_front, zs_back]:
		_arc(k, zs, -SILL, SILL)
	for arc: Array in arcs:
		k.paint(arc[2], 0.35, 0.0)
		_arc(k, zs_all, arc[0], arc[1])
	# The tail post.
	k.paint(RED, 0.35, 0.0)
	var post := PackedVector3Array()
	for j in RING:
		post.append(_fuse(TAIL_END, float(j) / RING))
	var post_middle := _fuse(TAIL_END, 0.0).lerp(_fuse(TAIL_END, 0.5), 0.5)
	for j in RING:
		post.append(post_middle + (post[j] - post_middle) * 1.0e-3)
	k.grid(post, RING)

	# The cowl's front: a face with the hole for the propeller's shaft and
	# two cheek inlets, dark inside: the lining, the firewall, the motor's
	# mount and the motor's windings, seen through them.
	var lip := PackedVector2Array()
	for j in RING:
		var p := _fuse(COWL_FRONT, float(j) / RING)
		lip.append(Vector2(p.x, p.y) * 0.995)
	var inlets: Array = [Kit.circle(Vector2.ZERO, 23.0, 32)]
	for side: float in [-1.0, 1.0]:
		var inlet := PackedVector2Array()
		for p in Kit.circle(Vector2.ZERO, 1.0, 20):
			inlet.append(Vector2(28.0 * side, -20.0) + p * Vector2(7.0, 10.0))
		inlets.append(inlet)
	k.paint(RED, 0.35, 0.0)
	k.place(Vector3(0.0, 0.0, COWL_FRONT + 3.0), Vector3.FORWARD)
	k.extrude(lip, 0.0, 3.0, 0.8, inlets)
	k.place()
	k.paint(INSIDE, 0.9, 0.0)
	var lining := PackedVector3Array()
	var zs_lining := _range(COWL_FRONT + 3.0, FIREWALL, 8)
	for z in zs_lining:
		for j in RING:
			var p := _fuse(z, float(j) / RING)
			lining.append(Vector3(p.x * 0.96, p.y * 0.965, z))
	k.grid(lining, RING, true, true)
	var wall := PackedVector2Array()
	for j in RING:
		var p := _fuse(FIREWALL, float(j) / RING)
		wall.append(Vector2(p.x, p.y) * 0.95)
	k.paint(PLYWOOD, 0.8, 0.0)
	k.place(Vector3(0.0, 0.0, FIREWALL), Vector3.FORWARD)
	k.extrude(wall, 0.0, 3.0, 0.5)
	k.paint(METAL, 0.35, 0.85)
	k.place(Vector3(0.0, 0.0, -268.0), Vector3.FORWARD)
	k.extrude(Kit.joined([Kit.slot(Vector2(-24, -24), Vector2(24, 24), 5.0), Kit.slot(Vector2(-24, 24), Vector2(24, -24), 5.0), Kit.circle(Vector2.ZERO, 16.0, 24)]), -2.5, 0.0, 0.4)
	for corner: Vector2 in [Vector2(-24, -24), Vector2(24, 24), Vector2(-24, 24), Vector2(24, -24)]:
		k.place(Vector3(corner.x, corner.y, FIREWALL - 3.0), Vector3.FORWARD)
		k.paint(BLUE, 0.35, 0.8)
		k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(3.5, 0.0), Vector2(3.5, 47.5), Vector2(0.0, 47.5)]), 10)
	k.place(Vector3(0.0, 0.0, -268.0), Vector3.FORWARD)
	k.paint(METAL, 0.35, 0.85)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(20.5, 0.0), Vector2(20.5, 3.2), Vector2(0.0, 3.2)]), 28)
	k.paint(COPPER, 0.45, 0.7)
	k.lathe(PackedVector2Array([Vector2(0.0, 3.2), Vector2(18.0, 3.2), Vector2(18.0, 38.0), Vector2(0.0, 38.0)]), 24)
	# Where the cooling air leaves, under the cowl's back, and its screws.
	k.paint(INSIDE, 0.9, 0.0)
	k.place(Vector3(0.0, _fuse(-225.0, 0.5).y - 0.2, -225.0))
	k.box(Vector3(34.0, 2.5, 20.0), 5.0, 0.6)
	k.paint(STEEL, 0.35, 0.9)
	for side: float in [-1.0, 1.0]:
		for t: float in [0.17, 0.25, 0.33]:
			var p := _fuse(COWL_BACK - 7.0, 0.5 + side * (0.5 - t))
			k.place(p, Vector3(signf(p.x), 0.0, 0.0))
			k.lathe(PackedVector2Array([Vector2(0.0, -0.5), Vector2(2.2, -0.5), Vector2(1.8, 0.6), Vector2(0.0, 0.9)]), 8)

	# Under the canopy: the cockpit's floor at the sill, the panel's coaming,
	# the pilot (suit, helmet, visor) and the headrest behind.
	var deck := PackedVector2Array()
	for z in zs_cockpit:
		deck.append(Vector2(_fuse(z, SILL).x - 1.0, z))
	var back_side := PackedVector2Array()
	for i in range(zs_cockpit.size() - 1, -1, -1):
		back_side.append(Vector2(-deck[i].x, deck[i].y))
	deck.append_array(back_side)
	k.place()
	k.paint(COCKPIT, 0.85, 0.0)
	k.extrude(deck, 40.0, 58.5)
	k.place(Vector3(0.0, 64.0, -128.0))
	k.paint(INSIDE, 0.6, 0.0)
	k.box(Vector3(2.0 * _fuse(-128.0, SILL).x - 6.0, 12.0, 12.0), 5.0, 1.0)
	k.place(Vector3(0.0, 69.0, 0.0))
	k.paint(SUIT, 0.8, 0.0)
	k.box(Vector3(54.0, 22.0, 30.0), 11.0, 5.0)
	k.place(Vector3(0.0, 78.0, -2.0))
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(6.5, 0.0), Vector2(6.0, 9.0), Vector2(0.0, 9.0)]), 12)
	var head := Vector3(0.0, 96.0, -4.0)
	var dome := PackedVector2Array()
	for j in 13:
		var a := PI * j / 12.0
		dome.append(Vector2(14.0 * sin(a), -14.0 * cos(a)))
	k.place(head)
	k.paint(HELMET, 0.25, 0.0)
	k.lathe(dome, 24, false, false)
	var visor := PackedVector2Array()
	for j in 9:
		var a := deg_to_rad(lerpf(68.0, 4.0, j / 8.0))
		visor.append(Vector2(14.7 * sin(a), 14.7 * cos(a)))
	visor.append(Vector2(0.0, 13.5))
	visor.append(Vector2(13.5 * sin(deg_to_rad(68.0)), 13.5 * cos(deg_to_rad(68.0))))
	k.place(head + Vector3(0.0, -1.5, 0.0), Vector3(0.0, 0.25, -1.0))
	k.paint(VISOR, 0.05, 0.3)
	k.lathe(visor, 20, true, false)
	k.place(Vector3(0.0, 72.0, 28.0))
	k.paint(COCKPIT, 0.8, 0.0)
	k.box(Vector3(30.0, 26.0, 8.0), 3.5, 1.5)

	# The canopy: clear, a bubble over the open deck from the windscreen to
	# behind the pilot, its frame blue.
	var clear := Kit.new()
	var bubble := PackedVector3Array()
	var across := 24
	for z in zs_cockpit:
		var lift := maxf(Kit.table(CANOPY_LIFT, z), 0.0)
		var sill := _fuse(z, SILL).x
		for j in across + 1:
			var p := _fuse(z, lerpf(-SILL, SILL, float(j) / across))
			p.y += lift * pow(maxf(1.0 - (p.x / sill) * (p.x / sill), 0.0), 0.6)
			bubble.append(p)
	clear.grid(bubble, across + 1, false)
	k.place()
	k.paint(BLUE, 0.35, 0.0)
	for side: float in [-1.0, 1.0]:
		var rail := PackedVector3Array()
		for z in zs_cockpit:
			rail.append(_fuse(z, side * SILL) + Vector3(0.0, 0.6, 0.0))
		k.wire(rail, 2.2, 6)
	for bow: float in [-96.0, 118.0]:
		var hoop := PackedVector3Array()
		var lift := Kit.table(CANOPY_LIFT, bow)
		var sill := _fuse(bow, SILL).x
		for j in across + 1:
			var p := _fuse(bow, lerpf(-SILL, SILL, float(j) / across))
			p.y += lift * pow(maxf(1.0 - (p.x / sill) * (p.x / sill), 0.0), 0.6)
			hoop.append(p)
		k.wire(hoop, 2.0, 6)
	var clear_material := StandardMaterial3D.new()
	clear_material.albedo_color = CANOPY
	clear_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	clear_material.roughness = 0.05
	clear_material.metallic_specular = 0.8
	clear_material.cull_mode = BaseMaterial3D.CULL_DISABLED

	# The seam where the cowl comes off, and the fillet ahead of the fin.
	k.place()
	k.paint(INSIDE, 0.6, 0.0)
	var seam := PackedVector3Array()
	for j in RING + 1:
		var p := _fuse(COWL_BACK, float(j) / RING)
		seam.append(Vector3(p.x * 1.006, p.y * 1.006, p.z))
	k.wire(seam, 0.55, 4)
	var fin_le := fin_at.z - 0.25 * fin_chord
	k.place(Vector3.ZERO, Vector3.RIGHT)
	k.paint(RED, 0.35, 0.0)
	k.extrude(PackedVector2Array([Vector2(-Kit.table(FUSE_TOP, 490.0) + 3.0, 490.0), Vector2(-Kit.table(FUSE_TOP, fin_le) + 4.0, fin_le + 5.0),
			Vector2(-78.0, fin_le + 5.0), Vector2(-60.0, fin_le - 30.0)]), -3.0, 3.0, 1.5)

	# The camera on the deck in front of the windscreen, on a wedge.
	k.place(Vector3(0.0, 70.5, -170.0))
	k.paint(CAMERA, 0.6, 0.0)
	k.box(Vector3(22.0, 6.0, 26.0), 4.0, 1.0)
	k.place(LENS + Vector3(0.0, 0.0, 9.5))
	k.paint(CAMERA, 0.4, 0.3)
	k.box(Vector3(19.0, 19.0, 19.0), 2.5, 1.0)
	k.place(LENS, Vector3.FORWARD)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(7.0, 0.0), Vector2(7.0, 6.0), Vector2(6.0, 7.0), Vector2(0.0, 7.0)]), 20)
	k.paint(GLASS, 0.05, 0.7)
	k.lathe(PackedVector2Array([Vector2(0.0, 6.9), Vector2(5.2, 6.9), Vector2(4.4, 7.5), Vector2(2.6, 7.9), Vector2(0.0, 8.0)]), 16, true, false)

	# The wing, white with red tips behind a blue line, the ailerons on
	# their hinge line a third of the chord from the trailing edge.
	var wing_bands := [[45.0, 470.0, WHITE], [470.0, 485.0, BLUE], [485.0, half_span + 2.0, RED]]
	var aileron_bands := [[AILERON_IN, 470.0, WHITE], [470.0, 485.0, BLUE], [485.0, half_span + 2.0, RED]]
	var wing_fixed := func(s: float) -> PackedVector3Array:
		var c: float = chord.call(s)
		var t: float = thick.call(s)
		return _fixed(s, c, t, AILERON_HINGE - (_half(AILERON_HINGE, t) * c + GAP) / c)
	var wing_moving := func(s: float) -> PackedVector3Array: return _moving(s, chord.call(s), thick.call(s), AILERON_HINGE)
	k.at = wing_frame
	var cuts := [-half_span, half_span]
	_banded(k, wing_bands, wing_fixed, cuts)
	_banded(k, _mirrored(wing_bands), wing_fixed, cuts)

	var surfaces: Array = []
	for side: float in [-1.0, 1.0]:
		var a := Kit.new()
		var root := Vector3(side * AILERON_IN, 0.0, (AILERON_HINGE - 0.25) * chord.call(AILERON_IN))
		var tip := Vector3(side * half_span, 0.0, (AILERON_HINGE - 0.25) * chord.call(half_span))
		var hinge := wing_frame * root
		a.at = Transform3D(wing_frame.basis, wing_frame.origin - hinge)
		_banded(a, aileron_bands if side > 0.0 else _mirrored(aileron_bands), wing_moving, cuts)
		# Its horn underneath, out at the servo, and the servo's hatch,
		# arm and pushrod in the wing.
		var s := side * 250.0
		var c: float = chord.call(s)
		var t: float = thick.call(s)
		var under := wing_frame * Vector3(s, -_half(AILERON_HINGE, t) * c, (AILERON_HINGE - 0.25) * c)
		var clevis := under + Vector3(0.0, -24.0, -3.0)
		a.paint(HORN, 0.5, 0.1)
		a.place(under - hinge, Vector3.RIGHT)
		a.extrude(PackedVector2Array([Vector2(-1.0, -6.0), Vector2(-1.0, 24.0), Vector2(26.0, 3.0), Vector2(28.0, -3.0), Vector2(26.0, -7.0)]), -0.8, 0.8, 0.3)
		var servo := wing_frame * Vector3(side * 225.0, -_half(0.5, t) * c - 0.3, (0.5 - 0.25) * c)
		k.place(servo, Vector3.DOWN)
		k.paint(WHITE, 0.4, 0.0)
		k.extrude(Kit.rounded_rect(Vector2.ZERO, Vector2(44.0, 34.0), 4.0), -0.6, 0.9, 0.4)
		k.paint(SERVO, 0.5, 0.0)
		k.place(servo + Vector3(side * 25.0, -10.0, 0.0))
		k.box(Vector3(5.0, 20.0, 6.0), 2.0, 0.6)
		var arm_tip := servo + Vector3(side * 25.0, -20.0 + 1.5, 0.0)
		k.place()
		k.paint(METAL, 0.35, 0.9)
		k.wire(PackedVector3Array([arm_tip, Vector3(clevis.x, clevis.y, clevis.z - 4.0)]), 1.0, 6)
		k.place(Vector3(clevis.x, clevis.y, clevis.z - 6.0))
		k.box(Vector3(3.0, 4.0, 8.0), 0.8)
		# The light at its tip, red on the left and green on the right.
		k.paint(NAV_LEFT if side < 0.0 else NAV_RIGHT, 0.4, 0.0, Kit.GLOW)
		k.place(wing_frame * Vector3(side * (half_span + 2.6), 0.0, -0.1 * chord.call(half_span)))
		k.box(Vector3(3.0, 6.0, 22.0), 1.2)
		var axis: Vector3 = wing_frame.basis * ((tip - root) * side).normalized()
		surfaces.append({"name": "left aileron" if side < 0.0 else "right aileron", "kit": a, "at": hinge, "axis": axis, "sense": 1.0})

	# The tailplane: white with red tips, half of it elevator, each half
	# with its balance horn out at the tip.
	var tail_fixed := func(s: float) -> PackedVector3Array:
		var t: float = tail_thick.call(s)
		return _fixed(s, tail_chord, t, ELEVATOR_HINGE - (_half(ELEVATOR_HINGE, t) * tail_chord + GAP) / tail_chord)
	var tail_moving := func(s: float) -> PackedVector3Array: return _moving(s, tail_chord, tail_thick.call(s), ELEVATOR_HINGE)
	var notch_te := (TAIL_END + 2.0 - (tail_at.z - 0.25 * tail_chord)) / tail_chord
	var tail_notched := func(s: float) -> PackedVector3Array: return _moving(s, tail_chord, tail_thick.call(s), ELEVATOR_HINGE, notch_te)
	var tail_horn := func(s: float) -> PackedVector3Array: return _fixed(s, tail_chord, tail_thick.call(s), ELEVATOR_HINGE)
	var stab_bands := [[0.0, 170.0, WHITE], [170.0, 185.0, BLUE], [185.0, ELEVATOR_HORN - 2.0, RED]]
	k.at = tail_frame
	_banded(k, stab_bands, tail_fixed, [], false, true)
	_banded(k, _mirrored(stab_bands), tail_fixed, [], true, false)
	var tip_cuts := [-tail_tip, tail_tip]
	for side: float in [-1.0, 1.0]:
		var e := Kit.new()
		var root := Vector3(side * ELEVATOR_IN, 0.0, (ELEVATOR_HINGE - 0.25) * tail_chord)
		var hinge := tail_frame * root
		e.at = Transform3D(tail_frame.basis, tail_frame.origin - hinge)
		var inner := [[ELEVATOR_IN, ELEVATOR_NOTCH, WHITE]]
		var main := [[ELEVATOR_NOTCH, 170.0, WHITE], [170.0, 185.0, BLUE], [185.0, tail_tip + 2.0, RED]]
		var horn := [[ELEVATOR_HORN, tail_tip + 2.0, RED]]
		_banded(e, inner if side > 0.0 else _mirrored(inner), tail_notched, tip_cuts)
		_banded(e, main if side > 0.0 else _mirrored(main), tail_moving, tip_cuts)
		_banded(e, horn if side > 0.0 else _mirrored(horn), tail_horn, tip_cuts)
		surfaces.append({"name": "left elevator" if side < 0.0 else "right elevator", "kit": e, "at": hinge, "axis": tail_frame.basis.x, "sense": 1.0})
	# The elevator's horn under the right half, its pushrod out of the
	# fuselage's side.
	var elevator: Dictionary = surfaces[-1]
	var e_hinge: Vector3 = elevator["at"]
	var e_under := tail_frame * Vector3(40.0, -_half(ELEVATOR_HINGE, TAIL_THICK) * tail_chord, (ELEVATOR_HINGE - 0.25) * tail_chord)
	var e_kit: Kit = elevator["kit"]
	e_kit.paint(HORN, 0.5, 0.1)
	e_kit.place(e_under - e_hinge, Vector3.RIGHT)
	e_kit.extrude(PackedVector2Array([Vector2(-1.0, -6.0), Vector2(-1.0, 20.0), Vector2(22.0, 2.0), Vector2(24.0, -3.0), Vector2(22.0, -7.0)]), -0.8, 0.8, 0.3)
	var e_clevis := e_under + Vector3(0.0, -20.0, -3.0)
	var e_exit := Vector3(_fuse(540.0, 0.25).x + 0.5, -14.0, 540.0)
	k.place()
	k.paint(METAL, 0.35, 0.9)
	k.wire(PackedVector3Array([e_exit, Vector3(e_clevis.x, e_clevis.y, e_clevis.z - 4.0)]), 1.1, 6)
	k.place(Vector3(e_clevis.x, e_clevis.y, e_clevis.z - 6.0))
	k.box(Vector3(3.0, 4.0, 8.0), 0.8)
	k.paint(SERVO, 0.6, 0.0)
	k.place(e_exit + Vector3(-1.5, 0.0, 6.0))
	k.box(Vector3(4.0, 7.0, 18.0), 2.0, 0.8)

	# The fin: white, a blue line and a red top, half of it rudder with its
	# balance horn at the top.
	var fin_fixed := func(s: float) -> PackedVector3Array:
		var t: float = fin_thick.call(s)
		return _fixed(s, fin_chord, t, RUDDER_HINGE - (_half(RUDDER_HINGE, t) * fin_chord + GAP) / fin_chord)
	var fin_moving := func(s: float) -> PackedVector3Array: return _moving(s, fin_chord, fin_thick.call(s), RUDDER_HINGE)
	var fin_horn := func(s: float) -> PackedVector3Array: return _fixed(s, fin_chord, fin_thick.call(s), RUDDER_HINGE)
	var up := func(y: float) -> float: return y - fin_at.y
	var rudder_top := fin_top + 5.0
	k.at = fin_frame
	_banded(k, [[up.call(15.0), up.call(120.0), WHITE], [up.call(120.0), up.call(135.0), BLUE], [up.call(135.0), up.call(RUDDER_HORN - 2.0), RED]], fin_fixed, [])
	var r := Kit.new()
	var r_root := Vector3(-fin_top, 0.0, (RUDDER_HINGE - 0.25) * fin_chord)
	var r_hinge := fin_frame * r_root
	r.at = Transform3D(fin_frame.basis, fin_frame.origin - r_hinge)
	var fin_cuts := [rudder_top - 2.0]
	_banded(r, [[-fin_top, up.call(120.0), WHITE], [up.call(120.0), up.call(135.0), BLUE], [up.call(135.0), rudder_top, RED]], fin_moving, fin_cuts)
	_banded(r, [[up.call(RUDDER_HORN), rudder_top, RED]], fin_horn, fin_cuts)
	# Its pull-pull horn across the bottom, and the light at the top.
	var r_horn_y := -14.0
	var r_horn_z := r_hinge.z + 2.0
	r.paint(HORN, 0.5, 0.1)
	r.place(Vector3(0.0, r_horn_y, r_horn_z) - r_hinge)
	r.extrude(Kit.slot(Vector2(-33.0, 0.0), Vector2(33.0, 0.0), 6.0), -0.8, 0.8, 0.3, [Kit.circle(Vector2(-31.0, 0.0), 1.2, 8), Kit.circle(Vector2(31.0, 0.0), 1.2, 8)])
	r.paint(TAIL_LIGHT, 0.4, 0.0, Kit.GLOW)
	r.place(Vector3(0.0, fin_at.y + up.call(150.0), fin_at.z + 0.75 * fin_chord + 1.2) - r_hinge)
	r.box(Vector3(4.0, 16.0, 3.0), 1.0)
	surfaces.append({"name": "rudder", "kit": r, "at": r_hinge, "axis": fin_frame.basis.x, "sense": -1.0})
	k.place()
	k.paint(STEEL, 0.3, 0.9)
	for side: float in [-1.0, 1.0]:
		var exit := Vector3(side * (_fuse(560.0, 0.25).x + 0.3), -10.0, 560.0)
		k.wire(PackedVector3Array([exit, Vector3(side * 31.0, r_horn_y, r_horn_z)]), 0.45, 4)
		k.paint(SERVO, 0.6, 0.0)
		k.place(exit + Vector3(-side * 1.0, 0.0, 4.0))
		k.box(Vector3(3.0, 6.0, 12.0), 1.5, 0.6)
		k.place()
		k.paint(STEEL, 0.3, 0.9)

	# The main gear: one carbon bow under the belly, an axle out of each
	# end through the wheel, a pant round it.
	var contacts: PackedVector3Array = shape["contacts"]
	var radius := float(shape["radius"]) * 1000.0
	var wheel := contacts[1] * 1000.0
	wheel.x = absf(wheel.x)
	var leg_end := wheel.x - 11.0
	var belly_y := -Kit.table(FUSE_BELLY, wheel.z - 10.0)
	var bow := PackedVector3Array()
	for p: Vector3 in [Vector3(-leg_end, wheel.y, wheel.z), Vector3(-leg_end + 11.0, wheel.y + 12.0, wheel.z - 1.0), Vector3(-80.0, belly_y - 32.0, wheel.z - 5.0),
			Vector3(-46.0, belly_y - 5.0, wheel.z - 9.0), Vector3(-28.0, belly_y - 1.0, wheel.z - 10.0), Vector3(28.0, belly_y - 1.0, wheel.z - 10.0),
			Vector3(46.0, belly_y - 5.0, wheel.z - 9.0), Vector3(80.0, belly_y - 32.0, wheel.z - 5.0), Vector3(leg_end - 11.0, wheel.y + 12.0, wheel.z - 1.0), Vector3(leg_end, wheel.y, wheel.z)]:
		bow.append(p)
	k.place()
	k.paint(CARBON, 0.4, 0.2, Kit.WEAVE)
	k.sweep(Kit.smooth(bow, 4), Kit.strip(4.0, 26.0), Vector3.BACK)
	k.paint(STEEL, 0.35, 0.9)
	for side: float in [-1.0, 1.0]:
		for x: float in [-1.0, 1.0]:
			k.place(Vector3(side * 34.0 * (1.0 if x > 0.0 else 0.6), belly_y + 1.2, wheel.z - 10.0 + x * 6.0))
			k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(3.2, 0.0), Vector2(2.8, 1.6), Vector2(0.0, 1.8)]), 6)
	for side: float in [-1.0, 1.0]:
		var axle := Vector3(side * wheel.x, wheel.y, wheel.z)
		k.place(axle, Vector3(side, 0.0, 0.0))
		k.paint(STEEL, 0.35, 0.9)
		k.lathe(PackedVector2Array([Vector2(0.0, -12.0), Vector2(2.0, -12.0), Vector2(2.0, 13.0), Vector2(0.0, 13.0)]), 8)
		k.lathe(PackedVector2Array([Vector2(0.0, 11.0), Vector2(4.0, 11.0), Vector2(4.0, 14.0), Vector2(0.0, 14.0)]), 6)
		k.paint(TYRE, 0.85, 0.0)
		k.lathe(PackedVector2Array([
			Vector2(radius - 13.5, -8.5), Vector2(radius - 7.0, -10.0), Vector2(radius - 2.5, -8.8), Vector2(radius - 0.3, -5.0),
			Vector2(radius, 0.0), Vector2(radius - 0.3, 5.0), Vector2(radius - 2.5, 8.8), Vector2(radius - 7.0, 10.0), Vector2(radius - 13.5, 8.5),
		]), 36, true, false)
		k.paint(WHEEL, 0.4, 0.0)
		k.lathe(PackedVector2Array([Vector2(0.0, -7.0), Vector2(radius - 13.0, -7.0), Vector2(radius - 13.0, 7.0), Vector2(5.0, 9.5), Vector2(0.0, 9.5)]), 24)
		# The pant: a teardrop round the wheel, the tyre's bottom showing.
		var pant := PackedVector3Array()
		for z in _range(-58.0, 84.0, 24):
			var high := Kit.table(PANT_HIGH, z)
			var low := Kit.table(PANT_LOW, z)
			var wide := Kit.table(PANT_WIDE, z)
			for j in 40:
				var a := TAU * j / 40.0
				var e := 2.0 / 2.5
				var cs := cos(a)
				pant.append(axle + Vector3(wide * signf(sin(a)) * pow(absf(sin(a)), e), Kit.table(PANT_RAISE, z) + (high if cs > 0.0 else low) * signf(cs) * pow(absf(cs), e), z))
		k.place()
		k.paint(RED, 0.35, 0.0)
		k.grid(pant, 40)
		k.paint(WHITE, 0.35, 0.0)
		var stripe := PackedVector3Array()
		for z: float in _range(-34.0, 56.0, 10):
			var high := Kit.table(PANT_HIGH, z)
			stripe.append(axle + Vector3(side * (Kit.table(PANT_WIDE, z) * 0.93 + 0.4), Kit.table(PANT_RAISE, z) + high * 0.45, z))
		k.wire(stripe, 1.6, 5)

	# The tail wheel on its wire, steered from the rudder by a tiller.
	var tail_wheel := contacts[2] * 1000.0
	var tw_radius := 16.0
	var tw_axle := Vector3(0.0, tail_wheel.y - radius + tw_radius, tail_wheel.z)
	var tw_belly := -Kit.table(FUSE_BELLY, 650.0)
	k.place(Vector3(0.0, tw_belly - 1.0, 655.0))
	k.paint(HORN, 0.5, 0.1)
	k.box(Vector3(12.0, 2.0, 44.0), 3.0, 0.5)
	k.place()
	k.paint(STEEL, 0.3, 0.9)
	k.wire(Kit.smooth(PackedVector3Array([
		Vector3(0.0, tw_belly - 2.2, 640.0), Vector3(0.0, tw_belly - 2.2, 688.0), Vector3(0.0, tw_belly - 7.0, 704.0),
		Vector3(0.0, tw_axle.y + 16.0, tw_axle.z - 3.0), Vector3(0.0, tw_axle.y + 2.0, tw_axle.z - 0.5), Vector3(5.5, tw_axle.y, tw_axle.z),
	]), 3), 1.2, 6)
	k.wire(PackedVector3Array([Vector3(0.0, tw_belly - 6.0, 702.0), Vector3(0.0, tw_belly - 9.0, 728.0)]), 0.9, 5)
	k.place(tw_axle, Vector3.RIGHT)
	k.paint(TYRE, 0.85, 0.0)
	k.lathe(PackedVector2Array([Vector2(7.0, -3.5), Vector2(12.0, -4.0), Vector2(15.3, -2.8), Vector2(tw_radius, 0.0), Vector2(15.3, 2.8), Vector2(12.0, 4.0), Vector2(7.0, 3.5)]), 24, true, false)
	k.paint(WHEEL, 0.4, 0.0)
	k.lathe(PackedVector2Array([Vector2(0.0, -3.0), Vector2(7.5, -3.0), Vector2(7.5, 3.0), Vector2(0.0, 3.0)]), 14)
	k.paint(STEEL, 0.3, 0.9)
	k.lathe(PackedVector2Array([Vector2(0.0, -5.5), Vector2(1.6, -5.5), Vector2(1.6, 6.5), Vector2(0.0, 6.5)]), 6)

	# The tow release on the deck behind the canopy: a housing and its pin
	# where the sim's hook is.
	if shape.has("tow_hook"):
		var hook: Vector3 = (shape["tow_hook"] as Vector3) * 1000.0
		var deck_y := Kit.table(FUSE_TOP, hook.z)
		k.place(Vector3(hook.x, deck_y - 0.5, hook.z))
		k.paint(SERVO, 0.5, 0.0)
		k.box(Vector3(12.0, 5.0, 30.0), 3.0, 1.0)
		k.paint(STEEL, 0.3, 0.9)
		for z: float in [-9.0, 9.0]:
			k.place(Vector3(hook.x, deck_y + 1.5, hook.z + z))
			k.box(Vector3(5.0, 2.0 * (hook.y - deck_y) + 2.0, 3.0), 1.0)
		k.place()
		k.wire(PackedVector3Array([hook + Vector3(0.0, 0.0, -11.0), hook + Vector3(0.0, 0.0, 11.0)]), 1.3, 6)

	# The video transmitter's antenna on the deck further back.
	var mast_at := Vector3(0.0, Kit.table(FUSE_TOP, 250.0) - 1.0, 250.0)
	var lean := Vector3(0.0, cos(deg_to_rad(20.0)), sin(deg_to_rad(20.0)))
	k.place(mast_at, lean)
	k.paint(ANTENNA, 0.6, 0.0)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(4.5, 0.0), Vector2(4.5, 5.0), Vector2(1.6, 7.0), Vector2(1.6, 30.0), Vector2(0.0, 30.0)]), 10)
	k.place(mast_at + lean * 36.0, Vector3.RIGHT)
	k.lathe(PackedVector2Array([Vector2(0.0, -3.0), Vector2(8.0, -3.0), Vector2(8.0, 3.0), Vector2(0.0, 3.0)]), 16, true, false)

	# What turns, about the propeller's middle with its axis up (drone_model
	# turns it to the nose): the spinner on its backplate, the shaft's
	# adapter, and the motor's bell with the vents in its face.
	var spinner := Kit.new()
	var hub_z := layout[0].z * 1000.0
	var forward := func(z: float) -> float: return hub_z - z
	spinner.paint(BELL, 0.35, 0.8)
	spinner.lathe(PackedVector2Array([Vector2(19.8, forward.call(-272.0)), Vector2(21.0, forward.call(-272.0)), Vector2(21.0, forward.call(-307.0)), Vector2(19.8, forward.call(-307.0))]), 32)
	var vents: Array = [Kit.circle(Vector2.ZERO, 4.2, 10)]
	for s in 6:
		var vent := PackedVector2Array()
		for step in 5:
			vent.append(Vector2.from_angle(TAU * s / 6.0 + deg_to_rad(-20.0 + 10.0 * step)) * 17.0)
		for step in 3:
			vent.append(Vector2.from_angle(TAU * s / 6.0 + deg_to_rad(14.0 - 14.0 * step)) * 8.0)
		vents.append(vent)
	spinner.paint(METAL, 0.3, 0.9)
	spinner.extrude(Kit.circle(Vector2.ZERO, 21.0, 32), forward.call(-307.0), forward.call(-309.0), 0.4, vents)
	spinner.lathe(PackedVector2Array([Vector2(0.0, forward.call(-309.0)), Vector2(7.5, forward.call(-309.0)), Vector2(7.5, -9.0), Vector2(0.0, -9.0)]), 16)
	spinner.lathe(PackedVector2Array([Vector2(0.0, -9.0), Vector2(SPINNER, -9.0), Vector2(SPINNER, -6.0), Vector2(0.0, -6.0)]), 36)
	spinner.paint(WHITE, 0.25, 0.0)
	_turned(spinner, PackedVector2Array([Vector2(SPINNER, -6.0), Vector2(SPINNER - 0.1, 2.0), Vector2(27.4, 10.0), Vector2(25.6, 17.0), Vector2(23.0, 23.0)]), 36)
	spinner.paint(RED, 0.25, 0.0)
	_turned(spinner, PackedVector2Array([Vector2(23.0, 23.0), Vector2(19.5, 29.5), Vector2(15.0, 35.0), Vector2(9.5, 40.0), Vector2(4.5, 43.5), Vector2(0.0, 45.0)]), 36)

	# The propeller: a 12x6 electric, two narrow blades, pitched for six
	# inches a turn (steeper at the root than a blade can be moulded).
	var tip_radius := prop_radius * 1000.0
	var props: Array[ArrayMesh] = []
	var prop_counts := Vector2i.ZERO
	for lead: float in [1.0, -1.0]:
		var prop := Kit.new()
		prop.lathe(PackedVector2Array([Vector2(0.0, -6.0), Vector2(11.0, -6.0), Vector2(11.0, 6.0), Vector2(0.0, 6.0)]), 16)
		for b in 2:
			prop.at = Transform3D(Basis(Vector3.UP, PI * b), Vector3.ZERO)
			prop.blade(10.0, tip_radius,
				[[10.0, 17.0], [25.0, 24.0], [45.0, 29.0], [65.0, 28.5], [90.0, 25.0], [115.0, 20.0], [tip_radius - 16.0, 15.0], [tip_radius - 6.0, 10.0], [tip_radius, 3.0]],
				[[10.0, 38.0], [25.0, 40.0], [45.0, 28.3], [65.0, 20.5], [90.0, 15.1], [115.0, 11.9], [tip_radius, 9.1]],
				[[10.0, 0.0], [45.0, -1.0], [100.0, 0.5], [tip_radius, 6.0]], lead)
		props.append(prop.mesh())
		prop_counts = Vector2i(prop.triangles(), prop._v.size())

	var counts := {"body": Vector2i(k.triangles(), k._v.size()), "canopy": Vector2i(clear.triangles(), clear._v.size()),
			"spinner": Vector2i(spinner.triangles(), spinner._v.size()), "prop": prop_counts}
	var triangles := k.triangles() + clear.triangles() + spinner.triangles() + prop_counts.x
	# The control surfaces, each with what the sim's panels say moves it:
	# an aileron for both of the pieces of wing it spans.
	var made_surfaces: Array = []
	for surface: Dictionary in surfaces:
		var kit: Kit = surface["kit"]
		var hinge: Vector3 = surface["at"]
		var mix := PackedVector2Array()
		var throw := 0.0
		var count := 0
		for panel: Dictionary in panels:
			if (panel["mix"] as PackedVector2Array).is_empty():
				continue
			var at: Vector3 = (panel["at"] as Vector3) * 1000.0
			var normal: Vector3 = panel["normal"]
			var name := "rudder"
			if normal.y > 0.7:
				name = ("left " if at.x < 0.0 else "right ") + ("aileron" if at.z < 300.0 else "elevator")
			if name == surface["name"]:
				mix = panel["mix"]
				throw = panel["throw"]
				count += 1
		counts[surface["name"]] = Vector2i(kit.triangles(), kit._v.size())
		triangles += kit.triangles()
		made_surfaces.append({"name": surface["name"], "mesh": kit.mesh(), "at": hinge * 0.001, "axis": surface["axis"], "sense": surface["sense"],
				"mix": mix, "throw": throw, "panels": count})

	return {
		"body": k.mesh(true),
		"clear": clear.mesh(),
		"clear_material": clear_material,
		"spinner": spinner.mesh(),
		# Clockwise seen from ahead first, as the layout's +1 turns it.
		"props": props,
		"blade": PROP,
		"surfaces": made_surfaces,
		"camera_at": (LENS + Vector3(0.0, 0.0, -8.5)) * 0.001,
		"camera_tilt": 0.0,
		"triangles": triangles,
		"counts": counts,
	}


## Put it together in `model` (a drone_model.gd, whose `size` and
## `_blur_speed` its `setup_aerobat` has set): the body and the canopy, each
## control surface on a hinge of its own with what moves it (as
## `set_surfaces` reads it), and the propeller on a mount turned to the nose
## with the spinner, the blades and the disc they blur into.
static func assemble(model, shape: Dictionary, layout: PackedVector4Array, prop_radius: float) -> void:
	var made := Kit.once(["aerobat", shape, layout, prop_radius], build.bind(shape, layout, prop_radius))
	model._blade_alpha = 1.0
	model.camera_at = made["camera_at"]
	model.camera_tilt = made["camera_tilt"]
	model._add(made["body"], Vector3.ZERO, Kit.paint_material())
	model._add(made["clear"], Vector3.ZERO, made["clear_material"])
	for surface: Dictionary in made["surfaces"]:
		var hinge := Node3D.new()
		hinge.name = (surface["name"] as String).capitalize().replace(" ", "")
		hinge.position = surface["at"]
		for key: String in ["axis", "mix", "throw", "sense"]:
			hinge.set_meta(key, surface[key])
		model.add_child(hinge)
		model._into = hinge
		model._add(surface["mesh"], Vector3.ZERO, Kit.paint_material())
		model._into = model
		# Once for each of the sim's panels it is.
		for n in int(surface["panels"]):
			model._flaps.append(hinge)
	var rotor := layout[0]
	var mount := Node3D.new()
	mount.position = Vector3(rotor.x, rotor.y, rotor.z)
	mount.rotation_degrees.x = -90.0
	model.add_child(mount)
	var prop := Node3D.new()
	mount.add_child(prop)
	model._into = prop
	model._add(made["spinner"], Vector3.ZERO, Kit.paint_material())
	var blade_mat: StandardMaterial3D = model._mat(made["blade"], 0.4, 0.0)
	blade_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	blade_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	model._add(made["props"][0 if rotor.w > 0.0 else 1], Vector3.ZERO, blade_mat)
	model._props.append(prop)
	model._blades.append(blade_mat)
	model._into = mount
	model._disc(prop_radius, 0.0015, made["blade"])
	model._into = model
	model._turns = PackedFloat32Array([0.0])
	model._layout = layout


## A point of the fuselage's skin at `z`, the share `t` of the way round
## from the top (a quarter: the right side).
static func _fuse(z: float, t: float) -> Vector3:
	var top := Kit.table(FUSE_TOP, z)
	var belly := Kit.table(FUSE_BELLY, z)
	var wide := Kit.table(FUSE_WIDE, z)
	var e := 2.0 / Kit.table(FUSE_SQUARE, z)
	var a := TAU * t
	var s := sin(a)
	var c := cos(a)
	return Vector3(wide * signf(s) * pow(absf(s), e), (top if c > 0.0 else belly) * signf(c) * pow(absf(c), e), z)


## The skin from `t0` to `t1` round, over the stations `zs`.
static func _arc(k: Kit, zs: PackedFloat32Array, t0: float, t1: float) -> void:
	var m := maxi(2, ceili((t1 - t0) * RING))
	var points := PackedVector3Array()
	for z in zs:
		for j in m + 1:
			points.append(_fuse(z, lerpf(t0, t1, float(j) / m)))
	k.place()
	k.grid(points, m + 1, false)


## `count` + 1 stations from `a` to `b`.
static func _range(a: float, b: float, count: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for i in count + 1:
		out.append(lerpf(a, b, float(i) / count))
	return out


## Half the thickness of a symmetrical section (NACA 4-digit, with a closed
## trailing edge) of thickness `t`, at `x` along the chord, in chords.
static func _half(x: float, t: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return 5.0 * t * (0.2969 * sqrt(x) - 0.1260 * x - 0.3516 * x * x + 0.2843 * x * x * x - 0.1036 * x * x * x * x)


## The section of what is fixed of a surface at `s` along its span (along
## x; up is y, back z from the quarter chord): from the leading edge to
## `end` of the chord, where it is cut square.
static func _fixed(s: float, c: float, t: float, end: float, n := 14) -> PackedVector3Array:
	var top := PackedVector3Array()
	for k in n + 1:
		var x := end * (1.0 - cos(0.5 * PI * (1.0 - float(k) / n)))
		top.append(Vector3(s, _half(x, t) * c, (x - 0.25) * c))
	var ring := PackedVector3Array([top[0]])
	ring.append_array(top)
	for k in range(n - 1, -1, -1):
		ring.append(Vector3(top[k].x, -top[k].y, top[k].z))
	ring.append(ring[-1])
	return ring


## The section of a control surface hinged at `hinge` of the chord: a nose
## round about the hinge line (so that it turns far without a gap opening),
## back to the trailing edge, or cut square at `back`.
static func _moving(s: float, c: float, t: float, hinge: float, back := 1.0, n := 10, nose := 8) -> PackedVector3Array:
	var r := _half(hinge, t) * c
	var top := PackedVector3Array()
	for k in n + 1:
		var x := lerpf(back, hinge, float(k) / n)
		top.append(Vector3(s, maxf(_half(x, t) * c, 0.3), (x - 0.25) * c))
	var ring := PackedVector3Array([top[0]])
	ring.append_array(top)
	for k in range(1, nose):
		var phi := PI * k / nose
		ring.append(Vector3(s, r * cos(phi), (hinge - 0.25) * c - r * sin(phi)))
	for k in range(n, -1, -1):
		ring.append(Vector3(top[k].x, -top[k].y, top[k].z))
	ring.append(ring[-1])
	return ring


## Sections `ring` (a Callable of the place along the span) lofted along a
## span in bands of colour: `bands` holds [from, to, colour], in order out
## along +x. `cuts` are places along the span that must be a station (where
## a tip begins to round off). The ends are closed.
static func _banded(k: Kit, bands: Array, ring: Callable, cuts: Array, cap_start := true, cap_end := true) -> void:
	for b in bands.size():
		var band: Array = bands[b]
		var from: float = band[0]
		var to: float = band[1]
		var count := maxi(1, ceili((to - from) / STEP))
		var spans: Array = []
		for i in count + 1:
			spans.append(lerpf(from, to, float(i) / count))
		for cut: float in cuts:
			if cut > from + 0.4 and cut < to - 0.4:
				spans.append(cut)
		spans.sort()
		var rings: Array[PackedVector3Array] = []
		for s: float in spans:
			rings.append(ring.call(s))
		if b == 0 and cap_start:
			rings.push_front(rings[0])
			rings.push_front(_closed(rings[0]))
		if b == bands.size() - 1 and cap_end:
			rings.append(rings[-1])
			rings.append(_closed(rings[-1]))
		var points := PackedVector3Array()
		for one in rings:
			points.append_array(one)
		k.paint(band[2], 0.35, 0.0)
		k.grid(points, rings[0].size())


## The same bands on the other side, out along -x.
static func _mirrored(bands: Array) -> Array:
	var out: Array = []
	for b in range(bands.size() - 1, -1, -1):
		out.append([-float(bands[b][1]), -float(bands[b][0]), bands[b][2]])
	return out


## A section drawn together to its middle: what closes an end.
static func _closed(ring: PackedVector3Array) -> PackedVector3Array:
	var middle := Vector3.ZERO
	for p in ring:
		middle += p
	middle /= ring.size()
	var small := PackedVector3Array()
	for p in ring:
		small.append(middle + (p - middle) * 1.0e-3)
	return small


## A smooth surface turned about the up axis through `profile` (radius,
## height), walked with the outside on its right.
static func _turned(k: Kit, profile: PackedVector2Array, segments: int) -> void:
	var points := PackedVector3Array()
	for p in profile:
		for s in segments:
			var a := TAU * s / segments
			points.append(Vector3(maxf(p.x, 1.0e-3) * cos(a), p.y, maxf(p.x, 1.0e-3) * sin(a)))
	k.grid(points, segments)
