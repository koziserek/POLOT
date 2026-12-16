extends RefCounted
## The citadel's smaller works: the things the design brief had as planned
## and nothing more than a name. Built when the map loads, each at the place
## the generator wrote to `citadel/land/works.json`:
##
## - a stone bridge where each road crosses a stream, humped, with an arch
##   to fly under;
## - a barred water gate drawn on the out-wall where each stream leaves;
## - a wood yard at the two villages where timber arrives;
## - the head of each tier's cistern on its square (the cistern itself is
##   under the paving and is not there): a roofed draw-well and a grating;
## - the water mains from tier to tier, as a line of cover slabs up each
##   ramp with an iron cover at either end;
## - the valve house where the pressure main goes into the rock;
## - a timber foot stair up the cliff from each tier to the next, away from the
##   road, ending at a postern door;
## - the goods hoist beside the keel: a timber tower with a treadwheel.
##
## And what the brief's notes asked for on things that were already there:
##
## - under the squares of tiers 2 to 5 the generator cuts a cistern into
##   the rock, with a ramp down from either end of the square; here it gets
##   its water;
## - a gatehouse over each of gates 2 to 6, with the gate's leaves standing
##   open and a portcullis drawn up; lamps down the sloping tunnel of the
##   seventh gate, a low wall round its mouth in the court and a lodge;
## - steel bars over every inlet of the street gutters (the gutters, the
##   shafts under the inlets, the sewers and the cavern they end in are cut
##   in the model by the generator);
## - a patrol post on the out-wall about every 3 km;
## - at each watermill a wheel, a mill race and a ford of stepping stones;
## - in each village a well and a cross on a green, and garden plots
##   behind the houses;
## - field barns out among the plots;
## - in the sewers, the water that runs along them and a lamp now and then;
## - three smithies in the town, each in a lot of tier 1's outer row that
##   the houses leave empty: the forge of the bought village kit where it
##   is installed (and the map is not the simple one), else one drawn here,
##   and beside it a yard with charcoal, bar iron, a trough and a cart
##   wheel, behind a low wall with a sign over the gap.
##
## Bridges, stairs, well kerbs, the hoist's posts, gatehouses, patrol posts,
## barns and the walls round the seventh gate are solid. The rest is drawn
## only.

const Ramparts := preload("res://maps/citadel_ramparts.gd")
const Soup := preload("res://maps/citadel_soup.gd")
const FILE := "res://maps/citadel/land/works.json"
const STEP := 35.56
const TIER_RADIUS: Array[float] = [470.0, 400.0, 335.0, 272.0, 210.0, 150.0, 88.0]

const WHITE := Color(0.92, 0.91, 0.88)
const GREY := Color(0.50, 0.48, 0.44)
const IRON := Color(0.05, 0.05, 0.055)
const DARK := Color(0.015, 0.015, 0.02)
const TIMBER := Color(0.30, 0.20, 0.11)
const BARK := Color(0.19, 0.13, 0.08)
const SAWN := Color(0.58, 0.44, 0.26)
const TILE := Color(0.36, 0.155, 0.08)
const SOIL := Color(0.16, 0.11, 0.07)
const LEAF := Color(0.13, 0.25, 0.07)
const WATER := Color(0.03, 0.07, 0.10)
const LAMP := Color(1.0, 0.72, 0.36)
const STEEL := Color(0.30, 0.31, 0.33)
## Bearing of the gate into each of tiers 2 to 6, as in the design brief.
const GATES: Array[float] = [-45.0, 45.0, -50.0, 52.0, -68.0]
## Middle of each tier's main street, as a distance from the city's centre.
const STREETS: Array[float] = [429.0, 364.0, 301.0, 239.0, 179.0, 117.0]
## The seventh gate's sloping tunnel: x of its foot (the west wall of the
## keel tunnel of tier 6) and of its head in the court.
const SEVENTH_FOOT := 110.0
const SEVENTH_HEAD := 116.0 - STEP / 0.57735026919

var map: Node3D
var houses: RefCounted
var root: Node3D
var things: Soup
var built := {}
var grates: Soup
## Many small buildings far apart, gathered into a few meshes.
var _far_walls: SurfaceTool
var _far_roofs: SurfaceTool
var _far_thatch: SurfaceTool
var _white: ShaderMaterial
var _grey: ShaderMaterial
var _tiles: StandardMaterial3D


## Where houses must not be built because something here will be: the
## middle of each such lot.
static func lots() -> Array:
	var out := []
	var file := FileAccess.open(FILE, FileAccess.READ)
	if file == null:
		return out
	for work: Dictionary in JSON.parse_string(file.get_as_text()):
		if work.get("kind", "") == "smithy":
			out.append(Vector3(work["at"][0], 0.0, work["at"][2]))
	return out


func build(the_map: Node3D, the_houses: RefCounted) -> void:
	map = the_map
	houses = the_houses
	var file := FileAccess.open(FILE, FileAccess.READ)
	if file == null:
		push_warning("citadel: no %s, so no bridges, stairs or cisterns" % FILE)
		return
	var works: Array = JSON.parse_string(file.get_as_text())
	root = Node3D.new()
	root.name = "Works"
	map.get("_dressing").add_child(root)
	things = Soup.new(96.0, 700.0)
	_white = map.call("_stone_mat", WHITE, Color(0.62, 0.61, 0.58), Vector2(1.4, 0.7), 1.2)
	_tiles = StandardMaterial3D.new()
	_tiles.albedo_color = Color(0.42, 0.19, 0.11)
	_tiles.roughness = 0.9
	_grey = map.call("_stone_mat", GREY, Color(0.44, 0.42, 0.38), Vector2(1.6, 0.8), 1.4)
	grates = Soup.new(64.0, 170.0, false)
	_far_walls = _begin()
	_far_roofs = _begin()
	_far_thatch = _begin()
	var sites := 0
	for work: Dictionary in works:
		var id: String = work["id"]
		var done := true
		if not work.has("pos"):
			# Not an item of the brief's but something an item's notes asked for.
			sites += 1
			match work["kind"]:
				"post":
					_patrol_post(work)
				"mill":
					_mill_works(work)
				"village":
					_village_green(work)
				"barn":
					_barn(work)
				"smithy":
					_smithy(work)
				"sewer":
					_sewer(work)
				"sewer_main":
					_sewer_main(work)
				"groove":
					_groove(work)
			continue
		if id.begins_with("BRIDGE-"):
			_bridge(work)
		elif id.begins_with("CULVERT-"):
			done = _culvert(work)
		elif id.ends_with("-WOODYARD"):
			_wood_yard(work)
		elif id.ends_with("-CISTERN"):
			done = _cistern_head(work)
		elif id.begins_with("W-MAIN-"):
			_water_main(work)
		elif id == "W-RISER":
			_valve_house(work)
		elif id.begins_with("STAIR-"):
			_stair(work)
		elif id == "HOIST":
			_hoist(work)
		else:
			done = false
		if done:
			built[id] = true
		else:
			push_warning("citadel: %s was not built" % id)
	for k in GATES.size():
		_gatehouse(k + 1, GATES[k])
	_seventh_gate()
	_add(_far_walls, "Posts_and_barns", _grey, true)
	_add(_far_roofs, "Post_roofs", _tiles, true)
	var thatch := StandardMaterial3D.new()
	thatch.albedo_color = Color(0.40, 0.33, 0.18)
	thatch.roughness = 1.0
	_add(_far_thatch, "Barn_roofs", thatch, true)
	things.commit(root, "Small_things", houses.get("prop_mat"))
	grates.commit(root, "Street_drains", houses.get("prop_mat"))
	print("citadel: %d of %d planned works built, and %d other sites" % [built.size(), works.size() - sites, sites])


# --- Helpers -----------------------------------------------------------------

static func _v(list: Array) -> Vector3:
	return Vector3(list[0], list[1], list[2])


func _begin() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st


func _add(st: SurfaceTool, name: String, material: Material, solid: bool) -> void:
	var mesh := st.commit()
	if mesh == null or mesh.get_surface_count() == 0:
		return
	var node := MeshInstance3D.new()
	node.name = name
	node.mesh = mesh
	node.material_override = material
	if not solid:
		node.add_to_group("no_collision")
	root.add_child(node)


## A box in the frame `at`, between two of its corners.
static func _block(st: SurfaceTool, at: Transform3D, lo: Vector3, hi: Vector3) -> void:
	Ramparts._solid(st, [at * Vector3(lo.x, lo.y, lo.z), at * Vector3(hi.x, lo.y, lo.z), at * Vector3(hi.x, lo.y, hi.z), at * Vector3(lo.x, lo.y, hi.z)],
			[at * Vector3(lo.x, hi.y, lo.z), at * Vector3(hi.x, hi.y, lo.z), at * Vector3(hi.x, hi.y, hi.z), at * Vector3(lo.x, hi.y, hi.z)])


## A frame standing at `origin` with its X along `along` (level).
static func _frame(origin: Vector3, along: Vector3) -> Transform3D:
	var x := Vector3(along.x, 0.0, along.z).normalized()
	return Transform3D(Basis(x, Vector3.UP, x.cross(Vector3.UP)), origin)


func _land(x: float, z: float) -> float:
	return map.call("land_height", x, z)


## A door drawn on a wall: it stands at `foot` and looks `out`.
func _door(foot: Vector3, out: Vector3, wide := 1.3, tall := 2.3) -> void:
	var side := Vector3.UP.cross(out)
	things.box(foot + Vector3(0.0, tall * 0.5, 0.0) + out * 0.04, side * wide, Vector3(0.0, tall, 0.0), out * 0.08, TIMBER, Soup.bands(5.0))
	for hand: float in [-1.0, 1.0]:
		things.box(foot + side * hand * (wide * 0.5 + 0.15) + Vector3(0.0, tall * 0.5 + 0.1, 0.0) + out * 0.1, side * 0.3, Vector3(0.0, tall + 0.2, 0.0), out * 0.2, Color(0.66, 0.65, 0.62))
	things.box(foot + Vector3(0.0, tall + 0.2, 0.0) + out * 0.12, side * (wide + 0.9), Vector3(0.0, 0.36, 0.0), out * 0.24, Color(0.7, 0.69, 0.66))


