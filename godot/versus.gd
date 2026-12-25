extends Node
## A match between the two players of a split screen (split.gd), on top of
## the two flights it has made: both craft, their races and their displays
## are the flights' own; what is shared is here. Three kinds:
##
## - "race": head to head. Both stand at the start with their motors cut
##   (`Drone.set_motors_cut`: the arm switch does nothing, so nobody jumps
##   the start), a countdown lets them go, each display shows who leads
##   and by how long at the last gate both have been through, and the
##   first through the finish after the laps set has won. With different
##   models and a fair start, the slower one is let go earlier by what the
##   racing lines shipped for this track say it loses over the race
##   (`racing_line.gd`); a model with no line here makes it a straight
##   fight, and the notice says so. A ghost of a best lap can fly along.
##
## - "deathmatch": each fires a ray along the centre line of their on-board
##   camera, at most every `COOLDOWN` seconds. What the sim has as solid
##   stops it (`Drone.ray_distances`); the other craft is a sphere of
##   `hit_radius`. A hit takes `HIT_POINTS` of the life (a 5-inch racer
##   has 100: a tenth; `life_for`). At none the motors are cut and the
##   craft falls; `RESPAWN_AFTER` seconds later it stands at the spawn
##   point farthest from the other, whole, and cannot be hurt for
##   `PROTECTED` seconds. Won by the first to the kills set, or by the
##   most kills when the time is up. `realism` says what else a hit and a
##   crash cost (`Settings.REALISM`).
##
## - "chase": one leads, the other scores every second flown within
##   `chase_distance` of them; they change over after `chase_seconds`, or
##   when the leader comes down on the ground, until each has led
##   `chase_turns` times. The longer time held wins.
##
## The match's clock is the time the craft have flown (`main.flown`): it
## stands while the game is paused, and a test steps it by hand.
## Enter starts the match again, craft and all (split.gd).

const Settings := preload("res://settings.gd")
const RacingLine := preload("res://racing_line.gd")
const RadioSwitches := preload("res://radio_switches.gd")
const Hud := preload("res://versus_hud.gd")
const PairLog := preload("res://pair_log.gd")

enum { COUNTDOWN, RUNNING, OVER }

## The countdown, s, and how long "GO" stands after it.
const COUNTDOWN_S := 3.0
const GO_SHOWN := 1.0
## How far a ray reaches, m; the least time between two, s; how long its
## beam is seen, s.
const RAY_REACH := 300.0
const COOLDOWN := 0.7
const BEAM_SHOWN := 0.12
## Where the beam starts: this far ahead of the lens and below it, m.
const BEAM_AHEAD := 0.6
const BEAM_BELOW := 0.1
## A ray that hits is shown to the one hit ending this far short of them, m:
## they see where it came from, and no blot of light before their lens.
const BEAM_SHORT := 1.5
## What a hit takes, in points of life: a tenth of the 5-inch racer's.
const HIT_POINTS := 10
## Life goes with the square root of the mass, 100 for the racer's 0.65 kg,
## within these, rounded to a whole hit. (Straight in proportion all but
## two of the airframes would stand on a bound: the 23 g whoop to the 24 kg
## coaxial hexa is a thousand to one.)
const RACER_MASS := 0.65
const LIFE_MIN := 50
const LIFE_MAX := 200
## The sphere a ray has to meet: one and a half times the craft's reach
## (centre to the farthest propeller tip), and no less than this, m, or a
## whoop of 5 cm could not be hit at all.
const HIT_RADIUS_MIN := 0.4
const HIT_RADIUS_SCALE := 1.5
## Shot down: back after this long, s, and safe for this long after that.
const RESPAWN_AFTER := 3.0
const PROTECTED := 2.0
## Standard: the share of its thrust a hit costs, and for how long, s.
const THRUST_LOSS := 0.15
const THRUST_LOSS_S := 1.0
## A hard crash: meeting something at this speed or more, m/s (22 km/h: a
## fall from under two metres), what it costs at the standard level, in
## points, and how soon another counts, s.
const HARD_CRASH := 6.0
const CRASH_COST := 20
const CRASH_AGAIN := 1.0
## Realistic: what a hit on a rotor takes of its thrust, and the least a
## rotor is left with; the video link's margin whole, dB, and what a hit
## on it costs.
const ROTOR_DAMAGE := 0.25
const ROTOR_FLOOR := 0.25
const VIDEO_MARGIN := 20.0
const VIDEO_HIT_DB := 6.0
## The other craft's name fades out between these distances, m.
const NAME_NEAR := 4.0
const NAME_FAR := 12.0
## A ghost's track: samples a second, and numbers a sample (lap time,
## place, attitude).
const GHOST_RATE := 30.0
const GHOST_STRIDE := 8

var split: Node
var flights: Array[Node] = []
var huds: Array[Control] = []
var mode := "race"
var realism := "arcade"
var laps := 3
var fair := true
var win := "kills"
var kills_to_win := 5
var time_limit := 180.0
var ghost := ""
var chase_distance := 30.0
var chase_seconds := 45.0
var chase_turns := 2

var state := COUNTDOWN
## Time flown since the match was started, s, and when each player is let
## go by it.
var clock := 0.0
var go_at := [COUNTDOWN_S, COUNTDOWN_S]
var released := [false, false]
## Who won: 0 or 1, 2 for a draw, -1 while it is open.
var winner := -1
var rng := RandomNumberGenerator.new()
## Held by a key (split.gd) or a test: this player fires when they can.
var fire_held := [false, false]
## A reset asked for here that the flight has not yet told of
## (`was_reset`). Not a count: several asked for before the sim takes its
## next step are one reset.
var _ours := [false, false]
var _place_before := [Vector3.ZERO, Vector3.ZERO]
var _yaw_before := [0.0, 0.0]

# --- A race -------------------------------------------------------------------
## Pieces of the lap each has been through, and the clock at each.
var passes := [0, 0]
var times: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array()]
var finished := [-1.0, -1.0]
## The head start given, s, and to whom (-1: none); why none, if asked for.
var head_start := 0.0
var ahead := -1
var fair_note := ""
var _ghosts: Array[Node3D] = [null, null]
var _tracks: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array()]
var best_tracks: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array()]
var best_laps := [0.0, 0.0]
var _ghost_at := [0, 0]

