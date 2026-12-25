extends RefCounted
## Field dressing for the farmland round the citadel: post-and-rail fences,
## wattle hurdles, dry-stone walls with stiles and five-bar gates, stooks
## of sheaves in rows on a cut field, single sheaves, a hay wain, field
## sheds, scarecrows, bee skeps on a stand, a sheepfold of hurdles, a dew
## pond and trough, a plough and a harrow, boundary stones, wayside crosses
## and pollarded willows. Haystacks and barns exist already (kit, clutter,
## works) and are not made here.
##
## How it is drawn. Every piece is a stretched unit box or cylinder (as
## citadel_soup.gd does it) or one of a few small meshes of our own (stook,
## sheaf, dome, wedge, round), one MultiMesh per kind of mesh and square of
## ground, one material for all (shaders/props_fields.gdshader: wood grain,
## weave, stone courses, straw, thatch, shingles, cloth, all procedural).
## Make one builder (`Fields.new()`), call its placing functions for as many
## things as there are (a whole map's worth), then `commit()` once: a
## thousand gates still share the same few MultiMeshes.
##
## Sizes (m) and triangles (as drawn near):
## - post-and-rail fence: 2 m bays, top rail 1.05, posts 1.17, 3 split rails;
##   about 48 tris a bay. Now and then a post leans, a rail is missing or
##   lies in the grass. A step stile is a bay with a plank each side.
## - wattle hurdles: 1.8 x 1.0 m panels between stakes, ~40 tris a panel.
## - dry-stone wall: 0.62 m wide at the foot, 1.0 m of three battered
##   courses and a cope of upright stones to ~1.22 m; ~170 tris per 2.6 m.
##   Stone gate pillars 1.4 m. Through-stone stiles.
## - five-bar gate: 3 m leaf (3.3 m between gateposts), 1.15 m high, ~130.
## - stook: 1.2 m, 6 sheaves in a ring or 8 in two rows, 170 / 225 tris;
##   past 100 m a 5-tri tent, past 450 m nothing. Sheaf 1.15 m, 28.
## - field shed / shelter: 4 x 3 m, ridge 3 m, open front under the eaves,
##   thatch or shingles, ~450 tris; past 450 m a box and a wedge (20).
## - hay wain: 4.4 m with shafts, 2.8 m loaded, ~1100 tris.
## - scarecrow: 1.9 m (hat to 1.97), ~330 tris, its tunic and rags move with
##   the wind (set_wind).
## - skeps on a stand under a little roof: 2.3 m, ~600. Sheepfold of
##   hurdles 6 x 5 m. Dew pond 4.8 m across with a stone trough. Plough
##   3.3 m, harrow 1.6 m. Boundary stone 0.75 m. Wayside cross 1.5 m.
##   Pollard willow 2.3 m with shoots to ~4 m.
##
## Ranges (each batch is a MultiMesh per square of ground; begin-end, m):
## small things, rails, hurdles, cope stones 0-140; stooks 0-100, their tents
## 100-450; walls' courses, gates, sheds, wain, crosses 0-450; far forms of
## fences, hurdles and cope 140-450; walls and sheds as plain blocks
## 450-1800. Cloth (rags) 0-160 without shadows.
##
## A 2 km fence, cheaply: near (0-140 m) it is real bays, ~48 tris each,
## only for the squares near the camera (~150 bays, 7 k tris). From 140 to
## 450 m the bays are merged into runs of up to 20 m wherever the ground is
## near enough a straight line (0.12 m): one top rail per run and every
## other post, a little thicker so that it stays a pixel wide (~20 tris per
## 4 m); the lower rails are dropped. Past 450 m a fence is under a pixel
## and is not drawn at all. A wall is merged the same way into runs of up to
## 24 m drawn from 450 to 1800 m as two boxes (body and cope), ~1 tri a
## metre. All of it is in squares of 48-192 m, so a fence costs a draw call
## or two per square it passes through, shared with everything else there.
##
## The specimens group (one field corner, ~15.5 k tris near: small things
## 6.4 k, 30 stooks 6 k, mid 1.8 k, rags 0.45 k) uses 11 kinds of mesh: near
## box/cyl/dome/round, stooks 6/8/sheaf, mid box/cyl/round/wedge, rags. It
## stands where four squares meet (the grid's origin), so it measures 40-42
## draw calls (+ shadow passes); inside one square it would be 11-12.
##
## Solid for the drone (the integrator adds colliders; see `solids`, filled
## by every placing function as boxes: the basis is the box's three full
## edges, the origin its centre): dry-stone walls (one box per run of up to
## 12 m, 0.6 x 1.2 m), gate leaves and gateposts/pillars, sheds (back and
## side walls, roof), the wain (body and load), the trough, wayside crosses,
## willow trunks, and hurdle runs (they are opaque and read as a wall). Not
## solid: post-and-rail fences (a 5 inch quad clipping a rail it can see
## through should not die; thousands of thin colliders cost too), stooks,
## sheaves, scarecrows, skeps, plough, harrow, boundary stones.
##
## Where: plot edges from citadel_land.gd (`plot_use`, rings) and plant edges
## (`citadel_plants._edge`); walls on the stony upper fields and along
## roads, rail fences round pasture, hurdles round folds, stooks on cut
## arable plots, sheds and wains at field corners and gateways, crosses where
## roads meet, willows along wet field edges and the rills.

## Finishes, read by props_fields.gdshader (custom data r).
enum Finish { PLAIN, WOOD, WATTLE, STONE, STRAW, THATCH, SHINGLE, CLOTH, WATER, IRON, SKEP, HAY, WHEEL, EARTH }

const OAK := Color(0.41, 0.35, 0.28)
const OAK_FRESH := Color(0.52, 0.41, 0.29)
const HAZEL := Color(0.43, 0.37, 0.29)
const LIMESTONE := Color(0.62, 0.59, 0.52)
const GRITSTONE := Color(0.50, 0.46, 0.39)
const STRAW := Color(0.88, 0.71, 0.4)
const HAY := Color(0.66, 0.61, 0.38)
const THATCH := Color(0.55, 0.46, 0.32)
const SHINGLE := Color(0.43, 0.39, 0.34)
const IRON := Color(0.22, 0.21, 0.2)
const WATER := Color(0.08, 0.11, 0.11)
const CLAY := Color(0.38, 0.33, 0.26)
const SACK := Color(0.63, 0.56, 0.43)
const OSIER := Color(0.55, 0.5, 0.28)
const LEAF := Color(0.33, 0.41, 0.24)
## Homespun cloth for scarecrows: madder, woad, weld, undyed, russet.
const CLOTHS: Array[Color] = [Color(0.56, 0.24, 0.17), Color(0.27, 0.33, 0.46), Color(0.58, 0.55, 0.3),
		Color(0.66, 0.61, 0.5), Color(0.42, 0.3, 0.22)]

const UP := Vector3.UP

## A group of things drawn from the same range of distances, sorted into
## squares of ground: one MultiMesh per kind of mesh and square.
class Batch:
	var cell: float
	var begin: float
	var end: float
	var shadows: bool
	## Square -> kind -> 20 floats a thing (transform, colour, custom data).
	var cells := {}

	func _init(cell_m: float, begin_m: float, end_m: float, cast_shadows: bool) -> void:
		cell = cell_m
		begin = begin_m
		end = end_m
		shadows = cast_shadows

	## One thing: `basis` holds its three full edges, `origin` its centre.
	func put(kind: StringName, basis: Basis, origin: Vector3, color: Color, custom: Color) -> void:
		var key := Vector2i(floori(origin.x / cell), floori(origin.z / cell))
		if not cells.has(key):
			cells[key] = {}
		var kinds: Dictionary = cells[key]
		if not kinds.has(kind):
			kinds[kind] = PackedFloat32Array()
		var f: PackedFloat32Array = kinds[kind]
		var n := f.size()
		f.resize(n + 20)
		f[n] = basis.x.x; f[n + 1] = basis.y.x; f[n + 2] = basis.z.x; f[n + 3] = origin.x
		f[n + 4] = basis.x.y; f[n + 5] = basis.y.y; f[n + 6] = basis.z.y; f[n + 7] = origin.y
		f[n + 8] = basis.x.z; f[n + 9] = basis.y.z; f[n + 10] = basis.z.z; f[n + 11] = origin.z
		f[n + 12] = color.r; f[n + 13] = color.g; f[n + 14] = color.b; f[n + 15] = 1.0
		f[n + 16] = custom.r; f[n + 17] = custom.g; f[n + 18] = custom.b; f[n + 19] = custom.a
		kinds[kind] = f

	## The MultiMeshes, under `parent`. Returns how many (draw calls).
	func commit(parent: Node3D, label: String, meshes: Dictionary) -> int:
		var made := 0
		for key: Vector2i in cells:
			var kinds: Dictionary = cells[key]
			for kind: StringName in kinds:
				var f: PackedFloat32Array = kinds[kind]
				var mm := MultiMesh.new()
				mm.transform_format = MultiMesh.TRANSFORM_3D
				mm.use_colors = true
				mm.use_custom_data = true
				mm.mesh = meshes[kind]
				mm.instance_count = f.size() / 20
				mm.buffer = f
				var inst := MultiMeshInstance3D.new()
				inst.name = "%s_%s_%d_%d" % [label, kind, key.x, key.y]
				inst.multimesh = mm
				inst.visibility_range_begin = begin
				inst.visibility_range_begin_margin = 4.0 if begin > 0.0 else 0.0
				inst.visibility_range_end = end
				inst.visibility_range_end_margin = 4.0
				inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				parent.add_child(inst)
				made += 1
		return made

	func triangles(tris: Dictionary) -> int:
		var total := 0
		for key: Vector2i in cells:
			for kind: StringName in cells[key]:
				total += (cells[key][kind] as PackedFloat32Array).size() / 20 * int(tris[kind])
		return total


