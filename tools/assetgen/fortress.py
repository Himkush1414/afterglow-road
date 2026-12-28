"""Castles and bridges of single stones from a preset, long abandoned: curtain
walls with battlements and breaches, round and square towers, some with what
is left of a roof, some broken off, a gate, roofless halls and arched bridges.
Made of the same faces as the ruined houses (ruins.py), for the same shader:

  python -m tools.assetgen.fortress --preset <fortress.json> --out <dir>

  {"models": [{"name", "seed", "max_tris", "parts": [{"kind": ..., ...}]}]}

For every model <name>.glb is written with all its stones and <name>_far.glb,
the same shape of a few large ones, for the distance, the shadow and the feet.
Units are metres, the ground is y = 0, foundations go below it. A part draws
its shape from its own random numbers, so both models break in the same places.
"""
import argparse
import json
import math
import os
import random

import numpy as np

from .ruins import UP, Mesh, glb_bytes, heap, ragged, wall

STONE, COURSE = (0.75, 1.5), (0.44, 0.7)
FAR_STONE, FAR_COURSE = (4.0, 7.0), (2.4, 3.6)
MERLON_M, GAP_M = 1.5, 1.05
RAIL_M, TEETH_M = 1.05, 2.15  # how high the parapet stands in a gap and on a merlon


class EvenMesh(Mesh):
    """For the distance: large stones must not show as a chequered pattern."""

    def quad(self, p, kind, shade, size=None):
        super().quad(p, kind, 0.5 + 0.06 * shade, size)


class Works:
    """What the parts build with: the mesh and the size of its stones."""

    def __init__(self, rnd, far):
        self.m, self.rnd, self.far = EvenMesh() if far else Mesh(), rnd, far
        self.stone = FAR_STONE if far else STONE
        self.course = FAR_COURSE if far else COURSE

    def wall(self, a, b, thick, top, base, **more):
        more.setdefault("lintel", "stone")
        if "finer" in more:
            k = 1.0 if self.far else more.pop("finer")
            more.pop("finer", None)
            stone, course = [v * k for v in self.stone], [v * k for v in self.course]
        else:
            stone, course = self.stone, self.course
        wall(self.m, self.rnd, a, b, thick, top, base=base, stone=stone, course=course, **more)


def merlons(length, walk, shape, gone=0.2):
    """(top(u), joints, levels) of a parapet along `length` metres."""
    count = max(int(round(length / (MERLON_M + GAP_M))), 1)
    step = length / count
    left = [0.0 if shape.random() < gone else shape.uniform(0.72, 1.0) for _ in range(count)]
    wide = MERLON_M / (MERLON_M + GAP_M)

    def top(u):
        i = int(min(max(u / step, 0.0), count - 1e-6))
        f = u / step - i
        on = abs(f - 0.5) < wide / 2.0
        return walk + (RAIL_M + (TEETH_M - RAIL_M) * left[i] if on else RAIL_M)

    joints = [((i + 0.5 + k * wide / 2.0) * step, walk + RAIL_M) for i in range(count) for k in (-1, 1)]
    return top, joints, (walk + RAIL_M,)


def arch(w, place, middle, spring, half, thick, rise=1.25, deep=0.85, out=0.0):
    """A ring of wedge stones over an opening, round its head and through the
    wall: a pointed arch for rise > 1. Returns hole(u, y) for the wall."""
    # two arcs about points on the springing line; radius so that they meet in the middle
    r = half * (rise * rise + 1.0) / 2.0
    crown = math.atan2(math.sqrt(max(r * r - (r - half) ** 2, 1e-9)), r - half)

    def inside(u, y, more=0.0):
        du = abs(u - middle)
        if y < spring:
            return du < half
        return math.hypot(du + (r - half), y - spring) < r + more

    if not w.far:
        n = max(int(crown * (r + deep / 2.0) / 0.5), 3)
        for side in (-1, 1):
            for i in range(n):
                t0, t1 = crown * i / n, crown * (i + 1) / n
                ring = []
                for t, q in ((t0, r), (t0, r + deep), (t1, r + deep), (t1, r)):
                    u = max(q * math.cos(t) - (r - half), 0.0)  # both sides end at the middle
                    ring.append((middle + side * u, spring + q * math.sin(t)))
                shade = w.rnd.random()
                front, back = ([place(u, y, s * (thick / 2.0 + 0.05) + out) for u, y in ring] for s in (1, -1))
                if side < 0:
                    front, back = front[::-1], back[::-1]
                w.m.quad(front, "stone", shade)
                w.m.quad(back[::-1], "stone", shade)
                for k in range(4):  # the under side of the ring, and its other rims
                    j = (k + 1) % 4
                    w.m.quad([front[j], front[k], back[k], back[j]], "stone", shade)
    return lambda u, y: inside(u, y, 0.4 * deep)


