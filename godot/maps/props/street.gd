extends RefCounted
## House-front dressing for the streets of a medieval city: what hangs on,
## leans against and stands at the foot of a house front.
##
## Pieces (sizes in m; triangles: a box is 12, an 8-sided cylinder 32):
## - Shop sign on a wrought-iron bracket: bar 1.0 out of the wall at 3.0 high
##   (`height` argument), a brace, a wall plate, a knob; a board 0.6-0.9 wide,
##   0.45-0.7 high, 0.04 thick on two rings, with a trade emblem painted by the
##   shader from an index (EMBLEMS, 14 of them) on both faces. ~100 tris. The
##   board and rings SWING in the wind (vertex shader), about the bar.
## - Water butt under a downpipe: staved barrel 0.9 high, 0.66-0.74 wide, with
##   three hoops, a lid, on a stone stand 0.15; a wooden downpipe from the
##   eaves with a spout over the lid; optionally a stone drain channel to the
##   street. ~150 tris + 12 per 2 m of pipe.
## - Firewood stacked under a window: one box with log ends drawn in front,
##   on two sleepers, a lean-to board above, a few loose logs. ~130 tris.
## - Leaning tools: a besom broom 1.45, a rake 1.6, a short ladder 2.0-2.6,
##   a handbarrow 1.8 stood on end. 70-300 tris each.
## - Door lantern, unlit (its glass glows only when the material's `lamp`
##   is raised): a bracket 0.35 out at 2.2-2.4 high and a lantern 0.32 high.
##   ~80 tris.
## - Boot scraper (0.35 wide) and a mounting block (three stone steps up to
##   0.75, 0.7 x 0.9). 36-60 tris.
## - Hitching rail (2.0 long, 1.0 high, two iron rings) and a horse trough
##   1.8 long: stone (0.6 wide, 0.7 high) or a hollowed log (0.6 wide).
##   ~60-110 tris.
## - Flower box on a window sill (0.8-1.2 long, 0.18 high) with flowers made
##   by the shader (ragged top edge, blossoms in the instance colour, nodding
##   in the wind). ~50 tris.
## - Shutters ajar: two plank leaves hinged at the window's sides. 24 tris.
## - Door canopy: a small pentice roof of shingles on two struts and a wall
##   plate, 1.6-2.4 wide, 0.9 deep. ~48 tris.
## - Cellar hatch at the wall foot: two plank leaves with iron straps on a
##   stone cheek, 1.3 wide, 0.95 out. ~84 tris.
## - Flat stone steps before a door (one or two slabs, 1.3-1.5 wide).
## - Shop counter: the lower shutter of a shop window let down as a counter on
##   legs, the upper propped up as an awning, a few goods. ~120 tris.
## A whole dressed 10 m front is 30-90 instances, about 1.2-3.5 k triangles.
##
## Drawing: everything goes into two citadel_soup.gd Soups per bag, one
## material (shaders/props_street.gdshader): `near` (small things and signs,
## no shadows, drawn to 120 m) and `mid` (butts, troughs, canopies, ladders,
## shutters, steps..., shadows, drawn to 220 m). A Soup makes one MultiMesh
## for boxes and one for cylinders per 48 m square of ground, so a placement
## costs about 4 draw calls per 48 m square (+2 in the shadow pass), however
## many fronts are in it. One specimen (two fronts) straddles a square edge:
## 8 MultiMeshes; the preview's three are 24 (+12 in the shadow pass).
##
## Solid for the drone (dress_front() returns them as boxes in "solids", each
## [Transform3D of the box's centre, Vector3 size]): water butts (0.8 x 1.1 x
## 0.8 with the stand), troughs (1.8 x 0.7 x 0.6), mounting blocks (0.7 x 0.75
## x 0.9), firewood stacks, hitching rails (2.0 x 1.05 x 0.12), canopies
## (thin box over the roof), ladders and handbarrows (their slab), steps,
## cellar hatches, shop counters. Not solid: signs, lanterns, tools, shutters,
## flower boxes, downpipes, drains, scrapers. A sign's swing envelope is in
## "signs": [Transform3D centre, Vector3 size] boxes; with the bar at 3.0 m it
## reaches down to 2.15-2.4 m in calm air, and at most ±0.7 m along the wall
## (a 60 degree swing, the clamp, only in a gale): a drone passes under it
## above about 2.1 m.
##
## Where it belongs: the ring streets' house fronts (audit 4.6), one call of
## dress_front() per front, from the kit's door instances (pass their places
## in `opts.doors`) or on its own. Benches, barrels, crates, sacks and planters
## are the kit's: dress_front() leaves room for them and lists where they
## would go in "spots" ([kind, Transform3D]) instead of drawing them.
## Quality: lower `opts.density` (0..1) or skip fronts by hash on low.

const Soup := preload("res://maps/citadel_soup.gd")
const SHADER := preload("res://maps/shaders/props_street.gdshader")

## Finishes, as the shader reads them from the custom data's red.
enum F { PLAIN, WOOD, STAVES, IRON, STONE, SIGN, SHINGLES, FLOWERS, LOGPILE, GLASS, WATER, LOG, WINDOW, STRAW, SOIL }

## The emblems the shader can paint on a sign, by index.
const EMBLEMS := ["boot", "loaf", "tankard", "shears", "key", "fish", "horseshoe",
	"candle", "wheel", "anvil", "pretzel", "grapes", "hammer", "jug"]

const WOOD := Color(0.4, 0.29, 0.19)
const GREY_WOOD := Color(0.46, 0.42, 0.36)
const DARK_WOOD := Color(0.26, 0.18, 0.12)
const IRON := Color(0.13, 0.12, 0.11)
const STONE := Color(0.58, 0.55, 0.49)
const SHINGLE := Color(0.42, 0.36, 0.3)
const SIGN_PAINTS := [Color(0.45, 0.1, 0.08), Color(0.12, 0.28, 0.16), Color(0.12, 0.2, 0.36),
	Color(0.6, 0.45, 0.17), Color(0.07, 0.065, 0.06), Color(0.72, 0.69, 0.6)]
const SHUTTER_PAINTS := [Color(0.3, 0.45, 0.32), Color(0.55, 0.22, 0.16), Color(0.4, 0.5, 0.58),
	Color(0.68, 0.54, 0.26), Color(0.5, 0.37, 0.25), Color(0.56, 0.52, 0.45)]
const FLOWER_COLOURS := [Color(0.8, 0.1, 0.08), Color(0.85, 0.45, 0.6), Color(0.9, 0.9, 0.85),
	Color(0.9, 0.75, 0.15), Color(0.45, 0.3, 0.75)]
