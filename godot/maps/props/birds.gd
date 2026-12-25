extends RefCounted
## Birds: flocks of pigeons wheeling round towers and squares, crows in
## loose groups, gulls soaring over the harbour, swifts darting low over the
## streets, and rows of birds sitting on a ridge that now and then go up for
## a loop and come back.
##
## For the integrator:
## - Pieces. One bird mesh of 8 triangles (a keel for the body seen from
##   the side, a flat body-and-tail wedge, two wings of two panels each), 1 unit across the wings, drawn by
##   `shaders/props_birds.gdshader`. All flight (the flock's path, each
##   bird's place in it, banking, flapping, gliding, the perch loops) is
##   worked out in the vertex shader from the time; no script runs per frame.
## - Real sizes, span (body length): pigeon 0.62-0.70 m (0.32 m), crow
##   0.90-1.00 m (0.47 m), gull 1.0-1.35 m (0.5 m), swift 0.40-0.44 m
##   (0.17 m). The brief said 0.35 m for a pigeon, but that is its length; a
##   rock dove spans about 0.65 m, and the apparent size is what a pilot reads.
## - Speeds: pigeon 15-19 m/s, crow 10-13, gull 8.5-11, swift 16-22.
##   Flapping: pigeon 7.5 Hz with V-winged glides, crow 4 Hz with short flat
##   glides, gull mostly gliding on bent wings with bursts at 2.8 Hz, swift
##   9.5 Hz bursts between stiff-winged glides.
## - Cost. Each `Flocks.commit()` is one MultiMeshInstance3D: one draw (plus
##   its depth pre-pass), no shadow pass (shadows off). 8 triangles a bird.
##   The specimens group is 1 draw for about 45-60 birds (~450 triangles)
##   plus 1 for the stand-in perch beam. One material for everything.
## - Culling: the instance transforms are not where the birds are, so
##   commit() sets `custom_aabb` from the orbits. Make one commit per area
##   (a tower, the market, the harbour): one MultiMesh across the whole city
##   would never be culled. `visibility_range_end` is 350 m by default.
## - Quality: commit() shuffles the birds, so `set_share(mmi, 0.5)` (which
##   sets `visible_instance_count`) thins every flock evenly.
## - Night: pigeons, crows, gulls and swifts roost. Hide the groups at night
##   (`visible = false`), or keep a single crow flock high up.
## - Not solid. Nothing here needs a collider. `shy_from` (a material
##   uniform, world space) can be set each frame to the craft's position, so
##   birds within 9 m swerve away; it costs nothing when left alone.
## - Where: pigeons round T7-TOWER, the tier towers and the market squares
##   (T1-MARKET, Tn-SQUARE), orbits 15-40 m, 8-25 m above the paving; crows
##   round the outer wall towers, the STOCKYARD and BURIAL (orbit 20-60 m,
##   15-40 m up); gulls over the HARBOUR quays and the river (30-60 m, 12-35 m
##   up); swifts along the ring streets, figure of eight 3-8 m above the
##   street, 20-40 m long; perched rows on roof ridges, the wall-walk
##   parapet and the market hall's ridge (feet on the ridge line, out = away
##   from the roof's middle, a free 6 m loop needed beside it).

const SHADER := preload("res://maps/shaders/props_birds.gdshader")

enum Species { PIGEON, CROW, GULL, SWIFT }
## Kinds of path, as the shader reads them.
enum Path { ORBIT, EIGHT, PERCH, HOLD }

