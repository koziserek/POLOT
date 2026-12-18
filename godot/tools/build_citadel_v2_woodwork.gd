extends SceneTree
## Builds Citadel v2's woodwork (maps/citadel_v2_woodwork.gd: signposts and
## notice boards, market stalls, balconies on the towers of the outer wall,
## bunk beds in their top rooms, ladders and hoists for the hanging gardens)
## from v2 as it stands, and saves it as `maps/citadel_v2/areas/Woodwork.scn`,
## instanced in citadel_v2.tscn as "Dressing/Woodwork" (added there the first
## time). Running it again replaces that scene, and with it any change made
## to it in the editor.
##
##   godot --path godot -s tools/build_citadel_v2_woodwork.gd [-- --dry-run] [--list]
##
## The two kits' signposts are not among the pieces the bake copied into
## `maps/citadel_v2/fab/`: the first run copies them there from
## `godot/fab_assets` as the bake does (that folder is not in the repository,
## nor is fab_assets), reading their textures back from the graphics card,
## so it needs a renderer (not --headless). Once they are there it runs
## --headless too. `--dry-run` builds it all and says what it made, writing
## nothing; `--list` says where each thing stands.

const SCENE := "res://maps/citadel_v2.tscn"
const OUT := "res://maps/citadel_v2/areas/Woodwork.scn"
const FAB_DIR := "res://maps/citadel_v2/fab/"
## Pieces of the bought kits used here that v2's bake did not copy: the
## name the woodwork knows them by -> where they are in the kits.
const NEW_PIECES := {
	"medieval_village_kit_glTF_Signpost": "res://fab_assets/medieval_village_kit/glTF/Signpost",
	"gothic_city_kit_glTF_Signpost": "res://fab_assets/gothic_city_kit/glTF/Signpost",
}

var _copied := {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# Should a script error stop this half way, do not wait for ever.
	create_timer(1800.0).timeout.connect(func() -> void:
		push_error("woodwork: stopped, not finished in time")
		quit(2))
	var dry := "--dry-run" in OS.get_cmdline_user_args()
	var t0 := Time.get_ticks_msec()
	var map: Node3D = (load(SCENE) as PackedScene).instantiate()
	# Nothing of v2's own script (kit_lod.gd and the rest): the scene as saved.
	map.set_script(null)
	root.add_child(map)
	await process_frame
	var old := map.get_node_or_null("Dressing/Woodwork")
	if old:
		old.get_parent().remove_child(old)
		old.free()
	var drone: Object = ClassDB.instantiate("Drone")
	_add_colliders(drone, map)
	var pieces := {}
	for key: String in NEW_PIECES:
		var mesh := _fab_piece(NEW_PIECES[key], dry)
		if mesh:
			pieces[key] = mesh
		else:
			push_warning("woodwork: no %s; drawn signposts instead" % key)
	print("woodwork: v2 read in %.1f s" % [(Time.get_ticks_msec() - t0) / 1000.0])
	var builder: RefCounted = load("res://maps/citadel_v2_woodwork.gd").new()
	var woodwork: Node3D = builder.build(map, drone, pieces)
	var counts: Dictionary = builder.get("counts")
	var keys := counts.keys()
	keys.sort()
	for key in keys:
		print("woodwork: %-40s %d" % [key, counts[key]])
	if "--list" in OS.get_cmdline_user_args():
		for entry: Array in builder.get("placed"):
			var at: Transform3D = entry[1]
			print("woodwork: at (%.1f, %.1f, %.1f) facing (%.2f, %.2f): %s" % [at.origin.x, at.origin.y, at.origin.z, at.basis.z.x, at.basis.z.z, entry[0]])
	var kit := woodwork.get_node("Kit")
	var instances := 0
	for mmi: MultiMeshInstance3D in kit.get_children():
		instances += mmi.multimesh.instance_count
	print("woodwork: %d kit pieces in %d multimeshes, %d drawn things, %d solid triangles; built in %.1f s" % [
			instances, kit.get_child_count(), _drawn(woodwork), (builder.get("solid") as PackedVector3Array).size() / 3,
			(Time.get_ticks_msec() - t0) / 1000.0])
	drone.free()
	if dry:
		woodwork.free()
		quit(0)
		return
	var err := _save(woodwork)
	print("woodwork: %s saved (%s)" % [OUT, error_string(err)])
	woodwork.free()
	if err == OK:
		err = _wire_in()
	quit(0 if err == OK else 1)


func _drawn(node: Node) -> int:
	var count := 0
	for mmi in node.find_children("Things*", "Node3D", false, false):
		for child: MultiMeshInstance3D in mmi.get_children():
			count += child.multimesh.instance_count
	return count


## The mesh of the kit piece `source` (its path without .gltf) as copied
## into FAB_DIR, copied there now if it is not yet.
func _fab_piece(source: String, dry: bool) -> Mesh:
	var stem := source.trim_prefix("res://fab_assets/").replace("/", "_") + "_ArrayMesh_"
	var dir := FAB_DIR + "arraymesh/"
	for file in DirAccess.get_files_at(dir):
		if file.begins_with(stem) and file.ends_with(".res"):
			var found := load(dir + file) as Mesh
			if found != null and found.get_surface_count() > 0 and found.surface_get_material(0) != null:
				return found
	if not ResourceLoader.exists(source + ".gltf"):
		return null
	if dry:
		print("woodwork: %s would be copied into %s" % [source, FAB_DIR])
		return null
	# Made as the kits' pieces are made for the citadel (citadel_kits.gd).
	var kits: RefCounted = load("res://maps/citadel_kits.gd").new(null)
	var mesh: Mesh = kits.call("_mesh", source)
	if mesh == null:
		return null
	var copy: Mesh = _relocate(mesh)[0]
	print("woodwork: %s copied to %s" % [source, copy.resource_path])
	return copy


## As tools/bake_citadel_v2.gd's: [the resource to use, whether it holds
## anything of the bought packs]. What does is saved under FAB_DIR (what it
## holds first); a texture is copied as it was imported, read back from the
## graphics card. What an earlier run (or the bake) copied is used again.
func _relocate(res: Resource) -> Array:
	if res == null or res is Script:
		return [res, false]
	if _copied.has(res):
		return _copied[res]
	_copied[res] = [res, false]
	var path := res.resource_path
	if path.begins_with(FAB_DIR):
		return _copied[res]
	var tainted := path.begins_with("res://fab_assets/") or path.begins_with("res://.godotfab/")
	if res is Mesh and not res is PrimitiveMesh:
		for s in (res as Mesh).get_surface_count():
			var material := (res as Mesh).surface_get_material(s)
			var got := _relocate(material)
			tainted = tainted or got[1]
			if got[0] != material:
				(res as ArrayMesh).surface_set_material(s, got[0])
	for prop in res.get_property_list():
		if prop["usage"] & PROPERTY_USAGE_STORAGE and prop["type"] == TYPE_OBJECT:
			var value: Variant = res.get(prop["name"])
			if value is Resource:
				var got := _relocate(value)
				tainted = tainted or got[1]
				if got[0] != value:
					res.set(prop["name"], got[0])
	var out: Resource = res
	if tainted:
		var file := path.get_slice("::", 0)
		var stem := file.trim_prefix("res://fab_assets/").trim_prefix("res://.godotfab/").get_basename().replace("/", "_").validate_filename()
		if path.contains("::"):
			stem += "_" + path.get_slice("::", 1).validate_filename()
		if stem == "":
			stem = "%s_woodwork_%d" % [res.get_class(), _copied.size()]
		if res is CompressedTexture2D:
			var to := FAB_DIR + "textures/" + stem + ".res"
			if ResourceLoader.exists(to):
				out = load(to)
			else:
				var image := (res as CompressedTexture2D).get_image()
				if image == null or image.is_empty():
					push_error("woodwork: no picture for %s: run with a renderer, not --headless" % path)
				else:
					var copy := ImageTexture.create_from_image(image)
					DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(to.get_base_dir()))
					if ResourceSaver.save(copy, to, ResourceSaver.FLAG_COMPRESS) == OK:
						copy.take_over_path(to)
						out = copy
		elif res is Mesh or res is Material or res is Shader or res is Texture or (path != "" and not path.contains("::")):
			var ext := ".tres" if res is Shader or res is Material else ".res"
			var to := FAB_DIR + res.get_class().to_lower() + "/" + stem + ext
			if ResourceLoader.exists(to):
				out = load(to)
			else:
				DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(to.get_base_dir()))
				res.resource_path = ""
				if ResourceSaver.save(res, to, ResourceSaver.FLAG_COMPRESS) == OK:
					res.take_over_path(to)
	_copied[res] = [out, tainted]
	return _copied[res]


