extends Node3D
## The fastest line round the course for the drone being flown, drawn as a
## narrow glowing magenta line (F3). The sim works it out on a thread of its
## own (`Drone.plan_racing_line`, crates/core/src/racing_line.rs) from what
## the airframe can do, so each drone gets its own line; once found it is
## kept in `CACHE` for that course and drone. The lines of the tracks that
## come with the game are worked out ahead of time and shipped in `SHIPPED`
## (tools/precompute_racing_lines.gd), so most need no waiting at all.

const CACHE := "user://racing_lines.cfg"
const SHIPPED := "res://racing_lines.res"
## Bump when the planner changes, to forget lines worked out before. The
## same number as the planner's own (`racing_line::VERSION`); the shipped
## lines say which they were worked out with, and are not used if it is not
## this one (tests/racing_lines_test.gd fails then too).
const VERSION := 7
## Kept with each line worked out here: bump when the planner finds lines
## where it did not before, the others staying as they were.
const PLANNED_BY := 1
## Longest the planner may take, s.
const BUDGET := 40.0
const COLOR := Color(1.0, 0.12, 0.85)

var drone: Node3D
var race: Node
var _key := ""
var _mesh: MeshInstance3D
var _waiting := false
var _lap := 0.0
var _top := 0.0
## The line once known (worked out, or found in the cache), shown or not:
## points with the speed there in w. The flight director follows it.
var _points := PackedVector4Array()
var _looked := false
## The shipped lines, once read: key -> encoded line (`encode`).
## The render layer it is drawn on (a split screen's players each have theirs).
var layers := 1

static var _shipped: Dictionary = {}
static var _shipped_read := false


func setup(drone_: Node3D, race_: Node) -> void:
	drone = drone_
	race = race_


## F3: show or hide it, working it out the first time.
func toggle() -> void:
	if _mesh:
		_mesh.visible = not _mesh.visible
		Radio.say(_summary() if _mesh.visible else "racing line hidden")
		return
	if _waiting:
		Radio.say("still working out the racing line...")
		return
	if race == null or race.gates.size() < 2:
		Radio.say("no course here, so no racing line")
		return
	if drone.is_plane() or drone.is_heli():
		Radio.say("the racing line is worked out for multirotors only")
		return
	var openings := _openings()
	_key = key_for(drone.get_airframe(), openings)
	var saved := shipped(_key)
	if not saved.is_empty():
		_show(saved[0], saved[1], "worked out ahead, shipped with the game")
		return
	saved = _cached(_key)
	if not saved.is_empty():
		_show(saved[0], saved[1], "worked out before for this drone")
		return
	drone.plan_racing_line(openings, BUDGET)
	_waiting = true
	Radio.say("working out the racing line for this drone (up to %d s)..." % BUDGET)


func _process(_delta: float) -> void:
	if not _waiting or drone.racing_line_state() != 2:
		return
	_waiting = false
	var points: PackedVector4Array = drone.get_racing_line()
	var lap: Vector2 = drone.get_racing_line_lap()
	if points.size() < 3:
		Radio.say("no racing line found")
		return
	var cache := ConfigFile.new()
	if cache.load(CACHE) != OK or cache.get_value("version", "v", 0) != VERSION:
		cache = ConfigFile.new()
		cache.set_value("version", "v", VERSION)
	cache.set_value("lines", _key, [points, lap, PLANNED_BY])
	cache.save(CACHE)
	_show(points, lap, "worked out just now")


## The line for this course and drone if it has been worked out (now, or
## before and kept in the cache), whether shown or not; empty if not.
func known_line() -> PackedVector4Array:
	if _points.is_empty() and not _looked and race != null and race.gates.size() >= 2 \
			and not drone.is_plane() and not drone.is_heli():
		_looked = true
		var key := key_for(drone.get_airframe(), _openings())
		var saved := shipped(key)
		if saved.is_empty():
			saved = _cached(key)
		if not saved.is_empty():
			_points = saved[0]
	return _points


## The key a line is kept under: the airframe and the gates' openings.
static func key_for(airframe: String, openings: PackedVector3Array) -> String:
	return "%s_%d" % [airframe, hash(var_to_str(openings))]


## [points, lap] shipped with the game for `key`, or empty.
static func shipped(key: String) -> Array:
	if not _shipped_read:
		_shipped_read = true
		var data: Resource = load(SHIPPED) if ResourceLoader.exists(SHIPPED) else null
		if data and data.get_meta("version", 0) == VERSION:
			_shipped = data.get_meta("lines", {})
		elif data:
			push_warning("%s is for racing line version %s, not %d: not used" % [SHIPPED, data.get_meta("version", 0), VERSION])
	if not _shipped.has(key):
		return []
	return decode(_shipped[key])


