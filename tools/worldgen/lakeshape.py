"""Lakes with an irregular shore. A lake with a "shore" group keeps its centre,
level and about its area; noise bends the ellipse into bays, points and
narrows. The outline is traced once, and everything that asks how far the
water's edge is reads a field of signed distances made from that outline."""
import functools
import json
import math

import numpy as np

from . import noise

SEED = 1701
MARGIN_M = 160.0  # the field reaches this far beyond the traced outline

STEEP_SHELF_M, STEEP_DROP_M = 1.0, 6.0  # at a `steep` place


def shaped(lk):
    return "shore" in lk


def outline(lk):
    """Outline vertices [[x, z], ...] of a shaped lake."""
    return _shape(_key(lk))[0]


@noise.in_strips
def signed_distance(x, z, lk):
    """Distance to the shore, negative on the water; beyond the margin of the
    field it is a lower bound."""
    _, x0, z0, c, sd = _shape(_key(lk))
    fx, fz = (np.asarray(x, dtype=np.float64) - x0) / c, (np.asarray(z, dtype=np.float64) - z0) / c
    nz, nx = sd.shape
    cx, cz = np.clip(fx, 0.0, nx - 1.001), np.clip(fz, 0.0, nz - 1.001)
    beyond = np.hypot(fx - cx, fz - cz) * c
    ix, iz = cx.astype(np.int64), cz.astype(np.int64)
    tx, tz = cx - ix, cz - iz
    top = sd[iz, ix] * (1 - tx) + sd[iz, ix + 1] * tx
    low = sd[iz + 1, ix] * (1 - tx) + sd[iz + 1, ix + 1] * tx
    return np.where(beyond > 0.002 * c, np.maximum(beyond, MARGIN_M * 0.9), top * (1 - tz) + low * tz)


def bed_depth(x, z, lk, d):
    """Depth of the water at `d` metres from the shore: a shelf of changing
    width where one can wade, a drop-off, and beyond it deeps and shoals.
    `wide` names shallow bays, `steep` places where it is deep at the shore.
    `beds` makes it a flooded field: long raised beds with water between."""
    b, s = lk["bed"], lk["shore"]["seed"] + SEED
    lo, hi = b["shelf_m"]
    wide = 0.5 + 0.5 * np.clip(1.6 * noise.smooth_fbm(x, z, b["shelf_wavelength"], s + 11, 2), -1.0, 1.0)
    for sp in b.get("wide", []):  # named shallow bays
        near = np.clip(1.0 - np.hypot(x - sp["x"], z - sp["z"]) / sp["r"], 0.0, 1.0)
        wide = np.maximum(wide, np.minimum(near * 2.0, 1.0) * sp["share"])
    shelf = lo + (hi - lo) * wide
    drop = float(b["drop_m"])
    for sp in b.get("steep", []):
        near = np.minimum(np.clip(1.0 - np.hypot(x - sp["x"], z - sp["z"]) / sp["r"], 0.0, 1.0) * 2.0, 1.0)
        shelf = shelf * (1.0 - near) + STEEP_SHELF_M * near
        drop = drop * (1.0 - near) + STEEP_DROP_M * near
    wade = float(b["wade_m"])
    deeps = 0.5 + 0.5 * np.clip(1.8 * noise.smooth_fbm(x, z, b["deeps_wavelength"], s + 23, 2), -1.0, 1.0)
    most = wade + (lk["max_depth"] - wade) * (b["shoal_share"] + (1.0 - b["shoal_share"]) * deeps)
    t = np.clip((d - shelf) / drop, 0.0, 1.0)
    rough = b["rough_m"] * noise.smooth_fbm(x, z, 24.0, s + 31, 3) * np.clip(d / 6.0, 0.0, 1.0)
    depth = wade * np.clip(d / shelf, 0.0, 1.0) ** 0.8 + (most - wade) * (1.0 - (1.0 - t) ** 2) + rough
    depth = np.maximum(depth, 0.12 * np.clip(d, 0.0, 1.0))
    return depth if "beds" not in b else _bedded(x, z, lk, d, depth)


