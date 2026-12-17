extends SceneTree
## Bakes the citadel as `citadel.tscn` builds it into a fixed scene,
## `maps/citadel_v2.tscn`, with its meshes in `maps/citadel_v2/`:
##
##   godot --path godot -s tools/bake_citadel_v2.gd [-- --no-kits]
##
## (not headless: the bought packs' textures are read back from the
## graphics card as they were imported.)
##
## The city is built with the bought kits (they must be installed in
## godot/fab_assets; `--no-kits` bakes the city without them), every node
## it makes is kept, owned by the scene, and every mesh, multimesh, material
## and generated texture is saved once as a file of its own, so the scene
## stays small and editable. Whatever comes from the bought packs (their
## meshes, materials, shaders, and their textures as imported) is copied
## into `maps/citadel_v2/fab/`, which is not in the repository; the rest,
## the kit pieces' places included, is.
## Hidden stand-ins of the greybox that nothing reads at run time are left
## out. Then the race tracks are laid out on it as main.gd would lay them
## out (every variant of tracks.gd in every gate size; the gate style does
## not move a gate, nor does the craft) and stored under "Courses", with the
## map's own lap.
##
## Running it again replaces the scene and the folder: edits made to
## citadel_v2.tscn in the editor are then lost.

const OUT_SCENE := "res://maps/citadel_v2.tscn"
const OUT_DIR := "res://maps/citadel_v2/"
const V2_SCRIPT := "res://maps/citadel_v2.gd"
## A part of the city with more nodes than this is a scene of its own.
const AREA_NODES := 150
## Where copies of what the bought packs give (meshes, materials, shaders,
## textures) go: kept out of the repository (.gitignore), as the packs are,
## and shipped in a release build (scripts/build-release.sh).
const FAB_DIR := "res://maps/citadel_v2/fab/"
const FAB_SOURCES := ["res://fab_assets/", "res://.godotfab/"]

var Tracks: GDScript
var _saved := {}
var _count := {"mesh": 0, "multimesh": 0, "material": 0, "texture": 0}
var _names := {}


func _initialize() -> void:
	# The kit pieces are baked as the kits place them; kit_lod.gd sets up
	# their drawing by distance when v2 loads.
	OS.set_environment("POLOT_NO_KIT_LOD", "1")
	if "--no-kits" in OS.get_cmdline_user_args():
		OS.set_environment("POLOT_NO_KITS", "1")
	elif not load("res://maps/citadel_kits.gd").available():
		push_error("bake: the bought kits are not installed (godot/fab_assets): bake with -- --no-kits for the city without them")
		quit(1)
		return
	Tracks = load("res://maps/tracks.gd")
	var t0 := Time.get_ticks_msec()
	var map: Node3D = load("res://maps/citadel.tscn").instantiate()
	root.add_child(map)
	for i in 5:
		await process_frame
	print("bake: city built in %.1f s" % [(Time.get_ticks_msec() - t0) / 1000.0])
	var courses := _lay_courses(map)
	_strip(map)
	_clear_dir(OUT_DIR)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	# The new root, with the map's children moved under it.
	var v2 := Node3D.new()
	v2.name = "CitadelV2"
	v2.set_script(load(V2_SCRIPT))
	for child in map.get_children():
		child.owner = null
		map.remove_child(child)
		v2.add_child(child)
	v2.add_child(courses)
	root.add_child(v2)
	map.queue_free()
	_own(v2, v2)
	_solids_as_meshes(v2)
	# What comes from the bought packs is copied into FAB_DIR first, which is
	# not in the repository; everything else refers to it there.
	_clear_dir(FAB_DIR)
	for node in v2.find_children("*", "", true, false):
		_relocate_props(node)
	print("bake: %d resources of the bought packs copied to %s" % [_fab_count, FAB_DIR])
	# Its mark: the start screen offers v2 only where the copies are there.
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(FAB_DIR))
	ResourceSaver.save(Resource.new(), FAB_DIR + "present.tres")
	# Materials and generated textures first, as files of their own: shared
	# by everything that uses them.
	for node in v2.find_children("*", "", true, false):
		_save_materials_of(node)
	# The bulky areas (hundreds of nodes: trees, street clutter, the small
	# things on the houses, the outer wall) become scenes of their own,
	# their meshes inside them, instanced here. Open one in the editor to
	# change it, or use "Editable Children" on it here.
	var areas: Array[Node] = []
	var candidates: Array[Node] = []
	for top in v2.get_children():
		if top.name == "Dressing":
			candidates.append_array(top.get_children())
		elif top.name != "Courses" and top.name != "Model":
			candidates.append(top)
	for node in candidates:
		if node.find_children("*", "", true, false).size() > AREA_NODES:
			areas.append(node)
	for area in areas:
		_save_area(area, v2)
	for node in v2.find_children("*", "", true, false):
		if node.owner == v2:
			_save_meshes_of(node)
	var packed := PackedScene.new()
	var err := packed.pack(v2)
	if err != OK:
		push_error("bake: pack failed: %d" % err)
		quit(1)
		return
	err = ResourceSaver.save(packed, OUT_SCENE)
	print("bake: %s saved (%s): %d nodes, %s" % [OUT_SCENE, error_string(err), v2.find_children("*", "", true, false).size() + 1, _count])
	quit(0 if err == OK else 1)


