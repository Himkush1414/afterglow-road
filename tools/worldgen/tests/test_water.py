"""Water file tests, including T-05-4 on the sample sketch."""
import copy
import json
import os
import subprocess
import sys
import tempfile
import unittest

import numpy as np

from tools.worldgen import geometry, objects, placement, reach, water
from tools.worldgen.grid import Grid
from tools.worldgen.tests.sample import run, sketch

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))


class WaterFileTest(unittest.TestCase):
    def test_T_05_4(self):
        """River levels are non-increasing from source to mouth; the lake level is the sketch level."""
        sk = sketch()
        doc = water.document(sk)
        self.assertEqual(water.check(doc, sk), [])
        self.assertEqual([r["id"] for r in doc["rivers"]], ["brook", "brook_low", "ditch", "rill"])
        for r in doc["rivers"]:
            self.assertTrue(all(b <= a for a, b in zip(r["level"], r["level"][1:])), r["id"])
        self.assertEqual([lk["level"] for lk in doc["lakes"]], [sk["lake"]["level"]])

    def test_a_river_ends_at_the_level_of_its_lake(self):
        """Its bed goes on down to the bed of the lake, the water does not."""
        sk = sketch()
        lk = geometry.lakes(sk)[0]
        brook = next(ln for ln in sk["lines"] if ln["id"] == "brook")
        brook["points"] = [*brook["points"][:-1], [lk["x"], lk["z"]]]
        r = next(r for r in water.document(sk)["rivers"] if r["id"] == "brook")
        inside = geometry.lake_rho(*np.array(r["centre"]).T, lk) < 1.0
        self.assertGreater(inside.sum(), 3)
        self.assertGreaterEqual(np.array(r["level"])[inside].min(), lk["level"])

    def test_check_finds_a_rising_level_and_a_wrong_lake(self):
        sk = sketch()
        doc = copy.deepcopy(water.document(sk))
        doc["rivers"][0]["level"][5] = doc["rivers"][0]["level"][4] + 0.01
        doc["lakes"][0]["level"] = 49.0
        errors = water.check(doc, sk)
        self.assertEqual(len(errors), 2, errors)

    def test_a_second_lake_is_water_everywhere(self):
        """Its bed, level, outline, reeds and tree-free ground all follow."""
        sk = sketch()
        tarn = {"id": "tarn", "x": 1700.0, "z": 1500.0, "level": 40.0, "a": 60.0, "b": 40.0, "max_depth": 3.0, "shore_blend_m": 20.0}
        sk["lakes"] = [tarn]
        doc = water.document(sk)
        self.assertEqual([k["id"] for k in doc["lakes"]], ["pond", "tarn"])
        self.assertEqual(water.check(doc, sk), [])
        doc["lakes"][1]["level"] = 41.0
        self.assertEqual(len(water.check(doc, sk)), 1)
        bed = run(sk, Grid.crop(1700, 1500, 64, 2), sk["world_seed"], until="lake")
        self.assertAlmostEqual(float(bed.layers["height"].min()), 37.0, places=2)
        ctx = run(sk, Grid.full(sk["size_m"], 2), sk["world_seed"], until="roads")
        self.assertGreater(float(reach.water_depth(ctx)[750, 850]), 2.0)
        gd = placement.ground(ctx)
        inside = geometry.ellipse_rho(gd["x"], gd["z"], 1700.0, 1500.0, 60.0, 40.0) < 1.0
        self.assertTrue(gd["water"][inside].all())
        self.assertFalse(gd["usable"][inside].any())
        x, z, want = objects.reed_shore(np.random.default_rng(1), sk, tarn)
        self.assertEqual(x.size, want)
        self.assertTrue(np.all(geometry.ellipse_rho(x, z, 1700.0, 1500.0, 60.0, 40.0) < 1.0))

    def test_schema_and_byte_stable_text(self):
        sk = sketch()
        doc = water.document(sk)
        self.assertEqual(set(doc), {"sea_level_y", "lakes", "rivers"})
        self.assertEqual(set(doc["rivers"][0]), {"id", "kind", "centre", "width", "level"})
        self.assertEqual(water.dumps(doc), water.dumps(water.document(sketch())))
        self.assertEqual(json.loads(water.dumps(doc)), doc)

    def test_cli_writes_and_checks(self):
        with tempfile.TemporaryDirectory() as d:
            s, p, out = os.path.join(d, "s.json"), os.path.join(d, "p.csv"), os.path.join(d, "water.json")
            with open(s, "w", encoding="utf-8") as f:
                json.dump(sketch(), f)
            with open(p, "w", encoding="utf-8") as f:
                f.write("id,x,z,y\nvillage,500,500,0\nfarm,1700,1200,0\n")
            args = [sys.executable, "-m", "tools.worldgen", "water", "--sketch", s, "--pois", p, "--out", out]
            r = subprocess.run(args, cwd=ROOT, capture_output=True, text=True)
            self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
            self.assertIn("WATER CHECK: PASS", r.stdout)
            with open(out, "rb") as f:
                first = f.read()
            subprocess.run(args, cwd=ROOT, capture_output=True, check=True)
            with open(out, "rb") as f:
                self.assertEqual(f.read(), first, "same input, same bytes")


if __name__ == "__main__":
    unittest.main()