# --- A deathmatch -------------------------------------------------------------
var life := [100, 100]
var life_full := [100, 100]
var hit_radius := [HIT_RADIUS_MIN, HIT_RADIUS_MIN]
var kills := [0, 0]
var shots := [0, 0]
var hits := [0, 0]
var dead := [false, false]
var respawn_at := [0.0, 0.0]
var protected_until := [0.0, 0.0]
var cooldown := [0.0, 0.0]
var weak_until := [-1.0, -1.0]
var rotor_health: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array()]
var video_db := [0.0, 0.0]
var crash_ok_at := [0.0, 0.0]
var _armed_at_death := [false, false]
var _tick := [0.0, 0.0]
var _hurt := [0.0, 0.0]
var _hurt_from := [0.0, 0.0]
var _beams: Array[MeshInstance3D] = []
## Each player's beam once more, as the one it hit sees it: shortened.
var _beams_met: Array[MeshInstance3D] = []
var _beam_left := [0.0, 0.0]
var _video_layers: Array[CanvasLayer] = [null, null]
var _video_step := -1

# --- A chase ------------------------------------------------------------------
var leader := 0
var held := [0.0, 0.0]
var turn := 0
var turn_left := 0.0
var _leader_flew := false
var _role_shown := 0.0
## The distance between the craft as last written, m, and when.
var _apart := 0.0
var _apart_step := -1

var _names: Array[Label3D] = []
var _name_alpha := [-1.0, -1.0]
var _name_safe := [false, false]
var _sounds: Array[Dictionary] = [{}, {}]
var _standing_key := [-1, -1]
var _banner_key := [-1, -1]
## When each display's line of notice is taken down again, by the clock.
var _note_until := [0.0, 0.0]
var _fire_device := ["", ""]
var _fire_is_pad := [false, false]
## The log of both craft the match is noted in (pair_log.gd, a
## `PairLogWriter`; split.gd gives it), or null; and how the match was
## last said to stand in it.
var log: RefCounted
var _noted := ""
## A replay shows the match as its log has it (`show_recorded`): nothing
## is decided here meanwhile, the displays show what `show_noted` was told.
var showing := false
var _kept := {}


## Take the two flights of `screen` (split.gd) into a match of `kind`, with
## what `options` has of: laps, fair, realism, win, kills, seconds,
## ghost, chase_distance, chase_seconds, chase_turns.
func setup(screen: Node, kind: String, options: Dictionary) -> void:
	split = screen
	mode = kind
	flights = screen.flights
	laps = maxi(1, int(options.get("laps", laps)))
	fair = bool(options.get("fair", fair))
	realism = String(options.get("realism", realism))
	win = String(options.get("win", win))
	kills_to_win = maxi(1, int(options.get("kills", kills_to_win)))
	time_limit = maxf(10.0, float(options.get("seconds", time_limit)))
	ghost = String(options.get("ghost", ghost))
	chase_distance = float(options.get("chase_distance", chase_distance))
	chase_seconds = float(options.get("chase_seconds", chase_seconds))
	chase_turns = maxi(1, int(options.get("chase_turns", chase_turns)))
	# After both flights each frame: their craft are where they are drawn.
	process_priority = 2
	rng.randomize()
	for i in 2:
		var flight := flights[i]
		flight.versus = self
		var layer := CanvasLayer.new()
		layer.layer = 2
		flight.add_child(layer)
		var hud: Control = Hud.new()
		hud.seat = i
		layer.add_child(hud)
		huds.append(hud)
		life_full[i] = life_for(flight.drone.get_mass())
		hit_radius[i] = maxf(HIT_RADIUS_MIN, HIT_RADIUS_SCALE * float(flight.drone.get_reach()))
		_make_sounds(i)
		if mode == "race":
			flight.race.laps_total = laps
			flight.race.passed.connect(_on_passed.bind(i))
		elif flight.race:
			# A course on the map is scenery here: its clock and the pointer
			# to its next gate are put away (I brings them back).
			flight.hud_race.visible = false
			flight.race.set_marker_visible(false)
	for i in 2:
		# Player i's name, over their craft, on the layer only the other sees.
		var label := Label3D.new()
		label.text = "PLAYER %d" % (i + 1)
		label.font_size = 36
		label.outline_size = 10
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.fixed_size = true
		label.pixel_size = 0.0011
		label.modulate = Hud.COLORS[i]
		label.layers = flights[1 - i].MARK_LAYERS[2 - i]
		add_child(label)
		_names.append(label)
		_beams.append(_make_beam(i))
		var met := _make_beam(i)
		met.layers = flights[1 - i].MARK_LAYERS[2 - i]
		_beams_met.append(met)
	start()


## What the log of both craft says of the match in its first line.
func about() -> Dictionary:
	var said := {"realism": realism}
	match mode:
		"race":
			said.merge({"laps": laps, "fair": fair, "ghost": ghost if ghost != "" else "none"})
		"deathmatch":
			said.merge({"win": win, "kills": kills_to_win, "seconds": time_limit, "life": "%d,%d" % life_full,
					"hit_radius": "%.2f,%.2f" % hit_radius})
		"chase":
			said.merge({"chase_distance": chase_distance, "chase_seconds": chase_seconds, "chase_turns": chase_turns})
	return said


## How the match stands, as the log of both craft has it (a `match` event,
## see crates/runtime/src/pair_log.rs), without its clock.
func _standing_words() -> String:
	var words := "state=%s go=%.3f,%.3f winner=%d" % [["countdown", "running", "over"][state], go_at[0], go_at[1], winner + 1]
	match mode:
		"race":
			words += " passes=%d,%d finished=%.3f,%.3f" % [passes[0], passes[1], finished[0], finished[1]]
		"deathmatch":
			words += " life=%d,%d kills=%d,%d shots=%d,%d hits=%d,%d dead=%d,%d respawn=%.3f,%.3f safe=%.3f,%.3f" % [life[0], life[1],
					kills[0], kills[1], shots[0], shots[1], hits[0], hits[1], int(dead[0]), int(dead[1]), respawn_at[0], respawn_at[1],
					protected_until[0], protected_until[1]]
			if realism == "realistic":
				var rotors := PackedStringArray()
				for health: PackedFloat32Array in rotor_health:
					var shares := PackedStringArray()
					for share in health:
						shares.append("%.2f" % share)
					rotors.append("/".join(shares) if not shares.is_empty() else "1")
				words += " rotors=%s video=%d,%d" % [",".join(rotors), roundi(video_db[0]), roundi(video_db[1])]
		"chase":
			words += " leader=%d held=%.1f,%.1f turn=%d left=%d" % [leader + 1, held[0], held[1], turn, ceili(maxf(turn_left, 0.0))]
	return words


## Note how the match stands in the log, if it stands otherwise than when
## it was last noted.
func _note_standing() -> void:
	if log == null:
		return
	var words := _standing_words()
	if words != _noted:
		_noted = words
		log.event("match %s clock=%.3f" % [words, clock])


