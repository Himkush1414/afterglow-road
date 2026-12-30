"""Tree models from a shape preset and the tree definitions, run inside Blender:

  tools/blender.sh -b --python tools/assetgen/trees.py -- \
      --preset <trees preset.json> --trees <trees.json> --out <dir> [--only <id>]

Each preset model (a tree id and a seed) gives `variants` files
<out>/<category>_<id>_<n>.glb. A file holds one mesh object per tier,
named <category>_<id>_<n>_t0 / _t1 / _t2 / _t3. T3 is the billboard: one
quad ("billboard" surface) on the model's cell of a grid x grid atlas, framed
by billboard_frame(); <out>/<category>_models.json lists every model's cell,
side and bottom for the atlas baker, and the bark and leaf texture sets
the game draws it with (the shape's "bark_set" / "leaf_set"; no leaf set
when leafless). T0-T2 have two surfaces: "bark"
(tapered tubes for the trunk and limbs, cylinder UVs in metres) and "leaves"
(cards with soft normals, UVs into a cell of the species leaf atlas). A species
preset without "crown" makes leafless models (bark only); "lie_length_m" lays
the trunk on the ground; "roots" swells its foot into lobes; "stems" > 1 grows several trunks from the base (shrubs). A preset model
may name a "shape" other than its species (two shapes of one species).
A shape's "sizes" maps a tree size to overrides (tools/assetgen/shapes.py).

A crown is one of four kinds ("crown": {"kind"}):
- "clouds": leaf clouds fill the outline "profile" ([height 0-1 of the crown,
  radius 0-1 of canopy_r_m], from "base" x height_m up); "clouds" of them,
  each "cloud_r" x canopy_r_m wide and "squash" as high as wide, sit in a
  spiral at "depth" of the outline. Every cloud hangs on its own limb that
  leaves the trunk "limb_deg" below it, as thick as its share of the leaf
  mass asks for (the limbs' sections add up to the trunk's, "pipe" times),
  with "twigs" thinner branches into the cloud. Cards lie on the clouds.
  The limbs of the upper crown leave the trunk over the "spread" share of its
  length in the crown, and with "leader" (trunk) the trunk thins to that share
  of its radius as they leave.
- "sprays": "branches" stand around the trunk from "base" up, as long as the
  outline allows, bent by "droop" and "rise"; flat cards lie along them.
- "spread": a wide low dome for old single trees. "limbs" heavy limbs leave
  the trunk between the "fork" shares of the height, rise ("limbs": "rise")
  and come down again to the rim, whose foliage hangs "rim" x height_m above
  the ground; "dome" is the power of the outline (2: round, more: flat on
  top). "clouds" of leaves cover the dome, each on a bough of the nearest limb.
- "pads": a tree drawn by hand, bent by wind or age. The trunk follows "path"
  (trunk: [x, y, z, radius], places as shares of height_m, the radius of
  trunk_r_m); flat pads of leaves lie at "pads" ([x, y, z, radius], shares of
  height_m), each filled with "per" clouds "squash" as high as wide, on a limb
  from the nearest place of the trunk above the share "from" of its length.
Cards point "hang" (-1 down .. 1 up), are "aspect" times as high as wide and
"card_m" [T0, T1, T2] wide before they are scaled to cover the same area.

All tiers share one skeleton and one set of clouds, so their silhouettes
match; they differ in tube resolution, branch depth and card
count. The cards fill the triangle budget left after the bark: the tier's
maximum times its "fill" (the shape's "fill" when the tier has none).

Vertex colour (COLOR_0, linear RGBA): R branch phase (0.02-1, 0 on the trunk),
G flutter weight (0 bark, 0.5-1 from a card's inner to its outer edge),
B distance from the trunk along the branch (0 on the trunk, 1 at the
farthest branch tip), A ambient occlusion
(analytic: bark darkens toward the ground and inside the crown, cards toward
the crown centre).

The tree's height and crown radius come from the tree definition
(height_m, canopy_r_m, trunk_r_m); the preset holds shape numbers only.
Output is deterministic for a preset.
"""
import json
import math
import os
import random
import sys

import bpy
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
from tools.assetgen.shapes import shape_for  # noqa: E402  (Blender runs this file as a script)

UP = Vector((0.0, 0.0, 1.0))
# Branch phases start above 0 so R = 0 marks the trunk even after the engine
# stores vertex colours in 8 bits.
PHASE_MIN = 0.02
TIERS = ("t0", "t1", "t2")


def args():
    a = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []

    def opt(name, default=None):
        return a[a.index(name) + 1] if name in a else default

    return opt("--preset"), opt("--trees"), opt("--out"), opt("--only")


# ---------------------------------------------------------------- skeleton


class Branch:
    """A polyline with a radius per point. `reach` is the distance along the
    branch chain at each point: from the base on a trunk (for its UVs), from
    the trunk on limbs and their children (the B channel)."""

    def __init__(self, level, phase):
        self.level = level
        self.phase = phase
        self.points = []
        self.radii = []
        self.reach = []
        self.children = 0
        self.closed = level > 0  # its tip ends in a point


def unit_random(rnd):
    while True:
        v = Vector((rnd.uniform(-1, 1), rnd.uniform(-1, 1), rnd.uniform(-1, 1)))
        if 0.01 < v.length_squared <= 1.0:
            return v.normalized()


def perpendicular(d):
    p = d.cross(UP if abs(d.z) < 0.95 else Vector((1.0, 0.0, 0.0)))
    return p.normalized()


def grow(rnd, branch, start, direction, length, r0, r1, spec, reach0):
    """Walks a branch from `start` in segments of spec["seg_m"], bending by
    droop (down), rise (up) and random crook."""
    seg = spec["seg_m"]
    n = max(2, math.ceil(length / seg))
    step = length / n
    p, d = start.copy(), direction.normalized()
    crook = math.radians(spec.get("crook_deg", 0.0))
    for i in range(n + 1):
        t = i / n
        branch.points.append(p.copy())
        branch.radii.append(r0 + (r1 - r0) * t)
        branch.reach.append(reach0 + length * t)
        if i == n:
            break
        bend = unit_random(rnd) * math.tan(crook) * rnd.random()
        bend += UP * (spec.get("rise", 0.0) - spec.get("droop", 0.0)) * (1.0 / n)
        d = (d + bend).normalized()
        p = p + d * step


