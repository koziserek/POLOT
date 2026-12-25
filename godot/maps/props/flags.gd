extends RefCounted
## Flags and pennants for the citadel's towers, keep and gates.
##
## Pieces (real sizes):
## - Pole: Ø0.08 m, 4 m tall (7 m for a pennant), ball finial Ø0.15 m,
##   gilt or iron; on the ground a stone socket Ø0.36 x 0.3 m.
## - Flag 2.4 x 1.2 m (outer and tier towers).
## - Tapered pennant 6 x 0.8 m, narrowing to 0.3 m with a small fork (the
##   keep, the white tower, the barbican).
## - Swallow-tailed banner 2.8 x 1.4 m, fork 0.84 m deep (gate towers, halls).
## - Gonfalon 1.1 m wide, 3 m drop, three tails, hanging from a crossbar:
##   on a bracket from a gate front (`add_gonfalon`) or on top of a 5.5 m
##   standing pole (`add_standing_gonfalon`).
##
## Every piece of cloth is the same grid of 16 x 4 quads (128 triangles),
## shaped, waved, turned to the wind and painted with its arms by
## shaders/props_flags.gdshader, from its instance's colour and custom
## data. So all the cloth of a placement is one MultiMesh (one draw), and
## its wood and gilt two more (unit cylinders, 32 triangles; unit balls,
## ~48), whatever the number of flags. Shadows: cloth none (moving shadows
## shimmer under upscaling), poles yes. A placement of ~80 flags is 3
## draws (plus the poles' shadow passes) and ~10 k cloth triangles; the
## specimens group is 3 draws too.
##
## Wind: `set_wind(group, wind)` sets the shared cloth material's `wind`
## (m/s, world axes). Calm: flags hang down the pole in folds and sway a
## little; 5 m/s: they stand out at about 50 deg with big slow waves; 15
## m/s: level, fast short waves and a whip at the free end. Flags swing
## round their poles to fly downwind, gonfalons swing out from their wall.
## The material is shared by every group, so one call sets the whole city.
## When the map gets the `wind_air` global (audit 2 H), the shader can read
## that instead and set_wind goes away.
##
## Solid for the drone: poles only, as a thin box: from the foot to the top
## of the finial, 0.12 x 0.12 m (the audit's `_solid_beam(foot, top, 0.12)`);
## the standing gonfalon's crossbar 1.3 x 0.1 x 0.1 m; a wall gonfalon's
## bracket 0.1 x 0.1 x 0.7 m. Cloth is never solid.
##
## Where they belong: a pole on the apex of each outer and tier tower cone
## (flags and swallow-tails), pennants on the keep, the white tower and the
## barbican, gonfalons in pairs on gate fronts either side of the arch, a
## standing gonfalon or two in the great squares. Keep the cloth's swept
## circle (radius = its length) out of the racing gates.
##
## Quality: the cloth is cheap; on a low setting drop the reach
## (`visibility_range_end`, 2000 m for cloth as they make the skyline,
## 900 m for poles) rather than the count.
##
## Usage by a placement pass:
##   var flags = preload("res://maps/props/flags.gd").new()
##   flags.add_flag_pole(foot, flags.FLAG, flags.arms(rng))
##   flags.add_gonfalon(bracket_frame, flags.arms(rng))
##   flags.commit(parent, "Flags")

const CLOTH_SHADER := preload("res://maps/shaders/props_flags.gdshader")
const POLE_SHADER := preload("res://maps/shaders/props_flags_pole.gdshader")

## Kinds of cloth, as the shader knows them.
const FLAG := 0
const PENNANT := 1
const SWALLOW := 2
const GONFALON := 3
const GONFALON_FREE := 4
## Length (fly, or drop) and hoist (or width) of each kind, m.
const SIZES: Array[Vector2] = [
	Vector2(2.4, 1.2), Vector2(6.0, 0.8), Vector2(2.8, 1.4), Vector2(3.0, 1.1), Vector2(3.0, 1.1),
]

## Partitions and charges, as the shader draws them.
const PLAIN := 0
const PER_PALE := 1
const PER_FESS := 2
const QUARTERLY := 3
const CHEVRON := 4
const CROSS := 5
const BEND := 6
const BORDURE := 7
const SALTIRE := 8
const DEVICE := 9

## Dyed colours (sRGB): gules, azure, vert, sable, purpure, murrey. Natural
## dyes, so a little dull; cloth is the one bright thing in the city.
const COLOURS: Array[Color] = [
	Color(0.62, 0.09, 0.07), Color(0.1, 0.2, 0.5), Color(0.12, 0.38, 0.17),
	Color(0.08, 0.075, 0.07), Color(0.38, 0.12, 0.36), Color(0.5, 0.16, 0.12),
]
## Metals (sRGB): or (yellow) and argent (white). Colour goes on metal and
## metal on colour, as heralds have it, which also reads best from afar.
const METALS: Array[Color] = [Color(0.85, 0.64, 0.16), Color(0.88, 0.86, 0.8)]

