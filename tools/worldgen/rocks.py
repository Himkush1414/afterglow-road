"""Stage 14 rocks: large rocks and boulders of the landscape, from the
sketch's "rocks" list. A rule with "placed" names single rocks ([type, x, z,
width m, moss]); "on_lots" stands a model on every building lot of a kind, its
front to the yard ({archetype: [types, width m]}); "walls" sets pieces end to
end along lines and around lots, with gaps, and none where a way goes through
({"types", "piece_m", "gaps", "lines": [[[x, z], ...]], "around": {archetype:
[x0, z0, x1, z1]} in the lot's own axes}); any other puts groups on the ground: a parent rock and
smaller ones around it, mostly downhill, with sizes that follow a power law.
A rock stands as deep as the lowest ground under its rim asks, so that no
side of it floats. Ways, places and footpaths stay clear."""
import math

import numpy as np

from . import footpaths, geometry, lots, placement, stages

SEED = 1901
MODEL_M = 2.0  # the models are this wide at a scale of 1
RIM = np.arange(8) * (math.pi / 4.0)
FAR_M = 12.0  # distances are looked at up to here
CLEAR_M = 1.5  # between a rock and a way, a place or a footpath


class Ground:
    """Height at any point, and how far the ways, running waters, footpaths and
    places are that rocks keep off."""

    def __init__(self, ctx, gd):
        self.h, self.g = ctx.layers["height"], ctx.grid
        sk, g = ctx.sketch, gd["grid"]
        lines = [(r["points"], float(r["core_m"])) for r in ctx.roads]
        cfg = sk.get("footpaths")
        if cfg:
            lines += [(footpaths.centre_line(cfg, ln, ctx.seed), footpaths.line_width(cfg, ln) / 2.0) for ln in cfg["lines"]]
        lines += [(w["pts"], float(w["width"].max()) / 2.0) for w in stages.water_lines(sk)]
        self.free, self.fine = np.full(gd["x"].shape, FAR_M), g
        for pts, half in lines:
            self.free = np.minimum(self.free, geometry.polyline_distance(g, pts, FAR_M + half) - half)
        for lot in ctx.lots:
            win = lots._window_on(g, gd["x"], gd["z"], lot, FAR_M)
            if win is not None:
                self.free[win[0]] = np.minimum(self.free[win[0]], win[1])

    @staticmethod
    def _at(a, g, x, z):
        fx = np.clip((np.asarray(x) - g.x0) / g.sample_m, 0, g.nx - 1.001)
        fz = np.clip((np.asarray(z) - g.z0) / g.sample_m, 0, g.nz - 1.001)
        i, j = fx.astype(np.int64), fz.astype(np.int64)
        u, v = fx - i, fz - j
        top, low = a[j, i] * (1 - u) + a[j, i + 1] * u, a[j + 1, i] * (1 - u) + a[j + 1, i + 1] * u
        return top * (1 - v) + low * v

    def height(self, x, z):
        return self._at(self.h, self.g, x, z)

    def clear(self, x, z, r):
        """Does a disc keep off everything it must?"""
        return float(self._at(self.free, self.fine, x, z)) >= min(r + CLEAR_M, FAR_M)


def sizes(rng, n, lo, hi, q):
    """n diameters between lo and hi with a power-law tail of exponent q."""
    return lo * (1.0 - rng.random(n) * (1.0 - (lo / hi) ** q)) ** (-1.0 / q)


def _allowed(gd, rule):
    """Texels where parents of a rule may stand."""
    ok = gd["open"] & ~gd["water"]
    names = {n: b for b, n in gd["names"].items()}
    if "biomes" in rule:
        ok = ok & np.isin(gd["biome"], [names[b] for b in rule["biomes"]])
    lo, hi = rule.get("slope_deg", [0.0, 40.0])
    ok = ok & (gd["slope"] >= lo) & (gd["slope"] <= hi)
    if "height_m" in rule:
        ok = ok & (gd["height"] >= rule["height_m"][0]) & (gd["height"] <= rule["height_m"][1])
    if "disc" in rule:
        d = rule["disc"]
        ok = ok & (np.hypot(gd["x"] - d["x"], gd["z"] - d["z"]) < d["r"])
    return ok


