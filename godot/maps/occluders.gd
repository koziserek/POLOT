extends RefCounted
## Occluders for occlusion culling, worked out from what is solid in a map.
##
## With `rendering/occlusion_culling/use_occlusion_culling` on, Godot draws
## nothing that is wholly hidden behind an occluder from the camera (the
## camera's pass only: the sun's shadow passes still draw everything). The
## occluder stands for the map's solids, as the drone feels them
## (`main.gd`'s `_add_colliders`: every mesh, or its `collision_faces`, not
## in the group "no_collision"), cut into square columns and merged into a
## few large faces by `OccluderBuilder.solid_columns()` (Rust,
## `polot_core::occluder`). It is never larger than the solid: a column's
## slab is kept only where no surface passes through it and it is closed
## above and below, so openings (gates, galleries, arrow loops, windows,
## arcades) stay open and thin or open things give nothing.
##
## Hidden solids stand in for something drawn round them (the greybox's
## house blocks under the bought kits' houses, the kit towers' blocks, tree
## trunks): those are taken box by box and shrunk by `STAND_IN_MARGIN` first,
## in case what is drawn is a little smaller. A hidden mesh that is not
## made of boxes is left out.
##
## Used by citadel.gd at load (the generated citadels) and by
## `tools/build_citadel_v2_occluders.gd` for Citadel v2.

## How far a hidden stand-in's box is shrunk on each side and at the top, m.
const STAND_IN_MARGIN := 0.4
## Meshes that are ground: solid all the way down even with nothing under
## them.
const GROUND_NAMES := ["rock", "paving"]
## Column size and height step, m.
const CELL := 1.0
const STEP := 0.25
## Slabs thinner than this are left out, m.
const MIN_HEIGHT := 1.0


## The occluder for the solids under `root` within `area` (x, z, in
## `root`'s space), skipping stand-in boxes whose middle is within 2.5 m
## (x, z) of a point of `skip` (lots that are no longer what the block was).
static func build(root: Node3D, area: Rect2, skip: Array = [], floor := -80.0, cell := CELL, step := STEP) -> ArrayOccluder3D:
	var started := Time.get_ticks_msec()
	var faces := PackedVector3Array()
	var ground := PackedByteArray()
	_gather(root, Transform3D.IDENTITY, area, skip, faces, ground, true)
	var gathered := Time.get_ticks_msec()
	var out: Dictionary = ClassDB.class_call_static("OccluderBuilder", "solid_columns", faces, ground, area, cell, step, MIN_HEIGHT, floor)
	var occluder := ArrayOccluder3D.new()
	occluder.set_arrays(out["vertices"], out["indices"])
	print("occluders: %d solid triangles (gathered in %d ms) -> %d occluder triangles in %d ms" % [faces.size() / 3, gathered - started, out["indices"].size() / 3, Time.get_ticks_msec() - gathered])
	return occluder


## Add the occluder for `root` as an OccluderInstance3D child named
## "Occluders", unless occlusion culling is off in the project settings or
## the Rust library (which works it out) is missing.
static func add_to(root: Node3D, area: Rect2, skip: Array = []) -> OccluderInstance3D:
	if not ProjectSettings.get_setting("rendering/occlusion_culling/use_occlusion_culling", false) or not ClassDB.class_exists("OccluderBuilder"):
		return null
	var inst := OccluderInstance3D.new()
	inst.name = "Occluders"
	inst.occluder = build(root, area, skip)
	inst.set_script(preload("res://maps/occluder_switch.gd"))
	inst.set("area", area)
	root.add_child(inst)
	return inst


static func _gather(node: Node, xf: Transform3D, area: Rect2, skip: Array, faces: PackedVector3Array, ground: PackedByteArray, shown: bool) -> void:
	if node.is_in_group("no_collision"):
		return
	if node is Node3D:
		xf = xf * (node as Node3D).transform
		shown = shown and (node as Node3D).visible
	var tris := PackedVector3Array()
	if node.has_meta("collision_faces"):
		tris = node.get_meta("collision_faces")
	elif node is MeshInstance3D and (node as MeshInstance3D).mesh:
		tris = (node as MeshInstance3D).mesh.get_faces()
	if not tris.is_empty():
		var box: Rect2
		if node.has_meta("collision_faces"):
			box = _bounds(tris, xf)
		else:
			var b := xf * (node as MeshInstance3D).mesh.get_aabb()
			box = Rect2(b.position.x, b.position.z, b.size.x, b.size.z)
		if box.intersects(area, true):
			if not shown and node is MeshInstance3D:
				tris = _shrunk_boxes(tris, xf, skip)
			else:
				tris = xf * tris
			faces.append_array(tris)
			var flag := 1 if String(node.name) in GROUND_NAMES else 0
			var flags := PackedByteArray()
			flags.resize(tris.size() / 3)
			flags.fill(flag)
			ground.append_array(flags)
	for child in node.get_children():
		_gather(child, xf, area, skip, faces, ground, shown)


static func _bounds(tris: PackedVector3Array, xf: Transform3D) -> Rect2:
	var lo := Vector2(INF, INF)
	var hi := -lo
	for p in tris:
		var q := xf * p
		lo = lo.min(Vector2(q.x, q.z))
		hi = hi.max(Vector2(q.x, q.z))
	return Rect2(lo, hi - lo)


## A hidden mesh made of boxes (12 triangles each, upright), each shrunk by
## STAND_IN_MARGIN at its sides and top, in `xf`'s space; boxes that are not
## upright rectangles, or stand on a lot of `skip`, are left out.
static func _shrunk_boxes(tris: PackedVector3Array, xf: Transform3D, skip: Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	if tris.size() % 36 != 0:
		return out
	for start in range(0, tris.size(), 36):
		var corners := {}
		for i in 36:
			var p := xf * tris[start + i]
			corners[p.snapped(Vector3.ONE * 0.001)] = p
		if corners.size() != 8:
			continue
		var pts: Array = corners.values()
		pts.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.y < b.y)
		var low: Array = pts.slice(0, 4)
		var y0: float = low[0].y
		var y1: float = pts[7].y
		if absf(low[3].y - y0) > 0.01 or absf(pts[4].y - y1) > 0.01 or y1 - y0 < 0.5:
			continue
		var c := Vector3.ZERO
		for p: Vector3 in low:
			c += p / 4.0
		var on_lot := false
		for lot: Vector3 in skip:
			on_lot = on_lot or Vector2(lot.x - c.x, lot.z - c.z).length() < 2.5
		if on_lot:
			continue
		var p0: Vector3 = low[0]
		var others: Array = low.slice(1)
		others.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.distance_to(p0) < b.distance_to(p0))
		var a := (others[0] - p0) as Vector3
		var b := (others[1] - p0) as Vector3
		if a.length() < 2.0 * STAND_IN_MARGIN + 0.1 or b.length() < 2.0 * STAND_IN_MARGIN + 0.1 or absf(a.normalized().dot(b.normalized())) > 0.02:
			continue
		var ha := a.length() * 0.5 - STAND_IN_MARGIN
		var hb := b.length() * 0.5 - STAND_IN_MARGIN
		var ua := a.normalized()
		var ub := b.normalized()
		for i in 36:
			var p := xf * tris[start + i]
			var d := p - c
			var y := p.y
			if y > y0 + 0.01:
				y -= STAND_IN_MARGIN
			var q := Vector3(c.x, y, c.z) + ua * signf(d.dot(ua)) * ha + ub * signf(d.dot(ub)) * hb
			out.append(q)
	return out
