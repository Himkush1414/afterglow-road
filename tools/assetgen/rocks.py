"""Rock meshes from a preset, run inside Blender (22 §2, §3 "Rocks"):

  tools/blender.sh -b --python tools/assetgen/rocks.py -- --preset <rocks.json> --out <dir>

Kinds: "face" (a cliff face: a sheet `size_m` wide and high in the X-Y
plane, base at y = 0, outward normal +Z, relief pushed out along +Z and
edges receding behind the plane so they sink into the slope), "wall" (such
a face of broken blocks with ledges and a ragged outline; with `back_m` it is
closed behind to a block that deep, so that no side of it is open), "boulder"
(a displaced, flattened icosphere resting on y = 0), "rubble" (a few small
stones), "crag" (a large rock: a body cut by planes, with worn edges and
layers that leave ledges, `size_m` across; the lowest `sink` of its height is
meant to stand in the ground, whose level is y = 0). UVs are metric (1 unit per `uv_m` metres) so the rock texture keeps
its scale on every mesh. Writes <out>/<category>_<name>_<n>.glb (geometry
and UVs; the game supplies the material). Deterministic for a preset.
"""
import json
import math
import os
import random
import sys

import bmesh
import bpy
from mathutils import Vector, noise


def args():
    a = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    return a[a.index("--preset") + 1], a[a.index("--out") + 1]


def fbm(p, octaves=4):
    v, amp, f = 0.0, 1.0, 1.0
    for _ in range(octaves):
        v += amp * noise.noise(p * f)
        amp *= 0.5
        f *= 2.0
    return v


def face_mesh(bm, spec, rnd):
    w, h = spec["size_m"]
    nx, ny = spec["grid"]
    relief = spec["relief_m"]
    off = Vector((rnd.uniform(0, 100), rnd.uniform(0, 100), rnd.uniform(0, 100)))
    verts = []
    for j in range(ny + 1):
        row = []
        for i in range(nx + 1):
            x = -w / 2 + w * i / nx
            y = h * j / ny
            ex = min(i, nx - i) / (nx / 2)
            ey = min(j, ny - j) / (ny / 2)
            edge = min(ex, ey)
            bump = fbm(Vector((x * 0.35, y * 0.35, 0.0)) + off) * relief
            z = bump * min(1.0, edge * 3.0) - (1.0 - min(1.0, edge * 4.0)) * relief * spec.get("edge_sink", 1.0)  # edges recede
            row.append(bm.verts.new((x, y, z)))
        verts.append(row)
    for j in range(ny):
        for i in range(nx):
            bm.faces.new((verts[j][i], verts[j][i + 1], verts[j + 1][i + 1], verts[j + 1][i]))


def boulder_mesh(bm, spec, rnd):
    lo, hi = spec["size_m"]
    size = rnd.uniform(lo, hi)
    bmesh.ops.create_icosphere(bm, subdivisions=spec["subdivisions"], radius=size / 2)
    off = Vector((rnd.uniform(0, 100), rnd.uniform(0, 100), rnd.uniform(0, 100)))
    for v in bm.verts:
        n = v.co.normalized()
        v.co = v.co * (1.0 + spec["relief"] * fbm(n * 1.7 + off, 3))
        v.co.y *= spec["flatten"]
    base = min(v.co.y for v in bm.verts)
    for v in bm.verts:
        v.co.y -= base + spec["sink_m"]


def smooth(a, b, x):
    t = min(max((x - a) / (b - a), 0.0), 1.0)
    return t * t * (3.0 - 2.0 * t)


def chance(*key):
    """A fixed random number 0..1 for whole numbers."""
    h = 2166136261
    for k in key:
        h = ((h ^ (int(k) & 0xFFFFFFFF)) * 16777619) & 0xFFFFFFFF
        h ^= h >> 13
    return ((h * 2654435761) & 0xFFFFFFFF) / 0xFFFFFFFF


