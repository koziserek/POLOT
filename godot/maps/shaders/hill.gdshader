shader_type spatial;
// The citadel's hill of white limestone, for meshes without UVs: the ring
// cliffs between the tiers and the keel, the blade of rock the upper city
// stands on. Both are half the rock as it lay and half the builders' work:
// low down natural rock in beds, weathered and jointed; above it faces the
// masons cut back to a plane along the beds, in benches as they quarried
// it; at the top coursed blocks laid on to level it up (the ring cliffs:
// `capped` m of each storey). Level tops get flagstones.
//
// Every line drawn here (bed joints, clefts, mortar) is averaged over the
// pixel it falls in (`grooves`), so it thins and pales with distance
// instead of breaking into dashes and crawling as the drone moves; the
// bumps that go with each line fade out before they get smaller than a
// pixel. The rock's grain and relief come from a photographed cliff,
// read with its mip level worked out from the face itself.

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
/// Streaks and broad patches of tone over the big faces, seen from afar
/// (0 none, 1 full).
uniform float weathering = 0.0;
/// Photographed rock, for its grain and bumps (Poly Haven, CC0).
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

// The noise at `uv`, blurred to what `px` (the pixel's size in the same
// units as uv) can show. (Read at a level worked out here rather than by
// the GPU: round the city the face coordinate jumps once, and the GPU would
// read the blurriest level along that seam.)
float nz(vec2 uv, float px) {
	return textureLod(noise_tex, uv, log2(max(px * 512.0, 1.0))).r;
}

// How much of a pixel `fw` wide (in periods) at `x` falls in grooves `g`
// wide (in periods) centred on the whole numbers: exactly the line's
// coverage close up, its average far off, never a dash.
float grooves(float x, float g, float fw) {
	fw = max(fw, 1e-4);
	float a = x + 0.5 * g - 0.5 * fw;
	float b = a + fw;
	float fa = floor(a) * g + min(fract(a), g);
	float fb = floor(b) * g + min(fract(b), g);
	return clamp((fb - fa) / fw, 0.0, 1.0);
}

// 1 while a feature `size` wide (same units as `fw`) spans a few pixels,
// going to 0 as it gets smaller than one: for its bumps and its tone.
float seen(float size, float fw) {
	return 1.0 - smoothstep(0.2, 0.6, fw / size);
}

