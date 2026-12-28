"""Large land forms drawn as lines and discs, part of the smooth base terrain
(so rivers, ways and slopes know them): mountain ridges with passes, clefts
with steep walls, round bowls behind a rim, and mesas. Pure in x and z.

  "ridges": [{"id", "points": [[x, z, top_m], ...],  height above the base
              "left_m", "right_m",    foot distance on each side, seen along the line
              "sharp",                1 straight flanks, more: hollow flanks and a keen crest
              "round_m"               how broad the back is
              "wind_m", "wind_size_m" how far the line sways, and over what length
              "rough", "rough_m"      how far spurs and bays move the flanks, and their size
              "crest", "crest_m"}]    share by which the crest rises and dips, and how often
  "ridge_gaps": {"near_m", "far_m", "low"}   valleys where rivers and streams cross a ridge:
              within near_m of the water only the share `low` of it stands
  "clefts": [{"id", "points": [[x, z, floor_y], ...], "width_m": [narrow, wide],
              "wall": rise per metre, "deep_m": usual depth, "ledge_m", "wind_m"}]
  "bowls":  [{"id", "x", "z", "r_m", "floor_y", "rim_m", "slope_m", "reach_m", "ragged_m"}]
  "mesas":  [{"id", "x", "z", "r_m", "top_y",     a flat top that falls by "wall" (rise per
              "wall", "ramp", "ramp_deg", "ragged_m"}]   metre), but only by "ramp" towards the
              compass bearing "ramp_deg", so that one side can be walked;
              with "above_water" it is raised after lakes and rivers are cut,
              so that it can stand in them or right on a shore; with "ledge" after
              the lakes but before the rivers, so that a stream runs over it and
              falls into the lake below

Ridges are laid out once on a coarse table over the map and read back with a
smooth (C1) spline: distance to a long line at every sample would cost minutes.
"""
import functools
import json
import math

import numpy as np

from . import geometry, noise
from .grid import Grid

SEED_RIDGE, SEED_CREST, SEED_CLEFT, SEED_BOWL, SEED_WIND, SEED_MESA = 1701, 1741, 1781, 1821, 1861, 1881
TABLE_M = 32.0
MARGIN_M = 256.0
JOIN = 3.0  # ridges that meet: the higher wins, softly
ROWS = 256


def ridge(x, z, r, seed):
    """Height one ridge adds at any points."""
    line = geometry.catmull_rom(r["points"], 60.0)
    x, z = np.asarray(x, dtype=np.float64), np.asarray(z, dtype=np.float64)
    wander = 1.0 + r["rough"] * noise.smooth_fbm(x, z, r["rough_m"], seed + SEED_RIDGE, 4)
    wander = np.maximum(wander, 0.25)
    sway = [noise.smooth_fbm(x, z, r["wind_size_m"], seed + SEED_WIND + k, 3) for k in (0, 1)]
    qx, qz = x + r["wind_m"] * sway[0], z + r["wind_m"] * sway[1]
    back = float(r["round_m"])
    out = np.zeros(np.broadcast(x, z).shape)
    for (ax, az, ah), (bx, bz, bh) in zip(line[:-1], line[1:]):
        dx, dz = bx - ax, bz - az
        t = np.clip(((qx - ax) * dx + (qz - az) * dz) / (dx * dx + dz * dz), 0.0, 1.0)
        ex, ez = qx - (ax + t * dx), qz - (az + t * dz)
        side = dx * ez - dz * ex  # > 0: right of the line (z runs south)
        foot = np.where(side > 0.0, r["right_m"], r["left_m"])
        away = np.sqrt(ex * ex + ez * ez + back * back) - back
        u = np.minimum(away * wander / foot, 1.0)
        # flanks that leave the crest steeply and run out flat
        out = np.maximum(out, (ah + (bh - ah) * t) * (1.0 - u) ** r["sharp"] * (1.0 - u * u))
    return out * (1.0 + r["crest"] * noise.smooth_fbm(x, z, r["crest_m"], seed + SEED_CREST, 3))


def ridges_at(x, z, items, seed):
    total = 0.0
    for i, r in enumerate(items):
        total = total + np.maximum(ridge(x, z, r, seed + 13 * i), 0.0) ** JOIN
    return total ** (1.0 / JOIN)


