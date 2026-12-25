extends RefCounted
## The helicopter as it is drawn: a 700-size electric 3D helicopter of the
## Align T-Rex 700X / SAB Goblin 700 kind (no one kit copied; proportions
## from memory of the class), on the measures of `heli()` in
## crates/core/src/airframe.rs. Made here from measures (millimetres) with
## craft_kit.gd; `attach` puts it together in drone_model.gd.
##
## The parts, with their sizes (mm):
## - A painted fibreglass canopy, red with a white flash, a black pinstripe
##   and a black windscreen, 1.6 thick, 140 wide, from the nose (470 ahead
##   of the shaft, where the sim's nose contact is) back to the swashplate;
##   grommet knobs on its sides. Inside it, in the nose, the FPV camera (a
##   19 mm micro camera, its lens through the nose cap) where the on-board
##   view looks out.
## - Carbon side frames, 2.5 thick and 105 apart, cut out to show the two
##   6S 5000 mAh packs (49 x 47 x 160 each, side by side on a carbon tray,
##   two straps), the 520 KV motor (50 across, hanging upright under the
##   gear, its can with cooling grooves and windings glimpsed through the
##   top), the 12 tooth pinion and the 126 tooth main gear (101 across) with
##   the tail drive gear and the torque tube's pinion, the bearing blocks,
##   boom block, motor mount and the bottom plate; socket screws.
## - The three cyclic servos (standard size, 40 x 20 x 37) left front, right
##   front and behind (CCPM 120, as the sim's `servo_azimuth`), their arms
##   and three links up to the swashplate. The swashplate (76 across):
##   outer ring with its three balls and the anti-rotation pin running in
##   its guide on the right frame, the rotating inner ring.
## - The flybarless head: hub with the spindle housing, the head bolt, head
##   button; blade grips (bearing housing, fork, blade bolt and nut), the
##   pitch arms on the leading edge with their links down to the inner
##   ring. 700 mm class main blades: 62 chord (the sim's), NACA 0012 with a
##   14 thick flat-sided root, swept tip, untwisted, carbon with red and
##   white tip bands; rotor radius from the sim (750).
## - Tail boom (28 across, aluminium) from the boom block to the tail case,
##   its clamp, two carbon support rods; the tail servo on a boom clamp and
##   the pushrod in three guides to the bellcrank; the tail case with the
##   output shaft, pitch slider and the two-bladed tail rotor (radius 125,
##   chord 28 as the sim's) on the left, 58 out from the boom; horizontal
##   fin (260 span) and vertical fin (down to the sim's fin contact) in
##   carbon, a red tail light on the fin.
## - Landing gear: two arched struts each side, skid clamps, skid tubes
##   (12 across) 260 apart standing exactly on the sim's skid contacts, so
##   the skids' undersides are the ground (stance 240 below the centre of
##   mass: taller struts than a stock 700 has, as the sim's numbers want).
## - The ESC (with heatsink fins and its LED) on the right frame, the
##   receiver with two antennae on the left, a video antenna, the
##   flybarless unit (blue status LED) on the bottom plate, the battery
##   leads with their connectors, the motor wires, servo leads.
##
## Sizes from the sim: hub (layout[0]) 260 above the centre of mass, rotor
## radius (prop_radius), chord 62, tail rotor at layout[1] (930 behind,
## 70 up), radius 125, chord 28, the fins where the sim's panels are, the
## skid, nose, head and fin contact points, the stance. From memory: all
## else.
##
## Triangles / vertices (`build` returns the triangles in "triangles"):
## body 70,500 / 68,300 (with LODs for when it is small), main head
## 1,150 / 1,010, each main blade with its grip and pitch link
## 4,000 / 2,900, swashplate with its three servo links 3,700 / 3,400, tail
## hub 420 / 420, each tail blade with its grip 2,700 / 1,960, pitch slider
## 800 / 630. Draw calls: 11, nine meshes (body, swashplate, head, two main
## blades, tail hub, two tail blades, slider) and the two blur discs. The
## opaque parts share the kit's one material; each rotor's blades (with
## their grips, which turn and blur with them) have one that `update`
## fades, and each disc its own.
##
## Colours: canopy red (0.78, 0.06, 0.05) with white and black, carbon,
## aluminium, black anodised head and red head button and inner ring,
## blades carbon black with red and white tips. See the constants.
##
## What moves, and how:
## - The main rotor turns with `update` (clockwise from above, the sim's
##   `rotation`), its blades blurring into a disc banded like the tips.
## - The tail rotor turns with it (rotor 1 of the layout), the top blade
##   going back.
## - `Rig.steer(surfaces)` takes `Drone.get_surfaces()` (the three swash
##   servos -1..1 and the tail servo, as heli.rs has them) and unmixes them
##   as `Heli::unmix` does: the swashplate rises with the collective and
##   tilts with the cyclic; the blades take the collective, and the cyclic
##   once a turn by where each blade is (lowest pitch 90 degrees ahead of
##   where the disc goes down); turning, the disc tilts with the cyclic
##   (a quarter of it in the dampers, the rest in the blades' flapping);
##   the tail blades take 7 + 25 x servo degrees and the pitch slider slides
##   with them. All visible standing still too (pitch and swash only).
## - What the game does not hand over: the sim's own disc tilt (heli.rs's
##   flapping state, which lags the swashplate and blows back in forward
##   flight) is drawn from the commanded cyclic instead; a
##   `Drone.get_rotor_disc()` giving `s.heli`'s tilt would let `_pose` show
##   it as it is. The blades' chord and the tail rotor's radius and chord
##   are not handed over either: kept equal to `heli()`'s here. The FPV
##   camera now looks out of the nose cap at (0, 0.006, -0.473), level (the
##   old drawing had it at (0, 0.02, -0.40), inside the canopy).
## - Against the sim: the tail rotor turns 58 mm out from the boom, but the
##   sim's tail rotor contact is at x = -0.13 (72 mm further out than the
##   hub's nut): -0.08 would match the drawing. The head button's top is at
##   0.30, the head contact reaches 0.32.
##
## The integrator's lines in drone_model.gd:
##     const HeliCraft := preload("res://craft_heli.gd")
##     func setup_heli(layout: PackedVector4Array, prop_radius: float) -> void:
##         HeliCraft.attach(self, HeliCraft.build(layout, prop_radius), layout, prop_radius)
## and, first in `set_surfaces`, inside `if _heli_head != null:`
##         if _heli_head.has_method("steer"):
##             _heli_head.steer(surfaces)
##             return
## (The old setup_heli and _heli_rotor can go.)

const Kit := preload("res://craft_kit.gd")

# Colours (sRGB): change them here.
const CANOPY_RED := Color(0.78, 0.06, 0.05)
const CANOPY_WHITE := Color(0.93, 0.93, 0.91)
const CANOPY_BLACK := Color(0.03, 0.03, 0.035)
const CANOPY_INSIDE := Color(0.36, 0.35, 0.33)
const WINDSCREEN := Color(0.015, 0.02, 0.03)
const CARBON := Color(0.035, 0.036, 0.04)
const ALU := Color(0.72, 0.73, 0.75)
const ALU_DARK := Color(0.20, 0.21, 0.23)
const ANODISED := Color(0.05, 0.05, 0.055)
const ANODISED_RED := Color(0.62, 0.05, 0.05)
const STEEL := Color(0.58, 0.59, 0.61)
const PLASTIC := Color(0.04, 0.04, 0.045)
const RUBBER := Color(0.03, 0.03, 0.03)
const GEAR := Color(0.86, 0.84, 0.76)
const MOTOR_CAN := Color(0.10, 0.18, 0.42)
const MOTOR_TOP := Color(0.12, 0.12, 0.13)
const WINDING := Color(0.72, 0.38, 0.16)
const SERVO := Color(0.06, 0.06, 0.07)
const SERVO_LABEL := Color(0.80, 0.55, 0.08)
const BATTERY := Color(0.09, 0.09, 0.10)
const BATTERY_LABEL := Color(0.12, 0.38, 0.78)
const STRAP := Color(0.06, 0.06, 0.07)
const BUCKLE := Color(0.10, 0.10, 0.11)
const WIRE_RED := Color(0.72, 0.06, 0.04)
const WIRE_BLACK := Color(0.03, 0.03, 0.03)
const WIRE_SERVO := [Color(0.55, 0.30, 0.10), Color(0.75, 0.10, 0.05), Color(0.85, 0.65, 0.10)]
const CONNECTOR := Color(0.92, 0.45, 0.06)
const BALANCE := Color(0.92, 0.92, 0.88)
const ESC := Color(0.10, 0.10, 0.11)
const ESC_LABEL := Color(0.80, 0.08, 0.06)
const HEATSINK := Color(0.30, 0.31, 0.33)
const BOARD := Color(0.10, 0.10, 0.11)
const FBL_LABEL := Color(0.85, 0.85, 0.82)
const RECEIVER := Color(0.12, 0.12, 0.13)
const ANTENNA := Color(0.04, 0.04, 0.045)
const ANTENNA_TIP := Color(0.85, 0.85, 0.82)
const CAMERA := Color(0.03, 0.03, 0.035)
const GLASS := Color(0.03, 0.04, 0.08)
const LED_BLUE := Color(0.15, 0.45, 1.0)
const LED_GREEN := Color(0.15, 1.0, 0.25)
const TAIL_LIGHT := Color(1.0, 0.06, 0.03)
const BLADE := Color(0.045, 0.045, 0.05)
const BLADE_TIP := Color(0.85, 0.06, 0.05)
const BLADE_BAND := Color(0.93, 0.93, 0.91)