## Trades that keep horses at the door: tavern, farrier, smith.
const HORSE_TRADES := [2, 6, 9]

static var _material: ShaderMaterial


## The one material every piece of this family is drawn with.
static func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = SHADER
	return _material


## Turn the signs and flowers in the wind (m/s, world axes). All street
## dressing shares one material, so this sets it for every group at once.
static func set_wind(_group: Node3D, wind: Vector3) -> void:
	material().set_shader_parameter("wind", wind)


## Custom data for a piece: finish, its number, the hinge (swinging pieces)
## and a random 0..1.
static func fin(f: int, g := 0.0, hinge := 0.0, r := 0.0) -> Color:
	return Color(float(f), g, hinge, r)


## A fresh bag to dress fronts into; commit() turns it into nodes.
static func new_set() -> Dictionary:
	return {
		"near": Soup.new(48.0, 120.0, false),
		"mid": Soup.new(48.0, 220.0, true),
		"solids": [], "signs": [], "spots": [], "butts": [],
	}


## Make the bag's MultiMeshes under one new node of `parent`.
static func commit(bag: Dictionary, parent: Node3D, name: String) -> Node3D:
	var group := Node3D.new()
	group.name = name
	parent.add_child(group)
	(bag["near"] as Soup).commit(group, "Near", material())
	(bag["mid"] as Soup).commit(group, "Mid", material())
	return group


# ---- Small building blocks, all in a wall frame `at`: origin at the wall's
# foot, X along the wall, Y up, Z out into the street. ----

static func _box(s: Soup, at: Transform3D, c: Vector3, x: Vector3, y: Vector3, z: Vector3, col: Color, f: Color) -> void:
	s.box(at * c, at.basis * x, at.basis * y, at.basis * z, col, f)


static func _cyl(s: Soup, at: Transform3D, c: Vector3, x: Vector3, y: Vector3, z: Vector3, col: Color, f: Color) -> void:
	s.cyl(at * c, at.basis * x, at.basis * y, at.basis * z, col, f)


## An axis-aligned box in the frame by its middle and size.
static func _blk(s: Soup, at: Transform3D, c: Vector3, size: Vector3, col: Color, f: Color) -> void:
	_box(s, at, c, Vector3(size.x, 0, 0), Vector3(0, size.y, 0), Vector3(0, 0, size.z), col, f)


## A beam from `p0` to `p1`, `w` wide (along `side`, made square to it) and
## `d` deep.
static func _beam(s: Soup, at: Transform3D, p0: Vector3, p1: Vector3, w: float, d: float, col: Color, f: Color, side := Vector3.RIGHT) -> void:
	var y := p1 - p0
	var dir := y.normalized()
	var x := (side - dir * side.dot(dir))
	if x.length() < 0.01:
		x = Vector3.FORWARD - dir * Vector3.FORWARD.dot(dir)
	x = x.normalized()
	var z := x.cross(dir).normalized()
	_box(s, at, (p0 + p1) * 0.5, x * w, y, z * d, col, f)


## A round rod from `p0` to `p1`, `d` thick.
static func _rod(s: Soup, at: Transform3D, p0: Vector3, p1: Vector3, d: float, col: Color, f: Color) -> void:
	var y := p1 - p0
	var dir := y.normalized()
	var x := Vector3.RIGHT - dir * Vector3.RIGHT.dot(dir)
	if x.length() < 0.1:
		x = Vector3.UP - dir * Vector3.UP.dot(dir)
	x = x.normalized()
	var z := x.cross(dir).normalized()
	_cyl(s, at, (p0 + p1) * 0.5, x * d, y, z * d, col, f)


static func _shade(c: Color, rng: RandomNumberGenerator, amount := 0.12) -> Color:
	var k := 1.0 + rng.randf_range(-amount, amount)
	return Color(c.r * k, c.g * k, c.b * k)


## Record a solid box (centre and size in the frame) in world terms.
static func _solid(bag: Dictionary, at: Transform3D, c: Vector3, size: Vector3, turn := Basis.IDENTITY) -> void:
	bag["solids"].append([Transform3D(at.basis * turn, at * c), size])


# ---- The pieces. Each takes the frame `at` with its origin where the piece
# stands on the wall line, unless it says otherwise. ----

## A hanging shop sign: the bar `height` up, sticking 1 m out. `emblem` from
## EMBLEMS, `paint` the board's ground colour.
static func add_sign(bag: Dictionary, at: Transform3D, emblem: int, paint: Color, width := 0.75, board_h := 0.55, height := 3.0, r := 0.5) -> void:
	var s: Soup = bag["near"]
	var out := 1.0
	var iron_f := fin(F.IRON, 0, 0, r)
	_blk(s, at, Vector3(0, height - 0.22, 0.012), Vector3(0.07, 0.62, 0.024), IRON, iron_f)
	_blk(s, at, Vector3(0, height, out * 0.5), Vector3(0.035, 0.035, out), IRON, iron_f)
	_beam(s, at, Vector3(0, height - 0.48, 0.02), Vector3(0, height - 0.02, 0.62), 0.025, 0.025, IRON, iron_f)
	# A curl between bar and brace, and a knob at the bar's end.
	_cyl(s, at, Vector3(0, height - 0.12, 0.2), Vector3(0, 0.15, 0), Vector3(0.022, 0, 0), Vector3(0, 0, 0.15), IRON, iron_f)
	_cyl(s, at, Vector3(0, height + 0.01, out), Vector3(0.05, 0, 0), Vector3(0, 0.06, 0), Vector3(0, 0, 0.05), IRON, iron_f)
	# Board and rings swing about the bar: their X is along the bar, their Z
	# along the wall (the way the wind pushes them).
	var zc := out - 0.07 - width * 0.5
	var top := height - 0.1
	var bc := top - board_h * 0.5
	var bx := Vector3(0, 0, 1)
	var bz := Vector3(1, 0, 0)
	_box(s, at, Vector3(0, bc, zc), bx * width, Vector3(0, board_h, 0), bz * 0.04,
		paint, fin(F.SIGN, float(emblem), height - bc, r))
	for k: float in [-1.0, 1.0]:
		var zr: float = zc + k * (width * 0.5 - 0.07)
		_box(s, at, Vector3(0, height - 0.05, zr), bx * 0.02, Vector3(0, 0.11, 0), bz * 0.02,
			IRON, fin(F.IRON, 0, 0.05, r))
	# The space it may swing through: 60 degrees either way at most.
	var reach := 0.1 + board_h
	var lateral := reach * sin(PI / 3.0) + 0.03
	var low := height - reach
	bag["signs"].append([Transform3D(at.basis, at * Vector3(0, (low + height + 0.05) * 0.5, out * 0.5)),
		Vector3(lateral * 2.0, height + 0.05 - low, out)])


