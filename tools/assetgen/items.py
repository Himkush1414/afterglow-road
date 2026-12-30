"""Item world meshes from primitive parts, run inside Blender (22 §3 "Item
world meshes", T-22-4):

  tools/blender.sh -b --python tools/assetgen/items.py -- --preset <items.json> --out <dir> [--only id,id]

Preset: {"category": str, "colours": {name: "#rrggbb"}, "items": [item]}.
Item: {"id": str, "parts": [part], "grip_r": marker, "grip_l": marker
(optional), "variants": files to make (default 1; each gives its branches
another seed)}. Part: {"shape": "box" | "cyl" | "ball" | "blade" | "lathe" | "rod" |
"slab" | "lump", "surface": material
name, "colour": palette name or "#rrggbb", "pos": [x, y, z] m (default 0),
"rot": [x, y, z] degrees, XYZ order (default 0)} and per shape:
  box   "size": [x, y, z] m, "bevel_m" (optional, one segment);
  cyl   "r" (bottom radius), "r2" (top radius, default r; 0 = a cone),
        "len" (along +Y, centred), "sides";
  ball  "size": [x, y, z] diameters, "segs", "rings";
  blade "sections", "rows": a tool head that ends in a sharp, curved edge
        (blade.py);
  lathe "profile", "sides": a body turned about Y, solid or hollow, and
  rod   "points", "r" (one or one per point), "sides": a bent bar (turned.py);
  slab  "outline", "thick", "rim": a flat soft thing lying down, and
  lump  "size", "seed", "rough", "cuts": a stone or a lump of clay (soft.py);
  branch  a crooked, tapered piece of wood with bark ridges and side twigs
        (branch.py); "cut" is the colour of its cut ends, "skin": "bark" gives
        all but the ends the surface "bark".
Marker: {"pos": [x, y, z], "rot": [x, y, z]}: the grasp point, local +Y along
the handle toward the working end, +Z out of the palm.

Everything is authored in the game frame (Y-up, metres) and converted for
Blender so the Y-up export gives it back unchanged. Writes
<out>/<category>_<id>_<n>.glb: one mesh named after the item with one material
per surface (in the order first used), sharp edges above 40 degrees, the
part colours as vertex colour (COLOR_0, linear RGBA), the run of the grain of
wooden parts as TEXCOORD_0 (grain.py) and the markers as empty
child nodes. Deterministic for a preset (triangles are sorted after the
export).
"""
import json
import math
import os
import sys

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
from tools.assetgen.blade import blade  # noqa: E402
from tools.assetgen.branch import branch  # noqa: E402
from tools.assetgen import grain  # noqa: E402
from tools.assetgen.soft import lump, slab  # noqa: E402
from tools.assetgen.turned import lathe, rod  # noqa: E402
from tools.assetgen.glb import sort_triangles  # noqa: E402  (Blender runs this file as a script)

SHARP_DEG = 40.0
GRAINED = "wood"  # parts with these surfaces get texture coordinates (grain.py)
BARK = "bark"
BARE = "#ffffff"  # the bark's texture has its own colour
# game frame (x, y, z) -> Blender frame (x, -z, y)
TO_BLENDER = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))


def args():
    a = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    only = a[a.index("--only") + 1].split(",") if "--only" in a else None
    return a[a.index("--preset") + 1], a[a.index("--out") + 1], only


def linear(hex_colour):
    """sRGB "#rrggbb" -> linear (r, g, b, 1)."""
    c = [int(hex_colour[i : i + 2], 16) / 255.0 for i in (1, 3, 5)]
    return tuple(x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c) + (1.0,)


def placement(spec):
    """The part or marker transform in the game frame."""
    rot = Euler([math.radians(d) for d in spec.get("rot", (0, 0, 0))], "XYZ").to_matrix().to_4x4()
    return Matrix.Translation(Vector(spec.get("pos", (0, 0, 0)))) @ rot


