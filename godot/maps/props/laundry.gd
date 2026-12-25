extends RefCounted
## Laundry and cloth in the lanes: what makes a street look lived in and
## shows the wind. Standalone; nothing here is wired into a map yet.
##
## Pieces
## - Washing line: a hemp rope 3-9 m across a lane between two house fronts,
##   4-7 m up, sagging (about 0.04 + 0.035 m per m of span) on a short peg
##   at each wall. 48 triangles (three-sided rope of 8 segments).
## - Garments pegged along it, 2-10 a line: shirts (0.6-0.75 wide with the
##   sleeves, 0.6-0.8 long), shifts (0.5-0.6 x 0.8-0.95), hose (0.35-0.45 x
##   0.75-0.95), cloths (0.35-0.5 x 0.45-0.55) and sheets (0.9-1.3 x
##   0.8-1.0). 48 triangles each: one 4 x 6 grid; the cut is drawn by the
##   shader (props_laundry.gdshader). Colour per garment (undyed linen,
##   off-white, faded blue, madder red, ochre, green) and a pattern (plain,
##   striped, patched).
## - Drying pole out of an upper window: Ø0.05 m, 1.3-2.2 m, tilted up a
##   little, held by a brace from the wall below. On it a dyed length
##   (0.8 x 3-4 m, strong colours: the dyers' street) or a sheet (1.1-1.4 x
##   1.3-1.8). Pole and brace 2 cylinders (64 tris), cloth 48.
## - Shop awning: canvas 2-3 m wide, 1-1.7 m deep, its back on a batten at
##   about 3 m, its front on a bar 0.35-0.5 m lower between two poles, with
##   a scalloped valance. Canvas 72 triangles (props_laundry_awning), wood
##   about 120 (batten, bar, two poles, two foot stones).
##
## Movement is all in the vertex shaders, from the `wind` uniform
## (set_wind; the audit's later `wind_air` global can replace it): cloth
## hangs limp in calm air, swings and ripples in a breeze, stands out
## nearly level and snaps in a 15 m/s gale; every garment has its own
## phase and every line swings as one with what is on it.
##
## Draw calls: a Batch (any number of lines, poles and awnings) commits to
## 3 MultiMeshes plus 2 for its wood: garments (no shadows, 220 m), ropes
## (no shadows, 140 m), awnings (shadows, 250 m), wood boxes and cylinders
## (shadows, 250 m). For the city: one Batch per 96 m square of ground,
## at most 5 draws (plus shadow passes for awnings and wood) a square that
## has any. specimens() is 5 draws for the family plus 1 for its stand-in
## house fronts. A lane of 3 lines, 2 poles and 2 awnings is about 2.5 k
## triangles in all.
##
## What is solid (no bodies are made here; the integrator adds boxes):
## - awning poles: per pole a box 0.1 x (bar height) x 0.1 m standing at
##   the pole's foot, and the front bar 0.08 x 0.08 x width; the drone may
##   fly under the bar (2.4-2.7 m up) but not through the poles;
## - drying poles: optional, a box 0.08 x 0.08 x length along the pole.
## - NOT solid: ropes, garments, sheets, dyed lengths, awning canvas. A
##   drone flies under and between them; snagging on a line it cannot see
##   would be unfair.
## add_awning() and add_pole() append their solid boxes to Batch.solids
## ([centre, size, basis] each) for the integrator.
##
## Where it belongs in the city: washing lines across lanes and side
## streets between facing window pieces 3-9 m apart, 4.5-7 m up (never
## across a race leg); drying poles out of upper windows, dyed lengths
## along one dyers' street near water (the mills, the tannery); awnings
## over ground-floor shop doors along the market streets. Quality: lower
## `keep` (0..1, the materials' uniform) to drop a share of lines and
## awnings whole, or shorten the visibility ranges.

