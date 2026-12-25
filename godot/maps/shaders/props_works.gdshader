shader_type spatial;
// Building sites (maps/props/works.gd): scaffolding, treadwheel cranes, a
// mason's lodge, stone, timber. Most things are stretched unit boxes and
// cylinders from MultiMeshes (citadel_soup.gd), as the woodwork draws them;
// a few (the treadwheel, the windlass drum, the hanging loads, heaps) are
// small meshes of their own. Every surface is drawn here from numbers alone,
// no pictures: wood grain, rope twist, coursed stone, rubble, shingles,
// wicker, sand.
//
// The instance's colour is the thing's average colour.
//
// Custom data, for a box or cylinder from the soup:
//   r the surface (see works.gd, enum S), g a number for it (shingle
//   courses, a course's height in m, hoops), b and a not used.
// For a mesh of its own, r is minus its mode:
//   -1 still (a heap): g, if above 0, overrides the surface;
//   -2 turns about its X axis as it winds the rope in (a treadwheel, a
//      windlass drum): g the drum's radius, b the phase, a the lift;
//   -3 hangs from its origin and sways (a load): g the rope's length
//      below the mesh's own 1 m at the lowest, b the phase plus ten times
//      how much the wind pushes it, a the lift.
// A mesh's own vertices carry the surface in UV2.y, how far they follow
// the rope's length in UV2.x (0 at the pulley, 1 on the load), and where on
// the face they are in UV (m across the grain, m along it).

/// The wind, m/s in world axes (works.gd set_wind). Only the loads feel it.
uniform vec3 wind = vec3(0.0);

#include "clouds.gdshaderinc"

varying flat vec4 cust;
varying flat float surf;
varying flat float param;
varying flat vec3 size;
varying flat float seed;
varying flat float across_depth;
varying vec3 local;
varying vec3 wpos;
/// Where on the face, m (across the grain, along it).
varying vec2 face_m;
/// For coursed stone: m along the face in the world, and m up.
varying vec2 ash;

float hash1(vec3 p) {
	return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
}

float hash2(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash2(i), hash2(i + vec2(1.0, 0.0)), u.x),
		mix(hash2(i + vec2(0.0, 1.0)), hash2(i + vec2(1.0, 1.0)), u.x), u.y);
}

/// How far the load has been lifted, m: up and down over 48 s.
float lift(float phase, float amount) {
	return amount * 0.5 * (1.0 - cos(TIME * 6.2831853 / 48.0 + phase * 6.2831853));
}

vec3 turn_x(vec3 v, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec3(v.x, c * v.y - s * v.z, s * v.y + c * v.z);
}

vec3 turn_z(vec3 v, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec3(c * v.x - s * v.y, s * v.x + c * v.y, v.z);
}

void vertex() {
	cust = INSTANCE_CUSTOM;
	vec3 v = VERTEX;
	vec3 nrm = NORMAL;
	size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	seed = hash1(MODEL_MATRIX[3].xyz);
	across_depth = 0.0;
	param = 0.0;
	if (cust.r < -0.5) {
		int mode = int(-cust.r + 0.5);
		surf = mode == 1 && cust.g > 0.5 ? cust.g : UV2.y;
		face_m = UV;
		ash = UV;
		if (mode == 2) {
			float a = lift(cust.b, cust.a) / cust.g;
			v = turn_x(v, a);
			nrm = turn_x(nrm, a);
		} else if (mode == 3) {
			float phase = fract(cust.b);
			float push = floor(cust.b);
			v.y -= UV2.x * (cust.g - lift(phase, cust.a));
			// A pendulum as long as the rope at its lowest, swinging a little
			// as the crane works; light loads lean away from the wind.
			vec3 w = transpose(mat3(MODEL_MATRIX)) * wind;
			float rate = sqrt(9.8 / (cust.g + 2.0));
			float swing = 0.02 + 0.003 * push * length(wind);
			float ax = swing * sin(TIME * rate + phase * 40.0) - 3.3e-4 * push * w.z * abs(w.z);
			float az = 0.7 * swing * sin(TIME * rate * 1.07 + phase * 23.0) + 3.3e-4 * push * w.x * abs(w.x);
			v = turn_z(turn_x(v, ax), az);
			nrm = turn_z(turn_x(nrm, ax), az);
		}
	} else {
		surf = cust.r;
		param = cust.g;
		vec3 p = VERTEX * size;
		vec3 n = abs(NORMAL);
		bool cylinder = abs(abs(VERTEX.x) - 0.5) > 0.01 || abs(abs(VERTEX.z) - 0.5) > 0.01;
		if (cylinder && n.y < 0.5) {
			// Round it, the grain along its axis.
			face_m = vec2(UV.x * 3.14159265 * 0.5 * (size.x + size.z), p.y);
		} else {
			// The face's two sides, the grain along the longer; shingles' down
			// the slope (Y).
			vec3 a = n.x > 0.5 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
			vec3 b = n.z > 0.5 ? vec3(0.0, 1.0, 0.0) : vec3(0.0, 0.0, 1.0);
			bool shingles = surf > 5.5 && surf < 6.5;
			vec3 u_axis = a;
			vec3 v_axis = b;
			if ((shingles && a.y > 0.5) || (!shingles && dot(size, a) > dot(size, b))) {
				v_axis = a;
				u_axis = b;
			}
			face_m = vec2(dot(p, u_axis), dot(p, v_axis));
			across_depth = n.z > 0.5 ? 1.0 : 0.0;
		}
		vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		if (n.y < 0.5) {
			// Coursed stone: courses level in the world, joints along the face.
			vec3 h_axis = n.x > 0.5 ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0);
			vec3 h = normalize(mat3(MODEL_MATRIX) * h_axis);
			ash = vec2(dot(wp, h), wp.y);
		} else {
			ash = wp.xz;
		}
	}
	local = v;
	VERTEX = v;
	NORMAL = nrm;
	wpos = (MODEL_MATRIX * vec4(v, 1.0)).xyz;
}