## Every track of tracks.gd on the map in every gate size, and the map's own
## lap, as markers under a "Courses" node.
func _lay_courses(map: Node3D) -> Node3D:
	var courses := Node3D.new()
	courses.name = "Courses"
	var classic := Node3D.new()
	classic.name = "classic"
	courses.add_child(classic)
	var layout: Array = map.call("course_layout")
	for i in layout.size():
		var marker := Marker3D.new()
		marker.name = "Gate_%02d" % i
		marker.position = layout[i][1]
		marker.rotation.y = atan2((layout[i][2] as Vector2).x, (layout[i][2] as Vector2).y)
		marker.set_meta("kind", layout[i][0])
		classic.add_child(marker)
	var drone: Node = ClassDB.instantiate("Drone")
	_add_colliders(drone, map)
	var spawns: Array[Node3D] = []
	var extra := map.find_children("Spawn_*", "Node3D", true, false)
	extra.sort_custom(func(a: Node, b: Node) -> bool: return String(a.name) < String(b.name))
	var spawn := map.find_child("Spawn", true, false) as Node3D
	if spawn:
		spawns.append(spawn)
	for node in extra:
		spawns.append(node as Node3D)
	for v in Tracks.VARIANTS.size():
		for size_id: String in Tracks.GATE_SIZES:
			var t0 := Time.get_ticks_msec()
			var course: Node3D = Tracks.build(map, drone, v, size_id, "realistic", spawns)
			var id: String = Tracks.VARIANTS[v]["id"]
			if course == null:
				print("bake: no room for %s %s" % [id, size_id])
				continue
			var stored := Node3D.new()
			stored.name = "%s_%s" % [id, size_id]
			stored.set_meta("track_spawn", course.get_meta("track_spawn"))
			var n := 0
			for piece: Node3D in course.get_children():
				var marker := Marker3D.new()
				marker.name = "Gate_%02d" % n
				marker.transform = piece.global_transform
				marker.set_meta("lift", piece.get_meta("track_lift", 0.0))
				marker.set_meta("dive", piece.get_meta("track_dive", false))
				stored.add_child(marker)
				n += 1
			courses.add_child(stored)
			print("bake: %s %s: %d gates (%d ms)" % [id, size_id, n, Time.get_ticks_msec() - t0])
			course.get_parent().remove_child(course)
			course.free()
	drone.free()
	return courses


