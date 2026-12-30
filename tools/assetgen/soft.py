"""Soft and broken bodies for items.py, as (points, polygons) in the game frame
(Y-up, metres). Pure Python, so it can be tested without Blender.

slab(outline, thick, rim)  a flat thing lying down with a rounded rim: folded
    cloth, a glove, a leaf, a fish. `outline`: [x, z] corners in order, or
    [x, z, rim] where the rim must be narrower (a finger); it may have bays.
lump(size, seed, rough, cuts)  a stone or a lump of clay: an ellipsoid of
    `size` diameters, uneven by the share `rough`, with `cuts` flat breaks.
"""
import math
import random

# height and way inwards of the rings of a slab, as shares of half its
# thickness and of its rim, from the edge up
RINGS = ((0.0, 0.0), (0.55, 0.1), (0.88, 0.42), (1.0, 1.0))


def slab(outline, thick, rim):
    corners = [(p[0], p[1], p[2] if len(p) > 2 else rim) for p in outline]
    area = sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(corners, corners[1:] + corners[:1]))
    if area > 0:  # always the same way round, seen from above
        corners.reverse()
    n = len(corners)
    inward = []
    for i in range(n):
        a, p, b = corners[i - 1], corners[i], corners[(i + 1) % n]
        u, v = _unit(p[0] - a[0], p[1] - a[1]), _unit(b[0] - p[0], b[1] - p[1])
        nx, nz = u[1] + v[1], -(u[0] + v[0])
        size = math.hypot(nx, nz) or 1.0
        # both edges move in by the rim, sharp corners by no more than twice that
        reach = 1.0 / max(0.5, math.sqrt(max(0.0, (1.0 + u[0] * v[0] + u[1] * v[1]) / 2.0)))
        inward.append((nx / size * reach, nz / size * reach))
    levels = [(-h, w) for h, w in RINGS[:0:-1]] + list(RINGS)
    points = []
    for height, way in levels:
        for (x, z, r), (ix, iz) in zip(corners, inward):
            points.append((x + ix * r * way, height * thick / 2.0, z + iz * r * way))
    faces = [list(range(n))[::-1]]
    for ring in range(len(levels) - 1):
        lo, hi = ring * n, (ring + 1) * n
        for i in range(n):
            j = (i + 1) % n
            faces.append([lo + i, lo + j, hi + j, hi + i])
    faces.append([(len(levels) - 1) * n + i for i in range(n)])
    return points, faces


def lump(size, seed, rough=0.12, cuts=5):
    rng = random.Random(seed)
    waves = [([rng.uniform(-3.2, 3.2) for _ in range(3)], rng.uniform(0, 2 * math.pi)) for _ in range(6)]
    planes = [(_sphere_point(rng), rng.uniform(0.68, 0.88)) for _ in range(cuts)]
    points, faces = _ball()
    out = []
    for p in points:
        r = 1.0 + rough * sum(math.cos(sum(a * b for a, b in zip(k, p)) + at) for k, at in waves) / 2.4
        q = [c * r for c in p]
        for normal, far in planes:
            over = sum(a * b for a, b in zip(q, normal)) - far
            if over > 0:
                q = [a - over * b for a, b in zip(q, normal)]
        out.append(tuple(c * s / 2.0 for c, s in zip(q, size)))
    return out, faces


def _unit(x, z):
    size = math.hypot(x, z) or 1.0
    return x / size, z / size


def _sphere_point(rng):
    y, a = rng.uniform(-1, 1), rng.uniform(0, 2 * math.pi)
    r = math.sqrt(1 - y * y)
    return r * math.cos(a), y, r * math.sin(a)


def _ball(times=2):
    """A ball of radius 1 from an icosahedron split `times` times."""
    g = (1 + 5 ** 0.5) / 2
    points = [_on_ball(p) for p in (
        (-1, g, 0), (1, g, 0), (-1, -g, 0), (1, -g, 0), (0, -1, g), (0, 1, g),
        (0, -1, -g), (0, 1, -g), (g, 0, -1), (g, 0, 1), (-g, 0, -1), (-g, 0, 1))]
    faces = [[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4], [11, 10, 2],
             [10, 7, 6], [7, 1, 8], [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9], [4, 9, 5],
             [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1]]
    for _ in range(times):
        middle, split = {}, []
        for f in faces:
            m = []
            for a, b in zip(f, f[1:] + f[:1]):
                key = (min(a, b), max(a, b))
                if key not in middle:
                    middle[key] = len(points)
                    points.append(_on_ball([(x + y) / 2 for x, y in zip(points[a], points[b])]))
                m.append(middle[key])
            split += [[f[0], m[0], m[2]], [f[1], m[1], m[0]], [f[2], m[2], m[1]], m]
        faces = split
    return points, faces


def _on_ball(p):
    size = math.sqrt(sum(c * c for c in p))
    return tuple(c / size for c in p)
