extends RefCounted
## Hollow towers for the citadel's walls: a shell of stone with floors, a
## stair and doors inside, arrow loops in it and, high up, windows.
##
## A tower is a ring of `sides` flat pieces of wall (24 make a round tower,
## 4 a square one) of thickness `thick`, from its foot to the deck on top,
## cut into storeys by its floors. Each piece of each storey is plain wall,
## a door, an arrow loop or a window:
##
## - an arrow loop is the classic one: a slot `LOOP_SLOT` wide at the outer
##   face, the embrasure splaying `LOOP_SPLAY` degrees either side of its
##   axis towards the inside, so that an archer has a wide field of fire
##   through a slot that is hard to hit from outside;
## - windows (big openings) only from `WINDOW_FROM` m above the ground
##   outside, out of a ladder's reach; lower storeys get only loops;
## - doors where the caller asks for them (to galleries, wall-walks).
##
## The stair is a newel stair: steps turning round a post inside a round
## shaft of its own against the tower's wall, with a doorway on to every
## floor, or, in a narrow tower, filling the whole inside. It makes a whole
## number of turns between two floors, so that every doorway looks the same
## way. A tower built against a wall (`face`) has no shell where it is in
## the wall: below `clip_to` everything behind the plane `face` m along
## `u` from its middle is left out (the wall is there).
##
## Shells, floors and stairs are solid for the drone as drawn; doors and
## windows are open (loops too, though nothing flies through 0.1 m).

## The arrow loops: the slot's width at the outer face, m, and how far the
## embrasure splays either side of the slot's axis, degrees. Its sill and
## head over the floor.
const LOOP_SLOT := 0.1
const LOOP_SPLAY := 22.0
const LOOP_SILL := 0.9
const LOOP_HEAD := 2.9
## Big windows: from this height above the ground outside (a ladder reaches
## about 10 m), half their width, sill and head.
const WINDOW_FROM := 12.0
const WINDOW_HALF := 0.7
const WINDOW_SILL := 1.0
const WINDOW_HEAD := 3.3
## Doors: half the width and the height.
const DOOR_HALF := 1.1
const DOOR_TALL := 3.0
## Floors are this thick.
const FLOOR_SLAB := 0.5
## The newel stair: outside radius of its shaft, the shaft's wall, the
## post, steps to a turn and the rise of one turn (headroom).
const STAIR_RADIUS := 1.9
const STAIR_WALL := 0.3
const NEWEL := 0.22
const STEPS_PER_TURN := 16
const TURN_RISE := 3.1
const STAIR_DOOR_TALL := 2.3


## Half the width of an arrow loop's embrasure at the inner face of a wall
## `thick` m through.
static func loop_inside(thick: float) -> float:
	return LOOP_SLOT * 0.5 + thick * tan(deg_to_rad(LOOP_SPLAY))


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, out: Vector3) -> void:
	var n := (c - a).cross(b - a)
	if n.dot(out) < 0.0:
		var swap := b
		b = d
		d = swap
		n = -n
	if n.length_squared() < 1e-12:
		return
	st.set_normal(n.normalized())
	for p: Vector3 in [a, b, c, a, c, d]:
		st.add_vertex(p)


static func _solid(st: SurfaceTool, low: Array, high: Array) -> void:
	var middle := Vector3.ZERO
	for p: Vector3 in low + high:
		middle += p / 8.0
	_quad(st, low[0], low[1], low[2], low[3], Vector3.DOWN)
	_quad(st, high[0], high[1], high[2], high[3], Vector3.UP)
	for k in 4:
		var j := (k + 1) % 4
		_quad(st, low[k], low[j], high[j], high[k], (low[k] + low[j] + high[j] + high[k]) * 0.25 - middle)


## A flat polygon (local u, v) at height `y`, seen from `out` (UP or DOWN).
static func _polygon(st: SurfaceTool, frame: Transform3D, poly: PackedVector2Array, y: float, out: Vector3) -> void:
	var tris := Geometry2D.triangulate_polygon(poly)
	for t in tris.size() / 3:
		var a := frame * Vector3(poly[tris[t * 3]].x, y, poly[tris[t * 3]].y)
		var b := frame * Vector3(poly[tris[t * 3 + 1]].x, y, poly[tris[t * 3 + 1]].y)
		var c := frame * Vector3(poly[tris[t * 3 + 2]].x, y, poly[tris[t * 3 + 2]].y)
		var n := (c - a).cross(b - a)
		if n.dot(out) < 0.0:
			var swap := b
			b = c
			c = swap
			n = -n
		if n.length_squared() < 1e-12:
			continue
		st.set_normal(n.normalized())
		st.add_vertex(a)
		st.add_vertex(b)
		st.add_vertex(c)