const Soup := preload("res://maps/citadel_soup.gd")
const CLOTH_SHADER := preload("res://maps/shaders/props_laundry.gdshader")
const ROPE_SHADER := preload("res://maps/shaders/props_laundry_rope.gdshader")
const AWNING_SHADER := preload("res://maps/shaders/props_laundry_awning.gdshader")

## How the shader cuts the grid, and the patterns it draws.
enum Cut { CLOTH, SHIRT, SHIFT, HOSE, LENGTH }
enum Pattern { PLAIN, STRIPED, PATCHED }

## Everyday cloth, as seen (sRGB): undyed linen twice (the most common),
## off-white, faded blue, madder red, ochre, green. As the city's CLOTHS.
const CLOTHS := [Color(0.78, 0.74, 0.64), Color(0.74, 0.70, 0.58), Color(0.88, 0.87, 0.82),
		Color(0.42, 0.52, 0.64), Color(0.66, 0.24, 0.18), Color(0.76, 0.58, 0.26), Color(0.42, 0.52, 0.34)]
## The dyers' colours: woad blue, madder red, weld yellow, green, a purple.
const DYES := [Color(0.12, 0.25, 0.58), Color(0.74, 0.12, 0.09), Color(0.88, 0.72, 0.14),
		Color(0.16, 0.46, 0.20), Color(0.40, 0.14, 0.38), Color(0.10, 0.18, 0.40)]
## Awning canvas: undyed, ochre, madder, faded blue, green.
const CANVAS := [Color(0.80, 0.76, 0.64), Color(0.72, 0.54, 0.24), Color(0.62, 0.20, 0.15),
		Color(0.36, 0.46, 0.60), Color(0.36, 0.46, 0.30)]
const ROPE := Color(0.50, 0.43, 0.32)
const WOOD := Color(0.36, 0.27, 0.18)
const IRON := Color(0.16, 0.15, 0.14)
const STONE := Color(0.52, 0.49, 0.44)

const REACH_CLOTH := 220.0
const REACH_ROPE := 140.0
const REACH_AWNING := 250.0

## Shared by every group, so the whole city's laundry is three materials
## (and one for the wood) and set_wind changes them all at once.
static var _materials := {}
static var _meshes := {}


## Lines, poles and awnings gathered for one square of ground, then made
## into a few MultiMeshes by commit(). 20 floats an instance in each list.
class Batch:
	extends RefCounted
	var garments: Array = []
	var ropes: Array = []
	var awnings: Array = []
	## Stretched boxes and cylinders (citadel_soup.gd): pegs, poles, bars.
	var wood: RefCounted
	var rng := RandomNumberGenerator.new()
	## Boxes a drone should hit: [centre, size, basis].
	var solids: Array = []


static func new_batch(seed: int) -> Batch:
	var b := Batch.new()
	b.rng.seed = seed
	b.wood = Soup.new(100000.0, REACH_AWNING, true)
	return b


static func _put(list: Array, xf: Transform3D, col: Color, custom: Color) -> void:
	var bs := xf.basis
	var o := xf.origin
	list.append_array([bs.x.x, bs.y.x, bs.z.x, o.x, bs.x.y, bs.y.y, bs.z.y, o.y, bs.x.z, bs.y.z, bs.z.z, o.z,
			col.r, col.g, col.b, col.a, custom.r, custom.g, custom.b, custom.a])


## A rod (cylinder) from `a` to `b`.
static func _rod(b: Batch, a: Vector3, c: Vector3, width: float, col: Color) -> void:
	var axis := c - a
	var side := axis.cross(Vector3.UP)
	if side.length() < 0.001:
		side = Vector3.RIGHT
	side = side.normalized()
	var other := side.cross(axis).normalized()
	b.wood.cyl((a + c) * 0.5, side * width, axis, other * width, col)


## A cloth colour with a little wear: no two pieces quite the same.
static func _worn(b: Batch, c: Color) -> Color:
	var k := b.rng.randf_range(0.88, 1.06)
	return Color(c.r * k, c.g * k, c.b * k).srgb_to_linear()


