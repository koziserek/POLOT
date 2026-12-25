extends Node3D
## An island in the open sea, with a swell that really comes ashore: it
## shoals, breaks on the reef and the beaches, runs up the sand and drains
## back, wraps round the stacks and washes over the sandbar. Two kilometres
## of sea are simulated (see shore/shore_sim.gd); beyond that the water runs
## on to the horizon as plain swell.
##
## The land: one island of two hills with a crescent bay of sand facing the
## swell, cliffs along its north and east, an islet with sea stacks off its
## north-west, a reef that the waves trip over, and a low sand cay joined
## to the south shore by a bar that is awash.
##
## Like any map it is a plain scene: main.gd starts the drone at "Spawn" and
## makes solid whatever is solid. The ground is solid as it is; the sea is
## solid at still-water level, so a drone that comes down in it stays afloat.
##
## North is -Z and the swell comes from the west (-X).

const Sea := preload("res://maps/shore/shore_sim.gd")
const Vegetation := preload("res://maps/vegetation.gd")
const Kit := preload("res://maps/course_kit.gd")
const SunShadow := preload("res://maps/sun_shadow.gd")
const Loading := preload("res://loading.gd")
const TEX := "res://maps/shore/tex/"

## The simulated sea: cells per side, a metre each, centred on the origin.
const CELLS := 2048
const HALF := 1024.0
## Deep enough that the swell crosses the open water without steepening
## into a bore: that is for the shallows.
const OPEN_DEPTH := 32.0
## Seconds of sea run before the map is seen, so the swell is already
## breaking on the shores when the flight starts. The card needs seconds for
## it (some five on a fast one, many more on a small one): it is done over
## the first pictures, behind the loading screen (`_cover`).
const RUN_AHEAD := 100.0
## The open water goes on this far beyond the simulated sea.
const HORIZON := 45000.0
## Water-surface squares across the simulated sea.
const SURFACE := 768
## The sea is solid here, a little under still water.
const AFLOAT := -0.3
## Bump when the land's shape changes in a way its source text does not show.
const BED_VERSION := 1

## The island's own course. Off when another track is laid over the map.
@export var race_course := true

## The course, as points the racing line passes over: out of the field and
## north up the beach, round the sea stack off the bay's north end, back
## south over the water of the bay, over the pier, down through the tower
## on the south beach and in to the field again. Some 940 m.
const COURSE := [
	["arch", Vector2(36, 46)],
	["gate", Vector2(4, 40)],
	["gate", Vector2(-22, -10)],
	["gate", Vector2(-55, -70)],
	["high", Vector2(-95, -125)],
	["gate", Vector2(-130, -228)],
	["gate", Vector2(-195, -222)],
	["high", Vector2(-185, -160)],
	["gate", Vector2(-140, -85)],
	["gate", Vector2(-105, 5)],
	["high", Vector2(-78, 68)],
	["dive", Vector2(-45, 150)],
	["gate", Vector2(5, 95)],
	["flag", Vector2(62, 62)],
]
## A piece that would stand in water stands on a float, its deck this high
## over still water: the swell passes under it.
const FLOAT_DECK := 0.9

## The level ground the flights start from, behind the bay.
const FIELD := Vector2(52.0, 46.0)
const FIELD_HEIGHT := 4.4

var sea: Node
## The loading screen again, over the flight, while the swell comes in, and
## its bar.
var _cover: CanvasLayer
var _cover_bar: ProgressBar
## The chop the wind raises on the open water (shore/ocean/).
var _wind_sea: WaveGenerator
var _wind_waves: Array[WaveCascadeParameters] = []
var _wind_disp := Texture2DArrayRD.new()
var _wind_norm := Texture2DArrayRD.new()
var _coast := FastNoiseLite.new()
var _hills := FastNoiseLite.new()
var _fine := FastNoiseLite.new()
var _woods := FastNoiseLite.new()
## The bed's height at every corner of the sea's grid, row by row from the
## north: what the solver, the picture and the collider are all made from.
var _corners := PackedFloat32Array()
var _rows: Array = []
var _rng := RandomNumberGenerator.new()
var _grass := -1
var _scrub := -1


func _init() -> void:
	_coast.seed = 4
	_coast.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_coast.fractal_octaves = 3
	_coast.frequency = 1.0 / 210.0
	_hills.seed = 9
	_hills.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_hills.fractal_octaves = 4
	_hills.frequency = 1.0 / 150.0
	_fine.seed = 2
	_fine.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_fine.fractal_octaves = 2
	_fine.frequency = 1.0 / 26.0
	_woods.seed = 31
	_woods.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_woods.fractal_octaves = 3
	_woods.frequency = 1.0 / 120.0
	_rng.seed = 5


func _ready() -> void:
	set_meta("view_distance", 60000.0)
	_shape_bed()
	_build_sky_and_light()
	_build_sea()
	_build_land()
	_build_plants()
	_build_works()
	if race_course:
		_build_course()
	_place_spawns()


# --- The shape of the land -------------------------------------------------

static func _smin(a: float, b: float, k: float) -> float:
	var h := clampf(0.5 + 0.5 * (b - a) / k, 0.0, 1.0)
	return lerpf(b, a, h) - k * h * (1.0 - h)


