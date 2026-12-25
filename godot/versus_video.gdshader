shader_type canvas_item;
// A damaged video link's picture (versus.gd): what a digital link does as
// its margin goes. The encoder steps its bitrate down and the picture
// turns coarse; near the edge packets are lost and blocks of it stand
// still, out of place and washed out, until the next ones arrive.

uniform sampler2D screen : hint_screen_texture, filter_nearest, repeat_disable;
// 0 the full bitrate to 1 the lowest.
uniform float coarse = 0.0;
// The share of packets lost, 0 to 0.3.
uniform float loss = 0.0;
// Counts up a dozen times a second: which blocks are lost changes with it.
uniform float t = 0.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 size = 1.0 / SCREEN_PIXEL_SIZE;
	// The coarsest picture is made of blocks a ninetieth of its height.
	float cell = mix(1.0, max(2.0, size.y / 90.0), coarse);
	vec2 at = (floor(SCREEN_UV * size / cell) + 0.5) * cell / size;
	vec2 block = floor(SCREEN_UV * size / (size.y / 14.0));
	float lost = step(hash(block + vec2(t, t * 0.37)), loss * 1.6);
	at.x += lost * (hash(block.yx + t) - 0.5) * 0.06;
	at.y += lost * (hash(block + t * 1.7) - 0.5) * 0.03;
	vec3 colour = texture(screen, clamp(at, vec2(0.0), vec2(1.0))).rgb;
	float grey = dot(colour, vec3(0.3, 0.59, 0.11));
	colour = mix(colour, vec3(grey) * 0.85 + 0.05, 0.7 * lost);
	COLOR = vec4(colour, 1.0);
}
