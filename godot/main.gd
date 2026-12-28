extends Node3D
## Loads a map, spawns the drone in it and handles the keyboard.
##
## A map is any scene. The drone gets a collider for each mesh in it and
## starts at the node named "Spawn", see `_add_colliders`. Nodes named
## "Spawn_..." are further places to start from, on the number keys. Pick a
## map with `-- --map=res://maps/citadel.tscn`; the default is the valley.
##
## A gamepad or radio is read directly by the Drone node on its own thread
## (mode 2: left stick = throttle + yaw, right stick = pitch + roll,
## A = arm, B = reset; on a radio, the channel its layout arms on).
## Keyboard, used until such a device is touched: W/S throttle, A/D yaw,
## arrow keys pitch + roll.
## Always: Space = arm / disarm, R = reset, T = catapult the plane into the air
## (where there is no room to take off), C = the helicopter's throttle hold
## (the motor stopped, still armed: autorotation), 1-9 = jump to a spawn point, F2 = next flight
## controller, J / K = tilt the camera down / up by 5 degrees, H / L = narrow /
## widen its field of view by 5 degrees, F = fisheye lens on / off, B = the
## look of a small camera on / off (see `camera_look.gdshader`), G = gimbal
## view on / off (the on-board camera keeps level and is aimed with the arrow
## keys), E = richer light on / off (light bouncing between surfaces, and haze that the sun
## shines through; costs frame rate), V = next
## view (on board, chase, from the ground), P = pause, Shift+M = prop sound on / off,
## - / = = props quieter / louder, M = music on / off, N = next radio station,
## < / > = previous / next song, full stop = mark the moment in the flight log, [ / ] = music quieter / louder
## (see `radio.gd`), F1 or ? = what every key does, alone on the screen,
## Esc = quit. On screen: U = flight readout, I = race readout and the pointer
## to the next gate, O = settings and system lines; each key shows or hides.
## On a map with a course, laps are timed (see `race.gd`) and Enter restarts
## the race from the start. In the chase view, drag with the left mouse button to look
## around the quad and use the wheel to move closer or further.
## The field of view is the vertical one of the flat picture, as Godot counts
## it. The fisheye lens keeps what the corners of the screen see and bends
## the rest, see `fisheye.gdshader`.
##
## Flight controllers: the built-in one, real Betaflight in-process, and real
## Betaflight as a separate SITL process. Start with `-- --fc=betaflight` or
## `-- --fc=betaflight-sitl` to pick one from the start. Both need
## scripts/build-betaflight.sh to have been run, see docs/firmware.md. ArduPilot
## (`--fc=ardupilot-sitl`) and PX4 (`--fc=px4-sitl`) fly it likewise, as SITL
## processes, after scripts/build-ardupilot.sh and scripts/build-px4.sh.
## Their GPS: `--gps=ideal` (the default) or `--gps=realistic`.
## Their battery: `--battery=emptying` (the default), `sagging` or `infinite`;
## `--battery-mah=650` for a pack of your own (else the drone's).
## `--fc=px4-autonomy` is PX4 set up for offboard programs and missions
## (stock modes and failsafes) instead of acro, see docs/autonomy.md.
## `--fc=rotorflight-sitl` flies the helicopter with Rotorflight, after
## scripts/build-rotorflight.sh.
##
## Airframes: `-- --drone=racer` (the default), `whoop`, `air75`, `kayoumini`, `three`,
## `longrange`, `heavy`, `hexa`, `x8`, `x12`, `plane`, `wing`, `glider`, `tug`,
## `aerobat` or `heli`, see docs/craft.md.
## Betaflight flies the small quads only.

const Settings := preload("res://settings.gd")
const PairLog := preload("res://pair_log.gd")
const Daylight := preload("res://maps/daylight.gd")
const FabMap := preload("res://maps/fab_map.gd")
const Tracks := preload("res://maps/tracks.gd")
const Quality := preload("res://quality.gd")
const Options := preload("res://options.gd")
const DEFAULT_MAP := "res://maps/valley.tscn"
const CAMERA_TILT_DEG := 25.0
const CAMERA_TILT_STEP_DEG := 5.0
const CAMERA_TILT_MAX_DEG := 80.0
const CAMERA_FOV_DEG := 95.0
const CAMERA_FOV_STEP_DEG := 5.0
const CAMERA_FOV_MIN_DEG := 50.0
const CAMERA_FOV_MAX_DEG := 140.0
## With the fisheye lens the picture is rendered this much larger than the
## screen each way, because the lens enlarges its middle (about 1.9x at the
## default field of view). Higher is sharper and costs frame rate.
const FISHEYE_OVERSAMPLE := 1.5
const KEY_THROTTLE_RATE := 0.9
## Keys are all-or-nothing; keep them well inside the rate curve.
const KEY_STICK := 0.5

## Outside views: the lens is an ordinary one.
const OUTSIDE_FOV_DEG := 60.0
const CHASE_DISTANCE := 1.6
const CHASE_DISTANCE_MIN := 0.3
const CHASE_DISTANCE_MAX := 40.0
## How fast the chase camera swings round behind the quad, 1/s.
const CHASE_SWING := 6.0
## Eye height of the pilot standing at the spawn point, m.
const GROUND_EYE_HEIGHT := 1.7

## The flight modes of the '/' key, as `Drone.set_flight_mode` counts them:
## the name on the readout, and what the radio says on choosing it.
const FLIGHT_MODES := [
	["ACRO", "acro: the sticks set rates of turn"],
	["VIEW ONLY", "view only: your sticks are not passed on, the drone hovers. The arm switch still disarms"],
	["ANGLE", "angle: the stick sets the bank, centred is level"],
	["HORIZON", "horizon: level round the centre of the stick, rolls over at its ends"],
]
## What the same four are on PX4's autonomy setup (`AUTONOMY_PARAMS` in
## crates/runtime/src/px4.rs).
const PX4_AUTONOMY_MODES := [
	["POSITION", "position: centred sticks hold the place, the sticks move it"],
	["HOLD", "view only, PX4 in hold: your sticks are not passed on; a ground station or an offboard program may take it (mission, offboard). The arm switch still stops the motors"],
	["ALTITUDE", "altitude: the stick sets the bank, centred throttle holds the height"],
	["STABILIZED", "stabilized: the stick sets the bank, the throttle is yours"],
]

enum { FC_BUILTIN, FC_BETAFLIGHT, FC_BETAFLIGHT_SITL, FC_ARDUPILOT_SITL, FC_PX4_SITL, FC_ROTORFLIGHT_SITL, FC_BETAFLIGHT_HITL, FC_COUNT }
enum { VIEW_ON_BOARD, VIEW_CHASE, VIEW_GROUND, VIEW_COUNT }
const VIEW_NAMES := ["on board", "chase", "from the ground"]

## On a split screen (split.gd), which player this flight is: 1 or 2; 0, a
## flight alone. The second flies in the map the first (`first`) has set up.
## Set before the node enters the tree.
var player := 0
var first: Node
## The match the two players are in (versus.gd), or null: it then keeps
## the race's count through a reset, and hears of every reset.
var versus: Node
## How long the craft flew in the last frame, s (`_flown_since_last_frame`).
var flown := 0.0
## Whether the keyboard flies the craft when it has no stick device, and
## whether the arrows aim its gimbal: split.gd gives each to one player.
var keys_fly := true
## Seconds until `_hint_at_receiver` looks.
var _receiver_hint_in := 5.0
var keys_aim := true
## Room kept free at the bottom for split.gd's line, px, and how large the race
## readout is written (half a screen has less room).
var bottom_room := 0.0
var race_text := 1.0
## The map flown in.
var map_node: Node
## Where the second player starts, for each of `spawns`: beside the first.
var _beside: Array[Transform3D] = []
## Render layers of a split screen, by player: the craft itself, which its
## own on-board camera leaves out, and marks that only its pilot sees.
const CRAFT_LAYERS := [1, 1 << 16, 1 << 17]
const MARK_LAYERS := [1, 1 << 18, 1 << 19]

var drone: Drone
## A tow flight (tow.gd), or null: a tug and a glider on a line, the pilot
## with one of them. `-- --tow=<who>[,<tug>[,<height>]]`: who the pilot is
## ("tug", "glider", or "watch" for both flown by their programs), the tug's
## airframe ("tug", or a multirotor with a hook: "heavy", "hexa", "x8",
## "x12") and the height above the field the glider is let go
## at, m; `--tow-spot=<x>,<z>`: where the glider's program lands it. On the
## built-in flight controller, and without a race course: the field is
## needed for the take-off.
##
## Two players on a split screen, one tows and one is towed: `--two-players
## --tow=two[,<tug>[,<height>]]`, with `--tow-roles=tug,glider` (player 1
## the tug, player 2 the glider: the default) or `glider,tug`; from the
## start screen `Settings.tow_two`. Both craft are in player 1's flight
## (`Drone.ride_tow`) and there is one tow.gd, player 1's, which player 2's
## `tow` is too. Each flies their own craft by hand, lets the line go (F5,
## or their controller's fire button), and hands their craft to its
## program or takes it back (F10); Tab is the split screen's own key and
## changes nobody's craft.
var tow: Node3D
## In a tow with two pilots: whether this player's release button was held
## at the last frame.
var _release_held := false
## What a test adds to the command line, before the node enters the tree.
var extra_args := PackedStringArray()
## On-screen readouts: flight (top left), race (top middle), settings and
## system (bottom left). U, I and O show and hide them.
var hud: Label
## The drawn flight displays (Y), see osd.gd, and whether the flight readout
## in whichever style is shown (U).
var osd: Control
var flight_shown := true
const HUD_FILE := "user://hud.cfg"
var hud_race: Label
var hud_info: Label
## The sticks on screen (F4 or ;).
var sticks_view: Control
## The map in the corner (minimap.gd): the ' key, or `--minimap=small`.
var minimap: Control
## Lap timing, or null on a map without a course.
var race: Node
## The racing line for the course and the drone flown (F3, racing_line.gd).
var racing_line: Node3D
## Where every flight from the start screen is written down (full stop
## marks a moment; `_flight_log_stem`, polot_runtime's flight_log).
const FLIGHTS_DIR := "user://flights"

## A recorded flight being shown in place of flying (replay.gd), or null:
## one chosen on the start screen, or this flight so far (F11).
var replay: Node
## A flight of two craft is written down as one log of both (pair_log.gd)
## in place of a flight log of this craft's: the writer (a `PairLogWriter`),
## or null. A tow's is begun here, two players' by split.gd. And what any
## log of this flight says of it in its first line.
var pair_log: RefCounted
var log_about := {}

## The flight director on the glass cockpit display (F8, flight_director.gd).
var director: RefCounted = preload("res://flight_director.gd").new()
var director_on := false
## A flying lesson, or null: on the maps of the school (lesson.gd).
var lesson: Node
## Video to QGroundControl, when on (video_feed.gd).
var video: Node
var key_throttle := 0.0
## How many resets of the craft have been seen (`Drone.get_reset_count`), and
## the sim's time at the last frame, s.
var _resets_seen := 0
var _sim_time_seen := 0.0
## A frame's worth of the sim's time beyond this, s, is not a frame's worth.
const MAX_FLOWN := 1.0
## Something else is flying (a film script): the keyboard's sticks are not
## written every frame.
var scripted := false
var fc_error := ""
var current_fc := FC_BUILTIN
## How PX4 is set up when it flies: "fpv" (`--fc=px4-sitl`) or "autonomy"
## (`--fc=px4-autonomy`).
var px4_setup := "fpv"
## Places to start from: the map's "Spawn" first, then its "Spawn_..." nodes by name.
var spawns: Array[Node3D] = []
var current_spawn := 0
## What to call the track laid over the map, if one was.
var track_name := ""
## What lap records here are kept under.
var record_key := ""
var muted := false
var camera: Camera3D
var model: Node3D
var view := VIEW_ON_BOARD
## Camera for the outside views.
var outside: Camera3D
## Where the chase camera sits relative to the quad's heading (radians), and how far.
var chase_yaw := 0.0
var chase_pitch := 0.3
var chase_distance := CHASE_DISTANCE
## Heading the chase camera has swung to so far.
var chase_heading := 0.0
var fisheye := false
## Whether this flight uses and keeps the pilot's own camera tilt.
var own_tilt := false
## Where the world is drawn while the fisheye lens is on, and its camera.
var fisheye_view: SubViewport
var fisheye_camera: Camera3D
var fisheye_layer: CanvasLayer
var fisheye_lens: ShaderMaterial
## The small-camera look: blur from turning, fringes, dark corners, noise,
## and exposure that follows the scene. On the on-board view only.
var camera_look := false
## What the radio's switches and knobs do (`radio_switches.gd`).
var switches: RefCounted
## How dark cloud shadows are here and now, and how far they have drifted.
var cloud_shade := 0.0
var cloud_drift := Vector2.ZERO
## The gimbal view (G): the on-board camera hangs level whatever the craft
## does, follows its heading, and is aimed with the arrow keys. How far it
## is turned to the right of the heading and raised above the horizon, in
## degrees, and the heading it follows.
var gimbal := false
var gimbal_pan := 0.0
var gimbal_tilt := -10.0
var gimbal_heading := 0.0
## The fixed camera's tilt, kept while the gimbal has the camera.
var fixed_tilt := 0.0
const GIMBAL_PAN_RATE := 70.0
const GIMBAL_TILT_RATE := 50.0
const GIMBAL_FOLLOW := 5.0

