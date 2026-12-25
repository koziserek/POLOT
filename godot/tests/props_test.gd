extends SceneTree
## Citadel v2's scenery props (maps/citadel_v2_props.gd), headless:
##   godot --headless --path godot -s tests/props_test.gd
## The stored list of places has every family, each in a sane number, and
## none of the besiegers' pieces; v2 loads with the props in it, each
## family drawn and none of it solid but the one hidden mesh "Solid";
## things stand on what is there (a sample of them, asked of v2's own
## colliders: not sunk, not floating, washing lines made fast at both
## ends); POLOT_PROPS picks families; a lower quality level leaves out only
## what cannot be hit. Skipped where v2's copies of the kits
## (maps/citadel_v2/fab, not in the repository) are not there: v2 does not
## open without them. Quits with 1 if a check failed.

const FAB := "res://maps/citadel_v2/fab/"
const Props := preload("res://maps/citadel_v2_props.gd")
const Quality := preload("res://quality.gd")
## How many places each family should have, at least and at most.
const RANGES := {
	"flags": [60, 200], "smoke": [150, 900], "birds": [15, 90], "fire": [60, 250], "laundry": [300, 2000], "street": [1500, 9000],
	"works": [5, 40], "mills": [8, 30], "fields": [40, 400], "boats": [10, 60], "siege": [60, 300],
}
## What stands on a floor or the ground with its own origin there, by
## family: a sample of each is looked at.
const STANDING := {
	"fire": ["brazier", "cresset", "beacon", "forge"],
	"siege": ["ballista", "bolt_rack", "bolt_store", "ball_store", "cauldron", "alarm_bell", "shelter", "fire_buckets", "water_barrels", "pavise", "mangonel", "stake_row", "cheval"],
	"street": ["butt", "firewood", "ladder", "handbarrow", "hatch", "trough", "block"],
	"works": ["crane", "lodge", "stone_blocks", "rubble_pile", "sawpit", "timber_stack", "trestle", "windlass"],
	"mills": ["post", "tower"],
	"fields": ["shed", "wain", "skeps", "dew_pond", "cross", "stone", "willow"],
	"flags": ["standing"],
}

var _failed := 0


func _check(what: String, ok: bool, detail := "") -> void:
	print("%s  %s %s" % ["ok  " if ok else "FAIL", what, detail])
	if not ok:
		_failed += 1


func _initialize() -> void:
	if not ResourceLoader.exists(FAB + "present.tres"):
		print("skipped: no %s (v2's copies of the kits)" % FAB)
		quit(0)
		return
	_run.call_deferred()


