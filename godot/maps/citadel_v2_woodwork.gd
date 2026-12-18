extends RefCounted
## Citadel v2's woodwork: wooden things and garden details added to the
## city as it stands, worked out from Citadel v2's own scene and saved as
## the scene `maps/citadel_v2/areas/Woodwork.scn` ("Dressing/Woodwork") by
## `tools/build_citadel_v2_woodwork.gd`. Nothing of it is made as the map
## loads.
##
## - Signposts (the bought kits' own, the village kit's below tier 4 and the
##   gothic kit's above, as citadel_clutter.gd picks its kit) by the main
##   streets, inside every gate and at the foot of every ramp, at the foot
##   of the timber stairs and in the gate court; and notice boards (two
##   posts, a board under a little roof, bills pinned to it) by the gates,
##   the squares and the fountains.
## - The market squares of tiers 2 to 5 (empty until now: the generator's
##   stalls did not go round the cisterns' ramps) get stalls in rows along
##   both sides of the main street that runs through each, leaving the
##   street itself, the ramps down to the cistern and the well head clear:
##   potatoes and grain sold from carts of three sizes and from hand carts,
##   tool sellers (the village kit's rack of smith's tools on a board behind
##   the counter, axes, rakes and spades, a grindstone) and armourers
##   (helmets on the counter, shields on the board, a rack of spears, swords
##   in a barrel, a mail shirt on a stand, an anvil).
## - On the city side of each tower of the outer wall, a wooden balcony
##   outside the window of its top room: planks on joists and knee braces,
##   a railing with a flower box, a roof of shingles on two posts.
## - In the top room of every big tower (the wall's, the gate's and the
##   barbican's), six bunk beds against the plain stretches of wall, and a
##   rug.
## - The hanging gardens (the planted ledges on the saddle's faces,
##   citadel_water.gd) get the ladders and hoists the design brief says they
##   are reached by: for each stretch of ledges, flights of ladders from
##   ledge to ledge outside their lips, zig-zagging (every other one a
##   little along), from the street to the top ledge (on the shaded side,
##   with its glasshouses, each on a landing before a door in the glass),
##   and on the sunny side on up the face to the saddle's top; a hoist cage
##   between two guide posts at the other end, its rope going up to a crane
##   on the saddle's edge (a mast and a jib, worked by a treadwheel where
##   the top has room, else by a windlass; a pulley on the posts where not
##   even the mast fits); and on the ledges water butts, crates and sacks,
##   and bean poles on the sunny side.
##
## Where things go is worked out from what v2 has: what is solid (the
## colliders, as main.gd makes them, asked "is this space free?" and "how
## far down is the ground?"), the small things already standing about (the
## kit props, the street clutter, the garden beds, the houses' doors) and the
## race tracks stored in it (nothing stands within some metres of a gate or
## of the way from one gate to the next). Everything is drawn as kit pieces
## (one multimesh per piece and square of ground, set up by kit_lod.gd with
## the kits' own props) or as stretched boxes and cylinders
## (citadel_soup.gd) with surfaces of wood, iron, cloth, straw... from the
## kits' own textures (`Surface`, shaders/woodwork.gdshader); what a drone
## would hit (stalls, carts, posts, beds, balcony floors and rails,
## ladders and landings, hoist posts, cranes) is solid as plain boxes, the
## rest is not.

const Soup := preload("res://maps/citadel_soup.gd")
const Kits := preload("res://maps/citadel_kits.gd")
const Houses := preload("res://maps/citadel_houses.gd")
const Ramparts := preload("res://maps/citadel_ramparts.gd")
const Towers := preload("res://maps/citadel_towers.gd")
const Water := preload("res://maps/citadel_water.gd")

const STEP := 35.56
## Outer radius of tiers 1 to 7.
const TIER_RADIUS: Array[float] = [470.0, 400.0, 335.0, 272.0, 210.0, 150.0, 88.0]
## Middle of each tier's main street (tiers 1 to 6), as citadel_works.gd.
const STREETS: Array[float] = [429.0, 364.0, 301.0, 239.0, 179.0, 117.0]
## Bearings of gates 2 to 6, each in the wall on the edge of tiers 2 to 6.
const GATES: Array[float] = [-45.0, 45.0, -50.0, 52.0, -68.0]
## Half the width kept clear down a main street where it crosses a square, m.
const LANE := 6.5
## Nothing new stands nearer a gate of a stored track than this (m, level),
## or nearer the straight way from one gate to the next than `LEG_ROOM`.
const GATE_ROOM := 9.0
const LEG_ROOM := 3.0
## The stalls of each market square, in the order they are placed.
const MARKETS := {
	"T2-MARKET": ["tools", "arms", "potatoes", "grain", "tools", "handcart", "arms", "grain", "potatoes", "handcart", "tools", "arms",
			"potatoes", "grain", "arms", "handcart", "tools"],
	"T3-MARKET": ["potatoes", "grain", "handcart", "tools", "potatoes", "arms", "grain", "handcart", "tools", "potatoes", "arms"],
	"T4-SQUARE": ["arms", "grain", "tools", "potatoes", "handcart", "arms", "grain", "tools"],
	"T5-SQUARE": ["arms", "tools", "grain", "arms", "handcart", "potatoes"],
}
## v2's copies of the kits' pieces are named after them: this and the
## piece's name ("medieval_village_kit_glTF_Cart").
const VILLAGE := "medieval_village_kit_glTF_"
const GOTHIC := "gothic_city_kit_glTF_"

## What the drawn things are made of (shaders/woodwork.gdshader): each a
## layer of two texture arrays that tools/build_citadel_v2_woodwork.gd makes
## into SURFACE_DIR from the kits' own textures (as v2's bake copied them
## into maps/citadel_v2/fab/textures/; like them, not in the repository),
## and the leaves from the vegetation's own picture.
enum Surface { WOOD, PLANKS, BOARDS, RED_BOARDS, IRON, STEEL, CANVAS, WOOL, RUG, STRAW, KERNELS, PAPER, LEAVES, CLAY, STONE, SKIN }
const SURFACE_DIR := "res://maps/citadel_v2/fab/woodwork/"
const VK := "medieval_village_kit_glTF_textures_VK_"
const GK := "gothic_city_kit_glTF_textures_GK_"
const LEAVES_PICTURE := "res://maps/vegetation/leaves.png"
## The sprays of leaves.png (four tiles by two) strewn for LEAVES.
const LEAVES_TILES: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 1)]
## In the order of Surface: [colour, relief, roughness (fab textures), the
## part of them used (UV), metres a tile covers (across the grain, along
## it), how metallic].
const SURFACES := [
	# Weathered timber: beams, posts, rails, rungs, handles, single planks.
	[VK + "Timber_BaseColor", VK + "rough_wood_Normal", VK + "rough_wood_Roughness", Rect2(0, 0, 1, 1), Vector2(1.1, 2.8), 0.0],
	# Grey planks side by side (floors of landings and cages, a cart's bed).
	[VK + "Planks_BaseColor", VK + "old_planks_02_Normal", VK + "old_planks_02_Roughness", Rect2(0, 0, 1, 1), Vector2(1.3, 2.6), 0.0],
	# Rough nailed boards (backboards, notice boards, doors, wheels).
	[VK + "Boards_BaseColor", VK + "medieval_wood_Normal", VK + "medieval_wood_Roughness", Rect2(0, 0, 1, 1), Vector2(1.6, 2.4), 0.0],
	# Reddish boards with knots (chests, flower boxes, shields).
	[VK + "Shutter_BaseColor", VK + "wood_shutter_Normal", VK + "wood_shutter_Roughness", Rect2(0, 0, 1, 1), Vector2(1.2, 2.4), 0.0],
	[VK + "Iron_BaseColor", VK + "rusty_metal_02_Normal", VK + "rusty_metal_02_Roughness", Rect2(0, 0, 1, 1), Vector2(0.8, 0.8), 0.35],
	[VK + "SteelBright_BaseColor", VK + "SteelBright_Normal", VK + "SteelBright_Roughness", Rect2(0, 0, 1, 1), Vector2(0.5, 0.5), 0.7],
	# Sackcloth (awnings, sacks, ticking, linen): the weave of the kit's sack.
	[VK + "Sack_BaseColor", VK + "Sack_Normal", VK + "Sack_Roughness", Rect2(0.06, 0.4, 0.88, 0.45), Vector2(0.6, 0.6), 0.0],
	# Wool (blankets, a rug's border).
	[GK + "Bedding_BaseColor", GK + "Bedding_Normal", GK + "Bedding_Roughness", Rect2(0, 0, 1, 1), Vector2(0.6, 0.6), 0.0],
	# A woven pattern of lozenges (a rug's field): the gothic kit's banner.
	[GK + "Banner_RedV14_BaseColor", GK + "Banner_RedV14_Normal", GK + "Banner_RedV14_Roughness", Rect2(0.1, 0.0, 0.8, 1.0), Vector2(1.4, 1.4), 0.0],
	# Straw (rope, baskets).
	[VK + "Thatch_BaseColor", VK + "Thatch_Normal", VK + "Thatch_Roughness", Rect2(0, 0, 1, 1), Vector2(0.7, 0.7), 0.0],
	# Speckled (grain).
	[VK + "ThatchButt_BaseColor", VK + "ThatchButt_Normal", VK + "ThatchButt_Roughness", Rect2(0, 0, 1, 1), Vector2(0.4, 0.4), 0.0],
	# Mottled (bills).
	[VK + "Plaster_BaseColor", VK + "Plaster_Normal", VK + "Plaster_Roughness", Rect2(0, 0, 1, 1), Vector2(0.5, 0.5), 0.0],
	[LEAVES_PICTURE, "", "", Rect2(0, 0, 1, 1), Vector2(0.7, 0.7), 0.0],
	# Fired clay (pots).
	[GK + "PotClay_BaseColor", GK + "PotClay_Normal", GK + "PotClay_Roughness", Rect2(0.0, 0.5, 1.0, 0.5), Vector2(0.5, 0.5), 0.0],
	# Smooth stone (the grindstone).
	[GK + "Headstone_BaseColor", GK + "Headstone_Normal", GK + "Headstone_Roughness", Rect2(0, 0, 1, 1), Vector2(0.8, 0.8), 0.0],
	# Creased (potatoes' skins, leather grips).
	[VK + "Leather_BaseColor", VK + "Leather_Normal", VK + "Leather_Roughness", Rect2(0, 0, 1, 1), Vector2(0.25, 0.25), 0.0],
]
## The ladders up the hanging gardens: their two columns, this far along a
## stretch of ledges from its start and this much further.
const LADDER_AT := 1.4
const LADDER_JOG := 1.7
## Where the random numbers stood when the woodwork's first build came to
## the markets.
const MARKETS_DRAW := -2006214974505520084

## Colours (linear), each a thing's average colour (woodwork.gdshader lays
## its surface's pattern over it): weathered timber about as dark as the
## kits' own, boards a little lighter.
const WOOD := Color(0.11, 0.07, 0.04)
const DARK_WOOD := Color(0.06, 0.04, 0.025)
const TIMBER := Color(0.13, 0.085, 0.045)
const SAWN := Color(0.25, 0.17, 0.09)
const IRON := Color(0.05, 0.05, 0.055)
## Bright steel is a metal: its colour is what it reflects.
const STEEL := Color(0.42, 0.43, 0.45)
const MAIL := Color(0.11, 0.115, 0.125)
const SHINGLE := Color(0.12, 0.10, 0.08)
const SACK := Color(0.42, 0.36, 0.26)
const GRAIN := Color(0.62, 0.46, 0.16)
const POTATO := Color(0.47, 0.34, 0.17)
const PAPER := Color(0.80, 0.77, 0.66)
const LEAF := Color(0.07, 0.15, 0.045)
const ROPE := Color(0.45, 0.38, 0.25)
const STONE := Color(0.55, 0.52, 0.46)
const TICKING := Color(0.30, 0.33, 0.40)
const WOOLS := [Color(0.32, 0.07, 0.05), Color(0.08, 0.13, 0.27), Color(0.10, 0.19, 0.08), Color(0.27, 0.17, 0.08),
		Color(0.36, 0.35, 0.33), Color(0.44, 0.31, 0.10)]
const BLOOMS := [Color(0.62, 0.08, 0.06), Color(0.72, 0.55, 0.08), Color(0.55, 0.20, 0.45), Color(0.80, 0.78, 0.70)]

var map: Node3D
## A Drone holding everything solid in v2, as the game builds it: asked
## where there is room (`space_is_free`) and where the ground is
## (`drop_below`).
var space: Object
var rng := RandomNumberGenerator.new()
## Small things (seen to 150 m, no shadow), the rest (to 330 m) and the
## big works on the saddle (to 650 m), each by squares of ground.
var near: Soup
var mid: Soup
var far: Soup
## Triangles of what is solid.
var solid := PackedVector3Array()
## Kit pieces placed: Mesh -> [Transform3D].
var _placed := {}
## The kit pieces there are: name -> Mesh (from v2's own layers, and what
## the tool has copied in).
var meshes := {}
## Where v2's kit props hang (their square of ground -> position), so that
## new pieces of the same square join them (kit_lod.gd bakes them together).
var _prop_cells := {}
## What already stands about (not solid): 0.5 m cells -> [Vector2(from y, to y)].
var _taken := {}
const CELL := 0.5
## The stored tracks' gates (middle of the opening) and the legs between
## them, by 32 m squares.
var _gates := {}
var _legs := {}
const COURSE_CELL := 32.0
## What was made, by kind; and where: [kind, frame] for each thing.
var counts := {}
var placed: Array = []


