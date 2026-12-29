"""Tests of the parts of the tree generator that need no Blender."""
import sys
import types
import unittest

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


if __name__ == "__main__":
    unittest.main()
