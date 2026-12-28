extends SceneTree
## Run by quit_guard_test.gd in a process of its own, never by itself: the
## game quit while the engine still has low-priority background work
## queued, as the renderer has when it has pipelines to compile for a map
## it draws for the first time. Here the work is 300 waits of 20 ms, the
## engine's own code and none of the game's. Godot 4.7 then never ends
## (godotengine/godot#126038) unless the library lets the work finish first
## (`finish_background_work` in crates/godot/src/lib.rs).


func _initialize() -> void:
	for i in 300:
		WorkerThreadPool.add_task(Callable(OS, "delay_msec").bind(20), false)
	quit()
