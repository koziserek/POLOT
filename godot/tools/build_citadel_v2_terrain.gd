extends SceneTree
## Shapes Citadel v2's mountain, the saddle outside the city wall and the
## fields some 3 km round the city as a Terrain3D height map (needs the
## plugin: scripts/build-terrain3d.sh):
##
##   godot --headless --path godot -s tools/build_citadel_v2_terrain.gd [-- --preview=/tmp/t.png] [--dry]
##
## Writes `maps/citadel_v2/terrain/data/` (the regions), the part of the
## mountain mesh the terrain does not replace (`terrain/mountain_back.res`),
## the Terrain3D node (`terrain/terrain3d.tscn`, open it to sculpt) and
## `maps/citadel_v2/terrain.tscn`, which citadel_v2.tscn instances and which
## puts the Terrain3D in when the plugin is there. Running it again replaces
## them all, sculpting done on the terrain in
## the editor included; nothing else is changed, and it reads citadel_v2
## as it stands, so run it again after moving things near the mountain.
##
## What it starts from is what is there: the mountain mesh, the saddle (a
## box of rock 80 m wide and 152 m high, in the hill's mesh), and the
## plain's ground. On that it lays:
## - flanks of rock leaning on the saddle's sides, sheer and cut into
##   terraces next to the city wall, spreading wider further out, so the
##   saddle is a spur of the mountain with its paved top kept as it is;
## - low foothills where the mountain meets the plain, in place of the
##   circle it stood on;
## - then weathers it all (tools/erode_citadel_v2_terrain.py, Python with
##   numpy, which this runs through Nix): streams cut valleys and leave
##   ridges between them, harder beds of limestone stand out as cliff bands
##   in a few places, rain cuts rills, rock too steep to stand falls and
##   lies as talus and scree below, and it works out where snow lies.
## - the fields (the erosion step, `fields`): hills to some 40 m from a few
##   hundred metres off the city wall out to the grid's edge, valleys along
##   the plain's streams, dells, and marshes with pools in the low ground by
##   the streams; the fields' plots are drawn on them as on the plain. They
##   stand at least FIELD_FLOOR over the plain, and nowhere higher than
##   COURSE_UNDER under a race track's gates (`_mark_courses`);
## - the trees and hedges (areas/Vegetation.scn) are then set on the new
##   ground (`_lift_vegetation`; hedges cut into pieces first), each by as
##   much as the ground under it was raised (kept with them, so that running
##   this again moves them only by what changed); the marsh pools' water is
##   `terrain/marsh_water.res`.
## Everything built keeps the ground it stands on: the footprint of every
## mesh and multimesh instance in the map that stands above the ground
## (houses, walls, roads, streams, trees, the water works on the mountain)
## gets the height that was there, with the shaping fading in around it:
## over `KEEP_FADE` m on the mountain, `KEEP_FADE_LOW` m on the foothills
## (so a barn there stands in a gentle hollow, not a pit). Where the terrain would lie on or under the
## plain's ground, it has a hole, so the plain shows as before.
##
## The colour map carries masks for the terrain's shader
## (`maps/citadel_v2/terrain/terrain.gdshader`): red is 1 less how much is
## cut by the builders, green 1 less how much snow lies there, blue 1 less
## how much scree lies there, alpha how hollow the ground is.

const OUT := "res://maps/citadel_v2/terrain/"
const DATA_DIR := "res://maps/citadel_v2/terrain/data"
const SCENE := "res://maps/citadel_v2/terrain.tscn"
const TERRAIN_SCENE := "res://maps/citadel_v2/terrain/terrain3d.tscn"
const MAP := "res://maps/citadel_v2.tscn"

## The grid: one sample every SPACING m from (X0, Z0), NX by NZ, in regions
## of REGION samples (1024 m): the mountain's side and the fields some 3 km
## round the city.
const SPACING := 2.0
const REGION := 512
const X0 := -3072.0
const Z0 := -3072.0
const NX := 3072
const NZ := 3072
## The mountain mesh is kept west of this (with an overlap the terrain lies
## under), replaced east of it.
const MESH_CUT := X0 + 12.0
## The detail fades out over this many metres towards the grid's west edge.
const EDGE_FADE := 200.0

## The city: nothing inside this radius (the outer wall is at 470 m).
const CITY := 478.0
## The saddle, as build_citadel.py lays it: x from -900 to -120, |z| < 40, top at 152.
const SADDLE_X0 := -900.0
const SADDLE_HW := 40.0
const SADDLE_TOP := 152.0
## The mountain, as citadel.gd draws it.
const MOUNTAIN_CENTRE := Vector2(-2300.0, 0.0)
const MOUNTAIN_RADIUS := 1750.0
## Around anything built, the shaping fades in over this distance, m.
const KEEP_FADE := 16.0
const KEEP_FADE_LOW := 50.0
## On the mountain the ground rises no higher than it was within this many
## metres of what is built.
const KEEP_RISE := 90.0
## Where snow starts to lie (on ground turned neither to nor from the sun),
## m, as the mountain's shader has it; and the sun's bearing in the map's
## own light, as a level direction towards it (x, z).
const SNOW_LINE := 1050.0
const SUN_XZ := Vector2(0.862, 0.506)

## Nodes whose meshes are the ground being shaped, or not on it; and the
## trees and hedges, which are set on the new ground afterwards
## (`_lift_vegetation`) rather than keeping theirs.
const NOT_BUILT := ["Mountain", "Range", "Ground", "water", "rock", "Courses", "Ground_cover", "Terrain3D", "Sun", "Environment",
		"Trees", "Hedges", "Trunks"]
## The trees and hedges, as saved.
const VEGETATION := "res://maps/citadel_v2/areas/Vegetation.scn"
## Hedges are cut into pieces no longer than this (m) before they are set on
## the ground, so that they follow it.
const HEDGE_PIECE := 8.0
## The ground under a gate stays as it is, and between one gate and the
## next it stays this far (m) under the lower of the two openings' feet,
## within COURSE_WIDE m of the line (rising 1 in COURSE_SLOPE beyond).
const COURSE_UNDER := 2.5
const COURSE_WIDE := 14.0
const COURSE_SLOPE := 6.0
## Marsh pools: the water stands this far above the plain (the pools' beds
## are 0.33 m above it, their banks 0.45 to 0.75 m; see the erosion step).
const POOL_LEVEL := 0.43
## The fields stand at least this much over the plain (see the erosion
## step), under the race tracks too.
const FIELD_FLOOR := 0.4

var _ground := PackedFloat32Array()     # the plain
var _mount := PackedFloat32Array()      # the mountain mesh
var _box := PackedByteArray()           # 1 inside the saddle's footprint outside the city
var _mount_smooth := PackedFloat32Array()  # the same, its facets smoothed
var _keep := PackedFloat32Array()       # 0..1: how much of the ground there was to keep
var _dist := PackedFloat32Array()       # m to the nearest thing built
var _nat := PackedFloat32Array()        # the shape before what is built is given its ground back
var _cavity := PackedFloat32Array()     # -1 (ridge) .. 1 (hollow)
var _built := PackedByteArray()
var _h := PackedFloat32Array()
var _cut := PackedFloat32Array()
var _scree := PackedFloat32Array()
var _snow := PackedFloat32Array()
var _base := PackedFloat32Array()       # the shape before weathering
var _allow := PackedFloat32Array()      # 0..1: how much weathering may change it
var _m := PackedFloat32Array()          # the mountain mesh, smoothed away from what is built
var _spur := PackedFloat32Array()       # the saddle's flanks, -INF off them
var _water := PackedFloat32Array()      # 1 on the plain's streams
var _cap := PackedFloat32Array()        # the highest the ground may be (courses)
var _marsh := PackedFloat32Array()      # 0..1
var _pools := PackedFloat32Array()      # 1 where a marsh pool is
var _veg: Node3D                        # areas/Vegetation.scn, to be saved again
var _veg_items: Array = []              # [node, instance (-1: a hedge mesh's vertices), transform]


