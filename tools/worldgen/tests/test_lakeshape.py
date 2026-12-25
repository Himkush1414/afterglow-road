"""Irregular lakes: outline, signed distances, bed, shores and reeds."""
import math
import unittest

import numpy as np

from tools.worldgen import geometry, lakeshape, objects, stages
from tools.worldgen.grid import Grid
from tools.worldgen.tests.sample import run, sketch

SHORE = {"seed": 2, "cell_m": 4, "step_m": 8, "warp": 1.3, "rough": 0.62, "blend_wavelength": 70, "blend_share": [0.25, 1.5], "hold": []}
BED = {"shelf_m": [3, 14], "shelf_wavelength": 70, "wade_m": 1.2, "drop_m": 16, "deeps_wavelength": 90, "shoal_share": 0.35, "rough_m": 0.5}


def lake(**shore):
    return dict(sketch()["lake"], shore=dict(SHORE, **shore), bed=BED, max_depth=7.0)


def area_and_index(p):
    q = np.roll(p, -1, 0)
    area = abs((p[:, 0] * q[:, 1] - q[:, 0] * p[:, 1]).sum()) / 2.0
    return area, np.hypot(*(q - p).T).sum() / (2.0 * math.sqrt(math.pi * area))


class LakeShapeTest(unittest.TestCase):
    def test_the_outline_is_irregular_and_keeps_the_area(self):
        lk = lake()
        plain = area_and_index(geometry.ellipse_outline(lk["x"], lk["z"], lk["a"], lk["b"], 200))
        area, index = area_and_index(lakeshape.outline(lk))
        self.assertLess(plain[1], 1.1)
        self.assertGreater(index, 1.3, "bays and points")
        self.assertAlmostEqual(area / plain[0], 1.0, delta=0.08)

    def test_signed_distance_agrees_with_the_outline(self):
        lk = lake()
        p = lakeshape.outline(lk)
        self.assertLess(np.abs(lakeshape.signed_distance(p[:, 0], p[:, 1], lk)).max(), 1.5)
        x, z = np.meshgrid(np.arange(600, 1400, 25.0), np.arange(700, 1300, 25.0))
        sd = lakeshape.signed_distance(x, z, lk)
        exact = geometry.points_polyline_distance(x, z, np.vstack([p, p[:1]]))
        near = exact < 120.0
        np.testing.assert_allclose(np.abs(sd)[near], exact[near], atol=2.5)
        self.assertTrue((sd < 0).any() and (sd > 0).any())
        far = lakeshape.signed_distance(np.array([5000.0]), np.array([5000.0]), lk)
        self.assertGreater(far[0], 1000.0)

    def test_a_held_spot_keeps_the_ellipse(self):
        lk = lake(hold=[[1200, 1000, 60]])  # the eastern end, where a river comes in
        self.assertLess(abs(float(lakeshape.signed_distance(1200.0, 1000.0, lk))), 25.0)

    def test_beds_make_a_flooded_field(self):
        lk = lake()
        beds = {"spacing_m": 16, "share": 0.45, "above_m": 0.3, "deep_m": 0.8, "turn_deg": 0, "wander_m": 0, "breaks_m": 40, "open": [{"x": lk["x"], "z": lk["z"], "r": 30}]}
        field = dict(lk, bed=dict(BED, beds=beds))
        z = lk["z"] + np.arange(-60.0, 60.0, 0.5)
        x = np.full(z.shape, lk["x"] + 60.0)
        d = np.maximum(-lakeshape.signed_distance(x, z, lk), 0.0)
        inner = d > 10.0
        depth = lakeshape.bed_depth(x, z, field, d)[inner]
        self.assertGreater(inner.sum(), 100)
        self.assertGreater((depth < 0.0).mean(), 0.1, "beds above the water")
        self.assertGreater((depth > 0.6).mean(), 0.2, "furrows between")
        self.assertLessEqual(depth.max(), 0.81)
        self.assertGreaterEqual(depth.min(), -0.31)
        edge = lakeshape.bed_depth(x, z, lk, np.full(z.shape, 2.0))
        np.testing.assert_allclose(lakeshape.bed_depth(x, z, field, np.full(z.shape, 2.0)), edge, err_msg="the shore stays")
        mid = [np.array([v]) for v in (lk["x"], lk["z"], 60.0)]
        np.testing.assert_allclose(lakeshape.bed_depth(mid[0], mid[1], field, mid[2]), lakeshape.bed_depth(mid[0], mid[1], lk, mid[2]), err_msg="open water stays")

    def test_the_bed_has_a_shelf_a_drop_and_deeps(self):
        lk = lake()
        x, z = np.meshgrid(np.arange(700, 1300, 4.0), np.arange(800, 1200, 4.0))
        sd = lakeshape.signed_distance(x, z, lk)
        depth = lakeshape.bed_depth(x, z, lk, -sd)
        wade, deep = (sd < -1) & (sd > -3), sd < -30
        self.assertLess(depth[wade].max(), 2.0, "one can wade in everywhere")
        self.assertGreater(np.ptp(depth[deep]), 2.0, "deeps and shoals")
        self.assertGreater(depth[sd < -1].min(), 0.0, "all of it is under water")
        self.assertLessEqual(depth[sd < 0].max(), lk["max_depth"] + BED["rough_m"])

    def test_named_shallow_and_steep_places(self):
        lk = lake()
        ring = lakeshape.outline(lk)
        x, z = ring[:1].T
        d = np.array([6.0])
        shallow = dict(lk, bed=dict(BED, wide=[{"x": float(x[0]), "z": float(z[0]), "r": 40, "share": 2.0}]))
        steep = dict(lk, bed=dict(BED, steep=[{"x": float(x[0]), "z": float(z[0]), "r": 40}]))
        self.assertLess(lakeshape.bed_depth(x, z, shallow, d)[0], 1.6)
        self.assertGreater(lakeshape.bed_depth(x, z, steep, d)[0], lakeshape.bed_depth(x, z, shallow, d)[0] + 1.0)

    def test_the_stages_use_the_shape(self):
        sk = sketch()
        sk["lake"] = lake(hold=[[1200, 1000, 60], [800, 1000, 60]])
        g = Grid(700.0, 800.0, 4.0, 151, 101)
        ctx = run(sk, g, sk["world_seed"], until="lake")
        wet = lakeshape.signed_distance(ctx.x, ctx.z, sk["lake"]) < -1.0
        h = ctx.layers["height"]
        self.assertLess(h[wet].max(), sk["lake"]["level"])
        self.assertEqual(len(ctx.water["lakes"][0]["polygon"]), len(lakeshape.outline(sk["lake"])))
        inside = geometry.lakes_rho(ctx.x, ctx.z, [sk["lake"]]) < 1.0
        np.testing.assert_array_equal(inside, lakeshape.signed_distance(ctx.x, ctx.z, sk["lake"]) < 0.0)
        pts = np.array([[1000.0, 1000.0], [900.0, 992.0]])
        own = [h[int((z - 800) / 4), int((x - 700) / 4)] for x, z in pts]
        np.testing.assert_allclose(stages.lake_basin(np.zeros(2), pts[:, 0], pts[:, 1], sk["lake"]), own, atol=1e-2)

    def test_reeds_stand_just_inside_the_shore(self):
        sk = sketch()
        lk = lake()
        x, z, want = objects.reed_shore(np.random.default_rng(1), sk, lk)
        self.assertEqual(x.size, want)
        sd = lakeshape.signed_distance(x, z, lk)
        self.assertLess(sd.max(), 1.0)
        self.assertGreater(sd.min(), -4.0)


if __name__ == "__main__":
    unittest.main()
