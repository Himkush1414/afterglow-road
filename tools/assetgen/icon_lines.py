"""Line icons from the flat item views of tools/assetgen/icons.py (22 §3
"Item icons", 18 §11 "single-weight line drawings"):

  python -m tools.assetgen.icon_lines --raw <dir> --out <dir> --size <px> --stroke <px> [--min-area <px>] [--colour #rrggbb]

For every <raw>/<stem>.png (RGBA, flat colours, alpha 0 or 255): regions
(4-connected pixels of one colour) smaller than --min-area raw pixels take
the colour of the neighbouring region they share the most border with (the
background only when they touch nothing else, so loose specks vanish);
lines then run along the silhouette and every boundary between colours,
--stroke output pixels wide. The result is reduced to --size by a box filter
(the raw size must be a multiple of it) and written to <out>/<stem>.png in
--colour (default white) with the line coverage as alpha. Deterministic.
"""
import argparse
import glob
import os
from collections import deque

import numpy as np
from PIL import Image

BACKGROUND = -1
STEPS = ((0, 1), (1, 0), (0, -1), (-1, 0))


def labels(img):
    """RGBA uint8 -> int64 colour key per pixel, BACKGROUND where transparent."""
    rgb = img[..., :3].astype(np.int64)
    key = (rgb[..., 0] << 16) | (rgb[..., 1] << 8) | rgb[..., 2]
    return np.where(img[..., 3] >= 128, key, BACKGROUND)


def regions(lab):
    """[(pixels [(y, x)], label)] of the 4-connected regions, in scan order."""
    h, w = lab.shape
    seen = np.zeros(lab.shape, bool)
    out = []
    for y0 in range(h):
        for x0 in range(w):
            if seen[y0, x0] or lab[y0, x0] == BACKGROUND:
                continue
            key, pixels, queue = lab[y0, x0], [], deque([(y0, x0)])
            seen[y0, x0] = True
            while queue:
                y, x = queue.popleft()
                pixels.append((y, x))
                for dy, dx in STEPS:
                    ny, nx = y + dy, x + dx
                    if 0 <= ny < h and 0 <= nx < w and not seen[ny, nx] and lab[ny, nx] == key:
                        seen[ny, nx] = True
                        queue.append((ny, nx))
            out.append((pixels, key))
    return out


def merge_small(lab, min_area):
    """Copy of `lab` with every region under min_area pixels merged into its
    neighbour (smallest regions first; ties go to the lower colour key)."""
    lab = lab.copy()
    h, w = lab.shape
    small = [r for r in regions(lab) if len(r[0]) < min_area]
    for pixels, key in sorted(small, key=lambda r: len(r[0])):
        inside = set(pixels)
        border = {}
        for y, x in pixels:
            for dy, dx in STEPS:
                ny, nx = y + dy, x + dx
                if (ny, nx) in inside:
                    continue
                k = lab[ny, nx] if 0 <= ny < h and 0 <= nx < w else BACKGROUND
                border[k] = border.get(k, 0) + 1
        others = {k: n for k, n in border.items() if k not in (key, BACKGROUND)}
        target = min(others, key=lambda k: (-others[k], k)) if others else BACKGROUND
        ys, xs = zip(*pixels)
        lab[list(ys), list(xs)] = target
    return lab


def boundary(lab):
    """Pixels on either side of a change of label (silhouette included)."""
    edge = np.zeros(lab.shape, bool)
    dx = lab[:, 1:] != lab[:, :-1]
    dy = lab[1:, :] != lab[:-1, :]
    edge[:, 1:] |= dx
    edge[:, :-1] |= dx
    edge[1:, :] |= dy
    edge[:-1, :] |= dy
    return edge


def dilate(mask, radius):
    """`mask` grown by a disc of `radius` pixels."""
    r = int(np.ceil(radius))
    if r <= 0:
        return mask.copy()
    pad = np.pad(mask, r)
    out = np.zeros(mask.shape, bool)
    h, w = mask.shape
    for dy in range(-r, r + 1):
        for dx in range(-r, r + 1):
            if dx * dx + dy * dy <= radius * radius:
                out |= pad[r + dy : r + dy + h, r + dx : r + dx + w]
    return out


def line_icon(img, size, stroke, min_area=0, colour=(255, 255, 255)):
    """RGBA uint8 raw view -> RGBA uint8 icon of size x size."""
    n = img.shape[0]
    if img.shape[1] != n or n % size:
        raise ValueError(f"raw view {img.shape[1]}x{n} is not a square multiple of {size}")
    k = n // size
    lab = merge_small(labels(img), min_area)
    # the boundary band is 2 raw pixels wide; grow it to stroke * k
    lines = dilate(boundary(lab), (stroke * k - 2) / 2.0)
    alpha = lines.reshape(size, k, size, k).mean(axis=(1, 3))
    out = np.zeros((size, size, 4), np.uint8)
    out[..., :3] = colour
    out[..., 3] = np.round(alpha * 255).astype(np.uint8)
    return out


def main(argv=None):
    ap = argparse.ArgumentParser(description="line icons from flat item views")
    ap.add_argument("--raw", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--size", type=int, required=True)
    ap.add_argument("--stroke", type=float, required=True)
    ap.add_argument("--min-area", type=int, default=0)
    ap.add_argument("--colour", default="#ffffff")
    a = ap.parse_args(argv)
    colour = tuple(int(a.colour[i : i + 2], 16) for i in (1, 3, 5))
    os.makedirs(a.out, exist_ok=True)
    files = sorted(glob.glob(os.path.join(a.raw, "*.png")))
    for path in files:
        img = np.array(Image.open(path).convert("RGBA"))
        icon = line_icon(img, a.size, a.stroke, a.min_area, colour)
        Image.fromarray(icon, "RGBA").save(os.path.join(a.out, os.path.basename(path)), optimize=False)
    print(f"icon_lines: wrote {len(files)} icons ({a.size} px, stroke {a.stroke} px)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