def point_at(branch, t):
    """Position, direction, radius and reach at fraction t of the branch."""
    k = min(len(branch.points) - 2, int(t * (len(branch.points) - 1)))
    f = t * (len(branch.points) - 1) - k
    a, b = branch.points[k], branch.points[k + 1]
    r = branch.radii[k] + (branch.radii[k + 1] - branch.radii[k]) * f
    reach = branch.reach[k] + (branch.reach[k + 1] - branch.reach[k]) * f
    return a.lerp(b, f), (b - a).normalized(), r, reach


def drawn_trunk(path, height, trunk_r):
    """A trunk through the places of `path` (see "pads" above)."""
    trunk = Branch(0, 0.0)
    for x, y, z, r in path:
        p = Vector((x, y, z)) * height
        step = (p - trunk.points[-1]).length if trunk.points else 0.0
        trunk.reach.append(trunk.reach[-1] + step if trunk.reach else 0.0)
        trunk.points.append(p)
        trunk.radii.append(r * trunk_r)
    return trunk


def skeleton(rnd, tree, sp):
    height, trunk_r = tree["height_m"], tree["trunk_r_m"]
    trunk_spec = sp["trunk"]
    if "path" in trunk_spec:
        trunk = drawn_trunk(trunk_spec["path"], height, trunk_r)
        smooth(trunk, trunk_spec.get("smooth", 4))
        trunk.closed = True
        return [trunk]
    lying = "lie_length_m" in trunk_spec
    stems = []
    for k in range(trunk_spec.get("stems", 1)):
        trunk = Branch(0, 0.0)
        if lying:  # on the ground along a random heading, resting on its side
            az = rnd.uniform(0.0, 2.0 * math.pi)
            direction = Vector((math.cos(az), math.sin(az), 0.0))
            start, length = Vector((0.0, 0.0, trunk_r)) - direction * trunk_spec["lie_length_m"] * 0.5, trunk_spec["lie_length_m"]
        else:
            spread = trunk_spec.get("stem_spread_deg", 0.0) if k else 0.0
            lean = math.radians(spread + rnd.uniform(0.0, trunk_spec.get("lean_deg", 0.0)))
            az = rnd.uniform(0.0, 2.0 * math.pi)
            direction = Vector((math.sin(lean) * math.cos(az), math.sin(lean) * math.sin(az), math.cos(lean)))
            start, length = Vector(), height * trunk_spec["top"] * (rnd.uniform(0.75, 1.0) if k else 1.0)
        grow(rnd, trunk, start, direction, length, trunk_r, trunk_r * trunk_spec["taper"], trunk_spec, 0.0)
        flare = 0.0 if lying else trunk_spec.get("flare", 0.0)
        for i, z in enumerate(p.z for p in trunk.points):
            if z < 0.1 * height:
                trunk.radii[i] *= 1.0 + flare * (1.0 - z / (0.1 * height))
        if trunk_spec.get("smooth", 1) > 1:
            smooth(trunk, trunk_spec["smooth"])
        stems.append(trunk)
    branches = list(stems)
    parents = list(stems)
    for level, spec in enumerate(sp.get("levels", []), start=1):
        kids = []
        for parent in parents:
            count = spec["count"] if level == 1 else rnd.randint(*spec["count"])
            for i in range(count):
                u = (i + rnd.uniform(0.2, 0.8)) / count
                t = spec["from"] + (spec["to"] - spec["from"]) * u
                p, pd, pr, preach = point_at(parent, t)
                angle = math.radians(rnd.uniform(*spec["angle_deg"]))
                if level == 1 and not lying:
                    azi = i * 2.39996 + rnd.uniform(-0.3, 0.3)  # golden angle spiral
                    axis = UP
                else:
                    azi = rnd.uniform(0.0, 2.0 * math.pi)
                    axis = pd
                side = perpendicular(axis)
                side = side * math.cos(azi) + axis.cross(side) * math.sin(azi)
                d = (axis * math.cos(angle) + side * math.sin(angle)).normalized()
                lo, hi = spec["length"]
                crown = tree["canopy_r_m"] if level == 1 else 0.0
                base = crown if crown > 0.0 else (parent.reach[-1] - parent.reach[0])  # no crown: relative to the parent
                length = base * (lo + (hi - lo) * u) * rnd.uniform(0.85, 1.15)
                r0 = max(spec["min_r_m"], pr * spec["radius_ratio"])
                b = Branch(level, rnd.uniform(PHASE_MIN, 1.0))
                grow(rnd, b, p - d * pr * 0.5, d, length, r0, spec["min_r_m"], spec, preach if level > 1 else 0.0)
                parent.children += 1
                kids.append(b)
        branches += kids
        parents = kids
    return branches


def outline(profile, h):
    """Radius share of a crown outline at height share h."""
    if h <= profile[0][0]:
        return profile[0][1]
    for (h0, r0), (h1, r1) in zip(profile, profile[1:]):
        if h <= h1:
            return r0 + (r1 - r0) * (h - h0) / max(h1 - h0, 1e-6)
    return profile[-1][1]


