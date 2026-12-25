shader_type spatial;
render_mode cull_disabled;
// House-front dressing for the city's streets (maps/props/street.gd): shop
// signs, water butts, firewood, tools, troughs, canopies, shutters... Every
// piece is one stretched unit box or 8-sided unit cylinder from a MultiMesh
// (citadel_soup.gd), as prop.gdshader draws the city's small things. All the
// surface is made here from the piece's own size, so nothing needs a texture
// and it stays the same at any size.
//
// Instance colour: the paint or the material's average colour.
// Custom data:
//   r  the finish (see the F_ constants below),
//   g  its number: planks across a board, staves round a butt, shingle courses
//      a metre, the emblem on a sign, the cut of a log trough...
//   b  0 for a fixed piece; for a swinging one (a sign and its rings) how far
//      above the piece's middle the hinge line is, m. It swings about its own
//      X axis (the bracket), pushed by the wind along its Z axis.
//   a  a random number 0..1 per thing (its phase, its wear).

/// The wind, m/s, world axes (street.gd set_wind()).
uniform vec3 wind = vec3(0.0);
/// 0 by day; 1 lights the door lanterns' glass. Lighting them is left to the
/// map's night pass; this only makes the glass glow when it is asked to.
uniform float lamp = 0.0;

const int F_PLAIN = 0;
const int F_WOOD = 1;
const int F_STAVES = 2;
const int F_IRON = 3;
const int F_STONE = 4;
const int F_SIGN = 5;
const int F_SHINGLES = 6;
const int F_FLOWERS = 7;
const int F_LOGPILE = 8;
const int F_GLASS = 9;
const int F_WATER = 10;
const int F_LOG = 11;
const int F_WINDOW = 12;
const int F_STRAW = 13;
const int F_SOIL = 14;

varying vec3 lp;
varying vec3 ln;
varying flat vec3 size;
varying flat vec4 data;
varying flat int is_cyl;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	return 0.5 * noise(p) + 0.3 * noise(p * 2.13 + 7.1) + 0.2 * noise(p * 4.37 + 3.3);
}

// ---- 2D shapes for the sign emblems: distances, negative inside. ----
float sd_circle(vec2 p, float r) { return length(p) - r; }
float sd_box(vec2 p, vec2 b) {
	vec2 d = abs(p) - b;
	return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
}
float sd_rbox(vec2 p, vec2 b, float r) { return sd_box(p, b - r) - r; }
float sd_seg(vec2 p, vec2 a, vec2 b, float r) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
	return length(pa - ba * h) - r;
}
float sd_ring(vec2 p, float r, float w) { return abs(length(p) - r) - w; }
float sd_ellipse(vec2 p, vec2 r) {
	// Not exact, good enough for a painted shape.
	float k = length(p / r);
	return (k - 1.0) * min(r.x, r.y);
}

