#!/usr/bin/env python3
"""Weather Citadel v2's mountain: the erosion step of build_citadel_v2_terrain.gd.

    nix shell nixpkgs#python3Packages.numpy -c python3 -I tools/erode_citadel_v2_terrain.py DIR

The terrain tool runs this itself; by hand it is only needed to try other
numbers. DIR holds what the tool wrote (header.json and the float32 grids
base, ground, allow, each nz rows of nx samples) and gets back eroded, scree
and snow. Only numpy; the same input always gives the same result.

What happens to the mountain, in the order it would have happened:
1. Rivers cut it (stream power, at 8 m): water gathered from everything
   uphill cuts the valley floor in proportion to how much flows there and how
   steep it is, so valleys branch and deepen downhill and ridges stand
   between them. Slopes creep a little (diffusion). A few passes, not
   millions of years: the cone keeps its outline.
2. In a few stretches the limestone has harder beds (some 25-45 m thick,
   dipping gently): where the face is steep they stand out as cliff bands.
3. Rain runs off the rock (droplets, at 2 m): rills and gullies down the
   fall line, the silt left where the slope eases.
4. Rock steeper than it can stand falls, and loose stone slides until it
   lies at its angle of rest (thermal erosion, at 2 m): talus and scree at
   the foot of every cliff and gully mouth.
5. Snow lies on the high ground where it is not too steep, lower on faces
   turned from the sun, and holds in couloirs.
"""
import json
import os
import sys
import time

import numpy as np

T0 = time.time()


def log(msg):
    print("erode: %s (%.1f s)" % (msg, time.time() - T0), flush=True)


def smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


# ------------------------------------------------------------------ noise
def _lattice(seed, n=512):
    rng = np.random.default_rng(seed)
    a = rng.uniform(0.0, 2.0 * np.pi, n * n)
    return np.cos(a).reshape(n, n), np.sin(a).reshape(n, n)


def perlin(x, z, seed):
    """Gradient noise, about -0.7..0.7, period 512 lattice cells."""
    gx, gz = _lattice(seed)
    n = gx.shape[0]
    xi = np.floor(x).astype(np.int64)
    zi = np.floor(z).astype(np.int64)
    fx = x - xi
    fz = z - zi
    xi %= n
    zi %= n
    x1 = (xi + 1) % n
    z1 = (zi + 1) % n

    def dot(ix, iz, dx, dz):
        return gx[iz, ix] * dx + gz[iz, ix] * dz

    u = fx * fx * fx * (fx * (fx * 6 - 15) + 10)
    v = fz * fz * fz * (fz * (fz * 6 - 15) + 10)
    a = dot(xi, zi, fx, fz)
    b = dot(x1, zi, fx - 1, fz)
    c = dot(xi, z1, fx, fz - 1)
    d = dot(x1, z1, fx - 1, fz - 1)
    return (a + (b - a) * u) + ((c + (d - c) * u) - (a + (b - a) * u)) * v


def fbm(x, z, seed, octaves=4, lac=2.03, gain=0.5):
    out = np.zeros_like(x)
    amp = 1.0
    norm = 0.0
    for o in range(octaves):
        out += amp * perlin(x * lac ** o + 17.3 * o, z * lac ** o - 9.1 * o, seed + o)
        norm += amp
        amp *= gain
    return out / norm


def ridged(x, z, seed, octaves=4):
    out = np.zeros_like(x)
    amp = 1.0
    norm = 0.0
    for o in range(octaves):
        out += amp * (1.0 - np.abs(perlin(x * 2.0 ** o + 3.7 * o, z * 2.0 ** o, seed + 10 + o)) * 1.6)
        norm += amp
        amp *= 0.5
    return out / norm


