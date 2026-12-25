extends Control
## The drone chosen on the start screen, drawn live over the map's picture:
## the very model a flight draws (drone_model.gd), standing in the lower
## part of the picture and turning slowly, lit to go with the time of day
## chosen. A tow flight shows the tug with the glider on its line behind.
##
## It is a small world of its own (a SubViewport with a clear background)
## laid over the picture, so nothing of it is a rectangle: only the craft
## and a soft shadow under it show. It is drawn only while the start screen
## is; `close` frees it when a flight starts.
##
## A craft's meshes take a tenth of a second or more to make, so they are
## made away from the main thread and the craft shown before stays until the
## new one is ready; made once, they are kept (craft_kit.gd's `once`) and
## the flight that follows takes them from there.

const Model := preload("res://drone_model.gd")
const Kit := preload("res://craft_kit.gd")
const Quality := preload("res://quality.gd")

## How long the pick must stand before its craft is made: going down the
## list with the arrow keys makes none of those passed over.
const WAIT := 0.15
## One turn of the craft, s; a tow sways by `SWAY` either way instead.
const TURN_SECONDS := 20.0
const SWAY := deg_to_rad(20.0)
## A tow is seen a little more from the side than a craft alone at first,
## so that the glider shows beside the tug and not behind it.
const TOW_TURNED := 0.2
## Seen from the front and one side, and from this far above, degrees.
const FROM_SIDE := deg_to_rad(38.0)
const FROM_ABOVE := deg_to_rad(17.0)
const FOV := 26.0
## How much of the frame's half width what turns may take, where in the
## frame (from -1 at the bottom to 1) the lowest of it stands, and how high
## in it the top may reach.
const FILL := 0.9
const FLOOR := -0.66
const CEILING := 0.88
## The frame is this much wider than high.
const SHAPE := 1.6
## The propellers at rest turn this fast, rad/s: slow enough to see each
## blade.
const PROP_SPEED := 2.2
## In a tow, how much smaller the glider behind is drawn: it is further
## off.
const GLIDER_SCALE := 0.62
## How far in from the picture's corner the chip with the craft's name is.
const CHIP_IN := 16.0
## Whether a soft shadow lies on the ground under the craft. Off: the craft
## hangs in the picture's top left quarter, over sky as often as not, where
## a patch of shade under it is only a smudge.
const GROUND_SHADOW := false

## The light for each look: the key light's colour, strength and height
## (degrees), the sky's colour overhead and at the horizon and how strongly
## it lights, the shadow's darkness under the craft.
const LOOKS := {
	"day": {"key": Color(1.0, 0.96, 0.90), "energy": 2.3, "height": 48.0,
		"zenith": Color(0.20, 0.38, 0.75), "horizon": Color(0.66, 0.76, 0.90), "sky": 1.0, "shadow": 0.5},
	"warm": {"key": Color(1.0, 0.76, 0.50), "energy": 2.2, "height": 17.0,
		"zenith": Color(0.16, 0.30, 0.62), "horizon": Color(0.86, 0.66, 0.48), "sky": 0.85, "shadow": 0.45},
	"dusk": {"key": Color(1.0, 0.52, 0.34), "energy": 0.8, "height": 7.0,
		"zenith": Color(0.05, 0.10, 0.28), "horizon": Color(0.55, 0.34, 0.32), "sky": 0.6, "shadow": 0.36},
	"night": {"key": Color(0.56, 0.68, 1.0), "energy": 0.45, "height": 42.0,
		"zenith": Color(0.02, 0.03, 0.08), "horizon": Color(0.07, 0.10, 0.20), "sky": 0.6, "shadow": 0.3},
}

## What is wanted: the airframes' names (one; or the tug and the glider),
## and what is said under them.
var _wanted: Array[String] = []
var _said := ""
## What is shown, and what is being made (and its measures, read off the sim
## on the main thread).
var _showing: Array[String] = []
var _making: Array[String] = []
var _measures: Array[Dictionary] = []
## The models the thread made, and its task (-1: none runs).
var _made: Array[Node3D] = []
var _task := -1
var _wait := 0.0
var _closed := false
var _look := "day"
var _level := "high"
## Since the craft shown came, s: its turn.
var _time := 0.0

