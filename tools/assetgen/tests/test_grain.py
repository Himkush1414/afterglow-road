"""Tests of tools.assetgen.grain (stdlib only: the texture needs numpy)."""
import unittest

from tools.assetgen import grain


class GrainTest(unittest.TestCase):
    def test_grain_runs_along_the_longest_side(self):
        self.assertEqual(grain.grain_axis({"shape": "box", "size": [2.0, 0.2, 0.3]}), 0)
        self.assertEqual(grain.grain_axis({"shape": "box", "size": [0.1, 0.2, 0.3]}), 2)
        self.assertEqual(grain.grain_axis({"shape": "cyl", "r": 1.0}), 1)

    def test_lines_follow_the_part(self):
        start = (0.0, 0.0)
        a = grain.coords((0.0, 0.05, 0.1), (0, 0, 1), 0, start)
        b = grain.coords((grain.LONG_M, 0.05, 0.1), (0, 0, 1), 0, start)
        self.assertAlmostEqual(b[0] - a[0], 1.0)
        self.assertAlmostEqual(a[1], b[1])
        c = grain.coords((0.0, 0.05 + grain.WIDE_M, 0.1), (0, 0, 1), 0, start)
        self.assertAlmostEqual(c[1] - a[1], 1.0)
        self.assertAlmostEqual(c[0], a[0])

    def test_an_end_shows_the_fibres_from_their_tips(self):
        start = (0.0, 0.0)
        a = grain.coords((1.0, 0.0, 0.0), (1, 0, 0), 0, start)
        b = grain.coords((1.0, 0.1, 0.0), (1, 0, 0), 0, start)
        self.assertGreater(abs(b[0] - a[0]) * grain.LONG_M, 0.5)

    def test_parts_start_at_different_places(self):
        places = {tuple(round(x, 3) for x in grain.offset(i)) for i in range(40)}
        self.assertEqual(len(places), 40)


if __name__ == "__main__":
    unittest.main()
