extends RefCounted
## Citadel v2's scenery props, put into the map as it loads: flags on the
## towers, chimney smoke, birds, fires, laundry, house-front dressing,
## building sites, mills, field dressing, boats, and the garrison's gear on
## the walls (the defenders' pieces of the siege family only: no siege
## towers, rams or mantlets, no engines out in the fields).
##
## The pieces are the families of `maps/props/` (each script's header says
## what it is made of and what should be solid). Where each stands is a
## list worked out from v2 itself by tools/build_citadel_v2_props.gd
## (citadel_v2_props_places.gd: it asks v2's colliders where there is room
## and ground, which takes far too long for a map's loading) and stored as
## `PLACES`. Here the list is only read and the pieces made: about half a
## second.
##
## `apply(map)` is called once by citadel_v2.gd, and adds the node "Props":
## one child per family (so each can be left out), the hidden mesh "Solid"
## (what the drone hits: main.gd makes a collider of it with the rest of
## the map; plain boxes, only for the pieces whose headers say so), and
## "Wind", which hands the simulation's wind to every family.
##
## To compare: POLOT_PROPS (or `--props=` on the command line) names the
## families to make, `POLOT_PROPS=flags,smoke`; `none` makes none; not set,
## all of them.
##
## The quality level (quality.gd) thins them: see `LEVELS`. What is solid
## is made and drawn at every level, so that a pilot never hits what a
## lower level would not show; only what cannot be hit is left out.
##
## By night (citadel_v2_night.gd) flames, coals and their glow on the
## ground are brighter (the `lamp` v2 gives every material that has one);
## no fire has a light of its own, so the night's budget of lights and
## shadows is untouched. The birds roost (none are made).

const Quality := preload("res://quality.gd")
const DitherFade := preload("res://maps/dither_fade.gd")
const Flags := preload("res://maps/props/flags.gd")
const Smoke := preload("res://maps/props/smoke.gd")
const Birds := preload("res://maps/props/birds.gd")
const Fire := preload("res://maps/props/fire.gd")
const Siege := preload("res://maps/props/siege.gd")
const Laundry := preload("res://maps/props/laundry.gd")
const Street := preload("res://maps/props/street.gd")
const Works := preload("res://maps/props/works.gd")
const Mills := preload("res://maps/props/mills.gd")
const Fields := preload("res://maps/props/fields.gd")
const Boats := preload("res://maps/props/boats.gd")

const PLACES := "res://maps/citadel_v2/props/places.res"
const FAMILIES: Array[String] = ["flags", "smoke", "birds", "fire", "laundry", "street", "works", "mills", "fields", "boats", "siege"]
## Siege pieces that are a besieger's: never made, whatever the list says.
const ATTACKERS: Array[String] = ["siege_tower", "ram", "mantlet", "trebuchet", "battlement"]

## Per quality level: the share kept of what cannot be hit (smoke, birds,
## washing, small things at the house fronts), how far things are drawn
## (times each family's own range), and whether any of it casts a shadow.
const LEVELS := {
	"high": {"share": 1.0, "reach": 1.0, "shadows": true},
	"medium": {"share": 0.7, "reach": 0.85, "shadows": true},
	"low": {"share": 0.35, "reach": 0.6, "shadows": false},
	"air": {"share": 0.2, "reach": 0.45, "shadows": false},
}
## Light air even in a calm, as the clouds drift in one (main.gd): m/s.
const CALM := Vector3(2.1, 0.0, 1.3)

## The boxes a drone hits, each a unit box's transform (its basis the
## box's three full edges, its origin the middle).
var solids: Array[Transform3D] = []
var level: Dictionary = LEVELS["high"]
var night := false
var map: Node3D
## The node "Props", and the family's own node being filled.
var props: Node3D
var root: Node3D
## Family -> how many pieces were made.
var counts := {}


## The families asked for: all, or those POLOT_PROPS or `--props=` names.
static func wanted() -> PackedStringArray:
	var asked := ""
	var given := OS.has_environment("POLOT_PROPS")
	if given:
		asked = OS.get_environment("POLOT_PROPS")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--props="):
			asked = arg.trim_prefix("--props=")
			given = true
	if not given:
		return PackedStringArray(FAMILIES)
	var out := PackedStringArray()
	for name in asked.split(",", false):
		if name.strip_edges() in FAMILIES:
			out.append(name.strip_edges())
	return out


