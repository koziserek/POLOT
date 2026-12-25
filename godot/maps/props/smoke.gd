extends RefCounted
## Smoke from chimneys, bonfires and braziers, and steam from a bathhouse or
## a kitchen, for Citadel v2 (scenery audit 4.2).
##
## Pieces (all drawn by shaders/props_smoke.gdshader, from one mesh):
## - CHIMNEY: a plume 8-12 m tall, 0.4-0.6 m wide at the mouth, about
##   2.5 m at the top, blue-grey wood smoke to dark.
## - BONFIRE: a ground fire's or a brazier's smoke, 4.5-6 m tall, wider at
##   the foot, darker.
## - STEAM: a bathhouse vent's or a kitchen window's, 3-4.5 m, thin, near
##   white, gone quickly.
## A plume is CARDS (10) camera-facing cards, 20 triangles. The cards ride
## up the plume in the vertex shader from TIME (no particle system, no
## texture), so a city's worth of plumes is one MultiMesh, one material,
## one draw call per square of ground (`add` sorts them into squares of
## CELL m). The specimens group is 1 draw for the smoke plus 1 for the
## grey stand-in buildings. A whole city of 300 plumes is 6000 triangles.
##
## Wind: `set_wind` sets the shared material's wind (m/s). 0 is straight up
## with a slow curl, 5 leans the plume over, 15 lays it down and tears it.
## The map will want this from a `wind_air` global once one exists
## (audit 4.0.5); then the uniform in the shader becomes that global.
##
## Cost: no shadows, transparent, depth not written. A plume seen side-on
## from 5 m with a 75 deg lens fills the picture's height and 10-15 % of
## its width, two to three cards deep where it is thickest. Measured on the
## RTX 5090 (smoke_preview.gd `--measure`, three plumes 5-7 m off covering
## 27-34 % of a 1920x1080 picture): 0.12 ms, so about 0.04 ms a plume at
## 1080p, about 0.1 ms at 4K with FSR at 77 %. Far plumes cost little (few
## pixels; the corners outside the puff are skipped before any noise).
## Cards near the camera fade out, so flying through a plume does not fill
## the screen with smoke.
##
## Solid: nothing. Smoke must never be a collider.
##
## Where in the city (audit 4.2): on 12-20 % of the kit chimneys
## (`Chimney`, `Chimney_Stack` pieces, the mouth = the piece's transform
## times its mesh AABB top centre), picked by night_windows.gd's household
## hash so that the houses that smoke are the lit ones by night; more and
## stronger in T1 (OVENS, MILL, smithies, T3-OVENS), BONFIRE on braziers,
## guard fires and the fairground, STEAM over T2-BATHS and the healing
## houses. Put the mouth 0.1 m inside the chimney top so the soft fade hides
## the joint. Scale the count by the quality key `life` (drop by hash).

const SHADER := preload("res://maps/shaders/props_smoke.gdshader")

## Cards to a plume.
const CARDS := 10
## Side of a square of ground, m, and how far its smoke is drawn.
const CELL := 192.0
const REACH := 900.0
const MARGIN := 100.0

enum Kind { CHIMNEY, BONFIRE, STEAM }

## Wood smoke, from thin and blue-grey to thick and dark.
const WOOD_PALE := Color(0.70, 0.72, 0.76)
const WOOD_DARK := Color(0.30, 0.29, 0.29)
## A fire on the ground: soot and green wood.
const FIRE_PALE := Color(0.40, 0.39, 0.38)
const FIRE_DARK := Color(0.20, 0.19, 0.18)
const STEAM_TINT := Color(0.93, 0.94, 0.96)

static var _material: ShaderMaterial
static var _mesh: ArrayMesh


## The one material every plume shares (so one wind sets them all).
static func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = SHADER
	return _material


