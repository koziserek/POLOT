extends SceneTree
## Pictures of the helicopter as craft_heli.gd draws it, in a plain studio,
## and its measures against the sim's:
##   godot --path godot -s tools/preview_craft_heli.gd -- --out=DIR [--night]
## It stands on its skids on a grey floor with a 1 m grid (10 cm lines
## fainter), a 1.8 m pole and a 0.25 m box beside it, and is taken from
## all round, close up, through its own camera, and with what moves moved:
## the rotors at rest and turning as the game shows them, the collective
## both ways, the cyclic forward and right, the tail pitch both ways.
## `--night` takes a few in the dark, for its lights. Then it quits.

const Model := preload("res://drone_model.gd")
const Heli := preload("res://craft_heli.gd")

## The sim's contact points of `heli()` (crates/core/src/airframe.rs), with
## their radius: the skids, nose, head, fin, tail rotor.
const CONTACTS := [
	Vector3(-0.13, -0.22, -0.22), Vector3(0.13, -0.22, -0.22), Vector3(-0.13, -0.22, 0.18), Vector3(0.13, -0.22, 0.18),
	Vector3(0.0, 0.0, -0.45), Vector3(0.0, 0.30, 0.0), Vector3(0.0, -0.08, 0.95), Vector3(-0.13, 0.07, 0.93),
]
const CONTACT_RADIUS := 0.02
const HEADSPEED := 188.5
const TAIL_RATIO := 4.5

