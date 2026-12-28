#[compute]
#version 450

// FUSED KP07 step: flux + bed source + Euler integrate + friction + foam
// in one dispatch. R is consumed only by the computing cell, so fusing
// removes a full-grid read, a barrier, and a dispatch per substep with
// bit-identical results. R is still written for pass_ground (plunge term).
// State Q = (w, hu, hv, hc); w = B + h is the free surface.
// Includes the KP07 positivity-preserving reconstruction correction at
// wet/dry cells: if a reconstructed face value dips below the face bed, the
// slope is shifted so that face is exactly dry and the opposite face
// compensates (cell average preserved). The bed source uses the corrected
// face depths, which is what makes lake-at-rest exact next to the shoreline.
// Every face quantity is computed identically by both adjacent cells, so the
// scheme is conservative bit-exact.
//
// Changed for this project: the edges of the sea are made here too (`edges`
// below, from pass_boundary.glsl as it was): the wavemaker's ghost cells in
// the west, the pull toward the incident wave beside them, and the strips
// that soak up what reaches the other three edges. Each is a change to the
// cell this thread is writing anyway, so nothing is read while another
// thread writes it; done in place by the boundary pass, they were.
// And every value on the way to the new state is `precise`: worked out in
// the order and with the operations written here. Without it the card's
// driver is free to join a multiply and an add into one operation that
// rounds once. On an NVIDIA card this kernel, given the same numbers, began
// at some moment of a run to give others in the last bits (sooner on a
// busy card, at another moment every time), as it would if the driver put
// a second, better worked-out version of it in the first one's place: from
// then on the sea was another, and so another from run to run. The value a
// function gives back is precise only if it is declared so inside the
// function, which is why each returns a `precise` local.

layout(local_size_x = 16, local_size_y = 16, local_size_z = 1) in;

layout(rgba32f, set = 0, binding = 0) uniform restrict readonly image2D img_state;
layout(rgba32f, set = 0, binding = 1) uniform restrict readonly image2D img_bottom;
layout(rgba32f, set = 0, binding = 2) uniform restrict writeonly image2D img_r;
layout(rgba32f, set = 0, binding = 3) uniform restrict writeonly image2D img_state_out;

// The incident sea: four wave trains, one in each component. Worked out
// once by shore_sim.gd (`_wave_table`) and not here, see `incidentWave`.
layout(set = 0, binding = 4, std140) uniform Wave {
	vec4 omega;  // rad/s
	vec4 kx;     // wavenumber along x and along y (the grid's second axis), rad/m
	vec4 ky;
	vec4 phi;    // phase, rad
	vec4 eta;    // height of the surface at the crest, m
	vec4 px;     // depth-integrated momentum at the crest along x and y, m2/s
	vec4 py;
} wave;

layout(push_constant) uniform Push {
	float dt;
	float dx;
	float g;
	float theta;
	float kappa4;   // desingularization: kappa^4
	float manning;
	float time;
	float k_foam;
	// The edges: 0 a closed box, 1 wavemaker in the west, 2 the same with
	// the other three edges soaking up; then the time at the end of this
	// step, which is the incident sea's.
	float mode;
	float wave_time;
	float ramp;      // how much of the incident sea is on yet, 0 to 1 (cold start)
	float unused_a;
	float unused_b;
	float unused_c;
	float unused_d;
	float unused_e;
} pc;


const float H_EPS = 1e-6;

float minmod3(float a, float b, float c) {
	precise float mn = min(a, min(b, c));
	precise float mx = max(a, max(b, c));
	return mn > 0.0 ? mn : (mx < 0.0 ? mx : 0.0);
}

