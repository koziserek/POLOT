extends RefCounted
## The 7" long-range quad as it is drawn: a true-X carbon frame of the
## Mark4 7 / Chimera7 kind (separate 5 mm arms clamped between a 2 mm
## bottom plate and a 2 mm arm plate, 30 mm standoffs, a long 2.5 mm top
## plate), 2806.5 motors of 1300 KV under two-bladed 7x3.5 props, a 30.5
## stack (4-in-1 ESC, flight controller, a digital video transmitter with
## its finned heatsink), a 6S 2200 mAh pack strapped on top, a GoPro on a
## tilted TPU cradle ahead of it over the 19 mm FPV camera, a GPS puck on a
## mast at the tail, a long-range receiver whose Immortal-T antenna's two
## legs are tied along the rear arms, a lollipop video antenna, a finder
## buzzer, tall TPU legs under the motors and, under the middle, the servo
## release of the tow hook. Made here from measures (millimetres) with
## craft_kit.gd; drone_model.gd puts it together.
##
## From the sim (crates/core/src/airframe.rs, `long_range()`): the rotors'
## places (a true X, 222 mm square, 314 mm diagonally) and turning, the
## prop's radius (88.9 mm, two blades), the hubs' height (20 mm over the
## centre of mass), the ground it stands on (70 mm under it: the legs' feet
## are the sim's contact balls' lowest points, under the motors) and the
## tow hook (30 mm under the middle: the inside of the release's hook is
## there). From memory, not measured off a real one: the plates' outlines,
## the 2806.5 motor (34 mm bell, 28 mm stator, 19 mm tall), the HQ/Gemfan
## 7035 blade's planform, the GoPro Hero 11 (71.8 x 50.8 x 33.6 mm), the 6S
## 2200 pack (108 x 38 x 35 mm), the M10 GPS (25 mm), the XT60.
##
## Parts, mm: bottom plate 44 x 140 x 2; arms 15 wide, 5 thick, 126 long
## from the body with a lightening slot and a 32 mm motor pad (16x16 M3);
## arm plate 2; six 30 mm aluminium standoffs (red); top plate 44 x 168 x
## 2.5 with two strap slots a side; stack boards 36 mm; motors 34 x 19;
## props 177.8 two-bladed, 3.5" pitch; legs 62 tall; FPV camera 19 mm in
## a TPU cage on the front standoffs; GoPro tilted 15 degrees; pack on a
## rubber pad under two 20 mm straps; XT60 pair and balance plug at the
## back; GPS on a 6 mm carbon mast 55 mm tall; lollipop on the top plate's
## tail, 45 degrees back; T antenna 2 x 85 mm; release: a 2.5 g servo, a
## 1 mm steel hook and the servo horn's pin across its mouth.
##
## Made (at the sim's measures): body 45 744 triangles, 41 487 vertices,
## with lods; bell with its cap, shaft and nut 2 132 triangles; each prop
## 512; the release 168. Draw calls: body 1, four bells, four props, four
## discs, the release: 14.
##
## Colours: carbon black, red anodised standoffs and motor caps, gunmetal
## bells, orange TPU (legs, camera cage, GoPro cradle, mounts), a black
## pack with a blue band, front props orange and rear props dark grey as on
## the other craft, red tail lights on the rear arms and white ones on the
## front arms, the GPS's blue light (lights glow at night).
##
## What moves: each prop with its bell and nut (`bell`, `props`, as the
## Kayoumini and the Air75, turned by drone_model.gd's `update`), and the
## release's horn and pin (`release`), which swings by `release_open`
## radians about `release_axis` through `release_at` when the tow is let
## go. The release is new to drone_model.gd; the integrator adds:
##
##   const Longrange := preload("res://craft_longrange.gd")
##   var _release: Node3D = null
##
##   ## The 7" long-range quad, its tow hook where the sim has it.
##   func setup_longrange(layout: PackedVector4Array, prop_radius: float, stance: float, hook: Vector3, lens_tilt := Longrange.LENS_TILT) -> void:
##   	_assemble(Longrange.build(layout, prop_radius, stance, hook, lens_tilt), layout, prop_radius)
##
##   # In `_assemble`, before `_into = self` at its end:
##   	if made.has("release"):
##   		_release = Node3D.new()
##   		_release.position = made["release_at"]
##   		_release.set_meta("axis", made["release_axis"])
##   		_release.set_meta("open", made["release_open"])
##   		add_child(_release)
##   		_into = _release
##   		_add(made["release"], Vector3.ZERO, Kit.paint_material())
##
##   ## Open (or close) the tow release, where there is one.
##   func set_release(open: bool) -> void:
##   	if _release != null:
##   		_release.basis = Basis(_release.get_meta("axis"), float(_release.get_meta("open")) if open else 0.0)
##
## and in main.gd's `build_model`, before the last `else`:
##
##   	elif craft.get_airframe() == "longrange":
##   		built.setup_longrange(craft.get_rotor_layout(), craft.get_prop_radius(), craft.get_stance(), craft.get_tow_hook())
##
## with, where a tow is flown, `model.set_release(drone.get_tow().get("line", "attached") != "attached")`.

const Kit := preload("res://craft_kit.gd")

# Colours (sRGB): change them here.
const CARBON := Color(0.035, 0.036, 0.04)
const TPU := Color(0.86, 0.30, 0.06)
const TPU_DARK := Color(0.05, 0.05, 0.055)
const STANDOFF := Color(0.62, 0.06, 0.05)
const SCREW := Color(0.30, 0.31, 0.33)
const STEEL := Color(0.62, 0.63, 0.65)
const BOARD := Color(0.025, 0.03, 0.035)
const CHIP := Color(0.07, 0.07, 0.075)
const MOSFET := Color(0.10, 0.10, 0.11)
const GOLD := Color(0.83, 0.66, 0.30)
const PLUG := Color(0.88, 0.86, 0.80)
const GROMMET := Color(0.10, 0.16, 0.30)
const HEATSINK := Color(0.16, 0.165, 0.18)
const WIRE := Color(0.03, 0.03, 0.03)
const WIRE_PLUS := Color(0.70, 0.05, 0.04)
const XT60 := Color(0.93, 0.72, 0.08)
const CAPACITOR := Color(0.06, 0.07, 0.11)
const MOTOR_BASE := Color(0.08, 0.08, 0.09)
const MOTOR_BELL := Color(0.24, 0.245, 0.26)
const MOTOR_CAP := Color(0.62, 0.06, 0.05)
const MOTOR_WINDING := Color(0.72, 0.38, 0.16)
const BATTERY := Color(0.06, 0.06, 0.065)
const BATTERY_LABEL := Color(0.10, 0.32, 0.78)
const BATTERY_TEXT := Color(0.85, 0.86, 0.88)
const BATTERY_PAD := Color(0.12, 0.12, 0.13)
const STRAP := Color(0.07, 0.07, 0.08)
const BUCKLE := Color(0.40, 0.41, 0.44)
const CAMERA := Color(0.03, 0.03, 0.035)
const GOPRO_BODY := Color(0.065, 0.065, 0.07)
const GOPRO_BUTTON := Color(0.20, 0.21, 0.22)
const GLASS := Color(0.03, 0.04, 0.08)
const SCREEN := Color(0.015, 0.02, 0.03)
const RECORD := Color(0.80, 0.07, 0.05)
const ANTENNA := Color(0.04, 0.04, 0.045)
const ANTENNA_TIP := Color(0.78, 0.10, 0.06)
const SHRINK := Color(0.08, 0.14, 0.40)
const PATCH := Color(0.80, 0.70, 0.52)
const TAIL_LIGHT := Color(1.0, 0.06, 0.03)
const HEAD_LIGHT := Color(1.0, 0.96, 0.88)
const GPS_LIGHT := Color(0.10, 0.35, 1.0)
const RX_LIGHT := Color(0.10, 1.0, 0.25)
## The props: the front pair tells the nose from the tail.
const PROP_FRONT := Color(1.0, 0.42, 0.05)
const PROP_REAR := Color(0.16, 0.17, 0.19)