def _parents(rng, ctx, gd, rule, cell_m):
    """Candidate points of a rule in random order, more than it needs."""
    want = int(rule["groups"])
    if "lake" in rule:  # along the shore, some of them in the water
        lk = next(k for k in geometry.lakes(ctx.sketch) if k["id"] == rule["lake"])
        ring = geometry.lake_outline(lk, 400)
        at = ring[rng.integers(0, len(ring), want * 6)]
        off = rng.uniform(*rule["shore_m"], want * 6)
        mid = np.array([lk["x"], lk["z"]])
        out = at - mid
        return at + out / np.maximum(np.hypot(*out.T), 1e-6)[:, None] * off[:, None]
    ok = _allowed(gd, rule)
    if ok.sum() < want:
        return np.zeros((0, 2))
    if "steep_near" in rule:  # below crags: more likely where steep ground is near
        k = int(rule["steep_near"]["m"] / cell_m)
        near = _near(gd["slope"] > rule["steep_near"]["deg"], k)
        ok = ok & near
    sel = np.flatnonzero(ok)
    if not sel.size:
        return np.zeros((0, 2))
    c = rng.choice(sel, size=want * 4)
    return np.stack([gd["x"].ravel()[c], gd["z"].ravel()[c]], axis=1) + rng.uniform(-0.5, 0.5, (c.size, 2)) * cell_m


def _near(mask, k):
    """Is anything set within k cells (a square) of each cell?"""
    c = np.pad(np.cumsum(np.cumsum(mask, 0), 1), ((1, 0), (1, 0)))
    nz, nx = mask.shape
    j0, j1 = np.clip(np.arange(nz) - k, 0, nz), np.clip(np.arange(nz) + k + 1, 0, nz)
    i0, i1 = np.clip(np.arange(nx) - k, 0, nx), np.clip(np.arange(nx) + k + 1, 0, nx)
    return (c[np.ix_(j1, i1)] - c[np.ix_(j0, i1)] - c[np.ix_(j1, i0)] + c[np.ix_(j0, i0)]) > 0


