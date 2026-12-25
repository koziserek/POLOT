extends RefCounted
## Makes the meshes of the drawn craft (craft_kayoumini.gd, craft_air75.gd)
## out of a few kinds of part: plates cut to an outline with holes and
## bevelled edges, turned parts, and sections carried along a path (wires,
## straps, ribs, blades). All parts made with one kit end in one mesh with
## one material: what a part is painted with travels in its vertices (colour,
## and in the UV how metallic and how rough), and craft_paint.gdshader reads
## it there. So a whole airframe is one draw call.
##
## Measures are in millimetres here; the mesh comes out in metres.

## What a paint is, in the colour's alpha: plain, carbon cloth, or a light.
const PLAIN := 1.0
const WEAVE := 0.5
const GLOW := 0.0

## Outlines are grown and shrunk at this magnification: Geometry2D rounds
## corners to a quarter of a unit, far too coarse for millimetres.
const FINE := 40.0
const FAR := 1.0e4

## Where the next part goes.
var at := Transform3D.IDENTITY

var _colour := Color.WHITE
var _finish := Vector2(0.0, 0.6)
var _v := PackedVector3Array()
var _n := PackedVector3Array()
var _c := PackedColorArray()
var _uv := PackedVector2Array()
var _i := PackedInt32Array()

static var _paint_material: ShaderMaterial
## The crafts made so far (`once`), by what they were made from.
static var _made := {}


## What the next parts are painted with.
func paint(colour: Color, roughness := 0.6, metallic := 0.0, kind := PLAIN) -> void:
	_colour = Color(colour.r, colour.g, colour.b, kind)
	_finish = Vector2(metallic, roughness)


## Put the next parts at `origin`, their own up (+Y) turned to `up`.
func place(origin := Vector3.ZERO, up := Vector3.UP) -> void:
	var turn := Basis.IDENTITY
	if up.normalized().dot(Vector3.UP) < -0.9999:
		turn = Basis(Vector3.RIGHT, PI)
	elif not up.normalized().is_equal_approx(Vector3.UP):
		turn = Basis(Quaternion(Vector3.UP, up.normalized()))
	at = Transform3D(turn, origin)


func triangles() -> int:
	return _i.size() / 3


## The mesh of all that was made, in metres. With `lods`, simpler versions
## of it for when it is small on the screen.
func mesh(lods := false) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = Transform3D(Basis.from_scale(Vector3.ONE * 0.001), Vector3.ZERO) * _v
	arrays[Mesh.ARRAY_NORMAL] = _n
	arrays[Mesh.ARRAY_COLOR] = _c
	arrays[Mesh.ARRAY_TEX_UV] = _uv
	arrays[Mesh.ARRAY_INDEX] = _i
	if lods:
		var importer := ImporterMesh.new()
		importer.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays)
		importer.generate_lods(25.0, 60.0, [])
		return importer.get_mesh()
	var made := ArrayMesh.new()
	made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return made


## What `make` gives for the craft `id` (its name first, then all it is
## made from): made once and kept, since making a craft's meshes takes a
## tenth of a second or more and the same craft is wanted again and again:
## on the start screen and then in the flight, for both pilots of two, for
## a ghost. The meshes are shared between the models; nobody changes them.
static func once(id: Array, make: Callable) -> Dictionary:
	if not _made.has(id):
		_made[id] = make.call()
	return _made[id]


## Whether the craft called `name` has been made and is kept.
static func has_made(name: String) -> bool:
	for id: Array in _made:
		if id[0] == name:
			return true
	return false


## Let go of every craft kept but those called one of `names`: the start
## screen may have shown them all, a flight needs one or two.
static func keep_only(names: Array) -> void:
	for id: Array in _made.keys():
		if not names.has(id[0]):
			_made.erase(id)


## The material that reads the paint out of the vertices.
static func paint_material() -> ShaderMaterial:
	if _paint_material == null:
		_paint_material = ShaderMaterial.new()
		_paint_material.shader = preload("res://craft_paint.gdshader")
	return _paint_material


## A sheet of points, row after row with `cols` in each, joined into faces
## with smooth normals. A row or a column given twice makes a sharp edge
## there. `wrap` joins the last column to the first. The front is where rows
## x columns points, the other side with `flip`.
func grid(points: PackedVector3Array, cols: int, wrap := true, flip := false) -> void:
	@warning_ignore("integer_division")
	var rows := points.size() / cols
	var normals := PackedVector3Array()
	normals.resize(points.size())
	var turn := -1.0 if flip else 1.0
	for r in rows:
		var row := r * cols
		var up := mini(r + 1, rows - 1) * cols
		var down := maxi(r - 1, 0) * cols
		for c in cols:
			var next := (c + 1) % cols if wrap else mini(c + 1, cols - 1)
			var prev := (c + cols - 1) % cols if wrap else maxi(c - 1, 0)
			normals[row + c] = ((points[up + c] - points[down + c]).cross(points[row + next] - points[row + prev]) * turn).normalized()
	_faces(points, cols, wrap, flip)
	_put(points, normals)


