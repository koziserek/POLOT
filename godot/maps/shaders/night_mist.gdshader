shader_type fog;
// Mist in the low ground by night (citadel_v2_night.gd): thickest at the
// plain's level, thinning to nothing at `top` metres, in drifts (two scales
// of noise, still: the map's mist does not move).

uniform sampler2D noise_tex : repeat_enable, filter_linear;
uniform float top = 22.0;
uniform float thickest = 0.012;
uniform vec3 colour : source_color = vec3(0.78, 0.82, 0.92);

void fog() {
	float y = WORLD_POSITION.y;
	float low = 1.0 - smoothstep(0.0, top, y);
	float drift = texture(noise_tex, WORLD_POSITION.xz / 260.0).r * 0.7 + texture(noise_tex, WORLD_POSITION.xz / 47.0 + 0.3).r * 0.3;
	DENSITY = thickest * low * low * smoothstep(0.25, 0.75, drift);
	ALBEDO = colour;
}