## `poly` with a round hole of `radius` at `c` taken out of it, as pieces
## that have no holes (the polygon is cut in two through the hole first).
static func _holed(poly: PackedVector2Array, c: Vector2, radius: float) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var circle := PackedVector2Array()
	for k in 24:
		circle.append(c + Vector2.from_angle(TAU * k / 24) * radius)
	var big := 1000.0
	for half: PackedVector2Array in [PackedVector2Array([Vector2(-big, c.y), Vector2(big, c.y), Vector2(big, big), Vector2(-big, big)]),
			PackedVector2Array([Vector2(-big, -big), Vector2(big, -big), Vector2(big, c.y), Vector2(-big, c.y)])]:
		for piece: PackedVector2Array in Geometry2D.intersect_polygons(poly, half):
			for rest: PackedVector2Array in Geometry2D.clip_polygons(piece, circle):
				if rest.size() >= 3:
					out.append(rest)
	return out


## Where the chord from `p` to `q` (local u, v) has u >= `face`: [t0, t1],
## or [] if nowhere.
static func _keep(p: Vector2, q: Vector2, face: float) -> Array:
	if p.x >= face and q.x >= face:
		return [0.0, 1.0]
	if p.x < face and q.x < face:
		return []
	var t := (face - p.x) / (q.x - p.x)
	return [t, 1.0] if p.x < face else [0.0, t]


## One piece of a storey of wall: inner corners `ia`, `ib`, outer `oa`,
## `ob` (local u, v), from `y0` to `y1`. `opening`: [half width outside,
## half inside, sill over y0, head over y0], or [] for plain wall.
## The faces inside go to `inside`.
static func _piece(t: Dictionary, frame: Transform3D, ia: Vector2, ib: Vector2, oa: Vector2, ob: Vector2, y0: float, y1: float, opening: Array, ends := false, sides := [true, true]) -> void:
	var st: SurfaceTool = t["stone"]
	var inside: SurfaceTool = t["pale"]
	var p := func(q: Vector2, y: float) -> Vector3:
		return frame * Vector3(q.x, y, q.y)
	var out_dir: Vector3 = frame.basis * Vector3(((oa + ob) - (ia + ib)).x, 0.0, ((oa + ob) - (ia + ib)).y)
	if ends:
		# The ends of a piece where it stops short (a tower against a wall).
		_quad(st, p.call(ia, y0), p.call(oa, y0), p.call(oa, y1), p.call(ia, y1), frame.basis * Vector3((ia - ib).x, 0.0, (ia - ib).y))
		_quad(st, p.call(ib, y0), p.call(ob, y0), p.call(ob, y1), p.call(ib, y1), frame.basis * Vector3((ib - ia).x, 0.0, (ib - ia).y))
	if opening.is_empty():
		_quad(st, p.call(oa, y0), p.call(ob, y0), p.call(ob, y1), p.call(oa, y1), out_dir)
		_quad(inside, p.call(ia, y0), p.call(ib, y0), p.call(ib, y1), p.call(ia, y1), -out_dir)
		return
	var lo := oa.distance_to(ob)
	var li := ia.distance_to(ib)
	# An opening as wide as the piece or wider takes the whole piece (and
	# then has no sides of its own: the piece beside it may be open too).
	var whole := float(opening[0]) >= lo * 0.5 and float(opening[1]) >= li * 0.5
	var to := 0.5 if whole else clampf(float(opening[0]) / maxf(lo, 0.01), 0.0, 0.46)
	var ti := 0.5 if whole else clampf(float(opening[1]) / maxf(li, 0.01), 0.0, 0.46)
	var sill: float = y0 + float(opening[2])
	var head: float = minf(y0 + float(opening[3]), y1)
	var o0 := oa.lerp(ob, 0.5 - to)
	var o1 := oa.lerp(ob, 0.5 + to)
	var i0 := ia.lerp(ib, 0.5 - ti)
	var i1 := ia.lerp(ib, 0.5 + ti)
	for face: Array in [[oa, o0, o1, ob, st, out_dir], [ia, i0, i1, ib, inside, -out_dir]]:
		var tool: SurfaceTool = face[4]
		var n: Vector3 = face[5]
		_quad(tool, p.call(face[0], y0), p.call(face[1], y0), p.call(face[1], y1), p.call(face[0], y1), n)
		_quad(tool, p.call(face[2], y0), p.call(face[3], y0), p.call(face[3], y1), p.call(face[2], y1), n)
		if sill > y0:
			_quad(tool, p.call(face[1], y0), p.call(face[2], y0), p.call(face[2], sill), p.call(face[1], sill), n)
		if head < y1:
			_quad(tool, p.call(face[1], head), p.call(face[2], head), p.call(face[2], y1), p.call(face[1], y1), n)
	# The reveals: the sides of the opening, its sill and its head.
	var along: Vector3 = frame.basis * Vector3((ob - oa).x, 0.0, (ob - oa).y)
	if not whole or sides[0]:
		_quad(st, p.call(o0, sill), p.call(i0, sill), p.call(i0, head), p.call(o0, head), along)
	if not whole or sides[1]:
		_quad(st, p.call(o1, sill), p.call(i1, sill), p.call(i1, head), p.call(o1, head), -along)
	if sill > y0:
		_quad(st, p.call(o0, sill), p.call(o1, sill), p.call(i1, sill), p.call(i0, sill), Vector3.UP)
	if head < y1:
		_quad(st, p.call(o0, head), p.call(o1, head), p.call(i1, head), p.call(i0, head), Vector3.DOWN)


