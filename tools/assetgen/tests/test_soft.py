import math
import unittest

from tools.assetgen.soft import lump, slab
from tools.assetgen.tests import test_turned
from tools.assetgen.tests.test_blade import volume

BAY = [[0, 0], [0.3, 0], [0.3, 0.3], [0.2, 0.3], [0.2, 0.1], [0.1, 0.1], [0.1, 0.3], [0, 0.3]]


class SoftTest(unittest.TestCase):
    assert_closed = test_turned.TurnedTest.assert_closed

    def test_a_slab_is_closed_whichever_way_its_outline_runs(self):
        for outline in (BAY, BAY[::-1]):
            points, faces = slab(outline, 0.02, 0.01)
            self.assert_closed(faces)
            area = 0.3 * 0.3 - 0.1 * 0.2
            self.assertGreater(volume(points, faces), area * 0.02 * 0.7)
            self.assertLess(volume(points, faces), area * 0.02)

    def test_its_rim_stays_inside_the_outline(self):
        points, _ = slab(BAY, 0.02, 0.01)
        self.assertTrue(all(-1e-9 <= x <= 0.3 + 1e-9 and abs(y) <= 0.01 + 1e-9 for x, y, _ in points))

    def test_a_corner_can_have_a_narrower_rim(self):
        wide = slab([[0, 0], [1, 0], [1, 1], [0, 1]], 0.1, 0.2)[0]
        narrow = slab([[0, 0, 0.05], [1, 0], [1, 1], [0, 1]], 0.1, 0.2)[0]
        self.assertGreater(min(p[0] for p in wide[-4:]), min(p[0] for p in narrow[-4:]))

    def test_a_lump_is_closed_uneven_and_the_same_every_time(self):
        points, faces = lump([0.1, 0.06, 0.08], 3)
        self.assert_closed(faces)
        full = math.pi / 6 * 0.1 * 0.06 * 0.08
        self.assertTrue(0.55 * full < volume(points, faces) < 1.15 * full)
        self.assertEqual(points, lump([0.1, 0.06, 0.08], 3)[0])
        self.assertNotEqual(points, lump([0.1, 0.06, 0.08], 4)[0])


if __name__ == "__main__":
    unittest.main()
