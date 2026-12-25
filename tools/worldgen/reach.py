"""The walkable grid of T-05-5 (05 §14): every height sample is a cell; two
4-neighbours are joined when the slope between them is below the walkable
limit and neither is under water deeper than the wading limit. Bridge
decks are walking surfaces over their channels."""
import heapq
import math

import numpy as np

from . import cuts, geometry, noise, roads, stages  # noqa: F401  (cuts registers the stages before this one)
from .pipeline import stage


def water_depth(ctx):
    """Depth of standing or running water over every sample (0 on land):
    sea below its level, lakes inside their outlines, rivers and streams
    near their centre lines below their surface."""
    sk, g, h = ctx.sketch, ctx.grid, ctx.layers["height"]
    surface = np.where(h < float(sk.get("sea_level_y", 0.0)), float(sk.get("sea_level_y", 0.0)), -np.inf)
    for lk in geometry.lakes(sk):
        inside = geometry.ellipse_rho(ctx.x, ctx.z, lk["x"], lk["z"], lk["a"], lk["b"]) < 1.0
        surface = np.where(inside, np.maximum(surface, float(lk["level"])), surface)
    for w in roads.water_data(sk, ctx.seed, ctx.noise):
        d, seg, t = geometry.polyline_nearest(g, w["pts"], float(w["width"].max()))
        near = seg >= 0
        k, tt = seg[near], t[near]
        level = w["level"][k] * (1.0 - tt) + w["level"][k + 1] * tt
        width = w["width"][k] * (1.0 - tt) + w["width"][k + 1] * tt
        lv = np.where(d[near] < width, level, -np.inf)
        surface[near] = np.maximum(surface[near], lv)
    return np.maximum(surface - h, 0.0)


def bridge_decks(ctx):
    """(mask, height) of the samples on bridge and footbridge decks: within
    the way's core of its centre line along the span, at the way profile."""
    g = ctx.grid
    mask = np.zeros((g.nz, g.nx), dtype=bool)
    deck = np.zeros((g.nz, g.nx))
    recs = {r["id"]: r for r in ctx.roads}
    for c in ctx.crossings:
        if "span_m" not in c or c["way"] not in recs:
            continue
        rec = recs[c["way"]]
        s = rec["arc"]
        on = np.abs(s - c["arc"]) <= c["span_m"] / 2.0 + g.sample_m
        if on.sum() < 2:
            continue
        pts, arc, prof = rec["points"][on], s[on], rec["profile"][on]
        d, seg, t = geometry.polyline_nearest(g, pts, rec["core_m"])
        near = (seg >= 0) & (d <= rec["core_m"])
        k, tt = seg[near], t[near]
        a = arc[k] * (1.0 - tt) + arc[k + 1] * tt
        span = np.abs(a - c["arc"]) <= c["span_m"] / 2.0
        rows, cols = np.nonzero(near)
        mask[rows[span], cols[span]] = True
        deck[rows[span], cols[span]] = (prof[k] * (1.0 - tt) + prof[k + 1] * tt)[span]
    return mask, deck


def walk_surface(ctx):
    """(surface height, water depth, deck mask) with bridge decks laid over
    the field."""
    depth = water_depth(ctx)
    on, deck = bridge_decks(ctx)
    surface = np.where(on, deck, ctx.layers["height"])
    return surface, np.where(on, 0.0, depth), on


def edges(surface, depth, sample_m, slope_deg, depth_m):
    """(east, south) passable-edge masks: east[j, i] joins (j, i)-(j, i+1),
    south[j, i] joins (j, i)-(j+1, i)."""
    rise = math.tan(math.radians(slope_deg)) * sample_m
    dry = depth < depth_m
    east = (np.abs(np.diff(surface, axis=1)) < rise) & dry[:, :-1] & dry[:, 1:]
    south = (np.abs(np.diff(surface, axis=0)) < rise) & dry[:-1, :] & dry[1:, :]
    return east, south


