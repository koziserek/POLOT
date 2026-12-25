shader_type spatial;
// The poles, crossbars, brackets and finials of maps/props/flags.gd:
// stretched unit cylinders and balls from MultiMeshes. Instance colour: rgb
// the colour (sRGB), a 1 for wood, 0 for gilt or iron.

void fragment() {
	float metal = 1.0 - COLOR.a;
	vec3 c = pow(COLOR.rgb, vec3(2.2));
	// Wood: faint grain streaks along the pole.
	float grain = 0.92 + 0.08 * sin(UV.x * 80.0 + sin(UV.y * 9.0) * 2.0);
	ALBEDO = c * mix(grain, 1.0, metal);
	METALLIC = metal;
	ROUGHNESS = mix(0.8, 0.35, metal);
}
