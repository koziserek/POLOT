extends RefCounted
## Citadel houses assembled from two bought kits of modular pieces: the
## Medieval Village Kit for tiers 1 to 3 and the country outside, the Gothic
## City Kit for tiers 4 to 7. The kits are not part of the repository (their
## licence forbids passing them on): they are looked for under
## `res://fab_assets/`, and without them `citadel_houses.gd` draws the houses
## itself as before.
##
## Both kits are 2 m wide wall pieces and 2 m lengths of roof for a building
## 4 m across (glTF frame: a wall runs along +X with its outside to +Z; a
## roof slope has its pivot on the ridge). A greybox block is 9 to 20 m long
## and about 10 m deep, so it becomes a row of narrow houses side by side,
## each with its gable to the street and its ridge running back through the
## block. Out in the country a block becomes one cottage with the ridge
## along it. Pieces are stretched a little to fill the block exactly.
##
## Every piece is one instance in a MultiMesh, sorted into squares of ground.
## Beyond `REACH` a square's pieces are drawn pared down: fewer triangles, no
## ironwork, the same materials.

const GOTHIC := "res://fab_assets/gothic_city_kit/glTF/"
const VILLAGE := "res://fab_assets/medieval_village_kit/glTF/"
const STEP := 35.56
## Side of a square of ground, m, and how far off its pieces are drawn whole.
## Past that they are the same pieces pared down (see `_far_mesh`): drawing
## all of them whole from anywhere is 110 million triangles.
const CELL := 64.0
const REACH := 340.0
const MARGIN := 12.0

## Wall and roof sets. `rise` is the ridge above the wall top and `over` the
## eave beyond the wall line, for a house 4 m across; `verge` how far a
## roof's edge piece reaches past the gable wall.
const SETS := {
	"stone": {"dir": VILLAGE, "plain": "Wall_Stone", "window": "Wall_Stone_Window", "door": "Wall_Stone_Door",
			"corner": "Corner_Stone", "gable": "Gable_Stone_4m", "turn": true, "wall": Color(0.36, 0.34, 0.30)},
	"timber": {"dir": VILLAGE, "plain": "Wall_Timber", "window": "Wall_Timber_Window", "door": "Wall_Timber_Door",
			"corner": "Corner_Timber", "gable": "Gable_Timber_4m", "turn": true, "wall": Color(0.62, 0.56, 0.44)},
	"plank": {"dir": VILLAGE, "plain": "Wall_Plank", "window": "Wall_Plank_Window", "door": "Wall_Plank_Door",
			"corner": "Corner_Timber", "gable": "Gable_Plank_4m", "turn": true, "wall": Color(0.26, 0.19, 0.13)},
	"house": {"dir": GOTHIC, "plain": "Wall_Plain", "window": "Wall_House_Window", "door": "Wall_House_Door",
			"corner": "Corner_Pier", "gable": "Gable_House", "turn": false, "wall": Color(0.66, 0.65, 0.62)},
	"hall": {"dir": GOTHIC, "plain": "Wall_Plain", "window": "Wall_Lancet", "door": "Wall_Door",
			"corner": "Corner_Pier", "gable": "Gable_Steep", "turn": false, "wall": Color(0.66, 0.65, 0.62)},
}
const ROOFS := {
	"slate": {"dir": VILLAGE, "slope": "Roof_Slate", "edge": "Roof_Slate_Edge", "ridge": "Roof_Slate_Ridge",
			"rise": 2.33, "over": 0.61, "verge": 0.45, "chimney": "Chimney", "chimney_at": Vector3(0.0, 0.4, -3.0),
			"color": Color(0.16, 0.17, 0.19)},
	"tile": {"dir": VILLAGE, "slope": "Roof_Tile", "edge": "Roof_Tile_Edge", "ridge": "Roof_Tile_Ridge",
			"rise": 2.32, "over": 0.62, "verge": 0.45, "chimney": "Chimney", "chimney_at": Vector3(0.0, 0.4, -3.0),
			"color": Color(0.40, 0.20, 0.13)},
	"thatch": {"dir": VILLAGE, "slope": "Roof_Thatch", "edge": "Roof_Thatch_Edge", "ridge": "Roof_Thatch_Ridge",
			"rise": 2.75, "over": 0.76, "verge": 0.45, "chimney": "Chimney", "chimney_at": Vector3(0.0, 0.4, -3.0),
			"color": Color(0.42, 0.35, 0.21)},
	"steep": {"dir": GOTHIC, "slope": "Roof_Steep", "edge": "Roof_Steep_Edge", "ridge": "Roof_Steep_Ridge",
			"rise": 4.07, "over": 0.64, "verge": 0.2, "chimney": "Chimney_Stack", "chimney_at": Vector3(0.0, 0.9, -3.3),
			"color": Color(0.15, 0.16, 0.19)},
}
## For each kind of block: storey height of its kit, [[ground walls, upper
## walls, weight] ...] and [[roof, weight] ...], for the village kit and for
## the gothic one.
const VILLAGE_MIX := {
	"dwelling": [[["stone", "timber", 5], ["stone", "stone", 3], ["timber", "timber", 2]], [["slate", 4], ["tile", 5], ["thatch", 1]]],
	"shop": [[["stone", "timber", 6], ["timber", "timber", 3]], [["tile", 6], ["slate", 2]]],
	"workshop": [[["stone", "plank", 4], ["stone", "stone", 3], ["plank", "plank", 3]], [["tile", 4], ["slate", 3], ["thatch", 2]]],
	"storage": [[["stone", "plank", 5], ["stone", "stone", 5]], [["slate", 5], ["tile", 3]]],
	"rural": [[["stone", "stone", 5], ["stone", "timber", 3], ["timber", "timber", 2]], [["thatch", 8], ["tile", 2]]],
	"farms": [[["stone", "plank", 4], ["plank", "plank", 4], ["stone", "stone", 2]], [["thatch", 8], ["slate", 1]]],
	"": [[["stone", "stone", 6], ["stone", "timber", 4]], [["slate", 6], ["tile", 3]]],
}
const GOTHIC_MIX := {
	"civic": [[["hall", "hall", 1]], [["steep", 1]]],
	"citadel": [[["hall", "hall", 1]], [["steep", 1]]],
	"": [[["house", "house", 1]], [["steep", 1]]],
}

