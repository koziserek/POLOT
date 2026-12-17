extends SceneTree
## Brings the far forms of Citadel v2's kit pieces (the multimeshes of
## "Kit_houses" drawn beyond their range's start) up to date with
## `citadel_kits.gd`'s `far_form`, without baking v2 again.
##
## A far form made from a piece's simplified forms keeps the vertices of the
## piece: it is matched to the near piece with the same vertices and
## material, made again from that piece as the kits make it, and its file
## is saved over (they are under maps/citadel_v2/fab/, with the kits, and
## not in the repository). Far forms that share no vertices with a piece
## (the village roofs' flat slopes) are left as they are.
##
##     godot --headless --path godot -s tools/update_citadel_v2_far_pieces.gd [-- --dry-run]

const Kits := preload("res://maps/citadel_kits.gd")


func _initialize() -> void:
	var dry := "--dry-run" in OS.get_cmdline_user_args()
	var map: Node3D = (load("res://maps/citadel_v2.tscn") as PackedScene).instantiate()
	var houses := map.get_node("Dressing/Kit_houses")
	var near := {}
	var far := {}
	for child in houses.get_children():
		var mmi := child as MultiMeshInstance3D
		if mmi == null or mmi.multimesh == null or not (mmi.multimesh.mesh is ArrayMesh):
			continue
		if mmi.visibility_range_begin > 0.0:
			far[mmi.multimesh.mesh] = int(far.get(mmi.multimesh.mesh, 0)) + mmi.multimesh.instance_count
		else:
			near[mmi.multimesh.mesh] = true
	# Near surfaces by material and vertex count, to look the far ones up.
	var by_key := {}
	for mesh: ArrayMesh in near:
		for s in mesh.get_surface_count():
			var key := _key(mesh, s)
			if not by_key.has(key):
				by_key[key] = []
			by_key[key].append([mesh, s])
	var changed := 0
	var same := 0
	var unmatched := 0
	var before := 0
	var after := 0
	for mesh: ArrayMesh in far:
		var copies: int = far[mesh]
		var old_tris := _tris(mesh)
		before += old_tris * copies
		var piece: ArrayMesh = null
		for s in mesh.get_surface_count():
			var vertex: PackedVector3Array = mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
			for candidate: Array in by_key.get(_key(mesh, s), []):
				if (candidate[0] as ArrayMesh).surface_get_arrays(candidate[1])[Mesh.ARRAY_VERTEX] == vertex:
					piece = candidate[0]
					break
			if piece != null:
				break
		if piece == null:
			unmatched += 1
			after += old_tris * copies
			continue
		# "Roof_Steep_GK_Roof_Steep": the kit's piece, then the node's name.
		var named := piece.resource_name.get_slice("_GK_", 0).get_slice("_VR_", 0)
		var made := Kits.far_form(named, piece)
		if made == null or _same(mesh, made):
			same += 1
			after += old_tris * copies
			continue
		changed += 1
		after += _tris(made) * copies
		print("  %s (%s, %d far copies): %d -> %d triangles" % [mesh.resource_path.get_file(), named, copies, old_tris, _tris(made)])
		if dry:
			continue
		mesh.clear_surfaces()
		for s in made.get_surface_count():
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, made.surface_get_arrays(s))
			mesh.surface_set_material(s, made.surface_get_material(s))
		var err := ResourceSaver.save(mesh, mesh.resource_path)
		if err != OK:
			print("  could not save %s: %s" % [mesh.resource_path, error_string(err)])
	print("far pieces: %d changed%s, %d the same, %d not made from a piece's vertices" % [changed, " (dry run, nothing saved)" if dry else "", same, unmatched])
	print("far triangles over all copies: %d -> %d" % [before, after])
	map.free()
	quit()


static func _key(mesh: ArrayMesh, s: int) -> String:
	var material := mesh.surface_get_material(s)
	return "%s|%d" % [material.resource_path if material else "", (mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()]


static func _tris(mesh: ArrayMesh) -> int:
	var n := 0
	for s in mesh.get_surface_count():
		n += mesh.surface_get_array_index_len(s) / 3 if mesh.surface_get_array_index_len(s) > 0 else mesh.surface_get_array_len(s) / 3
	return n


static func _same(a: ArrayMesh, b: ArrayMesh) -> bool:
	if a.get_surface_count() != b.get_surface_count():
		return false
	for s in a.get_surface_count():
		var x := a.surface_get_arrays(s)
		var y := b.surface_get_arrays(s)
		if a.surface_get_material(s) != b.surface_get_material(s) or x[Mesh.ARRAY_INDEX] != y[Mesh.ARRAY_INDEX] \
				or x[Mesh.ARRAY_VERTEX] != y[Mesh.ARRAY_VERTEX]:
			return false
	return true
