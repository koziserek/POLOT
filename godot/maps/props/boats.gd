extends RefCounted
## Boats and waterside works for Citadel v2's harbour, channels and river
## (a prop family, standalone; not wired into the map yet).
##
## Boats (each one whole mesh, SurfaceTool; one MultiMesh per type and
## form, so a thousand boats of five types cost the same draw calls as one
## of each). The origin is on the waterline in the middle, the bow along +X.
##   type     size (m)          near tris   far tris   near / far drawn to
##   rowing   4.5 x 1.4, 0.6 deep     616         36       140 / 450 m
##            clinker, three thwarts, two oars (lying fore and aft or
##            across the thwarts: `alt`), a painter to a ring 1.6 m ahead
##   punt     6 x 1.8, flat           342         22       140 / 450 m
##            ferry punt, two benches, a quant pole
##   barge    10 x 3, flat           1362         36       200 / 650 m
##            barrels and sacks, a canvas over the middle, a towing mast
##   cog      14 x 5, mast 12 m  2000+324    124+24       260 / 1400 m
##            castles fore and aft, a fighting top, yard and square sail
##            (furled or set: `alt`), shrouds, stays, braces, a pennant
##   smack    8 x 2.6, mast 7 m    772+72      42+2       200 / 650 m
##            yard lowered, sail furled, a net hung to dry from the mast
##            (or heaped in the boat: `alt`)
## Afloat they bob a few centimetres and roll a few degrees (more for small
## boats), each in its own phase; moored by the painter they swing slowly
## round where it is tied. All of it in the vertex shader from TIME.
##
## Waterside works (stretched unit boxes and cylinders, citadel_soup.gd,
## grouped in 48 m squares): jetties of planks on piles in 2 m bays with
## mooring posts and a ladder, a timber quay edge with fenders and rings,
## bollards, a slipway with a winch (and a boat hauled out on rollers),
## fish-drying racks, net-mending frames, stacked eel pots and lobster
## creels, a harbour chain post, stepping stones, a plank footbridge 3 m
## long with a handrail. About 12 triangles a piece.
##
## Use: `var h = load("res://maps/props/boats.gd").new(water_y)`, then
## `h.boat(...)`, `h.jetty(...)`, `h.quay_edge(...)` and the rest, then
## `h.commit(parent, name)` once; `h.solids` then holds the boxes a drone
## should hit. `set_wind()` once for the whole family (one material pair).
##
## Draw calls: per boat type and form one (two with sails, rigging or a net),
## so all five types near: 8; the works: one per 48 m square for boxes and
## one for cylinders, big and small things apart (about 4 per square);
## the net panels one. The specimens group: 31 MultiMeshInstances (most of
## them small 48 m squares of works split at the square edges; plus shadows).
## (+N: triangles in the cloth mesh.)
## Materials: two (props_boats.gdshader solid, props_boats_cloth.gdshader
## for sails, pennants, nets and rigging; the cloth casts no shadow).
##
## Solid for the drone (`solids`, unit boxes as Transform3D): every jetty's
## deck with its beams (one box a jetty) and its piles; the quay facing;
## the cog's hull, castles and mast; the barge's hull; the smack's hull and
## mast; the slipway's bed and the hauled-out boat; the chain post; the
## footbridge's deck. Not solid: rigging, sails, pennants, nets, small
## boats afloat, racks, pots, fish, stones.
##
## Where: the HARBOUR quays (Model/Outworks) and the V6 shipyard (slipway,
## the cog on the stocks), the river banks below the mills (punts, barges,
## jetties), the saddle canal (a punt or two), the marsh pools (rowing boats
## pulled up, eel pots). Rigging and masts leave room to fly between them.

const Soup := preload("res://maps/citadel_soup.gd")
const SOLID_SHADER := preload("res://maps/shaders/props_boats.gdshader")
const CLOTH_SHADER := preload("res://maps/shaders/props_boats_cloth.gdshader")

## Surfaces, as the shaders know them (props_boats.gdshaderinc).
const WOOD := 1.0
const BOARDS := 2.0
const CLINKER := 3.0
const ROPE := 4.0
const CANVAS := 5.0
const NET := 6.0
const IRON := 7.0
const STONE := 8.0
const STRIPES := 9.0
const WICKER := 10.0
const PAINT := 11.0
const FISH := 12.0
const LAMP := 13.0

## Boat types.
enum { ROWING, PUNT, BARGE, COG, SMACK }
const KINDS := ["rowing", "punt", "barge", "cog", "smack"]
## How much each type bobs and rolls (1: a small boat).
const BOB := [1.0, 0.8, 0.45, 0.3, 0.6]
## Near form drawn to, far form drawn to, m.
const NEAR_TO := [140.0, 140.0, 200.0, 260.0, 200.0]
const FAR_TO := [450.0, 450.0, 650.0, 1400.0, 650.0]
## From the boat's middle to where its painter is tied (rowing boat), m;
## its height above the water there.
const PAINTER := 3.85
const PAINTER_Y := 0.48
## The specimens' creek: it runs inland from x = 12 on the quay edge, this
## wide and long (the caller cuts it into the quay).
const CREEK_WIDE := 3.0
const CREEK_LONG := 9.0

## Colours (averages; the shader adds the grain and wear).
const HULL := Color(0.40, 0.30, 0.21)
const INSIDE := Color(0.52, 0.42, 0.30)
const OLD := Color(0.44, 0.40, 0.35)
const DARK := Color(0.26, 0.21, 0.16)
const TAR := Color(0.14, 0.12, 0.10)
const ROPE_C := Color(0.55, 0.47, 0.33)
const CANVAS_C := Color(0.74, 0.69, 0.58)
const SAIL_C := Color(0.62, 0.2, 0.14)
const IRON_C := Color(0.22, 0.2, 0.19)
const STONE_C := Color(0.52, 0.5, 0.46)
const NET_C := Color(0.30, 0.25, 0.19)
const WICKER_C := Color(0.55, 0.45, 0.3)

## The hulls: length, beam, keel (y, below the waterline), sheer (y of the
## gunwale midships) and how much it rises to the ends, and the shape: round
## (clinker) or flat (planked punts and barges). See `_hull_point`.
const HULLS := [
	{"round": true, "len": 4.5, "beam": 1.4, "keel": -0.2, "sheer": 0.36, "rise": 0.2, "keel_rise": 0.1,
		"p": 2.0, "q": 0.7, "fine": 0.7, "ov_b": 0.14, "ov_s": 0.14, "th": 0.03, "strake": 0.2},
	{"round": false, "len": 6.0, "beam": 1.8, "keel": -0.12, "sheer": 0.32, "rise": 0.06, "swim": 0.3,
		"end0": 0.62, "taper": 0.12, "flare": 0.12, "th": 0.04, "strake": 0.24},
	{"round": false, "len": 10.0, "beam": 3.0, "keel": -0.45, "sheer": 0.75, "rise": 0.12, "swim": 0.75,
		"end0": 0.6, "taper": 0.22, "flare": 0.15, "th": 0.06, "strake": 0.28},
	{"round": true, "len": 14.0, "beam": 5.0, "keel": -1.6, "sheer": 1.9, "rise": 0.55, "keel_rise": 0.35,
		"p": 2.2, "q": 0.62, "fine": 0.45, "ov_b": 0.2, "ov_s": 0.1, "th": 0.08, "strake": 0.32},
	{"round": true, "len": 8.0, "beam": 2.6, "keel": -0.75, "sheer": 0.6, "rise": 0.35, "keel_rise": 0.2,
		"p": 2.0, "q": 0.6, "fine": 0.55, "ov_b": 0.16, "ov_s": 0.1, "th": 0.04, "strake": 0.24},
]

## Made once, shared by every harbour: [type][0 near, 1 far] -> [solid, cloth].
static var _meshes := {}
static var _solid_mat: ShaderMaterial
static var _cloth_mat: ShaderMaterial
static var _net_mesh: ArrayMesh

## The water's level here (world y) and what has been placed.
var water_y := -0.6
var big := Soup.new(48.0, 260.0, true)
var small := Soup.new(48.0, 110.0, false)
## Type -> 20 floats a boat (transform, colour, custom), as a MultiMesh buffer.
var _boats := {}
var _nets := PackedFloat32Array()
## Boxes a drone should hit: unit boxes, as transforms.
var solids: Array[Transform3D] = []
var rng := RandomNumberGenerator.new()


func _init(water_level := -0.6, seed_value := 0) -> void:
	water_y = water_level
	rng.seed = seed_value


# --- Materials ----------------------------------------------------------------

## The two materials of the family: [solid, cloth].
static func materials() -> Array[ShaderMaterial]:
	if _solid_mat == null:
		_solid_mat = ShaderMaterial.new()
		_solid_mat.shader = SOLID_SHADER
		_cloth_mat = ShaderMaterial.new()
		_cloth_mat.shader = CLOTH_SHADER
	return [_solid_mat, _cloth_mat]


## The wind for sails, pennants and nets, m/s in world axes. One setting for
## the whole family: the materials are shared.
static func set_wind(_group: Node3D, wind: Vector3) -> void:
	for m in materials():
		m.set_shader_parameter("wind", wind)


# --- Building meshes ------------------------------------------------------------

