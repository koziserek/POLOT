extends RefCounted
## Lit windows by night (citadel_v2_night.gd): about 40 % of the kits'
## windows glow, by household, each household its own share and colour.
##
## A window's state comes from where it stands, by one rule, so that it is
## the same near and far and every time the map loads:
## - its household is the cell of HOUSEHOLD metres (a house front wide, a
##   storey high) its piece stands in: a quarter of households are dark, the
##   rest have a share of their windows lit, from 30 to 90 %, and one colour
##   of light, from candle orange to warm white;
## - the window is lit if its own hash, from its piece's position, falls
##   under its household's share.
## The hash is in 32-bit unsigned integers, the same here (for the far
## houses, which are baked) as in the shader (for the near ones, from the
## piece's own transform).
##
## Near (the multimeshes of Kit_houses): the glass surfaces are given a
## night copy of their material, whose shader works the state out for each
## piece (`MODEL_MATRIX`, the piece's own transform in a multimesh). The
## multimeshes and meshes are copies: those of v2 are shared with a day map
## loaded later in the same session.
## Far (the squares kit_lod.gd bakes): `split` sorts a glass part's copies by
## state, and the bake writes each group's state into its vertices' colour
## (alpha 0.5 marks it), which the same night shader reads instead.

## Materials that are window glass: the light behind each, and how much of
## the glass's own colour it takes (the stained: dim, in its colours, as
## candlelight through it; lit near white, tall church windows read as
## streaks of light).
const GLASS := {"GK_Leaded": Vector2(1.0, 0.0), "GK_Stained": Vector2(0.55, 1.0), "VK_Glass": Vector2(1.0, 0.0)}
## A household's cell, m (across, up, across).
const HOUSEHOLD := Vector3(8.0, 3.6, 8.0)
## The shares: households dark, and the lit share of the others.
const DARK := 0.25
const SHARE := Vector2(0.3, 0.9)
## How many colours of light the far houses are baked in.
const TONES := 4
## How bright a lit window is, and its colours.
const STRENGTH := 1.7
const CANDLE := Color(1.0, 0.55, 0.22)
const WARM := Color(1.0, 0.74, 0.48)

static var _night := {}
## Night copy -> the material it was made from.
static var _made_from := {}


## A 32-bit hash of three integers (as `night_hash` in the shader).
static func _hash(x: int, y: int, z: int) -> int:
	var h := ((x * 73856093) ^ (y * 19349663) ^ (z * 83492791)) & 0xFFFFFFFF
	h = ((h ^ (h >> 16)) * 0x45d9f3b) & 0xFFFFFFFF
	h = ((h ^ (h >> 16)) * 0x45d9f3b) & 0xFFFFFFFF
	return (h ^ (h >> 16)) & 0xFFFFFFFF


static func _unit(h: int) -> float:
	return float(h & 0xFFFFFF) / 16777216.0


## The state of the window whose piece stands at `at` (world): [lit, tone],
## tone 0 (candle) to 1 (warm white).
static func state(at: Vector3) -> Array:
	var cell := Vector3i((at / HOUSEHOLD).floor())
	var house := _hash(cell.x, cell.y, cell.z)
	var dark := _unit(house) < DARK
	var share := lerpf(SHARE.x, SHARE.y, _unit(_hash(house & 0xFFFF, 7, 11)))
	var tone := _unit(_hash(house & 0xFFFF, 13, 17))
	var own := Vector3i((at * 2.0).floor())
	var lit := not dark and _unit(_hash(own.x, own.y, own.z)) < share
	return [lit, tone]


## The copies of one glass part (a multimesh buffer of 3x4 transforms,
## relative to `to_world`), sorted by state: [[buffer, colour]], the colour
## to write into their vertices (r 1 lit, g the tone, a 0.5).
static func split(xforms: PackedFloat32Array, stride: int, to_world: Transform3D) -> Array:
	var groups := {}
	for i in range(0, xforms.size(), stride):
		var at := to_world * Vector3(xforms[i + 3], xforms[i + 7], xforms[i + 11])
		var s := state(at)
		var key := -1 if not s[0] else mini(int(float(s[1]) * TONES), TONES - 1)
		# (A packed array is a value: taken out, added to, put back.)
		var group: PackedFloat32Array = groups.get(key, PackedFloat32Array())
		group.append_array(xforms.slice(i, i + 12))
		groups[key] = group
	var out := []
	for key: int in groups:
		var colour := Color(0.0, 0.0, 0.0, 0.5) if key < 0 else Color(1.0, (key + 0.5) / TONES, 0.0, 0.5)
		out.append([groups[key], colour])
	return out


static func is_glass(material: Material) -> bool:
	return material != null and GLASS.has(String(material.resource_name))


## The night copy of glass material `source` (a StandardMaterial3D, or the
## faded shader dither_fade.gd made of one), made once: for the near houses'
## multimeshes (`far` false: the state from each piece's transform) or the
## far squares (from the baked colour).
static func night_material(source: Material, far := false) -> Material:
	# (A night copy asked for again, as the far bake meets a near piece's
	# mesh: from what it was made from.)
	source = _made_from.get(source, source)
	var key := [source, far]
	if _night.has(key):
		return _night[key]
	var made: ShaderMaterial = null
	var faded := source as ShaderMaterial
	if faded == null:
		faded = preload("res://maps/dither_fade.gd").material(source) as ShaderMaterial
	if faded != null and faded.shader != null:
		made = faded.duplicate() as ShaderMaterial
		var shader := Shader.new()
		shader.code = _patch(faded.shader.code, far)
		made.shader = shader
		var glass: Vector2 = GLASS.get(String(source.resource_name), Vector2(1.0, 0.0))
		made.set_shader_parameter("night_light", glass.x * STRENGTH)
		made.set_shader_parameter("night_stain", glass.y)
		# Already faded: kit_lod.gd's fade setup takes it as it is.
		preload("res://maps/dither_fade.gd").adopt(made)
		_made_from[made] = source
	_night[key] = made
	return made


