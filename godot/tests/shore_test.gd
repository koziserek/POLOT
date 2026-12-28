extends SceneTree
## The sea of a map (maps/shore/shore_sim.gd) is a matter of how many steps
## it has done, and of nothing else:
##   godot --headless --path godot -s tests/shore_test.gd
## checks the counting (how many steps a picture brings, when the ground's
## memory moves on) and what the kernels may and may not do, without a
## graphics card. With one, in a window,
##   godot --path godot -s tests/shore_test.gd
## it also runs four small seas to the same count of steps, each brought a
## different number of steps at a time, and wants them the same bit for bit.
## Prints each check and quits with 1 if any failed.

const Sea := preload("res://maps/shore/shore_sim.gd")

## The small seas: cells per side, steps run ahead, steps after that.
const CELLS := 256
const AHEAD := 1280
const STEPS := 480

var _failed := 0
var _seas: Array[Node] = []
var _pictures := 0


func _check(what: String, ok: bool, detail := "") -> void:
	print("%s  %s %s" % ["ok  " if ok else "FAIL", what, detail])
	if not ok:
		_failed += 1


func _initialize() -> void:
	_steps_of_a_picture()
	_ground_by_the_count()
	_kernels()
	if RenderingServer.get_rendering_device() == null:
		print("skip  four seas brought their steps differently: no graphics card here (run it in a window)")
		quit(1 if _failed > 0 else 0)
		return
	# A bed that shelves from 25 m of water in the west to a beach in the
	# east, with a shoal on the way: the swell shoals, breaks and runs up.
	var corners := PackedFloat32Array()
	corners.resize((CELLS + 1) * (CELLS + 1))
	for j in CELLS + 1:
		for i in CELLS + 1:
			var bed := lerpf(-25.0, 3.0, float(i) / CELLS)
			bed += 6.0 * exp(-(Vector2(i - 120, j - 100).length_squared()) / 800.0)
			corners[j * (CELLS + 1) + i] = bed
	for k in 4:
		var sea: Node = Sea.new()
		root.add_child(sea)
		# The steps are brought by hand below.
		sea.set_process(false)
		sea.start(CELLS, 1.0, corners)
		_seas.append(sea)


func _process(_delta: float) -> bool:
	if _seas.is_empty():
		return true
	_pictures += 1
	if not _seas[0]._ready_to_run:
		if _pictures > 60:
			_check("the seas started", false)
			quit(1)
			return true
		return false
	_four_seas()
	for sea in _seas:
		sea.queue_free()
	_seas.clear()
	print("%d checks failed" % _failed if _failed > 0 else "all passed")
	quit(1 if _failed > 0 else 0)
	return true


## How many steps a picture brings: all the sea's time at any frame rate
## that leaves room for them, and no backlog when it does not.
func _steps_of_a_picture() -> void:
	var step := 0.007
	for fps: float in [30.0, 60.0, 120.0, 144.0, 240.0]:
		var owed := 0.0
		var steps := 0
		for picture in int(fps) * 10:
			var due: Array = Sea.steps_due(owed, 1.0 / fps, step)
			steps += due[0]
			owed = due[1]
		_check("ten seconds at %d pictures a second are ten seconds of sea" % fps, absi(steps - int(10.0 / step)) <= 1, "(%d steps)" % steps)
	# Pictures of a tenth of a second ask for 14 steps each and get 8.
	var owed := 0.0
	var most := 0
	for picture in 200:
		var due: Array = Sea.steps_due(owed, 0.1, step)
		most = maxi(most, due[0])
		owed = due[1]
	_check("a slow picture brings no more than MOST_STEPS", most == Sea.MOST_STEPS, "(%d)" % most)
	_check("and what it left undone is not kept", owed <= step + 1e-9, "(%.3f s owed after 200 of them)" % owed)
	var after: Array = Sea.steps_due(owed, 1.0 / 120.0, step)
	_check("so the sea does not race to catch up when the pictures are fast again", after[0] <= 2, "(%d steps in the next picture)" % after[0])


## The ground's memory moves on by the count of steps, however they come.
func _ground_by_the_count() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var same := true
	for trial in 50:
		var done := rng.randi_range(0, 20000)
		var grounds := 0
		var steps := 0
		while steps < 1000:
			var some := mini(rng.randi_range(1, Sea.MOST_STEPS), 1000 - steps)
			grounds += Sea.grounds_in(done + steps, some)
			steps += some
		if grounds != Sea.grounds_in(done, 1000):
			same = false
	_check("the ground's memory moves on as often however the steps come", same)
	_check("once in GROUND_EVERY steps", Sea.grounds_in(0, 1000) == 1000 / Sea.GROUND_EVERY, "(%d times in 1000 steps)" % Sea.grounds_in(0, 1000))


## What the kernels must keep to for the sea to be the same every time. A
## kernel that reads cells another of its threads writes gives whichever
## the card ran first; so does a pass begun before the one before it ended.
func _kernels() -> void:
	var boundary := FileAccess.get_file_as_string("res://maps/shore/sim/pass_boundary.glsl")
	var code := _without_comments(boundary)
	_check("the boundary pass writes ghost cells only, and in one place", code.count("imageStore(") == 1 and not code.contains("mix("),
			"(%d stores)" % code.count("imageStore("))
	var step := _without_comments(FileAccess.get_file_as_string("res://maps/shore/sim/pass_step.glsl"))
	_check("the step makes the edges of the sea", step.contains("edges(id, N, qn, B)") and step.contains("incidentWave("))
	_check("and writes into another texture than it reads", step.contains("readonly image2D img_state;") and step.contains("writeonly image2D img_state_out;"))
	# The wind's sea: a barrier between every two passes of a cascade.
	var wind := FileAccess.get_file_as_string("res://maps/shore/ocean/wave_generator.gd")
	var update := wind.substr(wind.find("func _update("))
	update = update.left(update.find("\nfunc ", 1))
	var passes := update.count(".call(context, compute_list")
	var barriers := update.count("compute_list_add_barrier(compute_list)")
	_check("the wind's sea has a barrier between every two of its passes", passes == 6 and barriers == passes - 1, "(%d passes, %d barriers)" % [passes, barriers])
	var sim := FileAccess.get_file_as_string("res://maps/shore/shore_sim.gd")
	var one := sim.substr(sim.find("func _pass("))
	one = one.left(one.find("\nfunc ", 1))
	_check("and the swell's sea one after every pass", one.contains("compute_list_dispatch(") and one.contains("compute_list_add_barrier(list)"))