# Measures, mm. The rotors' from the sim; the rest the class's, from memory.
## The main blades' chord and the tail rotor's radius and chord: `heli()`'s
## (the game does not hand them over: kept equal here).
const CHORD := 62.0
const TAIL_RADIUS := 125.0
const TAIL_CHORD := 28.0
## How far out to the left of the boom the tail rotor turns.
const TAIL_SIDE := 58.0
## The frame: the side plates' inner faces and their thickness.
const PLATE_X := 52.5
const PLATE := 2.5
## Where the swashplate's middle is at zero collective, and the pitch arms'
## lever (the swashplate rises this much per radian of pitch).
const SWASH_Y := 185.0
const ARM := 24.0
const INNER_BALL := 28.0
const OUTER_BALL := 46.0
## The cyclic servos' arm balls: where the links from the swash end.
const SERVO_BALL_Y := 98.0
## The tail grips' pitch arm lever and where the pitch slider sits on the
## tail shaft (towards the case from the hub).
const TAIL_ARM := 11.0
const SLIDER_AT := -22.0
## The motor's axis (the pinion's 12 teeth on the gear's 126).
const MOTOR_Z := -55.2
const GEAR_Y := 59.0
## The boom's axis from the boom block to the tail case.
const BOOM_FROM := Vector3(0.0, 42.0, 135.0)
const BOOM_RADIUS := 14.0
## The canopy: its nose cap's front and the rim at the top (lower down it
## reaches further back).
const NOSE_Z := -462.0
const CANOPY_BACK := -60.0
## The FPV camera's lens, in the nose, and how far it looks up (degrees).
const LENS := Vector3(0.0, 6.0, -471.0)
const LENS_TILT := 0.0

## The side plates' own frame: outline (z, y), thickness along +X.
const SIDE := Basis(Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0))


## The meshes of it: `layout` is `Drone.get_rotor_layout()` (the main hub,
## then the tail hub), `prop_radius` and `stance` in metres as the sim gives
## them.
static func build(layout: PackedVector4Array, prop_radius: float, stance := 0.24) -> Dictionary:
	var hub := Vector3(layout[0].x, layout[0].y, layout[0].z) * 1000.0
	var tail := Vector3(layout[1].x, layout[1].y, layout[1].z) * 1000.0
	var radius := prop_radius * 1000.0
	var ground := -stance * 1000.0
	var k := Kit.new()
	_canopy(k)
	_frame(k)
	_drive(k)
	_power(k)
	var servo_balls := _servos(k)
	_electronics(k)
	_gear(k, ground)
	_boom(k, tail)
	# The main shaft from the lower bearing up into the head.
	k.place(Vector3(hub.x, 0.0, hub.z))
	k.paint(STEEL, 0.25, 0.9)
	k.lathe(PackedVector2Array([Vector2(0.0, -8.0), Vector2(6.0, -8.0), Vector2(6.0, hub.y + 20.0), Vector2(0.0, hub.y + 20.0)]), 16)
	# The anti-rotation guide on the right frame's top.
	k.paint(ALU_DARK, 0.4, 0.8)
	for z: float in [-5.0, 5.0]:
		k.place(Vector3(49.0, 176.0, z))
		k.box(Vector3(7.0, 68.0, 2.6), 0.6, 0.3)
	k.place(Vector3(49.0, 143.5, 0.0))
	k.box(Vector3(9.0, 4.0, 14.0), 1.0, 0.4)

	# What moves: the swashplate; the head; a main blade with its grip; the
	# tail hub, a tail blade, the pitch slider; the two discs.
	var swash := _swashplate(servo_balls)
	var head := _head()
	var blade := Kit.new()
	_main_blade(blade, radius, hub)
	var tail_hub := _tail_hub()
	var tail_blade := Kit.new()
	_tail_blade(tail_blade)
	var slider := _slider()
	var main_disc := _disc(radius, 30.0, [[0.0, BLADE], [610.0 / 750.0 * radius, BLADE_BAND], [622.0 / 750.0 * radius, BLADE_TIP], [688.0 / 750.0 * radius, BLADE_BAND], [696.0 / 750.0 * radius, BLADE_TIP]])
	var tail_disc := _disc(TAIL_RADIUS, 12.0, [[0.0, BLADE], [100.0, BLADE_BAND], [112.0, BLADE_TIP]])

	var counts := {
		"body": k.triangles(), "head": head.triangles(), "blade": blade.triangles(), "swash": swash.triangles(),
		"tail_hub": tail_hub.triangles(), "tail_blade": tail_blade.triangles(), "slider": slider.triangles(),
	}
	return {
		"body": k.mesh(true),
		"head": head.mesh(),
		"blade": blade.mesh(),
		"swash": swash.mesh(),
		"tail_hub": tail_hub.mesh(),
		"tail_blade": tail_blade.mesh(),
		"slider": slider.mesh(),
		"main_disc": main_disc.mesh(),
		"tail_disc": tail_disc.mesh(),
		"hub": hub * 0.001,
		"tail": tail * 0.001,
		"tail_at": (tail + Vector3(-TAIL_SIDE, 0.0, 0.0)) * 0.001,
		"swash_at": Vector3(hub.x, SWASH_Y, hub.z) * 0.001,
		"camera_at": (LENS + Vector3(0.0, 0.0, -2.0)) * 0.001,
		"camera_tilt": LENS_TILT,
		"triangles": counts,
	}


## Put the made helicopter together in `model` (a drone_model.gd node), as
## its `_assemble` does for the multirotors: the body in one piece, each
## rotor turning in `update` and blurring, the head a `Rig` that takes the
## servos in `steer`.
static func attach(model, made: Dictionary, layout: PackedVector4Array, prop_radius: float) -> void:
	# (drone_model.gd's RACER_REACH, RACER_PROP and BLUR_SPEED.)
	model.size = prop_radius / 0.1103
	model._blur_speed = 500.0 / sqrt(prop_radius / 0.0635)
	model._blade_alpha = 1.0
	model.camera_at = made["camera_at"]
	model.camera_tilt = made["camera_tilt"]
	var paint := Kit.paint_material()
	_mesh(model, model, made["body"], paint)
	var swash := _mesh(model, model, made["swash"], paint)
	swash.position = made["swash_at"]

	var rig := Rig.new()
	rig.name = "MainRotor"
	rig.position = made["hub"]
	model.add_child(rig)
	model._heli_head = rig
	rig.swash = swash
	rig.swash_y = swash.position.y
	var rotor := Node3D.new()
	rig.add_child(rotor)
	rig.rotor = rotor
	_mesh(model, rotor, made["head"], paint)
	var main_mat := _blade_material()
	rig.blade_material = main_mat
	for b in 2:
		var blade := _mesh(model, rotor, made["blade"], main_mat)
		blade.basis = Basis(Vector3.UP, PI * b)
		rig.blades.append(blade)
	var disc := _disc_node(model, rig, made["main_disc"])
	rig.disc = disc

	# The tail rotor: its axis out to the left, the first blade up at rest.
	var tail_mount := Node3D.new()
	tail_mount.name = "TailRotor"
	tail_mount.position = made["tail_at"]
	tail_mount.basis = Basis(Vector3(0, 1, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1))
	model.add_child(tail_mount)
	var tail_rotor := Node3D.new()
	tail_mount.add_child(tail_rotor)
	_mesh(model, tail_rotor, made["tail_hub"], paint)
	var tail_mat := _blade_material()
	for b in 2:
		var blade := _mesh(model, tail_rotor, made["tail_blade"], tail_mat)
		blade.basis = Basis(Vector3.UP, PI * b)
		rig.tail_blades.append(blade)
	rig.slider = _mesh(model, tail_rotor, made["slider"], paint)
	_disc_node(model, tail_mount, made["tail_disc"])

	model._props.append(rotor)
	model._props.append(tail_rotor)
	model._blades.append(main_mat)
	model._blades.append(tail_mat)
	var hub: Vector3 = made["hub"]
	var tail: Vector3 = made["tail"]
	model._layout = PackedVector4Array([Vector4(hub.x, hub.y, hub.z, layout[0].w if layout[0].w != 0.0 else 1.0), Vector4(tail.x, tail.y, tail.z, 1.0)])
	model._turns.resize(2)
	model._turns.fill(0.0)
	rig.steer(PackedFloat32Array([0.0, 0.0, 0.0, 0.0]))


