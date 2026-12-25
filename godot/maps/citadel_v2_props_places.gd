extends "res://maps/citadel_v2_woodwork.gd"
## Where Citadel v2's scenery props stand: worked out from v2 as it stands
## by tools/build_citadel_v2_props.gd and kept as a list
## (maps/citadel_v2/props/places.res) that maps/citadel_v2_props.gd makes the
## props from as the map loads.
##
## It is the woodwork's builder (citadel_v2_woodwork.gd) used for what it
## knows of the city, not for its pieces: what is solid (`space`: "is this
## free?", "where is the ground?"), what small things stand about already
## (kit props, street clutter, the woodwork itself, a step before every
## door) and where the stored race tracks run (`_in_course`, `_room`).
## Every family has its own function here and its own random numbers, so
## that changing one family's rule leaves the others where they were.
##
## A place is an Array: its kind first, then what citadel_v2_props.gd needs
## to make it (a frame, sizes, a seed). Frames stand on what is really
## there: found by dropping onto the colliders, never taken from the plan
## alone.

const Land := preload("res://maps/citadel_land.gd")
const NightWindows := preload("res://maps/night_windows.gd")
const WORKS_FILE := "res://maps/citadel/land/works.json"

## family -> [place, ...]
var places := {}
var _family := ""
var _kit_houses := {}
var _models := {}


## Find every family's places (or only those named) in the v2 scene
## `the_map` (in the tree, its own script off), `drone` holding everything
## solid in it.
func find(the_map: Node3D, drone: Object, only := PackedStringArray()) -> Dictionary:
	map = the_map
	space = drone
	_index_props()
	_index_woodwork()
	_index_courses()
	_index_lines()
	_index_houses()
	_index_models()
	var order := {
		"siege": _siege, "fire": _fire, "flags": _flags, "works": _works, "street": _street, "laundry": _laundry,
		"smoke": _smoke, "birds": _birds, "mills": _mills, "fields": _fields, "boats": _boats,
	}
	for family: String in order:
		if not only.is_empty() and not family in only:
			continue
		_family = family
		places[family] = []
		rng.seed = hash("props " + family)
		(order[family] as Callable).call()
	return places


func _add(entry: Array) -> void:
	(places[_family] as Array).append(entry)


# --- What there is ---------------------------------------------------------------

## The woodwork's own things take room too: its kit pieces and every box
## and cylinder it draws.
func _index_woodwork() -> void:
	var woodwork := map.get_node_or_null("Dressing/Woodwork")
	if woodwork == null:
		return
	for node in woodwork.find_children("*", "MultiMeshInstance3D", true, false):
		var mmi := node as MultiMeshInstance3D
		if mmi.multimesh == null or mmi.multimesh.mesh == null:
			continue
		var box := mmi.multimesh.mesh.get_aabb()
		var xf := mmi.global_transform
		for each in _instances(mmi.multimesh):
			_take(xf * each * box)


## The kit houses' pieces by name ("VK:Chimney", "GK:Wall_House_Door"):
## name -> [[world transform, ...], the piece's box].
func _index_houses() -> void:
	var houses := map.get_node_or_null("Dressing/Kit_houses")
	if houses == null:
		return
	for node in houses.get_children():
		var mmi := node as MultiMeshInstance3D
		if mmi == null or mmi.multimesh == null or mmi.multimesh.mesh == null:
			continue
		var file := mmi.multimesh.mesh.resource_path.get_file()
		var at := file.find("_ArrayMesh_")
		if at < 0:
			continue
		var key := file.left(at).replace(VILLAGE, "VK:").replace(GOTHIC, "GK:")
		if not _kit_houses.has(key):
			_kit_houses[key] = [[], mmi.multimesh.mesh.get_aabb(), mmi.multimesh.mesh]
		var xf := mmi.global_transform
		var list: Array = _kit_houses[key][0]
		for each in _instances(mmi.multimesh):
			list.append(xf * each)


## The model's named places ("T1-MARKET", "T6-CISTERN"): the name before
## " - " -> the mesh's box in the world.
func _index_models() -> void:
	for node in map.get_node("Model").find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		var key := String(mi.name).get_slice(" - ", 0)
		_models[key] = mi.global_transform * mi.mesh.get_aabb()


## The racing lines shipped with the game (racing_lines.res: the fastest
## way round every track for every craft), by 2 m cubes: they swing wider
## than the straight way from gate to gate that `_in_course` keeps clear,
## so nothing is put within reach of one either.
const LINE_CELL := 2.0
const LINE_ROOM := 2.0
var _lines := {}


func _index_lines() -> void:
	var RacingLine: GDScript = load("res://racing_line.gd")
	if not ResourceLoader.exists(RacingLine.SHIPPED):
		return
	var lines: Dictionary = (load(RacingLine.SHIPPED) as Resource).get_meta("lines", {})
	for key: String in lines:
		var points: PackedVector4Array = RacingLine.decode(lines[key])[0]
		for i in points.size():
			var a := Vector3(points[i - 1].x, points[i - 1].y, points[i - 1].z)
			var b := Vector3(points[i].x, points[i].y, points[i].z)
			var n := maxi(1, ceili(a.distance_to(b) / LINE_CELL))
			for k in n:
				var q := a.lerp(b, float(k) / n)
				_lines[Vector3i(floori(q.x / LINE_CELL), floori(q.y / LINE_CELL), floori(q.z / LINE_CELL))] = true


## As the woodwork's (the stored tracks' gates and the ways between them),
## and the shipped racing lines.
func _in_course(p: Vector3, reach: float, tall: float) -> bool:
	if super(p, reach, tall):
		return true
	var r := reach + LINE_ROOM
	for cy in range(floori((p.y - LINE_ROOM) / LINE_CELL), floori((p.y + tall + LINE_ROOM) / LINE_CELL) + 1):
		for cz in range(floori((p.z - r) / LINE_CELL), floori((p.z + r) / LINE_CELL) + 1):
			for cx in range(floori((p.x - r) / LINE_CELL), floori((p.x + r) / LINE_CELL) + 1):
				if _lines.has(Vector3i(cx, cy, cz)):
					return true
	return false


## As the woodwork's, but a kerb is not in the way: what stands less than
## 0.2 m over the floor at `p` (the pavement along the house fronts, 0.13 m)
## can be stood on (`_kerb`).
func _is_taken(p: Vector3, tall: float) -> bool:
	for span: Vector2 in _taken.get(Vector2i(floori(p.x / CELL), floori(p.z / CELL)), []):
		if span.x < p.y + tall and span.y > p.y + 0.2:
			return true
	return false


## How high the kerb or pavement at `p` stands over the floor there (0:
## none).
func _kerb(p: Vector3) -> float:
	var top := 0.0
	for span: Vector2 in _taken.get(Vector2i(floori(p.x / CELL), floori(p.z / CELL)), []):
		if span.x < p.y + 0.1 and span.y <= p.y + 0.2:
			top = maxf(top, span.y - p.y)
	return top


func _pieces(key: String) -> Array:
	return _kit_houses.get(key, [[], AABB()])[0]


func _piece_box(key: String) -> AABB:
	return _kit_houses.get(key, [[], AABB()])[1]


## The first solid thing below `p`, within `reach`: its height, or NAN.
func _top(p: Vector3, reach: float) -> float:
	var drop: float = space.drop_below(p, reach)
	return p.y - drop if drop >= 0.0 else NAN


## A number from 0 to 1 that depends only on where `p` is (to 0.1 m).
static func _unit_at(p: Vector3, salt := 0) -> float:
	return NightWindows._unit(NightWindows._hash(roundi(p.x * 10.0) + salt * 7919, roundi(p.y * 10.0), roundi(p.z * 10.0)))


## Says what the colliders give at some known places (`--probe`).
func probe() -> void:
	for t: Array in _tower_list().slice(0, 3):
		var c: Vector3 = t[0]
		print("probe: tower at %s radius %.1f floors %s apex %.2f" % [c, t[2], t[3], _top(c + Vector3.UP * 150.0, 150.0)])
	for b: float in [7.5, 20.0, 5.0]:
		var line := "probe: walk at %.1f deg:" % b
		for r: float in [459.5, 460.2, 461.0, 465.0, 469.0, 470.3, 470.9, 471.5]:
			line += " r%.1f=%.2f" % [r, _top(Ramparts._p(b, r, 34.0), 12.0)]
		print(line)
	var line := "probe: barbican top along x at z=0/4/8.5:"
	for x: float in [472.0, 480.0, 490.0, 500.0, 510.0, 518.0, 522.0, 526.0]:
		line += " x%.0f=%.2f/%.2f/%.2f" % [x, _top(Vector3(x, 45.0, 0.0), 30.0), _top(Vector3(x, 45.0, 4.0), 30.0), _top(Vector3(x, 45.0, 8.5), 30.0)]
	print(line)
	print("probe: T7 tower top %.2f, box %s" % [_top(Vector3(-15.0, 400.0, 0.0), 300.0), _models.get("T7-TOWER")])
	for node in map.find_children("Spawn*", "Node3D", true, false):
		print("probe: %s at %s" % [node.name, (node as Node3D).global_transform.origin])
	for key: String in ["VK:Chimney", "GK:Chimney_Stack", "VK:Wall_Stone_Door", "GK:Spire_Cone"]:
		var list := _pieces(key)
		if list.is_empty():
			continue
		var xf: Transform3D = list[0]
		print("probe: %s x%d first at %s y-axis %s z-axis %s box %s" % [key, list.size(), xf.origin, xf.basis.y, xf.basis.z, _piece_box(key)])
	# How far before a door piece's own plane the wall is solid.
	for xf: Transform3D in _pieces("VK:Wall_Stone_Door").slice(0, 4) + _pieces("GK:Wall_House_Door").slice(0, 2):
		var out := xf.basis.z.normalized()
		var at := xf * Vector3(0.3, 1.5, 0.0)
		var d := 1.0
		while d > -0.6 and space.space_is_free(at + out * d, 0.05):
			d -= 0.02
		print("probe: door at %s: solid from %.2f m before its plane, ground %.2f under its foot" % [xf.origin, d, _top(xf * Vector3(1.0, 1.0, 0.8), 3.0)])
	for key: String in ["VK:Wall_Stone_Window", "VK:Wall_Timber_Window", "VK:Wall_Plank_Window", "GK:Wall_House_Window", "VK:Wall_Stone_Door", "GK:Wall_House_Door", "VK:Wall_Stone", "GK:Wall_Lancet"]:
		if not _kit_houses.has(key):
			continue
		var mesh: Mesh = _kit_houses[key][2]
		for s in mesh.get_surface_count():
			var verts: PackedVector3Array = mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
			var box := AABB(verts[0], Vector3.ZERO)
			for v in verts:
				box = box.expand(v)
			var m := mesh.surface_get_material(s)
			print("probe: %s surface %d %s: %s" % [key, s, m.resource_name if m else "-", box])
	var file := FileAccess.get_file_as_string(WORKS_FILE)
	for work: Dictionary in JSON.parse_string(file):
		if work.get("kind") in ["smithy", "storage", "stair", "water"]:
			print("probe: work %s" % [JSON.stringify(work).left(200)])


# --- The outer wall ----------------------------------------------------------------

