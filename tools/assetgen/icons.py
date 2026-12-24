"""Flat-colour item views for icons, run inside Blender (22 §3 "Item icons",
first stage; tools/assetgen/icon_lines.py draws the lines):

  tools/blender.sh -b --python tools/assetgen/icons.py -- --models <dir> --out <dir> [--size 256] [--only id,id] [--upright]

Renders every <models>/<stem>_1.glb to <out>/<stem>.png: a square RGBA image
on a transparent background, unlit (each surface emits its vertex colour),
with no anti-aliasing and no dither (a pixel holds exactly one surface colour
or nothing),
seen orthographically from the front, right and above (VIEW, game frame).
The camera rolls the item to the diagonal only when that makes it at least
ROLL_GAIN larger in the frame, and never with --upright (for things that
stand, such as walls); the item then fills the frame less MARGIN on
each side. The pixels are deterministic for its inputs (Cycles still writes
timing metadata; the line stage writes new files).
"""
import glob
import math
import os
import sys

import bpy
from mathutils import Matrix, Vector

VIEW = (1.0, 0.9, 1.4)  # toward the camera, game frame (Y up)
MARGIN = 0.06  # of the frame, each side
ROLL_STEP_DEG = 15
ROLL_GAIN = 1.15


def args():
    a = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    size = int(a[a.index("--size") + 1]) if "--size" in a else 256
    only = a[a.index("--only") + 1].split(",") if "--only" in a else None
    return a[a.index("--models") + 1], a[a.index("--out") + 1], size, only, "--upright" in a


def flat_material(attr):
    m = bpy.data.materials.new(f"icon_flat_{attr}")
    m.use_nodes = True
    nodes, links = m.node_tree.nodes, m.node_tree.links
    nodes.clear()
    colour = nodes.new("ShaderNodeVertexColor")
    colour.layer_name = attr
    emit = nodes.new("ShaderNodeEmission")
    out = nodes.new("ShaderNodeOutputMaterial")
    links.new(colour.outputs["Color"], emit.inputs["Color"])
    links.new(emit.outputs["Emission"], out.inputs["Surface"])
    return m


def clear():
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o)
    for block in (bpy.data.meshes, bpy.data.materials, bpy.data.cameras):
        for b in list(block):
            block.remove(b)


def load(path):
    """The item's mesh objects with flat materials and their world-space points."""
    bpy.ops.import_scene.gltf(filepath=path)
    meshes = [o for o in bpy.context.selected_objects if o.type == "MESH"]
    points = []
    for o in meshes:
        attr = o.data.color_attributes[0].name
        m = flat_material(attr)
        for slot in o.material_slots:
            slot.material = m
        points += [o.matrix_world @ v.co for v in o.data.vertices]
    return meshes, points


def view_basis():
    """(right, up, back) of the camera at roll 0, Blender frame."""
    x, y, z = VIEW
    back = Vector((x, -z, y)).normalized()  # game (x, y, z) -> Blender (x, -z, y)
    right = Vector((0, 0, 1)).cross(back).normalized()
    return right, back.cross(right), back


def axes(roll):
    """(right, up, back) of the camera rolled by `roll` radians."""
    right, up, back = view_basis()
    r = right * math.cos(roll) + up * math.sin(roll)
    return r, back.cross(r), back


def spans(points, roll):
    """((min, max) across, (min, max) up) of the points seen at `roll`."""
    r, u, _ = axes(roll)
    us, vs = [p.dot(r) for p in points], [p.dot(u) for p in points]
    return (min(us), max(us)), (min(vs), max(vs))


def extent(points, roll):
    (u0, u1), (v0, v1) = spans(points, roll)
    return max(u1 - u0, v1 - v0)


def camera(points, upright=False):
    """An orthographic camera framing the points; returns its roll."""
    rolls = [math.radians(d) for d in range(0, 1 if upright else 180, ROLL_STEP_DEG)]
    best = min(rolls, key=lambda a: (extent(points, a), a))
    roll = best if extent(points, 0.0) >= extent(points, best) * ROLL_GAIN else 0.0
    r, u, back = axes(roll)
    (u0, u1), (v0, v1) = spans(points, roll)
    depth = [p.dot(back) for p in points]
    reach = max(u1 - u0, v1 - v0, max(depth) - min(depth))
    # centred on the projected spans, in front of the nearest point
    pos = r * (u0 + u1) / 2 + u * (v0 + v1) / 2 + back * (max(depth) + reach + 0.5)
    cam = bpy.data.objects.new("icon_camera", bpy.data.cameras.new("icon_camera"))
    bpy.context.scene.collection.objects.link(cam)
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = extent(points, roll) / (1.0 - 2 * MARGIN)
    cam.data.clip_start, cam.data.clip_end = 0.01, reach * 3 + 1.0
    cam.matrix_world = Matrix((
        (r.x, u.x, back.x, pos.x),
        (r.y, u.y, back.y, pos.y),
        (r.z, u.z, back.z, pos.z),
        (0, 0, 0, 1),
    ))
    bpy.context.scene.camera = cam
    return roll


def settings(size):
    s = bpy.context.scene
    s.render.engine = "CYCLES"
    s.cycles.device = "CPU"
    s.cycles.samples = 1
    s.cycles.use_adaptive_sampling = False
    s.cycles.use_denoising = False
    s.cycles.seed = 0
    s.cycles.max_bounces = 0
    s.cycles.filter_width = 0.01  # no anti-aliasing: one colour per pixel
    s.render.film_transparent = True
    s.render.resolution_x = s.render.resolution_y = size
    s.render.resolution_percentage = 100
    s.render.image_settings.file_format = "PNG"
    s.render.image_settings.color_mode = "RGBA"
    s.render.image_settings.color_depth = "8"
    s.render.dither_intensity = 0.0  # 8-bit output without noise
    for key in dir(s.render):  # no date or timing metadata in the files
        if key.startswith("use_stamp"):
            setattr(s.render, key, False)
    s.view_settings.view_transform = "Standard"
    s.view_settings.look = "None"
    s.view_settings.exposure = 0.0
    s.view_settings.gamma = 1.0
    s.world = s.world or bpy.data.worlds.new("icon")
    s.world.use_nodes = False
    s.world.color = (0.0, 0.0, 0.0)


def main():
    models, out, size, only, upright = args()
    os.makedirs(out, exist_ok=True)
    settings(size)
    for path in sorted(glob.glob(os.path.join(models, "*_1.glb"))):
        stem = os.path.basename(path)[: -len("_1.glb")]
        if only and stem.split("_", 1)[-1] not in only:
            continue
        clear()
        _, points = load(path)
        roll = camera(points, upright)
        bpy.context.scene.render.filepath = os.path.join(out, stem + ".png")
        bpy.ops.render.render(write_still=True)
        print(f"icons: rendered {stem}.png (roll {round(math.degrees(roll))} deg)")


main()
