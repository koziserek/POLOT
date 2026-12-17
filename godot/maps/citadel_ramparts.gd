extends RefCounted
## The citadel's ramparts, built when the map loads.
##
## The outer wall. The greybox has it as a solid ring of dark stone, 10 m
## thick and 30 m high, with a square block every 15 degrees. That mesh is
## hidden and this script builds the wall in its place, to the same plan:
##
## - a solid foot 10 m high, the height of most houses that lean on it;
## - above it three galleries, one over the other (floors at 10, 16 and
##   22 m): a corridor 5.4 m wide and 4.8 m high under a stone ceiling, with
##   an arrow loop through the 3 m of wall on the field side every 4.5 m
##   (a slot 0.1 m wide outside, splayed wide inside: see
##   citadel_towers.gd), and an arcade of arches open to the city on the
##   other;
## - on top (28 m) the wall-walk, 10 m wide, with a low parapet towards the
##   city and, towards the field, a parapet with merlons standing out on
##   corbels, with the gaps between the corbels open to drop things through:
##   machicolations;
## - stairs from gallery to gallery and on to the wall-walk midway between
##   every two towers, on the city side of the corridor, leaving 3 m of it
##   clear for people and carts;
## - a round tower every 15 degrees, 23 m across and standing 13.5 m proud
##   of the wall, with a sloped foot, a machicolated crown and a slate roof.
##   The towers are hollow (citadel_towers.gd): a floor at street level and
##   at every gallery's level, each with a doorway from the gallery, two more
##   above the wall-walk, which passes through the tower, and a newel stair
##   from the bottom to the top. Arrow loops low down, windows only above
##   the wall-walk;
## - a barbican before the main gate: a tunnel 50 m long, 10 m wide and 9 m
##   high, built as the wall is: over the tunnel two sets of three galleries
##   back to back, with arrow loops to the field on both flanks, and on top
##   the wall-walk, 18 m wide between machicolated parapets, running on to
##   the wall's own. Its top galleries open into the wall's top gallery over
##   the gate. Stone ribs cross the tunnel every 9 m, three shafts drop into
##   it from the roof, a second portcullis hangs half way along, a stair
##   turret stands out of each flank, and at its outer end is a gatehouse
##   between two round towers the size of the wall's own. It is the only
##   way in;
## - two taller towers either side of the main gate. The lowest gallery
##   opens into the gate passage on both sides; the top one and the
##   wall-walk cross above it.
##
## The towers either side of gates 2 to 6 are built here too, hollow and
## square, in place of the greybox's stand-ins ("tower_blocks").
##
## Everything of stone is solid for the drone as drawn, except corbels.
## The corridors, arches, doors, windows and crenels are there to fly
## through.
##
## The ring walls of tiers 2 to 7 keep the greybox's shape and get the same
## machicolated parapet along their outer edge, in their own white stone.

const STEP := 35.56
## Outer face of the outer wall and its thickness, m.
const R := 470.0
const THICK := 10.0
## Stone left on the field side of a gallery, and the depth of the arcade's
## piers on the city side.
const SKIN := 3.0
const PIER := 1.6
## Floor of each gallery, the thickness of the ceiling over it, and the
## wall-walk.
const FLOORS: Array[float] = [10.0, 16.0, 22.0]
const SLAB := 1.2
const WALK := 28.0
## The main gate: half its width (as a bearing) and its height.
const GATE_HALF := 0.86
const GATE_TOP := 18.0
## The wall ends in the saddle's rock this far short of due west.
const SADDLE_GAP := 4.5
## One bay of the galleries is about this long, m.
const BAY := 4.56
## How far the parapet stands out on its corbels, and its thickness.
const PROUD := 1.1
const PARAPET := 0.45
## Towers: middle (as a radius from the city's centre), radius, and the
## floor behind their parapet.
const TOWER_AT := R + 2.0
const TOWER_RADIUS := 11.5
const TOWER_FLOOR := 38.5
const GATE_TOWER_RADIUS := 10.5
const GATE_TOWER_FLOOR := 46.0
const GATE_TOWER_OFF := 18.5
## Half the width of the passage that carries the wall-walk through a tower,
## and its height.
const PASSAGE_HALF := 1.7
const PASSAGE_HEIGHT := 4.4
## Width of the flights of stairs inside the galleries, on the city side:
## the rest of the corridor (3 m) stays clear.
const STAIR_WIDE := 2.4
## The stairs from the gate court: how far from the gate's middle they
## start, and how long they are, m.
const COURT_STAIR_FROM := 16.0
const COURT_STAIR_RUN := 16.0
## Doorways into the towers and through the wall's foot: half their width,
## and their height.
## The water trough of the lowest gallery: how high its water stands over
## the floor where a stretch starts, and its fall.
const TROUGH_HEAD := 1.55
const TROUGH_FALL := 0.005
const DOOR_HALF := 1.3
const DOOR_TALL := 3.4
## The shell of the round towers.
const TOWER_SHELL := 2.5
## Corbels are not drawn beyond this, m.
const FINE_REACH := 700.0

const Towers := preload("res://maps/citadel_towers.gd")
const SECTOR := 15.0
## Outer radius of tiers 1 to 7, as in citadel.gd.
const TIER_RADIUS: Array[float] = [470.0, 400.0, 335.0, 272.0, 210.0, 150.0, 88.0]

var map: Node3D
var root: Node3D
## Sector -> SurfaceTool, for each kind of thing.
var _stone := {}
var _fine := {}
var _slate := {}
var _dark := {}
var _pale := {}
var _wood := {}
var _rooms := {}
var _water := {}
var _sector := 0
var _pitch := 0
## Bearings of every tower, and half the bearing each covers.
var _towers: Array[float] = []
var _gate_towers: Array[float] = []


func build(the_map: Node3D) -> void:
	map = the_map
	root = Node3D.new()
	root.name = "Ramparts"
	map.get("_dressing").add_child(root)
	var model: Node3D = map.get("model")
	var old := model.find_child("wall_outer", true, false) as MeshInstance3D
	if old != null:
		# Still read by the houses that lean on it; no longer seen or solid.
		old.visible = false
		old.add_to_group("no_collision")
	var bearing := SECTOR
	while bearing < 170.0:
		_towers.append(bearing)
		_towers.append(-bearing)
		bearing += SECTOR
	var gate_bearing := rad_to_deg(asin(GATE_TOWER_OFF / TOWER_AT))
	_gate_towers = [gate_bearing, -gate_bearing]
	_build_wall()
	for at in _towers:
		_tower(at, TOWER_RADIUS, TOWER_FLOOR)
	for at in _gate_towers:
		_tower(at, GATE_TOWER_RADIUS, GATE_TOWER_FLOOR)
	_build_gate_arches()
	_build_barbican()
	_build_inner_towers()
	_commit()
	_build_ring_parapets()


## Where the banners either side of the main gate fly from: the tips of the
## gate towers' roofs.
func banner_feet() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for at in _gate_towers:
		out.append(_p(at, TOWER_AT, GATE_TOWER_FLOOR + 2.5 + GATE_TOWER_RADIUS * 1.1 - 0.5))
	return out


# --- Helpers -----------------------------------------------------------------

## A point on a ring round the city: `bearing` in degrees from east,
## positive to the north, as in the design brief.
static func _p(bearing: float, radius: float, y: float) -> Vector3:
	var b := deg_to_rad(bearing)
	return Vector3(radius * cos(b), y, -radius * sin(b))


## `metres` along a ring of `radius`, as a bearing.
static func _deg(metres: float, radius: float) -> float:
	return rad_to_deg(metres / radius)


func _tool(set: Dictionary) -> SurfaceTool:
	if not set.has(_sector):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		set[_sector] = st
	return set[_sector]


func _in_sector(bearing: float) -> void:
	_sector = clampi(floori((bearing + 180.0) / SECTOR), 0, 23)


## A four-cornered face, seen from the side `out` points to.
static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, out: Vector3) -> void:
	var n := (c - a).cross(b - a)
	if n.dot(out) < 0.0:
		var swap := b
		b = d
		d = swap
		n = -n
	st.set_normal(n.normalized())
	for v: Vector3 in [a, b, c, a, c, d]:
		st.add_vertex(v)


## A solid with four corners below (`low`, in order round it) and four above.
static func _solid(st: SurfaceTool, low: Array, high: Array) -> void:
	var middle := Vector3.ZERO
	for p: Vector3 in low + high:
		middle += p / 8.0
	_quad(st, low[0], low[1], low[2], low[3], Vector3.DOWN)
	_quad(st, high[0], high[1], high[2], high[3], Vector3.UP)
	for k in 4:
		var j := (k + 1) % 4
		_quad(st, low[k], low[j], high[j], high[k], (low[k] + low[j] + high[j] + high[k]) * 0.25 - middle)


