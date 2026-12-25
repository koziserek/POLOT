shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform, specular_disabled, diffuse_lambert_wrap, shadows_disabled;
// Smoke from chimneys, bonfires and braziers, and steam (maps/props/smoke.gd).
//
// One plume is a handful of soft cards facing the camera, strung along the
// plume's path. Each card is born at the mouth, rides up the path and
// thins out at the top, then starts again (so the smoke rises without any
// particle system). The path goes straight up and curls slowly in calm
// air, and leans downwind and stretches as the wind grows; in a gale the
// plume is laid over and torn into puffs.
//
// A card is stretched along the path as seen on screen, so the column reads
// as one stream from the side and as round puffs from above. Cards close to
// the camera fade out (by their distance from the camera plane, against
// their size), so a drone flying through sees the puffs ahead thin away
// round it instead of flat cards sliding past. Soft where it meets roofs
// and ground (from the depth buffer). Lit as the scene is: pale grey by
// day, nearly gone by night but where a lamp or fire is near.
//
// Mesh: CARDS quads (corners -1..1 in VERTEX.xy), UV2.x the card's place
// along the plume (0..1), UV2.y its own random number.
// Instance: the transform's origin is the mouth (rotation and scale are
// not used). COLOR rgb the smoke's colour, a its density. CUSTOM r the
// strength (0 a thin wisp, 1 a cooking fire), g the phase (0..1), b the
// height (m), a the width at the top (m; at the mouth it is a quarter).

/// The wind, m/s, world axes (smoke.gd's set_wind).
uniform vec3 wind = vec3(0.0);
/// How thick the smoke is at most.
uniform float opacity = 0.55;
/// Metres over which it fades into what it meets.
uniform float soft_metres = 0.8;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;

varying vec2 corner;
varying vec2 card_right;
varying vec2 card_up;
varying float strength_v;
varying float torn;
varying float seed;
varying float size_m;
varying float age_v;
varying float alpha_v;

/// A random number from a point (Dave Hoskins' hash, no sine).
float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

/// Smooth value noise, 0..1.
float noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = mix(hash13(i), hash13(i + vec3(1.0, 0.0, 0.0)), f.x);
	float b = mix(hash13(i + vec3(0.0, 1.0, 0.0)), hash13(i + vec3(1.0, 1.0, 0.0)), f.x);
	float c = mix(hash13(i + vec3(0.0, 0.0, 1.0)), hash13(i + vec3(1.0, 0.0, 1.0)), f.x);
	float d = mix(hash13(i + vec3(0.0, 1.0, 1.0)), hash13(i + vec3(1.0, 1.0, 1.0)), f.x);
	return mix(mix(a, b, f.y), mix(c, d, f.y), f.z);
}

/// Where a card of the given age (0 at the mouth, 1 at the top) is,
/// relative to the mouth. `r` is the wind against a gale (0..1), `away`
/// the horizontal downwind direction.
vec3 path(float age, float r, vec2 away, float height, float top, float phase, float t) {
	// Buoyant smoke rises at a steady pace in calm air; in wind it is carried
	// off sideways and its rise flattens out.
	float rise = height * mix(age, 1.0 - (1.0 - age) * (1.0 - age), r) * mix(1.0, 0.3, r);
	float carried = height * 1.5 * pow(r, 0.8) * pow(age, mix(1.6, 1.05, r)) + 0.5 * age * age;
	// The slow curl of still air, wider as the plume widens.
	vec2 curl = vec2(sin(age * 4.1 + t * 0.31 + phase * 21.0), cos(age * 3.3 + t * 0.23 + phase * 13.0))
			* age * top * mix(0.35, 0.15, r);
	return vec3(away.x * carried + curl.x, rise, away.y * carried + curl.y);
}

