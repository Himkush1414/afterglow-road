"""Terrain stages in run order. Every number comes from the sketch; the
functions are pure in (x, z) so a crop gives the same values as the full map."""
import math

import numpy as np
from numpy.lib.stride_tricks import sliding_window_view

from . import geometry, lakeshape, massif, noise
from .grid import Grid
from .pipeline import stage

# Seed offsets of the noise fields, so no two fields share a stream.
SEED_COAST_WEST = 101
SEED_COAST_SOUTH = 102
SEED_FBM = 201
SEED_RIDGED = 301

# Noise amplitudes are evaluated on this map-aligned grid, then blurred and
# interpolated, so a crop gets exactly the values of the full map.
AMP_CELL_M = 8.0
RIDGED_OCTAVES = 4
LAKE_OUTLINE_VERTICES = 64
# Width of the strip at the water line where a rim rises to its height.
RIM_RISE_M = 3.0
# Where a rim meets a lower lake it ends in a bank of this rise per metre.
RIM_END_SLOPE = 0.35
EROSION_RATE = 0.5  # share of the largest excess moved per iteration


def smoothstep(e0, e1, v):
    """0 at e0, 1 at e1, cubic between (e0 > e1 gives the falling edge)."""
    t = np.clip((v - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def ramp(x, z, r):
    """Stage 1: h0 + kx*x + kz*(z_ref - z)."""
    return r["h0"] + r["kx"] * x + r["kz"] * (r["z_ref"] - z)


def bump(x, z, b):
    """One compact bump: h*(1 - (d/r)^2)^2 for d < r, else exactly 0."""
    q = ((x - b["x"]) ** 2 + (z - b["z"]) ** 2) / (b["r"] * b["r"])
    return b["h"] * np.where(q < 1.0, (1.0 - q) ** 2, 0.0)


def bumps(x, z, items):
    total = np.zeros(np.broadcast(x, z).shape)
    for b in items:
        total = total + bump(x, z, b)
    return total


@stage("ramp")
def _stage_ramp(ctx):
    ctx.layers["height"] += ramp(ctx.x, ctx.z, ctx.sketch["ramp"])


@stage("bumps")
def _stage_bumps(ctx):
    ctx.layers["height"] += bumps(ctx.x, ctx.z, ctx.sketch["bumps"])
    h = ctx.layers["height"]
    for j in range(0, len(h), 256):  # strips keep the memory for the noise low
        s = slice(j, j + 256)
        h[s] = forms(h[s], ctx.x[s], ctx.z[s], ctx.sketch, ctx.seed, ctx.noise)


def coast_distance(x, z, c, seed, with_noise):
    """Distance inland from the nearer coast (west line x_c(z), south line
    z_c(x)); negative at sea."""
    w, s = c["west"], c["south"]
    xc = w["base"] + (w["amp"] * noise.value1(z, w["wavelength"], seed + SEED_COAST_WEST) if with_noise else 0.0)
    zc = s["base"] + (s["amp"] * noise.value1(x, s["wavelength"], seed + SEED_COAST_SOUTH) if with_noise else 0.0)
    return np.minimum(x - xc, zc - z)


def coast(h, d, c):
    """Stage 3: blends land down to the shore height over blend_m inland and
    slopes the sea floor down seaward, never below sea_min_h."""
    k = smoothstep(0.0, c["blend_m"], d)
    land = h * k + c["shore_h"] * (1.0 - k)
    sea = np.maximum(c["shore_h"] + c["sea_slope"] * d, c["sea_min_h"])
    return np.where(d >= 0.0, land, sea)


@stage("coast")
def _stage_coast(ctx):
    c = ctx.sketch["coast"]
    d = coast_distance(ctx.x, ctx.z, c, ctx.seed, ctx.noise)
    ctx.layers["height"] = coast(ctx.layers["height"], d, c)


def summits(h, x, z, sk, seed, with_noise=True):
    """Cuts the domes of the "summits" list to peaks: from the top the ground
    falls steeply and then ever less, along arms and hollows that run outwards,
    down to where it meets the dome again. The `keep` strips (a road on its
    shoulder, a ridge to the top) hold the height they had."""
    items = sk.get("summits", []) if with_noise else []
    if not items:
        return h
    h, x, z = np.array(h, dtype=np.float64), np.asarray(x), np.asarray(z)
    for i, s in enumerate(items):
        r = np.hypot(np.hypot(x - s["x"], z - s["z"]), s["round_m"]) - s["round_m"]
        fall = s["fall_m"] * (1.0 - np.exp(-r / s["reach_m"]))
        lo, hi = s["arm_share"]
        at = np.nonzero(h > s["top_m"] - fall * hi)  # the rest stays as it is
        if not len(at[0]):
            continue
        px, pz, r, fall = x[at], z[at], r[at], fall[at]
        away = s["arms_from_m"] / (r + s["round_m"]) + s["arms_wind"]  # noise by direction: arms from the top outwards
        n = noise.smooth_fbm((px - s["x"]) * away, (pz - s["z"]) * away, s["arms_m"], seed + 1501 + i, 3, 0.45)
        share = (lo + hi) / 2.0 + (hi - lo) / 2.0 * np.tanh(s["arm_gain"] * n)
        over = np.maximum(h[at] - s["top_m"] + fall * share, 0.0)
        over = over * over / (over + 12.0)
        for k in s["keep"]:
            d = geometry.points_polyline_distance(px, pz, geometry.catmull_rom(k["points"], k["step_m"]))
            d = d * (1.0 + k["rough"] * noise.smooth_fbm(px, pz, k["rough_m"], seed + 1601 + i, 3))
            over = over * smoothstep(k["inner_m"], k["outer_m"], d)
        h[at] -= over
    return h


def forms(h, x, z, sk, seed, with_noise=True):
    """Ridges, peaks, clefts and bowls on the ground of ramp and bumps."""
    h = summits(h + massif.ridges(x, z, sk, seed), x, z, sk, seed, with_noise)
    return massif.cuts(h, x, z, sk, seed)


def macro(x, z, sk, seed, with_noise):
    """Stages 1-3 as one pure function (used where a stage needs the terrain
    outside its own grid)."""
    h = forms(ramp(x, z, sk["ramp"]) + bumps(x, z, sk["bumps"]), x, z, sk, seed, with_noise)
    return coast(h, coast_distance(x, z, sk["coast"], seed, with_noise), sk["coast"])


def _box(a, w, axis):
    """Mean over w samples centred on each sample (valid part only); the same
    summation order for every output, so crops match bit for bit."""
    return sliding_window_view(a, w, axis=axis).mean(axis=-1)


def amplitude_maps(sk, grid, seed, tables=None):
    """Amplitudes per biome (metres), blended over the borders, at the grid
    samples; by default those of the fBm and of the ridged noise."""
    from . import biome  # biome imports this module

    n = sk["noise"]
    cs = AMP_CELL_M
    half = int(math.ceil(n["blend_m"] / 2.0 / cs))
    w = 2 * half + 1
    pad = half + 2  # one more cell for the slope, one for interpolation
    i0 = int(math.floor(grid.x0 / cs)) - pad
    j0 = int(math.floor(grid.z0 / cs)) - pad
    i1 = int(math.ceil((grid.x0 + (grid.nx - 1) * grid.sample_m) / cs)) + pad
    j1 = int(math.ceil((grid.z0 + (grid.nz - 1) * grid.sample_m) / cs)) + pad
    cg = Grid(i0 * cs, j0 * cs, cs, i1 - i0 + 1, j1 - j0 + 1)
    cx, cz = cg.coords()
    ids = biome.classify(sk, cg, macro(cx, cz, sk, seed, True), seed, True)
    by_name = biome.names(sk)
    out = []
    for table in tables or (n["amplitude"], n["ridged"]["amplitude"]):
        a = np.zeros(ids.shape)
        for bid, name in by_name.items():
            a[ids == bid] = float(table.get(name, 0.0))
        a = _box(_box(a, w, 0), w, 1)  # cell (j, i) of a = coarse cell (j + half, i + half)
        ox, oz = cg.x0 + half * cs, cg.z0 + half * cs
        x, z = grid.coords()
        fx, fz = (x - ox) / cs, (z - oz) / cs
        ix, iz = np.floor(fx).astype(np.int64), np.floor(fz).astype(np.int64)
        tx, tz = fx - ix, fz - iz
        v = (a[iz, ix] * (1 - tx) + a[iz, ix + 1] * tx) * (1 - tz) + (a[iz + 1, ix] * (1 - tx) + a[iz + 1, ix + 1] * tx) * tz
        out.append(v)
    return out


def corridor_distance(sk, grid):
    """Distance to the nearest corridor (centre lines, lots, the vista strip,
    the edge bands), capped at the mask's outer distance; 0 inside."""
    c = sk["corridor"]
    cap = float(c["d1"])
    x, z = grid.coords()
    d = np.full(x.shape, cap)
    for line in sk.get("lines", []):
        d = np.minimum(d, geometry.polyline_distance(grid, geometry.catmull_rom(line["points"]), cap))
    radii = c.get("poi_r_m", {})
    for p in sk.get("pois", []):
        r = radii.get(p["id"], radii.get("default"))
        if r is not None:
            d = np.minimum(d, geometry.disc_distance(x, z, p["x"], p["z"], r))
    for disc in c.get("discs", []):
        d = np.minimum(d, geometry.disc_distance(x, z, disc["x"], disc["z"], disc["r"]))
    v = sk.get("vista")
    if v:
        d = np.minimum(d, geometry.strip_distance(x, z, v["from"], v["bearing_deg"], v["length_m"], v["width_m"]))
    sc = sk.get("scarp")
    if sc:
        size = sk["size_m"]
        edge = {"north": z, "south": size - z, "west": x, "east": size - x}
        for e in sc["edges"]:
            d = np.minimum(d, np.maximum(edge[e] - sc["band_m"], 0.0))
        nearest = np.minimum.reduce(list(edge.values()))
        d = np.minimum(d, np.maximum(nearest - sc["noise_free_m"], 0.0))
    return d


@stage("noise")
def _stage_noise(ctx):
    """Stage 4: biome-weighted fBm plus ridged noise, masked to zero along
    the corridors and tapered away from them."""
    if not ctx.noise:
        return
    sk, n = ctx.sketch, ctx.sketch["noise"]
    a_fbm, a_ridged = amplitude_maps(sk, ctx.grid, ctx.seed)
    c = sk["corridor"]
    mask = smoothstep(c["d0"], c["d1"], corridor_distance(sk, ctx.grid))
    # "kind": "gradient" has no square pattern; without it the older value noise
    smooth = n.get("kind") == "gradient"
    fbm, ridged = (noise.smooth_fbm, noise.smooth_ridged) if smooth else (noise.fbm, noise.ridged)
    f = fbm(ctx.x, ctx.z, n["wavelength"], ctx.seed + SEED_FBM, n["octaves"], n["gain"], n["lacunarity"])
    add = a_fbm * f
    if np.any(a_ridged > 0.0):
        r = n["ridged"]
        add = add + a_ridged * ridged(
            ctx.x, ctx.z, r["wavelength"], ctx.seed + SEED_RIDGED, RIDGED_OCTAVES, n["gain"], n["lacunarity"]
        )
    add *= mask
    ctx.layers["noise"] = add
    ctx.layers["height"] += add


def scarp(x, z, sc, size_m):
    """Stage 5: height_m * smoothstep(band_m, full_at_m, d_edge), d_edge being
    the distance to the nearest of the listed map edges."""
    edge = {"north": z, "south": size_m - z, "west": x, "east": size_m - x}
    d = np.minimum.reduce([np.broadcast_to(edge[e], np.broadcast(x, z).shape) for e in sc["edges"]])
    return sc["height_m"] * smoothstep(sc["band_m"], sc["full_at_m"], d)


@stage("scarp")
def _stage_scarp(ctx):
    ctx.layers["height"] += scarp(ctx.x, ctx.z, ctx.sketch["scarp"], ctx.sketch["size_m"])


def lake_basin(h, x, z, lk):
    """Stage 6: inside the outline the bed is level - max_depth*(1 - rho^2);
    outside, the terrain blends from the water level over shore_blend_m."""
    if lakeshape.shaped(lk):
        return _shaped_basin(h, x, z, lk)
    rho, d = geometry.lake_rho(x, z, lk), geometry.lake_edge_distance(x, z, lk)
    t = smoothstep(0.0, lk["shore_blend_m"], d)
    shore = lk["level"] * (1.0 - t) + h * t
    bed = lk["level"] - lk["max_depth"] * (1.0 - rho * rho)
    return np.where(rho < 1.0, bed, shore)


def _shaped_basin(h, x, z, lk):
    """The basin of an irregular lake: the bed of its "bed" group, and a shore
    that is a steep bank here and a flat beach there."""
    lo, hi = (float(v) * lk["shore_blend_m"] for v in lk["shore"]["blend_share"])
    sd = lakeshape.signed_distance(x, z, lk)
    at = np.nonzero(sd < hi)
    h = np.array(h, dtype=np.float64)
    d, px, pz = np.abs(sd[at]), np.asarray(x)[at], np.asarray(z)[at]
    steep = noise.smooth_fbm(px, pz, lk["shore"]["blend_wavelength"], lk["shore"]["seed"] + lakeshape.SEED + 5, 2)
    t = smoothstep(0.0, lo + (hi - lo) * (0.5 + 0.5 * np.clip(1.8 * steep, -1.0, 1.0)), d)
    shore = lk["level"] * (1.0 - t) + h[at] * t
    h[at] = np.where(sd[at] < 0.0, lk["level"] - lakeshape.bed_depth(px, pz, lk, d), shore)
    return h


@stage("lake")
def _stage_lake(ctx):
    sk = ctx.sketch
    for lk in geometry.lakes(sk):
        ctx.layers["height"] = lake_basin(ctx.layers["height"], ctx.x, ctx.z, lk)
        outline = geometry.lake_outline(lk, LAKE_OUTLINE_VERTICES)
        ctx.water.setdefault("lakes", []).append(
            {"id": lk["id"], "level": float(lk["level"]), "polygon": [[round(float(px), 3), round(float(pz), 3)] for px, pz in outline]}
        )
    ctx.layers["height"] = massif.ledges(ctx.layers["height"], ctx.x, ctx.z, sk, ctx.seed)


WATER_KINDS = ("river", "stream")
FALL_RUN_M = 1.5  # how far a fall reaches forward
CREST_REACH_M = 40.0  # how far from the crest of a fall its banks are looked after
MIN_FALL_M = 0.3  # less is only a ripple
JOIN_REACH_M = 6.0  # a brook that ends this near to another one's water flows into it
JOIN_RUN_M = 40.0  # over this length it sinks to the other's level


def water_lines(sk):
    """Resampled water centre lines with width and depth per vertex. Lines
    that share a `chain` id ramp width and depth over their joint length. A line
    with "steps" gets a point at the crest and the foot of every fall."""
    lines = [ln for ln in sk.get("lines", []) if ln["kind"] in WATER_KINDS]
    pts = {ln["id"]: geometry.catmull_rom(ln["points"]) for ln in lines}
    falls = {}
    for ln in lines:
        pts[ln["id"]], falls[ln["id"]] = with_falls(pts[ln["id"]], ln.get("steps", []))
    arc = {k: np.concatenate([[0.0], np.cumsum(np.hypot(*np.diff(v, axis=0).T))]) for k, v in pts.items()}
    offset, total = {}, {}
    for ln in lines:
        ch = ln.get("chain", ln["id"])
        offset[ln["id"]] = total.get(ch, 0.0)
        total[ch] = total.get(ch, 0.0) + arc[ln["id"]][-1]
    out = []
    for ln in lines:
        f = (offset[ln["id"]] + arc[ln["id"]]) / max(total[ln.get("chain", ln["id"])], 1e-9)
        (w0, w1), (d0, d1) = ln["width_m"], ln["depth_m"]
        out.append({"line": ln, "pts": pts[ln["id"]], "width": w0 + (w1 - w0) * f, "depth": d0 + (d1 - d0) * f, "falls": falls[ln["id"]]})
    return out


def _arc(pts):
    return np.concatenate([[0.0], np.cumsum(np.hypot(*np.diff(pts, axis=0).T))])


def with_falls(pts, steps):
    """(points, falls) of a line whose "steps" = [{"from": [x, z], "to": [x, z],
    "count", "run_m"}] turn the way between two spots into `count` falls with
    level water between them. falls: [(crest, foot, end)] point indices, where
    `end` is the crest of the next fall (or the spot "to")."""
    if not steps:
        return pts, []
    arc = _arc(pts)

    def along(p):
        step = np.diff(pts, axis=0)
        t = np.clip(((np.asarray(p, dtype=np.float64) - pts[:-1]) * step).sum(1) / (step ** 2).sum(1), 0.0, 1.0)
        k = int(np.argmin(np.hypot(*(pts[:-1] + step * t[:, None] - p).T)))
        return float(arc[k] + t[k] * (arc[k + 1] - arc[k]))

    marks = []
    for st in steps:
        a, b, n = along(st["from"]), along(st["to"]), int(st["count"])
        run, tread = float(st.get("run_m", FALL_RUN_M)), (b - a) / n
        if tread <= run:
            raise ValueError(f"steps from {st['from']}: {n} falls do not fit into {b - a:.0f} m")
        marks += [(a + k * tread, a + k * tread + run, a + (k + 1) * tread) for k in range(n)]
    s = np.unique(np.round(np.concatenate([arc, np.array(marks).ravel()]), 6))
    out = np.column_stack([np.interp(s, arc, pts[:, 0]), np.interp(s, arc, pts[:, 1])])
    index = {v: i for i, v in enumerate(s)}
    return out, [tuple(index[round(v, 6)] for v in m) for m in marks]


def step_bed(bed, falls):
    """The bed of a line with falls. Falls that follow each other share the
    height between the first crest and the end of the last pool evenly, but a
    pool never lies higher than the land at its end."""
    out = bed.copy()
    first = 0
    for i, (_, _, end) in enumerate(falls):
        if i + 1 < len(falls) and falls[i + 1][0] == end:
            continue
        run = falls[first : i + 1]
        top, low, at = bed[run[0][0]], bed[end], bed[run[0][0]]
        for k, (crest, foot, stop) in enumerate(run):
            pool = min(bed[stop], top + (low - top) * (k + 1) / len(run))
            out[crest : foot + 1] = np.interp(np.arange(crest, foot + 1), [crest, foot], [at, pool])
            out[foot : stop + 1] = pool
            at = pool
        first = i + 1
    return np.minimum.accumulate(out)


def fall_records(falls, pts, level, width):
    """What the water file says about each fall: crest, direction, the water
    levels above and below, width."""
    out = []
    for crest, foot, _ in falls:
        d = pts[foot] - pts[crest]
        d = d / max(float(np.hypot(*d)), 1e-9)
        top, bottom = float(level[crest]), float(level[foot])
        if top - bottom >= MIN_FALL_M:
            out.append({"x": round(float(pts[crest][0]), 3), "z": round(float(pts[crest][1]), 3), "dir": [round(float(v), 4) for v in d], "top": round(top, 3), "bottom": round(bottom, 3), "width": round(float(width[crest]), 3)})
    return out


def centre_profile(sk, seed, with_noise, pts):
    """Terrain of stages 1-6 at centre-line points (stage-4 noise is zero
    there by the corridor rule)."""
    x, z = pts[:, 0], pts[:, 1]
    h = macro(x, z, sk, seed, with_noise) + scarp(x, z, sk["scarp"], sk["size_m"])
    for lk in geometry.lakes(sk):
        h = lake_basin(h, x, z, lk)
    return massif.ledges(h, x, z, sk, seed)


def source_level(sk, pts, start):
    """(level, how many of the first points lie in it) of the lake a line
    comes out of; (None, 0) for a spring."""
    for lk in geometry.lakes(sk):
        inside = geometry.lake_rho(pts[:, 0], pts[:, 1], lk) < 1.0
        if inside[0]:
            return float(lk["level"]), int(np.argmin(inside)) if not inside.all() else len(pts)
    return (float(sk["lake"]["level"]), 0) if start == "lake" else (None, 0)


def river_bed(terrain, depth, level=None, in_lake=0, freeboard=0.0):
    """Running minimum of terrain - depth, so the water never flows uphill,
    with the water `freeboard` below the banks. Out of a lake it starts at the
    lake's `level` and keeps it for the `in_lake` points that lie in the lake,
    however deep that is."""
    bed = terrain - freeboard - depth
    if level is None:
        return np.minimum.accumulate(bed)
    bed[:in_lake] = level - depth[:in_lake]
    return np.minimum(np.minimum.accumulate(bed), level - depth[0])


def joined_level(pts, lines):
    """Level of the first of `lines` (as water_beds makes them) whose water
    the line ends in, else None."""
    for r in lines:
        d = np.hypot(*(r["pts"] - pts[-1]).T)
        k = int(np.argmin(d))
        if d[k] <= r["width"][k] / 2.0 + JOIN_REACH_M:
            return float(r["level"][k])
    return None


def join_bed(bed, depth, pts, level):
    """Lets the last JOIN_RUN_M of a bed sink to the water it ends in."""
    arc = _arc(pts)
    t = smoothstep(arc[-1] - JOIN_RUN_M, arc[-1], arc)
    return np.minimum.accumulate(np.minimum(bed, bed * (1.0 - t) + (level - depth) * t))


def water_level(bed, depth):
    """Water surface: running minimum of bed + depth, so it never rises
    downstream even where the bed is flat and the depth grows."""
    return np.minimum.accumulate(bed + depth)


def water_beds(sk, seed, with_noise):
    """The water lines with the land, the bed and the water level per vertex.
    A line can come out of a lake, end in a lake, or end in a line that stands
    before it in the sketch."""
    out = []
    for wl in water_lines(sk):
        pts, depth = wl["pts"], wl["depth"]
        terrain = centre_profile(sk, seed, with_noise, pts)
        source, in_lake = source_level(sk, pts, wl["line"].get("start"))
        bed = river_bed(terrain, depth, source, in_lake, float(sk["rivers"].get("freeboard_m", 0.0)))
        other = joined_level(pts, out)
        if other is not None:
            bed = join_bed(bed, depth, pts, other)
        bed = step_bed(bed, wl["falls"])
        level = np.maximum(water_level(bed, depth), mouth_level(sk, pts, False))
        out.append(dict(wl, terrain=terrain, bed=bed, level=level))
    return out


def carve(h, d, bed, width, surface, cfg, valley):
    """Valley (rivers), then a flat bed to half the width and banks at bank_deg."""
    if valley:
        low = cfg["valley_depth_m"] * smoothstep(cfg["valley_m"], width / 2.0, d)
        h = np.maximum(h - low, np.minimum(h, surface))
    chan = bed + np.maximum(d - width / 2.0, 0.0) * math.tan(math.radians(cfg["bank_deg"]))
    return np.minimum(h, chan)


def hold_crests(x, z, pts, falls, d, seg, t):
    """The land beside and behind the crest of a fall belongs to the water
    above it: without this the banks of the deep bed below would cut the crest
    away and let a lake behind it run dry. Changes d, seg and t in place."""
    arc = _arc(pts)
    for crest, foot, _ in reversed(falls):
        ux, uz = (pts[foot] - pts[crest]) / max(float(np.hypot(*(pts[foot] - pts[crest]))), 1e-9)
        rx, rz = x - pts[crest, 0], z - pts[crest, 1]
        gone = np.hypot(rx, rz)
        below = (seg >= crest) & (arc[np.maximum(seg, 0)] < arc[crest] + CREST_REACH_M)
        hit = below & (rx * ux + rz * uz < 0.0) & (gone < CREST_REACH_M)
        d[hit], seg[hit], t[hit] = gone[hit], max(crest - 1, 0), 1.0 if crest else 0.0


def lake_rim(h, x, z, lk, channel, others=()):
    """Raises the ground outside a lake with a `rim` so the water has a bank
    all round: height_m above the level within a few steps, flat for width_m,
    then falling by `slope` (rise per metre) to the ground that was there.
    `channel` (the river beds and their banks) stays open, and so do the
    `others`: the bank of a lake never fills one that lies lower."""
    rim = lk["rim"]
    d = geometry.lake_edge_distance(x, z, lk)
    top = lk["level"] + rim["height_m"] * smoothstep(0.0, RIM_RISE_M, d) - rim["slope"] * np.maximum(d - rim["width_m"], 0.0)
    outside = geometry.lake_rho(x, z, lk) >= 1.0
    for other in others:
        if other["level"] >= lk["level"]:
            continue
        bank = other["level"] + rim["height_m"] + RIM_END_SLOPE * geometry.lake_edge_distance(x, z, other)
        top = np.minimum(top, bank)
        outside &= geometry.lake_rho(x, z, other) >= 1.0
    return np.where(outside, np.maximum(h, np.minimum(top, channel)), h)


def mouth_level(sk, pts, rim_only=True):
    """Level of the lake (with a rim) that a line ends in, else minus infinity."""
    for lk in geometry.lakes(sk):
        if ("rim" in lk or not rim_only) and geometry.lake_rho(pts[-1, 0], pts[-1, 1], lk) < 1.0:
            return float(lk["level"])
    return -np.inf


@stage("rivers")
def _stage_rivers(ctx):
    sk, cfg = ctx.sketch, ctx.sketch["rivers"]
    tan_b = math.tan(math.radians(cfg["bank_deg"]))
    channel = np.full_like(ctx.layers["height"], np.inf)
    for wl in water_beds(sk, ctx.seed, ctx.noise):
        ln, pts, bed, level = wl["line"], wl["pts"], wl["bed"], wl["level"]
        valley = ln["kind"] == "river"
        reach = max(cfg["valley_m"] if valley else 0.0, wl["width"].max() / 2.0 + cfg["max_incision_m"] / tan_b)
        d, seg, t = geometry.polyline_nearest(ctx.grid, pts, reach)
        hold_crests(ctx.x, ctx.z, pts, wl["falls"], d, seg, t)
        near = seg >= 0
        if near.any():
            k, tt = seg[near], t[near]

            def at(v, k=k, tt=tt):
                return v[k] * (1.0 - tt) + v[k + 1] * tt

            h = ctx.layers["height"]
            mouth = mouth_level(sk, pts)  # a river does not cut its valley below the lake it ends in
            cut_bed, surface = np.maximum(bed, mouth - wl["depth"]), np.maximum(level, mouth)
            h[near] = carve(h[near], d[near], at(cut_bed), at(wl["width"]), at(surface), cfg, valley)
            bank = at(cut_bed) + np.maximum(d[near] - at(wl["width"]) / 2.0, 0.0) * tan_b
            channel[near] = np.minimum(channel[near], bank)
        ctx.water.setdefault("rivers", []).append(
            {
                "id": ln["id"],
                "kind": ln["kind"],
                "centre": np.round(pts, 3).tolist(),
                "width": np.round(wl["width"], 3).tolist(),
                "level": np.round(level, 3).tolist(),
                "max_incision_m": round(float((wl["terrain"] - wl["depth"] - bed).max()), 3),
                "end_terrain_m": round(float(wl["terrain"][-1]), 3),
                "falls": fall_records(wl["falls"], pts, level, wl["width"]),
            }
        )
    lakes = geometry.lakes(sk)
    for lk in lakes:
        if "rim" in lk:
            ctx.layers["height"] = lake_rim(ctx.layers["height"], ctx.x, ctx.z, lk, channel, [o for o in lakes if o is not lk])


def scarp_band(x, z, sc, size_m):
    """True inside the step-5 edge band (distance to a listed edge < band_m)."""
    edge = {"north": z, "south": size_m - z, "west": x, "east": size_m - x}
    d = np.minimum.reduce([np.broadcast_to(edge[e], np.broadcast(x, z).shape) for e in sc["edges"]])
    return d < sc["band_m"]


def thermal_erosion(h, sample_m, talus_deg, iterations, frozen):
    """4-neighbour thermal erosion; returns a new array. Material above the
    talus slope moves to lower neighbours; frozen cells never change."""
    h = np.array(h, dtype=np.float64)
    limit = math.tan(math.radians(talus_deg)) * sample_m
    live = ~frozen
    # (source slice, neighbour slice) for east, west, south, north
    pairs = [
        ((slice(None), slice(None, -1)), (slice(None), slice(1, None))),
        ((slice(None), slice(1, None)), (slice(None), slice(None, -1))),
        ((slice(None, -1), slice(None)), (slice(1, None), slice(None))),
        ((slice(1, None), slice(None)), (slice(None, -1), slice(None))),
    ]
    for _ in range(iterations):
        ex = []
        for src, dst in pairs:
            e = np.zeros_like(h)
            e[src] = np.maximum(h[src] - h[dst] - limit, 0.0) * (live[src] & live[dst])
            ex.append(e)
        total = ex[0] + ex[1] + ex[2] + ex[3]
        if not np.any(total > 0.0):
            break
        biggest = np.maximum(np.maximum(ex[0], ex[1]), np.maximum(ex[2], ex[3]))
        share = np.divide(EROSION_RATE * biggest, total, out=np.zeros_like(h), where=total > 0.0)
        new = h - EROSION_RATE * biggest
        for (src, dst), e in zip(pairs, ex):
            new[dst] += (e * share)[src]
        h = new
    return h


@stage("erosion")
def _stage_erosion(ctx):
    er, sk = ctx.sketch["erosion"], ctx.sketch
    frozen = scarp_band(ctx.x, ctx.z, sk["scarp"], sk["size_m"])
    ctx.layers["height"] = thermal_erosion(
        ctx.layers["height"], ctx.grid.sample_m, er["talus_deg"], er["iterations"], frozen
    )
