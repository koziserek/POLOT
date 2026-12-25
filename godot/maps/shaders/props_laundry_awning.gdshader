shader_type spatial;
render_mode cull_disabled;
// Canvas awnings over shop fronts (maps/props/laundry.gd). The canvas is
// held along the wall and along a front bar between two poles, so it can
// only billow up and sag in between; the scalloped valance hanging from
// the front bar flaps like a garment.
//
// Mesh: the canvas is x -0.5..0.5 across, z 0 (wall) .. 1 (front bar), y 0;
// the valance has UV2.x = 1, hangs from the front bar, UV.y 0..1 down it.
// Instance transform: origin at the middle of the wall edge, X along the
// wall, Y up, Z out into the street, all of length 1.
// Instance colour: rgb the canvas, a 1 for stripes. Custom: x width, y
// depth, z how much lower the front is than the back (m), w a phase.

#include "props_laundry_wind.gdshaderinc"
#include "clouds.gdshaderinc"

const float VALANCE = 0.24;

varying vec2 cloth_m;
varying flat float striped;
varying flat float flap_part;
varying float valance_v;
varying vec3 wpos;

void vertex() {
	vec3 size = INSTANCE_CUSTOM.xyz;
	float phase = INSTANCE_CUSTOM.w;
	float speed = length(wind);
	vec3 out_dir = MODEL_MATRIX[2].xyz;
	float x = VERTEX.x;
	striped = COLOR.a;
	flap_part = UV2.x;
	// Billow of the canvas: it sags a little in calm air and is lifted in
	// gusts that roll across it.
	float gust = 0.4 + 0.6 * sin(TIME * (0.9 + 0.15 * speed) + phase + x * 1.5);
	float rise = -0.05 + 0.011 * speed * gust;
	float roll = 0.004 * speed * sin(TIME * (3.0 + 0.4 * speed) + phase + x * 8.0);
	if (UV2.x < 0.5) {
		float zf = VERTEX.z;
		float hump = sin(PI * zf) * (rise + roll * zf);
		// The sides are not held: they lift and drop more.
		hump *= 0.8 + 0.6 * x * x * 4.0;
		VERTEX = vec3(x * size.x, -size.z * zf + hump, zf * size.y);
		NORMAL = normalize(vec3(0.0, size.y, size.z - PI * cos(PI * zf) * rise * size.y));
		cloth_m = vec2(x * size.x, zf * size.y);
		valance_v = 0.0;
	} else {
		float s = UV.y;
		float d = s * VALANCE;
		float push = dot(wind, out_dir);
		float lift = 1.4 * push * abs(push) / (push * push + 60.0);
		float flap = (0.04 + 0.035 * speed) * sin(TIME * (2.0 + 0.6 * speed) + phase - s * 2.0 + x * 9.0);
		float a = lift + flap;
		VERTEX = vec3(x * size.x, -size.z - d * cos(a), size.y + d * sin(a));
		NORMAL = vec3(0.0, sin(a), cos(a));
		cloth_m = vec2(x * size.x, size.y + d);
		valance_v = s;
	}
	if (laundry_hash(vec3(phase, 0.0, 1.0)) > keep) {
		VERTEX = vec3(0.0);
	}
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (flap_part > 0.5) {
		// Scalloped edge: rounded tongues 0.3 m wide.
		float t = 2.0 * fract(cloth_m.x / 0.3 + 0.5) - 1.0;
		if (valance_v > 0.6 + 0.4 * sqrt(max(0.0, 1.0 - t * t))) {
			discard;
		}
	}
	vec3 col = COLOR.rgb;
	if (striped > 0.5) {
		col = mix(col, vec3(0.62, 0.60, 0.54), step(0.5, fract(cloth_m.x / 0.5)));
	}
	// Weathered: paler towards the front where the sun bleaches it, dirtier
	// at the wall.
	col *= 0.85 + 0.15 * clamp(cloth_m.y, 0.0, 1.0);
	col *= 0.9 + 0.1 * sin(cloth_m.x * 3.1 + cloth_m.y * 2.3);
	ALBEDO = col * cloud_light(wpos);
	ROUGHNESS = 0.95;
	SPECULAR = 0.2;
	BACKLIGHT = col * 0.35;
}
