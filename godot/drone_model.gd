extends Node3D
## What the aircraft looks like from outside. Every airframe of the game is
## drawn as it is, part by part, in a file of its own (craft_<key>.gd, made
## with craft_kit.gd) around the sim's own rotor layout and measures, so it
## matches what collides and flies; this node puts one together and moves
## what moves on it: the propellers, the control surfaces, the airbrakes,
## the nose wheel, the tow release, the helicopter's head.
##
## An airframe with no file of its own yet is drawn from simple shapes:
## `setup` for a multirotor (the racer's old body grown to its size, an arm
## to each rotor, legs), `setup_plane_from` for anything on a wing (from the
## sim's panels). Front props are orange and the tail light is red there,
## to tell which way it points from a distance.
##
## Forward is -Z, up is +Y, and the origin is the centre of mass.

const Kit := preload("res://craft_kit.gd")
const Kayoumini := preload("res://craft_kayoumini.gd")
const Air75 := preload("res://craft_air75.gd")
const Racer := preload("res://craft_racer.gd")
const Whoop := preload("res://craft_whoop.gd")
const Three := preload("res://craft_three.gd")
const Longrange := preload("res://craft_longrange.gd")
const Heavy := preload("res://craft_heavy.gd")
const Hexa := preload("res://craft_hexa.gd")
const X8 := preload("res://craft_x8.gd")
const X12 := preload("res://craft_x12.gd")
const PlaneCraft := preload("res://craft_plane.gd")
const Wing := preload("res://craft_wing.gd")
const Glider := preload("res://craft_glider.gd")
const Tug := preload("res://craft_tug.gd")
const Aerobat := preload("res://craft_aerobat.gd")
const HeliCraft := preload("res://craft_heli.gd")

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
## The trainer's control surfaces: left aileron, right aileron, elevator,
## rudder, moved by the stick channels themselves.
var _hinges: Array[Node3D] = []
## The control surfaces of the other planes, each with what moves it (the
## sim's own mix of the channels, its throw and which way it swings), once
## for each of the sim's panels it covers; and the airbrakes.
var _flaps: Array[Node3D] = []
var _brakes: Array[Node3D] = []
## The trainer's nose wheel on its leg, steered with the rudder, and how far
## it turns, degrees.
var _nose_wheel: Node3D = null
const NOSE_STEER := 20.0
## How far the nose wheel turns with the rudder at its end, rad: the
## trainer's 20 degrees as drawn, the towplane's what the sim steers it by
## (`DroneParams::nose_wheel_steering`).
var _nose_steer := deg_to_rad(NOSE_STEER)
## The latch of a tow release that opens when the line is let go.
var _release: Node3D = null
var _blur_speed := BLUR_SPEED
## How solid a blade standing still is: less than 1 for clear plastic.
var _blade_alpha := 1.0
## Whether a prop that has stopped comes to rest with its blades level (a
## craft's `rests_level`): the flying wing's, whose disc reaches below the
## belly it lands on.
var _rests_level := false
## Below this (rad/s) such a prop counts as stopped, and how fast it then
## swings level (rad/s).
const REST_BELOW := 12.0
const REST_SWING := 9.0
## The helicopter's rotor head (craft_heli.gd's `Rig`), which takes the
## swashplate's servos.
var _heli_head: Node3D = null
## Where a camera in the nose looks out from, and how far it is tilted up.
var camera_at := Vector3(0.0, 0.03, -0.04)
var camera_tilt := 25.0
## How much bigger than the racer this airframe is.
var size := 1.0


## The model of the airframe `craft` (a `Drone`) is set to, under `parent`:
## what a flight draws (main.gd's `build_model`) and what the start screen
## shows of the drone chosen (menu_craft.gd), so the two cannot differ.
static func build_for(craft: Drone, parent: Node) -> Node3D:
	return build_from(measures_of(craft), parent)


## What a model is built from, read off `craft`: the airframe's name and the
## sim's measures of it. (Apart from the building, so that the building can
## be done away from the main thread, which the sim's own object cannot.)
static func measures_of(craft: Drone) -> Dictionary:
	return {
		"key": craft.get_airframe(),
		"layout": craft.get_rotor_layout(),
		"prop": craft.get_prop_radius(),
		"stance": craft.get_stance(),
		"hook": craft.get_tow_hook(),
		"plane": craft.is_plane(),
		"shape": craft.get_plane_shape() if craft.is_plane() else {},
	}


