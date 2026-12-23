extends Node3D
## Real light from the lanterns and lamp posts by night
## (citadel_v2_night.gd): there are some 4,500 of them, 300 to 460 within
## 150 m of a street, far too many to light at once. A pool of `POOL`
## lights is given to the lanterns nearest the camera, every
## few frames; each fades out with its distance from the camera (Godot's
## own light distance fade) to nothing just inside `REACH`, so that a light
## moving to another lantern is never seen to go out or come on.
##
## Where the lanterns are: the centre of each lantern's glass, from the kit
## props' multimeshes (`collect`), in a grid of CELL metres to find the near
## ones quickly.
##
## The `SHADOWED` nearest of them cast shadows (POLOT_LANTERN_SHADOWS=n for
## another number, 0 for none). A light keeps its lantern while that stays
## among the near ones, so that its shadow map is not drawn again at every
## hand-out, and a shadow fades in and out (`shadow_opacity`) as its
## lantern comes among the nearest or leaves them. The lanterns' own cage
## and glass (on render layer `OWN_LAYER`, see citadel_v2_night.gd) cast no
## shadow from their own light.

const Quality := preload("res://quality.gd")
const POOL := 64
const SHADOWED := 16
## How long a shadow takes to fade in or out (s).
const SHADOW_FADE := 0.5
## The render layer the lanterns' meshes are on, left out of the lights'
## shadow casters.
const OWN_LAYER := 2
## How far from the camera lanterns get a light (m), and over how much the
## light fades out before that.
const REACH := 60.0
const FADE := 18.0
const CELL := 32.0
## How often the pool is handed out again (frames), and at most how
## seldom when the camera has not moved more than STILL m.
const EVERY := 6
const STILL := 1.0
const SELDOM := 60
## Lantern light: colour, strength, range (m); lamp posts are taller and
## brighter.
const COLOUR := Color(1.0, 0.62, 0.30)
const LANTERN := Vector2(1.6, 9.0)
const LAMP_POST := Vector2(3.0, 16.0)

## Cell -> [positions (PackedVector3Array), lamp post or not (PackedByteArray)].
var _grid := {}
var _lights: Array[OmniLight3D] = []
## Per light: the lantern it is on (its place; INF when none), and whether
## its shadow should be shown.
var _held: Array[Vector3] = []
var _shadow_wanted: Array[bool] = []
## How many cast shadows, if POLOT_LANTERN_SHADOWS says; else (-1) as the
## quality level has it (quality.gd; `SHADOWED` on High).
var _shadowed := -1
var _frame := 0
var _last_eye := Vector3(INF, INF, INF)
var _last_frame := -1000
var count := 0


## Find the lanterns: every multimesh of `props` whose mesh has one of
## `glass` (material names), one light at the middle of that glass for each
## copy.
func collect(props: Node, glass: Array, lamp_posts: Array) -> void:
	var centres := {}
	for child in props.get_children():
		var mmi := child as MultiMeshInstance3D
		if mmi == null or mmi.multimesh == null or mmi.multimesh.mesh == null:
			continue
		var mesh := mmi.multimesh.mesh
		if not centres.has(mesh):
			centres[mesh] = null
			for s in mesh.get_surface_count():
				var m := mesh.surface_get_material(s)
				if m != null and String(m.resource_name) in glass:
					var verts: PackedVector3Array = mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
					var box := AABB(verts[0], Vector3.ZERO)
					for v in verts:
						box = box.expand(v)
					centres[mesh] = [box.get_center(), String(m.resource_name) in lamp_posts]
		if centres[mesh] == null:
			continue
		var centre: Vector3 = centres[mesh][0]
		var post: bool = centres[mesh][1]
		var xf := mmi.global_transform
		# Through the buffer (see night_windows.gd): 3x4 per copy.
		var buf := mmi.multimesh.buffer
		var stride := buf.size() / maxi(mmi.multimesh.instance_count, 1)
		for i in mmi.multimesh.instance_count:
			var at := i * stride
			var copy := Transform3D(Basis(Vector3(buf[at], buf[at + 4], buf[at + 8]), Vector3(buf[at + 1], buf[at + 5], buf[at + 9]),
					Vector3(buf[at + 2], buf[at + 6], buf[at + 10])), Vector3(buf[at + 3], buf[at + 7], buf[at + 11]))
			var p := xf * copy * centre
			var key := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
			if not _grid.has(key):
				_grid[key] = [PackedVector3Array(), PackedByteArray()]
			var cell: Array = _grid[key]
			# (Packed arrays are values: taken out, added to, put back.)
			var places: PackedVector3Array = cell[0]
			var posts: PackedByteArray = cell[1]
			places.append(p)
			posts.append(1 if post else 0)
			cell[0] = places
			cell[1] = posts
			count += 1


## Every lantern's and lamp's place.
func positions() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for cell: Array in _grid.values():
		for p: Vector3 in (cell[0] as PackedVector3Array):
			out.append(p)
	return out


## Every lantern's and lamp's place, and whether it is a lamp post (1).
func places_and_posts() -> Array:
	var places := PackedVector3Array()
	var posts := PackedByteArray()
	for cell: Array in _grid.values():
		places.append_array(cell[0])
		posts.append_array(cell[1])
	return [places, posts]


