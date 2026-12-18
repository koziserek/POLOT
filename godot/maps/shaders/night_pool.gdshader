shader_type spatial;
// A lantern's light on what is round it, beyond the real lights
// (maps/night_pools.gd): a box round the lantern (its back faces, so that it
// is drawn from inside too); in each pixel, the surface there is found from
// the depth and normal buffers, and the lantern's light added to it by its
// distance and the way it faces, falling off to nothing at the box's
// radius. In the instance's custom data: lamp post or not. Comes in from
// `near` m over `fade`, where the real lights (night_lights.gd) fade out.
render_mode unshaded, blend_add, depth_draw_never, depth_test_disabled, cull_front, shadows_disabled, fog_disabled;

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D normal_tex : hint_normal_roughness_texture, filter_nearest, repeat_disable;
uniform float near = 30.0;
uniform float fade = 26.0;
uniform float far = 1500.0;
uniform vec3 colour : source_color = vec3(1.0, 0.62, 0.30);
/// The light added close under a lantern, and a lamp post.
uniform vec2 strength = vec2(0.45, 0.7);

varying vec3 centre;
varying float radius;
varying float bright;

void vertex() {
	centre = MODEL_MATRIX[3].xyz;
	radius = length(MODEL_MATRIX[0].xyz);
	float d = distance(centre, CAMERA_POSITION_WORLD);
	// In from `near` over `fade`, out from `far` over its last fifth (a
	// lantern's pool is still some pixels across there: no pop).
	bright = mix(strength.x, strength.y, INSTANCE_CUSTOM.y) * smoothstep(near, near + fade, d)
			* (1.0 - smoothstep(far * 0.8, far, d));
	// Not drawn at all where it adds nothing.
	if (bright <= 0.0) {
		POSITION = vec4(2.0, 2.0, 2.0, 1.0);
	} else {
		// (Written once, POSITION is used for every vertex.)
		POSITION = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	}
}

void fragment() {
	float depth = texture(depth_tex, SCREEN_UV).r;
	vec4 at = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	vec3 view = at.xyz / at.w;
	vec3 lamp = (VIEW_MATRIX * vec4(centre, 1.0)).xyz;
	vec3 to = lamp - view;
	float d = length(to);
	if (d >= radius) {
		discard;
	}
	vec3 n = texture(normal_tex, SCREEN_UV).xyz * 2.0 - 1.0;
	float facing = max(dot(normalize(n), to / d), 0.0);
	// Inverse square near, to nothing at the radius.
	float x = d / radius;
	float fall = (1.0 - x * x) * (1.0 - x * x) / (1.0 + d * d * 0.05);
	ALBEDO = colour * bright * fall * facing;
}
