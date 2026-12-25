extends RefCounted
## How the citadel's bought-kit pieces are drawn with distance, set up as the
## map loads: on Citadel v2 (its `Dressing/Kit_*` nodes, as saved in the
## scene and as edited there) and on the generated citadels (what
## `citadel_kits.gd` makes). Nothing here is saved: the scene stays as the
## editor shows it, and this runs again on every load.
##
## The kits place every piece (a 2 m length of wall, a roof slope, a
## lantern) as one instance of a MultiMesh per piece and square of ground,
## some fifteen thousand of them over the city, each drawn as one call per
## material of its piece. Close to, that is what shows the pieces whole;
## further off the same squares are drawn as one mesh per material,
## baked from the pieces as the map loads (`MeshMerge`, in the game's
## library), which is a few calls a square instead of a hundred.
##
## - Houses (`Kit_houses`): the pieces whole up to `HOUSE_NEAR`; past it the
##   pared-down pieces (`citadel_kits.gd`, `_far_mesh`) baked together per
##   square. The two cross-fade over `HOUSE_FADE` either side, dithered
##   (`dither_fade.gd`: never drawn see-through, as Godot's own fade is), so
##   no house ever appears or vanishes: it only goes from one form to the
##   other.
## - Small things (`Kit_props`, and on v2 its woodwork's kit pieces,
##   `Woodwork/Kit`, with them): whole up to `PROP_NEAR`, then baked per
##   square at the detail Godot would draw them at that distance, fading out
##   at `PROP_FAR`. Only things taller or wider than `PROP_SHADOW_SIZE` cast
##   a shadow (a cart, a stall, a haystack; not a flower, a lantern, ivy on
##   a wall), and baked ones only when bigger than `PROP_FAR_SHADOW_SIZE`.
## - Trees (`Kit_trees`): as they were, but faded out at their reach.
##
## The whole houses' heaviest pieces also get plainer forms of their own
## (kit_spare.gd).
##
## The houses' shadows are cast by plain shapes of their own, drawn for the
## shadow only (`citadel_kits.gd`: a box and a roof per house, one mesh per
## 64 m square and tier of the city, some six hundred of them). They are put
## together here into one mesh per `SHADE_CELL` square (`_shades`): the same
## triangles in far fewer draws, each of which costs the processor more than
## the handful of triangles in it costs the graphics card.
##
## POLOT_NO_KIT_LOD=1 leaves everything as it was saved, to compare.

## Houses: whole within this (m, to the middle of a square of pieces), then
## baked; the cross-fade runs `HOUSE_FADE` either side of it. The whole
## pieces are the heaviest thing drawn: through the cross-fade both forms
## are drawn (opaque, dithered), so it ends where the whole pieces ended
## when Godot's own fade drew them see-through (200 m), and is short.
const HOUSE_NEAR := 190.0
const HOUSE_FADE := 10.0
## Small things: whole within PROP_NEAR, baked out to PROP_FAR.
const PROP_NEAR := 90.0
const PROP_FADE := 15.0
const PROP_FAR := 400.0
const PROP_FAR_FADE := 30.0
## Small things under PROP_BAKE_SIZE (m, the longest side as placed) are
## not baked: they fade out where they are about 4 pixels across
## (PROP_PIXELS_REACH metres of distance per metre of size), within
## PROP_SMALL_MIN and PROP_SMALL_MAX.
const PROP_BAKE_SIZE := 1.5
const PROP_PIXELS_REACH := 250.0
const PROP_SMALL_MIN := 40.0
const PROP_SMALL_MAX := 150.0
## The baked ones are simplified as far as edges of this many pixels.
const PROP_ERROR_PIXELS := 2.0
## Sizes (m, the longest side of the thing as placed) above which small
## things cast a shadow, whole and baked.
const PROP_SHADOW_SIZE := 1.4
const PROP_FAR_SHADOW_SIZE := 2.5
## The houses' shadow shapes are put together by squares of this many metres
## of ground (by where their middles are). Bigger squares are fewer draws,
## but each is then drawn in more of the sun's shadow ranges than it casts
## into. POLOT_SHADE_CELL=0 leaves them as they were saved, to compare.
static var SHADE_CELL := float(OS.get_environment("POLOT_SHADE_CELL")) if OS.has_environment("POLOT_SHADE_CELL") else 128.0
## Trees fade out over this either side of their reach.
const TREE_FADE := 60.0
## The layers of small kit pieces, under the dressing: v2's own props and
## the kit pieces of its woodwork (citadel_v2_woodwork.gd), set up together,
## so that a square's pieces of both are baked into one.
const PROP_LAYERS := ["Kit_props", "Woodwork/Kit"]
## The dressing's other ranged layers (and House_*): faded over this part of
## their range, at least CLUTTER_FADE_MIN m.
const CLUTTER := ["Street_life", "Wall_openings", "Works", "Ramparts", "Woodwork"]
const CLUTTER_FADE := 0.08
const CLUTTER_FADE_MIN := 15.0
## Baked small things get simpler forms of their own for distances 1, 2, 4
## ... times where the square first shows.
const LEVELS := 4
## Pixels of the pictures of the shared far material (maps/shaders/kit_far.gdshader).
const ATLAS_SIZE := 512
## The picture the baked detail is chosen for: Godot picks a simpler form
## of a mesh when its edges would be under `mesh_lod_threshold` pixels
## (1); this is the size of a pixel per metre of distance at 3840 pixels
## across and the game's 95 degree (vertical) view, the finest it is seen.
const PIXEL_PER_M := 2.0 * 1.94 / 3840.0


