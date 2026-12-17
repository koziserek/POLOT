extends MultiMeshInstance3D
## The lit city seen from afar by night (citadel_v2_night.gd): one glowing
## point for every lantern and lit window, all in one multimesh, one draw.
## Further off than the lanterns and windows themselves are drawn small
## enough to see, these keep the city's lights: each point is never drawn
## smaller than about `PIXELS` pixels across, and dims as it grows past its
## own size (shaders/night_glint.gdshader).
## They come in beyond `NEAR` m, where the real ones are still big enough.

const SHADER := preload("res://maps/shaders/night_glint.gdshader")
const NightWindows := preload("res://maps/night_windows.gd")
const NEAR := 220.0
const PIXELS := 2.0
## Size (m) and brightness of a lantern's point, and of a window's.
const LANTERN := Vector2(0.45, 30.0)
const WINDOW := Vector2(0.9, 16.0)
const LANTERN_COLOUR := Color(1.0, 0.62, 0.30)

var _points := PackedFloat32Array()
var count := 0


## A point at each lit window of the near houses (multimeshes of `houses`
## drawn from 0 m), at the middle of its glass, coloured as night_windows.gd
## lights it.
func add_windows(houses: Node) -> void:
	var centres := {}
	for child in houses.get_children():
		var mmi := child as MultiMeshInstance3D
		if mmi == null or mmi.visibility_range_begin > 0.0 or mmi.multimesh == null or mmi.multimesh.mesh == null:
			continue
		var mesh := mmi.multimesh.mesh
		if not centres.has(mesh):
			centres[mesh] = null
			for s in mesh.get_surface_count():
				if NightWindows.is_glass(mesh.surface_get_material(s)):
					var verts: PackedVector3Array = mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
					var box := AABB(verts[0], Vector3.ZERO)
					for v in verts:
						box = box.expand(v)
					centres[mesh] = box.get_center()
					break
		if centres[mesh] == null:
			continue
		var xf := mmi.global_transform
		var buf := mmi.multimesh.buffer
		var stride := buf.size() / maxi(mmi.multimesh.instance_count, 1)
		for i in mmi.multimesh.instance_count:
			var at := i * stride
			var copy := Transform3D(Basis(Vector3(buf[at], buf[at + 4], buf[at + 8]), Vector3(buf[at + 1], buf[at + 5], buf[at + 9]),
					Vector3(buf[at + 2], buf[at + 6], buf[at + 10])), Vector3(buf[at + 3], buf[at + 7], buf[at + 11]))
			var state := NightWindows.state((xf * copy).origin)
			if not state[0]:
				continue
			var tone: float = state[1]
			var colour := NightWindows.CANDLE.lerp(NightWindows.WARM, tone)
			_add(xf * copy * (centres[mesh] as Vector3), WINDOW, colour)


## A point at each of `places` (lanterns).
func add_lanterns(places: Array[Vector3]) -> void:
	for p in places:
		_add(p, LANTERN, LANTERN_COLOUR)


func _add(p: Vector3, spec: Vector2, colour: Color) -> void:
	_points.append_array([1.0, 0.0, 0.0, p.x, 0.0, 1.0, 0.0, p.y, 0.0, 0.0, 1.0, p.z, colour.r, colour.g, colour.b, spec.y])
	# (The size goes in the transform's scale.)
	var k := _points.size() - 16
	_points[k] = spec.x
	_points[k + 5] = spec.x
	_points[k + 10] = spec.x
	count += 1


var _material: ShaderMaterial
var _screen_h := 0.0


func _process(_delta: float) -> void:
	# The 3D picture's height (the window's, scaled for FSR 2 and the like).
	var vp := get_viewport()
	var h := float(vp.get_visible_rect().size.y) * vp.scaling_3d_scale
	if _material and not is_equal_approx(h, _screen_h):
		_screen_h = h
		_material.set_shader_parameter("screen_h", h)


## Make the multimesh of the points added.
func build() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	mat.set_shader_parameter("near", NEAR)
	mat.set_shader_parameter("pixels", PIXELS)
	quad.material = mat
	_material = mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = quad
	mm.instance_count = count
	mm.buffer = _points
	multimesh = mm
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Everything round the city, as far as one sees.
	custom_aabb = AABB(Vector3(-20000.0, -200.0, -20000.0), Vector3(40000.0, 2000.0, 40000.0))
	_points = PackedFloat32Array()