## A water butt `out` from the wall, with its downpipe from `eave` high.
static func add_butt(bag: Dictionary, at: Transform3D, eave: float, rng: RandomNumberGenerator, drain := false) -> void:
	var s: Soup = bag["mid"]
	var n: Soup = bag["near"]
	var r := rng.randf()
	var w := rng.randf_range(0.66, 0.74)
	var zc := 0.06 + 0.4
	_blk(s, at, Vector3(0, 0.075, zc), Vector3(0.78, 0.15, 0.78), _shade(STONE, rng), fin(F.STONE, 0, 0, r))
	_cyl(s, at, Vector3(0, 0.15 + 0.45, zc), Vector3(w, 0, 0), Vector3(0, 0.9, 0), Vector3(0, 0, w),
		_shade(WOOD, rng), fin(F.STAVES, 18.0, 0, r))
	# The lid, a little askew.
	_cyl(s, at, Vector3(0.03, 1.07, zc - 0.02), Vector3(w + 0.03, 0, 0), Vector3(0, 0.035, 0), Vector3(0, 0, w + 0.03),
		_shade(GREY_WOOD, rng), fin(F.WOOD, 0, 0, r))
	_blk(n, at, Vector3(0.03, 1.1, zc - 0.02), Vector3(0.3, 0.03, 0.04), DARK_WOOD, fin(F.WOOD, 0, 0, r))
	# Downpipe: a square wooden trunk down the wall, a spout over the lid.
	var pipe := _shade(DARK_WOOD, rng)
	var foot := 1.45
	_blk(s, at, Vector3(0, (eave + foot) * 0.5, 0.075), Vector3(0.12, eave - foot, 0.12), pipe, fin(F.WOOD, 0, 0, r))
	_beam(s, at, Vector3(0, foot + 0.05, 0.075), Vector3(0, 1.22, zc), 0.12, 0.12, pipe, fin(F.WOOD, 0, 0, r))
	var y := foot + 0.8
	while y < eave - 0.4:
		_blk(n, at, Vector3(0, y, 0.075), Vector3(0.16, 0.035, 0.155), IRON, fin(F.IRON, 0, 0, r))
		y += 2.2
	_solid(bag, at, Vector3(0, 0.55, zc), Vector3(0.8, 1.1, 0.8))
	bag["butts"].append(at * Vector3(0, 0.6, zc))
	if drain:
		add_drain(bag, at * Transform3D(Basis.IDENTITY, Vector3(0.55, 0, 0)), 1.8, r)


## A stone drain channel from the wall out into the street, `length` long.
static func add_drain(bag: Dictionary, at: Transform3D, length: float, r := 0.5) -> void:
	var s: Soup = bag["near"]
	_blk(s, at, Vector3(0, 0.015, length * 0.5), Vector3(0.32, 0.03, length), STONE * 0.85, fin(F.STONE, 0, 0, r))
	_blk(s, at, Vector3(0, 0.032, length * 0.5), Vector3(0.12, 0.006, length), Color(0.06, 0.07, 0.065), fin(F.WATER, 0, 0, r))


## Firewood stacked against the wall, `width` along it, `high` tall.
static func add_firewood(bag: Dictionary, at: Transform3D, width: float, high: float, rng: RandomNumberGenerator) -> void:
	var s: Soup = bag["mid"]
	var r := rng.randf()
	var depth := 0.38
	for k: float in [-1.0, 1.0]:
		_blk(s, at, Vector3(k * (width * 0.5 - 0.15), 0.04, depth * 0.5 + 0.02), Vector3(0.08, 0.08, depth + 0.1), DARK_WOOD, fin(F.WOOD, 0, 0, r))
	_blk(s, at, Vector3(0, 0.08 + high * 0.5, depth * 0.5 + 0.02), Vector3(width, high, depth), WOOD, fin(F.LOGPILE, 0, 0, r))
	for i in rng.randi_range(1, 3):
		var x := rng.randf_range(-width * 0.4, width * 0.4)
		_cyl(s, at, Vector3(x, 0.08 + high + 0.055, depth * 0.5 + rng.randf_range(-0.05, 0.08)),
			Vector3(0.11, 0, 0), Vector3(rng.randf_range(-0.08, 0.08), 0, depth), Vector3(0, 0.11, 0),
			Color(0.25, 0.18, 0.12), fin(F.LOG, 1.0, 0, r))
	# A board over it against the rain.
	var tip := high + 0.08 + 0.2
	_beam(s, at, Vector3(0, tip + 0.18, 0.02), Vector3(0, tip, depth + 0.12), 0.03, width + 0.2, _shade(GREY_WOOD, rng), fin(F.WOOD, 4.0, 0, r), Vector3.UP)
	_solid(bag, at, Vector3(0, (high + 0.3) * 0.5, depth * 0.5 + 0.02), Vector3(width, high + 0.3, depth + 0.1))


## A besom broom leaning against the wall, head on the ground.
static func add_broom(bag: Dictionary, at: Transform3D, r := 0.5) -> void:
	var s: Soup = bag["near"]
	var foot := Vector3(0, 0, 0.42)
	var top := Vector3(0.05, 1.42, 0.03)
	var up := (top - foot).normalized()
	_rod(s, at, foot + up * 0.3, top, 0.032, GREY_WOOD, fin(F.WOOD, 0, 0, r))
	_cyl(s, at, foot + up * 0.2, Vector3(0.17, 0, 0), up * 0.42, Vector3(0.17, 0, 0).cross(up).normalized() * 0.11,
		Color(0.55, 0.45, 0.28), fin(F.STRAW, 0, 0, r))
	_rod(s, at, foot + up * 0.37, foot + up * 0.41, 0.06, IRON, fin(F.IRON, 0, 0, r))


## A rake leaning against the wall, head up.
static func add_rake(bag: Dictionary, at: Transform3D, r := 0.5) -> void:
	var s: Soup = bag["near"]
	var foot := Vector3(0, 0, 0.45)
	var top := Vector3(-0.04, 1.58, 0.1)
	var up := (top - foot).normalized()
	var toward := Vector3(0, -up.z, up.y)  # Square to the handle, toward the wall.
	toward = -toward.normalized() if toward.z > 0 else toward.normalized()
	_rod(s, at, foot, top, 0.03, GREY_WOOD, fin(F.WOOD, 0, 0, r))
	_box(s, at, top, Vector3(0.46, 0, 0), up * 0.04, toward * 0.05, GREY_WOOD, fin(F.WOOD, 0, 0, r))
	for i in 7:
		var x := -0.2 + i * 0.4 / 6.0
		_box(s, at, top + Vector3(x, 0, 0) + toward * 0.065, Vector3(0.012, 0, 0), up * 0.012, toward * 0.08, IRON, fin(F.IRON, 0, 0, r))