/// The trade emblem `i` at `p` (-0.5..0.5 both ways, y up).
float emblem(int i, vec2 p) {
	float d = 1.0;
	if (i == 0) { // boot: cobbler
		d = sd_rbox(p - vec2(-0.08, 0.1), vec2(0.11, 0.24), 0.03);
		d = min(d, sd_rbox(p - vec2(0.04, -0.2), vec2(0.24, 0.08), 0.06));
		d = min(d, sd_box(p - vec2(-0.13, -0.3), vec2(0.07, 0.04)));
		d = max(d, -sd_box(p - vec2(-0.08, 0.36), vec2(0.13, 0.02)));
	} else if (i == 1) { // loaf: baker
		d = sd_ellipse(p - vec2(0.0, -0.02), vec2(0.36, 0.2));
		for (int k = -1; k <= 1; k++) {
			vec2 c = vec2(float(k) * 0.15, 0.04);
			d = max(d, -sd_seg(p, c + vec2(-0.05, -0.08), c + vec2(0.05, 0.1), 0.018));
		}
	} else if (i == 2) { // tankard: tavern
		d = sd_rbox(p - vec2(-0.06, -0.04), vec2(0.17, 0.25), 0.03);
		d = min(d, sd_ring(p - vec2(0.15, -0.02), 0.11, 0.035));
		d = min(d, sd_rbox(p - vec2(-0.06, 0.24), vec2(0.2, 0.04), 0.02));
		d = min(d, sd_circle(p - vec2(-0.2, 0.31), 0.05));
		d = max(d, -sd_box(p - vec2(-0.06, -0.04), vec2(0.13, 0.015)));
	} else if (i == 3) { // shears: tailor
		d = sd_seg(p, vec2(-0.05, -0.05), vec2(0.28, 0.32), 0.04);
		d = min(d, sd_seg(p, vec2(0.05, -0.05), vec2(-0.28, 0.32), 0.04));
		d = min(d, sd_ring(p - vec2(-0.13, -0.25), 0.09, 0.03));
		d = min(d, sd_ring(p - vec2(0.13, -0.25), 0.09, 0.03));
		d = min(d, sd_seg(p, vec2(-0.08, -0.17), vec2(0.0, -0.02), 0.03));
		d = min(d, sd_seg(p, vec2(0.08, -0.17), vec2(0.0, -0.02), 0.03));
	} else if (i == 4) { // key: locksmith
		d = sd_ring(p - vec2(-0.25, 0.0), 0.11, 0.04);
		d = min(d, sd_seg(p, vec2(-0.14, 0.0), vec2(0.33, 0.0), 0.035));
		d = min(d, sd_box(p - vec2(0.27, -0.09), vec2(0.035, 0.09)));
		d = min(d, sd_box(p - vec2(0.16, -0.07), vec2(0.03, 0.07)));
	} else if (i == 5) { // fish: fishmonger
		d = sd_ellipse(p - vec2(-0.05, 0.0), vec2(0.3, 0.15));
		vec2 q = p - vec2(0.27, 0.0);
		float tail = max(sd_box(q - vec2(0.08, 0.0), vec2(0.09, 0.16)), abs(q.y) - (0.03 + q.x * 1.3));
		d = min(d, tail);
		d = max(d, -sd_circle(p - vec2(-0.22, 0.04), 0.03));
		d = max(d, -sd_seg(p, vec2(-0.14, -0.1), vec2(-0.12, 0.1), 0.012));
	} else if (i == 6) { // horseshoe: farrier
		d = sd_ring(p - vec2(0.0, 0.03), 0.24, 0.07);
		d = max(d, -sd_box(p - vec2(0.0, -0.3), vec2(0.12, 0.2)));
		for (int k = 0; k < 6; k++) {
			float a = 0.6 + float(k) * 0.4;
			if (k >= 3) a += 0.6;
			d = max(d, -sd_circle(p - vec2(0.0, 0.03) - 0.24 * vec2(cos(a), sin(a)), 0.02));
		}
	} else if (i == 7) { // candle: chandler
		d = sd_box(p - vec2(0.0, -0.06), vec2(0.07, 0.22));
		d = min(d, sd_ellipse(p - vec2(0.0, 0.29), vec2(0.06, 0.12)));
		d = min(d, sd_ellipse(p - vec2(0.0, -0.3), vec2(0.24, 0.05)));
		d = min(d, sd_ring(p - vec2(0.24, -0.22), 0.07, 0.02));
	} else if (i == 8) { // wheel: wheelwright
		d = sd_ring(p, 0.3, 0.04);
		d = min(d, sd_circle(p, 0.07));
		for (int k = 0; k < 6; k++) {
			float a = float(k) * 1.0472;
			d = min(d, sd_seg(p, vec2(0.0), 0.3 * vec2(cos(a), sin(a)), 0.022));
		}
	} else if (i == 9) { // anvil: smith
		d = sd_box(p - vec2(0.04, 0.13), vec2(0.22, 0.07));
		d = min(d, max(sd_box(p - vec2(-0.3, 0.15), vec2(0.12, 0.05)), abs(p.y - 0.16) - (p.x + 0.42) * 0.3));
		d = min(d, sd_box(p - vec2(0.02, -0.05), vec2(0.09, 0.11)));
		d = min(d, sd_box(p - vec2(0.02, -0.2), vec2(0.2, 0.05)));
	} else if (i == 10) { // pretzel: baker
		d = sd_ring(p - vec2(-0.12, 0.02), 0.14, 0.04);
		d = min(d, sd_ring(p - vec2(0.12, 0.02), 0.14, 0.04));
		d = min(d, sd_ring(p - vec2(0.0, -0.06), 0.24, 0.04));
		d = max(d, -sd_box(p - vec2(0.0, 0.3), vec2(0.06, 0.12)));
	} else if (i == 11) { // grapes: vintner
		for (int r = 0; r < 4; r++) {
			for (int c = 0; c <= 3 - r; c++) {
				vec2 o = vec2((float(c) - float(3 - r) * 0.5) * 0.13, 0.12 - float(r) * 0.11);
				d = min(d, sd_circle(p - o, 0.062));
			}
		}
		d = min(d, sd_seg(p, vec2(0.0, 0.17), vec2(0.04, 0.33), 0.022));
		d = min(d, sd_ellipse(p - vec2(0.13, 0.26), vec2(0.1, 0.05)));
	} else if (i == 12) { // hammer and nail: carpenter
		d = sd_seg(p, vec2(-0.25, -0.28), vec2(0.12, 0.12), 0.035);
		d = min(d, sd_rbox(p - vec2(0.15, 0.2), vec2(0.17, 0.06), 0.02));
	} else { // jug: potter
		d = sd_ellipse(p - vec2(0.0, -0.08), vec2(0.2, 0.22));
		d = min(d, sd_box(p - vec2(0.0, 0.18), vec2(0.07, 0.12)));
		d = min(d, sd_ring(p - vec2(0.14, 0.08), 0.1, 0.03));
	}
	return d;
}

