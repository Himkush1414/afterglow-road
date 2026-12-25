"""Leaf-card atlases built from photographed leaves (22 §1.1 foliage):

  python -m tools.assetgen.sprays --preset <preset.json> --sources <dir> --out <dir>

An atlas names one CC0 photo sheet of loose leaves or sprigs ("colour",
"opacity", "normal" (OpenGL), relative to --sources; "base": the side of the
sheet the stalks point to, "bottom", "left" or "right"). The leaves are cut
out of the sheet and set along drawn twigs, so that every cell of the grid x
grid atlas holds one spray: a stem rising from the middle of the bottom edge,
side twigs left and right of it in turn, leaves in turn along both. Leaves
further back are darker. Numbers per atlas: "side_twigs", "leaves" (per twig),
"leaf_px" (length in an atlas of 1024), "leaf_deg" (angle from the twig),
"twig_deg", "reach" (length of the lowest side twigs as a share of the cell),
"sub_twigs" (small twigs on each side twig that carry its leaves, none
without), "mean" (albedo, sRGB bytes), "saturation", "roughness".

Writes the same files as tools.assetgen.leaves: <category>_<name>_ca.png
(colour + coverage), _nra.png, half size under lo/, and its entry in
<category>_leaves.json (others are kept). Output is deterministic.
"""
import argparse
import json
import math
import os

import numpy as np
from PIL import Image, ImageDraw

from tools.assetgen import leaves, paint, photo

TWIG = np.array([0.085, 0.06, 0.04])  # linear
WORK = 160  # length in pixels of a cut-out leaf


def pieces(mask):
    """Bounding boxes (x0, y0, x1, y1) of the connected parts of a boolean
    image, largest first, specks left out."""
    todo = mask.copy()
    out = []
    height, width = mask.shape
    for y, x in np.argwhere(mask):
        if not todo[y, x]:
            continue
        todo[y, x] = False
        stack, box, count = [(y, x)], [x, y, x + 1, y + 1], 0
        while stack:
            cy, cx = stack.pop()
            count += 1
            box = [min(box[0], cx), min(box[1], cy), max(box[2], cx + 1), max(box[3], cy + 1)]
            for ny, nx in ((cy - 1, cx), (cy + 1, cx), (cy, cx - 1), (cy, cx + 1)):
                if 0 <= ny < height and 0 <= nx < width and todo[ny, nx]:
                    todo[ny, nx] = False
                    stack.append((ny, nx))
        out.append((count, tuple(box)))
    out.sort(reverse=True)
    return [box for count, box in out if count > 0.15 * out[0][0]]


def cut_out(a, sources):
    """The sheet's leaves as RGBA + normal images, stalk at the left, tip at
    the right, WORK pixels long: a list of (rgba float, normal xy float)."""
    size = 1024
    rgb = photo.load(os.path.join(sources, a["colour"]), size)
    alpha = photo.load(os.path.join(sources, a["opacity"]), size, grey=True)
    normal = photo.load(os.path.join(sources, a["normal"]), size)
    step = 8
    small = alpha[:: step, :: step] > 0.5
    turn = {"left": 0, "bottom": -90, "right": 180}[a["base"]]
    out = []
    for box in pieces(small):
        x0, y0, x1, y1 = (max(0, box[0] * step - step), max(0, box[1] * step - step), box[2] * step + step, box[3] * step + step)
        sheet = np.dstack([rgb, alpha, normal[..., :2]])[y0:y1, x0:x1]
        planes = []
        for k in range(6):
            fill = 0.5 if k >= 4 else 0.0
            im = Image.fromarray(sheet[..., k].astype(np.float32), "F")
            planes.append(im.rotate(turn, expand=True, fillcolor=fill, resample=Image.BILINEAR))
        w, h = planes[0].size
        height = max(8, int(round(WORK * h / w)))
        planes = [np.asarray(p.resize((WORK, height), Image.LANCZOS)) for p in planes]
        nx, ny = planes[4] * 2 - 1, planes[5] * 2 - 1
        c, s = math.cos(math.radians(turn)), math.sin(math.radians(turn))
        out.append((np.clip(np.dstack(planes[:4]), 0, 1), np.dstack([nx * c - ny * s, nx * s + ny * c])))
    return out


