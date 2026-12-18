extends RefCounted
## Fading things in and out with distance without ever drawing them see-through.
##
## Godot's own visibility-range fade (`VISIBILITY_RANGE_FADE_SELF`) draws a
## thing alpha-blended while it fades: in the transparent pass, unsorted
## against what is behind it, without writing depth and without motion for
## the temporal smoothing (FSR 2). A near and a far form of a house
## cross-fading that way are both half see-through at once, a ring of
## glassy, flickering buildings round the camera.
##
## Here the thing stays opaque and leaves out some of its pixels instead, in
## a screen pattern (interleaved gradient noise, as Godot's `distance_fade`
## dither, moved on every frame so that the temporal smoothing sees a
## blend): more of them the further it has faded. Two
## forms faded over the same band, one in, one out, from the same middle,
## leave out exactly opposite pixels, so every pixel is drawn by one of them
## and nothing is see-through. Its shadow is not dithered: a thing casts its
## whole shadow while it is drawn at all.
##
## `setup(node, band, centre)` gives a node's materials the fade (copies of
## them, made once per material: shader code gets `dither_at` and
## `dither_band` instance uniforms and a few lines at the top of its
## fragment) and sets its band. Materials without the instance uniforms set
## (other users of a shared mesh) draw as before.

## A band: Vector4(in_from, in_to, out_from, out_to), m from the middle
## given; in_to 0 = no fading in, out_to 0 = no fading out.

const HEADER := "instance uniform vec4 dither_at = vec4(0.0);\ninstance uniform vec4 dither_band = vec4(0.0);\n"
const BODY := """
	if (dither_at.w > 0.5 && !IN_SHADOW_PASS) {
		float dither_d = distance(CAMERA_POSITION_WORLD, dither_at.xyz);
		float dither_h = fract(52.9829189 * fract(dot(floor(FRAGCOORD.xy), vec2(0.06711056, 0.00583715))));
		// The pattern moves on every frame (as veg_lod.gdshaderinc's), so
		// that FSR 2 sees a blend and not a sieve; both forms of a house
		// move alike and still leave out opposite pixels.
		dither_h = fract(dither_h + floor(TIME * 240.0) * 0.61803399);
		float dither_in = dither_band.y > 0.0 ? smoothstep(dither_band.x, dither_band.y, dither_d) : 1.0;
		float dither_out = dither_band.w > 0.0 ? smoothstep(dither_band.z, dither_band.w, dither_d) : 0.0;
		if (dither_in < 1.0 - dither_h || 1.0 - dither_out <= dither_h) {
			discard;
		}
	}
"""

## Godot's own range is set this far beyond the band (m), besides the
## distance between the middle used here and the one Godot measures from.
const PAD := 1.0

static var _materials := {}
static var _shaders := {}


## Fade `node` over `band` (see above) as seen from `centre` (world; default
## the node's own origin), and let Godot leave it out altogether only beyond
## the band.
static func setup(node: GeometryInstance3D, band: Vector4, centre: Variant = null) -> void:
	var xf := _world(node)
	var at: Vector3 = xf.origin if centre == null else centre
	if not _give(node):
		# Nothing to fade with: Godot's own fade, as before.
		_godot_fade(node, band)
		return
	node.set_instance_shader_parameter("dither_at", Vector4(at.x, at.y, at.z, 1.0))
	node.set_instance_shader_parameter("dither_band", band)
	# Godot measures to the middle of the node's box.
	var pad := PAD + (xf * node.get_aabb()).get_center().distance_to(at)
	node.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
	node.visibility_range_begin = maxf(band.x - pad, 0.0) if band.y > 0.0 else 0.0
	node.visibility_range_begin_margin = 0.0
	node.visibility_range_end = band.w + pad if band.w > 0.0 else 0.0
	node.visibility_range_end_margin = 0.0


## The band for a near form handing over to a far one at `at`, over
## `half` either side, and the far form's.
static func out_at(at: float, half: float) -> Vector4:
	return Vector4(0.0, 0.0, at - half, at + half)


static func in_at(at: float, half: float, out := 0.0, out_half := 0.0) -> Vector4:
	return Vector4(at - half, at + half, out - out_half if out > 0.0 else 0.0, out + out_half if out > 0.0 else 0.0)