const DitherFade := preload("res://maps/dither_fade.gd")
const KitSpare := preload("res://maps/kit_spare.gd")
const NightWindows := preload("res://maps/night_windows.gd")

## By night (citadel_v2_night.gd sets it before v2 loads its kits): window
## glass is kept out of the far squares' shared material, and each glass
## part's copies are baked in groups by whether their window is lit, the
## state in their vertices' colour (night_windows.gd).
static var night_glass := false

static var ATLAS := not OS.has_environment("POLOT_KIT_NO_ATLAS")
## The far squares of houses can get simpler forms of their own for further
## off (`_far_levels`, POLOT_FAR_LODS=1). Measured on Citadel v2 at 4K:
## keel360 190.6 -> 196.1 fps, walls +1.5 %, streets even (the far squares
## are not what limits the frame), for 5 s more loading: off.
static var FAR_LODS := OS.has_environment("POLOT_FAR_LODS")
## While true, `_bake` keeps what it built each surface from on the mesh
## instance (metadata "bake_surfaces": [[arrays, material], ...]).
static var _keep_arrays := false
static func enabled() -> bool:
	return not OS.has_environment("POLOT_NO_KIT_LOD") and ClassDB.class_exists("MeshMerge")


## Set up the kit layers under `dressing` (the map's "Dressing" node).
static func apply(dressing: Node) -> void:
	if dressing == null or not enabled():
		return
	var t0 := Time.get_ticks_msec()
	var houses := dressing.get_node_or_null("Kit_houses")
	if houses != null and not houses.has_meta("kit_lod"):
		houses.set_meta("kit_lod", true)
		_houses(houses)
		_shades(houses)
	var props: Array[Node] = []
	for path: String in PROP_LAYERS:
		var layer := dressing.get_node_or_null(path)
		if layer != null and not layer.has_meta("kit_lod"):
			layer.set_meta("kit_lod", true)
			props.append(layer)
	if not props.is_empty():
		_props(props)
	var trees := dressing.get_node_or_null("Kit_trees")
	if trees != null:
		for node in trees.find_children("*", "GeometryInstance3D", true, false):
			var g := node as GeometryInstance3D
			if g.visibility_range_end > 0.0:
				if OS.has_environment("POLOT_NO_IMPOSTORS"):
					# Dithered, as the rest. With their pictures far off
					# (tree_impostors.gd) the fade is set there, after the
					# pictures are taken: set here, the pictures' materials
					# would change under it (Godot then gives each node's
					# fade values their room again).
					DitherFade.setup(g, DitherFade.out_at(g.visibility_range_end, TREE_FADE))
				else:
					g.visibility_range_end_margin = TREE_FADE
					g.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	# The other small things (awnings, dirt by the doors, street life, the
	# openings in the walls, the works) and the ramparts' near and far forms
	# keep their ranges but fade at them instead of popping.
	for child in dressing.get_children():
		if String(child.name).match("House_*") or child.name in CLUTTER:
			_fade(child)
	print("kit_lod: kit layers set up in %d ms" % [Time.get_ticks_msec() - t0])


