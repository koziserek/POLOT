extends RefCounted
## Siege engines and wall-top gear for Citadel v2's walls, towers and outer
## fields. Everything is stretched unit boxes, cylinders, balls and cones in
## MultiMeshes (as citadel_soup.gd does it), drawn by one material,
## shaders/props_siege.gdshader, whose surfaces (timber, boards, iron, rope,
## hide, stone, shingles, paint, pitch, water, bronze, barrel) are made from
## noise there. No textures, no kit files: all GPLv3-clean.
##
## Pieces (sizes in m; tris = triangles drawn near; inst = MultiMesh copies):
##   trebuchet()      counterweight trebuchet, base 10 x 10, axle 7.5 up,
##                    arm 10 (7.8 + 2.2), counterweight box 1.8 x 1.7 x 1.8
##                    full of stone, sling, trough, windlass with handspikes,
##                    a pile of 20 balls 0.4 across. Cocked: 9.6 high (the
##                    arm down, sling in the trough); thrown: 15 high (the
##                    arm up, the sling hanging and swaying). ~105 inst,
##                    ~3800 tris (1300 of them the ball pile). Far form
##                    (430 m to 6 km): 7 boxes, 84 tris.
##   mangonel()       traction trebuchet, 5.3 high, arm 6 m, 8 pulling ropes
##                    that sway. 45 inst, ~1000 tris.
##   ballista()       springald on a turning stand, stock 2.5 long, frame
##                    1.0 wide, cocked with a bolt. 44 inst, ~840 tris.
##   bolt_rack()      1.1 x 0.95 x 0.4, 3 shelves of 6 bolts. 84 inst, ~1600 tris.
##   hoarding()       timber brattice over a battlement, 2 m bays, sticking
##                    out 2 m, roof 3 m above the wall-walk, floor holes and
##                    loops. 3 bays: 49 inst, ~590 tris.
##   battlement()     a plain stone wall with merlons: a STAND-IN for the
##                    previews only (the map has its own walls).
##   mantlet()        wheeled timber shield 2 x 2.2 with a tail wheel. 18 inst, 336 tris.
##   pavise()         painted standing shield 0.62 x 1.25 with a prop. 3 inst.
##   siege_tower()    belfry 4 x 4 x 14 on 4 wheels, hide-covered front,
##                    drawbridge up at the top storey, open framed back with
##                    ladders. 142 inst, ~2700 tris. Far form: 4 boxes.
##   ram()            ram under a hide-covered penthouse on 4 wheels,
##                    3.2 x 3.5 x 7. 45 inst, ~950 tris.
##   cheval_de_frise() a log with crossed stakes pointed both ends, 4-5 long
##                    (4 m: 28 inst, ~750 tris).
##   stake_row()      rows of sharpened stakes leaning out, on a low bank
##                    (6 m x 2 rows: 47 inst, ~1300 tris).
##   ball_store()     bin of 0.4 m balls; bolt_store() open chest of bolts.
##   cauldron()       pitch cauldron on a timber tripod over a cold fire ring.
##   alarm_bell()     bronze bell on a post frame, a horn on a peg.
##   shelter()        watchman's open-fronted shelter 1.5 x 1.4, pent roof.
##   fire_buckets()   leather buckets on a rail; water_barrels() with ladles.
##   The small wall-walk pieces are 9-27 inst, 180-1100 tris each
##   (piece_stats(), or the preview's --stats, lists them all).
##
## Draw calls: one MultiMesh per kind (box, cylinder, ball, cone) per Pile
## (near: small bits, no shadows, to 140 m; mid: structure, shadows, to
## 460 m; far: far forms, 430 m to 6 km) per square of ground (`cell`). The
## specimens group straddles two squares: 25 draw calls plus shadow passes,
## 815 copies, ~19 k triangles. A map placing hundreds of pieces costs at
## most 12 calls per 64 m square that holds any.
##
## Solid for the drone (boxes collected in Build.solids, as [Transform3D of
## the box's centre, size]; the integrator turns them into colliders, see
## the woodwork's _solid): trebuchet sills, cross beams, legs, ties, struts,
## heads, axle, arm and counterweight box (the A-frame's triangle under the
## axle stays open, about 4 m wide and 4 m high, and the space between the
## frames is clear from 1 to 4.5 m up); mangonel frame and arm; the ballista
## as one box; hoardings as one box each run plus their struts; siege tower
## as one box 4.6 x 14 x 4.4; ram as one box; mantlets, cheval-de-frise,
## stake rows, cauldron, bell frame, shelter, barrels, stores as boxes.
## Not solid: ropes, slings, pulling ropes, bolts, buckets, the pile of balls.
##
## Where in the city: trebuchets and mangonels on the FAIRGROUND (muster
## field) and outer-tower decks big enough (12 m); siege towers, rams,
## mantlet lines, pavises, cheval-de-frise and stake rows in the outer field
## before the barbican, as a besiegers' camp or an engine park; hoardings on
## stretches of the outer wall and towers (at the wall-walk's outer face,
## Z out), with cauldrons at crenels, ball and bolt stores, the bell frame,
## shelters, buckets and barrels on the wall-walk every 40-80 m; ballistae
## on tower decks. Weapon racks and armour stands are the woodwork's.
##
## Wind: set_wind() sets the shared material's `wind`; the thrown
## trebuchet's sling, the mangonel's pulling ropes and the bell rope sway
## in it (in the vertex shader). In the map, feed it from the sim's wind
## (or a `wind_air` global, audit 2 H). The shader does not use the map's
## cloud_light(): add it there if the props should darken under clouds.
## Quality: on low, drop the near Pile's draw distance (Build.near.reach).

const SHADER := preload("res://maps/shaders/props_siege.gdshader")

## Surfaces, as props_siege.gdshader reads them.
const PLAIN := 0
const TIMBER_S := 1
const BOARDS := 2
const IRON_S := 3
const ROPE_S := 4
const HIDE_S := 5
const STONE_S := 6
const SHINGLES := 7
const PAINT := 8
const PITCH_S := 9
const WATER_S := 10
const BRONZE_S := 11
const BARREL := 12

const TIMBER := Color(0.36, 0.28, 0.2)
const OAK := Color(0.29, 0.21, 0.14)
const SAWN := Color(0.52, 0.41, 0.29)
const IRON := Color(0.17, 0.16, 0.15)
const ROPE := Color(0.58, 0.5, 0.36)
const HIDE := Color(0.44, 0.32, 0.21)
const STONE := Color(0.63, 0.6, 0.54)
const SHINGLE := Color(0.4, 0.33, 0.25)
const PITCH := Color(0.035, 0.03, 0.025)
const WATER := Color(0.09, 0.11, 0.12)
const BRONZE := Color(0.5, 0.35, 0.17)
const HORN := Color(0.74, 0.67, 0.52)
const CHAR := Color(0.07, 0.06, 0.055)
const EARTH := Color(0.34, 0.28, 0.21)
const WALL := Color(0.68, 0.64, 0.57)
## Pavise paints: muted heraldic reds, blues, greens, ochre.
const PAINTS: Array[Color] = [Color(0.55, 0.12, 0.1), Color(0.14, 0.22, 0.45), Color(0.18, 0.35, 0.2), Color(0.62, 0.45, 0.12), Color(0.12, 0.12, 0.12)]

static var _units: Array = []
static var _material: ShaderMaterial


## The one material every siege piece shares.
static func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = SHADER
	return _material


## The unit box, cylinder, ball and cone every piece is a copy of.
static func units() -> Array:
	if _units.is_empty():
		var mat := material()
		var box := BoxMesh.new()
		box.material = mat
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.5
		cyl.bottom_radius = 0.5
		cyl.height = 1.0
		cyl.radial_segments = 8
		cyl.rings = 0
		cyl.material = mat
		var ball := SphereMesh.new()
		ball.radius = 0.5
		ball.height = 1.0
		ball.radial_segments = 8
		ball.rings = 4
		ball.material = mat
		var cone := CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = 0.5
		cone.height = 1.0
		cone.radial_segments = 8
		cone.rings = 0
		cone.cap_top = false
		cone.material = mat
		_units = [box, cyl, ball, cone]
	return _units


## Custom data for a surface: `count` as the surface reads it, and how far
## below their hook the -Y and +Y ends hang (for things that swing).
static func fin(surface: int, count := 0.0, hang_a := 0.0, hang_b := 0.0) -> Color:
	return Color(float(surface), count, hang_a, hang_b)


## Copies of the four unit shapes, sorted into squares of ground, each square
## one MultiMesh per shape, drawn from `begin` to `reach` metres off.
class Pile:
	var reach := 140.0
	var begin := 0.0
	var shadows := true
	var cell := 64.0
	## Fade over this many metres where a near and a far form hand over.
	var margin := 0.0
	var _cells := {}

	func _init(reach_m: float, begin_m: float, cast_shadows: bool, cell_size: float) -> void:
		reach = reach_m
		begin = begin_m
		shadows = cast_shadows
		cell = cell_size

	func put(kind: int, c: Vector3, x: Vector3, y: Vector3, z: Vector3, color: Color, f: Color) -> void:
		var key := Vector2i(floori(c.x / cell), floori(c.z / cell))
		if not _cells.has(key):
			_cells[key] = [PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array()]
		var a: PackedFloat32Array = _cells[key][kind]
		var n := a.size()
		a.resize(n + 20)
		a[n] = x.x; a[n + 1] = y.x; a[n + 2] = z.x; a[n + 3] = c.x
		a[n + 4] = x.y; a[n + 5] = y.y; a[n + 6] = z.y; a[n + 7] = c.y
		a[n + 8] = x.z; a[n + 9] = y.z; a[n + 10] = z.z; a[n + 11] = c.z
		a[n + 12] = color.r; a[n + 13] = color.g; a[n + 14] = color.b; a[n + 15] = 1.0
		a[n + 16] = f.r; a[n + 17] = f.g; a[n + 18] = f.b; a[n + 19] = f.a
		_cells[key][kind] = a

	## Make the MultiMeshes under `group`; returns [draw calls, copies, triangles].
	func commit(group: Node3D, shapes: Array) -> Array[int]:
		var calls := 0
		var copies := 0
		var tris := 0
		for key: Vector2i in _cells:
			for kind in 4:
				var a: PackedFloat32Array = _cells[key][kind]
				if a.is_empty():
					continue
				var mm := MultiMesh.new()
				mm.transform_format = MultiMesh.TRANSFORM_3D
				mm.use_colors = true
				mm.use_custom_data = true
				mm.mesh = shapes[kind]
				mm.instance_count = a.size() / 20
				mm.buffer = a
				var inst := MultiMeshInstance3D.new()
				inst.multimesh = mm
				inst.visibility_range_begin = begin
				inst.visibility_range_end = reach
				if margin > 0.0:
					inst.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
					if begin > 0.0:
						inst.visibility_range_begin_margin = margin
					else:
						inst.visibility_range_end_margin = margin
				inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				group.add_child(inst)
				calls += 1
				copies += mm.instance_count
				tris += mm.instance_count * ((shapes[kind] as Mesh).get_faces().size() / 3)
		_cells.clear()
		return [calls, copies, tris]


