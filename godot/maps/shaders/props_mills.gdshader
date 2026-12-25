shader_type spatial;
// Mills (maps/props/mills.gd): post mills, tower mills and water wheels, each
// piece one mesh made of boxes, drawn from MultiMeshes. Everything that turns
// turns here, in the vertex shader, so that no script runs per frame.
//
// Vertex data: COLOR is the surface's own colour; UV is where on the face in
// metres (UV.y along the grain, the slope or up the wall); UV2.x the finish:
//   0 plain, 1 timber (grain along UV.y), 2 lap boards (courses of UV2.y m
//   up UV.y), 3 shingles (courses of UV2.y m down UV.y), 4 canvas (cloths
//   along UV.y; UV2.y is how far from the hub the vertex is, for reefing),
//   5 stone (courses about UV2.y m high up UV.y), 6 dark (openings).
// Instance data: COLOR tints the whole thing; CUSTOM.r how it turns (0 not at
// all, 1 sails driven by the wind along the shaft, 2 steadily at CUSTOM.b
// rad/s), CUSTOM.g the angle it starts at, CUSTOM.a how far its canvas is
// reefed in calm weather (0 spread full, 1 bare frame). Turning is about the
// mesh's own Z axis (a windshaft, an axle), anticlockwise seen from +Z.

/// The wind, m/s, world axes (where the air goes). mills.gd's set_wind sets it.
uniform vec3 wind = vec3(0.0);
/// Sails stand still below this wind along the shaft, m/s.
uniform float sail_start = 3.0;
/// Sails gain this many turns a minute for every m/s above the start...
uniform float sail_rpm_per_ms = 6.0;
/// ...up to this many (a miller would not let them run faster).
uniform float sail_rpm_max = 20.0;

varying vec2 fin;
varying vec3 wpos;
varying flat vec3 seed;

float hash(vec3 p) {
	return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
}

