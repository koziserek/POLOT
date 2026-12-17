shader_type spatial;
// One glowing point of the lit city seen from afar (maps/night_glints.gd):
// a quad facing the camera at its instance's place, its size the instance's
// scale but never under `pixels` pixels across, dimmed as it is drawn larger
// than itself; its colour and brightness
// in the instance's custom data. Hidden behind what stands in front of it,
// added to what is behind. It comes in beyond `near` m.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform float near = 220.0;
uniform float pixels = 1.4;
/// The height of the 3D picture in pixels (night_glints.gd keeps it
/// up to date: VIEWPORT_SIZE is not to be had here).
uniform float screen_h = 1080.0;

varying vec4 glint;

void vertex() {
	vec3 centre = MODEL_MATRIX[3].xyz;
	float own = length(MODEL_MATRIX[0].xyz);
	float d = distance(centre, CAMERA_POSITION_WORLD);
	// One pixel at that distance, m.
	float pixel = 2.0 * d / (PROJECTION_MATRIX[1][1] * screen_h);
	float size = max(own, pixels * pixel);
	float keep = own / size;
	vec3 right = INV_VIEW_MATRIX[0].xyz;
	vec3 up = INV_VIEW_MATRIX[1].xyz;
	// Drawn a little towards the camera, clear of the wall the window or
	// lantern is set in.
	vec3 toward = normalize(CAMERA_POSITION_WORLD - centre);
	vec3 world = centre + toward * (size * 0.6 + 0.4) + (right * VERTEX.x + up * VERTEX.y) * size;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
	// (Not dimmed as it is drawn larger than itself, only a little: a
	// light seen from afar fills its pixel, as the eye sees it.)
	glint = vec4(INSTANCE_CUSTOM.rgb, INSTANCE_CUSTOM.a * sqrt(keep) * smoothstep(near, near * 1.5, d));
}

void fragment() {
	float r = length(UV - 0.5) * 2.0;
	// (A flat middle: a point a pixel or two across is mostly its middle.)
	ALBEDO = glint.rgb * glint.a * (1.0 - smoothstep(0.5, 1.0, r));
}
