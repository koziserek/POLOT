shader_type spatial;
// Washing lines (maps/props/laundry.gd): a thin three-sided rope along
// local x from 0 to 1, sagging and swinging here so that it moves with the
// garments pegged on it (props_laundry_wind.gdshaderinc).
//
// Instance transform: X from one end of the rope to the other (its length
// is the span), Y straight up, Z the line's horizontal normal, both of
// length 1, so the sag and the swing below are in metres.
// Instance colour: the rope's colour. Custom: x the sag at the middle, m;
// w the line's phase (the same number its garments carry).

#include "props_laundry_wind.gdshaderinc"
#include "clouds.gdshaderinc"

varying vec3 wpos;

void vertex() {
	float u = clamp(VERTEX.x, 0.0, 1.0);
	float weight = 4.0 * u * (1.0 - u);
	VERTEX.y -= INSTANCE_CUSTOM.x * weight;
	VERTEX.z += laundry_line_swing(weight, INSTANCE_CUSTOM.w, MODEL_MATRIX[2].xyz);
	// Lines are dropped whole, with their garments (same phase, same test).
	if (laundry_hash(vec3(INSTANCE_CUSTOM.w, 0.0, 1.0)) > keep) {
		VERTEX = vec3(0.0);
	}
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	ALBEDO = COLOR.rgb * cloud_light(wpos);
	ROUGHNESS = 0.9;
	SPECULAR = 0.2;
}
