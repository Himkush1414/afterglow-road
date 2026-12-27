"""Stage 8b: land forms between the erosion and the ways: swells and
one-sided banks in the low ground; gullies and cliff bands with
ledges in the hills. The ways are cut in afterwards, so a swell or a bank
beside one becomes its cutting or its embankment. Places, waters and the
strip of the vista keep their ground. Pure in x and z like the other stages.
Without a "landform" group nothing changes."""
import math
import os
from concurrent.futures import ThreadPoolExecutor

import numpy as np

from . import geometry, massif, noise, openfield, stages
from .grid import Grid
from .pipeline import stage

SEED_SWELL, SEED_BANK, SEED_GULLY, SEED_STRATA = 1101, 1201, 1301, 1401
STRIP_ROWS = 64  # the forms are added in strips, a few side by side, to keep memory low


def on_coarse(grid, cell, fn):
    """fn(coarse grid) on a map-aligned grid of `cell` metres, interpolated at
    the samples of `grid`: for distances, which change slowly. A crop gets the
    values of the full map."""
    i0, j0 = int(math.floor(grid.x0 / cell)) - 1, int(math.floor(grid.z0 / cell)) - 1
    i1 = int(math.ceil((grid.x0 + (grid.nx - 1) * grid.sample_m) / cell)) + 2
    j1 = int(math.ceil((grid.z0 + (grid.nz - 1) * grid.sample_m) / cell)) + 2
    cg = Grid(i0 * cell, j0 * cell, cell, i1 - i0, j1 - j0)
    a = fn(cg)
    fx = (grid.x0 + np.arange(grid.nx) * grid.sample_m - cg.x0) / cell
    fz = (grid.z0 + np.arange(grid.nz) * grid.sample_m - cg.z0) / cell
    ix, iz = np.floor(fx).astype(np.int64), np.floor(fz).astype(np.int64)
    tx, tz = (fx - ix)[None, :], (fz - iz)[:, None]
    top = a[iz][:, ix] * (1 - tx) + a[iz][:, ix + 1] * tx
    low = a[iz + 1][:, ix] * (1 - tx) + a[iz + 1][:, ix + 1] * tx
    return (top * (1 - tz) + low * tz).astype(np.float32)


def way_distance(sk, cap):
    def fn(g):
        out = np.full((g.nz, g.nx), float(cap))
        for ln in sk.get("lines", []):
            if ln["kind"] not in stages.WATER_KINDS:
                out = np.minimum(out, geometry.polyline_distance(g, geometry.catmull_rom(ln["points"]), cap))
        return out

    return fn


def keep_distance(sk, cfg, cap):
    """Distance to what keeps its ground: places, waters, the vista strip."""

    def fn(g):
        x, z = g.coords()
        out = np.full((g.nz, g.nx), float(cap))
        radii = cfg["poi_r_m"]
        discs = [(p["x"], p["z"], float(radii.get(p["id"], radii["default"]))) for p in sk.get("pois", [])]
        discs += [(d["x"], d["z"], float(d["r"])) for d in sk["corridor"].get("discs", [])]
        for cx, cz, r in discs:
            if r >= 0.0:
                out = np.minimum(out, geometry.disc_distance(x, z, cx, cz, r))
        for wl in stages.water_lines(sk):
            half = float(wl["width"].max()) / 2.0
            d = geometry.polyline_distance(g, wl["pts"], cap + half) - half
            out = np.minimum(out, np.maximum(d, 0.0))
        for lk in geometry.lakes(sk):
            inside = geometry.lakes_rho(x, z, [lk]) < 1.0
            out = np.minimum(out, np.where(inside, 0.0, geometry.lakes_edge_distance(x, z, [lk])))
        v = sk.get("vista")
        if v:
            out = np.minimum(out, geometry.strip_distance(x, z, v["from"], v["bearing_deg"], v["length_m"], v["width_m"]))
        return out

    return fn


def edge_distance(ctx):
    """Distance inside the band that the edge scarp of the map takes."""
    sk = ctx.sketch
    sc, size = sk["scarp"], sk["size_m"]
    near = np.minimum.reduce([ctx.x, size - ctx.x, ctx.z, size - ctx.z])
    edge = {"north": ctx.z, "south": size - ctx.z, "west": ctx.x, "east": size - ctx.x}
    for e in sc["edges"]:
        near = np.minimum(near, edge[e] - sc["band_m"])
    return np.maximum(near, 0.0)


