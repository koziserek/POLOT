extends RefCounted
## More of the bought kits on the citadel (see citadel_kits.gd; nothing here
## is built without them): towers on the ring walls and either side of the
## gates, banners over the gates, and gardens along the foot of each tier's
## inner wall, where the greybox leaves a strip of bare paving.

const Kits := preload("res://maps/citadel_kits.gd")
const Houses := preload("res://maps/citadel_houses.gd")
const Soup := preload("res://maps/citadel_soup.gd")
const STEP := 35.56
## Outer radius of tiers 1 to 7, and the bearing of the gate through each of
## the walls that stand on those edges (the first is the outer wall's).
const RADIUS := [470.0, 400.0, 335.0, 272.0, 210.0, 150.0, 88.0]
const GATES := [0.0, -45.0, 45.0, -50.0, 52.0, -68.0]

const ASIAN := "res://fab_assets/asian_sanctuary/Prefabs/"
const KINGDOM := "res://fab_assets/fantasy_kingdom_capital_kit/Prefabs/"
const ALPINE := "res://fab_assets/alpine_mountains_villa/Prefabs/"
## Trees of the bought packs: kind -> [models, smallest and biggest (times
## the model's own size), half the width of the trunk at its own size, m].
## A kind whose pack is missing is planted as oak.
const TREES := {
	&"oak": [[Kits.VILLAGE + "Tree_Oak_1", Kits.VILLAGE + "Tree_Oak_2", Kits.VILLAGE + "Tree_Oak_3"], 1.1, 1.6, 0.45],
	&"birch": [[Kits.VILLAGE + "Tree_Birch_1", Kits.VILLAGE + "Tree_Birch_2"], 0.7, 1.0, 0.22],
	&"cherry": [[ASIAN + "SM_Tree_01.tscn"], 0.75, 1.0, 0.3],
	&"olive": [[KINGDOM + "SM_tree_01.tscn"], 0.9, 1.3, 0.35],
	&"great": [[KINGDOM + "SM_tree_02.tscn"], 0.7, 0.95, 0.7],
	&"cypress": [[KINGDOM + "SM_cypress_01.tscn"], 0.9, 1.4, 0.25],
	&"maple": [[ALPINE + "SM_tree_02.tscn"], 1.0, 1.5, 0.25],
}
## Small plants: of the village kit, and finer ones of the kingdom pack.
const GRASSES := [Kits.VILLAGE + "Grass_Clump_1", Kits.VILLAGE + "Grass_Clump_2", Kits.VILLAGE + "Grass_Clump_3",
		KINGDOM + "SM_plant_01_Group.tscn", KINGDOM + "SM_grass_02.tscn", KINGDOM + "SM_plant_ground.tscn"]
const FLOWERS := [Kits.VILLAGE + "Flowers_1", Kits.VILLAGE + "Flowers_2", Kits.VILLAGE + "Flowers_3"]
const BLOOMS := [KINGDOM + "SM_flower_clamp.tscn"]
const BUSHES := [Kits.VILLAGE + "Bush_1", Kits.VILLAGE + "Bush_2"]
const HAZELS := [Kits.VILLAGE + "Shrub_Hazel_1", Kits.VILLAGE + "Shrub_Hazel_2", Kits.VILLAGE + "Shrub_Hazel_3"]

var map: Node3D
var houses: Houses
var life: Node3D
var kits: Kits
var rng := RandomNumberGenerator.new()
var _solids: Node3D
var _beds: SurfaceTool
var _kerbs: SurfaceTool
## Kinds of tree that can be planted: kind -> [models there are, ...].
var _kinds := {}
## Doors, by 4 m squares of the plan, and squares kept clear: [AABB].
var _doors := {}
var _kept: Array[AABB] = []
var trees_planted := 0
## Slits, doorways and their dressing, drawn.
var _drawn: Soup
## Feet of the towers that stand on the tier below their wall.
var _tower_feet: Array[Vector3] = []
var towers_built := 0
var turrets_built := 0


func build(the_map: Node3D, the_houses: Houses, street_life: Node3D) -> void:
	map = the_map
	houses = the_houses
	life = street_life
	kits = houses.kits
	if kits == null:
		return
	rng.seed = 41
	_solids = Node3D.new()
	_solids.name = "Kit_tower_solids"
	(map.get("_dressing") as Node3D).add_child(_solids)
	_drawn = Soup.new(96.0, 420.0, false)
	_build_towers()
	_build_loopholes()
	_build_gardens()
	_drawn.commit(map.get("_dressing") as Node3D, "Wall_openings", houses.prop_mat)