## Everything under `node` owned by it, its groups kept with the scene;
## saved as OUT.
func _save(node: Node3D) -> int:
	for child in node.find_children("*", "", true, false):
		child.owner = node
		for group in child.get_groups():
			if not String(group).begins_with("_"):
				child.remove_from_group(group)
				child.add_to_group(group, true)
	var packed := PackedScene.new()
	var err := packed.pack(node)
	if err != OK:
		return err
	return ResourceSaver.save(packed, OUT, ResourceSaver.FLAG_COMPRESS)


## Instance OUT in citadel_v2.tscn as "Dressing/Woodwork", after "Works", if
## it is not there yet. The file is edited as text: nothing else in it
## changes.
func _wire_in() -> int:
	var path := ProjectSettings.globalize_path(SCENE)
	var text := FileAccess.get_file_as_string(path)
	if text.contains(OUT):
		print("woodwork: %s already has it" % SCENE)
		return OK
	var lines := text.split("\n")
	var last_ext := -1
	var works := -1
	for i in lines.size():
		if lines[i].begins_with("[ext_resource "):
			last_ext = i
		if lines[i].begins_with("[node name=\"Works\" ") and lines[i].contains("parent=\"Dressing\""):
			works = i
	if last_ext < 0 or works < 0:
		push_error("woodwork: cannot find where to add it in %s" % SCENE)
		return FAILED
	var id := 0
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	while id == 0 or text.contains("unique_id=%d" % id):
		id = rng.randi_range(1, 2147483646)
	var node := "[node name=\"Woodwork\" type=\"Node3D\" parent=\"Dressing\" unique_id=%d instance=ExtResource(\"woodwork_1\")]" % id
	# After the Works node's block (it ends at the next blank line).
	var after := works
	while after + 1 < lines.size() and lines[after + 1].strip_edges() != "":
		after += 1
	lines.insert(after + 1, "")
	lines.insert(after + 2, node)
	lines.insert(last_ext + 1, "[ext_resource type=\"PackedScene\" path=\"%s\" id=\"woodwork_1\"]" % OUT)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string("\n".join(lines))
	file.close()
	print("woodwork: added to %s" % SCENE)
	return OK


## main.gd's `_add_colliders`, leaving out the stored tracks' markers.
func _add_colliders(drone: Object, node: Node, texture := 1.0) -> void:
	if node.name == "Courses":
		return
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
	for f: Dictionary in node.get_meta("collision_heightfields", []):
		drone.add_heightfield_collider(f["heights"], f["cols"], f["rows"], f["spacing"], f["origin"])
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