## How much of the bottom of the screen the settings lines and the lesson
## take up, px: the flight display keeps above it. And the part of that
## which lies all the way across the screen (a replay's time bar, the
## player's name and life on a split screen).
var _bottom := 0.0
var _bottom_across := 0.0

## Bounced light and sunlit haze, see `_set_rich_light`.
var rich_light := false
var look_layer: CanvasLayer
var look_material: ShaderMaterial
var look_exposure := CameraAttributesPractical.new()
var _camera_was := Basis.IDENTITY


func _ready() -> void:
	# The sim never waits on a frame, so frames should never wait on anything
	# either: don't batch input events up to once per frame.
	Input.use_accumulated_input = false
	# The start screen draws its whole window larger; here only the text
	# over the flight is (`_apply_text_scale`), never the flight display.
	get_window().content_scale_factor = 1.0
	if not Settings.from_menu:
		var saved := ConfigFile.new()
		if saved.load(Settings.FILE) == OK:
			Settings.ui_scale = saved.get_value("flight", "ui_scale", Settings.ui_scale)
	# From the start screen: what was chosen there. Started directly: the
	# map's own defaults, and the command line (`--map=`, `--time=`,
	# `--wind=<km/h>,<from, degrees>`, `--fc=`, `--drone=`, `--aa=`).
	var args := OS.get_cmdline_user_args() + extra_args
	var map_path := DEFAULT_MAP
	var time := "default"
	var wind := Vector3.ZERO
	var controller := "builtin"
	var airframe := "racer"
	var gps := "ideal"
	var battery := "emptying"
	var battery_mah := 0.0
	# The race track: null leaves the map as it is built, "" is none,
	# "classic" the map's own course, else a variant of maps/tracks.gd.
	var track: Variant = null
	var gate_size := "training"
	var gate_style := "realistic"
	var tow_fly := ""
	var tow_tug := "tug"
	var tow_height := 150.0
	var tow_spot := Vector2.INF
	var tow_roles := "tug,glider"
	if Settings.from_menu:
		tow_fly = Settings.tow
		if Settings.two_players and Settings.tow_two != "":
			tow_fly = "two"
			tow_roles = Settings.tow_two
		tow_tug = Settings.tow_tug
		tow_height = Settings.tow_height
		track = Settings.track
		gate_size = Settings.gate_size
		gate_style = Settings.gate_style
		map_path = Settings.map
		time = Settings.time
		wind = Settings.wind_velocity()
		controller = Settings.controller
		airframe = Settings.drone
		gps = Settings.gps
		battery = Settings.battery
		battery_mah = float(Settings.battery_mah.get(Settings.drone, 0.0))
	else:
		for arg in args:
			if arg.begins_with("--map="):
				# By its whole path or its name alone (`--map=flat`).
				map_path = arg.trim_prefix("--map=")
				if Options.map_path(map_path) != "":
					map_path = Options.map_path(map_path)
			elif arg.begins_with("--time="):
				time = arg.trim_prefix("--time=")
			elif arg.begins_with("--wind="):
				var parts := arg.trim_prefix("--wind=").split(",")
				Settings.wind_kmh = float(parts[0])
				Settings.wind_from = float(parts[1]) if parts.size() > 1 else 270.0
				wind = Settings.wind_velocity()
			elif arg.begins_with("--fc="):
				controller = arg.trim_prefix("--fc=")
			elif arg.begins_with("--drone="):
				airframe = arg.trim_prefix("--drone=")
			elif arg.begins_with("--gps="):
				gps = arg.trim_prefix("--gps=")
			elif arg.begins_with("--battery-mah="):
				battery_mah = float(arg.trim_prefix("--battery-mah="))
			elif arg.begins_with("--battery="):
				battery = arg.trim_prefix("--battery=")
			elif arg.begins_with("--track="):
				track = arg.trim_prefix("--track=")
			elif arg.begins_with("--gates="):
				var parts := arg.trim_prefix("--gates=").split(",")
				gate_size = parts[0]
				gate_style = parts[1] if parts.size() > 1 else gate_style
			elif arg.begins_with("--tow="):
				var parts := arg.trim_prefix("--tow=").split(",")
				tow_fly = parts[0]
				tow_tug = parts[1] if parts.size() > 1 else tow_tug
				tow_height = float(parts[2]) if parts.size() > 2 else tow_height
			elif arg.begins_with("--tow-spot="):
				var parts := arg.trim_prefix("--tow-spot=").split(",")
				if parts.size() > 1:
					tow_spot = Vector2(float(parts[0]), float(parts[1]))
			elif arg.begins_with("--tow-roles="):
				tow_roles = arg.trim_prefix("--tow-roles=")
	if player == 2:
		# Player 2's own drone, if one was chosen (`--drone2=`).
		var own := Settings.drone2 if Settings.from_menu else ""
		for arg in args:
			if arg.begins_with("--drone2="):
				own = arg.trim_prefix("--drone2=")
		if own != "":
			airframe = own
			if Settings.from_menu:
				battery_mah = float(Settings.battery_mah.get(own, 0.0))
	# Two players, one at each end of the line: player 1 flies the craft
	# named first in the roles, player 2 the other, in player 1's flight.
	var tow_two := false
	if tow_fly == "two":
		if player == 0:
			push_warning("--tow=two is for two players (add --two-players): flying alone")
		elif player == 1 or (first.tow != null and first.tow.two):
			tow_two = true
			tow_fly = "tug" if tow_roles.begins_with("glider") == (player == 2) else "glider"
			airframe = tow_tug if tow_fly == "tug" else "glider"
	if not tow_two and (player > 0 or Settings.two_players or not tow_fly in ["tug", "glider", "watch"]):
		tow_fly = ""
	# A recorded flight shown instead of flying (replay.gd, which has set
	# the map and the rest as the flight had them).
	var replaying := Settings.from_menu and Settings.replay.has("path") and player == 0
	if tow_fly != "":
		# The field is for the take-off: no course on it, and both craft
		# on the built-in controller.
		track = ""
		controller = "builtin"
	# Smoothed edges and the resolution the world is drawn at (picture.gd):
	# the start screen's choice (FSR 2 from 77 % unless changed), or
	# `--aa=off`, `smaa`, `2x`, `4x`, `8x`,
	# `taa`, `fsr2` or `fsr2-0.77` on the command line, which holds from
	# the start screen too.
	# `--borderless`: no title bar, so that a recording of the window is
	# the picture alone.
	if "--borderless" in args:
		Settings.borderless(get_window())
	# `--shot=FILE [--shot-after=SECONDS]`: save what the screen shows after
	# that long (10 s unless given) and quit, to see that a build runs.
	for arg in args:
		if arg.begins_with("--shot=") and player == 0:
			var after := 10.0
			for other in args:
				if other.begins_with("--shot-after="):
					after = float(other.trim_prefix("--shot-after="))
			_shoot_and_quit.call_deferred(arg.trim_prefix("--shot="), after)
	# The quality level (quality.gd, `--quality=high`, `medium`, `low`,
	# `air`): what the maps read of it as they are built, before the map;
	# the rest, and the smoothing, once the map is there.
	Quality.choose(Quality.chosen(args))
	var map: Node
	if first:
		map = first.map_node
	elif map_path.begins_with(FabMap.PACKS_DIR):
		# The demo level of a converted scenery pack, see maps/fab_map.gd.
		map = FabMap.new()
		map.name = "FabMap"
		map.level = map_path
	else:
		# A map there is none of is said and the game ended, here too (the
		# start screen has looked at the command line already, options.gd;
		# this is for a flight started some other way). Going on without a
		# map crashed a build.
		var scene := load(map_path) as PackedScene if Options.map_path(map_path) != "" else null
		if scene == null:
			printerr("POLOT: " + (Options.wrong_map(map_path) if Options.wrong_map(map_path) != "" else "'%s' is not a map." % map_path))
			set_process(false)
			set_process_unhandled_input(false)
			get_tree().quit(Options.EXIT_CODE)
			return
		map = scene.instantiate()
		# Read ahead with a bar by loading.gd: let it go now it is used.
		if Engine.has_meta("loaded_map"):
			Engine.remove_meta("loaded_map")
	if track != null and "race_course" in map:
		map.set("race_course", track == "classic")
	map_node = map
	if first == null:
		add_child(map)
		Daylight.apply(map, time)
		cloud_shade = Daylight.cloud_shadows(map, time)
		RenderingServer.global_shader_parameter_set("cloud_shade", cloud_shade)
	Quality.apply(self, Quality.level, args)
	# The clouds' texture is set here, not in project.godot: a texture named
	# there is loaded by the render thread as it starts, which with
	# `--render-thread separate` waits for the main thread while the main
	# thread waits for it (Godot 4.7 hangs before the first frame).
	RenderingServer.global_shader_parameter_set("cloud_tex", preload("res://maps/clouds.tres"))

	# The drone simulates on its own thread, so it needs its own copy of
	# everything solid, handed over before it enters the tree.
	drone = Drone.new()
	drone.set_seat(player)
	if first:
		# With the track's gates in it.
		drone.copy_colliders_from(first.drone)
	else:
		drone.set_light_level(Daylight.light_level(map))
		_add_colliders(map)
		# A map that needs to know what is solid (see citadel_v2_night.gd).
		if map.has_method("colliders_ready"):
			map.colliders_ready(drone)
	var extra := map.find_children("Spawn_*", "Node3D", true, false)
	extra.sort_custom(func(a: Node, b: Node) -> bool: return String(a.name) < String(b.name))
	var spawn := map.find_child("Spawn", true, false) as Node3D
	if spawn:
		spawns.append(spawn)
	for node in extra:
		spawns.append(node as Node3D)
	# A track laid out by rule, while the drone can still say where there
	# is free space; its gates are then solid too.
	record_key = map_path
	var variant := Tracks.find(track) if track is String else -1
	if first:
		track_name = first.track_name
		record_key = first.record_key
		current_spawn = first.current_spawn
	elif variant >= 0 and not spawns.is_empty():
		var course := Tracks.build(map, drone, variant, gate_size, gate_style, spawns)
		if course:
			_add_colliders(course)
			track_name = "%s (%s): %d gates, %d m" % [Tracks.VARIANTS[variant]["name"], Tracks.VARIANTS[variant]["level"],
					course.get_meta("track_gates"), roundi(course.get_meta("track_length"))]
			record_key = "%s#%s/%s/%s" % [map_path, track, gate_size, gate_style]
			current_spawn = course.get_meta("track_spawn")
		else:
			track_name = "no room here for the track '%s'" % Tracks.VARIANTS[variant]["name"]
	if first:
		_beside = _places_beside(3.0 if airframe in ["heavy", "x8", "x12", "heli"] or airframe in Settings.PLANES else 1.5)
	if not spawns.is_empty():
		drone.transform = _start_at(current_spawn)
	drone.set_wind(wind)
	drone.set_battery_mode(battery)
	# Which gamepad or radio, and what its axes and buttons do.
	if Settings.from_menu:
		Settings.apply_input(drone, 2 if player == 2 else 1)
	else:
		Settings.set_arm_channel(drone, "")
	# The pilot's stick curves for the built-in controller; the school's
	# first lessons are judged with its own.
	if Settings.from_menu and int((map.get_meta("lesson", {}) as Dictionary).get("number", 99)) > 5:
		drone.set_rates(PackedFloat32Array(Settings.rates))
	if tow_two and player == 2:
		# The other craft of player 1's flight.
		if not drone.ride_tow(first.drone):
			tow_fly = ""
			tow_two = false
	elif tow_fly != "" and not drone.set_tow(tow_tug, "glider", 0.0, tow_height, tow_fly):
		push_warning("'%s' cannot tow (the towplane and the multirotors with a hook can): flying alone" % tow_tug)
		tow_fly = ""
		tow_two = false
	if tow_fly != "":
		airframe = drone.get_airframe()
		if tow_spot.is_finite() and player < 2:
			# On the ground there, or at the start's height where there is none.
			var above := Vector3(tow_spot.x, drone.position.y + 500.0, tow_spot.y)
			var drop := drone.drop_below(above, 2000.0)
			drone.set_tow_spot(Vector3(above.x, above.y - drop if drop >= 0.0 else drone.position.y, above.z), NAN)
	elif not drone.set_airframe(airframe):
		push_warning("No airframe '%s': flying the racer (there are %s)" % [airframe, ", ".join(Settings.DRONES.keys())])
	drone.set_battery_capacity_mah(battery_mah)
	if not drone.set_gps(gps):
		push_warning("No GPS '%s': the ideal one (there are %s)" % [gps, ", ".join(Settings.GPS_KINDS.keys())])
	if replaying:
		# The sim stands still from the start: the craft is drawn from the log.
		drone.show_recording(true)
	add_child(drone)
	if player > 0:
		controller = "builtin"
	_apply_prop_volume(Radio.prop_volume)
	Radio.prop_volume_changed.connect(_apply_prop_volume)
	Radio.set_hidden(false)
	# Run after the drone each frame, so cameras here see where it is now.
	process_priority = 1

	if tow_two and player == 2:
		# Player 1's flight draws both craft and the line: this half looks
		# from the other one.
		tow = first.tow
		tow.seat_second(self, drone)
		model = tow.model_of(self)
	elif tow_fly != "":
		# Both craft, neither the drone's child: see tow.gd.
		tow = preload("res://tow.gd").new()
		tow.two = tow_two
		add_child(tow)
		tow.setup(self, drone, tow_tug, "glider")
		model = tow.active_model()
	else:
		model = build_model(drone, drone)
	if player > 0:
		model.set_layers(CRAFT_LAYERS[player])
	# A bigger airframe is watched from further back.
	chase_distance = CHASE_DISTANCE * maxf(1.0, 0.6 * model.size)
	if model.size < 0.5:
		# Something that fits in a hand is watched from an arm's length.
		chase_distance = 0.6
	outside = Camera3D.new()
	outside.fov = OUTSIDE_FOV_DEG
	outside.near = 0.05
	outside.far = map.get_meta("view_distance", 8000.0)
	add_child(outside)

	camera = Camera3D.new()
	camera.position = model.camera_at
	camera.rotation_degrees.x = model.camera_tilt
	# The pilot's own tilt, set on the start screen or with J and K in an
	# earlier flight. Not in the first lessons of the school, which are
	# flown level and looked at from outside.
	own_tilt = Settings.from_menu and not replaying and not drone.is_plane() and int((map.get_meta("lesson", {}) as Dictionary).get("number", 99)) > 5
	if own_tilt and Settings.camera_tilt >= 0.0:
		camera.rotation_degrees.x = clampf(Settings.camera_tilt, 0.0, CAMERA_TILT_MAX_DEG)
	camera.fov = CAMERA_FOV_DEG
	camera.near = 0.02
	camera.far = map.get_meta("view_distance", 8000.0)
	drone.add_child(camera)
	# Every flight from the start screen written down (full stop marks a
	# moment), with what a replay needs to show it again in its first line.
	if Settings.from_menu and not replaying:
		log_about = {
			"map": map_path, "craft": airframe, "time": time, "wind": "%s,%s" % [Settings.wind_kmh, Settings.wind_from],
			"track": track if track is String else "", "gates": "%s,%s" % [gate_size, gate_style],
			"tilt": "%.1f" % camera.rotation_degrees.x, "fov": "%.0f" % camera.fov, "player": player,
			"tow": "%s,%s,%s" % [tow_fly, tow_tug, tow_height] if tow_fly != "" else "",
			"versus": Settings.versus if player > 0 else ""}
		if tow_fly != "" and player == 0:
			# Two craft: one log of both, with what the line did (pair_log.gd).
			var about := {}
			for key: String in ["map", "time", "wind", "track", "gates", "tilt", "fov"]:
				about[key] = log_about[key]
			about.merge({"craft1": tow_tug, "craft2": "glider", "flown1": "p1" if tow_fly == "tug" else "program",
					"flown2": "p1" if tow_fly == "glider" else "program", "tug": tow_tug, "release": tow_height, "fly": tow_fly})
			pair_log = PairLog.begin("tow", about, [tow_tug, "glider"])
			drone.record_pair(pair_log, 0)
		elif player == 0:
			drone.set_flight_log_about(preload("res://replay.gd").about_line(log_about))
			drone.start_flight_log(_flight_log_stem(map_path, airframe))
		# (Two players: split.gd writes both down as one log, once both are there.)
	if player > 0:
		for eye: Camera3D in [camera, outside]:
			eye.cull_mask &= ~MARK_LAYERS[3 - player]
		camera.cull_mask &= ~CRAFT_LAYERS[player]
	_set_view(VIEW_ON_BOARD)

	var layer := CanvasLayer.new()
	add_child(layer)
	osd = preload("res://osd.gd").new()
	layer.add_child(osd)
	var saved_hud := ConfigFile.new()
	if saved_hud.load(HUD_FILE) == OK:
		osd.mode = clampi(saved_hud.get_value("hud", "style", 0), 0, osd.NAMES.size() - 1)
	for arg in args:
		if arg.begins_with("--hud="):
			osd.mode = clampi(int(arg.trim_prefix("--hud=")), 0, osd.NAMES.size() - 1)
		# `--view=chase` (or `ground`): start in that view, for a picture of
		# the craft itself.
		elif arg == "--view=chase":
			_set_view.call_deferred(VIEW_NAMES.find("chase"))
		elif arg == "--view=ground":
			_set_view.call_deferred(VIEW_NAMES.find("from the ground"))
	hud = _readout(layer, Control.PRESET_TOP_LEFT, HORIZONTAL_ALIGNMENT_LEFT)
	_show_flight(true)
	hud_race = _readout(layer, Control.PRESET_CENTER_TOP, HORIZONTAL_ALIGNMENT_CENTER)
	hud_race.add_theme_font_size_override("font_size", 22)
	hud_info = _readout(layer, Control.PRESET_BOTTOM_LEFT, HORIZONTAL_ALIGNMENT_LEFT)
	sticks_view = preload("res://sticks.gd").new()
	sticks_view.drone = drone
	layer.add_child(sticks_view)
	sticks_view.visible = saved_hud.get_value("hud", "sticks", false)
	# The map in the corner (minimap.gd): off unless asked for.
	minimap = preload("res://minimap.gd").new()
	layer.add_child(minimap)
	minimap.setup(self, args)

	race = preload("res://race.gd").new()
	race.marker_layers = MARK_LAYERS[player]
	add_child(race)
	if not race.setup(map, record_key):
		race.queue_free()
		race = null
	elif not replaying:
		# Where the race stands goes into the flight log as it changes.
		race.changed.connect(_note_race)
	racing_line = preload("res://racing_line.gd").new()
	racing_line.layers = MARK_LAYERS[player]
	add_child(racing_line)
	racing_line.setup(drone, race)
	# N skips a step of a lesson: not the radio's next station as well.
	Radio.n_is_taken = map.has_meta("lesson")
	if map.has_meta("lesson") and not replaying:
		lesson = preload("res://lesson.gd").new()
		add_child(lesson)
		lesson.setup(self, drone, race, layer, map.get_meta("lesson"))
		_set_view(int((map.get_meta("lesson") as Dictionary).get("view", view)))
	_apply_text_scale()

	if controller == "betaflight":
		_use_fc(FC_BETAFLIGHT)
	elif controller == "betaflight-sitl":
		_use_fc(FC_BETAFLIGHT_SITL)
	elif controller == "betaflight-hitl":
		_use_fc(FC_BETAFLIGHT_HITL)
	elif controller == "ardupilot-sitl":
		_use_fc(FC_ARDUPILOT_SITL)
	elif controller == "px4-sitl" or controller == "px4-autonomy":
		px4_setup = "autonomy" if controller == "px4-autonomy" else "fpv"
		_use_fc(FC_PX4_SITL)
	elif controller == "rotorflight-sitl":
		_use_fc(FC_ROTORFLIGHT_SITL)

	var video_to: String = preload("res://video_feed.gd").target_for(args, Settings.from_menu)
	if not video_to.is_empty() and player == 0 and not replaying:
		video = preload("res://video_feed.gd").new()
		add_child(video)
		video.setup(self, video_to)
	if replaying:
		replay = preload("res://replay.gd").new()
		add_child(replay)
		replay.start(self, Settings.replay["path"], float(Settings.replay.get("at", 0.0)), "menu")


