"""Joins finished worlds into one larger world.

  python3 -m tools.worldgen join --plan P.json --out DIR

Every part is a world made by `generate`, with its own map from 0 to its size.
The plan says where each lies on the joined map (map metres, which may be below
zero: the corner of the joined map is kept in meta.json) and what of it is
used:

  {"corner_m": lowest x and z of the joined map, "size_m": its side,
   "seam": {"fade_m": width of the band in which the ground of two parts is
            eased into one another, "wander_m", "per_m": how far the seam
            sways to both sides, and over what length},
   "outer": {"range": [from, to], "cells", "far_m": over how much of the ring
             the land beyond two parts is eased, "height_scale": metres per
             step of its heights if not the map's (for higher mountains)},
   "parts": [{"dir": its world files, "sketch": its sketch, "at": [x, z] of its
              corner, "box": [x0, z0, x1, z1] in which it is used; at a seam
              its map has to go on for the width of the seam beyond it;
              "land": the same for the land outside its map, if that goes
              farther than its box}],
   "bare": {"rough_m", "per_m"}: crags on the land no part covers}

Wherever no part's map reaches stands the land of the parts' outer rings, that
of the first unless the "land" of another lies there, without trees or things. A later part lies over
the ones before it. Heights, colours and the ground mask are eased over the
seam; every tree, thing and kind of land belongs to the part that is stronger
at its place. Water must lie clear of a seam, or the plan is refused. Things
keep the id they had, moved up by the number of the part, so what was saved
about the first part still holds.
"""
import hashlib
import json
import os
import types

import numpy as np

from . import crowns, derive, files, noise, objects, outer, placement, water
from .grid import Grid

SEED_SEAM, SEED_BARE = 1951, 1987
SWAY = 1.6  # the noise stays within about 0.6
IDS_PER_PART = 256 << 20  # a part has at most 16 x 16 regions


class Part:
    """One world of the plan, read as far as it is needed."""

    def __init__(self, spec, sk, meta):
        self.dir, self.sk, self.meta = spec["dir"], sk, meta
        self.at = [float(v) for v in spec["at"]]
        self.box = [float(v) for v in spec.get("box", [*self.at, self.at[0] + meta["size_m"], self.at[1] + meta["size_m"]])]
        self.land = [float(v) for v in spec.get("land", self.box)]
        self.size = float(meta["size_m"])

    def covers(self, x, z):
        """Whether its own map reaches the points."""
        return (x >= self.at[0]) & (x <= self.at[0] + self.size) & (z >= self.at[1]) & (z <= self.at[1] + self.size)

    def raw(self, name, dtype, shape):
        with open(os.path.join(self.dir, name), "rb") as f:
            return np.frombuffer(files.decompress(f.read()), dtype=dtype).reshape(shape)

    def json(self, name):
        with open(os.path.join(self.dir, name), encoding="utf-8") as f:
            return json.load(f)


