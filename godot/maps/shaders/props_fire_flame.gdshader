shader_type spatial;
// The flames of torches, braziers and fire baskets (maps/props/fire.gd), and
// the sparks over the bigger fires: every one a quad from one MultiMesh.
// The quad always faces the camera but keeps to the flame's own axis, so a
// flame reads from the side, from above and from the drone's low pass
// alike. The axis is straight up in calm air and leans over with `wind`
// (blown nearly flat at 15 m/s); the flame stretches and thins as it
// leans. Its tongues are noise scrolled up through a teardrop and torn at
// the top. Premultiplied alpha: the hot core adds light, the cooler edges
// hide a little of what is behind, so the flame shows against a bright day
// sky and blooms at night. Not sorted against other flames, not lit.
//
// Instance: the transform's origin is the foot of the flame, its X and Y
// lengths the flame's width and height (the rotation is not used).
// Custom data: x = the fire's seed, y = kind (0 a tongue, 1 the hot core,
// 2 sparks), z = heat (1 an open fire, below 1 duller and redder), w = how
// much the wind moves it (1 a flame, more for sparks).
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_disabled, shadows_disabled, skip_vertex_transform;

#include "props_fire.gdshaderinc"

/// The air's wind, m/s, world axes (fire.gd set_wind).
uniform vec3 wind = vec3(0.0);
/// 0 by day, 1 at night: how far the fires outshine their surroundings.
uniform float lamp = 0.0;
/// Brightness by day and at night.
uniform vec2 gain = vec2(1.15, 3.5);

varying flat float seed;
varying flat float kind;
varying flat float heat;
varying float glow;
varying float speed;
varying float aspect;
varying float tall;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	float w = length(MODEL_MATRIX[0].xyz);
	float h = length(MODEL_MATRIX[1].xyz);
	seed = INSTANCE_CUSTOM.x;
	kind = INSTANCE_CUSTOM.y;
	heat = INSTANCE_CUSTOM.z;
	float blown = INSTANCE_CUSTOM.w;
	float t = TIME;
	// Gusts: the wind's strength wanders a little, each fire its own way.
	vec3 flat_wind = vec3(wind.x, 0.0, wind.z);
	float ws = length(flat_wind);
	float gust = 0.8 + 0.4 * fire_wobble(t * 0.9, seed + 11.0);
	float pushed = ws * gust * blown;
	vec3 along = ws > 0.01 ? flat_wind / ws : vec3(1.0, 0.0, 0.0);
	float lean = 1.45 * (1.0 - exp(-pow(pushed / 7.0, 1.4)));
	// A flame sways a little even in still air.
	float sway = (fire_wobble(t * 2.3, seed + 5.0) - 0.5) * 0.25;
	vec3 sideways = normalize(cross(vec3(0.0, 1.0, 0.0), along));
	vec3 axis = normalize(cos(lean) * vec3(0.0, 1.0, 0.0) + sin(lean) * along + sway * sideways);
	speed = pushed;
	// Leaning flames are drawn out longer and thinner; each flickers in
	// height on its own.
	float breathe = kind > 1.5 ? 1.0 : 0.85 + 0.3 * fire_wobble(t * 3.1, seed + kind * 2.0);
	h *= breathe * (1.0 + 0.008 * pushed);
	w *= mix(1.0, 0.8, lean / 1.45);
	vec3 to_cam = CAMERA_POSITION_WORLD - origin;
	to_cam = length(to_cam) > 0.001 ? normalize(to_cam) : vec3(0.0, 0.0, 1.0);
	vec3 side = cross(axis, to_cam);
	if (length(side) < 0.02) {
		side = INV_VIEW_MATRIX[0].xyz;
	}
	side = normalize(side);
	vec3 up = normalize(cross(to_cam, side));
	// Seen along its axis (from above) a flame is a short round blob.
	float along_view = abs(dot(axis, to_cam));
	float shown = max(sqrt(1.0 - along_view * along_view), 0.45);
	float hh = h * shown;
	if (along_view > 0.8) {
		// Then the quad is centred on the fire, not standing from its foot.
		origin -= up * hh * 0.25 * smoothstep(0.8, 1.0, along_view);
	}
	aspect = w / max(hh, 1e-3);
	tall = hh;
	vec3 world = origin + side * VERTEX.x * w + up * VERTEX.y * hh;
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	glow = fire_flicker(seed, t) * mix(gain.x, gain.y, lamp);
}