def broken_planes(spec, rnd):
    """(normal, distance) of the faces the rock broke along: its sides, its top
    and slanting breaks between them."""
    planes = []
    turn = rnd.uniform(0, 2 * math.pi)
    for k in range(spec["sides"]):
        a = turn + 2 * math.pi * (k + rnd.uniform(-0.35, 0.35)) / spec["sides"]
        planes.append((Vector((math.cos(a), rnd.uniform(*spec["lean"]), math.sin(a))).normalized(), rnd.uniform(0.6, 1.0)))
    for _ in range(spec["tops"]):
        a, t = rnd.uniform(0, 2 * math.pi), rnd.uniform(*spec["top_tilt"])
        planes.append((Vector((math.cos(a) * t, 1.0, math.sin(a) * t)).normalized(), rnd.uniform(0.72, 0.95) * spec["height"]))
    for _ in range(spec["breaks"]):
        a, y = rnd.uniform(0, 2 * math.pi), rnd.uniform(0.5, 1.6)
        n = Vector((math.cos(a), y, math.sin(a))).normalized()
        far = math.hypot(n.x, n.z) * 0.85 + n.y * spec["height"]
        planes.append((n, far * rnd.uniform(0.72, 0.95)))
    return planes + [(Vector((0.0, -1.0, 0.0)), spec["height"] * 0.8)]


def worn_back(seed, layer, q, along, across, joints, bend):
    """How far (0..1) the block of a layer at q is worn back: most a little, a
    few much, with a worn step from one block to the next."""
    a = (q.dot(along) + bend) * joints * (0.6 + 0.9 * chance(seed, layer, 1)) + 9.0 * chance(seed, layer, 2) + 40.0
    b = (q.dot(across) + bend) * joints * (0.6 + 0.9 * chance(seed, layer, 3)) + 9.0 * chance(seed, layer, 4) + 40.0
    i, j = math.floor(a), math.floor(b)
    u, v = smooth(0.84, 1.0, a - i), smooth(0.84, 1.0, b - j)
    d = [chance(seed, layer, i + di, j + dj, 5) ** 2.2 for dj in (0, 1) for di in (0, 1)]
    return (d[0] * (1 - u) + d[1] * u) * (1 - v) + (d[2] * (1 - u) + d[3] * u) * v


def crag_mesh(bm, spec, rnd):
    bmesh.ops.create_icosphere(bm, subdivisions=spec["subdivisions"], radius=1.0)
    off = Vector((rnd.uniform(0, 100), rnd.uniform(0, 100), rnd.uniform(0, 100)))
    planes = broken_planes(spec, rnd)
    turn = rnd.uniform(0, math.pi)
    up = Vector((rnd.uniform(-0.16, 0.16), 1.0, rnd.uniform(-0.16, 0.16))).normalized()  # across the layers
    along = up.cross(Vector((math.cos(turn), 0.0, math.sin(turn)))).normalized()
    across = up.cross(along)
    worn, seed, joints, layers = spec["worn"], rnd.randrange(1 << 30), spec["joints"], spec["layers"]
    pts = []
    for v in bm.verts:
        n = v.co.normalized()
        total = 0.0
        for p, d in planes:
            total += max(n.dot(p) / d, 0.0) ** worn
        q = n * total ** (-1.0 / worn)
        # the rock is split by layers and by joints across them into blocks,
        # and each block is worn back by its own depth
        bend = 0.09 * noise.noise(q * 1.5 + off)
        lay = (q.dot(up) + bend) * layers + 40.0
        low = math.floor(lay)
        t = smooth(0.8, 1.0, lay - low)
        back = (1.0 - t) * worn_back(seed, low, q, along, across, joints, bend) + t * worn_back(seed, low + 1, q, along, across, joints, bend)
        r = 1.0 - spec["layer_depth"] * back + spec["relief"] * fbm(q * 2.2 + off, 5)
        pts.append(q * r)
    wide = max(max(abs(p.x), abs(p.z)) for p in pts)
    low, high = min(p.y for p in pts), max(p.y for p in pts)
    k = spec["size_m"] / (2.0 * wide)
    ground = low + (high - low) * spec["sink"]
    for v, p in zip(bm.verts, pts):
        v.co = Vector((p.x, p.y - ground, p.z)) * k


