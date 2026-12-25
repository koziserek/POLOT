extends SceneTree
## MeshMerge (the game's library) and the baking of kit_lod.gd, headless:
##   godot --headless --path godot -s tests/kit_lod_test.gd
## Prints each check and quits with 1 if any failed.

const KitLod := preload("res://maps/kit_lod.gd")

var _failed := 0


func _check(what: String, ok: bool, detail := "") -> void:
	print("%s  %s %s" % ["ok  " if ok else "FAIL", what, detail])
	if not ok:
		_failed += 1


## A unit quad in the XY plane facing +Z, plus a vertex no triangle uses.
func _quad() -> Dictionary:
	return {
		"vertex": PackedVector3Array([Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(1, 1, 0), Vector3(0, 1, 0), Vector3(9, 9, 9)]),
		"normal": PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK, Vector3.BACK, Vector3.BACK]),
		"tangent": PackedFloat32Array([1, 0, 0, 1, 1, 0, 0, 1, 1, 0, 0, 1, 1, 0, 0, 1, 1, 0, 0, 1]),
		"uv": PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), Vector2(5, 5)]),
		"index": PackedInt32Array([0, 1, 2, 0, 2, 3]),
	}


## Transforms as a MultiMesh buffer has them.
func _buffer(xforms: Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for xf: Transform3D in xforms:
		var b := xf.basis
		out.append_array([b.x.x, b.y.x, b.z.x, xf.origin.x, b.x.y, b.y.y, b.z.y, xf.origin.y, b.x.z, b.y.z, b.z.z, xf.origin.z])
	return out


func _initialize() -> void:
	if not ClassDB.class_exists("MeshMerge"):
		_check("MeshMerge is in the game's library (build it: cargo build -p polot-godot)", false)
		quit(1)
		return
	var turned := Transform3D(Basis(Vector3.UP, PI / 2.0).scaled(Vector3(2.0, 2.0, 2.0)), Vector3(10, 0, 0))
	var part := _quad()
	part["xforms"] = _buffer([Transform3D.IDENTITY, turned])
	part["frame"] = Transform3D(Basis(), Vector3(0, 5, 0))
	part["lods"] = [PackedInt32Array([0, 1, 2])]
	var out: Dictionary = ClassDB.class_call_static("MeshMerge", "merge", [part])
	var v: PackedVector3Array = out["vertex"]
	var i: PackedInt32Array = out["index"]
	_check("unused vertices are left out", v.size() == 8, str(v.size()))
	_check("both copies' triangles", i.size() == 12 and i[6] == 4, str(i))
	_check("frame and place applied", v[0].is_equal_approx(Vector3(0, 5, 0)) and v[5].is_equal_approx(Vector3(10, 5, -2)), "%s %s" % [v[0], v[5]])
	var n: PackedVector3Array = out["normal"]
	_check("normals turned and unit length", n[4].is_equal_approx(Vector3(1, 0, 0)), str(n[4]))
	var t: PackedFloat32Array = out["tangent"]
	_check("tangents turned", is_equal_approx(t[16 + 2], 1.0) or is_equal_approx(t[16 + 2], -1.0), str(t.slice(16, 20)))
	_check("uvs kept", (out["uv"] as PackedVector2Array)[2] == Vector2(1, 1))
	var lods: Array = out["lods"]
	_check("simpler form merged per copy", lods.size() == 1 and (lods[0] as PackedInt32Array) == PackedInt32Array([0, 1, 2, 4, 5, 6]), str(lods))
	# A mirrored copy is wound the other way, so it faces out still.
	part = _quad()
	part["xforms"] = _buffer([Transform3D(Basis().scaled(Vector3(-1, 1, 1)), Vector3.ZERO)])
	out = ClassDB.class_call_static("MeshMerge", "merge", [part])
	_check("mirrored copy rewound", (out["index"] as PackedInt32Array) == PackedInt32Array([0, 2, 1, 0, 3, 2]), str(out["index"]))

	# kit_lod: a square of two multimeshes of one material baked into one
	# surface, the same triangles as all their instances.
	var mesh := ArrayMesh.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	var q := _quad()
	arrays[Mesh.ARRAY_VERTEX] = q["vertex"]
	arrays[Mesh.ARRAY_NORMAL] = q["normal"]
	arrays[Mesh.ARRAY_TEX_UV] = q["uv"]
	arrays[Mesh.ARRAY_INDEX] = q["index"]
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat := StandardMaterial3D.new()
	mat.resource_name = "Stone"
	mesh.surface_set_material(0, mat)
	var group := Node3D.new()
	var list: Array = []
	for k in 2:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = 3
		mm.buffer = _buffer([Transform3D(Basis(), Vector3(0, 0, 0)), Transform3D(Basis(), Vector3(2, 0, 0)), Transform3D(Basis(), Vector3(4, 0, 0))])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.position = Vector3(100, 0, 0)
		group.add_child(mmi)
		list.append(mmi)
	var baked: MeshInstance3D = KitLod._bake(list, group, {}, PackedFloat32Array(), func(_m): return true)
	_check("baked into one surface", baked != null and baked.mesh.get_surface_count() == 1)
	if baked != null:
		var tris := (baked.mesh as ArrayMesh).surface_get_array_index_len(0) / 3
		_check("all six copies baked", tris == 12, str(tris))
		_check("standing where the square does", baked.position == Vector3(100, 0, 0))
		_check("material kept", baked.mesh.surface_get_material(0) == mat)
		baked.free()
	group.free()
	_woodwork(mesh)
	_shades()
	_dither()
	print("%d failed" % _failed)
	quit(1 if _failed > 0 else 0)


## Citadel v2's woodwork (citadel_v2_woodwork.gd): its kit pieces, a layer
## of their own ("Woodwork/Kit"), are set up with v2's props: a square of
## both is baked into one, and its pieces fade as props, not again as the
## woodwork's other (clutter) things do.
func _woodwork(mesh: ArrayMesh) -> void:
	var big := Transform3D(Basis().scaled(Vector3(3.0, 3.0, 3.0)), Vector3.ZERO)
	var dressing := Node3D.new()
	var props := Node3D.new()
	props.name = "Kit_props"
	dressing.add_child(props)
	var woodwork := Node3D.new()
	woodwork.name = "Woodwork"
	dressing.add_child(woodwork)
	var kit := Node3D.new()
	kit.name = "Kit"
	woodwork.add_child(kit)
	var made: Array[MultiMeshInstance3D] = []
	for layer: Node3D in [props, kit]:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = 2
		mm.buffer = _buffer([big, big.translated(Vector3(5, 0, 0))])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.position = Vector3(300, 0, 0)
		mmi.visibility_range_end = 230.0
		layer.add_child(mmi)
		made.append(mmi)
	root.add_child(dressing)
	KitLod.apply(dressing)
	var far: Array[Node] = []
	for layer: Node3D in [props, kit]:
		for child in layer.get_children():
			if String(child.name).begins_with("Far_"):
				far.append(child)
	var tris := 0
	for node in far:
		var m := (node as MeshInstance3D).mesh
		for s in m.get_surface_count():
			tris += (m as ArrayMesh).surface_get_array_index_len(s) / 3
	_check("a square of v2's props and the woodwork's pieces baked as one", far.size() == 1 and tris == 8, "(%d baked, %d triangles)" % [far.size(), tris])
	var band: Vector4 = made[1].get_instance_shader_parameter("dither_band")
	_check("the woodwork's pieces fade as props", band.is_equal_approx(KitLod.DitherFade.out_at(KitLod.PROP_NEAR, KitLod.PROP_FADE)) and not made[1].has_meta("dither"), str(band))
	dressing.free()


## kit_lod.gd: the houses' shadow shapes of a square put together into one,
## every triangle where it was; what is drawn, or ranged, left alone.
func _shades() -> void:
	var group := Node3D.new()
	var shape := func(at: Vector3, moved := Transform3D.IDENTITY) -> MeshInstance3D:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([at, at + Vector3(1, 0, 0), at + Vector3(0, 1, 0)])
		arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK])
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.transform = moved
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		group.add_child(mi)
		return mi
	shape.call(Vector3(10, 0, 10))
	shape.call(Vector3(20, 5, 30))
	# Mirrored: wound the other way round where it stands.
	shape.call(Vector3(0, 0, 0), Transform3D(Basis().scaled(Vector3(-1, 1, 1)), Vector3(40, 0, 40)))
	# In another square; ranged; drawn.
	var apart: MeshInstance3D = shape.call(Vector3(10 + 4.0 * KitLod.SHADE_CELL, 0, 10))
	var ranged: MeshInstance3D = shape.call(Vector3(12, 0, 12))
	ranged.visibility_range_end = 100.0
	var drawn: MeshInstance3D = shape.call(Vector3(14, 0, 14))
	drawn.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	KitLod._shades(group)
	var merged := group.get_node_or_null("Shade_0_0") as MeshInstance3D
	_check("three shadow shapes of a square put together, the rest left", merged != null and group.get_child_count() == 4
			and apart.get_parent() == group and ranged.get_parent() == group and drawn.get_parent() == group, str(group.get_children()))
	if merged != null:
		var points: PackedVector3Array = merged.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		_check("every triangle where it was, a mirrored one rewound", points == PackedVector3Array([
				Vector3(10, 0, 10), Vector3(11, 0, 10), Vector3(10, 1, 10), Vector3(20, 5, 30), Vector3(21, 5, 30), Vector3(20, 6, 30),
				Vector3(40, 0, 40), Vector3(40, 1, 40), Vector3(39, 0, 40)]), str(points))
		_check("still for its shadow only", merged.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
				and merged.visibility_range_end == 0.0 and merged.mesh.surface_get_material(0) == null)
	group.free()