## Collects triangles with their colour, surface and motion, to make one
## mesh of a whole boat.
class Mesher:
	extends RefCounted
	var st := SurfaceTool.new()
	var color := Color.WHITE
	## Surface + fraction (UV2.y) and how the vertex moves (UV2.x).
	var finish := 1.0
	var flex := 0.0
	var tris := 0

	func _init() -> void:
		st.begin(Mesh.PRIMITIVE_TRIANGLES)

	func _v(p: Vector3, n: Vector3, uv: Vector2) -> void:
		st.set_color(color)
		st.set_normal(n)
		st.set_uv(uv)
		st.set_uv2(Vector2(flex, finish))
		st.add_vertex(p)

	## A triangle with a normal at each corner, turned to face `out`.
	func tri(a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3,
			ua: Vector2, ub: Vector2, uc: Vector2, out: Vector3) -> void:
		var n := (c - a).cross(b - a)
		if n.length_squared() < 1e-12:
			return
		if n.dot(out) < 0.0:
			var t := b; b = c; c = t
			var tn := nb; nb = nc; nc = tn
			var tu := ub; ub = uc; uc = tu
		_v(a, na, ua)
		_v(b, nb, ub)
		_v(c, nc, uc)
		tris += 1

	## A four-cornered face with one normal, UVs in metres along `along`.
	func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, out: Vector3, along := Vector3.ZERO) -> void:
		var n := (c - a).cross(b - a)
		if n.length_squared() < 1e-12:
			n = (d - a).cross(c - a)
		if n.length_squared() < 1e-12:
			return
		n = n.normalized()
		if n.dot(out) < 0.0:
			n = -n
		if along == Vector3.ZERO:
			along = (b - a).normalized() if (b - a).length() >= (d - a).length() else (d - a).normalized()
		var across := n.cross(along).normalized()
		var uv := func(p: Vector3) -> Vector2: return Vector2(p.dot(along), p.dot(across))
		tri(a, b, c, n, n, n, uv.call(a), uv.call(b), uv.call(c), n)
		tri(a, c, d, n, n, n, uv.call(a), uv.call(c), uv.call(d), n)

	## A box about `c` whose edges are the vectors `x`, `y`, `z`; the grain of
	## each face along its longer side.
	func box(c: Vector3, x: Vector3, y: Vector3, z: Vector3) -> void:
		var hx := x * 0.5
		var hy := y * 0.5
		var hz := z * 0.5
		for f: Array in [[hx, hy, hz], [-hx, hy, hz], [hy, hx, hz], [-hy, hx, hz], [hz, hx, hy], [-hz, hx, hy]]:
			var o: Vector3 = c + f[0]
			var u: Vector3 = f[1]
			var v: Vector3 = f[2]
			var along := u.normalized() if u.length() >= v.length() else v.normalized()
			quad(o - u - v, o + u - v, o + u + v, o - u + v, f[0], along)

	## A box from `a` to `b`, `w` wide and `h` high (`up` says which way is up).
	func beam(a: Vector3, b: Vector3, w: float, h: float, up := Vector3.UP) -> void:
		var ax := b - a
		var side := ax.cross(up)
		if side.length_squared() < 1e-8:
			side = ax.cross(Vector3.RIGHT)
		side = side.normalized()
		var upv := side.cross(ax).normalized()
		box((a + b) * 0.5, ax, upv * h, side * w)

	## A round rod from `a` to `b`, radius r0 at a and r1 at b; caps if asked.
	func rod(a: Vector3, b: Vector3, r0: float, r1: float, sides := 6, caps := false) -> void:
		var ax := b - a
		var length := ax.length()
		var d := ax / length
		var e1 := d.cross(Vector3.UP)
		if e1.length_squared() < 0.01:
			e1 = d.cross(Vector3.RIGHT)
		e1 = e1.normalized()
		var e2 := d.cross(e1).normalized()
		var round_m := TAU * (r0 + r1) * 0.5
		for k in sides:
			var a0 := TAU * k / sides
			var a1 := TAU * (k + 1) / sides
			var n0 := e1 * cos(a0) + e2 * sin(a0)
			var n1 := e1 * cos(a1) + e2 * sin(a1)
			var p00 := a + n0 * r0
			var p01 := a + n1 * r0
			var p10 := b + n0 * r1
			var p11 := b + n1 * r1
			var u0 := round_m * k / sides
			var u1 := round_m * (k + 1) / sides
			var out := n0 + n1
			tri(p00, p01, p11, n0, n1, n1, Vector2(0.0, u0), Vector2(0.0, u1), Vector2(length, u1), out)
			tri(p00, p11, p10, n0, n1, n0, Vector2(0.0, u0), Vector2(length, u1), Vector2(length, u0), out)
			if caps:
				tri(a, p00, p01, -d, -d, -d, Vector2.ZERO, Vector2(n0.dot(e1), n0.dot(e2)) * r0, Vector2(n1.dot(e1), n1.dot(e2)) * r0, -d)
				tri(b, p10, p11, d, d, d, Vector2.ZERO, Vector2(n0.dot(e1), n0.dot(e2)) * r1, Vector2(n1.dot(e1), n1.dot(e2)) * r1, d)

	## A rope hanging from `a` to `b`, sagging `sag` in the middle.
	func rope(a: Vector3, b: Vector3, sag: float, r := 0.015, pieces := 3) -> void:
		var last := a
		for k in range(1, pieces + 1):
			var t := float(k) / pieces
			var p := a.lerp(b, t) + Vector3.DOWN * sag * 4.0 * t * (1.0 - t)
			beam(last, p, r * 2.0, r * 2.0)
			last = p

	func commit() -> ArrayMesh:
		if tris == 0:
			return null
		return st.commit()


## A point on a hull's outside: `t` from stern (-1) to bow (1), `s` round the
## section from the keel (0) to the gunwale (1). Round hulls narrow to a stem
## at both ends, raked by `ov`; flat ones have a bottom that rises to square
## ends (punt "swims").
static func _hull_point(h: Dictionary, t: float, s: float) -> Vector3:
	var at := absf(t)
	if h.round:
		var b: float = h.beam * 0.5 * pow(maxf(0.0, 1.0 - pow(at, h.p)), h.q)
		var ys: float = h.sheer + h.rise * at * at
		var yk: float = h.keel + h.keel_rise * pow(at, 4.0)
		var th := s * PI * 0.5
		var z := b * pow(sin(th), h.fine)
		var y := lerpf(yk, ys, 1.0 - cos(th))
		var ov: float = h.ov_b if t > 0.0 else h.ov_s
		var x: float = t * h.len * 0.5 * (1.0 - ov * pow(1.0 - s, 1.5) * pow(at, 3.0))
		return Vector3(x, y, z)
	var e := smoothstep(h.end0, 1.0, at)
	var yb: float = h.keel + h.swim * e
	var top: float = h.sheer + h.rise * at * at
	var wt: float = h.beam * 0.5 * (1.0 - h.taper * e)
	var wb: float = wt - h.flare
	var x2: float = t * h.len * 0.5
	if s <= 0.5:
		return Vector3(x2, yb, wb * s * 2.0)
	var u := (s - 0.5) * 2.0
	return Vector3(x2, lerpf(yb, top, u), lerpf(wb, wt, u))


## The same hull made smaller by its planking's thickness: its inside.
static func _inside(h: Dictionary) -> Dictionary:
	var i := h.duplicate()
	i.beam -= 2.0 * h.th
	i.keel += h.th
	i.len -= 2.0 * h.th
	return i


## Half the width inside a hull at `x` and height `y` (for thwarts, decks).
static func _half_width(h: Dictionary, x: float, y: float) -> float:
	var hi := _inside(h)
	var t := clampf(x / (hi.len * 0.5), -1.0, 1.0)
	var lo := 0.0
	var up := 1.0
	if _hull_point(hi, t, 0.0).y >= y:
		return 0.0
	if _hull_point(hi, t, 1.0).y <= y:
		return _hull_point(hi, t, 1.0).z
	for k in 24:
		var mid := (lo + up) * 0.5
		if _hull_point(hi, t, mid).y < y:
			lo = mid
		else:
			up = mid
	return _hull_point(hi, t, lo).z


## The girth of a hull midships, keel to gunwale, m (strakes taper to the
## ends because they are laid out by `s`, as real ones are).
static func _girth(h: Dictionary) -> float:
	var total := 0.0
	var last := _hull_point(h, 0.0, 0.0)
	for k in range(1, 25):
		var p := _hull_point(h, 0.0, k / 24.0)
		total += p.distance_to(last)
		last = p
	return total


## A hull: the planking outside, and if `inner` the inside and the gunwale
## that joins them. `ns` stations along, `ng` steps round. The top
## `paint_rows` strakes painted `paint`.
static func _hull(m: Mesher, h: Dictionary, ns: int, ng: int, inner: bool, paint: Color, paint_rows: int, wood := HULL) -> void:
	var girth := _girth(h)
	var shells := [[h, 1.0]]
	if inner:
		shells.append([_inside(h), -1.0])
	var grids := []
	for shell: Array in shells:
		var hh: Dictionary = shell[0]
		var face: float = shell[1]
		var grid := []
		for i in ns + 1:
			var row := []
			for j in ng + 1:
				row.append(_hull_point(hh, -1.0 + 2.0 * i / ns, float(j) / ng))
			grid.append(row)
		grids.append(grid)
		var mid_y: float = (hh.keel + hh.sheer) * 0.5
		for i in ns:
			for j in ng:
				m.color = paint if j >= ng - paint_rows else (wood if face > 0.0 else INSIDE)
				m.finish = (CLINKER if h.round else BOARDS) + h.strake
				for side: float in [1.0, -1.0]:
					var ps: Array[Vector3] = []
					var ns_: Array[Vector3] = []
					var us: Array[Vector2] = []
					for c: Vector2i in [Vector2i(i, j), Vector2i(i + 1, j), Vector2i(i + 1, j + 1), Vector2i(i, j + 1)]:
						var p: Vector3 = grid[c.x][c.y]
						var n: Vector3
						if h.round:
							var dt: Vector3 = grid[mini(c.x + 1, ns)][c.y] - grid[maxi(c.x - 1, 0)][c.y]
							var ds: Vector3 = grid[c.x][mini(c.y + 1, ng)] - grid[c.x][maxi(c.y - 1, 0)]
							n = dt.cross(ds)
							var o := Vector3(p.x * 0.3, p.y - mid_y, p.z + 0.05)
							if n.dot(o) < 0.0:
								n = -n
							n = n.normalized() if n.length_squared() > 1e-10 else o.normalized()
						p.z *= side
						n.z *= side
						ps.append(p)
						ns_.append(n * face)
						us.append(Vector2(p.x, float(c.y) / ng * girth))
					var out: Vector3 = ns_[0] + ns_[1] + ns_[2] + ns_[3]
					if not h.round:
						var fn := (ps[2] - ps[0]).cross(ps[1] - ps[0])
						if fn.length_squared() < 1e-12:
							fn = (ps[3] - ps[0]).cross(ps[2] - ps[0])
						fn = fn.normalized()
						# Flat hulls: the bottom faces down, the sides out.
						var want := Vector3(0.0, -1.0, 0.0) if j < ng / 2 else Vector3(0.0, 0.0, side)
						if fn.dot(want) < 0.0:
							fn = -fn
						fn *= face
						out = fn
						ns_.fill(fn)
					m.tri(ps[0], ps[1], ps[2], ns_[0], ns_[1], ns_[2], us[0], us[1], us[2], out)
					m.tri(ps[0], ps[2], ps[3], ns_[0], ns_[2], ns_[3], us[0], us[2], us[3], out)
	var outer: Array = grids[0]
	# Flat hulls: square ends, outside (and inside).
	if not h.round:
		m.finish = BOARDS + h.strake
		for gi in grids.size():
			var grid: Array = grids[gi]
			var face := 1.0 if gi == 0 else -1.0
			m.color = wood if gi == 0 else INSIDE
			for i: int in [0, ns]:
				var ex := -1.0 if i == 0 else 1.0
				for j in ng:
					var a: Vector3 = grid[i][j]
					var b: Vector3 = grid[i][j + 1]
					var a2 := Vector3(a.x, a.y, -a.z)
					var b2 := Vector3(b.x, b.y, -b.z)
					m.quad(a, b, b2, a2, Vector3(ex * face, 0.0, 0.0), Vector3(0.0, 0.0, 1.0))
	if inner:
		var inn: Array = grids[1]
		m.color = paint if paint_rows > 0 else wood
		m.finish = WOOD
		for side: float in [1.0, -1.0]:
			for i in ns:
				var a: Vector3 = outer[i][ng]
				var b: Vector3 = outer[i + 1][ng]
				var c: Vector3 = inn[i + 1][ng]
				var d: Vector3 = inn[i][ng]
				a.z *= side; b.z *= side; c.z *= side; d.z *= side
				m.quad(a, b, c, d, Vector3.UP)
		if not h.round:
			for i: int in [0, ns]:
				var a: Vector3 = outer[i][ng]
				var c: Vector3 = inn[i][ng]
				m.quad(a, Vector3(a.x, a.y, -a.z), Vector3(c.x, c.y, -c.z), c, Vector3.UP)


## Keel, stem and stern posts along a round hull's bottom and ends.
static func _backbone(m: Mesher, h: Dictionary, w: float) -> void:
	m.color = DARK
	m.finish = WOOD
	var down := Vector3(0.0, -w * 0.4, 0.0)
	var last := _hull_point(h, -1.0, 0.0) + down
	for t: float in [-0.55, 0.0, 0.55, 1.0]:
		var p := _hull_point(h, t, 0.0) + down
		m.beam(last, p, w, w * 0.9)
		last = p
	for t: float in [-1.0, 1.0]:
		var prev := _hull_point(h, t, 0.0) + down
		for s: float in [0.5, 1.0]:
			var p := _hull_point(h, t, s) + Vector3(signf(t) * w * 0.3, 0.0, 0.0)
			if s == 1.0:
				p.y += w * 1.5
			m.beam(prev, p, w, w * 1.2, Vector3(0.0, 0.0, 1.0))
			prev = p


