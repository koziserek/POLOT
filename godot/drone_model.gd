extends Node3D
## What the aircraft looks like from outside: a frame built from simple
## shapes around the sim's own rotor layout, so it matches what collides and
## flies. The racer is a 5" freestyle frame; the bigger airframes get the
## same body grown to their size, an arm to each rotor and legs to stand on. Front props are orange and the tail light is red, to
## tell which way it points from a distance.
##
## Forward is -Z, up is +Y, and the origin is the centre of mass.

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
var _blur_speed := BLUR_SPEED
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
	for i in layout.size():
		var at := Vector3(layout[i].x, layout[i].y, layout[i].z)
		var front := at.z < 0.0
		# The motor under its prop; over it on the lower rotor of a pair.
		var side := 1.0 if at.y < 0.0 else -1.0
		_cylinder(0.0135 * big, 0.016 * big, at + Vector3(0.0, 0.011 * big * side, 0.0), metal)
		_cylinder(0.0045 * big, 0.008 * big, at + Vector3(0.0, -0.001 * big * side, 0.0), metal)
		var colour := Color(1.0, 0.42, 0.05) if front else Color(0.12, 0.12, 0.13)

		var prop := Node3D.new()
		prop.position = at
		add_child(prop)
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

		# What a fast prop looks like: a faint disc.
		var disc_mat := StandardMaterial3D.new()
		disc_mat.albedo_color = Color(colour, 0.0)
		disc_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		disc_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		disc_mat.roughness = 0.6
		var disc := _cylinder(prop_radius, 0.0015, at, disc_mat)
		disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_meshes.erase(disc)
		_discs.append(disc_mat)
		_disc_nodes.append(disc)
	_turns.resize(layout.size())
	_turns.fill(0.0)
	_layout = layout


## Turn the props by `delta` seconds at `speeds` (rad/s per rotor).
func update(speeds: PackedFloat32Array, delta: float) -> void:
	for i in _props.size():
		var speed := absf(speeds[i])
		# Clockwise seen from above is a negative turn about +Y.
		_turns[i] = fposmod(_turns[i] - _layout[i].w * speed * delta, TAU)
		_props[i].rotation.y = _turns[i]
		var blur := clampf(speed / _blur_speed, 0.0, 1.0)
		_blades[i].albedo_color.a = 1.0 - 0.85 * blur
		_discs[i].albedo_color.a = 0.28 * blur


## Seen through its own camera the quad is not drawn, only its shadow.
func set_shadow_only(on: bool) -> void:
	for mesh in _meshes:
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if on else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	for disc in _disc_nodes:
		disc.visible = not on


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