## Small things, rails, hurdles, cope stones.
var near := Batch.new(48.0, 0.0, 140.0, true)
## Stooks and sheaves near, and their 5-triangle tents further off.
var stook := Batch.new(48.0, 0.0, 100.0, true)
var stook_far := Batch.new(96.0, 100.0, 450.0, false)
## Walls' courses, gates, sheds, wains, crosses.
var mid := Batch.new(96.0, 0.0, 450.0, true)
## Fences, hurdles and copes as merged runs.
var line_far := Batch.new(96.0, 140.0, 450.0, false)
## Walls and sheds as blocks.
var far := Batch.new(192.0, 450.0, 1800.0, false)
## Cloth that moves with the wind.
var rags := Batch.new(48.0, 0.0, 160.0, false)
## Boxes a drone should hit: basis = the three full edges, origin = centre.
var solids: Array[Transform3D] = []
var rng := RandomNumberGenerator.new()

static var _material: ShaderMaterial
static var _meshes := {}


static func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = load("res://maps/shaders/props_fields.gdshader")
	return _material


## Every kind of mesh the batches use, made once.
static func meshes() -> Dictionary:
	if not _meshes.is_empty():
		return _meshes
	var box := BoxMesh.new()
	var rag := BoxMesh.new()
	rag.subdivide_height = 5
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.5
	cyl.bottom_radius = 0.5
	cyl.height = 1.0
	cyl.radial_segments = 8
	cyl.rings = 0
	var round_ := CylinderMesh.new()
	round_.top_radius = 0.5
	round_.bottom_radius = 0.5
	round_.height = 1.0
	round_.radial_segments = 16
	round_.rings = 0
	_meshes = {&"box": box, &"rag": rag, &"cyl": cyl, &"round": round_, &"wedge": _wedge_mesh(),
			&"dome": _dome_mesh(), &"stook6": _stook_mesh(6), &"stook8": _stook_mesh(8),
			&"sheaf": _sheaf_mesh(), &"tent": _tent_mesh()}
	for kind: StringName in _meshes:
		var mesh: Mesh = _meshes[kind]
		if mesh is PrimitiveMesh:
			(mesh as PrimitiveMesh).material = material()
		else:
			mesh.surface_set_material(0, material())
	return _meshes


## How many triangles each kind of mesh has.
static func mesh_triangles() -> Dictionary:
	var tris := {}
	var all := meshes()
	for kind: StringName in all:
		tris[kind] = (all[kind] as Mesh).get_faces().size() / 3
	return tris


## The wind (m/s, world axes) for everything in `group` that moves: the
## scarecrows' cloth. Calm at 0, a breeze at 5, a gale at 15.
static func set_wind(group: Node3D, wind: Vector3) -> void:
	var done := {}
	for node in group.find_children("*", "MultiMeshInstance3D", true, false):
		var mm := (node as MultiMeshInstance3D).multimesh
		if mm == null or mm.mesh == null:
			continue
		var mat := mm.mesh.surface_get_material(0) as ShaderMaterial
		if mat != null and not done.has(mat):
			done[mat] = true
			mat.set_shader_parameter("wind", wind)


## Make the MultiMeshes for everything placed so far, under a new node
## `name` of `parent`. Not solid (see `solids`).
func commit(parent: Node3D, name := "Fields") -> Node3D:
	var group := Node3D.new()
	group.name = name
	group.add_to_group("no_collision")
	parent.add_child(group)
	var all := meshes()
	var calls := 0
	for pair: Array in [[near, "near"], [stook, "stook"], [stook_far, "stook_far"], [mid, "mid"],
			[line_far, "line_far"], [far, "far"], [rags, "rags"]]:
		calls += (pair[0] as Batch).commit(group, pair[1], all)
	group.set_meta("draw_calls", calls)
	return group


## Triangles per batch, for the header's numbers and for tuning.
func triangles() -> Dictionary:
	var tris := mesh_triangles()
	return {"near": near.triangles(tris), "stook": stook.triangles(tris), "stook_far": stook_far.triangles(tris),
			"mid": mid.triangles(tris), "line_far": line_far.triangles(tris), "far": far.triangles(tris),
			"rags": rags.triangles(tris)}


# --- Specimens --------------------------------------------------------------

## A field corner on about 30 x 30 m standing on y = 0: a rail fence with a
## gate and a stile, a dry-stone wall with a gate and a stile, a cut field of
## 30 stooks with a scarecrow, a shed, the wain, a sheepfold of hurdles,
## skeps, a dew pond and trough, plough and harrow at the field's edge, a
## boundary stone, a wayside cross and two pollard willows.
static func specimens(seed: int) -> Node3D:
	var f = load("res://maps/props/fields.gd").new()
	var flat := func(_p: Vector2) -> float: return 0.0
	f.rng.seed = seed
	var r := RandomNumberGenerator.new()
	r.seed = seed * 7919 + 17
	var open := r.randf() < 0.6
	# The field's two fenced sides and the wall on the third.
	f.wall(PackedVector2Array([Vector2(-13.0, 13.5), Vector2(-13.0, -13.0)]), flat, seed + 1,
			PackedFloat32Array([7.5]), PackedFloat32Array([18.5]), 1.0 if open else 0.0)
	f.fence(PackedVector2Array([Vector2(-12.55, -13.0), Vector2(13.0, -13.0), Vector2(13.0, 2.5)]), flat, seed + 2,
			PackedFloat32Array([16.0]), PackedFloat32Array([6.0]), 0.0 if open else 1.0)
	# The sheepfold beside the fence's end, the yard south of the field.
	f.sheepfold(Vector2(9.6, 9.0), Vector2(6.0, 5.0), r.randf_range(-0.08, 0.08), flat, seed + 3)
	var scarecrow := Vector3(-3.0 + r.randf_range(-2.0, 2.0), 0.0, -4.5 + r.randf_range(-1.0, 1.0))
	f.scarecrow(Transform3D(Basis(UP, r.randf_range(-0.4, 0.4)), scarecrow), seed + 4)
	var shed_at := Transform3D(Basis(UP, -PI * 0.5 + r.randf_range(-0.06, 0.06)), Vector3(9.8, 0.0, -8.2))
	f.shed(shed_at, seed + 5)
	var count: int = f.stooks(PackedVector2Array([Vector2(-11.8, -11.8), Vector2(6.5, -11.8), Vector2(6.5, 0.8), Vector2(-11.8, 0.8)]),
			flat, seed + 6, 0.02 * r.randf_range(-1.0, 1.0), 2.5, 2.3, 0.9, [Vector3(scarecrow.x, scarecrow.z, 1.6)], 30)
	f.wain(Transform3D(Basis(UP, r.randf_range(0.1, 0.35)), Vector3(1.0, 0.0, 5.2)), seed + 7)
	for i in 2:
		f.sheaf(Transform3D(Basis(UP, r.randf() * TAU), Vector3(-2.0 + i * 1.4 + r.randf(), 0.0, 3.0 + r.randf())))
	f.skeps(Transform3D(Basis(UP, PI * 0.5), Vector3(-11.4, 0.0, 10.4)), seed + 8)
	f.dew_pond(Transform3D(Basis(UP, r.randf() * TAU), Vector3(-5.0, 0.0, 10.5)), seed + 9)
	f.plough(Transform3D(Basis(UP, r.randf_range(2.6, 3.4)), Vector3(-9.5, 0.0, 3.4)), seed + 10)
	f.harrow(Transform3D(Basis(UP, r.randf_range(-0.3, 0.3)), Vector3(-6.4, 0.0, 3.2)), seed + 11, r.randf() < 0.5)
	f.boundary_stone(Transform3D(Basis(UP, r.randf() * TAU), Vector3(13.6, 0.0, 14.0)), seed + 12)
	f.wayside_cross(Transform3D(Basis(UP, r.randf_range(-0.2, 0.2)), Vector3(-14.6, 0.0, 1.0)), seed + 13)
	f.willow(Transform3D(Basis.IDENTITY, Vector3(3.0, 0.0, 13.6)), seed + 14)
	f.willow(Transform3D(Basis.IDENTITY, Vector3(5.8, 0.0, 14.4)), seed + 15)
	var root := Node3D.new()
	root.name = "FieldsSpecimens%d" % seed
	var group: Node3D = f.commit(root)
	root.set_meta("stooks", count)
	root.set_meta("draw_calls", group.get_meta("draw_calls"))
	root.set_meta("triangles", f.triangles())
	root.set_meta("solids", f.solids)
	root.set_meta("scarecrow", scarecrow)
	root.set_meta("shed", shed_at)
	return root


# --- Lines over the ground ---------------------------------------------------

