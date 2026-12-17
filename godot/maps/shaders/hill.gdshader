shader_type spatial;
// The citadel's hill of white limestone, for meshes without UVs: the ring
// cliffs between the tiers and the keel, the blade of rock the upper city
// stands on. Both are half the rock as it lay and half the builders' work:
// low down natural rock in beds, weathered and jointed; above it faces the
// masons cut back to a plane along the beds, in benches as they quarried
// it; at the top coursed blocks laid on to level it up (the ring cliffs:
// `capped` m of each storey). Level tops get flagstones, as stone.gdshader
// draws them.

uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap_anisotropic;
/// The masonry and the dressed faces.
uniform vec3 stone : source_color = vec3(0.84, 0.83, 0.80);
/// The natural rock, weathered.
uniform vec3 raw_stone : source_color = vec3(0.70, 0.69, 0.66);
uniform vec3 top : source_color = vec3(0.62, 0.60, 0.55);
/// Width and height of a block, m.
uniform vec2 block = vec2(1.04, 0.52);
/// Size of a paving slab on level tops, m.
uniform float slab = 0.6;
/// How much of the ring cliffs is natural rock showing through, 0..1.
uniform float rock = 0.7;
/// Height of one storey of the city, m.
uniform float storey = 35.56;
/// On the ring cliffs: about this many metres of masonry at the top of each
/// storey, where builders levelled the rock up to carry the wall.
uniform float capped = 3.0;
/// On the keel: natural rock up to about this height, dressed faces above,
/// masonry above `built_from`. Both lines wander along the keel.
uniform float natural_to = 135.0;
uniform float built_from = 182.0;
/// The keel runs along +x from the hill: faces with x above this are its.
uniform float keel_from = 40.0;
/// Photographed rock, for its bumps and grain close up (Poly Haven, CC0).
uniform sampler2D detail_albedo : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D detail_normal : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
/// Its mean colour.
uniform vec3 detail_mean = vec3(0.236, 0.148, 0.086);
/// Width of rock one repeat of the picture covers, m.
uniform float detail_size = 5.0;

#include "surface.gdshaderinc"
#include "clouds.gdshaderinc"

varying vec3 wpos;
varying vec3 wnormal;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnormal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

// Height measured along the beds, which dip a little as on the mountain.
float bedding(vec3 p, float u) {
	return p.y + 0.035 * p.x - 0.02 * p.z + 1.2 * texture(noise_tex, vec2(u / 90.0, p.y / 400.0)).r;
}

// The beds at `yb`, `thick` m thick on average and uneven: which bed (an
// integer) and where in it (0 at its foot, 1 at its top).
vec2 bed_at(float yb, float thick, float seed) {
	float q = yb / thick + 0.8 * texture(noise_tex, vec2(seed, yb / (thick * 27.0))).r;
	return vec2(floor(q), fract(q));
}