static func _on_ring(bearing: float, radius: float, y: float) -> Vector3:
	var b := deg_to_rad(bearing)
	return Vector3(radius * cos(b), y, -radius * sin(b))


# --- Towers ------------------------------------------------------------------

const TOWER_SIZE := 1.6
const DARK := Color(0.015, 0.015, 0.02)
const IRON := Color(0.05, 0.05, 0.055)

## A turret of the gothic kit on a wall: `storeys` drums of 5 m, a
## machicolated top and a conical slate roof, `size` times the kit's own,
## standing at `foot`. Solid up to the top of its parapet.
func _turret(foot: Vector3, storeys: int, size: float, turn: float) -> void:
	var frame := Transform3D(Basis(Vector3.UP, turn).scaled(Vector3.ONE * size), foot)
	for k in storeys:
		kits.landmark(Kits.GOTHIC + "Tower_Round", frame * Transform3D(Basis(), Vector3(0.0, 5.0 * k, 0.0)))
	kits.landmark(Kits.GOTHIC + "Tower_Round_Top", frame * Transform3D(Basis(), Vector3(0.0, 5.0 * storeys, 0.0)))
	kits.landmark(Kits.GOTHIC + "Spire_Cone", frame * Transform3D(Basis(), Vector3(0.0, 5.0 * storeys + 1.1, 0.0)))
	var tall := (5.0 * storeys + 1.8) * size
	_solid_box(foot + Vector3(0.0, tall * 0.5, 0.0), Vector3(4.6 * size, tall, 4.6 * size), turn)
	kits.shade_drum(foot, 2.45 * size, tall, 10.0 * size)
	# The roof, roughly: two boxes inside the cone.
	_solid_box(foot + Vector3(0.0, tall + 2.0 * size, 0.0), Vector3(3.0 * size, 4.0 * size, 3.0 * size), turn)
	_solid_box(foot + Vector3(0.0, tall + 6.0 * size, 0.0), Vector3(1.2 * size, 4.0 * size, 1.2 * size), turn)


func _solid_box(middle: Vector3, size: Vector3, turn: float) -> void:
	var shape := BoxMesh.new()
	shape.size = size
	var body := MeshInstance3D.new()
	body.mesh = shape
	body.position = middle
	body.rotation.y = turn
	body.visible = false
	_solids.add_child(body)


## A doorway closed by a grille of iron bars, standing at `foot` and looking
## `out`: a dark opening between stone jambs under a lintel.
func _barred_door(foot: Vector3, out: Vector3) -> void:
	var side := Vector3.UP.cross(out)
	_drawn.box(foot + Vector3(0.0, 1.35, 0.0) + out * 0.03, side * 1.5, Vector3(0.0, 2.7, 0.0), out * 0.06, DARK)
	for hand: float in [-1.0, 1.0]:
		_drawn.box(foot + side * hand * 0.92 + Vector3(0.0, 1.45, 0.0) + out * 0.1, side * 0.34, Vector3(0.0, 2.9, 0.0), out * 0.2, Color(0.62, 0.61, 0.58))
	_drawn.box(foot + Vector3(0.0, 2.95, 0.0) + out * 0.12, side * 2.3, Vector3(0.0, 0.4, 0.0), out * 0.24, Color(0.66, 0.65, 0.62))
	_drawn.box(foot + Vector3(0.0, 0.07, 0.0) + out * 0.3, side * 2.0, Vector3(0.0, 0.14, 0.0), out * 0.6, Color(0.5, 0.49, 0.46))
	kits.landmark(Kits.GOTHIC + "Gate_Portcullis", Kits.facing(foot + out * 0.16, out).scaled_local(Vector3(0.5, 0.48, 1.0)))


## A slit to shoot from, in a face looking `out`, its middle at `at`.
func _slit(at: Vector3, out: Vector3) -> void:
	var side := Vector3.UP.cross(out)
	_drawn.box(at + out * 0.02, side * 0.15, Vector3(0.0, 1.25, 0.0), out * 0.05, DARK)
	_drawn.box(at - Vector3(0.0, 0.7, 0.0) + out * 0.04, side * 0.42, Vector3(0.0, 0.12, 0.0), out * 0.1, Color(0.6, 0.59, 0.56))