def straight(a, b):
    a, b = np.array([a[0], 0.0, a[1]], dtype=float), np.array([b[0], 0.0, b[1]], dtype=float)
    length = float(np.linalg.norm(b - a))
    along = (b - a) / length
    out = np.cross(along, UP)
    return length, lambda u, y, off: a + along * u + UP * y + out * off


def round_about(centre, r, batter=0.0, high=1.0):
    """A round wall: u metres on its middle line, anticlockwise from above."""
    x, z = centre

    def place(u, y, off):
        q = r + off + batter * max(1.0 - max(y, 0.0) / high, 0.0) ** 2
        t = -u / r
        return np.array([x + q * math.cos(t), y, z + q * math.sin(t)])

    return 2.0 * math.pi * r, place


def curtain(w, shape, s):
    """from, to, high_m (the walk), thick_m, breaches [[where 0..1, wide, left]]"""
    length, place = straight(s["from"], s["to"])
    high, thick, base = s["high_m"], s["thick_m"], s.get("base_m", -5.0)
    line = ragged(shape, 2.2, 0.8)

    def lowered(u):
        k = 0.0
        for at, wide, left in s.get("breaches", []):
            k = max(k, (1.0 - left) * math.exp(-((abs(u - at * length) / (wide / 2.0)) ** 4)))
        return k

    def top(u):
        k = lowered(u)
        return high * (1.0 - k) + (line(max(u, 0.0)) if k > 0.04 else 0.0)

    w.wall(s["from"], s["to"], thick, top, base)
    teeth, joints, levels = merlons(length, high, shape, s.get("gone", 0.2))
    rail = 0.55
    for side, crest in ((1, True), (-1, False)):
        off = side * (thick / 2.0 - rail / 2.0 + (0.12 if crest else 0.0))
        w.wall(
            (0.0, 0.0),
            (length, 0.0),
            rail,
            lambda u, crest=crest: -99.0 if lowered(u) > 0.02 else teeth(u) if crest else high + 0.5,
            high + (0.0 if w.far else -0.6 if crest else 0.0),
            place=lambda u, y, o, off=off: place(u, y, off + o),
            joints=joints if crest else (),
            levels=levels if crest else (),
            finer=0.75,
        )
    if not w.far:
        for i in range(int(length / 2.4)):  # small corbels under the parapet
            u = (i + 0.5) * 2.4
            if lowered(u) < 0.02:
                p = place(u, high - 0.85, thick / 2.0 + 0.1)
                along, out = place(u + 1.0, 0.0, 0.0) - place(u, 0.0, 0.0), place(u, 0.0, 1.0) - place(u, 0.0, 0.0)
                w.m.box(p, along * 0.22, out * 0.2, UP * 0.25, "stone", w.rnd.random())
        for at, wide, left in s.get("breaches", []):
            for side in (1, -1):
                p = place(at * length, 0.0, side * (thick / 2.0 + 1.4))
                heap(w.m, w.rnd, (p[0], p[2]), wide * 0.55, 1.9 * (1.0 - left), int(26 * wide * (1.0 - left)), size=(0.35, 1.25))


