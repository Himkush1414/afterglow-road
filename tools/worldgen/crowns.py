"""Leaf colours over the land: one RGBA8 image (rows, cols, 4), RGB the colour
crowns take there, A how far it replaces the painted one. The game reads it at
each tree's foot, so near leaves, billboards and far ground agree.

The sketch's "crowns" block:
  cell_m                texel size
  strength              0..1, written to A
  value                 brightness wanders by up to this share
  drifts                [[wavelength_m, weight], ...] the noise colours lie in
  mingle                0..1, how far single texels stray from their drift
  palettes              {name: [[[r, g, b], share], ...]}; neighbours in the list
                        lie side by side on the land, each on its share of it
  base                  palette of the open land
  far                   {"share", "dark"}: how far closed woods take these colours in
                        the far ground colour, and how dark a wood looks from afar
  places [{palette, x, z, full_m, none_m}, ...]
                        round a place another palette takes over: wholly within
                        full_m, not at all beyond none_m, tree by tree between
"""
import numpy as np

from . import noise
from .grid import Grid

SEED_DRIFT = 2101
SEED_MINGLE = 2131
SEED_PLACE = 2141
SEED_VALUE = 2171


def ranks(v):
    """Every value's place in the order of all, evenly over 0..1: a share of
    the ranks is that share of the land, whatever the noise looks like."""
    out = np.empty(v.size)
    out[np.argsort(v, axis=None, kind="stable")] = (np.arange(v.size) + 0.5) / v.size
    return out.reshape(v.shape)


def pick(rank, palette):
    """Colours (rows, cols, 3) of a palette for ranks 0..1."""
    shares = np.array([float(s) for _, s in palette])
    if (shares <= 0).any():
        raise ValueError("crowns: a palette share must be above 0")
    edges = np.cumsum(shares)[:-1] / shares.sum()
    return np.array([c for c, _ in palette], dtype=np.float64)[np.searchsorted(edges, rank, side="right")]


def grain(x, z, cell, seed):
    """An own random number 0..1 for every texel."""
    i = np.floor(np.asarray(x) / cell).astype(np.int64)
    k = np.floor(np.asarray(z) / cell).astype(np.int64)
    return noise._lattice(i, k, seed) * 0.5 + 0.5


def on_ground(ground, colours, cover, cfg):
    """The far ground colour (rows, cols, 3; uint8 sRGB) with the crowns of
    the trees on it, by their cover (0..255 per texel). The colours may lie
    on a coarser grid."""
    far = cfg.get("far")
    if not far:
        return ground
    k = ground.shape[0] // colours.shape[0]
    crown = np.repeat(np.repeat(colours[..., :3], k, axis=0), k, axis=1) * float(far["dark"])
    t = (cover / 255.0 * float(far["share"]))[..., None]
    return np.clip(np.floor(ground * (1.0 - t) + crown * t + 0.5), 0, 255).astype(np.uint8)


def rgba(sk, seed):
    """The image of the whole map; None without a "crowns" block."""
    cfg = sk.get("crowns")
    if cfg is None:
        return None
    cell = float(cfg["cell_m"])
    count = int(round(sk["size_m"] / cell))
    x, z = Grid(cell / 2, cell / 2, cell, count, count).coords()
    field = np.zeros((count, count))
    for k, (wavelength, weight) in enumerate(cfg["drifts"]):
        field += float(weight) * noise.smooth_fbm(x, z, float(wavelength), seed + SEED_DRIFT + 7 * k, 2)
    rank = ranks(field)
    stray = float(cfg.get("mingle", 0.0))
    rank = np.clip(rank + stray * (grain(x, z, cell, seed + SEED_MINGLE) - 0.5), 0.0, 1.0 - 1e-9)
    out = pick(rank, cfg["palettes"][cfg["base"]])
    for i, p in enumerate(cfg.get("places", [])):
        full, none = float(p["full_m"]), float(p["none_m"])
        if none <= full:
            raise ValueError(f"crowns: place {i} needs none_m above full_m")
        near = np.clip((none - np.hypot(x - p["x"], z - p["z"])) / (none - full), 0.0, 1.0)
        mine = grain(x, z, cell, seed + SEED_PLACE + i) < near
        out[mine] = pick(rank, cfg["palettes"][p["palette"]])[mine]
    wander = float(cfg.get("value", 0.0)) * noise.smooth_fbm(x, z, 5.0 * cell, seed + SEED_VALUE, 2)
    out = out * (1.0 + np.clip(wander, -1.0, 1.0))[..., None]
    alpha = np.full((count, count, 1), 255.0 * float(cfg.get("strength", 1.0)))
    return np.clip(np.floor(np.concatenate([out, alpha], axis=2) + 0.5), 0, 255).astype(np.uint8)
