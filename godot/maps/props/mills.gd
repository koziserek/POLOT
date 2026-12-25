extends RefCounted
## Mills for the hills and streams round the citadel: post mills, stone tower
## mills and water wheels, with sails and wheels that turn.
##
## Pieces (sizes in m, triangles near / far):
## - Post mill trestle: two crossed cross-trees 6 long on four stone piers,
##   four quarter bars up to a post 0.62 across; 3.2 high. 152 tris.
## - Post mill body: boarded body 4 x 5.85 x 4 on its sill 3.85 above the
##   ground, shingle roof to 11.55, back door, porch, ladder down to 0.35
##   above the ground at 6.1 behind the post, tail pole to 9.4 behind it.
##   The whole body turns on the post to face the wind. 458 tris.
## - Sails (shared by both mills): two stocks, four whips, the lattice of
##   sail bars and hemlaths, leading boards and canvas; tips 10 from the hub
##   (8.5 on the tower mill), 1.95 wide, the windshaft tilted 10 degrees, hub
##   10.76 up and 3.2 in front of the post. 1236 tris. Far form: 4 flat
##   quads, 16 tris.
## - Tower mill: stone tower 5 across at the foot, 1.8 at the top, 9 high,
##   with door and windows, a timber curb. 180 tris.
## - Tower mill cap: boarded cap with a shingle roof, tail pole with struts
##   down to 0.8 above the ground 8.2 behind; turns to the wind. 122 tris.
## - Water wheel: 4.9 across, two rims, 16 spokes, 16 paddles 1.1 x 0.65, hub
##   and axle; turns at 6-8 rpm. 640 tris.
## - Wheel works: a stone mill house 8 x 5.6 x 6 (roof to 8) whose wall takes
##   the axle, an outer pier with the other bearing, the stepped breast under
##   the wheel, a tail race 16 long between low walls, a launder (flume) 11.4
##   long on four trestles fed from a head race through a sluice. 770 tris.
## - Water: head race, launder, the sheet spilling onto the paddles, the
##   tail race and foam cards. 54 tris, its own transparent material.
## Far forms (600-2500 m): a post mill is a body box + roof + trestle (66
## tris) and four sail quads; a tower mill a tower + cap (46 tris) and the
## same sails. Nothing else needs a far form: a wheel is a few pixels there.
##
## Draw calls: one MultiMesh per piece, whatever the number of mills: the
## specimens group is 8 near draws (trestle, body, sails, tower, cap, works,
## wheel, water) plus shadow passes for all but the water; the 3 far pieces
## draw only beyond 600 m. A map placement (4-6 windmills, 12 wheels) costs
## the same 8 + 3. One opaque material (props_mills.gdshader) and one water
## material (props_mills_water.gdshader) for the whole family.
##
## Movement: all in the vertex shaders, from TIME. Sails turn about the
## windshaft at a speed from the wind along it: still below 3 m/s, 12 rpm at
## 5 m/s, at most 20 rpm (1.3 sail passes a second: no strobing); above 9 m/s
## the canvas is drawn in towards the heel. Wheels turn steadily at 6-8 rpm.
## The bodies and caps face the wind: `set_wind` turns them once (each mill
## a few degrees off, as a miller would leave it); call it again when the
## wind changes, not every frame.
##
## Solid for the drone (boxes in each piece's own frame, metres; the
## integrator adds them through the map's collider list, `_solid`):
## - Post mill, static: cross-trees (0, 0.78, 0) 6 x 0.36 x 0.36 and
##   (0, 0.98, 0) 0.36 x 0.36 x 6; piers 0.75 cubes at (+-2.75, 0.3, 0) and
##   (0, 0.4, +-2.75); post (0, 2.3, 0) 0.62 x 3.4 x 0.62; quarter bars as
##   four 0.24 beams from (2.55 along the arm, 0.95) to (0.3, 3.1). The gaps
##   between the quarter bars (about 2 x 2.5 m) are left open to fly through.
## - Post mill body, turned to the wind at load: (0, 7.0, 0) 4.3 x 6.3 x 4.3;
##   roof (0, 10.75, 0) 4.6 x 1.6 x 4.7; tail pole and ladder as thin beams
##   (see `_post_body`).
## - Tower mill: (0, 2.25, 0) 4.6 x 4.5 x 4.6 and (0, 6.9, 0) 3.9 x 4.8 x 3.9;
##   cap turned at load: (0, 10.75, 0.3) 4.2 x 2.9 x 5.0.
## - Wheel works (frame at the wall's foot under the axle, +X downstream, +Z
##   out of the wall): house (0, 2.8, -3) 8 x 5.6 x 6 and roof (0, 6.8, -3)
##   8.8 x 2.4 x 6.6; breast pillar (-2.92, 1.7, 1.15) 0.65 x 3.4 x 2.3; pier
##   (0, 1.2, 2.1) 0.9 x 2.4 x 0.5; race walls (5.7, 0.35, 2.08) 16.6 x 0.7 x
##   0.45 and (9, 0.35, -0.22) 10 x 0.7 x 0.45; launder (-8.3, 3.7, 0.95)
##   11.4 x 0.7 x 0.92; head (-15.3, 1.9, 0.95) 2.6 x 3.8 x 3.1.
## - The wheel: solid as its whole drum, (0, 2.6, 0.95) 4.9 x 4.9 x 1.2; at
##   7 rpm a pilot cannot thread its spokes anyway.
## - Sails: leave them passable. The drone's colliders are static, and the
##   sails' angle lives in the shader's TIME, which the simulation does not
##   share. To make them a real hazard, drive their angle from a shader
##   global the simulation sets (`mill_time`, advanced with the physics
##   step), and test the drone against four 0.4 m thick boxes per mill (each
##   sail 9 x 2 m) turned to that same angle in the physics step; a
##   cheaper middle way is a crash chance while inside the swept disc
##   (radius 10, 0.8 thick), about one in four.
##
## Where: post and tower mills on Terrain3D hilltops in the field ring
## (680-2500 m out, the audit's 4.8 picks them); water wheels at the 12
## `mill` works of works.json, frame origin = `at + side * 4.2` at land
## height with +Z = side (the wheel's hub ends up 2.6 above the land, where
## citadel_works.gd puts its static wheel today, which must then be hidden).
## Quality: on low, drop the water and the sails' shadows.

## This script, for the inner classes to reach its static functions.
const SELF := "res://maps/props/mills.gd"
const SHADER := preload("res://maps/shaders/props_mills.gdshader")
const WATER_SHADER := preload("res://maps/shaders/props_mills_water.gdshader")

## Finishes (UV2.x), see props_mills.gdshader.
const PLAIN := 0.0
const GRAIN := 1.0
const BOARDS := 2.0
const SHINGLES := 3.0
const CANVAS := 4.0
const STONE := 5.0
const DARK := 6.0
## Water kinds (UV2.x), see props_mills_water.gdshader.
const RUN := 0.0
const FALL := 1.0
const FOAM := 2.0

const TIMBER := Color(0.50, 0.40, 0.29)
const OAK := Color(0.40, 0.31, 0.23)
const WEATHERED := Color(0.55, 0.49, 0.42)
const SHINGLE := Color(0.47, 0.39, 0.32)
const SAILCLOTH := Color(0.80, 0.73, 0.60)
const STONE_COL := Color(0.60, 0.56, 0.50)
const HOLE := Color(0.035, 0.03, 0.025)
const WET := Color(0.36, 0.29, 0.22)