func _initialize() -> void:
	if not ClassDB.class_exists("Terrain3D"):
		push_error("terrain: Terrain3D is not built: run scripts/build-terrain3d.sh")
		quit(1)
		return
	var t0 := Time.get_ticks_msec()
	var n := NX * NZ
	for a: PackedFloat32Array in [_ground, _mount, _keep, _h, _cut, _scree, _snow, _nat, _cavity, _base, _allow, _m, _spur, _water, _cap, _marsh, _pools]:
		a.resize(n)
	_cap.fill(INF)
	_ground.fill(-INF)
	_mount.fill(-INF)
	_box.resize(n)
	_built.resize(n)
	var map: Node3D = load(MAP).instantiate()
	# Without its script: the ground cover and the lap are of no use here.
	map.set_script(null)
	var old := map.get_node_or_null("Terrain3D")
	if old:
		map.remove_child(old)
		old.free()
	root.add_child(map)
	await process_frame

	for tile in map.get_node("Waterworks/Ground").get_children():
		if String(tile.name).begins_with("Ground_0_"):
			_raster((tile as MeshInstance3D).mesh.get_faces(), tile.global_transform, _ground)
	var mountain := map.get_node("Mountain") as MeshInstance3D
	_raster(mountain.mesh.get_faces(), mountain.global_transform, _mount)
	for k in n:
		if _ground[k] == -INF:
			_ground[k] = 0.0
		if _mount[k] == -INF:
			_mount[k] = -50.0
	_mark_saddle()
	print("terrain: ground and mountain read in %.1f s" % [(Time.get_ticks_msec() - t0) / 1000.0])
	if not "--dry" in OS.get_cmdline_user_args():
		await _read_vegetation()
	var count := _mark_built(map)
	var gates := _mark_courses(map)
	_spread_keep()
	_smooth_mountain()
	print("terrain: %d built things kept, %d gates and spawns, %.1f s" % [count, gates, (Time.get_ticks_msec() - t0) / 1000.0])
	_shape()
	print("terrain: shaped, %.1f s" % [(Time.get_ticks_msec() - t0) / 1000.0])
	if not _erode():
		quit(1)
		return
	print("terrain: weathered, %.1f s" % [(Time.get_ticks_msec() - t0) / 1000.0])
	_finish_shape()
	_find_cavity()
	_report_kept(map)
	var holes := _finish()
	# --dry: only the checks and the preview, nothing written.
	if not "--dry" in OS.get_cmdline_user_args():
		_save_mountain_back(mountain)
		_save_pools(map, holes)
		await _save_terrain(holes)
		_lift_vegetation(holes)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--preview="):
			_preview(arg.trim_prefix("--preview="), holes)
	print("terrain: done in %.1f s" % [(Time.get_ticks_msec() - t0) / 1000.0])
	quit()


func _x(i: int) -> float:
	return X0 + i * SPACING


func _z(j: int) -> float:
	return Z0 + j * SPACING


## The highest point of the triangles `faces` (placed by `xf`) over each
## sample, into `out` where higher than what is there.
func _raster(faces: PackedVector3Array, xf: Transform3D, out: PackedFloat32Array) -> void:
	for t in range(0, faces.size(), 3):
		var a := xf * faces[t]
		var b := xf * faces[t + 1]
		var c := xf * faces[t + 2]
		var den := (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z)
		if absf(den) < 1e-9:
			continue
		var i0 := maxi(ceili((minf(a.x, minf(b.x, c.x)) - X0) / SPACING), 0)
		var i1 := mini(floori((maxf(a.x, maxf(b.x, c.x)) - X0) / SPACING), NX - 1)
		var j0 := maxi(ceili((minf(a.z, minf(b.z, c.z)) - Z0) / SPACING), 0)
		var j1 := mini(floori((maxf(a.z, maxf(b.z, c.z)) - Z0) / SPACING), NZ - 1)
		if i1 < i0 or j1 < j0:
			continue
		var inv := 1.0 / den
		for j in range(j0, j1 + 1):
			var z := Z0 + j * SPACING
			var row := j * NX
			for i in range(i0, i1 + 1):
				var x := X0 + i * SPACING
				var l1 := ((b.z - c.z) * (x - c.x) + (c.x - b.x) * (z - c.z)) * inv
				var l2 := ((c.z - a.z) * (x - c.x) + (a.x - c.x) * (z - c.z)) * inv
				var l3 := 1.0 - l1 - l2
				if l1 < -1e-5 or l2 < -1e-5 or l3 < -1e-5:
					continue
				var y := l1 * a.y + l2 * b.y + l3 * c.y
				if y > out[row + i]:
					out[row + i] = y


func _mark_saddle() -> void:
	for j in NZ:
		var z := _z(j)
		if absf(z) > SADDLE_HW + 1e-3:
			continue
		for i in NX:
			var x := _x(i)
			# (Where the mountain is higher, the box is inside it.)
			if x >= SADDLE_X0 - 1e-3 and x * x + z * z > CITY * CITY and _mount[j * NX + i] < SADDLE_TOP - 0.5:
				_box[j * NX + i] = 1


## Mark the ground under everything built that stands on or above it.
func _mark_built(map: Node) -> int:
	var count := 0
	var stack: Array[Node] = [map]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node != map and String(node.name) in NOT_BUILT:
			continue
		for child in node.get_children():
			stack.append(child)
		if node is MeshInstance3D and (node as MeshInstance3D).mesh:
			var mi := node as MeshInstance3D
			var box := mi.global_transform * mi.get_aabb()
			if not _touches(box):
				continue
			if not _is_water(mi):
				if _footprint(mi.mesh.get_faces(), mi.global_transform):
					count += 1
			else:
				# The plain's streams: the fields' valleys follow them, and
				# the ground under them is kept (`_finish_shape`), but not
				# round them, so that marsh and meadow come down to their
				# banks.
				var wet := PackedFloat32Array()
				wet.resize(NX * NZ)
				wet.fill(-INF)
				_raster(mi.mesh.get_faces(), mi.global_transform, wet)
				for k in NX * NZ:
					if wet[k] > -INF:
						_water[k] = 1.0
		elif node is MultiMeshInstance3D and (node as MultiMeshInstance3D).multimesh:
			var mm := (node as MultiMeshInstance3D).multimesh
			if mm.mesh == null:
				continue
			var local := mm.mesh.get_aabb()
			var xf := (node as Node3D).global_transform
			for k in mm.instance_count:
				var box := xf * mm.get_instance_transform(k) * local
				if _touches(box) and _rect(box):
					count += 1
	return count