static func _mesh(model, parent: Node3D, mesh: Mesh, material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	parent.add_child(node)
	model._meshes.append(node)
	return node


static func _disc_node(model, parent: Node3D, mesh: Mesh) -> MeshInstance3D:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.albedo_color = Color(1.0, 1.0, 1.0, 0.0)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 0.6
	var disc := MeshInstance3D.new()
	disc.mesh = mesh
	disc.material_override = mat
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(disc)
	model._discs.append(mat)
	model._disc_nodes.append(disc)
	return disc


## What the blades and their grips are drawn with: their paint from the
## vertices, see-through as `update` fades them.
static func _blade_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	# (Its own depth written: grip and blade are one mesh, drawn in one go.)
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_ALWAYS
	mat.roughness = 0.35
	mat.metallic = 0.2
	return mat


## The head: turns with the main rotor, takes the swashplate's servos.
class Rig extends Node3D:
	# As `heli()` in crates/core/src/airframe.rs and heli.rs.
	const SERVO_AZIMUTH := [-60.0, 60.0, 180.0]
	const SERVO_PITCH := 24.0
	const MAX_CYCLIC := 10.0
	const TAIL_OFFSET := 7.0
	const TAIL_PITCH := 25.0
	## Clockwise from above (+1).
	const ROTATION := 1.0
	## How much of the disc's tilt the head's dampers take; the blades'
	## flapping the rest.
	const HUB_SHARE := 0.25
	## mm per radian, and where things sit at rest, m.
	const ARM := 0.024
	const INNER_BALL := 0.028
	const TAIL_ARM := 0.011
	const SLIDER_AT := -0.022

	var rotor: Node3D
	var disc: Node3D
	var swash: Node3D
	var slider: Node3D
	var blades: Array[Node3D] = []
	var tail_blades: Array[Node3D] = []
	var blade_material: StandardMaterial3D
	var swash_y := 0.0
	## Blade pitch (rad): collective, cyclic forward and right; tail pitch.
	var collective := 0.0
	var forward := 0.0
	var right := 0.0
	var tail_pitch := 0.0

	## `surfaces` is `Drone.get_surfaces()`: the three swashplate servos
	## and the tail servo, each -1..1.
	func steer(surfaces: PackedFloat32Array) -> void:
		if surfaces.size() < 4:
			return
		collective = 0.0
		forward = 0.0
		right = 0.0
		for i in 3:
			var s := clampf(surfaces[i], -1.0, 1.0)
			var at := deg_to_rad(SERVO_AZIMUTH[i])
			collective += s / 3.0
			forward -= 2.0 / 3.0 * s * cos(at)
			right -= 2.0 / 3.0 * s * sin(at)
		var full := deg_to_rad(SERVO_PITCH)
		collective *= full
		forward *= full
		right *= full
		var cyclic := Vector2(forward, right)
		if cyclic.length() > deg_to_rad(MAX_CYCLIC):
			cyclic *= deg_to_rad(MAX_CYCLIC) / cyclic.length()
			forward = cyclic.x
			right = cyclic.y
		tail_pitch = deg_to_rad(TAIL_OFFSET + clampf(surfaces[3], -1.0, 1.0) * TAIL_PITCH)
		# The swashplate rises with the collective and leans with the
		# cyclic: the disc goes down where it does.
		var lean := ARM / INNER_BALL
		swash.position.y = swash_y + ARM * collective
		swash.rotation = Vector3(-forward * lean, 0.0, -right * lean)
		for b in tail_blades.size():
			tail_blades[b].basis = Basis(Vector3.UP, PI * b) * Basis(Vector3.RIGHT, -tail_pitch)
		slider.position.y = SLIDER_AT + TAIL_ARM * tail_pitch
		_pose()

	func _process(_delta: float) -> void:
		_pose()

	## The blades where the rotor has turned them: the collective, the
	## cyclic by where each one is, and turning, the disc tilted.
	func _pose() -> void:
		if rotor == null:
			return
		# How far the blades have blurred is how fast they turn.
		var turning := clampf((1.0 - blade_material.albedo_color.a) / 0.85, 0.0, 1.0)
		rotation = Vector3(-forward, 0.0, -right) * HUB_SHARE * turning
		disc.rotation = Vector3(-forward, 0.0, -right) * (1.0 - HUB_SHARE) * turning
		for b in blades.size():
			var a := rotor.rotation.y + PI * b
			var u := Vector3(cos(a), 0.0, -sin(a))
			var pitch := collective + ROTATION * (forward * u.x + right * u.z)
			var flap := -(u.x * right - u.z * forward) * (1.0 - HUB_SHARE) * turning
			blades[b].basis = Basis(Vector3.UP, PI * b) * Basis(Vector3.BACK, flap) * Basis(Vector3.RIGHT, -pitch)


# --- The canopy.

## Half its width, its lower edge and its top at `z` (mm).
static func _canopy_shape(z: float) -> Vector3:
	var s := clampf((z - NOSE_Z) / (CANOPY_BACK - NOSE_Z), 0.0, 1.0)
	var w := 14.0 + 56.0 * sqrt(maxf(0.0, 1.0 - pow(1.0 - s, 2.2)))
	var t := 128.0 - 108.0 * pow(1.0 - s, 2.5)
	var b := -72.0 + 66.0 * pow(1.0 - s, 4.0)
	return Vector3(w, b, t)


## A point of the canopy's section at `z`, `phi` round from the right lip
## (0) over the top to the left lip (PI), `inset` in from its outside.
static func _canopy_point(z: float, phi: float, inset: float) -> Vector3:
	var shape := _canopy_shape(z)
	var c := cos(phi)
	var s := sin(phi)
	var e := 2.0 / 2.6
	var x := (shape.x - inset) * signf(c) * pow(absf(c), e)
	var y := shape.y + (shape.z - shape.y - inset) * pow(absf(s), e)
	return Vector3(x, y, z)


## Its paint at `t` (0 at the nose, 1 at the rim) and `phi` (radians),
## along the shell's own lines so that the edges are clean: 0 red, 1 white,
## 2 black, 3 windscreen.
static func _canopy_paint(t: float, phi: float) -> int:
	var d := rad_to_deg(phi)
	var side := minf(d, 180.0 - d)
	if t > 0.07 and t < 0.47 and side > 43.0:
		return 3
	if t > 0.47 and t < 0.5 and side > 43.0:
		return 2
	if t > 0.2 and side < 27.0:
		return 1
	if t > 0.2 and side < 31.0:
		return 2
	return 0


static func _canopy(k: Kit) -> void:
	var m := 72
	var stations := 64
	var phis := PackedFloat32Array()
	for j in m + 1:
		phis.append(PI * j / m)
	# The section: the outside from lip to lip, the lip, the inside back.
	var cols := 2 * (m + 1) + 2
	var rows: Array[PackedVector3Array] = []
	var mid := 0.5 * (_canopy_shape(NOSE_Z).y + _canopy_shape(NOSE_Z).z)
	# The nose cap, domed.
	for cap: Vector2 in [Vector2(0.0, 7.0), Vector2(0.45, 5.6), Vector2(0.78, 3.2), Vector2(0.95, 1.2)]:
		var ring := PackedVector3Array()
		for half in 2:
			for jj in m + 2:
				var j := mini(jj, m) if half == 0 else m - mini(jj, m)
				var p := _canopy_point(NOSE_Z, phis[j], 0.0 if half == 0 else 1.6)
				ring.append(Vector3(p.x * cap.x, mid + (p.y - mid) * cap.x, NOSE_Z - cap.y))
		rows.append(ring)
	for i in stations + 1:
		var t := pow(float(i) / stations, 1.5)
		var ring := PackedVector3Array()
		for half in 2:
			for jj in m + 2:
				var j := mini(jj, m) if half == 0 else m - mini(jj, m)
				var back := CANOPY_BACK + 45.0 * (1.0 - sin(phis[j]))
				ring.append(_canopy_point(lerpf(NOSE_Z, back, t), phis[j], 0.0 if half == 0 else 1.6))
		rows.append(ring)
	# The rim at the back: the outside and the inside met.
	var last := rows[-1]
	rows.append(last)
	var rim := PackedVector3Array()
	rim.resize(cols)
	for c in cols:
		# The same point of the section on the other side of the shell.
		var partner := 2 * m + 2 - c
		if c == m + 1:
			partner = m + 2
		elif c == 2 * m + 3:
			partner = 0
		rim[c] = 0.5 * (last[c] + last[partner])
	rows.append(rim)
	var points := PackedVector3Array()
	for ring in rows:
		points.append_array(ring)
	var paints := [
		[CANOPY_RED, 0.25, 0.1],
		[CANOPY_WHITE, 0.25, 0.1],
		[CANOPY_BLACK, 0.25, 0.1],
		[WINDSCREEN, 0.08, 0.3],
		[CANOPY_INSIDE, 0.7, 0.0],
	]
	var row_count := rows.size()
	var of := func(r: int, c: int) -> int:
		if c > m or r >= row_count - 3:
			return 4
		# (The four rows of the cap come first.)
		var t := pow(maxf(r - 3.5, 0.0) / stations, 1.5)
		return _canopy_paint(t, 0.5 * (phis[c] + phis[mini(c + 1, m)]))
	_painted_sheet(k, points, cols, true, true, of, paints)

	# Grommet knobs where the canopy sits on its posts.
	k.paint(RUBBER, 0.7)
	for at: Vector2 in [Vector2(-250.0, 0.0), Vector2(-90.0, 40.0)]:
		for side: float in [-1.0, 1.0]:
			var on := _canopy_point(at.x, PI * (0.5 - 0.5 * side) + side * deg_to_rad(18.0), 0.0)
			k.place(on, Vector3(side, 0.0, 0.0))
			k.lathe(PackedVector2Array([Vector2(0.0, -2.0), Vector2(5.5, -2.0), Vector2(5.5, 1.0), Vector2(4.0, 2.5), Vector2(0.0, 2.5)]), 12)

	# The FPV camera in the nose: body, barrel through the cap, glass.
	var looks := Vector3(0.0, sin(deg_to_rad(LENS_TILT)), -cos(deg_to_rad(LENS_TILT)))
	k.place(LENS + Vector3(0.0, 0.0, 19.0))
	k.paint(CAMERA, 0.4, 0.3)
	k.box(Vector3(19.0, 19.0, 18.0), 2.0, 0.6)
	k.place(LENS + Vector3(0.0, 0.0, 10.0), looks)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(7.5, 0.0), Vector2(7.5, 6.0), Vector2(6.8, 8.6), Vector2(0.0, 8.6)]), 20)
	k.paint(GLASS, 0.05, 0.7)
	k.lathe(PackedVector2Array([Vector2(0.0, 8.4), Vector2(5.6, 8.4), Vector2(4.6, 9.4), Vector2(2.6, 9.9), Vector2(0.0, 10.0)]), 16, true, false)


## A sheet as Kit.grid takes it, its normals worked out over all of it, and
## painted quad by quad: `of(row, column)` says which of `paints` (colour,
## roughness, metallic) the quad from there is.
static func _painted_sheet(k: Kit, points: PackedVector3Array, cols: int, wrap: bool, flip: bool, of: Callable, paints: Array) -> void:
	@warning_ignore("integer_division")
	var rows := points.size() / cols
	var normals := PackedVector3Array()
	normals.resize(points.size())
	var turn := -1.0 if flip else 1.0
	for r in rows:
		var row := r * cols
		var up := mini(r + 1, rows - 1) * cols
		var down := maxi(r - 1, 0) * cols
		for c in cols:
			var next := (c + 1) % cols if wrap else mini(c + 1, cols - 1)
			var prev := (c + cols - 1) % cols if wrap else maxi(c - 1, 0)
			normals[row + c] = ((points[up + c] - points[down + c]).cross(points[row + next] - points[row + prev]) * turn).normalized()
	var across := cols if wrap else cols - 1
	for r in rows - 1:
		var c := 0
		while c < across:
			var which: int = of.call(r, c)
			var end := c + 1
			while end < across and of.call(r, end) == which:
				end += 1
			var sub := PackedVector3Array()
			var subn := PackedVector3Array()
			for rr in [r, r + 1]:
				for cc in range(c, end + 1):
					sub.append(points[rr * cols + cc % cols])
					subn.append(normals[rr * cols + cc % cols])
			var paint: Array = paints[which]
			k.paint(paint[0], paint[1], paint[2])
			k._faces(sub, end - c + 1, false, flip)
			k._put(sub, subn)
			c = end