## Build it all for the v2 scene `the_map` (in the tree, with nothing of the
## woodwork in it yet) and return the node to save, "Woodwork".
func build(the_map: Node3D, drone: Object, kit_meshes: Dictionary) -> Node3D:
	map = the_map
	space = drone
	# Large squares: the woodwork is spread thin over the city, and every
	# square is a draw (and in the sun's shadow ranges, one more per range).
	near = Soup.new(96.0, 150.0, false)
	mid = Soup.new(192.0, 330.0)
	far = Soup.new(192.0, 650.0)
	_find_meshes()
	for key in kit_meshes:
		meshes[key] = kit_meshes[key]
	_index_props()
	_index_courses()
	rng.seed = 2026
	_towers()
	_hanging_gardens()
	# The markets and the signs go on drawing from where the first build of
	# them had got to here (its ladders drew more), so that they stand as
	# they did whatever the parts before them draw.
	rng.state = MARKETS_DRAW
	_markets()
	_gate_signs()
	_street_signs()
	_square_signs()
	_stair_signs()
	return _commit()


# --- What there is ---------------------------------------------------------------

## The kit pieces v2's props use, by name ("medieval_village_kit_glTF_Cart"),
## and the forge's tool rack and anvil.
func _find_meshes() -> void:
	var props := map.get_node_or_null("Dressing/Kit_props")
	if props:
		for node in props.get_children():
			var mmi := node as MultiMeshInstance3D
			if mmi == null or mmi.multimesh == null or mmi.multimesh.mesh == null:
				continue
			var file := mmi.multimesh.mesh.resource_path.get_file()
			var at := file.find("_ArrayMesh_")
			if at > 0 and not meshes.has(file.left(at)):
				meshes[file.left(at)] = mmi.multimesh.mesh
			_prop_cells[Kits._key(mmi.position)] = mmi.position
	# The forge (citadel_works.gd) is the village kit's, made of its pieces:
	# its rack of tools and its anvil, told by what they are made of.
	var works := map.get_node_or_null("Dressing/Works")
	if works:
		for node in works.find_children("*", "MeshInstance3D", true, false):
			var mesh := (node as MeshInstance3D).mesh
			if mesh == null or not mesh.resource_path.contains("Prefab_Forge"):
				continue
			var names := []
			for s in mesh.get_surface_count():
				var m := mesh.surface_get_material(s)
				names.append(m.resource_name if m else "")
			if names == ["VK_Timber", "VK_ForgedIron", "VK_SteelBright"]:
				meshes[VILLAGE + "Tool_Rack"] = mesh
			elif names == ["VK_Bark", "VK_Woodpile_Ends", "VK_ForgedIron", "VK_SteelBright"]:
				meshes[VILLAGE + "Anvil"] = mesh


## Everything small standing about, by the room it takes: the kit props,
## the street clutter, the garden beds, a step before every door.
func _index_props() -> void:
	var dressing := map.get_node("Dressing")
	for path: String in ["Kit_props", "Kit_trees", "Street_life", "Works", "House_awnings"]:
		var layer := dressing.get_node_or_null(path)
		if layer == null:
			continue
		for node in layer.find_children("*", "MultiMeshInstance3D", true, false):
			var mmi := node as MultiMeshInstance3D
			if mmi.multimesh == null or mmi.multimesh.mesh == null:
				continue
			var box := mmi.multimesh.mesh.get_aabb()
			var tree := path == "Kit_trees"
			if tree:
				# Under a tree's crown things may stand: only its trunk counts.
				box = AABB(Vector3(-0.6, box.position.y, -0.6), Vector3(1.2, box.size.y, 1.2))
			var xf := mmi.global_transform
			for each in _instances(mmi.multimesh):
				_take(xf * each * box)
	for path: String in ["Garden_beds", "Garden_kerbs"]:
		var beds := dressing.get_node_or_null(path) as MeshInstance3D
		if beds == null or beds.mesh == null:
			continue
		var faces := beds.mesh.get_faces()
		var xf := beds.global_transform
		for t in faces.size() / 3:
			var box := AABB(xf * faces[t * 3], Vector3.ZERO).expand(xf * faces[t * 3 + 1]).expand(xf * faces[t * 3 + 2])
			box = box.grow(0.3)
			box.size.y = maxf(box.size.y, 1.0)
			_take(box)
	# Before every door of the kit houses, a step's room kept clear.
	var houses := dressing.get_node_or_null("Kit_houses")
	if houses:
		for node in houses.get_children():
			var mmi := node as MultiMeshInstance3D
			if mmi == null or mmi.multimesh == null or mmi.multimesh.mesh == null:
				continue
			if not mmi.multimesh.mesh.resource_path.get_file().contains("_Door_ArrayMesh"):
				continue
			for each in _instances(mmi.multimesh):
				var xf := mmi.global_transform * each
				var foot := xf * Vector3(1.0, 0.0, 0.0)
				var out := xf.basis.z.normalized()
				var side := Vector3.UP.cross(out)
				for k in 5:
					_take(AABB(foot + out * (0.4 * k) - side * 0.9, Vector3.ZERO).expand(foot + out * (0.4 * k + 0.4) + side * 0.9 + Vector3.UP * 2.6))


## The transforms of a multimesh's instances, read from its buffer (as
## kit_lod.gd reads them: `get_instance_transform` asks the renderer, which
## a tool run --headless does not have).
static func _instances(mm: MultiMesh) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var f := mm.buffer
	var stride := 12 + (4 if mm.use_colors else 0) + (4 if mm.use_custom_data else 0)
	var count := mm.instance_count if mm.visible_instance_count < 0 else mm.visible_instance_count
	if mm.transform_format != MultiMesh.TRANSFORM_3D or f.size() < count * stride:
		return out
	for i in count:
		var n := i * stride
		out.append(Transform3D(Basis(Vector3(f[n], f[n + 4], f[n + 8]), Vector3(f[n + 1], f[n + 5], f[n + 9]), Vector3(f[n + 2], f[n + 6], f[n + 10])),
				Vector3(f[n + 3], f[n + 7], f[n + 11])))
	return out


func _take(box: AABB) -> void:
	if box.size.x > 60.0 or box.size.z > 60.0:
		return
	for cz in range(floori(box.position.z / CELL), floori(box.end.z / CELL) + 1):
		for cx in range(floori(box.position.x / CELL), floori(box.end.x / CELL) + 1):
			var key := Vector2i(cx, cz)
			if not _taken.has(key):
				_taken[key] = []
			_taken[key].append(Vector2(box.position.y, box.end.y))


## Does something already stand in the column at `p` between its height
## and `tall` over it?
func _is_taken(p: Vector3, tall: float) -> bool:
	for span: Vector2 in _taken.get(Vector2i(floori(p.x / CELL), floori(p.z / CELL)), []):
		if span.x < p.y + tall and span.y > p.y + 0.03:
			return true
	return false


## The gates of every track stored in v2, and the ways between them.
func _index_courses() -> void:
	var courses := map.get_node_or_null("Courses")
	if courses == null:
		return
	for course in courses.get_children():
		var points: Array[Vector3] = []
		for marker in course.get_children():
			if marker is Node3D:
				points.append((marker as Node3D).global_position + Vector3.UP * (float(marker.get_meta("lift", 0.0)) + 2.0))
		for i in points.size():
			var p := points[i]
			_bucket(_gates, Rect2(p.x, p.z, 0.0, 0.0).grow(GATE_ROOM + 2.0), p)
			var q := points[(i + 1) % points.size()]
			var rect := Rect2(Vector2(p.x, p.z), Vector2.ZERO).expand(Vector2(q.x, q.z)).grow(LEG_ROOM + 2.0)
			_bucket(_legs, rect, [p, q])


static func _bucket(into: Dictionary, rect: Rect2, item: Variant) -> void:
	for cz in range(floori(rect.position.y / COURSE_CELL), floori(rect.end.y / COURSE_CELL) + 1):
		for cx in range(floori(rect.position.x / COURSE_CELL), floori(rect.end.x / COURSE_CELL) + 1):
			var key := Vector2i(cx, cz)
			if not into.has(key):
				into[key] = []
			into[key].append(item)


## Is anything of `tall` m standing at `p` (its foot), `reach` m round, in
## the way of a stored track?
func _in_course(p: Vector3, reach: float, tall: float) -> bool:
	var key := Vector2i(floori(p.x / COURSE_CELL), floori(p.z / COURSE_CELL))
	var flat := Vector2(p.x, p.z)
	for g: Vector3 in _gates.get(key, []):
		if g.y > p.y - 8.0 and g.y < p.y + tall + 8.0 and Vector2(g.x, g.z).distance_to(flat) < GATE_ROOM + reach:
			return true
	for leg: Array in _legs.get(key, []):
		var a: Vector3 = leg[0]
		var b: Vector3 = leg[1]
		var a2 := Vector2(a.x, a.z)
		var b2 := Vector2(b.x, b.z)
		var t := clampf((flat - a2).dot(b2 - a2) / maxf((b2 - a2).length_squared(), 1e-6), 0.0, 1.0)
		var y := lerpf(a.y, b.y, t)
		if y > p.y - 5.0 and y < p.y + tall + 5.0 and a2.lerp(b2, t).distance_to(flat) < LEG_ROOM + reach:
			return true
	return false


## The ground under `p` (between 0.8 m over it and `deep` under it), or NAN.
func _ground(p: Vector3, deep := 2.0) -> float:
	var drop: float = space.drop_below(p + Vector3.UP * 0.8, deep + 0.8)
	return p.y + 0.8 - drop if drop >= 0.0 else NAN


## Is there room for something standing in the frame `at` over the rectangle
## `area` (local x and z) up to `tall`: level ground under all of it, nothing
## solid in the way, nothing else standing there, no track near?
func _room(at: Transform3D, area: Rect2, tall: float, course_check := true) -> bool:
	var y := at.origin.y
	if course_check:
		var middle := at * Vector3(area.get_center().x, 0.0, area.get_center().y)
		if _in_course(middle, area.size.length() * 0.5, tall):
			return false
	# A first look at its corners, edges and middle, which turns most places
	# away cheaply: nothing standing there, and open to the sky (the first
	# thing solid straight down from well over it is the ground itself:
	# not under a roof, not inside a house's block).
	for fx: float in [0.0, 0.5, 1.0]:
		for fz: float in [0.0, 0.5, 1.0]:
			var p := at * Vector3(area.position.x + area.size.x * fx, 0.0, area.position.y + area.size.y * fz)
			if _is_taken(Vector3(p.x, y, p.z), tall):
				return false
			var over := tall + 6.0
			var drop: float = space.drop_below(Vector3(p.x, y + over, p.z), over + 0.5)
			if drop < 0.0 or absf(drop - over) > 0.12:
				return false
	var step := 0.5
	var nx := maxi(1, ceili(area.size.x / step))
	var nz := maxi(1, ceili(area.size.y / step))
	for i in nx + 1:
		for j in nz + 1:
			var local := Vector3(area.position.x + area.size.x * i / nx, 0.0, area.position.y + area.size.y * j / nz)
			var p := at * local
			var g := _ground(p)
			if is_nan(g) or absf(g - y) > 0.12:
				return false
			if _is_taken(Vector3(p.x, y, p.z), tall):
				return false
	# Solid things: balls up through it.
	var inner := area.grow(-0.3)
	var mx := maxi(1, ceili(inner.size.x / 0.6))
	var mz := maxi(1, ceili(inner.size.y / 0.6))
	for i in mx + 1:
		for j in mz + 1:
			var local := Vector3(inner.position.x + inner.size.x * i / mx, 0.0, inner.position.y + inner.size.y * j / mz)
			var h := 0.45
			while h < tall:
				if not space.space_is_free(at * (local + Vector3.UP * h), 0.32):
					return false
				h += 0.6
	return true


## Mark what has been placed as standing there.
func _claim(at: Transform3D, area: Rect2, tall: float) -> void:
	var box := AABB()
	var first := true
	for corner: Vector2 in [area.position, area.position + Vector2(area.size.x, 0.0), area.end, area.position + Vector2(0.0, area.size.y)]:
		var p := at * Vector3(corner.x, 0.0, corner.y)
		box = AABB(p, Vector3.ZERO) if first else box.expand(p)
		first = false
	box = box.expand(box.position + Vector3.UP * tall)
	_take(box.grow(0.3))


func _count(what: String, at := Transform3D()) -> void:
	counts[what] = int(counts.get(what, 0)) + 1
	if at != Transform3D():
		placed.append([what, at])


# --- Pieces ------------------------------------------------------------------------

func _shade(c: Color, spread := 0.15) -> Color:
	return c * rng.randf_range(1.0 - spread, 1.0 + spread)


## The finish `finish` (citadel_soup.gd's: none, bands, stripes) on the
## surface `s`, as woodwork.gdshader takes them.
static func _skin(s: Surface, finish := Soup.NONE) -> Color:
	return Color(finish.r, finish.g, finish.b, float(s) + 1.0)


## Wooden shingles, `count` courses down a roof (a box whose Y runs down the
## slope and Z through it).
static func _shingles(count: float) -> Color:
	return Color(3.0, count, 0.0, float(Surface.WOOD) + 1.0)


## Rings of mail, on iron.
static func _mail() -> Color:
	return Color(4.0, 0.0, 0.0, float(Surface.IRON) + 1.0)


## A level frame standing at `p`, its Z along `out`.
static func _facing(p: Vector3, out: Vector3) -> Transform3D:
	var z := Vector3(out.x, 0.0, out.z).normalized()
	return Transform3D(Basis(Vector3.UP.cross(z), Vector3.UP, z), p)