## A tower against the outer face of wall `k` at `bearing`: it stands on the
## tier below and rises past the wall's top, so that the stair inside it
## joins the two tiers and the wall-walk. Barred doors at its foot, on the
## wall-walk and through the wall on the tier above; slits every 3 m up it
## and round it, wherever there is something to shoot at. False where the
## ground at its foot is taken.
func _tower(k: int, bearing: float) -> bool:
	var thick := 3.0 if k == 6 else 4.0
	var lower := (k - 1) * STEP
	var upper := k * STEP
	var wall_top := upper + (5.0 if k == 6 else 10.0)
	var reach := 2.5 * TOWER_SIZE
	var foot := _on_ring(bearing, RADIUS[k] + 1.2, lower)
	var out := _on_ring(bearing, 1.0, 0.0)
	var before := foot + out * (reach + 1.6)
	if absf(houses.ground_at(before.x, before.z, lower + 0.3) - lower) > 0.5 or not life.clear_at(before, 3.4, 10.0):
		return false
	if houses.near_lap(Vector3(foot.x, wall_top, foot.z), 11.0) or houses.near_lap(Vector3(foot.x, upper, foot.z), 9.0):
		return false
	var storeys := ceili((wall_top + 6.0 - lower) / (5.0 * TOWER_SIZE))
	var frame := Kits.facing(foot, out).scaled_local(Vector3.ONE * TOWER_SIZE)
	for s in storeys:
		# Each drum has one glazed window: they look out in turn.
		kits.landmark(Kits.GOTHIC + "Tower_Round", frame * Transform3D(Basis(Vector3.UP, (s % 3 - 1) * 1.05), Vector3(0.0, 5.0 * s, 0.0)))
	kits.landmark(Kits.GOTHIC + "Tower_Round_Top", frame * Transform3D(Basis(), Vector3(0.0, 5.0 * storeys, 0.0)))
	kits.landmark(Kits.GOTHIC + "Spire_Cone", frame * Transform3D(Basis(), Vector3(0.0, 5.0 * storeys + 1.1, 0.0)))
	var tall := (5.0 * storeys + 1.8) * TOWER_SIZE
	var turn := atan2(out.x, out.z)
	kits.shade_drum(foot, 2.45 * TOWER_SIZE, tall, 10.0 * TOWER_SIZE)
	_solid_box(foot + Vector3(0.0, tall * 0.5, 0.0), Vector3(4.6 * TOWER_SIZE, tall, 4.6 * TOWER_SIZE), turn)
	_solid_box(foot + Vector3(0.0, tall + 2.0 * TOWER_SIZE, 0.0), Vector3(3.0 * TOWER_SIZE, 4.0 * TOWER_SIZE, 3.0 * TOWER_SIZE), turn)
	_solid_box(foot + Vector3(0.0, tall + 6.0 * TOWER_SIZE, 0.0), Vector3(1.2 * TOWER_SIZE, 4.0 * TOWER_SIZE, 1.2 * TOWER_SIZE), turn)
	# Doors: on the tier below, on to the wall-walk either side, and through
	# the wall on the tier above.
	_barred_door(foot + out * reach, out)
	for hand: float in [-1.0, 1.0]:
		var to_walk := out.rotated(Vector3.UP, hand * deg_to_rad(138.0))
		_barred_door(Vector3(foot.x, wall_top, foot.z) + to_walk * reach, to_walk)
	var within := _on_ring(bearing, RADIUS[k] - thick, upper)
	if houses.open_ground(within - out * 1.5, {}, 0.3):
		_barred_door(within, -out)
	# Slits: every 3 m up, 3 m apart round the drum, each ring of them set
	# off from the one below. Below the wall's top only the half that looks
	# out of the city has anything to shoot at.
	var apart := 3.0 / reach
	var level := 0
	var y := lower + 3.4
	while y < lower + 5.0 * storeys * TOWER_SIZE - 1.0:
		var free := y > wall_top + 1.0
		var span := PI if free else deg_to_rad(100.0)
		var count := int(span / apart)
		for i in range(-count, count + 1):
			var angle := (i + (0.5 if level % 2 == 1 else 0.0)) * apart
			if absf(angle) > span:
				continue
			# Not through a door.
			if (y < lower + 4.5 and absf(angle) < 0.4) or (absf(y - wall_top - 1.5) < 2.5 and absf(absf(angle) - deg_to_rad(138.0)) < 0.4):
				continue
			var looks := out.rotated(Vector3.UP, angle)
			_slit(Vector3(foot.x, y, foot.z) + looks * (reach + 0.01), looks)
		y += 3.0
		level += 1
	_tower_feet.append(foot)
	return true