## Whether `mi` is drawn as water (maps/shaders/water.gdshader).
static func _is_water(mi: MeshInstance3D) -> bool:
	var mats: Array[Material] = [mi.material_override]
	for s in mi.mesh.get_surface_count():
		mats.append(mi.mesh.surface_get_material(s))
	for m in mats:
		var sm := m as ShaderMaterial
		if sm and sm.shader and sm.shader.resource_path.get_file() == "water.gdshader":
			return true
	return false


## The stored race tracks and the spawn points: the ground under each gate
## and spawn point is kept as built, and between one gate and the next the
## ground may rise no higher than COURSE_UNDER m under the lower opening
## (`_cap`), so that hills do not grow into a track. Returns how many.
func _mark_courses(map: Node) -> int:
	var count := 0
	var courses := map.get_node_or_null("Courses")
	if courses:
		for course in courses.get_children():
			var markers: Array[Node3D] = []
			for child in course.get_children():
				if child is Node3D:
					markers.append(child as Node3D)
			for i in markers.size():
				var a := markers[i]
				var b := markers[(i + 1) % markers.size()]
				var pa := a.global_position
				var pb := b.global_position
				# Under the gate: no higher than its foot (and the fields'
				# floor, a few tenths over the plain, which the posts stand in).
				_cap_along(Vector2(pa.x, pa.z), Vector2(pa.x, pa.z) + Vector2(0.01, 0.0), pa.y)
				count += 1
				var floor_y := minf(pa.y + float(a.get_meta("lift", 0.0)), pb.y + float(b.get_meta("lift", 0.0))) - COURSE_UNDER
				_cap_along(Vector2(pa.x, pa.z), Vector2(pb.x, pb.z), floor_y)
	for spawn in map.find_children("Spawn_*", "Node3D", true, false):
		var p := (spawn as Node3D).global_position
		if _rect(AABB(p - Vector3(6.0, 2.0, 6.0), Vector3(12.0, 4.0, 12.0))):
			count += 1
	return count


## The ground near the segment `a`..`b` (x, z) no higher than `y` within
## COURSE_WIDE m, and 1 in COURSE_SLOPE higher for each metre beyond.
func _cap_along(a: Vector2, b: Vector2, y: float) -> void:
	var reach := COURSE_WIDE + 60.0
	var lo := Vector2(minf(a.x, b.x), minf(a.y, b.y)) - Vector2(reach, reach)
	var hi := Vector2(maxf(a.x, b.x), maxf(a.y, b.y)) + Vector2(reach, reach)
	var i0 := maxi(floori((lo.x - X0) / SPACING), 0)
	var i1 := mini(ceili((hi.x - X0) / SPACING), NX - 1)
	var j0 := maxi(floori((lo.y - Z0) / SPACING), 0)
	var j1 := mini(ceili((hi.y - Z0) / SPACING), NZ - 1)
	var ab := b - a
	var len2 := maxf(ab.length_squared(), 1e-6)
	for j in range(j0, j1 + 1):
		var z := _z(j)
		for i in range(i0, i1 + 1):
			var p := Vector2(_x(i), z)
			var t := clampf((p - a).dot(ab) / len2, 0.0, 1.0)
			var d := p.distance_to(a + ab * t)
			if d > reach:
				continue
			var k := j * NX + i
			_cap[k] = minf(_cap[k], y + maxf(d - COURSE_WIDE, 0.0) / COURSE_SLOPE)


## Whether a box is over the grid, outside the city.
func _touches(box: AABB) -> bool:
	if box.end.x < X0 or box.position.x > X0 + NX * SPACING or box.end.z < Z0 or box.position.z > Z0 + NZ * SPACING:
		return false
	var far := maxf(maxf(absf(box.position.x), absf(box.end.x)), 0.0)
	var far_z := maxf(absf(box.position.z), absf(box.end.z))
	return far * far + far_z * far_z > CITY * CITY


## Mark the footprint of a mesh's triangles that stand on or above the
## ground (or the mountain) there. True if any did.
func _footprint(faces: PackedVector3Array, xf: Transform3D) -> bool:
	var any := false
	for t in range(0, faces.size(), 3):
		var a := xf * faces[t]
		var b := xf * faces[t + 1]
		var c := xf * faces[t + 2]
		var lo := Vector2(minf(a.x, minf(b.x, c.x)), minf(a.z, minf(b.z, c.z)))
		var hi := Vector2(maxf(a.x, maxf(b.x, c.x)), maxf(a.z, maxf(b.z, c.z)))
		var top := maxf(a.y, maxf(b.y, c.y))
		var i0 := maxi(floori((lo.x - X0) / SPACING), 0)
		var i1 := mini(ceili((hi.x - X0) / SPACING), NX - 1)
		var j0 := maxi(floori((lo.y - Z0) / SPACING), 0)
		var j1 := mini(ceili((hi.y - Z0) / SPACING), NZ - 1)
		if i1 < i0 or j1 < j0:
			continue
		# Underground (the sewers' outfall under the saddle): not on the
		# ground. On the saddle's top (the canal): on the box, which stays.
		var mid := ((j0 + j1) / 2) * NX + (i0 + i1) / 2
		if top < maxf(_ground[mid], _mount[mid]) - 0.5 or _box[mid]:
			continue
		# Walls and the like are triangles standing on edge: their whole
		# bounding rectangle is marked when it is thin, the triangle itself
		# otherwise.
		var den := (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z)
		var thin := (i1 - i0) <= 2 or (j1 - j0) <= 2 or absf(den) < 1e-6
		for j in range(j0, j1 + 1):
			var z := Z0 + j * SPACING
			for i in range(i0, i1 + 1):
				if not thin:
					var x := X0 + i * SPACING
					var l1 := ((b.z - c.z) * (x - c.x) + (c.x - b.x) * (z - c.z)) / den
					var l2 := ((c.z - a.z) * (x - c.x) + (a.x - c.x) * (z - c.z)) / den
					# A sample's worth of slack, so narrow strips are not missed.
					var slack := SPACING * 1.5 / maxf(hi.x - lo.x, hi.y - lo.y)
					if l1 < -slack or l2 < -slack or 1.0 - l1 - l2 < -slack:
						continue
				_built[j * NX + i] = 1
				any = true
	return any


func _rect(box: AABB) -> bool:
	var i0 := maxi(floori((box.position.x - X0) / SPACING), 0)
	var i1 := mini(ceili((box.end.x - X0) / SPACING), NX - 1)
	var j0 := maxi(floori((box.position.z - Z0) / SPACING), 0)
	var j1 := mini(ceili((box.end.z - Z0) / SPACING), NZ - 1)
	if i1 < i0 or j1 < j0:
		return false
	var mid := ((j0 + j1) / 2) * NX + (i0 + i1) / 2
	if box.end.y < maxf(_ground[mid], _mount[mid]) - 0.5:
		return false
	for j in range(j0, j1 + 1):
		for i in range(i0, i1 + 1):
			_built[j * NX + i] = 1
	return true


