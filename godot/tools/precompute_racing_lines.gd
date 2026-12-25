extends SceneTree
## Works out the racing line of every track the game offers, for every
## multirotor, ahead of time, and packs them into `res://racing_lines.res`,
## which racing_line.gd looks in before working one out itself.
##
##   godot --headless --path godot -s tools/precompute_racing_lines.gd -- [options]
##
## Each map is built as main.gd builds it, each track laid out on it as
## main.gd lays it out (solid gates: a line clear of their frames is clear
## of the light ones too, and both have the same openings, so the same key),
## and the line planned on a thread of its own, many at a time. Every line
## found is then looked at every 0.1 m against everything solid, with the
## craft's room round it (`Drone.check_racing_line`); one that touches
## anything is planned again further from everything, then by way of the whole
## course's grid, and left out if it still does (the game then works it out
## live, as before).
##
## Options:
##   --maps=a,b       only these maps (the file names in maps/, no .tscn)
##   --tracks=a,b     only these tracks (variant ids of maps/tracks.gd, or classic)
##   --sizes=a,b      only these gate sizes
##   --drones=a,b     only these airframes
##   --also=a,b       everything solid on these maps too, for a course they share
##                    with walls of their own: a line clear of them all
##   --budget=S       longest a plan may take, s (120; it stops sooner once it
##                    has settled)
##   --jobs=N         plans at a time (20)
##   --work=DIR       where the lines found are kept between runs (resumable:
##                    a key done is not planned again), default
##                    user://racing_lines_work
##   --retry          plan again the lines that were left out as not clear
##                    (with this run's --budget), not those of a craft too
##                    big for the gates
##   --routed         only the tries that find the way over the whole course
##                    first, for courses the others are known to fail on
##   --verify         no planning: check every line found against every map
##                    it is for (as built this run), and leave out those not
##                    clear on one; the last step before --pack
##   --world=NAME     a name for the world as built this run, kept with what
##                    is found in it ("kits", or "nokits" with POLOT_NO_KITS set)
##   --pack[=FILE]    no planning: pack the lines found into FILE
##                    (res://racing_lines.res)
##   --add            start from the lines shipped now: they count as found
##                    (each is checked on the maps built this run, and planned
##                    again where it is no longer clear), and --pack keeps
##                    those not looked at. For a new airframe or a changed
##                    map without doing everything again.
##
## The citadel is built from bought kits where they are installed and drawn
## by itself where they are not, which is another world: run it twice, the
## second time with POLOT_NO_KITS=1 and --world=nokits. A line already found
## under a key met again on another map or in another world (the citadel's
## three looks share their courses) is checked there too, and left out if it
## is not clear there.

# Loaded once running, not preloaded: some of them name the autoloads
# (Radio), which a script run with -s does not know as it is compiled.
var RacingLine: GDScript
var Tracks: GDScript
var Daylight: GDScript
var Kit: GDScript
var Menu: GDScript
var School: GDScript
var Settings: GDScript
const MAPS_DIR := "res://maps/"
## Further from everything than the craft's room for each try, m, and the
## budget for it as a share of `--budget`.
## The last three find the way from gate to gate over the whole course first
## (`racing_line::plan_routed`), for one that is a labyrinth: the citadel's
## own lap.
const TRIES := [[0.05, 1.0, false], [0.15, 1.5, false], [0.3, 2.0, false], [0.05, 4.0, true], [0.15, 4.0, true], [0.3, 4.0, true]]
## The first of those.
const ROUTED := 3

var _maps: Array[String] = []
var _tracks: Array[String] = []
var _sizes: Array[String] = []
var _drones: Array[String] = []
var _also: Array[String] = []
var _budget := 120.0
var _jobs := 20
var _work := "user://racing_lines_work"
var _world := "kits"
var _pack := ""
var _retry := false
var _verify := false
var _first_try := 0
var _add := false

## Plans waiting to start: {drone, airframe, openings, key, label, try}.
var _queue: Array[Dictionary] = []
## Plans running: the same, with `job`.
var _running: Array[Dictionary] = []
var _began := 0
var _counts := {"ok": 0, "failed": 0, "skipped": 0, "verified": 0, "conflict": 0}