def tower(w, shape, s):
    """at, r_m, high_m, square, roof_m, broken_m, door_deg, thick_m; for a
    square one bands_m, the heights of ledges round it, and windows
    [[side 0..3, height, half its width], ...]"""
    r, high, thick, base = s["r_m"], s["high_m"], s.get("thick_m", 1.3), s.get("base_m", -5.0)
    x, z = s["at"]
    broken, a0 = s.get("broken_m", 0.0), shape.uniform(0.0, math.tau)
    line = ragged(shape, 1.6, 1.0)
    turn = math.radians(s.get("yaw_deg", 0.0))
    slits = [] if w.far else [y for y in np.arange(4.5, high - 5.0, 6.5)]

    def side_top(ang, u):
        if not broken:
            return high
        k = 0.5 + 0.5 * math.cos(ang - a0)
        return high - broken * k**1.4 + line(u) * (0.5 + k)

    if s.get("square"):
        corners = [(x + q * math.cos(turn) - p * math.sin(turn), z + q * math.sin(turn) + p * math.cos(turn)) for q, p in ((-r, r), (r, r), (r, -r), (-r, -r))]
        faces = [(corners[i], corners[(i + 1) % 4]) for i in range(4)]
    else:
        faces = [None]
    for f, face in enumerate(faces):
        if face:
            length, place = straight(*face)
        else:
            length, place = round_about((x, z), r, 0.9, high)

        def angle(u, place=place):
            p = place(u, 0.0, 0.0)
            return math.atan2(p[2] - z, p[0] - x)

        def top(u, f=f, angle=angle):
            return side_top(angle(u), abs(u) + 17.0 * f)

        openings = []
        for i, y in enumerate(slits):
            for u in [length / 2.0] if face else [length * (k + 0.37 * (i % 2) + 0.12) / 3.0 for k in range(3)]:
                openings.append((u - 0.2, u + 0.2, y, y + 1.7))
        door = s.get("door_deg")
        if door is not None:
            best = min(np.arange(1.2, length - 1.2, 0.2), key=lambda u: abs(math.remainder(angle(u) - math.radians(door), math.tau)))
            if abs(math.remainder(angle(best) - math.radians(door), math.tau)) < 0.6:
                openings.append((best - 0.65, best + 0.65, -0.3, 2.2))
        holes, joints = [], []
        for side, y, half in s.get("windows", []) if not w.far and face else []:
            if side == f:
                holes.append((y, arch(w, place, length / 2.0, y + 2.2 * half, half, thick, 1.5, 0.5)))
                joints += [(length / 2.0 + k * half, y) for k in (-1, 1)]
        if holes:
            openings = [o for o in openings if not any(o[2] < y + 6.0 and o[3] > y - 1.0 for y, _ in holes)]
        w.wall(
            (0.0, 0.0),
            (length, 0.0),
            thick,
            top,
            base,
            place=place,
            openings=openings,
            reach=(thick / 2.0) * (1 if f % 2 else -1) if face else 0.0,
            hole=(lambda u, y, holes=tuple(holes): any(y > low and h(u, y) for low, h in holes)) if holes else None,
            levels=tuple(y for y, _ in holes),
        )
        for y in s.get("bands_m", []) if face else []:
            band = lambda u, h, o, place=place: place(u, h, thick / 2.0 + 0.1 + o)  # noqa: E731
            w.wall((0.0, 0.0), (length, 0.0), 0.5, lambda u, y=y, top=top: y + 0.4 if top(u) > y + 1.5 else -99.0, y, place=band, reach=thick / 2.0 + 0.3)
        # the head: corbels and a wider parapet
        teeth, joints, levels = merlons(length, high, shape, s.get("gone", 0.25))
        if not s.get("roof_m"):
            over = 0.45
            crest = (lambda u, y, o, place=place: place(u, y, thick / 2.0 + over - 0.3 + o)) if face else round_about((x, z), r + thick / 2.0 + over - 0.3)[1]
            scale = 1.0 if face else (r + thick / 2.0 + over - 0.3) / r

            def ring(u, y, o, crest=crest, scale=scale):
                return crest(u * scale, y, o)

            w.wall(
                (0.0, 0.0),
                (length, 0.0),
                0.55,
                lambda u, top=top, teeth=teeth: teeth(u) if not broken or top(u) > high - 0.8 else -99.0,
                high - (0.0 if w.far else 0.9),
                place=ring,
                joints=joints,
                levels=levels,
                reach=over + thick / 2.0 if face else 0.0,
                finer=0.75,
            )
            if not w.far:
                n = max(int(length / 1.5), 6)
                for i in range(n):
                    u = (i + 0.5) * length / n
                    if broken and top(u) < high - 0.8:
                        continue
                    p, out = place(u, high - 1.15, thick / 2.0 + 0.2), place(u, 0.0, 1.0) - place(u, 0.0, 0.0)
                    along = np.cross(UP, out)
                    w.m.box(p, along * 0.2, out * 0.32, UP * 0.28, "stone", w.rnd.random())
    # a floor closes it above, or what is left of floors shows in a broken one
    n = 16 if not s.get("square") else 4
    for y in [high - 0.15] if not broken else np.arange(5.5, high - broken, 6.5):
        for i in range(n):
            t0, t1 = (math.tau * (i + k) / n + (turn + math.pi / 4.0 if s.get("square") else 0.0) for k in (0, 1))
            q = (r - thick / 2.0 + 0.1) * (math.sqrt(2.0) if s.get("square") else 1.0)
            mid, p0, p1 = (np.array(v) for v in ([x, y, z], [x + q * math.cos(t0), y, z + q * math.sin(t0)], [x + q * math.cos(t1), y, z + q * math.sin(t1)]))
            shade = w.rnd.random()
            w.m.quad([p1, p0, mid, mid + (p1 - mid) * 0.01], "floor", shade)
            w.m.quad([p0, p1, mid + (p1 - mid) * 0.01, mid], "floor", shade)
    if s.get("roof_m"):
        spire(w, shape, (x, z), r + thick / 2.0 + 0.55, high - 0.5, s["roof_m"], s.get("holes", 0.12))
    if broken and not w.far:
        heap(w.m, w.rnd, (x + math.cos(a0) * (r + 2.4), z + math.sin(a0) * (r + 2.4)), r * 0.95, 2.2, 150, size=(0.4, 1.5))


