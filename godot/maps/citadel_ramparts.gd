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
##   a slit for an archer through the 3 m of wall on the field side every
##   4.5 m, and an arcade of arches open to the city on the other;
## - on top (28 m) the wall-walk, 10 m wide, with a low parapet towards the
##   city and, towards the field, a parapet with merlons standing out on
##   corbels, with the gaps between the corbels open to drop things through:
##   machicolations;
## - a round tower every 15 degrees, 23 m across and standing 13.5 m proud
##   of the wall, with a sloped foot, a machicolated crown and a slate roof.
##   The galleries and the wall-walk run on through the towers;
## - a barbican before the main gate: a tunnel 78 m long, 10 m wide and 9 m
##   high, through a block of masonry as high as the wall itself, whose
##   wall-walk runs out along its roof between parapets. Stone ribs cross
##   the tunnel every 9 m, five shafts drop into it from the roof 19 m up, a
##   second portcullis hangs half way along, a turret stands out of each
##   flank, and at its outer end is a gatehouse between two round towers
##   three-quarters the height of the gate's own. It is the only way in;
## - two taller towers either side of the main gate. The lowest gallery
##   opens into the gate passage on both sides; the top one and the
##   wall-walk cross above it.
##
## Everything of stone is solid for the drone as drawn, except corbels.
## The corridors, arches, tower passages and crenels are there to fly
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
## Width of the flights of stairs inside the galleries, on the field side.
const STAIR_WIDE := 2.4
## The stairs from the gate court: how far from the gate's middle they
## start, and how long they are, m.
const COURT_STAIR_FROM := 16.0
const COURT_STAIR_RUN := 16.0
## Doorways into the towers and through the wall's foot: half their width,
## and their height. The rooms in the towers are `ROOM` m square, and the
## stair in the lowest one is `STAIR_ROOM` m wide.
## The water trough of the lowest gallery: how high its water stands over
## the floor where a stretch starts, and its fall.
const TROUGH_HEAD := 1.55
const TROUGH_FALL := 0.005
const DOOR_HALF := 1.3
const DOOR_TALL := 3.4
const ROOM := 7.0
const STAIR_ROOM := 1.8
## Corbels are not drawn beyond this, m.
const FINE_REACH := 700.0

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
		# Past every tower, going away from the gate: two bays with the
		# flights from the lowest gallery to the middle one and from the
		# top one to the wall-walk, then two with the flight between.
		var stairs := {}
		for tower in _towers:
			if signf(tower) != hand:
				continue
			var first := ceili((absf(tower) + _deg(TOWER_RADIUS + 1.5, R) - from) / (to - from) * count)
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
			if rooms.has(k):
				_tower_rooms(b0, b1, rooms[k] == 2)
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
		# A flight goes up through the ceiling on the field side of the
		# corridor: levels 1 and 3 in the first pair of bays, 2 in the next.
		var flight := (stair == 1 and i != 1) or (stair == 2 and i == 1)
		if flight:
			_bar(st, inner, R - SKIN - STAIR_WIDE, ceiling, ceiling + SLAB, b0, b1)
			_bar(st, R - SKIN, R, ceiling, ceiling + SLAB, b0, b1)
			var steps := 15
			for k in steps:
				var y := floor_y + 3.0 * phase + 3.0 * (k + 1) / steps
				_bar(st, R - SKIN - STAIR_WIDE, R - SKIN, floor_y, minf(y, ceiling + SLAB), lerpf(b0, b1, float(k) / steps), lerpf(b0, b1, float(k + 1) / steps))
		else:
			_bar(st, inner, R, ceiling, ceiling + SLAB, b0, b1)
		if room != 0:
			# A doorway through to the tower's room instead of a slit.
			var door := signf(b1 - b0) * _deg(DOOR_HALF, R)
			_bar(st, R - SKIN, R, floor_y, ceiling, b0, bm - door)
			_bar(st, R - SKIN, R, floor_y, ceiling, bm + door, b1)
			_bar(st, R - SKIN, R, floor_y + DOOR_TALL, ceiling, bm - door, bm + door)
		else:
			_skin(st, b0, b1, floor_y, ceiling, plain or stair != 0)
		_arcade(st, b0, b1, floor_y, ceiling, not (open_sill and i == 0))
		_limewash(b0, b1, floor_y, ceiling, plain or stair != 0, stair != 0 or room != 0)
	if trough.x > 0.0:
		_trough(b0, b1, FLOORS[0] + trough.x, FLOORS[0] + trough.y, trough.z > 0.5)
	# The wall-walk's parapets.
	_bar(st, inner, inner + PARAPET, WALK, WALK + 1.0, b0, b1)
	if _behind_tower(bm, 0.2):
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