## How the windshaft is tilted, front end up.
const TILT := 10.0
## Where the hub is: on the post mill from the post's foot, on the tower mill
## from the tower's foot.
const POST_HUB := Vector3(0.0, 10.758, 3.18)
const TOWER_HUB := Vector3(0.0, 11.28, 3.6)
const TOWER_SAIL_SCALE := 0.85
## Where the wheel's axle is in the works' frame.
const WHEEL_HUB := Vector3(0.0, 2.6, 0.95)

## Near pieces are drawn to this far, far forms from here to FAR_END.
const NEAR_END := 600.0
const FAR_END := 2500.0

static var _meshes := {}
static var _mat: ShaderMaterial
static var _water_mat: ShaderMaterial


## The family laid out once: a post mill and a tower mill on the hill, a
## water wheel on its mill house with launder and tail race below them.
## About 42 x 32 m with the sails' sweep (the sails alone are 20 m across).
static func specimens(seed: int) -> Node3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var b := Builder.new()
	var side := -1.0 if rng.randf() < 0.5 else 1.0
	var post_at := Vector3(10.0 * side + rng.randf_range(-1.0, 1.0), 0.0, -8.0 + rng.randf_range(-1.0, 1.0))
	var tower_at := Vector3(-11.0 * side + rng.randf_range(-1.0, 1.0), 0.0, -4.0 + rng.randf_range(-1.0, 1.0))
	b.add_post_mill(Transform3D(Basis(Vector3.UP, rng.randf() * TAU), post_at), rng.randi())
	b.add_tower_mill(Transform3D(Basis(Vector3.UP, rng.randf() * TAU), tower_at), rng.randi())
	# The mill house to the south, its wheel facing the windmills or away.
	var works: Transform3D
	if rng.randf() < 0.5:
		works = Transform3D(Basis.IDENTITY, Vector3(1.0 * side, 0.0, 10.0))
	else:
		works = Transform3D(Basis(Vector3.UP, PI), Vector3(1.0 * side, 0.0, 4.0))
	b.add_water_wheel(works, rng.randi())
	var group := b.commit(null, "Mills")
	group.set_meta("spots", {"post": post_at, "tower": tower_at, "works": works})
	return group


## Turn every mill in `group` to face `wind` (m/s, world axes; where the air
## goes) and set how fast the sails turn. Calm (under 0.5 m/s) leaves them
## facing where they were. Once at load and when the wind changes.
static func set_wind(group: Node3D, wind: Vector3) -> void:
	material().set_shader_parameter("wind", wind)
	var flat := Vector2(wind.x, wind.z)
	for node in group.find_children("*", "MultiMeshInstance3D", true, false):
		var mmi := node as MultiMeshInstance3D
		if not mmi.has_meta("turn"):
			continue
		var turn: Array = mmi.get_meta("turn")
		for i in turn.size():
			var e: Array = turn[i]
			if flat.length() > 0.5:
				e[1] = atan2(-wind.x, -wind.z) + float(e[2])
			mmi.multimesh.set_instance_transform(i, _turned(e))


## [where it turns about, heading, how far off the wind, its own place].
static func _turned(e: Array) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, float(e[1])), e[0] as Vector3) * (e[3] as Transform3D)


## The family's one opaque material, shared by every mill.
static func material() -> ShaderMaterial:
	if _mat == null:
		_mat = ShaderMaterial.new()
		_mat.shader = SHADER
	return _mat


static func water_material() -> ShaderMaterial:
	if _water_mat == null:
		_water_mat = ShaderMaterial.new()
		_water_mat.shader = WATER_SHADER
	return _water_mat


## The mesh of piece `name`, made once and shared.
static func mesh(name: String) -> ArrayMesh:
	if _meshes.has(name):
		return _meshes[name]
	var k := Kit.new()
	match name:
		"post_trestle": _post_trestle(k)
		"post_body": _post_body(k)
		"sails": _sails(k)
		"tower": _tower(k)
		"tower_cap": _tower_cap(k)
		"wheel": _wheel(k)
		"works": _works(k)
		"water": _water(k)
		"far_post": _far_post(k)
		"far_sails": _far_sails(k)
		"far_tower": _far_tower(k)
	var m := k.mesh()
	m.surface_set_material(0, water_material() if name == "water" else material())
	_meshes[name] = m
	return m


## Collects mills and makes their MultiMeshes: one per piece for all of them.
class Builder:
	extends RefCounted
	## Piece -> [transforms..., tints..., customs..., turn entries or null].
	var _pieces := {}

	func _add(piece: String, xf: Transform3D, tint: Color, custom: Color, turn: Array = []) -> void:
		if not _pieces.has(piece):
			_pieces[piece] = []
		_pieces[piece].append([xf, tint, custom, turn])

	## A tint a few per cent off white, warmer or greyer.
	static func _tint(rng: RandomNumberGenerator) -> Color:
		var v := rng.randf_range(-0.05, 0.05)
		var warm := rng.randf_range(-0.02, 0.02)
		return Color(1.0 + v + warm, 1.0 + v, 1.0 + v - warm)

	## A post mill whose post stands at `at` (its heading is used until
	## set_wind turns it).
	func add_post_mill(at: Transform3D, seed: int) -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed
		var tint := _tint(rng)
		var yaw := atan2(at.basis.z.x, at.basis.z.z)
		var lag := rng.randf_range(-0.12, 0.12)
		var hub := Transform3D(Basis(Vector3.RIGHT, -deg_to_rad(TILT)), POST_HUB)
		var sails := Color(1.0, rng.randf() * TAU, 0.0, rng.randf_range(0.0, 0.3))
		_add("post_trestle", at, tint, Color())
		_turning("post_body", at.origin, yaw, lag, Transform3D.IDENTITY, tint, Color())
		_turning("sails", at.origin, yaw, lag, hub, Color(1, 1, 1), sails)
		_turning("far_post", at.origin, yaw, lag, Transform3D.IDENTITY, tint, Color())
		_turning("far_sails", at.origin, yaw, lag, hub, Color(1, 1, 1), sails)

	## A stone tower mill standing at `at`.
	func add_tower_mill(at: Transform3D, seed: int) -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed
		var tint := _tint(rng)
		var yaw := rng.randf() * TAU
		var lag := rng.randf_range(-0.12, 0.12)
		var hub := Transform3D(Basis(Vector3.RIGHT, -deg_to_rad(TILT)).scaled(Vector3.ONE * TOWER_SAIL_SCALE), TOWER_HUB)
		var sails := Color(1.0, rng.randf() * TAU, 0.0, rng.randf_range(0.0, 0.3))
		_add("tower", at, tint, Color())
		_turning("tower_cap", at.origin, yaw, lag, Transform3D.IDENTITY, _tint(rng), Color())
		_turning("sails", at.origin, yaw, lag, hub, Color(1, 1, 1), sails)
		_turning("far_tower", at.origin, yaw, lag, Transform3D.IDENTITY, tint, Color())
		_turning("far_sails", at.origin, yaw, lag, hub, Color(1, 1, 1), sails)

	## A water wheel on its mill house. `at` is on the ground at the foot of
	## the house wall under the axle: +X downstream, +Z out of the wall
	## towards the wheel.
	func add_water_wheel(at: Transform3D, seed: int) -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed
		var rpm := rng.randf_range(6.0, 8.0)
		_add("works", at, _tint(rng), Color())
		_add("water", at, Color(1, 1, 1), Color())
		_add("wheel", at * Transform3D(Basis.IDENTITY, WHEEL_HUB), _tint(rng), Color(2.0, rng.randf() * TAU, rpm * TAU / 60.0, 0.0))

	func _turning(piece: String, origin: Vector3, yaw: float, lag: float, local: Transform3D, tint: Color, custom: Color) -> void:
		var e: Array = [origin, yaw, lag, local]
		_add(piece, (load(SELF) as GDScript)._turned(e), tint, custom, e)

	## Make the MultiMeshes under a new node `name` (added to `parent` if
	## given). Not solid.
	func commit(parent: Node3D, name: String) -> Node3D:
		var group := Node3D.new()
		group.name = name
		group.add_to_group("no_collision")
		if parent != null:
			parent.add_child(group)
		for piece: String in _pieces:
			var list: Array = _pieces[piece]
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			mm.use_custom_data = true
			mm.mesh = (load(SELF) as GDScript).mesh(piece)
			mm.instance_count = list.size()
			var turns := []
			for i in list.size():
				mm.set_instance_transform(i, list[i][0])
				mm.set_instance_color(i, list[i][1])
				mm.set_instance_custom_data(i, list[i][2])
				turns.append(list[i][3])
			var inst := MultiMeshInstance3D.new()
			inst.name = piece
			inst.multimesh = mm
			if piece.begins_with("far_"):
				inst.visibility_range_begin = NEAR_END
				inst.visibility_range_end = FAR_END
				inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			elif piece == "water":
				inst.visibility_range_end = 300.0
				inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			else:
				inst.visibility_range_end = 450.0 if piece == "works" or piece == "wheel" else NEAR_END
			if not (turns[0] as Array).is_empty():
				inst.set_meta("turn", turns)
			group.add_child(inst)
		_pieces.clear()
		return group