## `_keep`: 1 on what is built, fading to 0 KEEP_FADE m away (a chamfer
## distance, two passes).
func _spread_keep() -> void:
	var d := PackedFloat32Array()
	d.resize(NX * NZ)
	var big := 1e9
	for k in NX * NZ:
		d[k] = 0.0 if _built[k] else big
	var s := SPACING
	var s2 := SPACING * 1.4142
	for j in NZ:
		for i in NX:
			var k := j * NX + i
			var v := d[k]
			if i > 0: v = minf(v, d[k - 1] + s)
			if j > 0:
				v = minf(v, d[k - NX] + s)
				if i > 0: v = minf(v, d[k - NX - 1] + s2)
				if i < NX - 1: v = minf(v, d[k - NX + 1] + s2)
			d[k] = v
	for j in range(NZ - 1, -1, -1):
		for i in range(NX - 1, -1, -1):
			var k := j * NX + i
			var v := d[k]
			if i < NX - 1: v = minf(v, d[k + 1] + s)
			if j < NZ - 1:
				v = minf(v, d[k + NX] + s)
				if i < NX - 1: v = minf(v, d[k + NX + 1] + s2)
				if i > 0: v = minf(v, d[k + NX - 1] + s2)
			d[k] = v
	for k in NX * NZ:
		_keep[k] = 1.0 - smoothstep(0.0, KEEP_FADE, d[k] - SPACING)
	_dist = d


## The mountain mesh's rings and segments show as facets: smoothed over
## about 20 m (three box blurs), where nothing built stands on it.
func _smooth_mountain() -> void:
	var a := _mount.duplicate()
	var b := PackedFloat32Array()
	b.resize(a.size())
	var r := 4
	for pass_ in 3:
		for j in NZ:
			var row := j * NX
			var sum := 0.0
			for i in range(-r, r + 1):
				sum += a[row + clampi(i, 0, NX - 1)]
			for i in NX:
				b[row + i] = sum / (2 * r + 1)
				sum += a[row + mini(i + r + 1, NX - 1)] - a[row + maxi(i - r, 0)]
		for i in NX:
			var sum := 0.0
			for j in range(-r, r + 1):
				sum += b[clampi(j, 0, NZ - 1) * NX + i]
			for j in NZ:
				a[j * NX + i] = sum / (2 * r + 1)
				sum += b[mini(j + r + 1, NZ - 1) * NX + i] - b[maxi(j - r, 0) * NX + i]
	_mount_smooth = a


func _noise(seed: int, octaves: int, fractal := FastNoiseLite.FRACTAL_FBM) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.seed = seed
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.fractal_type = fractal
	n.fractal_octaves = octaves
	n.frequency = 1.0
	return n


func _shape() -> void:
	var hills := _noise(35, 3)
	var flank := _noise(36, 3)
	var wander := _noise(37, 2)
	for j in NZ:
		var z := _z(j)
		for i in NX:
			var x := _x(i)
			var k := j * NX + i
			var ground := _ground[k]
			var r_city := sqrt(x * x + z * z)
			var m := lerpf(_mount_smooth[k], _mount[k], _keep[k])
			# Where on the mountain: t = 0 at the summit, 1 at the foot
			# (on the side facing the city; the back is further out).
			var dx := x - MOUNTAIN_CENTRE.x
			var a := atan2(-z, dx)
			var back := (1.0 - cos(a)) * 0.5
			var edge := MOUNTAIN_RADIUS * (1.0 + back * (0.25 + 0.08 * sin(4.0 * a)))
			var rr := sqrt(dx * dx + z * z)
			var t := rr / edge
			var relief := maxf(m - ground, 0.0)

			# The saddle's flanks: next to the wall a sheer cut face (the
			# box's own), further out a spur of the mountain spreading wider.
			var spur := -INF
			if x < -CITY + 40.0 and x > SADDLE_X0 - 400.0:
				var out := clampf((-x - CITY) / 330.0, 0.0, 1.0)
				var d_out := absf(z) - SADDLE_HW
				var base_w := lerpf(4.0, 260.0, smoothstep(0.0, 1.0, out)) * (0.85 + 0.3 * flank.get_noise_2d(x / 160.0, z / 90.0))
				if d_out > 0.0 and base_w > 0.0:
					var f := clampf(d_out / base_w, 0.0, 1.0)
					# Steep at the top, easing into a scree apron at the foot.
					spur = lerpf(SADDLE_TOP - 1.0, ground, pow(f, 0.62))
					# Into the city wall it must not lean: fade it out by the wall.
					spur = lerpf(ground, spur, smoothstep(CITY + 6.0, CITY + 70.0, r_city))

			# Foothills where the mountain meets the plain. How far out they
			# reach wanders by a few hundred metres round the mountain, so
			# that they do not end on a circle.
			var foot := 0.0
			var beyond := (t - 1.0) * edge + 260.0 * wander.get_noise_2d(x / 900.0, z / 900.0)
			if beyond > -400.0 and beyond < 650.0:
				var bump := 0.5 + 0.5 * hills.get_noise_2d(x / 260.0, z / 260.0)
				var lumps := 0.5 + 0.5 * hills.get_noise_2d(x / 70.0 + 40.0, z / 70.0)
				var reach := 1.0 - smoothstep(-150.0, 420.0 * (0.5 + bump), beyond)
				foot = (26.0 * bump * bump + 6.0 * lumps) * reach * smoothstep(-400.0, -120.0, beyond)
				# Not up against the city wall, and fading out well before
				# villages, roads and walls on the plain (rather than
				# leaving them in hollows).
				foot *= smoothstep(CITY + 30.0, CITY + 260.0, r_city) * smoothstep(10.0, 160.0, _dist[k])
			# (A metre under the plain where they run out, so that they meet
			# it along a smooth line, not a step.)
			var h := maxf(maxf(m, spur), ground + foot - 1.0)
			_m[k] = m
			_spur[k] = spur
			_base[k] = h
			# How much weathering may change it: by how much rock stands
			# above the plain; nothing in the city or the saddle's box, less
			# towards the grid's west edge, where the mountain mesh takes over.
			var allow := smoothstep(2.0, 30.0, maxf(relief, h - ground)) * smoothstep(0.0, EDGE_FADE, x - X0)
			if r_city < CITY or _box[k]:
				allow = 0.0
			_allow[k] = allow


