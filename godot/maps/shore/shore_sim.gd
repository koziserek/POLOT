extends Node
## The sea of a map: a shallow-water solver on the graphics card, which makes
## the swell shoal, break and run up whatever shore the map gives it.
##
## The solver (the kernels in sim/ and the way they are driven here) is
## "Realistic Shoreline & Ocean Waves" by Reboot16, under the MIT licence:
## see LICENSE.txt beside this file. What is this project's own: the bed
## comes from the map (heights at the grid's corners, see `start`) and is
## packed on the card by sim/pass_pack.glsl; the sea can be run ahead before
## it is shown (`run_ahead`, a few runs each picture, so that the pictures
## keep coming meanwhile); everything is given back on leaving; and the sea
## is the same sea every time it is run (the edges are made in the step
## kernel and not in place by the boundary kernel, the step's sums are
## `precise`, the swell's wave trains are worked out here, and the steps
## are counted: each is marked "Changed for this project" where it is).
##
## A map makes one, calls `start`, and gives `tex_state`, `tex_bottom`,
## `tex_derived` and `tex_ground` to its water and ground shaders.
##
## State Q = (w, hu, hv, hc): w is the height of the surface, still water at
## 0; hu and hv the flow; hc foam. The swell comes in at the grid's low-x
## edge (the map's west) and is soaked up at the other three.

const G := 9.81
const THETA := 1.3
const MANNING := 0.03
const K_FOAM := 1.5
const KAPPA := 0.02
## The edges of the sea, as the kernels number them: 2 is swell in at the
## low-x edge with the other three soaking up what reaches them.
const EDGES := 2.0
## The swell is four wave trains about the main one, each from its own
## quarter, so that crests cross and do not march in line: share of the
## height, share of the period, phase and bearing off the x axis (radians).
## The original's, from its boundary kernel.
const TRAINS := [[1.0, 1.0, 0.0, 0.0], [0.45, 0.62, 2.1, 0.31], [0.30, 1.53, 4.4, -0.24], [0.22, 0.81, 1.3, 0.14]]
## Most steps in one picture: with a slower picture than that the sea runs slow.
const MOST_STEPS := 8
## The run ahead goes in runs of this many steps, and no more than so many
## runs in one picture.
const AHEAD_RUN := 64
const AHEAD_MOST_RUNS := 16
## The ground's memory of water and foam moves on once in so many steps, on
## the steps whose count divides by it: by the count and not by the picture,
## so that the shore is the same at any frame rate. It used to move on once
## a picture, by however many steps that picture had brought. It is a pass
## over the whole grid, half the cost of a step: every step would be the
## finest, and dearer than once a picture below 143 pictures a second; every
## second step is 71 times a second of sea, dearer only below that.
const GROUND_EVERY := 2

## Cells per side and their size, m.
var n := 2048
var cell := 1.0
## Width of the sea, m.
var domain := 2048.0

## The swell: height of its main wave above still water (m), seconds
## between crests, and the depth of the open sea it arrives over (m). To be
## set before `start`, which works the wave trains out from them.
var wave_amp := 1.2
var wave_period := 10.0
var wave_depth := 25.0
## Seconds of sea per step. The scheme holds while a wave crosses no more
## than a quarter of a cell in a step, and is kept to half of that:
## 0.008 for cells of a metre in 25 m of water, less over deeper.
var step := 0.008

## For the map's materials.
var tex_state := Texture2DRD.new()
var tex_bottom := Texture2DRD.new()
var tex_derived := Texture2DRD.new()
var tex_ground := Texture2DRD.new()

## Seconds of sea simulated: so many steps of `step` since `start`. The
## sea is a matter of that count alone: after the same number of steps it
## is the same sea, bit for bit, however many of them each picture brought
## and however busy the card was (see `_run`; sim/pass_boundary.glsl and
## sim/pass_step.glsl say what used to stand in the way, and
## tests/shore_test.gd holds it to that).
var sim_time := 0.0
## Cells that are not numbers, counted now and then when `watch` is on
## (start with POLOT_SEA_WATCH set): the solver has blown up if not 0.
var watch := OS.has_environment("POLOT_SEA_WATCH")
var bad_cells := 0.0

var _rd: RenderingDevice
var _groups := 128
var _state: Array[RID] = []
var _bottom := RID()
var _corners := RID()
var _r := RID()
var _derived := RID()
var _ground: Array[RID] = []
var _watch_buffer := RID()
var _wave_buffer := RID()
var _shaders := {}
var _pipelines := {}
var _sets := {}
var _ready_to_run := false
var _bound := false
var _owed := 0.0
## Steps done. The time the kernels are given is worked out from this and
## not added up step by step, which would round by the way the steps came.
var _steps := 0
var _parity := 0
var _ground_parity := 0
var _frame := 0
## Steps of the run ahead still to do, and of how many; runs in a picture.
var _ahead_left := 0
var _ahead_all := 0
var _ahead_runs := 1
## The card cannot work the sea out: nothing will come of waiting for it.
var _gave_up := false


