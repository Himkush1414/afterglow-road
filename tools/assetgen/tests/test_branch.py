import math
import unittest
from collections import Counter

from tools.assetgen.branch import branch
from tools.assetgen.tests.test_blade import volume

STICK = {
    "r": 0.02, "r2": 0.012, "len": 0.8, "sides": 6, "rings": 6, "bend_m": 0.03, "ridge": 0.15,
    "shade": 0.3, "seed": 4, "twigs": [[0.6, 40, 50, 0.15, 0.007]],
}
PLAIN = {"r": 0.1, "r2": 0.1, "len": 2.0, "sides": 24, "rings": 2}


class BranchTest(unittest.TestCase):
    def test_every_piece_is_closed_and_faces_out(self):
        verts, faces, tones = branch(STICK)
        edges = Counter((a, b) for f in faces for a, b in zip(f, f[1:] + f[:1]))
        self.assertTrue(all(n == 1 for n in edges.values()), "each edge once per direction")
        self.assertTrue(all((b, a) in edges for a, b in edges), "each edge has two faces")
        self.assertEqual(len(faces), len(tones))
        self.assertGreater(volume(verts, faces), 0.0)

    def test_a_plain_one_is_a_cylinder(self):
        verts, faces, tones = branch(PLAIN)
        self.assertAlmostEqual(volume(verts, faces), math.pi * 0.01 * 2.0, delta=0.001)
        self.assertEqual(tones.count(None), 2, "two cut ends")

    def test_it_is_crooked_but_ends_on_its_axis(self):
        verts, _, _ = branch({**STICK, "twigs": [], "ridge": 0.0})
        rings = [verts[i : i + 6] for i in range(0, len(verts), 6)]
        off = [math.hypot(sum(v[0] for v in r) / 6, sum(v[2] for v in r) / 6) for r in rings]
        self.assertLess(max(off[0], off[-1]), 1e-6)
        self.assertGreater(max(off), 0.005, "wanders off the straight line")

    def test_the_seed_decides_the_shape(self):
        self.assertEqual(branch(STICK), branch(STICK))
        self.assertNotEqual(branch(STICK)[0], branch({**STICK, "seed": 5})[0])

    def test_bad_numbers_are_refused(self):
        with self.assertRaises(ValueError):
            branch({**STICK, "sides": 2})


if __name__ == "__main__":
    unittest.main()
