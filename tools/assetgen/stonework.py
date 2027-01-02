"""Very large stone buildings from a preset: castles with walls, towers, halls
and steep roofs, great bridges, stone houses. No Blender needed:

  python -m tools.assetgen.stonework --preset <stonework.json> --out <dir>

  {"models": [{"name", "seed", "max_tris", "parts": [{"kind": ..., ...}]}]}

Walls are few large faces; the single stones are drawn by the shader
(stonework.gdshader) from the place on the wall in metres (UV). What stands out
or goes in is real: windows with reveals and tracery, buttresses, corbels,
battlements, string courses, dormers. Every model is written twice, <name>.glb
with everything and <name>_far.glb, the same building of far fewer faces for
the distance, the shadow and the feet. A part may name a "group": each group is
a mesh of its own, so that the engine can leave out what is not seen.

Vertex colour: R what a face is made of (KINDS), G a random number of the
piece, B how much light reaches it, A how much ivy grows there. UV: metres
along and up. UV2: x the height above the foot of the wall, y how worn it is.
Any part can have a "place" {"at": [x, z], "y", "turn_deg"}: built round the
middle, then turned and moved there.
Units are metres, y is up. A wall from a to b (x, z) has its outside to the
right of the way, seen with z towards you: a front wall runs from -x to +x.
"""
import argparse
import json
import math
import os
import random
import struct

import numpy as np

KINDS = {"ashlar": 0.0, "rubble": 0.1, "plain": 0.17, "slate": 0.3, "wood": 0.5, "dark": 0.7, "paving": 0.85, "metal": 1.0}
UP = np.array([0.0, 1.0, 0.0])


GAP_M = 0.42  # between the bars of a gate: less than the width of a person
DOOR_M = 0.3  # from those bars to the doors behind them: less than that too


class Shell:
    def __init__(self, near):
        self.near = near
        self.pos, self.nrm, self.col, self.uv, self.uv2, self.idx = [], [], [], [], [], []

    def face(self, pts, kind, uv, shade=0.5, nrm=None, light=1.0, ivy=0.0, up=None, worn=0.0):
        """A flat convex face, its corners anticlockwise from the outside."""
        pts = [np.asarray(p, dtype=float) for p in pts]
        n = np.zeros(3)
        for i in range(1, len(pts) - 1):
            n = n + np.cross(pts[i] - pts[0], pts[i + 1] - pts[0])
        size = np.linalg.norm(n)
        if size < 1e-9:
            return
        k = len(self.pos)
        self.pos += pts
        self.nrm += list(nrm) if nrm is not None else [n / size] * len(pts)
        ivies = ivy if isinstance(ivy, (list, tuple)) else [ivy] * len(pts)
        self.col += [(KINDS[kind], shade, light, v) for v in ivies]
        self.uv += [tuple(q) for q in uv]
        ups = up if up is not None else [30.0] * len(pts)
        self.uv2 += [(v, worn) for v in ups]
        for i in range(1, len(pts) - 1):
            self.idx += [k, k + i, k + i + 1]

    def quad(self, pts, kind, **more):
        p = [np.asarray(q, dtype=float) for q in pts]
        w, h = np.linalg.norm(p[1] - p[0]), np.linalg.norm(p[3] - p[0])
        self.face(p, kind, [(0, 0), (w, 0), (w, h), (0, h)], **more)

    def triangles(self):
        return len(self.idx) // 3


class Flat:
    """A straight wall; `lean(y)` is how far its face stands out at a height."""

    smooth = False

    def __init__(self, a, b, lean=None):
        self.a, d = np.array([a[0], 0.0, a[1]]), np.array([b[0] - a[0], 0.0, b[1] - a[1]])
        self.length = float(np.linalg.norm(d))
        self.along = d / self.length
        self.out = np.cross(self.along, UP)
        self.lean = lean or (lambda y: 0.0)

    def at(self, u, y, off=0.0):
        return self.a + self.along * u + UP * y + self.out * (off + self.lean(y))

    def normal(self, u, y):
        return self.out

    def splits(self, near):
        return []


class Round:
    """The wall of a round tower, once round; u is measured at `r`."""

    smooth = True

    def __init__(self, x, z, r, lean=None, sides=(32, 14), start=0.0, turn=math.tau):
        self.c, self.r, self.start, self.turn = np.array([x, 0.0, z]), r, start, turn
        self.length = turn * r
        self.sides, self.lean = sides, lean or (lambda y: 0.0)

    def _way(self, u):
        a = self.start - u / self.r
        return np.array([math.cos(a), 0.0, math.sin(a)])

    def at(self, u, y, off=0.0):
        return self.c + self._way(u) * (self.r + off + self.lean(y)) + UP * y

    def normal(self, u, y):
        return self._way(u)

    def splits(self, near):
        n = max(3, int(round(self.sides[0 if near else 1] * self.turn / math.tau)))
        return [self.length * i / n for i in range(n + 1)]


def arch_line(u0, u1, spring, apex, n):
    """Points of a pointed (or, if low, segmental) arch from left to right."""
    half, high = (u1 - u0) / 2.0, apex - spring
    out = []
    if high > half:  # two arcs that meet in a point
        r = (half * half + high * high) / (2.0 * half)
        for i in range(n + 1):
            t = math.asin(min(high / r, 1.0)) * i / n
            out.append((u0 + r - r * math.cos(t), spring + r * math.sin(t)))
        return out + [(u0 + u1 - u, y) for u, y in reversed(out[:-1])]
    for i in range(2 * n + 1):
        t = math.pi * i / (2 * n)
        out.append((u0 + half - half * math.cos(t), spring + high * math.sin(t)))
    return out


def skin(s, w, y0, y1, openings=(), kind="ashlar", top=None, ivy=0.0, foot=None, step=None, levels=(), light=None, worn=0.0, thick=0.0):
    """The face of a wall `w` from y0 to y1 with holes for `openings`, each
    {"u0", "u1", "y0", "y1", "spring" (an arch above it), "deep", "back",
    "tracery", "frame"}. top(u): its own upper edge. thick: how deep the top is
    closed, for a wall one looks down on."""
    foot = y0 if foot is None else foot
    top = top or (lambda u: y1)
    light = light or (lambda y: 1.0)
    cuts = {0.0, w.length, *w.splits(s.near)}
    if step:
        n = max(1, int(round(w.length / (step if s.near else step * 3.0))))
        cuts |= {w.length * i / n for i in range(n + 1)}
    holes = [o for o in openings if s.near or o.get("through") or (o["u1"] - o["u0"]) > 2.4]
    # First away with the wall's own cuts, then in with the edges of all holes: of
    # two holes above each other the wider one must not take those of the other.
    cuts = {c for c in cuts if c in (0.0, w.length) or not any(o["u0"] - 0.05 < c < o["u1"] + 0.05 for o in holes)}
    for o in holes:
        cuts |= {o["u0"], o["u1"]}
        if w.smooth and o["u1"] - o["u0"] > 3.0:
            cuts |= {(o["u0"] + o["u1"]) / 2.0}
    cuts = sorted(cuts)
    shade = 0.5

    def patch(points):
        pts = [w.at(u, y) for u, y in points]
        nrm = [w.normal(u, y) for u, y in points] if w.smooth else None
        high = [y - foot for _, y in points]
        green = [ivy * max(0.0, 1.0 - v / 26.0) for v in high]
        s.face(pts, kind, points, shade, nrm, float(np.mean([light(y) for _, y in points])), green, high, worn)

    for a, b in zip(cuts, cuts[1:]):
        if b - a < 1e-4:
            continue
        mid = (a + b) / 2.0
        inside = sorted((o for o in holes if o["u0"] - 1e-6 <= mid <= o["u1"] + 1e-6), key=lambda o: o["y0"])
        marks, y = [], y0
        for o in inside:
            marks.append((y, o["y0"]))
            y = o["y1"]
        marks.append((y, None))
        for lo, hi in marks:
            rows = [lo, *[v for v in levels if lo + 0.1 < v < (hi if hi is not None else min(top(a), top(b))) - 0.1]]
            for i, v in enumerate(rows):
                nxt = rows[i + 1] if i + 1 < len(rows) else hi
                ta, tb = (top(a), top(b)) if nxt is None else (nxt, nxt)
                if max(ta, tb) - v > 1e-3:
                    patch([(a, v), (b, v), (b, tb), (a, ta)])
        if thick:
            ta, tb = top(a), top(b)
            s.quad([w.at(a, ta), w.at(b, tb), w.at(b, tb, -thick), w.at(a, ta, -thick)], kind, shade=shade, up=[ta - foot] * 4)
    for o in holes:
        opening(s, w, o, foot, kind, patch)


