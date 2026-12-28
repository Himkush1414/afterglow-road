"""Ruined houses from a preset: walls of single stones with doors, windows and
broken tops, what is left of floors and roofs, chimneys and heaps of fallen
stone. No Blender needed:

  python -m tools.assetgen.ruins --preset <ruins.json> --out <dir>

A model is a list of flat faces. Vertex colour R says what a face is made of
(KINDS), G is a random number for each stone, beam or tile. UV is the place on
the stone in metres and UV2 its size, so that the shader finds the joints.
Everything is scaled to MODEL_M across, like the large rocks, and stands on
y = 0 with its foundation below. Deterministic for a preset.
"""
import argparse
import json
import math
import os
import random
import struct

import numpy as np

KINDS = {"stone": 0.0, "wood": 0.25, "tile": 0.5, "slate": 0.65, "floor": 0.75, "metal": 1.0}
MODEL_M = 2.0
UP = np.array([0.0, 1.0, 0.0])


class Mesh:
    def __init__(self):
        self.pos, self.nrm, self.col, self.uv, self.uv2, self.idx = [], [], [], [], [], []

    def quad(self, p, kind, shade, size=None):
        """Corners p[0..3], anticlockwise from the outside; size (m) along
        p0-p1 and p0-p3, by default their lengths."""
        p = [np.asarray(q, dtype=float) for q in p]
        n = np.cross(p[1] - p[0], p[3] - p[0])
        long = np.linalg.norm(n)
        if long < 1e-9:
            return
        w, h = size or (float(np.linalg.norm(p[1] - p[0])), float(np.linalg.norm(p[3] - p[0])))
        k = len(self.pos)
        self.pos += p
        self.nrm += [n / long] * 4
        self.col += [(KINDS[kind], shade, 1.0)] * 4
        self.uv += [(0.0, 0.0), (w, 0.0), (w, h), (0.0, h)]
        self.uv2 += [(w, h)] * 4
        self.idx += [k, k + 2, k + 1, k, k + 3, k + 2]  # the engine's front faces turn clockwise

    def box(self, centre, x, y, z, kind, shade, skip=()):
        """A box with the half axes x, y, z (a right-handed set)."""
        c, x, y, z = (np.asarray(v, dtype=float) for v in (centre, x, y, z))
        for name, a, b, o in (("+z", x, y, z), ("-z", -x, y, -z), ("+x", -z, y, x), ("-x", z, y, -x), ("+y", x, -z, y), ("-y", x, z, -y)):
            if name not in skip:
                self.quad([c + o - a - b, c + o + a - b, c + o + a + b, c + o - a + b], kind, shade)

    def beam(self, a, b, wide, high, kind, shade, roll=0.0):
        """A beam from a to b; its long side carries the grain (UV x)."""
        a, b = np.asarray(a, dtype=float), np.asarray(b, dtype=float)
        along = b - a
        length = np.linalg.norm(along)
        along = along / length
        side = np.cross(along, UP if abs(along[1]) < 0.95 else np.array([1.0, 0.0, 0.0]))
        side /= np.linalg.norm(side)
        up = np.cross(side, along)
        side, up = side * math.cos(roll) + up * math.sin(roll), up * math.cos(roll) - side * math.sin(roll)
        self.box((a + b) / 2.0, along * length / 2.0, up * high / 2.0, side * wide / 2.0, kind, shade)

    def triangles(self):
        return len(self.idx) // 3


def ragged(rnd, step, amount):
    """A broken line: a function of u that stays within +-amount."""
    knots = [rnd.uniform(-1.0, 1.0) for _ in range(64)]

    def at(u):
        f = max(u / step, 0.0)
        i = int(f)
        t = f - i
        return amount * (knots[i % 64] * (1.0 - t) + knots[(i + 1) % 64] * t)

    return at