## A bar bent round the city's centre: radii r0..r1, heights y0..y1, from
## bearing b0 to b1 (no more than a bay: it is one straight piece).
static func _bar(st: SurfaceTool, r0: float, r1: float, y0: float, y1: float, b0: float, b1: float) -> void:
	_solid(st, [_p(b0, r0, y0), _p(b0, r1, y0), _p(b1, r1, y0), _p(b1, r0, y0)],
			[_p(b0, r0, y1), _p(b0, r1, y1), _p(b1, r1, y1), _p(b1, r0, y1)])


## Is `bearing` behind a tower (within `margin` m of its edge)? The wall
## there has no slits and no parapet of its own.
func _behind_tower(bearing: float, margin: float) -> bool:
	for at in _towers:
		if absf(bearing - at) < _deg(TOWER_RADIUS + margin, R):
			return true
	for at in _gate_towers:
		if absf(bearing - at) < _deg(GATE_TOWER_RADIUS + margin, R):
			return true
	return false


# --- The wall ----------------------------------------------------------------

func _build_wall() -> void:
	# Over the gate, then each half from the gate round to the saddle.
	var over := 3
	for k in over:
		_bay(lerpf(-GATE_HALF, GATE_HALF, float(k) / over), lerpf(-GATE_HALF, GATE_HALF, float(k + 1) / over), true)
	for hand: float in [1.0, -1.0]:
		var from := GATE_HALF
		var to := 180.0 - SADDLE_GAP
		var count := roundi(deg_to_rad(to - from) * R / BAY)
		# Midway between every two towers, going away from the gate: two
		# bays with the flights from the lowest gallery to the middle one
		# and from the top one to the wall-walk, then two with the flight
		# between. The towers' own stairs join the levels too.
		var stairs := {}
		for tower in _towers:
			if signf(tower) != hand or absf(tower) + SECTOR > 170.0:
				continue
			var middle := absf(tower) + SECTOR * 0.5
			var first := roundi((middle - from) / (to - from) * count) - 2
			for n in 4:
				if first + n < count:
					stairs[first + n] = [1 if n < 2 else 2, n % 2]
		# The bay where the stair from the gate court lands has no sill.
		var landing := floori((_deg(COURT_STAIR_FROM + COURT_STAIR_RUN + 2.0, R - THICK) - from) / (to - from) * count)
		# The bay behind the middle of each tower has a door into the tower's
		# rooms on every level, and for the wall's towers a passage in from
		# the city at ground level.
		var rooms := {}
		for tower in _towers:
			if signf(tower) == hand:
				rooms[floori((absf(tower) - from) / (to - from) * count)] = 2
		for tower in _gate_towers:
			if signf(tower) == hand:
				rooms[floori((absf(tower) - from) / (to - from) * count)] = 1
		# Fresh water along the lowest gallery: a trough at hand height on
		# the sills of the arcade, filled afresh at every tower and falling
		# 1 in 200 from there to the next. Stretches start at these bays.
		var heads: Array[int] = [landing + 1]
		for k in count:
			if rooms.has(k) and k > landing + 1:
				heads.append(k)
		heads.sort()
		for k in count:
			var role: Array = stairs.get(k, [0, 0])
			var b0 := hand * lerpf(from, to, float(k) / count)
			var b1 := hand * lerpf(from, to, float(k + 1) / count)
			var trough := Vector3.ZERO
			if k > landing:
				var head := heads[0]
				for h in heads:
					if h <= k:
						head = h
				var bay_long := deg_to_rad(to - from) / count * (R - THICK)
				trough = Vector3(TROUGH_HEAD - TROUGH_FALL * bay_long * (k - head), TROUGH_HEAD - TROUGH_FALL * bay_long * (k + 1 - head), 1.0 if k == head else 0.0)
			_bay(b0, b1, false, role[0], role[1], k == landing, rooms.get(k, 0), trough)
		_court_stair(hand)
		# The middle gallery stops at the gate; all three stop at the saddle.
		_in_sector(hand * from)
		var floor_2: float = FLOORS[1]
		_bar(_tool(_stone), R - THICK + PIER, R - SKIN, floor_2, FLOORS[2] - SLAB, hand * from, hand * (from + _deg(0.5, R)))
		_in_sector(hand * to)
		_bar(_tool(_stone), R - THICK, R, FLOORS[0], WALK, hand * (to - _deg(0.5, R)), hand * to)


## One bay of the wall, from bearing `b0` to `b1`. `over_gate`: the gate
## passage is below, and only the top gallery is there.
## `stair`: 1 or 2 if a flight of stairs goes up through this bay (see
## `_build_wall`), `phase` 0 for its lower half and 1 for its upper;
## `open_sill`: the lowest arch has no sill.
## `room`: 1 if a door leads from each gallery into a tower's room, 2 if
## there is also a passage through the wall's foot.
## `trough`: heights over the lowest gallery's floor of the water trough at
## `b0` and `b1` (both 0 for none), and 1 in z if a stretch starts here.
func _bay(b0: float, b1: float, over_gate: bool, stair := 0, phase := 0, open_sill := false, room := 0, trough := Vector3.ZERO) -> void:
	var bm := (b0 + b1) * 0.5
	_in_sector(bm)
	var st := _tool(_stone)
	var inner := R - THICK
	var plain := _behind_tower(bm, -0.6)
	if over_gate:
		_bar(st, inner, R, GATE_TOP, FLOORS[2], b0, b1)
	elif room == 2:
		var door := signf(b1 - b0) * _deg(DOOR_HALF, R)
		_bar(st, inner, R, -1.0, FLOORS[0], b0, bm - door)
		_bar(st, inner, R, -1.0, FLOORS[0], bm + door, b1)
		_bar(st, inner, R, -1.0, 0.0, bm - door, bm + door)
		_bar(st, inner, R, DOOR_TALL, FLOORS[0], bm - door, bm + door)
	else:
		_bar(st, inner, R, -1.0, FLOORS[0], b0, b1)
	for i in 3:
		if over_gate and i < 2:
			continue
		var floor_y: float = FLOORS[i]
		var ceiling: float = (FLOORS[i + 1] if i < 2 else WALK) - SLAB
		# A flight goes up through the ceiling on the city side of the
		# corridor: levels 1 and 3 in the first pair of bays, 2 in the next.
		var flight := (stair == 1 and i != 1) or (stair == 2 and i == 1)
		var lane := inner + PIER
		if flight:
			_bar(st, inner, lane, ceiling, ceiling + SLAB, b0, b1)
			_bar(st, lane + STAIR_WIDE, R, ceiling, ceiling + SLAB, b0, b1)
			var steps := 15
			for k in steps:
				var y := floor_y + 3.0 * phase + 3.0 * (k + 1) / steps
				_bar(st, lane, lane + STAIR_WIDE, floor_y, minf(y, ceiling + SLAB), lerpf(b0, b1, float(k) / steps), lerpf(b0, b1, float(k + 1) / steps))
		else:
			_bar(st, inner, R, ceiling, ceiling + SLAB, b0, b1)
		if over_gate and i == 2:
			# Over the gate the barbican's top galleries come in through the
			# field side.
			_skin_open(st, b0, b1, floor_y, ceiling)
		elif room != 0:
			# A doorway through to the tower's room instead of a slit.
			var door := signf(b1 - b0) * _deg(DOOR_HALF, R)
			_bar(st, R - SKIN, R, floor_y, ceiling, b0, bm - door)
			_bar(st, R - SKIN, R, floor_y, ceiling, bm + door, b1)
			_bar(st, R - SKIN, R, floor_y + DOOR_TALL, ceiling, bm - door, bm + door)
		else:
			_skin(b0, b1, floor_y, ceiling, plain)
		_arcade(st, b0, b1, floor_y, ceiling, not (open_sill and i == 0))
		_limewash(b0, b1, floor_y, ceiling, flight)
	if trough.x > 0.0:
		_trough(b0, b1, FLOORS[0] + trough.x, FLOORS[0] + trough.y, trough.z > 0.5)
	# The wall-walk's parapets.
	_bar(st, inner, inner + PARAPET, WALK, WALK + 1.0, b0, b1)
	if _behind_tower(bm, 0.2) or minf(absf(b0), absf(b1)) < rad_to_deg(asin((BARBICAN_HALF + BARBICAN_WALL + PROUD + 0.3) / R)):
		# Behind a tower, or where the barbican's wall-walk comes in: no
		# parapet across the way.
		_pitch += 3
		return
	var out := R + PROUD
	_bar(st, out - PARAPET, out, WALK - 0.5, WALK + 1.1, b0, b1)
	var fine := _tool(_fine)
	for j in 3:
		var at := lerpf(b0, b1, (j + 0.5) / 3.0)
		var half := _deg(0.22, R)
		for step in 3:
			_bar(fine, R - 0.05, R + PROUD * (step + 1) / 3.0, WALK - 1.7 + 0.55 * step, WALK - 1.15 + 0.55 * step, at - half, at + half)
		if _pitch % 2 == 0:
			var wide := _deg(0.9, R)
			_bar(st, out - PARAPET, out, WALK + 1.1, WALK + 2.5, at - wide, at + wide)
		_pitch += 1


