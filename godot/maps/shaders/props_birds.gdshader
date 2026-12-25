shader_type spatial;
render_mode cull_disabled, skip_vertex_transform;
// Birds (maps/props/birds.gd): every bird is one MultiMesh instance of an
// 8-triangle bird (a keel for the body seen from the side, a flat wedge for
// body and tail seen from above or below, two wings of an inner and an
// outer panel), drawn 1 unit across the wings with the nose along +Z. All of
// the flight is worked out here from the time, so birds cost no script at
// all and never touch the physics.
//
// The instance's transform is not where the bird is but the frame of its
// flock's path: the origin is the middle of the orbit (or the perch), the
// basis's X and Z columns are the orbit's two half-axes in metres and its Y
// column how far up and down the flock swings. The bird finds its own place
// on that path, banks into the turn as a real bird must (lift = the turn's
// pull + gravity), and flaps by species.
//
// Instance colour: rgb the plumage, a the wing span in metres.
// Instance custom: x = species + 4 * kind, y the flock's phase (all birds
// of one flock share it), z the speed along the path in m/s (signed: the
// sense of the orbit), w the bird's own seed (0..1).
// Species: 0 pigeon, 1 crow, 2 gull, 3 swift. Kinds: 0 ellipse orbit,
// 1 figure of eight, 2 sitting on a perch and now and then taking off for
// a loop, 3 held in place and flapping (for looking at the shape).

/// When 0 or more, the time used instead of TIME (for pictures at exact
/// moments). Leave at -1 in the game.
uniform float clock = -1.0;
/// Birds bend away from this point (the craft, world space) within
/// `shy_radius`. Far below the world by default, so nobody shies.
uniform vec3 shy_from = vec3(0.0, -100000.0, 0.0);
uniform float shy_radius = 9.0;

varying float v_span;
varying flat float v_species;
varying flat float v_part;
varying vec3 v_normal;


float hash(float n) {
	return fract(sin(n * 127.1 + 311.7) * 43758.5453);
}

/// How loosely a species keeps together, m: pigeons tight, gulls each on
/// their own; never more than a share of the orbit so nobody flies through
/// the middle.
float spread_of(int sp, float rm) {
	float s = sp == 0 ? 2.5 : (sp == 1 ? 7.0 : (sp == 2 ? 12.0 : 3.0));
	return min(s, 0.35 * rm);
}

vec3 shy(vec3 p) {
	vec3 d = p - shy_from;
	float r = length(d);
	float k = max(shy_radius - r, 0.0);
	return p + d / max(r, 0.01) * k * k / shy_radius;
}

/// Where a flying bird is at time t (world space).
vec3 orbit_at(float t, mat4 m, int kind, int sp, float phase, float speed, float seed) {
	float rx = length(m[0].xyz);
	float rz = length(m[2].xyz);
	float rm = max(0.5 * (rx + rz), 1.0);
	float spread = spread_of(sp, rm);
	// Gulls share the circle but spread round all of it; flocks keep
	// within a few lengths of each other along the track.
	float lag = sp == 2 ? TAU : 1.6 * spread / rm;
	float rate = speed / rm / (kind == 1 ? 1.5 : 1.0);
	float a = phase + t * rate + (hash(seed) - 0.5) * lag;
	// Slow shuffling inside the flock: along the track, across it, up and down.
	a += sin(t * 0.21 + seed * 61.0) * 0.5 * spread / rm;
	float rs = 1.0 + ((hash(seed + 1.3) - 0.5) * 1.6 * spread + sin(t * 0.17 + seed * 37.0) * 0.35 * spread) / rm;
	rs = max(rs, 0.4);
	vec3 u = kind == 1 ? vec3(sin(a), 0.0, sin(2.0 * a)) * rs : vec3(cos(a), 0.0, sin(a)) * rs;
	u.y = sin(a * 0.5 + phase * 3.0) * 0.6 + sin(t * 0.09 + phase) * 0.4;
	vec3 p = (m * vec4(u, 1.0)).xyz;
	// The whole orbit wanders a little, so no two laps are alike.
	p += vec3(sin(t * 0.031 + phase), 0.0, cos(t * 0.027 + phase * 1.7)) * 0.12 * rm;
	p.y += (hash(seed + 2.7) - 0.5) * spread * 0.5 + sin(t * 0.29 + seed * 23.0) * spread * 0.15;
	if (sp == 3) {
		// Swifts and swallows dart after insects.
		p += vec3(sin(t * 1.9 + seed * 11.0), 0.35 * sin(t * 2.7 + seed * 5.0), cos(t * 1.6 + seed * 7.0)) * 1.4;
	}
	return shy(p);
}

