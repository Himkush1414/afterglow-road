"""Tests of tools.assetgen.grain (stdlib only: the texture needs numpy)."""
import math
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

    def test_bark_closes_round_the_log(self):
        for radius, times in ((0.02, 1), (0.29, 3)):
            sides = 24
            metres = 2 * math.pi * radius / times
            seen = []
            for k in range(sides):
                turn = -math.pi + 2 * math.pi * (k + 0.5) / sides
                n = (math.cos(turn), 0.0, math.sin(turn))
                centre = (n[0] * radius, 0.0, n[2] * radius)
                seen.append(grain.bark_coords(centre, centre, n, radius, (0.0, 0.0))[0])
            steps = [b - a for a, b in zip(seen, seen[1:])]
            self.assertAlmostEqual(min(steps), max(steps))
            self.assertAlmostEqual(seen[-1] + steps[0] - seen[0], times)
            up = grain.bark_coords((radius, metres, 0.0), (radius, 0.0, 0.0), (1, 0, 0), radius, (0.0, 0.0))
            self.assertAlmostEqual(up[1], 1.0)

    def test_corners_of_two_faces_meet(self):
        r, half = 0.1, math.pi / 24
        def corner(turn, at):
            n = (math.cos(turn), 0.0, math.sin(turn))
            c = (n[0] * r * math.cos(half), 0.0, n[2] * r * math.cos(half))
            return grain.bark_coords((r * math.cos(at), 0.0, r * math.sin(at)), c, n, r, (0.0, 0.0))[0]
        self.assertAlmostEqual(corner(0.0, half), corner(2 * half, half), places=3)

    def test_parts_start_at_different_places(self):
        places = {tuple(round(x, 3) for x in grain.offset(i)) for i in range(40)}
        self.assertEqual(len(places), 40)


if __name__ == "__main__":
    unittest.main()
