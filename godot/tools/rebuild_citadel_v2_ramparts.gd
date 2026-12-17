extends SceneTree
## Brings Citadel v2's outer wall (maps/citadel_v2/areas/Ramparts.scn) up to
## date with maps/citadel_ramparts.gd, without baking v2 again (which would
## undo the edits made to it by hand).
##
## The generated citadel is built as tools/bake_citadel_v2.gd builds it, and
## every mesh of its "Ramparts" is compared with the saved one of the same
## name: only those that differ are replaced, and only their meshes. The
## nodes, their materials, ranges and anything else set on them in the
## editor stay as they are. Pieces the generator makes that v2 does not have
## yet are added beside the others of their kind; pieces v2 has that the
## generator no longer makes are reported, not removed.
##
##     godot --headless --path godot -s tools/rebuild_citadel_v2_ramparts.gd [-- --dry-run]
##
## Afterwards: tools/build_citadel_v2_occluders.gd (the occluders follow
## what is solid) and tools/check_citadel_v2_courses.gd.

const AREA := "res://maps/citadel_v2/areas/Ramparts.scn"
## Vertices further apart than this (m) make a mesh different.
const EPSILON := 0.001


func _initialize() -> void:
	OS.set_environment("POLOT_NO_KIT_LOD", "1")
	# The wall does not depend on the bought kits.
	OS.set_environment("POLOT_NO_KITS", "1")
	_run.call_deferred()


func _run() -> void:
	var dry := "--dry-run" in OS.get_cmdline_user_args()
	var map: Node3D = load("res://maps/citadel.tscn").instantiate()
	root.add_child(map)
	for i in 5:
		await process_frame
	var made := map.find_child("Ramparts", true, false)
	if made == null:
		push_error("ramparts: the generated citadel has no Ramparts")
		quit(1)
		return
	var saved: Node3D = (load(AREA) as PackedScene).instantiate()
	var same := 0
	var changed: Array[String] = []
	var added: Array[String] = []
	for node in made.get_children():
		var mi := node as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var old := saved.get_node_or_null(NodePath(mi.name)) as MeshInstance3D
		if old == null:
			# A new piece: dressed like the others of its kind.
			var kin := _kin(saved, String(mi.name))
			if kin == null:
				push_warning("ramparts: %s is new and has no kin in v2; left out" % mi.name)
				continue
			var fresh := kin.duplicate() as MeshInstance3D
			fresh.name = mi.name
			fresh.mesh = mi.mesh
			saved.add_child(fresh)
			fresh.owner = saved
			added.append(String(mi.name))
			continue
		if _same(old.mesh, mi.mesh):
			same += 1
			continue
		changed.append("%s (%d -> %d triangles)" % [mi.name, old.mesh.get_faces().size() / 3, mi.mesh.get_faces().size() / 3])
		old.mesh = mi.mesh
	for node in saved.get_children():
		if node is MeshInstance3D and made.get_node_or_null(NodePath(node.name)) == null:
			push_warning("ramparts: v2 has %s, which the generator no longer makes; kept" % node.name)
	print("ramparts: %d meshes the same, %d changed, %d new" % [same, changed.size(), added.size()])
	for line in changed:
		print("  changed ", line)
	for line in added:
		print("  new ", line)
	if dry or (changed.is_empty() and added.is_empty()):
		quit(0)
		return
	var packed := PackedScene.new()
	var err := packed.pack(saved)
	if err == OK:
		err = ResourceSaver.save(packed, AREA, ResourceSaver.FLAG_COMPRESS)
	print("ramparts: %s saved: %s" % [AREA, error_string(err)])
	quit(0 if err == OK else 1)


static func _same(a: Mesh, b: Mesh) -> bool:
	var fa := a.get_faces()
	var fb := b.get_faces()
	if fa.size() != fb.size():
		return false
	for i in fa.size():
		if not fa[i].is_equal_approx(fb[i]) and fa[i].distance_to(fb[i]) > EPSILON:
			return false
	return true


## A piece of v2's wall of the same kind as `name` ("Slits_" for "Slits_7").
static func _kin(saved: Node, name: String) -> MeshInstance3D:
	var kind := name.rstrip("0123456789")
	for node in saved.get_children():
		if node is MeshInstance3D and String(node.name).rstrip("0123456789") == kind:
			return node
	return null