## Make the props for `map` (Citadel v2, day or night) and add them to it
## as "Props". Returns that node, or null if there is nothing to make.
static func apply(map: Node3D) -> Node3D:
	var families := wanted()
	if families.is_empty() or not ResourceLoader.exists(PLACES):
		return null
	var t0 := Time.get_ticks_msec()
	var store := load(PLACES) as Resource
	var places: Dictionary = store.get_meta("places", {}) if store else {}
	var maker: RefCounted = (load("res://maps/citadel_v2_props.gd") as GDScript).new()
	var props: Node3D = maker.build(map, places, families)
	print("props: %s in %d ms (%d solid boxes)" % [maker.counts, Time.get_ticks_msec() - t0, maker.solids.size()])
	return props


func build(the_map: Node3D, places: Dictionary, families: PackedStringArray) -> Node3D:
	map = the_map
	level = LEVELS.get(Quality.level, LEVELS["high"])
	night = float(map.get_meta("light_level", 1.0)) < 0.5
	props = Node3D.new()
	props.name = "Props"
	map.add_child(props)
	for family in FAMILIES:
		if not family in families or not places.has(family):
			continue
		var list: Array = places[family]
		# Each family's nodes under one of its own name.
		root = Node3D.new()
		root.name = family.capitalize()
		# Drawn, not solid: what a drone hits is in "Solid" alone.
		root.add_to_group("no_collision")
		props.add_child(root)
		call("_" + family, list)
		counts[family] = list.size()
		_finish(root)
	root = props
	_solid_mesh()
	var wind := Wind.new()
	wind.name = "Wind"
	root.add_child(wind)
	var seen := {}
	var blown: Array[ShaderMaterial] = []
	var mills: Array[Node3D] = []
	for node in root.find_children("*", "GeometryInstance3D", true, false):
		for m in _materials_of(node as GeometryInstance3D):
			var sm := m as ShaderMaterial
			if sm == null or sm.shader == null or seen.has(sm):
				continue
			seen[sm] = true
			for uniform: Dictionary in sm.shader.get_shader_uniform_list():
				if uniform["name"] == "wind":
					blown.append(sm)
	var mill_group := root.get_node_or_null("Mills") as Node3D
	if mill_group != null:
		mills.append(mill_group)
	wind.take(blown, mills)
	root.set_meta("counts", counts)
	root.set_meta("solid_boxes", solids.size())
	return root


## Is the thing at `p` kept at this quality level? (For what cannot be hit:
## the same things at every load, fewer on lower levels.)
func _kept(p: Vector3, salt := 0) -> bool:
	var share: float = level["share"]
	if share >= 1.0:
		return true
	var h := hash(Vector3i(roundi(p.x * 10.0), roundi(p.y * 10.0) + salt, roundi(p.z * 10.0)))
	return float(h % 1000) / 1000.0 < share


## A family's nodes, as the map wants them: drawn as far as the quality
## level says, without shadows where it says so, fading at their range's
## ends in the map's own way (dithered, not see-through: dither_fade.gd)
## and, for what is see-through anyway (smoke, flames, glow, water), in
## Godot's.
func _finish(node: Node) -> void:
	var nodes: Array = node.find_children("*", "GeometryInstance3D", true, false)
	if node is GeometryInstance3D:
		nodes.append(node)
	var reach: float = level["reach"]
	# By night only the big things (wall gear, sites, mills) cast shadows:
	# the rest would be drawn again for every lantern that casts one near it.
	var dark := night and not String(node.name) in ["Siege", "Works", "Mills"]
	for g: GeometryInstance3D in nodes:
		if not level["shadows"] or dark:
			g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var begin := g.visibility_range_begin * reach
		var end := g.visibility_range_end * reach
		if begin <= 0.0 and end <= 0.0:
			continue
		g.visibility_range_begin_margin = 0.0
		g.visibility_range_end_margin = 0.0
		g.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
		if _see_through(g):
			g.visibility_range_begin = begin
			g.visibility_range_end = end
			if end > 0.0:
				g.visibility_range_end_margin = minf(end * 0.12, 60.0)
				g.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			continue
		# As kit_lod.gd fades the map's other small things: over 8 % of the
		# range, at least 15 m, either side of each end.
		var band := Vector4.ZERO
		if begin > 0.0:
			band = DitherFade.in_at(begin, maxf(begin * 0.08, 15.0) * 0.5)
		if end > 0.0:
			var half := maxf(end * 0.08, 15.0) * 0.5
			band.z = end - half
			band.w = end + half
		var box := g.global_transform * g.get_aabb()
		DitherFade.setup(g, band, box.get_center())


static func _see_through(g: GeometryInstance3D) -> bool:
	for m in _materials_of(g):
		var sm := m as ShaderMaterial
		if sm != null and sm.shader != null and sm.shader.code.contains("blend_"):
			return true
	return false


