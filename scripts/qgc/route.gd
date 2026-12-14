extends SceneTree
## Lays a way through a map for a mission and checks it against the map's
## solids: from a few points given by hand to waypoints a craft can fly.
##
##   ROUTE=<file> OUT=<route.json> [MAP=res://maps/citadel.tscn] [TOL=0.4] \
##     godot --path godot --headless -s ../scripts/qgc/route.gd
##
## The file has a line for each point: `bearing radius height [name]`, the
## bearing in degrees anticlockwise from east and the radius in metres from
## the map's origin (the Citadel is round), the height that of the ground
## there, roughly. Between the points it goes round in bearing and radius.
## Every 3 m it finds the ground, flies 4 m over it, and steps aside (in
## radius) from whatever stands in the street; then it thins the points to
## those a straight line between would miss by more than TOL metres, or that
## lie more than a metre higher than the last (PX4 climbs to a waypoint's
## height at once, not along the leg; with SPARSE=1 a leg may rise as far as
## there is room overhead, less 6 m), and flies the result a metre at a
## time with a ball of 1.2 m. It says what it could not get past.
## scripts/qgc/plan.py makes the QGroundControl plan of OUT.
var drone: Object
const UP := 4.0
func add(node: Node) -> void:
	if node.has_meta("ground_plane"):
		drone.add_ground_collider(node.get_meta("ground_plane"))
	if node.is_in_group("no_collision"):
		return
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
		add(child)

func ground(x: float, z: float, guess: float) -> float:
	for lift in [UP, UP + 2.0, UP - 2.0, UP + 5.0, UP - 3.5, UP + 9.0, UP + 14.0]:
		var from := Vector3(x, guess + lift, z)
		if drone.space_is_free(from, 0.2):
			var d: float = drone.drop_below(from, 30.0)
			if d >= 0.0:
				return from.y - d
	return NAN

func at(bearing: float, radius: float) -> Vector2:
	var b := deg_to_rad(bearing)
	return Vector2(radius * cos(b), -radius * sin(b))

func room_at(here: Vector3) -> float:
	var room := 0.0
	for r in [0.4, 0.8, 1.2, 1.6, 2.0, 2.5, 3.0]:
		if drone.space_is_free(here, r):
			room = r
		else:
			break
	return room

