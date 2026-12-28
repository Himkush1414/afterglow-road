"""Stage 14a tree placement on the sample sketch: exact counts on usable
ground, spacing, size mix, stunted biomes, tree limits and dead wood."""
import unittest

import numpy as np

from tools.worldgen import placement, roads
from tools.worldgen.grid import Grid
from tools.worldgen.tests.sample import run, sketch


def _row(i, sp, size, canopy, trunk):
    return {"id": i, "species": sp, "size": size, "canopy_r_m": canopy, "trunk_r_m": trunk}


TABLE = [
    _row("pine_young", "pine", "young", 1.2, 0.07),
    _row("pine_mature", "pine", "mature", 3.0, 0.2),
    _row("pine_old", "pine", "old", 4.5, 0.32),
    _row("birch_young", "birch", "young", 1.0, 0.05),
    _row("birch_mature", "birch", "mature", 2.8, 0.14),
    _row("birch_old", "birch", "old", 3.6, 0.2),
    _row("oak_young", "oak", "young", 1.6, 0.08),
    _row("oak_mature", "oak", "mature", 5.5, 0.3),
    _row("oak_old", "oak", "old", 8.0, 0.5),
    _row("willow_young", "willow", "young", 1.6, 0.07),
    _row("willow_mature", "willow", "mature", 5.0, 0.25),
    _row("snag", "dead", "dead", 0.8, 0.18),
    _row("fallen_log", "dead", "dead", 0.0, 0.2),
]


class PlacementTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.sk = sketch()
        cls.ctx = run(cls.sk, Grid.full(cls.sk["size_m"], 2), cls.sk["world_seed"])
        cls.gd = placement.ground(cls.ctx)
        cls.expect = placement.expected_counts(cls.sk, cls.gd)
        cls.rec = placement.place_trees(cls.ctx, TABLE, cls.gd)

    def test_the_river_margin_keeps_trees_off_the_banks(self):
        sk = sketch()
        ctx = run(sk, Grid.full(sk["size_m"], 2), sk["world_seed"], until="roads")
        margin = 7.0
        before = placement.ground(ctx)["usable"]
        sk["placement"]["river_margin_m"] = margin
        gd = placement.ground(ctx)
        self.assertFalse(np.any(gd["usable"] & ~before), "nothing becomes usable")
        self.assertGreater(before.sum(), gd["usable"].sum())
        xy = np.stack([gd["x"][gd["usable"]], gd["z"][gd["usable"]]], axis=1)
        for w in roads.water_data(sk, ctx.seed, ctx.noise):
            for p, width in zip(w["pts"][::5], w["width"][::5]):
                near = np.hypot(xy[:, 0] - p[0], xy[:, 1] - p[1]).min()
                self.assertGreaterEqual(near, width / 2.0 + margin - 0.1)

    def test_counts_match_density_times_usable_area(self):
        report = placement.count_report(self.rec, self.expect, TABLE)
        self.assertTrue(report)
        for bid, sp, want, have in report:
            self.assertGreater(want, 0, (bid, sp))
            self.assertLessEqual(abs(have - want), max(1, 0.02 * want), (bid, sp, want, have))

    def test_no_tree_stands_in_the_sea_or_a_lake(self):
        lake = {"x": 50.0, "z": 50.0, "a": 10.0, "b": 10.0}
        sk = {"sea_level_y": 0.0, "lake": lake, "placement": {"shore_m": 0.5}}
        # the ground rises by 0.1 m a metre to the east, from -1 m
        height = np.tile(np.arange(0, 101, 2) * 0.1 - 1.0, (51, 1))
        x = np.array([5.0, 14.0, 16.0, 90.0, 50.0, 60.5, 39.5])
        z = np.array([5.0, 5.0, 5.0, 5.0, 50.0, 50.0, 50.0])
        dry = placement.on_dry_ground(x, z, height, 2.0, sk)
        self.assertEqual(dry.tolist(), [False, False, True, True, False, True, True])

    def test_mixed_uses_the_catch_all_mix(self):
        dens = placement.species_densities(self.sk)
        self.assertAlmostEqual(sum(dens[3].values()), 8.0)
        self.assertAlmostEqual(dens[3]["oak"] / dens[3]["willow"], 56 / 14)

    def test_trees_stand_on_usable_ground(self):
        g = self.gd
        d = self.rec["rule"] == "density"
        col = np.floor(self.rec["x"][d] / placement.CELL_M).astype(int)
        row = np.floor(self.rec["z"][d] / placement.CELL_M).astype(int)
        self.assertTrue(g["usable"][row, col].all(), "no tree on a way, lot, water or steep slope")
        self.assertTrue((g["factor"][row, col] > 0).all(), "none above the tree limit")
        self.assertTrue((g["biome"][row, col] == self.rec["biome"][d]).all())

    def test_spacing(self):
        x, z, m = self.rec["x"], self.rec["z"], self.rec["planted"]
        canopy = np.array([r["canopy_r_m"] for r in TABLE])[m]
        trunk = np.array([r["trunk_r_m"] for r in TABLE])[m]
        species = np.array([r["species"] for r in TABLE])[m]
        order = np.argsort(x)
        worst_same, worst_trunk = np.inf, np.inf
        reach = 1.2 * canopy.max()
        for a_i, a in enumerate(order):
            for b in order[a_i + 1 :]:
                if x[b] - x[a] > reach:
                    break
                d = np.hypot(x[a] - x[b], z[a] - z[b])
                worst_trunk = min(worst_trunk, d - trunk[a] - trunk[b])
                if species[a] == species[b]:
                    worst_same = min(worst_same, d - 1.2 * max(canopy[a], canopy[b]))
        self.assertGreaterEqual(worst_trunk, placement.TRUNK_GAP_M - 1e-9)
        self.assertGreaterEqual(worst_same, -1e-9)

    def test_size_mix_and_stunted_biomes(self):
        size = np.array([r["size"] for r in TABLE])[self.rec["planted"]]
        wet = self.rec["biome"] == 4
        self.assertTrue(wet.any())
        self.assertTrue((size[wet] == "young").all(), "stunted biome: young trees only")
        forest_oak = (self.rec["biome"] == 2) & (self.rec["rule"] == "density")
        forest_oak &= np.array([r["species"] for r in TABLE])[self.rec["planted"]] == "oak"
        n = int(forest_oak.sum())
        for s, share in self.sk["placement"]["size_mix"].items():
            self.assertLessEqual(abs(int((size[forest_oak] == s).sum()) - share * n), 1.0, s)

    def test_dead_wood_fractions_of_forest_trees(self):
        forest = (self.rec["biome"] == 2) & (self.rec["rule"] == "density")
        n = int(forest.sum())
        snag = int((self.rec["model"][forest] == 11).sum())
        log = int((self.rec["model"][forest] == 12).sum())
        self.assertEqual(snag, round(0.03 * n))
        self.assertEqual(log, round(0.04 * n))
        dead = np.isin(self.rec["model"], [11, 12]) & (self.rec["rule"] == "density")
        self.assertFalse(dead[~forest].any(), "only in forest biomes")

    def test_deterministic(self):
        again = placement.place_trees(self.ctx, TABLE, self.gd)
        for k in ("model", "x", "z", "yaw", "scale"):
            np.testing.assert_array_equal(again[k], self.rec[k], k)


if __name__ == "__main__":
    unittest.main()


class SetTreesTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.sk = sketch()
        cls.ctx = run(cls.sk, Grid.full(cls.sk["size_m"], 2), cls.sk["world_seed"])
        cls.gd = placement.ground(cls.ctx)

    def _place(self, trees):
        self.sk["placement"]["set_trees"] = trees
        self.ctx.sketch["placement"]["set_trees"] = trees
        return placement.place_trees(self.ctx, TABLE, self.gd)

    def test_stand_at_their_spot_with_room_round_them(self):
        dense = np.argwhere(self.gd["usable"] & (self.gd["factor"] > 0.9))
        row, col = dense[len(dense) // 2]
        x, z = float(self.gd["x"][row, col]), float(self.gd["z"][row, col])
        rec = self._place([{"model": "oak_old", "x": x, "z": z, "clear_m": 14}])
        at = np.flatnonzero(rec["rule"] == "set")
        self.assertEqual(at.size, 1)
        self.assertEqual(TABLE[rec["model"][at[0]]]["id"], "oak_old")
        self.assertEqual((rec["x"][at[0]], rec["z"][at[0]]), (x, z))
        d = np.hypot(rec["x"] - x, rec["z"] - z)
        self.assertGreater(np.delete(d, at[0]).min(), 14.0)

    def test_two_on_one_spot_are_an_error(self):
        one = {"model": "oak_old", "x": 60, "z": 60}
        with self.assertRaises(ValueError):
            self._place([one, dict(one, x=60.5)])


class GrovesTest(unittest.TestCase):
    """Woods of another kind inside a circle."""

    IDS = {r["id"]: i for i, r in enumerate(TABLE)}

    def _woods(self, model="oak_mature", rule="density"):
        x, z = [v.ravel() for v in np.meshgrid(np.arange(0.0, 400.0, 8.0), np.arange(0.0, 400.0, 8.0))]
        n = x.size
        return {"model": np.full(n, self.IDS[model]), "x": x, "z": z, "biome": np.full(n, 2), "rule": np.full(n, rule), "planted": np.full(n, self.IDS[model])}

    def _grow(self, rec, **grove):
        cfg = {"groves": [dict({"x": 200, "z": 200, "r_m": 80, "edge_m": 40, "trees": {"birch": 1}}, **grove)]}
        return placement._groves(np.random.default_rng(1), rec, TABLE, cfg)

    def test_the_species_changes_inside_and_fades_at_the_edge(self):
        rec = self._grow(self._woods())
        d = np.hypot(rec["x"] - 200, rec["z"] - 200)
        birch = rec["model"] == self.IDS["birch_mature"]
        self.assertTrue(birch[d < 80].all())
        self.assertFalse(birch[d > 120].any())
        self.assertTrue(0.2 < birch[(d > 85) & (d < 115)].mean() < 0.8)
        self.assertTrue((rec["planted"] == self.IDS["oak_mature"]).all())

    def test_other_sizes_and_fewer_trees(self):
        rec = self._grow(self._woods(), sizes={"mature": "old"}, keep=0.5)
        d = np.hypot(rec["x"] - 200, rec["z"] - 200)
        self.assertTrue((rec["model"][d < 80] == self.IDS["birch_old"]).all())
        share = (d < 80).sum() / (np.pi * 80 ** 2 / 64)
        self.assertTrue(0.4 < share < 0.6, share)

    def test_set_trees_stay(self):
        rec = self._grow(self._woods(rule="set"), keep=0.0)
        self.assertEqual(rec["model"].size, 2500)
        self.assertTrue((rec["model"] == self.IDS["oak_mature"]).all())


class ChunkFileTest(unittest.TestCase):
    def test_records_round_trip_and_files_check(self):
        import os
        import tempfile

        rec = {
            "model": np.array([3, 0, 7], dtype=np.uint8),
            "x": np.array([5.25, 130.0, 255.998]),
            "z": np.array([1.0, 2.5, 127.9]),
            "yaw": np.array([0, 128, 255], dtype=np.uint8),
            "scale": np.array([10, 20, 30], dtype=np.uint8),
        }
        chunks = placement.chunk_records(rec)
        self.assertEqual(sorted(chunks), [(0, 0), (1, 0)])
        a = placement.decode_chunk(chunks[(0, 0)])
        self.assertEqual(a["m"].tolist(), [3])
        self.assertEqual(a["x"][0], int(5.25 * 512))
        b = placement.decode_chunk(chunks[(1, 0)])
        self.assertEqual(b["m"].tolist(), [0, 7])
        self.assertEqual(b["x"].tolist(), [int(2.0 * 512), 65535])  # clamped at the chunk's far edge
        self.assertEqual(b["yaw"].tolist(), [128, 255])
        with tempfile.TemporaryDirectory() as d:
            placement.write_tree_files(rec, d)
            self.assertEqual(placement.check_tree_files(d), [])
            with open(os.path.join(d, "trees", "1_0.bin"), "ab") as f:
                f.write(b"x")
            self.assertTrue(placement.check_tree_files(d), "a changed chunk is reported")


class SpecialRulesTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.sk = sketch()
        cls.ctx = run(cls.sk, Grid.full(cls.sk["size_m"], 2), cls.sk["world_seed"])
        cls.gd = placement.ground(cls.ctx)
        cls.rec = placement.place_trees(cls.ctx, TABLE + [_row("hazel_bush", "hazel", "shrub", 1.6, 0.04)], cls.gd)
        cls.table = TABLE + [_row("hazel_bush", "hazel", "shrub", 1.6, 0.04)]

    def _rule(self, name):
        return self.rec["rule"] == name

    def test_vista_strip(self):
        inside, along = placement.in_vista(self.sk, self.rec["x"], self.rec["z"])
        self.assertFalse((inside & (along < 150.0)).any(), "no trees in the grass part")
        size = np.array([r["size"] for r in self.table])[self.rec["planted"]]
        self.assertTrue((size[inside] == "young").all(), "young trees only")
        self.assertTrue((self._rule("vista") == inside).all(), "only the vista rule plants there")
        cap = self.sk["vista"]["young_max_per_ha"]
        area_ha = self.gd["vista"].sum() * 16 / 10000.0
        self.assertLessEqual(int(inside.sum()), round(cap * area_ha))
        self.assertGreater(int(inside.sum()), 0)

    def test_hazel_on_the_forest_edge(self):
        hz = self._rule("hazel")
        band = placement.edge_band(self.sk, self.sk["placement"], self.gd, 4.0)
        want = round(6 * band.sum() * 16 / 10000.0)
        self.assertGreater(want, 0)
        self.assertEqual(int(hz.sum()), want)
        col = (self.rec["x"][hz] // 4).astype(int)
        row = (self.rec["z"][hz] // 4).astype(int)
        self.assertTrue(band[row, col].all())

    def test_hedgerows_along_field_edges(self):
        hr = self._rule("hedgerow")
        self.assertGreater(int(hr.sum()), 10)
        species = np.array([r["species"] for r in self.table])[self.rec["planted"]][hr]
        self.assertEqual(set(species), {"oak", "birch"})
        x0, z0, x1, z1 = self.sk["biomes"][6]["rule"]["rects"][0]
        on_edge = np.minimum.reduce([np.abs(self.rec["x"][hr] - x0), np.abs(self.rec["x"][hr] - x1), np.abs(self.rec["z"][hr] - z0), np.abs(self.rec["z"][hr] - z1)])
        self.assertLess(float(on_edge.max()), 1e-6)

    def test_antenna_snags(self):
        an = self._rule("antenna")
        self.assertEqual(int(an.sum()), 12)
        self.assertTrue((self.rec["model"][an] == 11).all())
        poi = next(p for p in self.sk["pois"] if p["id"] == "pit")
        d = np.hypot(self.rec["x"][an] - poi["x"], self.rec["z"][an] - poi["z"])
        self.assertTrue(((d >= 60) & (d <= 150)).all())

    def test_density_counts_stay_exact(self):
        expect = placement.expected_counts(self.sk, self.gd)
        for bid, sp, want, have in placement.count_report(self.rec, expect, self.table):
            self.assertLessEqual(abs(have - want), max(1, 0.02 * want), (bid, sp, want, have))


class TreeCoverTest(unittest.TestCase):
    def test_cover_counts_canopy_cells(self):
        rec = {"model": np.array([0, 1]), "x": np.array([10.0, 41.0]), "z": np.array([10.0, 41.0])}
        table = [{"canopy_r_m": 3.2}, {"canopy_r_m": 0.0}]
        raster = placement.canopy_raster(rec, table, 64.0)
        # 2 m cells centred on odd metres within 3.2 m of (10, 10): offsets (±1, ±1) and (±3, ±1), (±1, ±3)
        self.assertEqual(int(raster.sum()), 12)
        self.assertFalse(raster[20, 20], "a zero canopy covers nothing")
        a = placement.tree_cover(rec, table, 64.0)
        self.assertEqual(a.shape, (16, 16))
        self.assertEqual(int(a[2, 2]), 255, "texel (8-12 m) fully under the canopy")
        self.assertEqual(int(a[10, 10]), 0)
        self.assertEqual(int(a[0, 0]), 0, "texel (0-4 m) outside")


class GrowthTest(unittest.TestCase):
    def test_trees_grow_taller_along_the_map(self):
        rows = [[2000.0, 0.0, 0.25], [1000.0, 0.5, 1.0]]
        scale = np.array([0, 255, 0, 255, 255, 128], dtype=np.uint8)
        z = np.array([2500.0, 2500.0, 900.0, 900.0, 1500.0, 900.0])
        self.assertEqual(placement.grown(scale, z, rows).tolist(), [0, 64, 128, 255, 159, 192])