def opening(s, w, o, foot, kind, patch):
    u0, u1, y0, y1 = o["u0"], o["u1"], o["y0"], o["y1"]
    deep = o.get("deep", 0.8)
    n = 5 if s.near else 2
    line = [(u0, y0)] + (arch_line(u0, u1, o["spring"], y1, n) if "spring" in o else [(u0, y1), (u1, y1)]) + [(u1, y0)]
    if "spring" in o:  # the corners between the arch and its box
        half = len(line) // 2
        for corner, part in (((u0, y1), line[1 : half + 1]), ((u1, y1), line[half:-1])):
            for p, q in zip(part, part[1:]):
                patch([p, q, corner])
    around = line + [line[0]]
    for i, (p, q) in enumerate(zip(around, around[1:])):  # the reveals
        if o.get("through") and i == len(around) - 2:
            continue
        a, b = w.at(*p), w.at(*q)
        c, d = w.at(q[0], q[1], -deep), w.at(p[0], p[1], -deep)
        s.quad([d, c, b, a], kind, light=0.72, up=[p[1] - foot, q[1] - foot, q[1] - foot, p[1] - foot])
    if o.get("through"):
        return
    back = [w.at(u, y, -deep) for u, y in line]
    s.face(back[::-1], o.get("back", "dark"), [(u, y) for u, y in line][::-1], (u0 * 0.37 + y0 * 0.11) % 1.0, light=0.5)
    if not s.near:
        return
    if o.get("tracery"):  # stone bars in front of the dark
        bars, wide = o["tracery"], u1 - u0
        for i in range(1, bars + 1):
            u = u0 + wide * i / (bars + 1)
            pbox(s, w, u - 0.11, u + 0.11, y0, y1 - abs(u - (u0 + u1) / 2.0) * 0.9 - 0.1, -deep + 0.02, -deep + 0.3, kind)
        for y in np.arange(y0 + 2.6, o.get("spring", y1) - 0.4, 2.9):
            pbox(s, w, u0, u1, y - 0.08, y + 0.08, -deep + 0.02, -deep + 0.24, kind)
    if o.get("frame"):  # a moulding round it and a sill
        t = o["frame"]
        mid = ((u0 + u1) / 2.0, (y0 + y1) / 2.0)

        def wider(p):
            du, dy = p[0] - mid[0], p[1] - mid[1]
            r = max(math.hypot(du, dy), 1e-6)
            return p[0] + du / r * t, p[1] + max(dy, -0.0) / r * t

        for p, q in zip(line, line[1:]):
            p2, q2 = wider(p), wider(q)
            a, b = w.at(*p, 0.16), w.at(*q, 0.16)
            s.quad([b, w.at(*q2, 0.16), w.at(*p2, 0.16), a], kind, shade=0.75)
            s.quad([w.at(*q2, 0.16), w.at(*q2), w.at(*p2), w.at(*p2, 0.16)], kind, shade=0.7)
            s.quad([w.at(*p), w.at(*q), b, a], kind, shade=0.6, light=0.8)
        pbox(s, w, u0 - t, u1 + t, y0 - 0.32, y0, 0.0, 0.3, kind)


def pbox(s, w, u0, u1, y0, y1, o0, o1, kind="ashlar", shade=None, light=1.0, taper=0.0, under=True, back=False):
    """A box on a wall: along u0..u1, up y0..y1, standing out from o0 to o1;
    taper: how much less it stands out at its foot (a corbel); back: a face on
    the side of the wall too, for what stands free."""
    shade = s_rnd.random() if shade is None else shade
    f0 = o1 - taper
    a, b, c, d = w.at(u0, y0, f0), w.at(u1, y0, f0), w.at(u1, y1, o1), w.at(u0, y1, o1)
    e, f, g, h = w.at(u0, y0, o0), w.at(u1, y0, o0), w.at(u1, y1, o0), w.at(u0, y1, o0)
    more = {"shade": shade, "light": light}
    s.face([a, b, c, d], kind, [(u0, y0), (u1, y0), (u1, y1), (u0, y1)], **more)
    s.face([b, f, g, c], kind, [(o1, y0), (o0, y0), (o0, y1), (o1, y1)], **more)
    s.face([e, a, d, h], kind, [(o0, y0), (o1, y0), (o1, y1), (o0, y1)], **more)
    s.face([d, c, g, h], kind, [(u0, o1), (u1, o1), (u1, o0), (u0, o0)], **more)
    if back:
        s.face([f, e, h, g], kind, [(u1, y0), (u0, y0), (u0, y1), (u1, y1)], **more)
    if under:
        s.face([e, f, b, a], kind, [(u0, o0), (u1, o0), (u1, o1), (u0, o1)], shade=shade, light=0.6)


def beam(s, a, b, wide, high, kind="wood", ends=False):
    a, b = np.asarray(a, dtype=float), np.asarray(b, dtype=float)
    d = b - a
    long = np.linalg.norm(d)
    if long < 1e-6:
        return
    d = d / long
    side = np.cross(d, UP)
    side = side / np.linalg.norm(side) if np.linalg.norm(side) > 1e-3 else np.array([1.0, 0.0, 0.0])
    up = np.cross(side, d)
    side, up, shade = side * wide / 2.0, up * high / 2.0, s_rnd.random()
    on = [(0, 0), (0, high), (long, high), (long, 0)][::-1]
    if kind == "wood":  # its grain runs up the picture
        on = [(v, u) for u, v in on]
    for p, q in ((side, up), (up, -side), (-side, -up), (-up, side)):
        s.face([a + p - q, a + p + q, b + p + q, b + p - q][::-1], kind, on, shade)
    if ends:
        ring = [side + up, side - up, -side - up, -side + up]
        for at, way in ((a, ring[::-1]), (b, ring)):
            s.face([at + q for q in way], kind, [(0, 0), (0, high), (wide, high), (wide, 0)], shade)


s_rnd = random.Random(0)  # shades and small chances; set anew for every part


def battlements(s, w, y, thick=0.9, merlon=1.9, gap=1.25, rail=1.15, high=2.3, lost=0.06, out=0.0, ruin=None):
    """A parapet with teeth along the whole wall. ruin(u) 0..1: how much of it
    is gone there."""
    ruin = ruin or (lambda u: 0.0)
    if not s.near:
        merlon, gap = merlon * 2.4, gap * 2.4
    n = max(1, int(round(w.length / (merlon + gap))))
    each = w.length / n
    part = merlon / (merlon + gap)
    for i in range(n):
        u = i * each
        gone = ruin(u + each / 2.0)
        low = rail * (1.0 - min(1.0, gone * 1.4)) + 0.12
        pbox(s, w, u, u + each, y, y + low, out - thick, out, under=False)
        if s_rnd.random() > lost + gone * 1.6:
            chip = s_rnd.uniform(0.0, 0.35) if s_rnd.random() < 0.3 else 0.0
            u0 = u + each * (1.0 - part) / 2.0
            pbox(s, w, u0, u0 + each * part, y + low, y + high - chip, out - thick, out, under=False)
            if s.near:
                pbox(s, w, u0 - 0.08, u0 + each * part + 0.08, y + high - chip, y + high - chip + 0.16, out - thick - 0.08, out + 0.08)


def crown(s, w, y, out=0.95, every=1.5, high=1.7):
    """A row of corbels that carries a wider upper part."""
    if s.near:
        n = max(2, int(round(w.length / every)))
        for i in range(n):
            u = w.length * (i + 0.5) / n
            pbox(s, w, u - 0.27, u + 0.27, y - high, y - 0.35, -0.05, out - 0.1, taper=out - 0.25, light=0.85)
    cuts = w.splits(s.near) or [0.0, w.length]
    for a, b in zip(cuts, cuts[1:]):
        pbox(s, w, a, b, y - 0.4, y, -0.05, out, shade=0.6)


def course(s, w, y, high=0.34, out=0.2):
    """A string course: a thin line of stone that throws a shadow."""
    if not s.near:
        return
    cuts = w.splits(True) or [0.0, w.length]
    for a, b in zip(cuts, cuts[1:]):
        pbox(s, w, a, b, y, y + high, -0.02, out, shade=0.62)


def cone(s, x, z, r, y, high, sides=(28, 12), over=0.8, gone=None, start=0.0, lean=(0.0, 0.0)):
    """A steep round (or, with few sides, folded) roof with a flared eave. gone:
    [from, to, share]: between these shares of the way round the slates are
    missing down from that share of the height, and the rafters show."""
    n = sides[0 if s.near else 1]
    rows = [(r + over, y - 0.5), (r * 0.80, y + high * 0.16), (r * 0.40, y + high * 0.57), (0.0, y + high)]

    def at(k, t):
        a = start - math.tau * t
        q, h = rows[k]
        f = max(0.0, (h - y) / high) ** 1.6
        return np.array([x + q * math.cos(a) + lean[0] * f, h, z + q * math.sin(a) + lean[1] * f])

    along = [0.0]
    for (r0, h0), (r1, h1) in zip(rows, rows[1:]):
        along.append(along[-1] + math.hypot(r1 - r0, h1 - h0))
    for i in range(n):
        t0, t1 = i / n, (i + 1) / n
        mid = (t0 + t1) / 2.0
        open_ = gone is not None and gone[0] <= mid <= gone[1]
        for k in range(3):
            share = (k + 0.5) / 3.0
            if open_ and share > gone[2]:
                beam(s, at(k, t0), at(k + 1, t0), 0.24, 0.3)
                continue
            p = [at(k, t0), at(k, t1), at(k + 1, t1), at(k + 1, t0)]
            if k == 2:
                p = p[:3]
            tilt = math.atan2(rows[k][0] - rows[k + 1][0], rows[k + 1][1] - rows[k][1])
            nrm = []
            for t in (t0, t1, t1, t0)[: len(p)]:
                a = start - math.tau * t
                nrm.append(np.array([math.cos(a) * math.cos(tilt), math.sin(tilt), math.sin(a) * math.cos(tilt)]))
            if n <= 8:
                nrm = None
            wide = math.tau * r / n
            uv = [(i * wide, along[k]), ((i + 1) * wide, along[k]), ((i + 1) * wide, along[k + 1]), (i * wide, along[k + 1])][: len(p)]
            s.face(p, "slate", uv, 0.4, nrm)
        s.face([at(0, t0), np.array([x, y - 0.5, z]), at(0, t1)], "wood", [(0, 0), (1, 0), (1, 1)], light=0.45)
    tip = at(3, 0.0)
    if s.near:
        beam(s, tip - UP * 0.4, tip + UP * high * 0.09, 0.16, 0.16, "metal")