## The model of what `measures_of` gave, under `parent` (or under nothing
## yet, without one).
static func build_from(measures: Dictionary, parent: Node) -> Node3D:
	var built: Node3D = (load("res://drone_model.gd") as GDScript).new()
	if parent != null:
		parent.add_child(built)
	var key: String = measures["key"]
	var layout: PackedVector4Array = measures["layout"]
	var prop: float = measures["prop"]
	var stance: float = measures["stance"]
	var hook: Vector3 = measures["hook"]
	var shape: Dictionary = measures["shape"]
	match key:
		"racer":
			built.setup_racer(layout, prop)
		"whoop":
			built.setup_whoop(layout, prop)
		"air75":
			built.setup_air75(layout, prop)
		"kayoumini":
			# (Its camera as its pilot has it.)
			built.setup_kayoumini(layout, prop, stance, 40.0)
		"three":
			built.setup_three(layout, prop)
		"longrange":
			built.setup_longrange(layout, prop, stance, hook)
		"heavy":
			built.setup_heavy(layout, prop, stance, hook)
		"hexa":
			built.setup_hexa(layout, prop, stance, hook)
		"x8":
			built.setup_x8(layout, prop, stance, hook)
		"x12":
			built.setup_x12(layout, prop, stance)
		"plane":
			built.setup_plane(layout, prop)
		"wing":
			built.setup_wing(shape, layout, prop)
		"glider":
			built.setup_glider(shape)
		"tug":
			built.setup_tug(shape, layout, prop)
		"aerobat":
			built.setup_aerobat(shape, layout, prop)
		"heli":
			built.setup_heli(layout, prop, stance)
		_:
			# An airframe nobody has drawn yet: from the sim's measures.
			if measures["plane"]:
				built.setup_plane_from(key, shape, layout, prop)
			else:
				built.setup(layout, prop, stance)
	return built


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
	_assemble(Kit.once(["kayoumini", layout, prop_radius, stance, lens_tilt], Kayoumini.build.bind(layout, prop_radius, stance, lens_tilt)), layout, prop_radius)


## The Air75.
func setup_air75(layout: PackedVector4Array, prop_radius: float) -> void:
	_assemble(Kit.once(["air75", layout, prop_radius], Air75.build.bind(layout, prop_radius)), layout, prop_radius)


## The 5" racer.
func setup_racer(layout: PackedVector4Array, prop_radius: float, lens_tilt := 25.0) -> void:
	_assemble(Kit.once(["racer", layout, prop_radius, lens_tilt], Racer.build.bind(layout, prop_radius, lens_tilt)), layout, prop_radius)


## The tiny whoop.
func setup_whoop(layout: PackedVector4Array, prop_radius: float) -> void:
	_assemble(Kit.once(["whoop", layout, prop_radius], Whoop.build.bind(layout, prop_radius)), layout, prop_radius)


## The 3" freestyle quad.
func setup_three(layout: PackedVector4Array, prop_radius: float, lens_tilt := 30.0) -> void:
	_assemble(Kit.once(["three", layout, prop_radius, lens_tilt], Three.build.bind(layout, prop_radius, lens_tilt)), layout, prop_radius)


## The 7" long-range quad, its tow hook where the sim has it.
func setup_longrange(layout: PackedVector4Array, prop_radius: float, stance: float, hook: Vector3) -> void:
	_assemble(Kit.once(["longrange", layout, prop_radius, stance, hook], Longrange.build.bind(layout, prop_radius, stance, hook)), layout, prop_radius)


## The heavy lifter.
func setup_heavy(layout: PackedVector4Array, prop_radius: float, stance: float, hook: Vector3) -> void:
	_assemble(Kit.once(["heavy", layout, prop_radius, stance, hook], Heavy.build.bind(layout, prop_radius, stance, hook)), layout, prop_radius)


## The hexacopter.
func setup_hexa(layout: PackedVector4Array, prop_radius: float, stance: float, hook: Vector3) -> void:
	_assemble(Kit.once(["hexa", layout, prop_radius, stance, hook], Hexa.build.bind(layout, prop_radius, stance, hook)), layout, prop_radius)


