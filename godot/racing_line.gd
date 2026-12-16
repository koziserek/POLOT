extends Node3D
## The fastest line round the course for the drone being flown, drawn as a
## narrow glowing magenta line (F3). The sim works it out on a thread of its
## own (`Drone.plan_racing_line`, crates/core/src/racing_line.rs) from what
## the airframe can do, so each drone gets its own line; once found it is
## kept in `CACHE` for that course and drone.

const CACHE := "user://racing_lines.cfg"
## Bump when the planner changes, to forget lines worked out before.
const VERSION := 5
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
	_key = "%s_%d" % [drone.get_airframe(), hash(var_to_str(openings))]
	var saved := _cached(_key)
	if not saved.is_empty():
		_show(saved[0], saved[1])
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
	cache.set_value("lines", _key, [points, lap])
	cache.save(CACHE)
	_show(points, lap)


## The line for this course and drone if it has been worked out (now, or
## before and kept in the cache), whether shown or not; empty if not.
func known_line() -> PackedVector4Array:
	if _points.is_empty() and not _looked and race != null and race.gates.size() >= 2 \
			and not drone.is_plane() and not drone.is_heli():
		_looked = true
		var saved := _cached("%s_%d" % [drone.get_airframe(), hash(var_to_str(_openings()))])
		if not saved.is_empty():
			_points = saved[0]
	return _points


## [points, lap] kept for `key`, or empty.
func _cached(key: String) -> Array:
	var cache := ConfigFile.new()
	if cache.load(CACHE) == OK and cache.get_value("version", "v", 0) == VERSION and cache.has_section_key("lines", key):
		return cache.get_value("lines", key)
	return []


## Each gate's opening as the planner takes it: the middle, the way through,
## half the width and half the height, in the order of the lap.
func _openings() -> PackedVector3Array:
	var out := PackedVector3Array()
	for piece: Node3D in race.gates:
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


func _show(points: PackedVector4Array, lap: Vector2) -> void:
	_points = points
	_lap = lap.x
	_top = 0.0
	var path := PackedVector3Array()
	for p in points:
		path.append(Vector3(p.x, p.y, p.z))
		_top = maxf(_top, p.w)
	_mesh = MeshInstance3D.new()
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
	var words := _summary()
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
