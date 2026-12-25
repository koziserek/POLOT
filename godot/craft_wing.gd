extends RefCounted
## The flying wing as it is drawn: a 1.1 m FPV foam wing of the class of the
## Sonicmodell AR Wing Pro, the ZOHD Dart XL and the Reptile S1100 (none of
## them copied: the planform is the sim's). Made here from measures
## (millimetres) with craft_kit.gd; drone_model.gd puts it together.
##
## The wing comes from the sim's own panels (`wing()` in
## crates/core/src/airframe.rs, as `Drone.get_plane_shape()` hands them
## over): the quarter-chord line, the chords, the 26 degree sweep, the 3
## degree dihedral and the twist (each streamwise section is set at the
## panel's incidence, carried on from 3.4 degrees at the root to 0.1 at
## the tip) are fitted
## through the panels' centres, so the drawn wing is the flown one. The
## elevons are the sim's: the outer two thirds of each half, the aft quarter
## of the chord, hinged on the top skin at 75 % chord. The winglets are the
## sim's tip panels; the belly skid stands on the sim's three belly contact
## points (its bottom is their centres less the contact radius, so the
## model stands level at the sim's stance of 65 mm); the tow hook is the
## sim's, a wire hook under the nose; the pusher turns at the sim's motor.
##
## The parts, real sizes (from memory of the class, not measured):
## - Wing: EPP, a reflexed section (NACA 00xx thickness, 9.5 % at the root
##   to 8.5 % at the tip, an S-shaped camber line of about 0.9 % that turns
##   the trailing edge up), rounded tips blended into the winglets.
## - Pod: 120 mm wide, 110 mm deep, 440 mm long, blended into the wing's
##   root with a fillet; a foam hatch with a lip over the 4S 3000 mAh pack;
##   a NACA cooling inlet; a GPS (BN-880 class, 28 x 28 x 10) on the back
##   of the pod; a VTX antenna (Lumenier AXII-like stubby on an SMA) raked
##   back on top; the receiver's ELRS dipole taped to the left winglet.
## - Nose: a TPU nose cap with the FPV camera (19 mm micro, M12 lens) in it,
##   looking straight ahead (0 degrees, as the sim's model had it); the tow
##   hook under it; a second camera (a 34 x 22 x 14 thumb-size HD camera) on
##   a printed wedge mount on top of the nose.
## - Elevons: foam, bevelled underneath, hinged with tape on top; a
##   nylon horn on each, a 1.2 mm pushrod with a Z-bend from a 9 g servo
##   laid in the wing whose arm stands out of the top skin; tape over the
##   servo lead's channel.
## - Belly skid: 9 mm plastic, 114 mm wide at the front, turned up like a
##   ski, four nylon screws.
## - Motor: a 2216 1400 KV outrunner on an X-mount on a plywood firewall at
##   the back of the pod; the bell turns (with cooling openings showing the
##   windings), with a prop adapter and a bullet nut.
## - Propeller: a fixed 7x6 thin-electric two-blade pusher (APC E-like
##   planform: narrow root, widest at half radius, rounded tip; pitch for 6
##   inches a turn), grey-tan nylon.
## - Lights: red LED on the left winglet, green on the right, a white strobe
##   under the motor, the GPS's blue fix LED.
##
## Colours: the sim's PLANE_PAINT for the wing: the pod near black
## (0.10, 0.10, 0.11), the wing dark grey EPP (0.16, 0.16, 0.18), the
## elevons and the tape trim yellow (0.95, 0.85, 0.10): yellow tape along
## the leading edges, a yellow band under each half to tell the top from
## the bottom, a tab on the hatch.
##
## Counts (printed by tools/preview_craft_wing.gd): body 25,004 triangles /
## 17,543 vertices (and LODs of it), each elevon 1,996 / 1,452, the bell 1,660,
## the propeller 664; 31,320 in all. Draw calls: body 1, elevons 2, bell 1,
## propeller 1, blur disc 1: six.
##
## (The sim's propeller, 89 mm in radius on a hub 65 mm above the ground,
## reaches 24 mm below the floor when the wing stands on its belly. The
## real wings of this class have the same fixed prop reaching below the
## belly: they are thrown, not taken off, and landed with the motor braked,
## where the ground knocks the two blades level. So the drawn prop comes to
## rest level whenever it stops (`rests_level`, drone_model.gd's `update`);
## turning, on the ground, its disc still dips into it, as the real one
## would strike.)
##
## What moves: the two elevons, each about its own hinge line (top skin,
## 75 % chord, swept 17 degrees) by `set_surfaces` as the other planes'
## surfaces are: the deflection is the sim's mix of the roll and pitch
## channels (each worth 0.14 rad of angle of attack, held to 0.21) times
## FLAP_ANGLE. The bell and propeller turn about the motor's axis, along
## the nose, by `update`.
##
## Integration into drone_model.gd (main.gd's build_model calls
## `built.setup_wing(craft.get_plane_shape(), craft.get_rotor_layout(),
## craft.get_prop_radius())` when `craft.get_airframe() == "wing"`, before
## the `elif craft.is_plane()` branch):
##
##   const Wing := preload("res://craft_wing.gd")
##
##   ## The flying wing, from the sim's own measures of it.
##   func setup_wing(shape: Dictionary, layout: PackedVector4Array, prop_radius: float) -> void:
##   	var made := Wing.build(shape, layout, prop_radius)
##   	_assemble(made, layout, prop_radius)
##   	size = 0.5 * float(shape["span"]) / RACER_REACH
##   	_add_surfaces(made)
##
##   ## A drawn craft's control surfaces: each mesh on a hinge of its own,
##   ## moved by `set_surfaces` with the sim's mix. (One hinge stands for
##   ## each of the sim's panels it spans.)
##   func _add_surfaces(made: Dictionary) -> void:
##   	for surface: Dictionary in made.get("surfaces", []):
##   		var hinge := Node3D.new()
##   		hinge.position = surface["hinge"]
##   		hinge.set_meta("axis", surface["axis"])
##   		hinge.set_meta("mix", surface["mix"])
##   		hinge.set_meta("throw", surface["throw"])
##   		hinge.set_meta("sense", 1.0)
##   		add_child(hinge)
##   		_into = hinge
##   		_add(surface["mesh"], -(surface["hinge"] as Vector3), Kit.paint_material())
##   		_into = self
##   		for p in int(surface["panels"]):
##   			_flaps.append(hinge)
##
## and in `_assemble`, after `add_child(mount)`, for a propeller that lies
## along the nose:
##
##   	if made.get("pusher", false):
##   		mount.rotation_degrees.x = -90.0
##
## (The tests' count of surfaces, `_flaps.size() == surfaces`, holds: each
## hinge is in `_flaps` once for each of the sim's two panels it covers.
## tests/plane_model_test.gd builds every plane but "plane" with
## `setup_plane_from`: for "wing" it should call `setup_wing(shape, layout,
## drone.get_prop_radius())` instead, as main.gd will.)

const Kit := preload("res://craft_kit.gd")

