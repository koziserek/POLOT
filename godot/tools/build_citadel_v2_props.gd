extends SceneTree
## Works out where Citadel v2's scenery props stand (maps/citadel_v2_props.gd:
## flags, smoke, birds, fires, laundry, house-front dressing, building
## sites, mills, field dressing, boats and the defenders' wall gear) from v2
## as it stands, and saves the list as `maps/citadel_v2/props/places.res`.
## The props themselves are made from that list as the map loads; this tool
## only finds the places, which needs everything solid in v2 asked "is this
## space free?" and "where is the ground?" thousands of times (some tens of
## seconds), far too long for a map's loading.
##
##   godot --headless --path godot -s tools/build_citadel_v2_props.gd [-- --dry-run] [--list] [--only=flags,fire]
##
## Run it again after anything in v2 has moved (houses, walls, the stored
## tracks): it replaces the list. `--dry-run` finds everything and says what
## it found, writing nothing; `--list` says where each thing stands;
## `--only=` finds those families anew and keeps the stored list's others.

const SCENE := "res://maps/citadel_v2.tscn"
const Places := preload("res://maps/citadel_v2_props_places.gd")
const Props := preload("res://maps/citadel_v2_props.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# Should a script error stop this half way, do not wait for ever.
	create_timer(1800.0).timeout.connect(func() -> void:
		push_error("props: stopped, not finished in time")
		quit(2))
	var args := OS.get_cmdline_user_args()
	var dry := "--dry-run" in args
	var only := PackedStringArray()
	for arg in args:
		if arg.begins_with("--only="):
			only = arg.trim_prefix("--only=").split(",", false)
	var t0 := Time.get_ticks_msec()
	var map: Node3D = (load(SCENE) as PackedScene).instantiate()
	# Nothing of v2's own script (kit_lod.gd, the props themselves): the
	# scene as saved, the woodwork in it.
	map.set_script(null)
	root.add_child(map)
	await process_frame
	var drone: Object = ClassDB.instantiate("Drone")
	_add_colliders(drone, map)
	print("props: v2 read in %.1f s" % [(Time.get_ticks_msec() - t0) / 1000.0])
	var t1 := Time.get_ticks_msec()
	var finder: RefCounted = Places.new()
	if "--probe" in args:
		finder.find(map, drone, PackedStringArray(["none"]))
		finder.probe()
		drone.free()
		quit(0)
		return
	var places: Dictionary = finder.find(map, drone, only)
	if not only.is_empty() and ResourceLoader.exists(Props.PLACES):
		var old: Dictionary = (load(Props.PLACES) as Resource).get_meta("places", {})
		for family: String in old:
			if not places.has(family):
				places[family] = old[family]
	var total := 0
	for family: String in Props.FAMILIES:
		var list: Array = places.get(family, [])
		var kinds := {}
		for entry: Array in list:
			kinds[entry[0]] = int(kinds.get(entry[0], 0)) + 1
		total += list.size()
		print("props: %-8s %5d  %s" % [family, list.size(), kinds])
		if "--list" in args:
			for entry: Array in list:
				print("props:   %s %s" % [family, entry])
	print("props: %d places found in %.1f s" % [total, (Time.get_ticks_msec() - t1) / 1000.0])
	drone.free()
	if dry:
		quit(0)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(Props.PLACES.get_base_dir()))
	var store := Resource.new()
	store.set_meta("places", places)
	var err := ResourceSaver.save(store, Props.PLACES, ResourceSaver.FLAG_COMPRESS)
	print("props: %s saved (%s)" % [Props.PLACES, error_string(err)])
	quit(0 if err == OK else 1)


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