float hash2(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash2(i), hash2(i + vec2(1.0, 0.0)), f.x),
			mix(hash2(i + vec2(0.0, 1.0)), hash2(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	fin = UV2;
	seed = MODEL_MATRIX[3].xyz;
	float mode = INSTANCE_CUSTOM.r;
	if (mode > 0.5) {
		float w = INSTANCE_CUSTOM.b;
		float blow = 0.0;
		if (mode < 1.5) {
			// The sails face into the wind: the air comes down the shaft from its front.
			vec3 front = normalize(MODEL_MATRIX[2].xyz);
			blow = max(-dot(wind, front), 0.0);
			w = min(sail_rpm_per_ms * max(blow - sail_start, 0.0), sail_rpm_max) * 0.10471976;
			// In a gale the miller takes in canvas: the cloth is drawn back
			// towards the heel of the sail.
			if (UV2.x > 3.5 && UV2.x < 4.5) {
				float reef = clamp(INSTANCE_CUSTOM.a + smoothstep(9.0, 15.0, blow) * 0.55, 0.0, 0.97);
				float heel = 1.5;
				float r = UV2.y;
				float r2 = heel + (r - heel) * (1.0 - reef);
				VERTEX.xy *= r2 / max(r, 0.01);
			}
		}
		float a = mod(TIME * w, 6.2831853) + INSTANCE_CUSTOM.g;
		mat2 turn = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a)));
		VERTEX.xy = turn * VERTEX.xy;
		NORMAL.xy = turn * NORMAL.xy;
	}
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// The colours are written as one picks them (sRGB); light works in linear.
	vec3 col = pow(max(COLOR.rgb, vec3(0.0)), vec3(2.2));
	float kind = fin.x;
	float rough = 0.88;
	float shade = 1.0;
	vec2 m = UV;
	float h = hash(seed);
	if (kind > 5.5) {
		// Openings: dark, a little warm deep inside.
		shade = 1.0;
		rough = 1.0;
	} else if (kind > 4.5) {
		// Stone: courses of uneven height, blocks of uneven length, joints
		// staggered, each block its own shade; pale lime mortar.
		float ch = max(fin.y, 0.1);
		float y = m.y / ch;
		float row = floor(y);
		float fy = fract(y);
		float len = 0.55 + 0.4 * hash(vec3(row, h, 4.0));
		float x = m.x / len + hash(vec3(row, 1.0, h)) * 7.0;
		float cell = floor(x);
		float fx = fract(x);
		vec2 fw = fwidth(vec2(x, y));
		float jx = smoothstep(0.0, 0.035 + fw.x, fx) * smoothstep(1.0, 0.965 - fw.x, fx);
		float jy = smoothstep(0.0, 0.05 + fw.y, fy) * smoothstep(1.0, 0.95 - fw.y, fy);
		float joint = jx * jy;
		joint = mix(joint, 0.85, smoothstep(0.3, 0.8, max(fw.x, fw.y)));
		float block = 0.7 + 0.5 * hash(vec3(row, cell, 5.0));
		vec3 mortar = col * vec3(1.15, 1.12, 1.05);
		col = mix(mortar * (0.8 + 0.2 * noise(m * 3.0)), col * block * (0.85 + 0.3 * noise(m * 4.0 + cell)), joint);
		// Damp and grime low down (the thing's origin is on the ground).
		col *= mix(0.72, 1.0, smoothstep(0.0, 1.4, wpos.y - seed.y));
		rough = 0.95;
	} else if (kind > 3.5) {
		// Canvas: cloths about 0.45 m wide sewn along the sail, a faint weave,
		// stained darker towards the edges.
		float seam = abs(fract(m.x / 0.45) - 0.5) * 2.0;
		float fw = fwidth(m.x / 0.45) * 2.0;
		shade = mix(0.82, 1.0, smoothstep(0.9, 0.86 - fw, seam));
		shade *= 0.9 + 0.12 * noise(m * vec2(2.0, 0.6) + h * 9.0);
		shade *= 0.93 + 0.07 * noise(m * 40.0);
		rough = 0.95;
		BACKLIGHT = col * 0.35;
	} else if (kind > 2.5) {
		// Shingles: courses down the slope, shingles about 0.2 m wide with
		// staggered joints, each cut from its own piece of wood.
		float course = m.y / max(fin.y, 0.05);
		float row = floor(course);
		float down = fract(course);
		float across = m.x / 0.2 + hash(vec3(row, 0.3, 0.7)) * 9.0;
		float cell = floor(across);
		float side = fract(across);
		vec2 fw = fwidth(vec2(across, course));
		float joint = smoothstep(0.0, 0.06 + fw.x, side) * smoothstep(1.0, 0.94 - fw.x, side);
		joint = mix(joint, 0.8, smoothstep(0.3, 0.8, fw.x));
		shade = (0.75 + 0.4 * hash(vec3(row, cell, 3.0 + h))) * mix(0.5, 1.0, joint);
		shade *= mix(0.55, 1.0, smoothstep(0.0, 0.2 + fw.y, down)) * (0.9 + 0.15 * down);
		// Lichen and weather.
		col = mix(col, vec3(0.42, 0.44, 0.33), 0.35 * smoothstep(0.55, 0.8, noise(wpos.xz * 0.7 + wpos.y)));
	} else if (kind > 1.5) {
		// Lap boards: each course of boards casts a thin shadow on the one
		// below, just under its lower edge; boards of slightly different
		// tone, butt joints here and there.
		float course = m.y / max(fin.y, 0.05);
		float row = floor(course);
		float f = fract(course);
		float fw = fwidth(course);
		float lap = mix(0.55, 1.0, smoothstep(1.0, 0.86 - fw, f)) * (1.04 - 0.1 * f);
		lap = mix(lap, 0.85, smoothstep(0.3, 0.8, fw));
		float butt = fract(m.x / 2.7 + hash(vec3(row, 2.0, h)));
		float bfw = fwidth(m.x / 2.7);
		float bj = mix(smoothstep(0.0, 0.01 + bfw, butt), 1.0, smoothstep(0.1, 0.4, bfw));
		shade = lap * (0.84 + 0.24 * hash(vec3(row, floor(m.x / 2.7 + hash(vec3(row, 2.0, h))), 7.0))) * mix(0.6, 1.0, bj);
		shade *= 0.9 + 0.14 * noise(vec2(m.x * 0.4, m.y * 9.0));
	} else if (kind > 0.5) {
		// Timber: grain along the beam, dark checks.
		shade = 0.85 + 0.2 * noise(vec2(m.x * 9.0, m.y * 0.7) + h * 5.0);
		shade *= 0.92 + 0.1 * noise(m * vec2(30.0, 2.0));
	}
	// A little dirt and the thing's own tone, so that no two are alike.
	col *= shade * (0.9 + 0.2 * noise(wpos.xz * 0.31 + wpos.y * 0.17));
	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = 0.3;
}