func _initialize() -> void:
	RacingLine = load("res://racing_line.gd")
	Tracks = load("res://maps/tracks.gd")
	Daylight = load("res://maps/daylight.gd")
	Kit = load("res://maps/course_kit.gd")
	Menu = load("res://menu.gd")
	School = load("res://maps/school.gd")
	Settings = load("res://settings.gd")
	for arg in OS.get_cmdline_user_args():
		var value := arg.get_slice("=", 1)
		if arg.begins_with("--maps="):
			_maps.assign(value.split(","))
		elif arg.begins_with("--tracks="):
			_tracks.assign(value.split(","))
		elif arg.begins_with("--sizes="):
			_sizes.assign(value.split(","))
		elif arg.begins_with("--drones="):
			_drones.assign(value.split(","))
		elif arg.begins_with("--also="):
			_also.assign(value.split(","))
		elif arg.begins_with("--budget="):
			_budget = float(value)
		elif arg.begins_with("--jobs="):
			_jobs = int(value)
		elif arg.begins_with("--work="):
			_work = value
		elif arg.begins_with("--world="):
			_world = value
		elif arg == "--verify":
			_verify = true
		elif arg == "--add":
			_add = true
		elif arg == "--routed":
			_first_try = ROUTED
		elif arg == "--retry":
			_retry = true
		elif arg == "--pack":
			_pack = RacingLine.SHIPPED
		elif arg.begins_with("--pack="):
			_pack = value
	if _drones.is_empty():
		for key: String in Settings.DRONES:
			if key not in Settings.PLANES and key != "heli":
				_drones.append(key)
	if _sizes.is_empty():
		_sizes.assign(Tracks.GATE_SIZES.keys())
	for dir in ["lines", "failed", "seen"]:
		DirAccess.make_dir_recursive_absolute(_work.path_join(dir))
	_run.call_deferred()


func _run() -> void:
	if not _pack.is_empty():
		_pack_lines()
		quit(0)
		return
	_began = Time.get_ticks_msec()
	if _add:
		_take_shipped()
	_log("racing line planner version %d, budget %d s, %d at a time, world '%s'" % [Drone.racing_line_version(), _budget, _jobs, _world])
	for airframe in _drones:
		_log("  %s keeps %.2f m clear" % [airframe, Drone.racing_line_clearance(airframe)])
	for map in _offered_maps():
		if not _maps.is_empty() and not _maps.has(map):
			continue
		# Keep the threads busy, but do not pile up more courses than needed.
		while _queue.size() > _jobs:
			await _tend()
		_lay_out(map)
		await _tend()
	while not _queue.is_empty() or not _running.is_empty():
		await _tend()
	_log("done in %.1f min: %s" % [(Time.get_ticks_msec() - _began) / 60000.0, _counts])
	quit(0)


## The maps the start screen offers, and which tracks each has.
func _offered_maps() -> Array[String]:
	var out: Array[String] = []
	for file in DirAccess.get_files_at(MAPS_DIR):
		var scene := file.trim_suffix(".remap")
		var id := scene.get_basename()
		if not scene.ends_with(".tscn") or Menu.HIDDEN.has(id) or out.has(id):
			continue
		var needs: String = Menu.NEEDS.get(id, "")
		if needs == "" or ResourceLoader.exists(needs):
			out.append(id)
	out.sort()
	return out


func _tracks_of(id: String) -> Array[String]:
	var out: Array[String] = []
	if School.find(id) >= 0 or Menu.CLASSIC.has(id):
		out.append("classic")
	if School.find(id) < 0:
		for variant: Dictionary in Tracks.VARIANTS:
			out.append(variant["id"])
	if not _tracks.is_empty():
		out = out.filter(func(t: String) -> bool: return _tracks.has(t))
	return out


## Build `id` as main.gd does, lay out each of its tracks, and queue their
## lines.
func _lay_out(id: String) -> void:
	var tracks := _tracks_of(id)
	if tracks.is_empty():
		return
	# The map's own course is built with the map, so it is a map of its own.
	if tracks.has("classic"):
		_lay_out_map(id, true, ["classic"])
		tracks.erase("classic")
	if not tracks.is_empty():
		_lay_out_map(id, false, tracks)


