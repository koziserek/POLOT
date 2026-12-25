extends SceneTree
## A studio preview of the drawn X8 (craft_x8.gd), put together as
## drone_model.gd would (its `_assemble`, the lower rotors' bells swapped for
## the mirrored ones as the integration lines in craft_x8.gd's header say):
## mid-grey ground with a 1 m grid, a soft sky and a sun, a 1.8 m pole and a
## 0.25 m box beside it, and still pictures. Prints the model's measures
## against the sim's.
##
##     godot --path godot --audio-driver Dummy -s tools/preview_craft_x8.gd -- --out=DIR [--night]
##
## Then it quits.

const X8 := preload("res://craft_x8.gd")
const Model := preload("res://drone_model.gd")
const Kit := preload("res://craft_kit.gd")

var _vp: SubViewport
var _cam: Camera3D
var _out := "user://preview_x8"
var _night := false
var _model: Node3D
var _made: Dictionary
var _layout: PackedVector4Array
var _stance := 0.0


func _initialize() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
		elif a == "--night":
			_night = true
	DirAccess.make_dir_recursive_absolute(_out)
	_build()
	_run.call_deferred()


func _build() -> void:
	_vp = SubViewport.new()
	_vp.size = Vector2i(1920, 1080)
	_vp.msaa_3d = Viewport.MSAA_4X
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_vp)
	var world := Node3D.new()
	_vp.add_child(world)
	_cam = Camera3D.new()
	_cam.near = 0.01
	_cam.far = 200.0
	world.add_child(_cam)

	var env := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 12.0
	if _night:
		sm.sky_top_color = Color(0.01, 0.015, 0.04)
		sm.sky_horizon_color = Color(0.03, 0.04, 0.08)
		sm.ground_horizon_color = Color(0.02, 0.025, 0.05)
		sm.ground_bottom_color = Color(0.0, 0.0, 0.01)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.1, 0.13, 0.25)
		env.ambient_light_energy = 0.3
		sun.light_color = Color(0.6, 0.7, 1.0)
		sun.light_energy = 0.12
		env.glow_enabled = true
	else:
		sm.sky_top_color = Color(0.42, 0.55, 0.75)
		sm.sky_horizon_color = Color(0.78, 0.82, 0.86)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.ambient_light_energy = 0.8
		sun.light_color = Color(1.0, 0.96, 0.9)
		sun.light_energy = 1.3
	sun.rotation_degrees = Vector3(-50.0, -140.0, 0.0)
	sky.sky_material = sm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)
	world.add_child(sun)

	# The ground with a 1 m grid.
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(60.0, 60.0)
	ground.mesh = plane
	var grid := ShaderMaterial.new()
	grid.shader = Shader.new()
	grid.shader.code = """
shader_type spatial;
varying vec3 w;
void vertex() { w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 g = abs(fract(w.xz + 0.5) - 0.5) / fwidth(w.xz);
	float line = 1.0 - clamp(min(g.x, g.y) - 0.5, 0.0, 1.0);
	ALBEDO = mix(vec3(0.20), vec3(0.08), line);
	ROUGHNESS = 0.9;
}
"""
	ground.material_override = grid
	world.add_child(ground)
	var plain := StandardMaterial3D.new()
	plain.albedo_color = Color(0.75, 0.73, 0.70)
	var pole := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.02
	pm.bottom_radius = 0.02
	pm.height = 1.8
	pole.mesh = pm
	pole.material_override = plain
	pole.position = Vector3(1.0, 0.9, 0.8)
	world.add_child(pole)
	var box := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE * 0.25
	box.mesh = bm
	var red := StandardMaterial3D.new()
	red.albedo_color = Color(0.75, 0.2, 0.12)
	box.material_override = red
	box.position = Vector3(0.95, 0.125, -0.15)
	world.add_child(box)

	# The craft, from the sim's own measures of it.
	var drone: Node3D = ClassDB.instantiate("Drone")
	drone.set_airframe("x8")
	_layout = drone.get_rotor_layout()
	var prop_radius: float = drone.get_prop_radius()
	_stance = drone.get_stance()
	var hook: Vector3 = drone.get_tow_hook()
	drone.free()
	var t0 := Time.get_ticks_msec()
	_made = X8.build(_layout, prop_radius, _stance, hook)
	print("X8 built in %d ms" % (Time.get_ticks_msec() - t0))
	_model = Model.new()
	_model.position.y = _stance
	world.add_child(_model)
	_model._assemble(_made, _layout, prop_radius)
	_made["prop_radius"] = prop_radius
	_made["sim_hook"] = hook
	for i in _layout.size():
		if _layout[i].y < 0.0:
			(_model._props[i].get_child(0) as MeshInstance3D).mesh = _made["bell_lower"]