# --- The pieces ---------------------------------------------------------------

## The post mill's trestle: two cross-trees crossed on four stone piers, the
## post standing on their crossing, held upright by four quarter bars.
static func _post_trestle(k: Kit) -> void:
	for arm: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD]:
		var h := 0.6 if absf(arm.x) > 0.5 else 0.8
		k.box(arm * 2.75 + Vector3(0, h * 0.5, 0), Vector3(0.75, 0, 0), Vector3(0, h, 0), Vector3(0, 0, 0.75), STONE_COL, Vector2(STONE, 0.2), Vector3.UP)
	k.box(Vector3(0, 0.78, 0), Vector3(6.0, 0, 0), Vector3(0, 0.36, 0), Vector3(0, 0, 0.36), OAK, Vector2(GRAIN, 0))
	k.box(Vector3(0, 0.98, 0), Vector3(0.36, 0, 0), Vector3(0, 0.36, 0), Vector3(0, 0, 6.0), OAK, Vector2(GRAIN, 0))
	k.frustum(Vector3(0, 0.6, 0), Vector3(0, 4.6, 0), 0.31, 0.29, 8, OAK, Vector2(GRAIN, 0), true)
	for arm: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD]:
		var top := 0.96 if absf(arm.x) > 0.5 else 1.16
		var foot := arm * 2.5 + Vector3(0, top - 0.04, 0)
		var head := arm * 0.28 + Vector3(0, 3.1, 0)
		k.beam(foot, head, 0.24, 0.24, arm.cross(Vector3.UP), OAK, Vector2(GRAIN, 0))


## The post mill's body, about the post (front, where the sails are, +Z).
static func _post_body(k: Kit) -> void:
	var y0 := 4.15
	var y1 := 10.0
	k.box(Vector3(0, (y0 + y1) * 0.5, 0), Vector3(4.0, 0, 0), Vector3(0, y1 - y0, 0), Vector3(0, 0, 4.0), WEATHERED, Vector2(BOARDS, 0.22), Vector3.UP)
	# The sill frame it stands on, the corner posts and a girt round the middle.
	k.box(Vector3(0, 4.0, 0), Vector3(4.3, 0, 0), Vector3(0, 0.3, 0), Vector3(0, 0, 4.3), OAK, Vector2(GRAIN, 0))
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			k.box(Vector3(sx * 2.0, (y0 + y1) * 0.5, sz * 2.0), Vector3(0.22, 0, 0), Vector3(0, y1 - y0, 0), Vector3(0, 0, 0.22), OAK, Vector2(GRAIN, 0))
		k.box(Vector3(sx * 2.02, 7.1, 0), Vector3(0.08, 0, 0), Vector3(0, 0.18, 0), Vector3(0, 0, 3.8), OAK, Vector2(GRAIN, 0))
	# Roof: two shingled slabs, ridge front to back, and the two gables.
	var ridge := Vector3(0, 11.5, 0)
	for s: float in [-1.0, 1.0]:
		var eave := Vector3(s * 2.3, 11.5 - 2.3 * 0.75, 0)
		var down := (eave - ridge).normalized()
		var out := Vector3(s * 0.75, 1.0, 0).normalized()
		var length := ridge.distance_to(eave) + 0.06
		k.box((ridge + eave) * 0.5 + out * 0.05 - down * 0.03, down * length, out * 0.1, Vector3(0, 0, 4.7), SHINGLE, Vector2(SHINGLES, 0.19), down)
	k.beam(Vector3(0, 11.58, -2.38), Vector3(0, 11.58, 2.38), 0.16, 0.12, Vector3.RIGHT, OAK, Vector2(GRAIN, 0))
	for s: float in [-1.0, 1.0]:
		var z := s * 2.0
		var a := Vector3(-2.0, y1, z)
		var b := Vector3(2.0, y1, z)
		var c := Vector3(0.0, 11.5, z)
		var uv := func(p: Vector3) -> Vector2: return Vector2(p.x, p.y - y0)
		if s > 0.0:
			k.tri(a, b, c, uv.call(a), uv.call(b), uv.call(c), WEATHERED, Vector2(BOARDS, 0.22))
		else:
			k.tri(b, a, c, uv.call(b), uv.call(a), uv.call(c), WEATHERED, Vector2(BOARDS, 0.22))
	# The neck bearing in the breast, where the windshaft comes out.
	k.box(Vector3(0, 10.5, 2.05), Vector3(0.7, 0, 0), Vector3(0, 0.45, 0), Vector3(0, 0, 0.12), OAK, Vector2(GRAIN, 0))
	# Back door, a porch, a little window in the side.
	k.box(Vector3(0, 5.2, -2.03), Vector3(0.9, 0, 0), Vector3(0, 1.9, 0), Vector3(0, 0, 0.07), OAK, Vector2(BOARDS, 0.3), Vector3.UP)
	k.box(Vector3(2.03, 8.2, 0.6), Vector3(0.07, 0, 0), Vector3(0, 0.5, 0), Vector3(0, 0, 0.6), HOLE, Vector2(DARK, 0))
	k.box(Vector3(-2.03, 6.1, -0.9), Vector3(0.07, 0, 0), Vector3(0, 0.45, 0), Vector3(0, 0, 0.5), HOLE, Vector2(DARK, 0))
	k.box(Vector3(0, 4.05, -2.45), Vector3(1.5, 0, 0), Vector3(0, 0.1, 0), Vector3(0, 0, 0.9), TIMBER, Vector2(GRAIN, 0))
	for sx: float in [-1.0, 1.0]:
		k.box(Vector3(sx * 0.7, 4.6, -2.85), Vector3(0.08, 0, 0), Vector3(0, 1.0, 0), Vector3(0, 0, 0.08), TIMBER, Vector2(GRAIN, 0))
		k.box(Vector3(sx * 0.7, 5.08, -2.45), Vector3(0.06, 0, 0), Vector3(0, 0.06, 0), Vector3(0, 0, 0.86), TIMBER, Vector2(GRAIN, 0))
	# The ladder hangs from the porch down to just above the ground.
	var top := Vector3(0, 4.05, -2.9)
	var foot := Vector3(0, 0.35, -6.1)
	for sx: float in [-1.0, 1.0]:
		k.beam(top + Vector3(sx * 0.38, 0, 0), foot + Vector3(sx * 0.38, 0, 0), 0.08, 0.2, Vector3.RIGHT, TIMBER, Vector2(GRAIN, 0))
	for i in 12:
		var p := top.lerp(foot, (i + 0.6) / 12.6)
		k.box(p + Vector3(0, 0.02, 0), Vector3(0.7, 0, 0), Vector3(0, 0.045, 0), Vector3(0, 0, 0.2), TIMBER, Vector2(GRAIN, 0))
	# The tail pole: under the body from the back, down to a cross handle.
	var pole_top := Vector3(0, 3.82, -1.6)
	var pole_end := Vector3(0, 0.9, -9.4)
	k.beam(pole_top, pole_end, 0.24, 0.3, Vector3.RIGHT, OAK, Vector2(GRAIN, 0))
	var brace_at := pole_top.lerp(pole_end, 0.26)
	for sx: float in [-1.0, 1.0]:
		k.beam(Vector3(sx * 1.9, 3.9, -2.0), brace_at, 0.12, 0.12, Vector3.UP, OAK, Vector2(GRAIN, 0))
	k.box(pole_end + Vector3(0, 0.05, 0.1), Vector3(1.1, 0, 0), Vector3(0, 0.1, 0), Vector3(0, 0, 0.1), OAK, Vector2(GRAIN, 0))