func _build_towers() -> void:
	for k in range(1, 7):
		var thick := 3.0 if k == 6 else 4.0
		var top := k * STEP + (5.0 if k == 6 else 10.0)
		var radius: float = RADIUS[k] - thick * 0.5
		# Along the wall, every 20 degrees, wherever the wall really runs
		# (the keel and the saddle cut it) and clear of its gate.
		for step in 18:
			var bearing := 10.0 + step * 20.0
			if k < 6 and absf(angle_difference(deg_to_rad(bearing), deg_to_rad(GATES[k]))) < deg_to_rad(16.0):
				continue
			# These walls carry the aqueducts: the channel round the south
			# on tier 5's, the arcades south and north-west on tier 3's.
			if (k == 2 or k == 4) and bearing > 180.0:
				continue
			if k == 2 and bearing > 114.0:
				continue
			var placed := false
			for shift: float in [0.0, 3.0, -3.0, 6.0, -6.0]:
				var at := _on_ring(bearing + shift, radius, top)
				var whole := true
				for side: float in [-4.5, 0.0, 4.5]:
					var probe := _on_ring(bearing + shift + rad_to_deg(side / radius), radius, top)
					if absf(houses.ground_at(probe.x, probe.z, top + 0.3) - top) > 0.5:
						whole = false
				if not whole or houses.near_lap(at, 9.0):
					continue
				if _tower(k, bearing + shift):
					placed = true
					towers_built += 1
					break
			if placed:
				continue
			# No room at the foot of the wall: a turret on the wall alone.
			var at := _on_ring(bearing, radius, top)
			var whole := true
			for side: float in [-3.0, 0.0, 3.0]:
				var probe := _on_ring(bearing + rad_to_deg(side / radius), radius, top)
				if absf(houses.ground_at(probe.x, probe.z, top + 0.3) - top) > 0.5:
					whole = false
			if whole and not houses.near_lap(at, 9.0):
				_turret(at - Vector3(0.0, 6.5, 0.0), 2, 1.3, deg_to_rad(bearing))
				turrets_built += 1
		if k == 6:
			continue
		# A taller pair either side of the gate, and banners over it.
		var gate: float = GATES[k]
		var floor_y := k * STEP
		for side: float in [-1.0, 1.0]:
			var bearing := gate + rad_to_deg(side * 9.3 / radius)
			var at := _on_ring(bearing, radius, floor_y)
			if not houses.near_lap(at, 4.0):
				_turret(at - Vector3(0.0, 7.5, 0.0), 4, 1.5, deg_to_rad(bearing))
			var out := _on_ring(gate, 1.0, 0.0)
			var hung := _on_ring(gate + rad_to_deg(side * 3.2 / radius), RADIUS[k] + 0.35, floor_y + 9.6)
			kits.prop(Kits.GOTHIC + ("Banner_Red" if side < 0.0 else "Banner_Blue"), Kits.facing(hung, out).scaled_local(Vector3(2.0, 2.0, 2.0)))
	print("citadel: %d towers down to the tier below, %d turrets on the walls" % [towers_built, turrets_built])


## Slits through every wall for those standing on the ground behind it: one
## every 3 m, a narrow slit in the outer face and the niche it is shot from
## in the inner one.
func _build_loopholes() -> void:
	var made := 0
	# Not the outer wall: citadel_ramparts.gd gives it real slits.
	for k in range(1, 7):
		var thick := 10.0 if k == 0 else (3.0 if k == 6 else 4.0)
		var floor_y := k * STEP
		var top := 30.0 if k == 0 else floor_y + (5.0 if k == 6 else 10.0)
		var count := int(TAU * RADIUS[k] / 3.0)
		for i in count:
			var bearing := 360.0 * i / count
			if k < 6 and absf(angle_difference(deg_to_rad(bearing), deg_to_rad(GATES[k]))) * RADIUS[k] < 8.0:
				continue
			var middle := _on_ring(bearing, RADIUS[k] - thick * 0.5, top)
			if absf(houses.ground_at(middle.x, middle.z, top + 0.3) - top) > 0.5:
				continue
			var out := _on_ring(bearing, 1.0, 0.0)
			var side := Vector3.UP.cross(out)
			_slit(_on_ring(bearing, RADIUS[k], floor_y + 1.6), out)
			# The niche behind it, widening inwards.
			var inside := _on_ring(bearing, RADIUS[k] - thick, floor_y + 1.35)
			_drawn.box(inside - out * 0.02, side * 1.0, Vector3(0.0, 1.9, 0.0), out * 0.05, Color(0.09, 0.085, 0.08))
			_drawn.box(inside - out * 0.05, side * 0.15, Vector3(0.0, 1.25, 0.0), out * 0.04, Color(0.55, 0.62, 0.7))
			made += 1
	print("citadel: %d loopholes" % made)


# --- Gardens -----------------------------------------------------------------

