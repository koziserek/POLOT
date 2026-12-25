extends Node
## The radio: music from a folder on disk, played while flying and on the
## start screen.
##
## The folder is `Music` beside the game (next to `run.sh`), or wherever the
## environment variable `POLOT_MUSIC` points, or failing both `~/Music`.
## Every folder in it that holds songs is a station, named after the folder;
## songs lying loose in it are a station too. A station plays its songs in
## the order of their names, one after another, and starts again after the
## last. MP3, Ogg Vorbis and WAV files are played.
##
## M = music on / off, N = next station, < and > = previous and
## next song, [ and ] = music quieter and louder. Switching stations picks
## each one up at the song it was left at. What was playing and how loud is
## remembered for next time.
##
## It also keeps how loud the props are (- and = in flight, see main.gd), so
## that both volumes are in one place.

## Where what was playing is kept.
const FILE := "user://radio.cfg"
const KINDS := ["mp3", "ogg", "wav"]
## Volumes go in steps of this, from nothing to 1 (music) or 1.5 (props).
const VOLUME_STEP := 0.1
## How long a message about a key press stays on screen, s.
const SHOW_FOR := 5.0
## A message takes no more of the window's width than this share: a longer
## one goes on to the next line.
const WIDEST := 0.45

## Each station: {"name": String, "songs": Array of file paths, "at": int}.
var stations: Array[Dictionary] = []
var station := 0
var playing := false
## Where the music was looked for.
var folder := ""
## How loud the music is, 0..1 (heard as its square: 0.6 is about -9 dB).
var volume := 0.6
## How loud the props are, 0..1.5, 1 being as they come.
var prop_volume := 1.0
## Raised when the prop volume changes: the new volume.
signal prop_volume_changed(volume: float)

var _player: AudioStreamPlayer
var _label: Label
var _show_until := 0.0
var _hidden := false
## Where the line stands with nothing over it, px from the top.
var _top := 12.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_player = AudioStreamPlayer.new()
	_player.finished.connect(func() -> void: _step(1))
	add_child(_player)
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	_label = Label.new()
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_label)
	set_text_scale(1.0)

	_find_stations()
	var saved := ConfigFile.new()
	saved.load(FILE)
	volume = clampf(saved.get_value("radio", "volume", volume), 0.0, 1.0)
	prop_volume = clampf(saved.get_value("props", "volume", prop_volume), 0.0, 1.5)
	_player.volume_linear = volume * volume
	for i in stations.size():
		if stations[i]["name"] == saved.get_value("radio", "station", ""):
			station = i
	if saved.get_value("radio", "on", false) and not stations.is_empty():
		playing = true
		_play()


func _process(_delta: float) -> void:
	_label.visible = not _hidden and Time.get_ticks_msec() / 1000.0 < _show_until


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or key.ctrl_pressed or key.alt_pressed:
		return
	# < and > (shift with comma and full stop): the songs. A plain full
	# stop marks the moment in the flight log (main.gd).
	if key.shift_pressed or key.keycode in [KEY_LESS, KEY_GREATER]:
		match key.keycode:
			KEY_COMMA, KEY_LESS:
				_step(-1)
			KEY_PERIOD, KEY_GREATER:
				_step(1)
		return
	match key.keycode:
		KEY_M:
			toggle()
		KEY_N:
			if not n_is_taken:
				next_station()
		KEY_BRACKETLEFT:
			change_volume(-VOLUME_STEP)
		KEY_BRACKETRIGHT:
			change_volume(VOLUME_STEP)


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


func change_volume(by: float) -> void:
	volume = clampf(snappedf(volume + by, VOLUME_STEP), 0.0, 1.0)
	_player.volume_linear = volume * volume
	_say("Music volume %d%%" % roundi(volume * 100.0))
	_remember()


func change_prop_volume(by: float) -> void:
	prop_volume = clampf(snappedf(prop_volume + by, VOLUME_STEP), 0.0, 1.5)
	prop_volume_changed.emit(prop_volume)
	_say("Prop volume %d%%" % roundi(prop_volume * 100.0))
	_remember()