func _ready() -> void:
	if OS.get_environment("POLOT_LANTERN_SHADOWS").is_valid_int():
		_shadowed = clampi(int(OS.get_environment("POLOT_LANTERN_SHADOWS")), 0, POOL)
	for i in POOL:
		var light := OmniLight3D.new()
		light.light_color = COLOUR
		light.shadow_enabled = false
		light.omni_attenuation = 1.6
		light.distance_fade_enabled = true
		light.distance_fade_begin = REACH - FADE - 2.0
		light.distance_fade_length = FADE
		light.visible = false
		light.shadow_opacity = 0.0
		light.shadow_blur = 1.5
		light.shadow_caster_mask = 0xFFFFFFFF & ~(1 << (OWN_LAYER - 1))
		# Two hemispheres, not the cube's six faces: a third of the drawing
		# each time a shadow is made, which as the camera moves is often
		# (POLOT_LANTERN_SHADOW_MODE=cube for the cube, to compare).
		if OS.get_environment("POLOT_LANTERN_SHADOW_MODE") != "cube":
			light.omni_shadow_mode = OmniLight3D.SHADOW_DUAL_PARABOLOID
		add_child(light)
		_lights.append(light)
		_held.append(Vector3.INF)
		_shadow_wanted.append(false)


func _process(delta: float) -> void:
	_fade_shadows(delta)
	_frame += 1
	if _frame % EVERY != 0:
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var eye := camera.global_position
	if eye.distance_squared_to(_last_eye) < STILL * STILL and _frame - _last_frame < SELDOM:
		return
	_last_eye = eye
	_last_frame = _frame
	# The lanterns within REACH, and the distance of the POOL-th nearest
	# (the engine's own sort of their distances: no sorting in script).
	var places := PackedVector3Array()
	var posts := PackedByteArray()
	var dists := PackedFloat32Array()
	var span := int(ceil(REACH / CELL))
	var here := Vector2i(floori(eye.x / CELL), floori(eye.z / CELL))
	var limit := REACH * REACH
	for dz in range(-span, span + 1):
		for dx in range(-span, span + 1):
			var cell: Array = _grid.get(here + Vector2i(dx, dz), [])
			if cell.is_empty():
				continue
			var at: PackedVector3Array = cell[0]
			var kind: PackedByteArray = cell[1]
			for k in at.size():
				var d := at[k].distance_squared_to(eye)
				if d < limit:
					places.append(at[k])
					posts.append(kind[k])
					dists.append(d)
	# Where there are more lanterns near than lights, the furthest given one
	# sets the reach, and every light is faded out by it, so that none is
	# seen to come on as the nearest change.
	# (As many of the pool as the quality level allows, quality.gd.)
	var most := mini(POOL, int(Quality.now["lanterns"]))
	var cut := limit
	if dists.size() > most:
		var sorted := dists.duplicate()
		sorted.sort()
		cut = sorted[most - 1]
	# And the nearest `shadowed` cast shadows.
	var shadowed := _shadowed if _shadowed >= 0 else int(Quality.now["lantern_shadows"])
	var shadow_cut := -1.0
	if shadowed > 0:
		var near := dists.duplicate()
		near.sort()
		shadow_cut = near[mini(shadowed, near.size()) - 1] if near.size() > 0 else -1.0
	var reach := minf(REACH, sqrt(cut))
	var begin := maxf(reach - FADE - 2.0, 4.0)
	var length := maxf(reach - 2.0 - begin, 2.0)
	# Which lanterns get a light: those a light is on already keep it.
	var wanted := {}
	for k in dists.size():
		if dists[k] <= cut and wanted.size() < most:
			wanted[places[k]] = k
	var free: Array[int] = []
	for i in POOL:
		if _held[i] != Vector3.INF and wanted.has(_held[i]):
			continue
		_held[i] = Vector3.INF
		free.append(i)
	var lit := {}
	for i in POOL:
		if _held[i] != Vector3.INF:
			lit[_held[i]] = i
	for place: Vector3 in wanted:
		if not lit.has(place) and not free.is_empty():
			var i: int = free.pop_back()
			_held[i] = place
			lit[place] = i
	for i in POOL:
		var light := _lights[i]
		if _held[i] == Vector3.INF:
			light.visible = false
			_shadow_wanted[i] = false
			light.shadow_opacity = 0.0
			light.shadow_enabled = false
			continue
		var k: int = wanted[_held[i]]
		var spec := LAMP_POST if posts[k] else LANTERN
		if light.global_position != places[k]:
			# A light moved to another lantern starts without a shadow.
			light.shadow_opacity = 0.0
			light.shadow_enabled = false
		light.global_position = places[k]
		light.distance_fade_begin = begin
		light.distance_fade_length = length
		light.light_energy = spec.x
		light.omni_range = spec.y
		light.visible = true
		_shadow_wanted[i] = dists[k] <= shadow_cut


## Shadows fading in and out: on while any is shown.
func _fade_shadows(delta: float) -> void:
	var step := delta / SHADOW_FADE
	for i in POOL:
		var light := _lights[i]
		var to := 1.0 if _shadow_wanted[i] else 0.0
		if light.shadow_opacity == to:
			continue
		light.shadow_opacity = move_toward(light.shadow_opacity, to, step)
		light.shadow_enabled = light.shadow_opacity > 0.0
