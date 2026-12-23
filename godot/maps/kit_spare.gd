extends RefCounted
## Plainer forms for the kits' heaviest pieces, for the distances at which
## they are still drawn whole (kit_lod.gd, up to HOUSE_NEAR). Most of a
## tiled or slated roof's triangles are the front edges of its tiles, 7 mm
## high (3 cm on the gothic slates) and far under a pixel from any distance,
## and Godot's own simplifier, which leaves loose parts whole, makes no plainer form of hundreds of loose
## tiles. So those forms are made here, and put into the mesh beside the
## ones it has: Godot changes between them by their size on the screen, as
## for any mesh, in the shadows too, with nothing more to draw.
##
## - Roof coverings, `LIP_EDGE`: the same without the thin front edges (on
##   the gothic slates, whose edges are thicker, only without what faces the
##   boards); `TILE_EDGE`: each tile as one flat face across its corners.
## - Dressed stones, bevelled blocks of 44 triangles, `STONE_EDGE`: blocks of
##   12, each face with its own normals and texture.
##
## The edges (m) are what Godot compares: with one pixel allowed
## (Viewport.mesh_lod_threshold) at 3840 pixels across, a form of edge 0.03
## is taken from some 30 m away.
##
## POLOT_NO_KIT_SPARE=1 leaves the pieces as they are, to compare.

## Coverings, and how far (the cosine) a triangle may turn from the way the
## roof faces to stay in the `LIP_EDGE` form.
const COVERINGS := {"VK_ClayTile": 0.5, "VK_Slate": 0.5, "GK_Slate": -0.2}
const STONES := ["VK_Ashlar", "GK_Ashlar"]
const LIP_EDGE := 0.03
const TILE_EDGE := 0.07
const STONE_EDGE := 0.07
## Triangles of one bevelled block.
const BLOCK := 44
## A loose part of a covering with more triangles than this is no tile (the
## cone of a spire): it is not made flat.
const TILE_MOST := 16
## Surfaces lighter than this are left alone.
const LEAST := 250


## `mesh` with its plainer forms (itself, if it has nothing to simplify).
static func of(mesh: ArrayMesh) -> ArrayMesh:
	var forms := {}
	for s in mesh.get_surface_count():
		var material := mesh.surface_get_material(s)
		if material == null or mesh.surface_get_array_index_len(s) < LEAST * 3:
			continue
		var made := {}
		if material.resource_name in COVERINGS:
			made = _covering(mesh.surface_get_arrays(s), COVERINGS[material.resource_name])
		elif material.resource_name in STONES:
			made = _stones(mesh.surface_get_arrays(s))
		if not made.is_empty():
			forms[s] = made
	if forms.is_empty():
		return mesh
	var out := ArrayMesh.new()
	out.resource_name = mesh.resource_name
	for s in mesh.get_surface_count():
		var lods := _own(mesh, s)
		if forms.has(s):
			for edge: float in forms[s]:
				_put(lods, edge, forms[s][edge])
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, mesh.surface_get_arrays(s), [], lods,
				mesh.surface_get_format(s) & Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES)
		out.surface_set_material(s, mesh.surface_get_material(s))
		out.surface_set_name(s, mesh.surface_get_name(s))
	return out


## Puts the form `indices` at `edge` among `lods`, unless one no coarser is
## as light; those coarser yet no lighter go.
static func _put(lods: Dictionary, edge: float, indices: PackedInt32Array) -> void:
	for had: float in lods.keys():
		if had <= edge and (lods[had] as PackedInt32Array).size() <= indices.size():
			return
	for had: float in lods.keys():
		if had >= edge and (lods[had] as PackedInt32Array).size() >= indices.size():
			lods.erase(had)
	lods[edge] = indices


## The simplified forms surface `s` came with: {edge: indices}.
static func _own(mesh: ArrayMesh, s: int) -> Dictionary:
	var out := {}
	var wide := mesh.surface_get_array_len(s) > 65536
	for lod: Dictionary in RenderingServer.mesh_get_surface(mesh.get_rid(), s).get("lods", []):
		var bytes: PackedByteArray = lod["index_data"]
		var indices := PackedInt32Array()
		if wide:
			indices = bytes.to_int32_array()
		else:
			for k in bytes.size() / 2:
				indices.append(bytes.decode_u16(k * 2))
		out[float(lod["edge_length"])] = indices
	return out


