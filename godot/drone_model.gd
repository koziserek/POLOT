extends Node3D
## What the aircraft looks like from outside: a frame built from simple
## shapes around the sim's own rotor layout, so it matches what collides and
## flies. The racer is a 5" freestyle frame; the bigger airframes get the
## same body grown to their size, an arm to each rotor and legs to stand on. Front props are orange and the tail light is red, to
## tell which way it points from a distance.
##
## Two craft are drawn as they are, part by part: the Kayoumini and the
## Air75 (craft_kayoumini.gd, craft_air75.gd).
##
## Forward is -Z, up is +Y, and the origin is the centre of mass.

const Kit := preload("res://craft_kit.gd")
const Kayoumini := preload("res://craft_kayoumini.gd")
const Air75 := preload("res://craft_air75.gd")

## Reach of the racer's arms, m: what the body's parts are sized for.
const RACER_REACH := 0.1103
const RACER_PROP := 0.0635
## Rotor speed (rad/s) by which single blades have blurred into a disc.
const BLUR_SPEED := 500.0

var _props: Array[Node3D] = []
var _discs: Array[StandardMaterial3D] = []
var _disc_nodes: Array[MeshInstance3D] = []
var _blades: Array[StandardMaterial3D] = []
var _turns: PackedFloat32Array = []
var _layout: PackedVector4Array = []
var _meshes: Array[MeshInstance3D] = []
## Where the helpers below put what they make.
var _into: Node3D = self
## The plane's control surfaces: left aileron, right aileron, elevator, rudder.
var _hinges: Array[Node3D] = []
var _blur_speed := BLUR_SPEED
## How solid a blade standing still is: less than 1 for clear plastic.
var _blade_alpha := 1.0
## The helicopter's rotor head, tilted with the swashplate.
var _heli_head: Node3D = null
## Where its swashplate servos push, clockwise from the nose, and the blade
## pitch of a full servo throw, as `heli()` in crates/core/src/airframe.rs.
const SWASH_SERVOS := [-60.0, 60.0, 180.0]
const SERVO_PITCH := 24.0
## Where a camera in the nose looks out from, and how far it is tilted up.
var camera_at := Vector3(0.0, 0.03, -0.04)
var camera_tilt := 25.0
## How much bigger than the racer this airframe is.
var size := 1.0