# Colours (sRGB): change them here. The first three are PLANE_PAINT's.
const POD := Color(0.10, 0.10, 0.11)
const FOAM := Color(0.16, 0.16, 0.18)
const TRIM := Color(0.95, 0.85, 0.10)
const TAPE_CLEAR := Color(0.22, 0.22, 0.24)
const HATCH := Color(0.12, 0.12, 0.13)
const SKID := Color(0.05, 0.05, 0.055)
const NYLON := Color(0.88, 0.87, 0.82)
const TPU := Color(0.045, 0.045, 0.05)
const SERVO := Color(0.04, 0.04, 0.045)
const HORN := Color(0.92, 0.92, 0.90)
const WIRE_STEEL := Color(0.62, 0.63, 0.65)
const PLY := Color(0.72, 0.58, 0.40)
const ALUMINIUM := Color(0.70, 0.71, 0.74)
const MOTOR_BELL := Color(0.08, 0.08, 0.09)
const MOTOR_RING := Color(0.80, 0.12, 0.10)
const MOTOR_WINDING := Color(0.72, 0.38, 0.16)
const CAMERA := Color(0.03, 0.03, 0.035)
const GLASS := Color(0.03, 0.04, 0.08)
const ANTENNA := Color(0.04, 0.04, 0.045)
const ANTENNA_CAP := Color(0.10, 0.30, 0.75)
const GOLD := Color(0.85, 0.66, 0.25)
const GPS_CASE := Color(0.06, 0.06, 0.065)
const GPS_PATCH := Color(0.78, 0.70, 0.55)
const INLET := Color(0.02, 0.02, 0.025)
const LIGHT_LEFT := Color(1.0, 0.06, 0.03)
const LIGHT_RIGHT := Color(0.05, 1.0, 0.15)
const LIGHT_WHITE := Color(1.0, 0.95, 0.85)
const LIGHT_GPS := Color(0.15, 0.35, 1.0)
const PROP := Color(0.55, 0.52, 0.46)

# Measures, mm. The section's (where the hinge lies, how thick, how
# reflexed) are the Plan's, below.
## How far in from the root the wing's own skin starts (inside the pod).
const WING_FROM := 30.0
## The motor: 2216, its prop on the sim's hub.
const BELL_RADIUS := 13.9
## The FPV camera's tilt, degrees up.
const LENS_TILT := 0.0


