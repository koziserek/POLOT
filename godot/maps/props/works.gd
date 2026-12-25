extends RefCounted
## Medieval building sites for the citadel: timber scaffolding against a wall
## or round a half-built tower, a treadwheel crane, a windlass hoist, a
## mason's lodge with its stone, sand, lime and tools, timber stacks, a
## sawpit and a trestle, a ramp for handcarts, an unfinished wall.
##
## Use: make one builder per area, call its pieces, then commit once.
##   var site = preload("res://maps/props/works.gd").new()
##   site.unfinished_wall(a, b, 9.0, 1.6, seed)
##   site.scaffold_wall(a, b, 8.0, 4, seed)
##   site.crane(Transform3D(...), seed)
##   var node: Node3D = site.commit(parent, "Works")
## Each piece takes its own seed, so a site comes out the same whatever is
## built before it. Everything shares one material and few MultiMeshes:
## all the boxes and cylinders of a builder go into three Soups (near, mid,
## far, as the woodwork's), the treadwheels, windlass drums, hanging loads
## and heaps into one MultiMesh each.
##
## Pieces (sizes in m; triangles: a soup box 12, a soup cylinder 32):
## - scaffold_wall(a, b, height, lifts): a putlog scaffold on one side of a
##   wall. Standards (poles Ø0.12, spliced above 8.5 m) every ~2 m, 1.3 m
##   out from the face; ledgers Ø0.1 at every lift (height / lifts, meant to
##   be ~2 m), lashed alternately inside and outside the standards in runs of
##   2-3 bays; putlogs Ø0.1 from 0.15 m inside the wall to past the outer
##   ledger at every standard and lift; decks of three planks 0.18 x 0.05
##   (0.6 m with gaps) 0.4-1.0 m out from the face, at the top lift, every
##   second lift below it and the first; zigzag diagonal braces up every
##   third bay; ladders between decks; a rail, rope or hurdle guard on the
##   top deck. A 10 m wall on 4 lifts: ~330 soup pieces, ~5.5 k triangles.
## - scaffold_tower(centre, radius, height, lifts): the same round a round
##   tower, chords between standards on a ring 1.3 m outside it (an even
##   number of bays, ~2 m); or an arc of it. R 5 m to 14 m: 20 bays, 7 lifts,
##   the bulk of a tower site's ~20 k triangles (`near` drops at 120 m).
## - unfinished_wall(a, b, height, thick): coursed ashlar, toothed ends,
##   racked back towards the top, the rubble core showing on top, a few
##   loose blocks. ~20 boxes.
## - unfinished_tower(centre, radius, height, thick): 24 wall segments
##   to an uneven top. ~30 boxes.
## - crane(at): a treadwheel crane, mast 8.5 m on crossed sills with struts,
##   a jib 8 m out at ~10 m high with a king post and stays, the wheel Ø4.5 x
##   1.2 m on its own A-frames behind, the rope over the mast head and jib
##   tip, a stone block on a lewis hanging, lifted 3 m and lowered again
##   every 48 s (the wheel turns with it, the block sways a little).
##   ~40 soup pieces + wheel 1000 tris + load 160 tris.
## - windlass(at): shear legs 5.5 m with a guy rope, a windlass drum with
##   two cranks between trestles, a bucket of mortar going up and down.
## - lodge(at): an open lean-to 4 x 3 m, 3.1 m at the back, shingle roof,
##   board back wall, a hurdle side, two bankers with blocks on them,
##   templates on the wall, a lime barrel, a mortar trough, a hod.
## - stone_blocks(at), rubble_pile(at), sand_heap(at, radius),
##   timber_stack(at), sawpit(at), trestle(at), cart_ramp(at, rise).
##
## The whole specimens group (one wall site with its crane and one tower
## site), measured: 1337 instances, ~33 k triangles, 591 solid boxes, 25
## draw calls (+ shadow passes). It straddles the soups' cell lines (x = 0,
## z = 0), so each of near/mid/far splits into 4 cells x (box, cylinder);
## placed inside one cell it is 11 (3 soups x 2 + 5 own meshes).
##
## Solid for the drone: everything a drone should hit is listed as a box in
## the committed node's meta "solids": an Array of {xf: Transform3D (origin at
## the box's centre, unit axes), size: Vector3 (full edges)}. The list holds:
## every standard (0.14 square), ledger, putlog and brace (0.1), every deck
## (0.62 x 0.05 per bay), the ladders (0.62 x 0.12), hurdles, the crane's
## sills, mast, struts, jib and wheel house, the windlass frame, the lodge's
## roof and posts, the walls and tower segments, stacks and heaps. Ropes,
## lashings, rails, rungs and the hanging loads are not. Bays are ~2 m wide
## and lifts ~2 m high; between the wall and the standards runs a corridor
## 1.1 m wide and 1.8 m high on every lift, open at both ends of a wall
## scaffold (ladders stand in it here and there, at the ends).
##
## Where in the city (audit 4.7): a T1 house front near MARKET-HALL, 20 m of
## the tier 3 wall's inner face, the top of T7-TOWER (scaffold_tower over
## the top 20 m: pass the base at that height; standards then stand on the
## last finished course), a tower at gate 4. The scaffold needs the wall it
## leans on: putlogs go 0.15 m into it at every lift up to `height`. Leave
## ~8 m in front of a crane's jib and 6 m behind its mast for the wheel.
## Draw ranges: near 120 m (no shadows), mid 330 m, far 650 m (standards
## and the crane's mast and jib only: the site's silhouette).

const Soup := preload("res://maps/citadel_soup.gd")
const SHADER := preload("res://maps/shaders/props_works.gdshader")

## Surfaces, as props_works.gdshader draws them.
enum S { PLAIN, POLE, SAWN, ROPE, ASHLAR, RUBBLE, SHINGLE, IRON, SAND, MORTAR, WICKER, BOARDS, HOOPS }

## Average colours (linear, as the woodwork's).
const POLE := Color(0.25, 0.18, 0.11)
const TIMBER := Color(0.21, 0.145, 0.085)
const SAWN := Color(0.30, 0.20, 0.11)
const ROPE := Color(0.40, 0.34, 0.22)
const STONE := Color(0.29, 0.255, 0.20)
const RUBBLE := Color(0.17, 0.15, 0.125)
const SHINGLE := Color(0.22, 0.17, 0.12)
const IRON := Color(0.05, 0.05, 0.055)
const SAND := Color(0.30, 0.22, 0.12)
const LIME := Color(0.60, 0.59, 0.56)
const MORTAR := Color(0.42, 0.40, 0.36)
const EARTH := Color(0.06, 0.045, 0.03)
const SAWDUST := Color(0.40, 0.29, 0.16)
const WICKER := Color(0.22, 0.16, 0.09)

## How far out from the wall the standards stand, and where the deck's
## three planks lie (their middles, m out from the face).
const OUT := 1.3
const PLANKS := [0.5, 0.71, 0.92]

var near := Soup.new(96.0, 120.0, false)
var mid := Soup.new(192.0, 330.0)
var far := Soup.new(192.0, 650.0)
var rng := RandomNumberGenerator.new()
## Boxes the drone should hit, see the top.
var solids: Array[Dictionary] = []
## Mesh name -> [[Transform3D, colour, custom], ...]
var _special := {}

static var _material: ShaderMaterial
static var _meshes := {}


## The one material every building site shares.
static func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = SHADER
	return _material


## The wind (m/s, world axes) for every site: only light hanging loads lean
## and swing more with it. All sites share the material, so one call does.
static func set_wind(_group: Node3D, wind: Vector3) -> void:
	material().set_shader_parameter("wind", wind)


## Three seeds' worth of building site on at most 30 x 30 m: a wall 10 m
## long scaffolded on 4 lifts with a treadwheel crane before it, a round
## tower 5 m in radius scaffolded to 14 m with a windlass hoist, the
## mason's lodge, stone, sand, timber, a sawpit, a trestle and a ramp.
## Odd seeds are mirrored; the rest moves and changes with the seed.
static func specimens(seed: int) -> Node3D:
	var site: RefCounted = (load("res://maps/props/works.gd") as GDScript).new()
	var r := RandomNumberGenerator.new()
	r.seed = seed * 7919 + 13
	var flip := 1.0 if seed % 2 == 0 else -1.0
	var at := func(x: float, z: float, yaw: float) -> Transform3D:
		return Transform3D(Basis(Vector3.UP, yaw * flip), Vector3(x * flip, 0.0, z))
	var jit := func(m: float) -> float:
		return r.randf_range(-m, m)
	# The wall along the back, its face towards +z, the scaffold before it
	# over its full-height middle.
	var wz: float = -9.0 + jit.call(0.5)
	var wx0 := -14.0
	site.unfinished_wall(Vector3(wx0 * flip, 0.0, wz), Vector3((wx0 + 14.0) * flip, 0.0, wz), 9.0, 1.6, seed, flip)
	site.scaffold_wall(Vector3((wx0 + 2.0) * flip, 0.0, wz), Vector3((wx0 + 12.0) * flip, 0.0, wz), 8.0, 4, seed, flip)
	# The crane before it, its jib over the scaffold's front, the load just
	# outside it.
	var cx: float = -7.0 + jit.call(1.5)
	var crane_at: Transform3D = at.call(cx, wz + 10.6, PI + jit.call(0.12))
	site.crane(crane_at, seed)
	# A ramp up to the first deck for handcarts, from the scaffold's left end.
	site.cart_ramp(at.call(wx0 + 3.0, wz + OUT - 0.25, 0.0), 2.2, seed)
	# The tower to the right, scaffolded all round, a windlass by it.
	var tc := Vector3(7.6 * flip, 0.0, -6.8 + float(jit.call(0.4)))
	site.unfinished_tower(tc, 5.0, 14.8, 1.8, seed)
	site.scaffold_tower(tc, 5.0, 14.0, 7, seed)
	var wa: float = deg_to_rad(40.0 + jit.call(15.0))
	site.windlass(Transform3D(Basis(Vector3.UP, wa * flip + PI), tc + Vector3(sin(wa * flip), 0.0, cos(wa)) * 8.4), seed)
	# The lodge at the front right, open towards the site, its stock round it.
	var lx: float = 7.5 + jit.call(1.0)
	var lz: float = 9.5 + jit.call(0.8)
	site.lodge(at.call(lx, lz, PI + jit.call(0.15)), seed)
	site.stone_blocks(at.call(lx - 4.6, lz - 2.4, jit.call(0.4)), seed)
	site.rubble_pile(at.call(lx + 0.5, lz - 4.2, jit.call(PI)), seed)
	site.sand_heap(at.call(lx - 4.2, lz + 1.2, 0.0), 1.1 + jit.call(0.2))
	# Timber at the front left, the sawpit and trestle by it.
	site.timber_stack(at.call(-10.5 + jit.call(0.8), 11.0 + jit.call(0.6), PI * 0.5 + jit.call(0.1)), seed)
	site.sawpit(at.call(-1.0 + jit.call(1.0), 11.5 + jit.call(0.5), PI * 0.5 + jit.call(0.2)), seed)
	site.trestle(at.call(-3.0 + jit.call(0.6), 6.5 + jit.call(0.6), jit.call(0.6)), seed)
	var group: Node3D = site.commit(null, "Works_%d" % seed)
	# Where to look: the crane's wheel, the wall scaffold's middle (on the
	# wall's face), the tower's foot.
	group.set_meta("close", Vector3(cx * flip, 2.55, wz + 14.5))
	group.set_meta("wall", Vector3((wx0 + 7.0) * flip, 0.0, wz))
	group.set_meta("tower", tc)
	group.set_meta("load", crane_at * Vector3(0.0, 5.0, 8.0))
	group.set_meta("lodge", Vector3(lx * flip, 1.5, lz))
	return group