## What the piece builders draw into: three Piles (near bits, mid structure,
## far forms), a random source for small variations, and the solid boxes.
class Build:
	var near: Pile
	var mid: Pile
	var far: Pile
	var rng := RandomNumberGenerator.new()
	## Solid boxes: [Transform3D of the box's centre, Vector3 size].
	var solids: Array = []

	func _init(seed_value: int, cell := 64.0) -> void:
		rng.seed = seed_value
		near = Pile.new(140.0, 0.0, false, cell)
		mid = Pile.new(460.0, 0.0, true, cell)
		far = Pile.new(6000.0, 430.0, true, cell)
		mid.margin = 30.0
		far.margin = 30.0

	func shade(c: Color, spread := 0.1) -> Color:
		return c * rng.randf_range(1.0 - spread, 1.0 + spread)

	## A box standing in the frame `at`: `pos` the middle of its underside.
	func box(p: Pile, at: Transform3D, pos: Vector3, size: Vector3, color: Color, f: Color, turn := 0.0) -> void:
		var b := at.basis * Basis(Vector3.UP, turn)
		p.put(0, at * (pos + Vector3(0.0, size.y * 0.5, 0.0)), b.x * size.x, b.y * size.y, b.z * size.z, color, f)

	## An upright cylinder in the frame `at`: `pos` the middle of its foot.
	func cyl(p: Pile, at: Transform3D, pos: Vector3, width: float, height: float, color: Color, f: Color) -> void:
		var b := at.basis
		p.put(1, at * (pos + Vector3(0.0, height * 0.5, 0.0)), b.x * width, b.y * height, b.z * width, color, f)

	## A box from `a` to `b` (its length, local Y), `w` wide along `side`, `t` thick.
	func beam(p: Pile, a: Vector3, b: Vector3, side: Vector3, w: float, t: float, color: Color, f: Color) -> void:
		var d := b - a
		var dn := d.normalized()
		var across := side.normalized()
		across = (across - dn * across.dot(dn)).normalized()
		p.put(0, (a + b) * 0.5, across * w, d, dn.cross(across).normalized() * t, color, f)

	## A cylinder from `a` to `b` (its axis, local Y), `wide` across.
	func rod(p: Pile, a: Vector3, b: Vector3, wide: float, color: Color, f: Color) -> void:
		var d := b - a
		var s := (Vector3.UP if absf(d.normalized().y) < 0.9 else Vector3.RIGHT).cross(d).normalized()
		p.put(1, (a + b) * 0.5, s * wide, d, d.cross(s).normalized() * wide, color, f)

	## A cone with its base at `a` and its point at `b`, `wide` across the base.
	func cone(p: Pile, a: Vector3, b: Vector3, wide: float, color: Color, f: Color) -> void:
		var d := b - a
		var s := (Vector3.UP if absf(d.normalized().y) < 0.9 else Vector3.RIGHT).cross(d).normalized()
		p.put(3, (a + b) * 0.5, s * wide, d, d.cross(s).normalized() * wide, color, f)

	## A ball about `c`, `d` across (a vector for a squashed one), in `at`'s axes.
	func ball(p: Pile, at: Transform3D, c: Vector3, d: Vector3, color: Color, f: Color) -> void:
		var b := at.basis
		p.put(2, at * c, b.x * d.x, b.y * d.y, b.z * d.z, color, f)

	## A solid box in the frame `at`: `pos` the middle of its underside.
	func solid(at: Transform3D, pos: Vector3, size: Vector3) -> void:
		solids.append([at * Transform3D(Basis(), pos + Vector3(0.0, size.y * 0.5, 0.0)), size])

	## A solid box from `a` to `b` (its axis), `wide` across.
	func solid_beam(a: Vector3, b: Vector3, wide: float) -> void:
		var d := b - a
		var basis := Basis()
		basis.y = d.normalized()
		basis.x = (Vector3.UP if absf(basis.y.y) < 0.9 else Vector3.RIGHT).cross(basis.y).normalized()
		basis.z = basis.x.cross(basis.y)
		solids.append([Transform3D(basis, (a + b) * 0.5), Vector3(wide, d.length(), wide)])

	## Make every Pile's MultiMeshes under a new node `name` (not yet in a
	## tree), from the unit `shapes` (siege.gd's units()). The node's
	## metadata: "solids", "draw_calls", "copies", "triangles".
	func commit(name: String, shapes: Array) -> Node3D:
		var group := Node3D.new()
		group.name = name
		group.add_to_group("no_collision")
		var total: Array[int] = [0, 0, 0]
		for p: Pile in [near, mid, far]:
			var r := p.commit(group, shapes)
			for i in 3:
				total[i] += r[i]
		group.set_meta("solids", solids)
		group.set_meta("draw_calls", total[0])
		group.set_meta("copies", total[1])
		group.set_meta("triangles", total[2])
		return group


## The MultiMeshes of everything built into `b`, under a new node `name`.
static func finish(b: Build, name := "Siege") -> Node3D:
	return b.commit(name, units())


## A frame at `pos` in `at`, turned `turn` about Y.
static func _xf(at: Transform3D, pos: Vector3, turn := 0.0) -> Transform3D:
	return at * Transform3D(Basis(Vector3.UP, turn), pos)


## Set the wind (m/s, world axes) for every siege piece.
static func set_wind(_group: Node3D, wind: Vector3) -> void:
	material().set_shader_parameter("wind", wind)


# --- Trebuchet ---------------------------------------------------------------