## Where the race stands, into the flight log: this craft's own, or the
## one of both craft, with which player's race it is.
func _note_race() -> void:
	if pair_log:
		pair_log.event("race p=%d %s" % [maxi(player, 1), race.note().trim_prefix("race ")])
	else:
		drone.note_in_flight_log(race.note())


## The model of the airframe `craft` (a `Drone`) is set to, under `parent`.
func build_model(craft: Drone, parent: Node) -> Node3D:
	return preload("res://drone_model.gd").build_for(craft, parent)


## In a tow: let the line go, from this pilot's end of it. (With two
## pilots both readouts say RELEASED; the radio's line would lie over
## player 2's.)
func release_tow() -> void:
	drone.release_tow()
	if not tow.two:
		Radio.say("tow line released" if tow.line() == "attached" else "the tow line is gone already")


## In a tow with two pilots: the release on this player's own controller,
## which is what fires in a deathmatch (versus.gd): a gamepad's right
## bumper or the button chosen on the start screen, a radio's SF or the
## channel chosen there. Lets go once on a press.
func _release_by_button() -> void:
	var held := false
	if switches != null and not scripted:
		held = switches.fire
		var device: String = switches.device()
		if not held and device != "" and not switches.is_radio(device):
			var button := Settings.fire_button - 1 if Settings.fire_button > 0 else (5 if drone.has_direct_input() else JOY_BUTTON_RIGHT_SHOULDER)
			held = int(drone.get_raw_buttons()) & (1 << button) != 0
	if held and not _release_held and tow.line() == "attached":
		release_tow()
	_release_held = held


## In a tow, the pilot has gone over to the other craft: the cameras look
## from that one now.
func _look_from_active_craft() -> void:
	look_from(tow.active_model())


## The cameras look from the model `craft` from now on: the craft the
## pilot has gone over to, or the one a replay follows.
func look_from(craft: Node3D) -> void:
	model.set_shadow_only(false)
	model = craft
	camera.position = model.camera_at
	if not gimbal:
		camera.rotation_degrees.x = model.camera_tilt
	chase_distance = CHASE_DISTANCE * maxf(1.0, 0.6 * model.size)
	chase_heading = _heading()
	key_throttle = 0.0
	_set_view(view)


func _use_fc(which: int) -> void:
	if tow:
		Radio.say("a tow flies on the built-in controller")
		return
	var build := Settings.firmware_dir()
	var sitl := build.path_join("betaflight_SITL.elf")
	# Each airframe Betaflight flies keeps its own settings: what is tuned
	# for one in the Configurator is not what the other wants.
	var workdir := ProjectSettings.globalize_path("user://betaflight" if drone.get_airframe() == "racer" else "user://betaflight-" + drone.get_airframe())
	key_throttle = 0.0
	fc_error = ""
	match which:
		FC_BETAFLIGHT:
			fc_error = drone.use_betaflight(build.path_join("libbetaflight_inprocess.so"), sitl, workdir)
		FC_BETAFLIGHT_SITL:
			fc_error = drone.use_betaflight_sitl(sitl, workdir)
		FC_BETAFLIGHT_HITL:
			fc_error = drone.use_betaflight_hitl()
		FC_ARDUPILOT_SITL:
			fc_error = drone.use_ardupilot_sitl(build.path_join("arducopter"), build.path_join("arducopter-defaults.parm"),
					ProjectSettings.globalize_path("user://ardupilot"))
		FC_PX4_SITL:
			# PX4 runs from its own build directory, beside ours.
			var px4 := Settings.px4_dir()
			fc_error = drone.use_px4_sitl_setup(px4, ProjectSettings.globalize_path("user://px4"), px4_setup)
		FC_ROTORFLIGHT_SITL:
			fc_error = drone.use_rotorflight_sitl(Settings.rotorflight_binary(), ProjectSettings.globalize_path("user://rotorflight"))
		_:
			drone.use_builtin_fc()
	current_fc = which if fc_error.is_empty() else FC_BUILTIN
	if not plane_levels(drone.get_flight_mode()):
		# A plane handed to a firmware in angle or horizon: acro there.
		drone.set_flight_mode(0)
	if not fc_error.is_empty():
		push_warning(fc_error)
		# Said where it is seen: the craft is on the built-in controller.
		Radio.say("built-in controller instead: " + fc_error)


## A flight controller that is only plugged in is left alone: its receiver
## is read once the pilot has chosen it. Say so to a pilot with nothing else
## to fly with. Once a flight, after a few seconds.
func _hint_at_receiver(delta: float) -> void:
	if _receiver_hint_in <= 0.0:
		return
	_receiver_hint_in -= delta
	if _receiver_hint_in > 0.0 or player > 0 or drone.has_stick_device():
		return
	if String(Settings.input["device"]).is_empty() and Drone.flight_controller_port_present():
		Radio.say("no radio found. To fly with the receiver on your flight controller: start screen, Controller map, \"Radio receiver on a flight controller's USB port\"")