## A wale (a heavy strake standing proud) along a round hull at `s`.
static func _wale(m: Mesher, h: Dictionary, s: float, ns: int, out: float, high: float) -> void:
	m.color = DARK
	m.finish = WOOD
	for side: float in [1.0, -1.0]:
		var last := Vector3.ZERO
		for i in ns + 1:
			var t := -0.92 + 1.84 * i / ns
			var p := _hull_point(h, t, s) + Vector3(0.0, 0.0, out)
			p.z *= side
			if i > 0:
				var a := last
				var b := p
				var hv := Vector3(0.0, high * 0.5, 0.0)
				var o := Vector3(0.0, 0.0, side)
				var back := Vector3(0.0, 0.0, -side * out)
				m.quad(a - hv, b - hv, b + hv, a + hv, o, b - a)
				m.quad(a + hv, b + hv, b + hv + back, a + hv + back, Vector3.UP, b - a)
				m.quad(a - hv, b - hv, b - hv + back, a - hv + back, Vector3.DOWN, b - a)
			last = p


## A deck inside a round hull at height `y`, from t0 to t1, as a strip.
static func _deck(m: Mesher, h: Dictionary, y: float, t0: float, t1: float, pieces: int) -> void:
	m.color = INSIDE * 0.95
	m.finish = BOARDS + 0.25
	var hl: float = h.len * 0.5
	for k in pieces:
		var xa := lerpf(t0, t1, float(k) / pieces) * hl
		var xb := lerpf(t0, t1, float(k + 1) / pieces) * hl
		var za := _half_width(h, xa, y)
		var zb := _half_width(h, xb, y)
		m.quad(Vector3(xa, y, -za), Vector3(xb, y, -zb), Vector3(xb, y, zb), Vector3(xa, y, za), Vector3.UP, Vector3.RIGHT)


## A barrel standing on `foot` (or lying along `axis`).
static func _barrel(m: Mesher, foot: Vector3, axis: Vector3, r: float, length: float, sides := 7) -> void:
	m.color = Color(0.46, 0.34, 0.22)
	m.finish = WOOD
	var mid := foot + axis * length * 0.5
	m.rod(foot, mid, r * 0.85, r, sides, false)
	m.rod(mid, foot + axis * length, r, r * 0.85, sides, false)
	m.color = IRON_C
	m.finish = IRON
	m.rod(foot - axis * 0.002, foot + axis * 0.06, r * 0.87, r * 0.88, sides, true)
	m.rod(foot + axis * (length - 0.06), foot + axis * (length + 0.002), r * 0.88, r * 0.87, sides, true)


# --- The boats ----------------------------------------------------------------

## The meshes of a boat type: [solid, cloth or null] for near (`far` false)
## or far, made once.
static func meshes(kind: int, far: bool) -> Array:
	var key := kind * 2 + (1 if far else 0)
	if _meshes.has(key):
		return _meshes[key]
	var m := Mesher.new()
	var c := Mesher.new()
	var h: Dictionary = HULLS[kind]
	match kind:
		ROWING:
			_rowing(m, h, far)
		PUNT:
			_punt(m, h, far)
		BARGE:
			_barge(m, h, far)
		COG:
			_cog(m, c, h, far)
		SMACK:
			_smack(m, c, h, far)
	var out := [m.commit(), c.commit(), m.tris, c.tris]
	_meshes[key] = out
	return out


static func _rowing(m: Mesher, h: Dictionary, far: bool) -> void:
	var tint := Color(0.24, 0.36, 0.37)
	if far:
		_hull(m, h, 4, 2, false, tint, 1)
		m.color = INSIDE * 0.7
		m.finish = WOOD
		var y := 0.2
		var x0 := -2.0
		var x1 := 2.0
		m.quad(Vector3(x0, y, -0.25), Vector3(x1, y, -0.25), Vector3(x1, y, 0.25), Vector3(x0, y, 0.25), Vector3.UP)
		m.quad(Vector3(-1.4, y, -0.62), Vector3(1.4, y, -0.62), Vector3(1.4, y, 0.62), Vector3(-1.4, y, 0.62), Vector3.UP)
		return
	_hull(m, h, 8, 4, true, tint, 1)
	_backbone(m, h, 0.07)
	# Bottom boards, thwarts and the stern seat.
	m.color = INSIDE
	m.finish = BOARDS + 0.12
	var fy := -0.06
	m.box(Vector3(-0.1, fy, 0.0), Vector3(2.6, 0.0, 0.0), Vector3(0.0, 0.02, 0.0), Vector3(0.0, 0.0, _half_width(h, 0.0, fy) * 1.9))
	m.finish = WOOD
	for x: float in [-1.15, 0.05, 1.05]:
		var w := _half_width(h, x, 0.2) * 2.0
		m.box(Vector3(x, 0.19, 0.0), Vector3(0.22, 0.0, 0.0), Vector3(0.0, 0.035, 0.0), Vector3(0.0, 0.0, w))
	m.box(Vector3(-1.72, 0.2, 0.0), Vector3(0.36, 0.0, 0.0), Vector3(0.0, 0.035, 0.0), Vector3(0.0, 0.0, _half_width(h, -1.72, 0.2) * 2.0))
	# Thole pins for the oars.
	m.color = DARK
	for x: float in [-0.25, 0.32]:
		for side: float in [1.0, -1.0]:
			var z := _half_width(h, x, 0.36) + 0.02
			m.box(Vector3(x, 0.44, z * side), Vector3(0.03, 0.0, 0.0), Vector3(0.0, 0.14, 0.0), Vector3(0.0, 0.0, 0.03))
	# Oars: lying fore and aft on the thwarts (first state) or across them,
	# blades out over the side (second state).
	for state: float in [-1.0, 1.5]:
		m.flex = state
		for k in 2:
			var a: Vector3
			var b: Vector3
			if state < 0.0:
				var z := 0.22 if k == 0 else -0.18
				a = Vector3(-1.45, 0.24 + k * 0.03, z)
				b = Vector3(1.4, 0.23, z * 0.8)
			else:
				var x := -0.3 + k * 1.0
				a = Vector3(x - 0.05, 0.24, -1.35 + k * 0.2)
				b = Vector3(x + 0.08, 0.23 + k * 0.04, 1.4 + k * 0.1)
			m.color = OLD * 1.15
			m.finish = WOOD
			m.rod(a, b, 0.025, 0.022, 5)
			var d := (b - a).normalized()
			var blade_mid := b - d * 0.3
			m.box(blade_mid, d * 0.6, Vector3(0.0, 0.012, 0.0), d.cross(Vector3.UP).normalized() * 0.13)
	m.flex = 0.0
	# Ring on the stem, the painter to a ring ahead.
	m.color = ROPE_C
	m.finish = ROPE
	var stem := _hull_point(h, 1.0, 1.0) + Vector3(0.05, 0.02, 0.0)
	m.rope(stem, Vector3(PAINTER, PAINTER_Y, 0.0), 0.35, 0.015, 3)


static func _punt(m: Mesher, h: Dictionary, far: bool) -> void:
	if far:
		_hull(m, h, 2, 2, false, HULL, 0, OLD)
		m.color = INSIDE * 0.7
		m.quad(Vector3(-2.6, 0.2, -0.75), Vector3(2.6, 0.2, -0.75), Vector3(2.6, 0.2, 0.75), Vector3(-2.6, 0.2, 0.75), Vector3.UP)
		return
	_hull(m, h, 6, 4, true, HULL, 0, OLD)
	m.color = INSIDE
	m.finish = WOOD
	for x: float in [-1.6, 1.4]:
		m.box(Vector3(x, 0.14, 0.0), Vector3(0.3, 0.0, 0.0), Vector3(0.0, 0.04, 0.0), Vector3(0.0, 0.0, 1.5))
	# Knees under the benches against the sides.
	m.color = DARK
	for x: float in [-1.6, 1.4]:
		for side: float in [1.0, -1.0]:
			m.box(Vector3(x, 0.02, side * 0.7), Vector3(0.06, 0.0, 0.0), Vector3(0.0, 0.22, 0.0), Vector3(0.0, 0.0, 0.06))
	# The quant pole lying along, and a cleat at each end.
	m.color = OLD * 1.2
	m.rod(Vector3(-2.6, 0.2, 0.45), Vector3(2.5, 0.22, 0.38), 0.03, 0.025, 5)
	m.color = DARK
	for x: float in [-2.75, 2.75]:
		m.box(Vector3(x, 0.4, 0.0), Vector3(0.08, 0.0, 0.0), Vector3(0.0, 0.1, 0.0), Vector3(0.0, 0.0, 0.25))