## One bay of the water trough of the lowest gallery: a stone channel over
## the arcade's sill, its water at `y0` at `b0` and `y1` at `b1`, a prop
## under it where it stands clear of the sill, and at the head of a stretch
## the small tank it is filled from.
func _trough(b0: float, b1: float, y0: float, y1: float, head: bool) -> void:
	var st := _tool(_stone)
	var inner := R - THICK
	var floor_y: float = FLOORS[0]
	# The bed and two kerbs, then the water.
	for part: Array in [[0.02, 0.44, -0.22, -0.1], [0.02, 0.1, -0.1, 0.06], [0.36, 0.44, -0.1, 0.06]]:
		var r0: float = inner + float(part[0])
		var r1: float = inner + float(part[1])
		_solid(st, [_p(b0, r0, y0 + float(part[2])), _p(b0, r1, y0 + float(part[2])), _p(b1, r1, y1 + float(part[2])), _p(b1, r0, y1 + float(part[2]))],
				[_p(b0, r0, y0 + float(part[3])), _p(b0, r1, y0 + float(part[3])), _p(b1, r1, y1 + float(part[3])), _p(b1, r0, y1 + float(part[3]))])
	_quad(_tool(_water), _p(b0, inner + 0.1, y0), _p(b0, inner + 0.36, y0), _p(b1, inner + 0.36, y1), _p(b1, inner + 0.1, y1), Vector3.UP)
	var bm := (b0 + b1) * 0.5
	var prop := _deg(0.15, inner)
	var under := (y0 + y1) * 0.5 - 0.22
	if under > floor_y + 0.85:
		_bar(st, inner + 0.05, inner + 0.4, floor_y + 0.8, under, bm - prop, bm + prop)
	if head:
		# A tank against the pier, a hand higher than the trough it fills.
		var turn := signf(b1 - b0)
		var from := b0 + turn * _deg(0.7, inner)
		var to := b0 + turn * _deg(1.7, inner)
		_bar(st, inner + PIER, inner + PIER + 0.7, floor_y, y0 + 0.25, from, to)
		_quad(_tool(_water), _p(from, inner + PIER + 0.08, y0 + 0.2), _p(from, inner + PIER + 0.62, y0 + 0.2), _p(to, inner + PIER + 0.62, y0 + 0.2), _p(to, inner + PIER + 0.08, y0 + 0.2), Vector3.UP)
		_bar(st, inner + 0.3, inner + PIER + 0.1, y0 - 0.05, y0 + 0.08, from + turn * _deg(0.35, inner), from + turn * _deg(0.6, inner))


## Tools for citadel_towers.gd: its inside faces are limewashed and solid.
func _tower_tools() -> Dictionary:
	return {"stone": _tool(_stone), "pale": _tool(_rooms)}


## The field side of a gallery: 3 m of stone with an arrow loop in the
## middle of the bay (see citadel_towers.gd), or `plain`.
func _skin(b0: float, b1: float, floor_y: float, ceiling: float, plain: bool) -> void:
	var flat := func(b: float, r: float) -> Vector2:
		var p := _p(b, r, 0.0)
		return Vector2(p.x, p.z)
	var loop := [] if plain else [Towers.LOOP_SLOT * 0.5, Towers.loop_inside(SKIN), Towers.LOOP_SILL, Towers.LOOP_HEAD]
	Towers._piece(_tower_tools(), Transform3D.IDENTITY, flat.call(b0, R - SKIN), flat.call(b1, R - SKIN), flat.call(b0, R), flat.call(b1, R), floor_y, ceiling, loop)


## The field side of the top gallery over the gate: open where the
## barbican's top galleries meet it.
func _skin_open(st: SurfaceTool, b0: float, b1: float, floor_y: float, ceiling: float) -> void:
	var cuts: Array[float] = []
	for z: float in [-BARBICAN_SPINE - BARBICAN_GALLERY, -BARBICAN_SPINE, BARBICAN_SPINE, BARBICAN_SPINE + BARBICAN_GALLERY]:
		cuts.append(rad_to_deg(asin(-z / R)))
	cuts.sort()
	var lo := minf(b0, b1)
	var hi := maxf(b0, b1)
	for part: Array in [[lo, cuts[0]], [cuts[1], cuts[2]], [cuts[3], hi]]:
		var a := maxf(lo, part[0])
		var b := minf(hi, part[1])
		if b > a:
			_bar(st, R - SKIN, R, floor_y, ceiling, a, b)

## Inside, a gallery is limewashed, or it would be too dark to see along:
## pale faces laid a finger's width over the dark stone of its walls, floor
## and ceiling. The splay of each slit and the arches stay bare.
func _limewash(b0: float, b1: float, floor_y: float, ceiling: float, stairs := false) -> void:
	var st := _tool(_pale)
	var gap := 0.02
	var city := R - THICK + PIER + gap
	var field := R - SKIN - gap
	var bm := (b0 + b1) * 0.5
	var turn := signf(b1 - b0)
	# Where stairs go through, only the part of the floor that is there.
	var floored := city + STAIR_WIDE if stairs else city
	_quad(st, _p(b0, floored, floor_y + gap), _p(b0, field, floor_y + gap), _p(b1, field, floor_y + gap), _p(b1, floored, floor_y + gap), Vector3.UP)
	_quad(st, _p(b0, floored, ceiling - gap), _p(b0, field, ceiling - gap), _p(b1, field, ceiling - gap), _p(b1, floored, ceiling - gap), Vector3.DOWN)
	var inward := -_p(bm, 1.0, 0.0)
	# The field side's own inside face is limewashed by _skin.
	var pier := turn * _deg(0.65, R - THICK)
	_quad(st, _p(b0, city, floor_y), _p(b0 + pier, city, floor_y), _p(b0 + pier, city, ceiling), _p(b0, city, ceiling), -inward)
	_quad(st, _p(b1 - pier, city, floor_y), _p(b1, city, floor_y), _p(b1, city, ceiling), _p(b1 - pier, city, ceiling), -inward)
	_quad(st, _p(b0 + pier, city, ceiling - 0.5), _p(b1 - pier, city, ceiling - 0.5), _p(b1 - pier, city, ceiling), _p(b0 + pier, city, ceiling), -inward)


## The city side of a gallery: half a pier at each end of the bay, a round
## arch between them and a low sill to keep people in.
func _arcade(st: SurfaceTool, b0: float, b1: float, floor_y: float, ceiling: float, sill := true) -> void:
	var inner := R - THICK
	var deep := inner + PIER
	var pier := signf(b1 - b0) * _deg(0.65, inner)
	_bar(st, inner, deep, floor_y, ceiling, b0, b0 + pier)
	_bar(st, inner, deep, floor_y, ceiling, b1 - pier, b1)
	if sill:
		_bar(st, inner, inner + 0.4, floor_y, floor_y + 0.8, b0 + pier, b1 - pier)
	var spring := floor_y + 2.9
	var crown := ceiling - 0.5
	var pieces := 6
	for k in pieces:
		var u0 := -1.0 + 2.0 * k / pieces
		var u1 := -1.0 + 2.0 * (k + 1) / pieces
		var h0 := spring + (crown - spring) * sqrt(1.0 - u0 * u0)
		var h1 := spring + (crown - spring) * sqrt(maxf(0.0, 1.0 - u1 * u1))
		var a := lerpf(b0 + pier, b1 - pier, float(k) / pieces)
		var b := lerpf(b0 + pier, b1 - pier, float(k + 1) / pieces)
		_solid(st, [_p(a, inner, h0), _p(a, deep, h0), _p(b, deep, h1), _p(b, inner, h1)],
				[_p(a, inner, ceiling), _p(a, deep, ceiling), _p(b, deep, ceiling), _p(b, inner, ceiling)])



## A stair from the court behind the main gate up to the lowest gallery,
## against the wall's inner face, on the side `hand` of the gate.
func _court_stair(hand: float) -> void:
	var inner := R - THICK
	var from := _deg(COURT_STAIR_FROM, inner)
	var to := _deg(COURT_STAIR_FROM + COURT_STAIR_RUN, inner)
	var steps := 50
	var first: float = FLOORS[0]
	_in_sector(hand * from)
	var st := _tool(_stone)
	for k in steps:
		_bar(st, inner - 2.6, inner, -0.5, first * (k + 1) / steps, hand * lerpf(from, to, float(k) / steps), hand * lerpf(from, to, float(k + 1) / steps))
	# The landing, and a parapet on the open side all the way up.
	var end := to + _deg(4.6, inner)
	_bar(st, inner - 2.6, inner, -0.5, first, hand * to, hand * end)
	var pieces := 10
	for k in pieces:
		var a := lerpf(from, to, float(k) / pieces)
		var b := lerpf(from, to, float(k + 1) / pieces)
		_solid(st, [_p(hand * a, inner - 2.6, -0.5), _p(hand * a, inner - 2.3, -0.5), _p(hand * b, inner - 2.3, -0.5), _p(hand * b, inner - 2.6, -0.5)],
				[_p(hand * a, inner - 2.6, first * k / pieces + 1.1), _p(hand * a, inner - 2.3, first * k / pieces + 1.1), _p(hand * b, inner - 2.3, first * (k + 1) / pieces + 1.1), _p(hand * b, inner - 2.6, first * (k + 1) / pieces + 1.1)])
	_bar(st, inner - 2.6, inner - 2.3, first, first + 1.1, hand * to, hand * end)
	_bar(st, inner - 2.6, inner, first, first + 1.1, hand * (end - _deg(0.3, inner)), hand * end)