## Window light added to a kit material's shader code: a `night_window`
## varying worked out in vertex() (from the piece's transform, or the baked
## colour), and emission at the end of fragment().
static func _patch(code: String, far: bool) -> String:
	var head := """
uniform float night_light = 2.4;
uniform float night_stain = 0.0;
varying vec2 night_window;
uint night_hash(int x, int y, int z) {
	uint h = (uint(x) * 73856093u) ^ (uint(y) * 19349663u) ^ (uint(z) * 83492791u);
	h = (h ^ (h >> 16u)) * 0x45d9f3bu;
	h = (h ^ (h >> 16u)) * 0x45d9f3bu;
	return h ^ (h >> 16u);
}
float night_unit(uint h) {
	return float(h & 0xFFFFFFu) / 16777216.0;
}
vec2 night_state(vec3 at) {
	ivec3 cell = ivec3(floor(at / vec3(%s, %s, %s)));
	uint house = night_hash(cell.x, cell.y, cell.z);
	bool dark = night_unit(house) < %s;
	float share = mix(%s, %s, night_unit(night_hash(int(house & 0xFFFFu), 7, 11)));
	float tone = night_unit(night_hash(int(house & 0xFFFFu), 13, 17));
	ivec3 own = ivec3(floor(at * 2.0));
	bool lit = !dark && night_unit(night_hash(own.x, own.y, own.z)) < share;
	return vec2(lit ? 1.0 : 0.0, tone);
}
""" % [HOUSEHOLD.x, HOUSEHOLD.y, HOUSEHOLD.z, DARK, SHARE.x, SHARE.y]
	var light := """
	{
		vec3 tint = mix(vec3(%s, %s, %s), vec3(%s, %s, %s), night_window.y);
		// The glass's own picture (its leading and panes) shows in the light.
		float pane = 0.35 + 0.65 * clamp(dot(ALBEDO, vec3(0.3, 0.6, 0.1)) * 2.0, 0.0, 1.0);
		// Stained glass: the light in the glass's own colours.
		vec3 stain = mix(vec3(1.0), ALBEDO / max(max(ALBEDO.r, max(ALBEDO.g, ALBEDO.b)), 0.05), night_stain);
		// Seen edge on (a round tower's tall windows from the side), the
		// glass is mostly hidden in its reveal: dim, not a bright sliver.
		float facing = mix(0.08, 1.0, smoothstep(0.25, 0.75, abs(dot(NORMAL, VIEW))));
		EMISSION = tint * stain * night_light * pane * facing * night_window.x;
	}
""" % [CANDLE.r, CANDLE.g, CANDLE.b, WARM.r, WARM.g, WARM.b]
	var out := code
	var at := out.find("\n", out.find("shader_type"))
	out = out.insert(at + 1, head)
	# In vertex(): the state, from the baked colour (far) or the piece's
	# own transform (near).
	var v := out.find("void vertex()")
	if v < 0:
		out += "\nvoid vertex() {\n}\n"
		v = out.find("void vertex()")
	var open := out.find("{", v)
	out = out.insert(open + 1, "\n\tnight_window = %s;\n" % ("COLOR.rg" if far else "night_state(MODEL_MATRIX[3].xyz)"))
	# At the end of fragment(): its closing brace is the last of the code
	# for these shaders (written by dither_fade.gd, fragment last).
	var f := out.find("void fragment()")
	var close := out.rfind("}")
	if f >= 0 and close > f:
		out = out.insert(close, light)
	return out


## Give the near houses' glass (the multimeshes of `houses` drawn from 0 m)
## the night material, before kit_lod.gd sets the kits up: changed after,
## Godot would give each piece's fade values (dither_fade.gd) their room
## again. The far squares are baked with theirs (kit_lod.gd, `night_glass`).
## The meshes are shared with v2 as loaded (and so with a day map loaded in
## the same session): what each surface had is added to `restore`, [mesh,
## surface, material], for `put_back` when the night map goes.
static func apply(houses: Node, restore: Array) -> int:
	var count := 0
	var done := {}
	for child in houses.get_children():
		var mmi := child as MultiMeshInstance3D
		if mmi == null or mmi.visibility_range_begin > 0.0:
			continue
		var mm := mmi.multimesh
		if mm == null or mm.mesh == null or done.has(mm.mesh):
			continue
		done[mm.mesh] = true
		for s in mm.mesh.get_surface_count():
			var m := mm.mesh.surface_get_material(s)
			if is_glass(m):
				restore.append([mm.mesh, s, m])
				mm.mesh.surface_set_material(s, night_material(m))
				count += 1
	return count


## Put back what `apply` (or the like) changed on shared meshes.
static func put_back(restore: Array) -> void:
	for item: Array in restore:
		var mesh := item[0] as Mesh
		if is_instance_valid(mesh):
			mesh.surface_set_material(item[1], item[2])
	restore.clear()


## The kit material a faded copy was made from (dither_fade.gd keeps the
## name), for telling glass apart.
static func _source(m: Material) -> Material:
	return m
