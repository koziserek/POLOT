extends RefCounted
## Torches, braziers, fire baskets, a beacon and a forge: fire for the
## citadel's gates, walls and towers, by day and above all by night.
##
## Use: make one builder for a whole area, call a piece function per fire,
## then `commit()` once. Everything of a kind shares one MultiMesh per square
## of ground and one material, so a thousand fires cost a handful of draws.
##
##   var fires := Fire.new()
##   fires.wall_torch(xf)      # xf: on the wall face, +Z out of the wall
##   fires.brazier(xf)         # xf: on the ground, Y up
##   var group := fires.commit(parent, "Fires", false)
##   Fire.set_wind(group, wind)   # m/s, world axes
##   Fire.set_lamp(group, 1.0)    # 0 day, 1 night (v2 drives `lamp` itself)
##
## Pieces (sizes in m; tris = iron boxes x12 + cylinders x32, flames 2 each):
## - Wall torch: wall plate, arm 0.3 with strut, ring, wooden stick Ø0.045 x
##   0.6 leaning 20 deg out, pitch head. Flame 0.28 x 0.6 plus core.
##   6 iron parts, 132 tris; 2 flame quads. Not solid. Mount 2.2-2.4 m up.
## - Brazier: tripod 1.1 tall, bowl Ø0.6 with hoops, coals, charred logs,
##   foot ring. 23 parts, 396 tris; 4 quads (2 tongues, core, sparks).
##   Solid box 0.7 x 1.2 x 0.7 (centre 0.6 up).
## - Cresset (fire basket on a pole): stone foot 0.4, wooden pole Ø0.1,
##   iron socket, flared basket of 6 rods and 2 hexagon rings, 2.7 tall in
##   all. 26 parts, 452 tris; 4 quads. Solid: pole box 0.15 x 2.3 x
##   0.15 plus basket box 0.55 x 0.45 x 0.55 at 2.3-2.75 (or one beam box
##   0.55 x 2.75 x 0.55 if the map's colliders are coarse).
## - Beacon (watch-fire for a tower top): four splayed legs, a basket 1.5
##   across of 12 rods and 3 twelve-sided hoops, a heap of logs and coals.
##   76 parts, 1232 tris; 8 quads. Solid box 1.6 x 1.7 x 1.6.
## - Forge hearth: stone hearth 1.4 x 0.8 x 1.0 with a fire pit, hood and
##   chimney to 3.65 m, bellows, anvil on a stump. 19 parts, 268 tris;
##   3 quads, a red glow. Solid: hearth 1.4 x 0.8 x 1.0; hood and chimney
##   1.5 x 1.9 x 1.05 from 1.75 up; anvil 0.5 x 0.8 x 0.4.
##
## Draws: iron in two Soups per 48 m square (braziers, poles, beacons and
## forges with shadows, reach 330 m; torches without, reach 150 m), each a
## box and a cylinder MultiMesh: up to 4 draws per square (+ shadow passes
## for the shadowed one). Flames: 1 MultiMesh per 192 m square, reach 600 m,
## no shadow. Glow discs: 1 per 192 m square, reach 260 m. A specimens
## group (9 fires) measured 20 MultiMeshes, because it sits across the
## square borders at the origin (4 squares x 2 Soups x box/cylinder, plus
## 2 flame and 2 glow); inside one square it would be 6. A whole map of a
## few hundred fires stays well below 100 draws.
##
## Light, two ways (shown side by side in fire_preview.gd --night):
## - Cheap fake, always on: the glow discs (props_fire_glow.gdshader), an
##   additive soft disc on the paving under each fire and on the wall behind
##   each torch. One draw for all; the cost is fill rate of a few hundred
##   pixels to a few screens of additive blending when close. They lie flat:
##   on sloped or stepped ground place them by the ground's normal, or use
##   night_pools.gd's deferred light volumes instead (append fire positions
##   to its `lay()`), which follow any surface but cost a depth read.
## - Real light, optional (`commit(..., true)` or `add_light()`): one
##   OmniLight3D per fire, no shadows, Godot's distance fade off by 45 m, and
##   one small script for all of them (`Flicker`) that wobbles the energy
##   +-10 %. In this map the lanterns already hold 64 lights; give fires a
##   light only where the pilot passes close (gates, the T7 court) or feed
##   their places to night_lights.gd's pool (`light_places()`).
##
## Where in the city: torches in pairs every 8 m in gate passages and the
## barbican tunnel at 2.4 m; braziers every ~40 m on the inner side of the
## wall-walk and one per outer-tower deck; cressets at gates, the T7 court
## and the T6 cistern square; a beacon on T7-TOWER and the gate towers;
## forges in the village smithies (open side facing the street).
##
## Wind: flames and sparks lean with `wind` (uniform per material, set by
## `set_wind`; switch to the `wind_air` global of the audit's 4.0 once it
## exists). Calm: upright and licking; 5 m/s: leaning ~40 deg; 15 m/s: blown
## nearly flat and drawn out.
##
## Quality: on low, drop the sparks (kind 2 instances) and the real lights;
## the glow discs are cheap enough to keep everywhere.