static func _on_ring(bearing: float, radius: float, y: float) -> Vector3:
	var b := deg_to_rad(bearing)
	return Vector3(radius * cos(b), y, -radius * sin(b))


## A solid box in the frame `at`: `pos` the middle of its underside.
func _solid(at: Transform3D, pos: Vector3, size: Vector3) -> void:
	var h := size * 0.5
	var c := pos + Vector3(0.0, h.y, 0.0)
	var v := []
	for i in 8:
		v.append(at * (c + Vector3(h.x if i & 1 else -h.x, h.y if i & 2 else -h.y, h.z if i & 4 else -h.z)))
	for quad in [[0, 1, 3, 2], [4, 6, 7, 5], [0, 4, 5, 1], [2, 3, 7, 6], [0, 2, 6, 4], [1, 5, 7, 3]]:
		for k in [0, 1, 2, 0, 2, 3]:
			solid.append(v[quad[k]])


## A solid box from `a` to `b` (its axis), `wide` across.
func _solid_beam(a: Vector3, b: Vector3, wide: float) -> void:
	var d := b - a
	var basis := Basis()
	basis.y = d.normalized()
	basis.x = (Vector3.UP if absf(basis.y.y) < 0.9 else Vector3.RIGHT).cross(basis.y).normalized()
	basis.z = basis.x.cross(basis.y)
	_solid(Transform3D(basis, a), Vector3.ZERO, Vector3(wide, d.length(), wide))


## A kit piece at `xf`; false if v2 has no such piece.
func _kit(piece: String, xf: Transform3D) -> bool:
	var mesh: Mesh = meshes.get(piece)
	if mesh == null:
		return false
	if not _placed.has(mesh):
		_placed[mesh] = []
	_placed[mesh].append(xf)
	return true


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


## A heap of lumps (potatoes) about `centre` in the frame `at`, over
## `half` (x, z) and up to `top` high.
func _heap(at: Transform3D, centre: Vector3, half: Vector2, top: float, color: Color, lumps: int, size: float) -> void:
	near.cyl(at * (centre + Vector3.UP * top * 0.3), at.basis.x * half.x * 1.8, at.basis.y * top * 0.6, at.basis.z * half.y * 1.8, color * 0.7, _skin(Surface.SKIN))
	for i in lumps:
		var fx := rng.randf_range(-1.0, 1.0)
		var fz := rng.randf_range(-1.0, 1.0)
		var h := top * (1.0 - 0.55 * maxf(absf(fx), absf(fz))) * rng.randf_range(0.75, 1.0)
		var p := at * (centre + Vector3(fx * half.x, h, fz * half.y))
		var b := Basis(Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized(), rng.randf() * TAU)
		var s := size * rng.randf_range(0.8, 1.25)
		near.cyl(p, b.x * s, b.y * s * 0.75, b.z * s * 0.9, _shade(color, 0.18), _skin(Surface.SKIN))


# --- Towers: balconies, bunk beds, rugs ---------------------------------------------

## The big towers of the outer wall, as citadel_ramparts.gd builds them:
## [middle, out (u), outer radius, top room's floor, deck, on the city
## side (a balcony)].
func _tower_list() -> Array:
	var out := []
	var bearing := Ramparts.SECTOR
	while bearing < 170.0:
		for b: float in [bearing, -bearing]:
			out.append([Ramparts._p(b, Ramparts.TOWER_AT, 0.0), Ramparts._p(b, 1.0, 0.0), Ramparts.TOWER_RADIUS, _wall_floors(Ramparts.TOWER_FLOOR), true])
		bearing += Ramparts.SECTOR
	var gate := rad_to_deg(asin(Ramparts.GATE_TOWER_OFF / Ramparts.TOWER_AT))
	for b: float in [gate, -gate]:
		out.append([Ramparts._p(b, Ramparts.TOWER_AT, 0.0), Ramparts._p(b, 1.0, 0.0), Ramparts.GATE_TOWER_RADIUS, _wall_floors(Ramparts.GATE_TOWER_FLOOR), true])
	for hand: float in [-1.0, 1.0]:
		out.append([Ramparts._barbican_tower_at(hand), Vector3(1.0, 0.0, 0.0), Ramparts.BARBICAN_TOWER,
				[Ramparts.WALK, Ramparts.BARBICAN_GATEHOUSE, Ramparts.BARBICAN_TOWER_FLOOR], false])
	return out


## The floors above the wall-walk of a tower whose deck is at `deck`, as
## citadel_ramparts.gd's `_tower` lays them.
static func _wall_floors(deck: float) -> Array:
	var floors: Array = [Ramparts.WALK]
	var upper := maxi(1, roundi((deck - Ramparts.WALK) / 5.5))
	for n in range(1, upper + 1):
		floors.append(lerpf(Ramparts.WALK, deck, float(n) / upper))
	return floors


func _towers() -> void:
	for t: Array in _tower_list():
		var centre: Vector3 = t[0]
		var u: Vector3 = t[1]
		var radius: float = t[2]
		var floors: Array = t[3]
		var room: float = floors[-2]
		var deck: float = floors[-1]
		var v := Vector3.UP.cross(u)
		var inner := radius - Ramparts.TOWER_SHELL
		var apothem := inner * cos(PI / 24.0)
		# Which of the 24 pieces of the top room's wall are plain: a ball just
		# behind the inner face touches it where the wall is whole, and is
		# clear of everything in an opening (window, loop, door). (What is
		# solid is surfaces: a ball wholly inside the wall touches nothing.)
		var plain: Array[int] = []
		var window_back := false
		for k in 24:
			var a := TAU * k / 24.0
			var dir := u * cos(a) + v * sin(a)
			var open: bool = space.space_is_free(centre + dir * (apothem + 0.15) + Vector3.UP * (room + 2.0), 0.3)
			if not open:
				plain.append(k)
			elif k == 12:
				window_back = true
		_bunks(centre, u, v, inner, room, deck, plain)
		_rug(centre + Vector3.UP * room, u, inner)
		if t[4] and window_back:
			_balcony(centre, u, radius, room)


## Six bunk beds along the plain pieces of the room's wall, each against one
## piece, where nothing solid (the stair's shaft) is in the way.
func _bunks(centre: Vector3, u: Vector3, v: Vector3, inner: float, room: float, deck: float, plain: Array[int]) -> void:
	var apothem := inner * cos(PI / 24.0)
	var made := 0
	for k in plain:
		if made >= 6:
			break
		var a := TAU * k / 24.0
		var dir := u * cos(a) + v * sin(a)
		var foot := centre + dir * (apothem - 0.08 - 0.47) + Vector3.UP * room
		var at := _facing(foot, -dir)
		# The floor under all of it (not the stair's shaft), and nothing in
		# the way up to its top.
		var fits := deck - room > 2.6
		for x: float in [-0.9, -0.45, 0.0, 0.45, 0.9]:
			for z: float in [-0.35, 0.0, 0.35]:
				if not fits:
					break
				var g := _ground(at * Vector3(x, 0.0, z), 0.6)
				if is_nan(g) or absf(g - room) > 0.05:
					fits = false
				# (The balls kept clear of the wall behind it, 0.55 m back.)
				for h: float in [0.5, 1.2, 1.8]:
					if fits and not space.space_is_free(at * Vector3(x, h, z + 0.1), 0.18):
						fits = false
		if not fits:
			continue
		_bunk(at)
		made += 1
	if made > 0:
		_count("towers with bunk beds")
	counts["bunk beds"] = int(counts.get("bunk beds", 0)) + made


## A bunk bed standing in `at` (its middle on the floor, X along it, Z out
## into the room): two frames on four posts, straw mattresses in ticking,
## blankets and pillows, a guard rail and a ladder to the top, and now and
## then a chest at its foot.
func _bunk(at: Transform3D) -> void:
	var wood := _shade(WOOD * 1.35, 0.1)
	var grain := _skin(Surface.WOOD)
	for sx: float in [-0.97, 0.97]:
		for sz: float in [-0.42, 0.42]:
			near.box_at(at, Vector3(sx, 0.0, sz), Vector3(0.08, 1.82, 0.08), wood, grain)
	for level in 2:
		var y := 0.24 + level * 0.92
		for sz: float in [-0.42, 0.42]:
			near.box_at(at, Vector3(0.0, y, sz), Vector3(1.86, 0.15, 0.05), wood, grain)
		for sx: float in [-0.97, 0.97]:
			near.box_at(at, Vector3(sx, y - 0.04, 0.0), Vector3(0.05, 0.36, 0.8), wood, grain)
		near.box_at(at, Vector3(0.0, y + 0.05, 0.0), Vector3(1.86, 0.03, 0.8), wood * 0.85, _skin(Surface.PLANKS))
		# The mattress, its ticking striped along it.
		near.box(at * Vector3(0.0, y + 0.145, 0.0), at.basis.z * 0.76, at.basis.y * 0.13, at.basis.x * 1.82, _shade(TICKING, 0.06), _skin(Surface.CANVAS, Soup.stripes(7.0)))
		near.box_at(at, Vector3(0.25, y + 0.21, 0.0), Vector3(1.3, 0.05, 0.82), _shade(WOOLS[rng.randi() % WOOLS.size()], 0.1), _skin(Surface.WOOL))
		near.box_at(at, Vector3(-0.7, y + 0.21, 0.0), Vector3(0.36, 0.09, 0.6), _shade(PAPER, 0.05), _skin(Surface.CANVAS))
	# The guard rail along the top bunk, and the ladder up at its foot.
	near.box_at(at, Vector3(-0.3, 1.5, 0.44), Vector3(1.3, 0.06, 0.05), wood, grain)
	near.box_at(at, Vector3(0.35, 1.2, 0.44), Vector3(0.05, 0.36, 0.05), wood, grain)
	for x: float in [0.5, 0.88]:
		near.box_at(at, Vector3(x, 0.0, 0.48), Vector3(0.04, 1.62, 0.04), wood, grain)
	for y: float in [0.55, 0.85, 1.15]:
		near.box_at(at, Vector3(0.69, y, 0.48), Vector3(0.38, 0.035, 0.035), wood, grain)
	if rng.randf() < 0.5:
		near.box_at(at, Vector3(rng.randf_range(-0.4, 0.2), 0.0, 0.76), Vector3(0.78, 0.42, 0.44), _shade(WOOD * 1.6), _skin(Surface.RED_BOARDS, Soup.bands(3.0)))
	_solid(at, Vector3.ZERO, Vector3(2.02, 1.82, 0.92))
	placed.append(["bunk beds", at])


## A rug in the middle of the room: a border, a trim, a field, a medallion
## and bars at its ends, turned at random.
func _rug(floor_middle: Vector3, u: Vector3, inner: float) -> void:
	var turn := rng.randf_range(-0.6, 0.6)
	var at := Transform3D(Basis(Vector3.UP, atan2(u.x, u.z) + turn), floor_middle + u.rotated(Vector3.UP, PI * 0.5) * rng.randf_range(-0.6, 0.6))
	var size := Vector2(rng.randf_range(3.0, 3.8), rng.randf_range(2.0, 2.5)) * (inner / 9.0)
	var border: Color = [Color(0.30, 0.06, 0.04), Color(0.07, 0.10, 0.22), Color(0.22, 0.14, 0.05)][rng.randi() % 3]
	var field: Color = [Color(0.42, 0.10, 0.06), Color(0.12, 0.17, 0.32), Color(0.40, 0.27, 0.08), Color(0.15, 0.22, 0.12)][rng.randi() % 4]
	var trim: Color = [Color(0.55, 0.42, 0.16), Color(0.50, 0.47, 0.40), Color(0.10, 0.16, 0.10)][rng.randi() % 3]
	var wool := _skin(Surface.WOOL)
	var woven := _skin(Surface.RUG)
	near.box_at(at, Vector3.ZERO, Vector3(size.x, 0.012, size.y), border, wool)
	near.box_at(at, Vector3(0.0, 0.012, 0.0), Vector3(size.x - 0.3, 0.004, size.y - 0.3), trim, wool)
	near.box_at(at, Vector3(0.0, 0.016, 0.0), Vector3(size.x - 0.42, 0.004, size.y - 0.42), field, woven)
	near.box_at(at, Vector3(0.0, 0.02, 0.0), Vector3(size.x * 0.34, 0.004, size.y * 0.44), trim, wool)
	near.box_at(at, Vector3(0.0, 0.024, 0.0), Vector3(size.x * 0.26, 0.004, size.y * 0.34), border * 1.3, woven)
	for end: float in [-1.0, 1.0]:
		near.box_at(at, Vector3(end * size.x * 0.36, 0.02, 0.0), Vector3(0.08, 0.004, size.y * 0.6), trim, wool)
	_count("rugs", at)