## The material `material` with the fade, made once (null: it cannot have
## it).
static func material(material: Material) -> Material:
	if material == null:
		return null
	if _materials.has(material):
		return _materials[material]
	var made: Material = null
	if material is BaseMaterial3D:
		made = _from_base(material)
	elif material is ShaderMaterial:
		made = _from_shader(material)
	_materials[material] = made
	if made != null:
		# Asked for again with its copy: the copy itself.
		_materials[made] = made
	return made


## Take `made`, a shader already written with this fade (a night copy of a
## faded material, night_windows.gd), as its own faded form, so that
## `setup` uses it as it is.
static func adopt(made: Material) -> void:
	_materials[made] = made


## Faded copies of every material `node` draws with, put in place. False
## if one of them cannot have the fade (then nothing is changed).
static func _give(node: GeometryInstance3D) -> bool:
	if node.material_override != null:
		var m := material(node.material_override)
		if m == null:
			return false
		node.material_override = m
		return true
	var mesh: Mesh = null
	if node is MeshInstance3D:
		mesh = (node as MeshInstance3D).mesh
	elif node is MultiMeshInstance3D and (node as MultiMeshInstance3D).multimesh:
		mesh = (node as MultiMeshInstance3D).multimesh.mesh
	if mesh == null:
		return false
	var mi := node as MeshInstance3D
	var faded: Array[Material] = []
	for s in mesh.get_surface_count():
		var own: Material = mi.get_surface_override_material(s) if mi else null
		var m := material(own if own else mesh.surface_get_material(s))
		if m == null:
			return false
		faded.append(m)
	for s in faded.size():
		if mi:
			mi.set_surface_override_material(s, faded[s])
		else:
			# A multimesh has no per-node materials: its mesh's are changed,
			# for every user of the mesh. They draw as before unless their
			# node sets `dither_at`.
			mesh.surface_set_material(s, faded[s])
	return true


static func _godot_fade(node: GeometryInstance3D, band: Vector4) -> void:
	node.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	if band.y > 0.0:
		node.visibility_range_begin = (band.x + band.y) * 0.5
		node.visibility_range_begin_margin = (band.y - band.x) * 0.5
	if band.w > 0.0:
		node.visibility_range_end = (band.z + band.w) * 0.5
		node.visibility_range_end_margin = (band.w - band.z) * 0.5