## `layout` is `Drone.get_rotor_layout()`: hub position in x, y, z and the
## turning direction in w, per rotor. `stance` is how high the centre of
## mass stands above the ground.
func setup(layout: PackedVector4Array, prop_radius: float, stance: float) -> void:
	var carbon := _mat(Color(0.035, 0.035, 0.04), 0.55, 0.3)
	var metal := _mat(Color(0.25, 0.26, 0.28), 0.35, 0.9)
	var reach := 0.0
	var coaxial := false
	for rotor in layout:
		reach = maxf(reach, Vector2(rotor.x, rotor.z).length())
		coaxial = coaxial or rotor.y < 0.0
	size = reach / RACER_REACH
	var big := prop_radius / RACER_PROP
	_blur_speed = BLUR_SPEED / sqrt(big)
	var blades := 3 if big < 1.4 else 2
	# The arms: level with the centre between coaxial pairs, else just
	# under the motors.
	var deck := 0.0 if coaxial else layout[0].y - 0.021 * big
	var arms: Array[Vector2] = []
	for rotor in layout:
		var to := Vector2(rotor.x, rotor.z)
		var known := false
		for arm in arms:
			known = known or arm.distance_to(to) < 0.01
		if not known:
			arms.append(to)
	for to in arms:
		var length := to.length() + 0.015 * big
		var arm := _box(Vector3(length, 0.005 * size, 0.016 * size), Vector3(to.x, 0.0, to.y).normalized() * 0.5 * length + Vector3(0.0, deck, 0.0), carbon)
		arm.rotation.y = -atan2(to.y, to.x)
		if size > 1.5:
			# A leg under each arm, with a foot.
			var foot := Vector3(to.x, 0.0, to.y) * 0.75
			var drop := deck + stance
			_cylinder(0.004 * size, drop, foot + Vector3(0.0, deck - 0.5 * drop, 0.0), carbon)
			_cylinder(0.009 * size, 0.012, foot + Vector3(0.0, 0.006 - stance, 0.0), metal)

	# The body is the racer's, grown: a bottom and a top plate, the stack
	# between. Its parts are placed as on the racer, hubs 15 mm up.
	var hub_y := 0.015
	var body := Node3D.new()
	body.scale = Vector3.ONE * pow(size, 0.8)
	body.position.y = deck - (hub_y - 0.021) * body.scale.y
	add_child(body)
	_into = body
	if size > 1.5:
		camera_at = Vector3(0.0, deck - 0.02 * body.scale.y, -0.09 * body.scale.z)
		camera_tilt = 10.0
	_box(Vector3(0.042, 0.004, 0.16), Vector3(0.0, hub_y - 0.021, 0.0), carbon)
	_box(Vector3(0.038, 0.003, 0.14), Vector3(0.0, hub_y + 0.012, 0.0), carbon)
	_box(Vector3(0.030, 0.022, 0.030), Vector3(0.0, hub_y - 0.006, 0.005), _mat(Color(0.05, 0.16, 0.10), 0.6, 0.0))
	for x in [-0.016, 0.016]:
		for z in [-0.06, 0.0, 0.06]:
			_cylinder(0.0025, 0.03, Vector3(x, hub_y - 0.004, z), _mat(Color(0.75, 0.15, 0.1), 0.4, 0.8))

	# Battery strapped on top, camera in the nose, antenna and light at the tail.
	_box(Vector3(0.038, 0.032, 0.078), Vector3(0.0, hub_y + 0.030, 0.005), _mat(Color(0.85, 0.65, 0.08), 0.5, 0.0))
	_box(Vector3(0.040, 0.034, 0.016), Vector3(0.0, hub_y + 0.030, 0.005), carbon)
	var camera := _box(Vector3(0.020, 0.020, 0.018), Vector3(0.0, hub_y - 0.004, -0.072), _mat(Color(0.08, 0.08, 0.09), 0.5, 0.2))
	camera.rotation_degrees.x = 25.0
	var lens := _cylinder(0.007, 0.008, Vector3(0.0, hub_y + 0.001, -0.083), _mat(Color(0.02, 0.02, 0.05), 0.05, 0.6))
	lens.rotation_degrees.x = 90.0 - 25.0
	var antenna := _cylinder(0.0015, 0.07, Vector3(0.0, hub_y + 0.035, 0.085), carbon)
	antenna.rotation_degrees.x = 30.0
	var light := StandardMaterial3D.new()
	light.albedo_color = Color(0.4, 0.0, 0.0)
	light.emission_enabled = true
	light.emission = Color(1.0, 0.05, 0.02)
	light.emission_energy_multiplier = 4.0
	_box(Vector3(0.030, 0.006, 0.004), Vector3(0.0, hub_y - 0.008, 0.081), light)
	_into = self

	# Motors and props.
	_rotors(layout, prop_radius, big, blades, metal, false)


## The Kayoumini, from the sim's own measures of it as `setup` takes them.
func setup_kayoumini(layout: PackedVector4Array, prop_radius: float, stance: float, lens_tilt := 40.0) -> void:
	_assemble(Kayoumini.build(layout, prop_radius, stance, lens_tilt), layout, prop_radius)


## The Air75.
func setup_air75(layout: PackedVector4Array, prop_radius: float) -> void:
	_assemble(Air75.build(layout, prop_radius), layout, prop_radius)