# ------------------------------------------------------------------ grids
def blur(a, r, passes=2):
    """Box blur of radius r (cells), `passes` times (about a Gaussian)."""
    if r <= 0:
        return a
    out = a
    k = 2 * r + 1
    for _ in range(passes):
        p = np.pad(out, ((0, 0), (r, r)), mode="edge")
        c = np.cumsum(p, axis=1)
        c = np.concatenate([np.zeros((c.shape[0], 1)), c], axis=1)
        out = (c[:, k:] - c[:, :-k]) / k
        p = np.pad(out, ((r, r), (0, 0)), mode="edge")
        c = np.cumsum(p, axis=0)
        c = np.concatenate([np.zeros((1, c.shape[1])), c], axis=0)
        out = (c[k:, :] - c[:-k, :]) / k
    return out


def down(a, f):
    nz, nx = a.shape
    return a[: nz // f * f, : nx // f * f].reshape(nz // f, f, nx // f, f).mean(axis=(1, 3))


def up(a, f, shape):
    """Bilinear, sample centres aligned with `down`."""
    nz, nx = shape
    zs = (np.arange(nz) + 0.5) / f - 0.5
    xs = (np.arange(nx) + 0.5) / f - 0.5
    zs = np.clip(zs, 0, a.shape[0] - 1)
    xs = np.clip(xs, 0, a.shape[1] - 1)
    z0 = np.minimum(np.floor(zs).astype(int), a.shape[0] - 2)
    x0 = np.minimum(np.floor(xs).astype(int), a.shape[1] - 2)
    tz = (zs - z0)[:, None]
    tx = (xs - x0)[None, :]
    a00 = a[z0][:, x0]
    a01 = a[z0][:, x0 + 1]
    a10 = a[z0 + 1][:, x0]
    a11 = a[z0 + 1][:, x0 + 1]
    return (a00 * (1 - tx) + a01 * tx) * (1 - tz) + (a10 * (1 - tx) + a11 * tx) * tz


def slope_of(h, s):
    gz, gx = np.gradient(h, s)
    return np.sqrt(gx * gx + gz * gz), gx, gz


NB = [(-1, -1), (-1, 0), (-1, 1), (0, -1), (0, 1), (1, -1), (1, 0), (1, 1)]


def shifted(a, dz, dx, fill):
    out = np.full_like(a, fill)
    nz, nx = a.shape
    out[max(0, -dz): nz - max(0, dz), max(0, -dx): nx - max(0, dx)] = a[max(0, dz): nz - max(0, -dz), max(0, dx): nx - max(0, -dx)]
    return out


# ------------------------------------------------------------------ 1. rivers
def stream_power(h, fixed, s, iters, k, m, diff, rng):
    """Implicit stream-power incision (Braun & Willett 2013, n = 1) with D8
    flow, plus linear hillslope diffusion. `fixed` cells are base level.
    Each pass picks each cell's receiver among the steeper neighbours with a
    random weight, so that over the passes water runs down the true slope,
    not along the grid's eight directions."""
    nz, nx = h.shape
    n = nz * nx
    flat = h.ravel().copy()
    fixed_f = fixed.ravel()
    idx = np.arange(n).reshape(nz, nx)
    cell = s * s
    for it in range(iters):
        hh = flat.reshape(nz, nx)
        best = np.zeros((nz, nx))
        rcv = idx.copy()
        dist = np.full((nz, nx), s)
        for dz, dx in NB:
            d = s * (1.4142135 if dz and dx else 1.0)
            nh = shifted(hh, dz, dx, np.inf)
            drop = (hh - nh) / d * rng.uniform(0.55, 1.45, (nz, nx))
            better = drop > best
            best = np.where(better, drop, best)
            rcv = np.where(better, shifted(idx, dz, dx, 0), rcv)
            dist = np.where(better, d, dist)
        rcv = rcv.ravel()
        rcv[fixed_f] = np.arange(n)[fixed_f]
        dist = dist.ravel()
        # Drainage area, from the top down.
        order = np.argsort(-flat, kind="stable")
        area = np.full(n, cell)
        a_l = area.tolist()
        r_l = rcv.tolist()
        for i in order.tolist():
            r = r_l[i]
            if r != i:
                a_l[r] += a_l[i]
        area = np.array(a_l)
        f = k * area ** m / dist
        f[fixed_f] = 0.0
        # Implicit incision, from the bottom up.
        h_l = flat.tolist()
        f_l = f.tolist()
        for i in order[::-1].tolist():
            r = r_l[i]
            if r != i:
                h_l[i] = (h_l[i] + f_l[i] * h_l[r]) / (1.0 + f_l[i])
        flat = np.array(h_l)
        hh = flat.reshape(nz, nx)
        # Creep.
        lap = (shifted(hh, 1, 0, 0) + shifted(hh, -1, 0, 0) + shifted(hh, 0, 1, 0) + shifted(hh, 0, -1, 0) - 4 * hh)
        lap[0, :] = lap[-1, :] = 0
        lap[:, 0] = lap[:, -1] = 0
        hh = np.where(fixed, hh, hh + diff * lap)
        # Pits fill to their lowest neighbour (water would spill over).
        for _ in range(4):
            lo = np.full_like(hh, np.inf)
            for dz, dx in NB:
                lo = np.minimum(lo, shifted(hh, dz, dx, np.inf))
            pit = (hh < lo) & ~fixed
            hh = np.where(pit, lo + 0.01, hh)
        flat = hh.ravel().copy()
    return flat.reshape(nz, nx), area.reshape(nz, nx)


# ------------------------------------------------------------------ 4. talus
def thermal(h, allow, s, rock_angle, rest_angle, iters, rate=0.12):
    """Rock steeper than `rock_angle` falls; what fell slides on while it
    lies steeper than `rest_angle`. A little of the excess moves each pass
    (shared among the neighbours below in proportion), so that a hollow fed
    from all sides does not overfill. Returns the new heights and how deep
    the loose stone lies."""
    hh = h.copy()
    loose = np.zeros_like(h)
    t_rock = np.tan(np.radians(rock_angle))
    t_rest = np.tan(np.radians(rest_angle))
    mov = allow > 0.02
    dists = [s * (1.4142135 if dz and dx else 1.0) for dz, dx in NB]
    for it in range(iters):
        ex_r = []
        ex_l = []
        # (Nothing moves into what may not change: the city, the saddle's
        # box, the edge where the mountain mesh takes over.)
        for (dz, dx), d in zip(NB, dists):
            diff = hh - np.where(shifted(mov, dz, dx, False), shifted(hh, dz, dx, np.inf), np.inf)
            ex_r.append(np.maximum(diff - t_rock * d, 0.0))
            ex_l.append(np.maximum(diff - t_rest * d, 0.0))
        tot_r = sum(ex_r) + 1e-12
        tot_l = sum(ex_l) + 1e-12
        fall = rate * np.max(ex_r, axis=0) * mov
        slide = np.minimum(rate * np.max(ex_l, axis=0), loose) * mov
        gain = np.zeros_like(hh)
        for n_, (dz, dx) in enumerate(NB):
            gain += shifted(fall * ex_r[n_] / tot_r + slide * ex_l[n_] / tot_l, -dz, -dx, 0.0)
        hh = hh - fall - slide + gain
        loose = loose - slide + gain
    return hh, loose


# ------------------------------------------------------------------ main
def main(d):
    hdr = json.load(open(os.path.join(d, "header.json")))
    nx, nz, s = hdr["nx"], hdr["nz"], hdr["spacing"]
    x0, z0 = hdr["x0"], hdr["z0"]
    sun = np.array(hdr.get("sun_xz", [0.80, 0.47]))
    snow_line = hdr.get("snow_line", 1050.0)
    city = hdr.get("city", 478.0)

    def load(name):
        return np.fromfile(os.path.join(d, name + ".f32"), dtype="<f4").reshape(nz, nx).astype(np.float64)

    base = load("base")
    ground = load("ground")
    allow = np.clip(load("allow"), 0.0, 1.0)
    rng = np.random.default_rng(7)
    X = x0 + np.arange(nx)[None, :] * s + np.zeros((nz, 1))
    Z = z0 + np.arange(nz)[:, None] * s + np.zeros((1, nx))
    # The mountain is weathered on the part of the grid it was first made
    # on ("mountain": rows j0..j1, columns i0..i1), so that it comes out as
    # it did (the random numbers go by the grid's size); the rest is laid
    # round it as shaped.
    full = (base, ground, X, Z, nz, nx)
    box = hdr.get("mountain")
    if box:
        j0, j1, i0, i1 = box
        base, ground, allow = base[j0:j1, i0:i1], ground[j0:j1, i0:i1], allow[j0:j1, i0:i1]
        X, Z = X[j0:j1, i0:i1], Z[j0:j1, i0:i1]
        nz, nx = base.shape
    relief = np.maximum(base - ground, 0.0)
    log("read %dx%d" % (nx, nz))

    # 1. Rivers, at 8 m. The mountain gets a little more unevenness first
    # (where water starts to gather), more on the big slopes.
    f = 4
    b8 = down(base, f)
    g8 = down(ground, f)
    a8 = down(allow, f)
    X8 = down(X, f)
    Z8 = down(Z, f)
    r8 = np.maximum(b8 - g8, 0.0)
    lumps = 0.6 * fbm(X8 / 700.0, Z8 / 700.0, 1, 4) + 0.4 * ridged(X8 / 380.0, Z8 / 380.0, 2, 3)
    h8 = b8 + a8 * np.minimum(0.04 * r8, 40.0) * lumps
    fixed = (a8 < 0.05) | (r8 < 1.5)
    fixed[0, :] = fixed[-1, :] = True
    fixed[:, 0] = fixed[:, -1] = True
    e8, _ = stream_power(h8, fixed, s * f, iters=100, k=1.2e-2, m=0.45, diff=0.03, rng=rng)
    log("rivers, 8 m: valleys cut up to %.0f m" % (h8 - e8).max())
    h = base + up((e8 - b8) * (a8 > 0), f, (nz, nx)) * allow

    # 2. Harder beds, in a few stretches, standing out as cliff bands where
    # the face is steep and not in a gully (the beds show on the spurs).
    hs = blur(h, 4)
    sl, _, _ = slope_of(hs, s)
    spur = smoothstep(-1.0, -6.0, blur(hs, 12) - hs)
    zone = smoothstep(0.12, 0.32, fbm(X / 1300.0 + 5.0, Z / 1300.0, 21, 3))
    zone *= smoothstep(140.0, 260.0, relief) * (1.0 - smoothstep(1500.0, 1900.0, h))
    zone *= smoothstep(0.7, 1.1, sl) * (0.35 + 0.65 * spur) * allow
    thick = 34.0 + 24.0 * (0.5 + 0.5 * fbm(X / 1600.0, Z / 1600.0, 22, 2))
    q = (h + 0.035 * X - 0.02 * Z + 12.0 * fbm(X / 260.0, Z / 260.0, 23, 3)) / thick
    fr = q - np.floor(q)
    # Each bed: its hard top stands as a step, the softer rest slopes under it.
    step = smoothstep(0.7, 0.97, fr) - fr
    h += 0.45 * thick * step * zone
    log("beds: %.0f%% of the rock" % (100.0 * (zone > 0.3).sum() / max((allow > 0.3).sum(), 1)))

    # Crags: knobs and buttresses on the ridges, small roughness all over.
    crag = np.maximum(ridged(X / 140.0, Z / 140.0, 31, 3) - 0.35, 0.0)
    h += allow * smoothstep(20.0, 120.0, relief) * (7.0 * crag * (0.4 + 0.6 * spur) + 1.5 * fbm(X / 26.0, Z / 26.0, 32, 3))

    # 3. Gullies and couloirs: the streams again, at 4 m, a shorter while.
    f = 2
    b4 = down(h, f)
    a4 = down(allow, f)
    fixed4 = (a4 < 0.05) | (down(relief, f) < 1.5)
    fixed4[0, :] = fixed4[-1, :] = True
    fixed4[:, 0] = fixed4[:, -1] = True
    e4, _ = stream_power(b4, fixed4, s * f, iters=30, k=6e-3, m=0.45, diff=0.02, rng=rng)
    log("gullies, 4 m: cut up to %.0f m" % (b4 - e4).max())
    h = h + up(e4 - b4, f, (nz, nx)) * allow
    # The steep faces are not smooth: ribs and buttresses some tens of
    # metres across, blocks of a few metres (what then falls of them is talus).
    sl, _, _ = slope_of(blur(h, 2), s)
    face = allow * smoothstep(0.6, 1.2, sl) * smoothstep(30.0, 150.0, relief)
    h += face * (4.0 * (ridged(X / 45.0, Z / 45.0, 51, 3) - 0.5) + 1.2 * fbm(X / 11.0, Z / 11.0, 52, 2))

    # 4. Falls and talus, at 4 m. Bare rock stands to 60 degrees; what falls
    # comes to rest at 36.
    b4 = down(h, f)
    t4, loose4 = thermal(b4, a4, s * f, 60.0, 36.0, 200)
    h = h + up(t4 - b4, f, (nz, nx)) * allow
    loose = np.maximum(up(loose4, f, (nz, nx)), 0.0) * allow
    log("talus: up to %.1f m deep" % loose.max())

    # The foot: what came down over the ages lies against it as an apron,
    # concave, going over into the plain (not a rim round the mountain).
    # Not in the city; the terrain tool gives what is built its ground back.
    r_city = np.sqrt(X * X + Z * Z)
    spread = blur(np.maximum(h - ground, 0.0), 25, 3)
    apron = ground + 0.55 * spread * smoothstep(0.0, 4.0, spread) - 1.0
    out = (r_city > city + 60.0) & (relief < 200.0)
    lift = np.where(out, np.maximum(apron - h, 0.0), 0.0) * smoothstep(city + 60.0, city + 300.0, r_city)
    h = h + lift
    # Where the mountain mesh met the plain it had a crease all round: the
    # lowest few tens of metres are smoothed over some 40 m.
    above = h - ground
    band = (1.0 - smoothstep(20.0, 90.0, above)) * smoothstep(0.5, 3.0, above) * out * smoothstep(city + 60.0, city + 300.0, r_city)
    h = h + (np.maximum(blur(h, 10, 2), ground) - h) * band * 0.85
    log("apron: up to %.0f m at the foot" % lift.max())
    # Scree shows where stone lies deep enough, on slopes it can lie on.
    sl, gx, gz = slope_of(h, s)
    scree = smoothstep(0.25, 2.0, blur(loose, 2, 2)) * (1.0 - smoothstep(0.9, 1.2, sl)) * allow

    # 5. Snow, worked out on the ground smoothed over some 10 m.
    hs = blur(h, 2)
    sl, gx, gz = slope_of(hs, s)
    nrm = np.sqrt(gx * gx + gz * gz + 1.0)
    # Turned from the sun (the normal's level part against the sun's).
    away = np.clip((gx * sun[0] + gz * sun[1]) / nrm / 0.6, -1.0, 1.0)
    line = snow_line + 160.0 * fbm(X / 1500.0, Z / 1500.0, 41, 2) - 110.0 * away
    high = smoothstep(line - 50.0, line + 140.0, hs)
    # Snow holds on steeper ground the higher it is.
    hold_t = 1.15 + 1.0 * smoothstep(line, line + 900.0, hs)
    hold = 1.0 - smoothstep(hold_t, hold_t + 0.4, sl)
    hollow = blur(hs, 8) - hs
    couloir = smoothstep(0.5, 4.0, hollow) * smoothstep(line - 250.0, line, hs) * (1.0 - smoothstep(1.8, 2.6, sl))
    snow = np.clip(high * hold + couloir, 0.0, 1.0) * smoothstep(0.0, 0.2, allow + 0.1)
    snow = blur(snow, 2, 2)
    log("snow")

    log("done: heights %.0f..%.0f, moved %.1f m on average" % (h.min(), h.max(), np.abs(h - base)[allow > 0.1].mean()))
    if box:
        base, ground, X, Z, nz, nx = full
        def laid(part, outside):
            out = outside.copy()
            out[j0:j1, i0:i1] = part
            return out
        h = laid(h, base)
        scree = laid(scree, np.zeros_like(base))
        snow = laid(snow, np.zeros_like(base))

    # 6. The fields round the city (when the tool asks: "fields" in the
    # header): hills over the plain, valleys along its streams, marshes in
    # the low ground by them. Laid over what the mountain made (the higher
    # of the two), so the mountain is as it was.
    marsh = np.zeros_like(h)
    pools = np.zeros_like(h)
    if hdr.get("fields"):
        fh, marsh, pools = fields(hdr, X, Z, ground, load("water"), load("built_dist"), s, rng)
        h = np.maximum(h, fh)
        scree *= 1.0 - smoothstep(0.0, 0.3, marsh)

    for name, a in (("eroded", h), ("scree", scree), ("snow", snow), ("marsh", marsh), ("pools", pools)):
        a.astype("<f4").tofile(os.path.join(d, name + ".f32"))


def distance(mask, s, reach):
    """Metres from each sample to the nearest one in `mask`, up to `reach`
    (an eight-way chamfer, grown a step at a time)."""
    d = np.where(mask, 0.0, np.inf)
    diag = s * np.sqrt(2.0)
    for _ in range(int(reach / s) + 1):
        nd = d.copy()
        for dz, dx, step in ((1, 0, s), (-1, 0, s), (0, 1, s), (0, -1, s),
                             (1, 1, diag), (1, -1, diag), (-1, 1, diag), (-1, -1, diag)):
            nd = np.minimum(nd, shifted(d, dz, dx, np.inf) + step)
        if np.array_equal(nd, d):
            break
        d = nd
    return np.minimum(d, reach)


def fields(hdr, X, Z, ground, water, built_dist, s, rng):
    """The fields' relief: returns heights, marsh (0..1) and pools (0/1).

    - Hills to some 30 m, broad swells with ridges and knolls on them, from
      a few hundred metres out from the city wall (the land round the wall
      is left level) to the edge of the grid, where they fade out over
      FADE m to the plain beyond.
    - The streams keep their beds: the hills fall to them in valleys some
      hundreds of metres across.
    - Weathered a little (the stream power of step 1, gentler): gullies and
      dells, no crags.
    - Marshes: in stretches of the low ground by the streams, away from
      anything built: wet hummocks half a metre above the plain, with
      shallow pools (pools: water stands 0.1 m deep over them)."""
    nz, nx = ground.shape
    city = hdr.get("city", 478.0)
    fade = 600.0
    x_lo, z_lo = hdr["x0"], hdr["z0"]
    x_hi, z_hi = x_lo + (nx - 1) * s, z_lo + (nz - 1) * s
    r = np.sqrt(X * X + Z * Z)
    edge = np.minimum(np.minimum(X - x_lo, x_hi - X), np.minimum(Z - z_lo, z_hi - Z))
    zone = smoothstep(city + 60.0, city + 450.0, r) * smoothstep(0.0, fade, edge)

    # Distance to the streams, at 8 m (the valleys are wide).
    f = 4
    w8 = down(water, f) > 0.05
    dw = up(distance(w8, s * f, 400.0), f, (nz, nx))
    log("fields: streams found on %.1f%% of the grid" % (100.0 * (water > 0.5).mean()))

    broad = smoothstep(-0.35, 0.35, fbm(X / 900.0, Z / 900.0, 61, 3))
    crest = ridged(X / 430.0, Z / 430.0, 62, 3)
    knolls = np.maximum(fbm(X / 170.0, Z / 170.0, 63, 3), -0.2)
    hills = 40.0 * broad ** 1.3 * (0.45 + 0.55 * crest) + 11.0 * knolls * (0.3 + 0.7 * broad) + 1.5 * fbm(X / 50.0, Z / 50.0, 64, 2)
    valley = smoothstep(12.0, 260.0, dw) ** 0.85
    # What is built stands in a broad vale, not a pit: the hills ease down
    # to it from well off (the terrain tool then gives it its ground back).
    vale = smoothstep(15.0, 140.0, built_dist) ** 0.7
    hills = np.maximum(hills, 0.0) * valley * vale * zone

    # Weathered: the water off the hills cuts dells down to the valleys.
    b8 = down(ground + hills, f)
    fixed = down(hills, f) < 1.0
    fixed[0, :] = fixed[-1, :] = True
    fixed[:, 0] = fixed[:, -1] = True
    e8, _ = stream_power(b8, fixed, s * f, iters=60, k=5e-3, m=0.45, diff=0.05, rng=rng)
    hills = np.maximum(hills + up(e8 - b8, f, (nz, nx)) * (hills > 0.5), 0.0)
    hills = blur(hills, 1, 1)
    log("fields: hills up to %.0f m, dells cut up to %.0f m" % (hills.max(), (b8 - e8).max()))

    # Marshes: low ground near the streams, in stretches (not all along
    # them), away from what is built, where the hills have not risen.
    near = 1.0 - smoothstep(10.0, 180.0, dw)
    stretch = smoothstep(-0.12, 0.15, fbm(X / 520.0 + 3.0, Z / 520.0, 65, 2))
    # (Clear of where the terrain tool gives what is built its ground back,
    # some 50 m round it, so that the marsh never meets the plain there.)
    marsh = near * stretch * smoothstep(55.0, 95.0, built_dist) * (1.0 - smoothstep(0.5, 2.5, hills))
    marsh *= smoothstep(city + 250.0, city + 450.0, r) * smoothstep(0.0, fade, edge)
    marsh = blur(np.clip(marsh * 1.6, 0.0, 1.0), 2, 2)
    hummock = 0.55 + 0.22 * fbm(X / 9.0, Z / 9.0, 66, 2)
    pool_n = fbm(X / 38.0, Z / 38.0, 67, 3) + 0.25 * fbm(X / 11.0, Z / 11.0, 68, 2)
    # Pools: basins in the wet ground, their beds 0.22 m over the plain
    # (the water stands at 0.43), their sides sloping up into the hummocks.
    depth = smoothstep(0.02, 0.22, pool_n) * smoothstep(0.55, 0.8, marsh)
    wet = hummock - (hummock - 0.22) * depth
    pools = (depth > 0.35).astype(np.float64)
    # The fields stand a little over the plain everywhere in the zone, so
    # that the plain (drawn the same) shows only by what is built, where
    # the two meet unseen.
    floor = 0.4 * smoothstep(0.05, 0.3, zone)
    fh = ground + np.maximum(np.maximum(hills, floor), marsh * wet + (1.0 - marsh) * np.maximum(hills, floor))
    log("fields: marsh on %.1f%% of the grid, pools on %.2f%%" % (100.0 * (marsh > 0.5).mean(), 100.0 * pools.mean()))
    return fh, marsh, pools


if __name__ == "__main__":
    main(sys.argv[1])