## The coaxial quad.
func setup_x8(layout: PackedVector4Array, prop_radius: float, stance: float, hook: Vector3) -> void:
	_assemble(Kit.once(["x8", layout, prop_radius, stance, hook], X8.build.bind(layout, prop_radius, stance, hook)), layout, prop_radius)


## The coaxial hexa.
func setup_x12(layout: PackedVector4Array, prop_radius: float, stance: float) -> void:
	_assemble(Kit.once(["x12", layout, prop_radius, stance], X12.build.bind(layout, prop_radius, stance)), layout, prop_radius)


## The plane: a high-wing trainer on three wheels. Its ailerons, elevator
## and rudder move with the stick channels, its nose wheel with the rudder.
func setup_plane(layout: PackedVector4Array, prop_radius: float) -> void:
	var made: Dictionary = Kit.once(["plane", layout, prop_radius], PlaneCraft.build.bind(layout, prop_radius))
	_assemble(made, layout, prop_radius)
	size = 0.75 / RACER_REACH
	_add_surfaces(made, [])
	_nose_wheel = _hinged(made["nose_wheel"])


## The flying wing: `shape` is `Drone.get_plane_shape()`, here and below.
func setup_wing(shape: Dictionary, layout: PackedVector4Array, prop_radius: float) -> void:
	var made: Dictionary = Kit.once(["wing", shape, layout, prop_radius], Wing.build.bind(shape, layout, prop_radius))
	_assemble(made, layout, prop_radius)
	size = 0.5 * float(shape["span"]) / RACER_REACH
	_add_surfaces(made, shape["panels"])


## The glider: no rotor, and airbrakes that rise out of its wing.
func setup_glider(shape: Dictionary) -> void:
	var made: Dictionary = Kit.once(["glider", shape], Glider.build.bind(shape))
	_assemble(made, PackedVector4Array(), 0.0)
	size = 0.5 * float(shape["span"]) / RACER_REACH
	_add_surfaces(made, shape["panels"])
	for part: Dictionary in made["brakes"]:
		var frame := Node3D.new()
		frame.transform = part["frame"]
		add_child(frame)
		_into = frame
		var blade := _add(part["mesh"], Vector3.ZERO, Kit.paint_material())
		for key: String in ["channel", "in", "rise"]:
			blade.set_meta(key, part[key])
		_brakes.append(blade)
	_into = self


## The towplane.
func setup_tug(shape: Dictionary, layout: PackedVector4Array, prop_radius: float) -> void:
	var made: Dictionary = Kit.once(["tug", shape, layout, prop_radius], Tug.build.bind(shape, layout, prop_radius))
	# (Its propeller pulls along the nose; its file does not say so itself.)
	made["forward"] = true
	_assemble(made, layout, prop_radius)
	size = 0.5 * float(shape["span"]) / RACER_REACH
	_add_surfaces(made, shape["panels"])
	# Its nose wheel turns with the rudder, as far as the sim's does and
	# the same way: right rudder, to the right.
	_nose_steer = float(shape.get("nose_wheel_steering", 0.0))
	if _nose_steer != 0.0:
		_nose_wheel = _hinged(made["nose_wheel"])
	else:
		_into = self
		_add(made["nose_wheel"]["mesh"], Vector3.ZERO, Kit.paint_material())


## The aerobatic plane, which puts itself together in this node's fields.
func setup_aerobat(shape: Dictionary, layout: PackedVector4Array, prop_radius: float) -> void:
	size = 0.5 * float(shape["span"]) / RACER_REACH
	_blur_speed = BLUR_SPEED / sqrt(prop_radius / RACER_PROP)
	Aerobat.assemble(self, shape, layout, prop_radius)


## The helicopter, which does too: `layout` holds the main rotor's hub, then
## the tail rotor's; `stance` is how high its centre of mass stands on its
## skids.
func setup_heli(layout: PackedVector4Array, prop_radius: float, stance := 0.24) -> void:
	HeliCraft.attach(self, Kit.once(["heli", layout, prop_radius, stance], HeliCraft.build.bind(layout, prop_radius, stance)), layout, prop_radius)