## Make the MultiMeshes under a new node `name` of `parent` (or alone when
## `parent` is null) and empty the builder. The solid boxes go with it as
## meta "solids".
func commit(parent: Node3D, name: String) -> Node3D:
	var group := Node3D.new()
	group.name = name
	if parent != null:
		parent.add_child(group)
	var mat := material()
	far.commit(group, "Far", mat)
	mid.commit(group, "Mid", mat)
	near.commit(group, "Near", mat)
	for kind: String in _special:
		var list: Array = _special[kind]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true
		mm.mesh = _mesh(kind)
		mm.instance_count = list.size()
		for i in list.size():
			mm.set_instance_transform(i, list[i][0])
			mm.set_instance_color(i, list[i][1])
			mm.set_instance_custom_data(i, list[i][2])
		var inst := MultiMeshInstance3D.new()
		inst.name = kind.capitalize()
		inst.multimesh = mm
		inst.material_override = mat
		inst.visibility_range_end = 330.0
		inst.add_to_group("no_collision")
		group.add_child(inst)
	_special.clear()
	group.set_meta("solids", solids.duplicate())
	solids.clear()
	return group


# --- Scaffolding ------------------------------------------------------------

## Scaffold the face of a wall whose foot runs from `a` to `b`, `height`
## high in `lifts` lifts (keep height / lifts near 2 m, and the wall at least
## as high). It stands on the side of (-d.z, 0, d.x) * `side`, d the way from
## `a` to `b`: for a wall from -x to +x with `side` 1, on its +z side. Bays
## are as near 2 m as fit the length.
func scaffold_wall(a: Vector3, b: Vector3, height: float, lifts: int, seed: int, side := 1.0) -> void:
	rng.seed = seed * 31 + 1
	var along := Vector3(b.x - a.x, 0.0, b.z - a.z)
	var length := along.length()
	if length < 1.0:
		return
	var d := along / length
	var out := Vector3(-d.z, 0.0, d.x) * side
	var bays := maxi(1, roundi(length / 2.0))
	var stands: Array[Vector3] = []
	var walls: Array[Vector3] = []
	var outs: Array[Vector3] = []
	for i in bays + 1:
		var w := a.lerp(b, float(i) / bays)
		walls.append(w)
		stands.append(w + out * OUT)
		outs.append(out)
	_scaffold(stands, walls, outs, false, minf(a.y, b.y), height, lifts)


## Scaffold a round tower about `centre` (its foot) of `radius`, `height` high
## in `lifts` lifts, all round, or only from the bearing `from` to `to`
## (radians from +z towards +x) when they are given.
func scaffold_tower(centre: Vector3, radius: float, height: float, lifts: int, seed: int, from := 0.0, to := TAU) -> void:
	rng.seed = seed * 37 + 5
	var ring := radius + OUT
	var closed := to - from >= TAU - 0.001
	var bays := maxi(2, roundi((to - from) * ring / 2.0))
	if closed and bays % 2 == 1:
		bays += 1
	var stands: Array[Vector3] = []
	var walls: Array[Vector3] = []
	var outs: Array[Vector3] = []
	var count := bays if closed else bays + 1
	for i in count:
		var t := from + (to - from) * float(i) / bays
		var o := Vector3(sin(t), 0.0, cos(t))
		walls.append(centre + o * radius)
		stands.append(centre + o * ring)
		outs.append(o)
	_scaffold(stands, walls, outs, closed, centre.y, height, lifts)