## A wooden balcony outside the window of the top room on the tower's city
## side: the window's sill is its floor's level.
func _balcony(centre: Vector3, u: Vector3, radius: float, room: float) -> void:
	const W := 3.6
	const D := 1.7
	var face := centre - u * radius * cos(PI / 24.0)
	var at := _facing(face + Vector3.UP * (room + Towers.WINDOW_SILL), -u)
	# Room for it (the wall-walk's parapet, a kit tower...)?
	for x: float in [-1.6, 0.0, 1.6]:
		for z: float in [0.4, 1.4]:
			for h: float in [0.5, 1.5, 2.6]:
				if not space.space_is_free(at * Vector3(x, h, z), 0.25):
					return
	if _in_course(at.origin, 2.5, 3.2):
		return
	var wood := _shade(TIMBER, 0.06)
	var grain := _skin(Surface.WOOD)
	var x := at.basis.x
	var z := at.basis.z
	# Joists into the wall, and a knee brace under each to the wall below.
	for jx: float in [-1.55, 0.0, 1.55]:
		mid.box_at(at, Vector3(jx, -0.26, D * 0.5 - 0.1), Vector3(0.14, 0.18, D + 0.2), wood, grain)
		_beam(mid, at * Vector3(jx, -0.3, D - 0.25), at * Vector3(jx, -1.8, 0.04), x, 0.12, 0.12, wood, grain)
	# Planks along the face.
	for i in 8:
		mid.box_at(at, Vector3(rng.randf_range(-0.03, 0.03), -0.08, 0.11 + i * 0.21), Vector3(W, 0.07, 0.2), _shade(SAWN * 0.75, 0.08), grain)
	# Posts at the corners up to the roof, a rail and balusters round the open sides.
	for sx: float in [-1.74, 1.74]:
		mid.box_at(at, Vector3(sx, 0.0, D - 0.06), Vector3(0.13, 2.62, 0.13), wood, grain)
	var rail := _shade(SAWN * 0.6, 0.05)
	mid.box_at(at, Vector3(0.0, 0.98, D - 0.06), Vector3(W - 0.1, 0.07, 0.08), rail, grain)
	mid.box_at(at, Vector3(0.0, 0.1, D - 0.06), Vector3(W - 0.1, 0.06, 0.06), rail, grain)
	for sx: float in [-1.74, 1.74]:
		mid.box_at(at, Vector3(sx, 0.98, D * 0.5), Vector3(0.08, 0.07, D), rail, grain)
		mid.box_at(at, Vector3(sx, 0.1, D * 0.5), Vector3(0.06, 0.06, D), rail, grain)
	var n := 17
	for i in range(1, n):
		near.box_at(at, Vector3(-1.74 + 3.48 * i / n, 0.16, D - 0.06), Vector3(0.045, 0.82, 0.045), rail, grain)
	for sx: float in [-1.74, 1.74]:
		for i in range(1, 7):
			near.box_at(at, Vector3(sx, 0.16, D * i / 7.0), Vector3(0.045, 0.82, 0.045), rail, grain)
	# The roof: a beam over the posts, shingles from the wall down past it.
	mid.box_at(at, Vector3(0.0, 2.55, D - 0.06), Vector3(W + 0.2, 0.14, 0.12), wood, grain)
	var top := at * Vector3(0.0, 3.05, 0.0)
	var eave := at * Vector3(0.0, 2.6, D + 0.35)
	_beam(mid, top, eave, x, W + 0.5, 0.06, _shade(SHINGLE, 0.08), _shingles(9.0))
	# A flower box on the rail.
	var box_at := Vector3(rng.randf_range(-0.9, 0.9), 1.02, D + 0.08)
	mid.box_at(at, box_at, Vector3(1.3, 0.2, 0.24), _shade(WOOD * 1.3), _skin(Surface.RED_BOARDS))
	for i in 7:
		var bloom: Color = BLOOMS[rng.randi() % BLOOMS.size()]
		near.cyl_at(at, box_at + Vector3(-0.55 + i * 0.18, 0.18, rng.randf_range(-0.04, 0.04)), 0.2, rng.randf_range(0.12, 0.26), _shade(LEAF.lerp(bloom, 0.45), 0.1), _skin(Surface.LEAVES))
	if rng.randf() < 0.6:
		# A pot on the floor in a corner.
		near.cyl_at(at, Vector3(-1.45, 0.0, 0.35), 0.32, 0.3, _shade(Color(0.36, 0.16, 0.08)), _skin(Surface.CLAY))
		near.cyl_at(at, Vector3(-1.45, 0.28, 0.35), 0.42, 0.35, _shade(LEAF * 1.3), _skin(Surface.LEAVES))
	_solid(at, Vector3(0.0, -0.14, D * 0.5), Vector3(W, 0.14, D))
	_solid(at, Vector3(0.0, 0.0, D - 0.06), Vector3(W, 1.06, 0.12))
	for sx: float in [-1.74, 1.74]:
		_solid(at, Vector3(sx, 0.0, D * 0.5), Vector3(0.12, 1.06, D))
		_solid(at, Vector3(sx, 0.0, D - 0.06), Vector3(0.14, 2.62, 0.14))
	_solid(at, Vector3(0.0, 2.55, D * 0.5 + 0.15), Vector3(W + 0.5, 0.5, D + 0.4))
	_count("balconies", at)


# --- The hanging gardens: ladders, hoists, cranes -----------------------------------

func _hanging_gardens() -> void:
	for side: float in [1.0, -1.0]:
		for s: Array in Water.LEDGE_STRETCHES:
			var from: float = s[0]
			var to: float = s[1]
			var ground: float = s[2]
			var levels := Water.ledge_levels(ground)
			if levels.is_empty():
				continue
			_ladders(from, side, ground, levels)
			_hoist(to - 3.4, side, ground, levels)
			_on_ledges(from + 4.5, to - 6.0, side, levels)


## Outside the lips of the ledges (the kerb's outer face), m from the
## saddle's middle.
static func _lip() -> float:
	return Water.SADDLE_HALF + Water.LEDGE_DEPTH


## The way up the ledges of a stretch starting at `from` (x), on one side of
## the saddle (`levels` their floors): a flight of ladders from each ledge
## to the next (8 m), outside their lips, every other one LADDER_JOG along,
## so that the way up zig-zags, a hand's height over the kerb at each top.
## On the sunny side, where the ledges are open, a flight is fixed by iron
## brackets to the lips of the ledge it leaves and of the one it reaches,
## and is stepped onto over the kerb; on the shaded side, where a
## glasshouse stands on each ledge, a flight stands on a landing of boards
## out from the lip, which leads to a door in the glass. The first flight
## starts in the street where its foot has room. On the sunny side ladders
## against the face go on from the top ledge to the saddle's top (two, with
## a landing between, where that is over 10 m). Nothing is made if anything
## is in the way of any of it (a chute, a fall of water, a track).
func _ladders(from: float, side: float, ground: float, levels: Array[float]) -> void:
	var lip := _lip()
	var out := lip + 0.24
	var cols: Array[float] = [from + LADDER_AT, from + LADDER_AT + LADDER_JOG]
	var glass := side < 0.0
	var n := levels.size()
	# [x, rails' middle (m out from the saddle's middle), foot, rails' top,
	# the wall behind (m out), heights of the brackets into it]
	var flights := []
	# [x of the ladder arriving beside it, x of the one leaving it, floor,
	# the wall behind]
	var landings := []
	# The first flight from the street, in whichever column has room at its
	# foot.
	var street := false
	var foot := Vector3.ZERO
	for k in 2:
		foot = Vector3(cols[k], ground, side * out)
		var g := _ground(foot + Vector3.UP * 0.3, 1.5)
		if not is_nan(g) and absf(g - ground) < 0.3 and space.space_is_free(foot + Vector3.UP * 1.2, 0.45) and not _is_taken(foot, 2.0):
			street = true
			if k == 1:
				cols.reverse()
			break
	if street:
		flights.append([cols[0], out, ground, levels[0] + 1.5, lip, [levels[0] - 0.5]])
	for k in range(1, n):
		var below := levels[k - 1]
		if glass:
			flights.append([cols[k % 2], out, below + 0.4, levels[k] + 1.5, lip, [levels[k] - 0.5]])
		else:
			flights.append([cols[k % 2], out, below - 0.9, levels[k] + 1.5, lip, [below - 0.5, levels[k] - 0.5]])
	if glass:
		for k in n:
			landings.append([cols[k % 2], cols[(k + 1) % 2], levels[k] + 0.4, lip])
	else:
		var saddle := _ground(Vector3((cols[0] + cols[1]) * 0.5, Water.SADDLE + 2.0, side * (Water.SADDLE_HALF - 1.5)), 6.0)
		if not is_nan(saddle):
			var face := Water.SADDLE_HALF
			var low := levels[-1]
			var a: float = cols[n % 2]
			var b: float = cols[(n + 1) % 2]
			if saddle - low <= 10.0:
				flights.append([a, face + 0.24, low, saddle + 1.1, face, [low + 2.5, saddle - 0.6]])
			else:
				var half := low + snappedf((saddle - low) * 0.5, 0.3)
				flights.append([a, face + 0.24, low, half + 1.1, face, [low + 2.5, half - 0.6]])
				landings.append([a, b, half, face])
				flights.append([b, face + 0.24, half, saddle + 1.1, face, [half + 2.5, saddle - 0.6]])
	# Is anything in the way of it up the face, or a track along it?
	for f: Array in flights:
		var y: float = f[2] + 1.0
		while y < f[3]:
			var p := Vector3(f[0], y, side * f[1])
			if not space.space_is_free(p + Vector3(0.0, 0.0, side * 0.15), 0.3) or _in_course(p, 1.0, 1.0):
				return
			y += 1.0
	for l: Array in landings:
		for x: float in [l[0], (l[0] + l[1]) * 0.5, l[1]]:
			var p := Vector3(x, l[2] + 0.6, side * (l[3] + 0.45))
			if not space.space_is_free(p, 0.3) or _in_course(p, 1.5, 1.5):
				return
	if flights.is_empty():
		return
	if street:
		_claim(Transform3D(Basis(), foot), Rect2(-0.6, -0.6, 1.2, 1.2), 3.0)
	for f: Array in flights:
		_flight(f, side)
	for l: Array in landings:
		_landing(l, side)
		if glass:
			_door((cols[0] + cols[1]) * 0.5, l[2], side)
	_count("ways up the hanging gardens", Transform3D(Basis(), Vector3(cols[0], flights[0][2], side * out)))
	counts["flights of ladders"] = int(counts.get("flights of ladders", 0)) + flights.size()
	counts["landings"] = int(counts.get("landings", 0)) + landings.size()


## A flight of ladder (see `_ladders`): rails from f[2] to f[3], their
## middle f[1] out at x = f[0]; rungs every 0.3 m up to a hand's height
## under their tops; iron brackets into the wall behind (f[4] out) at the
## heights f[5].
func _flight(f: Array, side: float) -> void:
	var x: float = f[0]
	var z: float = side * f[1]
	var low: float = f[2]
	var high: float = f[3]
	var grain := _skin(Surface.WOOD)
	var rail := _shade(TIMBER, 0.05)
	for dx: float in [-0.24, 0.24]:
		mid.box(Vector3(x + dx, (low + high) * 0.5, z), Vector3(0.08, 0.0, 0.0), Vector3(0.0, high - low, 0.0), Vector3(0.0, 0.0, 0.08), rail, grain)
	var rung := _shade(SAWN * 0.7, 0.05)
	var y := low + 0.3
	while y < high - 0.95:
		near.box(Vector3(x, y, z), Vector3(0.48, 0.0, 0.0), Vector3(0.0, 0.04, 0.0), Vector3(0.0, 0.0, 0.045), rung, grain)
		y += 0.3
	var wall: float = f[4]
	for h: float in f[5]:
		for dx: float in [-0.24, 0.24]:
			near.box(Vector3(x + dx, h, side * (wall + f[1]) * 0.5), Vector3(0.05, 0.0, 0.0), Vector3(0.0, 0.08, 0.0), Vector3(0.0, 0.0, f[1] - wall + 0.05), IRON, _skin(Surface.IRON))
	_solid(Transform3D(Basis(), Vector3(x, low, z)), Vector3.ZERO, Vector3(0.62, high - low, 0.12))


## A landing (see `_ladders`) out from the wall behind (l[3] out: a ledge's
## lip, or the face), its floor at l[2]: boards from beside the ladder
## arriving at x = l[0] to past the one leaving at l[1], on two bearers
## with struts to the wall under them, a rail along its outer edge, open
## where the arriving ladder is stepped off.
func _landing(l: Array, side: float) -> void:
	const DEEP := 0.8
	var dir := signf(l[1] - l[0])
	var x0: float = l[0] + dir * 0.33
	var x1: float = l[1] + dir * 0.42
	var lo := minf(x0, x1)
	var hi := maxf(x0, x1)
	var y: float = l[2]
	var wall: float = l[3]
	var grain := _skin(Surface.WOOD)
	var wood := _shade(TIMBER, 0.05)
	var mid_z := side * (wall + 0.02 + DEEP * 0.5)
	mid.box(Vector3((lo + hi) * 0.5, y - 0.035, mid_z), Vector3(hi - lo, 0.0, 0.0), Vector3(0.0, 0.07, 0.0), Vector3(0.0, 0.0, DEEP), _shade(SAWN * 0.75, 0.08), _skin(Surface.PLANKS))
	for sx: float in [lo + 0.2, hi - 0.2]:
		mid.box(Vector3(sx, y - 0.12, mid_z), Vector3(0.09, 0.0, 0.0), Vector3(0.0, 0.1, 0.0), Vector3(0.0, 0.0, DEEP), wood, grain)
		_beam(mid, Vector3(sx, y - 1.25, side * (wall + 0.05)), Vector3(sx, y - 0.15, side * (wall + DEEP - 0.1)), Vector3.RIGHT, 0.09, 0.09, wood, grain)
	var r0 := lo + (0.6 if dir > 0.0 else 0.0)
	var r1 := hi - (0.0 if dir > 0.0 else 0.6)
	var rz := side * (wall + DEEP - 0.04)
	for rx: float in [r0, r1]:
		mid.box(Vector3(rx, y + 0.5, rz), Vector3(0.07, 0.0, 0.0), Vector3(0.0, 1.0, 0.0), Vector3(0.0, 0.0, 0.07), wood, grain)
	mid.box(Vector3((r0 + r1) * 0.5, y + 1.0, rz), Vector3(r1 - r0 + 0.07, 0.0, 0.0), Vector3(0.0, 0.06, 0.0), Vector3(0.0, 0.0, 0.06), wood, grain)
	near.box(Vector3((r0 + r1) * 0.5, y + 0.5, rz), Vector3(r1 - r0, 0.0, 0.0), Vector3(0.0, 0.05, 0.0), Vector3(0.0, 0.0, 0.05), wood, grain)
	_solid(Transform3D(Basis(), Vector3((lo + hi) * 0.5, y - 0.17, mid_z)), Vector3.ZERO, Vector3(hi - lo, 0.17, DEEP))
	_solid(Transform3D(Basis(), Vector3((r0 + r1) * 0.5, y, rz)), Vector3.ZERO, Vector3(r1 - r0 + 0.1, 1.05, 0.1))