## The wall-walk: its floor (m), and how far from the city's middle a thing
## may stand on it (inside the low parapet towards the city, inside the
## merlons towards the field), the outer face of the merlons.
const WALK_Y := Ramparts.WALK
const WALK_IN := 460.9
const WALK_OUT := 470.2
const WALK_FACE := Ramparts.R + Ramparts.PROUD
## No prop stands nearer a place where craft start than this, m.
const SPAWN_ROOM := 14.0

var _spawns: Array[Vector3] = []
var _roads := {}


## A frame on the wall-walk at `bearing` (degrees from east, north
## positive), `radius` from the middle: Z out to the field, or in.
func _walk_frame(bearing: float, radius: float, outward := true) -> Transform3D:
	var out := Ramparts._p(bearing, 1.0, 0.0)
	return _facing(Ramparts._p(bearing, radius, WALK_Y), out if outward else -out)


## The bearings of the round towers of the outer wall (not the gate's).
static func _tower_bearings() -> Array[float]:
	var out: Array[float] = []
	var bearing := Ramparts.SECTOR
	while bearing < 170.0:
		out.append(bearing)
		out.append(-bearing)
		bearing += Ramparts.SECTOR
	return out


## The middle of the gap between two merlons nearest `bearing`, or NAN:
## where the parapet's top is low.
func _crenel(bearing: float) -> float:
	var best := NAN
	var from := NAN
	var b := bearing - 0.7
	while b < bearing + 0.7:
		var top := _top(Ramparts._p(b, WALK_FACE - 0.2, WALK_Y + 6.0), 6.0)
		var low := not is_nan(top) and top < WALK_Y + 1.7
		if low and is_nan(from):
			from = b
		elif not low and not is_nan(from):
			var mid := (from + b - 0.02) * 0.5
			if b - from > 0.12 and (is_nan(best) or absf(mid - bearing) < absf(best - bearing)):
				best = mid
			from = NAN
		b += 0.02
	return best


## As `_room`, for a place at a wall's foot: it need not be open to the
## sky (eaves, jetties and machicolations hang over it), only level,
## empty up to `tall`, and off the tracks.
func _room_below(at: Transform3D, area: Rect2, tall: float) -> bool:
	var y := at.origin.y
	if _in_course(at * Vector3(area.get_center().x, 0.0, area.get_center().y), area.size.length() * 0.5, tall):
		return false
	var nx := maxi(1, ceili(area.size.x / 0.5))
	var nz := maxi(1, ceili(area.size.y / 0.5))
	for i in nx + 1:
		for j in nz + 1:
			var p := at * Vector3(area.position.x + area.size.x * i / nx, 0.0, area.position.y + area.size.y * j / nz)
			var g := _ground(p)
			if is_nan(g) or absf(g - y) > 0.12 or _is_taken(Vector3(p.x, y, p.z), tall):
				return false
	# Nothing solid in it: balls up through it, kept just inside its edges.
	var inner := area.grow(-minf(0.3, minf(area.size.x, area.size.y) * 0.45))
	var mx := maxi(1, ceili(inner.size.x / 0.6))
	var mz := maxi(1, ceili(inner.size.y / 0.6))
	var ball := minf(0.32, minf(area.size.x, area.size.y) * 0.45)
	for i in mx + 1:
		for j in mz + 1:
			var local := Vector3(inner.position.x + inner.size.x * i / mx, 0.0, inner.position.y + inner.size.y * j / mz)
			var h := ball + 0.13
			while h < tall:
				if not space.space_is_free(at * (local + Vector3.UP * h), ball):
					return false
				h += 0.6
	return true


## Put `kind` in the frame `at` if there is room for it over `area` up to
## `tall` (level floor, nothing solid or standing there, no track near, no
## start place), and mark the room as taken. `below`: at a wall's foot,
## which need not be open to the sky.
func _stand(kind: String, at: Transform3D, area: Rect2, tall: float, more := [], below := false) -> bool:
	for spawn in _spawns:
		if spawn.distance_to(at.origin) < SPAWN_ROOM + area.size.length() * 0.5:
			return false
	if not (_room_below(at, area, tall) if below else _room(at, area, tall)):
		return false
	if below:
		# On the pavement, where there is one under its middle.
		at.origin.y += _kerb(at * Vector3(area.get_center().x, 0.0, area.get_center().y))
	_claim(at, area, tall)
	_add([kind, at] + more)
	return true


func _find_spawns() -> void:
	if not _spawns.is_empty():
		return
	for node in map.find_children("Spawn*", "Node3D", true, false):
		if node.get_child_count() == 0:
			_spawns.append((node as Node3D).global_transform.origin)


## The roads' triangles near the main gate, by 8 m squares: nothing is put
## on a road.
func _index_roads() -> void:
	if not _roads.is_empty():
		return
	var roads := map.get_node_or_null("Model/Roads_and_ramps/roads") as MeshInstance3D
	if roads == null or roads.mesh == null:
		return
	var faces := roads.mesh.get_faces()
	var xf := roads.global_transform
	for t in faces.size() / 3:
		var a := xf * faces[t * 3]
		if absf(a.x) > 1800.0 or absf(a.z) > 1800.0:
			continue
		var tri := [Vector2(a.x, a.z), Vector2((xf * faces[t * 3 + 1]).x, (xf * faces[t * 3 + 1]).z), Vector2((xf * faces[t * 3 + 2]).x, (xf * faces[t * 3 + 2]).z)]
		var rect := Rect2(tri[0], Vector2.ZERO).expand(tri[1]).expand(tri[2]).grow(6.0)
		for cz in range(floori(rect.position.y / 8.0), floori(rect.end.y / 8.0) + 1):
			for cx in range(floori(rect.position.x / 8.0), floori(rect.end.x / 8.0) + 1):
				var key := Vector2i(cx, cz)
				if not _roads.has(key):
					_roads[key] = []
				_roads[key].append(tri)


## Is `p` on a road, or within `margin` m of one?
func _on_road(p: Vector3, margin: float) -> bool:
	var q := Vector2(p.x, p.z)
	for tri: Array in _roads.get(Vector2i(floori(p.x / 8.0), floori(p.z / 8.0)), []):
		if Geometry2D.point_is_inside_triangle(q, tri[0], tri[1], tri[2]):
			return true
		for k in 3:
			if Geometry2D.get_closest_point_to_segment(q, tri[k], tri[(k + 1) % 3]).distance_to(q) < margin:
				return true
	return false


# --- Siege: the defenders' gear ------------------------------------------------------

## What the garrison keeps on the walls: springalds at crenels by the
## towers with their bolts, pavises, stores of stones and pitch cauldrons
## over the wall's foot, bells, shelters, buckets and water, hoardings over
## a few stretches of battlement, an engine of their own on the barbican's
## roof; and before the main gate, either side of the roads, rows of stakes
## and chevaux de frise. Nothing of a besieger's.
func _siege() -> void:
	_find_spawns()
	_index_roads()
	var towers := _tower_bearings()
	for i in towers.size():
		var t := towers[i]
		var hand := 1.0 if i % 2 == 0 else -1.0
		# A springald at a crenel beside every other tower, its bolts by it and
		# shields for its crew.
		if i % 4 < 2:
			var c := _crenel(t + hand * 3.1)
			if not is_nan(c):
				var at := _walk_frame(c, WALK_OUT - 1.6)
				if _stand("ballista", at, Rect2(-0.9, -1.5, 1.8, 2.8), 2.0, [rng.randf_range(-0.25, 0.25)]):
					var deg := rad_to_deg(1.0 / WALK_OUT)
					_stand("bolt_rack", _walk_frame(c + hand * 3.0 * deg, WALK_OUT - 0.5, false), Rect2(-0.6, -0.25, 1.2, 0.5), 1.0)
					_stand("bolt_store", _walk_frame(c - hand * 3.1 * deg, WALK_OUT - 0.6, false), Rect2(-0.65, -0.3, 1.3, 0.6), 0.8)
					for k in 3:
						var shield := _walk_frame(c + hand * (5.2 + k * 1.3) * deg, WALK_OUT - 0.75)
						_stand("pavise", shield, Rect2(-0.35, -0.5, 0.7, 0.6), 1.3, [rng.randi() % 5, [3.0, -3.0, 0.0, 5.0][rng.randi() % 4]])
		# Stones to drop and a cauldron of pitch at a crenel, at the others.
		else:
			var c := _crenel(t + hand * 3.3)
			if not is_nan(c):
				var deg := rad_to_deg(1.0 / WALK_OUT)
				_stand("cauldron", _walk_frame(c, WALK_OUT - 1.35), Rect2(-0.9, -0.9, 1.8, 1.8), 2.0)
				_stand("ball_store", _walk_frame(c + hand * 3.3 * deg, WALK_OUT - 0.55, false), Rect2(-0.75, -0.35, 1.5, 0.7), 0.9)
		# On the city side: a shelter for the watch with buckets and water by
		# it at every third tower, a bell at every fourth.
		if i % 3 == 0:
			var deg := rad_to_deg(1.0 / WALK_IN)
			var b := t - hand * 3.4
			if _stand("shelter", _walk_frame(b, WALK_IN + 1.05), Rect2(-0.9, -0.85, 1.8, 1.7), 2.6):
				_stand("fire_buckets", _walk_frame(b - hand * 2.6 * deg, WALK_IN + 0.5), Rect2(-1.1, -0.25, 2.2, 0.5), 1.6, [5])
				_stand("water_barrels", _walk_frame(b + hand * 2.4 * deg, WALK_IN + 0.6), Rect2(-0.8, -0.4, 1.6, 0.8), 1.0, [2])
		if i % 4 == 1:
			_stand("alarm_bell", _walk_frame(t + hand * 2.6, WALK_IN + 0.9), Rect2(-0.8, -0.65, 1.6, 1.3), 2.8)
	# Hoardings over six stretches of battlement, three either side of the
	# gate, each between two towers; buckets and water behind each (they
	# burn).
	for bearing: float in [10.0, -10.0, 67.5, -82.5, 142.5, -127.5]:
		var bays := 6
		var at := _walk_frame(bearing, WALK_FACE)
		at.origin.y = WALK_Y
		if _in_course(at.origin, bays + 3.0, 4.0):
			continue
		# The posts behind the parapet want the walk clear along it.
		var behind := _walk_frame(bearing, WALK_OUT - 0.55)
		if not _room(behind, Rect2(-bays, -0.3, bays * 2.0, 0.6), 2.9):
			continue
		_claim(behind, Rect2(-bays, -0.5, bays * 2.0, 1.0), 2.9)
		_add(["hoarding", at, bays])
		var deg := rad_to_deg(1.0 / WALK_IN)
		_stand("fire_buckets", _walk_frame(bearing + 3.0 * deg, WALK_IN + 0.5), Rect2(-1.1, -0.25, 2.2, 0.5), 1.6, [6])
		_stand("water_barrels", _walk_frame(bearing - 3.0 * deg, WALK_IN + 0.6), Rect2(-1.2, -0.4, 2.4, 0.8), 1.0, [3])
	# The barbican's roof: an engine of the garrison's own where there is
	# room between the shafts, its stones by it; springalds and cauldrons at
	# its flanks; shields along its parapets.
	var front := Ramparts.barbican_front()
	var edge := Ramparts.BARBICAN_HALF + Ramparts.BARBICAN_WALL
	for x: float in [497.0, 503.0, 491.0, 485.0, 509.0]:
		var at := _facing(Vector3(x, WALK_Y, 0.0), Vector3(1.0, 0.0, 0.0))
		if _stand("mangonel", at, Rect2(-2.0, -3.2, 4.0, 6.4), 5.5):
			for z: float in [4.6, -4.6]:
				if _stand("ball_store", _facing(Vector3(x - 1.0, WALK_Y, z), Vector3(0.0, 0.0, -signf(z))), Rect2(-0.75, -0.35, 1.5, 0.7), 0.9):
					break
			break
	for hand: float in [-1.0, 1.0]:
		var out := Vector3(0.0, 0.0, hand)
		for x: float in [front - 14.0, front - 16.0, front - 12.0]:
			if _stand("ballista", _facing(Vector3(x, WALK_Y, hand * (edge - 1.6)), out), Rect2(-0.9, -1.5, 1.8, 2.8), 2.0, [rng.randf_range(-0.2, 0.2)]):
				_stand("bolt_rack", _facing(Vector3(x - 3.1, WALK_Y, hand * (edge - 0.1)), -out), Rect2(-0.6, -0.25, 1.2, 0.5), 1.0)
				break
		for x: float in [478.0, front - 22.0]:
			_stand("cauldron", _facing(Vector3(x, WALK_Y, hand * (edge - 1.0)), out), Rect2(-0.9, -0.9, 1.8, 1.8), 2.0)
		for k in 4:
			_stand("pavise", _facing(Vector3(front - 30.0 + k * 1.3, WALK_Y, hand * (edge - 0.3)), out), Rect2(-0.35, -0.5, 0.7, 0.6), 1.3,
					[rng.randi() % 5, [3.0, -3.0, 0.0, 5.0][rng.randi() % 4]])
	_outworks(Vector3(front, 0.0, 0.0))