## Weathering: tools/erode_citadel_v2_terrain.py (Python with numpy, through
## Nix) on the shape `_shape` made, before what is built gets its ground
## back. It writes the heights into `_h`, and where scree and snow lie.
func _erode() -> bool:
	var dir := ProjectSettings.globalize_path("res://.godot/citadel_v2_terrain")
	DirAccess.make_dir_recursive_absolute(dir)
	var header := {"nx": NX, "nz": NZ, "spacing": SPACING, "x0": X0, "z0": Z0, "sun_xz": [SUN_XZ.x, SUN_XZ.y], "snow_line": SNOW_LINE, "city": CITY, "fields": true,
			# The mountain is weathered on the grid it was first made on
			# (x from -3072 to 0, z from -2048 to 2048), so that it comes
			# out as it did.
			"mountain": [roundi((-2048.0 - Z0) / SPACING), roundi((2048.0 - Z0) / SPACING), 0, roundi((0.0 - X0) / SPACING)]}
	var f := FileAccess.open(dir.path_join("header.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(header))
	f.close()
	for pair in [["base", _base], ["ground", _ground], ["allow", _allow], ["water", _water], ["built_dist", _dist]]:
		f = FileAccess.open(dir.path_join(pair[0] + ".f32"), FileAccess.WRITE)
		f.store_buffer((pair[1] as PackedFloat32Array).to_byte_array())
		f.close()
	var script := ProjectSettings.globalize_path("res://tools/erode_citadel_v2_terrain.py")
	var out := []
	var code := OS.execute("nix", ["shell", "nixpkgs#python3Packages.numpy", "-c", "python3", "-I", script, dir], out, true)
	for line in out:
		print(String(line).strip_edges())
	if code != 0:
		push_error("terrain: the erosion step failed (it needs Nix, or python3 with numpy: run it by hand on %s)" % dir)
		return false
	_h = _read_grid(dir.path_join("eroded.f32"))
	_scree = _read_grid(dir.path_join("scree.f32"))
	_snow = _read_grid(dir.path_join("snow.f32"))
	_marsh = _read_grid(dir.path_join("marsh.f32"))
	_pools = _read_grid(dir.path_join("pools.f32"))
	return _h.size() == NX * NZ and _scree.size() == NX * NZ and _snow.size() == NX * NZ and _marsh.size() == NX * NZ and _pools.size() == NX * NZ


func _read_grid(path: String) -> PackedFloat32Array:
	return FileAccess.get_file_as_bytes(path).to_float32_array()


## What the weathered mountain becomes where the builders cut it and where
## things are built.
func _finish_shape() -> void:
	for j in NZ:
		var z := _z(j)
		for i in NX:
			var x := _x(i)
			var k := j * NX + i
			var ground := _ground[k]
			var r_city := sqrt(x * x + z * z)
			var m := _m[k]
			var spur := _spur[k]
			var relief := maxf(m - ground, 0.0)
			var base := maxf(maxf(ground, m), spur)
			var h := _h[k]
			# Cut by the builders: the faces of the spur nearest the wall,
			# in terraces.
			var cut := 0.0
			if spur > ground + 2.0:
				cut = (1.0 - smoothstep(CITY + 40.0, CITY + 170.0, r_city)) * smoothstep(0.0, 8.0, spur - ground)
				if cut > 0.0:
					var q := h / 6.0
					var terraced: float = (floor(q) + smoothstep(0.82, 1.0, q - floor(q))) * 6.0
					h = lerpf(h, terraced, cut)
			# What is built keeps its ground; the saddle's top stays the
			# box's, the terrain just under it.
			_nat[k] = h
			# Next to what is built the ground may fall away soon (gullies
			# beside the waterfall), but rises only further off, so that
			# nothing is hidden behind a new ridge.
			var orig := maxf(ground, m)
			var d := _dist[k] - SPACING
			var on_rock := smoothstep(20.0, 150.0, relief)
			var keep := 1.0 - smoothstep(0.0, lerpf(KEEP_FADE_LOW, KEEP_FADE, on_rock), d)
			var rise := smoothstep(0.0, lerpf(KEEP_FADE_LOW, KEEP_RISE, on_rock), d)
			h = orig + minf(h - orig, 0.0) * (1.0 - keep) + maxf(h - orig, 0.0) * rise
			if _box[k]:
				h = minf(maxf(h, base), SADDLE_TOP - 0.4)
			# The streams keep their beds; their banks are what is round them.
			if _water[k] > 0.5:
				h = orig
			# No hill in a race track's way.
			if _cap[k] < INF:
				h = minf(h, maxf(_cap[k], orig + FIELD_FLOOR))
			# Where the mountain mesh is kept, the terrain lies just under it.
			if x < MESH_CUT + SPACING:
				h = m - 0.6
			h = maxf(h, ground - 0.8)
			# Marsh only where it has not been given back to what is built.
			_marsh[k] *= 1.0 - keep
			if _pools[k] > 0.5 and (keep > 0.01 or _marsh[k] < 0.5):
				_pools[k] = 0.0
			_h[k] = h
			_cut[k] = cut * (1.0 - keep)
			_scree[k] *= (1.0 - keep) * (1.0 - _cut[k])
			_snow[k] *= 1.0 - keep


## How hollow each place is, -1 (ridge) .. 1 (hollow): the height smoothed
## over some 30 m less the height, in units of 5 m, plus the same over some
## 250 m in units of 60 m (so that whole valleys lie a little in shade and
## whole spurs catch the light). The shader darkens the hollows (gullies,
## the foot of a face) and lightens the ridges.
func _find_cavity() -> void:
	var near := _box_blur(_h, 6)
	var wide := _box_blur(_h, 60)
	for k in _h.size():
		# (Fading out where the terrain comes down to the plain, so that its
		# foot shows no dark line where it meets the plain's ground.)
		var c := (near[k] - _h[k]) / 5.0 + (wide[k] - _h[k]) / 60.0
		# (Only on the mountain and its foothills, where they are weathered:
		# on the fields it would darken every dell and valley floor, and not
		# the plain where it shows by what is built.)
		_cavity[k] = clampf(c, -1.0, 1.0) * smoothstep(1.0, 12.0, _h[k] - _ground[k]) * smoothstep(0.0, 0.3, _allow[k])


## `src` blurred by a box of 2 r + 1 samples, twice.
func _box_blur(src: PackedFloat32Array, r: int) -> PackedFloat32Array:
	var a := src.duplicate()
	var b := PackedFloat32Array()
	b.resize(a.size())
	for pass_ in 2:
		for j in NZ:
			var row := j * NX
			var sum := 0.0
			for i in range(-r, r + 1):
				sum += a[row + clampi(i, 0, NX - 1)]
			for i in NX:
				b[row + i] = sum / (2 * r + 1)
				sum += a[row + mini(i + r + 1, NX - 1)] - a[row + maxi(i - r, 0)]
		for i in NX:
			var sum := 0.0
			for j in range(-r, r + 1):
				sum += b[clampi(j, 0, NZ - 1) * NX + i]
			for j in NZ:
				a[j * NX + i] = sum / (2 * r + 1)
				sum += b[mini(j + r + 1, NZ - 1) * NX + i] - b[maxi(j - r, 0) * NX + i]
	return a


## Name the built things the shaping would otherwise have raised the ground
## round by more than 3 m: they stand in hollows (or keep the ground they
## had on the mountain).
func _report_kept(map: Node) -> void:
	var stack: Array[Node] = [map]
	var lines := []
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node != map and String(node.name) in NOT_BUILT:
			continue
		for child in node.get_children():
			stack.append(child)
		if not (node is GeometryInstance3D):
			continue
		var box := (node as GeometryInstance3D).global_transform * (node as GeometryInstance3D).get_aabb()
		if not _touches(box):
			continue
		var worst := 0.0
		var at := Vector2.ZERO
		var i0 := clampi(floori((box.position.x - X0) / SPACING), 0, NX - 1)
		var i1 := clampi(ceili((box.end.x - X0) / SPACING), 0, NX - 1)
		var j0 := clampi(floori((box.position.z - Z0) / SPACING), 0, NZ - 1)
		var j1 := clampi(ceili((box.end.z - Z0) / SPACING), 0, NZ - 1)
		for j in range(j0, j1 + 1, maxi(1, (j1 - j0) / 16)):
			for i in range(i0, i1 + 1, maxi(1, (i1 - i0) / 16)):
				var k := j * NX + i
				if _built[k] and _nat[k] - maxf(_ground[k], _mount[k]) > worst:
					worst = _nat[k] - maxf(_ground[k], _mount[k])
					at = Vector2(_x(i), _z(j))
		if worst > 3.0:
			lines.append("  %s (%.0f m, at %.0f, %.0f)" % [map.get_path_to(node), worst, at.x, at.y])
	print("terrain: %d built things keep their ground where it would have risen:" % lines.size())
	for l in lines.slice(0, 40):
		print(l)


## Holes where the terrain would not stand above the plain, and in the
## city and the saddle box. Returns the hole mask.
func _finish() -> PackedByteArray:
	var low := PackedByteArray()
	low.resize(NX * NZ)
	for j in NZ:
		var z := _z(j)
		for i in NX:
			var x := _x(i)
			var k := j * NX + i
			if x * x + z * z < CITY * CITY or _box[k]:
				low[k] = 1
				_h[k] = minf(_h[k], _ground[k] - 0.8)
			elif _h[k] < _ground[k] + 0.3:
				# Not where it would lie on the plain's ground: it goes under
				# it, steadily (from 0.3 m over it, passing it at 0.15 m), so
				# that where the hole round something built begins there is
				# no step.
				low[k] = 1
				_h[k] = _ground[k] + 2.0 * (_h[k] - _ground[k]) - 0.3
	# A hole where nothing within two samples stands above the plain; the
	# rest of the low ground dips under it.
	var holes := PackedByteArray()
	holes.resize(NX * NZ)
	for j in NZ:
		for i in NX:
			var k := j * NX + i
			if not low[k]:
				continue
			var hole := 1
			for dj in range(-2, 3):
				for di in range(-2, 3):
					var jj := j + dj
					var ii := i + di
					if jj >= 0 and jj < NZ and ii >= 0 and ii < NX and not low[jj * NX + ii]:
						hole = 0
			holes[k] = hole
	# Check: under everything built, the ground is what it was (or a hole,
	# where the plain shows).
	var off := 0
	for k in NX * NZ:
		if _built[k] and not holes[k] and _h[k] > _ground[k] + 0.05 and absf(_h[k] - maxf(_ground[k], _mount[k])) > 0.05:
			off += 1
	print("terrain: %d samples under built things off their old ground by more than 5 cm" % off)
	return holes


## The trees and hedges near the city: they are set on the new ground
## (`_lift_vegetation`). Hedges are first cut into pieces of at most
## HEDGE_PIECE m along them.
func _read_vegetation() -> void:
	_veg = (load(VEGETATION) as PackedScene).instantiate() as Node3D
	var cut := 0
	for group: String in ["Trees", "Hedges"]:
		var holder := _veg.get_node_or_null(group)
		if holder == null:
			continue
		for node in holder.find_children("*", "GeometryInstance3D", true, false):
			var xf := _within(node, _veg)
			if node is MultiMeshInstance3D:
				var mm := (node as MultiMeshInstance3D).multimesh
				if mm == null or not _touches(xf * mm.get_aabb()):
					continue
				_veg_items.append([node, -1, xf])
			elif node is MeshInstance3D and (node as MeshInstance3D).mesh:
				var mi := node as MeshInstance3D
				if not _touches(xf * mi.get_aabb()):
					continue
				var mesh := _cut_long(mi.mesh, xf)
				if mesh != mi.mesh:
					mi.mesh = mesh
					# (Cut again: what was lifted is lifted again, from the
					# pieces' own heights, which it was never cut at before.)
					mi.remove_meta(LIFT)
					cut += 1
				_veg_items.append([node, -1, xf])
	print("terrain: %d trees and hedges near the city (%d hedges cut into %.0f m pieces)" % [_veg_items.size(), cut, HEDGE_PIECE])


## `node`'s transform in `top`'s space.
static func _within(node: Node, top: Node) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var n := node
	while n != null and n != top:
		if n is Node3D:
			xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf


## How much the trees and hedges have been lifted, as metadata on their
## nodes (per instance, or per vertex of a hedge): the next run takes it off
## before lifting them afresh, so that running the tool again moves them
## only by what has changed.
const LIFT := &"terrain_lift"


## How much the ground at (x, z) is raised over what everything was first
## set on (the plain, or the mountain mesh: as the tool keeps it under what
## is built): the new terrain, where it stands over them.
func _lift_at(x: float, z: float, holes: PackedByteArray) -> float:
	var g := _sample(_ground, x, z)
	var first := maxf(g, _sample(_mount, x, z))
	var i := clampi(roundi((x - X0) / SPACING), 0, NX - 1)
	var j := clampi(roundi((z - Z0) / SPACING), 0, NZ - 1)
	var now := g if holes[j * NX + i] else maxf(g, _sample(_h, x, z))
	# Where the mountain mesh is kept, it is what is drawn.
	if x < MESH_CUT + SPACING:
		now = maxf(now, _sample(_mount, x, z))
	return maxf(now, first) - first


## `grid` at (x, z), between its samples.
func _sample(grid: PackedFloat32Array, x: float, z: float) -> float:
	var fx := clampf((x - X0) / SPACING, 0.0, NX - 1.001)
	var fz := clampf((z - Z0) / SPACING, 0.0, NZ - 1.001)
	var i := floori(fx)
	var j := floori(fz)
	var tx := fx - i
	var tz := fz - j
	var k := j * NX + i
	return lerpf(lerpf(grid[k], grid[k + 1], tx), lerpf(grid[k + NX], grid[k + NX + 1], tx), tz)


## `mesh` with every triangle that is longer than HEDGE_PIECE m (level)
## halved across its longest side until none is; `mesh` itself if none was.
static func _cut_long(mesh: Mesh, xf: Transform3D) -> Mesh:
	var any := false
	var out := ArrayMesh.new()
	for s in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		if index.is_empty():
			index = PackedInt32Array(range(verts.size()))
		var keys := [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_COLOR]
		# Vertices as lists of what they carry, to lerp.
		var pool: Array = []
		for v in verts.size():
			var item := []
			for key in keys:
				var a = arrays[key]
				item.append(a[v] if a != null and (a as Variant).size() > v else null)
			pool.append(item)
		var tris: Array = []
		for t in range(0, index.size(), 3):
			tris.append([index[t], index[t + 1], index[t + 2]])
		var done: Array = []
		# A side halved once is halved at the same new vertex for both its
		# triangles.
		var halves := {}
		while not tris.is_empty():
			var tri: Array = tris.pop_back()
			var longest := -1
			var best := HEDGE_PIECE
			for e in 3:
				var a: Vector3 = xf * (pool[tri[e]][0] as Vector3)
				var b: Vector3 = xf * (pool[tri[(e + 1) % 3]][0] as Vector3)
				var level := Vector2(a.x - b.x, a.z - b.z).length()
				if level > best:
					best = level
					longest = e
			if longest < 0:
				done.append(tri)
				continue
			any = true
			var ia: int = tri[longest]
			var ib: int = tri[(longest + 1) % 3]
			var ic: int = tri[(longest + 2) % 3]
			var side := Vector2i(mini(ia, ib), maxi(ia, ib))
			if halves.has(side):
				var known: int = halves[side]
				tris.append([ia, known, ic])
				tris.append([known, ib, ic])
				continue
			var mid := []
			for f in keys.size():
				var va = pool[ia][f]
				var vb = pool[ib][f]
				if va == null or vb == null:
					mid.append(null)
				elif va is Vector3:
					mid.append(((va as Vector3) + (vb as Vector3)) * 0.5 if f == 0 else ((va as Vector3) + (vb as Vector3)).normalized())
				else:
					mid.append(lerp(va, vb, 0.5))
			pool.append(mid)
			var im := pool.size() - 1
			halves[side] = im
			tris.append([ia, im, ic])
			tris.append([im, ib, ic])
		var na := []
		na.resize(Mesh.ARRAY_MAX)
		for f in keys.size():
			var key: int = keys[f]
			if arrays[key] == null:
				continue
			var packed: Variant = (arrays[key] as Variant).duplicate()
			packed.resize(0)
			for item: Array in pool:
				packed.append(item[f])
			na[key] = packed
		var ni := PackedInt32Array()
		for tri: Array in done:
			ni.append_array(PackedInt32Array(tri))
		na[Mesh.ARRAY_INDEX] = ni
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, na)
		out.surface_set_material(s, mesh.surface_get_material(s))
	return out if any else mesh


## Move the trees and hedges near the city by as much as the ground under
## them has changed, and save areas/Vegetation.scn.
func _lift_vegetation(holes: PackedByteArray) -> void:
	if _veg == null:
		return
	var moved := 0
	var most := 0.0
	for item: Array in _veg_items:
		var node: Node = item[0]
		var xf: Transform3D = item[2]
		var up_local := xf.basis.inverse() * Vector3.UP
		var before: PackedFloat32Array = node.get_meta(LIFT, PackedFloat32Array())
		var lifts := PackedFloat32Array()
		if node is MultiMeshInstance3D:
			# Through the buffer: with no graphics (headless, as the tool
			# runs) a multimesh hands out no instance transforms and takes
			# none. Each instance's record starts with its transform as
			# three rows of four, the origin last in each row.
			var mm := (node as MultiMeshInstance3D).multimesh
			var buf := mm.buffer
			var stride := buf.size() / maxi(mm.instance_count, 1)
			lifts.resize(mm.instance_count)
			for i in mm.instance_count:
				var at := i * stride
				var origin := Vector3(buf[at + 3], buf[at + 7], buf[at + 11])
				var had := before[i] if i < before.size() else 0.0
				var p := xf * origin
				var lift := _lift_at(p.x, p.z, holes)
				lifts[i] = lift
				if absf(lift - had) > 0.005:
					var d := up_local * (lift - had)
					buf[at + 3] += d.x
					buf[at + 7] += d.y
					buf[at + 11] += d.z
					moved += 1
				most = maxf(most, absf(lift))
			mm.buffer = buf
		else:
			var mesh := (node as MeshInstance3D).mesh as ArrayMesh
			var out := ArrayMesh.new()
			var n := 0
			for s in mesh.get_surface_count():
				var arrays := mesh.surface_get_arrays(s)
				var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				for v in verts.size():
					var had := before[n] if n < before.size() else 0.0
					var p := xf * verts[v]
					var lift := _lift_at(p.x, p.z, holes)
					lifts.append(lift)
					n += 1
					verts[v] += up_local * (lift - had)
					most = maxf(most, absf(lift))
				arrays[Mesh.ARRAY_VERTEX] = verts
				out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
				out.surface_set_material(s, mesh.surface_get_material(s))
			(node as MeshInstance3D).mesh = out
			moved += 1
		node.set_meta(LIFT, lifts)
	var scene := PackedScene.new()
	scene.pack(_veg)
	# Compressed, as v2's bake saves it (several times smaller).
	var err := ResourceSaver.save(scene, VEGETATION, ResourceSaver.FLAG_COMPRESS)
	print("terrain: %d trees and hedges set on the new ground (up to %.1f m), %s saved: %s" % [moved, most, VEGETATION, error_string(err)])
	_veg.free()


## The marsh pools' water: a flat face over each pool sample (and one more
## round it, under the banks), POOL_LEVEL m over the plain, drawn as the
## plain's streams are. Written to `marsh_water.res` (none: removed).
func _save_pools(map: Node, holes: PackedByteArray) -> void:
	var material: Material = null
	for node in map.find_children("*", "MeshInstance3D", true, false):
		if _is_water(node as MeshInstance3D) and String(node.name) != "water":
			var mi := node as MeshInstance3D
			material = mi.material_override if mi.material_override else mi.mesh.surface_get_material(0)
			break
	var wet := PackedByteArray()
	wet.resize(NX * NZ)
	var count := 0
	for j in range(1, NZ - 1):
		for i in range(1, NX - 1):
			var k := j * NX + i
			if _pools[k] > 0.5 and not holes[k]:
				count += 1
				for d in [0, 1, -1, NX, -NX]:
					wet[k + d] = 1
	var path := OUT + "marsh_water.res"
	if count == 0 or material == null:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		print("terrain: no marsh pools")
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	var h := SPACING * 0.5
	for j in NZ:
		var i := 0
		while i < NX:
			if not wet[j * NX + i]:
				i += 1
				continue
			var start := i
			while i < NX and wet[j * NX + i]:
				i += 1
			# One strip from `start` to `i - 1` along the row.
			var x0 := _x(start) - h
			var x1 := _x(i - 1) + h
			var z0 := _z(j) - h
			var z1 := _z(j) + h
			var corners := [Vector3(x0, 0, z0), Vector3(x1, 0, z0), Vector3(x1, 0, z1), Vector3(x0, 0, z1)]
			for c in 4:
				corners[c].y = _sample(_ground, corners[c].x, corners[c].z) + POOL_LEVEL
			for c: int in [0, 1, 2, 0, 2, 3]:
				st.set_uv(Vector2(corners[c].x, corners[c].z))
				st.add_vertex(corners[c])
	var mesh := st.commit()
	mesh.surface_set_material(0, material)
	ResourceSaver.save(mesh, path)
	print("terrain: marsh pools on %d samples (%.1f ha), %d triangles" % [count, count * SPACING * SPACING / 10000.0, mesh.surface_get_array_len(0) / 3])


## The mountain mesh, less the triangles the terrain replaces.
func _save_mountain_back(mountain: MeshInstance3D) -> void:
	var src := mountain.mesh
	var arrays := src.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var kept := PackedInt32Array()
	var xf := mountain.global_transform
	for t in range(0, index.size(), 3):
		var west := false
		for c in 3:
			if (xf * verts[index[t + c]]).x < MESH_CUT:
				west = true
		if west:
			kept.append_array([index[t], index[t + 1], index[t + 2]])
	arrays[Mesh.ARRAY_INDEX] = kept
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, src.surface_get_material(0))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	ResourceSaver.save(mesh, OUT + "mountain_back.res")
	print("terrain: mountain mesh kept west of x = %.0f: %d of %d triangles" % [MESH_CUT, kept.size() / 3, index.size() / 3])


