shader_type spatial;
render_mode cull_disabled;
// Flags, pennants, swallow-tailed banners and hanging gonfalons
// (maps/props/flags.gd): every piece of cloth is the same small grid
// (16 x 4 quads, UV.x along the cloth from where it is fastened, UV.y
// across it), shaped, turned to the wind and waved here, and its arms
// painted here from per-instance numbers, so that a whole city's flags are
// one MultiMesh and no two alike.
//
// The instance's transform is a pure turn (no scale): its origin is where
// the cloth is fastened (a flag: on the pole's axis at the top of the
// hoist; a gonfalon: the middle of its crossbar), its X the way a flag
// hangs when there is no wind (a gonfalon: along the crossbar), its Y up.
//
// Instance colour: rgb the field's tincture (sRGB), a the partition or
// charge (see `arms()`). Custom data: r the second tincture packed as
// r + 256 g + 65536 b (sRGB bytes), g the kind (0 flag, 1 tapered pennant,
// 2 swallow-tailed banner, 3 gonfalon on a wall, 4 gonfalon on a
// standing pole), b the length (fly; a gonfalon's
// drop), a the hoist (a gonfalon's width), both in metres.

/// The wind, m/s, world axes (flags.gd's set_wind). When the map gets its
/// `wind_air` global this can read that instead.
uniform vec3 wind = vec3(0.0);

varying flat vec4 v_field;
varying flat vec4 v_charge;
varying vec2 v_size;
varying vec2 v_her;
varying float v_fly;

vec3 unpack_rgb(float p) {
	float n = floor(p + 0.5);
	float r = mod(n, 256.0);
	float g = mod(floor(n / 256.0), 256.0);
	float b = floor(n / 65536.0);
	return vec3(r, g, b) / 255.0;
}

/// The cloth's shape before it is turned: X the way it streams, Y up, Z
/// across. u from where it is fastened (0) to its free end (1), v across.
/// `a` is the droop: 0 straight down, pi/2 streaming level.
vec3 cloth(float u, float v, float kind, float len, float hoist, float a, float t, float speed, float s, float ph) {
	if (kind > 2.5) {
		// A gonfalon hangs from its crossbar; three tails at the foot.
		float drop = len * (1.0 - 0.16 * abs(sin(6.2832 * v)));
		float y = u * drop;
		float across = (v - 0.5) * hoist;
		// `a` here is how far it swings out from the wall, signed.
		float amp = mix(0.04, 0.22, s) * hoist;
		float freq = 0.25 + 0.09 * speed;
		float lambda = mix(2.2, 1.1, s) * len;
		float wave = sin(6.2832 * (y / lambda - freq * t) + ph + v * 1.7);
		float whip = sin(6.2832 * (2.3 * y / lambda - 2.2 * freq * t) + ph * 1.3 + v * 3.1);
		float z = amp * pow(u, 1.4) * wave + amp * 0.35 * s * u * u * u * whip;
		// Sideways it curls a little at its edges in a wind.
		z += s * 0.06 * hoist * (cos(3.1416 * (v - 0.5) * 2.0) - 0.5) * u;
		vec3 p = vec3(across, -y * cos(a), y * sin(a));
		p.y -= z * sin(a);
		p.z += z * cos(a);
		return p;
	}
	float taper = kind > 0.5 && kind < 1.5 ? 0.375 : 1.0;
	float notch = kind < 0.5 ? 0.0 : (kind < 1.5 ? 0.12 : 0.3);
	float h = hoist * mix(1.0, taper, u);
	float reach = len * (1.0 - notch * (1.0 - abs(2.0 * v - 1.0)));
	float x = u * reach;
	// Waves run out from the pole, faster and shorter in a stronger wind,
	// and grow towards the free end, where the whip is.
	float freq = 0.35 + 0.15 * speed;
	float lambda = mix(1.1, 0.55, s) * len;
	float amp = mix(0.10, 0.20, s) * hoist * mix(1.0, 0.9, s * s);
	float w1 = sin(6.2832 * (x / lambda - freq * t) + ph + v * 1.3);
	float w2 = sin(6.2832 * (2.4 * x / lambda - 2.3 * freq * t) + ph * 1.7 + v * 2.1);
	float z = amp * pow(u, 1.25) * w1 + amp * 0.5 * s * u * u * u * w2;
	// Limp, it hangs in folds.
	z += (1.0 - s) * 0.10 * hoist * sin(x * 7.0 + ph) * smoothstep(0.0, 0.3, u);
	// Hoist up the pole; the fly droops at `a` from straight down, gathered
	// shorter when it hangs.
	float gather = mix(0.55, 1.0, s);
	vec3 p = vec3(0.04 + x * sin(a), -0.5 * hoist + (0.5 - v) * h - x * cos(a) * gather, z);
	// The flapping also lifts and drops the fly a little.
	p.y += amp * 0.25 * s * u * u * w2;
	return p;
}