static func _materials_of(g: GeometryInstance3D) -> Array[Material]:
	var out: Array[Material] = []
	if g.material_override != null:
		out.append(g.material_override)
		return out
	var mesh: Mesh = null
	if g is MeshInstance3D:
		mesh = (g as MeshInstance3D).mesh
	elif g is MultiMeshInstance3D and (g as MultiMeshInstance3D).multimesh:
		mesh = (g as MultiMeshInstance3D).multimesh.mesh
	if mesh != null:
		for s in mesh.get_surface_count():
			var m := mesh.surface_get_material(s)
			if m != null:
				out.append(m)
	return out


# --- What is solid ---------------------------------------------------------------

## A solid box: its middle's frame and its size.
func _solid(centre: Transform3D, size: Vector3) -> void:
	var b := centre.basis.orthonormalized()
	solids.append(Transform3D(Basis(b.x * size.x, b.y * size.y, b.z * size.z), centre.origin))


## A solid box from `a` to `b`, `wide` across.
func _solid_beam(a: Vector3, b: Vector3, wide: float) -> void:
	var d := b - a
	var y := d.normalized()
	var x := (Vector3.UP if absf(y.y) < 0.9 else Vector3.RIGHT).cross(y).normalized()
	solids.append(Transform3D(Basis(x * wide, d, x.cross(y) * wide), (a + b) * 0.5))


## Every solid box as one hidden mesh, "Solid": main.gd gives the drone a
## collider for it as for any mesh of the map (the props' drawn nodes are
## all in the group "no_collision").
func _solid_mesh() -> void:
	if solids.is_empty():
		return
	var faces := PackedVector3Array()
	faces.resize(solids.size() * 36)
	var n := 0
	for xf in solids:
		var v: Array[Vector3] = []
		for i in 8:
			v.append(xf * Vector3(0.5 if i & 1 else -0.5, 0.5 if i & 2 else -0.5, 0.5 if i & 4 else -0.5))
		for quad: Array in [[0, 1, 3, 2], [4, 6, 7, 5], [0, 4, 5, 1], [2, 3, 7, 6], [0, 2, 6, 4], [1, 5, 7, 3]]:
			for k: int in [0, 1, 2, 0, 2, 3]:
				faces[n] = v[quad[k]]
				n += 1
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = faces
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var solid := MeshInstance3D.new()
	solid.name = "Solid"
	solid.mesh = mesh
	solid.visible = false
	root.add_child(solid)


# --- The wind ---------------------------------------------------------------------

## Hands the wind to everything that moves in it. The map is not told the
## wind; the drone is, after the map is built (main.gd), and can be asked:
## citadel_v2.gd's `colliders_ready` passes the drone on to `follow`. Looked
## at twice a second, set only when it has changed.
class Wind extends Node:
	var drone: Object
	var _materials: Array[ShaderMaterial] = []
	var _mills: Array[Node3D] = []
	var _wind := Vector3.INF
	var _wait := 0.0

	## The materials that take a wind, as they are drawn (the fade's copies,
	## not the families' own), and the mills' groups.
	func take(materials: Array[ShaderMaterial], mills: Array[Node3D]) -> void:
		_materials = materials
		_mills = mills
		blow(CALM)

	func follow(the_drone: Object) -> void:
		drone = the_drone

	func _process(delta: float) -> void:
		_wait -= delta
		if _wait > 0.0 or drone == null or not is_instance_valid(drone):
			return
		_wait = 0.5
		var air: Vector3 = drone.get_wind()
		if air.length() < CALM.length():
			air = CALM if air.length() < 0.05 else air.normalized() * CALM.length()
		blow(air)

	func blow(air: Vector3) -> void:
		if air.is_equal_approx(_wind):
			return
		_wind = air
		for m in _materials:
			m.set_shader_parameter("wind", air)
		# The mills' bodies and caps turn to face it (mills.gd).
		for group in _mills:
			preload("res://maps/props/mills.gd").set_wind(group, air)
			for m in _materials:
				m.set_shader_parameter("wind", air)


## The drone is there (citadel_v2.gd `colliders_ready`): its wind from now on.
static func follow_wind(map: Node, drone: Object) -> void:
	var wind := map.get_node_or_null("Props/Wind")
	if wind != null:
		wind.follow(drone)


# --- Flags -----------------------------------------------------------------------