const Soup := preload("res://maps/citadel_soup.gd")
const FLAME := preload("res://maps/shaders/props_fire_flame.gdshader")
const GLOW := preload("res://maps/shaders/props_fire_glow.gdshader")
const IRON := preload("res://maps/shaders/props_fire_iron.gdshader")

enum Kind { TORCH, BRAZIER, CRESSET, BEACON, FORGE }
## Per kind: the real light's energy and range (m).
const LIGHT := {
	Kind.TORCH: Vector2(0.8, 6.0),
	Kind.BRAZIER: Vector2(1.2, 8.0),
	Kind.CRESSET: Vector2(1.3, 9.0),
	Kind.BEACON: Vector2(2.6, 15.0),
	Kind.FORGE: Vector2(1.0, 6.0),
}
## Firelight at about 1900 K, and a forge's deeper red.
const FIRE_COLOUR := Color(1.0, 0.55, 0.22)
const FORGE_COLOUR := Color(1.0, 0.38, 0.12)
## Real lights fade out by this far from the camera (m).
const LIGHT_REACH := 45.0

## Base colours, varied a little per piece.
const IRON_COLOUR := Color(0.10, 0.092, 0.085)
const STONE_COLOUR := Color(0.38, 0.36, 0.32)
const WOOD_COLOUR := Color(0.27, 0.18, 0.11)
const CHAR_COLOUR := Color(0.11, 0.075, 0.05)

## Squares of ground for flames and glow discs (m), and their reach.
const FIRE_CELL := 192.0
const FLAME_REACH := 600.0
const GLOW_REACH := 260.0

## Shadowed iron (braziers, poles, beacons, forges) and unshadowed (torches).
var iron := Soup.new(48.0, 330.0, true)
var small := Soup.new(48.0, 150.0, false)
## Square -> PackedFloat32Array, 16 floats an instance (transform, custom).
var _flames := {}
var _glows := {}
## Every fire's light: [place, kind, seed], for the real lights or for the
## map's own light pools.
var lights: Array = []
## Boxes that should be solid for the drone: [Transform3D of the box's
## centre, size]; the map adds the colliders.
var solids: Array = []
var _rng := RandomNumberGenerator.new()


func _init(seed_value := 1) -> void:
	_rng.seed = seed_value


# --- Pieces -----------------------------------------------------------------

## A torch in an iron bracket on a wall. `at`: on the wall face where the
## bracket is fixed (about 2.2 m above the floor), +Z out of the wall, Y up.
## `floor_drop`: how far below that the floor is, for the glow on it.
func wall_torch(at: Transform3D, floor_drop := 2.2) -> void:
	var col := _iron()
	_box(small, at, Vector3(0.0, -0.05, 0.012), Vector3(0.09, 0.26, 0.024), col)
	_rod(small, at, Vector3(0.0, 0.04, 0.0), Vector3(0.0, 0.04, 0.31), 0.028, col)
	_rod(small, at, Vector3(0.0, -0.16, 0.02), Vector3(0.0, 0.04, 0.21), 0.022, col)
	var ring := Vector3(0.0, 0.04, 0.3)
	_post(small, at, ring - Vector3(0.0, 0.018, 0.0), 0.09, 0.036, col)
	var d := Vector3(0.0, cos(deg_to_rad(20.0)), sin(deg_to_rad(20.0)))
	var top := ring + d * 0.3
	_rod(small, at, ring - d * 0.3, top, 0.045, _vary(WOOD_COLOUR), _wood(), true)
	var s := _seed()
	_rod(small, at, top - d * 0.05, top + d * 0.1, 0.075, CHAR_COLOUR, _coals(0.55, s), true)
	var foot := at * (top + d * 0.06)
	_flame(foot, 0.28, 0.6, s, 0, 1.0)
	_flame(foot, 0.14, 0.32, s, 1, 1.0)
	# Glow on the wall behind it and on the floor below.
	var wall_at := at * Vector3(0.0, top.y + 0.15, 0.02)
	_glow(Transform3D(Basis(at.basis.x, at.basis.z, at.basis.y), wall_at), 2.6, s, 1.0, 0.0)
	_glow_ground(at * Vector3(0.0, -floor_drop, 0.9), 5.0, s, 0.9, 0.0)
	lights.append([foot + Vector3(0.0, 0.25, 0.0), Kind.TORCH, s])


