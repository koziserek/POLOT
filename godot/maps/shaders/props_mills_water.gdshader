shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_opaque;
// The water at a mill (maps/props/mills.gd): the head race, the launder, the
// sheet spilling onto the wheel, the tail race and the foam where the water
// strikes. UV is in metres, UV.y downstream; UV2.x the kind (0 running
// water, 1 a falling sheet, 2 foam and splash), UV2.y how fast it runs, m/s.

uniform vec3 deep : source_color = vec3(0.10, 0.13, 0.11);
uniform vec3 foam : source_color = vec3(0.86, 0.89, 0.88);

varying vec2 kind;
varying vec3 wpos;

float hash2(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash2(i), hash2(i + vec2(1.0, 0.0)), f.x),
			mix(hash2(i + vec2(0.0, 1.0)), hash2(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	kind = UV2;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float t = mod(TIME, 600.0);
	float speed = kind.y;
	vec2 m = UV;
	if (kind.x > 1.5) {
		// Foam: blobs that boil up and fade, pushed downstream.
		vec2 q = m * 3.0 + vec2(0.0, -t * speed);
		float n = noise(q) * 0.6 + noise(q * 2.3 + vec2(t * 0.7, 3.1)) * 0.4;
		// Fade out towards the card's edges (UV2 is in metres; COLOR.a is the edge falloff).
		float a = smoothstep(0.32, 0.6, n) * smoothstep(0.0, 0.5, COLOR.a);
		ALBEDO = foam;
		ALPHA = a * 0.9;
		ROUGHNESS = 0.6;
		BACKLIGHT = foam * 0.4;
	} else if (kind.x > 0.5) {
		// A falling sheet: white streaks racing down, torn towards the bottom.
		vec2 q = vec2(m.x * 6.0, m.y * 0.9 - t * speed);
		float streak = noise(q) * 0.65 + noise(q * vec2(2.0, 3.0)) * 0.35;
		float white = smoothstep(0.35, 0.8, streak);
		ALBEDO = mix(deep * 2.5, foam, 0.35 + white * 0.6);
		ALPHA = (0.7 + 0.3 * white) * COLOR.a;
		ROUGHNESS = 0.15;
		BACKLIGHT = foam * 0.3;
	} else {
		// Running water: dark and glossy, with ripples and flecks of foam
		// carried along at its own speed.
		vec2 q = vec2(m.x * 2.5, m.y * 0.8 - t * speed * 0.8);
		float n = noise(q) * 0.6 + noise(q * 2.7 + 5.0) * 0.4;
		float fleck = smoothstep(0.72, 0.9, noise(q * 1.7 + vec2(1.3, -t * speed * 0.6)));
		ALBEDO = mix(deep, foam, fleck * 0.6 * COLOR.r);
		ALPHA = 0.86;
		ROUGHNESS = 0.08 + 0.12 * n;
		// Ripples tilt the surface a little.
		NORMAL_MAP = normalize(vec3(n - 0.5, noise(q + 3.7) - 0.5, 2.0)) * 0.5 + 0.5;
		METALLIC = 0.0;
		SPECULAR = 0.4;
	}
}
