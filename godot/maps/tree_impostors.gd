extends Node3D
## Far-away stand-ins for the bought packs' trees ("Kit_trees").
##
## A tree of the packs is 10,000 to 43,000 triangles in two to five
## materials, and every batch of them is drawn again for each range of the
## sun's shadow. Out of `near_end` metres it is not worth it: there each
## tree is three crossed cards (one seen from the front, one from the side,
## one from above) showing pictures of the tree itself. The pictures are
## taken when the map loads, one set per kind of tree, by drawing the trees
## unlit into an off-screen picture (`_photograph`), so they are whatever
## the trees are in the scene: a tree the editor changed is photographed as
## it now is.
##
## Every stand-in is one instance of one mesh, all kinds in one atlas, so a
## patch of `CELL` metres is one draw however many kinds stand in it.
##
## Nothing pops. The whole trees fade out between `near_end - band` and
## `near_end + band` (dithered, dither_fade.gd) and the cards fade
## in over the same stretch, a share of their pixels at a time
## (shaders/veg_lod.gdshaderinc, as the map's own trees do). The cards fade
## out the same way at `far_end`.
##
## Use: add it to the map, set `trees` to the node holding the
## trees' MultiMeshInstance3Ds, and it does the rest in its `_ready()` and
## the frames after (the trees stay as they were until the pictures are
## taken). Without a graphics card (headless) it does nothing.

const SHADER := preload("res://maps/shaders/tree_impostor.gdshader")
const DitherFade := preload("res://maps/dither_fade.gd")
## Pixels a side of one picture in the atlas.
const TILE := 256
const COLUMNS := 8
const CELL := 256.0

## The node holding the trees (MultiMeshInstance3D children).
var trees: Node3D
## Whole trees to here (m from the camera to the middle of a batch), cards
## beyond, swapping over `band` either side.
var near_end := 420.0
var band := 60.0
## Whole trees cast their shadows to here, the cards beyond, swapping over
## `shadow_band` either side. A shadow 200 m off is in the sun's second or
## third range, where a tree's own shadow and its cards' are alike, and
## whole trees are the costliest shadows there are on the map.
var shadow_near := 200.0
var shadow_band := 30.0
## The cards go out over the last tenth before this.
var far_end := 3000.0
## The material, once made.
var material: ShaderMaterial
## Kinds of tree: mesh -> [index, AABB].
var _kinds := {}
var done := false


func _ready() -> void:
	if trees == null or DisplayServer.get_name() == "headless" or RenderingServer.get_current_rendering_method() == "dummy":
		return
	var batches: Array[MultiMeshInstance3D] = []
	for child in trees.get_children():
		var mmi := child as MultiMeshInstance3D
		if mmi and mmi.multimesh and mmi.multimesh.mesh and mmi.multimesh.instance_count > 0:
			batches.append(mmi)
			var mesh := mmi.multimesh.mesh
			if not _kinds.has(mesh):
				_kinds[mesh] = [_kinds.size(), mesh.get_aabb()]
	if _kinds.is_empty():
		return
	var atlas: Texture2D = await _photograph()
	if atlas == null:
		return
	_build(batches, atlas)
	done = true


func _process(_delta: float) -> void:
	# The cards pick their pictures' share by the distance from the camera
	# (the built-in one is the sun's while shadows are drawn).
	var camera := get_viewport().get_camera_3d()
	if material and camera:
		material.set_shader_parameter("eye", camera.global_position)


## Draw every kind of tree from the front, the side and above into one
## picture, unlit, over clear black.
func _photograph() -> Texture2D:
	var count := _kinds.size() * 3
	var rows := int(ceil(float(count) / COLUMNS))
	var vp := SubViewport.new()
	vp.size = Vector2i(COLUMNS * TILE, rows * TILE)
	vp.own_world_3d = true
	vp.world_3d = World3D.new()
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_DISABLED
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	vp.use_taa = false
	vp.mesh_lod_threshold = 0.0
	vp.debug_draw = Viewport.DEBUG_DRAW_UNSHADED
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	vp.add_child(world_env)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.size = rows
	camera.near = 0.1
	camera.far = 20.0
	camera.position = Vector3(COLUMNS * 0.5, rows * 0.5, 10.0)
	vp.add_child(camera)
	# Turns that bring the front (looking down -z), the side (the tree's z
	# to the right) and the top (its z downwards) to face the camera.
	var turns := [Basis(), Basis(Vector3.UP, PI * 0.5), Basis(Vector3.RIGHT, PI * 0.5)]
	for mesh: Mesh in _kinds:
		var index: int = _kinds[mesh][0]
		var box: AABB = _kinds[mesh][1]
		for view in 3:
			var tile := index * 3 + view
			var centre := Vector3((tile % COLUMNS) + 0.5, rows - (tile / COLUMNS) - 0.5, 0.0)
			var inst := MeshInstance3D.new()
			inst.mesh = mesh
			# The tree's box squeezed to a unit cube, turned, at the tile.
			var size := Vector3(maxf(box.size.x, 0.01), maxf(box.size.y, 0.01), maxf(box.size.z, 0.01))
			inst.transform = Transform3D(turns[view], centre) * Transform3D(Basis.from_scale(Vector3.ONE * 0.96 / size), -box.get_center() * 0.96 / size)
			inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			vp.add_child(inst)
	add_child(vp)
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var image := vp.get_texture().get_image()
	vp.queue_free()
	if image == null or image.is_empty():
		return null
	image.convert(Image.FORMAT_RGBA8)
	if OS.has_environment("POLOT_IMPOSTOR_DUMP"):
		image.save_png(OS.get_environment("POLOT_IMPOSTOR_DUMP"))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