## A point on a sail: `r` out along the sail, `w` across it (positive towards
## the leading edge), the frame twisted ("weathered") 22 degrees at the heel
## and 8 at the tip, the trailing edge further back from the wind.
static func _sail_point(out: Vector3, lead: Vector3, r: float, w: float, z: float) -> Vector3:
	var twist := deg_to_rad(lerpf(22.0, 8.0, clampf((r - 1.4) / 8.5, 0.0, 1.0)))
	return out * r + lead * w + Vector3(0, 0, z + w * tan(twist))


## Four common sails about the hub (origin), in the XY plane, facing +Z (into
## the wind), turning anticlockwise seen from the front.
static func _sails(k: Kit) -> void:
	k.frustum(Vector3(0, 0, -1.45), Vector3(0, 0, -0.3), 0.23, 0.23, 8, OAK, Vector2(GRAIN, 0), false)
	k.box(Vector3.ZERO, Vector3(0.7, 0, 0), Vector3(0, 0.7, 0), Vector3(0, 0, 0.7), OAK * 0.8, Vector2(GRAIN, 0))
	k.box(Vector3.ZERO, Vector3(13.0, 0, 0), Vector3(0, 0.3, 0), Vector3(0, 0, 0.3), OAK, Vector2(GRAIN, 0))
	k.box(Vector3.ZERO, Vector3(0.28, 0, 0), Vector3(0, 13.0, 0), Vector3(0, 0, 0.28), OAK, Vector2(GRAIN, 0))
	var z0 := 0.25
	var bars := 14
	var lead_w := 0.45
	var trail_w := -1.5
	for s in 4:
		var a := s * PI * 0.5
		var out := Vector3(cos(a), sin(a), 0)
		var lead := Vector3(0, 0, 1).cross(out)
		k.beam(out * 0.6 + Vector3(0, 0, z0), out * 10.0 + Vector3(0, 0, z0), 0.2, 0.2, lead, TIMBER, Vector2(GRAIN, 0))
		var rs: Array[float] = []
		for i in bars:
			rs.append(1.4 + i * 8.5 / (bars - 1))
		for r in rs:
			k.beam(_sail_point(out, lead, r, lead_w, z0), _sail_point(out, lead, r, trail_w, z0), 0.05, 0.06, out, TIMBER, Vector2(GRAIN, 0), false)
		var hem: Array[float] = []
		for i in range(0, bars, 2):
			hem.append(rs[i])
		hem.append(rs[bars - 1])
		for w: float in [lead_w, trail_w]:
			for i in hem.size() - 1:
				k.beam(_sail_point(out, lead, hem[i], w, z0), _sail_point(out, lead, hem[i + 1], w, z0), 0.07, 0.07, lead, TIMBER, Vector2(GRAIN, 0), false)
		# Leading boards between the whip and the leading edge, and the
		# canvas over the driving side, both on the windward face of the bars.
		var front := Vector3(0, 0, 0.045)
		for i in hem.size() - 1:
			var r0 := hem[i]
			var r1 := hem[i + 1]
			k.two_sided(_sail_point(out, lead, r0, 0.11, z0) + front, _sail_point(out, lead, r1, 0.11, z0) + front,
					_sail_point(out, lead, r1, lead_w, z0) + front, _sail_point(out, lead, r0, lead_w, z0) + front,
					Vector2(0.11, r0), Vector2(0.11, r1), Vector2(lead_w, r1), Vector2(lead_w, r0), WEATHERED, Vector2(GRAIN, 0))
		k.radial_fin = true
		var cloth := 8
		for i in cloth:
			var r0 := lerpf(1.5, 9.85, float(i) / cloth)
			var r1 := lerpf(1.5, 9.85, float(i + 1) / cloth)
			k.two_sided(_sail_point(out, lead, r0, -0.12, z0) + front, _sail_point(out, lead, r0, trail_w + 0.03, z0) + front,
					_sail_point(out, lead, r1, trail_w + 0.03, z0) + front, _sail_point(out, lead, r1, -0.12, z0) + front,
					Vector2(-0.12, r0), Vector2(trail_w, r0), Vector2(trail_w, r1), Vector2(-0.12, r1), SAILCLOTH, Vector2(CANVAS, 0))
		k.radial_fin = false


## A round stone tower, battered, with its door and windows and the timber
## curb the cap turns on.
static func _tower(k: Kit) -> void:
	k.frustum(Vector3(0, 0, 0), Vector3(0, 9.0, 0), 2.5, 1.8, 12, STONE_COL, Vector2(STONE, 0.36), false)
	k.frustum(Vector3(0, 0, 0), Vector3(0, 0.45, 0), 2.64, 2.6, 12, STONE_COL * 0.85, Vector2(STONE, 0.45), true)
	k.frustum(Vector3(0, 9.0, 0), Vector3(0, 9.3, 0), 1.9, 1.9, 12, OAK, Vector2(GRAIN, 0), true)
	var face := func(y: float, n: int) -> Vector3:
		var a := (n + 0.5) * TAU / 12.0
		var r := (2.5 - 0.7 * y / 9.0) * cos(PI / 12.0)
		return Vector3(sin(a), 0, cos(a)) * r + Vector3(0, y, 0)
	var opening := func(y: float, n: int, w: float, h: float, col: Color, fin: Vector2) -> void:
		var a := (n + 0.5) * TAU / 12.0
		var normal := Vector3(sin(a), 0, cos(a))
		var p: Vector3 = face.call(y, n) + normal * 0.0
		k.box(p, normal * 0.12, Vector3(0, h, 0), normal.cross(Vector3.UP) * w, col, fin, Vector3.UP)
	opening.call(1.1, 0, 1.0, 2.0, OAK, Vector2(BOARDS, 0.3))
	opening.call(2.35, 0, 1.3, 0.22, STONE_COL * 1.1, Vector2(STONE, 0.22))
	opening.call(3.6, 4, 0.45, 0.75, HOLE, Vector2(DARK, 0))
	opening.call(5.9, 7, 0.45, 0.75, HOLE, Vector2(DARK, 0))
	opening.call(7.7, 2, 0.42, 0.7, HOLE, Vector2(DARK, 0))