## An opening closed by iron bars, drawn on a face: it stands at `foot` and
## looks `out`, with a round head.
func _water_gate(foot: Vector3, out: Vector3, wide: float, tall: float, stone: Color) -> void:
	var side := Vector3.UP.cross(out)
	var straight := tall - wide * 0.5
	things.box(foot + Vector3(0.0, straight * 0.5, 0.0) + out * 0.03, side * wide, Vector3(0.0, straight, 0.0), out * 0.06, DARK)
	# The head, in slices.
	var slices := 6
	for k in slices:
		var u := -1.0 + (2.0 * k + 1.0) / slices
		var rise := wide * 0.5 * sqrt(1.0 - u * u)
		things.box(foot + side * u * wide * 0.5 + Vector3(0.0, straight + rise * 0.5, 0.0) + out * 0.03, side * (wide / slices), Vector3(0.0, rise, 0.0), out * 0.06, DARK)
	# Stones round it.
	for hand: float in [-1.0, 1.0]:
		things.box(foot + side * hand * (wide * 0.5 + 0.2) + Vector3(0.0, straight * 0.5, 0.0) + out * 0.08, side * 0.4, Vector3(0.0, straight, 0.0), out * 0.16, stone)
	var stones := 9
	for k in stones:
		var angle := PI * (k + 0.5) / stones
		var dir := side * cos(angle) + Vector3.UP * sin(angle)
		var across := side * -sin(angle) + Vector3.UP * cos(angle)
		things.box(foot + Vector3(0.0, straight, 0.0) + dir * (wide * 0.5 + 0.2) + out * 0.08, across * (PI * (wide * 0.5 + 0.2) / stones * 1.04), dir * 0.42, out * 0.16, stone)
	# Bars.
	var bars := maxi(3, roundi(wide / 0.35))
	for k in range(1, bars):
		var u := -1.0 + 2.0 * k / bars
		var reach := straight + wide * 0.5 * sqrt(1.0 - u * u)
		things.box(foot + side * u * wide * 0.5 + Vector3(0.0, reach * 0.5, 0.0) + out * 0.09, side * 0.07, Vector3(0.0, reach, 0.0), out * 0.07, IRON)
	things.box(foot + Vector3(0.0, straight * 0.55, 0.0) + out * 0.1, side * wide, Vector3(0.0, 0.09, 0.0), out * 0.07, IRON)


# --- Bridges -----------------------------------------------------------------

## Deck 8 m wide between parapets, an arch of 11 m with 5 m of air over the
## water, and a ramp of fill 40 m long at either end.
func _bridge(work: Dictionary) -> void:
	var middle := _v(work["pos"])
	var road := _v(work["road"]).normalized()
	var water := _land(middle.x, middle.z) + 0.3
	middle.y = 0.0
	var across := Vector3(-road.z, 0.0, road.x)
	var half_wide := 4.0
	var half_span := 5.5
	var crown := water + 5.3
	var deck := crown + 0.9
	var level := 7.0
	var ramp := 40.0
	var st := _begin()
	# Stations along the road: close together over the arch.
	var stations: Array[float] = []
	var s := -(level + ramp)
	while s < level + ramp - 0.01:
		stations.append(s)
		s += 0.6875 if absf(s + 0.3) < half_span else (1.5 if absf(s) < level + 0.1 else 4.0)
		if absf(s) < 0.001:
			s = 0.0
	stations.append(level + ramp)
	var top := func(at: float) -> float:
		if absf(at) <= level:
			return deck
		var far := (absf(at) - level) / ramp
		var here := middle + road * at
		var ground := _land(here.x, here.z) + 0.3
		var end := middle + road * signf(at) * (level + ramp)
		return lerpf(deck, _land(end.x, end.z) + 0.3, far * far * (3.0 - 2.0 * far)) if far < 1.0 else ground
	var under := func(at: float) -> float:
		if absf(at) < half_span:
			return water + (crown - water) * sqrt(1.0 - pow(at / half_span, 2.0))
		var here := middle + road * at
		var lowest := INF
		for side: float in [-1.0, 0.0, 1.0]:
			lowest = minf(lowest, _land(here.x + across.x * side * half_wide, here.z + across.z * side * half_wide))
		return minf(lowest - 1.0, water - 1.5)
	for k in stations.size() - 1:
		var a := stations[k]
		var b := stations[k + 1]
		var pa := middle + road * a
		var pb := middle + road * b
		var low := [pa - across * half_wide + Vector3.UP * under.call(a), pa + across * half_wide + Vector3.UP * under.call(a),
				pb + across * half_wide + Vector3.UP * under.call(b), pb - across * half_wide + Vector3.UP * under.call(b)]
		var high := [pa - across * half_wide + Vector3.UP * top.call(a), pa + across * half_wide + Vector3.UP * top.call(a),
				pb + across * half_wide + Vector3.UP * top.call(b), pb - across * half_wide + Vector3.UP * top.call(b)]
		Ramparts._solid(st, low, high)
		for hand: float in [-1.0, 1.0]:
			var edge := across * hand * (half_wide - 0.2)
			var thick := across * 0.2
			Ramparts._solid(st, [pa + edge - thick + Vector3.UP * top.call(a), pa + edge + thick + Vector3.UP * top.call(a), pb + edge + thick + Vector3.UP * top.call(b), pb + edge - thick + Vector3.UP * top.call(b)],
					[pa + edge - thick + Vector3.UP * (top.call(a) + 1.0), pa + edge + thick + Vector3.UP * (top.call(a) + 1.0), pb + edge + thick + Vector3.UP * (top.call(b) + 1.0), pb + edge - thick + Vector3.UP * (top.call(b) + 1.0)])
	_add(st, work["id"], _grey, true)
	# No trees through the deck: citadel_plants.gd leaves this ground alone.
	var clear: Array = map.get_meta("no_trees", [])
	var reach := level + ramp
	while reach > -(level + ramp):
		var here := middle + road * reach
		clear.append(Vector3(here.x, half_wide + 4.0, here.z))
		reach -= 6.0
	map.set_meta("no_trees", clear)


# --- Culverts ----------------------------------------------------------------

## The stream leaves under the out-wall through a barred arch. The wall is
## not cut: the arch is drawn on both of its faces, wherever they really are.
func _culvert(work: Dictionary) -> bool:
	var at := _v(work["pos"])
	var model: Node3D = map.get("model")
	var wall := model.find_child("out_wall", true, false) as MeshInstance3D
	if wall == null:
		return false
	var faces := wall.mesh.get_faces()
	var xf := wall.global_transform
	# The nearest upright face gives the wall's direction; then both faces.
	var nearest := 60.0
	var normal := Vector3.ZERO
	var near_faces: Array = []
	for t in faces.size() / 3:
		var a := xf * faces[t * 3]
		if absf(a.x - at.x) > 80.0 or absf(a.z - at.z) > 80.0:
			continue
		var b := xf * faces[t * 3 + 1]
		var c := xf * faces[t * 3 + 2]
		var n := (b - a).cross(c - a).normalized()
		if absf(n.y) > 0.3:
			continue
		near_faces.append([a, b, c, n])
		var centre := (a + b + c) / 3.0
		var away := Vector2(centre.x - at.x, centre.z - at.z).length()
		if away < nearest:
			nearest = away
			normal = Vector3(n.x, 0.0, n.z).normalized()
	if normal == Vector3.ZERO:
		return false
	var lo := INF
	var hi := -INF
	for face: Array in near_faces:
		var n: Vector3 = face[3]
		if absf(n.dot(normal)) < 0.95:
			continue
		var centre: Vector3 = (face[0] + face[1] + face[2]) / 3.0
		if Vector2(centre.x - at.x, centre.z - at.z).length() > nearest + 14.0:
			continue
		var off := (centre - at).dot(normal)
		lo = minf(lo, off)
		hi = maxf(hi, off)
	if hi - lo < 2.0 or hi - lo > 20.0:
		return false
	for side: Array in [[hi, normal], [lo, -normal]]:
		var foot: Vector3 = at + normal * side[0]
		foot.y = _land(foot.x, foot.z) + 0.1
		_water_gate(foot, side[1], 5.0, 3.6, Color(0.42, 0.41, 0.38))
	return true


# --- Wood yards --------------------------------------------------------------

func _wood_yard(work: Dictionary) -> void:
	var size: Array = work["size"]
	var origin := _v(work["pos"])
	var at := Transform3D(Basis(Vector3.UP, deg_to_rad(work["yaw"])), origin)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(work["id"])
	var half := Vector2(size[0] * 0.5, size[1] * 0.5)
	var stand := func(local: Vector3) -> Vector3:
		var p := at * local
		p.y = _land(p.x, p.z) + 0.3 + local.y
		return p
	# A fence round it, open on one long side for the carts.
	var posts := 0
	for edge: Array in [[Vector2(-half.x, -half.y), Vector2(half.x, -half.y)], [Vector2(half.x, -half.y), Vector2(half.x, half.y)], [Vector2(-half.x, half.y), Vector2(-half.x, -half.y)],
			[Vector2(half.x, half.y), Vector2(half.x * 0.35, half.y)], [Vector2(-half.x * 0.35, half.y), Vector2(-half.x, half.y)]]:
		var from: Vector2 = edge[0]
		var to: Vector2 = edge[1]
		var count := maxi(1, roundi(from.distance_to(to) / 2.5))
		for k in count + 1:
			var p := from.lerp(to, float(k) / count)
			things.box(stand.call(Vector3(p.x, 0.7, p.y)), Vector3(0.14, 0, 0), Vector3(0, 1.4, 0), Vector3(0, 0, 0.14), TIMBER)
			posts += 1
			if k < count:
				var q := from.lerp(to, float(k + 1) / count)
				for rail: float in [0.55, 1.15]:
					var a: Vector3 = stand.call(Vector3(p.x, rail, p.y))
					var b: Vector3 = stand.call(Vector3(q.x, rail, q.y))
					things.box((a + b) * 0.5, b - a, Vector3(0, 0.1, 0), (b - a).normalized().cross(Vector3.UP) * 0.05, TIMBER)
	# Stacks of logs: rows of round timber, three tiers high.
	for stack in 6:
		var centre := Vector3(-half.x + 6.0 + (stack % 3) * 11.0, 0.0, -half.y + 5.0 + (stack / 3) * 9.0)
		var long := rng.randf_range(5.0, 7.5)
		var thick := rng.randf_range(0.38, 0.55)
		for tier in 3:
			var logs := 6 - tier
			for k in logs:
				var local := centre + Vector3(0.0, thick * (0.5 + tier * 0.87), (k - (logs - 1) * 0.5) * thick)
				var mid: Vector3 = stand.call(local)
				var axis := at.basis.x * long * rng.randf_range(0.94, 1.0)
				var wide := at.basis.z * thick
				things.cyl(mid, Vector3.UP * thick, axis, wide, BARK.lerp(SAWN, rng.randf() * 0.25))
	# Sawn boards in piles with sticks between, under an open shed.
	var shed := Vector3(half.x - 9.0, 0.0, -half.y + 7.0)
	for sx: float in [-5.0, 5.0]:
		for sz: float in [-3.5, 3.5]:
			things.box(stand.call(shed + Vector3(sx, 1.6, sz)), Vector3(0.22, 0, 0), Vector3(0, 3.2, 0), Vector3(0, 0, 0.22), TIMBER)
	var roof: Vector3 = stand.call(shed + Vector3(0.0, 3.5, 0.0))
	for hand: float in [-1.0, 1.0]:
		var slope := (at.basis.z * hand * 2.2 + Vector3.UP * -0.75)
		things.box(roof + at.basis.z * hand * 2.1 + Vector3.UP * 0.1, at.basis.x * 11.6, slope.normalized().cross(at.basis.x) * 0.12, slope * 2.0, TILE)
	for pile in 3:
		for layer in 5:
			things.box(stand.call(shed + Vector3(-3.4 + pile * 3.4, 0.25 + layer * 0.3, 0.0)), at.basis.x * 2.6, Vector3(0, 0.2, 0), at.basis.z * 4.6, SAWN.lerp(TIMBER, layer * 0.05), Soup.bands(8.0))
	# A sawing trestle with a log on it, and a pile of offcuts.
	var trestle := Vector3(half.x - 10.0, 0.0, half.y - 7.0)
	for sx: float in [-1.6, 1.6]:
		things.box(stand.call(trestle + Vector3(sx, 0.55, 0.0)), at.basis.x * 0.15, Vector3(0, 1.1, 0), at.basis.z * 1.3, TIMBER)
	things.cyl(stand.call(trestle + Vector3(0.0, 1.35, 0.0)), Vector3.UP * 0.5, at.basis.x * 5.2, at.basis.z * 0.5, BARK)
	for k in 14:
		var where := trestle + Vector3(rng.randf_range(2.5, 6.0), 0.12 + rng.randf() * 0.3, rng.randf_range(-2.0, 2.0))
		things.box(stand.call(where), at.basis.x.rotated(Vector3.UP, rng.randf() * 3.0) * rng.randf_range(0.6, 1.3), Vector3(0, 0.12, 0), at.basis.z * 0.2, SAWN)