## The cards, and the whole trees told to fade out where they begin.
func _build(batches: Array[MultiMeshInstance3D], atlas: Texture2D) -> void:
	material = ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter("atlas", atlas)
	material.set_shader_parameter("tiles", Vector2(COLUMNS, ceil(_kinds.size() * 3.0 / COLUMNS)))
	material.set_shader_parameter("fade_in", Vector2(near_end - band, near_end + band))
	material.set_shader_parameter("fade_out", Vector2(far_end * 0.9, far_end))
	var shadow_from := minf(shadow_near, near_end)
	material.set_shader_parameter("shadow_in", Vector2(shadow_from - shadow_band, shadow_from + shadow_band))
	material.set_shader_parameter("shadow_out", Vector2(far_end * 0.9, far_end))
	var cards := _cards()
	cards.surface_set_material(0, material)
	# Cell -> [floats, count].
	var cells := {}
	for mmi in batches:
		var mm := mmi.multimesh
		var kind: Array = _kinds[mm.mesh]
		var box: AABB = kind[1]
		# The unit cube of the cards stretched over the tree's box.
		var fit := Transform3D(Basis.from_scale(box.size), box.position)
		# Godot fades the whole batch by the distance to its middle: each
		# card fades by the same distance, not by its own.
		var middle := mmi.global_transform * mmi.get_aabb().get_center()
		for i in mm.instance_count:
			var xf: Transform3D = mmi.global_transform * mm.get_instance_transform(i) * fit
			var key := Vector2i((Vector2(xf.origin.x, xf.origin.z) / CELL).floor())
			if not cells.has(key):
				cells[key] = PackedFloat32Array()
			var b := xf.basis
			var at := xf.origin - Vector3((key.x + 0.5) * CELL, 0.0, (key.y + 0.5) * CELL)
			(cells[key] as PackedFloat32Array).append_array([b.x.x, b.y.x, b.z.x, at.x, b.x.y, b.y.y, b.z.y, at.y, b.x.z, b.y.z, b.z.z, at.z,
					float(kind[0]), middle.x, middle.y, middle.z])
		# Whole trees out to `near_end`, fading: dithered (dither_fade.gd),
		# opaque all the way, not Godot's own fade, which draws a fading
		# tree half see-through, unsorted and without depth.
		mmi.visibility_range_begin = 0.0
		DitherFade.setup(mmi, DitherFade.out_at(near_end, band))
		# Their shadows only to `shadow_from` (the middle of the cards'
		# shadow fading in): drawn whole to `near_end`, a tree would cast
		# its whole shadow there too, in every range of the sun's shadow,
		# on top of its cards'. A shadow-only copy sharing the multimesh
		# casts it instead, the tree itself none.
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var caster := MultiMeshInstance3D.new()
		caster.name = String(mmi.name) + "_shadow"
		caster.multimesh = mmi.multimesh
		caster.material_override = mmi.material_override
		caster.transform = mmi.transform
		caster.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		caster.visibility_range_end = shadow_from
		caster.visibility_range_end_margin = shadow_band
		caster.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
		mmi.add_sibling(caster)
	var slack := CELL * 0.75 + 30.0
	for key: Vector2i in cells:
		var buffer: PackedFloat32Array = cells[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = cards
		mm.instance_count = buffer.size() / 16
		mm.buffer = buffer
		var inst := MultiMeshInstance3D.new()
		inst.multimesh = mm
		inst.position = Vector3((key.x + 0.5) * CELL, 0.0, (key.y + 0.5) * CELL)
		inst.visibility_range_begin = maxf(minf(near_end - band, shadow_from - shadow_band) - slack, 0.0)
		inst.visibility_range_end = far_end + slack
		add_child(inst)


## Three cards in a unit cube: the front (z = 0.5), the side (x = 0.5) and
## the top (y = 0.65, about where a crown is widest), each with UV across it
## as the picture was taken and UV2.x saying which it is.
func _cards() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cards := [
		# corner (u 0, v 0), along u, along v, normal
		[Vector3(0.0, 1.0, 0.5), Vector3(1.0, 0.0, 0.0), Vector3(0.0, -1.0, 0.0), Vector3(0.0, 0.0, 1.0)],
		[Vector3(0.5, 1.0, 0.0), Vector3(0.0, 0.0, 1.0), Vector3(0.0, -1.0, 0.0), Vector3(1.0, 0.0, 0.0)],
		[Vector3(0.0, 0.65, 0.0), Vector3(1.0, 0.0, 0.0), Vector3(0.0, 0.0, 1.0), Vector3(0.0, 1.0, 0.0)],
	]
	for view in 3:
		var card: Array = cards[view]
		for corner: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)]:
			st.set_normal(card[3])
			st.set_uv(corner)
			st.set_uv2(Vector2(view, 0.0))
			st.add_vertex(card[0] + card[1] * corner.x + card[2] * corner.y)
	return st.commit()