## The meshes of it: `shape` is `Drone.get_plane_shape()`, `layout`
## `Drone.get_rotor_layout()`, `prop_radius` in metres as the sim gives it.
static func build(shape: Dictionary, layout: PackedVector4Array, prop_radius: float) -> Dictionary:
	var plan := Plan.new(shape)
	var k := Kit.new()
	var hub := Vector3(layout[0].x, layout[0].y, layout[0].z) * 1000.0
	var radius := prop_radius * 1000.0
	var hinge := Plan.HINGE
	var gap := Plan.GAP

	# The wing, both halves: the inner third its whole chord, the outer two
	# thirds to the hinge line, a tip block, the winglet.
	for side: float in [-1.0, 1.0]:
		k.place()
		k.paint(FOAM, 0.85)
		var inner: Array[PackedVector3Array] = []
		for s in _steps(WING_FROM, plan.elevon_from - 1.0, 9):
			inner.append(plan.ring(side, s, 0.0, 0.0, 1.0, 1.0))
		_skin(k, inner)
		var outer: Array[PackedVector3Array] = []
		for s in _steps(plan.elevon_from - 1.0, plan.elevon_to + 1.0, 16):
			outer.append(plan.ring(side, s, 0.0, 0.0, hinge - gap, hinge - gap - 0.01))
		_skin(k, outer)
		var tip: Array[PackedVector3Array] = []
		for s in _steps(plan.elevon_to + 1.0, plan.half_span - 2.0, 3):
			tip.append(plan.ring(side, s, 0.0, 0.0, 1.0, 1.0))
		tip.append(plan.ring(side, plan.half_span - 0.7, 0.0, 0.0, 1.0, 1.0, 0.6))
		tip.append(plan.ring(side, plan.half_span, 0.0, 0.0, 1.0, 1.0, 0.25))
		_skin(k, tip)
		_winglet(k, plan, side)

		# Tape: yellow along the leading edge, a yellow band underneath,
		# clear over the hinge's fixed side and over the servo lead.
		k.place()
		k.paint(TRIM, 0.45)
		plan.tape(k, side, 70.0, plan.half_span - 3.0, 0.0, 0.07, 0)
		plan.tape(k, side, 0.62 * plan.half_span, 0.70 * plan.half_span, 0.07, hinge - gap - 0.012, -1)
		k.paint(TAPE_CLEAR, 0.25)
		plan.tape(k, side, plan.elevon_from, plan.elevon_to, hinge - 0.05, hinge - gap, 1)
		plan.tape(k, side, 75.0, plan.servo_at + 8.0, 0.50, 0.535, 1)

		# The servo in the wing, its arm out of the top skin, the pushrod to
		# the elevon's horn.
		_servo(k, plan, side)

	# The pod, blended into the wing's root.
	k.place()
	k.paint(POD, 0.75)
	var pod: Array[PackedVector3Array] = []
	for z in plan.pod_stations():
		pod.append(plan.pod_ring(z))
	_skin(k, pod)

	# The hatch over the pack: a lid standing a little proud, with a lip,
	# and a yellow tab to lift it by. The cooling inlet behind it.
	k.paint(HATCH, 0.8)
	plan.pod_patch(k, plan.nose + 52.0, plan.nose + 218.0, 0.55, PI - 0.55, 1.4)
	k.paint(TRIM, 0.45)
	plan.pod_patch(k, plan.nose + 205.0, plan.nose + 224.0, 1.35, PI - 1.35, 1.9)
	k.paint(INLET, 0.9)
	plan.pod_patch(k, plan.nose + 246.0, plan.nose + 282.0, 1.40, PI - 1.40, 0.3, true)

	# The belly skid: a ski of plastic on the sim's belly contact points.
	_skid(k, plan)

	# The nose: the camera in its TPU cap, the tow hook under it, the
	# second camera on its wedge on top.
	var lens := _nose(k, plan)

	# The GPS on the back of the pod, the VTX antenna on top, raked back.
	var gps_z := plan.nose + 310.0
	var gps_y := plan.pod_top(gps_z)
	k.place(Vector3(0.0, gps_y + 2.0, gps_z))
	k.paint(GPS_CASE, 0.6)
	k.box(Vector3(28.0, 8.0, 28.0), 3.0, 1.2)
	k.place(Vector3(0.0, gps_y + 6.2, gps_z))
	k.paint(GPS_PATCH, 0.5)
	k.box(Vector3(18.0, 1.2, 18.0), 0.6, 0.3)
	k.place(Vector3(0.0, gps_y + 6.8, gps_z))
	k.paint(ALUMINIUM, 0.3, 0.9)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(1.6, 0.0), Vector2(1.6, 0.4), Vector2(0.0, 0.4)]), 10)
	k.place(Vector3(9.5, gps_y + 6.2, gps_z + 10.5))
	k.paint(LIGHT_GPS, 0.4, 0.0, Kit.GLOW)
	k.box(Vector3(2.4, 1.0, 1.6), 0.3)
	var rake := deg_to_rad(28.0)
	var antenna_z := plan.nose + 362.0
	k.place(Vector3(0.0, plan.pod_top(antenna_z) - 1.5, antenna_z), Vector3(0.0, cos(rake), sin(rake)))
	k.paint(GOLD, 0.3, 0.9)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(5.0, 0.0), Vector2(5.0, 2.5), Vector2(4.0, 3.0), Vector2(4.0, 9.0), Vector2(0.0, 9.0)]), 6)
	k.paint(ANTENNA, 0.6)
	k.lathe(PackedVector2Array([Vector2(0.0, 9.0), Vector2(3.4, 9.0), Vector2(3.4, 14.0), Vector2(2.6, 15.0), Vector2(2.6, 30.0), Vector2(0.0, 30.0)]), 12)
	k.paint(ANTENNA_CAP, 0.5)
	k.lathe(PackedVector2Array([Vector2(0.0, 29.0), Vector2(8.5, 29.0), Vector2(9.5, 31.5), Vector2(9.5, 34.5), Vector2(8.0, 37.5), Vector2(4.0, 39.5), Vector2(0.0, 40.0)]), 18, true, false)

	# The motor's still parts: the plywood firewall on the back of the pod,
	# the X-mount and its screws, the base and the windings in the bell.
	# Measured along the motor's axis from the prop's middle, forward (the
	# axis is the sim's: along the nose).
	var tail := plan.pod_tail
	var mount_y := hub.z - tail
	var axis := Basis(Vector3.RIGHT, -0.5 * PI)
	k.at = Transform3D(axis, hub)
	k.paint(PLY, 0.8)
	k.at = Transform3D(axis, hub + axis * Vector3(0.0, mount_y - 1.5, 0.0))
	k.box(Vector3(38.0, 3.0, 38.0), 4.0, 0.5)
	k.at = Transform3D(axis, hub)
	k.paint(ALUMINIUM, 0.35, 0.85)
	var cross: Array = [Kit.circle(Vector2.ZERO, 9.0, 24)]
	var cross_holes: Array = [Kit.circle(Vector2.ZERO, 4.0, 12)]
	for a in 4:
		var turn := 0.25 * PI + 0.5 * PI * a
		cross.append(Kit.slot(Vector2.ZERO, Vector2.from_angle(turn) * 17.0, 3.6, 6))
		cross_holes.append(Kit.circle(Vector2.from_angle(turn) * 15.0, 1.6, 8))
	k.extrude(Kit.joined(cross), mount_y - 5.6, mount_y - 3.0, 0.3, cross_holes)
	k.paint(Color(0.2, 0.2, 0.22), 0.35, 0.9)
	for a in 4:
		var at := Vector2.from_angle(0.25 * PI + 0.5 * PI * a) * 15.0
		k.at = Transform3D(axis, hub) * Transform3D(Basis.IDENTITY, Vector3(at.x, 0.0, at.y))
		k.lathe(PackedVector2Array([Vector2(0.0, mount_y - 6.8), Vector2(2.6, mount_y - 6.8), Vector2(2.6, mount_y - 5.6), Vector2(0.0, mount_y - 5.6)]), 6)
	k.at = Transform3D(axis, hub)
	k.paint(ALUMINIUM, 0.35, 0.85)
	k.lathe(PackedVector2Array([Vector2(0.0, 28.6), Vector2(BELL_RADIUS - 0.3, 28.6), Vector2(BELL_RADIUS - 0.3, 30.6), Vector2(10.5, mount_y - 5.6), Vector2(0.0, mount_y - 5.6)]), 32)
	k.paint(MOTOR_WINDING, 0.45, 0.7)
	k.lathe(PackedVector2Array([Vector2(0.0, 10.4), Vector2(11.6, 10.4), Vector2(11.6, 28.6), Vector2(0.0, 28.6)]), 24)
	# The motor's three leads into the pod under the firewall, and the strobe.
	k.place()
	for w in 3:
		k.paint([Color(0.75, 0.08, 0.05), Color(0.05, 0.05, 0.05), Color(0.90, 0.75, 0.10)][w], 0.5)
		var x := 3.0 * (w - 1)
		var from := Vector3(x, -10.0, hub.z - 30.5)
		k.wire(Kit.smooth(PackedVector3Array([from, from + Vector3(0.0, -6.0, -2.0), Vector3(x, -20.5, tail + 2.0), Vector3(x, -18.0, tail - 6.0)]), 3), 0.8, 6)
	k.place(Vector3(0.0, -20.6, tail + 4.5))
	k.paint(LIGHT_WHITE, 0.4, 0.0, Kit.GLOW)
	k.box(Vector3(8.0, 2.4, 2.4), 0.4)

	# The elevons: each its own mesh, about its hinge line.
	var surfaces: Array = []
	for side: float in [-1.0, 1.0]:
		surfaces.append(_elevon(plan, side))

	# What turns with the propeller: the bell with its cooling openings
	# (the windings show through), the shaft and the prop adapter. Along
	# the motor's axis from the prop's middle, forward.
	var bell := Kit.new()
	bell.paint(MOTOR_BELL, 0.35, 0.8)
	bell.lathe(PackedVector2Array([Vector2(BELL_RADIUS - 0.9, 10.0), Vector2(BELL_RADIUS, 10.0), Vector2(BELL_RADIUS, 28.3), Vector2(BELL_RADIUS - 0.9, 28.3)]), 36)
	bell.paint(MOTOR_RING, 0.4, 0.7)
	bell.lathe(PackedVector2Array([Vector2(BELL_RADIUS - 0.2, 21.0), Vector2(BELL_RADIUS + 0.15, 21.0), Vector2(BELL_RADIUS + 0.15, 24.0), Vector2(BELL_RADIUS - 0.2, 24.0)]), 36)
	var openings: Array = [Kit.circle(Vector2.ZERO, 3.6, 12)]
	for s in 6:
		var opening := PackedVector2Array()
		for step in 5:
			opening.append(Vector2.from_angle(TAU * s / 6.0 + deg_to_rad(-20.0 + 10.0 * step)) * 11.6)
		for step in 3:
			opening.append(Vector2.from_angle(TAU * s / 6.0 + deg_to_rad(14.0 - 14.0 * step)) * 6.0)
		openings.append(opening)
	bell.paint(MOTOR_BELL, 0.35, 0.8)
	bell.extrude(Kit.circle(Vector2.ZERO, BELL_RADIUS, 36), 8.4, 10.2, 0.4, openings)
	bell.paint(ALUMINIUM, 0.3, 0.9)
	bell.lathe(PackedVector2Array([Vector2(0.0, 6.0), Vector2(2.5, 6.0), Vector2(2.5, 10.0), Vector2(0.0, 10.0)]), 10)
	bell.lathe(PackedVector2Array([Vector2(0.0, 4.6), Vector2(6.0, 4.6), Vector2(6.0, 6.2), Vector2(4.2, 8.4), Vector2(0.0, 8.4)]), 16)

	# The propeller: a 7x6 thin electric, two blades, the adapter's bullet
	# nut behind it. Pitched to push along the axis (forward) turning as
	# the layout's +1 does.
	var prop := Kit.new()
	prop.paint(PROP, 0.5)
	prop.lathe(PackedVector2Array([Vector2(0.0, -4.6), Vector2(6.8, -4.6), Vector2(6.8, 4.6), Vector2(0.0, 4.6)]), 20)
	for b in 2:
		prop.at = Transform3D(Basis(Vector3.UP, PI * b), Vector3.ZERO)
		prop.blade(6.0, radius,
			[[6.0, 9.0], [15.0, 13.5], [30.0, 18.0], [45.0, 19.4], [60.0, 17.6], [72.0, 14.2], [radius - 5.0, 10.4], [radius - 1.5, 6.2], [radius, 2.4]],
			[[6.0, 52.0], [15.0, 50.0], [25.0, 44.0], [40.0, 31.2], [55.0, 23.8], [70.0, 19.1], [radius, 15.2]],
			[[6.0, 0.0], [45.0, 0.8], [radius, 4.0]], 1.0 if layout[0].w > 0.0 else -1.0)
	prop.at = Transform3D.IDENTITY
	prop.paint(ALUMINIUM, 0.3, 0.9)
	prop.lathe(PackedVector2Array([Vector2(0.0, -14.0), Vector2(1.6, -13.4), Vector2(3.6, -11.0), Vector2(5.2, -6.6), Vector2(5.2, -4.6), Vector2(0.0, -4.6)]), 16, true, false)
	var prop_mesh := prop.mesh()

	var elevon_kit: Kit = surfaces[0]["kit"]
	var counts := {
		"body": k.triangles(), "body_vertices": k._v.size(),
		"elevon": elevon_kit.triangles(), "elevon_vertices": elevon_kit._v.size(),
		"bell": bell.triangles(), "prop": prop.triangles(),
	}
	for surface: Dictionary in surfaces:
		surface.erase("kit")
	var looks := Vector3(0.0, sin(deg_to_rad(LENS_TILT)), -cos(deg_to_rad(LENS_TILT)))
	return {
		"body": k.mesh(true),
		"bell": bell.mesh(),
		# One pusher: the same propeller whichever way the layout turns it
		# (its blades are pitched for the layout's own direction).
		"props": [prop_mesh, prop_mesh],
		"front": PROP,
		"rear": PROP,
		"blade_alpha": 1.0,
		"pusher": true,
		"rests_level": true,
		"surfaces": surfaces,
		"camera_at": (lens + looks * 9.6) * 0.001,
		"camera_tilt": LENS_TILT,
		"triangles": int(counts["body"]) + 2 * int(counts["elevon"]) + int(counts["bell"]) + int(counts["prop"]),
		"counts": counts,
	}


