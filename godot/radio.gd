extends Node
## The radio: music from a folder on disk, played while flying and on the
## start screen.
##
## The folder is `Music` beside the game (next to `run.sh`), or wherever the
## environment variable `DRONESIM_MUSIC` points, or failing both `~/Music`.
## Every folder in it that holds songs is a station, named after the folder;
## songs lying loose in it are a station too. A station plays its songs in
## the order of their names, one after another, and starts again after the
## last. MP3, Ogg Vorbis and WAV files are played.
##
## M = music on / off, N = next station, comma and full stop = previous and
## next song. Switching stations picks each one up at the song it was left
## at. What was playing is remembered for next time.

## Where what was playing is kept.
const FILE := "user://radio.cfg"
const KINDS := ["mp3", "ogg", "wav"]
## How loud the music is beside the props, dB.
const LEVEL_DB := -9.0
## How long a message about a key press stays on screen, s.
const SHOW_FOR := 5.0

## Each station: {"name": String, "songs": Array of file paths, "at": int}.
var stations: Array[Dictionary] = []
var station := 0
var playing := false
## Where the music was looked for.
var folder := ""

var _player: AudioStreamPlayer
var _label: Label
var _show_until := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_player = AudioStreamPlayer.new()
	_player.volume_db = LEVEL_DB
	_player.finished.connect(func() -> void: _step(1))
	add_child(_player)
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	_label = Label.new()
	_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_label.position += Vector2(-16.0, 12.0)
	_label.add_theme_font_size_override("font_size", 18)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 4)
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_label)

	_find_stations()
	var saved := ConfigFile.new()
	saved.load(FILE)
	for i in stations.size():
		if stations[i]["name"] == saved.get_value("radio", "station", ""):
			station = i
	if saved.get_value("radio", "on", false) and not stations.is_empty():
		playing = true
		_play()


func _process(_delta: float) -> void:
	_label.visible = Time.get_ticks_msec() / 1000.0 < _show_until


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or key.shift_pressed or key.ctrl_pressed or key.alt_pressed:
		return
	match key.keycode:
		KEY_M:
			toggle()
		KEY_N:
			next_station()
		KEY_COMMA:
			_step(-1)
		KEY_PERIOD:
			_step(1)


func toggle() -> void:
	if stations.is_empty():
		_say("No music: put folders of MP3s in %s" % folder)
		return
	playing = not playing
	if playing:
		_play()
	else:
		_player.stop()
		_say("Music off")
	_remember()


func next_station() -> void:
	if stations.is_empty():
		_say("No music: put folders of MP3s in %s" % folder)
		return
	station = (station + 1) % stations.size()
	playing = true
	_play()
	_remember()


## One line for a readout: what is on, or how to turn it on.
func status() -> String:
	if stations.is_empty():
		return "no music found"
	if not playing:
		return "music off (M)"
	var now: Dictionary = stations[station]
	return "%s: %s" % [now["name"], _title(now["songs"][now["at"]])]


## Move on by `by` songs within the station, round and round.
func _step(by: int) -> void:
	if stations.is_empty() or not playing:
		return
	var now: Dictionary = stations[station]
	now["at"] = posmod(now["at"] + by, now["songs"].size())
	_play()


func _play() -> void:
	var now: Dictionary = stations[station]
	# A file that will not play is passed over; a station of nothing but
	# such files falls silent.
	for attempt in now["songs"].size():
		var stream := _open(now["songs"][now["at"]])
		if stream:
			_player.stream = stream
			_player.play()
			_say("%s  (%d of %d)\n%s" % [now["name"], now["at"] + 1, now["songs"].size(), _title(now["songs"][now["at"]])])
			return
		now["at"] = (now["at"] + 1) % now["songs"].size()
	_player.stop()
	_say("%s: nothing there will play" % now["name"])


func _open(path: String) -> AudioStream:
	match path.get_extension().to_lower():
		"mp3":
			return AudioStreamMP3.load_from_file(path)
		"ogg":
			return AudioStreamOggVorbis.load_from_file(path)
		"wav":
			return AudioStreamWAV.load_from_file(path)
	return null


func _title(path: String) -> String:
	return path.get_file().get_basename().replace("_", " ")


func _say(text: String) -> void:
	_label.text = text
	_show_until = Time.get_ticks_msec() / 1000.0 + SHOW_FOR


func _remember() -> void:
	var saved := ConfigFile.new()
	saved.set_value("radio", "on", playing)
	saved.set_value("radio", "station", stations[station]["name"])
	saved.save(FILE)


func _find_stations() -> void:
	var places: Array[String] = []
	if OS.has_environment("DRONESIM_MUSIC"):
		places.append(OS.get_environment("DRONESIM_MUSIC"))
	places.append(ProjectSettings.globalize_path("res://").path_join("../Music").simplify_path())
	places.append(OS.get_environment("HOME").path_join("Music"))
	folder = places[0]
	for place in places:
		if not DirAccess.dir_exists_absolute(place):
			continue
		folder = place
		# What lies loose in the folder, then each folder in it with all
		# that is inside.
		_add_station(place.get_file(), place, 0)
		var inside := DirAccess.get_directories_at(place)
		inside.sort()
		for sub in inside:
			_add_station(sub, place.path_join(sub), 4)
		if not stations.is_empty():
			return


## A station of the songs in `path` and in folders up to `depth` deep in it.
func _add_station(named: String, path: String, depth: int) -> void:
	var songs: Array[String] = []
	_collect(path, songs, depth)
	songs.sort_custom(func(a: String, b: String) -> bool: return a.naturalnocasecmp_to(b) < 0)
	if not songs.is_empty():
		stations.append({"name": named.replace("_", " "), "songs": songs, "at": 0})


func _collect(path: String, songs: Array[String], depth: int) -> void:
	for file in DirAccess.get_files_at(path):
		if KINDS.has(file.get_extension().to_lower()):
			songs.append(path.path_join(file))
	if depth > 0:
		for sub in DirAccess.get_directories_at(path):
			_collect(path.path_join(sub), songs, depth - 1)