static func _smax(a: float, b: float, k: float) -> float:
	return -_smin(-a, -b, k)


static func _bell(x: float, z: float, cx: float, cz: float, radius: float) -> float:
	return exp(-((x - cx) * (x - cx) + (z - cz) * (z - cz)) / (radius * radius))


static func _from_line(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	return p.distance_to(a + ab * clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0))


static func _hash(cx: float, cz: float, a: float, b: float) -> float:
	return fposmod(sin(cx * a + cz * b) * 43758.5453, 1.0)


## Round boulders on a jittered 7 m grid: the height of the one over (x, z).
static func _boulders(x: float, z: float) -> float:
	var best := 0.0
	var cell_x := floorf(x / 7.0)
	var cell_z := floorf(z / 7.0)
	for ox in range(-1, 2):
		for oz in range(-1, 2):
			var cx := cell_x + ox
			var cz := cell_z + oz
			if _hash(cx, cz, 419.2, 371.9) < 0.45:
				continue
			var hx := _hash(cx, cz, 127.1, 311.7)
			var hz := _hash(cx, cz, 269.5, 183.3)
			var radius := 2.2 + 2.6 * hx
			var dx := x - (cx + 0.15 + 0.7 * hx) * 7.0
			var dz := z - (cz + 0.15 + 0.7 * hz) * 7.0
			var d := (dx * dx + dz * dz) / (radius * radius)
			if d < 1.0:
				best = maxf(best, (1.0 + 1.6 * hz) * pow(1.0 - d, 1.5))
	return best


## The profile of a sandy shore `t` metres inland of the waterline (out to
## sea is negative): 1 in 18 at the waterline, 1 in 10 below it, then
## steeply down to the deep.
static func _beach(t: float) -> float:
	if t < -40.0:
		return -4.0 + 0.24 * (t + 40.0)
	return lerpf(0.10, 0.055, smoothstep(-30.0, 10.0, t)) * t


## A rock standing out of the sea: sheer above the water, a steep foot below.
func _stack(h: float, x: float, z: float, cx: float, cz: float, radius: float, top: float) -> float:
	var t := radius - Vector2(x - cx, z - cz).length() + _coast.get_noise_2d(x * 3.0, z * 3.0) * radius * 0.3
	if t < -130.0:
		return h
	var rock := _smin(t * (2.6 if t > 0.0 else 0.5), top * (1.0 + 0.2 * _coast.get_noise_2d(x * 2.0 + 70.0, z * 2.0)), 3.0)
	return _smax(h, rock, 2.0)


## Height of the bed at (x, z), m: the sea floor, or the land. Still water is 0.
func _bed(x: float, z: float) -> float:
	var floor_y := -OPEN_DEPTH + 1.8 * sin(x * 0.0035 + 0.7) * cos(z * 0.0041 + 1.9) + 1.1 * sin(x * 0.0102 + 3.1) * sin(z * 0.0093 + 0.8)
	var wobble := _coast.get_noise_2d(x, z) * 36.0 + _fine.get_noise_2d(x, z) * 4.0

	# The island: two round lobes, and a bite out of the west for the bay.
	# `t` is metres inland of the shoreline.
	var north := 330.0 - Vector2(x - 160.0, z + 40.0).length()
	var south := 215.0 - Vector2(x - 60.0, z - 300.0).length()
	var t := _smax(north, south, 60.0) + wobble
	var bay := Vector2(x + 270.0, z - 50.0).length() - 235.0
	t = _smin(t, bay + wobble * 0.25, 40.0)

	var h := floor_y
	if t > -320.0:
		# A long back to the north-east and a round top over the south.
		var hill := 58.0 * _bell(x, z, 285.0, -150.0, 190.0) + 26.0 * _bell(x, z, 190.0, 40.0, 150.0) + 30.0 * _bell(x, z, 80.0, 300.0, 115.0)
		hill *= 1.0 + 0.22 * _hills.get_noise_2d(x, z)
		hill += 3.0 * _hills.get_noise_2d(x * 2.3 + 50.0, z * 2.3) + 0.5 * _fine.get_noise_2d(x * 1.5, z * 1.5)
		# Cliffs along the north and east; sand everywhere else.
		var out := Vector2(x - 160.0, z + 40.0).normalized()
		var cliff := smoothstep(0.1, 0.55, out.dot(Vector2(0.55, -0.83)) + 0.4 * _coast.get_noise_2d(x * 1.7 + 300.0, z * 1.7))
		# A beach, a berm, then the ground rising inland.
		var sand := _smin(_beach(t), 2.6, 1.5) + maxf(0.8 + hill, 0.0) * smoothstep(30.0, 170.0, t)
		var rock := t * (0.34 if t < 0.0 else 1.7)
		rock = _smin(rock, 10.0 + maxf(hill, 0.0) * 1.05, 5.0)
		var land := lerpf(sand, rock, cliff)
		# Boulders in the surf where sand gives way to cliff.
		var stony := cliff * (1.0 - cliff) * 4.0
		if stony > 0.05 and land > -2.5 and land < 1.4:
			land += _boulders(x, z) * stony * smoothstep(-2.5, -1.2, land) * (1.0 - smoothstep(0.6, 1.4, land))
		# The flying field: level ground behind the bay.
		var field := 1.0 - smoothstep(20.0, 48.0, Vector2(x - FIELD.x, z - FIELD.y).length())
		land = lerpf(land, FIELD_HEIGHT, field)
		h = _smax(h, land, 2.5)

	# The islet and its stacks, off the north-west.
	if x < -150.0 and z < -150.0:
		h = _stack(h, x, z, -385.0, -430.0, 55.0, 19.0)
		h = _stack(h, x, z, -300.0, -388.0, 13.0, 24.0)
		h = _stack(h, x, z, -455.0, -350.0, 9.0, 14.0)
		h = _stack(h, x, z, -330.0, -500.0, 7.0, 9.0)
	# A stack off each end of the bay.
	h = _stack(h, x, z, -165.0, -205.0, 11.0, 17.0)
	h = _stack(h, x, z, -150.0, 285.0, 8.0, 11.0)

	# The reef: its crest a metre and a half under, where the swell trips.
	var reef := Vector2(x + 540.0, z + 150.0).length_squared()
	h = _smax(h, floor_y + (OPEN_DEPTH - 1.5) * exp(-reef / (120.0 * 120.0)), 2.5)

	# The sand cay and the bar that joins it to the south shore, awash.
	var cay := 115.0 - Vector2(x + 330.0, z - 520.0).length() + wobble * 0.5
	if cay > -320.0:
		var sand := _smin(_beach(cay), 2.0, 1.5) + 1.6 * smoothstep(25.0, 75.0, cay) * (0.6 + 0.4 * _fine.get_noise_2d(x, z))
		h = _smax(h, sand, 2.5)
	var bar := _from_line(Vector2(x, z), Vector2(-245.0, 485.0), Vector2(-60.0, 405.0))
	h = maxf(h, -0.3 + 0.25 * _fine.get_noise_2d(x * 0.6, z * 0.6) - 0.05 * maxf(bar - 10.0, 0.0))
	return h