func _flags(list: Array) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7001
	var flags: RefCounted = Flags.new()
	for e: Array in list:
		var at: Transform3D = e[1]
		var up := at.basis.y.normalized()
		match e[0]:
			"pole":
				var kind: int = e[2]
				var top: Transform3D = flags.add_pole(at, e[4], kind != Flags.SWALLOW, false)
				flags.add_cloth(top, kind, Flags.arms(rng, kind), e[3])
				_solid_beam(at.origin, at.origin + up * (float(e[4]) + 0.14), 0.12)
			"gonfalon":
				flags.add_gonfalon(at, Flags.arms(rng, Flags.GONFALON))
				_solid_beam(at.origin, at.origin + at.basis.z.normalized() * 0.7, 0.1)
			"standing":
				flags.add_standing_gonfalon(at, Flags.arms(rng, Flags.GONFALON_FREE))
				_solid_beam(at.origin, at.origin + up * 5.6, 0.12)
				var bar := at.origin + up * 5.25
				_solid_beam(bar - at.basis.x.normalized() * 0.65, bar + at.basis.x.normalized() * 0.65, 0.1)
	var group: Node3D = flags.commit(root, "Flags")
	# (A finial's shadow is a speck: the poles keep theirs.)
	var finials := group.get_node_or_null("Finials") as GeometryInstance3D
	if finials != null:
		finials.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


# --- Smoke -----------------------------------------------------------------------

func _smoke(list: Array) -> void:
	var cells := {}
	for e: Array in list:
		var mouth: Vector3 = e[1]
		if e[0] != "plume" or not _kept(mouth):
			continue
		# (Squares twice the family's own: seen to 900 m, a quarter the draws.)
		Smoke.add(cells, mouth, e[2], e[3], e[4], e[5], 384.0)
	Smoke.commit(root, cells, "Smoke")


# --- Birds -----------------------------------------------------------------------

func _birds(list: Array) -> void:
	if night:
		return
	var areas := {}
	for e: Array in list:
		var area: int = e[1]
		if not areas.has(area):
			areas[area] = Birds.Flocks.new(9001 + area)
		var flocks: Birds.Flocks = areas[area]
		match e[0]:
			"flock":
				flocks.flock(e[2], e[3], e[4], e[5], e[6], e[7], e[8])
			"perch":
				flocks.perch_row(e[2], e[3], e[4], e[5], e[6], e[7])
	for area: int in areas:
		var mmi: MultiMeshInstance3D = (areas[area] as Birds.Flocks).commit(root, "Birds_%d" % area, 260.0)
		Birds.set_share(mmi, level["share"])


# --- Fire ------------------------------------------------------------------------

func _fire(list: Array) -> void:
	var fires: RefCounted = Fire.new(4001)
	# Larger squares than the family's own: the fires are spread thin, and
	# every square is a draw. No shadows: the ironwork is small, and a
	# square's would be drawn again in every shadow range of the sun.
	# Torches and the rest in the one batch.
	fires.iron = Fire.Soup.new(192.0, 220.0, false)
	fires.small = fires.iron
	for e: Array in list:
		var at: Transform3D = e[1]
		match e[0]:
			"torch":
				fires.wall_torch(at, e[2])
			"brazier":
				fires.brazier(at)
			"cresset":
				fires.cresset(at)
			"beacon":
				fires.beacon(at)
			"forge":
				fires.forge(at)
	for s: Array in fires.solids:
		_solid(s[0], s[1])
	var group: Node3D = fires.commit(root, "Fire", false)
	# By day a flame is lost in the light past 250 m and its glow on the
	# ground past 120 m: only by night are they drawn as far as the family
	# has them (600 and 260 m).
	if not night:
		for node in group.get_children():
			var g := node as GeometryInstance3D
			if g == null:
				continue
			if String(g.name).begins_with("Flames"):
				g.visibility_range_end = 250.0
			elif String(g.name).begins_with("Glow"):
				g.visibility_range_end = 120.0


# --- Siege: the defenders' gear ------------------------------------------------------