## The scaffold itself: standards at `stands` (feet on the ground), the wall
## face behind each at `walls`, `outs` the way out from the wall there; a
## ring when `closed`. Lift heights count from `base`.
func _scaffold(stands: Array[Vector3], walls: Array[Vector3], outs: Array[Vector3], closed: bool, base: float, height: float, lifts: int) -> void:
	var n := stands.size()
	var bays := n if closed else n - 1
	lifts = maxi(1, lifts)
	var lift := height / float(lifts)
	var deck_top := 0.2
	# Along the run at each standard.
	var tang: Array[Vector3] = []
	for i in n:
		var prev: Vector3 = stands[(i - 1 + n) % n] if (closed or i > 0) else stands[i]
		var next: Vector3 = stands[(i + 1) % n] if (closed or i < n - 1) else stands[i]
		var t := next - prev
		t.y = 0.0
		tang.append(t.normalized())
	var decks: Array[int] = []
	for k in range(1, lifts + 1):
		if k == lifts or (lifts - k) % 2 == 0 or k == 1:
			decks.append(k)
	var braced: Array[bool] = []
	var off := rng.randi_range(0, 2)
	for j in bays:
		braced.append((j + off) % 3 == 0 or (not closed and (j == 0 or j == bays - 1) and bays > 3))
	var pole_grain := _skin(S.POLE)
	var rope := _skin(S.ROPE)
	var top := base + height + deck_top + 1.15

	# Standards, spliced where taller than a pole, each on a sole board or
	# now and then in a half barrel of stones.
	for i in n:
		var p := stands[i]
		var wide := rng.randf_range(0.115, 0.135)
		var col := _shade(POLE, 0.15)
		var y0 := p.y
		var side := Vector3.ZERO
		while true:
			var y1 := minf(y0 + rng.randf_range(7.8, 9.0), top)
			if top - y1 < 2.0:
				y1 = top
			var a := p + side + Vector3.UP * (y0 - p.y)
			var b := Vector3(a.x, y1, a.z)
			_rod(far, a, b, wide, col, pole_grain)
			_solid_beam(a, b, 0.14)
			if y0 > p.y:
				for h: float in [y0 + 0.25, y0 + 1.2]:
					near.cyl(Vector3(p.x, h, p.z) + side * 0.5, Vector3(0.3, 0.0, 0.0), Vector3(0.0, 0.1, 0.0), Vector3(0.0, 0.0, 0.17), ROPE, rope)
			if y1 >= top:
				break
			y0 = y1 - 1.5
			side = tang[i] * 0.13 if side == Vector3.ZERO else Vector3.ZERO
		if rng.randf() < 0.15:
			mid.cyl(p + Vector3.UP * 0.22, Vector3(0.55, 0.0, 0.0), Vector3(0.0, 0.44, 0.0), Vector3(0.0, 0.0, 0.55), _shade(SAWN * 0.6), _skin(S.HOOPS, 3.0))
			near.cyl(p + Vector3.UP * 0.43, Vector3(0.5, 0.0, 0.0), Vector3(0.0, 0.03, 0.0), Vector3(0.0, 0.0, 0.5), _shade(RUBBLE), _skin(S.RUBBLE))
		else:
			mid.box(p + Vector3.UP * 0.025, tang[i] * 0.32, Vector3(0.0, 0.05, 0.0), outs[i] * 0.36, _shade(SAWN * 0.7), _skin(S.SAWN))

	# Ledgers at every lift: straight poles over 2-3 bays of a wall, a chord
	# a bay round a tower; runs lashed alternately inside and outside the
	# standards, overlapping a little at the joints.
	for k in range(1, lifts + 1):
		var y := base + k * lift
		var start := 0
		var r := 0
		while start < bays:
			var stop := mini(start + (1 if closed else rng.randi_range(2, 3)), bays)
			if not closed and bays - stop == 1:
				stop = bays
			var hand := 1.0 if r % 2 == 1 else -1.0
			var i0 := start
			var i1 := stop % n
			var pa := stands[i0] + outs[i0] * hand * 0.115
			var pb := stands[i1] + outs[i1] * hand * 0.115
			pa.y = y
			pb.y = y
			var d := (pb - pa).normalized()
			var lap_a := 0.2 if (closed or start > 0) else 0.15
			var lap_b := 0.2 if (closed or stop < bays) else 0.15
			pa -= d * lap_a
			pb += d * lap_b
			_rod(mid, pa, pb, 0.1, _shade(POLE, 0.15), pole_grain)
			_solid_beam(pa, pb, 0.1)
			start = stop
			r += 1
		# Lashings where the ledger meets each standard.
		for i in n:
			near.cyl(Vector3(stands[i].x, y, stands[i].z), Vector3(0.17, 0.0, 0.0), Vector3(0.0, 0.13, 0.0), Vector3(0.0, 0.0, 0.17), _shade(ROPE, 0.1), rope)

	# Putlogs beside every standard at every lift, resting on the ledgers,
	# their inner ends in holes in the wall.
	var putlog_y := 0.1
	for k in range(1, lifts + 1):
		var y := base + k * lift + putlog_y
		for i in n:
			var a := walls[i] - outs[i] * 0.15 + tang[i] * 0.12
			var b := stands[i] + outs[i] * 0.3 + tang[i] * 0.12
			a.y = y
			b.y = y
			_rod(mid, a, b, 0.1, _shade(POLE, 0.15), pole_grain)
			_solid_beam(a, b, 0.1)

	# Ladders, from the ground to the first deck and from deck to deck, in
	# the corridor near the ends, leaning a little to the wall.
	var levels: Array[float] = [0.0]
	for k in decks:
		levels.append(k * lift + deck_top)
	var holes := {}
	for l in levels.size() - 1:
		var j: int
		if closed:
			j = (l * 5 + 1) % bays
		else:
			j = 0 if l % 2 == 0 else bays - 1
		holes[decks[l]] = j
		_ladder(stands, walls, outs, tang, j, n, base + levels[l], base + levels[l + 1] + 1.0)

	# Decks: three planks a bay on the putlogs, butted over them; a plank
	# missing here and there, never on the top deck; where a ladder comes
	# up, the two inner planks stop short of it.
	for k in decks:
		var y := base + k * lift + putlog_y + 0.075
		for j in bays:
			var i0 := j
			var i1 := (j + 1) % n
			if k != lifts and rng.randf() < 0.06:
				continue
			for o: float in PLANKS:
				if k != lifts and rng.randf() < 0.04:
					continue
				var pa := walls[i0] + outs[i0] * (o + rng.randf_range(-0.01, 0.01)) + tang[i0] * 0.12
				var pb := walls[i1] + outs[i1] * (o + rng.randf_range(-0.01, 0.01)) + tang[i1] * 0.12
				pa.y = y
				pb.y = y + rng.randf_range(-0.005, 0.005)
				var d := (pb - pa).normalized()
				pa += d * 0.008
				pb -= d * rng.randf_range(0.008, 0.03)
				var across := Vector3(-d.z, 0.0, d.x)
				var col := _shade(SAWN * 0.85, 0.15)
				if holes.get(k, -1) == j and o < 0.8:
					var m := (pa + pb) * 0.5
					_beam(mid, pa, m - d * 0.4, across, 0.18, 0.05, col, _skin(S.SAWN))
					_beam(mid, m + d * 0.4, pb, across, 0.18, 0.05, col, _skin(S.SAWN))
				else:
					_beam(mid, pa, pb, across, 0.18, 0.05, col, _skin(S.SAWN))
			var ca := walls[i0] + outs[i0] * 0.71 + tang[i0] * 0.12
			var cb := walls[i1] + outs[i1] * 0.71 + tang[i1] * 0.12
			ca.y = y
			cb.y = y
			var dd := cb - ca
			_solid_box((ca + cb) * 0.5, dd, Vector3(0.0, 0.05, 0.0), Vector3(-dd.z, 0.0, dd.x).normalized() * 0.62)

	# Diagonal braces up the braced bays, corner to corner of every lift,
	# zigzagging, outside the outer ledgers.
	for j in bays:
		if not braced[j]:
			continue
		var i0 := j
		var i1 := (j + 1) % n
		for k in lifts:
			var lo := base + k * lift + (0.08 if k == 0 else 0.0)
			var hi := base + (k + 1) * lift
			var pa := stands[i0] + outs[i0] * 0.23
			var pb := stands[i1] + outs[i1] * 0.23
			if (k + j) % 2 == 1:
				var t := pa
				pa = pb
				pb = t
			pa.y = lo
			pb.y = hi
			_rod(mid, pa, pb, 0.1, _shade(POLE, 0.15), pole_grain)
			_solid_beam(pa, pb, 0.1)

	# The top deck's guard: a rail (and often a mid rail) outside the
	# standards, here a sagging rope, there a hurdle on the deck's edge.
	var gy := base + lifts * lift + deck_top
	for j in bays:
		var i0 := j
		var i1 := (j + 1) % n
		var pick := rng.randf()
		if pick < 0.17:
			var ha := walls[i0] + outs[i0] * 1.17
			var hb := walls[i1] + outs[i1] * 1.17
			ha.y = gy + 0.5
			hb.y = gy + 0.5
			var dh := hb - ha
			var hc := (ha + hb) * 0.5
			var across := Vector3(-dh.z, 0.0, dh.x).normalized()
			mid.box(hc, dh.normalized() * (dh.length() - 0.2), Vector3(0.0, 1.0, 0.0), across * 0.05, _shade(WICKER, 0.15), _skin(S.WICKER))
			_solid_box(hc, dh.normalized() * (dh.length() - 0.2), Vector3(0.0, 1.0, 0.0), across * 0.05)
		elif pick < 0.4:
			var ra := stands[i0] + outs[i0] * 0.1
			var rb := stands[i1] + outs[i1] * 0.1
			ra.y = gy + 1.0
			rb.y = gy + 1.0
			var sag := (ra + rb) * 0.5 - Vector3.UP * 0.12
			_rod(near, ra, sag, 0.025, ROPE, rope)
			_rod(near, sag, rb, 0.025, ROPE, rope)
		else:
			for h: float in ([1.0, 0.5] if rng.randf() < 0.5 else [1.0]):
				var ra := stands[i0] + outs[i0] * 0.115
				var rb := stands[i1] + outs[i1] * 0.115
				ra.y = gy + h
				rb.y = gy + h
				var d := (rb - ra).normalized()
				_rod(mid, ra - d * 0.1, rb + d * 0.1, 0.075, _shade(POLE, 0.15), pole_grain)


## A ladder in bay `j` (between standards j and j+1), from `lo` to `hi`,
## its foot 0.8 m out from the wall and its head 0.62 m: two rails, rungs
## every 0.3 m.
func _ladder(stands: Array[Vector3], walls: Array[Vector3], outs: Array[Vector3], tang: Array[Vector3], j: int, n: int, lo: float, hi: float) -> void:
	var i1 := (j + 1) % n
	var w := (walls[j] + walls[i1]) * 0.5
	var o := (outs[j] + outs[i1]).normalized()
	var t := (stands[i1] - stands[j])
	t.y = 0.0
	t = t.normalized()
	var foot := w + o * 0.8
	var head := w + o * 0.62
	foot.y = lo
	head.y = hi
	var grain := _skin(S.POLE)
	var col := _shade(TIMBER * 1.3, 0.1)
	for s: float in [-0.24, 0.24]:
		_beam(mid, foot + t * s, head + t * s, o, 0.06, 0.07, col, grain)
	var rung := _shade(SAWN * 0.7, 0.08)
	var h := 0.3
	var length := hi - lo
	while h < length - 0.2:
		var c := foot.lerp(head, h / length)
		near.cyl(c, Vector3.UP * 0.04, t * 0.5, o * 0.04, rung, _skin(S.SAWN))
		h += 0.3
	var mid_p := (foot + head) * 0.5
	_solid_box(mid_p, t * 0.62, head - foot, o * 0.12)


# --- The things being built -------------------------------------------------

## A wall being built: its face on the line `a`-`b`, its body `thick` behind
## it (away from `side`, as scaffold_wall), coursed ashlar 0.5 m a course up
## to `height`. Its ends are toothed (every other course reaches 0.3 m
## further) and, above half its height, racked back 0.3 m a course; the
## rubble core shows on top, and a few new blocks wait there.
func unfinished_wall(a: Vector3, b: Vector3, height: float, thick: float, seed: int, side := 1.0) -> void:
	rng.seed = seed * 41 + 7
	var along := Vector3(b.x - a.x, 0.0, b.z - a.z)
	var length := along.length()
	var d := along / length
	var out := Vector3(-d.z, 0.0, d.x) * side
	var course := 0.5
	var courses := ceili(height / course)
	var full := courses / 2
	var col := _shade(STONE, 0.05)
	var top_x := Vector2.ZERO
	for c in courses:
		var y0 := a.y + c * course
		var y1 := a.y + minf((c + 1) * course, height)
		var back := 0.0 if c < full else (c - full + 1) * 0.3
		var tooth := 0.0 if c % 2 == 1 else 0.3
		var x0 := back + tooth
		var x1 := length - back - tooth
		if x1 - x0 < 1.0:
			break
		var centre := a + d * (x0 + x1) * 0.5 - out * thick * 0.5
		centre.y = (y0 + y1) * 0.5
		mid.box(centre, d * (x1 - x0), Vector3(0.0, y1 - y0, 0.0), out * thick, col, _skin(S.ASHLAR, course))
		_solid_box(centre, d * (x1 - x0), Vector3(0.0, y1 - y0, 0.0), out * thick)
		top_x = Vector2(x0, x1)
	# New blocks on the top course, and a dab of mortar.
	var y := a.y + height
	for i in rng.randi_range(2, 4):
		var x := rng.randf_range(top_x.x + 0.5, top_x.y - 0.5)
		var p := a + d * x - out * rng.randf_range(0.3, thick - 0.3)
		p.y = y
		_block(near, p, d.rotated(Vector3.UP, rng.randf_range(-0.2, 0.2)), Vector3(rng.randf_range(0.5, 0.8), 0.35, 0.4))
	var m := a + d * rng.randf_range(top_x.x + 0.5, top_x.y - 0.5) - out * thick * 0.5
	m.y = y + 0.02
	near.cyl(m, Vector3(0.6, 0.0, 0.0), Vector3(0.0, 0.04, 0.0), Vector3(0.0, 0.0, 0.45), _shade(MORTAR), _skin(S.MORTAR))


## A round tower being built about `centre`: 24 segments of coursed wall
## `thick` thick, rising unevenly to about `height` (+-0.8 m, in 0.45 m
## courses), with a few loose blocks on the low parts of the top.
func unfinished_tower(centre: Vector3, radius: float, height: float, thick: float, seed: int) -> void:
	rng.seed = seed * 43 + 3
	var segs := maxi(12, roundi(TAU * radius / 1.3))
	var course := 0.45
	var phase := rng.randf() * TAU
	var col := _shade(STONE, 0.05)
	for i in segs:
		var t := TAU * (float(i) + 0.5) / segs
		var o := Vector3(sin(t), 0.0, cos(t))
		var tx := Vector3(o.z, 0.0, -o.x)
		var top := height + 0.6 * sin(t + phase) + 0.3 * sin(2.0 * t + phase * 1.7)
		top = maxf(course, roundf(top / course) * course)
		var wide := 2.0 * radius * tan(PI / segs)
		var c := centre + o * (radius - thick * 0.5) + Vector3.UP * top * 0.5
		mid.box(c, tx * wide, Vector3(0.0, top, 0.0), o * thick, col, _skin(S.ASHLAR, course))
		_solid_box(c, tx * wide, Vector3(0.0, top, 0.0), o * thick)
		if top < height - 0.2 and rng.randf() < 0.5:
			_block(near, centre + o * (radius - thick * 0.5) + Vector3.UP * top, tx.rotated(Vector3.UP, rng.randf_range(-0.3, 0.3)), Vector3(0.65, 0.4, 0.45))