## Before the main gate, in the grass between the roads: two arcs of stake
## rows, the nearer closing on the barbican's towers, and chevaux de frise
## set out beyond them and waiting at the roadside to be dragged across.
func _outworks(mouth: Vector3) -> void:
	for ring: Array in [[46.0, 7.4, "stake_row"], [62.0, 7.4, "stake_row"], [80.0, 6.5, "cheval"], [98.0, 7.5, "cheval"]]:
		var radius: float = ring[0]
		var step: float = ring[1]
		var a := -78.0
		while a <= 78.0:
			var dir := Vector3(cos(deg_to_rad(a)), 0.0, sin(deg_to_rad(a)))
			var p := mouth + dir * radius
			var g := _ground(p + Vector3.UP * 1.0, 3.0)
			a += rad_to_deg(step / radius)
			if is_nan(g) or _on_road(p, 5.5):
				continue
			var at := _facing(Vector3(p.x, g, p.z), dir)
			if ring[2] == "stake_row":
				_stand("stake_row", at, Rect2(-3.0, -0.4, 6.0, 1.9), 1.6, [6.0, 2])
			elif rng.randf() < 0.75:
				at = at * Transform3D(Basis(Vector3.UP, rng.randf_range(-0.3, 0.3)), Vector3.ZERO)
				_stand("cheval", at, Rect2(-2.2, -0.8, 4.4, 1.6), 1.6, [4.0 if rng.randf() < 0.6 else 5.0])
	# Two by the road just outside the mouth's towers, ready to close it.
	for hand: float in [-1.0, 1.0]:
		for x: float in [30.0, 27.0, 33.0, 36.0]:
			var done := false
			for z: float in [9.0, 10.5, 12.0]:
				var p := mouth + Vector3(x, 0.0, hand * z)
				var g := _ground(p + Vector3.UP, 3.0)
				if is_nan(g) or _on_road(p, 2.6):
					continue
				if _stand("cheval", _facing(Vector3(p.x, g, p.z), Vector3(0.3, 0.0, hand).normalized()), Rect2(-2.2, -0.8, 4.4, 1.6), 1.6, [4.0]):
					done = true
					break
			if done:
				break


# --- Fire ------------------------------------------------------------------------

## Braziers on the wall-walk's city side either side of every tower,
## torches in the barbican's tunnel and the gates' passages, cressets by
## the gates and in the squares and courts, a beacon on the barbican's
## gatehouse, a forge before each smithy of tier 1.
func _fire() -> void:
	_find_spawns()
	_index_roads()
	for t in _tower_bearings():
		for hand: float in [-1.0, 1.0]:
			_stand("brazier", _walk_frame(t + hand * 5.0, WALK_IN + 0.75), Rect2(-0.4, -0.4, 0.8, 0.8), 1.3)
	for bearing: float in [4.6, -4.6]:
		_stand("brazier", _walk_frame(bearing, WALK_IN + 0.75), Rect2(-0.4, -0.4, 0.8, 0.8), 1.3)
	var front := Ramparts.barbican_front()
	for x: float in [480.0, 506.0]:
		for hand: float in [-1.0, 1.0]:
			_stand("brazier", Transform3D(Basis(), Vector3(x, WALK_Y, hand * 3.6)), Rect2(-0.4, -0.4, 0.8, 0.8), 1.3)
	_stand("beacon", Transform3D(Basis(), Vector3(front - 2.0, Ramparts.BARBICAN_GATEHOUSE, 0.0)), Rect2(-0.9, -0.9, 1.8, 1.8), 2.0)
	# The tunnel and the gate's passage: a pair every 8 m, where the walls
	# are (found from the middle of the way outwards).
	var x := Ramparts.R - Ramparts.THICK + 2.5
	while x < front - 1.0:
		_torch_pair(Vector3(x, 0.0, 0.0), Vector3(0.0, 0.0, 1.0), 9.0)
		x += 8.0
	# The gates of tiers 2 to 6: a pair in each passage, and a cresset either
	# side of the way on the street below and above where there is room.
	for k in GATES.size():
		var radius: float = TIER_RADIUS[k + 1]
		var y := (k + 1) * STEP
		var along := _on_ring(GATES[k] + 90.0, 1.0, 0.0)
		for inward: float in [-1.5, 2.5]:
			_torch_pair(_on_ring(GATES[k], radius - inward, y), along, 7.0)
		for hand: float in [-1.0, 1.0]:
			for inward: float in [7.5, 9.0, 10.5]:
				var p := _on_ring(GATES[k] + hand * rad_to_deg(5.2 / radius), radius - inward, y)
				if _stand("cresset", Transform3D(Basis(), p), Rect2(-0.35, -0.35, 0.7, 0.7), 2.9):
					break
	# Before the barbican and in the court inside the gate.
	for p: Vector3 in [Vector3(front + 3.0, 0.0, 9.5), Vector3(front + 3.0, 0.0, -9.5), Vector3(454.0, 0.0, 9.5), Vector3(454.0, 0.0, -9.5)]:
		for shift: float in [0.0, 1.5, 3.0]:
			var q := p + Vector3(0.0, 0.0, signf(p.z) * shift)
			var g := _ground(q + Vector3.UP, 3.0)
			if not is_nan(g) and not _on_road(q, 1.0) and _stand("cresset", Transform3D(Basis(), Vector3(q.x, g, q.z)), Rect2(-0.35, -0.35, 0.7, 0.7), 2.9):
				break
	# The squares and courts: cressets at the corners of a square round each
	# one's middle, as near it as there is room.
	for spec: Array in [["T1-MARKET", 4], ["T2-MARKET", 2], ["T3-MARKET", 2], ["T4-SQUARE", 2], ["T5-SQUARE", 4], ["T6-CISTERN", 2],
			["T6-HEALING-GARDEN", 2], ["T7-HALL", 4], ["T7-KINGS-HOUSE", 2], ["T7-FEAST-HALL", 2]]:
		_ring_of("cresset", spec[0], spec[1], Rect2(-0.35, -0.35, 0.7, 0.7), 2.9)
	# The smithies of tier 1: a forge before the row, its working side to
	# the street.
	for work: Dictionary in JSON.parse_string(FileAccess.get_file_as_string(WORKS_FILE)):
		if work.get("kind") != "smithy":
			continue
		var at := Vector3(work["at"][0], work["at"][1], work["at"][2])
		var along := Vector3(work["along"][0], 0.0, work["along"][2]).normalized()
		var side := Vector3.UP.cross(along)
		var done := false
		for out: float in [1.4, 2.0, 2.6, -1.4, -2.0, -2.6, float(work["deep"]) + 1.4, float(work["deep"]) + 2.2, -float(work["deep"]) - 1.4]:
			for f: float in [0.5, 0.3, 0.7, 0.15, 0.85]:
				var p: Vector3 = at + along * float(work["long"]) * f + side * out
				var g := _ground(p + Vector3.UP, 3.0)
				if is_nan(g):
					continue
				if _stand("forge", _facing(Vector3(p.x, g, p.z), side * signf(out)), Rect2(-1.3, -0.6, 2.6, 1.6), 3.7):
					done = true
					break
			if done:
				break


## A torch on each wall of a passage that runs through `p` (on its floor)
## across `across`: the walls are looked for up to `reach` m either side.
func _torch_pair(p: Vector3, across: Vector3, reach: float) -> void:
	var g := _ground(p + Vector3.UP, 3.0)
	if is_nan(g):
		return
	var from := Vector3(p.x, g + 2.4, p.z)
	if not space.space_is_free(from, 0.3):
		return
	for hand: float in [-1.0, 1.0]:
		var d := 1.0
		while d < reach and space.space_is_free(from + across * hand * d, 0.04):
			d += 0.02
		if d >= reach:
			continue
		# The wall goes on above and below: not a rib's edge or a doorway.
		var face := from + across * hand * (d - 0.04)
		if space.space_is_free(face + across * hand * 0.1 + Vector3.UP * 0.5, 0.05) or space.space_is_free(face + across * hand * 0.1 - Vector3.UP * 0.6, 0.05):
			continue
		_add(["torch", _facing(face, -across * hand), 2.4])


## `count` of `kind` round the model's place `name`: tried at the corners
## of squares round its middle, growing, at the height the ground is there.
func _ring_of(kind: String, name: String, count: int, area: Rect2, tall: float, more := []) -> int:
	if not _models.has(name):
		return 0
	var box: AABB = _models[name]
	var c := box.get_center()
	var half := Vector2(box.size.x, box.size.z) * 0.5
	var made := 0
	# A flat place (a square): inside it; a building: outside its walls.
	var building := box.size.y > 3.0
	var used := {}
	for grow: float in ([2.5, 4.0, 5.5, 7.0] if building else [-3.0, -5.0, -7.0, -1.5]):
		for corner: Vector2 in [Vector2(1, 1), Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1)]:
			if made >= count:
				return made
			# One at a corner.
			if used.has(corner):
				continue
			var p := Vector3(c.x + corner.x * (half.x + grow), box.position.y + 1.0, c.z + corner.y * (half.y + grow))
			var g := _ground(p + Vector3.UP * (2.0 if building else 0.5), 6.0)
			if is_nan(g):
				continue
			if _stand(kind, Transform3D(Basis(Vector3.UP, rng.randf() * TAU), Vector3(p.x, g, p.z)), area, tall, more):
				used[corner] = true
				made += 1
	return made


# --- Flags -----------------------------------------------------------------------