## The tower mill's cap: a boarded box with a shingle roof, the windshaft
## out of its front gable, a tail pole with struts down its back.
static func _tower_cap(k: Kit) -> void:
	k.box(Vector3(0, 9.42, 0.3), Vector3(4.0, 0, 0), Vector3(0, 0.24, 0), Vector3(0, 0, 4.8), OAK, Vector2(GRAIN, 0))
	var y0 := 9.54
	var y1 := 10.74
	k.box(Vector3(0, (y0 + y1) * 0.5, 0.3), Vector3(3.8, 0, 0), Vector3(0, y1 - y0, 0), Vector3(0, 0, 4.6), WEATHERED, Vector2(BOARDS, 0.2), Vector3.UP)
	var ridge := Vector3(0, 12.2, 0.3)
	for s: float in [-1.0, 1.0]:
		var eave := Vector3(s * 2.1, 12.2 - 2.1 * 0.768, 0.3)
		var down := (eave - ridge).normalized()
		var out := Vector3(s * 0.768, 1.0, 0).normalized()
		k.box((ridge + eave) * 0.5 + out * 0.05 - down * 0.03, down * (ridge.distance_to(eave) + 0.06), out * 0.1, Vector3(0, 0, 5.0), SHINGLE, Vector2(SHINGLES, 0.18), down)
	k.beam(Vector3(0, 12.28, -2.22), Vector3(0, 12.28, 2.82), 0.16, 0.12, Vector3.RIGHT, OAK, Vector2(GRAIN, 0))
	for z: float in [-2.0, 2.6]:
		var a := Vector3(-1.9, y1, z)
		var b := Vector3(1.9, y1, z)
		var c := Vector3(0, 12.2, z)
		var uv := func(p: Vector3) -> Vector2: return Vector2(p.x, p.y - y0)
		if z > 0.0:
			k.tri(a, b, c, uv.call(a), uv.call(b), uv.call(c), WEATHERED, Vector2(BOARDS, 0.2))
		else:
			k.tri(b, a, c, uv.call(b), uv.call(a), uv.call(c), WEATHERED, Vector2(BOARDS, 0.2))
	k.box(Vector3(0, 11.05, 2.65), Vector3(0.7, 0, 0), Vector3(0, 0.45, 0), Vector3(0, 0, 0.12), OAK, Vector2(GRAIN, 0))
	var pole_top := Vector3(0, 9.35, -2.0)
	var pole_end := Vector3(0, 0.8, -8.2)
	k.beam(pole_top, pole_end, 0.22, 0.26, Vector3.RIGHT, OAK, Vector2(GRAIN, 0))
	var at := pole_top.lerp(pole_end, 0.35)
	for sx: float in [-1.0, 1.0]:
		k.beam(Vector3(sx * 1.85, 9.4, -1.7), at, 0.12, 0.12, Vector3.UP, OAK, Vector2(GRAIN, 0))
	k.box(pole_end + Vector3(0, 0.05, 0.15), Vector3(1.2, 0, 0), Vector3(0, 0.1, 0), Vector3(0, 0, 0.1), OAK, Vector2(GRAIN, 0))


## A water wheel about its axle (origin, axle along Z): two rims, eight
## spokes to each, sixteen paddles between the rims.
static func _wheel(k: Kit) -> void:
	var n := 16
	for zr: float in [-0.6, 0.6]:
		for i in n:
			var a := (i + 0.5) * TAU / n
			var out := Vector3(cos(a), sin(a), 0)
			var along := Vector3(-sin(a), cos(a), 0)
			k.box(out * 2.2 + Vector3(0, 0, zr), along * 0.9, out * 0.4, Vector3(0, 0, 0.1), WET, Vector2(GRAIN, 0), Vector3.ZERO, false)
		for i in 8:
			var a := (i + 0.25) * TAU / 8.0
			var out := Vector3(cos(a), sin(a), 0)
			k.beam(out * 0.3 + Vector3(0, 0, zr), out * 2.05 + Vector3(0, 0, zr), 0.12, 0.1, Vector3(-sin(a), cos(a), 0), WET, Vector2(GRAIN, 0), false)
	for i in n:
		var a := i * TAU / n
		var out := Vector3(cos(a), sin(a), 0)
		var along := Vector3(-sin(a), cos(a), 0)
		k.box(out * 2.13, along * 0.05, out * 0.65, Vector3(0, 0, 1.1), WET * 1.15, Vector2(GRAIN, 0))
	k.frustum(Vector3(0, 0, -0.68), Vector3(0, 0, 0.68), 0.38, 0.38, 8, WET, Vector2(GRAIN, 0), true)
	k.frustum(Vector3(0, 0, -1.2), Vector3(0, 0, 1.32), 0.17, 0.17, 8, OAK, Vector2(GRAIN, 0), true)


