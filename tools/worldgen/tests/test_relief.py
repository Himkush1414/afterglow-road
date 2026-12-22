"""Stage 10b tests: the small uneven ground and its pits."""
import unittest

import numpy as np

from tools.worldgen import derive, geometry, lots, relief, stages
from tools.worldgen.grid import Grid
from tools.worldgen.pipeline import run
from tools.worldgen.tests.sample import sketch

RELIEF = {
    "clear_m": 2.0,
    "full_m": 12.0,
    "bank_m": 5.0,
    "roll": {"wavelength": 50.0, "octaves": 3, "gain": 0.45, "amplitude": 1.5},
    "pits": {"every_m": 40.0, "share": 0.6, "radius_m": [3.0, 6.0], "steepness": [0.1, 0.17]},
}


def with_relief():
    return dict(sketch(), relief=RELIEF)


class ReliefTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.sk = with_relief()
        cls.grid = Grid.crop(700, 1400, 800, 2)
        seed = cls.sk["world_seed"]
        cls.flat = run(sketch(), cls.grid, seed, until="relief")
        cls.ctx = run(cls.sk, cls.grid, seed, until="relief")
        cls.diff = cls.ctx.layers["height"] - cls.flat.layers["height"]

    def test_nothing_changes_without_the_group(self):
        before = run(sketch(), self.grid, self.sk["world_seed"], until="lots").layers["height"]
        np.testing.assert_array_equal(self.flat.layers["height"], before)
        self.assertEqual(self.flat.pits, [])

    def test_the_ground_between_the_ways_is_uneven(self):
        free = relief.freedom(self.ctx) >= 1.0
        self.assertGreater(free.mean(), 0.3)
        self.assertGreater(self.diff[free].std(), 0.2)
        self.assertLess(np.abs(self.diff).max(), 1.5 + 6.0 * 0.17 + 1e-9)

    def test_ways_lots_and_waters_keep_their_height(self):
        x, z = self.grid.coords()
        for rec in self.ctx.roads:
            on = geometry.polyline_distance(self.grid, rec["points"], 20.0) <= rec["core_m"]
            self.assertFalse(np.any(self.diff[on]), rec["id"])
        for wl in stages.water_lines(self.sk):
            d = geometry.polyline_distance(self.grid, wl["pts"], 40.0)
            self.assertFalse(np.any(self.diff[d <= wl["width"].max() / 2.0 + RELIEF["bank_m"]]), wl["line"]["id"])
        self.assertFalse(np.any(self.diff[geometry.lakes_rho(x, z, geometry.lakes(self.sk)) < 1.0]))
        seen = 0
        for lot in self.ctx.lots:
            win = lots._window_on(self.grid, x, z, lot)
            if win is not None:
                seen += 1
                self.assertFalse(np.any(self.diff[win[0]][win[1] == 0.0]))
        self.assertGreater(seen, 0)

    def test_a_place_can_keep_more_level_ground(self):
        place = {"id": "hut", "x": 820.0, "z": 1300.0, "y": 0.0, "contents": ""}
        sk = with_relief()
        sk["pois"] = sk["pois"] + [place]
        sk["relief"] = dict(RELIEF, flat_r_m={"hut": 40.0})
        near = Grid.crop(820, 1300, 120, 2)
        free = relief.freedom(run(sk, near, sk["world_seed"], until="lots"))
        x, z = near.coords()
        d = np.hypot(x - 820.0, z - 1300.0)
        self.assertEqual(free[d < 41.0].max(), 0.0)
        self.assertGreater(free[d > 53.0].max(), 0.9)

    def test_pits_are_round_hollows(self):
        self.assertGreater(len(self.ctx.pits), 20)
        rolled = with_relief()
        rolled["relief"] = dict(RELIEF, pits=dict(RELIEF["pits"], share=0.0))
        h = run(rolled, self.grid, self.sk["world_seed"], until="relief").layers["height"] - self.ctx.layers["height"]
        self.assertGreaterEqual(h.min(), 0.0, "pits only go down")
        x, z, r, depth = max(self.ctx.pits, key=lambda p: p[3])
        near = np.hypot(self.ctx.x - x, self.ctx.z - z)
        self.assertGreater(h[near < 1.5].max(), 0.7 * depth)
        self.assertLessEqual(h[near < 1.5].max(), depth + 1e-9)

    def test_deep_pits_are_muddy_in_the_middle(self):
        x, z = self.grid.coords()
        self.assertFalse(np.any(derive.pit_mud(self.ctx, self.grid, x, z)), "no mud unless asked for")
        ctx = run(self.sk, Grid.crop(700, 1400, 200, 2), self.sk["world_seed"], until="relief")
        self.assertGreater(len(ctx.pits), 1)
        depths = sorted(p[3] for p in ctx.pits)
        least = depths[len(depths) // 2]
        ctx.sketch = dict(self.sk, relief=dict(RELIEF, pits=dict(RELIEF["pits"], mud_depth_m=least)))
        mud = derive.pit_mud(ctx, ctx.grid, ctx.x, ctx.z)
        for px, pz, r, depth in ctx.pits:
            d = np.hypot(ctx.x - px, ctx.z - pz)
            if not np.any(d < 0.3 * r):
                continue  # its middle lies outside the crop or between samples
            self.assertEqual(mud[d < 0.3 * r].min(), 1.0 if depth >= least else 0.0)
        self.assertGreater(np.mean(mud == 0.0), 0.5, "dry ground between them")

    def test_a_crop_has_the_same_ground(self):
        small = Grid.crop(700, 1400, 300, 2)
        part = run(self.sk, small, self.sk["world_seed"], until="relief").layers["height"]
        i, j = int((small.x0 - self.grid.x0) / 2), int((small.z0 - self.grid.z0) / 2)
        inner = slice(20, small.nz - 20), slice(20, small.nx - 20)
        whole = self.ctx.layers["height"][j : j + small.nz, i : i + small.nx]
        np.testing.assert_allclose(part[inner], whole[inner], atol=1e-9)


if __name__ == "__main__":
    unittest.main()