func _lay_out_map(id: String, classic: bool, tracks: Array[String]) -> void:
	var started := Time.get_ticks_msec()
	var map: Node3D = load(MAPS_DIR + id + ".tscn").instantiate()
	# As main.gd does, all of it before anything deferred runs.
	if "race_course" in map:
		map.set("race_course", classic)
	root.add_child(map)
	Daylight.apply(map, "default")
	var base := Drone.new()
	base.set_light_level(Daylight.light_level(map))
	_add_colliders(base, map)
	for other in _also:
		if other == id:
			continue
		var more: Node3D = load(MAPS_DIR + other + ".tscn").instantiate()
		if "race_course" in more:
			more.set("race_course", classic)
		root.add_child(more)
		Daylight.apply(more, "default")
		_add_colliders(base, more)
		root.remove_child(more)
		more.queue_free()
	var spawns: Array[Node3D] = []
	var extra := map.find_children("Spawn_*", "Node3D", true, false)
	extra.sort_custom(func(a: Node, b: Node) -> bool: return String(a.name) < String(b.name))
	var spawn := map.find_child("Spawn", true, false) as Node3D
	if spawn:
		spawns.append(spawn)
	for node in extra:
		spawns.append(node as Node3D)
	_log("%s%s built in %.1f s" % [id, " (its own course)" if classic else "", (Time.get_ticks_msec() - started) / 1000.0])
	if classic:
		var drone := Drone.new()
		drone.copy_colliders_from(base)
		_queue_course(id, "classic", "-", drone, _gates(map))
	else:
		for track in tracks:
			var variant: int = Tracks.find(track)
			for size in _sizes:
				if spawns.is_empty():
					continue
				var at := Time.get_ticks_msec()
				var drone := Drone.new()
				drone.copy_colliders_from(base)
				var course: Node3D = Tracks.build(map, drone, variant, size, "realistic", spawns)
				if course == null:
					_log("%s %s %s: no room for it" % [id, track, size])
					drone.free()
					continue
				_add_colliders(drone, course)
				var openings: PackedVector3Array = RacingLine.openings_of(_gates(map))
				map.remove_child(course)
				course.free()
				# The light gates: the same openings, so the same key.
				var scratch := Drone.new()
				scratch.copy_colliders_from(base)
				var light: Node3D = Tracks.build(map, scratch, variant, size, "virtual", spawns)
				var same: bool = light != null and RacingLine.openings_of(_gates(map)) == openings
				if light:
					map.remove_child(light)
					light.free()
				scratch.free()
				if not same:
					_log("WARNING %s %s %s: the light gates' openings differ from the solid ones'" % [id, track, size])
				_log("%s %s %s: %d gates, laid out in %.1f s" % [id, track, size, openings.size() / 4, (Time.get_ticks_msec() - at) / 1000.0])
				_queue_openings(id, track, size, drone, openings)
	base.free()
	map.queue_free()


func _queue_course(id: String, track: String, size: String, drone: Drone, gates: Array[Node3D]) -> void:
	if gates.size() < 2:
		_log("%s %s: no course" % [id, track])
		drone.free()
		return
	_queue_openings(id, track, size, drone, RacingLine.openings_of(gates))