## One tree of `kind` with its foot at `at`, `size` times the usual. Its
## trunk is solid.
func _tree_at(kind: StringName, at: Vector3, size := 1.0) -> void:
	# The cherry is the costliest tree there is to draw (43,000 triangles):
	# on tiers 1 to 5 a plain cheap one stands in its place, a birch among
	# the village houses and a cypress among the gothic ones. Cherries are
	# kept for the two tiers at the top.
	if kind == &"cherry" and at.y < 5.0 * STEP - 2.0:
		kind = &"cypress" if Kits.gothic_at(at) else &"birch"
	# Nothing is planted in the way of the road up through the city.
	if on_the_road(at):
		return
	var spec: Array = TREES[kind]
	var models: Array = _kinds[kind]
	var big: float = rng.randf_range(spec[1], spec[2]) * size
	if models != spec[0]:
		# Planted as an oak: by the oak's measure.
		big = rng.randf_range(TREES[&"oak"][1], TREES[&"oak"][2]) * size * 0.8
	var xf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(big, big * rng.randf_range(0.92, 1.08), big)), at)
	kits.tree(String(models[rng.randi() % models.size()]), xf)
	var wide: float = spec[3] * big * 2.0
	life.call("_solid", Transform3D(Basis(), at), Vector3.ZERO, Vector3(wide, 3.2 * big, wide))
	trees_planted += 1


## `count` of `pieces` dotted over the plot about `c`, `reach` out and
## `spread` along from it.
func _scatter(c: Vector3, soil: float, out: Vector3, along: Vector3, pieces: Array, count: int, small: float, big: float, reach := 3.0, spread := 3.5) -> void:
	for i in count:
		var p := Vector3(c.x, soil, c.z) + out * rng.randf_range(-reach, reach) + along * rng.randf_range(-spread, spread)
		var size := rng.randf_range(small, big)
		kits.prop(String(pieces[rng.randi() % pieces.size()]), Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * size), p))


## May a tree stand at `p`: on open ground, off the roads and the race, not
## in a square and not before a door.
## Is `p` on the city's one road, or close enough to be in a cart's way?
## The road is each tier's main street (10 m wide, right round), the ramp
## from it up to the next gate, the ground before and behind every gate, and
## the court inside the main gate.
func on_the_road(p: Vector3) -> bool:
	var tier := clampi(roundi(p.y / STEP) + 1, 1, 7)
	var flat := Vector2(p.x, p.z)
	var r := flat.length()
	var bearing := rad_to_deg(atan2(-p.z, p.x))
	if tier <= 6 and absf(r - (RADIUS[tier] + 29.0)) < 6.0:
		return true
	if tier == 1 and p.x > 410.0 and absf(p.z) < 47.0:
		return true
	# The gate out of this tier (below) and the gate into the next (above).
	for k: int in [tier - 1, tier]:
		if k < 0 or k > 5:
			continue
		var gate := _on_ring(GATES[k], RADIUS[k] - 2.0, 0.0)
		if Vector2(gate.x - p.x, gate.z - p.z).length() < 16.0:
			return true
	if tier <= 5:
		# The ramp against the cliff of the tier above, up to its gate.
		var gate: float = GATES[tier]
		var side := signf(gate)
		var long := 178.0 if tier <= 3 else 142.0
		var start := gate - side * rad_to_deg((long + 10.0) / (RADIUS[tier] + 5.0))
		var end := gate + side * rad_to_deg(10.0 / RADIUS[tier])
		if r < RADIUS[tier] + 12.5 and bearing > minf(start, end) - 0.5 and bearing < maxf(start, end) + 0.5:
			return true
	return false


func _free_for_tree(p: Vector3, room: float) -> bool:
	if on_the_road(p):
		return false
	if not life.clear_at(p, room, 9.0):
		return false
	# A lot something is built on that is not a house (the smithies).
	for lot: Vector3 in map.get_meta("empty_lots", []):
		if absf(lot.y - p.y) < 2.0 and Vector2(lot.x - p.x, lot.z - p.z).length() < 13.0:
			return false
	for tower in _tower_feet:
		if absf(tower.y - p.y) < 1.0 and Vector2(tower.x - p.x, tower.z - p.z).length() < 9.0:
			return false
	for box in _kept:
		if box.has_point(Vector3(p.x, box.position.y + 0.1, p.z)) and absf(p.y - box.position.y) < 6.0:
			return false
	var cell := Vector2i(floori(p.x / 4.0), floori(p.z / 4.0))
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			for door: Vector3 in _doors.get(cell + Vector2i(dx, dz), []):
				if absf(door.y - p.y) < 3.0 and Vector2(door.x - p.x, door.z - p.z).length() < 4.0:
					return false
	return true