def reach_to(rnd, branch, start, first, end, r0, r1, spec, reach0):
    """A limb from `start` that sets out along `first` and curves to `end`,
    with random crook."""
    length = (end - start).length
    n = max(3, math.ceil(length / spec["seg_m"]))
    handle = start + first.normalized() * length * 0.55
    wild = spec.get("crook", 0.05) * length
    p, reach = None, reach0
    for i in range(n + 1):
        t = i / n
        q = start * (1 - t) ** 2 + handle * (2 * t * (1 - t)) + end * t * t
        if 0 < i < n:
            q = q + unit_random(rnd) * wild * rnd.random() * (1.0 - abs(2.0 * t - 1.0))
        reach += (q - p).length if p is not None else 0.0
        p = q
        branch.points.append(q)
        branch.radii.append(r0 + (r1 - r0) * t**0.8)
        branch.reach.append(reach)
    if spec.get("smooth", 1) > 1:
        smooth(branch, spec["smooth"])
    collar = spec.get("collar", 0.0)
    if collar > 0.0:  # swells where it leaves its parent
        for i, along in enumerate(branch.reach):
            branch.radii[i] *= 1.0 + collar * math.exp(-(along - reach0) / (1.6 * r0))


def smooth(branch, parts):
    """Turns the corners of a branch into curves through the same points:
    `parts` pieces for every segment (Catmull-Rom)."""
    pts, radii, reach = branch.points, branch.radii, branch.reach
    points, wide, along = [pts[0]], [radii[0]], [reach[0]]
    for i in range(len(pts) - 1):
        a, b = pts[max(i - 1, 0)], pts[i]
        c, d = pts[i + 1], pts[min(i + 2, len(pts) - 1)]
        for k in range(1, parts + 1):
            t = k / parts
            q = (b * 2.0 + (c - a) * t + (a * 2.0 - b * 5.0 + c * 4.0 - d) * t * t + (b * 3.0 - a - c * 3.0 + d) * t**3) * 0.5
            along.append(along[-1] + (q - points[-1]).length)
            points.append(q)
            wide.append(radii[i] + (radii[i + 1] - radii[i]) * t)
    branch.points, branch.radii, branch.reach = points, wide, along


def crown_axis(trunk, z):
    """Position, radius and reach of a trunk at height z (its top above it)."""
    pts = trunk.points
    for k in range(len(pts) - 1):
        if pts[k + 1].z >= z or k == len(pts) - 2:
            f = min(1.0, max(0.0, (z - pts[k].z) / max(pts[k + 1].z - pts[k].z, 1e-6)))
            r = trunk.radii[k] + (trunk.radii[k + 1] - trunk.radii[k]) * f
            return pts[k].lerp(pts[k + 1], f), r, trunk.reach[k] + (trunk.reach[k + 1] - trunk.reach[k]) * f
    return pts[-1], trunk.radii[-1], trunk.reach[-1]


def lead(trunk, low, thin):
    """Above the height `low` the trunk loses what the limbs take away and ends
    as a thin leader, `thin` of its radius."""
    top = trunk.points[-1].z
    for i, p in enumerate(trunk.points):
        if p.z > low:
            s = min(1.0, (p.z - low) / max(top - low, 1e-6))
            trunk.radii[i] *= math.sqrt(1.0 - (1.0 - thin * thin) * s**1.2)
    trunk.closed = True


def limb_height(z, lowest, top, down):
    """Height at which a limb leaves the trunk: `z`, not under `lowest`. Limbs
    that would leave above the `top` do so the share `down` below it, one after
    the other instead of all in one point."""
    z = max(z, lowest)
    return z if z <= top else top - max(0.0, top - lowest) * down


def cloud_crown(rnd, branches, tree, sp):
    """Leaf clouds {c, r (x y z half axes), phase, reach} and their limbs."""
    c = sp["crown"]
    height, wide = tree["height_m"], tree["canopy_r_m"]
    z0, stems = c["base"] * height, list(branches)
    out = []
    turn = rnd.uniform(0.0, 2.0 * math.pi)
    for i in range(c["clouds"]):
        u = (i + rnd.uniform(0.25, 0.75)) / c["clouds"]
        r = wide * c["cloud_r"] * rnd.uniform(0.8, 1.2) * (1.0 - 0.25 * u)
        up = r * c.get("squash", 0.8)
        z = min(z0 + up * 0.6 + u * (height - z0 - up * 0.6), height - up)
        h = (z - z0) / (height - z0)
        off = max(0.0, outline(c["profile"], h) * wide - r) * rnd.uniform(*c.get("depth", [0.75, 1.0]))
        a = turn + i * 2.39996 + rnd.uniform(-0.35, 0.35)
        stem = stems[i % len(stems)]
        axis, _, _ = crown_axis(stem, z)
        if len(stems) > 1:
            axis = Vector((0.0, 0.0, z))
        out.append({"c": Vector((axis.x + math.cos(a) * off, axis.y + math.sin(a) * off, z)), "r": Vector((r, r, up)), "phase": rnd.uniform(PHASE_MIN, 1.0), "stem": stem})
    mass = sum(q["r"].x ** 2 for q in out)
    limb = sp["limbs"]
    for q in out:
        stem, centre = q["stem"], q["c"]
        axis, _, _ = crown_axis(stem, centre.z)
        side = math.hypot(centre.x - axis.x, centre.y - axis.y)
        drop = side * math.tan(math.radians(rnd.uniform(*limb["limb_deg"])))
        lowest = limb.get("lowest", 0.9) * z0
        z = limb_height(centre.z - drop, lowest, stem.points[-1].z * 0.97, limb.get("spread", 0.0) * q["phase"])
        start, r_at, reach = crown_axis(stem, z)
        out_dir = Vector((centre.x - start.x, centre.y - start.y, 0.0))
        out_dir = out_dir.normalized() if out_dir.length > 1e-3 else Vector((1.0, 0.0, 0.0))
        first = out_dir + UP * limb.get("rise", 0.4)
        r0 = min(0.8 * r_at, max(limb["min_r_m"], stem.radii[0] * math.sqrt(q["r"].x ** 2 / mass) * limb.get("pipe", 1.0)))
        b = Branch(1, q["phase"])
        reach_to(rnd, b, start, first, centre, r0, max(limb["min_r_m"] * 0.6, 0.3 * r0), limb, 0.0)
        stem.children += 1
        branches.append(b)
        q["reach"] = b.reach[-1]
        for _ in range(limb.get("twigs", 3)):
            t = rnd.uniform(0.35, 0.9)
            p, d, pr, preach = point_at(b, t)
            v = unit_random(rnd)
            v.z = abs(v.z) * 0.6
            end = centre + Vector((v.x * q["r"].x, v.y * q["r"].y, v.z * q["r"].z)) * 0.8
            k = Branch(2, q["phase"])
            reach_to(rnd, k, p, d + v * 0.5, end, max(limb["min_r_m"] * 0.5, pr * 0.55), limb["min_r_m"] * 0.4, limb, preach)
            b.children += 1
            branches.append(k)
    if "leader" in sp["trunk"]:
        for stem in stems:
            lead(stem, limb.get("lowest", 0.9) * z0, sp["trunk"]["leader"])
    return out


