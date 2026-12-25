"""Wide open fields: an ellipse with a ragged edge whose ground follows a
gently tilted plane, with a rise around the side that looks onto it. The same
shape serves the biome rule "fields". Everything comes from the sketch's
"fields" list; without it nothing changes."""
import math

import numpy as np

from . import noise, stages

SEED = 907


def inside_m(x, z, f, seed):
    """Metres to the edge of the field, about: positive inside."""
    c, s = math.cos(math.radians(f["turn_deg"])), math.sin(math.radians(f["turn_deg"]))
    dx, dz = x - f["x"], z - f["z"]
    rho = np.hypot((dx * c + dz * s) / f["a"], (dz * c - dx * s) / f["b"])
    ragged = float(f["ragged_m"]) * noise.smooth_fbm(x, z, 5.0 * f["ragged_m"], seed + SEED, 3)
    return (1.0 - rho) * min(f["a"], f["b"]) + ragged


def allowed(d_keep):
    """The share of a field's form at distance d_keep from what keeps its
    ground: none up to 10 m from places and waters, all of it from 70 m on."""
    return stages.smoothstep(10.0, 70.0, d_keep)


def shape(h, x, z, f, seed, free):
    """The ground with the field in it. `free` is the share allowed."""
    d = inside_m(x, z, f, seed)
    if d.max() < -float(f["rise_fade_m"]):
        return h
    level = f["level"] + f["tilt"][0] * (x - f["x"]) + f["tilt"][1] * (z - f["z"])
    share = f["even"] * stages.smoothstep(0.0, float(f["slope_m"]), d)
    away = np.maximum(np.hypot(x - f["x"], z - f["z"]), 1.0)
    side = ((x - f["x"]) * f["rise_to"][0] + (z - f["z"]) * f["rise_to"][1]) / away
    rise = f["rise_m"] * stages.smoothstep(0.1, 0.75, side)
    rise = rise * (1.0 - stages.smoothstep(0.0, float(f["rise_fade_m"]), -d))
    return h + free * (rise * (1.0 - share) + (level - h) * share)
