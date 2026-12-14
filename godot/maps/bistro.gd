extends Node3D
## A street corner in Paris: the Amazon Lumberyard Bistro, a hundred metres
## of tall houses, awnings, cafe tables, lamp posts and strings of lights to
## fly between and under.
##
## The level is not part of this repository (900 MB): `scripts/fetch-bistro.sh`
## downloads it into res://bistro/, and the start screen offers this map only
## once it is there. It is "Bistro-Demo-Tweaked" by John James Gutib, built
## from Logan Preshaw's Godot port of the Amazon Lumberyard Bistro; assets
## CC BY 4.0, see res://bistro/ATTRIBUTION.
##
## What this script does with it: takes the level's scene as it is, without
## its scripts, sounds and its own sun and sky; lights it the way this
## project's maps are lit, so the times of day work; and tells the simulator
## what is solid. The level brings simplified meshes of its houses, walls and
## ground for that; its loose things (chairs, tables, pots) are solid as
## boxes, or as they are if they are large.
##
## The lamps and lanterns burn at dusk.

const Kit := preload("res://maps/course_kit.gd")

## The map's own course, for the tiny whoop. Off when another track is laid
## over the map.
@export var race_course := true

## The whoop course: the points the racing line passes over (x, z; the
## streets here are level, at height 0), and what stands at each. Out of the
## crossing and up the street past the bistro's terrace, through the archway,
## round the lamp posts where the street opens into the round place, back
## through the archway and between the two bollards at its mouth, across
## the crossing and down the west street, under the edge of a parasol, round
## the lamp post at its far end and home. Some 170 m, flown at knee to chest
## height. Every leg was checked against what is solid in the level: a
## ball of 0.3 m passes along each.
const COURSE := [
	["arch", Vector2(-1.0, 4.0)],
	["gate", Vector2(1.0, -4.0)],
	["gate", Vector2(1.5, -13.0)],
	["gate", Vector2(-1.0, -21.5)],
	["gate", Vector2(-1.5, -29.0)],
	["way", Vector2(-1.5, -36.0)],
	["gate", Vector2(-3.0, -46.0)],
	["gate", Vector2(-0.5, -53.0)],
	["gate", Vector2(4.0, -48.0)],
	["way", Vector2(3.0, -38.0)],
	["gate", Vector2(1.2, -30.0)],
	["gate", Vector2(1.35, -22.0)],
	["way", Vector2(1.35, -16.0)],
	["gate", Vector2(3.0, -10.0)],
	["gate", Vector2(3.0, -3.0)],
	["way", Vector2(0.0, 1.5)],
	["gate", Vector2(-8.0, 3.0)],
	["way", Vector2(-14.0, 3.5)],
	["gate", Vector2(-20.0, 5.5)],
	["way", Vector2(-25.0, 3.5)],
	["way", Vector2(-29.5, 1.3)],
	["gate", Vector2(-25.0, -1.5)],
	["gate", Vector2(-17.0, 0.0)],
	["way", Vector2(-9.0, 1.8)],
]
## A whoop gate's opening, m, and how high its sill stands.
const GATE := Vector2(0.8, 0.7)
const GATE_SILL := 0.4

const LEVEL := "res://bistro/MainScene.tscn"
const Settings := preload("res://settings.gd")
## A loose thing smaller than this in every direction is solid as a box.
const BOX_UP_TO := 2.5

var _level: Node


static func fetched() -> bool:
	return ResourceLoader.exists(LEVEL)