/// Rubble: stones about `cell` m across, `mortar` between them.
vec3 rubble(vec2 q, vec3 col, float cell, inout float rough) {
	q /= cell;
	vec2 i = floor(q);
	float d1 = 9.0;
	float d2 = 9.0;
	vec2 best = vec2(0.0);
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 c = i + vec2(float(x), float(y));
			vec2 o = c + vec2(hash2(c), hash2(c + 7.3)) * 0.8 + 0.1;
			float d = length(q - o);
			if (d < d1) {
				d2 = d1;
				d1 = d;
				best = c;
			} else if (d < d2) {
				d2 = d;
			}
		}
	}
	float edge = smoothstep(0.04, 0.12, d2 - d1);
	vec3 stone = col * (0.7 + 0.55 * hash2(best + 3.1)) * (0.85 + 0.3 * vnoise(q * 3.0));
	rough = 0.9;
	return mix(col * 1.1 + vec3(0.03), stone, edge);
}

void fragment() {
	vec3 col = COLOR.rgb;
	float rough = 0.85;
	float metal = 0.0;
	int s = int(surf + 0.5);
	vec3 wn = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
	vec2 f = face_m;
	if (s == 1) {
		// A pole or a squared timber, weathered grey-brown: streaks along it,
		// now and then a knot.
		float g = vnoise(vec2(f.x * 9.0, f.y * 0.6) + seed * 50.0);
		float streak = vnoise(vec2(f.x * 40.0, f.y * 0.3) + seed * 13.0);
		float knot = smoothstep(0.82, 0.9, vnoise(f * vec2(5.0, 1.4) + seed * 31.0));
		col *= (0.72 + 0.3 * g + 0.18 * streak) * (1.0 - 0.45 * knot) * (0.85 + 0.3 * seed);
	} else if (s == 2 || s == 11 || s == 12) {
		// Sawn wood: rings of grain wandering along the board.
		vec2 q = f;
		if (s == 11) {
			// Boards upright side by side, 22 cm wide, dark joints between.
			q = vec2(local.x * size.x, local.y * size.y);
			float b = q.x / 0.22;
			float j = min(fract(b), 1.0 - fract(b));
			col *= mix(0.35, 1.0, smoothstep(0.0, 0.06 + fwidth(b), j)) * (0.85 + 0.3 * hash2(vec2(floor(b), seed)));
		}
		float r = q.x * 14.0 + vnoise(vec2(q.x * 2.0, q.y * 0.4) + seed * 7.0) * 5.0;
		col *= (0.86 + 0.14 * sin(r * 6.2831853)) * (0.8 + 0.4 * seed) * (0.9 + 0.2 * vnoise(vec2(q.x * 30.0, q.y * 1.5)));
		if (s == 12) {
			// Hoops round a barrel.
			col *= 1.0 - 0.55 * step(0.84, fract(local.y * param + 0.09));
		}
	} else if (s == 3) {
		// Rope: strands twisting round it.
		float t = fract((f.y + f.x * 0.8) * 28.0);
		col *= 0.7 + 0.4 * smoothstep(0.0, 0.5, t) * smoothstep(1.0, 0.5, t);
		rough = 0.95;
	} else if (s == 4) {
		if (param > 0.0 && wn.y > 0.7) {
			// A wall's unfinished top: the rubble core between the faces.
			col = rubble(ash, col * 0.75, 0.32, rough);
		} else if (param > 0.0) {
			// Dressed stone in courses `param` high, blocks 0.5-0.9 m long, the
			// joints staggered, every block a little different.
			float course = ash.y / param;
			float row = floor(course);
			float along = ash.x / 0.7 + hash2(vec2(row, 1.3)) * 5.0;
			float block = floor(along);
			float fw = fwidth(course) + 0.001;
			float jy = min(fract(course), 1.0 - fract(course)) * param;
			float jx = min(fract(along), 1.0 - fract(along)) * 0.7;
			float joint = 1.0 - smoothstep(0.008, 0.016 + fw * param, min(jx, jy));
			vec3 block_col = col * (0.82 + 0.3 * hash2(vec2(row, block)));
			block_col *= 0.9 + 0.2 * vnoise(vec2(ash.x, ash.y) * 9.0 + row);
			col = mix(block_col, col * 0.8 + vec3(0.04), joint);
		} else {
			// A single dressed block: tooling marks, darker arrises.
			col *= 0.88 + 0.12 * vnoise(f * 18.0 + seed * 9.0);
			col *= 0.9 + 0.1 * seed;
		}
		rough = 0.88;
	} else if (s == 5) {
		col = rubble(f + seed * 17.0, col, 0.22, rough);
	} else if (s == 6) {
		// Shingles (as woodwork.gdshader): courses down the slope, joints
		// staggered, a shadow under each course's butts.
		if (across_depth > 0.5) {
			float course = (f.y / size.y + 0.5) * param;
			float row = floor(course);
			float down = fract(course);
			float across = f.x / 0.19 + hash2(vec2(row, 0.7)) * 9.0;
			float cell = floor(across);
			float side = fract(across);
			float fw = fwidth(course);
			float joint = smoothstep(0.0, 0.04 + fw, side) * smoothstep(1.0, 0.96 - fw, side);
			col *= (0.75 + 0.45 * hash2(vec2(row, cell))) * mix(0.45, 1.0, joint);
			col *= mix(0.5, 1.0, smoothstep(0.0, 0.18 + fw, down)) * (0.9 + 0.15 * down);
		}
		rough = 0.9;
	} else if (s == 7) {
		// Wrought iron, rusty in patches.
		col = mix(col, vec3(0.12, 0.05, 0.02), vnoise(f * 9.0 + seed * 5.0) * 0.6);
		rough = 0.6;
		metal = 0.5;
	} else if (s == 8) {
		// Sand, earth, sawdust: fine grains.
		col *= 0.8 + 0.25 * vnoise(wpos.xz * 22.0 + wpos.y * 22.0) + 0.15 * vnoise(wpos.xz * 3.0);
		rough = 1.0;
	} else if (s == 9) {
		// Mortar and lime: smooth, a little damp.
		col *= 0.93 + 0.12 * vnoise(wpos.xz * 7.0 + wpos.y * 3.0);
		rough = 0.6;
	} else if (s == 10) {
		// Wicker: rods woven between upright stakes 0.3 m apart.
		float row = f.x / 0.04;
		float stake = f.y / 0.3 + 0.5 * mod(floor(row), 2.0);
		float bulge = sin(fract(stake) * 3.14159265);
		float gap = smoothstep(0.0, 0.2, fract(row)) * smoothstep(1.0, 0.8, fract(row));
		col *= (0.55 + 0.5 * bulge) * mix(0.3, 1.0, gap) * (0.85 + 0.3 * hash2(vec2(floor(row), seed)));
		rough = 0.95;
	}
	// A little dirt, so that no two things are quite alike.
	col *= 0.88 + 0.24 * vnoise(wpos.xz * 0.35 + wpos.y * 0.2);
	ALBEDO = col * cloud_light(wpos);
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = 0.4;
}