## A ring wall in the tower's frame: `sides` pieces round `centre` (local),
## inner and outer circumradius, from `levels[0]` up through each storey
## between levels. `kind` picks what each piece of each storey is:
## kind.call(k, storey) -> [] or an opening (see `_piece`). Below
## `clip_to`, nothing is left where u < `face` (outer face: u < face - 0.4).
static func _ring(t: Dictionary, frame: Transform3D, centre: Vector2, sides_count: int, turn: float, inner: float, outer: float, levels: Array, kind: Callable, face := -INF, clip_to := -INF) -> void:
	var sides := sides_count
	for k in sides:
		var a := turn + TAU * (k - 0.5) / sides
		var b := turn + TAU * (k + 0.5) / sides
		var ia := centre + Vector2.from_angle(a) * inner
		var ib := centre + Vector2.from_angle(b) * inner
		var oa := centre + Vector2.from_angle(a) * outer
		var ob := centre + Vector2.from_angle(b) * outer
		for s in levels.size() - 1:
			var y0: float = levels[s]
			var y1: float = levels[s + 1]
			if y0 < clip_to and face > -INF:
				var keep_o := _keep(oa, ob, face - 0.4)
				if keep_o.is_empty():
					continue
				var keep_i := _keep(ia, ib, face)
				var oa2 := oa.lerp(ob, keep_o[0])
				var ob2 := oa.lerp(ob, keep_o[1])
				var ia2: Vector2
				var ib2: Vector2
				if keep_i.is_empty():
					# The inside of this piece is in the wall: it is solid from the
					# wall's face out.
					ia2 = Vector2(face, oa2.y)
					ib2 = Vector2(face, ob2.y)
				else:
					ia2 = ia.lerp(ib, keep_i[0])
					ib2 = ia.lerp(ib, keep_i[1])
				var whole: bool = keep_o[0] == 0.0 and keep_o[1] == 1.0 and not keep_i.is_empty() and keep_i[0] == 0.0 and keep_i[1] == 1.0
				var y_top := minf(y1, clip_to)
				_piece(t, frame, ia2, ib2, oa2, ob2, y0, y_top, kind.call(k, s) if whole else [], not whole)
				if y_top < y1:
					_piece(t, frame, ia, ib, oa, ob, y_top, y1, [])
				continue
			# A piece left out whole has sides only where the piece beside it
			# is wall.
			var walls := [kind.call((k - 1 + sides_count) % sides_count, s).is_empty(), kind.call((k + 1) % sides_count, s).is_empty()]
			_piece(t, frame, ia, ib, oa, ob, y0, y1, kind.call(k, s), false, walls)


## The floor inside a ring of `sides` of `inner` circumradius round
## `centre`, cut back to u >= face where asked, with the stair's shaft (if
## any) left out.
static func _floor_outline(centre: Vector2, sides: int, turn: float, inner: float, face: float) -> PackedVector2Array:
	var poly := PackedVector2Array()
	for k in sides:
		poly.append(centre + Vector2.from_angle(turn + TAU * (k - 0.5) / sides) * inner)
	if face > -INF:
		var cut := PackedVector2Array([Vector2(face, -1000.0), Vector2(1000.0, -1000.0), Vector2(1000.0, 1000.0), Vector2(face, 1000.0)])
		var kept := Geometry2D.intersect_polygons(poly, cut)
		poly = kept[0] if not kept.is_empty() else PackedVector2Array()
	return poly


