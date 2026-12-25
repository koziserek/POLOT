// Boats and waterside works (maps/props/boats.gd): what the solid shader
// (props_boats.gdshader) and the cloth shader (props_boats_cloth.gdshader)
// share. Two kinds of thing are drawn with them:
//
// - Whole boats (and net panels): meshes made with SurfaceTool, one
//   MultiMesh per boat type. The mesh carries the surface in UV2.y
//   (finish + a fraction, see below) and in UV2.x how a vertex moves
//   (0 not at all; -1 shown only in the first state; 1..2 a set sail and how
//   far it bellies, shown only in the second state; 3..4 a pennant; 5..6
//   hanging cloth). UV is in metres: x along the grain, y across it (round a
//   hull from the keel up). The instance's custom data is (-1 first state or
//   -2 second state, how much it bobs (1 a small boat, 0 hauled out), its
//   phase 0..1, the distance from its middle to where its painter is tied
//   (0: not swinging)). Its origin is on the waterline.
// - Stretched unit boxes and cylinders (citadel_soup.gd) for the jetties,
//   quays, racks and the like. Custom data (finish + fraction, 0, the water
//   level (world y), 1 if it stands in that water).
//
// Finishes: 1 wood, 2 boards (the fraction: board width, m), 3 clinker
// strakes (the fraction: strake width), 4 rope, 5 canvas, 6 net, 7 iron,
// 8 stone, 9 striped canvas (the fraction x 10: stripe width), 10 wicker,
// 11 paint, 12 fish, 13 a lantern's glow.
//
// Everything is procedural: no texture is read but the clouds' shadow.

/// The wind, m/s, world axes (boats.gd set_wind).
uniform vec3 wind = vec3(0.0);

#include "clouds.gdshaderinc"

varying vec2 grain;
varying flat float finish;
varying flat float param;
varying vec3 wpos;
/// Height above the water, m (boats: the waterline, before they bob).
varying float wet_h;
varying flat float rnd;
/// 1 for a boat (tar below the waterline), 0 for a post (weed).
varying flat float afloat;

float hash1(vec3 p) {
	return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
}

float hash2(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash2(i), hash2(i + vec2(1.0, 0.0)), f.x),
			mix(hash2(i + vec2(0.0, 1.0)), hash2(i + vec2(1.0, 1.0)), f.x), f.y);
}

/// Rock a floating boat in its own frame: heave, roll and pitch, and the
/// slow swing round where its painter is tied. A few centimetres and
/// degrees, more for small boats (c.g).
void ride(inout vec3 v, inout vec3 n, vec4 c, float t) {
	float amp = c.g;
	if (amp <= 0.0) {
		return;
	}
	float ph = c.b * 6.2832;
	float heave = amp * (0.035 * sin(t * 1.05 + ph) + 0.015 * sin(t * 1.73 + ph * 1.3));
	float roll = amp * (0.045 * sin(t * 0.83 + ph * 2.3) + 0.017 * sin(t * 1.41 + ph * 0.6));
	float pitch = amp * 0.02 * sin(t * 0.61 + ph * 1.7);
	float cr = cos(roll);
	float sr = sin(roll);
	v = vec3(v.x, cr * v.y - sr * v.z, sr * v.y + cr * v.z);
	n = vec3(n.x, cr * n.y - sr * n.z, sr * n.y + cr * n.z);
	float cp = cos(pitch);
	float sp = sin(pitch);
	v = vec3(cp * v.x - sp * v.y, sp * v.x + cp * v.y, v.z);
	n = vec3(cp * n.x - sp * n.y, sp * n.x + cp * n.y, n.z);
	v.y += heave;
	if (c.a > 0.0) {
		float yaw = 0.05 * sin(t * 0.19 + ph) + 0.02 * sin(t * 0.43 + ph * 1.9);
		float cy = cos(yaw);
		float sy = sin(yaw);
		vec2 q = v.xz - vec2(c.a, 0.0);
		v.xz = vec2(cy * q.x - sy * q.y, sy * q.x + cy * q.y) + vec2(c.a, 0.0);
		n.xz = vec2(cy * n.x - sy * n.z, sy * n.x + cy * n.z);
	}
}

/// Where on a stretched unit box or cylinder's face, m: x along the grain
/// (the face's longer side, a cylinder's length), y across it.
vec2 box_grain(vec3 v, vec3 n, vec2 uv, vec3 size) {
	vec3 p = v * size;
	vec3 an = abs(n);
	bool cylinder = abs(abs(v.x) - 0.5) > 0.01 || abs(abs(v.z) - 0.5) > 0.01;
	if (cylinder && an.y < 0.5) {
		return vec2(p.y, uv.x * 3.14159 * 0.5 * (size.x + size.z));
	}
	vec3 a = an.x > 0.5 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
	vec3 b = an.z > 0.5 ? vec3(0.0, 1.0, 0.0) : vec3(0.0, 0.0, 1.0);
	if (dot(size, a) < dot(size, b)) {
		vec3 s = a;
		a = b;
		b = s;
	}
	return vec2(dot(p, a), dot(p, b));
}