const WOOD := Color(0.36, 0.26, 0.17, 1.0)
const GILT := Color(0.8, 0.6, 0.22, 0.0)
const IRON := Color(0.2, 0.2, 0.21, 0.0)
const STONE := Color(0.52, 0.49, 0.44, 1.0)

## How far off things are still drawn, m.
var reach := 2000.0
var pole_reach := 900.0

## 20 floats an instance: 12 transform, 4 colour, 4 custom.
var _cloth := PackedFloat32Array()
var _shafts := PackedFloat32Array()
var _balls := PackedFloat32Array()

static var _cloth_material: ShaderMaterial
static var _pole_material: ShaderMaterial
static var _grid: ArrayMesh


## The one cloth material all flags share (so one set_wind moves them all).
static func cloth_material() -> ShaderMaterial:
	if _cloth_material == null:
		_cloth_material = ShaderMaterial.new()
		_cloth_material.shader = CLOTH_SHADER
	return _cloth_material


static func pole_material() -> ShaderMaterial:
	if _pole_material == null:
		_pole_material = ShaderMaterial.new()
		_pole_material.shader = POLE_SHADER
	return _pole_material


## The cloth grid: UV.x along the cloth from where it is fastened, UV.y
## across. The shader places every vertex, so the positions here only give
## Godot a rough box to cull by (the custom AABB set in commit does the rest).
static func cloth_mesh() -> ArrayMesh:
	if _grid != null:
		return _grid
	var nu := 16
	var nv := 4
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	for j in nv + 1:
		for i in nu + 1:
			var u := float(i) / nu
			var v := float(j) / nv
			verts.append(Vector3(u, -v, 0.0))
			uvs.append(Vector2(u, v))
			normals.append(Vector3(0.0, 0.0, 1.0))
			colors.append(Color.WHITE)
	var index := PackedInt32Array()
	for j in nv:
		for i in nu:
			var a := j * (nu + 1) + i
			var b := a + 1
			var c := a + nu + 1
			var d := c + 1
			index.append_array([a, c, b, b, c, d])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = index
	_grid = ArrayMesh.new()
	_grid.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return _grid


## A coat of arms: field and second tincture (sRGB) and a partition or
## charge. One of the two is always a metal; `kind` keeps a long pennant to
## partitions that read along it.
static func arms(rng: RandomNumberGenerator, kind := FLAG) -> Array:
	var colour := COLOURS[rng.randi() % COLOURS.size()]
	var metal := METALS[rng.randi() % METALS.size()]
	var pattern: int
	if kind == PENNANT:
		pattern = [PLAIN, PER_FESS, PER_FESS, BORDURE, DEVICE][rng.randi() % 5]
	else:
		pattern = rng.randi_range(0, 9)
	# Hand-dyed: no two bolts quite the same.
	colour = _vary(colour, rng)
	metal = _vary(metal, rng)
	if rng.randf() < 0.5:
		return [colour, metal, pattern]
	return [metal, colour, pattern]


static func _vary(c: Color, rng: RandomNumberGenerator) -> Color:
	var k := rng.randf_range(0.9, 1.06)
	return Color(clampf(c.r * k + rng.randf_range(-0.02, 0.02), 0.0, 1.0),
		clampf(c.g * k + rng.randf_range(-0.02, 0.02), 0.0, 1.0),
		clampf(c.b * k + rng.randf_range(-0.02, 0.02), 0.0, 1.0))


static func _pack(c: Color) -> float:
	return float(c.r8 + c.g8 * 256 + c.b8 * 65536)


## One instance's 20 floats: the transform's rows, colour, custom data.
static func _row(xf: Transform3D, color: Color, custom: Color) -> PackedFloat32Array:
	var b := xf.basis
	var o := xf.origin
	return PackedFloat32Array([
		b.x.x, b.y.x, b.z.x, o.x, b.x.y, b.y.y, b.z.y, o.y, b.x.z, b.y.z, b.z.z, o.z,
		color.r, color.g, color.b, color.a, custom.r, custom.g, custom.b, custom.a,
	])


## A rod of wood or iron from `a` to `b`, `width` thick.
func rod(a: Vector3, b: Vector3, width: float, color: Color) -> void:
	var axis := b - a
	var y := axis.normalized()
	var x := y.cross(Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.RIGHT).normalized()
	var z := x.cross(y)
	_shafts.append_array(_row(Transform3D(Basis(x * width, axis, z * width), (a + b) * 0.5), color, Color()))


## A ball, `width` across, at `at`.
func ball(at: Vector3, width: float, color: Color) -> void:
	_balls.append_array(_row(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * width), at), color, Color()))