def place(canvas, leaf, at, angle, length, shade):
    """Draws a cut-out leaf with its stalk at `at` (pixels, y down), pointing
    along `angle` (radians, y up), `length` pixels long."""
    rgba, normal = leaf
    h, w = rgba.shape[:2]
    scale = length / w
    half = int(math.ceil(math.hypot(length, h * scale))) + 2
    x0, y0 = int(at[0]) - half, int(at[1]) - half
    ys, xs = np.mgrid[0 : 2 * half, 0 : 2 * half].astype(np.float64)
    dx, dy = xs + x0 + 0.5 - at[0], ys + y0 + 0.5 - at[1]
    c, s = math.cos(angle), math.sin(angle)
    u = (dx * c - dy * s) / scale
    v = (dx * s + dy * c) / scale + h * 0.5
    inside = (u >= 0) & (u < w - 1) & (v >= 0) & (v < h - 1)
    gx, gy = xs.astype(int) + x0, ys.astype(int) + y0
    inside &= (gx >= 0) & (gy >= 0) & (gx < canvas.shape[1]) & (gy < canvas.shape[0])
    iu, iv = u[inside].astype(int), v[inside].astype(int)
    # several source texels per pixel: average a small block
    block = max(1, int(round(0.5 / scale)))
    src = np.zeros((iu.size, 6))
    for oy in range(block):
        for ox in range(block):
            yy, xx = np.minimum(iv + oy, h - 1), np.minimum(iu + ox, w - 1)
            a = rgba[yy, xx, 3:4]
            src[:, :3] += rgba[yy, xx, :3] * a
            src[:, 3:4] += a
            src[:, 4:6] += normal[yy, xx] * a
    weight = np.maximum(src[:, 3:4], 1e-6)
    colour, bend, alpha = src[:, :3] / weight, src[:, 4:6] / weight, np.clip(src[:, 3] / block**2, 0, 1)
    dst = canvas[gy[inside], gx[inside]]
    k = alpha[:, None]
    nx, ny = bend[:, 0] * c - bend[:, 1] * s, bend[:, 0] * s + bend[:, 1] * c
    dst[:, :3] = dst[:, :3] * (1 - k) + colour * shade * k
    dst[:, 3] = np.maximum(dst[:, 3], alpha)
    dst[:, 4:6] = dst[:, 4:6] * (1 - k) + np.stack([nx, ny], axis=1) * k
    dst[:, 6] = dst[:, 6] * (1 - alpha) + shade * alpha
    canvas[gy[inside], gx[inside]] = dst


def branch_out(rng, twig, a, n):
    """The small twigs along a side twig, left and right in turn, shorter
    towards its end; the last goes on where it ends."""
    count = a["sub_twigs"]
    out = []
    for i in range(count):
        t = 0.12 + 0.88 * (i + rng.uniform(0.2, 0.8)) / count
        k = min(len(twig) - 2, int(t * (len(twig) - 1)))
        (x0, y0), (x1, y1) = twig[k], twig[k + 1]
        side = 1 if i % 2 else -1
        ang = math.atan2(y0 - y1, x1 - x0) + (0.0 if i == count - 1 else side * math.radians(a["twig_deg"] * rng.uniform(0.6, 1.1)))
        length = n * a["reach"] * a.get("sub_reach", 0.4) * (1.0 - 0.5 * t) * rng.uniform(0.8, 1.2)
        curve = rng.uniform(-0.4, 0.4)
        out.append([(x0 + math.cos(ang + curve * q) * length * q, y0 - math.sin(ang + curve * q) * length * q) for q in np.linspace(0, 1, 6)])
    return out


def spray(rng, n, a, cut):
    """One cell, n x n: planes linear r, g, b, alpha, normal x, y, openness."""
    lp = a["leaf_px"] * n / 512.0
    wide = math.radians(a["leaf_deg"])
    stem_len = n * a.get("stem", 0.8)
    bend = rng.uniform(-0.25, 0.25)
    points = []
    for t in np.linspace(0.0, 1.0, 24):
        points.append((n * 0.5 + math.sin(bend * t * 2) * stem_len * t * 0.4, n * 0.985 - stem_len * t))
    twigs = [points]
    count = a["side_twigs"]
    for i in range(count):
        t = 0.08 + 0.8 * (i + rng.uniform(0.2, 0.8)) / count
        x, y = points[int(t * 23)]
        side = 1 if i % 2 else -1
        ang = math.pi / 2 - side * math.radians(a["twig_deg"] * rng.uniform(0.8, 1.2))
        length = n * a["reach"] * (1.0 - 0.55 * t) * rng.uniform(0.85, 1.1)
        curve = side * rng.uniform(0.1, 0.5)
        twigs.append([(x + math.cos(ang + curve * q) * length * q, y - math.sin(ang + curve * q) * length * q) for q in np.linspace(0, 1, 12)])
    bearing = twigs
    if a.get("sub_twigs"):
        bearing = [points] + [b for twig in twigs[1:] for b in branch_out(rng, twig, a, n)]
        twigs = twigs + bearing[1:]
    canvas = np.zeros((n, n, 7))
    canvas[..., 6] = 1.0
    lines = Image.new("L", (n * 2, n * 2), 0)
    pen = ImageDraw.Draw(lines)
    for i, twig in enumerate(twigs):
        pen.line([(x * 2, y * 2) for x, y in twig], fill=255, width=max(2, int(round((5 if i == 0 else 3 if i <= count else 1.5) * n / 512.0 * 2))))
    line = np.asarray(lines.resize((n, n), Image.BOX)).astype(np.float64) / 255.0
    canvas[..., :3] = TWIG
    canvas[..., 3] = line
    jobs = []
    for twig in bearing:
        for j in range(a["leaves"]):
            t = 0.18 + 0.82 * (j + rng.uniform(0.0, 0.6)) / a["leaves"]
            k = min(len(twig) - 2, int(t * (len(twig) - 1)))
            (x0, y0), (x1, y1) = twig[k], twig[k + 1]
            f = t * (len(twig) - 1) - k
            along = math.atan2(y0 - y1, x1 - x0)
            side = 1 if j % 2 else -1
            last = j == a["leaves"] - 1
            ang = along + (0 if last else side * wide * rng.uniform(0.6, 1.25))
            jobs.append((rng.random(), (x0 + (x1 - x0) * f, y0 + (y1 - y0) * f), ang, lp * rng.uniform(0.7, 1.12)))
    jobs.sort(key=lambda job: job[0])
    margin = 3.0
    for z, at, ang, length in jobs:
        tip = (at[0] + math.cos(ang) * length, at[1] - math.sin(ang) * length)
        room = min(tip[0] - margin, n - margin - tip[0], tip[1] - margin, n - margin - tip[1])
        if room < length * 0.2:
            continue
        place(canvas, cut[rng.integers(len(cut))], at, ang, length, 0.55 + 0.45 * z)
    edge = 2
    for sl in (np.s_[:edge], np.s_[:, :edge], np.s_[:, n - edge :]):
        canvas[sl][..., 3] = 0.0
    return canvas