/// The two coordinates across a face (m) and which face: 0 = ±X, 1 = ±Y, 2 = ±Z.
vec3 face_uv(vec3 p, vec3 n) {
	vec3 a = abs(n);
	if (a.x > a.y && a.x > a.z) return vec3(p.z, p.y, 0.0);
	if (a.y > a.z) return vec3(p.x, p.z, 1.0);
	return vec3(p.x, p.y, 2.0);
}

void vertex() {
	data = INSTANCE_CUSTOM;
	size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	// The unit cylinder's caps sit at y = ±0.5 with an 8-sided rim: a box's
	// corners are farther out than 0.5 sideways.
	is_cyl = 1;
	if (abs(VERTEX.x) > 0.499 && abs(VERTEX.z) > 0.499) is_cyl = 0;
	int f = int(data.r + 0.5);
	vec3 p = VERTEX * size;
	// The surface is drawn from where a point is on the piece at rest, so
	// it moves with the piece.
	lp = p;
	ln = NORMAL;
	if (data.b > 0.001) {
		// Swing about the hinge line along X: a steady lean from the wind's
		// push across the board, and a sway that grows with the wind's speed.
		vec3 across = normalize(MODEL_MATRIX[2].xyz);
		float push = dot(wind, across);
		float speed = length(wind);
		float phase = data.a * 6.2831;
		float lean = atan(push * abs(push) * 0.0045);
		float gust = 0.6 + 0.4 * sin(TIME * 0.63 + phase * 1.7);
		float sway = (0.016 * speed + 0.0008 * speed * speed) * gust;
		float angle = lean + sway * sin(TIME * (4.2 + data.a) + phase)
			+ 0.3 * sway * sin(TIME * 7.3 + phase * 3.0);
		angle = clamp(angle, -1.05, 1.05);
		float c = cos(angle);
		float s = sin(angle);
		vec2 yz = vec2(p.y - data.b, p.z);
		p.y = data.b + yz.x * c - yz.y * s;
		p.z = yz.x * s + yz.y * c;
		vec3 n = NORMAL;
		n = vec3(n.x, n.y * c - n.z * s, n.y * s + n.z * c);
		NORMAL = normalize(n * size);
	}
	if (f == F_FLOWERS && VERTEX.y > 0.0) {
		// Flower heads nod in the wind.
		vec3 w = (inverse(mat3(MODEL_MATRIX)) * wind) * size;
		float t = sin(TIME * 2.3 + data.a * 30.0 + VERTEX.x * 3.0);
		p.xz += (w.xz * 0.004) * (1.0 + 0.5 * t);
	}
	VERTEX = p / size;
}

