extends SceneTree
## The craft drawn over the map's picture on the start screen
## (menu_craft.gd), headless:
##   godot --headless --path godot -s tests/menu_craft_test.gd
## The start screen is opened and each airframe picked in turn in its
## "Drone" list: the overlay then holds that airframe's model (the one a
## flight draws), framed so that all of it is inside the frame and fills
## between 40 % and 95 % of its width or height, at every turn of the
## turntable. Its meshes are made away from the main thread and kept. A tow
## flight shows the tug and the glider; the time of day sets the light; the
## light quality levels draw it once, at its size. Then a tow flight is
## started: the overlay and its world are freed, and the flight makes no
## craft a second time. Quits with 1 if a check failed.

const Settings := preload("res://settings.gd")
const Daylight := preload("res://maps/daylight.gd")
const Kit := preload("res://craft_kit.gd")

var _failed := 0


func _check(what: String, ok: bool, detail := "") -> void:
	print("%s  %s %s" % ["ok  " if ok else "FAIL", what, detail])
	if not ok:
		_failed += 1


func _initialize() -> void:
	_run.call_deferred()


func _frames(count: int) -> void:
	for k in count:
		await process_frame


## Wait until the overlay shows what was asked for last (ten seconds at
## most): how long it took, ms, and the longest frame meanwhile, ms.
func _settle(craft: Control) -> Array:
	var began := Time.get_ticks_msec()
	var longest := 0
	var last := Time.get_ticks_usec()
	while not craft.settled() and Time.get_ticks_msec() - began < 10000:
		await process_frame
		var now := Time.get_ticks_usec()
		longest = maxi(longest, now - last)
		last = now
	return [Time.get_ticks_msec() - began, longest / 1000]


## Whether the craft is in the frame at every eighth of its turn (a tow: of
## its sway), and the least and most it fills of the frame's width or
## height, whichever is more.
func _framed(craft: Control) -> Array:
	var inside := true
	var least := INF
	var most := 0.0
	for step in 8:
		craft._turn.rotation.y = craft._turned(craft.TURN_SECONDS * step / 8.0)
		var box: Rect2 = craft.bounds_in_frame()
		inside = inside and box.position.x >= 0.0 and box.position.y >= 0.0 and box.end.x <= 1.0 and box.end.y <= 1.0
		var fills := maxf(box.size.x, box.size.y)
		least = minf(least, fills)
		most = maxf(most, fills)
	return [inside, least, most]