## Put a craft made by craft_kayoumini.gd or craft_air75.gd together: its
## body in one piece, and on each rotor what turns: the motor's bell, the
## prop, and the disc the prop blurs into.
func _assemble(made: Dictionary, layout: PackedVector4Array, prop_radius: float) -> void:
	size = Vector2(layout[0].x, layout[0].z).length() / RACER_REACH
	_blur_speed = BLUR_SPEED / sqrt(prop_radius / RACER_PROP)
	_blade_alpha = made.get("blade_alpha", 1.0)
	camera_at = made["camera_at"]
	camera_tilt = made["camera_tilt"]
	_add(made["body"], Vector3.ZERO, Kit.paint_material())
	if made.has("clear"):
		_add(made["clear"], Vector3.ZERO, made["clear_material"])
	for i in layout.size():
		var mount := Node3D.new()
		mount.position = Vector3(layout[i].x, layout[i].y, layout[i].z)
		add_child(mount)
		var prop := Node3D.new()
		mount.add_child(prop)
		_into = prop
		_add(made["bell"], Vector3.ZERO, Kit.paint_material())
		var colour: Color = made["front"] if layout[i].z < 0.0 else made["rear"]
		var blade_mat := _mat(colour, 0.35, 0.0)
		blade_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		blade_mat.albedo_color.a = _blade_alpha
		# Drawn from both sides, as the disc is: then the two are one
		# shader, and compiling a shader is what loading a craft costs.
		blade_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_add(made["props"][0 if layout[i].w > 0.0 else 1], Vector3.ZERO, blade_mat)
		_props.append(prop)
		_blades.append(blade_mat)
		_into = mount
		_disc(prop_radius, 0.0015, colour)
	_into = self
	_turns.resize(layout.size())
	_turns.fill(0.0)
	_layout = layout


## What a fast prop looks like: a faint disc, in the node `_into`.
func _disc(radius: float, height: float, colour: Color) -> void:
	var disc_mat := StandardMaterial3D.new()
	disc_mat.albedo_color = Color(colour, 0.0)
	disc_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	disc_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	disc_mat.roughness = 0.6
	var disc := _cylinder(radius, height, Vector3.ZERO, disc_mat)
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_meshes.erase(disc)
	_discs.append(disc_mat)
	_disc_nodes.append(disc)


## A motor with its prop for each rotor of `layout`. A plane's points along
## the nose; the others' point up.
func _rotors(layout: PackedVector4Array, prop_radius: float, big: float, blades: int, metal: Material, forward: bool) -> void:
	for i in layout.size():
		var at := Vector3(layout[i].x, layout[i].y, layout[i].z)
		var front := at.z < 0.0
		# What turns with the prop's axis: up, or along the nose.
		var mount := Node3D.new()
		mount.position = at
		if forward:
			mount.rotation_degrees.x = -90.0
		add_child(mount)
		_into = mount
		# The motor under its prop; over it on the lower rotor of a pair.
		var side := 1.0 if at.y < 0.0 and not forward else -1.0
		_cylinder(0.0135 * big, 0.016 * big, Vector3(0.0, 0.011 * big * side, 0.0), metal)
		_cylinder(0.0045 * big, 0.008 * big, Vector3(0.0, -0.001 * big * side, 0.0), metal)
		var colour := Color(1.0, 0.42, 0.05) if front else Color(0.12, 0.12, 0.13)

		var prop := Node3D.new()
		mount.add_child(prop)

		var blade_mat := _mat(colour, 0.5, 0.0)
		blade_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		# Blades are pitched against the way they turn.
		var pitch: float = 14.0 * layout[i].w
		for b in blades:
			var arm := Node3D.new()
			arm.rotation.y = TAU * b / blades
			prop.add_child(arm)
			var blade := MeshInstance3D.new()
			var mesh := BoxMesh.new()
			mesh.size = Vector3(prop_radius - 0.004 * big, 0.0012 * big, 0.013 * big)
			blade.mesh = mesh
			blade.material_override = blade_mat
			blade.position.x = 0.004 * big + 0.5 * mesh.size.x
			blade.rotation_degrees.x = pitch
			arm.add_child(blade)
			_meshes.append(blade)
		_props.append(prop)
		_blades.append(blade_mat)

		_disc(prop_radius, 0.0015, colour)
	_into = self
	_turns.resize(layout.size())
	_turns.fill(0.0)
	_layout = layout


