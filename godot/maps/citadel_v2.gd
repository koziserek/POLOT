extends Node3D
## Citadel v2: the citadel as a fixed scene.
##
## `citadel_v2.tscn` is the city that `citadel.gd` and the `citadel_*.gd`
## scripts build when `citadel.tscn` loads, built once and saved
## (`tools/bake_citadel_v2.gd`): every wall, house, tree and prop is a node
## of the scene, and the meshes are files in `maps/citadel_v2/`. Nothing is
## generated when it loads, so what is changed in the Godot editor (a house
## moved, a wall taken out) stays changed.
##
## Its race tracks are stored in it too, under "Courses": the map's own lap
## ("classic") and each of the ten tracks of `tracks.gd` in each gate size,
## one Marker3D per gate. `tracks.gd` uses them as they stand instead of
## laying the track out again, so moving a building never moves a gate;
## moving a gate's marker moves the gate. `tools/check_citadel_v2_courses.gd`
## reports any gate that something now stands in.
##
## The bought kits' pieces are in it too, as nodes like the rest, but what
## they are made of (meshes, materials, textures) is copied into
## `maps/citadel_v2/fab/`, which is kept out of the repository as the kits
## are: without that folder v2 does not open, and the start screen does not
## offer it (`menu.gd`, NEEDS). A release build ships the folder.
##
## What this script still does at run time: the lap when `race_course` is
## on, the grass and flowers scattered round the camera, and the house
## lamps at dusk.

const Kit := preload("res://maps/course_kit.gd")
const SunShadow := preload("res://maps/sun_shadow.gd")
const TreeImpostors := preload("res://maps/tree_impostors.gd")
const Props := preload("res://maps/citadel_v2_props.gd")

## Add the race lap (start arch and gates), from "Courses/classic".
@export var race_course := false

var _lamp_mats: Array[ShaderMaterial] = []
var _sun: DirectionalLight3D
var _lamp := -1.0