func _initialize() -> void:
	var map: Node3D = load(OS.get_environment("MAP") if OS.has_environment("MAP") else "res://maps/citadel.tscn").instantiate()
	root.add_child(map)
	for i in 4:
		await process_frame
	drone = ClassDB.instantiate("Drone")
	add(map)
	var keys: Array = []
	for line in FileAccess.get_file_as_string(OS.get_environment("ROUTE")).split("\n"):
		line = line.strip_edges()
		if line.is_empty() or line.begins_with("#"):
			continue
		var w := line.split(" ", false)
		keys.append([float(w[0]), float(w[1]), float(w[2]), w[3] if w.size() > 3 else ""])
	var every := 3.0
	# Dense points along the keys, in polar.
	var dense: Array = []
	for k in keys.size():
		var a: Array = keys[k]
		dense.append([a[0], a[1], a[2], a[3]])
		if k + 1 < keys.size():
			var b: Array = keys[k + 1]
			var long := (at(a[0], a[1]) - at(b[0], b[1])).length()
			long = maxf(long, absf(deg_to_rad(b[0] - a[0])) * (a[1] + b[1]) * 0.5)
			var n := int(ceil(long / every))
			for i in range(1, n):
				var s := float(i) / n
				dense.append([lerpf(a[0], b[0], s), lerpf(a[1], b[1], s), lerpf(a[2], b[2], s), ""])
	# For each, the ways aside (in radius) that are clear; then the steadiest line through them.
	var OFFS := [0.0, -1.5, 1.5, -3.0, 3.0, -4.5, 4.5]
	var cand: Array = []
	for p: Array in dense:
		var row: Array = []
		for o: float in OFFS:
			var flat := at(p[0], p[1] + o)
			var g := ground(flat.x, flat.y, p[2])
			# Over a hole in the street (a stair's well, a shaft) the height is the street's.
			var known := not is_nan(g) and absf(g - p[2]) < 3.0
			var here := Vector3(flat.x, (g if known else p[2]) + UP, flat.y)
			var room := room_at(here)
			row.append([room >= 2.0 and (known or o == 0.0), here, room])
		cand.append(row)
	var INF := 1e9
	var cost: Array = []
	var back: Array = []
	for i in dense.size():
		var c: Array = []
		var bk: Array = []
		for j in OFFS.size():
			var own: float = (0.0 if cand[i][j][0] else 1000.0) + absf(OFFS[j]) * 0.3 + (0.0 if dense[i][3] == "" or j == 0 else 50.0)
			if i == 0:
				c.append(own)
				bk.append(0)
			else:
				var best := INF
				var from := 0
				for q in OFFS.size():
					var v: float = cost[i - 1][q] + absf(OFFS[j] - OFFS[q]) * 2.0
					if v < best:
						best = v
						from = q
				c.append(best + own)
				bk.append(from)
		cost.append(c)
		back.append(bk)
	var j := 0
	for q in OFFS.size():
		if cost[-1][q] < cost[-1][j]:
			j = q
	var line: Array = []
	for i in range(dense.size() - 1, -1, -1):
		var over := 0.0
		while over < 30.0 and drone.space_is_free(cand[i][j][1] + Vector3(0, over + 0.5, 0), 0.5):
			over += 0.5
		line.push_front([cand[i][j][1], dense[i][3], cand[i][j][0], dense[i], over])
		j = back[i][j]
	for e: Array in line:
		if not e[2]:
			print("R no clear way at bearing %.2f radius %.1f (height guess %.1f) %s" % [e[3][0], e[3][1], e[3][2], e[1]])
	# Thin it: keep the named ones, and whatever a straight line would miss by more than TOL.
	var tol := float(OS.get_environment("TOL")) if OS.get_environment("TOL") != "" else 0.4
	var rise_least := float(OS.get_environment("RISE")) if OS.get_environment("RISE") != "" else 1.0
	var sparse := OS.get_environment("SPARSE") != ""
	if not sparse:
		# Every leg kept to RISE: for a craft that must stay near its height over the ground.
		for e: Array in line:
			e[4] = 0.0
	var keep: Array = [0]
	var i0 := 0
	while i0 < line.size() - 1:
		var far := i0 + 1
		var probe := i0 + 1
		while probe < line.size():
			var fine := true
			for m in range(i0 + 1, probe):
				var a3: Vector3 = line[i0][0]
				var b3: Vector3 = line[probe][0]
				var t := clampf((line[m][0] - a3).dot(b3 - a3) / (b3 - a3).length_squared(), 0.0, 1.0)
				if (a3.lerp(b3, t) - line[m][0]).length() > tol:
					fine = false
					break
			# PX4 climbs to a waypoint's height at once, not along the leg: a leg rises no more
			# than there is room overhead all along it (less 6 m), and RISE at the least.
			var rise := absf(line[probe][0].y - line[i0][0].y)
			if rise > rise_least and probe > i0 + 1:
				var overhead := 30.0
				for m in range(i0, probe + 1):
					overhead = minf(overhead, line[m][4])
				var along := Vector2(line[probe][0].x - line[i0][0].x, line[probe][0].z - line[i0][0].z).length()
				# Nor on anything steeper than a ramp (the sloping tunnel): there it keeps to the floor.
				if rise > overhead - 6.0 or rise > 0.3 * along:
					fine = false
			if not fine:
				break
			far = probe
			if line[probe][1] != "":
				break
			probe += 1
		keep.append(far)
		i0 = far
	var way: Array = []
	for k in keep:
		way.append(line[k])
	# Fly the thinned line a metre at a time: a ball of 1.2 m, and the ground no nearer than 2.5 m nor further than 6.
	var bad := 0
	var total := 0.0
	for k in way.size() - 1:
		var a3: Vector3 = way[k][0]
		var b3: Vector3 = way[k + 1][0]
		total += (b3 - a3).length()
		var n := int(ceil((b3 - a3).length()))
		var worst := 9.0
		var note := ""
		for m in n + 1:
			var p := a3.lerp(b3, float(m) / maxi(n, 1))
			var room := room_at(p)
			var d: float = drone.drop_below(p, 30.0)
			worst = minf(worst, room)
			if room < 1.2 or (d >= 0.0 and d < 2.5):
				note = "room %.1f, ground %.1f below at (%.1f, %.1f, %.1f)" % [room, d, p.x, p.y, p.z]
		if note != "":
			bad += 1
			print("R leg %d (%s -> %s): %s" % [k, way[k][1], way[k + 1][1], note])
	print("R %d dense points, %d waypoints, %.0f m, %d bad legs" % [line.size(), way.size(), total, bad])
	var out: Array = []
	for e: Array in way:
		out.append({"x": e[0].x, "y": e[0].y, "z": e[0].z, "name": e[1]})
		if e[1] != "":
			print("R   %-16s x %7.1f  z %7.1f  flies at %6.1f" % [e[1], e[0].x, e[0].z, e[0].y])
	if OS.get_environment("OUT") != "":
		var f := FileAccess.open(OS.get_environment("OUT"), FileAccess.WRITE)
		f.store_string(JSON.stringify(out))
		f.close()
	drone.free()
	quit()