## The map still has its loading screen over the view (the islands, whose
## swell comes in behind it over the first seconds): the flight stands
## still, its motors are held and no key reaches it, so that nobody arms a
## craft they cannot see; an arm switch thrown meanwhile arms it when the
## view opens, and the flight log, which begins at the arming, with it. A
## match's countdown stands too: it goes by the time flown. (Not a flight
## a test or the benchmark carries about by hand.)
var _waiting_for_map := false


func waits_for_map() -> bool:
	return _waiting_for_map


func _hold_for_map() -> void:
	var covered: bool = not scripted and map_node != null and map_node.has_method("covers_the_view") and map_node.covers_the_view()
	if covered == _waiting_for_map:
		return
	_waiting_for_map = covered
	drone.set_paused(covered)
	if versus == null:
		# (A match holds the motors itself until its GO.)
		drone.set_motors_cut(covered)


func _process(delta: float) -> void:
	_hold_for_map()
	# A recorded flight shown: the craft is put where it was, nothing flies.
	var showing := replay != null
	if showing:
		Settings.feed_joypads(drone, player)
		if not _waiting_for_map:
			replay.advance(delta)
	elif not scripted:
		Settings.feed_joypads(drone, player)
		_hint_at_receiver(delta)
		if switches == null:
			switches = preload("res://radio_switches.gd").new(self)
		switches.update()
	if showing:
		pass
	elif not keys_fly:
		key_throttle = 0.0
		if not drone.has_stick_device() and not scripted:
			drone.set_sticks(0.0, 0.0, 0.0, 0.0)
	elif not drone.has_stick_device() and not scripted:
		var climb := float(Input.is_key_pressed(KEY_W)) - float(Input.is_key_pressed(KEY_S))
		key_throttle = clampf(key_throttle + climb * KEY_THROTTLE_RATE * delta, 0.0, 1.0)
		drone.set_sticks(
			key_throttle,
			0.0 if gimbal else KEY_STICK * (float(Input.is_key_pressed(KEY_RIGHT)) - float(Input.is_key_pressed(KEY_LEFT))),
			0.0 if gimbal else KEY_STICK * (float(Input.is_key_pressed(KEY_UP)) - float(Input.is_key_pressed(KEY_DOWN))),
			KEY_STICK * (float(Input.is_key_pressed(KEY_D)) - float(Input.is_key_pressed(KEY_A))),
		)
	if tow and tow.main != self:
		# Player 2 of a tow with two pilots: player 1's flight has put both
		# craft where they are. The field is where player 1 has it.
		current_spawn = first.current_spawn
		if not showing:
			_release_by_button()
	elif showing and replay.draws_craft:
		# (A replay of two craft draws both itself: a tow's own models
		# stand hidden meanwhile, and the node may be either craft.)
		pass
	elif tow:
		if tow.update(0.0 if drone.is_paused() else delta * (replay.speed if showing else 1.0)):
			_look_from_active_craft()
		if tow.two and not showing:
			_release_by_button()
	else:
		# (A replay's props turn at its speed, backwards when it runs back.)
		model.update(drone.get_rotor_speeds(), 0.0 if drone.is_paused() else delta * (replay.speed if showing else 1.0))
		model.set_surfaces(drone.get_surfaces())
	# Back on its pad, by whatever put it there: our keys have seen to the
	# lap and the flight director themselves, but a button on the radio or
	# the pad, or another flight controller, resets the craft without a word.
	var resets: int = drone.get_reset_count()
	var was_reset := resets != _resets_seen
	if was_reset:
		_resets_seen = resets
		director.reset()
		_restart_race()
		if versus:
			versus.was_reset(self)
	flown = _flown_since_last_frame(was_reset)
	if race and not showing:
		if drone.is_noclip():
			race.spoiled = true
		race.advance(drone.global_position, flown, get_viewport().get_camera_3d().global_position if get_viewport().get_camera_3d() else drone.global_position)
	if lesson and not showing:
		lesson.advance(0.0 if drone.is_paused() else delta)
	_update_outside(delta)
	_update_gimbal(delta)
	_update_fisheye()
	_update_camera_look(delta)
	_update_clouds(delta)
	_bottom = _lay_out_bottom()
	_lay_out_over()
	_update_hud()


## The text written over the flight at `Settings.text_scale`: the race and
## settings lines, the lesson, the radio's line and the help. The flight
## display and the flight readout stay as they are.
func _apply_text_scale() -> void:
	var scale := Settings.text_scale()
	for label: Label in [hud_race, hud_info]:
		label.add_theme_font_size_override("font_size", roundi((22.0 * race_text if label == hud_race else 16.0) * scale))
		label.add_theme_constant_override("outline_size", roundi(6.0 * scale))
	if lesson:
		lesson.set_text_scale(scale)
	Radio.set_text_scale(scale)
	# The help is made again, at the new size, the next time it is shown.
	if help_layer and not help_layer.visible:
		help_layer.queue_free()
		help_layer = null
		_leave_note = null


## On half a screen (split.gd) the race readout in the middle of the top
## leaves the flight readout beside it less room than its longest lines
## take: they go on to the next line there, short of the race's. In steps,
## so that a clock whose digits change width does not lay it out anew each
## frame. A flight alone has the room as a rule, but not for the longest
## lines a flight controller has to say in a narrow window.
var _flight_room := -1.0


func _keep_readouts_apart() -> void:
	if not hud.visible:
		return
	var room := get_viewport().get_visible_rect().size.x - 28.0
	if hud_race.visible and hud_race.text != "":
		room = hud_race.position.x - 14.0 - 16.0
	if versus and player > 0 and versus.huds.size() >= player:
		# (Short of a match's standing in the corner, too.)
		for part: Array in versus.huds[player - 1].taken():
			if (part[1] as Rect2).position.y < hud.position.y + hud.size.y:
				room = minf(room, (part[1] as Rect2).position.x - 14.0 - 16.0)
	room = maxf(140.0, floorf(room / 24.0) * 24.0)
	if room != _flight_room:
		_flight_room = room
		hud.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hud.custom_minimum_size.x = room
		# (No higher than its lines: a label made narrow keeps its height.)
		hud.size = Vector2(room, 0.0)


## Lay out what is written along the bottom: the settings lines in the
## corner, a match's life bar and the lesson over them. Returns the height
## taken up. Everything else that stands at the bottom stands on this
## (`_lay_out_over`, minimap.gd): each says how high it reaches and the
## next is put clear of it, so that nothing lies over anything whatever
## is shown together.
func _lay_out_bottom() -> float:
	# All the way across: a replay's time bar along the very bottom, or
	# the player's name on a split screen (split.gd).
	var across: float = replay.bar_height() if replay else (0.0 if hud_info.visible else bottom_room)
	if versus and player > 0 and versus.huds.size() >= player:
		# The player's life, in a match with rays: over the name, or over
		# the settings lines when those are shown in its place.
		var lines := hud_info.size.y + 14.0 if hud_info.visible else 0.0
		var life: float = versus.huds[player - 1].stand_on(across + lines)
		across += life
		_bottom_across = across
		return across + lines
	_bottom_across = across
	var below := across + (hud_info.size.y + 14.0 if hud_info.visible else 0.0)
	if lesson:
		var taken: float = lesson.place_above(below + 12.0 * Settings.text_scale())
		below = maxf(below, taken)
	return below


## What stands over the bottom and under the top is put clear of what is
## there: the flight display between the race readout (with a match's
## standing) and what is written along the bottom; the sticks over the
## display's bottom row; the radio's line under whatever the top has where
## it stands. (The minimap sees to itself after this: minimap.gd.)
func _lay_out_over() -> void:
	osd.bottom = _bottom
	osd.top = _race_rect().end.y
	osd.top_right = versus.huds[player - 1].taken_above() if versus and player > 0 and versus.huds.size() >= player else 0.0
	# The sticks stand as low as they can: together in the middle, over
	# what the display has there, or one to either side of that where
	# there is the room and it is lower.
	var wide := get_viewport().get_visible_rect().size.x
	var side: float = sticks_view.side()
	var edge := 0.07 * side
	var together := maxf(_bottom, osd.taken_below(0.5 * wide - 1.175 * side - edge, 0.5 * wide + 1.175 * side + edge))
	var between: float = osd.middle() + 2.0 * (edge + 0.1 * side)
	var parted := maxf(_bottom, maxf(osd.taken_below(0.5 * (wide - between) - side - edge, 0.5 * (wide - between) + edge),
			osd.taken_below(0.5 * (wide + between) - edge, 0.5 * (wide + between) + side + edge)))
	var parts := parted < together and 0.5 * (wide - between) - side - edge > 14.0
	sticks_view.apart = between if parts else 0.0
	sticks_view.lift = parted if parts else together
	# (Parted, they have left the middle to the display.)
	osd.held = Rect2() if parts else sticks_view.taken()
	if player == 0 and Radio.shown():
		# (On a split screen the line is over both halves: split.gd.)
		var span: Vector2 = Radio.span()
		Radio.keep_under(taken_above(span.x, span.y))
		osd.passing = Radio.reach() if span.x < 0.5 * wide + 40.0 else 0.0
	elif player == 0:
		osd.passing = 0.0


## Where the race readout's words are on the screen; nothing while it is
## not shown.
func _race_rect() -> Rect2:
	if not hud_race.visible or hud_race.text == "":
		return Rect2()
	var words := hud_race.get_combined_minimum_size()
	return Rect2(hud_race.position.x + 0.5 * (hud_race.size.x - words.x), hud_race.position.y, words.x, words.y)


## How far down from the top of the screen something is written between
## `from` and `to` px across it: the readouts, the flight display, a
## match's standing.
func taken_above(from: float, to: float) -> float:
	var most: float = osd.taken_above(from, to)
	var written: Array = [_race_rect(), Rect2(hud.position, Vector2(hud.size.x, hud.get_combined_minimum_size().y)) if hud.visible else Rect2()]
	if versus and player > 0 and versus.huds.size() >= player:
		for part: Array in versus.huds[player - 1].taken():
			written.append(part[1])
	for rect: Rect2 in written:
		if rect.has_area() and to > rect.position.x and from < rect.end.x and rect.position.y < 0.5 * get_viewport().get_visible_rect().size.y:
			most = maxf(most, rect.end.y)
	return most


## How much of the bottom of the screen is taken up between `from` and
## `to` px across it, the flight display apart (`osd.taken_below`): what
## lies all the way across, and the settings lines and a lesson where they
## reach.
func taken_below(from: float, to: float) -> float:
	var reaching: Array[Control] = [hud_info]
	if lesson and lesson.get("_panel") != null:
		reaching.append(lesson.get("_panel"))
	for part in reaching:
		if part.visible and to > part.position.x and from < part.position.x + part.size.x:
			return _bottom
	return _bottom_across


## Everything written over the flight for good, each a name and its
## rectangle on the screen: for a test that nothing lies over anything
## (tests/layout_test.gd; the flight display notes what it draws while its
## `noting` is on).
func taken() -> Array:
	var all := []
	if hud.visible:
		all.append(["flight readout", Rect2(hud.position, Vector2(hud.size.x, hud.get_combined_minimum_size().y))])
	if _race_rect().has_area():
		all.append(["race readout", _race_rect()])
	if hud_info.visible:
		all.append(["settings lines", hud_info.get_rect()])
	for box: Rect2 in sticks_view.taken_each():
		all.append(["sticks", box])
	if minimap.visible:
		all.append(["minimap", minimap.get_rect()])
	if lesson and lesson.get("_panel") != null and lesson.get("_panel").visible:
		all.append(["lesson", lesson.get("_panel").get_rect()])
	if replay and player == 0:
		var screen := get_viewport().get_visible_rect().size
		all.append(["time bar", Rect2(0.0, screen.y - replay.bar_height(), screen.x, replay.bar_height())])
	if versus and player > 0 and versus.huds.size() >= player:
		all.append_array(versus.huds[player - 1].taken())
	all.append_array(osd.taken())
	return all


## Remember one of the screen's settings (`HUD_FILE`), keeping the others.
func _save_hud(key: String, value: Variant) -> void:
	var saved := ConfigFile.new()
	saved.load(HUD_FILE)
	saved.set_value("hud", key, value)
	saved.save(HUD_FILE)


func _readout(layer: CanvasLayer, corner: Control.LayoutPreset, align: HorizontalAlignment) -> Label:
	var label := Label.new()
	label.horizontal_alignment = align
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 6)
	layer.add_child(label)
	label.set_anchors_and_offsets_preset(corner, Control.PRESET_MODE_MINSIZE, 14)
	label.grow_horizontal = Control.GROW_DIRECTION_BOTH if align == HORIZONTAL_ALIGNMENT_CENTER else Control.GROW_DIRECTION_END
	label.grow_vertical = Control.GROW_DIRECTION_BEGIN if corner == Control.PRESET_BOTTOM_LEFT else Control.GROW_DIRECTION_END
	return label


