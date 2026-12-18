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
## Directions round each lantern in which it is found how far its light
## gets before a wall (`occlude`).
const SECTORS := 32

var count := 0
var _places := PackedVector3Array()
var _posts := PackedByteArray()
var _mat: ShaderMaterial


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
		buf[at + 12] = float(k)
		buf[at + 13] = float(posts[k])
	count = places.size()
	_places = places
	_posts = posts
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
	_mat = mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = box
	mm.instance_count = count
	mm.buffer = buf
	multimesh = mm
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Keep each lantern's light from going through walls: in `SECTORS`
## directions round it, level with its glass, how far it gets before
## something solid (`drone`'s colliders, once they are all in), into a
## texture of a row per lantern that the shader looks up.
func occlude(drone: Object) -> void:
	if count == 0 or not drone.has_method("ray_distances"):
		return
	var t0 := Time.get_ticks_msec()
	var origins := PackedVector3Array()
	var directions := PackedVector3Array()
	origins.resize(count * SECTORS)
	directions.resize(count * SECTORS)
	for k in count:
		for s in SECTORS:
			var a := TAU * (float(s) + 0.5) / SECTORS
			origins[k * SECTORS + s] = _places[k]
			directions[k * SECTORS + s] = Vector3(cos(a), 0.0, sin(a))
	var reach := RADIUS.y
	var hit: PackedFloat32Array = drone.ray_distances(origins, directions, reach)
	var image := Image.create_from_data(SECTORS, count, false, Image.FORMAT_RF, hit.to_byte_array())
	_mat.set_shader_parameter("walls", ImageTexture.create_from_image(image))
	_mat.set_shader_parameter("sectors", SECTORS)
	_mat.set_shader_parameter("walled", true)
	print("night: lantern light kept off %d directions behind walls in %d ms" % [count * SECTORS, Time.get_ticks_msec() - t0])