## A pointed head for the gate passage at both of its mouths, the gate's two
## leaves standing open against the wall in the court, and the portcullis
## drawn up into the top of the passage.
func _build_gate_arches() -> void:
	_in_sector(0.0)
	var wood := _tool(_wood)
	var iron := _tool(_dark)
	for hand: float in [-1.0, 1.0]:
		var hinge := GATE_HALF + _deg(0.1, R - THICK)
		_bar(wood, R - THICK - 0.45, R - THICK - 0.05, 0.0, 11.5, hand * hinge, hand * (hinge + _deg(6.9, R - THICK)))
		for band: float in [1.5, 5.5, 9.5]:
			_bar(iron, R - THICK - 0.5, R - THICK - 0.44, band, band + 0.35, hand * hinge, hand * (hinge + _deg(6.9, R - THICK)))
	var grid := R - THICK * 0.5
	var bars := 20
	for k in bars + 1:
		var at := lerpf(-GATE_HALF, GATE_HALF, float(k) / bars)
		var half := _deg(0.07, grid)
		_bar(iron, grid - 0.07, grid + 0.07, 12.6, GATE_TOP, at - half, at + half)
	for k in 6:
		_bar(iron, grid - 0.05, grid + 0.05, 13.2 + k * 0.85, 13.34 + k * 0.85, -GATE_HALF, GATE_HALF)
	var st := _tool(_stone)
	var spring := 11.0
	var pieces := 10
	for face: Array in [[R - 2.5, R], [R - THICK, R - THICK + 2.5]]:
		for k in pieces:
			var u0 := -1.0 + 2.0 * k / pieces
			var u1 := -1.0 + 2.0 * (k + 1) / pieces
			# Two arcs meeting in a point.
			var h0 := spring + (GATE_TOP - 0.3 - spring) * sqrt(1.0 - pow(absf(u0), 1.6))
			var h1 := spring + (GATE_TOP - 0.3 - spring) * sqrt(maxf(0.0, 1.0 - pow(absf(u1), 1.6)))
			var a := GATE_HALF * u0
			var b := GATE_HALF * u1
			_solid(st, [_p(a, face[0], h0), _p(a, face[1], h0), _p(b, face[1], h1), _p(b, face[0], h1)],
					[_p(a, face[0], GATE_TOP), _p(a, face[1], GATE_TOP), _p(b, face[1], GATE_TOP), _p(b, face[0], GATE_TOP)])


# --- The barbican ------------------------------------------------------------

## The barbican's measures: how far out its passage reaches from the wall's
## face (50 m), half the passage's width, its walls' thickness at street
## level, the height of the passage and of the walk on its roof, and its
## two towers.
const BARBICAN_LONG := 50.0
const BARBICAN_HALF := 5.0
const BARBICAN_WALL := 4.0
const BARBICAN_HIGH := 9.0
## Over the passage it is built as the wall is: a spine down the middle
## (half its width), and either side of it a gallery of this width on each
## of the wall's floors, behind 3 m of wall with arrow loops.
const BARBICAN_SPINE := 1.0
const BARBICAN_GALLERY := 5.0
## Its walls are as high as the city's own: the wall-walk runs out along it.
const BARBICAN_WALK := WALK
## Its two towers are the size of the wall's own; the gatehouse between
## them is roofed at the floor below their deck.
const BARBICAN_TOWER := TOWER_RADIUS
const BARBICAN_TOWER_FLOOR := TOWER_FLOOR
const BARBICAN_GATEHOUSE := 33.25
## The stair turret on each flank, half way along.
const BARBICAN_TURRET := 5.5
const BARBICAN_TURRET_FLOOR := WALK + 3.2
## Ribs across the tunnel: the first this far in from the wall, then one
## every so many metres; shafts from the roof every so many metres.
const BARBICAN_RIB_FIRST := 6.0
const BARBICAN_RIB_EVERY := 9.0
const BARBICAN_SHAFT_EVERY := 13.0


## A box between two corners, in the world's own axes.
static func _box(st: SurfaceTool, lo: Vector3, hi: Vector3) -> void:
	_solid(st, [Vector3(lo.x, lo.y, lo.z), Vector3(hi.x, lo.y, lo.z), Vector3(hi.x, lo.y, hi.z), Vector3(lo.x, lo.y, hi.z)],
			[Vector3(lo.x, hi.y, lo.z), Vector3(hi.x, hi.y, lo.z), Vector3(hi.x, hi.y, hi.z), Vector3(lo.x, hi.y, hi.z)])


## A box from `lo` to `hi` across the barbican (z from -z1 to z1) with a
## square hole of half-width 0.7 at each of `holes` (x) round its middle.
static func _holed_slab(st: SurfaceTool, x0: float, x1: float, y0: float, y1: float, z1: float, holes: Array[float]) -> void:
	var from := x0
	for hole in holes + [x1 + 0.7]:
		_box(st, Vector3(from, y0, -z1), Vector3(minf(hole - 0.7, x1), y1, z1))
		if hole < x1:
			for hand: float in [-1.0, 1.0]:
				_box(st, Vector3(hole - 0.7, y0, minf(hand * 0.7, hand * z1)), Vector3(hole + 0.7, y1, maxf(hand * 0.7, hand * z1)))
		from = hole + 0.7


## Where the barbican's outer mouth is: for whoever lays things before the gate.
func barbican_mouth() -> Vector3:
	return Vector3(barbican_front(), 0.0, 0.0)


## How far east of the city's centre the barbican's outer face stands: the
## roads of the plain are brought together before it (citadel_land.gd).
static func barbican_front() -> float:
	return R + BARBICAN_LONG + BARBICAN_WALL


## Middle of the barbican's tower on side `hand` (+1 south, -1 north).
static func _barbican_tower_at(hand: float) -> Vector3:
	return Vector3(R + BARBICAN_LONG + BARBICAN_WALL * 0.5, 0.0, hand * (BARBICAN_HALF + BARBICAN_WALL + BARBICAN_TOWER - 1.5))


static func _barbican_turret_at(hand: float) -> Vector3:
	return Vector3(R + BARBICAN_LONG * 0.5, 0.0, hand * (BARBICAN_HALF + BARBICAN_WALL + BARBICAN_TURRET - 2.2))


## The angle (from +x towards -z, as citadel_towers.gd counts it for a
## tower looking east) of the doorway from the barbican's last bay into its
## tower on side `hand`, on the tower's 24 pieces.
static func _barbican_tower_door(hand: float) -> float:
	var c := _barbican_tower_at(hand)
	var to := Vector3(R + BARBICAN_LONG - 2.0, 0.0, hand * (BARBICAN_SPINE + BARBICAN_GALLERY + SKIN * 0.5)) - c
	var angle := atan2(-to.z, to.x)
	return roundf(angle / (TAU / 24)) * TAU / 24