## A turned part: `profile` (radius, height) taken round the up axis. The
## profile is the outline of the solid's half section; an open one starts
## and ends on the axis. `sharp` keeps its corners as edges.
func lathe(profile: PackedVector2Array, segments := 24, closed := true, sharp := true) -> void:
	var line := PackedVector2Array()
	var count := profile.size()
	for k in count:
		line.append(profile[k])
		if sharp and k > 0 and (k < count - 1 or closed):
			line.append(profile[k])
	if closed:
		line.append(profile[0])
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	points.resize(line.size() * segments)
	normals.resize(line.size() * segments)
	var cosines := PackedFloat32Array()
	var sines := PackedFloat32Array()
	for s in segments:
		cosines.append(cos(TAU * s / segments))
		sines.append(sin(TAU * s / segments))
	var flip := _area(profile) < 0.0
	var k := 0
	for row in line.size():
		var radius := maxf(line[row].x, 1.0e-4)
		var height := line[row].y
		# Square to the profile, away from the solid.
		var along := line[mini(row + 1, line.size() - 1)] - line[maxi(row - 1, 0)]
		var out := Vector2(along.y, -along.x).normalized() * (-1.0 if flip else 1.0)
		for s in segments:
			points[k] = Vector3(radius * cosines[s], height, radius * sines[s])
			normals[k] = Vector3(out.x * cosines[s], out.y, out.x * sines[s])
			k += 1
	_faces(points, segments, true, flip)
	_put(points, normals)


## `section` (across, along `side`) carried along `path`. With `side` the
## section keeps that direction (for a path lying in a plane square to it:
## straps, ribs); without, it is carried along as a wire turns. `scales`
## shrinks or grows the section point by point.
func sweep(path: PackedVector3Array, section: PackedVector2Array, side := Vector3.ZERO, closed := false, caps := true, scales := PackedFloat32Array()) -> void:
	var count := path.size()
	var cols := section.size()
	var points := PackedVector3Array()
	var across := Vector3.ZERO
	var rings: Array[PackedVector3Array] = []
	for k in count:
		var before := path[(k + count - 1) % count] if closed else path[maxi(k - 1, 0)]
		var after := path[(k + 1) % count] if closed else path[mini(k + 1, count - 1)]
		var along := (after - before).normalized()
		var keep := side.normalized()
		if side == Vector3.ZERO:
			if k == 0:
				across = along.cross(Vector3.UP if absf(along.y) < 0.9 else Vector3.RIGHT).normalized()
			across = (across - along * across.dot(along)).normalized()
			keep = along.cross(across)
		else:
			across = keep.cross(along).normalized()
		var size := scales[k] if scales.size() == count else 1.0
		var ring := PackedVector3Array()
		for p in section:
			ring.append(path[k] + (across * p.x + keep * p.y) * size)
		rings.append(ring)
	if closed:
		rings.append(rings[0])
	elif caps:
		rings.push_front(rings[0])
		rings.push_front(_shrunk(rings[0], path[0]))
		rings.append(rings[-1])
		rings.append(_shrunk(rings[-1], path[count - 1]))
	for ring in rings:
		points.append_array(ring)
	grid(points, cols, true, _area(section) > 0.0)