func _siege(list: Array) -> void:
	# Two builds: what is big enough for its shadow to be missed (hoardings,
	# the engine, shelters, the stakes before the gate) casts one; the small
	# gear does not (every square of it would be drawn again in each of the
	# sun's shadow ranges).
	var big := Siege.Build.new(5001, 192.0)
	big.mid.reach = 330.0
	big.near = big.mid
	var small := Siege.Build.new(5002, 192.0)
	small.mid.shadows = false
	small.mid.reach = 330.0
	# (Its small bits in the same batch as the rest of it: half the draws.)
	small.near = small.mid
	for e: Array in list:
		var at: Transform3D = e[1]
		if e[0] in ATTACKERS:
			continue
		match e[0]:
			"ballista":
				Siege.ballista(small, at, e[2])
			"bolt_rack":
				Siege.bolt_rack(small, at)
			"bolt_store":
				Siege.bolt_store(small, at)
			"ball_store":
				Siege.ball_store(small, at)
			"cauldron":
				Siege.cauldron(small, at)
			"alarm_bell":
				Siege.alarm_bell(small, at)
			"shelter":
				Siege.shelter(big, at)
			"fire_buckets":
				Siege.fire_buckets(small, at, e[2])
			"water_barrels":
				Siege.water_barrels(small, at, e[2])
			"pavise":
				Siege.pavise(small, at, Siege.PAINTS[int(e[2]) % Siege.PAINTS.size()], e[3])
			"hoarding":
				Siege.hoarding(big, at, e[2])
			"mangonel":
				Siege.mangonel(big, at)
			"stake_row":
				Siege.stake_row(big, at, e[2], e[3])
			"cheval":
				Siege.cheval_de_frise(big, at, e[2])
	for b: Siege.Build in [big, small]:
		for s: Array in b.solids:
			_solid(s[0], s[1])
	root.add_child(Siege.finish(big, "Siege"))
	root.add_child(Siege.finish(small, "Siege_small"))


# --- Laundry ---------------------------------------------------------------------

func _laundry(list: Array) -> void:
	# One batch per 200 m square of ground (a few draws each, left out when
	# out of range).
	var batches := {}
	for e: Array in list:
		var where: Vector3 = (e[1] as Transform3D).origin if e[0] == "awning" else e[1]
		# Lines and poles cannot be hit: fewer on the lower levels. An
		# awning's poles can: always there.
		if e[0] != "awning" and not _kept(where):
			continue
		var key := Vector2i(floori(where.x / 200.0), floori(where.z / 200.0))
		if not batches.has(key):
			batches[key] = Laundry.new_batch(hash(key))
			# Pegs and poles a few centimetres thick: no shadows (the awnings'
			# canvas keeps its own).
			(batches[key] as Laundry.Batch).wood = Laundry.Soup.new(100000.0, Laundry.REACH_AWNING, false)
		var b: Laundry.Batch = batches[key]
		match e[0]:
			"line":
				Laundry.add_line(b, e[1], e[2], e[3])
			"pole":
				var before := b.solids.size()
				Laundry.add_pole(b, e[1], e[2], e[3], e[4], e[5])
				# (A thin pole high over the street is not made solid.)
				b.solids.resize(before)
			"awning":
				Laundry.add_awning(b, e[1], e[2], e[3], e[4])
	for key: Vector2i in batches:
		var b: Laundry.Batch = batches[key]
		for s: Array in b.solids:
			_solid(Transform3D(s[2], s[0]), s[1])
		var group := Laundry.commit(b, root, "Laundry_%d_%d" % [key.x, key.y])
		group.add_to_group("no_collision")
		# All of it to 180 m (the family has the washing to 220 m and the
		# awnings to 250 m): a square of it is five draws.
		for node in group.find_children("*", "GeometryInstance3D", true, false):
			(node as GeometryInstance3D).visibility_range_end = 180.0


# --- House fronts ------------------------------------------------------------------

func _street(list: Array) -> void:
	var bag := Street.new_set()
	# Larger squares than the family's own (every square is a draw, and one
	# more in each of the sun's shadow ranges it reaches): as large as each
	# range lets them be (a thing at a square's corner must still be within
	# the range of the square's middle when the camera is beside it).
	# No shadows: what stands at a house's foot is mostly in the house's
	# own, and every square of it would be drawn again in each of the sun's
	# shadow ranges (64 more shadow draws on average along the streets).
	bag["near"] = Street.Soup.new(160.0, 120.0, false)
	bag["mid"] = Street.Soup.new(192.0, 170.0, false)
	var rng := RandomNumberGenerator.new()
	for e: Array in list:
		var at: Transform3D = e[1]
		if e[0] in ["sign", "scraper", "broom", "rake", "flowers"] and not _kept(at.origin, 3):
			continue
		match e[0]:
			"sign":
				Street.add_sign(bag, at, e[2], Street.SIGN_PAINTS[int(e[3]) % Street.SIGN_PAINTS.size()], e[4], e[5], e[6], e[7])
			"canopy":
				rng.seed = e[4]
				Street.add_canopy(bag, at, e[2], e[3], rng)
			"scraper":
				Street.add_scraper(bag, at, e[2])
			"butt":
				rng.seed = e[3]
				Street.add_butt(bag, at, e[2], rng, e[4])
			"firewood":
				rng.seed = e[4]
				Street.add_firewood(bag, at, e[2], e[3], rng)
			"broom":
				Street.add_broom(bag, at, e[2])
			"rake":
				Street.add_rake(bag, at, e[2])
			"ladder":
				rng.seed = e[3]
				Street.add_ladder(bag, at, e[2], rng)
			"handbarrow":
				rng.seed = e[2]
				Street.add_handbarrow(bag, at, rng)
			"hatch":
				rng.seed = e[2]
				Street.add_cellar_hatch(bag, at, rng)
			"trough":
				rng.seed = e[3]
				Street.add_trough(bag, at, e[2], rng)
			"rail":
				rng.seed = e[2]
				Street.add_hitching_rail(bag, at, rng)
			"block":
				rng.seed = e[2]
				Street.add_mounting_block(bag, at, rng)
			"flowers":
				rng.seed = e[4]
				Street.add_flower_box(bag, at, e[2], e[3], rng)
	for s: Array in bag["solids"]:
		_solid(s[0], s[1])
	Street.commit(bag, root, "Street")