func _shape_row(j: int) -> void:
	var row := PackedFloat32Array()
	row.resize(CELLS + 1)
	var z := j - HALF
	for i in CELLS + 1:
		row[i] = _bed(i - HALF, z)
	_rows[j] = row


## Work out the bed at every corner of the sea's grid, or read it from the
## copy kept from last time: four million heights take some seconds.
func _shape_bed() -> void:
	var source := FileAccess.get_file_as_string((get_script() as Script).resource_path)
	var kept := "user://islands_bed_%d_%d.bin" % [BED_VERSION, source.hash()]
	var size := (CELLS + 1) * (CELLS + 1)
	if FileAccess.file_exists(kept):
		_corners = FileAccess.get_file_as_bytes(kept).to_float32_array()
		if _corners.size() == size:
			return
	_rows.resize(CELLS + 1)
	var task := WorkerThreadPool.add_group_task(_shape_row, CELLS + 1, -1, true, "The islands' bed")
	WorkerThreadPool.wait_for_group_task_completion(task)
	_corners = PackedFloat32Array()
	for row: PackedFloat32Array in _rows:
		_corners.append_array(row)
	_rows.clear()
	for old in DirAccess.get_files_at("user://"):
		if old.begins_with("islands_bed_"):
			DirAccess.remove_absolute("user://" + old)
	var file := FileAccess.open(kept, FileAccess.WRITE)
	if file:
		file.store_buffer(_corners.to_byte_array())


## Height of the ground or the sea bed at a point, m.
func bed(x: float, z: float) -> float:
	var fx := clampf(x + HALF, 0.0, CELLS - 0.001)
	var fz := clampf(z + HALF, 0.0, CELLS - 0.001)
	var i := int(fx)
	var j := int(fz)
	var u := fx - i
	var v := fz - j
	var k := j * (CELLS + 1) + i
	return lerpf(lerpf(_corners[k], _corners[k + 1], u), lerpf(_corners[k + CELLS + 1], _corners[k + CELLS + 2], u), v)


## Height of what a thing would stand on: the ground, or the sea.
func height(x: float, z: float) -> float:
	return maxf(bed(x, z), 0.0)


## How steep the ground is at a point: 0 level, 1 a wall.
func steepness(x: float, z: float) -> float:
	var dx := bed(x + 1.5, z) - bed(x - 1.5, z)
	var dz := bed(x, z + 1.5) - bed(x, z - 1.5)
	return 1.0 - Vector3(-dx, 3.0, -dz).normalized().y


# --- Light -----------------------------------------------------------------