## How long the craft has flown since the last frame, s, by the sim's own
## clock: what a lap is timed by. The frames' own lengths are not it (a
## frame drawn late is longer than the flight it shows, and they add up).
## Nothing while paused, nor over a reset or a change of flight controller,
## where the sim's clock starts again.
func _flown_since_last_frame(was_reset: bool) -> float:
	var now: float = drone.get_sim_time()
	var since := now - _sim_time_seen
	_sim_time_seen = now
	if was_reset or drone.is_paused() or since < 0.0 or since > MAX_FLOWN:
		return 0.0
	return since


## Put the quad at spawn point `which` and forget the lap in progress.
func _go_to_spawn(which: int) -> void:
	current_spawn = which
	key_throttle = 0.0
	if not spawns.is_empty():
		var at := _start_at(which)
		drone.respawn_at(at.origin, at.basis.get_euler().y)
	else:
		drone.reset()
	_restart_race()


## The lap in progress is forgotten. Not in a match (versus.gd), which
## counts the laps of both players and restarts them together.
func _restart_race() -> void:
	if race and versus == null:
		race.restart()


## Where the craft starts from spawn point `which`.
func _start_at(which: int) -> Transform3D:
	return _beside[which] if which < _beside.size() else spawns[which].global_transform.orthonormalized()


## A place `apart` metres to the side of each spawn point where the ground is
## near level with it and nothing stands: the right, else the left, else
## twice as far; the spawn point itself where there is no such room (two
## craft go through each other). Before the drone enters the tree.
func _places_beside(apart: float) -> Array[Transform3D]:
	const LOOK_FROM := 1.0
	var places: Array[Transform3D] = []
	for node in spawns:
		var at := node.global_transform.orthonormalized()
		var stands: float = drone.drop_below(at.origin + Vector3.UP * LOOK_FROM, 6.0)
		for side: float in [apart, -apart, 2.0 * apart, -2.0 * apart]:
			var p := at.origin + at.basis.x * side
			var there: float = drone.drop_below(p + Vector3.UP * LOOK_FROM, 6.0)
			if stands < 0.0 or there < 0.0 or absf(there - stands) > 0.4:
				continue
			p.y += stands - there
			if drone.space_is_free(p + Vector3.UP * 0.25 * apart, 0.2 * apart):
				at.origin = p
				break
		places.append(at)
	return places


func _set_view(which: int) -> void:
	view = which
	if view == VIEW_ON_BOARD:
		camera.make_current()
	else:
		chase_heading = _heading()
		outside.make_current()
	# (On a split screen the other player sees it: its own camera leaves it out.)
	model.set_shadow_only(view == VIEW_ON_BOARD and player == 0)
	_apply_lens()


## Which way the quad points over the ground (radians about +Y), or the
## last answer while it points straight up or down.
func _heading() -> float:
	var forward := -drone.global_basis.z
	if Vector2(forward.x, forward.z).length() < 0.2:
		return chase_heading
	return atan2(-forward.x, -forward.z)


func _update_outside(delta: float) -> void:
	if view == VIEW_ON_BOARD:
		return
	var target := drone.global_position
	if view == VIEW_CHASE:
		# Swing round behind the quad without copying its every twitch.
		chase_heading = lerp_angle(chase_heading, _heading(), 1.0 - exp(-CHASE_SWING * delta))
		var offset := Basis(Vector3.UP, chase_heading + chase_yaw) * Basis(Vector3.RIGHT, -chase_pitch) * Vector3(0.0, 0.0, chase_distance)
		outside.fov = OUTSIDE_FOV_DEG
		outside.global_position = target + offset
	else:
		# The pilot's eyes at the spawn point, zooming in to keep the quad in sight.
		var stand := Vector3.ZERO if spawns.is_empty() else spawns[current_spawn].global_position
		outside.global_position = stand + Vector3(0.0, GROUND_EYE_HEIGHT, 0.0)
		var distance := outside.global_position.distance_to(target)
		outside.fov = clampf(rad_to_deg(2.0 * atan(1.2 / maxf(distance, 0.1))), 6.0, OUTSIDE_FOV_DEG)
	if not outside.global_position.is_equal_approx(target):
		var up := Vector3.UP if absf((target - outside.global_position).normalized().y) < 0.999 else Vector3.FORWARD
		outside.look_at(target, up)


func _unhandled_input(event: InputEvent) -> void:
	if _waiting_for_map:
		# (The map's loading screen is still over the view.)
		return
	if view == VIEW_CHASE:
		if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			chase_yaw -= event.relative.x * 0.008
			chase_pitch = clampf(chase_pitch + event.relative.y * 0.008, -1.4, 1.4)
		elif event is InputEventMouseButton and event.pressed:
			if event.button_index == MOUSE_BUTTON_WHEEL_UP:
				chase_distance = maxf(chase_distance / 1.15, CHASE_DISTANCE_MIN)
			elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				chase_distance = minf(chase_distance * 1.15, CHASE_DISTANCE_MAX)
	if event is InputEventKey and event.pressed and not event.echo and not leaving and event.unicode in [39, 34, 92]:
		# ' " and \, wherever the keyboard has them: the minimap's size, its
		# scale, and north up or heading up. In a replay too.
		Radio.say(minimap.next_size() if event.unicode == 39 else (minimap.next_scale() if event.unicode == 34 else minimap.turn()))
		return
	# A replay has its own keys (held ones too), and lets the flight's by
	# only where they still mean something.
	if replay and event is InputEventKey and event.pressed and replay.key(event, self):
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if (event.unicode == 40 or event.unicode == 41) and not leaving:
			# ( and ): the text over the flight smaller and larger.
			var scale := Settings.change_text_scale(1 if event.unicode == 41 else -1)
			var shown := help_layer != null and help_layer.visible
			if shown:
				_show_help(false)
			_apply_text_scale()
			if shown:
				_show_help(true)
			Radio.say("text size %d %%  ( and ) )" % roundi(scale * 100.0))
			return
		if event.unicode == 63 or event.keycode == KEY_QUESTION:
			# A question mark, wherever the keyboard has it.
			if leaving:
				_ask_to_leave(false)
			else:
				_show_help(help_layer == null or not help_layer.visible)
			return
		if event.unicode == 47 or (event.keycode == KEY_SLASH and not event.shift_pressed and event.unicode == 0):
			if not leaving:
				_next_flight_mode()
			return
		if leaving:
			# Only two answers: Q leaves, Escape (or the help's own keys)
			# goes back to the flight.
			if event.keycode == KEY_Q:
				if Settings.from_menu:
					get_tree().change_scene_to_file("res://menu.tscn")
				else:
					get_tree().quit()
			elif event.keycode in [KEY_ESCAPE, KEY_F1]:
				_ask_to_leave(false)
			return
		if help_layer and help_layer.visible and event.keycode in [KEY_U, KEY_I, KEY_O, KEY_Y]:
			# The readouts are off while the help is up.
			return
		match event.keycode:
			KEY_SPACE:
				drone.toggle_arm()
			KEY_T:
				drone.launch()
			KEY_C:
				_toggle_throttle_hold()
			KEY_R:
				key_throttle = 0.0
				drone.reset()
				director.reset()
				_restart_race()
			KEY_N:
				if lesson:
					lesson.skip()
			KEY_BACKSPACE:
				if lesson:
					key_throttle = 0.0
					drone.reset()
					if race:
						race.restart()
					lesson.again()
			KEY_ENTER, KEY_KP_ENTER:
				if race:
					_go_to_spawn(race.start_spawn(spawns))
					director.reset()
			KEY_X:
				drone.set_noclip(not drone.is_noclip())
				Radio.say("noclip on: nothing is solid" if drone.is_noclip() else "noclip off")
			KEY_Z:
				if drone.is_plane() or drone.is_heli():
					Radio.say("turtle mode is for multirotors")
				else:
					drone.set_turtle(not drone.is_turtle())
					Radio.say("turtle mode on: arm, then push the stick towards the side to lift" if drone.is_turtle() else "turtle mode off")
			KEY_U:
				_show_flight(not flight_shown)
			KEY_Y:
				osd.mode = (osd.mode + 1) % osd.NAMES.size()
				_show_flight(flight_shown)
				Radio.say("flight display: " + osd.NAMES[osd.mode])
				_save_hud("style", osd.mode)
			KEY_I:
				hud_race.visible = not hud_race.visible
				if race:
					race.set_marker_visible(hud_race.visible)
			KEY_O:
				hud_info.visible = not hud_info.visible
			KEY_F4, KEY_SEMICOLON:
				sticks_view.visible = not sticks_view.visible
				_save_hud("sticks", sticks_view.visible)
			KEY_F2:
				if player > 0:
					Radio.say("two players both fly the built-in controller")
					return
				var next := (current_fc + 1) % FC_COUNT
				# Past a flight controller that is not plugged in.
				if next == FC_BETAFLIGHT_HITL and not Settings.controller_available("betaflight-hitl"):
					next = (next + 1) % FC_COUNT
				_use_fc(next)
			KEY_F3:
				racing_line.toggle()
			KEY_PERIOD:
				# Shifted, > is the next song (radio.gd).
				if not event.shift_pressed:
					_mark_moment()
			KEY_F11:
				_watch_flight()
			KEY_F6:
				_toggle_link_realism()
			KEY_F7:
				_toggle_gps()
			KEY_F8:
				_toggle_director()
			KEY_TAB:
				if tow and tow.two:
					# (Never reached on a split screen, where Tab is the screen's.)
					pass
				elif tow:
					drone.switch_craft()
					Radio.say("over to the %s" % ("glider" if tow.active == "tug" else "tug"))
			KEY_F5:
				if tow:
					release_tow()
			KEY_F10:
				if tow and tow.two:
					# (Both readouts say whose craft flies itself.)
					tow.toggle_autonomous(self)
				elif tow:
					var itself: bool = tow.toggle_autonomous()
					Radio.say("the %s flies itself: you watch" % tow.active if itself else "the %s is yours" % tow.active)
			KEY_F9:
				_set_quality(Quality.next(Quality.level))
				Radio.say("picture quality: " + Quality.level)
			KEY_J:
				_tilt_camera(-CAMERA_TILT_STEP_DEG)
			KEY_K:
				_tilt_camera(CAMERA_TILT_STEP_DEG)
			KEY_H:
				camera.fov = clampf(camera.fov - CAMERA_FOV_STEP_DEG, CAMERA_FOV_MIN_DEG, CAMERA_FOV_MAX_DEG)
			KEY_L:
				camera.fov = clampf(camera.fov + CAMERA_FOV_STEP_DEG, CAMERA_FOV_MIN_DEG, CAMERA_FOV_MAX_DEG)
			KEY_F:
				_set_fisheye(not fisheye)
			KEY_B:
				camera_look = not camera_look
				_apply_lens()
			KEY_G:
				_set_gimbal(not gimbal)
			KEY_E:
				_set_rich_light(not rich_light)
			KEY_V:
				_set_view((view + 1) % VIEW_COUNT)
			KEY_P:
				drone.set_paused(not drone.is_paused())
			KEY_M:
				# Plain M is the radio's, see radio.gd.
				if event.shift_pressed:
					muted = not muted
					_apply_prop_volume(Radio.prop_volume)
					Radio.say("Prop sound off" if muted else "Prop sound on")
			KEY_MINUS:
				Radio.change_prop_volume(-Radio.VOLUME_STEP)
			KEY_EQUAL:
				Radio.change_prop_volume(Radio.VOLUME_STEP)
			KEY_F1:
				_show_help(help_layer == null or not help_layer.visible)
			KEY_ESCAPE:
				if help_layer and help_layer.visible:
					_show_help(false)
				else:
					_ask_to_leave(true)
			_:
				var number: int = event.keycode - KEY_1
				if number >= 0 and number < spawns.size() and spawns.size() > 1:
					_go_to_spawn(number)


## The flight mode as the readout names it: nothing for acro; on PX4's
## autonomy setup PX4's own name for it, always.
func _mode_label() -> String:
	var mode := drone.get_flight_mode()
	if current_fc == FC_PX4_SITL and px4_setup == "autonomy":
		return PX4_AUTONOMY_MODES[mode][0]
	return FLIGHT_MODES[mode][0] if mode != 0 else ""


## Whether the craft has the flight mode `mode` (`FLIGHT_MODES`). A plane
## has angle and horizon on the built-in controller, which levels every one
## of them (45 degrees of bank at full stick); on a firmware it is flown by
## hand in acro or watched, as the firmwares' planes are set up here
## (ArduPlane's mode switch is acro in every position).
func plane_levels(mode: int) -> bool:
	return mode < 2 or not drone.is_plane() or current_fc == FC_BUILTIN


