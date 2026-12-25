extends SceneTree
## The multirotors' and the helicopter's models (drone_model.gd), headless:
##   godot --headless --path godot -s tests/craft_model_test.gd
## Each is built as main.gd builds it and measured against the sim: a rotor
## drawn on every rotor of the layout and as big as the sim's, the lower
## rotor of a coaxial pair with its motor hung under the arm, the lowest
## thing drawn where the sim stands the craft, the on-board camera in the
## craft's nose, and every mesh hidden from that camera and moved between
## render layers when the game asks. Then what moves is moved: the rotors,
## the long-range quad's tow release, the helicopter's swashplate.
## (The planes have their own: plane_model_test.gd.) Quits with 1 if a check
## failed.

const Settings := preload("res://settings.gd")
const Model := preload("res://drone_model.gd")

var _failed := 0


func _check(what: String, ok: bool, detail := "") -> void:
	print("%s  %s %s" % ["ok  " if ok else "FAIL", what, detail])
	if not ok:
		_failed += 1


func _initialize() -> void:
	_run.call_deferred()


## The box round everything drawn of `model`, in its own frame, without the
## discs its rotors blur into.
func _extent(model: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if model._disc_nodes.has(mesh):
			continue
		var there: Transform3D = model.global_transform.affine_inverse() * mesh.global_transform
		var part: AABB = there * mesh.get_aabb()
		box = part if first else box.merge(part)
		first = false
	return box


## The model of `drone`'s airframe, as main.gd's `build_model` makes it,
## under `stand`.
func _build(key: String, drone: Node3D, stand: Node3D) -> Node3D:
	var model: Node3D = Model.new()
	stand.add_child(model)
	var layout: PackedVector4Array = drone.get_rotor_layout()
	var prop: float = drone.get_prop_radius()
	var stance: float = drone.get_stance()
	match key:
		"racer":
			model.setup_racer(layout, prop)
		"whoop":
			model.setup_whoop(layout, prop)
		"air75":
			model.setup_air75(layout, prop)
		"kayoumini":
			model.setup_kayoumini(layout, prop, stance, 40.0)
		"three":
			model.setup_three(layout, prop)
		"longrange":
			model.setup_longrange(layout, prop, stance, drone.get_tow_hook())
		"heavy":
			model.setup_heavy(layout, prop, stance, drone.get_tow_hook())
		"hexa":
			model.setup_hexa(layout, prop, stance, drone.get_tow_hook())
		"x8":
			model.setup_x8(layout, prop, stance, drone.get_tow_hook())
		"x12":
			model.setup_x12(layout, prop, stance)
		"heli":
			model.setup_heli(layout, prop, stance)
		_:
			model.setup(layout, prop, stance)
	return model


func _run() -> void:
	var seen := 0
	for key: String in Settings.DRONES:
		if Settings.PLANES.has(key):
			continue
		seen += 1
		var drone: Node3D = ClassDB.instantiate("Drone")
		_check("%s: the sim has it" % key, drone.set_airframe(key) and not drone.is_plane())
		# The drone is only asked what it is and never enters the tree: there
		# it would start flying and sounding, and a drone freed with its
		# sound playing can leave the engine's audio thread mixing a stream
		# that is gone, round and round, so that the game never ends when it
		# is told to quit (this test hung there, two runs in three). The
		# model stands under a node of its own.
		var stand := Node3D.new()
		root.add_child(stand)
		var layout: PackedVector4Array = drone.get_rotor_layout()
		var radius: float = drone.get_prop_radius()
		var stance: float = drone.get_stance()
		var heli: bool = drone.is_heli()
		var began := Time.get_ticks_usec()
		var model := _build(key, drone, stand)
		print("      %s: built in %d ms" % [key, (Time.get_ticks_usec() - began) / 1000])
		await process_frame
		var to_model := model.global_transform.affine_inverse()

		# A rotor on each of the sim's, as big as the sim's. (The
		# helicopter's tail rotor turns beside its boom, and is its own size.)
		_check("%s: a rotor for each of the sim's" % key, model._props.size() == layout.size() and model._discs.size() == layout.size(), "(%d)" % layout.size())
		var placed := true
		var sized := true
		var hung := true
		var reaches := PackedFloat32Array()
		for i in mini(layout.size(), model._props.size()):
			var prop: Node3D = model._props[i]
			var at := Vector3(layout[i].x, layout[i].y, layout[i].z)
			var there: Vector3 = to_model * prop.global_position
			placed = placed and there.distance_to(at) < (0.06 if heli and i == 1 else 0.002)
			var reach := 0.0
			for blade: MeshInstance3D in prop.find_children("*", "MeshInstance3D", true, false):
				var box_of := blade.get_aabb()
				reach = maxf(reach, maxf(maxf(-box_of.position.x, box_of.end.x), maxf(-box_of.position.z, box_of.end.z)))
			reaches.append(reach)
			if not (heli and i == 1):
				sized = sized and absf(reach / radius - 1.0) < 0.03
			# Under the arm, the motor is over its prop: what turns there
			# reaches further up from the hub than down.
			if not heli and at.y < 0.0 and key in ["x8", "x12"]:
				var bell := (prop.get_child(0) as MeshInstance3D).get_aabb()
				hung = hung and bell.end.y > -bell.position.y
			elif not heli:
				var bell := (prop.get_child(0) as MeshInstance3D).get_aabb()
				hung = hung and bell.end.y <= -bell.position.y + 0.02
		_check("%s: each rotor where the sim's is" % key, placed)
		_check("%s: the props as big as the sim's" % key, sized, "(%s drawn, %.4f m)" % [reaches, radius])
		_check("%s: the motors on the right side of their arms" % key, hung)

		# Standing: the lowest thing drawn is what the sim stands it on.
		var box := _extent(model)
		var over: float = box.position.y + stance
		_check("%s: stands on what is drawn" % key, absf(over) < 0.0015,
				"(lowest %.4f m, the sim stands it %.4f m up: %.1f mm over the ground)" % [box.position.y, stance, 1000.0 * over])
		# No narrower than from hub to hub, no wider than the props' tips
		# and what sticks out past them (antennae, legs).
		var hubs_x := 0.0
		for rotor in layout:
			hubs_x = maxf(hubs_x, absf(rotor.x))
		_check("%s: as wide as its rotors reach" % key, box.size.x > 2.0 * hubs_x and box.size.x < 2.0 * (hubs_x + radius) + 0.12,
				"(%.3f m drawn, %.3f m from tip to tip)" % [box.size.x, 2.0 * (hubs_x + radius)])

		# The camera: within the craft, in its front half, looking ahead and
		# up by no more than a racer's tilt.
		var cam: Vector3 = model.camera_at
		_check("%s: the camera in its nose" % key, box.grow(0.02).has_point(cam) and cam.z < 0.0 and absf(cam.x) < 0.005
				and model.camera_tilt >= 0.0 and model.camera_tilt <= 45.0, "(%s, %.0f degrees)" % [cam, model.camera_tilt])
		_check("%s: the size it is watched at" % key, model.size > 0.2 and model.size < 8.0, "(%.2f)" % model.size)

		# Seen from on board, every mesh casts its shadow only and the discs
		# are hidden; then all is back.
		var meshes := model.find_children("*", "MeshInstance3D", true, false)
		model.set_shadow_only(true)
		var hidden := true
		for mesh: MeshInstance3D in meshes:
			hidden = hidden and (mesh.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY or not mesh.visible)
		model.set_shadow_only(false)
		var shown := true
		for mesh: MeshInstance3D in meshes:
			shown = shown and mesh.visible and mesh.cast_shadow == (GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if model._disc_nodes.has(mesh) else GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
		_check("%s: not drawn from on board, its shadow is" % key, hidden and shown, "(%d meshes)" % meshes.size())
		model.set_layers(1 << 7)
		var moved := true
		for mesh: MeshInstance3D in meshes:
			moved = moved and mesh.layers == 1 << 7
		model.set_layers(1)
		_check("%s: every mesh goes to the layer it is told" % key, moved)

		# The rotors turn the way the sim's do, and blur.
		var speeds := PackedFloat32Array()
		speeds.resize(layout.size())
		speeds.fill(2000.0)
		model.update(speeds, 0.0001)
		var turned := true
		for i in mini(layout.size(), model._props.size()):
			# Clockwise from above is a negative turn about +Y.
			var turn: float = wrapf(model._props[i].rotation.y, -PI, PI)
			# (The helicopter's rotors turn as its own drawing has them.)
			var way: float = model._layout[i].w if heli else layout[i].w
			turned = turned and turn * way < 0.0 and model._discs[i].albedo_color.a > 0.2
		_check("%s: the rotors turn as the sim's and blur" % key, turned)
		speeds.fill(0.0)
		model.update(speeds, 0.01)

		if key == "longrange":
			var latch: Node3D = model._release
			_check("longrange: a tow release", latch != null and (to_model * latch.global_position).distance_to(drone.get_tow_hook()) < 0.03)
			model.set_release(true)
			var open := latch.basis.get_euler().length()
			model.set_release(false)
			_check("longrange: the release opens and shuts", open > 0.3 and latch.basis.is_equal_approx(Basis.IDENTITY), "(%.2f rad)" % open)
		if heli:
			var rig: Node3D = model._heli_head
			var rest: float = rig.swash.position.y
			model.set_surfaces(PackedFloat32Array([1.0, 1.0, 1.0, 0.0]))
			var up: float = rig.swash.position.y - rest
			# The rear servo alone up: the plate leans.
			model.set_surfaces(PackedFloat32Array([0.0, 0.0, 1.0, 0.0]))
			var lean: float = rig.swash.rotation.length()
			model.set_surfaces(PackedFloat32Array([0.0, 0.0, 0.0, 0.0]))
			_check("heli: the swashplate rises with the collective and leans with the cyclic", up > 0.003 and lean > 0.05, "(%.1f mm, %.2f rad)" % [1000.0 * up, lean])
		drone.free()
		stand.queue_free()
		await process_frame
	_check("every multirotor and the helicopter", seen == Settings.DRONES.size() - Settings.PLANES.size(), "(%d)" % seen)
	quit(1 if _failed > 0 else 0)