func _build_sky_and_light() -> void:
	# The sun stands over the sea to the south-west: the bay looks into its
	# glitter in the afternoon.
	var elevation := deg_to_rad(34.0)
	var bearing := Vector2(-0.78, 0.62).normalized()
	var to_sun := Vector3(bearing.x * cos(elevation), sin(elevation), bearing.y * cos(elevation))
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.basis = Basis.looking_at(-to_sun)
	sun.light_color = Color(1.0, 0.93, 0.82)
	sun.light_energy = 2.8
	SunShadow.apply(sun, 900.0)
	add_child(sun)

	var clouds := FastNoiseLite.new()
	clouds.noise_type = FastNoiseLite.TYPE_SIMPLEX
	clouds.fractal_octaves = 5
	clouds.frequency = 0.007
	var cloud_tex := NoiseTexture2D.new()
	cloud_tex.width = 512
	cloud_tex.height = 512
	cloud_tex.seamless = true
	cloud_tex.generate_mipmaps = true
	cloud_tex.noise = clouds
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = preload("res://maps/shaders/sky.gdshader")
	sky_mat.set_shader_parameter("cloud_noise", cloud_tex)
	sky_mat.set_shader_parameter("zenith", Color(0.08, 0.25, 0.64))
	sky_mat.set_shader_parameter("horizon", Color(0.66, 0.76, 0.88))
	sky_mat.set_shader_parameter("sun_glow", Color(1.0, 0.86, 0.66))
	# Below the horizon the sky's picture is sea, not earth: rough water
	# (the aerated face of a breaking wave) mirrors a blur of it, and went
	# brown.
	sky_mat.set_shader_parameter("ground", Color(0.07, 0.20, 0.27))
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_256

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 1.05
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.0
	env.tonemap_white = 6.0
	# Sea haze: thin, so the horizon is a line and not a wall.
	env.fog_enabled = true
	env.fog_light_color = Color(0.66, 0.75, 0.86)
	env.fog_density = 0.00009
	env.fog_aerial_perspective = 0.7
	env.fog_sun_scatter = 0.12
	env.fog_sky_affect = 0.0
	env.glow_enabled = true
	env.glow_intensity = 0.45
	env.glow_bloom = 0.03
	env.glow_hdr_threshold = 1.2
	env.ssao_enabled = true
	env.ssao_radius = 1.5
	env.ssao_intensity = 1.5
	# No reflections worked out from the picture: on the steep faces of
	# waves they are smears of whatever colour is near, and the sea is the
	# better for mirroring the sky alone.
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.05
	env.adjustment_saturation = 1.08
	var world_env := WorldEnvironment.new()
	world_env.name = "Environment"
	world_env.environment = env
	add_child(world_env)


# --- The sea -----------------------------------------------------------------

func _build_sea() -> void:
	sea = Sea.new()
	sea.name = "Sea"
	# A fresh wind raises the swell.
	var Settings := preload("res://settings.gd")
	sea.wave_amp = lerpf(1.1, 1.7, clampf(Settings.wind_kmh / 60.0, 0.0, 1.0)) if Settings.from_menu else 1.2
	add_child(sea)
	sea.wave_depth = OPEN_DEPTH
	sea.step = 0.007
	sea.start(CELLS, 1.0, _corners)
	if not OS.has_environment("POLOT_SEA_COLD"):
		sea.run_ahead(RUN_AHEAD)
		if sea.ahead() < 1.0:
			_cover_the_view()

	# The surface: fine squares over the simulated sea, then ever wider ones
	# out to the horizon.
	var lines := PackedFloat32Array()
	var outer := PackedFloat32Array()
	var step := 2.0 * HALF / SURFACE
	var reach := HALF
	while reach < HORIZON:
		step *= 1.22
		reach += step
		outer.append(reach)
	for k in range(outer.size() - 1, -1, -1):
		lines.append(-outer[k])
	for k in SURFACE + 1:
		lines.append(-HALF + 2.0 * HALF * k / SURFACE)
	lines.append_array(outer)
	var n := lines.size()
	var vertices := PackedVector3Array()
	vertices.resize(n * n)
	for j in n:
		for i in n:
			vertices[j * n + i] = Vector3(lines[i], 0.0, lines[j])
	var indices := PackedInt32Array()
	indices.resize((n - 1) * (n - 1) * 6)
	var at := 0
	for j in n - 1:
		for i in n - 1:
			var a := j * n + i
			indices[at] = a
			indices[at + 1] = a + 1
			indices[at + 2] = a + n
			indices[at + 3] = a + 1
			indices[at + 4] = a + n + 1
			indices[at + 5] = a + n
			at += 6
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	var mat := ShaderMaterial.new()
	mat.shader = preload("res://maps/shore/water.gdshader")
	mat.set_shader_parameter("tx_state", sea.tex_state)
	mat.set_shader_parameter("tx_bottom", sea.tex_bottom)
	mat.set_shader_parameter("tx_derived", sea.tex_derived)
	mat.set_shader_parameter("lace_tex", load(TEX + "voronoi_lace.png"))
	mat.set_shader_parameter("flow_noise_tex", load(TEX + "flow_noise.png"))
	mat.set_shader_parameter("detail_normal_tex", load(TEX + "detail_ripple_normal.png"))
	mat.set_shader_parameter("DOMAIN_SIZE", 2.0 * HALF)
	mat.set_shader_parameter("GRID_RES", float(CELLS))
	mat.set_shader_parameter("domain_origin", Vector2(-HALF, -HALF))
	mat.set_shader_parameter("open_depth", OPEN_DEPTH)
	# As the original sets its open sea: a visual swell on the deep water,
	# foam torn into patches, coarser lace, the cheap ripples.
	mat.set_shader_parameter("gerstner_amp", 0.6)
	mat.set_shader_parameter("lace_scale_coarse", 1.6)
	mat.set_shader_parameter("lace_scale_fine", 0.18)
	mat.set_shader_parameter("detail_base", 0.55)
	mat.set_shader_parameter("foam_breakup", 0.8)
	mat.set_shader_parameter("breakup_scale", 7.0)
	mat.set_shader_parameter("tuck_h", 0.06)
	mat.set_shader_parameter("foam_albedo", Vector3(0.72, 0.72, 0.72))
	mat.set_shader_parameter("detail_use_tex", 1.0)
	_raise_wind_sea(mat)
	var water := MeshInstance3D.new()
	water.name = "Water"
	water.mesh = mesh
	water.material_override = mat
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	water.custom_aabb = AABB(Vector3(-HORIZON, -40.0, -HORIZON), Vector3(2.0 * HORIZON, 80.0, 2.0 * HORIZON))
	water.add_to_group("no_collision")
	add_child(water)


