shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;
// Falling water: a waterfall, a chute down a wall, a stepped cascade.
// UV.x runs across the stream (0..1), UV.y along it downstream, in metres.
// Fine streaks of foam pulled out along the fall (not blots), ridges across
// it that catch the light, ragged thin edges where the rock shows through,
// and the water whitening as it falls.

uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap_anisotropic;
/// How fast the water runs, m/s.
uniform float speed = 7.0;
uniform vec3 water : source_color = vec3(0.30, 0.52, 0.55);
/// 0 = mostly clear water with streaks of foam, 1 = all white.
uniform float white = 0.6;
/// How strongly the streaks stand out in relief.
uniform float relief = 0.6;

// The streaks at a point across (u) and along the run (r, m).
float streaks(float u, float r) {
	float a = texture(noise_tex, vec2(u * 2.3, r * 0.018)).r;
	float b = texture(noise_tex, vec2(u * 6.1 + 0.37, r * 0.045 + 0.5)).r;
	return a * 0.6 + b * 0.4;
}

void fragment() {
	float run = UV.y - TIME * speed;
	float s = streaks(UV.x, run);
	// Slow broad surges, a little slower than the water.
	float surge = texture(noise_tex, vec2(UV.x * 0.5 + 0.71, (UV.y - TIME * speed * 0.6) * 0.006)).r;
	float body = s + (surge - 0.5) * 0.5;
	// Whiter the further it has fallen.
	float fallen = smoothstep(0.0, 40.0, UV.y);
	float w = clamp(white + 0.25 * fallen, 0.0, 1.0);
	float foam = smoothstep(0.40 - 0.32 * w, 0.66 - 0.32 * w, body);

	// Ragged edges, thinning to nothing: the rock shows through.
	float edge = abs(UV.x - 0.5) * 2.0;
	float rag = texture(noise_tex, vec2((UV.x > 0.5 ? 0.31 : 0.77), run * 0.03)).r;
	float reach = 0.78 + 0.2 * rag;
	float thin = 1.0 - smoothstep(reach - 0.18, reach, edge);
	foam = max(foam, smoothstep(0.55, 1.0, edge / reach) * 0.85);
	ALPHA = thin * mix(0.7, 1.0, foam);

	// Relief: the slope of the streaks across the stream tilts the normal
	// (the direction across worked out from the screen derivatives; the
	// mesh has no tangents).
	float ds = streaks(UV.x + 0.01, run) - s;
	vec3 dp1 = dFdx(VERTEX);
	vec3 dp2 = dFdy(VERTEX);
	vec2 du1 = dFdx(UV);
	vec2 du2 = dFdy(UV);
	vec3 across = dp1 * du2.y - dp2 * du1.y;
	if (dot(across, across) > 1e-12) {
		NORMAL = normalize(NORMAL - normalize(across) * ds * 30.0 * relief);
	}

	vec3 clear = water * (0.65 + 0.7 * s);
	ALBEDO = mix(clear, vec3(0.92, 0.95, 0.96), foam);
	ROUGHNESS = mix(0.08, 0.55, foam);
	SPECULAR = 0.6;
	// Light through the thin water (its back lit by the sky).
	BACKLIGHT = vec3(0.25) * (1.0 - foam);
}