## A short ladder leaning against the wall, `length` long.
static func add_ladder(bag: Dictionary, at: Transform3D, length: float, rng: RandomNumberGenerator) -> void:
	var s: Soup = bag["mid"]
	var r := rng.randf()
	var tilt := deg_to_rad(rng.randf_range(72.0, 78.0))
	var up := Vector3(0, sin(tilt), -cos(tilt))
	var foot := Vector3(0, 0, cos(tilt) * length + 0.05)
	var col := _shade(GREY_WOOD, rng)
	for k: float in [-0.22, 0.22]:
		_beam(s, at, foot + Vector3(k, 0, 0), foot + Vector3(k, 0, 0) + up * length, 0.05, 0.07, col, fin(F.WOOD, 0, 0, r))
	var t := 0.25
	while t < length - 0.1:
		var p := foot + up * t
		_rod(s, at, p + Vector3(-0.22, 0, 0), p + Vector3(0.22, 0, 0), 0.035, col, fin(F.WOOD, 0, 0, r))
		t += 0.3
	var mid := foot + up * length * 0.5
	_solid(bag, at, mid, Vector3(0.55, length, 0.1), Basis(Vector3.RIGHT, tilt - PI * 0.5))


## A handbarrow (two poles and a slatted bed) stood on end against the wall.
static func add_handbarrow(bag: Dictionary, at: Transform3D, rng: RandomNumberGenerator) -> void:
	var s: Soup = bag["mid"]
	var r := rng.randf()
	var length := 1.8
	var tilt := deg_to_rad(rng.randf_range(76.0, 82.0))
	var up := Vector3(0, sin(tilt), -cos(tilt))
	var foot := Vector3(0, 0, cos(tilt) * length + 0.1)
	var col := _shade(WOOD, rng)
	for k: float in [-0.3, 0.3]:
		_beam(s, at, foot + Vector3(k, 0, 0), foot + Vector3(k, 0, 0) + up * length, 0.045, 0.055, col, fin(F.WOOD, 0, 0, r))
	var t := 0.55
	while t < 1.3:
		var p := foot + up * t + Vector3(0, 0, 0.04)
		_box(s, at, p, Vector3(0.66, 0, 0), up * 0.09, Vector3(0, up.z, -up.y) * -0.02, col, fin(F.WOOD, 0, 0, r))
		t += 0.13
	_solid(bag, at, foot + up * length * 0.5, Vector3(0.7, length, 0.12), Basis(Vector3.RIGHT, tilt - PI * 0.5))


## An unlit lantern on a short bracket, `height` up.
static func add_lantern(bag: Dictionary, at: Transform3D, height := 2.3, r := 0.5) -> void:
	var s: Soup = bag["near"]
	var f := fin(F.IRON, 0, 0, r)
	_blk(s, at, Vector3(0, height - 0.1, 0.01), Vector3(0.06, 0.3, 0.02), IRON, f)
	_blk(s, at, Vector3(0, height, 0.2), Vector3(0.025, 0.025, 0.38), IRON, f)
	_beam(s, at, Vector3(0, height - 0.22, 0.02), Vector3(0, height - 0.01, 0.26), 0.02, 0.02, IRON, f)
	var c := Vector3(0, height - 0.26, 0.36)
	_blk(s, at, c + Vector3(0, 0.22, 0), Vector3(0.012, 0.06, 0.012), IRON, f)
	_blk(s, at, c + Vector3(0, 0.15, 0), Vector3(0.2, 0.035, 0.2), IRON, f)
	_box(s, at, c + Vector3(0, 0.185, 0), Vector3(0.09, 0, 0.09), Vector3(0, 0.05, 0), Vector3(-0.09, 0, 0.09), IRON, f)
	_blk(s, at, c, Vector3(0.16, 0.24, 0.16), Color(0.3, 0.25, 0.16), fin(F.GLASS, 0, 0, r))
	_blk(s, at, c - Vector3(0, 0.135, 0), Vector3(0.19, 0.03, 0.19), IRON, f)


## A boot scraper at the wall foot beside a door.
static func add_scraper(bag: Dictionary, at: Transform3D, r := 0.5) -> void:
	var s: Soup = bag["near"]
	_blk(s, at, Vector3(0, 0.05, 0.16), Vector3(0.38, 0.1, 0.24), STONE, fin(F.STONE, 0, 0, r))
	for k: float in [-0.15, 0.15]:
		_blk(s, at, Vector3(k, 0.18, 0.16), Vector3(0.022, 0.18, 0.022), IRON, fin(F.IRON, 0, 0, r))
	_blk(s, at, Vector3(0, 0.22, 0.16), Vector3(0.3, 0.035, 0.006), IRON, fin(F.IRON, 0, 0, r))


## A mounting block: three stone steps rising toward the wall.
static func add_mounting_block(bag: Dictionary, at: Transform3D, rng: RandomNumberGenerator) -> void:
	var s: Soup = bag["mid"]
	var r := rng.randf()
	var col := _shade(STONE, rng)
	for i in 3:
		var h := 0.25 * (i + 1)
		var d := 0.9 - 0.3 * i
		_blk(s, at, Vector3(0, h * 0.5, 0.05 + d * 0.5), Vector3(0.7, h, d), col, fin(F.STONE, 0, 0, r + i * 0.1))
	_solid(bag, at, Vector3(0, 0.375, 0.5), Vector3(0.7, 0.75, 0.9))


## A hitching rail: two posts and a rail with iron rings. Origin at its middle.
static func add_hitching_rail(bag: Dictionary, at: Transform3D, rng: RandomNumberGenerator) -> void:
	var s: Soup = bag["mid"]
	var r := rng.randf()
	var col := _shade(GREY_WOOD, rng)
	for k: float in [-0.95, 0.95]:
		_blk(s, at, Vector3(k, 0.52, 0), Vector3(0.13, 1.04, 0.13), col, fin(F.WOOD, 0, 0, r))
	_blk(s, at, Vector3(0, 0.98, 0), Vector3(2.1, 0.09, 0.08), col, fin(F.WOOD, 0, 0, r))
	for k: float in [-0.45, 0.45]:
		_cyl(s, at, Vector3(k, 0.88, 0.05), Vector3(0, 0.12, 0), Vector3(0, 0, 0.012), Vector3(0.12, 0, 0), IRON, fin(F.IRON, 0, 0, r))
	_solid(bag, at, Vector3(0, 0.52, 0), Vector3(2.1, 1.04, 0.13))