func _queue_openings(id: String, track: String, size: String, drone: Drone, openings: PackedVector3Array) -> void:
	var queued := false
	for airframe in _drones:
		var key: String = RacingLine.key_for(airframe, openings)
		var label := "%s %s %s %s" % [id, track, size, airframe]
		_note_combo(id, track, size, airframe, key)
		if FileAccess.file_exists(_line_file(key)):
			# Found before: in this world too?
			if FileAccess.file_exists(_seen_file(key, id)) and not _verify:
				_counts["skipped"] += 1
				continue
			var line: Dictionary = _read(_line_file(key))
			var stuck: PackedVector3Array = drone.check_racing_line(airframe, RacingLine.decode(RacingLine.encode(line["points"], line["lap"]))[0])
			if stuck.is_empty():
				_counts["verified"] += 1
				_write(_seen_file(key, id), {"world": _world})
				_log("SEEN %s %s: clear here too" % [label, key])
			elif line.get("shipped", false) and not _verify:
				# Shipped before the map (or another it is for) changed.
				_log("STALE %s %s: the shipped line is not clear here, %d places, first at %s" % [label, key, stuck.size(), stuck[0]])
				DirAccess.remove_absolute(_line_file(key))
				_queue.append({"drone": drone, "map": id, "airframe": airframe, "openings": openings, "key": key, "label": label, "try": _first_try, "plan_s": 0.0})
				queued = true
			else:
				_counts["conflict"] += 1
				_write(_failed_file(key), {"why": "not clear on %s in world '%s' (%d places, first %s)" % [id, _world, stuck.size(), stuck[0]], "label": label})
				_log("CONFLICT %s %s: the line found elsewhere is not clear here, %d places, first at %s" % [label, key, stuck.size(), stuck[0]])
			continue
		if _verify:
			continue
		if FileAccess.file_exists(_failed_file(key)):
			if not _retry or String(_read(_failed_file(key)).get("why", "")).contains("wider than"):
				_counts["skipped"] += 1
				continue
			DirAccess.remove_absolute(_failed_file(key))
		if (_queue + _running).any(func(run: Dictionary) -> bool: return run["key"] == key):
			# Being worked out for another map with the same course: it is
			# checked on this one by --verify.
			_counts["skipped"] += 1
			continue
		var room := Drone.racing_line_clearance(airframe)
		var narrowest := INF
		for g in range(0, openings.size(), 4):
			narrowest = minf(narrowest, minf(openings[g + 2].length(), openings[g + 3].length()))
		if narrowest <= room:
			_counts["failed"] += 1
			_write(_failed_file(key), {"why": "the craft (%.2f m round its middle) is wider than the narrowest opening (%.2f m each side)" % [room, narrowest], "label": label})
			_log("TOO BIG %s %s: needs %.2f m each side, the narrowest opening has %.2f" % [label, key, room, narrowest])
			continue
		_queue.append({"drone": drone, "map": id, "airframe": airframe, "openings": openings, "key": key, "label": label, "try": _first_try, "plan_s": 0.0})
		queued = true
	if not queued:
		_frees.append(drone)


## Course drones no plan needs any more.
var _frees: Array[Drone] = []


## Start what can be started, collect what has finished.
func _tend() -> void:
	await create_timer(0.25).timeout
	for i in range(_running.size() - 1, -1, -1):
		var run: Dictionary = _running[i]
		var result: Dictionary = run["drone"].racing_line_job(run["job"])
		if result.is_empty():
			continue
		_running.remove_at(i)
		_finish(run, result)
	while _running.size() < _jobs and not _queue.is_empty():
		var run: Dictionary = _queue.pop_front()
		var plan: Array = TRIES[run["try"]]
		run["job"] = run["drone"].plan_racing_line_for(run["airframe"], run["openings"], _budget * plan[1], plan[0], plan[2])
		_running.append(run)
	# Drones whose plans are all done.
	var busy := {}
	for run in _running + _queue:
		busy[run["drone"]] = true
	for drone in _frees.duplicate():
		if not busy.has(drone):
			_frees.erase(drone)
			drone.free()


