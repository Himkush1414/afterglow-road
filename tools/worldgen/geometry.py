"""Centre lines and distance fields on a sample grid (map coordinates)."""
import math

import numpy as np

from . import lakeshape


def catmull_rom(points, step=8.0):
    """Uniform Catmull-Rom spline through the points (end points doubled),
    resampled about every `step` metres. Returns an (n, 2) array that starts
    and ends on the first and last point and passes through every point."""
    p = [tuple(map(float, q)) for q in points]
    if len(p) < 2:
        return np.array(p, dtype=np.float64).reshape(-1, 2)
    ext = [p[0]] + p + [p[-1]]
    out = []
    for i in range(1, len(ext) - 2):
        p0, p1, p2, p3 = (np.array(ext[k]) for k in (i - 1, i, i + 1, i + 2))
        n = max(2, int(math.dist(p1, p2) / step))
        t = (np.arange(n, dtype=np.float64) / n)[:, None]
        out.append(
            0.5
            * (
                2 * p1
                + (-p0 + p2) * t
                + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t
                + (-p0 + 3 * p1 - 3 * p2 + p3) * t**3
            )
        )
    out.append(np.array([p[-1]]))
    return np.vstack(out)


def _axes(grid):
    xs = grid.x0 + np.arange(grid.nx, dtype=np.float64) * grid.sample_m
    zs = grid.z0 + np.arange(grid.nz, dtype=np.float64) * grid.sample_m
    return xs, zs


def polyline_distance(grid, poly, max_d):
    """Distance from every grid sample to the polyline, capped at max_d.
    Only samples within max_d of a segment's box are visited."""
    xs, zs = _axes(grid)
    out = np.full((grid.nz, grid.nx), float(max_d))
    poly = np.asarray(poly, dtype=np.float64)
    for (ax, az), (bx, bz) in zip(poly[:-1], poly[1:]):
        i0 = np.searchsorted(xs, min(ax, bx) - max_d)
        i1 = np.searchsorted(xs, max(ax, bx) + max_d, side="right")
        j0 = np.searchsorted(zs, min(az, bz) - max_d)
        j1 = np.searchsorted(zs, max(az, bz) + max_d, side="right")
        if i0 >= i1 or j0 >= j1:
            continue
        px, pz = xs[None, i0:i1], zs[j0:j1, None]
        dx, dz = bx - ax, bz - az
        ll = dx * dx + dz * dz
        t = np.clip(((px - ax) * dx + (pz - az) * dz) / ll, 0.0, 1.0) if ll > 0 else 0.0
        d = np.hypot(px - (ax + t * dx), pz - (az + t * dz))
        np.minimum(out[j0:j1, i0:i1], d, out=out[j0:j1, i0:i1])
    return out


def points_polyline_distance(x, z, poly):
    """Distance from any points to a short polyline, without a cap."""
    out = np.full(np.shape(x), np.inf)
    for (ax, az), (bx, bz) in zip(poly[:-1], poly[1:]):
        dx, dz = bx - ax, bz - az
        t = np.clip(((x - ax) * dx + (z - az) * dz) / (dx * dx + dz * dz), 0.0, 1.0)
        out = np.minimum(out, np.hypot(x - (ax + t * dx), z - (az + t * dz)))
    return out


def polyline_nearest(grid, poly, max_d):
    """Like polyline_distance, plus the nearest segment index (int, -1 where
    nothing is within max_d) and the position t (0..1) along it."""
    xs, zs = _axes(grid)
    out = np.full((grid.nz, grid.nx), float(max_d))
    seg = np.full((grid.nz, grid.nx), -1, dtype=np.int64)
    pos = np.zeros((grid.nz, grid.nx))
    poly = np.asarray(poly, dtype=np.float64)
    for k, ((ax, az), (bx, bz)) in enumerate(zip(poly[:-1], poly[1:])):
        i0 = np.searchsorted(xs, min(ax, bx) - max_d)
        i1 = np.searchsorted(xs, max(ax, bx) + max_d, side="right")
        j0 = np.searchsorted(zs, min(az, bz) - max_d)
        j1 = np.searchsorted(zs, max(az, bz) + max_d, side="right")
        if i0 >= i1 or j0 >= j1:
            continue
        px, pz = xs[None, i0:i1], zs[j0:j1, None]
        dx, dz = bx - ax, bz - az
        ll = dx * dx + dz * dz
        t = np.clip(((px - ax) * dx + (pz - az) * dz) / ll, 0.0, 1.0) if ll > 0 else np.zeros((j1 - j0, i1 - i0))
        d = np.hypot(px - (ax + t * dx), pz - (az + t * dz))
        win = d < out[j0:j1, i0:i1]
        out[j0:j1, i0:i1][win] = d[win]
        seg[j0:j1, i0:i1][win] = k
        pos[j0:j1, i0:i1][win] = np.broadcast_to(t, d.shape)[win]
    return out, seg, pos


