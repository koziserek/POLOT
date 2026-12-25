shader_type spatial;
// Field dressing (maps/props/fields.gd): fences, hurdles, dry-stone walls,
// gates, stooks, sheds, a hay wain, scarecrows, skeps... All of it is
// stretched unit boxes and cylinders and a few small meshes of the family's
// own, drawn from MultiMeshes, with every surface made here from noise and
// stripes (no pictures), so it is all our own work.
//
// The instance's colour is the thing's average colour. Its custom data:
// r the finish (see the FINISH_ constants), g a count or size for it (board
// width, number of spokes), b 1 when the mesh's UV is already metres on the
// surface (the family's own meshes), a how freely cloth hangs (0..1).
//
// Every pattern fades to its average as it gets smaller than a pixel or
// two, so that kilometres of fence do not shimmer.

#include "clouds.gdshaderinc"

/// The wind, m/s, world axes. fields.gd's set_wind() sets it. Only cloth
/// moves with it: calm at 0, a breeze at 5, a gale at 15.
uniform vec3 wind = vec3(0.0);

const int FINISH_PLAIN = 0;
const int FINISH_WOOD = 1;
const int FINISH_WATTLE = 2;
const int FINISH_STONE = 3;
const int FINISH_STRAW = 4;
const int FINISH_THATCH = 5;
const int FINISH_SHINGLE = 6;
const int FINISH_CLOTH = 7;
const int FINISH_WATER = 8;
const int FINISH_IRON = 9;
const int FINISH_SKEP = 10;
const int FINISH_HAY = 11;
const int FINISH_WHEEL = 12;
const int FINISH_EARTH = 13;

varying flat vec4 finish;
varying flat vec2 seed;
varying vec3 wpos;
varying vec3 wnorm;
/// Unit-mesh position and the same in metres (before any shear).
varying vec3 local;
varying vec3 local_m;
/// Metres on the face: across the grain, along it.
varying vec2 face;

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

/// A colour picked as sRGB, in the linear terms light is worked out in.
vec3 lin(vec3 c) {
	return c * c;
}

/// 1 while a pattern of period 1 in `q` is several pixels big, 0 once it is
/// below about a pixel.
float detail(vec2 q) {
	vec2 w = fwidth(q);
	return 1.0 - smoothstep(0.3, 0.85, max(w.x, w.y));
}

void vertex() {
	finish = INSTANCE_CUSTOM;
	local = VERTEX;
	vec3 size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	vec3 origin = MODEL_MATRIX[3].xyz;
	seed = vec2(hash2(origin.xz + origin.y), hash2(origin.zx * 1.7 + 3.1));
	int f = int(finish.r + 0.5);
	if (f == FINISH_CLOTH && finish.a > 0.0) {
		// A rag pinned along its top edge: it leans away from the wind (more
		// the harder it blows) and flaps, more towards its free end. Worked
		// out in world metres, then put back into the box's own axes.
		float hang = size.y;
		float d = clamp(0.5 - VERTEX.y, 0.0, 1.0) * hang;
		vec3 w = vec3(wind.x, 0.0, wind.z);
		float s = length(w);
		vec3 dir = s > 0.01 ? w / s : vec3(1.0, 0.0, 0.0);
		vec3 across = vec3(-dir.z, 0.0, dir.x);
		float free = finish.a;
		float phase = seed.x * 6.2832;
		float gust = smoothstep(0.3, 4.0, s);
		float lean = atan(s * s / 55.0) * free * (0.85 + 0.15 * sin(TIME * 0.7 + phase));
		float t = d / max(hang, 0.01);
		float flap = gust * free * (0.12 + 0.018 * s) * sin(TIME * (2.5 + 0.55 * s) + phase - t * 4.0);
		float a = lean * (0.6 + 0.4 * t) + flap * (0.4 + t);
		vec3 off = dir * sin(a) * d + vec3(0.0, (cos(a) - 1.0) * d, 0.0);
		off += across * gust * free * (0.04 + 0.006 * s) * sin(TIME * (4.1 + 0.7 * s) + phase * 1.7 - t * 6.0) * d;
		VERTEX += vec3(dot(MODEL_MATRIX[0].xyz, off) / (size.x * size.x),
				dot(MODEL_MATRIX[1].xyz, off) / (size.y * size.y),
				dot(MODEL_MATRIX[2].xyz, off) / (size.z * size.z));
	}
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnorm = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
	local_m = VERTEX * size;
	if (finish.b > 0.5) {
		face = UV;
	} else {
		// The face's two sides, the grain along the longer one (a beam's
		// length, a plank's); round a cylinder, along its axis.
		vec3 n = abs(NORMAL);
		bool cylinder = abs(abs(VERTEX.x) - 0.5) > 0.01 || abs(abs(VERTEX.z) - 0.5) > 0.01;
		if (cylinder && n.y < 0.5) {
			face = vec2(UV.x * 3.14159265 * 0.5 * (size.x + size.z), local_m.y);
		} else {
			vec3 a = n.x > 0.5 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
			vec3 b = n.z > 0.5 ? vec3(0.0, 1.0, 0.0) : vec3(0.0, 0.0, 1.0);
			if (dot(size, a) > dot(size, b)) {
				face = vec2(dot(local_m, b), dot(local_m, a));
			} else {
				face = vec2(dot(local_m, a), dot(local_m, b));
			}
		}
	}
}