def components(east, south):
    """Label of every cell: the smallest flat index in its connected
    component. The runs of joined cells in each row are the nodes; joined
    runs take the smaller number until none changes."""
    nz, nx = east.shape[0], south.shape[1]
    first = np.ones((nz, nx), dtype=bool)
    first[:, 1:] = ~east
    run = np.cumsum(first.ravel()).reshape(nz, nx) - 1
    a, b = run[:-1][south], run[1:][south]
    new = np.ones(a.size, dtype=bool)  # neighbours in a row mostly join the same two runs
    new[1:] = (a[1:] != a[:-1]) | (b[1:] != b[:-1])
    a, b = a[new], b[new]
    lab = np.arange(int(run[-1, -1]) + 1)
    while a.size:
        low = np.minimum(lab[a], lab[b])
        np.minimum.at(lab, lab[a], low)
        np.minimum.at(lab, lab[b], low)
        while True:
            up = lab[lab]
            if np.array_equal(up, lab):
                break
            lab = up
        apart = lab[a] != lab[b]
        a, b = a[apart], b[apart]
    return np.flatnonzero(first)[lab][run]


def can_leave(surface, depth, labels, main, sample_m, slope_deg, depth_m):
    """Cells one can get back from: a cell on `main`, or one with a way to it
    on which every step up is a walkable one. Down, any step will do, so a
    ledge in a rock face counts and the bottom of a pit does not."""
    rise = math.tan(math.radians(slope_deg)) * sample_m
    dry = depth < depth_m
    pairs = []
    for a, b in (((slice(None), slice(None, -1)), (slice(None), slice(1, None))), ((slice(None, -1), slice(None)), (slice(1, None), slice(None)))):
        for p, q in ((a, b), (b, a)):  # from p to q
            on = (surface[q] - surface[p] < rise) & dry[q] & (labels[p] != labels[q])
            pairs.append(np.stack([labels[p][on], labels[q][on]]))
    start, end = np.concatenate(pairs, axis=1)
    out = np.zeros(labels.size, dtype=bool)
    out[labels[main]] = True
    while True:
        go = out[end] & ~out[start]
        if not go.any():
            return out[labels]
        out[start[go]] = True
        left = ~out[start]
        start, end = start[left], end[left]


def cell_slope(surface, sample_m):
    """Slope of every cell in degrees from central differences (one-sided
    on the map border)."""
    dz, dx = np.gradient(surface, sample_m)
    return np.degrees(np.arctan(np.hypot(dx, dz)))


def walkable(east, south, slope, slope_deg):
    """Cells whose own slope is below the limit and that have at least one
    passable edge (a cell walled in on all four sides is a spike or a sink)."""
    w = np.zeros((east.shape[0], south.shape[1]), dtype=bool)
    w[:, :-1] |= east
    w[:, 1:] |= east
    w[:-1, :] |= south
    w[1:, :] |= south
    return w & (slope < slope_deg)


def cell_of(grid, x, z):
    """(row, column) of the sample nearest to a map point."""
    return int(round((z - grid.z0) / grid.sample_m)), int(round((x - grid.x0) / grid.sample_m))


def is_full_map(ctx):
    g, sk = ctx.grid, ctx.sketch
    n = int(round(sk["size_m"] / g.sample_m)) + 1
    return (g.x0, g.z0, g.nx, g.nz) == (0.0, 0.0, n, n)


class Walk:
    """The walkable grid of a run: surface, depth, edges, labels, and the
    component of the start place."""

    def __init__(self, ctx):
        ck, g = ctx.sketch["checks"], ctx.grid
        self.surface, self.depth, self.deck = walk_surface(ctx)
        self.east, self.south = edges(self.surface, self.depth, g.sample_m, float(ck["walk_slope_deg"]), float(ck["walk_depth_m"]))
        self.labels = components(self.east, self.south)
        self.limits = (g.sample_m, float(ck["walk_slope_deg"]), float(ck["walk_depth_m"]))
        self.walkable = walkable(self.east, self.south, cell_slope(self.surface, g.sample_m), float(ck["walk_slope_deg"]))
        start = next(p for p in ctx.sketch["pois"] if p["id"] == ck["start_poi"])
        self.main = self.labels == self.labels[cell_of(g, start["x"], start["z"])]
        sk = ctx.sketch
        self.band = stages.scarp_band(ctx.x, ctx.z, sk["scarp"], sk["size_m"])

    def pockets(self):
        """Walkable cells outside the boundary band that one cannot get back
        from to the start place."""
        lost = self.walkable & ~self.main & ~self.band
        if not lost.any():
            return lost
        return lost & ~can_leave(self.surface, self.depth, self.labels, self.main, *self.limits)


_SHIFTS = ((0, 1), (0, -1), (1, 0), (-1, 0))


def _shift(a, dj, di, fill):
    """a moved so that out[j, i] = a[j + dj, i + di] (fill outside)."""
    out = np.full_like(a, fill)
    nz, nx = a.shape
    out[max(-dj, 0) : nz - max(dj, 0), max(-di, 0) : nx - max(di, 0)] = a[max(dj, 0) : nz + min(dj, 0) or None, max(di, 0) : nx + min(di, 0) or None]
    return out