void fragment() {
	vec3 n = normalize(wnormal);
	float dist = length(wpos - CAMERA_POSITION_WORLD);
	float detail = 1.0 - smoothstep(60.0, 260.0, dist);
	float n_big = texture(noise_tex, wpos.xz / 190.0 + wpos.y / 130.0).r;
	vec3 col;
	vec3 bump = vec3(0.0, 0.0, 1.0);
	vec2 tuv = vec2(0.0);
	float rough = 0.9;
	if (n.y > 0.6) {
		// Flagstones.
		vec2 g = wpos.xz / slab;
		float row = floor(g.y);
		g.x += 0.5 * mod(row, 2.0) + hash(vec2(row, 1.0)) * 0.3;
		float shade = hash(floor(g));
		vec2 f = fract(g);
		vec2 span = fwidth(wpos.xz / slab);
		detail *= 1.0 - smoothstep(0.25, 0.8, max(span.x, span.y));
		float edge = min(min(f.x, 1.0 - f.x), min(f.y, 1.0 - f.y)) * slab;
		col = top * (0.90 + 0.14 * mix(0.5, shade, detail));
		col *= 1.0 - 0.22 * detail * (1.0 - smoothstep(0.0, 0.02, edge));
		col *= 0.84 + 0.3 * texture(noise_tex, wpos.xz / 23.0).r;
		col = mix(col, top * vec3(0.78, 0.82, 0.70), smoothstep(0.55, 0.8, n_big) * 0.4);
	} else {
		// Along the face: round the city's centre for the ring cliffs,
		// straight for the keel.
		vec2 radial = normalize(wpos.xz + 1e-4);
		vec2 nxz = normalize(n.xz + 1e-5);
		bool ring = abs(dot(nxz, radial)) > 0.9;
		float u = ring ? atan(wpos.z, wpos.x) * length(wpos.xz) : dot(wpos.xz, vec2(-nxz.y, nxz.x));
		bool keel = !ring && wpos.x > keel_from && abs(n.z) > 0.8;
		float hy = mod(wpos.y + 0.05, storey);
		// Metres a pixel spans here: what is finer than a few pixels fades
		// to its average rather than shimmer.
		float px = max(max(fwidth(u), fwidth(wpos.y)), 1e-4);
		float see_small = 1.0 - smoothstep(0.02, 0.06, px);  // beds of ~2 m
		float see_big = 1.0 - smoothstep(0.6, 2.5, px);      // beds of ~9 m, joints

		// Masonry: courses of blocks.
		float row = floor(wpos.y / block.y);
		float bx = u / block.x + 0.5 * mod(row, 2.0) + hash(vec2(row, 2.0)) * 0.4;
		float shade = hash(vec2(floor(bx), row));
		float mdetail = detail * (1.0 - smoothstep(0.25, 0.8, max(fwidth(u / block.x), fwidth(wpos.y / block.y))));
		vec2 f = vec2(fract(bx), fract(wpos.y / block.y));
		float edge = min(min(f.x, 1.0 - f.x) * block.x, min(f.y, 1.0 - f.y) * block.y);
		vec3 built = stone * (0.90 + 0.14 * mix(0.5, shade, mdetail));
		built *= 1.0 - 0.2 * mdetail * (1.0 - smoothstep(0.0, 0.018, edge));

		// Natural rock: thick beds (some 9 m) of differing tone, each made
		// of thinner ones (some 2 m) whose joints are recessed: the top edge
		// of each catches the light, its foot is in shade. Master joints
		// split it top to bottom every few tens of metres.
		float yb = bedding(wpos, u);
		vec2 big = bed_at(yb, 9.0, 0.61);
		vec2 bed = bed_at(yb, 2.2, 0.13);
		float big_tone = hash(vec2(big.x, 11.0));
		float tone = hash(vec2(bed.x, 7.0));
		vec3 raw = raw_stone * mix(0.8, 1.12, big_tone) * mix(1.0, 0.92 + 0.16 * tone, see_small);
		float crags = texture(noise_tex, vec2(u / 31.0, wpos.y / 47.0) + 0.3).r;
		raw *= 0.85 + 0.3 * crags;
		// Under each thick bed the one below is set back: a band of shade
		// under the overhang, fading down over a metre or so; the bed's top
		// edge catches the light. The thin beds the same, faintly.
		float under = 1.0 - smoothstep(0.0, 0.13, big.y);
		raw *= 1.0 - 0.28 * under * mix(0.5, 1.0, see_big) + 0.07 * smoothstep(0.9, 1.0, big.y) * see_big;
		float lip = (1.0 - smoothstep(0.0, 0.12, bed.y)) * see_small;
		raw *= 1.0 - 0.08 * lip;
		// Master joints: wide apart, a little crooked, opened into soft dark
		// clefts a metre or two wide.
		float ju = u / 26.0 + 0.1 * texture(noise_tex, vec2(wpos.y / 90.0, u / 300.0)).r;
		float jd = min(fract(ju), 1.0 - fract(ju)) * 26.0;
		float master = (1.0 - smoothstep(0.2, 1.4 + px, jd)) * step(0.3, hash(vec2(floor(ju + 0.5), 5.0)));
		raw *= 1.0 - 0.3 * master;
		// Weathering: grey streaks where rain runs down from the joints and
		// beds, lichen and damp lower down.
		float streak = texture(noise_tex, vec2(u / 3.5, wpos.y / 45.0)).r * 0.6 + texture(noise_tex, vec2(u / 11.0, wpos.y / 120.0) + 0.5).r * 0.4;
		raw *= 1.0 - 0.3 * smoothstep(0.45, 0.8, streak) - 0.15 * master;
		float lichen = smoothstep(0.45, 0.85, texture(noise_tex, vec2(u, wpos.y) / 9.0 + 0.21).r);
		raw = mix(raw, raw * vec3(0.80, 0.84, 0.74), lichen * 0.5 * (1.0 - smoothstep(20.0, 120.0, wpos.y)));
		// Photographed rock for the grain, its colour only as light and dark.
		tuv = vec2(u, -wpos.y) / detail_size;
		// (Two scales, the second turned, so that its repeats do not show;
		// only close up, where single stones can be seen.)
		vec2 tuv2 = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * tuv * 0.37 + 0.4;
		vec3 pic = mix(texture(detail_albedo, tuv).rgb, texture(detail_albedo, tuv2).rgb, 0.5);
		float grain = dot(pic, vec3(0.3, 0.6, 0.1)) / dot(detail_mean, vec3(0.3, 0.6, 0.1));
		raw *= mix(1.0, clamp(grain, 0.75, 1.25), 0.5 * (1.0 - smoothstep(20.0, 60.0, dist)));

		// Dressed: the rock cut back to a plane, in big blocks as it was
		// quarried out, tooled; a little paler than the weathered rock.
		float dy = wpos.y / 2.2;
		float drow = floor(dy);
		float dbx = u / (2.6 + 1.4 * hash(vec2(drow, 9.0))) + hash(vec2(drow, 4.0));
		vec2 df = vec2(fract(dbx), fract(dy));
		float dedge = min(min(df.x, 1.0 - df.x) * 2.6, min(df.y, 1.0 - df.y) * 2.2);
		vec3 dressed = stone * (0.88 + 0.1 * mix(0.5, hash(vec2(floor(dbx), drow)), see_small)) * (0.92 + 0.12 * crags);
		dressed *= 1.0 - 0.14 * detail * (1.0 - smoothstep(0.0, 0.03 + px, dedge));
		dressed *= 1.0 - 0.05 * detail * smoothstep(0.4, 0.9, texture(noise_tex, vec2(u * 2.0 + wpos.y * 1.3, wpos.y * 0.2)).r);
		dressed *= mix(1.0, clamp(grain, 0.8, 1.2), 0.3 * (1.0 - smoothstep(30.0, 120.0, dist)));
		dressed *= 1.0 - 0.12 * smoothstep(0.5, 0.85, streak);

		float bare;   // natural rock
		float cut;    // dressed (of what is not natural)
		if (keel) {
			// The masons cut the keel down in benches: along each stretch
			// between master joints the natural rock ends at a bed joint, a
			// bed or two higher or lower than the next stretch. The masonry
			// starts on a course.
			float stretch = floor(u / 52.0 + 0.5);
			float w1 = natural_to + 40.0 * (texture(noise_tex, vec2(stretch * 0.073, 0.71)).r - 0.5) + 10.0 * (hash(vec2(stretch, 8.0)) - 0.5);
			float line1 = (floor(w1 / 9.0) + 0.0) * 9.0;
			float w2 = built_from + 22.0 * (texture(noise_tex, vec2(u / 130.0, 0.37)).r - 0.5);
			float line2 = floor(w2 / block.y) * block.y;
			bare = 1.0 - step(line1, yb);
			// Where a street runs along its foot the masons cut it back
			// plumb for a few metres.
			bare *= step(4.0 + 3.0 * texture(noise_tex, vec2(u / 60.0, 0.9)).r, hy);
			cut = 1.0 - step(line2, wpos.y);
			// Damp and grime at the foot of each storey, where a street runs.
			float damp = 1.0 - smoothstep(0.0, 3.0, hy);
			raw *= 1.0 - 0.25 * damp;
			dressed *= 1.0 - 0.15 * damp;
		} else {
			// Ring cliffs (and the rest): rock showing through the dressed
			// face in patches, masonry capping each storey.
			float show = smoothstep(0.45, 0.6, crags * 0.6 + n_big * 0.4 + (rock - 0.5));
			float reach = capped * (0.35 + 1.3 * texture(noise_tex, vec2(u / 85.0, floor(wpos.y / storey) * 0.37)).r);
			float line = floor((storey - reach) / block.y) * block.y;
			float below = 1.0 - smoothstep(line - 0.15, line, hy);
			bare = ring ? show * below * step(0.001, rock) : 0.0;
			cut = ring ? below : 1.0;
		}
		col = mix(built, dressed, cut);
		col = mix(col, raw, bare);
		// Rain streaks down every face.
		float rain = texture(noise_tex, vec2(u / 6.0, wpos.y / 110.0)).r;
		col *= 0.86 + 0.24 * rain;

		// The relief of the natural rock: beds stand out, joints cut in, and
		// the photographed rock's bumps close up.
		if (bare > 0.0 && dist < 600.0) {
			// (The picture's bumps only close up: further off its cracks
			// would show as a pattern repeating every few metres.)
			vec3 pb = mix(unpack_normal(texture(detail_normal, tuv)), unpack_normal(texture(detail_normal, tuv2)), 0.5);
			pb = normalize(vec3(pb.xy * 1.2 * (1.0 - smoothstep(25.0, 90.0, dist)), pb.z));
			// The foot of each bed tilts down into the joint under it, its top
			// edge up; across a master joint the face turns in.
			float down = (1.0 - smoothstep(0.0, 0.14, bed.y)) * see_small - 0.4 * smoothstep(0.9, 1.0, bed.y) * see_small;
			down += 0.8 * under * see_big;
			float side = sign(fract(ju) - 0.5) * master * see_big;
			pb = normalize(pb + vec3(0.6 * side, -0.9 * down, 0.0));
			bump = normalize(mix(vec3(0.0, 0.0, 1.0), pb, bare * (1.0 - smoothstep(400.0, 600.0, dist))));
			rough = 0.95;
		} else if (cut > 0.5 && dist < 200.0) {
			vec3 pb = unpack_normal(texture(detail_normal, tuv * 1.7));
			bump = normalize(vec3(pb.xy * 0.35 * (1.0 - smoothstep(20.0, 70.0, dist)), 1.0));
		}
	}
	ALBEDO = col * cloud_light(wpos);
	ROUGHNESS = rough;
	SPECULAR = 0.25;
	if (bump.z < 0.9999) {
		NORMAL = bend(VERTEX, NORMAL, tuv, bump);
	}
}
