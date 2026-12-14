#[compute]
#version 450

// One-shot: pack a map's own bed, given as heights at the grid's corners
// ((N + 1) x (N + 1), metres, still water at 0), into the solver's
// corner-consistent format (R = cell-centre B, G = east face, B = north
// face, A = 3x3 max of centres), as pass_genbathy.glsl of the original
// project does for its built-in archipelago. All four values derive from the
// one corner field, which the well-balancing requires.

layout(local_size_x = 16, local_size_y = 16, local_size_z = 1) in;

layout(r32f, set = 0, binding = 0) uniform restrict readonly image2D img_corners;
layout(rgba32f, set = 0, binding = 1) uniform restrict writeonly image2D img_bottom;

float corner(ivec2 at, ivec2 last) {
	return imageLoad(img_corners, clamp(at, ivec2(0), last)).r;
}

void main() {
	ivec2 sz = imageSize(img_bottom);
	ivec2 id = ivec2(gl_GlobalInvocationID.xy);
	if (id.x >= sz.x || id.y >= sz.y) {
		return;
	}
	ivec2 last = imageSize(img_corners) - ivec2(1);
	// 4x4 corner block around this cell: c[a][b] = corner (id.x + a - 1, id.y + b - 1)
	float c[4][4];
	for (int a = 0; a < 4; a++) {
		for (int b = 0; b < 4; b++) {
			c[a][b] = corner(id + ivec2(a - 1, b - 1), last);
		}
	}
	float Bc = 0.25 * (c[1][1] + c[2][1] + c[1][2] + c[2][2]);
	float Be = 0.5 * (c[2][1] + c[2][2]);
	float Bn = 0.5 * (c[1][2] + c[2][2]);
	float Bmax = -1e9;
	for (int di = 0; di < 3; di++) {
		for (int dj = 0; dj < 3; dj++) {
			float ctr = 0.25 * (c[di][dj] + c[di + 1][dj] + c[di][dj + 1] + c[di + 1][dj + 1]);
			Bmax = max(Bmax, ctr);
		}
	}
	imageStore(img_bottom, id, vec4(Bc, Be, Bn, Bmax));
}
