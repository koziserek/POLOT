shader_type spatial;
// Citadel v2's woodwork (citadel_v2_woodwork.gd): stretched unit boxes and
// cylinders from MultiMeshes (citadel_soup.gd), as prop.gdshader draws the
// city's small things, but each with a surface of its own: a layer of
// `albedo_layers` (colour; roughness in alpha) and of `normal_layers`
// (relief), which tools/build_citadel_v2_woodwork.gd makes from the kits'
// own textures. A layer is laid over every face in metres (`layer_size`
// to a tile), with its grain along the face's longer side (a beam's
// length, a plank's), from a place picked by the thing's position, so that
// no two things look alike. A cylinder has it round it, the grain along it.
//
// The instance's colour is the thing's average colour: the layer's own
// average (its smallest mipmap) is divided out of the picture.
//
// Custom data: r the finish (0 none; 1 bands across the height, barrel
// hoops; 2 stripes of pale cloth along the width; 3 shingles, courses
// across the width stepping down the height, on the faces across the
// depth; 4 rings of mail), g how many (bands, stripes, courses), b not
// used, a 1 + the layer (0: plain colour, as prop.gdshader).

uniform sampler2DArray albedo_layers : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray normal_layers : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap_anisotropic;
/// Metres one tile of each layer covers (across the grain, along it), and
/// how metallic it is.
uniform vec2 layer_size[16];
uniform float layer_metal[16];

#include "clouds.gdshaderinc"

varying vec3 local;
varying flat vec4 finish;
varying vec3 wpos;
/// Where on the face, m (across the grain, along it); and in tiles of the layer.
varying vec2 face_m;
varying vec2 uv_tiles;
varying flat vec3 size;
varying flat vec3 mean;
/// 1 on the faces across the box's depth (a roof's top and underside).
varying flat float across_depth;

float hash(vec3 p) {
	return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
}

void vertex() {
	local = VERTEX;
	finish = INSTANCE_CUSTOM;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	int layer = int(finish.a + 0.5) - 1;
	face_m = vec2(0.0);
	uv_tiles = vec2(0.0);
	mean = vec3(1.0);
	across_depth = 0.0;
	if (layer >= 0) {
		vec3 p = VERTEX * size;
		vec3 n = abs(NORMAL);
		vec3 u_axis;
		vec3 v_axis;
		// A cylinder's points are not all on the unit box's corners.
		bool cylinder = abs(abs(VERTEX.x) - 0.5) > 0.01 || abs(abs(VERTEX.z) - 0.5) > 0.01;
		if (cylinder && n.y < 0.5) {
			// Round it (Godot's cylinder: UV.x goes once round, from +Z towards +X).
			face_m = vec2(UV.x * 3.14159265 * 0.5 * (size.x + size.z), p.y);
			u_axis = normalize(vec3(VERTEX.z, 0.0, -VERTEX.x));
			v_axis = vec3(0.0, 1.0, 0.0);
		} else {
			// The face's two sides, the grain along the longer; shingles' down
			// the slope (Y).
			vec3 a = n.x > 0.5 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
			vec3 b = n.z > 0.5 ? vec3(0.0, 1.0, 0.0) : vec3(0.0, 0.0, 1.0);
			bool shingles = finish.r > 2.5 && finish.r < 3.5;
			if ((shingles && a.y > 0.5) || (!shingles && dot(size, a) > dot(size, b))) {
				v_axis = a;
				u_axis = b;
			} else {
				v_axis = b;
				u_axis = a;
			}
			face_m = vec2(dot(p, u_axis), dot(p, v_axis));
			across_depth = n.z > 0.5 ? 1.0 : 0.0;
		}
		vec3 origin = MODEL_MATRIX[3].xyz;
		uv_tiles = face_m / layer_size[layer] + vec2(hash(origin), hash(origin.zxy + 1.7)) * 4.0;
		TANGENT = u_axis;
		BINORMAL = -v_axis;
		mean = max(textureLod(albedo_layers, vec3(0.5, 0.5, float(layer)), 12.0).rgb, vec3(0.004));
	}
}

void fragment() {
	vec3 col = COLOR.rgb;
	int layer = int(finish.a + 0.5) - 1;
	float rough = 0.85;
	float metal = 0.0;
	float shade = 1.0;
	vec2 at = uv_tiles;
	if (finish.r > 3.5) {
		// Mail: rows of rings 14 mm across, every other row half a ring along.
		vec2 q = face_m / 0.014;
		q.x += 0.5 * mod(floor(q.y), 2.0);
		float r = length(fract(q) - 0.5);
		float ring = smoothstep(0.1, 0.18, r) * smoothstep(0.5, 0.4, r);
		ring = mix(ring, 0.55, smoothstep(0.25, 0.7, fwidth(q.x)));
		shade = mix(0.3, 1.15, ring);
	} else if (finish.r > 2.5) {
		if (across_depth > 0.5) {
			// Shingles: `g` courses down the slope, in each shingles 19 cm
			// wide, the joints staggered from course to course; each one cut
			// from its own part of the wood, a shadow under the butts of the
			// course above.
			float course = (face_m.y / size.y + 0.5) * finish.g;
			float row = floor(course);
			float down = fract(course);
			float across = face_m.x / 0.19 + hash(vec3(row, 0.3, 0.7)) * 9.0;
			float cell = floor(across);
			float side = fract(across);
			at += vec2(hash(vec3(row, cell, 1.0)), hash(vec3(cell, row, 2.0))) * 5.0;
			float fw = fwidth(course);
			float joint = smoothstep(0.0, 0.04 + fw, side) * smoothstep(1.0, 0.96 - fw, side);
			shade = (0.78 + 0.4 * hash(vec3(row, cell, 3.0))) * mix(0.45, 1.0, joint);
			shade *= mix(0.5, 1.0, smoothstep(0.0, 0.18 + fw, down)) * (0.9 + 0.15 * down);
		}
	} else if (finish.r > 1.5) {
		col = mix(col, vec3(0.75, 0.72, 0.64), step(0.5, fract(local.x * finish.g)));
	} else if (finish.r > 0.5) {
		shade = 1.0 - 0.5 * step(0.82, fract(local.y * finish.g + 0.09));
	}
	if (layer >= 0) {
		vec3 tex = vec3(at, float(layer));
		vec4 t = texture(albedo_layers, tex);
		col *= t.rgb / mean;
		rough = t.a;
		NORMAL_MAP = vec3(texture(normal_layers, tex).rg, 1.0);
		metal = layer_metal[layer];
	}
	// A little dirt, so that no two things are quite alike.
	col *= shade * (0.85 + 0.3 * texture(noise_tex, (wpos.xz + wpos.y) * 0.23).r);
	ALBEDO = col * cloud_light(wpos);
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = 0.4;
}