## The tiny whoop: a ring round each prop, the four joined by a plastic
## frame, a canopy over the camera and the board, the battery slung under.
## Drawn to the measures of `whoop()` in crates/core/src/airframe.rs.
## (The Air75 has its own: `setup_air75`.)
func setup_whoop(layout: PackedVector4Array, prop_radius: float) -> void:
	var plastic := _mat(Color(0.95, 0.42, 0.08), 0.5, 0.0)
	var dark := _mat(Color(0.05, 0.05, 0.06), 0.55, 0.1)
	var metal := _mat(Color(0.25, 0.26, 0.28), 0.35, 0.9)
	var reach := Vector2(layout[0].x, layout[0].z).length()
	size = reach / RACER_REACH
	var big := prop_radius / RACER_PROP
	_blur_speed = BLUR_SPEED / sqrt(big)
	camera_at = Vector3(0.0, 0.013, -0.019)
	camera_tilt = 20.0
	var hub: float = layout[0].y
	for rotor in layout:
		var at := Vector3(rotor.x, hub, rotor.z)
		# The duct: a wall round the prop with a lip top and bottom.
		var wall := TorusMesh.new()
		wall.inner_radius = prop_radius + 0.0008
		wall.outer_radius = prop_radius + 0.0022
		wall.rings = 32
		wall.ring_segments = 8
		for lift in [-0.005, 0.0, 0.005]:
			_add(wall, at + Vector3(0.0, lift, 0.0), plastic)
		# Three spokes hold the motor in its middle.
		for k in 3:
			var spoke := _box(Vector3(prop_radius + 0.001, 0.0012, 0.002), at + Vector3(0.0, -0.006, 0.0), plastic)
			spoke.rotation.y = TAU * k / 3.0 + 0.4
			spoke.translate_object_local(Vector3(0.5 * prop_radius, 0.0, 0.0))
	# The frame between the ducts, the canopy on it, the battery under it.
	_box(Vector3(0.030, 0.002, 0.030), Vector3(0.0, hub - 0.006, 0.0), plastic)
	_box(Vector3(0.022, 0.012, 0.028), Vector3(0.0, hub + 0.003, -0.002), dark)
	_box(Vector3(0.018, 0.006, 0.020), Vector3(0.0, hub + 0.011, 0.001), dark)
	_box(Vector3(0.012, 0.007, 0.050), Vector3(0.0, hub - 0.011, 0.003), _mat(Color(0.75, 0.75, 0.78), 0.4, 0.3))
	var lens := _cylinder(0.004, 0.005, Vector3(0.0, hub + 0.006, -0.018), _mat(Color(0.02, 0.02, 0.05), 0.05, 0.6))
	lens.rotation_degrees.x = 90.0 - camera_tilt
	var antenna := _cylinder(0.0006, 0.03, Vector3(0.0, hub + 0.02, 0.014), dark)
	antenna.rotation_degrees.x = 25.0
	var light := StandardMaterial3D.new()
	light.albedo_color = Color(0.4, 0.0, 0.0)
	light.emission_enabled = true
	light.emission = Color(1.0, 0.05, 0.02)
	light.emission_energy_multiplier = 4.0
	_box(Vector3(0.012, 0.003, 0.002), Vector3(0.0, hub + 0.002, 0.0125), light)
	_rotors(layout, prop_radius, big, 3, metal, false)


