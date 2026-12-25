// Shared by the fire props' shaders (maps/props/fire.gd): small noise
// functions made here (no texture), and the one flicker every part of a
// fire follows (flame, coals, glow on the ground), so that they all breathe
// together. `seed` is the fire's own number.

float fire_hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float fire_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = fire_hash(i);
	float b = fire_hash(i + vec2(1.0, 0.0));
	float c = fire_hash(i + vec2(0.0, 1.0));
	float d = fire_hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// Each octave turned a little, so the noise's square lattice does not show
// as steps along the flame's torn edges.
float fire_fbm(vec2 p) {
	const mat2 turn = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	vec2 q = turn * p * 2.03 + 7.1;
	return fire_noise(p) * 0.55 + fire_noise(q) * 0.3 + fire_noise(turn * q * 2.02 + 3.7) * 0.15;
}

// Noise along time alone, 0..1.
float fire_wobble(float t, float seed) {
	return fire_noise(vec2(t, seed * 17.0));
}

// How bright the fire is just now, about 0.8 to 1.15: a slow breath and a
// quick flutter.
float fire_flicker(float seed, float t) {
	return 0.8 + 0.22 * fire_wobble(t * 1.7, seed) + 0.13 * fire_wobble(t * 9.0, seed + 3.0);
}