func _ready() -> void:
	set_meta("view_distance", 60000.0)
	# The sun's shadow as on the other citadels (sun_shadow.gd): its ranges
	# and biases are set here, over what the scene's Sun has; its direction,
	# colour and strength are the scene's.
	var sun := get_node_or_null("Sun") as DirectionalLight3D
	if sun:
		SunShadow.apply(sun, sun.directional_shadow_max_distance)
	if race_course:
		_build_course()
	# The woodwork (maps/citadel_v2_woodwork.gd): POLOT_NO_WOODWORK=1 leaves
	# it out, drawn and solid, to compare.
	var woodwork := get_node_or_null("Dressing/Woodwork")
	if woodwork and OS.has_environment("POLOT_NO_WOODWORK"):
		woodwork.get_parent().remove_child(woodwork)
		woodwork.queue_free()
	# The outer wall in the kit's ashlar, dark (rampart_stone.gd); before
	# kit_lod.gd gives the kit houses' materials faded copies.
	preload("res://maps/rampart_stone.gd").apply(get_node_or_null("Dressing"))
	# Spray at the waterfall's foot (not in the stored scene).
	var falls := get_node_or_null("Waterworks/Falling_water") as MeshInstance3D
	if falls and falls.mesh and falls.material_override is ShaderMaterial:
		var spray := preload("res://maps/waterfall_spray.gd")
		var noise: Texture2D = (falls.material_override as ShaderMaterial).get_shader_parameter("noise_tex")
		falls.get_parent().add_child(spray.make(falls.transform * spray.foot_of(falls.mesh, preload("res://maps/citadel_water.gd").FACE_X), noise))
	# The bought kits' pieces drawn by distance (cross-faded, baked per
	# square of ground as the map loads): kit_lod.gd.
	preload("res://maps/kit_lod.gd").apply(get_node_or_null("Dressing"))
	# To try: the trees of the land casting shadows from their two nearer
	# levels only (to 480 m; see vegetation.gd SHADOW_LEVELS).
	var trees := get_node_or_null("Vegetation/Trees")
	if trees and OS.has_environment("POLOT_NEAR_TREE_SHADOWS"):
		for node in trees.get_children():
			if node is GeometryInstance3D and int(node.get_meta("level", -1)) >= 2:
				(node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The grass and flowers round the camera are scattered as it moves, as on
	# the other citadels (citadel_plants.gd): not saved.
	var cover: Node3D = preload("res://maps/citadel_plants.gd").new()
	cover.name = "Ground_cover"
	add_child(cover)
	cover.grow_cover($Model, get_meta("no_cover", []))
	# On the terrain where it rises over the plain (maps/citadel_v2/terrain/).
	var terrain := get_node_or_null("Terrain3D")
	if terrain and terrain.has_method("lift_cover"):
		terrain.lift_cover(cover)
	# The bought trees far away: pictures of themselves (tree_impostors.gd);
	# POLOT_NO_IMPOSTORS=1 keeps them whole, to compare.
	var kit_trees := get_node_or_null("Dressing/Kit_trees") as Node3D
	if kit_trees and OS.get_environment("POLOT_NO_IMPOSTORS") == "":
		var far_trees := TreeImpostors.new()
		far_trees.name = "Kit_trees_far"
		far_trees.trees = kit_trees
		kit_trees.get_parent().add_child(far_trees)
	# The scenery props (citadel_v2_props.gd: flags, smoke, birds, fires,
	# the garrison's gear on the walls and the rest), before the lamps are
	# looked for: their fires and lanterns are lit with the houses'.
	# POLOT_PROPS names the families to make, to compare; `none` for none.
	Props.apply(self)
	var seen := {}
	for node in find_children("*", "GeometryInstance3D", true, false):
		var mats: Array = [(node as GeometryInstance3D).material_override]
		if node is MultiMeshInstance3D and (node as MultiMeshInstance3D).multimesh and (node as MultiMeshInstance3D).multimesh.mesh:
			var mesh: Mesh = (node as MultiMeshInstance3D).multimesh.mesh
			for s in mesh.get_surface_count():
				mats.append(mesh.surface_get_material(s))
		elif node is MeshInstance3D and (node as MeshInstance3D).mesh:
			var mesh: Mesh = (node as MeshInstance3D).mesh
			for s in mesh.get_surface_count():
				mats.append(mesh.surface_get_material(s))
		for mat in mats:
			if mat is ShaderMaterial and not seen.has(mat):
				seen[mat] = true
				var names := {}
				for uniform: Dictionary in (mat as ShaderMaterial).shader.get_shader_uniform_list(true):
					names[uniform["name"]] = true
				if names.has("lamp"):
					_lamp_mats.append(mat)


func _process(_delta: float) -> void:
	var lamp := _lamp_level()
	if is_nan(lamp) or is_equal_approx(lamp, _lamp):
		return
	_lamp = lamp
	for mat in _lamp_mats:
		mat.set_shader_parameter("lamp", lamp)


## Everything solid is in `drone` now (main.gd): it is also who knows the
## wind, which the map is not told. The props take it from there.
func colliders_ready(drone: Object) -> void:
	Props.follow_wind(self, drone)


## How far the house lamps are lit, 0 to 1 (NAN: not known yet): they come
## on as the sun goes down (as citadel_clutter.gd does). The night map
## (citadel_v2_night.gd) keeps them lit.
func _lamp_level() -> float:
	if _sun == null:
		_sun = find_child("Sun", true, false) as DirectionalLight3D
		if _sun == null:
			return NAN
	return 1.0 - smoothstep(3.0, 14.0, rad_to_deg(asin(clampf(_sun.global_basis.z.y, -1.0, 1.0))))


## The lap of citadel.gd's `course_layout`, from its stored markers: each
## has the metadata `kind` (arch, gate or high).
func _build_course() -> void:
	var stored := get_node_or_null("Courses/classic")
	if stored == null:
		return
	var markers := stored.get_children()
	var course := Node3D.new()
	course.name = "Course"
	add_child(course)
	var number := 0
	for i in markers.size():
		var marker := markers[i] as Node3D
		var piece := Node3D.new()
		course.add_child(piece)
		piece.transform = marker.transform
		var color := Kit.lap_color(float(i) / markers.size())
		match String(marker.get_meta("kind", "gate")):
			"arch":
				Kit.arch(piece, 7.0, 4.5)
			"gate":
				number += 1
				Kit.gate(piece, color, 0.0, number, 5.0, 4.0)
			"high":
				number += 1
				Kit.gate(piece, color, 4.0, number, 5.0, 4.0)
