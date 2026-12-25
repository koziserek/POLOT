extends RefCounted
## A pilot for tests: flies a multirotor round its course by doing what the
## flight director (flight_director.gd) says, in angle mode, where a stick
## at its end is 30 degrees of bank. Slow and safe, not fast.

## Take `flight` (main.gd) in hand: scripted, levelled, the director on.
static func take(flight: Node) -> void:
	flight.scripted = true
	flight.director_on = true
	flight.drone.set_flight_mode(2)


## One frame's sticks for `flight`.
static func steer(flight: Node) -> void:
	var director: RefCounted = flight.director
	var drone: Node3D = flight.drone
	if director.source == director.NONE or director.throttle < 0.0:
		drone.set_sticks(drone.get_hover_throttle(), 0.0, 0.0, 0.0)
		return
	var ahead: Vector3 = -drone.global_basis.z
	var heading := rad_to_deg(atan2(ahead.x, -ahead.z))
	var turn := wrapf(director.heading - heading, -180.0, 180.0)
	drone.set_sticks(director.throttle, clampf(director.bank / 30.0, -1.0, 1.0), clampf(-director.pitch / 30.0, -1.0, 1.0),
			clampf(turn / 45.0, -1.0, 1.0))