def window(style, u, y, k=1.0):
    """An opening of a named style with its middle at u and its sill at y."""
    if style == "slit":
        return {"u0": u - 0.2 * k, "u1": u + 0.2 * k, "y0": y, "y1": y + 2.3 * k, "deep": 0.9}
    if style == "lancet":
        return {"u0": u - 0.55 * k, "u1": u + 0.55 * k, "y0": y, "spring": y + 1.9 * k, "y1": y + 3.0 * k, "deep": 0.8, "frame": 0.26}
    if style == "pair":
        return {"u0": u - 0.95 * k, "u1": u + 0.95 * k, "y0": y, "spring": y + 1.9 * k, "y1": y + 3.2 * k, "deep": 0.75, "frame": 0.28, "tracery": 1}
    if style == "square":
        return {"u0": u - 0.7 * k, "u1": u + 0.7 * k, "y0": y, "y1": y + 2.1 * k, "deep": 0.6, "frame": 0.24, "tracery": 1 if k > 0.8 else 0}
    if style == "great":
        return {"u0": u - 1.9 * k, "u1": u + 1.9 * k, "y0": y, "spring": y + 8.4 * k, "y1": y + 11.6 * k, "deep": 1.1, "frame": 0.5, "tracery": 3}
    raise ValueError(f"no window style {style!r}")


def rows_of(w, rows, margin=2.2):
    """Openings of a wall: rows of [y, style, every m, scale, skip share]."""
    out = []
    for row in rows:
        y, style, every = row[0], row[1], row[2]
        k = row[3] if len(row) > 3 else 1.0
        skip = row[4] if len(row) > 4 else 0.0
        n = int((w.length - 2 * margin) / every) + 1
        for i in range(max(n, 1)):
            u = w.length / 2.0 + (i - (n - 1) / 2.0) * every
            if s_rnd.random() >= skip:
                out.append(window(style, u, y, k))
    return out


def worn_line(rnd, length, amount, step=5.0):
    """A height taken from the top of a wall: mostly little, here and there more."""
    n = max(2, int(length / step) + 2)
    v = [amount * rnd.random() ** 3 for _ in range(n + 1)]

    def at(u):
        f = min(max(u / length, 0.0), 1.0) * (n - 1)
        i = int(f)
        return v[i] * (1.0 - f + i) + v[i + 1] * (f - i)

    return at


# ---- the parts of a preset


def curtain(s, rnd, p):
    """A wall between two points: from, to, y0 (foot), y1 (walk), thick_m,
    batter_m (how far its foot stands out), buttress_m (one every ..),
    loops_m, worn_m, ivy; "back": the ground behind it."""
    y0, y1, thick = p["y0"], p["y1"], p.get("thick_m", 5.0)
    batter, knee = p.get("batter_m", 3.0), y0 + (y1 - y0) * p.get("knee", 0.55)

    def lean(y):
        return batter * max(0.0, (knee - y) / (knee - y0)) ** 1.25

    w = Flat(p["from"], p["to"], lean)
    lost = worn_line(rnd, w.length, p.get("worn_m", 0.0), 9.0)
    top = (lambda u: y1 - lost(u)) if p.get("worn_m") else None
    holes = rows_of(w, [[y1 - 7.0, "slit", p.get("loops_m", 9.0), 1.1, 0.1]]) if y1 - y0 > 14 else []
    skin(s, w, y0, y1, holes, top=top, ivy=p.get("ivy", 0.0), step=9.0 if top else None, levels=[y0 + (knee - y0) * f for f in (0.33, 0.66, 1.0)], worn=p.get("wear", 0.4), light=lambda y: 0.8 if y > y1 - 2 else 1.0)
    course(s, w, knee)
    every = p.get("buttress_m", 0.0)
    if every:
        n = int(w.length / every)
        for i in range(n):
            u = w.length * (i + 1) / (n + 1)
            for lo, hi, far in ((y0, y0 + (y1 - y0) * 0.45, 2.6), (y0 + (y1 - y0) * 0.45, y1 - 5.0, 1.5)):
                pbox(s, w, u - 1.3, u + 1.3, lo, hi, -0.3, far, taper=-0.5, shade=0.5)
                if s.near:  # its sloping cap
                    a, b, c, d = w.at(u - 1.3, hi, far), w.at(u + 1.3, hi, far), w.at(u + 1.3, hi + 1.8, 0.0), w.at(u - 1.3, hi + 1.8, 0.0)
                    s.quad([a, b, c, d], "ashlar", shade=0.6)
                    s.face([b, w.at(u + 1.3, hi, 0.0), c], "ashlar", [(0, 0), (far, 0), (far, 1.8)])
                    s.face([w.at(u - 1.3, hi, 0.0), a, d], "ashlar", [(0, 0), (far, 0), (0, 1.8)])
    whole = not p.get("worn_m")
    if whole:
        crown(s, w, y1, 0.9)
    ruin = None if whole else (lambda u: min(1.0, lost(u) / max(p["worn_m"], 1e-6) * 1.6))
    battlements(s, w, y1 if whole else y1 - 0.2, out=0.9 if whole else 0.0, lost=p.get("lost", 0.08), ruin=ruin)
    # the walk and the inner face
    back = p.get("back", y0)
    n = max(1, int(w.length / 12.0))
    for i in range(n):
        a, b = w.length * i / n, w.length * (i + 1) / n
        ya, yb = (y1 - 0.15 - lost(u) for u in (a, b))
        s.quad([w.at(a, ya, 0.0), w.at(b, yb, 0.0), w.at(b, yb, -thick), w.at(a, ya, -thick)], "paving", shade=0.5)
        s.face([w.at(b, back, -thick), w.at(a, back, -thick), w.at(a, ya, -thick), w.at(b, yb, -thick)], "ashlar", [(b, back), (a, back), (a, ya), (b, yb)], up=[0.0, 0.0, ya - back, yb - back], ivy=p.get("ivy", 0.0) * 0.5)


def tower(s, rnd, p):
    """A round tower: at, r_m, y0, y1; batter_m; windows (rows); crown (true:
    wider head on corbels); head_m its height; roof_m; roof_gone; worn_m
    (instead of a roof: a broken top); courses; ivy."""
    x, z = p["at"]
    r, y0, y1 = p["r_m"], p["y0"], p["y1"]
    batter, slim = p.get("batter_m", 2.0), p.get("slim_m", 0.0)
    knee = y0 + min((y1 - y0) * 0.4, p.get("knee_m", 26.0))

    def lean(y):
        return batter * max(0.0, (knee - y) / (knee - y0)) ** 1.25 - slim * max(0.0, (y - knee) / max(y1 - knee, 1e-6))

    w = Round(x, z, r, lean, tuple(p.get("sides", (30, 12))), rnd.uniform(0.0, 6.0))
    lost = worn_line(rnd, w.length, p.get("worn_m", 0.0), r * 0.9)
    lost0 = lambda u: lost(u) if u < w.length * 0.88 else lost(u) * (1.0 - (u / w.length - 0.88) / 0.12) + lost(0.0) * (u / w.length - 0.88) / 0.12  # noqa: E731
    top = (lambda u: y1 - lost0(u)) if p.get("worn_m") else None
    levels = [y0 + (knee - y0) * f for f in (0.33, 0.66, 1.0)]
    skin(s, w, y0, y1, rows_of(w, p.get("windows", [])), top=top, ivy=p.get("ivy", 0.0), levels=levels, worn=p.get("wear", 0.4), light=lambda y: 0.78 if y > y1 - 2.5 else 1.0, thick=2.2 if top else 0.0)
    for y in p.get("courses", []):
        course(s, w, y)
    if top:  # looked into from above: the inner wall and a floor far down
        inner = Round(x, z, r - 2.2, None, (20, 10), 0.0)
        cuts = inner.splits(s.near)
        for a, b in zip(cuts, cuts[1:]):
            s.quad([inner.at(b, y1 - 16.0), inner.at(a, y1 - 16.0), inner.at(a, y1 - p["worn_m"] * 0.4), inner.at(b, y1 - p["worn_m"] * 0.4)], "ashlar", light=0.55)
        s.face([inner.at(u, y1 - 15.0) for u in cuts[:-1]], "paving", [(0, 0)] * (len(cuts) - 1), light=0.5)
        return
    head = p.get("head_m", 0.0)
    out = p.get("head_out_m", 1.3)
    own = Round(x, z, r - slim, None, tuple(p.get("sides", (30, 12))), w.start)
    if head:
        crown(s, own, y1, out)
        over = Round(x, z, r - slim + out, None, own.sides, w.start)
        skin(s, over, y1, y1 + head, rows_of(over, p.get("head_windows", [])), worn=0.3, foot=y1 - 40.0)
    else:
        over = own
    y = y1 + head
    if p.get("roof_m"):
        course(s, over, y - 0.4, 0.4, 0.3)
        cone(s, x, z, over.r, y, p["roof_m"], tuple(p.get("sides", (30, 12))), gone=p.get("roof_gone"), start=w.start, lean=tuple(p.get("roof_lean", (0.0, 0.0))))
        if s.near and p.get("dormers"):
            for i in range(p["dormers"]):
                a = w.start - math.tau * (i + 0.5) / p["dormers"]
                dormer(s, np.array([x + math.cos(a) * over.r * 0.92, y + p["roof_m"] * 0.10, z + math.sin(a) * over.r * 0.92]), np.array([math.cos(a), 0.0, math.sin(a)]), 1.5, 2.4, over.r * 0.5)
    else:
        battlements(s, over, y, lost=p.get("lost", 0.1), ruin=None)
        cuts = over.splits(s.near)
        s.face([over.at(u, y + 0.1, -0.9) for u in cuts[:-1]], "paving", [tuple(over.at(u, 0.0)[[0, 2]]) for u in cuts[:-1]], 0.4)