## The plane: a high-wing trainer on three wheels, drawn to the measures of
## `plane()` in crates/core/src/airframe.rs. Its control surfaces move, see
## `set_surfaces`.
func setup_plane(layout: PackedVector4Array, prop_radius: float) -> void:
	var foam := _mat(Color(0.92, 0.92, 0.90), 0.7, 0.0)
	var trim := _mat(Color(0.85, 0.20, 0.10), 0.6, 0.0)
	var dark := _mat(Color(0.06, 0.06, 0.07), 0.6, 0.2)
	var metal := _mat(Color(0.25, 0.26, 0.28), 0.35, 0.9)
	size = 0.75 / RACER_REACH
	_blur_speed = BLUR_SPEED / sqrt(2.0)
	camera_at = Vector3(0.0, 0.17, -0.02)
	camera_tilt = 0.0

	# Fuselage: a body, a tail boom, a canopy.
	_box(Vector3(0.10, 0.11, 0.62), Vector3(0.0, 0.0, 0.0), foam)
	_box(Vector3(0.06, 0.06, 0.55), Vector3(0.0, 0.01, 0.56), foam)
	_box(Vector3(0.08, 0.05, 0.18), Vector3(0.0, 0.075, -0.12), dark)
	_box(Vector3(0.102, 0.03, 0.20), Vector3(0.0, 0.0, -0.20), trim)
	# The wing in two halves with their dihedral; the ailerons on hinges
	# along the outer half of the trailing edge.
	for side in [-1.0, 1.0]:
		var half := Node3D.new()
		half.position = Vector3(0.0, 0.07, 0.0)
		half.rotation_degrees.z = 4.0 * side
		add_child(half)
		_into = half
		_box(Vector3(0.75, 0.022, 0.17), Vector3(0.375 * side, 0.0, -0.02), foam)
		_box(Vector3(0.75, 0.023, 0.03), Vector3(0.375 * side, 0.0, -0.09), trim)
		_box(Vector3(0.37, 0.022, 0.05), Vector3(0.185 * side, 0.0, 0.09), foam)
		_hinges.append(_hinge(half, Vector3(0.56 * side, 0.0, 0.065), Vector3(0.36, 0.014, 0.05), trim, Vector3(side, 0.0, 0.0)))
		_into = self
	# Tailplane with the elevator, fin with the rudder.
	_box(Vector3(0.46, 0.012, 0.08), Vector3(0.0, 0.02, 0.76), foam)
	_hinges.append(_hinge(self, Vector3(0.0, 0.02, 0.80), Vector3(0.46, 0.010, 0.06), trim, Vector3(1.0, 0.0, 0.0)))
	_box(Vector3(0.012, 0.19, 0.09), Vector3(0.0, 0.13, 0.76), foam)
	_hinges.append(_hinge(self, Vector3(0.0, 0.13, 0.805), Vector3(0.010, 0.19, 0.06), trim, Vector3(0.0, 1.0, 0.0)))
	# Three wheels on their legs.
	for wheel in [Vector3(0.0, -0.16, -0.26), Vector3(-0.16, -0.16, 0.06), Vector3(0.16, -0.16, 0.06)]:
		var tyre := _cylinder(0.03, 0.016, wheel, dark)
		tyre.rotation_degrees.z = 90.0
		var leg := _cylinder(0.004, 0.13, Vector3(wheel.x * 0.7, -0.10, wheel.z), metal)
		leg.rotation.z = atan2(wheel.x * 0.3, 0.13)
	_rotors(layout, prop_radius, 2.0, 2, metal, true)