# --- Cisterns ----------------------------------------------------------------

## The cistern is under the square. What shows is its head: a draw-well
## under a tiled roof on four posts, and an iron grating in the paving over
## the hatch. Put where there is room beside the middle of the square, clear
## of the race lap.
func _cistern_head(work: Dictionary) -> bool:
	var tier: int = work["tier"]
	var floor_y := (tier - 1) * STEP
	var want := _v(work["pos"])
	want.y = floor_y
	if work.has("cistern"):
		# The hall is cut in the model's rock; this is the water it stands in.
		var hall: Dictionary = work["cistern"]
		var frame := Transform3D(Basis(Vector3.UP, deg_to_rad(work["yaw"])), want)
		var level: float = -float(hall["deep"]) + 1.1
		things.box(frame * Vector3(0.0, level, 0.0), frame.basis.x * (2.0 * float(hall["hall"]) + 0.6), Vector3(0, 0.1, 0), frame.basis.z * (2.0 * float(hall["half_wide"])), WATER)
		for hand: float in [-1.0, 1.0]:
			# A lamp at the foot of each ramp.
			things.box(frame * Vector3(hand * (float(hall["hall"]) - 0.4), -float(hall["deep"]) + 3.4, float(hall["half_wide"]) - 0.15), Vector3(0.3, 0, 0), Vector3(0, 0.4, 0), Vector3(0, 0, 0.3), LAMP, Soup.lamp(1.0))
			_light(frame * Vector3(hand * (float(hall["hall"]) - 1.2), -float(hall["deep"]) + 3.4, float(hall["half_wide"]) - 1.0), 16.0, 2.0)
	var out := Vector3(want.x, 0.0, want.z).normalized()
	var along := Vector3.UP.cross(out)
	var spot := Vector3.INF
	for try: Vector2 in [Vector2(0, 0), Vector2(0, 7), Vector2(0, -7), Vector2(7, 0), Vector2(-7, 0), Vector2(7, 7), Vector2(-7, -7), Vector2(7, -7), Vector2(-7, 7),
			Vector2(0, 12), Vector2(0, -12), Vector2(12, 0), Vector2(-12, 0), Vector2(12, 10), Vector2(-12, -10), Vector2(-12, 10), Vector2(12, -10), Vector2(0, 17), Vector2(0, -17), Vector2(17, 0), Vector2(-17, 0)]:
		var p := want + out * try.x + along * try.y
		var free: bool = not houses.call("near_lap", p, 7.0)
		for corner: Vector2 in [Vector2(0, 0), Vector2(3, 3), Vector2(-3, 3), Vector2(3, -3), Vector2(-3, -3)]:
			free = free and houses.call("open_ground", p + out * corner.x + along * corner.y, {}, 0.15, 1.0)
		if free:
			spot = p
			break
	if spot == Vector3.INF:
		return false
	var at := Transform3D(Basis(along, Vector3.UP, along.cross(Vector3.UP)), spot)
	var st := _begin()
	# The kerb: eight stones round the shaft, and a step.
	var sides := 8
	for k in sides:
		var a := TAU * k / sides
		var b := TAU * (k + 1) / sides
		var corners := func(radius: float, y: float) -> Array:
			return [at * Vector3(cos(a) * radius, y, sin(a) * radius), at * Vector3(cos(b) * radius, y, sin(b) * radius)]
		var inner_low: Array = corners.call(1.05, 0.0)
		var outer_low: Array = corners.call(1.5, 0.0)
		var inner_high: Array = corners.call(1.05, 0.95)
		var outer_high: Array = corners.call(1.5, 0.95)
		Ramparts._solid(st, [inner_low[0], outer_low[0], outer_low[1], inner_low[1]], [inner_high[0], outer_high[0], outer_high[1], inner_high[1]])
		var step_low: Array = corners.call(2.1, 0.0)
		var step_high: Array = corners.call(2.1, 0.2)
		var kerb_step: Array = corners.call(1.5, 0.2)
		Ramparts._solid(st, [outer_low[0], step_low[0], step_low[1], outer_low[1]], [kerb_step[0], step_high[0], step_high[1], kerb_step[1]])
	# Four posts and the roof they carry.
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_block(st, at, Vector3(sx * 1.75 - 0.14, 0.0, sz * 1.75 - 0.14), Vector3(sx * 1.75 + 0.14, 3.0, sz * 1.75 + 0.14))
	_block(st, at, Vector3(-2.3, 3.0, -2.3), Vector3(2.3, 3.2, 2.3))
	_add(st, work["id"], _white, true)
	var roof := _begin()
	var tip := at * Vector3(0.0, 4.7, 0.0)
	var eaves := [at * Vector3(-2.5, 3.2, -2.5), at * Vector3(2.5, 3.2, -2.5), at * Vector3(2.5, 3.2, 2.5), at * Vector3(-2.5, 3.2, 2.5)]
	for k in 4:
		Ramparts._tri(roof, eaves[k], eaves[(k + 1) % 4], tip, (eaves[k] + eaves[(k + 1) % 4]) * 0.5 - spot + Vector3.UP * 3.0)
	_add(roof, String(work["id"]) + "_roof", _tiles, true)
	# The dark of the shaft, the windlass and its bucket.
	things.cyl(at * Vector3(0.0, 0.9, 0.0), at.basis.x * 2.1, Vector3(0, 0.04, 0), at.basis.z * 2.1, DARK)
	things.cyl(at * Vector3(0.0, 2.2, 0.0), Vector3.UP * 0.28, at.basis.x * 3.3, at.basis.z * 0.28, TIMBER)
	things.box(at * Vector3(0.3, 1.75, 0.0), Vector3(0.03, 0, 0), Vector3(0, 0.9, 0), Vector3(0, 0, 0.03), SAWN)
	things.cyl(at * Vector3(0.3, 1.2, 0.0), at.basis.x * 0.42, Vector3(0, 0.45, 0), at.basis.z * 0.42, TIMBER, Soup.bands(3.0))
	# The hatch: a grating in the paving beside it.
	var hatch := at * Vector3(4.2, 0.03, 0.0)
	things.box(hatch, at.basis.x * 2.2, Vector3(0, 0.05, 0), at.basis.z * 3.0, DARK)
	for k in 9:
		things.box(hatch + at.basis.z * (k - 4) * 0.33 + Vector3.UP * 0.03, at.basis.x * 2.2, Vector3(0, 0.04, 0), at.basis.z * 0.06, IRON)
	for hand: float in [-1.0, 1.0]:
		things.box(hatch + at.basis.x * hand * 1.2 + Vector3.UP * 0.02, at.basis.x * 0.25, Vector3(0, 0.1, 0), at.basis.z * 3.5, Color(0.6, 0.59, 0.56))
		things.box(hatch + at.basis.z * hand * 1.62 + Vector3.UP * 0.02, at.basis.x * 2.65, Vector3(0, 0.1, 0), at.basis.z * 0.25, Color(0.6, 0.59, 0.56))
	return true


# --- Water mains ---------------------------------------------------------------

## A covered channel from tier to tier under the ramp: what shows is the
## line of its cover slabs, 2 m out from the cliff, and an iron cover at
## either end.
func _water_main(work: Dictionary) -> void:
	var top := _v(work["pos"])
	var foot := _v(work["end"])
	var radius := Vector2(top.x, top.z).length()
	var from := atan2(-top.z, top.x)
	var to := from + angle_difference(from, atan2(-foot.z, foot.x))
	var count := maxi(2, roundi(absf(to - from) * radius / 1.25))
	var before := Vector3.INF
	for k in count + 1:
		var f := float(k) / count
		var angle := lerpf(from, to, f)
		var p := Vector3(radius * cos(angle), lerpf(top.y, foot.y, f), -radius * sin(angle))
		var ground: float = houses.call("ground_at", p.x, p.z, p.y + 2.5)
		if ground == -INF or absf(ground - p.y) > 4.0:
			ground = p.y
		p.y = ground
		if before != Vector3.INF:
			var run := p - before
			var across := Vector3(run.x, 0.0, run.z).normalized().cross(Vector3.UP)
			var end := k == 1 or k == count
			things.box((p + before) * 0.5 + Vector3.UP * 0.035, run * 0.93, run.normalized().cross(across) * 0.05, across * (1.1 if end else 0.9), IRON if end else Color(0.74, 0.73, 0.69), Soup.bands(6.0) if end else Soup.NONE)
		before = p


## Where the pressure main leaves the saddle and goes into the rock: a small
## stone house over the valve, with a door.
func _valve_house(work: Dictionary) -> void:
	var at_pipe := _v(work["pos"])
	var toward := (_v(work["end"]) - at_pipe)
	var along := Vector3(toward.x, 0.0, toward.z).normalized()
	var ground: float = houses.call("ground_at", at_pipe.x, at_pipe.z, at_pipe.y + 3.0)
	if ground == -INF or absf(ground - at_pipe.y) > 6.0:
		ground = at_pipe.y
	var at := _frame(Vector3(at_pipe.x, ground, at_pipe.z), along)
	var st := _begin()
	_block(st, at, Vector3(-1.9, 0.0, -1.6), Vector3(1.9, 2.7, 1.6))
	_add(st, work["id"], _white, true)
	var roof := _begin()
	var eaves := [at * Vector3(-2.2, 2.7, -1.9), at * Vector3(2.2, 2.7, -1.9), at * Vector3(2.2, 2.7, 1.9), at * Vector3(-2.2, 2.7, 1.9)]
	var tip := at * Vector3(0.0, 4.1, 0.0)
	for k in 4:
		Ramparts._tri(roof, eaves[k], eaves[(k + 1) % 4], tip, (eaves[k] + eaves[(k + 1) % 4]) * 0.5 - at.origin)
	_add(roof, "W-RISER_roof", _tiles, true)
	_door(at * Vector3(0.0, 0.0, 1.6), at.basis.z, 1.1, 2.0)
	# The valve's wheel beside the door.
	things.cyl(at * Vector3(1.2, 1.1, 1.72), at.basis.x * 0.7, at.basis.z * 0.08, Vector3(0, 0.7, 0), IRON)