def dormer(s, at, out, wide, high, deep):
    """A small roofed window on a slope; `at` the middle of its sill."""
    side = np.cross(UP, out)
    a, b = at - side * wide / 2.0, at + side * wide / 2.0
    peak = at + UP * (high + wide * 0.8)
    s.face([a, b, b + UP * high, peak, a + UP * high], "ashlar", [(0, 0), (wide, 0), (wide, high), (wide / 2.0, high + wide * 0.8), (0, high)], 0.7)
    c, d = a + side * wide * 0.24 + UP * 0.3 + out * 0.03, b - side * wide * 0.24 + UP * 0.3 + out * 0.03
    s.quad([c, d, d + UP * high * 0.72, c + UP * high * 0.72], "dark")
    back = -out * deep
    for p, q in ((a, -1.0), (b, 1.0)):
        wall = [p, p + back, p + back + UP * high, p + UP * high]
        s.quad(wall if q > 0 else wall[::-1], "ashlar", light=0.8)
        e = p + UP * high + side * q * 0.25 + out * 0.3 - UP * 0.2
        roof = [e, e + back, peak + back + out * 0.3, peak + out * 0.3]
        s.quad(roof if q > 0 else [e + back, e, peak + out * 0.3, peak + back + out * 0.3], "slate")


def corners(p):
    """The four corners (x, z) of a turned box, anticlockwise from above the
    front left: walls between them have their outsides out."""
    (x, z), (wide, deep), a = p["at"], p["size_m"], math.radians(p.get("turn_deg", 0.0))
    ca, sa = math.cos(a), math.sin(a)
    return [(x + u * ca + v * sa, z - u * sa + v * ca) for u, v in ((-wide / 2, deep / 2), (wide / 2, deep / 2), (wide / 2, -deep / 2), (-wide / 2, -deep / 2))]


def block(s, rnd, p):
    """A house or hall: at, size_m [along x, along z], turn_deg, y0, eave (y);
    windows for "front", "back" and "ends" (rows); roof: "gable" (with
    pitch_deg, "steps": stepped gables), "hip", "flat" (battlements);
    roof_gone [from, to] shares of its length whose slates are missing;
    buttress_m; chimneys; dormers_m; door {"side", "u", "wide", "high"};
    batter_m; low [corner, metres]: a corner that has come down a little."""
    y0, eave = p["y0"], p["eave"]
    wide, deep = p["size_m"]
    c = corners(p)
    batter, knee = p.get("batter_m", 0.0), y0 + (eave - y0) * 0.3

    def lean(y):
        return batter * max(0.0, (knee - y) / max(knee - y0, 1e-6)) ** 1.2

    kind = p.get("kind_of_stone", "ashlar")
    walls = [Flat(c[i], c[(i + 1) % 4], lean if batter else None) for i in range(4)]
    roof, pitch = p.get("roof", "gable"), math.tan(math.radians(p.get("pitch_deg", 55.0)))
    rise = deep / 2.0 * pitch
    door = p.get("door")
    levels = [y0 + (knee - y0) * f for f in (0.5, 1.0)] if batter else []
    for i, w in enumerate(walls):
        side = ("front", "ends", "back", "ends")[i]
        holes = rows_of(w, p.get(side, []), p.get("margin_m", 2.2))
        if door and door["side"] == i:
            d = door
            u = w.length * d.get("u", 0.5)
            gate = {"u0": u - d["wide"] / 2, "u1": u + d["wide"] / 2, "y0": y0 + d.get("up", 0.0), "y1": y0 + d.get("up", 0.0) + d["high"], "deep": 1.2 if d["wide"] > 2 else 0.5, "frame": 0.4 if d["wide"] > 2 else 0.2, "back": d.get("back", "wood")}
            if d.get("arch", True):
                gate["spring"] = gate["y0"] + d["high"] * 0.62
            holes = [o for o in holes if o["u1"] < gate["u0"] - 0.6 or o["u0"] > gate["u1"] + 0.6 or o["y0"] > gate["y1"] + 0.4] + [gate]
        top = None
        if roof == "gable" and side == "ends":
            steps = p.get("steps", 0)

            def top(u, length=w.length, steps=steps):
                x = 1.0 - abs(2.0 * u / length - 1.0)
                if steps:
                    return eave + 1.4 + math.floor(x * steps + 1e-6) / steps * rise
                return eave + x * rise

        if top is None:
            skin(s, w, y0, eave, holes, kind, ivy=p.get("ivy", 0.0), levels=levels, worn=p.get("wear", 0.35), light=lambda y: 0.78 if y > eave - 1.2 else 1.0)
        else:
            skin(s, w, y0, eave, holes, kind, ivy=p.get("ivy", 0.0), levels=levels, worn=p.get("wear", 0.35))
            gable(s, w, eave, rise, p.get("steps", 0), kind, p.get("gable_window"))
        if roof == "flat":
            crown(s, w, eave, 0.8)
            battlements(s, w, eave, out=0.8, lost=0.08)
        elif side != "ends" or roof == "hip":
            course(s, w, eave - 0.5, 0.45, 0.35)
        for y in p.get("courses", []):
            course(s, w, y)
        every = p.get("buttress_m", 0.0)
        if every and side != "ends":
            n = int(w.length / every)
            for k in range(n + 1):
                u = min(max(w.length * k / n, 0.9), w.length - 0.9)
                spire(s, w, u, y0, eave, p.get("pinnacle_m", 5.0))
        fly = p.get("flyers") if side in ("front", "back") else None
        if fly:
            n = max(1, int(w.length / fly["every_m"]))
            for k in range(n + 1):
                flyer(s, w, min(max(w.length * k / n, 1.0), w.length - 1.0), y0, eave, fly)
    a, b = walls[0], walls[2]
    if roof == "flat":
        s.quad([a.at(0, eave), a.at(a.length, eave), b.at(0, eave), b.at(b.length, eave)], "paving", shade=0.4)
    else:
        slopes(s, rnd, p, walls, eave, rise, roof)
    for k in range(p.get("chimneys", 0)):
        u = wide * (k + 0.7) / (p["chimneys"] + 0.4)
        w = walls[0] if k % 2 else walls[2]
        if w is walls[2]:
            u = wide - u  # that wall runs the other way
        # from the ground up: it is seen where the roof is gone
        pbox(s, w, u - 0.9, u + 0.9, y0, eave + rise + 2.6, -deep * 0.30, -deep * 0.30 + 1.3, back=True)
        pbox(s, w, u - 1.05, u + 1.05, eave + rise + 2.6, eave + rise + 3.0, -deep * 0.30 - 0.15, -deep * 0.30 + 1.45, back=True)


def spire(s, w, u, y0, eave, high):
    """A stepped buttress with a pinnacle on its head."""
    k = min(1.0, (eave - y0) / 16.0)  # small houses have small ones
    for lo, hi, out in ((y0, y0 + (eave - y0) * 0.5, 2.2 * k), (y0 + (eave - y0) * 0.5, eave + 0.8 * k * (high > 0), 1.4 * k)):
        pbox(s, w, u - 0.8 * k, u + 0.8 * k, lo, hi, -0.3, out, shade=0.55, back=True)
        if s.near:
            pbox(s, w, u - 0.95 * k, u + 0.95 * k, hi - 0.35 * k, hi, -0.3, out + 0.15 * k, shade=0.7)
    if high:
        y, m = eave + 0.8 * k, 0.7 * k
        f = 0.6 * k
        ring = [w.at(u + a, y, m + b) for a, b in ((-f, -f), (-f, f), (f, f), (f, -f))]
        tip = w.at(u, y + high, m)
        for k in range(4):
            s.face([ring[k], ring[(k + 1) % 4], tip], "ashlar", [(0, 0), (1.2, 0), (0.6, high)], 0.65)