def spread_crown(rnd, branches, tree, sp):
    """Leaf clouds over a wide dome, on boughs of a few heavy limbs."""
    c, limb = sp["crown"], sp["limbs"]
    height, wide, trunk = tree["height_m"], tree["canopy_r_m"], branches[0]
    rim = c["rim"]

    def dome(r):
        return height * (rim + (1.0 - rim) * (1.0 - min(r, 1.0) ** c["dome"]))

    limbs = []
    turn = rnd.uniform(0.0, 2.0 * math.pi)
    for i in range(c["limbs"]):
        a = turn + (i + rnd.uniform(-0.18, 0.18)) * 2.0 * math.pi / c["limbs"]
        far = rnd.uniform(0.84, 0.95)
        start, r_at, _ = crown_axis(trunk, height * rnd.uniform(*c["fork"]))
        end = Vector((math.cos(a) * wide * far, math.sin(a) * wide * far, max(dome(far) - 0.14 * height, 0.12 * height)))
        aside = a + rnd.uniform(-0.45, 0.45)  # sets out beside its goal, so it curves
        first = Vector((math.cos(aside), math.sin(aside), limb.get("rise", 0.6)))
        b = Branch(1, rnd.uniform(PHASE_MIN, 1.0))
        r0 = r_at * limb["share"] * rnd.uniform(0.85, 1.1)
        reach_to(rnd, b, start, first, end, r0, 0.16 * r0, limb, 0.0)
        trunk.children += 1
        limbs.append(b)
    branches += limbs
    out = []
    for i in range(c["clouds"]):
        share = math.sqrt((i + 0.5) / c["clouds"])
        a = i * 2.39996 + rnd.uniform(-0.25, 0.25)
        r = wide * c["cloud_r"] * rnd.uniform(0.75, 1.25)
        up = r * c.get("squash", 0.5)
        off = share * (wide - 0.7 * r)
        z = max(dome(off / wide) - up * rnd.uniform(0.9, 2.2), rim * height + up)
        centre = Vector((math.cos(a) * off, math.sin(a) * off, z))
        # the bough leaves its limb nearer to the trunk than the cloud lies
        best = None
        for b in limbs:
            for t in (0.12, 0.25, 0.38, 0.5, 0.62, 0.74, 0.86, 0.95):
                p, d, pr, preach = point_at(b, t)
                back = math.hypot(p.x, p.y) - 0.8 * off
                cost = (p - centre).length + 1.5 * max(back, 0.0) + 2.0 * max(p.z - centre.z, 0.0)
                if best is None or cost < best[0]:
                    best = (cost, p, d, pr, preach, b)
        _, p, d, pr, preach, parent = best
        toward = (centre - p).normalized() if (centre - p).length > 1e-3 else UP
        bough = Branch(2, rnd.uniform(PHASE_MIN, 1.0))
        r0 = max(limb["min_r_m"], pr * limb.get("bough", 0.45))
        reach_to(rnd, bough, p, d * 0.7 + toward + UP * 0.2, centre, r0, max(limb["min_r_m"] * 0.6, 0.3 * r0), limb, preach)
        parent.children += 1
        branches.append(bough)
        out.append({"c": centre, "r": Vector((r, r, up)), "phase": bough.phase, "reach": bough.reach[-1]})
        for _ in range(limb.get("twigs", 3)):
            q, qd, qr, qreach = point_at(bough, rnd.uniform(0.4, 0.92))
            v = unit_random(rnd)
            v.z *= 0.6
            twig = Branch(3, bough.phase)
            end = centre + Vector((v.x * r, v.y * r, v.z * up)) * 0.85
            reach_to(rnd, twig, q, qd + v * 0.6, end, max(limb["min_r_m"] * 0.6, qr * 0.5), limb["min_r_m"] * 0.4, limb, qreach)
            bough.children += 1
            branches.append(twig)
    return out


def nearest_start(trunk, centre, low):
    """Share of the trunk's length, not under `low`, from where a limb to
    `centre` is short and does not lead down."""

    def cost(t):
        p = point_at(trunk, t)[0]
        return (p - centre).length + 2.0 * max(p.z - centre.z, 0.0)

    return min((low + (0.98 - low) * i / 24 for i in range(25)), key=cost)


def pad_crown(rnd, branches, tree, sp):
    """Flat pads of leaf clouds at drawn places, each on its own limb."""
    c, limb, height, trunk = sp["crown"], sp["limbs"], tree["height_m"], branches[0]
    out = []
    for x, y, z, wide in c["pads"]:
        centre, wide = Vector((x, y, z)) * height, wide * height
        start, d, r_at, _ = point_at(trunk, nearest_start(trunk, centre, c["from"]))
        b = Branch(1, rnd.uniform(PHASE_MIN, 1.0))
        r0 = max(limb["min_r_m"], r_at * limb["share"])
        end = centre - UP * wide * 0.12
        reach_to(rnd, b, start, d + (end - start).normalized() * 0.8, end, r0, max(0.6 * limb["min_r_m"], 0.3 * r0), limb, 0.0)
        trunk.children += 1
        branches.append(b)
        for i in range(c["per"]):
            off, a = wide * 0.72 * math.sqrt((i + 0.3) / c["per"]), i * 2.39996 + rnd.uniform(-0.3, 0.3)
            r = wide * rnd.uniform(0.38, 0.52)
            up = r * c["squash"]
            q = centre + Vector((math.cos(a) * off, math.sin(a) * off, up * rnd.uniform(-0.5, 0.5) - 0.22 * off))
            p, pd, pr, preach = point_at(b, rnd.uniform(0.55, 0.96))
            twig = Branch(2, b.phase)
            reach_to(rnd, twig, p, pd + (q - p) * 0.5, q, max(0.5 * limb["min_r_m"], 0.5 * pr), 0.4 * limb["min_r_m"], limb, preach)
            b.children += 1
            branches.append(twig)
            out.append({"c": q, "r": Vector((r, r, up)), "phase": b.phase, "reach": twig.reach[-1]})
    return out


