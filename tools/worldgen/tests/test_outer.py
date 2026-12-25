"""Stage 12a: the outer ring heights and file."""
import copy
import unittest

import numpy as np

from tools.worldgen import files, outer, stages
from tools.worldgen.tests.sample import sketch


class OuterRingTest(unittest.TestCase):
    def test_grid_lines_and_layout(self):
        sk = sketch()
        a = outer.axis(sk)
        self.assertEqual(a.size, 33)
        self.assertEqual((a[0], a[-1]), (-1024.0, 3072.0))
        self.assertIn(0.0, a)
        self.assertIn(2048.0, a)
        self.assertEqual(outer.check_layout(sk), [])
        bad = copy.deepcopy(sk)
        bad["outer"]["range"] = [-1000.0, 3096.0]
        self.assertEqual(len(outer.check_layout(bad)), 2, "map edges off the grid")
        bad["outer"]["cells"] = 31
        self.assertEqual(len(outer.check_layout(bad)), 3, "range not cells x cell_m")

    def test_heights_continue_the_macro_terrain(self):
        sk = sketch()
        a = outer.axis(sk)
        x, z = np.meshgrid(a, a)
        h = outer.heights(sk)
        want = stages.macro(x, z, sk, sk["world_seed"], True) + stages.scarp(x, z, sk["scarp"], sk["size_m"])
        far = np.hypot(x - 1000.0, z + 600.0) >= 800.0  # beyond the backdrop bump
        np.testing.assert_allclose(h[far], want[far])
        d = float(np.hypot(x[0, 16] - 1000.0, z[0, 16] + 600.0))
        self.assertAlmostEqual(float(h[0, 16] - want[0, 16]), 200.0 * (1 - (d / 800.0) ** 2) ** 2, places=6)

    def test_north_and_east_stay_raised_and_west_is_sea(self):
        sk = sketch()
        a = outer.axis(sk)
        x, z = np.meshgrid(a, a)
        h = outer.heights(sk)
        self.assertTrue(np.all(h[(x < 0.0) & (z > 300.0) & (z < 1800.0)] < 0.0), "west of the map is sea")
        inland = (x > 300.0) & (x < 1800.0) & (z < -900.0)
        base = stages.macro(x, z, sk, sk["world_seed"], True)
        np.testing.assert_allclose((h - base)[inland & (np.hypot(x - 1000.0, z + 600.0) >= 800.0)], 160.0)

    def test_ridges_break_up_the_backdrop_but_not_the_seam(self):
        sk = sketch()
        a = outer.axis(sk)
        x, z = np.meshgrid(a, a)
        smooth = outer.heights(sk)
        sk["outer"]["ridges"] = {"wavelength": 500, "share": 0.6, "edge_m": 300, "soft_m": 370, "top_m": 380, "spurs": {"length_m": 500, "depth_m": 30, "gain": 0.5, "octaves": 1, "slope": [0.03, 0.3]}}
        h = outer.heights(sk)
        inside = (x >= 0.0) & (x <= sk["size_m"]) & (z >= 0.0) & (z <= sk["size_m"])
        np.testing.assert_array_equal(h[inside], smooth[inside], "the map and its edge")
        np.testing.assert_allclose(h[np.hypot(x - 1000.0, z + 600.0) > 1100.0], smooth[np.hypot(x - 1000.0, z + 600.0) > 1100.0], atol=1e-9)
        change = (h - smooth)[(z < -300.0) & (np.hypot(x - 1000.0, z + 600.0) < 500.0)]
        self.assertLess(change.min(), -10.0)
        self.assertGreater(np.std(change), 5.0)
        self.assertLess(h[(z < -300.0)].max(), 380.0)

    def test_the_ring_meets_the_finished_map_and_forgets_it_further_out(self):
        sk = sketch()
        sk["outer"]["meet_m"] = 400.0
        a = outer.axis(sk)
        x, z = np.meshgrid(a, a)
        h = outer.heights(sk)
        n = int(sk["size_m"] / sk["sample_m"]) + 1
        gx, gz = np.meshgrid(np.arange(n) * sk["sample_m"], np.arange(n) * sk["sample_m"])
        ground = 50.0 + gx * 0.02 + gz * 0.01
        met = outer.meet(h, sk, ground)
        edge = ((x == 0.0) | (x == sk["size_m"])) & (z >= 0.0) & (z <= sk["size_m"])
        np.testing.assert_allclose(met[edge], (50.0 + x * 0.02 + z * 0.01)[edge], atol=0.05)
        out = np.hypot(x - np.clip(x, 0.0, sk["size_m"]), z - np.clip(z, 0.0, sk["size_m"]))
        np.testing.assert_allclose(met[out >= 400.0], h[out >= 400.0], atol=1e-9)
        near = (out > 0.0) & (out < 300.0)
        self.assertTrue(np.all(np.abs((met - h)[near]) > 0.0), "moved in between")

    def test_file_bytes(self):
        sk = sketch()
        raw = outer.outer_bytes(sk)
        self.assertEqual(len(raw), 33 * 33 * 2)
        back = files.decode_height(np.frombuffer(raw, dtype="<u2").reshape(33, 33), sk)
        np.testing.assert_allclose(back, outer.heights(sk), atol=0.01 + 1e-9)


if __name__ == "__main__":
    unittest.main()
