shader_type spatial;
// The soft dark patch under the craft shown on the start screen
// (menu_craft.gd): darkest under its middle, gone at the quad's edge, so
// that no edge of it shows on the map's picture.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

uniform float dark : hint_range(0.0, 1.0) = 0.5;

void fragment() {
	float out_from_middle = length(UV - 0.5) * 2.0;
	float fade = 1.0 - smoothstep(0.2, 1.0, out_from_middle);
	ALBEDO = vec3(0.0);
	ALPHA = dark * fade;
}
