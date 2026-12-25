"""Reads OpenEXR images as the sky's source maps come: one part, scan lines,
half floats, uncompressed or ZIP."""

import struct
import zlib

import numpy as np

MAGIC = 20000630
LINES = {0: 1, 2: 1, 3: 16}  # compression: scan lines in a block
HALF = 1


def _name(b, p):
    e = b.index(0, p)
    return b[p:e].decode("ascii"), e + 1


def _header(b):
    magic, version = struct.unpack_from("<II", b, 0)
    if magic != MAGIC or version & 0xFF != 2 or version & 0x1E00:
        raise ValueError("not a single-part scan line OpenEXR file")
    p, out = 8, {}
    while b[p]:
        name, p = _name(b, p)
        _, p = _name(b, p)
        (size,) = struct.unpack_from("<I", b, p)
        out[name] = b[p + 4 : p + 4 + size]
        p += 4 + size
    return out, p + 1


def _channels(raw):
    p, out = 0, []
    while raw[p]:
        name, p = _name(raw, p)
        kind, _, xs, ys = struct.unpack_from("<iIii", raw, p)
        if kind != HALF or xs != 1 or ys != 1:
            raise ValueError(f"channel {name}: only full half-float channels are read")
        out.append(name)
        p += 16
    return out


def _unzip(data, size):
    """One ZIP block: deflated, then differences, then two interleaved halves."""
    if len(data) == size:
        return data
    t = np.frombuffer(zlib.decompress(data, bufsize=size), np.uint8)
    t = (np.cumsum(t, dtype=np.uint32) - 128 * np.arange(size, dtype=np.uint32)).astype(np.uint8)
    out = np.empty(size, np.uint8)
    half = (size + 1) // 2
    out[0::2] = t[:half]
    out[1::2] = t[half:]
    return out.tobytes()


def read(path, channels="RGB"):
    """The image as an array (height, width, channel) of half floats."""
    with open(path, "rb") as f:
        b = f.read()
    head, p = _header(b)
    names = _channels(head["channels"])
    kind = head["compression"][0]
    if kind not in LINES:
        raise ValueError(f"compression {kind} is not read")
    x0, y0, x1, y1 = struct.unpack("<4i", head["dataWindow"])
    w, h = x1 - x0 + 1, y1 - y0 + 1
    out = np.zeros((h, w, len(channels)), np.float16)
    blocks = -(-h // LINES[kind])
    for at in struct.unpack_from(f"<{blocks}Q", b, p):
        y, size = struct.unpack_from("<iI", b, at)
        y -= y0
        n = min(LINES[kind], h - y)
        data = b[at + 8 : at + 8 + size]
        raw = _unzip(data, n * w * len(names) * 2) if kind else data
        block = np.frombuffer(raw, "<f2").reshape(n, len(names), w)
        for i, c in enumerate(channels):
            out[y : y + n, :, i] = block[:, names.index(c), :]
    return out