def wall_mesh(bm, spec, rnd):
    """A cliff face like face_mesh, but broken into blocks with ledges, inside
    a ragged outline beyond which it runs down into the slope."""
    w, h = spec["size_m"]
    nx, ny = spec["grid"]
    relief, seed = spec["relief_m"], rnd.randrange(1 << 30)
    off = Vector((rnd.uniform(0, 100), rnd.uniform(0, 100), rnd.uniform(0, 100)))
    up = Vector((rnd.uniform(-0.12, 0.12), 1.0, 0.0)).normalized()  # across the layers
    along, across = Vector((up.y, -up.x, 0.0)), Vector((0.0, 0.0, 1.0))
    verts = []
    for j in range(ny + 1):
        row = []
        for i in range(nx + 1):
            q = Vector((w * (i / nx - 0.5), h * (j / ny - 0.5), 0.0))
            far = ((abs(q.x) * 2 / w) ** 4 + (abs(q.y) * 2 / h) ** 4) ** 0.25
            far += spec["ragged"] * (noise.noise(q * 0.55 + off) + 0.5 * noise.noise(q * 1.3 + off))
            inside = 1.0 - smooth(0.7, 0.98, far)
            bend = 0.35 * noise.noise(q * 0.4 + off)
            lay = (q.dot(up) + bend) / spec["layer_m"] + 40.0
            low = math.floor(lay)
            t = smooth(0.78, 1.0, lay - low)
            back = (1.0 - t) * worn_back(seed, low, q, along, across, spec["joints"], bend) + t * worn_back(seed, low + 1, q, along, across, spec["joints"], bend)
            z = relief * (1.0 - back) + spec["rough_m"] * fbm(q * 0.8 + off, 5)
            row.append(bm.verts.new((q.x, q.y + h / 2, z * inside - spec["sink_m"] * (1.0 - inside))) if far < 1.03 else None)
        verts.append(row)
    for j in range(ny):
        for i in range(nx):
            ring = [v for v in (verts[j][i], verts[j][i + 1], verts[j + 1][i + 1], verts[j + 1][i]) if v is not None]
            if len(ring) > 2:
                bm.faces.new(ring)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    if spec.get("back_m"):
        close_back(bm, spec, off)


def close_back(bm, spec, off):
    """Closes the open rim of a face to a block: rings of rim points step back
    and inwards to a rough back wall, so that it is rock from every side where
    it stands clear of the slope."""
    rim = {}
    for e in bm.edges:
        if len(e.link_faces) == 1:
            loop = e.link_loops[0]
            rim[loop.link_loop_next.vert] = loop.vert  # against the face's own turn
    loops = []
    while rim:
        first = next(iter(rim))
        loop, v = [], first
        while v in rim:
            loop.append(v)
            v = rim.pop(v)
        if v is first and len(loop) > 2:
            loops.append(loop)
    middle = Vector((0.0, spec["size_m"][1] / 2, 0.0))
    rings = spec.get("back_rings", 3)
    for loop in loops:
        last = loop
        for k in range(1, rings + 1):
            t = k / rings
            ring = []
            for v in loop:
                q = v.co.lerp(Vector((middle.x, middle.y, v.co.z)), 0.45 * t * t)
                q.z -= spec["back_m"] * math.sin(t * math.pi / 2)
                q += Vector((1, 1, 1)) * spec["rough_m"] * noise.noise(q * 0.9 + off)
                ring.append(bm.verts.new(q))
            for i in range(len(loop)):
                n = (i + 1) % len(loop)
                bm.faces.new((last[i], last[n], ring[n], ring[i]))
            last = ring
        bm.faces.new(last)