## What `show_recorded` keeps of the match while a replay shows it.
const SHOWN := ["state", "clock", "go_at", "released", "winner", "passes", "finished", "life", "kills", "shots", "hits", "dead",
		"respawn_at", "protected_until", "leader", "held", "turn", "turn_left", "_role_shown", "video_db"]


## A replay begins to show the match from its log, or has done (replay.gd):
## meanwhile nothing is counted, fired or decided, and afterwards the match
## stands as it stood.
func show_recorded(on: bool) -> void:
	if on == showing:
		return
	showing = on
	if on:
		for what: String in SHOWN:
			var value: Variant = get(what)
			_kept[what] = value.duplicate() if value is Array else value
	else:
		for what: String in _kept:
			set(what, _kept[what])
		_kept = {}
	for i in 2:
		fire_held[i] = false
		_beams[i].visible = false
		_beams_met[i].visible = false
		_beam_left[i] = 0.0
		_tick[i] = 0.0
		_hurt[i] = 0.0
		huds[i].set_tick(0.0)
		huds[i].set_hurt(0.0, 0.0)
		huds[i].say(huds[i].notice, "")
		_note_until[i] = 0.0
		_show_video(i)
	_banner_key = [-1, -1]
	_standing_key = [-1, -1]


## While a replay shows the match: how it stood `since` seconds after the
## `match` event `said` (its words, as `FlightPair.state_at` gives them;
## empty: before the first).
func show_noted(said: Dictionary, since: float) -> void:
	var both := func(key: String, fallback: float) -> PackedFloat64Array:
		return PairLog.both(String(said[key])) if said.has(key) else PackedFloat64Array([fallback, fallback])
	state = maxi(["countdown", "running", "over"].find(String(said.get("state", "countdown"))), 0)
	# (The match's clock runs with the time flown, as the log's does.)
	clock = float(said.get("clock", 0.0)) + (since if state != OVER else 0.0)
	winner = int(said.get("winner", 0)) - 1
	var go: PackedFloat64Array = both.call("go", COUNTDOWN_S)
	var respawns: PackedFloat64Array = both.call("respawn", 0.0)
	var safe: PackedFloat64Array = both.call("safe", 0.0)
	var held_for: PackedFloat64Array = both.call("held", 0.0)
	var done: PackedFloat64Array = both.call("finished", -1.0)
	for i in 2:
		go_at[i] = go[i]
		released[i] = clock >= go[i]
		passes[i] = int(both.call("passes", 0.0)[i])
		finished[i] = done[i]
		life[i] = int(both.call("life", life_full[i])[i])
		kills[i] = int(both.call("kills", 0.0)[i])
		shots[i] = int(both.call("shots", 0.0)[i])
		hits[i] = int(both.call("hits", 0.0)[i])
		dead[i] = int(both.call("dead", 0.0)[i]) != 0
		respawn_at[i] = respawns[i]
		protected_until[i] = safe[i]
		held[i] = held_for[i]
		video_db[i] = both.call("video", 0.0)[i]
		_show_video(i)
	leader = maxi(int(said.get("leader", 1)) - 1, 0)
	turn = int(said.get("turn", 0))
	turn_left = float(said.get("left", chase_seconds))
	_role_shown = 0.0


## The life a craft of `mass` kg has, in points (`HIT_POINTS` a hit).
static func life_for(mass: float) -> int:
	var points := 100.0 * sqrt(mass / RACER_MASS)
	return clampi(roundi(points / HIT_POINTS) * HIT_POINTS, LIFE_MIN, LIFE_MAX)


## The middle of both displays put away while split.gd's panel of keys is
## up, which is written over it; and back.
func set_covered(on: bool) -> void:
	for hud in huds:
		hud.banner.visible = not on
		hud.under.visible = not on
		hud.notice.visible = not on
		hud.queue_redraw()


## Whether a fire button does anything in this match.
func takes_fire() -> bool:
	return mode == "deathmatch"


## The match from its beginning: both craft back at their places, whole,
## motors cut, the countdown running. Also Enter, at any time.
func start() -> void:
	state = COUNTDOWN
	clock = 0.0
	# (Noted anew in the log, though it may stand as it stood: its clock starts again.)
	_noted = ""
	winner = -1
	go_at = [COUNTDOWN_S, COUNTDOWN_S]
	released = [false, false]
	passes = [0, 0]
	finished = [-1.0, -1.0]
	kills = [0, 0]
	shots = [0, 0]
	hits = [0, 0]
	held = [0.0, 0.0]
	leader = 0
	turn = 0
	turn_left = chase_seconds
	_leader_flew = false
	_role_shown = 0.0
	_apart_step = -1
	_standing_key = [-1, -1]
	_banner_key = [-1, -1]
	var places := _starting_places()
	for i in 2:
		var flight := flights[i]
		times[i] = PackedFloat32Array()
		_tracks[i] = PackedFloat32Array()
		if flight.race:
			flight.race.restart()
		_mend(i)
		dead[i] = false
		protected_until[i] = 0.0
		cooldown[i] = 0.0
		crash_ok_at[i] = COUNTDOWN_S + 1.0
		_tick[i] = 0.0
		_hurt[i] = 0.0
		flight.current_spawn = places[i]
		_place(i, flight._start_at(places[i]) if not flight.spawns.is_empty() else flight.drone.global_transform)
		flight.drone.set_motors_cut(true)
		huds[i].say(huds[i].under, "motors locked until GO: arm now")
		huds[i].say(huds[i].notice, "")
		_note_until[i] = 0.0
		huds[i].set_hurt(0.0, 0.0)
		huds[i].set_tick(0.0)
	if mode == "race":
		_work_out_head_start()
	_show_standing()


## Which spawn point each starts at: a race at the one by the start, a
## deathmatch as far apart as the map's spawn points are, a chase together.
func _starting_places() -> Array:
	var one: Node = flights[0]
	if one.spawns.is_empty():
		return [0, 0]
	if mode == "race":
		var at: int = one.race.start_spawn(one.spawns)
		return [at, at]
	if mode == "deathmatch":
		var far := 0
		for k in one.spawns.size():
			if one.spawns[k].global_position.distance_to(one.spawns[0].global_position) \
					> one.spawns[far].global_position.distance_to(one.spawns[0].global_position):
				far = k
		return [0, far]
	return [one.current_spawn, one.current_spawn]