## A post-and-rail fence along `points` (x, z), over ground `height`
## (Callable(Vector2) -> float). Posts stand upright, rails follow the slope.
## `gates` and `stiles` are distances along the line (each must sit wholly
## within one straight piece). `open_share`: how many gates stand open.
func fence(points: PackedVector2Array, height: Callable, seed: int, gates := PackedFloat32Array(),
		stiles := PackedFloat32Array(), open_share := 0.35) -> void:
	rng.seed = seed
	var specials := []
	for d in gates:
		specials.append([d, 3.3, &"gate"])
	for d in stiles:
		specials.append([d, 2.0, &"stile"])
	var spans := _spans(points, height, 2.0, specials)
	if spans.is_empty():
		return
	var closed := points[0].distance_to(points[points.size() - 1]) < 0.05
	var wood := _tone(OAK, 0.06)
	# The posts: the odd one leans; the gate's are heavier.
	var nodes: Array[Vector3] = []
	var leans: Array[Vector3] = []
	var heavy: Array[bool] = []
	for i in spans.size() + (0 if closed else 1):
		var before: Dictionary = spans[i - 1] if i > 0 or closed else {}
		var after: Dictionary = spans[i] if i < spans.size() else {}
		var g: Vector3 = after.a if not after.is_empty() else before.b
		var is_heavy: bool = (not before.is_empty() and before.tag == &"gate") or (not after.is_empty() and after.tag == &"gate")
		var s: Dictionary = after if not after.is_empty() else before
		var lean := Vector3.ZERO
		if not is_heavy and rng.randf() < 0.07:
			lean = _side(s.a, s.b) * tan(rng.randf_range(0.08, 0.2)) * (1.0 if rng.randf() < 0.5 else -1.0)
		nodes.append(g)
		leans.append(lean)
		heavy.append(is_heavy)
		var dir := _flat_dir(s.a, s.b)
		if is_heavy:
			var gp := Transform3D(Basis(UP, atan2(dir.x, dir.z)), g)
			_box_at(mid, gp, Vector3(0.0, -0.3, 0.0), Vector3(0.2, 1.72, 0.2), _tone(OAK * 0.9), _fin(Finish.WOOD))
			solids.append(Transform3D(Basis(dir * 0.2, UP * 1.45, _side(s.a, s.b) * 0.2), g + UP * 0.72))
		else:
			var top := rng.randf_range(1.12, 1.2)
			var foot := g - UP * 0.2
			var head := g + (UP + lean) * top
			var side := _side(s.a, s.b)
			_box(near, (foot + head) * 0.5, dir * 0.13, head - foot, side * 0.11, _tone(wood, 0.05), _fin(Finish.WOOD))
	for i in spans.size():
		var s: Dictionary = spans[i]
		var j := (i + 1) % nodes.size()
		var a: Vector3 = s.a
		var b: Vector3 = s.b
		if s.tag == &"gate":
			var angle := 0.0
			if rng.randf() < open_share:
				angle = rng.randf_range(1.0, 1.85) * (1.0 if rng.randf() < 0.5 else -1.0)
			else:
				angle = rng.randf_range(-0.03, 0.03)
			gate(a, b, angle, 0.12)
			continue
		var side := _side(a, b)
		var dir := _flat_dir(a, b)
		var missing := rng.randf() < 0.03
		for k in 3:
			var h: float = [0.38, 0.72, 1.04][k] + rng.randf_range(-0.025, 0.025)
			if missing and k == 1:
				if rng.randf() < 0.6:
					# Fallen, lying in the grass below the bay.
					var lie := (a + b) * 0.5 + side * rng.randf_range(0.3, 0.6) + UP * 0.05
					var along := (b - a).rotated(UP, rng.randf_range(-0.3, 0.3))
					_box(near, lie, along, UP * 0.075, along.cross(UP).normalized() * 0.1, _tone(wood, 0.05), _fin(Finish.WOOD))
				continue
			var p := a + (UP + leans[i]) * h
			var q := b + (UP + leans[j]) * h
			var x := q - p
			x += x.normalized() * 0.12
			var twist := rng.randf_range(-0.3, 0.3)
			var y := (UP * 0.075).rotated(x.normalized(), twist)
			var z := (side * rng.randf_range(0.08, 0.11)).rotated(x.normalized(), twist)
			_box(near, (p + q) * 0.5 + side * rng.randf_range(-0.012, 0.012), x, y, z, _tone(wood, 0.07), _fin(Finish.WOOD))
		if s.tag == &"stile":
			var m := (a + b) * 0.5
			var at := Transform3D(Basis(dir, UP, side), m)
			for sgn: float in [-1.0, 1.0]:
				_box_at(near, at, Vector3(0.0, 0.33, sgn * 0.32), Vector3(0.9, 0.05, 0.26), _tone(OAK_FRESH), _fin(Finish.WOOD))
				for e: float in [-0.38, 0.38]:
					_box_at(near, at, Vector3(e, -0.15, sgn * 0.32), Vector3(0.08, 0.48, 0.08), wood, _fin(Finish.WOOD))
	# Far off: runs of up to 20 m, the top rail and every other post.
	for run: Array in _runs(spans, 20.0, 0.12):
		var a: Vector3 = run[0]
		var b: Vector3 = run[run.size() - 1]
		var side := _side(a, b)
		_box(line_far, (a + b) * 0.5 + UP * 1.04, b - a, UP * 0.12, side * 0.12, wood * 0.9, _fin(Finish.PLAIN))
		for k in range(0, run.size(), 2):
			var g: Vector3 = run[k]
			_box(line_far, g + UP * 0.52, _flat_dir(a, b) * 0.17, UP * 1.24, side * 0.17, wood * 0.9, _fin(Finish.PLAIN))


## A five-bar gate hung on the post at `hinge`, shutting on `latch` (both
## ground points at the posts' middles), opened `open` radians about the
## hinge. `post` is the half-width of the posts it hangs between.
func gate(hinge: Vector3, latch: Vector3, open := 0.0, post := 0.12) -> void:
	var dir := _flat_dir(hinge, latch)
	var width := Vector2(latch.x - hinge.x, latch.z - hinge.z).length() - 2.0 * post - 0.08
	var frame := Transform3D(Basis(UP, atan2(dir.x, dir.z) - PI * 0.5 + open), hinge + dir * (post + 0.02))
	var foot := maxf(0.0, latch.y - hinge.y) + 0.1
	var wood := _tone(OAK_FRESH, 0.07)
	_box_at(mid, frame, Vector3(0.05, foot - 0.04, 0.0), Vector3(0.1, 1.24, 0.09), wood, _fin(Finish.WOOD))
	_box_at(mid, frame, Vector3(width - 0.035, foot, 0.0), Vector3(0.07, 1.13, 0.07), wood, _fin(Finish.WOOD))
	for k in 5:
		var y: float = [0.06, 0.28, 0.5, 0.76, 1.02][k]
		var t := 0.1 if k == 4 else 0.065
		_box_at(mid, frame, Vector3(width * 0.5, foot + y, 0.0), Vector3(width, t, 0.085 if k == 4 else 0.045), wood, _fin(Finish.WOOD))
	_box_at(mid, frame, Vector3(width * 0.5, foot + 0.02, 0.04), Vector3(0.06, 1.08, 0.035), wood, _fin(Finish.WOOD))
	_beam(mid, frame * Vector3(0.12, foot + 0.1, 0.04), frame * Vector3(width * 0.5 - 0.04, foot + 1.02, 0.04), frame.basis.z, 0.035, 0.065, wood, _fin(Finish.WOOD))
	# Iron hinge straps on the heel.
	for y: float in [0.3, 1.02]:
		_box_at(near, frame, Vector3(0.2, foot + y - 0.02, 0.0), Vector3(0.36, 0.04, 0.1), IRON, _fin(Finish.IRON))
	solids.append(Transform3D(Basis(frame.basis.x * width, UP * 1.15, frame.basis.z * 0.1), frame * Vector3(width * 0.5, foot + 0.57, 0.0)))


## Woven wattle hurdles along `points` over ground `height`, each 1.8 m panel
## between two stakes, sheared to the slope. `gaps`: distances along the
## line left open (one panel wide).
func hurdles(points: PackedVector2Array, height: Callable, seed: int, gaps := PackedFloat32Array()) -> void:
	rng.seed = seed
	var specials := []
	for d in gaps:
		specials.append([d, 1.9, &"gap"])
	var spans := _spans(points, height, 1.85, specials)
	if spans.is_empty():
		return
	var closed := points[0].distance_to(points[points.size() - 1]) < 0.05
	var wood := _tone(HAZEL, 0.06)
	for i in spans.size() + (0 if closed else 1):
		var s: Dictionary = spans[mini(i, spans.size() - 1)]
		var g: Vector3 = s.a if i < spans.size() else s.b
		var lean := Vector3(rng.randf_range(-0.04, 0.04), 1.0, rng.randf_range(-0.04, 0.04))
		_rod(near, g - UP * 0.25, g + lean * 1.2, 0.06, _tone(OAK, 0.06), _fin(Finish.WOOD))
	for s: Dictionary in spans:
		if s.tag == &"gap":
			continue
		var dir := _flat_dir(s.a, s.b)
		var a: Vector3 = s.a + dir * 0.035
		var b: Vector3 = s.b - dir * 0.035
		var y := (UP * rng.randf_range(0.96, 1.03)).rotated(dir, rng.randf_range(-0.05, 0.05))
		_box(near, (a + b) * 0.5 + UP * 0.03 + y * 0.5, b - a, y, _side(a, b) * 0.055, _tone(wood, 0.07), _fin(Finish.WATTLE))
	for run: Array in _runs(spans, 12.0, 0.15):
		var a: Vector3 = run[0]
		var b: Vector3 = run[run.size() - 1]
		_box(line_far, (a + b) * 0.5 + UP * 0.52, b - a, UP * 0.98, _side(a, b) * 0.07, wood * 0.85, _fin(Finish.PLAIN))
		solids.append(Transform3D(Basis(b - a, UP * 1.05, _side(a, b) * 0.1), (a + b) * 0.5 + UP * 0.52))


