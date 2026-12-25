"""Seeded noise from integer hashing (no random generator state), so the
same seed gives the same numbers on every machine and numpy version. Value
noise is cheap but shows its square lattice on open slopes; gradient noise
with turned octaves does not, and gives its slope as well."""
import functools
import math
import os
from concurrent.futures import ThreadPoolExecutor

import numpy as np

STRIP = 1 << 18  # samples worked out at once

_M32 = np.uint64(0xFFFFFFFF)


def _hash(ix, iz, seed):
    """32-bit hash of integer lattice coordinates and a seed, as uint64."""
    h = (ix.astype(np.int64).astype(np.uint64) * np.uint64(0x9E3779B1)) & _M32
    h ^= (iz.astype(np.int64).astype(np.uint64) * np.uint64(0x85EBCA77)) & _M32
    h ^= np.uint64(seed & 0xFFFFFFFF) * np.uint64(0xC2B2AE3D) & _M32
    h ^= h >> np.uint64(15)
    h = (h * np.uint64(0x2C1B3C6D)) & _M32
    h ^= h >> np.uint64(12)
    h = (h * np.uint64(0x297A2D39)) & _M32
    h ^= h >> np.uint64(15)
    return h


def _lattice(ix, iz, seed):
    """Lattice value in -1..1."""
    return _hash(ix, iz, seed).astype(np.float64) / 2147483647.5 - 1.0


def _fade(t):
    return t * t * (3.0 - 2.0 * t)


def value2(x, z, wavelength, seed):
    """2-D value noise in -1..1 at world positions x, z (arrays)."""
    fx = np.asarray(x, dtype=np.float64) / wavelength
    fz = np.asarray(z, dtype=np.float64) / wavelength
    ix, iz = np.floor(fx), np.floor(fz)
    tx, tz = _fade(fx - ix), _fade(fz - iz)
    ix, iz = ix.astype(np.int64), iz.astype(np.int64)
    a = _lattice(ix, iz, seed)
    b = _lattice(ix + 1, iz, seed)
    c = _lattice(ix, iz + 1, seed)
    d = _lattice(ix + 1, iz + 1, seed)
    return (a + (b - a) * tx) * (1 - tz) + (c + (d - c) * tx) * tz


# Each octave is turned by this angle against the last one, so that no two
# lattices line up.
TURN = math.radians(36.87)
# Brings the usual range of one octave of gradient noise to about -1..1.
GRADIENT_SCALE = 1.55
_DIRECTIONS = 256


def gradient2(x, z, wavelength, seed):
    """(value, d/dx, d/dz) of gradient noise at world positions: about -1..1,
    0 at the lattice points, slopes per metre."""
    fx = np.asarray(x, dtype=np.float64) / wavelength
    fz = np.asarray(z, dtype=np.float64) / wavelength
    ix, iz = np.floor(fx), np.floor(fz)
    tx, tz = fx - ix, fz - iz
    ix, iz = ix.astype(np.int64), iz.astype(np.int64)
    # quintic fade: its second derivative is 0 at the lattice, so no creases
    ux, uz = tx**3 * (tx * (tx * 6.0 - 15.0) + 10.0), tz**3 * (tz * (tz * 6.0 - 15.0) + 10.0)
    dux, duz = 30.0 * tx**2 * (tx - 1.0) ** 2, 30.0 * tz**2 * (tz - 1.0) ** 2
    angle = np.arange(_DIRECTIONS) * (2.0 * math.pi / _DIRECTIONS)
    cos, sin = np.cos(angle), np.sin(angle)
    value, sx, sz = 0.0, 0.0, 0.0
    for ox in (0, 1):
        for oz in (0, 1):
            k = (_hash(ix + ox, iz + oz, seed) >> np.uint64(24)).astype(np.int64)
            gx, gz = cos[k], sin[k]
            dot = gx * (tx - ox) + gz * (tz - oz)
            wx, wz = (ux if ox else 1.0 - ux), (uz if oz else 1.0 - uz)
            value = value + wx * wz * dot
            sx = sx + wx * wz * gx + (dux if ox else -dux) * wz * dot
            sz = sz + wx * wz * gz + wx * (duz if oz else -duz) * dot
    k = GRADIENT_SCALE
    return value * k, sx * k / wavelength, sz * k / wavelength