## One piece of cloth, fastened at the frame `at` (see the shader: a flag's
## origin on the pole's axis at the top of the hoist, X the way it hangs in
## no wind; a gonfalon's the middle of its crossbar, X along it, Z out from
## the wall). `heraldry` is [field, second tincture, pattern] (`arms()`).
func add_cloth(at: Transform3D, kind: int, heraldry: Array, size := Vector2.ZERO) -> void:
	if size == Vector2.ZERO:
		size = SIZES[kind]
	var field: Color = heraldry[0]
	var custom := Color(_pack(heraldry[1]), float(kind), size.x, size.y)
	_cloth.append_array(_row(Transform3D(at.basis.orthonormalized(), at.origin),
		Color(field.r, field.g, field.b, float(heraldry[2])), custom))


## A pole standing at `foot` (Y up), with its finial; returns the frame the
## flag is fastened at (just under the finial). `socket` adds a stone foot
## for a pole on the ground rather than in a roof.
func add_pole(foot: Transform3D, height := 4.0, gilt := true, socket := false) -> Transform3D:
	var up := foot.basis.y.normalized()
	var top := foot.origin + up * height
	rod(foot.origin, top, 0.08, WOOD)
	ball(top + up * 0.06, 0.15, GILT if gilt else IRON)
	# An iron collar where the hoist's top ring rides.
	rod(top - up * 0.14, top - up * 0.1, 0.1, IRON)
	if socket:
		rod(foot.origin, foot.origin + up * 0.3, 0.36, STONE)
	return Transform3D(foot.basis.orthonormalized(), top - up * 0.12)


## A pole with a flag, pennant or swallow-tail on it. Pennants get a taller
## pole so that they hang clear of the roof in a calm.
func add_flag_pole(foot: Transform3D, kind: int, heraldry: Array, socket := false) -> void:
	var height := 7.0 if kind == PENNANT else 4.0
	var at := add_pole(foot, height, kind != SWALLOW, socket)
	add_cloth(at, kind, heraldry)


## A gonfalon hanging from a gate front: `at` is on the wall's face where
## the bracket goes in, Z out of the wall, Y up. An iron bracket 0.7 m out
## holds a wooden crossbar with gilt knobs; the cloth hangs from it.
func add_gonfalon(at: Transform3D, heraldry: Array) -> void:
	var b := at.basis.orthonormalized()
	var size := SIZES[GONFALON]
	var bar := at.origin + b.z * 0.6
	rod(at.origin, bar + b.z * 0.08, 0.06, IRON)
	# A brace from lower on the wall up to the bracket's end.
	rod(at.origin - b.y * 0.45, bar - b.y * 0.02, 0.035, IRON)
	var half := size.y * 0.5 + 0.12
	rod(bar - b.x * half, bar + b.x * half, 0.06, WOOD)
	ball(bar - b.x * (half + 0.04), 0.09, GILT)
	ball(bar + b.x * (half + 0.04), 0.09, GILT)
	add_cloth(Transform3D(b, bar - b.y * 0.04), GONFALON, heraldry)


## A gonfalon on a crossbar at the top of a standing pole (5.5 m, so the
## tails clear a rider's head), as carried out on feast days.
func add_standing_gonfalon(foot: Transform3D, heraldry: Array, socket := true) -> void:
	var b := foot.basis.orthonormalized()
	var height := 5.5
	var top := foot.origin + b.y * height
	rod(foot.origin, top, 0.09, WOOD)
	ball(top + b.y * 0.07, 0.16, GILT)
	if socket:
		rod(foot.origin, foot.origin + b.y * 0.3, 0.4, STONE)
	var size := SIZES[GONFALON_FREE]
	var bar := top - b.y * 0.25
	var half := size.y * 0.5 + 0.12
	rod(bar - b.x * half, bar + b.x * half, 0.06, WOOD)
	ball(bar - b.x * (half + 0.04), 0.09, GILT)
	ball(bar + b.x * (half + 0.04), 0.09, GILT)
	# The cloth hangs just in front of the pole.
	add_cloth(Transform3D(b, bar + b.z * 0.09 - b.y * 0.04), GONFALON_FREE, heraldry)


func count() -> int:
	return _cloth.size() / 20