def strip_distance(x, z, start, bearing_deg, length, width):
    """Distance to a straight strip that starts at `start` and runs `length`
    metres on a compass bearing (0 = north = -z, 90 = east); 0 inside."""
    b = math.radians(bearing_deg)
    ux, uz = math.sin(b), -math.cos(b)
    rx, rz = x - start[0], z - start[1]
    along = rx * ux + rz * uz
    across = np.abs(rx * -uz + rz * ux)
    da = np.maximum(np.maximum(-along, along - length), 0.0)
    dc = np.maximum(across - width / 2.0, 0.0)
    return np.hypot(da, dc)


def disc_distance(x, z, cx, cz, r):
    """Distance to a disc; 0 inside."""
    return np.maximum(np.hypot(x - cx, z - cz) - r, 0.0)


def ellipse_rho(x, z, cx, cz, a, b):
    """Normalised elliptic radius: 0 at the centre, 1 on the outline."""
    return np.hypot((x - cx) / a, (z - cz) / b)


def ellipse_edge_distance(x, z, cx, cz, a, b):
    """First-order distance to the ellipse outline, |rho - 1| / |grad rho|
    (exact on the axes, close to it everywhere near the outline)."""
    rho = np.maximum(ellipse_rho(x, z, cx, cz, a, b), 1e-9)
    gx = (x - cx) / (a * a * rho)
    gz = (z - cz) / (b * b * rho)
    return np.abs(rho - 1.0) / np.maximum(np.hypot(gx, gz), 1e-12)


def lakes(sk):
    """The lakes of a sketch: its `lake` (rivers can start there) and any
    others in `lakes`."""
    return [sk["lake"]] + list(sk.get("lakes", []))


def lake_rho(x, z, lk):
    """0 near the middle, 1 on the outline, more outside."""
    if lakeshape.shaped(lk):
        return np.maximum(1.0 + lakeshape.signed_distance(x, z, lk) / min(lk["a"], lk["b"]), 0.0)
    return ellipse_rho(x, z, lk["x"], lk["z"], lk["a"], lk["b"])


def lake_edge_distance(x, z, lk):
    """Distance to the outline of one lake, on either side of it."""
    if lakeshape.shaped(lk):
        return np.abs(lakeshape.signed_distance(x, z, lk))
    return ellipse_edge_distance(x, z, lk["x"], lk["z"], lk["a"], lk["b"])


def lakes_rho(x, z, items):
    """Smallest normalised radius over the lakes: < 1 inside any of them."""
    return np.minimum.reduce([lake_rho(x, z, k) for k in items])


def lakes_edge_distance(x, z, items):
    """Distance to the nearest lake outline."""
    return np.minimum.reduce([lake_edge_distance(x, z, k) for k in items])


def lake_outline(lk, n):
    """Outline vertices of a lake; n of them for a plain ellipse."""
    return lakeshape.outline(lk) if lakeshape.shaped(lk) else ellipse_outline(lk["x"], lk["z"], lk["a"], lk["b"], n)


def ellipse_outline(cx, cz, a, b, n):
    """n outline vertices, counter-clockwise from east, as [[x, z], ...]."""
    t = np.arange(n) * (2.0 * np.pi / n)
    return np.stack([cx + a * np.cos(t), cz + b * np.sin(t)], axis=1)