def _around(at, shape):
    """(cells, neighbours): every pair of a cell in the flat index list `at`
    and one of its 4-neighbours on the map."""
    nz, nx = shape
    j, i = at // nx, at % nx
    pairs = [(at[ok], at[ok] + dj * nx + di) for dj, di in _SHIFTS for ok in [(j + dj >= 0) & (j + dj < nz) & (i + di >= 0) & (i + di < nx)]]
    return np.concatenate([p[0] for p in pairs]), np.concatenate([p[1] for p in pairs])


def fill(h, pocket, reached):
    """Gives every pocket cell the height of its closest-in-height reached
    4-neighbour, growing inward from the reached ground one ring at a time.
    Returns (new height, cells changed, cells left without a neighbour)."""
    shape, h = h.shape, h.ravel().copy()
    done, todo = reached.ravel().copy(), pocket.ravel() & ~reached.ravel()
    changed = 0
    near = np.flatnonzero(todo)
    while near.size:
        c, n = _around(near, shape)
        ok = done[n]
        c, n = c[ok], n[ok]
        if not c.size:
            break
        order = np.lexsort((np.abs(h[n] - h[c]), c))  # stable: the first of equals wins
        c, n = c[order], n[order]
        best = np.ones(c.size, dtype=bool)
        best[1:] = c[1:] != c[:-1]
        c, value = c[best], h[n[best]]
        changed += int((value != h[c]).sum())
        h[c] = value
        done[c], todo[c] = True, False
        near = np.unique(_around(c, shape)[1])
        near = near[todo[near]]
    return h.reshape(shape), changed, int(todo.sum())


def dilate(mask, cells):
    """mask grown by `cells` 4-neighbour steps."""
    out = mask.copy()
    for _ in range(cells):
        grown = out.copy()
        for dj, di in _SHIFTS:
            grown |= _shift(out, dj, di, False)
        out = grown
    return out


OUT_GRADE = math.tan(math.radians(34.0))  # of a gully cut as a way out
OUT_HALF_M = 3.0  # half the width of its floor
OUT_SIDE = math.tan(math.radians(58.0))  # of its walls
KEEP_M = 6.0  # beside a way: no gully here
OUT_SEARCH_M = 260.0  # how far from a hollow a way out is looked for


def way_out(h, wet, trap, free, sample_m):
    """Cells of the easiest line from a hollow (mask `trap`) to ground one can
    leave (`free`), as [(row, column, floor height)]: level ground is cheap,
    steep and high ground dear, water closed. Its floor rises by OUT_GRADE at
    most and ends where it meets the ground. [] when none is in reach."""
    at = np.argwhere(trap)
    low = at[np.argmin(h[trap])]
    todo = [(0.0, float(h[tuple(low)]), int(low[0]), int(low[1]), -1, -1)]
    came, step = {}, OUT_GRADE * sample_m
    while todo:
        cost, floor, j, i, pj, pi = heapq.heappop(todo)
        if (j, i) in came:
            continue
        came[j, i] = (pj, pi, floor)
        if free[j, i] and floor >= h[j, i] - 0.05:
            path = [(j, i, floor)]
            while path[-1][:2] in came and came[path[-1][:2]][0] >= 0:
                a, b, _ = came[path[-1][:2]]
                path.append((a, b, came[a, b][2]))
            return path[::-1]
        for dj, di in _SHIFTS + ((1, 1), (1, -1), (-1, 1), (-1, -1)):
            v, u = j + dj, i + di
            if not (0 <= v < h.shape[0] and 0 <= u < h.shape[1]) or (v, u) in came or wet[v, u]:
                continue
            run = 1.4142 if dj and di else 1.0
            f = min(float(h[v, u]), floor + step * run)
            cut = float(h[v, u]) - f
            heapq.heappush(todo, (cost + run * (1.0 + 0.6 * cut + 0.02 * cut * cut), f, v, u, j, i))
    return []


