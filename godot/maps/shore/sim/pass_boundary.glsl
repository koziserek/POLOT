#[compute]
#version 450

// Ghost-cell boundary pass, run in-place on the freshly written state:
// mirror walls on the edges that are not the wavemaker's.
// Interior threads exit immediately; ghost threads only READ interior cells
// and only WRITE ghost cells, so the in-place read/write is race-free.
//
// Changed for this project: this pass used to pull the strips of interior
// cells along the edges toward the incident wave and toward rest as well,
// in the same dispatch. The ghost threads read those very cells (the two
// rows inside each edge), so a ghost got the cell from before the pull or
// from after it by whichever thread the card ran first, and the sea was
// not the same from run to run. The pull and the wavemaker's own ghosts
// are now in pass_step.glsl (`edges`), which writes each cell once; what
// is left here reads only cells that this dispatch does not write.
// mode 0: mirror walls on all 4 edges
// mode 1, 2: the west ghosts are the wavemaker's and are left alone

layout(local_size_x = 16, local_size_y = 16, local_size_z = 1) in;

layout(rgba32f, set = 0, binding = 0) uniform restrict image2D img_state;
layout(rgba32f, set = 0, binding = 1) uniform restrict readonly image2D img_bottom;

// Only `mode` is read here now: the rest described the wave, which
// pass_step.glsl makes. The block is left as the original has it.
layout(push_constant) uniform Push {
	float time;
	float mode;
	float amp;
	float period;
	float depth0;
	float ramp_t;
	float dx;
	float g;
} pc;

void main() {
	int N = imageSize(img_state).x;
	ivec2 id = ivec2(gl_GlobalInvocationID.xy);
	if (id.x >= N || id.y >= N) {
		return;
	}
	bool gw = id.x < 2;
	bool ge = id.x > N - 3;
	bool gs = id.y < 2;
	bool gn = id.y > N - 3;
	if (!(gw || ge || gs || gn)) {
		return;
	}
	// The wavemaker's ghosts were written by the step.
	if (gw && pc.mode > 0.5) {
		return;
	}

	// --- mirror walls ---
	ivec2 src = id;
	vec4 flip = vec4(1.0);
	if (gw) {
		src.x = 3 - id.x;
		flip.y = -1.0;
	} else if (ge) {
		src.x = 2 * N - 5 - id.x;
		flip.y = -1.0;
	}
	if (gs) {
		src.y = 3 - id.y;
		flip.z = -1.0;
	} else if (gn) {
		src.y = 2 * N - 5 - id.y;
		flip.z = -1.0;
	}
	vec4 q = imageLoad(img_state, src);
	float B_src = imageLoad(img_bottom, src).r;
	float B_dst = imageLoad(img_bottom, id).r;
	float h = max(q.x - B_src, 0.0);
	imageStore(img_state, id, vec4(B_dst + h, q.y * flip.y, q.z * flip.z, q.w));
}