# Measures, mm.
const BOTTOM := 2.0
const ARM := 5.0
const CLAMP := 2.0
const STANDOFFS := 30.0
const PLATE := 2.5
## From the arm's top to the bell's top (the prop's seat): a 2806.5.
const MOTOR_HEIGHT := 19.0
const PROP_HUB := 8.0
const BELL_RADIUS := 17.0
const STATOR_RADIUS := 14.0
## Half the stack's 30.5 mm hole spacing.
const STACK := 15.25
const STANDS: Array[Vector2] = [Vector2(-16, -64), Vector2(16, -64), Vector2(-17, -27), Vector2(17, -27), Vector2(-17, 34), Vector2(17, 34)]
## Bottom and arm plate, top plate: (middle z, length).
const BODY := Vector2(-8.0, 140.0)
const TOP := Vector2(2.0, 168.0)
const WIDE := 44.0
const PACK := Vector3(38.0, 35.0, 108.0)
const PACK_Z := 18.0
const STRAPS := [-14.0, 50.0]
## The GoPro: wide, tall, deep without the lens; how far it looks up and
## where its back sits on the top plate.
const GOPRO := Vector3(71.8, 50.8, 28.0)
const GOPRO_TILT := 15.0
const GOPRO_BACK := -46.0
const MAST_Z := 80.0
## The FPV camera's pivot (on the cage's screws) and how far it looks up.
const CAMERA_PIVOT := Vector3(0.0, 13.5, -67.5)
const LENS_TILT := 25.0

## Turn +Y to `up`.
static func _turn(up: Vector3) -> Basis:
	var u := up.normalized()
	if u.dot(Vector3.UP) < -0.9999:
		return Basis(Vector3.RIGHT, PI)
	if u.is_equal_approx(Vector3.UP):
		return Basis.IDENTITY
	return Basis(Quaternion(Vector3.UP, u))


## A box's own y along -Z and its z up: its rounded edges then run fore and
## aft (a pack, a camera seen from ahead, a plug).
const LENGTHWISE := Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))
## An outline (z, y) carried across x: a side profile.
const SIDEWAYS := Basis(Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0))


## A point `t` along an arm from `root`, `off` to its left, at height `y`.
static func _on_arm(root: Vector2, along: Vector2, t: float, off: float, y: float) -> Vector3:
	var p := root + along * t + Vector2(-along.y, along.x) * off
	return Vector3(p.x, y, p.y)