## A horse trough 1.8 long: stone, or a hollowed log. Origin at its middle.
static func add_trough(bag: Dictionary, at: Transform3D, stone: bool, rng: RandomNumberGenerator) -> void:
	var s: Soup = bag["mid"]
	var r := rng.randf()
	var water := Color(0.05, 0.08, 0.07)
	if stone:
		var col := _shade(STONE, rng)
		var f := fin(F.STONE, 0, 0, r)
		_blk(s, at, Vector3(0, 0.06, 0), Vector3(1.8, 0.12, 0.6), col, f)
		for k: float in [-0.26, 0.26]:
			_blk(s, at, Vector3(0, 0.4, k), Vector3(1.8, 0.56, 0.08), col, f)
		for k: float in [-0.86, 0.86]:
			_blk(s, at, Vector3(k, 0.4, 0), Vector3(0.08, 0.56, 0.44), col, f)
		_blk(s, at, Vector3(0, 0.6, 0), Vector3(1.64, 0.01, 0.44), water, fin(F.WATER, 0, 0, r))
		_solid(bag, at, Vector3(0, 0.34, 0), Vector3(1.8, 0.68, 0.6))
	else:
		# The log's axis along X; its own X (the cut's direction) up.
		var rad := 0.3
		var cut := 0.13
		_cyl(s, at, Vector3(0, rad, 0), Vector3(0, rad * 2.0, 0), Vector3(1.8, 0, 0), Vector3(0, 0, rad * 2.0),
			_shade(Color(0.33, 0.25, 0.17), rng), fin(F.LOG, cut, 0, r))
		var wy := cut - 0.03
		var chord := 2.0 * sqrt(rad * rad - wy * wy) - 0.02
		_blk(s, at, Vector3(0, rad + wy, 0), Vector3(1.74, 0.01, chord), water, fin(F.WATER, 0, 0, r))
		for k: float in [-0.6, 0.6]:
			for side: float in [-1.0, 1.0]:
				_blk(s, at, Vector3(k, 0.05, side * 0.27), Vector3(0.12, 0.1, 0.1), DARK_WOOD, fin(F.WOOD, 0, 0, r))
		_solid(bag, at, Vector3(0, 0.22, 0), Vector3(1.8, 0.44, 0.6))


## A flower box on a sill `sill` high, `width` long.
static func add_flower_box(bag: Dictionary, at: Transform3D, sill: float, width: float, rng: RandomNumberGenerator) -> void:
	var s: Soup = bag["mid"]
	var r := rng.randf()
	var box_col: Color = SHUTTER_PAINTS[rng.randi() % SHUTTER_PAINTS.size()] if rng.randf() < 0.5 else _shade(WOOD, rng)
	_blk(s, at, Vector3(0, sill + 0.09, 0.14), Vector3(width, 0.18, 0.2), box_col, fin(F.WOOD, 0, 0, r))
	for k: float in [-1.0, 1.0]:
		_beam(s, at, Vector3(k * (width * 0.5 - 0.1), sill - 0.16, 0.0), Vector3(k * (width * 0.5 - 0.1), sill, 0.2),
			0.025, 0.012, IRON, fin(F.IRON, 0, 0, r))
	var bloom: Color = FLOWER_COLOURS[rng.randi() % FLOWER_COLOURS.size()]
	_blk(s, at, Vector3(0, sill + 0.18 + 0.11, 0.145), Vector3(width - 0.03, 0.26, 0.2), bloom, fin(F.FLOWERS, 0, 0, r))
	_blk(s, at, Vector3(0, sill + 0.17, 0.14), Vector3(width - 0.04, 0.02, 0.17), Color(0.2, 0.14, 0.09), fin(F.SOIL, 0, 0, r))


## Two shutters ajar at a window `w` x `h` whose sill is `sill` high (origin
## below the window's middle). `open`: how far each leaf is open, degrees
## (0 shut, 180 flat on the wall).
static func add_shutters(bag: Dictionary, at: Transform3D, sill: float, w: float, h: float, paint: Color, open_l: float, open_r: float, r := 0.5) -> void:
	var s: Soup = bag["mid"]
	for k: float in [-1.0, 1.0]:
		var a := deg_to_rad(open_l if k < 0 else open_r)
		# The leaf points from its hinge back across the window when shut.
		var d := Vector3(-k * cos(a), 0, sin(a))
		var hinge := Vector3(k * w * 0.5, sill + h * 0.5, 0.035)
		var nrm := Vector3.UP.cross(d).normalized()
		_box(s, at, hinge + d * (w * 0.25), d * (w * 0.5), Vector3(0, h, 0), nrm * 0.035, paint, fin(F.WOOD, 3.0, 0, r))


## A small pentice roof of shingles over a door, `width` wide, its foot
## `height` up.
static func add_canopy(bag: Dictionary, at: Transform3D, width: float, height: float, rng: RandomNumberGenerator) -> void:
	var s: Soup = bag["mid"]
	var r := rng.randf()
	var depth := 0.95
	var rise := 0.42
	var col := _shade(DARK_WOOD, rng)
	_blk(s, at, Vector3(0, height + rise + 0.02, 0.05), Vector3(width + 0.1, 0.14, 0.1), col, fin(F.WOOD, 0, 0, r))
	var slope := Vector3(0, -rise, depth).normalized()
	var nrm := Vector3.RIGHT.cross(slope)
	if nrm.y < 0.0:
		nrm = -nrm
	var run := Vector3(0, rise, depth).length() + 0.1
	var c := Vector3(0, height + rise * 0.5 + 0.06, depth * 0.5 + 0.03)
	_box(s, at, c, Vector3(width + 0.2, 0, 0), nrm * 0.06, slope * run, _shade(SHINGLE, rng), fin(F.SHINGLES, 7.0, 0, r))
	for k: float in [-1.0, 1.0]:
		var x := k * (width * 0.5 - 0.1)
		_beam(s, at, Vector3(x, height - 0.45, 0.03), Vector3(x, height - 0.03, depth - 0.15), 0.07, 0.07, col, fin(F.WOOD, 0, 0, r))
		_beam(s, at, Vector3(x, height + rise - 0.05, 0.05), Vector3(x, height - 0.02, depth - 0.05), 0.06, 0.08, col, fin(F.WOOD, 0, 0, r))
	_solid(bag, at, c, Vector3(width + 0.2, 0.12, run), Basis(Vector3.RIGHT, atan2(rise, depth)))


