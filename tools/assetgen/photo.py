"""Tileable material textures from photo sets (22 §2):

  python -m tools.assetgen.photo --preset <preset.json> --sources <dir> --out <dir>

A preset material names the images of one tileable CC0 photo set (relative to
--sources): "colour", "normal" (OpenGL, Y+), "rough", "height" and, when the
set has one, "ao". The photo's own light is taken out and its colour graded:
- "flatten": 0..1, how much of the broad light and dark areas (wider than
  "flatten_px") is evened out, so that a repeated tile shows no pattern;
- "mean": the mean albedo [r, g, b] (sRGB bytes) the result gets; without it
  the photo keeps its own;
- "saturation" and "contrast" (1 = as photographed);
- "roughness": [low, high] the roughness image is spread over;
- "normal_strength": factor on the slopes of the normal map (1 = as is).

Writes the same files as tools.assetgen.paint: <out>/hi/<category>_<name>_ah.png
(albedo sRGB + height in alpha) and _nra.png (normal x, normal y, roughness,
ambient occlusion), half size under <out>/lo/, and puts the materials with
their mean albedo into <out>/<category>.json: listed ones are replaced, new
ones added, the others kept. Output is deterministic.
"""
import argparse
import json
import os

import numpy as np
from PIL import Image

from tools.assetgen import paint

LUMA = np.array([0.2126, 0.7152, 0.0722])


def load(path, size, grey=False):
    """An image as floats in [0, 1], size x size, one or three channels."""
    if not os.path.isfile(path):
        raise ValueError(f"source file missing: {path}")
    with Image.open(path) as im:
        deep = im.mode.startswith("I") or im.mode == "F"
        if not deep:
            im = im.convert("L" if grey else "RGB")
        if im.size != (size, size):
            im = im.resize((size, size), Image.LANCZOS)
        a = np.asarray(im).astype(np.float64)
    a = a / (65535.0 if deep else 255.0)
    return a if grey or a.ndim == 3 else np.repeat(a[..., None], 3, axis=-1)


def flatten(rgb, amount, sigma):
    """Evens out light and dark areas wider than `sigma` pixels."""
    lum = rgb @ LUMA
    broad = np.maximum(paint.blur(lum, sigma), 1e-3)
    return rgb * ((lum.mean() / broad) ** amount)[..., None]


def grade(rgb, m):
    """Saturation, contrast and mean albedo of a linear colour image."""
    lum = (rgb @ LUMA)[..., None]
    rgb = lum + (rgb - lum) * float(m.get("saturation", 1.0))
    mean = rgb.mean(axis=(0, 1))
    rgb = np.maximum(mean + (rgb - mean) * float(m.get("contrast", 1.0)), 0.0)
    if "mean" in m:
        want = paint.srgb_to_linear(np.asarray(m["mean"], dtype=np.float64) / 255.0)
        for _ in range(3):  # clipping at white moves the mean a little
            rgb = np.clip(rgb * want / np.maximum(rgb.mean(axis=(0, 1)), 1e-4), 0.0, 1.0)
    return np.clip(rgb, 0.0, 1.0)


def spread(a, lo, hi):
    """`a` stretched so that its 1st and 99th percentile lie at lo and hi."""
    p0, p1 = np.percentile(a, [1.0, 99.0])
    return lo + (hi - lo) * np.clip((a - p0) / max(p1 - p0, 1e-6), 0.0, 1.0)


def develop(m, size, sources):
    """(albedo_height, normal_rough_ao) RGBA uint8 of one material."""
    at = {k: os.path.join(sources, m[k]) for k in ("colour", "normal", "rough", "height", "ao") if k in m}
    rgb = paint.srgb_to_linear(load(at["colour"], size))
    rgb = flatten(rgb, float(m.get("flatten", 0.8)), float(m.get("flatten_px", 96)) * size / 1024.0)
    albedo = paint.linear_to_srgb(grade(rgb, m))
    slope = (load(at["normal"], size)[..., :2] * 2.0 - 1.0) * float(m.get("normal_strength", 1.0))
    slope /= np.maximum(np.linalg.norm(slope, axis=-1, keepdims=True) / 0.95, 1.0)
    rough = spread(load(at["rough"], size, grey=True), *m.get("roughness", [0.75, 0.95]))
    height = spread(load(at["height"], size, grey=True), 0.0, 1.0)
    ao = load(at["ao"], size, grey=True) if "ao" in at else np.ones_like(rough)
    ah = np.dstack([albedo, height])
    nra = np.dstack([slope[..., 0] * 0.5 + 0.5, slope[..., 1] * 0.5 + 0.5, rough, ao])
    return paint._u8(ah), paint._u8(nra)


def write(preset, sources, out):
    category, size = preset["category"], preset["size"]
    path = os.path.join(out, f"{category}.json")
    manifest = {"category": category, "size": size, "materials": []}
    if os.path.isfile(path):
        with open(path, encoding="ascii") as f:
            manifest = json.load(f)
    for d in ("hi", "lo"):
        os.makedirs(os.path.join(out, d), exist_ok=True)
    listed = {m["name"]: m for m in manifest["materials"]}
    for m in preset["materials"]:
        ah, nra = develop(m, size, sources)
        for name, img in (("ah", ah), ("nra", nra)):
            base = f"{category}_{m['name']}_{name}.png"
            Image.fromarray(img, "RGBA").save(os.path.join(out, "hi", base), optimize=False)
            Image.fromarray(paint.half(img), "RGBA").save(os.path.join(out, "lo", base), optimize=False)
        listed.setdefault(m["name"], {"name": m["name"]})["mean_albedo"] = paint.mean_albedo(ah)
    manifest["materials"] = list(listed.values())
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
    done = {m["name"] for m in preset["materials"]}
    for m in write(preset, args.sources, args.out)["materials"]:
        if m["name"] in done:
            print(f"{m['name']}: mean albedo {m['mean_albedo']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