## A standing brazier on three legs. `at`: on the ground, Y up.
func brazier(at: Transform3D) -> void:
	var col := _iron()
	var turn := _rng.randf() * TAU
	var tops: Array[Vector3] = []
	for k in 3:
		var a := turn + TAU * k / 3.0
		var dir := Vector3(cos(a), 0.0, sin(a))
		var top := dir * 0.19 + Vector3(0.0, 0.9, 0.0)
		var foot := dir * 0.37
		_rod(iron, at, foot, top, 0.035, col)
		_box(iron, at, foot + Vector3(0.0, 0.012, 0.0), Vector3(0.09, 0.024, 0.09), col)
		tops.append(dir)
	for k in 3:
		var p0 := tops[k] * 0.305 + Vector3(0.0, 0.33, 0.0)
		var p1 := tops[(k + 1) % 3] * 0.305 + Vector3(0.0, 0.33, 0.0)
		_rod(iron, at, p0, p1, 0.022, col)
	# The bowl: a narrow foot, the wide pan with hoops, a rim ring above it
	# (a closed cylinder would lid the coals), the coals heaped inside.
	_post(iron, at, Vector3(0.0, 0.85, 0.0), 0.4, 0.1, col)
	_post(iron, at, Vector3(0.0, 0.95, 0.0), 0.6, 0.12, col, _bands(3.0))
	_ring(iron, at, 1.02, 0.31, 8, turn, 0.03, col)
	var s := _seed()
	_post(iron, at, Vector3(0.0, 1.02, 0.0), 0.56, 0.04, CHAR_COLOUR, _coals(1.0, s))
	_post(iron, at, Vector3(0.0, 1.04, 0.0), 0.36, 0.06, CHAR_COLOUR, _coals(1.0, s))
	for k in 2:
		var a := turn + 1.2 + k * 1.9
		var dir := Vector3(cos(a), 0.0, sin(a))
		_rod(iron, at, -dir * 0.22 + Vector3(0.0, 1.07, 0.0), dir * 0.2 + Vector3(0.0, 1.12, 0.0), 0.065, CHAR_COLOUR, _wood(), true)
	var foot_at := at * Vector3(0.0, 1.06, 0.0)
	_flame(foot_at, 0.72, 1.0, s, 0, 1.0)
	_flame(at * Vector3(0.1, 1.06, -0.08), 0.5, 0.78, s + 0.37, 0, 1.0)
	_flame(foot_at, 0.38, 0.5, s, 1, 1.0)
	_flame(foot_at + Vector3(0.0, 0.3, 0.0), 0.9, 3.0, s, 2, 1.0, 1.5)
	_glow_ground(at.origin, 7.0, s, 1.0, 0.0)
	lights.append([at * Vector3(0.0, 1.6, 0.0), Kind.BRAZIER, s])
	solids.append([at * Transform3D(Basis(), Vector3(0.0, 0.6, 0.0)), Vector3(0.7, 1.2, 0.7)])