static func _barge(m: Mesher, h: Dictionary, far: bool) -> void:
	if far:
		_hull(m, h, 2, 2, false, TAR, 0, HULL * 0.9)
		m.color = CANVAS_C * 0.9
		m.finish = CANVAS
		m.box(Vector3(-1.0, 1.1, 0.0), Vector3(4.6, 0.0, 0.0), Vector3(0.0, 0.8, 0.0), Vector3(0.0, 0.0, 2.4))
		m.color = INSIDE * 0.6
		m.quad(Vector3(1.5, 0.3, -1.3), Vector3(4.4, 0.3, -1.1), Vector3(4.4, 0.3, 1.1), Vector3(1.5, 0.3, 1.3), Vector3.UP)
		m.quad(Vector3(-4.6, 0.4, -1.1), Vector3(-3.3, 0.4, -1.3), Vector3(-3.3, 0.4, 1.3), Vector3(-4.6, 0.4, 1.1), Vector3.UP)
		return
	_hull(m, h, 8, 4, true, TAR, 1, HULL * 0.9)
	var floor_y: float = h.keel + h.th
	# Barrels standing at the bow, three lying across before the canvas.
	for k in 6:
		var x := 2.4 + (k / 2) * 0.68
		var z := -0.4 + (k % 2) * 0.75
		_barrel(m, Vector3(x, floor_y, z), Vector3.UP, 0.3, 0.85)
	for z: float in [-1.15, -0.35, 0.45]:
		_barrel(m, Vector3(1.7, floor_y + 0.3, z), Vector3(0.0, 0.0, 1.0), 0.29, 0.8)
	# Sacks heaped at the stern of the hold.
	m.color = CANVAS_C * 0.85
	m.finish = CANVAS
	var sacks := [Vector3(-3.75, 0.0, -0.6), Vector3(-3.7, 0.0, 0.1), Vector3(-3.8, 0.0, 0.75), Vector3(-3.7, 0.3, -0.25), Vector3(-3.75, 0.3, 0.45)]
	for i in sacks.size():
		var p: Vector3 = sacks[i] + Vector3(0.0, floor_y + 0.16, 0.0)
		var turn := 0.3 * sin(i * 2.3)
		var b := Basis(Vector3.UP, turn)
		m.box(p, b.x * 0.62, b.y * 0.32, b.z * 0.5)
	# The canvas over the middle: a ridge from stern to bow and two sagging
	# slopes tied down at the gunwales, with lumps where the cargo is.
	var x0 := -3.4
	var x1 := 1.3
	var ridge := 1.75
	var eave: float = h.sheer + 0.02
	var half: float = h.beam * 0.5 - h.flare * 0.5
	m.color = CANVAS_C
	m.finish = CANVAS
	var nx := 6
	var nk := 2
	for side: float in [1.0, -1.0]:
		for i in nx:
			for k in nk:
				var pts: Array[Vector3] = []
				for c: Vector2 in [Vector2(i, k), Vector2(i + 1, k), Vector2(i + 1, k + 1), Vector2(i, k + 1)]:
					var x := lerpf(x0, x1, c.x / nx)
					var f := c.y / nk
					var y := lerpf(ridge, eave, f) - 0.12 * sin(PI * f) + 0.08 * sin(x * 2.3) * sin(PI * f)
					pts.append(Vector3(x, y, side * half * f))
				m.quad(pts[0], pts[1], pts[2], pts[3], Vector3(0.0, 1.0, side * 0.6), Vector3.RIGHT)
	for ex: float in [x0, x1]:
		for side: float in [1.0, -1.0]:
			var a := Vector3(ex, ridge, 0.0)
			var b := Vector3(ex, lerpf(ridge, eave, 0.5) - 0.12, side * half * 0.5)
			var c := Vector3(ex, eave, side * half)
			var d := Vector3(ex, eave, 0.0)
			m.quad(a, b, c, d, Vector3(signf(ex - (x0 + x1) * 0.5), 0.0, 0.0), Vector3(0.0, 0.0, 1.0))
	m.color = OLD
	m.finish = WOOD
	m.rod(Vector3(x0 - 0.15, ridge + 0.03, 0.0), Vector3(x1 + 0.15, ridge + 0.03, 0.0), 0.045, 0.045, 5)
	# Ties over the canvas.
	m.color = ROPE_C
	m.finish = ROPE
	for i in range(1, nx):
		var x := lerpf(x0, x1, float(i) / nx)
		m.beam(Vector3(x, eave, -half), Vector3(x, ridge + 0.02, 0.0), 0.02, 0.02)
		m.beam(Vector3(x, ridge + 0.02, 0.0), Vector3(x, eave, half), 0.02, 0.02)
	# A short towing mast with its line, a steering oar at the stern.
	m.color = OLD
	m.finish = WOOD
	m.rod(Vector3(3.6, floor_y, 1.0), Vector3(3.6, 4.6, 1.0), 0.09, 0.06, 6)
	m.color = ROPE_C
	m.finish = ROPE
	m.rod(Vector3(3.6, 4.5, 1.0), Vector3(1.4, 0.8, 1.45), 0.012, 0.012, 3)
	m.color = DARK
	m.finish = WOOD
	m.rod(Vector3(-4.2, 1.35, 0.0), Vector3(-6.0, -0.2, 0.0), 0.05, 0.05, 5)
	m.box(Vector3(-5.85, -0.05, 0.0), Vector3(0.9, -0.5, 0.0), Vector3(0.0, 0.0, 0.05), Vector3(0.15, 0.2, 0.0).cross(Vector3(0, 0, 1)).normalized() * 0.32)
	m.box(Vector3(-4.6, 0.9, 0.0), Vector3(0.12, 0.0, 0.0), Vector3(0.0, 0.5, 0.0), Vector3(0.0, 0.0, 0.12))


static func _cog(m: Mesher, c: Mesher, h: Dictionary, far: bool) -> void:
	var red := Color(0.5, 0.2, 0.13)
	var deck_y := 1.0
	var mast_x := 0.6
	var mast_top := 13.0
	var yard_y := 11.0
	var sail_w := 9.0
	var sail_foot := 4.4
	var top: float = h.sheer
	if far:
		_hull(m, h, 6, 3, false, red, 1)
		# Close the top at the gunwale.
		m.color = INSIDE * 0.7
		var hl: float = h.len * 0.5
		for k in 4:
			var xa := lerpf(-0.95, 0.95, k / 4.0) * hl
			var xb := lerpf(-0.95, 0.95, (k + 1) / 4.0) * hl
			var ya := _hull_point(h, xa / hl, 1.0).y - 0.4
			var yb := _hull_point(h, xb / hl, 1.0).y - 0.4
			var za := _half_width(h, xa, ya)
			var zb := _half_width(h, xb, yb)
			m.quad(Vector3(xa, ya, -za), Vector3(xb, yb, -zb), Vector3(xb, yb, zb), Vector3(xa, ya, za), Vector3.UP)
		m.color = OLD
		m.finish = WOOD
		m.box(Vector3(-4.9, 3.0, 0.0), Vector3(3.4, 0.0, 0.0), Vector3(0.0, 2.2, 0.0), Vector3(0.0, 0.0, 3.6))
		m.box(Vector3(5.8, 3.7, 0.0), Vector3(3.2, 0.0, 0.0), Vector3(0.0, 1.4, 0.0), Vector3(0.0, 0.0, 3.0))
		m.rod(Vector3(mast_x, deck_y, 0.0), Vector3(mast_x, mast_top, 0.0), 0.2, 0.12, 4)
		m.box(Vector3(mast_x, yard_y, 0.0), Vector3(0.16, 0.0, 0.0), Vector3(0.0, 0.16, 0.0), Vector3(0.0, 0.0, 10.0))
		_sail(c, mast_x + 0.25, yard_y - 0.2, sail_foot, sail_w, 2, 2)
		c.flex = -1.0
		c.color = CANVAS_C
		c.finish = CANVAS
		c.box(Vector3(mast_x + 0.15, yard_y - 0.3, 0.0), Vector3(0.4, 0.0, 0.0), Vector3(0.0, 0.4, 0.0), Vector3(0.0, 0.0, 8.6))
		c.flex = 0.0
		_pennant(c, Vector3(mast_x, mast_top + 0.1, 0.0), 3.5, 0.5, 2)
		return
	_hull(m, h, 12, 8, true, red, 2)
	_backbone(m, h, 0.22)
	_wale(m, h, 0.62, 10, 0.08, 0.2)
	_wale(m, h, 0.86, 10, 0.08, 0.2)
	_deck(m, h, deck_y, -0.93, 0.93, 10)
	# Deck beams standing out through the sides, the cog's mark.
	m.color = DARK
	m.finish = WOOD
	for x: float in [-3.0, -1.4, 0.2, 1.8, 3.4]:
		for side: float in [1.0, -1.0]:
			var z: float = _half_width(h, x, deck_y - 0.15) + h.th
			m.box(Vector3(x, deck_y - 0.15, side * (z + 0.12)), Vector3(0.24, 0.0, 0.0), Vector3(0.0, 0.24, 0.0), Vector3(0.0, 0.0, 0.42))
	# The aft castle: a closed house on the stern, a deck on top with a
	# crenellated breastwork; the fore castle on posts over the bow.
	var aft := [-6.6, -3.5]
	var aft_top := 4.0
	var wa: float = _half_width(h, aft[0] + 0.3, top) + h.th + 0.04
	var wb: float = _half_width(h, aft[1], top) + h.th + 0.04
	m.color = OLD
	m.finish = BOARDS + 0.22
	_tapered(m, Vector3(aft[0], top - 0.1, 0.0), Vector3(aft[1], top - 0.1, 0.0), wa, wb, aft_top - top + 0.1)
	_breastwork(m, aft[0], aft[1], wa + 0.05, wb + 0.05, aft_top, red)
	m.color = DARK
	m.finish = WOOD
	m.box(Vector3(aft[1] + 0.02, deck_y + 0.9, 0.0), Vector3(0.04, 0.0, 0.0), Vector3(0.0, 1.8, 0.0), Vector3(0.0, 0.0, 0.9))
	var fore := [4.0, 7.7]
	var fore_low := 3.3
	var fore_top := 3.75
	var fa := _half_width(h, fore[0], top) + 0.15
	var fb := 0.9
	m.color = OLD
	m.finish = BOARDS + 0.22
	_tapered(m, Vector3(fore[0], fore_low, 0.0), Vector3(fore[1], fore_low, 0.0), fa, fb, fore_top - fore_low)
	_breastwork(m, fore[0], fore[1], fa + 0.05, fb + 0.05, fore_top, red)
	m.color = DARK
	m.finish = WOOD
	for x: float in [4.1, 5.6]:
		var zz := _half_width(h, x, top) - 0.1
		for side: float in [1.0, -1.0]:
			m.box(Vector3(x, (deck_y + fore_low) * 0.5, side * zz), Vector3(0.2, 0.0, 0.0), Vector3(0.0, fore_low - deck_y, 0.0), Vector3(0.0, 0.0, 0.2))
	# Mast, fighting top, yard, bowsprit, rudder and tiller.
	m.color = OLD * 1.1
	m.finish = WOOD
	m.rod(Vector3(mast_x, deck_y - 0.2, 0.0), Vector3(mast_x, mast_top, 0.0), 0.2, 0.12, 8)
	m.color = OLD
	m.rod(Vector3(mast_x, yard_y + 0.55, 0.0), Vector3(mast_x, yard_y + 1.25, 0.0), 0.62, 0.7, 8, true)
	m.color = DARK
	m.rod(Vector3(mast_x + 0.18, yard_y, 0.0), Vector3(mast_x + 0.18, yard_y, 5.0), 0.12, 0.06, 6)
	m.rod(Vector3(mast_x + 0.18, yard_y, 0.0), Vector3(mast_x + 0.18, yard_y, -5.0), 0.12, 0.06, 6)
	m.rod(Vector3(6.6, fore_top - 0.2, 0.0), Vector3(9.6, 5.0, 0.0), 0.14, 0.08, 6)
	var stern := _hull_point(h, -1.0, 0.5)
	m.box(Vector3(stern.x - 0.55, -0.1, 0.0), Vector3(1.0, 0.0, 0.0), Vector3(0.0, 3.2, 0.0), Vector3(0.0, 0.0, 0.16))
	m.box(Vector3(stern.x - 0.2, aft_top - 1.1, 0.0), Vector3(2.0, 0.0, 0.0), Vector3(0.0, 0.14, 0.0), Vector3(0.0, 0.0, 0.14))
	# A hatch, two barrels and a lantern on the stern castle.
	m.color = DARK
	m.box(Vector3(-1.5, deck_y + 0.15, 0.0), Vector3(1.6, 0.0, 0.0), Vector3(0.0, 0.3, 0.0), Vector3(0.0, 0.0, 1.4))
	_barrel(m, Vector3(2.4, deck_y, 0.9), Vector3.UP, 0.3, 0.85)
	_barrel(m, Vector3(2.5, deck_y, 0.2), Vector3.UP, 0.3, 0.85)
	m.color = IRON_C
	m.finish = IRON
	m.box(Vector3(aft[0] + 0.1, aft_top + 1.4, 0.0), Vector3(0.05, 0.0, 0.0), Vector3(0.0, 0.8, 0.0), Vector3(0.0, 0.0, 0.05))
	m.color = Color(1.0, 0.8, 0.5)
	m.finish = LAMP
	m.box(Vector3(aft[0] + 0.1, aft_top + 1.95, 0.0), Vector3(0.22, 0.0, 0.0), Vector3(0.0, 0.3, 0.0), Vector3(0.0, 0.0, 0.22))
	# Sail (set) and its furled roll, rigging, pennant: the cloth mesh.
	_sail(c, mast_x + 0.3, yard_y - 0.15, sail_foot, sail_w, 8, 6)
	c.flex = -1.0
	c.color = CANVAS_C
	c.finish = CANVAS
	c.rod(Vector3(mast_x + 0.3, yard_y - 0.32, -4.4), Vector3(mast_x + 0.3, yard_y - 0.32, 4.4), 0.24, 0.24, 6)
	c.color = ROPE_C
	c.finish = ROPE
	for z: float in [-3.0, -1.0, 1.0, 3.0]:
		c.rod(Vector3(mast_x + 0.3, yard_y + 0.05, z), Vector3(mast_x + 0.3, yard_y - 0.58, z + 0.05), 0.03, 0.03, 4)
	c.flex = 0.0
	c.color = ROPE_C * 0.7
	c.finish = ROPE
	var head := Vector3(mast_x, yard_y + 1.6, 0.0)
	for x: float in [-0.6, -1.5, -2.4]:
		for side: float in [1.0, -1.0]:
			var foot := Vector3(x, top + 0.1, side * (_half_width(h, x, top) + h.th + 0.1))
			c.beam(head + Vector3(0.0, 0.0, side * 0.2), foot, 0.035, 0.035)
	c.beam(Vector3(mast_x, mast_top - 0.4, 0.0), Vector3(9.4, 5.0, 0.0), 0.04, 0.04)
	for side: float in [1.0, -1.0]:
		var yard_end := Vector3(mast_x + 0.18, yard_y, side * 4.9)
		c.beam(Vector3(mast_x, mast_top - 0.2, 0.0), yard_end, 0.025, 0.025)
		c.beam(yard_end, Vector3(aft[1] - 0.3, aft_top + 0.9, side * (wb - 0.1)), 0.025, 0.025)
		c.beam(Vector3(mast_x + 0.3, sail_foot, side * sail_w * 0.5), Vector3(-1.8, top + 0.2, side * (_half_width(h, -1.8, top) + 0.1)), 0.025, 0.025)
	c.beam(Vector3(mast_x - 0.25, mast_top - 0.3, 0.0), Vector3(mast_x - 0.25, deck_y, 0.0), 0.03, 0.03)
	_pennant(c, Vector3(mast_x, mast_top + 0.05, 0.0), 3.5, 0.5, 8)


