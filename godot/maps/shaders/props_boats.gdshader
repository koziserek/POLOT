shader_type spatial;
// Boats and waterside works, the solid parts: hulls, decks, masts, piles,
// posts, racks (maps/props/boats.gd). See props_boats.gdshaderinc for what
// the meshes and instances carry. Boats bob and swing here; nothing else
// moves.

#include "props_boats.gdshaderinc"

void vertex() {
	vec4 c = INSTANCE_CUSTOM;
	rnd = hash1(MODEL_MATRIX[3].xyz);
	if (c.r < 0.0) {
		grain = UV;
		finish = floor(UV2.y + 0.001);
		param = fract(UV2.y + 0.001);
		wet_h = VERTEX.y;
		afloat = 1.0;
		vec3 v = VERTEX;
		vec3 n = NORMAL;
		// Things shown in one state only (oars stowed one way or the other).
		if ((UV2.x < -0.5 && c.r < -1.5) || (UV2.x > 0.5 && UV2.x < 2.5 && c.r > -1.5)) {
			v = vec3(0.0);
		}
		ride(v, n, c, TIME);
		VERTEX = v;
		NORMAL = n;
	} else {
		vec3 size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
		grain = box_grain(VERTEX, NORMAL, UV, size);
		finish = floor(c.r + 0.001);
		param = fract(c.r + 0.001);
		wet_h = c.a > 0.5 ? (MODEL_MATRIX * vec4(VERTEX, 1.0)).y - c.b : 99.0;
		afloat = 0.0;
	}
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 col;
	float rough;
	float metal;
	vec3 glow;
	vec2 fw2 = fwidth(grain);
	surface(grain, finish, param, wet_h, rnd, afloat, COLOR.rgb, max(fw2.x, fw2.y), col, rough, metal, glow);
	ALBEDO = col * cloud_light(wpos);
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = 0.35;
	EMISSION = glow;
}