## The field side of a gallery: 3 m of stone with a slit in the middle of
## the bay, narrow outside and splayed wide inside for the archer.
func _skin(st: SurfaceTool, b0: float, b1: float, floor_y: float, ceiling: float, plain: bool) -> void:
	var inside := R - SKIN
	if plain:
		_bar(st, inside, R, floor_y, ceiling, b0, b1)
		return
	var bm := (b0 + b1) * 0.5
	var turn := signf(b1 - b0)
	var narrow := turn * _deg(0.18, R)
	var wide := turn * _deg(0.85, inside)
	var sill := floor_y + 1.0
	var head := floor_y + 3.3
	for hand: float in [-1.0, 1.0]:
		var edge := b0 if hand < 0.0 else b1
		_solid(st, [_p(edge, inside, floor_y), _p(edge, R, floor_y), _p(bm + hand * narrow, R, floor_y), _p(bm + hand * wide, inside, floor_y)],
				[_p(edge, inside, ceiling), _p(edge, R, ceiling), _p(bm + hand * narrow, R, ceiling), _p(bm + hand * wide, inside, ceiling)])
	for part: Array in [[floor_y, sill], [head, ceiling]]:
		_solid(st, [_p(bm - wide, inside, part[0]), _p(bm - narrow, R, part[0]), _p(bm + narrow, R, part[0]), _p(bm + wide, inside, part[0])],
				[_p(bm - wide, inside, part[1]), _p(bm - narrow, R, part[1]), _p(bm + narrow, R, part[1]), _p(bm + wide, inside, part[1])])


## Inside, a gallery is limewashed, or it would be too dark to see along:
## pale faces laid a finger's width over the dark stone of its walls, floor
## and ceiling. The splay of each slit and the arches stay bare.
func _limewash(b0: float, b1: float, floor_y: float, ceiling: float, plain: bool, stairs := false) -> void:
	var st := _tool(_pale)
	var gap := 0.02
	var city := R - THICK + PIER + gap
	var field := R - SKIN - gap
	var bm := (b0 + b1) * 0.5
	var turn := signf(b1 - b0)
	# Where stairs go through, only the half of the floor that is there.
	var floored := R - SKIN - STAIR_WIDE - gap if stairs else field
	_quad(st, _p(b0, city, floor_y + gap), _p(b0, floored, floor_y + gap), _p(b1, floored, floor_y + gap), _p(b1, city, floor_y + gap), Vector3.UP)
	_quad(st, _p(b0, city, ceiling - gap), _p(b0, floored, ceiling - gap), _p(b1, floored, ceiling - gap), _p(b1, city, ceiling - gap), Vector3.DOWN)
	var inward := -_p(bm, 1.0, 0.0)
	if stairs:
		pass
	elif plain:
		_quad(st, _p(b0, field, floor_y), _p(b1, field, floor_y), _p(b1, field, ceiling), _p(b0, field, ceiling), inward)
	else:
		var wide := turn * _deg(0.85, R - SKIN)
		_quad(st, _p(b0, field, floor_y), _p(bm - wide, field, floor_y), _p(bm - wide, field, ceiling), _p(b0, field, ceiling), inward)
		_quad(st, _p(bm + wide, field, floor_y), _p(b1, field, floor_y), _p(b1, field, ceiling), _p(bm + wide, field, ceiling), inward)
		_quad(st, _p(bm - wide, field, floor_y), _p(bm + wide, field, floor_y), _p(bm + wide, field, floor_y + 1.0), _p(bm - wide, field, floor_y + 1.0), inward)
		_quad(st, _p(bm - wide, field, floor_y + 3.3), _p(bm + wide, field, floor_y + 3.3), _p(bm + wide, field, ceiling), _p(bm - wide, field, ceiling), inward)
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


