"""The ground beside the ways: in stretches, and on each side by itself, a
raised bank with a steep face, lower ground, or a level verge with a shallow
ditch. Called by the relief stage; without a "roadside" group nothing changes."""
import numpy as np

from . import geometry, noise, stages

SEED = 811


def nearest_way(ctx, reach, kinds):
    """(d, side, x, z, room) per sample: metres from the edge of the nearest
    way (`reach` where none is near), -1 or 1 for its left or right, the
    nearest point of its line, and metres to the edge of the next other way."""
    g = ctx.grid
    first, second = np.full((g.nz, g.nx), float(reach)), np.full((g.nz, g.nx), float(reach))
    side, px, pz = np.zeros(first.shape), ctx.x + 0.0, ctx.z + 0.0
    for rec in ctx.roads:
        d, seg, t = geometry.polyline_nearest(g, rec["points"], reach + rec["core_m"])
        near = seg >= 0
        d = np.where(near, np.maximum(d - rec["core_m"], 0.0), reach)
        win = near & (d < first)
        second = np.where(win, first, np.minimum(second, d))
        first[win] = d[win]
        p = np.asarray(rec["points"], dtype=np.float64)
        a, u = p[seg[win]], p[seg[win] + 1] - p[seg[win]]
        side[win] = np.sign(u[:, 0] * (ctx.z[win] - a[:, 1]) - u[:, 1] * (ctx.x[win] - a[:, 0])) * (rec["type"] in kinds)
        px[win], pz[win] = a[:, 0] + t[win] * u[:, 0], a[:, 1] + t[win] * u[:, 1]
    return first, side, px, pz, second


def lift(ctx, free):
    """Metres to add per sample. `free` (0..1) keeps waters, lots and places."""
    cfg = ctx.sketch["roadside"]
    top, back = float(cfg["top_m"]), float(cfg["back_m"])
    face, verge = float(cfg["face_m"]), float(cfg["verge_m"])
    reach = verge + face + top + back
    d, side, px, pz, room = nearest_way(ctx, reach, cfg["kinds"])
    out = np.zeros(d.shape)
    for k, s in enumerate((-1.0, 1.0)):
        m = side == s
        if not m.any():
            continue
        # taken at the nearest point of the way, so a bank runs along it
        v = noise.smooth_fbm(px[m], pz[m], cfg["wavelength"], ctx.seed + SEED + 10 * k, 2)
        bank = np.clip((v - cfg["bank_from"]) / 0.18, 0.0, 1.0) * cfg["bank_m"]
        low = np.clip((-v - cfg["low_from"]) / 0.18, 0.0, 1.0) * cfg["low_m"]
        uneven = 1.0 + 0.3 * noise.smooth_fbm(ctx.x[m], ctx.z[m], 14.0, ctx.seed + SEED + 5, 2)
        e = d[m] - verge
        rise = stages.smoothstep(0.0, face, e) * (1.0 - stages.smoothstep(face + top, face + top + back, e))
        ditch = np.clip(1.0 - np.abs(d[m] - verge) / verge, 0.0, 1.0) * cfg["ditch_m"] * (low <= 0.0)
        out[m] = (bank - low) * uneven * rise - ditch
    return out * free * stages.smoothstep(1.0, reach, room)
