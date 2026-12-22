shader_type spatial;
// The one material of a drawn craft (craft_kit.gd): each vertex carries its
// paint. COLOR.rgb is the colour (sRGB), UV.x how metallic and UV.y how
// rough it is, COLOR.a what kind: 1 plain, 0.5 carbon cloth, 0 a light.

// Width of one tow of the cloth, m, and how strongly it shows.
uniform float tow = 0.0017;
uniform float weave : hint_range(0.0, 1.0) = 0.55;
uniform float glow = 5.0;

varying vec3 place;
varying vec3 facing;

void vertex() {
	place = VERTEX;
	facing = NORMAL;
}

void fragment() {
	vec3 colour = pow(COLOR.rgb, vec3(2.2));
	float rough = UV.y;
	if (COLOR.a < 0.25) {
		EMISSION = colour * glow;
		colour *= 0.4;
	} else if (COLOR.a < 0.75) {
		// A 2/2 twill: each tow goes over two and under two, a step along
		// in every row. Where a tow is on top its fibres lie along it and
		// its back is round, which is all that catches the light.
		vec2 p = place.xz / tow;
		vec2 cell = floor(p);
		vec2 in_cell = fract(p) - 0.5;
		bool along_x = mod(cell.x - cell.y, 4.0) < 2.0;
		float across = along_x ? in_cell.y : in_cell.x;
		// Fades out where the tows get smaller than a pixel, and on edges.
		float show = weave * clamp(1.5 - 1.2 * (fwidth(p.x) + fwidth(p.y)), 0.0, 1.0) * smoothstep(0.6, 0.9, abs(facing.y));
		vec3 lean = along_x ? vec3(0.0, 0.0, across) : vec3(across, 0.0, 0.0);
		NORMAL = normalize(NORMAL + (VIEW_MATRIX * MODEL_MATRIX * vec4(lean, 0.0)).xyz * 0.9 * show);
		colour *= 1.0 + show * (along_x ? 0.5 : -0.3);
		rough = mix(rough, along_x ? rough * 0.8 : rough * 1.2, show);
	}
	ALBEDO = colour;
	METALLIC = UV.x;
	ROUGHNESS = rough;
}
