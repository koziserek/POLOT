extends Node3D
## Real light from the lanterns and lamp posts by night
## (citadel_v2_night.gd): there are some 4,500 of them, 300 to 460 within
## 150 m of a street, far too many to light at once. A pool of `POOL`
## lights without shadows is given to the lanterns nearest the camera, every
## few frames; each fades out with its distance from the camera (Godot's
## own light distance fade) to nothing just inside `REACH`, so that a light
## moving to another lantern is never seen to go out or come on.
##
## Where the lanterns are: the centre of each lantern's glass, from the kit
## props' multimeshes (`collect`), in a grid of CELL metres to find the near
## ones quickly.

const POOL := 64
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

## Cell -> [[position, is lamp post], ...].
var _grid := {}
var _lights: Array[OmniLight3D] = []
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
				_grid[key] = []
			_grid[key].append([p, post])
			count += 1


## Every lantern's and lamp's place.
func positions() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for cell: Array in _grid.values():
		for item: Array in cell:
			out.append(item[0])
	return out


func _ready() -> void:
	for i in POOL:
		var light := OmniLight3D.new()
		light.light_color = COLOUR
		light.shadow_enabled = false
		light.omni_attenuation = 1.6
		light.distance_fade_enabled = true
		light.distance_fade_begin = REACH - FADE - 2.0
		light.distance_fade_length = FADE
		light.visible = false
		add_child(light)
		_lights.append(light)


func _process(_delta: float) -> void:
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
	var near: Array = []
	var span := int(ceil(REACH / CELL))
	var here := Vector2i(floori(eye.x / CELL), floori(eye.z / CELL))
	for dz in range(-span, span + 1):
		for dx in range(-span, span + 1):
			for item: Array in _grid.get(here + Vector2i(dx, dz), []):
				var d := (item[0] as Vector3).distance_squared_to(eye)
				if d < REACH * REACH:
					near.append([d, item])
	near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	# Where there are more lanterns near than lights, every light is faded
	# out by the distance of the last one given a light, so that none is
	# seen to come on as the nearest change.
	var reach := REACH
	if near.size() > POOL:
		reach = minf(REACH, sqrt(near[POOL - 1][0]))
	var begin := maxf(reach - FADE - 2.0, 4.0)
	var length := maxf(reach - 2.0 - begin, 2.0)
	for i in POOL:
		var light := _lights[i]
		if i >= near.size():
			light.visible = false
			continue
		var item: Array = near[i][1]
		var spec := LAMP_POST if item[1] else LANTERN
		light.global_position = item[0]
		light.distance_fade_begin = begin
		light.distance_fade_length = length
		light.light_energy = spec.x
		light.omni_range = spec.y
		light.visible = true
