extends RefCounted
## A map made ready to be drawn from far above, for the pictures of it that
## are maps: the tiles (scripts/qgc/overhead.gd) and the minimap's pictures
## (tools/minimap_pictures.gd).
##
## From a kilometre and more up nothing would show its detail, and much
## would not be drawn at all. A map leaves things out with distance in
## three ways, and each is undone here:
## - Godot's own ranges (`visibility_range_*`): what stands in for a thing
##   far away is hidden, and the thing itself is drawn whatever the distance;
## - the dithered fade of dither_fade.gd (the bought kits' houses and small
##   things, Citadel v2's props): its instance numbers are cleared;
## - the plants' levels (shaders/veg_lod.gdshaderinc: `fade_in`, `fade_out`
##   and the two for shadows): a level that comes in at a distance is
##   hidden, and the nearest never goes out.
## The terrain (Terrain3D), which follows a camera, is given this one.

const FOREVER := Vector2(1.0e9, 2.0e9)


## Every node of `map`, itself first.
static func everything(node: Node, out: Array) -> void:
	out.append(node)
	for child in node.get_children():
		everything(child, out)


## Make `map` show all it has at full detail to `camera`; `no_haze` takes
## the haze out of the air too.
static func show_whole(map: Node, camera: Camera3D, no_haze := false) -> void:
	var all: Array = []
	everything(map, all)
	var seen := {}
	for node in all:
		if no_haze and node is WorldEnvironment and node.environment != null:
			node.environment.fog_enabled = false
			node.environment.volumetric_fog_enabled = false
		if node.has_method("set_camera") and node.get_class() == "Terrain3D":
			node.call("set_camera", camera)
		if not node is GeometryInstance3D:
			continue
		var thing := node as GeometryInstance3D
		if thing.visibility_range_begin > 0.0 or _comes_in_far(thing, seen):
			thing.visible = false
		thing.visibility_range_end = 0.0
		thing.visibility_range_begin = 0.0
		thing.lod_bias = 8.0
		if thing.get_instance_shader_parameter("dither_at") != null:
			thing.set_instance_shader_parameter("dither_at", Vector4.ZERO)


## Whether `thing` is a plant's level for the distance. Its nearest level is
## told never to go out (`seen`: the materials already dealt with).
static func _comes_in_far(thing: GeometryInstance3D, seen: Dictionary) -> bool:
	var far := false
	for material in _materials(thing):
		var shaded := material as ShaderMaterial
		if shaded == null or shaded.shader == null:
			continue
		var comes: Variant = shaded.get_shader_parameter("fade_in")
		if not comes is Vector2:
			if not seen.has(shaded):
				seen[shaded] = _has(shaded.shader, "fade_out")
			if not seen[shaded]:
				continue
			# (The level's own numbers were never set: the nearest.)
			comes = Vector2(-2.0, -1.0)
		if (comes as Vector2).y > 0.0:
			far = true
		else:
			shaded.set_shader_parameter("fade_out", FOREVER)
			shaded.set_shader_parameter("shadow_in", Vector2(-2.0, -1.0))
			shaded.set_shader_parameter("shadow_out", FOREVER)
	return far


## Take every cast shadow out of `map`: a map shows what stands where, and
## a shadow lies over what is beside it and tells the hour instead.
static func no_shadows(map: Node) -> void:
	for node in map.find_children("*", "Light3D", true, false):
		(node as Light3D).shadow_enabled = false


static func _has(shader: Shader, uniform: String) -> bool:
	for entry: Dictionary in shader.get_shader_uniform_list():
		if entry["name"] == uniform:
			return true
	return false


static func _materials(thing: GeometryInstance3D) -> Array:
	var found: Array = [thing.material_override]
	var mesh: Mesh = null
	if thing is MeshInstance3D:
		mesh = (thing as MeshInstance3D).mesh
		for surface in (thing as MeshInstance3D).get_surface_override_material_count():
			found.append((thing as MeshInstance3D).get_surface_override_material(surface))
	elif thing is MultiMeshInstance3D and (thing as MultiMeshInstance3D).multimesh != null:
		mesh = (thing as MultiMeshInstance3D).multimesh.mesh
	if mesh != null:
		for surface in mesh.get_surface_count():
			found.append(mesh.surface_get_material(surface))
	return found