## Every ranged node under `layer` fades over CLUTTER_FADE of its range
## (at least CLUTTER_FADE_MIN m) either side of each end, dithered. A
## begin and an end at the same distance (a near and a far form) then
## cross-fade.
static func _fade(layer: Node) -> void:
	var nodes: Array = layer.find_children("*", "GeometryInstance3D", true, false)
	if layer is GeometryInstance3D:
		nodes.append(layer)
	for node: GeometryInstance3D in nodes:
		if node.visibility_range_fade_mode != GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED or node.has_meta("dither"):
			continue
		if node.get_parent().has_meta("kit_lod"):
			# Kit pieces in a layer of their own (the woodwork's): set up
			# with the props.
			continue
		var begin := node.visibility_range_begin
		var end := node.visibility_range_end
		if begin <= 0.0 and end <= 0.0:
			continue
		var band := Vector4.ZERO
		if begin > 0.0:
			var half := maxf(begin * CLUTTER_FADE, CLUTTER_FADE_MIN) * 0.5
			band = DitherFade.in_at(begin, half)
		if end > 0.0:
			var half := maxf(end * CLUTTER_FADE, CLUTTER_FADE_MIN) * 0.5
			band.z = end - half
			band.w = end + half
		# A far form fades from the same middle as its near form ("X" and
		# "X_far"), so that the two leave out opposite pixels.
		var partner := node
		if String(node.name).ends_with("_far"):
			var near := node.get_parent().get_node_or_null(NodePath(String(node.name).trim_suffix("_far"))) as GeometryInstance3D
			if near != null:
				partner = near
		node.set_meta("dither", true)
		DitherFade.setup(node, band, _middle(partner))


# --- Houses -------------------------------------------------------------------

static func _houses(group: Node) -> void:
	# Squares of ground: the near and far multimeshes of one hang from the
	# same point, its middle.
	var squares := {}
	var near: Array[MultiMeshInstance3D] = []
	for node in group.get_children():
		var mmi := node as MultiMeshInstance3D
		if mmi == null or mmi.multimesh == null or mmi.multimesh.mesh == null:
			continue
		if mmi.visibility_range_begin > 0.0:
			var key := Vector3i((mmi.position * 4.0).round())
			if not squares.has(key):
				squares[key] = []
			squares[key].append(mmi)
		else:
			near.append(mmi)
	# One material for all the far pieces' materials.
	var atlas := _atlas(_materials_of(squares)) if ATLAS else {}
	var cache := {}
	var baked_all: Array[MeshInstance3D] = []
	_keep_arrays = FAR_LODS
	# What goes into each square on this thread; the merging and the meshes
	# on the worker threads, all squares at once (`_build_all`).
	var jobs: Array = []
	for key: Vector3i in squares:
		var list: Array = squares[key]
		var first := list[0] as MultiMeshInstance3D
		var job := _gather(list, first.get_parent() as Node3D, cache, PackedFloat32Array(), func(_m): return true, atlas)
		if job.is_empty():
			continue
		job["name"] = "Far_%d_%d_%d" % [key.x, key.y, key.z]
		job["list"] = list
		jobs.append(job)
	_build_all(jobs)
	for job: Dictionary in jobs:
		var baked := _instance(job)
		if baked == null:
			continue
		baked.name = job["name"]
		baked.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		(job["parent"] as Node3D).add_child(baked)
		baked_all.append(baked)
		for mmi: MultiMeshInstance3D in job["list"]:
			mmi.queue_free()
	_keep_arrays = false
	if FAR_LODS:
		_far_levels(baked_all)
	for baked in baked_all:
		DitherFade.setup(baked, DitherFade.in_at(HOUSE_NEAR, HOUSE_FADE))
	# Faded out from the middle of their square, as the baked squares fade
	# in; after baking, which reads their materials as the kits made them.
	# Plainer forms in the whole pieces' own meshes, for further off.
	var spare := {}
	for mmi in near:
		var whole := mmi.multimesh.mesh as ArrayMesh
		if whole != null and not OS.has_environment("POLOT_NO_KIT_SPARE"):
			if not spare.has(whole):
				spare[whole] = KitSpare.of(whole)
			mmi.multimesh.mesh = spare[whole]
		DitherFade.setup(mmi, DitherFade.out_at(HOUSE_NEAR, HOUSE_FADE))