## A fire basket (cresset) on a pole, for wall-walks and gates. `at`: on the
## ground, Y up.
func cresset(at: Transform3D) -> void:
	var col := _iron()
	_box(iron, at, Vector3(0.0, 0.15, 0.0), Vector3(0.4, 0.3, 0.4), _vary(STONE_COLOUR), _stone())
	_rod(iron, at, Vector3(0.0, 0.3, 0.0), Vector3(0.0, 2.24, 0.0), 0.1, _vary(WOOD_COLOUR), _wood(), true)
	_post(iron, at, Vector3(0.0, 2.15, 0.0), 0.13, 0.18, col, _bands(12.0))
	_post(iron, at, Vector3(0.0, 2.32, 0.0), 0.28, 0.03, col)
	var turn := _rng.randf() * TAU
	for k in 6:
		var a := turn + TAU * k / 6.0
		var dir := Vector3(cos(a), 0.0, sin(a))
		_rod(iron, at, dir * 0.13 + Vector3(0.0, 2.32, 0.0), dir * 0.25 + Vector3(0.0, 2.72, 0.0), 0.02, col)
	_ring(iron, at, 2.52, 0.19, 6, turn, 0.018, col)
	_ring(iron, at, 2.71, 0.25, 6, turn, 0.022, col)
	var s := _seed()
	_post(iron, at, Vector3(0.0, 2.34, 0.0), 0.24, 0.06, CHAR_COLOUR, _coals(1.0, s))
	for k in 3:
		var a := turn + 0.5 + TAU * k / 3.0
		var dir := Vector3(cos(a), 0.0, sin(a))
		_rod(iron, at, dir * 0.12 + Vector3(0.0, 2.36, 0.0), -dir * 0.03 + Vector3(0.0, 2.6, 0.0), 0.05, CHAR_COLOUR, _wood(), true)
	var foot := at * Vector3(0.0, 2.42, 0.0)
	_flame(foot, 0.62, 0.85, s, 0, 1.0)
	_flame(at * Vector3(-0.06, 2.42, 0.05), 0.45, 0.65, s + 0.41, 0, 1.0)
	_flame(foot, 0.32, 0.45, s, 1, 1.0)
	_flame(foot + Vector3(0.0, 0.3, 0.0), 0.8, 2.6, s, 2, 1.0, 1.5)
	_glow_ground(at.origin, 8.0, s, 0.9, 0.0)
	lights.append([at * Vector3(0.0, 2.95, 0.0), Kind.CRESSET, s])
	solids.append([at * Transform3D(Basis(), Vector3(0.0, 1.15, 0.0)), Vector3(0.15, 2.3, 0.15)])
	solids.append([at * Transform3D(Basis(), Vector3(0.0, 2.52, 0.0)), Vector3(0.55, 0.45, 0.55)])


## A big watch-fire basket, 1.5 m across, for a tower top. `at`: on the
## deck, Y up. `glow_width`: the glow disc under it, no wider than the
## deck (a flat disc hanging past the deck's edge shows as a lit sheet in
## the air); up to 14 m on open ground.
func beacon(at: Transform3D, glow_width := 6.0) -> void:
	var col := _iron()
	var turn := _rng.randf() * TAU
	for k in 4:
		var a := turn + PI * 0.25 + TAU * k / 4.0
		var dir := Vector3(cos(a), 0.0, sin(a))
		_rod(iron, at, dir * 0.68, dir * 0.5 + Vector3(0.0, 0.92, 0.0), 0.07, col)
		_box(iron, at, dir * 0.68 + Vector3(0.0, 0.02, 0.0), Vector3(0.16, 0.04, 0.16), col)
	_ring(iron, at, 0.3, 0.635, 4, turn, 0.04, col)
	_post(iron, at, Vector3(0.0, 0.9, 0.0), 1.02, 0.05, col)
	for k in 12:
		var a := turn + TAU * k / 12.0
		var dir := Vector3(cos(a), 0.0, sin(a))
		_rod(iron, at, dir * 0.5 + Vector3(0.0, 0.92, 0.0), dir * 0.76 + Vector3(0.0, 1.6, 0.0), 0.035, col)
	_ring(iron, at, 0.94, 0.51, 12, turn, 0.04, col)
	_ring(iron, at, 1.27, 0.63, 12, turn, 0.035, col)
	_ring(iron, at, 1.58, 0.75, 12, turn, 0.045, col)
	var s := _seed()
	_post(iron, at, Vector3(0.0, 0.95, 0.0), 0.96, 0.12, CHAR_COLOUR, _coals(1.0, s))
	for layer in 2:
		for k in 4:
			var a := turn + layer * PI * 0.5
			var across := Vector3(cos(a), 0.0, sin(a))
			var along := Vector3(-across.z, 0.0, across.x)
			var off := across * (k - 1.5) * 0.2 + Vector3(0.0, 1.11 + layer * 0.1, 0.0)
			_rod(iron, at, off - along * 0.45, off + along * 0.45, 0.1, CHAR_COLOUR, _wood(), true)
	for k in 6:
		var a := turn + TAU * (k + 0.5) / 6.0
		var dir := Vector3(cos(a), 0.0, sin(a))
		_rod(iron, at, dir * 0.45 + Vector3(0.0, 1.18, 0.0), dir * 0.06 + Vector3(0.0, 1.75, 0.0), 0.09, CHAR_COLOUR, _wood(), true)
	var foot := at * Vector3(0.0, 1.15, 0.0)
	for k in 4:
		var a := turn + TAU * k / 4.0
		_flame(at * Vector3(cos(a) * 0.28, 1.12, sin(a) * 0.28), 0.95, 2.0, s + 0.23 * k, 0, 1.0)
	_flame(foot, 1.3, 2.7, s + 0.9, 0, 1.0)
	_flame(foot, 0.8, 1.4, s, 1, 1.0)
	_flame(foot + Vector3(0.0, 0.8, 0.0), 1.8, 7.0, s, 2, 1.0, 1.6)
	_flame(foot + Vector3(0.0, 0.6, 0.0), 1.3, 5.0, s + 0.5, 2, 1.0, 1.4)
	_glow_ground(at.origin, glow_width, s, 1.3, 0.0)
	lights.append([at * Vector3(0.0, 2.3, 0.0), Kind.BEACON, s])
	solids.append([at * Transform3D(Basis(), Vector3(0.0, 0.85, 0.0)), Vector3(1.6, 1.7, 1.6)])