## A dressed block lying with its foot's middle at `p`, its length along `d`.
func _block(soup: Soup, p: Vector3, d: Vector3, size: Vector3) -> void:
	var x := d.normalized()
	var z := x.cross(Vector3.UP)
	soup.box(p + Vector3.UP * size.y * 0.5, x * size.x, Vector3(0.0, size.y, 0.0), z * size.z, _shade(STONE * 1.08, 0.08), _skin(S.ASHLAR))


# --- Hoists -----------------------------------------------------------------

## A treadwheel crane standing at `at` (its mast's foot, Y up), its jib
## pointing along +Z: crossed sills, a mast 8.5 m with three raking struts,
## a jib from 2 m behind the mast to 8 m before it at ~10 m, a king post with
## stays, the wheel behind on A-frames, and a stone block hanging at the
## tip whose lowest is `low` above the foot.
func crane(at: Transform3D, seed: int, low := 0.8) -> void:
	rng.seed = seed * 47 + 11
	var wood := _shade(TIMBER, 0.08)
	var grain := _skin(S.POLE)
	var rope := _skin(S.ROPE)
	var mast_h := 8.8
	# Sills: one across, one along (forward of the wheel), halved together.
	_lbox(mid, at, Vector3(0.0, 0.15, 0.0), Vector3(5.6, 0.3, 0.3), wood, grain)
	_lbox(mid, at, Vector3(0.0, 0.16, 0.9), Vector3(0.3, 0.32, 4.0), wood, grain)
	_lsolid(at, Vector3(0.0, 0.15, 0.0), Vector3(5.6, 0.3, 0.3))
	_lsolid(at, Vector3(0.0, 0.16, 0.9), Vector3(0.3, 0.32, 4.0))
	# The mast and its struts from the sills' ends.
	_lbox(far, at, Vector3(0.0, 0.3 + mast_h * 0.5, 0.0), Vector3(0.32, mast_h, 0.32), wood, grain)
	_lsolid(at, Vector3(0.0, 0.3 + mast_h * 0.5, 0.0), Vector3(0.32, mast_h, 0.32))
	for foot: Vector3 in [Vector3(2.6, 0.3, 0.0), Vector3(-2.6, 0.3, 0.0), Vector3(0.0, 0.32, 2.8)]:
		var head := Vector3(0.0, 3.6, 0.0) + foot.normalized() * Vector3(0.18, 0.0, 0.18)
		_lbeam(mid, at, foot, head, Vector3.UP, 0.2, 0.2, wood, grain)
		_lsolid_beam(at, foot, head, 0.2)
	# The jib, pinned to the mast's head, raking up a little.
	var root := Vector3(0.0, mast_h + 0.45, -2.2)
	var tip := Vector3(0.0, mast_h + 1.25, 8.0)
	_lbeam(far, at, root, tip, Vector3.RIGHT, 0.26, 0.3, wood, grain)
	_lsolid_beam(at, root, tip, 0.3)
	# A strut from the mast to the jib, a king post on the head and stays.
	var on_jib := root.lerp(tip, 0.55) - Vector3(0.0, 0.18, 0.0)
	_lbeam(mid, at, Vector3(0.0, 5.4, 0.18), on_jib, Vector3.RIGHT, 0.18, 0.18, wood, grain)
	_lsolid_beam(at, Vector3(0.0, 5.4, 0.18), on_jib, 0.18)
	var king := Vector3(0.0, mast_h + 2.2, 0.0)
	_lbox(mid, at, Vector3(0.0, mast_h + 1.25, 0.0), Vector3(0.2, 1.9, 0.2), wood, grain)
	_lbeam(near, at, king, tip + Vector3(0.0, 0.1, 0.0), Vector3.RIGHT, 0.035, 0.035, ROPE, rope)
	_lbeam(near, at, king, root + Vector3(0.0, 0.1, 0.0), Vector3.RIGHT, 0.035, 0.035, ROPE, rope)
	# Sheaves at the mast head and the tip, in iron-strapped cheeks.
	var head_sheave := Vector3(0.0, mast_h + 0.1, 0.25)
	_lrod(near, at, head_sheave - Vector3(0.2, 0.0, 0.0), head_sheave + Vector3(0.2, 0.0, 0.0), 0.5, _shade(SAWN * 0.8), _skin(S.SAWN))
	var sheave := tip - Vector3(0.0, 0.32, 0.0)
	_lrod(near, at, sheave - Vector3(0.07, 0.0, 0.0), sheave + Vector3(0.07, 0.0, 0.0), 0.42, _shade(SAWN * 0.8), _skin(S.SAWN))
	for s: float in [-0.12, 0.12]:
		_lbox(near, at, sheave + Vector3(s, -0.05, 0.0), Vector3(0.03, 0.6, 0.5), wood, grain)
	# The wheel behind: hub 2.55 m up, on A-frames either side, sills under.
	var hub := Vector3(0.0, 2.55, -3.9)
	for x: float in [-0.95, 0.95]:
		_lbox(mid, at, Vector3(x, 0.12, hub.z), Vector3(0.22, 0.24, 3.4), wood, grain)
		for dz: float in [-1.5, 1.5]:
			_lbeam(mid, at, Vector3(x, 0.24, hub.z + dz), Vector3(x, 2.4, hub.z + signf(dz) * 0.1), Vector3.RIGHT, 0.16, 0.16, wood, grain)
		_lbox(mid, at, Vector3(x, 1.25, hub.z), Vector3(0.12, 0.14, 1.75), wood, grain)
		_lbox(mid, at, Vector3(x, 2.45, hub.z), Vector3(0.24, 0.22, 0.4), wood, grain)
	for z: float in [hub.z - 1.6, hub.z + 1.6]:
		_lbox(mid, at, Vector3(0.0, 0.1, z), Vector3(2.3, 0.2, 0.2), wood, grain)
	# Tie the wheel's frame to the crane's sills.
	for x: float in [-0.95, 0.95]:
		_lbeam(mid, at, Vector3(x, 0.12, hub.z + 1.7), Vector3(x * 0.3, 0.15, -0.15), Vector3.UP, 0.18, 0.18, wood, grain)
	_lsolid(at, Vector3(0.0, 0.0 + 4.85 * 0.5, hub.z), Vector3(2.4, 4.85, 4.7))
	# The rope from the drum (on the axle's +x end) over the mast head and
	# along under the jib to its tip.
	var drum_top := hub + Vector3(1.27, 0.32, 0.0)
	_lbeam(near, at, drum_top, head_sheave + Vector3(0.0, 0.2, 0.0), Vector3.RIGHT, 0.035, 0.035, ROPE, rope)
	_lbeam(near, at, head_sheave + Vector3(0.0, 0.2, 0.0), sheave + Vector3(0.0, 0.21, 0.0), Vector3.RIGHT, 0.035, 0.035, ROPE, rope)
	# The moving parts: the wheel turns as the block goes up and down 3 m.
	var phase := rng.randf()
	var amount := 3.0
	var hang := at * Transform3D(Basis(), sheave - Vector3(0.0, 0.21, 0.0))
	var drop := (sheave.y - 0.21) - 1.0 - 1.6 - low
	_put("wheel", at * Transform3D(Basis(), hub), Color(1, 1, 1), Color(-2.0, 0.32, phase, amount))
	_put("stone_load", hang, Color(1, 1, 1), Color(-3.0, maxf(0.0, drop), phase, amount))


## A windlass hoist at `at` (Y up), lifting towards +Z: shear legs leaning
## out to a pulley 5.5 m up, a guy rope back to a stake, a drum with two
## cranks between trestles, and a bucket of mortar on the rope.
func windlass(at: Transform3D, seed: int) -> void:
	rng.seed = seed * 53 + 17
	var wood := _shade(TIMBER, 0.08)
	var grain := _skin(S.POLE)
	var rope := _skin(S.ROPE)
	var apex := Vector3(0.0, 5.5, 1.1)
	for x: float in [-1.2, 1.2]:
		_lrod(mid, at, Vector3(x, 0.0, -0.2), apex + Vector3(x * 0.04, 0.15, 0.0), 0.15, _shade(POLE), grain)
		_lsolid_beam(at, Vector3(x, 0.0, -0.2), apex, 0.16)
	near.cyl(at * (apex + Vector3(0.0, 0.05, 0.0)), at.basis.y * 0.17, at.basis.x * 0.25, at.basis.z * 0.17, ROPE, rope)
	_lbeam(near, at, apex + Vector3(0.0, 0.1, 0.0), Vector3(0.0, 0.0, -3.6), Vector3.RIGHT, 0.03, 0.03, ROPE, rope)
	_lbox(mid, at, Vector3(0.0, 0.3, -3.6), Vector3(0.1, 0.6, 0.1), wood, grain)
	var sheave := apex - Vector3(0.0, 0.28, 0.0)
	_lrod(near, at, sheave - Vector3(0.06, 0.0, 0.0), sheave + Vector3(0.06, 0.0, 0.0), 0.3, _shade(SAWN * 0.8), _skin(S.SAWN))
	# The drum's trestles and base.
	var drum := Vector3(0.0, 0.85, -0.2)
	for x: float in [-0.75, 0.75]:
		_lbox(mid, at, Vector3(x, 0.45, drum.z), Vector3(0.14, 0.9, 0.14), wood, grain)
		_lbox(mid, at, Vector3(x, 0.07, drum.z), Vector3(0.16, 0.14, 1.1), wood, grain)
		_lbeam(mid, at, Vector3(x, 0.14, drum.z + 0.5), Vector3(x, 0.7, drum.z), Vector3.RIGHT, 0.1, 0.1, wood, grain)
	_lsolid(at, Vector3(0.0, 0.5, drum.z), Vector3(1.7, 1.0, 1.1))
	_lbeam(near, at, drum + Vector3(0.0, 0.17, 0.0), sheave + Vector3(0.0, 0.15, 0.0), Vector3.RIGHT, 0.03, 0.03, ROPE, rope)
	var phase := rng.randf()
	_put("windlass", at * Transform3D(Basis(), drum), Color(1, 1, 1), Color(-2.0, 0.17, phase, 2.5))
	_put("bucket_load", at * Transform3D(Basis(), sheave - Vector3(0.0, 0.15, 0.0)), Color(1, 1, 1), Color(-3.0, sheave.y - 0.15 - 1.0 - 0.75 - 0.3, phase + 1.0, 2.5))