## Put player `i`'s craft at `at`, standing, disarmed: a reset of the sim,
## which the flight then tells of (`was_reset`) and is known to be ours.
func _place(i: int, at: Transform3D) -> void:
	var flight := flights[i]
	flight.key_throttle = 0.0
	_ours[i] = true
	flight.drone.respawn_at(at.origin, at.basis.get_euler().y)


## The flight's craft has been put back on a pad: by this match, or by its
## pilot (R, a button on the radio or the pad). The race is left standing.
func was_reset(flight: Node) -> void:
	var i := flights.find(flight)
	if flight.race:
		flight.race.moved()
	if _ours[i]:
		_ours[i] = false
		return
	if state != RUNNING or not released[i] or dead[i]:
		return
	if mode == "deathmatch":
		if realism == "realistic":
			# Given up: the other's kill.
			_note(i, "craft given up")
			_kill(i, 1 - i, "given_up")
		else:
			# Free: upright where it was.
			_place(i, Transform3D(Basis(Vector3.UP, _yaw_before[i]), _place_before[i] + Vector3.UP * 0.3))
	elif mode == "chase":
		_place(i, Transform3D(Basis(Vector3.UP, _yaw_before[i]), _place_before[i] + Vector3.UP * 0.3))
		if i == leader:
			_change_over()


func _process(_delta: float) -> void:
	if flights.is_empty():
		return
	if showing:
		# A replay: the displays show what the log had (`show_noted`).
		_show_banner()
		_show_standing()
		_show_names()
		for i in 2:
			if mode == "deathmatch":
				huds[i].show_crosshair(false)
				huds[i].set_cooldown(0.0)
				huds[i].set_life(float(life[i]) / life_full[i], life[i])
				huds[i].set_foe_life(float(life[1 - i]) / life_full[1 - i])
				huds[i].set_shielded(clock < protected_until[i])
		return
	# What the craft flew this frame: nothing while paused.
	var dt := maxf(float(flights[0].flown), float(flights[1].flown))
	clock += dt
	_let_go()
	match mode:
		"race":
			_run_race(dt)
		"deathmatch":
			_run_deathmatch(dt)
		"chase":
			_run_chase(dt)
	_show_banner()
	_show_standing()
	_show_names()
	_note_standing()
	for i in 2:
		if clock >= _note_until[i] and _note_until[i] > 0.0:
			_note_until[i] = 0.0
			huds[i].say(huds[i].notice, "")
		_place_before[i] = flights[i].drone.global_position
		_yaw_before[i] = flights[i].drone.global_rotation.y


## A line of notice on player `i`'s display, for `seconds`.
func _note(i: int, text: String, seconds := 4.0) -> void:
	huds[i].say(huds[i].notice, text)
	_note_until[i] = clock + seconds


## The countdown: each player's motors are theirs from their own moment on.
func _let_go() -> void:
	if state == OVER:
		return
	for i in 2:
		if released[i]:
			continue
		var left: float = go_at[i] - clock
		if left <= 0.0:
			released[i] = true
			state = RUNNING
			flights[i].drone.set_motors_cut(false)
			huds[i].say(huds[i].under, "")
			_play(i, "go")
			protected_until[i] = 0.0


## The middle of each display: the countdown, "GO", and at the end who won.
func _show_banner() -> void:
	for i in 2:
		var hud := huds[i]
		var left: float = go_at[i] - clock
		# A number that stands for what is written: written anew when it
		# is another.
		var key := 0
		if state == OVER:
			key = 1000 + winner * 10 + (1 if finished[i] >= 0.0 else 0)
		elif dead[i]:
			key = 2000 + ceili(respawn_at[i] - clock)
		elif left > 0.0:
			key = 3000 + ceili(left)
		elif clock - go_at[i] < GO_SHOWN:
			key = 4000
		elif mode == "chase" and _role_shown > 0.0:
			key = 5000 + leader
		if key == _banner_key[i]:
			continue
		_banner_key[i] = key
		if state == OVER:
			_show_result(i)
		elif dead[i]:
			hud.say(hud.banner, "SHOT DOWN", Color(1.0, 0.4, 0.3))
			hud.say(hud.under, "back in %d" % ceili(respawn_at[i] - clock))
		elif left > COUNTDOWN_S:
			hud.say(hud.banner, "")
			hud.say(hud.under, "the other goes first: you go in %d s\nmotors locked until then: arm now" % ceili(left))
		elif left > 0.0:
			hud.say(hud.banner, str(ceili(left)), Color(1.0, 0.92, 0.3))
			hud.say(hud.under, "motors locked until GO: arm now")
			_play(i, "beep")
		elif key == 4000:
			hud.say(hud.banner, "GO", Color(0.4, 1.0, 0.5))
			hud.say(hud.under, "")
		elif key >= 5000:
			hud.say(hud.banner, "YOU LEAD" if leader == i else "CHASE", Hud.COLORS[i])
			hud.say(hud.under, "")
		else:
			hud.say(hud.banner, "")
			hud.say(hud.under, "")


## The end, on player `i`'s display.
func _show_result(i: int) -> void:
	var hud := huds[i]
	if winner == 2:
		hud.say(hud.banner, "DRAW", Color(1.0, 0.92, 0.3))
	elif winner == i:
		hud.say(hud.banner, "YOU WIN", Color(0.4, 1.0, 0.5))
	else:
		hud.say(hud.banner, "PLAYER %d WINS" % (winner + 1), Hud.COLORS[winner])
	var how := ""
	match mode:
		"race":
			if finished[i] >= 0.0:
				how = "%s over %d laps" % [flights[i].race.clock(finished[i] - go_at[i]), laps]
				if winner != i and finished[winner] >= 0.0:
					how += ", %.2f s behind" % (finished[i] - finished[winner])
			else:
				how = "still on lap %d of %d" % [mini(flights[i].race.lap, laps), laps]
		"deathmatch":
			how = "%d : %d kills, %d of %d rays hit" % [kills[i], kills[1 - i], hits[i], shots[i]]
		"chase":
			how = "held %.1f s : %.1f s" % [held[i], held[1 - i]]
	hud.say(hud.under, how + "   Enter: rematch")