## main.gd's `_add_colliders`.
func _add_colliders(drone: Node, node: Node, texture := 1.0) -> void:
	if node.has_meta("ground_plane"):
		drone.add_ground_collider(node.get_meta("ground_plane"))
	if node.has_meta("water_level"):
		drone.add_water_level(node.get_meta("water_level"))
	if node.is_in_group("water") and node is MeshInstance3D and node.mesh:
		drone.add_water_surface(node.mesh.get_faces(), node.global_transform)
	if node.is_in_group("no_collision"):
		return
	if node.get_meta("surface", "") == "plain":
		texture = 0.2
	drone.set_surface_texture(texture)
	if node is Node3D:
		var xf: Transform3D = node.global_transform
		if node.has_meta("collision_faces"):
			drone.add_mesh_collider(node.get_meta("collision_faces"), xf)
		elif node is MeshInstance3D and node.mesh:
			if node.mesh is BoxMesh:
				drone.add_box_collider(xf.orthonormalized(), node.mesh.size * xf.basis.get_scale())
			else:
				drone.add_mesh_collider(node.mesh.get_faces(), xf)
	for child in node.get_children():
		_add_colliders(drone, child, texture)


## Drop the scripts that built things (what is left of them at run time is
## in citadel_v2.gd) and the hidden stand-ins nobody reads; keep only the
## metadata the game reads.
func _strip(map: Node3D) -> void:
	for node in map.find_children("*", "", true, false):
		if node.get_script() != null:
			node.set_script(null)
	for node in map.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if not mi.visible and mi.is_in_group("no_collision") and mi.get_child_count() == 0:
			mi.get_parent().remove_child(mi)
			mi.free()
	# The streamed ground cover is made near the camera at run time; the
	# empty holder is not wanted.
	for node in map.find_children("Cover", "Node3D", true, false):
		if node.get_child_count() == 0:
			node.get_parent().remove_child(node)
			node.free()
	for key in map.get_meta_list():
		if key not in ["view_distance", "skies", "cloud_shadows", "light_level", "no_cover"]:
			map.remove_meta(key)
	# The model came from the greybox file: it is the scene's own now.
	var model := map.get_node("Model")
	model.scene_file_path = ""


## Everything under `node` owned by `owner`; groups kept with the scene.
func _own(node: Node, owner: Node) -> void:
	for child in node.get_children():
		if String(child.name).begins_with("@"):
			# Nameless: named by its kind, for whoever edits the scene.
			child.name = child.get_class() + "_" + str(child.get_index())
		child.owner = owner
		child.scene_file_path = ""
		for group in child.get_groups():
			if not String(group).begins_with("_"):
				child.remove_from_group(group)
				child.add_to_group(group, true)
		_own(child, owner)


var _fab := {}
var _fab_count := 0


static func _from_fab(path: String) -> bool:
	for source: String in FAB_SOURCES:
		if path.begins_with(source):
			return true
	return false


## Every resource a node holds, passed through `_relocate`.
func _relocate_props(obj: Object) -> void:
	if obj is Mesh and not obj is PrimitiveMesh:
		for s in (obj as Mesh).get_surface_count():
			var mat := (obj as Mesh).surface_get_material(s)
			var got := _relocate(mat)
			if got[0] != mat:
				(obj as ArrayMesh).surface_set_material(s, got[0])
	for prop in obj.get_property_list():
		if prop["usage"] & PROPERTY_USAGE_STORAGE and prop["type"] == TYPE_OBJECT:
			var value: Variant = obj.get(prop["name"])
			if value is Resource:
				var got := _relocate(value)
				if got[0] != value:
					obj.set(prop["name"], got[0])