## Make the MultiMeshes under a new node `name` of `parent`: at most three
## draws. Not solid (see the header for the boxes to add).
func commit(parent: Node3D, name: String) -> Node3D:
	var group := Node3D.new()
	group.name = name
	group.add_to_group("no_collision")
	parent.add_child(group)
	if not _cloth.is_empty():
		var inst := _instances(cloth_mesh(), _cloth, reach, false)
		inst.name = "Cloth"
		inst.material_override = cloth_material()
		# The shader moves the cloth up to a pennant's length from its
		# instance's origin, any way round.
		inst.multimesh.custom_aabb = _bounds(_cloth, 7.0)
		group.add_child(inst)
	var pole_mat := pole_material()
	if not _shafts.is_empty():
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.5
		cyl.bottom_radius = 0.5
		cyl.height = 1.0
		cyl.radial_segments = 8
		cyl.rings = 0
		cyl.material = pole_mat
		var inst := _instances(cyl, _shafts, pole_reach, true)
		inst.name = "Poles"
		group.add_child(inst)
	if not _balls.is_empty():
		var sphere := SphereMesh.new()
		sphere.radius = 0.5
		sphere.height = 1.0
		sphere.radial_segments = 8
		sphere.rings = 4
		sphere.material = pole_mat
		var inst := _instances(sphere, _balls, pole_reach, true)
		inst.name = "Finials"
		group.add_child(inst)
	_cloth = PackedFloat32Array()
	_shafts = PackedFloat32Array()
	_balls = PackedFloat32Array()
	return group


static func _instances(mesh: Mesh, f: PackedFloat32Array, end: float, shadows: bool) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = f.size() / 20
	mm.buffer = f
	var inst := MultiMeshInstance3D.new()
	inst.multimesh = mm
	inst.visibility_range_end = end
	inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return inst


static func _bounds(f: PackedFloat32Array, grow: float) -> AABB:
	var box := AABB(Vector3(f[3], f[7], f[11]), Vector3.ZERO)
	for n in range(0, f.size(), 20):
		box = box.expand(Vector3(f[n + 3], f[n + 7], f[n + 11]))
	return box.grow(grow)


## Set the wind (m/s, world axes) on every flag. The cloth material is
## shared, so this moves every group at once; `group` is where to look for it.
static func set_wind(group: Node3D, wind: Vector3) -> void:
	for inst in group.find_children("*", "MultiMeshInstance3D", true, false):
		var mat := (inst as MultiMeshInstance3D).material_override as ShaderMaterial
		if mat != null and mat.shader == CLOTH_SHADER:
			mat.set_shader_parameter("wind", wind)


## Every piece of the family on about 12 x 12 m of ground at y = 0, as on
## a gate's forecourt: a timber gateway with a gonfalon either side of the
## arch, a standing gonfalon, poles with flags and swallow-tails, and a
## tall pole with a pennant. Each seed turns, spaces and paints them anew.
static func specimens(seed: int) -> Node3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var flags: RefCounted = load("res://maps/props/flags.gd").new()
	var root := Node3D.new()
	root.name = "FlagSpecimens%d" % seed
	# The gateway, a stand-in for a gate front: two posts and a lintel, the
	# gonfalons on brackets out of the lintel's face.
	var gx := rng.randf_range(-1.0, 1.0)
	var gz := -4.0
	for side in [-1.0, 1.0]:
		flags.rod(Vector3(gx + side * 2.6, 0.0, gz), Vector3(gx + side * 2.6, 6.4, gz), 0.32, WOOD)
	flags.rod(Vector3(gx - 3.1, 6.25, gz), Vector3(gx + 3.1, 6.25, gz), 0.36, WOOD)
	var pair := arms(rng)
	for side in [-1.0, 1.0]:
		var mine: Array = pair if rng.randf() < 0.7 else arms(rng)
		flags.add_gonfalon(Transform3D(Basis.IDENTITY, Vector3(gx + side * 1.4, 6.3, gz + 0.18)), mine)
	# A standing gonfalon at one side of the forecourt, facing out.
	var sx := -4.8 if rng.randf() < 0.5 else 4.8
	flags.add_standing_gonfalon(Transform3D(Basis(Vector3.UP, rng.randf_range(-0.4, 0.4)), Vector3(sx, 0.0, -1.0)), arms(rng))
	# A row of poles in front, flags and swallow-tails, each resting a
	# different way in a calm.
	var kinds := [FLAG, SWALLOW, FLAG, FLAG, SWALLOW]
	var n := rng.randi_range(3, 4)
	var close := Vector3.ZERO
	for i in n:
		var x := -4.5 + 9.0 * (float(i) + 0.5) / n + rng.randf_range(-0.4, 0.4)
		var z := 2.0 + rng.randf_range(-0.6, 0.6)
		var kind: int = kinds[(i + seed) % kinds.size()]
		var foot := Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)), Vector3(x, 0.0, z))
		flags.add_flag_pole(foot, kind, arms(rng, kind), true)
		if i == 0:
			close = foot.origin + Vector3(0.0, 3.9, 0.0)
	# The pennant on its tall pole at the back corner.
	var px := 5.2 if sx < 0.0 else -5.2
	flags.add_flag_pole(Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)), Vector3(px, 0.0, -5.0)), PENNANT, arms(rng, PENNANT), true)
	flags.commit(root, "Flags")
	root.set_meta("close", close)
	return root
