shader_type spatial;
// Mist and fog by night (citadel_v2_night.gd), worked out per pixel: over
// the screen, how much fog lies between the camera and what each pixel
// shows, summed exactly over a few layers, each a closed form along the
// view ray (no marching, no grid). What stands in fog is then always
// between its own colour and the fog's: a dark tree in pale mist is
// darker than the mist, never ringed with light (as the volumetric fog's
// grid of cells metres across did).
//
// The layers: outside the outer wall, mist over the fields, thickest at
// the plain's level and thinning upward, in slow drifts; inside, a slab of
// fog in each tier from its floor to the top of the wall that holds it
// (thick in tiers 1 and 2, less in 3, thin in 4 and 5, none above), like
// water standing in terraced basins.
//
// Drawn last of the transparent things (render priority 127), so that it
// also veils the lantern pools and glints behind it.
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled, fog_disabled;

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D noise_tex : repeat_enable, filter_linear;
/// The fog's light: the haze's colour lit by the sky, and more of it
/// towards the moon (forward scatter).
uniform vec3 fog_colour : source_color = vec3(0.16, 0.2, 0.28);
uniform vec3 moon_dir = vec3(0.0, 0.5, 0.866);
uniform float moon_scatter = 0.8;
/// The tiers' fog: how much of the moonlight it gets (walled in, much of it
/// in the walls' and houses' shadow), and the lanterns' warm light in it.
uniform float city_dim = 0.5;
uniform vec3 city_light : source_color = vec3(0.03, 0.02, 0.012);
/// How far the sky counts as, for fog in front of it (m).
uniform float sky_distance = 1280.0;
/// All densities times this (1: as set; 0.5: half).
uniform float scale = 1.0;
/// Outside, two layers, each (extinction per metre at y = 0, scale height
/// m): the mist on the ground, in drifts, and the haze above it; and the
/// radius inside which they give way to the tiers.
uniform vec2 outside_mist = vec2(0.04, 6.0);
uniform vec2 outside_haze = vec2(0.003, 60.0);
uniform float outside_radius = 470.0;
/// Tiers: per slab, (inner radius, outer radius, floor y, top y) and
/// (extinction per metre at the floor, scale height m).
uniform vec4 slab_shape[6];
uniform vec2 slab_fog[6];
uniform int slabs = 0;

// The stretch [t0, t1] of the ray o + t d inside the vertical cylinder of
// radius r round the y axis; empty when t0 >= t1.
vec2 cylinder(vec3 o, vec3 d, float r) {
	float a = dot(d.xz, d.xz);
	float c = dot(o.xz, o.xz) - r * r;
	if (a < 1e-8) {
		return c <= 0.0 ? vec2(-1e9, 1e9) : vec2(1.0, 0.0);
	}
	float b = dot(o.xz, d.xz);
	float disc = b * b - a * c;
	if (disc <= 0.0) {
		return vec2(1.0, 0.0);
	}
	float root = sqrt(disc);
	return vec2((-b - root) / a, (-b + root) / a);
}

// Optical depth of fog sigma * exp(-(y - y0) / h) along the ray from s0 to
// s1 (s0 < s1).
float exp_fog(vec3 o, vec3 d, float s0, float s1, float y0, float sigma, float h) {
	float len = s1 - s0;
	if (len <= 0.0) {
		return 0.0;
	}
	float start = exp(-(o.y + d.y * s0 - y0) / h);
	float k = len * d.y / h;
	// len * (1 - exp(-k)) / k, which is len as k goes to 0.
	float through = abs(k) < 1e-4 ? len : len * (1.0 - exp(-k)) / k;
	return sigma * start * through;
}

// One tier's slab: between radii rin and rout, from y0 to y1.
float slab(vec3 o, vec3 d, float len, vec4 shape, vec2 fog) {
	// Within its heights.
	vec2 y;
	if (abs(d.y) < 1e-6) {
		if (o.y < shape.z || o.y > shape.w) {
			return 0.0;
		}
		y = vec2(0.0, len);
	} else {
		float a = (shape.z - o.y) / d.y;
		float b = (shape.w - o.y) / d.y;
		y = vec2(max(min(a, b), 0.0), min(max(a, b), len));
	}
	if (y.x >= y.y) {
		return 0.0;
	}
	// Within the outer cylinder.
	vec2 outer = cylinder(o, d, shape.y);
	vec2 span = vec2(max(y.x, outer.x), min(y.y, outer.y));
	if (span.x >= span.y) {
		return 0.0;
	}
	// Less what is within the inner one: up to two pieces.
	vec2 inner = cylinder(o, d, shape.x);
	float h = max(fog.y, 0.5);
	if (inner.x >= inner.y || inner.y <= span.x || inner.x >= span.y) {
		return exp_fog(o, d, span.x, span.y, shape.z, fog.x, h);
	}
	return exp_fog(o, d, span.x, max(inner.x, span.x), shape.z, fog.x, h)
		+ exp_fog(o, d, min(inner.y, span.y), span.y, shape.z, fog.x, h);
}

void vertex() {
	// The quad over the whole screen, whatever the camera.
	POSITION = vec4(VERTEX.xy * 2.0, 0.5, 1.0);
}

void fragment() {
	float depth = texture(depth_tex, SCREEN_UV).r;
	vec4 at = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	vec3 view = at.xyz / at.w;
	vec3 o = CAMERA_POSITION_WORLD;
	// The direction from the near plane (the sky has no depth to go by).
	vec4 near = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, 1.0, 1.0);
	vec3 d = normalize((INV_VIEW_MATRIX * vec4(near.xyz / near.w, 0.0)).xyz);
	// The sky (nothing drawn there) counts as far off.
	float len = depth <= 1e-7 ? sky_distance : min(length(view), sky_distance);

	// Outside: the ray's stretch beyond the outer wall's radius.
	float out_tau = 0.0;
	vec2 wall = cylinder(o, d, outside_radius);
	float drift_at = min(len, 400.0) * 0.5;
	vec2 drift_xz = o.xz + d.xz * drift_at;
	// Only broad drifts: finer noise, sampled once per ray, streaks.
	float drift = texture(noise_tex, drift_xz / 260.0).r;
	float drifts = mix(0.4, 1.6, smoothstep(0.2, 0.8, drift));
	for (int layer = 0; layer < 2; layer++) {
		vec2 f = layer == 0 ? outside_mist : outside_haze;
		float tau_l;
		if (wall.x >= wall.y || wall.y <= 0.0 || wall.x >= len) {
			tau_l = exp_fog(o, d, 0.0, len, 0.0, f.x, f.y);
		} else {
			tau_l = exp_fog(o, d, 0.0, max(wall.x, 0.0), 0.0, f.x, f.y)
				+ exp_fog(o, d, min(wall.y, len), len, 0.0, f.x, f.y);
		}
		out_tau += tau_l * (layer == 0 ? drifts : 1.0);
	}

	float city_tau = 0.0;
	for (int i = 0; i < slabs; i++) {
		city_tau += slab(o, d, len, slab_shape[i], slab_fog[i]);
	}
	float tau = (out_tau + city_tau) * scale;
	if (tau < 1e-4) {
		discard;
	}
	float toward = max(dot(d, normalize(moon_dir)), 0.0);
	vec3 light = fog_colour * (1.0 + moon_scatter * toward * toward * toward);
	float city = city_tau / max(out_tau + city_tau, 1e-6);
	light = light * mix(1.0, city_dim, city) + city_light * city;
	ALBEDO = light;
	ALPHA = 1.0 - exp(-tau);
}