# --- The frame.

static func _frame(k: Kit) -> void:
	var outline := PackedVector2Array([
		Vector2(-300, -78), Vector2(165, -78), Vector2(172, -70), Vector2(172, 74), Vector2(150, 86),
		Vector2(66, 100), Vector2(40, 142), Vector2(-40, 142), Vector2(-47, 72), Vector2(-140, 56),
		Vector2(-220, 32), Vector2(-300, 8),
	])
	outline = Kit.grown(Kit.grown(outline, -5.0), 5.0)
	var holes: Array = [
		Kit.rounded_rect(Vector2(-215, -33), Vector2(150, 40), 9.0),
		Kit.rounded_rect(Vector2(-62, 8), Vector2(46, 56), 9.0),
		Kit.rounded_rect(Vector2(6, 60), Vector2(64, 20), 7.0),
		Kit.rounded_rect(Vector2(4, 108), Vector2(58, 24), 8.0),
		Kit.rounded_rect(Vector2(76, -32), Vector2(100, 46), 10.0),
		Kit.rounded_rect(Vector2(98, 46), Vector2(52, 34), 9.0),
	]
	k.paint(CARBON, 0.45, 0.1, Kit.WEAVE)
	for x: float in [PLATE_X, -PLATE_X - PLATE]:
		k.at = Transform3D(SIDE, Vector3(x, 0.0, 0.0))
		k.extrude(outline, 0.0, PLATE, 0.45, holes)
	# Bearing blocks, boom block, motor mount, tray, bottom plate.
	k.paint(ALU_DARK, 0.4, 0.8)
	k.place(Vector3(0.0, 135.0, 0.0))
	k.box(Vector3(2.0 * PLATE_X, 14.0, 36.0), 5.0, 0.6)
	k.place(Vector3(0.0, 0.0, 0.0))
	k.box(Vector3(2.0 * PLATE_X, 10.0, 32.0), 5.0, 0.6)
	k.place(Vector3(0.0, 46.0, 152.0))
	k.box(Vector3(2.0 * PLATE_X, 46.0, 36.0), 5.0, 0.8)
	k.place(Vector3(0.0, -10.0, MOTOR_Z))
	k.box(Vector3(2.0 * PLATE_X, 4.0, 62.0), 6.0, 0.6)
	k.paint(ALU, 0.3, 0.9)
	for y: float in [0.0, 135.0]:
		k.place(Vector3(0.0, y, 0.0))
		k.lathe(PackedVector2Array([Vector2(6.5, -9.0), Vector2(15.0, -9.0), Vector2(15.0, 9.0), Vector2(6.5, 9.0)]), 24)
	k.paint(CARBON, 0.45, 0.1, Kit.WEAVE)
	k.place(Vector3(0.0, -53.5, -212.5))
	k.box(Vector3(2.0 * PLATE_X, 3.0, 175.0), 6.0, 0.4)
	k.place(Vector3(0.0, -79.5, -10.0))
	k.box(Vector3(2.0 * PLATE_X + 8.0, 3.0, 330.0), 10.0, 0.5)
	# Socket screws on the outside of the plates.
	var screws := [
		Vector2(-12, 135), Vector2(12, 135), Vector2(-12, 0), Vector2(12, 0), Vector2(140, 32), Vector2(164, 32),
		Vector2(140, 62), Vector2(164, 62), Vector2(-280, -53), Vector2(-140, -53), Vector2(-75, -10), Vector2(-35, -10),
		Vector2(-150, -74), Vector2(-40, -74), Vector2(60, -74), Vector2(140, -74), Vector2(-210, -53),
	]
	k.paint(STEEL, 0.3, 0.9)
	for side: float in [-1.0, 1.0]:
		for at: Vector2 in screws:
			k.place(Vector3(side * (PLATE_X + PLATE), at.y, at.x), Vector3(side, 0.0, 0.0))
			k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(2.9, 0.0), Vector2(2.9, 2.2), Vector2(1.6, 2.2), Vector2(1.6, 1.4), Vector2(0.0, 1.4)]), 10)


# --- Motor, gears and the tail drive's front.

static func _drive(k: Kit) -> void:
	# The main gear: 126 teeth, six openings, its hub; the tail drive gear
	# under it.
	var teeth := PackedVector2Array()
	var count := 126
	for t in count:
		var a := TAU * t / count
		var step := TAU / count
		teeth.append(Vector2.from_angle(a) * 49.4)
		teeth.append(Vector2.from_angle(a + 0.18 * step) * 51.2)
		teeth.append(Vector2.from_angle(a + 0.45 * step) * 51.2)
		teeth.append(Vector2.from_angle(a + 0.63 * step) * 49.4)
	var openings: Array = []
	for o in 6:
		openings.append(_sector(22.0, 42.0, TAU * o / 6.0 + 0.2, TAU * (o + 1) / 6.0 - 0.2, 3.5))
	k.place(Vector3(0.0, 0.0, 0.0))
	k.paint(GEAR, 0.55)
	k.extrude(teeth, GEAR_Y - 4.0, GEAR_Y + 4.0, 0.3, openings)
	k.paint(ANODISED, 0.4, 0.7)
	k.lathe(PackedVector2Array([Vector2(6.5, GEAR_Y - 9.0), Vector2(18.0, GEAR_Y - 9.0), Vector2(18.0, GEAR_Y + 6.0), Vector2(15.0, GEAR_Y + 9.0), Vector2(6.5, GEAR_Y + 9.0)]), 24)
	k.paint(PLASTIC, 0.5)
	k.lathe(PackedVector2Array([Vector2(14.0, 45.0), Vector2(26.0, 45.0), Vector2(28.0, 48.5), Vector2(25.0, 51.0), Vector2(14.0, 51.0)]), 40)
	# The torque tube's pinion under the tail gear's back, its shaft back to
	# the boom.
	var axis := Vector3(0.0, 40.0, 21.0)
	k.place(axis, Vector3.BACK)
	k.paint(STEEL, 0.3, 0.9)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(5.0, 0.0), Vector2(8.0, 6.0), Vector2(8.0, 10.0), Vector2(4.0, 10.0), Vector2(4.0, BOOM_FROM.z - axis.z + 10.0), Vector2(0.0, BOOM_FROM.z - axis.z + 10.0)]), 14)

	# The motor, hanging upright under the gear from its mount: the flange,
	# the can with its grooves, the top with openings over the windings,
	# the shaft and the pinion.
	k.place(Vector3(0.0, 0.0, MOTOR_Z))
	k.paint(ALU_DARK, 0.4, 0.8)
	k.lathe(PackedVector2Array([Vector2(5.0, -8.0), Vector2(24.0, -8.0), Vector2(24.0, -4.0), Vector2(5.0, -4.0)]), 32)
	var can := PackedVector2Array([Vector2(0.0, -4.0), Vector2(25.0, -4.0)])
	for g in 7:
		var y := 4.0 + 5.0 * g
		can.append(Vector2(25.0, y))
		can.append(Vector2(23.6, y + 0.6))
		can.append(Vector2(23.6, y + 2.0))
		can.append(Vector2(25.0, y + 2.6))
	can.append(Vector2(25.0, 44.0))
	can.append(Vector2(24.0, 46.0))
	can.append(Vector2(0.0, 46.0))
	k.paint(MOTOR_CAN, 0.35, 0.8)
	k.lathe(can, 40)
	k.paint(WINDING, 0.45, 0.7)
	k.lathe(PackedVector2Array([Vector2(0.0, 46.0), Vector2(21.0, 46.0), Vector2(21.0, 46.6), Vector2(0.0, 46.6)]), 24)
	var holes: Array = [Kit.circle(Vector2.ZERO, 4.5, 12)]
	for o in 6:
		holes.append(_sector(9.0, 20.0, TAU * o / 6.0 + 0.16, TAU * (o + 1) / 6.0 - 0.16, 2.0))
	k.paint(MOTOR_TOP, 0.4, 0.8)
	k.extrude(Kit.circle(Vector2.ZERO, 24.0, 40), 46.0, 49.0, 0.6, holes)
	k.paint(STEEL, 0.25, 0.9)
	k.lathe(PackedVector2Array([Vector2(0.0, 44.0), Vector2(4.0, 44.0), Vector2(4.0, 53.0), Vector2(0.0, 53.0)]), 12)
	var pinion := PackedVector2Array()
	for t in 12:
		var a := TAU * t / 12.0
		var step := TAU / 12.0
		pinion.append(Vector2.from_angle(a) * 3.9)
		pinion.append(Vector2.from_angle(a + 0.2 * step) * 5.6)
		pinion.append(Vector2.from_angle(a + 0.45 * step) * 5.6)
		pinion.append(Vector2.from_angle(a + 0.65 * step) * 3.9)
	k.extrude(pinion, 53.0, GEAR_Y + 6.0, 0.2)


## A ring sector from `inner` to `outer`, between the angles, its corners
## rounded by `round`.
static func _sector(inner: float, outer: float, from: float, to: float, round: float) -> PackedVector2Array:
	var loop := PackedVector2Array()
	for s in 9:
		loop.append(Vector2.from_angle(lerpf(from, to, s / 8.0)) * outer)
	for s in 9:
		loop.append(Vector2.from_angle(lerpf(to, from, s / 8.0)) * inner)
	return Kit.grown(Kit.grown(loop, -round), round)


# --- Packs, ESC and leads.

