import os
import tempfile
import unittest

import numpy as np

from tools.assetgen import banner, glb

HANGS = {"name": "a", "cloth": {"size_m": [2, 5], "at": [0, 6, 0.3]}, "bars": [[[0, 0, 0], [0, 7, 0], 0.1, 0.05], [[-1, 6, 0.3], [1, 6, 0.3], 0.04, 0.04]]}
FLIES = {"name": "b", "cloth": {"size_m": [6, 4], "at": [0, 9, 0], "flies": True}}


class Banner(unittest.TestCase):
    def test_the_cloth_is_held_where_its_freedom_is_nothing(self):
        pos, _, _, free, _ = banner.cloth(HANGS["cloth"])
        np.testing.assert_allclose(pos[free == 0][:, 1], 6)
        np.testing.assert_allclose(pos[free == 1][:, 1], 1)
        pos, _, _, free, _ = banner.cloth(FLIES["cloth"])
        np.testing.assert_allclose(pos[free == 0][:, 0], 0)
        np.testing.assert_allclose(pos[free == 1][:, 0], 6)

    def test_faces_look_along_their_normals(self):
        for pos, nrm, _, _, idx in banner.build(HANGS).values():
            a, b, c = np.moveaxis(pos[idx.reshape(-1, 3)], 1, 0)
            out = np.einsum("ij,ij->i", np.cross(b - a, c - a), nrm[idx.reshape(-1, 3)].mean(axis=1))
            self.assertGreater(out.min(), 0)

    def test_a_bar_is_closed(self):
        pos, _, _, _, idx = banner.bar([0, 0, 0], [0, 2, 1], 0.3, 0.1)
        a, b, c = np.moveaxis(pos[idx.reshape(-1, 3)], 1, 0)
        np.testing.assert_allclose(np.cross(b - a, c - a).sum(axis=0), 0, atol=1e-9)

    def test_the_file_names_its_materials(self):
        with tempfile.TemporaryDirectory() as d:
            path = os.path.join(d, "a.glb")
            with open(path, "wb") as f:
                f.write(banner.glb_bytes(banner.build(HANGS)))
            found = glb.meshes(path)
            self.assertEqual({k: m["primitives"][0]["material"] for k, m in found.items()}, {"bar": "bar", "cloth": "cloth"})
            self.assertAlmostEqual(glb.stats(path)["max"][1], 7, places=5)


if __name__ == "__main__":
    unittest.main()
