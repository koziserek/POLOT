extends SceneTree
## Builds Citadel v2's woodwork (maps/citadel_v2_woodwork.gd: signposts and
## notice boards, market stalls, balconies on the towers of the outer wall,
## bunk beds in their top rooms, ladders and hoists for the hanging gardens)
## from v2 as it stands, and saves it as `maps/citadel_v2/areas/Woodwork.scn`,
## instanced in citadel_v2.tscn as "Dressing/Woodwork" (added there the first
## time). Running it again replaces that scene, and with it any change made
## to it in the editor.
##
##   godot --path godot -s tools/build_citadel_v2_woodwork.gd [-- --dry-run] [--list] [--textures]
##
## The two kits' signposts are not among the pieces the bake copied into
## `maps/citadel_v2/fab/`: the first run copies them there from
## `godot/fab_assets` as the bake does (that folder is not in the repository,
## nor is fab_assets), reading their textures back from the graphics card,
## so it needs a renderer (not --headless). Once they are there it runs
## --headless too. `--dry-run` builds it all and says what it made, writing
## nothing; `--list` says where each thing stands.
##
## The surfaces of the drawn things (wood, iron, cloth...: the woodwork's
## SURFACES) are two texture arrays in `maps/citadel_v2/fab/woodwork/`,
## made here from the kits' textures the bake copied into
## `maps/citadel_v2/fab/textures/` (and the vegetation's leaves), and so
## kept with them, out of the repository. They are made when they are not
## there (the bake empties the folder), or again with `--textures`; that
## too needs a renderer (an array is saved as the graphics card holds it).

const SCENE := "res://maps/citadel_v2.tscn"
const OUT := "res://maps/citadel_v2/areas/Woodwork.scn"
const FAB_DIR := "res://maps/citadel_v2/fab/"
const Woodwork := preload("res://maps/citadel_v2_woodwork.gd")
## Side of each layer of the surfaces, px.
const SURFACE_SIZE := 1024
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
	if not dry and (not _surfaces_there() or "--textures" in OS.get_cmdline_user_args()):
		# A texture array is saved as the graphics card holds it: --headless
		# has none, and would save it empty.
		if DisplayServer.get_name() == "headless":
			push_error("woodwork: the surfaces (%s) are to be made: run this with a window, not --headless" % Woodwork.SURFACE_DIR)
			drone.free()
			map.free()
			quit(1)
			return
		var t1 := Time.get_ticks_msec()
		var made := _make_surfaces()
		if made != OK:
			push_error("woodwork: the surfaces were not made (%s)" % error_string(made))
			drone.free()
			map.free()
			quit(1)
			return
		print("woodwork: surfaces made in %.1f s" % [(Time.get_ticks_msec() - t1) / 1000.0])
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


func _surfaces_there() -> bool:
	return ResourceLoader.exists(Woodwork.SURFACE_DIR + "albedo.res") and ResourceLoader.exists(Woodwork.SURFACE_DIR + "normal.res")


## The woodwork's SURFACES as two Texture2DArrays in SURFACE_DIR, a layer
## each: "albedo.res" (colour, sRGB, and roughness in alpha; BC7) and
## "normal.res" (relief, X and Y; BC5), SURFACE_SIZE px a side, mipmapped.
## Each layer is the part of its pictures the table gives, mirrored into a
## tile when that is not all of it (a part of a sack's picture, say).
func _make_surfaces() -> int:
	var albedos: Array[Image] = []
	var normals: Array[Image] = []
	for surface: Array in Woodwork.SURFACES:
		var made := _leaves() if surface[0] == Woodwork.LEAVES_PICTURE else _surface(surface)
		if made.is_empty():
			return FAILED
		albedos.append(made[0])
		normals.append(made[1])
		print("woodwork: surface %d of %d (%s)" % [albedos.size(), Woodwork.SURFACES.size(), String(surface[0]).get_file()])
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(Woodwork.SURFACE_DIR))
	for pair: Array in [["albedo.res", albedos], ["normal.res", normals]]:
		var path: String = Woodwork.SURFACE_DIR + pair[0]
		var array := Texture2DArray.new()
		var err := array.create_from_images(pair[1])
		if err == OK:
			err = ResourceSaver.save(array, path, ResourceSaver.FLAG_COMPRESS)
		# Read back as saved: every layer there, with its pictures?
		if err == OK:
			var back := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as Texture2DArray
			if back == null or back.get_layers() != albedos.size() or FileAccess.get_file_as_bytes(path).size() < albedos.size() * 100000:
				err = ERR_FILE_CORRUPT
		if err != OK:
			push_error("woodwork: %s not made (%s)" % [pair[0], error_string(err)])
			return err
		print("woodwork: %s: %d layers, %.1f MB" % [path, array.get_layers(), FileAccess.get_file_as_bytes(path).size() / 1048576.0])
	return OK


## One fab texture's picture, uncompressed (RGBA8), or null.
func _picture(name: String) -> Image:
	var texture := load(FAB_DIR + "textures/" + name + ".res") as Texture2D
	if texture == null:
		push_error("woodwork: no %s in %stextures/ (bake v2 again?)" % [name, FAB_DIR])
		return null
	var image := texture.get_image()
	if image == null or image.is_empty():
		push_error("woodwork: no picture for %s" % name)
		return null
	image = image.duplicate() as Image
	if image.is_compressed():
		image.decompress()
	image.clear_mipmaps()
	image.convert(Image.FORMAT_RGBA8)
	return image