def spray_crown(rnd, branches, tree, sp):
    """Branches with flat sprays along them: [{b, len}]."""
    c, limb = sp["crown"], sp["limbs"]
    height, wide = tree["height_m"], tree["canopy_r_m"]
    trunk = branches[0]
    z0 = c["base"] * height
    out = []
    for i in range(c["branches"]):
        u = (i + rnd.uniform(0.0, 1.0)) / c["branches"]
        z = z0 + (height - z0) * u * 0.985
        length = wide * outline(c["profile"], u) * rnd.uniform(0.78, 1.12)
        start, r_at, _ = crown_axis(trunk, z)
        a = i * 2.39996 + rnd.uniform(-0.4, 0.4)
        lift = math.radians(limb["lift_deg"][0] + (limb["lift_deg"][1] - limb["lift_deg"][0]) * u + rnd.uniform(-6, 6))
        d = Vector((math.cos(a) * math.cos(lift), math.sin(a) * math.cos(lift), math.sin(lift)))
        b = Branch(1, rnd.uniform(PHASE_MIN, 1.0))
        r0 = min(0.7 * r_at, max(limb["min_r_m"], length * limb.get("thick", 0.012)))
        grow(rnd, b, start, d, max(length, 0.15), r0, r0 * 0.25, limb, 0.0)
        branches.append(b)
        trunk.children += 1
        out.append({"b": b, "len": max(length, 0.15)})
    return out


CROWNS = {"clouds": cloud_crown, "pads": pad_crown, "spread": spread_crown, "sprays": spray_crown}


def fit(branches, tree, sp):
    """Scales a leafless tree so that its top is at height_m; a lying trunk is
    kept."""
    if "lie_length_m" in sp["trunk"]:
        return
    top = max(p.z for b in branches for p in b.points)
    for p in (p for b in branches for p in b.points):
        p.z *= tree["height_m"] / top


# ------------------------------------------------------------------- meshes


class Surface:
    def __init__(self):
        self.verts, self.normals, self.colors, self.faces, self.uvs = [], [], [], [], []

    def tris(self):
        return sum(len(f) - 2 for f in self.faces)


def crown_frame(points, cr):
    lo = Vector([min(p[i] for p in points) - cr for i in range(3)])
    hi = Vector([max(p[i] for p in points) + cr for i in range(3)])
    return (lo + hi) * 0.5, (hi - lo) * 0.5


def ao_in_crown(p, centre, half):
    q = Vector([(p[i] - centre[i]) / max(half[i], 0.01) for i in range(3)])
    return min(1.0, q.length), q


def ring_places(b, ring_m, roots):
    """Fractions of the branch at which its tube gets a ring; closer together
    over the root flare."""
    length = b.reach[-1] - b.reach[0]
    rings = max(2, math.ceil(length / ring_m) + 1)
    places = [j / (rings - 1) for j in range(rings)]
    if roots:
        near = [k * roots["height_m"] / length for k in (0.12, 0.3, 0.6)]
        step = 0.35 * ring_m / length  # no thin rings beside the regular ones
        places = sorted(places + [t for t in near if t < 0.5 and min(abs(t - q) for q in places) > step])
    return places


def root_swell(roots, height, angle, phase):
    """Factor on the trunk radius `height` metres above the ground: lobes that
    run out into the roots."""
    fall = math.exp(-3.0 * max(height, 0.0) / roots["height_m"])
    lobe = 0.5 + 0.5 * math.cos(roots["count"] * angle + phase + 0.8 * math.sin(angle + phase))
    return 1.0 + roots["reach"] * fall * (0.3 + 0.7 * lobe * lobe)


def fluting(f, along, angle, phase):
    """Factor on a branch's radius: ridges and hollows that wind slowly round
    old wood, no two alike, and swell and fade along it."""
    a = angle + f.get("twist", 0.0) * along
    fold = math.sin(f["count"] * a + phase) + 0.6 * math.sin((f["count"] * 2 + 1) * a + 2.1 * phase + 0.35 * along)
    fold += 0.5 * math.sin(2.0 * a - 1.3 * phase + 0.5 * along)
    return 1.0 + f["depth"] * 0.5 * fold * (0.75 + 0.25 * math.sin(0.9 * along + phase))


