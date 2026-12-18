extends SceneTree
## Citadel v2's woodwork (maps/citadel_v2_woodwork.gd), headless:
##   godot --headless --path godot -s tests/woodwork_test.gd
## Its saved scene loads with v2, every kit piece in it stands where it was
## put (a multimesh's transforms set one by one are not kept by the headless
## renderer, so a build run --headless once saved none), it has drawn
## things, each with a surface from the texture arrays made into fab, and
## something solid, and kit_lod.gd knows its layers. Skipped
## where v2's copies of the kits (maps/citadel_v2/fab, not in the
## repository) are not there. Quits with 1 if a check failed.

const FAB := "res://maps/citadel_v2/fab/"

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
	var KitLod: GDScript = load("res://maps/kit_lod.gd")
	_check("kit_lod.gd sets up its kit pieces with v2's props", (KitLod.PROP_LAYERS as Array).has("Woodwork/Kit"))
	_check("kit_lod.gd fades its other things as clutter", (KitLod.CLUTTER as Array).has("Woodwork"))
	var v2: Node = (load("res://maps/citadel_v2.tscn") as PackedScene).instantiate()
	var woodwork := v2.get_node_or_null("Dressing/Woodwork")
	_check("v2 has it, as Dressing/Woodwork", woodwork != null and woodwork.get_child_count() > 0)
	if woodwork == null or woodwork.get_child_count() == 0:
		v2.free()
		quit(1)
		return
	var kit := woodwork.get_node_or_null("Kit")
	var pieces := 0
	var empty := 0
	var not_fab := 0
	if kit:
		for mmi: MultiMeshInstance3D in kit.get_children():
			var mm := mmi.multimesh
			if not mm.mesh.resource_path.begins_with(FAB):
				not_fab += 1
			var f := mm.buffer
			for i in mm.instance_count:
				pieces += 1
				var n := i * 12
				if f.size() < n + 12 or Vector3(f[n], f[n + 4], f[n + 8]).length() < 0.01:
					empty += 1
	_check("its kit pieces stand where they were put", kit != null and pieces > 0 and empty == 0, "(%d pieces, %d without a place)" % [pieces, empty])
	_check("its kit pieces are v2's copies", not_fab == 0, "(%d not)" % not_fab)
	var drawn := 0
	var plain := 0
	var Woodwork: GDScript = load("res://maps/citadel_v2_woodwork.gd")
	var layers: int = (Woodwork.SURFACES as Array).size()
	var materials := {}
	for group in woodwork.get_children():
		if String(group.name).begins_with("Things"):
			_check("%s is not solid" % group.name, group.is_in_group("no_collision"))
			for mmi: MultiMeshInstance3D in group.get_children():
				var mm := mmi.multimesh
				drawn += mm.instance_count
				materials[mm.mesh.surface_get_material(0)] = true
				# 20 floats a thing (transform, colour, custom): custom.a is
				# 1 + its surface, 0 for a plain colour.
				var f := mm.buffer
				for i in mm.instance_count:
					var a := f[i * 20 + 19]
					if a < 0.5 or a > layers + 0.5:
						plain += 1
	_check("it has drawn things", drawn > 1000, "(%d)" % drawn)
	_check("each drawn thing has a surface (wood, iron, cloth...)", plain == 0, "(%d without)" % plain)
	var textured := materials.size() > 0
	for m: Variant in materials:
		var sm := m as ShaderMaterial
		if sm == null or not sm.shader.resource_path.ends_with("woodwork.gdshader"):
			textured = false
			continue
		for name: String in ["albedo_layers", "normal_layers"]:
			var array := sm.get_shader_parameter(name) as Texture2DArray
			if array == null or array.get_layers() != layers or not array.resource_path.begins_with(FAB):
				textured = false
	_check("they are drawn with woodwork.gdshader and its surfaces (in fab, a layer each)", textured)
	var solid := woodwork.get_node_or_null("Solid") as MeshInstance3D
	_check("something of it is solid (hidden, a collider)", solid != null and not solid.visible and not solid.is_in_group("no_collision")
			and solid.mesh != null and solid.mesh.get_faces().size() > 1000, "(%d triangles)" % (solid.mesh.get_faces().size() / 3 if solid and solid.mesh else 0))
	v2.free()
	print("%d failed" % _failed)
	quit(1 if _failed > 0 else 0)
