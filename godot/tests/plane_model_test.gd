extends SceneTree
## The planes' models (drone_model.gd), headless:
##   godot --headless --path godot -s tests/plane_model_test.gd
## Each plane of `Settings.PLANES` is built as main.gd builds it and
## measured: as wide as the sim's wing, standing where the sim's contact
## points stand, a propeller for each motor (none for the glider), every
## control surface the sim has there and moving the way the sim's does,
## elevons, airbrakes and the trainer's nose wheel too. Then each is flown
## for a moment: armed, launched (`T`), the sticks moved.
## Quits with 1 if a check failed.

const Settings := preload("res://settings.gd")
const Model := preload("res://drone_model.gd")

var _failed := 0
## The sound streams of the drones that have gone (see `_run`'s end).
var _streams: Array[AudioStream] = []


func _check(what: String, ok: bool, detail := "") -> void:
	print("%s  %s %s" % ["ok  " if ok else "FAIL", what, detail])
	if not ok:
		_failed += 1


func _initialize() -> void:
	_run.call_deferred()


func _seconds(s: float) -> void:
	await create_timer(s).timeout


## The box round everything drawn of `model`, in its own frame.
func _extent(model: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh is CylinderMesh and (mesh.mesh as CylinderMesh).height < 0.004:
			# (The disc a turning propeller blurs into.)
			continue
		var there: Transform3D = model.global_transform.affine_inverse() * mesh.global_transform
		var part: AABB = there * mesh.get_aabb()
		box = part if first else box.merge(part)
		first = false
	return box


## How much nearer the nose the leading edges of `prop`'s blades are than
## the trailing ones, in metres per metre of chord, when it turns the way
## `turn` (a turn about its axis, +Y, which lies along the nose): above
## nought, the blades throw the air back and the plane is pulled forward.
func _bite(prop: Node3D, turn: float, radius: float) -> float:
	var n := 0
	var sum_y := 0.0
	var sum_z := 0.0
	var sum_yz := 0.0
	var sum_zz := 0.0
	for part: MeshInstance3D in prop.find_children("*", "MeshInstance3D", true, false):
		var to_prop: Transform3D = prop.global_transform.affine_inverse() * part.global_transform
		for surface in part.mesh.get_surface_count():
			for vertex: Vector3 in part.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]:
				var at := to_prop * vertex
				# Of the blade that lies along +X, its outer half. A positive
				# turn about +Y carries it towards -Z.
				if at.x < 0.5 * radius or absf(at.z) > 0.4 * radius:
					continue
				var ahead := -at.z * signf(turn)
				n += 1
				sum_y += at.y
				sum_z += ahead
				sum_yz += at.y * ahead
				sum_zz += ahead * ahead
	if n < 8:
		return 0.0
	var spread := sum_zz / n - (sum_z / n) * (sum_z / n)
	return (sum_yz / n - (sum_y / n) * (sum_z / n)) / maxf(spread, 1e-9)