@functools.lru_cache(maxsize=4)
def _table(text, size, seed):
    items, gaps, waters = json.loads(text)
    n = int(math.ceil((size + 2.0 * MARGIN_M) / TABLE_M)) + 1
    at = np.arange(n) * TABLE_M - MARGIN_M
    x, z = np.meshgrid(at, at)
    out = ridges_at(x, z, items, seed)
    if gaps:
        far = float(gaps["far_m"])
        grid, d = Grid(-MARGIN_M, -MARGIN_M, TABLE_M, n, n), np.full((n, n), far)
        for points in waters:
            d = np.minimum(d, geometry.polyline_distance(grid, geometry.catmull_rom(points, 40.0), far))
        t = np.clip((d - gaps["near_m"]) / (far - gaps["near_m"]), 0.0, 1.0)
        out = out * (gaps["low"] + (1.0 - gaps["low"]) * t * t * (3.0 - 2.0 * t))
    return out


def _key(sk):
    waters = [ln["points"] for ln in sk.get("lines", []) if ln["kind"] in ("river", "stream")]
    gaps = sk.get("ridge_gaps")
    return json.dumps([sk["ridges"], gaps, waters if gaps else []])


def _spline(table, x, z):
    """Quadratic B-spline through the table: no creases on its cells."""
    n = len(table)
    fx = np.clip((x + MARGIN_M) / TABLE_M, 1.0, n - 2.001)
    fz = np.clip((z + MARGIN_M) / TABLE_M, 1.0, n - 2.001)
    ix, iz = np.floor(fx + 0.5).astype(np.int64), np.floor(fz + 0.5).astype(np.int64)
    tx, tz = fx - ix, fz - iz  # -0.5..0.5

    def weights(t):
        return 0.5 * (0.5 - t) ** 2, 0.75 - t * t, 0.5 * (0.5 + t) ** 2

    wx, wz = weights(tx), weights(tz)
    out = 0.0
    for j in range(3):
        row = 0.0
        for i in range(3):
            row = row + wx[i] * table[iz + j - 1, ix + i - 1]
        out = out + wz[j] * row
    return out


def ridges(x, z, sk, seed):
    """Height of all ridges: from the table on and near the map, else direct."""
    items = sk.get("ridges", [])
    x, z = np.broadcast_arrays(np.asarray(x, dtype=np.float64), np.asarray(z, dtype=np.float64))
    if not items:
        return np.zeros(x.shape)
    size = float(sk["size_m"])
    lo, hi = -MARGIN_M / 2.0, size + MARGIN_M / 2.0
    if x.size and (x.min() < lo or z.min() < lo or x.max() > hi or z.max() > hi):
        return ridges_at(x, z, items, seed)
    return _spline(_table(_key(sk), size, seed), x, z)


def cleft(h, x, z, c, seed):
    """Cuts a gorge: a floor between two steep walls with a ledge in them."""
    line = geometry.catmull_rom(c["points"], 20.0)
    lo, hi = (float(v) / 2.0 for v in c["width_m"])
    xs, zs = line[:, 0], line[:, 1]
    far = hi + c["wind_m"] + 400.0
    at = np.nonzero((x > xs.min() - far) & (x < xs.max() + far) & (z > zs.min() - far) & (z < zs.max() + far))
    if not len(at[0]):
        return h
    px, pz = x[at], z[at]
    qx = px + c["wind_m"] * noise.smooth_fbm(px, pz, 90.0, seed + SEED_CLEFT, 3)
    qz = pz + c["wind_m"] * noise.smooth_fbm(px, pz, 90.0, seed + SEED_CLEFT + 1, 3)
    best, floor = np.full(px.shape, np.inf), np.zeros(px.shape)
    for (ax, az, ay), (bx, bz, by) in zip(line[:-1], line[1:]):
        dx, dz = bx - ax, bz - az
        t = np.clip(((qx - ax) * dx + (qz - az) * dz) / (dx * dx + dz * dz), 0.0, 1.0)
        d = np.hypot(qx - (ax + t * dx), qz - (az + t * dz))
        near = d < best
        best[near], floor[near] = d[near], (ay + (by - ay) * t)[near]
    half = lo + (hi - lo) * (0.5 + 0.5 * np.clip(1.6 * noise.smooth_fbm(px, pz, 160.0, seed + SEED_CLEFT + 2, 2), -1.0, 1.0))
    out = np.maximum(best - half, 0.0)
    ledge = float(c["ledge_m"])
    first = float(c["wall"]) * out
    knee = 0.55 * float(c["deep_m"])
    wall = np.where(first < knee, first, knee + np.maximum(first - knee - c["wall"] * ledge, 0.0))
    # a little scree at the foot, so floor and wall do not meet in a crease
    wall = wall + 0.12 * np.minimum(best, half)
    h = np.array(h, dtype=np.float64)
    h[at] = np.minimum(h[at], floor + wall)
    return h