## A plank door in the front of a ledge's glasshouse (which stands on the
## kerb, 0.2 m in from the lip), at x, its sill on the kerb at `sill`: a
## frame, two iron straps and a handle.
func _door(x: float, sill: float, side: float) -> void:
	var z := side * (_lip() - 0.2 + 0.06)
	var grain := _skin(Surface.WOOD)
	var wood := _shade(TIMBER, 0.05)
	mid.box(Vector3(x, sill + 0.93, z), Vector3(0.76, 0.0, 0.0), Vector3(0.0, 1.86, 0.0), Vector3(0.0, 0.0, 0.04), _shade(WOOD * 1.5, 0.1), _skin(Surface.BOARDS))
	for dx: float in [-0.42, 0.42]:
		mid.box(Vector3(x + dx, sill + 0.98, z), Vector3(0.08, 0.0, 0.0), Vector3(0.0, 1.96, 0.0), Vector3(0.0, 0.0, 0.07), wood, grain)
	mid.box(Vector3(x, sill + 1.92, z), Vector3(0.92, 0.0, 0.0), Vector3(0.0, 0.08, 0.0), Vector3(0.0, 0.0, 0.07), wood, grain)
	for h: float in [0.35, 1.5]:
		near.box(Vector3(x - 0.08, sill + h, z + side * 0.025), Vector3(0.55, 0.0, 0.0), Vector3(0.0, 0.05, 0.0), Vector3(0.0, 0.0, 0.012), IRON, _skin(Surface.IRON))
	near.box(Vector3(x + 0.28, sill + 0.95, z + side * 0.035), Vector3(0.03, 0.0, 0.0), Vector3(0.0, 0.12, 0.0), Vector3(0.0, 0.0, 0.03), IRON, _skin(Surface.IRON))


## A hoist at `x`: two guide posts fixed to the lips from the bottom ledge
## (or the street) to over the saddle's edge, a cage hanging between them
## level with a ledge, and its rope up to a crane on the top.
func _hoist(x: float, side: float, ground: float, levels: Array[float]) -> void:
	var lip := _lip()
	var zc := side * (lip + 0.95)
	var saddle := _ground(Vector3(x, Water.SADDLE + 2.0, side * (Water.SADDLE_HALF - 2.5)), 6.0)
	if is_nan(saddle):
		return
	var bottom := levels[0] - 1.2
	var foot := Vector3(x, ground, zc)
	var g := _ground(foot + Vector3.UP * 0.3, 1.5)
	if not is_nan(g) and absf(g - ground) < 0.3 and space.space_is_free(foot + Vector3.UP * 1.2, 0.8) and not _is_taken(foot, 2.0):
		bottom = ground
		_claim(Transform3D(Basis(), foot), Rect2(-1.3, -1.0, 2.6, 2.0), 3.0)
	var top := saddle + 1.2
	# Its shaft clear all the way up?
	var y := bottom + 1.0
	while y < top:
		for dx: float in [-0.8, 0.0, 0.8]:
			if not space.space_is_free(Vector3(x + dx, y, zc), 0.45):
				return
		if _in_course(Vector3(x, y, zc), 1.5, 1.5):
			return
		y += 1.5
	var wood := _shade(TIMBER, 0.05)
	var grain := _skin(Surface.WOOD)
	var rope := _skin(Surface.STRAW)
	for dx: float in [-0.95, 0.95]:
		y = bottom
		while y < top - 0.01:
			var seg := minf(y + Water.LEDGE_EVERY, top)
			far.box(Vector3(x + dx, (y + seg) * 0.5, zc), Vector3(0.18, 0.0, 0.0), Vector3(0.0, seg - y, 0.0), Vector3(0.0, 0.0, 0.18), wood, grain)
			_solid(Transform3D(Basis(), Vector3(x + dx, y, zc)), Vector3.ZERO, Vector3(0.2, seg - y, 0.2))
			y = seg
	# Tied to every lip: arms from the posts back to it, a beam between them
	# against it (behind the cage's way).
	for level in levels:
		for dx: float in [-0.95, 0.95]:
			mid.box(Vector3(x + dx, level - 0.5, side * (lip + 0.5)), Vector3(0.12, 0.0, 0.0), Vector3(0.0, 0.14, 0.0), Vector3(0.0, 0.0, 1.0), wood, grain)
		mid.box(Vector3(x, level - 0.5, side * (lip + 0.08)), Vector3(1.9, 0.0, 0.0), Vector3(0.0, 0.14, 0.0), Vector3(0.0, 0.0, 0.12), wood, grain)
	# The cage, at the third ledge from the top, with a crate on it.
	var at_level: float = levels[maxi(0, levels.size() - 3)]
	var cage := Transform3D(Basis(), Vector3(x, at_level + 0.42, zc))
	mid.box_at(cage, Vector3.ZERO, Vector3(1.5, 0.08, 1.25), _shade(SAWN * 0.8), _skin(Surface.PLANKS))
	for cx: float in [-0.72, 0.72]:
		for cz: float in [-0.58, 0.58]:
			near.box_at(cage, Vector3(cx, 0.0, cz), Vector3(0.06, 1.05, 0.06), wood, grain)
			_rod(near, cage * Vector3(cx, 1.0, cz), cage * Vector3(0.0, 2.3, 0.0), 0.025, ROPE, rope)
	# A rail round it, open on the side towards the ledges.
	near.box_at(cage, Vector3(0.0, 1.0, side * 0.58), Vector3(1.5, 0.06, 0.06), wood, grain)
	for cx: float in [-0.72, 0.72]:
		near.box_at(cage, Vector3(cx, 1.0, 0.0), Vector3(0.06, 0.06, 1.2), wood, grain)
	near.cyl_at(cage, Vector3(0.0, 2.3, 0.0), 0.16, 0.08, IRON, _skin(Surface.IRON))
	if not _kit(VILLAGE + "Crate", cage * Transform3D(Basis(Vector3.UP, rng.randf_range(-0.3, 0.3)), Vector3(0.1, 0.08, 0.0))):
		mid.box_at(cage, Vector3(0.0, 0.08, 0.0), Vector3(0.7, 0.55, 0.7), _shade(WOOD * 1.5), _skin(Surface.BOARDS, Soup.bands(4.0)))
	_solid(cage, Vector3(0.0, -0.08, 0.0), Vector3(1.5, 1.15, 1.25))
	# The crane on the saddle's edge: a mast at the edge and a jib out over
	# the shaft with a pulley at its tip, worked by a treadwheel behind it
	# where the top has room for one (by a windlass where it has not). Where
	# not even the mast fits, the rope runs over a pulley on a beam across
	# the posts' heads.
	var deck := saddle
	var mast := Vector3(x, deck, side * (Water.SADDLE_HALF - 0.9))
	var jib_root := Vector3(x, deck + 4.7, side * (Water.SADDLE_HALF - 3.6))
	var jib_tip := Vector3(x, deck + 4.55, zc)
	var crane := true
	for p: Vector3 in [mast + Vector3.UP * 1.0, mast + Vector3.UP * 3.0, jib_root, (jib_root + jib_tip) * 0.5, jib_tip]:
		if not space.space_is_free(p, 0.35):
			crane = false
	if not crane:
		mid.box(Vector3(x, top - 0.1, zc), Vector3(2.2, 0.0, 0.0), Vector3(0.0, 0.2, 0.0), Vector3(0.0, 0.0, 0.2), wood, grain)
		near.cyl(Vector3(x, top - 0.45, zc), Vector3(0.0, 0.4, 0.0), Vector3(0.12, 0.0, 0.0), Vector3(0.0, 0.0, 0.4), wood, _skin(Surface.BOARDS))
		_rope(x, zc, at_level + 2.75, top - 0.45)
		_count("hoists with a pulley on their posts", Transform3D(Basis(), Vector3(x, top, zc)))
		return
	far.box(mast + Vector3.UP * 2.45, Vector3(0.26, 0.0, 0.0), Vector3(0.0, 4.9, 0.0), Vector3(0.0, 0.0, 0.26), wood, grain)
	_beam(far, jib_root, jib_tip, Vector3.RIGHT, 0.22, 0.26, wood, grain)
	_beam(far, mast + Vector3.UP * 1.4, jib_root.lerp(jib_tip, 0.62) - Vector3.UP * 0.15, Vector3.RIGHT, 0.14, 0.14, wood, grain)
	_beam(far, mast + Vector3.UP * 4.9, jib_tip, Vector3.RIGHT, 0.04, 0.04, ROPE, rope)
	near.cyl(jib_tip - Vector3.UP * 0.3, Vector3(0.0, 0.5, 0.0), Vector3(0.14, 0.0, 0.0), Vector3(0.0, 0.0, 0.5), wood, _skin(Surface.BOARDS))
	_rope(x, zc, at_level + 2.75, deck + 4.25)
	_solid(Transform3D(Basis(), mast), Vector3.ZERO, Vector3(0.3, 4.9, 0.3))
	_solid_beam(jib_root, jib_tip, 0.3)
	var wheel_z := side * (Water.SADDLE_HALF - 3.6)
	var hub := Vector3(x, deck + 2.15, wheel_z)
	var wheel := true
	for p: Vector3 in [hub, hub + Vector3(1.3, 0.0, 0.0), hub - Vector3(1.3, 0.0, 0.0), hub + Vector3(0.0, 0.0, side * 1.6), hub - Vector3(0.0, 0.0, side * 1.6), hub - Vector3(0.0, 1.2, 0.0)]:
		if not space.space_is_free(p, 0.6):
			wheel = false
	if not wheel:
		# A windlass at the mast's foot: a drum on two trestles, a crank each end.
		var drum := Vector3(x, deck + 0.85, side * (Water.SADDLE_HALF - 2.0))
		_rod(mid, drum - Vector3(0.7, 0.0, 0.0), drum + Vector3(0.7, 0.0, 0.0), 0.36, _shade(SAWN * 0.8), _skin(Surface.WOOD, Soup.bands(6.0)))
		for dx: float in [-0.8, 0.8]:
			mid.box(Vector3(x + dx, deck + 0.45, drum.z), Vector3(0.12, 0.0, 0.0), Vector3(0.0, 0.9, 0.0), Vector3(0.0, 0.0, 0.7), wood, grain)
			near.box(drum + Vector3(dx * 1.12, -0.2, 0.0), Vector3(0.04, 0.0, 0.0), Vector3(0.0, 0.45, 0.0), Vector3(0.0, 0.0, 0.05), IRON, _skin(Surface.IRON))
		_beam(near, drum, jib_root + (jib_tip - jib_root) * 0.25, Vector3.RIGHT, 0.04, 0.04, ROPE, rope)
		_solid(Transform3D(Basis(), drum - Vector3.UP * 0.85), Vector3.ZERO, Vector3(1.8, 1.1, 0.8))
		_count("hoists with a windlass crane", Transform3D(Basis(), drum))
		return
	far.cyl(hub, Vector3(0.0, 3.7, 0.0), Vector3(1.15, 0.0, 0.0), Vector3(0.0, 0.0, 3.7), _shade(SAWN * 0.85), _skin(Surface.PLANKS))
	far.cyl(hub, Vector3(0.0, 3.1, 0.0), Vector3(1.25, 0.0, 0.0), Vector3(0.0, 0.0, 3.1), _shade(WOOD * 1.2), _skin(Surface.BOARDS))
	_rod(far, hub - Vector3(1.6, 0.0, 0.0), hub + Vector3(1.6, 0.0, 0.0), 0.24, wood, grain)
	for dx: float in [-1.35, 1.35]:
		for dz: float in [-1.1, 1.1]:
			_beam(far, Vector3(x + dx, deck, wheel_z + dz), Vector3(x + dx, hub.y + 0.1, wheel_z), Vector3.RIGHT, 0.16, 0.16, wood, grain)
		far.box(Vector3(x + dx, deck + 0.08, wheel_z), Vector3(0.18, 0.0, 0.0), Vector3(0.0, 0.16, 0.0), Vector3(0.0, 0.0, 2.6), wood, grain)
	# The rope from the wheel's drum along the jib.
	_beam(near, hub, jib_tip - Vector3.UP * 0.3, Vector3.RIGHT, 0.04, 0.04, ROPE, rope)
	# A roof of boards over the wheel, on four posts.
	for hand: float in [-1.0, 1.0]:
		var ridge := Vector3(x, deck + 4.6, wheel_z)
		var low := ridge + Vector3(hand * 2.0, -0.9, 0.0)
		_beam(far, ridge, low, Vector3(0.0, 0.0, 1.0), 3.0, 0.06, _shade(SHINGLE, 0.08), _shingles(7.0))
	for dz: float in [-1.4, 1.4]:
		for hand: float in [-1.0, 1.0]:
			far.box(Vector3(x + hand * 1.9, deck + 1.85, wheel_z + dz), Vector3(0.12, 0.0, 0.0), Vector3(0.0, 3.7, 0.0), Vector3(0.0, 0.0, 0.12), wood, grain)
	_solid(Transform3D(Basis(), Vector3(x, deck, wheel_z)), Vector3.ZERO, Vector3(4.0, 4.6, 3.2))
	_count("hoists with a treadwheel crane", Transform3D(Basis(), hub))