var map: Node3D
var rng := RandomNumberGenerator.new()
var _meshes := {}
## Square of ground -> {piece path -> [Transform3D ...]}.
var _cells := {}
var _far_meshes := {}
## Small things (lanterns, barrels, benches): square of ground -> {piece ->
## [Transform3D ...]}. Drawn whole, with shadows, as far as `PROP_REACH`.
var _props := {}
const PROP_REACH := 230.0
## Trees of the bought packs, kept apart from the props: [cell] -> {piece: [Transform3D]}.
var _trees := {}
var _face_counts := {}
const TREE_REACH := 1000.0
const LEAF_FILL := 2.5
## Where the houses' doors are: [[foot of the door, the way out of it] ...].
var doors: Array = []
## Square of ground -> SurfaceTool of the shapes that cast the shadows: the
## pieces themselves cast none, which spares drawing them four more times.
var _shade := {}
## Roofs, for the simulator.
var _solid := PackedVector3Array()
var pieces := 0


## The environment variable POLOT_NO_KITS turns them off, to compare.
static func available() -> bool:
	return not OS.has_environment("POLOT_NO_KITS") and ResourceLoader.exists(GOTHIC + "Wall_Plain.gltf") and ResourceLoader.exists(VILLAGE + "Wall_Stone.gltf")


func _init(the_map: Node3D) -> void:
	map = the_map
	rng.seed = 29


## Which kit a house at `c` is built from.
static func gothic_at(c: Vector3) -> bool:
	return Vector2(c.x, c.z).length() < 300.0 and c.y > STEP * 2.5


static func _pick(options: Array, roll: float) -> Array:
	var total := 0.0
	for o: Array in options:
		total += o[-1]
	var at := roll * total
	for o: Array in options:
		at -= o[-1]
		if at <= 0.0:
			return o
	return options[-1]


## Build the house `h` (see citadel_houses.gd: c, a, b, ha, hb, eave, kind,
## sid) and return how far its ridge stands above its eave. `country` is a
## house standing by itself out on the land; `h` is narrowed to the cottage
## that is built.
func add_house(h: Dictionary, country: bool) -> float:
	var c: Vector3 = h["c"]
	var a: Vector3 = h["a"]
	var b: Vector3 = h["b"]
	var ha: float = h["ha"]
	var hb: float = h["hb"]
	var eave: float = h["eave"]
	var kind: String = h["kind"]
	var gothic := gothic_at(c)
	var mixes: Dictionary = GOTHIC_MIX if gothic else VILLAGE_MIX
	var mix: Array = mixes.get(kind, mixes[""])
	var storey := 5.0 if gothic else 3.0
	var floors := maxi(1, roundi(eave / storey))
	var rise := 0.0
	if country and hb < 5.0:
		# One cottage, ridge along the block, no more than 5 m across.
		var across := minf(hb * 2.0, 5.0)
		h["hb"] = across * 0.5
		var q := a.cross(Vector3.UP)
		var origin := c - a * ha - q * (-across * 0.5)
		rise = _unit(origin, a, q, ha * 2.0, across, eave, floors, storey, mix, true, true)
	else:
		# A row of houses, gables to the street.
		var big := hb > 8.0
		var count := maxi(1, roundi(ha * 2.0 / (6.2 if big else (4.8 if gothic else 4.5))))
		var across := ha * 2.0 / count
		var q := b.cross(Vector3.UP)
		var side := signf(q.dot(a))
		for i in count:
			var from := -ha + i * across
			var origin := c - b * hb + a * (from + across if side > 0.0 else from)
			# The kit's "front" (z = 0) is at the far end of the slot when q runs along a.
			var first := i == (count - 1 if side > 0.0 else 0)
			var last := i == (0 if side > 0.0 else count - 1)
			rise = maxf(rise, _unit(origin, b, q, hb * 2.0, across, eave, floors, storey, mix, first, last))
	return rise


