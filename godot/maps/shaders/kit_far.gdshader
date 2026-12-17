// The bought kits' houses seen from afar (maps/kit_lod.gd): a whole square
// of pieces in one draw, each vertex saying which of the kits' materials it
// is (COLOR.r * 255). That material's pictures are layers of the arrays
// below, at 512 pixels (copied from the smaller sizes the textures already
// have); its colour, roughness, metalness and normal strength are in the
// uniform arrays, as StandardMaterial3D has them.
shader_type spatial;
render_mode cull_disabled;

const int MAX = 64;

uniform sampler2DArray albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray rough_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
// Per material: albedo colour.
uniform vec4 tint[MAX];
// x roughness, y metallic, z normal strength, w unused.
uniform vec4 values[MAX];
// Layers of the albedo, normal and roughness arrays (-1: none), w unused.
uniform vec4 layers[MAX];
// Which channel of the roughness picture is roughness, and which metalness.
uniform vec4 rough_channel[MAX];
uniform vec4 metal_channel[MAX];

varying flat int which;

void vertex() {
	which = clamp(int(COLOR.r * 255.0 + 0.5), 0, MAX - 1);
}

void fragment() {
	vec4 l = layers[which];
	vec4 v = values[which];
	vec3 albedo = tint[which].rgb;
	if (l.x >= 0.0) {
		albedo *= texture(albedo_tex, vec3(UV, l.x)).rgb;
	}
	ALBEDO = albedo;
	float rough = v.x;
	float metal = v.y;
	if (l.z >= 0.0) {
		vec4 r = texture(rough_tex, vec3(UV, l.z));
		rough *= dot(r, rough_channel[which]);
		metal *= dot(r, metal_channel[which]);
	}
	ROUGHNESS = rough;
	METALLIC = metal;
	if (l.y >= 0.0) {
		NORMAL_MAP = texture(normal_tex, vec3(UV, l.y)).rgb;
		NORMAL_MAP_DEPTH = v.z;
	}
}
