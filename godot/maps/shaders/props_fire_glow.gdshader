shader_type spatial;
// The cheap stand-in for a fire's light (maps/props/fire.gd): a soft warm
// disc laid on the paving under a fire, or on the wall behind a torch,
// added to what is there as if it were lit. One MultiMesh of flat quads for
// every fire, one draw; it flickers with its fire (same seed, same noise as
// the flame) and is all but gone by day.
//
// Instance: the transform puts the unit quad (X and Z from -0.5 to 0.5, Y
// its normal) where the disc lies; its X and Z lengths are the disc's
// width. Custom data: x = the fire's seed, y = strength, z = redness
// (0 an open fire, 1 a forge's deep glow).
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

#include "props_fire.gdshaderinc"

/// 0 by day, 1 at night.
uniform float lamp = 0.0;
/// How strong the glow is by day and at night.
uniform vec2 gain = vec2(0.012, 0.55);
/// It fades out from here to `far` m from the camera, which also keeps the
/// far ones from adding up into a haze.
uniform float far = 260.0;

varying flat vec4 custom;
varying float fade;

void vertex() {
	custom = INSTANCE_CUSTOM;
	vec3 centre = MODEL_MATRIX[3].xyz;
	float d = distance(centre, CAMERA_POSITION_WORLD);
	fade = 1.0 - smoothstep(far * 0.7, far, d);
}

void fragment() {
	float r = length(UV - 0.5) * 2.0;
	if (r >= 1.0) {
		discard;
	}
	// Bright close under the fire, a long soft tail, nothing at the edge.
	float fall = (1.0 - r * r) * (1.0 - r * r) / (1.0 + r * r * 14.0);
	float flick = fire_flicker(custom.x, TIME);
	vec3 warm = mix(vec3(1.0, 0.52, 0.18), vec3(1.0, 0.3, 0.07), custom.z);
	ALBEDO = warm * fall * flick * custom.y * mix(gain.x, gain.y, lamp) * fade;
}