func _finish(run: Dictionary, result: Dictionary) -> void:
	var points: PackedVector4Array = result["points"]
	var lap := Vector2(result["lap"], result["blocked"])
	run["plan_s"] += result["seconds"]
	var shipped: Array = RacingLine.decode(RacingLine.encode(points, lap))
	var stuck: PackedVector3Array = run["drone"].check_racing_line(run["airframe"], shipped[0]) if points.size() >= 3 else PackedVector3Array([Vector3.ZERO])
	var plan: Array = TRIES[run["try"]]
	var spacing := 0.0
	for i in points.size():
		spacing += Vector3(points[i].x, points[i].y, points[i].z).distance_to(Vector3(points[i - 1].x, points[i - 1].y, points[i - 1].z))
	var words := "%s %s: lap %.2f s, %d points (%.2f m apart), planned in %.1f s, margin %.2f m, %d places not clear" % [
			run["label"], run["key"], lap.x, points.size(), spacing / maxi(points.size(), 1), result["seconds"], plan[0], stuck.size()]
	if stuck.is_empty():
		_counts["ok"] += 1
		_write(_line_file(run["key"]), {"points": points, "lap": Vector2(lap.x, 0.0), "label": run["label"], "margin": plan[0],
				"plan_s": run["plan_s"], "tries": run["try"] + 1, "world": _world})
		_write(_seen_file(run["key"], run["map"]), {"world": _world})
		_log("LINE " + words)
	elif run["try"] + 1 < TRIES.size():
		_log("AGAIN %s, first at %s%s" % [words, stuck[0], _near_gate(run["openings"], stuck[0])])
		run["try"] += 1
		_queue.push_front(run)
	else:
		var where := "%s%s" % [stuck[0], _near_gate(run["openings"], stuck[0])]
		_counts["failed"] += 1
		_write(_failed_file(run["key"]), {"why": "still %d places not clear after %d tries (first at %s)" % [stuck.size(), TRIES.size() - _first_try, where],
				"label": run["label"], "points": points, "stuck": stuck})
		_log("FAILED %s, first at %s" % [words, where])
	var still := false
	for other in _running + _queue:
		if other["drone"] == run["drone"]:
			still = true
	if not still and not _frees.has(run["drone"]):
		_frees.append(run["drone"])


## Which gate's opening `at` is nearest, if it is near one.
func _near_gate(openings: PackedVector3Array, at: Vector3) -> String:
	var best := -1
	for g in range(0, openings.size(), 4):
		if best < 0 or at.distance_to(openings[g]) < at.distance_to(openings[best]):
			best = g
	var away := at - openings[best]
	if away.length() > 2.0 * maxf(openings[best + 2].length(), openings[best + 3].length()) + 1.0:
		return ""
	# Across the opening, as shares of its half width and half height, and along its way through, m.
	return " (gate %d: %.2f across, %.2f up, %.2f m through)" % [best / 4, away.dot(openings[best + 2]) / openings[best + 2].length_squared(),
			away.dot(openings[best + 3]) / openings[best + 3].length_squared(), away.dot(openings[best + 1].normalized())]


## The course's gates as race.gd collects them.
func _gates(map: Node) -> Array[Node3D]:
	var pieces: Array[Node3D] = []
	for node in map.get_tree().get_nodes_in_group(Kit.GROUP):
		if map.is_ancestor_of(node):
			pieces.append(node as Node3D)
	pieces.sort_custom(func(a: Node3D, b: Node3D) -> bool: return int(a.get_meta("course_number")) < int(b.get_meta("course_number")))
	return pieces


## main.gd's `_add_colliders`, word for word: what is solid must be the same.
func _add_colliders(drone: Drone, node: Node, texture := 1.0) -> void:
	if node.has_meta("ground_plane"):
		drone.add_ground_collider(node.get_meta("ground_plane"))
	if node.has_meta("water_level"):
		drone.add_water_level(node.get_meta("water_level"))
	if node.is_in_group("water") and node is MeshInstance3D and node.mesh:
		drone.add_water_surface(node.mesh.get_faces(), node.global_transform)
	if node.is_in_group("no_collision"):
		return
	if node.get_meta("surface", "") == "plain":
		texture = 0.2
	drone.set_surface_texture(texture)
	for f: Dictionary in node.get_meta("collision_heightfields", []):
		drone.add_heightfield_collider(f["heights"], f["cols"], f["rows"], f["spacing"], f["origin"])
	if node is Node3D:
		var xf: Transform3D = node.global_transform
		if node.has_meta("collision_faces"):
			drone.add_mesh_collider(node.get_meta("collision_faces"), xf)
		elif node is MeshInstance3D and node.mesh:
			if node.mesh is BoxMesh:
				drone.add_box_collider(xf.orthonormalized(), node.mesh.size * xf.basis.get_scale())
			else:
				drone.add_mesh_collider(node.mesh.get_faces(), xf)
	for child in node.get_children():
		_add_colliders(drone, child, texture)


# --- Packing ---------------------------------------------------------------------