func _build_gardens() -> void:
	_beds = SurfaceTool.new()
	_beds.begin(Mesh.PRIMITIVE_TRIANGLES)
	_kerbs = SurfaceTool.new()
	_kerbs.begin(Mesh.PRIMITIVE_TRIANGLES)
	for kind: StringName in TREES:
		var models: Array = TREES[kind][0]
		var first := String(models[0])
		_kinds[kind] = models if ResourceLoader.exists(first if first.ends_with(".tscn") else first + ".gltf") else TREES[&"oak"][0]
	for door: Array in kits.doors:
		var foot: Vector3 = door[0]
		var cell := Vector2i(floori(foot.x / 4.0), floori(foot.z / 4.0))
		if not _doors.has(cell):
			_doors[cell] = []
		_doors[cell].append(foot)
	var model: Node3D = map.get("model")
	for node: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var n := String(node.name)
		if n.contains("MARKET") or n.contains("SQUARE") or n.contains("-FTN-"):
			_kept.append((node.global_transform * node.get_aabb()).grow(2.0))
	_plant_wall_gardens()
	_plant_city_gardens()
	_plant_streets()
	var dressing: Node3D = map.get("_dressing")
	var grass := MeshInstance3D.new()
	grass.name = "Garden_beds"
	grass.mesh = _beds.commit()
	grass.material_override = map.call("_field_mat", Color(0.10, 0.19, 0.05), 0.0, 0.0)
	grass.add_to_group("no_collision")
	dressing.add_child(grass)
	var kerb := MeshInstance3D.new()
	kerb.name = "Garden_kerbs"
	kerb.mesh = _kerbs.commit()
	kerb.material_override = map.call("_stone_mat", Color(0.80, 0.79, 0.75), Color(0.62, 0.61, 0.58), Vector2(0.8, 0.4), 1.0)
	kerb.add_to_group("no_collision")
	dressing.add_child(kerb)
	print("citadel: %d trees of the packs planted" % trees_planted)