## A block on a hull with square sides, narrower at one end: from `a` to `b`
## (feet on its middle line), half-widths wa and wb, `high` tall.
static func _tapered(m: Mesher, a: Vector3, b: Vector3, wa: float, wb: float, high: float) -> void:
	var up := Vector3(0.0, high, 0.0)
	var low := [a + Vector3(0, 0, -wa), b + Vector3(0, 0, -wb), b + Vector3(0, 0, wb), a + Vector3(0, 0, wa)]
	var hi := [low[0] + up, low[1] + up, low[2] + up, low[3] + up]
	var mid := (a + b) * 0.5 + up * 0.5
	m.quad(hi[0], hi[1], hi[2], hi[3], Vector3.UP, Vector3.RIGHT)
	m.quad(low[0], low[1], low[2], low[3], Vector3.DOWN, Vector3.RIGHT)
	for k in 4:
		var j := (k + 1) % 4
		var face: Vector3 = (low[k] + low[j]) * 0.5 + up * 0.5 - mid
		m.quad(low[k], low[j], hi[j], hi[k], face)


## A castle's breastwork: a rail round the edge of a deck at `y`, merlons
## and gaps painted alternately.
static func _breastwork(m: Mesher, x0: float, x1: float, w0: float, w1: float, y: float, paint: Color) -> void:
	var corners := [Vector3(x0, y, -w0), Vector3(x1, y, -w1), Vector3(x1, y, w1), Vector3(x0, y, w0)]
	for k in 4:
		var a: Vector3 = corners[k]
		var b: Vector3 = corners[(k + 1) % 4]
		var length := a.distance_to(b)
		var n := maxi(2, int(length / 0.7))
		m.color = OLD
		m.finish = BOARDS + 0.2
		m.beam(a + Vector3(0, 0.25, 0), b + Vector3(0, 0.25, 0), 0.1, 0.5)
		m.color = paint
		m.finish = PAINT
		for i in n:
			if i % 2 == 1:
				continue
			var p := a.lerp(b, (i + 0.5) / n)
			var d := (b - a) / n
			m.beam(p - d * 0.5 + Vector3(0, 0.75, 0), p + d * 0.5 + Vector3(0, 0.75, 0), 0.12, 0.5)


## A square sail hung from the yard at `top`, its foot at `foot`, `width`
## wide, across the boat at `x`; `nu` by `nv` pieces. Second state only.
static func _sail(c: Mesher, x: float, top: float, foot: float, width: float, nu: int, nv: int) -> void:
	c.color = SAIL_C
	c.finish = STRIPES + 0.09
	var drop := top - foot
	var pts := []
	for i in nu + 1:
		var row := []
		for j in nv + 1:
			var u := float(i) / nu
			var v := float(j) / nv
			row.append([Vector3(x, top - v * drop, (u - 0.5) * width), Vector2(u * width, v * drop),
					1.0 + pow(sin(PI * u), 0.8) * pow(sin(PI * v * 0.62), 0.8)])
		pts.append(row)
	# One triangle at a time, each corner with its own belly weight.
	for i in nu:
		for j in nv:
			var n := Vector3(1.0, 0.0, 0.0)
			_flex_tri(c, pts[i][j], pts[i + 1][j], pts[i + 1][j + 1], n)
			_flex_tri(c, pts[i][j], pts[i + 1][j + 1], pts[i][j + 1], n)


static func _flex_tri(c: Mesher, a: Array, b: Array, d: Array, n: Vector3) -> void:
	# Mesher.tri sets UV2.x from c.flex once per triangle; a sail needs a
	# weight per corner, so the corners go in one by one.
	var pa: Vector3 = a[0]
	var pb: Vector3 = b[0]
	var pd: Vector3 = d[0]
	var fn := (pd - pa).cross(pb - pa)
	if fn.dot(n) < 0.0:
		var t := b; b = d; d = t
	for q: Array in [a, b, d]:
		c.flex = q[2]
		c._v(q[0], n, q[1])
	c.tris += 1
	c.flex = 0.0


## A pennant at `at`, `length` long, `wide` at the hoist, tapering; it is
## turned to the wind in the shader.
static func _pennant(c: Mesher, at: Vector3, length: float, wide: float, pieces: int) -> void:
	c.color = Color(0.75, 0.12, 0.1)
	c.finish = CANVAS
	c.flex = 3.9
	for k in pieces:
		var u0 := length * k / pieces
		var u1 := length * (k + 1) / pieces
		var w0 := wide * (1.0 - 0.85 * k / pieces)
		var w1 := wide * (1.0 - 0.85 * (k + 1) / pieces)
		var a := at + Vector3(u0, 0.0, 0.0)
		var b := at + Vector3(u1, 0.0, 0.0)
		var a2 := at + Vector3(u0, -w0, 0.0)
		var b2 := at + Vector3(u1, -w1, 0.0)
		var n := Vector3(0.0, 0.0, 1.0)
		c.tri(a, b, b2, n, n, n, Vector2(u0, 0.0), Vector2(u1, 0.0), Vector2(u1, -w1), n)
		c.tri(a, b2, a2, n, n, n, Vector2(u0, 0.0), Vector2(u1, -w1), Vector2(u0, -w0), n)
	c.flex = 0.0


static func _smack(m: Mesher, c: Mesher, h: Dictionary, far: bool) -> void:
	var blue := Color(0.2, 0.25, 0.32)
	var mast_x := 1.6
	var mast_top := 7.6
	var top: float = h.sheer
	if far:
		_hull(m, h, 4, 2, false, blue, 1)
		m.color = INSIDE * 0.7
		m.quad(Vector3(-3.4, 0.35, -1.0), Vector3(3.4, 0.35, -1.0), Vector3(3.4, 0.35, 1.0), Vector3(-3.4, 0.35, 1.0), Vector3.UP)
		m.color = OLD
		m.finish = WOOD
		m.rod(Vector3(mast_x, 0.0, 0.0), Vector3(mast_x, mast_top, 0.0), 0.12, 0.08, 4)
		c.color = NET_C
		c.finish = NET
		c.flex = -1.0
		c.quad(Vector3(mast_x - 0.1, mast_top - 0.3, 0.0), Vector3(-3.3, 1.2, 0.0), Vector3(-3.3, 0.6, 0.0), Vector3(mast_x - 0.1, 0.9, 0.0), Vector3(0, 0, 1))
		c.flex = 0.0
		return
	_hull(m, h, 10, 5, true, blue, 1)
	_backbone(m, h, 0.1)
	_wale(m, h, 0.8, 8, 0.05, 0.12)
	m.color = INSIDE
	m.finish = BOARDS + 0.18
	var fy := -0.35
	var w := _half_width(h, 0.0, fy) * 1.9
	m.box(Vector3(-0.3, fy, 0.0), Vector3(4.6, 0.0, 0.0), Vector3(0.0, 0.03, 0.0), Vector3(0.0, 0.0, w))
	m.finish = WOOD
	for x: float in [-1.0, mast_x + 0.25]:
		m.box(Vector3(x, 0.3, 0.0), Vector3(0.25, 0.0, 0.0), Vector3(0.0, 0.05, 0.0), Vector3(0.0, 0.0, _half_width(h, x, 0.3) * 2.0))
	# Fish hold hatch, tiller and rudder.
	m.color = DARK
	m.box(Vector3(-2.2, 0.1, 0.0), Vector3(1.0, 0.0, 0.0), Vector3(0.0, 0.3, 0.0), Vector3(0.0, 0.0, 1.0))
	var stern := _hull_point(h, -1.0, 0.5)
	m.box(Vector3(stern.x - 0.25, -0.15, 0.0), Vector3(0.5, 0.0, 0.0), Vector3(0.0, 1.4, 0.0), Vector3(0.0, 0.0, 0.08))
	m.beam(Vector3(stern.x - 0.2, top + 0.35, 0.0), Vector3(stern.x + 1.3, top + 0.15, 0.0), 0.07, 0.07)
	# Mast, the yard lowered along the boat with the sail furled on it.
	m.color = OLD * 1.1
	m.rod(Vector3(mast_x, fy, 0.0), Vector3(mast_x, mast_top, 0.0), 0.12, 0.08, 6)
	m.color = DARK
	m.rod(Vector3(-3.2, 0.75, 0.55), Vector3(3.3, 0.7, 0.45), 0.07, 0.05, 5)
	m.color = CANVAS_C * 0.92
	m.finish = CANVAS
	m.rod(Vector3(-2.9, 0.88, 0.55), Vector3(2.9, 0.84, 0.45), 0.16, 0.14, 6)
	# Oars along the side.
	m.color = OLD * 1.15
	m.finish = WOOD
	m.rod(Vector3(-2.8, 0.55, -0.7), Vector3(2.2, 0.55, -0.65), 0.03, 0.025, 5)
	# Second state: the net heaped in the stern instead of hung up.
	m.flex = 1.5
	m.color = NET_C
	m.finish = NET
	m.box(Vector3(-1.0, 0.05, 0.0), Vector3(1.6, 0.0, 0.0), Vector3(0.0, 0.5, 0.0), Vector3(0.0, 0.0, 1.5))
	m.box(Vector3(-0.6, 0.35, 0.1), Basis(Vector3.UP, 0.4) * Vector3(1.1, 0.0, 0.0), Vector3(0.0, 0.35, 0.0), Basis(Vector3.UP, 0.4) * Vector3(0.0, 0.0, 1.0))
	m.flex = 0.0
	# Shrouds and a forestay; the net hung from the masthead to the stern to
	# dry (first state), sagging.
	c.color = ROPE_C * 0.7
	c.finish = ROPE
	var head := Vector3(mast_x, mast_top - 0.3, 0.0)
	for side: float in [1.0, -1.0]:
		c.beam(head, Vector3(mast_x - 0.6, top + 0.08, side * (_half_width(h, mast_x - 0.6, top) + 0.06)), 0.025, 0.025)
	c.beam(head, _hull_point(h, 1.0, 1.0), 0.025, 0.025)
	c.flex = -1.0
	c.beam(head, Vector3(-3.6, top + 0.6, 0.0), 0.02, 0.02)
	c.color = NET_C
	c.finish = NET
	var nu := 6
	var nv := 2
	for i in nu:
		for j in nv:
			var cs := []
			for q: Vector2 in [Vector2(i, j), Vector2(i + 1, j), Vector2(i + 1, j + 1), Vector2(i, j + 1)]:
				var u := q.x / nu
				var v := q.y / nv
				var at_top := head.lerp(Vector3(-3.6, top + 0.6, 0.0), u)
				var depth := lerpf(2.2, 0.5, u) * v
				var p := at_top + Vector3(0.0, -depth, 0.15 * sin(PI * u) * v)
				cs.append([p, Vector2(u * 6.0, v * 2.2), -1.0])
			_flex_tri(c, cs[0], cs[1], cs[2], Vector3(0, 0, 1))
			_flex_tri(c, cs[0], cs[2], cs[3], Vector3(0, 0, 1))
	c.flex = 0.0


