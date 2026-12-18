extends "res://tools/bench.gd"
## A fly-in as a sequence of pictures, to look for things appearing out of
## nowhere: the game as `bench.gd` sets it up (main.tscn, the racer's
## on-board camera, the flight display), the camera carried along a fixed
## path in equal steps, one picture per step, however long each frame takes.
##
##     godot --path godot --resolution 3840x2160 -s tools/flyin.gd -- \
##         --map=res://maps/citadel_v2.tscn --out=/some/dir [--step=6] [--path=east]
##         [--from=M] [--to=M] [--every=N]
##
## Paths (Citadel maps): `east`, from 1.4 km out over the fields, in over
## the barbican and the main gate and along the outer wall (the start of
## bench.gd's `walls`); `high`, from 2 km out at 300 m, down towards the
## keel. `--step` is metres between pictures; `--settle=3` frames are drawn
## at each place before its picture is taken.

const FLY_PATHS := {
	"east": [Vector3(1400.0, 120.0, 80.0), Vector3(1100.0, 90.0, 70.0), Vector3(760.0, 50.0, 60.0), Vector3(620.0, 42.0, 15.0),
			Vector3(530.0, 38.0, 0.0), Vector3(485.0, 42.0, -2.0), Vector3(468.0, 56.0, -40.0), Vector3(455.0, 58.0, -110.0)],
	"high": [Vector3(2000.0, 300.0, 400.0), Vector3(1400.0, 260.0, 250.0), Vector3(900.0, 220.0, 100.0), Vector3(600.0, 200.0, 30.0)],
}


func _run() -> void:
	await process_frame
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var Settings = load("res://settings.gd")
	Settings.from_menu = false
	_main = load(MAIN).instantiate()
	_main.set("scripted", true)
	root.add_child(_main)
	_drone = _main.get("drone")
	_camera = _main.get("camera")
	_map = _find_map()
	var osd: Control = _main.get("osd")
	osd.mode = int(_args.get("hud", "3"))
	_main.call("_show_flight", true)
	var out: String = _args.get("out", "user://flyin")
	DirAccess.make_dir_recursive_absolute(out)
	var name: String = _args.get("path", "east")
	var path := {"mode": "fly", "speed": 1.0, "look_down": 8.0, "points": FLY_PATHS[name]}
	var pilot := Pilot.new()
	pilot.drone = _drone
	pilot.camera = _camera
	pilot.vp = root.get_viewport_rid()
	pilot.process_priority = 1000
	pilot.clock = Clock.new()
	_main.add_child(pilot.clock)
	_main.add_child(pilot)
	# Held still (pace 0); moved by hand, a step at a time.
	pilot.begin(path, false, 0.0)
	var step := float(_args.get("step", "6"))
	var settle := int(_args.get("settle", "3"))
	# Once along at speed to warm up (shaders, ground cover).
	var length: float = pilot._duration()
	for i in int(length / 40.0):
		pilot._t = i * 40.0
		await process_frame
	# `--from` and `--to` (m along the path): only that stretch; `--every=N`:
	# a picture of every Nth step only (steps of a third of a metre and one
	# frame each are about flying at 20 m/s, 60 frames a second, as FSR 2 and
	# the like see it).
	var k := 0
	var n := 0
	var every := maxi(int(_args.get("every", "1")), 1)
	var along := float(_args.get("from", "0"))
	length = minf(length, float(_args.get("to", str(length))))
	while along < length:
		pilot._t = along
		for i in settle:
			await process_frame
		if n % every == 0:
			root.get_viewport().get_texture().get_image().save_jpg("%s/%s-%04d.jpg" % [out, name, k], 0.85)
			k += 1
		n += 1
		along += step
	print("FLYIN %d pictures of %s to %s" % [k, name, out])
	await _finish()