# --- Foot stairs -------------------------------------------------------------

## The stair's measures: flights to a tier, steps to a flight, the width of
## a flight and the length of a landing, m.
const STAIR_FLIGHTS := 8
const STAIR_STEPS := 18
const STAIR_WIDE := 1.0
const STAIR_TREAD := 0.29
const STAIR_LANDING := 1.2

## A stair up the cliff from one tier to the next, of timber: eight narrow
## flights turning back and forth between landings, two lanes deep against
## the rock, in a frame of posts from the ground to a little roof over the
## top landing, tied into the cliff at every landing and cross-braced on its
## open side, with a rail and balusters down both sides of every flight. A
## gangway leads from the top landing to a postern door in the tier above.
## The treads, landings and posts are solid, so the drone can follow it up
## (and thread it); the rails and braces are not.
func _stair(work: Dictionary) -> void:
	var tier: int = work["tier"]
	var cliff := TIER_RADIUS[tier]
	var low := (tier - 1) * STEP
	var high := low + STEP
	var foot := _v(work["pos"])
	var bearing := atan2(-foot.z, foot.x)
	# A frame on the cliff's face at the stair's middle: X along the cliff,
	# Z out from it, the origin at the foot of the rock.
	var out := Vector3(cos(bearing), 0.0, -sin(bearing))
	var along := Vector3(-sin(bearing), 0.0, -cos(bearing))
	var at := Transform3D(Basis(along, Vector3.UP, out), out * (cliff + 0.05) + Vector3(0.0, low, 0.0))
	var run := STAIR_STEPS * STAIR_TREAD
	var half := run * 0.5
	var rise := STEP / STAIR_FLIGHTS
	var riser := rise / STAIR_STEPS
	# The two lanes, each a flight wide, and the frame's outer face.
	var lane: Array[float] = [0.25, 0.25 + STAIR_WIDE + 0.12]
	var deep := lane[1] + STAIR_WIDE + 0.12
	var ends: Array[float] = [-half - STAIR_LANDING, -half, half, half + STAIR_LANDING]
	var st := _begin()

	for flight in STAIR_FLIGHTS:
		var y0 := rise * flight
		var up := 1.0 if flight % 2 == 0 else -1.0
		var z0 := lane[flight % 2]
		# Treads: boards 5 cm thick, open between them.
		for k in STAIR_STEPS:
			var x := -up * half + up * STAIR_TREAD * (k + 0.5)
			var y := y0 + riser * (k + 1)
			_block(st, at, Vector3(x - STAIR_TREAD * 0.5, y - 0.05, z0), Vector3(x + STAIR_TREAD * 0.5, y, z0 + STAIR_WIDE))
		# The two strings the treads sit on, and a rail with balusters over
		# each: thin things, drawn but not solid.
		var a := at * Vector3(-up * half, y0, 0.0)
		var slope := at.basis * Vector3(up * run, rise, 0.0)
		var square := slope.normalized().cross(out)
		for z: float in [z0 + 0.04, z0 + STAIR_WIDE - 0.04]:
			var side := out * z
			things.box(a + side + slope * 0.5 - Vector3(0.0, 0.16, 0.0), slope, square * 0.22, out * 0.07, TIMBER)
			things.box(a + side + slope * 0.5 + Vector3(0.0, 0.95, 0.0), slope, square * 0.07, out * 0.06, SAWN)
			for k in range(1, STAIR_STEPS, 3):
				var p := a + side + slope * (float(k) / STAIR_STEPS)
				things.box(p + Vector3(0.0, 0.47, 0.0), along * 0.045, Vector3(0.0, 0.95, 0.0), out * 0.045, SAWN)
		# The landing this flight arrives at, right across both lanes.
		var top := y0 + rise
		var land_from := up * half
		var land_to := up * (half + STAIR_LANDING)
		_block(st, at, Vector3(minf(land_from, land_to), top - 0.07, 0.15), Vector3(maxf(land_from, land_to), top, deep))
		# Its bearers, carried into the rock, and a knee brace under each.
		for x: float in [land_from + up * 0.12, land_to - up * 0.12]:
			things.box(at * Vector3(x, top - 0.16, deep * 0.5 - 0.3), along * 0.14, Vector3(0.0, 0.18, 0.0), out * (deep + 0.9), TIMBER)
			var strut := at.basis * Vector3(0.0, -1.1, -1.1)
			things.box(at * Vector3(x, top - 0.75, deep - 0.75), along * 0.1, strut, strut.normalized().cross(along) * 0.1, TIMBER)
		# A rail round the landing's open sides.
		var end_x := land_to
		things.box(at * Vector3(end_x, top + 0.98, deep * 0.5 + 0.1), along * 0.06, Vector3(0.0, 0.07, 0.0), out * deep, SAWN)
		things.box(at * Vector3((land_from + land_to) * 0.5, top + 0.98, deep), along * STAIR_LANDING, Vector3(0.0, 0.07, 0.0), out * 0.06, SAWN)
		for k in 4:
			things.box(at * Vector3(end_x, top + 0.49, lerpf(0.3, deep, k / 3.0)), along * 0.045, Vector3(0.0, 0.98, 0.0), out * 0.045, SAWN)

	# The frame: eight posts from the ground to over the top landing, the
	# outer four cross-braced storey by storey, all joined by rails along
	# the cliff at every second landing.
	var tall := STEP + 3.0
	for x: float in ends:
		for z: float in [0.08, deep]:
			_block(st, at, Vector3(x - 0.09, -0.4, z - 0.09), Vector3(x + 0.09, tall, z + 0.09))
	for storey in STAIR_FLIGHTS:
		var y0 := rise * storey
		var a := at * Vector3(ends[1], y0 + 0.2, deep)
		var b := at * Vector3(ends[2], y0 + 0.2, deep)
		var lift := Vector3(0.0, rise - 0.3, 0.0)
		for diagonal: Array in [[a, b + lift], [b, a + lift]]:
			var d: Vector3 = diagonal[1] - diagonal[0]
			things.box((diagonal[0] + diagonal[1]) * 0.5, d, d.normalized().cross(out) * 0.1, out * 0.07, TIMBER)
		things.box(at * Vector3(0.0, y0 + rise, deep), along * (ends[3] - ends[0]), Vector3(0.0, 0.14, 0.0), out * 0.1, TIMBER)
		# The end frames: a cross on each, every other storey.
		if storey % 2 == 0:
			for x: float in [ends[0], ends[3]]:
				var c := at * Vector3(x, y0 + 0.2, 0.08)
				var e := at * Vector3(x, y0 + 0.2, deep)
				var d: Vector3 = (e + lift * 2.0) - c
				things.box(c + d * 0.5, d, d.normalized().cross(along) * 0.09, along * 0.07, TIMBER)

	# The gangway from the top landing along the cliff to the postern, and
	# a rail along it.
	var gang_from := ends[0]
	var gang_to := ends[0] - 2.6
	_block(st, at, Vector3(gang_to, STEP - 0.07, 0.15), Vector3(gang_from, STEP, 0.15 + STAIR_WIDE + 0.2))
	things.box(at * Vector3((gang_from + gang_to) * 0.5, STEP + 0.98, 0.15 + STAIR_WIDE + 0.2), along * 2.6, Vector3(0.0, 0.07, 0.0), out * 0.06, SAWN)
	for k in 3:
		things.box(at * Vector3(lerpf(gang_to, gang_from, k / 2.0), STEP + 0.49, 0.15 + STAIR_WIDE + 0.2), along * 0.045, Vector3(0.0, 0.98, 0.0), out * 0.045, SAWN)
		things.box(at * Vector3(lerpf(gang_to, gang_from, k / 2.0), STEP - 0.6, 0.6), along * 0.1, at.basis * Vector3(0.0, -1.0, -1.0), out * 0.1, TIMBER)
	# A roof of boards over the top landing, sloping away from the rock.
	var roof_slope := at.basis * Vector3(0.0, -0.8, deep + 0.9)
	things.box(at * Vector3((ends[0] + ends[1]) * 0.5, tall + 0.25, deep * 0.5), along * (STAIR_LANDING + 0.8), roof_slope.normalized().cross(along) * 0.06, roof_slope, TILE)
	things.box(at * Vector3((ends[2] + ends[3]) * 0.5, tall + 0.25, deep * 0.5), along * (STAIR_LANDING + 0.8), roof_slope.normalized().cross(along) * 0.06, roof_slope, TILE)
	# A lantern on the post by the foot, and one at the top.
	things.box(at * Vector3(ends[1], 2.3, deep + 0.2), Vector3(0.2, 0, 0), Vector3(0, 0.3, 0), Vector3(0, 0, 0.2), LAMP, Soup.lamp(1.6))
	things.box(at * Vector3(ends[0], STEP + 2.2, deep + 0.2), Vector3(0.2, 0, 0), Vector3(0, 0.3, 0), Vector3(0, 0, 0.2), LAMP, Soup.lamp(1.6))

	var timber := StandardMaterial3D.new()
	timber.albedo_color = SAWN.darkened(0.25)
	timber.roughness = 0.9
	_add(st, work["id"], timber, true)
	# The postern, in the wall of the tier above, at the gangway's end.
	var door_local := (gang_to + 0.65)
	var door_at := at * Vector3(door_local, STEP, -0.03)
	_door(door_at, out, 1.1, 2.1)


# --- Hoist ---------------------------------------------------------------------