# --- Placing boats --------------------------------------------------------------

## A boat of `kind` with its waterline middle at `xf.origin` (y = the water
## level; the bow along xf's X). `alt` picks the second state (oars across,
## sail set, net heaped). Moored by the painter (rowing boats), it swings
## round where that is tied, PAINTER ahead of its middle. `afloat` false: it
## stands still (hauled out).
func boat(kind: int, xf: Transform3D, tint := Color.WHITE, alt := false, moored := false, afloat := true) -> void:
	if not _boats.has(kind):
		_boats[kind] = PackedFloat32Array()
	var f: PackedFloat32Array = _boats[kind]
	var b := xf.basis
	var o := xf.origin
	var custom := Color(-2.0 if alt else -1.0, BOB[kind] if afloat else 0.0, rng.randf(), PAINTER if moored and kind == ROWING else 0.0)
	f.append_array(PackedFloat32Array([b.x.x, b.y.x, b.z.x, o.x, b.x.y, b.y.y, b.z.y, o.y, b.x.z, b.y.z, b.z.z, o.z,
			tint.r, tint.g, tint.b, 1.0, custom.r, custom.g, custom.b, custom.a]))
	_boats[kind] = f
	var h: Dictionary = HULLS[kind]
	if kind == COG or kind == BARGE or kind == SMACK or not afloat:
		var depth: float = h.sheer - h.keel
		solids.append(xf * Transform3D(Basis().scaled(Vector3(h.len * 0.92, depth, h.beam * 0.95)), Vector3(0.0, (h.sheer + h.keel) * 0.5, 0.0)))
	if kind == COG:
		solids.append(xf * Transform3D(Basis().scaled(Vector3(3.2, 3.2, 4.0)), Vector3(-5.0, 2.6, 0.0)))
		solids.append(xf * Transform3D(Basis().scaled(Vector3(3.8, 1.6, 2.8)), Vector3(5.8, 3.9, 0.0)))
		solids.append(xf * Transform3D(Basis().scaled(Vector3(0.4, 12.0, 0.4)), Vector3(0.6, 7.0, 0.0)))
		solids.append(xf * Transform3D(Basis().scaled(Vector3(1.4, 0.7, 1.4)), Vector3(0.6, 11.9, 0.0)))
	if kind == SMACK:
		solids.append(xf * Transform3D(Basis().scaled(Vector3(0.25, 7.6, 0.25)), Vector3(1.6, 3.8, 0.0)))


## Where a moored rowing boat goes so that its painter reaches `ring`
## (a point at the jetty's edge) with the boat lying along `out`.
static func moored_at(ring: Vector3, out: Vector3, water_level: float) -> Transform3D:
	var x := -Vector3(out.x, 0.0, out.z).normalized()
	var b := Basis(x, Vector3.UP, x.cross(Vector3.UP))
	var o := Vector3(ring.x, water_level, ring.z) - x * PAINTER
	return Transform3D(b, o)


# --- Waterside works --------------------------------------------------------------

## Custom data for a piece of the works: its finish, and the water it stands in.
func _c(fin: float, wet := true) -> Color:
	return Color(fin, 0.0, water_y, 1.0 if wet else 0.0)


func _shade(c: Color, by := 0.1) -> Color:
	var k := 1.0 + rng.randf_range(-by, by)
	return Color(c.r * k, c.g * k, c.b * k)


func _solid(at: Transform3D, center: Vector3, size: Vector3) -> void:
	solids.append(at * Transform3D(Basis().scaled(size), center))


## A pile or post: an upright cylinder in `at` from y0 to y1.
func _pile(s, at: Transform3D, p: Vector3, y0: float, y1: float, r: float, col: Color, fin := WOOD) -> void:
	var b := at.basis
	s.cyl(at * Vector3(p.x, (y0 + y1) * 0.5, p.z), b.x * r * 2.0, b.y * (y1 - y0), b.z * r * 2.0, col, _c(fin))


## A box in `at` from corner `lo` to corner `hi`.
func _bx(s, at: Transform3D, lo: Vector3, hi: Vector3, col: Color, fin := WOOD, wet := true) -> void:
	var b := at.basis
	var size := hi - lo
	s.box(at * ((lo + hi) * 0.5), b.x * size.x, b.y * size.y, b.z * size.z, col, _c(fin, wet))


## A beam in world space from `a` to `b`.
func _beam(s, a: Vector3, b: Vector3, w: float, h: float, col: Color, fin := WOOD, up := Vector3.UP) -> void:
	var ax := b - a
	var side := ax.cross(up)
	if side.length_squared() < 1e-8:
		side = ax.cross(Vector3.RIGHT)
	side = side.normalized()
	var upv := side.cross(ax).normalized()
	s.box((a + b) * 0.5, ax, upv * h, side * w, col, _c(fin))


## An iron mooring ring on a face at `p` that looks along `n`.
func ring(p: Vector3, n: Vector3, r := 0.08) -> void:
	var u := n.cross(Vector3.UP)
	if u.length_squared() < 0.01:
		u = n.cross(Vector3.RIGHT)
	u = u.normalized()
	var v := n.cross(u).normalized()
	small.box(p + v * r * 0.9, u * 0.07, v * 0.05, n * 0.02, IRON_C, _c(IRON, false))
	var c := p - v * r * 0.2 + n * 0.03
	for k in 6:
		var a := TAU * k / 6.0
		var a2 := TAU * (k + 1) / 6.0
		var p0 := c + (u * cos(a) + v * sin(a)) * r
		var p1 := c + (u * cos(a2) + v * sin(a2)) * r
		small.box((p0 + p1) * 0.5, p1 - p0, n.cross(p1 - p0).normalized() * 0.022, n * 0.022, IRON_C, _c(IRON, false))


## A jetty from the quay out over the water: `at` on the quay edge at deck
## level, its +Z out over the water; `bays` of 2 m, `width` wide. Piles in
## pairs, head beams, three stringers, a deck of boards across, braces, a
## mooring post with a ring at every other pile, a ladder at the end.
## Returns the rings' places (for painters).
func jetty(at: Transform3D, bays: int, width := 2.4, bed := -2.6) -> Array[Vector3]:
	var rings: Array[Vector3] = []
	var hw := width * 0.5
	var px := hw - 0.15
	var length := bays * 2.0
	var wood := OLD
	for k in range(1, bays + 1):
		var z := k * 2.0 - 0.15
		for side: float in [-1.0, 1.0]:
			var post := k % 2 == 0 or k == bays
			var top := 0.95 if post else -0.46
			_pile(big, at, Vector3(side * px, 0.0, z), bed, top, 0.13, _shade(wood * 0.9))
			if post:
				_pile(small, at, Vector3(side * px, 0.0, z), top, top + 0.06, 0.15, DARK)
				var rp := at * Vector3(side * (px + 0.14), 0.35, z)
				ring(rp, at.basis * Vector3(side, 0.0, 0.0))
				rings.append(rp)
		_bx(big, at, Vector3(-hw - 0.15, -0.46, z - 0.11), Vector3(hw + 0.15, -0.26, z + 0.11), _shade(DARK * 1.2))
		# Cross braces between the pair, above the water.
		var lo_y := water_y + 0.1
		_beam(big, at * Vector3(-px, -0.5, z), at * Vector3(px, lo_y, z), 0.1, 0.12, _shade(wood * 0.85))
		_beam(big, at * Vector3(px, -0.5, z), at * Vector3(-px, lo_y, z), 0.1, 0.12, _shade(wood * 0.85))
	# Stringers, the deck in bays (boards across), side braces.
	for x: float in [-hw + 0.12, 0.0, hw - 0.12]:
		_bx(big, at, Vector3(x - 0.08, -0.26, 0.0), Vector3(x + 0.08, -0.06, length), _shade(DARK * 1.3))
	for k in bays:
		var c := _shade(OLD * 1.1, 0.08)
		_bx(big, at, Vector3(-hw, -0.06, k * 2.0 + 0.005), Vector3(hw, 0.0, k * 2.0 + 1.995), c, BOARDS + 0.24)
		if k % 2 == 1:
			for side: float in [-1.0, 1.0]:
				_beam(big, at * Vector3(side * (px + 0.1), -0.5, k * 2.0 - 0.15), at * Vector3(side * (px + 0.1), water_y + 0.1, k * 2.0 + 1.85), 0.08, 0.1, _shade(wood * 0.85))
	# A ladder down to the water at the end, a lantern post.
	var lz := length + 0.05
	for x: float in [0.15, 0.6]:
		_bx(big, at, Vector3(x - 0.03, water_y - 0.8, lz), Vector3(x + 0.03, 0.4, lz + 0.06), DARK)
	var y := -0.25
	while y > water_y - 0.7:
		_bx(small, at, Vector3(0.12, y - 0.02, lz + 0.01), Vector3(0.63, y + 0.02, lz + 0.05), DARK)
		y -= 0.3
	_bx(small, at, Vector3(-px - 0.02, 0.95, length - 0.17), Vector3(-px + 0.02, 1.7, length - 0.13), IRON_C, IRON, false)
	_bx(small, at, Vector3(-px - 0.1, 1.7, length - 0.25), Vector3(-px + 0.1, 1.95, length - 0.05), Color(1.0, 0.8, 0.5), LAMP, false)
	_solid(at, Vector3(0.0, -0.25, length * 0.5), Vector3(width + 0.3, 0.5, length))
	for k in range(1, bays + 1):
		for side: float in [-1.0, 1.0]:
			var top := 0.95 if (k % 2 == 0 or k == bays) else -0.46
			_solid(at, Vector3(side * px, (bed + top) * 0.5, k * 2.0 - 0.15), Vector3(0.26, top - bed, 0.26))
	return rings