func _rope(x: float, z: float, from: float, to: float) -> void:
	near.box(Vector3(x, (from + to) * 0.5, z), Vector3(0.035, 0.0, 0.0), Vector3(0.0, to - from, 0.0), Vector3(0.0, 0.0, 0.035), ROPE, _skin(Surface.STRAW))


## On the ledges between `from` and `to` (x): water butts, crates and sacks
## against the rock, and on the sunny side rows of bean poles.
func _on_ledges(from: float, to: float, side: float, levels: Array[float]) -> void:
	var face := side * (Water.SADDLE_HALF + 0.55)
	for level in levels:
		if rng.randf() < 0.45:
			var x := rng.randf_range(from, to)
			var at := _facing(Vector3(x, level + 0.05, face), Vector3(0.0, 0.0, side))
			match rng.randi() % 3:
				0:
					_kit(VILLAGE + "Barrel", at * Transform3D(Basis(Vector3.UP, rng.randf() * TAU), Vector3.ZERO))
					if rng.randf() < 0.5:
						_kit(VILLAGE + "Barrel", at * Transform3D(Basis(Vector3.UP, rng.randf() * TAU), Vector3(0.95, 0.0, 0.0)))
				1:
					for i in rng.randi_range(1, 3):
						_kit(VILLAGE + "Crate", at * Transform3D(Basis(Vector3.UP, rng.randf_range(-0.3, 0.3)).scaled(Vector3.ONE * 0.85), Vector3(i * 0.85, 0.0, 0.05)))
				_:
					for i in rng.randi_range(2, 4):
						_kit(VILLAGE + "Sack", at * Transform3D(Basis(Vector3.UP, rng.randf() * TAU), Vector3(i * 0.5, 0.0, rng.randf_range(0.0, 0.25))))
		if side > 0.0 and rng.randf() < 0.3:
			# Bean poles: tripods in a row with the vines up them.
			var x0 := rng.randf_range(from, to - 6.0)
			for i in rng.randi_range(3, 5):
				var c := Vector3(x0 + i * 1.3, level + 0.1, side * (Water.SADDLE_HALF + 1.4))
				for k in 3:
					var a := TAU * k / 3.0 + 0.3
					var foot := c + Vector3(cos(a), 0.0, sin(a)) * 0.45
					_beam(near, foot, c + Vector3.UP * 2.0, Vector3.RIGHT, 0.035, 0.035, _shade(SAWN * 0.6, 0.1), _skin(Surface.WOOD))
				near.cyl(c + Vector3.UP * 0.95, Vector3(0.7, 0.0, 0.0), Vector3(0.0, 1.7, 0.0), Vector3(0.0, 0.0, 0.7), _shade(LEAF * 1.4, 0.15), _skin(Surface.LEAVES))
			_count("rows of bean poles")


# --- Market stalls -----------------------------------------------------------------

func _markets() -> void:
	var model := map.get_node("Model")
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var n := String(node.name)
		for key: String in MARKETS:
			if n.begins_with(key + " "):
				_market(node as MeshInstance3D, MARKETS[key], int(key.substr(1, 1)))


## The square's walkable faces (level, at its top; the ramps down to the
## cistern are holes in them) as 2D triangles, and its height.
static func _square_faces(node: MeshInstance3D) -> Dictionary:
	var faces := node.mesh.get_faces()
	var xf := node.global_transform
	var top := -INF
	for v in faces:
		top = maxf(top, (xf * v).y)
	var tris: Array = []
	for t in faces.size() / 3:
		var a := xf * faces[t * 3]
		var b := xf * faces[t * 3 + 1]
		var c := xf * faces[t * 3 + 2]
		if absf(a.y - top) > 0.05 or absf(b.y - top) > 0.05 or absf(c.y - top) > 0.05:
			continue
		tris.append([Vector2(a.x, a.z), Vector2(b.x, b.z), Vector2(c.x, c.z)])
	return {"top": top, "tris": tris}


static func _on_square(sq: Dictionary, p: Vector3) -> bool:
	var q := Vector2(p.x, p.z)
	for tri: Array in sq["tris"]:
		if Geometry2D.point_is_inside_triangle(q, tri[0], tri[1], tri[2]):
			return true
	return false


## Stalls along both sides of the main street through a square: each takes
## the free place nearest the street, never on it, facing the street, or
## (further back) facing away from it if that is where its aisle can be.
func _market(node: MeshInstance3D, menu: Array, tier: int) -> void:
	var sq := _square_faces(node)
	var y: float = sq["top"]
	var street: float = STREETS[tier - 1]
	var box := node.global_transform * node.get_aabb()
	# Places to try, every 0.5 m over the square.
	var spots: Array[Vector3] = []
	var x := box.position.x
	while x < box.end.x:
		var z := box.position.z
		while z < box.end.z:
			var p := Vector3(x, y, z)
			if _on_square(sq, p) and absf(Vector2(x, z).length() - street) > LANE + 0.6:
				spots.append(p)
			z += 0.5
		x += 0.5
	var made := 0
	for what: String in menu:
		var size := _stall_size(what)
		# An aisle kept clear before it, for whoever buys.
		var aisle := 1.6 if what in ["tools", "arms"] else 1.0
		var area := Rect2(-size.x * 0.5, -size.y * 0.5, size.x, size.y)
		var with_aisle := Rect2(area.position, area.size + Vector2(0.0, aisle))
		# Nearest the street first, a little shuffled.
		var scored := []
		for p in spots:
			var off := absf(Vector2(p.x, p.z).length() - street) - LANE - size.y * 0.5
			scored.append([off + rng.randf_range(0.0, 0.8), p])
		scored.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
		var done := false
		for entry: Array in scored:
			var p: Vector3 = entry[1]
			var r := Vector2(p.x, p.z).length()
			var toward := Vector3(p.x, 0.0, p.z).normalized() * (1.0 if r < street else -1.0)
			# Facing the street; further back, facing away from it if that is
			# where its aisle can be.
			for turn: float in [1.0, -1.0]:
				var at := _facing(p, toward * turn)
				# The whole of it on the square and clear of the street, its
				# aisle on the square.
				var on := true
				for corner: Vector2 in [area.position, area.position + Vector2(area.size.x, 0.0), area.end, area.position + Vector2(0.0, area.size.y)]:
					var q := at * Vector3(corner.x * 1.15, 0.0, corner.y * 1.15)
					if not _on_square(sq, q) or absf(Vector2(q.x, q.z).length() - street) < LANE:
						on = false
				for corner: Vector2 in [with_aisle.end, with_aisle.position + Vector2(0.0, with_aisle.size.y)]:
					if not _on_square(sq, at * Vector3(corner.x, 0.0, corner.y)):
						on = false
				if not on or not _room(at, with_aisle.grow(0.35), 2.6):
					continue
				_stall(what, at)
				_claim(at, with_aisle.grow(0.45), 2.8)
				made += 1
				done = true
				break
			if done:
				break
	print("woodwork: %s: %d of %d stalls" % [node.name, made, menu.size()])


## The room a stall of each kind takes: along the street, and across it.
static func _stall_size(what: String) -> Vector2:
	match what:
		"potatoes", "grain":
			return Vector2(3.6, 2.6)
		"handcart":
			return Vector2(2.4, 1.8)
		"tools":
			return Vector2(4.2, 2.7)
		_:
			return Vector2(4.6, 2.8)


func _stall(what: String, at: Transform3D) -> void:
	match what:
		"potatoes":
			_cart_seller(at, false)
		"grain":
			_cart_seller(at, true)
		"handcart":
			_handcart(at, rng.randf() < 0.5)
		"tools":
			_tool_stall(at)
		"arms":
			_arms_stall(at)
	_count("stalls: " + what, at)


## Potatoes or grain sold from the village kit's cart, at one of three sizes:
## a heap of potatoes in it, or sacks lying in it and an open sack and a
## measure of grain on the ground before it, sacks beside.
func _cart_seller(at: Transform3D, grain: bool) -> void:
	var size: float = [0.85, 1.0, 1.2][rng.randi() % 3]
	# The cart's bed is over x -0.5..0.875, z -0.44..0.44 of its own, its
	# floor 0.65 up; the shafts go out along +x. Its bed's middle is put in
	# the middle of the place, whichever way it is turned.
	var turned := Basis(Vector3.UP, PI if rng.randf() < 0.5 else 0.0) * Basis.from_scale(Vector3.ONE * size)
	var cart := at * Transform3D(turned, -(turned * Vector3(0.19, 0.0, 0.0)) + Vector3(0.0, 0.0, -0.25))
	if not _kit(VILLAGE + "Cart", cart):
		return
	if grain:
		# Sacks lying across the bed, side by side, one more on top.
		for i in 4:
			var at_bed := Vector3(0.19 + (i - 1) * 0.42, 0.86, 0.32) if i < 3 else Vector3(0.19 + rng.randf_range(-0.2, 0.2), 1.2, 0.32)
			var lying := Transform3D(Basis(Vector3.UP, rng.randf_range(-0.12, 0.12)) * Basis(Vector3.RIGHT, -PI * 0.5), at_bed)
			_kit(VILLAGE + "Sack", cart * lying)
		var front := at * Vector3(rng.randf_range(-0.8, 0.3), 0.0, 0.95)
		var f := _facing(front, at.basis.z)
		near.cyl_at(f, Vector3.ZERO, 0.46, 0.5, _shade(SACK), _skin(Surface.CANVAS))
		near.cyl_at(f, Vector3(0.0, 0.5, 0.0), 0.42, 0.04, _shade(GRAIN, 0.08), _skin(Surface.KERNELS))
		near.cyl_at(f, Vector3(0.7, 0.0, 0.1), 0.5, 0.32, _shade(WOOD * 1.4), _skin(Surface.BOARDS, Soup.bands(3.0)))
		near.cyl_at(f, Vector3(0.7, 0.3, 0.1), 0.44, 0.03, _shade(GRAIN, 0.08), _skin(Surface.KERNELS))
		_beam(near, f * Vector3(0.05, 0.52, 0.0), f * Vector3(0.25, 0.75, 0.05), f.basis.x, 0.05, 0.04, _shade(SAWN), _skin(Surface.WOOD))
	else:
		_heap(cart, Vector3(0.19, 0.66, 0.0), Vector2(0.58, 0.36), 0.3, POTATO, 34, 0.11)
		var front := at * Vector3(rng.randf_range(-0.8, 0.4), 0.0, 0.95)
		var f := _facing(front, at.basis.z)
		near.cyl_at(f, Vector3.ZERO, 0.55, 0.3, _shade(Color(0.36, 0.26, 0.12)), _skin(Surface.STRAW, Soup.bands(5.0)))
		_heap(f, Vector3(0.0, 0.26, 0.0), Vector2(0.2, 0.2), 0.12, POTATO, 10, 0.1)
	for i in rng.randi_range(1, 3):
		_kit(VILLAGE + "Sack", at * Transform3D(Basis(Vector3.UP, rng.randf() * TAU), Vector3(1.55 + rng.randf_range(-0.1, 0.1), 0.0, -0.6 + i * 0.48)))
	_solid(cart, Vector3(0.6, 0.0, 0.0), Vector3(2.5, 1.1, 1.45))


## A hand cart of potatoes or of sacks: two wheels, a box, two handles and
## two legs to rest on.
func _handcart(at: Transform3D, sacks: bool) -> void:
	var wood := _shade(WOOD * 1.3)
	var cart := at * Transform3D(Basis(Vector3.UP, PI if rng.randf() < 0.5 else 0.0), Vector3(0.0, 0.0, -0.1))
	for z: float in [-0.48, 0.48]:
		var hub := cart * Vector3(-0.25, 0.33, z)
		mid.cyl(hub, cart.basis.x * 0.66, cart.basis.z * 0.07, cart.basis.y * 0.66, _shade(WOOD * 1.5), _skin(Surface.BOARDS))
		near.cyl(hub, cart.basis.x * 0.14, cart.basis.z * 0.12, cart.basis.y * 0.14, IRON, _skin(Surface.IRON))
	mid.box_at(cart, Vector3(-0.1, 0.42, 0.0), Vector3(1.2, 0.06, 0.82), wood, _skin(Surface.PLANKS))
	for z: float in [-0.41, 0.41]:
		mid.box_at(cart, Vector3(-0.1, 0.48, z), Vector3(1.2, 0.3, 0.04), wood, _skin(Surface.BOARDS))
		_beam(mid, cart * Vector3(0.4, 0.5, z * 0.75), cart * Vector3(1.35, 0.72, z * 0.75), cart.basis.y, 0.05, 0.05, wood, _skin(Surface.WOOD))
		mid.box_at(cart, Vector3(0.42, 0.0, z * 0.75), Vector3(0.05, 0.48, 0.05), wood, _skin(Surface.WOOD))
	for x: float in [-0.7, 0.5]:
		mid.box_at(cart, Vector3(x, 0.48, 0.0), Vector3(0.04, 0.3, 0.82), wood, _skin(Surface.BOARDS))
	if sacks:
		for i in 3:
			mid.box_at(cart, Vector3(-0.42 + i * 0.32, 0.48, rng.randf_range(-0.05, 0.05)), Vector3(0.3, 0.32, 0.62), _shade(SACK), _skin(Surface.CANVAS), rng.randf_range(-0.15, 0.15))
		near.cyl_at(cart, Vector3(0.0, 0.8, 0.0), 0.3, 0.02, _shade(GRAIN, 0.08), _skin(Surface.KERNELS))
	else:
		_heap(cart, Vector3(-0.1, 0.48, 0.0), Vector2(0.52, 0.34), 0.28, POTATO, 26, 0.1)
	_solid(cart, Vector3(0.2, 0.0, 0.0), Vector3(1.9, 0.85, 1.05))