## The top right corner of each display.
func _show_standing() -> void:
	for i in 2:
		var hud := huds[i]
		var key := 0
		match mode:
			"race":
				key = passes[0] * 1000 + passes[1]
			"deathmatch":
				var left := ceili(time_limit - (clock - COUNTDOWN_S)) if win == "time" else 0
				key = kills[0] * 10000 + kills[1] * 100 + (left if state != OVER else 0) + (500000 if state == OVER else 0)
			"chase":
				# (The distance between them is written five times a second
				# at the most, however fast it changes.)
				var step := int(clock * 5.0)
				if step != _apart_step:
					_apart_step = step
					_apart = flights[0].drone.global_position.distance_to(flights[1].drone.global_position)
				var apart: int = roundi(_apart)
				key = (leader * 50000000 + turn * 5000000 + mini(apart, 999) * 4000 + (int(held[0]) % 2) * 2000 + (int(held[1]) % 2) * 1000
						+ ceili(maxf(turn_left, 0.0))) if state != COUNTDOWN else 0
		if key == _standing_key[i]:
			continue
		_standing_key[i] = key
		match mode:
			"race":
				hud.say(hud.standing, _race_standing(i), Hud.COLORS[i])
			"deathmatch":
				var goal := "first to %d" % kills_to_win
				if win == "time":
					var left := maxi(0, ceili(time_limit - (clock - COUNTDOWN_S)))
					goal = "%d:%02d left" % [left / 60, left % 60]
				hud.say(hud.standing, "KILLS %d : %d\n\n%s" % [kills[i], kills[1 - i], goal], Hud.COLORS[i])
			"chase":
				var apart: float = _apart
				hud.say(hud.standing, "%s\n%d m %s\nheld %d s : %d s\nturn %d of %d: %d s" % ["LEADING" if leader == i else "CHASING",
						roundi(apart), "(near)" if apart <= chase_distance else "(too far: within %d)" % roundi(chase_distance),
						int(held[i]), int(held[1 - i]), mini(turn + 1, 2 * chase_turns), 2 * chase_turns, ceili(maxf(turn_left, 0.0))], Hud.COLORS[i])


## "1st" or "2nd" and the gap at the last piece both have been through.
func _race_standing(i: int) -> String:
	var both := mini(passes[0], passes[1])
	var first := 0 if passes[0] > passes[1] else 1
	# (A replay shows the passes of its moment: the times of the gates are
	# the match's as it stands.)
	var timed: bool = both <= times[0].size() and both <= times[1].size()
	if passes[0] == passes[1]:
		if both == 0:
			return "%d laps" % laps
		first = 0 if not timed or times[0][both - 1] <= times[1][both - 1] else 1
	var text := "1st" if first == i else "2nd"
	if both > 0 and timed:
		var gap: float = absf(times[0][both - 1] - times[1][both - 1])
		text += "\n%s%.2f s" % ["+" if first == i else "-", gap]
	return text


## The other player's name over their craft, fading out as it comes near.
func _show_names() -> void:
	for i in 2:
		var label := _names[i]
		var craft: Node3D = flights[i].drone
		var seen_from: Vector3 = flights[1 - i].drone.global_position
		label.global_position = craft.global_position + Vector3.UP * (hit_radius[i] + 0.15)
		var alpha := clampf((craft.global_position.distance_to(seen_from) - NAME_NEAR) / (NAME_FAR - NAME_NEAR), 0.0, 1.0)
		if dead[i]:
			alpha = 0.0
		alpha = snappedf(alpha, 0.05)
		if alpha != _name_alpha[i]:
			_name_alpha[i] = alpha
			label.visible = alpha > 0.0
			label.modulate.a = alpha
			label.outline_modulate.a = alpha
		var safe: bool = clock < protected_until[i]
		if safe != _name_safe[i]:
			_name_safe[i] = safe
			label.text = "PLAYER %d%s" % [i + 1, "  (protected)" if safe else ""]


# --- The race -----------------------------------------------------------------

## The slower model's head start, from the lap times of the racing lines.
func _work_out_head_start() -> void:
	head_start = 0.0
	ahead = -1
	fair_note = ""
	var names := [String(flights[0].drone.get_airframe()), String(flights[1].drone.get_airframe())]
	if not fair or names[0] == names[1]:
		return
	var lap := [0.0, 0.0]
	for i in 2:
		lap[i] = line_lap(flights[i])
		if lap[i] <= 0.0:
			fair_note = "fair start: no racing line for the %s on this track,\nso it is a straight fight" % names[i]
	if fair_note == "":
		ahead = 0 if lap[0] > lap[1] else 1
		head_start = absf(lap[0] - lap[1]) * laps
		go_at[1 - ahead] = COUNTDOWN_S + head_start
		fair_note = "fair start: PLAYER %d (%s) goes %.1f s ahead\nby the racing lines it loses %.1f s a lap (%.1f s against %.1f s)" % [
				ahead + 1, names[ahead], head_start, lap[ahead] - lap[1 - ahead], lap[ahead], lap[1 - ahead]]
	for i in 2:
		_note(i, fair_note, maxf(go_at[0], go_at[1]) + 4.0)


## The lap time of the racing line worked out for `flight`'s drone on its
## course, s: the one shipped with the game, else one worked out here
## before; 0 if there is none (a plane, a helicopter, a track of the
## pilot's own not yet worked out).
static func line_lap(flight: Node) -> float:
	if flight.race == null or flight.drone.is_plane() or flight.drone.is_heli():
		return 0.0
	var key := RacingLine.key_for(flight.drone.get_airframe(), RacingLine.openings_of(flight.race.gates))
	var line := RacingLine.shipped(key)
	if line.is_empty():
		line = flight.racing_line._cached(key)
	return (line[1] as Vector2).x if not line.is_empty() else 0.0


## Player `i` has flown through a piece of the lap, `after` seconds before
## the end of the frame being flown.
func _on_passed(count: int, after: float, i: int) -> void:
	if state == COUNTDOWN:
		return
	var at: float = clock + float(flights[i].flown) - after
	passes[i] = count
	times[i].append(at)
	var pieces: int = flights[i].race.gates.size()
	if (count - 1) % pieces == 0:
		_lap_done(i, count > 1)
	if count == 1 + laps * pieces and finished[i] < 0.0:
		finished[i] = at
		if winner < 0:
			winner = i
			state = OVER
			for k in 2:
				_play(k, "win" if k == i else "lost")
		# (The loser's line changes when they come home too.)
		_banner_key = [-1, -1]


func _run_race(_dt: float) -> void:
	_run_ghosts()


## Through the start: the lap flown, if it was one, may be the best so far
## and so the ghost's; the next is written down from here.
func _lap_done(i: int, whole: bool) -> void:
	if whole and not flights[i].race.spoiled:
		var lap: float = flights[i].race.last_lap
		if best_laps[i] == 0.0 or lap < best_laps[i]:
			best_laps[i] = lap
			best_tracks[i] = _tracks[i]
	_tracks[i] = PackedFloat32Array()
	for viewer in 2:
		_ghost_at[viewer] = 0