## One house. Its foot is the rectangle from `origin` along `r` (the ridge's
## direction) for `length` and against `q` for `across`. `front` and `back`
## say whether the long sides (at `origin`, and `across` away) are open to
## the air rather than against the next house of the row.
func _unit(origin: Vector3, r: Vector3, q: Vector3, length: float, across: float, eave: float, floors: int, storey: float, mix: Array, front: bool, back: bool) -> float:
	var walls: Array = _pick(mix[0], rng.randf())
	var roof: Dictionary = ROOFS[_pick(mix[1], rng.randf())[0]]
	var bays := maxi(1, roundi(length / 2.0))
	var sx := length / (bays * 2.0)
	var sz := across / 4.0
	var sy := eave / (floors * storey)
	var kit_len := bays * 2.0
	var wall_frame := Transform3D(Basis(r * sx, Vector3.UP * sy, q * sz), origin)
	var roof_frame := Transform3D(Basis(r * sx, Vector3.UP * sz, q * sz), origin + Vector3.UP * eave)

	for f in floors:
		var kit: Dictionary = SETS[walls[0] if f == 0 else walls[1]]
		var dir: String = kit["dir"]
		var y := f * storey
		# The two gable ends: two pieces each.
		var door_left := rng.randi() % 2
		var door_right := rng.randi() % 2
		if f == 0:
			# The doors, for the worn ground before them, and a lantern by
			# some; a banner on the gable of a hall.
			for end: Array in [[Vector3(0.0, 0.0, -3.0 - 2.0 * door_left), -r], [Vector3(kit_len, 0.0, -1.0 - 2.0 * door_right), r]]:
				var foot: Vector3 = wall_frame * (end[0] as Vector3)
				var out: Vector3 = end[1]
				doors.append([foot, out])
				if rng.randf() < 0.4:
					var beside: Vector3 = wall_frame * ((end[0] as Vector3) * Vector3(1.0, 1.0, 0.0) + Vector3(0.0, 0.0, -2.0))
					prop(GOTHIC + "Lantern_Wall", facing(beside + out * 0.36 + Vector3.UP * 2.7, out))
				if walls[0] == "hall" and rng.randf() < 0.7:
					var high: Vector3 = wall_frame * ((end[0] as Vector3) * Vector3(1.0, 1.0, 0.0) + Vector3(0.0, 0.0, -2.0))
					prop(GOTHIC + ("Banner_Red" if rng.randf() < 0.5 else "Banner_Blue"), facing(high + out * 0.62 + Vector3.UP * (eave - 0.4), out).scaled_local(Vector3(1.6, 1.6, 1.6)))
		for k in 2:
			var what_left: String = kit["door"] if f == 0 and k == door_left else (kit["window"] if f == 0 or rng.randf() < 0.85 else kit["plain"])
			var what_right: String = kit["door"] if f == 0 and k == door_right else (kit["window"] if f == 0 or rng.randf() < 0.85 else kit["plain"])
			_put(dir + what_left, wall_frame, Vector3(0.0, y, -2.0 - 2.0 * k), -90.0)
			_put(dir + what_right, wall_frame, Vector3(kit_len, y, -2.0 * k), 90.0)
		# The long sides, where they show.
		for i in bays:
			if front:
				_put(dir + (kit["window"] if rng.randf() < 0.45 else kit["plain"]), wall_frame, Vector3(i * 2.0, y, 0.0), 0.0)
			if back:
				_put(dir + (kit["window"] if rng.randf() < 0.45 else kit["plain"]), wall_frame, Vector3(i * 2.0 + 2.0, y, -4.0), 180.0)
		var turn: bool = kit["turn"]
		_put(dir + kit["corner"], wall_frame, Vector3(0.0, y, 0.0), 0.0)
		_put(dir + kit["corner"], wall_frame, Vector3(0.0, y, -4.0), -90.0 if turn else 0.0)
		_put(dir + kit["corner"], wall_frame, Vector3(kit_len, y, 0.0), 90.0 if turn else 0.0)
		_put(dir + kit["corner"], wall_frame, Vector3(kit_len, y, -4.0), 180.0 if turn else 0.0)

	var top: Dictionary = SETS[walls[1] if floors > 1 else walls[0]]
	_put(top["dir"] + top["gable"], roof_frame, Vector3(0.0, 0.0, -2.0), -90.0)
	_put(top["dir"] + top["gable"], roof_frame, Vector3(kit_len, 0.0, -2.0), 90.0)
	var rdir: String = roof["dir"]
	var verge: float = roof["verge"]
	for i in bays:
		_put(rdir + roof["slope"], roof_frame, Vector3(i * 2.0, 0.0, -2.0), 0.0)
		_put(rdir + roof["slope"], roof_frame, Vector3(i * 2.0 + 2.0, 0.0, -2.0), 180.0)
		_put(rdir + roof["ridge"], roof_frame, Vector3(i * 2.0, 0.0, -2.0), 0.0)
	_put(rdir + roof["edge"], roof_frame, Vector3(-verge, 0.0, -2.0), 0.0)
	_put(rdir + roof["edge"], roof_frame, Vector3(0.0, 0.0, -2.0), 180.0)
	_put(rdir + roof["edge"], roof_frame, Vector3(kit_len, 0.0, -2.0), 0.0)
	_put(rdir + roof["edge"], roof_frame, Vector3(kit_len + verge, 0.0, -2.0), 180.0)
	if rng.randf() < 0.7:
		var at: Vector3 = roof["chimney_at"]
		at.x = 1.0 + 2.0 * (rng.randi() % bays)
		if rng.randf() < 0.5:
			at.z = -4.0 - at.z
		# Chimneys keep their own proportions.
		var stack := Transform3D(Basis(r, Vector3.UP, q), roof_frame * at - Vector3.UP * 0.3)
		_put(rdir + roof["chimney"], stack, Vector3.ZERO, 0.0)

	# The same house as plain shapes: for the simulator (roof) and from afar.
	var rise: float = roof["rise"] * sz
	var p00 := origin + Vector3.UP * eave
	var p10 := p00 + r * length
	var p01 := p00 - q * across
	var p11 := p10 - q * across
	var r0 := p00 - q * across * 0.5 + Vector3.UP * rise
	var r1 := r0 + r * length
	_solid.append_array([p00, r0, r1, p00, r1, p10, p01, r1, r0, p01, p11, r1, p00, p01, r0, p10, r1, p11])
	var key := _key(origin)
	var down := Vector3.UP * eave
	var heart := (p00 + p11) * 0.5 - down * 0.5
	# The shadow caster: the same, a little inside the real surfaces.
	if not _shade.has(key):
		var fresh := SurfaceTool.new()
		fresh.begin(Mesh.PRIMITIVE_TRIANGLES)
		_shade[key] = fresh
	var sh: SurfaceTool = _shade[key]
	var low := Vector3.UP * minf(0.3, rise * 0.2)
	_face(sh, heart, [p00, r0 - low, r1 - low, p10])
	_face(sh, heart, [p11, r1 - low, r0 - low, p01])
	_face(sh, heart, [p01, r0 - low, p00])
	_face(sh, heart, [p10, r1 - low, p11])
	_face(sh, heart, [p01 - down, p01, p00, p00 - down])
	_face(sh, heart, [p10 - down, p10, p11, p11 - down])
	if front:
		_face(sh, heart, [p00 - down, p00, p10, p10 - down])
	if back:
		_face(sh, heart, [p11 - down, p11, p01, p01 - down])
	return rise