def wall(m, rnd, a, b, thick, top, openings=(), base=-1.2, stone=(0.34, 0.62), course=(0.2, 0.32), kind="stone", reach=0.0, place=None, joints=(), levels=(), hole=None, lintel="wood"):
    """A wall of stones from a to b (x, z), its outside to the right of the way.
    top(u) is the height it still has at u metres; openings (from, to, sill, head).
    It goes on for `reach` metres beyond both ends, to fill a corner.
    place(u, y, out) puts it somewhere else than on the straight line; joints
    (metres along, height from which) and levels are lines the stones keep to;
    where hole(u, y) is true there is none."""
    a, b = np.array([a[0], 0.0, a[1]]), np.array([b[0], 0.0, b[1]])
    length = float(np.linalg.norm(b - a))
    along = (b - a) / length
    out = np.cross(along, UP)
    seed = rnd.uniform(0.0, 50.0)

    def solid(u, y):
        return -reach <= u <= length + reach and base <= y < top(u) and not any(o[0] < u < o[1] and o[2] < y < o[3] for o in openings) and not (hole and hole(u, y))

    def at(u, y, side):
        # both faces bulge a little, the same for neighbouring stones
        bulge = 0.022 * math.sin(2.1 * u + seed) * math.sin(1.7 * y + seed * 0.7) + 0.014 * math.sin(5.3 * u - 3.1 * y + seed)
        off = side * thick / 2.0 + bulge
        return place(u, y, off) if place else a + along * u + UP * y + out * off

    samples = max(40, int(length / 0.4))
    highest = max(top(length * i / samples) for i in range(samples + 1))
    marks = sorted({y for o in openings for y in (o[2], o[3]) if y > base} | set(levels))
    y = base
    while y < highest:
        y1 = y + rnd.uniform(*course)
        near = [s for s in marks if y + 0.08 < s < y1 + 0.08]
        y1 = near[0] if near else y1
        first, last = -reach, length + reach
        cuts = [first]
        while cuts[-1] < last:
            cuts.append(cuts[-1] + rnd.uniform(*stone))
        cuts = [c for c in cuts if c < last - 0.12] + [last]
        for o in openings:
            if o[2] < (y + y1) / 2.0 < o[3]:
                cuts = [c for c in cuts if abs(c - o[0]) > 0.1 and abs(c - o[1]) > 0.1 or c in (first, last)] + [o[0], o[1]]
        for u, low in joints:
            if y1 > low:
                cuts = [c for c in cuts if abs(c - u) > 0.15 or c in (first, last)] + [u]
        cuts = sorted(set(cuts))
        mid = (y + y1) / 2.0
        there = [solid((p + q) / 2.0, mid) for p, q in zip(cuts, cuts[1:])]
        for i, (p, q) in enumerate(zip(cuts, cuts[1:])):
            if not there[i]:
                continue
            shade = rnd.random()
            m.quad([at(p, y, 1), at(q, y, 1), at(q, y1, 1), at(p, y1, 1)], kind, shade)
            m.quad([at(q, y, -1), at(p, y, -1), at(p, y1, -1), at(q, y1, -1)], kind, rnd.random())
            if i == 0 or not there[i - 1]:
                m.quad([at(p, y, -1), at(p, y, 1), at(p, y1, 1), at(p, y1, -1)], kind, shade)
            if i == len(there) - 1 or not there[i + 1]:
                m.quad([at(q, y, 1), at(q, y, -1), at(q, y1, -1), at(q, y1, 1)], kind, shade)
            spots = [p + (q - p) * k for k in (0.08, 0.5, 0.92)]
            if not all(solid(s, y1 + max(0.1, course[1] / 2.0)) for s in spots):  # no course may follow
                m.quad([at(p, y1, 1), at(q, y1, 1), at(q, y1, -1), at(p, y1, -1)], kind, shade)
            if y > base and not all(solid(s, y - 0.1) for s in spots):
                m.quad([at(p, y, -1), at(q, y, -1), at(q, y, 1), at(p, y, 1)], kind, shade)
        y = y1
    for o in openings:  # a beam over each opening that still has a wall above it
        if top((o[0] + o[1]) / 2.0) > o[3] + 0.1:
            m.beam(at(o[0] - 0.22, o[3] + 0.08, 0), at(o[1] + 0.22, o[3] + 0.08, 0), thick + 0.05, 0.18, lintel, rnd.random())


