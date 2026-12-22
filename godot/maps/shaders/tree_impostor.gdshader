shader_type spatial;
render_mode cull_disabled, skip_vertex_transform;
// A bought tree from far away: three crossed cards (front, side and top)
// showing pictures of the tree itself, taken when the map loads. See
// maps/tree_impostors.gd.
//
// UV is the place on the card, 0 to 1; UV2.x which card (0 front, 1 side,
// 2 top). INSTANCE_CUSTOM.x which tree (its row of pictures in the atlas),
// INSTANCE_CUSTOM.yzw where its distance is measured from (the middle of
// the batch of whole trees it stands in for, which fades by that).

#include "veg_lod.gdshaderinc"
#include "clouds.gdshaderinc"

/// The pictures: for tree t, card c, the tile t * 3 + c, counted along
/// rows of `tiles.x` tiles, `tiles.y` rows. Colour is premultiplied by
/// coverage (taken over a clear black background).
uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec2 tiles = vec2(8.0, 5.0);
/// The pictures are of the tree's own colours, unlit; a crown of leaves is
/// darker than its leaves, being mostly shade inside.
uniform float shade = 0.8;

varying vec2 lod;
varying vec3 radial;
varying vec3 face;
varying float sunlit;
varying vec2 tile_uv;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	lod = lod_at(INSTANCE_CUSTOM.yzw, MAIN_CAM_INV_VIEW_MATRIX[3].xyz, PROJECTION_MATRIX);
	sunlit = cloud_light(origin);
	vec3 world = origin;
	if (!lod_gone(lod)) {
		world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	}
	float tile = floor(INSTANCE_CUSTOM.x + 0.5) * 3.0 + UV2.x;
	vec2 cell = vec2(mod(tile, tiles.x), floor(tile / tiles.x));
	tile_uv = (cell + 0.02 + UV * 0.96) / tiles;
	// Lit as a round crown: the normal leans out from the crown's middle,
	// and towards whichever side of the card is seen (see fragment()).
	vec3 out_of = VERTEX - vec3(0.5, 0.55, 0.5);
	if (UV2.x > 1.5) {
		out_of = vec3(out_of.x, 0.8, out_of.z);
	}
	radial = mat3(VIEW_MATRIX) * world_normal(MODEL_MATRIX, out_of + vec3(0.0, 1e-4, 0.0)) * min(length(out_of) * 2.0, 1.0);
	face = mat3(VIEW_MATRIX) * world_normal(MODEL_MATRIX, NORMAL);
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	NORMAL = face;
}

void fragment() {
	vec4 c = texture(atlas, tile_uv);
	// Smaller copies of the picture are more see-through at the edges of
	// leaves: grow the cover back as they get smaller, or the crown thins
	// out with distance.
	float mip = textureQueryLod(atlas, tile_uv).x;
	float cover = c.a * (1.0 + max(mip, 0.0) * 0.35);
	bool shadows = PROJECTION_MATRIX[3][3] != 0.0;
	ALPHA = lod_keep(lod, FRAGCOORD.xy, shadows) ? cover : 0.0;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ALBEDO = c.rgb / max(c.a, 0.02) * shade * sunlit;
	NORMAL = normalize(radial + (FRONT_FACING ? face : -face) * 0.6 + VIEW_MATRIX[1].xyz * 0.2);
	ROUGHNESS = 0.95;
	SPECULAR = 0.12;
	BACKLIGHT = ALBEDO * 0.5;
}