def spire(w, shape, centre, r, y, rise, holes):
    """A steep round roof of slates with holes and the rafters in them; it
    leans a little."""
    x, z = centre
    lean = (shape.uniform(-0.05, 0.05) * r, shape.uniform(-0.05, 0.05) * r)
    spots = [(shape.uniform(0.0, math.tau), shape.uniform(0.05, 0.7), shape.uniform(0.5, 1.0)) for _ in range(int(round(holes * 40)))]
    rows, turns = (6, 14) if w.far else (max(int(rise / 0.62), 6), 0)

    def at(t, k, out=0.0):
        q = r * (1.0 - k) * (1.0 + 0.12 * (1.0 - k) ** 6) + out  # flared at the eaves
        return np.array([x + lean[0] * k + q * math.cos(t), y + rise * k, z + lean[1] * k + q * math.sin(t)])

    def gone(t, k):
        return any(math.hypot(math.remainder(t - a, math.tau) * r * (1.0 - b), (k - b) * rise) < size * r * 0.3 for a, b, size in spots)

    for j in range(rows):
        k0, k1 = j / rows, min((j + (1.0 if w.far else 1.25)) / rows, 1.0)
        n = turns or max(int(math.tau * r * (1.0 - k0) / 0.5), 6)
        for i in range(n):
            t0, t1 = (math.tau * (i + f + 0.5 * (j % 2)) / n for f in (0.0, 1.0))
            if gone((t0 + t1) / 2.0, k0) or (not w.far and w.rnd.random() < 0.03):
                continue
            lift = 0.0 if w.far else 0.05
            p = [at(t1, k0, lift), at(t0, k0, lift), at(t0, k1), at(t1, k1)]
            shade = w.rnd.random()
            w.m.quad(p, "slate", shade)
            w.m.quad([q - UP * 0.05 for q in p[::-1]], "slate", shade)
    if not w.far:
        for i in range(12):
            t = math.tau * i / 12
            w.m.beam(at(t, 0.0, -0.25), at(t, 0.94, -0.12), 0.16, 0.2, "wood", w.rnd.random())
        w.m.beam(at(0.0, 0.93), [x + lean[0], y + rise * 1.09, z + lean[1]], 0.1, 0.1, "metal", 0.5)