var _view: SubViewport
var _shown: TextureRect
var _caption: Label
var _turn: Node3D
var _camera: Camera3D
var _key: DirectionalLight3D
var _rim: DirectionalLight3D
var _env: Environment
var _sky: ProceduralSkyMaterial
var _models: Array[Node3D] = []
var _shadows: Array[MeshInstance3D] = []
## Each craft shown as what it sweeps when it turns: its axis (in the
## turntable's frame), the radius about it, its lowest and highest.
var _pieces: Array[Dictionary] = []
## The same of each airframe measured so far, by its name.
var _known := {}
## The materials of the crafts shown so far (see `_put_on`).
var _held: Array[Material] = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_view = SubViewport.new()
	_view.own_world_3d = true
	_view.transparent_bg = true
	_view.size = Vector2i(64, 40)
	# Its whole detail, however small it is on the screen.
	_view.mesh_lod_threshold = 0.0
	_view.positional_shadow_atlas_size = 0
	# Drawn while its picture is on the screen, and not otherwise.
	_view.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	add_child(_view)

	_env = Environment.new()
	# Nothing behind the craft; the sky is only what lights and is mirrored.
	_env.background_mode = Environment.BG_CLEAR_COLOR
	_sky = ProceduralSkyMaterial.new()
	_sky.sun_angle_max = 0.0
	_sky.ground_bottom_color = Color(0.10, 0.11, 0.08)
	_env.sky = Sky.new()
	_env.sky.sky_material = _sky
	_env.sky.radiance_size = Sky.RADIANCE_SIZE_64
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	_env.tonemap_mode = Environment.TONE_MAPPER_AGX
	var world := WorldEnvironment.new()
	world.environment = _env
	_view.add_child(world)

	_turn = Node3D.new()
	_view.add_child(_turn)
	_camera = Camera3D.new()
	_camera.fov = FOV
	_view.add_child(_camera)
	# The key light from the upper left, a weaker one from behind on the
	# right to lift the craft's edge off the picture.
	_key = DirectionalLight3D.new()
	_key.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	_key.directional_shadow_max_distance = 12.0
	_key.shadow_blur = 1.4
	_view.add_child(_key)
	_rim = DirectionalLight3D.new()
	_rim.light_specular = 0.4
	_view.add_child(_rim)

	_shown = TextureRect.new()
	_shown.texture = _view.get_texture()
	_shown.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_shown.stretch_mode = TextureRect.STRETCH_SCALE
	_shown.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# What comes out of a world with a clear background has its colours
	# already weighed by how solid they are.
	var blend := CanvasItemMaterial.new()
	blend.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
	_shown.material = blend
	_shown.modulate = Color(0, 0, 0, 0)
	add_child(_shown)
	# The craft's name: a chip in the picture's lower left corner, as the
	# start screen's Theme draws one (ui/menu_theme.gd, "Chip").
	_caption = Label.new()
	_caption.theme_type_variation = &"Chip"
	_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_caption)
	resized.connect(_lay_out)
	set_look(_look)
	_lay_out()


## Show the airframes `names` (one; or a tug and the glider it tows), with
## `said` under them. The craft shown stays until these are ready.
func show_craft(names: Array[String], said: String) -> void:
	_said = said
	if names == _wanted:
		_write_caption()
		return
	_wanted = names
	_wait = WAIT


## Light the craft for `look`, a key of `LOOKS`.
func set_look(look: String) -> void:
	_look = look if LOOKS.has(look) else "day"
	var light: Dictionary = LOOKS[_look]
	var height := deg_to_rad(float(light["height"]))
	# From the left of where the camera stands, and in front.
	var to_light := Vector3(-0.72 * cos(height), sin(height), 0.69 * cos(height))
	_key.basis = Basis.looking_at(-to_light)
	_key.light_color = light["key"]
	_key.light_energy = light["energy"]
	_rim.basis = Basis.looking_at(-Vector3(0.8, 0.45, -0.6).normalized())
	_rim.light_color = (light["horizon"] as Color).lerp(Color.WHITE, 0.3)
	_rim.light_energy = 0.55 * float(light["sky"]) * (1.0 if _look != "night" else 0.6)
	_sky.sky_top_color = light["zenith"]
	_sky.sky_horizon_color = light["horizon"]
	_sky.ground_horizon_color = (light["horizon"] as Color).lerp(Color(0.2, 0.22, 0.16), 0.6)
	_sky.sky_energy_multiplier = light["sky"]
	_sky.ground_energy_multiplier = light["sky"]
	for shadow in _shadows:
		(shadow.material_override as ShaderMaterial).set_shader_parameter("dark", light["shadow"])