# --- The lodge and the stock ------------------------------------------------

## The masons' lodge at `at`: an open lean-to 4 x 3 m, open towards +Z,
## 3.1 m high at the back and 2.35 m at the front, shingled; boards at the
## back, a hurdle on one side; inside two bankers with blocks on them,
## templates on the wall; outside a lime barrel, a mortar trough and a hod.
func lodge(at: Transform3D, seed: int) -> void:
	rng.seed = seed * 59 + 19
	var wood := _shade(TIMBER, 0.08)
	var grain := _skin(S.POLE)
	var back_h := 3.1
	var front_h := 2.35
	for x: float in [-2.0, 0.0, 2.0]:
		_lbox(mid, at, Vector3(x, back_h * 0.5, -1.5), Vector3(0.16, back_h, 0.16), wood, grain)
		_lbox(mid, at, Vector3(x, front_h * 0.5, 1.5), Vector3(0.16, front_h, 0.16), wood, grain)
		_lsolid(at, Vector3(x, back_h * 0.5, -1.5), Vector3(0.16, back_h, 0.16))
		_lsolid(at, Vector3(x, front_h * 0.5, 1.5), Vector3(0.16, front_h, 0.16))
	_lbox(mid, at, Vector3(0.0, back_h + 0.08, -1.5), Vector3(4.4, 0.16, 0.18), wood, grain)
	_lbox(mid, at, Vector3(0.0, front_h + 0.08, 1.5), Vector3(4.4, 0.16, 0.18), wood, grain)
	# Rafters and the shingled roof, overhanging at the front.
	var hi := Vector3(0.0, back_h + 0.16, -1.75)
	var lo := Vector3(0.0, front_h + 0.16, 1.5)
	var slope := (lo - hi).normalized()
	var eave := lo + slope * 0.5
	for x: float in [-2.1, -0.7, 0.7, 2.1]:
		_lbeam(mid, at, hi + Vector3(x, 0.0, 0.0) + slope * 0.0, eave + Vector3(x, 0.0, 0.0), Vector3.RIGHT, 0.1, 0.12, wood, grain)
	var lift := slope.cross(Vector3.RIGHT).normalized() * -0.1
	if lift.y < 0.0:
		lift = -lift
	_lbeam(mid, at, hi + lift, eave + lift, Vector3.RIGHT, 4.7, 0.06, _shade(SHINGLE, 0.08), _skin(S.SHINGLE, 9.0))
	_lsolid_beam_flat(at, hi + lift, eave + lift, 4.7, 0.1)
	# The back wall of upright boards, the hurdle on the -x side.
	_lbox(mid, at, Vector3(0.0, back_h * 0.5, -1.6), Vector3(4.0, back_h, 0.04), _shade(SAWN * 0.6, 0.08), _skin(S.BOARDS))
	_lsolid(at, Vector3(0.0, back_h * 0.5, -1.6), Vector3(4.0, back_h, 0.06))
	_lbox(mid, at, Vector3(-2.05, 0.95, -0.2), Vector3(0.05, 1.7, 2.4), _shade(WICKER, 0.1), _skin(S.WICKER))
	# Templates hanging on the back wall, thin pale boards.
	for i in 3:
		var x := -1.3 + i * 0.75 + rng.randf_range(-0.1, 0.1)
		_lbox(near, at, Vector3(x, 1.6 + rng.randf_range(-0.1, 0.2), -1.56), Vector3(rng.randf_range(0.35, 0.55), rng.randf_range(0.25, 0.45), 0.015), _shade(SAWN * 1.5, 0.1), _skin(S.SAWN))
	# Two bankers: a heavy top on two stone legs, a block being dressed on it.
	for x: float in [-1.0, 1.0]:
		var bz := -0.4 + rng.randf_range(-0.15, 0.15)
		for dx: float in [-0.45, 0.45]:
			_lbox(mid, at, Vector3(x + dx, 0.34, bz), Vector3(0.38, 0.68, 0.42), _shade(RUBBLE * 1.3), _skin(S.RUBBLE))
		_lbox(mid, at, Vector3(x, 0.77, bz), Vector3(1.35, 0.18, 0.58), wood, _skin(S.SAWN))
		_lsolid(at, Vector3(x, 0.43, bz), Vector3(1.35, 0.86, 0.58))
		var p := at * Vector3(x + rng.randf_range(-0.25, 0.25), 0.86, bz)
		_block(near, p, at.basis.x.rotated(Vector3.UP, rng.randf_range(-0.3, 0.3)), Vector3(rng.randf_range(0.45, 0.65), rng.randf_range(0.28, 0.4), 0.38))
	# A mallet on the left banker.
	_lrod(near, at, Vector3(-1.45, 0.94, -0.25), Vector3(-1.45, 0.94, -0.05), 0.12, _shade(SAWN), _skin(S.SAWN))
	_lrod(near, at, Vector3(-1.45, 0.92, -0.15), Vector3(-1.1, 0.9, -0.15), 0.035, _shade(SAWN), _skin(S.SAWN))
	# Outside the open side: the lime barrel, the mortar trough, a hod.
	var bx := 2.6 + rng.randf_range(0.0, 0.3)
	_lcyl(mid, at, Vector3(bx, 0.0, 1.1), 0.56, 0.82, _shade(SAWN * 0.65), _skin(S.HOOPS, 3.0))
	_lcyl(near, at, Vector3(bx, 0.79, 1.1), 0.5, 0.02, LIME, _skin(S.MORTAR))
	_lsolid(at, Vector3(bx, 0.41, 1.1), Vector3(0.56, 0.82, 0.56))
	var trough := Transform3D(at.basis * Basis(Vector3.UP, rng.randf_range(-0.3, 0.3)), at * Vector3(0.6, 0.0, 2.6))
	_lbox(mid, trough, Vector3(0.0, 0.03, 0.0), Vector3(1.6, 0.06, 0.8), wood, _skin(S.SAWN))
	for s: float in [-1.0, 1.0]:
		_lbox(mid, trough, Vector3(0.0, 0.2, s * 0.38), Vector3(1.6, 0.34, 0.04), wood, _skin(S.SAWN))
		_lbox(mid, trough, Vector3(s * 0.78, 0.2, 0.0), Vector3(0.04, 0.34, 0.72), wood, _skin(S.SAWN))
	_lbox(near, trough, Vector3(0.0, 0.25, 0.0), Vector3(1.52, 0.04, 0.72), _shade(MORTAR), _skin(S.MORTAR))
	_lsolid(trough, Vector3(0.0, 0.18, 0.0), Vector3(1.6, 0.36, 0.8))
	# The hod leaning on a front post: a pole with a V of boards on top.
	var foot := Vector3(2.0 + 0.45, 0.0, 1.5 + 0.12)
	var top := Vector3(2.0 + 0.12, 1.3, 1.5 + 0.12)
	_lrod(near, at, foot, top, 0.04, _shade(SAWN), _skin(S.SAWN))
	var up := (top - foot).normalized()
	for s: float in [-1.0, 1.0]:
		var side := up.cross(Vector3.FORWARD).normalized()
		_lbeam(near, at, top - up * 0.45 + side * s * 0.06, top + up * 0.05 + side * s * 0.06, side.rotated(up, s * 0.7), 0.18, 0.015, _shade(SAWN * 1.2), _skin(S.SAWN))


## Dressed blocks waiting, at `at`: two or three stacks on bearers, two
## courses of three.
func stone_blocks(at: Transform3D, seed: int) -> void:
	rng.seed = seed * 61 + 23
	var stacks := rng.randi_range(2, 3)
	for s in stacks:
		var z := s * 1.2
		for x: float in [-0.7, 0.7]:
			_lbox(mid, at, Vector3(x, 0.05, z), Vector3(0.12, 0.1, 0.9), _shade(SAWN * 0.6), _skin(S.SAWN))
		var layers := rng.randi_range(1, 2)
		for l in layers:
			for i in 3:
				var p := at * Vector3(-0.76 + i * 0.76 + rng.randf_range(-0.03, 0.03), 0.1 + l * 0.42, z + rng.randf_range(-0.05, 0.05))
				_block(mid, p, at.basis.x.rotated(Vector3.UP, rng.randf_range(-0.05, 0.05)), Vector3(0.7, 0.4, 0.45))
		_lsolid(at, Vector3(0.0, 0.05 + layers * 0.21, z), Vector3(2.3, 0.1 + layers * 0.42, 0.5))


## A pile of rough stone from the quarry at `at`: a mound with lumps on it.
func rubble_pile(at: Transform3D, seed: int) -> void:
	rng.seed = seed * 67 + 29
	var r := rng.randf_range(1.2, 1.6)
	var h := rng.randf_range(0.6, 0.85)
	_put("heap", at * Transform3D(Basis().scaled(Vector3(r, h, r * 0.8)), Vector3.ZERO), _shade(RUBBLE), Color(-1.0, float(S.RUBBLE), 0.0, 0.0))
	for i in 16:
		var a := rng.randf() * TAU
		var d := sqrt(rng.randf()) * 0.9
		var p := Vector3(sin(a) * d * r, 0.0, cos(a) * d * r * 0.8)
		p.y = h * (1.0 - d) * 0.9
		var b := Basis(Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized(), rng.randf() * TAU)
		var s := Vector3(rng.randf_range(0.25, 0.5), rng.randf_range(0.2, 0.35), rng.randf_range(0.25, 0.45))
		var wb := at.basis * b
		near.box(at * p, wb.x * s.x, wb.y * s.y, wb.z * s.z, _shade(RUBBLE * 1.2, 0.2), _skin(S.RUBBLE))
	_lsolid(at, Vector3(0.0, h * 0.35, 0.0), Vector3(r * 1.4, h * 0.7, r * 1.1))