static func _code(cut: int, pattern: int) -> float:
	return (cut * 4 + pattern + 0.5) / 32.0


## A washing line from `a` to `c` (points about 0.15 m off two facing
## walls, `a` on the wall it starts from), with garments pegged along it.
## `fill` 0..1: how full the line is.
static func add_line(b: Batch, a: Vector3, c: Vector3, fill := 1.0) -> void:
	var span := c - a
	var flat := Vector3(span.x, 0.0, span.z)
	var reach := flat.length()
	var along := flat / reach
	var perp := along.cross(Vector3.UP).normalized()
	var sag := 0.04 + 0.035 * reach
	var phase := b.rng.randf_range(0.0, 100.0)
	_put(b.ropes, Transform3D(Basis(span, Vector3.UP, perp), a), ROPE.srgb_to_linear() * b.rng.randf_range(0.85, 1.1),
			Color(sag, 0.0, 0.0, phase))
	# A peg driven into each wall, the rope tied to its end.
	_rod(b, a - along * 0.16, a + along * 0.02, 0.035, WOOD)
	_rod(b, c + along * 0.16, c - along * 0.02, 0.035, WOOD)
	var at := b.rng.randf_range(0.3, 0.6)
	while true:
		var cut := Cut.CLOTH
		var size := Vector2.ZERO
		var roll := b.rng.randf()
		if roll < 0.30:
			cut = Cut.SHIRT
			size = Vector2(b.rng.randf_range(0.6, 0.75), b.rng.randf_range(0.6, 0.8))
		elif roll < 0.45:
			cut = Cut.SHIFT
			size = Vector2(b.rng.randf_range(0.5, 0.6), b.rng.randf_range(0.8, 0.95))
		elif roll < 0.60:
			cut = Cut.HOSE
			size = Vector2(b.rng.randf_range(0.35, 0.45), b.rng.randf_range(0.75, 0.95))
		elif roll < 0.85:
			size = Vector2(b.rng.randf_range(0.35, 0.5), b.rng.randf_range(0.45, 0.55))
		else:
			size = Vector2(b.rng.randf_range(0.9, 1.3), b.rng.randf_range(0.8, 1.0))
		if at + size.x > reach - 0.3:
			break
		if b.rng.randf() < fill:
			var u := (at + size.x * 0.5) / reach
			var top := a + span * u - Vector3.UP * (sag * 4.0 * u * (1.0 - u) + 0.012)
			var col: Color = CLOTHS[b.rng.randi() % CLOTHS.size()]
			var pattern := Pattern.PLAIN
			var p := b.rng.randf()
			if p < 0.2:
				pattern = Pattern.STRIPED
			elif p < 0.35:
				pattern = Pattern.PATCHED
			var shade := _worn(b, col)
			shade.a = _code(cut, pattern)
			_put(b.garments, Transform3D(Basis(along, Vector3.UP, perp), top), shade,
					Color(size.x, size.y, 4.0 * u * (1.0 - u), phase))
		at += size.x + b.rng.randf_range(0.04, 0.25)