## Put a craft made by one of the craft_<key>.gd files together: its body in
## one piece (and what is clear on it in another), and on each rotor what
## turns: the motor's bell, the prop, and the disc the prop blurs into. A
## rotor under its arm (the lower one of a coaxial pair) takes the craft's
## `bell_lower` where it has one; a craft that says `forward` or `pusher`
## has its rotors' axes along the nose; a `release` is the tow hook's latch.
func _assemble(made: Dictionary, layout: PackedVector4Array, prop_radius: float) -> void:
	# (A glider has no rotor to take its size from: its span says it.)
	if not layout.is_empty():
		size = Vector2(layout[0].x, layout[0].z).length() / RACER_REACH
		_blur_speed = BLUR_SPEED / sqrt(prop_radius / RACER_PROP)
	_blade_alpha = made.get("blade_alpha", 1.0)
	_rests_level = made.get("rests_level", false)
	camera_at = made["camera_at"]
	camera_tilt = made["camera_tilt"]
	_add(made["body"], Vector3.ZERO, Kit.paint_material())
	if made.has("clear"):
		_add(made["clear"], Vector3.ZERO, made["clear_material"])
	var along_nose: bool = made.get("forward", false) or made.get("pusher", false)
	for i in layout.size():
		var mount := Node3D.new()
		mount.position = Vector3(layout[i].x, layout[i].y, layout[i].z)
		if along_nose:
			mount.rotation_degrees.x = -90.0
		add_child(mount)
		var prop := Node3D.new()
		mount.add_child(prop)
		_into = prop
		var lower: bool = layout[i].y < 0.0 and made.has("bell_lower")
		_add(made["bell_lower" if lower else "bell"], Vector3.ZERO, Kit.paint_material())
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
	if made.has("release"):
		_release = Node3D.new()
		_release.position = made["release_at"]
		_release.set_meta("axis", made["release_axis"])
		_release.set_meta("open", made["release_open"])
		add_child(_release)
		_into = _release
		_add(made["release"], Vector3.ZERO, Kit.paint_material())
	_into = self
	_turns.resize(layout.size())
	_turns.fill(0.0)
	_layout = layout


## A part of a drawn craft that turns about its own line: its mesh under a
## hinge node that `set_surfaces` turns about "axis". The part says where
## the hinge is either as `frame` (its mesh then made in that frame) or as
## `hinge`, a point (its mesh then made in the craft's own frame).
func _hinged(part: Dictionary) -> Node3D:
	var frame := Node3D.new()
	var mesh_at := Vector3.ZERO
	if part.has("frame"):
		frame.transform = part["frame"]
	else:
		frame.position = part["hinge"]
		mesh_at = -frame.position
	add_child(frame)
	var hinge := Node3D.new()
	hinge.set_meta("axis", part["axis"])
	frame.add_child(hinge)
	_into = hinge
	_add(part["mesh"], mesh_at, Kit.paint_material())
	_into = self
	return hinge


## A drawn plane's control surfaces, from its `surfaces`: each on a hinge of
## its own. What moves it is the sim's: the mix of the channels and the
## throw, which the part carries itself or which are those of the panel
## `panel` of `panels` (`Drone.get_plane_shape()`'s); a fin's surface
## (`upright`, or a `sense` of -1) swings the other way for the same change.
## One hinge stands for each of the sim's panels it spans (`panels`). A part
## with neither is one of the trainer's four, moved by the channels as they
## are.
func _add_surfaces(made: Dictionary, panels: Array) -> void:
	for part: Dictionary in made.get("surfaces", []):
		var hinge := _hinged(part)
		var from: Dictionary = part
		if part.has("panel"):
			from = panels[int(part["panel"])]
		if not from.has("mix"):
			_hinges.append(hinge)
			continue
		hinge.set_meta("mix", from["mix"])
		hinge.set_meta("throw", from["throw"])
		hinge.set_meta("sense", part.get("sense", -1.0 if part.get("upright", false) else 1.0))
		for n in int(part.get("panels", 1)):
			_flaps.append(hinge)