## The shadow shapes under `group` (mesh instances drawn for their shadow
## only, with no range, no material and nothing else of their own) put
## together by squares of `SHADE_CELL` metres: one mesh instance per square
## holding the triangles of all of them, where they stood. Only their
## places are kept: a shadow needs nothing else.
static func _shades(group: Node) -> void:
	if SHADE_CELL <= 0.0:
		return
	var t0 := Time.get_ticks_msec()
	var cells := {}
	var shapes := 0
	for node in group.get_children():
		var mi := node as MeshInstance3D
		if mi == null or mi.mesh == null or mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY \
				or mi.visibility_range_begin > 0.0 or mi.visibility_range_end > 0.0 or mi.material_override != null \
				or mi.get_child_count() > 0 or mi.get_script() != null or not mi.visible or mi.skin != null:
			continue
		var plain := true
		for s in mi.mesh.get_surface_count():
			if mi.mesh.surface_get_material(s) != null or mi.get_surface_override_material(s) != null \
					or mi.mesh.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
				plain = false
		if not plain:
			continue
		var middle := (mi.transform * mi.get_aabb()).get_center()
		# Shapes with different settings are kept apart.
		var key := [floori(middle.x / SHADE_CELL), floori(middle.z / SHADE_CELL), mi.layers, mi.lod_bias, mi.extra_cull_margin, mi.gi_mode]
		if not cells.has(key):
			cells[key] = []
		cells[key].append(mi)
		shapes += 1
	var made := 0
	for key: Array in cells:
		var list: Array = cells[key]
		if list.size() < 2:
			continue
		var points := PackedVector3Array()
		for mi: MeshInstance3D in list:
			var xf := mi.transform
			var flip := xf.basis.determinant() < 0.0
			var same := xf.is_equal_approx(Transform3D.IDENTITY)
			for s in mi.mesh.get_surface_count():
				var arrays := mi.mesh.surface_get_arrays(s)
				var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				var index: Variant = arrays[Mesh.ARRAY_INDEX]
				var corners := PackedVector3Array()
				if index != null and (index as PackedInt32Array).size() > 0:
					for i: int in index:
						corners.append(vertices[i])
				else:
					corners = vertices
				if not same:
					corners = xf * corners
				if flip:
					for t in corners.size() / 3:
						var c := corners[t * 3 + 1]
						corners[t * 3 + 1] = corners[t * 3 + 2]
						corners[t * 3 + 2] = c
				points.append_array(corners)
		if points.is_empty():
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = points
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var first := list[0] as MeshInstance3D
		var shade := MeshInstance3D.new()
		shade.name = "Shade_%d_%d" % [key[0], key[1]]
		shade.mesh = mesh
		shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		shade.layers = first.layers
		shade.lod_bias = first.lod_bias
		shade.extra_cull_margin = first.extra_cull_margin
		shade.gi_mode = first.gi_mode
		group.add_child(shade, true)
		made += 1
		for mi: MeshInstance3D in list:
			group.remove_child(mi)
			mi.queue_free()
	print("kit_lod: %d shadow shapes in %d squares of %d m, %d ms" % [shapes, made, int(SHADE_CELL), Time.get_ticks_msec() - t0])


## Simpler forms for the far squares of houses (each square is the same
## triangles at 200 m and at 2 km without them): Godot's own simplifier
## (ImporterMesh.generate_lods, as on import) over every surface, on the
## worker threads (some 17 s of work on one), from the arrays `_bake` kept;
## then each square's mesh is made again with them. Godot picks a form by
## the size of its triangles on screen, as for any mesh.
static func _far_levels(squares: Array[MeshInstance3D]) -> void:
	var t0 := Time.get_ticks_msec()
	var jobs: Array = []
	var results: Array = []
	for mi in squares:
		jobs.append(mi.get_meta("bake_surfaces", []))
		results.append([])
		mi.remove_meta("bake_surfaces")
	var task := WorkerThreadPool.add_group_task(func(i: int) -> void:
		var im := ImporterMesh.new()
		for surface: Array in jobs[i]:
			im.add_surface(Mesh.PRIMITIVE_TRIANGLES, surface[0])
		im.generate_lods(25.0, 60.0, [])
		var out: Array = results[i]
		for s in im.get_surface_count():
			var lods := {}
			for l in im.get_surface_lod_count(s):
				lods[im.get_surface_lod_size(s, l)] = im.get_surface_lod_indices(s, l)
			out.append(lods), jobs.size())
	WorkerThreadPool.wait_for_group_task_completion(task)
	var levels := 0
	for i in squares.size():
		var mesh := ArrayMesh.new()
		var lods: Array = results[i]
		for s in (jobs[i] as Array).size():
			var surface: Array = jobs[i][s]
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, surface[0], [], lods[s] if s < lods.size() else {}, Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES)
			mesh.surface_set_material(s, surface[1])
			levels += (lods[s] as Dictionary).size() if s < lods.size() else 0
		squares[i].mesh = mesh
	print("kit_lod: simpler forms for %d far squares (%d levels) in %d ms" % [squares.size(), levels, Time.get_ticks_msec() - t0])


# --- Small things ---------------------------------------------------------------