## A pole on the tip of every tower's roof (the wall's great towers, the
## kit's spires on the ring walls), a long pennant on the white tower and
## on the gate's and the barbican's towers, gonfalons either side of the
## barbican's arch and standing in the squares.
func _flags() -> void:
	_find_spawns()
	for t: Array in _tower_list():
		var c: Vector3 = t[0]
		var radius: float = t[2]
		var deck: float = (t[3] as Array)[-1]
		# The roof's tip, as citadel_ramparts.gd raises it; the colliders say
		# the same where the roof is solid.
		var tip := deck + 2.5 + radius * 1.1
		var found := _top(c + Vector3.UP * (tip + 20.0), 30.0)
		if not is_nan(found) and found > deck + 4.0:
			tip = found
		var foot := Vector3(c.x, tip - 0.5, c.z)
		if _in_course(foot, 6.5, 8.0):
			continue
		var great: bool = radius < Ramparts.TOWER_RADIUS or not t[4]
		# (Kind: flags.gd's PENNANT 1, FLAG 0, SWALLOW 2; cloth size; pole.)
		if great:
			_add(["pole", Transform3D(Basis(), foot), 1, Vector2(9.0, 1.2), 9.0])
		else:
			_add(["pole", Transform3D(Basis(), foot), 0 if rng.randf() < 0.6 else 2, Vector2(4.2, 2.1), 6.5])
	var spire := _piece_box("GK:Spire_Cone")
	for xf: Transform3D in _pieces("GK:Spire_Cone"):
		var foot := xf * Vector3(0.0, spire.end.y - 0.35, 0.0)
		if _in_course(foot, 3.0, 5.0):
			continue
		_add(["pole", Transform3D(Basis(), foot), 0 if rng.randf() < 0.5 else 2, Vector2(2.4, 1.2) if rng.randf() < 0.5 else Vector2(2.8, 1.4), 4.0])
	if _models.has("T7-TOWER"):
		var c: Vector3 = (_models["T7-TOWER"] as AABB).get_center()
		var tip := _top(Vector3(c.x, 500.0, c.z), 400.0)
		if not is_nan(tip):
			_add(["pole", Transform3D(Basis(), Vector3(c.x, tip - 0.3, c.z)), 1, Vector2(12.0, 1.6), 10.0])
	# Either side of the barbican's arch, on the gatehouse's face.
	var front := Ramparts.barbican_front()
	for hand: float in [-1.0, 1.0]:
		var from := Vector3(front + 4.0, 13.5, hand * 3.4)
		var d := 0.0
		while d < 8.0 and space.space_is_free(from - Vector3(d, 0.0, 0.0), 0.04):
			d += 0.02
		if d < 8.0:
			_add(["gonfalon", _facing(from - Vector3(d - 0.04, 0.0, 0.0), Vector3(1.0, 0.0, 0.0))])
	for spec: Array in [["T1-MARKET", 2], ["T2-MARKET", 2], ["T3-MARKET", 2], ["T4-SQUARE", 2], ["T5-SQUARE", 2], ["T7-HALL", 2]]:
		_ring_of("standing", spec[0], spec[1], Rect2(-0.9, -0.4, 1.8, 0.8), 5.8)


# --- Smoke -----------------------------------------------------------------------

## The share of chimneys that smoke, by tier (1 to 7): the lower city cooks
## and works more.
const SMOKING: Array[float] = [0.17, 0.15, 0.14, 0.12, 0.11, 0.1, 0.1]

## Smoke from a share of the kit houses' chimneys, picked by household as
## night_windows.gd picks its lit windows; thicker and darker over the
## bakehouses, the ovens and the smithies; steam over the baths and the
## houses of healing; a guard fire's smoke from the beacon.
func _smoke() -> void:
	var heavy: Array[AABB] = []
	var steam: Array[AABB] = []
	for name: String in ["T1-MILL", "T3-OVENS", "T7-STORE"]:
		if _models.has(name):
			heavy.append((_models[name] as AABB).grow(8.0))
	for name: String in ["T2-BATHS", "T6-HEALING-1", "T6-HEALING-2", "T6-HEALING-3"]:
		if _models.has(name):
			steam.append((_models[name] as AABB).grow(4.0))
	for key: String in ["VK:Chimney", "GK:Chimney_Stack"]:
		var top := _piece_box(key).end.y
		for xf: Transform3D in _pieces(key):
			var mouth := xf * Vector3(0.0, top - 0.1, 0.0)
			var radius := Vector2(mouth.x, mouth.z).length()
			if radius > 700.0:
				continue
			var tier := clampi(int(mouth.y / STEP), 0, 6)
			var share := SMOKING[tier]
			var strength := 0.25 + 0.6 * _unit_at(mouth, 3)
			var dark := 0.15 + 0.5 * _unit_at(mouth, 4)
			var kind := 0
			for box in heavy:
				if box.has_point(mouth):
					share = 0.7
					strength = 0.8 + 0.2 * _unit_at(mouth, 3)
					dark = 0.6 + 0.3 * _unit_at(mouth, 4)
			for box in steam:
				if box.has_point(mouth):
					share = 0.6
					kind = 2
			# The household's own number, as its windows have (night_windows.gd).
			var cell := Vector3i((mouth / NightWindows.HOUSEHOLD).floor())
			if NightWindows._unit(NightWindows._hash(cell.x, 5, cell.z)) >= share or _unit_at(mouth, 9) > 0.8:
				continue
			_add(["plume", mouth, kind, strength, dark, _unit_at(mouth, 5)])
	for entry: Array in places.get("fire", []):
		if entry[0] == "beacon" or entry[0] == "forge":
			var at: Transform3D = entry[1]
			_add(["plume", at * Vector3(0.0, 1.9 if entry[0] == "beacon" else 3.6, -0.22 if entry[0] == "forge" else 0.0), 1 if entry[0] == "beacon" else 0, 0.7, 0.7, _unit_at(at.origin, 5)])


# --- Birds -----------------------------------------------------------------------

## Pigeons wheeling round the white tower and over the squares, crows round
## some of the wall's towers and over the stockyard and the burial ground,
## gulls over the harbour and the river, swifts in figures of eight along
## the main streets, and rows of pigeons on the wall's merlons. Each place
## is an "area" of its own (one draw, left out when not in view).
func _birds() -> void:
	var area := 0
	if _models.has("T7-TOWER"):
		var c := (_models["T7-TOWER"] as AABB).get_center()
		_add(["flock", area, Vector3(c.x, 262.0, c.z), 0, 26, Vector2(34.0, 28.0), 6.0, 0.4, false])
		_add(["flock", area, Vector3(c.x, 296.0, c.z), 1, 9, Vector2(24.0, 30.0), 5.0, 1.3, false])
		area += 1
	for name: String in ["T1-MARKET", "T2-MARKET", "T3-MARKET", "T4-SQUARE", "T5-SQUARE", "T6-HEALING-GARDEN"]:
		if not _models.has(name):
			continue
		var box: AABB = _models[name]
		var c := box.get_center()
		_add(["flock", area, Vector3(c.x, box.position.y + 15.0, c.z), 0, 22 if name == "T1-MARKET" else 14,
				Vector2(box.size.x, box.size.z) * 0.45, 4.0, rng.randf() * TAU, false])
		area += 1
	var towers := _tower_bearings()
	for i in towers.size():
		if i % 4 != 1:
			continue
		var c := Ramparts._p(towers[i], Ramparts.TOWER_AT, 62.0)
		_add(["flock", area, c, 1, 8, Vector2(30.0, 38.0), 6.0, rng.randf() * TAU, false])
		area += 1
	for spec: Array in [["STOCKYARD", 1, 16, 20.0], ["BURIAL", 1, 14, 22.0], ["HARBOUR", 2, 24, 30.0], ["QUARRY", 1, 8, 20.0]]:
		if not _models.has(spec[0]):
			continue
		var box: AABB = _models[spec[0]]
		var c := box.get_center()
		var r := minf(maxf(box.size.x, box.size.z) * 0.4, 60.0)
		_add(["flock", area, Vector3(c.x, box.end.y + float(spec[3]), c.z), spec[1], spec[2], Vector2(r, r * 0.7), 6.0, rng.randf() * TAU, false])
		area += 1
	# Swifts along the main streets of tiers 1 to 4, every 90 degrees.
	for tier in 4:
		var bearing := 20.0 + tier * 17.0
		while bearing < 380.0:
			var c := _on_ring(bearing, STREETS[tier], tier * STEP + 6.5)
			_add(["flock", area, c, 3, 5, Vector2(17.0, 3.2), 1.6, -deg_to_rad(bearing) + PI * 0.5, true])
			area += 1
			bearing += 90.0
	# Pigeons on the merlons, mid-way between towers, here and there.
	for i in towers.size():
		if i % 3 != 2:
			continue
		var b := towers[i] + 7.5
		var from := Ramparts._p(b - 0.25, WALK_FACE - 0.22, WALK_Y + 2.5)
		var to := Ramparts._p(b + 0.25, WALK_FACE - 0.22, WALK_Y + 2.5)
		var top_a := _top(from + Vector3.UP * 3.0, 4.0)
		var top_b := _top(to + Vector3.UP * 3.0, 4.0)
		if is_nan(top_a) or is_nan(top_b) or absf(top_a - top_b) > 0.05 or _in_course(from, 8.0, 6.0):
			continue
		from.y = top_a
		to.y = top_b
		_add(["perch", area, from, to, Ramparts._p(b, 1.0, 0.0), 0, 7, 6.0])
		area += 1


# --- House fronts ------------------------------------------------------------------

## The kit's door pieces: how far before the piece's own plane its wall's
## face is drawn (m; the colliders' face is at 0.04), and its windows:
## [the face, the window's middle along the piece, its sill, its width].
const DOOR_FACE := {"VK:Wall_Stone_Door": 0.33, "VK:Wall_Plank_Door": 0.27, "VK:Wall_Timber_Door": 0.36, "GK:Wall_House_Door": 0.38, "GK:Wall_Door": 0.38}
const WINDOWS := {
	"VK:Wall_Stone_Window": [0.33, 1.0, 1.0, 0.75],
	"VK:Wall_Timber_Window": [0.36, 1.0, 1.12, 0.8],
	"GK:Wall_House_Window": [0.6, 1.0, 1.58, 1.05],
}
## Where the colliders have a house's wall, behind the face as drawn.
const WALL_BEHIND := -0.3
## Places with horses about them: troughs, hitching rails, mounting blocks.
const YARDS: Array[String] = ["T1-CARAVAN", "T6-STABLES", "T1-GUESTHOUSE", "T1-BARRACKS", "T6-GUEST"]
## The city's houses are within this of its middle (the wall's inner face).
const CITY := Ramparts.R - Ramparts.THICK - 1.0


## The frame of a house front at a kit piece `xf`: its origin on the
## ground at the wall's face as drawn, `along` m along the piece, X along
## the wall, Z out into the street. Null where the piece does not stand on
## the ground (an upper floor) or the wall is not where it should be.
func _front(xf: Transform3D, along: float, face: float) -> Variant:
	var b := xf.basis.orthonormalized()
	var p := xf * Vector3(along, 0.0, 0.0) + b.z * face
	var g := _ground(p + b.z * 0.45 + Vector3.UP * 0.5, 1.2)
	if is_nan(g) or absf(g - xf.origin.y) > 0.3:
		return null
	return Transform3D(Basis(b.x, Vector3.UP, b.z), Vector3(p.x, g, p.z))