## Open (or close) the tow release, where the craft has one that moves.
func set_release(open: bool) -> void:
	if _release != null:
		_release.basis = Basis(_release.get_meta("axis"), float(_release.get_meta("open")) if open else 0.0)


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
		# The motor under its prop; over it on the lower rotor of a pair,
		# and ahead of a propeller that pushes from behind.
		var side := 1.0 if (at.y < 0.0 and not forward) or (forward and at.z > 0.0) else -1.0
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


## What a plane without a drawing of its own is painted, by its name: body,
## wing, what moves (and the trim).
const PLANE_PAINT := {
	"wing": [Color(0.10, 0.10, 0.11), Color(0.16, 0.16, 0.18), Color(0.95, 0.85, 0.10)],
	"glider": [Color(0.94, 0.94, 0.96), Color(0.94, 0.94, 0.96), Color(0.10, 0.30, 0.75)],
	"tug": [Color(0.95, 0.72, 0.08), Color(0.95, 0.72, 0.08), Color(0.08, 0.12, 0.40)],
	"aerobat": [Color(0.80, 0.08, 0.08), Color(0.93, 0.93, 0.93), Color(0.10, 0.20, 0.65)],
}
## How far a control surface turns for the change in angle of attack it is
## worth: a flap of a quarter of the chord is worth a little over half its
## own angle.
const FLAP_ANGLE := 1.8
## The share of a panel's chord that is control surface.
const FLAP_CHORD := 0.28