static func _props(groups: Array[Node]) -> void:
	var squares := {}
	# [node, band]: set up after baking, which reads their materials as the
	# kits made them.
	var fades: Array = []
	var children: Array[Node] = []
	for group in groups:
		children.append_array(group.get_children())
	for node in children:
		var mmi := node as MultiMeshInstance3D
		if mmi == null or mmi.multimesh == null or mmi.multimesh.mesh == null:
			continue
		var size := _placed_size(mmi)
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if size >= PROP_SHADOW_SIZE \
				else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if size < PROP_BAKE_SIZE and not _lit(mmi.multimesh.mesh):
			# Small enough to leave out once it is a few pixels across.
			var reach := clampf(size * PROP_PIXELS_REACH, PROP_SMALL_MIN, PROP_SMALL_MAX)
			fades.append([mmi, Vector4(0.0, 0.0, reach * 0.85, reach)])
			continue
		mmi.set_meta("kit_size", size)
		fades.append([mmi, DitherFade.out_at(PROP_NEAR, PROP_FADE)])
		var key := Vector3i((mmi.position * 4.0).round())
		if not squares.has(key):
			squares[key] = []
		squares[key].append(mmi)
	var atlas := _atlas(_materials_of(squares)) if ATLAS else {}
	var cache := {}
	var jobs: Array = []
	for key: Vector3i in squares:
		var list: Array = squares[key]
		var parent := (list[0] as Node).get_parent() as Node3D
		# Baked at about the detail Godot gives them where the baked square
		# first shows, then simpler further off.
		var seen_from := maxf(PROP_NEAR - PROP_FADE - _radius(list) * 0.5, 20.0)
		var edges := PackedFloat32Array()
		for k in LEVELS:
			edges.append(seen_from * PIXEL_PER_M * PROP_ERROR_PIXELS * pow(2.0, k))
		for casting in [false, true]:
			var job := _gather(list, parent, cache, edges,
					func(m: MultiMeshInstance3D) -> bool: return (float(m.get_meta("kit_size")) >= PROP_FAR_SHADOW_SIZE) == casting, atlas)
			if job.is_empty():
				continue
			job["name"] = "Far_%d_%d_%d%s" % [key.x, key.y, key.z, "_casting" if casting else ""]
			job["casting"] = casting
			jobs.append(job)
	_build_all(jobs)
	for job: Dictionary in jobs:
		var baked := _instance(job)
		if baked == null:
			continue
		baked.name = job["name"]
		baked.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if job["casting"] \
				else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		(job["parent"] as Node3D).add_child(baked)
		DitherFade.setup(baked, DitherFade.in_at(PROP_NEAR, PROP_FADE, PROP_FAR, PROP_FAR_FADE))
	for fade: Array in fades:
		DitherFade.setup(fade[0], fade[1])


## The middle of `node`'s box, in the world.
static func _middle(node: GeometryInstance3D) -> Vector3:
	return (node.global_transform * node.get_aabb()).get_center()


## {material key: material} of every surface of the multimeshes in
## `squares` (lists of them).
static func _materials_of(squares: Dictionary) -> Dictionary:
	var materials := {}
	for key: Variant in squares:
		for mmi: MultiMeshInstance3D in squares[key]:
			var mesh := mmi.multimesh.mesh
			for s in mesh.get_surface_count():
				var material := mmi.material_override if mmi.material_override else mesh.surface_get_material(s)
				materials[_material_key(material)] = material
	return materials


## Whether a mesh has a surface that lights up at dusk (a lantern's glass):
## seen from far off then, so never left out.
static func _lit(mesh: Mesh) -> bool:
	for s in mesh.get_surface_count():
		var shaded := mesh.surface_get_material(s) as ShaderMaterial
		if shaded != null and shaded.shader != null:
			for uniform: Dictionary in shaded.shader.get_shader_uniform_list():
				if uniform["name"] == "lamp":
					return true
	return false


## The longest side of a multimesh's mesh as its first instance is scaled.
static func _placed_size(mmi: MultiMeshInstance3D) -> float:
	var mm := mmi.multimesh
	var box := mm.mesh.get_aabb()
	var scale := mm.get_instance_transform(0).basis.get_scale() if mm.instance_count > 0 else Vector3.ONE
	var s := box.size * scale.abs()
	return maxf(s.x, maxf(s.y, s.z))


## How far the farthest piece of `list` stands from their middle (m).
static func _radius(list: Array) -> float:
	var box := AABB()
	var first := true
	for mmi: MultiMeshInstance3D in list:
		var b: AABB = mmi.transform * mmi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box.size.length() * 0.5


# --- Baking ---------------------------------------------------------------------

## One MeshInstance3D drawing what the multimeshes of `list` that `take`
## accepts draw, one surface per material, standing where the first of them
## stands (not yet added to the tree). With `edges` (m, growing), each
## surface is baked at the simplest of its simpler forms whose edges are
## under `edges[0]` (as Godot picks them), and the baked mesh gets simpler
## forms of its own for the others; without, at full detail. Null if nothing
## was taken.
static func _bake(list: Array, parent: Node3D, cache: Dictionary, edges: PackedFloat32Array, take: Callable, atlas := {}) -> MeshInstance3D:
	var job := _gather(list, parent, cache, edges, take, atlas)
	if job.is_empty():
		return null
	_build(job)
	return _instance(job)


