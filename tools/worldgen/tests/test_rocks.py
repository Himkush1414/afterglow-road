"""Landscape rocks: sizes, spacing, clear ground and depth."""
import unittest

import numpy as np

from tools.worldgen import placement, rocks
from tools.worldgen.grid import Grid
from tools.worldgen.tests.sample import run, sketch

RULES = [
    {"id": "hill", "types": ["crag_1", "crag_2"], "biomes": ["hills", "forest"], "groups": 60, "size_m": [2.0, 9.0], "power": 2.5, "around": [2, 6], "slope_deg": [0, 38]},
    {"id": "shore", "types": ["stone_1"], "lake": "pond", "shore_m": [-5, 6], "groups": 12, "size_m": [1.0, 4.0], "power": 2.5, "around": [1, 3]},
]


class RockTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        sk = sketch()
        cls.ctx = run(sk, Grid.full(sk["size_m"], 2), sk["world_seed"])
        cls.ctx.sketch["rocks"] = RULES
        cls.gd = placement.ground(cls.ctx)
        cls.rows, cls.plan = rocks.place(cls.ctx, cls.gd)

    def test_sizes_follow_a_power_law(self):
        d = rocks.sizes(np.random.default_rng(1), 20000, 1.0, 10.0, 2.5)
        self.assertTrue(d.min() >= 1.0 and d.max() <= 10.0)
        self.assertAlmostEqual((d > 2.0).mean() / (d > 4.0).mean(), 2.0**2.5, delta=1.0)

    def test_groups_are_placed_the_same_way_each_time(self):
        self.assertEqual(self.plan["hill"], (60, 60))
        self.assertEqual(self.plan["shore"], (12, 12))
        self.assertGreater(len(self.rows), 150)
        self.assertEqual(rocks.place(self.ctx, self.gd)[0], self.rows)

    def test_rocks_keep_off_ways_and_places(self):
        from tools.worldgen import geometry, lots

        for r in self.ctx.roads:
            box = np.array([[x, z, rad] for _, x, z, _, _, rad in self.rows])
            d = geometry.points_polyline_distance(box[:, 0], box[:, 1], r["points"][::4])
            self.assertGreater((d - box[:, 2] - r["core_m"]).min(), -2.0, r["id"])
        for lot in self.ctx.lots:
            d = lots.distance(box[:, 0], box[:, 1], lot)
            self.assertGreater((d - box[:, 2]).min(), -2.0, lot.get("id"))

    def test_no_rock_floats(self):
        ground = rocks.Ground(self.ctx, self.gd)
        for _, x, z, _, extra, r in self.rows:
            foot = float(ground.height(x, z)) - extra[1]
            rim = ground.height(x + 0.8 * r * np.cos(rocks.RIM), z + 0.8 * r * np.sin(rocks.RIM))
            self.assertLessEqual(foot, rim.min() + 0.02)

    def test_named_rocks_keep_their_place(self):
        placed = [["tor_1", 700.0, 700.0, 6.0, 0.5], ["slab_1", 703.0, 700.0, 4.0, 0.2]]
        ctx = self.ctx
        was = ctx.sketch["rocks"]
        try:
            ctx.sketch["rocks"] = [{"id": "group", "placed": placed}, *was]
            rows, plan = rocks.place(ctx, self.gd)
        finally:
            ctx.sketch["rocks"] = was
        self.assertEqual(plan["group"], (2, 2))
        self.assertEqual([(t, x, z) for t, x, z, *_ in rows[:2]], [("tor_1", 700.0, 700.0), ("slab_1", 703.0, 700.0)])
        far = [np.hypot(x - 700.0, z - 700.0) - r for _, x, z, _, _, r in rows[2:]]
        self.assertGreater(min(far), 0.0, "the others keep off them")

    def test_shore_rocks_stand_at_the_shore(self):
        shore = [(x, z) for t, x, z, *_ in self.rows if t == "stone_1"]
        rho = np.array([np.hypot((x - 1000.0) / 200.0, (z - 1000.0) / 120.0) for x, z in shore])
        self.assertTrue((rho < 1.0).any() and (rho > 1.0).any(), "in the water and on land")
        self.assertEqual({e[3] for t, _, _, _, e, _ in self.rows if t == "stone_1" and len(e) > 3}, {50.0}, "the level of the lake")
        self.assertTrue(all(0.0 <= e[2] <= 1.0 for *_, e, _ in self.rows))

    def test_covered_texels(self):
        under = rocks.covered(self.rows, self.gd)
        _, x, z, *_ = max(self.rows, key=lambda r: r[5])
        self.assertTrue(under[int(z // 4), int(x // 4)])
        self.assertLess(under.mean(), 0.05)


if __name__ == "__main__":
    unittest.main()