## A plane with no drawing of its own, from the sim's own measures of it:
## `shape` is
## `Drone.get_plane_shape()`. Every piece of wing, tail and fin is where the
## air's force on it acts, as wide and as deep as it is, raised, swept and
## set as it is; the fuselage runs from the nose to the tail; wheels and
## skids are where it touches the ground. Its control surfaces move, elevons
## and airbrakes too: see `set_surfaces`.
func setup_plane_from(key: String, shape: Dictionary, layout: PackedVector4Array, prop_radius: float) -> void:
	var paint: Array = PLANE_PAINT.get(key, [Color(0.92, 0.92, 0.90), Color(0.92, 0.92, 0.90), Color(0.85, 0.20, 0.10)])
	var body := _mat(paint[0], 0.6, 0.0)
	var skin := _mat(paint[1], 0.7, 0.0)
	var trim := _mat(paint[2], 0.6, 0.0)
	var dark := _mat(Color(0.06, 0.06, 0.07), 0.6, 0.2)
	var metal := _mat(Color(0.25, 0.26, 0.28), 0.35, 0.9)
	var panels: Array = shape["panels"]
	var contacts: PackedVector3Array = shape["contacts"]
	size = 0.5 * float(shape["span"]) / RACER_REACH
	_blur_speed = BLUR_SPEED / sqrt(prop_radius / RACER_PROP)

	# The fuselage: as deep as its side is, from the foremost thing on the
	# centre line to the hindmost, thick as far back as the wing's trailing
	# edge and a boom from there.
	var deep := 0.07
	var middle := 0.0
	for panel: Dictionary in panels:
		if _is_fuselage(panel):
			deep = panel["span"]
			middle = (panel["at"] as Vector3).y
	var nose := 0.0
	var tail := 0.0
	var wing_back := -INF
	var wing_front := INF
	var wing_top := -INF
	for point in contacts:
		if absf(point.x) < 0.06:
			nose = minf(nose, point.z)
			tail = maxf(tail, point.z)
	for rotor in layout:
		nose = minf(nose, rotor.z)
		tail = maxf(tail, rotor.z - 0.02)
	for panel: Dictionary in panels:
		var at: Vector3 = panel["at"]
		var chord: float = panel["chord"]
		var inner := absf(at.x) - 0.5 * float(panel["span"])
		if _is_fuselage(panel) or inner > 0.05:
			continue
		if (panel["normal"] as Vector3).y > 0.7 and at.z < 0.4:
			wing_back = maxf(wing_back, at.z + 0.75 * chord)
			wing_front = minf(wing_front, at.z - 0.25 * chord)
			wing_top = maxf(wing_top, at.y)
		else:
			tail = maxf(tail, at.z + 0.5 * chord)
	var pod_back := minf(wing_back + 0.03, tail)
	var wide := maxf(0.75 * deep, 0.045)
	_box(Vector3(wide, deep, pod_back - nose), Vector3(0.0, middle, 0.5 * (pod_back + nose)), body)
	if tail > pod_back + 0.05:
		_box(Vector3(0.45 * wide, 0.45 * deep, tail - pod_back), Vector3(0.0, middle + 0.1 * deep, 0.5 * (tail + pod_back)), body)
	# A canopy on top ahead of the wing, a band of the trim round the nose.
	var canopy := minf(0.5 * (wing_front - nose) + 0.1, 0.3 * (pod_back - nose) + 0.05)
	_box(Vector3(0.8 * wide, 0.35 * deep, canopy), Vector3(0.0, middle + 0.55 * deep, wing_front - 0.3 * canopy), dark)
	_box(Vector3(1.02 * wide, 0.3 * deep, 0.25 * (pod_back - nose)), Vector3(0.0, middle, nose + 0.2 * (pod_back - nose)), trim)
	# The camera looks out over the nose: from the nose itself where no
	# propeller turns there, else from on top, above the wing's front.
	var pulls := false
	for rotor in layout:
		pulls = pulls or rotor.z < 0.0
	camera_at = Vector3(0.0, maxf(wing_top, middle + 0.5 * deep) + 0.05, wing_front) if pulls else Vector3(0.0, middle + 0.5 * deep + 0.02, nose + 0.06)
	camera_tilt = 0.0

	# Wing, tail and fin, piece by piece.
	for i in panels.size():
		var panel: Dictionary = panels[i]
		if _is_fuselage(panel):
			continue
		var at: Vector3 = panel["at"]
		var normal: Vector3 = panel["normal"]
		var span: float = panel["span"]
		var chord: float = panel["chord"]
		var mix: PackedVector2Array = panel["mix"]
		var upright := absf(normal.x) > 0.7
		var piece := Node3D.new()
		piece.position = at
		if upright:
			piece.basis = Basis(Vector3.RIGHT, Vector3.UP, Vector3.BACK)
		else:
			# Along the span (raised as the normal says, swept as its
			# neighbours lie), up along the normal, back along the chord
			# as it is set.
			var along := Vector3(normal.y, -normal.x, _sweep(panels, i))
			var set_at: float = panel["incidence"]
			piece.basis = Basis(along, normal, Vector3(0.0, -sin(set_at), cos(set_at)))
		add_child(piece)
		_into = piece
		var thick := maxf(0.09 * chord, 0.008)
		var flap := FLAP_CHORD if not mix.is_empty() else 0.0
		var fixed := chord * (1.0 - flap)
		var across := Vector3(thick, span, fixed) if upright else Vector3(span, thick, fixed)
		_box(across, Vector3(0.0, 0.0, -0.25 * chord + 0.5 * fixed), skin)
		# A band of the trim along the leading edge.
		var edge := Vector3(thick * 1.04, span, 0.12 * chord) if upright else Vector3(span, thick * 1.04, 0.12 * chord)
		_box(edge, Vector3(0.0, 0.0, -0.19 * chord), trim)
		if flap > 0.0:
			var leaf := Vector3(0.6 * thick, 0.96 * span, flap * chord) if upright else Vector3(0.96 * span, 0.6 * thick, flap * chord)
			var hinge := _hinge(piece, Vector3(0.0, 0.0, -0.25 * chord + fixed), leaf, trim, Vector3.UP if upright else Vector3.RIGHT)
			hinge.set_meta("mix", mix)
			hinge.set_meta("throw", panel["throw"])
			# A fin's surface swings the other way for the same change.
			hinge.set_meta("sense", -1.0 if upright else 1.0)
			_flaps.append(hinge)
			_into = piece
		if int(panel["airbrake"]) >= 0:
			# A blade that rises out of the top of the wing.
			var blade := _box(Vector3(0.55 * span, 0.16 * chord, 0.004), Vector3(0.0, 0.0, -0.25 * chord + 0.45 * chord), trim)
			blade.set_meta("channel", int(panel["airbrake"]))
			blade.set_meta("in", 0.5 * thick - 0.08 * chord - 0.002)
			blade.set_meta("rise", 0.16 * chord)
			blade.position.y = blade.get_meta("in")
			_brakes.append(blade)
		_into = self

	# What it stands on: wheels on their legs, skids under the belly.
	var radius: float = shape["radius"]
	var belly := middle - 0.5 * deep
	for i in contacts.size():
		var point := contacts[i]
		if i < int(shape["wheels"]):
			var tyre := _cylinder(radius, 0.5 * radius, point, dark)
			tyre.rotation_degrees.z = 90.0
			# (A tail wheel sits close under the fuselage: no leg to it.)
			var top := Vector3(0.6 * point.x, belly, point.z)
			if top.y > point.y + radius:
				var leg := _cylinder(0.12 * radius + 0.002, point.distance_to(top), 0.5 * (point + top), metal)
				leg.basis = Basis(Quaternion(Vector3.UP, (top - point).normalized()))
		elif absf(point.x) < 0.06 and point.y < belly + 0.01:
			_box(Vector3(0.02, 2.0 * radius, 0.08), point, dark)
	if shape.has("tow_hook"):
		_box(Vector3(0.012, 0.012, 0.03), shape["tow_hook"], metal)
	_rotors(layout, prop_radius, prop_radius / RACER_PROP, 2, metal, true)