## A drying pole out of an upper window: `sill` is the middle of the window
## sill on the wall's face, `out` the wall's outward normal (horizontal).
## `dyed`: dyed lengths (the dyers' street) rather than a sheet. `length`
## of the pole (1.3-2.2 m); `floor_y` the street below, which the cloth
## keeps `clear` m clear of (more over an awning).
static func add_pole(b: Batch, sill: Vector3, out: Vector3, dyed: bool, length := 1.8, floor_y := 0.0, clear := 2.5) -> void:
	out = Vector3(out.x, 0.0, out.z).normalized()
	var root := sill + Vector3.UP * 0.25
	var dir := (out + Vector3.UP * 0.05).normalized()
	var tip := root + dir * length
	_rod(b, root - dir * 0.15, tip, 0.05, WOOD)
	# A brace from the wall below up to the pole's middle, and its iron strap.
	var perp := out.cross(Vector3.UP).normalized()
	# A brace from the wall below up to the pole's middle, and its iron strap.
	_rod(b, root - Vector3.UP * 0.9, root + dir * length * 0.45, 0.04, WOOD)
	b.wood.box(root + dir * length * 0.45, perp * 0.07, Vector3.UP * 0.07, out * 0.07, IRON)
	b.solids.append([(root + tip) * 0.5, Vector3(0.08, 0.08, length), Basis.looking_at(-dir)])
	var phase := b.rng.randf_range(0.0, 100.0)
	var pieces: Array = []
	if dyed:
		var count := 2 if length > 1.75 else 1
		for k in count:
			pieces.append([0.25 + (length - 0.3) * (k + 0.5) / count, 0.78, b.rng.randf_range(3.0, 4.0)])
	else:
		var w := minf(b.rng.randf_range(1.1, 1.4), length - 0.3)
		pieces.append([0.25 + (length - 0.25) * 0.5, w, b.rng.randf_range(1.3, 1.8)])
	for piece in pieces:
		var top: Vector3 = root + dir * float(piece[0]) - Vector3.UP * 0.03
		var tall := minf(float(piece[2]), top.y - floor_y - clear)
		if tall < 0.6:
			continue
		var col: Color
		var pattern := Pattern.PLAIN
		if dyed:
			col = DYES[b.rng.randi() % DYES.size()]
		else:
			col = CLOTHS[b.rng.randi() % 3]
			if b.rng.randf() < 0.4:
				pattern = Pattern.STRIPED
		var shade := _worn(b, col)
		shade.a = _code(Cut.LENGTH if dyed else Cut.CLOTH, pattern)
		# A pole is stiff: it only bobs a little.
		_put(b.garments, Transform3D(Basis(out, Vector3.UP, perp), top), shade,
				Color(float(piece[1]), tall, 0.12, phase + top.x))


## A canvas awning over a shop front. `at`: origin the middle of its back
## edge on the wall's face, Y up, Z out into the street (from the wall).
## `width` 2-3 m, `depth` 1-1.7 m; `floor_y` the street.
static func add_awning(b: Batch, at: Transform3D, width: float, depth: float, floor_y := 0.0) -> void:
	var z := Vector3(at.basis.z.x, 0.0, at.basis.z.z).normalized()
	var x := Vector3.UP.cross(z).normalized()
	var o := at.origin
	var drop := b.rng.randf_range(0.35, 0.5)
	var col: Color = CANVAS[b.rng.randi() % CANVAS.size()]
	var shade := _worn(b, col)
	shade.a = 1.0 if b.rng.randf() < 0.45 else 0.0
	_put(b.awnings, Transform3D(Basis(x, Vector3.UP, z), o), shade,
			Color(width, depth, drop, b.rng.randf_range(0.0, 100.0)))
	# The batten on the wall, the front bar, its two poles on foot stones.
	b.wood.box(o + Vector3.UP * 0.03 + z * 0.03, x * (width + 0.12), Vector3.UP * 0.08, z * 0.06, WOOD)
	var front := o + z * depth - Vector3.UP * (drop + 0.03)
	_rod(b, front - x * (width * 0.5 + 0.05), front + x * (width * 0.5 + 0.05), 0.06, WOOD)
	b.solids.append([front, Vector3(width + 0.1, 0.08, 0.08), Basis(x, Vector3.UP, z)])
	for side: float in [-1.0, 1.0]:
		var foot := Vector3(front.x, floor_y, front.z) + x * side * (width * 0.5 - 0.06)
		_rod(b, foot, foot + Vector3.UP * (front.y - floor_y + 0.05), 0.07, WOOD)
		b.wood.box(foot + Vector3.UP * 0.05, x * 0.22, Vector3.UP * 0.1, z * 0.22, STONE)
		b.solids.append([foot + Vector3.UP * (front.y - floor_y) * 0.5, Vector3(0.1, front.y - floor_y, 0.1), Basis(x, Vector3.UP, z)])