## `count` points evenly from `a` to `b`.
static func _steps(a: float, b: float, count: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for i in count:
		out.append(lerpf(a, b, float(i) / (count - 1)))
	return out


## Rings, one after another, joined into a closed skin with flat ends.
static func _skin(k: Kit, rings: Array[PackedVector3Array]) -> void:
	var cols := rings[0].size()
	var points := PackedVector3Array()
	points.append_array(_shrunk(rings[0]))
	points.append_array(rings[0])
	for ring in rings:
		points.append_array(ring)
	points.append_array(rings[-1])
	points.append_array(_shrunk(rings[-1]))
	var m := rings.size() >> 1
	k.grid(points, cols, true, not _outward(rings[m], rings[mini(m + 1, rings.size() - 1)], rings[maxi(m - 1, 0)]))


## Whether a skin made of rings like `ring` (between `before` and `after`)
## faces out without being flipped, as `grid` makes it.
static func _outward(ring: PackedVector3Array, after: PackedVector3Array, before: PackedVector3Array) -> bool:
	var middle := Vector3.ZERO
	for p in ring:
		middle += p
	middle /= ring.size()
	var sum := 0.0
	var n := ring.size()
	for c in n:
		var normal := (after[c] - before[c]).cross(ring[(c + 1) % n] - ring[(c + n - 1) % n])
		sum += normal.dot(ring[c] - middle)
	return sum > 0.0


static func _shrunk(ring: PackedVector3Array) -> PackedVector3Array:
	var middle := Vector3.ZERO
	for p in ring:
		middle += p
	middle /= ring.size()
	var small := PackedVector3Array()
	for p in ring:
		small.append(middle + (p - middle) * 1.0e-4)
	return small


## The winglet on the tip: the sim's tip panel, a thin symmetrical section
## swept back, with a rounded top; its light and (on the left) the
## receiver's antenna.
static func _winglet(k: Kit, plan: Plan, side: float) -> void:
	var x := side * (plan.half_span - 3.0)
	var rings: Array[PackedVector3Array] = []
	var heights := plan.winglet_heights()
	for i in heights.size():
		var y := heights[i]
		var front := plan.winglet_front(y)
		var back := plan.winglet_back(y)
		var squash := 1.0
		if i == heights.size() - 2:
			front += 6.0
			squash = 0.6
		elif i == heights.size() - 1:
			front += 18.0
			back -= 4.0
			squash = 0.22
		var ring := PackedVector3Array()
		for p in Plan.section_points(0.0, 0.0, 1.0, 1.0):
			var half := maxf(0.5 * 0.08 * Plan.naca(p.x) * (back - front), Plan.TE_HALF) * squash
			ring.append(Vector3(x + half * p.y, y, lerpf(front, back, p.x)))
		rings.append(ring)
	k.paint(FOAM, 0.85)
	_skin(k, rings)
	# The light: on the winglet's outer face near the top, red on the left.
	var light_y := heights[-1] - 28.0
	var light_chord := plan.winglet_back(light_y) - plan.winglet_front(light_y)
	var skin := maxf(0.5 * 0.08 * Plan.naca(24.0 / light_chord) * light_chord, Plan.TE_HALF)
	k.place(Vector3(side * (plan.half_span - 3.0 + skin + 0.5), light_y, plan.winglet_front(light_y) + 24.0))
	k.paint(LIGHT_LEFT if side < 0.0 else LIGHT_RIGHT, 0.4, 0.0, Kit.GLOW)
	k.box(Vector3(1.8, 6.0, 14.0), 0.8, 0.3)
	if side < 0.0:
		# The receiver's dipole, taped upright to the winglet's inner face,
		# its lead along the wing's top to the pod.
		var base := heights[0] + 24.0
		var z := 0.5 * (plan.winglet_front(base + 30.0) + plan.winglet_back(base + 30.0)) + 4.0
		var inside := x + 4.2
		k.place()
		k.paint(ANTENNA, 0.6)
		k.wire(PackedVector3Array([Vector3(inside, base, z), Vector3(inside, base + 30.0, z + 4.0)]), 0.9, 6)
		k.paint(Color(0.85, 0.85, 0.82), 0.6)
		k.wire(PackedVector3Array([Vector3(inside, base + 30.0, z + 4.0), Vector3(inside, base + 60.0, z + 8.0)]), 0.6, 6)
		k.paint(TAPE_CLEAR, 0.25)
		k.place(Vector3(inside + 0.2, base + 22.0, z + 3.0))
		k.box(Vector3(0.8, 12.0, 14.0), 0.3)


## A servo laid in the wing ahead of the elevon, its arm standing out of the
## top skin, the pushrod back to the horn.
static func _servo(k: Kit, plan: Plan, side: float) -> void:
	var s := plan.servo_at
	var arm_root := plan.surface(side, s, plan.servo_chord, 1.0, 0.0)
	var up := plan.normal(side, s, plan.servo_chord, 1.0)
	var aft := plan.pushrod_dir(side)
	var across := up.cross(aft).normalized()
	aft = across.cross(up).normalized()
	var lay := Basis(aft, up, aft.cross(up))
	# The case, flush, with its ears and their screws.
	k.at = Transform3D(lay, arm_root - aft * 5.5 - up * 0.3)
	k.paint(SERVO, 0.5)
	k.box(Vector3(23.0, 1.6, 12.4), 1.0, 0.3)
	k.at = Transform3D(lay, arm_root - aft * 5.5 - up * 0.5)
	k.box(Vector3(32.5, 1.0, 12.0), 1.5)
	k.paint(Color(0.3, 0.3, 0.32), 0.4, 0.8)
	for e: float in [-1.0, 1.0]:
		k.at = Transform3D(lay, arm_root - aft * (5.5 - e * 14.0))
		k.lathe(PackedVector2Array([Vector2(0.0, -0.1), Vector2(1.3, -0.1), Vector2(1.1, 0.5), Vector2(0.0, 0.5)]), 8)
	# The output boss and the arm, upright along the pushrod.
	k.paint(HORN, 0.55)
	k.at = Transform3D(lay, arm_root)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(3.0, 0.0), Vector2(3.0, 1.2), Vector2(0.0, 1.2)]), 12)
	var arm := Kit.joined([Kit.circle(Vector2(0.0, 2.6), 3.2, 16), Kit.slot(Vector2(0.0, 2.6), Vector2(0.0, 14.0), 1.9, 6)])
	var holes: Array = [Kit.circle(Vector2(0.0, 8.5), 0.7, 6), Kit.circle(Vector2(0.0, 11.0), 0.7, 6), Kit.circle(Vector2(0.0, 13.3), 0.7, 6)]
	_upright(k, arm, holes, 1.4, aft, up, arm_root)
	# The pushrod: from the arm's outer hole, a Z-bend there, to the horn's
	# middle hole.
	var from := arm_root + up * 13.3
	var to := plan.horn_hole(side)
	var along := (to - from).normalized()
	k.place()
	k.paint(WIRE_STEEL, 0.3, 0.9)
	var bend := across * signf(across.x) * -side
	k.wire(PackedVector3Array([from + bend * 2.2, from, from + along * 3.0, to - along * 2.0, to + bend * 1.8]), 0.6, 6)