## Span range (m), speed range (m/s) and plumage of each species.
const SPAN := [Vector2(0.62, 0.70), Vector2(0.90, 1.00), Vector2(1.00, 1.35), Vector2(0.40, 0.44)]
const SPEED := [Vector2(15.0, 19.0), Vector2(10.0, 13.0), Vector2(8.5, 11.0), Vector2(16.0, 22.0)]
const PLUMAGE := [
	[Color(0.42, 0.44, 0.50), Color(0.36, 0.37, 0.42), Color(0.50, 0.50, 0.53), Color(0.30, 0.27, 0.26), Color(0.80, 0.79, 0.76)],
	[Color(0.06, 0.06, 0.07), Color(0.08, 0.08, 0.09), Color(0.20, 0.20, 0.21)],
	[Color(0.90, 0.90, 0.88), Color(0.86, 0.86, 0.85), Color(0.80, 0.79, 0.76)],
	[Color(0.13, 0.11, 0.10), Color(0.10, 0.10, 0.12)],
]

static var _mesh: ArrayMesh
static var _material: ShaderMaterial


## The one bird mesh all birds share.
static func mesh() -> ArrayMesh:
	if _mesh:
		return _mesh
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	# The body's keel (part 0): nose, belly, tail root; seen from the side.
	_tri(v, uv, Vector3(0.0, 0.015, 0.24), Vector3(0.0, -0.055, 0.03), Vector3(0.0, 0.02, -0.12), Vector2(0.0, 0.0))
	# Body and tail seen from above or below (part 1): a flat wedge from
	# the head to the spread tail.
	_tri(v, uv, Vector3(0.0, 0.0, 0.2), Vector3(0.065, 0.0, -0.27), Vector3(-0.065, 0.0, -0.27), Vector2(1.0, 0.0))
	# The wings (part 2): an inner panel to the wrist, an outer to the tip.
	for s in [-1.0, 1.0]:
		var root_lead := Vector3(0.0, 0.0, 0.10)
		var root_trail := Vector3(0.0, 0.0, -0.07)
		var wrist_lead := Vector3(0.22 * s, 0.0, 0.075)
		var wrist_trail := Vector3(0.22 * s, 0.0, -0.10)
		var tip := Vector3(0.5 * s, 0.0, -0.04)
		_tri(v, uv, root_lead, wrist_lead, wrist_trail, Vector2(2.0, 0.0))
		_tri(v, uv, root_lead, wrist_trail, root_trail, Vector2(2.0, 0.0))
		_tri(v, uv, wrist_lead, tip, wrist_trail, Vector2(2.0, 1.0))
	var n := PackedVector3Array()
	n.resize(v.size())
	n.fill(Vector3.UP)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = n
	arrays[Mesh.ARRAY_TEX_UV] = uv
	_mesh = ArrayMesh.new()
	_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_mesh.surface_set_material(0, material())
	return _mesh


static func _tri(v: PackedVector3Array, uv: PackedVector2Array, a: Vector3, b: Vector3, c: Vector3, part: Vector2) -> void:
	v.append_array([a, b, c])
	uv.append_array([part, part, part])


## The one material all birds share. Set `clock` on it for pictures at exact
## times, and `shy_from` to the craft's position if birds should swerve.
static func material() -> ShaderMaterial:
	if not _material:
		_material = ShaderMaterial.new()
		_material.shader = SHADER
	return _material