## The plume: CARDS quads, all at the mouth until the shader spreads them.
## Its box is the room a plume can take (up 13 m, 20 m downwind any way),
## or the camera would drop it when the mouth is off screen.
static func plume_mesh() -> ArrayMesh:
	if _mesh != null:
		return _mesh
	var verts := PackedVector3Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var index := PackedInt32Array()
	var rng := RandomNumberGenerator.new()
	rng.seed = 1301
	for k in CARDS:
		var own := rng.randf()
		var place := (k + own * 0.5) / CARDS
		var base := verts.size()
		for c in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			verts.append(Vector3(c.x, c.y, 0.0))
			uv.append(c * 0.5 + Vector2(0.5, 0.5))
			uv2.append(Vector2(place, own))
		index.append_array([base, base + 1, base + 2, base, base + 2, base + 3])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	arrays[Mesh.ARRAY_INDEX] = index
	_mesh = ArrayMesh.new()
	_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_mesh.custom_aabb = AABB(Vector3(-20.0, -1.0, -20.0), Vector3(40.0, 15.0, 40.0))
	return _mesh


## Add a plume whose mouth is at `mouth` (world) to `cells` (a Dictionary
## the caller keeps; `commit` draws it). `strength` 0 is a thin wisp, 1 a
## cooking fire; `darkness` 0 pale wood smoke, 1 dark; `phase` 0..1 keeps
## neighbours out of step (take it from a hash of the position). `cell`
## INF keeps everything in one MultiMesh (one draw), as the specimens do.
static func add(cells: Dictionary, mouth: Vector3, kind: Kind, strength: float, darkness: float, phase: float, cell := CELL) -> void:
	var s := clampf(strength, 0.0, 1.0)
	var height: float
	var top: float
	var tint: Color
	var density: float
	match kind:
		Kind.BONFIRE:
			height = lerpf(4.5, 6.0, s)
			top = lerpf(2.2, 2.9, s)
			tint = FIRE_PALE.lerp(FIRE_DARK, darkness)
			density = 1.6
		Kind.STEAM:
			height = lerpf(3.0, 4.5, s)
			top = lerpf(1.0, 1.6, s)
			tint = STEAM_TINT
			density = 0.6
		_:
			height = lerpf(8.0, 12.0, s)
			top = lerpf(1.7, 2.6, s)
			tint = WOOD_PALE.lerp(WOOD_DARK, darkness)
			density = 0.85
	var key := Vector2i(floori(mouth.x / cell), floori(mouth.z / cell))
	if not cells.has(key):
		cells[key] = PackedFloat32Array()
	var f: PackedFloat32Array = cells[key]
	f.append_array([1.0, 0.0, 0.0, mouth.x, 0.0, 1.0, 0.0, mouth.y, 0.0, 0.0, 1.0, mouth.z,
			tint.r, tint.g, tint.b, density, s, fposmod(phase, 1.0), height, top])
	cells[key] = f


