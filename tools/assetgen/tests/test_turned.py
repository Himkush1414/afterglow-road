import math
import unittest
from collections import Counter

from tools.assetgen.tests.test_blade import volume
from tools.assetgen.turned import lathe, rod

PAIL = [[0.1, 0.0], [0.12, 0.25], [0.115, 0.25], [0.095, 0.01], [0, 0.01]]


class TurnedTest(unittest.TestCase):
    def assert_closed(self, faces):
        edges = Counter((a, b) for f in faces for a, b in zip(f, f[1:] + f[:1]))
        self.assertTrue(all(n == 1 for n in edges.values()), "each edge once per direction")
        self.assertTrue(all((b, a) in edges for a, b in edges), "each edge has two faces")

    def test_a_full_body_has_the_volume_of_its_profile(self):
        verts, faces = lathe([[0.1, 0.0], [0.1, 0.2]], 64)
        self.assert_closed(faces)
        self.assertAlmostEqual(volume(verts, faces), math.pi * 0.01 * 0.2, delta=2e-5)

    def test_a_pail_is_closed_and_hollow(self):
        verts, faces = lathe(PAIL, 16)
        self.assert_closed(faces)
        full = volume(*lathe(PAIL[:2], 16))
        self.assertGreater(volume(verts, faces), 0)
        self.assertLess(volume(verts, faces), full * 0.2)

    def test_a_bent_bar_keeps_its_thickness(self):
        arc = [[0.1 * math.cos(a * math.pi / 8), 0.1 * math.sin(a * math.pi / 8), 0] for a in range(9)]
        verts, faces = rod(arc, 0.004, 6)
        self.assert_closed(faces)
        self.assertGreater(volume(verts, faces), 0)
        for i, v in enumerate(verts):
            self.assertAlmostEqual(math.dist(v, arc[i // 6]), 0.004, places=7)

    def test_a_bar_along_any_axis_and_with_two_radii(self):
        for end in ([0, 0, 1], [0, 1, 0], [1, 0, 0], [0, 0, -1]):
            verts, faces = rod([[0, 0, 0], end], [0.1, 0.05], 8)
            self.assert_closed(faces)
            self.assertGreater(volume(verts, faces), 0)

    def test_wrong_numbers_are_refused(self):
        for bad in (lambda: lathe([[0.1, 0]], 8), lambda: lathe([[0.1, 0], [0, 0.1], [0.1, 0.2]], 8), lambda: rod([[0, 0, 0], [0, 0, 0]], 0.1, 6), lambda: rod([[0, 0, 0], [0, 1, 0]], [0.1], 6)):
            self.assertRaises(ValueError, bad)


if __name__ == "__main__":
    unittest.main()