## Collects birds, then makes one MultiMesh of them with `commit()`.
class Flocks:
	## 20 floats a bird: the path's frame (3x4), plumage + span, custom.
	var rows: Array[PackedFloat32Array] = []
	var box := AABB()
	var rng := RandomNumberGenerator.new()

	func _init(seed := 0) -> void:
		rng.seed = seed

	## A flock of `count` birds flying round `centre` on an ellipse (or a
	## figure of eight) with half-axes `radius` (m), turned by `turn` (rad
	## about the vertical), swinging `climb` m up and down.
	func flock(centre: Vector3, species: int, count: int, radius: Vector2, climb := 3.0, turn := 0.0, eight := false) -> void:
		var b := Basis(Vector3.UP, turn)
		var frame := Transform3D(Basis(b.x * radius.x, Vector3.UP * maxf(climb, 0.3), b.z * radius.y), centre)
		var phase := rng.randf() * TAU
		var sense := 1.0 if rng.randf() < 0.5 else -1.0
		var speed := rng.randf_range(SPEED[species].x, SPEED[species].y) * sense
		for i in count:
			_add(frame, species, Path.EIGHT if eight else Path.ORBIT, phase, speed)
		var r := maxf(radius.x, radius.y) * 1.6 + 4.0
		_grow(AABB(centre - Vector3(r, climb + 8.0, r), Vector3(2.0 * r, 2.0 * climb + 16.0, 2.0 * r)))

	## `count` birds sitting on a line from `from` to `to` (their feet on it),
	## facing along it, that go up together every half minute or so for a loop
	## of `loop` m radius out on the side `out` (horizontal), and settle again.
	func perch_row(from: Vector3, to: Vector3, out: Vector3, species: int, count: int, loop := 6.0) -> void:
		var along := (to - from).normalized()
		var side := (out - along * out.dot(along)).normalized()
		var phase := rng.randf() * TAU
		var speed := rng.randf_range(SPEED[species].x, SPEED[species].y) * 0.6
		for i in count:
			var at := from.lerp(to, (i + rng.randf_range(0.2, 0.8)) / count)
			var frame := Transform3D(Basis(along * loop, Vector3.UP * loop * 0.5, side * loop), at)
			_add(frame, species, Path.PERCH, phase, speed)
		var mid := (from + to) * 0.5
		var r := from.distance_to(to) * 0.5 + loop * 2.5 + 2.0
		_grow(AABB(mid - Vector3(r, 1.0, r), Vector3(2.0 * r, loop + 3.0, 2.0 * r)))

	## One bird held in place facing `facing`, flapping, to look at its shape.
	func hold(at: Vector3, facing: Vector3, species: int) -> void:
		var frame := Transform3D(Basis(facing.normalized(), Vector3.UP, facing.normalized().cross(Vector3.UP)), at)
		_add(frame, species, Path.HOLD, rng.randf() * TAU, 0.0)
		_grow(AABB(at - Vector3.ONE * 1.5, Vector3.ONE * 3.0))

	func _add(frame: Transform3D, species: int, path: int, phase: float, speed: float) -> void:
		var f := PackedFloat32Array()
		f.resize(20)
		var b := frame.basis
		f[0] = b.x.x; f[1] = b.y.x; f[2] = b.z.x; f[3] = frame.origin.x
		f[4] = b.x.y; f[5] = b.y.y; f[6] = b.z.y; f[7] = frame.origin.y
		f[8] = b.x.z; f[9] = b.y.z; f[10] = b.z.z; f[11] = frame.origin.z
		var colours: Array = PLUMAGE[species]
		# Most pigeons are the common blue-grey; a few dark or pale ones.
		var c: Color = colours[0] if rng.randf() < 0.55 else colours[rng.randi() % colours.size()]
		var k := rng.randf_range(0.9, 1.1)
		f[12] = c.r * k; f[13] = c.g * k; f[14] = c.b * k
		f[15] = rng.randf_range(SPAN[species].x, SPAN[species].y)
		f[16] = species + 4 * path
		f[17] = phase
		f[18] = speed
		f[19] = rng.randf()
		rows.append(f)

	func _grow(b: AABB) -> void:
		box = b if box.size == Vector3.ZERO else box.merge(b)

	## Make the MultiMesh under `parent`. Its birds are in random order, so
	## `set_share()` thins all flocks alike.
	func commit(parent: Node3D, name := "Birds", reach := 350.0) -> MultiMeshInstance3D:
		var order := range(rows.size())
		for i in range(order.size() - 1, 0, -1):
			var j := rng.randi() % (i + 1)
			var tmp: int = order[i]
			order[i] = order[j]
			order[j] = tmp
		var buf := PackedFloat32Array()
		for i in order:
			buf.append_array(rows[i])
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true
		# An inner class cannot call the outer one's static functions directly.
		mm.mesh = load("res://maps/props/birds.gd").mesh()
		mm.instance_count = rows.size()
		if rows.size() > 0:
			mm.buffer = buf
		mm.custom_aabb = box
		var mmi := MultiMeshInstance3D.new()
		mmi.name = name
		mmi.multimesh = mm
		mmi.custom_aabb = box
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = reach
		mmi.add_to_group("no_collision")
		parent.add_child(mmi)
		rows.clear()
		return mmi