## Begin with a sea at rest over `corners`: the bed's height at each corner
## of the grid, (cells + 1) squared of them, row by row from the low-z edge.
func start(cells: int, cell_size: float, corners: PackedFloat32Array) -> void:
	n = cells
	cell = cell_size
	domain = n * cell
	_groups = (n + 15) / 16
	RenderingServer.call_on_render_thread(_init_gpu.bind(corners.to_byte_array()))


## Simulate `seconds` of sea before it is shown: the swell needs a minute to
## cross from the edge to the shores. It is not done here and now, where it
## held the first picture up for as long as the card needed (seconds on a
## fast one), but by `_process` over the pictures that follow, in the same
## runs of steps as it always was: the sea comes out the same. The map
## covers the view meanwhile (`ahead` says how far it is) and the sea does
## not move on its own until it is through.
func run_ahead(seconds: float) -> void:
	if RenderingServer.get_rendering_device() == null:
		return
	_ahead_all = int(seconds / step)
	_ahead_left = _ahead_all
	_ahead_runs = 1


## How much of the run ahead is done, 0 to 1: 1 when there is none or the
## sea cannot be worked out at all.
func ahead() -> float:
	if _ahead_left <= 0 or _gave_up:
		return 1.0
	return 1.0 - float(_ahead_left) / float(_ahead_all)


func _process(delta: float) -> void:
	if not _ready_to_run:
		return
	if _ahead_left > 0:
		for run in _ahead_runs:
			var steps := mini(_ahead_left, AHEAD_RUN)
			_push(steps, true)
			_ahead_left -= steps
			if _ahead_left <= 0:
				break
		# As many runs in a picture as leave some twenty pictures a second:
		# the picture before tells how long the card took over them.
		if delta < 0.03:
			_ahead_runs = mini(_ahead_runs + 1, AHEAD_MOST_RUNS)
		elif delta > 0.06:
			_ahead_runs = maxi(_ahead_runs - 1, 1)
		return
	var due := steps_due(_owed, delta, step)
	_owed = due[1]
	if due[0] > 0:
		_push(due[0])


## How many steps a picture that took `delta` seconds brings, with `owed`
## seconds of sea left over from the pictures before it, and what is left
## over after them: [steps, seconds]. No more than MOST_STEPS: what a slow
## picture leaves undone beyond that is dropped and the sea runs slow. (It
## used to be kept, without end: after a slow spell the sea then ran at
## MOST_STEPS a picture, several times its speed, until it had caught up,
## and a card too slow for that many steps never got out of them.)
static func steps_due(owed: float, delta: float, step_s: float) -> Array:
	owed += minf(delta, 0.1)
	var steps := clampi(int(owed / step_s), 0, MOST_STEPS)
	owed -= steps * step_s
	if steps == MOST_STEPS:
		owed = minf(owed, step_s)
	return [steps, owed]


## The swell's wave trains as the step kernel wants them (its `Wave`): seven
## rows of four, a train in each column. Frequency (rad/s), wavenumber along
## x and along the grid's other axis (rad/m), phase, and at the crest the
## surface's height (m) and the flow along the two axes (m2/s). Worked out
## here and not on the card, where they did not come out the same to the
## last bit all through a run (see the kernel).
static func wave_table(amp: float, period: float, depth: float) -> PackedFloat32Array:
	var table := PackedFloat32Array()
	table.resize(28)
	for i in 4:
		var train: Array = TRAINS[i]
		var height: float = amp * train[0]
		var omega: float = TAU / (period * train[1])
		# Eckart's approximation to the dispersion of waves over a bed.
		var wavenumber := omega * omega / (G * sqrt(tanh(omega * omega * depth / G)))
		var along_x := cos(float(train[3]))
		var along_y := sin(float(train[3]))
		table[i] = omega
		table[4 + i] = wavenumber * along_x
		table[8 + i] = wavenumber * along_y
		table[12 + i] = train[2]
		table[16 + i] = height
		table[20 + i] = height * (omega / wavenumber) * along_x
		table[24 + i] = height * (omega / wavenumber) * along_y
	return table


## How many times the ground's memory moves on in `steps` more steps after
## `done` of them: on every step whose count divides by GROUND_EVERY.
static func grounds_in(done: int, steps: int) -> int:
	return (done + steps) / GROUND_EVERY - done / GROUND_EVERY


