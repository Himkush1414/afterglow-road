import unittest
from collections import Counter

from tools.assetgen.blade import blade

HEAD = [[-0.05, 0.24, 0.28, 0.03, 0], [0.03, 0.22, 0.3, 0.04, 0], [0.12, 0.18, 0.33, 0, 0.03]]


def volume(verts, faces):
    total = 0.0
    for f in faces:
        a = verts[f[0]]
        for b, c in zip(f[1:], f[2:]):
            b, c = verts[b], verts[c]
            total += (
                a[0] * (b[1] * c[2] - b[2] * c[1])
                - a[1] * (b[0] * c[2] - b[2] * c[0])
                + a[2] * (b[0] * c[1] - b[1] * c[0])
            ) / 6
    return total


class BladeTest(unittest.TestCase):
    def assert_closed(self, faces):
        edges = Counter((a, b) for f in faces for a, b in zip(f, f[1:] + f[:1]))
        self.assertTrue(all(n == 1 for n in edges.values()), "each edge once per direction")
        self.assertTrue(all((b, a) in edges for a, b in edges), "each edge has two faces")

    def test_a_sharp_head_is_closed_and_faces_out(self):
        verts, faces = blade(HEAD, 6)
        self.assert_closed(faces)
        self.assertGreater(volume(verts, faces), 1e-5)

    def test_a_blunt_head_is_closed_and_faces_out(self):
        verts, faces = blade(HEAD[:2], 3)
        self.assert_closed(faces)
        self.assertAlmostEqual(volume(verts, faces), 0.08 * 0.06 * 0.035, delta=2e-5)

    def test_the_edge_is_sharp_and_curved(self):
        verts, _ = blade(HEAD, 6)
        edge = [v for v in verts if v[2] == 0]
        self.assertEqual(len(edge), 7)
        self.assertAlmostEqual(max(v[0] for v in edge), 0.15)
        self.assertAlmostEqual(edge[0][0], 0.12)
        self.assertAlmostEqual(edge[-1][0], 0.12)

    def test_bad_sections_are_refused(self):
        for sections, rows in ((HEAD[:1], 3), (HEAD, 0), (HEAD[::-1], 3)):
            with self.assertRaises(ValueError):
                blade(sections, rows)


if __name__ == "__main__":
    unittest.main()