## A timber quay edge `length` long along `at`'s +X, the water to its +Z,
## the quay's top at `at`'s y: piles every 1.5 m, horizontal boards behind
## them, two walings and a cap, fenders hung on it, rings on the cap.
func quay_edge(at: Transform3D, length: float, bed := -2.6, fenders := true) -> void:
	var x := 0.0
	var k := 0
	while x <= length + 0.01:
		_pile(big, at, Vector3(x, 0.0, 0.16), bed, -0.05, 0.15, _shade(OLD * 0.85))
		if fenders and k % 2 == 1 and x < length - 0.5:
			_bx(big, at, Vector3(x + 0.65, water_y - 0.25, 0.32), Vector3(x + 0.85, -0.12, 0.46), _shade(DARK * 1.1))
		if fenders and k % 4 == 3 and x < length - 0.5:
			# A rope fender hung on a short line.
			var p := at * Vector3(x + 0.35, -0.42, 0.42)
			small.cyl(p, at.basis.x * 0.28, at.basis.y * 0.5, at.basis.z * 0.28, ROPE_C * 0.8, _c(ROPE))
			_beam(small, p + at.basis.y * 0.25, at * Vector3(x + 0.35, 0.0, 0.2), 0.02, 0.02, ROPE_C, ROPE)
		if k % 3 == 1 and x < length - 0.8:
			ring(at * Vector3(x + 0.75, -0.08, 0.36), at.basis.z)
		x += 1.5
		k += 1
	_bx(big, at, Vector3(0.0, bed, -0.02), Vector3(length, 0.0, 0.04), _shade(OLD * 0.8), BOARDS + 0.3)
	for y: float in [-0.3, water_y + 0.05]:
		_bx(big, at, Vector3(-0.1, y - 0.1, 0.3), Vector3(length + 0.1, y + 0.1, 0.36), _shade(DARK * 1.2))
	_bx(big, at, Vector3(-0.1, -0.12, -0.05), Vector3(length + 0.1, 0.02, 0.4), _shade(OLD), WOOD)
	_solid(at, Vector3(length * 0.5, (bed + 0.02) * 0.5, 0.18), Vector3(length + 0.2, 0.02 - bed, 0.46))


## A bollard on the quay at `at`: a stout post with an iron cap.
func bollard(at: Transform3D, stone := false) -> void:
	var col := _shade(STONE_C) if stone else _shade(DARK * 1.2)
	_pile(big, at, Vector3.ZERO, 0.0, 0.62, 0.2, col, STONE if stone else WOOD)
	_pile(small, at, Vector3.ZERO, 0.5, 0.58, 0.215, IRON_C, IRON)
	_pile(small, at, Vector3.ZERO, 0.62, 0.68, 0.24, col, STONE if stone else WOOD)


## A slipway from the quay edge (`at`, +Z down the slope into the water):
## a stone bed, two rails on sleepers, `length` long, dropping `drop`; a
## winch on the quay behind it. With `kind` >= 0, that boat hauled out bow
## first on rollers, propped up by shores.
func slipway(at: Transform3D, length := 9.0, drop := 1.5, kind := ROWING) -> void:
	var slope := atan2(drop, length)
	var down := at * Transform3D(Basis(Vector3.RIGHT, slope), Vector3.ZERO)
	var run := length / cos(slope)
	# Bed, rails, sleepers: flat on the quay for 3 m, then down the slope.
	_bx(big, down, Vector3(-1.4, -0.45, 0.0), Vector3(1.4, -0.05, run), _shade(STONE_C * 0.9), STONE)
	_solid(down, Vector3(0.0, -0.25, run * 0.5), Vector3(2.8, 0.5, run))
	for x: float in [-0.6, 0.6]:
		_bx(big, down, Vector3(x - 0.09, -0.05, 0.0), Vector3(x + 0.09, 0.1, run), _shade(DARK))
		_bx(big, at, Vector3(x - 0.09, 0.0, -6.5), Vector3(x + 0.09, 0.1, 0.0), _shade(DARK))
	var z := 0.4
	while z < run:
		_bx(big, down, Vector3(-1.0, -0.07, z - 0.1), Vector3(1.0, -0.02, z + 0.1), _shade(OLD * 0.8))
		z += 0.9
	# Winch: two posts, a drum, four bars; its rope down the slip.
	var wa := at * Transform3D(Basis(), Vector3(0.0, 0.0, -8.0))
	for x: float in [-0.75, 0.75]:
		_bx(big, wa, Vector3(x - 0.1, 0.0, -0.1), Vector3(x + 0.1, 1.0, 0.1), _shade(DARK))
		_bx(big, wa, Vector3(x - 0.08, 0.0, -0.6), Vector3(x + 0.08, 0.12, 0.6), _shade(DARK))
	big.cyl(wa * Vector3(0.0, 0.8, 0.0), wa.basis.y * 0.32, wa.basis.x * 1.4, wa.basis.z * 0.32, _shade(OLD), _c(WOOD, false))
	for k in 2:
		var a := k * PI * 0.5 + 0.4
		var d := Vector3(0.0, sin(a), cos(a))
		_beam(small, wa * (Vector3(0.82, 0.8, 0.0) - d * 0.7), wa * (Vector3(0.82, 0.8, 0.0) + d * 0.7), 0.05, 0.05, _shade(OLD * 1.1))
	_solid(wa, Vector3(0.0, 0.5, 0.0), Vector3(1.7, 1.0, 1.2))
	if kind < 0:
		return
	var h: Dictionary = HULLS[kind]
	# The boat up on the flat head of the slip, bow toward the winch.
	var mid: float = -0.6 - h.len * 0.5
	var lift: float = 0.28 - h.keel
	for r in 3:
		var rz: float = mid + (r - 1) * h.len * 0.3
		down_cyl(at, Vector3(0.0, 0.16, rz), 1.5, 0.12)
	_beam(small, at * Vector3(0.0, 0.85, -8.0), at * Vector3(0.0, 0.3, mid - h.len * 0.5), 0.02, 0.02, ROPE_C, ROPE)
	var xf := at * Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(0.0, lift, mid))
	boat(kind, xf, Color(0.95, 0.95, 0.92), false, false, false)
	for side: float in [-1.0, 1.0]:
		for dz: float in [-0.8, 0.8]:
			var hull_side := at * Vector3(side * (h.beam * 0.45), lift + (h.keel + h.sheer) * 0.3, mid + dz)
			_beam(small, at * Vector3(side * 1.0, 0.0, mid + dz * 1.2), hull_side, 0.07, 0.07, _shade(OLD * 0.9))


## A roller lying across a slope frame.
func down_cyl(frame: Transform3D, p: Vector3, length: float, d: float) -> void:
	small.cyl(frame * p, frame.basis.y * d, frame.basis.x * length, frame.basis.z * d, _shade(OLD), _c(WOOD, false))


## A rack of fish drying: two A-frames 3 m apart, three poles, fish hung in
## pairs by the tail.
func fish_rack(at: Transform3D) -> void:
	var wood := _shade(OLD * 0.95)
	for x: float in [0.0, 3.0]:
		for side: float in [-1.0, 1.0]:
			_beam(big, at * Vector3(x, 0.0, side * 0.55), at * Vector3(x, 2.15, side * 0.05), 0.08, 0.08, wood, WOOD, Vector3.RIGHT)
		_bx(big, at, Vector3(x - 0.04, 0.55, -0.45), Vector3(x + 0.04, 0.62, 0.45), wood)
	for y: float in [1.1, 1.55, 2.0]:
		var zz := (2.15 - y) / 2.15 * 0.5
		for side: float in [-1.0, 1.0]:
			if y > 1.9 and side > 0.0:
				continue
			var z := side * zz if y < 1.9 else 0.0
			big.cyl(at * Vector3(1.5, y, z), at.basis.y * 0.06, at.basis.x * -3.3, at.basis.z * 0.06, wood, _c(WOOD, false))
			var fx := 0.15
			while fx < 2.9:
				if rng.randf() < 0.85:
					var col := _shade(Color(0.66, 0.62, 0.54), 0.15)
					var tilt := rng.randf_range(-0.12, 0.12)
					var b := at.basis * Basis(Vector3.RIGHT, tilt)
					for k in 2:
						var off := 0.035 if k == 0 else -0.035
						small.box(at * Vector3(fx, y - 0.18, z + off), b.x * 0.09, b.y * 0.3, b.z * 0.03, col, _c(FISH, false))
				fx += 0.14
	_solid(at, Vector3(1.5, 0.0, 0.0), Vector3(3.2, 2.15, 1.2))


## A net-mending frame: two posts, a bar, a net hung from it to dry or be
## mended, a stool and a heap of net at its foot.
func net_frame(at: Transform3D, width := 3.0) -> void:
	var wood := _shade(OLD)
	for x: float in [0.0, width]:
		_bx(big, at, Vector3(x - 0.06, 0.0, -0.06), Vector3(x + 0.06, 2.4, 0.06), wood)
		_beam(big, at * Vector3(x, 0.0, -0.7), at * Vector3(x, 1.2, -0.05), 0.06, 0.06, wood, WOOD, Vector3.RIGHT)
	_bx(big, at, Vector3(-0.15, 2.3, -0.05), Vector3(width + 0.15, 2.4, 0.05), wood)
	net_panel(at * Transform3D(Basis(), Vector3(width * 0.5, 2.32, 0.0)), Vector2(width - 0.2, 1.9), _shade(NET_C, 0.15))
	small.box(at * Vector3(width * 0.6, 0.22, 0.6), at.basis.x * 0.35, at.basis.y * 0.44, at.basis.z * 0.3, _shade(DARK * 1.3), _c(WOOD, false))
	small.cyl(at * Vector3(width * 0.25, 0.12, 0.55), at.basis.x * 0.9, at.basis.y * 0.24, at.basis.z * 0.7, _shade(NET_C), _c(NET, false))


## A net panel `size` (width, drop) hung from its top middle at `xf`
## (its face along xf's Z); it sways with the wind.
func net_panel(xf: Transform3D, size: Vector2, col: Color) -> void:
	if _net_mesh == null:
		var c := Mesher.new()
		c.color = Color.WHITE
		c.finish = NET
		var nu := 4
		var nv := 3
		for i in nu:
			for j in nv:
				var cs := []
				for q: Vector2 in [Vector2(i, j), Vector2(i + 1, j), Vector2(i + 1, j + 1), Vector2(i, j + 1)]:
					var u := q.x / nu
					var v := q.y / nv
					var sag := 0.08 * sin(PI * u) * v
					cs.append([Vector3(u - 0.5, -v - sag, 0.0), Vector2(u, v), 5.0 + v])
				_flex_tri(c, cs[0], cs[1], cs[2], Vector3(0, 0, 1))
				_flex_tri(c, cs[0], cs[2], cs[3], Vector3(0, 0, 1))
		_net_mesh = c.commit()
	var b := xf.basis * Basis().scaled(Vector3(size.x, size.y, 1.0))
	var o := xf.origin
	_nets.append_array(PackedFloat32Array([b.x.x, b.y.x, b.z.x, o.x, b.x.y, b.y.y, b.z.y, o.y, b.x.z, b.y.z, b.z.z, o.z,
			col.r, col.g, col.b, 1.0, -1.0, 0.0, rng.randf(), 0.0]))


## Stacks of eel pots (long wicker traps lying in a pyramid) and lobster
## creels (loaf-shaped) at `at`.
func pots(at: Transform3D, rows := 3) -> void:
	for r in rows:
		for k in rows - r:
			var p := Vector3(k * 0.34 + r * 0.17, 0.15 + r * 0.29, 0.0)
			var col := _shade(WICKER_C, 0.12)
			small.cyl(at * p, at.basis.x * 0.3, at.basis.z * 0.95, at.basis.y * 0.3, col, _c(WICKER, false))
	var creels := Transform3D(Basis(), Vector3(1.4, 0.0, 0.2))
	var n := rows + 1
	for k in n:
		var layer := k / 2
		var off := Vector3((k % 2) * 0.65, layer * 0.42, rng.randf_range(-0.05, 0.05))
		var c := at * creels * Transform3D(Basis(Vector3.UP, rng.randf_range(-0.1, 0.1)), off)
		var col := _shade(WICKER_C * 0.9, 0.12)
		small.box(c * Vector3(0.0, 0.1, 0.0), c.basis.x * 0.6, c.basis.y * 0.2, c.basis.z * 0.45, col, _c(WICKER, false))
		small.cyl(c * Vector3(0.0, 0.2, 0.0), c.basis.y * 0.45, c.basis.x * 0.6, c.basis.z * 0.42, col, _c(WICKER, false))