## The wind's own sea on the open water: short, steep, many-crested waves
## from a spectrum for the wind chosen on the start screen, running the way
## it blows, with whitecaps from a fresh breeze up. In a calm it is a light
## chop from the west, with the swell.
func _raise_wind_sea(mat: ShaderMaterial) -> void:
	if RenderingServer.get_rendering_device() == null:
		return
	var Settings := preload("res://settings.gd")
	var air := Settings.wind_velocity() if Settings.from_menu else Vector3.ZERO
	var blowing := clampf(air.length(), 4.0, 16.0)
	var toward := rad_to_deg(atan2(air.z, air.x)) if air.length() > 0.5 else 0.0
	# Tile length (m), how much it moves the surface, how much it tilts it,
	# its wind as a share of the wind blowing, its foam.
	var scales := PackedVector4Array()
	# The spectrum is for a sea the wind has had a long reach to raise, and
	# is high even for a light wind: it is scaled down for anything less
	# than a gale.
	var strength := (blowing - 4.0) / 12.0
	var height := lerpf(0.22, 1.0, strength)
	for spec: Array in [[88.0, 1.0, 1.0, 1.0, 1.0], [57.0, 0.75, 1.0, 0.5, 0.0], [16.0, 0.0, 0.25, 2.0, 0.4]]:
		var waves := WaveCascadeParameters.new()
		waves.tile_length = Vector2(spec[0], spec[0])
		waves.displacement_scale = spec[1]
		waves.normal_scale = spec[2]
		waves.wind_speed = blowing * float(spec[3])
		waves.wind_direction = toward
		waves.fetch_length = 150.0
		waves.spread = 0.3
		waves.whitecap = 0.5
		waves.foam_amount = clampf((blowing - 6.0) * 1.2, 0.0, 8.0) * float(spec[4])
		waves.spectrum_seed = Vector2i(_rng.randi_range(-10000, 10000), _rng.randi_range(-10000, 10000))
		waves.time = 120.0 + PI * _wind_waves.size()
		_wind_waves.append(waves)
		scales.append(Vector4(1.0 / spec[0], 1.0 / spec[0], spec[1] * height, spec[2] * lerpf(0.45, 1.0, strength)))
	_wind_sea = WaveGenerator.new()
	_wind_sea.name = "WindSea"
	# 512 squared: the generator gives wild heights at 256.
	_wind_sea.map_size = 512
	_wind_sea.init_gpu(_wind_waves.size())
	add_child(_wind_sea)
	_wind_disp.texture_rd_rid = _wind_sea.descriptors[&"displacement_map"].rid
	_wind_norm.texture_rd_rid = _wind_sea.descriptors[&"normal_map"].rid
	mat.set_shader_parameter("wind_disp", _wind_disp)
	mat.set_shader_parameter("wind_norm", _wind_norm)
	mat.set_shader_parameter("wind_scales", scales)
	mat.set_shader_parameter("wind_sea", 1.0)


## The loading screen over the whole window, above all the flight draws,
## until the sea has been run ahead: what is under it is a sea still at
## rest. Its bar goes on from where the loading screen's stopped.
func _cover_the_view() -> void:
	_cover = CanvasLayer.new()
	_cover.name = "IslandsSeaCover"
	_cover.layer = 128
	var screen := Control.new()
	_cover.add_child(screen)
	_cover_bar = Loading.lay_out(screen, scene_file_path if scene_file_path != "" else "islands",
			"The swell is coming in to the shores")[0]
	_cover_bar.value = Loading.SET_UP
	# On the window itself, not on this map: with two players the map is in
	# one player's half. (Later: the window is still being put together.)
	get_tree().root.add_child.call_deferred(_cover)


## Whether the loading screen is still over the view: the flight stands
## still meanwhile, and nothing arms it (main.gd, `_hold_for_map`).
func covers_the_view() -> bool:
	return _cover != null


func _uncover() -> void:
	if _cover:
		_cover.queue_free()
		_cover = null
		_cover_bar = null


func _process(delta: float) -> void:
	if _cover:
		var done: float = sea.ahead()
		_cover_bar.value = lerpf(Loading.SET_UP, 1.0, done)
		if done < 1.0:
			# The wind's sea waits too: it starts when the view opens, as it
			# did when all this was done before the first picture.
			return
		_uncover()
	if _wind_sea:
		_wind_sea.update(delta, _wind_waves)


