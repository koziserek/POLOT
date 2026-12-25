extends SceneTree
## Pictures of the 7" long-range quad (craft_longrange.gd) in a plain
## studio, to look the model over:
##   godot --path godot -s tools/preview_craft_longrange.gd -- --out=DIR [--night]
## A mid-grey floor with a 10 cm grid, a soft sky, a sun, a 50 mm box for
## scale. The model is put together as drone_model.gd will (`_assemble`,
## and the release as the header of craft_longrange.gd has it), standing
## where the sim stands it. Prints its measures against the sim's, then
## saves 1920x1080 stills and quits. `--night` darkens all but the lights.

const Model := preload("res://drone_model.gd")
const Craft := preload("res://craft_longrange.gd")
const Kit := preload("res://craft_kit.gd")

var out := "user://preview_longrange"
var night := false
var view: SubViewport
var eye: Camera3D
var model: Node3D
var floor_node: MeshInstance3D
var box: MeshInstance3D
var release: Node3D
var stance := 0.0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			out = arg.trim_prefix("--out=")
		elif arg == "--night":
			night = true
	DirAccess.make_dir_recursive_absolute(out)

	view = SubViewport.new()
	view.size = Vector2i(1920, 1080)
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.msaa_3d = Viewport.MSAA_4X
	view.own_world_3d = true
	view.positional_shadow_atlas_size = 2048
	root.add_child(view)
	_studio()

	# The sim's own measures of it.
	var drone: Node3D = ClassDB.instantiate("Drone")
	drone.set_airframe("longrange")
	var layout: PackedVector4Array = drone.get_rotor_layout()
	var prop_radius: float = drone.get_prop_radius()
	stance = drone.get_stance()
	var hook: Vector3 = drone.get_tow_hook()
	drone.free()

	model = Model.new()
	model.position.y = stance
	view.add_child(model)
	var made: Dictionary = Craft.build(layout, prop_radius, stance, hook)
	model._assemble(made, layout, prop_radius)
	# The release, as the integrator's lines put it in.
	release = Node3D.new()
	release.position = made["release_at"]
	release.set_meta("axis", made["release_axis"])
	release.set_meta("open", made["release_open"])
	model.add_child(release)
	var latch := MeshInstance3D.new()
	latch.mesh = made["release"]
	latch.material_override = Kit.paint_material()
	release.add_child(latch)

	# Measures.
	var body: ArrayMesh = made["body"]
	var arrays := body.surface_get_arrays(0)
	print("body: %d triangles, %d vertices" % [(arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3, (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()])
	for key: String in ["bell", "release"]:
		var m: ArrayMesh = made[key]
		var a := m.surface_get_arrays(0)
		print("%s: %d triangles, %d vertices" % [key, (a[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3, (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()])
	for p: ArrayMesh in made["props"]:
		var a := p.surface_get_arrays(0)
		print("prop: %d triangles, %d vertices" % [(a[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3, (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()])
	print("all: %d triangles" % made["triangles"])
	var draws := 0
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		draws += 1
	print("draw calls: %d" % draws)
	var extent := _extent()
	print("drawn: %.3f m wide, %.3f long, from %.3f to %.3f high (stands %.3f under the centre of mass)" % [extent.size.x, extent.size.z, extent.position.y, extent.end.y, -stance])
	print("sim: rotors at %s, prop radius %.4f m, span over the props %.3f m, hook %s" % [layout, prop_radius, 2.0 * (absf(layout[0].x) + prop_radius), hook])
	print("lowest drawn %.4f m, the sim's ground %.4f m: %s" % [extent.position.y, -stance, "ok" if absf(extent.position.y + stance) < 0.002 else "OFF"])
	print("camera at %s, tilted %.1f" % [model.camera_at, model.camera_tilt])

	var middle := Vector3(0.0, stance + 0.01, 0.0)
	var tag := "_night" if night else ""
	await _shot("34" + tag, middle + Vector3(-0.50, 0.36, -0.62), middle, 32.0)
	await _shot("rear34" + tag, middle + Vector3(0.55, 0.40, 0.60), middle, 32.0)
	if not night:
		await _shot("side", middle + Vector3(1.05, 0.06, 0.0), middle, 30.0)
		await _shot("front", middle + Vector3(0.0, 0.08, -1.05), middle, 30.0)
		await _shot("top", middle + Vector3(0.0, 1.25, 0.0005), middle, 30.0)
		await _shot("close_front", Vector3(-0.16, stance + 0.12, -0.30), Vector3(0.0, stance + 0.035, -0.06), 30.0)
		await _shot("close_rear", Vector3(0.20, stance + 0.17, 0.28), Vector3(0.0, stance + 0.05, 0.06), 32.0)
		await _shot("close_tail", Vector3(0.16, stance + 0.03, 0.30), Vector3(0.04, stance - 0.005, 0.07), 34.0)
		await _shot("close_motor", Vector3(0.20, stance + 0.10, -0.24), Vector3(0.111, stance + 0.0, -0.111), 26.0)
		# The propellers at rest and turning fast.
		model.update(PackedFloat32Array([1800.0, 1800.0, 1800.0, 1800.0]), 0.0123)
		await _shot("34_spinning", middle + Vector3(-0.50, 0.36, -0.62), middle, 32.0)
		model.update(PackedFloat32Array([0.0, 0.0, 0.0, 0.0]), 0.0)
		# Underneath, without the floor: the release shut and open.
		floor_node.visible = false
		box.visible = false
		await _shot("below", middle + Vector3(0.45, -0.75, -0.35), middle, 32.0)
		var near := Vector3(0.0, stance - 0.025, 0.0)
		await _shot("release_shut", near + Vector3(0.11, -0.03, 0.06), near, 30.0)
		release.basis = Basis(release.get_meta("axis"), float(release.get_meta("open")))
		await _shot("release_open", near + Vector3(0.11, -0.03, 0.06), near, 30.0)
		release.basis = Basis.IDENTITY
		floor_node.visible = true
		box.visible = true
		# Through its own camera: drawn (what a real camera sees of it) and
		# as the game shows it (only its shadow).
		eye.fov = 95.0
		eye.position = model.position + model.camera_at
		eye.rotation = Vector3(deg_to_rad(model.camera_tilt), 0.0, 0.0)
		await _frame("onboard_drawn")
		model.set_shadow_only(true)
		await _frame("onboard")
		model.set_shadow_only(false)
	quit()


## The box round everything drawn of the model, but the discs.
func _extent() -> AABB:
	var all := AABB()
	var first := true
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh is CylinderMesh and (mesh.mesh as CylinderMesh).height < 0.004:
			continue
		var there: Transform3D = model.global_transform.affine_inverse() * mesh.global_transform
		var part: AABB = there * mesh.get_aabb()
		all = part if first else all.merge(part)
		first = false
	return all


func _studio() -> void:
	var environment := Environment.new()
	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	if night:
		sky_material.sky_top_color = Color(0.01, 0.012, 0.02)
		sky_material.sky_horizon_color = Color(0.02, 0.022, 0.03)
		sky_material.ground_horizon_color = Color(0.02, 0.02, 0.025)
		sky_material.ground_bottom_color = Color(0.0, 0.0, 0.0)
	else:
		sky_material.sky_top_color = Color(0.55, 0.65, 0.80)
		sky_material.sky_horizon_color = Color(0.82, 0.84, 0.86)
		sky_material.ground_horizon_color = Color(0.6, 0.6, 0.6)
		sky_material.ground_bottom_color = Color(0.35, 0.35, 0.35)
	sky.sky_material = sky_material
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_energy = 0.04 if night else 1.0
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.ssao_enabled = true
	environment.glow_enabled = true
	var world := WorldEnvironment.new()
	world.environment = environment
	view.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55.0, -35.0, 0.0)
	sun.light_energy = 0.05 if night else 1.3
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 6.0
	view.add_child(sun)

	# The floor: mid grey, a line every 10 cm, a darker one every metre.
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
void fragment() {
	vec3 world = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 cell = abs(fract(world.xz / 0.1 + 0.5) - 0.5) / fwidth(world.xz / 0.1);
	float line = 1.0 - clamp(min(cell.x, cell.y) - 0.5, 0.0, 1.0);
	vec2 big = abs(fract(world.xz + 0.5) - 0.5) / fwidth(world.xz);
	float metre = 1.0 - clamp(min(big.x, big.y) - 1.0, 0.0, 1.0);
	ALBEDO = vec3(0.2) * (1.0 - 0.25 * line - 0.35 * metre);
	ROUGHNESS = 0.9;
}
"""
	var floor_material := ShaderMaterial.new()
	floor_material.shader = shader
	var plane := PlaneMesh.new()
	plane.size = Vector2(12.0, 12.0)
	floor_node = MeshInstance3D.new()
	floor_node.mesh = plane
	floor_node.material_override = floor_material
	view.add_child(floor_node)
	# A matchbox, 50 x 35 x 15 mm.
	var cube := BoxMesh.new()
	cube.size = Vector3(0.035, 0.015, 0.05)
	var cube_material := StandardMaterial3D.new()
	cube_material.albedo_color = Color(0.75, 0.55, 0.25)
	box = MeshInstance3D.new()
	box.mesh = cube
	box.material_override = cube_material
	box.position = Vector3(-0.26, 0.0075, 0.02)
	view.add_child(box)

	eye = Camera3D.new()
	eye.near = 0.005
	eye.far = 100.0
	view.add_child(eye)
	eye.current = true


func _shot(name: String, from: Vector3, to: Vector3, fov: float) -> void:
	eye.fov = fov
	eye.position = from
	var up := Vector3.UP if absf((to - from).normalized().y) < 0.99 else Vector3.FORWARD
	eye.look_at(to, up)
	await _frame(name)


func _frame(name: String) -> void:
	for i in 3:
		await RenderingServer.frame_post_draw
	var path := out.path_join("longrange_%s.png" % name)
	view.get_texture().get_image().save_png(path)
	print("saved ", path)