## Is there wall behind the front `at`, `x` along and `y` up, and air
## before it?
func _wall_at(at: Transform3D, x: float, y: float) -> bool:
	return not space.space_is_free(at * Vector3(x, y, WALL_BEHIND), 0.12) and space.space_is_free(at * Vector3(x, y, 0.45), 0.2)


func _tier_of(p: Vector3) -> int:
	return clampi(int((p.y + 6.0) / STEP), 0, 6)


## Is `p` beside its tier's main street?
func _on_main_street(p: Vector3, within := 10.0) -> bool:
	var tier := _tier_of(p)
	return tier < STREETS.size() and absf(Vector2(p.x, p.z).length() - STREETS[tier]) < within


## At about half the houses' street doors: a shop's sign and a canopy over
## the door on the main streets, and at dwellings a water butt under its
## pipe, firewood, a broom or a rake, a ladder, a handbarrow, a cellar
## hatch, the lower city working harder than the upper; troughs, rails and
## mounting blocks where horses are kept; flower boxes on some of the
## windows, more of them higher up the city.
func _street() -> void:
	_find_spawns()
	var yards: Array[AABB] = []
	for name in YARDS:
		if _models.has(name):
			yards.append((_models[name] as AABB).grow(9.0))
	var local := RandomNumberGenerator.new()
	for key: String in DOOR_FACE:
		var gothic := key.begins_with("GK")
		for xf: Transform3D in _pieces(key):
			if Vector2(xf.origin.x, xf.origin.z).length() > CITY or _unit_at(xf.origin, 21) > 0.52:
				continue
			var found: Variant = _front(xf, 1.0, DOOR_FACE[key])
			if found == null:
				continue
			var at: Transform3D = found
			local.seed = hash(Vector3i(xf.origin * 10.0))
			var tier := _tier_of(at.origin)
			var main := _on_main_street(at.origin)
			var horses := false
			for box in yards:
				if box.has_point(at.origin + Vector3.UP):
					horses = true
			var hand := 1.0 if local.randf() < 0.5 else -1.0
			var shop := local.randf() < (0.55 if main else 0.1) * (0.4 if tier >= 5 else 1.0)
			if horses:
				var x := hand * local.randf_range(3.2, 3.8)
				if _stand("trough", at * Transform3D(Basis(), Vector3(x, 0.0, 0.5)), Rect2(-0.95, -0.32, 1.9, 0.64), 0.75, [local.randf() < 0.55, local.randi()], true):
					_stand("rail", at * Transform3D(Basis(), Vector3(x, 0.0, 1.5)), Rect2(-1.05, -0.12, 2.1, 0.24), 1.1, [local.randi()], true)
				if _wall_at(at, -hand * 2.2, 0.5):
					_stand("block", at * Transform3D(Basis(), Vector3(-hand * 2.2, 0.0, 0.0)), Rect2(-0.37, 0.03, 0.74, 0.92), 0.8, [local.randi()], true)
				continue
			if shop:
				var x := hand * local.randf_range(1.4, 1.65)
				var high := 3.4 if gothic else 3.0
				var board := at * Vector3(x, high - 0.5, 0.55)
				if _wall_at(at, x, high) and not _is_taken(board - Vector3.UP * 0.6, 1.4) and not _in_course(board - Vector3.UP * 2.0, 1.0, 3.0):
					_take(AABB(board - Vector3(0.6, 0.6, 0.6), Vector3(1.2, 1.2, 1.2)))
					_add(["sign", at * Transform3D(Basis(), Vector3(x, 0.0, 0.0)), local.randi() % 14, local.randi() % 5, local.randf_range(0.6, 0.9), local.randf_range(0.45, 0.7), high, local.randf()])
				if not gothic and local.randf() < 0.4 and not _is_taken(at * Vector3(0.0, 2.3, 0.5), 1.0) and not _in_course(at * Vector3(0.0, 0.0, 0.5), 1.2, 3.2):
					_take(AABB(at * Vector3(0.0, 2.9, 0.45) - Vector3(1.1, 0.35, 1.1), Vector3(2.2, 0.7, 2.2)))
					_add(["canopy", at, local.randf_range(1.7, 2.1), 2.62, local.randi()])
				if local.randf() < 0.4 and _wall_at(at, -hand * 1.2, 0.3) and not _in_course(at.origin, 1.5, 2.0):
					_add(["scraper", at * Transform3D(Basis(), Vector3(-hand * 1.2, 0.0, 0.0)), local.randf()])
				continue
			# A dwelling. What it has, by how high up the city it stands.
			var work := 1.0 if tier <= 1 else (0.7 if tier <= 3 else 0.3)
			if local.randf() < 0.42 * work:
				var x := hand * local.randf_range(2.1, 2.4)
				if _wall_at(at, x, 0.6) and _wall_at(at, x, 2.4):
					var top := _top(at * Vector3(x, 30.0, WALL_BEHIND - 0.2), 30.5)
					var eave := clampf((at.origin.y + 6.0 if is_nan(top) else top) - at.origin.y, 2.8, 12.5)
					_stand("butt", at * Transform3D(Basis(), Vector3(x, 0.0, 0.0)), Rect2(-0.42, 0.03, 0.84, 0.86), 1.1, [eave, local.randi(), local.randf() < 0.4], true)
			if local.randf() < 0.36 * work:
				var wide := local.randf_range(1.0, 1.5)
				var x := -hand * (1.75 + wide * 0.5 + local.randf_range(0.0, 0.5))
				if _wall_at(at, x - wide * 0.45, 0.5) and _wall_at(at, x + wide * 0.45, 0.5):
					_stand("firewood", at * Transform3D(Basis(), Vector3(x, 0.0, 0.0)), Rect2(-wide * 0.5 - 0.1, 0.03, wide + 0.2, 0.55), 1.0, [wide, local.randf_range(0.55, 0.95), local.randi()], true)
			if local.randf() < 0.3:
				var x := hand * local.randf_range(3.0, 3.6)
				if _wall_at(at, x, 1.0):
					_stand("broom" if local.randf() < 0.55 else "rake", at * Transform3D(Basis(), Vector3(x, 0.0, 0.0)), Rect2(-0.25, 0.03, 0.5, 0.5), 1.6, [local.randf()], true)
			if local.randf() < 0.12 * work:
				var x := -hand * local.randf_range(3.2, 4.2)
				if _wall_at(at, x, 1.0) and _wall_at(at, x, 2.2):
					if local.randf() < 0.6:
						_stand("ladder", at * Transform3D(Basis(), Vector3(x, 0.0, 0.0)), Rect2(-0.35, 0.03, 0.7, 0.9), 2.5, [local.randf_range(2.0, 2.6), local.randi()], true)
					elif tier <= 2:
						_stand("handbarrow", at * Transform3D(Basis(), Vector3(x, 0.0, 0.0)), Rect2(-0.4, 0.03, 0.8, 0.6), 1.9, [local.randi()], true)
			if local.randf() < 0.1:
				var x := hand * local.randf_range(3.6, 4.4)
				if _wall_at(at, x - 0.6, 0.4) and _wall_at(at, x + 0.6, 0.4):
					_stand("hatch", at * Transform3D(Basis(), Vector3(x, 0.0, 0.0)), Rect2(-0.7, 0.03, 1.4, 1.0), 0.5, [local.randi()], true)
			if gothic and local.randf() < 0.2 and _wall_at(at, hand * 1.25, 0.3) and not _in_course(at.origin, 1.5, 2.0):
				_add(["scraper", at * Transform3D(Basis(), Vector3(hand * 1.25, 0.0, 0.0)), local.randf()])
	# Flower boxes: on the sills of some windows, on any floor.
	for key: String in WINDOWS:
		var w: Array = WINDOWS[key]
		for xf: Transform3D in _pieces(key):
			if Vector2(xf.origin.x, xf.origin.z).length() > CITY:
				continue
			var tier := _tier_of(xf.origin)
			if _unit_at(xf.origin, 33) > (0.035 if tier == 0 else (0.06 if tier <= 3 else 0.1)):
				continue
			var b := xf.basis.orthonormalized()
			var sill := xf * Vector3(w[1], w[2], 0.0) + b.z * float(w[0])
			if not space.space_is_free(sill + b.z * 0.5, 0.25) or _is_taken(sill - Vector3.UP * 0.3 + b.z * 0.15, 0.6):
				continue
			var at := Transform3D(Basis(b.x, Vector3.UP, b.z), xf * Vector3(w[1], 0.0, 0.0) + b.z * float(w[0]))
			_add(["flowers", at, w[2], float(w[3]) + _unit_at(xf.origin, 34) * 0.15, hash(Vector3i(xf.origin * 10.0))])


# --- Laundry -----------------------------------------------------------------------

## Washing lines across the lanes between facing upper windows 3 to 9 m
## apart, 4 to 7.5 m up, never over a main street or a stored track;
## drying poles out of other upper windows (dyed lengths near the horse
## mills, where the dyers are), and canvas awnings over some ground-floor
## windows of the main streets.
func _laundry() -> void:
	_find_spawns()
	var dyers := AABB()
	if _models.has("T1-MILL"):
		dyers = (_models["T1-MILL"] as AABB).grow(70.0)
	var lines := {}
	for key: String in ["VK:Wall_Stone_Window", "VK:Wall_Timber_Window"]:
		var w: Array = WINDOWS[key]
		for xf: Transform3D in _pieces(key):
			if Vector2(xf.origin.x, xf.origin.z).length() > CITY:
				continue
			var u := _unit_at(xf.origin, 41)
			if u > 0.2:
				continue
			var b := xf.basis.orthonormalized()
			var out := b.z
			var sill := xf * Vector3(w[1], w[2], 0.0) + out * float(w[0])
			var ground := _top(sill + out * 1.2, 14.0)
			if is_nan(ground):
				continue
			var up := sill.y - ground
			if up < 2.0:
				# A ground-floor window on a main street: an awning.
				if u < 0.07 and _tier_of(sill) <= 3 and _on_main_street(sill, 9.0) and absf(ground - xf.origin.y) < 0.3:
					var back := Transform3D(Basis(b.x, Vector3.UP, out), Vector3(sill.x, ground + 2.75, sill.z))
					var foot := Transform3D(Basis(b.x, Vector3.UP, out), Vector3(sill.x, ground, sill.z))
					var depth := 1.15 + 0.4 * _unit_at(xf.origin, 42)
					if not _is_taken(foot * Vector3(0.0, 2.0, depth * 0.5), 1.2) and _room_below(foot, Rect2(-1.25, depth - 0.2, 2.5, 0.4), 2.6):
						_claim(foot, Rect2(-1.3, 0.1, 2.6, depth + 0.2), 2.9)
						_add(["awning", back, 2.3 + 0.4 * _unit_at(xf.origin, 43), depth, ground])
				continue
			if up < 3.6 or up > 7.6:
				continue
			var from := sill + Vector3.UP * 0.85 + out * 0.15
			var d := 0.5
			while d < 9.5 and space.space_is_free(from + out * d, 0.12):
				d += 0.25
			# (Only from a window with solid wall behind it.)
			if u < 0.13 and d >= 3.0 and d <= 9.0 and not space.space_is_free(from, 0.7):
				# A wall, facing back: solid above, below and to both sides of
				# where the line would be made fast.
				var hit := from + out * (d + 0.15)
				var wall := true
				for off: Vector3 in [Vector3.UP * 0.8, Vector3.UP * -0.8, b.x * 0.7, b.x * -0.7]:
					if space.space_is_free(hit + off, 0.22):
						wall = false
				var mid := from + out * d * 0.5
				var cell := Vector2i(floori(mid.x / 9.0), floori(mid.z / 9.0))
				var near := false
				for dz in range(-1, 2):
					for dx in range(-1, 2):
						for other: Vector3 in lines.get(cell + Vector2i(dx, dz), []):
							if other.distance_to(mid) < 9.0:
								near = true
				if wall and not near and not _on_main_street(mid, 7.5) and not _in_course(mid - Vector3.UP * 2.0, d * 0.5, 2.5):
					if not lines.has(cell):
						lines[cell] = []
					lines[cell].append(mid)
					_add(["line", from, from + out * (d - 0.2), 0.55 + 0.45 * _unit_at(xf.origin, 44)])
					continue
			# Room before the window, and no track: a pole with a sheet, or a
			# dyed length.
			if u >= 0.13 and u < 0.158 and d >= 3.2 and not _in_course(sill + out * 1.2 - Vector3.UP * 3.5, 1.5, 4.0) and not _is_taken(sill + out * 0.8 - Vector3.UP * 2.0, 2.5):
				_add(["pole", sill, out, dyers.has_point(sill), 1.3 + 0.9 * _unit_at(xf.origin, 45), ground])