func _exit_tree() -> void:
	_uncover()
	# The maps go back before the generator that owns them.
	_wind_disp.texture_rd_rid = RID()
	_wind_norm.texture_rd_rid = RID()


# --- The land ----------------------------------------------------------------

func _build_land() -> void:
	# The picture: a plane that the shader lifts to the solver's own bed.
	var plane := PlaneMesh.new()
	plane.size = Vector2(2.0 * HALF, 2.0 * HALF)
	plane.subdivide_width = CELLS / 2 - 2
	plane.subdivide_depth = CELLS / 2 - 2
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://maps/shore/land.gdshader")
	mat.set_shader_parameter("DOMAIN_SIZE", 2.0 * HALF)
	mat.set_shader_parameter("GRID_RES", float(CELLS))
	mat.set_shader_parameter("domain_origin", Vector2(-HALF, -HALF))
	mat.set_shader_parameter("tx_bottom", sea.tex_bottom)
	mat.set_shader_parameter("tx_ground", sea.tex_ground)
	mat.set_shader_parameter("lace_tex", load(TEX + "voronoi_lace.png"))
	for set_name: Array in [["sand", "coast_sand_01"], ["grass", "aerial_grass_rock"], ["rocks", "coast_sand_rocks_02"]]:
		mat.set_shader_parameter(set_name[0] + "_diff", load(TEX + set_name[1] + "_diff.jpg"))
		mat.set_shader_parameter(set_name[0] + "_nor", load(TEX + set_name[1] + "_nor_gl.jpg"))
		mat.set_shader_parameter(set_name[0] + "_arm", load(TEX + set_name[1] + "_arm.jpg"))
	mat.set_shader_parameter("aerial_diff", load(TEX + "aerial_beach_01_diff.jpg"))
	var land := MeshInstance3D.new()
	land.name = "Land"
	land.mesh = plane
	land.material_override = mat
	land.custom_aabb = AABB(Vector3(-HALF, -60.0, -HALF), Vector3(2.0 * HALF, 240.0, 2.0 * HALF))
	land.add_to_group("no_collision")
	add_child(land)

	# What is solid: the ground at every other corner, wherever it comes
	# near the surface, and the sea itself.
	var faces := PackedVector3Array()
	var stride := CELLS + 1
	for j in range(0, CELLS, 2):
		for i in range(0, CELLS, 2):
			var k := j * stride + i
			var a := _corners[k]
			var b := _corners[k + 2]
			var c := _corners[k + 2 * stride]
			var d := _corners[k + 2 * stride + 2]
			if maxf(maxf(a, b), maxf(c, d)) < AFLOAT - 0.4:
				continue
			var x := i - HALF
			var z := j - HALF
			var pa := Vector3(x, a, z)
			var pb := Vector3(x + 2.0, b, z)
			var pc := Vector3(x, c, z + 2.0)
			var pd := Vector3(x + 2.0, d, z + 2.0)
			faces.append_array([pa, pb, pc, pb, pd, pc])
	var solid := Node3D.new()
	solid.name = "Ground"
	solid.set_meta("collision_faces", faces)
	solid.set_meta("ground_plane", AFLOAT)
	# What the optical flow sensor sees out at sea: the water, not the bed.
	solid.set_meta("water_level", 0.0)
	add_child(solid)


# --- Plants ------------------------------------------------------------------

## What grows on the open ground at (x, z), for the plants' `cover_at`.
func _cover_at(x: float, z: float) -> int:
	if absf(x) > HALF - 2.0 or absf(z) > HALF - 2.0:
		return -1
	var y := bed(x, z)
	if y < 3.0 or steepness(x, z) > 0.14:
		return -1
	if Vector2(x - FIELD.x, z - FIELD.y).length() < 26.0:
		return -1
	return _scrub if y > 22.0 else _grass