## A counterweight trebuchet in `at` (Y up, throwing along +Z, the axle
## along X): A-frames with braces on a base frame, the arm on its axle, a
## hinged box of stone, sling, trough and windlass, and a pile of balls on
## its +X side. `cocked`: the arm pulled down and the sling in the trough;
## otherwise the arm is up after a throw, the sling hanging from its tip.
static func trebuchet(b: Build, at: Transform3D, cocked := true) -> void:
	var wood := b.shade(TIMBER, 0.06)
	var dark := wood * 0.82
	var grain := fin(TIMBER_S)
	var iron := fin(IRON_S)
	var rope := fin(ROPE_S)
	var ax := at.basis.x
	# Base: cross-beams on the ground, the long sills on them.
	for z: float in [-4.6, 4.6]:
		b.box(b.mid, at, Vector3(0.0, 0.0, z), Vector3(3.6, 0.35, 0.4), dark, grain)
		b.solid(at, Vector3(0.0, 0.0, z), Vector3(3.6, 0.35, 0.4))
	for z: float in [-2.3, 2.3]:
		b.box(b.mid, at, Vector3(0.0, 0.0, z), Vector3(10.0, 0.35, 0.4), dark, grain)
		b.solid(at, Vector3(0.0, 0.0, z), Vector3(10.0, 0.35, 0.4))
	for x: float in [-1.45, 1.45]:
		b.box(b.mid, at, Vector3(x, 0.35, 0.0), Vector3(0.42, 0.42, 10.2), wood, grain)
		b.solid(at, Vector3(x, 0.35, 0.0), Vector3(0.42, 0.42, 10.2))
	# Two A-frames: legs from the sills to a head block that bears the axle,
	# a tie across each, knee braces at the feet and struts out to the
	# cross-beams' ends. Their triangle stays open below the tie.
	var axle_y := 7.5
	for x: float in [-1.45, 1.45]:
		for s: float in [-1.0, 1.0]:
			var foot := at * Vector3(x, 0.77, s * 3.4)
			var top := at * Vector3(x, axle_y + 0.2, s * 0.2)
			b.beam(b.mid, foot, top, ax, 0.36, 0.36, wood, grain)
			b.solid_beam(foot, top, 0.4)
			var knee_y := 2.4
			var knee_z := s * (3.4 - (knee_y - 0.77) / 6.93 * 3.2)
			b.beam(b.mid, at * Vector3(x, 0.77, s * 4.5), at * Vector3(x, knee_y, knee_z), ax, 0.2, 0.2, wood, grain)
			var strut_z := s * (3.4 - (4.0 - 0.77) / 6.93 * 3.2)
			var out := signf(x)
			b.beam(b.mid, at * Vector3(out * 4.8, 0.35, s * 2.3), at * Vector3(x + out * 0.15, 4.0, strut_z), at.basis.z, 0.24, 0.24, wood, grain)
			b.solid_beam(at * Vector3(out * 4.8, 0.35, s * 2.3), at * Vector3(x + out * 0.15, 4.0, strut_z), 0.28)
		b.box(b.mid, at, Vector3(x, 4.9, 0.0), Vector3(0.24, 0.24, 3.3), wood, grain)
		b.solid(at, Vector3(x, 4.9, 0.0), Vector3(0.26, 0.26, 3.3))
		b.box(b.mid, at, Vector3(x, axle_y - 0.5, 0.0), Vector3(0.46, 1.0, 0.9), dark, grain)
		b.solid(at, Vector3(x, axle_y - 0.5, 0.0), Vector3(0.46, 1.0, 0.9))
		b.box(b.near, at, Vector3(x + signf(x) * 0.25, axle_y - 0.3, 0.0), Vector3(0.04, 0.6, 0.6), IRON, iron)
	# The axle through both heads, iron caps on its ends.
	b.rod(b.mid, at * Vector3(-1.8, axle_y, 0.0), at * Vector3(1.8, axle_y, 0.0), 0.34, dark, grain)
	b.solid_beam(at * Vector3(-1.8, axle_y, 0.0), at * Vector3(1.8, axle_y, 0.0), 0.36)
	for x: float in [-1.82, 1.82]:
		b.rod(b.near, at * Vector3(x - 0.05, axle_y, 0.0), at * Vector3(x + 0.05, axle_y, 0.0), 0.42, IRON, iron)
	# The arm: 7.8 m to the sling end, 2.2 m to the counterweight, tapering.
	var u := Vector3(0.0, -0.825, -0.565) if cocked else Vector3(0.0, sin(deg_to_rad(70.0)), cos(deg_to_rad(70.0)))
	var axle := Vector3(0.0, axle_y, 0.0)
	var tip := axle + u * 7.8
	var short := axle - u * 2.2
	var arm := b.shade(TIMBER * 0.9, 0.05)
	b.beam(b.mid, at * short, at * axle, ax, 0.5, 0.6, arm, grain)
	b.beam(b.mid, at * axle, at * (axle + u * 4.0), ax, 0.44, 0.5, arm, grain)
	b.beam(b.mid, at * (axle + u * 4.0), at * tip, ax, 0.32, 0.36, arm, grain)
	b.solid_beam(at * short, at * tip, 0.6)
	for d: float in [-1.9, -0.6, 0.6, 1.8, 3.2]:
		var p := axle + u * d
		var w := 0.54 if d < 0.0 else 0.48
		b.beam(b.near, at * (p - u * 0.04), at * (p + u * 0.04), ax, w, w + 0.06, IRON, iron)
	for d: float in [5.4, 7.4]:
		var p := axle + u * d
		b.beam(b.near, at * (p - u * 0.04), at * (p + u * 0.04), ax, 0.36, 0.4, IRON, iron)
	b.rod(b.near, at * tip, at * (tip + u * 0.4), 0.05, IRON, iron)
	# The counterweight: a box of boards on corner posts, banded, full of
	# stones, hung from a pin through the arm's short end.
	b.rod(b.near, at * (short - Vector3(0.55, 0.0, 0.0)), at * (short + Vector3(0.55, 0.0, 0.0)), 0.13, IRON, iron)
	for x: float in [-0.42, 0.42]:
		b.beam(b.mid, at * (short + Vector3(x, 0.08, 0.0)), at * (short + Vector3(x, -0.82, 0.0)), at.basis.z, 0.2, 0.08, IRON, iron)
	var top_y := short.y - 0.75
	var bottom := top_y - 1.7
	var cw := Vector3(0.0, bottom, short.z)
	b.box(b.mid, at, cw, Vector3(1.8, 1.7, 1.8), b.shade(SAWN * 0.75, 0.05), fin(BOARDS, 0.24))
	b.solid(at, cw, Vector3(1.9, 1.8, 1.9))
	for cx: float in [-0.92, 0.92]:
		for cz: float in [-0.92, 0.92]:
			b.box(b.mid, at, cw + Vector3(cx, -0.05, cz), Vector3(0.16, 1.85, 0.16), dark, grain)
	for h: float in [0.3, 1.35]:
		b.box(b.near, at, cw + Vector3(0.0, h, 0.0), Vector3(1.86, 0.08, 1.86), IRON, iron)
	b.box(b.mid, at, cw + Vector3(0.0, 1.7, 0.0), Vector3(1.96, 0.2, 0.22), dark, grain)
	for i in 8:
		var d := b.rng.randf_range(0.32, 0.52)
		b.ball(b.near, at, cw + Vector3(b.rng.randf_range(-0.6, 0.6), 1.62 + d * 0.15, b.rng.randf_range(-0.6, 0.6)), Vector3(d, d * 0.8, d * 1.1), b.shade(STONE, 0.12), fin(STONE_S))
	# The trough under the frame that the sling lies in.
	b.box(b.mid, at, Vector3(0.0, 0.35, -1.2), Vector3(1.0, 0.08, 7.4), b.shade(SAWN * 0.8), fin(BOARDS, 0.25))
	for x: float in [-0.5, 0.5]:
		b.box(b.mid, at, Vector3(x, 0.35, -1.2), Vector3(0.06, 0.28, 7.4), b.shade(SAWN * 0.8), fin(BOARDS, 0.25))
	# The windlass at the back: a drum on two posts, handspikes through hubs.
	var wz := -4.85
	for x: float in [-1.45, 1.45]:
		b.box(b.mid, at, Vector3(x, 0.77, wz), Vector3(0.2, 0.62, 0.32), dark, grain)
	b.rod(b.mid, at * Vector3(-1.62, 1.15, wz), at * Vector3(1.62, 1.15, wz), 0.45, wood, grain)
	b.solid(at, Vector3(0.0, 0.92, wz), Vector3(3.2, 0.46, 0.46))
	for x: float in [-1.75, 1.75]:
		b.rod(b.near, at * Vector3(x - 0.07, 1.15, wz), at * Vector3(x + 0.07, 1.15, wz), 0.5, dark, grain)
		for k in 2:
			var a := 0.35 + k * PI * 0.5 + (0.3 if x > 0.0 else 0.0)
			var dir := Vector3(0.0, cos(a), sin(a))
			b.rod(b.near, at * (Vector3(x, 1.15, wz) - dir * 0.68), at * (Vector3(x, 1.15, wz) + dir * 0.68), 0.06, b.shade(SAWN), grain)
	# Ball pile on the +X side: shaped stones 0.4 m across, stacked.
	var pile := _xf(at, Vector3(6.3, 0.0, -1.2))
	_ball_pile(b, pile, 4, 3, 0.4)
	for i in 3:
		b.ball(b.near, at, Vector3(5.6 + b.rng.randf_range(-0.4, 0.8), 0.2, b.rng.randf_range(0.2, 1.5)), Vector3.ONE * 0.4, b.shade(STONE, 0.1), fin(STONE_S))
	if cocked:
		# The arm pulled down by the windlass's rope; the sling from the tip
		# along the trough, a ball in its pouch.
		var hook := axle + u * 6.6
		b.rod(b.near, at * Vector3(0.0, 1.37, wz), at * hook, 0.04, ROPE, rope)
		b.box(b.near, at, hook - Vector3(0.0, 0.05, 0.0), Vector3(0.36, 0.1, 0.1), IRON, iron)
		for sx: float in [-0.13, 0.13]:
			b.rod(b.near, at * tip, at * Vector3(sx, 0.47, -3.6), 0.03, ROPE, rope)
			b.rod(b.near, at * Vector3(sx, 0.47, -3.6), at * Vector3(sx * 0.9, 0.47, 0.95), 0.03, ROPE, rope)
		b.box(b.near, at, Vector3(0.0, 0.43, 1.2), Vector3(0.46, 0.05, 0.62), HIDE, fin(HIDE_S))
		b.ball(b.near, at, Vector3(0.0, 0.66, 1.2), Vector3.ONE * 0.4, b.shade(STONE, 0.08), fin(STONE_S))
	else:
		# The sling hanging from the tip, swinging in the wind; the
		# windlass's rope slack on the ground.
		for sx: float in [-0.13, 0.13]:
			b.rod(b.near, at * tip, at * (tip + Vector3(sx, -4.8, 0.0)), 0.03, ROPE, fin(ROPE_S, 0.0, 0.0, 4.8))
		b.beam(b.near, at * (tip + Vector3(0.0, -4.75, 0.0)), at * (tip + Vector3(0.0, -5.2, 0.0)), ax, 0.4, 0.08, HIDE, fin(HIDE_S, 0.0, 4.75, 5.2))
		b.rod(b.near, at * Vector3(0.0, 1.37, wz), at * Vector3(0.1, 0.45, -2.3), 0.04, ROPE, rope)
		b.cyl(b.near, at, Vector3(0.1, 0.43, -1.9), 0.6, 0.1, ROPE, rope)
	# The far form: sills, legs, arm and box as thick plain boxes.
	var far_wood := TIMBER * 0.95
	b.box(b.far, at, Vector3.ZERO, Vector3(3.4, 0.8, 10.2), far_wood, fin(PLAIN))
	for x: float in [-1.45, 1.45]:
		for s: float in [-1.0, 1.0]:
			b.beam(b.far, at * Vector3(x, 0.6, s * 3.4), at * Vector3(x, axle_y + 0.4, s * 0.2), ax, 0.7, 0.7, far_wood, fin(PLAIN))
	b.beam(b.far, at * short, at * tip, ax, 0.75, 0.75, OAK, fin(PLAIN))
	b.box(b.far, at, cw, Vector3(1.9, 1.8, 1.9), SAWN * 0.7, fin(PLAIN))


## A stacked pile of balls `d` across in the frame `at`: `nx` by `nz` at
## the bottom, one fewer each way on every layer up.
static func _ball_pile(b: Build, at: Transform3D, nx: int, nz: int, d: float) -> void:
	var layer := 0
	while nx - layer > 0 and nz - layer > 0:
		var cx := nx - layer
		var cz := nz - layer
		for i in cx:
			for k in cz:
				var p := Vector3((i - (cx - 1) * 0.5) * d, d * 0.5 + layer * d * 0.72, (k - (cz - 1) * 0.5) * d)
				var s := d * b.rng.randf_range(0.93, 1.0)
				b.ball(b.mid if layer == 0 and i % 2 == 0 else b.near, at, p, Vector3.ONE * s, b.shade(STONE, 0.1), fin(STONE_S))
		layer += 1


# --- Mangonel (traction trebuchet) ------------------------------------------

## A traction trebuchet in `at`, 5.3 m high, throwing along +Z: a light
## A-frame pair, the arm at rest with its long end on the ground at the
## back, pulling ropes hanging from the short end in front.
static func mangonel(b: Build, at: Transform3D) -> void:
	var wood := b.shade(TIMBER, 0.08)
	var dark := wood * 0.85
	var grain := fin(TIMBER_S)
	var iron := fin(IRON_S)
	var ax := at.basis.x
	for z: float in [-1.9, 1.9]:
		b.box(b.mid, at, Vector3(0.0, 0.0, z), Vector3(1.6, 0.25, 0.3), dark, grain)
	for z: float in [-1.0, 1.0]:
		b.box(b.mid, at, Vector3(0.0, 0.0, z), Vector3(4.4, 0.25, 0.3), dark, grain)
	for x: float in [-0.6, 0.6]:
		b.box(b.mid, at, Vector3(x, 0.25, 0.0), Vector3(0.28, 0.3, 4.4), wood, grain)
		b.solid(at, Vector3(x, 0.0, 0.0), Vector3(0.3, 0.55, 4.4))
	var axle_y := 4.2
	for x: float in [-0.6, 0.6]:
		for s: float in [-1.0, 1.0]:
			var foot := at * Vector3(x, 0.55, s * 2.0)
			var top := at * Vector3(x, axle_y + 0.25, s * 0.12)
			b.beam(b.mid, foot, top, ax, 0.22, 0.22, wood, grain)
			b.solid_beam(foot, top, 0.26)
			var out := signf(x)
			b.beam(b.mid, at * Vector3(out * 2.0, 0.25, s * 1.0), at * Vector3(x + out * 0.1, 2.6, s * 1.0), at.basis.z, 0.15, 0.15, wood, grain)
		b.box(b.mid, at, Vector3(x, 2.75, 0.0), Vector3(0.16, 0.16, 2.0), wood, grain)
		b.box(b.mid, at, Vector3(x, axle_y - 0.35, 0.0), Vector3(0.3, 0.7, 0.55), dark, grain)
		b.solid(at, Vector3(x, axle_y - 0.35, 0.0), Vector3(0.3, 0.7, 0.55))
	b.rod(b.mid, at * Vector3(-0.85, axle_y, 0.0), at * Vector3(0.85, axle_y, 0.0), 0.2, dark, grain)
	var u := Vector3(0.0, -0.804, -0.594)
	var axle := Vector3(0.0, axle_y, 0.0)
	var tip := axle + u * 4.6
	var short := axle - u * 1.4
	b.beam(b.mid, at * short, at * axle, ax, 0.3, 0.34, b.shade(OAK), grain)
	b.beam(b.mid, at * axle, at * tip, ax, 0.24, 0.26, b.shade(OAK), grain)
	b.solid_beam(at * short, at * tip, 0.36)
	for d: float in [-0.8, 0.5, 2.5]:
		var p := axle + u * d
		b.beam(b.near, at * (p - u * 0.03), at * (p + u * 0.03), ax, 0.34, 0.38, IRON, iron)
	# Pulling ropes from an iron ring at the short end, a toggle on each.
	b.rod(b.near, at * (short - Vector3(0.0, 0.1, 0.0)), at * (short + Vector3(0.0, 0.05, 0.0)), 0.2, IRON, iron)
	for i in 8:
		var x := (i - 3.5) * 0.09
		var drop := b.rng.randf_range(3.7, 4.2)
		var end := short + Vector3(x, -drop, 0.25 + absf(x) * 0.6 + b.rng.randf_range(0.0, 0.35))
		var hang := (end - short).length()
		b.rod(b.near, at * short, at * end, 0.035, ROPE, fin(ROPE_S, 0.0, 0.0, hang))
		b.rod(b.near, at * (end - Vector3(0.12, 0.0, 0.0)), at * (end + Vector3(0.12, 0.0, 0.0)), 0.04, SAWN, fin(TIMBER_S, 0.0, hang, hang))
	# The sling lying back from the tip, a ball in its pouch.
	b.rod(b.near, at * tip, at * Vector3(0.0, 0.28, -2.1), 0.025, ROPE, fin(ROPE_S))
	b.rod(b.near, at * Vector3(0.0, 0.28, -2.1), at * Vector3(0.0, 0.28, 0.3), 0.025, ROPE, fin(ROPE_S))
	b.box(b.near, at, Vector3(0.0, 0.25, 0.45), Vector3(0.32, 0.04, 0.4), HIDE, fin(HIDE_S))
	b.ball(b.near, at, Vector3(0.0, 0.43, 0.45), Vector3.ONE * 0.3, b.shade(STONE), fin(STONE_S))


