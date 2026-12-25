extends Node3D
## A tow flight as it is drawn (main.gd flies it, the `Drone` node's
## `set_tow`): both craft, the line between their hooks, a mark where the
## glider's program lands it, and the lines of the readout.
##
## The `Drone` node is whichever craft the pilot is with, and changes over
## when they do (Tab): so neither model is its child. Both stand in the
## world here and are put where their craft are every frame; main.gd's
## `model` is the one the pilot is with, which its cameras look from.
##
## With two pilots on a split screen (`two`: one tows, one is towed) there
## is still one of these, player 1's: `drone` is player 1's craft and
## `second` player 2's `Drone` node, which is the other craft (`Drone.
## ride_tow`). Player 2's main.gd has the same node as its `tow` and asks
## it for its own craft, model and readout (`craft_of`, `model_of`,
## `readout`, each given the main.gd asking).

## How thick the line is drawn, m: thicker than a tow line is (2 mm), to be
## seen at all from the other end of it.
const LINE_RADIUS := 0.012
const LINE_COLOUR := Color(1.0, 0.55, 0.1)
const SPOT_COLOUR := Color(1.0, 0.85, 0.2, 0.7)
## The mark on the landing spot: a disc this far across, and a pole.
const SPOT_RADIUS := 4.0
const SPOT_POLE := 5.0

var main: Node
var drone: Drone
## Two pilots, one with each craft; and player 2's main.gd and `Drone`
## once they are there (`seat_second`).
var two := false
var second_main: Node
var second: Drone
## The models, by "tug" and "glider", and where each one's hook is on it.
var models := {}
var hooks := {}
## Which the pilot was with at the last frame.
var active := ""
var _line: MeshInstance3D
var _spot: Node3D
var _state := {}
## The towed craft's airframe.
var _glider := ""
## While a replay shows the flight on a split screen (replay.gd): what the
## line is at the moment shown, "attached", "released" or "broken". The
## craft are then where their recordings have them, and the line with them.
var shown_line := ""


## Build both craft with main.gd's own builder. (A `Drone` that never
## enters the tree flies nothing, and says what its airframe is made of.)
func setup(main_node: Node, drone_node: Drone, tug: String, glider: String) -> void:
	main = main_node
	drone = drone_node
	_glider = glider
	top_level = true
	for which: Array in [["tug", tug], ["glider", glider]]:
		var donor: Drone = Drone.new()
		donor.set_airframe(which[1])
		models[which[0]] = main.build_model(donor, self)
		hooks[which[0]] = donor.get_tow_hook()
		donor.free()
	_line = new_line()
	add_child(_line)
	_spot = new_spot()
	add_child(_spot)
	update()


## The line as it is drawn: a thin cylinder a metre long, to be laid from
## hook to hook (`lay_line`). For a replay too (replay.gd).
static func new_line() -> MeshInstance3D:
	var line := CylinderMesh.new()
	line.top_radius = LINE_RADIUS
	line.bottom_radius = LINE_RADIUS
	line.height = 1.0
	line.radial_segments = 6
	line.rings = 1
	var paint := StandardMaterial3D.new()
	paint.albedo_color = LINE_COLOUR
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var node := MeshInstance3D.new()
	node.mesh = line
	node.material_override = paint
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node


## Lay `line` from `a` to `b`, or put it away where it is not `attached`
## (or has no length to speak of).
static func lay_line(line: MeshInstance3D, a: Vector3, b: Vector3, attached: bool) -> void:
	line.visible = attached and a.distance_to(b) > 0.05
	if line.visible:
		var along := (b - a).normalized()
		var side := along.cross(Vector3.UP if absf(along.y) < 0.99 else Vector3.RIGHT).normalized()
		line.global_transform = Transform3D(Basis(side, along * a.distance_to(b), side.cross(along)), 0.5 * (a + b))


## The mark on the landing spot: a disc and a pole.
static func new_spot() -> Node3D:
	var spot := Node3D.new()
	var mark := StandardMaterial3D.new()
	mark.albedo_color = SPOT_COLOUR
	mark.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mark.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var disc := CylinderMesh.new()
	disc.top_radius = SPOT_RADIUS
	disc.bottom_radius = SPOT_RADIUS
	disc.height = 0.04
	var pole := CylinderMesh.new()
	pole.top_radius = 0.05
	pole.bottom_radius = 0.05
	pole.height = SPOT_POLE
	for part: Array in [[disc, 0.03], [pole, 0.5 * SPOT_POLE]]:
		var piece := MeshInstance3D.new()
		piece.mesh = part[0]
		piece.material_override = mark
		piece.position.y = part[1]
		piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		spot.add_child(piece)
	return spot


## The model of the craft the pilot is with.
func active_model() -> Node3D:
	return models[active] if models.has(active) else models["tug"]


## Player 2 of a tow with two pilots has arrived: their main.gd, and their
## `Drone`, which is the craft player 1 is not with.
func seat_second(main_node: Node, drone_node: Drone) -> void:
	second_main = main_node
	second = drone_node


## The craft `of` (a main.gd) flies or watches, "tug" or "glider": player
## 2's is the one player 1 is not with.
func craft_of(of: Node = null) -> String:
	if of != null and of == second_main:
		return "glider" if active == "tug" else "tug"
	return active if active != "" else "tug"


## The craft at the other end of the line from `of`'s.
func other_of(of: Node = null) -> String:
	return "glider" if craft_of(of) == "tug" else "tug"


## The model of `of`'s craft.
func model_of(of: Node = null) -> Node3D:
	return models[craft_of(of)]


## `of`'s `Drone` node.
func drone_of(of: Node = null) -> Drone:
	return second if of != null and of == second_main else drone