void vertex() {
	float strength = INSTANCE_CUSTOM.r;
	float phase = INSTANCE_CUSTOM.g;
	float height = INSTANCE_CUSTOM.b;
	float top = INSTANCE_CUSTOM.a;
	seed = UV2.y;
	strength_v = strength;
	float speed = length(wind.xz);
	float r = clamp(speed / 15.0, 0.0, 1.0);
	vec2 away = speed > 0.05 ? wind.xz / speed : vec2(cos(phase * 6.283), sin(phase * 6.283));
	// A card's trip from mouth to top takes several seconds in calm air and
	// less in wind, a little longer for a tall plume.
	float trip = mix(9.0, 3.2, r) * sqrt(height / 10.0) * mix(1.15, 0.85, strength);
	float age = fract(UV2.x + TIME / trip + phase);
	age_v = age;
	vec3 mouth = MODEL_MATRIX[3].xyz;
	vec3 at = mouth + path(age, r, away, height, top, phase, TIME);
	vec3 tangent = path(min(age + 0.03, 1.0), r, away, height, top, phase, TIME)
			- path(max(age - 0.03, 0.0), r, away, height, top, phase, TIME);
	// In a strong wind the puffs break apart and wander off the line.
	vec3 jitter = vec3(seed - 0.5, hash13(vec3(seed * 91.0, phase, 3.0)) - 0.5, fract(seed * 17.3) - 0.5);
	at += jitter * age * (0.4 + 2.2 * r) * top * 0.5;
	// Wider as it rises and spreads, a little wider still in wind.
	float width = mix(top * 0.24, top, pow(age, 0.75)) * mix(0.75, 1.1, strength) * (1.0 + 0.35 * r * age);
	// The soft blob fills about two thirds of its card.
	size_m = width * 0.8;
	vec3 centre = (VIEW_MATRIX * vec4(at, 1.0)).xyz;
	vec2 along = (mat3(VIEW_MATRIX) * normalize(tangent + vec3(0.0, 1e-4, 0.0))).xy;
	float side_on = length(along);
	card_up = side_on > 0.05 ? along / side_on : vec2(0.0, 1.0);
	card_up = normalize(mix(vec2(0.0, 1.0), card_up, smoothstep(0.05, 0.35, side_on)));
	card_right = vec2(card_up.y, -card_up.x);
	// Seen side-on, a card reaches along the path to its neighbours (10
	// cards to a plume, smoke.gd's CARDS), so the narrow foot is one stream,
	// not a string of beads.
	float gap = height * (1.0 + 0.6 * r) / 10.0;
	float along_m = mix(size_m, max(size_m * 1.3, gap * 0.85), smoothstep(0.3, 0.9, side_on));
	corner = VERTEX.xy;
	VERTEX = centre + vec3(card_right * VERTEX.x * size_m + card_up * VERTEX.y * along_m, 0.0);
	NORMAL = vec3(0.0, 0.0, 1.0);
	// Born at the mouth, gone by the top (sooner in wind), thinner as it spreads.
	float born = smoothstep(0.0, 0.06, age);
	float gone = 1.0 - smoothstep(mix(0.35, 0.18, r), 1.0, age);
	float spread = mix(1.0, 0.45, age);
	// Cards near the camera plane fade, against their size.
	float near = smoothstep(size_m * 0.4, size_m * 1.6 + 0.3, -centre.z);
	alpha_v = opacity * COLOR.a * mix(0.4, 1.0, strength) * born * gone * spread * near;
	torn = 0.12 + 0.18 * age + 0.3 * r * age;
}

void fragment() {
	// Outside the round puff no noise can reach: skip the work there.
	float blob = 1.0 - length(corner);
	if (alpha_v < 0.003 || blob * 1.1 + 0.6 - torn <= 0.0) {
		discard;
	}
	// The pattern turns slowly on each card, so the smoke seems to roll;
	// its grain is in metres, about 0.4 m, finer in the third octave.
	float turn = seed * 6.283 + TIME * (seed - 0.5) * 0.5;
	vec2 p = mat2(vec2(cos(turn), sin(turn)), vec2(-sin(turn), cos(turn))) * corner;
	vec3 np = vec3(p * size_m * 2.4, TIME * 0.3 + age_v * 4.0) + seed * 37.0;
	float n = noise3(np) * 0.55 + noise3(np * 2.2 + 5.1) * 0.3 + noise3(np * 4.7 + 9.7) * 0.15;
	float density = smoothstep(0.02, 0.4, blob * 1.1 + (n - 0.5) * 1.2 - torn);
	// Soft where it meets what is behind it.
	float depth = texture(depth_tex, SCREEN_UV).r;
	vec4 behind = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	float meet = clamp((VERTEX.z - behind.z / behind.w) / soft_metres, 0.0, 1.0);
	// Rounded like a puff for the light: brighter on its sunny side.
	NORMAL = normalize(vec3((card_right * corner.x + card_up * corner.y) * 0.75, 1.0));
	// Thicker parts look a little darker; a cooking fire's smoke is warmer
	// at the mouth.
	vec3 tint = COLOR.rgb * mix(1.0, 0.82, density * 0.7);
	tint *= mix(vec3(1.06, 1.0, 0.93), vec3(1.0), clamp(smoothstep(0.0, 0.3, age_v) + 1.0 - strength_v, 0.0, 1.0));
	ALBEDO = tint;
	ROUGHNESS = 1.0;
	BACKLIGHT = tint * 0.45;
	ALPHA = clamp(density * alpha_v * meet, 0.0, 1.0);
}