def gate(w, shape, s):
    """A wall with a wide pointed gate: from, to, high_m, thick_m, half_m, spring_m"""
    length, place = straight(s["from"], s["to"])
    high, thick = s["high_m"], s["thick_m"]
    half, spring = s["half_m"], s["spring_m"]
    openings, hole = [], None
    if w.far:
        openings = [(length / 2.0 - half, length / 2.0 + half, -0.4, spring + 0.8 * half)]
    else:
        hole = arch(w, place, length / 2.0, spring, half, thick, 1.2, 1.0)
        openings = [(length / 2.0 + k - 0.2, length / 2.0 + k + 0.2, spring + half + 2.6, spring + half + 4.3) for k in (-2.4, 2.4)]
    joints = [(length / 2.0 + k * half, -9.0) for k in (-1, 1)]
    w.wall(s["from"], s["to"], thick, lambda u: high, s.get("base_m", -0.6), openings=openings, hole=hole, joints=joints)
    if not w.far:  # the ground of the passage, and rings where the leaves hung
        for i in range(int(2 * half)):
            for j in range(int(thick + 3.0)):
                p = [place(length / 2.0 - half + i + du, 0.04 + shape.uniform(-0.02, 0.02), -thick / 2.0 - 1.5 + j + dv) for du, dv in ((0, 0.97), (0.97, 0.97), (0.97, 0), (0, 0))]
                w.m.quad(p, "floor", w.rnd.random())
    teeth, joints, levels = merlons(length, high, shape, s.get("gone", 0.2))
    for side in (1, -1):
        w.wall((0.0, 0.0), (length, 0.0), 0.55, teeth, high, place=lambda u, y, o, side=side: place(u, y, side * (thick / 2.0 - 0.2) + o), joints=joints, levels=levels, finer=0.75)


def hall(w, shape, s):
    """A great hall without its roof: at, size_m, yaw_deg, eave_m, ridge_m,
    windows, thick_m, broken_m (how far one end has come down)"""
    (x, z), (long, deep), thick = s["at"], s["size_m"], s.get("thick_m", 1.3)
    turn, eave, ridge = math.radians(s.get("yaw_deg", 0.0)), s["eave_m"], s["ridge_m"]
    base, drop = s.get("base_m", -4.0), s.get("broken_m", 0.0)

    def spot(q, p):
        return x + q * math.cos(turn) - p * math.sin(turn), z + q * math.sin(turn) + p * math.cos(turn)

    line = ragged(shape, 1.8, 0.9)
    count = s["windows"]
    for f, (p, q) in enumerate((((-1, 1), (1, 1)), ((1, -1), (-1, -1)))):
        a, b = spot(p[0] * long / 2.0, p[1] * deep / 2.0), spot(q[0] * long / 2.0, q[1] * deep / 2.0)
        length, place = straight(a, b)
        holes, joints = [], []
        for i in range(count):
            u = (i + 0.5) * length / count
            if w.far:
                continue
            rise = arch(w, place, u, 3.6 + 0.42 * (eave - 3.6), 0.95, thick, 1.5, 0.45)
            holes.append(lambda v, y, rise=rise: y > 3.2 and rise(v, y))
            joints += [(u - 0.95, 3.2), (u + 0.95, 3.2)]
            for off in (-0.95 - 0.9,):  # a buttress beside each window
                foot = u + off
                w.wall((0.0, 0.0), (1.6, 0.0), 0.9, lambda v: (eave - 1.2) * (1.0 - 0.32 * max(v, 0.0) / 1.6), base, place=lambda v, y, o, foot=foot: place(foot + o, y, thick / 2.0 + v))

        def top(u, f=f, length=length):
            far = (u if f == 0 else length - u) / length  # 1 at the end that came down
            k = min(max((far - 0.6) / 0.4, 0.0), 1.0)
            return eave - drop * k**1.5 + line(max(u, 0.0) + 40.0 * f) * (0.35 + 1.6 * k)

        w.wall(a, b, thick, top, base, reach=thick / 2.0, hole=(lambda u, y: any(h(u, y) for h in holes)) if holes else None, joints=joints, levels=(3.2,) if holes else ())
    for f, (p, q) in enumerate((((-1, -1), (-1, 1)), ((1, 1), (1, -1)))):
        a, b = spot(p[0] * long / 2.0, p[1] * deep / 2.0), spot(q[0] * long / 2.0, q[1] * deep / 2.0)
        length, place = straight(a, b)
        hole = None
        if not w.far and f == 0:
            hole = arch(w, place, length / 2.0, eave * 0.62, 1.9, thick, 1.5, 0.6)
            own = hole
            hole = lambda u, y: y > 5.2 and own(u, y)  # noqa: E731
        door = [(length / 2.0 - 1.1, length / 2.0 + 1.1, -0.4, 3.4)]

        def end(u, f=f, length=length):
            full = eave + (ridge - eave) * (1.0 - abs(2.0 * u / length - 1.0))
            return full + 0.35 * line(u + 90.0) if f == 0 else min(full, eave - drop + 1.6 * line(1.7 * max(u, 0.0) + 130.0) + 3.0 * abs(2.0 * u / length - 1.0))

        w.wall(a, b, thick, end, base, reach=-thick / 2.0, hole=hole, openings=door, levels=(5.2,) if hole else ())
    if w.far:
        return
    for i in range(int(long)):  # floor stones, the gaps grown over
        for j in range(int(deep)):
            if shape.random() < 0.34:
                continue
            c = [spot(-long / 2.0 + i + dq, -deep / 2.0 + j + dp) for dq, dp in ((0, 0.96), (0.96, 0.96), (0.96, 0), (0, 0))]
            y = 0.05 + w.rnd.uniform(-0.03, 0.03)
            w.m.quad([[p[0], y, p[1]] for p in c], "floor", w.rnd.random())
    if drop:
        for k in (0.18, 0.36):
            heap(w.m, w.rnd, spot(long * (0.52 - k * 0.6), deep * (k - 0.27)), deep * 0.3, 1.8, 150, size=(0.35, 1.3))