## A blacksmith's forge: hearth, hood and chimney, bellows and anvil. `at`:
## on the ground at the middle of the hearth's foot, +Z the open working
## side (the back can stand against a wall at z = -0.5).
func forge(at: Transform3D) -> void:
	var stone := _vary(Color(0.42, 0.33, 0.28))
	var col := _iron()
	_box(iron, at, Vector3(0.0, 0.4, 0.0), Vector3(1.4, 0.8, 1.0), stone, _stone())
	# The fire pit's lip.
	_box(iron, at, Vector3(-0.42, 0.84, 0.0), Vector3(0.14, 0.08, 0.7), stone, _stone())
	_box(iron, at, Vector3(0.42, 0.84, 0.0), Vector3(0.14, 0.08, 0.7), stone, _stone())
	_box(iron, at, Vector3(0.0, 0.84, -0.4), Vector3(0.98, 0.08, 0.14), stone, _stone())
	var s := _seed()
	_box(iron, at, Vector3(0.0, 0.82, 0.02), Vector3(0.7, 0.05, 0.6), CHAR_COLOUR, _coals(1.0, s))
	# Hood on two iron bars, and the chimney.
	_box(iron, at, Vector3(0.0, 2.0, -0.02), Vector3(1.5, 0.5, 1.05), stone, _stone())
	_box(iron, at, Vector3(0.0, 2.95, -0.22), Vector3(0.6, 1.4, 0.6), stone, _stone())
	_rod(iron, at, Vector3(-0.66, 0.8, 0.45), Vector3(-0.66, 1.75, 0.45), 0.04, col)
	_rod(iron, at, Vector3(0.66, 0.8, 0.45), Vector3(0.66, 1.75, 0.45), 0.04, col)
	# Bellows at the side, its nose into the hearth.
	var leather := _vary(Color(0.24, 0.15, 0.1))
	var board := _vary(WOOD_COLOUR)
	_box(iron, at, Vector3(1.0, 0.76, -0.15), Vector3(0.5, 0.04, 0.75), board, _wood())
	_box(iron, at, Vector3(1.0, 0.86, -0.22), Vector3(0.42, 0.16, 0.55), leather)
	var lid := at * Transform3D(Basis(Vector3.RIGHT, -0.12), Vector3(1.0, 0.96, -0.15))
	_box(iron, lid, Vector3.ZERO, Vector3(0.5, 0.04, 0.75), board, _wood())
	_rod(iron, at, Vector3(0.78, 0.82, -0.05), Vector3(0.5, 0.82, -0.05), 0.05, col, Color(), true)
	_rod(iron, at, Vector3(1.0, 0.0, -0.4), Vector3(1.0, 0.74, -0.4), 0.08, _vary(WOOD_COLOUR), _wood())
	_rod(iron, at, Vector3(1.0, 0.0, 0.1), Vector3(1.0, 0.74, 0.1), 0.08, _vary(WOOD_COLOUR), _wood())
	# The anvil on its stump.
	var anvil := Vector3(0.35, 0.0, 1.05)
	_post(iron, at, anvil, 0.42, 0.52, _vary(WOOD_COLOUR), _wood())
	_box(iron, at, anvil + Vector3(0.0, 0.57, 0.0), Vector3(0.2, 0.1, 0.12), col)
	_box(iron, at, anvil + Vector3(0.0, 0.67, 0.0), Vector3(0.42, 0.1, 0.14), col)
	_rod(iron, at, anvil + Vector3(0.2, 0.67, 0.0), anvil + Vector3(0.36, 0.69, 0.0), 0.06, col)
	var foot := at * Vector3(0.0, 0.84, 0.02)
	_flame(foot, 0.5, 0.38, s, 0, 0.75)
	_flame(foot, 0.3, 0.22, s, 1, 0.75)
	_flame(foot + Vector3(0.0, 0.2, 0.0), 0.5, 1.1, s, 2, 1.0, 1.2)
	_glow_ground(at * Vector3(0.0, 0.0, 1.0), 6.0, s, 0.9, 1.0)
	_glow(Transform3D(Basis(at.basis.x, at.basis.z, at.basis.y), at * Vector3(0.0, 2.0, 0.515)), 1.8, s, 0.7, 1.0)
	lights.append([at * Vector3(0.0, 1.2, 0.3), Kind.FORGE, s])
	solids.append([at * Transform3D(Basis(), Vector3(0.0, 0.4, 0.0)), Vector3(1.4, 0.8, 1.0)])
	solids.append([at * Transform3D(Basis(), Vector3(0.0, 2.7, -0.02)), Vector3(1.5, 1.9, 1.05)])
	solids.append([at * Transform3D(Basis(), anvil + Vector3(0.0, 0.4, 0.0)), Vector3(0.5, 0.8, 0.4)])