def octaves(x, z, wavelength, seed, count, lacunarity=2.0):
    """The turned octaves of gradient noise one after the other, as (value,
    d/dx, d/dz) in the directions of x and z."""
    x, z = np.asarray(x, dtype=np.float64), np.asarray(z, dtype=np.float64)
    wl = float(wavelength)
    for o in range(count):
        c, s = math.cos(TURN * o), math.sin(TURN * o)
        v, du, dv = gradient2(c * x + s * z, c * z - s * x, wl, seed + 1013 * o)
        yield v, c * du - s * dv, s * du + c * dv
        wl /= lacunarity


def in_strips(fn):
    """Lets a noise function f(x, z, ...) work through large grids in strips of
    rows, a few side by side: each octave needs a dozen arrays of the size of
    its input, which for a whole map are several gigabytes."""

    @functools.wraps(fn)
    def wrap(x, z, *args, **kw):
        x, z = np.asarray(x, dtype=np.float64), np.asarray(z, dtype=np.float64)
        if x.ndim != 2 or x.size <= STRIP or x.shape != z.shape:
            return fn(x, z, *args, **kw)
        rows = max(STRIP // x.shape[1], 1)
        out = np.empty(x.shape)

        def work(j):
            out[j : j + rows] = fn(x[j : j + rows], z[j : j + rows], *args, **kw)

        with ThreadPoolExecutor(max(min((os.cpu_count() or 2) // 2, 4), 1)) as pool:
            list(pool.map(work, range(0, x.shape[0], rows)))
        return out

    return wrap


@in_strips
def smooth_fbm(x, z, wavelength, seed, count=5, gain=0.5, lacunarity=2.0):
    """Fractal sum of gradient noise, normalised to about -1..1."""
    total, amp, norm = 0.0, 1.0, 0.0
    for v, _, _ in octaves(x, z, wavelength, seed, count, lacunarity):
        total = total + amp * v
        norm += amp
        amp *= gain
    return total / norm


@in_strips
def smooth_ridged(x, z, wavelength, seed, count=4, gain=0.5, lacunarity=2.0):
    """Ridged gradient noise in 0..1: crests that branch, and each octave
    strongest on the crests of the one before."""
    total, amp, norm, weight = 0.0, 1.0, 0.0, 1.0
    for v, _, _ in octaves(x, z, wavelength, seed, count, lacunarity):
        crest = (1.0 - np.minimum(1.35 * np.abs(v), 1.0)) ** 2
        total = total + amp * weight * crest
        norm += amp
        weight = np.minimum(crest * 1.6, 1.0)
        amp *= gain
    return total / norm


def value1(t, wavelength, seed):
    """1-D value noise in -1..1."""
    t = np.asarray(t, dtype=np.float64)
    return value2(t, np.zeros_like(t), wavelength, seed)


@in_strips
def fbm(x, z, wavelength, seed, octaves=5, gain=0.5, lacunarity=2.0):
    """Fractal sum of value noise, normalised to -1..1."""
    total, amp, norm, wl = 0.0, 1.0, 0.0, float(wavelength)
    for o in range(octaves):
        total = total + amp * value2(x, z, wl, seed + 1013 * o)
        norm += amp
        amp *= gain
        wl /= lacunarity
    return total / norm


@in_strips
def ridged(x, z, wavelength, seed, octaves=4, gain=0.5, lacunarity=2.0):
    """Ridged fractal noise in 0..1 (sharp crests where the noise crosses 0)."""
    total, amp, norm, wl = 0.0, 1.0, 0.0, float(wavelength)
    for o in range(octaves):
        total = total + amp * (1.0 - np.abs(value2(x, z, wl, seed + 7919 * o)))
        norm += amp
        amp *= gain
        wl /= lacunarity
    return total / norm