## A cellar hatch at the wall foot: two plank leaves on a sloping stone cheek.
static func add_cellar_hatch(bag: Dictionary, at: Transform3D, rng: RandomNumberGenerator) -> void:
	var s: Soup = bag["mid"]
	var r := rng.randf()
	var rise := 0.45
	var depth := 0.95
	var slope := Vector3(0, -rise + 0.1, depth).normalized()
	var nrm := Vector3.RIGHT.cross(slope)
	if nrm.y < 0.0:
		nrm = -nrm
	var run := Vector3(0, rise - 0.1, depth).length()
	var top := Vector3(0, (rise + 0.1) * 0.5, depth * 0.5)
	# The stone cheek reaches down into the ground under the slope.
	_box(s, at, top - nrm * 0.28, Vector3(1.34, 0, 0), nrm * 0.5, slope * (run + 0.08), _shade(STONE, rng), fin(F.STONE, 0, 0, r))
	var col := _shade(WOOD, rng, 0.2)
	for k: float in [-1.0, 1.0]:
		var c := top + Vector3(k * 0.28, 0, 0) + nrm * 0.035
		_box(s, at, c, Vector3(0.54, 0, 0), nrm * 0.05, slope * run, col, fin(F.WOOD, 4.0, 0, r))
		for t: float in [-0.3, 0.3]:
			_box(s, at, c + slope * (t * run) + nrm * 0.03, Vector3(0.5, 0, 0), nrm * 0.012, slope * 0.05, IRON, fin(F.IRON, 0, 0, r))
	_cyl(s, at, top + Vector3(0, 0, 0) + nrm * 0.07, nrm * 0.012, Vector3(0.1, 0, 0), slope * 0.1, IRON, fin(F.IRON, 0, 0, r))
	_solid(bag, at, top - nrm * 0.1, Vector3(1.34, 0.3, run + 0.08), Basis(Vector3.RIGHT, atan2(rise - 0.1, depth)))


## Flat stone steps before a door: one or two slabs.
static func add_steps(bag: Dictionary, at: Transform3D, two: bool, rng: RandomNumberGenerator) -> void:
	var s: Soup = bag["mid"]
	var r := rng.randf()
	var col := _shade(STONE, rng)
	if two:
		_blk(s, at, Vector3(0, 0.065, 0.38), Vector3(1.5, 0.13, 0.76), col, fin(F.STONE, 0, 0, r))
		_blk(s, at, Vector3(0, 0.13, 0.19), Vector3(1.3, 0.26, 0.38), col * 0.95, fin(F.STONE, 0, 0, r + 0.3))
		_solid(bag, at, Vector3(0, 0.13, 0.38), Vector3(1.5, 0.26, 0.76))
	else:
		_blk(s, at, Vector3(0, 0.07, 0.24), Vector3(1.35, 0.14, 0.48), col, fin(F.STONE, 0, 0, r))
		_solid(bag, at, Vector3(0, 0.07, 0.24), Vector3(1.35, 0.14, 0.48))


## A shop window's shutters let down as a counter and propped up as an awning.
static func add_shop_counter(bag: Dictionary, at: Transform3D, sill: float, w: float, h: float, rng: RandomNumberGenerator) -> void:
	var s: Soup = bag["mid"]
	var n: Soup = bag["near"]
	var r := rng.randf()
	var col: Color = SHUTTER_PAINTS[rng.randi() % SHUTTER_PAINTS.size()]
	var deep := 0.55
	_blk(s, at, Vector3(0, sill - 0.02, deep * 0.5 + 0.03), Vector3(w, 0.04, deep), col, fin(F.WOOD, 5.0, 0, r))
	for k: float in [-1.0, 1.0]:
		_blk(s, at, Vector3(k * (w * 0.5 - 0.08), (sill - 0.04) * 0.5, deep - 0.05), Vector3(0.05, sill - 0.04, 0.05), DARK_WOOD, fin(F.WOOD, 0, 0, r))
	# The upper shutter, hinged at the lintel, propped up 25 degrees.
	var a := deg_to_rad(25.0)
	var d := Vector3(0, sin(a), cos(a))
	var hinge := Vector3(0, sill + h, 0.04)
	_box(s, at, hinge + d * 0.3, Vector3(w, 0, 0), Vector3(0, cos(a), -sin(a)) * 0.04, d * 0.6, col, fin(F.WOOD, 5.0, 0, r))
	for k: float in [-1.0, 1.0]:
		_rod(n, at, Vector3(k * (w * 0.5 - 0.1), sill, 0.08), hinge + d * 0.58 + Vector3(k * (w * 0.5 - 0.1), -0.02, 0), 0.03, DARK_WOOD, fin(F.WOOD, 0, 0, r))
	# Goods: loaves, pots, bolts of cloth; a few blobs of colour.
	var x := -w * 0.5 + 0.15
	while x < w * 0.5 - 0.15:
		var gc := Color.from_hsv(rng.randf(), rng.randf_range(0.2, 0.6), rng.randf_range(0.35, 0.75))
		if rng.randf() < 0.5:
			_cyl(n, at, Vector3(x, sill + 0.08, rng.randf_range(0.18, 0.4)), Vector3(0.13, 0, 0), Vector3(0, 0.16, 0), Vector3(0, 0, 0.13), gc, fin(F.PLAIN, 0, 0, r))
		else:
			_blk(n, at, Vector3(x, sill + 0.05, rng.randf_range(0.18, 0.4)), Vector3(0.2, 0.1, 0.14), gc, fin(F.PLAIN, 0, 0, r))
		x += rng.randf_range(0.2, 0.35)
	_solid(bag, at, Vector3(0, sill * 0.5, deep * 0.5 + 0.03), Vector3(w, sill, deep))


# ---- Dressing a whole front. ----

