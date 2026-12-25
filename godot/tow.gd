extends Node3D
## A tow flight as it is drawn (main.gd flies it, the `Drone` node's
## `set_tow`): both craft, the line between their hooks, a mark where the
## glider's program lands it, and the lines of the readout.
##
## The `Drone` node is whichever craft the pilot is with, and changes over
## when they do (Tab): so neither model is its child. Both stand in the
## world here and are put where their craft are every frame; main.gd's
## `model` is the one the pilot is with, which its cameras look from.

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
	var line := CylinderMesh.new()
	line.top_radius = LINE_RADIUS
	line.bottom_radius = LINE_RADIUS
	line.height = 1.0
	line.radial_segments = 6
	line.rings = 1
	var paint := StandardMaterial3D.new()
	paint.albedo_color = LINE_COLOUR
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_line = MeshInstance3D.new()
	_line.mesh = line
	_line.material_override = paint
	_line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_line)
	_spot = Node3D.new()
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
		_spot.add_child(piece)
	add_child(_spot)
	update()


## The model of the craft the pilot is with.
func active_model() -> Node3D:
	return models[active] if models.has(active) else models["tug"]


## Every frame, after the `Drone` node has moved: both craft where they
## are, the line between them, and whether the pilot has changed over.
## True on the frame they did.
func update(delta := 0.0) -> bool:
	_state = drone.get_tow()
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
	if _state.has("companion"):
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
	_line.visible = attached and a.distance_to(b) > 0.05
	if _line.visible:
		var along := (b - a).normalized()
		var side := along.cross(Vector3.UP if absf(along.y) < 0.99 else Vector3.RIGHT).normalized()
		_line.global_transform = Transform3D(Basis(side, along * a.distance_to(b), side.cross(along)), 0.5 * (a + b))
	if _state.has("spot"):
		_spot.global_position = _state["spot"]
	return changed


## Where the glider's program lands it.
func spot() -> Vector3:
	return _state.get("spot", Vector3.ZERO)


## Whether the line is still made fast: "attached", "released" or "broken".
func line() -> String:
	return _state.get("line", "attached")


## Hand the craft the pilot is with to its program, or take it back.
## Says which it now is.
func toggle_autonomous() -> bool:
	var on: bool = not _state.get(active + "_autonomous", false)
	drone.set_tow_autonomous(active, on)
	return on


## The readout's lines: the line, and what each craft is doing.
func readout() -> String:
	if _state.is_empty():
		return ""
	var line_text := "ON TOW  %2.0f N of %2.0f N" % [_state["tension"], _state["weak_link"]]
	if _state["line"] == "released":
		line_text = "RELEASED"
	elif _state["line"] == "broken":
		line_text = "LINE BROKEN (weak link, %2.0f N)" % _state["weak_link"]
	var who := []
	for craft: String in ["tug", "glider"]:
		var phase: String = _state[craft + "_phase"]
		who.append("%s%s: %s" % ["> " if craft == active else "", craft, "you" if phase == "pilot" else phase])
	# Short lines: a long one runs into the flight readout in the top left corner.
	return "%s\n%s   |   %s\nTab change craft, F5 release, F10 %s" % [line_text, who[0], who[1],
			"take it over" if _state.get(active + "_autonomous", false) else "let it fly itself"]