## Say something top right for a few seconds, as the radio's own messages are.
## How large its line is written: the start screen scales its whole window,
## the flight only the text written over it (`Settings.text_scale`).
func set_text_scale(scale: float) -> void:
	_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_label.add_theme_font_size_override("font_size", roundi(18.0 * scale))
	_label.add_theme_constant_override("outline_size", roundi(4.0 * scale))
	_label.offset_right = -16.0 * scale
	_label.offset_left = _label.offset_right
	_top = 12.0 * scale
	_label.offset_top = _top
	_label.offset_bottom = _label.offset_top
	_fit()


func say(text: String) -> void:
	_say(text)


## Where the line stands across the window, px from its left edge: from
## where to where. (Whether it is shown now or not.)
func span() -> Vector2:
	var wide := maxf(_label.size.x, _label.get_combined_minimum_size().x)
	var right := _label.get_viewport_rect().size.x + _label.offset_right
	return Vector2(right - wide, right)


## The flight says how far down from the top of the window it has written
## where the line stands (`span`): the line goes under that. Every frame;
## the start screen has nothing there (`set_text_scale` puts it back).
func keep_under(taken: float) -> void:
	var at := maxf(_top, taken + 0.35 * _top)
	if at != _label.offset_top:
		_label.offset_top = at
		_label.offset_bottom = at


## How far down from the top of the window the line reaches while it
## shows, px; 0 while it does not.
func reach() -> float:
	return _label.offset_top + _label.size.y if _label.visible else 0.0


## Take the message now showing off the screen: what a flight said last
## is nothing to the start screen that comes after it.
func hush() -> void:
	_show_until = 0.0
	_label.visible = false


## Whether a message is on the screen now.
func shown() -> bool:
	return _label.visible


## Where the line is on the screen while it shows, else nothing: for a
## test that nothing lies over anything.
func taken() -> Rect2:
	return _label.get_global_rect() if _label.visible else Rect2()


## Set by a flight that uses N for something of its own (a flying lesson).
var n_is_taken := false


## Take the radio's messages off the screen, or let them show again.
func set_hidden(hidden: bool) -> void:
	_hidden = hidden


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
		return "music off"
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
	_fit()


## A long message goes on to the next line, short of the middle of the
## window, where the race readout is.
func _fit() -> void:
	var widest := floorf(_label.get_viewport_rect().size.x * WIDEST)
	var wide := _label.get_theme_font("font").get_multiline_string_size(_label.text, HORIZONTAL_ALIGNMENT_LEFT, -1,
			_label.get_theme_font_size("font_size")).x + 2.0 * _label.get_theme_constant("outline_size")
	var wraps := wide > widest
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if wraps else TextServer.AUTOWRAP_OFF
	_label.custom_minimum_size.x = widest if wraps else 0.0
	# (No larger than its words: it grows from its top right corner.)
	_label.offset_left = _label.offset_right
	_label.offset_bottom = _label.offset_top


func _remember() -> void:
	var saved := ConfigFile.new()
	saved.set_value("radio", "on", playing)
	saved.set_value("radio", "station", "" if stations.is_empty() else stations[station]["name"])
	saved.set_value("radio", "volume", volume)
	saved.set_value("props", "volume", prop_volume)
	saved.save(FILE)


func _find_stations() -> void:
	var places: Array[String] = []
	if OS.has_environment("POLOT_MUSIC"):
		places.append(OS.get_environment("POLOT_MUSIC"))
	if OS.has_feature("editor"):
		places.append(ProjectSettings.globalize_path("res://").path_join("../Music").simplify_path())
	else:
		# A build handed out: beside its executable.
		var here := OS.get_executable_path().get_base_dir()
		places.append(here.path_join("Music"))
		if OS.get_name() == "macOS":
			# Inside the app (POLOT.app/Contents/MacOS is where the program is).
			places.append(here.path_join("../Resources/Music").simplify_path())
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
