"""Stage 12a: the outer ring (05 §4). A coarse height grid around the map
that closes the view from high ground: stages 1-3 and 5 evaluated outside
the map (the ramp and the bumps continue) plus the backdrop bumps of the
sketch's "outer" block. The grid also covers the map itself; the game skips
the cells inside it."""
import numpy as np

from . import files, landform, noise, stages

SEED_CREST = 1613


def axis(sk):
    """Map coordinates of the grid lines on one axis (cells + 1 samples)."""
    o = sk["outer"]
    return float(o["range"][0]) + np.arange(int(o["cells"]) + 1, dtype=np.float64) * float(o["cell_m"])


def heights(sk, seed=None):
    """Heights of every grid sample, rows north to south."""
    seed = sk["world_seed"] if seed is None else seed
    a = axis(sk)
    x, z = np.meshgrid(a, a)
    h = stages.macro(x, z, sk, seed, True)
    h = h + stages.scarp(x, z, sk["scarp"], sk["size_m"])
    far = stages.bumps(x, z, sk["outer"]["bumps"])
    ridges = sk["outer"].get("ridges")
    return mountains(x, z, h, far, sk["size_m"], ridges, seed) if ridges else h + far


def mountains(x, z, base, h, size_m, cfg, seed):
    """`base` with the smooth bumps `h` on it turned into ranges: crests and
    saddles from a ridged noise, then spurs and valleys down the slopes. The
    world file ends at a height, so peaks above soft_m come ever closer to
    top_m. Nothing changes at the edge of the map, everything from edge_m
    outside it on."""
    out = np.maximum(np.maximum(-x, x - size_m), np.maximum(-z, z - size_m))
    away = stages.smoothstep(0.0, float(cfg["edge_m"]), out)
    crest = np.abs(noise.smooth_fbm(x, z, cfg["wavelength"], seed + SEED_CREST, 3))
    crest = 1.0 - np.clip(crest / 0.55, 0.0, 1.0)
    shaped = h * (1.0 - cfg["share"] + cfg["share"] * 1.2 * crest)
    gz, gx = np.gradient(shaped, float(x[0, 1] - x[0, 0]))
    spurs = landform.gullies(x, z, gx, gz, cfg["spurs"], seed + SEED_CREST, lambda _length: 1.0)
    total = base + np.maximum(shaped + spurs, 0.0)
    soft, room = float(cfg["soft_m"]), float(cfg["top_m"] - cfg["soft_m"])
    total = np.where(total > soft, soft + room * (1.0 - np.exp(-np.maximum(total - soft, 0.0) / room)), total)
    return base + h + away * (total - base - h)


def meet(h, sk, ground):
    """`h` moved to meet the finished map: at its edge the grid has the height
    of `ground` (the map's height samples, rows north to south), and what it
    is moved by there fades out over outer.meet_m outside. Later stages shape
    the land up to the edge; the ring would hang over it or lie under it."""
    size, step = float(sk["size_m"]), float(sk["sample_m"])
    over = float(sk["outer"].get("meet_m", 1500.0))
    a = axis(sk)
    near = np.clip(a, 0.0, size)
    lines = np.rint((near - a[0]) / float(sk["outer"]["cell_m"])).astype(int)
    texels = np.minimum(np.rint(near / step).astype(int), ground.shape[0] - 1)
    moved = ground[np.ix_(texels, texels)] - h[np.ix_(lines, lines)]
    x, z = np.meshgrid(a - near, a - near)
    return h + moved * (1.0 - stages.smoothstep(0.0, over, np.hypot(x, z)))


def check_layout(sk):
    """Errors of the outer block: the range must be cells x cell_m long and
    the map edges must fall on grid lines."""
    o, errors = sk["outer"], []
    lo, hi = (float(v) for v in o["range"])
    if abs((hi - lo) - float(o["cells"]) * float(o["cell_m"])) > 1e-9:
        errors.append(f"outer: range {lo:g}..{hi:g} is not {o['cells']} cells of {o['cell_m']} m")
    for edge in (0.0, float(sk["size_m"])):
        if abs(((edge - lo) / float(o["cell_m"])) % 1.0) > 1e-9:
            errors.append(f"outer: map edge {edge:g} is not on a grid line")
    return errors


def outer_bytes(sk, seed=None, ground=None):
    """outer.bin before compression: u16 heights in the world encoding, at
    the edge those of `ground` if it is given."""
    h = heights(sk, seed)
    return files.encode_height(h if ground is None else meet(h, sk, ground), sk).tobytes()
