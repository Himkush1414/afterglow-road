"""Open fields: even ground, a rise on one side, ragged edge, biome rule."""
import unittest

import numpy as np

from tools.worldgen import biome, geometry, landform, openfield
from tools.worldgen.grid import Grid
from tools.worldgen.tests.sample import run, sketch
from tools.worldgen.tests.test_landform import FORMS

FIELD = {"id": "wide", "x": 950.0, "z": 1130.0, "a": 170.0, "b": 100.0, "turn_deg": 20.0, "ragged_m": 12.0, "level": 40.0,
         "tilt": [0.01, 0.0], "even": 0.85, "slope_m": 40.0, "rise_m": 8.0, "rise_to": [-1.0, 0.0], "rise_fade_m": 80.0}  # fmt: skip


class OpenFieldTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.g = Grid.crop(950, 1130, 640, 4)
        cls.sk = dict(sketch(), landform=FORMS)
        cls.sk["pois"] = []
        cls.x, cls.z = cls.g.coords()
        seed = cls.sk["world_seed"]
        cls.plain = run(cls.sk, cls.g, seed, until="landform").layers["height"]
        cls.h = run(dict(cls.sk, fields=[FIELD]), cls.g, seed, until="landform").layers["height"]
        cls.d = openfield.inside_m(cls.x, cls.z, FIELD, seed)

    def test_the_field_is_even_and_near_its_level(self):
        away = landform.keep_distance(self.sk, FORMS["mask"], 400.0)(self.g) > 60.0  # from the stream beside it
        deep = (self.d > 45.0) & away
        level = FIELD["level"] + 0.01 * (self.x - FIELD["x"])
        self.assertGreater(deep.sum(), 30)
        self.assertLess(np.abs(self.h - level)[deep].mean(), 0.4 * np.abs(self.plain - level)[deep].mean())

    def test_the_rise_lies_on_one_side(self):
        near = (self.d < -2.0) & (self.d > -15.0)
        west, east = near & (self.x < FIELD["x"] - 90.0), near & (self.x > FIELD["x"] + 60.0)
        up = self.h - self.plain
        self.assertGreater(up[west].mean(), 3.0)
        self.assertLess(np.abs(up[east]).max(), 0.5)

    def test_far_ground_stays(self):
        far = self.d < -FIELD["rise_fade_m"] - 1.0
        np.testing.assert_array_equal(self.h[far], self.plain[far])

    def test_a_lake_inside_keeps_its_bed(self):
        sk = dict(self.sk, fields=[dict(FIELD, x=1000.0, z=1000.0, level=90.0)])
        lakes = geometry.lakes(sk)
        lk = lakes[0]
        sk["fields"][0].update(x=lk["x"], z=lk["z"], a=lk["a"] + 200.0, b=lk["b"] + 200.0)
        g = Grid.crop(lk["x"], lk["z"], 1000, 8)
        x, z = g.coords()
        rho = geometry.lakes_rho(x, z, lakes)
        seed = sk["world_seed"]
        plain = run(self.sk, g, seed, until="landform").layers["height"]
        h = run(sk, g, seed, until="landform").layers["height"]
        self.assertGreater((rho < 1.0).sum(), 20)
        np.testing.assert_allclose(h[rho < 1.0], plain[rho < 1.0], atol=1e-6)
        self.assertGreater(np.abs(h - plain).max(), 5.0)

    def test_the_biome_has_the_same_shape(self):
        sk = dict(self.sk, fields=[FIELD])
        sk["biomes"] = [{"id": 77, "name": "blossom", "rule": {"fields": ["wide"]}}, *sk["biomes"]]
        ids = biome.classify(sk, self.g, self.h, sk["world_seed"])
        np.testing.assert_array_equal(ids == 77, self.d > 0.0)


if __name__ == "__main__":
    unittest.main()