var out := "."
var night := false
var view: SubViewport
var cam: Camera3D
var model: Node3D
var rig: Node3D
var stance := 0.24
var props: Array[Node3D] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			out = arg.trim_prefix("--out=")
		elif arg == "--night":
			night = true
	DirAccess.make_dir_recursive_absolute(out)
	var world := Node3D.new()
	root.add_child(world)
	_studio(world)

	var drone: Node = ClassDB.instantiate("Drone")
	if not drone.set_airframe("heli"):
		push_error("no heli in the sim")
		quit(1)
		return
	var layout: PackedVector4Array = drone.get_rotor_layout()
	var radius: float = drone.get_prop_radius()
	stance = drone.get_stance()
	drone.free()
	print("sim: layout ", layout, " prop radius ", radius, " stance ", stance)
	model = Model.new()
	world.add_child(model)
	model.position.y = stance
	var started := Time.get_ticks_msec()
	var made := Heli.build(layout, radius, stance)
	print("built in %d ms" % (Time.get_ticks_msec() - started))
	Heli.attach(model, made, layout, radius)
	rig = model.get("_heli_head")
	props = model.get("_props")
	var counts: Dictionary = made["triangles"]
	print("triangles: ", counts)
	var meshes := 0
	for node in model.find_children("*", "MeshInstance3D", true, false):
		meshes += 1
	print("mesh instances (draw calls): %d, of them blur discs %d" % [meshes, (model.get("_disc_nodes") as Array).size()])
	for key in ["body", "head", "blade", "swash", "tail_hub", "tail_blade", "slider"]:
		var mesh: ArrayMesh = made[key]
		print("  %s: %d vertices" % [key, mesh.surface_get_array_len(0)])
	_measure(made)

	view = SubViewport.new()
	view.size = Vector2i(1920, 1080)
	view.msaa_3d = Viewport.MSAA_4X
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	cam = Camera3D.new()
	view.add_child(cam)

	var hub := Vector3(0.0, stance + 0.26, 0.0)
	var middle := Vector3(0.0, stance + 0.03, 0.15)
	_spin(false)
	_turn_to(0.6)
	if night:
		await _shot("night_34", Vector3(-1.6, 1.0, -2.2), middle, 34.0)
		await _shot("night_rear34", Vector3(1.3, 0.6, 2.3), middle, 34.0)
		await _shot("night_tail", Vector3(-0.9, 0.2, 1.4), Vector3(0.0, stance - 0.03, 0.9), 24.0)
		await _shot("night_side_low", Vector3(-1.4, 0.1, 0.2), Vector3(0.0, stance - 0.05, 0.0), 30.0)
		quit()
		return
	await _shot("34", Vector3(-1.45, 0.95, -2.0), middle, 34.0)
	await _shot("rear34", Vector3(1.3, 0.8, 2.3), middle, 34.0)
	await _shot("side", Vector3(-4.2, stance + 0.05, 0.25), Vector3(0.0, stance + 0.05, 0.25), 26.0)
	await _shot("front", Vector3(0.0, stance + 0.1, -4.4), Vector3(0.0, stance + 0.06, 0.0), 24.0)
	await _shot("top", Vector3(0.0, 5.0, 0.1), Vector3(0.0, 0.0, 0.1), 22.0, Vector3(0.0, 0.0, -1.0))
	(world.get_node("Floor") as Node3D).visible = false
	await _shot("below", Vector3(-0.8, -2.6, 0.6), Vector3(0.0, stance, 0.15), 34.0)
	(world.get_node("Floor") as Node3D).visible = true
	await _shot("close_head", hub + Vector3(-0.36, 0.14, -0.30), hub + Vector3(0.0, -0.06, 0.0), 30.0)
	await _shot("close_frame", Vector3(-0.55, stance + 0.25, 0.55), Vector3(0.0, stance + 0.0, 0.0), 32.0)
	await _shot("close_tail", Vector3(-0.55, stance + 0.25, 1.25), Vector3(-0.04, stance + 0.04, 0.9), 26.0)
	await _shot("close_nose", Vector3(-0.35, stance + 0.10, -0.85), Vector3(0.0, stance + 0.0, -0.4), 28.0)
	# Through its own camera, as the game has it (the model only casting
	# its shadow).
	model.set_shadow_only(true)
	var eye: Vector3 = model.transform * (model.get("camera_at") as Vector3)
	cam.fov = 95.0
	cam.position = eye
	cam.rotation = Vector3(deg_to_rad(model.get("camera_tilt")), 0.0, 0.0)
	await _frames(4)
	_save("onboard")
	model.set_shadow_only(false)
	# The chase camera's distance in the game.
	var chase := 1.6 * maxf(1.0, 0.6 * float(model.get("size")))
	print("chase distance in the game: %.2f m" % chase)
	await _shot("chase", Vector3(0.0, stance + 0.25 * chase, chase), Vector3(0.0, stance, 0.0), 60.0)

	# What moves. Collective both ways, side on to the head.
	var side_head := hub + Vector3(-0.5, -0.02, 0.0)
	_steer([0.5, 0.5, 0.5, 0.0])
	await _shot("collective_up", side_head + Vector3(0.0, 0.0, -0.25), hub + Vector3(0.0, -0.05, 0.0), 30.0)
	_steer([-0.5, -0.5, -0.5, 0.0])
	await _shot("collective_down", side_head + Vector3(0.0, 0.0, -0.25), hub + Vector3(0.0, -0.05, 0.0), 30.0)
	# Cyclic forward (ten degrees), the rotor still, then turning.
	_steer([-0.2083, -0.2083, 0.4167, 0.0])
	await _shot("cyclic_forward", Vector3(-0.9, hub.y - 0.02, 0.0), hub + Vector3(0.0, -0.06, 0.0), 26.0)
	_spin(true)
	await _shot("cyclic_forward_turning", Vector3(-3.0, hub.y + 0.1, 0.0), Vector3(0.0, stance + 0.05, 0.0), 30.0)
	_spin(false)
	_steer([0.3608, -0.3608, 0.0, 0.0])
	_turn_to(0.5 * PI)
	await _shot("cyclic_right", Vector3(0.0, hub.y - 0.02, -0.9), hub + Vector3(0.0, -0.06, 0.0), 26.0)
	_spin(true)
	await _shot("cyclic_right_turning", Vector3(0.0, hub.y + 0.1, -3.0), Vector3(0.0, stance + 0.05, 0.0), 30.0)
	_spin(false)
	# Tail pitch both ways, from behind and above the tail rotor.
	var tail_hub := Vector3(-0.058, stance + 0.07, 0.93)
	_steer([0.0, 0.0, 0.0, 1.0])
	await _shot("tail_pitch_plus", tail_hub + Vector3(-0.12, 0.30, 0.0), tail_hub, 30.0, Vector3(0.0, 0.0, -1.0))
	_steer([0.0, 0.0, 0.0, -1.0])
	await _shot("tail_pitch_minus", tail_hub + Vector3(-0.12, 0.30, 0.0), tail_hub, 30.0, Vector3(0.0, 0.0, -1.0))
	# Turning as the game shows it at the headspeed, hovering pitch.
	_steer([0.18, 0.18, 0.18, 0.3])
	_spin(true)
	await _shot("34_turning", Vector3(-1.45, 0.95, -2.0), middle, 34.0)
	await _shot("side_turning", Vector3(-4.2, stance + 0.05, 0.25), Vector3(0.0, stance + 0.05, 0.25), 26.0)
	quit()