## A timber tower beside the keel, from tier 2 to the level of tier 3: four
## posts braced all the way up, a floor on top with a treadwheel and a jib,
## and a rope down the middle with a load on it.
func _hoist(work: Dictionary) -> void:
	var at := Transform3D(Basis(), _v(work["pos"]))
	var size: Array = work["size"]
	var half: float = size[0] * 0.5
	var tall: float = size[2]
	var st := _begin()
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_block(st, at, Vector3(sx * half - 0.2, 0.0, sz * half - 0.2), Vector3(sx * half + 0.2, tall + 3.2, sz * half + 0.2))
	# The top floor, with the hatch the rope runs through left open.
	_block(st, at, Vector3(-half - 0.6, tall - 0.25, -half - 0.6), Vector3(half + 0.6, tall, -1.0))
	_block(st, at, Vector3(-half - 0.6, tall - 0.25, 1.0), Vector3(half + 0.6, tall, half + 0.6))
	_block(st, at, Vector3(-half - 0.6, tall - 0.25, -1.0), Vector3(-1.0, tall, 1.0))
	_block(st, at, Vector3(1.0, tall - 0.25, -1.0), Vector3(half + 0.6, tall, 1.0))
	var timber := StandardMaterial3D.new()
	timber.albedo_color = TIMBER
	timber.roughness = 0.85
	_add(st, "HOIST", timber, true)
	# Rails and braces: every 5.9 m up, a square of rails and a cross on each side.
	var bays := 6
	var bay := tall / bays
	for k in bays:
		var y0 := bay * k
		var y1 := y0 + bay
		for side in 4:
			var turn := Basis(Vector3.UP, side * PI * 0.5)
			var a := at * (turn * Vector3(-half, y0, half))
			var b := at * (turn * Vector3(half, y0, half))
			var up := Vector3(0.0, bay, 0.0)
			var along := b - a
			var face := along.normalized().cross(Vector3.UP)
			things.box((a + b) * 0.5 + up, along, Vector3(0, 0.22, 0), face * 0.16, TIMBER)
			for diagonal: Array in [[a, b + up], [b, a + up]]:
				var d: Vector3 = diagonal[1] - diagonal[0]
				things.box((diagonal[0] + diagonal[1]) * 0.5, d, d.normalized().cross(face) * 0.16, face * 0.12, TIMBER)
	# A roof over the wheel.
	var top := at * Vector3(0.0, tall + 3.2, 0.0)
	for hand: float in [-1.0, 1.0]:
		var slope := Vector3(0.0, -1.3, hand * (half + 0.8))
		things.box(top + slope * 0.5 + Vector3.UP * 1.3, Vector3(size[0] + 1.6, 0, 0), slope.normalized().cross(Vector3.RIGHT) * 0.12, slope, TILE)
	# The treadwheel, its axle, and the jib out over the hatch.
	var wheel := at * Vector3(-1.9, tall + 2.0, 0.0)
	things.cyl(wheel, Vector3(0, 3.6, 0), Vector3(1.1, 0, 0), Vector3(0, 0, 3.6), SAWN, Soup.bands(14.0))
	things.cyl(wheel + Vector3(1.4, 0.0, 0.0), Vector3(0, 0.3, 0), Vector3(4.2, 0, 0), Vector3(0, 0, 0.3), TIMBER)
	# The rope, and a crate hanging half way.
	things.box(at * Vector3(0.0, tall * 0.5 + 6.0, 0.0), Vector3(0.05, 0, 0), Vector3(0, tall - 12.0 + 4.0, 0), Vector3(0, 0, 0.05), SAWN)
	things.box(at * Vector3(0.0, 11.0, 0.0), Vector3(1.3, 0, 0), Vector3(0, 1.1, 0), Vector3(0, 0, 1.3), SAWN, Soup.bands(4.0))


# --- A roofed block, for the small buildings ---------------------------------

## Walls `size` (along, up, across) in the frame `at`, into `walls`, under a
## ridged roof into `roofs` that overhangs by `over` and rises `rise`.
func _hut(walls: SurfaceTool, roofs: SurfaceTool, at: Transform3D, size: Vector3, rise: float, over := 0.4) -> void:
	var hx := size.x * 0.5
	var hz := size.z * 0.5
	_block(walls, at, Vector3(-hx, 0.0, -hz), Vector3(hx, size.y, hz))
	# The gables, in the walls' stone.
	for hand: float in [-1.0, 1.0]:
		Ramparts._tri(walls, at * Vector3(hand * hx, size.y, -hz), at * Vector3(hand * hx, size.y, hz), at * Vector3(hand * hx, size.y + rise, 0.0), at.basis.x * hand)
	var ridge_a := at * Vector3(-hx - over, size.y + rise + 0.1, 0.0)
	var ridge_b := at * Vector3(hx + over, size.y + rise + 0.1, 0.0)
	for hand: float in [-1.0, 1.0]:
		var drop := rise * (hz + over) / hz
		var eave_a := at * Vector3(-hx - over, size.y + rise + 0.1 - drop, hand * (hz + over))
		var eave_b := at * Vector3(hx + over, size.y + rise + 0.1 - drop, hand * (hz + over))
		Ramparts._quad(roofs, ridge_a, ridge_b, eave_b, eave_a, at.basis.z * hand + Vector3.UP)
		Ramparts._quad(roofs, ridge_a - Vector3.UP * 0.02, ridge_b - Vector3.UP * 0.02, eave_b - Vector3.UP * 0.02, eave_a - Vector3.UP * 0.02, -at.basis.z * hand - Vector3.UP)


# --- Gates 2 to 6 ------------------------------------------------------------

## A gatehouse over gate `k + 1` (through the wall of tier `k + 1`), between
## the two towers the model gives it; the gate's leaves standing open inside
## and its portcullis drawn up into the head of the opening.
func _gatehouse(k: int, bearing: float) -> void:
	var radius := TIER_RADIUS[k]
	var floor_y := k * STEP
	var top := floor_y + 10.0
	var out := Ramparts._p(bearing, 1.0, 0.0)
	var along := Vector3.UP.cross(out)
	var at := Transform3D(Basis(along, Vector3.UP, along.cross(Vector3.UP)), Ramparts._p(bearing, radius - 2.0, top))
	var walls := _begin()
	var roofs := _begin()
	_hut(walls, roofs, at, Vector3(13.0, 4.4, 6.4), 2.6, 0.5)
	_add(walls, "G%d_gatehouse" % (k + 1), _white, true)
	_add(roofs, "G%d_gatehouse_roof" % (k + 1), _tiles, true)
	# Windows to the field and to the city.
	for face: float in [-1.0, 1.0]:
		for col in [-4.0, 0.0, 4.0]:
			things.box(at * Vector3(col, 2.3, face * 3.22), along * 0.9, Vector3(0, 1.5, 0), out * 0.06, DARK)
			things.box(at * Vector3(col, 1.45, face * 3.26), along * 1.3, Vector3(0, 0.14, 0), out * 0.14, Color(0.7, 0.69, 0.66))
	# The leaves: swung right back, edge on to the street.
	var hinge := Ramparts._p(bearing, radius - 4.2, floor_y)
	for hand: float in [-1.0, 1.0]:
		var leaf := hinge + along * hand * 5.25 - out * 2.5 + Vector3.UP * 3.8
		things.box(leaf, along * 0.28, Vector3(0, 7.6, 0), out * 5.0, TIMBER, Soup.bands(6.0))
		for band: float in [-2.6, 0.0, 2.6]:
			things.box(leaf + Vector3.UP * band - along * hand * 0.16, along * 0.06, Vector3(0, 0.3, 0), out * 5.0, IRON)
	# The portcullis, its feet just showing under the head of the opening.
	var grid := Ramparts._p(bearing, radius - 2.0, floor_y)
	for n in range(-7, 8):
		things.box(grid + along * n * 0.66 + Vector3.UP * 7.25, along * 0.1, Vector3(0, 1.5, 0), out * 0.1, IRON)
	for row: float in [6.75, 7.5]:
		things.box(grid + Vector3.UP * row, along * 9.9, Vector3(0, 0.1, 0), out * 0.08, IRON)


## The seventh gate is a tunnel that climbs into the citadel court: lamps
## down both its walls, a low wall round its mouth, and a lodge for the
## guard beside it.
func _seventh_gate() -> void:
	# Its foot is on the keel tunnel's street at that tunnel's west wall, its
	# head in the court (as the generator cuts it).
	var low := Vector3(SEVENTH_FOOT, 5.0 * STEP, 0.0)
	var high := Vector3(SEVENTH_HEAD, 6.0 * STEP, 0.0)
	var count := 9
	for n in count:
		var p := low.lerp(high, (n + 0.5) / count)
		for hand: float in [-1.0, 1.0]:
			var on_wall := p + Vector3(0.0, 2.7, hand * 4.9)
			things.box(on_wall, Vector3(0.24, 0, 0), Vector3(0, 0.34, 0), Vector3(0, 0, 0.2), LAMP, Soup.lamp(1.0))
			things.box(on_wall + Vector3(0.0, -0.24, hand * 0.05), Vector3(0.3, 0, 0), Vector3(0, 0.08, 0), Vector3(0, 0, 0.3), IRON)
		_light(p + Vector3(0.0, 3.2, 0.0), 13.0, 1.8)
	# The mouth in the court: the floor is open from x = 54.4 to where the
	# tunnel's roof comes up through it.
	var court := 6.0 * STEP
	var east := SEVENTH_FOOT - (court - 9.0 - 5.0 * STEP) * (SEVENTH_FOOT - SEVENTH_HEAD) / STEP + 0.6
	var st := _begin()
	var frame := Transform3D(Basis(), Vector3(0.0, court, 0.0))
	for hand: float in [-1.0, 1.0]:
		if houses.call("open_ground", Vector3(62.0, court, hand * 6.2), {}, 0.3):
			_block(st, frame, Vector3(54.4, 0.0, hand * 5.7 - 0.2), Vector3(east, 1.1, hand * 5.7 + 0.2))
	if houses.call("open_ground", Vector3(east + 0.8, court, 0.0), {}, 0.3):
		_block(st, frame, Vector3(east - 0.2, 0.0, -5.9), Vector3(east + 0.2, 1.1, 5.9))
	_add(st, "G7_mouth", _white, true)
	for hand: float in [-1.0, 1.0]:
		var spot := Vector3(63.0, court, hand * 10.5)
		var free := true
		for corner: Vector2 in [Vector2(0, 0), Vector2(2.6, 2.2), Vector2(-2.6, 2.2), Vector2(2.6, -2.2), Vector2(-2.6, -2.2)]:
			free = free and houses.call("open_ground", spot + Vector3(corner.x, 0.0, corner.y), {}, 0.2, 0.5)
		if not free:
			continue
		var walls := _begin()
		var roofs := _begin()
		var at := Transform3D(Basis(), spot)
		_hut(walls, roofs, at, Vector3(4.6, 2.8, 3.8), 1.5)
		_add(walls, "G7_lodge", _white, true)
		_add(roofs, "G7_lodge_roof", _tiles, true)
		_door(spot + Vector3(0.0, 0.0, -hand * 1.9), Vector3(0.0, 0.0, -hand), 1.0, 2.0)
		break


# --- Out in the townlands ----------------------------------------------------

## A small roofed watch post on top of the out-wall.
func _patrol_post(work: Dictionary) -> void:
	var at := _v(work["at"])
	var along := _v(work["along"])
	at.y = _land(at.x, at.z) + 12.3
	var frame := _frame(at, along)
	_hut(_far_walls, _far_roofs, frame, Vector3(7.0, 4.2, 9.2), 2.2, 0.5)
	for face: float in [-1.0, 1.0]:
		for col: float in [-2.0, 2.0]:
			things.box(frame * Vector3(col, 2.2, face * 4.62), frame.basis.x * 0.2, Vector3(0, 1.3, 0), frame.basis.z * 0.06, DARK)