## The rooms of a tower, behind the bay from `b0` to `b1`: one off each
## gallery, 7 m square and as high as the gallery, and with `ground` one at
## the level of the street, reached by the passage through the wall's foot,
## with a stair in two flights up to the room off the lowest gallery.
func _tower_rooms(b0: float, b1: float, ground: bool) -> void:
	var bm := (b0 + b1) * 0.5
	_in_sector(bm)
	var st := _tool(_rooms)
	var turn := signf(b1 - b0)
	# A point of the room: `t` m along the wall from its middle, `u` m out
	# from the wall's face.
	var at := func(t: float, u: float, y: float) -> Vector3:
		return _p(bm + turn * _deg(t, R), R + u, y)
	var half := ROOM * 0.5
	var out := _p(bm, 1.0, 0.0)
	var side := (at.call(1.0, 0.0, 0.0) as Vector3) - (at.call(0.0, 0.0, 0.0) as Vector3)
	var levels: Array = [[0.0, FLOORS[0] - 1.4]] if ground else []
	for i in 3:
		levels.append([FLOORS[i], (FLOORS[i + 1] if i < 2 else WALK) - SLAB])
	# Where the upper flight comes up through the floor of the first room.
	var well_t := half - STAIR_ROOM
	var well_u := ROOM - STAIR_ROOM
	for n in levels.size():
		var low: float = levels[n][0]
		var high: float = levels[n][1]
		var holed_floor := ground and n == 1
		var holed_ceiling := ground and n == 0
		for part: Array in [[low, Vector3.UP, holed_floor], [high, Vector3.DOWN, holed_ceiling]]:
			var y: float = part[0]
			if part[2]:
				_quad(st, at.call(-half, 0.0, y), at.call(well_t, 0.0, y), at.call(well_t, ROOM, y), at.call(-half, ROOM, y), part[1])
				_quad(st, at.call(well_t, well_u, y), at.call(half, well_u, y), at.call(half, ROOM, y), at.call(well_t, ROOM, y), part[1])
			else:
				_quad(st, at.call(-half, 0.0, y), at.call(half, 0.0, y), at.call(half, ROOM, y), at.call(-half, ROOM, y), part[1])
		_quad(st, at.call(-half, ROOM, low), at.call(half, ROOM, low), at.call(half, ROOM, high), at.call(-half, ROOM, high), -out)
		_quad(st, at.call(-half, 0.0, low), at.call(-half, ROOM, low), at.call(-half, ROOM, high), at.call(-half, 0.0, high), side)
		_quad(st, at.call(half, 0.0, low), at.call(half, ROOM, low), at.call(half, ROOM, high), at.call(half, 0.0, high), -side)
	if not ground:
		return
	# The sides of the hole through the floor between the two rooms.
	var under: float = levels[0][1]
	var first: float = FLOORS[0]
	_quad(st, at.call(well_t, 0.0, under), at.call(well_t, well_u, under), at.call(well_t, well_u, first), at.call(well_t, 0.0, first), side)
	_quad(st, at.call(well_t, well_u, under), at.call(half, well_u, under), at.call(half, well_u, first), at.call(well_t, well_u, first), -out)
	# The stair: up along the back wall to a landing in the corner, then
	# back along the side wall to the floor above, beside the door.
	var stone := _tool(_stone)
	var steps := 20
	var middle := first * 0.5
	for k in steps:
		var t0 := lerpf(-half, well_t, float(k) / steps)
		var t1 := lerpf(-half, well_t, float(k + 1) / steps)
		var y := middle * (k + 1) / steps
		_solid(stone, [at.call(t0, well_u, 0.0), at.call(t1, well_u, 0.0), at.call(t1, ROOM, 0.0), at.call(t0, ROOM, 0.0)],
				[at.call(t0, well_u, y), at.call(t1, well_u, y), at.call(t1, ROOM, y), at.call(t0, ROOM, y)])
	_solid(stone, [at.call(well_t, well_u, 0.0), at.call(half, well_u, 0.0), at.call(half, ROOM, 0.0), at.call(well_t, ROOM, 0.0)],
			[at.call(well_t, well_u, middle), at.call(half, well_u, middle), at.call(half, ROOM, middle), at.call(well_t, ROOM, middle)])
	for k in steps:
		var u0 := lerpf(well_u, 0.5, float(k) / steps)
		var u1 := lerpf(well_u, 0.5, float(k + 1) / steps)
		var y := middle + (first - middle) * (k + 1) / steps
		_solid(stone, [at.call(well_t, u1, 0.0), at.call(half, u1, 0.0), at.call(half, u0, 0.0), at.call(well_t, u0, 0.0)],
				[at.call(well_t, u1, y), at.call(half, u1, y), at.call(half, u0, y), at.call(well_t, u0, y)])
	_solid(stone, [at.call(well_t, 0.0, 0.0), at.call(half, 0.0, 0.0), at.call(half, 0.5, 0.0), at.call(well_t, 0.5, 0.0)],
			[at.call(well_t, 0.0, first), at.call(half, 0.0, first), at.call(half, 0.5, first), at.call(well_t, 0.5, first)])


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
## face, half the passage's width, its walls' thickness, the height of the
## passage and of the walk on its roof, and its two towers.
const BARBICAN_LONG := 78.0
const BARBICAN_HALF := 5.0
const BARBICAN_WALL := 4.0
const BARBICAN_HIGH := 9.0
## Its walls are as high as the city's own: the wall-walk runs out along it.
const BARBICAN_WALK := WALK
## Its two towers stand three-quarters as high as the gate's.
const BARBICAN_TOWER := 8.0
const BARBICAN_TOWER_FLOOR := 0.75 * GATE_TOWER_FLOOR
## The turret on each flank, half way along.
const BARBICAN_TURRET := 5.5
## Ribs across the tunnel: the first this far in from the wall, then one
## every so many metres.
const BARBICAN_RIB_FIRST := 6.0
const BARBICAN_RIB_EVERY := 9.0


