extends MultiMeshInstance3D
## Lantern light beyond the real lights by night (citadel_v2_night.gd): only
## the lanterns nearest the camera have an OmniLight (night_lights.gd); every
## lantern and lamp post has one of these, a light volume round it that adds
## its warm falloff to whatever surface is inside (shaders/night_pool.gdshader:
## the surface from the depth and normal buffers, as a deferred light). All
## in one multimesh, one draw. They come in as the real lights fade out, so
## that from the walls and the air the streets keep their pools of light.

const SHADER := preload("res://maps/shaders/night_pool.gdshader")
## The reach of a lantern's light and of a lamp post's (m).
const RADIUS := Vector2(7.0, 12.0)

var count := 0


## Light volumes round `places` (lamp posts where `posts` is 1); they come in
## from `near` m over `fade`.
func lay(places: PackedVector3Array, posts: PackedByteArray, near: float, fade: float) -> void:
	var buf := PackedFloat32Array()
	buf.resize(places.size() * 16)
	for k in places.size():
		var p := places[k]
		var r := RADIUS.y if posts[k] else RADIUS.x
		var at := k * 16
		buf[at] = r
		buf[at + 3] = p.x
		buf[at + 5] = r
		buf[at + 7] = p.y
		buf[at + 10] = r
		buf[at + 11] = p.z
		buf[at + 13] = float(posts[k])
	count = places.size()
	var box := BoxMesh.new()
	box.size = Vector3(2.0, 2.0, 2.0)
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	mat.set_shader_parameter("near", near)
	mat.set_shader_parameter("fade", fade)
	# Before the other transparent things (water, glass): it lights what is
	# behind them, not them.
	mat.render_priority = -100
	box.material = mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = box
	mm.instance_count = count
	mm.buffer = buf
	multimesh = mm
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