## Show only a share (0..1) of a group's birds, for the quality setting.
static func set_share(mmi: MultiMeshInstance3D, share: float) -> void:
	var mm := mmi.multimesh
	mm.visible_instance_count = -1 if share >= 1.0 else int(round(mm.instance_count * clampf(share, 0.0, 1.0)))


## Every kind of bird over a square of about 30 x 30 m standing on y = 0:
## a pigeon flock round the middle, crows a little higher, gulls soaring
## above them, swifts low, and a row of pigeons on a beam on two posts (the
## beam stands in for a roof ridge and is not part of the family).
static func specimens(seed: int) -> Node3D:
	var group := Node3D.new()
	group.name = "Birds_%d" % seed
	var fl := Flocks.new(seed * 7919 + 13)
	var r := fl.rng
	var mid := Vector3(r.randf_range(-2.0, 2.0), 0.0, r.randf_range(-2.0, 2.0))
	fl.flock(mid + Vector3(0.0, r.randf_range(8.0, 11.0), 0.0), Species.PIGEON, r.randi_range(16, 24),
		Vector2(r.randf_range(10.0, 12.5), r.randf_range(7.0, 10.0)), 2.5, r.randf() * TAU, r.randf() < 0.3)
	fl.flock(mid + Vector3(0.0, r.randf_range(14.0, 17.0), 0.0), Species.CROW, r.randi_range(5, 9),
		Vector2(r.randf_range(11.0, 13.0), r.randf_range(9.0, 12.0)), 3.0, r.randf() * TAU, r.randf() < 0.5)
	fl.flock(mid + Vector3(0.0, r.randf_range(19.0, 23.0), 0.0), Species.GULL, r.randi_range(3, 6),
		Vector2(r.randf_range(12.0, 14.0), r.randf_range(11.0, 13.0)), 4.0, r.randf() * TAU)
	fl.flock(mid + Vector3(0.0, r.randf_range(3.5, 5.0), 0.0), Species.SWIFT, r.randi_range(3, 6),
		Vector2(r.randf_range(10.0, 12.0), r.randf_range(4.0, 6.0)), 1.0, r.randf() * TAU, true)
	# The perch: a 6 m beam 3.2 m up, birds along its top.
	var turn := r.randf() * TAU
	var b := Basis(Vector3.UP, turn)
	var centre := mid + b.z * r.randf_range(-6.0, -4.0)
	var top := 3.2 + 0.09
	var half := b.x * 3.0
	fl.perch_row(centre - half * 0.9 + Vector3.UP * top, centre + half * 0.9 + Vector3.UP * top, -b.z,
		Species.PIGEON if r.randf() < 0.6 else Species.CROW, r.randi_range(6, 9), 5.0)
	group.add_child(_beam(Transform3D(b, centre)))
	fl.commit(group, "Birds", 350.0)
	return group


## A beam on two posts, 6 m long, top 3.29 m up, one draw.
static func _beam(at: Transform3D) -> MeshInstance3D:
	var st := SurfaceTool.new()
	var box := BoxMesh.new()
	box.size = Vector3(6.4, 0.18, 0.18)
	st.append_from(box, 0, Transform3D(Basis(), Vector3(0.0, 3.2, 0.0)))
	box = BoxMesh.new()
	box.size = Vector3(0.2, 3.11, 0.2)
	for x in [-2.6, 2.6]:
		st.append_from(box, 0, Transform3D(Basis(), Vector3(x, 1.555, 0.0)))
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.36, 0.28, 0.2)
	mat.roughness = 0.9
	var mi := MeshInstance3D.new()
	mi.name = "Perch_beam"
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.transform = at
	return mi
