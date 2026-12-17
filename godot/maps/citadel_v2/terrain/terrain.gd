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
## - gives the terrain's shader the plain's fields (field.gdshader's plots,
##   from the plain's material), so that they carry on over the hills;
## The marsh pools' water (`Marsh_water`, made by the tool) is shown only
## with the terrain.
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
		var pools := get_node_or_null("Marsh_water") as Node3D
		if pools:
			pools.visible = false
		if not OS.has_environment("POLOT_NO_TERRAIN"):
			push_warning("Citadel v2: the Terrain3D plugin is not built (scripts/build-terrain3d.sh): the mountain is drawn without its terrain")
		return
	_terrain = (load(terrain_scene) as PackedScene).instantiate() as Node3D
	add_child(_terrain)
	_take_fields()
	if Engine.is_editor_hint():
		return
	var mountain := get_node_or_null(mountain_path) as MeshInstance3D
	if mountain and mountain_back:
		mountain.mesh = mountain_back
	set_meta("collision_heightfields", heightfields())


## The plain's fields (its material, field.gdshader with `plots`) onto the
## terrain's shader.
func _take_fields() -> void:
	var tiles := get_node_or_null("../Waterworks/Ground")
	if tiles == null:
		return
	for tile in tiles.get_children():
		var mi := tile as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var m := (mi.material_override if mi.material_override else mi.mesh.surface_get_material(0)) as ShaderMaterial
		if m == null or not m.get_shader_parameter("plots"):
			continue
		var mat = _terrain.get("material")
		for pair: Array in [["plots", "plots"], ["plot_map", "plot_map"], ["plot_crop", "plot_crop"], ["plot_rows", "plot_rows"],
				["plot_bare", "plot_bare"], ["soil", "plot_soil"], ["crop", "plain"], ["rows", "plain_rows"], ["bare", "plain_bare"]]:
			var value: Variant = m.get_shader_parameter(pair[0])
			if value != null:
				mat.call("set_shader_param", pair[1], value)
		return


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
##
## They are scattered on worker threads, a height or two for every tuft:
## asked of Terrain3D (`get_surface_height`, `get_normal`) that cost more
## than half the frame rate where cells stream in quickly (along the walls).
## So the heights are read once from the regions' height maps, and looked up
## in them (`_surface`); the slope from the heights round about.
func lift_cover(cover: Object) -> void:
	if _terrain == null:
		return
	_read_heights()
	var land: Callable = cover.get("height_at")
	var where: Callable = cover.get("cover_at")
	cover.set("height_at", func(x: float, z: float) -> float:
		var below: float = land.call(x, z)
		var h: float = _surface(x, z)
		return h if h > below else below)
	cover.set("cover_at", func(x: float, z: float) -> int:
		var h: float = _surface(x, z)
		if h > float(land.call(x, z)) + 0.3:
			# Too steep for grass: rise over run between the samples round
			# it (normal.y under 0.9: a slope over 0.484).
			var s: float = _spacing * 2.0
			var gx: float = _surface(x + s, z) - _surface(x - s, z)
			var gz: float = _surface(x, z + s) - _surface(x, z - s)
			if gx * gx + gz * gz > 0.2343 * 4.0 * s * s:
				return -1
		return where.call(x, z))


var _heights := {}          # region location -> its heights (row by row)
var _region := 512
var _spacing := 2.0


func _read_heights() -> void:
	var data = _terrain.get("data")
	_region = _terrain.get("region_size")
	_spacing = _terrain.get("vertex_spacing")
	for region in data.call("get_regions_active"):
		var map: Image = region.get("height_map")
		_heights[region.get("location")] = map.get_data().to_float32_array()


## The terrain's height at (x, z), between its samples; -INF off it (and in
## its holes the terrain lies under the plain, so it counts as under it).
func _surface(x: float, z: float) -> float:
	var fx: float = x / _spacing
	var fz: float = z / _spacing
	var ix: int = floori(fx)
	var iz: int = floori(fz)
	var tx: float = fx - ix
	var tz: float = fz - iz
	var a: float = _sample(ix, iz)
	var b: float = _sample(ix + 1, iz)
	var c: float = _sample(ix, iz + 1)
	var d: float = _sample(ix + 1, iz + 1)
	return lerpf(lerpf(a, b, tx), lerpf(c, d, tx), tz)


func _sample(ix: int, iz: int) -> float:
	var loc := Vector2i(floori(float(ix) / _region), floori(float(iz) / _region))
	var heights: PackedFloat32Array = _heights.get(loc, PackedFloat32Array())
	if heights.is_empty():
		return -INF
	return heights[(iz - loc.y * _region) * _region + (ix - loc.x * _region)]