# --- Ballista and bolts --------------------------------------------------------

## A springald in `at` on a turning stand, its stock 2.5 m long turned
## `turn` about Y and raised `pitch` (rad); cocked, a bolt in its groove.
static func ballista(b: Build, at: Transform3D, turn := 0.0, pitch := 0.08) -> void:
	var wood := b.shade(SAWN * 0.85, 0.06)
	var dark := b.shade(TIMBER, 0.06)
	var grain := fin(TIMBER_S)
	var iron := fin(IRON_S)
	var rope := fin(ROPE_S)
	# The stand: a cross foot, a post, four braces, a turntable.
	for k in 2:
		b.box(b.mid, at, Vector3.ZERO, Vector3(1.6, 0.14, 0.14), dark, grain, PI * 0.25 + k * PI * 0.5)
	b.box(b.mid, at, Vector3(0.0, 0.14, 0.0), Vector3(0.18, 0.88, 0.18), dark, grain)
	for k in 4:
		var a := PI * 0.25 + k * PI * 0.5
		var dir := Vector3(sin(a), 0.0, cos(a))
		b.beam(b.mid, at * (dir * 0.66 + Vector3(0.0, 0.14, 0.0)), at * (dir * 0.09 + Vector3(0.0, 0.62, 0.0)), at.basis * Vector3.UP.cross(dir), 0.08, 0.08, dark, grain)
	b.cyl(b.near, at, Vector3(0.0, 1.02, 0.0), 0.44, 0.06, IRON, iron)
	var top := _xf(at, Vector3(0.0, 1.08, 0.0), turn)
	b.solid(top, Vector3(0.0, -1.08, -0.15), Vector3(1.7, 1.75, 2.6))
	for x: float in [-0.17, 0.17]:
		b.box(b.mid, top, Vector3(x, 0.0, 0.0), Vector3(0.06, 0.36, 0.34), dark, grain)
	var sf := top * Transform3D(Basis(Vector3.RIGHT, -pitch), Vector3(0.0, 0.26, 0.0))
	b.rod(b.near, sf * Vector3(-0.23, 0.0, 0.0), sf * Vector3(0.23, 0.0, 0.0), 0.05, IRON, iron)
	b.box(b.mid, sf, Vector3(0.0, -0.08, -0.2), Vector3(0.2, 0.16, 2.5), wood, grain)
	# The frame in front: two beams, four stiles, a skein of rope twisted by
	# an iron washer and lever top and bottom in each side.
	for y: float in [0.28, -0.39]:
		b.box(b.mid, sf, Vector3(0.0, y, 0.78), Vector3(1.0, 0.11, 0.24), dark, grain)
	for x: float in [-0.47, -0.15, 0.15, 0.47]:
		b.box(b.mid, sf, Vector3(x, -0.28, 0.78), Vector3(0.08, 0.56, 0.2), dark, grain)
	for x: float in [-0.31, 0.31]:
		b.cyl(b.near, sf, Vector3(x, -0.3, 0.78), 0.15, 0.6, ROPE, rope)
		b.cyl(b.near, sf, Vector3(x, 0.39, 0.78), 0.22, 0.04, IRON, iron)
		b.cyl(b.near, sf, Vector3(x, -0.43, 0.78), 0.22, 0.04, IRON, iron)
		b.box(b.near, sf, Vector3(x, 0.43, 0.78), Vector3(0.3, 0.03, 0.04), IRON, iron, 0.4 * signf(x))
		# The arm, drawn back, and the string to the claw.
		b.beam(b.mid, sf * Vector3(x, 0.0, 0.72), sf * Vector3(x * 2.6, 0.0, 0.28), sf.basis.y, 0.08, 0.07, dark, grain)
		b.rod(b.near, sf * Vector3(x * 2.6, 0.0, 0.28), sf * Vector3(0.0, 0.08, -0.56), 0.015, ROPE, rope)
	b.box(b.near, sf, Vector3(0.0, 0.0, -0.62), Vector3(0.14, 0.12, 0.16), IRON, iron)
	b.box(b.near, sf, Vector3(0.0, -0.2, -0.75), Vector3(0.04, 0.12, 0.32), IRON, iron)
	_bolt(b, b.near, sf * Vector3(0.0, 0.12, -0.5), sf.basis.z, 1.2)
	# The winch at the back: cheeks, a drum, two cranks, its rope to the claw.
	for x: float in [-0.14, 0.14]:
		b.box(b.near, sf, Vector3(x, -0.08, -1.3), Vector3(0.04, 0.26, 0.2), dark, grain)
	b.rod(b.near, sf * Vector3(-0.22, 0.05, -1.3), sf * Vector3(0.22, 0.05, -1.3), 0.11, wood, grain)
	for x: float in [-0.22, 0.22]:
		b.beam(b.near, sf * Vector3(x, 0.05, -1.3), sf * Vector3(x, 0.24, -1.24), sf.basis.x, 0.03, 0.03, IRON, iron)
		b.rod(b.near, sf * Vector3(x, 0.24, -1.24), sf * Vector3(x * 1.6, 0.24, -1.24), 0.03, wood, grain)
	b.rod(b.near, sf * Vector3(0.0, 0.08, -1.3), sf * Vector3(0.0, 0.06, -0.68), 0.02, ROPE, rope)


## A bolt from its tail `tail` along `dir`, `length` long: a shaft, an iron
## head, two vanes.
static func _bolt(b: Build, p: Pile, tail: Vector3, dir: Vector3, length: float) -> void:
	var d := dir.normalized()
	var head := tail + d * (length - 0.15)
	b.rod(p, tail, head, 0.035, b.shade(SAWN * 1.1, 0.08), fin(TIMBER_S))
	b.cone(p, head, head + d * 0.17, 0.055, IRON, fin(IRON_S))
	var side := (Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT).cross(d).normalized()
	var up := d.cross(side)
	b.beam(p, tail + d * 0.02, tail + d * 0.2, up, 0.08, 0.006, Color(0.62, 0.58, 0.5), fin(PLAIN))
	b.beam(p, tail + d * 0.02, tail + d * 0.2, side, 0.08, 0.006, Color(0.62, 0.58, 0.5), fin(PLAIN))


## A rack of bolts in `at`, 1.1 m long along X: four posts, cross bars
## along Z at each shelf, `per` bolts lying side by side on each of `rows`.
static func bolt_rack(b: Build, at: Transform3D, rows := 3, per := 6) -> void:
	var wood := b.shade(TIMBER, 0.06)
	var grain := fin(TIMBER_S)
	for x: float in [-0.35, 0.35]:
		b.box(b.mid, at, Vector3(x, 0.0, 0.0), Vector3(0.1, 0.08, 0.5), wood, grain)
		for z: float in [-0.18, 0.18]:
			b.box(b.mid, at, Vector3(x, 0.0, z), Vector3(0.07, 0.95, 0.07), wood, grain)
		for r in rows:
			b.box(b.near, at, Vector3(x, 0.26 + r * 0.28, 0.0), Vector3(0.05, 0.05, 0.43), wood, grain)
	for r in rows:
		for i in per:
			var z := (i - (per - 1) * 0.5) * 0.055
			var y := 0.33 + r * 0.28
			_bolt(b, b.near, at * Vector3(-0.56 + b.rng.randf_range(0.0, 0.05), y, z), at.basis.x, 1.1)
	b.solid(at, Vector3.ZERO, Vector3(1.2, 0.95, 0.45))


# --- Wall-top: hoardings and gear --------------------------------------------

## A plain stone wall with a battlement, `length` along X, `height` to the
## wall-walk, `thick` through, its outer face on the frame's origin facing
## +Z. A stand-in for the previews; the map has its own walls.
static func battlement(b: Build, at: Transform3D, length: float, height: float, thick: float) -> void:
	var stone := fin(STONE_S, 0.5)
	b.box(b.mid, at, Vector3(0.0, 0.0, -thick * 0.5), Vector3(length, height, thick), WALL, stone)
	b.box(b.mid, at, Vector3(0.0, height, -0.3), Vector3(length, 0.9, 0.6), WALL, stone)
	var n := int(length / 2.0)
	for i in n:
		b.box(b.mid, at, Vector3(-length * 0.5 + 1.0 + i * 2.0, height + 0.9, -0.3), Vector3(1.2, 0.9, 0.6), WALL, stone)
	b.box(b.mid, at, Vector3(0.0, height, -thick + 0.2), Vector3(length, 0.5, 0.4), WALL, stone)
	b.solid(at, Vector3(0.0, 0.0, -thick * 0.5), Vector3(length, height + 1.8, thick))


