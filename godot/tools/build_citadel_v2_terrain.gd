extends SceneTree
## Shapes Citadel v2's mountain and the saddle outside the city wall as a
## Terrain3D height map (needs the plugin: scripts/build-terrain3d.sh):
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
## of REGION samples (1024 m).
const SPACING := 2.0
const REGION := 512
const X0 := -3072.0
const Z0 := -2048.0
const NX := 1536
const NZ := 2048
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

## Nodes whose meshes are the ground being shaped, or not on it.
const NOT_BUILT := ["Mountain", "Range", "Ground", "water", "rock", "Courses", "Ground_cover", "Terrain3D", "Sun", "Environment"]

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


func _initialize() -> void:
	if not ClassDB.class_exists("Terrain3D"):
		push_error("terrain: Terrain3D is not built: run scripts/build-terrain3d.sh")
		quit(1)
		return
	var t0 := Time.get_ticks_msec()
	var n := NX * NZ
	for a: PackedFloat32Array in [_ground, _mount, _keep, _h, _cut, _scree, _snow, _nat, _cavity, _base, _allow, _m, _spur]:
		a.resize(n)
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
	var count := _mark_built(map)
	_spread_keep()
	_smooth_mountain()
	print("terrain: %d built things kept, %.1f s" % [count, (Time.get_ticks_msec() - t0) / 1000.0])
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
		await _save_terrain(holes)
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
			if _footprint(mi.mesh.get_faces(), mi.global_transform):
				count += 1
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
	var header := {"nx": NX, "nz": NZ, "spacing": SPACING, "x0": X0, "z0": Z0, "sun_xz": [SUN_XZ.x, SUN_XZ.y], "snow_line": SNOW_LINE, "city": CITY}
	var f := FileAccess.open(dir.path_join("header.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(header))
	f.close()
	for pair in [["base", _base], ["ground", _ground], ["allow", _allow]]:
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
	return _h.size() == NX * NZ and _scree.size() == NX * NZ and _snow.size() == NX * NZ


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
			# Where the mountain mesh is kept, the terrain lies just under it.
			if x < MESH_CUT + SPACING:
				h = m - 0.6
			h = maxf(h, ground - 0.8)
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
		_cavity[k] = clampf(c, -1.0, 1.0) * smoothstep(1.0, 12.0, _h[k] - _ground[k])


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
				# Not where it would lie on the plain's ground.
				low[k] = 1
				_h[k] = minf(_h[k], _ground[k] - 0.3)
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
	# Control: the auto bit (bit 0), and the hole bit (bit 2).
	for k in NX * NZ:
		hb.encode_float(k * 4, _h[k])
		cb.encode_u32(k * 4, 0x1 | (0x4 if holes[k] else 0))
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
			img.set_pixel(i, j, c)
	img.save_png(path)