## A dry-stone wall along `points` over ground `height`: three battered
## courses of irregular stone and a cope of upright stones, ~1.2 m high.
## `gates` (distances) get stone pillars and a five-bar gate, `stiles`
## through-stones to climb.
func wall(points: PackedVector2Array, height: Callable, seed: int, gates := PackedFloat32Array(),
		stiles := PackedFloat32Array(), open_share := 0.5) -> void:
	rng.seed = seed
	var specials := []
	for d in gates:
		specials.append([d, 3.9, &"gate"])
	for d in stiles:
		specials.append([d, 2.6, &"stile"])
	var spans := _spans(points, height, 2.6, specials)
	if spans.is_empty():
		return
	var stone := _tone(LIMESTONE if rng.randf() < 0.6 else GRITSTONE, 0.05)
	for i in spans.size():
		var s: Dictionary = spans[i]
		var a: Vector3 = s.a
		var b: Vector3 = s.b
		var dir := _flat_dir(a, b)
		var side := _side(a, b)
		if s.tag == &"gate":
			for g: Vector3 in [a, b]:
				var p := Transform3D(Basis(dir, UP, side), g)
				_box_at(mid, p, Vector3(0.0, -0.1, 0.0), Vector3(0.56, 1.42, 0.64), _tone(stone, 0.04), _fin(Finish.STONE))
				_box_at(mid, p, Vector3(0.0, 1.32, 0.0), Vector3(0.66, 0.13, 0.72), _tone(stone, 0.04), _fin(Finish.STONE))
				solids.append(Transform3D(Basis(dir * 0.66, UP * 1.45, side * 0.72), g + UP * 0.72))
			var angle := rng.randf_range(1.1, 1.8) * (1.0 if rng.randf() < 0.5 else -1.0) if rng.randf() < open_share else 0.0
			gate(a, b, angle, 0.28)
			continue
		# Courses, each a little narrower than the one below and a little
		# out of line; they run 5 cm into the next stretch to hide the joins.
		var first: bool = i == 0 or spans[i - 1].tag == &"gate"
		var last: bool = i == spans.size() - 1 or spans[i + 1].tag == &"gate"
		var x := b - a
		var ext := x.normalized() * 0.05
		var p0 := a - (Vector3.ZERO if first else ext)
		var p1 := b + (Vector3.ZERO if last else ext)
		var top := -0.12
		for c: Vector2 in [Vector2(0.48, 0.62), Vector2(0.36, 0.54), Vector2(0.27, 0.46)]:
			var hh := c.x + rng.randf_range(-0.03, 0.03)
			var w := c.y + rng.randf_range(-0.025, 0.025)
			var bottom := top - 0.01
			top = bottom + hh
			var yaw := rng.randf_range(-0.012, 0.012)
			var cx := (p1 - p0).rotated(UP, yaw)
			_box(mid, (p0 + p1) * 0.5 + UP * (bottom + hh * 0.5) + side * rng.randf_range(-0.02, 0.02),
					cx, UP * hh, side.rotated(UP, yaw) * w, _tone(stone, 0.05), _fin(Finish.STONE))
		# The cope: stones set on edge, tall and short, all leaning a little
		# the same way.
		var length := Vector2(x.x, x.z).length()
		var t := rng.randf_range(0.0, 0.1)
		var lean := rng.randf_range(0.05, 0.2)
		var tall := true
		while t < length - 0.08:
			var l := rng.randf_range(0.17, 0.26)
			var hc := rng.randf_range(0.22, 0.28) if tall else rng.randf_range(0.15, 0.2)
			tall = not tall
			var at := a.lerp(b, (t + l * 0.5) / length)
			var rot := Basis(side, lean + rng.randf_range(-0.1, 0.1)) * Basis(UP, rng.randf_range(-0.1, 0.1))
			_box(near, at + UP * (top + hc * 0.5 - 0.03), rot * (dir * l), rot * (UP * hc), rot * (side * rng.randf_range(0.34, 0.42)),
					_tone(stone, 0.08), _fin(Finish.STONE))
			t += l + rng.randf_range(0.0, 0.03)
		_box(line_far, (a + b) * 0.5 + UP * (top + 0.09), x, UP * 0.2, side * 0.38, stone * 0.92, _fin(Finish.STONE))
		if s.tag == &"stile":
			# Through-stones: three long flat stones sticking out both sides.
			var m := (a + b) * 0.5
			for k in 3:
				_box(mid, m + dir * (k - 1) * 0.38 + UP * (0.3 + k * 0.29), dir * 0.24, UP * 0.08, side * 1.22, _tone(stone, 0.06), _fin(Finish.STONE))
	for run: Array in _runs(spans, 24.0, 0.12):
		var a: Vector3 = run[0]
		var b: Vector3 = run[run.size() - 1]
		var side := _side(a, b)
		_box(far, (a + b) * 0.5 + UP * 0.47, b - a, UP * 1.05, side * 0.54, stone * 0.85, _fin(Finish.PLAIN))
		_box(far, (a + b) * 0.5 + UP * 1.09, b - a, UP * 0.2, side * 0.38, stone * 0.8, _fin(Finish.PLAIN))
	for run: Array in _runs(spans, 12.0, 0.12):
		var a: Vector3 = run[0]
		var b: Vector3 = run[run.size() - 1]
		solids.append(Transform3D(Basis(b - a, UP * 1.25, _side(a, b) * 0.62), (a + b) * 0.5 + UP * 0.6))


# --- Stooks -----------------------------------------------------------------

## Rows of stooks over a cut field (`field`: polygon in x, z) on ground
## `height`. Rows run at `row_angle` (radians from +x; NAN: along the field's
## longest edge), `row_gap` apart, stooks `step` apart along them, none
## nearer the edge than `margin`, nor inside any (x, z, radius) of `avoid`;
## at most `most` (-1: no limit). The odd one is missing and the odd sheaf
## lies fallen. Returns how many stooks.
func stooks(field: PackedVector2Array, height: Callable, seed: int, row_angle := NAN, row_gap := 6.0,
		step := 4.0, margin := 3.0, avoid: Array = [], most := -1) -> int:
	rng.seed = seed
	if field.size() < 3:
		return 0
	if is_nan(row_angle):
		var best := 0.0
		for i in field.size():
			var e := field[(i + 1) % field.size()] - field[i]
			if e.length() > best:
				best = e.length()
				row_angle = e.angle()
	var dir := Vector2.from_angle(row_angle)
	var nrm := Vector2(-dir.y, dir.x)
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p in field:
		var q := Vector2(p.dot(dir), p.dot(nrm))
		lo = lo.min(q)
		hi = hi.max(q)
	var count := 0
	var v := lo.y + margin
	while v <= hi.y - margin + 0.01:
		var u := lo.x + margin + rng.randf_range(0.0, step * 0.4)
		while u <= hi.x - margin + 0.01:
			var p := dir * (u + rng.randf_range(-0.3, 0.3)) + nrm * (v + rng.randf_range(-0.25, 0.25))
			u += step * rng.randf_range(0.88, 1.12)
			if not Geometry2D.is_point_in_polygon(p, field) or _edge_distance(p, field) < margin:
				continue
			var clear := true
			for c: Vector3 in avoid:
				if p.distance_to(Vector2(c.x, c.y)) < c.z:
					clear = false
			if not clear or rng.randf() < 0.05:
				continue
			var g := Vector3(p.x, float(height.call(p)), p.y)
			add_stook(Transform3D(Basis(UP, rng.randf() * TAU), g), rng.randf() < 0.45)
			count += 1
			if rng.randf() < 0.06:
				var off := Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.8, 1.3)
				var sp := p + off
				sheaf(Transform3D(Basis(UP, rng.randf() * TAU), Vector3(sp.x, float(height.call(sp)), sp.y)))
			if most > 0 and count >= most:
				return count
		v += row_gap
	return count


## One stook standing at `at` (origin on the ground): 8 sheaves in two rows
## or 6 in a ring.
func add_stook(at: Transform3D, eight := false) -> void:
	var s := rng.randf_range(0.92, 1.08)
	var b := at.basis * Basis.from_scale(Vector3(s, s * rng.randf_range(0.95, 1.05), s))
	var c := Color(1.0, 1.0, 1.0).lerp(Color(0.9, 0.86, 0.78), rng.randf()) * rng.randf_range(0.92, 1.05)
	var o := at.origin - UP * 0.03
	stook.put(&"stook8" if eight else &"stook6", b, o, c, Color(Finish.STRAW, 0.0, 1.0, 0.0))
	stook_far.put(&"tent", b * Basis.from_scale(Vector3(1.3, 1.0, 1.0) if eight else Vector3.ONE), o, STRAW * c * 0.9, Color(Finish.STRAW, 0.0, 1.0, 0.0))


## One sheaf lying on the ground, its middle at `at`'s origin.
func sheaf(at: Transform3D) -> void:
	var b := at.basis * Basis(Vector3.BACK, -PI * 0.5 + rng.randf_range(-0.08, 0.08))
	stook.put(&"sheaf", b, at.origin - at.basis.x * 0.57 + UP * 0.08, Color(1.0, 1.0, 1.0) * rng.randf_range(0.88, 1.02),
			Color(Finish.STRAW, 0.0, 1.0, 0.0))


# --- Buildings and things ----------------------------------------------------

## A field shed or animal shelter at `at` (origin on the ground at its
## middle, open front towards +z): 4 m wide, 3 m deep, ridge 3 m; timber
## frame, weatherboarded back and sides, thatch or shingles.
func shed(at: Transform3D, seed: int) -> void:
	rng.seed = seed
	var thatched := rng.randf() < 0.5
	var w := 4.0
	var d := 3.0
	var eave := 1.85 if thatched else 2.05
	var ridge := 3.0
	var wood := _tone(OAK, 0.06)
	var boards := _tone(OAK * 1.05, 0.06)
	for x: float in [-w * 0.5 + 0.09, w * 0.5 - 0.09]:
		for z: float in [-d * 0.5 + 0.09, d * 0.5 - 0.09]:
			_box_at(mid, at, Vector3(x, -0.1, z), Vector3(0.18, eave - 0.06, 0.18), wood, _fin(Finish.WOOD))
	if rng.randf() < 0.5:
		_box_at(mid, at, Vector3(rng.randf_range(-0.3, 0.3), -0.1, d * 0.5 - 0.09), Vector3(0.16, eave - 0.06, 0.16), wood, _fin(Finish.WOOD))
	# Plates along the eaves, tie beams across the gables, a king post.
	for z: float in [-d * 0.5 + 0.09, d * 0.5 - 0.09]:
		_box_at(mid, at, Vector3(0.0, eave - 0.2, z), Vector3(w + 0.12, 0.18, 0.2), wood, _fin(Finish.WOOD))
	for x: float in [-w * 0.5 + 0.09, w * 0.5 - 0.09]:
		_box_at(mid, at, Vector3(x, eave - 0.18, 0.0), Vector3(0.2, 0.18, d + 0.1), wood, _fin(Finish.WOOD))
	# Weatherboards outside the posts at the back and both ends.
	_box_at(mid, at, Vector3(0.0, 0.04, -d * 0.5 - 0.0), Vector3(w + 0.04, eave - 0.1, 0.04), boards, _fin(Finish.WOOD, 0.21))
	for sgn: float in [-1.0, 1.0]:
		_box_at(mid, at, Vector3(sgn * (w * 0.5 + 0.005), 0.04, 0.0), Vector3(0.04, eave - 0.1, d + 0.03), boards, _fin(Finish.WOOD, 0.21))
		# The gable triangle above, boarded too.
		var g := at.basis
		mid.put(&"wedge", Basis(g.z * (d + 0.03), g.y * (ridge - eave + 0.05), -g.x * 0.04),
				at * Vector3(sgn * (w * 0.5 + 0.005), eave - 0.05 + (ridge - eave + 0.05) * 0.5, 0.0), boards, _fin(Finish.WOOD, 0.21))
	# The roof: two slabs from the ridge down past the eaves, a ridge on top.
	var t := 0.3 if thatched else 0.07
	var over := 0.45 if thatched else 0.3
	var rise := ridge - eave
	var run := d * 0.5
	var slope := sqrt(rise * rise + run * run)
	var roof := _tone(THATCH if thatched else SHINGLE, 0.07)
	var fin := _fin(Finish.THATCH) if thatched else _fin(Finish.SHINGLE)
	for sgn: float in [-1.0, 1.0]:
		var u := Vector3(0.0, -rise, sgn * run) / slope
		var n := Vector3(0.0, run, sgn * rise) / slope
		var length := slope + over
		var c := Vector3(0.0, ridge, 0.0) + u * (length * 0.5) + n * (t * 0.5)
		mid.put(&"box", at.basis * Basis(Vector3(w + (0.7 if thatched else 0.5), 0.0, 0.0), n * t, u * sgn * length),
				at * c, roof, fin)
	var rb := at.basis * Basis(Vector3.RIGHT, PI * 0.25)
	var rs := 0.55 if thatched else 0.24
	mid.put(&"box", Basis(rb.x * (w + (0.75 if thatched else 0.5)), rb.y * rs, rb.z * rs), at * Vector3(0.0, ridge + t * 0.6, 0.0),
			roof * 0.85, fin)
	# Inside: straw on the floor, a heap of hay, a manger along the back.
	_box_at(near, at, Vector3(0.0, 0.0, 0.0), Vector3(w - 0.4, 0.05, d - 0.4), _tone(STRAW * 0.85), _fin(Finish.STRAW))
	if rng.randf() < 0.7:
		near.put(&"dome", at.basis * Basis.from_scale(Vector3(1.6, 1.1, 1.3)), at * Vector3(-0.9, 0.5, -0.5), _tone(HAY), _fin(Finish.HAY))
	_box_at(near, at, Vector3(0.8, 0.45, -d * 0.5 + 0.4), Vector3(1.6, 0.35, 0.45), _tone(OAK_FRESH), _fin(Finish.WOOD, 0.18))
	for x: float in [0.1, 1.5]:
		_box_at(near, at, Vector3(x, 0.0, -d * 0.5 + 0.4), Vector3(0.08, 0.46, 0.4), wood, _fin(Finish.WOOD))
	_solid_at(at, Vector3(0.0, 0.0, -d * 0.5), Vector3(w + 0.1, eave, 0.1))
	for sgn: float in [-1.0, 1.0]:
		_solid_at(at, Vector3(sgn * w * 0.5, 0.0, 0.0), Vector3(0.1, eave, d))
	_solid_at(at, Vector3(0.0, eave - 0.1, 0.0), Vector3(w + 0.6, ridge - eave + 0.4, d + 0.8))
	# Far off: a block and a roof wedge.
	far.put(&"box", at.basis * Basis.from_scale(Vector3(w, eave, d)), at * Vector3(0.0, eave * 0.5, 0.0), boards * 0.9, _fin(Finish.PLAIN))
	var g2 := at.basis
	far.put(&"wedge", Basis(g2.z * (d + 2.0 * over), g2.y * (rise + 0.3), -g2.x * (w + 0.6)), at * Vector3(0.0, eave + (rise + 0.3) * 0.5 - 0.15, 0.0),
			roof * 0.9, _fin(Finish.PLAIN))


