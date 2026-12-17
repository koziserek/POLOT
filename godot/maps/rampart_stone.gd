extends RefCounted
## The outer wall's stone (the wall, its towers, the barbican, the gate
## arches: everything citadel_ramparts.gd builds in its dark stone) with the
## gothic kit's ashlar laid over it: the picture the city's kit towers and
## houses are drawn with, here in the wall's own dark grey (basalt) where the
## kit's pieces in the city are whitened (marble).
##
## The wall's material is maps/shaders/stone.gdshader, whose photographed
## surfaces ("fancy", see surface.gdshaderinc) keep the material's colour
## and take the picture's stones, joints, bumps and roughness. The picture
## is the kit's (bought, under maps/citadel_v2/fab/ or fab_assets/): it is
## found on the kit houses as the map loads and set on the wall's material
## then, never saved. Without the kits the wall is drawn as before.
##
## Not done with POLOT_NO_KIT_LOD (the kits drawn as saved), which the bake
## of Citadel v2 sets: the saved wall must not name the kit's files.

## One repeat of the picture, m: as on the kit's own pieces.
const SIZE := 1.6
## The wall's stone is the dark one (citadel_ramparts.gd `_commit`); the
## limewash inside the towers is not.
const DARK := 0.4

static var _means := {}


## Lay the kit's ashlar on the outer wall under `dressing` (the map's
## "Dressing" node). Call before kit_lod.gd sets the kits up (it gives the
## kit houses' materials faded copies).
static func apply(dressing: Node) -> void:
	if dressing == null or OS.has_environment("POLOT_NO_KIT_LOD"):
		return
	var ramparts := dressing.get_node_or_null("Ramparts")
	var ashlar := _ashlar(dressing.get_node_or_null("Kit_houses"))
	if ramparts == null or ashlar == null or ashlar.albedo_texture == null:
		return
	var done := {}
	for node in ramparts.find_children("*", "GeometryInstance3D", true, false):
		var mat := (node as GeometryInstance3D).material_override as ShaderMaterial
		if mat == null or done.has(mat) or mat.shader == null or not mat.shader.resource_path.ends_with("stone.gdshader"):
			continue
		var stone: Variant = mat.get_shader_parameter("stone")
		if not (stone is Color) or (stone as Color).get_luminance() > DARK:
			continue
		done[mat] = true
		lay(mat, ashlar)


## Set `ashlar`'s pictures (a kit StandardMaterial3D) as the wall faces' and
## the tops' photographed surface of `mat` (stone.gdshader).
static func lay(mat: ShaderMaterial, ashlar: StandardMaterial3D) -> void:
	var mean := _mean(ashlar.albedo_texture)
	mat.set_shader_parameter("fancy", true)
	for slot in ["side", "top"]:
		mat.set_shader_parameter(slot + "_albedo", ashlar.albedo_texture)
		# The kit packs occlusion, roughness and metal in one picture, as
		# the shader reads it.
		mat.set_shader_parameter(slot + "_arm", ashlar.roughness_texture)
		if ashlar.normal_enabled and ashlar.normal_texture != null:
			mat.set_shader_parameter(slot + "_normal", ashlar.normal_texture)
		mat.set_shader_parameter(slot + "_size", SIZE)
		mat.set_shader_parameter(slot + "_mean", mean)


## The kit's ashlar material, from the first kit house piece drawn with it.
static func _ashlar(houses: Node) -> StandardMaterial3D:
	if houses == null:
		return null
	for child in houses.get_children():
		var mmi := child as MultiMeshInstance3D
		if mmi == null or mmi.multimesh == null or mmi.multimesh.mesh == null:
			continue
		var mesh := mmi.multimesh.mesh
		for s in mesh.get_surface_count():
			var m := mesh.surface_get_material(s) as StandardMaterial3D
			if m != null and m.resource_name == "GK_Ashlar":
				return m
	return null


## A picture's average colour (by halving it down to one pixel), made once.
static func _mean(texture: Texture2D) -> Vector3:
	if _means.has(texture):
		return _means[texture]
	var image := texture.get_image()
	var mean := Vector3(0.5, 0.5, 0.5)
	if image != null:
		if image.is_compressed():
			image.decompress()
		image.clear_mipmaps()
		# Averaged in linear light, as the shader reads the picture (the
		# average of the sRGB values made linear comes out darker, and the
		# stone lighter by as much); halved to 128 pixels first, which
		# averages only neighbouring pixels in sRGB.
		while image.get_width() > 128 or image.get_height() > 128:
			image.resize(maxi(1, image.get_width() / 2), maxi(1, image.get_height() / 2), Image.INTERPOLATE_BILINEAR)
		image.convert(Image.FORMAT_RGBAF)
		for y in image.get_height():
			for x in image.get_width():
				image.set_pixel(x, y, image.get_pixel(x, y).srgb_to_linear())
		while image.get_width() > 1 or image.get_height() > 1:
			image.resize(maxi(1, image.get_width() / 2), maxi(1, image.get_height() / 2), Image.INTERPOLATE_BILINEAR)
		var c := image.get_pixel(0, 0)
		mean = Vector3(c.r, c.g, c.b)
	_means[texture] = mean
	return mean