## A plate: `outline` (x, z) from height `y0` to `y1`, its edges bevelled by
## `bevel`, with `holes` cut through. The holes must lie inside the outline
## and clear of one another.
func extrude(outline: PackedVector2Array, y0: float, y1: float, bevel := 0.0, holes: Array = []) -> void:
	var loops: Array[PackedVector2Array] = [_turned(outline, true)]
	for hole: PackedVector2Array in holes:
		loops.append(_turned(hole, false))
	# The walls, and where the faces end: the bevel's width in from them.
	var edges: Array[PackedVector2Array] = []
	for loop in loops:
		var edge := _inset(loop, bevel) if bevel > 0.0 else loop
		edges.append(edge)
		var points := PackedVector3Array()
		if bevel > 0.0:
			for step in [[edge, y0], [loop, y0 + bevel], [loop, y0 + bevel], [loop, y1 - bevel], [loop, y1 - bevel], [edge, y1]]:
				for p: Vector2 in step[0]:
					points.append(Vector3(p.x, step[1], p.y))
		else:
			for y in [y0, y1]:
				for p in loop:
					points.append(Vector3(p.x, y, p.y))
		grid(points, loop.size())
	# The faces. A polygon with holes is not one outline: it is cut into
	# strips along lines through every hole, which leaves the holes as
	# notches in the strips' sides.
	var pieces: Array = [edges[0]]
	if edges.size() > 1:
		pieces = []
		var cuts := PackedFloat32Array([-FAR, FAR])
		# How far each hole reaches to either side. A cut through a hole
		# must not graze another: that leaves slivers no one can cut up.
		var reach: Array[Vector2] = [Vector2.ZERO]
		for k in range(1, edges.size()):
			var left := FAR
			var right := -FAR
			for p in edges[k]:
				left = minf(left, p.x)
				right = maxf(right, p.x)
			reach.append(Vector2(left, right))
		for k in range(1, edges.size()):
			var middle := 0.5 * (reach[k].x + reach[k].y)
			var cut := middle
			for shift: float in [0.0, 0.25, -0.25, 0.5, -0.5, 0.12, -0.12]:
				cut = middle + shift * 0.5 * (reach[k].y - reach[k].x)
				var clear := true
				for other in range(1, edges.size()):
					if other != k and (absf(cut - reach[other].x) < 0.08 or absf(cut - reach[other].y) < 0.08):
						clear = false
				for have in cuts:
					if absf(cut - have) < 0.08 and absf(cut - have) > 1.0e-5:
						clear = false
				if clear:
					break
			cuts.append(cut)
		cuts.sort()
		for k in cuts.size() - 1:
			if cuts[k + 1] - cuts[k] < 1.0e-4:
				continue
			var strip := PackedVector2Array([Vector2(cuts[k], -FAR), Vector2(cuts[k + 1], -FAR), Vector2(cuts[k + 1], FAR), Vector2(cuts[k], FAR)])
			var parts: Array = Geometry2D.intersect_polygons(edges[0], strip)
			for h in range(1, edges.size()):
				if reach[h].y <= cuts[k] or reach[h].x >= cuts[k + 1]:
					continue
				var less: Array = []
				for part: PackedVector2Array in parts:
					less.append_array(Geometry2D.clip_polygons(part, edges[h]))
				parts = less
			pieces.append_array(parts)
	for part: PackedVector2Array in pieces:
		var piece := _turned(part, true)
		var corners := Geometry2D.triangulate_polygon(piece)
		if corners.is_empty():
			if absf(_area(piece)) > 0.01:
				push_warning("craft_kit: a face of %d corners could not be cut into triangles" % piece.size())
			continue
		for top: bool in [true, false]:
			var base := _v.size()
			var points := PackedVector3Array()
			var normals := PackedVector3Array()
			for p in piece:
				points.append(Vector3(p.x, y1 if top else y0, p.y))
			normals.resize(points.size())
			normals.fill(Vector3.UP if top else Vector3.DOWN)
			for t in range(0, corners.size(), 3):
				var a := piece[corners[t]]
				var b := piece[corners[t + 1]]
				var c := piece[corners[t + 2]]
				if ((b - a).cross(c - a) > 0.0) == top:
					_i.append_array([base + corners[t], base + corners[t + 1], base + corners[t + 2]])
				else:
					_i.append_array([base + corners[t], base + corners[t + 2], base + corners[t + 1]])
			_put(points, normals)


## A block of `size` about the place, its upright edges rounded by `corner`,
## the others bevelled by `bevel`.
func box(size: Vector3, corner := 0.0, bevel := 0.0) -> void:
	extrude(rounded_rect(Vector2.ZERO, Vector2(size.x, size.z), corner), -0.5 * size.y, 0.5 * size.y, bevel)


## A round wire of `radius` along `path`.
func wire(path: PackedVector3Array, radius: float, sides := 6, scales := PackedFloat32Array()) -> void:
	sweep(path, circle(Vector2.ZERO, radius, sides), Vector3.ZERO, false, true, scales)