def atlas(a, size, sources):
    """(colour_alpha, normal_rough_ao) RGBA uint8 of one atlas."""
    rng = np.random.default_rng(a["seed"])
    cut = [(np.dstack([paint.srgb_to_linear(c[..., :3]), c[..., 3]]), n) for c, n in cut_out(a, sources)]
    g = a["grid"]
    n = size // g
    whole = np.zeros((size, size, 7))
    for row in range(g):
        for col in range(g):
            whole[row * n : (row + 1) * n, col * n : (col + 1) * n] = spray(rng, n, a, cut)
    alpha = whole[..., 3]
    on = alpha > 0.5
    rgb = whole[..., :3]
    grey = (rgb @ photo.LUMA)[..., None]
    rgb = np.clip(grey + (rgb - grey) * float(a.get("saturation", 1.0)), 0.0, 1.0)
    want = paint.srgb_to_linear(np.asarray(a["mean"], dtype=np.float64) / 255.0)
    rgb = np.clip(rgb * want / np.maximum(rgb[on].mean(axis=0), 1e-4), 0.0, 1.0)
    rgb = leaves.bleed(rgb, alpha, 8)
    lo, hi = a.get("roughness", [0.6, 0.8])
    bend = np.clip(whole[..., 4:6] * float(a.get("normal_strength", 1.0)), -0.9, 0.9)
    ca = np.dstack([paint.linear_to_srgb(rgb), alpha])
    nra = np.dstack([bend[..., 0] * 0.5 + 0.5, bend[..., 1] * 0.5 + 0.5, hi - (hi - lo) * whole[..., 6], whole[..., 6]])
    return paint._u8(ca), paint._u8(nra)


def write(preset, sources, out):
    category, size = preset["category"], preset["size"]
    path = os.path.join(out, f"{category}_leaves.json")
    manifest = {"category": category, "size": size, "atlases": []}
    if os.path.isfile(path):
        with open(path, encoding="ascii") as f:
            manifest = json.load(f)
    for d in ("hi", "lo"):
        os.makedirs(os.path.join(out, d), exist_ok=True)
    listed = {a["name"]: a for a in manifest["atlases"]}
    for a in preset["atlases"]:
        ca, nra = atlas(a, size, sources)
        for name, img in (("ca", ca), ("nra", nra)):
            base = f"{category}_{a['name']}_{name}.png"
            Image.fromarray(img, "RGBA").save(os.path.join(out, "hi", base), optimize=False)
            Image.fromarray(paint.half(img), "RGBA").save(os.path.join(out, "lo", base), optimize=False)
        listed[a["name"]] = {"name": a["name"], "grid": a["grid"], "mean_albedo": leaves.mean_opaque_albedo(ca)}
        print(f"{a['name']}: {(ca[..., 3] > 127).mean() * 100:.0f} % covered, mean albedo {listed[a['name']]['mean_albedo']}")
    manifest["atlases"] = list(listed.values())
    with open(path, "w", encoding="ascii") as f:
        f.write(json.dumps(manifest, indent=1) + "\n")
    return manifest


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--preset", required=True)
    ap.add_argument("--sources", required=True)
    ap.add_argument("--out", required=True)
    args = ap.parse_args(argv)
    with open(args.preset, encoding="utf-8") as f:
        preset = json.load(f)
    write(preset, args.sources, args.out)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