## Do `steps` more steps. The ground's memory moves on by the count of
## steps (`GROUND_EVERY`), so that it too is a matter of that count alone;
## `at_once` moves it on once for the whole run instead, which is how the
## run ahead goes: its runs are always the same ones, and nobody sees the
## shore meanwhile.
func _push(steps: int, at_once := false) -> void:
	var after := (_parity + steps) % 2
	var grounds := 1 if at_once else grounds_in(_steps, steps)
	var ground_after := (_ground_parity + grounds) % 2
	tex_state.texture_rd_rid = _state[after]
	tex_ground.texture_rd_rid = _ground[ground_after]
	if not _bound:
		tex_bottom.texture_rd_rid = _bottom
		tex_derived.texture_rd_rid = _derived
		_bound = true
	RenderingServer.call_on_render_thread(_run.bind(steps, _steps, _parity, _ground_parity, at_once))
	_parity = after
	_ground_parity = ground_after
	_steps += steps
	sim_time = _steps * step


func _exit_tree() -> void:
	for texture: Texture2DRD in [tex_state, tex_bottom, tex_derived, tex_ground]:
		texture.texture_rd_rid = RID()
	_ready_to_run = false
	RenderingServer.call_on_render_thread(_free_gpu)


# --- On the render thread --------------------------------------------------

func _texture(format: RenderingDevice.DataFormat, side: int) -> RID:
	var fmt := RDTextureFormat.new()
	fmt.texture_type = RenderingDevice.TEXTURE_TYPE_2D
	fmt.width = side
	fmt.height = side
	fmt.format = format
	fmt.usage_bits = (RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT
			| RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT | RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT)
	var texture := _rd.texture_create(fmt, RDTextureView.new(), [])
	_rd.texture_clear(texture, Color(0, 0, 0, 0), 0, 1, 0, 1)
	return texture


func _image(binding: int, rid: RID) -> RDUniform:
	var uniform := RDUniform.new()
	uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	uniform.binding = binding
	uniform.add_id(rid)
	return uniform


func _init_gpu(corners: PackedByteArray) -> void:
	_rd = RenderingServer.get_rendering_device()
	if _rd == null:
		push_warning("The sea needs the Forward+ renderer: there will be no water")
		_gave_up = true
		return
	for i in 2:
		_state.append(_texture(RenderingDevice.DATA_FORMAT_R32G32B32A32_SFLOAT, n))
		_ground.append(_texture(RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT, n))
	_bottom = _texture(RenderingDevice.DATA_FORMAT_R32G32B32A32_SFLOAT, n)
	_r = _texture(RenderingDevice.DATA_FORMAT_R32G32B32A32_SFLOAT, n)
	_derived = _texture(RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT, n)
	_corners = _texture(RenderingDevice.DATA_FORMAT_R32_SFLOAT, n + 1)
	_rd.texture_update(_corners, 0, corners)
	var zeros := PackedByteArray()
	zeros.resize(64)
	_watch_buffer = _rd.storage_buffer_create(64, zeros)
	var table := wave_table(wave_amp, wave_period, wave_depth).to_byte_array()
	_wave_buffer = _rd.uniform_buffer_create(table.size(), table)

	for pass_name: String in ["pack", "init", "step", "boundary", "derived", "ground", "debug"]:
		var file: RDShaderFile = load("res://maps/shore/sim/pass_%s.glsl" % pass_name)
		var spirv := file.get_spirv()
		if spirv.compile_error_compute != "":
			push_error("The sea's kernel %s does not compile:\n%s" % [pass_name, spirv.compile_error_compute])
			_gave_up = true
			return
		_shaders[pass_name] = _rd.shader_create_from_spirv(spirv)
		_pipelines[pass_name] = _rd.compute_pipeline_create(_shaders[pass_name])

	# Sets by parity: which of the two state textures is read.
	_sets["pack"] = [_rd.uniform_set_create([_image(0, _corners), _image(1, _bottom)], _shaders["pack"], 0)]
	_sets["init"] = [_rd.uniform_set_create([_image(0, _bottom), _image(1, _state[0]), _image(2, _state[1])], _shaders["init"], 0)]
	for name: String in ["step", "boundary", "derived", "debug", "ground"]:
		_sets[name] = []
	for p in 2:
		var trains := RDUniform.new()
		trains.uniform_type = RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER
		trains.binding = 4
		trains.add_id(_wave_buffer)
		_sets["step"].append(_rd.uniform_set_create([
			_image(0, _state[p]), _image(1, _bottom), _image(2, _r), _image(3, _state[p ^ 1]), trains], _shaders["step"], 0))
		_sets["boundary"].append(_rd.uniform_set_create([_image(0, _state[p]), _image(1, _bottom)], _shaders["boundary"], 0))
		_sets["derived"].append(_rd.uniform_set_create([
			_image(0, _state[p]), _image(1, _bottom), _image(2, _derived)], _shaders["derived"], 0))
		var buffer := RDUniform.new()
		buffer.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
		buffer.binding = 2
		buffer.add_id(_watch_buffer)
		_sets["debug"].append(_rd.uniform_set_create([_image(0, _state[p]), _image(1, _bottom), buffer], _shaders["debug"], 0))
		for g in 2:
			# At p * 2 + g.
			_sets["ground"].append(_rd.uniform_set_create([
				_image(0, _state[p]), _image(1, _bottom), _image(2, _ground[g]), _image(3, _ground[g ^ 1]),
				_image(4, _r)], _shaders["ground"], 0))

	# The bed, then a sea at rest over it.
	var list := _rd.compute_list_begin()
	for pass_name: String in ["pack", "init"]:
		_rd.compute_list_bind_compute_pipeline(list, _pipelines[pass_name])
		_rd.compute_list_bind_uniform_set(list, _sets[pass_name][0], 0)
		_rd.compute_list_dispatch(list, _groups, _groups, 1)
		_rd.compute_list_add_barrier(list)
	_rd.compute_list_end()
	_ready_to_run = true