## How much the picture may cost (quality.gd's level; "auto" is told by the
## graphics card): on the two lightest levels the craft is drawn once at the
## size it is shown, with no shadow of its own on itself.
func set_quality(level: String) -> void:
	_level = level if Quality.VALUES.has(level) else Quality.for_adapter(RenderingServer.get_video_adapter_name())
	var light := _level in ["low", "air"]
	_view.msaa_3d = Viewport.MSAA_DISABLED if light else Viewport.MSAA_4X
	_view.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if light else Viewport.SCREEN_SPACE_AA_DISABLED
	_key.shadow_enabled = not light
	_lay_out()


## How many times its shown size the craft is drawn at: twice on a small
## frame, for clean thin edges (propellers, wires); once on the light levels
## and where twice would be a great many pixels.
func oversampling() -> int:
	if _level in ["low", "air"]:
		return 1
	return 2 if _frame().size.x * _pixels() * 2.0 <= 1500.0 else 1


## The airframes shown now (empty until the first is ready).
func showing() -> Array[String]:
	return _showing


## Whether what was asked for last is what is shown.
func settled() -> bool:
	return _showing == _wanted and _task < 0 and _wait <= 0.0


## Free the craft, its world and the thread's work: a flight starts.
func close() -> void:
	_closed = true
	_finish_task()
	for model in _made:
		model.free()
	_made.clear()
	_shown.texture = null
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if get_parent():
		get_parent().remove_child(self)
	queue_free()


func _exit_tree() -> void:
	# (The start screen left without a flight: the thread is not left behind.)
	_finish_task()
	for model in _made:
		model.free()
	_made.clear()


func _process(delta: float) -> void:
	if _closed:
		return
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		_finish_task()
		if _making == _wanted:
			_put_on(_made)
		else:
			# Another was picked meanwhile: these are kept for later.
			for model in _made:
				model.free()
			if _wait <= 0.0:
				_wait = 0.01
		_made = []
	if _wait > 0.0:
		_wait -= delta
		if _wait <= 0.0 and _task < 0:
			_make()
		elif _wait <= 0.0:
			_wait = 0.01
	if _models.is_empty():
		return
	_time += delta
	_turn.rotation.y = _turned(_time)
	_shown.modulate = _shown.modulate.lerp(Color.WHITE, minf(1.0, 8.0 * delta))
	for model in _models:
		var speeds := PackedFloat32Array()
		speeds.resize(model._props.size())
		speeds.fill(PROP_SPEED)
		model.update(speeds, delta)


## How far the turntable is turned `seconds` after its craft came: the nose
## towards the camera and to its left at first; a tow only sways about that.
func _turned(seconds: float) -> float:
	var start := PI - FROM_SIDE
	if _showing.size() > 1:
		return start + TOW_TURNED + SWAY * sin(TAU * seconds / TURN_SECONDS)
	return start + TAU * seconds / TURN_SECONDS


func _finish_task() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


## Make the models wanted: their measures read off the sim here, the meshes
## made on another thread unless they are kept from before.
func _make() -> void:
	if _wanted == _showing or _wanted.is_empty():
		return
	_making = _wanted.duplicate()
	_measures = []
	var kept := true
	for key in _making:
		var donor: Drone = Drone.new()
		donor.set_airframe(key)
		_measures.append(Model.measures_of(donor))
		donor.free()
		kept = kept and Kit.has_made(key)
	_made = []
	if kept:
		_build()
		_put_on(_made)
		_made = []
		return
	# (Made here first: two threads must not both be the one to make it.)
	Kit.paint_material()
	_task = WorkerThreadPool.add_task(_build, false, "The start screen's craft")


## The models of `_measures`, in no scene yet. (On the thread.)
func _build() -> void:
	var models: Array[Node3D] = []
	for measures in _measures:
		models.append(Model.build_from(measures, null))
	_made = models