def tube(s, b, radial, ring_m, uv_m, max_reach, height, centre, half, roots=None, ends=False, flutes=None):
    """A tapered tube along a branch; the tip closes in a point. The bark
    texture goes round a whole number of times, the same all the way up, so
    it neither twists as the branch tapers nor shows a seam. A trunk with
    `roots` ("count", "height_m", "reach") swells into lobes at its foot and
    goes on "depth_m" below the ground. With `ends` both ends of a trunk are
    closed (one that lies on the ground shows them). `flutes` ("count",
    "depth", "twist") gives it the ridges of old wood."""
    places = ring_places(b, ring_m, roots)
    turns = max(1, round(2.0 * math.pi * b.radii[0] / uv_m))
    along = max(2.0 * math.pi * b.radii[0] / turns, 0.25 * uv_m)  # metres per repeat
    phase = b.points[0].x * 7.0 + b.points[-1].x * 3.0 + b.points[-1].y
    base = len(s.verts)
    side = None
    if roots:
        places = [None] + places  # the ring below the ground
    for t in places:
        below = roots["depth_m"] if t is None else 0.0
        p, d, r, reach = point_at(b, t or 0.0)
        p = p - UP * below
        reach -= below
        # carried along the branch, so that the rings never turn against each other
        side = perpendicular(d) if side is None else (side - d * side.dot(d)).normalized()
        other = d.cross(side)
        depth, _ = ao_in_crown(p, centre, half)
        ao = (0.55 + 0.45 * min(1.0, max(p.z, 0.0) / (0.25 * height))) * (0.75 + 0.25 * depth)
        for i in range(radial + 1):  # the seam vertex repeats with u = full turn
            a = 2.0 * math.pi * i / radial
            n = side * math.cos(a) + other * math.sin(a)
            swell = root_swell(roots, p.z, a, phase) if roots else 1.0
            lit = n
            if roots and swell > 1.02:  # the lobes of the roots catch the light on their sides
                turned = (root_swell(roots, p.z, a + 0.05, phase) - root_swell(roots, p.z, a - 0.05, phase)) / 0.1
                lit = (n - (other * math.cos(a) - side * math.sin(a)) * turned / swell).normalized()
            if flutes:
                fold = fluting(flutes, reach, a, phase)
                turned = (fluting(flutes, reach, a + 0.05, phase) - fluting(flutes, reach, a - 0.05, phase)) / 0.1
                swell *= fold
                lit = (n - (other * math.cos(a) - side * math.sin(a)) * turned / fold).normalized()
            s.verts.append(p + n * r * swell)
            s.normals.append(lit if swell < 1.05 else (lit + UP * min(0.8, swell - 1.0)).normalized())
            s.uvs.append((i / radial * turns, (reach - b.reach[0]) / along))
            s.colors.append((b.phase, 0.0, 0.0 if b.level == 0 else min(1.0, reach / max_reach), min(1.0, ao)))
    rings = len(places)
    for j in range(rings - 1):
        r0, r1 = base + j * (radial + 1), base + (j + 1) * (radial + 1)
        for i in range(radial):
            s.faces.append((r0 + i, r0 + i + 1, r1 + i + 1, r1 + i))
    if b.closed:  # cap the tip
        tip, d, _, reach = point_at(b, 1.0)
        k = len(s.verts)
        s.verts.append(tip + d * b.radii[-1])
        s.normals.append(d)
        s.uvs.append((0.0, (reach - b.reach[0]) / along))
        s.colors.append(s.colors[-1])
        last = base + (rings - 1) * (radial + 1)
        for i in range(radial):
            s.faces.append((last + i, last + i + 1, k))
    if ends:
        cut_end(s, base, radial, uv_m, False)
        cut_end(s, base + (rings - 1) * (radial + 1), radial, uv_m, True)


