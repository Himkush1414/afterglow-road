"""Stage 13: layers derived from the final height field, at texel centres
(a texel of c metres covers [c*i, c*(i+1)) and samples the map at its
centre, matching the shader UV (xz + 4096) / 8192)."""
import numpy as np

from . import biome, crowns, geometry, stages
from .grid import Grid

DAMP_M = 1.0  # ground up to this high above a lake is as damp as its shore
DRY_M_PER_M = 12.0  # every metre more counts like this many metres away from it


def _require_full_map(ctx):
    g, sk = ctx.grid, ctx.sketch
    n = int(round(sk["size_m"] / g.sample_m)) + 1
    if (g.x0, g.z0, g.nx, g.nz) != (0.0, 0.0, n, n):
        raise ValueError("derived layers need a full-map run")


def texel_samples(ctx, cell_m):
    """Row and column sample indices of the texel centres for a texel size."""
    _require_full_map(ctx)
    s = ctx.grid.sample_m
    count = int(round(ctx.sketch["size_m"] / cell_m))
    step, first = int(round(cell_m / s)), int(round(cell_m / 2 / s))
    idx = first + step * np.arange(count)
    return idx, count


def normals(ctx, cell_m=4.0):
    """(n_x, n_z) per texel: normalize(-dh/dx, 1, -dh/dz) by central
    differences over one sample each way."""
    h, s = ctx.layers["height"], ctx.grid.sample_m
    idx, _ = texel_samples(ctx, cell_m)
    r, c = np.meshgrid(idx, idx, indexing="ij")
    dx = (h[r, c + 1] - h[r, c - 1]) / (2 * s)
    dz = (h[r + 1, c] - h[r - 1, c]) / (2 * s)
    inv = 1.0 / np.sqrt(dx * dx + 1.0 + dz * dz)
    return -dx * inv, -dz * inv


def normal_bytes(ctx, cell_m=4.0):
    """Two bytes per texel, x then z: round((n * 0.5 + 0.5) * 255)."""
    nx, nz = normals(ctx, cell_m)
    enc = np.stack([nx, nz], axis=-1) * 0.5 + 0.5
    return np.floor(enc * 255.0 + 0.5).astype(np.uint8).tobytes()


def biome_ids(ctx, cell_m=16.0):
    """Biome id per texel by the sketch rules on the final field."""
    idx, count = texel_samples(ctx, cell_m)
    h = ctx.layers["height"][np.ix_(idx, idx)]
    g = Grid(cell_m / 2, cell_m / 2, cell_m, count, count)
    return biome.classify(ctx.sketch, g, h, ctx.seed, ctx.noise)


def biome_bytes(ctx, cell_m=16.0):
    ids = biome_ids(ctx, cell_m)
    if ids.min() < 0 or ids.max() > 255:
        raise ValueError("a texel has no biome or an id beyond a byte")
    return ids.astype(np.uint8).tobytes()


def pit_mud(ctx, g, x, z):
    """0..1 per texel: mud in the pits at least `mud_depth_m` deep, full in
    the middle and gone at the rim. None without that number."""
    from . import relief

    out = np.zeros(x.shape)
    least = ctx.sketch.get("relief", {}).get("pits", {}).get("mud_depth_m")
    if least is None:
        return out
    for px, pz, r, depth in ctx.pits:
        win = relief.window(g, px, pz, r)
        if depth >= least and win is not None:
            d = np.hypot(x[win] - px, z[win] - pz) / r
            out[win] = np.maximum(out[win], 1.0 - stages.smoothstep(0.35, 1.0, d))
    return out


def above_shore(height, lk):
    """Metres to add to the distance from a lake for ground high above it: a
    cliff at the water is dry on top."""
    return DRY_M_PER_M * np.maximum(height - float(lk["level"]) - DAMP_M, 0.0)


