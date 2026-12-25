extends SceneTree
## The planes' models (drone_model.gd), headless:
##   godot --headless --path godot -s tests/plane_model_test.gd
## Each plane of `Settings.PLANES` is built as main.gd builds it and
## measured: as wide as the sim's wing, standing where the sim's contact
## points stand, a propeller for each motor (none for the glider), every
## control surface the sim has there and moving the way the sim's does,
## elevons and airbrakes too, and each plane painted its own colour. Then
## each is flown for a moment: armed, launched (`T`), the sticks moved.
## Quits with 1 if a check failed.

const Settings := preload("res://settings.gd")
const Model := preload("res://drone_model.gd")

var _failed := 0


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


func _run() -> void:
	_check("every plane has its name on the start screen", Settings.PLANES.all(func(key: String) -> bool: return Settings.DRONES.has(key)))
	var colours := {}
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
		if key == "plane":
			model.setup_plane(layout, drone.get_prop_radius())
		else:
			model.setup_plane_from(key, shape, layout, drone.get_prop_radius())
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
		_check("%s: the size it is watched at" % key, absf(model.size * Model.RACER_REACH / (0.5 * span) - 1.0) < 0.01)
		drone.set_sticks(0.0, 0.0, 0.0, 0.0)
		if key == "plane":
			_check("plane: its four surfaces", model._hinges.size() == 4 and model._flaps.is_empty())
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
			var down := func(flap: Node3D) -> float: return -(flap.global_transform.basis.z.y - (flap.get_parent() as Node3D).global_transform.basis.z.y)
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
						swung += 1 if flap.global_transform.basis.z.x > 0.05 else -1
			_check("%s: the rudder moves as the sim's" % key, swung == (0 if key == "wing" else 1), "(%d)" % swung)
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
			var paint: Color = Model.PLANE_PAINT[key][0]
			_check("%s: painted a colour of its own" % key, not colours.has(paint.to_html()))
			colours[paint.to_html()] = key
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
		drone.queue_free()
		await process_frame
	quit(1 if _failed > 0 else 0)