func _shade_at(at: Vector3) -> SurfaceTool:
	var key := _key(at)
	if not _shade.has(key):
		var fresh := SurfaceTool.new()
		fresh.begin(Mesh.PRIMITIVE_TRIANGLES)
		_shade[key] = fresh
	return _shade[key]


## The shadow of something round standing at `foot`: a drum `radius` wide
## and `height` tall under a cone `roof` high (0 = flat).
func shade_drum(foot: Vector3, radius: float, height: float, roof := 0.0) -> void:
	var sh := _shade_at(foot)
	var heart := foot + Vector3.UP * height * 0.5
	var tip := foot + Vector3.UP * (height + roof)
	for k in 8:
		var a := Vector3(cos(k * TAU / 8.0), 0.0, sin(k * TAU / 8.0)) * radius
		var b := Vector3(cos((k + 1) * TAU / 8.0), 0.0, sin((k + 1) * TAU / 8.0)) * radius
		var up := Vector3.UP * height
		_face(sh, heart, [foot + a, foot + a + up, foot + b + up, foot + b], true)
		_face(sh, heart, [foot + a + up, tip, foot + b + up], true)


## A flat face of three or four corners, facing away from `heart`.
static func _face(st: SurfaceTool, heart: Vector3, corners: Array, both := false) -> void:
	var normal: Vector3 = (corners[1] - corners[0]).cross(corners[2] - corners[0]).normalized()
	if normal.dot(corners[1] - heart) < 0.0:
		normal = -normal
	st.set_normal(normal)
	for k: int in ([0, 1, 2] if corners.size() == 3 else [0, 1, 2, 0, 2, 3]):
		st.add_vertex(corners[k])
	if both:
		# Wound the other way too: seen (by the sun) from either side.
		for k: int in ([0, 2, 1] if corners.size() == 3 else [0, 2, 1, 0, 3, 2]):
			st.add_vertex(corners[k])