def place(ctx, gd, cell_m=placement.CELL_M):
    """(rows, plan): rows [(type, x, z, yaw degrees, (scale, drop m, moss 0..1
    and beside a lake its level), radius m)] and {rule id: (groups wanted,
    groups placed)}."""
    rows, plan = [], {}
    if not ctx.sketch.get("rocks"):
        return rows, plan
    ground = Ground(ctx, gd)
    size = float(ctx.sketch["size_m"])
    taken = {}

    def free(x, z, r):
        k = 16.0
        for j in range(int((z - r - 8) // k), int((z + r + 8) // k) + 1):
            for i in range(int((x - r - 8) // k), int((x + r + 8) // k) + 1):
                for ox, oz, o in taken.get((i, j), ()):
                    if math.hypot(x - ox, z - oz) < 0.8 * (r + o):
                        return False
        return True

    def keep(x, z, r):
        for j in range(int((z - r) // 16), int((z + r) // 16) + 1):
            for i in range(int((x - r) // 16), int((x + r) // 16) + 1):
                taken.setdefault((i, j), []).append((x, z, r))

    lakes = geometry.lakes(ctx.sketch)

    def put(rng, rule, kinds, x, z, d, anywhere=False):
        r = d / 2.0
        if not (r < x < size - r and r < z < size - r) or not (anywhere or (free(x, z, r) and ground.clear(x, z, r))):
            return False
        rim = ground.height(x + 0.8 * r * np.cos(RIM), z + 0.8 * r * np.sin(RIM))
        mid = float(ground.height(x, z))
        drop = max(mid - float(rim.min()), 0.0)
        if drop > 0.9 * d and not anywhere:  # it would vanish in the slope
            return False
        extra = [round(d / MODEL_M, 2), round(drop, 2), round(float(np.clip(rule.get("moss", 0.3) + rng.normal(0.0, 0.12), 0.0, 1.0)), 2)]
        extra += [float(lk["level"]) for lk in lakes if float(geometry.lake_edge_distance(x, z, lk)) < r + 4.0 or float(geometry.lake_rho(x, z, lk)) < 1.0][:1]
        rows.append((kinds[rng.integers(len(kinds))], x, z, int(rng.integers(0, 360)), tuple(extra), r))
        keep(x, z, r)
        return True

    named = [r for r in ctx.sketch["rocks"] if "placed" in r]  # these come first and keep their place
    for rule in named:
        rng = np.random.default_rng([int(ctx.seed), SEED, len(rule["placed"])])
        done = sum(put(rng, dict(rule, moss=moss), [kind], x, z, d, True) for kind, x, z, d, moss in rule["placed"])
        plan[rule["id"]] = (len(rule["placed"]), int(done))
    built = [r for r in ctx.sketch["rocks"] if "on_lots" in r or "walls" in r]
    for n, rule in enumerate(built):
        new = _built(ctx, ground, rule, n)
        rows += new
        for _, x, z, _, _, r in new:
            keep(x, z, r)
        plan[rule["id"]] = (len(new), len(new))
    for n, rule in enumerate(r for r in ctx.sketch["rocks"] if "placed" not in r and r not in built):
        rng = np.random.default_rng([int(ctx.seed), SEED, n])
        lo, hi = rule["size_m"]
        placed = 0
        for x, z in _parents(rng, ctx, gd, rule, cell_m):
            if placed >= rule["groups"]:
                break
            d = float(sizes(rng, 1, lo, hi, rule["power"])[0])
            if not put(rng, rule, rule["types"], float(x), float(z), d):
                continue
            placed += 1
            e = max(d, 2.0)
            gx = float(ground.height(x + e, z) - ground.height(x - e, z))
            gz = float(ground.height(x, z + e) - ground.height(x, z - e))
            for m in sizes(rng, int(rng.integers(rule["around"][0], rule["around"][1] + 1)), 0.08 * d, 0.5 * d, 2.0):
                a, far = rng.uniform(0, 2 * math.pi), d * (0.5 + rng.exponential(0.6)) + m / 2.0
                k = min(math.hypot(gx, gz) / (2.0 * e), 1.0) * d * 0.8 / max(math.hypot(gx, gz), 1e-6)  # downhill
                if m >= rule.get("least_m", 0.35):
                    put(rng, rule, rule.get("small", rule["types"]), float(x) + math.cos(a) * far - gx * k, float(z) + math.sin(a) * far - gz * k, float(m))
        plan[rule["id"]] = (int(rule["groups"]), placed)
    return rows, plan


def _along(line, piece_m):
    """Middles, headings (radians, x toward z) and lengths of equal pieces of
    about piece_m on each stretch of a line."""
    for a, b in zip(line, line[1:]):
        length = math.hypot(b[0] - a[0], b[1] - a[1])
        n = max(round(length / piece_m), 1)
        for k in range(n):
            t = (k + 0.5) / n
            yield a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, math.atan2(b[1] - a[1], b[0] - a[0]), length / n


def _built(ctx, ground, rule, n):
    """Rows of an "on_lots" or a "walls" rule."""
    rng = np.random.default_rng([int(ctx.seed), SEED, 7000 + n])
    out = []

    def add(types, x, z, heading, width, feet, r):
        mid = float(ground.height(x, z))
        drop = max(mid - min(float(ground.height(*f)) for f in feet), 0.0)
        moss = float(np.clip(rule.get("moss", 0.4) + rng.normal(0.0, 0.12), 0.0, 1.0))
        kind = types[int(rng.integers(len(types)))]
        out.append((kind, x, z, round(-math.degrees(heading)) % 360, (round(width / MODEL_M, 2), round(drop, 2), round(moss, 2)), r))

    lots_of = [lot for lot in ctx.lots if "archetype" in lot]
    for lot in lots_of:
        types, width = rule.get("on_lots", {}).get(lot["archetype"], (None, 0.0))
        if types:
            add(types, lot["x"], lot["z"], math.radians(lot["yaw_deg"]), width, [(lot["x"], lot["z"])], width / 2.0)
    cfg = rule.get("walls")
    if not cfg:
        return out
    lines = [list(line) for line in cfg.get("lines", [])]
    for lot in lots_of:
        box = cfg.get("around", {}).get(lot["archetype"])
        if box:
            a = math.radians(lot["yaw_deg"])
            ring = [(box[0], box[1]), (box[2], box[1]), (box[2], box[3]), (box[0], box[3]), (box[0], box[1])]
            lines.append([(lot["x"] + u * math.cos(a) - v * math.sin(a), lot["z"] + u * math.sin(a) + v * math.cos(a)) for u, v in ring])
    for line in lines:
        for x, z, heading, long in _along(line, cfg["piece_m"]):
            ends = [(x + k * long * math.cos(heading), z + k * long * math.sin(heading)) for k in (-0.5, -0.25, 0.25, 0.5)]
            blocked = any(float(Ground._at(ground.free, ground.fine, *e)) < 1.0 for e in [(x, z), *ends])
            if not blocked and rng.random() >= cfg.get("gaps", 0.0):
                add(cfg["types"], x, z, heading, long * 1.02, ends, long * 0.45)
    return out


def covered(rows, gd, cell_m=placement.CELL_M):
    """Texels under a rock, where no tree or thing may stand."""
    out = np.zeros(gd["x"].shape, dtype=bool)
    for _, x, z, _, _, r in rows:
        r = r + 0.4
        j0, i0 = max(int((z - r) // cell_m), 0), max(int((x - r) // cell_m), 0)
        win = (slice(j0, int((z + r) // cell_m) + 1), slice(i0, int((x + r) // cell_m) + 1))
        out[win] |= np.hypot(gd["x"][win] - x, gd["z"][win] - z) < r + cell_m * 0.35
    return out