## maps/dither_fade.gd: kit materials written out as faded shaders, a near
## and a far form leaving out opposite pixels.
func _dither() -> void:
	var Dither := preload("res://maps/dither_fade.gd")
	var plain := StandardMaterial3D.new()
	plain.albedo_color = Color(0.5, 0.4, 0.3)
	plain.albedo_texture = PlaceholderTexture2D.new()
	plain.roughness = 0.7
	plain.normal_enabled = true
	plain.cull_mode = BaseMaterial3D.CULL_DISABLED
	var faded := Dither.material(plain) as ShaderMaterial
	_check("a kit material gets a faded shader", faded != null and faded.shader.code.contains("dither_at") and faded.shader.code.contains("cull_disabled"))
	if faded:
		# (By `TIME`, with its `discard`, Godot would draw it a second time
		# in the pass for things that move.)
		_check("its pattern moved on by the frame, not by the shader's clock", faded.shader.code.contains("global uniform float dither_phase;")
				and faded.shader.code.contains("fract(dither_h + dither_phase)") and not faded.shader.code.contains("TIME"))
		var timed := Dither.material(plain, true) as ShaderMaterial
		_check("or by the clock where asked (the bought trees, in step with their cards)", timed != null and timed != faded
				and timed.shader.code.contains("floor(TIME * 240.0)") and not timed.shader.code.contains("dither_phase")
				and Dither.material(timed) == timed and Dither.material(faded, true) == faded)
		_check("its values kept", faded.get_shader_parameter("albedo") == plain.albedo_color and faded.get_shader_parameter("texture_albedo") == plain.albedo_texture
				and is_equal_approx(float(faded.get_shader_parameter("roughness")), 0.7))
		_check("made once", Dither.material(plain) == faded and Dither.material(faded) == faded)
	var glowing := StandardMaterial3D.new()
	glowing.emission_enabled = true
	glowing.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	glowing.emission_texture = PlaceholderTexture2D.new()
	glowing.emission_energy_multiplier = 2.0
	var glowing_faded := Dither.material(glowing) as ShaderMaterial
	_check("a glowing one (the kits' window glass) keeps its glow", glowing_faded != null
			and glowing_faded.shader.code.contains("EMISSION = emission.rgb * texture(texture_emission")
			and glowing_faded.get_shader_parameter("texture_emission") == glowing.emission_texture
			and is_equal_approx(float(glowing_faded.get_shader_parameter("emission_energy")), 2.0))
	var rim := StandardMaterial3D.new()
	rim.rim_enabled = true
	_check("one it cannot write out keeps Godot's fade", Dither.material(rim) == null)
	var source := Shader.new()
	# Named first: its include is found from where it is.
	source.resource_path = "res://maps/shaders/test_only.gdshader"
	source.code = "shader_type spatial;\n#include \"veg_lod.gdshaderinc\"\nvoid fragment() {\n\tALBEDO = vec3(1.0);\n}\n"
	var custom := ShaderMaterial.new()
	custom.shader = source
	var custom_faded := Dither.material(custom) as ShaderMaterial
	var code := custom_faded.shader.code if custom_faded else ""
	_check("a shader of the game's gets it too, its includes named from the root",
			code.contains("#include \"res://maps/shaders/veg_lod.gdshaderinc\"") and code.find("discard") < code.find("ALBEDO"), code)
	source.resource_path = ""
	# The two forms of a square: every pixel drawn by exactly one, at every
	# distance through the band (the shader's test, here in numbers).
	var near := Dither.out_at(200.0, 30.0)
	var far := Dither.in_at(200.0, 30.0)
	var both := 0
	var neither := 0
	for d in range(150, 260, 5):
		for k in 64:
			var h := fposmod(52.9829189 * fposmod(0.06711056 * k * 7.0 + 0.00583715 * k * 13.0, 1.0), 1.0)
			var shown := []
			for band: Vector4 in [near, far]:
				var fade_in := smoothstep(band.x, band.y, d) if band.y > 0.0 else 1.0
				var fade_out := smoothstep(band.z, band.w, d) if band.w > 0.0 else 0.0
				shown.append(not (fade_in < 1.0 - h or 1.0 - fade_out <= h))
			if shown[0] and shown[1]:
				both += 1
			elif not shown[0] and not shown[1]:
				neither += 1
	_check("near and far forms leave out opposite pixels", both == 0 and neither == 0, "(%d drawn twice, %d by neither)" % [both, neither])