## A scarecrow at `at`: a pole and a cross-arm in an old tunic and sleeves,
## a sack head and a straw hat, rags hanging from the sleeves and hem that
## stream and flutter in the wind. 1.9 m (hat to 1.97).
func scarecrow(at: Transform3D, seed: int) -> void:
	rng.seed = seed
	var pole := _tone(OAK, 0.06)
	_rod(mid, at * Vector3(0.0, -0.3, 0.0), at * Vector3(0.0, 1.76, 0.0), 0.07, pole, _fin(Finish.WOOD))
	_rod(mid, at * Vector3(-0.72, 1.42, 0.0), at * Vector3(0.72, 1.44, 0.0), 0.05, pole, _fin(Finish.WOOD))
	var tunic: Color = CLOTHS[rng.randi() % CLOTHS.size()]
	var sleeve: Color = tunic if rng.randf() < 0.6 else CLOTHS[rng.randi() % CLOTHS.size()]
	tunic = _tone(tunic, 0.06)
	# Head: a stuffed sack, and a hat (straw or old felt).
	_box_at(near, at, Vector3(0.0, 1.54, 0.0), Vector3(0.24, 0.27, 0.2), _tone(SACK), _fin(Finish.CLOTH), rng.randf_range(-0.3, 0.3))
	var straw_hat := rng.randf() < 0.6
	var hat := _tone(STRAW * 0.9) if straw_hat else _tone(Color(0.24, 0.21, 0.18))
	var tilt := Basis(Vector3.RIGHT, rng.randf_range(-0.15, 0.15)) * Basis(Vector3.BACK, rng.randf_range(-0.15, 0.15))
	var hb := at.basis * tilt
	near.put(&"round", Basis(hb.x * 0.48, hb.y * 0.025, hb.z * 0.48), at * Vector3(0.0, 1.81, 0.0), hat,
			_fin(Finish.STRAW if straw_hat else Finish.CLOTH))
	near.put(&"cyl", Basis(hb.x * 0.25, hb.y * 0.16, hb.z * 0.25), at * Vector3(0.0, 1.81, 0.0) + hb.y * 0.09, hat,
			_fin(Finish.STRAW if straw_hat else Finish.CLOTH))
	# The tunic hangs from the shoulders (it sways a little), the sleeves
	# are stuffed and stay.
	rags.put(&"rag", at.basis * Basis.from_scale(Vector3(0.5, 0.7, 0.2)), at * Vector3(0.0, 1.47 - 0.35, 0.0), tunic, _fin(Finish.CLOTH, 0.0, 0.22))
	for sgn: float in [-1.0, 1.0]:
		_box_at(near, at, Vector3(sgn * 0.42, 1.34, 0.0), Vector3(0.5, 0.17, 0.17), _tone(sleeve, 0.05), _fin(Finish.CLOTH))
		_box_at(near, at, Vector3(sgn * 0.7, 1.36, 0.0), Vector3(0.08, 0.1, 0.12), _tone(STRAW), _fin(Finish.STRAW), sgn * 0.3)
	_box_at(near, at, Vector3(0.0, 1.44, 0.0), Vector3(0.12, 0.06, 0.12), _tone(STRAW), _fin(Finish.STRAW), 0.5)
	# Rags: strips from the sleeves and the hem.
	for i in rng.randi_range(7, 10):
		var from_sleeve := i < 4
		var x := (rng.randf_range(0.18, 0.62) * (1.0 if i % 2 == 0 else -1.0)) if from_sleeve else rng.randf_range(-0.2, 0.2)
		var y := 1.26 if from_sleeve else 0.78
		var z := rng.randf_range(-0.06, 0.06) if from_sleeve else (0.1 if rng.randf() < 0.5 else -0.1)
		var l := rng.randf_range(0.22, 0.5)
		var c: Color = (sleeve if from_sleeve else tunic) if rng.randf() < 0.6 else CLOTHS[rng.randi() % CLOTHS.size()]
		var rb := at.basis * Basis(UP, rng.randf_range(-0.5, 0.5))
		rags.put(&"rag", Basis(rb.x * rng.randf_range(0.05, 0.1), rb.y * l, rb.z * 0.012), at * Vector3(x, y - l * 0.5 + 0.02, z),
				_tone(c, 0.08), _fin(Finish.CLOTH, 0.0, 1.0))


## A hay wain at `at` (front towards +x): four spoked wheels, a bed with
## raves out over the wheels, hay ladders at both ends, shafts resting on
## the ground, a load of hay (full or half), a pitchfork against a wheel.
func wain(at: Transform3D, seed: int) -> void:
	rng.seed = seed
	var wood := _tone(OAK_FRESH, 0.06)
	var dark := _tone(OAK * 0.85, 0.05)
	var bx := at.basis.x
	var bz := at.basis.z
	for wheel: Vector4 in [Vector4(-1.0, 0.65, 0.88, 1.3), Vector4(1.15, 0.47, 0.82, 0.94)]:
		for sgn: float in [-1.0, 1.0]:
			var c := at * Vector3(wheel.x, wheel.y, sgn * wheel.z)
			mid.put(&"round", Basis(bx * wheel.w, -bz * 0.08, at.basis.y * wheel.w), c, dark, _fin(Finish.WHEEL, 12.0 if wheel.w > 1.0 else 10.0))
			_rod(near, c - bz * sgn * 0.16, c + bz * sgn * 0.14, 0.22, dark, _fin(Finish.WOOD))
		_box_at(mid, at, Vector3(wheel.x, wheel.y - 0.05, 0.0), Vector3(0.11, 0.1, 2.0 * wheel.z), dark, _fin(Finish.WOOD))
		_box_at(mid, at, Vector3(wheel.x, wheel.y + 0.04, 0.0), Vector3(0.22, 0.86 - wheel.y - 0.04 + 0.0, 1.2), wood, _fin(Finish.WOOD))
	for z: float in [-0.45, 0.45]:
		_box_at(mid, at, Vector3(0.0, 0.76, z), Vector3(3.7, 0.12, 0.12), wood, _fin(Finish.WOOD))
	_box_at(mid, at, Vector3(0.05, 0.88, 0.0), Vector3(3.5, 0.07, 1.22), wood, _fin(Finish.WOOD, 0.24))
	# Raves: rails out over the wheels on sloping standards.
	for sgn: float in [-1.0, 1.0]:
		_beam(mid, at * Vector3(-1.95, 1.4, sgn * 1.0), at * Vector3(1.95, 1.4, sgn * 1.0), at.basis.y, 0.08, 0.09, wood, _fin(Finish.WOOD))
		for x: float in [-1.6, -0.5, 0.5, 1.6]:
			_beam(mid, at * Vector3(x, 0.92, sgn * 0.58), at * Vector3(x, 1.42, sgn * 1.0), bx, 0.07, 0.06, wood, _fin(Finish.WOOD))
	# Hay ladders, leaning out over each end.
	for sgn: float in [-1.0, 1.0]:
		for z: float in [-0.75, 0.75]:
			_beam(mid, at * Vector3(sgn * 1.85, 0.95, z * 0.9), at * Vector3(sgn * 2.3, 2.45, z), bz, 0.06, 0.07, wood, _fin(Finish.WOOD))
		for k in 3:
			var f := 0.35 + k * 0.3
			var x := lerpf(1.85, 2.3, f) * sgn
			_rod(near, at * Vector3(x, lerpf(0.95, 2.45, f), -0.72), at * Vector3(x, lerpf(0.95, 2.45, f), 0.72), 0.045, wood, _fin(Finish.WOOD))
	# Shafts down to the ground in front, a bar across.
	for sgn: float in [-1.0, 1.0]:
		_beam(mid, at * Vector3(1.2, 0.8, sgn * 0.48), at * Vector3(4.0, 0.06, sgn * 0.4), bz, 0.08, 0.09, wood, _fin(Finish.WOOD))
	_rod(near, at * Vector3(1.75, 0.65, -0.47), at * Vector3(1.75, 0.65, 0.47), 0.06, wood, _fin(Finish.WOOD))
	# The load.
	var full := rng.randf() < 0.65
	var hay := _tone(HAY, 0.06)
	var load := 0.85 if full else 0.4
	_box_at(mid, at, Vector3(0.0, 0.95, 0.0), Vector3(3.6, 0.45, 1.15), hay, _fin(Finish.HAY))
	_box_at(mid, at, Vector3(0.0, 1.38, 0.0), Vector3(3.9, load, 2.15), hay, _fin(Finish.HAY))
	var top := (0.7 if full else 0.35) * rng.randf_range(0.9, 1.1)
	mid.put(&"dome", at.basis * Basis.from_scale(Vector3(4.0, top, 2.2)), at * Vector3(0.0, 1.38 + load - 0.04 + top * 0.5, 0.0), _tone(hay, 0.04), _fin(Finish.HAY))
	# A pitchfork against a rear wheel.
	var foot := at * Vector3(-0.6, 0.0, 1.55)
	var tip := at * Vector3(-1.05, 1.7, 1.02)
	_rod(near, foot, tip, 0.035, _tone(OAK_FRESH), _fin(Finish.WOOD))
	_beam(near, tip, tip + (tip - foot).normalized() * 0.3, bx, 0.02, 0.12, IRON, _fin(Finish.IRON))
	_solid_at(at, Vector3(0.0, 0.0, 0.0), Vector3(4.3, 1.38 + load + (0.7 if full else 0.35), 2.2))
	far.put(&"box", at.basis * Basis.from_scale(Vector3(3.9, load + 1.0, 2.15)), at * Vector3(0.0, 1.3 + load * 0.5, 0.0), hay * 0.9, _fin(Finish.PLAIN))