def mask_rgba(ctx, cell_m=4.0):
    """RGBA8 per texel (rows, cols, 4): R way surface (255 inside a way's flat
    cross-section, never inside a lot core; soft along footpaths), G wetness
    (255 in the wet biome, else falling to 0 over `wet_distance_m` from water;
    mud in deep pits and on footpaths), B banks of earth (255 where steep
    ground shows soil and grass instead of rock), A tree cover (0 until
    placement)."""
    from . import footpaths, lots, roads  # all import the stage modules

    sk, cfg = ctx.sketch, ctx.sketch["derive"]
    idx, count = texel_samples(ctx, cell_m)
    g = Grid(cell_m / 2, cell_m / 2, cell_m, count, count)
    x, z = g.coords()
    out = np.zeros((count, count, 4), dtype=np.uint8)
    way = np.zeros((count, count), dtype=bool)
    for rec in ctx.roads:
        way |= geometry.polyline_distance(g, rec["points"], rec["core_m"]) < rec["core_m"]
    for lot in ctx.lots:
        win = lots._window_on(g, x, z, lot)
        if win is not None:
            (rows, cols), d = win
            way[rows, cols] &= d != 0.0
    earth, path_mud = footpaths.cover(ctx, g)
    out[..., 0] = np.where(way, 255, np.floor(255.0 * earth + 0.5))
    reach = float(cfg["wet_distance_m"])
    wet = np.full((count, count), reach)
    for w in roads.water_data(sk, ctx.seed, ctx.noise):
        d, seg, t = geometry.polyline_nearest(g, w["pts"], reach + w["width"].max())
        near = seg >= 0
        half = (w["width"][seg[near]] * (1 - t[near]) + w["width"][seg[near] + 1] * t[near]) / 2.0
        wet[near] = np.minimum(wet[near], np.maximum(d[near] - half, 0.0))
    height = ctx.layers["height"][np.ix_(idx, idx)]
    for lk in geometry.lakes(sk):
        inside = geometry.lakes_rho(x, z, [lk]) < 1.0
        edge = np.where(inside, 0.0, geometry.lakes_edge_distance(x, z, [lk]))
        wet = np.minimum(wet, edge + above_shore(height, lk))
    gval = 255.0 * (1.0 - stages.smoothstep(0.0, reach, wet))
    names = biome.names(sk)
    wet_ids = [i for i, n in names.items() if n == cfg["wet_biome"]]
    bcell = float(cfg.get("biome_cell_m", 16.0))
    k = int(round(bcell / cell_m))  # each biome texel covers k x k mask texels
    bio = np.repeat(np.repeat(biome_ids(ctx, bcell), k, axis=0), k, axis=1)
    gval = np.where(np.isin(bio, wet_ids), 255.0, gval)
    for lk in geometry.lakes(sk):  # named shores of sand and stones instead of mud and reeds
        for sp in lk.get("clean", []):
            gval = gval * stages.smoothstep(0.7 * sp["r"], sp["r"], np.hypot(x - sp["x"], z - sp["z"]))
    gval = np.maximum(gval, 255.0 * np.maximum(pit_mud(ctx, g, x, z), path_mud))
    out[..., 1] = np.floor(gval + 0.5).astype(np.uint8)
    if ctx.earth is not None:
        out[..., 2] = ctx.earth[np.ix_(idx, idx)]
    return out


def mask_bytes(ctx, cell_m=4.0):
    return mask_rgba(ctx, cell_m).tobytes()