func _constants(span: float, time: float) -> PackedByteArray:
	return PackedFloat32Array([span, cell, G, THETA, pow(KAPPA, 4.0), MANNING, time, K_FOAM]).to_byte_array()


func _pass(list: int, pass_name: String, set_index: int, constants: PackedByteArray) -> void:
	_rd.compute_list_bind_compute_pipeline(list, _pipelines[pass_name])
	_rd.compute_list_bind_uniform_set(list, _sets[pass_name][set_index], 0)
	_rd.compute_list_set_push_constant(list, constants, constants.size())
	_rd.compute_list_dispatch(list, _groups, _groups, 1)
	_rd.compute_list_add_barrier(list)


## Steps `first` to `first + steps - 1`, counted from the start. Nothing
## here may hang on when it is called or with how many steps: the times are
## multiples of `step`, and each pass reads only what an earlier pass has
## finished writing (a barrier after every pass sees to that).
func _run(steps: int, first: int, parity: int, ground_parity: int, at_once: bool) -> void:
	if _pipelines.size() < 7:
		return
	var p := parity
	var g := ground_parity
	var list := _rd.compute_list_begin()
	for k in steps:
		var time := (first + k) * step
		var after := (first + k + 1) * step
		# The step makes the swell and soaks up at the edges as it writes each
		# cell; the boundary pass then fills the ghost cells round the grid
		# from the cells beside them, and needs nothing but the edges' number.
		# The swell comes on over its first period, from a sea at rest.
		_pass(list, "step", p, PackedFloat32Array([
			step, cell, G, THETA, pow(KAPPA, 4.0), MANNING, time, K_FOAM,
			EDGES, after, minf(1.0, after / maxf(wave_period, 1e-3)), 0.0, 0.0, 0.0, 0.0, 0.0]).to_byte_array())
		_pass(list, "boundary", p ^ 1, PackedFloat32Array([
			after, EDGES, wave_amp, wave_period, wave_depth, wave_period, cell, G]).to_byte_array())
		p ^= 1
		if not at_once and (first + k + 1) % GROUND_EVERY == 0:
			# The ground's memory of water and foam, by the count of steps.
			_pass(list, "ground", p * 2 + g, _constants(GROUND_EVERY * step, after))
			g ^= 1
	var end := (first + steps) * step
	_pass(list, "derived", p, _constants(step, end))
	if at_once:
		# The ground's memory works by the whole stretch.
		_pass(list, "ground", p * 2 + g, _constants(steps * step, end))
	_frame += 1
	var look := watch and _frame % 60 == 0
	if look:
		var constants := _constants(step, end)
		_rd.compute_list_bind_compute_pipeline(list, _pipelines["debug"])
		_rd.compute_list_bind_uniform_set(list, _sets["debug"][p], 0)
		_rd.compute_list_set_push_constant(list, constants, constants.size())
		_rd.compute_list_dispatch(list, 1, 1, 1)
	_rd.compute_list_end()
	if look:
		_rd.buffer_get_data_async(_watch_buffer, _watched)


func _watched(data: PackedByteArray) -> void:
	var f := data.to_float32_array()
	bad_cells = f[4]
	print("sea: t=%.1f s, deepest %.1f m, fastest %.1f m/s, %d cells wet, %d not numbers" % [f[5], f[1], f[2], int(f[3]), int(f[4])])


func _free_gpu() -> void:
	if _rd == null:
		return
	for rid: RID in _state + _ground + [_bottom, _corners, _r, _derived, _watch_buffer, _wave_buffer]:
		if rid.is_valid():
			_rd.free_rid(rid)
	# Freeing a shader frees its pipeline and sets with it.
	for pass_name: String in _shaders:
		_rd.free_rid(_shaders[pass_name])
	_shaders.clear()
	_pipelines.clear()