vec4 slope4(vec4 qm, vec4 q0, vec4 qp) {
	precise vec4 s;
	s.x = minmod3(pc.theta * (q0.x - qm.x), 0.5 * (qp.x - qm.x), pc.theta * (qp.x - q0.x));
	s.y = minmod3(pc.theta * (q0.y - qm.y), 0.5 * (qp.y - qm.y), pc.theta * (qp.y - q0.y));
	s.z = minmod3(pc.theta * (q0.z - qm.z), 0.5 * (qp.z - qm.z), pc.theta * (qp.z - q0.z));
	s.w = minmod3(pc.theta * (q0.w - qm.w), 0.5 * (qp.w - qm.w), pc.theta * (qp.w - q0.w));
	return s;
}

float desing(float h, float hq, float k4) {
	precise float h4 = h * h * h * h;
	precise float v = 1.41421356237 * h * hq / sqrt(h4 + max(h4, k4));
	return v;
}

// KP07 positivity correction: corrected w at the two faces of one cell.
// Returns vec2(w_minus_face, w_plus_face), e.g. (W, E) for the x direction.
vec2 correctedW(float w, float sw, float B_minus, float B_plus) {
	precise float wp = w + 0.5 * sw;
	precise float wm = w - 0.5 * sw;
	if (wp < B_plus) {
		wp = B_plus;
		wm = 2.0 * w - B_plus;
	}
	if (wm < B_minus) {
		wm = B_minus;
		wp = 2.0 * w - B_minus;
	}
	return vec2(wm, wp);
}

// central-upwind flux across a face; axis 0 = x (normal = u), 1 = y (normal = v)
// wL/wR are the CORRECTED face surface values from the two adjacent cells.
vec4 faceFlux(float wL, vec4 qL, vec4 sL, float wR, vec4 qR, vec4 sR, float Bf, int axis, float k4) {
	precise float hL = max(wL - Bf, 0.0);
	precise float hR = max(wR - Bf, 0.0);
	if (hL < H_EPS && hR < H_EPS) {
		return vec4(0.0);
	}
	precise vec4 UL = qL + 0.5 * sL;
	precise vec4 UR = qR - 0.5 * sR;
	precise float uL = desing(hL, UL.y, k4);
	precise float vL = desing(hL, UL.z, k4);
	precise float cL = desing(hL, UL.w, k4);
	precise float uR = desing(hR, UR.y, k4);
	precise float vR = desing(hR, UR.z, k4);
	precise float cR = desing(hR, UR.w, k4);
	precise float nL = (axis == 0) ? uL : vL;
	precise float nR = (axis == 0) ? uR : vR;
	precise float aL = sqrt(pc.g * hL);
	precise float aR = sqrt(pc.g * hR);
	precise float ap = max(max(nL + aL, nR + aR), 0.0);
	precise float am = min(min(nL - aL, nR - aR), 0.0);
	precise float ad = ap - am;
	if (ad < 1e-6) {
		return vec4(0.0);
	}
	precise float qnL = hL * nL;
	precise float qnR = hR * nR;
	precise vec4 FL, FR;
	if (axis == 0) {
		FL = vec4(qnL, qnL * uL + 0.5 * pc.g * hL * hL, qnL * vL, qnL * cL);
		FR = vec4(qnR, qnR * uR + 0.5 * pc.g * hR * hR, qnR * vR, qnR * cR);
	} else {
		FL = vec4(qnL, qnL * uL, qnL * vL + 0.5 * pc.g * hL * hL, qnL * cL);
		FR = vec4(qnR, qnR * uR, qnR * vR + 0.5 * pc.g * hR * hR, qnR * cR);
	}
	precise vec4 jump = vec4(hR - hL, hR * uR - hL * uL, hR * vR - hL * vL, hR * cR - hL * cL);
	precise vec4 flux = (ap * FL - am * FR + ap * am * jump) / ad;
	return flux;
}

// --- the edges (from pass_boundary.glsl) ---

const int RELAX_W = 80; // relaxation-zone width in cells (4 m)