## At a watermill: its wheel, the race that turns it, and stepping stones
## across the stream a little way below.
func _mill_works(work: Dictionary) -> void:
	var at := _v(work["at"])
	var along := _v(work["along"]).normalized()
	var side := _v(work["side"]).normalized()
	var surface := func(p: Vector3) -> Vector3:
		return Vector3(p.x, _land(p.x, p.z) + 0.3, p.z)
	# The wheel stands in the race, against the mill's stream side.
	var hub: Vector3 = surface.call(at + side * 4.2) + Vector3.UP * 2.1
	things.cyl(hub, Vector3(0, 4.8, 0), side * 1.1, along * 4.8, SAWN, Soup.bands(16.0))
	things.cyl(hub, Vector3(0, 0.35, 0), side * 2.6, along * 0.35, TIMBER)
	# The race: a narrow stone channel taken off the stream above the mill
	# and let back into it below.
	var pieces := 20
	for n in pieces:
		var f0 := -42.0 + 62.0 * n / pieces
		var f1 := -42.0 + 62.0 * (n + 1) / pieces
		var swing := func(f: float) -> float:
			# In from the stream's edge, along beside it, and back.
			return 4.2 * smoothstep(-42.0, -30.0, f) * (1.0 - smoothstep(12.0, 20.0, f)) + 2.4
		var a: Vector3 = surface.call(at + along * f0 + side * swing.call(f0))
		var b: Vector3 = surface.call(at + along * f1 + side * swing.call(f1))
		var run := b - a
		var across := Vector3(run.x, 0.0, run.z).normalized().cross(Vector3.UP)
		things.box((a + b) * 0.5 + Vector3.UP * 0.1, run * 1.05, Vector3(0, 0.06, 0), across * 1.4, WATER)
		for hand: float in [-1.0, 1.0]:
			things.box((a + b) * 0.5 + across * hand * 0.9 + Vector3.UP * 0.2, run * 1.05, Vector3(0, 0.4, 0), across * 0.4, Color(0.5, 0.48, 0.44))
	# The ford.
	var ford := at + along * 34.0
	for n in range(-5, 6):
		var stone: Vector3 = surface.call(ford + side * n * 0.95)
		things.cyl(stone + Vector3.UP * 0.1, side * 0.8, Vector3(0, 0.3, 0), along * 0.7, Color(0.46, 0.45, 0.42))
	for hand: float in [-1.0, 1.0]:
		var bank: Vector3 = surface.call(ford + side * hand * 7.5)
		things.box(bank + Vector3.UP * 0.03, side * 5.0, Vector3(0, 0.06, 0), along * 3.0, Color(0.45, 0.40, 0.31))


## A draw-well under a tiled roof on four posts, standing in the frame `at`.
func _well(at: Transform3D, name: String) -> void:
	var st := _begin()
	var sides := 8
	for k in sides:
		var a := TAU * k / sides
		var b := TAU * (k + 1) / sides
		Ramparts._solid(st, [at * Vector3(cos(a) * 0.9, 0.0, sin(a) * 0.9), at * Vector3(cos(a) * 1.3, 0.0, sin(a) * 1.3), at * Vector3(cos(b) * 1.3, 0.0, sin(b) * 1.3), at * Vector3(cos(b) * 0.9, 0.0, sin(b) * 0.9)],
				[at * Vector3(cos(a) * 0.9, 0.9, sin(a) * 0.9), at * Vector3(cos(a) * 1.3, 0.9, sin(a) * 1.3), at * Vector3(cos(b) * 1.3, 0.9, sin(b) * 1.3), at * Vector3(cos(b) * 0.9, 0.9, sin(b) * 0.9)])
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_block(st, at, Vector3(sx * 1.5 - 0.12, 0.0, sz * 1.5 - 0.12), Vector3(sx * 1.5 + 0.12, 2.8, sz * 1.5 + 0.12))
	_add(st, name, _grey, true)
	var roof := _begin()
	var tip := at * Vector3(0.0, 4.2, 0.0)
	var eaves := [at * Vector3(-2.1, 2.8, -2.1), at * Vector3(2.1, 2.8, -2.1), at * Vector3(2.1, 2.8, 2.1), at * Vector3(-2.1, 2.8, 2.1)]
	for k in 4:
		Ramparts._tri(roof, eaves[k], eaves[(k + 1) % 4], tip, (eaves[k] + eaves[(k + 1) % 4]) * 0.5 - at.origin + Vector3.UP * 3.0)
	_add(roof, name + "_roof", _tiles, false)
	things.cyl(at * Vector3(0.0, 0.86, 0.0), at.basis.x * 1.8, Vector3(0, 0.04, 0), at.basis.z * 1.8, DARK)
	things.cyl(at * Vector3(0.0, 2.0, 0.0), Vector3.UP * 0.24, at.basis.x * 2.9, at.basis.z * 0.24, TIMBER)


