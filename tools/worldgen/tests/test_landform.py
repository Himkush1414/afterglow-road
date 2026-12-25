"""Land form tests: summits, swells, banks, gullies and cliff bands."""
import unittest

import numpy as np

from tools.worldgen import landform, stages
from tools.worldgen.grid import Grid
from tools.worldgen.tests.sample import run, sketch

FORMS = {
    "mask": {"cell_m": 8, "far_m": 400, "poi_r_m": {"default": 30, "village": 100}, "clear_m": 4, "full_m": 50, "way_share": 0.8, "way_full_m": 45},
    "swell": {"wavelength": 200, "octaves": 3, "gain": 0.42, "amplitude": {"forest": 20, "field": 10, "wet": 1, "town": 2, "hills": 20, "high": 14, "beach": 0.5}},
    "banks": {"layers": 2, "wavelength": 300, "wiggle": 0.12, "run_m": 150, "from": -0.3, "height_m": [1.4, 4.6], "width_m": 2.6, "back_m": 48, "full_at_m": 16},
    "gullies": {"length_m": 160, "depth_m": 8, "gain": 0.42, "octaves": 3, "slope": [0.1, 0.42]},
    "strata": {"dip": [0.1, 0.05], "warp": {"m": 14, "wavelength": 300}, "layer_m": 40, "top_m": 600, "face": 0.16, "rise": 0.7, "patch_m": 300, "from": -0.2, "above_m": [80, 140], "slope": [0.22, 0.4], "way_m": [12, 60]},
}


def formed():
    sk = sketch()
    sk["landform"] = FORMS
    return sk


def height(sk, grid, until="landform"):
    return run(sk, grid, sk["world_seed"], until=until).layers["height"]


def slope_deg(h, step):
    gz, gx = np.gradient(h, step)
    return np.degrees(np.arctan(np.hypot(gx, gz)))


class LandformTest(unittest.TestCase):
    def test_nothing_changes_without_the_group(self):
        g = Grid.crop(800, 1000, 256, 4)
        np.testing.assert_array_equal(height(sketch(), g), height(sketch(), g, "erosion"))

    def test_a_crop_has_the_values_of_a_larger_run(self):
        # past the reach of the erosion, which a crop cannot see
        big, small = Grid(1300.0, 300.0, 2.0, 201, 201), Grid(1400.0, 400.0, 2.0, 101, 101)
        a, b = height(formed(), big)[80:120, 80:120], height(formed(), small)[30:70, 30:70]
        np.testing.assert_allclose(a, b, atol=1e-3)

    def test_low_ground_gets_swells_and_steps(self):
        g = Grid.crop(700, 1250, 300, 2)
        before, after = height(sketch(), g), height(formed(), g)
        self.assertGreater(np.ptp(after - before), 6.0, "ground that is clearly higher and lower")
        self.assertGreater(np.median(slope_deg(after, 2.0)), np.median(slope_deg(before, 2.0)))

    def test_places_waters_and_the_vista_keep_their_ground(self):
        change = {}
        for what, (x, z) in {"place": (1700, 1200), "river": (1400, 1000), "lake": (1000, 1000), "vista": (1300, 1200), "sea": (100, 900)}.items():
            g = Grid(float(x) - 8, float(z) - 8, 4.0, 5, 5)
            change[what] = float(np.abs(height(formed(), g) - height(sketch(), g))[2, 2])
        self.assertEqual({k: v for k, v in change.items() if v > 1e-6}, {})

    def test_a_bank_rises_steeply_on_one_side_only(self):
        cfg = dict(FORMS["banks"], layers=1)
        g = Grid(0.0, 0.0, 0.5, 1600, 200)
        x, z = g.coords()
        h = landform.banks(x, z, cfg, 5)
        gx = np.diff(h, axis=1) / 0.5
        self.assertGreater(h.max(), 1.4)
        self.assertLessEqual(h.max(), cfg["height_m"][1])
        steep = np.abs(gx) > 0.5
        self.assertTrue(steep.any(), "a side one has to climb")
        self.assertLess(steep.mean(), 0.1, "the rest is easy to walk")

    def test_gullies_run_down_the_slope(self):
        g = Grid(0.0, 0.0, 2.0, 300, 300)
        x, z = g.coords()
        gx, gz = np.full_like(x, 0.6), np.zeros_like(x)
        d = landform.gullies(x, z, gx, gz, dict(FORMS["gullies"], octaves=1), 3, lambda length: 1.0)
        self.assertLessEqual(d.max(), 1e-9, "only lower")
        along, across = np.abs(np.diff(d, axis=1)).mean(), np.abs(np.diff(d, axis=0)).mean()
        self.assertGreater(across, 1.5 * along)

    def test_strata_make_ledges_and_faces_but_keep_the_mean(self):
        g = Grid(0.0, 0.0, 1.0, 400, 100)
        x, z = g.coords()
        hill = 0.577 * x  # 30 degrees
        cfg = dict(FORMS["strata"], dip=[0, 0], warp={"m": 0, "wavelength": 300})
        d = landform.strata(hill, x, z, cfg, 3, 1.0)
        s = slope_deg(hill + d, 1.0)
        self.assertGreater((s > 60).mean(), 0.05, "faces")
        self.assertGreater((s < 15).mean(), 0.5, "ledges")
        self.assertLess(np.abs(d).max(), cfg["layer_m"])


class SummitTest(unittest.TestCase):
    def test_a_dome_becomes_a_peak_with_a_kept_shoulder(self):
        sk = sketch()
        top = float(stages.ramp(1500.0, 400.0, sk["ramp"]) + 300.0)
        keep = {"points": [[1500.0, 400.0], [1500.0, 700.0]], "step_m": 40, "inner_m": 10, "outer_m": 120, "rough": 0.0, "rough_m": 200}
        sk["summits"] = [{"x": 1500, "z": 400, "top_m": top, "round_m": 15, "fall_m": 300, "reach_m": 400, "arms_m": 300, "arms_from_m": 300, "arms_wind": 0.3, "arm_share": [0.7, 1.3], "arm_gain": 2.0, "keep": [keep]}]
        x, z = np.array([1500.0, 1500.0, 1300.0, 1700.0, 200.0]), np.array([400.0, 600.0, 400.0, 400.0, 1500.0])
        change = stages.macro(x, z, sk, 11, True) - stages.macro(x, z, sketch(), 11, True)
        self.assertAlmostEqual(change[0], 0.0, delta=0.5)
        self.assertAlmostEqual(change[1], 0.0, places=6)
        self.assertLess(change[2:4].max(), -25.0)
        self.assertAlmostEqual(change[4], 0.0, places=6)

    def test_the_stage_and_the_function_agree(self):
        sk = sketch()
        sk["summits"] = [{"x": 1500, "z": 400, "top_m": 300, "round_m": 15, "fall_m": 300, "reach_m": 400, "arms_m": 300, "arms_from_m": 300, "arms_wind": 0.3, "arm_share": [0.7, 1.3], "arm_gain": 2.0, "keep": []}]
        g = Grid.crop(1200, 200, 200, 8)
        x, z = g.coords()
        np.testing.assert_allclose(height(sk, g, "coast"), stages.macro(x, z, sk, sk["world_seed"], True))


if __name__ == "__main__":
    unittest.main()