// analytic incident sea at world position xz: an irregular short-crested
// sea of 4 components around the primary, each with its own approach angle
// so fronts cross instead of marching in parallel.
// Returns (eta, Px, Pz): the FULL depth-integrated momentum vector. Forcing
// hv = 0 for oblique components injects shear at the boundary and blows the
// solver up; the boundary must impose a consistent (eta, P) pair.
//
// Changed for this project: all that does not hang on the place or the time
// (the components' frequencies, wavenumbers, directions and heights, with
// their tanh, cos and sin) used to be worked out here, from constants, and
// was the one part that still came out other in the last bit from some
// moment of a run on with everything `precise` (see the top): `precise`
// does not reach inside tanh, cos and sin, nor into sums of constants a
// driver may do beforehand. Now they come ready-made in `wave`, and what
// is left here is a sine of the phase and precise sums.
vec3 incidentWave(vec2 xz) {
	precise vec4 phase = wave.omega * pc.wave_time - (wave.kx * xz.x + wave.ky * xz.y) + wave.phi;
	precise vec4 crest = sin(phase);
	precise vec4 e = wave.eta * crest;
	precise vec4 mx = wave.px * crest;
	precise vec4 my = wave.py * crest;
	// unrolled: dynamic vec4 indexing emits OpVectorExtractDynamic, which some
	// pipeline paths reject
	precise vec3 s = vec3(e.x, mx.x, my.x) + vec3(e.y, mx.y, my.y) + vec3(e.z, mx.z, my.z) + vec3(e.w, mx.w, my.w);
	precise vec3 sea = s * pc.ramp;
	return sea;
}

// The state of interior cell `id` after its step, with the edges' pull on
// it: only the strips along the edges are changed, the open sea between
// them (seven cells in eight) comes back as it went in.
vec4 edges(ivec2 id, int N, vec4 from, float B) {
	precise vec4 q = from;
	if (pc.mode < 0.5) {
		return q;
	}
	// --- west relaxation zone: pull the state toward the analytic incident
	// wave, strongest at the boundary. Generates the incoming sea AND
	// absorbs outgoing waves.
	if (id.x < 2 + RELAX_W) {
		precise float D = float(id.x - 2);
		precise float wgt = 1.0 - D / float(RELAX_W);
		precise float alpha = 0.06 * wgt * wgt; // per-substep pull, ~33 ms tau at the edge
		precise vec3 inc = incidentWave(vec2(float(id.x), float(id.y)) * pc.dx);
		q.x = mix(q.x, max(inc.x, B), alpha);
		q.y = mix(q.y, inc.y, alpha);
		q.z = mix(q.z, inc.z, alpha);
		q.w *= 1.0 - alpha;
	}
	// --- ocean mode: absorb strips toward rest at east/north/south so map
	// edges never build standing reflections.
	if (pc.mode > 1.5) {
		int de = min(N - 3 - id.x, min(id.y - 2, N - 3 - id.y));
		if (de < 60) {
			precise float wgt2 = 1.0 - float(de) / 60.0;
			precise float a2 = 0.05 * wgt2 * wgt2;
			q.x = mix(q.x, max(B, 0.0), a2);
			q.y = mix(q.y, 0.0, a2);
			q.z = mix(q.z, 0.0, a2);
			q.w *= 1.0 - a2;
		}
	}
	return q;
}

