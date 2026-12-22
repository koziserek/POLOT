extends Control
## Between the start screen and the flight (menu.gd): the map read from disk
## on a background thread, with a bar, then handed to main.gd, which finds
## it already loaded. Godot tells little of how far one big scene has come
## (the bar stops at about a third), and much of the loading and all of the
## setting up (the kits baked, the colliders) is done on the main thread,
## where nothing can be drawn meanwhile: the screen says how long it takes
## and then stays as it is. A bar that moves all the way would need main.gd
## to set the map up over many frames.

const Settings := preload("res://settings.gd")

var _bar: ProgressBar
var _status: Label
var _progress := []
var _done := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var back := ColorRect.new()
	back.color = Color(0.06, 0.07, 0.09)
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	var middle := CenterContainer.new()
	middle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(middle)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(720.0, 0.0)
	box.add_theme_constant_override("separation", 16)
	middle.add_child(box)
	var title := Label.new()
	title.text = _name(Settings.map)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 40)
	box.add_child(title)
	_bar = ProgressBar.new()
	_bar.custom_minimum_size = Vector2(720.0, 28.0)
	_bar.max_value = 1.0
	_bar.show_percentage = false
	box.add_child(_bar)
	_status = Label.new()
	_status.text = "Loading the map: up to some 20 seconds"
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.add_theme_font_size_override("font_size", 20)
	box.add_child(_status)
	# Scaled as the start screen is.
	get_window().content_scale_factor = Settings.text_scale()
	if ResourceLoader.load_threaded_request(Settings.map, "PackedScene", false) != OK:
		# Not a scene file (a scenery pack's level): main.gd loads it its own way.
		_go()


func _process(_delta: float) -> void:
	if _done:
		return
	var state := ResourceLoader.load_threaded_get_status(Settings.map, _progress)
	match state:
		ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			# Reading is about three quarters of the wait; the rest is setting up.
			_bar.value = float(_progress[0]) * 0.75 if not _progress.is_empty() else 0.0
		ResourceLoader.THREAD_LOAD_LOADED:
			# Held while main.gd asks for it, so it comes from the cache.
			Engine.set_meta("loaded_map", ResourceLoader.load_threaded_get(Settings.map))
			_go()
		_:
			_go()


## The last frame before the flight starts setting up.
func _go() -> void:
	_done = true
	_bar.value = 0.75
	_status.text = "Setting up the map: some seconds more"
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().change_scene_to_file("res://split.tscn" if Settings.two_players else "res://main.tscn")


## "res://maps/citadel_v2_night.tscn" -> "Citadel v2 night".
static func _name(path: String) -> String:
	var n := path.get_file().get_basename().replace("_", " ")
	return n.left(1).to_upper() + n.substr(1)
