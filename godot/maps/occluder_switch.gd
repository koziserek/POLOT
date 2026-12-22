extends OccluderInstance3D
## Occlusion culling only where it pays (on the map's "Occluders" node).
##
## Testing what the occluders hide costs the CPU about half a millisecond a
## frame whatever they hide. Down among the walls and houses they hide
## thousands of things and save far more than that; from out on the fields,
## or from high over the city where everything is in view, they hide almost
## nothing. So the viewport's occlusion culling is on only while the camera
## is over `area` (x, z) and lower than `ceiling`.
## (On a split screen, each player's viewport by its own camera.)

const Eyes := preload("res://maps/eyes.gd")

## Where the occluders are (x, z), m.
@export var area := Rect2(-950.0, -560.0, 1560.0, 1120.0)
## Above this height the culling is off, m.
@export var ceiling := 200.0
## Leeway against switching back and forth at the edge, m.
const SLACK := 10.0

## Whether it is on, by viewport.
var _on := {}
@onready var _allowed: bool = ProjectSettings.get_setting("rendering/occlusion_culling/use_occlusion_culling", false)


func _process(_delta: float) -> void:
	var players := get_tree().get_nodes_in_group(Eyes.VIEWS)
	for vp: Viewport in (players if not players.is_empty() else [get_viewport()]):
		_switch(vp)


func _switch(vp: Viewport) -> void:
	var camera := vp.get_camera_3d()
	if camera == null:
		return
	var p := camera.global_position
	var margin := SLACK if _on.get(vp, true) else 0.0
	_on[vp] = area.grow(margin).has_point(Vector2(p.x, p.z)) and p.y < ceiling + margin
	var want: bool = _on[vp] and _allowed
	if vp.use_occlusion_culling != want:
		vp.use_occlusion_culling = want


func _exit_tree() -> void:
	# The viewport outlives the map: leave it as the project has it.
	get_viewport().use_occlusion_culling = _allowed