static func _power(k: Kit) -> void:
	for side: float in [-1.0, 1.0]:
		k.place(Vector3(side * 26.0, -28.5, -210.0))
		k.paint(BATTERY, 0.45, 0.1)
		k.box(Vector3(49.0, 47.0, 160.0), 3.0, 1.2)
		k.paint(BATTERY_LABEL, 0.4)
		k.box(Vector3(49.3, 47.3, 96.0), 3.1, 1.2)
		# Its balance lead and plug on top at the back.
		k.paint(BALANCE, 0.5)
		k.place(Vector3(side * 34.0, -3.0, -146.0))
		k.box(Vector3(14.0, 5.0, 7.0), 1.0)
	# Two straps round packs and tray, their buckles on top.
	for z: float in [-262.0, -158.0]:
		var path := PackedVector3Array()
		for p in Kit.rounded_rect(Vector2(0.0, -30.0), Vector2(2.0 * PLATE_X - 1.0, 55.5), 3.0):
			path.append(Vector3(p.x, p.y, z))
		k.paint(STRAP, 0.85)
		k.place()
		k.sweep(path, Kit.strip(1.2, 22.0), Vector3.BACK, true)
		k.paint(BUCKLE, 0.5)
		k.place(Vector3(14.0, -1.4, z))
		k.box(Vector3(18.0, 2.4, 25.0), 1.5)
	# The series jumper at the back of the packs, the main pair out through
	# the frame to the connectors and the ESC.
	k.paint(WIRE_RED, 0.5)
	k.place()
	k.wire(Kit.smooth(PackedVector3Array([Vector3(-12.0, -14.0, -130.0), Vector3(-8.0, -12.0, -118.0), Vector3(8.0, -12.0, -118.0), Vector3(12.0, -18.0, -130.0)]), 4), 2.6, 8)
	for w in 2:
		var dy := -10.0 - 9.0 * w
		k.paint(WIRE_RED if w == 0 else WIRE_BLACK, 0.5)
		k.place()
		k.wire(Kit.smooth(PackedVector3Array([
			Vector3(36.0, dy, -130.0), Vector3(40.0, dy, -116.0), Vector3(44.0, dy + 3.0, -82.0), Vector3(50.0, dy + 6.0, -62.0),
			Vector3(62.0, dy + 2.0, -50.0), Vector3(68.0, dy - 4.0, -32.0), Vector3(66.0, dy - 10.0, -6.0),
		]), 4), 2.6, 8)
		k.paint(CONNECTOR, 0.5)
		k.at = Transform3D(Basis(Vector3.UP, 0.35), Vector3(63.0, dy + 3.0, -46.0))
		k.box(Vector3(10.0, 8.0, 20.0), 1.5, 0.4)
	# The ESC on the right frame, heatsink out.
	k.place(Vector3(68.0, -28.0, 50.0))
	k.paint(ESC, 0.5, 0.2)
	k.box(Vector3(24.0, 40.0, 80.0), 3.0, 1.0)
	k.paint(ESC_LABEL, 0.4)
	k.place(Vector3(68.0, -8.0, 50.0))
	k.box(Vector3(20.0, 0.6, 50.0), 1.0)
	k.paint(HEATSINK, 0.35, 0.85)
	for f in 7:
		k.place(Vector3(82.5, -28.0, 22.0 + 9.4 * f))
		k.box(Vector3(5.0, 36.0, 2.2), 0.0, 0.3)
	k.place(Vector3(76.0, -16.0, 9.6))
	k.paint(LED_GREEN, 0.4, 0.0, Kit.GLOW)
	k.box(Vector3(3.0, 3.0, 1.2), 0.4)
	# The motor's three wires from its foot out through the frame to the ESC.
	for w in 3:
		var dy := 6.0 * w
		k.paint(WIRE_BLACK, 0.5)
		k.place()
		k.wire(Kit.smooth(PackedVector3Array([
			Vector3(17.0, -2.0 + dy, MOTOR_Z + 18.0), Vector3(34.0, 0.0 + dy, -36.0), Vector3(56.0, 2.0 + dy, -38.0),
			Vector3(64.0, -2.0 + dy, -22.0), Vector3(64.0, -14.0 + 0.5 * dy, 6.0), Vector3(64.0, -16.0 + 0.5 * dy, 11.0),
		]), 4), 2.2, 8)


# --- Servos.

## A standard servo: its output on top (+X of `at`), its body down along
## -Y from there, its arm along `arm` (in the servo's YZ) with the ball on
## the arm's outside. Returns where the ball is.
static func _servo(k: Kit, at: Transform3D, arm: Vector3) -> Vector3:
	k.at = at * Transform3D(Basis.IDENTITY, Vector3(-18.5, -10.0, 0.0))
	k.paint(SERVO, 0.5, 0.1)
	k.box(Vector3(37.0, 40.0, 20.0), 2.0, 0.6)
	k.at = at * Transform3D(Basis.IDENTITY, Vector3(-9.5, -10.0, 0.0))
	k.box(Vector3(2.5, 54.0, 20.0), 0.8, 0.3)
	k.paint(SERVO_LABEL, 0.4)
	k.at = at * Transform3D(Basis.IDENTITY, Vector3(-24.0, -10.0, 10.1))
	k.box(Vector3(18.0, 28.0, 0.4))
	k.at = at * Transform3D(Basis.IDENTITY, Vector3(-24.0, -10.0, -10.1))
	k.box(Vector3(18.0, 28.0, 0.4))
	k.paint(SERVO, 0.5, 0.1)
	k.at = at * Transform3D(Basis(Quaternion(Vector3.UP, Vector3.RIGHT)), Vector3.ZERO)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(7.0, 0.0), Vector2(7.0, 1.5), Vector2(3.2, 1.5), Vector2(3.2, 3.0), Vector2(0.0, 3.0)]), 16)
	# The arm, aluminium, from the spline out to the ball.
	k.paint(ALU, 0.3, 0.9)
	var ball := arm.normalized() * 14.0 + Vector3(5.0, 0.0, 0.0)
	var path := PackedVector3Array([Vector3(3.5, 0.0, 0.0), Vector3(3.5, 0.0, 0.0) + arm.normalized() * 14.0])
	k.at = at
	k.sweep(path, Kit.rounded_rect(Vector2.ZERO, Vector2(8.0, 3.0), 1.2), Vector3.RIGHT)
	k.at = at * Transform3D(Basis.IDENTITY, Vector3(5.0, 0.0, 0.0))
	k.lathe(PackedVector2Array([Vector2(0.0, -1.5), Vector2(4.5, -1.5), Vector2(4.5, 0.5), Vector2(0.0, 0.5)]), 14)
	k.paint(STEEL, 0.25, 0.9)
	k.at = at
	_ball(k, ball + Vector3(2.5, 0.0, 0.0), 3.2)
	return at * (ball + Vector3(2.5, 0.0, 0.0))


## The three cyclic servos and the tail servo; returns where the cyclic
## servos' balls are (left front, right front, behind), as the swashplate's.
static func _servos(k: Kit) -> Array[Vector3]:
	var balls: Array[Vector3] = []
	# Left front: output out to the left, the arm forward... back to its ball.
	var left := Transform3D(Basis(Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, -1)), Vector3(-38.0, SERVO_BALL_Y, -37.0))
	balls.append(_servo(k, left, Vector3(0.0, 0.0, -1.0)))
	var right := Transform3D(Basis(Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1)), Vector3(38.0, SERVO_BALL_Y, -37.0))
	balls.append(_servo(k, right, Vector3(0.0, 0.0, 1.0)))
	var behind := Transform3D(Basis(Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, -1)), Vector3(2.0, SERVO_BALL_Y, 60.0))
	balls.append(_servo(k, behind, Vector3(0.0, 0.0, 1.0)))
	# Their leads down to the flybarless unit.
	for ball in balls:
		var from := Vector3(clampf(ball.x, -24.0, 24.0), 70.0, ball.z + (14.0 if ball.z < 0.0 else -4.0))
		for w in 3:
			k.paint(WIRE_SERVO[w], 0.5)
			var dx := 1.4 * (w - 1)
			k.place()
			k.wire(Kit.smooth(PackedVector3Array([from + Vector3(dx, 0.0, 0.0), from + Vector3(dx, -30.0, 6.0), Vector3(dx + from.x * 0.3, -40.0, 60.0), Vector3(dx, -62.0, 92.0)]), 4), 0.7, 5)
	return balls


# --- Electronics.

static func _electronics(k: Kit) -> void:
	# The flybarless unit on the bottom plate, its LED and plugs.
	k.place(Vector3(0.0, -71.0, 110.0))
	k.paint(BOARD, 0.45, 0.2)
	k.box(Vector3(27.0, 14.0, 36.0), 3.0, 1.0)
	k.paint(FBL_LABEL, 0.4)
	k.place(Vector3(0.0, -63.9, 112.0))
	k.box(Vector3(20.0, 0.3, 24.0), 2.0)
	k.paint(LED_BLUE, 0.4, 0.0, Kit.GLOW)
	k.place(Vector3(8.0, -63.6, 99.0))
	k.box(Vector3(3.0, 1.2, 3.0), 0.5)
	k.paint(PLASTIC, 0.5)
	k.place(Vector3(0.0, -68.0, 91.0))
	k.box(Vector3(20.0, 7.0, 3.0), 0.5)
	# The receiver on the left frame and its two antennae at right angles.
	k.place(Vector3(-61.0, -28.0, 40.0))
	k.paint(RECEIVER, 0.5, 0.1)
	k.box(Vector3(12.0, 24.0, 40.0), 2.0, 0.6)
	k.paint(LED_GREEN, 0.4, 0.0, Kit.GLOW)
	k.place(Vector3(-67.2, -20.0, 54.0))
	k.box(Vector3(0.8, 2.0, 2.0), 0.3)
	for aim: Vector3 in [Vector3(-0.7, -0.15, 0.7), Vector3(-0.35, 0.85, 0.4)]:
		var from := Vector3(-63.0, -18.0, 60.0)
		var to := from + aim.normalized() * 60.0
		k.paint(ANTENNA, 0.6)
		k.place()
		k.wire(Kit.smooth(PackedVector3Array([from, from + Vector3(0.0, 0.0, 8.0), from + Vector3(0.0, 0.0, 8.0) + aim.normalized() * 30.0, to]), 3), 0.8, 6)
		k.paint(ANTENNA_TIP, 0.5)
		k.place()
		k.wire(PackedVector3Array([to, to + aim.normalized() * 28.0]), 0.6, 6)
	# The video antenna, out under the left frame behind the receiver.
	k.paint(ANTENNA, 0.6)
	k.place()
	k.wire(PackedVector3Array([Vector3(-57.0, -60.0, 72.0), Vector3(-64.0, -86.0, 82.0)]), 1.6, 8)
	k.place(Vector3(-64.0, -86.0, 82.0), Vector3(-7.0, -26.0, 10.0))
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(5.0, 1.5), Vector2(5.5, 7.0), Vector2(3.0, 11.0), Vector2(0.0, 11.5)]), 12, true, false)