func _build_barbican() -> void:
	_in_sector(0.0)
	var st := _tool(_stone)
	var fine := _tool(_fine)
	var dark := _tool(_dark)
	var pale := _tool(_pale)
	var t := _tower_tools()
	var x0 := R - 0.1
	var x1 := R + BARBICAN_LONG
	var outer := BARBICAN_HALF + BARBICAN_WALL
	var gallery_in := BARBICAN_SPINE + BARBICAN_GALLERY
	var holes: Array[float] = []
	var at := R + BARBICAN_SHAFT_EVERY
	while at < x1 - 6.0:
		holes.append(at)
		at += BARBICAN_SHAFT_EVERY
	# The flanks of the passage up to the lowest gallery's floor, and the
	# passage's roof with the shafts' holes in it.
	for hand: float in [-1.0, 1.0]:
		_box(st, Vector3(x0, -0.5, minf(hand * BARBICAN_HALF, hand * outer)), Vector3(x1, FLOORS[0], maxf(hand * BARBICAN_HALF, hand * outer)))
	_holed_slab(st, x0, x1, BARBICAN_HIGH, FLOORS[0], BARBICAN_HALF, holes)
	# Above: the galleries, back to back either side of the spine.
	var bays := roundi((x1 - x0) / BAY)
	var gate_tower_x := TOWER_AT * cos(deg_to_rad(_gate_towers[0]))
	var clear_of_gate_tower := gate_tower_x + sqrt(maxf(0.0, GATE_TOWER_RADIUS * GATE_TOWER_RADIUS - pow(GATE_TOWER_OFF - outer - PROUD, 2.0))) + 0.6
	for i in 3:
		var floor_y: float = FLOORS[i]
		var ceiling: float = (FLOORS[i + 1] if i < 2 else WALK) - SLAB
		_holed_slab(st, x0, x1, ceiling, ceiling + SLAB, outer, holes)
		# The spine, with the shafts going down through it.
		_holed_slab(st, x0, x1, floor_y, ceiling, BARBICAN_SPINE, holes)
		for hand: float in [-1.0, 1.0]:
			var turret_x := _barbican_turret_at(hand).x
			var door_x := _barbican_tower_at(hand).x + BARBICAN_TOWER * cos(_barbican_tower_door(hand))
			door_x = minf(door_x, x1 - DOOR_HALF - 0.1)
			for k in bays:
				var xa := lerpf(x0, x1, float(k) / bays)
				var xb := lerpf(x0, x1, float(k + 1) / bays)
				var xm := (xa + xb) * 0.5
				var opening := [Towers.LOOP_SLOT * 0.5, Towers.loop_inside(SKIN), Towers.LOOP_SILL, Towers.LOOP_HEAD]
				var door := [DOOR_HALF, DOOR_HALF, 0.0, Towers.DOOR_TALL]
				if xa <= gate_tower_x and xb > gate_tower_x:
					# Into the gate's tower.
					opening = door
				elif xa <= turret_x and xb > turret_x:
					opening = door
				elif xb < clear_of_gate_tower or absf(xm - turret_x) < BARBICAN_TURRET + 1.0:
					opening = []
				if k == bays - 1:
					# The last bay: a doorway into the tower at the end.
					var d0 := door_x - DOOR_HALF - 0.3
					var d1 := door_x + DOOR_HALF + 0.3
					_barbican_skin(t, hand, xa, d0, floor_y, ceiling, [])
					_barbican_skin(t, hand, d1, xb, floor_y, ceiling, [])
					xa = maxf(xa, d0)
					xb = minf(xb, d1)
					opening = door
				_barbican_skin(t, hand, xa, xb, floor_y, ceiling, opening)
			# Limewash: floor, ceiling and the spine's face.
			var zs := hand * BARBICAN_SPINE
			var zg := hand * gallery_in
			_quad(pale, Vector3(x0, floor_y + 0.02, zs), Vector3(x1, floor_y + 0.02, zs), Vector3(x1, floor_y + 0.02, zg), Vector3(x0, floor_y + 0.02, zg), Vector3.UP)
			_quad(pale, Vector3(x0, ceiling - 0.02, zs), Vector3(x1, ceiling - 0.02, zs), Vector3(x1, ceiling - 0.02, zg), Vector3(x0, ceiling - 0.02, zg), Vector3.DOWN)
			var from := x0
			for hole in holes + [x1 + 0.7]:
				var z := hand * (BARBICAN_SPINE + 0.02)
				_quad(pale, Vector3(from, floor_y, z), Vector3(minf(hole - 0.7, x1), floor_y, z), Vector3(minf(hole - 0.7, x1), ceiling, z), Vector3(from, ceiling, z), Vector3(0.0, 0.0, hand))
				from = hole + 0.7
	# The walk on top: kerbs round the shafts' holes.
	for hole in holes:
		for edge: Array in [[-0.9, -0.7, -0.9, 0.9], [0.7, 0.9, -0.9, 0.9], [-0.7, 0.7, -0.9, -0.7], [-0.7, 0.7, 0.7, 0.9]]:
			_box(st, Vector3(hole + float(edge[0]), BARBICAN_WALK, float(edge[2])), Vector3(hole + float(edge[1]), BARBICAN_WALK + 0.5, float(edge[3])))
	# A paved floor from the apron out to the mouth, falling to the road.
	_solid(st, [Vector3(R + 24.0, -0.6, -BARBICAN_HALF), Vector3(x1 + BARBICAN_WALL + 2.0, -0.6, -BARBICAN_HALF), Vector3(x1 + BARBICAN_WALL + 2.0, -0.6, BARBICAN_HALF), Vector3(R + 24.0, -0.6, BARBICAN_HALF)],
			[Vector3(R + 24.0, 0.02, -BARBICAN_HALF), Vector3(x1 + BARBICAN_WALL + 2.0, -0.2, -BARBICAN_HALF), Vector3(x1 + BARBICAN_WALL + 2.0, -0.2, BARBICAN_HALF), Vector3(R + 24.0, 0.02, BARBICAN_HALF)])
	# A paved court before the mouth, where the roads of the plain meet.
	var court := barbican_front()
	_solid(st, [Vector3(court, -0.6, -9.0), Vector3(court + 12.0, -0.6, -15.0), Vector3(court + 24.0, -0.6, -9.0), Vector3(court + 24.0, -0.6, 9.0), Vector3(court + 12.0, -0.6, 15.0), Vector3(court, -0.6, 9.0)],
			[Vector3(court, -0.16, -9.0), Vector3(court + 12.0, -0.14, -15.0), Vector3(court + 24.0, -0.16, -9.0), Vector3(court + 24.0, -0.16, 9.0), Vector3(court + 12.0, -0.14, 15.0), Vector3(court, -0.16, 9.0)])
	# No grass grows in it or under its towers.
	var bare: Array = map.get_meta("no_cover", [])
	bare.append(Rect2(R - 12.0, -outer - 2.0 * BARBICAN_TOWER, BARBICAN_LONG + 46.0, 2.0 * outer + 4.0 * BARBICAN_TOWER))
	map.set_meta("no_cover", bare)
	# Inside the passage it is limewashed like the galleries, and lit.
	for hand: float in [-1.0, 1.0]:
		var z := hand * (BARBICAN_HALF - 0.02)
		_quad(pale, Vector3(x0, 0.0, z), Vector3(x1, 0.0, z), Vector3(x1, BARBICAN_HIGH, z), Vector3(x0, BARBICAN_HIGH, z), Vector3(0.0, 0.0, -hand))
	var lit_from := x0
	for hole in holes + [x1 + 0.7]:
		_quad(pale, Vector3(lit_from, BARBICAN_HIGH - 0.02, -BARBICAN_HALF), Vector3(minf(hole - 0.7, x1), BARBICAN_HIGH - 0.02, -BARBICAN_HALF), Vector3(minf(hole - 0.7, x1), BARBICAN_HIGH - 0.02, BARBICAN_HALF), Vector3(lit_from, BARBICAN_HIGH - 0.02, BARBICAN_HALF), Vector3.DOWN)
		lit_from = hole + 0.7
	# Ribs across the tunnel: a pier against each wall, a haunch, and a beam
	# of stone under the vault. There is room to fly under and between them.
	var rib := x0 + BARBICAN_RIB_FIRST
	while rib < x1 - 2.0:
		for hand: float in [-1.0, 1.0]:
			_box(st, Vector3(rib - 0.4, -0.2, minf(hand * (BARBICAN_HALF - 0.55), hand * BARBICAN_HALF)), Vector3(rib + 0.4, 6.4, maxf(hand * (BARBICAN_HALF - 0.55), hand * BARBICAN_HALF)))
			_box(st, Vector3(rib - 0.4, 6.4, minf(hand * (BARBICAN_HALF - 1.5), hand * BARBICAN_HALF)), Vector3(rib + 0.4, 7.6, maxf(hand * (BARBICAN_HALF - 1.5), hand * BARBICAN_HALF)))
			_box(st, Vector3(rib - 0.4, 7.6, minf(hand * (BARBICAN_HALF - 2.8), hand * BARBICAN_HALF)), Vector3(rib + 0.4, 8.3, maxf(hand * (BARBICAN_HALF - 2.8), hand * BARBICAN_HALF)))
		_box(st, Vector3(rib - 0.4, 8.3, -BARBICAN_HALF), Vector3(rib + 0.4, BARBICAN_HIGH, BARBICAN_HALF))
		rib += BARBICAN_RIB_EVERY
	# A second portcullis half way along, drawn up into the vault.
	var inner_grid := x0 + BARBICAN_LONG * 0.5 + 2.0
	for n in 15:
		var z := lerpf(-BARBICAN_HALF, BARBICAN_HALF, n / 14.0)
		_box(dark, Vector3(inner_grid - 0.07, 7.3, z - 0.07), Vector3(inner_grid + 0.07, BARBICAN_HIGH, z + 0.07))
	_box(dark, Vector3(inner_grid - 0.05, 7.7, -BARBICAN_HALF), Vector3(inner_grid + 0.05, 7.84, BARBICAN_HALF))
	var lamps := 5
	for n in lamps:
		var lamp := OmniLight3D.new()
		lamp.position = Vector3(lerpf(x0 + 4.5, x1 - 4.5, float(n) / (lamps - 1)), BARBICAN_HIGH - 2.6, 0.0)
		lamp.omni_range = 16.0
		lamp.light_energy = 2.2
		lamp.light_color = Color(1.0, 0.75, 0.42)
		lamp.shadow_enabled = false
		lamp.distance_fade_enabled = true
		lamp.distance_fade_begin = 160.0
		lamp.distance_fade_length = 40.0
		root.add_child(lamp)
		for hand: float in [-1.0, 1.0]:
			_box(dark, Vector3(lamp.position.x - 0.12, 5.9, minf(hand * (BARBICAN_HALF - 0.3), hand * BARBICAN_HALF)), Vector3(lamp.position.x + 0.12, 6.3, maxf(hand * (BARBICAN_HALF - 0.3), hand * BARBICAN_HALF)))
	# The flanks: a sloped foot past the gate's towers, and the stair turret
	# half way along, which joins the galleries and the walk.
	for hand: float in [-1.0, 1.0]:
		var face := hand * outer
		_quad(st, Vector3(clear_of_gate_tower, -1.0, face + hand * 1.6), Vector3(x1, -1.0, face + hand * 1.6), Vector3(x1, 7.0, face), Vector3(clear_of_gate_tower, 7.0, face), Vector3(0.0, 0.3, hand))
		var turret := _barbican_turret_at(hand)
		var inward := hand * PI * 0.5
		var doors := []
		for y: float in [FLOORS[0], FLOORS[1], FLOORS[2], WALK]:
			doors.append([inward, y, 0.9, Towers.DOOR_TALL])
		Towers.build(t, {"centre": turret, "u": Vector3(1, 0, 0), "radius": BARBICAN_TURRET, "thick": 1.5, "sides": 12,
				"foot": -1.0, "floors": [FLOORS[0], FLOORS[1], FLOORS[2], WALK, BARBICAN_TURRET_FLOOR], "ground": 0.0,
				"doors": doors, "stair_to": WALK, "stair_exit": inward, "loops_from": FLOORS[0], "window_from": WALK})
		_crown(turret, Vector3(1, 0, 0), BARBICAN_TURRET, BARBICAN_TURRET_FLOOR, 1.2, 12)
	# Parapets with merlons along both sides of the walk, on corbels, from
	# past the gate's towers; the turrets have their own.
	var pitches := roundi(BARBICAN_LONG / 1.5)
	for hand: float in [-1.0, 1.0]:
		var face := hand * outer
		var z_in := face + hand * (PROUD - PARAPET)
		var z_out := face + hand * PROUD
		var turret_x := _barbican_turret_at(hand).x
		for n in pitches:
			var xa := lerpf(x0, x1, float(n) / pitches)
			var xb := lerpf(x0, x1, float(n + 1) / pitches)
			var x := (xa + xb) * 0.5
			if xa < clear_of_gate_tower or absf(x - turret_x) < BARBICAN_TURRET + 0.4:
				continue
			_box(st, Vector3(xa, BARBICAN_WALK - 0.5, minf(z_in, z_out)), Vector3(xb, BARBICAN_WALK + 1.1, maxf(z_in, z_out)))
			for step in 3:
				_box(fine, Vector3(x - 0.22, BARBICAN_WALK - 1.7 + 0.55 * step, minf(face, face + hand * PROUD * (step + 1) / 3.0)),
						Vector3(x + 0.22, BARBICAN_WALK - 1.15 + 0.55 * step, maxf(face, face + hand * PROUD * (step + 1) / 3.0)))
			if n % 2 == 0:
				_box(st, Vector3(x - 0.9, BARBICAN_WALK + 1.1, minf(z_in, z_out)), Vector3(x + 0.9, BARBICAN_WALK + 2.5, maxf(z_in, z_out)))
	# The outer gatehouse: a wall across the end with the gateway in it
	# under a pointed head, a hollow round tower either side (a guard room
	# off the passage, doorways from the galleries, the walk and the
	# gatehouse's roof), and the portcullis drawn up.
	var front := x1 + BARBICAN_WALL
	_box(st, Vector3(x1, BARBICAN_HIGH, -outer), Vector3(front, BARBICAN_GATEHOUSE, outer))
	for hand: float in [-1.0, 1.0]:
		var c := _barbican_tower_at(hand)
		var z0 := minf(hand * BARBICAN_HALF, hand * outer)
		var z1 := maxf(hand * BARBICAN_HALF, hand * outer)
		# The flank of the gateway, with the guard room's door through it.
		_box(st, Vector3(x1, -0.5, z0), Vector3(c.x - DOOR_HALF, BARBICAN_HIGH, z1))
		_box(st, Vector3(c.x + DOOR_HALF, -0.5, z0), Vector3(front, BARBICAN_HIGH, z1))
		_box(st, Vector3(c.x - DOOR_HALF, Towers.DOOR_TALL, z0), Vector3(c.x + DOOR_HALF, BARBICAN_HIGH, z1))
		var inward := hand * PI * 0.5
		var gallery := _barbican_tower_door(hand)
		var doors := [[inward, 0.0, DOOR_HALF, Towers.DOOR_TALL], [inward, BARBICAN_GATEHOUSE, DOOR_HALF, Towers.DOOR_TALL]]
		for y: float in [FLOORS[0], FLOORS[1], FLOORS[2], WALK]:
			doors.append([gallery, y, DOOR_HALF, Towers.DOOR_TALL])
		Towers.build(t, {"centre": c, "u": Vector3(1, 0, 0), "radius": BARBICAN_TOWER, "thick": TOWER_SHELL,
				"foot": -1.0, "floors": [0.0, FLOORS[0], FLOORS[1], FLOORS[2], WALK, BARBICAN_GATEHOUSE, BARBICAN_TOWER_FLOOR],
				"doors": doors, "stair": -hand * PI / 3.0, "loops_from": 7.0, "window_from": WALK})
		_batter(c, Vector3(1, 0, 0), BARBICAN_TOWER, PI)
		_crown(c, Vector3(1, 0, 0), BARBICAN_TOWER, BARBICAN_TOWER_FLOOR)
	var pieces := 8
	for k in pieces:
		var u0 := -1.0 + 2.0 * k / pieces
		var u1 := -1.0 + 2.0 * (k + 1) / pieces
		var h0 := 5.5 + (BARBICAN_HIGH - 0.2 - 5.5) * sqrt(1.0 - pow(absf(u0), 1.6))
		var h1 := 5.5 + (BARBICAN_HIGH - 0.2 - 5.5) * sqrt(maxf(0.0, 1.0 - pow(absf(u1), 1.6)))
		_solid(st, [Vector3(front - 1.2, h0, u0 * BARBICAN_HALF), Vector3(front, h0, u0 * BARBICAN_HALF), Vector3(front, h1, u1 * BARBICAN_HALF), Vector3(front - 1.2, h1, u1 * BARBICAN_HALF)],
				[Vector3(front - 1.2, BARBICAN_HIGH, u0 * BARBICAN_HALF), Vector3(front, BARBICAN_HIGH, u0 * BARBICAN_HALF), Vector3(front, BARBICAN_HIGH, u1 * BARBICAN_HALF), Vector3(front - 1.2, BARBICAN_HIGH, u1 * BARBICAN_HALF)])
	# Merlons across the gatehouse's front.
	for n in 7:
		var z := (n - 3) * 2.6
		_box(st, Vector3(front - PARAPET, BARBICAN_GATEHOUSE, z - 0.8), Vector3(front, BARBICAN_GATEHOUSE + 1.4, z + 0.8))
	var grid := x1 + BARBICAN_WALL * 0.5
	for n in 15:
		var z := lerpf(-BARBICAN_HALF, BARBICAN_HALF, n / 14.0)
		_box(dark, Vector3(grid - 0.07, 6.6, z - 0.07), Vector3(grid + 0.07, BARBICAN_HIGH, z + 0.07))
	for row: float in [7.2, 8.1]:
		_box(dark, Vector3(grid - 0.05, row, -BARBICAN_HALF), Vector3(grid + 0.05, row + 0.14, BARBICAN_HALF))