func _studio(world: Node3D) -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.55, 0.66, 0.80)
	sky_mat.sky_horizon_color = Color(0.82, 0.84, 0.86)
	sky_mat.ground_bottom_color = Color(0.35, 0.35, 0.36)
	sky_mat.ground_horizon_color = Color(0.70, 0.71, 0.72)
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.ssao_enabled = true
	if night:
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color(0.01, 0.012, 0.02)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.25, 0.3, 0.45)
		env.ambient_light_energy = 0.05
		env.glow_enabled = true
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55.0, -35.0, 0.0)
	sun.light_energy = 0.02 if night else 1.1
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 12.0
	world.add_child(sun)

	var floor_mat := ShaderMaterial.new()
	floor_mat.shader = Shader.new()
	floor_mat.shader.code = """
shader_type spatial;
varying vec3 world;
void vertex() { world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
float lines(vec2 p, float every, float width) {
	vec2 q = abs(fract(p / every + 0.5) - 0.5) * every;
	vec2 w = fwidth(p) * width;
	vec2 l = 1.0 - smoothstep(w * 0.5, w * 1.5, q);
	return max(l.x, l.y);
}
void fragment() {
	float big = lines(world.xz, 1.0, 1.6);
	float small = lines(world.xz, 0.1, 1.0) * 0.35;
	ALBEDO = vec3(0.22) * (1.0 - 0.45 * max(big, small));
	ROUGHNESS = 0.9;
}
"""
	var floor := MeshInstance3D.new()
	floor.name = "Floor"
	var plane := PlaneMesh.new()
	plane.size = Vector2(40.0, 40.0)
	floor.mesh = plane
	floor.material_override = floor_mat
	world.add_child(floor)
	# The 1.8 m pole, red and white in 0.3 m bands, and the 0.25 m box.
	for band in 6:
		var piece := MeshInstance3D.new()
		var rod := CylinderMesh.new()
		rod.top_radius = 0.015
		rod.bottom_radius = 0.015
		rod.height = 0.3
		piece.mesh = rod
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.8, 0.1, 0.08) if band % 2 == 0 else Color(0.92, 0.92, 0.9)
		piece.material_override = mat
		piece.position = Vector3(0.95, 0.15 + 0.3 * band, -0.55)
		world.add_child(piece)
	var box := MeshInstance3D.new()
	var cube := BoxMesh.new()
	cube.size = Vector3(0.25, 0.25, 0.25)
	box.mesh = cube
	var box_mat := StandardMaterial3D.new()
	box_mat.albedo_color = Color(0.75, 0.62, 0.40)
	box.material_override = box_mat
	box.position = Vector3(0.85, 0.125, 0.45)
	world.add_child(box)