## The helicopter: a pod with its canopy, the main shaft and rotor head, a
## boom with the horizontal stabiliser, the fin and the tail rotor, on two
## skids. Drawn to the measures of `heli()` in crates/core/src/airframe.rs:
## `layout` holds the main rotor's hub, then the tail rotor's. The rotor head
## tilts with the swashplate, see `set_surfaces`.
func setup_heli(layout: PackedVector4Array, prop_radius: float) -> void:
	var paint := _mat(Color(0.80, 0.10, 0.08), 0.35, 0.1)
	var white := _mat(Color(0.92, 0.92, 0.90), 0.4, 0.0)
	var dark := _mat(Color(0.06, 0.06, 0.07), 0.6, 0.2)
	var metal := _mat(Color(0.55, 0.56, 0.60), 0.3, 0.9)
	var glass := _mat(Color(0.05, 0.08, 0.12), 0.05, 0.6)
	size = prop_radius / RACER_REACH
	_blur_speed = BLUR_SPEED / sqrt(prop_radius / RACER_PROP)
	var hub := Vector3(layout[0].x, layout[0].y, layout[0].z)
	var tail := Vector3(layout[1].x, layout[1].y, layout[1].z)
	camera_at = Vector3(0.0, 0.02, -0.40)
	camera_tilt = 0.0

	# The pod: canopy over the frame, a window at the front.
	_box(Vector3(0.15, 0.20, 0.48), Vector3(0.0, -0.02, -0.12), paint)
	var nose := _add(SphereMesh.new(), Vector3(0.0, -0.02, -0.36), paint)
	nose.scale = Vector3(0.15, 0.20, 0.22)
	var window := _add(SphereMesh.new(), Vector3(0.0, 0.03, -0.37), glass)
	window.scale = Vector3(0.13, 0.11, 0.18)
	_box(Vector3(0.152, 0.04, 0.30), Vector3(0.0, 0.07, -0.05), white)
	# The frame and the motor behind the canopy, the shaft up to the head.
	_box(Vector3(0.10, 0.16, 0.16), Vector3(0.0, 0.01, 0.17), dark)
	_cylinder(0.008, hub.y - 0.06, Vector3(hub.x, 0.5 * (hub.y + 0.06), hub.z), metal)
	_cylinder(0.035, 0.03, Vector3(hub.x, 0.11, hub.z), metal)
	# The boom from the frame to the tail gearbox, sloping a little.
	var from := Vector3(0.0, 0.05, 0.22)
	var boom := _cylinder(0.014, from.distance_to(tail), 0.5 * (from + tail), white)
	boom.basis = Basis(Quaternion(Vector3.UP, (tail - from).normalized()))
	_box(Vector3(0.26, 0.006, 0.08), Vector3(0.0, 0.03, 0.62), paint)
	_box(Vector3(0.006, 0.17, 0.10), Vector3(0.0, tail.y - 0.06, tail.z - 0.02), paint)
	_box(Vector3(0.05, 0.04, 0.05), tail, metal)
	# Two skids on their struts.
	for side in [-1.0, 1.0]:
		var skid := _cylinder(0.006, 0.56, Vector3(0.13 * side, -0.22, -0.02), metal)
		skid.rotation_degrees.x = 90.0
		for z in [-0.15, 0.12]:
			var strut := _cylinder(0.006, 0.16, Vector3(0.11 * side, -0.15, z), metal)
			strut.rotation.z = -0.25 * side

	# The main rotor: a head that tilts with the swashplate, turning blades.
	var head := Node3D.new()
	head.position = hub
	add_child(head)
	_into = head
	_cylinder(0.03, 0.02, Vector3.ZERO, metal)
	_heli_head = head
	_heli_rotor(prop_radius, 0.062, paint, 1.0)
	# The tail rotor, its axis across the boom on the left.
	var tail_mount := Node3D.new()
	tail_mount.position = tail + Vector3(-0.03, 0.0, 0.0)
	tail_mount.rotation_degrees.z = 90.0
	add_child(tail_mount)
	_into = tail_mount
	_heli_rotor(0.125, 0.028, white, 1.0)
	_into = self
	_layout = PackedVector4Array([Vector4(hub.x, hub.y, hub.z, 1.0), Vector4(tail.x, tail.y, tail.z, 1.0)])
	_turns.resize(2)
	_turns.fill(0.0)


## A two-bladed rotor of `radius` and `chord` turning in the node `_into`.
func _heli_rotor(radius: float, chord: float, colour: Material, turning: float) -> void:
	var prop := Node3D.new()
	_into.add_child(prop)
	var blade_mat: StandardMaterial3D = colour.duplicate()
	blade_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	for b in 2:
		var arm := Node3D.new()
		arm.rotation.y = PI * b
		prop.add_child(arm)
		var blade := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(radius - 0.03 * radius, 0.006 * radius, chord)
		blade.mesh = mesh
		blade.material_override = blade_mat
		blade.position.x = 0.03 * radius + 0.5 * mesh.size.x
		blade.rotation_degrees.x = 4.0 * turning
		arm.add_child(blade)
		_meshes.append(blade)
	_props.append(prop)
	_blades.append(blade_mat)
	var disc_mat := StandardMaterial3D.new()
	disc_mat.albedo_color = Color(blade_mat.albedo_color, 0.0)
	disc_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	disc_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	disc_mat.roughness = 0.6
	var disc := _cylinder(radius, 0.002, Vector3.ZERO, disc_mat)
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_meshes.erase(disc)
	_discs.append(disc_mat)
	_disc_nodes.append(disc)