func _save_terrain(holes: PackedByteArray) -> void:
	var dir := ProjectSettings.globalize_path(DATA_DIR)
	DirAccess.make_dir_recursive_absolute(dir)
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	var hb := PackedByteArray()
	hb.resize(NX * NZ * 4)
	var cb := PackedByteArray()
	cb.resize(NX * NZ * 4)
	var col := PackedByteArray()
	col.resize(NX * NZ * 4)
	# Control: the auto bit (bit 0), the hole bit (bit 2), and how much
	# marsh in the blend's eight bits (14 to 21; the shader paints no
	# textures, so it reads them as the marsh).
	for k in NX * NZ:
		hb.encode_float(k * 4, _h[k])
		cb.encode_u32(k * 4, 0x1 | (0x4 if holes[k] else 0) | (roundi(255.0 * clampf(_marsh[k], 0.0, 1.0)) << 14))
		col[k * 4] = roundi(255.0 * (1.0 - _cut[k]))
		col[k * 4 + 1] = roundi(255.0 * (1.0 - _snow[k]))
		col[k * 4 + 2] = roundi(255.0 * (1.0 - _scree[k]))
		col[k * 4 + 3] = roundi(255.0 * (0.5 + 0.5 * _cavity[k]))
	var himg := Image.create_from_data(NX, NZ, false, Image.FORMAT_RF, hb)
	var cimg := Image.create_from_data(NX, NZ, false, Image.FORMAT_RF, cb)
	var colimg := Image.create_from_data(NX, NZ, false, Image.FORMAT_RGBA8, col)
	# The colour map is read as sRGB: store the masks so that they come out
	# linear (alpha is linear already).
	colimg.linear_to_srgb()
	var terrain: Node3D = ClassDB.instantiate("Terrain3D")
	terrain.name = "Terrain3D"
	terrain.set("region_size", REGION)
	terrain.set("vertex_spacing", SPACING)
	terrain.set("data_directory", DATA_DIR)
	terrain.set("collision_mode", 0)
	terrain.set("free_editor_textures", false)
	root.add_child(terrain)
	await process_frame
	terrain.set("region_size", REGION)
	terrain.set("collision_mode", 0)
	var data = terrain.get("data")
	data.import_images([himg, cimg, colimg], Vector3(X0, 0.0, Z0), 0.0, 1.0)
	# Regions that are all hole are dropped.
	var dropped := 0
	for region in data.get_regions_active():
		var control: Image = region.get("control_map")
		var any := false
		var bytes := control.get_data()
		for k in range(0, bytes.size(), 4):
			if (bytes.decode_u32(k) & 0x4) == 0:
				any = true
				break
		if not any:
			data.remove_region(region, false)
			dropped += 1
	data.update_maps()
	data.save_directory(DATA_DIR)
	print("terrain: %d regions saved (%d all hole, dropped), heights %s" % [data.get_region_count(), dropped, data.get_height_range()])
	await _save_scene(terrain)