## The frame of a stall: a counter (the village kit's tavern table), a
## board behind on two posts, and a striped awning on two more in front.
func _stall_frame(at: Transform3D) -> void:
	var wood := _shade(WOOD * 1.25)
	if not _kit(VILLAGE + "Tavern_Table", at * Transform3D(Basis(), Vector3(0.0, 0.0, 0.25))):
		mid.box_at(at, Vector3(0.0, 0.0, 0.25), Vector3(1.8, 0.9, 0.74), wood, _skin(Surface.PLANKS))
	for sx: float in [-1.2, 1.2]:
		mid.box_at(at, Vector3(sx, 0.0, -0.6), Vector3(0.1, 2.45, 0.1), wood, _skin(Surface.WOOD))
		mid.box_at(at, Vector3(sx, 0.0, 1.1), Vector3(0.09, 2.12, 0.09), wood, _skin(Surface.WOOD))
	mid.box_at(at, Vector3(0.0, 0.55, -0.6), Vector3(2.3, 1.55, 0.04), _shade(WOOD * 1.6), _skin(Surface.BOARDS))
	mid.box_at(at, Vector3(0.0, 2.3, -0.6), Vector3(2.5, 0.1, 0.1), wood, _skin(Surface.WOOD))
	var cloth: Color = Houses.paint(rng.randf()) * 1.6
	var from := at * Vector3(0.0, 2.42, -0.7)
	var to := at * Vector3(0.0, 2.1, 1.35)
	_beam(mid, from, to, at.basis.x, 2.75, 0.035, cloth, _skin(Surface.CANVAS, Soup.stripes(6.0)))
	mid.box(to - Vector3.UP * 0.1, at.basis.x * 2.75, Vector3.UP * 0.2, at.basis.z * 0.03, cloth, _skin(Surface.CANVAS, Soup.stripes(6.0)))
	_solid(at, Vector3(0.0, 0.0, 0.25), Vector3(1.85, 0.95, 0.78))
	_solid(at, Vector3(0.0, 0.0, -0.6), Vector3(2.5, 2.45, 0.16))
	_solid(at, Vector3(0.0, 2.05, 0.3), Vector3(2.8, 0.4, 2.1))
	for sx: float in [-1.2, 1.2]:
		_solid(at, Vector3(sx, 0.0, 1.1), Vector3(0.12, 2.12, 0.12))


## A tool seller: the rack of smith's tools on the board behind, hammers,
## axes, chisels and a saw on the counter, long tools leaning by the stall,
## a grindstone beside it.
func _tool_stall(at: Transform3D) -> void:
	_stall_frame(at)
	if not _kit(VILLAGE + "Tool_Rack", at * Transform3D(Basis(), Vector3(0.0, 0.3, -0.57))):
		for i in 5:
			near.box_at(at, Vector3(-0.8 + i * 0.4, 1.1, -0.55), Vector3(0.04, 0.6, 0.04), IRON, _skin(Surface.IRON))
	var top := 0.93
	for i in 6:
		var p := Vector3(-0.75 + i * 0.3 + rng.randf_range(-0.05, 0.05), top, 0.25 + rng.randf_range(-0.15, 0.2))
		var turn := Basis(Vector3.UP, rng.randf_range(-0.5, 0.5))
		var t := at * Transform3D(turn, p)
		match i % 3:
			0:
				# A hammer.
				near.box_at(t, Vector3(0.0, 0.0, 0.0), Vector3(0.035, 0.035, 0.36), _shade(SAWN), _skin(Surface.WOOD))
				near.box_at(t, Vector3(0.0, 0.0, -0.17), Vector3(0.14, 0.05, 0.05), IRON, _skin(Surface.IRON))
			1:
				# An axe.
				near.box_at(t, Vector3(0.0, 0.0, 0.0), Vector3(0.04, 0.04, 0.5), _shade(SAWN), _skin(Surface.WOOD))
				near.box_at(t, Vector3(0.07, 0.0, -0.22), Vector3(0.16, 0.025, 0.12), STEEL, _skin(Surface.STEEL))
			_:
				# A chisel and a saw.
				near.box_at(t, Vector3(0.0, 0.0, 0.0), Vector3(0.03, 0.03, 0.26), STEEL, _skin(Surface.STEEL))
				near.box_at(t, Vector3(0.12, 0.0, 0.05), Vector3(0.1, 0.004, 0.46), STEEL, _skin(Surface.STEEL))
	# Long tools leaning on the stall's side: a rake, a spade, a fork, a scythe.
	var side := at * Vector3(1.38, 0.0, 0.0)
	for i in 4:
		var foot := side + at.basis.z * (-0.35 + i * 0.32) + at.basis.x * 0.35
		var head := side + at.basis.z * (-0.4 + i * 0.32) + Vector3.UP * 1.55
		_beam(near, foot, head, at.basis.z, 0.035, 0.035, _shade(SAWN, 0.1), _skin(Surface.WOOD))
		match i:
			0:
				near.box(foot + Vector3.UP * 0.05, at.basis.z * 0.42, Vector3.UP * 0.04, at.basis.x * 0.05, IRON, _skin(Surface.IRON))
			1:
				near.box(foot + Vector3.UP * 0.15, at.basis.z * 0.2, Vector3.UP * 0.28, at.basis.x * 0.015, STEEL, _skin(Surface.STEEL))
			2:
				for k in 3:
					near.box(foot + Vector3.UP * 0.14 + at.basis.z * (k - 1) * 0.06, at.basis.z * 0.015, Vector3.UP * 0.3, at.basis.x * 0.015, IRON, _skin(Surface.IRON))
			_:
				_beam(near, head, head + at.basis.x * 0.55 - Vector3.UP * 0.12, at.basis.z, 0.08, 0.008, STEEL, _skin(Surface.STEEL))
	# A grindstone on its trestle.
	var g := at * Transform3D(Basis(), Vector3(-1.75, 0.0, 0.45))
	for z: float in [-0.25, 0.25]:
		near.box_at(g, Vector3(0.0, 0.0, z), Vector3(0.6, 0.5, 0.06), _shade(WOOD * 1.3), _skin(Surface.WOOD))
	near.cyl(g * Vector3(0.0, 0.72, 0.0), g.basis.x * 0.72, g.basis.z * 0.13, g.basis.y * 0.72, _shade(STONE, 0.06), _skin(Surface.STONE))
	_rod(near, g * Vector3(0.0, 0.72, -0.35), g * Vector3(0.0, 0.72, 0.35), 0.05, IRON, _skin(Surface.IRON))
	near.box_at(g, Vector3(0.0, 0.5, 0.0), Vector3(0.62, 0.1, 0.4), _shade(WOOD), _skin(Surface.WOOD))
	_solid(g, Vector3.ZERO, Vector3(0.75, 1.1, 0.7))
	if rng.randf() < 0.6:
		_kit(VILLAGE + "Crate", at * Transform3D(Basis(Vector3.UP, rng.randf_range(-0.3, 0.3)), Vector3(-1.75, 0.0, -0.45)))


## An armourer: helmets on the counter, shields hung on the board, a rack of
## spears, swords standing in a barrel, a mail shirt on a stand, an anvil.
func _arms_stall(at: Transform3D) -> void:
	_stall_frame(at)
	var top := 0.93
	for i in 3:
		var p := Vector3(-0.6 + i * 0.6 + rng.randf_range(-0.06, 0.06), top, 0.3)
		near.cyl_at(at, p, 0.26, 0.16, _shade(STEEL, 0.08), _skin(Surface.STEEL))
		near.cyl_at(at, p + Vector3(0.0, 0.16, 0.0), 0.18, 0.06, _shade(STEEL, 0.08), _skin(Surface.STEEL))
		near.box_at(at, p + Vector3(0.0, 0.0, 0.13), Vector3(0.03, 0.12, 0.02), STEEL, _skin(Surface.STEEL))
	near.box_at(at, Vector3(0.55, top, 0.05), Vector3(0.36, 0.05, 0.18), _shade(MAIL), _mail())
	for i in 3:
		var hung := Vector3(-0.75 + i * 0.75, 1.5, -0.55)
		var paint: Color = Houses.paint(rng.randf()) * 1.5
		near.cyl(at * hung, at.basis.x * 0.62, at.basis.z * 0.04, at.basis.y * 0.62, paint, _skin(Surface.RED_BOARDS, Soup.stripes(2.0) if rng.randf() < 0.4 else Soup.NONE))
		near.cyl(at * (hung + Vector3(0.0, 0.0, 0.03)), at.basis.x * 0.13, at.basis.z * 0.06, at.basis.y * 0.13, STEEL, _skin(Surface.STEEL))
	# A rack of spears beside the stall.
	var rack := at * Transform3D(Basis(), Vector3(1.75, 0.0, -0.1))
	for x: float in [-0.45, 0.45]:
		mid.box_at(rack, Vector3(x, 0.0, 0.0), Vector3(0.07, 1.2, 0.07), _shade(WOOD * 1.3), _skin(Surface.WOOD))
	for h: float in [0.25, 1.05]:
		mid.box_at(rack, Vector3(0.0, h, 0.0), Vector3(1.0, 0.06, 0.12), _shade(WOOD * 1.3), _skin(Surface.WOOD))
	for i in 5:
		var foot := rack * Vector3(-0.36 + i * 0.18, 0.0, 0.0)
		var tip := rack * Vector3(-0.36 + i * 0.18 + rng.randf_range(-0.05, 0.05), 2.35, -0.12)
		_beam(near, foot, tip, rack.basis.x, 0.035, 0.035, _shade(SAWN * 0.8, 0.1), _skin(Surface.WOOD))
		_beam(near, tip, tip + (tip - foot).normalized() * 0.28, rack.basis.x, 0.05, 0.012, STEEL, _skin(Surface.STEEL))
	_solid(rack, Vector3.ZERO, Vector3(1.0, 2.4, 0.3))
	# Swords standing in a barrel.
	var barrel := at * Transform3D(Basis(Vector3.UP, rng.randf() * TAU), Vector3(-1.75, 0.0, 0.65))
	if _kit(VILLAGE + "Barrel", barrel):
		for i in 4:
			var a := TAU * i / 4.0 + rng.randf_range(-0.3, 0.3)
			var base := barrel * Vector3(cos(a) * 0.18, 0.55, sin(a) * 0.18)
			var lean := (Vector3(cos(a), 0.0, sin(a)) * 0.12 + Vector3.UP).normalized()
			lean = barrel.basis * lean
			_beam(near, base, base + lean * 0.75, barrel.basis.x, 0.05, 0.012, STEEL, _skin(Surface.STEEL))
			near.box(base + lean * 0.78, barrel.basis.x * 0.22, lean * 0.03, barrel.basis.z * 0.03, IRON, _skin(Surface.IRON))
			near.box(base + lean * 0.88, barrel.basis.x * 0.03, lean * 0.16, barrel.basis.z * 0.03, _shade(DARK_WOOD * 2.0), _skin(Surface.SKIN))
		_solid(barrel, Vector3.ZERO, Vector3(0.85, 1.0, 0.85))
	# A mail shirt and a helmet on a stand.
	var stand := at * Transform3D(Basis(), Vector3(-1.75, 0.0, -0.45))
	near.box_at(stand, Vector3.ZERO, Vector3(0.6, 0.05, 0.08), _shade(WOOD), _skin(Surface.WOOD))
	near.box_at(stand, Vector3.ZERO, Vector3(0.08, 0.05, 0.6), _shade(WOOD), _skin(Surface.WOOD))
	near.box_at(stand, Vector3.ZERO, Vector3(0.06, 1.5, 0.06), _shade(WOOD), _skin(Surface.WOOD))
	near.box_at(stand, Vector3(0.0, 1.38, 0.0), Vector3(0.5, 0.06, 0.06), _shade(WOOD), _skin(Surface.WOOD))
	near.box_at(stand, Vector3(0.0, 0.78, 0.0), Vector3(0.48, 0.62, 0.26), _shade(MAIL, 0.08), _mail())
	near.cyl_at(stand, Vector3(0.0, 1.46, 0.0), 0.24, 0.17, _shade(STEEL, 0.08), _skin(Surface.STEEL))
	near.cyl_at(stand, Vector3(0.0, 1.63, 0.0), 0.16, 0.06, _shade(STEEL, 0.08), _skin(Surface.STEEL))
	_solid(stand, Vector3.ZERO, Vector3(0.55, 1.7, 0.5))
	if rng.randf() < 0.7:
		_kit(VILLAGE + "Anvil", at * Transform3D(Basis(Vector3.UP, rng.randf_range(-0.5, 0.5)), Vector3(1.7, 0.0, 1.05)))
		_solid(at, Vector3(1.7, 0.0, 1.05), Vector3(0.75, 0.85, 0.5))


# --- Signposts and notice boards ----------------------------------------------------