# --- Making the nodes -------------------------------------------------------

## Make every collected thing, under a new node `name` of `parent`. With
## `with_lights`, every fire also gets a real light (see `add_light`).
func commit(parent: Node3D, name: String, with_lights := false) -> Node3D:
	var group := Node3D.new()
	group.name = name
	group.add_to_group("no_collision")
	parent.add_child(group)
	var iron_mat := ShaderMaterial.new()
	iron_mat.shader = IRON
	var flame_mat := ShaderMaterial.new()
	flame_mat.shader = FLAME
	var glow_mat := ShaderMaterial.new()
	glow_mat.shader = GLOW
	glow_mat.set_shader_parameter("far", GLOW_REACH)
	# Glow before the flames, both after the other transparent things.
	glow_mat.render_priority = 1
	flame_mat.render_priority = 2
	group.set_meta("fire_materials", [iron_mat, flame_mat, glow_mat])
	if iron.count() > 0:
		iron.commit(group, "Iron", iron_mat)
	if small.count() > 0:
		small.commit(group, "Torches", iron_mat)
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	quad.center_offset = Vector3(0.0, 0.5, 0.0)
	quad.material = flame_mat
	_commit_cells(group, "Flames", _flames, quad, FLAME_REACH, 4.0)
	var disc := PlaneMesh.new()
	disc.size = Vector2(1.0, 1.0)
	disc.material = glow_mat
	_commit_cells(group, "Glow", _glows, disc, GLOW_REACH, 0.5)
	if with_lights:
		var lit := Node3D.new()
		lit.name = "Lights"
		group.add_child(lit)
		for l: Array in lights:
			add_light(lit, l[0], l[1], l[2])
	return group


## Where each fire's light is, for the map's own pools of light
## (night_pools.gd `lay`, night_lights.gd) instead of a light each.
func light_places() -> PackedVector3Array:
	var out := PackedVector3Array()
	for l: Array in lights:
		out.append(l[0])
	return out


## A real light for one fire: an OmniLight3D without shadows, faded out by
## Godot past LIGHT_REACH, its flicker from the one `Flicker` under
## `parent` (made on first use). Costs per lit pixel in its range; no
## shadow map.
static func add_light(parent: Node3D, place: Vector3, kind: int, seed_value: float) -> OmniLight3D:
	var flicker: Flicker = parent.get_node_or_null("Flicker")
	if flicker == null:
		flicker = Flicker.new()
		flicker.name = "Flicker"
		parent.add_child(flicker)
	var l := OmniLight3D.new()
	var spec: Vector2 = LIGHT[kind]
	l.light_color = FORGE_COLOUR if kind == Kind.FORGE else FIRE_COLOUR
	l.light_energy = spec.x
	l.omni_range = spec.y
	l.omni_attenuation = 1.2
	l.light_specular = 0.3
	l.shadow_enabled = false
	l.distance_fade_enabled = true
	l.distance_fade_begin = LIGHT_REACH - 12.0
	l.distance_fade_length = 12.0
	l.position = place
	parent.add_child(l)
	flicker.lights.append(l)
	flicker.base.append(spec.x)
	flicker.seeds.append(seed_value)
	return l


## Wind for the flames and sparks of `group` (m/s, world axes).
static func set_wind(group: Node3D, wind: Vector3) -> void:
	for mat: ShaderMaterial in group.get_meta("fire_materials", []):
		if mat.shader == FLAME:
			mat.set_shader_parameter("wind", wind)