## A plate cut to `outline` (x along `aft`, y up `up`), `thick` across, about
## `at`.
static func _upright(k: Kit, outline: PackedVector2Array, holes: Array, thick: float, aft: Vector3, up: Vector3, at: Vector3) -> void:
	# The kit cuts outlines in (x, z) and stands them up along y: here x
	# along the pushrod, z up, y across, right-handed.
	var across := up.cross(aft).normalized()
	k.at = Transform3D(Basis(aft, across, up), at)
	k.extrude(outline, -0.5 * thick, 0.5 * thick, minf(0.3, 0.2 * thick), holes)


## The belly skid on the sim's belly contacts, turned up at the front, and
## its four screws.
static func _skid(k: Kit, plan: Plan) -> void:
	var rings: Array[PackedVector3Array] = []
	for i in 30:
		var z := lerpf(plan.skid_front, plan.skid_back, float(i) / 29.0)
		var bottom := plan.skid_bottom(z)
		var ring := PackedVector3Array()
		for p in Kit.rounded_rect(Vector2(0.0, bottom + 4.5), Vector2(plan.skid_width(z), 9.0), 3.5, 3):
			ring.append(Vector3(p.x, p.y, z))
		rings.append(ring)
	k.place()
	k.paint(SKID, 0.55)
	_skin(k, rings)
	k.paint(NYLON, 0.5)
	for at: Vector2 in [Vector2(-30.0, -135.0), Vector2(30.0, -135.0), Vector2(-14.0, 60.0), Vector2(14.0, 60.0)]:
		k.place(Vector3(at.x, plan.skid_bottom(at.y), at.y), Vector3.DOWN)
		k.lathe(PackedVector2Array([Vector2(0.0, -1.2), Vector2(3.4, -1.2), Vector2(3.2, 0.05), Vector2(0.0, 0.2)]), 12)


## The nose: the TPU cap, the camera looking out of it, the tow hook under
## it, the second camera on its mount on top. Where the lens is.
static func _nose(k: Kit, plan: Plan) -> Vector3:
	var looks := Vector3(0.0, sin(deg_to_rad(LENS_TILT)), -cos(deg_to_rad(LENS_TILT)))
	var lens := Vector3(0.0, plan.lens_y, plan.nose - 1.0)
	# The cap: a ring round the camera's face, reaching back over the pod.
	k.place(lens + looks * 1.0, -looks)
	k.paint(TPU, 0.8)
	k.lathe(PackedVector2Array([Vector2(8.2, -1.5), Vector2(13.0, -1.5), Vector2(15.8, 3.0), Vector2(16.6, 9.0), Vector2(16.6, 13.0), Vector2(8.2, 13.0)]), 32, true, false)
	# The camera: its face, the lens barrel with its ring, the glass.
	k.place(lens, looks)
	k.paint(CAMERA, 0.3, 0.6)
	k.lathe(PackedVector2Array([Vector2(0.0, -3.0), Vector2(8.2, -3.0), Vector2(8.2, 0.0), Vector2(7.0, 0.5), Vector2(7.0, 6.5), Vector2(6.3, 7.4), Vector2(0.0, 7.4)]), 24)
	k.paint(Color(0.25, 0.25, 0.27), 0.4, 0.8)
	k.lathe(PackedVector2Array([Vector2(5.0, 7.3), Vector2(6.4, 7.3), Vector2(6.4, 8.0), Vector2(5.0, 8.0)]), 20)
	k.paint(GLASS, 0.05, 0.7)
	k.lathe(PackedVector2Array([Vector2(0.0, 7.2), Vector2(5.1, 7.2), Vector2(4.7, 7.9), Vector2(3.3, 8.6), Vector2(1.6, 8.95), Vector2(0.0, 9.05)]), 20, true, false)
	# The tow hook: a steel wire out of the nose under the camera, bent up
	# and back, round the sim's hook.
	var hook := plan.tow_hook
	k.place()
	k.paint(WIRE_STEEL, 0.3, 0.9)
	k.wire(Kit.smooth(PackedVector3Array([
		hook + Vector3(0.0, -5.0, 14.0), hook + Vector3(0.0, -5.0, 2.0), hook + Vector3(0.0, -4.0, -6.0),
		hook + Vector3(0.0, -0.5, -8.5), hook + Vector3(0.0, 1.8, -6.5), hook + Vector3(0.0, 1.6, -3.0),
	]), 3), 1.0, 8)
	# The second camera, on a wedge on top of the nose, tilted up a little.
	var z := plan.nose + 62.0
	var y := plan.pod_top(z)
	k.place(Vector3(0.0, y + 1.5, z + 8.0))
	k.paint(TPU, 0.8)
	k.box(Vector3(26.0, 6.0, 30.0), 3.0, 1.0)
	var tilt := deg_to_rad(10.0)
	var turned := Basis(Vector3.RIGHT, tilt)
	var middle := Vector3(0.0, y + 13.5, z + 6.0)
	k.at = Transform3D(turned, middle)
	k.paint(Color(0.07, 0.07, 0.08), 0.5)
	k.box(Vector3(22.0, 14.0, 34.0), 3.0, 1.0)
	k.at = Transform3D(Basis(Vector3.RIGHT, tilt - 0.5 * PI), middle + turned * Vector3(0.0, 0.0, -17.0))
	k.paint(CAMERA, 0.3, 0.6)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(6.2, 0.0), Vector2(6.2, 2.0), Vector2(5.2, 4.5), Vector2(0.0, 4.5)]), 20)
	k.paint(GLASS, 0.05, 0.7)
	k.lathe(PackedVector2Array([Vector2(0.0, 4.4), Vector2(4.0, 4.4), Vector2(3.0, 5.2), Vector2(0.0, 5.5)]), 16, true, false)
	k.at = Transform3D(turned, middle + turned * Vector3(6.0, 7.2, 10.0))
	k.paint(Color(0.9, 0.15, 0.1), 0.4)
	k.box(Vector3(4.0, 1.0, 4.0), 0.8)
	return lens


## An elevon: the aft quarter of the chord from the sim's first elevon
## panel out to the tip block, bevelled underneath, with its horn; and
## where it hinges.
static func _elevon(plan: Plan, side: float) -> Dictionary:
	var e := Kit.new()
	var hinge := Plan.HINGE
	var rings: Array[PackedVector3Array] = []
	for s in _steps(plan.elevon_from + 1.0, plan.elevon_to, 16):
		rings.append(plan.ring(side, s, hinge + Plan.GAP, hinge + Plan.GAP + Plan.BEVEL, 1.0, 1.0))
	e.paint(TRIM, 0.7)
	_skin(e, rings)
	# The horn: an upright plate with three holes along the pushrod on a
	# base on the top skin, a plate under, two screws through.
	var s := plan.horn_at
	var base := plan.surface(side, s, plan.horn_chord, 1.0, 0.0)
	var up := plan.normal(side, s, plan.horn_chord, 1.0)
	var aft := plan.pushrod_dir(side)
	var across := up.cross(aft).normalized()
	aft = across.cross(up).normalized()
	e.paint(HORN, 0.55)
	_upright(e, PackedVector2Array([Vector2(-9.0, 0.0), Vector2(9.0, 0.0), Vector2(9.0, 1.4), Vector2(4.0, 2.2), Vector2(-4.4, 16.0), Vector2(-8.0, 16.0), Vector2(-9.0, 14.5)]),
		[Kit.circle(Vector2(-6.6, 13.6), 0.75, 6), Kit.circle(Vector2(-5.6, 10.8), 0.75, 6), Kit.circle(Vector2(-4.6, 8.0), 0.75, 6)], 1.6, aft, up, base - up * 0.3)
	_upright(e, Kit.rounded_rect(Vector2(0.0, 0.3), Vector2(20.0, 1.2), 0.0), [], 9.0, aft, up, base - up * 0.3)
	var under := plan.surface(side, s, plan.horn_chord, -1.0, 0.0)
	var down := plan.normal(side, s, plan.horn_chord, -1.0)
	_upright(e, Kit.rounded_rect(Vector2(0.0, 0.3), Vector2(16.0, 1.2), 0.0), [], 8.0, aft, down, under - down * 0.3)
	e.paint(Color(0.3, 0.3, 0.32), 0.4, 0.8)
	for d: float in [-6.5, 6.5]:
		e.place(base + aft * d + up * 0.9, up)
		e.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(1.3, 0.0), Vector2(1.1, 0.6), Vector2(0.0, 0.6)]), 8)
	var inner := plan.surface(side, plan.elevon_from, hinge, 1.0, 0.0)
	var outer := plan.surface(side, plan.elevon_to, hinge, 1.0, 0.0)
	var mix := PackedVector2Array()
	var throw := 0.0
	var panels := 0
	for panel: Dictionary in plan.panels:
		if (panel["at"] as Vector3).x * side > 0.0 and (panel["normal"] as Vector3).y > 0.7 and not (panel["mix"] as PackedVector2Array).is_empty():
			mix = panel["mix"]
			throw = panel["throw"]
			panels += 1
	return {
		"mesh": e.mesh(),
		"hinge": inner * 0.001,
		# Along the hinge line, pointing to +X on either side (as the
		# other planes' surfaces turn about +X).
		"axis": (outer - inner).normalized() * side,
		"mix": mix,
		"throw": throw,
		"panels": panels,
		"kit": e,
	}