# --- Building sites ------------------------------------------------------------------

func _works(list: Array) -> void:
	var site: RefCounted = Works.new()
	# The far form (standards, the crane's mast and jib, to 650 m) without
	# shadows: the nearer forms cast them.
	site.far = Works.Soup.new(192.0, 650.0, false)
	for e: Array in list:
		match e[0]:
			"scaffold_wall", "unfinished_wall":
				var a: Vector3 = e[1]
				var b: Vector3 = e[2]
				var out: Vector3 = e[6]
				# The side the family counts from the way a to b.
				var side := signf(out.dot(Vector3(-(b.z - a.z), 0.0, b.x - a.x)))
				if e[0] == "scaffold_wall":
					site.scaffold_wall(a, b, e[3], e[4], e[5], side)
				else:
					site.unfinished_wall(a, b, e[3], e[4], e[5], side)
			"scaffold_tower":
				site.scaffold_tower(e[1], e[2], e[3], e[4], e[5])
			"sand_heap":
				site.sand_heap(e[1], e[2])
			_:
				if e[0] in ["crane", "windlass", "lodge", "stone_blocks", "rubble_pile", "timber_stack", "sawpit", "trestle"]:
					site.call(e[0], e[1], e[2])
	var node: Node3D = site.commit(root, "Works")
	node.add_to_group("no_collision")
	for s: Dictionary in node.get_meta("solids", []):
		_solid(s["xf"], s["size"])


# --- Mills -------------------------------------------------------------------------

func _mills(list: Array) -> void:
	var hubs := PackedVector3Array()
	var n := 0
	for e: Array in list:
		var at: Transform3D = e[1]
		# A group of its own for each: the family makes one MultiMesh per
		# piece, and one over mills kilometres apart would be drawn or left
		# out by its middle's distance, not each mill's.
		var builder := Mills.Builder.new()
		match e[0]:
			"post":
				builder.add_post_mill(at, e[2])
				# The trestle, as mills.gd's header gives it; the body and roof
				# (which turn with the wind) as two boxes turned an eighth
				# from one another, near enough whichever way they face.
				_solid(at * Transform3D(Basis(), Vector3(0.0, 0.78, 0.0)), Vector3(6.0, 0.36, 0.36))
				_solid(at * Transform3D(Basis(), Vector3(0.0, 0.98, 0.0)), Vector3(0.36, 0.36, 6.0))
				_solid(at * Transform3D(Basis(), Vector3(0.0, 2.3, 0.0)), Vector3(0.62, 3.4, 0.62))
				for arm: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD]:
					_solid(at * Transform3D(Basis(), arm * 2.75 + Vector3.UP * (0.3 if arm.x != 0.0 else 0.4)), Vector3(0.75, 0.75, 0.75))
					_solid_beam(at * (arm * 2.55 + Vector3.UP * 0.95), at * (arm * 0.3 + Vector3.UP * 3.1), 0.24)
				for turn: float in [0.0, PI * 0.25]:
					_solid(at * Transform3D(Basis(Vector3.UP, turn), Vector3(0.0, 7.0, 0.0)), Vector3(4.3, 6.3, 4.3))
					_solid(at * Transform3D(Basis(Vector3.UP, turn), Vector3(0.0, 10.75, 0.0)), Vector3(4.6, 1.6, 4.6))
			"tower":
				builder.add_tower_mill(at, e[2])
				_solid(at * Transform3D(Basis(), Vector3(0.0, 2.25, 0.0)), Vector3(4.6, 4.5, 4.6))
				_solid(at * Transform3D(Basis(), Vector3(0.0, 6.9, 0.0)), Vector3(3.9, 4.8, 3.9))
				for turn: float in [0.0, PI * 0.25]:
					_solid(at * Transform3D(Basis(Vector3.UP, turn), Vector3(0.0, 10.75, 0.0)), Vector3(4.6, 2.9, 4.6))
			"wheel":
				var rng := RandomNumberGenerator.new()
				rng.seed = e[2]
				builder._add("wheel", at, Mills.Builder._tint(rng), Color(2.0, rng.randf() * TAU, rng.randf_range(6.0, 8.0) * TAU / 60.0, 0.0))
				_solid(at, Vector3(4.9, 4.9, 1.2))
				hubs.append(at.origin)
		builder.commit(root, "Mill_%d" % n)
		n += 1
	_hide_still_wheels(hubs)


