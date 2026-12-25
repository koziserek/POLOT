shader_type spatial;
// The iron, stone, wood and coals of the fire props (maps/props/fire.gd):
// stretched boxes and cylinders from MultiMeshes (citadel_soup.gd). The
// instance colour is the base colour. Custom data r picks the finish:
// 0 wrought iron (dark, patches of rust, a dull sheen), 1 stone, 2 wood,
// 3 glowing coals (black crust with cracks that glow and breathe with the
// fire); g = bands across the height (hoops on a bowl), b = how hot the
// coals are, a = the fire's seed (coals flicker with their flame).
// All the noise is made here; no texture.

#include "props_fire.gdshaderinc"

/// 0 by day, 1 at night: the coals' glow by night.
uniform float lamp = 0.0;
uniform vec2 gain = vec2(2.0, 4.5);

varying vec3 local;
varying vec3 wpos;
varying vec3 wnormal;
varying flat vec4 finish;

void vertex() {
	local = VERTEX;
	finish = INSTANCE_CUSTOM;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnormal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

// Noise on the surface in world space, picked by which way it faces, so it
// is not smeared along stretched sides.
float surface_noise(float scale) {
	vec3 a = abs(wnormal);
	vec2 p = a.y > max(a.x, a.z) ? wpos.xz : (a.x > a.z ? wpos.zy : wpos.xy);
	return fire_fbm(p * scale);
}

void fragment() {
	vec3 col = COLOR.rgb;
	float kind = finish.r;
	float rough = 0.8;
	float metal = 0.0;
	vec3 glow = vec3(0.0);
	if (kind < 0.5) {
		// Wrought iron: blackened, rusty where water sat.
		float n = surface_noise(7.0);
		float rust = smoothstep(0.5, 0.75, n + 0.12 * surface_noise(31.0));
		col = mix(col, vec3(0.30, 0.14, 0.06), rust * 0.85);
		col *= 0.8 + 0.35 * surface_noise(23.0);
		rough = mix(0.7, 0.95, rust);
		metal = mix(0.12, 0.0, rust);
	} else if (kind < 1.5) {
		// Stone: blotches and a few darker joints.
		col *= 0.85 + 0.25 * surface_noise(2.0);
		col *= 1.0 - 0.12 * smoothstep(0.6, 0.72, surface_noise(9.0));
		rough = 0.9;
	} else if (kind < 2.5) {
		// Wood: grain along its length.
		float grain = fire_noise(vec2(local.y * 3.0, (local.x + local.z) * 40.0));
		col *= 0.75 + 0.4 * grain;
		rough = 0.85;
	} else {
		// Coals: a black crust with glowing cracks; hotter in the middle.
		float n = fire_fbm(wpos.xz * 9.0 + vec2(0.0, TIME * 0.15));
		float m = fire_fbm(wpos.xz * 23.0 - vec2(TIME * 0.2, 0.0));
		float crack = smoothstep(0.42, 0.62, n * 0.6 + m * 0.5);
		float centre = 1.0 - smoothstep(0.1, 0.5, length(local.xz));
		float hot = finish.b * crack * (0.45 + 0.55 * centre)
				* fire_flicker(finish.a, TIME + n);
		col = mix(vec3(0.05, 0.04, 0.035), vec3(0.25, 0.06, 0.02), crack);
		vec3 c = mix(vec3(0.9, 0.12, 0.01), vec3(1.0, 0.5, 0.1), crack * centre);
		glow = c * hot * mix(gain.x, gain.y, lamp);
		rough = 1.0;
	}
	if (finish.g > 0.5) {
		// Hoops round a bowl or basket.
		col *= 1.0 - 0.45 * step(0.8, fract(local.y * finish.g + 0.1));
	}
	ALBEDO = col;
	ROUGHNESS = rough;
	METALLIC = metal;
	EMISSION = glow;
}