## Make the batch's MultiMeshes under a new node `name` of `parent`.
static func commit(b: Batch, parent: Node3D, name: String) -> Node3D:
	var group := Node3D.new()
	group.name = name
	parent.add_child(group)
	_multimesh(group, "Garments", b.garments, _mesh("cloth"), REACH_CLOTH, false)
	_multimesh(group, "Ropes", b.ropes, _mesh("rope"), REACH_ROPE, false)
	_multimesh(group, "Awnings", b.awnings, _mesh("awning"), REACH_AWNING, true)
	if b.wood.count() > 0:
		b.wood.commit(group, "Wood", _material("wood"))
	return group


static func _multimesh(group: Node3D, name: String, list: Array, mesh: Mesh, reach: float, shadows: bool) -> void:
	if list.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = list.size() / 20
	mm.buffer = PackedFloat32Array(list)
	var inst := MultiMeshInstance3D.new()
	inst.name = name
	inst.multimesh = mm
	inst.visibility_range_end = reach
	inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	inst.add_to_group("no_collision")
	group.add_child(inst)


static func _material(kind: String) -> Material:
	if _materials.has(kind):
		return _materials[kind]
	var mat: Material
	if kind == "wood":
		var m := StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		m.vertex_color_is_srgb = true
		m.roughness = 0.9
		mat = m
	else:
		var s := ShaderMaterial.new()
		s.shader = {"cloth": CLOTH_SHADER, "rope": ROPE_SHADER, "awning": AWNING_SHADER}[kind]
		mat = s
	_materials[kind] = mat
	return mat


## The three shared meshes. Their bounds are set by hand: the shaders move
## and stretch them far beyond the unit grids they are.
static func _mesh(kind: String) -> Mesh:
	if _meshes.has(kind):
		return _meshes[kind]
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var index := PackedInt32Array()
	var bounds: AABB
	if kind == "rope":
		# Three-sided, 8 segments along x 0..1.
		var r := 0.011
		for i in 9:
			for k in 3:
				var ang := TAU * k / 3.0
				var n := Vector3(0.0, cos(ang), sin(ang))
				verts.append(Vector3(i / 8.0, 0.0, 0.0) + n * r)
				normals.append(n)
				uvs.append(Vector2(i / 8.0, k / 3.0))
				uv2s.append(Vector2.ZERO)
		for i in 8:
			for k in 3:
				var a := i * 3 + k
				var b := i * 3 + (k + 1) % 3
				index.append_array([a, b, a + 3, b, b + 3, a + 3])
		bounds = AABB(Vector3(-0.05, -0.7, -0.9), Vector3(1.1, 0.8, 1.8))
	else:
		var cols := 4 if kind == "cloth" else 6
		var rows := 6 if kind == "cloth" else 4
		_grid(verts, normals, uvs, uv2s, index, cols, rows, kind == "awning", 0.0)
		if kind == "awning":
			_grid(verts, normals, uvs, uv2s, index, cols, 2, false, 1.0)
			bounds = AABB(Vector3(-1.7, -1.1, -0.5), Vector3(3.4, 1.6, 2.8))
		else:
			bounds = AABB(Vector3(-1.2, -4.3, -4.3), Vector3(2.4, 4.8, 8.6))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_INDEX] = index
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, _material(kind))
	mesh.custom_aabb = bounds
	_meshes[kind] = mesh
	return mesh