## A box between two corners, in the world's own axes.
static func _box(st: SurfaceTool, lo: Vector3, hi: Vector3) -> void:
	_solid(st, [Vector3(lo.x, lo.y, lo.z), Vector3(hi.x, lo.y, lo.z), Vector3(hi.x, lo.y, hi.z), Vector3(lo.x, lo.y, hi.z)],
			[Vector3(lo.x, hi.y, lo.z), Vector3(hi.x, hi.y, lo.z), Vector3(hi.x, hi.y, hi.z), Vector3(lo.x, hi.y, hi.z)])


## Where the barbican's outer mouth is: for whoever lays things before the gate.
func barbican_mouth() -> Vector3:
	return Vector3(barbican_front(), 0.0, 0.0)


## How far east of the city's centre the barbican's outer face stands: the
## roads of the plain are brought together before it (citadel_land.gd).
static func barbican_front() -> float:
	return R + BARBICAN_LONG + BARBICAN_WALL


func _build_barbican() -> void:
	_in_sector(0.0)
	var st := _tool(_stone)
	var fine := _tool(_fine)
	var dark := _tool(_dark)
	var x0 := R - 0.1
	var x1 := R + BARBICAN_LONG
	var outer := BARBICAN_HALF + BARBICAN_WALL
	# The two walls, and the roof between them with three holes in it.
	for hand: float in [-1.0, 1.0]:
		_box(st, Vector3(x0, -0.5, minf(hand * BARBICAN_HALF, hand * outer)), Vector3(x1, BARBICAN_WALK, maxf(hand * BARBICAN_HALF, hand * outer)))
	var holes: Array[float] = []
	for k in 5:
		holes.append(R + 13.0 * (k + 1))
	var from := x0
	for hole in holes + [x1 + 0.7]:
		_box(st, Vector3(from, BARBICAN_HIGH, -BARBICAN_HALF), Vector3(hole - 0.7, BARBICAN_WALK, BARBICAN_HALF))
		if hole < x1:
			for hand: float in [-1.0, 1.0]:
				_box(st, Vector3(hole - 0.7, BARBICAN_HIGH, minf(hand * 0.7, hand * BARBICAN_HALF)), Vector3(hole + 0.7, BARBICAN_WALK, maxf(hand * 0.7, hand * BARBICAN_HALF)))
			# A kerb round the hole, so that nobody walks into it.
			for edge: Array in [[-0.9, -0.7, -0.9, 0.9], [0.7, 0.9, -0.9, 0.9], [-0.7, 0.7, -0.9, -0.7], [-0.7, 0.7, 0.7, 0.9]]:
				_box(st, Vector3(hole + float(edge[0]), BARBICAN_WALK, float(edge[2])), Vector3(hole + float(edge[1]), BARBICAN_WALK + 0.5, float(edge[3])))
		from = hole + 0.7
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
	# Inside it is limewashed like the galleries, and lit: four lamps.
	var pale := _tool(_pale)
	for hand: float in [-1.0, 1.0]:
		var z := hand * (BARBICAN_HALF - 0.02)
		_quad(pale, Vector3(x0, 0.0, z), Vector3(x1, 0.0, z), Vector3(x1, BARBICAN_HIGH, z), Vector3(x0, BARBICAN_HIGH, z), Vector3(0.0, 0.0, -hand))
	var lit_from := x0
	for hole in holes + [x1 + 0.7]:
		_quad(pale, Vector3(lit_from, BARBICAN_HIGH - 0.02, -BARBICAN_HALF), Vector3(hole - 0.7, BARBICAN_HIGH - 0.02, -BARBICAN_HALF), Vector3(hole - 0.7, BARBICAN_HIGH - 0.02, BARBICAN_HALF), Vector3(lit_from, BARBICAN_HIGH - 0.02, BARBICAN_HALF), Vector3.DOWN)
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
	for n in 8:
		var lamp := OmniLight3D.new()
		lamp.position = Vector3(lerpf(x0 + 4.5, x1 - 4.5, n / 7.0), BARBICAN_HIGH - 2.6, 0.0)
		lamp.omni_range = 16.0
		lamp.light_energy = 2.2
		lamp.light_color = Color(1.0, 0.75, 0.42)
		lamp.shadow_enabled = false
		lamp.distance_fade_enabled = true
		lamp.distance_fade_begin = 160.0
		lamp.distance_fade_length = 40.0
		root.add_child(lamp)
		for hand: float in [-1.0, 1.0]:
			_box(_tool(_dark), Vector3(lamp.position.x - 0.12, 5.9, minf(hand * (BARBICAN_HALF - 0.3), hand * BARBICAN_HALF)), Vector3(lamp.position.x + 0.12, 6.3, maxf(hand * (BARBICAN_HALF - 0.3), hand * BARBICAN_HALF)))
	# The gate's own arch is closed by the block itself: this is the way in.
	if BARBICAN_WALK < GATE_TOP:
		_box(st, Vector3(R, BARBICAN_WALK, -7.3), Vector3(R + 0.9, GATE_TOP + 0.4, 7.3))
	# The flanks: a sloped foot, and a turret standing out half way along.
	for hand: float in [-1.0, 1.0]:
		var face := hand * outer
		_quad(st, Vector3(x0 + 11.0, -1.0, face + hand * 1.6), Vector3(x1, -1.0, face + hand * 1.6), Vector3(x1, 7.0, face), Vector3(x0 + 11.0, 7.0, face), Vector3(0.0, 0.3, hand))
		_drum(Vector3(x0 + BARBICAN_LONG * 0.5, 0.0, hand * (outer + BARBICAN_TURRET - 2.2)), BARBICAN_TURRET, BARBICAN_WALK + 3.2)
	# Parapets with merlons along both sides of the walk, on corbels.
	var pitches := roundi(BARBICAN_LONG / 1.5)
	for hand: float in [-1.0, 1.0]:
		var face := hand * outer
		var z_in := face + hand * (PROUD - PARAPET)
		var z_out := face + hand * PROUD
		_box(st, Vector3(x0 + 10.6, BARBICAN_WALK - 0.5, minf(z_in, z_out)), Vector3(x1, BARBICAN_WALK + 1.1, maxf(z_in, z_out)))
		for n in pitches:
			var x := lerpf(x0, x1, (n + 0.5) / pitches)
			if x < x0 + 10.9:
				# The gate's own towers stand here.
				continue
			for step in 3:
				_box(fine, Vector3(x - 0.22, BARBICAN_WALK - 1.7 + 0.55 * step, minf(face, face + hand * PROUD * (step + 1) / 3.0)),
						Vector3(x + 0.22, BARBICAN_WALK - 1.15 + 0.55 * step, maxf(face, face + hand * PROUD * (step + 1) / 3.0)))
			if n % 2 == 0:
				_box(st, Vector3(x - 0.9, BARBICAN_WALK + 1.1, minf(z_in, z_out)), Vector3(x + 0.9, BARBICAN_WALK + 2.5, maxf(z_in, z_out)))
		# Slits, drawn on: the walls are solid.
		for row: float in [12.6, 18.6, 24.6]:
			for n in 12:
				var x := lerpf(x0 + 13.0, x1 - 4.0, (n + (0.5 if row > 15.0 and row < 20.0 else 0.0)) / 12.0)
				if absf(x - (x0 + BARBICAN_LONG * 0.5)) < BARBICAN_TURRET:
					continue
				var middle := Vector3(x, row, face + hand * 0.03)
				_quad(dark, middle + Vector3(-0.16, -1.1, 0.0), middle + Vector3(0.16, -1.1, 0.0), middle + Vector3(0.16, 1.1, 0.0), middle + Vector3(-0.16, 1.1, 0.0), Vector3(0.0, 0.0, hand))
	# The outer gatehouse: a wall across the end with the gateway in it
	# under a pointed head, a round tower either side, and the portcullis
	# drawn up.
	var front := x1 + BARBICAN_WALL
	_box(st, Vector3(x1, BARBICAN_HIGH, -outer), Vector3(front, BARBICAN_TOWER_FLOOR, outer))
	for hand: float in [-1.0, 1.0]:
		_box(st, Vector3(x1, -0.5, minf(hand * BARBICAN_HALF, hand * outer)), Vector3(front, BARBICAN_HIGH, maxf(hand * BARBICAN_HALF, hand * outer)))
		_drum(Vector3(x1 + BARBICAN_WALL * 0.5, 0.0, hand * (outer + BARBICAN_TOWER - 1.5)), BARBICAN_TOWER, BARBICAN_TOWER_FLOOR)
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
		_box(st, Vector3(front - PARAPET, BARBICAN_TOWER_FLOOR, z - 0.8), Vector3(front, BARBICAN_TOWER_FLOOR + 1.4, z + 0.8))
	var grid := x1 + BARBICAN_WALL * 0.5
	for n in 15:
		var z := lerpf(-BARBICAN_HALF, BARBICAN_HALF, n / 14.0)
		_box(dark, Vector3(grid - 0.07, 6.6, z - 0.07), Vector3(grid + 0.07, BARBICAN_HIGH, z + 0.07))
	for row: float in [7.2, 8.1]:
		_box(dark, Vector3(grid - 0.05, row, -BARBICAN_HALF), Vector3(grid + 0.05, row + 0.14, BARBICAN_HALF))


