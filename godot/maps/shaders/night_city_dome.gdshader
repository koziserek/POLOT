shader_type spatial;
// The warm glow over the city by night, from any distance
// (citadel_v2_night.gd): the light of its windows and lanterns scattered in
// the air above the tiers. Drawn on an ellipsoid round the city (its back
// faces, so that it is drawn from inside it too); each pixel adds as much
// glow as the stretch of its view ray inside the ellipsoid, up to what the
// ray meets first, thicker low down. One draw. (The volumetric fog reaches
// only some hundreds of metres from the camera: this is the glow seen from
// the fields and the air.)
render_mode unshaded, blend_add, depth_draw_never, depth_test_disabled, cull_front, shadows_disabled, fog_disabled;

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec3 centre = vec3(0.0, 110.0, 0.0);
uniform vec3 radii = vec3(560.0, 170.0, 560.0);
uniform vec3 glow : source_color = vec3(1.0, 0.72, 0.5);
/// Glow added per metre of ray through the thickest of it.
uniform float strength = 0.00045;

varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// From well inside, where it adds nothing (see `outside` below), not
	// drawn at all: its back faces would cover the whole screen.
	if (length((CAMERA_POSITION_WORLD - centre) / radii) < 0.9) {
		POSITION = vec4(2.0, 2.0, 2.0, 1.0);
	} else {
		// (Written once, POSITION is used for every vertex.)
		POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
		// Never cut off by the camera's far limit (the night map's view
		// distance is shorter than the far side of the ellipsoid from
		// outside it): the glow had a hole there, an oval with a hard rim.
		// Its depth is used for nothing (no depth test, no depth written).
		POSITION.z = POSITION.w * 0.5;
	}
}

void fragment() {
	vec3 eye = CAMERA_POSITION_WORLD;
	vec3 dir = normalize(world - eye);
	// The ray in the ellipsoid's own space (a unit sphere there).
	vec3 o = (eye - centre) / radii;
	vec3 d = dir / radii;
	float a = dot(d, d);
	float b = dot(o, d);
	float c = dot(o, o) - 1.0;
	float disc = b * b - a * c;
	if (disc <= 0.0) {
		discard;
	}
	float root = sqrt(disc);
	float t0 = max((-b - root) / a, 0.0);
	float t1 = (-b + root) / a;
	// What the ray meets first.
	float depth = texture(depth_tex, SCREEN_UV).r;
	vec4 at = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	float meets = length(at.xyz / at.w);
	// Against the sky it reads as a halo; against the ground or the
	// mountain behind, as a stain on them: less there. Eased over 200 m
	// round where the ray leaves the ellipsoid: switched there, whatever
	// stands against the sky inside the glow got a lighter outline.
	float sky = mix(0.4, 1.0, smoothstep(t1 - 100.0, t1 + 100.0, meets));
	t1 = min(t1, meets);
	float len = max(t1 - t0, 0.0);
	if (len <= 0.0) {
		discard;
	}
	// Thicker low down and in the middle: weighed at the stretch's middle.
	vec3 mid = (eye + dir * (t0 + t1) * 0.5 - centre) / radii;
	float weight = (1.0 - smoothstep(-0.7, 0.9, mid.y)) * (1.0 - smoothstep(0.3, 1.0, length(mid.xz)));
	// Seen from inside it, the glow is the volumetric fog's (shown near):
	// this one fades out as the camera comes into the city.
	float outside = smoothstep(0.9, 1.5, length(o));
	ALBEDO = glow * (1.0 - exp(-len * strength * weight * 3.0)) * 0.08 * sky * outside;
}