## `_bake` in three steps, so that many squares are baked at once: what of
## `list` goes into the square, by material (on the main thread: it reads
## the nodes); empty if nothing was taken.
static func _gather(list: Array, parent: Node3D, cache: Dictionary, edges: PackedFloat32Array, take: Callable, atlas := {}) -> Dictionary:
	var origin := (list[0] as MultiMeshInstance3D).position
	var by_material := {}
	var order: Array = []
	for mmi: MultiMeshInstance3D in list:
		if not take.call(mmi):
			continue
		var mm := mmi.multimesh
		if mm.transform_format != MultiMesh.TRANSFORM_3D or mm.use_colors or mm.use_custom_data:
			continue
		var xforms := mm.buffer
		if mm.visible_instance_count >= 0:
			xforms = xforms.slice(0, mm.visible_instance_count * 12)
		var frame := Transform3D(mmi.basis, mmi.position - origin)
		var mesh := mm.mesh
		for s in mesh.get_surface_count():
			var material: Material = mmi.material_override if mmi.material_override else mesh.surface_get_material(s)
			var surface := _surface(mesh, s, edges, cache)
			if surface.is_empty():
				continue
			var key: Variant = _material_key(material)
			if night_glass and NightWindows.is_glass(material):
				# Baked with the far night material (the state from the
				# vertices' colour).
				material = NightWindows.night_material(material, true)
				key = _material_key(material)
				var to_world := parent.global_transform * Transform3D(mmi.basis, mmi.position)
				if not by_material.has(key):
					by_material[key] = [material, []]
					order.append(key)
				for group: Array in NightWindows.split(xforms, 12, to_world):
					var lit_part := surface.duplicate()
					lit_part["xforms"] = group[0]
					lit_part["frame"] = frame
					lit_part["color"] = group[1]
					by_material[key][1].append(lit_part)
				continue
			var part := surface.duplicate()
			part["xforms"] = xforms
			part["frame"] = frame
			if atlas.has(key):
				# Drawn with the shared material: which of its materials
				# this is goes with every vertex.
				part["color"] = Color(float(atlas[key]) / 255.0, 0.0, 0.0)
				key = "atlas"
				material = atlas["material"]
			if not by_material.has(key):
				by_material[key] = [material, []]
				order.append(key)
			by_material[key][1].append(part)
	if order.is_empty():
		return {}
	return {"origin": origin, "parent": parent, "order": order, "by_material": by_material, "edges": edges}


## Then the merged mesh of a gathered square (`job["mesh"]`, null if it came
## to nothing) from its merged surfaces (`job["merged"]`, one Dictionary
## per material in `job["order"]`, from MeshMerge): touches no node and
## calls nothing of the Rust library, so it runs on the worker threads.
static func _build(job: Dictionary) -> void:
	if not job.has("merged"):
		var merged_list: Array = []
		for key: Variant in job["order"]:
			merged_list.append(ClassDB.class_call_static("MeshMerge", "merge", job["by_material"][key][1]))
		job["merged"] = merged_list
	var order: Array = job["order"]
	var by_material: Dictionary = job["by_material"]
	var edges: PackedFloat32Array = job["edges"]
	var out := ArrayMesh.new()
	var kept: Array = []
	for n in order.size():
		var key: Variant = order[n]
		var merged: Dictionary = job["merged"][n]
		if (merged["index"] as PackedInt32Array).is_empty():
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = merged["vertex"]
		arrays[Mesh.ARRAY_NORMAL] = merged["normal"]
		if not (merged["tangent"] as PackedFloat32Array).is_empty():
			arrays[Mesh.ARRAY_TANGENT] = merged["tangent"]
		if not (merged["uv"] as PackedVector2Array).is_empty():
			arrays[Mesh.ARRAY_TEX_UV] = merged["uv"]
		if not (merged["color"] as PackedColorArray).is_empty():
			arrays[Mesh.ARRAY_COLOR] = merged["color"]
		arrays[Mesh.ARRAY_INDEX] = merged["index"]
		var lods := {}
		var levels: Array = merged["lods"]
		for k in levels.size():
			if (levels[k] as PackedInt32Array).size() < (merged["index"] as PackedInt32Array).size():
				lods[edges[k + 1]] = levels[k]
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], lods, Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES)
		out.surface_set_material(out.get_surface_count() - 1, by_material[key][0])
		if _keep_arrays:
			kept.append([arrays, by_material[key][0]])
	job["mesh"] = out if out.get_surface_count() > 0 else null
	job["kept"] = kept
	job.erase("merged")


