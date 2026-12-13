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
## - the two storm drain outfalls at the foot of the outer wall, each with
##   its ditch out on to the plain;
## - a foot stair up the cliff from each tier to the next, away from the
##   road, ending at a postern door;
## - the goods hoist beside the keel: a timber tower with a treadwheel.
##
## Bridges, stairs, well kerbs and the hoist's posts are solid. The rest is
## drawn only.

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

var map: Node3D
var houses: RefCounted
var root: Node3D
var things: Soup
var built := {}
var _white: ShaderMaterial
var _grey: ShaderMaterial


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
	_grey = map.call("_stone_mat", GREY, Color(0.44, 0.42, 0.38), Vector2(1.6, 0.8), 1.4)
	for work: Dictionary in works:
		var id: String = work["id"]
		var done := true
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
		elif id.begins_with("DRAIN-"):
			_drain(work)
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
	things.commit(root, "Small_things", houses.get("prop_mat"))
	print("citadel: %d of %d planned works built" % [built.size(), works.size()])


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
	_add(roof, String(work["id"]) + "_roof", map.get("_roof_mat"), true)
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
	_add(roof, "W-RISER_roof", map.get("_roof_mat"), true)
	_door(at * Vector3(0.0, 0.0, 1.6), at.basis.z, 1.1, 2.0)
	# The valve's wheel beside the door.
	things.cyl(at * Vector3(1.2, 1.1, 1.72), at.basis.x * 0.7, at.basis.z * 0.08, Vector3(0, 0.7, 0), IRON)


# --- Drains ------------------------------------------------------------------

## Where the city's street drains leave under the outer wall: a barred arch
## at the wall's foot and a stone-lined ditch out across the open ground.
func _drain(work: Dictionary) -> void:
	var at := _v(work["pos"])
	# The plan puts them due north and south, where a tower now stands: they
	# come out half way to the next tower.
	var out := Vector3(at.x, 0.0, at.z).normalized().rotated(Vector3.UP, deg_to_rad(7.5))
	var side := Vector3.UP.cross(out)
	var face := out * (TIER_RADIUS[0] + 0.02)
	var ground: float = houses.call("ground_at", face.x + out.x * 2.0, face.z + out.z * 2.0, 3.0)
	if ground == -INF:
		ground = 0.0
	_water_gate(face + Vector3.UP * ground, out, 2.6, 2.4, Color(0.30, 0.30, 0.32))
	var long := 90.0
	var pieces := 30
	for k in pieces:
		var a := out * (TIER_RADIUS[0] + 0.3 + long * k / pieces)
		var b := out * (TIER_RADIUS[0] + 0.3 + long * (k + 1) / pieces)
		var ya: float = maxf(houses.call("ground_at", a.x, a.z, 3.0), -5.0)
		var yb: float = maxf(houses.call("ground_at", b.x, b.z, 3.0), -5.0)
		var mid := (a + b) * 0.5 + Vector3.UP * (ya + yb) * 0.5
		var run := (b - a) + Vector3.UP * (yb - ya)
		things.box(mid + Vector3.UP * 0.05, run, Vector3(0, 0.06, 0), side * 1.7, Color(0.03, 0.045, 0.05))
		for hand: float in [-1.0, 1.0]:
			things.box(mid + side * hand * 1.1 + Vector3.UP * 0.17, run, Vector3(0, 0.34, 0), side * 0.45, Color(0.40, 0.39, 0.37))


# --- Foot stairs -------------------------------------------------------------