## The post a harbour chain is made fast to: a squat stone post with iron
## bands, the chain lying from it over the quay edge into the water along
## `toward` (`edge` m to the edge).
func chain_post(at: Transform3D, edge := 2.0) -> void:
	_pile(big, at, Vector3.ZERO, 0.0, 1.5, 0.45, _shade(STONE_C), STONE)
	for y: float in [0.35, 1.15]:
		_pile(small, at, Vector3.ZERO, y, y + 0.1, 0.47, IRON_C, IRON)
	_pile(big, at, Vector3.ZERO, 1.5, 1.62, 0.5, _shade(STONE_C * 0.9), STONE)
	ring(at * Vector3(0.0, 1.0, 0.48), at.basis.z, 0.14)
	_solid(at, Vector3(0.0, 0.81, 0.0), Vector3(1.0, 1.62, 1.0))
	# The chain: links turned alternately, on the ground then down the face.
	var pts: Array[Vector3] = [Vector3(0.0, 0.95, 0.55), Vector3(0.0, 0.04, 1.3), Vector3(0.0, 0.06, edge + 0.4),
			Vector3(0.0, -0.3, edge + 0.6), Vector3(0.0, water_y - 0.6, edge + 1.1)]
	var link := 0
	for i in pts.size() - 1:
		var a := at * pts[i]
		var b := at * pts[i + 1]
		var n := maxi(1, int(a.distance_to(b) / 0.15))
		for k in n:
			var p := a.lerp(b, (k + 0.5) / n)
			var d := (b - a).normalized()
			var side := d.cross(Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT).normalized()
			var flat := side if link % 2 == 0 else d.cross(side).normalized()
			small.box(p, d * 0.19, flat * 0.11, d.cross(flat).normalized() * 0.035, IRON_C, _c(IRON))
			link += 1


## Stepping stones from `a` to `b` across shallow water, tops a hand above it.
func stepping_stones(a: Vector3, b: Vector3, bed := -1.2) -> void:
	var n := maxi(2, int(a.distance_to(b) / 0.75))
	for k in n + 1:
		var p := a.lerp(b, float(k) / n) + Vector3(rng.randf_range(-0.12, 0.12), 0.0, rng.randf_range(-0.12, 0.12))
		var d := rng.randf_range(0.55, 0.75)
		var top := water_y + rng.randf_range(0.1, 0.18)
		big.cyl(Vector3(p.x, (bed + top) * 0.5, p.z), Vector3(d, 0.0, 0.0), Vector3(0.0, top - bed, 0.0), Vector3(0.0, 0.0, d * rng.randf_range(0.8, 1.0)), _shade(STONE_C * 0.85, 0.15), _c(STONE))


## A plank footbridge `span` long along `at`'s X, its deck at `at`'s y:
## two stringers, boards, a handrail on posts at one side (both if asked),
## stone pads at the ends.
func footbridge(at: Transform3D, span := 3.0, both_rails := false) -> void:
	var hs := span * 0.5
	for z: float in [-0.42, 0.42]:
		_bx(big, at, Vector3(-hs, -0.26, z - 0.06), Vector3(hs, -0.06, z + 0.06), _shade(DARK * 1.2))
	_bx(big, at, Vector3(-hs, -0.06, -0.5), Vector3(hs, 0.0, 0.5), _shade(OLD * 1.1), BOARDS + 0.2)
	for z: float in ([-0.47, 0.47] if both_rails else [0.47]):
		for x: float in [-hs + 0.08, 0.0, hs - 0.08]:
			_bx(big, at, Vector3(x - 0.045, -0.2, z - 0.045), Vector3(x + 0.045, 1.0, z + 0.045), _shade(DARK * 1.2))
		_bx(big, at, Vector3(-hs, 0.95, z - 0.04), Vector3(hs, 1.03, z + 0.04), _shade(OLD))
		_bx(big, at, Vector3(-hs, 0.5, z - 0.025), Vector3(hs, 0.55, z + 0.025), _shade(OLD))
	for x: float in [-hs - 0.1, hs + 0.1]:
		_bx(big, at, Vector3(x - 0.3, -0.3, -0.65), Vector3(x + 0.3, -0.04, 0.65), _shade(STONE_C), STONE, false)
	_solid(at, Vector3(0.0, -0.13, 0.0), Vector3(span, 0.26, 1.0))


# --- Committing -----------------------------------------------------------------

## Make the MultiMeshes under a new node `name` of `parent`. Not solid (use
## `solids`).
func commit(parent: Node3D, name := "Boats") -> Node3D:
	var mats := materials()
	var group := Node3D.new()
	group.name = name
	group.add_to_group("no_collision")
	parent.add_child(group)
	for kind: int in _boats:
		var f: PackedFloat32Array = _boats[kind]
		for far in [false, true]:
			var ms := meshes(kind, far)
			for part in 2:
				var mesh: ArrayMesh = ms[part]
				if mesh == null:
					continue
				var mm := MultiMesh.new()
				mm.transform_format = MultiMesh.TRANSFORM_3D
				mm.use_colors = true
				mm.use_custom_data = true
				mm.mesh = mesh
				mm.instance_count = f.size() / 20
				mm.buffer = f
				var inst := MultiMeshInstance3D.new()
				inst.name = "%s_%s_%s" % [KINDS[kind], "far" if far else "near", "cloth" if part == 1 else "solid"]
				inst.multimesh = mm
				inst.material_override = mats[part]
				inst.visibility_range_begin = NEAR_TO[kind] if far else 0.0
				inst.visibility_range_end = FAR_TO[kind] if far else NEAR_TO[kind]
				inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if part == 1 else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
				group.add_child(inst)
	if not _nets.is_empty():
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true
		mm.mesh = _net_mesh
		mm.instance_count = _nets.size() / 20
		mm.buffer = _nets
		var inst := MultiMeshInstance3D.new()
		inst.name = "nets"
		inst.multimesh = mm
		inst.material_override = mats[1]
		inst.visibility_range_end = 120.0
		inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		group.add_child(inst)
	big.commit(group, "Works", mats[0])
	small.commit(group, "Small", mats[0])
	group.set_meta("solid_boxes", solids)
	return group


# --- Specimens ----------------------------------------------------------------

## Every piece of the family round a jetty, on a footprint of about 30 x 30 m:
## the quay along X at z = 0 (land at z < 0, its top at y = 0), the water at
## z > 0 at y = -0.6, and a creek CREEK_WIDE wide running inland from x = 12 (the
## caller cuts it into the quay; the preview does). Different for each seed.
static func specimens(seed_value: int) -> Node3D:
	var h = load("res://maps/props/boats.gd").new(-0.6, seed_value)
	var r: RandomNumberGenerator = h.rng
	var root := Node3D.new()
	root.name = "BoatsSpecimens%d" % seed_value
	var bed := -2.6
	var w: float = h.water_y
	var at := func(x: float, z: float, turn: float) -> Transform3D:
		return Transform3D(Basis(Vector3.UP, turn), Vector3(x, 0.0, z))
	var tint := func() -> Color:
		var k := r.randf_range(0.85, 1.12)
		return Color(k * r.randf_range(0.95, 1.05), k, k * r.randf_range(0.92, 1.04))
	# Quay edges (with a gap for the slipway and the creek), the creek's banks.
	h.quay_edge(at.call(-12.0, 0.0, 0.0), 24.0, bed)
	h.quay_edge(Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(12.0, 0.0, 0.0)), CREEK_LONG, bed, false)
	h.quay_edge(Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(12.0 + CREEK_WIDE, 0.0, -CREEK_LONG)), CREEK_LONG, bed, false)
	# The jetty and its boats.
	var jx := -2.0 + r.randf_range(-0.5, 0.5)
	var bays := 8
	h.jetty(at.call(jx, 0.0, 0.0), bays, 2.4, bed)
	# The cog alongside to the west, bow out; sail set or furled.
	var cog_alt := r.randf() < 0.5
	h.boat(COG, Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(jx - 1.2 - 2.75, w, 9.6)), tint.call(), cog_alt)
	# Rowing boats bow-on to the jetty's east side, on their painters.
	var east := Vector3(1.0, 0.0, 0.0)
	var n_row := 2 + r.randi() % 2
	for k in n_row:
		var rz := 3.2 + k * 1.9 + r.randf_range(-0.1, 0.1)
		var ring_p := Vector3(jx + 1.27, -0.14, rz)
		h.ring(ring_p, east)
		h.boat(ROWING, moored_at(ring_p, east, w), tint.call(), r.randf() < 0.4, true)
	# The smack alongside the jetty's east side further out.
	h.boat(SMACK, Transform3D(Basis(Vector3.UP, -PI * 0.5 + r.randf_range(-0.03, 0.03)), Vector3(jx + 1.2 + 1.45, w, 13.4)), tint.call(), r.randf() < 0.3)
	# The barge along the quay to the east, the punt to the west.
	h.boat(BARGE, Transform3D(Basis(Vector3.UP, PI if r.randf() < 0.5 else 0.0), Vector3(6.3 + r.randf_range(-0.4, 0.4), w, 1.95)), tint.call())
	h.boat(PUNT, Transform3D(Basis(Vector3.UP, 0.0), Vector3(-9.6, w, 1.35)), tint.call())
	# The slipway at the west end with a rowing boat hauled out.
	h.slipway(at.call(-13.5, 0.0, 0.0), 9.0, 1.6, ROWING if r.randf() < 0.7 else PUNT)
	# The quay: bollards, the chain post, racks, frames, pots.
	for x: float in [-10.5, -5.5, 2.0, 9.0]:
		h.bollard(at.call(x + r.randf_range(-0.3, 0.3), -0.55, 0.0), r.randf() < 0.4)
	h.chain_post(at.call(4.0, -2.6, 0.0), 2.6)
	h.fish_rack(at.call(-10.5 + r.randf_range(-0.5, 0.5), -5.5, r.randf_range(-0.1, 0.1)))
	if r.randf() < 0.6:
		h.fish_rack(at.call(-10.2, -8.0, r.randf_range(-0.1, 0.1)))
	h.net_frame(at.call(-5.0 + r.randf_range(-0.4, 0.4), -5.0, 0.0))
	h.net_frame(at.call(-1.0 + r.randf_range(-0.4, 0.4), -7.0, PI))
	h.pots(at.call(6.0, -4.0, r.randf_range(-0.3, 0.3)), 3 + r.randi() % 2)
	h.pots(at.call(8.4, -1.6, PI * 0.5 + r.randf_range(-0.3, 0.3)), 2 + r.randi() % 2)
	# The creek: a footbridge over it and stepping stones further up.
	var cx := 12.0 + CREEK_WIDE * 0.5
	h.footbridge(Transform3D(Basis(), Vector3(cx, 0.0, -3.0)), 3.0 + 0.4, r.randf() < 0.5)
	h.stepping_stones(Vector3(cx - 0.75, 0.0, -7.0), Vector3(cx + 0.75, 0.0, -7.4), -1.2)
	h.commit(root, "Boats")
	return root


## Triangle counts of each type's meshes: {type: [near solid, near cloth,
## far solid, far cloth]}, for the header and the preview.
static func triangle_counts() -> Dictionary:
	var out := {}
	for kind in KINDS.size():
		var a := meshes(kind, false)
		var b := meshes(kind, true)
		out[KINDS[kind]] = [a[2], a[3], b[2], b[3]]
	return out