## [the resource to use, whether it holds anything of the bought packs].
## What does is saved under FAB_DIR (what it holds first, so that it refers
## to the copies there); imported textures are copied as they were imported.
func _relocate(res: Resource) -> Array:
	if res == null or res is Script:
		return [res, false]
	var id := res.get_instance_id()
	if _fab.has(id):
		return _fab[id]
	_fab[id] = [res, false]
	var path := res.resource_path
	var tainted := _from_fab(path)
	_relocate_props_tracked(res)
	tainted = tainted or _fab_tainted_children
	_fab_tainted_children = false
	var out: Resource = res
	if tainted:
		var file := path.get_slice("::", 0)
		var stem := file.trim_prefix("res://fab_assets/").trim_prefix("res://.godotfab/").get_basename().replace("/", "_").validate_filename()
		if path.contains("::"):
			stem += "_" + path.get_slice("::", 1).validate_filename()
		if stem == "":
			stem = "%s_%d" % [res.get_class(), _fab_count]
		if res is CompressedTexture2D:
			# An imported texture: its picture as imported (compressed for the
			# graphics card, with its mipmaps), as a texture of its own. Read
			# back from the graphics card: the bake must run with a renderer.
			var image := (res as CompressedTexture2D).get_image()
			if image == null or image.is_empty():
				push_error("bake: no picture for %s: run the bake with a renderer, not --headless" % path)
			else:
				var copy := ImageTexture.create_from_image(image)
				var to := FAB_DIR + "textures/" + stem + ".res"
				DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(to.get_base_dir()))
				var err := ResourceSaver.save(copy, to, ResourceSaver.FLAG_COMPRESS)
				if err != OK:
					push_error("bake: could not save %s: %s" % [to, error_string(err)])
				copy.take_over_path(to)
				out = copy
				_fab_count += 1
		elif res is Mesh or res is Material or res is Shader or res is Texture or (path != "" and not path.contains("::")):
			var ext := ".tres" if res is Shader or res is Material else ".res"
			var to := FAB_DIR + res.get_class().to_lower() + "/" + stem + ext
			var k := 1
			while FileAccess.file_exists(to):
				k += 1
				to = FAB_DIR + res.get_class().to_lower() + "/" + stem + "_%d" % k + ext
			DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(to.get_base_dir()))
			res.resource_path = ""
			var err := ResourceSaver.save(res, to, ResourceSaver.FLAG_COMPRESS)
			if err != OK:
				push_error("bake: could not save %s: %s" % [to, error_string(err)])
			res.take_over_path(to)
			_fab_count += 1
	_fab[id] = [out, tainted]
	return _fab[id]


var _fab_tainted_children := false


func _relocate_props_tracked(res: Resource) -> void:
	var any := false
	if res is Mesh and not res is PrimitiveMesh:
		for s in (res as Mesh).get_surface_count():
			var mat := (res as Mesh).surface_get_material(s)
			var got := _relocate(mat)
			any = any or got[1]
			if got[0] != mat:
				(res as ArrayMesh).surface_set_material(s, got[0])
	for prop in res.get_property_list():
		if prop["usage"] & PROPERTY_USAGE_STORAGE and prop["type"] == TYPE_OBJECT:
			var value: Variant = res.get(prop["name"])
			if value is Resource:
				var got := _relocate(value)
				any = any or got[1]
				if got[0] != value:
					res.set(prop["name"], got[0])
	_fab_tainted_children = any


func _clear_dir(dir: String) -> void:
	var path := ProjectSettings.globalize_path(dir)
	if not DirAccess.dir_exists_absolute(path):
		return
	for sub in DirAccess.get_directories_at(path):
		_clear_dir(dir.path_join(sub))
		DirAccess.remove_absolute(path.path_join(sub))
	for file in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file))


## A file name for a resource used by `node`, unique, by where it is.
func _name_for(node: Node, kind: String) -> String:
	var parts := []
	var n := node
	while n != null and n.owner != null:
		parts.push_front(String(n.name).validate_filename().replace(" ", "_"))
		n = n.get_parent()
	var area := "misc"
	if parts.size() > 1:
		area = ("model/" + parts[1]) if parts[0] == "Model" else String(parts[0])
	area = area.to_lower()
	var base: String = parts[-1] if not parts.is_empty() else kind
	var name := "%s/%s_%s" % [area, base, kind]
	var k := 1
	var unique := name
	while _names.has(unique):
		k += 1
		unique = "%s_%d" % [name, k]
	_names[unique] = true
	return unique


## Save `res` (and what it holds) once, under the name; returns it.
func _save(res: Resource, name: String, ext: String, kind: String) -> void:
	if res == null or _saved.has(res) or (res.resource_path != "" and not res.resource_path.contains("::")):
		return
	_saved[res] = true
	var path := OUT_DIR + name + ext
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	res.resource_path = ""
	var err := ResourceSaver.save(res, path, ResourceSaver.FLAG_COMPRESS)
	if err != OK:
		push_error("bake: could not save %s: %s" % [path, error_string(err)])
		return
	res.take_over_path(path)
	_count[kind] += 1


