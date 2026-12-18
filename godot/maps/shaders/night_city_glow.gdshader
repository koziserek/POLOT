shader_type fog;
// The warm haze over the city by night (citadel_v2_night.gd): the light of
// thousands of windows and lanterns, scattered in the air above the tiers.
// Thickest low over the city's middle, thinning out to the edges of the
// volume (an ellipsoid) and with height.

uniform vec3 glow : source_color = vec3(1.0, 0.65, 0.4);
uniform float strength = 0.02;
uniform float thickness = 0.002;

void fog() {
	// UVW: 0..1 across the volume; the middle at 0.5.
	vec3 q = (UVW - 0.5) * 2.0;
	float inside = 1.0 - smoothstep(0.55, 1.0, length(q));
	float low = 1.0 - smoothstep(-0.6, 0.9, q.y);
	DENSITY = thickness * inside * low;
	EMISSION = glow * strength * inside * low;
	ALBEDO = vec3(0.6, 0.6, 0.65);
}
