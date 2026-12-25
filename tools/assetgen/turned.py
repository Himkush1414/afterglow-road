"""Turned and bent parts for items.py: plain geometry, no Blender.

lathe: a profile [[radius, y], ...] turned about the Y axis. It runs so that
the body is on its left: up the outside and, for a hollow thing, over the rim
and down the inside. A first or last radius of 0 closes it; otherwise the
end is capped.
rod: a round bar of the radii "r" (one number, or one per point) along the
points [[x, y, z], ...], with capped ends.
"""
import math


def lathe(profile, sides):
    """(vertices, faces) of a closed mesh; faces wind outward."""
    if len(profile) < 2 or sides < 3:
        raise ValueError("a turned part needs two points and three sides")
    if any(r < 0 for r, _ in profile) or any(r == 0 for r, _ in profile[1:-1]):
        raise ValueError("only the ends of a profile may lie on the axis")
    verts, rings = [], []
    for r, y in profile:
        n = 1 if r == 0 else sides
        rings.append([len(verts) + k for k in range(n)])
        for k in range(n):
            a = 2 * math.pi * k / sides
            verts.append((r * math.cos(a), y, -r * math.sin(a)))
    return verts, _skin(rings, sides)


def rod(points, radii, sides):
    """(vertices, faces) of a closed bar along `points`."""
    if len(points) < 2 or sides < 3:
        raise ValueError("a bar needs two points and three sides")
    if not isinstance(radii, (list, tuple)):
        radii = [radii] * len(points)
    if len(radii) != len(points):
        raise ValueError("one radius for all points or one for each")
    ways = [_unit(_sub(b, a)) for a, b in zip(points, points[1:])]
    side = _unit(_cross(ways[0], (0.0, 0.0, 1.0) if abs(ways[0][2]) < 0.9 else (1.0, 0.0, 0.0)))
    verts, rings = [], []
    for i, (p, r) in enumerate(zip(points, radii)):
        way = _unit(_add(ways[max(i - 1, 0)], ways[min(i, len(ways) - 1)]))
        # the last ring's side, square to the new way: the bar does not twist
        along = sum(a * b for a, b in zip(side, way))
        side = _unit(tuple(a - along * b for a, b in zip(side, way)))
        up = _cross(way, side)
        rings.append([len(verts) + k for k in range(sides)])
        for k in range(sides):
            a = 2 * math.pi * k / sides
            verts.append(tuple(c + r * (math.cos(a) * s + math.sin(a) * u) for c, s, u in zip(p, side, up)))
    return verts, _skin(rings, sides)


def _skin(rings, sides):
    faces = []
    for lo, hi in zip(rings, rings[1:]):
        for k in range(sides):
            n = (k + 1) % sides
            quad = (lo[k % len(lo)], lo[n % len(lo)], hi[n % len(hi)], hi[k % len(hi)])
            faces.append(tuple(dict.fromkeys(quad)))
    if len(rings[0]) > 1:
        faces.append(tuple(rings[0][::-1]))
    if len(rings[-1]) > 1:
        faces.append(tuple(rings[-1]))
    return faces


def _sub(a, b):
    return tuple(x - y for x, y in zip(a, b))


def _add(a, b):
    return tuple(x + y for x, y in zip(a, b))


def _cross(a, b):
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


def _unit(a):
    n = math.sqrt(sum(x * x for x in a))
    if n == 0:
        raise ValueError("two points of a bar are the same")
    return tuple(x / n for x in a)
