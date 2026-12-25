shader_type spatial;
// Siege engines and wall-top gear (maps/props/siege.gd): stretched unit
// boxes, cylinders, balls and cones from MultiMeshes, each drawn with a
// surface made here from noise, no textures, so it is all our own work.
//
// The instance colour is the thing's average colour. Custom data:
//   r  the surface: 0 plain, 1 hewn timber, 2 boards (g: a board's width, m),
//      3 iron, 4 rope, 5 hide, 6 stone (g: course height, m; 0 none),
//      7 shingles (g: courses down the slope), 8 paint (g > 0: that many
//      upright stripes; g < 0: that many slanting bands), 9 pitch, 10 water,
//      11 bronze, 12 barrel (staves and four iron hoops)
//   b  how far below its hanging point the thing's -Y end is, m (0: fixed)
//   a  the same for its +Y end. Things with b or a above 0 swing in `wind`,
//      as a rope or sling hangs: the further down, the further out.

/// The wind, m/s, world axes. siege.gd's set_wind() sets it.
uniform vec3 wind = vec3(0.0);

varying vec3 local;
varying vec3 lp;
varying flat vec4 fin;
varying vec2 face_m;
varying flat vec3 size;
varying flat float across_depth;
varying flat float seed;
varying vec3 wpos;
/// How much the face looks up or down (world), 0 on an upright face.
varying float flat_face;

/// Colours here are written as they look (sRGB); lighting wants linear.
vec3 lin(vec3 c) {
	return pow(c, vec3(2.2));
}

float hash13(vec3 p3) {
	p3 = fract(p3 * 0.1031);
	p3 += dot(p3, p3.zyx + 31.32);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = mix(hash13(i), hash13(i + vec3(1.0, 0.0, 0.0)), f.x);
	float b = mix(hash13(i + vec3(0.0, 1.0, 0.0)), hash13(i + vec3(1.0, 1.0, 0.0)), f.x);
	float c = mix(hash13(i + vec3(0.0, 0.0, 1.0)), hash13(i + vec3(1.0, 0.0, 1.0)), f.x);
	float d = mix(hash13(i + vec3(0.0, 1.0, 1.0)), hash13(i + vec3(1.0, 1.0, 1.0)), f.x);
	return mix(mix(a, b, f.y), mix(c, d, f.y), f.z);
}

void vertex() {
	local = VERTEX;
	fin = INSTANCE_CUSTOM;
	size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	vec3 origin = MODEL_MATRIX[3].xyz;
	seed = hash13(origin * 7.31 + 0.5);
	vec3 p = VERTEX * size;
	lp = p + vec3(hash13(origin), hash13(origin + 3.1), hash13(origin + 7.7)) * 20.0;
	// Where on its face, m: across the grain and along it, the grain along
	// the face's longer side (a beam's length); round a cylinder, along it.
	vec3 n = abs(NORMAL);
	bool rounded = abs(abs(VERTEX.x) - 0.5) > 0.01 || abs(abs(VERTEX.z) - 0.5) > 0.01;
	across_depth = 0.0;
	if (rounded && n.y < 0.5) {
		face_m = vec2(UV.x * 3.14159265 * 0.5 * (size.x + size.z), p.y);
	} else {
		vec3 a = n.x > 0.5 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
		vec3 b = n.z > 0.5 ? vec3(0.0, 1.0, 0.0) : vec3(0.0, 0.0, 1.0);
		bool shingles = fin.r > 6.5 && fin.r < 7.5;
		vec3 u_axis;
		vec3 v_axis;
		if ((shingles && a.y > 0.5) || (!shingles && dot(size, a) > dot(size, b))) {
			v_axis = a;
			u_axis = b;
		} else {
			v_axis = b;
			u_axis = a;
		}
		face_m = vec2(dot(p, u_axis), dot(p, v_axis));
		across_depth = n.z > 0.5 ? 1.0 : 0.0;
	}
	// Hanging things: pushed out by the wind and swinging slowly about it,
	// each point by how far it hangs below its hook. Neighbouring pieces of
	// one sling get almost the same phase, so it stays in one piece.
	float hang = mix(fin.b, fin.a, VERTEX.y + 0.5);
	if (hang > 0.0) {
		vec3 w = vec3(wind.x, 0.0, wind.z);
		float speed = length(w);
		vec3 dir = speed > 0.01 ? w / speed : vec3(1.0, 0.0, 0.0);
		vec3 side = vec3(-dir.z, 0.0, dir.x);
		vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		float ph = dot(wp.xz, vec2(0.11, 0.07));
		float lean = min(speed * 0.02, 0.45);
		float amp = 0.008 + speed * 0.01;
		vec3 d = dir * (lean + amp * sin(TIME * 1.25 + ph)) + side * amp * 0.7 * sin(TIME * 0.83 + ph * 1.7);
		d *= hang;
		d.y = 0.5 * dot(d, d) / max(hang, 0.2);
		VERTEX += inverse(mat3(MODEL_MATRIX[0].xyz, MODEL_MATRIX[1].xyz, MODEL_MATRIX[2].xyz)) * d;
	}
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	flat_face = abs(normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz).y);
}

