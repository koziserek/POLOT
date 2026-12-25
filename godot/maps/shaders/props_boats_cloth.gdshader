shader_type spatial;
render_mode cull_disabled;
// Boats and waterside works, the light parts a drone flies through: sails,
// pennants, nets hung to dry, rigging (maps/props/boats.gd). Seen from both
// sides, cast no shadow (the caller turns it off). A set sail bellies with
// the wind across it, a pennant streams downwind (hangs in a calm), a net
// sways; then the boat's own bob and swing, as the solid parts have it.
// See props_boats.gdshaderinc for what the meshes and instances carry.

#include "props_boats.gdshaderinc"

/// 1 where the normal is worked out per pixel (the shape is moved too much
/// for the mesh's own).
varying flat float bent;

void vertex() {
	vec4 c = INSTANCE_CUSTOM;
	rnd = hash1(MODEL_MATRIX[3].xyz);
	// Net panels are one unit mesh stretched per instance: UV to metres.
	grain = UV * vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
	finish = floor(UV2.y + 0.001);
	param = fract(UV2.y + 0.001);
	wet_h = 99.0;
	afloat = 1.0;
	bent = 0.0;
	vec3 v = VERTEX;
	vec3 n = NORMAL;
	float flex = UV2.x;
	vec3 wl = inverse(mat3(MODEL_MATRIX)) * wind;
	float ws = length(wind);
	if (flex < -0.5) {
		// A furled sail: gone when the sail is set.
		if (c.r < -1.5) {
			v = vec3(0.0);
		}
	} else if (flex > 0.5 && flex < 2.5) {
		// A set sail across the boat (its face looks along X), hung from the
		// yard: it bellies downwind, the more the stronger the wind along
		// the boat, and flutters a little. Gone when furled.
		if (c.r > -1.5) {
			v = vec3(0.0);
		} else {
			float weight = flex - 1.0;
			float push = wl.x;
			float fill = smoothstep(0.3, 8.0, abs(push));
			float side = push >= 0.0 ? 1.0 : -1.0;
			float gust = 0.9 + 0.1 * sin(TIME * 0.7 + rnd * 6.0);
			v.x += weight * (0.25 + 1.05 * fill * gust) * side;
			v.x += weight * (0.03 + 0.006 * ws) * sin(TIME * (1.6 + 0.15 * ws) + UV.x * 1.1 + UV.y * 0.8);
			v.z += weight * clamp(wl.z * 0.03, -0.4, 0.4);
			bent = 1.0;
		}
	} else if (flex > 2.5 && flex < 4.5) {
		// A pennant: built along +X from where it is tied (UV in metres from
		// there), turned to stream downwind, hanging down in a calm.
		float loose = flex - 3.0;
		vec3 attach = v - vec3(UV.x, UV.y, 0.0);
		vec2 d = length(wl.xz) > 0.2 ? normalize(wl.xz) : vec2(1.0, 0.0);
		float stream = smoothstep(0.3, 6.0, length(wl.xz));
		vec3 along = normalize(mix(vec3(0.05, -1.0, 0.0), vec3(d.x, -0.08, d.y), stream));
		vec3 sidev = vec3(-d.y, 0.0, d.x);
		vec3 across = normalize(cross(sidev, along));
		float u = UV.x;
		float wave = sin(TIME * (3.0 + 0.5 * ws) - u * 2.5 + rnd * 6.0) * (0.04 + 0.012 * ws) * u * loose;
		wave += sin(TIME * (5.1 + 0.6 * ws) - u * 4.3 + rnd * 3.0) * (0.01 + 0.004 * ws) * u * loose;
		v = attach + along * u + across * UV.y + sidev * wave;
		bent = 1.0;
	} else if (flex > 4.5) {
		// Cloth or a net hanging from its top edge: sways about its face (Z).
		float weight = flex - 5.0;
		v.xz += wl.xz * weight * 0.015;
		v.z += weight * (0.04 + 0.01 * ws) * sin(TIME * (1.3 + 0.1 * ws) + UV.x * 1.7 + rnd * 6.0);
	}
	ride(v, n, c, TIME);
	VERTEX = v;
	NORMAL = n;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 fw2 = fwidth(grain);
	float fw = max(fw2.x, fw2.y);
	if (int(finish + 0.5) == 6) {
		// A net: holes between the twine while they can be seen, then a
		// screen of dots that lets as much through.
		vec2 q = abs(fract(grain / 0.06) - 0.5) * 2.0;
		float twine = max(q.x, q.y);
		if (fw < 0.012) {
			if (twine < 0.84) {
				discard;
			}
		} else if (hash2(floor(FRAGCOORD.xy)) > 0.45) {
			discard;
		}
	}
	if (bent > 0.5) {
		vec3 nn = normalize(cross(dFdy(VERTEX), dFdx(VERTEX)));
		NORMAL = nn.z < 0.0 ? -nn : nn;
	}
	vec3 col;
	float rough;
	float metal;
	vec3 glow;
	surface(grain, finish, param, wet_h, rnd, 0.0, COLOR.rgb, fw, col, rough, metal, glow);
	ALBEDO = col * cloud_light(wpos);
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = 0.3;
	BACKLIGHT = col * 0.35;
}