## The model's measures against the sim's, printed.
func _measure() -> void:
	var prop_radius: float = _made["prop_radius"]
	var hook: Vector3 = _made["sim_hook"]
	var body: ArrayMesh = _made["body"]
	print("X8 triangles: body %d (vertices %d), bell %d, prop %d, all %d; draw calls %d" % [
		_made["body_triangles"], _made["body_vertices"], _made["bell_triangles"], _made["prop_triangles"], _made["triangles"], 1 + 3 * _layout.size()])
	var aabb := _extent(_model)
	print("X8 drawn: width %.3f m (x %.3f..%.3f), length %.3f m (z %.3f..%.3f), lowest %.3f m (sim stands it %.3f), top %.3f m" % [
		aabb.size.x, aabb.position.x, aabb.end.x, aabb.size.z, aabb.position.z, aabb.end.z, aabb.position.y, -_stance, aabb.end.y])
	var body_box := body.get_aabb()
	print("X8 body: lowest %.4f m, x %.3f..%.3f" % [body_box.position.y, body_box.position.x, body_box.end.x])
	var prop_box: AABB = (_made["props"][0] as ArrayMesh).get_aabb()
	print("X8 prop radius drawn %.4f m, sim %.4f m" % [maxf(prop_box.end.x, -prop_box.position.x), prop_radius])
	for i in _layout.size():
		print("X8 rotor %d at (%.3f, %.3f, %.3f) turning %s" % [i, _layout[i].x, _layout[i].y, _layout[i].z, "cw" if _layout[i].w > 0.0 else "ccw"])
	print("X8 tow hook sim %s, drawn %s; camera at %s tilt %.1f" % [hook, _made["tow_hook"], _made["camera_at"], _made["camera_tilt"]])
	# Nothing of the body in the props' discs: sample its vertices.
	var faces := body.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array
	var inside := 0
	for v in faces:
		for r in _layout:
			if absf(v.y - r.y) < 0.012 and Vector2(v.x - r.x, v.z - r.z).length() < prop_radius + 0.003 and Vector2(v.x - r.x, v.z - r.z).length() > 0.034:
				inside += 1
	print("X8 body vertices inside a prop's sweep (outside its motor): %d" % inside)


func _extent(model: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh is CylinderMesh:
			continue
		var there: Transform3D = model.global_transform.affine_inverse() * mesh.global_transform
		var part: AABB = there * mesh.get_aabb()
		box = part if first else box.merge(part)
		first = false
	return box


func _shot(name: String, from: Vector3, to: Vector3, fov := 40.0, frames := 4) -> void:
	_cam.fov = fov
	_cam.position = from
	_cam.look_at(to, Vector3.UP if absf((to - from).normalized().y) < 0.99 else Vector3.FORWARD)
	for i in frames:
		await process_frame
	var path := "%s/x8_%s%s.png" % [_out, name, "_night" if _night else ""]
	_vp.get_texture().get_image().save_png(path)
	print("X8 saved ", path)


func _spin(speed: float) -> void:
	var speeds := PackedFloat32Array()
	speeds.resize(_layout.size())
	speeds.fill(speed)
	_model.update(speeds, 0.0123)


func _run() -> void:
	_measure()
	var middle := Vector3(0.0, _stance - 0.05, 0.0)
	_cam.position = Vector3(-1.6, 1.1, -2.0)
	_cam.look_at(middle)
	for i in 20:
		await process_frame
	await _shot("34", Vector3(-1.15, 0.85, -1.45), middle)
	if not _night:
		await _shot("rear34", Vector3(1.2, 0.85, 1.45), middle)
		await _shot("side", Vector3(3.2, _stance + 0.05, 0.0), middle, 22.0)
		await _shot("front", Vector3(0.0, _stance + 0.1, -3.2), middle, 22.0)
		await _shot("top", Vector3(0.0, 3.4, 0.0), Vector3(0.0, 0.0, 0.0), 22.0)
		await _shot("below", Vector3(-0.7, -1.1, -0.6), Vector3(0.0, _stance - 0.1, 0.0), 45.0)
		await _shot("close_mount", Vector3(0.66, _stance + 0.14, -0.62), Vector3(0.3, _stance, -0.3), 30.0)
		await _shot("close_frame", Vector3(-0.45, _stance + 0.42, -0.6), Vector3(0.0, _stance + 0.02, -0.05), 35.0)
		await _shot("close_under", Vector3(0.55, _stance - 0.28, -0.75), Vector3(0.0, _stance - 0.14, -0.1), 35.0)
		await _shot("close_hook", Vector3(0.28, 0.08, 0.22), Vector3(0.0, _stance - 0.14, 0.0), 30.0)
	# The pilot's view, through the camera at its default tilt.
	_cam.fov = 95.0
	_cam.position = _model.position + (_made["camera_at"] as Vector3)
	_cam.rotation_degrees = Vector3(float(_made["camera_tilt"]), 0.0, 0.0)
	for i in 4:
		await process_frame
	_vp.get_texture().get_image().save_png("%s/x8_onboard%s.png" % [_out, "_night" if _night else ""])
	print("X8 saved onboard")
	if not _night:
		# The props at speed, as the game blurs them.
		_spin(700.0)
		await _shot("34_spinning", Vector3(-1.15, 0.85, -1.45), middle)
		await _shot("close_mount_spinning", Vector3(0.66, _stance + 0.14, -0.62), Vector3(0.3, _stance, -0.3), 30.0)
	quit()