def bridge(w, shape, s):
    """An arched bridge along x: length_m, wide_m, deck_m (its height at the
    ends), hump_m, arches, half_m and spring_m (one number or one per arch),
    broken (number of an arch that has lost a part of its width)"""
    length, wide = s["length_m"], s["wide_m"]
    count, deep = s["arches"], 0.7
    halves, springs = (v if isinstance(v, list) else [v] * count for v in (s["half_m"], s["spring_m"]))
    broken, base = s.get("broken", -1), s.get("base_m", -2.0)
    middle = [length * (i + 1) / (count + 1) for i in range(count)]
    deck = lambda u: s["deck_m"] + s["hump_m"] * math.sin(math.pi * min(max(u / length, 0.0), 1.0)) ** 1.5  # noqa: E731
    keep = 0.52  # share of the width that is left over the broken arch
    line = ragged(shape, 0.8, 0.5)

    def fallen(u, v):  # v from 0 to 1 over the width
        if broken < 0:
            return False
        d = abs(u - middle[broken])
        half = halves[broken]
        return d < half + 0.9 and v > keep + 0.12 * line(u + 5.0) + max(d - half, 0.0) * 0.3

    for side in (1, -1):
        def place(u, y, o, side=side):
            return np.array([(u - length / 2.0) * side, y, side * (wide / 2.0 - 0.3 + o)])

        def along(u, side=side):
            return u if side > 0 else length - u

        rings = []
        for i, mid in enumerate(middle):
            lost = i == broken and side > 0
            u, half, spring = mid if side > 0 else length - mid, halves[i], springs[i]
            if w.far:
                rings.append(lambda v, y, u=u, lost=lost, half=half, spring=spring: abs(v - u) < half and (lost or y < spring + 0.75 * half))
            else:
                own = arch(w, place, u, spring, half, wide - 0.6, 1.05, deep, out=-(wide / 2.0 - 0.3)) if side > 0 and i != broken else arch(w, lambda a, y, o, place=place: place(a, y, o), u, spring, half, (wide - 0.6) * keep, 1.05, deep, out=-(wide - 0.6) * keep / 2.0) if side < 0 and i == broken else arch(Works(w.rnd, True), place, u, spring, half, 1.0, 1.05, deep)
                rings.append(lambda v, y, own=own, u=u, lost=lost, half=half, spring=spring: own(v, y) or (lost and abs(v - u) < half + 0.5 and y > spring))

        def top(u, side=side, along=along):
            q = along(u)
            rail = 0.85 + 0.3 * line(q * 0.7 + 30.0 * side)
            return deck(q) + (rail if shape_keeps(q, side) else -0.1)

        gone = [shape.uniform(0.05, 0.95) * length for _ in range(3)]

        def shape_keeps(q, side, gone=gone):
            return not any(abs(q - g) < 1.3 for g in gone) and not (side > 0 and fallen(q, 1.0))

        w.wall((0.0, 0.0), (length, 0.0), 0.6, top, base, place=place, hole=lambda u, y, rings=rings: any(r(u, y) for r in rings), finer=0.7)
    step = 3.0 if w.far else 0.8
    n, k = int(length / step), 2 if w.far else int(wide / 0.7)
    for i in range(n):
        for j in range(k):
            u0, u1, v0, v1 = i * length / n, (i + 1) * length / n, j / k, (j + 1) / k
            if fallen((u0 + u1) / 2.0, (v0 + v1) / 2.0):
                continue
            y = 0.0 if w.far else w.rnd.uniform(-0.03, 0.03)
            p = [[u - length / 2.0, deck(u) + y, (v - 0.5) * (wide - 0.5)] for u, v in ((u0, v1), (u1, v1), (u1, v0), (u0, v0))]
            shade = w.rnd.random()
            w.m.quad(p, "floor", shade)
            w.m.quad([[a, b - 0.45, c] for a, b, c in p[::-1]], "stone", shade)
            w.m.quad([[a, b - 0.45, c] for a, b, c in (p[0], p[1])] + [p[1], p[0]], "stone", shade)
    if not w.far:
        for i in range(count + 1):  # cutwaters at the feet of the piers
            u = (([0.0] + middle)[i] + (middle + [length])[i]) / 2.0
            if 0 < i < count:
                spring = min(springs)
                for side in (1, -1):
                    p = [u - length / 2.0, spring / 2.0 + base / 2.0, side * (wide / 2.0 + 0.15)]
                    d = math.sqrt(0.5) * 0.8
                    w.m.box(p, np.array([d, 0.0, d]), np.array([d, 0.0, -d]), UP * (spring - base) / 2.0, "stone", w.rnd.random())
        if broken >= 0:
            heap(w.m, w.rnd, (middle[broken] - length / 2.0, wide * 0.42), 2.6, 0.9, 70, size=(0.4, 1.3))