## A hoarding of `bays` 2 m bays in `at`: the frame's origin on the wall's
## outer face at the wall-walk's level, X along the wall, +Z out. Putlogs
## through the wall carry a floor with holes along its outer edge and a
## boarded front with a loop in every bay; struts from the wall face below;
## a shingled roof from posts on the wall-walk behind the parapet.
static func hoarding(b: Build, at: Transform3D, bays: int) -> void:
	var wood := b.shade(TIMBER, 0.06)
	var sawn := b.shade(SAWN * 0.82, 0.06)
	var grain := fin(TIMBER_S)
	var boards := fin(BOARDS, 0.21)
	var length := bays * 2.0
	var x0 := -length * 0.5
	for i in bays + 1:
		var x := x0 + i * 2.0
		b.box(b.mid, at, Vector3(x, -0.55, 0.72), Vector3(0.2, 0.25, 2.25), wood, grain)
		var strut_a := at * Vector3(x, -1.95, 0.04)
		var strut_b := at * Vector3(x, -0.6, 1.55)
		b.beam(b.mid, strut_a, strut_b, at.basis.x, 0.16, 0.16, wood, grain)
		b.solid_beam(strut_a, strut_b, 0.2)
		b.box(b.near, at, Vector3(x, -2.1, 0.04), Vector3(0.24, 0.24, 0.08), b.shade(STONE), fin(STONE_S))
		b.box(b.mid, at, Vector3(x, -0.3, 1.62), Vector3(0.16, 2.55, 0.16), wood, grain)
		b.box(b.mid, at, Vector3(x, 0.0, -0.95), Vector3(0.16, 2.85, 0.16), wood, grain)
		# A rafter from the plate to the front, under the roof.
		b.beam(b.near, at * Vector3(x, 2.88, -0.95), at * Vector3(x, 2.2, 1.7), at.basis.x, 0.12, 0.12, wood, grain)
	# The floor: boards on the putlogs, and along the outer edge boards only
	# by the putlogs, holes between to drop stones through.
	b.box(b.mid, at, Vector3(0.0, -0.3, 0.57), Vector3(length, 0.06, 1.14), sawn, boards)
	for i in bays:
		var xb := x0 + i * 2.0
		for part: Vector2 in [Vector2(0.0, 0.7), Vector2(1.3, 2.0)]:
			b.box(b.mid, at, Vector3(xb + (part.x + part.y) * 0.5, -0.3, 1.36), Vector3(part.y - part.x, 0.06, 0.44), sawn, boards)
		# The front: boards outside the posts, a loop in the middle.
		var mx := xb + 1.0
		b.box(b.mid, at, Vector3(xb + 0.4625, -0.3, 1.72), Vector3(0.925, 2.5, 0.05), sawn, boards)
		b.box(b.mid, at, Vector3(mx + 0.5375, -0.3, 1.72), Vector3(0.925, 2.5, 0.05), sawn, boards)
		b.box(b.mid, at, Vector3(mx, -0.3, 1.72), Vector3(0.15, 1.0, 0.05), sawn, boards)
		b.box(b.mid, at, Vector3(mx, 1.6, 1.72), Vector3(0.15, 0.6, 0.05), sawn, boards)
	# Rails: sill and plate along the front, the plate on the inner posts.
	b.box(b.mid, at, Vector3(0.0, -0.42, 1.62), Vector3(length + 0.2, 0.14, 0.18), wood, grain)
	b.box(b.mid, at, Vector3(0.0, 2.08, 1.62), Vector3(length + 0.2, 0.16, 0.18), wood, grain)
	b.box(b.mid, at, Vector3(0.0, 2.8, -0.95), Vector3(length + 0.2, 0.18, 0.2), wood, grain)
	# Side walls at the ends.
	for s: float in [-1.0, 1.0]:
		b.box(b.mid, at, Vector3(s * (length * 0.5 + 0.06), -0.3, 0.85), Vector3(0.05, 2.5, 1.7), sawn, boards)
	# The roof, shingled, from over the plate down past the front.
	b.beam(b.mid, at * Vector3(0.0, 3.05, -1.2), at * Vector3(0.0, 2.18, 1.98), at.basis.x, length + 0.5, 0.07, b.shade(SHINGLE, 0.06), fin(SHINGLES, 11.0))
	b.solid(at, Vector3(0.0, -0.7, 0.95), Vector3(length + 0.3, 3.9, 2.1))
	b.solid(at, Vector3(0.0, 2.7, -0.4), Vector3(length + 0.5, 0.45, 1.2))


## A store of balls for the engines on a wall-walk, in `at`: a bin of
## boards, balls 0.4 m across heaped in it and two beside it.
static func ball_store(b: Build, at: Transform3D) -> void:
	var sawn := b.shade(SAWN * 0.8)
	var boards := fin(BOARDS, 0.2)
	b.box(b.mid, at, Vector3.ZERO, Vector3(1.4, 0.08, 0.6), sawn, boards)
	for z: float in [-0.28, 0.28]:
		b.box(b.mid, at, Vector3(0.0, 0.0, z), Vector3(1.4, 0.45, 0.05), sawn, boards)
	for x: float in [-0.68, 0.68]:
		b.box(b.mid, at, Vector3(x, 0.0, 0.0), Vector3(0.05, 0.45, 0.6), sawn, boards)
	for i in 3:
		b.ball(b.mid, at, Vector3(-0.45 + i * 0.45, 0.28, 0.0), Vector3.ONE * 0.4, b.shade(STONE), fin(STONE_S))
	for x: float in [-0.225, 0.225]:
		b.ball(b.near, at, Vector3(x, 0.6, 0.0), Vector3.ONE * 0.4, b.shade(STONE), fin(STONE_S))
	b.ball(b.near, at, Vector3(0.95, 0.2, 0.1), Vector3.ONE * 0.4, b.shade(STONE), fin(STONE_S))
	b.solid(at, Vector3.ZERO, Vector3(1.45, 0.8, 0.65))


## A store of bolts in `at`: an open chest, its lid leaning back, bundles
## of bolts tied with rope on it.
static func bolt_store(b: Build, at: Transform3D) -> void:
	var wood := b.shade(OAK * 1.2)
	var boards := fin(BOARDS, 0.2)
	b.box(b.mid, at, Vector3.ZERO, Vector3(1.25, 0.5, 0.5), wood, boards)
	b.box(b.near, at, Vector3(0.0, 0.12, 0.26), Vector3(1.29, 0.05, 0.02), IRON, fin(IRON_S))
	b.beam(b.near, at * Vector3(0.0, 0.52, -0.27), at * Vector3(0.0, 0.98, -0.42), at.basis.x, 1.25, 0.04, wood, boards)
	for i in 3:
		var z := -0.13 + i * 0.13
		var tail := at * Vector3(-0.58, 0.58, z)
		var d := at.basis.x
		b.rod(b.near, tail, tail + d * 0.95, 0.15, b.shade(SAWN * 1.1), fin(TIMBER_S))
		b.cone(b.near, tail + d * 0.95, tail + d * 1.12, 0.15, IRON, fin(IRON_S))
		for t: float in [0.25, 0.7]:
			b.rod(b.near, tail + d * (t - 0.02), tail + d * (t + 0.02), 0.16, ROPE, fin(ROPE_S))
	b.solid(at, Vector3.ZERO, Vector3(1.3, 0.75, 0.6))


## A pitch cauldron in `at`: a tripod of poles lashed at the top, a chain,
## the cauldron with its black pitch, under it a cold fire ring, and a
## long-handled pourer leaning on a leg.
static func cauldron(b: Build, at: Transform3D) -> void:
	var wood := b.shade(TIMBER, 0.08)
	var iron := fin(IRON_S)
	var apex := Vector3(0.0, 1.8, 0.0)
	for k in 3:
		var a := k * TAU / 3.0 + 0.3
		var foot := Vector3(sin(a) * 0.85, 0.0, cos(a) * 0.85)
		b.rod(b.mid, at * foot, at * (apex + (apex - foot).normalized() * 0.12), 0.08, wood, fin(TIMBER_S))
	b.cyl(b.near, at, Vector3(0.0, 1.66, 0.0), 0.17, 0.16, ROPE, fin(ROPE_S))
	b.rod(b.near, at * Vector3(0.0, 1.7, 0.0), at * Vector3(0.0, 1.05, 0.0), 0.025, IRON, iron)
	for x: float in [-0.33, 0.33]:
		b.rod(b.near, at * Vector3(0.0, 1.05, 0.0), at * Vector3(x, 0.83, 0.0), 0.02, IRON, iron)
	b.ball(b.mid, at, Vector3(0.0, 0.62, 0.0), Vector3(0.62, 0.42, 0.62), IRON, iron)
	b.cyl(b.mid, at, Vector3(0.0, 0.62, 0.0), 0.62, 0.22, IRON, iron)
	b.cyl(b.near, at, Vector3(0.0, 0.84, 0.0), 0.56, 0.015, PITCH, fin(PITCH_S))
	for k in 7:
		var a := k * TAU / 7.0
		b.ball(b.near, at, Vector3(sin(a) * 0.4, 0.07, cos(a) * 0.4), Vector3(0.22, 0.16, 0.2), b.shade(STONE * 0.7), fin(STONE_S))
	b.cyl(b.near, at, Vector3.ZERO, 0.62, 0.02, Color(0.2, 0.19, 0.18), fin(PLAIN))
	for a: float in [0.4, 2.0]:
		var d := Vector3(sin(a), 0.0, cos(a)) * 0.38
		b.rod(b.near, at * (Vector3(0.0, 0.1, 0.0) - d), at * (Vector3(0.0, 0.1, 0.0) + d), 0.09, CHAR, fin(TIMBER_S))
	b.rod(b.near, at * Vector3(0.62, 0.08, 0.4), at * Vector3(0.25, 1.35, 0.2), 0.035, b.shade(SAWN), fin(TIMBER_S))
	b.cyl(b.near, at, Vector3(0.64, 0.0, 0.42), 0.14, 0.1, IRON, iron)
	b.solid(at, Vector3.ZERO, Vector3(1.6, 1.9, 1.6))