static func _covering(arrays: Array, turned: float) -> Dictionary:
	var vertex: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	# Out of the roof: the mean of what faces up.
	var out := Vector3.ZERO
	for t in range(0, index.size(), 3):
		var n := _facing(vertex, index, t)
		if n.y > 0.0:
			out += n
	if out.length() < 1e-6:
		return {}
	out = out.normalized()
	var top := PackedInt32Array()
	for t in range(0, index.size(), 3):
		if _facing(vertex, index, t).normalized().dot(out) > turned:
			top.append_array([index[t], index[t + 1], index[t + 2]])
	# A tile's corners: its furthest vertices along and down the slope.
	var along := Vector3.RIGHT if absf(out.x) < 0.5 else Vector3.BACK
	var down := along.cross(out).normalized()
	along = out.cross(down).normalized()
	var flat := PackedInt32Array()
	for part: PackedInt32Array in _parts(vertex, index):
		if part.size() > TILE_MOST:
			return {}
		var corners := [-1, -1, -1, -1]
		var best := [-INF, -INF, -INF, -INF]
		var signs := [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]
		for t in part:
			if _facing(vertex, index, t).normalized().dot(out) < 0.5:
				continue
			for j in 3:
				var i := index[t + j]
				var at := Vector2(vertex[i].dot(along), vertex[i].dot(down))
				for c in 4:
					var far := at.dot(signs[c])
					if far > best[c]:
						best[c] = far
						corners[c] = i
		if corners[0] < 0:
			continue
		for three: Array in [[0, 1, 2], [0, 2, 3]]:
			_add(flat, vertex, corners[three[0]], corners[three[1]], corners[three[2]], out)
	return {LIP_EDGE: top, TILE_EDGE: flat} if flat.size() < top.size() else {LIP_EDGE: top}


static func _stones(arrays: Array) -> Dictionary:
	var vertex: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normal: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var out := PackedInt32Array()
	var made := false
	for part: PackedInt32Array in _parts(vertex, index):
		var block := _block(vertex, normal, index, part) if part.size() == BLOCK else PackedInt32Array()
		if block.is_empty():
			for t in part:
				block.append_array([index[t], index[t + 1], index[t + 2]])
		else:
			made = true
		out.append_array(block)
	return {STONE_EDGE: out} if made else {}


## The bevelled block `part` as 12 triangles, or nothing if it is not a
## block standing square.
static func _block(vertex: PackedVector3Array, normal: PackedVector3Array, index: PackedInt32Array, part: PackedInt32Array) -> PackedInt32Array:
	var used := {}
	var box := AABB(vertex[index[part[0]]], Vector3.ZERO)
	for t in part:
		for j in 3:
			used[index[t + j]] = true
			box = box.expand(vertex[index[t + j]])
	var out := PackedInt32Array()
	for axis in 3:
		for side: float in [-1.0, 1.0]:
			var face := Vector3.ZERO
			face[axis] = side
			var u := Vector3.ZERO
			u[(axis + 1) % 3] = 1.0
			var v := Vector3.ZERO
			v[(axis + 2) % 3] = 1.0
			var corners := [-1, -1, -1, -1]
			var best := [-INF, -INF, -INF, -INF]
			var signs := [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]
			for i: int in used:
				# On this face: at its depth, with its own normal if it has one.
				if absf(vertex[i][axis] - (box.end[axis] if side > 0.0 else box.position[axis])) > 0.004:
					continue
				var at := Vector2(vertex[i].dot(u), vertex[i].dot(v))
				for c in 4:
					var far := at.dot(signs[c]) + normal[i].dot(face) * 0.01
					if far > best[c]:
						best[c] = far
						corners[c] = i
			if corners[0] < 0 or vertex[corners[0]].distance_to(vertex[corners[2]]) < 0.01:
				return PackedInt32Array()
			for three: Array in [[0, 1, 2], [0, 2, 3]]:
				_add(out, vertex, corners[three[0]], corners[three[1]], corners[three[2]], face)
	return out if out.size() == 36 else PackedInt32Array()


## Adds a triangle to `to`, turned so that it faces `out`.
static func _add(to: PackedInt32Array, vertex: PackedVector3Array, a: int, b: int, c: int, out: Vector3) -> void:
	var n := (vertex[c] - vertex[a]).cross(vertex[b] - vertex[a])
	if n.length() < 1e-7:
		return
	to.append_array([a, b, c] if n.dot(out) > 0.0 else [a, c, b])


## Where triangle `t` faces, as long as twice its area.
static func _facing(vertex: PackedVector3Array, index: PackedInt32Array, t: int) -> Vector3:
	var a := vertex[index[t]]
	return (vertex[index[t + 2]] - a).cross(vertex[index[t + 1]] - a)


## The loose parts: for each, where its triangles start in `index`.
static func _parts(vertex: PackedVector3Array, index: PackedInt32Array) -> Array:
	var at := {}
	var up := PackedInt32Array()
	var point := PackedInt32Array()
	point.resize(vertex.size())
	for i in vertex.size():
		var key := Vector3i((vertex[i] * 5000.0).round())
		if not at.has(key):
			at[key] = up.size()
			up.append(up.size())
		point[i] = at[key]
	for t in range(0, index.size(), 3):
		var r := _root(up, point[index[t]])
		for j: int in [1, 2]:
			up[_root(up, point[index[t + j]])] = r
	var parts := {}
	for t in range(0, index.size(), 3):
		var r := _root(up, point[index[t]])
		if not parts.has(r):
			parts[r] = PackedInt32Array()
		parts[r].append(t)
	return parts.values()


static func _root(up: PackedInt32Array, i: int) -> int:
	while up[i] != i:
		i = up[i]
	return i
