extends RefCounted
## Where the game is seen from: the flight's one camera, or each player's
## on a split screen (split.gd puts their viewports in the group `VIEWS`).
## For maps that make things near the camera only.

const VIEWS := "player_views"


static func of(node: Node) -> PackedVector3Array:
	var eyes := PackedVector3Array()
	var views := node.get_tree().get_nodes_in_group(VIEWS)
	if views.is_empty():
		views = [node.get_viewport()]
	for view: Viewport in views:
		var camera := view.get_camera_3d()
		if camera:
			eyes.append(camera.global_position)
	return eyes