## Make the plumes in `cells`, one MultiMeshInstance3D per square, under a
## new node `name` of `parent`. Not solid, no shadows.
static func commit(parent: Node3D, cells: Dictionary, name := "Smoke", reach := REACH) -> Node3D:
	var group := Node3D.new()
	group.name = name
	group.add_to_group("no_collision")
	parent.add_child(group)
	for key in cells:
		var f: PackedFloat32Array = cells[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true
		mm.mesh = plume_mesh()
		mm.instance_count = f.size() / 20
		mm.buffer = f
		var inst := MultiMeshInstance3D.new()
		inst.multimesh = mm
		inst.material_override = material()
		inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		inst.visibility_range_end = reach
		inst.visibility_range_end_margin = MARGIN
		inst.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		group.add_child(inst)
	return group


## Blow every plume (all share one material) with `wind`, m/s, world axes.
static func set_wind(group: Node3D, wind: Vector3) -> void:
	material().set_shader_parameter("wind", wind)
	if group != null:
		for inst in group.find_children("*", "MultiMeshInstance3D", true, false):
			var m := (inst as MultiMeshInstance3D).material_override as ShaderMaterial
			if m != null and m != _material:
				m.set_shader_parameter("wind", wind)


## Every kind of smoke on a patch of about 14 x 14 m, with plain grey boxes
## standing in for what makes it: small houses with chimney stacks, a
## bonfire ring, a brazier, a low bathhouse with a steam vent. The boxes
## are only there to show the smoke on something (group "Stand_ins").
static func specimens(seed: int) -> Node3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed * 7919 + 17
	var root := Node3D.new()
	root.name = "Smoke_specimens_%d" % seed
	var boxes := _Boxes.new()
	var cells := {}
	# Three little houses along the back, each with a stack.
	var x := -6.5
	for i in 3:
		var w := rng.randf_range(3.0, 3.6)
		var h := rng.randf_range(5.0, 7.5)
		var d := rng.randf_range(4.0, 5.0)
		var cx := x + w * 0.5
		var cz := -4.5 + rng.randf_range(-0.6, 0.6)
		boxes.add(Vector3(cx, h * 0.5, cz), Vector3(w, h, d), Color(0.42, 0.38, 0.34).lerp(Color(0.3, 0.27, 0.25), rng.randf()))
		var sx := cx + rng.randf_range(-0.25, 0.25) * w
		var stack := rng.randf_range(1.1, 1.6)
		boxes.add(Vector3(sx, h + stack * 0.5, cz + d * 0.3), Vector3(0.6, stack, 0.6), Color(0.45, 0.36, 0.31))
		# A wisp to a cooking fire; one in four dark.
		var dark := 0.8 if rng.randf() < 0.25 else rng.randf_range(0.0, 0.3)
		add(cells, Vector3(sx, h + stack - 0.1, cz + d * 0.3), Kind.CHIMNEY, rng.randf(), dark, rng.randf(), INF)
		x += w + rng.randf_range(0.2, 0.6)
	# A bonfire ring on the ground.
	var fire := Vector3(rng.randf_range(-5.0, -2.0), 0.0, rng.randf_range(2.5, 5.0))
	for k in 7:
		var a := TAU * k / 7.0
		boxes.add(fire + Vector3(cos(a) * 0.6, 0.12, sin(a) * 0.6), Vector3(0.28, 0.24, 0.22), Color(0.42, 0.41, 0.40))
	boxes.add(fire + Vector3(0.0, 0.1, 0.0), Vector3(0.7, 0.2, 0.7), Color(0.12, 0.09, 0.07))
	add(cells, fire + Vector3(0.0, 0.25, 0.0), Kind.BONFIRE, rng.randf_range(0.5, 1.0), rng.randf_range(0.2, 0.8), rng.randf(), INF)
	# A brazier: bowl on a post, a thinner, paler smoke.
	var brazier := Vector3(rng.randf_range(0.0, 2.0), 0.0, rng.randf_range(3.0, 5.5))
	boxes.add(brazier + Vector3(0.0, 0.5, 0.0), Vector3(0.12, 1.0, 0.12), Color(0.15, 0.15, 0.16))
	boxes.add(brazier + Vector3(0.0, 1.08, 0.0), Vector3(0.6, 0.18, 0.6), Color(0.18, 0.17, 0.17))
	add(cells, brazier + Vector3(0.0, 1.15, 0.0), Kind.BONFIRE, rng.randf_range(0.0, 0.3), rng.randf_range(0.0, 0.4), rng.randf(), INF)
	# A low bathhouse with a steam vent in its roof.
	var bath := Vector3(rng.randf_range(4.0, 5.0), 0.0, rng.randf_range(2.5, 4.5))
	boxes.add(bath + Vector3(0.0, 1.5, 0.0), Vector3(4.0, 3.0, 3.5), Color(0.4, 0.37, 0.33))
	boxes.add(bath + Vector3(0.6, 3.2, 0.0), Vector3(0.8, 0.4, 0.8), Color(0.4, 0.33, 0.27))
	add(cells, bath + Vector3(0.6, 3.35, 0.0), Kind.STEAM, rng.randf_range(0.4, 1.0), 0.0, rng.randf(), INF)
	boxes.commit(root)
	commit(root, cells)
	return root


## Plain grey boxes for the stand-ins, one MultiMesh.
class _Boxes:
	var buf := PackedFloat32Array()

	func add(centre: Vector3, size: Vector3, colour: Color) -> void:
		buf.append_array([size.x, 0.0, 0.0, centre.x, 0.0, size.y, 0.0, centre.y, 0.0, 0.0, size.z, centre.z,
				colour.r, colour.g, colour.b, 1.0])

	func commit(parent: Node3D) -> void:
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.vertex_color_is_srgb = true
		mat.roughness = 0.9
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		var unit := BoxMesh.new()
		unit.material = mat
		mm.mesh = unit
		mm.instance_count = buf.size() / 16
		mm.buffer = buf
		var inst := MultiMeshInstance3D.new()
		inst.name = "Stand_ins"
		inst.multimesh = mm
		inst.add_to_group("Stand_ins")
		parent.add_child(inst)