## One bay of a barbican gallery's outer wall on side `hand`, from x `xa`
## to `xb`: 3 m of stone with `opening` (see citadel_towers.gd) in it.
func _barbican_skin(t: Dictionary, hand: float, xa: float, xb: float, floor_y: float, ceiling: float, opening: Array) -> void:
	if xb <= xa:
		return
	var z_in := hand * (BARBICAN_SPINE + BARBICAN_GALLERY)
	var z_out := hand * (BARBICAN_HALF + BARBICAN_WALL)
	Towers._piece(t, Transform3D.IDENTITY, Vector2(xa, z_in), Vector2(xb, z_in), Vector2(xa, z_out), Vector2(xb, z_out), floor_y, ceiling, opening)


# --- Towers ------------------------------------------------------------------

## A sloped foot round a round tower at `centre` looking along `u`, over
## the angles within `reach` of straight out.
func _batter(centre: Vector3, u: Vector3, radius: float, reach: float) -> void:
	var st := _tool(_stone)
	var v := Vector3.UP.cross(u)
	var at := func(angle: float, rad: float, y: float) -> Vector3:
		return centre + (u * cos(angle) + v * sin(angle)) * rad + Vector3(0.0, y, 0.0)
	var sides := 40
	for k in sides:
		var a := -reach + 2.0 * reach * k / sides
		var b := -reach + 2.0 * reach * (k + 1) / sides
		_quad(st, at.call(a, radius + 1.6, -1.0), at.call(b, radius + 1.6, -1.0), at.call(b, radius, 7.0), at.call(a, radius, 7.0), at.call((a + b) * 0.5, 1.0, 0.0) - centre)