## A heap of sand at `at`, `radius` across its foot.
func sand_heap(at: Transform3D, radius: float) -> void:
	_put("heap", at * Transform3D(Basis().scaled(Vector3(radius, radius * 0.55, radius)), Vector3.ZERO), SAND, Color(-1.0, float(S.SAND), 0.0, 0.0))


## A stack of timber at `at`, along X: round poles or squared beams in
## layers on bearers, sticks between the layers.
func timber_stack(at: Transform3D, seed: int) -> void:
	rng.seed = seed * 71 + 31
	var length := rng.randf_range(5.5, 7.5)
	var squared := rng.randf() < 0.5
	var wide := 0.24 if squared else 0.16
	var per := 6 if squared else 8
	var layers := rng.randi_range(3, 4)
	for x: float in [-length * 0.38, 0.0, length * 0.38]:
		_lbox(mid, at, Vector3(x, 0.075, 0.0), Vector3(0.15, 0.15, per * wide + 0.3), _shade(TIMBER * 0.8), _skin(S.POLE))
	var y := 0.15
	for l in layers:
		var count := per - (l if not squared else 0)
		for i in count:
			var z := (i - (count - 1) * 0.5) * (wide + (0.02 if squared else 0.0))
			var dx := rng.randf_range(-0.25, 0.25)
			var c := Vector3(dx, y + wide * 0.5, z)
			if squared:
				_lbox(mid, at, c, Vector3(length + rng.randf_range(-0.3, 0.3), wide, wide), _shade(SAWN * 0.8, 0.15), _skin(S.SAWN))
			else:
				var w := wide * rng.randf_range(0.85, 1.1)
				_lrod(mid, at, c - Vector3(length * 0.5, 0.0, 0.0), c + Vector3(length * 0.5, 0.0, 0.0), w, _shade(POLE, 0.15), _skin(S.POLE))
		y += wide
		if l < layers - 1:
			for x: float in [-length * 0.38, 0.0, length * 0.38]:
				_lbox(near, at, Vector3(x, y + 0.02, 0.0), Vector3(0.05, 0.04, per * wide + 0.1), _shade(SAWN * 0.7), _skin(S.SAWN))
			y += 0.04
	_lsolid(at, Vector3(0.0, y * 0.5, 0.0), Vector3(length, y, per * wide + 0.1))


## A sawpit at `at`, along X: a pit 4.4 x 1 m (drawn as a dark floor in
## timber kerbs; the ground is not cut), a log on two transoms over it, a
## pit saw standing in the cut, sawdust heaped beside.
func sawpit(at: Transform3D, seed: int) -> void:
	rng.seed = seed * 73 + 37
	var wood := _shade(TIMBER, 0.08)
	_lbox(mid, at, Vector3(0.0, 0.004, 0.0), Vector3(4.4, 0.008, 1.0), EARTH, _skin(S.SAND))
	for s: float in [-1.0, 1.0]:
		_lbox(mid, at, Vector3(0.0, 0.1, s * 0.6), Vector3(4.8, 0.2, 0.2), wood, _skin(S.POLE))
		_lbox(mid, at, Vector3(s * 2.3, 0.1, 0.0), Vector3(0.2, 0.2, 1.0), wood, _skin(S.POLE))
	for x: float in [-1.4, 1.2]:
		_lbox(mid, at, Vector3(x, 0.3, 0.0), Vector3(0.18, 0.2, 1.5), wood, _skin(S.POLE))
	var log_y := 0.4 + 0.24
	_lrod(mid, at, Vector3(-2.3, log_y, 0.0), Vector3(2.3, log_y, 0.0), 0.48, _shade(POLE * 1.2), _skin(S.POLE))
	_lsolid(at, Vector3(0.0, 0.43, 0.0), Vector3(4.8, 0.86, 1.4))
	# The saw: an iron blade upright through the log, a tiller on top, a box
	# handle at the bottom.
	var sx := rng.randf_range(-0.6, 0.8)
	_lbox(near, at, Vector3(sx, log_y + 0.1, 0.0), Vector3(0.22, 2.0, 0.008), IRON, _skin(S.IRON))
	_lbox(near, at, Vector3(sx, log_y + 1.12, 0.0), Vector3(0.06, 0.05, 0.5), _shade(SAWN), _skin(S.SAWN))
	_lbox(near, at, Vector3(sx, log_y - 0.9, 0.0), Vector3(0.05, 0.05, 0.35), _shade(SAWN), _skin(S.SAWN))
	_put("heap", at * Transform3D(Basis().scaled(Vector3(0.6, 0.25, 0.5)), Vector3(rng.randf_range(-1.0, 1.0), 0.0, 1.25)), SAWDUST, Color(-1.0, float(S.SAND), 0.0, 0.0))
	# Boards already sawn, leaning on the kerb.
	for i in 3:
		var bx := -1.6 + i * 0.3
		_lbeam(mid, at, Vector3(bx, 0.0, -1.25), Vector3(bx + 0.05, 1.9, -0.75), Vector3.RIGHT, 0.24, 0.04, _shade(SAWN, 0.1), _skin(S.SAWN))


## A sawing trestle at `at`: two X-legged horses, a squared beam across them
## being cut with a frame saw, sawdust under.
func trestle(at: Transform3D, seed: int) -> void:
	rng.seed = seed * 79 + 41
	var wood := _shade(TIMBER, 0.08)
	var grain := _skin(S.POLE)
	for x: float in [-0.9, 0.9]:
		for s: float in [-1.0, 1.0]:
			_lbeam(mid, at, Vector3(x, 0.0, s * 0.45), Vector3(x, 1.05, -s * 0.12), Vector3.RIGHT, 0.09, 0.09, wood, grain)
		_lbox(mid, at, Vector3(x, 0.4, 0.0), Vector3(0.06, 0.08, 0.7), wood, grain)
	_lbox(mid, at, Vector3(0.0, 1.12, 0.0), Vector3(3.2 + rng.randf_range(-0.3, 0.4), 0.24, 0.24), _shade(SAWN * 0.8), _skin(S.SAWN))
	_lsolid(at, Vector3(0.0, 0.62, 0.0), Vector3(3.4, 1.24, 1.0))
	# The frame saw: two cheeks, a stretcher, the blade under it.
	var sx := rng.randf_range(0.1, 0.5)
	var saw := Transform3D(at.basis * Basis(Vector3.FORWARD, 0.0), at * Vector3(sx, 1.12, 0.0))
	for z: float in [-0.35, 0.35]:
		_lbox(near, saw, Vector3(0.0, 0.0, z), Vector3(0.04, 0.9, 0.04), _shade(SAWN), _skin(S.SAWN))
	_lbox(near, saw, Vector3(0.0, 0.2, 0.0), Vector3(0.03, 0.03, 0.7), _shade(SAWN), _skin(S.SAWN))
	_lbox(near, saw, Vector3(0.0, -0.3, 0.0), Vector3(0.006, 0.05, 0.7), IRON, _skin(S.IRON))
	_put("heap", at * Transform3D(Basis().scaled(Vector3(0.45, 0.12, 0.4)), Vector3(sx, 0.0, 0.0)), SAWDUST, Color(-1.0, float(S.SAND), 0.0, 0.0))


## A ramp for handcarts at `at`: its head on a scaffold's outer line at
## `rise` (a deck's height), running out along +Z at about 1 in 3; planks
## with cleats on bearers, trestle posts under; a handcart at its foot with
## stones in it.
func cart_ramp(at: Transform3D, rise: float, seed: int) -> void:
	rng.seed = seed * 83 + 43
	var wood := _shade(TIMBER, 0.08)
	var grain := _skin(S.POLE)
	var run := rise * 3.2
	var head := Vector3(0.0, rise, 0.0)
	var foot := Vector3(0.0, 0.0, run)
	var down := (foot - head).normalized()
	var up_n := Vector3.RIGHT.cross(down).normalized()
	if up_n.y < 0.0:
		up_n = -up_n
	_lbeam(mid, at, head + up_n * 0.03, foot + up_n * 0.03, Vector3.RIGHT, 1.0, 0.06, _shade(SAWN * 0.8, 0.1), _skin(S.SAWN))
	_lsolid_beam_flat(at, head + up_n * 0.03, foot + up_n * 0.03, 1.0, 0.08)
	for s: float in [-0.42, 0.42]:
		_lbeam(mid, at, head + Vector3(s, -0.08, 0.0), foot + Vector3(s, -0.08, 0.0), Vector3.RIGHT, 0.12, 0.14, wood, grain)
	var t := 0.08
	while t < 1.0:
		var c := head.lerp(foot, t) + up_n * 0.075
		_lbeam(near, at, c - Vector3(0.45, 0.0, 0.0), c + Vector3(0.45, 0.0, 0.0), up_n, 0.04, 0.04, _shade(SAWN * 0.7), _skin(S.SAWN))
		t += 0.4 / run
	for f: float in [0.2, 0.5, 0.8]:
		var c := head.lerp(foot, f)
		for s: float in [-0.42, 0.42]:
			_lbox(mid, at, Vector3(s, (c.y - 0.15) * 0.5, c.z), Vector3(0.12, c.y - 0.15, 0.12), wood, grain)
		_lbox(mid, at, Vector3(0.0, c.y - 0.2, c.z), Vector3(1.0, 0.1, 0.12), wood, grain)
	# The handcart at its foot, handles towards the ramp.
	var cart := Transform3D(at.basis * Basis(Vector3.UP, rng.randf_range(-0.4, 0.4)), at * (foot + Vector3(rng.randf_range(-0.6, 0.6), 0.0, 1.6)))
	for s: float in [-0.55, 0.55]:
		_lrod(mid, cart, Vector3(s - 0.04, 0.45, 0.0), Vector3(s + 0.04, 0.45, 0.0), 0.9, _shade(TIMBER), _skin(S.HOOPS, 2.0))
	_lrod(near, cart, Vector3(-0.6, 0.45, 0.0), Vector3(0.6, 0.45, 0.0), 0.06, IRON, _skin(S.IRON))
	_lbox(mid, cart, Vector3(0.0, 0.62, 0.0), Vector3(0.95, 0.06, 1.1), _shade(SAWN * 0.7), _skin(S.SAWN))
	for s: float in [-1.0, 1.0]:
		_lbox(mid, cart, Vector3(s * 0.46, 0.8, 0.0), Vector3(0.04, 0.3, 1.1), _shade(SAWN * 0.7), _skin(S.SAWN))
		_lbox(mid, cart, Vector3(0.0, 0.8, s * 0.53), Vector3(0.88, 0.3, 0.04), _shade(SAWN * 0.7), _skin(S.SAWN))
		_lbeam(mid, cart, Vector3(s * 0.4, 0.6, -0.5), Vector3(s * 0.35, 0.85, -1.6), Vector3.UP, 0.06, 0.06, wood, grain)
	for i in 4:
		var p := Vector3(rng.randf_range(-0.25, 0.25), 0.7, rng.randf_range(-0.3, 0.3))
		var b := cart.basis * Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, rng.randf_range(-0.4, 0.4))
		near.box(cart * p, b.x * 0.35, b.y * 0.22, b.z * 0.28, _shade(RUBBLE * 1.2, 0.2), _skin(S.RUBBLE))