## A control surface: a flat piece hanging behind its hinge line at `at`,
## which turns about `axis`.
func _hinge(parent: Node3D, at: Vector3, piece: Vector3, mat: Material, axis: Vector3) -> Node3D:
	var hinge := Node3D.new()
	hinge.position = at
	hinge.set_meta("axis", axis)
	parent.add_child(hinge)
	_into = hinge
	_box(piece, Vector3(0.0, 0.0, 0.5 * piece.z), mat)
	_into = self
	return hinge


## Move the plane's control surfaces: `surfaces` is `Drone.get_surfaces()`.
func set_surfaces(surfaces: PackedFloat32Array) -> void:
	if _heli_head != null:
		# The swashplate's tilt from the three servos (surfaces 0 to 2):
		# the disc follows it.
		var forward := 0.0
		var right := 0.0
		for i in 3:
			var at := deg_to_rad(SWASH_SERVOS[i])
			forward -= 2.0 / 3.0 * surfaces[i] * cos(at)
			right -= 2.0 / 3.0 * surfaces[i] * sin(at)
		_heli_head.rotation = Vector3(-deg_to_rad(SERVO_PITCH) * forward, 0.0, -deg_to_rad(SERVO_PITCH) * right)
		return
	if _hinges.size() < 4:
		return
	# Left aileron, right aileron, elevator, rudder; full throw is 25 degrees.
	# Rolling right raises the right aileron's trailing edge; a raised nose
	# wants the elevator's raised; the rudder's swings right.
	var throws := [-surfaces[0], -surfaces[0], -surfaces[1], surfaces[2]]
	for i in 4:
		var axis: Vector3 = _hinges[i].get_meta("axis")
		_hinges[i].basis = Basis(axis.normalized(), deg_to_rad(25.0) * throws[i])


## Turn the props by `delta` seconds at `speeds` (rad/s per rotor).
func update(speeds: PackedFloat32Array, delta: float) -> void:
	for i in _props.size():
		var speed := absf(speeds[i])
		# Clockwise seen from above is a negative turn about +Y.
		_turns[i] = fposmod(_turns[i] - _layout[i].w * speed * delta, TAU)
		_props[i].rotation.y = _turns[i]
		var blur := clampf(speed / _blur_speed, 0.0, 1.0)
		_blades[i].albedo_color.a = _blade_alpha * (1.0 - 0.85 * blur)
		_discs[i].albedo_color.a = 0.28 * blur


## Seen through its own camera the quad is not drawn, only its shadow.
func set_shadow_only(on: bool) -> void:
	for mesh in _meshes:
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if on else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	for disc in _disc_nodes:
		disc.visible = not on


## The render layers the quad is drawn on. (On a split screen it is on one of
## its own, which its on-board camera leaves out and the other player sees.)
func set_layers(mask: int) -> void:
	for node: VisualInstance3D in find_children("*", "VisualInstance3D", true, false):
		if not node is Light3D:
			node.layers = mask


func _mat(colour: Color, roughness: float, metallic: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = colour
	mat.roughness = roughness
	mat.metallic = metallic
	return mat


func _box(size: Vector3, at: Vector3, mat: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return _add(mesh, at, mat)


func _cylinder(radius: float, height: float, at: Vector3, mat: Material) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 24
	mesh.rings = 1
	return _add(mesh, at, mat)


func _add(mesh: Mesh, at: Vector3, mat: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = mat
	node.position = at
	_into.add_child(node)
	_meshes.append(node)
	return node