def minmax_levels(ctx, encoded):
    """Per level L (lods[0]..lods[1]) the (min, max) arrays of the encoded
    heights over every node of node_m * 2^L metres, rows north to south,
    each over its samples including its far edge."""
    _require_full_map(ctx)
    cfg = ctx.sketch["derive"]
    lo_l, hi_l = cfg["minmax_lods"]
    n = int(round(cfg["minmax_node_m"] / ctx.grid.sample_m))  # samples per level-0 node edge
    h = np.asarray(encoded)
    count = (h.shape[0] - 1) // n

    def reduce(fn):
        body = fn(h[: count * n].reshape(count, n, -1), axis=1)
        rows = fn(np.stack([body, h[n :: n][:count]]), axis=0)  # add each node's far row
        body = fn(rows[:, : count * n].reshape(count, count, n), axis=2)
        return fn(np.stack([body, rows[:, n :: n][:, :count]]), axis=0)  # and far column

    mins, maxs = reduce(np.min), reduce(np.max)
    out = []
    for level in range(hi_l + 1):
        if level >= lo_l:
            out.append((mins, maxs))
        if level < hi_l:
            k = mins.shape[0] // 2
            mins = mins.reshape(k, 2, k, 2).min(axis=(1, 3))
            maxs = maxs.reshape(k, 2, k, 2).max(axis=(1, 3))
    return out


def minmax_bytes(ctx, encoded):
    """Levels in order; per node (row-major) min u16 then max u16."""
    parts = []
    for mins, maxs in minmax_levels(ctx, encoded):
        parts.append(np.stack([mins, maxs], axis=-1).astype("<u2").tobytes())
    return b"".join(parts)


def apply_layer_colours(sk, manifest):
    """Takes the far-distance layer colours from a painted-texture manifest
    (tools.assetgen.paint): each material's mean albedo replaces the colour of
    the macro layer of the same name, and the colours stop being placeholders.
    Raises ValueError when the manifest misses a layer the sketch uses."""
    cfg = sk["derive"]["macro"]
    colours = {m["name"]: m["mean_albedo"] for m in manifest["materials"]}
    missing = sorted(set(cfg["layers"]) - set(colours))
    if missing:
        raise ValueError(f"layer colours: the manifest has no {', '.join(missing)}")
    cfg["layers"] = {name: [int(c) for c in colours[name]] for name in cfg["layers"]}
    cfg["placeholder"] = False
    return cfg["layers"]


def macro_rgb(ctx, mask, cell_m=4.0):
    """Far-distance ground colour per texel (rows, cols, 3) by the shader's
    layer rules: the biome's layer, scree/rock by slope, wetness blending to
    the wet layer, the way layer on way surfaces. Tree tint comes with
    placement (mask A)."""
    cfg = ctx.sketch["derive"]["macro"]
    colour = {k: np.asarray(v, dtype=np.float64) for k, v in cfg["layers"].items()}
    names = biome.names(ctx.sketch)
    bcell = float(ctx.sketch["derive"].get("biome_cell_m", 16.0))
    k = int(round(bcell / cell_m))
    bio = np.repeat(np.repeat(biome_ids(ctx, bcell), k, axis=0), k, axis=1)
    out = np.zeros(bio.shape + (3,))
    for bid, name in names.items():
        out[bio == bid] = colour[cfg["biome_layer"][name]]
    nx, nz = normals(ctx, cell_m)
    slope = np.degrees(np.arccos(np.sqrt(np.maximum(1.0 - nx * nx - nz * nz, 0.0))))
    for limit, layer in sorted(cfg["slope_layers"]):
        out[slope > limit] = colour[layer]
    g = mask[..., 1:2].astype(np.float64) / 255.0
    out = out * (1.0 - g) + colour[cfg["wet_layer"]] * g
    out[mask[..., 0] == 255] = colour[cfg["way_layer"]]
    return np.clip(np.floor(out + 0.5), 0, 255).astype(np.uint8)


def macro_png(ctx, mask, cell_m=4.0, colours=None):
    """PNG bytes (8-bit RGB, sRGB values) of the macro colour map, with the
    leaf colours of the woods (crowns.rgba) if given."""
    import io

    from PIL import Image

    buf = io.BytesIO()
    rgb = macro_rgb(ctx, mask, cell_m)
    if colours is not None:
        rgb = crowns.on_ground(rgb, colours, mask[..., 3], ctx.sketch["crowns"])
    Image.fromarray(rgb, "RGB").save(buf, format="PNG", compress_level=9)
    return buf.getvalue()