## Straw bee skeps on a bench under a little lean-to roof, at `at` (front
## towards +z).
func skeps(at: Transform3D, seed: int) -> void:
	rng.seed = seed
	var wood := _tone(OAK, 0.06)
	_box_at(near, at, Vector3(0.0, 0.52, 0.0), Vector3(2.0, 0.06, 0.5), _tone(OAK_FRESH), _fin(Finish.WOOD))
	for x: float in [-0.85, 0.0, 0.85]:
		_box_at(near, at, Vector3(x, -0.1, 0.0), Vector3(0.08, 0.62, 0.34), wood, _fin(Finish.WOOD))
	for p: Vector3 in [Vector3(-1.05, 1.38, -0.4), Vector3(1.05, 1.38, -0.4), Vector3(-1.05, 1.18, 0.45), Vector3(1.05, 1.18, 0.45)]:
		_box_at(near, at, Vector3(p.x, -0.15, p.z), Vector3(0.09, p.y + 0.15, 0.09), wood, _fin(Finish.WOOD))
	var tilt := atan2(0.2, 0.85)
	var rb := at.basis * Basis(Vector3.RIGHT, tilt)
	near.put(&"box", Basis(rb.x * 2.4, rb.y * 0.04, rb.z * 1.2), at * Vector3(0.0, 1.32, 0.02), _tone(SHINGLE), _fin(Finish.SHINGLE))
	var n := rng.randi_range(3, 4)
	for i in n:
		var x := (i - (n - 1) * 0.5) * (1.7 / n) + rng.randf_range(-0.04, 0.04)
		near.put(&"round", at.basis * Basis.from_scale(Vector3(0.5, 0.03, 0.5)), at * Vector3(x, 0.565, 0.0), wood, _fin(Finish.WOOD))
		var h := rng.randf_range(0.42, 0.5)
		var s := rng.randf_range(0.4, 0.46)
		var b := at.basis * Basis(UP, rng.randf() * TAU)
		near.put(&"dome", Basis(b.x * s, b.y * h, b.z * s), at * Vector3(x, 0.58 + h * 0.5, 0.0), _tone(STRAW * 0.85, 0.06), _fin(Finish.SKEP))
		_box_at(near, at, Vector3(x, 0.58, s * 0.47), Vector3(0.07, 0.035, 0.03), Color(0.06, 0.05, 0.04), _fin(Finish.PLAIN))
		if rng.randf() < 0.35:
			near.put(&"dome", Basis(b.x * (s + 0.12), b.y * 0.16, b.z * (s + 0.12)), at * Vector3(x, 0.58 + h * 0.86, 0.0), _tone(STRAW * 0.75), _fin(Finish.STRAW))


## A sheepfold of hurdles: a rectangle `size` about `centre` (x, z), turned
## `yaw`, with a gap on one side and a hurdle swung open beside it.
func sheepfold(centre: Vector2, size: Vector2, yaw: float, height: Callable, seed: int) -> void:
	var h := size * 0.5
	var pts := PackedVector2Array()
	for c: Vector2 in [Vector2(-h.x, -h.y), Vector2(h.x, -h.y), Vector2(h.x, h.y), Vector2(-h.x, h.y), Vector2(-h.x, -h.y)]:
		pts.append(centre + c.rotated(yaw))
	var gap := size.x * 2.0 + size.y + size.y * 0.5
	hurdles(pts, height, seed, PackedFloat32Array([gap]))
	# The loose hurdle swung open, leaning on the gap's stake.
	var p := centre + Vector2(-h.x, 0.0).rotated(yaw)
	var g := Vector3(p.x, float(height.call(p)), p.y)
	var dir := Vector3(-1.0, 0.0, 0.3).rotated(UP, -yaw).normalized()
	var a := g + Vector3(0.0, 0.0, 0.95).rotated(UP, -yaw)
	var lean := (UP * 1.0).rotated(dir, 0.12)
	_box(near, a + dir * 0.9 + UP * 0.03 + lean * 0.5, dir * 1.8, lean, dir.cross(UP).normalized() * 0.055, _tone(HAZEL, 0.06), _fin(Finish.WATTLE))
	# A trough inside.
	var t := centre + Vector2(h.x * 0.5, h.y * 0.4).rotated(yaw)
	_box_at(near, Transform3D(Basis(UP, -yaw), Vector3(t.x, float(height.call(t)), t.y)), Vector3.ZERO, Vector3(1.4, 0.3, 0.4), _tone(OAK), _fin(Finish.WOOD, 0.2))


## A dew pond (clay-lined, `radius` of water) with a stone trough beside it.
func dew_pond(at: Transform3D, seed: int, radius := 2.4) -> void:
	rng.seed = seed
	var b := at.basis
	near.put(&"round", Basis(b.x * (radius * 2.0 + 0.9), b.y * 0.12, b.z * (radius * 2.0 + 0.9)), at * Vector3(0.0, -0.03, 0.0), _tone(CLAY), _fin(Finish.EARTH))
	near.put(&"round", Basis(b.x * radius * 2.0, b.y * 0.04, b.z * radius * 2.0), at * Vector3(0.0, 0.03, 0.0), WATER, _fin(Finish.WATER))
	var t := at * Transform3D(Basis(UP, rng.randf_range(-0.3, 0.3)), Vector3(radius + 1.1, 0.0, 0.0))
	var stone := _tone(GRITSTONE, 0.05)
	for z: float in [-0.25, 0.25]:
		_box_at(mid, t, Vector3(0.0, 0.0, z), Vector3(1.8, 0.58, 0.1), stone, _fin(Finish.STONE))
	for x: float in [-0.85, 0.85]:
		_box_at(mid, t, Vector3(x, 0.0, 0.0), Vector3(0.1, 0.58, 0.4), stone, _fin(Finish.STONE))
	_box_at(mid, t, Vector3(0.0, 0.0, 0.0), Vector3(1.62, 0.12, 0.42), stone, _fin(Finish.STONE))
	_box_at(near, t, Vector3(0.0, 0.42, 0.0), Vector3(1.62, 0.02, 0.42), WATER, _fin(Finish.WATER))
	_solid_at(t, Vector3.ZERO, Vector3(1.8, 0.58, 0.6))


## A heavy plough left at a field's edge, at `at` (front towards +x): a
## two-wheeled fore-carriage, beam, coulter, share, mouldboard, handles.
func plough(at: Transform3D, seed: int) -> void:
	rng.seed = seed
	var wood := _tone(OAK * 1.05, 0.06)
	var bz := at.basis.z
	_beam(near, at * Vector3(1.35, 0.62, 0.0), at * Vector3(-0.55, 0.3, 0.0), bz, 0.12, 0.13, wood, _fin(Finish.WOOD))
	_box_at(near, at, Vector3(1.35, 0.26, 0.0), Vector3(0.08, 0.08, 0.8), wood, _fin(Finish.WOOD))
	_box_at(near, at, Vector3(1.35, 0.3, 0.0), Vector3(0.1, 0.3, 0.1), wood, _fin(Finish.WOOD))
	for sgn: float in [-1.0, 1.0]:
		near.put(&"round", Basis(at.basis.x * 0.6, -bz * 0.05, at.basis.y * 0.6), at * Vector3(1.35, 0.3, sgn * 0.36), wood * 0.9, _fin(Finish.WHEEL, 6.0))
	_box_at(near, at, Vector3(-0.55, 0.0, 0.0), Vector3(0.85, 0.07, 0.1), wood, _fin(Finish.WOOD))
	_box_at(near, at, Vector3(-0.05, 0.0, 0.04), Vector3(0.32, 0.05, 0.18), IRON, _fin(Finish.IRON), 0.35)
	_beam(near, at * Vector3(0.1, 0.5, 0.0), at * Vector3(-0.02, 0.03, 0.0), bz, 0.03, 0.08, IRON, _fin(Finish.IRON))
	_box_at(near, at, Vector3(-0.45, 0.05, 0.0), Vector3(0.06, 0.3, 0.06), wood, _fin(Finish.WOOD))
	var mb := at.basis * Basis(UP, -0.45) * Basis(Vector3.RIGHT, 0.25)
	near.put(&"box", Basis(mb.x * 0.75, mb.y * 0.32, mb.z * 0.03), at * Vector3(-0.4, 0.2, 0.17), _tone(OAK_FRESH), _fin(Finish.WOOD, 0.16))
	for sgn: float in [-1.0, 1.0]:
		_beam(near, at * Vector3(-0.85, 0.08, sgn * 0.06), at * Vector3(-1.8, 0.95, sgn * 0.3), bz, 0.05, 0.06, wood, _fin(Finish.WOOD))
	_rod(near, at * Vector3(-1.45, 0.64, -0.2), at * Vector3(-1.45, 0.64, 0.2), 0.04, wood, _fin(Finish.WOOD))


