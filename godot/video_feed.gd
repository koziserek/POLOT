extends Node
## Video to QGroundControl: what the on-board camera sees, as a digital FPV
## system (DJI O3, Walksnail and the like) would send it to the ground,
## H.264 in RTP over UDP (QGroundControl's "UDP h.264 Video Stream", port
## 5600 by default).
##
## A camera of its own follows the on-board one (its tilt, field of view
## and gimbal) and draws 1280x720 into a SubViewport 30 times a second of
## sim time, whatever the window's size and whichever view the pilot has.
## The picture is copied back from the graphics card without waiting for it
## (it arrives a frame or two later) and handed to `VideoLink` (crates/godot
## src/video.rs), which encodes it with GStreamer and sends it through the
## simulated link: weaker with distance and with every wall between the
## craft and the home point, where the pilot stands.
##
## On from the start screen ("Video to QGroundControl"), or with
## `--video=udp://host:port` (`--video=off` for none) on the command line.
## The radios at either end, from the start screen or `--video-range=`:
## `low` (25 mW, Europe's limit), `stock` (500 mW, the default) or `long`
## (1 W and a directional antenna on the ground); see `video_link.rs`. F6
## makes the link ideal (and back): full bitrate, nothing lost, however
## far and whatever is in the way.

const Settings := preload("res://settings.gd")
const WIDTH := 1280
const HEIGHT := 720
const FPS := 30
## Where the start screen's choice is kept (a file of its own).
const FILE := "user://video.cfg"
const DEFAULT_TARGET := "udp://127.0.0.1:5600"
const DEFAULT_RANGE := "stock"
## Copies still on their way back from the graphics card at most; past
## that, frames are left out rather than queued.
const IN_FLIGHT_MAX := 3

var link: Object
var main: Node
var view: SubViewport
var eye: Camera3D
var target := ""
var _next := 0.0
var _taken_at := -1.0
var _in_flight := 0
var _rd: RenderingDevice
## Frame time spent here, ms (the copy back is on the graphics card's time).
var cost_ms := 0.0
## From a frame's turn to be drawn to its picture being back, ms (averaged).
var readback_ms := 0.0
var _taken_us := 0


## Whether the start screen has the video on.
static func saved_on() -> bool:
	var file := ConfigFile.new()
	return file.load(FILE) == OK and bool(file.get_value("video", "on", false))


static func keep_on(on: bool) -> void:
	var file := ConfigFile.new()
	file.load(FILE)
	file.set_value("video", "on", on)
	file.save(FILE)


## The start screen's radios for the link (one of `VideoLink.range_names()`).
static func saved_range() -> String:
	var file := ConfigFile.new()
	return String(file.get_value("video", "range", DEFAULT_RANGE)) if file.load(FILE) == OK else DEFAULT_RANGE


static func keep_range(preset: String) -> void:
	var file := ConfigFile.new()
	file.load(FILE)
	file.set_value("video", "range", preset)
	file.save(FILE)


## The radios for this flight: the command line's `--video-range=`, else
## the start screen's choice (when started from it), else the stock ones.
static func range_for(args: PackedStringArray, from_menu: bool) -> String:
	for arg in args:
		if arg.begins_with("--video-range="):
			return arg.trim_prefix("--video-range=")
	return saved_range() if from_menu else DEFAULT_RANGE


## Where the video goes for this flight, "" for nowhere: the command line's
## `--video=`, else the start screen's choice (when started from it).
static func target_for(args: PackedStringArray, from_menu: bool) -> String:
	for arg in args:
		if arg.begins_with("--video="):
			var wanted := arg.trim_prefix("--video=")
			return "" if wanted in ["off", "no", "0", ""] else wanted
		if arg == "--video":
			return DEFAULT_TARGET
	return DEFAULT_TARGET if from_menu and saved_on() else ""


## Start sending what `main_node.camera` sees to `where`.
func setup(main_node: Node, where: String) -> void:
	main = main_node
	target = where
	name = "VideoFeed"
	# After the main scene's own frame: the craft and its camera are placed.
	process_priority = 2
	view = SubViewport.new()
	view.size = Vector2i(WIDTH, HEIGHT)
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	# Cheap edges: the encoder smooths more than this would.
	view.msaa_3d = Viewport.MSAA_DISABLED
	view.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	view.positional_shadow_atlas_size = 2048
	add_child(view)
	eye = Camera3D.new()
	view.add_child(eye)
	eye.make_current()
	var follow := RemoteTransform3D.new()
	follow.name = "VideoFollow"
	main.camera.add_child(follow)
	follow.remote_path = follow.get_path_to(eye)
	_rd = RenderingServer.get_rendering_device()
	link = VideoLink.new()
	var radios := range_for(OS.get_cmdline_user_args(), Settings.from_menu)
	if not link.set_range(radios):
		push_warning("No video range '%s': the stock one (there are %s)" % [radios, ", ".join(VideoLink.range_names())])
	var error: String = link.start(where, main.drone, WIDTH, HEIGHT, FPS)
	if _rd == null:
		error = "needs the Forward+ or Mobile renderer"
	if not error.is_empty():
		link = null
		Radio.say("video off: " + error)
		return
	RenderingServer.frame_post_draw.connect(_after_draw)
	Radio.say("video to " + where.trim_prefix("udp://") + ", for QGroundControl, " + link.get_range() + " radios")


func _exit_tree() -> void:
	if RenderingServer.frame_post_draw.is_connected(_after_draw):
		RenderingServer.frame_post_draw.disconnect(_after_draw)
	if link:
		link.stop()


## One line for the flight readout.
func status_line() -> String:
	return link.status_line() if link else "video off"


## The link for the flight display: `VideoLink.get_stats()` (phase,
## signal_dbm, margin_db, bitrate_kbps, ideal, ...), empty with no video.
func link_info() -> Dictionary:
	return link.get_stats() if link else {}


## F6: an ideal link, or the link budget's. False if there is no video.
func set_ideal(on: bool) -> bool:
	if link == null:
		return false
	link.set_ideal(on)
	return true


func is_ideal() -> bool:
	return link != null and link.is_ideal()


func _process(_delta: float) -> void:
	if link == null:
		return
	var started := Time.get_ticks_usec()
	var camera: Camera3D = main.camera
	eye.fov = camera.fov
	eye.near = camera.near
	eye.far = camera.far
	eye.attributes = camera.attributes
	var home: Vector3 = main.spawns[main.current_spawn].global_position if not main.spawns.is_empty() else Vector3.ZERO
	link.set_places(main.drone.global_position, home)
	var now: float = link.media_time()
	if now >= 0.0 and now >= _next:
		# Late (a slow frame): take this one and go on from here.
		_next = maxf(_next + 1.0 / FPS, now)
		if _in_flight < IN_FLIGHT_MAX:
			view.render_target_update_mode = SubViewport.UPDATE_ONCE
			_taken_at = now
			_taken_us = Time.get_ticks_usec()
	cost_ms = (Time.get_ticks_usec() - started) / 1000.0


## The frame has been drawn: ask for the picture back.
func _after_draw() -> void:
	if _taken_at < 0.0:
		return
	var at := _taken_at
	var since := _taken_us
	_taken_at = -1.0
	var texture := RenderingServer.texture_get_rd_texture(view.get_texture().get_rid())
	if not texture.is_valid():
		return
	_in_flight += 1
	_rd.texture_get_data_async(texture, 0, func(data: PackedByteArray) -> void:
		_in_flight -= 1
		readback_ms += 0.1 * ((Time.get_ticks_usec() - since) / 1000.0 - readback_ms)
		if link:
			link.push_frame(data, at))