## A round tower standing by itself with its foot at `centre`: a sloped
## foot, a parapet on corbels round a floor at `floor_y`, and a slate roof.
func _drum(centre: Vector3, radius: float, floor_y: float) -> void:
	var st := _tool(_stone)
	var at := func(angle: float, rad: float, y: float) -> Vector3:
		return centre + Vector3(cos(angle), 0.0, sin(angle)) * rad + Vector3(0.0, y, 0.0)
	var sides := 28
	for k in sides:
		var a := TAU * k / sides
		var b := TAU * (k + 1) / sides
		var out: Vector3 = at.call((a + b) * 0.5, 1.0, 0.0) - centre
		_quad(st, at.call(a, radius + 1.2, -1.0), at.call(b, radius + 1.2, -1.0), at.call(b, radius, 5.0), at.call(a, radius, 5.0), out)
		_quad(st, at.call(a, radius, 5.0), at.call(b, radius, 5.0), at.call(b, radius, floor_y), at.call(a, radius, floor_y), out)
		_tri(st, at.call(0.0, 0.0, floor_y), at.call(a, radius, floor_y), at.call(b, radius, floor_y), Vector3.UP)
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
	var drum := radius - 2.0
	var eaves := radius - 1.2
	var eaves_y := floor_y + 2.3
	var tip: Vector3 = at.call(0.0, 0.0, eaves_y + radius * 1.15)
	for k in 20:
		var a := TAU * k / 20
		var b := TAU * (k + 1) / 20
		var out: Vector3 = at.call((a + b) * 0.5, 1.0, 0.0) - centre
		_quad(st, at.call(a, drum, floor_y), at.call(b, drum, floor_y), at.call(b, drum, eaves_y), at.call(a, drum, eaves_y), out)
		_tri(slate, at.call(a, eaves, eaves_y), at.call(b, eaves, eaves_y), tip, out + Vector3.UP)
		_tri(slate, at.call(0.0, 0.0, eaves_y), at.call(a, eaves, eaves_y), at.call(b, eaves, eaves_y), Vector3.DOWN)
	var dark := _tool(_dark)
	for i in 2:
		for k in 8:
			var angle := TAU * (k + 0.5 * i) / 8.0
			var middle: Vector3 = at.call(angle, radius + 0.03, 6.5 + 5.0 * i)
			var along := Vector3(-sin(angle), 0.0, cos(angle)) * 0.15
			var up := Vector3(0.0, 1.0, 0.0)
			_quad(dark, middle - along - up, middle + along - up, middle + along + up, middle - along + up, middle - centre - Vector3(0.0, middle.y, 0.0))