# --- Building sites ------------------------------------------------------------------

## Three kinds of site: the masons' yard at the foot of the outer wall
## north of the gate (a scaffold up the wall, the crane before it, the
## lodge, stone, sand and timber); a scaffold on a stretch of a tier's
## cliff wall inside the city, with a hoist and stone where there is room;
## and one on a house front near the market hall.
func _works() -> void:
	_find_spawns()
	_index_roads()
	# The yard on the apron: the first stretch between two towers with room.
	for bearing: float in [22.5, 37.5, -22.5, -37.5, 52.5, -52.5]:
		var out := Ramparts._p(bearing, 1.0, 0.0)
		var from := Ramparts._p(bearing, Ramparts.R + 6.0, 3.0)
		var d := 0.0
		while d < 8.0 and space.space_is_free(from - out * d, 0.05):
			d += 0.02
		if d >= 8.0:
			continue
		var g := _ground(from - out * (d - 1.0), 6.0)
		if is_nan(g):
			continue
		var face := from - out * (d - 0.05)
		var at := _facing(Vector3(face.x, g, face.z), out)
		if not _room_below(at, Rect2(-10.5, 0.25, 21.0, 2.0), 14.0) or not _room(at, Rect2(-3.2, 8.9, 6.4, 12.6), 11.0):
			continue
		_claim(at, Rect2(-10.5, 0.0, 21.0, 2.3), 14.5)
		var seed := 300 + int(bearing)
		_add(["scaffold_wall", at * Vector3(-10.0, 0.0, 0.0), at * Vector3(10.0, 0.0, 0.0), 14.0, 7, seed, at.basis.z])
		var place := func(kind: String, x: float, z: float, turn: float, area: Rect2, tall: float, more: Array) -> bool:
			return _stand(kind, at * Transform3D(Basis(Vector3.UP, turn), Vector3(x, 0.0, z)), area, tall, more)
		# The crane before the scaffold, its jib over the top deck's edge, its
		# wheel behind it; the lodge and the stores round it.
		place.call("crane", 0.0, 12.5, PI, Rect2(-3.2, -9.0, 6.4, 12.6), 11.0, [seed + 2])
		place.call("lodge", -14.0, 6.5, PI * 0.5, Rect2(-2.4, -1.8, 4.8, 4.2), 3.2, [seed + 3])
		place.call("stone_blocks", 7.5, 5.5, 0.2, Rect2(-2.0, -1.5, 4.0, 3.0), 1.4, [seed + 4])
		place.call("stone_blocks", 10.5, 10.0, 1.3, Rect2(-2.0, -1.5, 4.0, 3.0), 1.4, [seed + 5])
		place.call("rubble_pile", -8.0, 12.5, 0.0, Rect2(-2.0, -2.0, 4.0, 4.0), 1.5, [seed + 6])
		place.call("sand_heap", 14.5, 4.5, 0.0, Rect2(-1.8, -1.8, 3.6, 3.6), 1.2, [1.6])
		place.call("timber_stack", -14.0, 15.5, 0.4, Rect2(-2.8, -1.2, 5.6, 2.4), 1.6, [seed + 7])
		place.call("sawpit", 12.5, 18.5, 1.2, Rect2(-2.8, -1.4, 5.6, 2.8), 1.8, [seed + 8])
		place.call("trestle", -7.0, 5.5, 0.9, Rect2(-1.8, -0.9, 3.6, 1.8), 1.4, [seed + 9])
		break
	# A stretch of cliff wall behind a tier's houses, where the ground at
	# its foot is clear: the first found on tiers 1 to 3, a third of the way
	# round from one another.
	for tier in 3:
		var start := 35.0 + tier * 115.0
		for k in 300:
			var bearing := start + k * 0.7
			var radius: float = TIER_RADIUS[tier + 1]
			var y := tier * STEP
			var out := _on_ring(bearing, 1.0, 0.0)
			var from := _on_ring(bearing, radius + 7.0, y + 1.5)
			if not space.space_is_free(from, 0.3):
				continue
			var d := 0.0
			while d < 9.0 and space.space_is_free(from - out * d, 0.05):
				d += 0.03
			if d >= 9.0:
				continue
			# Upright: the face 8 m up is where it is at the foot.
			var above := from - out * (d - 0.5) + Vector3.UP * 7.0
			if not space.space_is_free(above, 0.3) or space.space_is_free(above - out * 0.9, 0.2):
				continue
			var face := from - out * (d - 0.05)
			var at := _facing(Vector3(face.x, y, face.z), out)
			if not _room_below(at, Rect2(-6.5, 0.25, 13.0, 2.0), 8.5):
				continue
			_claim(at, Rect2(-6.5, 0.0, 13.0, 2.3), 9.0)
			var seed := 400 + tier
			_add(["scaffold_wall", at * Vector3(-6.0, 0.0, 0.0), at * Vector3(6.0, 0.0, 0.0), 8.0, 4, seed, at.basis.z])
			_stand("windlass", at * Transform3D(Basis(Vector3.UP, PI), Vector3(8.6, 0.0, 3.6)), Rect2(-1.6, -3.0, 3.2, 4.4), 5.6, [seed + 1], true)
			_stand("stone_blocks", at * Transform3D(Basis(Vector3.UP, 0.3), Vector3(-9.0, 0.0, 2.2)), Rect2(-2.0, -1.5, 4.0, 3.0), 1.4, [seed + 2], true)
			break
	# A house front near the market hall: the first door's front with 8 m
	# of wall and room before it.
	if _models.has("T1-MARKET-HALL"):
		var hall := (_models["T1-MARKET-HALL"] as AABB).get_center()
		var best: Variant = null
		var best_d := 140.0
		for key: String in ["VK:Wall_Stone_Door", "VK:Wall_Timber_Door"]:
			for xf: Transform3D in _pieces(key):
				var away := Vector2(xf.origin.x - hall.x, xf.origin.z - hall.z).length()
				if away > best_d or away < 30.0 or absf(xf.origin.y) > 1.0:
					continue
				var found: Variant = _front(xf, 1.0, DOOR_FACE[key])
				if found == null:
					continue
				var at: Transform3D = found
				# Beside the door, not across it (its step is kept clear).
				for hand: float in [1.0, -1.0]:
					var whole := true
					for x: float in [2.0, 4.0, 6.0, 8.0]:
						for y: float in [1.0, 4.0, 6.0]:
							if not _wall_at(at, hand * x, y):
								whole = false
					var beside := at * Transform3D(Basis(), Vector3(hand * 5.5, 0.0, 0.0))
					if whole and _room_below(beside, Rect2(-4.3, 0.1, 8.6, 2.0), 6.5):
						best = beside
						best_d = away
						break
		if best != null:
			var at: Transform3D = best
			_claim(at, Rect2(-4.3, 0.0, 8.6, 2.2), 6.8)
			_add(["scaffold_wall", at * Vector3(-4.0, 0.0, 0.0), at * Vector3(4.0, 0.0, 0.0), 6.0, 3, 501, at.basis.z])
			_stand("timber_stack", at * Transform3D(Basis(), Vector3(7.2, 0.0, 1.5)), Rect2(-2.8, -1.2, 5.6, 2.4), 1.6, [502], true)


# --- Mills -------------------------------------------------------------------------

## Windmills on the tops of the land round the city (the first rise is
## 680 m out), post mills and tower mills by turns, well apart; and a wheel
## that turns at each of the watermills, in place of the still one
## (citadel_works.gd's, which citadel_v2_props.gd then takes away).
func _mills() -> void:
	_index_roads()
	# The highest point of each 240 m square of the land from 720 to 2300 m
	# out, if it stands well over the land round it.
	var tops: Array = []
	var step := 40.0
	var n := int(2300.0 / step)
	var heights := {}
	for j in range(-n, n + 1):
		for i in range(-n, n + 1):
			var p := Vector3(i * step, 300.0, j * step)
			var r := Vector2(p.x, p.z).length()
			if r < 720.0 or r > 2300.0 or p.x < -200.0:
				continue
			var h := _top(p, 500.0)
			if not is_nan(h):
				heights[Vector2i(i, j)] = h
	for key: Vector2i in heights:
		var h: float = heights[key]
		var peak := true
		var sum := 0.0
		var count := 0
		for dj in range(-5, 6):
			for di in range(-5, 6):
				var other: Variant = heights.get(key + Vector2i(di, dj))
				if other == null:
					continue
				if float(other) > h:
					peak = false
				sum += float(other)
				count += 1
		if peak and count > 60 and h - sum / count > 4.0:
			tops.append([h - sum / count, Vector3(key.x * step, h, key.y * step)])
	tops.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	var chosen: Array[Vector3] = []
	for top: Array in tops:
		if chosen.size() >= 6:
			break
		var p: Vector3 = top[1]
		var far := true
		for other in chosen:
			if other.distance_to(p) < 450.0:
				far = false
		if not far or _on_road(p, 14.0) or _in_course(p, 14.0, 22.0):
			continue
		# The ground under its four feet within half a metre, nothing standing
		# there (a tree's trunk), no start place.
		var low := p.y
		var ok := true
		for k in 8:
			var q := p + Vector3(sin(k * TAU / 8.0), 0.0, cos(k * TAU / 8.0)) * 3.2
			var g := _top(q + Vector3.UP * 30.0, 60.0)
			if is_nan(g) or absf(g - p.y) > 0.6 or not space.space_is_free(Vector3(q.x, g + 2.0, q.z), 1.2):
				ok = false
				break
			low = minf(low, g)
		for spawn in _spawns:
			if spawn.distance_to(p) < 40.0:
				ok = false
		if not ok:
			continue
		chosen.append(p)
		_add(["post" if chosen.size() % 2 == 1 else "tower", Transform3D(Basis(Vector3.UP, rng.randf() * TAU), Vector3(p.x, low - 0.05, p.z)), rng.randi()])
	var wheels := PackedVector3Array()
	var things := map.get_node_or_null("Dressing/Works")
	if things != null:
		for node in things.find_children("*", "MultiMeshInstance3D", true, false):
			var mmi := node as MultiMeshInstance3D
			if mmi.multimesh == null or not mmi.multimesh.mesh is CylinderMesh:
				continue
			for each in _instances(mmi.multimesh):
				var b := (mmi.global_transform * each).basis
				if absf(b.x.length() - 4.8) < 0.05 and absf(b.z.length() - 4.8) < 0.05:
					wheels.append(mmi.global_transform * each.origin)
	for work: Dictionary in JSON.parse_string(FileAccess.get_file_as_string(WORKS_FILE)):
		if work.get("kind") != "mill":
			continue
		var at := Vector3(work["at"][0], 0.0, work["at"][2])
		var along := Vector3(work["along"][0], 0.0, work["along"][2]).normalized()
		var side := Vector3(work["side"][0], 0.0, work["side"][2]).normalized()
		var hub := at + side * 4.2
		# The hub where the still wheel's is (a cylinder 4.8 m across in the
		# works' things), the axle along `side`.
		var still := Vector3.INF
		for q in wheels:
			if Vector2(q.x - hub.x, q.z - hub.z).length() < 3.0:
				still = q
		if still == Vector3.INF:
			continue
		_add(["wheel", Transform3D(Basis(along, Vector3.UP, side), still), rng.randi()])