## A newel stair round `c` (local), steps from the post out to `reach`,
## from `levels[0]` to `levels[-1]`, coming level with each of `levels` at
## the angle `exits[n]` (as many turns between them as the height wants).
static func _newel(t: Dictionary, frame: Transform3D, c: Vector2, reach: float, levels: Array, exits: Array) -> void:
	var st: SurfaceTool = t["stone"]
	var p := func(angle: float, r: float, y: float) -> Vector3:
		var q := c + Vector2.from_angle(angle) * r
		return frame * Vector3(q.x, y, q.y)
	for s in levels.size() - 1:
		var y0: float = levels[s]
		var h: float = float(levels[s + 1]) - y0
		var exit: float = exits[mini(s, exits.size() - 1)]
		var part := fposmod(float(exits[mini(s + 1, exits.size() - 1)]) - exit, TAU) / TAU
		var turns := maxf(1.0, roundf(h / TURN_RISE - part)) + part
		var count := roundi(turns * STEPS_PER_TURN)
		var step := turns * TAU / count
		for i in count:
			var a := exit + i * step
			var b := a + step
			var top := y0 + h * (i + 1) / count
			var under := top - 0.45
			_solid(st, [p.call(a, NEWEL, under), p.call(a, reach, under), p.call(b, reach, under), p.call(b, NEWEL, under)],
					[p.call(a, NEWEL, top), p.call(a, reach, top), p.call(b, reach, top), p.call(b, NEWEL, top)])
	for k in 8:
		var a := TAU * k / 8
		var b := TAU * (k + 1) / 8
		_quad(st, p.call(a, NEWEL, levels[0]), p.call(b, NEWEL, levels[0]), p.call(b, NEWEL, levels[-1]), p.call(a, NEWEL, levels[-1]),
				frame.basis * Vector3(cos((a + b) * 0.5), 0.0, sin((a + b) * 0.5)))