def heap(m, rnd, centre, radius, high, stones, size=(0.14, 0.42), kind="stone"):
    """Fallen stones on a low mound."""
    cx, cz = centre
    for _ in range(stones):
        r = radius * math.sqrt(rnd.random())
        ang = rnd.uniform(0.0, math.tau)
        y = high * max(1.0 - (r / radius) ** 1.4, 0.0) * rnd.uniform(0.75, 1.05)
        s = rnd.uniform(*size) * (1.1 - 0.4 * r / radius)
        half = np.array([s * rnd.uniform(0.6, 0.9), s * rnd.uniform(0.35, 0.6), s * rnd.uniform(0.45, 0.7)])
        q = np.linalg.qr(np.array([[rnd.gauss(0, 1) for _ in range(3)] for _ in range(3)]))[0]
        q = q if np.linalg.det(q) > 0 else -q
        flat = 0.45 if r > 0.6 * radius else 0.8  # those at the rim lie flat
        q = np.linalg.qr(np.eye(3) * (1.0 - flat) * 2.2 + q * flat)[0]
        q = q if np.linalg.det(q) > 0 else -q
        m.box([cx + r * math.cos(ang), y, cz + r * math.sin(ang)], q[:, 0] * half[0], q[:, 1] * half[1], q[:, 2] * half[2], kind, rnd.random())


def slope_tiles(m, rnd, a, b, up, rise, edge, tile, kind, miss):
    """Tiles on a slope: a to b along the eaves, `up` the unit vector up the
    slope, `rise` its length, edge(t) how far (m) from a they still lie."""
    a, b, up = np.asarray(a, dtype=float), np.asarray(b, dtype=float), np.asarray(up, dtype=float)
    length = float(np.linalg.norm(b - a))
    along = (b - a) / length
    out = np.cross(along, up)
    rows, cols = int(rise / tile[1]), int(length / tile[0])
    for j in range(rows):
        for i in range(cols):
            u = (i + 0.5 * (j % 2)) * tile[0]
            if u + tile[0] > edge(j / rows) or rnd.random() < miss:
                continue
            slip = rnd.uniform(0.0, 0.05) + (rnd.uniform(0.05, 0.3) if rnd.random() < 0.04 else 0.0)
            low = a + along * u + up * (j * tile[1] - slip) + out * 0.05
            high = low + up * tile[1] * 1.18 - out * 0.035
            w = along * (tile[0] - 0.012)
            shade = rnd.random()
            m.quad([low, low + w, high + w, high], kind, shade)
            m.quad([high - out * 0.02, high + w - out * 0.02, low + w - out * 0.02, low - out * 0.02], kind, shade)
            m.quad([low - out * 0.03, low + w - out * 0.03, low + w, low], kind, shade)