## The top of a round tower: a parapet standing out on corbels round the
## deck at `floor_y`, merlons on it, and a slate cone on a low drum set
## back from the parapet, with a doorway in the drum to the stair.
func _crown(centre: Vector3, u: Vector3, radius: float, floor_y: float, set_back := 2.4, round := 24) -> void:
	var st := _tool(_stone)
	var v := Vector3.UP.cross(u)
	var at := func(angle: float, rad: float, y: float) -> Vector3:
		return centre + (u * cos(angle) + v * sin(angle)) * rad + Vector3(0.0, y, 0.0)
	var count := roundi(TAU * radius / 1.45 / 2.0) * 2
	var fine := _tool(_fine)
	for k in count:
		var a := TAU * k / count
		var b := TAU * (k + 1) / count
		_ring_piece(st, at, a, b, radius + PROUD - PARAPET, radius + PROUD, floor_y - 0.5, floor_y + 1.1)
		var mid := (a + b) * 0.5
		var half := 0.22 / radius
		for step in 3:
			_ring_piece(fine, at, mid - half, mid + half, radius - 0.05, radius + PROUD * (step + 1) / 3.0, floor_y - 1.7 + 0.55 * step, floor_y - 1.15 + 0.55 * step)
		if k % 2 == 0:
			var wide := 0.9 / radius
			_ring_piece(st, at, mid - wide, mid + wide, radius + PROUD - PARAPET, radius + PROUD, floor_y + 1.1, floor_y + 2.5)
	var slate := _tool(_slate)
	var drum := radius - set_back
	var eaves := radius - set_back + 0.9
	var eaves_y := floor_y + 2.5
	var tip: Vector3 = at.call(0.0, 0.0, eaves_y + radius * 1.1)
	var frame := Transform3D(Basis(u, Vector3.UP, v), centre)
	var door := func(k: int, s: int) -> Array:
		return [0.6, 0.6, 0.0, 2.2] if s == 1 and k == 0 else []
	Towers._ring(_tower_tools(), frame, Vector2.ZERO, round, 0.0, drum - 0.4, drum, [floor_y - 0.001, floor_y, eaves_y], door)
	for k in round:
		var a := TAU * k / round
		var b := TAU * (k + 1) / round
		var out: Vector3 = at.call((a + b) * 0.5, 1.0, 0.0) - centre
		_tri(slate, at.call(a, eaves, eaves_y), at.call(b, eaves, eaves_y), tip, out + Vector3.UP)
		_tri(slate, at.call(0.0, 0.0, eaves_y), at.call(a, eaves, eaves_y), at.call(b, eaves, eaves_y), Vector3.DOWN)


## A round tower on the outer wall at `bearing`, hollow (citadel_towers.gd):
## below the wall-walk only the part of it that stands proud of the wall
## (the wall and its galleries run on behind, with a doorway into the tower
## from each, and from the city through the wall's foot), above it the
## whole drum, which the wall-walk passes through by two doorways; floors at
## the street, at each gallery, at the wall-walk and between it and the
## deck at `floor_y`; a newel stair from the bottom to the top. Then a
## parapet on corbels round the deck, and a roof.
func _tower(bearing: float, radius: float, floor_y: float) -> void:
	_in_sector(bearing)
	var centre := _p(bearing, TOWER_AT, 0.0)
	var u := _p(bearing, 1.0, 0.0)
	var floors: Array = [0.0, FLOORS[0], FLOORS[1], FLOORS[2], WALK]
	var upper := maxi(1, roundi((floor_y - WALK) / 5.5))
	for n in range(1, upper + 1):
		floors.append(lerpf(WALK, floor_y, float(n) / upper))
	# The wall-walk goes in and out through the tower's flanks: a passage
	# 2 x `PASSAGE_HALF` wide along the field half of the walk, against the
	# wall's face, and the pieces of shell it crosses are left out up to the
	# passage's height (two a side). Along the walk's middle it would cross
	# the shell at a slant, nearly along it, and take four pieces a side:
	# the whole back of the tower, which would stand on a post.
	var walk := R - TOWER_AT - PASSAGE_HALF
	var crossing: Array[float] = []
	for r: float in [radius - TOWER_SHELL, radius]:
		for off: float in [walk - PASSAGE_HALF, walk + PASSAGE_HALF]:
			crossing.append(acos(clampf(off / r, -1.0, 1.0)))
	var piece := TAU / 24
	var doors := []
	for k in 13:
		var at := k * piece
		if at + piece * 0.5 > crossing.min() and at - piece * 0.5 < crossing.max():
			doors.append([at, WALK, radius, PASSAGE_HEIGHT])
			doors.append([-at, WALK, radius, PASSAGE_HEIGHT])
	if radius == GATE_TOWER_RADIUS:
		# The gate's towers open into the barbican's galleries and walk.
		var inward := -signf(bearing) * PI * 0.5
		for y: float in [FLOORS[0], FLOORS[1], FLOORS[2], WALK]:
			doors.append([inward, y, DOOR_HALF, Towers.DOOR_TALL])
	Towers.build(_tower_tools(), {"centre": centre, "u": u, "radius": radius, "thick": TOWER_SHELL,
			"foot": -1.0, "floors": floors, "doors": doors, "face": R - TOWER_AT, "clip_to": WALK,
			"stair": PI / 3.0, "loops_from": 7.0, "window_from": WALK})
	_passage_sides(centre, u, radius, walk, doors)
	var face := R - 0.4
	var meets := acos(clampf((face * face - TOWER_AT * TOWER_AT - radius * radius) / (2.0 * TOWER_AT * radius), -1.0, 1.0))
	_batter(centre, u, radius, meets)
	_crown(centre, u, radius, floor_y)


## The passage's doorways are whole pieces of the shell left out, wider than
## the passage: what of them lies either side of it is walled up again, so
## the doorway is the passage's width. On the field side it would otherwise
## open past the walk's edge, down to the ground. The field side's wall
## stands a little into the passage, over the walk's curved edge.
func _passage_sides(centre: Vector3, u: Vector3, radius: float, walk: float, doors: Array) -> void:
	var t := _tower_tools()
	var frame := Transform3D(Basis(u, Vector3.UP, Vector3.UP.cross(u)), centre)
	var half_seg := PI / 24
	var inner := radius - TOWER_SHELL
	var inner_line := inner * cos(half_seg)
	var big := 100.0
	var field := walk + PASSAGE_HALF - 0.25
	var city := walk - PASSAGE_HALF
	var sides := [PackedVector2Array([Vector2(field, -big), Vector2(big, -big), Vector2(big, big), Vector2(field, big)]),
			PackedVector2Array([Vector2(-big, -big), Vector2(city, -big), Vector2(city, big), Vector2(-big, big)])]
	for d: Array in doors:
		# The passage's doorways only (not a gate tower's doors).
		if absf(float(d[1]) - WALK) > 0.05 or float(d[2]) < radius - 0.01:
			continue
		var at: float = d[0]
		var piece := PackedVector2Array([Vector2.from_angle(at - half_seg) * inner, Vector2.from_angle(at + half_seg) * inner,
				Vector2.from_angle(at + half_seg) * radius, Vector2.from_angle(at - half_seg) * radius])
		var dir := Vector2.from_angle(at)
		for side: PackedVector2Array in sides:
			for poly: PackedVector2Array in Geometry2D.intersect_polygons(piece, side):
				var mid := Vector2.ZERO
				for p in poly:
					mid += p / poly.size()
				for k in poly.size():
					var p: Vector2 = poly[k]
					var q: Vector2 = poly[(k + 1) % poly.size()]
					if p.distance_to(q) < 0.001:
						continue
					# The shell's inside face is limewashed.
					var inside := absf(p.dot(dir) - inner_line) < 0.01 and absf(q.dot(dir) - inner_line) < 0.01
					var e := (p + q) * 0.5 - mid
					Towers._quad(t["pale"] if inside else t["stone"], frame * Vector3(p.x, WALK, p.y), frame * Vector3(q.x, WALK, q.y),
							frame * Vector3(q.x, WALK + PASSAGE_HEIGHT, q.y), frame * Vector3(p.x, WALK + PASSAGE_HEIGHT, p.y), frame.basis * Vector3(e.x, 0.0, e.y))


