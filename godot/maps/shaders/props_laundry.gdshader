shader_type spatial;
render_mode cull_disabled;
// Washing and drying cloth (maps/props/laundry.gd): shirts, shifts, hose,
// sheets and cloths pegged on lines across the lanes, and sheets and dyed
// lengths hung from poles out of upper windows. All of them are one
// MultiMesh of one small grid, x from -0.5 to 0.5 across, y from 0 (the
// pegged top edge) down to -1 (the free hem). The cut of each garment is
// drawn in here, so one mesh does for all of them.
//
// Instance transform: origin at the middle of the top edge, X along the
// line (or pole), Y up, Z the cloth's face, all of length 1.
// Instance colour: rgb the cloth's colour; a = (cut * 4 + pattern + 0.5) / 32.
//   cut 0 cloth or sheet, 1 shirt, 2 shift, 3 hose, 4 dyed length.
//   pattern 0 plain, 1 striped, 2 patched.
// Instance custom: x width, y length (m); z how much the line swings it
// (4u(1-u) at a point u along a rope, small on a pole); w the line's phase.

#include "props_laundry_wind.gdshaderinc"
#include "clouds.gdshaderinc"

varying vec2 cloth_uv;
varying flat vec2 size;
varying flat float cut;
varying flat float pattern;
varying flat float seed;
varying float crease;
varying vec3 wpos;

void vertex() {
	cloth_uv = vec2(VERTEX.x + 0.5, -VERTEX.y);
	vec3 origin = MODEL_MATRIX[3].xyz;
	seed = laundry_hash(origin);
	float code = floor(COLOR.a * 32.0);
	cut = floor(code / 4.0);
	pattern = code - cut * 4.0;
	size = INSTANCE_CUSTOM.xy;
	vec3 along = MODEL_MATRIX[0].xyz;
	vec3 perp = MODEL_MATRIX[2].xyz;
	float speed = length(wind);
	// Wind through the cloth lifts it about its pegged top edge; wind along
	// the line swings it sideways in its own plane.
	float push = dot(wind, perp);
	float par = dot(wind, along);
	float s = cloth_uv.y;
	float x = VERTEX.x;
	float d = s * size.y;
	float own = seed * 6.2832;
	// Heavy wet linen hardly moves in a breeze and stands out in a gale.
	float lift = 1.55 * push * abs(push) / (push * push + 75.0);
	// Long lengths are heavier and flap slower.
	float slow = inversesqrt(max(size.y, 0.4));
	float rate = (1.2 + 0.42 * speed) * slow;
	float flap = (0.03 + 0.03 * speed) * sin(TIME * rate + own - s * 2.5 + x * 1.5);
	float angle = (lift + flap) * (0.55 + 0.45 * s);
	vec3 p = vec3(0.0, -d * cos(angle), d * sin(angle));
	// Ripples running down and across, quick and sharp in a gale.
	float wave = TIME * (2.6 + 0.8 * speed) * slow + own * 1.3 - s * 6.0 * min(size.y, 1.5) + x * 4.0;
	float ripple = s * s * min(size.y, 1.2) * (0.015 + 0.012 * speed);
	p.z += ripple * sin(wave);
	p.y += ripple * 0.4 * cos(wave);
	// Swing in its own plane.
	float sway = 0.5 * par * abs(par) / (par * par + 90.0) + (0.01 + 0.006 * speed) * sin(TIME * 0.8 * slow + own);
	p.x = x * size.x + d * sway;
	// A hem curls a little inward at the corners as it flaps.
	p.z += s * x * x * 0.08 * size.x * sin(TIME * rate * 1.3 + own);
	// The whole line swings together.
	p.z += laundry_line_swing(INSTANCE_CUSTOM.z, INSTANCE_CUSTOM.w, perp);
	VERTEX = p;
	NORMAL = normalize(vec3(-sway * 0.5, sin(angle), cos(angle)));
	crease = 0.5 + 0.5 * sin(wave);
	if (laundry_hash(vec3(INSTANCE_CUSTOM.w, 0.0, 1.0)) > keep) {
		VERTEX = vec3(0.0);
	}
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

/// False where the cut leaves no cloth. u across (0..1), v down (0..1).
bool cloth_here(float u, float v) {
	float x = abs(u - 0.5);
	if (cut < 0.5) {
		return true;
	} else if (cut < 1.5) {
		// Shirt pegged by the shoulders: body, neck, sleeves out to the sides
		// whose undersides slope up to the cuffs.
		if (x < 0.07 && v < 0.05) return false;
		if (x > 0.29 && v > 0.40 - (x - 0.29) * 0.9) return false;
		return v < 0.97 + 0.03 * cos(x * 6.0);
	} else if (cut < 2.5) {
		// Shift: a long smock widening to the hem, short sleeves.
		float body = 0.30 + 0.19 * v;
		if (x < 0.06 && v < 0.04) return false;
		if (x > body && v > 0.20 - (x - 0.30) * 0.6) return false;
		return true;
	} else if (cut < 3.5) {
		// Hose pegged by the waistband: two legs, tapering to the feet.
		if (x < 0.045 + 0.02 * v && v > 0.22) return false;
		return x < 0.5 - 0.13 * v;
	}
	// A dyed length: frayed at the hem.
	return v < 0.985 + 0.015 * sin(u * 70.0);
}

float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = laundry_hash(vec3(i, 1.0));
	float b = laundry_hash(vec3(i + vec2(1.0, 0.0), 1.0));
	float c = laundry_hash(vec3(i + vec2(0.0, 1.0), 1.0));
	float e = laundry_hash(vec3(i + vec2(1.0, 1.0), 1.0));
	return mix(mix(a, b, f.x), mix(c, e, f.x), f.y);
}