## A StandardMaterial3D as a shader of the same look (what Godot's own
## generates for it, for the features the kits use) with the fade. Godot
## does not hand out the shader it makes for one. Null for one with a
## feature not written out here (it keeps Godot's fade).
static func _from_base(base: BaseMaterial3D) -> Material:
	var m := base as StandardMaterial3D
	if m == null or base is ORMMaterial3D:
		return null
	if m.transparency not in [BaseMaterial3D.TRANSPARENCY_DISABLED, BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR] \
			or m.shading_mode != BaseMaterial3D.SHADING_MODE_PER_PIXEL or (m.emission_enabled and m.emission_on_uv2) \
			or m.rim_enabled or m.clearcoat_enabled or m.anisotropy_enabled or m.heightmap_enabled \
			or m.subsurf_scatter_enabled or m.subsurf_scatter_transmittance_enabled or m.backlight_enabled \
			or m.refraction_enabled or m.detail_enabled or m.bent_normal_enabled \
			or m.uv1_triplanar or m.uv2_triplanar or (m.ao_enabled and m.ao_on_uv2) \
			or m.billboard_mode != BaseMaterial3D.BILLBOARD_DISABLED or m.grow or m.use_point_size \
			or m.fixed_size or m.use_particle_trails or m.no_depth_test or m.albedo_texture_msdf \
			or m.distance_fade_mode != BaseMaterial3D.DISTANCE_FADE_DISABLED or m.proximity_fade_enabled \
			or m.shadow_to_opacity or m.blend_mode != BaseMaterial3D.BLEND_MODE_MIX \
			or m.depth_draw_mode != BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY or m.next_pass != null:
		return null
	var filters := ["filter_nearest", "filter_linear", "filter_nearest_mipmap", "filter_linear_mipmap",
			"filter_nearest_mipmap_anisotropic", "filter_linear_mipmap_anisotropic"]
	var sampling := "%s, %s" % [filters[clampi(m.texture_filter, 0, 5)],
			"repeat_enable" if m.texture_repeat else "repeat_disable"]
	var modes := ["blend_mix", "depth_draw_opaque",
			["cull_back", "cull_front", "cull_disabled"][m.cull_mode],
			["diffuse_burley", "diffuse_lambert", "diffuse_lambert_wrap", "diffuse_toon"][m.diffuse_mode],
			["specular_schlick_ggx", "specular_toon", "specular_disabled"][m.specular_mode]]
	if m.disable_receive_shadows:
		modes.append("shadows_disabled")
	if m.disable_ambient_light:
		modes.append("ambient_light_disabled")
	if m.disable_fog:
		modes.append("fog_disabled")
	var scissor := m.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	# Glowing: -1 none, else the operator (add, multiply).
	var glow := m.emission_operator if m.emission_enabled else -1
	var key := "%s|%s|%s|%s|%s|%s|%s" % [modes, sampling, m.normal_enabled, m.ao_enabled, scissor, m.vertex_color_use_as_albedo, glow]
	if not _shaders.has(key):
		var code := "shader_type spatial;\nrender_mode %s;\n" % ", ".join(modes)
		code += "uniform vec4 albedo : source_color;\n"
		code += "uniform sampler2D texture_albedo : source_color, hint_default_white, %s;\n" % sampling
		code += "uniform float roughness;\nuniform float metallic;\nuniform float specular;\n"
		code += "uniform sampler2D texture_roughness : hint_default_white, %s;\n" % sampling
		code += "uniform sampler2D texture_metallic : hint_default_white, %s;\n" % sampling
		code += "uniform vec4 roughness_texture_channel;\nuniform vec4 metallic_texture_channel;\n"
		code += "uniform vec3 uv1_scale;\nuniform vec3 uv1_offset;\n"
		if m.normal_enabled:
			code += "uniform sampler2D texture_normal : hint_normal, %s;\nuniform float normal_scale;\n" % sampling
		if m.ao_enabled:
			code += "uniform sampler2D texture_ambient_occlusion : hint_default_white, %s;\n" % sampling
			code += "uniform vec4 ao_texture_channel;\nuniform float ao_light_affect;\n"
		if scissor:
			code += "uniform float alpha_scissor_threshold;\n"
		if glow >= 0:
			code += "uniform vec4 emission : source_color;\nuniform float emission_energy;\n"
			code += "uniform sampler2D texture_emission : source_color, hint_default_black, %s;\n" % sampling
		code += "void vertex() {\n\tUV = UV * uv1_scale.xy + uv1_offset.xy;\n}\n"
		code += "void fragment() {\n"
		code += "\tvec4 albedo_tex = texture(texture_albedo, UV);\n"
		if m.vertex_color_use_as_albedo:
			code += "\talbedo_tex *= COLOR;\n"
		code += "\tALBEDO = albedo.rgb * albedo_tex.rgb;\n"
		code += "\tMETALLIC = dot(texture(texture_metallic, UV), metallic_texture_channel) * metallic;\n"
		code += "\tSPECULAR = specular;\n"
		code += "\tROUGHNESS = dot(texture(texture_roughness, UV), roughness_texture_channel) * roughness;\n"
		if m.normal_enabled:
			code += "\tNORMAL_MAP = texture(texture_normal, UV).rgb;\n\tNORMAL_MAP_DEPTH = normal_scale;\n"
		if m.ao_enabled:
			code += "\tAO = dot(texture(texture_ambient_occlusion, UV), ao_texture_channel);\n\tAO_LIGHT_AFFECT = ao_light_affect;\n"
		if glow == BaseMaterial3D.EMISSION_OP_ADD:
			code += "\tEMISSION = (emission.rgb + texture(texture_emission, UV).rgb) * emission_energy;\n"
		elif glow == BaseMaterial3D.EMISSION_OP_MULTIPLY:
			code += "\tEMISSION = emission.rgb * texture(texture_emission, UV).rgb * emission_energy;\n"
		if scissor:
			code += "\tALPHA = albedo.a * albedo_tex.a;\n\tALPHA_SCISSOR_THRESHOLD = alpha_scissor_threshold;\n"
		code += "}\n"
		_shaders[key] = _shader(code)
	var shader: Shader = _shaders[key]
	if shader == null:
		return null
	var made := ShaderMaterial.new()
	made.shader = shader
	made.render_priority = m.render_priority
	made.resource_name = m.resource_name
	var set := func(name: String, value: Variant) -> void:
		if value != null:
			made.set_shader_parameter(name, value)
	set.call("albedo", m.albedo_color)
	set.call("texture_albedo", m.albedo_texture)
	set.call("roughness", m.roughness)
	set.call("metallic", m.metallic)
	set.call("specular", m.metallic_specular)
	set.call("texture_roughness", m.roughness_texture)
	set.call("texture_metallic", m.metallic_texture)
	set.call("roughness_texture_channel", _channel(m.roughness_texture_channel))
	set.call("metallic_texture_channel", _channel(m.metallic_texture_channel))
	set.call("uv1_scale", m.uv1_scale)
	set.call("uv1_offset", m.uv1_offset)
	if m.normal_enabled:
		set.call("texture_normal", m.normal_texture)
		set.call("normal_scale", m.normal_scale)
	if m.ao_enabled:
		set.call("texture_ambient_occlusion", m.ao_texture)
		set.call("ao_texture_channel", _channel(m.ao_texture_channel))
		set.call("ao_light_affect", m.ao_light_affect)
	if scissor:
		set.call("alpha_scissor_threshold", m.alpha_scissor_threshold)
	if glow >= 0:
		set.call("emission", m.emission)
		set.call("texture_emission", m.emission_texture)
		# As Godot has it: the intensity counts only with physical light units.
		var energy := m.emission_energy_multiplier
		if ProjectSettings.get_setting("rendering/lights_and_shadows/use_physical_light_units", false):
			energy *= m.emission_intensity
		set.call("emission_energy", energy)
	return made