## The watermills' wheels that stand still (citadel_works.gd's: two
## cylinders at each hub, in "Dressing/Works") are taken out where a
## turning one now is: their copies shrunk to nothing.
func _hide_still_wheels(hubs: PackedVector3Array) -> void:
	var works := map.get_node_or_null("Dressing/Works")
	if works == null or hubs.is_empty():
		return
	for node in works.find_children("*", "MultiMeshInstance3D", true, false):
		var mmi := node as MultiMeshInstance3D
		var mm := mmi.multimesh
		if mm == null or not mm.mesh is CylinderMesh:
			continue
		var box := mmi.global_transform * mmi.get_aabb()
		var near := false
		for hub in hubs:
			if box.grow(1.0).has_point(hub):
				near = true
		if not near:
			continue
		var f := mm.buffer
		var stride := 12 + (4 if mm.use_colors else 0) + (4 if mm.use_custom_data else 0)
		var changed := false
		for i in mm.instance_count:
			var k := i * stride
			var at := mmi.global_transform * Vector3(f[k + 3], f[k + 7], f[k + 11])
			for hub in hubs:
				if at.distance_to(hub) < 0.6:
					for j: int in [0, 1, 2, 4, 5, 6, 8, 9, 10]:
						f[k + j] = 0.0
					changed = true
		if changed:
			mm.buffer = f


# --- Fields ------------------------------------------------------------------------

func _fields(list: Array) -> void:
	var fields: RefCounted = Fields.new()
	# Larger squares than the family's own, as large as each range allows:
	# from the walls a whole ring of fenced pasture is in view at once, and
	# every square of it is a draw. (A near form and its far form keep the
	# same squares, so that the one is drawn where the other is not.)
	# Shadows from the stooks alone: the rest is spread over so much land
	# that its squares were 22 more shadow draws from anywhere in the city.
	# Far forms to 320 m (fences, stooks) and 1000 m (walls and sheds).
	fields.near = Fields.Batch.new(160.0, 0.0, 140.0, false)
	fields.line_far = Fields.Batch.new(160.0, 140.0, 320.0, false)
	fields.stook = Fields.Batch.new(128.0, 0.0, 100.0, true)
	fields.stook_far = Fields.Batch.new(128.0, 100.0, 320.0, false)
	fields.mid = Fields.Batch.new(192.0, 0.0, 320.0, false)
	fields.far = Fields.Batch.new(192.0, 320.0, 1000.0, false)
	fields.rags = Fields.Batch.new(160.0, 0.0, 160.0, false)
	for e: Array in list:
		match e[0]:
			"fence":
				fields.fence(e[1], _along(e[1], e[4]), e[2], e[3])
			"wall":
				fields.wall(e[1], _along(e[1], e[4]), e[2], e[3])
			"hurdles":
				fields.hurdles(e[1], _along(e[1], e[3]), e[2])
			"stooks":
				# (Not solid: fewer on the lower levels.)
				fields.stooks(e[1], _over(e[5]), e[2], e[3], 6.0, 4.0, 3.0, [], maxi(20, int(float(e[4]) * float(level["share"]))))
			"sheepfold":
				fields.sheepfold(e[1], e[2], e[3], _over(e[5]), e[4])
			"harrow":
				fields.harrow(e[1], e[2], e[3])
			"stone":
				fields.boundary_stone(e[1], e[2])
			"cross":
				fields.wayside_cross(e[1], e[2])
			"scarecrow", "skeps", "plough":
				if _kept((e[1] as Transform3D).origin, 5):
					fields.call(e[0], e[1], e[2])
			"wain", "shed", "willow", "dew_pond":
				fields.call(e[0], e[1], e[2])
	solids.append_array(fields.solids)
	fields.commit(root, "Fields")