static func _key(p: Vector3) -> Vector3i:
	return Vector3i(floori(p.x / CELL), floori((p.y + 8.0) / STEP), floori(p.z / CELL))


## A big thing standing at `xf` (a tower): drawn at any distance, as the
## houses are.
func landmark(piece: String, xf: Transform3D) -> void:
	var key := _key(xf.origin)
	if not _cells.has(key):
		_cells[key] = {}
	var cell: Dictionary = _cells[key]
	if not cell.has(piece):
		cell[piece] = []
	cell[piece].append(xf)
	pieces += 1


## A small thing standing at `xf`, unstretched.
func prop(piece: String, xf: Transform3D) -> void:
	var key := _key(xf.origin)
	if not _props.has(key):
		_props[key] = {}
	var cell: Dictionary = _props[key]
	if not cell.has(piece):
		cell[piece] = []
	cell[piece].append(xf)


## The frame of something fixed to a wall at `at`, its Z pointing `out`.
static func facing(at: Vector3, out: Vector3) -> Transform3D:
	var z := Vector3(out.x, 0.0, out.z).normalized()
	return Transform3D(Basis(Vector3.UP.cross(z), Vector3.UP, z), at)


func _faces(mesh: Mesh) -> int:
	if not _face_counts.has(mesh):
		var count := 0
		for surface in mesh.get_surface_count():
			count += (mesh as ArrayMesh).surface_get_array_index_len(surface) / 3
		_face_counts[mesh] = count
	return _face_counts[mesh]


## A tree standing at `xf`: as a prop, but seen from much further off.
func tree(piece: String, xf: Transform3D) -> void:
	var key := _key(xf.origin)
	if not _trees.has(key):
		_trees[key] = {}
	var cell: Dictionary = _trees[key]
	if not cell.has(piece):
		cell[piece] = []
	cell[piece].append(xf)


## Once everything small is in: make its nodes.
func commit_props(parent: Node3D) -> void:
	_commit_loose(parent, "Kit_props", _props, PROP_REACH)
	_commit_loose(parent, "Kit_trees", _trees, TREE_REACH)


func _commit_loose(parent: Node3D, title: String, cells: Dictionary, reach: float) -> void:
	var group := Node3D.new()
	group.name = title
	group.add_to_group("no_collision")
	parent.add_child(group)
	for key: Vector3i in cells:
		var cell: Dictionary = cells[key]
		var middle := Vector3.ZERO
		var count := 0
		for piece: String in cell:
			for xf: Transform3D in cell[piece]:
				middle += xf.origin
				count += 1
		middle /= count
		for piece: String in cell:
			var mesh := _mesh(piece)
			if mesh == null:
				continue
			var list: Array = cell[piece]
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = mesh
			mm.instance_count = list.size()
			for i in list.size():
				var xf: Transform3D = list[i]
				xf.origin -= middle
				mm.set_instance_transform(i, xf)
			var inst := MultiMeshInstance3D.new()
			inst.multimesh = mm
			inst.position = middle
			inst.visibility_range_end = reach
			inst.visibility_range_end_margin = MARGIN
			# Leaves are small faces, which the automatic coarser shapes
			# drop first: they are kept to much further off.
			inst.lod_bias = 1.2 if reach > PROP_REACH else 1.0
			# The finest trees are several times the weight of the others,
			# and go over to their coarser shapes sooner.
			if _faces(mesh) > 30000:
				inst.lod_bias = 0.55
			group.add_child(inst)
	cells.clear()


## One piece: `at` and `yaw` (degrees) place it as the kits' own houses do,
## in the frame `frame`.
func _put(piece: String, frame: Transform3D, at: Vector3, yaw: float) -> void:
	var xf := frame * Transform3D(Basis(Vector3.UP, deg_to_rad(yaw)), at)
	var key := _key(frame.origin)
	if not _cells.has(key):
		_cells[key] = {}
	var cell: Dictionary = _cells[key]
	if not cell.has(piece):
		cell[piece] = []
	cell[piece].append(xf)
	pieces += 1