# --- Fields ------------------------------------------------------------------------

## The farmland's plots this far out are dressed (rings of plots, as
## citadel_land.gd lays them out; the first ring starts 550 m out).
const FIELD_RINGS := 3

var _hedges := {}


## Hedges and tree trunks by 6 m squares (their meshes' corners and their
## copies' places): no fence is run through one.
func _index_hedges() -> void:
	if not _hedges.is_empty():
		return
	for path: String in ["Vegetation/Hedges", "Vegetation/Trunks"]:
		var layer := map.get_node_or_null(path)
		if layer == null:
			continue
		for node in layer.find_children("*", "GeometryInstance3D", true, false) + [layer]:
			var points := PackedVector3Array()
			var mmi := node as MultiMeshInstance3D
			var mi := node as MeshInstance3D
			if mmi != null and mmi.multimesh != null:
				for each in _instances(mmi.multimesh):
					points.append(mmi.global_transform * each.origin)
			elif mi != null and mi.mesh != null:
				for v in mi.mesh.get_faces():
					points.append(mi.global_transform * v)
			for q in points:
				if absf(q.x) < 2000.0 and absf(q.z) < 2000.0:
					_hedges[Vector2i(floori(q.x / 6.0), floori(q.z / 6.0))] = true


## May something of the fields stand at `p` (x, z): on open ground, off
## the roads, the hedges and the tracks, nothing solid there? Returns the
## ground's height (the colliders': the land is not everywhere as
## citadel_land.gd shapes it, the terrain lies over it by the mountain), or
## NAN.
func _field_spot(p: Vector2, room: float) -> float:
	var h := _top(Vector3(p.x, 400.0, p.y), 500.0)
	if is_nan(h):
		return NAN
	var at := Vector3(p.x, h, p.y)
	if _on_road(at, room + 1.5) or _in_course(at, room, 4.0):
		return NAN
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			if _hedges.has(Vector2i(floori(p.x / 6.0) + dx, floori(p.y / 6.0) + dz)):
				return NAN
	for spawn in _spawns:
		if spawn.distance_to(at) < SPAWN_ROOM + room:
			return NAN
	# Open to the sky from just over it (not under a tree's crown or a roof).
	var ball := minf(room, 0.9)
	if not space.space_is_free(at + Vector3.UP * (ball + 0.6), ball):
		return NAN
	return h