## Take the craft shown away and stand `models` (of `_making`) there.
func _put_on(models: Array[Node3D]) -> void:
	for old in _turn.get_children():
		old.free()
	_models = models
	_shadows.clear()
	_pieces.clear()
	_showing = _making.duplicate()
	_turn.scale = Vector3.ONE
	_turn.rotation = Vector3.ZERO
	for k in models.size():
		var model := models[k]
		model.name = "Craft_" + _showing[k]
		model.set_meta("airframe", _showing[k])
		_turn.add_child(model)
		# Its materials are held on to while the start screen is up: a kind
		# of material nothing uses any more loses its compiled shader, and
		# the craft shown again would stall a frame to compile it anew.
		for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
			if mesh.material_override != null and _held.size() < 400:
				_held.append(mesh.material_override)
		# (At rest: no blur to hide the blades.)
		for disc: MeshInstance3D in model._disc_nodes:
			disc.visible = false
		if not _known.has(_showing[k]):
			_known[_showing[k]] = _swept(model)
		var swept: Dictionary = _known[_showing[k]]
		# Standing on the floor, its middle on the axis; the glider of a tow
		# behind the tug, smaller.
		var size := GLIDER_SCALE if k > 0 else 1.0
		var axis := Vector3.ZERO
		if k > 0:
			var ahead: Dictionary = _pieces[0]
			axis = Vector3(0.0, 0.0, 0.78 * (float(ahead["radius"]) + size * float(swept["radius"])))
		model.scale = Vector3.ONE * size
		model.position = axis - size * Vector3(swept["middle"].x, swept["low"], swept["middle"].z)
		var piece := {"axis": axis, "radius": size * float(swept["radius"]), "high": size * (float(swept["high"]) - float(swept["low"])),
				"half": size * (swept["half"] as Vector2)}
		# Its shadow: wider than the craft by a share of its height (the
		# higher it stands, the softer its shadow), but no wider than what
		# the craft sweeps as it turns, which is what is kept in the frame:
		# the shadow must be gone before the frame's edge.
		var soft := 0.25 * float(piece["high"]) + 0.06 * float(piece["radius"])
		var shade := 1.1 * (piece["half"] as Vector2) + Vector2.ONE * soft
		var most := 0.98 * float(piece["radius"])
		piece["shade"] = Vector2(minf(shade.x, most), minf(shade.y, most))
		_pieces.append(piece)
		_shadows.append(_shadow_under(_pieces[-1]))
	# All of it a unit across, whatever it is: one camera, one light and one
	# shadow setting then do for a 65 mm whoop and a 2.8 m glider alike.
	var reach := 0.0
	for piece in _pieces:
		reach = maxf(reach, Vector2(piece["axis"].x, piece["axis"].z).length() + float(piece["radius"]))
	if models.size() > 1:
		_tow_line(models, reach)
	_turn.scale = Vector3.ONE / maxf(reach, 0.001)
	_time = 0.0
	_turn.rotation.y = _turned(0.0)
	_frame_it()
	set_look(_look)
	_write_caption()
	_shown.modulate = Color(0, 0, 0, 0)


## What `model` sweeps as it turns about the upright line through its
## middle: that middle, the radius, its lowest and highest, and half its
## width and length (for its shadow). From its vertices, since the corners
## of the box round a plane lie well outside what its wing tips sweep; a
## propeller counts as the whole circle it turns in.
func _swept(model: Node3D) -> Dictionary:
	var to_model := model.global_transform.affine_inverse()
	var parts: Array = []
	var box := AABB()
	var first := true
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if model._disc_nodes.has(mesh) or mesh.mesh == null:
			continue
		var there: Transform3D = to_model * mesh.global_transform
		var prop: Node3D = null
		for turning: Node3D in model._props:
			if turning == mesh or turning.is_ancestor_of(mesh):
				prop = turning
		var points := _vertices(mesh.mesh)
		if prop != null:
			# The circle its furthest point turns in, about the prop's axis.
			var hub_frame: Transform3D = to_model * prop.global_transform
			var in_hub: Transform3D = hub_frame.affine_inverse() * there
			var out := 0.0
			var along := Vector2(INF, -INF)
			for p in points:
				var q := in_hub * p
				out = maxf(out, Vector2(q.x, q.z).length())
				along = Vector2(minf(along.x, q.y), maxf(along.y, q.y))
			points = PackedVector3Array()
			for step in 16:
				var round := Vector2.from_angle(TAU * step / 16.0) * out
				points.append(hub_frame * Vector3(round.x, along.x, round.y))
				points.append(hub_frame * Vector3(round.x, along.y, round.y))
		else:
			points = there * points
		for p in points:
			box = AABB(p, Vector3.ZERO) if first else box.expand(p)
			first = false
		parts.append(points)
	var middle := box.get_center()
	var radius := 0.0
	for points: PackedVector3Array in parts:
		for p in points:
			radius = maxf(radius, Vector2(p.x - middle.x, p.z - middle.z).length_squared())
	return {"middle": middle, "radius": sqrt(radius), "low": box.position.y, "high": box.end.y, "half": 0.5 * Vector2(box.size.x, box.size.z)}