func _run() -> void:
	# What is kept of the start screen's choices is put back at the end: the
	# flight started here must not be what the next start offers.
	var kept := FileAccess.get_file_as_bytes(Settings.FILE) if FileAccess.file_exists(Settings.FILE) else PackedByteArray()
	var had := FileAccess.file_exists(Settings.FILE)
	# (A window of a size: headless, it would be 64 pixels across.)
	root.size = Vector2i(1920, 1080)
	var menu: Control = (load("res://menu.tscn") as PackedScene).instantiate()
	root.add_child(menu)
	current_scene = menu
	await _frames(3)
	var craft: Control = menu._craft
	_check("the start screen has the craft over its picture", craft != null and craft.get_parent() == menu._picture)
	print("      window %s, picture %s, frame %s" % [root.size, menu._picture.size, craft._view.size])
	# On level ground: a map every airframe may be picked on.
	var flat: int = menu._maps.find("res://maps/flat.tscn")
	_check("the flat map is offered", flat >= 0)
	# (By its name: the list's rows are not the maps one for one, the
	# school's lessons being folded into a row of their own.)
	menu.choose_map("res://maps/flat.tscn")
	# No tow, whatever was flown last.
	menu._tow.select(0)
	menu._tow.item_selected.emit(0)

	var keys: Array = Settings.DRONES.keys()
	for i in keys.size():
		var key: String = keys[i]
		var fresh := not Kit.has_made(key)
		menu._drone.select(i)
		menu._drone.item_selected.emit(i)
		var took: Array = await _settle(craft)
		var models: Array = craft._turn.find_children("Craft_*", "Node3D", false, false)
		_check("%s: its model over the picture" % key, craft.showing() == [key] and models.size() == 1
				and models[0].get_meta("airframe", "") == key and models[0].get_script() == preload("res://drone_model.gd"),
				"(after %d ms%s; the longest frame %d ms)" % [took[0], ", made on a thread" if fresh else "", took[1]])
		_check("%s: its meshes are kept" % key, Kit.has_made(key))
		var framed: Array = _framed(craft)
		_check("%s: framed" % key, framed[0] and framed[1] >= 0.40 and framed[2] <= 0.95,
				"(fills %d to %d %% of the frame as it turns)" % [roundi(100.0 * framed[1]), roundi(100.0 * framed[2])])
		var still := true
		for disc: MeshInstance3D in models[0]._disc_nodes:
			still = still and not disc.visible
		_check("%s: no blur over its propellers" % key, still)

	# Picked again, a craft comes from what is kept: at once, no thread.
	var before: int = Kit._made.size()
	menu._drone.select(0)
	menu._drone.item_selected.emit(0)
	var again: Array = await _settle(craft)
	_check("a craft shown before is not made again", Kit._made.size() == before and craft.showing() == [keys[0]], "(%d ms, %d kept)" % [again[0], before])

	# The light follows the time of day.
	var looks := {"default": "day", "morning": "warm", "noon": "day", "golden": "warm", "dusk": "dusk"}
	var lit := true
	for time: String in looks:
		var at := Daylight.TIMES.find(time)
		menu._time.select(at)
		menu._time.item_selected.emit(at)
		lit = lit and craft._look == looks[time]
	_check("the light goes with the time of day", lit and craft._key.light_energy < 1.0, "(%s at dusk)" % craft._look)

	# The light levels: once, at its size.
	craft.set_quality("air")
	var light: bool = craft.oversampling() == 1 and craft._view.msaa_3d == Viewport.MSAA_DISABLED and not craft._key.shadow_enabled
	craft.set_quality("low")
	light = light and craft.oversampling() == 1 and craft._view.msaa_3d == Viewport.MSAA_DISABLED
	craft.set_quality("high")
	_check("drawn once at its size on Low and the MacBook Air's level", light and craft._view.msaa_3d == Viewport.MSAA_4X,
			"(on High %d times, %s)" % [craft.oversampling(), craft._view.size])

	# A tow: the tug and the glider behind it.
	var tug_at := Settings.TOW_TUGS.find("tug")
	menu._tow_tug.select(tug_at)
	menu._tow.select(1)
	menu._tow.item_selected.emit(1)
	await _settle(craft)
	var towed: Array = craft._turn.find_children("Craft_*", "Node3D", false, false)
	_check("a tow shows the tug and the glider", craft.showing() == ["tug", "glider"] and towed.size() == 2
			and towed[1].scale.x < 1.0 and towed[1].position.z > towed[0].position.z)
	var framed: Array = _framed(craft)
	_check("the tow is framed", framed[0] and framed[1] >= 0.40 and framed[2] <= 0.95,
			"(fills %d to %d %% of the frame as it sways)" % [roundi(100.0 * framed[1]), roundi(100.0 * framed[2])])

	# The flight starts: the overlay is gone with its world, and the tow
	# takes the two crafts kept, making none again.
	var view: SubViewport = craft._view
	menu._start()
	_check("only the crafts the flight draws are kept", Kit._made.size() == 2 and Kit.has_made("tug") and Kit.has_made("glider"), "(%d)" % Kit._made.size())
	await _frames(2)
	_check("starting a flight frees the overlay", not is_instance_valid(craft) and not is_instance_valid(view))
	var began := Time.get_ticks_msec()
	while Time.get_ticks_msec() - began < 60000:
		await process_frame
		if current_scene != null and current_scene.get("tow") != null and current_scene.get("model") != null:
			break
	var flight := current_scene
	_check("the tow flight is under way", flight != null and flight.get("tow") != null and flight.get("model") != null)
	_check("the flight made no craft again", Kit._made.size() == 2, "(%d kept)" % Kit._made.size())
	await _frames(5)
	if had:
		FileAccess.open(Settings.FILE, FileAccess.WRITE).store_buffer(kept)
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.FILE))
	quit(1 if _failed > 0 else 0)