## A stair up the cliff from one tier to the next: 2.2 m wide against the
## rock, climbing 35.56 m along 44 m of it, with a parapet on the open side
## and a postern door at the top. Solid, so the drone can follow it up.
func _stair(work: Dictionary) -> void:
	var tier: int = work["tier"]
	var cliff := TIER_RADIUS[tier]
	var low := (tier - 1) * STEP
	var foot := _v(work["pos"])
	var bearing := atan2(-foot.z, foot.x)
	var steps := 178
	var rise := STEP / steps
	var run := 44.0
	var landing := 3.0
	var inner := cliff + 0.1
	var outer := cliff + 2.6
	var half := (run + landing) * 0.5 / cliff
	var at := func(angle: float, radius: float, y: float) -> Vector3:
		return Vector3(radius * cos(angle), y, -radius * sin(angle))
	var st := _begin()
	var from := bearing - half
	var per_step := run / steps / cliff
	for k in steps:
		var a := from + per_step * k
		var b := a + per_step
		var y := low + rise * (k + 1)
		# The lowest steps stand on the ground; the rest are a slab carried
		# on corbels, with air under it.
		var under := maxf(low - 0.3, y - 1.1)
		Ramparts._solid(st, [at.call(a, inner, under), at.call(a, outer - 0.3, under), at.call(b, outer - 0.3, under), at.call(b, inner, under)],
				[at.call(a, inner, y), at.call(a, outer - 0.3, y), at.call(b, outer - 0.3, y), at.call(b, inner, y)])
		if k % 12 == 6 and y - 1.1 > low + 1.0:
			# A corbel: a wedge of stone out of the cliff under the slab.
			var deep := minf(3.2, y - 1.1 - low)
			Ramparts._solid(st, [at.call(a, inner, y - 1.1 - deep), at.call(a, inner + 0.3, y - 1.1 - deep), at.call(b + per_step, inner + 0.3, y - 1.1 - deep), at.call(b + per_step, inner, y - 1.1 - deep)],
					[at.call(a, inner, y - 1.1), at.call(a, outer, y - 1.1), at.call(b + per_step, outer, y - 1.1), at.call(b + per_step, inner, y - 1.1)])
	var top_a := from + per_step * steps
	var top_b := top_a + landing / cliff
	var high := low + STEP
	Ramparts._solid(st, [at.call(top_a, inner, high - 4.0), at.call(top_a, inner + 0.3, high - 4.0), at.call(top_b, inner + 0.3, high - 4.0), at.call(top_b, inner, high - 4.0)],
			[at.call(top_a, inner, high), at.call(top_a, outer, high), at.call(top_b, outer, high), at.call(top_b, inner, high)])
	# The parapet on the open side, and across the end of the landing.
	var pieces := 22
	for k in pieces:
		var a := from + per_step * steps * k / pieces
		var b := from + per_step * steps * (k + 1) / pieces
		var ya := low + STEP * k / pieces
		var yb := low + STEP * (k + 1) / pieces
		var under := maxf(low - 0.3, ya - 1.1)
		Ramparts._solid(st, [at.call(a, outer - 0.3, under), at.call(a, outer, under), at.call(b, outer, maxf(low - 0.3, yb - 1.1)), at.call(b, outer - 0.3, maxf(low - 0.3, yb - 1.1))],
				[at.call(a, outer - 0.3, ya + 1.2), at.call(a, outer, ya + 1.2), at.call(b, outer, yb + 1.2), at.call(b, outer - 0.3, yb + 1.2)])
	Ramparts._solid(st, [at.call(top_a, outer - 0.3, high), at.call(top_a, outer, high), at.call(top_b, outer, high), at.call(top_b, outer - 0.3, high)],
			[at.call(top_a, outer - 0.3, high + 1.1), at.call(top_a, outer, high + 1.1), at.call(top_b, outer, high + 1.1), at.call(top_b, outer - 0.3, high + 1.1)])
	Ramparts._solid(st, [at.call(top_b - 0.3 / cliff, inner, high), at.call(top_b - 0.3 / cliff, outer, high), at.call(top_b, outer, high), at.call(top_b, inner, high)],
			[at.call(top_b - 0.3 / cliff, inner, high + 1.1), at.call(top_b - 0.3 / cliff, outer, high + 1.1), at.call(top_b, outer, high + 1.1), at.call(top_b, inner, high + 1.1)])
	_add(st, work["id"], _white, true)
	# The postern, in the wall of the tier above.
	var door_at := (top_a + top_b) * 0.5
	var out: Vector3 = at.call(door_at, 1.0, 0.0)
	_door(at.call(door_at, cliff + 0.02, high), out, 1.1, 2.1)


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