## The ground's height every metre along the line `points` (x, z), for
## citadel_v2_props.gd to lay a fence on (it has no colliders to ask).
func _line_heights(points: PackedVector2Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var total := _length(points)
	var n := ceili(total)
	var at := 0
	var passed := 0.0
	for k in n + 1:
		var d := minf(float(k), total)
		while at < points.size() - 2 and d > passed + points[at].distance_to(points[at + 1]):
			passed += points[at].distance_to(points[at + 1])
			at += 1
		var p := points[at].lerp(points[at + 1], clampf((d - passed) / maxf(points[at].distance_to(points[at + 1]), 0.001), 0.0, 1.0))
		var h := _top(Vector3(p.x, 400.0, p.y), 500.0)
		out.append(h if not is_nan(h) else (out[out.size() - 1] if out.size() > 0 else 0.0))
	return out


## The ground's height over the box of `points` (x, z) and `margin` round
## it, every 2 m: [corner (x, z), columns, rows, heights].
func _grid_heights(points: PackedVector2Array, margin := 3.0) -> Array:
	var rect := Rect2(points[0], Vector2.ZERO)
	for p in points:
		rect = rect.expand(p)
	rect = rect.grow(margin)
	var cols := ceili(rect.size.x / 2.0) + 1
	var rows := ceili(rect.size.y / 2.0) + 1
	var out := PackedFloat32Array()
	for j in rows:
		for i in cols:
			var h := _top(Vector3(rect.position.x + i * 2.0, 400.0, rect.position.y + j * 2.0), 500.0)
			out.append(h if not is_nan(h) else (out[out.size() - 1] if out.size() > 0 else 0.0))
	return [rect.position, cols, rows, out]


## The pieces of the line `points` (x, z) that may stand (`_field_spot`,
## looked at every 3 m), each of at least `least` m: its first and last
## clear places and the line's own corners between them.
func _clear_runs(points: PackedVector2Array, least := 12.0) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var run := PackedVector2Array()
	# The last clear place passed, if it is not in `run` yet.
	var last := Vector2.INF
	for i in points.size() - 1:
		var a := points[i]
		var b := points[i + 1]
		var n := maxi(1, ceili(a.distance_to(b) / 3.0))
		for k in n + 1:
			var p := a.lerp(b, float(k) / n)
			if is_nan(_field_spot(p, 0.5)):
				if last != Vector2.INF:
					run.append(last)
				if run.size() >= 2 and _length(run) >= least:
					out.append(run)
				run = PackedVector2Array()
				last = Vector2.INF
			elif run.is_empty():
				run.append(p)
			elif k == 0 or k == n:
				if run[run.size() - 1].distance_to(p) > 0.01:
					run.append(p)
				last = Vector2.INF
			else:
				last = p
	if last != Vector2.INF:
		run.append(last)
	if run.size() >= 2 and _length(run) >= least:
		out.append(run)
	return out


static func _length(points: PackedVector2Array) -> float:
	var total := 0.0
	for i in points.size() - 1:
		total += points[i].distance_to(points[i + 1])
	return total


## An arc of a plot's edge as a line of straight pieces about 20 m long.
static func _arc(radius: float, from: float, to: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := maxi(1, roundi(deg_to_rad(absf(to - from)) * radius / 20.0))
	for k in n + 1:
		var p := _on_ring(lerpf(from, to, float(k) / n), radius, 0.0)
		out.append(Vector2(p.x, p.z))
	return out


## What each plot grows, as the ground draws it (the field shader's map of
## plots, on the ground's material): column along the ring, ring -> use.
func _plot_uses() -> Image:
	var tiles := map.get_node_or_null("Waterworks/Ground")
	if tiles == null:
		return null
	for tile in tiles.get_children():
		var mi := tile as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var m := (mi.material_override if mi.material_override else mi.mesh.surface_get_material(0)) as ShaderMaterial
		if m == null:
			continue
		var tex := m.get_shader_parameter("plot_map") as Texture2D
		if tex != null:
			return tex.get_image()
	return null


## The plots of the first rings, each by what it grows: rail fences and a
## gate round pasture, with a dew pond; stooks in rows on half the grain
## plots (the cut ones) and a wain among them, a scarecrow in the others
## and in the spring corn, with a plough or a harrow left at the edge; a
## sheepfold and a shed on fallow; hurdles and bee skeps by gardens; a
## dry-stone wall and skeps by orchards; boundary stones at corners;
## wayside crosses by the roads from the gate.
func _fields() -> void:
	_find_spawns()
	_index_roads()
	_index_hedges()
	var uses := _plot_uses()
	var skip: Array[AABB] = []
	for name: String in ["FAIRGROUND", "STOCKYARD", "STOCKYARD - Livestock market and slaughter yards_yards"]:
		if _models.has(name):
			skip.append((_models[name] as AABB).grow(25.0))
	var spot := func(kind: String, p: Vector2, turn: float, room: float, more: Array) -> bool:
		var y := _field_spot(p, room)
		if is_nan(y):
			return false
		var at := Transform3D(Basis(Vector3.UP, turn), Vector3(p.x, y, p.y))
		_claim(at, Rect2(-room, -room, room * 2.0, room * 2.0), 3.0)
		_add([kind, at] + more)
		return true
	for ring in FIELD_RINGS:
		var r0 := Land.PLOTS_FROM + ring * Land.PLOT_DEPTH
		var count := maxi(1, int(deg_to_rad(2.0 * Land.PLOT_SECTOR) * (r0 + 0.5 * Land.PLOT_DEPTH) / Land.PLOT_LENGTH))
		for column in count:
			var use := uses.get_pixel(column, ring).r8 if uses != null and column < uses.get_width() else 0
			if use == 0:
				continue
			var inset := Land.PLOT_GAP * 0.5 + 1.0
			var ra := r0 + inset
			var rb := r0 + Land.PLOT_DEPTH - inset
			var b0 := -Land.PLOT_SECTOR + 2.0 * Land.PLOT_SECTOR * column / count
			var b1 := -Land.PLOT_SECTOR + 2.0 * Land.PLOT_SECTOR * (column + 1) / count
			var mid := (b0 + b1) * 0.5
			var centre := _on_ring(mid, (ra + rb) * 0.5, 0.0)
			var inside := false
			for box in skip:
				if box.has_point(Vector3(centre.x, box.get_center().y, centre.z)):
					inside = true
			if inside:
				continue
			var seed := 1000 + ring * 100 + column
			var u := _unit_at(centre, 51)
			# The plot's corners: the inner edge's two, then the outer's.
			var da := rad_to_deg(inset / ra)
			var db := rad_to_deg(inset / rb)
			var inner := _arc(ra, b0 + da, b1 - da)
			var outer := _arc(rb, b1 - db, b0 + db)
			var along := func(bearing: float, radius: float) -> Vector2:
				var q := _on_ring(bearing, radius, 0.0)
				return Vector2(q.x, q.z)
			var facing := -deg_to_rad(mid) + PI * 0.5
			match Land.PLOT_USES[use]:
				"flat_pasture":
					var edge := inner + outer
					edge.append(inner[0])
					var first := true
					for run in _clear_runs(edge):
						# A gate in the first piece, in the middle of its first
						# straight.
						var gates := PackedFloat32Array()
						if first and run[0].distance_to(run[1]) > 8.0:
							gates.append(run[0].distance_to(run[1]) * 0.5)
						first = false
						_add(["fence", run, seed, gates, _line_heights(run)])
					if u < 0.6:
						var p: Vector2 = along.call(mid + (u - 0.3) * (b1 - b0), ra + 30.0)
						if spot.call("dew_pond", p, u * TAU, 3.4, [seed + 1]):
							spot.call("willow", p + Vector2(4.6, 0.0).rotated(u * 9.0), u * 5.0, 1.0, [seed + 2])
				"flat_grain":
					if u < 0.55:
						# Cut: stooks over a strip along the inner edge.
						var span := minf(b1 - b0, rad_to_deg(130.0 / ra)) * 0.5
						var strip := _arc(ra + 5.0, mid - span, mid + span)
						var back := _arc(ra + 62.0, mid + span, mid - span)
						_add(["stooks", strip + back, seed, facing + PI * 0.5, 240, _grid_heights(strip + back)])
						spot.call("wain", along.call(mid + span * 0.7, ra + 20.0), facing + u * 2.0, 3.0, [seed + 1])
					else:
						spot.call("scarecrow", along.call(mid - (b1 - b0) * 0.2, ra + 26.0), facing + PI, 0.8, [seed + 1])
						spot.call("harrow", along.call(mid + (b1 - b0) * 0.3, ra + 2.5), facing + u * 3.0, 1.2, [seed + 2, u > 0.8])
				"flat_spring":
					spot.call("scarecrow", along.call(mid + (b1 - b0) * 0.15, ra + 22.0), facing + PI, 0.8, [seed + 1])
					spot.call("scarecrow", along.call(mid - (b1 - b0) * 0.25, ra + 90.0), facing + PI + 0.6, 0.8, [seed + 2])
					spot.call("plough", along.call(mid - (b1 - b0) * 0.3, ra + 3.0), facing + PI * 0.5 + u, 1.8, [seed + 3])
				"flat_fallow":
					var p: Vector2 = along.call(mid + (u - 0.5) * (b1 - b0) * 0.5, ra + 16.0)
					var ground := _field_spot(p, 4.5)
					if not is_nan(ground):
						_add(["sheepfold", p, Vector2(6.0, 5.0), -facing + u, seed + 1, _grid_heights(PackedVector2Array([p - Vector2(5.0, 5.0), p + Vector2(5.0, 5.0)]), 1.0)])
						_claim(Transform3D(Basis(), Vector3(p.x, ground, p.y)), Rect2(-4.5, -4.5, 9.0, 9.0), 2.0)
					spot.call("shed", along.call(mid + (u - 0.5) * (b1 - b0) * 0.5 + rad_to_deg(14.0 / ra), ra + 12.0), facing, 3.0, [seed + 2])
				"flat_garden":
					for run in _clear_runs(inner, 9.0):
						_add(["hurdles", run, seed, _line_heights(run)])
					spot.call("skeps", along.call(mid - (b1 - b0) * 0.2, ra + 6.0), facing, 1.4, [seed + 1])
					spot.call("shed", along.call(mid + (b1 - b0) * 0.25, ra + 9.0), facing, 3.0, [seed + 2])
				"flat_orchard":
					var first := true
					for run in _clear_runs(inner):
						var gates := PackedFloat32Array()
						if first and run[0].distance_to(run[1]) > 8.0:
							gates.append(run[0].distance_to(run[1]) * 0.5)
						first = false
						_add(["wall", run, seed, gates, _line_heights(run)])
					spot.call("skeps", along.call(mid + (b1 - b0) * 0.2, ra + 7.0), facing, 1.4, [seed + 1])
			if _unit_at(centre, 52) < 0.6:
				spot.call("stone", inner[0] + (inner[0] - Vector2(centre.x, centre.z)).normalized() * 1.2, u * TAU, 0.5, [seed + 9])
	# Crosses by the roads from the gate, some 150 m out.
	var mouth := Vector2(Ramparts.barbican_front(), 0.0)
	var crosses: Array[Vector2] = []
	var a := -70.0
	while a <= 70.0 and crosses.size() < 3:
		for radius: float in [150.0, 170.0, 190.0]:
			var p := mouth + Vector2(radius, 0.0).rotated(deg_to_rad(a))
			var at := Vector3(p.x, 0.0, p.y)
			var apart := true
			for other in crosses:
				if other.distance_to(p) < 60.0:
					apart = false
			if apart and _on_road(at, 5.0) and not _on_road(at, 2.2) and spot.call("cross", p, -deg_to_rad(a) + PI * 0.5, 0.7, [int(a) + 700]):
				crosses.append(p)
				break
		a += 2.0


# --- Boats -------------------------------------------------------------------------

## On the great river where it comes nearest the harbour village: two
## jetties from the bank out to water deep enough, rowing boats on their
## painters at them, a cog and a smack alongside, a barge and a punt off
## the bank, a slipway with a boat hauled out, drying racks, net frames and
## pots on the bank; and a punt on the stream below three of the bridges.
## The ground at (x, z), under the river too (its water is not solid);
## far below where there is none.
func _bed(x: float, z: float) -> float:
	var h := _top(Vector3(x, 300.0, z), 600.0)
	return h if not is_nan(h) else -1000.0


func _boats() -> void:
	_find_spawns()
	var level: float = Land.new().river_level
	_add(["water", Transform3D(Basis(), Vector3(0.0, level, 0.0))])
	var from := Vector3(3480.0, 0.0, 3560.0)
	for spawn in _spawns:
		if spawn.distance_to(Vector3(3480.0, -34.7, 3560.0)) < 5.0:
			from = spawn
	# The nearest bank: the first place, going out from the village, where
	# the land is under the river.
	var best := INF
	var out := Vector3.ZERO
	for k in 72:
		var dir := Vector3(cos(k * TAU / 72.0), 0.0, sin(k * TAU / 72.0))
		var d := 20.0
		while d < 900.0 and _bed(from.x + dir.x * d, from.z + dir.z * d) > level - 0.4:
			d += 3.0
		if d < best:
			best = d
			out = dir
	if best >= 900.0:
		return
	var tangent := Vector3.UP.cross(out)
	# The water's edge `s` m along the bank from there, and how the land
	# lies `d` m out from it.
	var shore := func(s: float) -> Vector3:
		var p := from + out * (best - 60.0) + tangent * s
		var d := 0.0
		while d < 200.0 and _bed(p.x + out.x * d, p.z + out.z * d) > level:
			d += 0.25
		return p + out * d
	var depth := func(edge: Vector3, d: float) -> float:
		return level - float(_bed(edge.x + out.x * d, edge.z + out.z * d))
	var frame := func(p: Vector3, y: float, turn := 0.0) -> Transform3D:
		return Transform3D(Basis(tangent, Vector3.UP, out) * Basis(Vector3.UP, turn), Vector3(p.x, y, p.z))
	var k := 0
	for s: float in [-26.0, 22.0]:
		var edge: Vector3 = shore.call(s)
		# From where the bank is 0.6 m over the water to where it is 1.8 m deep.
		var back := 0.0
		while back < 30.0 and float(depth.call(edge, -back)) > -0.6:
			back += 0.25
		var reach := 2.0
		while reach < 34.0 and float(depth.call(edge, reach)) < 1.8:
			reach += 0.5
		var bays := clampi(ceili((back + reach + 3.0) / 2.0), 5, 20)
		var deep := float(depth.call(edge, bays * 2.0 - back - 1.0))
		_add(["jetty", frame.call(edge - out * back, level + 0.6), bays, -deep - 1.2, back, 2 + k, deep > 1.6])
		k += 1
	# Afloat off the bank, where it is deep enough for each.
	for spec: Array in [["barge", -6.0, 0.9, 3.4], ["punt", 9.0, 0.5, 2.2], ["rowing", 38.0, 0.45, 1.6], ["smack", -44.0, 1.0, 3.0], ["rowing", -58.0, 0.45, 1.6]]:
		var edge: Vector3 = shore.call(spec[1])
		var d := 1.0
		while d < 40.0 and float(depth.call(edge, d - float(spec[3]) * 0.5)) < float(spec[2]):
			d += 0.5
		if d < 40.0:
			_add(["boat", frame.call(edge + out * (d + 0.6), level, rng.randf_range(-0.12, 0.12) + (PI if rng.randf() < 0.5 else 0.0)), spec[0], rng.randf() < 0.4])
	# On the bank: a slipway, a boat pulled up, racks, frames, pots.
	var bank := func(s: float, inland: float) -> Vector3:
		var edge: Vector3 = shore.call(s)
		var p := edge - out * inland
		return Vector3(p.x, _bed(p.x, p.z), p.z)
	var slip: Vector3 = bank.call(4.0, 5.0)
	_add(["slipway", frame.call(slip, slip.y), 9.0, slip.y - level + 0.9, "rowing"])
	var pulled: Vector3 = bank.call(48.0, 1.2)
	_add(["ashore", frame.call(pulled, pulled.y + 0.18, PI * 0.5 + 0.2), "rowing"])
	for spec: Array in [["fish_rack", -14.0, 9.0, 0.1], ["fish_rack", -17.5, 12.0, -0.1], ["net_frame", 12.0, 8.5, 0.0], ["net_frame", 16.5, 10.5, PI],
			["pots", 30.0, 6.0, 0.3], ["pots", -34.0, 6.5, 1.2], ["bollard", -23.5, 2.0, 0.0], ["bollard", 24.5, 2.0, 0.0]]:
		var p: Vector3 = bank.call(spec[1], spec[2])
		var top := _top(p + Vector3.UP * 20.0, 30.0)
		if not is_nan(top) and absf(top - p.y) < 0.3 and space.space_is_free(p + Vector3.UP * 1.6, 1.2):
			_add([spec[0], frame.call(p, p.y, spec[3])])
	# A punt on the stream below each of three bridges near where craft start.
	var rills := map.get_node_or_null("Model/Townlands/flat_rills") as MeshInstance3D
	if rills == null or rills.mesh == null:
		return
	var faces := rills.mesh.get_faces()
	for work: Dictionary in JSON.parse_string(FileAccess.get_file_as_string(WORKS_FILE)):
		if not work.get("id") in ["BRIDGE-3-EAST", "BRIDGE-3-NORTH", "BRIDGE-4-SOUTH"]:
			continue
		var pos := Vector3(work["pos"][0], 0.0, work["pos"][2])
		var stream := Vector3(work["stream"][0], 0.0, work["stream"][2]).normalized()
		var want := pos + stream * 24.0
		# The stream's water there: the middle and the height of its ribbon's
		# corners within 7 m, and how wide they lie across it.
		var sum := Vector3.ZERO
		var n := 0
		var across := Vector2(INF, -INF)
		var side := Vector3.UP.cross(stream)
		for v in faces:
			var q := rills.global_transform * v
			if Vector2(q.x - want.x, q.z - want.z).length() < 7.0:
				sum += q
				n += 1
				var off := (q - want).dot(side)
				across = Vector2(minf(across.x, off), maxf(across.y, off))
		if n < 4 or across.y - across.x < 2.6:
			continue
		var c := want + side * (across.x + across.y) * 0.5
		c.y = sum.y / n
		_add(["boat", Transform3D(Basis(stream, Vector3.UP, side), c + side * ((across.y - across.x) * 0.5 - 1.2)), "punt", false])