## The scenes: `terrain/terrain3d.tscn`, the Terrain3D with the shader, no
## collision of its own (the drone gets the heights from terrain.gd),
## nothing drawn outside the regions; and `terrain.tscn`, which
## citadel_v2.tscn instances, a node with terrain.gd that puts the first in
## when the plugin is there (so that without it v2 loads all the same).
func _save_scene(terrain: Node3D) -> void:
	terrain.name = "Terrain"
	terrain.set("collision_mode", 0)
	terrain.set("free_editor_textures", false)
	var mat = terrain.get("material")
	mat.set("world_background", 0)
	mat.set("auto_shader_enabled", true)
	mat.set("shader_override_enabled", true)
	mat.set("shader_override", load(OUT + "terrain.gdshader"))
	# One plain texture, which the shader does not use: with none, Terrain3D
	# shows its checkerboard in place of the shader.
	var img := Image.create(64, 64, true, Image.FORMAT_RGBA8)
	img.fill(Color(1, 1, 1, 0.5))
	img.generate_mipmaps()
	ResourceSaver.save(ImageTexture.create_from_image(img), OUT + "plain.res")
	img.fill(Color(0.5, 0.5, 1.0, 0.5))
	img.generate_mipmaps()
	ResourceSaver.save(ImageTexture.create_from_image(img), OUT + "plain_normal.res")
	var tex = ClassDB.instantiate("Terrain3DTextureAsset")
	tex.set("name", "plain")
	tex.set("albedo_texture", load(OUT + "plain.res"))
	tex.set("normal_texture", load(OUT + "plain_normal.res"))
	var assets = ClassDB.instantiate("Terrain3DAssets")
	assets.set("texture_list", [tex])
	terrain.set("assets", assets)
	mat.set("show_checkered", false)
	await process_frame
	mat.call("set_shader_param", "noise_tex", load("res://maps/citadel_v2/materials/noise_tex_1.tres"))
	mat.call("set_shader_param", "detail_albedo", load("res://maps/citadel/fancy/cliff_albedo.jpg"))
	mat.call("set_shader_param", "detail_normal", load("res://maps/citadel/fancy/cliff_normal.jpg"))
	root.remove_child(terrain)
	var scene := PackedScene.new()
	scene.pack(terrain)
	ResourceSaver.save(scene, TERRAIN_SCENE)
	terrain.free()
	var holder := Node3D.new()
	holder.name = "Terrain3D"
	holder.set_script(load(OUT + "terrain.gd"))
	holder.set("mountain_back", load(OUT + "mountain_back.res"))
	if ResourceLoader.exists(OUT + "marsh_water.res"):
		var pools := MeshInstance3D.new()
		pools.name = "Marsh_water"
		pools.mesh = load(OUT + "marsh_water.res")
		pools.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pools.add_to_group("no_collision")
		holder.add_child(pools)
		pools.owner = holder
	scene = PackedScene.new()
	scene.pack(holder)
	ResourceSaver.save(scene, SCENE)
	holder.free()
	print("terrain: wrote ", TERRAIN_SCENE, " and ", SCENE)