## The extents of what is drawn, in the model's frame, against the sim.
func _measure(made: Dictionary) -> void:
	var discs: Array = model.get("_disc_nodes")
	var all := AABB()
	var first := true
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if mesh in discs:
			continue
		var there: Transform3D = model.global_transform.affine_inverse() * mesh.global_transform
		var part: AABB = there * mesh.get_aabb()
		all = part if first else all.merge(part)
		first = false
	print("drawn: from ", all.position, " to ", all.end, " size ", all.size)
	print("  lowest point %.4f m (ground at %.4f: the sim's stance %.4f)" % [all.position.y, -stance, stance])
	print("  span (main blade tips) %.4f m, sim's rotor diameter %.4f" % [all.size.x, 2.0 * 0.75])
	var blade: ArrayMesh = made["blade"]
	print("  main blade tip at radius %.4f m (sim's prop radius 0.75)" % blade.get_aabb().end.x)
	var tail_blade: ArrayMesh = made["tail_blade"]
	print("  tail blade tip at radius %.4f m (sim's tail radius 0.125)" % tail_blade.get_aabb().end.x)
	print("  nose foremost %.4f m (sim's nose contact reaches %.4f)" % [all.position.z, -0.45 - CONTACT_RADIUS])
	print("  hub at ", made["hub"], " tail hub ", made["tail"], " tail rotor plane at x ", (made["tail_at"] as Vector3).x)
	var head: ArrayMesh = made["head"]
	print("  head top %.4f m (sim's head contact reaches %.4f)" % [(made["hub"] as Vector3).y + head.get_aabb().end.y, 0.30 + CONTACT_RADIUS])
	var body: ArrayMesh = made["body"]
	var faces := body.get_faces()
	# The skids' undersides under the sim's skid contacts, the fin's foot.
	for c in 4:
		var contact: Vector3 = CONTACTS[c]
		var lowest := INF
		for t in range(0, faces.size(), 3):
			var a := faces[t]
			var b := faces[t + 1]
			var d := faces[t + 2]
			if maxf(maxf(absf(a.x - contact.x), absf(b.x - contact.x)), absf(d.x - contact.x)) < 0.012 \
					and minf(minf(a.z, b.z), d.z) <= contact.z and maxf(maxf(a.z, b.z), d.z) >= contact.z:
				lowest = minf(lowest, minf(minf(a.y, b.y), d.y))
		print("  skid under contact %s: underside %.4f (contact sphere's bottom %.4f)" % [contact, lowest, contact.y - CONTACT_RADIUS])
	var fin_low := INF
	for p in faces:
		if absf(p.x) < 0.003 and p.z > 0.85:
			fin_low = minf(fin_low, p.y)
	print("  fin's foot %.4f (sim's fin contact reaches %.4f)" % [fin_low, -0.08 - CONTACT_RADIUS])


func _spin(on: bool) -> void:
	var speeds := PackedFloat32Array([HEADSPEED, HEADSPEED * TAIL_RATIO]) if on else PackedFloat32Array([0.0, 0.0])
	model.update(speeds, 0.0123 if on else 0.0)


## The main rotor turned to `angle` (rad), standing still.
func _turn_to(angle: float) -> void:
	var turns: PackedFloat32Array = model.get("_turns")
	turns[0] = angle
	model.set("_turns", turns)
	model.update(PackedFloat32Array([0.0, 0.0]), 0.0)


func _steer(surfaces: Array) -> void:
	rig.steer(PackedFloat32Array(surfaces))


func _frames(count: int) -> void:
	for i in count:
		await RenderingServer.frame_post_draw


func _shot(name: String, from: Vector3, at: Vector3, fov: float, up := Vector3.UP) -> void:
	cam.fov = fov
	cam.position = from
	cam.look_at(at, up)
	await _frames(4)
	_save(name)


func _save(name: String) -> void:
	var path := out.path_join("heli_" + name + ".png")
	view.get_texture().get_image().save_png(path)
	print("saved ", path)
