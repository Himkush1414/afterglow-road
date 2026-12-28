"""Footpath tests: the wandering line and its marks on the ground."""
import unittest
from types import SimpleNamespace

import numpy as np

from tools.worldgen import derive, footpaths, geometry
from tools.worldgen.grid import Grid
from tools.worldgen.tests.sample import run, sketch

PATHS = {
    "width_m": 1.6,
    "soft_m": 2.4,
    "wander_m": 5.0,
    "wander_wavelength": 40.0,
    "mud_share": 0.35,
    "mud_wavelength": 25.0,
    "lines": [{"id": "walk", "points": [[500.0, 600.0], [900.0, 700.0]]}],
}


class FootpathTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.sk = dict(sketch(), footpaths=PATHS)
        cls.line = footpaths.centre_line(PATHS, PATHS["lines"][0], cls.sk["world_seed"])

    def test_the_line_joins_its_ends_and_is_never_straight(self):
        np.testing.assert_allclose(self.line[[0, -1]], [[500.0, 600.0], [900.0, 700.0]], atol=1e-6)
        a = np.array([500.0, 600.0])
        along = np.array([400.0, 100.0]) / np.hypot(400.0, 100.0)
        off = (self.line - a) @ np.array([-along[1], along[0]])
        self.assertGreater(off.max() - off.min(), 3.0)
        self.assertLessEqual(np.abs(off).max(), PATHS["wander_m"] + 1e-6)

    def test_marks_follow_the_line(self):
        ctx = run(self.sk, Grid.full(self.sk["size_m"], self.sk["sample_m"]), self.sk["world_seed"])
        plain = dict(self.sk)
        del plain["footpaths"]
        with_path = derive.mask_rgba(ctx)
        ctx.sketch = plain
        without = derive.mask_rgba(ctx)
        g = Grid(2.0, 2.0, 4.0, 512, 512)
        d = geometry.polyline_distance(g, self.line, 50.0)
        changed = np.any(with_path != without, axis=2)
        self.assertFalse(np.any(changed[d > 3.3]), "nothing changes away from it")
        self.assertGreater(with_path[d < 1.0][:, 0].min(), 200, "bare earth in the middle")
        self.assertTrue(np.all(with_path >= without), "ways and wet ground stay")
        mud = with_path[d < 1.0][:, 1] > 200
        self.assertGreater(mud.mean(), 0.05)
        self.assertLess(mud.mean(), 0.8)

    def test_a_line_may_be_wider_and_muddier_than_the_others(self):
        road = dict(PATHS["lines"][0], width_m=4.0, mud_share=0.9)
        g = Grid(500.0, 500.0, 2.0, 201, 151)
        ctx = SimpleNamespace(sketch=dict(self.sk), seed=self.sk["world_seed"])
        earth, mud = footpaths.cover(ctx, g)
        ctx.sketch["footpaths"] = dict(PATHS, lines=[road])
        wide, wet = footpaths.cover(ctx, g)
        self.assertGreater(wide.sum(), 1.5 * earth.sum())
        self.assertGreater(wet.sum() / wide.sum(), 1.5 * mud.sum() / earth.sum())


if __name__ == "__main__":
    unittest.main()