## The strip from 2.5 to 9.5 m out from the foot of each tier's inner wall,
## in plots 8 m long: parks, orchards in blossom, flower gardens, and
## kitchen gardens below or cypress walks above, by stretches of the wall.
func _plant_wall_gardens() -> void:
	for tier in range(1, 7):
		var inner: float = RADIUS[tier]
		var y := (tier - 1) * STEP
		var middle := inner + 6.0
		var count := int(TAU * middle / 8.6)
		var run := 0
		for i in count:
			var bearing := 360.0 * i / count
			var half := rad_to_deg(4.0 / middle)
			var c := _on_ring(bearing, middle, y)
			var free: bool = life.clear_at(c, 3.6, 7.0)
			var corners: Array[Vector3] = []
			for corner: Array in [[-half, 2.5], [half, 2.5], [half, 9.5], [-half, 9.5]]:
				var p := _on_ring(bearing + corner[0], inner + corner[1], y)
				corners.append(p)
				free = free and life.clear_at(p, 0.6, 5.0)
			for tower in _tower_feet:
				if absf(tower.y - y) < 1.0 and Vector2(tower.x - c.x, tower.z - c.z).length() < 10.5:
					free = false
			if not free:
				run = 0
				continue
			run += 1
			var out := _on_ring(bearing, 1.0, 0.0)
			var along := Vector3.UP.cross(out)
			var gothic := Kits.gothic_at(c)
			var kind := int(Houses.ihash(int(bearing / 24.0), tier, 77) * 4.0)
			if run % 9 == 5:
				# A well or a fountain on the paving, with benches.
				kits.prop((Kits.GOTHIC + "Fountain") if gothic else (Kits.VILLAGE + "Well"), Kits.facing(c, out))
				life.call("_solid", Kits.facing(c, out), Vector3.ZERO, Vector3(4.4, 1.0, 4.4) if gothic else Vector3(2.2, 2.6, 2.0))
				for side: float in [-1.0, 1.0]:
					kits.prop((Kits.GOTHIC + "Bench_Stone") if gothic else (Kits.VILLAGE + "Bench"), Kits.facing(c + along * side * 3.3 - out * 1.5, out))
				continue
			_bed(corners, y)
			var soil := y + 0.22
			var heart := Vector3(c.x, soil, c.z)
			# Ivy down the wall behind.
			if Houses.ihash(i, tier, 5) < 0.45:
				var hung := _on_ring(bearing + rng.randf_range(-half, half) * 0.6, inner + 0.18, y + rng.randf_range(7.5, 11.0))
				kits.prop(Kits.GOTHIC + ("Ivy_Wide" if rng.randf() < 0.3 else "Ivy_Wall"), Kits.facing(hung, out).scaled_local(Vector3.ONE * rng.randf_range(1.7, 2.3)))
			match kind:
				0:
					# A park: a big tree and a lesser one over shrubs and flowers.
					_tree_at(&"great" if rng.randf() < 0.25 else (&"olive" if gothic else &"oak"), heart - out * 0.6 + along * rng.randf_range(-2.0, 0.0))
					_tree_at(&"maple" if gothic else &"birch", heart + out * 1.8 + along * rng.randf_range(1.8, 3.2))
					kits.prop(Kits.VILLAGE + "Bench", Kits.facing(Vector3(c.x, y, c.z) + out * 4.1 + along * rng.randf_range(-2.0, 2.0), out))
					_scatter(c, soil, out, along, HAZELS, 2, 0.45, 0.7, 2.4)
					_scatter(c, soil, out, along, BUSHES, 3, 0.5, 0.9)
					_scatter(c, soil, out, along, FLOWERS, 14, 1.0, 1.6)
				1:
					# An orchard: fruit trees in a row, in blossom along
					# some stretches of the wall and in leaf along others.
					var fruit: StringName = &"cherry" if Houses.ihash(int(bearing / 24.0), tier, 9) < 0.5 else &"oak"
					for side: float in [-2.1, 2.1]:
						_tree_at(fruit, heart + along * (side + rng.randf_range(-0.4, 0.4)) + out * rng.randf_range(-0.8, 0.8), 1.0 if fruit == &"cherry" else 0.62)
					_scatter(c, soil, out, along, FLOWERS, 10, 1.0, 1.5)
				2:
					# A flower garden behind a low hedge, about one fine tree.
					for step in 5:
						var p := heart + out * 2.9 + along * (step - 2.0) * 1.7
						kits.prop(Kits.VILLAGE + "Bush_1", Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(0.6, 0.42, 0.6)), p))
					_tree_at(&"maple" if rng.randf() < 0.75 else &"cherry", heart - out * 0.8 + along * rng.randf_range(-1.0, 1.0))
					_scatter(c, soil, out, along, BLOOMS, 7, 0.8, 1.3, 2.2)
					_scatter(c, soil, out, along, FLOWERS, 26, 1.1, 1.8)
				_:
					if gothic:
						# A cypress walk along the wall.
						for step in 3:
							_tree_at(&"cypress", heart - out * 1.6 + along * (step - 1.0) * 2.6)
						_scatter(c, soil, out, along, BUSHES, 4, 0.45, 0.7, 1.0)
						_scatter(c, soil, out, along, BLOOMS, 4, 0.8, 1.2, 2.5)
					else:
						# A kitchen garden: beds of greens and a strip of
						# grain, a nut tree in the corner.
						for step in 2:
							kits.prop(Kits.VILLAGE + ("Field_Crops_4m" if step == 0 else "Field_Wheat_4m"), Kits.facing(heart + along * (step * 3.6 - 1.8) + out * 0.3, out).scaled_local(Vector3(0.82, 1.0, 1.0)))
						kits.prop(String(HAZELS[rng.randi() % 3]), Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * 0.8), heart - out * 2.3 + along * rng.randf_range(-3.0, 3.0)))
			_scatter(c, soil, out, along, GRASSES, 16, 0.8, 1.5)


## The gardens of the greybox, lawns among the houses: groves of trees over
## shrubs. (citadel_plants.gd lays their grass.)
func _plant_city_gardens() -> void:
	for garden: MeshInstance3D in map.get("_gardens"):
		var faces := garden.mesh.get_faces()
		var xf := garden.global_transform
		for t in faces.size() / 3:
			var a := xf * faces[t * 3]
			var b := xf * faces[t * 3 + 1]
			var c := xf * faces[t * 3 + 2]
			if absf((b - a).cross(c - a).normalized().y) < 0.9:
				continue
			var area := (b - a).cross(c - a).length() * 0.5
			var gothic := Kits.gothic_at(a)
			var placed: Array[Vector3] = []
			for k in maxi(int(area / 30.0), 1):
				var p := _point_in(a, b, c)
				if houses.near_lap(p, 8.0):
					continue
				var crowded := false
				for q in placed:
					crowded = crowded or q.distance_to(p) < 4.5
				if crowded:
					continue
				placed.append(p)
				var roll := rng.randf()
				if gothic:
					_tree_at(&"cypress" if roll < 0.5 else (&"olive" if roll < 0.7 else (&"cherry" if roll < 0.8 else &"maple")), p)
				else:
					_tree_at(&"oak" if roll < 0.5 else (&"birch" if roll < 0.78 else (&"cherry" if roll < 0.88 else &"great")), p)
			for k in int(area / 9.0):
				var p := _point_in(a, b, c)
				var roll := rng.randf()
				var pieces: Array = HAZELS if roll < 0.12 else (BUSHES if roll < 0.3 else (BLOOMS if roll < 0.4 else FLOWERS))
				var size := rng.randf_range(0.5, 0.9) if roll < 0.3 else rng.randf_range(0.9, 1.6)
				kits.prop(String(pieces[rng.randi() % pieces.size()]), Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * size), p))