void vertex() {
	float kind = INSTANCE_CUSTOM.g;
	float len = INSTANCE_CUSTOM.b;
	float hoist = INSTANCE_CUSTOM.a;
	v_field = vec4(pow(COLOR.rgb, vec3(2.2)), COLOR.a);
	v_charge = vec4(pow(unpack_rgb(INSTANCE_CUSTOM.r), vec3(2.2)), kind);
	vec3 o = MODEL_MATRIX[3].xyz;
	float ph = fract(sin(dot(o, vec3(12.9898, 78.233, 37.719))) * 43758.5453) * 6.2832;
	float t = TIME;
	// The wind as the cloth knows it: in its own axes, with gusts.
	vec3 w = transpose(mat3(MODEL_MATRIX)) * wind;
	float gust = 1.0 + 0.2 * sin(t * 0.63 + ph) * sin(t * 1.71 + ph * 0.5);
	float speed = length(w.xz) * gust;
	float s = smoothstep(0.4, 13.0, speed);
	s = sqrt(s);

	vec3 p;
	vec3 du;
	vec3 dv;
	float e = 0.02;
	if (kind > 2.5) {
		// Swings out from the wall with the wind across it, leans with the
		// wind along it, and flutters with either.
		float a = 1.1 * tanh(w.z * gust / 11.0) + 0.04 * sin(t * 0.8 + ph);
		// It cannot swing back into the wall or its pole.
		a = max(a, -0.1);
		float lean = 0.4 * tanh(w.x * gust / 12.0);
		float fs = length(vec2(w.z, w.x * 0.6)) * gust;
		float sw = sqrt(smoothstep(0.4, 13.0, fs));
		p = cloth(UV.x, UV.y, kind, len, hoist, a, t, fs, sw, ph);
		du = cloth(UV.x + e, UV.y, kind, len, hoist, a, t, fs, sw, ph) - p;
		dv = cloth(UV.x, UV.y + e, kind, len, hoist, a, t, fs, sw, ph) - p;
		// Lean: the foot goes downwind along the bar, the top stays.
		mat2 lr = mat2(vec2(cos(lean), sin(lean)), vec2(-sin(lean), cos(lean)));
		p.xy = lr * p.xy;
		du.xy = lr * du.xy;
		dv.xy = lr * dv.xy;
		v_her = vec2(UV.y, UV.x);
		v_size = vec2(hoist, len);
	} else {
		float a = mix(0.28, 1.52, s);
		p = cloth(UV.x, UV.y, kind, len, hoist, a, t, speed, s, ph);
		du = cloth(UV.x + e, UV.y, kind, len, hoist, a, t, speed, s, ph) - p;
		dv = cloth(UV.x, UV.y + e, kind, len, hoist, a, t, speed, s, ph) - p;
		// Turn about the pole to fly downwind; with no wind it rests along
		// its own X and sways a little.
		vec2 d = w.xz + vec2(0.6, 0.0) * (1.0 - s);
		float yaw = atan(d.y, d.x) + (1.0 - s) * 0.35 * sin(t * 0.37 + ph) + 0.08 * s * sin(t * 1.3 + ph);
		float c = cos(yaw);
		float sn = sin(yaw);
		mat3 turn = mat3(vec3(c, 0.0, sn), vec3(0.0, 1.0, 0.0), vec3(-sn, 0.0, c));
		p = turn * p;
		du = turn * du;
		dv = turn * dv;
		v_her = UV;
		v_size = vec2(len, hoist);
	}
	vec3 n = cross(dv, du);
	float nl = length(n);
	NORMAL = nl > 1e-6 ? n / nl : vec3(0.0, 0.0, 1.0);
	VERTEX = p;
	v_fly = UV.x;
}