## A line as it is shipped: how many points, the lap time, the blocked
## count and where the first point is (cm), then each point as the step from
## the one before (cm) and its speed (cm/s). Compressed with the rest of the
## file; a step is never near the 327 m a 16-bit number holds.
static func encode(points: PackedVector4Array, lap: Vector2) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(24 + 8 * points.size())
	out.encode_u32(0, points.size())
	out.encode_float(4, lap.x)
	out.encode_float(8, lap.y)
	var last := Vector3i.ZERO
	for i in points.size():
		var p := points[i]
		var at := Vector3i(roundi(p.x * 100.0), roundi(p.y * 100.0), roundi(p.z * 100.0))
		if i == 0:
			out.encode_s32(12, at.x)
			out.encode_s32(16, at.y)
			out.encode_s32(20, at.z)
		var step := at - last if i > 0 else Vector3i.ZERO
		var o := 24 + 8 * i
		out.encode_s16(o, step.x)
		out.encode_s16(o + 2, step.y)
		out.encode_s16(o + 4, step.z)
		out.encode_u16(o + 6, clampi(roundi(p.w * 100.0), 0, 65535))
		last = at
	return out


## [points, lap] from `encode`.
static func decode(data: PackedByteArray) -> Array:
	var count := data.decode_u32(0)
	var lap := Vector2(data.decode_float(4), data.decode_float(8))
	var at := Vector3i(data.decode_s32(12), data.decode_s32(16), data.decode_s32(20))
	var points := PackedVector4Array()
	points.resize(count)
	for i in count:
		var o := 24 + 8 * i
		at += Vector3i(data.decode_s16(o), data.decode_s16(o + 2), data.decode_s16(o + 4))
		points[i] = Vector4(at.x * 0.01, at.y * 0.01, at.z * 0.01, data.decode_u16(o + 6) * 0.01)
	return [points, lap]


## [points, lap] kept for `key`, or empty.
func _cached(key: String) -> Array:
	var cache := ConfigFile.new()
	if cache.load(CACHE) == OK and cache.get_value("version", "v", 0) == VERSION and cache.has_section_key("lines", key):
		var line: Array = cache.get_value("lines", key)
		# One that could not keep clear, from before the planner could find
		# its way round a labyrinth: worked out again.
		if (line[1] as Vector2).y > 0.0 and (line.size() < 3 or int(line[2]) < PLANNED_BY):
			return []
		return line
	return []


func _openings() -> PackedVector3Array:
	return openings_of(race.gates)


## Each gate's opening as the planner takes it: the middle, the way through,
## half the width and half the height, in the order of the lap.
static func openings_of(gates: Array[Node3D]) -> PackedVector3Array:
	var out := PackedVector3Array()
	for piece: Node3D in gates:
		var opening: Array = piece.get_meta("course_opening")
		var size: Vector2 = opening[1]
		var basis := piece.global_transform.basis.orthonormalized()
		out.append(piece.global_transform * (opening[0] as Vector3))
		if piece.get_meta("course_level", false):
			out.append_array([-basis.y, basis.x * size.x * 0.5, basis.z * size.y * 0.5])
		else:
			out.append_array([basis.z, basis.x * size.x * 0.5, basis.y * size.y * 0.5])
	return out


func _summary() -> String:
	var what := "racing line: %.1f s a lap by the model, up to %d km/h" % [_lap, roundi(_top * 3.6)]
	return what


## `how`: where the line came from, for the radio.
func _show(points: PackedVector4Array, lap: Vector2, how: String) -> void:
	_points = points
	_lap = lap.x
	_top = 0.0
	var path := PackedVector3Array()
	for p in points:
		path.append(Vector3(p.x, p.y, p.z))
		_top = maxf(_top, p.w)
	_mesh = MeshInstance3D.new()
	_mesh.layers = layers
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mesh.add_to_group("no_collision")
	var core := StandardMaterial3D.new()
	core.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	core.albedo_color = COLOR.lerp(Color.WHITE, 0.25)
	core.emission_enabled = true
	core.emission = COLOR
	core.emission_energy_multiplier = 3.0
	# A faint wider sheath round it, added onto what is behind: the glow.
	var halo := StandardMaterial3D.new()
	halo.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	halo.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	halo.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	halo.albedo_color = Color(COLOR, 0.3)
	halo.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mesh := ArrayMesh.new()
	_tube(mesh, path, 0.025, core)
	_tube(mesh, path, 0.06, halo)
	_mesh.mesh = mesh
	add_child(_mesh)
	var words := "%s (%s)" % [_summary(), how]
	if lap.y > 0.0:
		words += " (it could not keep clear of everything)"
	Radio.say(words)


## A closed tube of `radius` along `path`, as a surface of `mesh`.
func _tube(mesh: ArrayMesh, path: PackedVector3Array, radius: float, material: Material) -> void:
	const SIDES := 6
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := path.size()
	var rings: Array[PackedVector3Array] = []
	for i in n + 1:
		var here := path[i % n]
		var along := (path[(i + 1) % n] - path[(i + n - 1) % n]).normalized()
		var side := along.cross(Vector3.UP)
		if side.length() < 0.1:
			side = along.cross(Vector3.RIGHT)
		side = side.normalized()
		var up := side.cross(along).normalized()
		var ring := PackedVector3Array()
		for k in SIDES:
			var a := TAU * k / SIDES
			ring.append(here + (side * cos(a) + up * sin(a)) * radius)
		rings.append(ring)
	for i in n:
		for k in SIDES:
			var a := rings[i][k]
			var b := rings[i][(k + 1) % SIDES]
			var c := rings[i + 1][k]
			var d := rings[i + 1][(k + 1) % SIDES]
			for v in [a, c, b, b, c, d]:
				st.add_vertex(v)
	st.set_material(material)
	st.commit(mesh)