func _without_comments(text: String) -> String:
	var out := PackedStringArray()
	for line in text.split("\n"):
		var at := line.find("//")
		out.append(line if at < 0 else line.left(at))
	return "\n".join(out)


## Four seas over the same bed, run ahead alike and then brought the same
## steps one, two or three, five and eight at a time.
func _four_seas() -> void:
	var rd := RenderingServer.get_rendering_device()
	var at_rest := _bytes(rd, _seas[0]._state[_seas[0]._parity], true)
	var ways := [[1], [2, 3], [5], [8]]
	for k in 4:
		var sea := _seas[k]
		var left := AHEAD
		while left > 0:
			sea._push(mini(left, Sea.AHEAD_RUN), true)
			left -= Sea.AHEAD_RUN
		var way: Array = ways[k]
		var turn := 0
		left = STEPS
		while left > 0:
			var some := mini(left, way[turn % way.size()])
			sea._push(some)
			left -= some
			turn += 1
	var states: Array[PackedByteArray] = []
	var grounds: Array[PackedByteArray] = []
	var shown: Array[PackedByteArray] = []
	for sea in _seas:
		states.append(_bytes(rd, sea._state[sea._parity], true))
		grounds.append(_bytes(rd, sea._ground[sea._ground_parity], false))
		shown.append(_bytes(rd, sea._derived, false))
	var first := _seas[0]
	_check("the seas have run", first._steps == AHEAD + STEPS and is_equal_approx(first.sim_time, (AHEAD + STEPS) * first.step),
			"(%d steps, %.2f s)" % [first._steps, first.sim_time])
	var floats := states[0].to_float32_array()
	var moved := 0
	var sound := true
	var rest := at_rest.to_float32_array()
	for i in range(0, floats.size(), 4):
		if is_nan(floats[i]) or is_inf(floats[i]):
			sound = false
		elif absf(floats[i] - rest[i]) > 0.05:
			moved += 1
	_check("and the swell is in: the water stands otherwise than at rest", sound and moved > CELLS * CELLS / 20, "(%d cells of %d moved 5 cm or more)" % [moved, CELLS * CELLS])
	for k in range(1, 4):
		var said := "%s at a time as one at a time" % " and ".join(ways[k].map(func(n: int) -> String: return str(n)))
		_check("the water is the same bit for bit, steps brought %s" % said, states[k] == states[0], _differing(states[k], states[0]))
		_check("the ground's memory of it is the same, %s" % said, grounds[k] == grounds[0], _differing(grounds[k], grounds[0]))
		_check("what is drawn of it is the same, %s" % said, shown[k] == shown[0], _differing(shown[k], shown[0]))


func _differing(a: PackedByteArray, b: PackedByteArray) -> String:
	if a == b:
		return ""
	var n := 0
	for i in a.size():
		if a[i] != b[i]:
			n += 1
	return "(%d bytes of %d differ)" % [n, a.size()]


## The bytes of one of a sea's textures. They cannot be read back as they
## are: a kernel of this script's own copies one into a texture that can.
func _bytes(rd: RenderingDevice, from: RID, wide: bool) -> PackedByteArray:
	var kind := "rgba32f" if wide else "rgba16f"
	var source := RDShaderSource.new()
	source.source_compute = """#version 450
layout(local_size_x = 16, local_size_y = 16) in;
layout(set = 0, binding = 0, %s) uniform readonly image2D a;
layout(set = 0, binding = 1, %s) uniform writeonly image2D b;
void main() { ivec2 p = ivec2(gl_GlobalInvocationID.xy); imageStore(b, p, imageLoad(a, p)); }
""" % [kind, kind]
	var shader := rd.shader_create_from_spirv(rd.shader_compile_spirv_from_source(source))
	var pipeline := rd.compute_pipeline_create(shader)
	var format := RDTextureFormat.new()
	format.width = CELLS
	format.height = CELLS
	format.format = RenderingDevice.DATA_FORMAT_R32G32B32A32_SFLOAT if wide else RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
	format.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
	var copy := rd.texture_create(format, RDTextureView.new(), [])
	var uniforms: Array[RDUniform] = []
	for pair: Array in [[0, from], [1, copy]]:
		var uniform := RDUniform.new()
		uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
		uniform.binding = pair[0]
		uniform.add_id(pair[1])
		uniforms.append(uniform)
	var uniform_set := rd.uniform_set_create(uniforms, shader, 0)
	var list := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(list, pipeline)
	rd.compute_list_bind_uniform_set(list, uniform_set, 0)
	rd.compute_list_dispatch(list, CELLS / 16, CELLS / 16, 1)
	rd.compute_list_end()
	var data := rd.texture_get_data(copy, 0)
	rd.free_rid(copy)
	# Freeing a shader frees its pipeline and sets with it.
	rd.free_rid(shader)
	return data
