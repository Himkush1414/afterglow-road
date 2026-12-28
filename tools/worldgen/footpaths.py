"""Footpaths: narrow trodden lines that wander over the ground as it is.
Unlike the ways they level nothing and have no entry in the way file; they
only show in the ground mask, as bare earth with muddy stretches, and trees
and plants keep off them. They come from the sketch's "footpaths" group; a
line may have its own "width_m" and "mud_share" (0 dry .. 1 all mud), so that
a cart road can lie beside a trail."""
import numpy as np

from . import geometry, noise, roads, stages

SEED_WANDER = 801
SEED_MUD = 851
END_M = 12.0  # the wandering fades out this near to both ends


def centre_line(cfg, line, seed):
    """The drawn centre line: a spline through the points, moved sideways by
    a smooth noise so that no stretch is straight."""
    pts, s = roads.resample_arc(geometry.catmull_rom(line["points"]))
    t = np.gradient(pts, axis=0)
    t /= np.maximum(np.hypot(t[:, 0], t[:, 1]), 1e-9)[:, None]
    ends = np.minimum(stages.smoothstep(0.0, END_M, s), stages.smoothstep(0.0, END_M, s[-1] - s))
    k = sum(ord(c) * (i + 1) for i, c in enumerate(line["id"]))  # each path its own bends
    side = cfg["wander_m"] * noise.value1(s, cfg["wander_wavelength"], seed + SEED_WANDER + k) * ends
    return pts + side[:, None] * np.stack([-t[:, 1], t[:, 0]], axis=1)


def cover(ctx, g):
    """(earth, mud), each 0..1 per texel of grid g: how much of the ground a
    path has trodden bare, and how muddy it is there."""
    earth, mud = np.zeros((g.nz, g.nx)), np.zeros((g.nz, g.nx))
    cfg = ctx.sketch.get("footpaths")
    if not cfg:
        return earth, mud
    soft = float(cfg["soft_m"])
    x, z = g.coords()
    patch = noise.value2(x, z, cfg["mud_wavelength"], ctx.seed + SEED_MUD) * 0.5 + 0.5
    for line in cfg["lines"]:
        half = line_width(cfg, line) / 2.0
        d = geometry.polyline_distance(g, centre_line(cfg, line, ctx.seed), half + soft)
        bare = np.clip((half + soft - d) / soft, 0.0, 1.0)
        share = float(line.get("mud_share", cfg["mud_share"]))
        earth = np.maximum(earth, bare)
        mud = np.maximum(mud, bare * (1.0 - stages.smoothstep(share - 0.1, share + 0.1, patch)))
    return earth, mud


def line_width(cfg, line):
    return float(line.get("width_m", cfg["width_m"]))
