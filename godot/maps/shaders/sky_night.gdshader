shader_type sky;
// A clear night under a full moon (maps/citadel_v2_night.gd): deep blue
// overhead, a little lighter and greyer low down, the moon's disc with a
// halo round it, stars, a faint band of the Milky Way, and a few thin clouds
// lit by the moon. Static (no TIME), so the reflection map built from it is
// only computed once, as with the day sky (sky.gdshader).

uniform sampler2D cloud_noise : repeat_enable, filter_linear_mipmap;
uniform vec3 zenith : source_color = vec3(0.004, 0.007, 0.018);
uniform vec3 horizon : source_color = vec3(0.035, 0.05, 0.09);
uniform vec3 ground : source_color = vec3(0.010, 0.011, 0.013);
/// The moon's disc: its radius (radians; the real moon's is 0.0045, drawn
/// larger so that it reads at the size it seems to the eye) and brightness.
uniform float moon_radius = 0.011;
uniform float moon_bright = 9.0;
/// The halo of light round it in the air.
uniform vec3 halo : source_color = vec3(0.10, 0.12, 0.17);
/// How many stars show, and how bright.
uniform float stars = 0.8;
uniform float cloud_cover = 0.72;
/// The haze low down: the same air as the fog over the land
/// (citadel_v2_night.gd sets its colour as the fog's), thick at the
/// horizon well up into the sky, so that far ground and sky meet in it.
uniform vec3 haze_col : source_color = vec3(0.06, 0.08, 0.13);
uniform float haze_top = 0.5;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

vec3 hash33(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.xxy + p.yxx) * p.zyx);
}

/// Stars in cells of a grid round the sky: at most one in each, at a
/// random place, of random brightness and colour. A star is drawn no
/// smaller than `size` (radians) so that it does not flicker away between
/// pixels; the fainter ones are the smaller.
vec3 star_layer(vec3 dir, float cells, float chance, float size, float bright) {
	vec3 p = dir * cells;
	vec3 cell = floor(p);
	vec3 col = vec3(0.0);
	for (int k = 0; k < 8; k++) {
		vec3 c = cell + vec3(float(k & 1), float((k >> 1) & 1), float((k >> 2) & 1)) - 0.5;
		c = floor(c + 0.5);
		if (hash13(c) > chance) {
			continue;
		}
		vec3 at = normalize((c + hash33(c)) / cells);
		float d = acos(clamp(dot(dir, at), -1.0, 1.0));
		float b = hash13(c + 17.0);
		float s = size * (0.6 + 0.8 * b);
		// Most stars faint, a few bright.
		float lum = bright * (0.12 + pow(b, 4.0) * 2.0) * (1.0 - smoothstep(s * 0.4, s, d));
		vec3 tint = mix(vec3(0.75, 0.82, 1.0), vec3(1.0, 0.88, 0.72), hash13(c + 5.0));
		col += tint * lum;
	}
	return col;
}

float clouds(vec2 uv) {
	float n = texture(cloud_noise, uv).r * 0.62;
	n += texture(cloud_noise, uv * 2.7 + 0.31).r * 0.26;
	n += texture(cloud_noise, uv * 7.1 + 0.67).r * 0.12;
	return n;
}

void sky() {
	vec3 dir = EYEDIR;
	float h = dir.y;
	vec3 moon = LIGHT0_ENABLED ? LIGHT0_DIRECTION : normalize(vec3(-0.7, 0.6, 0.3));
	float toward = max(dot(dir, moon), 0.0);

	// Lighter near the horizon (the air low down lit by the moon and the
	// lights below), fading to near black overhead.
	vec3 col = mix(horizon, zenith, smoothstep(0.0, 0.45, clamp(h, 0.0, 1.0)));
	// The air round the moon is lit by it: a wide glow and a tighter halo.
	col += halo * (pow(toward, 6.0) * 0.6 + pow(toward, 60.0) * 1.4 + pow(toward, 900.0) * 2.5);

	if (h > 0.0) {
		// Stars thin out towards the horizon (more air) and near the moon.
		float clear = smoothstep(0.02, 0.25, h) * (1.0 - smoothstep(0.85, 0.99, toward));
		if (!AT_CUBEMAP_PASS && clear > 0.0) {
			// A few bright stars, more faint ones.
			vec3 s = star_layer(dir, 40.0, 0.22, 0.0013, 1.6);
			s += star_layer(dir, 110.0, 0.10, 0.0009, 0.45);
			// The Milky Way: a band across the sky, more and fainter stars in it.
			vec3 pole = normalize(vec3(0.35, 0.55, -0.76));
			float band = exp(-pow(dot(dir, pole) / 0.22, 2.0));
			s += star_layer(dir, 260.0, 0.22 * band, 0.0007, 0.22) * band;
			col += vec3(0.020, 0.022, 0.030) * band * texture(cloud_noise, dir.xz * 1.7 + dir.y).r * clear;
			col += s * stars * clear;
		}
		// Thin clouds, lit from the side the moon is on.
		vec2 uv = dir.xz / (h + 0.16) * 0.06;
		float n = clouds(uv);
		float c = smoothstep(cloud_cover, cloud_cover + 0.22, n);
		vec3 lit = mix(vec3(0.020, 0.024, 0.034), vec3(0.16, 0.18, 0.22), pow(toward, 4.0));
		col = mix(col, lit, c * smoothstep(0.02, 0.2, h) * 0.85);
	} else {
		col = mix(col, ground, smoothstep(0.0, -0.08, h));
	}
	// The haze: all of it from the horizon to `haze_top` (the sine of the
	// height, 0.5 = 30 degrees), fading out above to the clear sky
	// overhead; below the horizon, all haze.
	float haze = 1.0 - smoothstep(haze_top * 0.35, haze_top * 1.25, max(h, 0.0));
	// Brighter on the moon's side, where the air scatters its light forward.
	col = mix(col, haze_col * (1.0 + 1.5 * pow(toward, 3.0)), haze);

	if (!AT_CUBEMAP_PASS && LIGHT0_ENABLED) {
		// The disc, a little darker at its edge, with its seas.
		float d = acos(clamp(dot(dir, moon), -1.0, 1.0));
		float disc = 1.0 - smoothstep(moon_radius * 0.94, moon_radius, d);
		if (disc > 0.0) {
			vec3 side = normalize(cross(moon, vec3(0.0, 1.0, 0.0)));
			vec3 up = cross(side, moon);
			vec2 face = vec2(dot(dir - moon, side), dot(dir - moon, up)) / moon_radius;
			float limb = sqrt(max(1.0 - dot(face, face), 0.0));
			float seas = smoothstep(0.45, 0.7, texture(cloud_noise, face * 0.35 + 0.5).r);
			vec3 surface = vec3(1.0, 0.97, 0.90) * (0.55 + 0.45 * limb) * (1.0 - 0.32 * seas);
			col = mix(col, surface * moon_bright, disc * (1.0 - haze));
		}
	}
	COLOR = col;
}