## A grid x -0.5..0.5 across: hanging (y 0..-1) for cloth and the valance,
## lying (z 0..1) for an awning's canvas. `flag` goes to UV2.x.
static func _grid(verts: PackedVector3Array, normals: PackedVector3Array, uvs: PackedVector2Array,
		uv2s: PackedVector2Array, index: PackedInt32Array, cols: int, rows: int, lying: bool, flag: float) -> void:
	var base := verts.size()
	for j in rows + 1:
		for i in cols + 1:
			var u := float(i) / cols
			var v := float(j) / rows
			verts.append(Vector3(u - 0.5, 0.0, v) if lying else Vector3(u - 0.5, -v, 0.0))
			normals.append(Vector3.UP if lying else Vector3.BACK)
			uvs.append(Vector2(u, v))
			uv2s.append(Vector2(flag, 0.0))
	for j in rows:
		for i in cols:
			var a := base + j * (cols + 1) + i
			index.append_array([a, a + 1, a + cols + 1, a + 1, a + cols + 2, a + cols + 1])


## Set the wind (m/s, world axes) for every laundry material under `group`
## (they are shared, so for all laundry). Call when the wind changes, not
## every frame.
static func set_wind(group: Node3D, wind: Vector3) -> void:
	for kind in ["cloth", "rope", "awning"]:
		(_material(kind) as ShaderMaterial).set_shader_parameter("wind", wind)
	for node in group.find_children("*", "MultiMeshInstance3D", true, false):
		var mm := (node as MultiMeshInstance3D).multimesh
		if mm and mm.mesh and mm.mesh.get_surface_count() > 0:
			var mat := mm.mesh.surface_get_material(0)
			if mat is ShaderMaterial:
				(mat as ShaderMaterial).set_shader_parameter("wind", wind)


## Share of lines and awnings drawn (quality), 0..1.
static func set_keep(keep: float) -> void:
	for kind in ["cloth", "rope", "awning"]:
		(_material(kind) as ShaderMaterial).set_shader_parameter("keep", keep)


