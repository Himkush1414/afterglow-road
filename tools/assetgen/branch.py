"""A piece of real wood for items.py: a crooked, tapered stem with bark
ridges, cut ends and side twigs. Plain geometry, no Blender.

A part {"shape": "branch"} has "r" and "r2" (radius at the bottom and the
top), "len" (along +Y, centred), "sides", "rings" (segments along it), "bend_m"
(how far it wanders from its straight line), "ridge" (0..1: how rough its
surface is), "seed", and "twigs": [[at, turn_deg, lean_deg, len, r], ...]: a
side twig from the share `at` of the length, turned about the stem, leaning
from the stem's direction, thinner toward its tip. "shade" (0..1) is how much
the bark's brightness varies.
"""
import math
import random


def branch(part):
    """(vertices, faces, tones): faces wind outward; a face's tone is its
    brightness factor, or None on a cut end."""
    rng = random.Random(part.get("seed", 0))
    verts, faces, tones = [], [], []
    length, rings, sides = part["len"], part["rings"], part["sides"]
    if rings < 1 or sides < 3:
        raise ValueError("a branch needs a ring and three sides")
    path = _path(rng, length, rings, part.get("bend_m", 0.0))
    radii = [_mix(part["r"], part["r2"], i / rings) for i in range(rings + 1)]
    _tube(rng, part, path, radii, sides, (verts, faces, tones), tip=False)
    for at, turn, lean, long, r in part.get("twigs", ()):
        i = min(int(at * rings), rings - 1)
        root = _lerp(path[i], path[i + 1], at * rings - i)
        a, b = math.radians(turn), math.radians(lean)
        way = (math.sin(b) * math.cos(a), math.cos(b), math.sin(b) * math.sin(a))
        crook = [(rng.uniform(-0.12, 0.12) * long, 0.0, rng.uniform(-0.12, 0.12) * long) for _ in range(2)]
        line = [root] + [_add(_add(root, way, long * k / 2), crook[k - 1], k / 2) for k in (1, 2)]
        _tube(rng, part, line, [r, r * 0.75, r * 0.3], max(3, sides - 3), (verts, faces, tones), tip=True)
    return verts, faces, tones


def _path(rng, length, rings, bend):
    """Points from bottom to top: a slow double curve plus small kinks; both
    ends stay on the axis."""
    a, b, p, q = (rng.uniform(0, 2 * math.pi) for _ in range(4))
    out = []
    for i in range(rings + 1):
        t = i / rings
        hold = math.sin(math.pi * t)
        kink = 0.25 * bend * hold
        x = bend * hold * math.sin(math.pi * 1.5 * t + p) * math.cos(a) + rng.uniform(-kink, kink)
        z = 0.6 * bend * hold * math.sin(math.pi * 2.5 * t + q) * math.cos(b) + rng.uniform(-kink, kink)
        out.append((x, length * (t - 0.5), z))
    return out


def _tube(rng, part, path, radii, sides, out, tip):
    """Rings of `sides` around `path`; each side keeps its own height all the
    way (a ridge), each ring swells a little (knots)."""
    verts, faces, tones = out
    rough, shade = part.get("ridge", 0.0), part.get("shade", 0.0)
    ridges = [1 + rough * rng.uniform(-1, 1) for _ in range(sides)]
    base = len(verts)
    for i, (at, r) in enumerate(zip(path, radii)):
        u, w = _across(_sub(path[min(i + 1, len(path) - 1)], path[max(i - 1, 0)]))
        swell = 1 + 0.5 * rough * rng.uniform(-1, 1)
        for k in range(sides):
            a = 2 * math.pi * k / sides
            d = r * ridges[k] * swell * (1 + 0.3 * rough * rng.uniform(-1, 1))
            verts.append(_add(_add(at, u, d * math.cos(a)), w, d * math.sin(a)))
    for i in range(len(path) - 1):
        for k in range(sides):
            k2 = (k + 1) % sides
            lo, hi = base + i * sides, base + (i + 1) * sides
            faces.append((lo + k, hi + k, hi + k2, lo + k2))
            groove = (ridges[k] + ridges[k2]) / 2 - 1
            tones.append(1 + shade * (rng.uniform(-0.6, 0.6) + (groove / rough if rough else 0) * 0.6))
    last = base + (len(path) - 1) * sides
    faces.append(tuple(range(base, base + sides)))
    faces.append(tuple(range(last + sides - 1, last - 1, -1)))
    tones += [1 - 0.3 * shade, 1.0] if tip else [None, None]


def _across(way):
    """Two directions at right angles to `way` (u × w points along -way)."""
    n = math.sqrt(sum(c * c for c in way)) or 1.0
    y = tuple(c / n for c in way)
    x = (1.0, 0.0, 0.0) if abs(y[0]) < 0.9 else (0.0, 0.0, 1.0)
    d = sum(a * b for a, b in zip(x, y))
    u = tuple(a - d * b for a, b in zip(x, y))
    n = math.sqrt(sum(c * c for c in u))
    u = tuple(c / n for c in u)
    w = (u[1] * y[2] - u[2] * y[1], u[2] * y[0] - u[0] * y[2], u[0] * y[1] - u[1] * y[0])
    return u, w


def _mix(a, b, t):
    return a + (b - a) * t


def _lerp(a, b, t):
    return tuple(_mix(p, q, t) for p, q in zip(a, b))


def _add(a, b, k=1.0):
    return tuple(p + q * k for p, q in zip(a, b))


def _sub(a, b):
    return tuple(p - q for p, q in zip(a, b))