def farmhouse(m, rnd, s):
    """Two storeys, gables at the ends of x, a chimney on the standing gable;
    the far end has fallen in."""
    w, d = s["size_m"]
    eave, pitch, t = s["eave_m"], math.radians(s["pitch_deg"]), s["thick_m"]
    ridge = eave + d / 2.0 * math.tan(pitch)
    x0, x1, z0, z1 = -w / 2.0, w / 2.0, -d / 2.0, d / 2.0
    fall, line = s["falls_from"] * w, ragged(rnd, 0.9, 0.55)

    def side(flip):
        def top(u):
            x = u if flip else w - u  # metres from the standing end
            low = s["low_m"] + 0.5 * line(u + 7.0 * flip)
            k = min(max((x - fall) / s["fall_over_m"], 0.0), 1.0)
            return eave * (1.0 - k) + low * k + (0.0 if x < fall - 0.4 else line(u))

        return top

    def gable(standing):
        def top(u):
            full = eave + (d / 2.0 - abs(u - d / 2.0)) * math.tan(pitch)
            return full if standing else min(full, s["low_m"] + 0.9 * line(u) + 1.4 * (u / d))

        return top

    door, sill, head = (w * 0.42, w * 0.42 + 1.1, -0.2, 2.1), 0.95, 2.15
    front = [door, (w * 0.12, w * 0.12 + 1.0, sill, head), (w * 0.72, w * 0.72 + 1.0, sill, head)]
    front += [(w * f, w * f + 0.95, 3.45, 4.5) for f in (0.12, 0.43, 0.72)]
    back = [(w * f, w * f + 0.95, y, y + 1.1) for f in (0.2, 0.62) for y in (1.0, 3.45)]
    wall(m, rnd, (x0, z1), (x1, z1), t, side(True), front, reach=t / 2.0)
    wall(m, rnd, (x1, z0), (x0, z0), t, side(False), back, reach=t / 2.0)
    wall(m, rnd, (x0, z0), (x0, z1), t, gable(True), [(d * 0.68, d * 0.68 + 0.8, 3.4, 4.4)], reach=-t / 2.0)
    wall(m, rnd, (x1, z1), (x1, z0), t, gable(False), [(d * 0.3, d * 0.3 + 1.0, sill, head)], reach=-t / 2.0)
    wall(m, rnd, (x0 + w * 0.37, z0), (x0 + w * 0.37, z1), t * 0.7, lambda u: 2.7 + 1.2 * line(u + 20.0), [(d * 0.55, d * 0.55 + 0.95, -0.2, 2.05)])
    # the chimney, and the hearth at its foot
    cz, top = 0.0, ridge + 1.5
    for a, b in (((x0 - 0.1, cz + 0.55), (x0 + 0.95, cz + 0.55)), ((x0 + 0.95, cz + 0.55), (x0 + 0.95, cz - 0.55)), ((x0 + 0.95, cz - 0.55), (x0 - 0.1, cz - 0.55)), ((x0 - 0.1, cz - 0.55), (x0 - 0.1, cz + 0.55))):
        inner = a[0] == b[0] == x0 + 0.95
        ends = 0.12 if a[1] == b[1] else -0.12
        wall(m, rnd, a, b, 0.24, lambda u: top + 0.25 * line(u * 3.0), [(0.2, 0.9, 0.05, 1.15)] if inner else [], stone=(0.24, 0.4), course=(0.14, 0.2), reach=ends)
    # floor stones, joists of the upper floor and a few boards on them
    for i in range(int(w - 1)):
        for j in range(int(d - 1)):
            x, z, y = x0 + 0.5 + i, z0 + 0.5 + j, 0.1 + rnd.uniform(-0.02, 0.02)
            m.quad([[x, y, z + 0.98], [x + 0.98, y, z + 0.98], [x + 0.98, y, z], [x, y, z]], "floor", rnd.random())
    x = x0 + 0.6
    while x < x0 + fall + 1.2:
        long = 1.0 if x < x0 + fall - 0.6 else rnd.uniform(0.3, 0.75)
        m.beam([x, 2.72, z0 + 0.1], [x, 2.72 - (0.0 if long == 1.0 else 0.35), z0 + 0.1 + (d - 0.2) * long], 0.13, 0.2, "wood", rnd.random())
        x += 0.62
    z = z0 + 0.35
    while z < z1 - 0.3:
        if rnd.random() < 0.72:
            m.beam([x0 + 0.3, 2.85, z], [x0 + rnd.uniform(0.35, 0.95) * fall, 2.85, z], 0.2, 0.035, "wood", rnd.random())
        z += 0.215
    # the roof on the standing end: rafters, some broken, and tiles
    up = {1: np.array([0.0, math.sin(pitch), -math.cos(pitch)]), -1: np.array([0.0, math.sin(pitch), math.cos(pitch)])}
    span = d / 2.0 / math.cos(pitch)
    m.beam([x0 - 0.1, ridge - 0.12, 0.0], [x0 + fall * 0.96, ridge - 0.22, 0.0], 0.16, 0.22, "wood", rnd.random())
    x = x0 + 0.35
    while x < x0 + fall + 0.5:
        for sz in (1, -1):
            long = span if x < x0 + fall * 0.75 else span * rnd.uniform(0.25, 0.8)
            foot = np.array([x, eave - 0.05, sz * (d / 2.0 + 0.25)]) - up[sz] * 0.1
            m.beam(foot, foot + up[sz] * (long + 0.15), 0.1, 0.15, "wood", rnd.random())
        x += 0.68
    for sz in (1, -1):
        rim = ragged(rnd, 0.16, 0.55)
        reach = fall * (0.72 if sz == 1 else 0.5)
        ends = ([x0 - 0.25, x0 + fall], [x0 + fall, x0 - 0.25])[sz == -1]
        a = np.array([ends[0], eave, sz * (d / 2.0 + 0.32)]) + UP * 0.02
        b = np.array([ends[1], eave, sz * (d / 2.0 + 0.32)]) + UP * 0.02
        whole = float(np.linalg.norm(b - a))
        if sz == 1:
            slope_tiles(m, rnd, a, b, up[sz], span + 0.3, lambda t: reach + rim(t), (0.26, 0.3), "tile", 0.04)
        else:  # counted from the other end: mirrored
            mirror(m, rnd, a, b, up[sz], span + 0.3, whole, reach, rim)
    # what came down
    heap(m, rnd, (x0 + w * 0.76, 0.4), min(w, d) * 0.36, 1.15, s["stones"])
    heap(m, rnd, (x1 + 0.7, -0.8), 2.0, 0.5, s["stones"] // 3)
    for _ in range(7):
        a = np.array([x0 + w * rnd.uniform(0.5, 0.92), rnd.uniform(0.5, 1.3), rnd.uniform(z0, z1) * 0.7])
        go = np.array([rnd.uniform(-1.0, 1.0), rnd.uniform(0.0, 0.75), rnd.uniform(-1.0, 1.0)])
        m.beam(a, a + go / np.linalg.norm(go) * rnd.uniform(1.8, 3.8), 0.12, 0.17, "wood", rnd.random(), rnd.uniform(0.0, 1.5))


def mirror(m, rnd, a, b, up, rise, whole, reach, rim):
    """Tiles on the other slope, kept at the far end of a-b."""
    part = Mesh()
    slope_tiles(part, rnd, a, b, up, rise, lambda t: 1e9, (0.26, 0.3), "tile", 0.05)
    along = (np.asarray(b) - np.asarray(a)) / whole
    for k in range(0, len(part.pos), 4):
        q = part.pos[k : k + 4]
        t = float(np.dot((q[0] + q[2]) / 2.0 - a, up)) / rise
        if whole - float(np.dot(q[0] - a, along)) < reach + rim(max(t, 0.0)):
            m.quad(q, "tile", part.col[k][1])


def barn(m, rnd, s):
    """Stone foot, timber frame, boards with gaps; half of the roof is gone."""
    w, d = s["size_m"]
    eave, pitch, foot = s["eave_m"], math.radians(s["pitch_deg"]), s["foot_m"]
    ridge = eave + d / 2.0 * math.tan(pitch)
    x0, x1, z0, z1 = -w / 2.0, w / 2.0, -d / 2.0, d / 2.0
    line, fall = ragged(rnd, 1.1, 0.3), s["falls_from"] * w
    gate = (w * 0.4, w * 0.4 + 3.4, -0.2, eave - 0.3)
    low = lambda u: foot + 0.5 * line(u)  # noqa: E731
    wall(m, rnd, (x0, z1), (x1, z1), 0.45, low, [gate], reach=0.225)
    wall(m, rnd, (x1, z0), (x0, z0), 0.45, low, reach=0.225)
    wall(m, rnd, (x0, z0), (x0, z1), 0.45, low, reach=-0.225)
    wall(m, rnd, (x1, z1), (x1, z0), 0.45, low, reach=-0.225)
    lean = s["lean"]

    def post(x, y, z):  # the whole frame leans toward the broken end
        return np.array([x + lean * max(y - foot, 0.0) * (0.4 + 0.6 * (x - x0) / w), y, z])

    bays = max(int(round(w / 3.0)), 2)
    xs = [x0 + 0.2 + (w - 0.4) * i / bays for i in range(bays + 1)]
    for i, x in enumerate(xs):
        broken = x - x0 > fall + 1.0
        for z in (z0, z1):
            top = eave if not broken or rnd.random() < 0.4 else rnd.uniform(1.6, eave * 0.8)
            m.beam(post(x, foot - 0.25, z), post(x, top, z), 0.24, 0.24, "wood", rnd.random())
        if broken:
            continue
        m.beam(post(x, eave, z0 - 0.15), post(x, eave, z1 + 0.15), 0.2, 0.26, "wood", rnd.random())
        m.beam(post(x, eave, 0.0), post(x, ridge - 0.1, 0.0), 0.18, 0.18, "wood", rnd.random())
        for sz in (-1, 1):
            m.beam(post(x, eave - 0.05, sz * (d / 2.0 + 0.35)), post(x, ridge, 0.0), 0.16, 0.22, "wood", rnd.random())
            m.beam(post(x, eave - 1.1, sz * d / 2.0), post(x, eave, sz * (d / 2.0 - 1.1)), 0.13, 0.15, "wood", rnd.random())
    # long timbers: plates, purlins and the ridge
    for z, y in ((z0, eave), (z1, eave), (0.0, ridge), (z0 / 2.0, (eave + ridge) / 2.0 + 0.1), (z1 / 2.0, (eave + ridge) / 2.0 + 0.1)):
        end = x0 + fall + rnd.uniform(-0.2, 2.2)
        m.beam(post(x0 - 0.3, y, z), post(end, y - 0.1, z), 0.16, 0.18, "wood", rnd.random())
    # boards: upright on the walls
    for (ax, az), (bx, bz), cut in (((x0, z1), (x1, z1), gate), ((x1, z0), (x0, z0), None), ((x0, z0), (x0, z1), None), ((x1, z1), (x1, z0), None)):
        long = math.hypot(bx - ax, bz - az)
        ux, uz = (bx - ax) / long, (bz - az) / long
        end = ax == bx
        u = 0.1
        while u < long - 0.1:
            x, z = ax + ux * u - uz * 0.14, az + uz * u + ux * 0.14
            gone = s["gaps"] + (0.55 if x - x0 > fall else 0.0)
            top = eave + ((d / 2.0 - abs(u - d / 2.0)) * math.tan(pitch) if end else 0.0)
            if not (cut and cut[0] < u < cut[1]) and rnd.random() > gone:
                if x - x0 > fall or rnd.random() < 0.12:
                    top = foot + (top - foot) * rnd.uniform(0.25, 0.95)
                a, b = post(x, foot - 0.15, z), post(x + rnd.uniform(-0.05, 0.05), top, z)
                shade, half = rnd.random(), np.array([ux, 0.0, uz]) * 0.095
                out = np.array([-uz, 0.0, ux]) * 0.015
                m.quad([a - half + out, b - half + out, b + half + out, a + half + out][::-1], "wood", shade)
                m.quad([a - half - out, b - half - out, b + half - out, a + half - out], "wood", shade)
            u += 0.205
    # roof boards on the standing part
    up = {1: np.array([0.0, math.sin(pitch), -math.cos(pitch)]), -1: np.array([0.0, math.sin(pitch), math.cos(pitch)])}
    span = d / 2.0 / math.cos(pitch) + 0.45
    for sz in (1, -1):
        x = x0 - 0.35
        while x < x0 + fall + 0.8:
            k = (x - x0) / fall
            if rnd.random() > 0.05 + 0.75 * max(k - 0.55, 0.0) / 0.45:
                start = 0.0 if rnd.random() < 0.85 else span * rnd.uniform(0.2, 0.6)
                foot_at = post(x, eave + 0.12, sz * (d / 2.0 + 0.4))
                m.beam(foot_at + up[sz] * start, foot_at + up[sz] * span + np.array([lean * 1.2, 0.0, 0.0]), 0.23, 0.03, "wood", rnd.random())
            x += 0.245
    for _ in range(s["planks"]):
        a = np.array([x0 + rnd.uniform(fall, w * 1.02), rnd.uniform(0.12, 0.7), rnd.uniform(z0, z1) * 0.95])
        go = np.array([rnd.uniform(-1.0, 1.0), rnd.uniform(0.0, 0.45), rnd.uniform(-1.0, 1.0)])
        wide = rnd.random() < 0.7
        m.beam(a, a + go / np.linalg.norm(go) * rnd.uniform(1.2, 4.2), 0.2 if wide else 0.16, 0.03 if wide else 0.18, "wood", rnd.random(), rnd.uniform(-0.4, 0.4))
    heap(m, rnd, (x1 - 1.6, z0 + 1.8), 1.8, 0.5, s["stones"])


def drystone(m, rnd, s):
    """A length of field wall, broken down in one place."""
    w, high = s["size_m"]
    line = ragged(rnd, 0.7, 0.14)
    gap, wide = rnd.uniform(-0.3, 0.3) * w, rnd.uniform(0.7, 1.5)

    def top(u):
        return high + line(u) - (high * 0.8) * math.exp(-(((u - w / 2.0 - gap) / wide) ** 2)) - 0.25 * high * (abs(2.0 * u / w - 1.0) > 0.93)

    wall(m, rnd, (-w / 2.0, 0.0), (w / 2.0, 0.0), s["thick_m"], top, base=-0.7, stone=(0.2, 0.5), course=(0.12, 0.2))
    heap(m, rnd, (gap, s["thick_m"] * 0.9), 0.95, 0.2, s["stones"], size=(0.12, 0.3))
    heap(m, rnd, (gap, -s["thick_m"] * 0.9), 0.8, 0.15, s["stones"] // 2, size=(0.12, 0.26))


def well(m, rnd, s):
    """A round well with two posts and a windlass."""
    r, sides = s["size_m"][0] / 2.0, 12
    ring = [(r * math.cos(math.tau * k / sides), r * math.sin(math.tau * k / sides)) for k in range(sides + 1)]
    for p, q in zip(ring, ring[1:]):
        wall(m, rnd, q, p, 0.3, lambda u: s["size_m"][1], base=-0.6, stone=(0.24, 0.42), course=(0.14, 0.2))
    m.quad([[-r, 0.02, r], [r, 0.02, r], [r, 0.02, -r], [-r, 0.02, -r]], "floor", 0.0)
    for x in (-r, r):
        m.beam([x, 0.3, 0.0], [x + 0.05, 2.15, 0.0], 0.14, 0.14, "wood", rnd.random())
    m.beam([-r - 0.25, 1.65, 0.0], [r + 0.4, 1.6, 0.0], 0.13, 0.13, "wood", rnd.random())
    for sz in (1, -1):
        for i in range(8):
            if rnd.random() < 0.8:
                x = -r - 0.2 + i * (2 * r + 0.4) / 8.0
                m.beam([x, 2.05, sz * 0.75], [x, 2.6, 0.0], 0.2, 0.03, "wood", rnd.random())


BUILDERS = {"farmhouse": farmhouse, "barn": barn, "drystone": drystone, "well": well}


def build(spec, n):
    rnd = random.Random(f"{spec['name']}:{spec['seed']}:{n}")
    m = Mesh()
    BUILDERS[spec["kind"]](m, rnd, spec)
    return m


def glb_bytes(m, scale):
    """The mesh as a binary glTF file, its positions times `scale`."""
    parts = [
        ("POSITION", "VEC3", np.asarray(m.pos, dtype="<f4") * scale),
        ("NORMAL", "VEC3", np.asarray(m.nrm, dtype="<f4")),
        ("COLOR_0", "VEC3", np.asarray(m.col, dtype="<f4")),
        ("TEXCOORD_0", "VEC2", np.asarray(m.uv, dtype="<f4")),
        ("TEXCOORD_1", "VEC2", np.asarray(m.uv2, dtype="<f4")),
    ]
    blob, views, accessors, attributes = b"", [], [], {}
    for name, kind, data in parts:
        attributes[name] = len(accessors)
        entry = {"bufferView": len(views), "componentType": 5126, "count": len(data), "type": kind}
        if name == "POSITION":
            entry.update(min=data.min(axis=0).tolist(), max=data.max(axis=0).tolist())
        accessors.append(entry)
        views.append({"buffer": 0, "byteOffset": len(blob), "byteLength": data.nbytes, "target": 34962})
        blob += data.tobytes()
    index = np.asarray(m.idx, dtype="<u4")
    index = index.reshape(-1, 3)[:, [0, 2, 1]].reshape(-1)  # glTF turns the other way
    accessors.append({"bufferView": len(views), "componentType": 5125, "count": len(index), "type": "SCALAR"})
    views.append({"buffer": 0, "byteOffset": len(blob), "byteLength": index.nbytes, "target": 34963})
    blob += index.astype("<u4").tobytes()
    head = {
        "asset": {"version": "2.0", "generator": "assetgen ruins"},
        "scene": 0,
        "scenes": [{"nodes": [0]}],
        "nodes": [{"mesh": 0, "name": "ruin"}],
        "meshes": [{"primitives": [{"attributes": attributes, "indices": len(accessors) - 1}]}],
        "accessors": accessors,
        "bufferViews": views,
        "buffers": [{"byteLength": len(blob)}],
    }
    text = json.dumps(head, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    blob += b"\0" * (-len(blob) % 4)
    total = 12 + 8 + len(text) + 8 + len(blob)
    return struct.pack("<4sII", b"glTF", 2, total) + struct.pack("<I4s", len(text), b"JSON") + text + struct.pack("<I4s", len(blob), b"BIN\0") + blob


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("--preset", required=True)
    p.add_argument("--out", required=True)
    a = p.parse_args(argv)
    with open(a.preset, encoding="utf-8") as f:
        preset = json.load(f)
    os.makedirs(a.out, exist_ok=True)
    for spec in preset["meshes"]:
        for n in range(1, spec["variants"] + 1):
            m = build(spec, n)
            if m.triangles() > spec["max_tris"]:
                raise SystemExit(f"{spec['name']}_{n}: {m.triangles()} triangles, at most {spec['max_tris']}")
            path = os.path.join(a.out, f"{preset['category']}_{spec['name']}_{n}.glb")
            with open(path, "wb") as f:
                f.write(glb_bytes(m, MODEL_M / spec["size_m"][0]))
            print(f"ruins: wrote {os.path.basename(path)}, {m.triangles()} triangles")


if __name__ == "__main__":
    main()