## Every frame, after the `Drone` node has moved: both craft where they
## are, the line between them, and whether the pilot has changed over.
## True on the frame they did.
func update(delta := 0.0) -> bool:
	_state = drone.get_tow()
	if shown_line != "":
		_state["line"] = shown_line
	# (Before the sim's first step it has nothing to say: the pilot is
	# with the craft the node was set up as.)
	var now: String = _state.get("active", active if active != "" else ("glider" if drone.get_airframe() == _glider else "tug"))
	var changed := now != active
	active = now
	var other := "glider" if active == "tug" else "tug"
	var mine: Node3D = models[active]
	var theirs: Node3D = models[other]
	mine.global_transform = drone.global_transform
	mine.update(drone.get_rotor_speeds(), delta)
	mine.set_surfaces(drone.get_surfaces())
	if second and second.is_inside_tree():
		# Two pilots: the other craft is player 2's node.
		theirs.global_transform = second.global_transform
		theirs.update(second.get_rotor_speeds(), delta)
		theirs.set_surfaces(second.get_surfaces())
	elif _state.has("companion"):
		theirs.global_transform = _state["companion"]
		theirs.update(_state["companion_rotor_speeds"], delta)
		theirs.set_surfaces(_state["companion_surfaces"])
	else:
		# Before the first step: behind the tug, as it will stand.
		theirs.global_transform = drone.global_transform.translated_local(Vector3(0.0, 0.0, 20.0 if other == "glider" else -20.0))
	# The line from hook to hook, as the models stand (a frame's worth
	# newer than the sim's own word on where the hooks are).
	var a: Vector3 = models["tug"].global_transform * (hooks["tug"] as Vector3)
	var b: Vector3 = models["glider"].global_transform * (hooks["glider"] as Vector3)
	var attached: bool = _state.get("line", "attached") == "attached"
	# The line let go or broken, a release that can open is open.
	for craft: Node3D in models.values():
		craft.set_release(not attached)
	lay_line(_line, a, b, attached)
	if _state.has("spot"):
		_spot.global_position = _state["spot"]
	return changed


## Where the glider's program lands it.
func spot() -> Vector3:
	return _state.get("spot", Vector3.ZERO)


## Whether the line is still made fast: "attached", "released" or "broken".
func line() -> String:
	return _state.get("line", "attached")


## Hand the craft the pilot is with to its program, or take it back
## (with two pilots, `of`'s own craft). Says which it now is.
func toggle_autonomous(of: Node = null) -> bool:
	var craft := craft_of(of)
	var on: bool = not _state.get(craft + "_autonomous", false)
	drone_of(of).set_tow_autonomous(craft, on)
	return on


## Whether a program flies `craft` now.
func flies_itself(craft: String) -> bool:
	return _state.get(craft + "_phase", "pilot") != "pilot"


## The readout's lines: the line, and what each craft is doing. With two
## pilots, as `of` (a main.gd) reads it in its half of the screen.
func readout(of: Node = null) -> String:
	if _state.is_empty():
		return ""
	if two:
		return _readout_for_two(of)
	var line_text := "ON TOW  %2.0f N of %2.0f N" % [_state["tension"], _state["weak_link"]]
	if _state["line"] == "released":
		line_text = "RELEASED"
	elif _state["line"] == "broken":
		line_text = "LINE BROKEN (weak link, %2.0f N)" % _state["weak_link"]
	var who := []
	for craft: String in ["tug", "glider"]:
		var phase: String = _state[craft + "_phase"]
		who.append("%s%s: %s" % ["> " if craft == active else "", craft, "you" if phase == "pilot" else phase])
	# What the programs would fly into, looked for before they set off
	# (`TowFlight::survey`): the tug's program then stays on the ground.
	var blocked: String = _state.get("blocked", "")
	if blocked != "":
		line_text = "%s\n%s" % [blocked.to_upper(), line_text]
	# Short lines: a long one runs into the flight readout in the top left corner.
	return "%s\n%s   |   %s\nTab change craft, F5 release, F10 %s" % [line_text, who[0], who[1],
			"take it over" if _state.get(active + "_autonomous", false) else "let it fly itself"]


## The line's own line of the readout.
func _line_text() -> String:
	if _state["line"] == "released":
		return "RELEASED"
	if _state["line"] == "broken":
		return "LINE BROKEN (weak link, %2.0f N)" % _state["weak_link"]
	return "ON TOW  %2.0f N of %2.0f N" % [_state["tension"], _state["weak_link"]]


## Half a screen wide at the most, and its own craft first: the line, who
## is at each end of it, and the keys.
func _readout_for_two(of: Node) -> String:
	var mine := craft_of(of)
	var theirs := other_of(of)
	var other_player := 1 if of != null and of == second_main else 2
	var line_text := _line_text()
	# What the programs would fly into is their business: said only while
	# one of them flies a craft (a tug flown by hand goes where it likes).
	var blocked: String = _state.get("blocked", "")
	if blocked != "" and (flies_itself("tug") or flies_itself("glider")):
		line_text = "%s\n%s" % [blocked.to_upper().replace(": ", ":\n"), line_text]
	var me := "YOU: %s" % mine
	if flies_itself(mine):
		me += " (itself: %s)" % _state[mine + "_phase"]
	var them := "PLAYER %d: %s" % [other_player, theirs]
	if flies_itself(theirs):
		them += " (itself: %s)" % _state[theirs + "_phase"]
	return "%s\n%s\n%s\n%sF10 %s" % [line_text, me, them, "F5 release, " if _state["line"] == "attached" else "",
			"take it back" if _state.get(mine + "_autonomous", false) else "let it fly itself"]


## Why the tug's program will not set off, or "" when its way is clear.
func blocked() -> String:
	return _state.get("blocked", "")
