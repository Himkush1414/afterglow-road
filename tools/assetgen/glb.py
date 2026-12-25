"""Reads binary glTF (.glb) files far enough to check asset budgets
(22 §3, T-22-2): triangle count and bounds of every mesh.

  python3 -m tools.assetgen.glb --preset <rocks.json> --dir <dir>
"""
import argparse
import json
import os
import struct
import sys

GLB_MAGIC = 0x46546C67
CHUNK_JSON = 0x4E4F534A


def read_json(path):
    with open(path, "rb") as f:
        data = f.read()
    magic, _, length = struct.unpack_from("<III", data, 0)
    if magic != GLB_MAGIC or length != len(data):
        raise ValueError(f"{path}: not a binary glTF file")
    size, kind = struct.unpack_from("<II", data, 12)
    if kind != CHUNK_JSON:
        raise ValueError(f"{path}: first chunk is not JSON")
    return json.loads(data[20 : 20 + size])


def stats(path):
    """{"triangles": int, "min": [x, y, z], "max": [x, y, z]} over all meshes."""
    doc = read_json(path)
    acc = doc["accessors"]
    tris = 0
    lo, hi = [float("inf")] * 3, [float("-inf")] * 3
    for mesh in doc.get("meshes", []):
        for prim in mesh["primitives"]:
            if prim.get("mode", 4) != 4:
                raise ValueError(f"{path}: only triangle lists are counted")
            pos = acc[prim["attributes"]["POSITION"]]
            n = acc[prim["indices"]]["count"] if "indices" in prim else pos["count"]
            tris += n // 3
            lo = [min(a, b) for a, b in zip(lo, pos["min"])]
            hi = [max(a, b) for a, b in zip(hi, pos["max"])]
    return {"triangles": tris, "min": lo, "max": hi}


def meshes(path):
    """{mesh name: {"triangles": int, "primitives": [{"material": name or None,
    "attributes": {name: accessor type}}]}} for every mesh of the file."""
    doc = read_json(path)
    acc = doc["accessors"]
    mats = [m.get("name") for m in doc.get("materials", [])]
    out = {}
    for mesh in doc.get("meshes", []):
        entry = {"triangles": 0, "primitives": []}
        for prim in mesh["primitives"]:
            if prim.get("mode", 4) != 4:
                raise ValueError(f"{path}: only triangle lists are counted")
            pos = acc[prim["attributes"]["POSITION"]]
            entry["triangles"] += (acc[prim["indices"]]["count"] if "indices" in prim else pos["count"]) // 3
            entry["primitives"].append({
                "material": mats[prim["material"]] if "material" in prim else None,
                "attributes": {k: acc[v]["type"] for k, v in prim["attributes"].items()},
            })
        out[mesh.get("name", "")] = entry
    return out


def node_names(path):
    """The names of every node of the file, in file order."""
    return [n.get("name", "") for n in read_json(path).get("nodes", [])]


INDEX_FORMATS = {5121: "B", 5123: "H", 5125: "I"}


def sort_triangles(path):
    """Rewrites every primitive's index list in place with its triangles in
    sorted order (each triangle and its winding unchanged), so the same mesh
    gives the same bytes: Blender's exporter does not always keep one order."""
    with open(path, "rb") as f:
        data = bytearray(f.read())
    doc = read_json(path)
    size = struct.unpack_from("<I", data, 12)[0]
    binary = 20 + size + 8  # the BIN chunk's data
    acc, views = doc["accessors"], doc.get("bufferViews", [])
    for mesh in doc.get("meshes", []):
        for prim in mesh["primitives"]:
            if "indices" not in prim:
                continue
            a = acc[prim["indices"]]
            fmt = f"<{a['count']}{INDEX_FORMATS[a['componentType']]}"
            at = binary + views[a["bufferView"]].get("byteOffset", 0) + a.get("byteOffset", 0)
            ix = struct.unpack_from(fmt, data, at)
            tris = sorted(ix[i : i + 3] for i in range(0, len(ix), 3))
            struct.pack_into(fmt, data, at, *[v for t in tris for v in t])
    with open(path, "wb") as f:
        f.write(data)


def mark_sides(path):
    """Gives every vertex of a figure a colour that says on which side of the
    body it lies while the figure stands in its rest pose: red for +X (its
    left), black for the rest. The shaders cannot see that once it moves."""
    with open(path, "rb") as f:
        data = f.read()
    doc = read_json(path)
    size = struct.unpack_from("<I", data, 12)[0]
    start = 20 + size + 8
    blob = bytearray(data[start : start + doc["buffers"][0]["byteLength"]])
    acc, views, done = doc["accessors"], doc["bufferViews"], {}
    for mesh in doc.get("meshes", []):
        for prim in mesh["primitives"]:
            at = prim["attributes"]["POSITION"]
            if "COLOR_0" in prim["attributes"] and at not in done:
                raise ValueError(f"{path}: {mesh.get('name', '')} has colours already")
            if at not in done:
                a, view = acc[at], views[acc[at]["bufferView"]]
                step = view.get("byteStride", 12)
                first = view.get("byteOffset", 0) + a.get("byteOffset", 0)
                blob += b"\0" * (-len(blob) % 4)
                views.append({"buffer": 0, "byteOffset": len(blob), "byteLength": 4 * a["count"], "target": 34962})
                for k in range(a["count"]):
                    x = struct.unpack_from("<f", blob, first + k * step)[0]
                    blob += b"\xff\0\0\xff" if x > 0.0 else b"\0\0\0\xff"
                done[at] = len(acc)
                acc.append({"bufferView": len(views) - 1, "componentType": 5121, "normalized": True, "count": a["count"], "type": "VEC4"})
            prim["attributes"]["COLOR_0"] = done[at]
    blob += b"\0" * (-len(blob) % 4)
    doc["buffers"][0]["byteLength"] = len(blob)
    text = json.dumps(doc, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    with open(path, "wb") as f:
        f.write(struct.pack("<4sII", b"glTF", 2, 28 + len(text) + len(blob)))
        f.write(struct.pack("<I4s", len(text), b"JSON") + text + struct.pack("<I4s", len(blob), b"BIN\0") + bytes(blob))


def check(preset, directory):
    """Errors for missing files or meshes over their triangle budget."""
    errors = []
    for spec in preset["meshes"]:
        for n in range(1, spec["variants"] + 1):
            path = os.path.join(directory, f"{preset['category']}_{spec['name']}_{n}.glb")
            if not os.path.exists(path):
                errors.append(f"{path}: missing")
                continue
            s = stats(path)
            if s["triangles"] > spec["max_tris"]:
                errors.append(f"{path}: {s['triangles']} triangles (budget {spec['max_tris']})")
    return errors


def main(argv=None):
    ap = argparse.ArgumentParser(description="check glb budgets")
    ap.add_argument("--preset", required=True)
    ap.add_argument("--dir", required=True)
    a = ap.parse_args(argv)
    with open(a.preset, encoding="utf-8") as f:
        preset = json.load(f)
    errors = check(preset, a.dir)
    for spec in preset["meshes"]:
        for n in range(1, spec["variants"] + 1):
            path = os.path.join(a.dir, f"{preset['category']}_{spec['name']}_{n}.glb")
            if os.path.exists(path):
                s = stats(path)
                size = [round(h - l, 2) for l, h in zip(s["min"], s["max"])]
                print(f"  {os.path.basename(path):<24} {s['triangles']:>5} triangles  size {size}")
    for e in errors:
        print(f"  ERROR {e}")
    print(f"BUDGET CHECK: {'FAIL' if errors else 'PASS'}")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
