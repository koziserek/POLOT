extends SceneTree
## Works out Citadel v2's occluders (maps/occluders.gd) from the scene as it
## stands and writes them to `maps/citadel_v2/occluders.res`, which
## `maps/citadel_v2/occluders.tscn` (an OccluderInstance3D, instanced in
## citadel_v2.tscn as "Occluders") uses. Rerun it after editing v2 by hand,
## so the occluders follow what was moved, added or taken away:
##
##   godot --headless --path godot -s res://tools/build_citadel_v2_occluders.gd
##
## Needs the Rust library built (it does the work). Only the occluder file
## is written: the scene itself is not touched.

const Occluders := preload("res://maps/occluders.gd")
const Works := preload("res://maps/citadel_works.gd")

const SCENE := "res://maps/citadel_v2.tscn"
const OUT := "res://maps/citadel_v2/occluders.res"
## The city and its hill (x, z), m.
const AREA := Rect2(-950.0, -560.0, 1560.0, 1120.0)


func _init() -> void:
	var started := Time.get_ticks_msec()
	var scene: Node3D = (load(SCENE) as PackedScene).instantiate()
	# Not the occluders it has now: they are not solid.
	var old := scene.get_node_or_null("Occluders")
	if old:
		scene.remove_child(old)
		old.free()
	var occluder := Occluders.build(scene, AREA, Works.lots())
	var err := ResourceSaver.save(occluder, OUT, ResourceSaver.FLAG_COMPRESS)
	print("occluders: wrote %s (%d triangles, %s) in %.1f s" % [OUT, occluder.indices.size() / 3, error_string(err), (Time.get_ticks_msec() - started) / 1000.0])
	scene.free()
	quit(0 if err == OK else 1)