## The '/' key: acro, view only, angle, horizon, and round again.
func _next_flight_mode() -> void:
	if lesson:
		Radio.say("the flying school sets its own help: no flight modes here")
		return
	var mode: int = (drone.get_flight_mode() + 1) % FLIGHT_MODES.size()
	if not plane_levels(mode):
		mode = 0
	drone.set_flight_mode(mode)
	var said: String = FLIGHT_MODES[mode][1]
	if mode == 1 and drone.is_plane() and current_fc == FC_BUILTIN:
		said = "view only: your sticks are not passed on, the plane flies on level. The arm switch still disarms"
	if current_fc == FC_PX4_SITL and px4_setup == "autonomy":
		said = PX4_AUTONOMY_MODES[mode][1]
	elif mode == 1 and current_fc in [FC_ARDUPILOT_SITL, FC_PX4_SITL]:
		said = "view only: your sticks are not passed on; the firmware holds its place until a ground station tells it otherwise. The arm switch still disarms"
	elif mode == 3 and current_fc in [FC_ARDUPILOT_SITL, FC_PX4_SITL]:
		said = "horizon: this firmware has none, it flies its angle mode"
	Radio.say(said)


func _shoot_and_quit(file: String, after: float) -> void:
	await get_tree().create_timer(after).timeout
	await RenderingServer.frame_post_draw
	var picture := get_viewport().get_texture().get_image()
	var saved := picture.save_png(file)
	print("shot %s: %s, %d fps" % [file, error_string(saved), Engine.get_frames_per_second()])
	get_tree().quit()


## The helicopter's throttle hold: the motor stopped with the craft armed
## and its controls working, to practise autorotation. The built-in
## controller and ArduPilot take it; the others are not told.
func _toggle_throttle_hold() -> void:
	if not drone.is_heli():
		Radio.say("throttle hold is for the helicopter")
		return
	drone.toggle_throttle_hold()
	var on: bool = drone.get_throttle_hold()
	if not on:
		Radio.say("throttle hold off: the governor spools the rotor back up")
	elif current_fc in [FC_BUILTIN, FC_ARDUPILOT_SITL]:
		Radio.say("throttle hold on: motor stopped; lower the collective, flare at the bottom")
	else:
		Radio.say("throttle hold on, but only the built-in controller and ArduPilot heed it")


func _apply_prop_volume(volume: float) -> void:
	drone.set_sound_volume(0.0 if muted else volume)


## What every key does, in the order of `HELP`: [heading, [[keys, what], ...]].
## Two columns: the sections before the empty entry on the left.
const HELP := [
	["Flying", [
		["Space", "arm / disarm (throttle below 10 %)"],
		["R", "reset to the spawn point"],
		["1 - 9", "jump to a spawn point"],
		["T", "catapult a plane into the air (the glider: up a line)"],
		["C", "helicopter: throttle hold, the motor stopped but still armed (autorotation)"],
		["F2", "next flight controller"],
		["F3", "racing line: the fastest line round the course for this drone"],
		[".", "mark this moment in the flight log (every flight from the start screen is written down, as a CSV file in the flights folder; a marked log is never deleted)"],
		["F11", "replay: watch this flight so far again (Esc comes back to it, paused; a tow and two players with both craft); every flight is in Recordings on the start screen"],
		["F6", "radio link realism: the video link fades with distance and walls, or is ideal"],
		["F7", "GPS realism: the realistic receiver (wanders, lost under cover) or the ideal one"],
		["F8", "flight director on the glass cockpit display: bank, pitch and speed to fly"],
		["P", "pause"],
		["/", "next flight mode: acro, view only (sticks not passed on), angle, horizon"],
		["Z", "turtle mode: armed, the stick turns that side's motors backwards to flip off its back"],
		["Boxer radio", "SE arm, SB acro / angle / horizon, SA turtle, SF reset, SC readout none / digital / glass, SD camera realistic / standard, S1 camera angle, S2 field of view (start screen: Radio switches)"],
		["X", "noclip: fly through everything"],
		["N / Backspace", "flying school: skip the step / start the lesson again"],
		["W / S", "keyboard: throttle up / down"],
		["A / D", "keyboard: yaw left / right"],
		["Arrows", "keyboard: pitch and roll; in the gimbal view (G), aim the camera"],
	]],
	["Race", [
		["Enter", "restart the race at its start"],
	]],
	["Tow flight", [
		["Tab", "go over to the other craft: its program flies the one you leave"],
		["F5", "release the tow line"],
		["F10", "let the craft you are with fly itself and watch / take it back"],
	]],
	["Screen", [
		["U", "flight readout"],
		["Y", "next style of flight readout: text, analog, digital, glass cockpit"],
		["I", "race readout and the pointer to the next gate"],
		["O", "settings and system lines"],
		["F4 or ;", "the sticks on screen (with hardware in the loop, as the flight controller's receiver has them)"],
		["'", "minimap in the corner: off, small, large (off unless asked for; on in a replay)"],
		["\"", "minimap scale: 100 m, 250 m, 500 m, 1 km across, the whole map"],
		["\\", "minimap north up / heading up"],
		["F1 or ?", "this help"],
		["( / )", "text smaller / larger (here and on the start screen; not the flight display)"],
		["Esc", "close this help; else pause and ask before leaving (Q confirms)"],
	]],
	[],
	["Camera", [
		["V", "next view: on board, chase, from the ground"],
		["J / K", "tilt the camera down / up"],
		["H / L", "narrow / widen the field of view"],
		["F", "fisheye lens"],
		["B", "the look of a small camera"],
		["G", "gimbal view: the camera keeps level; the arrows aim it"],
		["E", "richer light (costs frame rate)"],
		["F9", "next picture quality: high, medium, low, MacBook Air"],
		["Mouse", "chase view: drag to look round, wheel for distance"],
	]],
	["Sound", [
		["- / =", "props quieter / louder"],
		["Shift+M", "prop sound on / off"],
	]],
	["Radio", [
		["M", "music on / off"],
		["N", "next station"],
		["< / >", "previous / next song"],
		["[ / ]", "music quieter / louder"],
	]],
]

var help_layer: CanvasLayer
## What was on screen when the help came up: flight, race, settings readouts.
var _shown_before := [true, true, true]


## Put the list of keys up, alone on a darkened screen, or take it down and
## bring back what was showing. The flight goes on underneath.
## Escape does not leave at once: the flight is paused and the keys are
## shown with "confirm exit (Q)" over them. Q leaves; Escape again carries
## on from where it was.
var leaving := false
var _paused_before := false
var _leave_note: PanelContainer


func _ask_to_leave(on: bool) -> void:
	if on == leaving:
		return
	leaving = on
	if on:
		_paused_before = drone.is_paused()
		drone.set_paused(true)
	elif not _paused_before:
		drone.set_paused(false)
	_show_help(on)
	if _leave_note == null:
		_leave_note = PanelContainer.new()
		var box := StyleBoxFlat.new()
		box.bg_color = Color(0.45, 0.07, 0.05, 0.96)
		box.border_color = Color(1.0, 0.85, 0.8)
		box.set_border_width_all(2)
		box.set_corner_radius_all(10)
		box.set_content_margin_all(26 * Settings.text_scale())
		_leave_note.add_theme_stylebox_override("panel", box)
		var text := Label.new()
		text.text = "CONFIRM EXIT (Q)\nEsc: back to the flight"
		text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		text.add_theme_font_size_override("font_size", roundi(34 * Settings.text_scale()))
		_leave_note.add_child(text)
		help_layer.add_child(_leave_note)
		_leave_note.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		_leave_note.grow_horizontal = Control.GROW_DIRECTION_BOTH
		_leave_note.grow_vertical = Control.GROW_DIRECTION_BOTH
	_leave_note.visible = on


## The help is made again the next time it is shown: a replay has begun or
## ended, and the keys are other ones.
func forget_help() -> void:
	if help_layer:
		_show_help(false)
		help_layer.queue_free()
		help_layer = null
		_leave_note = null


## F11: this flight so far shown again from its log, the flight standing
## still meanwhile (replay.gd). A tow and two players on a split screen are
## shown from their log of both craft: on a split screen over both halves,
## each on its own craft.
func _watch_flight() -> void:
	var log: String = pair_log.path() if pair_log else drone.get_flight_log_path()
	var why := ""
	if lesson:
		why = "no replay during a lesson: the flight is in Recordings on the start screen afterwards"
	elif log == "":
		why = "nothing to replay: only flights from the start screen are written down"
	else:
		if pair_log:
			pair_log.flush()
		else:
			drone.flush_flight_log()
		if not FileAccess.file_exists(log):
			why = "nothing to replay yet: a flight is written down from its first arming"
	if why != "":
		Radio.say(why)
		return
	replay = preload("res://replay.gd").new()
	add_child(replay)
	replay.start(self, log, -10.0, "flight")


func _show_help(on: bool) -> void:
	if help_layer == null:
		var k := Settings.text_scale()
		help_layer = CanvasLayer.new()
		help_layer.layer = 30
		help_layer.visible = false
		add_child(help_layer)
		var shade := ColorRect.new()
		shade.color = Color(0.02, 0.03, 0.05, 0.82)
		shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		help_layer.add_child(shade)
		var centre := CenterContainer.new()
		centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
		help_layer.add_child(centre)
		var columns := HBoxContainer.new()
		columns.add_theme_constant_override("separation", roundi(70 * k))
		centre.add_child(columns)
		var column := VBoxContainer.new()
		column.add_theme_constant_override("separation", 6)
		columns.add_child(column)
		for section: Array in (replay.HELP if replay else HELP):
			if section.is_empty():
				column = VBoxContainer.new()
				column.add_theme_constant_override("separation", 6)
				columns.add_child(column)
				continue
			var heading := Label.new()
			heading.text = section[0]
			heading.modulate = Color(0.62, 0.78, 1.0)
			heading.add_theme_font_size_override("font_size", roundi(22 * k))
			column.add_child(heading)
			var grid := GridContainer.new()
			grid.columns = 2
			grid.add_theme_constant_override("h_separation", roundi(24 * k))
			grid.add_theme_constant_override("v_separation", 3)
			column.add_child(grid)
			for line: Array in section[1]:
				var keys := Label.new()
				keys.text = line[0]
				keys.custom_minimum_size.x = 110 * k
				keys.modulate = Color(1.0, 0.86, 0.45)
				keys.add_theme_font_size_override("font_size", roundi(19 * k))
				grid.add_child(keys)
				var what := Label.new()
				what.text = line[1]
				what.add_theme_font_size_override("font_size", roundi(19 * k))
				grid.add_child(what)
			var gap := Control.new()
			gap.custom_minimum_size.y = 14 * k
			column.add_child(gap)
	if on == help_layer.visible:
		return
	help_layer.visible = on
	if on:
		_shown_before = [flight_shown, hud_race.visible, hud_info.visible, sticks_view.visible]
		_show_flight(false)
		hud_race.visible = false
		hud_info.visible = false
		sticks_view.visible = false
	else:
		_show_flight(_shown_before[0])
		hud_race.visible = _shown_before[1]
		hud_info.visible = _shown_before[2]
		sticks_view.visible = _shown_before[3]
	if race:
		race.set_marker_visible(hud_race.visible)
	Radio.set_hidden(on)


## The fisheye lens: the world is drawn by a second camera into its own
## viewport, and a full-screen shader bends that picture onto the screen.
func _set_fisheye(on: bool) -> void:
	fisheye = on
	_apply_lens()


## The fisheye's view smoothed and detailed as the flight's own.
func _match_fisheye() -> void:
	if fisheye_view == null:
		return
	for what: String in ["msaa_3d", "screen_space_aa", "use_taa", "scaling_3d_mode", "scaling_3d_scale", "mesh_lod_threshold",
			"anisotropic_filtering_level"]:
		fisheye_view.set(what, get_viewport().get(what))


## Quality level `key` (quality.gd) from now on.
func _set_quality(key: String) -> void:
	Quality.apply(self, key, OS.get_cmdline_user_args())
	_match_fisheye()


## The fisheye lens belongs to the on-board camera: outside views are flat.
func _lens_on() -> bool:
	return fisheye and view == VIEW_ON_BOARD