def cut_gully(h, keep, path, sample_m, seed):
    """Cuts the floor of a way out into h (in place), with walls that bend;
    not where `keep` is set."""
    p = np.array(path)
    r = int(math.ceil((OUT_HALF_M + 60.0 / OUT_SIDE) / sample_m))
    j0, i0 = np.maximum(p[:, :2].min(0).astype(int) - r, 0)
    j1, i1 = p[:, :2].max(0).astype(int) + r + 1
    win = h[j0:j1, i0:i1]
    jj, ii = np.mgrid[j0 : j0 + win.shape[0], i0 : i0 + win.shape[1]]
    wide = OUT_HALF_M * (1.0 + 0.5 * noise.smooth_fbm(ii * sample_m, jj * sample_m, 23.0, seed + 1801, 2))
    low = np.full(win.shape, np.inf)
    for j, i, floor in path:
        d = np.hypot(jj - j, ii - i) * sample_m
        low = np.minimum(low, floor + np.maximum(d - wide, 0.0) * OUT_SIDE)
    changed = (low < win) & ~keep[j0:j1, i0:i1]
    win[changed] = low[changed]
    return int(changed.sum())


def built_on(ctx):
    """Cells of the ways and the places, with a strip beside them."""
    out = np.zeros(ctx.layers["height"].shape, dtype=bool)
    for r in ctx.roads:
        far = r["core_m"] + KEEP_M
        out |= geometry.polyline_distance(ctx.grid, r["points"], far) < far
    for p in ctx.sketch["pois"]:
        out |= footprint(ctx, p)
    return out


def open_hollows(h, w, pocket, keep, sample_m, seed, most):
    """Cuts a gully out of every trap of more than `most` cells. Returns
    (new height, cells changed)."""
    ids, size = np.unique(w.labels[pocket], return_counts=True)
    h, changed = h.copy(), 0
    free = ~pocket & ~w.band & w.walkable
    reach_c = int(OUT_SEARCH_M / sample_m)
    for k in ids[size > most]:
        rows, cols = np.divmod(np.flatnonzero((w.labels == k) & pocket), h.shape[1])
        win = (slice(max(rows.min() - reach_c, 0), rows.max() + reach_c), slice(max(cols.min() - reach_c, 0), cols.max() + reach_c))
        sub = h[win]
        path = way_out(sub, (w.depth[win] > 0.0) | w.band[win] | keep[win], (w.labels[win] == k) & pocket[win], free[win], sample_m)
        if path:
            changed += cut_gully(sub, keep[win], path, sample_m, seed)
    return h, changed


@stage("pockets")
def _stage_pockets(ctx):
    """Fills the walkable pockets there is no way back from to the start place
    (05 §14 T-05-5); a ledge one can only climb to stays. Out of a hollow of
    more than `hollow_m2` (none by default) a gully is cut. Any other pocket
    beside reached ground takes the heights of its reached neighbours; one
    walled in all round (a pit) is filled together with its walls out to a
    ring that doubles each round. Needs the whole map (the start place and
    the ways); on a crop it changes nothing."""
    ctx.pocket_fill = {"rounds": 0, "cells": 0, "left": 0, "max_change_m": 0.0, "gully_cells": 0}
    if not is_full_map(ctx) or "checks" not in ctx.sketch:
        return
    original = ctx.layers["height"]
    ring = 1
    most = float(ctx.sketch["checks"].get("hollow_m2", np.inf)) / ctx.grid.sample_m**2
    keep = built_on(ctx) if np.isfinite(most) else None
    for k in range(int(ctx.sketch["checks"].get("pocket_rounds", 8))):
        w = Walk(ctx)
        pocket = w.pockets()
        if keep is not None and k < 3 and pocket.any():
            h, cut = open_hollows(ctx.layers["height"], w, pocket, keep, ctx.grid.sample_m, ctx.seed, most)
            if cut:
                ctx.pocket_fill["gully_cells"] += cut
                ctx.layers["height"] = h
                continue
        if not pocket.any():
            ctx.pocket_fill["left"] = 0
            break
        reached = w.main & w.walkable
        h, changed, left = fill(ctx.layers["height"], pocket, reached)
        if left:
            stuck = pocket & ~reach_grown(pocket, reached)
            region = (pocket | dilate(stuck, ring)) & ~reached & ~w.band
            h, more, left = fill(h, region, reached)
            changed += more
            ring *= 2
        ctx.pocket_fill["rounds"] += 1
        ctx.pocket_fill["cells"] += changed
        ctx.pocket_fill["left"] = left
        ctx.layers["height"] = h
    ctx.pocket_fill["max_change_m"] = float(np.abs(ctx.layers["height"] - original).max())