## The wing's measures, fitted through the sim's panels, and the pod's.
class Plan:
	const Kit := preload("res://craft_kit.gd")
	## Where the elevon's hinge lies on the chord (the sim: a quarter of
	## the chord is elevon), the gap either side of it, and how far the
	## elevon's underside is bevelled back for its travel.
	const HINGE := 0.75
	const GAP := 0.002
	const BEVEL := 0.025
	## Section thickness at the root and at the tip, of the chord.
	const THICK_ROOT := 0.095
	const THICK_TIP := 0.085
	## How strongly the camber line is S-shaped (reflexed).
	const REFLEX := 0.09
	## Half the trailing edge's thickness, mm.
	const TE_HALF := 0.6

	var panels: Array
	## Along one half, mm out from the middle: chord, quarter-chord point
	## (y, z) and incidence (rad), as tables.
	var chords: Array = []
	var quarter_y: Array = []
	var quarter_z: Array = []
	var incidence: Array = []
	var half_span := 550.0
	var elevon_from := 184.0
	var elevon_to := 538.0
	var servo_at := 216.0
	var servo_chord := 0.52
	var horn_at := 232.0
	var horn_chord := 0.80
	## The winglet: front and back (z) at its root and its top, its foot
	## and its top (y).
	var winglet_root := Vector2(155.0, 305.0)
	var winglet_top := Vector2(250.0, 345.0)
	var winglet_from := 20.0
	var winglet_to := 150.0
	var nose := -287.0
	var lens_y := 20.0
	var tow_hook := Vector3(0.0, 0.0, -280.0)
	var pod_tail := 151.0
	var skid_front := -205.0
	var skid_back := 128.0
	var skid_floor := -65.0
	## The front belly contacts' half width and where they are, and the
	## rear one.
	var skid_corner := Vector2(50.0, -160.0)
	var skid_rear := 120.0
	## The pod, by z from the nose: half width, top, bottom (mm).
	var pod: Array = [
		[0.0, 15.0, 35.0, 4.0], [3.0, 22.0, 40.0, -6.0], [10.0, 30.0, 44.0, -17.0], [25.0, 39.0, 47.0, -30.0],
		[50.0, 48.0, 49.5, -43.0], [80.0, 55.0, 51.0, -51.0], [110.0, 59.0, 52.0, -55.5], [150.0, 60.0, 53.0, -57.5],
		[230.0, 60.0, 53.0, -58.0], [300.0, 58.0, 51.0, -58.0], [355.0, 53.0, 45.0, -58.0], [395.0, 45.0, 36.0, -57.0],
		[416.0, 34.0, 27.0, -51.0], [432.0, 23.0, 20.0, -25.0], [438.0, 20.0, 19.0, -19.5],
	]

	## What the tables have been read as so far: the pod's columns by z,
	## the twist by station.
	var _pod_known := [{}, {}, {}, {}]
	var _incidence_known := {}

	func _init(shape: Dictionary) -> void:
		panels = shape["panels"]
		var right: Array = []
		var winglet: Dictionary = {}
		for panel: Dictionary in panels:
			var at: Vector3 = panel["at"]
			var normal: Vector3 = panel["normal"]
			if normal.y > 0.7 and at.x > 0.0:
				right.append(panel)
			elif absf(normal.x) > 0.7 and at.x > 0.1:
				winglet = panel
		right.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return (a["at"] as Vector3).x < (b["at"] as Vector3).x)
		var first: Dictionary = right[0]
		var last: Dictionary = right[-1]
		var first_at: Vector3 = first["at"] * 1000.0
		var last_at: Vector3 = last["at"] * 1000.0
		half_span = last_at.x + 500.0 * float(last["span"])
		# Chord and quarter-chord line straight through the panels'
		# middles, from the root to the tip.
		for end: float in [0.0, half_span]:
			var t := (end - first_at.x) / (last_at.x - first_at.x)
			chords.append([end, lerpf(float(first["chord"]), float(last["chord"]), t) * 1000.0])
			quarter_y.append([end, lerpf(first_at.y, last_at.y, t)])
			quarter_z.append([end, lerpf(first_at.z, last_at.z, t)])
		# The twist, piece by piece, carried on to the root and the tip.
		var pieces: Array = []
		for panel: Dictionary in right:
			pieces.append([(panel["at"] as Vector3).x * 1000.0, float(panel["incidence"])])
		var slope_in: float = (pieces[1][1] - pieces[0][1]) / (pieces[1][0] - pieces[0][0])
		var slope_out: float = (pieces[-1][1] - pieces[-2][1]) / (pieces[-1][0] - pieces[-2][0])
		incidence.append([0.0, pieces[0][1] - slope_in * pieces[0][0]])
		incidence.append_array(pieces)
		incidence.append([half_span, pieces[-1][1] + slope_out * (half_span - pieces[-1][0])])
		# The elevons: from the first panel that has one to the tip block.
		var from := INF
		for panel: Dictionary in right:
			if not (panel["mix"] as PackedVector2Array).is_empty():
				from = minf(from, ((panel["at"] as Vector3).x - 0.5 * float(panel["span"])) * 1000.0)
		elevon_from = from + 1.0
		elevon_to = half_span - 12.0
		servo_at = elevon_from + 32.0
		horn_at = servo_at + 17.0
		# The winglet from the sim's tip panel: as tall and of its area, its
		# quarter-chord line through the panel's point at half height (as
		# the wing's pieces are placed), swept back 30 degrees.
		if not winglet.is_empty():
			var at: Vector3 = winglet["at"] * 1000.0
			var tall: float = float(winglet["span"]) * 1000.0
			var chord: float = float(winglet["chord"]) * 1000.0
			winglet_from = at.y - 0.5 * tall
			winglet_to = at.y + 0.5 * tall
			var lean := tan(deg_to_rad(30.0)) * 0.5 * tall
			var root := 1.2 * chord
			var top := 0.8 * chord
			winglet_root = Vector2(at.z - lean - 0.25 * root, at.z - lean + 0.75 * root)
			winglet_top = Vector2(at.z + lean - 0.25 * top, at.z + lean + 0.75 * top)
		# The belly skid from the lowest contacts: those beside the centre
		# line are its front corners, the one on it its back.
		var contacts: PackedVector3Array = shape["contacts"]
		var contact_radius: float = float(shape["radius"]) * 1000.0
		var lowest := INF
		for p in contacts:
			lowest = minf(lowest, p.y * 1000.0)
		skid_floor = lowest - contact_radius
		var nose_contact := 0.0
		for p in contacts:
			var q := p * 1000.0
			if q.y < lowest + 1.0:
				if absf(q.x) > 1.0:
					skid_corner = Vector2(absf(q.x), q.z)
				else:
					skid_rear = q.z
			elif absf(q.x) < 1.0:
				nose_contact = minf(nose_contact, q.z)
		skid_back = skid_rear + 8.0
		if shape.has("tow_hook"):
			tow_hook = (shape["tow_hook"] as Vector3) * 1000.0
		nose = minf(nose_contact - 17.0, tow_hook.z - 7.0)
		for row: Array in pod:
			row[0] = nose + float(row[0])
		pod_tail = pod[-1][0]

	## The thickness of a NACA 00xx section 1 thick (its trailing edge
	## closed) at `c` along the chord.
	static func naca(c: float) -> float:
		c = clampf(c, 0.0, 1.0)
		return 10.0 * (0.2969 * sqrt(c) - 0.1260 * c - 0.3516 * c * c + 0.2843 * c * c * c - 0.1036 * c * c * c * c)

	## The S-shaped camber line: up over the front, below the chord over
	## the back, the trailing edge turned up.
	static func camber(c: float) -> float:
		return REFLEX * c * (1.0 - c) * (0.72 - c)

	## The points round a section from `top_from` to `top_to` on the upper
	## side (back to front) and `bottom_from` to `bottom_to` on the lower
	## (front to back), as (chord fraction, +1 upper or -1 lower), closer
	## together at the ends; its corners given twice, to be sharp.
	static func section_points(top_from: float, bottom_from: float, top_to: float, bottom_to: float) -> PackedVector2Array:
		var out := PackedVector2Array()
		const N := 22
		var open := top_from > 0.0
		for i in N + 1:
			var t := 0.5 - 0.5 * cos(PI * float(i) / N)
			out.append(Vector2(lerpf(top_to, top_from, t), 1.0))
		if open:
			out.append(out[-1])
		for i in range(0 if open else 1, N + 1):
			var t := 0.5 - 0.5 * cos(PI * float(i) / N)
			out.append(Vector2(lerpf(bottom_from, bottom_to, t), -1.0))
		out.append(out[-1])
		out.insert(0, out[0])
		return out

	## A straight line through two (x, y) pairs, read at `x`.
	static func _line(pairs: Array, x: float) -> float:
		return lerpf(pairs[0][1], pairs[1][1], (x - pairs[0][0]) / (pairs[1][0] - pairs[0][0]))

	func chord(s: float) -> float:
		return _line(chords, s)

	## Of the chord, how far the upper (`upper` 1) or lower (-1) skin lies
	## above the chord line at `c`.
	func height(s: float, c: float, upper: float) -> float:
		var tf := lerpf(THICK_ROOT, THICK_TIP, clampf(s / half_span, 0.0, 1.0))
		return camber(c) + upper * maxf(0.5 * tf * naca(c), TE_HALF / chord(s))

	## A point of the section at `s` out on `side`: `c` along the chord,
	## `t` (of the chord) above it, all set at the twist there.
	func point(side: float, s: float, c: float, t: float) -> Vector3:
		var ch := chord(s)
		var dz := (c - 0.25) * ch
		var dy := t * ch
		var i := _incidence_at(s)
		return Vector3(side * s, _line(quarter_y, s) + dy * cos(i) - dz * sin(i), _line(quarter_z, s) + dz * cos(i) + dy * sin(i))

	## The twist at `s`, read off its table once for each station.
	func _incidence_at(s: float) -> float:
		var read: Variant = _incidence_known.get(s)
		if read != null:
			return read
		var value := smooth(incidence, s)
		_incidence_known[s] = value
		return value

	## A point on the skin, `off` out from it.
	func surface(side: float, s: float, c: float, upper: float, off: float) -> Vector3:
		var p := point(side, s, c, height(s, c, upper))
		if off != 0.0:
			p += normal(side, s, c, upper) * off
		return p

	## Which way the skin faces there.
	func normal(side: float, s: float, c: float, upper: float) -> Vector3:
		var a := point(side, s + 0.5, c, height(s + 0.5, c, upper)) - point(side, s - 0.5, c, height(s - 0.5, c, upper))
		var c0 := clampf(c - 0.002, 0.0, 1.0)
		var c1 := clampf(c + 0.002, 0.0, 1.0)
		var b := point(side, s, c1, height(s, c1, upper)) - point(side, s, c0, height(s, c0, upper))
		var n := a.cross(b).normalized()
		var p := point(side, s, c, height(s, c, upper))
		return n if n.dot(p - point(side, s, 0.35, camber(0.35))) > 0.0 else -n

	## The ring round the section at `s` (see `section_points`); `squash`
	## thins it and pulls its ends in, for the rounded tip.
	func ring(side: float, s: float, top_from: float, bottom_from: float, top_to: float, bottom_to: float, squash := 1.0) -> PackedVector3Array:
		var out := PackedVector3Array()
		for p in section_points(top_from, bottom_from, top_to, bottom_to):
			var c := p.x
			var t := height(s, c, p.y)
			if squash < 1.0:
				t = camber(c) + (t - camber(c)) * squash
				c = 0.5 + (c - 0.5) * (0.94 + 0.06 * squash)
			out.append(point(side, s, c, t))
		return out

	## Tape on the skin from `s0` to `s1` out and `c0` to `c1` along the
	## chord: on the upper skin (`on` 1), the lower (-1), or round the
	## leading edge (0: from `c1` over the top to the front, back under).
	func tape(k: Kit, side: float, s0: float, s1: float, c0: float, c1: float, on: int) -> void:
		var points := PackedVector3Array()
		var cols := 0
		var rows := maxi(3, int((s1 - s0) / 20.0))
		for r in rows + 1:
			var s := lerpf(s0, s1, float(r) / rows)
			var line := PackedVector3Array()
			if on == 0:
				for i in 15:
					var u := 1.0 - i / 7.0
					line.append(surface(side, s, c1 * u * u, 1.0 if u > 0.0 else -1.0, 0.45))
			else:
				for i in 9:
					line.append(surface(side, s, lerpf(c0, c1, i / 8.0), on, 0.45))
			cols = line.size()
			points.append_array(line)
		var middle := 0.5 * (s0 + s1)
		var out := Vector3(0.0, 0.0, -1.0) if on == 0 else normal(side, middle, 0.5 * (c0 + c1), on)
		sheet(k, points, cols, out)

	## A sheet of points (rows of `cols`), not closed, its front to `out`.
	static func sheet(k: Kit, points: PackedVector3Array, cols: int, out: Vector3) -> void:
		var at := (points.size() / cols >> 1) * cols + (cols >> 1)
		var normal := (points[at + cols] - points[at - cols]).cross(points[at + 1] - points[at - 1])
		k.grid(points, cols, false, normal.dot(out) < 0.0)

	## The aft direction square to the hinge line, in plan: the pushrods'.
	func pushrod_dir(side: float) -> Vector3:
		var inner := surface(side, elevon_from, HINGE, 1.0, 0.0)
		var outer := surface(side, elevon_to, HINGE, 1.0, 0.0)
		var along := Vector3(outer.x - inner.x, 0.0, outer.z - inner.z).normalized()
		var aft := Vector3(-along.z, 0.0, along.x)
		return aft if aft.z > 0.0 else -aft

	## Where the pushrod meets the horn: its middle hole.
	func horn_hole(side: float) -> Vector3:
		var base := surface(side, horn_at, horn_chord, 1.0, 0.0)
		var up := normal(side, horn_at, horn_chord, 1.0)
		var aft := pushrod_dir(side)
		var across := up.cross(aft).normalized()
		aft = across.cross(up).normalized()
		return base - up * 0.3 + aft * -5.6 + up * 10.8

	## The winglet's sections, bottom to top.
	func winglet_heights() -> PackedFloat32Array:
		var out := PackedFloat32Array()
		for i in 8:
			out.append(lerpf(winglet_from, winglet_to - 6.0, float(i) / 7.0))
		out.append(winglet_to - 2.5)
		out.append(winglet_to)
		return out

	func winglet_front(y: float) -> float:
		return lerpf(winglet_root.x, winglet_top.x, inverse_lerp(winglet_from, winglet_to, y))

	func winglet_back(y: float) -> float:
		return lerpf(winglet_root.y, winglet_top.y, inverse_lerp(winglet_from, winglet_to, y))

	## The skid's width and its bottom, by z: turned up like a ski at the
	## front, flat under the contacts, ramped up a little behind the last.
	func skid_width(z: float) -> float:
		return smooth([[skid_front, 62.0], [skid_front + 20.0, 100.0], [skid_corner.y, 2.0 * skid_corner.x + 14.0], [skid_corner.y + 60.0, 104.0],
			[0.0, 70.0], [skid_rear - 40.0, 44.0], [skid_back, 30.0]], z)

	func skid_bottom(z: float) -> float:
		return smooth([[skid_front, skid_floor + 13.0], [skid_front + 14.0, skid_floor + 4.5], [skid_front + 30.0, skid_floor],
			[skid_rear + 2.0, skid_floor], [skid_back, skid_floor + 4.0]], z)

	## A value read off a table of (x, y) pairs, rounded between them but
	## never beyond them (a monotone cubic: Fritsch and Carlson's).
	static func smooth(pairs: Array, x: float) -> float:
		var n := pairs.size()
		if x <= pairs[0][0]:
			return pairs[0][1]
		if x >= pairs[n - 1][0]:
			return pairs[n - 1][1]
		var slopes := PackedFloat32Array()
		for i in n - 1:
			slopes.append((pairs[i + 1][1] - pairs[i][1]) / (pairs[i + 1][0] - pairs[i][0]))
		var k := 0
		while x > pairs[k + 1][0]:
			k += 1
		var tangent := func(i: int) -> float:
			if i == 0:
				return slopes[0]
			if i == n - 1:
				return slopes[n - 2]
			var a := slopes[i - 1]
			var b := slopes[i]
			return 0.0 if a * b <= 0.0 else 2.0 * a * b / (a + b)
		var h: float = pairs[k + 1][0] - pairs[k][0]
		var t: float = (x - pairs[k][0]) / h
		var t2 := t * t
		var t3 := t2 * t
		return (2.0 * t3 - 3.0 * t2 + 1.0) * pairs[k][1] + (t3 - 2.0 * t2 + t) * h * tangent.call(k) \
			+ (-2.0 * t3 + 3.0 * t2) * pairs[k + 1][1] + (t3 - t2) * h * tangent.call(k + 1)

	func _pod_at(z: float, column: int) -> float:
		# Read off the table once for each station: a ring of the pod asks
		# for the same three measures for every one of its points, and for
		# its neighbours' too. (That was most of what building the wing cost.)
		var known: Dictionary = _pod_known[column]
		var read: Variant = known.get(z)
		if read != null:
			return read
		var rows: Array = []
		for row: Array in pod:
			rows.append([row[0], row[column]])
		var value := smooth(rows, z)
		known[z] = value
		return value

	## How far the pod's sides flare out into the wing's root, at `z`.
	func _flare(z: float) -> float:
		var front: float = _line(quarter_z, 0.0) - 0.25 * chord(0.0)
		var back: float = front + chord(0.0)
		return 26.0 * smoothstep(front - 25.0, front + 40.0, z) * (1.0 - smoothstep(back - 60.0, back + 5.0, z))

	func pod_top(z: float) -> float:
		return _pod_at(z, 2)

	## The pod's section at `z`, a rounded box (its sides flared at the
	## wing's height): the point at the angle `a` round it, `off` out.
	func pod_point(z: float, a: float, off := 0.0) -> Vector3:
		var wide := _pod_at(z, 1)
		var top := _pod_at(z, 2)
		var bottom := _pod_at(z, 3)
		# Round the wing's plane in the middle; round its own middle at
		# the nose (the camera) and the tail (the motor).
		var middle := lerpf(0.0, 0.5 * (top + bottom), smoothstep(pod_tail - 60.0, pod_tail - 10.0, z))
		middle = lerpf(middle, 0.5 * (top + bottom), 1.0 - smoothstep(nose + 5.0, nose + 40.0, z))
		var n := 2.6
		var cx := cos(a)
		var sy := sin(a)
		var x := wide * signf(cx) * pow(absf(cx), 2.0 / n)
		var y := middle + (top - middle if sy > 0.0 else middle - bottom) * signf(sy) * pow(absf(sy), 2.0 / n)
		var wing_y: float = _line(quarter_y, 0.0) + 4.0
		x += signf(cx) * _flare(z) * exp(-pow((y - wing_y) / 15.0, 2.0))
		var p := Vector3(x, y, z)
		if off != 0.0:
			var t1 := pod_point(z, a + 0.01) - pod_point(z, a - 0.01)
			var t2 := pod_point(z + 1.0, a) - pod_point(z - 1.0, a)
			var normal := t2.cross(t1).normalized()
			if normal.dot(Vector3(p.x, p.y - middle, 0.0)) < 0.0:
				normal = -normal
			p += normal * off
		return p

	func pod_ring(z: float) -> PackedVector3Array:
		var out := PackedVector3Array()
		for i in 56:
			out.append(pod_point(z, TAU * i / 56.0))
		return out

	func pod_stations() -> PackedFloat32Array:
		var out := PackedFloat32Array()
		for d: float in [0.0, 0.6, 1.6, 3.0, 5.0, 7.5, 10.5, 14.0, 18.0, 23.0, 29.0, 36.0, 44.0, 53.0, 63.0, 75.0]:
			out.append(nose + d)
		var z := nose + 90.0
		while z < pod_tail - 45.0:
			out.append(z)
			z += 15.0
		for d: float in [40.0, 30.0, 22.0, 15.0, 9.0, 4.5, 1.5, 0.0]:
			out.append(pod_tail - d)
		return out

	## A patch on the pod from `z0` to `z1` and the angles `a0` to `a1`
	## round it, `raise` proud, its edge stepping back down to the skin
	## (with `sunk`, a teardrop let in: a dark inlet).
	func pod_patch(k: Kit, z0: float, z1: float, a0: float, a1: float, raise: float, sunk := false) -> void:
		var points := PackedVector3Array()
		var cols := 15
		var rows := maxi(4, int((z1 - z0) / 7.0))
		for r in rows + 3:
			var t := clampf(float(r - 1) / rows, 0.0, 1.0)
			var zr := lerpf(z0, z1, t)
			if r == 0:
				zr = z0 + 1.5
			elif r == rows + 2:
				zr = z1 - 1.5
			for c in cols:
				var u := clampf(float(c - 1) / (cols - 3), 0.0, 1.0)
				var ac := lerpf(a0, a1, u)
				if c == 0:
					ac = a0 + 0.02
				elif c == cols - 1:
					ac = a1 - 0.02
				var edge := r == 0 or r == rows + 2 or c == 0 or c == cols - 1
				var lift := 0.15 if edge else raise
				if sunk:
					ac = 0.5 * (a0 + a1) + (ac - 0.5 * (a0 + a1)) * (0.3 + 0.7 * t)
					lift = 0.25
				points.append(pod_point(zr, ac, lift))
		sheet(k, points, cols, Vector3.UP)
