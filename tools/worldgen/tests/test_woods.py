"""Lanes, glades and open places in the woods."""
import unittest

import numpy as np

from tools.worldgen import woods

AT = np.arange(0.0, 3000.0, 12.0)
X, Z = np.meshgrid(AT, AT)


def cfg(**change):
    return {"edge_m": 8, "lone": 0.02, **change}


def go(**change):
    return woods.share(X, Z, cfg(**change), 7, 3000.0)


class WoodsTest(unittest.TestCase):
    def test_closed_without_openings(self):
        self.assertTrue((go() == 1.0).all())

    def test_lanes_open_a_part_and_leave_single_trees(self):
        a = go(lanes=[{"every_m": 220, "width_m": [20, 50]}])
        self.assertAlmostEqual(a.min(), 0.02)
        self.assertEqual(a.max(), 1.0)
        self.assertTrue(0.1 < (a < 0.5).mean() < 0.45, (a < 0.5).mean())
        wide = go(lanes=[{"every_m": 220, "width_m": [50, 90]}])
        self.assertGreater((wide < 0.5).mean(), (a < 0.5).mean() * 1.4)

    def test_lanes_go_far(self):
        # from most spots an opening lies within the distance between lanes
        a = go(lanes=[{"every_m": 220, "width_m": [20, 50]}]) < 0.5
        near = 0
        for j in range(30, 220, 20):
            for i in range(30, 220, 20):
                near += a[j - 18 : j + 19, i - 18 : i + 19].any()
        self.assertGreater(near / 100, 0.9)

    def test_runs_close_some(self):
        lane = {"every_m": 220, "width_m": [20, 50]}
        full, part = go(lanes=[lane]) < 0.5, go(lanes=[dict(lane, runs=0.5)]) < 0.5
        self.assertTrue((part <= full).all(), "never opens more")
        self.assertTrue(0.3 < part.sum() / full.sum() < 0.8, part.sum() / full.sum())

    def test_glades_take_their_share(self):
        a = go(glades={"size_m": 150, "share": 0.12})
        self.assertAlmostEqual((a <= 0.02).mean(), 0.12, delta=0.02)

    def test_open_places_are_empty(self):
        a = go(open=[{"x": 1500, "z": 1500, "r_m": 100, "edge_m": 40}])
        r = np.hypot(X - 1500, Z - 1500)
        self.assertTrue((a[r < 100] == 0.0).all())
        self.assertTrue((a[r > 140] == 1.0).all())

    def test_a_crop_is_the_same(self):
        c = cfg(lanes=[{"every_m": 220, "width_m": [20, 50], "runs": 0.7}], glades={"size_m": 150, "share": 0.1})
        full = woods.share(X, Z, c, 7, 3000.0)
        crop = woods.share(X[50:90, 40:80], Z[50:90, 40:80], c, 7, 3000.0)
        self.assertTrue((full[50:90, 40:80] == crop).all())


if __name__ == "__main__":
    unittest.main()