def cut_end(s, ring, radial, uv_m, far):
    """Closes the ring of a tube that starts at vertex `ring` with a flat cut.
    The texture runs in circles round the middle, like the rings of a tree."""
    edge = [s.verts[ring + i] for i in range(radial + 1)]
    middle = sum(edge[:radial], Vector()) / radial
    out = (edge[1] - edge[0]).cross(edge[radial // 2] - edge[0]).normalized()
    out = out if far else -out
    k = len(s.verts)
    for i, p in enumerate(edge):
        s.verts.append(p.copy())
        s.normals.append(out)
        s.uvs.append(((p - middle).length * 4.0 / uv_m, i / radial * 0.25))
        s.colors.append(s.colors[ring + i])
    s.verts.append(middle)
    s.normals.append(out)
    s.uvs.append((0.0, 0.125))
    s.colors.append(s.colors[ring])
    for i in range(radial):
        s.faces.append((k + i, k + i + 1, k + radial + 1) if far else (k + i + 1, k + i, k + radial + 1))


def card(s, rnd, sp, p, normal, up, size, soft, phase, reach, ao):
    """One leaf card: centre p, facing `normal`, its spray growing along `up`,
    `soft` the direction its leaves are lit from most."""
    grid = sp["leaf_grid"]
    a = up.cross(normal)
    a = a.normalized() if a.length > 1e-4 else perpendicular(normal)
    bvec = normal.cross(a).normalized()
    cell = rnd.choice(sp["leaf_cells"])
    u0, v0 = (cell % grid) / grid, (cell // grid) / grid
    inset = 0.5 / 256.0
    flip = rnd.random() < 0.5
    base = len(s.verts)
    hw, hh = size * 0.5, size * 0.5 * sp["crown"].get("aspect", 1.0)
    for du, dv in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
        s.verts.append(p + a * (du * hw) + bvec * (dv * hh))
        # rounded a little over the card, so that neighbours do not shade alike
        s.normals.append((soft + a * (0.25 * du) + bvec * (0.25 * dv)).normalized())
        uu = (du if not flip else -du) * 0.5 + 0.5
        s.uvs.append((u0 + inset + uu * (1.0 / grid - 2 * inset), v0 + inset + (dv * 0.5 + 0.5) * (1.0 / grid - 2 * inset)))
        s.colors.append((phase, 0.5 if dv < 0 else 1.0, reach, min(1.0, max(0.0, ao))))
    s.faces.append((base, base + 1, base + 2, base + 3))


def cloud_cards(s, rnd, clouds, count, sp, k, max_reach, centre, half):
    """`count` cards over the clouds by their surface; larger when fewer, so
    that a crown keeps its covered area."""
    c = sp["crown"]
    area = sum(q["r"].x * q["r"].x + q["r"].x * q["r"].z for q in clouds) * 2.0 * math.pi
    size = min(c["card_m"][k], math.sqrt(area * c.get("cover", 2.0) / max(count, 1)))
    hang = c.get("hang", 0.3)
    left = count
    for i, q in enumerate(clouds):
        share = (q["r"].x * q["r"].x + q["r"].x * q["r"].z) * 2.0 * math.pi / area
        n = left if i == len(clouds) - 1 else min(left, round(count * share))
        left -= n
        away = q["c"] - centre
        away = Vector([away[m] / max(half[m], 0.01) for m in range(3)])
        for j in range(n):
            # evenly over the cloud, more on the side that looks out of the crown
            z = 1.0 - 2.0 * (j + rnd.random()) / n
            a = j * 2.39996 + q["phase"] * 7.0
            d = Vector((math.cos(a) * math.sqrt(1.0 - z * z), math.sin(a) * math.sqrt(1.0 - z * z), z))
            if d.dot(away) < -0.35 * away.length and rnd.random() < 0.75:
                d = -d
            if d.z < -0.5 and rnd.random() < 0.5:
                d.z = -d.z
            far = rnd.uniform(*c.get("shell", [0.6, 1.15]))
            p = q["c"] + Vector((d.x * q["r"].x, d.y * q["r"].y, d.z * q["r"].z)) * far
            face = (d + unit_random(rnd) * c.get("loose", 0.7)).normalized()
            up = (d * 0.5 + UP * hang + unit_random(rnd) * 0.6).normalized()
            _, whole = ao_in_crown(p, centre, half)
            soft = (d * 0.55 + (whole.normalized() if whole.length > 1e-4 else UP) * 0.45 + UP * 0.15).normalized()
            open_sky = 0.42 + 0.33 * min(1.0, whole.length) + 0.2 * max(0.0, d.z) + 0.15 * (far - 0.8)
            card(s, rnd, sp, p, face, up, size * rnd.uniform(0.8, 1.2), soft, q["phase"], min(1.0, q["reach"] / max_reach), open_sky)


def spray_cards(s, rnd, sprays, count, sp, k, max_reach, centre, half):
    """`count` flat cards along the branches by their length."""
    c = sp["crown"]
    total = sum(q["len"] for q in sprays)
    size = min(c["card_m"][k], math.sqrt(total * c.get("cover", 2.0) * tree_width(sprays) / max(count, 1)))
    left = count
    for i, q in enumerate(sprays):
        n = left if i == len(sprays) - 1 else min(left, max(1, round(count * q["len"] / total)))
        left -= n
        b = q["b"]
        for j in range(n):
            t = 0.12 + 0.86 * (j + rnd.uniform(0.3, 0.9)) / n
            p, d, _, reach = point_at(b, min(1.0, t))
            roll = math.radians(rnd.uniform(-1.0, 1.0) * c.get("roll_deg", 30))
            if j % 3 == 2:
                roll += math.radians(c.get("curtain_deg", 70)) * (1 if rnd.random() < 0.5 else -1)
            side = d.cross(UP).normalized()
            flat = side.cross(d).normalized()
            face = (flat * math.cos(roll) + side * math.sin(roll)).normalized()
            turn = rnd.uniform(-0.7, 0.7)
            up = (d * math.cos(turn) + side * math.sin(turn) - UP * c.get("sag", 0.15)).normalized()
            _, whole = ao_in_crown(p, centre, half)
            outward = Vector((p.x - centre.x, p.y - centre.y, 0.0))
            outward = outward.normalized() if outward.length > 1e-3 else UP
            soft = (outward * 0.6 + UP * 0.55 + face * 0.25).normalized()
            card(s, rnd, sp, p, face, up, min(size, q["len"] * 1.3 + 0.25) * rnd.uniform(0.85, 1.15), soft, b.phase, min(1.0, reach / max_reach), 0.4 + 0.6 * t)


def tree_width(sprays):
    """Mean spray width that covers the space between branches (metres)."""
    return max(0.3, 0.35 * sum(q["len"] for q in sprays) / len(sprays))


def build_tier(rnd, branches, cl, tier, budget, tree, sp, k):
    if cl:
        pts = [q["c"] for q in cl] if "c" in cl[0] else [p for q in cl for p in q["b"].points]
        centre, half = crown_frame(pts, cl[0]["r"].x if "r" in cl[0] else 0.0)
    else:  # leafless: the frame of the branches stands in for the crown
        centre, half = crown_frame([p for b in branches for p in b.points], 0.0)
    max_reach = max([b.reach[-1] for b in branches if b.level > 0] or [1.0])
    bark = Surface()
    roots = sp["trunk"].get("roots")
    flutes = {0: sp["trunk"].get("flutes"), 1: sp.get("limbs", {}).get("flutes")}
    for b in branches:
        if b.level <= tier["levels"]:
            radial = tier["radial"] if b.level == 0 else max(3, tier["radial"] // (2 * b.level))
            tube(bark, b, radial, tier["ring_m"] * (1 + b.level), sp["uv_m"], max_reach, tree["height_m"], centre, half, roots if b.level == 0 else None, b.level == 0 and "lie_length_m" in sp["trunk"], flutes.get(b.level))
    target = int(budget * tier.get("fill", sp["fill"]))  # a tier may use less than its maximum
    if bark.tris() > target:
        raise ValueError(f"{tree['id']} {tier}: bark uses {bark.tris()} of {target} triangles")
    if not cl:
        return [bark]
    leaves = Surface()
    room = target - bark.tris()
    if room < 2:
        raise ValueError(f"{tree['id']} {tier}: bark uses {bark.tris()} of {budget} triangles")
    draw = spray_cards if sp["crown"]["kind"] == "sprays" else cloud_cards
    draw(leaves, rnd, cl, room // 2, sp, k, max_reach, centre, half)
    return [bark, leaves]


# ------------------------------------------------------------------- export


def billboard_frame(surfaces, fill):
    """(side, bottom) in metres of the square a tree is drawn into for its
    billboard: wide enough for the crown seen from any side (twice the
    largest distance from the trunk axis), tall enough for the tree, grown by
    1 / fill to leave a margin."""
    pts = [v for s in surfaces for v in s.verts]
    r = max(math.hypot(v.x, v.y) for v in pts)
    bottom = min(0.0, min(v.z for v in pts))
    top = max(v.z for v in pts)
    return max(top - bottom, 2.0 * r) / fill, bottom


def billboard_quad(side, bottom, cell, grid):
    """The T3 quad: `side` square, base at `bottom`, facing -Y (the bake
    camera), UVs on atlas cell `cell` (row-major from the top-left)."""
    s = Surface()
    col, row = cell % grid, cell // grid
    u0, u1 = col / grid, (col + 1) / grid
    v0, v1 = 1.0 - (row + 1) / grid, 1.0 - row / grid  # Blender UVs: v up
    h = side * 0.5
    for x, z, u, v in ((-h, bottom, u0, v0), (h, bottom, u1, v0), (h, bottom + side, u1, v1), (-h, bottom + side, u0, v1)):
        s.verts.append(Vector((x, 0.0, z)))
        s.normals.append(Vector((0.0, -1.0, 0.0)))
        s.uvs.append((u, v))
        s.colors.append((0.0, 0.0, 0.0, 1.0))
    s.faces.append((0, 1, 2, 3))
    return s


def cells(preset, defs):
    """Atlas cell of every model file, in preset order (stable under --only)."""
    out, i = {}, 0
    for model in preset["models"]:
        for n in range(1, defs[model["id"]]["variants"] + 1):
            out[f"{preset['category']}_{model['id']}_{n}"] = i
            i += 1
    return out


def material(name):
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    return m


def to_object(name, surfaces, materials=("bark", "leaves")):
    """One mesh object; surface k gets material slot k, named materials[k]."""
    verts, normals, colors, faces, uvs, mats = [], [], [], [], [], []
    for k, s in enumerate(surfaces):
        off = len(verts)
        verts += s.verts
        normals += s.normals
        colors += s.colors
        uvs += s.uvs
        faces += [tuple(i + off for i in f) for f in s.faces]
        mats += [k] * len(s.faces)
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata([tuple(v) for v in verts], [], faces)
    mesh.update()
    for name_k in materials[: len(surfaces)]:
        mesh.materials.append(material(name_k))
    mesh.polygons.foreach_set("material_index", mats)
    mesh.polygons.foreach_set("use_smooth", [True] * len(faces))
    uv = mesh.uv_layers.new(name="UVMap")
    for poly in mesh.polygons:
        for li in poly.loop_indices:
            uv.data[li].uv = uvs[mesh.loops[li].vertex_index]
    col = mesh.color_attributes.new(name="Color", type="FLOAT_COLOR", domain="POINT")
    for i, c in enumerate(colors):
        col.data[i].color = c
    mesh.color_attributes.active_color = col
    mesh.normals_split_custom_set_from_vertices([tuple(n) for n in normals])
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def export(objs, path):
    for o in bpy.context.scene.objects:
        o.select_set(o in objs)
    bpy.ops.export_scene.gltf(
        filepath=path, export_format="GLB", use_selection=True, export_yup=True,
        export_materials="EXPORT", export_vertex_color="ACTIVE", export_normals=True, export_apply=True,
    )
    for o in objs:
        mesh = o.data
        bpy.data.objects.remove(o)
        bpy.data.meshes.remove(mesh)


def main():
    preset_path, trees_path, out, only = args()
    with open(preset_path, encoding="utf-8") as f:
        preset = json.load(f)
    with open(trees_path, encoding="utf-8") as f:
        defs = {t["id"]: t for t in json.load(f)["trees"]}
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o)
    os.makedirs(out, exist_ok=True)
    bb = preset["billboard"]
    cell_of = cells(preset, defs)
    if len(cell_of) > bb["grid"] ** 2:
        raise ValueError(f"{len(cell_of)} models do not fit a {bb['grid']} x {bb['grid']} billboard atlas")
    manifest_path = os.path.join(out, f"{preset['category']}_models.json")
    manifest = {"models": {}}
    if only and os.path.exists(manifest_path):
        with open(manifest_path, encoding="utf-8") as f:
            manifest = json.load(f)
    manifest.update({"grid": bb["grid"], "fill": bb["fill"]})
    for model in preset["models"]:
        if only and model["id"] != only:
            continue
        tree = defs[model["id"]]
        sp = shape_for(preset, model, tree)
        budgets = preset["budgets"][tree["size"]]
        for n in range(1, tree["variants"] + 1):
            rnd = random.Random(f"{model['id']}:{model['seed']}:{n}")
            branches = skeleton(rnd, tree, sp)
            cl = []
            if "crown" in sp:
                cl = CROWNS[sp["crown"]["kind"]](rnd, branches, tree, sp)
            else:
                fit(branches, tree, sp)
            name = f"{preset['category']}_{model['id']}_{n}"
            objs, counts = [], []
            for k, tier_name in enumerate(TIERS):
                surfaces = build_tier(rnd, branches, cl, sp["tiers"][k], budgets[k], tree, sp, k)
                if k == 0:
                    side, bottom = billboard_frame(surfaces, bb["fill"])
                objs.append(to_object(f"{name}_{tier_name}", surfaces))
                counts.append(f"{tier_name} " + "+".join(str(x.tris()) for x in surfaces))
            objs.append(to_object(f"{name}_t3", [billboard_quad(side, bottom, cell_of[name], bb["grid"])], ("billboard",)))
            manifest["models"][name] = {
                "cell": cell_of[name], "side_m": round(side, 4), "bottom_m": round(bottom, 4),
                "bark_set": sp.get("bark_set"), "leaf_set": sp.get("leaf_set") if cl else None,
            }
            export(objs, os.path.join(out, name + ".glb"))
            print(f"trees: wrote {name}.glb ({', '.join(counts)} triangles per surface; billboard cell {cell_of[name]})")
    with open(manifest_path, "w", encoding="ascii") as f:
        f.write(json.dumps(manifest, indent=1, sort_keys=True) + "\n")


if __name__ == "__main__":  # Blender runs the file as a script
    main()