/// A sitting bird's loop: away along its perch, round and back. Returns
/// where it is; `fly` is 0 sitting, 1 in the air.
vec3 perch_at(float t, mat4 m, float phase, float speed, float seed, out float fly) {
	float period = 26.0 + 30.0 * hash(phase);
	float r = length(m[2].xyz);
	float rs = 0.8 + 0.4 * hash(seed + 4.1);
	float dur = TAU * r * rs / max(speed, 1.0) * 1.25;
	// The row goes up together, one after another within a second or so.
	float ut = mod(t + phase * 7.0 - hash(seed) * 1.2, period);
	if (ut > dur) {
		fly = 0.0;
		return (m * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	}
	fly = min(smoothstep(0.0, 0.35, ut), smoothstep(dur, dur - 0.35, ut));
	float e = ut / dur;
	e = e - 0.8 * sin(TAU * e) / TAU;
	// The basis carries the loop's size (X along the perch, Z out from it).
	vec3 u = vec3(sin(TAU * e) * rs, sin(3.14159 * e), (1.0 - cos(TAU * e)) * rs);
	return shy((m * vec4(u, 1.0)).xyz);
}

/// Wing angles at the shoulder and at the wrist (rad, up is +), and how far
/// the hand sweeps back (rad) as it does on the upstroke.
vec3 flap(int sp, float t, float seed, float force) {
	float hz;
	float gate;
	vec2 amp;
	vec2 glide;
	if (sp == 0) {
		// Pigeon: quick beats; now and then a glide with the wings in a V.
		hz = 7.5;
		gate = smoothstep(-0.3, 0.3, sin(t * 0.55 + seed * 31.0) + 0.5);
		amp = vec2(0.85, 0.45);
		glide = vec2(0.42, 0.05);
	} else if (sp == 1) {
		// Crow: slow rowing beats, short flat glides.
		hz = 4.0;
		gate = smoothstep(-0.3, 0.3, sin(t * 0.4 + seed * 29.0) + 0.3);
		amp = vec2(0.6, 0.35);
		glide = vec2(0.06, 0.02);
	} else if (sp == 2) {
		// Gull: mostly gliding on bent wings, a few slow flaps now and then.
		hz = 2.8;
		gate = smoothstep(0.55, 0.75, sin(t * 0.23 + seed * 17.0));
		amp = vec2(0.5, 0.3);
		glide = vec2(0.16, -0.3);
	} else {
		// Swift: bursts of flickering beats between glides on stiff wings.
		hz = 9.5;
		gate = smoothstep(-0.2, 0.2, sin(t * 1.4 + seed * 13.0));
		amp = vec2(0.5, 0.2);
		glide = vec2(0.03, -0.06);
	}
	gate = max(gate, force);
	float ph = t * TAU * hz * (0.92 + 0.16 * hash(seed + 9.0)) + seed * 50.0;
	float th1 = mix(glide.x, amp.x * sin(ph) + 0.1, gate);
	float th2 = mix(glide.y, amp.y * sin(ph - 0.9), gate);
	float sweep = gate * max(cos(ph), 0.0) * 0.6;
	return vec3(th1, th2, sweep);
}

void vertex() {
	float t = clock >= 0.0 ? clock : TIME;
	float code = INSTANCE_CUSTOM.x + 0.01;
	int kind = int(floor(code / 4.0));
	int sp = int(mod(code, 4.0));
	float phase = INSTANCE_CUSTOM.y;
	float speed = INSTANCE_CUSTOM.z;
	float seed = INSTANCE_CUSTOM.w;
	float span = COLOR.a;
	mat4 m = MODEL_MATRIX;
	vec3 up = vec3(0.0, 1.0, 0.0);

	// Where the bird is and which way it faces.
	vec3 pos;
	vec3 fwd;
	vec3 lift;
	float fold = 0.0;
	float force = 0.0;
	if (kind <= 1) {
		float dt = 0.05;
		pos = orbit_at(t, m, kind, sp, phase, speed, seed);
		vec3 ahead = orbit_at(t + dt, m, kind, sp, phase, speed, seed);
		vec3 back = orbit_at(t - dt, m, kind, sp, phase, speed, seed);
		fwd = normalize(ahead - back);
		lift = (ahead - 2.0 * pos + back) / (dt * dt) + vec3(0.0, 9.81, 0.0);
	} else if (kind == 2) {
		float fly;
		float dt = 0.05;
		pos = perch_at(t, m, phase, speed, seed, fly);
		float f2;
		vec3 ahead = perch_at(t + dt, m, phase, speed, seed, f2);
		vec3 back = perch_at(t - dt, m, phase, speed, seed, f2);
		vec3 sit = normalize(m[0].xyz);
		// Not all sit square to the ridge.
		float yaw = (hash(seed + 5.0) - 0.5) * 0.9;
		sit = normalize(sit * cos(yaw) + cross(up, sit) * sin(yaw));
		vec3 v = ahead - back;
		fwd = length(v) > 0.02 ? normalize(v) : sit;
		fwd = normalize(mix(sit, fwd, smoothstep(0.0, 0.3, fly)));
		lift = (ahead - 2.0 * pos + back) / (dt * dt) + vec3(0.0, 9.81, 0.0);
		fold = 1.0 - fly;
		force = fly;
		// Sitting: the body rests on the feet, nose a little up.
		pos += up * (0.1 * span * fold);
		fwd = normalize(fwd + up * 0.5 * fold);
	} else {
		pos = (m * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
		fwd = normalize(m[0].xyz);
		lift = up;
		force = sp == 2 ? 1.0 : 0.0;
	}
	// Bank into the turn, as far as the pull asks, never past 60 degrees.
	vec3 level = up - fwd * dot(up, fwd);
	level = length(level) > 0.001 ? normalize(level) : vec3(0.0, 0.0, 1.0);
	vec3 side = cross(fwd, level);
	lift -= fwd * dot(lift, fwd);
	float bank = clamp(atan(dot(lift, side), max(dot(lift, level), 0.01)), -1.05, 1.05);
	vec3 bup = level * cos(bank) + side * sin(bank);
	vec3 right = cross(bup, fwd);

	// The species' shape: chord (how broad the wing), sweep of the tip, body length.
	vec3 shape = sp == 0 ? vec3(1.0, 0.08, 0.5) : (sp == 1 ? vec3(1.3, 0.02, 0.52) : (sp == 2 ? vec3(0.72, 0.14, 0.46) : vec3(0.55, 0.28, 0.4)));
	vec3 l = VERTEX;
	vec3 nl;
	float part = UV.x;
	float ax = abs(l.x);
	float sg = l.x < 0.0 ? -1.0 : 1.0;
	if (part > 1.5) {
		const float SH = 0.03;
		const float WR = 0.22;
		float z = 0.03 + (l.z - 0.03) * shape.x;
		z -= shape.y * pow(max(ax - SH, 0.0) / 0.47, 1.5) * 0.47;
		vec3 th = flap(sp, t, seed, force);
		float inner = clamp(ax, SH, WR) - SH;
		float outer = max(ax - WR, 0.0);
		vec2 e = vec2(SH + inner * cos(th.x), inner * sin(th.x));
		if (ax <= SH) {
			e = vec2(ax, 0.0);
		}
		float tt = th.x + th.y;
		float px = e.x + outer * cos(tt) * cos(th.z);
		float py = e.y + outer * sin(tt);
		z -= outer * sin(th.z);
		float a = UV.y > 0.5 ? tt : th.x;
		vec3 open = vec3(sg * px, py, z);
		nl = vec3(-sg * sin(a), cos(a), 0.0);
		// Folded: the wing lies along the back, its tip at the tail.
		vec3 closed = vec3(sg * (0.035 + 0.03 * ax), 0.025, 0.06 - ax * 0.7 + (l.z - 0.03) * 0.25);
		l = mix(open, closed, fold);
		nl = normalize(mix(nl, vec3(sg * 0.6, 1.0, 0.0), fold));
	} else {
		l.z *= shape.z / 0.5;
		nl = part < 0.5 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 1.0, 0.0);
	}
	vec3 world = pos + (right * l.x + bup * l.y + fwd * l.z) * span;
	vec3 nw = right * nl.x + bup * nl.y + fwd * nl.z;
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	NORMAL = normalize(mat3(VIEW_MATRIX) * nw);
	v_normal = NORMAL;
	v_span = ax / 0.5;
	v_species = float(sp);
	v_part = part;
}

void fragment() {
	int sp = int(v_species + 0.5);
	// A thin sheet: light the side we look at; a wing seen from below while
	// the sun is above it is in its own shade.
	float top = dot(v_normal, -VERTEX);
	NORMAL = normalize(v_normal) * (top >= 0.0 ? 1.0 : -1.0);
	vec3 c = COLOR.rgb;
	float rough = 0.85;
	if (sp == 0) {
		// Dark flight feathers at the tips.
		c *= mix(1.0, 0.45, smoothstep(0.7, 0.9, v_span));
	} else if (sp == 1) {
		rough = 0.45;
	} else if (sp == 2) {
		// White below, grey mantle above, black wing tips.
		vec3 mantle = c * vec3(0.66, 0.7, 0.76);
		c = (v_part > 1.5 && top >= 0.0) ? mantle : c;
		c = mix(c, vec3(0.05), smoothstep(0.8, 0.86, v_span));
	}
	ALBEDO = c;
	ROUGHNESS = rough;
	SPECULAR = 0.3;
	// A gull's thin pale wings glow a little against the sun; the others
	// stay dark shapes against the sky.
	BACKLIGHT = sp == 2 ? c * 0.25 : vec3(0.0);
}