## A signpost standing at `p`, its arms pointing along `along` and away from
## `out`. The kits' own, the village kit's below tier 4 and the gothic
## kit's above (as citadel_clutter.gd picks).
func _signpost(p: Vector3, along: Vector3, check := true) -> bool:
	var at := _facing(p, along.cross(Vector3.UP))
	if check and not _room(at, Rect2(-0.5, -0.5, 1.4, 1.4), 2.7):
		return false
	var gothic := Kits.gothic_at(p)
	var piece := (GOTHIC if gothic else VILLAGE) + "Signpost"
	# A little under 2.5 m tall (the kits' are 2.55 to 2.62): far off, baked
	# with the props, it then casts no shadow (kit_lod.gd's
	# PROP_FAR_SHADOW_SIZE); a post's shadow is not missed there.
	var xf := at * Transform3D(Basis(Vector3.UP, rng.randf_range(-0.15, 0.15)).scaled(Vector3.ONE * 0.95), Vector3.ZERO)
	if not _kit(piece, xf):
		# Drawn: a post and two arms.
		mid.box_at(at, Vector3.ZERO, Vector3(0.14, 2.6, 0.14), _shade(WOOD * 1.3), _skin(Surface.WOOD))
		for k in 2:
			var arm := Basis(Vector3.UP, k * PI * 0.5)
			var t := at * Transform3D(arm, Vector3(0.45, 2.15 - k * 0.42, 0.0))
			near.box_at(t, Vector3.ZERO, Vector3(0.8, 0.2, 0.04), _shade(SAWN * 0.8), _skin(Surface.BOARDS))
	_solid(at, Vector3.ZERO, Vector3(0.18, 2.6, 0.18))
	_claim(at, Rect2(-0.5, -0.5, 1.4, 1.4), 2.7)
	_count("signposts", at)
	return true


## A notice board standing at `p` and facing `out`: two posts, a board of
## planks in a frame, a little roof, and bills pinned to it.
func _notice_board(p: Vector3, out: Vector3, check := true) -> bool:
	var at := _facing(p, out)
	var area := Rect2(-1.05, -0.45, 2.1, 1.3)
	if check and not _room(at, area, 2.6):
		return false
	var post := _shade(DARK_WOOD * 1.5, 0.1)
	for sx: float in [-0.86, 0.86]:
		mid.box_at(at, Vector3(sx, 0.0, 0.0), Vector3(0.11, 2.45, 0.11), post, _skin(Surface.WOOD))
	mid.box_at(at, Vector3(0.0, 0.95, 0.0), Vector3(1.6, 1.1, 0.05), _shade(WOOD * 1.7), _skin(Surface.BOARDS))
	for y: float in [0.92, 2.05]:
		mid.box_at(at, Vector3(0.0, y, 0.01), Vector3(1.68, 0.06, 0.07), post, _skin(Surface.WOOD))
	near.box_at(at, Vector3(0.0, 0.9, 0.07), Vector3(1.6, 0.04, 0.12), post, _skin(Surface.WOOD))
	for hand: float in [-1.0, 1.0]:
		var ridge := at * Vector3(0.0, 2.5, 0.0)
		var eave := at * Vector3(0.0, 2.27, hand * 0.45)
		_beam(mid, ridge, eave, at.basis.x, 2.0, 0.035, _shade(SHINGLE, 0.08), _shingles(3.0))
	# The bills: in a loose grid, a little askew, some of them older.
	for row in 2:
		for col in 4:
			if rng.randf() < 0.2:
				continue
			var w := rng.randf_range(0.2, 0.3)
			var h := rng.randf_range(0.24, 0.38)
			var c := Vector3(-0.58 + col * 0.39 + rng.randf_range(-0.05, 0.05), 1.27 + row * 0.48 + rng.randf_range(-0.05, 0.05), 0.03)
			var tilt := Basis(at.basis.z, rng.randf_range(-0.12, 0.12))
			var paper: Color = PAPER * rng.randf_range(0.8, 1.1)
			if rng.randf() < 0.2:
				paper = paper.lerp(Color(0.75, 0.62, 0.35), 0.5)
			near.box(at * c, tilt * at.basis.x * w, tilt * at.basis.y * h, at.basis.z * 0.004, paper, _skin(Surface.PAPER))
			# Lines of writing, and now and then a seal.
			for line in rng.randi_range(3, 6):
				var off := tilt * (at.basis.y * (h * 0.32 - line * h * 0.13) + at.basis.x * rng.randf_range(-0.03, 0.03))
				near.box(at * c + off + at.basis.z * 0.003, tilt * at.basis.x * w * rng.randf_range(0.5, 0.75), tilt * at.basis.y * 0.012, at.basis.z * 0.002, Color(0.06, 0.05, 0.04), _skin(Surface.PAPER))
			if rng.randf() < 0.3:
				near.box(at * (c + Vector3(0.0, -h * 0.3, 0.004)), at.basis.x * 0.04, at.basis.y * 0.04, at.basis.z * 0.004, Color(0.45, 0.05, 0.04), _skin(Surface.CLAY))
	_solid(at, Vector3(0.0, 0.0, 0.0), Vector3(1.85, 2.5, 0.3))
	_claim(at, area, 2.6)
	_count("notice boards", at)
	return true


## Inside every gate (on the tier above it) a signpost one side of the way
## in and a notice board the other, and a signpost at the foot of the ramp
## up to it; in the main gate's court, both.
func _gate_signs() -> void:
	for k in GATES.size():
		var tier := k + 2
		var radius: float = TIER_RADIUS[k + 1]
		var gate: float = GATES[k]
		var y := (tier - 1) * STEP
		var placed_sign := false
		var placed_board := false
		for along: float in [7.0, 9.0, 11.0, 13.0]:
			for inward: float in [6.5, 8.0, 9.5]:
				for hand: float in [-1.0, 1.0]:
					if placed_sign and placed_board:
						continue
					var p := _on_ring(gate + hand * rad_to_deg(along / radius), radius - inward, y)
					var tangent := _on_ring(gate + 90.0, 1.0, 0.0)
					if not placed_sign and _signpost(p, tangent):
						placed_sign = true
					elif not placed_board and _notice_board(p, -Vector3(p.x, 0.0, p.z).normalized()):
						placed_board = true
		# The ramp's foot, on the tier below: the ramp runs along the cliff
		# to the gate from `long` m away (as citadel_extras.gd's road).
		var side := signf(gate)
		var long := 178.0 if tier <= 4 else 142.0
		var start := gate - side * rad_to_deg((long + 10.0) / (radius + 5.0))
		var below := y - STEP
		for extra: float in [3.0, 5.0, 7.0, 9.0]:
			var done := false
			for out: float in [13.0, 15.0, 17.0]:
				var p := _on_ring(start - side * rad_to_deg(extra / (radius + out)), radius + out, below)
				if _signpost(p, _on_ring(start + 90.0, 1.0, 0.0)):
					done = true
					break
			if done:
				break
	# The court inside the main gate.
	for p: Vector3 in [Vector3(452.0, 0.0, -16.0), Vector3(448.0, 0.0, 18.0), Vector3(440.0, 0.0, -24.0), Vector3(436.0, 0.0, 26.0)]:
		if _signpost(p, Vector3(0.0, 0.0, 1.0)):
			break
	for p: Vector3 in [Vector3(452.0, 0.0, 16.0), Vector3(448.0, 0.0, -18.0), Vector3(440.0, 0.0, 24.0), Vector3(436.0, 0.0, -26.0)]:
		if _notice_board(p, Vector3(0.0, 0.0, -signf(p.z))):
			break


## Signposts along the main streets of tiers 1 to 6, at the street's edge,
## some 30 to 40 degrees apart.
func _street_signs() -> void:
	for tier in range(1, 7):
		var street: float = STREETS[tier - 1]
		var y := (tier - 1) * STEP
		var spacing := 34.0 if tier <= 3 else 45.0
		var bearing := float((tier * 13) % 30)
		while bearing < 360.0:
			var done := false
			for shift: float in [0.0, 3.0, -3.0, 6.0, -6.0]:
				for edge: float in [5.6, 6.6, 7.6, -5.6, -6.6, -7.6]:
					var b := bearing + shift
					var p := _on_ring(b, street + edge, y)
					if p.y > 205.0 and p.x > 96.0:
						continue
					if _signpost(p, _on_ring(b + 90.0, 1.0, 0.0)):
						done = true
						break
				if done:
					break
			bearing += spacing


## A notice board by each square and each fountain's square, and a signpost
## at each market square.
func _square_signs() -> void:
	var model := map.get_node("Model")
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var n := String(node.name)
		if not (n.contains("-SQ ") or n.contains("MARKET ") or n.contains("SQUARE ")):
			continue
		if n.contains("MARKET-HALL"):
			continue
		var box := (node as MeshInstance3D).global_transform * (node as MeshInstance3D).get_aabb()
		var centre := Vector3(box.get_center().x, box.end.y, box.get_center().z)
		var reach := maxf(box.size.x, box.size.z) * 0.5
		var big := not n.contains("-SQ ")
		if not big and rng.randf() < 0.45:
			continue
		var board := false
		for k in 16:
			var a := TAU * k / 16.0 + rng.randf() * 0.2
			var dir := Vector3(cos(a), 0.0, sin(a))
			for f: float in [0.55, 0.75, 0.9, 1.05]:
				var p := centre + dir * reach * f
				if _notice_board(p, -dir):
					board = true
					break
			if board:
				break
		if big:
			for k in 16:
				var a := TAU * k / 16.0 + 0.7
				var dir := Vector3(cos(a), 0.0, sin(a))
				var done := false
				for f: float in [0.6, 0.8, 1.0]:
					if _signpost(centre + dir * reach * f, Vector3.UP.cross(dir)):
						done = true
						break
				if done:
					break


## A signpost by the foot of each timber stair up the cliffs
## (citadel_works.gd), pointing up it.
func _stair_signs() -> void:
	var file := FileAccess.open("res://maps/citadel/land/works.json", FileAccess.READ)
	if file == null:
		return
	for work: Dictionary in JSON.parse_string(file.get_as_text()):
		if not String(work.get("id", "")).begins_with("STAIR-") or not work.has("pos"):
			continue
		var foot := Vector3(work["pos"][0], work["pos"][1], work["pos"][2])
		var out := Vector3(foot.x, 0.0, foot.z).normalized()
		var along := Vector3.UP.cross(out)
		var done := false
		for hand: float in [-1.0, 1.0]:
			for a: float in [5.5, 6.5, 7.5]:
				for o: float in [3.5, 2.5]:
					if _signpost(foot + along * hand * a + out * o, along):
						done = true
						break
				if done:
					break
			if done:
				break


# --- The nodes ------------------------------------------------------------------------

## Everything made, as the node "Woodwork": "Kit" (multimeshes of kit
## pieces, by square of ground, hanging where v2's own props of the same
## square hang), "Things_*" (the drawn things), "Solid" (hidden, what the
## drone hits).
func _commit() -> Node3D:
	var root := Node3D.new()
	root.name = "Woodwork"
	var material := ShaderMaterial.new()
	material.shader = preload("res://maps/shaders/woodwork.gdshader")
	var noise := "res://maps/citadel_v2/materials/noise_tex_1.tres"
	if ResourceLoader.exists(noise):
		material.set_shader_parameter("noise_tex", load(noise))
	# The surfaces, as tools/build_citadel_v2_woodwork.gd made them (without
	# them, everything is drawn in its colour alone).
	for layers: String in ["albedo", "normal"]:
		var path := SURFACE_DIR + layers + ".res"
		if ResourceLoader.exists(path):
			material.set_shader_parameter(layers + "_layers", load(path))
	var sizes := PackedVector2Array()
	var metal := PackedFloat32Array()
	for surface: Array in SURFACES:
		sizes.append(surface[4])
		metal.append(surface[5])
	material.set_shader_parameter("layer_size", sizes)
	material.set_shader_parameter("layer_metal", metal)
	near.commit(root, "Things_near", material)
	mid.commit(root, "Things", material)
	far.commit(root, "Things_far", material)
	var kit := Node3D.new()
	kit.name = "Kit"
	kit.add_to_group("no_collision", true)
	root.add_child(kit)
	# By square of ground (as citadel_kits.gd sorts the props) and piece.
	var cells := {}
	for mesh: Mesh in _placed:
		for xf: Transform3D in _placed[mesh]:
			var key := Kits._key(xf.origin)
			if not cells.has(key):
				cells[key] = {}
			if not cells[key].has(mesh):
				cells[key][mesh] = []
			cells[key][mesh].append(xf)
	for key: Vector3i in cells:
		var middle: Vector3 = _prop_cells.get(key, Vector3.INF)
		if middle == Vector3.INF:
			middle = Vector3.ZERO
			var n := 0
			for mesh: Mesh in cells[key]:
				for xf: Transform3D in cells[key][mesh]:
					middle += xf.origin
					n += 1
			middle /= n
		for mesh: Mesh in cells[key]:
			var list: Array = cells[key][mesh]
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = mesh
			mm.instance_count = list.size()
			# Written as the buffer (as citadel_soup.gd writes it):
			# `set_instance_transform` hands each to the renderer, which a tool
			# run --headless does not have, and the scene would be saved with
			# none.
			var buffer := PackedFloat32Array()
			for xf: Transform3D in list:
				var b := xf.basis
				var o := xf.origin - middle
				buffer.append_array([b.x.x, b.y.x, b.z.x, o.x, b.x.y, b.y.y, b.z.y, o.y, b.x.z, b.y.z, b.z.z, o.z])
			mm.buffer = buffer
			var inst := MultiMeshInstance3D.new()
			inst.multimesh = mm
			inst.position = middle
			inst.visibility_range_end = Kits.PROP_REACH
			inst.visibility_range_end_margin = Kits.MARGIN
			kit.add_child(inst)
	if not solid.is_empty():
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = solid
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var body := MeshInstance3D.new()
		body.name = "Solid"
		body.mesh = mesh
		body.visible = false
		root.add_child(body)
	# Named for whoever opens the scene.
	for group in root.get_children():
		var i := 0
		for child in group.get_children():
			child.name = "%s_%d" % [group.name, i]
			i += 1
	return root