## The ground under the line `points` (x, z), as the places' list has it
## every metre along (`heights`): what fields.gd asks for a point on it.
static func _along(points: PackedVector2Array, heights: PackedFloat32Array) -> Callable:
	return func(p: Vector2) -> float:
		var best := INF
		var d := 0.0
		var passed := 0.0
		for i in points.size() - 1:
			var a := points[i]
			var b := points[i + 1]
			var q := Geometry2D.get_closest_point_to_segment(p, a, b)
			var off := q.distance_squared_to(p)
			if off < best:
				best = off
				d = passed + a.distance_to(q)
			passed += a.distance_to(b)
		var k := clampf(d, 0.0, heights.size() - 1.0)
		var i0 := mini(int(k), heights.size() - 2)
		return lerpf(heights[i0], heights[i0 + 1], k - i0) if heights.size() > 1 else heights[0]


## The ground over a box, as the list has it every 2 m (`grid`: corner,
## columns, rows, heights).
static func _over(grid: Array) -> Callable:
	var corner: Vector2 = grid[0]
	var cols: int = grid[1]
	var rows: int = grid[2]
	var heights: PackedFloat32Array = grid[3]
	return func(p: Vector2) -> float:
		var u := clampf((p.x - corner.x) / 2.0, 0.0, cols - 1.001)
		var v := clampf((p.y - corner.y) / 2.0, 0.0, rows - 1.001)
		var i := int(u)
		var j := int(v)
		var top := lerpf(heights[j * cols + i], heights[j * cols + i + 1], u - i)
		var bottom := lerpf(heights[(j + 1) * cols + i], heights[(j + 1) * cols + i + 1], u - i)
		return lerpf(top, bottom, v - j)


# --- Boats -------------------------------------------------------------------------

func _boats(list: Array) -> void:
	var water := -38.0
	for e: Array in list:
		if e[0] == "water":
			water = (e[1] as Transform3D).origin.y
	var harbour: RefCounted = Boats.new(water, 8001)
	var rng: RandomNumberGenerator = harbour.rng
	var tint := func() -> Color:
		var k := rng.randf_range(0.85, 1.12)
		return Color(k * rng.randf_range(0.95, 1.05), k, k * rng.randf_range(0.92, 1.04))
	var first := true
	# Where the harbour is: its first jetty.
	var home := Vector3.ZERO
	for e: Array in list:
		if e[0] == "jetty":
			home = (e[1] as Transform3D).origin
			break
	var away := 0
	for e: Array in list:
		var at: Transform3D = e[1]
		match e[0]:
			"jetty":
				var bays: int = e[2]
				var rings: Array[Vector3] = harbour.jetty(at, bays, 2.4, e[3])
				# Rowing boats on their painters at the rings over the water.
				var moored := 0
				for ring in rings:
					var local := at.affine_inverse() * ring
					if moored >= int(e[5]) or local.z < float(e[4]) + 2.5 or local.z > bays * 2.0 - 5.0:
						continue
					var side := at.basis.x.normalized() * signf(local.x)
					harbour.boat(Boats.ROWING, Boats.moored_at(ring, side, water), tint.call(), rng.randf() < 0.4, true)
					moored += 1
				# A ship alongside its outer end where the river is deep enough:
				# a cog at the first, a smack at the second, bows out.
				if e[6]:
					var down := water - at.origin.y
					if first:
						harbour.boat(Boats.COG, at * Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(-3.95, down, bays * 2.0 - 5.5)), tint.call(), rng.randf() < 0.5)
					else:
						harbour.boat(Boats.SMACK, at * Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(2.65, down, bays * 2.0 - 4.5)), tint.call(), rng.randf() < 0.3)
				first = false
			"boat":
				if at.origin.distance_to(home) > 500.0:
					# A boat on a stream kilometres from the river: a group of
					# its own (the family makes one MultiMesh per kind of boat,
					# and one reaching from here to the river would be in view
					# and in the sun's shadow ranges everywhere between).
					var lone: RefCounted = Boats.new(water, 8100 + away)
					lone.boat(Boats.KINDS.find(e[2]), at, tint.call(), e[3])
					solids.append_array(lone.solids)
					lone.commit(root, "Boats_%d" % away)
					away += 1
				else:
					harbour.boat(Boats.KINDS.find(e[2]), at, tint.call(), e[3])
			"ashore":
				harbour.boat(Boats.KINDS.find(e[2]), at, tint.call(), false, false, false)
			"slipway":
				harbour.slipway(at, e[2], e[3], Boats.KINDS.find(e[4]))
			"fish_rack":
				harbour.fish_rack(at)
			"net_frame":
				harbour.net_frame(at)
			"pots":
				harbour.pots(at)
			"bollard":
				harbour.bollard(at)
	solids.append_array(harbour.solids)
	harbour.commit(root, "Boats")