## Every gathered square of `jobs` built: all merged at once by MeshMerge
## (over the CPU's cores, in Rust), then the meshes made on the worker
## threads (`_build`).
static func _build_all(jobs: Array) -> void:
	var parts: Array = []
	for job: Dictionary in jobs:
		for key: Variant in job["order"]:
			parts.append(job["by_material"][key][1])
	var merged: Array = ClassDB.class_call_static("MeshMerge", "merge_many", parts)
	var at := 0
	for job: Dictionary in jobs:
		var n: int = (job["order"] as Array).size()
		job["merged"] = merged.slice(at, at + n)
		at += n
	# The meshes on the worker threads; not with the headless renderer
	# (tools run so), whose storage is not safe to fill from many threads
	# at once (it crashed the racing-line planner): there one by one.
	if DisplayServer.get_name() == "headless":
		for job: Dictionary in jobs:
			_build(job)
		return
	var task := WorkerThreadPool.add_group_task(func(i: int) -> void: _build(jobs[i]), jobs.size())
	WorkerThreadPool.wait_for_group_task_completion(task)


## Last, on the main thread: the MeshInstance3D drawing a built square,
## standing where its first piece stands (not yet added to the tree).
static func _instance(job: Dictionary) -> MeshInstance3D:
	if job.get("mesh") == null:
		return null
	var inst := MeshInstance3D.new()
	inst.mesh = job["mesh"]
	inst.position = job["origin"]
	if _keep_arrays:
		inst.set_meta("bake_surfaces", job["kept"])
	return inst


## One material for many of the kits' materials (`shaders/kit_far.gdshader`),
## for a far square to be one draw: {material key: its number, "material":
## the ShaderMaterial}. Materials it cannot stand for (not a plain
## StandardMaterial3D, see-through, or with pictures in a format the others
## are not) are left out and keep their own.
static func _atlas(materials: Dictionary) -> Dictionary:
	var layers := {"albedo": [], "normal": [], "rough": []}
	var seen := {"albedo": {}, "normal": {}, "rough": {}}
	var formats := {"albedo": -1, "normal": -1, "rough": -1}
	var tint := PackedVector4Array()
	var values := PackedVector4Array()
	var which := PackedVector4Array()
	var rough_channel := PackedVector4Array()
	var metal_channel := PackedVector4Array()
	var out := {}
	for key: Variant in materials:
		var m := materials[key] as StandardMaterial3D
		if m == null or m.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED \
				or m.uv1_triplanar or m.uv1_scale != Vector3.ONE or m.uv1_offset != Vector3.ZERO \
				or m.emission_enabled or m.vertex_color_use_as_albedo or tint.size() >= 64 \
				or (night_glass and NightWindows.is_glass(m)):
			continue
		var slots := Vector4(-1.0, -1.0, -1.0, 0.0)
		var ok := true
		for kind: String in ["albedo", "normal", "rough"]:
			var tex: Texture2D = m.roughness_texture
			if kind == "albedo":
				tex = m.albedo_texture
			elif kind == "normal":
				tex = m.normal_texture if m.normal_enabled else null
			if tex == null:
				continue
			if not seen[kind].has(tex):
				var image := _small(tex)
				if image != null and formats[kind] != -1 and image.get_format() != formats[kind]:
					image = _recompressed(image, kind, formats[kind])
				if image == null:
					ok = false
					break
				formats[kind] = image.get_format()
				seen[kind][tex] = layers[kind].size()
				layers[kind].append(image)
			var at := float(seen[kind][tex])
			if kind == "albedo":
				slots.x = at
			elif kind == "normal":
				slots.y = at
			else:
				slots.z = at
		if not ok:
			continue
		out[key] = tint.size()
		var c := m.albedo_color
		tint.append(Vector4(c.r, c.g, c.b, 1.0))
		values.append(Vector4(m.roughness, m.metallic, m.normal_scale, 0.0))
		which.append(slots)
		rough_channel.append(_channel(m.roughness_texture_channel))
		# Metalness from the roughness picture only when it is the same
		# picture (as in both kits); else the plain value (alpha is 1).
		metal_channel.append(_channel(m.metallic_texture_channel) if m.metallic_texture == m.roughness_texture and m.metallic_texture != null \
				else Vector4(0.0, 0.0, 0.0, 1.0))
	if out.is_empty():
		return {}
	var material := ShaderMaterial.new()
	material.shader = preload("res://maps/shaders/kit_far.gdshader")
	for kind: String in ["albedo", "normal", "rough"]:
		if layers[kind].is_empty():
			continue
		var array := Texture2DArray.new()
		if array.create_from_images(layers[kind]) != OK:
			return {}
		material.set_shader_parameter(kind + "_tex", array)
	material.set_shader_parameter("tint", tint)
	material.set_shader_parameter("values", values)
	material.set_shader_parameter("layers", which)
	material.set_shader_parameter("rough_channel", rough_channel)
	material.set_shader_parameter("metal_channel", metal_channel)
	out["material"] = material
	return out