## The mill house, the wheel pit, the tail race and the launder, in the
## works' frame (see add_water_wheel).
static func _works(k: Kit) -> void:
	var wall_h := 5.6
	k.box(Vector3(0, wall_h * 0.5, -3.0), Vector3(8.0, 0, 0), Vector3(0, wall_h, 0), Vector3(0, 0, 6.0), STONE_COL, Vector2(STONE, 0.36), Vector3.UP)
	var ridge := Vector3(0, 8.0, -3.0)
	for s: float in [-1.0, 1.0]:
		var eave := Vector3(0, 8.0 - 3.3 * 0.8, -3.0 + s * 3.3)
		var down := (eave - ridge).normalized()
		var out := Vector3(0, 1.0, s * 0.8).normalized()
		k.box((ridge + eave) * 0.5 + out * 0.05 - down * 0.03, Vector3(8.8, 0, 0), out * 0.1, down * (ridge.distance_to(eave) + 0.06), SHINGLE, Vector2(SHINGLES, 0.2), down)
	k.beam(Vector3(-4.45, 8.08, -3.0), Vector3(4.45, 8.08, -3.0), 0.16, 0.12, Vector3.BACK, OAK, Vector2(GRAIN, 0))
	for s: float in [-1.0, 1.0]:
		var x := s * 4.0
		var a := Vector3(x, wall_h, 0.0)
		var b := Vector3(x, wall_h, -6.0)
		var c := Vector3(x, 8.0, -3.0)
		var uv := func(p: Vector3) -> Vector2: return Vector2(p.z, p.y)
		if s > 0.0:
			k.tri(a, b, c, uv.call(a), uv.call(b), uv.call(c), STONE_COL, Vector2(STONE, 0.36))
		else:
			k.tri(b, a, c, uv.call(b), uv.call(a), uv.call(c), STONE_COL, Vector2(STONE, 0.36))
	k.box(Vector3(1.5, 1.05, -6.03), Vector3(1.1, 0, 0), Vector3(0, 2.1, 0), Vector3(0, 0, 0.08), OAK, Vector2(BOARDS, 0.3), Vector3.UP)
	k.box(Vector3(3.2, 3.6, 0.03), Vector3(0.6, 0, 0), Vector3(0, 0.7, 0), Vector3(0, 0, 0.08), HOLE, Vector2(DARK, 0))
	k.box(Vector3(4.03, 3.0, -3.8), Vector3(0.08, 0, 0), Vector3(0, 0.7, 0), Vector3(0, 0, 0.6), HOLE, Vector2(DARK, 0))
	# The bearings: a block on the house wall, another on the outer pier.
	k.box(Vector3(0, 2.255, 0.12), Vector3(0.7, 0, 0), Vector3(0, 0.35, 0), Vector3(0, 0, 0.24), OAK, Vector2(GRAIN, 0))
	k.box(Vector3(0, 1.1, 2.1), Vector3(0.9, 0, 0), Vector3(0, 2.2, 0), Vector3(0, 0, 0.5), STONE_COL, Vector2(STONE, 0.3), Vector3.UP)
	k.box(Vector3(0, 2.315, 2.1), Vector3(0.6, 0, 0), Vector3(0, 0.23, 0), Vector3(0, 0, 0.45), OAK, Vector2(GRAIN, 0))
	# The race walls: the pit's outer wall on, the house side beyond the house.
	k.box(Vector3(5.7, 0.35, 2.075), Vector3(16.6, 0, 0), Vector3(0, 0.7, 0), Vector3(0, 0, 0.45), STONE_COL, Vector2(STONE, 0.3), Vector3.UP)
	k.box(Vector3(9.0, 0.35, -0.225), Vector3(10.0, 0, 0), Vector3(0, 0.7, 0), Vector3(0, 0, 0.45), STONE_COL, Vector2(STONE, 0.3), Vector3.UP)
	# The breast: a pillar that carries the launder's end, then masonry
	# stepping down close under the paddles to the race.
	k.box(Vector3(-2.925, 1.7, 1.15), Vector3(0.65, 0, 0), Vector3(0, 3.4, 0), Vector3(0, 0, 2.3), STONE_COL, Vector2(STONE, 0.3), Vector3.UP)
	var slices := 6
	for j in slices:
		var x0 := -2.6 + j * 2.6 / slices
		var x1 := x0 + 2.6 / slices
		var top := WHEEL_HUB.y - sqrt(2.6 * 2.6 - x1 * x1) - 0.03
		if top < 0.12:
			continue
		k.box(Vector3((x0 + x1) * 0.5, top * 0.5, 0.925), Vector3(x1 - x0, 0, 0), Vector3(0, top, 0), Vector3(0, 0, 1.85), STONE_COL * 0.9, Vector2(STONE, 0.3), Vector3.UP)
	# The launder: a boarded trough on trestles, falling gently to the wheel.
	var x_head := -14.0
	var x_end := -2.6
	var floor_at := func(x: float) -> float: return 3.48 + (x_end - x) * 0.015
	var zc := WHEEL_HUB.z
	var fa := Vector3(x_head, floor_at.call(x_head) - 0.04, zc)
	var fb := Vector3(x_end, floor_at.call(x_end) - 0.04, zc)
	k.beam(fa, fb, 0.92, 0.08, Vector3.BACK, TIMBER, Vector2(GRAIN, 0))
	for s: float in [-1.0, 1.0]:
		var off := Vector3(0, 0.22, s * 0.43)
		k.beam(fa + off, fb + off, 0.06, 0.6, Vector3.BACK, TIMBER, Vector2(GRAIN, 0))
	for i in 7:
		var x := lerpf(x_head + 0.4, x_end - 0.4, i / 6.0)
		var fy: float = floor_at.call(x)
		k.box(Vector3(x, fy - 0.14, zc), Vector3(0.12, 0, 0), Vector3(0, 0.12, 0), Vector3(0, 0, 1.12), OAK, Vector2(GRAIN, 0))
		for s: float in [-1.0, 1.0]:
			k.box(Vector3(x, fy + 0.14, zc + s * 0.5), Vector3(0.1, 0, 0), Vector3(0, 0.68, 0), Vector3(0, 0, 0.06), OAK, Vector2(GRAIN, 0))
	for x: float in [-12.5, -10.0, -7.5, -5.0]:
		var fy: float = floor_at.call(x)
		var top := fy - 0.2
		for s: float in [-1.0, 1.0]:
			k.box(Vector3(x, top * 0.5, zc + s * 0.5), Vector3(0.18, 0, 0), Vector3(0, top, 0), Vector3(0, 0, 0.18), OAK, Vector2(GRAIN, 0))
		k.beam(Vector3(x, 0.35, zc - 0.5), Vector3(x, top - 0.3, zc + 0.5), 0.1, 0.12, Vector3.RIGHT, OAK, Vector2(GRAIN, 0))
		k.box(Vector3(x, top - 0.1, zc), Vector3(0.2, 0, 0), Vector3(0, 0.12, 0), Vector3(0, 0, 1.3), OAK, Vector2(GRAIN, 0))
	# The head: a stone-faced bank with a channel on top, and the sluice.
	k.box(Vector3(-15.3, 1.675, zc), Vector3(2.6, 0, 0), Vector3(0, 3.35, 0), Vector3(0, 0, 3.1), STONE_COL, Vector2(STONE, 0.36), Vector3.UP)
	for s: float in [-1.0, 1.0]:
		k.box(Vector3(-15.3, 3.7, zc + s * 1.025), Vector3(2.6, 0, 0), Vector3(0, 0.7, 0), Vector3(0, 0, 1.05), STONE_COL, Vector2(STONE, 0.35), Vector3.UP)
		k.box(Vector3(-14.08, 4.05, zc + s * 0.53), Vector3(0.14, 0, 0), Vector3(0, 1.4, 0), Vector3(0, 0, 0.14), OAK, Vector2(GRAIN, 0))
	k.box(Vector3(-14.08, 4.8, zc), Vector3(0.16, 0, 0), Vector3(0, 0.14, 0), Vector3(0, 0, 1.4), OAK, Vector2(GRAIN, 0))
	k.box(Vector3(-14.0, 4.33, zc), Vector3(0.06, 0, 0), Vector3(0, 0.56, 0), Vector3(0, 0, 0.92), TIMBER, Vector2(BOARDS, 0.18), Vector3.UP)
	k.box(Vector3(-14.0, 4.85, zc), Vector3(0.05, 0, 0), Vector3(0, 0.5, 0), Vector3(0, 0, 0.05), OAK, Vector2(GRAIN, 0))