# --- Landing gear.

static func _gear(k: Kit, ground: float) -> void:
	var tube := 6.0
	var y := ground + tube
	var strut := Kit.rounded_rect(Vector2.ZERO, Vector2(7.0, 18.0), 3.0)
	for side: float in [-1.0, 1.0]:
		# The skid: a tube with its front turned up, end caps.
		k.paint(ANODISED, 0.35, 0.7)
		var skid := Kit.smooth(PackedVector3Array([
			Vector3(130.0 * side, y, 236.0), Vector3(130.0 * side, y, -244.0), Vector3(130.0 * side, y + 3.0, -288.0),
			Vector3(130.0 * side, y + 16.0, -318.0), Vector3(130.0 * side, y + 38.0, -334.0),
		]), 5)
		k.place()
		k.wire(skid, tube, 14)
		k.paint(RUBBER, 0.8)
		k.place(Vector3(130.0 * side, y, 236.0), Vector3.BACK)
		k.lathe(PackedVector2Array([Vector2(0.0, -2.0), Vector2(6.0, -2.0), Vector2(6.0, 4.0), Vector2(4.0, 6.0), Vector2(0.0, 6.0)]), 14)
		for z: float in [-140.0, 110.0]:
			# The strut, arched from the bottom plate out and down to the skid.
			k.paint(ANODISED, 0.4, 0.6)
			var path := Kit.smooth(PackedVector3Array([
				Vector3(36.0 * side, -82.0, z), Vector3(66.0 * side, -86.0, z), Vector3(96.0 * side, -102.0, z),
				Vector3(117.0 * side, -136.0, z), Vector3(127.0 * side, -182.0, z), Vector3(130.0 * side, y + 5.0, z),
			]), 4)
			k.place()
			k.sweep(path, strut, Vector3.BACK)
			k.place(Vector3(44.0 * side, -84.0, z))
			k.box(Vector3(26.0, 6.0, 24.0), 3.0, 0.6)
			# The saddle on the tube.
			k.place(Vector3(130.0 * side, y + 4.0, z))
			k.box(Vector3(2.0 * tube + 4.0, 12.0, 26.0), 3.0, 1.0)
			k.paint(STEEL, 0.3, 0.9)
			k.place(Vector3(130.0 * side, y + 8.5, z + 8.0))
			k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(2.6, 0.0), Vector2(2.6, 2.0), Vector2(0.0, 2.0)]), 8)


# --- Boom, tail and fins.

static func _boom(k: Kit, tail: Vector3) -> void:
	var to := Vector3(0.0, tail.y, tail.z - 26.0)
	var along := (to - BOOM_FROM).normalized()
	var length := BOOM_FROM.distance_to(to)
	var boom_at := func(z: float) -> Vector3:
		return BOOM_FROM + along * ((z - BOOM_FROM.z) / along.z)
	k.place(BOOM_FROM, along)
	k.paint(ALU, 0.3, 0.85)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(BOOM_RADIUS, 0.0), Vector2(BOOM_RADIUS, length), Vector2(0.0, length)]), 32)
	# Its clamp in the boom block, the support rods' clamp, the stabiliser's.
	k.paint(ANODISED, 0.4, 0.7)
	for at: Vector2 in [Vector2(boom_at.call(176.0).z, 14.0), Vector2(boom_at.call(530.0).z, 20.0), Vector2(boom_at.call(598.0).z, 44.0)]:
		k.place(boom_at.call(at.x), along)
		k.lathe(PackedVector2Array([Vector2(BOOM_RADIUS - 0.5, 0.0), Vector2(BOOM_RADIUS + 3.0, 0.0), Vector2(BOOM_RADIUS + 3.5, 1.0), Vector2(BOOM_RADIUS + 3.5, at.y - 1.0), Vector2(BOOM_RADIUS + 3.0, at.y), Vector2(BOOM_RADIUS - 0.5, at.y)]), 28)
	# The two support rods from the frame's bottom corners to the clamp.
	var lug: Vector3 = boom_at.call(540.0)
	for side: float in [-1.0, 1.0]:
		var top := lug + Vector3(side * 19.0, -7.0, 0.0)
		var foot := Vector3(side * 49.0, -73.0, 156.0)
		k.paint(ANODISED, 0.4, 0.7)
		k.place(top)
		k.box(Vector3(12.0, 10.0, 14.0), 2.0, 0.5)
		k.paint(CARBON, 0.4, 0.1)
		k.place()
		k.wire(PackedVector3Array([foot, top]), 4.0, 10)
		k.paint(ALU, 0.3, 0.9)
		for end: Vector3 in [foot, top]:
			var toward := (top - foot).normalized() * (1.0 if end == foot else -1.0)
			k.place(end, toward)
			k.lathe(PackedVector2Array([Vector2(0.0, -4.0), Vector2(5.2, -4.0), Vector2(5.2, 14.0), Vector2(4.4, 16.0), Vector2(0.0, 16.0)]), 12)
	# The horizontal fin under the boom on its bracket.
	var stab_y := 30.0
	k.paint(ANODISED, 0.4, 0.7)
	var under: Vector3 = boom_at.call(620.0)
	k.place(Vector3(0.0, 0.5 * (stab_y + under.y - BOOM_RADIUS), 620.0))
	k.box(Vector3(10.0, under.y - BOOM_RADIUS - stab_y + 4.0, 40.0), 2.0, 0.5)
	k.paint(CARBON, 0.4, 0.1, Kit.WEAVE)
	k.place()
	var stab := PackedVector2Array([
		Vector2(-130, 614), Vector2(-121, 603), Vector2(-40, 581), Vector2(0, 577), Vector2(40, 581), Vector2(121, 603),
		Vector2(130, 614), Vector2(130, 654), Vector2(122, 664), Vector2(0, 668), Vector2(-122, 664), Vector2(-130, 654),
	])
	k.extrude(Kit.grown(Kit.grown(stab, -4.0), 4.0), stab_y - 1.25, stab_y + 1.25, 0.4)
	# The vertical fin under the tail case, and its light.
	var fin := PackedVector2Array([
		Vector2(866, 58), Vector2(962, 50), Vector2(976, 24), Vector2(1003, -80), Vector2(1000, -97), Vector2(986, -104),
		Vector2(956, -104), Vector2(902, -30), Vector2(872, 26),
	])
	k.at = Transform3D(SIDE, Vector3(-1.25, 0.0, 0.0))
	k.extrude(Kit.grown(Kit.grown(fin, -5.0), 5.0), 0.0, 2.5, 0.4)
	k.paint(TAIL_LIGHT, 0.4, 0.0, Kit.GLOW)
	k.at = Transform3D(Basis(Vector3.RIGHT, -0.26), Vector3(0.0, -60.0, 997.0))
	k.box(Vector3(3.6, 10.0, 3.0), 1.0)

	# The tail case: body, the output housing out to the left, the shaft.
	k.place(tail)
	k.paint(ALU_DARK, 0.4, 0.8)
	k.box(Vector3(34.0, 40.0, 58.0), 7.0, 2.0)
	k.paint(ALU, 0.3, 0.9)
	k.place(tail + Vector3(-17.0, 0.0, 0.0), Vector3.LEFT)
	k.lathe(PackedVector2Array([Vector2(0.0, -1.0), Vector2(11.0, -1.0), Vector2(11.0, 6.0), Vector2(9.0, 13.0), Vector2(0.0, 13.0)]), 24)
	k.paint(STEEL, 0.25, 0.9)
	k.lathe(PackedVector2Array([Vector2(0.0, 12.0), Vector2(4.0, 12.0), Vector2(4.0, TAIL_SIDE - 17.0 + 4.0), Vector2(0.0, TAIL_SIDE - 17.0 + 4.0)]), 12)
	k.paint(STEEL, 0.3, 0.9)
	for s: float in [-1.0, 1.0]:
		for z: float in [-18.0, 18.0]:
			k.place(tail + Vector3(-17.0, s * 13.0, z), Vector3.LEFT)
			k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(2.6, 0.0), Vector2(2.6, 1.8), Vector2(0.0, 1.8)]), 8)
	# The bellcrank on top, its link down to the pitch slider, the pushrod
	# along the boom from the tail servo in its guides.
	var pivot := tail + Vector3(-10.0, 22.0, -10.0)
	k.paint(ALU, 0.3, 0.9)
	k.place(pivot)
	k.lathe(PackedVector2Array([Vector2(0.0, -2.0), Vector2(4.0, -2.0), Vector2(4.0, 5.0), Vector2(0.0, 5.0)]), 12)
	var crank_rod := tail + Vector3(-24.0, 24.0, -30.0)
	var crank_slider := tail + Vector3(-36.0, 24.0, 0.0)
	k.place()
	k.sweep(PackedVector3Array([crank_rod, pivot + Vector3(0.0, 2.0, 0.0), crank_slider]), Kit.rounded_rect(Vector2.ZERO, Vector2(6.0, 2.5), 1.0), Vector3.UP)
	_link(k, crank_slider + Vector3(0.0, -1.0, 0.0), tail + Vector3(-TAIL_SIDE - SLIDER_AT, 10.0, 0.0))
	var servo_at := Transform3D(Basis(Vector3(0, 1, 0), Vector3(0, 0, 1), Vector3(1, 0, 0)), Vector3(-40.0, (boom_at.call(260.0) as Vector3).y + 12.0, 260.0))
	var rod_from := _servo(k, servo_at, Vector3(0.0, 0.0, 1.0))
	k.paint(ANODISED, 0.4, 0.7)
	var boom_at_servo: Vector3 = boom_at.call(252.0)
	k.place(boom_at_servo + Vector3(-22.0, -4.0, 0.0))
	k.box(Vector3(22.0, 6.0, 22.0), 2.0, 0.5)
	k.place(boom_at_servo, along)
	k.lathe(PackedVector2Array([Vector2(BOOM_RADIUS - 0.5, -11.0), Vector2(BOOM_RADIUS + 3.0, -11.0), Vector2(BOOM_RADIUS + 3.0, 11.0), Vector2(BOOM_RADIUS - 0.5, 11.0)]), 28)
	var rod_to := crank_rod + Vector3(0.0, 0.0, -2.0)
	_link(k, rod_from, rod_to)
	for z: float in [430.0, 620.0, 800.0]:
		var on: Vector3 = boom_at.call(z)
		var rod := rod_from.lerp(rod_to, (z - rod_from.z) / (rod_to.z - rod_from.z))
		k.paint(PLASTIC, 0.5)
		k.place(on, along)
		k.lathe(PackedVector2Array([Vector2(BOOM_RADIUS - 0.5, -4.0), Vector2(BOOM_RADIUS + 2.0, -4.0), Vector2(BOOM_RADIUS + 2.0, 4.0), Vector2(BOOM_RADIUS - 0.5, 4.0)]), 24)
		k.place()
		k.sweep(PackedVector3Array([on + (rod - on).normalized() * BOOM_RADIUS, rod]), Kit.rounded_rect(Vector2.ZERO, Vector2(5.0, 8.0), 1.5), (rod - on).cross(along).normalized())
		k.place(rod, along)
		k.lathe(PackedVector2Array([Vector2(1.8, -4.0), Vector2(4.0, -4.0), Vector2(4.0, 4.0), Vector2(1.8, 4.0)]), 12)