# Curved parts are built here in a fixed order (Blender's UV sphere comes out
# in a different face order from run to run) and cones get one tip vertex.
def cylinder(bm, r, r2, length, sides):
    """Along Y, centred; radius r at the bottom, r2 at the top (0: a cone)."""
    def ring(y, rad):
        return [bm.verts.new((rad * math.cos(2 * math.pi * k / sides), y, -rad * math.sin(2 * math.pi * k / sides))) for k in range(sides)]

    lo = ring(-length / 2, r)
    if r2 == 0:
        tip = bm.verts.new((0.0, length / 2, 0.0))
        for k in range(sides):
            bm.faces.new((lo[k], lo[(k + 1) % sides], tip))
    else:
        hi = ring(length / 2, r2)
        for k in range(sides):
            bm.faces.new((lo[k], lo[(k + 1) % sides], hi[(k + 1) % sides], hi[k]))
        bm.faces.new(hi)
    bm.faces.new(lo[::-1])


def ellipsoid(bm, radii, segs, rings):
    """Poles on Y, `rings` bands, `segs` around."""
    def point(lat, lon):
        return bm.verts.new((radii.x * math.sin(lat) * math.cos(lon), radii.y * math.cos(lat), radii.z * math.sin(lat) * math.sin(lon)))

    top, bottom = point(0.0, 0.0), point(math.pi, 0.0)
    bands = [[point(math.pi * i / rings, 2 * math.pi * k / segs) for k in range(segs)] for i in range(1, rings)]
    for k in range(segs):
        k2 = (k + 1) % segs
        bm.faces.new((top, bands[0][k2], bands[0][k]))
        for a, b in zip(bands, bands[1:]):
            bm.faces.new((a[k], a[k2], b[k2], b[k]))
        bm.faces.new((bottom, bands[-1][k], bands[-1][k2]))


def add_part(bm, part, uv=None, number=0):
    """Adds one part in the game frame; returns its new faces. With the layer
    `uv` its grain runs along it, each part `number` with its own."""
    before = set(bm.faces)
    shape = part["shape"]
    if shape == "box":
        verts = bmesh.ops.create_cube(bm, size=1.0)["verts"]
        bmesh.ops.scale(bm, vec=Vector(part["size"]), verts=verts)
        if part.get("bevel_m", 0) > 0:
            edges = list(dict.fromkeys(e for v in verts for e in v.link_edges))
            bmesh.ops.bevel(bm, geom=verts + edges, offset=part["bevel_m"], segments=1, affect="EDGES", profile=0.5)
    elif shape == "cyl":
        cylinder(bm, part["r"], part.get("r2", part["r"]), part["len"], part["sides"])
    elif shape == "ball":
        ellipsoid(bm, Vector(part["size"]) * 0.5, part["segs"], part["rings"])
    elif shape in ("blade", "lathe", "rod", "slab", "lump"):
        if shape == "blade":
            points, polygons = blade(part["sections"], part["rows"])
        elif shape == "lathe":
            points, polygons = lathe(part["profile"], part["sides"])
        elif shape == "slab":
            points, polygons = slab(part["outline"], part["thick"], part["rim"])
        elif shape == "lump":
            points, polygons = lump(part["size"], part["seed"], part.get("rough", 0.12), part.get("cuts", 5))
        else:
            points, polygons = rod(part["points"], part["r"], part["sides"])
        verts = [bm.verts.new(p) for p in points]
        for polygon in polygons:
            bm.faces.new([verts[i] for i in polygon])
    elif shape == "branch":
        points, polygons, tones = branch(part)
        verts = [bm.verts.new(p) for p in points]
        for polygon, tone in zip(polygons, tones):
            # a cut end has its own corners: its colour stays off the bark
            bm.faces.new([bm.verts.new(points[i]) if tone is None else verts[i] for i in polygon])
    else:
        raise ValueError(f"unknown part shape '{shape}'")
    faces = [f for f in bm.faces if f.is_valid and f not in before]
    verts = list(dict.fromkeys(v for f in faces for v in f.verts))
    if uv is not None:
        axis, start = grain.grain_axis(part), grain.offset(number)
        cuts = [t is None for t in branch(part)[2]] if shape == "branch" else [False] * len(faces)
        for f, cut in zip(faces, cuts):
            f.normal_update()
            centre = f.calc_center_median()
            for loop in f.loops:
                if shape == "branch" and not cut and BARK in (part["surface"], part.get("skin")):
                    loop[uv].uv = grain.bark_coords(loop.vert.co, centre, f.normal, (part["r"] + part["r2"]) / 2, start)
                else:
                    loop[uv].uv = grain.coords(loop.vert.co, f.normal, axis, start)
    bmesh.ops.transform(bm, matrix=placement(part), verts=verts)
    return faces


