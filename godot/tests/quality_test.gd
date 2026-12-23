extends SceneTree
## The picture's quality levels (quality.gd) and the plainer forms of the
## kits' heavy pieces (maps/kit_spare.gd), headless:
##   godot --headless --path godot -s tests/quality_test.gd
## Quits with 1 if a check failed.

const Quality := preload("res://quality.gd")
const KitSpare := preload("res://maps/kit_spare.gd")
const PIECES := "res://maps/citadel_v2/fab/"

var _failed := 0


func _check(what: String, ok: bool, detail := "") -> void:
	print("%s  %s %s" % ["ok  " if ok else "FAIL", what, detail])
	if not ok:
		_failed += 1


func _initialize() -> void:
	for card: Array in [["Apple M3", "air"], ["Apple M3 Pro", "medium"], ["NVIDIA GeForce RTX 5090", "high"],
			["Intel(R) Iris(R) Xe Graphics", "low"], ["Intel(R) Arc(TM) B580 Graphics", "high"], ["AMD Radeon 780M Graphics", "medium"],
			["AMD Radeon RX 7900 XTX", "high"]]:
		_check("the level for " + card[0], Quality.for_adapter(card[0]) == card[1], Quality.for_adapter(card[0]))
	for key: String in Quality.VALUES:
		_check("level %s has every value" % key, Quality.VALUES[key].keys() == Quality.VALUES["high"].keys())
		_check("level %s can be chosen" % key, Quality.CHOICES.has(key))
	_check("F9 comes round", Quality.next("air") == "high")
	_spare()
	quit(1 if _failed > 0 else 0)


## A row of thin boxes for tiles: two triangles a tile are left far off, all
## facing out, inside the whole's box.
func _spare() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var box := BoxMesh.new()
	box.size = Vector3(0.24, 0.01, 0.4)
	for i in 40:
		st.append_from(box, 0, Transform3D(Basis(Vector3.RIGHT, 0.7), Vector3(0.25 * (i % 8), -0.2 * (i / 8), 0.25 * (i / 8))))
	var mesh := st.commit()
	var slate := StandardMaterial3D.new()
	slate.resource_name = "VK_Slate"
	mesh.surface_set_material(0, slate)
	var forms: Dictionary = KitSpare._covering(mesh.surface_get_arrays(0), KitSpare.COVERINGS["VK_Slate"])
	var flat: PackedInt32Array = forms.get(KitSpare.LIP_EDGE, PackedInt32Array())
	_check("40 tiles of 12 triangles come down to 2 each", flat.size() == 40 * 2 * 3, str(flat.size() / 3))
	var vertex: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var wrong := 0
	for t in range(0, flat.size(), 3):
		if KitSpare._facing(vertex, flat, t).y <= 0.0:
			wrong += 1
	_check("they face out of the roof", wrong == 0, str(wrong))
	var plain := BoxMesh.new()
	var stone := ArrayMesh.new()
	stone.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, plain.get_mesh_arrays())
	_check("a light piece is left as it is", KitSpare.of(stone) == stone)