def stones(w, shape, s):
    """Loose stones: at, r_m, high_m, count, size_m"""
    if not w.far:
        heap(w.m, w.rnd, s["at"], s["r_m"], s["high_m"], s["count"], size=tuple(s["size_m"]))


PARTS = {"curtain": curtain, "tower": tower, "gate": gate, "hall": hall, "bridge": bridge, "stones": stones}


def build(spec, far=False):
    w = Works(random.Random(f"{spec['name']}:{spec['seed']}:{far}"), far)
    for i, part in enumerate(spec["parts"]):
        PARTS[part["kind"]](w, random.Random(f"{spec['name']}:{spec['seed']}:{i}"), part)
    return w.m


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("--preset", required=True)
    p.add_argument("--out", required=True)
    a = p.parse_args(argv)
    with open(a.preset, encoding="utf-8") as f:
        preset = json.load(f)
    os.makedirs(a.out, exist_ok=True)
    for spec in preset["models"]:
        for far in (False, True):
            m = build(spec, far)
            if m.triangles() > spec["max_tris"]:
                raise SystemExit(f"{spec['name']}: {m.triangles()} triangles, at most {spec['max_tris']}")
            name = spec["name"] + ("_far" if far else "") + ".glb"
            with open(os.path.join(a.out, name), "wb") as f:
                f.write(glb_bytes(m, 1.0))
            print(f"fortress: wrote {name}, {m.triangles()} triangles")


if __name__ == "__main__":
    main()
