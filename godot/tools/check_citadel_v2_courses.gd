extends SceneTree
## Checks the race tracks stored in Citadel v2 against the city as it now
## stands: after a building has been moved in the editor, a gate may have
## something in it.
##
##   godot --headless --path godot -s tools/check_citadel_v2_courses.gd [-- --map=res://maps/citadel_v2.tscn]
##
## (`--block=x,y,z` puts a 3 m block of stone there first: to see that the
## check notices one.)
##
## Every stored track (each variant of tracks.gd in each gate size, and the
## map's own lap) is laid out as the game lays it out, and for every gate
## the middle of its opening is looked at for a ball of half the opening's
## smaller side, less `MARGIN`, clear of everything solid, and the way in
## and out (towards the gate before and the gate after, `APPROACH` m) for a
## ball of `ROOM` m. Gates that are not clear are listed; the exit code is
## the number of them (0: all clear).

const APPROACH: Array[float] = [2.0, 4.0]
const MARGIN := 0.3
const ROOM := 0.3

var _drone: Node
var _bad := 0
var _gates := 0


func _initialize() -> void:
	var path := "res://maps/citadel_v2.tscn"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--map="):
			path = arg.trim_prefix("--map=")
	var Tracks: GDScript = load("res://maps/tracks.gd")
	var map: Node3D = load(path).instantiate()
	map.set("race_course", true)
	root.add_child(map)
	await process_frame
	_drone = ClassDB.instantiate("Drone")
	_add_colliders(map)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--block="):
			var at := arg.trim_prefix("--block=").split_floats(",")
			_drone.add_box_collider(Transform3D(Basis(), Vector3(at[0], at[1], at[2])), Vector3(3.0, 3.0, 3.0))
	var spawns: Array[Node3D] = []
	var extra := map.find_children("Spawn_*", "Node3D", true, false)
	extra.sort_custom(func(a: Node, b: Node) -> bool: return String(a.name) < String(b.name))
	for node in extra:
		spawns.append(node as Node3D)
	var classic := map.get_node_or_null("Course") as Node3D
	if classic:
		_check("classic", classic)
	for v in Tracks.VARIANTS.size():
		for size_id: String in Tracks.GATE_SIZES:
			var id: String = Tracks.VARIANTS[v]["id"]
			if map.get_node_or_null(Tracks.stored_name(id, size_id)) == null:
				print("check: %s %s: not stored" % [id, size_id])
				continue
			var course: Node3D = Tracks.build(map, _drone, v, size_id, "realistic", spawns)
			_check("%s %s" % [id, size_id], course)
			course.get_parent().remove_child(course)
			course.free()
	print("check: %d gates looked at, %d not clear" % [_gates, _bad])
	_drone.free()
	quit(_bad)


func _check(label: String, course: Node3D) -> void:
	var bad := 0
	var count := 0
	var pieces: Array[Node3D] = []
	for piece in course.find_children("*", "Node3D", true, false):
		if piece.has_meta("course_opening"):
			pieces.append(piece as Node3D)
	pieces.sort_custom(func(a: Node3D, b: Node3D) -> bool: return int(a.get_meta("course_number")) < int(b.get_meta("course_number")))
	var middles: Array[Vector3] = []
	for piece in pieces:
		var opening: Array = piece.get_meta("course_opening")
		middles.append(piece.global_transform * (opening[0] as Vector3))
	for i in pieces.size():
		var piece := pieces[i]
		count += 1
		var opening: Array = piece.get_meta("course_opening")
		var size: Vector2 = opening[1]
		var middle := middles[i]
		var blocked := []
		if not _drone.space_is_free(middle, minf(size.x, size.y) * 0.5 - MARGIN):
			blocked.append("in the opening")
		for other: Vector3 in [middles[(i - 1 + pieces.size()) % pieces.size()], middles[(i + 1) % pieces.size()]]:
			for d in APPROACH:
				if middle.distance_to(other) > d and not _drone.space_is_free(middle.move_toward(other, d), ROOM):
					blocked.append("%.0f m towards (%.0f, %.0f, %.0f)" % [d, other.x, other.y, other.z])
		if not blocked.is_empty():
			bad += 1
			print("check: %s gate %d at (%.1f, %.1f, %.1f): not clear %s" % [label, int(piece.get_meta("course_number")), middle.x, middle.y, middle.z, ", ".join(blocked)])
	_gates += count
	_bad += bad
	print("check: %s: %d gates, %s" % [label, count, "all clear" if bad == 0 else "%d not clear" % bad])


## main.gd's `_add_colliders`, leaving out the lap's own gates.
func _add_colliders(node: Node, texture := 1.0) -> void:
	if node.name == "Course":
		return
	if node.has_meta("ground_plane"):
		_drone.add_ground_collider(node.get_meta("ground_plane"))
	if node.has_meta("water_level"):
		_drone.add_water_level(node.get_meta("water_level"))
	if node.is_in_group("water") and node is MeshInstance3D and node.mesh:
		_drone.add_water_surface(node.mesh.get_faces(), node.global_transform)
	if node.is_in_group("no_collision"):
		return
	if node.get_meta("surface", "") == "plain":
		texture = 0.2
	_drone.set_surface_texture(texture)
	for f: Dictionary in node.get_meta("collision_heightfields", []):
		_drone.add_heightfield_collider(f["heights"], f["cols"], f["rows"], f["spacing"], f["origin"])
	if node is Node3D:
		var xf: Transform3D = node.global_transform
		if node.has_meta("collision_faces"):
			_drone.add_mesh_collider(node.get_meta("collision_faces"), xf)
		elif node is MeshInstance3D and node.mesh:
			if node.mesh is BoxMesh:
				_drone.add_box_collider(xf.orthonormalized(), node.mesh.size * xf.basis.get_scale())
			else:
				_drone.add_mesh_collider(node.mesh.get_faces(), xf)
	for child in node.get_children():
		_add_colliders(child, texture)
