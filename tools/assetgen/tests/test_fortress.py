"""Castles: ways through, floors to stand on, the same shape near and far."""
import json
import os
import tempfile
import unittest

import numpy as np

from tools.assetgen import fortress, ruins
from tools.assetgen.tests.test_ruins import hits

PARTS = [
    {"kind": "curtain", "from": [30, 10], "to": [6, 10], "high_m": 10, "thick_m": 3, "breaches": [[0.5, 6, 0.1]]},
    {"kind": "gate", "from": [-5, 10], "to": [5, 10], "high_m": 12, "thick_m": 4, "half_m": 2.5, "spring_m": 3},
    {"kind": "tower", "at": [-14, 10], "r_m": 5, "high_m": 16},
    {"kind": "tower", "at": [-14, -20], "r_m": 4, "high_m": 20, "roof_m": 10},
    {"kind": "tower", "at": [14, -20], "r_m": 6, "high_m": 30, "square": True, "broken_m": 9, "bands_m": [8], "windows": [[0, 12, 0.7]]},
    {"kind": "hall", "at": [0, -20], "size_m": [18, 9], "eave_m": 9, "ridge_m": 14, "windows": 3, "broken_m": 4},
    {"kind": "stones", "at": [0, 0], "r_m": 3, "high_m": 1, "count": 9, "size_m": [0.3, 0.9]},
]
BRIDGE = [{"kind": "bridge", "length_m": 30, "wide_m": 5, "deck_m": 3, "hump_m": 1, "arches": 3, "half_m": 2.4, "spring_m": 0.3, "broken": 1}]


def spec(parts, name="keep"):
    return {"name": name, "seed": 1, "max_tris": 200000, "parts": parts}


class FortressTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.near, cls.far = fortress.build(spec(PARTS)), fortress.build(spec(PARTS), True)
        cls.bridge = fortress.build(spec(BRIDGE))

    def test_same_preset_same_bytes(self):
        again = fortress.build(spec(PARTS))
        self.assertEqual(ruins.glb_bytes(self.near, 1.0), ruins.glb_bytes(again, 1.0))

    def test_the_gate_is_open_near_and_far(self):
        for m in (self.near, self.far):
            for x in (-1.5, 0.0, 1.5):
                self.assertEqual(hits(m, [x, 1.7, 16.0], [0.0, 0.0, -1.0 / 12.0])[1] is None or hits(m, [x, 1.7, 16.0], [0.0, 0.0, -1.0])[1] > 12.0, True, x)
            self.assertLess(hits(m, [4.3, 1.7, 16.0], [0.0, 0.0, -1.0])[1], 5.0, "a wall beside it")

    def test_walls_have_a_walk_and_a_breach(self):
        for m in (self.near, self.far):
            _, first = hits(m, [27.13, 20.0, 10.21], [0.0, -1.0, 0.0])
            self.assertAlmostEqual(20.0 - first, 10.0, delta=0.4)
            self.assertGreater(hits(m, [18.13, 20.0, 10.21], [0.0, -1.0, 0.0])[1], 14.0, "broken down")

    def test_both_models_have_the_same_size(self):
        a, b = (np.asarray(m.pos) for m in (self.near, self.far))
        np.testing.assert_allclose(a.max(0), b.max(0), atol=1.2)
        np.testing.assert_allclose(a.min(0)[[0, 2]], b.min(0)[[0, 2]], atol=2.0)
        self.assertLess(self.far.triangles(), self.near.triangles() / 8)

    def test_faces_turn_the_way_they_look(self):
        for m in (self.near, self.far, self.bridge):
            t = np.asarray(m.idx).reshape(-1, 3)
            p, n = np.asarray(m.pos)[t], np.asarray(m.nrm)[t[:, 0]]
            face = np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0])
            self.assertLess(np.einsum("ij,ij->i", face, n).max(), 2e-3)

    def test_the_bridge_carries_over_open_arches(self):
        for x in np.arange(-14.0, 14.0, 1.0):  # the side that is whole
            _, first = hits(self.bridge, [x + 0.03, 9.0, -1.21], [0.0, -1.0, 0.0])
            self.assertTrue(4.8 < first < 6.2, (x, first))
        for x in (-7.5, 7.5):
            self.assertIsNone(hits(self.bridge, [x, 1.0, 6.0], [0.0, 0.0, -1.0])[1], "water runs through")
        hole = hits(self.bridge, [0.0, 9.0, 2.0], [0.0, -1.0, 0.0])[1]
        self.assertTrue(hole is None or hole > 7.0, "the broken arch")

    def test_files(self):
        with tempfile.TemporaryDirectory() as d:
            preset = os.path.join(d, "p.json")
            with open(preset, "w", encoding="utf-8") as f:
                json.dump({"models": [spec(BRIDGE, "span")]}, f)
            fortress.main(["--preset", preset, "--out", d])
            self.assertEqual(sorted(n for n in os.listdir(d) if n.endswith(".glb")), ["span.glb", "span_far.glb"])


if __name__ == "__main__":
    unittest.main()