def macro_slope(sk, x, z, seed):
    """(d/dx, d/dz) of the ground before the noise, over 8 m."""
    e = 4.0

    def f(px, pz):
        return stages.forms(stages.ramp(px, pz, sk["ramp"]) + stages.bumps(px, pz, sk["bumps"]), px, pz, sk, seed)

    return (f(x + e, z) - f(x - e, z)) / (2.0 * e), (f(x, z + e) - f(x, z - e)) / (2.0 * e)


def banks(x, z, cfg, seed):
    """Steps along the contours of a noise field: the ground rises by a few
    metres within `width_m` and falls back over `back_m`, so that one side is
    level and the other a raised bank. They start and stop along the way."""
    out = 0.0
    for k in range(int(cfg["layers"])):
        s = seed + SEED_BANK + 97 * k
        v, gx, gz = 0.0, 0.0, 0.0
        for a, (n, nx, nz) in zip((1.0, cfg["wiggle"]), noise.octaves(x, z, cfg["wavelength"], s, 2, 3.0)):
            v, gx, gz = v + a * n, gx + a * nx, gz + a * nz
        d = v / np.maximum(np.hypot(gx, gz), 0.25 / cfg["wavelength"])
        run = noise.gradient2(x, z, cfg["run_m"], s + 31)[0]
        run = stages.smoothstep(cfg["from"], cfg["from"] + 0.35, run)
        size = 0.5 + 0.5 * np.clip(noise.gradient2(x, z, 2.7 * cfg["run_m"], s + 47)[0], -1.0, 1.0)
        lo, hi = cfg["height_m"]
        w = cfg["width_m"]
        up = np.where(d <= 0.0, 0.0, stages.smoothstep(0.0, w, d) * np.exp(-np.maximum(d - w, 0.0) / cfg["back_m"]))
        out = out + (lo + (hi - lo) * size) * run * up
    return out


def gullies(x, z, gx, gz, cfg, seed, room):
    """Gullies and spurs that run down the slope (gx, gz): in jittered cells
    lie stripes along the fall line, blended by distance; each octave also
    follows the slope of the ones before, so gullies branch. `room(length)` is
    the share allowed where a stripe of that length would be too near to
    something. Lowers the ground only."""
    out = np.zeros_like(x)
    length, amp = float(cfg["length_m"]), float(cfg["depth_m"])
    for o in range(int(cfg["octaves"])):
        s = seed + SEED_GULLY + 211 * o
        g = np.hypot(gx, gz)
        share = stages.smoothstep(cfg["slope"][0], cfg["slope"][1], g) * room(length)
        inv = 1.0 / np.maximum(g, 1e-6)
        tx, tz = -gz * inv, gx * inv  # along the contour
        cell = 0.7 * length
        fx, fz = x / cell, z / cell
        ix, iz = np.floor(fx), np.floor(fz)
        c, sn, wt = 0.0, 0.0, 0.0
        for oi in (-1, 0, 1):
            for oj in (-1, 0, 1):
                ci, cj = (ix + oi).astype(np.int64), (iz + oj).astype(np.int64)
                jx = 0.5 + 0.4 * noise._lattice(ci, cj, s)
                jz = 0.5 + 0.4 * noise._lattice(ci, cj, s + 1)
                ex, ez = (fx - (ci + jx)) * cell, (fz - (cj + jz)) * cell
                w = np.maximum(np.exp(-2.0 * (ex * ex + ez * ez) / (cell * cell)) - 0.011, 0.0)
                phase = 2.0 * math.pi * (ex * tx + ez * tz) / length
                c, sn, wt = c + w * np.cos(phase), sn + w * np.sin(phase), wt + w
        wt = np.maximum(wt, 1e-9)
        c, sn = c / wt, sn / wt
        size = np.maximum(np.hypot(c, sn), 1e-6)
        k = np.minimum(2.0 * size, 1.0) / size
        out += amp * share * (c * k - 1.0)
        across = -amp * share * sn * k * 2.0 * math.pi / length
        gx, gz = gx + across * tx, gz + across * tz
        length, amp = length / 2.0, amp * float(cfg["gain"])
    return out