# --- Helpers ----------------------------------------------------------------

## The surface `s` with its number, as props_works.gdshader takes them.
static func _skin(s: S, param := 0.0) -> Color:
	return Color(float(s), param, 0.0, 0.0)


func _shade(c: Color, spread := 0.12) -> Color:
	var k := rng.randf_range(1.0 - spread, 1.0 + spread)
	return Color(c.r * k, c.g * k, c.b * k, 1.0)


func _put(kind: String, xf: Transform3D, col: Color, custom: Color) -> void:
	if not _special.has(kind):
		_special[kind] = []
	_special[kind].append([xf, col, custom])


## A box from `a` to `b` (its length), `w` wide along `side` and `t` thick.
func _beam(soup: Soup, a: Vector3, b: Vector3, side: Vector3, w: float, t: float, color: Color, finish := Soup.NONE) -> void:
	var d := b - a
	var across := side.normalized()
	across = (across - d.normalized() * across.dot(d.normalized())).normalized()
	soup.box((a + b) * 0.5, across * w, d, d.normalized().cross(across).normalized() * t, color, finish)


## A cylinder from `a` to `b` (its axis), `wide` across.
func _rod(soup: Soup, a: Vector3, b: Vector3, wide: float, color: Color, finish := Soup.NONE) -> void:
	var d := b - a
	var side := (Vector3.UP if absf(d.normalized().y) < 0.9 else Vector3.RIGHT).cross(d).normalized()
	soup.cyl((a + b) * 0.5, side * wide, d, d.cross(side).normalized() * wide, color, finish)


## The same in the frame `at`: a box about `c`, `size` along at's axes.
func _lbox(soup: Soup, at: Transform3D, c: Vector3, size: Vector3, color: Color, finish := Soup.NONE) -> void:
	soup.box(at * c, at.basis.x * size.x, at.basis.y * size.y, at.basis.z * size.z, color, finish)


## An upright cylinder in `at`, its foot's middle at `foot`.
func _lcyl(soup: Soup, at: Transform3D, foot: Vector3, wide: float, height: float, color: Color, finish := Soup.NONE) -> void:
	soup.cyl(at * (foot + Vector3(0.0, height * 0.5, 0.0)), at.basis.x * wide, at.basis.y * height, at.basis.z * wide, color, finish)


func _lbeam(soup: Soup, at: Transform3D, a: Vector3, b: Vector3, side: Vector3, w: float, t: float, color: Color, finish := Soup.NONE) -> void:
	_beam(soup, at * a, at * b, at.basis * side, w, t, color, finish)


func _lrod(soup: Soup, at: Transform3D, a: Vector3, b: Vector3, wide: float, color: Color, finish := Soup.NONE) -> void:
	_rod(soup, at * a, at * b, wide, color, finish)


## A solid box about `centre`, its three edges the vectors `x`, `y`, `z`
## (at right angles).
func _solid_box(centre: Vector3, x: Vector3, y: Vector3, z: Vector3) -> void:
	var bx := x.normalized()
	var by := y.normalized()
	var bz := bx.cross(by).normalized()
	solids.append({"xf": Transform3D(Basis(bx, by, bz), centre), "size": Vector3(x.length(), y.length(), z.length())})


## A solid square beam from `a` to `b`, `wide` across.
func _solid_beam(a: Vector3, b: Vector3, wide: float) -> void:
	var d := b - a
	var y := d.normalized()
	var x := (Vector3.UP if absf(y.y) < 0.9 else Vector3.RIGHT).cross(y).normalized()
	_solid_box((a + b) * 0.5, x * wide, d, x.cross(y) * wide)


func _lsolid(at: Transform3D, c: Vector3, size: Vector3) -> void:
	_solid_box(at * c, at.basis.x * size.x, at.basis.y * size.y, at.basis.z * size.z)


func _lsolid_beam(at: Transform3D, a: Vector3, b: Vector3, wide: float) -> void:
	_solid_beam(at * a, at * b, wide)


## A solid flat slab from `a` to `b` in `at`, `w` wide along X, `t` thick.
func _lsolid_beam_flat(at: Transform3D, a: Vector3, b: Vector3, w: float, t: float) -> void:
	var d := at.basis * (b - a)
	var across := (at.basis.x - d.normalized() * at.basis.x.dot(d.normalized())).normalized()
	_solid_box((at * a + at * b) * 0.5, across * w, d, d.normalized().cross(across) * t)


# --- Meshes of their own (the moving parts and heaps) -----------------------

## The shared mesh for `kind`: wheel, windlass, stone_load, bucket_load, heap.
static func _mesh(kind: String) -> ArrayMesh:
	if _meshes.has(kind):
		return _meshes[kind]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var aabb := AABB()
	match kind:
		"wheel":
			_wheel_mesh(st)
			aabb = AABB(Vector3(-1.7, -2.4, -2.4), Vector3(3.4, 4.8, 4.8))
		"windlass":
			_windlass_mesh(st)
			aabb = AABB(Vector3(-1.0, -0.6, -0.6), Vector3(2.0, 1.2, 1.2))
		"stone_load":
			_stone_load_mesh(st)
			aabb = AABB(Vector3(-2.0, -12.0, -2.0), Vector3(4.0, 12.5, 4.0))
		"bucket_load":
			_bucket_load_mesh(st)
			aabb = AABB(Vector3(-1.5, -8.0, -1.5), Vector3(3.0, 8.5, 3.0))
		_:
			_heap_mesh(st)
			aabb = AABB(Vector3(-1.2, 0.0, -1.2), Vector3(2.4, 1.1, 2.4))
	var mesh := st.commit()
	mesh.custom_aabb = aabb
	_meshes[kind] = mesh
	return mesh


## One triangle, turned so that it faces along `nrm` (Godot draws clockwise
## faces as the front).
static func _tri(st: SurfaceTool, p: Array, nrm: Array, uv: Array, col: Color, surf: S, lift: Array) -> void:
	var face: Vector3 = (p[1] - p[0]).cross(p[2] - p[0])
	var avg: Vector3 = nrm[0] + nrm[1] + nrm[2]
	var order := [0, 2, 1] if face.dot(avg) > 0.0 else [0, 1, 2]
	for k: int in order:
		st.set_normal(nrm[k])
		st.set_color(col)
		st.set_uv(uv[k])
		st.set_uv2(Vector2(lift[k], float(surf)))
		st.add_vertex(p[k])


## A box about `c` with edge vectors x, y, z; the grain along the longer
## side of each face.
static func _mbox(st: SurfaceTool, c: Vector3, x: Vector3, y: Vector3, z: Vector3, col: Color, surf: S, lift := 0.0) -> void:
	var axes := [x, y, z]
	for f in 3:
		var nrm: Vector3 = axes[f]
		var e1: Vector3 = axes[(f + 1) % 3]
		var e2: Vector3 = axes[(f + 2) % 3]
		var u_dir: Vector3 = e1 if e1.length() < e2.length() else e2
		var v_dir: Vector3 = e2 if e1.length() < e2.length() else e1
		for s: float in [-1.0, 1.0]:
			var fc := c + nrm * 0.5 * s
			var n := nrm.normalized() * s
			var q := [fc - e1 * 0.5 - e2 * 0.5, fc + e1 * 0.5 - e2 * 0.5, fc + e1 * 0.5 + e2 * 0.5, fc - e1 * 0.5 + e2 * 0.5]
			var uv := []
			for p: Vector3 in q:
				uv.append(Vector2((p - c).dot(u_dir.normalized()), (p - c).dot(v_dir.normalized())))
			var ns := [n, n, n]
			var l := [lift, lift, lift]
			_tri(st, [q[0], q[1], q[2]], ns, [uv[0], uv[1], uv[2]], col, surf, l)
			_tri(st, [q[0], q[2], q[3]], ns, [uv[0], uv[2], uv[3]], col, surf, l)


## A cylinder from `a` to `b`, `r` in radius, `segs` sides, with caps.
static func _mcyl(st: SurfaceTool, a: Vector3, b: Vector3, r: float, segs: int, col: Color, surf: S, lift_a := 0.0, lift_b := 0.0) -> void:
	var d := b - a
	var e1 := (Vector3.UP if absf(d.normalized().y) < 0.9 else Vector3.RIGHT).cross(d).normalized()
	var e2 := d.normalized().cross(e1)
	var length := d.length()
	for i in segs:
		var t0 := TAU * i / segs
		var t1 := TAU * (i + 1) / segs
		var n0 := e1 * cos(t0) + e2 * sin(t0)
		var n1 := e1 * cos(t1) + e2 * sin(t1)
		var u0 := r * t0
		var u1 := r * t1
		_tri(st, [a + n0 * r, a + n1 * r, b + n1 * r], [n0, n1, n1], [Vector2(u0, 0.0), Vector2(u1, 0.0), Vector2(u1, length)], col, surf, [lift_a, lift_a, lift_b])
		_tri(st, [a + n0 * r, b + n1 * r, b + n0 * r], [n0, n1, n0], [Vector2(u0, 0.0), Vector2(u1, length), Vector2(u0, length)], col, surf, [lift_a, lift_b, lift_b])
		for end in 2:
			var c: Vector3 = a if end == 0 else b
			var n: Vector3 = -d.normalized() if end == 0 else d.normalized()
			var l: float = lift_a if end == 0 else lift_b
			_tri(st, [c, c + n0 * r, c + n1 * r], [n, n, n], [Vector2.ZERO, Vector2(n0.dot(e1), n0.dot(e2)) * r, Vector2(n1.dot(e1), n1.dot(e2)) * r], col, surf, [l, l, l])