func _ready() -> void:
	set_meta("view_distance", 4000.0)
	_build_sky_and_light()
	if not fetched():
		push_warning("The Bistro level is not here: run scripts/fetch-bistro.sh")
		var ground := Node3D.new()
		ground.set_meta("ground_plane", 0.0)
		add_child(ground)
		_spawn("Spawn", Vector3(0.0, 0.2, 0.0), 0.0)
		return
	_level = (load(LEVEL) as PackedScene).instantiate()
	_level.name = "Level"
	_tame(_level)
	for unwanted in ["Audio", "Sun", "WorldEnvironment", "FogVolume"]:
		var node := _level.get_node_or_null(unwanted)
		if node:
			_level.remove_child(node)
			node.free()
	add_child(_level)
	# The level's light blockers (they keep bounced light from leaking
	# through thin walls) are there to cast shadow, not to be seen.
	var blockers := _level.get_node_or_null("Patches/Blockers")
	if blockers:
		for node in blockers.find_children("*", "MeshInstance3D", true, false):
			(node as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		# The slabs under the streets show through the paving's joints as
		# black lines, and the sun needs no help from below.
		var slabs := blockers.get_node_or_null("Ground") as Node3D
		if slabs:
			slabs.visible = false
	_build_surround()
	_light_lamps(_time() == "dusk")
	_make_solid()
	if race_course:
		_build_course()
	# The middle of the crossing, looking up the long street past the
	# bistro: a few steps short of the whoop course's start. Then where the
	# level's own walker stands, the far ends, and up high.
	_spawn("Spawn", Vector3(-1.0, 0.0, 6.6), 0.0)
	_spawn("Spawn_0_Crossing", Vector3(-3.0, 0.0, 5.1), 200.0)
	_spawn("Spawn_1_Terrace", Vector3(-9.0, 0.0, -2.0), 120.0)
	_spawn("Spawn_2_Up_the_street", Vector3(-28.0, 0.0, -52.0), 160.0)
	_spawn("Spawn_3_Side_street", Vector3(16.0, 0.0, 34.0), 300.0)
	_spawn("Spawn_4_Rooftop", Vector3(-3.0, 30.0, 5.0), 200.0)


## The time of day the flight was started with.
func _time() -> String:
	if Settings.from_menu:
		return Settings.time
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--time="):
			return arg.trim_prefix("--time=")
	return "default"


## Take the life out of the level's scene before it enters the tree: no
## scripts, no sounds, nothing that falls or swings.
func _tame(node: Node) -> void:
	for child in node.get_children():
		_tame(child)
	node.set_script(null)
	if node is AudioStreamPlayer or node is AudioStreamPlayer3D or node is Joint3D or node is Area3D:
		node.get_parent().remove_child(node)
		node.free()
	elif node is RigidBody3D:
		node.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
		node.freeze = true


func _build_sky_and_light() -> void:
	# The sun where the level has it: high over the roofs, down the long street.
	var to_sun := Vector3(0.597, 0.797, -0.094).normalized()
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.basis = Basis.looking_at(-to_sun)
	sun.light_color = Color(1.0, 0.93, 0.82)
	sun.light_energy = 2.9
	sun.light_angular_distance = 0.0
	sun.shadow_enabled = true
	sun.shadow_blur = 1.2
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 220.0
	sun.directional_shadow_split_1 = 0.06
	sun.directional_shadow_split_2 = 0.18
	sun.directional_shadow_split_3 = 0.45
	sun.directional_shadow_blend_splits = true
	add_child(sun)

	var clouds := FastNoiseLite.new()
	clouds.noise_type = FastNoiseLite.TYPE_SIMPLEX
	clouds.fractal_octaves = 5
	clouds.frequency = 0.007
	var cloud_tex := NoiseTexture2D.new()
	cloud_tex.width = 512
	cloud_tex.height = 512
	cloud_tex.seamless = true
	cloud_tex.generate_mipmaps = true
	cloud_tex.noise = clouds
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = preload("res://maps/shaders/sky.gdshader")
	sky_mat.set_shader_parameter("cloud_noise", cloud_tex)
	sky_mat.set_shader_parameter("zenith", Color(0.08, 0.24, 0.62))
	sky_mat.set_shader_parameter("horizon", Color(0.66, 0.75, 0.88))
	sky_mat.set_shader_parameter("sun_glow", Color(1.0, 0.88, 0.7))
	sky_mat.set_shader_parameter("ground", Color(0.24, 0.25, 0.24))
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_256

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	# The streets lie in shade most of the day: the sky has to light them.
	env.ambient_light_energy = 1.3
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.05
	env.tonemap_white = 6.0
	env.fog_enabled = true
	env.fog_light_color = Color(0.68, 0.74, 0.84)
	env.fog_density = 0.0004
	env.fog_aerial_perspective = 0.6
	env.fog_sun_scatter = 0.1
	env.fog_sky_affect = 0.0
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_bloom = 0.03
	env.glow_hdr_threshold = 1.1
	env.ssao_enabled = true
	env.ssao_radius = 1.2
	env.ssao_intensity = 2.0
	env.ssr_enabled = true
	env.ssr_max_steps = 64
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.05
	env.adjustment_saturation = 1.05
	var world_env := WorldEnvironment.new()
	world_env.name = "Environment"
	world_env.environment = env
	add_child(world_env)
	# There is no land to see clouds' shadows drift over.
	set_meta("cloud_shadows", {"default": 0.0, "morning": 0.0, "noon": 0.0, "golden": 0.0, "dusk": 0.0})


## The whoop course (see `COURSE`).
func _build_course() -> void:
	var course := Node3D.new()
	course.name = "Course"
	add_child(course)
	var count := COURSE.size()
	var gates := 0
	for entry: Array in COURSE:
		gates += 1 if entry[0] == "gate" else 0
	var number := 0
	for i in count:
		var kind: String = COURSE[i][0]
		if kind == "way":
			continue
		var p0: Vector2 = COURSE[(i - 1 + count) % count][1]
		var p1: Vector2 = COURSE[i][1]
		var p2: Vector2 = COURSE[(i + 1) % count][1]
		var along := (p2 - p0).normalized()
		var piece := Node3D.new()
		piece.position = Vector3(p1.x, 0.0, p1.y)
		piece.rotation.y = atan2(along.x, along.y)
		course.add_child(piece)
		if kind == "arch":
			Kit.arch(piece, 1.6, 1.1)
		else:
			number += 1
			Kit.gate(piece, Kit.lap_color(float(number) / (gates + 1)), GATE_SILL, number, GATE.x, GATE.y)


## The level is a film set: a few streets and nothing behind the houses.
## Level ground round it, so that from above it stands on something.
func _build_surround() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(6000.0, 6000.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.20, 0.21, 0.19)
	mat.roughness = 0.95
	var ground := MeshInstance3D.new()
	ground.name = "Surround"
	ground.mesh = plane
	ground.material_override = mat
	ground.position.y = -5.6
	# Solid as the floor under everything (see `_make_solid`), not as a mesh.
	ground.add_to_group("no_collision")
	add_child(ground)


## The level's lamps: on at dusk, off by day. Their strength is given in
## physical units, which this project does not use, so it is set here.
func _light_lamps(on: bool) -> void:
	var lit := 0
	for node in _level.find_children("*", "Light3D", true, false):
		var lamp := node as Light3D
		lamp.visible = on
		lamp.light_energy = 3.0 if lamp is SpotLight3D else 1.6
		lamp.light_color = Color(1.0, 0.78, 0.5)
		# Shadows from seventy lamps cost more than they show.
		lamp.shadow_enabled = false
		lit += 1
	var holder := _level.get_node_or_null("Night Lights") as Node3D
	if holder:
		holder.visible = on


## Tell the simulator what is solid (see `_add_colliders` in main.gd).
func _make_solid() -> void:
	var solids := Node3D.new()
	solids.name = "Solid"
	# A floor under everything, in case something gets below the street.
	solids.set_meta("ground_plane", -5.6)
	add_child(solids)
	# Houses, walls, ground: the level's own simplified meshes.
	for node in _level.find_children("*", "CollisionShape3D", true, false):
		var holder := node as CollisionShape3D
		if not (holder.shape is ConcavePolygonShape3D):
			continue
		var part := Node3D.new()
		part.set_meta("collision_faces", (holder.shape as ConcavePolygonShape3D).get_faces())
		part.set_meta("built", true)
		solids.add_child(part)
		part.global_transform = holder.global_transform
	# What is drawn there is not handed over as well.
	for path in ["Level Geometry", "Patches", "Reflection Probes", "Night Lights"]:
		var node := _level.get_node_or_null(path)
		if node:
			node.add_to_group("no_collision")
	# Loose things: a box each, or the thing itself if it is large (a box
	# round a string of lights would close the street).
	var props := _level.get_node_or_null("Props")
	if props == null:
		return
	props.add_to_group("no_collision")
	for node in props.find_children("*", "MeshInstance3D", true, false):
		var thing := node as MeshInstance3D
		if thing.mesh == null:
			continue
		var bounds := thing.get_aabb()
		var size := bounds.size * thing.global_transform.basis.get_scale()
		var part := Node3D.new()
		if maxf(size.x, maxf(size.y, size.z)) > BOX_UP_TO:
			part.set_meta("collision_faces", thing.mesh.get_faces())
		else:
			part.set_meta("collision_faces", _box_faces(bounds))
		solids.add_child(part)
		part.global_transform = thing.global_transform


static func _box_faces(box: AABB) -> PackedVector3Array:
	var c: Array[Vector3] = []
	for k in 8:
		c.append(box.get_endpoint(k))
	var faces := PackedVector3Array()
	for quad: Array in [[0, 1, 3, 2], [4, 6, 7, 5], [0, 4, 5, 1], [2, 3, 7, 6], [0, 2, 6, 4], [1, 5, 7, 3]]:
		faces.append_array([c[quad[0]], c[quad[1]], c[quad[2]], c[quad[0]], c[quad[2]], c[quad[3]]])
	return faces


## A place to start from at `at` (its height is that of the street below it,
## plus `at.y`), facing compass bearing `facing` in degrees.
func _spawn(spawn_name: String, at: Vector3, facing: float) -> void:
	var spawn := Marker3D.new()
	spawn.name = spawn_name
	spawn.position = Vector3(at.x, _street_under(at.x, at.z, at.y + 3.0) + 0.2, at.z)
	spawn.rotation.y = -deg_to_rad(facing)
	add_child(spawn)


## Height of the highest street, wall or roof under the point (x, from, z).
func _street_under(x: float, z: float, from: float) -> float:
	var best := -INF
	var solids := get_node_or_null("Solid")
	if solids == null:
		return 0.0
	for part in solids.get_children():
		if not part.has_meta("built"):
			continue
		var xf: Transform3D = (part as Node3D).global_transform
		var faces: PackedVector3Array = part.get_meta("collision_faces")
		var origin := xf.affine_inverse() * Vector3(x, from, z)
		var dir := (xf.basis.inverse() * Vector3.DOWN).normalized()
		# Only the triangles that can be under the point are asked: the
		# level's meshes stand upright, so that is a matter of x and z.
		if absf(dir.y) < 0.99:
			continue
		for k in range(0, faces.size(), 3):
			var a := faces[k]
			var b := faces[k + 1]
			var c := faces[k + 2]
			if minf(a.x, minf(b.x, c.x)) > origin.x or maxf(a.x, maxf(b.x, c.x)) < origin.x \
					or minf(a.z, minf(b.z, c.z)) > origin.z or maxf(a.z, maxf(b.z, c.z)) < origin.z:
				continue
			var hit: Variant = Geometry3D.ray_intersects_triangle(origin, dir, a, b, c)
			if hit != null:
				best = maxf(best, (xf * (hit as Vector3)).y)
	return best if best > -INF else 0.0
