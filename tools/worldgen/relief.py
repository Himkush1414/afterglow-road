"""Stage 10b: small uneven ground between the ways, lots and waters: rolling
humps and hollows, and round pits. Everything that must stay as the earlier
stages made it (ways, lots, places, river banks, lake shores, turning
platforms, the edge scarp, ground close to sea level) keeps its height, and
the relief fades in beside it. Without a "relief" group nothing changes."""
import math

import numpy as np

from . import geometry, lots, noise, roadside, stages  # noqa: F401  (lots registers its stage before this one)
from .pipeline import stage

SEED_ROLL = 701
SEED_PIT = 751
STRIP_ROWS = 512  # the noise is added in strips to keep memory low


def fade(d, clear_m, full_m):
    """0 within clear_m of something level, 1 from full_m on."""
    return stages.smoothstep(clear_m, full_m, d)


def freedom(ctx, beside_ways=False):
    """0..1 per sample: how much of the relief the ground may take. With
    `beside_ways` the ways themselves do not hold it."""
    sk, cfg, g = ctx.sketch, ctx.sketch["relief"], ctx.grid
    clear, full = float(cfg["clear_m"]), float(cfg["full_m"])
    out = np.ones((g.nz, g.nx))
    for rec in [] if beside_ways else ctx.roads:
        d = geometry.polyline_distance(g, rec["points"], rec["core_m"] + full) - rec["core_m"]
        out = np.minimum(out, fade(d, clear, full))
    for wl in stages.water_lines(sk):
        half = float(wl["width"].max()) / 2.0
        bank = float(cfg["bank_m"])
        d = geometry.polyline_distance(g, wl["pts"], half + bank + full) - half - bank
        out = np.minimum(out, fade(d, clear, full))
    for lk in geometry.lakes(sk):
        inside = geometry.lakes_rho(ctx.x, ctx.z, [lk]) < 1.0
        d = np.where(inside, 0.0, geometry.lakes_edge_distance(ctx.x, ctx.z, [lk]))
        out = np.minimum(out, fade(d, clear, full))
    for lot in ctx.lots:
        win = lots._window_on(g, ctx.x, ctx.z, lot, full)
        if win is not None:
            out[win[0]] = np.minimum(out[win[0]], fade(win[1], clear, full))
    keep = cfg.get("flat_r_m", {})  # places that need more level ground around them
    discs = [(p["x"], p["z"], float(keep.get(p["id"], 0.0))) for p in sk.get("pois", [])]
    discs += [(p["centre"][0], p["centre"][1], p["radius_m"]) for p in ctx.platforms]
    for x, z, r in discs:
        win = window(g, x, z, r + full)
        if win is not None:
            out[win] = np.minimum(out[win], fade(geometry.disc_distance(ctx.x[win], ctx.z[win], x, z, r), clear, full))
    out[stages.scarp_band(ctx.x, ctx.z, sk["scarp"], sk["size_m"])] = 0.0
    low = float(sk.get("sea_level_y", 0.0))
    return out * stages.smoothstep(low + 2.0, low + 5.0, ctx.layers["height"])


def window(g, x, z, r):
    """Slices of the samples within r of a point's box, None when outside."""
    i0 = max(int(math.floor((x - r - g.x0) / g.sample_m)), 0)
    j0 = max(int(math.floor((z - r - g.z0) / g.sample_m)), 0)
    i1 = min(int(math.ceil((x + r - g.x0) / g.sample_m)) + 1, g.nx)
    j1 = min(int(math.ceil((z + r - g.z0) / g.sample_m)) + 1, g.nz)
    return (slice(j0, j1), slice(i0, i1)) if i0 < i1 and j0 < j1 else None


def pits(g, cfg, seed):
    """[x, z, radius, depth] of every pit that touches the grid: at most one
    per cell of every_m, at a hashed place, so any crop has the same ones."""
    cell = float(cfg["every_m"])
    r0, r1 = cfg["radius_m"]
    s0, s1 = cfg["steepness"]
    i = np.arange(math.floor((g.x0 - r1) / cell), math.floor((g.x0 + (g.nx - 1) * g.sample_m + r1) / cell) + 1)
    j = np.arange(math.floor((g.z0 - r1) / cell), math.floor((g.z0 + (g.nz - 1) * g.sample_m + r1) / cell) + 1)
    ci, cj = (a.ravel() for a in np.meshgrid(i, j))
    u = [noise._lattice(ci, cj, seed + SEED_PIT + k) * 0.5 + 0.5 for k in range(5)]
    r = r0 + (r1 - r0) * u[3]
    room = cell - 2.0 * r1  # the pit stays inside its own cell
    x, z = ci * cell + r1 + room * u[1], cj * cell + r1 + room * u[2]
    keep = u[0] < cfg["share"]
    return np.stack([x, z, r, r * (s0 + (s1 - s0) * u[4])], axis=1)[keep]


@stage("relief")
def _stage_relief(ctx):
    cfg = ctx.sketch.get("relief")
    if not cfg or not ctx.noise:
        return
    free = freedom(ctx)
    h = ctx.layers["height"].copy()
    roll = cfg["roll"]
    for j in range(0, ctx.grid.nz, STRIP_ROWS):
        s = slice(j, j + STRIP_ROWS)
        f = noise.fbm(ctx.x[s], ctx.z[s], roll["wavelength"], ctx.seed + SEED_ROLL, roll["octaves"], roll["gain"])
        h[s] += roll["amplitude"] * f * free[s]
    for x, z, r, depth in pits(ctx.grid, cfg["pits"], ctx.seed):
        win = window(ctx.grid, x, z, r)
        if win is None or free[win].min() < 1.0:
            continue  # only whole pits: half a pit beside a way looks like a mistake
        d = np.hypot(ctx.x[win] - x, ctx.z[win] - z) / r
        h[win] -= depth * np.square(np.maximum(1.0 - d * d, 0.0))
        ctx.pits.append([float(x), float(z), float(r), float(depth)])
    if "roadside" in ctx.sketch:
        up = roadside.lift(ctx, freedom(ctx, beside_ways=True))
        ctx.earth = (np.clip(np.abs(up) / 0.3, 0.0, 1.0) * 255.0).astype(np.uint8)
        h += up
    ctx.layers["height"] = h
