extends OccluderInstance3D
## Occlusion culling only where it pays (on the map's "Occluders" node).
##
## Testing what the occluders hide costs the CPU about half a millisecond a
## frame whatever they hide. Down among the walls and houses they hide
## thousands of things and save far more than that; from out on the fields,
## or from high over the city where everything is in view, they hide almost
## nothing. So the viewport's occlusion culling is on only while the camera
## is over `area` (x, z) and lower than `ceiling`.

## Where the occluders are (x, z), m.
@export var area := Rect2(-950.0, -560.0, 1560.0, 1120.0)
## Above this height the culling is off, m.
@export var ceiling := 200.0
## Leeway against switching back and forth at the edge, m.
const SLACK := 10.0

var _on := true
@onready var _allowed: bool = ProjectSettings.get_setting("rendering/occlusion_culling/use_occlusion_culling", false)


func _process(_delta: float) -> void:
	var vp := get_viewport()
	var camera := vp.get_camera_3d()
	if camera == null:
		return
	var p := camera.global_position
	var margin := SLACK if _on else 0.0
	_on = area.grow(margin).has_point(Vector2(p.x, p.z)) and p.y < ceiling + margin
	var want := _on and _allowed
	if vp.use_occlusion_culling != want:
		vp.use_occlusion_culling = want


func _exit_tree() -> void:
	# The viewport outlives the map: leave it as the project has it.
	get_viewport().use_occlusion_culling = _allowed
