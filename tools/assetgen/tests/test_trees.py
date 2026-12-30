"""Tests of the parts of the tree generator that need no Blender."""
import sys
import types
import unittest
from unittest import mock

for name in ("bpy", "bmesh", "mathutils"):  # only there inside Blender
    if name not in sys.modules:
        stub = types.ModuleType(name)
        stub.Vector = lambda v=(0.0, 0.0, 0.0): types.SimpleNamespace(x=v[0], y=v[1], z=v[2])
        stub.Matrix = stub.Quaternion = object
        stub.noise = None
        sys.modules[name] = stub

from tools.assetgen import trees  # noqa: E402


def trunk(n=11, r=0.5):
    b = trees.Branch(0, 0.0)
    b.points = [types.SimpleNamespace(x=0.0, y=0.0, z=float(i)) for i in range(n)]
    b.radii = [r] * n
    return b


class Place:
    """As much of Blender's Vector as the drawn trees need."""

    def __init__(self, xyz=(0.0, 0.0, 0.0)):
        self.xyz = tuple(xyz)
        self.x, self.y, self.z = self.xyz

    def __mul__(self, k):
        return Place(a * k for a in self.xyz)

    def __add__(self, o):
        return Place(a + b for a, b in zip(self.xyz, o.xyz))

    def __sub__(self, o):
        return self + o * -1.0

    def lerp(self, o, f):
        return self + (o - self) * f

    def normalized(self):
        return self * (1.0 / self.length)

    @property
    def length(self):
        return sum(a * a for a in self.xyz) ** 0.5


class Trees(unittest.TestCase):
    def test_the_trunk_thins_to_a_closed_leader_above_the_lowest_limb(self):
        b = trunk()
        trees.lead(b, 4.0, 0.2)
        self.assertEqual(b.radii[:5], [0.5] * 5, "as before below the crown")
        for low, high in zip(b.radii[4:], b.radii[5:]):
            self.assertLess(high, low)
        self.assertAlmostEqual(b.radii[-1], 0.1)
        self.assertTrue(b.closed)
        self.assertFalse(trunk().closed, "open without a leader, as before")

    def test_limbs_above_the_top_leave_one_after_the_other(self):
        self.assertEqual(trees.limb_height(5.0, 3.0, 8.0, 0.5), 5.0)
        self.assertEqual(trees.limb_height(1.0, 3.0, 8.0, 0.5), 3.0)
        self.assertEqual(trees.limb_height(9.0, 3.0, 8.0, 0.0), 8.0, "all at the top without a spread")
        self.assertEqual(trees.limb_height(9.0, 3.0, 8.0, 0.5), 5.5)
        self.assertEqual(trees.limb_height(9.0, 9.0, 8.0, 0.5), 8.0, "never above it")


    def test_a_drawn_trunk_follows_its_path_and_a_limb_starts_near_its_pad(self):
        with mock.patch.object(trees, "Vector", Place):
            b = trees.drawn_trunk([[0, 0, 0, 1.0], [0.3, 0, 0.4, 0.8], [0.3, 0, 1.0, 0.5]], 10.0, 0.4)
            self.assertEqual([p.xyz for p in b.points], [(0, 0, 0), (3, 0, 4), (3, 0, 10)])
            self.assertEqual([round(r, 3) for r in b.radii], [0.4, 0.32, 0.2])
            self.assertEqual([round(r, 3) for r in b.reach], [0.0, 5.0, 11.0], "metres along the trunk")
            high = trees.nearest_start(b, Place((5.0, 0.0, 9.0)), 0.3)
            low = trees.nearest_start(b, Place((5.0, 0.0, 1.0)), 0.3)
        self.assertGreater(high, 0.8)
        self.assertAlmostEqual(low, 0.3, msg="never below the lowest allowed place")


if __name__ == "__main__":
    unittest.main()