def flyer(s, w, u, y0, eave, p):
    """A flying buttress: a pier out in the yard, a half arch to the wall."""
    out, thick = p["out_m"], p.get("thick_m", 1.3)
    top = y0 + (eave - y0) * p.get("top", 0.62)
    pbox(s, w, u - thick / 2, u + thick / 2, y0, top, out - 1.3, out + 1.3, taper=-0.6, shade=0.5, back=True)
    ring = [w.at(u + a * thick / 2, top, out + b * 1.1) for a, b in ((-1, -1), (-1, 1), (1, 1), (1, -1))]
    tip = w.at(u, top + p.get("pinnacle_m", 6.0), out)
    for k in range(4):
        s.face([ring[k], ring[(k + 1) % 4], tip], "ashlar", [(0, 0), (1.3, 0), (0.65, 6.0)], 0.65)
    n = 5 if s.near else 2
    high = y0 + (eave - y0) * p.get("meets", 0.86)
    for i in range(n):  # the arch: its back a straight slope, its belly round
        f0, f1 = i / n, (i + 1) / n
        o0, o1 = (out - 1.3) * (1 - f0), (out - 1.3) * (1 - f1)
        t0, t1 = (top + (high - top) * f for f in (f0, f1))
        b0, b1 = (t - 1.0 - 3.2 * (1.0 - math.sqrt(max(0.0, 1.0 - (1.0 - f) ** 2))) for t, f in ((t0, f0), (t1, f1)))
        l, r = u - thick / 2, u + thick / 2
        s.quad([w.at(l, t1, o1), w.at(l, t0, o0), w.at(r, t0, o0), w.at(r, t1, o1)], "ashlar", shade=0.6)
        s.quad([w.at(l, b0, o0), w.at(l, b1, o1), w.at(r, b1, o1), w.at(r, b0, o0)], "ashlar", shade=0.5, light=0.6)
        s.quad([w.at(r, b0, o0), w.at(r, b1, o1), w.at(r, t1, o1), w.at(r, t0, o0)], "ashlar", shade=0.55)
        s.quad([w.at(l, b1, o1), w.at(l, b0, o0), w.at(l, t0, o0), w.at(l, t1, o1)], "ashlar", shade=0.55)


def gable(s, w, eave, rise, steps, kind, hole=None):
    """The three-cornered wall over the end of a house."""
    long = w.length
    if not steps:
        s.face([w.at(0, eave), w.at(long, eave), w.at(long / 2, eave + rise)], kind, [(0, eave), (long, eave), (long / 2, eave + rise)], up=[30.0] * 3)
    else:
        n = steps
        for i in range(n):
            u0, u1 = long / 2.0 * i / n, long - long / 2.0 * i / n
            lo, hi = eave + rise * i / n, eave + rise * (i + 1) / n + 0.9
            pbox(s, w, u0, u1, lo, hi, -0.9, 0.05, kind, shade=0.5, under=False, back=True)
            if s.near:
                for a, b in ((u0, min(u0 + long / 2.0 / n, long / 2)), (max(u1 - long / 2.0 / n, long / 2), u1)):
                    pbox(s, w, a - 0.12, b + 0.12, hi, hi + 0.22, -1.05, 0.2, kind, shade=0.75, back=True)
    if hole and s.near:
        o = window(hole, long / 2.0, eave + rise * 0.18, 0.8)
        pbox(s, w, o["u0"] - 0.2, o["u1"] + 0.2, o["y0"], o["y1"], 0.0, 0.14, kind, shade=0.8)
        pbox(s, w, o["u0"], o["u1"], o["y0"] + 0.2, o["y1"] - 0.2, 0.0, 0.16, "dark")


def slopes(s, rnd, p, walls, eave, rise, roof):
    """The slates of a gable or hip roof, with holes where they are gone."""
    over = p.get("over_m", 0.6)
    wide, deep = p["size_m"]
    pull = min(deep / 2.0, wide / 2.0 - 0.5) if roof == "hip" else 0.0
    drop = over * rise / (deep / 2.0)
    ridge = eave + rise
    gone = p.get("roof_gone")
    n = max(4, int(wide / (1.6 if s.near else 6.0)))
    long = math.hypot(deep / 2.0 + over, rise + drop)
    for w in (walls[0], walls[2]):
        flip = w is walls[2]
        rag = [rnd.uniform(-0.10, 0.10) for _ in range(n + 1)]
        for i in range(n):
            e0, e1 = wide * i / n, wide * (i + 1) / n
            q = (e0 + e1) / 2.0 / wide
            q = 1.0 - q if flip else q

            def up(u, t):  # a point t up the slope over u
                if roof == "hip":
                    lo = (pull + over) * t - over
                    u = lo + (wide - 2.0 * lo) * u / wide
                return w.at(u, eave - drop + (rise + drop) * t, over - (deep / 2.0 + over) * t)

            broken = gone is not None and gone[0] + rag[i] * 0.4 < q < gone[1] + rag[i] * 0.4
            tops = 1.0
            if broken:
                tops = min(max(p.get("roof_left", 0.22) + rag[i] * 1.4, 0.0), 1.0)
                if s.near or i % 2 == 0:
                    beam(s, up(e0, 0.0), up(e0, 1.0 if rnd.random() < 0.8 else rnd.uniform(0.4, 0.9)), 0.2, 0.3)
            if tops > 0.03:
                k = 2 if s.near and tops > 0.5 else 1
                for j in range(k):
                    t0, t1 = tops * j / k, tops * (j + 1) / k
                    s.face([up(e0, t0), up(e1, t0), up(e1, t1), up(e0, t1)], "slate", [(e0, t0 * long), (e1, t0 * long), (e1, t1 * long), (e0, t1 * long)], 0.4 + 0.02 * (i % 3))
                    if gone is not None:
                        s.face([up(e1, t0), up(e0, t0), up(e0, t1), up(e1, t1)], "wood", [(0, 0), (1, 0), (1, 1), (0, 1)], light=0.6)
        every = p.get("dormers_m", 0.0)
        if every and s.near:
            m = int((wide - 2 * pull - 4.0) / every) + 1
            for i in range(m):
                u = wide / 2.0 + (i - (m - 1) / 2.0) * every
                q = 1.0 - u / wide if flip else u / wide
                if gone is None or not gone[0] - 0.05 < q < gone[1] + 0.05:
                    dormer(s, w.at(u, eave + rise * 0.2, -deep / 2.0 * 0.16), w.out, 1.7, 1.9, deep * 0.24)
    if roof == "hip":
        for w in (walls[1], walls[3]):
            half = w.length / 2.0
            a, b = w.at(-over, eave - drop, over), w.at(w.length + over, eave - drop, over)
            t = w.at(half, ridge, -pull)
            s.face([a, b, t], "slate", [(0, 0), (2 * half, 0), (half, long)], 0.4)
    if gone is not None:  # what one sees through the holes
        c = [walls[0].at(0, eave - 0.4), walls[0].at(wide, eave - 0.4), walls[2].at(0, eave - 0.4), walls[2].at(wide, eave - 0.4)]
        s.quad(c, "wood", light=0.4)
        for w in (walls[1], walls[3]) if roof == "gable" else ():
            m = w.length / 2.0
            s.face([w.at(w.length, eave, -0.5), w.at(0, eave, -0.5), w.at(m, ridge, -0.5)], "rubble", [(0, 0), (2 * m, 0), (m, rise)], light=0.55)
    # the ridge
    w = walls[0]
    for i in range(n):
        a, b = max(wide * i / n, pull), min(wide * (i + 1) / n, wide - pull)
        q = (a + b) / 2.0 / wide
        if b > a and (gone is None or not gone[0] - 0.04 < q < gone[1] + 0.04):
            beam(s, w.at(a, ridge + 0.05, -deep / 2.0), w.at(b, ridge + 0.05, -deep / 2.0), 0.5, 0.35, "slate")
    if s.near and gone is not None:
        a, b = wide * max(gone[0], 0.0), wide * min(gone[1], 1.0)
        beam(s, w.at(a, ridge - 0.2, -deep / 2.0), w.at(a + (b - a) * 0.8, ridge - 0.2, -deep / 2.0), 0.3, 0.4)


def keep(s, rnd, p):
    """A square tower: at, side_m, turn_deg, y0, y1, windows (rows for all
    sides), batter_m, crown, corner turrets {"r_m", "up_m", "down_m",
    "roof_m", "lost": [index]}, roof_m (steep, four-sided), courses, buttress."""
    half = p["side_m"]
    q = dict(p, size_m=[half, half])
    c = corners(q)
    y0, y1 = p["y0"], p["y1"]
    batter, knee = p.get("batter_m", 0.0), y0 + min((y1 - y0) * 0.35, 30.0)

    def lean(y):
        return batter * max(0.0, (knee - y) / (knee - y0)) ** 1.2

    out = p.get("head_out_m", 1.3)
    for i in range(4):
        w = Flat(c[i], c[(i + 1) % 4], lean)
        rows = p.get("sides", {}).get(str(i), p.get("windows", []))
        skin(s, w, y0, y1, rows_of(w, rows, p.get("margin_m", 3.0)), ivy=p.get("ivy", 0.0), levels=[y0 + (knee - y0) * f for f in (0.5, 1.0)] if batter else [], worn=p.get("wear", 0.4), light=lambda y: 0.78 if y > y1 - 2.5 else 1.0)
        for y in p.get("courses", []):
            course(s, w, y, 0.5, 0.35)
        n = p.get("ribs", 0)
        for k in range(n):  # flat ribs that run all the way up
            u = w.length * (k + 0.5) / n
            pbox(s, w, u - 0.9, u + 0.9, y0, y1 - 2.0, -0.2, 0.9, shade=0.5)
        if p.get("crown", True):
            crown(s, w, y1, out)
            battlements(s, w, y1, out=out, lost=p.get("lost", 0.08))
    s.face([np.array([x, y1 + 0.1, z]) for x, z in c], "paving", [tuple(q) for q in c], 0.4)
    t = p.get("turrets")
    if t:
        for i, (x, z) in enumerate(c):
            missing = i in t.get("lost", [])
            part = {"at": [x, z], "r_m": t["r_m"], "y0": y1 - t["down_m"], "y1": y1 + t["up_m"] * (0.45 if missing else 1.0), "batter_m": 0.0, "sides": [16, 8], "windows": [[y1 + 1.6, "slit", 3.2, 0.9]], "courses": [y1 - 0.4], "ivy": 0.0}
            part.update({"worn_m": 4.0} if missing else {"roof_m": t["roof_m"], "head_m": 2.4, "head_out_m": 0.7})
            hanging(s, x, z, part)
            tower(s, rnd, part)
    if p.get("roof_m"):
        x, z = p["at"]
        r = half / math.sqrt(2.0) * p.get("roof_wide", 0.86)
        cone(s, x, z, r, y1 + 0.3, p["roof_m"], (4, 4), over=0.4, gone=p.get("roof_gone"), start=math.radians(45.0 - p.get("turn_deg", 0.0)))