## The part `part` (UV) of `image` as a tile SURFACE_SIZE a side: the part
## mirrored into four when it is not all of the picture, so that it repeats
## without seams.
func _tile(image: Image, part: Rect2) -> Image:
	var size := Vector2(image.get_size())
	var region := Rect2i(Vector2i((part.position * size).round()), Vector2i((part.size * size).round()))
	var tile := image
	if region.size != image.get_size():
		var piece := image.get_region(region)
		tile = Image.create_empty(region.size.x * 2, region.size.y * 2, false, image.get_format())
		for k in 4:
			var copy := piece.duplicate() as Image
			if k & 1:
				copy.flip_x()
			if k & 2:
				copy.flip_y()
			tile.blit_rect(copy, Rect2i(Vector2i.ZERO, region.size), Vector2i(region.size.x * (k & 1), region.size.y * (k >> 1)))
	tile.resize(SURFACE_SIZE, SURFACE_SIZE, Image.INTERPOLATE_CUBIC)
	return tile


## [colour with roughness in alpha, relief] for a row of SURFACES made of
## fab textures; [] if one is missing.
func _surface(surface: Array) -> Array:
	var colour := _picture(surface[0])
	var relief := _picture(surface[1])
	var rough := _picture(surface[2])
	if colour == null or relief == null or rough == null:
		return []
	colour = _tile(colour, surface[3])
	relief = _tile(relief, surface[3])
	rough = _tile(rough, surface[3])
	# Roughness as the kits' materials read it: the green channel (glTF's).
	var c := colour.get_data()
	var r := rough.get_data()
	for i in range(3, c.size(), 4):
		c[i] = r[i - 2]
	colour.set_data(SURFACE_SIZE, SURFACE_SIZE, false, Image.FORMAT_RGBA8, c)
	return [_albedo_layer(colour), _normal_layer(relief)]


func _albedo_layer(image: Image) -> Image:
	image.generate_mipmaps()
	image.compress(Image.COMPRESS_BPTC, Image.COMPRESS_SOURCE_SRGB)
	return image


func _normal_layer(image: Image) -> Image:
	image.convert(Image.FORMAT_RG8)
	image.generate_mipmaps()
	image.compress(Image.COMPRESS_S3TC, Image.COMPRESS_SOURCE_NORMAL)
	return image


## Leaves, for the bean vines and the plants in boxes and pots: sprays of
## leaves from the vegetation's own picture (maps/vegetation/leaves.png,
## drawn by make_textures.gd) strewn thickly over a dark green, wrapping
## round the tile's edges; the relief from how they lie one over another.
func _leaves() -> Array:
	var sheet := Image.load_from_file(ProjectSettings.globalize_path(Woodwork.LEAVES_PICTURE))
	if sheet == null or sheet.is_empty():
		push_error("woodwork: no %s" % Woodwork.LEAVES_PICTURE)
		return []
	sheet.convert(Image.FORMAT_RGBA8)
	var cell := sheet.get_width() / 4
	var sprays: Array[Image] = []
	for at: Vector2i in Woodwork.LEAVES_TILES:
		sprays.append(sheet.get_region(Rect2i(at * cell, Vector2i(cell, cell))))
	var n := SURFACE_SIZE
	var colour := Image.create_empty(n, n, false, Image.FORMAT_RGBA8)
	colour.fill(Color(0.11, 0.17, 0.07))
	var height := Image.create_empty(n, n, false, Image.FORMAT_RGBA8)
	height.fill(Color(0.0, 0.0, 0.0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var stamps := 140
	for k in stamps:
		var spray := sprays[rng.randi() % sprays.size()].duplicate() as Image
		var s := rng.randi_range(n / 5, n / 3)
		spray.resize(s, s, Image.INTERPOLATE_BILINEAR)
		if rng.randf() < 0.5:
			spray.flip_x()
		if rng.randf() < 0.5:
			spray.flip_y()
		if rng.randf() < 0.5:
			spray.rotate_90(CLOCKWISE)
		# Its shape in grey for the relief: the later, the higher.
		var lift := spray.duplicate() as Image
		var d := lift.get_data()
		var level := int(80.0 + 175.0 * k / stamps)
		for i in range(0, d.size(), 4):
			d[i] = level
			d[i + 1] = level
			d[i + 2] = level
		lift.set_data(s, s, false, Image.FORMAT_RGBA8, d)
		var at := Vector2i(rng.randi_range(0, n - 1), rng.randi_range(0, n - 1))
		for dy: int in [0, -n]:
			for dx: int in [0, -n]:
				colour.blend_rect(spray, Rect2i(0, 0, s, s), at + Vector2i(dx, dy))
				height.blend_rect(lift, Rect2i(0, 0, s, s), at + Vector2i(dx, dy))
	var c := colour.get_data()
	for i in range(3, c.size(), 4):
		c[i] = 190
	colour.set_data(n, n, false, Image.FORMAT_RGBA8, c)
	height.bump_map_to_normal_map(6.0)
	return [_albedo_layer(colour), _normal_layer(height)]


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
