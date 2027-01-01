"""Banners and flags: a cloth on round bars, from plain data.

  python3 -m tools.assetgen.banner --preset <banners.json> --out <dir>

Each model: {"name", "cloth": {"size_m": [wide, high], "at": [x, y, z],
"flies": bool, "cells": [across, down]}, "bars": [[[x, y, z], [x, y, z],
radius, radius at the end], ...], "lean_deg"}. A hanging cloth has `at` at the
middle of its upper edge and faces +z; a flying one at its upper corner by the
pole and lies along +x. Vertex colour R of the cloth: how far from what holds
it, 0..1 (cloth.gdshader). Materials: "cloth" and "bar".
"""
import argparse
import json
import os
import struct

import numpy as np

SIDES = 10


def cloth(p):
    """Points, normals, uvs, freedom and triangles of the cloth."""
    wide, high = p["size_m"]
    flies = p.get("flies", False)
    nx, ny = p.get("cells", [18, 12] if flies else [8, 20])
    u, v = np.meshgrid(np.linspace(0, 1, nx + 1), np.linspace(0, 1, ny + 1))
    u, v = u.ravel(), v.ravel()
    x = u * wide if flies else (u - 0.5) * wide
    pos = np.stack([x, -v * high, np.zeros_like(x)], axis=1) + np.asarray(p["at"], dtype=float)
    idx = []
    for j in range(ny):
        for i in range(nx):
            a = j * (nx + 1) + i
            b = a + nx + 1
            idx += [a, b, a + 1, a + 1, b, b + 1]
    return pos, np.tile([0.0, 0.0, 1.0], (len(pos), 1)), np.stack([u, v], axis=1), (u if flies else v), np.array(idx)


def bar(a, b, r0, r1):
    """A closed round bar from a to b."""
    a, b = np.asarray(a, dtype=float), np.asarray(b, dtype=float)
    way = (b - a) / np.linalg.norm(b - a)
    side = np.cross(way, [0.0, 0.0, 1.0] if abs(way[2]) < 0.9 else [1.0, 0.0, 0.0])
    side /= np.linalg.norm(side)
    up = np.cross(way, side)
    turn = np.linspace(0, 2 * np.pi, SIDES, endpoint=False)
    ring = np.cos(turn)[:, None] * side + np.sin(turn)[:, None] * up
    pos = np.concatenate([a + ring * r0, b + ring * r1, a + ring * r0, b + ring * r1, [a], [b]])
    nrm = np.concatenate([ring, ring, np.tile(-way, (SIDES, 1)), np.tile(way, (SIDES, 1)), [-way], [way]])
    idx = []
    n = SIDES
    for i in range(n):
        k = (i + 1) % n
        idx += [i, k, n + i, k, n + k, n + i]
        idx += [4 * n, 2 * n + k, 2 * n + i, 4 * n + 1, 3 * n + i, 3 * n + k]
    long = float(np.linalg.norm(b - a))
    uv = np.concatenate([np.stack([turn / (2 * np.pi), np.full(n, y)], axis=1) for y in (0.0, long, 0.0, long)] + [np.zeros((2, 2))])
    return pos, nrm, uv, np.zeros(len(pos)), np.array(idx)


def joined(parts):
    out, base = [], 0
    for part in parts:
        out.append((*part[:4], part[4] + base))
        base += len(part[0])
    return tuple(np.concatenate(x) for x in zip(*out))


def build(spec):
    """{"bar": mesh, "cloth": mesh}, leaning as the model does."""
    out = {"cloth": cloth(spec["cloth"])}
    if spec.get("bars"):
        out["bar"] = joined([bar(*b) for b in spec["bars"]])
    a = np.radians(spec.get("lean_deg", 0.0))
    turn = np.array([[1, 0, 0], [0, np.cos(a), np.sin(a)], [0, -np.sin(a), np.cos(a)]])
    return {k: (m[0] @ turn, m[1] @ turn, *m[2:]) for k, m in sorted(out.items())}


def glb_bytes(shells):
    blob, views, accessors, meshes = [], [], [], []

    def add(data, kind, code, target):
        entry = {"bufferView": len(views), "componentType": code, "count": len(data), "type": kind}
        if kind == "VEC3":
            entry.update(min=data.min(axis=0).tolist(), max=data.max(axis=0).tolist())
        accessors.append(entry)
        views.append({"buffer": 0, "byteOffset": sum(map(len, blob)), "byteLength": data.nbytes, "target": target})
        blob.append(data.tobytes())
        return len(accessors) - 1

    for k, (name, (pos, nrm, uv, free, idx)) in enumerate(shells.items()):
        colour = np.stack([free, free * 0, free * 0, free * 0 + 1], axis=1)
        parts = {
            "POSITION": add(pos.astype("<f4"), "VEC3", 5126, 34962),
            "NORMAL": add(nrm.astype("<f4"), "VEC3", 5126, 34962),
            "TEXCOORD_0": add(uv.astype("<f4"), "VEC2", 5126, 34962),
            "COLOR_0": add(colour.astype("<f4"), "VEC4", 5126, 34962),
        }
        index = add(idx.astype("<u4"), "SCALAR", 5125, 34963)
        meshes.append({"name": name, "primitives": [{"attributes": parts, "indices": index, "material": k}]})
    data = b"".join(blob)
    head = {
        "asset": {"version": "2.0", "generator": "assetgen banner"},
        "scene": 0,
        "scenes": [{"nodes": list(range(len(meshes)))}],
        "nodes": [{"mesh": i, "name": m["name"]} for i, m in enumerate(meshes)],
        "materials": [{"name": name, "doubleSided": name == "cloth"} for name in shells],
        "meshes": meshes,
        "accessors": accessors,
        "bufferViews": views,
        "buffers": [{"byteLength": len(data)}],
    }
    text = json.dumps(head, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    total = 12 + 8 + len(text) + 8 + len(data)
    return struct.pack("<4sII", b"glTF", 2, total) + struct.pack("<I4s", len(text), b"JSON") + text + struct.pack("<I4s", len(data), b"BIN\0") + data


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("--preset", required=True)
    p.add_argument("--out", required=True)
    a = p.parse_args(argv)
    with open(a.preset, encoding="utf-8") as f:
        preset = json.load(f)
    os.makedirs(a.out, exist_ok=True)
    for spec in preset["models"]:
        shells = build(spec)
        with open(os.path.join(a.out, spec["name"] + ".glb"), "wb") as f:
            f.write(glb_bytes(shells))
        print(f"banner: wrote {spec['name']}.glb, {sum(len(m[4]) for m in shells.values()) // 3} triangles")


if __name__ == "__main__":
    main()