## One blade of a propeller, along +X from the radius `root` to `tip`: a
## cambered sheet without thickness, to be drawn from both sides (so that a
## blade needs no sorting of its faces when it is drawn see-through).
## `chords`, `pitches` (degrees) and `sweeps` (how far the blade's middle
## trails) are tables over the radius. `lead` is +1 when the leading edge
## is the +Z one, else -1.
func blade(root: float, tip: float, chords: Array, pitches: Array, sweeps: Array, lead: float) -> void:
	var points := PackedVector3Array()
	for t: float in [0.0, 0.08, 0.17, 0.27, 0.37, 0.47, 0.57, 0.66, 0.75, 0.83, 0.895, 0.945, 0.98, 1.0]:
		var radius := lerpf(root, tip, t)
		var chord := table(chords, radius)
		var pitch := deg_to_rad(table(pitches, radius))
		var along := Vector3(0.0, sin(pitch), lead * cos(pitch))
		var across := Vector3(0.0, cos(pitch), -lead * sin(pitch))
		var middle := Vector3(radius, 0.0, -lead * table(sweeps, radius))
		for k in 7:
			var u := k / 3.0 - 1.0
			points.append(middle + along * 0.5 * chord * u + across * 0.07 * chord * (1.0 - u * u))
	grid(points, 7, false, lead > 0.0)


## The faces between the points of a sheet, as `grid` takes them.
func _faces(points: PackedVector3Array, cols: int, wrap: bool, flip: bool) -> void:
	@warning_ignore("integer_division")
	var rows := points.size() / cols
	var base := _v.size()
	var across := cols if wrap else cols - 1
	var corners := PackedInt32Array()
	corners.resize((rows - 1) * across * 6)
	var n := 0
	var second := 2 if flip else 1
	var third := 1 if flip else 2
	for r in rows - 1:
		var row := r * cols
		if points[row] == points[row + cols] and points[row + 1] == points[row + cols + 1]:
			continue
		for c in across:
			var a := row + c
			var b := row + (c + 1) % cols
			if points[a] == points[b] and points[a + cols] == points[b + cols]:
				continue
			a += base
			b += base
			corners[n] = a
			corners[n + second] = b
			corners[n + third] = a + cols
			corners[n + 3] = b
			corners[n + 3 + second] = b + cols
			corners[n + 3 + third] = a + cols
			n += 6
	corners.resize(n)
	_i.append_array(corners)


func _put(points: PackedVector3Array, normals: PackedVector3Array) -> void:
	_v.append_array(at * points)
	_n.append_array(Transform3D(at.basis, Vector3.ZERO) * normals)
	var colours := PackedColorArray()
	colours.resize(points.size())
	colours.fill(_colour)
	_c.append_array(colours)
	var finishes := PackedVector2Array()
	finishes.resize(points.size())
	finishes.fill(_finish)
	_uv.append_array(finishes)


func _shrunk(ring: PackedVector3Array, to: Vector3) -> PackedVector3Array:
	var small := PackedVector3Array()
	for p in ring:
		small.append(to + (p - to) * 1.0e-4)
	return small


## Twice the area of `loop`: positive when it runs counter-clockwise with
## the first axis to the right and the second up.
static func _area(loop: PackedVector2Array) -> float:
	var sum := 0.0
	for k in loop.size():
		sum += loop[k].cross(loop[(k + 1) % loop.size()])
	return sum


## `loop` running counter-clockwise, or clockwise, without points that all
## but repeat the one before (the clipper leaves such, and a bevel folds
## over on them).
static func _turned(loop: PackedVector2Array, counter: bool) -> PackedVector2Array:
	var clean := PackedVector2Array()
	for p in loop:
		if clean.is_empty() or p.distance_squared_to(clean[-1]) > 9.0e-4:
			clean.append(p)
	while clean.size() > 3 and clean[0].distance_squared_to(clean[-1]) <= 9.0e-4:
		clean.remove_at(clean.size() - 1)
	if (_area(clean) > 0.0) != counter:
		clean.reverse()
	return clean


## `loop` moved by `by` to its left: into the material of a plate. Point
## for point, so that a bevel can join the two.
static func _inset(loop: PackedVector2Array, by: float) -> PackedVector2Array:
	var inner := PackedVector2Array()
	var count := loop.size()
	for k in count:
		var before := (loop[k] - loop[(k + count - 1) % count]).normalized()
		var after := (loop[(k + 1) % count] - loop[k]).normalized()
		var left := Vector2(-before.y, before.x)
		var mid := (left + Vector2(-after.y, after.x)).normalized()
		inner.append(loop[k] + mid * by / maxf(mid.dot(left), 0.5))
	# Where a tight corner has folded a stretch over, close it to a point.
	for k in count:
		var next := (k + 1) % count
		if (loop[next] - loop[k]).dot(inner[next] - inner[k]) < 0.0:
			inner[k] = 0.5 * (inner[k] + inner[next])
			inner[next] = inner[k]
	return inner


# Outlines.