/// The surface: colour, roughness, metal and glow for a finish at `g` (m).
/// `fw` is how many metres one pixel covers there, to fade fine detail.
void surface(vec2 g, float fin, float prm, float wet, float r, float boat, vec3 base, float fw,
		out vec3 col, out float rough, out float metal, out vec3 glow) {
	// Colours are given as they look (sRGB); light works in linear.
	col = pow(max(base, vec3(0.0)), vec3(2.2));
	rough = 0.85;
	metal = 0.0;
	glow = vec3(0.0);
	int f = int(fin + 0.5);
	float grainy = 0.0;
	if (f == 1) {
		grainy = 1.0;
	} else if (f == 2 || f == 3) {
		// Boards side by side (2), or a clinker hull's strakes, each lapped
		// over the one below (3): a shadow under each lap, a lit lip on it.
		float w = prm > 0.01 ? prm : 0.22;
		float k = g.y / w;
		float row = floor(k);
		float fr = fract(k);
		float along = g.x / 2.9 + hash2(vec2(row, 3.1 + r)) * 7.0;
		float plank = (0.84 + 0.26 * hash2(vec2(row, r * 17.0))) * (0.93 + 0.14 * hash2(vec2(row, floor(along))));
		float butt = smoothstep(0.0, 0.006 + fw / 2.9, fract(along));
		float soft = clamp(fw / w * 2.0, 0.0, 1.0);
		float shade;
		if (f == 2) {
			float gap = smoothstep(0.0, 0.05 + fw / w, fr) * smoothstep(1.0, 0.95 - fw / w, fr);
			shade = mix(0.4, 1.0, gap) * mix(0.55, 1.0, butt);
		} else {
			float lap = mix(0.5, 1.0, smoothstep(1.0, 0.78 - fw / w, fr));
			float lip = 1.0 + 0.16 * smoothstep(0.1 + fw / w, 0.0, fr);
			shade = lap * lip * mix(0.7, 1.0, butt);
		}
		col *= mix(plank * shade, 0.88, soft);
		grainy = 0.7;
	} else if (f == 4) {
		float twist = 0.5 + 0.5 * sin(g.x * 70.0 + g.y * 90.0);
		col *= mix(0.72 + 0.32 * twist, 0.88, clamp(fw * 30.0, 0.0, 1.0));
		rough = 0.95;
	} else if (f == 5 || f == 9) {
		col *= 0.93 + 0.1 * vnoise(g * 35.0);
		if (f == 9) {
			float sw = max(prm * 10.0, 0.2);
			float s = smoothstep(0.47, 0.53, abs(fract(g.x / sw) - 0.5) * 2.0);
			col = mix(col, vec3(0.6, 0.55, 0.4), s);
		}
		col *= 0.82 + 0.2 * vnoise(g * 0.7 + r * 9.0);
		rough = 0.95;
	} else if (f == 6) {
		vec2 q = abs(fract(g / 0.07) - 0.5) * 2.0;
		float knot = max(smoothstep(0.75, 0.9, q.x), smoothstep(0.75, 0.9, q.y));
		col *= mix(mix(0.45, 1.15, knot), 0.75, clamp(fw * 25.0, 0.0, 1.0));
		rough = 0.95;
	} else if (f == 7) {
		col = mix(col, vec3(0.07, 0.025, 0.008), 0.6 * vnoise(g * 4.0 + r * 5.0));
		metal = 0.55;
		rough = 0.6;
	} else if (f == 8) {
		col *= 0.78 + 0.32 * vnoise(g * 2.3 + r * 7.0) + 0.1 * (vnoise(g * 9.0) - 0.5);
		rough = 0.95;
	} else if (f == 10) {
		// Withies round the trap, stakes along it.
		float withy = 0.5 + 0.5 * sin(g.y * 140.0 + 0.6 * sin(g.x * 25.0));
		float stake = smoothstep(0.85, 1.0, 0.5 + 0.5 * sin(g.x * 40.0));
		col *= mix(0.8 + 0.25 * withy - 0.25 * stake, 0.9, clamp(fw * 60.0, 0.0, 1.0));
		rough = 0.95;
	} else if (f == 11) {
		col *= 0.92 + 0.12 * vnoise(g * 3.0 + r * 11.0);
		// Worn through to the wood here and there.
		col = mix(col, vec3(0.11, 0.065, 0.035), 0.8 * smoothstep(0.66, 0.78, vnoise(g * 5.0 + r * 3.0)));
		rough = 0.7;
	} else if (f == 12) {
		col *= 0.85 + 0.3 * vnoise(g * 25.0 + r * 4.0);
		rough = 0.4;
	} else if (f == 13) {
		glow = vec3(1.0, 0.55, 0.2) * 3.0;
		col = vec3(0.8, 0.45, 0.15);
	}
	if (grainy > 0.0) {
		float streak = vnoise(vec2(g.x * 0.8, g.y * 60.0) + r * 13.0);
		streak = mix(streak, 0.5, clamp(fw * 25.0, 0.0, 1.0));
		col *= 1.0 + grainy * (streak - 0.5) * 0.4;
	}
	// Weathering, so that no two things are quite alike.
	col *= 0.9 + 0.2 * vnoise(g * 0.6 + r * 31.0);
	// At the water: a boat is tarred below its waterline; a post is wet and
	// green with weed up to a hand above it.
	if (boat > 0.5) {
		col = mix(col, vec3(0.008, 0.006, 0.005), smoothstep(0.08, 0.02, wet));
	} else {
		col *= mix(0.55, 1.0, smoothstep(0.0, 0.3, wet));
		col = mix(col, col * vec3(0.65, 0.9, 0.55), smoothstep(0.12, -0.05, wet));
		rough = mix(rough, 0.35, smoothstep(0.25, 0.0, wet) * step(-0.05, wet));
	}
}