void fragment() {
	int f = int(data.r + 0.5);
	float g = data.g;
	vec3 col = COLOR.rgb;
	vec3 n = normalize(ln);
	vec3 fu = face_uv(lp, n);
	vec2 uv = fu.xy;
	int face = int(fu.z + 0.5);
	float rough = 0.85;
	float metal = 0.0;
	float spec = 0.3;
	vec3 glow = vec3(0.0);
	bool side = is_cyl == 1 && abs(n.y) < 0.5;
	// Wood grain runs along the piece's longest side.
	vec3 ax = size;
	float along;
	float across_g;
	if (side) {
		along = lp.y;
		across_g = atan(lp.z, lp.x) * 0.5 * max(size.x, size.z);
	} else {
		if (ax.x >= ax.y && ax.x >= ax.z) { along = lp.x; across_g = face == 2 ? lp.y : lp.z; }
		else if (ax.y >= ax.z) { along = lp.y; across_g = face == 0 ? lp.z : lp.x; }
		else { along = lp.z; across_g = face == 1 ? lp.x : lp.y; }
	}

	if (f == F_WOOD || f == F_SIGN || f == F_LOG || f == F_STRAW) {
		float grain = fbm(vec2(along * 1.3, across_g * 22.0 + data.a * 40.0));
		float streak = sin(across_g * 90.0 + grain * 9.0) * 0.5 + 0.5;
		col *= 0.82 + 0.18 * grain + 0.06 * streak;
		if (f == F_WOOD && g > 0.5) {
			// Planks: dark seams across the board.
			float w = fract(across_g * g / max(1e-3, min(ax.x, max(ax.y, ax.z))) + data.a);
			col *= 1.0 - 0.45 * (step(w, 0.05));
			col *= 0.94 + 0.12 * hash(vec2(floor(across_g * g / max(1e-3, min(ax.x, max(ax.y, ax.z))) + data.a), data.a));
		}
		if (f == F_STRAW) {
			col *= 0.75 + 0.35 * noise(vec2(across_g * 120.0, along * 4.0));
		}
	}
	if (f == F_STAVES) {
		if (side) {
			float ang = atan(lp.z, lp.x) / 6.2831 * g;
			float st = fract(ang + data.a);
			col *= 0.88 + 0.12 * hash(vec2(floor(ang + data.a), data.a * 7.0));
			col *= 1.0 - 0.4 * step(st, 0.06);
			col *= 0.85 + 0.15 * fbm(vec2(st * 4.0, lp.y * 3.0 + floor(ang) * 13.0));
			// Three iron hoops.
			float h = lp.y / size.y;
			float hoop = step(abs(abs(h) - 0.36), 0.035) + step(abs(h), 0.03);
			col = mix(col, vec3(0.13, 0.11, 0.1), clamp(hoop, 0.0, 1.0));
			metal = 0.5 * clamp(hoop, 0.0, 1.0);
		} else {
			// Lid or bottom: boards across the circle.
			col *= 0.85 + 0.15 * fbm(vec2(lp.x * 22.0, lp.z * 2.0));
			col *= 1.0 - 0.35 * step(fract(lp.x * 7.0 + 0.5), 0.07);
		}
	}
	if (f == F_IRON) {
		float rust = fbm(vec2(along * 6.0, across_g * 6.0) + data.a * 20.0);
		col = mix(col, vec3(0.3, 0.16, 0.08), smoothstep(0.55, 0.8, rust) * 0.6);
		rough = 0.55;
		metal = 0.55;
		spec = 0.5;
	}
	if (f == F_STONE) {
		// Ashlar: courses 0.3 m, blocks 0.5 m, joints darker; worn surface.
		vec2 q = uv;
		float course = floor(q.y / 0.3);
		float bx = q.x / 0.5 + course * 0.5 + data.a * 3.0;
		float jx = abs(fract(bx) - 0.5);
		float jy = abs(fract(q.y / 0.3) - 0.5);
		float joint = step(0.47, max(jx, jy * 0.6 + 0.2));
		if (face == 1) joint = step(0.47, abs(fract(q.x / 0.5 + data.a) - 0.5)) * 0.6;
		col *= 0.85 + 0.2 * fbm(q * 4.0 + data.a * 10.0);
		col *= 0.93 + 0.1 * hash(vec2(floor(bx), course));
		col *= 1.0 - 0.35 * joint;
		rough = 0.92;
	}
	if (f == F_SIGN) {
		// A painted board: a border and the emblem on both broad faces (±Z),
		// plain wood round the edges.
		if (face == 2) {
			vec2 p = vec2(lp.x / size.x, lp.y / size.y);
			if (n.z < 0.0) p.x = -p.x;
			float aspect = size.x / size.y;
			vec2 q = vec2(p.x * aspect, p.y);
			float border = min(0.5 - abs(p.x), 0.5 - abs(p.y)) * min(size.x, size.y);
			vec3 ground = col * (0.85 + 0.15 * fbm(lp.xy * 3.0));
			// The emblem in gilt or white on a dark ground, in black on a light one.
			float h = data.a;
			float lum = dot(col, vec3(0.3, 0.55, 0.15));
			vec3 gilt = h > 0.5 ? vec3(0.86, 0.68, 0.28) : vec3(0.86, 0.84, 0.76);
			if (lum > 0.38) gilt = vec3(0.07, 0.06, 0.05);
			if (lum > 0.38) h = 0.0;
			float d = emblem(int(g + 0.5), q / 0.86);
			float aa = fwidth(d) * 1.2 + 1e-4;
			float ink = 1.0 - smoothstep(-aa, aa, d);
			float frame = 1.0 - smoothstep(0.018, 0.03, border);
			float frame2 = smoothstep(0.035, 0.04, border) * (1.0 - smoothstep(0.05, 0.055, border));
			col = mix(ground, gilt, max(ink, frame2));
			col = mix(col, ground * 0.45, frame);
			// Old paint flakes.
			col = mix(col, vec3(0.42, 0.33, 0.24), step(0.78, fbm(lp.xy * 14.0 + data.a * 9.0)) * 0.6);
			if (ink > 0.5 && h > 0.5) { metal = 0.4; rough = 0.45; }
		} else {
			col = vec3(0.3, 0.22, 0.15);
		}
	}
	if (f == F_SHINGLES) {
		// Courses across the width (X), lapping down the slope (Z); upper and
		// under faces alike.
		float rows = max(g, 1.0);
		float r = lp.z * rows;
		float course = floor(r);
		float t = fract(r);
		float w = lp.x / 0.16 + course * 0.5;
		float seam = step(abs(fract(w) - 0.5), 0.04);
		col *= 0.8 + 0.3 * hash(vec2(floor(w), course + data.a * 17.0));
		col *= 0.65 + 0.35 * smoothstep(0.0, 0.85, t);
		col *= 1.0 - 0.35 * seam;
		if (face != 1) col = COLOR.rgb * 0.6;
		rough = 0.9;
	}
	if (f == F_FLOWERS) {
		// A bush of leaves with blossoms (the instance colour) that thins
		// to a ragged top edge.
		vec2 q = face == 1 ? lp.xz : vec2(lp.x + lp.z, lp.y);
		float leaf = fbm(q * 18.0 + data.a * 9.0);
		vec3 green = mix(vec3(0.1, 0.2, 0.06), vec3(0.24, 0.36, 0.1), leaf);
		float cells = 14.0;
		vec2 c = q * cells;
		vec2 id = floor(c);
		vec2 o = vec2(hash(id + data.a), hash(id.yx + 3.1)) * 0.6 + 0.2;
		float blossom = step(length(fract(c) - o), 0.24) * step(0.45, hash(id * 1.7 + data.a));
		vec3 bloom = COLOR.rgb * (0.85 + 0.3 * hash(id + 9.0));
		col = mix(green, bloom, blossom);
		if (face != 1) {
			float top = 0.5 * size.y - lp.y;
			float rag = (0.25 + 0.5 * noise(vec2((lp.x + lp.z) * 9.0, data.a * 20.0))) * size.y;
			if (top < rag * 0.7 && noise(q * 22.0) < 0.55 - top / size.y) discard;
		}
		rough = 0.8;
	}
	if (f == F_SOIL) {
		col *= 0.7 + 0.4 * noise(uv * 30.0);
		rough = 1.0;
	}
	if (f == F_LOGPILE) {
		// Split logs stacked with their ends out (along Z): rings of end
		// grain in front, bark curves on the top and sides.
		if (face == 2) {
			vec2 q = lp.xy / 0.13;
			q.x += step(1.0, mod(floor(q.y), 2.0)) * 0.5;
			vec2 id = floor(q);
			vec2 cxy = fract(q) - 0.5;
			cxy += (vec2(hash(id), hash(id + 5.0)) - 0.5) * 0.12;
			float r = length(cxy);
			float rr = 0.42 + 0.06 * hash(id + 2.0);
			vec3 end_grain = vec3(0.62, 0.5, 0.34) * (0.85 + 0.15 * sin(r * 70.0 + hash(id) * 6.0));
			end_grain *= 0.8 + 0.35 * hash(id + 11.0);
			vec3 bark = vec3(0.22, 0.16, 0.11);
			vec3 gap = vec3(0.04, 0.03, 0.02);
			col = r < rr - 0.05 ? end_grain : (r < rr ? bark : gap);
			// Split logs: some are half rounds.
			if (hash(id + 7.0) > 0.6 && cxy.x > 0.02 && r < rr) col = end_grain * 0.9;
		} else {
			float s = lp.y / 0.13;
			if (face == 1) s = lp.x / 0.13;
			float k = fract(s);
			col = vec3(0.24, 0.17, 0.11) * (0.7 + 0.3 * sin(k * 3.1416)) * (0.8 + 0.4 * noise(lp.xz * vec2(4.0, 30.0) + lp.y * 9.0));
		}
		rough = 0.95;
	}
	if (f == F_GLASS) {
		// Horn or thick glass panes in an iron frame: dull by day.
		vec2 q = vec2(face == 0 ? lp.z : lp.x, lp.y);
		float bar = step(0.42, abs(fract(q.x / max(size.x, size.z)) - 0.5)) + step(0.45, abs(fract(q.y / size.y) - 0.5));
		col = mix(vec3(0.32, 0.26, 0.16), vec3(0.08, 0.07, 0.06), clamp(bar, 0.0, 1.0));
		rough = 0.3;
		spec = 0.6;
		glow = vec3(1.0, 0.6, 0.25) * lamp * 3.0 * (1.0 - clamp(bar, 0.0, 1.0));
	}
	if (f == F_WATER) {
		float rip = noise(lp.xz * 9.0 + TIME * vec2(0.3, 0.2)) - noise(lp.xz * 9.0 - TIME * vec2(0.2, 0.35));
		col = vec3(0.05, 0.08, 0.07) + rip * 0.02;
		NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(rip * 0.15, 0.0, rip * 0.1, 0.0)).xyz);
		rough = 0.06;
		spec = 0.7;
	}
	if (f == F_LOG) {
		// A hollowed log lying on its side, its own X up: above the cut (g,
		// m from the axis) there is nothing; inside it is dark and wet.
		if (lp.x > g) discard;
		if (!FRONT_FACING) col = vec3(0.12, 0.09, 0.06);
		else if (side) col *= 0.7 + 0.3 * noise(vec2(atan(lp.z, lp.x) * 6.0, lp.y * 3.0));
		else col = vec3(0.55, 0.42, 0.28) * (0.85 + 0.15 * sin(length(lp.xz) * 90.0));
	}
	if (f == F_WINDOW) {
		// Leaded diamond panes behind a dark frame (only for plain boxes
		// that stand in for houses, as in the preview).
		vec2 q = uv / 0.14;
		vec2 dq = vec2(q.x + q.y, q.x - q.y);
		float lead = step(0.43, abs(fract(dq.x) - 0.5)) + step(0.43, abs(fract(dq.y) - 0.5));
		col = mix(vec3(0.16, 0.18, 0.2) + 0.08 * noise(uv * 3.0), vec3(0.04), clamp(lead, 0.0, 1.0));
		rough = 0.35;
		spec = 0.35;
	}
	// A little grime low down and some colour drift, so nothing is flat.
	if (f != F_WATER && f != F_WINDOW && f != F_GLASS) {
		col *= 0.88 + 0.12 * noise(lp.xy * 1.7 + lp.zz + data.a * 13.0);
	}
	if (!FRONT_FACING && f != F_LOG) col *= 0.5;
	// The colours above are written as they look (sRGB); light works in
	// linear terms.
	ALBEDO = pow(max(col, vec3(0.0)), vec3(2.2));
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = spec;
	EMISSION = glow;
}