def _bedded(x, z, lk, d, depth):
    """`depth` with raised beds every spacing_m across the heading turn_deg:
    their tops stand above_m over the water on `share` of the width and are
    broken by low places; the furrows between are deep_m deep. Near the shore,
    and inside `open` discs, the water stays as it is."""
    b, s = lk["bed"]["beds"], lk["shore"]["seed"] + SEED + 41
    a = math.radians(b["turn_deg"])
    across = -(x - lk["x"]) * math.sin(a) + (z - lk["z"]) * math.cos(a)
    across = across + b["wander_m"] * noise.smooth_fbm(x, z, 90.0, s, 2)
    way = np.abs((across / b["spacing_m"]) % 1.0 - 0.5) * 2.0  # 0 in the middle of a bed, 1 in a furrow
    top = 1.0 - np.clip((way - b["share"] * 0.6) / max(1.0 - b["share"], 0.05), 0.0, 1.0)
    top = top * top * (3.0 - 2.0 * top)
    uneven = noise.smooth_fbm(x, z, b["breaks_m"], s + 1, 3)
    low = np.clip(2.6 * uneven, 0.0, 1.0) * (b["above_m"] + 0.35)
    bedded = b["deep_m"] - top * (b["deep_m"] + b["above_m"]) + low * top
    share = np.clip((d - 3.0) / 5.0, 0.0, 1.0)
    for sp in b.get("open", []):
        share = share * np.clip((np.hypot(x - sp["x"], z - sp["z"]) - sp["r"] * (1.0 + 0.9 * uneven)) / 6.0, 0.0, 1.0)
    return depth * (1.0 - share) + bedded * share


def _key(lk):
    return json.dumps({k: lk[k] for k in ("x", "z", "a", "b", "shore")}, sort_keys=True)


def _bent(x, z, lk, k):
    """Below 0 on the water: the ellipse grown by k, bent by noise that dies
    out at the `hold` spots, where a river comes in or goes out."""
    sh = lk["shore"]
    r = math.sqrt(lk["a"] * lk["b"])
    free = 1.0
    for h in sh.get("hold", []):
        t = np.clip((np.hypot(x - h[0], z - h[1]) - h[2]) / h[2], 0.0, 1.0)
        free = np.minimum(free, t * t * (3.0 - 2.0 * t))
    s = sh["seed"] + SEED
    wx = sh["warp"] * r * free * noise.smooth_fbm(x, z, 1.6 * r, s, 2)
    wz = sh["warp"] * r * free * noise.smooth_fbm(x, z, 1.6 * r, s + 1, 2)
    f = np.hypot((x + wx - lk["x"]) / (lk["a"] * k), (z + wz - lk["z"]) / (lk["b"] * k)) - 1.0
    return f + sh["rough"] * free * noise.smooth_fbm(x, z, 0.6 * r, s + 2, 4, 0.55)


def _piece(m):
    """The largest connected piece (over sides) of a mask; of equal ones the
    first. Whole runs of cells in a row are joined, not single cells."""
    edge = np.diff(np.pad(m, ((0, 0), (1, 1))).astype(np.int8), axis=1)
    row, start = np.nonzero(edge > 0)
    end = np.nonzero(edge < 0)[1]  # one past the last cell; same order as the starts
    root = list(range(len(row)))

    def find(k):
        while root[k] != k:
            root[k] = root[root[k]]
            k = root[k]
        return k

    first = np.searchsorted(row, np.arange(m.shape[0] + 1)).tolist()
    s, e = start.tolist(), end.tolist()
    for j in range(1, m.shape[0]):
        p, k = first[j - 1], first[j]
        while p < first[j] and k < first[j + 1]:
            if s[p] < e[k] and s[k] < e[p]:
                a, b = find(p), find(k)
                root[max(a, b)] = min(a, b)
            if e[p] <= e[k]:
                p += 1
            else:
                k += 1
    of = np.array([find(k) for k in range(len(row))], dtype=np.int64)
    best = np.argmax(np.bincount(of, weights=end - start)) if len(of) else -1
    marks = np.zeros((m.shape[0], m.shape[1] + 1), dtype=np.int8)
    keep = of == best
    marks[row[keep], start[keep]] += 1
    marks[row[keep], end[keep]] -= 1
    return np.cumsum(marks, axis=1)[:, :-1].astype(bool)