def hanging(s, x, z, part):
    """The cone of stone on which a turret grows out of a wall."""
    if not s.near:
        return
    r, foot = part["r_m"], Round(x, z, part["r_m"], None, (16, 8), 0.0)
    cuts = foot.splits(True)
    tip = np.array([x, part["y0"] - r * 2.2, z])
    for a, b in zip(cuts, cuts[1:]):
        s.face([tip, foot.at(b, part["y0"]), foot.at(a, part["y0"])], "ashlar", [(a, 0), (b, 3), (a, 3)], light=0.75)


def turret(s, rnd, p):
    """A small tower that hangs on a wall or corner: as tower, y0 is the end
    of its cone."""
    x, z = p["at"]
    part = {"sides": [16, 8], "batter_m": 0.0, "head_m": 2.4, "head_out_m": 0.7, **p}
    hanging(s, x, z, part)
    tower(s, rnd, part)


def arcade(s, rnd, p):
    """An open gallery before a wall: from, to, y0 (floor), high_m, every_m,
    deep_m, lean_m (rise of its roof to the wall behind; 0: a walk with
    battlements on top), gone (share of the bays whose roof has fallen in)."""
    w, deep, y0, high = Flat(p["from"], p["to"]), p.get("deep_m", 4.0), p["y0"], p["high_m"]
    n = max(1, int(round(w.length / p.get("every_m", 4.5))))
    each = w.length / n
    half = each * 0.36
    holes = [{"u0": each * (i + 0.5) - half, "u1": each * (i + 0.5) + half, "y0": y0, "spring": y0 + high * 0.55, "y1": y0 + high * 0.9, "deep": 0.9, "through": True} for i in range(n)]
    skin(s, w, y0, y0 + high, holes, worn=0.5, ivy=p.get("ivy", 0.0))
    inside = Moved(Flat(p["to"], p["from"]), 0.9)
    skin(s, inside, y0, y0 + high, [dict(o, deep=0.02) for o in holes], worn=0.5, light=lambda y: 0.6)
    course(s, w, y0 + high - 0.4)
    s.quad([w.at(0, y0 + 0.05), w.at(w.length, y0 + 0.05), w.at(w.length, y0 + 0.05, -deep), w.at(0, y0 + 0.05, -deep)], "paving", light=0.7)
    for u, turn in ((0.0, False), (w.length, True)):
        end = [w.at(u, y0, -deep), w.at(u, y0), w.at(u, y0 + high), w.at(u, y0 + high, -deep)]
        s.quad(end, "ashlar", light=0.6 if turn else 0.8)
        s.quad(end[::-1], "ashlar", light=0.8 if turn else 0.6)
    if s.near:
        for i in range(n + 1):
            u = min(max(each * i, 0.35), w.length - 0.35)
            pbox(s, w, u - 0.35, u + 0.35, y0, y0 + high * 0.55, 0.0, 0.28, shade=0.7)
            pbox(s, w, u - 0.5, u + 0.5, y0 + high * 0.55, y0 + high * 0.55 + 0.35, 0.0, 0.42, shade=0.75)
    rise = p.get("lean_m", 0.0)
    if not rise:
        s.quad([w.at(0, y0 + high), w.at(w.length, y0 + high), w.at(w.length, y0 + high, -deep), w.at(0, y0 + high, -deep)], "paving")
        battlements(s, w, y0 + high, lost=0.15)
        return
    long = math.hypot(deep, rise)
    for i in range(n):
        a, b = each * i, each * (i + 1)
        if rnd.random() < p.get("gone", 0.0):
            for u in (a + 0.2, (a + b) / 2.0):
                beam(s, w.at(u, y0 + high, 0.3), w.at(u, y0 + high + rise, -deep), 0.2, 0.26)
            continue
        roof = [w.at(a, y0 + high - 0.1, 0.4), w.at(b, y0 + high - 0.1, 0.4), w.at(b, y0 + high + rise, -deep), w.at(a, y0 + high + rise, -deep)]
        s.face(roof, "slate", [(a, 0), (b, 0), (b, long), (a, long)], 0.4)
        s.face(roof[::-1], "wood", [(0, 0), (1, 0), (1, 1), (0, 1)], light=0.45)