def bowl(h, x, z, b, seed):
    """A round clearing: flat floor, a slope up to a rim, then back to the land."""
    r = np.hypot(x - b["x"], z - b["z"])
    end = b["r_m"] + b["slope_m"] + b["reach_m"] + 2.0 * b["ragged_m"]
    at = np.nonzero(r < end)
    if not len(at[0]):
        return h
    h = np.array(h, dtype=np.float64)
    px, pz, r = x[at], z[at], r[at]
    r = r + b["ragged_m"] * noise.smooth_fbm(px, pz, 1.1 * b["r_m"], seed + SEED_BOWL, 3) * np.clip(r / b["r_m"], 0.0, 1.0)
    up = np.clip((r - b["r_m"]) / b["slope_m"], 0.0, 1.0)
    form = b["floor_y"] + b["rim_m"] * up * up * (3.0 - 2.0 * up)
    back = np.clip((r - b["r_m"] - b["slope_m"]) / b["reach_m"], 0.0, 1.0)
    back = back * back * (3.0 - 2.0 * back)
    h[at] = form * (1.0 - back) + h[at] * back
    return h


def mesa(h, x, z, m, seed):
    """Raises a flat top with a steep side and a side to walk up."""
    dx, dz = x - m["x"], z - m["z"]
    low = min(float(m["wall"]), float(m["ramp"]))
    lowest = float(np.min(h)) if np.size(h) else 0.0
    at = np.nonzero(np.hypot(dx, dz) < m["r_m"] + 2.0 * m["ragged_m"] + max(m["top_y"] - lowest, 0.0) / low)
    if not len(at[0]):
        return h
    h = np.array(h, dtype=np.float64)
    px, pz, dx, dz = x[at], z[at], dx[at], dz[at]
    r = np.hypot(dx, dz)
    r = r + m["ragged_m"] * noise.smooth_fbm(px, pz, 2.0 * m["r_m"] + 6.0, seed + SEED_MESA, 3) * np.clip(r / m["r_m"], 0.0, 1.0)
    b = math.radians(m["ramp_deg"])
    towards = (dx * math.sin(b) - dz * math.cos(b)) / np.maximum(np.hypot(dx, dz), 1e-6)  # 1 on the ramp's bearing
    t = np.clip((0.75 - towards) / 0.6, 0.0, 1.0)
    fall = m["ramp"] + (m["wall"] - m["ramp"]) * t * t * (3.0 - 2.0 * t)
    h[at] = np.maximum(h[at], m["top_y"] - fall * np.maximum(r - m["r_m"], 0.0))
    return h


def cuts(h, x, z, sk, seed):
    """Clefts, then bowls, then mesas, in the order of the sketch."""
    x, z = np.broadcast_arrays(np.asarray(x, dtype=np.float64), np.asarray(z, dtype=np.float64))
    for i, c in enumerate(sk.get("clefts", [])):
        h = cleft(h, x, z, c, seed + 17 * i)
    for i, b in enumerate(sk.get("bowls", [])):
        h = bowl(h, x, z, b, seed + 19 * i)
    return _mesas(h, x, z, sk, seed, "land")


def headlands(h, x, z, sk, seed):
    """The mesas that stand in water or on its shore, for the time after the
    water is cut."""
    return _mesas(h, x, z, sk, seed, "above_water")


def ledges(h, x, z, sk, seed):
    """The mesas that streams run over, for the time between lakes and rivers."""
    x, z = np.broadcast_arrays(np.asarray(x, dtype=np.float64), np.asarray(z, dtype=np.float64))
    return _mesas(h, x, z, sk, seed, "ledge")


def _mesas(h, x, z, sk, seed, when):
    for i, m in enumerate(sk.get("mesas", [])):
        if when == ("above_water" if m.get("above_water") else "ledge" if m.get("ledge") else "land"):
            h = mesa(h, x, z, m, seed + 23 * i)
    return h