func _apply_lens() -> void:
	_apply_camera_look()
	var on := _lens_on()
	if on and fisheye_view == null:
		var root := get_viewport()
		fisheye_view = SubViewport.new()
		_match_fisheye()
		fisheye_view.use_debanding = root.use_debanding
		fisheye_view.positional_shadow_atlas_size = root.positional_shadow_atlas_size
		add_child(fisheye_view)
		fisheye_camera = Camera3D.new()
		fisheye_camera.attributes = camera.attributes
		fisheye_camera.cull_mask = camera.cull_mask
		fisheye_view.add_child(fisheye_camera)
		fisheye_camera.make_current()
		# Moves the second camera with the first the moment the drone moves.
		var follow := RemoteTransform3D.new()
		camera.add_child(follow)
		follow.remote_path = follow.get_path_to(fisheye_camera)
		fisheye_lens = ShaderMaterial.new()
		fisheye_lens.shader = preload("res://fisheye.gdshader")
		fisheye_lens.set_shader_parameter("source", fisheye_view.get_texture())
		fisheye_lens.set_shader_parameter("oversample", FISHEYE_OVERSAMPLE)
		var screen := ColorRect.new()
		screen.material = fisheye_lens
		screen.set_anchors_preset(Control.PRESET_FULL_RECT)
		screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
		fisheye_layer = CanvasLayer.new()
		# Under the camera look, which works on the finished picture.
		fisheye_layer.layer = -1
		fisheye_layer.add_child(screen)
		add_child(fisheye_layer)
	if fisheye_view:
		fisheye_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
		fisheye_layer.visible = on
	# The screen shows the bent picture: don't draw the world twice. Set
	# whether or not this flight has had the lens on: the window outlives the
	# flight, and one that ended with the lens on left the next with a window
	# that drew no world at all, grey until the lens was switched.
	get_viewport().disable_3d = on
	_update_fisheye()


## Light that bounces between surfaces (shaded streets pick up colour from
## sunlit walls) and haze the sun shines through. Works on any map that has
## a WorldEnvironment named "Environment"; costs a good part of the frame
## rate, so it is off until asked for.
func _set_rich_light(on: bool) -> void:
	rich_light = on
	var holder := find_child("Environment", true, false) as WorldEnvironment
	if holder == null or holder.environment == null:
		rich_light = false
		return
	var env := holder.environment
	# Bounced light is worked out from a map's own meshes and materials. A
	# map whose environment says it has none fit for that (converted scenery: shade goes
	# black) keeps the sky's light and gets light bounced between what is on
	# screen instead.
	var bounce: bool = holder.get_meta("bounced_light", true)
	env.sdfgi_enabled = on and bounce
	env.ssil_enabled = on and not bounce
	env.ssil_radius = 8.0
	env.ssil_intensity = 1.2
	env.sdfgi_cascades = 6
	env.sdfgi_min_cell_size = 0.8
	env.sdfgi_use_occlusion = true
	env.sdfgi_y_scale = Environment.SDFGI_Y_SCALE_75_PERCENT
	env.sdfgi_energy = 1.0
	# A map with fog of its own (the citadel by night) keeps it.
	if holder.get_meta("own_fog", false):
		return
	env.volumetric_fog_enabled = on
	env.volumetric_fog_density = 0.0015
	env.volumetric_fog_albedo = Color(0.9, 0.93, 1.0)
	env.volumetric_fog_length = 400.0
	env.volumetric_fog_anisotropy = 0.6
	env.volumetric_fog_sky_affect = 0.0
	var sun := find_child("Sun", true, false) as DirectionalLight3D
	if sun:
		sun.light_volumetric_fog_energy = 1.0 if on else 0.0


func _apply_camera_look() -> void:
	var on := camera_look and view == VIEW_ON_BOARD
	if on and look_layer == null:
		look_exposure.auto_exposure_enabled = true
		look_exposure.auto_exposure_scale = 0.35
		look_exposure.auto_exposure_speed = 1.2
		look_exposure.auto_exposure_min_sensitivity = 40.0
		look_exposure.auto_exposure_max_sensitivity = 500.0
		look_material = ShaderMaterial.new()
		look_material.shader = preload("res://camera_look.gdshader")
		var screen := ColorRect.new()
		screen.material = look_material
		screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
		look_layer = CanvasLayer.new()
		look_layer.layer = 0
		look_layer.add_child(screen)
		add_child(look_layer)
	if look_layer:
		look_layer.visible = on
	# A map may set its own camera attributes through its environment; ours
	# take over only while the look is on.
	camera.attributes = look_exposure if on else null
	if fisheye_camera:
		fisheye_camera.attributes = camera.attributes
	_camera_was = camera.global_basis


## Cloud shadows drift with the wind, and a little even in a calm.
func _update_clouds(delta: float) -> void:
	if cloud_shade <= 0.0 or drone.is_paused():
		return
	var air := drone.get_wind()
	var drift := Vector2(air.x, air.z) * 1.5 + Vector2(4.0, 2.5)
	# The shader moves its pattern against this; 5000 m is one repeat of it.
	cloud_drift -= drift * delta / 5000.0
	cloud_drift = Vector2(fposmod(cloud_drift.x, 1.0), fposmod(cloud_drift.y, 1.0))
	RenderingServer.global_shader_parameter_set("cloud_drift", cloud_drift)


## Tell the camera look how fast the camera is turning and moving.
func _update_camera_look(delta: float) -> void:
	if look_layer == null or not look_layer.visible or delta <= 0.0:
		return
	# The turn since the last frame, seen from the camera itself.
	var now := camera.global_basis.orthonormalized()
	var turn := (_camera_was.inverse() * now).get_rotation_quaternion()
	_camera_was = now
	var angle := turn.get_angle()
	var turning := Vector3.ZERO
	if angle > 1e-6 and not drone.is_paused():
		turning = turn.get_axis() * angle / delta
	var window := get_viewport().get_visible_rect().size
	look_material.set_shader_parameter("turning", turning)
	var moving := Vector3.ZERO if drone.is_paused() else drone.get_velocity()
	look_material.set_shader_parameter("moving", now.inverse() * moving)
	look_material.set_shader_parameter("down", now.inverse() * Vector3.DOWN)
	look_material.set_shader_parameter("height", drone.get_height())
	# The fisheye lens enlarges the middle: the same turn smears it further.
	look_material.set_shader_parameter("half_tan", tan(deg_to_rad(camera.fov) * 0.5) * (0.55 if fisheye else 1.0))
	look_material.set_shader_parameter("aspect", window.x / window.y)


## Keep the fisheye camera and lens in step with the camera and the window.
func _update_fisheye() -> void:
	if not _lens_on():
		return
	var window := get_viewport().get_visible_rect().size
	var size := Vector2i(window * FISHEYE_OVERSAMPLE)
	if fisheye_view.size != size:
		fisheye_view.size = size
	fisheye_camera.fov = camera.fov
	fisheye_camera.near = camera.near
	fisheye_camera.far = camera.far
	fisheye_lens.set_shader_parameter("half_tan", tan(deg_to_rad(camera.fov) * 0.5))
	fisheye_lens.set_shader_parameter("aspect", window.x / window.y)
	fisheye_lens.set_shader_parameter("screen_height", window.y)


## The gimbal view on or off. Off, the camera is fixed to the craft again at
## the tilt it had.
func _set_gimbal(on: bool) -> void:
	if on == gimbal:
		return
	gimbal = on
	if on:
		fixed_tilt = camera.rotation_degrees.x
		gimbal_heading = _heading()
		Radio.say("gimbal view: the camera keeps level, the arrow keys aim it")
	else:
		camera.rotation_degrees = Vector3(fixed_tilt, 0.0, 0.0)
		Radio.say("fixed camera")


## Aim the gimbal by the arrow keys and hold the camera where it points:
## level, whatever the craft does, and turning with its heading.
func _update_gimbal(delta: float) -> void:
	if not gimbal:
		return
	if keys_aim and not leaving and not (help_layer and help_layer.visible):
		gimbal_pan = wrapf(gimbal_pan + GIMBAL_PAN_RATE * delta * (float(Input.is_key_pressed(KEY_RIGHT)) - float(Input.is_key_pressed(KEY_LEFT))), -180.0, 180.0)
		gimbal_tilt = clampf(gimbal_tilt + GIMBAL_TILT_RATE * delta * (float(Input.is_key_pressed(KEY_UP)) - float(Input.is_key_pressed(KEY_DOWN))), -90.0, 60.0)
	gimbal_heading = lerp_angle(gimbal_heading, _heading(), 1.0 - exp(-GIMBAL_FOLLOW * delta))
	camera.global_basis = Basis(Vector3.UP, gimbal_heading - deg_to_rad(gimbal_pan)) * Basis(Vector3.RIGHT, deg_to_rad(gimbal_tilt))


func _tilt_camera(by_deg: float) -> void:
	if gimbal:
		gimbal_tilt = clampf(gimbal_tilt + by_deg, -90.0, 60.0)
		return
	camera.rotation_degrees.x = clampf(camera.rotation_degrees.x + by_deg, 0.0, CAMERA_TILT_MAX_DEG)
	# With the radio's knob on the angle too, the keys move what the knob
	# turns about, and that is what is kept.
	var kept := camera.rotation_degrees.x
	if switches and switches.tilt_centre() >= 0.0:
		kept = switches.move_tilt_centre(by_deg)
	if own_tilt:
		Settings.camera_tilt = snappedf(kept, 0.5)
		Settings.keep("camera_tilt", Settings.camera_tilt)


## Show or hide the flight readout, in the style chosen with Y.
func _show_flight(on: bool) -> void:
	flight_shown = on
	hud.visible = on and osd.mode == 0
	osd.visible = on and osd.mode != 0


## F6: the video link as its budget has it (distance and walls fade it,
## the default) or ideal (full bitrate, nothing lost, however far).
func _toggle_link_realism() -> void:
	if video == null or not video.set_ideal(not video.is_ideal()):
		Radio.say("radio link realism: no video link this flight (turn it on at the start screen, or --video)")
		return
	if video.is_ideal():
		Radio.say("radio link realism off: the video link is ideal, full bitrate however far")
	else:
		Radio.say("radio link realism on: distance and walls fade the video link")


## Where this flight's log goes, without ".csv": the flights folder in
## the user's data (`FLIGHTS_DIR`), by date, map and drone.
func _flight_log_stem(map_file: String, airframe_name: String) -> String:
	var when := Time.get_datetime_string_from_system(false, true).replace(":", "-").replace(" ", "_")
	var name := "%s_%s_%s" % [when, map_file.get_file().get_basename(), airframe_name]
	if player > 0:
		name += "_player%d" % player
	return ProjectSettings.globalize_path(FLIGHTS_DIR).path_join(name.validate_filename())


## Full stop: mark this moment in the flight log. The first mark says where the
## log is.
func _mark_moment() -> void:
	var number: int = drone.mark_moment()
	if number == 0:
		Radio.say("not writing this flight down (only flights from the start screen are)")
	elif number == 1:
		Radio.say("mark 1, in " + (pair_log.path() if pair_log else drone.get_flight_log_path()))
	else:
		Radio.say("mark %d" % number)


## F7: the ideal GPS or the realistic one, without starting the flight or
## the firmware again (`Drone.set_gps`).
func _toggle_gps() -> void:
	var realistic := not drone.is_gps_realistic()
	drone.set_gps("realistic" if realistic else "ideal")
	var said := "GPS realistic: wanders a metre or two, lost under cover" if realistic else "GPS ideal: the true position"
	if current_fc not in [FC_ARDUPILOT_SITL, FC_PX4_SITL]:
		said += " (only PX4 and ArduPilot fly by it)"
	Radio.say(said)


## F8: the flight director on or off. It is drawn on the glass cockpit
## display only, so turning it on switches to that display (and shows it).
func _toggle_director() -> void:
	director_on = not director_on
	if not director_on:
		Radio.say("flight director off")
		return
	director.reset()
	var said := "flight director on"
	if osd.mode != 3:
		osd.mode = 3
		said += ", on the glass cockpit display (Y for the others)"
	_show_flight(true)
	Radio.say(said)


## The flight director's path and commands for this frame.
func _update_director(fc_status: Dictionary) -> void:
	director.kind = "plane" if drone.is_plane() else ("heli" if drone.is_heli() else "multirotor")
	director.hover_throttle = drone.get_hover_throttle()
	# The built-in controller's angle and horizon modes tilt no further
	# than 30 degrees; else what the thrust allows (and 35 for the heli).
	var tilt := rad_to_deg(acos(clampf(1.2 * drone.get_hover_thrust(), 0.05, 1.0)))
	if drone.is_heli():
		tilt = 35.0
	if current_fc == FC_BUILTIN and drone.get_flight_mode() in [1, 2, 3]:
		tilt = 30.0
	director.tilt_limit = clampf(tilt, 20.0, 75.0)
	var centres := PackedVector3Array()
	var axes := PackedVector3Array()
	var next := -1
	var gate_name := ""
	if race and not race.gates.is_empty():
		for piece: Node3D in race.gates:
			var opening: Array = piece.get_meta("course_opening")
			var basis := piece.global_transform.basis.orthonormalized()
			centres.append(piece.global_transform * (opening[0] as Vector3))
			axes.append(-basis.y if piece.get_meta("course_level", false) else basis.z)
		next = race.next
		var number := int(race.gates[next].get_meta("course_number"))
		gate_name = "START" if race.state == 0 else ("FINISH" if number == 0 else "GATE %d" % number)
	# (By the time flown, not the frame's length: the same commands whether
	# the sim runs on the clock or is stepped by hand, as a test does.)
	director.update(flown, drone.position, drone.get_velocity(),
			drone.global_transform.basis.orthonormalized(), racing_line.known_line(), centres, axes, next, gate_name,
			fc_status.get("waypoint"), int(fc_status.get("waypoint_seq", -1)))
	# The throttle stick is the motors' signal, which goes with the square
	# root of the thrust: the cue is the stick for the thrust wanted.
	if director.throttle >= 0.0:
		director.throttle = drone.get_throttle_for_thrust(director.thrust)