def reach_grown(pocket, reached):
    """Pocket cells joined to reached ground through other pocket cells."""
    out, todo = np.zeros(pocket.size, dtype=bool), pocket.ravel().copy()
    at = np.flatnonzero(todo)
    c, n = _around(at, pocket.shape)
    front = np.unique(c[reached.ravel()[n]])
    while front.size:
        out[front], todo[front] = True, False
        near = np.unique(_around(front, pocket.shape)[1])
        front = near[todo[near]]
    return out.reshape(pocket.shape)


def footprint(ctx, p, deck=None):
    """Cells of a place: the flat cores of its lots, or the 3 x 3 samples
    around its point when it has none (only the deck cells among them when
    the point is on a bridge deck)."""
    from . import lots

    out = np.zeros(ctx.layers["height"].shape, dtype=bool)
    for lot in ctx.lots:
        if lot.get("poi") == p["id"]:
            win = lots._window_on(ctx.grid, ctx.x, ctx.z, lot)
            if win is not None:
                (rows, cols), d = win
                out[rows, cols] |= d == 0.0
    if not out.any():
        j, i = cell_of(ctx.grid, p["x"], p["z"])
        out[max(j - 1, 0) : j + 2, max(i - 1, 0) : i + 2] = True
        if deck is not None and deck[j, i]:
            out &= deck
    return out


def footprint_slope(surface, cells, sample_m):
    """Steepest slope in degrees between two neighbouring footprint cells."""
    e = np.abs(np.diff(surface, axis=1))[cells[:, :-1] & cells[:, 1:]]
    s = np.abs(np.diff(surface, axis=0))[cells[:-1, :] & cells[1:, :]]
    rise = max(e.max(initial=0.0), s.max(initial=0.0))
    return math.degrees(math.atan(rise / sample_m))


def report(ctx, walk=None):
    """(lines, failures) of T-05-5 on the run's field."""
    sk, ck, g = ctx.sketch, ctx.sketch["checks"], ctx.grid
    w = walk or Walk(ctx)
    lines, bad = [], 0

    def row(text, ok):
        nonlocal bad
        bad += not ok
        lines.append(f"  {text}{'' if ok else '  FAIL'}")

    lk = sk["lake"]
    limit = float(ck["poi_slope_deg"])
    for p in sk["pois"]:
        if geometry.ellipse_rho(p["x"], p["z"], lk["x"], lk["z"], lk["a"], lk["b"]) < 1.0:
            shore = geometry.ellipse_edge_distance(ctx.x, ctx.z, lk["x"], lk["z"], lk["a"], lk["b"]) < float(lk["shore_blend_m"])
            ok = bool((shore & w.main & w.walkable).any())
            row(f"place {p['id']:<22} on the lake: shore reachable {ok}", ok)
            continue
        cells = footprint(ctx, p, w.deck)
        dry = bool((w.depth[cells] == 0.0).all() and (w.surface[cells] >= float(sk.get("sea_level_y", 0.0))).all())
        slope = footprint_slope(w.surface, cells, g.sample_m)
        reached = bool(w.main[cell_of(g, p["x"], p["z"])])
        ok = dry and slope < limit and reached
        row(f"place {p['id']:<22} land {dry!s:<5} slope {slope:5.2f} deg (limit {limit:g}) reachable {reached}", ok)
    size, band = float(sk["size_m"]), float(ck["outer_band_m"])
    edge = {"north": ctx.z, "south": size - ctx.z, "west": ctx.x, "east": size - ctx.x}
    outer = np.zeros(ctx.x.shape, dtype=bool)
    for e in ck["outer_band_edges"]:
        outer |= edge[e] < band
    n_outer = int((outer & w.main).sum())
    row(f"outer {band:g} m band ({', '.join(ck['outer_band_edges'])}): {n_outer} reachable cells", n_outer == 0)
    pocket = w.pockets()
    n = int(len(np.unique(w.labels[pocket])))
    row(f"walkable pockets without a way back, outside the boundary band: {n} ({int(pocket.sum())} cells)", n == 0)
    return lines, bad


def pois_document(ctx):
    """The place file (04 §2): every place of the table with its final
    height: the ground, a bridge deck, or the water surface where it lies in
    water."""
    surface, depth, _ = walk_surface(ctx)
    top = surface + depth
    out = []
    for p in ctx.sketch["pois"]:
        j, i = cell_of(ctx.grid, p["x"], p["z"])
        out.append({"id": p["id"], "x": p["x"], "z": p["z"], "y": round(float(top[j, i]), 3), "region": p.get("region", "")})
    return {"pois": out}