func _mesh(piece: String) -> Mesh:
	if not _meshes.has(piece):
		var found: Mesh = null
		# A piece of the two kits by its name, or a scene of another pack by
		# its whole path.
		var whole := piece.ends_with(".tscn")
		var path := piece if whole else piece + ".gltf"
		var scene := (load(path) as PackedScene) if ResourceLoader.exists(path) else null
		if scene != null:
			var root := scene.instantiate()
			var nodes := root.find_children("*", "MeshInstance3D", true, false)
			if root is MeshInstance3D:
				nodes.push_front(root)
			if not nodes.is_empty():
				found = (nodes[0] as MeshInstance3D).mesh
				if whole:
					found = _completed(found)
					(nodes[0] as MeshInstance3D).mesh = found
					_adopt(nodes[0] as MeshInstance3D)
				for surface in found.get_surface_count():
					var leaf := found.surface_get_material(surface) as BaseMaterial3D
					if leaf != null and leaf.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR:
						leaf.alpha_scissor_threshold = 0.5 / LEAF_FILL
				if piece.begins_with(GOTHIC):
					_whiten(found)
			root.free()
		if found == null:
			push_warning("Kit piece missing: " + piece)
		_meshes[piece] = found
	return _meshes[piece]


## Some surfaces of the packs made for Unreal came through their conversion
## without normals or tangents (the bark of the alpine pack's tree, say):
## they are lit wrongly, and Godot warns about each one every time it is
## drawn. This gives such a surface smooth normals and tangents worked out
## from its triangles, keeping its vertices in order so that the simpler
## forms made on import still fit. A mesh that lacks nothing comes back as
## it is.
static func _completed(mesh: Mesh) -> Mesh:
	var source := mesh as ArrayMesh
	if source == null:
		return mesh
	var lacking := false
	for surface in source.get_surface_count():
		var format := source.surface_get_format(surface)
		if format & Mesh.ARRAY_FORMAT_TEX_UV and not (format & Mesh.ARRAY_FORMAT_NORMAL and format & Mesh.ARRAY_FORMAT_TANGENT):
			lacking = true
	if not lacking:
		return mesh
	var out := ArrayMesh.new()
	for surface in source.get_surface_count():
		var arrays := source.surface_get_arrays(surface)
		var format := source.surface_get_format(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var lods := {}
		if format & Mesh.ARRAY_FORMAT_TEX_UV and not (format & Mesh.ARRAY_FORMAT_NORMAL and format & Mesh.ARRAY_FORMAT_TANGENT) \
				and source.surface_get_primitive_type(surface) == Mesh.PRIMITIVE_TRIANGLES and arrays[Mesh.ARRAY_INDEX] != null:
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
			var normals := PackedVector3Array()
			normals.resize(vertices.size())
			var along := PackedVector3Array()
			along.resize(vertices.size())
			for t in indices.size() / 3:
				var i0 := indices[t * 3]
				var i1 := indices[t * 3 + 1]
				var i2 := indices[t * 3 + 2]
				var e1 := vertices[i1] - vertices[i0]
				var e2 := vertices[i2] - vertices[i0]
				# Godot's triangles wind clockwise seen from outside.
				var face := e2.cross(e1)
				var d1 := uvs[i1] - uvs[i0]
				var d2 := uvs[i2] - uvs[i0]
				var det := d1.x * d2.y - d2.x * d1.y
				var tangent := (e1 * d2.y - e2 * d1.y) / det if absf(det) > 1e-12 else e1
				for i in [i0, i1, i2]:
					normals[i] += face
					along[i] += tangent
			var tangents := PackedFloat32Array()
			tangents.resize(vertices.size() * 4)
			for i in vertices.size():
				var n := normals[i].normalized() if normals[i].length_squared() > 0.0 else Vector3.UP
				normals[i] = n
				var t := along[i] - n * n.dot(along[i])
				t = t.normalized() if t.length_squared() > 1e-16 else n.cross(Vector3.RIGHT if absf(n.x) < 0.9 else Vector3.UP).normalized()
				tangents[i * 4] = t.x
				tangents[i * 4 + 1] = t.y
				tangents[i * 4 + 2] = t.z
				tangents[i * 4 + 3] = 1.0
			arrays[Mesh.ARRAY_NORMAL] = normals
			arrays[Mesh.ARRAY_TANGENT] = tangents
		# The simpler forms: lists of the same vertices, as bytes.
		var stored: Dictionary = RenderingServer.mesh_get_surface(source.get_rid(), surface)
		for lod: Dictionary in stored.get("lods", []):
			var bytes: PackedByteArray = lod["index_data"]
			var list := PackedInt32Array()
			if vertices.size() <= 65536:
				list.resize(bytes.size() / 2)
				for k in list.size():
					list[k] = bytes.decode_u16(k * 2)
			else:
				list = bytes.to_int32_array()
			lods[float(lod["edge_length"])] = list
		out.add_surface_from_arrays(source.surface_get_primitive_type(surface), arrays, [], lods)
		out.surface_set_material(out.get_surface_count() - 1, source.surface_get_material(surface))
	return out


## The packs made for Unreal keep their materials on the scene, not on the
## mesh, and their leaves sway about the middle of the world, not about the
## plant (a fault of their conversion): the mesh is given the materials, held
## still.
static func _adopt(inst: MeshInstance3D) -> void:
	for surface in inst.mesh.get_surface_count():
		var material := inst.get_active_material(surface)
		var shaded := material as ShaderMaterial
		if shaded != null and shaded.shader != null:
			shaded = shaded.duplicate()
			for uniform: Dictionary in shaded.shader.get_shader_uniform_list():
				if uniform.type == TYPE_FLOAT and String(uniform.name).to_lower().contains("wind"):
					shaded.set_shader_parameter(uniform.name, 0.0)
				# Leaves are cut out of their cards where the picture is
				# clear enough; from far off its smaller copies are all
				# half clear, and the tree would stand bare.
				if String(uniform.name) == "Opacity_Float":
					shaded.set_shader_parameter(uniform.name, float(shaded.get_shader_parameter(uniform.name)) * LEAF_FILL)
			material = shaded
		inst.mesh.surface_set_material(surface, material)


## Small metal fittings, left off far away.
const FAR_DROP := ["GK_Iron", "GK_Gold", "GK_Lead", "VK_Iron", "VK_Lead", "VK_Mortar", "VK_ForgedIron", "GK_PotClay"]
## Roof slopes far away: [roof set, the material that covers them]. The
## gothic kit's steep roof is not laid out as the village kit's: its slope
## is taken from the covering itself ("own").
const FAR_SLOPES := {"Roof_Slate": ["slate", "VK_Slate"], "Roof_Tile": ["tile", "VK_ClayTile"], "Roof_Thatch": ["thatch", "VK_Thatch"],
		"Roof_Steep": ["steep", "GK_Slate", "own"]}
## Pieces left off far away: corner stones and roof edges, which have no
## plainer form and are not missed.
const FAR_SKIP := ["Corner_Pier", "Corner_Stone", "Roof_Steep_Edge", "Roof_Slate_Edge", "Roof_Tile_Edge", "Roof_Thatch_Edge", "Chimney_Stack",
		"Roof_Slate_Ridge", "Roof_Tile_Ridge", "Roof_Thatch_Ridge"]

## The piece as it is drawn beyond `REACH` (`far_form`), made once.
func _far_mesh(piece: String) -> Mesh:
	if not _far_meshes.has(piece):
		var whole := _mesh(piece) as ArrayMesh
		_far_meshes[piece] = far_form(piece.get_file(), whole) if whole != null else null
	return _far_meshes[piece]


## The far form of the kit piece `named` (its file name, without the
## extension), whose whole mesh is `whole`: each surface at the plainest of
## the simplified forms Godot made of it on import that keeps its size
## (`far_indices`), without its ironwork; a roof slope as one flat face.
## Null for a piece that is left off.
static func far_form(named: String, whole: ArrayMesh) -> ArrayMesh:
	if named in FAR_SKIP:
		return null
	if FAR_SLOPES.has(named):
		# A roof slope is hundreds of separate slates or tiles and has no
		# plainer form that keeps its shape: one flat face in the same
		# material instead.
		var entry: Array = FAR_SLOPES[named]
		var roof: Dictionary = ROOFS[entry[0]]
		for surface in whole.get_surface_count():
			var cover := whole.surface_get_material(surface)
			if cover == null or cover.resource_name != entry[1]:
				continue
			# Ridge along x at z 0, eave `reach` out.
			var rise: float = roof["rise"]
			var top := 0.0
			var reach: float = 2.0 + roof["over"]
			var eave_y: float = -rise * roof["over"] / 2.0
			if entry.size() > 2:
				# From the covering: its ridge at its highest, its eave at its
				# lowest and furthest out.
				var arrays := whole.surface_get_arrays(surface)
				var vertex: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
				var box := AABB(vertex[indices[0]], Vector3.ZERO)
				for i in indices:
					box = box.expand(vertex[i])
				rise = box.end.y
				top = box.position.z
				reach = box.end.z
				eave_y = box.position.y
			var slope := Vector2(reach - top, rise - eave_y).length()
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			st.set_normal(Vector3(0.0, reach - top, rise - eave_y).normalized())
			st.set_tangent(Plane(1.0, 0.0, 0.0, 1.0))
			var corners := [[Vector3(0.0, rise, top), Vector2(0.0, 0.0)], [Vector3(2.0, rise, top), Vector2(1.0, 0.0)],
					[Vector3(2.0, eave_y, reach), Vector2(1.0, slope / 1.5)], [Vector3(0.0, eave_y, reach), Vector2(0.0, slope / 1.5)]]
			for k: int in [0, 1, 2, 0, 2, 3]:
				st.set_uv(corners[k][1])
				st.add_vertex(corners[k][0])
			var out := st.commit()
			out.surface_set_material(0, cover)
			return out
		return null
	var out := ArrayMesh.new()
	for surface in whole.get_surface_count():
		var material := whole.surface_get_material(surface)
		if material != null and material.resource_name in FAR_DROP:
			continue
		var arrays := whole.surface_get_arrays(surface)
		arrays[Mesh.ARRAY_INDEX] = far_indices(whole, surface)
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		out.surface_set_material(out.get_surface_count() - 1, material)
	return out if out.get_surface_count() > 0 else null


## Of the simplified forms Godot made of a surface, how much (m) the one
## drawn far off may fall short of the whole's size on any axis. Godot's
## simplifier wears some shapes away as it goes: the plainest form of the
## gothic kit's spire cone is a ring 1.6 m high of a cone of 10 m, of its
## round tower's top a stub 2.3 m short. 0.8 m is about 4 pixels at 200 m
## (3840 across); the plain walls lose half a metre at most.
const FAR_LOSS := 0.8

## The triangles of surface `surface` of `mesh` as drawn far off: its
## plainest simplified form that still spans the whole's size, less at most
## FAR_LOSS, on every axis (the whole itself if none does).
static func far_indices(mesh: Mesh, surface: int) -> PackedInt32Array:
	var arrays := mesh.surface_get_arrays(surface)
	var vertex: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var best: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	if best.is_empty():
		return best
	var whole := _span(vertex, best)
	var lods: Array = RenderingServer.mesh_get_surface(mesh.get_rid(), surface).get("lods", [])
	for lod: Dictionary in lods:
		var bytes: PackedByteArray = lod["index_data"]
		var indices := PackedInt32Array()
		if vertex.size() <= 65536:
			for k in bytes.size() / 2:
				indices.append(bytes.decode_u16(k * 2))
		else:
			indices = bytes.to_int32_array()
		if indices.is_empty():
			continue
		var size := _span(vertex, indices)
		var keeps := true
		for axis in 3:
			if size[axis] < whole[axis] - FAR_LOSS:
				keeps = false
		# Godot lists them from the finest to the plainest.
		if keeps:
			best = indices
		else:
			break
	return best


## The size of the box round the vertices `indices` use.
static func _span(vertex: PackedVector3Array, indices: PackedInt32Array) -> Vector3:
	var box := AABB(vertex[indices[0]], Vector3.ZERO)
	for i in indices:
		box = box.expand(vertex[i])
	return box.size


## The gothic kit's stone is a dark grey; the city is a white one. Its stone
## materials are lightened, here in memory only (the files are not touched).
const WHITE := Color(2.3, 2.27, 2.18)
const WHITE_STONES := ["GK_Stone", "GK_Ashlar", "GK_StoneFine", "GK_StoneShadow", "GK_StoneDark", "GK_Bedding"]

static func _whiten(mesh: Mesh) -> void:
	for surface in mesh.get_surface_count():
		var stone := mesh.surface_get_material(surface) as BaseMaterial3D
		if stone != null and stone.resource_name in WHITE_STONES and not stone.has_meta("whitened"):
			stone.albedo_color = WHITE
			stone.set_meta("whitened", true)


## Once every house is in: make the nodes.
func commit(parent: Node3D) -> void:
	var group := Node3D.new()
	group.name = "Kit_houses"
	group.add_to_group("no_collision")
	parent.add_child(group)
	for key: Vector3i in _cells:
		var cell: Dictionary = _cells[key]
		# Everything of a square hangs from its middle, which is what the
		# distance to it is measured from.
		var middle := Vector3.ZERO
		var count := 0
		for piece: String in cell:
			for xf: Transform3D in cell[piece]:
				middle += xf.origin
				count += 1
		middle /= count
		for piece: String in cell:
			var list: Array = cell[piece]
			# Whole within REACH, pared down beyond it.
			for far in 2:
				var mesh := _far_mesh(piece) if far == 1 else _mesh(piece)
				if mesh == null:
					continue
				var mm := MultiMesh.new()
				mm.transform_format = MultiMesh.TRANSFORM_3D
				mm.mesh = mesh
				mm.instance_count = list.size()
				for i in list.size():
					var xf: Transform3D = list[i]
					xf.origin -= middle
					mm.set_instance_transform(i, xf)
				var inst := MultiMeshInstance3D.new()
				inst.multimesh = mm
				inst.position = middle
				if far == 1:
					inst.visibility_range_begin = REACH
					inst.visibility_range_begin_margin = MARGIN
				else:
					inst.visibility_range_end = REACH
					inst.visibility_range_end_margin = MARGIN
				inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				group.add_child(inst)
	# Shadow casters, also where trees stand with no house near.
	for key: Vector3i in _shade:
		var shade := MeshInstance3D.new()
		shade.mesh = (_shade[key] as SurfaceTool).commit()
		shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		group.add_child(shade)
	var roofs := Node3D.new()
	roofs.name = "Kit_roofs"
	roofs.set_meta("collision_faces", _solid)
	parent.add_child(roofs)