def smooth(t):
    t = np.clip(t, 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def weight(part, plan, x, z):
    """How much of a part is used at map points, 1 well inside its box. Sides
    of the box on the edge of the joined map are no seams."""
    lo, hi = float(plan["corner_m"]), float(plan["corner_m"]) + float(plan["size_m"])
    seam = plan["seam"]
    x, z = np.broadcast_arrays(np.asarray(x, dtype=np.float64), np.asarray(z, dtype=np.float64))
    sway = float(seam["wander_m"]) * SWAY * noise.smooth_fbm(x, z, float(seam["per_m"]), SEED_SEAM, 3)
    x0, z0, x1, z1 = part.box
    d = np.full(x.shape, np.inf)
    for side, open_ in ((x - x0, x0 <= lo), (x1 - x, x1 >= hi), (z - z0, z0 <= lo), (z1 - z, z1 >= hi)):
        if not open_:
            d = np.minimum(d, side)
    return smooth(0.5 + np.where(np.isinf(d), 1e9, d + sway) / float(seam["fade_m"]))


def _window(part, corner, cell, count, points):
    """Slices of the joined grid and of the part's grid that cover each other.
    `points`: samples on the grid lines (one more than cells)."""
    out = []
    n = int(round(part.size / cell)) + points
    for k in (1, 0):
        first = int(round((part.at[k] - corner) / cell))
        lo, hi = max(first, 0), min(first + n, count)
        out.append((slice(lo, hi), slice(lo - first, hi - first)))
    return (out[0][0], out[1][0]), (out[0][1], out[1][1])


def _weights_on(part, plan, corner, cell, win, middle):
    """The weight on a window of a grid, worked out every 16 m and read back
    between (the noise at every sample would take minutes)."""
    z, x = (corner + (np.arange(w.start, w.stop) + (0.5 if middle else 0.0)) * cell for w in win)
    step = 16.0
    g = Grid(x[0] - step, z[0] - step, step, int((x[-1] - x[0]) / step) + 4, int((z[-1] - z[0]) / step) + 4)
    coarse = weight(part, plan, *g.coords())
    fx, fz = (x - g.x0) / step, (z - g.z0) / step
    i, j = fx.astype(int), fz.astype(int)
    u, v = (fx - i).astype(np.float32), (fz - j).astype(np.float32)
    coarse = coarse.astype(np.float32)
    rows = coarse[j] * (1 - v[:, None]) + coarse[j + 1] * v[:, None]
    return rows[:, i] * (1 - u) + rows[:, i + 1] * u


def base_heights(parts, plan, sample, n):
    """The ground of the outer land of the parts over the whole map, for
    where no part's own map reaches."""
    corner = float(plan["corner_m"])
    cell = float(parts[0].sk["outer"]["cell_m"])
    lo = corner - 2 * cell
    count = int(round((float(plan["size_m"]) + 4 * cell) / cell))
    ring = shared_land(parts, plan, lo, count)
    f = (np.arange(n) * sample + corner - lo) / cell
    # quadratic B-spline: no creases on the cells
    j = np.floor(f + 0.5).astype(int)
    s = (f - j).astype(np.float32)
    w = [0.5 * (0.5 - s) ** 2, 0.75 - s * s, 0.5 * (0.5 + s) ** 2]
    ring = ring.astype(np.float32)
    rows = sum(w[k][:, None] * ring[j + k - 1] for k in range(3))
    return sum(w[k] * rows[:, j + k - 1] for k in range(3))


def ring_heights(part, lo, cells):
    """The outer land of a part on a grid from `lo` (joined map metres) on."""
    sk = dict(part.sk)
    cell = float(sk["outer"]["cell_m"])
    if part.at[0] != part.at[1]:
        # the ring is a square of its own map: take one that covers both axes
        first = min(lo - part.at[0], lo - part.at[1])
        more = int(round(abs(part.at[0] - part.at[1]) / cell))
        sk["outer"] = dict(sk["outer"], range=[first, first + (cells + more) * cell], cells=cells + more)
        h = outer.heights(sk)
        c, r = (int(round((lo - a - first) / cell)) for a in part.at)
        return h[r : r + cells + 1, c : c + cells + 1]
    sk["outer"] = dict(sk["outer"], range=[lo - part.at[0], lo - part.at[0] + cells * cell], cells=cells)
    return outer.heights(sk)


def shared_land(parts, plan, lo, cells):
    """The outer land of all parts on a grid from `lo` on: that of the first,
    and over it that of each later part where its "land" lies (its box, if it
    names none), eased over outer.far_m."""
    corner = float(plan["corner_m"])
    a = lo + np.arange(cells + 1) * float(parts[0].sk["outer"]["cell_m"])
    x, z = np.meshgrid(a, a)
    out = ring_heights(parts[0], lo, cells)
    lo_m, hi_m = corner, corner + float(plan["size_m"])
    for part in parts[1:]:
        # beyond the edge of the map a part goes on as far as its land goes there
        x0, z0, x1, z1 = part.land
        d = np.full(x.shape, np.inf)
        for side, open_ in ((x - x0, x0 <= lo_m), (x1 - x, x1 >= hi_m), (z - z0, z0 <= lo_m), (z1 - z, z1 >= hi_m)):
            if not open_:
                d = np.minimum(d, side)
        w = smooth(0.5 + np.where(np.isinf(d), 1e9, d) / float(plan["outer"]["far_m"]))
        out = out * (1.0 - w) + ring_heights(part, lo, cells) * w
    return out


def rough(h, parts, plan, sample):
    """Crags on the bare land no part covers, which else is as smooth as its
    coarse grid: "bare" = {"rough_m", "per_m"}, less on flat ground."""
    cfg, corner = plan.get("bare"), float(plan["corner_m"])
    if not cfg:
        return h
    n, step = h.shape[0], 256
    for j in range(0, n, step):
        for i in range(0, n, step):
            at = slice(j, min(j + step, n)), slice(i, min(i + step, n))
            x, z = (corner + np.arange(w.start, w.stop) * sample for w in (at[1], at[0]))
            cx, cz = np.meshgrid(np.append(x[::32], x[-1]), np.append(z[::32], z[-1]))
            if np.max([weight(p, plan, cx, cz) * p.covers(cx, cz) for p in parts], axis=0).min() > 0.999:
                continue
            own = h[at]
            steep = np.clip(np.hypot(*np.gradient(own.astype(np.float64), sample)) / 0.5, 0.0, 1.0) if min(own.shape) > 1 else 0.0
            gx, gz = np.meshgrid(x, z)
            crag = 1.0 - 2.4 * np.abs(noise.smooth_fbm(gx, gz, float(cfg["per_m"]), SEED_BARE, 4))
            h[at] = own + (float(cfg["rough_m"]) * steep * crag).astype(h.dtype)
    return h


def outer_ring(parts, plan, height, sample):
    """Heights of the joined outer ring; it meets the joined map at its edge."""
    o, corner = plan["outer"], float(plan["corner_m"])
    cell, lo, cells = float(parts[0].sk["outer"]["cell_m"]), float(o["range"][0]), int(o["cells"])
    out = shared_land(parts, plan, lo, cells)
    sk = {"size_m": plan["size_m"], "sample_m": sample, "outer": dict(parts[0].sk["outer"], range=[lo - corner, lo - corner + cells * cell], cells=cells)}
    return outer.meet(out, sk, height)


def join_heights(parts, plan, sample):
    n = int(round(float(plan["size_m"]) / sample)) + 1
    corner = float(plan["corner_m"])
    out = rough(base_heights(parts, plan, sample, n), parts, plan, sample)
    for part in parts:
        k = int(round(part.size / sample)) + 1
        own = files.decode_height(part.raw("height.bin", "<u2", (k, k)), part.sk).astype(np.float32)
        win, src = _window(part, corner, sample, n, 1)
        w = _weights_on(part, plan, corner, sample, win, False)
        out[win] += (own[src] - out[win]) * w
    return out


def join_layer(parts, plan, name, cell, bands, start, eased):
    """A picture of the ground: eased over the seams, or by owner."""
    corner = float(plan["corner_m"])
    out = start
    count = out.shape[0]
    for part in parts:
        k = int(round(part.size / cell))
        if name == "macro.png":
            from PIL import Image

            Image.MAX_IMAGE_PIXELS = None
            own = np.asarray(Image.open(os.path.join(part.dir, name)).convert("RGB"))
        else:
            own = part.raw(name, np.uint8, (k, k, bands) if bands > 1 else (k, k))
        win, src = _window(part, corner, cell, count, 0)
        w = _weights_on(part, plan, corner, cell, win, True)
        if eased:
            ww = w[..., None] if bands > 1 else w
            out[win] = np.floor(out[win] * (1.0 - ww) + own[src] * ww + 0.5).astype(np.uint8)
        else:
            take = w > 0.5
            out[win] = np.where(take[..., None] if bands > 1 else take, own[src], out[win])
    return out


def owner_at(parts, plan, x, z):
    """Number of the part each point belongs to (-1: none), the same rule as
    for the ground: a later part where it is more than half."""
    who = np.full(np.asarray(x).shape, -1, dtype=np.int16)
    for i, part in enumerate(parts):
        who[weight(part, plan, x, z) > 0.5] = i
    return who


def join_trees(parts, plan):
    recs = {k: [] for k in ("model", "x", "z", "yaw", "scale")}
    corner = float(plan["corner_m"])
    for i, part in enumerate(parts):
        folder = os.path.join(part.dir, "trees")
        for name in sorted(os.listdir(folder)):
            if not name.endswith(".bin"):
                continue
            cx, cz = (int(v) for v in name[:-4].split("_"))
            with open(os.path.join(folder, name), "rb") as f:
                r = placement.decode_chunk(files.decompress(f.read()))
            x = r["x"] / placement.POS_UNITS_PER_M + cx * placement.CHUNK_M + part.at[0]
            z = r["z"] / placement.POS_UNITS_PER_M + cz * placement.CHUNK_M + part.at[1]
            keep = owner_at(parts, plan, x, z) == i
            for key, v in (("model", r["m"]), ("x", x - corner), ("z", z - corner), ("yaw", r["yaw"]), ("scale", r["s"])):
                recs[key].append(np.asarray(v)[keep])
    return {k: np.concatenate(v) for k, v in recs.items()}


def join_things(parts, plan, height, sample):
    """Region documents of the joined map, in map metres."""
    corner, per_side = float(plan["corner_m"]), int(np.ceil(float(plan["size_m"]) / objects.REGION_M))
    docs = {}
    for i, part in enumerate(parts):
        k = int(round(part.size / sample)) + 1
        own = files.decode_height(part.raw("height.bin", "<u2", (k, k)), part.sk).astype(np.float32)
        rows, where = [], []
        folder = os.path.join(part.dir, "regions")
        for name in sorted(os.listdir(folder)):
            if name == "index.json":
                continue
            for kind, types_ in part.json("regions/" + name)["objects"].items():
                for tid, items in types_.items():
                    rows += items
                    where += [(kind, tid)] * len(items)
        if not rows:
            continue
        px, pz = np.array([r[1] for r in rows], float), np.array([r[3] for r in rows], float)
        x, z = px + part.at[0], pz + part.at[1]
        mine = owner_at(parts, plan, x, z) == i
        moved = files.height_tri(height, sample, x - corner, z - corner) - files.height_tri(own, sample, px, pz)
        for (kind, tid), row, qx, qz, dy, ok in zip(where, rows, x, z, moved, mine):
            if not ok:
                continue
            r = tuple(min(max(int((v - corner) // objects.REGION_M), 0), per_side - 1) for v in (qx, qz))
            d = docs.setdefault(r, {"version": objects.REGION_FILE_VERSION, "region": list(r), "objects": {}})
            d["objects"].setdefault(kind, {}).setdefault(tid, []).append(
                [row[0] + i * IDS_PER_PART, round(float(qx), 2), round(float(row[2] + dy), 2), round(float(qz), 2), *row[4:]]
            )
    return docs


def _shifted(points, at):
    return [[round(p[0] + at[0], 3), round(p[1] + at[1], 3), *p[2:]] for p in points]


def join_water(parts, plan):
    """(document, errors): water that a seam runs through is an error."""
    out, errors = {"sea_level_y": parts[0].json("water.json")["sea_level_y"], "lakes": [], "rivers": []}, []

    def own(i, name, points):
        q = np.array(points, dtype=float)
        share = weight(parts[i], plan, q[:, 0], q[:, 1])
        for later in parts[i + 1 :]:
            share = share * (1.0 - weight(later, plan, q[:, 0], q[:, 1]))
        if share.max() < 0.02:
            return False
        if share.min() < 0.98:
            errors.append(f"water: a seam runs through {name}")
        return True

    for i, part in enumerate(parts):
        doc = part.json("water.json")
        for lake in doc["lakes"]:
            points = _shifted(lake["polygon"], part.at)
            if own(i, lake["id"], points):
                out["lakes"].append(dict(lake, polygon=points))
        for river in doc["rivers"]:
            points = _shifted(river["centre"], part.at)
            if own(i, river["id"], points):
                falls = [dict(f, x=round(f["x"] + part.at[0], 3), z=round(f["z"] + part.at[1], 3)) for f in river.get("falls", [])]
                out["rivers"].append(dict(river, centre=points, **({"falls": falls} if "falls" in river else {})))
    ids = [w["id"] for w in out["lakes"] + out["rivers"]]
    errors += [f"water: {name} is there twice" for name in sorted({n for n in ids if ids.count(n) > 1})]
    return out, errors


def join_lists(parts, plan, height, sample):
    """The way file and the place file."""
    corner, ways, pois = float(plan["corner_m"]), [], []
    for i, part in enumerate(parts):
        for way in part.json("roads.json")["ways"]:
            ways.append(dict(way, points=_shifted(way["points"], part.at)))
        for p in part.json("pois.json")["pois"]:
            x, z = p["x"] + part.at[0], p["z"] + part.at[1]
            if owner_at(parts, plan, np.array([x]), np.array([z]))[0] == i:
                y = float(files.height_tri(height, sample, x - corner, z - corner))
                pois.append(dict(p, x=round(x, 3), z=round(z, 3), y=round(y, 2)))
    return {"ways": ways}, {"pois": pois}


def load(plan):
    from . import sketch as sketch_io

    parts = []
    for spec in plan["parts"]:
        with open(os.path.join(spec["dir"], "meta.json"), encoding="utf-8") as f:
            meta = json.load(f)
        parts.append(Part(spec, sketch_io.load(spec["sketch"]), meta))
    return parts


def check_plan(parts, plan):
    errors = []
    first, lo = parts[0].meta, float(plan["corner_m"])
    hi = lo + float(plan["size_m"])
    reach = float(plan["seam"]["fade_m"]) / 2.0 + SWAY * float(plan["seam"]["wander_m"])
    for part in parts:
        for key in ("sample_m", "height_offset_m", "height_scale", "origin_offset_m", "sea_level_y"):
            if part.meta[key] != first[key]:
                errors.append(f"{part.dir}: {key} differs from the first part")
        # the texels of every layer have to fall on those of the joined map
        step = max(float(part.sk["derive"].get("biome_cell_m", 16.0)), float(part.sk.get("crowns", {}).get("cell_m", 1.0)))
        if any((v - lo) % step for v in part.at):
            errors.append(f"{part.dir}: its corner is not on the lines of the cells of {step:g} m")
        for k in range(2):
            low, high = part.box[k] - part.at[k], part.at[k] + part.size - part.box[k + 2]
            if low < (0.0 if part.box[k] <= lo else reach) or high < (0.0 if part.box[k + 2] >= hi else reach):
                errors.append(f"{part.dir}: its map has to go on for {reach:g} m beyond its box at every seam")
    return errors


def bare_ground(part, height, sample, corner, cell, count):
    """Colours of land without a part: the first part's layers by slope."""
    cfg = part.sk["derive"]["macro"]
    step = int(round(cell / sample))
    h = height[step // 2 :: step, step // 2 :: step][:count, :count]
    gz, gx = np.gradient(h, cell)
    slope = np.degrees(np.arctan(np.hypot(gx, gz)))
    out = np.empty((count, count, 3), dtype=np.uint8)
    out[:] = np.asarray(cfg["layers"][cfg["biome_layer"].get("rocky_hills", next(iter(cfg["biome_layer"].values())))], dtype=np.uint8)
    for limit, layer in sorted(cfg["slope_layers"]):
        out[slope > limit] = np.asarray(cfg["layers"][layer], dtype=np.uint8)
    return out


def box_levels(size_m, node_m):
    """First and last level of the boxes over the ground of a map: the engine
    starts from 2 x 2 or 3 x 3 of them, so a larger map has more levels than
    its parts."""
    side, last = size_m / node_m, 0
    while side > 3:
        side, last = side / 2, last + 1
    return [0, last]


def join(plan, out_dir):
    """Writes the joined world; returns the errors (nothing is written then)."""
    from PIL import Image
    import io

    parts = load(plan)
    errors = check_plan(parts, plan)
    if errors:
        return errors
    waters, errors = join_water(parts, plan)
    if errors:
        return errors
    sample, corner, size = float(parts[0].meta["sample_m"]), float(plan["corner_m"]), float(plan["size_m"])
    os.makedirs(out_dir, exist_ok=True)
    height = join_heights(parts, plan, sample)
    sk0 = parts[0].sk
    encoded = files.encode_height(height, sk0)
    height = files.decode_height(encoded, sk0).astype(np.float32)
    n = height.shape[0]
    # what the derived layers read of a run: the ground and its grid, from 0
    boxes = dict(sk0["derive"], minmax_lods=box_levels(size, float(sk0["derive"]["minmax_node_m"])))
    ctx = types.SimpleNamespace(grid=Grid(0.0, 0.0, sample, n, n), sketch=dict(sk0, size_m=size, derive=boxes), layers={"height": height})
    out = {"height.bin": files.compress(encoded.tobytes()), "minmax.bin": files.compress(derive.minmax_bytes(ctx, encoded))}
    del encoded
    out["normal.bin"] = files.compress(derive.normal_bytes(ctx))
    texels = int(round(size / 4.0))
    bcell = float(sk0["derive"].get("biome_cell_m", 16.0))
    names = {b["name"]: b["id"] for b in sk0["biomes"]}
    bare = np.full((int(round(size / bcell)),) * 2, names.get("rocky_hills", 0), dtype=np.uint8)
    out["biome.bin"] = files.compress(join_layer(parts, plan, "biome.bin", bcell, 1, bare, False).tobytes())
    mask = join_layer(parts, plan, "mask.bin", 4.0, 4, np.zeros((texels, texels, 4), dtype=np.uint8), True)
    out["mask.bin"] = files.compress(mask.tobytes())
    del mask
    macro = join_layer(parts, plan, "macro.png", 4.0, 3, bare_ground(parts[0], height, sample, corner, 4.0, texels), True)
    buf = io.BytesIO()
    Image.fromarray(macro, "RGB").save(buf, format="PNG", compress_level=6)
    out["macro.png"] = buf.getvalue()
    del macro
    if "crowns" in sk0:
        cell = float(sk0["crowns"]["cell_m"])
        first = crowns.rgba(sk0, sk0["world_seed"])
        start = np.zeros((int(round(size / cell)),) * 2 + (4,), dtype=np.uint8)
        start[:] = np.median(first.reshape(-1, 4), axis=0).astype(np.uint8)
        out["crowns.bin"] = files.compress(join_layer(parts, plan, "crowns.bin", cell, 4, start, True).tobytes())
    ring = outer_ring(parts, plan, height, sample)
    step = float(plan["outer"].get("height_scale", sk0["height_encoding"]["scale"]))
    coarse = {"height_encoding": dict(sk0["height_encoding"], scale=step)}
    out["outer.bin"] = files.compress(files.encode_height(ring, coarse).tobytes())
    ways, places = join_lists(parts, plan, height, sample)
    for name, doc in (("water.json", waters), ("roads.json", ways), ("pois.json", places)):
        out[name] = water.dumps(doc).encode("ascii")
    hashes = {name: files.write(os.path.join(out_dir, name), data) for name, data in out.items()}
    for name, text in (
        ("trees/index.json", placement.write_tree_files(join_trees(parts, plan), out_dir)),
        ("regions/index.json", objects.write_region_files(join_things(parts, plan, height, sample), out_dir)),
    ):
        hashes[name] = hashlib.sha256(text).hexdigest()
    # the engine's zero lies in the middle, so that no place is further from it
    # than need be (positions get coarser with the distance); saves hold map metres
    middle = corner + size / 2.0
    meta = files.meta(dict(sk0, size_m=plan["size_m"], origin_offset_m=int(middle) if middle == int(middle) else middle), hashes)
    meta.update(corner_m=plan["corner_m"], outer_corner_m=plan["outer"]["range"][0], outer_cells=plan["outer"]["cells"])
    if "height_scale" in plan["outer"]:
        meta["outer_height_scale"] = step
    files.write(os.path.join(out_dir, "meta.json"), files.meta_text(meta).encode("ascii"))
    # in metres from the corner, as the engine's check reads them
    points = files.height_points(height, dict(sk0, size_m=size))
    files.write(os.path.join(out_dir, "height_points.json"), (json.dumps(points) + "\n").encode("ascii"))
    return []