## Write down where each craft is on its lap, and move the ghosts along
## the laps they replay.
func _run_ghosts() -> void:
	if ghost == "":
		return
	for i in 2:
		var race: Node = flights[i].race
		if race.state != race.RUNNING:
			continue
		var track := _tracks[i]
		var n := track.size()
		if n == 0 or race.lap_time - track[n - GHOST_STRIDE] >= 1.0 / GHOST_RATE:
			var at: Transform3D = flights[i].drone.global_transform
			var q := at.basis.get_rotation_quaternion()
			track.append_array([race.lap_time, at.origin.x, at.origin.y, at.origin.z, q.x, q.y, q.z, q.w])
			_tracks[i] = track
	for viewer in 2:
		var source := viewer if ghost == "own" else 1 - viewer
		var track := best_tracks[source]
		var race: Node = flights[viewer].race
		var shown: bool = not track.is_empty() and race.state == race.RUNNING and state != COUNTDOWN \
				and race.lap_time <= track[track.size() - GHOST_STRIDE]
		if shown and _ghosts[viewer] == null:
			_ghosts[viewer] = _make_ghost(viewer, source)
		if _ghosts[viewer]:
			_ghosts[viewer].visible = shown
		if not shown:
			continue
		# The two samples the lap's time lies between, from where it was.
		var k: int = _ghost_at[viewer]
		while (k + 2) * GHOST_STRIDE < track.size() and track[(k + 1) * GHOST_STRIDE] <= race.lap_time:
			k += 1
		_ghost_at[viewer] = k
		var a := k * GHOST_STRIDE
		var b := mini(a + GHOST_STRIDE, track.size() - GHOST_STRIDE)
		var span: float = track[b] - track[a]
		var f := clampf((race.lap_time - track[a]) / span, 0.0, 1.0) if span > 0.0 else 0.0
		var from := Quaternion(track[a + 4], track[a + 5], track[a + 6], track[a + 7])
		var to := Quaternion(track[b + 4], track[b + 5], track[b + 6], track[b + 7])
		_ghosts[viewer].global_transform = Transform3D(Basis(from.slerp(to, f)),
				Vector3(track[a + 1], track[a + 2], track[a + 3]).lerp(Vector3(track[b + 1], track[b + 2], track[b + 3]), f))


## Where player `viewer`'s ghost is, or null while none is shown.
func ghost_of(viewer: int) -> Node3D:
	return _ghosts[viewer] if _ghosts[viewer] and _ghosts[viewer].visible else null