static func circle(middle: Vector2, radius: float, sides := 24, turned := 0.0) -> PackedVector2Array:
	var loop := PackedVector2Array()
	for k in sides:
		loop.append(middle + Vector2.from_angle(turned + TAU * k / sides) * radius)
	return loop


## A rectangle of `size` about `middle`, its corners rounded by `radius`.
static func rounded_rect(middle: Vector2, size: Vector2, radius := 0.0, steps := 4) -> PackedVector2Array:
	var loop := PackedVector2Array()
	var half := 0.5 * size
	if radius <= 0.0:
		return PackedVector2Array([middle + Vector2(-half.x, -half.y), middle + Vector2(half.x, -half.y), middle + half, middle + Vector2(-half.x, half.y)])
	var k := 0
	for corner: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1), Vector2(1, -1)]:
		for s in steps + 1:
			loop.append(middle + corner * (half - Vector2.ONE * radius) + Vector2.from_angle(0.5 * PI * (k + float(s) / steps)) * radius)
		k += 1
	return loop


## A slot: all within `radius` of the line from `a` to `b`.
static func slot(a: Vector2, b: Vector2, radius: float, steps := 8) -> PackedVector2Array:
	var loop := PackedVector2Array()
	var along := (b - a).angle()
	for s in steps + 1:
		loop.append(b + Vector2.from_angle(along - 0.5 * PI + PI * s / steps) * radius)
	for s in steps + 1:
		loop.append(a + Vector2.from_angle(along + 0.5 * PI + PI * s / steps) * radius)
	return loop


## The section of a flat strip, `wide` across and `thick` along the side
## direction of `sweep`, with sharp corners.
static func strip(wide: float, thick: float) -> PackedVector2Array:
	var loop := PackedVector2Array()
	for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		loop.append(corner * Vector2(0.5 * wide, 0.5 * thick))
		loop.append(corner * Vector2(0.5 * wide, 0.5 * thick))
	return loop


## All the shapes as one outline. Each must touch what came before it.
static func joined(shapes: Array) -> PackedVector2Array:
	var all: PackedVector2Array = shapes[0]
	for k in range(1, shapes.size()):
		all = _largest(Geometry2D.merge_polygons(all, shapes[k]))
	return all


## `shape` without what `other` covers.
static func without(shape: PackedVector2Array, other: PackedVector2Array) -> PackedVector2Array:
	return _largest(Geometry2D.clip_polygons(shape, other))


## `shape` grown by `by` (shrunk if negative), round at the corners.
static func grown(shape: PackedVector2Array, by: float) -> PackedVector2Array:
	var big := Transform2D.IDENTITY.scaled(Vector2.ONE * FINE) * _turned(shape, true)
	var out: Array = Geometry2D.offset_polygon(big, by * FINE, Geometry2D.JOIN_ROUND)
	if out.is_empty():
		return shape
	return Transform2D.IDENTITY.scaled(Vector2.ONE / FINE) * _largest(out)


## `shape` with its inner corners filled to `radius`: grown and shrunk again.
static func filleted(shape: PackedVector2Array, radius: float) -> PackedVector2Array:
	return grown(grown(shape, radius), -radius)


## `path` rounded: `steps` points to each of its stretches.
static func smooth(path: PackedVector3Array, steps := 4) -> PackedVector3Array:
	var out := PackedVector3Array()
	var count := path.size()
	for k in count - 1:
		var p0 := path[maxi(k - 1, 0)]
		var p3 := path[mini(k + 2, count - 1)]
		for s in steps:
			var t := float(s) / steps
			out.append(path[k].cubic_interpolate(path[k + 1], p0, p3, t))
	out.append(path[count - 1])
	return out


## A value read off a table of (x, y) pairs, rounded between them.
static func table(pairs: Array, x: float) -> float:
	var last := pairs.size() - 1
	for k in last:
		if x <= pairs[k + 1][0]:
			var t := clampf((x - pairs[k][0]) / (pairs[k + 1][0] - pairs[k][0]), 0.0, 1.0)
			return cubic_interpolate_in_time(pairs[k][1], pairs[k + 1][1], pairs[maxi(k - 1, 0)][1], pairs[mini(k + 2, last)][1], t,
				pairs[k + 1][0] - pairs[k][0], pairs[maxi(k - 1, 0)][0] - pairs[k][0], pairs[mini(k + 2, last)][0] - pairs[k][0])
	return pairs[last][1]


static func _largest(shapes: Array) -> PackedVector2Array:
	var best := PackedVector2Array()
	var most := -1.0
	for shape: PackedVector2Array in shapes:
		var area := absf(_area(shape))
		if area > most:
			most = area
			best = shape
	return best