## A wooden spike harrow at `at`, lying on its tines or (`leaning`) stood on
## edge against something behind it (-z).
func harrow(at: Transform3D, seed: int, leaning := false) -> void:
	rng.seed = seed
	var wood := _tone(OAK, 0.06)
	var hf := at
	if leaning:
		hf = at * Transform3D(Basis(Vector3.RIGHT, -1.2), Vector3(0.0, 0.0, -0.25)) * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, 0.75))
	for k in 4:
		_box_at(near, hf, Vector3(0.0, 0.1, -0.6 + k * 0.4), Vector3(1.6, 0.08, 0.08), wood, _fin(Finish.WOOD))
	for x: float in [-0.7, 0.0, 0.7]:
		_box_at(near, hf, Vector3(x, 0.18, 0.0), Vector3(0.08, 0.06, 1.4), wood, _fin(Finish.WOOD))
	for k in 8:
		_box_at(near, hf, Vector3(-0.5 + (k % 4) * 0.33, 0.0, -0.6 + (k / 4) * 0.8 + 0.4 * (k % 2)), Vector3(0.03, 0.12, 0.03), IRON, _fin(Finish.IRON))


## A boundary stone, leaning a little, 0.75 m out of the ground.
func boundary_stone(at: Transform3D, seed: int) -> void:
	rng.seed = seed
	var b := at.basis * Basis(Vector3(rng.randf_range(-1.0, 1.0), 0.0, rng.randf_range(-1.0, 1.0)).normalized(), rng.randf_range(0.03, 0.1))
	_box_at(mid, Transform3D(b, at.origin), Vector3(0.0, -0.2, 0.0), Vector3(0.36, 0.95, 0.22), _tone(LIMESTONE * 0.95, 0.06), _fin(Finish.STONE))


## A stone wayside cross, 1.5 m: a step, a socket stone, shaft and arms.
func wayside_cross(at: Transform3D, seed: int) -> void:
	rng.seed = seed
	var stone := _tone(GRITSTONE * 1.05, 0.05)
	_box_at(mid, at, Vector3(0.0, -0.1, 0.0), Vector3(1.0, 0.22, 1.0), _tone(stone, 0.04), _fin(Finish.STONE))
	_box_at(mid, at, Vector3(0.0, 0.1, 0.0), Vector3(0.62, 0.3, 0.62), _tone(stone, 0.04), _fin(Finish.STONE))
	var b := at.basis * Basis(Vector3.RIGHT, rng.randf_range(-0.04, 0.04))
	var sh := Transform3D(b, at * Vector3(0.0, 0.38, 0.0))
	_box_at(mid, sh, Vector3.ZERO, Vector3(0.2, 1.12, 0.17), stone, _fin(Finish.STONE))
	_box_at(mid, sh, Vector3(0.0, 0.66, 0.0), Vector3(0.62, 0.16, 0.15), stone, _fin(Finish.STONE))
	_solid_at(at, Vector3.ZERO, Vector3(1.0, 1.5, 1.0))


## A pollard willow: a squat leaning trunk, a knobbly head and a crown of
## osier shoots with a few leafy tufts.
func willow(at: Transform3D, seed: int) -> void:
	rng.seed = seed
	var bark := _tone(Color(0.36, 0.34, 0.29), 0.06)
	var lean := Vector3(rng.randf_range(-0.12, 0.12), 1.0, rng.randf_range(-0.12, 0.12))
	var top := at * (lean * 1.9)
	_rod(mid, at * Vector3(0.0, -0.2, 0.0), top, 0.5, bark, _fin(Finish.WOOD))
	_rod(mid, top - UP * 0.1, top + UP * 0.35, 0.75, bark * 0.95, _fin(Finish.WOOD))
	for i in 10:
		var a := rng.randf() * TAU
		var tilt := rng.randf_range(0.15, 0.6)
		var d := Vector3(sin(tilt) * cos(a), cos(tilt), sin(tilt) * sin(a))
		var l := rng.randf_range(1.2, 2.4)
		var base := top + UP * 0.25 + Vector3(cos(a), 0.0, sin(a)) * 0.22
		_rod(near, base, base + d * l, rng.randf_range(0.03, 0.05), _tone(OSIER, 0.08), _fin(Finish.WOOD))
	# In leaf: a loose mop over the shoots, a few smaller clumps round it.
	near.put(&"dome", Basis(UP, rng.randf() * TAU) * Basis.from_scale(Vector3(2.3, 1.7, 2.1)), top + UP * 1.45, _tone(LEAF, 0.08), _fin(Finish.PLAIN))
	for i in 4:
		var a := TAU * i / 4.0 + rng.randf_range(-0.5, 0.5)
		near.put(&"dome", Basis.from_scale(Vector3(1.0, 0.9, 1.0)), top + Vector3(cos(a) * 0.9, 1.1 + rng.randf() * 0.8, sin(a) * 0.9), _tone(LEAF * 0.9, 0.1), _fin(Finish.PLAIN))
	solids.append(Transform3D(Basis.from_scale(Vector3(0.55, 2.3, 0.55)), at.origin + UP * 1.05))


# --- Helpers ----------------------------------------------------------------

static func _fin(kind: int, g := 0.0, free := 0.0) -> Color:
	return Color(kind, g, 0.0, free)


## A colour a little lighter or darker, and very slightly warmer or cooler.
func _tone(c: Color, v := 0.08) -> Color:
	var k := 1.0 + rng.randf_range(-v, v)
	var w := rng.randf_range(-v, v) * 0.3
	return Color(c.r * k * (1.0 + w), c.g * k, c.b * k * (1.0 - w))


func _box(b: Batch, center: Vector3, x: Vector3, y: Vector3, z: Vector3, color: Color, fin: Color) -> void:
	b.put(&"box", Basis(x, y, z), center, color, fin)


## A box standing in the frame `at`: `pos` is the middle of its underside.
func _box_at(b: Batch, at: Transform3D, pos: Vector3, size: Vector3, color: Color, fin: Color, turn := 0.0) -> void:
	var r := at.basis * Basis(UP, turn)
	b.put(&"box", Basis(r.x * size.x, r.y * size.y, r.z * size.z), at * (pos + Vector3(0.0, size.y * 0.5, 0.0)), color, fin)


## A beam from `from` to `to`, `w` wide and `h` deep, its depth towards `up`.
func _beam(b: Batch, from: Vector3, to: Vector3, up: Vector3, w: float, h: float, color: Color, fin: Color) -> void:
	var x := to - from
	var side := x.cross(up).normalized()
	var y := side.cross(x).normalized()
	b.put(&"box", Basis(x, y * h, side * w), (from + to) * 0.5, color, fin)


## A round rod (8-sided cylinder) from `from` to `to`, `d` thick.
func _rod(b: Batch, from: Vector3, to: Vector3, d: float, color: Color, fin: Color) -> void:
	var y := to - from
	var any := Vector3.RIGHT if absf(y.normalized().x) < 0.9 else Vector3.BACK
	var x := any.cross(y).normalized()
	var z := x.cross(y).normalized()
	b.put(&"cyl", Basis(x * d, y, z * d), (from + to) * 0.5, color, fin)


func _solid_at(at: Transform3D, pos: Vector3, size: Vector3) -> void:
	var r := at.basis
	solids.append(Transform3D(Basis(r.x * size.x, r.y * size.y, r.z * size.z), at * (pos + Vector3(0.0, size.y * 0.5, 0.0))))


static func _flat_dir(a: Vector3, b: Vector3) -> Vector3:
	return Vector3(b.x - a.x, 0.0, b.z - a.z).normalized()


## Level, to the right of the way from `a` to `b` (keeps boxes right-handed).
static func _side(a: Vector3, b: Vector3) -> Vector3:
	return _flat_dir(a, b).cross(UP)


static func _edge_distance(p: Vector2, poly: PackedVector2Array) -> float:
	var best := INF
	for i in poly.size():
		var c := Geometry2D.get_closest_point_to_segment(p, poly[i], poly[(i + 1) % poly.size()])
		best = minf(best, p.distance_to(c))
	return best


## Cuts the polyline `points` (x, z) into spans about `step` long on the
## ground `height`. `specials` are [distance along, width, tag]: each becomes
## one span of that width with that tag (a gate, a stile, a gap), if it fits
## wholly inside one straight piece. A span: {a, b (ground points), tag, seg}.
func _spans(points: PackedVector2Array, height: Callable, step: float, specials: Array) -> Array:
	var spans: Array = []
	var start := 0.0
	for i in points.size() - 1:
		var p := points[i]
		var q := points[i + 1]
		var length := p.distance_to(q)
		if length < 0.05:
			continue
		var cuts: Array = [[0.0, &""]]
		for s: Array in specials:
			var c: float = float(s[0]) - start
			var w: float = s[1]
			if c - w * 0.5 >= 0.0 and c + w * 0.5 <= length:
				cuts.append([c - w * 0.5, s[2]])
				cuts.append([c + w * 0.5, &""])
		cuts.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0])
		cuts.append([length, &""])
		for k in cuts.size() - 1:
			var s0: float = cuts[k][0]
			var s1: float = cuts[k + 1][0]
			if s1 - s0 < 0.05:
				continue
			var tag: StringName = cuts[k][1]
			var n := 1 if tag != &"" else maxi(1, roundi((s1 - s0) / step))
			for j in n:
				var a2 := p.lerp(q, (s0 + (s1 - s0) * j / n) / length)
				var b2 := p.lerp(q, (s0 + (s1 - s0) * (j + 1) / n) / length)
				spans.append({"a": Vector3(a2.x, float(height.call(a2)), a2.y), "b": Vector3(b2.x, float(height.call(b2)), b2.y),
						"tag": tag, "seg": i})
		start += length
	return spans