# --- Towers ------------------------------------------------------------------

## A round tower on the outer wall at `bearing`: below the wall-walk only
## the part of it that stands proud of the wall (the wall and its galleries
## run on behind), above it the whole drum with a passage for the wall-walk,
## then a parapet on corbels round a floor at `floor_y`, and a roof.
func _tower(bearing: float, radius: float, floor_y: float) -> void:
	_in_sector(bearing)
	var st := _tool(_stone)
	var centre := _p(bearing, TOWER_AT, 0.0)
	var u := _p(bearing, 1.0, 0.0)
	var v := Vector3.UP.cross(u)
	var at := func(angle: float, rad: float, y: float) -> Vector3:
		return centre + (u * cos(angle) + v * sin(angle)) * rad + Vector3(0.0, y, 0.0)
	# Where the drum meets the wall's face, and the sides of the passage.
	var face := R - 0.4
	var meets := acos(clampf((face * face - TOWER_AT * TOWER_AT - radius * radius) / (2.0 * TOWER_AT * radius), -1.0, 1.0))
	var walk := R - THICK * 0.5 - TOWER_AT
	var near := walk + PASSAGE_HALF
	var far := walk - PASSAGE_HALF
	var opens := acos(clampf(near / radius, -1.0, 1.0))
	var closes := acos(clampf(far / radius, -1.0, 1.0))
	var angles: Array[float] = []
	var sides := 40
	for k in sides:
		angles.append(-PI + TAU * k / sides)
	for special: float in [meets, opens, closes]:
		angles.append(special)
		angles.append(-special)
	angles.sort()
	angles.append(angles[0] + TAU)
	var passage_top := WALK + PASSAGE_HEIGHT
	var foot_y := -1.0
	var batter_y := 7.0
	for k in angles.size() - 1:
		var a := angles[k]
		var b := angles[k + 1]
		if b - a < 0.0005:
			continue
		var mid := absf(wrapf((a + b) * 0.5, -PI, PI))
		var out: Vector3 = at.call((a + b) * 0.5, 1.0, 0.0) - centre
		if mid < meets:
			# Proud of the wall: a sloped foot, then straight up.
			_quad(st, at.call(a, radius + 1.6, foot_y), at.call(b, radius + 1.6, foot_y), at.call(b, radius, batter_y), at.call(a, radius, batter_y), out)
			_quad(st, at.call(a, radius, batter_y), at.call(b, radius, batter_y), at.call(b, radius, WALK), at.call(a, radius, WALK), out)
		var from := passage_top if mid > opens and mid < closes else WALK
		_quad(st, at.call(a, radius, from), at.call(b, radius, from), at.call(b, radius, floor_y), at.call(a, radius, floor_y), out)
		# The floor at the top, and the roof.
		_tri(st, at.call(0.0, 0.0, floor_y), at.call(a, radius, floor_y), at.call(b, radius, floor_y), Vector3.UP)
	# The passage: two walls and a ceiling.
	for side: Array in [[near, -1.0], [far, 1.0]]:
		var off: float = side[0]
		var reach := sqrt(maxf(0.0, radius * radius - off * off))
		var a: Vector3 = centre + u * off - v * reach
		var b: Vector3 = centre + u * off + v * reach
		_quad(st, a + Vector3(0.0, WALK, 0.0), b + Vector3(0.0, WALK, 0.0), b + Vector3(0.0, passage_top, 0.0), a + Vector3(0.0, passage_top, 0.0), u * side[1])
	var reach_near := sqrt(maxf(0.0, radius * radius - near * near))
	var reach_far := sqrt(maxf(0.0, radius * radius - far * far))
	var lid := Vector3(0.0, passage_top, 0.0)
	_quad(st, centre + u * near - v * reach_near + lid, centre + u * near + v * reach_near + lid,
			centre + u * far + v * reach_far + lid, centre + u * far - v * reach_far + lid, Vector3.DOWN)
	# The crown: a parapet standing out on corbels, merlons on it.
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
	# The roof: a low drum set back from the parapet, and a cone of slate.
	var slate := _tool(_slate)
	var drum := radius - 2.4
	var eaves := radius - 1.5
	var eaves_y := floor_y + 2.5
	var tip: Vector3 = at.call(0.0, 0.0, eaves_y + radius * 1.1)
	var round := 24
	for k in round:
		var a := TAU * k / round
		var b := TAU * (k + 1) / round
		var out: Vector3 = at.call((a + b) * 0.5, 1.0, 0.0) - centre
		_quad(st, at.call(a, drum, floor_y), at.call(b, drum, floor_y), at.call(b, drum, eaves_y), at.call(a, drum, eaves_y), out)
		_tri(slate, at.call(a, eaves, eaves_y), at.call(b, eaves, eaves_y), tip, out + Vector3.UP)
		_tri(slate, at.call(0.0, 0.0, eaves_y), at.call(a, eaves, eaves_y), at.call(b, eaves, eaves_y), Vector3.DOWN)
	# Slits, drawn on: the tower is solid.
	var dark := _tool(_dark)
	var levels: Array[float] = [12.6, 18.6, 24.6, 31.0]
	if floor_y > 42.0:
		levels.append(38.5)
	for i in levels.size():
		for k in range(-2, 3):
			var angle := (k + (0.5 if i % 2 == 1 else 0.0)) * 0.62
			if absf(angle) > meets - 0.25:
				continue
			var middle: Vector3 = at.call(angle, radius + 0.03, levels[i])
			var along: Vector3 = (v * cos(angle) - u * sin(angle)) * 0.16
			var up := Vector3(0.0, 1.1, 0.0)
			_quad(dark, middle - along - up, middle + along - up, middle + along + up, middle - along + up, middle - centre - Vector3(0.0, levels[i], 0.0))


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