## A lane of the family on y = 0, along X, about 18-22 m long: two rows of
## stand-in house fronts (plain boxes with dark windows; not part of the
## family, in "Standins") 3-9 m apart, washing lines across, drying poles
## out of the upper windows and awnings over the shops. Its depth across
## (walls included) is in the meta "depth"; it is centred on the origin.
static func specimens(seed: int) -> Node3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed * 7919 + 13
	var root := Node3D.new()
	root.name = "Laundry%d" % seed
	var gap := rng.randf_range(3.0, 9.0)
	var length := rng.randf_range(18.0, 22.0)
	var thick := 0.6
	root.set_meta("depth", gap + 2.0 * thick)
	root.set_meta("gap", gap)
	var b := new_batch(seed)
	var stand := Soup.new(100000.0, 400.0, true)
	# Lines first: where they go decides where windows are needed.
	var lines: Array = []
	var x := -length * 0.5 + rng.randf_range(1.5, 3.0)
	while x < length * 0.5 - 1.5:
		var h := rng.randf_range(4.6, 6.8)
		lines.append([x, rng.randf_range(-0.8, 0.8), h, rng.randf_range(-0.4, 0.4)])
		x += rng.randf_range(2.6, 5.0)
	var dark := Color(0.06, 0.05, 0.05)
	var poles: Array = []
	var awnings: Array = []
	for side: float in [-1.0, 1.0]:
		var face_z: float = side * gap * 0.5
		var out := Vector3(0.0, 0.0, -side)
		# Where this side's line ends are, and a window round each.
		var ends: Array = []
		for l in lines:
			var ex: float = l[0] + (l[1] if side > 0.0 else 0.0)
			var eh: float = l[2] + (l[3] if side > 0.0 else 0.0)
			ends.append(ex)
			stand.box(Vector3(ex, eh - 0.55, face_z), Vector3(0.8, 0, 0), Vector3(0, 1.2, 0), Vector3(0, 0, 0.04), dark)
		var at := -length * 0.5
		while at < length * 0.5 - 0.5:
			var w := minf(rng.randf_range(4.5, 6.5), length * 0.5 - at)
			var tall := rng.randf_range(8.5, 11.0)
			var plaster := Color(0.80, 0.76, 0.66).lerp(Color(0.62, 0.56, 0.46), rng.randf())
			stand.box(Vector3(at + w * 0.5, tall * 0.5, face_z + side * thick * 0.5), Vector3(w - 0.02, 0, 0), Vector3(0, tall, 0), Vector3(0, 0, thick), plaster)
			# Upper floors: two rows of windows (none where a line's window is).
			# Ground floor: a door, or a shop opening under an awning.
			var n := maxi(1, int(w / 1.8))
			for k in n:
				var wx := at + (k + 0.5) * w / n
				var near := false
				for ex in ends:
					near = near or absf(ex - wx) < 1.4
				if near:
					continue
				# A drying pole keeps clear of both ends of every line.
				var clear := true
				for l in lines:
					clear = clear and absf(float(l[0]) - wx) > 1.7 and absf(float(l[0]) + float(l[1]) - wx) > 1.7
				for sill in [4.0, 6.8]:
					stand.box(Vector3(wx, sill + 0.6, face_z), Vector3(0.8, 0, 0), Vector3(0, 1.2, 0), Vector3(0, 0, 0.04), dark)
					if sill > 5.0 and clear and rng.randf() < 0.3:
						poles.append([Vector3(wx, sill, face_z), out])
			if w > 4.8 and rng.randf() < 0.6:
				var sw := rng.randf_range(2.0, minf(3.0, w - 1.6))
				var sx := at + w * 0.5
				stand.box(Vector3(sx, 1.05, face_z), Vector3(sw - 0.3, 0, 0), Vector3(0, 2.1, 0), Vector3(0, 0, 0.08), Color(0.07, 0.06, 0.05))
				awnings.append([Vector3(sx, rng.randf_range(2.9, 3.1), face_z), out, sw])
			else:
				stand.box(Vector3(at + w * 0.3, 1.05, face_z), Vector3(1.1, 0, 0), Vector3(0, 2.1, 0), Vector3(0, 0, 0.08), Color(0.20, 0.13, 0.08))
			at += w
	# Every specimen shows every piece.
	if poles.is_empty():
		var px := length * 0.5 - 0.8
		stand.box(Vector3(px, 7.4, -gap * 0.5), Vector3(0.8, 0, 0), Vector3(0, 1.2, 0), Vector3(0, 0, 0.04), dark)
		poles.append([Vector3(px, 6.8, -gap * 0.5), Vector3(0, 0, 1)])
	if awnings.is_empty():
		stand.box(Vector3(0.0, 1.05, gap * 0.5), Vector3(2.1, 0, 0), Vector3(0, 2.1, 0), Vector3(0, 0, 0.08), Color(0.07, 0.06, 0.05))
		awnings.append([Vector3(0.0, 3.0, gap * 0.5), Vector3(0, 0, -1), 2.4])
	var dyers := rng.randf() < 0.4
	for l in lines:
		add_line(b, Vector3(l[0], l[2], -gap * 0.5 + 0.15), Vector3(l[0] + l[1], l[2] + l[3], gap * 0.5 - 0.15), rng.randf_range(0.6, 1.0))
	for k in poles.size():
		var p: Array = poles[k]
		add_pole(b, p[0], p[1], dyers or k % 2 == 1, clampf(gap * 0.4, 1.3, 2.2), 0.0, 3.4)
	for a in awnings:
		var o: Vector3 = a[0]
		var out: Vector3 = a[1]
		add_awning(b, Transform3D(Basis(Vector3.UP.cross(out), Vector3.UP, out), o), a[2], clampf(gap * 0.3, 1.0, 1.7))
	var standins := Node3D.new()
	standins.name = "Standins"
	root.add_child(standins)
	var wall := StandardMaterial3D.new()
	wall.vertex_color_use_as_albedo = true
	wall.vertex_color_is_srgb = true
	wall.roughness = 0.95
	stand.commit(standins, "Fronts", wall)
	commit(b, root, "Laundry")
	root.set_meta("lines", lines)
	return root