func _save_material(mat: Material, node: Node) -> void:
	if mat == null or _saved.has(mat):
		return
	if mat is ShaderMaterial:
		for uniform: Dictionary in (mat as ShaderMaterial).shader.get_shader_uniform_list(true):
			var value: Variant = (mat as ShaderMaterial).get_shader_parameter(uniform["name"])
			if value is Texture2D and (value as Texture2D).resource_path == "":
				_save(value, "materials/%s_%d" % [String(uniform["name"]), _count["texture"]], ".tres", "texture")
	_save(mat, "materials/" + _name_for(node, "material").get_file(), ".tres", "material")


func _save_mesh(mesh: Mesh, node: Node) -> void:
	if mesh == null or _saved.has(mesh):
		return
	for s in mesh.get_surface_count():
		_save_material(mesh.surface_get_material(s), node)
	_save(mesh, _name_for(node, "mesh"), ".res", "mesh")


func _save_materials_of(node: Node) -> void:
	if node is GeometryInstance3D:
		_save_material((node as GeometryInstance3D).material_override, node)
	var mesh: Mesh = null
	if node is MeshInstance3D:
		mesh = (node as MeshInstance3D).mesh
	elif node is MultiMeshInstance3D and (node as MultiMeshInstance3D).multimesh:
		mesh = (node as MultiMeshInstance3D).multimesh.mesh
	if mesh:
		for s in mesh.get_surface_count():
			_save_material(mesh.surface_get_material(s), node)
	if node is WorldEnvironment:
		var env := (node as WorldEnvironment).environment
		if env and env.sky:
			_save_material(env.sky.sky_material, node)


func _save_meshes_of(node: Node) -> void:
	if node is MeshInstance3D:
		_save_mesh((node as MeshInstance3D).mesh, node)
	elif node is MultiMeshInstance3D and (node as MultiMeshInstance3D).multimesh:
		var mm := (node as MultiMeshInstance3D).multimesh
		_save_mesh(mm.mesh, node)
		_save(mm, _name_for(node, "multimesh"), ".res", "multimesh")


## `area` and everything under it as a scene of its own, instanced in `top`.
func _save_area(area: Node, top: Node) -> void:
	for node in area.find_children("*", "", true, false):
		node.owner = area
	var packed := PackedScene.new()
	packed.pack(area)
	var path := OUT_DIR + "areas/" + String(area.name).validate_filename() + ".scn"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var err := ResourceSaver.save(packed, path, ResourceSaver.FLAG_COMPRESS)
	if err != OK:
		push_error("bake: could not save %s: %s" % [path, error_string(err)])
	area.scene_file_path = path
	area.owner = top
	_count["area"] = _count.get("area", 0) + 1


## The triangles a node collides with when they are not its mesh's
## (metadata `collision_faces`, see main.gd) become a hidden mesh under it:
## a mesh is saved as a file, a long list of numbers in the scene is not.
func _solids_as_meshes(top: Node) -> void:
	for node in top.find_children("*", "", true, false):
		if not node.has_meta("collision_faces") or not node is Node3D:
			continue
		var faces: PackedVector3Array = node.get_meta("collision_faces")
		var holder := node as Node3D
		if node is MeshInstance3D:
			# Its own mesh is not to be hit, only the faces: they go beside it
			# and it is taken out of the drone's world.
			if node.get_child_count() > 0:
				push_warning("bake: %s keeps its collision_faces" % node.get_path())
				continue
			node.add_to_group("no_collision", true)
			holder = Node3D.new()
			holder.name = String(node.name) + "_solid"
			holder.transform = (node as Node3D).transform
			node.get_parent().add_child(holder)
			holder.owner = top
		node.remove_meta("collision_faces")
		if faces.is_empty():
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = faces
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var solid := MeshInstance3D.new()
		solid.name = "Solid"
		solid.mesh = mesh
		solid.visible = false
		holder.add_child(solid)
		solid.owner = top