func _run() -> void:
	_check("the list of places is there", ResourceLoader.exists(Props.PLACES), Props.PLACES)
	if not ResourceLoader.exists(Props.PLACES):
		quit(1)
		return
	var places: Dictionary = (load(Props.PLACES) as Resource).get_meta("places", {})
	for family: String in Props.FAMILIES:
		var count: int = (places.get(family, []) as Array).size()
		var range: Array = RANGES[family]
		_check("%s: places in a sane number" % family, count >= int(range[0]) and count <= int(range[1]), "(%d, wanted %d to %d)" % [count, range[0], range[1]])
	var kinds := {}
	for e: Array in places.get("siege", []):
		kinds[e[0]] = int(kinds.get(e[0], 0)) + 1
	var besiegers := 0
	for kind: String in ["siege_tower", "ram", "mantlet", "trebuchet", "battlement"]:
		besiegers += int(kinds.get(kind, 0))
	_check("siege: nothing of a besieger's (towers, rams, mantlets, trebuchets), no stand-in battlement", besiegers == 0, "(%d)" % besiegers)
	_check("siege: at most one engine of the garrison's own, and that on the barbican's roof", int(kinds.get("mangonel", 0)) <= 1, "(%d)" % int(kinds.get("mangonel", 0)))
	_check("siege: the defenders' gear is there", kinds.has("ballista") and kinds.has("hoarding") and kinds.has("cauldron") and kinds.has("stake_row") and kinds.has("cheval"), str(kinds.keys()))

	var v2: Node3D = (load("res://maps/citadel_v2.tscn") as PackedScene).instantiate()
	root.add_child(v2)
	await process_frame
	var props := v2.get_node_or_null("Props")
	_check("v2 loads with the props in it, as Props", props != null)
	if props == null:
		quit(1)
		return
	var loose := 0
	for family: String in Props.FAMILIES:
		var group := props.get_node_or_null(family.capitalize())
		var drawn := 0
		if group:
			for node in group.find_children("*", "MultiMeshInstance3D", true, false):
				drawn += (node as MultiMeshInstance3D).multimesh.instance_count
			if not group.is_in_group("no_collision"):
				loose += 1
		_check("%s is drawn" % family, drawn > 0, "(%d things)" % drawn)
	_check("no family's drawn things are solid", loose == 0)
	var solid := props.get_node_or_null("Solid") as MeshInstance3D
	var boxes: int = props.get_meta("solid_boxes", 0)
	_check("what is solid is one hidden mesh of boxes, a collider", solid != null and not solid.visible and not solid.is_in_group("no_collision")
			and solid.mesh != null and solid.mesh.get_faces().size() == boxes * 36 and boxes > 500, "(%d boxes)" % boxes)
	_check("the wind is handed on", props.get_node_or_null("Wind") != null and v2.has_method("colliders_ready"))

	# Everything solid in v2 but the props, as main.gd hands it to the drone:
	# asked where the props' feet are.
	var drone: Object = ClassDB.instantiate("Drone")
	_add_colliders(drone, v2)
	for family: String in STANDING:
		var looked := 0
		var wrong := 0
		var worst := ""
		var n := 0
		for e: Array in places.get(family, []):
			if not e[0] in STANDING[family]:
				continue
			n += 1
			if n % 3 != 0 and (places[family] as Array).size() > 60:
				continue
			var at: Vector3 = (e[1] as Transform3D).origin
			# How far over its foot what it stands on is: within 0.3 m over
			# and 0.4 m under. (A windmill's foot is at the lowest ground under
			# its four piers, on a hilltop: the top may stand 0.75 m over it.)
			var drop: float = drone.drop_below(at + Vector3.UP, 1.6)
			var over := 1.0 - drop
			looked += 1
			if drop < 0.0 or over < (-0.1 if family == "mills" else -0.4) or over > (0.75 if family == "mills" else 0.3):
				wrong += 1
				worst = "%s at %s (%.2f)" % [e[0], at, over if drop >= 0.0 else NAN]
		_check("%s: what stands on the ground stands on it" % family, looked > 0 and wrong == 0, "(%d looked at, %d sunk or floating %s)" % [looked, wrong, worst])
	var lines := 0
	var adrift := 0
	for e: Array in places.get("laundry", []):
		if e[0] != "line":
			continue
		lines += 1
		for end: Vector3 in [e[1], e[2]]:
			if drone.space_is_free(end, 0.75):
				adrift += 1
	_check("laundry: every line is made fast to a wall at both ends", lines > 0 and adrift == 0, "(%d lines, %d loose ends)" % [lines, adrift])
	var high := 0
	var plumes := 0
	for e: Array in places.get("smoke", []):
		plumes += 1
		var drop: float = drone.drop_below((e[1] as Vector3) + Vector3.UP * 0.5, 9.0)
		if drop < 0.0:
			high += 1
	_check("smoke: every plume has something under it (a chimney, a roof)", plumes > 0 and high == 0, "(%d plumes, %d in the air)" % [plumes, high])
	var sunk := 0
	var poles := 0
	for e: Array in places.get("flags", []):
		if e[0] != "pole":
			continue
		poles += 1
		# Its foot a little inside a roof's tip: nothing solid 1.5 m over it.
		if not drone.space_is_free((e[1] as Transform3D).origin + Vector3.UP * 1.5, 0.3):
			sunk += 1
	_check("flags: no pole is sunk in its roof", poles > 0 and sunk == 0, "(%d poles, %d sunk)" % [poles, sunk])
	drone.free()

	# The switch, and the quality levels: on a bare node, no map round it.
	var bare := Node3D.new()
	root.add_child(bare)
	OS.set_environment("POLOT_PROPS", "flags,smoke")
	var some := Props.apply(bare)
	var names := []
	if some:
		for child in some.get_children():
			names.append(String(child.name))
	_check("POLOT_PROPS=flags,smoke makes those two alone", some != null and names == ["Flags", "Smoke", "Solid", "Wind"], str(names))
	if some:
		some.free()
	OS.set_environment("POLOT_PROPS", "none")
	_check("POLOT_PROPS=none makes none", Props.apply(bare) == null)
	OS.unset_environment("POLOT_PROPS")
	Quality.choose("air")
	var light := Props.apply(bare)
	Quality.choose("high")
	var smoke_now := 0
	if light:
		for node in light.get_node("Smoke").find_children("*", "MultiMeshInstance3D", true, false):
			smoke_now += (node as MultiMeshInstance3D).multimesh.instance_count
	_check("the lowest quality level keeps everything solid and thins the rest", light != null and int(light.get_meta("solid_boxes", 0)) == boxes
			and smoke_now > 0 and smoke_now < plumes / 2, "(%d boxes, %d of %d plumes)" % [int(light.get_meta("solid_boxes", 0)) if light else 0, smoke_now, plumes])
	bare.free()
	v2.free()
	print("%d failed" % _failed)
	quit(1 if _failed > 0 else 0)


## main.gd's `_add_colliders`, leaving out the stored tracks' markers and
## the props themselves.
func _add_colliders(drone: Object, node: Node) -> void:
	if node.name == "Courses" or node.name == "Props":
		return
	if node.has_meta("ground_plane"):
		drone.add_ground_collider(node.get_meta("ground_plane"))
	if node.is_in_group("no_collision"):
		return
	for f: Dictionary in node.get_meta("collision_heightfields", []):
		drone.add_heightfield_collider(f["heights"], f["cols"], f["rows"], f["spacing"], f["origin"])
	if node is Node3D:
		var xf: Transform3D = node.global_transform
		if node.has_meta("collision_faces"):
			drone.add_mesh_collider(node.get_meta("collision_faces"), xf)
		elif node is MeshInstance3D and node.mesh:
			if node.mesh is BoxMesh:
				drone.add_box_collider(xf.orthonormalized(), node.mesh.size * xf.basis.get_scale())
			else:
				drone.add_mesh_collider(node.mesh.get_faces(), xf)
	for child in node.get_children():
		_add_colliders(drone, child)