## Hand the drawn displays what they show.
func _update_osd(state: String, armed: bool) -> void:
	if not osd.visible:
		return
	var on_board := view == VIEW_ON_BOARD
	var eye := get_viewport().get_camera_3d()
	osd.attitude = drone.global_transform.basis.orthonormalized()
	osd.sight = camera.global_transform.basis.orthonormalized() if on_board else osd.attitude
	osd.bottom = _bottom
	osd.target_marked = hud_race.visible
	osd.lens = eye if on_board and not fisheye else null
	osd.fov = eye.fov if eye else CAMERA_FOV_DEG
	# As the flight controller has it, where it says.
	osd.armed = armed
	osd.state = state
	osd.paused = drone.is_paused()
	osd.flag = ("TURTLE" if drone.is_turtle() else "") + (" NOCLIP" if drone.is_noclip() else "")
	if gimbal:
		osd.flag = (osd.flag + " GIMBAL").strip_edges()
	osd.flag = (_mode_label() + " " + osd.flag).strip_edges()
	osd.throttle = drone.get_sticks().x
	osd.velocity = drone.get_velocity()
	osd.place = drone.position
	osd.above_ground = drone.get_height()
	var battery := drone.get_battery()
	osd.volts = battery.x
	osd.amps = battery.y
	osd.used_mah = battery.z
	osd.home = spawns[current_spawn].global_position if not spawns.is_empty() else Vector3.ZERO
	osd.wind = drone.get_wind()
	osd.controller = drone.get_flight_controller()
	osd.craft = drone.get_airframe()
	osd.has_target = race != null and not race.gates.is_empty()
	if osd.has_target:
		var piece: Node3D = race.gates[race.next]
		var opening: Array = piece.get_meta("course_opening")
		osd.target = piece.global_transform * (opening[0] as Vector3)
		var number := int(piece.get_meta("course_number"))
		osd.target_name = "START" if race.state == 0 else ("FINISH" if number == 0 else "GATE %d" % number)
	osd.director = director if director_on else null
	osd.video = video.link_info() if video else {}
	osd.advance(0.0 if drone.is_paused() else get_process_delta_time())


## Armed or not as the flight controller itself has it, beside the pilot's
## arm switch: a firmware may refuse to arm, or be armed by a ground
## station with the switch off. Empty when the controller does not say.
func _fc_arm_state(fc: Dictionary) -> String:
	var says: int = fc["armed"]
	if says < 0:
		return ""
	var who := String(drone.get_flight_controller()).get_slice(" ", 0)
	if who == "built-in":
		who = "the flight controller"
	var why: String = fc["message"]
	var state := ""
	if says == 1 and drone.is_armed():
		state = "ARMED"
	elif says == 1:
		state = "ARMED by %s (switch off)" % who
		if why != "":
			state += ": " + why
	elif drone.is_armed():
		# The switch is on and the firmware would not have it.
		state = "DISARMED (switch on), %s says: %s" % [who, why] if why != "" else "DISARMED (switch on): %s has not armed, cycle the switch" % who
	elif drone.is_arm_pending():
		state = "LOWER THROTTLE TO ARM"
	else:
		state = "DISARMED"
		if why != "":
			# Why it will not arm, or what disarmed it (a pause disarms a
			# flight controller in the loop).
			state += ": " + why
	if String(fc["mode"]) != "":
		state += "  |  %s %s" % [who, fc["mode"]]
	return state


## The numbers of the settings lines (`hud_info`) and when they are next read.
var _info_numbers := [0.0, "", 0.0, 0.0, 0]
var _info_due := 0


func _update_hud() -> void:
	var state := "DISARMED"
	var paused := "PAUSED (P)\n" if drone.is_paused() else ""
	var fc_status := drone.get_fc_status()
	var fc_state := _fc_arm_state(fc_status)
	if fc_state != "":
		state = fc_state
	elif drone.is_armed():
		state = "ARMED"
		# (A glider has no motor to show it.)
		var idle := not drone.is_glider()
		for m in drone.get_motor_commands():
			idle = idle and m == 0.0
		if idle:
			# Betaflight takes a few seconds after boot before it will arm.
			state = "ARM SWITCH ON, FLIGHT CONTROLLER NOT READY (cycle the switch)"
	elif drone.is_arm_pending():
		state = "LOWER THROTTLE TO ARM"
	else:
		# Armed from a ground station, not by our switch: the firmware's
		# own doing shows in its motors.
		for m in drone.get_motor_commands():
			if m > 0.0:
				state = "ARMED BY THE FIRMWARE"
	if drone.is_motors_cut():
		# A match holds the motors (versus.gd): the flight controller is
		# shown a disarmed craft, which is no fault of the arm switch.
		state = "LOCKED, ARMED" if drone.is_armed() else "LOCKED, DISARMED"
	if drone.is_turtle():
		state = "TURTLE MODE (Z): push the stick to a side" if drone.is_armed() else "TURTLE MODE (Z): arm to turn over"
	if drone.is_heli() and drone.get_throttle_hold():
		state += "  |  THROTTLE HOLD (C)"
	if drone.is_noclip():
		state += "  |  NOCLIP (X)"
	if not _mode_label().is_empty():
		state += "  |  %s (/)" % _mode_label()
	var device := drone.get_stick_device()
	if device.is_empty():
		device = "keyboard"
	var fc := drone.get_flight_controller()
	var age := drone.get_fc_answer_age_ms()
	if age.x > 0.0:
		# Hardware in the loop: how far the motors lag the sensors.
		fc += " (motors %.1f ms behind the sensors, at worst %.1f)" % [age.x, age.y]
	# From one step in a hundred it can be felt.
	elif drone.get_fc_missed_fraction() >= 0.01:
		fc += " (%d%% steps unanswered)" % roundi(drone.get_fc_missed_fraction() * 100.0)
	if not fc_error.is_empty():
		fc += "  [%s]" % fc_error
	if spawns.size() > 1:
		device += "  |  spawn %d of %d: %s (number keys)" % [current_spawn + 1, spawns.size(), String(spawns[current_spawn].name).trim_prefix("Spawn_").replace("_", " ")]
	var battery := drone.get_battery()
	# The downward lidar: 0 too near to measure, -1 nothing within reach.
	var rng := drone.get_rangefinder()
	var range_text := "%5.2f m" % rng if rng > 0.0 else ("too near" if rng == 0.0 else "nothing within 40 m")
	# The optical flow sensor beside it: its quality (0..255) and the flow
	# it sees, the craft's own turning in it.
	var flow := drone.get_optical_flow()
	if flow.w > 0.0 and player > 0:
		# (Half a screen: said shorter, to keep clear of the race readout.)
		range_text += "\nflow %3d, %4.2f rad/s" % [roundi(flow.x), flow.y] if flow.x > 0.0 \
				else ("\nflow: nothing to track" if flow.z >= 0.0 else "\nflow: out of reach")
	elif flow.w > 0.0:
		range_text += "\noptical flow quality %3d, %4.2f rad/s" % [roundi(flow.x), flow.y] if flow.x > 0.0 \
				else "\noptical flow: nothing to track" + ("" if flow.z >= 0.0 else " (out of reach)")
	# The realistic GPS's fix, satellites and accuracy, for PX4 and ArduPilot.
	var gps := ""
	if drone.is_gps_realistic():
		var g := drone.get_gps()
		gps = "\nGPS no fix, %d satellites" % roundi(g.y) if g.x < 2.0 else "\nGPS %dD fix, %d satellites, %.1f m" % [roundi(g.x), roundi(g.y), g.z]
	hud.text = paused + "%s\nthrottle %3d%%\nspeed %5.1f km/h\naltitude %5.1f m\nrangefinder %s\nbattery %4.1f V  %3.0f A  %4.0f mAh%s" % [
		state,
		roundi(drone.get_sticks().x * 100.0),
		drone.get_velocity().length() * 3.6,
		drone.position.y,
		range_text,
		battery.x,
		battery.y,
		battery.z,
		" used" if player == 0 else "",
	] + gps
	if video:
		hud.text += "\n" + video.status_line()
	hud_race.text = race.readout() if race else ""
	if replay and replay.pair:
		# The two craft as the log has them at this moment.
		hud_race.text += ("\n" if hud_race.text != "" else "") + replay.readout(self)
	elif tow:
		hud_race.text += ("\n" if hud_race.text != "" else "") + tow.readout(self)
	_keep_readouts_apart()
	# Turtle mode turns the motors itself, past the flight controller.
	var switch_stands := int(fc_status["armed"]) < 0 or drone.is_turtle()
	if director_on:
		_update_director(fc_status)
	_update_osd(state, drone.is_armed() if switch_stands else int(fc_status["armed"]) == 1)
	var air := drone.get_wind()
	if track_name != "":
		device += "  |  track: " + track_name
	if not hud_info.visible:
		return
	# The sim's rate and lateness and the frame rate, four times a second:
	# read no faster, and a line written anew is laid out anew (a quarter
	# of a millisecond of the main thread at 4K, every frame).
	var now := Time.get_ticks_msec()
	if now >= _info_due:
		_info_due = now + 250
		var loop := drone.get_loop_stats()
		_info_numbers = [loop.x, drone.get_loop_scheduling(), loop.y, drone.get_late_step_fraction() * 100.0, Engine.get_frames_per_second()]
	var wind_text := "calm" if air.length() < 0.05 else "wind %d km/h from %03d" % [roundi(air.length() * 3.6), posmod(roundi(rad_to_deg(atan2(-air.x, air.z))), 360)]
	hud_info.text = "camera %s %d deg (J / K), field of view %d deg (H / L), %s (F), camera look %s (B), rich light %s (E), view: %s (V)\n%s  |  FC: %s (F2)  |  %s\nsim %4.0f Hz (%s), worst wake-up %3.0f us, %.1f%% late  |  %d fps, quality %s (F9)\nreadouts: U flight, I race, O this  |  P pause, R reset, Esc then Q quit, F1 or ? all keys  |  radio: %s (M)" % [
		"on its gimbal (G, arrows)," if gimbal else "tilt",
		roundi(gimbal_tilt if gimbal else camera.rotation_degrees.x),
		roundi(camera.fov),
		"fisheye lens" if fisheye else "flat lens",
		"on" if camera_look else "off",
		"on" if rich_light else "off",
		VIEW_NAMES[view],
		device,
		fc,
		wind_text,
		_info_numbers[0],
		_info_numbers[1],
		_info_numbers[2],
		_info_numbers[3],
		_info_numbers[4],
		Quality.level,
		Radio.status(),
	]
	if replay:
		# Nothing flies: the lines say what is shown, and the replay's keys.
		hud_info.text = replay.info(hud_info.text.get_slice("\n", 0))
	_fit_lines()


## The settings lines go on to the next line where the screen is narrower
## than they are (half a screen, a small window), not off its edge. Looked
## at when they read otherwise than before.
var _lines_fitted := ""
var _lines_room := 0.0


func _fit_lines() -> void:
	var room := get_viewport().get_visible_rect().size.x - 28.0
	if hud_info.text == _lines_fitted and room == _lines_room:
		return
	_lines_fitted = hud_info.text
	_lines_room = room
	var wide := hud_info.get_theme_font("font").get_multiline_string_size(hud_info.text, HORIZONTAL_ALIGNMENT_LEFT, -1,
			hud_info.get_theme_font_size("font_size")).x + 2.0 * hud_info.get_theme_constant("outline_size")
	var wraps := wide > room
	hud_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if wraps else TextServer.AUTOWRAP_OFF
	hud_info.custom_minimum_size.x = room if wraps else 0.0


## Give the drone a collider for everything solid under `node`:
## - a mesh becomes a triangle-mesh collider, or a box if it is a BoxMesh;
## - a node with the metadata `collision_faces` (triangles as a
##   PackedVector3Array, in its own space) uses those instead of its mesh;
## - the metadata `ground_plane` adds endless level ground at that height;
## - the metadata `collision_heightfields` (an Array of {heights, cols, rows,
##   spacing, origin}, see `add_heightfield_collider`) adds height maps;
## - anything in the group "no_collision" is otherwise skipped, children included.
## For the optical flow sensor, which finds little to track on water or a
## plain floor: a mesh in the group "water" is water (seen, not solid, even
## if "no_collision"), the metadata `water_level` adds endless water at that
## height, and the metadata `surface` = "plain" marks a node and what is
## under it as featureless.
func _add_colliders(node: Node, texture := 1.0) -> void:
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
		_add_colliders(child, texture)