// A colour along the flame's heat, 0 cold (dark red) to 1 white-hot.
vec3 ramp(float x) {
	vec3 c = mix(vec3(0.45, 0.04, 0.0), vec3(1.0, 0.3, 0.03), smoothstep(0.0, 0.4, x));
	c = mix(c, vec3(1.0, 0.68, 0.22), smoothstep(0.35, 0.75, x));
	return mix(c, vec3(1.0, 0.93, 0.75), smoothstep(0.75, 1.0, x));
}

void fragment() {
	vec2 uv = UV;
	uv.y = 1.0 - uv.y; // 0 at the foot, 1 at the tip
	float t = TIME;
	if (kind > 1.5) {
		// Sparks: a dozen points rising through the quad, each dying out on
		// the way up; quicker and more of them in a wind.
		float lit = 0.0;
		for (int i = 0; i < 12; i++) {
			float fi = float(i);
			float r = fire_hash(vec2(fi, seed));
			float rise = 0.25 + 0.35 * r + speed * 0.02;
			float p = fract(t * rise + fire_hash(vec2(seed, fi)));
			float x = 0.5 + (fire_hash(vec2(fi * 1.7, seed + 2.0)) - 0.5) * (0.3 + 0.7 * p)
					+ 0.12 * sin(t * (1.3 + r) + fi) * p;
			vec2 d = vec2((uv.x - x) * aspect, uv.y - p * 0.98);
			float size = 0.035 * (1.0 - 0.6 * p) / tall;
			lit += smoothstep(size, 0.0, length(d)) * (1.0 - p) * (1.0 - p)
					* step(0.35, fire_wobble(t * 6.0 + fi, seed + fi));
		}
		vec3 col = mix(vec3(1.0, 0.45, 0.08), vec3(1.0, 0.8, 0.4), lit);
		float a = clamp(lit, 0.0, 1.0);
		ALBEDO = col * a * glow * 1.6;
		ALPHA = 0.0;
	} else {
		bool core = kind > 0.5;
		// Noise scrolled up and the flame's width pushed about by it.
		float rate = core ? 3.4 : 2.6;
		vec2 q = vec2(uv.x * 2.2 + seed * 3.1, uv.y * 1.6 - t * rate);
		float n = fire_fbm(q);
		float n2 = fire_fbm(q * 2.1 + vec2(1.3, -t * 1.2));
		float x = uv.x - 0.5 + (n - 0.5) * 0.6 * uv.y;
		// Teardrop: round at the foot, drawn to a point at the tip.
		float half_w = 0.5 * sqrt(smoothstep(0.0, 0.3, uv.y + 0.08)) * pow(1.0 - uv.y, 0.5);
		float body = 1.0 - abs(x) / max(half_w, 1e-3);
		// Torn into tongues higher up.
		float shape = body - uv.y * 0.8 * (1.0 - n2) - (1.0 - n) * 0.25;
		float a = smoothstep(0.0, 0.25, shape);
		float hot = clamp(shape * 1.05 + (1.0 - uv.y) * 0.2, 0.0, 1.0) * heat;
		if (core) {
			hot = clamp(hot + 0.25, 0.0, 1.0);
		}
		vec3 col = ramp(hot);
		// The foot of the flame is a little blue-dark where it meets the
		// fuel, so it does not glow as a slab.
		a *= smoothstep(0.0, 0.08, uv.y);
		ALBEDO = col * a * glow * (core ? 1.4 : 1.0);
		ALPHA = a * (core ? 0.25 : 0.5);
	}
}