func _build_plants() -> void:
	var plants: Node3D = Vegetation.new()
	plants.name = "Plants"
	plants.height_at = bed
	plants.cover_at = _cover_at
	var turf := Color(0.20, 0.24, 0.10).srgb_to_linear()
	var dry := Color(0.30, 0.29, 0.14).srgb_to_linear()
	_grass = plants.add_cover(4.0, [
		{"tile": Vegetation.Cover.GRASS, "share": 9.0, "tall": [0.18, 0.4], "wide": 1.7, "tint": plants.tint_for(Vegetation.Cover.GRASS, turf, 1.3)},
		{"tile": Vegetation.Cover.SEED_GRASS, "share": 4.0, "tall": [0.45, 0.8], "wide": 0.9, "reach": 110.0, "tint": plants.tint_for(Vegetation.Cover.SEED_GRASS, turf, 1.6)},
		{"tile": Vegetation.Cover.DAISY, "share": 1.0, "tall": [0.25, 0.4], "wide": 1.1, "patchy": true, "tint": Color(1.25, 1.25, 1.25)},
	], 0.0016)
	_scrub = plants.add_cover(2.6, [
		{"tile": Vegetation.Cover.SEED_GRASS, "share": 6.0, "tall": [0.4, 0.75], "wide": 0.9, "reach": 110.0, "tint": plants.tint_for(Vegetation.Cover.SEED_GRASS, dry, 1.6)},
		{"tile": Vegetation.Cover.WEED, "share": 3.0, "tall": [0.2, 0.45], "wide": 1.4, "tint": plants.tint_for(Vegetation.Cover.WEED, dry, 1.2)},
	], 0.004)

	# Stone pines behind the beaches and over the lower slopes, oaks in the
	# folds of the hills, a few cypresses by the field.
	var spacing := 9.0
	var count := int(2.0 * 620.0 / spacing)
	for gz in count:
		for gx in count:
			var x := -560.0 + gx * spacing + _rng.randf_range(-3.5, 3.5)
			var z := -460.0 + gz * spacing + _rng.randf_range(-3.5, 3.5)
			var y := bed(x, z)
			if y < 2.6 or steepness(x, z) > 0.2:
				continue
			if Vector2(x - FIELD.x, z - FIELD.y).length() < 42.0:
				continue
			var wooded := _woods.get_noise_2d(x, z)
			# Thick on the middle slopes, thinning to the bare tops and the sand.
			var want := smoothstep(-0.35, 0.25, wooded) * smoothstep(2.6, 6.0, y) * (1.0 - smoothstep(48.0, 72.0, y))
			if _rng.randf() > want * 0.8:
				continue
			var shade := Color(1.0, 1.0, 1.0).lerp(Color(0.82, 0.9, 0.72), _rng.randf())
			if y < 14.0 or wooded < 0.05:
				plants.plant(&"pine", Vector3(x, y - 0.1, z), _rng.randf_range(8.0, 14.0), 0.0, shade)
			else:
				plants.plant(&"oak", Vector3(x, y - 0.1, z), _rng.randf_range(7.0, 11.0), 0.0, shade)
	for k in 7:
		var bearing := TAU * k / 7.0 + 0.3
		var at := FIELD + Vector2(cos(bearing), sin(bearing)) * (50.0 + 4.0 * (k % 2))
		if bed(at.x, at.y) > 2.8 and at.x > FIELD.x - 20.0:
			plants.plant(&"cypress", Vector3(at.x, bed(at.x, at.y) - 0.1, at.y), 11.0 + (k % 3))
	add_child(plants)
	plants.commit()


# --- What people built ---------------------------------------------------------

func _build_works() -> void:
	var works := Node3D.new()
	works.name = "Works"
	add_child(works)
	var timber := Kit.paint(Color(0.24, 0.19, 0.14))
	var white := Kit.paint(Color(0.92, 0.9, 0.84))
	var red := Kit.paint(Color(0.75, 0.16, 0.12))

	# A pier from the beach out over the surf.
	var from := Vector2(-16.0, 92.0)
	var along := Vector2(-1.0, 0.12).normalized()
	var deck := 2.4
	for k in 13:
		var at := from + along * (k * 6.0)
		var ground := bed(at.x, at.y)
		var span := Node3D.new()
		span.position = Vector3(at.x, deck, at.y)
		span.rotation.y = atan2(-along.y, along.x)
		works.add_child(span)
		Kit.box(span, Vector3(0.0, 0.0, 0.0), Vector3(6.1, 0.16, 2.6), timber)
		if ground < deck - 0.3:
			for side in [-1.1, 1.1]:
				var tall: float = deck - ground + 1.0
				Kit.box(span, Vector3(0.0, -tall * 0.5, side), Vector3(0.22, tall, 0.22), timber)

	# The pad the flights start from.
	var pad := Node3D.new()
	pad.position = Vector3(FIELD.x, FIELD_HEIGHT, FIELD.y)
	works.add_child(pad)
	Kit.box(pad, Vector3(0.0, 0.03, 0.0), Vector3(3.0, 0.06, 3.0), Kit.dark())

	# A light on the high point of the northern cliffs: a mark to steer by.
	var best := Vector3(330.0, 0.0, -330.0)
	for k in 400:
		var x := _rng.randf_range(180.0, 460.0)
		var z := _rng.randf_range(-400.0, -180.0)
		var y := bed(x, z)
		if y > best.y and steepness(x, z) < 0.05:
			best = Vector3(x, y, z)
	var light := Node3D.new()
	light.name = "Lighthouse"
	light.position = best
	works.add_child(light)
	for k in 6:
		var size := 4.4 - k * 0.32
		Kit.box(light, Vector3(0.0, 1.5 + k * 3.0, 0.0), Vector3(size, 3.0, size), white if k % 2 == 0 else red)
	Kit.box(light, Vector3(0.0, 18.3, 0.0), Vector3(4.2, 0.3, 4.2), Kit.dark())
	Kit.box(light, Vector3(0.0, 19.6, 0.0), Vector3(2.0, 2.3, 2.0), Kit.glow(Color(1.0, 0.9, 0.6), 3.0))
	Kit.box(light, Vector3(0.0, 21.0, 0.0), Vector3(2.8, 0.5, 2.8), red)
	set_meta("lighthouse", best)


# --- The course ----------------------------------------------------------------

