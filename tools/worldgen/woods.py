"""The shape of the woods: a share 0..1 of the biome's tree density at any
point. Lanes wind through the woods and leave tongues and islands between
them, glades open where a broad noise is high. Pure in x and z.

  "woods": {"biomes": [names it applies to],
            "lanes": [{"every_m", "width_m": [narrow, wide], "runs": share of
                       their length that is open}, ...],
            "glades": {"size_m", "share": of the land},
            "edge_m": how far the wood thins out towards a lane,
            "lone": share of the density left in the open (single trees),
            "open": [{"x", "z", "r_m", "edge_m"}]}  places kept free
"""
import numpy as np

from . import noise

SEED_LANE, SEED_GLADE = 1901, 1961


def _smooth(t):
    t = np.clip(t, 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def lane_distance(x, z, lane, seed):
    """Metres to the edge of the nearest lane, below 0 on it. A lane is a
    contour line of a noise field: it winds, forks round islands, never ends
    in a grid. `runs` below 1 lets it close here and there."""
    size = 2.0 * float(lane["every_m"])
    v, gx, gz = 0.0, 0.0, 0.0
    for a, (n, nx, nz) in zip((1.0, 0.3), noise.octaves(x, z, size, seed, 2, 2.7)):
        v, gx, gz = v + a * n, gx + a * nx, gz + a * nz
    d = np.abs(v) / np.maximum(np.hypot(gx, gz), 0.5 / size)
    lo, hi = (float(w) / 2.0 for w in lane["width_m"])
    wide = np.clip(0.5 + 0.9 * noise.gradient2(x, z, 1.3 * size, seed + 5)[0], 0.0, 1.0)
    half = lo + (hi - lo) * wide
    runs = float(lane.get("runs", 1.0))
    if runs < 1.0:
        shut = _smooth((noise.gradient2(x, z, 0.9 * size, seed + 9)[0] - 1.4 * runs + 0.7) / 0.15)
        half = half * (1.0 - shut) - 1e3 * (shut >= 1.0)
    return d - half


def glade_level(cfg, seed, size_m):
    """The noise level above which `share` of a map of size_m is glade."""
    at = np.arange(0.0, size_m, float(cfg["size_m"]) / 4.0)
    v = noise.smooth_fbm(at[None, :], at[:, None], float(cfg["size_m"]) * 2.0, seed + SEED_GLADE, 3)
    return float(np.quantile(v, 1.0 - float(cfg["share"])))


def share(x, z, cfg, seed, size_m):
    """Share of the tree density at the points."""
    edge, lone = float(cfg["edge_m"]), float(cfg["lone"])
    out = np.ones(np.broadcast(x, z).shape)
    for k, lane in enumerate(cfg.get("lanes", [])):
        out = np.minimum(out, _smooth(lane_distance(x, z, lane, seed + SEED_LANE + 17 * k) / edge))
    if "glades" in cfg:
        g = cfg["glades"]
        v = noise.smooth_fbm(x, z, float(g["size_m"]) * 2.0, seed + SEED_GLADE, 3)
        out = np.minimum(out, _smooth((glade_level(g, seed, size_m) - v) * float(g["size_m"]) / edge))
    out = np.maximum(out, lone)
    for o in cfg.get("open", []):
        out = out * _smooth((np.hypot(x - o["x"], z - o["z"]) - o["r_m"]) / o["edge_m"])
    return out