## The meshes of it: `layout` is `Drone.get_rotor_layout()`, `prop_radius`
## and `stance` in metres as the sim gives them, `hook` its
## `get_tow_hook()` (m), `lens_tilt` in degrees.
static func build(layout: PackedVector4Array, prop_radius: float, stance: float, hook := Vector3(0.0, -0.03, 0.0), lens_tilt := LENS_TILT) -> Dictionary:
	var k := Kit.new()
	var radius := prop_radius * 1000.0
	var hub := layout[0].y * 1000.0
	var floor_y := -stance * 1000.0
	var seat := hub - 0.5 * PROP_HUB
	var arm_top := seat - MOTOR_HEIGHT
	var arm_bottom := arm_top - ARM
	var bottom_y := arm_bottom - BOTTOM
	var clamp_top := arm_top + CLAMP
	var plate_bottom := clamp_top + STANDOFFS
	var plate_top := plate_bottom + PLATE
	var motors: Array[Vector2] = []
	for rotor in layout:
		motors.append(Vector2(rotor.x, rotor.z) * 1000.0)
	var stack_holes: Array[Vector2] = [Vector2(STACK, STACK), Vector2(-STACK, STACK), Vector2(STACK, -STACK), Vector2(-STACK, -STACK)]

	# The bottom plate and the arm plate over the arms: the same outline,
	# windows fore and aft, the middle open for the wiring.
	var body := Kit.rounded_rect(Vector2(0.0, BODY.x), Vector2(WIDE, BODY.y), 6.0)
	var nose := BODY.x - 0.5 * BODY.y
	body = Kit.without(body, PackedVector2Array([Vector2(-30, nose - 1), Vector2(-17, nose - 1), Vector2(-30, nose + 12)]))
	body = Kit.without(body, PackedVector2Array([Vector2(30, nose - 1), Vector2(17, nose - 1), Vector2(30, nose + 12)]))
	body = Kit.filleted(body, 2.0)
	for plate: int in 2:
		var holes: Array = [
			Kit.rounded_rect(Vector2(0.0, -46.0), Vector2(16.0, 20.0), 3.0),
			Kit.rounded_rect(Vector2(0.0, 46.0), Vector2(16.0, 20.0), 3.0),
			Kit.rounded_rect(Vector2.ZERO, Vector2(12.0, 12.0) if plate == 0 else Vector2(21.0, 21.0), 2.5),
		]
		for at in STANDS:
			holes.append(Kit.circle(at, 1.6, 12))
		for at in stack_holes:
			holes.append(Kit.circle(at, 1.6, 12))
		for side: float in [-1.0, 1.0]:
			holes.append(Kit.slot(Vector2(side * 12.0, 56.5), Vector2(side * 12.0, 58.5), 0.9, 4))
		k.paint(CARBON, 0.38, 0.0, Kit.WEAVE)
		if plate == 0:
			k.extrude(body, bottom_y, arm_bottom, 0.35, holes)
		else:
			k.extrude(body, arm_top, clamp_top, 0.35, holes)

	# The arms: a root clamped between the plates on two of the screws, a
	# long slotted arm, the motor's pad.
	var roots: Array[Vector2] = []
	var alongs: Array[Vector2] = []
	var lengths: Array[float] = []
	for motor in motors:
		var s := Vector2(signf(motor.x), signf(motor.y))
		var root := Vector2(14.0, 30.0) * s
		var along := (motor - root).normalized()
		var length := (motor - root).length()
		roots.append(root)
		alongs.append(along)
		lengths.append(length)
		var arm := Kit.filleted(Kit.joined([
			Kit.rounded_rect(Vector2(11.5, 24.0) * s, Vector2(19.0, 44.0), 3.0),
			Kit.slot(root, motor, 7.5),
			Kit.circle(motor, 16.0, 40),
		]), 8.0)
		var holes: Array = [
			Kit.slot(root + along * 40.0, root + along * (length - 31.0), 2.8),
			Kit.circle(motor, 4.0, 16),
			Kit.circle(Vector2(STACK, STACK) * s, 1.6, 12),
			Kit.circle(Vector2(17.0 * s.x, 34.0 if s.y > 0.0 else -27.0), 1.6, 12),
		]
		for q in 4:
			holes.append(Kit.circle(motor + Vector2.from_angle(along.angle() + PI * (0.25 + 0.5 * q)) * 8.0 * sqrt(2.0), 1.6, 10))
		k.paint(CARBON, 0.36, 0.0, Kit.WEAVE)
		k.extrude(arm, arm_bottom, arm_top, 0.5, holes)

	# The top plate: slots for the straps, a window under the pack.
	var top := Kit.filleted(Kit.rounded_rect(Vector2(0.0, TOP.x), Vector2(WIDE, TOP.y), 6.0), 1.0)
	var top_holes: Array = [Kit.rounded_rect(Vector2(0.0, PACK_Z), Vector2(12.0, 26.0), 3.0), Kit.circle(Vector2(12.0, MAST_Z - 1.0), 2.0, 10)]
	for at in STANDS:
		if at.y > -40.0:
			top_holes.append(Kit.circle(at, 1.6, 12))
	for z: float in STRAPS:
		for side: float in [-1.0, 1.0]:
			top_holes.append(Kit.rounded_rect(Vector2(side * 11.0, z), Vector2(3.5, 22.0), 1.5))
	k.paint(CARBON, 0.34, 0.0, Kit.WEAVE)
	k.extrude(top, plate_bottom, plate_top, 0.4, top_holes)

	# Six standoffs with their button-head screws; the front pair's top
	# screws are under the GoPro's cradle.
	for at in STANDS:
		k.place(Vector3(at.x, 0.0, at.y))
		k.paint(STANDOFF, 0.35, 0.85)
		k.lathe(PackedVector2Array([Vector2(0.0, clamp_top), Vector2(2.6, clamp_top), Vector2(2.6, plate_bottom), Vector2(0.0, plate_bottom)]), 12)
		k.paint(SCREW, 0.35, 0.9)
		if at.y > -40.0:
			k.lathe(PackedVector2Array([Vector2(0.0, plate_top), Vector2(2.8, plate_top), Vector2(2.5, plate_top + 0.9), Vector2(1.4, plate_top + 1.5), Vector2(0.0, plate_top + 1.6)]), 12, true, false)
		k.lathe(PackedVector2Array([Vector2(0.0, bottom_y - 1.6), Vector2(1.4, bottom_y - 1.5), Vector2(2.5, bottom_y - 0.9), Vector2(2.8, bottom_y), Vector2(0.0, bottom_y)]), 12, true, false)

	# The stack: the 4-in-1 ESC on grommets, the flight controller over it,
	# the video transmitter with its fins on top; a screw through each
	# corner, nylon nuts on top.
	var esc_y := clamp_top + 2.0
	var esc_top := esc_y + 1.6
	var fc_y := esc_top + 7.4
	var fc_top := fc_y + 1.6
	var vtx_y := fc_top + 4.4
	var vtx_top := vtx_y + 1.2
	for at in stack_holes:
		k.place(Vector3(at.x, 0.0, at.y))
		k.paint(GROMMET, 0.8)
		k.lathe(PackedVector2Array([Vector2(0.0, clamp_top), Vector2(2.4, clamp_top), Vector2(2.4, esc_y), Vector2(0.0, esc_y)]), 10)
		k.lathe(PackedVector2Array([Vector2(0.0, esc_top), Vector2(2.6, esc_top), Vector2(2.6, fc_y), Vector2(0.0, fc_y)]), 10)
		k.paint(CHIP, 0.6)
		k.lathe(PackedVector2Array([Vector2(0.0, fc_top), Vector2(2.4, fc_top), Vector2(2.4, vtx_y), Vector2(0.0, vtx_y)]), 6)
		k.lathe(PackedVector2Array([Vector2(0.0, vtx_top), Vector2(3.2, vtx_top), Vector2(3.2, vtx_top + 2.6), Vector2(2.6, vtx_top + 3.2), Vector2(0.0, vtx_top + 3.2)]), 6)
		k.paint(SCREW, 0.35, 0.9)
		k.lathe(PackedVector2Array([Vector2(0.0, bottom_y - 1.6), Vector2(1.4, bottom_y - 1.5), Vector2(2.5, bottom_y - 0.9), Vector2(2.8, bottom_y), Vector2(0.0, bottom_y)]), 12, true, false)
	var parts: Array = [
		[BOARD, 0.5, 0.0, Vector3(0.0, esc_y + 0.8, 0.0), Vector3(36.0, 1.6, 36.0), 3.0],
		[BOARD, 0.5, 0.0, Vector3(0.0, fc_y + 0.8, 0.0), Vector3(36.0, 1.6, 36.0), 3.0],
		[BOARD, 0.5, 0.0, Vector3(0.0, vtx_y + 0.6, 0.0), Vector3(35.0, 1.2, 35.0), 3.0],
		# The flight controller: its processor, gyro, baro, plugs, the USB
		# port, the boot button.
		[CHIP, 0.4, 0.0, Vector3(0.0, fc_top + 0.5, 1.0), Vector3(7.5, 1.0, 7.5), 0.3],
		[CHIP, 0.4, 0.0, Vector3(-6.5, fc_top + 0.45, -7.5), Vector3(3.2, 0.9, 3.2), 0.2],
		[STEEL, 0.4, 0.8, Vector3(6.5, fc_top + 0.5, -7.5), Vector3(2.5, 1.0, 2.5), 0.2],
		[CHIP, 0.4, 0.0, Vector3(8.0, fc_top + 0.45, 4.0), Vector3(4.0, 0.9, 5.0), 0.2],
		[PLUG, 0.6, 0.0, Vector3(-10.8, fc_top + 1.5, 10.0), Vector3(3.2, 3.0, 8.0), 0.3],
		[PLUG, 0.6, 0.0, Vector3(10.8, fc_top + 1.5, 10.0), Vector3(3.2, 3.0, 8.0), 0.3],
		[PLUG, 0.6, 0.0, Vector3(0.0, fc_top + 1.5, 14.5), Vector3(10.0, 3.0, 3.2), 0.3],
		[PLUG, 0.6, 0.0, Vector3(-8.0, fc_top + 1.5, -12.0), Vector3(7.0, 3.0, 3.2), 0.3],
		[STEEL, 0.3, 0.9, Vector3(-16.3, fc_top + 1.4, 1.0), Vector3(7.4, 3.0, 9.0), 1.2],
		[STEEL, 0.4, 0.8, Vector3(7.0, fc_top + 0.6, 10.0), Vector3(3.0, 1.2, 2.4), 0.3],
		# The transmitter's shield and its heatsink's base.
		[STEEL, 0.4, 0.8, Vector3(0.0, vtx_top + 0.5, 0.0), Vector3(27.0, 1.0, 27.0), 4.0],
		[HEATSINK, 0.45, 0.7, Vector3(0.0, vtx_top + 2.0, 0.0), Vector3(26.0, 2.0, 26.0), 5.0],
		[GOLD, 0.35, 0.9, Vector3(0.0, vtx_top + 0.6, 15.5), Vector3(3.0, 1.2, 3.0), 0.5],
	]
	# The ESC: six FETs, a driver and a processor to each motor, its pads.
	for s: Vector2 in stack_holes:
		var q := s / STACK
		for col in 3:
			for row in 2:
				parts.append([MOSFET, 0.4, 0.0, Vector3(q.x * (7.5 + col * 3.8), esc_top + 0.45, q.y * (10.0 + row * 4.2)), Vector3(3.4, 0.9, 3.4), 0.2])
		parts.append([CHIP, 0.4, 0.0, Vector3(q.x * 9.0, esc_top + 0.45, q.y * 4.5), Vector3(4.0, 0.9, 4.0), 0.2])
		parts.append([CHIP, 0.4, 0.0, Vector3(q.x * 3.6, esc_top + 0.4, q.y * 13.0), Vector3(3.2, 0.8, 3.2), 0.2])
		for p in 3:
			parts.append([GOLD, 0.35, 0.9, Vector3(q.x * 16.2, esc_top + 0.15, q.y * (1.6 + p * 2.4)), Vector3(2.6, 0.3, 2.0), 0.2])
	for side: float in [-1.0, 1.0]:
		parts.append([GOLD, 0.35, 0.9, Vector3(side * 3.5 - 2.0, esc_top + 0.15, 16.4), Vector3(4.0, 0.3, 2.6), 0.3])
	for part: Array in parts:
		k.paint(part[0], part[1], part[2])
		k.place(part[3])
		k.box(part[4], part[5])
	k.paint(HEATSINK, 0.45, 0.7)
	for fin in 7:
		k.place(Vector3(-10.8 + fin * 3.6, vtx_top + 3.0 + 3.0, 0.0))
		k.box(Vector3(1.2, 6.0, 24.0 if absi(fin - 3) < 3 else 18.0), 0.6)
	k.place()
	# Two of the flight controller's lights.
	k.paint(RX_LIGHT, 0.4, 0.0, Kit.GLOW)
	k.place(Vector3(-2.5, fc_top + 0.3, -13.0))
	k.box(Vector3(1.6, 0.6, 1.0))
	k.paint(GPS_LIGHT, 0.4, 0.0, Kit.GLOW)
	k.place(Vector3(-0.4, fc_top + 0.3, -13.0))
	k.box(Vector3(1.6, 0.6, 1.0))
	# The harness from the flight controller down to the ESC.
	k.place()
	k.paint(WIRE, 0.55)
	for w in 6:
		var x := -2.5 + w
		k.wire(Kit.smooth(PackedVector3Array([Vector3(x, fc_top + 2.2, 15.5), Vector3(x, fc_top + 1.5, 19.0), Vector3(x, esc_top + 4.0, 20.0), Vector3(x, esc_top + 0.8, 17.5)]), 3), 0.35, 4)

	# The motors' still parts, the legs under them, three leads from each
	# along its arm, two ties round it, and a light on it.
	var stator_top := seat - 2.4
	var leg := PackedVector2Array([
		Vector2(0.0, arm_bottom), Vector2(15.5, arm_bottom), Vector2(15.5, arm_bottom - 2.2), Vector2(14.0, arm_bottom - 3.6),
		Vector2(9.5, arm_bottom - 6.5), Vector2(7.6, arm_bottom - 14.0), Vector2(6.2, 0.5 * (arm_bottom + floor_y)),
		Vector2(6.0, floor_y + 12.0), Vector2(7.6, floor_y + 6.0), Vector2(7.8, floor_y + 3.0), Vector2(6.6, floor_y + 0.7),
		Vector2(4.0, floor_y), Vector2(0.0, floor_y),
	])
	for m in motors.size():
		var motor := motors[m]
		var root := roots[m]
		var along := alongs[m]
		var length := lengths[m]
		k.place(Vector3(motor.x, 0.0, motor.y))
		k.paint(MOTOR_BASE, 0.4, 0.85)
		k.lathe(PackedVector2Array([Vector2(0.0, arm_top), Vector2(15.0, arm_top), Vector2(15.0, arm_top + 1.6), Vector2(13.6, arm_top + 2.8), Vector2(0.0, arm_top + 2.8)]), 32)
		k.paint(MOTOR_WINDING, 0.45, 0.7)
		k.lathe(PackedVector2Array([Vector2(0.0, arm_top + 2.8), Vector2(STATOR_RADIUS, arm_top + 2.8), Vector2(STATOR_RADIUS, stator_top), Vector2(0.0, stator_top)]), 24)
		k.paint(TPU, 0.8)
		k.lathe(leg, 24, true, false)
		k.place()
		k.paint(WIRE, 0.55)
		var s := Vector2(signf(motor.x), signf(motor.y))
		for w in 3:
			var off := (w - 1.0) * 1.9
			var pad := Vector2(16.2 * s.x, (1.6 + w * 2.4) * s.y)
			var path := PackedVector3Array([
				Vector3(pad.x, esc_top + 0.5, pad.y),
				Vector3(pad.x + 4.0 * s.x, esc_top + 0.6, pad.y + 2.0 * s.y),
				Vector3(22.0 * s.x + off * 0.3, clamp_top + 1.2, (18.0 + w * 1.9) * s.y),
				_on_arm(root, along, 18.0, off * s.x * s.y, clamp_top + 0.2),
				_on_arm(root, along, 26.0, off * s.x * s.y, arm_top + 0.95),
				_on_arm(root, along, length - 26.0, off * s.x * s.y, arm_top + 0.95),
				_on_arm(root, along, length - 14.0, off * 0.6 * s.x * s.y, arm_top + 1.6),
			])
			k.wire(Kit.smooth(path, 3), 0.85, 6)
		var tie_side := Vector3(along.x, 0.0, along.y)
		for t: float in [48.0, length - 40.0]:
			k.paint(TPU_DARK, 0.7)
			var loop := PackedVector3Array()
			var middle := _on_arm(root, along, t, 0.0, 0.0)
			var left := Vector3(-along.y, 0.0, along.x)
			for p in Kit.rounded_rect(Vector2(0.0, 0.5 * (arm_bottom - 0.4 + arm_top + 2.3)), Vector2(19.8, arm_top + 2.3 - arm_bottom + 0.4), 1.6, 2):
				loop.append(middle + left * p.x + Vector3.UP * p.y)
			k.sweep(loop, Kit.strip(0.7, 2.6), tie_side, true)
			k.at = Transform3D(Basis(tie_side.cross(Vector3.UP).normalized(), Vector3.UP, -tie_side), middle + Vector3(0.0, arm_top + 3.0, 0.0) + left * 6.0)
			k.box(Vector3(3.2, 2.4, 4.0), 0.5)
			k.place()
		# A light on each arm: white ahead, red behind.
		k.paint(HEAD_LIGHT if motor.y < 0.0 else TAIL_LIGHT, 0.4, 0.0, Kit.GLOW)
		var lamp := _on_arm(root, along, length - 32.0, -5.0 * s.x * s.y, arm_top + 0.6)
		k.at = Transform3D(Basis(Vector3(along.x, 0.0, along.y), Vector3.UP, Vector3(-along.y, 0.0, along.x)), lamp)
		k.box(Vector3(14.0, 1.2, 3.2), 0.4)
		k.place()

	# The FPV camera in its TPU cage on the front standoffs, looking up by
	# `lens_tilt`; its lead back to the transmitter.
	var tilt := deg_to_rad(lens_tilt)
	var looks := Vector3(0.0, sin(tilt), -cos(tilt))
	var pivot := CAMERA_PIVOT
	k.paint(TPU, 0.8)
	for side: float in [-1.0, 1.0]:
		k.place()
		k.extrude(Kit.rounded_rect(Vector2(side * 14.6, -64.5), Vector2(10.2, 19.0), 3.0), clamp_top + 0.2, plate_bottom - 4.0, 0.8,
			[Kit.circle(Vector2(side * 16.0, -64.0), 2.6, 12)])
	k.at = Transform3D(Basis(Vector3.RIGHT, tilt), pivot)
	k.paint(CAMERA, 0.45, 0.3)
	k.at = Transform3D(Basis(Vector3.RIGHT, tilt) * LENGTHWISE, pivot)
	k.box(Vector3(19.0, 15.0, 19.0), 2.2, 0.6)
	for side: float in [-1.0, 1.0]:
		k.at = Transform3D(_turn(Vector3(side, 0.0, 0.0)), pivot)
		k.paint(SCREW, 0.35, 0.9)
		k.lathe(PackedVector2Array([Vector2(0.0, 9.5), Vector2(2.2, 9.5), Vector2(2.0, 10.4), Vector2(1.2, 10.8), Vector2(0.0, 10.9)]), 10, true, false)
	var lens := pivot + looks * 7.5
	k.at = Transform3D(_turn(looks), lens)
	k.paint(CAMERA, 0.3, 0.6)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(7.2, 0.0), Vector2(7.2, 2.6), Vector2(6.4, 3.2), Vector2(6.4, 6.6), Vector2(5.9, 7.4), Vector2(0.0, 7.4)]), 24)
	k.paint(GLASS, 0.05, 0.7)
	k.lathe(PackedVector2Array([Vector2(0.0, 7.3), Vector2(4.9, 7.3), Vector2(4.6, 7.9), Vector2(3.6, 8.4), Vector2(1.8, 8.7), Vector2(0.0, 8.75)]), 20, true, false)
	k.place()
	k.paint(WIRE, 0.55)
	k.wire(Kit.smooth(PackedVector3Array([pivot - looks * 7.0 + Vector3(0, -2, 0), pivot + Vector3(0.0, -4.0, 14.0), Vector3(3.0, fc_top + 6.0, -26.0), Vector3(6.0, vtx_top + 0.8, -15.0)]), 4), 0.9, 6)

	# The GoPro on its cradle: a base on the top plate, a wedge that tilts
	# it up, a tray and two side walls. Seen from ahead its lens is on the
	# left, its front screen on the right; the big screen at the back.
	var gopro_y := plate_top + 5.0
	var gp := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(GOPRO_TILT)), Vector3(0.0, gopro_y, GOPRO_BACK))
	var front_z := GOPRO_BACK - GOPRO.z * cos(deg_to_rad(GOPRO_TILT))
	k.paint(TPU, 0.8)
	k.place()
	k.extrude(Kit.rounded_rect(Vector2(0.0, 0.5 * (front_z - 4.0 + GOPRO_BACK + 2.0)), Vector2(WIDE - 2.0, GOPRO_BACK + 2.0 - front_z + 4.0), 4.0), plate_top, plate_top + 2.5, 0.6)
	var rise := tan(deg_to_rad(GOPRO_TILT))
	k.at = Transform3D(SIDEWAYS, Vector3.ZERO)
	k.extrude(PackedVector2Array([
		Vector2(front_z - 2.0, plate_top + 2.4), Vector2(GOPRO_BACK + 1.0, plate_top + 2.4),
		Vector2(GOPRO_BACK + 1.0, gopro_y - 1.0), Vector2(front_z - 2.0, gopro_y - 1.0 + (GOPRO_BACK + 3.0 - front_z) * rise),
	]), -12.0, 12.0, 0.6)
	k.at = gp * Transform3D(SIDEWAYS, Vector3.ZERO)
	k.extrude(Kit.rounded_rect(Vector2(-0.5 * GOPRO.z, -1.5), Vector2(GOPRO.z + 3.0, 3.0), 1.0), -0.5 * GOPRO.x - 2.6, 0.5 * GOPRO.x + 2.6, 0.5)
	for side: float in [-1.0, 1.0]:
		var x0 := side * 0.5 * GOPRO.x
		k.extrude(Kit.rounded_rect(Vector2(-0.5 * GOPRO.z, 5.0), Vector2(GOPRO.z + 3.0, 16.0), 3.0), minf(x0, x0 + side * 2.6), maxf(x0, x0 + side * 2.6), 0.6)
	k.extrude(PackedVector2Array([Vector2(-GOPRO.z - 1.6, -3.0), Vector2(-GOPRO.z, -3.0), Vector2(-GOPRO.z, 4.0), Vector2(-GOPRO.z - 1.6, 4.0)]), -26.0, 26.0, 0.3)
	# Screws through the base into the front standoffs.
	k.paint(SCREW, 0.35, 0.9)
	for side: float in [-1.0, 1.0]:
		k.place(Vector3(side * 16.0, 0.0, -64.0))
		var base_top := plate_top + 2.5
		k.lathe(PackedVector2Array([Vector2(0.0, base_top), Vector2(2.8, base_top), Vector2(2.5, base_top + 0.9), Vector2(1.4, base_top + 1.5), Vector2(0.0, base_top + 1.6)]), 12, true, false)
	k.paint(GOPRO_BODY, 0.75, 0.05)
	k.at = gp * Transform3D(LENGTHWISE, Vector3(0.0, 0.5 * GOPRO.y, -0.5 * GOPRO.z))
	k.box(Vector3(GOPRO.x, GOPRO.z, GOPRO.y), 5.5, 1.4)
	# The lens: a square housing, its cover glass and the lens in it.
	var lens_at := Vector3(0.5 * GOPRO.x - 16.5, GOPRO.y - 16.5, -GOPRO.z)
	k.paint(CAMERA, 0.4, 0.2)
	k.at = gp * Transform3D(LENGTHWISE, lens_at + Vector3(0.0, 0.0, -2.8))
	k.box(Vector3(26.0, 5.6, 26.0), 4.5, 1.0)
	k.at = gp * Transform3D(_turn(Vector3.FORWARD), lens_at + Vector3(0.0, 0.0, -5.6))
	k.paint(GLASS, 0.08, 0.6)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(10.2, 0.0), Vector2(10.2, 0.4), Vector2(0.0, 0.4)]), 28)
	k.paint(CAMERA, 0.25, 0.5)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.3), Vector2(6.8, 0.3), Vector2(6.8, 1.4), Vector2(0.0, 1.4)]), 24)
	k.paint(GLASS, 0.03, 0.8)
	k.lathe(PackedVector2Array([Vector2(0.0, 1.3), Vector2(5.0, 1.3), Vector2(4.2, 2.6), Vector2(2.4, 3.3), Vector2(0.0, 3.5)]), 20, true, false)
	# The front screen, the big one at the back, the shutter on top, the
	# mode button on the side, the door's line.
	k.paint(SCREEN, 0.1, 0.3)
	k.at = gp * Transform3D(LENGTHWISE, Vector3(-0.5 * GOPRO.x + 18.0, 0.5 * GOPRO.y - 2.0, -GOPRO.z - 0.3))
	k.box(Vector3(26.0, 0.8, 26.0), 2.0)
	k.at = gp * Transform3D(LENGTHWISE, Vector3(0.0, 0.5 * GOPRO.y, 0.3))
	k.box(Vector3(60.0, 0.8, 40.0), 2.5)
	k.at = gp * Transform3D(Basis.IDENTITY, Vector3(-0.5 * GOPRO.x + 16.0, GOPRO.y, -0.5 * GOPRO.z))
	k.paint(RECORD, 0.4)
	k.lathe(PackedVector2Array([Vector2(0.0, -0.2), Vector2(6.4, -0.2), Vector2(6.4, 0.6), Vector2(0.0, 0.6)]), 24)
	k.paint(GOPRO_BUTTON, 0.4, 0.4)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.5), Vector2(5.0, 0.5), Vector2(4.6, 1.6), Vector2(0.0, 1.8)]), 24)
	k.at = gp * Transform3D(Basis.IDENTITY, Vector3(-0.5 * GOPRO.x - 0.4, GOPRO.y - 14.0, -0.5 * GOPRO.z))
	k.box(Vector3(1.4, 7.0, 12.0), 0.6)
	k.paint(CAMERA, 0.8)
	k.at = gp * Transform3D(Basis.IDENTITY, Vector3(0.5 * GOPRO.x + 0.15, 0.5 * GOPRO.y + 3.0, -0.5 * GOPRO.z))
	k.box(Vector3(0.5, 32.0, 0.8))

	# The pack on its pad, lying fore and aft, its band, and the two
	# straps round it and the top plate, each with its buckle.
	var pack_y := plate_top + 1.0 + 0.5 * PACK.y
	var pack_top := pack_y + 0.5 * PACK.y
	var pack_back := PACK_Z + 0.5 * PACK.z
	k.place(Vector3(0.0, plate_top + 0.5, PACK_Z))
	k.paint(BATTERY_PAD, 0.95)
	k.box(Vector3(34.0, 1.0, 96.0), 3.0)
	k.at = Transform3D(LENGTHWISE, Vector3(0.0, pack_y, PACK_Z))
	k.paint(BATTERY, 0.45, 0.15)
	k.box(Vector3(PACK.x, PACK.z, PACK.y), 3.0, 1.2)
	k.paint(BATTERY_LABEL, 0.4, 0.1)
	k.box(Vector3(PACK.x + 0.3, 52.0, PACK.y + 0.3), 3.1)
	k.paint(BATTERY_TEXT, 0.5)
	k.at = Transform3D(LENGTHWISE, Vector3(0.5 * PACK.x + 0.2, pack_y + 4.0, PACK_Z - 6.0))
	k.box(Vector3(0.3, 30.0, 6.0))
	k.at = Transform3D(LENGTHWISE, Vector3(-0.5 * PACK.x - 0.2, pack_y + 4.0, PACK_Z - 6.0))
	k.box(Vector3(0.3, 30.0, 6.0))
	for z: float in STRAPS:
		k.place()
		k.paint(STRAP, 0.9)
		var low := plate_bottom - 0.55
		var high := pack_top + 0.6
		var wide := 0.5 * PACK.x + 0.6
		var loop := PackedVector3Array()
		for p: Vector2 in [
			Vector2(11.0, low), Vector2(11.0, plate_top + 0.5), Vector2(wide - 1.5, plate_top + 0.9), Vector2(wide, plate_top + 3.0),
			Vector2(wide, high - 3.0), Vector2(wide - 2.0, high), Vector2(2.0 - wide, high), Vector2(-wide, high - 3.0),
			Vector2(-wide, plate_top + 3.0), Vector2(1.5 - wide, plate_top + 0.9), Vector2(-11.0, plate_top + 0.5), Vector2(-11.0, low),
		]:
			loop.append(Vector3(p.x, p.y, z))
		k.sweep(loop, Kit.strip(1.0, 20.0), Vector3.BACK, true)
		k.place(Vector3(6.0, high + 1.4, z))
		k.paint(BUCKLE, 0.35, 0.85)
		k.box(Vector3(18.0, 2.2, 22.0), 2.0, 0.4)
		k.paint(STRAP, 0.9)
		k.place()
		k.sweep(PackedVector3Array([Vector3(15.0, high + 0.4, z), Vector3(wide + 3.5, high - 1.0, z), Vector3(wide + 5.0, high - 8.0, z)]), Kit.strip(1.0, 20.0), Vector3.BACK)

	# At the back of the pack: its leads to the XT60 pair lying on the top
	# plate, the frame's leads from there down between the plates to the
	# ESC's pads with the capacitor, and the balance lead and its plug tucked
	# under the rear strap.
	var xt := Vector3(-14.0, plate_top + 4.3, pack_back + 6.0)
	var xt60 := PackedVector2Array([Vector2(-7.9, -4.1), Vector2(5.4, -4.1), Vector2(7.9, -1.6), Vector2(7.9, 1.6), Vector2(5.4, 4.1), Vector2(-7.9, 4.1)])
	k.paint(XT60, 0.5)
	k.at = Transform3D(LENGTHWISE, Vector3(xt.x, xt.y, 0.0))
	k.extrude(xt60, -(xt.z + 16.0), -xt.z, 0.5)
	k.extrude(Kit.grown(xt60, -0.4), -(xt.z + 31.0), -(xt.z + 15.0), 0.5)
	k.place()
	for side: float in [-1.0, 1.0]:
		k.paint(WIRE_PLUS if side < 0.0 else WIRE, 0.5)
		var x := xt.x + 2.6 * side
		k.wire(Kit.smooth(PackedVector3Array([
			Vector3(x, pack_y - 9.0, pack_back - 3.0), Vector3(x, pack_y - 9.0, pack_back + 2.0), Vector3(x, xt.y + 1.0, xt.z - 3.0), Vector3(x, xt.y, xt.z + 1.0),
		]), 3), 1.7, 8)
		k.wire(Kit.smooth(PackedVector3Array([
			Vector3(x, xt.y, xt.z + 30.0), Vector3(x, xt.y - 1.0, xt.z + 36.0), Vector3(x, plate_bottom - 6.0, xt.z + 38.0),
			Vector3(x, clamp_top + 6.0, BODY.x + 0.5 * BODY.y + 6.0), Vector3(x + 2.0, clamp_top + 2.2, 48.0),
			Vector3(-6.5 + side * 2.5, esc_top + 4.0, 24.0), Vector3(side * 3.5 - 2.0, esc_top + 0.9, 17.0),
		]), 4), 1.7, 8)
	k.paint(CAPACITOR, 0.35, 0.4)
	k.place(Vector3(0.5, clamp_top + 5.4, 24.5), Vector3.RIGHT)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(5.0, 0.0), Vector2(5.0, 19.0), Vector2(4.5, 19.6), Vector2(0.0, 19.6)]), 16)
	k.place()
	k.paint(STEEL, 0.4, 0.8)
	for side: float in [-1.0, 1.0]:
		k.wire(PackedVector3Array([Vector3(0.6, clamp_top + 5.4 + side * 2.0, 24.5), Vector3(-1.0, clamp_top + 5.0 + side * 1.5, 22.0), Vector3(side * 3.5 - 2.0, esc_top + 0.5, 17.6)]), 0.35, 4)
	k.paint(WIRE, 0.6)
	for w in 7:
		var x := 6.0 + (w - 3) * 1.1
		k.wire(Kit.smooth(PackedVector3Array([
			Vector3(x, pack_top - 4.0, pack_back - 1.0), Vector3(x, pack_top - 2.0, pack_back + 3.0), Vector3(x, pack_top + 1.2, pack_back - 2.0), Vector3(x, pack_top + 1.3, pack_back - 5.0),
		]), 3), 0.45, 5)
	k.paint(PLUG, 0.6)
	k.place(Vector3(6.0, pack_top + 2.6, pack_back - 7.5))
	k.box(Vector3(19.0, 4.8, 6.0), 0.6)

	# The tail: the GPS on its mast with its light, the lollipop video
	# antenna on a TPU mount, both on the top plate's end; the receiver and
	# the finder buzzer between the plates.
	var mast_top := plate_top + 62.0
	k.place(Vector3(0.0, plate_top + 4.0, MAST_Z))
	k.paint(TPU_DARK, 0.6, 0.2)
	k.box(Vector3(12.0, 8.0, 12.0), 2.0, 0.6)
	k.place(Vector3(0.0, plate_top + 9.0, MAST_Z), Vector3.RIGHT)
	k.paint(SCREW, 0.35, 0.9)
	k.lathe(PackedVector2Array([Vector2(0.0, -7.6), Vector2(3.6, -7.6), Vector2(3.6, 7.6), Vector2(0.0, 7.6)]), 12)
	k.place(Vector3(0.0, 0.0, MAST_Z))
	k.paint(CARBON, 0.3, 0.0, Kit.WEAVE)
	k.lathe(PackedVector2Array([Vector2(0.0, plate_top + 8.0), Vector2(3.0, plate_top + 8.0), Vector2(3.0, mast_top), Vector2(0.0, mast_top)]), 12)
	k.paint(TPU_DARK, 0.6)
	k.lathe(PackedVector2Array([Vector2(0.0, mast_top - 6.0), Vector2(5.0, mast_top - 6.0), Vector2(6.5, mast_top), Vector2(0.0, mast_top)]), 16)
	k.place(Vector3(0.0, mast_top + 3.5, MAST_Z))
	k.box(Vector3(27.0, 7.0, 27.0), 4.0, 1.0)
	k.place(Vector3(0.0, mast_top + 7.4, MAST_Z))
	k.paint(BOARD, 0.5)
	k.box(Vector3(24.0, 0.8, 24.0), 2.0)
	k.place(Vector3(0.0, mast_top + 9.8, MAST_Z))
	k.paint(PATCH, 0.7)
	k.box(Vector3(18.0, 4.0, 18.0), 0.5, 0.3)
	k.paint(STEEL, 0.3, 0.9)
	k.place(Vector3(2.0, mast_top + 11.8, MAST_Z - 2.0))
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(1.6, 0.0), Vector2(1.6, 0.3), Vector2(0.0, 0.3)]), 10)
	k.paint(GPS_LIGHT, 0.4, 0.0, Kit.GLOW)
	k.place(Vector3(0.0, mast_top + 3.5, MAST_Z + 13.6))
	k.box(Vector3(3.0, 1.6, 0.6))
	k.paint(TAIL_LIGHT, 0.4, 0.0, Kit.GLOW)
	k.place(Vector3(-5.0, mast_top + 3.5, MAST_Z + 13.6))
	k.box(Vector3(3.0, 1.6, 0.6))
	k.place()
	k.paint(WIRE, 0.55)
	k.wire(Kit.smooth(PackedVector3Array([Vector3(-3.0, mast_top - 2.0, MAST_Z + 1.5), Vector3(-3.4, plate_top + 20.0, MAST_Z + 2.0), Vector3(-3.4, plate_top + 9.0, MAST_Z + 7.0), Vector3(-3.0, plate_bottom - 4.0, MAST_Z + 8.0), Vector3(-3.0, fc_top + 4.0, 40.0), Vector3(-11.5, fc_top + 3.0, 13.0)]), 3), 0.7, 5)
	# The video antenna: SMA through its mount, pointing back and up.
	var ant_at := Vector3(12.0, plate_top + 4.5, MAST_Z + 2.0)
	var ant_up := Vector3(0.0, sin(deg_to_rad(45.0)), cos(deg_to_rad(45.0)))
	k.paint(TPU, 0.8)
	k.at = Transform3D(SIDEWAYS, Vector3.ZERO)
	k.extrude(PackedVector2Array([Vector2(MAST_Z - 6.0, plate_top), Vector2(MAST_Z + 5.0, plate_top), Vector2(MAST_Z + 7.5, plate_top + 4.0), Vector2(MAST_Z - 1.0, plate_top + 11.0), Vector2(MAST_Z - 6.0, plate_top + 8.0)]), 7.0, 17.0, 0.6)
	k.at = Transform3D(_turn(ant_up), ant_at + ant_up * 2.0)
	k.paint(GOLD, 0.3, 0.9)
	k.lathe(PackedVector2Array([Vector2(0.0, -2.0), Vector2(4.6, -2.0), Vector2(4.6, 1.0), Vector2(3.2, 1.0), Vector2(3.2, 8.0), Vector2(0.0, 8.0)]), 6)
	k.paint(ANTENNA, 0.6)
	k.lathe(PackedVector2Array([
		Vector2(0.0, 7.0), Vector2(3.6, 7.0), Vector2(3.6, 12.0), Vector2(1.6, 14.0), Vector2(1.6, 34.0), Vector2(4.5, 36.0),
		Vector2(7.6, 40.0), Vector2(8.4, 45.0), Vector2(7.4, 50.0), Vector2(4.4, 53.0), Vector2(0.0, 54.0),
	]), 20, true, false)
	k.place()
	k.paint(WIRE, 0.5)
	k.wire(Kit.smooth(PackedVector3Array([Vector3(0.0, vtx_top + 0.9, 15.5), Vector3(6.0, vtx_top + 2.5, 30.0), Vector3(12.0, plate_bottom - 2.0, 62.0), Vector3(12.0, plate_bottom - 1.0, MAST_Z - 2.0), ant_at + Vector3(0.0, -2.0, 0.0)]), 3), 0.55, 5)
	# The receiver in its heat-shrink on the arm plate, its light; the
	# buzzer beside it, looking back.
	k.place(Vector3(13.0, clamp_top + 2.5, 46.0))
	k.paint(SHRINK, 0.5, 0.1)
	k.box(Vector3(10.0, 5.0, 18.0), 1.5, 0.8)
	k.paint(RX_LIGHT, 0.4, 0.0, Kit.GLOW)
	k.place(Vector3(13.0, clamp_top + 5.1, 50.0))
	k.box(Vector3(2.0, 0.4, 1.4))
	k.place(Vector3(2.0, clamp_top + 3.6, 56.0))
	k.paint(TPU_DARK, 0.5, 0.1)
	k.box(Vector3(12.0, 7.2, 18.0), 1.5, 0.6)
	k.place(Vector3(2.0, clamp_top + 3.6, 65.0), Vector3.BACK)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(3.2, 0.0), Vector2(3.2, 0.8), Vector2(1.6, 0.8), Vector2(1.6, 0.2), Vector2(0.0, 0.2)]), 16)
	k.paint(TAIL_LIGHT, 0.4, 0.0, Kit.GLOW)
	k.place(Vector3(-2.5, clamp_top + 6.0, 65.0))
	k.box(Vector3(2.0, 1.2, 0.6))
	k.place()
	k.paint(WIRE, 0.55)
	for w in 3:
		k.wire(Kit.smooth(PackedVector3Array([Vector3(11.0 + w, clamp_top + 2.5, 37.0), Vector3(11.0 + w, clamp_top + 3.0, 33.0), Vector3(10.0 + w, fc_top + 2.6, 20.0), Vector3(10.5 + w, fc_top + 2.0, 14.0)]), 3), 0.35, 4)
		k.wire(Kit.smooth(PackedVector3Array([Vector3(1.0 + w, clamp_top + 3.6, 47.0), Vector3(1.0 + w, clamp_top + 4.0, 40.0), Vector3(-6.0 + w, fc_top + 3.0, 20.0), Vector3(-10.0 + w, fc_top + 3.0, 13.0)]), 3), 0.3, 4)

	# The receiver's Immortal T: its lead out at the back and down, the T
	# just behind the plates, a leg tied along each rear arm.
	var tee := Vector3(0.0, arm_top - 2.5, BODY.x + 0.5 * BODY.y + 5.0)
	k.paint(ANTENNA, 0.55)
	k.wire(Kit.smooth(PackedVector3Array([Vector3(13.0, clamp_top + 2.5, 55.0), Vector3(9.0, clamp_top + 1.5, 62.0), Vector3(3.0, clamp_top - 1.0, tee.z), tee + Vector3(0.0, 2.5, 0.0)]), 3), 0.9, 6)
	k.at = Transform3D(_turn(Vector3.RIGHT), tee)
	k.lathe(PackedVector2Array([Vector2(0.0, -6.0), Vector2(2.4, -6.0), Vector2(2.6, -4.0), Vector2(2.6, 4.0), Vector2(2.4, 6.0), Vector2(0.0, 6.0)]), 10, true, false)
	k.place()
	for m in motors.size():
		if motors[m].y < 0.0:
			continue
		var s := signf(motors[m].x)
		var root := roots[m]
		var along := alongs[m]
		# The arm's rear edge: to the left of a right arm, the right of a left.
		var edge := 8.6 * s
		var leg_path := Kit.smooth(PackedVector3Array([
			tee + Vector3(5.5 * s, 0.0, 0.0), tee + Vector3(13.0 * s, 0.0, -2.5),
			_on_arm(root, along, 30.0, edge, tee.y), _on_arm(root, along, 54.0, edge, tee.y), _on_arm(root, along, 88.0, edge, tee.y),
		]), 4)
		k.paint(ANTENNA, 0.55)
		k.wire(leg_path, 0.75, 6)
		k.place(_on_arm(root, along, 88.0, edge, tee.y), Vector3(along.x, 0.0, along.y))
		k.paint(ANTENNA_TIP, 0.5)
		k.lathe(PackedVector2Array([Vector2(0.0, -6.0), Vector2(1.05, -6.0), Vector2(1.05, 0.6), Vector2(0.0, 1.0)]), 8)
		k.place()

	# The tow release under the middle: a TPU bracket on the bottom plate,
	# a 2.5 g servo hanging from it, a steel hook whose inside is the sim's
	# hook point; the servo's horn and pin (what moves) close its mouth.
	var h := hook * 1000.0
	var bracket := bottom_y - 4.0
	var bend := h.y + 4.0
	var tip := bend + 4.0
	var gap := 0.5 * (tip + bracket)
	var release_at := Vector3(h.x - 3.0, gap + 1.0, h.z + 0.5)
	k.place(Vector3(h.x - 3.0, 0.5 * (bottom_y + bracket), h.z))
	k.paint(TPU, 0.8)
	k.box(Vector3(24.0, bottom_y - bracket, 26.0), 3.0, 0.6)
	k.place(Vector3(h.x - 8.6, bracket - 7.5, h.z))
	k.paint(CAMERA, 0.5, 0.1)
	k.box(Vector3(8.4, 15.0, 17.0), 0.8, 0.4)
	k.place(Vector3(h.x - 8.6, bracket - 3.0, h.z))
	k.box(Vector3(8.4, 1.2, 24.0), 0.6)
	k.place(release_at, Vector3.RIGHT)
	k.paint(STEEL, 0.4, 0.8)
	k.lathe(PackedVector2Array([Vector2(0.0, -1.4), Vector2(2.2, -1.4), Vector2(2.2, -0.7), Vector2(1.0, -0.7), Vector2(1.0, 0.0), Vector2(0.0, 0.0)]), 12)
	k.place()
	k.paint(STEEL, 0.25, 0.95)
	var hook_path := PackedVector3Array([Vector3(h.x, bracket + 1.0, h.z - 5.0)])
	for step in 13:
		var a := PI * step / 12.0
		hook_path.append(Vector3(h.x, bend - 5.0 * sin(a), h.z - 5.0 * cos(a)))
	hook_path.append(Vector3(h.x, tip, h.z + 5.0))
	k.wire(hook_path, 1.0, 8)
	k.paint(WIRE, 0.55)
	for w in 3:
		k.wire(Kit.smooth(PackedVector3Array([Vector3(h.x - 8.6 + (w - 1) * 1.0, bracket - 14.0, h.z - 8.5), Vector3(h.x - 8.6 + (w - 1) * 1.0, bracket - 12.0, h.z - 11.0), Vector3(h.x - 6.0 + (w - 1), bottom_y - 1.0, h.z - 7.0), Vector3(h.x - 3.0 + (w - 1), bottom_y + 2.0, h.z - 4.0)]), 3), 0.35, 4)

	# The release's moving part, about its pivot: the horn, and the pin
	# across the hook's mouth.
	var latch := Kit.new()
	latch.paint(PLUG, 0.6)
	latch.at = Transform3D(SIDEWAYS, Vector3.ZERO)
	latch.extrude(Kit.joined([Kit.circle(Vector2.ZERO, 2.4, 12), Kit.slot(Vector2.ZERO, Vector2(h.z + 5.0 - release_at.z, gap - release_at.y), 1.4, 4)]), -0.6, 0.6, 0.2)
	latch.place()
	latch.paint(STEEL, 0.3, 0.9)
	var pin := Vector3(0.0, gap - release_at.y, h.z + 5.0 - release_at.z)
	latch.wire(PackedVector3Array([pin, pin + Vector3(6.2, 0.0, 0.0)]), 0.6, 6)

	# What turns: the bell with its open top (the windings show through
	# it and under its rim), its red cap, the shaft, the washer and the
	# flanged nut on the prop, about the prop's middle.
	var bell := Kit.new()
	var bell_seat := -0.5 * PROP_HUB
	var bell_bottom := arm_top + 3.2 - hub
	bell.paint(MOTOR_BELL, 0.3, 0.9)
	bell.lathe(PackedVector2Array([
		Vector2(BELL_RADIUS - 1.4, bell_bottom), Vector2(BELL_RADIUS - 0.3, bell_bottom), Vector2(BELL_RADIUS, bell_bottom + 0.6),
		Vector2(BELL_RADIUS, bell_seat - 5.0), Vector2(BELL_RADIUS - 0.6, bell_seat - 4.4), Vector2(BELL_RADIUS - 0.6, bell_seat - 2.6),
		Vector2(BELL_RADIUS - 1.0, bell_seat - 1.8), Vector2(BELL_RADIUS - 1.4, bell_seat - 1.8),
	]), 40)
	var openings: Array = [Kit.circle(Vector2.ZERO, 2.6, 12)]
	for s in 6:
		var opening := PackedVector2Array()
		for step in 6:
			opening.append(Vector2.from_angle(TAU * s / 6.0 + deg_to_rad(-20.0 + 8.0 * step)) * 13.6)
		for step in 4:
			opening.append(Vector2.from_angle(TAU * s / 6.0 + deg_to_rad(13.0 - 8.7 * step)) * 6.4)
		openings.append(opening)
	bell.paint(MOTOR_CAP, 0.3, 0.85)
	bell.extrude(Kit.circle(Vector2.ZERO, BELL_RADIUS - 0.6, 40), bell_seat - 1.8, bell_seat, 0.3, openings)
	bell.paint(STEEL, 0.3, 0.9)
	bell.lathe(PackedVector2Array([Vector2(0.0, bell_seat - 2.4), Vector2(2.5, bell_seat - 2.4), Vector2(2.5, -bell_seat + 7.4), Vector2(2.2, -bell_seat + 7.8), Vector2(0.0, -bell_seat + 7.8)]), 10)
	bell.lathe(PackedVector2Array([Vector2(0.0, -bell_seat), Vector2(6.4, -bell_seat), Vector2(6.4, -bell_seat + 0.8), Vector2(0.0, -bell_seat + 0.8)]), 20)
	bell.paint(MOTOR_CAP, 0.3, 0.85)
	bell.lathe(PackedVector2Array([Vector2(0.0, -bell_seat + 0.8), Vector2(5.6, -bell_seat + 0.8), Vector2(5.6, -bell_seat + 1.8), Vector2(0.0, -bell_seat + 1.8)]), 20)
	bell.lathe(PackedVector2Array([Vector2(0.0, -bell_seat + 1.8), Vector2(4.6, -bell_seat + 1.8), Vector2(4.6, -bell_seat + 6.4), Vector2(3.9, -bell_seat + 7.0), Vector2(0.0, -bell_seat + 7.0)]), 6)

	# The props: two blades of a 7035 long-range prop, wide near the hub
	# and narrowing to a round tip, pitched for 3.5" a turn (steeper than
	# that is not moulded near the hub).
	var props: Array[ArrayMesh] = []
	var triangles := k.triangles() + 4 * bell.triangles() + latch.triangles()
	for lead: float in [1.0, -1.0]:
		var prop := Kit.new()
		prop.lathe(PackedVector2Array([Vector2(0.0, bell_seat), Vector2(6.8, bell_seat), Vector2(6.8, -bell_seat - 0.6), Vector2(6.2, -bell_seat), Vector2(0.0, -bell_seat)]), 20)
		for b in 2:
			prop.at = Transform3D(Basis(Vector3.UP, PI * b), Vector3.ZERO)
			prop.blade(5.8, radius,
				[[5.8, 9.5], [12.0, 14.0], [24.0, 17.0], [38.0, 16.6], [55.0, 14.2], [70.0, 11.6], [radius - 6.0, 8.8], [radius - 2.0, 6.0], [radius, 2.4]],
				[[5.8, 30.0], [12.0, 33.0], [20.0, 32.0], [30.0, 25.2], [45.0, 17.5], [60.0, 13.3], [75.0, 10.7], [radius, 9.1]],
				[[5.8, 0.0], [30.0, -1.2], [60.0, 0.4], [radius, 5.5]], lead)
		props.append(prop.mesh())
		triangles += 2 * prop.triangles()

	return {
		"body": k.mesh(true),
		"bell": bell.mesh(),
		# Clockwise seen from above first, as the layout's +1.
		"props": props,
		"front": PROP_FRONT,
		"rear": PROP_REAR,
		"camera_at": (lens + looks * 9.0) * 0.001,
		"camera_tilt": lens_tilt,
		"release": latch.mesh(),
		"release_at": release_at * 0.001,
		"release_axis": Vector3.RIGHT,
		# Swung up, the pin clears the hook's mouth.
		"release_open": deg_to_rad(-45.0),
		"triangles": triangles,
	}