func _point_in(a: Vector3, b: Vector3, c: Vector3) -> Vector3:
	var u := rng.randf()
	var v := rng.randf()
	if u + v > 1.0:
		u = 1.0 - u
		v = 1.0 - v
	return a + (b - a) * u + (c - a) * v


## Is `p` at the side of a street: a house front close by one way, and
## the way left open past it on the other? The middle of a street or a
## square, where people and carts pass, is not.
func _at_street_side(p: Vector3) -> bool:
	for k in 8:
		var way := Vector3(1.0, 0.0, 0.0).rotated(Vector3.UP, k * TAU / 8.0)
		if not houses.open_ground(p + way * 3.4, {}, 0.2) and houses.open_ground(p - way * 3.5, {}, 0.2) and houses.open_ground(p - way * 7.0, {}, 0.2):
			return true
	return false


## Trees along the sides of the streets, before the house fronts and clear
## of their doors, each in a bed of its own cut in the paving. The way down
## the middle is left open.
func _plant_streets() -> void:
	for tier in range(1, 7):
		var y := (tier - 1) * STEP
		var radius: float = RADIUS[tier] + 12.5
		var planted: Array[Vector3] = []
		while radius < RADIUS[tier - 1] - 6.0:
			var count := int(TAU * radius / 4.2)
			for i in count:
				var bearing := 360.0 * (i + 0.5 * (int(radius) % 2)) / count
				# Groves some 25 m across.
				var grove := Houses.ihash(int(bearing * radius / 1400.0), int(radius / 24.0), tier * 13 + 3)
				if grove < 0.07 or rng.randf() < 0.06:
					continue
				var p := _on_ring(bearing + rad_to_deg(rng.randf_range(-1.6, 1.6) / radius), radius + rng.randf_range(-1.6, 1.6), y)
				var crowded := false
				for q in planted:
					crowded = crowded or q.distance_to(p) < 4.6
				if crowded or not _free_for_tree(p, 2.4) or not _at_street_side(p):
					continue
				planted.append(p)
				var out := _on_ring(bearing, 1.0, 0.0)
				var along := Vector3.UP.cross(out)
				var bed: Array[Vector3] = []
				for corner: Array in [[-1.0, -1.0], [1.0, -1.0], [1.0, 1.0], [-1.0, 1.0]]:
					bed.append(p + along * corner[0] * 1.1 + out * corner[1] * 1.1)
				_bed(bed, y)
				var gothic := Kits.gothic_at(p)
				var kind: StringName
				if gothic:
					kind = [&"cypress", &"cypress", &"maple", &"maple" if tier <= 5 else &"olive", &"cherry"][int(grove * 37.0) % 5]
				else:
					kind = [&"oak", &"birch", &"oak", &"birch", &"cherry"][int(grove * 37.0) % 5]
				_tree_at(kind, p + Vector3(0.0, 0.22, 0.0))
				_scatter(p, y + 0.22, out, along, GRASSES, 3, 0.8, 1.2, 0.8, 0.8)
				_scatter(p, y + 0.22, out, along, FLOWERS, 3, 1.0, 1.5, 0.8, 0.8)
			radius += 2.4


## A raised bed of earth on the paving: grass on top, a stone kerb round it.
func _bed(corners: Array[Vector3], y: float) -> void:
	var up := Vector3(0.0, 0.22, 0.0)
	_beds.set_normal(Vector3.UP)
	for k: int in [0, 2, 1, 0, 3, 2, 0, 1, 2, 0, 2, 3]:
		_beds.add_vertex(corners[k] + up)
	var heart := (corners[0] + corners[2]) * 0.5
	for k in 4:
		var a := corners[k]
		var b := corners[(k + 1) % 4]
		var normal := (b - a).cross(Vector3.UP).normalized()
		if normal.dot(a - heart) < 0.0:
			normal = -normal
		# A kerb 0.3 m wide: its face, and its top just above the grass.
		var inset_a := a + (heart - a).normalized() * 0.3
		var inset_b := b + (heart - b).normalized() * 0.3
		var lift := Vector3(0.0, 0.26, 0.0)
		for quad: Array in [[a, a + lift, b + lift, b, normal], [a + lift, inset_a + lift, inset_b + lift, b + lift, Vector3.UP]]:
			_kerbs.set_normal(quad[4])
			for i: int in [0, 1, 2, 0, 2, 3, 0, 2, 1, 0, 3, 2]:
				_kerbs.add_vertex(quad[i])