## The lines shipped now.
func _shipped() -> Dictionary:
	var data: Resource = load(RacingLine.SHIPPED) if ResourceLoader.exists(RacingLine.SHIPPED) else null
	if data == null or data.get_meta("version", 0) != RacingLine.VERSION:
		_log("no shipped lines of version %d to add to" % RacingLine.VERSION)
		return {}
	return data.get_meta("lines", {})


## Put them among the lines found, once for a work folder.
func _take_shipped() -> void:
	var mark := _work.path_join("shipped_taken")
	if FileAccess.file_exists(mark):
		return
	var shipped := _shipped()
	for key: String in shipped:
		if not FileAccess.file_exists(_line_file(key)):
			var line: Array = RacingLine.decode(shipped[key])
			_write(_line_file(key), {"points": line[0], "lap": line[1], "label": key, "shipped": true})
	_write(mark, shipped.size())
	_log("%d shipped lines taken" % shipped.size())


func _pack_lines() -> void:
	var lines := {}
	if _add:
		# As they are unless looked at and found wanting.
		var shipped := _shipped()
		for key: String in shipped:
			if FileAccess.file_exists(_line_file(key)) and not FileAccess.file_exists(_failed_file(key)):
				lines[key] = shipped[key]
	var per_map := {}
	var combos := {}
	var file := FileAccess.open(_work.path_join("combos.tsv"), FileAccess.READ)
	while file and not file.eof_reached():
		var row := file.get_line().split("\t")
		if row.size() == 5:
			combos["\t".join(row)] = row
	var keys := {}
	for row: PackedStringArray in combos.values():
		var map := row[0]
		if not per_map.has(map):
			per_map[map] = {"combos": 0, "shipped": 0, "left out": 0}
		var key := row[4]
		var counted := "%s|%s" % [map, key]
		if keys.has(counted):
			continue
		keys[counted] = true
		per_map[map]["combos"] += 1
		if FileAccess.file_exists(_line_file(key)) and not FileAccess.file_exists(_failed_file(key)):
			var line: Dictionary = _read(_line_file(key))
			lines[key] = RacingLine.encode(line["points"], line["lap"])
			per_map[map]["shipped"] += 1
		else:
			per_map[map]["left out"] += 1
			var why: Dictionary = _read(_failed_file(key)) if FileAccess.file_exists(_failed_file(key)) else {"why": "not worked out"}
			print("left out: %s %s %s %s %s: %s" % [row[0], row[1], row[2], row[3], key, why.get("why", "")])
	var data := Resource.new()
	data.set_meta("version", RacingLine.VERSION)
	data.set_meta("lines", lines)
	var error := ResourceSaver.save(data, _pack, ResourceSaver.FLAG_COMPRESS)
	for map: String in per_map:
		print("%-18s %s" % [map, per_map[map]])
	print("packed %d lines (version %d) into %s: %s, %.1f MB" % [lines.size(), RacingLine.VERSION, _pack, error_string(error),
			FileAccess.get_file_as_bytes(_pack).size() / 1048576.0])


# --- Keeping -----------------------------------------------------------------------

func _note_combo(id: String, track: String, size: String, airframe: String, key: String) -> void:
	var path := _work.path_join("combos.tsv")
	var file := FileAccess.open(path, FileAccess.READ_WRITE) if FileAccess.file_exists(path) else FileAccess.open(path, FileAccess.WRITE)
	file.seek_end()
	file.store_line("\t".join([id, track, size, airframe, key]))


func _line_file(key: String) -> String:
	return _work.path_join("lines/%s.bin" % key)


func _failed_file(key: String) -> String:
	return _work.path_join("failed/%s.bin" % key)


## A course can be the same (the same key) on maps that are not: the
## citadel's three looks, with and without the kits. Its line must be clear
## on each.
func _seen_file(key: String, map: String) -> String:
	return _work.path_join("seen/%s_%s_%s.bin" % [key, map, _world])


func _write(path: String, value: Variant) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_var(value)


func _read(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	return file.get_var() if file else {}


func _log(words: String) -> void:
	print("[%6.1f min] %s" % [(Time.get_ticks_msec() - _began) / 60000.0, words])