## Build a tower. `spec`:
## - `centre` (Vector3, its middle at height 0) and `u` (a level unit
##   vector: the tower's "out"); local v is UP x u;
## - `radius` (outer circumradius), `thick`, `sides` (24 round, 4 square;
##   a square one's faces look along ±u and ±v);
## - `foot` (bottom of the shell), `floors` (floor levels, lowest first; the
##   last is the deck on top, where the shell ends), `ground` (the ground
##   outside, for `WINDOW_FROM`);
## - `doors`: [[angle (radians from u towards v), floor level, half width,
##   height] ...] in the shell;
## - `face`, `clip_to`: the wall it stands against (see `_ring`);
## - `stair`: the angle where the newel stair's shaft stands against the
##   wall, or NAN for a stair filling the whole inside, whose doorways are
##   then the shell's own doors at `stair_exit`; `stair_from`, `stair_to`
##   its first and last levels (default the first floor and the deck);
## - `windows` (default true), `loops_to`: no loops above this.
static func build(t: Dictionary, spec: Dictionary) -> void:
	var u: Vector3 = spec["u"]
	var v := Vector3.UP.cross(u)
	# Local (u, y, v) to the world: x along u, z along v.
	var frame := Transform3D(Basis(u, Vector3.UP, v), spec["centre"])
	var sides: int = spec.get("sides", 24)
	var turn := 0.0
	var radius: float = spec["radius"]
	var thick: float = spec["thick"]
	if sides == 4:
		# Square: the circumradius of the faces' corners.
		radius *= sqrt(2.0)
		thick *= sqrt(2.0)
	var inner := radius - thick
	var floors: Array = spec["floors"]
	var deck: float = floors[-1]
	var face: float = spec.get("face", -INF)
	var clip_to: float = spec.get("clip_to", -INF)
	var ground: float = spec.get("ground", floors[0])
	var doors: Array = spec.get("doors", [])
	var stair: float = spec.get("stair", NAN)
	var whole_stair := is_nan(stair)
	var levels: Array = [spec.get("foot", floors[0] - 1.0)] + floors
	var wall_thick: float = spec["thick"]
	var half_seg := PI / sides
	var shaft := Vector2.ZERO
	if not whole_stair:
		shaft = Vector2.from_angle(stair) * (inner * cos(half_seg) - STAIR_RADIUS + 0.12)
	var loops_to: float = spec.get("loops_to", INF)
	var loops_from: float = spec.get("loops_from", -INF)
	var window_from: float = spec.get("window_from", ground + WINDOW_FROM)
	var kind := func(k: int, s: int) -> Array:
		if s == 0:
			return []
		var y0: float = levels[s]
		var y1: float = levels[s + 1]
		var at := TAU * k / sides
		for d: Array in doors:
			if absf(wrapf(at - float(d[0]), -PI, PI)) < half_seg and absf(float(d[1]) - y0) < 0.05:
				return [d[2], d[2], 0.0, d[3]]
		if y1 - y0 < 3.6 or y0 >= loops_to or y0 < loops_from:
			return []
		if not whole_stair and absf(wrapf(at - stair, -PI, PI)) < (STAIR_RADIUS + 0.8) / inner + half_seg:
			return []
		if y0 >= window_from and spec.get("windows", true) and k % 3 == 0:
			return [WINDOW_HALF, WINDOW_HALF + thick * 0.2, WINDOW_SILL, WINDOW_HEAD]
		if (k + s) % 2 == 0 or sides <= 8:
			return [LOOP_SLOT * 0.5, loop_inside(wall_thick), LOOP_SILL, LOOP_HEAD]
		return []
	_ring(t, frame, Vector2.ZERO, sides, turn, inner, radius, levels, kind, face, clip_to)
	# The top of the shell, round the deck.
	for k in sides:
		var a := turn + TAU * (k - 0.5) / sides
		var b := turn + TAU * (k + 0.5) / sides
		_quad(t["stone"], frame * (Vector3(cos(a), 0, sin(a)) * inner + Vector3.UP * deck), frame * (Vector3(cos(b), 0, sin(b)) * inner + Vector3.UP * deck),
				frame * (Vector3(cos(b), 0, sin(b)) * radius + Vector3.UP * deck), frame * (Vector3(cos(a), 0, sin(a)) * radius + Vector3.UP * deck), Vector3.UP)
	# Floors.
	var stair_from: float = spec.get("stair_from", floors[0])
	var stair_to: float = spec.get("stair_to", deck)
	for n in floors.size():
		var y: float = floors[n]
		var cut := face if y <= clip_to else -INF
		var outline := _floor_outline(Vector2.ZERO, sides, turn, inner, cut)
		if outline.size() < 3:
			continue
		var pieces: Array[PackedVector2Array] = [outline]
		if whole_stair:
			# The stair fills the inside: only its foot and the deck are floored.
			if y > stair_from + 0.01 and y < deck - 0.01:
				continue
		elif y > stair_from + 0.01 and y <= stair_to + 0.01:
			pieces = _holed(outline, shaft, STAIR_RADIUS - 0.05)
		for piece in pieces:
			_polygon(t["stone"] if n == floors.size() - 1 else t["pale"], frame, piece, y, Vector3.UP)
			if n > 0:
				_polygon(t["pale"], frame, piece, y - FLOOR_SLAB, Vector3.DOWN)
	# The stair.
	var stair_levels: Array = []
	for y: float in floors:
		if y >= stair_from - 0.01 and y <= stair_to + 0.01:
			stair_levels.append(y)
	if stair_levels.size() < 2:
		return
	if whole_stair:
		_newel(t, frame, Vector2.ZERO, inner * cos(half_seg) - 0.03, stair_levels, spec.get("stair_exits", [spec.get("stair_exit", 0.0)]))
		return
	# Its doorways look into the room.
	var exit := (-shaft).angle()
	var shaft_kind := func(k: int, s: int) -> Array:
		return [0.48, 0.48, 0.0, STAIR_DOOR_TALL] if s > 0 and k == 0 else []
	var top := stair_to + STAIR_DOOR_TALL + 0.4
	_ring(t, frame, shaft, 12, exit, STAIR_RADIUS - STAIR_WALL, STAIR_RADIUS, [stair_levels[0] - 0.001] + stair_levels + [top], shaft_kind)
	_polygon(t["stone"], frame, _circle(shaft, STAIR_RADIUS), top, Vector3.UP)
	_polygon(t["stone"], frame, _circle(shaft, STAIR_RADIUS), top - 0.05, Vector3.DOWN)
	_newel(t, frame, shaft, STAIR_RADIUS - STAIR_WALL - 0.03, stair_levels, [exit])


static func _circle(c: Vector2, r: float, sides := 12) -> PackedVector2Array:
	var out := PackedVector2Array()
	for k in sides:
		out.append(c + Vector2.from_angle(TAU * k / sides) * r)
	return out