## An alarm bell in `at`: two posts on feet with braces, a beam, a bronze
## bell on a yoke with its rope, and a horn hanging on a peg.
static func alarm_bell(b: Build, at: Transform3D) -> void:
	var wood := b.shade(TIMBER, 0.06)
	var grain := fin(TIMBER_S)
	var bronze := fin(BRONZE_S)
	for x: float in [-0.6, 0.6]:
		b.box(b.mid, at, Vector3(x, 0.0, 0.0), Vector3(0.16, 2.6, 0.16), wood, grain)
		b.box(b.mid, at, Vector3(x, 0.0, 0.0), Vector3(0.18, 0.16, 1.2), wood, grain)
		for s: float in [-1.0, 1.0]:
			b.beam(b.near, at * Vector3(x, 0.16, s * 0.5), at * Vector3(x, 0.9, s * 0.08), at.basis.x, 0.08, 0.08, wood, grain)
	b.box(b.mid, at, Vector3(0.0, 2.5, 0.0), Vector3(1.5, 0.18, 0.2), wood, grain)
	b.box(b.near, at, Vector3(0.0, 2.34, 0.0), Vector3(0.26, 0.16, 0.14), wood, grain)
	b.cyl(b.mid, at, Vector3(0.0, 2.2, 0.0), 0.24, 0.14, BRONZE, bronze)
	b.cone(b.mid, at * Vector3(0.0, 1.72, 0.0), at * Vector3(0.0, 2.42, 0.0), 0.56, BRONZE, bronze)
	b.cyl(b.mid, at, Vector3(0.0, 1.68, 0.0), 0.6, 0.06, BRONZE, bronze)
	b.rod(b.near, at * Vector3(0.0, 1.7, 0.0), at * Vector3(0.04, 0.9, 0.03), 0.025, ROPE, fin(ROPE_S, 0.0, 0.0, 0.8))
	b.box(b.near, at, Vector3(0.6, 1.55, 0.12), Vector3(0.03, 0.03, 0.12), wood, grain)
	b.cone(b.near, at * Vector3(0.66, 1.3, 0.2), at * Vector3(0.55, 1.62, 0.2), 0.12, HORN, fin(PLAIN))
	b.rod(b.near, at * Vector3(0.6, 1.55, 0.17), at * Vector3(0.64, 1.36, 0.2), 0.015, HIDE, fin(HIDE_S))
	b.solid(at, Vector3.ZERO, Vector3(1.55, 2.7, 1.2))


## A watchman's shelter in `at`, open towards +Z: four posts, board walls
## on three sides, a shingled pent roof, a bench inside. No brazier.
static func shelter(b: Build, at: Transform3D) -> void:
	var wood := b.shade(TIMBER, 0.06)
	var sawn := b.shade(SAWN * 0.75, 0.06)
	var grain := fin(TIMBER_S)
	var boards := fin(BOARDS, 0.2)
	for x: float in [-0.75, 0.75]:
		b.box(b.mid, at, Vector3(x, 0.0, 0.7), Vector3(0.12, 2.3, 0.12), wood, grain)
		b.box(b.mid, at, Vector3(x, 0.0, -0.7), Vector3(0.12, 1.95, 0.12), wood, grain)
		b.box(b.mid, at, Vector3(x * 1.03, 0.0, 0.0), Vector3(0.05, 1.95, 1.4), sawn, boards)
		b.beam(b.near, at * Vector3(x, 1.95, -0.7), at * Vector3(x, 2.3, 0.7), at.basis.z, 0.1, 0.1, wood, grain)
	b.box(b.mid, at, Vector3(0.0, 0.0, -0.73), Vector3(1.5, 1.95, 0.05), sawn, boards)
	b.box(b.mid, at, Vector3(0.0, 2.3, 0.7), Vector3(1.62, 0.12, 0.12), wood, grain)
	b.box(b.mid, at, Vector3(0.0, 1.95, -0.7), Vector3(1.62, 0.12, 0.12), wood, grain)
	b.beam(b.mid, at * Vector3(0.0, 2.5, 0.98), at * Vector3(0.0, 2.1, -0.98), at.basis.x, 1.95, 0.06, b.shade(SHINGLE), fin(SHINGLES, 8.0))
	b.box(b.mid, at, Vector3(0.0, 0.42, -0.5), Vector3(1.4, 0.05, 0.32), sawn, boards)
	for x: float in [-0.6, 0.6]:
		b.box(b.near, at, Vector3(x, 0.0, -0.5), Vector3(0.05, 0.42, 0.28), wood, grain)
	b.solid(at, Vector3.ZERO, Vector3(1.7, 2.5, 1.6))


## Fire buckets in `at`: a rail on two posts, `count` leather buckets
## hanging from pegs on it by their rope bails.
static func fire_buckets(b: Build, at: Transform3D, count := 6) -> void:
	var wood := b.shade(TIMBER, 0.06)
	var grain := fin(TIMBER_S)
	var span := count * 0.36 + 0.3
	for s: float in [-0.5, 0.5]:
		b.box(b.mid, at, Vector3(s * span, 0.0, 0.0), Vector3(0.1, 1.55, 0.1), wood, grain)
	b.box(b.mid, at, Vector3(0.0, 1.42, 0.0), Vector3(span + 0.1, 0.1, 0.08), wood, grain)
	for i in count:
		var x := -span * 0.5 + 0.33 + i * 0.36
		b.box(b.near, at, Vector3(x, 1.43, 0.07), Vector3(0.025, 0.025, 0.1), wood, grain)
		b.cyl(b.mid, at, Vector3(x, 0.97, 0.15), 0.26, 0.31, b.shade(HIDE * 0.7, 0.15), fin(HIDE_S))
		for sx: float in [-0.12, 0.12]:
			b.rod(b.near, at * Vector3(x + sx, 1.27, 0.15), at * Vector3(x, 1.44, 0.11), 0.012, ROPE, fin(ROPE_S))
	b.solid(at, Vector3.ZERO, Vector3(span + 0.2, 1.55, 0.4))


## `count` water barrels in a row along X in `at`, open, a ladle across
## each, half a lid on one.
static func water_barrels(b: Build, at: Transform3D, count := 2) -> void:
	for i in count:
		var p := Vector3((i - (count - 1) * 0.5) * 0.74, 0.0, b.rng.randf_range(-0.06, 0.06))
		b.cyl(b.mid, at, p, 0.62, 0.9, b.shade(OAK * 1.3, 0.1), fin(BARREL))
		b.cyl(b.near, at, p + Vector3(0.0, 0.9, 0.0), 0.54, 0.012, WATER, fin(WATER_S))
		if i == 0:
			b.box(b.near, at, p + Vector3(0.0, 0.9, -0.14), Vector3(0.6, 0.03, 0.3), b.shade(SAWN * 0.8), fin(BOARDS, 0.15))
		var a := b.rng.randf_range(-0.5, 0.5)
		var d := Vector3(cos(a), 0.0, sin(a))
		b.rod(b.near, at * (p + Vector3(0.0, 0.93, 0.08) - d * 0.12), at * (p + Vector3(0.0, 0.95, 0.08) + d * 0.5), 0.03, b.shade(SAWN), fin(TIMBER_S))
		b.cyl(b.near, at, p + Vector3(0.0, 0.89, 0.08) - d * 0.17, 0.13, 0.07, b.shade(SAWN * 0.8), fin(TIMBER_S))
		b.solid(at, p, Vector3(0.66, 0.92, 0.66))


# --- Field: mantlets, pavises, belfry, ram, obstacles -------------------------

## A mantlet in `at`, its face towards +Z: a wall of boards 2 x 2.2 m
## leaning back, a sight slit, battens behind, a wheel each side and a prop
## to a tail wheel behind.
static func mantlet(b: Build, at: Transform3D) -> void:
	var wood := b.shade(TIMBER, 0.06)
	var sawn := b.shade(SAWN * 0.78, 0.08)
	var grain := fin(TIMBER_S)
	var boards := fin(BOARDS, 0.23)
	var pf := at * Transform3D(Basis(Vector3.RIGHT, -0.16), Vector3(0.0, 0.25, 0.0))
	b.box(b.mid, pf, Vector3(-0.54, 0.0, 0.0), Vector3(0.92, 2.2, 0.08), sawn, boards)
	b.box(b.mid, pf, Vector3(0.54, 0.0, 0.0), Vector3(0.92, 2.2, 0.08), sawn, boards)
	b.box(b.mid, pf, Vector3(0.0, 0.0, 0.0), Vector3(0.16, 1.45, 0.08), sawn, boards)
	b.box(b.mid, pf, Vector3(0.0, 1.62, 0.0), Vector3(0.16, 0.58, 0.08), sawn, boards)
	for y: float in [0.2, 1.85]:
		b.box(b.mid, pf, Vector3(0.0, y, -0.08), Vector3(2.0, 0.13, 0.07), wood, grain)
	b.beam(b.near, pf * Vector3(-0.9, 0.3, -0.08), pf * Vector3(0.9, 1.9, -0.08), pf.basis.z, 0.11, 0.06, wood, grain)
	for x: float in [-1.0, 1.0]:
		b.box(b.mid, pf, Vector3(x, -0.05, -0.02), Vector3(0.1, 2.3, 0.12), wood, grain)
	# Wheels on an axle at the foot.
	b.rod(b.near, at * Vector3(-1.2, 0.3, 0.02), at * Vector3(1.2, 0.3, 0.02), 0.07, wood, grain)
	for x: float in [-1.13, 1.13]:
		b.rod(b.mid, at * Vector3(x - 0.05, 0.3, 0.02), at * Vector3(x + 0.05, 0.3, 0.02), 0.6, b.shade(SAWN * 0.7), fin(BOARDS, 0.15))
		b.rod(b.near, at * Vector3(x - 0.08, 0.3, 0.02), at * Vector3(x + 0.08, 0.3, 0.02), 0.14, IRON, fin(IRON_S))
	var prop_top := pf * Vector3(0.0, 1.4, -0.1)
	var tail := at * Vector3(0.0, 0.22, -1.5)
	b.beam(b.mid, prop_top, tail, at.basis.x, 0.1, 0.1, wood, grain)
	for x: float in [-0.08, 0.08]:
		b.box(b.near, at, Vector3(x, 0.15, -1.52), Vector3(0.03, 0.2, 0.12), IRON, fin(IRON_S))
	b.rod(b.near, at * Vector3(-0.05, 0.2, -1.55), at * Vector3(0.05, 0.2, -1.55), 0.4, b.shade(SAWN * 0.7), fin(BOARDS, 0.15))
	b.solid(at, Vector3(0.0, 0.0, -0.15), Vector3(2.4, 2.45, 0.6))


## A pavise in `at`, its face towards +Z: a painted standing shield with a
## ridge down its middle and a prop behind. `pattern` > 0: that many
## stripes; < 0: slanting bands.
static func pavise(b: Build, at: Transform3D, paint: Color, pattern: float) -> void:
	var pf := at * Transform3D(Basis(Vector3.RIGHT, -0.12), Vector3.ZERO)
	b.box(b.mid, pf, Vector3.ZERO, Vector3(0.62, 1.25, 0.05), paint, fin(PAINT, pattern))
	b.box(b.near, pf, Vector3(0.0, 0.05, 0.035), Vector3(0.13, 1.15, 0.04), paint * 0.75, fin(PAINT))
	b.beam(b.near, pf * Vector3(0.0, 0.9, -0.03), at * Vector3(0.0, 0.0, -0.6), at.basis.x, 0.04, 0.04, b.shade(TIMBER), fin(TIMBER_S))
	b.solid(at, Vector3(0.0, 0.0, -0.2), Vector3(0.7, 1.3, 0.5))