void fragment() {
	vec3 n = normalize(wnormal);
	vec3 dpx = dFdx(wpos);
	vec3 dpy = dFdy(wpos);
	float dist = length(wpos - CAMERA_POSITION_WORLD);

	// The face's own frame: `t` along it (to the right looking at it), up
	// the face, and `u` the distance along it: round the city's centre for
	// the ring cliffs, straight for the keel.
	vec3 t = cross(vec3(0.0, 1.0, 0.0), n);
	t = dot(t, t) > 1e-6 ? normalize(t) : vec3(1.0, 0.0, 0.0);
	vec3 b = cross(n, t);
	vec2 radial = normalize(wpos.xz + 1e-4);
	vec2 nxz = normalize(n.xz + 1e-5);
	float facing = dot(nxz, radial);
	bool ring = abs(facing) > 0.9;
	float u = ring ? -sign(facing) * atan(wpos.z, wpos.x) * length(wpos.xz) : dot(wpos, t);
	bool keel = !ring && wpos.x > keel_from && abs(n.z) > 0.8;
	// Metres one pixel spans along the face and up it.
	float fu = abs(dot(dpx, t)) + abs(dot(dpy, t)) + 1e-5;
	float fy = abs(dpx.y) + abs(dpy.y) + 1e-5;
	float px = max(fu, fy);
	float hy = mod(wpos.y + 0.05, storey);

	// The photographed rock at two sizes, the second turned, so that its
	// repeats do not line up.
	vec2 tuv = vec2(u, -wpos.y) / detail_size;
	vec2 gx = vec2(dot(dpx, t), -dpx.y) / detail_size;
	vec2 gy = vec2(dot(dpy, t), -dpy.y) / detail_size;
	mat2 turn = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * 0.29;
	vec2 tuv2 = turn * tuv + 0.4;
	vec3 a1 = textureGrad(detail_albedo, tuv, gx, gy).rgb;
	vec3 a2 = textureGrad(detail_albedo, tuv2, turn * gx, turn * gy).rgb;
	mat2 turn3 = mat2(vec2(0.6, -0.8), vec2(0.8, 0.6)) * 0.08;
	vec3 a3 = textureGrad(detail_albedo, turn3 * tuv + 0.7, turn3 * gx, turn3 * gy).rgb;
	vec3 nm1 = unpack_normal(textureGrad(detail_normal, tuv, gx, gy));
	vec3 nm2 = unpack_normal(textureGrad(detail_normal, tuv2, turn * gx, turn * gy));
	float mean = dot(detail_mean, vec3(0.3, 0.6, 0.1));
	// Its light and dark only, about 1: the rock stays white.
	float g1 = clamp(dot(a1, vec3(0.3, 0.6, 0.1)) / mean, 0.45, 1.6);
	float g2 = clamp(dot(a2, vec3(0.3, 0.6, 0.1)) / mean, 0.45, 1.6);
	float g3 = clamp(dot(a3, vec3(0.3, 0.6, 0.1)) / mean, 0.45, 1.6);

	float crags = nz(vec2(u / 31.0, wpos.y / 47.0) + 0.3, px / 31.0);
	float n_big = nz(wpos.xz / 190.0 + wpos.y / 130.0, px / 130.0);

	// ---- Natural rock ----
	// Beds dipping a little as on the mountain, some 9 m thick and each of
	// thinner ones some 2 m, uneven.
	float yb = wpos.y + 0.035 * wpos.x - 0.02 * wpos.z + 1.6 * nz(vec2(u / 90.0, wpos.y / 400.0), px / 90.0);
	float fyb = fy + 0.04 * fu;
	float qb = yb / 9.0 + 0.8 * nz(vec2(0.61, yb / 243.0), fyb / 243.0);
	float qs = yb / 2.2 + 0.8 * nz(vec2(0.13, yb / 59.4), fyb / 59.4);
	float fqb = fyb / 9.0;
	float fqs = fyb / 2.2;
	float big = floor(qb);
	float sb = fract(qb);
	float ss = fract(qs);
	// Bed joints: weathered open in places (25 to 45 cm), shut in others,
	// with the shade of the bed above under them; the thin beds' joints
	// barely open.
	float open = nz(vec2(u / 23.0, big * 0.137), fu / 23.0);
	float jb = grooves(qb, (0.025 + 0.025 * open) , fqb) * smoothstep(0.2, 0.5, open);
	float shade_b = grooves(qb + 0.05, 0.1, fqb);
	float js = grooves(qs, 0.04, fqs) * smoothstep(0.35, 0.65, nz(vec2(u / 9.0, floor(qs) * 0.31), fu / 9.0));
	// Master joints, some 26 m apart: nearly straight, each stepping aside
	// a little at a bed joint and not every one through every bed; opened
	// into clefts a metre or so wide, the rock rounded off into them.
	float jw = 26.0;
	float cj = u / jw + 0.12 * nz(vec2(wpos.y / 300.0, u / 700.0), px / 300.0);
	cj += 0.015 * (hash(vec2(floor(cj + 0.5), big)) - 0.5);
	float jcol = floor(cj + 0.5);
	float present = step(0.3, hash(vec2(jcol, 5.0))) * step(0.2, hash(vec2(jcol, big + 3.0)));
	float wj = (0.3 + 0.5 * hash(vec2(jcol, 1.7))) / jw;
	float fj = fu / jw;
	float cleft = grooves(cj, wj, fj) * present;
	float halo = grooves(cj, wj * 6.0, fj) * present;
	float dj = (fract(cj + 0.5) - 0.5) * jw;   // m from the joint, signed

	float big_tone = hash(vec2(big, 11.0));
	float tone = hash(vec2(floor(qs), 7.0));
	vec3 raw = raw_stone * mix(0.84, 1.14, big_tone);
	raw *= 1.0 + 0.08 * (tone - 0.5) * seen(2.2, fyb);
	raw *= 0.88 + 0.24 * crags;
	raw *= mix(1.0, g1, 0.4) * mix(1.0, g2, 0.4) * mix(1.0, g3, 0.45);
	raw *= 1.0 - 0.3 * jb - 0.1 * shade_b - 0.12 * js;
	raw *= 1.0 - 0.35 * cleft - 0.1 * halo;
	// Rain: grey streaks down the face, more under the clefts.
	float streak = nz(vec2(u / 2.5, wpos.y / 55.0), max(fu / 2.5, fy / 55.0)) * 0.6 + nz(vec2(u / 11.0, wpos.y / 140.0) + 0.5, px / 11.0) * 0.4;
	raw *= 1.0 - 0.22 * smoothstep(0.5, 0.8, streak + 0.25 * halo);
	// Lichen and damp low down.
	float lichen = smoothstep(0.45, 0.85, nz(vec2(u, wpos.y) / 9.0 + 0.21, px / 9.0));
	raw = mix(raw, raw * vec3(0.82, 0.85, 0.76), lichen * 0.5 * (1.0 - smoothstep(20.0, 120.0, wpos.y)));
	// Its relief: the photographed rock's bumps; each bed's top edge
	// rounded up to the light, its foot turned down into the joint; the
	// rock either side of a cleft turned into it.
	vec2 rb = nm1.xy * 0.9 + nm2.xy * 0.7;
	float edge_b = (smoothstep(0.93, 1.0, sb) - (1.0 - smoothstep(0.0, 0.05, sb))) * seen(0.45, fyb);
	float edge_s = (smoothstep(0.9, 1.0, ss) - (1.0 - smoothstep(0.0, 0.08, ss))) * seen(0.2, fyb) * 0.5;
	float side = -sign(dj) * (1.0 - smoothstep(0.3 * wj * jw, 2.0 * wj * jw, abs(dj))) * present * seen(wj * jw, fu);
	vec3 raw_bump = vec3(rb + vec2(0.7 * side, 0.6 * edge_b + 0.4 * edge_s), 1.0);
	float raw_ao = 1.0 - 0.4 * jb - 0.2 * js - 0.5 * cleft - 0.25 * halo;

	// ---- Dressed: the rock cut back to a plane in big quarried blocks,
	// tooled; paler and smoother than the weathered rock. ----
	float dy = wpos.y / 2.2;
	float drow = floor(dy);
	float dw = 2.6 + 1.4 * hash(vec2(drow, 9.0));
	float dbx = u / dw + hash(vec2(drow, 4.0));
	float djoint = max(grooves(dy, 0.02 / 2.2, fy / 2.2), grooves(dbx, 0.02 / dw, fu / dw));
	vec3 dressed = stone * (0.93 + 0.07 * (hash(vec2(floor(dbx), drow)) - 0.5) * seen(2.2, fy) * 2.0) * (0.93 + 0.12 * crags);
	dressed *= mix(1.0, g1, 0.22) * mix(1.0, g2, 0.25) * mix(1.0, g3, 0.25);
	dressed *= 1.0 - 0.35 * djoint;
	dressed *= 1.0 - 0.14 * smoothstep(0.5, 0.85, streak);
	float de = (smoothstep(0.96, 1.0, fract(dy)) - (1.0 - smoothstep(0.0, 0.04, fract(dy)))) * seen(0.1, fy);
	vec3 dressed_bump = vec3(nm1.xy * 0.25 + nm2.xy * 0.2 + vec2(0.0, 0.3 * de), 1.0);
	float dressed_ao = 1.0 - 0.4 * djoint;

	// ---- Masonry: courses of blocks. ----
	float by = wpos.y / block.y;
	float row = floor(by);
	// (Each course's blocks a different length, so the joints do not
	// line up into a grid.)
	float bw = block.x * (0.75 + 0.8 * hash(vec2(row, 6.0)));
	float bx = u / bw + hash(vec2(row, 2.0));
	float mortar = max(grooves(by, 0.022 / block.y, fy / block.y), grooves(bx, 0.022 / bw, fu / bw));
	float bseen = seen(block.y, fy) * seen(bw, fu);
	vec3 built = stone * (0.92 + 0.14 * (hash(vec2(floor(bx), row)) - 0.5) * bseen * 1.4);
	built *= mix(1.0, g1, 0.18) * mix(1.0, g2, 0.2) * mix(1.0, g3, 0.2);
	built *= 1.0 - 0.28 * mortar;
	built *= 1.0 - 0.1 * smoothstep(0.55, 0.85, streak);
	// Each block's arrises worn round.
	float fbx = fract(bx);
	float fby = fract(by);
	vec2 arris = vec2(smoothstep(0.92, 1.0, fbx) - (1.0 - smoothstep(0.0, 0.08, fbx)), smoothstep(0.88, 1.0, fby) - (1.0 - smoothstep(0.0, 0.12, fby))) * bseen;
	vec3 built_bump = vec3(nm1.xy * 0.15 + 0.35 * arris, 1.0);
	float built_ao = 1.0 - 0.35 * mortar;

	// ---- Which is where ----
	float bare;   // natural rock
	float cut;    // dressed (of what is not natural)
	if (keel) {
		// The masons cut the keel down in benches: along each stretch of
		// some 52 m the natural rock ends at a bed joint, a bed or two
		// higher or lower than the next stretch. The masonry starts on a
		// course, stepping every few blocks.
		float sx = u / 52.0 + 0.5;
		float st = floor(sx);
		float nb = fract(sx) < 0.5 ? st - 1.0 : st + 1.0;
		float lq0 = floor((natural_to + 40.0 * (textureLod(noise_tex, vec2(st * 0.073, 0.71), 0.0).r - 0.5) + 10.0 * (hash(vec2(st, 8.0)) - 0.5)) / 9.0);
		float lq1 = floor((natural_to + 40.0 * (textureLod(noise_tex, vec2(nb * 0.073, 0.71), 0.0).r - 0.5) + 10.0 * (hash(vec2(nb, 8.0)) - 0.5)) / 9.0);
		float to_edge = min(fract(sx), 1.0 - fract(sx)) * 52.0;
		bare = mix(1.0 - smoothstep(lq0 - fqb, lq0 + fqb, qb), 1.0 - smoothstep(lq1 - fqb, lq1 + fqb, qb), 0.5 * (1.0 - smoothstep(0.0, fu, to_edge)));
		// Where a street runs along its foot the masons cut it back plumb
		// for a few metres.
		float plumb = 4.0 + 3.0 * nz(vec2(u / 60.0, 0.9), fu / 60.0);
		bare *= smoothstep(plumb - fy, plumb + fy, hy);
		float uc = floor(u / (block.x * 3.0));
		float w2 = built_from + 22.0 * (textureLod(noise_tex, vec2(uc * block.x * 3.0 / 130.0, 0.37), 0.0).r - 0.5);
		float line2 = floor(w2 / block.y) * block.y;
		cut = 1.0 - smoothstep(line2 - fy, line2 + fy, wpos.y);
		// Damp and grime at the foot of each storey, where a street runs.
		float damp = 1.0 - smoothstep(0.0, 3.0, hy);
		raw *= 1.0 - 0.25 * damp;
		dressed *= 1.0 - 0.15 * damp;
	} else {
		// Ring cliffs (and the rest): rock showing through the dressed
		// face in patches, masonry capping each storey; it starts on a
		// course, stepping every few blocks.
		float show = smoothstep(0.47, 0.58, crags * 0.6 + n_big * 0.4 + (rock - 0.5));
		float uc = floor(u / (block.x * 3.0)) * block.x * 3.0;
		float reach = capped * (0.35 + 1.3 * textureLod(noise_tex, vec2(uc / 85.0, floor(wpos.y / storey) * 0.37), 0.0).r);
		float line = floor((storey - reach) / block.y) * block.y;
		float below = 1.0 - smoothstep(line - fy, line + fy, hy);
		bare = ring ? show * below * step(0.001, rock) : 0.0;
		cut = ring ? below : 1.0;
	}
	vec3 col = mix(built, dressed, cut);
	col = mix(col, raw, bare);
	vec3 bump = mix(built_bump, dressed_bump, cut);
	bump = mix(bump, raw_bump, bare);
	float ao = mix(mix(built_ao, dressed_ao, cut), raw_ao, bare);
	// Rain marks every face faintly.
	col *= 0.92 + 0.12 * nz(vec2(u / 6.0, wpos.y / 110.0), fu / 6.0);
	// Weathering seen from afar, where the blocks are too fine to see and a
	// big face would be one flat pale slab: streaks run down it (narrow
	// across, long downwards) and its tone shifts in broad patches.
	if (weathering > 0.0) {
		float streak = textureLod(noise_tex, vec2(u / 11.0, wpos.y / 420.0), 0.0).r;
		float patch = textureLod(noise_tex, vec2(u / 190.0 + 0.3, wpos.y / 140.0), 0.0).r;
		col *= mix(1.0, (0.74 + 0.36 * streak) * (0.86 + 0.24 * patch), weathering);
	}
	// Far off the photographed bumps are a texel wide: let them go flat.
	bump.xy *= 1.0 - smoothstep(500.0, 900.0, dist);
	bump = normalize(bump);

	if (n.y > 0.6) {
		// Flagstones on level tops.
		vec2 g = wpos.xz / slab;
		float prow = floor(g.y);
		g.x += 0.5 * mod(prow, 2.0) + hash(vec2(prow, 1.0)) * 0.3;
		vec2 fg = (abs(dpx.xz) + abs(dpy.xz)) / slab;
		float sseen = seen(1.0, max(fg.x, fg.y));
		float joint = max(grooves(g.x, 0.03, fg.x), grooves(g.y, 0.03, fg.y));
		col = top * (0.90 + 0.14 * mix(0.5, hash(floor(g)), sseen));
		col *= 1.0 - 0.3 * joint;
		col *= 0.84 + 0.3 * nz(wpos.xz / 23.0, px / 23.0);
		col = mix(col, top * vec3(0.78, 0.82, 0.70), smoothstep(0.55, 0.8, n_big) * 0.4);
		bump = vec3(0.0, 0.0, 1.0);
		ao = 1.0 - 0.3 * joint;
	}
	ALBEDO = col * cloud_light(wpos);
	ROUGHNESS = mix(0.82, 0.95, bare);
	SPECULAR = 0.25;
	AO = ao;
	AO_LIGHT_AFFECT = 0.3;
	vec3 wn = normalize(t * bump.x + b * bump.y + n * bump.z);
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
}