void fragment() {
	vec3 col = lin(COLOR.rgb);
	int s = int(fin.r + 0.5);
	float rough = 0.85;
	float metal = 0.0;
	float spec = 0.4;
	float low = vnoise(lp * 0.9);
	if (s == 1 || s == 2 || s == 7 || s == 12) {
		// Wood: long streaks along the grain, and dark checks (cracks) in it.
		float streak = vnoise(vec3(face_m.x * 26.0, face_m.y * 0.7, seed * 31.0));
		float fine = vnoise(vec3(face_m.x * 90.0, face_m.y * 2.5, seed * 17.0));
		col *= 0.72 + 0.4 * streak + 0.16 * fine;
		vec2 cq = vec2(face_m.x * 7.0, face_m.y * 0.35);
		float c = abs(vnoise(vec3(cq, seed * 9.0 + 4.0)) - 0.5);
		float fw = fwidth(cq.x) * 0.25;
		col *= 1.0 - 0.5 * smoothstep(0.025 + fw, 0.0, c) * (1.0 - smoothstep(0.05, 0.3, fw));
		if (s == 2) {
			// Boards: joints across the width, each board its own tone.
			float w = fin.g > 0.01 ? fin.g : 0.22;
			float u = face_m.x / w + seed * 3.0;
			float board = floor(u);
			float fu = fract(u);
			float fb = fwidth(u);
			float joint = smoothstep(0.0, 0.05 + fb, fu) * smoothstep(1.0, 0.95 - fb, fu);
			col *= (0.82 + 0.3 * hash13(vec3(board, seed, 1.0))) * mix(0.45, 1.0, joint);
		} else if (s == 7 && across_depth > 0.5) {
			// Shingles: courses down the slope, shingles 19 cm wide, joints
			// staggered, a shadow under the butts of the course above.
			float course = (face_m.y / size.y + 0.5) * fin.g;
			float row = floor(course);
			float down = fract(course);
			float across = face_m.x / 0.19 + hash13(vec3(row, 0.3, 0.7)) * 9.0;
			float cell = floor(across);
			float sd = fract(across);
			float fc = fwidth(course);
			float joint = smoothstep(0.0, 0.05 + fwidth(across), sd) * smoothstep(1.0, 0.95 - fwidth(across), sd);
			col *= (0.76 + 0.42 * hash13(vec3(row, cell, 3.0))) * mix(0.5, 1.0, joint);
			col *= mix(0.5, 1.0, smoothstep(0.0, 0.18 + fc, down)) * (0.9 + 0.15 * down);
		} else if (s == 12) {
			// A barrel: staves round it, four iron hoops.
			float st = face_m.x / 0.1;
			float fs = fwidth(st);
			col *= mix(0.6, 1.0, smoothstep(0.0, 0.08 + fs, fract(st)) * smoothstep(1.0, 0.92 - fs, fract(st)));
			col *= 0.85 + 0.3 * hash13(vec3(floor(st), seed, 2.0));
			float y = abs(local.y) * size.y;
			float half_h = size.y * 0.5;
			float hoop = max(step(abs(y - (half_h - 0.07)), 0.025), step(abs(y - half_h * 0.45), 0.02));
			if (hoop > 0.5) {
				col = lin(vec3(0.13, 0.12, 0.11)) * (0.8 + 0.4 * vnoise(lp * 8.0));
				metal = 0.5;
				rough = 0.55;
			}
		}
	} else if (s == 3 || s == 11) {
		// Iron (or bronze): mottled, rusty (green) in patches.
		col *= 0.75 + 0.5 * vnoise(lp * 7.0);
		float rust = smoothstep(0.55, 0.8, vnoise(lp * 2.6 + 11.0));
		vec3 stain = lin(s == 3 ? vec3(0.32, 0.15, 0.07) : vec3(0.22, 0.38, 0.3));
		col = mix(col, stain, rust * 0.65);
		metal = 0.7 * (1.0 - rust);
		rough = mix(0.45, 0.85, rust);
		spec = 0.5;
	} else if (s == 4) {
		// Rope: strands twisting round it.
		float t = (face_m.y + face_m.x * 0.8) / 0.035;
		float ft = fwidth(t);
		float strand = mix(abs(fract(t) - 0.5) * 2.0, 0.6, smoothstep(0.3, 1.0, ft));
		col *= mix(0.62, 1.12, strand) * (0.85 + 0.3 * low);
	} else if (s == 5) {
		// Hide: mottled leather in sewn patches.
		col *= 0.72 + 0.5 * vnoise(lp * 2.2) + 0.12 * (vnoise(lp * 11.0) - 0.5);
		vec2 g = face_m / vec2(0.95, 0.75);
		g.x += 0.5 * hash13(vec3(floor(g.y), seed, 5.0));
		vec2 e = abs(fract(g) - 0.5);
		vec2 fg = fwidth(g);
		float seam = max(smoothstep(0.47 - fg.x, 0.5, e.x), smoothstep(0.47 - fg.y, 0.5, e.y));
		seam *= 1.0 - smoothstep(0.05, 0.2, max(fg.x, fg.y));
		col *= 1.0 - 0.45 * seam;
		rough = 0.62;
		spec = 0.45;
	} else if (s == 6) {
		// Stone: grain and tone; courses of ashlar if g is set.
		col *= 0.82 + 0.3 * low + 0.18 * (vnoise(lp * 19.0) - 0.5);
		if (fin.g > 0.01 && flat_face < 0.5) {
			float row = wpos.y / fin.g;
			float r = floor(row);
			float along = (wpos.x + wpos.z) / (fin.g * 2.3) + r * 0.5;
			float fr = fwidth(row);
			float fa = fwidth(along);
			float mortar = max(1.0 - smoothstep(0.0, 0.06 + fr, fract(row)), 1.0 - smoothstep(0.0, 0.03 + fa, fract(along)));
			mortar *= 1.0 - smoothstep(0.1, 0.4, max(fr, fa));
			col *= (0.88 + 0.22 * hash13(vec3(r, floor(along), 7.0))) * (1.0 - 0.35 * mortar);
		}
		rough = 0.9;
	} else if (s == 8) {
		// Paint on wood: the instance colour with pale stripes or bands, worn.
		float k = abs(fin.g);
		float q = fin.g > 0.0 ? local.x * k : (local.x + local.y * size.y / size.x) * k;
		float fq = fwidth(q);
		float band = k > 0.01 ? smoothstep(0.5 - fq, 0.5 + fq, fract(q)) * smoothstep(1.0, 1.0 - 2.0 * fq, fract(q)) : 0.0;
		col = mix(col, lin(vec3(0.82, 0.78, 0.68)), band);
		float wear = smoothstep(0.62, 0.8, vnoise(lp * 3.5));
		col = mix(col, lin(vec3(0.42, 0.33, 0.23)), wear * 0.7);
		col *= 0.9 + 0.2 * vnoise(vec3(face_m.x * 30.0, face_m.y * 0.8, seed));
		rough = 0.7;
	} else if (s == 9) {
		col *= 0.8 + 0.4 * low;
		rough = 0.18;
		spec = 0.5;
	} else if (s == 10) {
		col *= 0.9 + 0.2 * low;
		rough = 0.04;
		spec = 0.6;
	} else {
		col *= 0.88 + 0.24 * low;
	}
	// A little dirt, so that no two things are quite alike.
	col *= 0.9 + 0.2 * vnoise(wpos * 0.35);
	ALBEDO = col;
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = spec;
}