void fragment() {
	// Colours are given as one would pick them (sRGB); light works in linear.
	vec3 col = pow(max(COLOR.rgb, vec3(0.0)), vec3(2.2));
	int f = int(finish.r + 0.5);
	vec3 wn = normalize(wnorm);
	float rough = 0.9;
	float metal = 0.0;
	float spec = 0.3;
	float shade = 1.0;
	vec2 m = face;
	vec2 so = seed * 37.0;
	if (f == FINISH_WOOD) {
		// Grain along the length, a few dark splits, boards' joints `g`
		// apart (along the grain), grey where it has weathered.
		vec2 q = vec2(m.x * 30.0, m.y * 1.3) + so;
		float a = detail(q);
		shade *= mix(1.0, 0.8 + 0.38 * vnoise(q), a);
		float split = abs(vnoise(vec2(m.x * 11.0, m.y * 0.5) + so.yx) - 0.5);
		shade *= mix(1.0, mix(0.55, 1.0, smoothstep(0.015, 0.06, split)), a * 0.8);
		if (finish.g > 0.0) {
			float b = m.x / finish.g + seed.x;
			float j = min(fract(b), 1.0 - fract(b)) * finish.g;
			shade *= mix(1.0, mix(0.45, 1.0, smoothstep(0.004, 0.014, j)), detail(vec2(b * 6.0)));
			shade *= mix(1.0, 0.88 + 0.24 * hash2(vec2(floor(b), seed.y)), detail(vec2(b)));
		}
		float grey = vnoise(wpos.xz * 0.9 + wpos.y * 0.6 + so);
		col = mix(col, vec3(dot(col, vec3(0.333))) * vec3(0.96, 0.98, 1.02), 0.45 * grey);
	} else if (f == FINISH_WATTLE) {
		// Hazel rods woven in and out of upright sails 0.25 m apart: each
		// rod round (dark between rods), lit where it comes out in front of
		// a sail, shaded where it goes behind; every row the other way.
		float rh = 0.045;
		float row = floor(m.x / rh);
		float round_ = sin(3.14159 * fract(m.x / rh));
		float weave = 0.5 + 0.5 * cos(6.2832 * m.y / 0.5 + 3.14159 * row);
		float a = detail(vec2(m.x / rh, m.y / 0.25));
		float rod = 0.82 + 0.36 * hash2(vec2(row, floor(m.y / 1.3 + hash2(vec2(row, 1.0)))));
		shade *= mix(1.0, (0.35 + 0.65 * sqrt(round_)) * (0.6 + 0.4 * weave) * rod * 1.12, a);
		float gap = abs(fract(m.y / 0.25 + 0.5) - 0.5) * 0.25;
		shade *= mix(1.0, mix(0.55, 1.0, smoothstep(0.004, 0.012, gap)), a * (1.0 - weave) * 0.6);
	} else if (f == FINISH_STONE) {
		// Dry-stone: courses about 16 cm high, stones 25-50 cm long, each its
		// own shade (some ochre, some grey), deep dark gaps between, moss
		// and lichen where rain sits.
		float rh = 0.2;
		float v = m.x / rh + seed.x * 7.0 + 0.25 * vnoise(vec2(m.y * 4.0, m.x * 2.0) + so);
		float r = floor(v);
		float len = 0.3 + 0.3 * hash2(vec2(r, 3.1));
		float u = m.y / len + hash2(vec2(r, 7.7)) * 5.0 + 0.2 * vnoise(vec2(m.x * 9.0, m.y * 3.0) + so);
		float c = floor(u);
		float e = min(min(fract(u), 1.0 - fract(u)) * len, min(fract(v), 1.0 - fract(v)) * rh);
		float a = detail(vec2(u, v));
		float h = hash2(vec2(r, c) + seed);
		vec3 sc = col * (0.8 + 0.34 * h);
		sc = mix(sc, sc * vec3(1.08, 0.97, 0.8), step(0.72, hash2(vec2(c, r + 5.0))));
		sc *= 0.9 + 0.2 * vnoise(m * 14.0 + so);
		col = mix(col, sc * mix(0.3, 1.0, smoothstep(0.004, 0.03, e)), a);
		float up = clamp(wn.y, 0.0, 1.0);
		float moss = smoothstep(0.5, 0.8, vnoise(wpos.xz * 1.7 + so)) * (0.3 + 0.7 * up);
		col = mix(col, lin(vec3(0.26, 0.31, 0.17)), moss * 0.6);
		float lichen = smoothstep(0.78, 0.86, vnoise(wpos.xz * 6.0 + wpos.y * 5.0));
		col = mix(col, lin(vec3(0.72, 0.72, 0.62)), lichen * 0.3);
		rough = 0.96;
	} else if (f == FINISH_STRAW) {
		// Stalks along the bundle, fine light and dark lines.
		vec2 q = vec2(m.x * 70.0, m.y * 2.0) + so;
		float a = detail(q);
		shade *= mix(1.0, 0.72 + 0.5 * vnoise(q) * (0.8 + 0.2 * vnoise(q * 3.1)), a);
		spec = 0.4;
		rough = 0.75;
	} else if (f == FINISH_THATCH) {
		// Reed or straw laid in courses down the slope, the stalk ends
		// showing as streaks; darker and green where it has aged.
		vec2 q = vec2(m.x * 2.2, m.y * 38.0) + so;
		float a = detail(q);
		shade *= mix(1.0, 0.7 + 0.5 * vnoise(q), a);
		float course = fract(m.x / 0.34 + seed.y);
		shade *= mix(1.0, 0.8 + 0.2 * smoothstep(0.0, 0.3, course), detail(vec2(m.x / 0.34)));
		float age = vnoise(wpos.xz * 0.8 + so);
		col = mix(col, col * vec3(0.7, 0.75, 0.6), age * 0.6);
		col = mix(col, lin(vec3(0.25, 0.29, 0.17)), smoothstep(0.62, 0.85, vnoise(wpos.xz * 2.5 + 9.0)) * 0.5);
	} else if (f == FINISH_SHINGLE) {
		// Oak shingles 18 cm courses, about 18 cm wide, staggered, a shadow
		// under each course's butts.
		float course = m.x / 0.18 + seed.x;
		float row = floor(course);
		float down = fract(course);
		float across = m.y / 0.18 + hash2(vec2(row, 0.3)) * 9.0;
		float j = min(fract(across), 1.0 - fract(across)) * 0.18;
		float a = detail(vec2(across, course));
		float s = (0.55 + 0.45 * smoothstep(0.0, 0.25, down)) * mix(0.55, 1.0, smoothstep(0.004, 0.014, j));
		s *= 0.8 + 0.4 * hash2(vec2(row, floor(across)) + seed);
		shade *= mix(1.0, s, a);
		col = mix(col, vec3(dot(col, vec3(0.333))), 0.4 * vnoise(wpos.xz * 1.1 + so));
	} else if (f == FINISH_CLOTH) {
		// Coarse homespun, faded and patched.
		vec2 q = m * 45.0;
		shade *= mix(1.0, 0.88 + 0.2 * vnoise(q + so), detail(q));
		vec2 p = floor(m / 0.13 + so);
		col = mix(col, col * vec3(0.75, 0.7, 0.62), step(0.82, hash2(p)) * detail(m / 0.13));
		col = mix(col, vec3(dot(col, vec3(0.333))) * 1.1, 0.35 * vnoise(m * 3.0 + so));
		BACKLIGHT = col * 0.35;
		rough = 0.95;
	} else if (f == FINISH_WATER) {
		rough = 0.06;
		spec = 0.5;
		shade = 1.0;
	} else if (f == FINISH_IRON) {
		float rust = smoothstep(0.4, 0.8, vnoise(wpos.xz * 4.0 + wpos.y * 3.0 + so));
		col = mix(col, lin(vec3(0.34, 0.18, 0.1)), rust * 0.7);
		metal = 0.6 * (1.0 - rust);
		rough = 0.55 + 0.35 * rust;
	} else if (f == FINISH_SKEP) {
		// Coils of straw rope 4 cm thick, stitched with split bramble.
		float coil = local_m.y / 0.042;
		float a = detail(vec2(coil));
		float round_ = sin(3.14159 * fract(coil));
		float ang = atan(local.x, local.z) * 7.0 / 3.14159 + floor(coil) * 0.5;
		float stitch = step(0.86, fract(ang));
		shade *= mix(1.0, (0.45 + 0.55 * sqrt(round_)) * (1.0 - 0.35 * stitch) * 1.1, a);
	} else if (f == FINISH_HAY) {
		// Loose hay: clumps and wisps, a little green in it.
		vec2 q = wpos.xz * 5.0 + vec2(wpos.y * 3.0, -wpos.y * 2.0) + so;
		float n = vnoise(q) * 0.6 + vnoise(q * 3.7) * 0.4;
		shade *= mix(1.0, 0.7 + 0.55 * n, detail(q));
		col = mix(col, col * vec3(0.82, 1.0, 0.7), smoothstep(0.55, 0.8, vnoise(q * 0.3)) * 0.6);
		rough = 0.85;
	} else if (f == FINISH_WHEEL) {
		// A spoked wheel from a flat disc: rim, hub and `g` spokes kept,
		// the rest cut away (only on the disc's faces).
		if (abs(local.y) > 0.49) {
			float r = length(local.xz) * 2.0;
			float rad = 0.5 * length(MODEL_MATRIX[0].xyz);
			float ang = atan(local.z, local.x);
			float n = max(finish.g, 4.0);
			float sector = abs(fract(ang / 6.2832 * n + 0.5) - 0.5) / n * 6.2832 * r * rad;
			if (r < 0.84 && r > 0.24 && sector > 0.025) {
				discard;
			}
			shade *= r > 0.84 ? 0.85 : 1.0;
		}
		col = mix(col, vec3(dot(col, vec3(0.333))), 0.3 * vnoise(wpos.xz * 2.0 + so));
	} else if (f == FINISH_EARTH) {
		vec2 q = wpos.xz * 3.0;
		shade *= 0.8 + 0.35 * vnoise(q) * (0.7 + 0.3 * vnoise(q * 4.0));
		rough = 0.97;
	}
	// A little dirt and sun-bleach, so nothing is one flat colour.
	if (f != FINISH_WATER) {
		shade *= 0.9 + 0.2 * vnoise(wpos.xz * 1.3 + wpos.y * 0.9 + so);
	}
	ALBEDO = col * shade * cloud_light(wpos);
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = spec;
}
