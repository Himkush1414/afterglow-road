"""Stage 7 tests: river beds, banks, valleys and the water record."""
import math
import unittest

import numpy as np

from tools.worldgen import geometry, stages, water
from tools.worldgen.grid import Grid
from tools.worldgen.pipeline import STAGES
from tools.worldgen.tests.sample import run, sketch


def lines():
    return {w["line"]["id"]: w for w in stages.water_lines(sketch())}


class RiverTest(unittest.TestCase):
    def test_order(self):
        self.assertEqual([n for n, _ in STAGES if n in ["lake", "rivers"]], ["lake", "rivers"])

    def test_width_and_depth_ramp_over_the_chain(self):
        w = lines()
        up, low, rill = w["brook"], w["brook_low"], w["rill"]
        self.assertAlmostEqual(up["width"][0], 4.0)
        self.assertAlmostEqual(low["width"][-1], 8.0)
        self.assertAlmostEqual(low["depth"][-1], 1.0)
        self.assertLess(up["width"][-1], low["width"][0] + 1e-9)
        self.assertTrue(np.all(np.diff(np.concatenate([up["width"], low["width"]])) >= 0))
        self.assertTrue(np.all(rill["width"] == 2.0) and np.all(rill["depth"] == 0.3))

    def test_nearest_segment_and_position(self):
        g = Grid(0.0, 0.0, 10.0, 11, 3)
        d, seg, t = geometry.polyline_nearest(g, [(0, 10), (50, 10), (100, 10)], 15.0)
        self.assertEqual(seg[1, 3], 0)
        self.assertAlmostEqual(t[1, 3], 0.6)
        self.assertEqual(seg[1, 8], 1)
        self.assertTrue(np.all(d[1] == 0.0))

    def test_bed_never_rises_and_starts_right(self):
        sk = sketch()
        terrain = np.array([30.0, 28.0, 29.0, 25.0, 27.0, 20.0])
        depth = np.full(6, 0.5)
        bed = stages.river_bed(terrain, depth)
        np.testing.assert_allclose(bed, [29.5, 27.5, 27.5, 24.5, 24.5, 19.5])
        level = sk["lake"]["level"]
        lake = stages.river_bed(terrain + 40.0, depth, level)
        self.assertEqual(lake[0], level - 0.5)
        self.assertTrue(np.all(np.diff(lake) <= 0))
        deep = stages.river_bed(np.array([5.0, 6.0, 30.0, 25.0]), np.full(4, 0.5), 28.0, 2)
        np.testing.assert_allclose(deep, [27.5, 27.5, 27.5, 24.5], err_msg="the floor of the lake does not count")
        np.testing.assert_allclose(stages.river_bed(terrain, depth, freeboard=0.3), bed - 0.3)

    def test_a_line_out_of_a_lake_starts_at_its_level(self):
        sk = sketch()
        lk = dict(sk["lake"], id="tarn", x=1500.0, z=1400.0, a=60.0, b=40.0, level=sk["lake"]["level"] + 9.0)
        sk["lakes"] = [lk]
        sk["lines"] = [{"id": "out", "kind": "stream", "width_m": [3, 3], "depth_m": [0.5, 0.5], "points": [[1500, 1400], [1540, 1470], [1560, 1600]]}]
        out = stages.water_beds(sk, 1, False)[0]
        self.assertEqual(out["level"][0], lk["level"])
        self.assertTrue(np.all(np.diff(out["level"]) <= 1e-9))
        inside = geometry.lake_rho(out["pts"][:, 0], out["pts"][:, 1], lk) < 1.0
        self.assertGreater(inside.sum(), 2)
        self.assertTrue(np.all(out["level"][inside] == lk["level"]))

    def test_a_line_that_ends_in_another_comes_down_to_its_level(self):
        sk = sketch()
        line = lambda id, pts: {"id": id, "kind": "stream", "width_m": [4, 4], "depth_m": [0.4, 0.4], "points": pts}
        sk["lines"] = [line("main", [[1000, 1000], [1000, 1300], [1000, 1600]]), line("side", [[1300, 1100], [1150, 1200], [1000, 1300]])]
        ground = stages.centre_profile
        try:
            stages.centre_profile = lambda sk, seed, noise, pts: 100.0 - 0.01 * pts[:, 1] + 0.02 * (pts[:, 0] - 1000.0) + 3.0 * (pts[:, 0] > 1001.0)
            main, side = stages.water_beds(sk, 1, False)
        finally:
            stages.centre_profile = ground
        k = int(np.argmin(np.hypot(*(main["pts"] - side["pts"][-1]).T)))
        self.assertAlmostEqual(side["level"][-1], main["level"][k])
        self.assertTrue(np.all(np.diff(side["level"]) <= 1e-9))

    def _stepped(self, count=3):
        sk = sketch()
        brook = next(ln for ln in sk["lines"] if ln["id"] == "brook")
        brook["steps"] = [{"from": [1550.0, 1000.0], "to": [1310.0, 1010.0], "count": count}]
        return sk

    def test_steps_make_level_pools_and_sharp_falls(self):
        sk = self._stepped()
        plain, w = lines()["brook"], next(w for w in stages.water_lines(sk) if w["line"]["id"] == "brook")
        self.assertEqual(len(w["falls"]), 3)
        self.assertLessEqual(len(w["pts"]), len(plain["pts"]) + 7)
        slope = np.linspace(90.0, 60.0, len(w["pts"]))  # an even slope
        bed = stages.step_bed(slope, w["falls"])
        self.assertTrue(np.all(np.diff(bed) <= 0))
        self.assertTrue(np.all(bed <= slope + 1e-9), "never above the land")
        for crest, foot, end in w["falls"]:
            self.assertAlmostEqual(float(np.hypot(*(w["pts"][foot] - w["pts"][crest]))), stages.FALL_RUN_M, places=2)
            self.assertAlmostEqual(bed[foot], slope[end])
            self.assertAlmostEqual(bed[foot], bed[end])
            self.assertGreater(bed[crest] - bed[foot], 4.0)

    def test_falls_share_the_drop_evenly(self):
        falls = [(0, 1, 4), (4, 5, 8), (8, 9, 12)]
        late = np.concatenate([np.full(11, 40.0), [35.0, 31.0, 30.0]])  # level land, then a drop
        bed = stages.step_bed(late, falls)
        np.testing.assert_allclose([bed[c] - bed[f] for c, f, _ in falls], [3.0, 3.0, 3.0])
        np.testing.assert_allclose(bed[[4, 8, 12]], [37.0, 34.0, 31.0])
        self.assertEqual(bed[13], 30.0, "after the last pool the land is followed again")
        early = np.concatenate([[40.0, 30.0], np.full(11, 28.0)])  # a drop, then level land
        self.assertTrue(np.all(stages.step_bed(early, falls) <= early))
        apart = stages.step_bed(np.linspace(40.0, 27.0, 14), [(0, 1, 4), (6, 7, 10)])
        self.assertAlmostEqual(apart[4], 36.0, msg="separate falls do not share")

    def test_the_banks_below_a_fall_leave_its_crest_standing(self):
        pts = np.array([[0.0, 0.0], [10.0, 0.0], [20.0, 0.0], [21.5, 0.0], [40.0, 0.0]])
        x, z = np.array([12.0, 19.0, 19.0, 23.0, 200.0]), np.array([12.0, 6.0, 14.0, 6.0, 9.0])
        d, seg, t = np.array([12.0, 6.0, 14.0, 6.0, 9.0]), np.array([3, 2, 3, 3, 3]), np.full(5, 0.5)
        stages.hold_crests(x, z, pts, [(2, 3, 4)], d, seg, t)
        np.testing.assert_array_equal(seg, [1, 1, 1, 3, 3])  # beside and behind the crest: the water above it
        np.testing.assert_array_equal(t, [1.0, 1.0, 1.0, 0.5, 0.5])
        np.testing.assert_allclose(d[:3], np.hypot(x[:3] - 20.0, z[:3]))

    def test_the_water_file_names_the_falls(self):
        sk = self._stepped()
        rivers = {r["id"]: r for r in water.document(sk)["rivers"]}
        self.assertNotIn("falls", rivers["rill"])
        for f in rivers["brook"].get("falls", []):
            self.assertGreaterEqual(f["top"] - f["bottom"], stages.MIN_FALL_M)
            self.assertAlmostEqual(f["dir"][0], -1.0, places=2)
        self.assertEqual(water.check(water.document(sk), sk), [])

    def test_too_many_steps_are_an_error(self):
        with self.assertRaises(ValueError):
            stages.water_lines(self._stepped(count=400))

    def test_level_never_rises_and_stays_above_the_bed(self):
        bed = np.array([10.0, 9.0, 9.0, 9.0, 8.0])
        depth = np.array([0.3, 0.5, 0.8, 1.0, 1.2])  # deepens downstream on a flat bed
        lv = stages.water_level(bed, depth)
        self.assertTrue(np.all(np.diff(lv) <= 0))
        self.assertTrue(np.all(lv > bed))
        np.testing.assert_allclose(lv, [10.3, 9.5, 9.5, 9.5, 9.2])

    def test_carve_profile(self):
        cfg = sketch()["rivers"]
        d = np.array([0.0, 3.0, 4.0 + 10.0, 60.0, 149.0, 400.0])
        h0 = np.full(6, 100.0)
        bed, width, surface = np.full(6, 80.0), np.full(6, 8.0), np.full(6, 81.0)
        v = stages.carve(h0, d, bed, width, surface, cfg, valley=True)
        self.assertEqual(v[0], 80.0)
        self.assertEqual(v[1], 80.0)
        self.assertAlmostEqual(v[2], 80.0 + 10.0 * math.tan(math.radians(30.0)))
        self.assertGreaterEqual(v[3], 100.0 - 12.0)
        self.assertLess(v[3], 100.0)
        self.assertEqual(v[5], 100.0, "nothing beyond the valley")
        low = stages.carve(np.full(6, 82.0), d, bed, width, surface, cfg, valley=True)
        self.assertTrue(np.all(low[3:] >= 81.0), "the valley never goes below the water surface")
        nv = stages.carve(h0, d, bed, width, surface, cfg, valley=False)
        self.assertEqual(nv[3], 100.0, "no valley without the flag")

    def test_run_records_and_levels(self):
        sk = sketch()
        c = run(sk, Grid.crop(1000, 1000, 512, 4), sk["world_seed"], until="rivers")
        rec = {r["id"]: r for r in c.water["rivers"]}
        self.assertEqual(set(rec), {"brook", "brook_low", "ditch", "rill"})
        for r in rec.values():
            lv = np.array(r["level"])
            self.assertTrue(np.all(np.diff(lv) <= 1e-9), f"{r['id']} level rises")
            self.assertEqual(len(r["centre"]), len(lv))
        self.assertAlmostEqual(rec["brook_low"]["level"][0], sk["lake"]["level"], places=6)

    def test_bed_is_cut_into_the_grid(self):
        sk = sketch()
        g = Grid.crop(1400, 1000, 128, 2)
        before = run(sk, g, sk["world_seed"], until="lake").layers["height"]
        after = run(sk, g, sk["world_seed"], until="rivers").layers["height"]
        self.assertTrue(np.all(after <= before + 1e-12), "carving only lowers")
        x, z = g.coords()
        on_line = np.abs(z - 1000.0) < 1.0
        rec = {r["id"]: r for r in run(sk, g, sk["world_seed"], until="rivers").water["rivers"]}["brook"]
        self.assertLessEqual(after[on_line].max(), max(rec["level"]))

    def test_a_rim_does_not_fill_a_lower_lake(self):
        lake = lambda x, level: {"id": str(x), "x": x, "z": 0.0, "a": 50.0, "b": 50.0, "level": level, "rim": {"height_m": 0.5, "width_m": 7.0, "slope": 0.12}}
        high, low = lake(0.0, 125.0), lake(160.0, 117.0)
        x, z = np.linspace(0.0, 210.0, 211), np.zeros(211)
        h = np.where(np.abs(x - 160.0) < 50.0, 110.0, 112.0)
        out = stages.lake_rim(h, x, z, high, np.full(211, np.inf), [low])
        self.assertTrue(np.all(out[np.abs(x - 160.0) < 50.0] == 110.0), "the lower lake keeps its bed")
        self.assertAlmostEqual(out[55], 125.5, places=1, msg="the higher one keeps its bank")
        self.assertLess(out[109], 118.0, "and that ends in a bank of the lower one")
        back = stages.lake_rim(h, x, z, low, np.full(211, np.inf), [high])
        self.assertGreater(back[105], 117.0, "a higher lake does not cut the rim of a lower one")

    def test_a_rim_holds_the_lake_where_rivers_pass(self):
        sk = sketch()
        lk = sk["lake"]
        run_at = lambda k: run(k, Grid.full(k["size_m"], 4), k["world_seed"], until="rivers")
        before = run_at(sk)
        lk["rim"] = {"height_m": 0.5, "width_m": 8.0, "slope": 0.33}
        after = run_at(sk)
        x, z, h = after.x, after.z, after.layers["height"]
        d = geometry.ellipse_edge_distance(x, z, lk["x"], lk["z"], lk["a"], lk["b"])
        outside = geometry.ellipse_rho(x, z, lk["x"], lk["z"], lk["a"], lk["b"]) >= 1.0
        bank = outside & (d > 3.0) & (d < 8.0)
        for w in stages.water_lines(sk):
            bank &= geometry.polyline_distance(after.grid, w["pts"], 30.0) >= 30.0
        self.assertTrue(bank.any())
        self.assertGreaterEqual(h[bank].min(), lk["level"] + 0.5 - 1e-6)
        far = outside & (d > 8.0 + 60.0)
        for w in stages.water_lines(sk):
            far &= geometry.polyline_distance(after.grid, w["pts"], 300.0) >= 300.0
        np.testing.assert_allclose(h[far], before.layers["height"][far])

    def test_stream_has_no_valley(self):
        sk = sketch()
        g = Grid(1450.0 + 60.0, 600.0, 2.0, 1, 1)  # 60 m east of the rill
        a = run(sk, g, sk["world_seed"], until="lake").layers["height"]
        b = run(sk, g, sk["world_seed"], until="rivers").layers["height"]
        np.testing.assert_array_equal(a, b)

    def test_crop_equals_full_window(self):
        sk = sketch()
        full = Grid.full(sk["size_m"], 4)
        crop = Grid.crop(900, 1100, 512, 4)
        r, c = crop.offset_in(full)
        hf = run(sk, full, 1, until="rivers").layers["height"][r : r + crop.nz, c : c + crop.nx]
        np.testing.assert_array_equal(run(sk, crop, 1, until="rivers").layers["height"], hf)


if __name__ == "__main__":
    unittest.main()