## A picture in another format than the rest of its array (one with alpha
## among pictures without): made again in theirs, alpha dropped.
static func _recompressed(image: Image, kind: String, format: int) -> Image:
	var copy := image.duplicate() as Image
	if copy.is_compressed() and copy.decompress() != OK:
		return null
	copy.clear_mipmaps()
	copy.convert(Image.FORMAT_RG8 if kind == "normal" else Image.FORMAT_RGB8)
	copy.generate_mipmaps()
	var source := Image.COMPRESS_SOURCE_NORMAL if kind == "normal" else (Image.COMPRESS_SOURCE_SRGB if kind == "albedo" else Image.COMPRESS_SOURCE_GENERIC)
	if copy.compress(Image.COMPRESS_S3TC, source) != OK or copy.get_format() != format:
		return null
	return copy


static func _channel(channel: int) -> Vector4:
	var v := Vector4.ZERO
	v[clampi(channel, 0, 3)] = 1.0
	return v


## A texture at ATLAS_SIZE pixels: its own smaller copy (the mipmap of that
## size, still compressed). Null if it has none.
static func _small(tex: Texture2D) -> Image:
	var image := tex.get_image()
	if image == null or image.is_empty():
		return null
	if image.get_width() != image.get_height() or image.get_width() < ATLAS_SIZE:
		return null
	var level := 0
	while (image.get_width() >> level) > ATLAS_SIZE:
		level += 1
	if level == 0:
		return image
	if not image.has_mipmaps() or level > image.get_mipmap_count():
		return null
	var data := image.get_data()
	var from := image.get_mipmap_offset(level)
	return Image.create_from_data(ATLAS_SIZE, ATLAS_SIZE, true, image.get_format(), data.slice(from))


## Pieces of the kits come with their materials copied per piece, alike but
## separate: the same name and pictures are one material here.
static func _material_key(material: Material) -> Variant:
	if material == null:
		return 0
	var base := material as BaseMaterial3D
	if base != null and base.resource_name != "":
		return "%s|%s|%s" % [base.resource_name, base.albedo_texture.resource_path if base.albedo_texture else "", base.albedo_color]
	return material.get_instance_id()


## A surface's arrays and the triangles to bake of it (see `_bake`),
## worked out once per mesh, surface and detail.
static func _surface(mesh: Mesh, s: int, edges: PackedFloat32Array, cache: Dictionary) -> Dictionary:
	var key := [mesh.get_instance_id(), s, edges]
	if cache.has(key):
		return cache[key]
	# What the surface is, read once whatever the edges (the props' squares
	# each ask for their own).
	var base_key := [mesh.get_instance_id(), s]
	if not cache.has(base_key):
		cache[base_key] = _surface_base(mesh, s)
	var base: Dictionary = cache[base_key]
	var out := {}
	if not base.is_empty():
		out["vertex"] = base["vertex"]
		out["normal"] = base["normal"]
		out["tangent"] = base["tangent"]
		out["uv"] = base["uv"]
		var whole: PackedInt32Array = base["whole"]
		var levels: Array = []
		if not edges.is_empty() and not whole.is_empty():
			# For each edge: the last of the stored forms whose edges are
			# under it.
			for edge in edges:
				var pick := whole
				for lod: Array in base["stored"]:
					if lod[0] > edge:
						break
					pick = lod[1]
				levels.append(pick)
		else:
			levels.append(whole)
		out["index"] = levels[0]
		out["lods"] = levels.slice(1)
	cache[key] = out
	return out


## A surface's arrays and the simpler forms Godot made on import ("stored":
## [edge length, triangles], finest first); empty if it is not triangles.
static func _surface_base(mesh: Mesh, s: int) -> Dictionary:
	var arrays := mesh.surface_get_arrays(s)
	if mesh.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES or arrays.is_empty() or arrays[Mesh.ARRAY_VERTEX] == null:
		return {}
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var stored: Array = []
	for lod: Dictionary in RenderingServer.mesh_get_surface(mesh.get_rid(), s).get("lods", []):
		var bytes: PackedByteArray = lod["index_data"]
		stored.append([float(lod["edge_length"]), bytes.to_int32_array() if vertices.size() > 65536 else _u16(bytes)])
	return {
		"vertex": vertices,
		"normal": arrays[Mesh.ARRAY_NORMAL] if arrays[Mesh.ARRAY_NORMAL] != null else PackedVector3Array(),
		"tangent": arrays[Mesh.ARRAY_TANGENT] if arrays[Mesh.ARRAY_TANGENT] != null else PackedFloat32Array(),
		"uv": arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array(),
		"whole": arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array(),
		"stored": stored,
	}


static func _u16(bytes: PackedByteArray) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(bytes.size() / 2)
	for k in out.size():
		out[k] = bytes.decode_u16(k * 2)
	return out