/// 1 inside (d > 0), 0 outside, softened by a pixel.
float inside(float d) {
	float w = max(fwidth(d), 1e-4) * 0.75;
	return smoothstep(-w, w, d);
}

void fragment() {
	float pattern = floor(v_field.a + 0.5);
	float kind = v_charge.a;
	// Heraldic coordinates: x from the hoist (or the left), y from the top,
	// both 0-1; q the same in metres from the middle.
	vec2 h = v_her;
	vec2 sz = v_size;
	vec2 q = (h - 0.5) * sz;
	float small = min(sz.x, sz.y);
	float m = 0.0;
	if (pattern < 0.5) {
		m = 0.0;
	} else if (pattern < 1.5) {
		// Per pale.
		m = inside(q.x);
	} else if (pattern < 2.5) {
		// Per fess.
		m = inside(q.y);
	} else if (pattern < 3.5) {
		// Quarterly.
		m = abs(inside(q.x) - inside(q.y));
	} else if (pattern < 4.5) {
		// A chevron, point up.
		float top = -0.1 * sz.y + abs(q.x) * (sz.y / max(sz.x, 0.01)) * 1.1;
		m = inside(q.y - top) * inside(top + 0.22 * sz.y - q.y);
	} else if (pattern < 5.5) {
		// A cross; on a flag the upright stands nearer the hoist.
		float cx = kind > 2.5 ? 0.0 : -0.12 * sz.x;
		float arm = 0.1 * small;
		m = max(inside(arm - abs(q.x - cx)), inside(arm - abs(q.y)));
	} else if (pattern < 6.5) {
		// A bend, from the top of the hoist down to the foot of the fly.
		vec2 dir = normalize(sz);
		float d = abs(q.x * dir.y - q.y * dir.x);
		m = inside(0.13 * small - d);
	} else if (pattern < 7.5) {
		// A bordure.
		vec2 e = min(h, 1.0 - h) * sz;
		if (kind > 0.5 && kind < 2.5) {
			e.x = h.x * sz.x;
		}
		m = inside(0.11 * small - min(e.x, e.y));
	} else if (pattern < 8.5) {
		// A saltire.
		vec2 dir = normalize(sz);
		float d1 = abs(q.x * dir.y - q.y * dir.x);
		float d2 = abs(q.x * dir.y + q.y * dir.x);
		m = inside(0.1 * small - min(d1, d2));
	} else {
		// A device: a six-pointed mullet (star) near the hoist.
		vec2 c = q - vec2(kind > 2.5 ? 0.0 : -0.18 * sz.x, kind > 2.5 ? -0.12 * sz.y : 0.0);
		float r = 0.34 * small;
		float th = atan(c.y, c.x) + 1.5708;
		float spike = pow(abs(cos(3.0 * th)), 3.0);
		m = inside(r * mix(0.5, 1.0, spike) - length(c));
	}
	vec3 col = mix(v_field.rgb, v_charge.rgb, m);
	// The sleeve at the pole is cloth doubled over; the fly is weathered
	// and a little dirtier towards its edges.
	float sleeve = kind > 2.5 ? 0.0 : 1.0 - inside(v_fly * sz.x - 0.07);
	col *= 1.0 - 0.18 * sleeve;
	col *= 1.0 - 0.12 * smoothstep(0.6, 1.0, v_fly);
	ALBEDO = col;
	ROUGHNESS = 0.88;
	SPECULAR = 0.25;
	// Thin cloth: the light behind it shines through.
	BACKLIGHT = col * 0.55;
}