## The water at the wheel, in the works' frame.
static func _water(k: Kit) -> void:
	var zc := WHEEL_HUB.z
	var x_end := -2.6
	var floor_at := func(x: float) -> float: return 3.48 + (x_end - x) * 0.015
	var flat := func(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, kind: float, speed: float, fleck := 1.0) -> void:
		var a := Vector3(x0, y0, z0)
		var b := Vector3(x0, y0, z1)
		var c := Vector3(x1, y1, z1)
		var d := Vector3(x1, y1, z0)
		var col := Color(fleck, 1, 1, 1)
		k.quad(a, b, c, d, Vector2(z0, 0), Vector2(z1, 0), Vector2(z1, x1 - x0), Vector2(z0, x1 - x0), col, Vector2(kind, speed))
	flat.call(-16.6, -14.0, 3.85, 3.85, zc - 0.5, zc + 0.5, RUN, 0.6, 0.3)
	flat.call(-14.0, x_end, floor_at.call(-14.0) + 0.18, floor_at.call(x_end) + 0.18, zc - 0.4, zc + 0.4, RUN, 2.0, 0.6)
	flat.call(-1.3, 14.0, 0.35, 0.35, 0.02, 1.83, RUN, 1.2)
	# The sheet off the launder's lip: a fall until it meets the paddles,
	# then down round the wheel inside the breast to the race.
	var hub := Vector2(0.0, WHEEL_HUB.y)
	var path: Array[Vector2] = []
	var t := 0.0
	var lip := Vector2(x_end, floor_at.call(x_end) + 0.18)
	var p := lip
	while p.distance_to(hub) > 2.35 and t < 1.0:
		path.append(p)
		t += 0.04
		p = lip + Vector2(2.0 * t, -4.9 * t * t)
	var a0 := atan2(p.y - hub.y, p.x - hub.x)
	var a1 := deg_to_rad(-80.0) + TAU
	for i in 9:
		var a := lerpf(a0, a1, i / 8.0)
		path.append(hub + Vector2(cos(a), sin(a)) * 2.32)
	var run := 0.0
	for i in path.size() - 1:
		var q0 := path[i]
		var q1 := path[i + 1]
		var seg := q0.distance_to(q1)
		var fade0 := 1.0 if i < path.size() - 3 else 0.6
		var fade1 := 1.0 if i < path.size() - 4 else 0.3
		k.quad(Vector3(q0.x, q0.y, zc - 0.42), Vector3(q0.x, q0.y, zc + 0.42), Vector3(q1.x, q1.y, zc + 0.42), Vector3(q1.x, q1.y, zc - 0.42),
				Vector2(-0.42, run), Vector2(0.42, run), Vector2(0.42, run + seg), Vector2(-0.42, run + seg),
				Color(1, 1, 1, 1), Vector2(FALL, 3.0), [fade0, fade0, fade1, fade1])
		run += seg
	# Foam: where the sheet strikes the paddles, where the paddles leave the
	# race, and a fading patch carried downstream.
	var strike := Vector3(p.x, p.y, zc)
	var tangent := Vector3(-(p.y - hub.y), p.x - hub.x, 0).normalized()
	var radial := Vector3(p.x - hub.x, p.y - hub.y, 0).normalized()
	k.card(strike, Vector3(0, 0, 1.3), tangent * 1.1, 1.5)
	k.card(strike + radial * 0.1, Vector3(0, 0, 1.2), radial * 0.9, 1.5)
	k.card(Vector3(1.1, 0.37, zc), Vector3(0, 0, 1.75), Vector3(2.8, 0, 0), 1.2)
	k.card(Vector3(4.5, 0.36, zc), Vector3(0, 0, 1.6), Vector3(5.0, 0, 0), 0.9)
	k.card(Vector3(0.9, 0.62, zc), Vector3(0, 0, 1.3), Vector3(1.6, 0.0, 0) + Vector3(0, 0.55, 0), 1.0)


## Far forms: a few boxes each.
static func _far_post(k: Kit) -> void:
	k.box(Vector3(0, 0.9, 0), Vector3(5.5, 0, 0), Vector3(0, 0.4, 0), Vector3(0, 0, 0.4), OAK, Vector2(PLAIN, 0))
	k.box(Vector3(0, 0.9, 0), Vector3(0.4, 0, 0), Vector3(0, 0.4, 0), Vector3(0, 0, 5.5), OAK, Vector2(PLAIN, 0))
	k.box(Vector3(0, 2.4, 0), Vector3(0.6, 0, 0), Vector3(0, 3.0, 0), Vector3(0, 0, 0.6), OAK, Vector2(PLAIN, 0))
	k.box(Vector3(0, 7.0, 0), Vector3(4.0, 0, 0), Vector3(0, 6.15, 0), Vector3(0, 0, 4.0), WEATHERED * 0.9, Vector2(PLAIN, 0))
	_far_roof(k, 10.0, 11.5, 2.3, 4.6, 0.0)
	k.beam(Vector3(0, 3.82, -1.6), Vector3(0, 0.9, -9.4), 0.3, 0.3, Vector3.RIGHT, OAK, Vector2(PLAIN, 0))


static func _far_roof(k: Kit, eave_y: float, ridge_y: float, half: float, depth: float, zc: float) -> void:
	for s: float in [-1.0, 1.0]:
		var a := Vector3(0, ridge_y, zc - depth * 0.5)
		var b := Vector3(0, ridge_y, zc + depth * 0.5)
		var c := Vector3(s * half, eave_y, zc + depth * 0.5)
		var d := Vector3(s * half, eave_y, zc - depth * 0.5)
		if s > 0.0:
			k.quad(a, b, c, d, Vector2(0, 0), Vector2(depth, 0), Vector2(depth, half), Vector2(0, half), SHINGLE * 0.9, Vector2(PLAIN, 0))
		else:
			k.quad(a, d, c, b, Vector2(0, 0), Vector2(0, half), Vector2(depth, half), Vector2(depth, 0), SHINGLE * 0.9, Vector2(PLAIN, 0))
	for s: float in [-1.0, 1.0]:
		var z := zc + s * depth * 0.5
		var a := Vector3(-half, eave_y, z)
		var b := Vector3(half, eave_y, z)
		var c := Vector3(0, ridge_y, z)
		if s > 0.0:
			k.tri(a, b, c, Vector2.ZERO, Vector2(1, 0), Vector2(0.5, 1), WEATHERED * 0.9, Vector2(PLAIN, 0))
		else:
			k.tri(b, a, c, Vector2.ZERO, Vector2(1, 0), Vector2(0.5, 1), WEATHERED * 0.9, Vector2(PLAIN, 0))


static func _far_sails(k: Kit) -> void:
	k.radial_fin = true
	for s in 4:
		var a := s * PI * 0.5
		var out := Vector3(cos(a), sin(a), 0)
		var lead := Vector3(0, 0, 1).cross(out)
		k.two_sided(out * 1.2 + lead * 0.45, out * 10.0 + lead * 0.45, out * 10.0 - lead * 1.5, out * 1.2 - lead * 1.5,
				Vector2(0.45, 1.2), Vector2(0.45, 10.0), Vector2(-1.5, 10.0), Vector2(-1.5, 1.2), SAILCLOTH * 0.75, Vector2(CANVAS, 0))
	k.radial_fin = false


static func _far_tower(k: Kit) -> void:
	k.frustum(Vector3.ZERO, Vector3(0, 9.3, 0), 2.5, 1.85, 8, STONE_COL, Vector2(PLAIN, 0), false)
	k.box(Vector3(0, 10.1, 0.3), Vector3(3.8, 0, 0), Vector3(0, 1.4, 0), Vector3(0, 0, 4.6), WEATHERED * 0.9, Vector2(PLAIN, 0))
	_far_roof(k, 10.74, 12.2, 2.1, 5.0, 0.3)
	k.beam(Vector3(0, 9.35, -2.0), Vector3(0, 0.8, -8.2), 0.3, 0.3, Vector3.RIGHT, OAK, Vector2(PLAIN, 0))


# --- Making meshes from boxes ------------------------------------------------

