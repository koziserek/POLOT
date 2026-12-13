extends "film_base.gd"
## A few seconds to prove the rig: a sweep over the citadel, then the racer
## taking off in the valley seen from behind.
func shoot() -> void:
	await open("res://maps/citadel.tscn", "racer", "builtin", "morning")
	readouts(false, false, false)
	caption("The citadel")
	roll()
	await fly_camera([Vector3(700, 120, 300), Vector3(640, 90, 120)], [Vector3(0, 120, 0), Vector3(0, 110, 0)], 1.5)
	cut()
	await open("res://maps/valley.tscn", "racer", "builtin")
	readouts(true, false, false)
	main.call("_set_view", 1)
	caption("Built-in flight controller")
	var ok: bool = await arm()
	print("film: armed ", ok)
	roll()
	sticks(0.7)
	await seconds(1.5)
	print("film: height after 1.5 s of 70 % throttle: ", drone.position.y)
	cut()