## The towers either side of gates 2 to 6: the greybox has them as blocks
## ("tower_blocks"), 6 m square and 17 m high, standing on the tier inside
## the wall. Built here square and hollow, a little in from the block so
## that their inside is clear of the wall: a doorway from the street, a
## newel stair filling the inside up to a doorway on to the wall-walk, arrow
## loops, and a deck with merlons on top.
func _build_inner_towers() -> void:
	var model: Node3D = map.get("model")
	var node := model.find_child("tower_blocks", true, false) as MeshInstance3D
	if node == null:
		return
	node.visible = false
	node.add_to_group("no_collision")
	for box: Dictionary in map.call("_boxes", node):
		var foot: Vector3 = box["center"]
		var top: float = foot.y + float(box["height"])
		var inward := -Vector3(foot.x, 0.0, foot.z).normalized()
		_in_sector(rad_to_deg(atan2(-foot.z, foot.x)))
		var shift := 0.8
		var centre := Vector3(foot.x, 0.0, foot.z) + inward * shift
		var half := float(box["half_short"])
		var walk := foot.y + 10.0
		Towers.build(_tower_tools(), {"centre": centre, "u": inward, "radius": half, "thick": 1.2, "sides": 4,
				"foot": foot.y - 0.3, "floors": [foot.y, walk, top], "ground": foot.y,
				"doors": [[0.0, foot.y, 0.9, 2.6], [PI, walk, 0.9, 2.6]], "face": -(half - 1.2), "clip_to": walk,
				"stair_to": walk, "stair_exits": [0.0, PI], "loops_from": foot.y + 1.0})
		# Merlons round the deck.
		var st := _tool(_stone)
		var side := Vector3.UP.cross(inward)
		for k in 4:
			var out := inward.rotated(Vector3.UP, k * PI * 0.5)
			var along := out.rotated(Vector3.UP, PI * 0.5)
			for n in 3:
				var m := centre + out * (half - 0.25) + along * (n - 1) * 2.0 + Vector3.UP * top
				_solid(st, [m - along * 0.6 - out * 0.25, m - along * 0.6 + out * 0.25, m + along * 0.6 + out * 0.25, m + along * 0.6 - out * 0.25],
						[m - along * 0.6 - out * 0.25 + Vector3.UP * 1.4, m - along * 0.6 + out * 0.25 + Vector3.UP * 1.4, m + along * 0.6 + out * 0.25 + Vector3.UP * 1.4, m + along * 0.6 - out * 0.25 + Vector3.UP * 1.4])


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, out: Vector3) -> void:
	var n := (c - a).cross(b - a)
	if n.dot(out) < 0.0:
		var swap := b
		b = c
		c = swap
		n = -n
	st.set_normal(n.normalized())
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)


## A piece of a ring round a tower: between two angles, two radii and two
## heights. `at` gives a point of the tower from angle, radius and height.
static func _ring_piece(st: SurfaceTool, at: Callable, a: float, b: float, r0: float, r1: float, y0: float, y1: float) -> void:
	_solid(st, [at.call(a, r0, y0), at.call(a, r1, y0), at.call(b, r1, y0), at.call(b, r0, y0)],
			[at.call(a, r0, y1), at.call(a, r1, y1), at.call(b, r1, y1), at.call(b, r0, y1)])


func _commit() -> void:
	var stone: ShaderMaterial = map.call("_stone_mat", Color(0.24, 0.24, 0.26), Color(0.36, 0.36, 0.37), Vector2(3.4, 1.7), 2.0)
	var limewash: ShaderMaterial = map.call("_stone_mat", Color(0.66, 0.64, 0.58), Color(0.50, 0.48, 0.44), Vector2(3.4, 1.7), 2.0)
	var slate := StandardMaterial3D.new()
	slate.albedo_color = Color(0.10, 0.12, 0.16)
	slate.roughness = 0.55
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.01, 0.01, 0.012)
	dark.roughness = 1.0
	var timber := StandardMaterial3D.new()
	timber.albedo_color = Color(0.22, 0.14, 0.08)
	timber.roughness = 0.8
	var water := StandardMaterial3D.new()
	water.albedo_color = Color(0.10, 0.26, 0.32)
	water.roughness = 0.08
	water.metallic = 0.3
	var triangles := 0
	for set: Array in [[_stone, "Wall", stone, true], [_fine, "Corbels", stone, false], [_slate, "Roofs", slate, true], [_dark, "Slits", dark, false], [_pale, "Limewash", limewash, false], [_wood, "Doors", timber, false], [_rooms, "Rooms", limewash, true], [_water, "Trough_water", water, false]]:
		var tools: Dictionary = set[0]
		for sector: int in tools:
			var mesh: ArrayMesh = (tools[sector] as SurfaceTool).commit()
			if mesh == null or mesh.get_surface_count() == 0:
				continue
			triangles += mesh.get_faces().size() / 3
			var node := MeshInstance3D.new()
			node.name = "%s_%d" % [set[1], sector]
			node.mesh = mesh
			node.material_override = set[2]
			if not set[3]:
				node.add_to_group("no_collision")
			if set[1] == "Corbels":
				node.visibility_range_end = FINE_REACH
				node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if set[1] == "Slits" or set[1] == "Limewash" or set[1] == "Trough_water":
				node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(node)
	print("citadel: outer wall with %d towers, %d triangles" % [_towers.size() + _gate_towers.size(), triangles])


# --- The ring walls ----------------------------------------------------------

## A length of machicolated parapet, 3 m long: it runs along X with the
## field to +Z, and its origin is on the wall's outer edge at the level of
## the wall-walk. `whole`: with its corbels.
func _parapet_piece(whole: bool, material: Material) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var box := func(lo: Vector3, hi: Vector3) -> void:
		_solid(st, [Vector3(lo.x, lo.y, lo.z), Vector3(hi.x, lo.y, lo.z), Vector3(hi.x, lo.y, hi.z), Vector3(lo.x, lo.y, hi.z)],
				[Vector3(lo.x, hi.y, lo.z), Vector3(hi.x, hi.y, lo.z), Vector3(hi.x, hi.y, hi.z), Vector3(lo.x, hi.y, hi.z)])
	var out := 0.9
	box.call(Vector3(-1.5, -0.45, out - 0.4), Vector3(1.5, 1.0, out))
	box.call(Vector3(-0.9, 1.0, out - 0.4), Vector3(0.9, 2.3, out))
	if whole:
		for x: float in [-0.75, 0.75]:
			for step in 3:
				box.call(Vector3(x - 0.2, -1.5 + 0.5 * step, -0.05), Vector3(x + 0.2, -1.0 + 0.5 * step, out * (step + 1) / 3.0))
	st.set_material(material)
	return st.commit()


## The same parapet along the outer edge of every ring wall, found by
## probing the wall tops from outside in.
func _build_ring_parapets() -> void:
	var model: Node3D = map.get("model")
	var node := model.find_child("walls", true, false) as MeshInstance3D
	if node == null:
		return
	var white: ShaderMaterial = map.call("_stone_mat", Color(0.92, 0.91, 0.88), Color(0.5, 0.5, 0.5), Vector2(1.0, 0.5), 1.0)
	var near_piece := _parapet_piece(true, white)
	var far_piece := _parapet_piece(false, white)
	var tops: Dictionary = map.get("_tops")
	tops.clear()
	map.call("_index_tops", node)
	var parts := 12
	var placed := 0
	for k in range(1, 7):
		var radius: float = TIER_RADIUS[k]
		var level := k * STEP + 3.0
		var count := int(TAU * radius / 3.0)
		var last := radius
		var cells := {}
		for i in count:
			var angle := TAU * i / count
			var dir := Vector2(cos(angle), sin(angle))
			# Usually the edge is where it was a step ago.
			var r := last + 1.0
			if map.call("_top_at", dir.x * r, dir.y * r) >= level or map.call("_top_at", dir.x * (r - 1.5), dir.y * (r - 1.5)) < level:
				r = radius + 16.0
			while r > radius - 8.0 and map.call("_top_at", dir.x * r, dir.y * r) < level:
				r -= 0.5
			if r <= radius - 8.0:
				continue
			last = r
			# The wall's face is between this probe and the one before.
			var top: float = map.call("_top_at", dir.x * r, dir.y * r)
			var face := r + 0.25
			var along := Basis(Vector3.UP, PI * 0.5 - angle).scaled_local(Vector3(face * TAU / count / 3.0 * 1.01, 1.0, 1.0))
			var cell := i * parts / count
			if not cells.has(cell):
				cells[cell] = []
			cells[cell].append(Transform3D(along, Vector3(dir.x * face, top, dir.y * face)))
		for cell: int in cells:
			var list: Array = cells[cell]
			placed += list.size()
			for far in [false, true]:
				var mm := MultiMesh.new()
				mm.transform_format = MultiMesh.TRANSFORM_3D
				mm.mesh = far_piece if far else near_piece
				mm.instance_count = list.size()
				for i in list.size():
					mm.set_instance_transform(i, list[i])
				var inst := MultiMeshInstance3D.new()
				inst.name = "Parapet_%d_%d%s" % [k + 1, cell, "_far" if far else ""]
				inst.multimesh = mm
				if far:
					inst.visibility_range_begin = FINE_REACH
				else:
					inst.visibility_range_end = FINE_REACH
				inst.add_to_group("no_collision")
				root.add_child(inst)
	tops.clear()
	print("citadel: %d lengths of machicolated parapet on the ring walls" % placed)