## Triangles with colour, where on the face (UV, m) and finish (UV2), put
## together into one mesh.
class Kit:
	extends RefCounted
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var tans := PackedFloat32Array()
	var cols := PackedColorArray()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	## On a sail's canvas the finish carries each corner's distance from the
	## hub, so the shader can draw the cloth in towards the heel.
	var radial_fin := false

	## A triangle, its corners counter-clockwise seen from the front.
	func tri(a: Vector3, b: Vector3, c: Vector3, ua: Vector2, ub: Vector2, uc: Vector2, col: Color, fin: Vector2, alpha := [1.0, 1.0, 1.0]) -> void:
		var n := (b - a).cross(c - a)
		if n.length_squared() < 1e-14:
			return
		n = n.normalized()
		var e1 := b - a
		var e2 := c - a
		var d1 := ub - ua
		var d2 := uc - ua
		var det := d1.x * d2.y - d2.x * d1.y
		var t := e1
		if absf(det) > 1e-9:
			t = (e1 * d2.y - e2 * d1.y) / det
		t = t - n * n.dot(t)
		if t.length_squared() < 1e-12:
			t = n.cross(Vector3.UP if absf(n.y) < 0.9 else Vector3.RIGHT)
		t = t.normalized()
		# Godot's front faces wind clockwise.
		var order := [[a, ua, alpha[0]], [c, uc, alpha[2]], [b, ub, alpha[1]]]
		for o: Array in order:
			var p: Vector3 = o[0]
			verts.append(p)
			norms.append(n)
			tans.append_array(PackedFloat32Array([t.x, t.y, t.z, 1.0]))
			cols.append(Color(col.r, col.g, col.b, float(o[2])))
			uvs.append(o[1])
			uv2s.append(Vector2(fin.x, Vector2(p.x, p.y).length()) if radial_fin else fin)

	## A four-cornered face, corners counter-clockwise seen from the front.
	func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, ua: Vector2, ub: Vector2, uc: Vector2, ud: Vector2, col: Color, fin: Vector2, alpha := [1.0, 1.0, 1.0, 1.0]) -> void:
		tri(a, b, c, ua, ub, uc, col, fin, [alpha[0], alpha[1], alpha[2]])
		tri(a, c, d, ua, uc, ud, col, fin, [alpha[0], alpha[2], alpha[3]])

	## A face seen from both sides (canvas, boards).
	func two_sided(a: Vector3, b: Vector3, c: Vector3, d: Vector3, ua: Vector2, ub: Vector2, uc: Vector2, ud: Vector2, col: Color, fin: Vector2) -> void:
		quad(a, b, c, d, ua, ub, uc, ud, col, fin)
		quad(a, d, c, b, ua, ud, uc, ub, col, fin)

	## A box about `center` whose edges are `x`, `y`, `z`. Each face's UV
	## runs along the grain: the edge most along `grain` if given (and
	## pointing its way), else the longer. `caps` false leaves off the two
	## ends of the longest edge (a beam's ends, hidden in what it meets).
	func box(center: Vector3, x: Vector3, y: Vector3, z: Vector3, col: Color, fin: Vector2, grain := Vector3.ZERO, caps := true) -> void:
		var axes: Array[Vector3] = [x, y, z]
		var longest := 0
		for i in 3:
			if axes[i].length() > axes[longest].length():
				longest = i
		var shift := fmod(absf(center.x * 0.37 + center.z * 0.61 + center.y * 0.23), 3.0)
		for i in 3:
			if not caps and i == longest:
				continue
			var p := axes[(i + 1) % 3]
			var q := axes[(i + 2) % 3]
			for s: float in [-1.0, 1.0]:
				var nrm := axes[i] * s
				var fc := center + axes[i] * (0.5 * s)
				var q_is_v: bool
				if grain != Vector3.ZERO:
					q_is_v = absf(q.normalized().dot(grain)) >= absf(p.normalized().dot(grain))
				else:
					q_is_v = q.length() >= p.length()
				var u := p if q_is_v else q
				var v := q if q_is_v else p
				if grain != Vector3.ZERO and v.dot(grain) < 0.0:
					v = -v
				var a := fc - u * 0.5 - v * 0.5
				var lu := u.length()
				var lv := v.length()
				var o := Vector2(shift, 0.0)
				if u.cross(v).dot(nrm) > 0.0:
					quad(a, a + u, a + u + v, a + v, o, o + Vector2(lu, 0), o + Vector2(lu, lv), o + Vector2(0, lv), col, fin)
				else:
					quad(a, a + v, a + u + v, a + u, o, o + Vector2(0, lv), o + Vector2(lu, lv), o + Vector2(lu, 0), col, fin)

	## A beam from `a` to `b`, `w` wide along `side` and `h` deep.
	func beam(a: Vector3, b: Vector3, w: float, h: float, side: Vector3, col: Color, fin: Vector2, caps := true) -> void:
		var d := (b - a).normalized()
		var s := side - d * d.dot(side)
		if s.length_squared() < 1e-8:
			s = d.cross(Vector3.UP if absf(d.y) < 0.99 else Vector3.RIGHT)
		s = s.normalized()
		var up := d.cross(s).normalized()
		box((a + b) * 0.5, s * w, up * h, d * a.distance_to(b), col, fin, Vector3.ZERO, caps)

	## A many-sided round thing from `a` to `b`, `r0` across at `a`, `r1` at `b`.
	func frustum(a: Vector3, b: Vector3, r0: float, r1: float, sides: int, col: Color, fin: Vector2, caps: bool) -> void:
		var d := (b - a).normalized()
		var length := a.distance_to(b)
		var ref := Vector3.RIGHT if absf(d.x) < 0.9 else Vector3.BACK
		var e1 := (ref - d * d.dot(ref)).normalized()
		var e2 := d.cross(e1)
		var rm := (r0 + r1) * 0.5
		for i in sides:
			var t0 := TAU * i / sides
			var t1 := TAU * (i + 1) / sides
			var c0 := e1 * cos(t0) + e2 * sin(t0)
			var c1 := e1 * cos(t1) + e2 * sin(t1)
			var p00 := a + c0 * r0
			var p01 := a + c1 * r0
			var p10 := b + c0 * r1
			var p11 := b + c1 * r1
			quad(p00, p01, p11, p10, Vector2(t0 * rm, 0), Vector2(t1 * rm, 0), Vector2(t1 * rm, length), Vector2(t0 * rm, length), col, fin)
			if caps:
				tri(b, p10, p11, Vector2.ZERO, Vector2(c0.dot(e1), c0.dot(e2)) * r1, Vector2(c1.dot(e1), c1.dot(e2)) * r1, col, fin)
				tri(a, p01, p00, Vector2.ZERO, Vector2(c1.dot(e1), c1.dot(e2)) * r0, Vector2(c0.dot(e1), c0.dot(e2)) * r0, col, fin)

	## A card of foam about `center`, spanning `across` and `along` (the flow
	## runs along), solid in the middle and fading to its edges.
	func card(center: Vector3, across: Vector3, along: Vector3, speed: float) -> void:
		var la := across.length()
		var lb := along.length()
		var c := [center - across * 0.5 - along * 0.5, center + across * 0.5 - along * 0.5, center + across * 0.5 + along * 0.5, center - across * 0.5 + along * 0.5]
		var u := [Vector2(0, 0), Vector2(la, 0), Vector2(la, lb), Vector2(0, lb)]
		var mid := Vector2(la * 0.5, lb * 0.5)
		for i in 4:
			var j := (i + 1) % 4
			tri(center, c[i], c[j], mid, u[i], u[j], Color(1, 1, 1), Vector2(FOAM, speed), [1.0, 0.0, 0.0])

	func mesh() -> ArrayMesh:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = norms
		arrays[Mesh.ARRAY_TANGENT] = tans
		arrays[Mesh.ARRAY_COLOR] = cols
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_TEX_UV2] = uv2s
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return m