def _largest(mask):
    """The largest connected piece of a mask, without holes."""
    m = _piece(mask)
    while True:  # pieces that only touch at a corner would tie the outline in a knot
        a, b, c, d = m[:-1, :-1], m[:-1, 1:], m[1:, :-1], m[1:, 1:]
        k1, k2 = a & d & ~b & ~c, b & c & ~a & ~d
        if not (k1.any() or k2.any()):
            break
        m[:-1, 1:] |= k1
        m[:-1, :-1] |= k2
    return ~_piece(~m)  # the outside is the largest piece of what is dry


def _trace(m, x0, z0, c, step):
    """Smoothed outline of a mask (one piece, no holes) as (n, 2) points."""
    after = {}
    for j, i in zip(*np.nonzero(m)):
        for (dj, di), p, q in (
            ((-1, 0), (i, j), (i + 1, j)),
            ((0, 1), (i + 1, j), (i + 1, j + 1)),
            ((1, 0), (i + 1, j + 1), (i, j + 1)),
            ((0, -1), (i, j + 1), (i, j)),
        ):
            if not m[j + dj, i + di]:
                after[p] = q
    start = min(after)
    ring, p = [start], after[start]
    while p != start:
        ring.append(p)
        p = after[p]
    pts = np.array(ring, dtype=np.float64)
    for _ in range(3):  # the steps of the cells become a line
        pts = (np.roll(pts, 2, 0) + np.roll(pts, 1, 0) + pts + np.roll(pts, -1, 0) + np.roll(pts, -2, 0)) / 5.0
    pts = np.array([x0, z0]) + (pts - 0.5) * c
    closed = np.vstack([pts, pts[:1]])
    s = np.concatenate([[0.0], np.cumsum(np.hypot(*np.diff(closed, axis=0).T))])
    at = np.linspace(0.0, s[-1], max(int(s[-1] / step), 8), endpoint=False)
    return np.stack([np.interp(at, s, closed[:, 0]), np.interp(at, s, closed[:, 1])], axis=1)


@functools.lru_cache(maxsize=16)
def _shape(key):
    """(outline, x0, z0, cell, signed distances) of a lake."""
    lk = json.loads(key)
    c = float(lk["shore"]["cell_m"])
    reach = 1.9 * max(lk["a"], lk["b"])
    n = int(math.ceil(2.0 * reach / c)) + 1
    x0, z0 = math.floor((lk["x"] - reach) / c) * c, math.floor((lk["z"] - reach) / c) * c
    x, z = np.meshgrid(x0 + np.arange(n) * c, z0 + np.arange(n) * c)
    k, area = 1.0, math.pi * lk["a"] * lk["b"]
    for _ in range(4):  # grown or shrunk until the area is that of the ellipse
        m = _bent(x, z, lk, k) < 0.0
        m[0], m[-1], m[:, 0], m[:, -1] = False, False, False, False
        m = _largest(m)
        k *= math.sqrt(area / (m.sum() * c * c))
    pts = _trace(m, x0, z0, c, float(lk["shore"]["step_m"]))
    lo, hi = pts.min(0) - MARGIN_M, pts.max(0) + MARGIN_M
    x0, z0 = math.floor(lo[0] / c) * c, math.floor(lo[1] / c) * c
    x, z = np.meshgrid(np.arange(x0, hi[0] + c, c), np.arange(z0, hi[1] + c, c))
    best, inside = np.full(x.shape, np.inf), np.zeros(x.shape, dtype=bool)
    for (ax, az), (bx, bz) in zip(pts, np.roll(pts, -1, 0)):
        dx, dz = bx - ax, bz - az
        t = np.clip(((x - ax) * dx + (z - az) * dz) / (dx * dx + dz * dz), 0.0, 1.0)
        best = np.minimum(best, (x - ax - t * dx) ** 2 + (z - az - t * dz) ** 2)
        rows = (z >= min(az, bz)) & (z < max(az, bz))
        if dz != 0.0:
            inside ^= rows & (x < ax + (z - az) * dx / dz)
    sd = np.sqrt(best)
    return pts, x0, z0, c, np.where(inside, -sd, sd)
