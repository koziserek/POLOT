extends SceneTree
## A preview of the mills (maps/props/mills.gd) for the user to judge before
## they go into the map: three seeds side by side on a paving patch, with a
## 10 m house front, a person-high pole and a 5 inch quad for scale. Saves
## still pictures at 1920x1080 and quits.
##
##   godot --path godot --resolution 1920x1080 -s res://maps/props/mills_preview.gd \
##       -- --out=/some/dir [--night] [--wind=5] [--wind=-2,-5]
##
## --wind is m/s: one number blows from the south-south-east at that speed,
## two are the wind's x and z.

const Mills := preload("res://maps/props/mills.gd")

var out_dir := "user://mills_preview"
var night := false
var wind := Vector3(-1.9, 0.0, -4.6)
var camera: Camera3D
var groups: Array[Node3D] = []


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			out_dir = arg.substr(6)
		elif arg == "--night":
			night = true
		elif arg.begins_with("--wind="):
			var parts := arg.substr(7).split(",")
			if parts.size() == 1:
				wind = Vector3(-1.9, 0.0, -4.6).normalized() * parts[0].to_float()
			else:
				wind = Vector3(parts[0].to_float(), 0.0, parts[1].to_float())
	DirAccess.make_dir_recursive_absolute(out_dir)
	_build()
	_shoot.call_deferred()


func _build() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var env := Environment.new()
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 220.0
	if night:
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color(0.015, 0.025, 0.06)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.1, 0.13, 0.25)
		env.ambient_light_energy = 0.5
		sun.light_color = Color(0.62, 0.7, 1.0)
		sun.light_energy = 0.22
		sun.rotation_degrees = Vector3(-35.0, 150.0, 0.0)
	else:
		var sky_mat := ProceduralSkyMaterial.new()
		sky_mat.sky_top_color = Color(0.32, 0.5, 0.78)
		sky_mat.sky_horizon_color = Color(0.68, 0.74, 0.8)
		sky_mat.ground_horizon_color = Color(0.6, 0.6, 0.58)
		var sky := Sky.new()
		sky.sky_material = sky_mat
		env.background_mode = Environment.BG_SKY
		env.sky = sky
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.ambient_light_energy = 0.8
		sun.light_energy = 1.25
		sun.light_color = Color(1.0, 0.95, 0.86)
		sun.rotation_degrees = Vector3(-38.0, 215.0, 0.0)
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)
	world.add_child(sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(170.0, 80.0)
	ground.mesh = plane
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.43, 0.39, 0.33)
	gm.roughness = 1.0
	ground.material_override = gm
	world.add_child(ground)
	# Scale: a 10 m house front, a 1.8 m pole, a 5 inch quad.
	_box(world, Vector3(-4.0, 5.0, 22.0), Vector3(8.0, 10.0, 1.0), Color(0.62, 0.6, 0.56))
	_box(world, Vector3(3.0, 0.9, 19.0), Vector3(0.06, 1.8, 0.06), Color(0.8, 0.15, 0.1))
	_box(world, Vector3(4.0, 1.6, 19.0), Vector3(0.25, 0.06, 0.25), Color(0.1, 0.1, 0.12))
	for i in 3:
		var g := Mills.specimens(i + 1)
		g.position = Vector3((i - 1) * 50.0, 0.0, 0.0)
		world.add_child(g)
		Mills.set_wind(g, wind)
		groups.append(g)
	camera = Camera3D.new()
	camera.fov = 70.0
	camera.far = 3000.0
	world.add_child(camera)
	camera.make_current()
	for m in ["post_trestle", "post_body", "sails", "tower", "tower_cap", "wheel", "works", "water", "far_post", "far_sails", "far_tower"]:
		print("MILLS tris %s %d" % [m, Mills.mesh(m).surface_get_array_len(0) / 3])


func _box(parent: Node3D, at: Vector3, size: Vector3, col: Color) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mi.material_override = mat
	mi.position = at
	parent.add_child(mi)


func _look(from: Vector3, to: Vector3) -> void:
	camera.position = from
	camera.look_at(to, Vector3.UP)


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var path := out_dir.path_join(("night_" if night else "") + name + ".png")
	img.save_png(path)
	print("MILLS saved ", path)


func _settle() -> void:
	for i in 8:
		await process_frame


## The middle seed's sails: [hub of the post mill, its front].
func _post_hub(g: Node3D) -> Array:
	var mmi := g.get_node("sails") as MultiMeshInstance3D
	var xf := g.global_transform * mmi.multimesh.get_instance_transform(0)
	return [xf.origin, xf.basis.z.normalized()]


func _shoot() -> void:
	await _settle()
	var g := groups[1]
	var spots: Dictionary = g.get_meta("spots")
	var post: Vector3 = g.position + (spots["post"] as Vector3)
	var tower: Vector3 = g.position + (spots["tower"] as Vector3)
	var works: Transform3D = Transform3D(Basis.IDENTITY, g.position) * (spots["works"] as Transform3D)
	var hub: Vector3 = works * Mills.WHEEL_HUB
	var hp := _post_hub(g)
	var post_hub: Vector3 = hp[0]
	var front: Vector3 = hp[1]
	var right := front.cross(Vector3.UP).normalized()
	# Overview: 30 degrees down onto the middle seed.
	var centre := Vector3(0.0, 5.0, -1.0)
	_look(centre + Vector3(0.0, sin(deg_to_rad(30.0)), cos(deg_to_rad(30.0))) * 50.0, centre)
	await _settle()
	await _save("overview")
	_look(Vector3(0.0, 40.0, 105.0), Vector3(0.0, 4.0, -2.0))
	await _settle()
	await _save("wide")
	# Pilot's eye: 2 m up, 6 m from the wheel, and past the post mill's trestle.
	var wz := works.basis.z
	var wx := works.basis.x
	_look(hub + wz * 6.0 - wx * 2.5 + Vector3(0, 2.0 - hub.y, 0), hub + wx * -1.0)
	await _settle()
	await _save("pilot_wheel")
	_look(post + right * 6.0 + front * 1.5 + Vector3(0, 2.0, 0), post + Vector3(0, 3.5, 0))
	await _settle()
	await _save("pilot_trestle")
	# Close: the post mill's hub and sails; the tower mill's cap.
	_look(post_hub + front * 6.5 + right * 3.5 + Vector3(0, 0.8, 0), post_hub - Vector3(0, 1.5, 0))
	await _settle()
	await _save("close_hub")
	var outward := signf(tower.x - g.position.x)
	_look(tower + Vector3(outward * 10.0, 4.0, -9.0), tower + Vector3(0, 8.0, 0))
	await _settle()
	await _save("close_tower")
	_look(works * Vector3(-9.0, 2.5, 7.0), works * Vector3(-3.0, 2.8, 0.5))
	await _settle()
	await _save("close_flume")
	# Movement: three frames 0.2 s apart, the post mill from in front and
	# the wheel at the same time.
	_look(post + front * 30.0 + right * 6.0 + Vector3(0, 7.0, 0), post + Vector3(0, 7.0, 0))
	await _settle()
	for i in 3:
		await _save("turn_%d" % i)
		await create_timer(0.2).timeout
	_look(hub + wz * 7.0 + wx * 1.0 + Vector3(0, 0.5, 0), hub)
	await _settle()
	for i in 3:
		await _save("wheel_turn_%d" % i)
		await create_timer(0.2).timeout
	quit()