## A texture channel (BaseMaterial3D.TEXTURE_CHANNEL_*) as the vector the
## picture is multiplied with, as Godot has them (grayscale: the mean of
## red, green and blue).
static func _channel(channel: int) -> Vector4:
	if channel == BaseMaterial3D.TEXTURE_CHANNEL_GRAYSCALE:
		return Vector4(1.0 / 3.0, 1.0 / 3.0, 1.0 / 3.0, 0.0)
	var v := Vector4.ZERO
	v[clampi(channel, 0, 3)] = 1.0
	return v


static func _from_shader(source: ShaderMaterial) -> Material:
	if source.shader == null:
		return null
	# The copy has no file: what it includes is named from the root.
	var code := source.shader.code
	var dir := source.shader.resource_path.get_slice("::", 0).get_base_dir()
	if dir != "":
		var include := RegEx.create_from_string("#include\\s+\"(?!res://)([^\"]+)\"")
		code = include.sub(code, "#include \"%s/$1\"" % dir, true)
	var shader := _shader(code)
	if shader == null:
		return null
	var made := source.duplicate() as ShaderMaterial
	made.shader = shader
	return made


## The shader `code` with the fade, made once per code. Null for anything
## but a spatial shader, or one it is in already.
static func _shader(code: String) -> Shader:
	if _shaders.has(code):
		return _shaders[code]
	var out: Shader = null
	var kind := RegEx.create_from_string("shader_type\\s+spatial\\s*;").search(code)
	if kind != null and not code.contains("dither_at"):
		var patched := code.insert(kind.get_end(), "\n" + HEADER)
		var fragment := RegEx.create_from_string("void\\s+fragment\\s*\\(\\s*\\)\\s*\\{").search(patched)
		if fragment != null:
			patched = patched.insert(fragment.get_end(), BODY)
		else:
			patched += "\nvoid fragment() {" + BODY + "}\n"
		out = Shader.new()
		out.code = patched
	_shaders[code] = out
	return out


static func _world(node: Node3D) -> Transform3D:
	if node.is_inside_tree():
		return node.global_transform
	var xf := node.transform
	var up := node.get_parent() as Node3D
	while up != null:
		xf = up.transform * xf
		up = up.get_parent() as Node3D
	return xf