void fragment() {
	float u = cloth_uv.x;
	float v = cloth_uv.y;
	if (!cloth_here(u, v)) {
		discard;
	}
	vec3 col = COLOR.rgb;
	float bright = dot(col, vec3(0.3, 0.5, 0.2));
	// Second colour: a dark thread on pale cloth, a pale one on dark.
	vec3 other = bright > 0.25 ? col * vec3(0.30, 0.36, 0.55) : mix(col, vec3(0.62, 0.60, 0.54), 0.75);
	vec2 m = vec2(u * size.x, v * size.y);
	if (pattern > 1.5) {
		// A patch of other cloth sewn on, and its seam.
		vec2 at = vec2(0.25 + 0.5 * seed, 0.35 + 0.4 * fract(seed * 7.3));
		vec2 half_size = vec2(0.09, 0.07) / max(size, vec2(0.2));
		vec2 q = abs(vec2(u, v) - at);
		if (q.x < half_size.x && q.y < half_size.y) {
			col = mix(col, bright > 0.25 ? col * 0.72 : col * 1.4 + 0.04, 0.9);
			if (max(q.x / half_size.x, q.y / half_size.y) > 0.88) col *= 0.6;
		}
	} else if (pattern > 0.5) {
		if (cut < 0.5 || cut > 3.5) {
			// Sheets and lengths: bands woven near the edges.
			float e = min(v, 1.0 - v) * size.y;
			float band = step(0.06, e) * step(e, 0.10) + step(0.14, e) * step(e, 0.16);
			col = mix(col, other, band);
		} else {
			// Garments: narrow stripes down the cloth.
			col = mix(col, other, step(0.55, fract(m.x * 14.0)));
		}
	}
	// Uneven dye, stains, and folds that catch the light.
	col *= 0.86 + 0.22 * noise2(m * 4.0 + seed * 17.0);
	col *= 0.88 + 0.12 * crease;
	ALBEDO = col * cloud_light(wpos);
	ROUGHNESS = 0.95;
	SPECULAR = 0.2;
	// Light shines through thin linen.
	BACKLIGHT = col * 0.45;
}