## The treadwheel, about its hub, turning about X: two rims of 20 felloes,
## eight spokes a side, 20 treads across between the rims, the axle and the
## rope drum on its +x end.
static func _wheel_mesh(st: SurfaceTool) -> void:
	var wood := Color(0.22, 0.15, 0.09)
	var tread := Color(0.30, 0.20, 0.11)
	var segs := 20
	for side: float in [-0.6, 0.6]:
		for i in segs:
			var t := TAU * (i + 0.5) / segs
			var r := Vector3(0.0, cos(t), sin(t))
			var tg := Vector3(0.0, -sin(t), cos(t))
			_mbox(st, Vector3(side, 0.0, 0.0) + r * 2.13, Vector3(0.12, 0.0, 0.0), r * 0.22, tg * (2.0 * 2.24 * tan(PI / segs) + 0.01), wood, S.POLE)
		for i in 4:
			var t := PI * i / 4.0 + (0.2 if side > 0.0 else 0.2)
			var r := Vector3(0.0, cos(t), sin(t))
			var tg := Vector3(0.0, -sin(t), cos(t))
			_mbox(st, Vector3(side, 0.0, 0.0), Vector3(0.1, 0.0, 0.0), r * 4.1, tg * 0.12, wood, S.POLE)
	for i in segs:
		var t := TAU * i / segs
		var r := Vector3(0.0, cos(t), sin(t))
		var tg := Vector3(0.0, -sin(t), cos(t))
		_mbox(st, r * 1.98, Vector3(1.32, 0.0, 0.0), r * 0.06, tg * 0.42, tread, S.SAWN)
	_mcyl(st, Vector3(-1.55, 0.0, 0.0), Vector3(1.55, 0.0, 0.0), 0.13, 10, wood, S.POLE)
	_mcyl(st, Vector3(1.05, 0.0, 0.0), Vector3(1.5, 0.0, 0.0), 0.3, 12, Color(0.2, 0.14, 0.08), S.SAWN)
	_mcyl(st, Vector3(1.12, 0.0, 0.0), Vector3(1.43, 0.0, 0.0), 0.32, 12, Color(0.40, 0.34, 0.22), S.ROPE)
	for side: float in [-0.6, 0.6]:
		_mbox(st, Vector3(side, 0.0, 0.0), Vector3(0.16, 0.0, 0.0), Vector3(0.0, 0.4, 0.0), Vector3(0.0, 0.0, 0.4), wood, S.POLE)


## The windlass drum, about its axis (X): a drum with rope on it, iron
## spindles, a crank at each end set opposite.
static func _windlass_mesh(st: SurfaceTool) -> void:
	_mcyl(st, Vector3(-0.68, 0.0, 0.0), Vector3(0.68, 0.0, 0.0), 0.15, 10, Color(0.2, 0.14, 0.08), S.SAWN)
	_mcyl(st, Vector3(-0.3, 0.0, 0.0), Vector3(0.3, 0.0, 0.0), 0.17, 10, Color(0.40, 0.34, 0.22), S.ROPE)
	var iron := Color(0.05, 0.05, 0.055)
	for s: float in [-1.0, 1.0]:
		_mcyl(st, Vector3(s * 0.68, 0.0, 0.0), Vector3(s * 0.92, 0.0, 0.0), 0.03, 6, iron, S.IRON)
		var arm := Vector3(0.0, s, 0.0) * 0.36
		_mbox(st, Vector3(s * 0.9, 0.0, 0.0) + arm * 0.5, Vector3(0.03, 0.0, 0.0), arm + Vector3(0.0, s * 0.04, 0.0), Vector3(0.0, 0.0, 0.05), iron, S.IRON)
		_mcyl(st, Vector3(s * 0.9, 0.0, 0.0) + arm, Vector3(s * 1.15, 0.0, 0.0) + arm, 0.025, 6, Color(0.27, 0.18, 0.1), S.SAWN)


## The crane's load, hanging from its origin: the rope (whose lower end
## follows the rope's length), a pulley block, a shackle and a lewis set in
## a dressed block 0.9 x 0.55 x 0.55.
static func _stone_load_mesh(st: SurfaceTool) -> void:
	var rope := Color(0.40, 0.34, 0.22)
	var iron := Color(0.05, 0.05, 0.055)
	_mcyl(st, Vector3.ZERO, Vector3(0.0, -1.0, 0.0), 0.02, 6, rope, S.ROPE, 0.0, 1.0)
	_mbox(st, Vector3(0.0, -1.17, 0.0), Vector3(0.12, 0.0, 0.0), Vector3(0.0, 0.34, 0.0), Vector3(0.0, 0.0, 0.24), Color(0.2, 0.14, 0.08), S.SAWN, 1.0)
	for s: float in [-0.065, 0.065]:
		_mbox(st, Vector3(s, -1.17, 0.0), Vector3(0.01, 0.0, 0.0), Vector3(0.0, 0.38, 0.0), Vector3(0.0, 0.0, 0.05), iron, S.IRON, 1.0)
	_mbox(st, Vector3(0.0, -1.42, 0.0), Vector3(0.03, 0.0, 0.0), Vector3(0.0, 0.16, 0.0), Vector3(0.0, 0.0, 0.03), iron, S.IRON, 1.0)
	for s: float in [-0.05, 0.05]:
		_mbox(st, Vector3(0.0, -1.55, s), Vector3(0.03, 0.0, 0.0), Vector3(0.0, 0.12, 0.0), Vector3(0.0, 0.0, 0.02), iron, S.IRON, 1.0)
	_mbox(st, Vector3(0.0, -1.62, 0.0), Vector3(0.05, 0.0, 0.0), Vector3(0.0, 0.04, 0.0), Vector3(0.0, 0.0, 0.14), iron, S.IRON, 1.0)
	_mbox(st, Vector3(0.0, -1.6 - 0.275 - 0.04, 0.0), Vector3(0.9, 0.0, 0.0), Vector3(0.0, 0.55, 0.0), Vector3(0.0, 0.0, 0.55), Color(0.32, 0.28, 0.22), S.ASHLAR, 1.0)


## The windlass's load: rope, a hook, a bucket of mortar 0.4 across with
## hoops and an iron bail.
static func _bucket_load_mesh(st: SurfaceTool) -> void:
	var rope := Color(0.40, 0.34, 0.22)
	var iron := Color(0.05, 0.05, 0.055)
	_mcyl(st, Vector3.ZERO, Vector3(0.0, -1.0, 0.0), 0.016, 6, rope, S.ROPE, 0.0, 1.0)
	_mbox(st, Vector3(0.0, -1.06, 0.0), Vector3(0.025, 0.0, 0.0), Vector3(0.0, 0.12, 0.0), Vector3(0.0, 0.0, 0.025), iron, S.IRON, 1.0)
	for s: float in [-1.0, 1.0]:
		_mbox(st, Vector3(s * 0.1, -1.2, 0.0), Vector3(0.015, 0.0, 0.0), Vector3(s * 0.2, 0.22, 0.0).normalized() * 0.3, Vector3(0.0, 0.0, 0.015), iron, S.IRON, 1.0)
	_mcyl(st, Vector3(0.0, -1.75, 0.0), Vector3(0.0, -1.33, 0.0), 0.2, 10, Color(0.2, 0.13, 0.07), S.HOOPS, 1.0, 1.0)
	_mcyl(st, Vector3(0.0, -1.38, 0.0), Vector3(0.0, -1.36, 0.0), 0.185, 10, Color(0.42, 0.40, 0.36), S.MORTAR, 1.0, 1.0)


## A heap 1 m high and 1 m in radius at its foot (scaled per heap): two
## rings of uneven radius and a flattened top.
static func _heap_mesh(st: SurfaceTool) -> void:
	var segs := 12
	var rings := [[0.0, 1.0, 0.1], [0.45, 0.7, 0.08], [0.85, 0.32, 0.06], [1.0, 0.0, 0.0]]
	var pts := []
	for k in rings.size():
		var row := []
		for i in segs:
			var t := TAU * i / segs
			var wobble: float = 1.0 + rings[k][2] * sin(t * 3.0 + k * 1.7) + rings[k][2] * 0.6 * sin(t * 5.0 + 0.4)
			var r: float = rings[k][1] * wobble
			row.append(Vector3(sin(t) * r, rings[k][0], cos(t) * r))
		pts.append(row)
	var white := Color(1, 1, 1)
	for k in rings.size() - 1:
		for i in segs:
			var a: Vector3 = pts[k][i]
			var b: Vector3 = pts[k][(i + 1) % segs]
			var c: Vector3 = pts[k + 1][(i + 1) % segs]
			var d: Vector3 = pts[k + 1][i]
			var n1 := (b - a).cross(c - a).normalized()
			if n1.y < 0.0:
				n1 = -n1
			_tri(st, [a, b, c], [n1, n1, n1], [Vector2(a.x, a.z), Vector2(b.x, b.z), Vector2(c.x, c.z)], white, S.SAND, [0.0, 0.0, 0.0])
			var n2 := (c - a).cross(d - a).normalized()
			if n2.y < 0.0:
				n2 = -n2
			_tri(st, [a, c, d], [n2, n2, n2], [Vector2(a.x, a.z), Vector2(c.x, c.z), Vector2(d.x, d.z)], white, S.SAND, [0.0, 0.0, 0.0])