## A link: a ball end each side and the rod between.
static func _link(k: Kit, a: Vector3, b: Vector3) -> void:
	var along := (b - a).normalized()
	k.paint(PLASTIC, 0.5)
	for end: Vector3 in [a, b]:
		var inward := along if end == a else -along
		k.place(end - inward * 4.0, inward)
		k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(4.0, 0.0), Vector2(4.4, 2.0), Vector2(4.4, 8.0), Vector2(2.4, 13.0), Vector2(0.0, 13.0)]), 12)
	k.paint(STEEL, 0.25, 0.9)
	k.place()
	k.wire(PackedVector3Array([a + along * 8.0, b - along * 8.0]), 1.5, 6)


static func _ball(k: Kit, at: Vector3, radius: float) -> void:
	var save := k.at
	var profile := PackedVector2Array()
	for s in 9:
		var a := PI * s / 8.0
		profile.append(Vector2(radius * sin(a), -radius * cos(a)))
	k.at = save * Transform3D(Basis.IDENTITY, at)
	k.lathe(profile, 12, false, false)
	k.at = save


# --- What moves.

## The swashplate about its middle: the outer ring with its three balls
## and the anti-rotation pin, the links down to the servos' balls, the
## inner ring.
static func _swashplate(servo_balls: Array[Vector3]) -> Kit:
	var k := Kit.new()
	var middle := Vector3(0.0, SWASH_Y, 0.0)
	k.paint(ALU, 0.3, 0.9)
	k.lathe(PackedVector2Array([Vector2(20.0, -7.0), Vector2(36.0, -7.0), Vector2(38.0, -5.0), Vector2(38.0, 2.5), Vector2(36.0, 4.0), Vector2(20.0, 4.0)]), 48)
	for i in 3:
		var azimuth := deg_to_rad(Rig.SERVO_AZIMUTH[i])
		var out := Vector3(sin(azimuth), 0.0, -cos(azimuth))
		k.at = Transform3D(Basis(Vector3.UP, 0.5 * PI - azimuth), out * 40.0 + Vector3(0.0, -2.5, 0.0))
		k.paint(ALU, 0.3, 0.9)
		k.box(Vector3(14.0, 7.0, 10.0), 3.0, 0.6)
		k.place()
		k.paint(STEEL, 0.25, 0.9)
		var ball := out * OUTER_BALL
		_ball(k, ball, 3.5)
		_link(k, servo_balls[i] - middle, ball)
	# The pin of the anti-rotation guide, to the right.
	k.paint(STEEL, 0.25, 0.9)
	k.place(Vector3(36.0, -1.0, 0.0), Vector3.RIGHT)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(2.3, 0.0), Vector2(2.3, 11.0), Vector2(0.0, 11.0)]), 10)
	k.place()
	_ball(k, Vector3(49.0, -1.0, 0.0), 3.4)
	k.paint(PLASTIC, 0.5)
	k.place(Vector3(0.0, 0.0, 0.0))
	k.lathe(PackedVector2Array([Vector2(20.0, 4.0), Vector2(27.5, 4.0), Vector2(27.5, 5.0), Vector2(20.0, 5.0)]), 40)
	k.paint(ANODISED_RED, 0.35, 0.7)
	k.lathe(PackedVector2Array([Vector2(12.0, 5.0), Vector2(27.0, 5.0), Vector2(27.0, 9.5), Vector2(25.0, 11.5), Vector2(12.0, 11.5)]), 40)
	k.paint(ANODISED, 0.4, 0.7)
	k.lathe(PackedVector2Array([Vector2(6.2, -9.0), Vector2(12.5, -9.0), Vector2(12.5, 14.0), Vector2(6.2, 14.0)]), 20)
	return k


## The head about the hub: the hub with the spindle housing, the head bolt,
## the head button.
static func _head() -> Kit:
	var k := Kit.new()
	k.paint(ANODISED, 0.35, 0.7)
	k.lathe(PackedVector2Array([Vector2(6.0, -16.0), Vector2(16.0, -16.0), Vector2(18.0, -13.0), Vector2(18.0, 12.0), Vector2(15.0, 15.0), Vector2(6.0, 15.0)]), 28)
	k.place(Vector3(-30.0, 0.0, 0.0), Vector3.RIGHT)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(12.0, 0.0), Vector2(12.8, 1.0), Vector2(12.8, 59.0), Vector2(12.0, 60.0), Vector2(0.0, 60.0)]), 24)
	k.paint(STEEL, 0.3, 0.9)
	k.place(Vector3(0.0, -8.0, -19.0), Vector3.BACK)
	k.lathe(PackedVector2Array([Vector2(0.0, -2.5), Vector2(5.0, -2.5), Vector2(5.0, 0.0), Vector2(2.5, 0.0), Vector2(2.5, 38.0), Vector2(5.0, 38.0), Vector2(5.0, 40.5), Vector2(0.0, 40.5)]), 12)
	k.paint(ANODISED_RED, 0.35, 0.7)
	k.place()
	k.lathe(PackedVector2Array([Vector2(0.0, 15.0), Vector2(10.5, 15.0), Vector2(10.5, 33.0), Vector2(9.0, 38.0), Vector2(5.0, 41.0), Vector2(0.0, 41.5)]), 28, true, false)
	return k


## One main blade with its grip, along +X, its leading edge +Z, about the
## feathering axis: the grip's bearing housing, its fork, the blade bolt,
## the pitch arm with its link down to the inner ring, and the blade.
static func _main_blade(k: Kit, radius: float, hub: Vector3) -> void:
	k.paint(ALU, 0.3, 0.9)
	k.place(Vector3(30.0, 0.0, 0.0), Vector3.RIGHT)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(14.5, 0.0), Vector2(16.0, 1.5), Vector2(16.0, 22.0), Vector2(14.0, 26.0), Vector2(0.0, 26.0)]), 24)
	k.place()
	var fork := Kit.rounded_rect(Vector2(78.0, 0.0), Vector2(56.0, 30.0), 9.0)
	k.extrude(fork, 7.0, 11.5, 0.6)
	k.extrude(fork, -11.5, -7.0, 0.6)
	k.place(Vector3(53.0, 0.0, 0.0))
	k.box(Vector3(8.0, 23.0, 26.0), 3.0, 0.6)
	# The blade bolt and its nut.
	k.paint(STEEL, 0.3, 0.9)
	k.place(Vector3(76.0, 0.0, 0.0))
	k.lathe(PackedVector2Array([Vector2(0.0, 11.5), Vector2(5.0, 11.5), Vector2(5.0, 15.5), Vector2(0.0, 15.5)]), 6)
	k.lathe(PackedVector2Array([Vector2(0.0, -16.5), Vector2(5.5, -16.5), Vector2(5.5, -11.5), Vector2(0.0, -11.5)]), 6)
	# The pitch arm on the leading edge, its ball under it, the link.
	k.paint(ALU, 0.3, 0.9)
	k.place(Vector3(38.0, -8.0, 18.0))
	k.box(Vector3(9.0, 6.0, 16.0), 2.5, 0.6)
	var arm_ball := Vector3(38.0, -14.0, ARM)
	k.paint(STEEL, 0.25, 0.9)
	k.place()
	_ball(k, arm_ball, 3.2)
	var toward := atan2(ARM, 38.0)
	var inner := Vector3(INNER_BALL * cos(toward), SWASH_Y - hub.y + 14.5, INNER_BALL * sin(toward))
	_ball(k, inner, 3.2)
	k.paint(ANODISED_RED, 0.35, 0.7)
	k.place(inner + Vector3(0.0, -3.0, 0.0))
	k.lathe(PackedVector2Array([Vector2(0.0, -3.0), Vector2(3.0, -3.0), Vector2(3.0, 0.0), Vector2(0.0, 0.0)]), 8)
	_link(k, arm_ball, inner)
	# The blade.
	_blade(k, 60.0, radius, CHORD, 14.0, 0.12 * CHORD, 118.0, radius - 60.0, 34.0,
		[[60.0, BLADE], [radius - 140.0, BLADE_BAND], [radius - 128.0, BLADE_TIP], [radius - 62.0, BLADE_BAND], [radius - 54.0, BLADE_TIP]])