## The craft of player `source` again, pale, seen by player `viewer` alone.
func _make_ghost(viewer: int, source: int) -> Node3D:
	var holder := Node3D.new()
	holder.name = "Ghost%d" % (viewer + 1)
	add_child(holder)
	var model: Node3D = flights[source].build_model(flights[source].drone, holder)
	model.set_layers(flights[viewer].MARK_LAYERS[viewer + 1])
	for part: Node in model.find_children("*", "GeometryInstance3D", true, false):
		(part as GeometryInstance3D).transparency = 0.55
		(part as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return holder


# --- The deathmatch -----------------------------------------------------------

## Player `i`'s craft whole again: life, rotors, video.
func _mend(i: int) -> void:
	life[i] = life_full[i]
	weak_until[i] = -1.0
	video_db[i] = 0.0
	rotor_health[i] = PackedFloat32Array()
	flights[i].drone.set_rotor_health(PackedFloat32Array())
	_show_video(i)


func _run_deathmatch(dt: float) -> void:
	for i in 2:
		var flight := flights[i]
		var hud := huds[i]
		# (Asked every frame, so that what it met before counting began is
		# not held against it.)
		var blow: float = flight.drone.take_hardest_hit()
		if state == RUNNING and released[i] and not dead[i] and clock >= crash_ok_at[i] and blow >= HARD_CRASH:
			_crashed(i, blow)
		if dead[i] and clock >= respawn_at[i]:
			_respawn(i)
		if weak_until[i] >= 0.0 and clock >= weak_until[i]:
			weak_until[i] = -1.0
			flight.drone.set_rotor_health(PackedFloat32Array())
		cooldown[i] = maxf(0.0, cooldown[i] - dt)
		if state == RUNNING and released[i] and not dead[i] and cooldown[i] <= 0.0 and _wants_fire(i):
			_fire(i)
		_tick[i] = maxf(0.0, _tick[i] - dt / 0.35)
		if _hurt[i] > 0.0:
			_hurt[i] = maxf(0.0, _hurt[i] - dt / 0.8)
			# The jolt: the picture thrown about, less and less.
			var shake: float = 0.04 * _hurt[i] * _hurt[i]
			flight.camera.h_offset = shake * sin(clock * 97.0)
			flight.camera.v_offset = shake * cos(clock * 71.0)
		if _beam_left[i] > 0.0:
			_beam_left[i] -= dt
			_beams[i].visible = _beam_left[i] > 0.0
			if not _beams[i].visible:
				_beams_met[i].visible = false
		hud.show_crosshair(not dead[i] and flight.view == flight.VIEW_ON_BOARD)
		hud.set_cooldown(cooldown[i] / COOLDOWN)
		hud.set_life(float(life[i]) / life_full[i], life[i])
		hud.set_foe_life(float(life[1 - i]) / life_full[1 - i])
		hud.set_shielded(clock < protected_until[i])
		hud.set_tick(_tick[i])
		hud.set_hurt(_hurt[i], _hurt_from[i])
	if state == RUNNING and win == "time" and clock - COUNTDOWN_S >= time_limit:
		_end(0 if kills[0] > kills[1] else (1 if kills[1] > kills[0] else 2))
	# The damaged picture breaks up anew a dozen times a second.
	var step := int(clock * 12.0)
	if step != _video_step:
		_video_step = step
		for layer in _video_layers:
			if layer and layer.visible:
				((layer.get_child(0) as ColorRect).material as ShaderMaterial).set_shader_parameter("t", float(step % 4096))


## Whether player `i` holds something that fires: their key, the bumper of
## their gamepad, their radio's switch.
func _wants_fire(i: int) -> bool:
	if fire_held[i]:
		return true
	var flight := flights[i]
	if flight.switches == null or flight.scripted:
		return false
	if flight.switches.fire:
		return true
	var device: String = flight.switches.device()
	if device != _fire_device[i]:
		_fire_device[i] = device
		_fire_is_pad[i] = device != "" and not RadioSwitches.is_radio(device)
	if not _fire_is_pad[i]:
		return false
	# The right bumper: sixth of the buttons as Linux lists them, eleventh
	# as the engine does.
	var button := Settings.fire_button - 1 if Settings.fire_button > 0 else (5 if flight.drone.has_direct_input() else JOY_BUTTON_RIGHT_SHOULDER)
	return int(flight.drone.get_raw_buttons()) & (1 << button) != 0


## Player `i` fires: a ray from their on-board camera along its centre line.
func _fire(i: int) -> void:
	var flight := flights[i]
	var eye: Camera3D = flight.camera
	var from := eye.global_position
	var along := -eye.global_basis.z.normalized()
	var wall: float = flight.drone.ray_distances(PackedVector3Array([from]), PackedVector3Array([along]), RAY_REACH)[0]
	var other := 1 - i
	var met := ray_sphere(from, along, flights[other].drone.global_position, hit_radius[other])
	var hit: bool = met >= 0.0 and met < wall and not dead[other]
	cooldown[i] = COOLDOWN
	shots[i] += 1
	_show_beam(_beams[i], from, along, met if hit else wall, eye.global_basis)
	_beam_left[i] = BEAM_SHOWN
	# A ray that hits ends a hand's breadth from the lens of the one hit,
	# who would see its end as a blot filling nothing but the way: the
	# whole beam is the shooter's alone, and the one hit sees it stop
	# short of them. One that misses is seen whole by both.
	_beams[i].layers = flights[i].MARK_LAYERS[i + 1] if hit else 1
	_beams_met[i].visible = false
	if hit and met - BEAM_SHORT > BEAM_AHEAD + 0.2:
		_show_beam(_beams_met[i], from, along, met - BEAM_SHORT, eye.global_basis)
	_play(i, "ray")
	var safe: bool = hit and clock < protected_until[other]
	if log:
		log.event("shot p=%d hit=%d from=%s to=%s" % [i + 1, 2 if safe else int(hit), PairLog.enu(from),
				PairLog.enu(from + along * (met if hit else wall))])
	if not hit:
		return
	if safe:
		_play(i, "shield")
		return
	hits[i] += 1
	_tick[i] = 1.0
	_play(i, "hit")
	_hurt_player(other, flights[i].drone.global_position)
	life[other] -= HIT_POINTS
	var damage := ""
	match realism:
		"standard":
			# Short of thrust for a moment, all rotors alike.
			weak_until[other] = clock + THRUST_LOSS_S
			var weak := PackedFloat32Array()
			weak.resize(flights[other].drone.get_rotor_layout().size())
			weak.fill(1.0 - THRUST_LOSS)
			flights[other].drone.set_rotor_health(weak)
		"realistic":
			damage = _damage(other)
	if log:
		log.event("hit p=%d by=%d cause=ray life=%d%s" % [other + 1, i + 1, maxi(life[other], 0), damage])
	if life[other] <= 0:
		_kill(other, i)


## How far along the ray from `from` along the unit `along` it meets the
## sphere at `centre`, m; -1 if it does not (0 from inside it).
static func ray_sphere(from: Vector3, along: Vector3, centre: Vector3, radius: float) -> float:
	var to := centre - from
	if to.length() <= radius:
		return 0.0
	var ahead := to.dot(along)
	var off := to.length_squared() - ahead * ahead
	if ahead < 0.0 or off > radius * radius:
		return -1.0
	return ahead - sqrt(radius * radius - off)


## Realistic: the hit has gone into one of the rotors or the video link.
## What it did, as the log's `hit` event has it.
func _damage(i: int) -> String:
	var drone: Node3D = flights[i].drone
	var rotors: int = drone.get_rotor_layout().size()
	var health := rotor_health[i]
	if health.size() != rotors:
		health.resize(rotors)
		health.fill(1.0)
	var which := rng.randi_range(0, rotors)
	if which < rotors:
		health[which] = maxf(ROTOR_FLOOR, health[which] - ROTOR_DAMAGE)
		rotor_health[i] = health
		drone.set_rotor_health(health)
		_note(i, "motor %d damaged: %d %% of its thrust left" % [which + 1, roundi(health[which] * 100.0)])
		return " rotor=%d left=%.2f" % [which + 1, health[which]]
	video_db[i] = minf(VIDEO_MARGIN, video_db[i] + VIDEO_HIT_DB)
	_show_video(i)
	_note(i, "video link damaged: %d dB lost" % roundi(video_db[i]))
	return " video=%d" % roundi(video_db[i])


## Player `i`'s picture as their video link, with what it has lost, would
## carry it: coarser as the bitrate steps down, breaking up as packets go.
func _show_video(i: int) -> void:
	var layer := _video_layers[i]
	if video_db[i] <= 0.0:
		if layer:
			layer.visible = false
		return
	if layer == null:
		layer = CanvasLayer.new()
		layer.layer = 0
		var screen := ColorRect.new()
		var material := ShaderMaterial.new()
		material.shader = preload("res://versus_video.gdshader")
		screen.material = material
		screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.add_child(screen)
		flights[i].add_child(layer)
		_video_layers[i] = layer
	layer.visible = true
	var grade: Dictionary = Drone.video_grade(VIDEO_MARGIN - video_db[i])
	var material := (layer.get_child(0) as ColorRect).material as ShaderMaterial
	material.set_shader_parameter("coarse", float(grade["tier"]) / 5.0)
	material.set_shader_parameter("loss", float(grade["loss"]))


## Standard: a hard crash costs life. Realistic: it is a kill.
func _crashed(i: int, blow: float) -> void:
	crash_ok_at[i] = clock + CRASH_AGAIN
	if realism == "arcade":
		return
	_hurt_player(i, flights[i].drone.global_position - flights[i].drone.global_basis.z)
	if realism == "standard":
		life[i] -= CRASH_COST
		_note(i, "hard crash at %d km/h: %d life lost" % [roundi(blow * 3.6), CRASH_COST])
		if log:
			log.event("hit p=%d by=0 cause=crash life=%d" % [i + 1, maxi(life[i], 0)])
		if life[i] <= 0:
			_kill(i, 1 - i, "crash")
	else:
		_note(i, "crashed at %d km/h" % roundi(blow * 3.6))
		_kill(i, 1 - i, "crash")


## The flash, the jolt and the mark towards `from` on player `i`'s display.
func _hurt_player(i: int, from: Vector3) -> void:
	var eye: Camera3D = flights[i].camera
	var local := eye.global_transform.affine_inverse() * from
	_hurt[i] = 1.0
	_hurt_from[i] = atan2(local.x, -local.z)
	_play(i, "hurt")


## Player `i` is out: the motors cut, the kill player `by`'s. `cause`: a
## "ray", a "crash", or the craft "given_up", for the log.
func _kill(i: int, by: int, cause := "ray") -> void:
	if log:
		log.event("kill p=%d by=%d cause=%s respawn=%.1f" % [i + 1, by + 1, cause, RESPAWN_AFTER])
	life[i] = 0
	dead[i] = true
	kills[by] += 1
	_armed_at_death[i] = flights[i].drone.is_armed()
	flights[i].drone.set_motors_cut(true)
	respawn_at[i] = clock + RESPAWN_AFTER
	_play(by, "kill")
	if state == RUNNING and win == "kills" and kills[by] >= kills_to_win:
		_end(by)


func _end(who: int) -> void:
	winner = who
	state = OVER
	for i in 2:
		_play(i, "win" if who == i else "lost")


## Back, at the spawn point farthest from the other, whole and protected.
func _respawn(i: int) -> void:
	var flight := flights[i]
	dead[i] = false
	_mend(i)
	protected_until[i] = clock + PROTECTED
	crash_ok_at[i] = clock + 1.0
	if not flight.spawns.is_empty():
		var other: Vector3 = flights[1 - i].drone.global_position
		var far := 0
		for k in flight.spawns.size():
			if flight.spawns[k].global_position.distance_to(other) > flight.spawns[far].global_position.distance_to(other):
				far = k
		flight.current_spawn = far
		_place(i, flight._start_at(far))
	else:
		_place(i, flight.drone.global_transform)
	flight.drone.set_motors_cut(false)
	# The reset has put the arm switch off: a pilot who was armed is
	# again, once their throttle is low.
	if _armed_at_death[i] and not flight.drone.get_arm_switch():
		flight.drone.toggle_arm()
	_banner_key[i] = -1
	if log:
		log.event("respawn p=%d at=%s safe=%.1f" % [i + 1, PairLog.enu(flight._start_at(flight.current_spawn).origin if not flight.spawns.is_empty()
				else flight.drone.global_position), PROTECTED])


func _make_beam(i: int) -> MeshInstance3D:
	var beam := MeshInstance3D.new()
	var shape := CylinderMesh.new()
	# Thin where it leaves the craft, so that its own pilot sees a line
	# running to the crosshair and not a wall of light before the lens.
	shape.top_radius = 0.012
	shape.bottom_radius = 0.007
	shape.height = 1.0
	shape.radial_segments = 6
	shape.rings = 0
	beam.mesh = shape
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = Hud.COLORS[i].lerp(Color.WHITE, 0.4)
	glow.emission_enabled = true
	glow.emission = Hud.COLORS[i]
	glow.emission_energy_multiplier = 4.0
	beam.material_override = glow
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam.add_to_group("no_collision")
	beam.visible = false
	add_child(beam)
	return beam


## The beam, from just under the lens to where the ray ended.
func _show_beam(beam: MeshInstance3D, from: Vector3, along: Vector3, length: float, eye: Basis) -> void:
	var start := from + along * BEAM_AHEAD - eye.y * BEAM_BELOW
	var end := from + along * maxf(length, BEAM_AHEAD + 0.2)
	var way := end - start
	var up := way.normalized()
	var side := up.cross(Vector3.RIGHT if absf(up.x) < 0.9 else Vector3.UP).normalized()
	beam.global_transform = Transform3D(Basis(side, up * way.length(), side.cross(up)), (start + end) * 0.5)
	beam.visible = true


# --- The chase ----------------------------------------------------------------

func _run_chase(dt: float) -> void:
	_role_shown = maxf(0.0, _role_shown - dt)
	if state != RUNNING or not (released[0] and released[1]):
		return
	var lead: Node3D = flights[leader].drone
	var chaser: Node3D = flights[1 - leader].drone
	if not lead.is_on_ground() and not chaser.is_on_ground() \
			and lead.global_position.distance_to(chaser.global_position) <= chase_distance:
		held[1 - leader] += dt
	turn_left -= dt
	if lead.get_height() > 1.0 and not lead.is_on_ground():
		_leader_flew = true
	if turn_left <= 0.0 or (_leader_flew and lead.is_on_ground()):
		_change_over()


## The turn is over: the other leads, or after the last turn it is decided.
func _change_over() -> void:
	turn += 1
	if turn >= 2 * chase_turns:
		_end(2 if absf(held[0] - held[1]) < 0.05 else (0 if held[0] > held[1] else 1))
		return
	leader = 1 - leader
	turn_left = chase_seconds
	_leader_flew = false
	_role_shown = 2.0
	for i in 2:
		_play(i, "go")


# --- Sound --------------------------------------------------------------------

func _make_sounds(i: int) -> void:
	var bus := "Player%d" % (i + 1)
	var made := {
		"beep": _tone([[660.0, 660.0, 0.12]]),
		"go": _tone([[1320.0, 1320.0, 0.35]]),
		"ray": _tone([[2400.0, 500.0, 0.11]], 0.5),
		"hit": _tone([[1760.0, 1760.0, 0.05], [2640.0, 2640.0, 0.08]]),
		"shield": _tone([[420.0, 420.0, 0.09]]),
		"hurt": _tone([[190.0, 90.0, 0.22]], 1.4),
		"kill": _tone([[880.0, 880.0, 0.08], [1320.0, 1320.0, 0.08], [1760.0, 1760.0, 0.14]]),
		"win": _tone([[660.0, 660.0, 0.12], [880.0, 880.0, 0.12], [1320.0, 1320.0, 0.3]]),
		"lost": _tone([[440.0, 440.0, 0.15], [330.0, 330.0, 0.3]]),
	}
	for key: String in made:
		if AudioServer.get_bus_index(bus) >= 0:
			(made[key] as AudioStreamPlayer).bus = bus
	_sounds[i] = made


func _play(i: int, what: String) -> void:
	(_sounds[i][what] as AudioStreamPlayer).play()


## A run of notes, each sliding from one pitch to another:
## [[from, Hz; to, Hz; length, s], ...], at `loud` times the usual.
func _tone(notes: Array, loud := 1.0) -> AudioStreamPlayer:
	const RATE := 22050
	var data := PackedByteArray()
	for note: Array in notes:
		var count := int(RATE * float(note[2]))
		var phase := 0.0
		for k in count:
			# Fade each note in and out, or it clicks.
			var envelope := minf(1.0, minf(k, count - k) / (RATE * 0.008))
			phase += TAU * lerpf(note[0], note[1], float(k) / count) / RATE
			var sample := clampi(int(8000.0 * loud * envelope * sin(phase)), -32000, 32000)
			data.append(sample & 0xFF)
			data.append((sample >> 8) & 0xFF)
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.data = data
	var player := AudioStreamPlayer.new()
	player.stream = stream
	add_child(player)
	return player