func _run() -> void:
	_check("every plane has its name on the start screen", Settings.PLANES.all(func(key: String) -> bool: return Settings.DRONES.has(key)))
	for key: String in Settings.PLANES:
		var drone: Node3D = ClassDB.instantiate("Drone")
		_check("%s: the sim has it" % key, drone.set_airframe(key) and drone.is_plane())
		# Standing on level ground.
		drone.add_ground_collider(0.0)
		drone.position = Vector3(0.0, drone.get_stance() + 0.01, 0.0)
		root.add_child(drone)
		var shape: Dictionary = drone.get_plane_shape()
		var layout: PackedVector4Array = drone.get_rotor_layout()
		var model: Node3D = Model.new()
		drone.add_child(model)
		var began := Time.get_ticks_usec()
		match key:
			"plane":
				model.setup_plane(layout, drone.get_prop_radius())
			"wing":
				model.setup_wing(shape, layout, drone.get_prop_radius())
			"glider":
				model.setup_glider(shape)
			"tug":
				model.setup_tug(shape, layout, drone.get_prop_radius())
			"aerobat":
				model.setup_aerobat(shape, layout, drone.get_prop_radius())
			_:
				model.setup_plane_from(key, shape, layout, drone.get_prop_radius())
		print("      %s: built in %d ms" % [key, (Time.get_ticks_usec() - began) / 1000])
		await process_frame
		var box := _extent(model)
		var span: float = shape["span"]
		_check("%s: as wide as its wing" % key, absf(box.size.x / span - 1.0) < 0.04, "(%.2f m drawn, %.2f m)" % [box.size.x, span])
		# Standing: nothing drawn below what the sim stands it on, and
		# something down there.
		var stance: float = drone.get_stance()
		_check("%s: stands on what is drawn" % key, box.position.y > -stance - 0.012 and box.position.y < -stance + 0.03,
				"(lowest %.3f m, stands %.3f m)" % [box.position.y, -stance])
		var nose := 0.0
		var tail := 0.0
		for point: Vector3 in shape["contacts"]:
			nose = minf(nose, point.z)
			tail = maxf(tail, point.z)
		_check("%s: as long as it is" % key, box.position.z < nose + 0.06 and box.end.z > tail - 0.12 and box.size.z < tail - nose + 0.35,
				"(%.2f to %.2f m drawn, %.2f to %.2f)" % [box.position.z, box.end.z, nose, tail])
		_check("%s: a propeller for each motor" % key, model._props.size() == layout.size() and drone.is_glider() == layout.is_empty())
		# Each where the sim's rotor is, its axis along the nose, its blades
		# reaching as far as the sim's.
		for i in layout.size():
			var mount := model._props[i].get_parent() as Node3D
			var there: Vector3 = model.global_transform.affine_inverse() * mount.global_position
			var axis: Vector3 = model.global_transform.basis.inverse() * mount.global_transform.basis.y
			_check("%s: the propeller on the sim's rotor, along the nose" % key, there.distance_to(Vector3(layout[i].x, layout[i].y, layout[i].z)) < 0.002
					and axis.distance_to(Vector3.FORWARD) < 0.01, "(%s, axis %s)" % [there, axis])
			var reach := 0.0
			for blade: MeshInstance3D in model._props[i].find_children("*", "MeshInstance3D", true, false):
				var box_of := blade.get_aabb()
				reach = maxf(reach, maxf(maxf(-box_of.position.x, box_of.end.x), maxf(-box_of.position.z, box_of.end.z)))
			_check("%s: the propeller as big as the sim's" % key, absf(reach / drone.get_prop_radius() - 1.0) < 0.04, "(%.3f m drawn, %.3f m)" % [reach, drone.get_prop_radius()])
			# It turns the way the sim's rotor does (the layout's +1 is
			# clockwise seen from where its axis points: from in front of
			# the plane), and its blades are pitched for that way.
			var speeds := PackedFloat32Array()
			speeds.resize(layout.size())
			speeds.fill(100.0)
			var before: float = model._props[i].rotation.y
			model.update(speeds, 0.001)
			var turn: float = wrapf(model._props[i].rotation.y - before, -PI, PI)
			var bite := _bite(model._props[i], turn, drone.get_prop_radius())
			if key == "wing":
				# Stopped anywhere, it comes to rest level: its disc is
				# bigger than the belly stands high.
				speeds.fill(300.0)
				model.update(speeds, 0.004)
				var dips: float = _extent(model).position.y
				speeds.fill(0.0)
				for step in 60:
					model.update(speeds, 0.016)
				var rests: float = _extent(model).position.y
				_check("wing: stopped, its propeller comes to rest level, clear of the ground", dips < -drone.get_stance() - 0.01 and rests > -drone.get_stance() - 0.001
						and absf(sin(model._props[i].rotation.y)) < 0.01, "(%.0f mm below the ground turning, %.0f mm stopped)" % [-1000.0 * (dips + drone.get_stance()), -1000.0 * (rests + drone.get_stance())])
			# (And the usual way: clockwise seen from the cockpit, which
			# from in front is anticlockwise, a turn about its axis above
			# nought.)
			_check("%s: the propeller turns as the sim's and throws the air back" % key, turn * layout[i].w < 0.0 and turn > 0.0 and bite > 0.1,
					"(%s seen from in front, its leading edge %.2f m ahead per metre of chord)" % ["clockwise" if turn < 0.0 else "anticlockwise", bite])
		_check("%s: the size it is watched at" % key, absf(model.size * Model.RACER_REACH / (0.5 * span) - 1.0) < 0.01)
		drone.set_sticks(0.0, 0.0, 0.0, 0.0)
		# How far a surface's trailing edge has gone down, and to the right.
		var down := func(flap: Node3D) -> float: return -(flap.global_transform.basis.z.y - (flap.get_parent() as Node3D).global_transform.basis.z.y)
		var right := func(flap: Node3D) -> float: return flap.global_transform.basis.z.x - (flap.get_parent() as Node3D).global_transform.basis.z.x
		if key == "plane":
			_check("plane: its four surfaces", model._hinges.size() == 4 and model._flaps.is_empty())
			# Left aileron, right aileron, elevator, rudder, by the channels.
			model.set_surfaces(PackedFloat32Array([1.0, 0.0, 0.0, 0.0]))
			_check("plane: the ailerons move as the sim's", model._hinges[0].global_position.x < 0.0 and model._hinges[1].global_position.x > 0.0
					and down.call(model._hinges[0]) > 0.05 and down.call(model._hinges[1]) < -0.05, "(%.2f, %.2f)" % [down.call(model._hinges[0]), down.call(model._hinges[1])])
			model.set_surfaces(PackedFloat32Array([0.0, 1.0, 0.0, 0.0]))
			_check("plane: the elevator moves as the sim's", down.call(model._hinges[2]) < -0.05, "(%.2f)" % down.call(model._hinges[2]))
			model.set_surfaces(PackedFloat32Array([0.0, 0.0, 1.0, 0.0]))
			_check("plane: the rudder moves as the sim's", right.call(model._hinges[3]) > 0.05, "(%.2f)" % right.call(model._hinges[3]))
			# (Its wheel rolls along -Z: turned right, that points right.)
			_check("plane: the nose wheel steers with the rudder", model._nose_wheel != null and right.call(model._nose_wheel) < -0.05)
		else:
			var surfaces := 0
			var brakes := 0
			for panel: Dictionary in shape["panels"]:
				surfaces += int(not (panel["mix"] as PackedVector2Array).is_empty())
				brakes += int(int(panel["airbrake"]) >= 0)
			_check("%s: every control surface of the sim's" % key, model._flaps.size() == surfaces and surfaces >= 4, "(%d)" % surfaces)
			_check("%s: every airbrake of the sim's" % key, model._brakes.size() == brakes and (brakes > 0) == (key == "glider"), "(%d)" % brakes)
			# Roll right: a surface on the left wing goes down, on the
			# right up. Nose up: an elevator (or an elevon) goes up. Nose
			# right: the rudder's trailing edge goes right.
			model.set_surfaces(PackedFloat32Array([1.0, 0.0, 0.0, 0.0]))
			var rolled := 0
			for flap: Node3D in model._flaps:
				var mix: PackedVector2Array = flap.get_meta("mix")
				for part in mix:
					if int(part.x) == 0:
						var left := flap.global_position.x < 0.0
						rolled += int(down.call(flap) * (1.0 if left else -1.0) > 0.05)
						rolled -= int(down.call(flap) * (1.0 if left else -1.0) <= 0.05)
			_check("%s: the ailerons move as the sim's" % key, rolled >= 2, "(%d)" % rolled)
			model.set_surfaces(PackedFloat32Array([0.0, 1.0, 0.0, 0.0]))
			var raised := 0
			for flap: Node3D in model._flaps:
				for part: Vector2 in (flap.get_meta("mix") as PackedVector2Array):
					if int(part.x) == 1:
						raised += 1 if down.call(flap) < -0.05 else -1
			_check("%s: the elevator moves as the sim's" % key, raised >= 2, "(%d)" % raised)
			model.set_surfaces(PackedFloat32Array([0.0, 0.0, 1.0, 0.0]))
			var swung := 0
			for flap: Node3D in model._flaps:
				for part: Vector2 in (flap.get_meta("mix") as PackedVector2Array):
					if int(part.x) == 2:
						swung += 1 if right.call(flap) > 0.05 else -1
			_check("%s: the rudder moves as the sim's" % key, swung == (0 if key == "wing" else 1), "(%d)" % swung)
			if key == "tug":
				# The sim steers its nose wheel with the rudder (on the ground
				# it rolls the way the wheel points): the drawn one turns the
				# same way, right with right rudder, as far, about its leg.
				var steering := float(shape.get("nose_wheel_steering", 0.0))
				var wheel: Node3D = model._nose_wheel
				_check("tug: the sim steers its nose wheel, a quarter of a radian", absf(steering - 0.25) < 1e-6, "(%.3f rad)" % steering)
				_check("tug: the drawn nose wheel turns right with right rudder, as far as the sim's", wheel != null and right.call(wheel) < -0.05
						and absf(wheel.basis.get_euler().y + steering) < 1e-4 and absf(wheel.basis.get_euler().x) < 1e-5 and absf(wheel.basis.get_euler().z) < 1e-5,
						"(%.3f rad drawn, %.3f in the sim)" % [-wheel.basis.get_euler().y if wheel else 0.0, steering])
				model.set_surfaces(PackedFloat32Array([0.0, 0.0, -0.5, 0.0]))
				_check("tug: left with left rudder, half as far at half the rudder", wheel != null and absf(wheel.basis.get_euler().y - 0.5 * steering) < 1e-4)
				# Under the sim's first contact point (the nose wheel), on
				# the ground the sim's wheel stands on, turned or not.
				# Measured in the model's own frame, as the contact point
				# is given: the sim is running all the while (it drops the
				# craft the last of the way onto its wheels, and the tug
				# rocks on them), and measured in the world's the wheel
				# was wherever that had tipped it to by this frame, which
				# on a busy machine was millimetres out.
				var contact: Vector3 = (shape["contacts"] as PackedVector3Array)[0]
				var lowest := INF
				var across := 0.0
				var to_model := model.global_transform.affine_inverse()
				if wheel != null:
					for mesh: MeshInstance3D in wheel.find_children("*", "MeshInstance3D", true, false):
						var bounds := (to_model * mesh.global_transform) * mesh.get_aabb()
						lowest = minf(lowest, bounds.position.y)
						across = bounds.get_center().x
				_check("tug: the steered wheel stands on the sim's ground, under its nose", wheel != null and absf(lowest - (contact.y - float(shape["radius"]))) < 0.004
						and absf((to_model * wheel.global_position).z - contact.z) < 0.03 and absf(across) < 0.03,
						"(%.0f mm drawn, %.0f mm the sim's)" % [lowest * 1000.0, (contact.y - float(shape["radius"])) * 1000.0])
				model.set_surfaces(PackedFloat32Array([0.0, 0.0, 0.0, 0.0]))
			if key == "wing":
				# Both sticks at once: no further than the elevon's travel.
				model.set_surfaces(PackedFloat32Array([1.0, 1.0, 0.0, 0.0]))
				var most := 0.0
				for flap: Node3D in model._flaps:
					most = maxf(most, absf(down.call(flap)))
				_check("wing: the elevons stop where their travel ends", most < sin(Model.FLAP_ANGLE * 0.21) + 0.01, "(%.2f)" % most)
			if key == "glider":
				var blade: Node3D = model._brakes[0]
				var before := blade.position.y
				model.set_surfaces(PackedFloat32Array([0.0, 0.0, 0.0, 1.0]))
				_check("glider: the airbrakes rise out of the wing", blade.position.y > before + 0.02, "(%.3f m)" % (blade.position.y - before))
		model.set_surfaces(PackedFloat32Array([0.0, 0.0, 0.0, 0.0]))

		# In the air: armed with the throttle shut, the stick up, launched.
		await _seconds(0.3)
		drone.toggle_arm()
		await _seconds(0.3)
		drone.set_sticks(1.0, 0.0, 0.0, 0.0)
		drone.launch()
		var highest := 0.0
		var moved := PackedFloat32Array()
		for i in 60:
			await _seconds(0.1)
			highest = maxf(highest, drone.global_position.y)
			model.update(drone.get_rotor_speeds(), 0.1)
			model.set_surfaces(drone.get_surfaces())
			# The roll stick over for a moment, three seconds in.
			if i == 30:
				drone.set_sticks(1.0, 0.3, 0.0, 0.0)
			elif i == 32:
				moved = drone.get_surfaces()
				drone.set_sticks(1.0, 0.0, 0.0, 0.0)
		var least := 60.0 if key == "glider" else 6.0
		_check("%s: launched, it flies" % key, highest > least and not drone.is_on_ground(), "(%.0f m up, %.1f m/s)" % [highest, drone.get_velocity().length()])
		_check("%s: its surfaces answer the stick" % key, moved.size() == 4 and moved[0] > 0.02, str(moved))
		if key == "glider":
			drone.set_sticks(0.0, 0.0, 0.0, 0.0)
			await _seconds(0.2)
			_check("glider: the throttle stick at the bottom puts the airbrakes out", drone.get_surfaces()[3] > 0.99 and drone.get_rotor_speeds().is_empty()
					and drone.get_motor_commands().is_empty())
		# A drone goes with its sound playing, and the engine's audio thread
		# mixes on for a moment after the player is gone: its playback
		# points at the stream without holding it, and with the stream freed
		# under it that thread can go round for ever, so that the game never
		# ends when told to quit (craft_model_test.gd hung there). So each
		# stream is kept until the mixer has long let go.
		var sound := drone.get_node_or_null("PropSound") as AudioStreamPlayer
		if sound != null:
			_streams.append(sound.stream)
		drone.queue_free()
		await process_frame
	await _seconds(0.3)
	quit(1 if _failed > 0 else 0)