def stair(s, rnd, p):
    """A great open stair from the middle of its foot to that of its head:
    from, to (x, z), y0, y1, wide_m, foot (y its sides go down to), landings."""
    a, b = np.array([p["from"][0], 0.0, p["from"][1]]), np.array([p["to"][0], 0.0, p["to"][1]])
    long = float(np.linalg.norm(b - a))
    way = (b - a) / long
    side = np.cross(way, UP) * p["wide_m"] / 2.0
    rise, foot = p["y1"] - p["y0"], p.get("foot", p["y0"])
    n = max(2, int(rise / (0.32 if s.near else 2.4)))
    rests = p.get("landings", 0)
    tread = long / (n + rests * 8)
    u, y = 0.0, p["y0"]
    for i in range(n):
        deep = tread * (9 if rests and i % max(1, n // (rests + 1)) == 0 and 0 < i <= rests * (n // (rests + 1)) else 1)
        y += rise / n
        c, d = a + way * u, a + way * min(u + deep, long)
        s.quad([c - side + UP * (y - rise / n), c + side + UP * (y - rise / n), c + side + UP * y, c - side + UP * y], "ashlar", shade=rnd.random(), light=0.85)
        s.quad([c - side + UP * y, c + side + UP * y, d + side + UP * y, d - side + UP * y], "paving", shade=0.5)
        for q, turn in ((side, False), (-side, True)):
            wall = [c + q + UP * foot, d + q + UP * foot, d + q + UP * y, c + q + UP * y]
            s.quad(wall[::-1] if turn else wall, "ashlar", shade=0.5)
        u += deep
    e = a + way * long
    s.quad([e + side + UP * foot, e - side + UP * foot, e - side + UP * y, e + side + UP * y], "ashlar")
    for q in (side, -side):  # its low walls
        k = max(1, int(long / 6.0))
        for i in range(k):
            c, d = (a + way * long * f + q + UP * (p["y0"] + rise * f + 0.7) for f in (i / k, (i + 1) / k))
            if rnd.random() > 0.08:
                beam(s, c, d, 0.8, 1.4, "ashlar", ends=True)


def fallen(s, rnd, p):
    """Blocks that have come down: at (x, z), r_m, count, y, size_m."""
    size = p.get("size_m", 1.0)
    for _ in range(p["count"] if s.near else p["count"] // 4):
        t, r = rnd.uniform(0, math.tau), p["r_m"] * math.sqrt(rnd.random())
        k = size * rnd.uniform(0.5, 1.5)
        c = np.array([p["at"][0] + r * math.cos(t), p["y"] + k * rnd.uniform(-0.1, 0.25) + (1.0 - r / p["r_m"]) * p.get("heap_m", 0.0), p["at"][1] + r * math.sin(t)])
        way = np.array([rnd.uniform(-1, 1), rnd.uniform(-0.35, 0.35), rnd.uniform(-1, 1)])
        way = way / np.linalg.norm(way) * k * rnd.uniform(0.6, 1.1)
        beam(s, c - way, c + way, k, k * rnd.uniform(0.6, 1.0), "ashlar", ends=True)


def gate(s, rnd, p):
    """A gate wall between two points with one high arch: from, to, y0, y1,
    wide_m, high_m, deep_m; it is closed by a portcullis whose bars nobody
    fits between (GAP_M) and old doors right behind it, so that nobody has room there
    (DOOR_M). orders: so many wider arches stand
    in front of it, one before the other; shield_m: a carved shield over it."""
    w = Flat(p["from"], p["to"], lambda y: 0.0)
    y0, sill = p["y0"], p["sill"]
    u = w.length / 2.0
    gate_front(s, w, u, p)
    o = {"u0": u - p["wide_m"] / 2, "u1": u + p["wide_m"] / 2, "y0": sill, "spring": sill + p["high_m"] * 0.6, "y1": sill + p["high_m"], "deep": p.get("deep_m", 5.0) * 0.55 + DOOR_M, "back": "wood", "frame": 0.9}
    rows = rows_of(w, p.get("windows", []))
    skin(s, w, y0, p["y1"], [o, *rows], worn=0.3)
    crown(s, w, p["y1"], 1.1)
    battlements(s, w, p["y1"], out=1.1)
    s.quad([w.at(0, p["y1"]), w.at(w.length, p["y1"]), w.at(w.length, p["y1"], -9.0), w.at(0, p["y1"], -9.0)], "paving")
    back = Flat(p["to"], p["from"])
    skin(s, Moved(back, 9.0), y0, p["y1"], worn=0.3)
    if s.near:
        deep = -p.get("deep_m", 5.0) * 0.55
        bar = 0.22
        n = math.ceil(p["wide_m"] / (GAP_M + bar))
        line = arch_line(o["u0"], o["u1"], o["spring"], o["y1"], 12)
        for i in range(1, n):  # the portcullis
            v = o["u0"] + p["wide_m"] * i / n
            hi = float(np.interp(v, [q[0] for q in line], [q[1] for q in line]))
            beam(s, w.at(v, sill + 0.05, deep), w.at(v, hi, deep), bar, bar, "metal")
            tip = w.at(v, sill + 0.05, deep)
            beam(s, tip, tip - UP * 0.35, bar * 0.6, bar * 0.6, "metal")
        for y in np.arange(sill + 0.7, o["spring"] + 1.0, 1.1):
            beam(s, w.at(o["u0"], y, deep + 0.09), w.at(o["u1"], y, deep + 0.09), 0.2, 0.16, "metal")


def gate_front(s, w, u, p):
    """What stands in front of a gate's arch (see gate)."""
    half, high, sill = p["wide_m"] / 2.0, p["high_m"], p["sill"]
    orders = int(p.get("orders", 0))
    for k in range(orders):  # the outermost first
        out, wide = 0.9 * (orders - k), 1.3 * (k + 1)
        inner = arch_line(u - half - wide + 1.3, u + half + wide - 1.3, sill + high * 0.6, sill + high + (wide - 1.3) * 1.1, 8 if s.near else 3)
        outer = arch_line(u - half - wide, u + half + wide, sill + high * 0.6, sill + high + wide * 1.1, 8 if s.near else 3)
        out = 0.9 * (k + 1)
        inner = [(inner[0][0], sill), *inner, (inner[-1][0], sill)]
        outer = [(outer[0][0], sill), *outer, (outer[-1][0], sill)]
        for a, b, c, d in zip(inner, inner[1:], outer, outer[1:]):
            shade = s_rnd.random()
            s.quad([w.at(*b, out), w.at(*d, out), w.at(*c, out), w.at(*a, out)], "ashlar", shade=shade)
            s.quad([w.at(*a), w.at(*b), w.at(*b, out), w.at(*a, out)], "ashlar", shade=shade, light=0.75)
            s.quad([w.at(*c, out), w.at(*d, out), w.at(*d), w.at(*c)], "ashlar", shade=shade)
        if s.near:  # a slim column in every step, with a foot and a head
            for x in (u - half - wide + 1.3, u + half + wide - 1.3):
                top = sill + high * 0.6
                pbox(s, w, x - 0.22, x + 0.22, sill, top, out, out + 0.44, "plain")
                pbox(s, w, x - 0.42, x + 0.42, sill, sill + 1.1, out, out + 0.7, "plain")
                pbox(s, w, x - 0.42, x + 0.42, top - 0.7, top, out, out + 0.7, "plain")
    size = p.get("shield_m", 0.0)
    if size:
        y = p.get("shield_y", sill + high + 1.3 * orders * 1.1 + size * 0.75)
        rim = [(-0.5, 0.6), (-0.5, -0.05), (-0.3, -0.42), (0.0, -0.66), (0.3, -0.42), (0.5, -0.05), (0.5, 0.6)]
        for grow, out in ((1.16, 0.55), (1.0, 0.8)):
            pts = [(u + a * size * grow, y + b * size * grow) for a, b in rim]
            s.face([w.at(*q, out) for q in pts], "plain", pts, 0.8 if grow > 1.1 else 0.35)
            for a, b in zip(pts, pts[1:] + pts[:1]):
                s.quad([w.at(*b, out), w.at(*a, out), w.at(*a), w.at(*b)], "plain", shade=0.5)


class Moved:
    """A wall face moved outwards."""

    smooth = False

    def __init__(self, wall, by):
        self.w, self.by, self.length = wall, by, wall.length

    def at(self, u, y, off=0.0):
        return self.w.at(u, y, off + self.by)

    def normal(self, u, y):
        return self.w.normal(u, y)

    def splits(self, near):
        return []


def ground(s, rnd, p):
    """A raised yard: points (x, z) seen anticlockwise from above, y."""
    pts = p["points"]
    n = len(pts)
    mid = (sum(q[0] for q in pts) / n, sum(q[1] for q in pts) / n)
    for i in range(n):
        a, b = pts[i], pts[(i + 1) % n]
        s.face([np.array([q[0], p["y"], q[1]]) for q in (a, b, mid)], p.get("of", "paving"), [tuple(a), tuple(b), mid], 0.4)


def bridge(s, rnd, p):
    """Arches in a row along x: length_m, wide_m, deck (y in the middle), ends
    (y at both ends, or
    [y at -x, y at +x]), arches [[middle u, half width, spring y]], water (y of
    the piers' foot), rail_m; u runs from 0 at -x. Broken places: bites
    [[u, side, half length, deep_m], ...] are torn out of the edge of the deck
    on the side 1 (+z) or -1, over a pier; rail_gone [[u0, u1, side], ...]."""
    long, wide = p["length_m"], p["wide_m"]
    foot = p["foot"]
    low, high = p["ends"] if isinstance(p["ends"], list) else (p["ends"], p["ends"])

    def deck(u):
        t = 2.0 * u / long - 1.0
        return low + (high - low) * u / long + (p["deck"] - (low + high) / 2.0) * (1.0 - t * t)

    bites = p.get("bites", [])

    def lost(u, side):  # how far the deck's edge is torn back
        out = 0.0
        for m, z, half, deep in bites:
            if z == side and abs(u - m) < half:
                rag = 0.5 + 0.5 * math.sin(u * 5.3 + m) * math.sin(u * 2.1)
                out = max(out, deep * min(1.0, 2.5 * (1.0 - abs(u - m) / half)) * (0.7 + 0.3 * rag))
        return out

    def drop(u, side):  # and how far the wall below it is gone
        return min(2.8, 0.9 * lost(u, side))

    deepest = max([b[3] for b in bites], default=0.0)
    front = Flat((-long / 2, wide / 2), (long / 2, wide / 2))
    back = Flat((long / 2, -wide / 2), (-long / 2, -wide / 2))
    for w, flip in ((front, False), (back, True)):
        holes = []
        for m, half, spring in p["arches"]:
            u = long - m if flip else m
            apex = min(spring + half * 1.02, deck(m) - 1.5)
            holes.append({"u0": u - half, "u1": u + half, "y0": foot, "spring": spring, "y1": apex, "deep": wide if not flip else 0.02, "through": True})
        side = -1 if flip else 1
        along = (lambda u: long - u) if flip else (lambda u: u)
        if bites:  # its top is a ledge that runs in under the deck
            skin(s, w, foot, 0.0, holes, top=lambda u, at=along, z=side: deck(at(u)) - 0.04 - drop(at(u), z), step=1.0, ivy=0.55, worn=0.5, thick=deepest + 0.8)
        else:
            skin(s, w, foot, 0.0, holes, top=lambda u, at=along: deck(at(u)), step=4.0, ivy=0.55, worn=0.5)
        n = int(long / (2.4 if s.near else 9.0))
        for i in range(n):
            a, b = long * i / n, long * (i + 1) / n
            mid = along((a + b) / 2.0)
            ya = deck(mid)
            if max(lost(mid + k * (b - a) / 2.0, side) for k in (-1, 0, 1)) > 0.05:
                continue
            pbox(s, w, a, b, ya - 0.45, ya, -0.1, 0.4, shade=0.7)
            bare = any(z == side and u0 <= mid <= u1 for u0, u1, z in p.get("rail_gone", []))
            if rnd.random() > 0.05 and not bare:
                pbox(s, w, a, b, ya, ya + p.get("rail_m", 1.25) - (rnd.uniform(0.1, 0.6) if rnd.random() < 0.12 else 0.0), -0.75, 0.0, back=True)
        if s.near:  # a ring of stones round each arch
            for o in holes:
                line = arch_line(o["u0"], o["u1"], o["spring"], o["y1"], 9)
                mid = ((o["u0"] + o["u1"]) / 2.0, o["spring"] - 1.0)
                for (u0, v0), (u1, v1) in zip(line, line[1:]):
                    wid = []
                    for u, v in ((u0, v0), (u1, v1)):
                        d = math.hypot(u - mid[0], v - mid[1])
                        wid.append((u + (u - mid[0]) / d * 1.1, v + (v - mid[1]) / d * 1.1))
                    s.quad([w.at(u0, v0, 0.18), w.at(*wid[0], 0.18), w.at(*wid[1], 0.18), w.at(u1, v1, 0.18)], "ashlar", shade=rnd.random())
                    s.quad([w.at(*wid[0], 0.18), w.at(*wid[0]), w.at(*wid[1]), w.at(*wid[1], 0.18)], "ashlar", shade=0.6)
        # cutwaters
        ms = sorted(p["arches"])
        for (m0, h0, _), (m1, h1, _) in zip(ms, ms[1:]):
            u = ((m0 + h0) + (m1 - h1)) / 2.0
            u = long - u if flip else u
            half = max((m1 - h1 - m0 - h0) / 2.0, 1.2)
            hi = min(ms[0][2], ms[-1][2]) + 3.2
            a, b, t = w.at(u - half, foot), w.at(u + half, foot), w.at(u, foot, half * 1.5)
            r = UP * (hi - foot)
            for x, y in ((a, t), (t, b)):
                s.face([x, y, y + r, x + r], "ashlar", [(0, foot), (4, foot), (4, hi), (0, hi)], 0.45, up=[0, 0, hi - foot, hi - foot], ivy=0.4)
            peak = w.at(u, hi + half * 1.6)
            s.face([a + r, t + r, peak], "ashlar", [(0, 0), (3, 0), (3, 3)], 0.6)
            s.face([t + r, b + r, peak], "ashlar", [(0, 0), (3, 0), (0, 3)], 0.6)
    n = int(long / (3.0 if s.near else 8.0))
    us = {long * i / n for i in range(n + 1)}
    for m, _, half, _ in bites:
        us |= {m + half * k / 8.0 for k in range(-8, 9)}
    us = sorted(us)
    for a, b in zip(us, us[1:]):
        (fa, fb), (ba, bb) = ((lost(a, z), lost(b, z)) for z in (1, -1))
        s.face([front.at(a, deck(a), -fa), front.at(b, deck(b), -fb), back.at(long - b, deck(b), -bb), back.at(long - a, deck(a), -ba)], "paving", [(a, fa), (b, fb), (b, wide - bb), (a, wide - ba)], 0.5)
        for w, x0, x1, y0, y1, d0, d1, z in ((front, a, b, deck(a), deck(b), fa, fb, 1), (back, long - b, long - a, deck(b), deck(a), bb, ba, -1)):
            if max(d0, d1) > 0.0:  # the torn edge, down to the ledge
                u0, u1 = (a, b) if z == 1 else (b, a)
                low0, low1 = y0 - drop(u0, z) - 0.3, y1 - drop(u1, z) - 0.3
                s.face([w.at(x0, low0, -d0), w.at(x1, low1, -d1), w.at(x1, y1, -d1), w.at(x0, y0, -d0)], "rubble", [(x0, low0), (x1, low1), (x1, y1), (x0, y0)], 0.4)


def slabs(s, rnd, p):
    """Upright stones in rows (a graveyard): at [[x, z, y, turn, kind], ...];
    kinds: "round", "cross", "table", "broken"."""
    for x, z, y, turn, kind in p["at"]:
        a = math.radians(turn)
        w = Flat((x - 0.5 * math.cos(a), z + 0.5 * math.sin(a)), (x + 0.5 * math.cos(a), z - 0.5 * math.sin(a)))
        tilt = rnd.uniform(-0.09, 0.12)
        w.lean = lambda v, tilt=tilt, y=y: (v - y) * tilt
        half, high, deep = rnd.uniform(0.32, 0.46), rnd.uniform(0.9, 1.45), rnd.uniform(0.14, 0.22)
        if kind == "table":
            pbox(s, w, -0.5, 1.5, y - 0.4, y + 0.62, -0.5, 0.5, "plain", back=True)
            pbox(s, w, -0.65, 1.65, y + 0.62, y + 0.8, -0.65, 0.65, "plain", back=True)
        elif kind == "cross":
            pbox(s, w, 0.38, 0.62, y - 0.5, y + 1.9, -0.12, 0.12, "plain", back=True)
            pbox(s, w, 0.05, 0.95, y + 1.15, y + 1.42, -0.11, 0.11, "plain", back=True)
            pbox(s, w, 0.1, 0.9, y - 0.4, y + 0.22, -0.4, 0.4, "plain", back=True)
        else:
            top = high * (rnd.uniform(0.35, 0.6) if kind == "broken" else 1.0)
            pbox(s, w, 0.5 - half, 0.5 + half, y - 0.5, y + top, -deep / 2, deep / 2, "plain", back=True)
            if kind == "round" and s.near:
                line = arch_line(0.5 - half, 0.5 + half, y + top, y + top + half * 0.9, 4)
                for off, turn_ in ((deep / 2, 1), (-deep / 2, -1)):
                    s.face([w.at(u, v, off) for u, v in line][:: -turn_], "plain", line[:: -turn_], 0.5)
                for q, r in zip(line, line[1:]):
                    s.quad([w.at(*q, deep / 2), w.at(*r, deep / 2), w.at(*r, -deep / 2), w.at(*q, -deep / 2)], "plain", shade=0.5)


def beams(s, rnd, p):
    """Things of wood and iron: "list" of [from, to, wide, high, kind] with
    points [x, y, z], and "wheels" of [middle, radius, turn_deg, wide]."""
    for a, b, wide, high, *kind in p["list"]:
        beam(s, a, b, wide, high, *kind, ends=True)
    for middle, radius, turn, wide in p.get("wheels", []):
        n, c, t = 12 if s.near else 6, np.asarray(middle, dtype=float), math.radians(turn)
        out = np.array([math.cos(t), 0.0, math.sin(t)])
        ring = [c + (out * math.cos(math.tau * k / n) + UP * math.sin(math.tau * k / n)) * radius for k in range(n)]
        for k in range(n):
            beam(s, ring[k], ring[(k + 1) % n], wide, wide * 1.3)
            if k % 2 == 0:
                beam(s, c, ring[k], wide * 0.6, wide * 0.6)


PARTS = {
    "arcade": arcade,
    "beams": beams,
    "block": block,
    "bridge": bridge,
    "curtain": curtain,
    "fallen": fallen,
    "gate": gate,
    "ground": ground,
    "keep": keep,
    "slabs": slabs,
    "stair": stair,
    "tower": tower,
    "turret": turret,
}


def settle(shell, since, place):
    """Moves what was built after the point number `since`: {"at": [x, z],
    "y", "turn_deg"}."""
    a = math.radians(place.get("turn_deg", 0.0))
    turn = np.array([[math.cos(a), 0.0, math.sin(a)], [0.0, 1.0, 0.0], [-math.sin(a), 0.0, math.cos(a)]])
    by = np.array([place["at"][0], place.get("y", 0.0), place["at"][1]])
    shell.pos[since:] = [turn @ p + by for p in shell.pos[since:]]
    shell.nrm[since:] = [turn @ n for n in shell.nrm[since:]]


def build(spec, near=True):
    """{group: Shell} of one model."""
    out = {}
    for i, part in enumerate(spec["parts"]):
        key = f"{spec['name']}:{spec['seed']}:{i}"
        s_rnd.seed(key)
        shell = out.setdefault(part.get("group", "all") if near else "all", Shell(near))
        since = len(shell.pos)
        PARTS[part["kind"]](shell, random.Random(key), part)
        if "place" in part:
            settle(shell, since, part["place"])
    return {k: v for k, v in out.items() if v.pos}


def glb_bytes(shells):
    """A binary glTF file with one mesh node per group."""
    blob, views, accessors, meshes, nodes = [], [], [], [], []
    size = 0

    def add(data, kind, code, target, limits=False):
        nonlocal size
        entry = {"bufferView": len(views), "componentType": code, "count": len(data), "type": kind}
        if limits:
            entry.update(min=data.min(axis=0).tolist(), max=data.max(axis=0).tolist())
        accessors.append(entry)
        views.append({"buffer": 0, "byteOffset": size, "byteLength": data.nbytes, "target": target})
        blob.append(data.tobytes())
        size += data.nbytes
        return len(accessors) - 1

    for name, m in sorted(shells.items()):
        parts = {
            "POSITION": add(np.asarray(m.pos, dtype="<f4"), "VEC3", 5126, 34962, True),
            "NORMAL": add(np.asarray(m.nrm, dtype="<f4"), "VEC3", 5126, 34962),
            "COLOR_0": add(np.clip(np.asarray(m.col, dtype="<f4"), 0.0, 1.0), "VEC4", 5126, 34962),
            "TEXCOORD_0": add(np.asarray(m.uv, dtype="<f4"), "VEC2", 5126, 34962),
            "TEXCOORD_1": add(np.asarray(m.uv2, dtype="<f4"), "VEC2", 5126, 34962),
        }
        index = add(np.asarray(m.idx, dtype="<u4"), "SCALAR", 5125, 34963)
        nodes.append({"mesh": len(meshes), "name": name})
        meshes.append({"name": name, "primitives": [{"attributes": parts, "indices": index}]})
    head = {
        "asset": {"version": "2.0", "generator": "assetgen stonework"},
        "scene": 0,
        "scenes": [{"nodes": list(range(len(nodes)))}],
        "nodes": nodes,
        "meshes": meshes,
        "accessors": accessors,
        "bufferViews": views,
        "buffers": [{"byteLength": size}],
    }
    text = json.dumps(head, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    data = b"".join(blob)
    data += b"\0" * (-len(data) % 4)
    total = 12 + 8 + len(text) + 8 + len(data)
    return struct.pack("<4sII", b"glTF", 2, total) + struct.pack("<I4s", len(text), b"JSON") + text + struct.pack("<I4s", len(data), b"BIN\0") + data


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("--preset", required=True)
    p.add_argument("--out", required=True)
    p.add_argument("--only", default="")
    a = p.parse_args(argv)
    with open(a.preset, encoding="utf-8") as f:
        preset = json.load(f)
    os.makedirs(a.out, exist_ok=True)
    for spec in preset["models"]:
        if a.only and spec["name"] not in a.only.split(","):
            continue
        for near in (True, False):
            shells = build(spec, near)
            tris = sum(m.triangles() for m in shells.values())
            if tris > spec["max_tris"]:
                raise SystemExit(f"{spec['name']}: {tris} triangles, at most {spec['max_tris']}")
            name = spec["name"] + ("" if near else "_far") + ".glb"
            with open(os.path.join(a.out, name), "wb") as f:
                f.write(glb_bytes(shells))
            print(f"stonework: wrote {name}, {tris} triangles in {len(shells)} meshes")


if __name__ == "__main__":
    main()