def rubble_mesh(bm, spec, rnd):
    lo, hi = spec["size_m"]
    for k in range(spec["pieces"]):
        piece = bmesh.new()
        boulder_mesh(piece, {"size_m": [lo, hi], "subdivisions": spec["subdivisions"], "relief": spec["relief"], "flatten": spec["flatten"], "sink_m": 0.0}, rnd)
        a = 2 * math.pi * k / spec["pieces"] + rnd.uniform(-0.4, 0.4)
        r = rnd.uniform(0.1, spec["spread_m"])
        for v in piece.verts:
            v.co.x += math.cos(a) * r
            v.co.z += math.sin(a) * r
        tmp = bpy.data.meshes.new("tmp")
        piece.to_mesh(tmp)
        bm.from_mesh(tmp)
        bpy.data.meshes.remove(tmp)
        piece.free()


def metric_uvs(bm, uv_m):
    """Box-projected UVs in metres / uv_m, by each face's main axis."""
    layer = bm.loops.layers.uv.verify()
    for f in bm.faces:
        n = f.normal
        ax = max(range(3), key=lambda i: abs(n[i]))
        for loop in f.loops:
            c = loop.vert.co
            u, v = (c.y, c.z) if ax == 0 else ((c.x, c.z) if ax == 1 else (c.x, c.y))
            loop[layer].uv = (u / uv_m, v / uv_m)


def build(spec, rnd):
    bm = bmesh.new()
    {"face": face_mesh, "boulder": boulder_mesh, "rubble": rubble_mesh, "crag": crag_mesh, "wall": wall_mesh}[spec["kind"]](bm, spec, rnd)
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    if len(bm.faces) > spec["max_tris"]:
        bm = decimated(bm, spec["max_tris"] / len(bm.faces))
    bm.normal_update()
    if spec["kind"] in ("crag", "wall"):  # worn stone is round, but its breaks are edges
        for f in bm.faces:
            f.smooth = True
        for e in bm.edges:
            e.smooth = len(e.link_faces) == 2 and e.calc_face_angle() < math.radians(spec.get("edge_deg", 38))
    metric_uvs(bm, spec["uv_m"])
    return bm


def decimated(bm, ratio):
    """The mesh with about `ratio` of its triangles, fewest where it is flat."""
    mesh = bpy.data.meshes.new("dense")
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new("dense", mesh)
    bpy.context.scene.collection.objects.link(obj)
    mod = obj.modifiers.new("fewer", "DECIMATE")
    mod.ratio = ratio
    out = bmesh.new()
    out.from_object(obj, bpy.context.evaluated_depsgraph_get())
    bmesh.ops.triangulate(out, faces=out.faces[:])
    bpy.data.objects.remove(obj)
    bpy.data.meshes.remove(mesh)
    return out


def export(bm, name, path):
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    for o in bpy.context.scene.objects:
        o.select_set(o == obj)
    bpy.context.view_layer.objects.active = obj
    # Blender is Z-up; the meshes are built Y-up, so turn them before the exporter's Y-up conversion.
    obj.rotation_euler = (math.radians(90), 0, 0)
    bpy.ops.object.transform_apply(rotation=True)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_yup=True, export_materials="NONE", export_apply=True)
    bpy.data.objects.remove(obj)
    bpy.data.meshes.remove(mesh)


def main():
    preset_path, out = args()
    with open(preset_path, encoding="utf-8") as f:
        preset = json.load(f)
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o)
    os.makedirs(out, exist_ok=True)
    for spec in preset["meshes"]:
        for n in range(1, spec["variants"] + 1):
            rnd = random.Random(f"{spec['name']}:{spec['seed']}:{n}")
            name = f"{preset['category']}_{spec['name']}_{n}"
            export(build(spec, rnd), name, os.path.join(out, name + ".glb"))
            print(f"rocks: wrote {name}.glb")


main()
