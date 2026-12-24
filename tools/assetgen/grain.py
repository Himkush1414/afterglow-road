"""The grain of sawn and split wood: a seamless texture and where it lies on a
part of a model.

  python -m tools.assetgen.grain --out <wood_grain.png> [--seed N]

The texture spans LONG_M along the grain (x) and WIDE_M across it (y). It is
near white and only darkens: year lines that wander and bend round a few
knots, and short pores. The colour of the wood comes from the model. Without
a call to a random source of the system, a seed always gives the same file.
"""
import argparse
import math
import sys

SIZE = 512
LONG_M = 1.5
WIDE_M = 0.5
YEARS = 17  # year lines across the texture
KNOTS = 2
DARK = (0.60, 0.49, 0.40)
# On a sawn end the fibres are seen from their tips: dots, not lines.
END_SCALE = 6.0
END = 0.8
# Metres of bark across its texture on a thick log; it always fits round.
BARK_M = 0.55


def grain_axis(part):
    """0, 1 or 2: the axis of a part along which its grain runs."""
    if part["shape"] != "box":
        return 1
    return max(range(3), key=lambda i: part["size"][i])


def coords(point, normal, axis, offset):
    """Texture coordinates of a corner of a face with `normal`; both in the
    part's own frame, in metres. `offset` moves the texture (one per part)."""
    a, b = [i for i in range(3) if i != axis]
    if abs(normal[axis]) > END:
        return (point[a] * END_SCALE / LONG_M + offset[0], point[b] / WIDE_M + offset[1])
    # the wider side of the part that the face shows, each side with its own lines
    side, across = (a, b) if abs(normal[a]) > abs(normal[b]) else (b, a)
    turn = 0.37 * side + (0.19 if normal[side] < 0 else 0.0)
    return (point[axis] / LONG_M + offset[0], point[across] / WIDE_M + offset[1] + turn)


def bark_coords(point, centre, normal, radius, start):
    """Texture coordinates on the bark of a round part along Y: `point` is a
    corner of a face with `centre` and `normal`. The bark closes round the part
    and keeps its proportions, finer on thin wood."""
    times = max(1, round(2.0 * math.pi * radius / BARK_M))
    metres = 2.0 * math.pi * radius / times
    turn = math.atan2(normal[2], normal[0])
    aside = (point[2] - centre[2]) * math.cos(turn) - (point[0] - centre[0]) * math.sin(turn)
    return (turn / (2.0 * math.pi) * times + aside / metres + start[0], point[1] / metres + start[1])


def offset(seed):
    """Where the texture starts on part number `seed`: well spread."""
    return (seed * 0.618034 % 1.0, seed * 0.754878 % 1.0)


def texture(size=SIZE, seed=7):
    """size x size x 3 floats 0..1 that repeat without a seam."""
    import numpy as np

    rng = np.random.default_rng(seed)
    freq = np.fft.fftfreq(size, 1.0 / size)
    fy, fx = np.meshgrid(freq, freq, indexing="ij")

    def noise(along, across):
        """Smooth noise with about so many waves each way, -1..1."""
        wanted = np.exp(-((fx / along) ** 2) - (fy / across) ** 2)
        wanted[0, 0] = 0.0
        x = np.fft.ifft2(np.fft.fft2(rng.standard_normal((size, size))) * wanted).real
        return x / np.abs(x).max()

    at = np.arange(size) / size
    y, x = np.meshgrid(at, at, indexing="ij")
    bent = y.copy()
    dark = np.zeros((size, size))
    for _ in range(KNOTS):
        kx, ky, r = rng.random(), rng.random(), rng.uniform(0.012, 0.022)
        dx = (x - kx + 0.5) % 1.0 - 0.5
        dy = (y - ky + 0.5) % 1.0 - 0.5
        # lines part above and below a knot and close again along the grain
        bent -= 0.9 * dy * np.exp(-((dx / 0.07) ** 2) - (dy / 0.10) ** 2)
        d = np.hypot(dx * LONG_M / WIDE_M, dy) / r
        dark = np.maximum(dark, 0.75 * np.clip(1.6 - d, 0.0, 1.0) + 0.12 * (np.sin(d * 9) + 1) * (d < 1.4))
    years = bent * YEARS + 1.5 * noise(1.5, 2.5) + 0.25 * noise(4, 20)
    late = (years % 1.0) ** 3  # each line darkens slowly and ends sharply
    # soften the sharp end by about a pixel
    late = (late + np.roll(late, 1, 0) + np.roll(late, -1, 0)) / 3.0
    pores = np.clip(noise(7, 170) * 3.2 - 0.9, 0.0, 1.0)
    fibre = 0.5 + 0.5 * noise(3, 90)
    tone = 0.42 * late * (0.7 + 0.3 * noise(2, 6)) + 0.35 * pores + 0.16 * fibre + 0.10 * (0.5 + 0.5 * noise(2, 2))
    tone = np.clip(np.maximum(tone, dark), 0.0, 1.0)[..., None]
    return 1.0 + (np.array(DARK) - 1.0) * tone


def main(argv=None):
    import numpy as np
    from PIL import Image

    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--out", required=True)
    p.add_argument("--seed", type=int, default=7)
    a = p.parse_args(argv)
    x = texture(seed=a.seed)
    Image.fromarray(np.round(x * 255).astype("uint8")).save(a.out, optimize=True)
    print(f"grain: wrote {a.out}, mean {x.mean():.3f}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