## A blade along +X from `root` to `tip`, its leading edge +Z, about its
## quarter chord: a symmetrical section (NACA 0012 out from `blend`, the
## flat-sided root block in towards `root`), `root_thick` thick at the root
## and `thick` out from `blend`; its leading edge swept back by `sweep` from
## `sweep_from` to the tip; painted in `bands` ([from radius, colour]).
static func _blade(k: Kit, root: float, tip: float, chord: float, root_thick: float, thick: float, blend: float, sweep_from: float, sweep: float, bands: Array) -> void:
	var us := PackedFloat32Array()
	var n := 12
	for i in n + 1:
		us.append(0.5 * (1.0 - cos(PI * i / n)))
	var radii := PackedFloat32Array([root, root + 1.0, root + 2.5, root + 4.5, root + 7.0])
	var r := root + 7.0
	var step := (tip - root) / 22.0
	while r < sweep_from - 1.0:
		r = minf(r + (8.0 if r < blend else step), sweep_from)
		radii.append(r)
	for q: float in [0.12, 0.25, 0.38, 0.5, 0.62, 0.73, 0.83, 0.91, 0.97, 1.0]:
		radii.append(lerpf(sweep_from, tip, q))
	for band: Array in bands:
		if band[0] > root + 0.5:
			radii.append(band[0])
	radii.sort()
	var clean := PackedFloat32Array()
	for x in radii:
		if clean.is_empty() or x - clean[-1] > 0.4:
			clean.append(x)
	radii = clean

	var ring_at := func(x: float) -> PackedVector3Array:
		var le := 0.25 * chord
		var te := -0.75 * chord
		var corner := clampf((x - root) / 7.0, 0.0, 1.0)
		var inset := 7.0 * (1.0 - sqrt(maxf(0.0, 1.0 - pow(1.0 - corner, 2.0))))
		le -= inset
		te += inset
		if x > sweep_from:
			var q := (x - sweep_from) / (tip - sweep_from)
			le -= sweep * pow(q, 1.7)
			te += 0.1 * chord * pow(q, 4.0)
		var blend_t := clampf((x - root) / (blend - root) * 1.5 - 0.5, 0.0, 1.0)
		blend_t = blend_t * blend_t * (3.0 - 2.0 * blend_t)
		var depth := lerpf(root_thick, thick * (le - te) / chord, blend_t)
		var ring := PackedVector3Array()
		var half := func(u: float) -> float:
			var naca := 5.0 * 0.12 * (0.2969 * sqrt(u) - 0.126 * u - 0.3516 * u * u + 0.2843 * u * u * u - 0.1036 * u * u * u * u) / 0.06
			var flat := pow(maxf(0.0, 1.0 - pow(absf(2.0 * u - 1.0), 8.0)), 0.25)
			return 0.5 * depth * lerpf(flat, naca, blend_t)
		for i in range(n, -1, -1):
			ring.append(Vector3(x, half.call(us[i]), lerpf(le, te, us[i])))
		for i in range(1, n):
			ring.append(Vector3(x, -half.call(us[i]), lerpf(le, te, us[i])))
		return ring

	var cols := 2 * n
	for b in bands.size():
		var from: float = maxf(bands[b][0], root)
		var to: float = bands[b + 1][0] if b + 1 < bands.size() else tip
		var points := PackedVector3Array()
		var first := true
		var last_ring := PackedVector3Array()
		for x in radii:
			if x < from - 0.01 or x > to + 0.01:
				continue
			var ring: PackedVector3Array = ring_at.call(x)
			if first and is_equal_approx(from, root):
				points.append_array(_collapsed(ring))
				points.append_array(ring)
			first = false
			points.append_array(ring)
			last_ring = ring
		if is_equal_approx(to, tip):
			points.append_array(last_ring)
			points.append_array(_collapsed(last_ring))
		var paint: Color = bands[b][1]
		k.paint(paint, 0.35, 0.1)
		k.grid(points, cols, true, true)


static func _collapsed(ring: PackedVector3Array) -> PackedVector3Array:
	var middle := Vector3.ZERO
	for p in ring:
		middle += p
	middle /= ring.size()
	var out := PackedVector3Array()
	for p in ring:
		out.append(middle + (p - middle) * 0.001)
	return out


## The tail rotor's hub about its middle, its axis +Y (out to the left):
## the hub, the spindle housing, the nut on the shaft's end.
static func _tail_hub() -> Kit:
	var k := Kit.new()
	k.paint(ALU_DARK, 0.4, 0.8)
	k.lathe(PackedVector2Array([Vector2(3.0, -6.0), Vector2(7.0, -6.0), Vector2(7.5, -5.0), Vector2(7.5, 5.0), Vector2(7.0, 6.0), Vector2(3.0, 6.0)]), 20)
	k.place(Vector3(-11.0, 0.0, 0.0), Vector3.RIGHT)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(5.0, 0.0), Vector2(5.0, 22.0), Vector2(0.0, 22.0)]), 16)
	k.paint(STEEL, 0.3, 0.9)
	k.place()
	k.lathe(PackedVector2Array([Vector2(0.0, 6.0), Vector2(4.5, 6.0), Vector2(4.5, 10.0), Vector2(0.0, 10.0)]), 6)
	return k


## One tail blade with its grip, along +X, its leading edge +Z.
static func _tail_blade(k: Kit) -> void:
	k.paint(ALU, 0.3, 0.9)
	k.place(Vector3(8.0, 0.0, 0.0), Vector3.RIGHT)
	k.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(6.5, 0.0), Vector2(7.0, 1.0), Vector2(7.0, 12.0), Vector2(6.0, 13.0), Vector2(0.0, 13.0)]), 16)
	k.place()
	var fork := Kit.rounded_rect(Vector2(26.0, 0.0), Vector2(20.0, 13.0), 4.0)
	k.extrude(fork, 3.0, 5.0, 0.3)
	k.extrude(fork, -5.0, -3.0, 0.3)
	k.place(Vector3(19.0, 0.0, 0.0))
	k.box(Vector3(4.0, 10.0, 12.0), 1.5, 0.3)
	k.paint(STEEL, 0.3, 0.9)
	k.place(Vector3(28.0, 0.0, 0.0))
	k.lathe(PackedVector2Array([Vector2(0.0, 5.0), Vector2(2.6, 5.0), Vector2(2.6, 7.0), Vector2(0.0, 7.0)]), 6)
	k.lathe(PackedVector2Array([Vector2(0.0, -7.5), Vector2(2.8, -7.5), Vector2(2.8, -5.0), Vector2(0.0, -5.0)]), 6)
	k.paint(ALU, 0.3, 0.9)
	k.place(Vector3(13.0, -3.5, 8.0))
	k.box(Vector3(5.0, 3.0, 9.0), 1.2, 0.3)
	var arm_ball := Vector3(13.0, -6.5, TAIL_ARM)
	k.paint(STEEL, 0.25, 0.9)
	k.place()
	_ball(k, arm_ball, 2.0)
	var toward := atan2(TAIL_ARM, 13.0)
	var slider_ball := Vector3(9.0 * cos(toward), SLIDER_AT, 9.0 * sin(toward))
	k.paint(PLASTIC, 0.5)
	k.place()
	k.wire(PackedVector3Array([arm_ball, slider_ball]), 1.6, 6)
	_blade(k, 20.0, TAIL_RADIUS, TAIL_CHORD, 6.0, 0.12 * TAIL_CHORD, 40.0, TAIL_RADIUS - 13.0, 9.0,
		[[20.0, BLADE], [TAIL_RADIUS - 25.0, BLADE_BAND], [TAIL_RADIUS - 13.0, BLADE_TIP]])


## The pitch slider on the tail shaft, about the hub (it slides along +Y).
static func _slider() -> Kit:
	var k := Kit.new()
	k.paint(ALU, 0.3, 0.9)
	k.lathe(PackedVector2Array([Vector2(4.2, -8.0), Vector2(6.0, -8.0), Vector2(6.0, 4.0), Vector2(4.2, 4.0)]), 16)
	k.paint(ANODISED_RED, 0.35, 0.7)
	k.lathe(PackedVector2Array([Vector2(5.5, -2.0), Vector2(11.0, -2.0), Vector2(11.0, 2.0), Vector2(5.5, 2.0)]), 20)
	k.paint(STEEL, 0.25, 0.9)
	var toward := atan2(TAIL_ARM, 13.0)
	for b in 2:
		var a := toward + PI * b
		_ball(k, Vector3(9.0 * cos(a), 0.0, 9.0 * sin(a)), 2.0)
	k.paint(PLASTIC, 0.5)
	k.lathe(PackedVector2Array([Vector2(6.0, -8.0), Vector2(9.5, -8.0), Vector2(9.5, -4.5), Vector2(6.0, -4.5)]), 16)
	# (Its middle at the hub's: placed by the Rig at SLIDER_AT.)
	return k


## The disc a rotor blurs into: a thin annulus from `inner` to `radius`,
## ringed as the blades are banded ([from radius, colour]).
static func _disc(radius: float, inner: float, bands: Array) -> Kit:
	var k := Kit.new()
	for b in bands.size():
		var from: float = maxf(bands[b][0], inner)
		var to: float = bands[b + 1][0] if b + 1 < bands.size() else radius
		k.paint(bands[b][1], 0.6)
		k.lathe(PackedVector2Array([Vector2(from, -0.5), Vector2(to, -0.5), Vector2(to, 0.5), Vector2(from, 0.5)]), 64)
	return k
