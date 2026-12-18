shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform, specular_disabled, diffuse_lambert_wrap, shadows_disabled;
// Spray where falling water lands (citadel_water.gd): soft puffs facing the
// camera, each rising, swelling and thinning out over and over at its own
// pace, torn by noise; faded where they meet the ground or the water
// (from the depth buffer), so no hard edges. Lit as the scene is (white by
// day, moonlit by night). Instance custom data: phase, size (m), rise (m),
// pace (cycles a second).

uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform float opacity = 0.38;
uniform vec3 colour : source_color = vec3(0.93, 0.95, 0.97);

varying float fade;
varying float phase;

void vertex() {
	phase = INSTANCE_CUSTOM.x;
	float t = fract(TIME * INSTANCE_CUSTOM.w + phase);
	// Up, and drifting a little with the air.
	vec3 centre = MODEL_MATRIX[3].xyz + vec3(sin(phase * 40.0 + TIME * 0.3), 0.0, cos(phase * 23.0 + TIME * 0.25)) * t * 1.5
			+ vec3(0.0, t * INSTANCE_CUSTOM.z, 0.0);
	float size = INSTANCE_CUSTOM.y * mix(0.55, 1.35, t);
	fade = sin(3.14159 * t);
	vec3 right = INV_VIEW_MATRIX[0].xyz;
	vec3 up = INV_VIEW_MATRIX[1].xyz;
	vec3 world = centre + (right * VERTEX.x + up * VERTEX.y) * size;
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float soft = 1.0 - smoothstep(0.15, 1.0, length(q));
	float n = texture(noise_tex, UV * 0.6 + vec2(phase * 7.3, phase * 3.1 - TIME * 0.04)).r;
	float torn = smoothstep(0.25, 0.75, n);
	// Soft where it meets what is behind it.
	float depth = texture(depth_tex, SCREEN_UV).r;
	vec4 at = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	float gap = VERTEX.z - at.z / at.w;
	float meet = clamp(gap / 2.0, 0.0, 1.0);
	ALBEDO = colour;
	ROUGHNESS = 1.0;
	BACKLIGHT = vec3(0.45);
	ALPHA = soft * torn * fade * meet * opacity;
}