def build(item, palette):
    """bmesh of the item (Blender frame) and its surface names."""
    bm = bmesh.new()
    colour = bm.verts.layers.float_color.new("Color")
    grained = any(part["surface"] in (GRAINED, BARK) for part in item["parts"])
    uv = bm.loops.layers.uv.new("UVMap") if grained else None
    surfaces = []
    for number, part in enumerate(item["parts"]):
        if part["surface"] not in surfaces:
            surfaces.append(part["surface"])
        skin = part.get("skin", part["surface"])
        if skin not in surfaces:
            surfaces.append(skin)
        rgba = linear(BARE if skin == BARK else palette.get(part["colour"], part["colour"]))
        faces = add_part(bm, part, uv if part["surface"] in (GRAINED, BARK) else None, number)
        colours = [rgba] * len(faces)
        ends = set()
        if part["shape"] == "branch":
            cut = linear(palette.get(part["cut"], part["cut"]))
            colours = [cut if t is None else tuple(min(1.0, c * t) for c in rgba[:3]) + (1.0,) for t in branch(part)[2]]
            ends = {f for f, t in zip(faces, branch(part)[2]) if t is None}
        for f, tint in zip(faces, colours):
            f.material_index = surfaces.index(part["surface"] if f in ends else skin)
            f.smooth = part["shape"] != "box"
            for v in f.verts:
                v[colour] = tint
    bmesh.ops.transform(bm, matrix=TO_BLENDER, verts=bm.verts[:])
    # fixed methods: "beauty" breaks ties differently from run to run
    bmesh.ops.triangulate(bm, faces=bm.faces[:], quad_method="FIXED", ngon_method="EAR_CLIP")
    bm.normal_update()
    for e in bm.edges:
        e.smooth = not e.is_manifold or e.calc_face_angle(0.0) < math.radians(SHARP_DEG)
    return bm, surfaces


def material(name):
    return bpy.data.materials.get(name) or bpy.data.materials.new(name)


def marker(name, spec, parent):
    obj = bpy.data.objects.new(name, None)
    obj.empty_display_type = "ARROWS"
    obj.empty_display_size = 0.05
    bpy.context.scene.collection.objects.link(obj)
    obj.parent = parent
    obj.matrix_world = TO_BLENDER @ placement(spec) @ TO_BLENDER.inverted()
    return obj


def export(item, palette, path):
    bm, surfaces = build(item, palette)
    tris = len(bm.faces)
    mesh = bpy.data.meshes.new(item["id"])
    bm.to_mesh(mesh)
    bm.free()
    # active and render colour both set, else the exporter writes it twice
    mesh.color_attributes.active_color_name = mesh.color_attributes.default_color_name = "Color"
    for s in surfaces:
        mesh.materials.append(material(s))
    obj = bpy.data.objects.new(item["id"], mesh)
    bpy.context.scene.collection.objects.link(obj)
    objs = [obj] + [marker(k, item[k], obj) for k in ("grip_r", "grip_l") if k in item]
    for o in bpy.context.scene.objects:
        o.select_set(o in objs)
    bpy.ops.export_scene.gltf(
        filepath=path, export_format="GLB", use_selection=True, export_yup=True,
        export_materials="EXPORT", export_vertex_color="ACTIVE", export_normals=True, export_apply=True,
    )
    sort_triangles(path)
    for o in objs:
        bpy.data.objects.remove(o)
    bpy.data.meshes.remove(mesh)
    return tris


def main():
    preset_path, out, only = args()
    with open(preset_path, encoding="utf-8") as f:
        preset = json.load(f)
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o)
    os.makedirs(out, exist_ok=True)
    for item in preset["items"]:
        if only and item["id"] not in only:
            continue
        for n in range(1, item.get("variants", 1) + 1):
            name = f"{preset['category']}_{item['id']}_{n}"
            parts = [{**p, "seed": p.get("seed", 0) + 100 * n} if p["shape"] == "branch" else p for p in item["parts"]]
            tris = export({**item, "parts": parts}, preset["colours"], os.path.join(out, name + ".glb"))
            print(f"items: wrote {name}.glb ({tris} triangles)")


main()
