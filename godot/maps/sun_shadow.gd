extends RefCounted
## The sun's shadow on the maps with a long view, set up alike.
##
## Godot draws a sun's shadow in up to four ranges ahead of the camera, each
## its own shadow map and each covering about three times the ground of the
## one before. Three of the light's settings are applied per range, scaled by
## how much ground that range covers: `shadow_bias` (by the range's depth,
## and by `shadow_blur` and the soft-shadow quality too), `shadow_normal_bias`
## (by the size of its texels), and the soft edge (in its texels). What a
## point gets depends on which range it is in, so where two ranges meet,
## everything changes a little as that meeting point moves with the drone.
##
## The bias is what showed. It lifts each point towards the sun before the
## shadow map is asked, and with the settings the maps had (bias 0.2, blur
## 1.2) that was 1.9 m in the nearest range and 5.7 m in the next: the shadow
## of a wall or a house began metres from its foot out there, and grew in to
## its foot as the boundary, 52 m ahead, swept over it. Measured over a
## flight across the Citadel (a picture of each metre, every point followed
## back to where it was 25 m earlier): points passing that boundary changed
## twice as much as points that did not, and got darker.
##
## So: a bias of a quarter of that, a normal bias of 2 texels (it keeps
## surfaces the sun grazes clean of speckle), a narrower soft edge, and the
## nearest range reaching twice as far (its boundary passes at 104 m, where
## it is half the size on screen and the bias steps less). The bigger nearest
## range draws a little more into the shadow map: on Citadel v2 at 3840x2160,
## 10.4 ms on the graphics card instead of 10.17 (8,160 shadow draw calls
## instead of 7,040). A shadow map four times smaller or a shorter reach
## measured no cheaper.

## Shadows reach `reach` m from the camera, in four ranges. `simple`: two
## ranges reaching `reach` (for weaker graphics cards).
static func apply(sun: DirectionalLight3D, reach: float, simple := false) -> void:
	sun.shadow_enabled = true
	# No widening of the edge with the distance from what casts it: that is
	# worked out apart for each range too, and jumps where two meet.
	sun.light_angular_distance = 0.0
	sun.shadow_blur = 1.0
	sun.shadow_bias = 0.05
	sun.shadow_normal_bias = 2.0
	sun.directional_shadow_max_distance = reach
	# Each range melts into the next over its last tenth.
	sun.directional_shadow_blend_splits = true
	if simple:
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		sun.directional_shadow_split_1 = 0.15
	else:
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
		sun.directional_shadow_split_1 = 0.08
		sun.directional_shadow_split_2 = 0.22
		sun.directional_shadow_split_3 = 0.5
