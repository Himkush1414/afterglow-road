"""Gradient noise: range, slopes, crops, and that no lattice shows."""
import unittest

import numpy as np

from tools.worldgen import noise, stages  # noqa: F401  (stages: the kind switch)
from tools.worldgen.grid import Grid
from tools.worldgen.tests.sample import run, sketch


def lattice_share(h, step):
    """How much more often slopes point along the axes than between them: 1
    when no direction is favoured."""
    dz, dx = np.gradient(h, step)
    steep = np.hypot(dx, dz)
    a = np.abs(((np.degrees(np.arctan2(dz, dx)) + 45.0) % 90.0) - 45.0)  # 0 on an axis, 45 between two
    keep = steep > np.median(steep)
    return (a[keep] < 15.0).mean() / (a[keep] > 30.0).mean()


class GradientNoiseTest(unittest.TestCase):
    def setUp(self):
        g = Grid(1000.0, 5000.0, 4.0, 400, 400)
        self.x, self.z = g.coords()

    def test_range_and_seed(self):
        v, _, _ = noise.gradient2(self.x, self.z, 90.0, 3)
        self.assertLess(np.abs(v).max(), 1.2)
        self.assertGreater(np.abs(v).max(), 0.7)
        self.assertLess(abs(v.mean()), 0.05)
        self.assertFalse(np.allclose(v, noise.gradient2(self.x, self.z, 90.0, 4)[0]))

    def test_slopes_are_those_of_the_value(self):
        e = 1e-3
        for k, (v, dx, dz) in enumerate(noise.octaves(self.x, self.z, 120.0, 5, 3)):
            ahead = list(noise.octaves(self.x + e, self.z, 120.0, 5, 3))[k][0]
            down = list(noise.octaves(self.x, self.z + e, 120.0, 5, 3))[k][0]
            np.testing.assert_allclose((ahead - v) / e, dx, atol=1e-4)
            np.testing.assert_allclose((down - v) / e, dz, atol=1e-4)

    def test_a_crop_has_the_same_values(self):
        for f in (noise.smooth_fbm, noise.smooth_ridged):
            whole = f(self.x, self.z, 300.0, 9)
            part = f(self.x[50:90, 20:70], self.z[50:90, 20:70], 300.0, 9)
            np.testing.assert_array_equal(whole[50:90, 20:70], part)

    def test_no_direction_is_favoured(self):
        smooth = lattice_share(noise.smooth_fbm(self.x, self.z, 300.0, 1, 4), 4.0)
        old = lattice_share(noise.fbm(self.x, self.z, 300.0, 1, 4), 4.0)
        self.assertGreater(old, 1.3, "control: value noise shows its squares")
        self.assertLess(abs(smooth - 1.0), 0.15, f"gradient noise: {smooth:.2f}")

    def test_ridges_are_narrow(self):
        r = noise.smooth_ridged(self.x, self.z, 300.0, 2)
        self.assertGreaterEqual(r.min(), 0.0)
        self.assertLessEqual(r.max(), 1.0)
        self.assertLess(np.median(r), 0.5 * r.max(), "more low ground than crests")

    def test_the_sketch_chooses_the_kind(self):
        sk = sketch()
        g = Grid.crop(800, 1000, 64, 4)
        before = run(sk, g, 1, until="noise").layers["noise"]
        sk["noise"]["kind"] = "gradient"
        after = run(sk, g, 1, until="noise").layers["noise"]
        self.assertFalse(np.allclose(before, after))


class StripTest(unittest.TestCase):
    def test_large_grids_in_strips_have_the_same_values(self):
        x, z = np.meshgrid(np.arange(900) * 2.0, np.arange(700) * 2.0)
        self.assertGreater(x.size, noise.STRIP)
        for fn in (noise.fbm, noise.ridged, noise.smooth_fbm, noise.smooth_ridged):
            whole = fn.__wrapped__(x, z, 300.0, 5, 3)
            np.testing.assert_array_equal(fn(x, z, 300.0, 5, 3), whole, fn.__name__)


if __name__ == "__main__":
    unittest.main()