## Consecutive spans (gates break them) merged into runs of at most
## `longest` m, while the ground stays within `tolerance` m of a straight
## line from the run's start to its end. Each run: its ground points.
func _runs(spans: Array, longest: float, tolerance: float) -> Array:
	var runs: Array = []
	var cur: Array = []
	var seg := -1
	for s: Dictionary in spans:
		if s.tag == &"gate" or s.tag == &"gap":
			if cur.size() > 1:
				runs.append(cur)
			cur = []
			continue
		if not cur.is_empty() and s.seg == seg:
			var trial := cur.duplicate()
			trial.append(s.b)
			if _straight(trial, longest, tolerance):
				cur = trial
				continue
		if cur.size() > 1:
			runs.append(cur)
		cur = [s.a, s.b]
		seg = s.seg
	if cur.size() > 1:
		runs.append(cur)
	return runs


static func _straight(nodes: Array, longest: float, tolerance: float) -> bool:
	var a: Vector3 = nodes[0]
	var b: Vector3 = nodes[nodes.size() - 1]
	var length := Vector2(b.x - a.x, b.z - a.z).length()
	if length > longest:
		return false
	for k in range(1, nodes.size() - 1):
		var p: Vector3 = nodes[k]
		var t := Vector2(p.x - a.x, p.z - a.z).length() / maxf(length, 0.001)
		if absf(p.y - lerpf(a.y, b.y, t)) > tolerance:
			return false
	return true


# --- The family's own meshes ---------------------------------------------------

## Adds a triangle facing `out` (Godot's front faces wind clockwise).
static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, out: Vector3, uv := [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO],
		col := [Color.WHITE, Color.WHITE, Color.WHITE], normals := []) -> void:
	var pts := [a, b, c]
	var order := [0, 1, 2]
	if (b - a).cross(c - a).dot(out) > 0.0:
		order = [0, 2, 1]
	var flat := out.normalized()
	for k: int in order:
		st.set_color(col[k])
		st.set_uv(uv[k])
		st.set_normal(normals[k] if not normals.is_empty() else flat)
		st.add_vertex(pts[k])


## A unit triangular prism: base 1 wide at y = -0.5, apex at y = 0.5, 1 deep
## in z (a gable, a roof seen from afar).
static func _wedge_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var l := Vector3(-0.5, -0.5, 0.0)
	var r := Vector3(0.5, -0.5, 0.0)
	var t := Vector3(0.0, 0.5, 0.0)
	var f := Vector3(0.0, 0.0, 0.5)
	_tri(st, l + f, r + f, t + f, Vector3.BACK)
	_tri(st, l - f, r - f, t - f, Vector3.FORWARD)
	for e: Array in [[l, r, Vector3.DOWN], [r, t, Vector3(1.0, 0.5, 0.0)], [t, l, Vector3(-1.0, 0.5, 0.0)]]:
		var p: Vector3 = e[0]
		var q: Vector3 = e[1]
		_tri(st, p + f, q + f, q - f, e[2])
		_tri(st, p + f, q - f, p - f, e[2])
	return st.commit()


## A unit beehive dome: round, 1 across, from y = -0.5 (open) to 0.5.
static func _dome_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides := 10
	var rings := 5
	var prof: Array[Vector2] = []
	for k in rings + 1:
		var t := float(k) / rings
		prof.append(Vector2(0.5 * pow(cos(t * PI * 0.5), 0.65), -0.5 + t))
	for k in rings:
		for i in sides:
			var a0 := TAU * i / sides
			var a1 := TAU * (i + 1) / sides
			var p := func(r: Vector2, a: float) -> Vector3: return Vector3(r.x * cos(a), r.y, r.x * sin(a))
			var nrm := func(kk: int, a: float) -> Vector3:
				var t := (float(kk) + 0.0001) / rings
				return Vector3(cos(t * PI * 0.5) * cos(a), sin(t * PI * 0.5) * 0.9 + 0.1, cos(t * PI * 0.5) * sin(a)).normalized()
			var v00: Vector3 = p.call(prof[k], a0)
			var v01: Vector3 = p.call(prof[k], a1)
			var v10: Vector3 = p.call(prof[k + 1], a0)
			var v11: Vector3 = p.call(prof[k + 1], a1)
			var out := ((v00 + v11) * 0.5 * Vector3(1.0, 0.0, 1.0)).normalized() + UP * (float(k) / rings)
			_tri(st, v00, v01, v11, out, [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO], [Color.WHITE, Color.WHITE, Color.WHITE],
					[nrm.call(k, a0), nrm.call(k, a1), nrm.call(k + 1, a1)])
			if k < rings - 1:
				_tri(st, v00, v11, v10, out, [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO], [Color.WHITE, Color.WHITE, Color.WHITE],
						[nrm.call(k, a0), nrm.call(k + 1, a1), nrm.call(k + 1, a0)])
	return st.commit()


## One sheaf from `base` to `top`: butt splayed, tied at the waist, ears
## spread above, five-sided; colours baked in (stalks, band, ears), UV in
## metres (round, along).
static func _sheaf_into(st: SurfaceTool, base: Vector3, top: Vector3, turn: float) -> void:
	var axis := top - base
	var length := axis.length()
	var d := axis / length
	var e1 := d.cross(Vector3.BACK if absf(d.z) < 0.9 else Vector3.RIGHT).normalized()
	var e2 := d.cross(e1)
	var k := length / 1.15
	var ts: Array[float] = [0.0, 0.42, 0.8]
	var rs: Array[float] = [0.13 * k, 0.07 * k, 0.12 * k]
	var cols: Array[Color] = [Color(0.86, 0.68, 0.38), Color(0.64, 0.49, 0.28), Color(0.88, 0.7, 0.38)]
	var sides := 5
	var ring := func(j: int, i: int) -> Vector3:
		var a := turn + TAU * i / sides
		return base + axis * ts[j] + (e1 * cos(a) + e2 * sin(a)) * rs[j]
	var radial := func(i: int) -> Vector3:
		var a := turn + TAU * i / sides
		return (e1 * cos(a) + e2 * sin(a))
	for j in 2:
		for i in sides:
			var a := ring.call(j, i) as Vector3
			var b := ring.call(j, i + 1) as Vector3
			var c := ring.call(j + 1, i + 1) as Vector3
			var dd := ring.call(j + 1, i) as Vector3
			var out := (radial.call(i) as Vector3) + (radial.call(i + 1) as Vector3)
			var u0 := 0.5 * i / sides
			var u1 := 0.5 * (i + 1) / sides
			var v0 := ts[j] * length
			var v1 := ts[j + 1] * length
			_tri(st, a, b, c, out, [Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1)], [cols[j], cols[j], cols[j + 1]],
					[radial.call(i), radial.call(i + 1), radial.call(i + 1)])
			_tri(st, a, c, dd, out, [Vector2(u0, v0), Vector2(u1, v1), Vector2(u0, v1)], [cols[j], cols[j + 1], cols[j + 1]],
					[radial.call(i), radial.call(i + 1), radial.call(i)])
	var ear := Color(0.76, 0.56, 0.3)
	for i in sides:
		var a := ring.call(2, i) as Vector3
		var b := ring.call(2, i + 1) as Vector3
		var out := (radial.call(i) as Vector3) + (radial.call(i + 1) as Vector3) + d
		_tri(st, a, b, top, out, [Vector2(0.5 * i / sides, 0.8 * length), Vector2(0.5 * (i + 1) / sides, 0.8 * length), Vector2(0.0, length)],
				[cols[2], cols[2], ear], [radial.call(i), radial.call(i + 1), d])
	# The cut butt end, darker.
	var butt := Color(0.62, 0.52, 0.33)
	for i in range(1, sides - 1):
		_tri(st, ring.call(0, 0), ring.call(0, i), ring.call(0, i + 1), -d, [Vector2.ZERO, Vector2(0.1, 0.0), Vector2(0.0, 0.1)],
				[butt, butt, butt])


static func _sheaf_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_sheaf_into(st, Vector3.ZERO, Vector3(0.0, 1.15, 0.0), 0.0)
	return st.commit()


## A stook 1.2 m tall: six sheaves in a ring or eight in two rows, leaning
## together at the top.
static func _stook_mesh(count: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r := RandomNumberGenerator.new()
	r.seed = count * 101
	if count == 6:
		for i in 6:
			var a := TAU * i / 6.0 + r.randf_range(-0.15, 0.15)
			var dirv := Vector3(cos(a), 0.0, sin(a))
			_sheaf_into(st, dirv * r.randf_range(0.3, 0.36), dirv * 0.05 + Vector3(0.0, r.randf_range(1.12, 1.22), 0.0), r.randf() * TAU)
	else:
		for i in 8:
			var x := -0.48 + (i % 4) * 0.32 + r.randf_range(-0.03, 0.03)
			var z := 0.3 if i < 4 else -0.3
			_sheaf_into(st, Vector3(x, 0.0, z + r.randf_range(-0.03, 0.03)), Vector3(x * 0.7, r.randf_range(1.12, 1.2), z * 0.15), r.randf() * TAU)
	return st.commit()


## The stook far off: a five-sided tent, 5 triangles.
static func _tent_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var apex := Vector3(0.0, 1.18, 0.0)
	for i in 5:
		var a := Vector3(cos(TAU * i / 5.0), 0.0, sin(TAU * i / 5.0)) * 0.42
		var b := Vector3(cos(TAU * (i + 1) / 5.0), 0.0, sin(TAU * (i + 1) / 5.0)) * 0.42
		var out := (a + b).normalized() + UP * 0.35
		_tri(st, a, b, apex, out, [Vector2(0.0, 0.0), Vector2(0.4, 0.0), Vector2(0.2, 1.2)])
	return st.commit()