## Dress one house front. `a` -> `b` is its base line on the ground, the
## street on the right of it (seen from above, walking from a to b); `height`
## is up to the eaves. `seed` picks the mix and the density.
## `opts` (all optional):
##   kind: "shop" or "dwelling" (else chosen by the seed);
##   doors: PackedFloat32Array of door middles along the line, m (else made up);
##   windows: Array of [x, sill, w, h] (else made up on a 3.2 m storey);
##   openings: true to draw doors and windows (for plain boxes);
##   density: 0..1 scale on how much is put up (default by seed 0.55-1);
##   showcase: true to put up every kind of piece the front can take;
##   yard: true to add a trough, hitching rail and mounting block.
## Returns the bag's new entries for this front: {"kind", "doors", "windows"}.
static func dress_front(bag: Dictionary, a: Vector3, b: Vector3, height: float, seed: int, opts := {}) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(seed) ^ 0x5eed
	var along := b - a
	along.y = 0.0
	var length := along.length()
	var x_dir := along / length
	var z_dir := x_dir.cross(Vector3.UP)
	var frame := Transform3D(Basis(x_dir, Vector3.UP, z_dir), a)
	var showcase: bool = opts.get("showcase", false)
	var shop: bool = opts.get("kind", "shop" if rng.randf() < 0.45 else "dwelling") == "shop"
	var density: float = opts.get("density", rng.randf_range(0.55, 1.0))
	if showcase:
		density = 1.0
	var chance := func(p: float) -> bool: return rng.randf() < p * density

	# Doors, and the 1.2 m clear zone each keeps on the ground in front.
	var doors: PackedFloat32Array = opts.get("doors", PackedFloat32Array())
	if doors.is_empty():
		doors.append(rng.randf_range(1.6, length - 1.6) if length > 4.0 else length * 0.5)
		if not shop and length > 8.0 and rng.randf() < 0.3:
			var d2 := doors[0] + (4.0 if doors[0] < length * 0.5 else -4.0)
			if d2 > 1.4 and d2 < length - 1.4:
				doors.append(d2)
	var taken: Array[Vector2] = []
	for d in doors:
		taken.append(Vector2(d - 0.75, d + 0.75))

	# Windows: [x, sill, w, h]. Ground floor away from doors; upper storeys
	# in a row.
	var windows: Array = opts.get("windows", [])
	var shop_window := -1
	if windows.is_empty():
		var x := 1.1
		while x < length - 0.8:
			var w := rng.randf_range(0.8, 1.0)
			var wide := shop and shop_window < 0 and absf(x - doors[0]) > 2.1
			if wide:
				w = 1.7
			var clear := true
			for d in doors:
				if absf(x - d) < 0.55 + 0.45 + w * 0.5:
					clear = false
			if clear and x + w * 0.5 < length - 0.4 and x - w * 0.5 > 0.4:
				if wide:
					shop_window = windows.size()
					windows.append([x, 0.85, w, 1.25])
				else:
					windows.append([x, 0.95, w, 1.1])
				x += w + rng.randf_range(1.2, 2.2)
			else:
				x += 0.4
		var storey := 3.2
		var f := 1
		while f * storey + 0.9 + 1.4 < height - 0.4:
			var step := rng.randf_range(2.3, 2.9)
			var n := maxi(1, int((length - 1.2) / step))
			var start := (length - (n - 1) * step) * 0.5
			for i in n:
				windows.append([start + i * step, f * storey + 0.9, 0.85, 1.25])
			f += 1
	else:
		for i in windows.size():
			if shop and windows[i][1] < 2.0 and windows[i][2] >= 1.4:
				shop_window = i

	var put := func(x: float, w: float) -> bool:
		if x - w * 0.5 < 0.25 or x + w * 0.5 > length - 0.25:
			return false
		var span := Vector2(x - w * 0.5, x + w * 0.5)
		for t in taken:
			if span.x < t.y and span.y > t.x:
				return false
		taken.append(span)
		return true
	var at := func(x: float) -> Transform3D:
		return frame * Transform3D(Basis.IDENTITY, Vector3(x, 0, 0))
	var r := rng.randf()

	if opts.get("openings", false):
		var near: Soup = bag["near"]
		for d in doors:
			_blk(near, at.call(d), Vector3(0, 1.08, 0.02), Vector3(1.1, 2.16, 0.04), _shade(DARK_WOOD, rng), fin(F.WOOD, 6.0, 0, rng.randf()))
			_blk(near, at.call(d), Vector3(0, 2.22, 0.06), Vector3(1.3, 0.16, 0.12), _shade(STONE, rng), fin(F.STONE, 0, 0, r))
		for win in windows:
			_blk(near, at.call(win[0]), Vector3(0, win[1] + win[3] * 0.5, 0.012), Vector3(win[2], win[3], 0.024), Color(0.05, 0.06, 0.07), fin(F.WINDOW, 0, 0, r))
			_blk(near, at.call(win[0]), Vector3(0, win[1] - 0.04, 0.05), Vector3(win[2] + 0.16, 0.08, 0.1), _shade(STONE, rng), fin(F.STONE, 0, 0, r))
	# Eaves gutter, which the downpipes hang from.
	var gutter := false

	var shutter_paint: Color = SHUTTER_PAINTS[rng.randi() % SHUTTER_PAINTS.size()]
	var has_shutters: bool = showcase or chance.call(0.75)
	var bloom_rate := 0.35 if shop else 0.65
	var under_window := {}

	# Shop: sign, canopy, counter, lantern, scraper; horses at some trades.
	var emblem := rng.randi() % EMBLEMS.size()
	if shop:
		var d0: float = doors[0]
		# The sign hangs on the side away from the shop window (its awning),
		# clear of the canopy over the door.
		var side := 1.0 if d0 < length * 0.5 else -1.0
		if shop_window >= 0:
			side = -signf(windows[shop_window][0] - d0)
		var canopy := 0.0
		if showcase or chance.call(0.85):
			canopy = rng.randf_range(1.6, 2.2)
			add_canopy(bag, at.call(d0), canopy, 2.45, rng)
		var off := canopy * 0.5 + rng.randf_range(0.8, 1.0) if canopy > 0.0 else rng.randf_range(1.0, 1.4)
		var sx := d0 + side * off
		if sx < 0.5 or sx > length - 0.5:
			sx = d0 - side * off
		add_sign(bag, at.call(sx), emblem, SIGN_PAINTS[rng.randi() % SIGN_PAINTS.size()],
			rng.randf_range(0.6, 0.9), rng.randf_range(0.45, 0.7), 3.0, rng.randf())
		var lx := d0 - signf(sx - d0) * (canopy * 0.5 + 0.3 if canopy > 0.0 else 0.85)
		if shop_window >= 0:
			var win: Array = windows[shop_window]
			if put.call(win[0], win[2]):
				add_shop_counter(bag, at.call(win[0]), win[1], win[2], win[3], rng)
				under_window[shop_window] = true
		if showcase or chance.call(0.6):
			add_lantern(bag, at.call(lx), 2.3, r)
		if (showcase or chance.call(0.5)) and put.call(d0 - side * 1.0, 0.4):
			add_scraper(bag, at.call(d0 - side * 1.0), r)
		if showcase or chance.call(0.6):
			add_steps(bag, at.call(d0), rng.randf() < 0.4, rng)
		if emblem in HORSE_TRADES or opts.get("yard", false) or chance.call(0.15):
			_yard(bag, frame, length, doors, rng, opts.get("yard", false))
	else:
		# Dwelling: butt under the downpipe at a corner, firewood, tools,
		# flower boxes, a hatch, a bench spot for the kit.
		var corner := 0.75 if rng.randf() < 0.5 else length - 0.75
		if (showcase or chance.call(0.9)) and put.call(corner, 0.85):
			add_butt(bag, at.call(corner), height - 0.25, rng, showcase or chance.call(0.5))
			gutter = true
		var d0: float = doors[0]
		if showcase or chance.call(0.7):
			add_lantern(bag, at.call(d0 + 0.85), 2.25, r)
		if showcase or chance.call(0.5):
			add_steps(bag, at.call(d0), false, rng)
		# Firewood under a ground-floor window.
		for i in windows.size():
			var win: Array = windows[i]
			if win[1] > 2.0:
				continue
			if (showcase and not under_window.has(-1)) or chance.call(0.45):
				var wide: float = win[2] + rng.randf_range(0.4, 0.9)
				if put.call(win[0], wide):
					add_firewood(bag, at.call(win[0]), wide, minf(win[1] - 0.45, rng.randf_range(0.55, 0.9)), rng)
					under_window[i] = true
					under_window[-1] = true
		# A bench by the door for the kit, the tools beside it.
		var bx := d0 + (1.75 if rng.randf() < 0.5 else -1.75)
		if (showcase or chance.call(0.6)) and put.call(bx, 1.5):
			bag["spots"].append(["bench", at.call(bx) * Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.3))])
			var tx := bx + 1.0 * signf(bx - d0)
			if put.call(tx, 0.5):
				if rng.randf() < 0.5:
					add_broom(bag, at.call(tx), r)
				else:
					add_rake(bag, at.call(tx), r)
		for k in 2:
			if showcase or chance.call(0.4):
				var tx := rng.randf_range(0.6, length - 0.6)
				if put.call(tx, 0.45):
					if k == 0:
						add_broom(bag, at.call(tx), r)
					else:
						add_rake(bag, at.call(tx), r)
		if showcase or chance.call(0.3):
			var lx := rng.randf_range(0.8, length - 0.8)
			if put.call(lx, 0.6):
				add_ladder(bag, at.call(lx), rng.randf_range(2.0, 2.6), rng)
		if showcase or chance.call(0.25):
			var hx := rng.randf_range(0.8, length - 0.8)
			if put.call(hx, 0.75):
				add_handbarrow(bag, at.call(hx), rng)
		if showcase or chance.call(0.35):
			var cx := rng.randf_range(1.0, length - 1.0)
			if put.call(cx, 1.4):
				add_cellar_hatch(bag, at.call(cx), rng)
		if opts.get("yard", false):
			_yard(bag, frame, length, doors, rng, true)

	# Shutters and flower boxes on the windows.
	for i in windows.size():
		var win: Array = windows[i]
		if i == shop_window:
			continue
		if has_shutters:
			var ol := rng.randf_range(95.0, 175.0) if rng.randf() < 0.8 else rng.randf_range(20.0, 60.0)
			var orr := rng.randf_range(95.0, 175.0) if rng.randf() < 0.8 else rng.randf_range(20.0, 60.0)
			add_shutters(bag, at.call(win[0]), win[1], win[2], win[3], _shade(shutter_paint, rng, 0.08), ol, orr, rng.randf())
		var ground_floor: bool = win[1] < 2.0
		if not under_window.has(i) and (chance.call(bloom_rate) or (showcase and i % 2 == 0)):
			if not ground_floor or put.call(win[0], win[2] + 0.1):
				add_flower_box(bag, at.call(win[0]), win[1], win[2] + rng.randf_range(0.0, 0.2), rng)
	if gutter:
		_blk(bag["mid"], frame, Vector3(length * 0.5, height - 0.2, 0.09), Vector3(length, 0.1, 0.16), DARK_WOOD, fin(F.WOOD, 0, 0, r))
	# A drain or two from the wall even without a butt.
	if chance.call(0.3):
		var dx := rng.randf_range(0.5, length - 0.5)
		if put.call(dx, 0.35):
			add_drain(bag, at.call(dx), rng.randf_range(1.0, 2.0), r)
	return {"kind": "shop" if shop else "dwelling", "doors": doors, "windows": windows, "emblem": emblem if shop else -1}


