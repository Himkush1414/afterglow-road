"""Ridges, clefts and bowls of the base terrain."""
import copy
import unittest

import numpy as np

from tools.worldgen import massif, stages
from tools.worldgen.tests.sample import SAMPLE

RIDGE = {
    "id": "r", "points": [[1000, 1800, 100], [1000, 1000, 100], [1000, 200, 100]],
    "left_m": 300, "right_m": 600, "sharp": 1.3, "round_m": 0,
    "wind_m": 0, "wind_size_m": 500, "rough": 0, "rough_m": 300, "crest": 0, "crest_m": 200,
}
CLEFT = {"id": "c", "points": [[400, 1000, 20], [1600, 1000, 30]], "width_m": [10, 30], "wall": 2.5, "deep_m": 40, "ledge_m": 4, "wind_m": 0}
BOWL = {"id": "b", "x": 1000, "z": 1000, "r_m": 200, "floor_y": 50, "rim_m": 20, "slope_m": 100, "reach_m": 200, "ragged_m": 0}


def at(*v):
    return np.array(v, dtype=np.float64)


class MassifTest(unittest.TestCase):
    def test_nothing_without_the_blocks(self):
        x, z = np.meshgrid(at(0, 700, 2000), at(5, 900))
        self.assertFalse(massif.ridges(x, z, SAMPLE, 1).any())
        self.assertIs(massif.cuts(x, x, z, SAMPLE, 1), x)

    def test_ridge_profile_and_sides(self):
        # the line runs north: its right side is the east
        h = massif.ridge(at(1000, 1000 - 299, 1000 - 301, 1000 + 301, 1000 + 601), np.full(5, 1000.0), RIDGE, 1)
        self.assertAlmostEqual(h[0], 100.0, places=6)
        self.assertGreater(h[1], 0.0)
        self.assertEqual(h[2], 0.0)
        self.assertGreater(h[3], 10.0)
        self.assertEqual(h[4], 0.0)

    def test_a_low_point_is_a_pass(self):
        r = dict(RIDGE, points=[[1000, 1800, 100], [1000, 1000, 5], [1000, 200, 100]])
        h = massif.ridge(np.full(3, 1000.0), at(1600, 1000, 400), r, 1)
        self.assertLess(h[1], 6.0)
        self.assertGreater(min(h[0], h[2]), 60.0)

    def test_rounded_back_keeps_the_height(self):
        near = at(1000, 1010)
        keen = massif.ridge(near, np.full(2, 1000.0), RIDGE, 1)
        flat = massif.ridge(near, np.full(2, 1000.0), dict(RIDGE, round_m=60), 1)
        self.assertAlmostEqual(flat[0], 100.0, places=6)
        self.assertLess(flat[0] - flat[1], keen[0] - keen[1])

    def test_table_and_direct_values_agree(self):
        sk = dict(copy.deepcopy(SAMPLE), ridges=[dict(RIDGE, round_m=60, rough=0.3, wind_m=60)])
        x, z = np.meshgrid(np.arange(100.0, 1900.0, 37.0), np.arange(100.0, 1900.0, 41.0))
        a, b = massif.ridges(x, z, sk, 3), massif.ridges_at(x, z, sk["ridges"], 3)
        self.assertLess(np.abs(a - b).max(), 4.0)
        # a crop reads the same values as the full map
        self.assertTrue((massif.ridges(x[5:9, 4:7], z[5:9, 4:7], sk, 3) == a[5:9, 4:7]).all())
        # and far outside the map the ridges go on
        self.assertEqual(massif.ridges(at(-3000), at(100), sk, 3)[0], 0.0)

    def test_two_ridges_do_not_add_up(self):
        both = massif.ridges_at(at(1000), at(1000), [RIDGE, dict(RIDGE)], 1)[0]
        self.assertGreater(both, 100.0)
        self.assertLess(both, 130.0)

    def test_water_opens_a_gap(self):
        sk = dict(copy.deepcopy(SAMPLE), ridges=[RIDGE], ridge_gaps={"near_m": 20, "far_m": 200, "low": 0.1})
        sk["lines"] = [{"id": "w", "kind": "stream", "points": [[400, 1000], [1600, 1000]]}]
        h = massif.ridges(np.full(2, 1000.0), at(1000, 1500), sk, 1)
        self.assertLess(h[0], 20.0)
        self.assertGreater(h[1], 80.0)

    def test_cleft(self):
        z = at(1000, 1003, 1060, 1200)
        h = massif.cleft(np.full(4, 90.0), np.full(4, 1000.0), z, CLEFT, 1)
        self.assertAlmostEqual(h[0], 25.0, delta=0.5)
        self.assertLess(h[1], 27.0)
        self.assertEqual(h[2], 90.0)
        self.assertEqual(h[3], 90.0)
        low = massif.cleft(np.full(4, 10.0), np.full(4, 1000.0), z, CLEFT, 1)
        self.assertTrue((low == 10.0).all(), "never raises the ground")

    def test_bowl(self):
        h = massif.bowl(np.full(4, 60.0), at(1000, 1190, 1300, 1501), np.full(4, 1000.0), BOWL, 1)
        self.assertTrue(np.allclose(h, [50.0, 50.0, 70.0, 60.0]))

    def test_mesa(self):
        m = {"id": "m", "x": 1000, "z": 1000, "r_m": 10, "top_y": 40, "wall": 2.5, "ramp": 0.4, "ramp_deg": 90, "ragged_m": 0}
        h = massif.mesa(np.full(5, 28.0), at(1000, 1008, 1020, 986, 1200), np.full(5, 1000.0), m, 1)
        self.assertTrue(np.allclose(h, [40.0, 40.0, 36.0, 30.0, 28.0]), h)  # east is the ramp, west the wall
        high = massif.mesa(np.full(2, 90.0), at(1000, 1008), np.full(2, 1000.0), m, 1)
        self.assertTrue((high == 90.0).all(), "never lowers the ground")

    def test_a_mesa_above_water_waits_for_the_water(self):
        m = {"id": "m", "x": 1000, "z": 1000, "r_m": 10, "top_y": 40, "wall": 2.5, "ramp": 0.4, "ramp_deg": 90, "ragged_m": 0}
        sk = {"mesas": [dict(m, above_water=True), dict(m, x=2000)]}
        x, z, low = at(1000, 2000), np.full(2, 1000.0), np.full(2, 5.0)
        self.assertEqual(massif.cuts(low, x, z, sk, 1).tolist(), [5.0, 40.0], "only the one on land")
        self.assertEqual(massif.headlands(low, x, z, sk, 1).tolist(), [40.0, 5.0], "only the one in the water")
        self.assertEqual(massif.ledges(low, x, z, {"mesas": [dict(m, ledge=True), dict(m, x=2000)]}, 1).tolist(), [40.0, 5.0], "only the ledge")

    def test_part_of_the_base_terrain(self):
        sk = dict(copy.deepcopy(SAMPLE), bowls=[BOWL])
        self.assertAlmostEqual(float(stages.macro(at(1000), at(1000), sk, 11, True)[0]), 50.0, places=6)


if __name__ == "__main__":
    unittest.main()