## The points of `mesh`: its vertices (every few of a big mesh: those left
## out lie beside ones taken), or its box's corners if it is not made of
## vertices of its own.
func _vertices(mesh: Mesh) -> PackedVector3Array:
	var points := PackedVector3Array()
	if mesh is ArrayMesh:
		for surface in mesh.get_surface_count():
			var all: PackedVector3Array = mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
			var step := maxi(1, all.size() / 12000)
			for i in range(0, all.size(), step):
				points.append(all[i])
	if points.is_empty():
		var box := mesh.get_aabb()
		for corner in 8:
			points.append(box.get_endpoint(corner))
	return points


## A soft dark patch on the floor under the craft `piece`, so that it
## stands in the picture and does not float on it.
func _shadow_under(piece: Dictionary) -> MeshInstance3D:
	var patch := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.orientation = PlaneMesh.FACE_Y
	quad.size = 2.0 * (piece["shade"] as Vector2)
	patch.mesh = quad
	var material := ShaderMaterial.new()
	material.shader = preload("res://menu_craft_shadow.gdshader")
	patch.material_override = material
	patch.position = piece["axis"] + Vector3(0.0, 0.0005, 0.0)
	patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	patch.visible = GROUND_SHADOW
	_turn.add_child(patch)
	return patch


## The line of a tow, from the tug's hook to the glider's.
func _tow_line(models: Array[Node3D], reach: float) -> void:
	var ends: Array[Vector3] = []
	for k in 2:
		var hook: Vector3 = _measures[k]["hook"]
		if not hook.is_finite():
			return
		ends.append(models[k].transform * hook)
	var line := MeshInstance3D.new()
	var rope := CylinderMesh.new()
	# (Thicker than a real line, which would not show at this size.)
	var thick := 0.0035 * reach
	rope.top_radius = thick
	rope.bottom_radius = thick
	rope.height = ends[0].distance_to(ends[1])
	rope.radial_segments = 6
	line.mesh = rope
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.85, 0.82, 0.70)
	material.roughness = 0.8
	line.material_override = material
	line.position = 0.5 * (ends[0] + ends[1])
	line.basis = Basis(Quaternion(Vector3.UP, (ends[1] - ends[0]).normalized()))
	_turn.add_child(line)


## Where on the picture the craft's frame is: the middle of its top left
## quarter, as wide as that quarter (the user's wish: the map's own sights
## keep the rest of the picture).
func _frame() -> Rect2:
	var wide := 0.5 * size.x
	var high := minf(wide / SHAPE, 0.5 * size.y)
	return Rect2(0.25 * size.x - 0.5 * wide, 0.25 * size.y - 0.5 * high, wide, high)


## How many of the screen's pixels one unit of this control is.
func _pixels() -> float:
	if not is_inside_tree():
		return 1.0
	return (get_viewport().get_screen_transform() * get_global_transform_with_canvas()).get_scale().x


func _lay_out() -> void:
	if _shown == null:
		return
	var frame := _frame()
	_shown.position = frame.position
	_shown.size = frame.size
	var pixels := frame.size * _pixels() * float(oversampling())
	_view.size = Vector2i(clampi(roundi(pixels.x), 16, 4096), clampi(roundi(pixels.y), 16, 4096))
	_frame_it()
	_write_caption()