## Whether a panel of `Drone.get_plane_shape()` is the fuselage's side.
static func _is_fuselage(panel: Dictionary) -> bool:
	return absf((panel["normal"] as Vector3).x) > 0.7 and absf((panel["at"] as Vector3).x) < 0.01 and (panel["mix"] as PackedVector2Array).is_empty()


## How far back the quarter-chord line of the lifting surface the panel `i`
## is a piece of goes for each metre out along the span, there: from where
## its neighbours on the same side lie.
static func _sweep(panels: Array, i: int) -> float:
	var at: Vector3 = panels[i]["at"]
	var normal: Vector3 = panels[i]["normal"]
	var inner := at
	var outer := at
	for other: Dictionary in panels:
		var there: Vector3 = other["at"]
		# (Of the same surface: the tailplane is no neighbour of the wing.)
		if (other["normal"] as Vector3).distance_to(normal) > 0.01 or there.x * at.x <= 0.0 \
				or not is_equal_approx(float(other["aspect"]), float(panels[i]["aspect"])):
			continue
		# The nearest piece on either side of this one.
		if absf(there.x) < absf(at.x) and (inner == at or absf(there.x) > absf(inner.x)):
			inner = there
		if absf(there.x) > absf(at.x) and (outer == at or absf(there.x) < absf(outer.x)):
			outer = there
	if is_equal_approx(outer.x, inner.x):
		return 0.0
	return (outer.z - inner.z) / (outer.x - inner.x)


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


## Move what the servos move: `surfaces` is `Drone.get_surfaces()`.
func set_surfaces(surfaces: PackedFloat32Array) -> void:
	if _heli_head != null:
		_heli_head.steer(surfaces)
		return
	# Each surface as far as its channels together move it, each airbrake
	# as far out as its channel.
	for flap in _flaps:
		var mix: PackedVector2Array = flap.get_meta("mix")
		var change := 0.0
		for part in mix:
			change += part.y * clampf(surfaces[int(part.x)], -1.0, 1.0)
		var throw: float = flap.get_meta("throw")
		change = clampf(change, -throw, throw)
		var axis: Vector3 = flap.get_meta("axis")
		flap.basis = Basis(axis, FLAP_ANGLE * change * float(flap.get_meta("sense")))
	for blade in _brakes:
		var out := clampf(surfaces[int(blade.get_meta("channel"))], 0.0, 1.0)
		blade.position.y = float(blade.get_meta("in")) + float(blade.get_meta("rise")) * out
	# Rudder right, the wheel turns right.
	if _nose_wheel != null:
		_nose_wheel.basis = Basis(Vector3.UP, -_nose_steer * clampf(surfaces[2], -1.0, 1.0))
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
		if _rests_level and speed < REST_BELOW:
			# Stopped (the motor's brake holds it), a two-blade prop is
			# knocked level by the ground it would else stand in: it swings
			# to the nearer of the two ways its blades (made along its own
			# X) lie level.
			var level := roundf(_turns[i] / PI) * PI
			_turns[i] = fposmod(move_toward(_turns[i], level, REST_SWING * delta), TAU)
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