def strata(h, x, z, cfg, seed, keep):
    """Cliff bands: tilted, warped layers of uneven thickness; the low part of
    each is a ledge, the rest a face. `keep` is the share per sample."""
    dip, warp = cfg["dip"], cfg["warp"]
    q = h + dip[0] * x + dip[1] * z + warp["m"] * noise.smooth_fbm(x, z, warp["wavelength"], seed + SEED_STRATA, 2)
    thick = float(cfg["layer_m"])
    n = int(math.ceil((cfg["top_m"] + 4.0 * thick) / (thick * 0.55)))
    size = thick * (1.0 + 0.45 * noise._lattice(np.arange(n), np.zeros(n, dtype=np.int64), seed + SEED_STRATA + 7))
    edges = np.concatenate([[-2.0 * thick], -2.0 * thick + np.cumsum(size)])
    i = np.clip(np.searchsorted(edges, q, side="right") - 1, 0, n - 1)
    f = np.clip((q - edges[i]) / size[i], 0.0, 1.0)
    face, rise = float(cfg["face"]), float(cfg["rise"])
    g = np.where(f < 1.0 - face, f * (1.0 - rise) / (1.0 - face), (1.0 - rise) + (f - 1.0 + face) * rise / face)
    return keep * size[i] * (g - f)


@stage("headlands")
def _stage_headlands(ctx):
    ctx.layers["height"] = massif.headlands(ctx.layers["height"], ctx.x, ctx.z, ctx.sketch, ctx.seed)


@stage("landform")
def _stage_landform(ctx):
    cfg = ctx.sketch.get("landform")
    if not cfg or not ctx.noise:
        return
    sk, g = ctx.sketch, ctx.grid
    cap = float(cfg["mask"]["far_m"])
    cell = float(cfg["mask"]["cell_m"])
    d_way = on_coarse(g, cell, way_distance(sk, cap))
    d_keep = on_coarse(g, cell, keep_distance(sk, cfg["mask"], cap))
    d_edge = edge_distance(ctx)
    table = stages.amplitude_maps(sk, g, ctx.seed, [cfg["swell"]["amplitude"]])[0]
    low = float(sk.get("sea_level_y", 0.0))
    gx, gz = (on_coarse(g, cell, lambda cg, k=k: macro_slope(sk, *cg.coords(), ctx.seed)[k]) for k in (0, 1))
    h = ctx.layers["height"].copy()

    def work(j):
        s = slice(j, j + STRIP_ROWS)
        h[s] += _forms(ctx, cfg, h[s], ctx.x[s], ctx.z[s], d_way[s], np.minimum(d_keep[s], d_edge[s]), table[s], low, gx[s].astype(np.float64), gz[s].astype(np.float64))
        for f in sk.get("fields", []):
            h[s] = openfield.shape(h[s], ctx.x[s], ctx.z[s], f, ctx.seed, openfield.allowed(d_keep[s]))

    with ThreadPoolExecutor(max(min((os.cpu_count() or 2) // 2, 4), 1)) as pool:
        list(pool.map(work, range(0, g.nz, STRIP_ROWS)))
    ctx.layers["height"] = h


def _forms(ctx, cfg, h, x, z, d_way, d_keep, table, low, gx, gz):
    seed, S = ctx.seed, stages.smoothstep
    m = cfg["mask"]
    out = np.zeros_like(h)
    dry = S(low + 2.0, low + 10.0, h)
    # the low ground: right up to the ways, which cut through it
    free = S(m["clear_m"], m["full_m"], d_keep) * dry
    free = free * (m["way_share"] + (1.0 - m["way_share"]) * S(4.0, m["way_full_m"], d_way))
    sw = cfg["swell"]
    out += table * free * noise.smooth_fbm(x, z, sw["wavelength"], seed + SEED_SWELL, sw["octaves"], sw["gain"])
    unit = np.minimum(table / float(cfg["banks"]["full_at_m"]), 1.0)  # as rough as the swells
    out += unit * free * banks(x, z, cfg["banks"], seed)
    # the hills: the larger a form, the farther it stays from the ways
    near = np.minimum(d_way, d_keep)
    st, gu = cfg["strata"], cfg["gullies"]
    steep = np.hypot(gx, gz)
    if steep.max() > gu["slope"][0]:
        out += gullies(x, z, gx, gz, gu, seed, lambda length: S(0.05 * length, 0.6 * length, near) * dry)
    keep = S(st["above_m"][0], st["above_m"][1], h + out) * S(st["slope"][0], st["slope"][1], steep) * S(st["way_m"][0], st["way_m"][1], near)
    if keep.max() > 0.0:
        keep = keep * S(st["from"], st["from"] + 0.25, noise.smooth_fbm(x, z, st["patch_m"], seed + SEED_STRATA + 3, 2))
        out += strata(h + out, x, z, st, seed, keep)
    return out