## A siege tower (belfry) in `at`, 4 x 4 x 14 m, its front towards +Z:
## on a chassis with four wheels, four storeys, the front hung with hides,
## board sides with loops, the back open with braces and ladders, the
## drawbridge raised in front of the top storey, a boarded parapet on top.
static func siege_tower(b: Build, at: Transform3D) -> void:
	var wood := b.shade(TIMBER, 0.05)
	var dark := wood * 0.82
	var sawn := b.shade(SAWN * 0.75, 0.05)
	var hide := b.shade(HIDE, 0.06)
	var grain := fin(TIMBER_S)
	var boards := fin(BOARDS, 0.24)
	var iron := fin(IRON_S)
	# Chassis and wheels.
	for x: float in [-1.75, 1.75]:
		b.box(b.mid, at, Vector3(x, 0.55, 0.0), Vector3(0.4, 0.45, 5.0), dark, grain)
	for z: float in [-1.9, 0.0, 1.9]:
		b.box(b.mid, at, Vector3(0.0, 1.0, z), Vector3(4.2, 0.25, 0.3), dark, grain)
	for z: float in [-1.6, 1.6]:
		b.rod(b.mid, at * Vector3(-2.42, 0.65, z), at * Vector3(2.42, 0.65, z), 0.2, dark, grain)
		for x: float in [-2.15, 2.15]:
			b.rod(b.mid, at * Vector3(x - 0.12, 0.65, z), at * Vector3(x + 0.12, 0.65, z), 1.3, b.shade(SAWN * 0.65), fin(BOARDS, 0.2))
			b.rod(b.near, at * Vector3(x - 0.18, 0.65, z), at * Vector3(x + 0.18, 0.65, z), 0.34, IRON, iron)
	# Corner posts, floors and girts round each.
	for x: float in [-1.8, 1.8]:
		for z: float in [-1.8, 1.8]:
			b.box(b.mid, at, Vector3(x, 1.0, z), Vector3(0.3, 13.0, 0.3), wood, grain)
	var floors: Array[float] = [1.25, 4.45, 7.65, 10.85, 13.0]
	for y in floors:
		b.box(b.mid, at, Vector3(0.0, y - 0.1, 0.0), Vector3(3.62, 0.1, 3.62), sawn, boards)
		for s: float in [-1.0, 1.0]:
			b.box(b.mid, at, Vector3(0.0, y - 0.28, s * 1.8), Vector3(3.9, 0.26, 0.22), wood, grain)
			b.box(b.mid, at, Vector3(s * 1.8, y - 0.28, 0.0), Vector3(0.22, 0.26, 3.9), wood, grain)
	# The front: hides over boards up to the top storey; boards beside the
	# drawbridge, which stands raised on its hinge, hides on its face too,
	# chains from its top to a beam on the posts.
	b.box(b.mid, at, Vector3(0.0, 1.0, 1.97), Vector3(3.96, 9.85, 0.06), hide, fin(HIDE_S))
	for k in 4:
		b.box(b.near, at, Vector3(0.0, 2.6 + k * 2.4, 2.02), Vector3(3.96, 0.08, 0.05), dark, grain)
	for s: float in [-1.0, 1.0]:
		b.box(b.mid, at, Vector3(s * 1.74, 10.85, 1.97), Vector3(0.46, 2.15, 0.06), sawn, boards)
	b.box(b.mid, at, Vector3(0.0, 10.85, 2.08), Vector3(3.0, 3.1, 0.12), sawn, boards)
	b.box(b.mid, at, Vector3(0.0, 10.95, 2.16), Vector3(2.9, 2.9, 0.04), hide * 0.92, fin(HIDE_S))
	b.rod(b.near, at * Vector3(-1.5, 10.9, 2.04), at * Vector3(1.5, 10.9, 2.04), 0.12, IRON, iron)
	b.box(b.mid, at, Vector3(0.0, 14.0, 1.8), Vector3(3.9, 0.2, 0.24), wood, grain)
	for s: float in [-1.0, 1.0]:
		b.rod(b.near, at * Vector3(s * 1.35, 13.9, 2.12), at * Vector3(s * 1.35, 14.05, 1.92), 0.04, IRON, iron)
		b.rod(b.near, at * Vector3(s * 1.35, 14.05, 1.7), at * Vector3(s * 0.4, 11.9, 0.6), 0.03, IRON, iron)
	# Sides: boards with loops in the upper storeys.
	for s: float in [-1.0, 1.0]:
		b.box(b.mid, at, Vector3(s * 1.97, 1.25, 0.0), Vector3(0.06, 11.75, 3.96), sawn, boards)
		for y: float in [5.4, 8.6, 11.6]:
			for z: float in [-0.8, 0.8]:
				b.box(b.near, at, Vector3(s * 2.0, y, z), Vector3(0.02, 0.75, 0.12), CHAR, fin(PLAIN))
	# The back: open, braced across every storey, ladders inside.
	for i in floors.size() - 1:
		var y0 := floors[i]
		var y1 := floors[i + 1]
		b.beam(b.mid, at * Vector3(-1.65, y0 + 0.05, -1.86), at * Vector3(1.65, y1 - 0.35, -1.86), at.basis.z, 0.14, 0.12, wood, grain)
		b.beam(b.mid, at * Vector3(1.65, y0 + 0.05, -1.9), at * Vector3(-1.65, y1 - 0.35, -1.9), at.basis.z, 0.14, 0.12, wood, grain)
		var lx := 0.9 if i % 2 == 0 else -0.9
		var foot := Vector3(lx, y0, -0.6)
		var head := Vector3(lx, y1 + 0.6, -1.5)
		for rx: float in [-0.25, 0.25]:
			b.beam(b.near, at * (foot + Vector3(rx, 0.0, 0.0)), at * (head + Vector3(rx, 0.0, 0.0)), at.basis.x, 0.07, 0.09, wood, grain)
		var steps := int((head.y - foot.y) / 0.32)
		for k in range(1, steps):
			var p := foot.lerp(head, float(k) / steps)
			b.rod(b.near, at * (p - Vector3(0.25, 0.0, 0.0)), at * (p + Vector3(0.25, 0.0, 0.0)), 0.04, wood, grain)
	# The parapet round the top: board panels with gaps between.
	for s: float in [-1.0, 1.0]:
		for o: float in [-1.35, 0.0, 1.35]:
			b.box(b.mid, at, Vector3(o, 13.0, s * 1.94), Vector3(0.9, 1.0, 0.06), sawn, boards)
			b.box(b.mid, at, Vector3(s * 1.94, 13.0, o), Vector3(0.06, 1.0, 0.9), sawn, boards)
	b.solid(at, Vector3.ZERO, Vector3(4.7, 14.2, 4.5))
	# The far form.
	b.box(b.far, at, Vector3(0.0, 0.0, 0.0), Vector3(4.6, 1.25, 4.6), TIMBER * 0.8, fin(PLAIN))
	b.box(b.far, at, Vector3(0.0, 1.25, 0.0), Vector3(4.0, 12.75, 4.0), SAWN * 0.7, fin(PLAIN))
	b.box(b.far, at, Vector3(0.0, 1.25, 0.08), Vector3(4.0, 9.6, 4.0), HIDE, fin(PLAIN))
	b.box(b.far, at, Vector3(0.0, 10.85, 2.1), Vector3(3.0, 3.1, 0.2), SAWN * 0.7, fin(PLAIN))


## A battering ram in `at`, its head towards +Z: a penthouse on four wheels,
## a pitched roof hung with hides, the ram hanging on ropes from its tie
## beams, its iron head out in front.
static func ram(b: Build, at: Transform3D) -> void:
	var wood := b.shade(TIMBER, 0.06)
	var dark := wood * 0.82
	var grain := fin(TIMBER_S)
	var iron := fin(IRON_S)
	var hide := b.shade(HIDE * 0.9, 0.08)
	for x: float in [-1.2, 1.2]:
		b.box(b.mid, at, Vector3(x, 0.5, 0.0), Vector3(0.26, 0.3, 6.2), dark, grain)
	for z: float in [-2.1, 2.1]:
		b.rod(b.mid, at * Vector3(-1.66, 0.45, z), at * Vector3(1.66, 0.45, z), 0.15, dark, grain)
		for x: float in [-1.47, 1.47]:
			b.rod(b.mid, at * Vector3(x - 0.1, 0.45, z), at * Vector3(x + 0.1, 0.45, z), 0.9, b.shade(SAWN * 0.65), fin(BOARDS, 0.2))
			b.rod(b.near, at * Vector3(x - 0.14, 0.45, z), at * Vector3(x + 0.14, 0.45, z), 0.26, IRON, iron)
	var bays: Array[float] = [-2.8, -0.95, 0.95, 2.8]
	for z in bays:
		for x: float in [-1.2, 1.2]:
			b.box(b.mid, at, Vector3(x, 0.8, z), Vector3(0.16, 1.4, 0.16), wood, grain)
		b.box(b.mid, at, Vector3(0.0, 2.2, z), Vector3(2.56, 0.16, 0.16), wood, grain)
		b.box(b.near, at, Vector3(0.0, 2.36, z), Vector3(0.12, 0.95, 0.12), wood, grain)
	for x: float in [-1.2, 1.2]:
		b.box(b.mid, at, Vector3(x, 2.2, 0.0), Vector3(0.18, 0.18, 6.0), wood, grain)
	b.box(b.mid, at, Vector3(0.0, 3.22, 0.0), Vector3(0.18, 0.18, 6.4), wood, grain)
	for s: float in [-1.0, 1.0]:
		b.beam(b.mid, at * Vector3(0.0, 3.47, 0.0), at * Vector3(s * 1.6, 2.06, 0.0), at.basis.z, 6.7, 0.07, hide, fin(HIDE_S))
	b.box(b.near, at, Vector3(0.0, 3.43, 0.0), Vector3(0.32, 0.08, 6.75), hide * 0.85, fin(HIDE_S))
	# The ram: a log with iron bands and an iron head, on V-hung ropes.
	b.rod(b.mid, at * Vector3(0.0, 1.35, -3.1), at * Vector3(0.0, 1.35, 3.4), 0.4, b.shade(OAK, 0.06), grain)
	for z: float in [-2.5, -1.0, 0.5, 2.0]:
		b.rod(b.near, at * Vector3(0.0, 1.35, z - 0.03), at * Vector3(0.0, 1.35, z + 0.03), 0.43, IRON, iron)
	b.rod(b.mid, at * Vector3(0.0, 1.35, 3.35), at * Vector3(0.0, 1.35, 3.75), 0.46, IRON, iron)
	b.cone(b.mid, at * Vector3(0.0, 1.35, 3.75), at * Vector3(0.0, 1.35, 3.98), 0.46, IRON, iron)
	for z: float in [-0.95, 0.95]:
		for x: float in [-1.05, 1.05]:
			b.rod(b.near, at * Vector3(x, 2.15, z), at * Vector3(x * 0.15, 1.5, z), 0.04, ROPE, fin(ROPE_S))
	b.solid(at, Vector3(0.0, 0.0, 0.0), Vector3(3.3, 3.5, 6.8))
	b.solid(at, Vector3(0.0, 1.1, 3.7), Vector3(0.5, 0.5, 0.6))


