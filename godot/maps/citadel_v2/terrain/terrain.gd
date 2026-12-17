@tool
extends Node3D
## Citadel v2's mountain and the saddle outside the wall as a Terrain3D
## height map, made by tools/build_citadel_v2_terrain.gd. The terrain itself
## is `terrain3d.tscn` (open that to sculpt it); this node, which v2
## instances, puts it in when the Terrain3D plugin is there
## (scripts/build-terrain3d.sh). Without the plugin v2 loads with the
## mountain mesh as it always was, and says so; with POLOT_NO_TERRAIN set it
## is left out too (to compare).
##
## In the game it also
## - puts the part of the mountain mesh the terrain does not replace
##   (`mountain_back`) in place of the whole one, on the map's "Mountain";
## - hands the drone the terrain's heights (the metadata
##   `collision_heightfields` that main.gd's `_add_colliders` reads, one
##   height map per region): Terrain3D's own collision is off, the drone
##   does not use Godot's physics;
## - and keeps the terrain's level of detail centred on whichever camera is
##   in use.
## In the editor it only shows the terrain (nothing of it is saved in v2).

## The Terrain3D node, as a scene (a path, so that nothing of it is loaded
## without the plugin).
@export_file("*.tscn") var terrain_scene := "res://maps/citadel_v2/terrain/terrain3d.tscn"
## The mountain mesh less what the terrain replaces.
@export var mountain_back: Mesh
## The node of the map it stands in for part of.
@export var mountain_path := NodePath("../Mountain")

var _terrain: Node3D


func _ready() -> void:
	if not ClassDB.class_exists("Terrain3D") or OS.has_environment("POLOT_NO_TERRAIN"):
		if not OS.has_environment("POLOT_NO_TERRAIN"):
			push_warning("Citadel v2: the Terrain3D plugin is not built (scripts/build-terrain3d.sh): the mountain is drawn without its terrain")
		return
	_terrain = (load(terrain_scene) as PackedScene).instantiate() as Node3D
	add_child(_terrain)
	if Engine.is_editor_hint():
		return
	var mountain := get_node_or_null(mountain_path) as MeshInstance3D
	if mountain and mountain_back:
		mountain.mesh = mountain_back
	set_meta("collision_heightfields", heightfields())


func _process(_delta: float) -> void:
	if _terrain == null or Engine.is_editor_hint():
		return
	var camera := get_viewport().get_camera_3d()
	if camera and _terrain.call("get_camera") != camera:
		_terrain.call("set_camera", camera)


## The ground's height at (x, z) as drawn, or NAN where the terrain has none.
func height(x: float, z: float) -> float:
	if _terrain == null:
		return NAN
	return _terrain.get("data").call("get_surface_height", Vector3(x, 0.0, z))


## One {heights, cols, rows, spacing, origin} per region, as
## `Drone.add_heightfield_collider` takes them: the region's samples and
## one more row and column from its neighbours (so neighbouring regions
## meet), NaN for holes.
func heightfields() -> Array:
	var out := []
	var data = _terrain.get("data")
	var spacing: float = _terrain.get("vertex_spacing")
	var size: int = _terrain.get("region_size")
	for region in data.call("get_regions_active"):
		var loc: Vector2i = region.get("location")
		var heights: Image = region.get("height_map")
		var control: Image = region.get("control_map")
		var hb := heights.get_data()
		var cb := control.get_data()
		var n := size + 1
		var field := PackedFloat32Array()
		field.resize(n * n)
		var origin := Vector3(loc.x * size * spacing, 0.0, loc.y * size * spacing)
		for j in n:
			for i in n:
				var h := NAN
				if i < size and j < size:
					var k := (j * size + i) * 4
					if (cb.decode_u32(k) & 0x4) == 0:
						h = hb.decode_float(k)
				else:
					# The neighbour's first row or column (NaN where there is
					# none, or a hole).
					h = data.call("get_surface_height", origin + Vector3(i * spacing, 0.0, j * spacing))
				field[j * n + i] = h
		out.append({"heights": field, "cols": n, "rows": n, "spacing": spacing, "origin": origin})
	return out


## Make the grass and flowers scattered round the camera
## (citadel_plants.gd) stand on the terrain where it is over the plain, and
## keep them off its rock.
func lift_cover(cover: Object) -> void:
	if _terrain == null:
		return
	var land: Callable = cover.get("height_at")
	var where: Callable = cover.get("cover_at")
	var data = _terrain.get("data")
	cover.set("height_at", func(x: float, z: float) -> float:
		var below: float = land.call(x, z)
		var h: float = data.call("get_surface_height", Vector3(x, 0.0, z))
		return h if not is_nan(h) and h > below else below)
	cover.set("cover_at", func(x: float, z: float) -> int:
		var h: float = data.call("get_surface_height", Vector3(x, 0.0, z))
		if not is_nan(h) and h > float(land.call(x, z)) + 0.3:
			var n: Vector3 = data.call("get_normal", Vector3(x, 0.0, z))
			if n.y < 0.9:
				return -1
		return where.call(x, z))
