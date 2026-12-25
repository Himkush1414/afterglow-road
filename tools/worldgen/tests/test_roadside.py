"""Banks, lower ground and ditches beside the ways."""
import unittest

import numpy as np

from tools.worldgen import relief, roadside
from tools.worldgen.grid import Grid
from tools.worldgen.tests.sample import run, sketch
from tools.worldgen.tests.test_relief import RELIEF

SIDES = {"kinds": ["road", "track"], "wavelength": 90.0, "verge_m": 1.5, "face_m": 2.5, "top_m": 10.0, "back_m": 20.0,
         "bank_from": 0.05, "bank_m": 2.2, "low_from": 0.15, "low_m": 1.4, "ditch_m": 0.35}  # fmt: skip


class RoadsideTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.grid = Grid.crop(700, 1400, 800, 2)
        plain = dict(sketch(), relief=RELIEF)
        seed = plain["world_seed"]
        cls.plain = run(plain, cls.grid, seed, until="relief")
        cls.ctx = run(dict(plain, roadside=SIDES), cls.grid, seed, until="relief")
        cls.diff = cls.ctx.layers["height"] - cls.plain.layers["height"]
        cls.d, cls.side, *_ = roadside.nearest_way(cls.ctx, 40.0, SIDES["kinds"])

    def test_the_ways_keep_their_height(self):
        self.assertEqual(np.abs(self.diff[self.d <= 0.0]).max(), 0.0)
        self.assertEqual(np.abs(self.diff[self.d >= 40.0]).max(), 0.0)

    def test_there_are_banks_and_lower_ground(self):
        top = (self.d > 5.0) & (self.d < 12.0)
        self.assertGreater((self.diff[top] > 1.2).mean(), 0.05)
        self.assertGreater((self.diff[top] < -0.7).mean(), 0.03)
        self.assertGreater((np.abs(self.diff[top]) < 0.2).mean(), 0.1, "and level stretches")

    def test_the_shaped_ground_is_marked_as_earth(self):
        self.assertIsNone(self.plain.earth)
        self.assertTrue(np.all(self.ctx.earth[np.abs(self.diff) >= 0.3] == 255))
        self.assertTrue(np.all(self.ctx.earth[self.d <= 0.0] == 0))

    def test_the_sides_differ(self):
        top = (self.d > 5.0) & (self.d < 12.0)
        left, right = (np.abs(self.diff[top & (self.side == s)]) > 0.8 for s in (-1.0, 1.0))
        self.assertTrue(left.any() and right.any())
        self.assertNotAlmostEqual(left.mean(), right.mean(), places=2)

    def test_waters_and_lots_keep_their_height(self):
        held = relief.freedom(self.ctx, beside_ways=True) <= 0.0
        self.assertTrue(held.any())
        self.assertEqual(np.abs(self.diff[held]).max(), 0.0)


if __name__ == "__main__":
    unittest.main()