## A cheval-de-frise in `at`, `length` along X: a log on stakes crossed
## through it, pointed at both ends.
static func cheval_de_frise(b: Build, at: Transform3D, length := 4.0) -> void:
	var grain := fin(TIMBER_S)
	var y := 0.78
	b.rod(b.mid, at * Vector3(-length * 0.5, y, 0.0), at * Vector3(length * 0.5, y, 0.0), 0.3, b.shade(TIMBER), grain)
	var n := int(length / 0.45)
	for i in n + 1:
		var x := -length * 0.5 + 0.2 + i * (length - 0.4) / n
		var s := 1.0 if i % 2 == 0 else -1.0
		var dir := at.basis * Vector3(0.0, 0.7071, s * 0.7071)
		var c := at * Vector3(x, y, 0.0)
		var col := b.shade(SAWN * 0.85, 0.12)
		b.rod(b.mid, c - dir * 0.85, c + dir * 0.85, 0.09, col, grain)
		b.cone(b.mid, c + dir * 0.85, c + dir * 1.12, 0.09, col * 1.15, grain)
		b.cone(b.mid, c - dir * 0.85, c - dir * 1.12, 0.09, col * 1.15, grain)
	b.solid(at, Vector3.ZERO, Vector3(length, 1.6, 1.6))


## Rows of sharpened stakes in `at`, `length` along X, leaning out towards
## +Z from a low bank of earth.
static func stake_row(b: Build, at: Transform3D, length := 6.0, rows := 2) -> void:
	var grain := fin(TIMBER_S)
	b.box(b.mid, at, Vector3(0.0, 0.0, (rows - 1) * 0.3), Vector3(length + 0.6, 0.22, rows * 0.6 + 0.5), EARTH, fin(PLAIN))
	for r in rows:
		var z := r * 0.6
		var n := int(length / 0.5)
		for i in n:
			var x := -length * 0.5 + 0.25 + i * 0.5 + (0.25 if r % 2 == 1 else 0.0) + b.rng.randf_range(-0.06, 0.06)
			if x > length * 0.5:
				continue
			var lean := b.rng.randf_range(0.55, 0.75)
			var dir := at.basis * Vector3(b.rng.randf_range(-0.08, 0.08), cos(lean), sin(lean)).normalized()
			var foot := at * Vector3(x, 0.05, z)
			var reach := b.rng.randf_range(1.2, 1.55)
			var col := b.shade(SAWN * 0.85, 0.12)
			b.rod(b.mid, foot, foot + dir * reach, 0.1, col, grain)
			b.cone(b.mid, foot + dir * reach, foot + dir * (reach + 0.3), 0.1, col * 1.15, grain)
	b.solid(at, Vector3(0.0, 0.0, rows * 0.3), Vector3(length, 1.5, rows * 0.6 + 1.2))


# --- Specimens -----------------------------------------------------------------

## Every piece in a believable arrangement on about 30 x 30 m, on y = 0: a
## stretch of wall with a three-bay hoarding and its wall-walk gear, and in
## front a siege camp: trebuchet (cocked for odd seeds, thrown for even),
## mangonel, siege tower at the wall, ram, mantlet line with pavises,
## cheval-de-frise and stake rows. Metadata "spots" names places to look at.
static func specimens(seed_value: int) -> Node3D:
	var b := Build.new(seed_value, 1000.0)
	var rng := b.rng
	var spots := {}
	var walk := 6.0
	battlement(b, Transform3D(Basis(), Vector3(0.0, 0.0, -11.5)), 30.0, walk, 4.0)
	hoarding(b, Transform3D(Basis(), Vector3(-10.0, walk, -11.5)), 3)
	spots["hoarding"] = Vector3(-10.0, walk + 0.8, -10.6)
	cauldron(b, _xf(Transform3D(), Vector3(-5.0, walk, -12.8), rng.randf_range(0.0, 2.0)))
	ball_store(b, _xf(Transform3D(), Vector3(-3.0, walk, -14.75), rng.randf_range(-0.05, 0.05)))
	var ballista_at := Vector3(1.0, walk, -13.55)
	ballista(b, _xf(Transform3D(), ballista_at, rng.randf_range(-0.2, 0.2)), rng.randf_range(-0.45, 0.45), rng.randf_range(0.02, 0.14))
	spots["ballista"] = ballista_at + Vector3(0.0, 1.3, 0.0)
	bolt_rack(b, _xf(Transform3D(), Vector3(3.4, walk, -14.85)))
	bolt_store(b, _xf(Transform3D(), Vector3(4.9, walk, -14.8)))
	alarm_bell(b, _xf(Transform3D(), Vector3(7.0, walk, -13.6), rng.randf_range(-0.1, 0.1)))
	shelter(b, _xf(Transform3D(), Vector3(9.6, walk, -14.3)))
	fire_buckets(b, _xf(Transform3D(), Vector3(12.2, walk, -15.05)), 5 + rng.randi_range(0, 1))
	water_barrels(b, _xf(Transform3D(), Vector3(13.9, walk, -12.65)), 2)
	# The camp before the wall.
	var cocked := seed_value % 2 == 1
	var tre := Vector3(-8.0 + rng.randf_range(-0.5, 0.5), 0.0, 3.5 + rng.randf_range(-0.4, 0.4))
	trebuchet(b, _xf(Transform3D(), tre, PI * 0.5 + rng.randf_range(-0.12, 0.12)), cocked)
	spots["trebuchet"] = tre + Vector3(0.0, 4.0, 0.0)
	spots["cocked"] = cocked
	mangonel(b, _xf(Transform3D(), Vector3(1.4 + rng.randf_range(-0.3, 0.3), 0.0, 4.6), PI * 0.5 + rng.randf_range(-0.2, 0.2)))
	var tower := Vector3(7.0 + rng.randf_range(-0.4, 0.4), 0.0, -6.3)
	siege_tower(b, _xf(Transform3D(), tower, PI + rng.randf_range(-0.04, 0.04)))
	spots["siege_tower"] = tower + Vector3(0.0, 7.0, 0.0)
	ram(b, _xf(Transform3D(), Vector3(12.4, 0.0, 5.0 + rng.randf_range(-0.5, 0.5)), PI + rng.randf_range(-0.1, 0.1)))
	var mantlets := 3 + rng.randi_range(0, 1)
	for i in mantlets:
		mantlet(b, _xf(Transform3D(), Vector3(-12.6 + i * 2.45 + rng.randf_range(-0.1, 0.1), 0.0, 11.0 + rng.randf_range(-0.25, 0.25)), PI + rng.randf_range(-0.12, 0.12)))
	spots["mantlets"] = Vector3(-12.6 + (mantlets - 1) * 1.225, 1.1, 11.0)
	var paint: Color = PAINTS[rng.randi_range(0, PAINTS.size() - 1)]
	for i in 3:
		var pattern: float = [3.0, -2.0, 0.0][(i + seed_value) % 3]
		pavise(b, _xf(Transform3D(), Vector3(-11.4 + i * 2.45, 0.0, 12.9 + rng.randf_range(-0.2, 0.2)), PI + rng.randf_range(-0.2, 0.2)), paint * rng.randf_range(0.9, 1.1), pattern)
	cheval_de_frise(b, _xf(Transform3D(), Vector3(2.6, 0.0, 13.4), rng.randf_range(-0.1, 0.1)), 4.0 + rng.randf_range(0.0, 1.0))
	stake_row(b, _xf(Transform3D(), Vector3(10.4, 0.0, 12.6), rng.randf_range(-0.05, 0.05)), 7.0, 2)
	var group := finish(b)
	group.set_meta("spots", spots)
	return group


## The solid boxes of a group built by specimens() or Build.commit():
## [Transform3D of each box's centre, size], in the group's space.
static func solids_of(group: Node3D) -> Array:
	return group.get_meta("solids", [])


## Copies, triangles and draw calls of each piece built alone, for the header.
static func piece_stats() -> String:
	var out := ""
	var pieces := {
		"trebuchet cocked": func(b: Build) -> void: trebuchet(b, Transform3D(), true),
		"trebuchet thrown": func(b: Build) -> void: trebuchet(b, Transform3D(), false),
		"mangonel": func(b: Build) -> void: mangonel(b, Transform3D()),
		"ballista": func(b: Build) -> void: ballista(b, Transform3D()),
		"bolt rack": func(b: Build) -> void: bolt_rack(b, Transform3D()),
		"hoarding 3 bays": func(b: Build) -> void: hoarding(b, Transform3D(), 3),
		"mantlet": func(b: Build) -> void: mantlet(b, Transform3D()),
		"pavise": func(b: Build) -> void: pavise(b, Transform3D(), PAINTS[0], 3.0),
		"siege tower": func(b: Build) -> void: siege_tower(b, Transform3D()),
		"ram": func(b: Build) -> void: ram(b, Transform3D()),
		"cheval-de-frise 4 m": func(b: Build) -> void: cheval_de_frise(b, Transform3D(), 4.0),
		"stake row 6 m x 2": func(b: Build) -> void: stake_row(b, Transform3D(), 6.0, 2),
		"ball store": func(b: Build) -> void: ball_store(b, Transform3D()),
		"bolt store": func(b: Build) -> void: bolt_store(b, Transform3D()),
		"cauldron": func(b: Build) -> void: cauldron(b, Transform3D()),
		"alarm bell": func(b: Build) -> void: alarm_bell(b, Transform3D()),
		"shelter": func(b: Build) -> void: shelter(b, Transform3D()),
		"fire buckets 6": func(b: Build) -> void: fire_buckets(b, Transform3D(), 6),
		"water barrels 2": func(b: Build) -> void: water_barrels(b, Transform3D(), 2),
	}
	for name: String in pieces:
		var b := Build.new(1, 1000.0)
		(pieces[name] as Callable).call(b)
		var far_copies := 0
		for key: Vector2i in b.far._cells:
			for kind in 4:
				far_copies += (b.far._cells[key][kind] as PackedFloat32Array).size() / 20
		var g := finish(b)
		out += "%-22s copies %4d  tris %5d  draw calls %d  (far copies %d)  solid boxes %d\n" % [name, g.get_meta("copies"), g.get_meta("triangles"), g.get_meta("draw_calls"), far_copies, (g.get_meta("solids") as Array).size()]
		g.free()
	return out
