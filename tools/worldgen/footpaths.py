"""Footpaths: narrow trodden lines that wander over the ground as it is.
Unlike the ways they level nothing and have no entry in the way file; they
only show in the ground mask, as bare earth with muddy stretches, and trees
and plants keep off them. They come from the sketch's "footpaths" group."""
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
    half, soft = cfg["width_m"] / 2.0, float(cfg["soft_m"])
    for line in cfg["lines"]:
        d = geometry.polyline_distance(g, centre_line(cfg, line, ctx.seed), half + soft)
        earth = np.maximum(earth, np.clip((half + soft - d) / soft, 0.0, 1.0))
    x, z = g.coords()
    patch = noise.value2(x, z, cfg["mud_wavelength"], ctx.seed + SEED_MUD) * 0.5 + 0.5
    mud = earth * (1.0 - stages.smoothstep(cfg["mud_share"] - 0.1, cfg["mud_share"] + 0.1, patch))
    return earth, mud