## A picture to look at: hill shading, holes dark red, cut blue, scree yellow.
func _preview(path: String, holes: PackedByteArray) -> void:
	var w := NX / 2
	var hh := NZ / 2
	var img := Image.create(w, hh, false, Image.FORMAT_RGB8)
	var light := Vector3(-1.0, 1.4, -0.6).normalized()
	for j in range(1, hh - 1):
		for i in range(1, w - 1):
			var k := (2 * j) * NX + 2 * i
			var nx := (_h[k - 2] - _h[k + 2]) / (4.0 * SPACING)
			var nz := (_h[k - 2 * NX] - _h[k + 2 * NX]) / (4.0 * SPACING)
			var shade := clampf(Vector3(nx, 1.0, nz).normalized().dot(light), 0.0, 1.0)
			var c := Color(shade, shade, shade)
			if holes[k]:
				c = Color(0.3 * shade + 0.2, 0.1, 0.1)
			else:
				c = c.lerp(Color(0.2, 0.4, 1.0), _cut[k] * 0.6).lerp(Color(1.0, 0.85, 0.2), _scree[k] * 0.5)
				c = c.lerp(Color(0.1, 0.9, 0.2), _keep[k] * 0.5)
				c = c.lerp(Color(0.2, 0.6, 0.55), _marsh[k] * 0.6)
				if _pools[k] > 0.5:
					c = Color(0.1, 0.25, 0.7)
			img.set_pixel(i, j, c)
	img.save_png(path)