## A village's green: a well and a stone cross on steps beside the road,
## where there is room between the houses; and behind the houses on both
## sides, fenced garden plots with their beds.
func _village_green(work: Dictionary) -> void:
	var centre := _v(work["at"])
	var along := _v(work["along"]).normalized()
	var across := Vector3(-along.z, 0.0, along.x)
	var long: float = work["long"]
	var stand := func(t: float, lateral: float) -> Vector3:
		var p := centre + along * t + across * lateral
		p.y = _land(p.x, p.z) + 0.3
		return p
	var room := func(t: float, lateral: float, reach: float) -> bool:
		for corner: Vector2 in [Vector2(0, 0), Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			if houses.call("inside_block", stand.call(t + corner.x * reach, lateral + corner.y * reach) + Vector3.UP, {}, 2.0):
				return false
		return true
	var green := Vector2(0.0, 17.0)
	var found := false
	for t: float in [0.0, 24.0, -24.0, 48.0, -48.0, 72.0, -72.0, 96.0, -96.0]:
		for lateral: float in [15.0, -15.0, 21.0, -21.0]:
			if not found and room.call(t, lateral, 7.0):
				green = Vector2(t, lateral)
				found = true
	var id: String = work["id"]
	var spot: Vector3 = stand.call(green.x, green.y)
	var frame := _frame(spot, along)
	_well(frame, id + "_well")
	# The cross: three steps, a shaft and a head.
	var cross: Vector3 = stand.call(green.x + 6.5, green.y)
	var cross_frame := _frame(cross, along)
	var st := _begin()
	for step in 3:
		var half := 1.5 - step * 0.4
		_block(st, cross_frame, Vector3(-half, step * 0.25, -half), Vector3(half, (step + 1) * 0.25, half))
	_block(st, cross_frame, Vector3(-0.14, 0.75, -0.14), Vector3(0.14, 3.6, 0.14))
	_block(st, cross_frame, Vector3(-0.6, 2.9, -0.12), Vector3(0.6, 3.15, 0.12))
	_add(st, id + "_cross", _grey, true)
	# A bench either side of the well.
	for hand: float in [-1.0, 1.0]:
		var bench: Vector3 = stand.call(green.x - 4.2, green.y + hand * 2.2)
		things.box(bench + Vector3.UP * 0.45, along * 0.4, Vector3(0, 0.08, 0), across * 1.7, SAWN)
		for leg: float in [-0.7, 0.7]:
			things.box(bench + across * leg + Vector3.UP * 0.22, along * 0.3, Vector3(0, 0.44, 0), across * 0.08, TIMBER)
	# Garden plots: 12 m along the village by 14 m deep, behind the houses.
	var t := -long * 0.5 + 14.0
	while t < long * 0.5 - 14.0:
		for hand: float in [-1.0, 1.0]:
			if not room.call(t, hand * 41.0, 6.5):
				continue
			var plot: Vector3 = stand.call(t, hand * 41.0)
			for edge: Array in [[along * 6.0, across * 14.0], [-along * 6.0, across * 14.0], [across * 7.0, along * 12.0], [-across * 7.0, along * 12.0]]:
				var off: Vector3 = edge[0]
				var run: Vector3 = edge[1]
				things.box(plot + off + Vector3.UP * 0.45, run, Vector3(0, 0.9, 0), run.normalized().cross(Vector3.UP) * 0.07, Color(0.33, 0.25, 0.14), Soup.bands(5.0))
			for bed in 4:
				var row := plot + along * (bed - 1.5) * 2.7
				things.box(row + Vector3.UP * 0.08, along * 1.9, Vector3(0, 0.16, 0), across * 12.4, SOIL)
				for line: float in [-0.45, 0.45]:
					things.box(row + along * line + Vector3.UP * 0.3, along * 0.5, Vector3(0, 0.34, 0), across * 12.0, LEAF.lerp(Color(0.22, 0.3, 0.08), fmod(bed * 0.37 + t * 0.013, 1.0)))
		t += 15.0


## A stone barn under thatch, out in the fields.
func _barn(work: Dictionary) -> void:
	var at := _v(work["at"])
	at.y = _land(at.x, at.z)
	var frame := _frame(at, _v(work["along"]))
	_hut(_far_walls, _far_thatch, frame, Vector3(11.0, 3.4, 6.6), 3.0, 0.6)
	_door(frame * Vector3(0.0, 0.3, 3.3), frame.basis.z, 2.6, 2.7)


# --- Smithies ----------------------------------------------------------------

const KIT_FORGE := "res://fab_assets/medieval_village_kit/glTF/Prefab_Forge.gltf"

## A forge in a lot of tier 1's outer row: the building at one end, open to
## the street, and a yard at the other.
func _smithy(work: Dictionary) -> void:
	var middle := _v(work["at"])
	var long: float = work["long"]
	var deep: float = work["deep"]
	# The street is towards the city's middle.
	var front := -Vector3(middle.x, 0.0, middle.z).normalized()
	var at := Transform3D(Basis(Vector3.UP.cross(front), Vector3.UP, front), middle)
	# The forge is 6 m by 4 m with its open side to +Z, its corner at the origin.
	var forge := at * Transform3D(Basis(), Vector3(-long * 0.5 + 0.7, 0.0, deep * 0.5 - 1.2))
	var id: String = work["id"]
	var holder := Node3D.new()
	holder.name = id
	holder.transform = forge
	root.add_child(holder)
	# Solid: the back and side walls and the two slopes of the roof.
	var solid := PackedVector3Array()
	var quad := func(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
		for p: Vector3 in [a, b, c, a, c, d]:
			solid.append(p)
	quad.call(Vector3(0, 0, -4), Vector3(6, 0, -4), Vector3(6, 3, -4), Vector3(0, 3, -4))
	quad.call(Vector3(0, 0, -4), Vector3(0, 0, 0), Vector3(0, 3, 0), Vector3(0, 3, -4))
	quad.call(Vector3(6, 0, -4), Vector3(6, 0, 0), Vector3(6, 3, 0), Vector3(6, 3, -4))
	quad.call(Vector3(-0.5, 2.7, 0.5), Vector3(6.5, 2.7, 0.5), Vector3(6.5, 5.3, -2), Vector3(-0.5, 5.3, -2))
	quad.call(Vector3(-0.5, 2.7, -4.5), Vector3(6.5, 2.7, -4.5), Vector3(6.5, 5.3, -2), Vector3(-0.5, 5.3, -2))
	holder.set_meta("collision_faces", solid)
	var from_kit: bool = not map.get("simple") and houses.get("kits") != null and ResourceLoader.exists(KIT_FORGE)
	if from_kit:
		var scene: PackedScene = load(KIT_FORGE)
		var model: Node3D = scene.instantiate()
		model.add_to_group("no_collision")
		holder.add_child(model)
		for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
			part.visibility_range_end = 450.0
	else:
		_drawn_forge(holder, forge)
	# The fire in the hearth: seen by day as a glow, and lit at night.
	things.box(forge * Vector3(1.2, 1.05, -3.3), forge.basis.x * 0.8, Vector3(0, 0.25, 0), forge.basis.z * 0.5, Color(1.0, 0.42, 0.10), Soup.lamp(1.0))
	# The yard: from the forge's end wall to the far end of the lot.
	var yard_from := -long * 0.5 + 7.6
	var yard_to := long * 0.5 - 0.4
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(id)
	# A low wall along the street with a gap, and a sign on a post by it.
	var edge := deep * 0.5 - 0.5
	var gap := lerpf(yard_from, yard_to, 0.35)
	var wall := _begin()
	if gap - 1.3 > yard_from + 0.4:
		_block(wall, at, Vector3(yard_from, 0.0, edge - 0.2), Vector3(gap - 1.3, 1.1, edge + 0.2))
	if yard_to > gap + 1.7:
		_block(wall, at, Vector3(gap + 1.3, 0.0, edge - 0.2), Vector3(yard_to, 1.1, edge + 0.2))
	_add(wall, id + "_yard_wall", _grey, true)
	var post := at * Vector3(gap + 1.5, 0.0, edge + 0.1)
	things.box(post + Vector3.UP * 1.7, at.basis.x * 0.14, Vector3(0, 3.4, 0), at.basis.z * 0.14, TIMBER)
	things.box(post + Vector3.UP * 3.2 + at.basis.z * 0.5, at.basis.x * 0.08, Vector3(0, 0.08, 0), at.basis.z * 1.0, IRON)
	things.box(post + Vector3.UP * 2.75 + at.basis.z * 0.6, at.basis.x * 0.05, Vector3(0, 0.7, 0), at.basis.z * 0.7, IRON)
	# A horseshoe on the sign: three sides of a square.
	for piece: Array in [[Vector3(0.0, 0.2, 0.0), Vector3(0.0, 0.07, 0.4)], [Vector3(0.0, 0.0, -0.17), Vector3(0.0, 0.4, 0.07)], [Vector3(0.0, 0.0, 0.17), Vector3(0.0, 0.4, 0.07)]]:
		var off: Vector3 = piece[0]
		var size: Vector3 = piece[1]
		for face: float in [-1.0, 1.0]:
			things.box(post + Vector3.UP * (2.75 + off.y) + at.basis.z * (0.6 + off.z) + at.basis.x * face * 0.035, at.basis.x * 0.02, Vector3(0, size.y, 0), at.basis.z * size.z, Color(0.75, 0.72, 0.62))
	# Charcoal: a heap in a three-sided timber bin against the back.
	var bin := Vector3(lerpf(yard_from, yard_to, 0.75), 0.0, -deep * 0.5 + 1.6)
	for side: Array in [[Vector3(0.0, 0.5, -1.1), Vector3(3.0, 1.0, 0.1)], [Vector3(-1.5, 0.5, 0.0), Vector3(0.1, 1.0, 2.2)], [Vector3(1.5, 0.5, 0.0), Vector3(0.1, 1.0, 2.2)]]:
		var off: Vector3 = side[0]
		var size: Vector3 = side[1]
		things.box(at * (bin + off), at.basis.x * size.x, Vector3(0, size.y, 0), at.basis.z * size.z, TIMBER, Soup.bands(4.0))
	for lump in 16:
		var where := bin + Vector3(rng.randf_range(-1.2, 1.2), 0.0, rng.randf_range(-0.9, 0.8))
		var tall := 0.9 - where.length_squared() * 0.02 - absf(where.x - bin.x) * 0.3
		things.box(at * (where + Vector3(0.0, maxf(0.15, tall) * 0.5, 0.0)), at.basis.x.rotated(Vector3.UP, rng.randf() * 3.0) * 0.8, Vector3(0, maxf(0.15, tall), 0), at.basis.z.rotated(Vector3.UP, rng.randf() * 3.0) * 0.7, Color(0.035, 0.033, 0.035))
	# Bar iron on a rack, a water trough, and a cart wheel waiting for its tyre.
	var rack := Vector3(lerpf(yard_from, yard_to, 0.3), 0.0, -deep * 0.5 + 1.0)
	for leg: float in [-1.2, 1.2]:
		things.box(at * (rack + Vector3(leg, 0.5, 0.0)), at.basis.x * 0.12, Vector3(0, 1.0, 0), at.basis.z * 0.7, TIMBER)
	for bar in 9:
		things.box(at * (rack + Vector3(rng.randf_range(-0.15, 0.15), 1.03 + (bar / 5) * 0.05, -0.28 + (bar % 5) * 0.14)), at.basis.x * rng.randf_range(2.6, 3.3), Vector3(0, 0.04, 0), at.basis.z * 0.05, IRON)
	var trough := Vector3(lerpf(yard_from, yard_to, 0.55), 0.0, 0.3)
	things.box(at * (trough + Vector3(0.0, 0.3, 0.0)), at.basis.x * 2.0, Vector3(0, 0.6, 0), at.basis.z * 0.7, Color(0.5, 0.48, 0.44))
	things.box(at * (trough + Vector3(0.0, 0.58, 0.0)), at.basis.x * 1.7, Vector3(0, 0.06, 0), at.basis.z * 0.45, WATER)
	var wheel := at * Vector3(yard_from + 0.5, 0.75, -deep * 0.5 + 2.6)
	things.cyl(wheel, Vector3(0, 1.5, 0), at.basis.x * 0.12, at.basis.z * 1.5, SAWN, Soup.bands(12.0))
	things.cyl(wheel + at.basis.x * 0.02, Vector3(0, 0.3, 0), at.basis.x * 0.2, at.basis.z * 0.3, TIMBER)


## The forge where the kit is not there: stone walls on three sides, two
## posts in front, a tiled roof, and inside it the hearth with its hood and
## chimney, the bellows, the anvil on its block, a quench tub and a rack of
## tools. Its measures are the kit forge's, so the two are solid alike.
func _drawn_forge(holder: Node3D, forge: Transform3D) -> void:
	var st := _begin()
	var here := Transform3D()
	_block(st, here, Vector3(0.0, 0.0, -4.2), Vector3(6.0, 3.0, -3.8))
	for x: float in [0.0, 5.6]:
		_block(st, here, Vector3(x, 0.0, -4.0), Vector3(x + 0.4, 3.0, 0.0))
	for x: float in [2.0, 4.0]:
		_block(st, here, Vector3(x - 0.1, 0.0, -0.2), Vector3(x + 0.1, 3.0, 0.0))
	_block(st, here, Vector3(0.0, 2.75, -0.25), Vector3(6.0, 3.0, 0.0))
	for x: float in [0.0, 5.6]:
		Ramparts._tri(st, Vector3(x + 0.2, 3.0, -4.2), Vector3(x + 0.2, 3.0, 0.0), Vector3(x + 0.2, 5.2, -2.1), Vector3.RIGHT * (1.0 if x > 1.0 else -1.0))
		Ramparts._tri(st, Vector3(x + 0.2, 3.0, -4.2), Vector3(x + 0.2, 3.0, 0.0), Vector3(x + 0.2, 5.2, -2.1), Vector3.RIGHT * (-1.0 if x > 1.0 else 1.0))
	# The hearth, its hood and the chimney up through the roof.
	_block(st, here, Vector3(0.4, 0.0, -3.8), Vector3(2.0, 0.95, -2.7))
	_block(st, here, Vector3(0.4, 2.0, -3.8), Vector3(2.0, 3.0, -2.9))
	_block(st, here, Vector3(0.75, 3.0, -3.7), Vector3(1.65, 6.6, -2.8))
	var walls := MeshInstance3D.new()
	walls.mesh = st.commit()
	walls.material_override = _grey
	walls.add_to_group("no_collision")
	holder.add_child(walls)
	var roof := _begin()
	for hand: float in [-1.0, 1.0]:
		var eave_z := -2.1 + hand * 2.6
		Ramparts._quad(roof, Vector3(-0.5, 5.3, -2.1), Vector3(6.5, 5.3, -2.1), Vector3(6.5, 2.75, eave_z), Vector3(-0.5, 2.75, eave_z), Vector3(0.0, 1.0, hand))
		Ramparts._quad(roof, Vector3(-0.5, 5.27, -2.1), Vector3(6.5, 5.27, -2.1), Vector3(6.5, 2.72, eave_z), Vector3(-0.5, 2.72, eave_z), Vector3(0.0, -1.0, -hand))
	var tiles := MeshInstance3D.new()
	tiles.mesh = roof.commit()
	tiles.material_override = _tiles
	tiles.add_to_group("no_collision")
	holder.add_child(tiles)
	var x := forge.basis.x
	var z := forge.basis.z
	# Bellows: a wedge of leather between two boards, its nose to the fire.
	things.box(forge * Vector3(3.1, 1.1, -3.3), x * 1.6, Vector3(0, 0.5, 0), z * 0.8, Color(0.28, 0.17, 0.10))
	things.box(forge * Vector3(3.1, 1.38, -3.3), x * 1.7, Vector3(0, 0.06, 0), z * 0.9, TIMBER)
	things.box(forge * Vector3(3.1, 0.82, -3.3), x * 1.7, Vector3(0, 0.06, 0), z * 0.9, TIMBER)
	things.box(forge * Vector3(3.1, 0.4, -3.3), x * 0.12, Vector3(0, 0.8, 0), z * 0.7, TIMBER)
	# The anvil on a block of oak.
	things.cyl(forge * Vector3(1.75, 0.28, -1.55), x * 0.55, Vector3(0, 0.56, 0), z * 0.55, TIMBER)
	things.box(forge * Vector3(1.75, 0.66, -1.55), x * 0.5, Vector3(0, 0.2, 0), z * 0.22, IRON)
	things.box(forge * Vector3(1.85, 0.82, -1.55), x * 0.8, Vector3(0, 0.13, 0), z * 0.2, IRON)
	# The quench tub and the tools.
	things.cyl(forge * Vector3(2.55, 0.25, -2.25), x * 0.62, Vector3(0, 0.5, 0), z * 0.62, TIMBER, Soup.bands(3.0))
	things.cyl(forge * Vector3(2.55, 0.48, -2.25), x * 0.52, Vector3(0, 0.04, 0), z * 0.52, WATER)
	things.box(forge * Vector3(0.48, 1.3, -1.7), x * 0.06, Vector3(0, 0.08, 0), z * 1.6, TIMBER)
	for tool in 6:
		things.box(forge * Vector3(0.5, 1.0, -2.35 + tool * 0.26), x * 0.04, Vector3(0, 0.6 + (tool % 3) * 0.1, 0), z * 0.04, IRON)


# --- Sewers and street drains ------------------------------------------------

## Light for a place the sun does not reach: a lamp's glow that really
## lights what is round it. No shadows, and not drawn from far off.
func _light(at: Vector3, reach: float, strength := 1.6) -> void:
	var lamp := OmniLight3D.new()
	lamp.position = at
	lamp.omni_range = reach
	lamp.light_energy = strength
	lamp.light_color = LAMP
	lamp.shadow_enabled = false
	lamp.distance_fade_enabled = true
	lamp.distance_fade_begin = 140.0
	lamp.distance_fade_length = 40.0
	root.add_child(lamp)


## A barred inlet in the paving: a stone kerb and steel bars. `open` if
## there is a real shaft under it (then nothing dark is laid beneath).
func _inlet(p: Vector3, wide: float, open: bool) -> void:
	var out := Vector3(p.x, 0.0, p.z).normalized()
	var along := Vector3.UP.cross(out)
	if not open:
		grates.box(p + Vector3.UP * 0.02, along * wide, Vector3(0, 0.03, 0), out * wide, DARK)
	for hand: float in [-1.0, 1.0]:
		grates.box(p + out * hand * (wide * 0.5 + 0.1) + Vector3.UP * 0.03, along * (wide + 0.4), Vector3(0, 0.08, 0), out * 0.2, Color(0.55, 0.54, 0.51))
		grates.box(p + along * hand * (wide * 0.5 + 0.1) + Vector3.UP * 0.03, along * 0.2, Vector3(0, 0.08, 0), out * wide, Color(0.55, 0.54, 0.51))
	var bars := maxi(4, roundi(wide / 0.17))
	for bar in bars:
		grates.box(p + along * (bar + 0.5 - bars * 0.5) * (wide / bars) + Vector3.UP * 0.035, along * 0.05, Vector3(0, 0.05, 0), out * wide, STEEL)
	for cross: float in [-0.3, 0.3]:
		grates.box(p + out * cross * wide + Vector3.UP * 0.03, along * wide, Vector3(0, 0.04, 0), out * 0.05, STEEL)


## Tier 1 has no covered sewer: an open groove down its main street, cut in
## the model, 0.2 m deep at the main gate and falling both ways round to the
## west. Here it gets the water that runs along its bed, and its cover.
func _groove(work: Dictionary) -> void:
	var radius: float = work["radius"]
	var count := roundi(TAU * radius / 4.0)
	for n in count:
		var a := 360.0 * n / count - 180.0
		var b := 360.0 * (n + 1) / count - 180.0
		var bed_a := -float(work["deep"]) - float(work["fall"]) * radius * deg_to_rad(absf(a)) + 0.05
		var bed_b := -float(work["deep"]) - float(work["fall"]) * radius * deg_to_rad(absf(b)) + 0.05
		var from := Ramparts._p(a, radius, bed_a)
		var to := Ramparts._p(b, radius, bed_b)
		var run := to - from
		var across := Vector3(run.x, 0.0, run.z).normalized().cross(Vector3.UP)
		grates.box((from + to) * 0.5, run * 1.02, run.normalized().cross(across) * 0.06, across * (float(work["wide"]) - 0.06), WATER)
	# Its cover: stone tiles a metre long laid over it all the way, each
	# with three holes to let the street's water through. Solid: nothing
	# falls in. Under the saddle it is roofed by the rock and has none.
	var tiles := roundi(TAU * radius)
	var half_wide: float = float(work["wide"]) * 0.5 + 0.2
	var covers := {}
	for n in tiles:
		var a := 360.0 * (n + 0.04) / tiles - 180.0
		var b := 360.0 * (n + 0.96) / tiles - 180.0
		var mid := (a + b) * 0.5
		if absf(mid) > 173.5:
			continue
		var sector := floori((mid + 180.0) / 15.0)
		if not covers.has(sector):
			covers[sector] = _begin()
		Ramparts._solid(covers[sector], [Ramparts._p(a, radius - half_wide, -0.02), Ramparts._p(a, radius + half_wide, -0.02), Ramparts._p(b, radius + half_wide, -0.02), Ramparts._p(b, radius - half_wide, -0.02)],
				[Ramparts._p(a, radius - half_wide, 0.06), Ramparts._p(a, radius + half_wide, 0.06), Ramparts._p(b, radius + half_wide, 0.06), Ramparts._p(b, radius - half_wide, 0.06)])
		var out := Ramparts._p(mid, 1.0, 0.0)
		var along := Vector3.UP.cross(out)
		for hole in 3:
			grates.cyl(Ramparts._p(mid, radius, 0.062) + along * (hole - 1) * 0.3, along * 0.13, Vector3(0, 0.01, 0), out * 0.32, DARK)
	for sector: int in covers:
		_add(covers[sector], "T1-GROOVE_tiles_%d" % sector, _grey, true)


## The sewer itself is cut in the model's rock (see the generator): a ring
## under the street that falls 1 in 100 both ways from its high point to its
## low point, then a chute down to the sewer below. Here it gets the water
## that runs along it, a lamp every 30 degrees, and the steel bars over each
## inlet in the street above.
func _sewer(work: Dictionary) -> void:
	var radius: float = work["radius"]
	var top: float = work["top"]
	var high_at: float = work["high_at"]
	var floor_at := func(bearing: float) -> float:
		var off := absf(wrapf(bearing - high_at, -180.0, 180.0))
		return top - float(work["depth"]) - float(work["fall"]) * radius * deg_to_rad(off)
	var count := maxi(24, roundi(TAU * radius / 5.0))
	for n in count:
		var a := 360.0 * n / count
		var b := 360.0 * (n + 1) / count
		var from := Ramparts._p(a, radius, float(floor_at.call(a)) + 0.04)
		var to := Ramparts._p(b, radius, float(floor_at.call(b)) + 0.04)
		var run := to - from
		var across := Vector3(run.x, 0.0, run.z).normalized().cross(Vector3.UP)
		grates.box((from + to) * 0.5, run * 1.02, run.normalized().cross(across) * 0.06, across * 0.9, WATER)
	for n in 12:
		var bearing := 15.0 + 30.0 * n
		var on_wall := Ramparts._p(bearing, radius + float(work["wide"]) * 0.5 - 0.12, float(floor_at.call(bearing)) + 2.3)
		var out := Ramparts._p(bearing, 1.0, 0.0)
		grates.box(on_wall, Vector3.UP.cross(out) * 0.26, Vector3(0, 0.34, 0), out * 0.2, LAMP, Soup.lamp(1.0))
		_light(on_wall - out * 0.5, 14.0)
	for bearing: float in work["inlets"]:
		_inlet(Ramparts._p(bearing, radius, top), 1.4, true)
	if work["link_turn"] != null:
		var low_at: float = work["low_at"]
		var points := [Ramparts._p(low_at, radius, float(floor_at.call(low_at)) + 0.04),
				Ramparts._p(low_at, float(work["link_turn"]), float(work["link_turn_floor"]) + 0.04),
				Ramparts._p(low_at, float(work["link_to_radius"]), float(work["link_to_floor"]) + 0.04)]
		var across := Vector3.UP.cross(Ramparts._p(low_at, 1.0, 0.0))
		for k in 2:
			var a: Vector3 = points[k]
			var b: Vector3 = points[k + 1]
			var run := b - a
			if run.length() < 0.1:
				continue
			grates.box((a + b) * 0.5, run, run.normalized().cross(across) * 0.06, across * 0.9, WATER)


## From tier 2's low point the main runs west inside the saddle to the
## cavern: its water, the fall from its mouth, and the pool it ends in.
func _sewer_main(work: Dictionary) -> void:
	var from := Vector3(-float(work["from_radius"]), float(work["from_floor"]) + 0.04, 0.0)
	var bend := Vector3(-float(work["to_radius"]), float(work["to_floor"]) + 0.04, 0.0)
	var to := Vector3(-float(work["end_radius"]), float(work["end_floor"]) + 0.04, 0.0)
	var pieces := 12
	for k in pieces:
		var a := from.lerp(bend, float(k) / pieces)
		var b := from.lerp(bend, float(k + 1) / pieces)
		things.box((a + b) * 0.5, b - a, Vector3(0, 0.06, 0), Vector3(0, 0, 0.9), WATER)
	things.box((bend + to) * 0.5, to - bend, (to - bend).normalized().cross(Vector3.BACK) * 0.06, Vector3(0, 0, 0.9), WATER)
	var pool: float = float(work["cavern_floor"]) + 1.0
	var long: float = float(work["cavern_to"]) - float(work["cavern_from"])
	var middle := Vector3(-(float(work["cavern_to"]) + float(work["cavern_from"])) * 0.5, pool, 0.0)
	things.box(middle, Vector3(long + 20.0, 0, 0), Vector3(0, 0.1, 0), Vector3(0, 0, 60.0), Color(0.035, 0.05, 0.04))
	# The fall from the main's mouth down to the pool.
	things.box(to + Vector3(-0.3, (pool - to.y) * 0.5, 0.0), Vector3(0.25, 0, 0), Vector3(0, to.y - pool, 0), Vector3(0, 0, 1.2), Color(0.16, 0.2, 0.17))
	for k in 6:
		var at := Vector3(-lerpf(float(work["cavern_from"]) + 20.0, float(work["cavern_to"]) - 20.0, k / 5.0), pool + 9.0, 21.0 if k % 2 == 0 else -21.0)
		things.box(at, Vector3(0.4, 0, 0), Vector3(0, 0.5, 0), Vector3(0, 0, 0.4), LAMP, Soup.lamp(1.0))
		_light(at - Vector3(0.0, 0.0, signf(at.z) * 2.0), 45.0, 2.6)
	for k in 5:
		_light(from.lerp(bend, (k + 0.5) / 5.0) + Vector3.UP * 2.4, 14.0)
	# The cavern lies under the plain, and the plain casts no shadow: a
	# sheet just under the ground, never seen, keeps the sun out of it (and
	# out of the main) whatever the hour.
	var lid := MeshInstance3D.new()
	var sheet := BoxMesh.new()
	sheet.size = Vector3(1500.0, 0.2, 1500.0)
	lid.mesh = sheet
	lid.position = Vector3(middle.x, -0.8, 0.0)
	lid.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	lid.add_to_group("no_collision")
	root.add_child(lid)