## A trough, a hitching rail and a mounting block before a front.
static func _yard(bag: Dictionary, frame: Transform3D, length: float, doors: PackedFloat32Array, rng: RandomNumberGenerator, all: bool) -> void:
	var d0 := doors[0]
	var side := 1.0 if d0 < length * 0.5 else -1.0
	var x := clampf(d0 + side * 2.6, 1.3, length - 1.3)
	if absf(x - d0) < 1.9:
		x = clampf(d0 - side * 2.6, 1.3, length - 1.3)
	var rail := frame * Transform3D(Basis.IDENTITY, Vector3(x, 0, 2.3))
	add_hitching_rail(bag, rail, rng)
	add_trough(bag, frame * Transform3D(Basis.IDENTITY, Vector3(x, 0, 1.45)), rng.randf() < 0.55, rng)
	if all or rng.randf() < 0.6:
		var mx := clampf(x + side * 1.6, 0.5, length - 0.5)
		if absf(mx - d0) > 1.1:
			add_mounting_block(bag, frame * Transform3D(Basis.IDENTITY, Vector3(mx, 0, 0)), rng)


## Every piece of the family before two plain 10 m house fronts (a shop and
## a dwelling, 10 m to the eaves), one street's side, about 20 x 5 m. Its
## origin is the middle of the fronts' foot, the street toward +Z.
static func specimens(seed: int) -> Node3D:
	var root := Node3D.new()
	root.name = "StreetSpecimens%d" % seed
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var bag := new_set()
	var plaster := [Color(0.82, 0.78, 0.68), Color(0.74, 0.68, 0.56), Color(0.7, 0.62, 0.52), Color(0.78, 0.74, 0.7)]
	var sign_spots: Array = []
	for i in 2:
		var x0 := -10.0 + i * 10.0
		var house := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(10.0, 10.0, 6.0)
		var hm := StandardMaterial3D.new()
		hm.albedo_color = plaster[(seed + i) % plaster.size()]
		hm.roughness = 0.95
		bm.material = hm
		house.mesh = bm
		house.position = Vector3(x0 + 5.0, 5.0, -3.0)
		root.add_child(house)
		var before: int = bag["signs"].size()
		dress_front(bag, Vector3(x0, 0, 0), Vector3(x0 + 10.0, 0, 0), 10.0, seed * 7 + i,
			{"kind": "shop" if i == 0 else "dwelling", "openings": true, "showcase": true, "yard": i == 0})
		for k in range(before, bag["signs"].size()):
			sign_spots.append(bag["signs"][k][0].origin)
	commit(bag, root, "Dressing")
	root.set_meta("signs", sign_spots)
	root.set_meta("solids", bag["solids"])
	root.set_meta("spots", bag["spots"])
	root.set_meta("butts", bag["butts"])
	return root