func _build_course() -> void:
	var course := Node3D.new()
	course.name = "Course"
	add_child(course)
	var dark := Kit.dark()
	var buoy := Kit.paint(Color(0.85, 0.42, 0.08))
	var count := COURSE.size()
	var gate_number := 0
	for i in count:
		var p0: Vector2 = COURSE[(i - 1 + count) % count][1]
		var p1: Vector2 = COURSE[i][1]
		var p2: Vector2 = COURSE[(i + 1) % count][1]
		var along := (p2 - p0).normalized()
		var kind: String = COURSE[i][0]
		var colour := Kit.lap_color(float(i) / count)
		var at := p1
		if kind == "flag":
			# Flags stand outside the turn.
			var turn := (p2 - p1).normalized() - (p1 - p0).normalized()
			at = p1 - turn.normalized() * 5.0
		var ground := bed(at.x, at.y)
		var afloat := ground < 0.6
		var piece := Node3D.new()
		piece.position = Vector3(at.x, FLOAT_DECK if afloat else ground, at.y)
		piece.rotation.y = atan2(along.x, along.y)
		course.add_child(piece)
		if afloat:
			# A float, drawing a metre and more so that it shows in a trough.
			var wide := 5.6 if kind == "dive" else (1.6 if kind == "flag" else 5.2)
			var deep := 5.6 if kind == "dive" else (1.6 if kind == "flag" else 2.4)
			Kit.box(piece, Vector3(0.0, -1.1, 0.0), Vector3(wide, 2.2, deep), buoy)
			Kit.box(piece, Vector3(0.0, 0.02, 0.0), Vector3(wide - 0.4, 0.04, deep - 0.4), dark)
		match kind:
			"arch":
				Kit.arch(piece)
			"gate":
				gate_number += 1
				Kit.gate(piece, colour, 0.0, gate_number)
			"high":
				gate_number += 1
				Kit.gate(piece, colour, 3.2, gate_number)
			"dive":
				gate_number += 1
				_add_dive_tower(piece, colour, gate_number)
			"flag":
				Kit.flag(piece, colour)


## Four posts with a level ring on top: climb over it, drop through the ring
## and leave between the posts.
func _add_dive_tower(piece: Node3D, colour: Color, number: int) -> void:
	const W := 3.4
	const TOP := 11.0
	const T := 0.3
	Kit.mark(piece, number, Vector3(0.0, TOP + T * 0.5, 0.0), Vector2(W, W), true)
	var dark := Kit.dark()
	var paint := Kit.paint(colour)
	var led := Kit.glow(colour.lerp(Color.WHITE, 0.3), 3.2)
	var half := (W + T) * 0.5
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			Kit.box(piece, Vector3(sx * half, TOP * 0.5, sz * half), Vector3(0.2, TOP, 0.2), dark)
			Kit.box(piece, Vector3(sx * half, 0.05, sz * half), Vector3(0.9, 0.1, 0.9), dark)
			for k in 4:
				Kit.box(piece, Vector3(sx * half, 1.5 + k * 2.6, sz * half), Vector3(0.24, 0.6, 0.24), paint)
	for side in [-1.0, 1.0]:
		Kit.box(piece, Vector3(side * half, TOP + T * 0.5, 0.0), Vector3(T, T, W + 2.0 * T), paint)
		Kit.box(piece, Vector3(side * half, TOP + T * 0.5, 0.0), Vector3(0.05, T + 0.02, W), led, false)
		Kit.box(piece, Vector3(0.0, TOP + T * 0.5, side * half), Vector3(W, T, T), paint)
		Kit.box(piece, Vector3(0.0, TOP + T * 0.5, side * half), Vector3(W, T + 0.02, 0.05), led, false)
		# Bracing part of the way up; the way out is below it.
		Kit.box(piece, Vector3(side * half, 6.4, 0.0), Vector3(0.14, 0.14, W + T), dark)
		Kit.box(piece, Vector3(0.0, 6.4, side * half), Vector3(W + T, 0.14, 0.14), dark)
	Kit.add_number(piece, number, Vector3(0.0, TOP + 1.3, 0.0), colour)
	Kit.add_lamp(piece, Vector3(0.0, TOP - 1.0, 0.0), colour)
	Kit.add_lamp(piece, Vector3(0.0, 2.0, 0.0), colour)


# --- Places to start from ------------------------------------------------------

func _spawn(spawn_name: String, x: float, z: float, facing: float) -> void:
	var spawn := Marker3D.new()
	spawn.name = spawn_name
	spawn.position = Vector3(x, height(x, z) + 0.16, z)
	# `facing` is a compass bearing, degrees: 0 north, 90 east.
	spawn.rotation.y = -deg_to_rad(facing)
	add_child(spawn)


func _place_spawns() -> void:
	# The pad on the field, looking out over the bay into the swell.
	var spawn := Marker3D.new()
	spawn.name = "Spawn"
	spawn.position = Vector3(FIELD.x, FIELD_HEIGHT + 0.22, FIELD.y)
	spawn.rotation.y = -deg_to_rad(270.0)
	add_child(spawn)
	_spawn("Spawn_1_Beach", -12.0, 30.0, 270.0)
	_spawn("Spawn_2_Pier_head", -84.0, 100.2, 270.0)
	var light: Vector3 = get_meta("lighthouse")
	_spawn("Spawn_3_Lighthouse", light.x - 9.0, light.z + 4.0, 250.0)
	_spawn("Spawn_4_Sand_cay", -330.0, 520.0, 300.0)
	_spawn("Spawn_5_South_hill", 75.0, 300.0, 330.0)