## Stand the camera so that what the craft sweeps as it turns fills the
## frame's width (or its height, if it is tall) and stands on `FLOOR`.
func _frame_it() -> void:
	if _pieces.is_empty():
		return
	var grow := _turn.scale.x
	var turns: Array[float] = [0.0]
	if _pieces.size() > 1:
		turns = []
		for step in 5:
			turns.append(PI - FROM_SIDE + TOW_TURNED + SWAY * (step / 2.0 - 1.0))
	# A craft alone turns all the way round: the rims of what it sweeps.
	# The two of a tow only sway: the corners of the box round each, at
	# each turn the table will have.
	var points := PackedVector3Array()
	for turned in turns:
		var table := Basis(Vector3.UP, turned).scaled(Vector3.ONE * grow)
		for piece in _pieces:
			var half: Vector2 = piece["half"]
			for step in 12 if _pieces.size() == 1 else 4:
				var round := Vector2.from_angle(TAU * step / 12.0) * float(piece["radius"])
				if _pieces.size() > 1:
					round = Vector2(half.x if step % 2 == 0 else -half.x, half.y if step < 2 else -half.y)
				for y: float in [0.0, piece["high"]]:
					points.append(table * (piece["axis"] + Vector3(round.x, y, round.y)))
			# (And its shadow's ends, which reach past the box.)
			var shade: Vector2 = piece["shade"]
			for end: Vector2 in [Vector2(shade.x, 0.0), Vector2(-shade.x, 0.0), Vector2(0.0, shade.y), Vector2(0.0, -shade.y)] if GROUND_SHADOW and _pieces.size() > 1 else []:
				points.append(table * (piece["axis"] + Vector3(end.x, 0.0, end.y)))
	var aspect := float(_view.size.x) / float(_view.size.y)
	var slope := tan(deg_to_rad(0.5 * FOV))
	var look := Basis(Vector3.RIGHT, -FROM_ABOVE)
	# The camera looks along -Z of `look`, from `far` away, moved by
	# `slide` and `lift` along its own right and up. Further is smaller:
	# the nearest that fits.
	var near := 0.5
	var far := 60.0
	var slide := 0.0
	var lift := 0.0
	for attempt in 3:
		var low := near
		var high := far
		# (The first search is over all distances, the others close by.)
		for halving in 14 if attempt == 0 else 9:
			var mid := 0.5 * (low + high)
			var seen := _seen(points, look, mid, slide, lift, slope, aspect)
			if seen[1] - seen[0] <= 2.0 * FILL and seen[3] - seen[2] <= CEILING - FLOOR:
				high = mid
			else:
				low = mid
		var seen := _seen(points, look, high, slide, lift, slope, aspect)
		# Sideways until it is in the middle, down (or up) until the lowest
		# of it is on the floor line.
		slide += 0.5 * (seen[0] + seen[1]) * slope * aspect * high
		lift += (seen[2] - FLOOR) * slope * high
		far = high * 1.5
		near = high * 0.5
		_camera.transform = Transform3D(look, look * Vector3(slide, lift, high))
		_camera.near = maxf(0.05, high - 2.5)
		_camera.far = high + 6.0


## What the camera `far` away sees of `points`: the furthest left and right,
## the lowest and the highest, in half frames from the frame's middle.
func _seen(points: PackedVector3Array, look: Basis, far: float, slide: float, lift: float, slope: float, aspect: float) -> PackedFloat32Array:
	var from := look * Vector3(slide, lift, far)
	var back := look.inverse()
	var seen := PackedFloat32Array([INF, -INF, INF, -INF])
	for p in points:
		var q := back * (p - from)
		var deep := maxf(-q.z, 0.001)
		var across := q.x / (deep * slope * aspect)
		var up := q.y / (deep * slope)
		seen[0] = minf(seen[0], across)
		seen[1] = maxf(seen[1], across)
		seen[2] = minf(seen[2], up)
		seen[3] = maxf(seen[3], up)
	return seen


## Where the craft's own vertices are on the frame, as the camera sees them
## now: from (0, 0) top left to (1, 1). For the test of the framing.
func bounds_in_frame() -> Rect2:
	var bounds := Rect2()
	var first := true
	for model in _models:
		for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
			if model._disc_nodes.has(mesh) or mesh.mesh == null:
				continue
			for p in mesh.global_transform * _vertices(mesh.mesh):
				var at := _camera.unproject_position(p) / Vector2(_view.size)
				bounds = Rect2(at, Vector2.ZERO) if first else bounds.expand(at)
				first = false
	return bounds


## The name and the figures of the craft on its chip, where there is room
## for them: all of what the list says before its colon, else the name
## alone, else nothing.
func _write_caption() -> void:
	if _caption == null:
		return
	var frame := _frame()
	var font := _caption.get_theme_font("font")
	var letters := _caption.get_theme_font_size("font_size")
	var pad := _caption.get_theme_stylebox("normal").get_minimum_size()
	var text := _said
	_caption.visible = false
	for cut: String in [_said, _said.get_slice(",", 0)]:
		if cut != "" and font.get_string_size(cut, HORIZONTAL_ALIGNMENT_LEFT, -1, letters).x + pad.x <= size.x - 2.0 * CHIP_IN:
			text = cut
			_caption.visible = not _showing.is_empty() and frame.size.y > 90.0
			break
	_caption.text = text
	_caption.size = _caption.get_combined_minimum_size()
	_caption.position = Vector2(CHIP_IN, size.y - CHIP_IN - _caption.size.y)