## 0 by day, 1 at night: how strongly flames, coals and glow outshine the
## rest. (In Citadel v2 the map sets `lamp` on every material that has it.)
static func set_lamp(group: Node3D, lamp: float) -> void:
	for mat: ShaderMaterial in group.get_meta("fire_materials", []):
		mat.set_shader_parameter("lamp", lamp)


## Show or hide the glow discs and the real lights (for comparing them).
static func show_light(group: Node3D, discs: bool, real: bool) -> void:
	for child in group.get_children():
		if child.name.begins_with("Glow"):
			(child as Node3D).visible = discs
		elif child.name == "Lights":
			(child as Node3D).visible = real


## One group showing every piece, about 22 x 14 m, on y = 0: a stretch of
## wall with torches and a gate post, braziers and fire baskets before it,
## a beacon on a short tower stub, and a forge to one side.
static func specimens(seed_value: int, with_lights := false) -> Node3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var fires = load("res://maps/props/fire.gd").new(seed_value)
	var root := Node3D.new()
	root.name = "FireSpecimens%d" % seed_value
	# A plain stone backdrop (not part of the family): a wall 12 m long and
	# 4.5 m high, and a tower stub 3 m square and 3 m high for the beacon.
	var wall_len := 12.0
	var back := Transform3D(Basis(), Vector3(-2.0, 0.0, -4.0))
	fires.iron.box_at(back, Vector3(0.0, 0.0, -0.6), Vector3(wall_len, 4.5, 1.2), STONE_COLOUR * 0.9, _stone())
	var tower := Transform3D(Basis(), Vector3(6.5, 0.0, -4.3))
	fires.iron.box_at(tower, Vector3.ZERO, Vector3(3.0, 3.0, 3.0), STONE_COLOUR * 0.85, _stone())
	# Torches along the wall face, 2.3 m up, every 3 to 4.5 m.
	var x := -wall_len * 0.5 + 1.0 + rng.randf() * 1.5
	while x < wall_len * 0.5 - 0.8:
		fires.wall_torch(back * Transform3D(Basis(), Vector3(x, 2.3, 0.0)), 2.3)
		x += rng.randf_range(3.0, 4.5)
	# Braziers and cressets on the paving before the wall.
	for k in 2:
		var p := Vector3(rng.randf_range(-7.0, 2.0), 0.0, rng.randf_range(0.0, 3.5))
		fires.brazier(Transform3D(Basis(Vector3.UP, rng.randf() * TAU), p))
	for k in 2:
		var p := Vector3(-7.5 + k * 9.0 + rng.randf_range(-0.6, 0.6), 0.0, -2.6)
		fires.cresset(Transform3D(Basis(Vector3.UP, rng.randf() * TAU), p))
	fires.beacon(tower * Transform3D(Basis(Vector3.UP, rng.randf() * TAU), Vector3(0.0, 3.0, 0.0)), 3.0)
	var forge_at := Transform3D(Basis(Vector3.UP, deg_to_rad(rng.randf_range(-25.0, 25.0)) - PI * 0.5), Vector3(9.5, 0.0, 2.5 + rng.randf()))
	fires.forge(forge_at)
	fires.commit(root, "Fires", with_lights)
	# Where each fire is (in the group's own frame) and of what kind.
	root.set_meta("fire_lights", fires.lights)
	return root


# --- Helpers ----------------------------------------------------------------

## A box in the frame `at`, `centre` its middle.
func _box(soup: Soup, at: Transform3D, centre: Vector3, size: Vector3, col: Color, fin := Color()) -> void:
	soup.box(at * centre, at.basis.x * size.x, at.basis.y * size.y, at.basis.z * size.z, col, fin)


## An upright cylinder in the frame `at`, `centre` its middle.
func _post(soup: Soup, at: Transform3D, centre: Vector3, width: float, height: float, col: Color, fin := Color()) -> void:
	soup.cyl(at * centre, at.basis.x * width, at.basis.y * height, at.basis.z * width, col, fin)


## A bar (square, or `round`) from `a` to `b` in the frame `at`.
func _rod(soup: Soup, at: Transform3D, a: Vector3, b: Vector3, thick: float, col: Color, fin := Color(), round := false) -> void:
	var wa := at * a
	var wb := at * b
	var y := wb - wa
	var dir := y.normalized()
	var ref := Vector3.UP if absf(dir.y) < 0.9 else at.basis.x.normalized()
	var x := ref.cross(dir).normalized() * thick
	var z := dir.cross(x).normalized() * thick
	if round:
		soup.cyl((wa + wb) * 0.5, x, y, z, col, fin)
	else:
		soup.box((wa + wb) * 0.5, x, y, z, col, fin)