void main() {
	int N = imageSize(img_state).x;
	ivec2 id = ivec2(gl_GlobalInvocationID.xy);
	if (id.x >= N || id.y >= N) {
		return;
	}
	if (id.x < 2 || id.x > N - 3 || id.y < 2 || id.y > N - 3) {
		imageStore(img_r, id, vec4(0.0));
		if (id.x < 2 && pc.mode > 0.5) {
			// --- west wavemaker ghosts ---
			precise vec3 inc = incidentWave(vec2(float(id.x), float(id.y)) * pc.dx);
			precise float B = imageLoad(img_bottom, id).r; // = -depth0 offshore
			precise vec4 ghost = vec4(max(inc.x, B), inc.y, inc.z, 0.0);
			imageStore(img_state_out, id, ghost);
			return;
		}
		// The other ghosts are the boundary pass's to fill.
		imageStore(img_state_out, id, imageLoad(img_state, id));
		return;
	}

	// state stencil
	precise vec4 q_xmm = imageLoad(img_state, id + ivec2(-2, 0));
	precise vec4 q_xm  = imageLoad(img_state, id + ivec2(-1, 0));
	precise vec4 q_0   = imageLoad(img_state, id);
	precise vec4 q_xp  = imageLoad(img_state, id + ivec2(1, 0));
	precise vec4 q_xpp = imageLoad(img_state, id + ivec2(2, 0));
	precise vec4 q_ymm = imageLoad(img_state, id + ivec2(0, -2));
	precise vec4 q_ym  = imageLoad(img_state, id + ivec2(0, -1));
	precise vec4 q_yp  = imageLoad(img_state, id + ivec2(0, 1));
	precise vec4 q_ypp = imageLoad(img_state, id + ivec2(0, 2));

	// bottom stencil (face values: g = east face, b = north face)
	precise vec4 bot     = imageLoad(img_bottom, id);
	precise vec4 bot_xm2 = imageLoad(img_bottom, id + ivec2(-2, 0));
	precise vec4 bot_xm1 = imageLoad(img_bottom, id + ivec2(-1, 0));
	precise vec4 bot_xp1 = imageLoad(img_bottom, id + ivec2(1, 0));
	precise vec4 bot_ym2 = imageLoad(img_bottom, id + ivec2(0, -2));
	precise vec4 bot_ym1 = imageLoad(img_bottom, id + ivec2(0, -1));
	precise vec4 bot_yp1 = imageLoad(img_bottom, id + ivec2(0, 1));
	precise float BE_xm2 = bot_xm2.g;
	precise float BE_xm1 = bot_xm1.g;
	precise float BE_0   = bot.g;
	precise float BE_xp1 = bot_xp1.g;
	precise float BN_ym2 = bot_ym2.b;
	precise float BN_ym1 = bot_ym1.b;
	precise float BN_0   = bot.b;
	precise float BN_yp1 = bot_yp1.b;

	// steep-bed desingularization: where the bed jumps a sizable fraction of
	// the local depth within one cell, sub-cell velocities are meaningless;
	// raise kappa with the face bed-step so thin films there stay quiet.
	precise float k4_E = pow(max(0.01, 1.5 * abs(bot_xp1.r - bot.r)), 4.0);
	precise float k4_W = pow(max(0.01, 1.5 * abs(bot.r - bot_xm1.r)), 4.0);
	precise float k4_N = pow(max(0.01, 1.5 * abs(bot_yp1.r - bot.r)), 4.0);
	precise float k4_S = pow(max(0.01, 1.5 * abs(bot.r - bot_ym1.r)), 4.0);

	// slopes
	precise vec4 sxm = slope4(q_xmm, q_xm, q_0);
	precise vec4 sx0 = slope4(q_xm, q_0, q_xp);
	precise vec4 sxp = slope4(q_0, q_xp, q_xpp);
	precise vec4 sym = slope4(q_ymm, q_ym, q_0);
	precise vec4 sy0 = slope4(q_ym, q_0, q_yp);
	precise vec4 syp = slope4(q_0, q_yp, q_ypp);

	// corrected face surface values (x: vec2 = (W face, E face); y: (S, N))
	precise vec2 cw_xm = correctedW(q_xm.x, sxm.x, BE_xm2, BE_xm1);
	precise vec2 cw_x0 = correctedW(q_0.x, sx0.x, BE_xm1, BE_0);
	precise vec2 cw_xp = correctedW(q_xp.x, sxp.x, BE_0, BE_xp1);
	precise vec2 cw_ym = correctedW(q_ym.x, sym.x, BN_ym2, BN_ym1);
	precise vec2 cw_y0 = correctedW(q_0.x, sy0.x, BN_ym1, BN_0);
	precise vec2 cw_yp = correctedW(q_yp.x, syp.x, BN_0, BN_yp1);

	precise vec4 FE = faceFlux(cw_x0.y, q_0, sx0, cw_xp.x, q_xp, sxp, BE_0, 0, k4_E);
	precise vec4 FW = faceFlux(cw_xm.y, q_xm, sxm, cw_x0.x, q_0, sx0, BE_xm1, 0, k4_W);
	precise vec4 GN = faceFlux(cw_y0.y, q_0, sy0, cw_yp.x, q_yp, syp, BN_0, 1, k4_N);
	precise vec4 GS = faceFlux(cw_ym.y, q_ym, sym, cw_y0.x, q_0, sy0, BN_ym1, 1, k4_S);

	// bed-slope source with the corrected face depths of THIS cell:
	// balances the pressure flux exactly for lake-at-rest, including at the
	// shoreline (this pairing is the KP07 well-balancing).
	precise float hE = max(cw_x0.y - BE_0, 0.0);
	precise float hW = max(cw_x0.x - BE_xm1, 0.0);
	precise float hN = max(cw_y0.y - BN_0, 0.0);
	precise float hS = max(cw_y0.x - BN_ym1, 0.0);
	precise vec4 S = vec4(
		0.0,
		-pc.g * 0.5 * (hE + hW) * (BE_0 - BE_xm1) / pc.dx,
		-pc.g * 0.5 * (hN + hS) * (BN_0 - BN_ym1) / pc.dx,
		0.0
	);

	precise vec4 R = -(FE - FW) / pc.dx - (GN - GS) / pc.dx + S;
	imageStore(img_r, id, R);

	// ---- fused integrate stage (identical math to pass_integrate.glsl) ----
	const float H_DRY = 1e-5;
	const float H_FRICTION = 3e-4;
	const float V_CLAMP = 12.0;
	precise float B = bot.r;
	precise float k4c = pow(max(0.01, 1.5 * (bot.a - bot.r)), 4.0);
	precise float h0 = max(q_0.x - B, 0.0);
	precise float u0 = desing(h0, q_0.y, k4c);
	precise float v0 = desing(h0, q_0.z, k4c);
	precise float speed0 = length(vec2(u0, v0));
	precise float fric = (h0 > H_FRICTION)
		? pc.g * pc.manning * pc.manning * speed0 / pow(max(h0, H_FRICTION), 4.0 / 3.0)
		: 0.0;
	precise vec4 qn;
	qn.x = q_0.x + pc.dt * R.x;
	qn.y = (q_0.y + pc.dt * R.y) / (1.0 + pc.dt * fric);
	qn.z = (q_0.z + pc.dt * R.z) / (1.0 + pc.dt * fric);
	qn.w = q_0.w + pc.dt * R.w;
	precise float hn = qn.x - B;
	if (hn < H_DRY) {
		imageStore(img_state_out, id, edges(id, N, vec4(B, 0.0, 0.0, 0.0), B));
		return;
	}
	precise float un = desing(hn, qn.y, k4c);
	precise float vn = desing(hn, qn.z, k4c);
	precise float sp = length(vec2(un, vn));
	if (sp > V_CLAMP) {
		precise float sc = V_CLAMP / sp;
		un *= sc;
		vn *= sc;
		qn.y = hn * un;
		qn.z = hn * vn;
		sp = V_CLAMP;
	}
	precise float detadt = R.x;
	precise float cb = sqrt(pc.g * max(hn, 1e-4));
	precise float brk = smoothstep(0.35 * cb, 0.65 * cb, detadt);
	precise float Fr = sp / cb;
	precise float bore = smoothstep(1.05, 1.35, Fr);
	precise float swash = step(hn, 0.12) * smoothstep(0.5, 0.9, sp);
	precise float west_mask = smoothstep(100.0 * pc.dx, 128.0 * pc.dx, (float(id.x) + 0.5) * pc.dx);
	precise float inject = (2.0 * brk + 0.8 * bore + 1.5 * swash) * hn * west_mask;
	qn.w = clamp(qn.w * exp(-pc.dt / 4.0) + pc.k_foam * inject * pc.dt, 0.0, hn);
	imageStore(img_state_out, id, edges(id, N, qn, B));
}