## A ring of `sides` straight bars round the Y axis at height `h`.
func _ring(soup: Soup, at: Transform3D, h: float, radius: float, sides: int, turn: float, thick: float, col: Color) -> void:
	for k in sides:
		var a0 := turn + TAU * k / sides
		var a1 := turn + TAU * (k + 1) / sides
		var p0 := Vector3(cos(a0) * radius, h, sin(a0) * radius)
		var p1 := Vector3(cos(a1) * radius, h, sin(a1) * radius)
		# A little longer, so the corners close.
		var mid := (p0 + p1) * 0.5
		_rod(soup, at, mid + (p0 - mid) * 1.08, mid + (p1 - mid) * 1.08, thick, col)


func _cell(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / FIRE_CELL), floori(p.z / FIRE_CELL))


func _instance(cells: Dictionary, p: Vector3, x: Vector3, y: Vector3, z: Vector3, custom: Color) -> void:
	var key := _cell(p)
	if not cells.has(key):
		cells[key] = PackedFloat32Array()
	var f: PackedFloat32Array = cells[key]
	f.append_array([x.x, y.x, z.x, p.x, x.y, y.y, z.y, p.y, x.z, y.z, z.z, p.z,
			custom.r, custom.g, custom.b, custom.a])
	cells[key] = f


## A flame quad standing at `foot`: `kind` 0 tongue, 1 core, 2 sparks.
func _flame(foot: Vector3, width: float, height: float, s: float, kind: int, heat: float, blown := 1.0) -> void:
	_instance(_flames, foot, Vector3(width, 0.0, 0.0), Vector3(0.0, height, 0.0), Vector3(0.0, 0.0, 1.0),
			Color(s, float(kind), heat, blown))


## A glow disc of `width` m, `frame`'s Y its normal.
func _glow(frame: Transform3D, width: float, s: float, strength: float, red: float) -> void:
	var b := frame.basis
	_instance(_glows, frame.origin, b.x.normalized() * width, b.y.normalized(), b.z.normalized() * width,
			Color(s, strength, red, 0.0))


func _glow_ground(place: Vector3, width: float, s: float, strength: float, red: float) -> void:
	_glow(Transform3D(Basis(), place + Vector3(0.0, 0.03, 0.0)), width, s, strength, red)


func _commit_cells(group: Node3D, name: String, cells: Dictionary, mesh: Mesh, reach: float, margin: float) -> void:
	for key: Vector2i in cells:
		var f: PackedFloat32Array = cells[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = mesh
		mm.instance_count = f.size() / 16
		mm.buffer = f
		var inst := MultiMeshInstance3D.new()
		inst.name = "%s_%d_%d" % [name, key.x, key.y]
		inst.multimesh = mm
		inst.visibility_range_end = reach
		# Flames lean and face the camera outside their resting box.
		inst.extra_cull_margin = margin
		inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		group.add_child(inst)
	cells.clear()


func _seed() -> float:
	return _rng.randf() * 100.0


func _iron() -> Color:
	return _vary(IRON_COLOUR)


func _vary(c: Color) -> Color:
	var v := _rng.randf_range(0.85, 1.15)
	return Color(c.r * v * _rng.randf_range(0.95, 1.05), c.g * v, c.b * v * _rng.randf_range(0.95, 1.05))


## Finishes for props_fire_iron.gdshader (r: 0 iron, 1 stone, 2 wood, 3 coals).
static func _bands(count: float) -> Color:
	return Color(0.0, count, 0.0, 0.0)


static func _stone() -> Color:
	return Color(1.0, 0.0, 0.0, 0.0)


static func _wood() -> Color:
	return Color(2.0, 0.0, 0.0, 0.0)


static func _coals(heat: float, s: float) -> Color:
	return Color(3.0, 0.0, heat, s)


## The flicker of every real fire light, from one script: a slow breath and
## a quick flutter, +-10 % of each light's energy, each fire its own way.
## Lights out of sight (Godot's distance fade) cost a multiply each.
class Flicker extends Node:
	var lights: Array[OmniLight3D] = []
	var base := PackedFloat32Array()
	var seeds := PackedFloat32Array()

	func _process(_delta: float) -> void:
		var t := Time.get_ticks_msec() * 0.001
		for k in lights.size():
			var s := seeds[k]
			var f := 0.5 * sin(t * 2.7 + s) + 0.3 * sin(t * 9.1 + s * 2.3) + 0.2 * sin(t * 15.3 + s * 4.1)
			lights[k].light_energy = base[k] * (1.0 + 0.1 * f)
