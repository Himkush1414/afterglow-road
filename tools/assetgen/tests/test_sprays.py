import json
import os
import tempfile
import unittest

import numpy as np
from PIL import Image, ImageDraw

from tools.assetgen import sprays

SIZE = 1024


def sheet(root):
    """A sheet with two upright leaves and a speck."""
    mask = Image.new("L", (SIZE, SIZE), 0)
    pen = ImageDraw.Draw(mask)
    pen.ellipse((150, 100, 350, 900), fill=255)
    pen.ellipse((600, 200, 800, 900), fill=255)
    pen.ellipse((480, 20, 500, 40), fill=255)
    mask.save(os.path.join(root, "a.png"))
    Image.new("RGB", (SIZE, SIZE), (60, 140, 40)).save(os.path.join(root, "c.png"))
    Image.new("RGB", (SIZE, SIZE), (128, 128, 255)).save(os.path.join(root, "n.png"))
    return {
        "name": "leafy", "colour": "c.png", "opacity": "a.png", "normal": "n.png", "base": "bottom", "grid": 2, "seed": 3,
        "side_twigs": 4, "leaves": 4, "leaf_px": 120, "leaf_deg": 50, "twig_deg": 50, "reach": 0.5, "mean": [80, 100, 50],
    }  # fmt: skip


class Sprays(unittest.TestCase):
    def test_leaves_are_cut_out_lying_and_specks_left(self):
        with tempfile.TemporaryDirectory() as root:
            cut = sprays.cut_out(sheet(root), root)
        self.assertEqual(len(cut), 2)
        for rgba, _ in cut:
            self.assertEqual(rgba.shape[1], sprays.WORK)
            self.assertLess(rgba.shape[0], sprays.WORK * 0.6)

    def test_small_twigs_carry_the_leaves_of_a_side_twig(self):
        rng = np.random.default_rng(1)
        a = {"sub_twigs": 5, "twig_deg": 50, "reach": 0.5}
        twig = [(100.0 + 20.0 * k, 200.0) for k in range(12)]
        small = sprays.branch_out(rng, twig, a, 512)
        self.assertEqual(len(small), 5)
        ends = [t[-1][1] - t[0][1] for t in small[:4]]
        self.assertTrue(ends[0] * ends[1] < 0 and ends[1] * ends[2] < 0, "left and right in turn")
        self.assertTrue(all(t[0][1] == 200.0 and t[0][0] <= twig[-1][0] for t in small), "they start on the twig")

    def test_small_twigs_make_room_for_smaller_leaves(self):
        with tempfile.TemporaryDirectory() as root:
            a = sheet(root)
            few, _ = sprays.atlas(a, 256, root)
            many, _ = sprays.atlas({**a, "sub_twigs": 4, "leaf_px": 50}, 256, root)
        share = [(img[..., 3] > 127).mean() for img in (few, many)]
        self.assertGreater(share[1], 0.5 * share[0], "about as much of the card is covered")

    def test_atlas_has_clear_edges_and_the_wanted_mean(self):
        with tempfile.TemporaryDirectory() as root:
            a = sheet(root)
            ca, nra = sprays.atlas(a, 256, root)
            again, _ = sprays.atlas(a, 256, root)
        self.assertTrue((ca == again).all())
        self.assertEqual(nra.shape, (256, 256, 4))
        for y in (0, 128):  # nothing touches a cell's top, so no line shows on a card
            self.assertEqual(ca[y : y + 2, :, 3].max(), 0)
        for row in range(2):
            for col in range(2):
                cell = ca[row * 128 : row * 128 + 128, col * 128 : col * 128 + 128, 3]
                self.assertGreater((cell > 127).mean(), 0.1)
        got = np.array(sprays.leaves.mean_opaque_albedo(ca))
        self.assertLess(np.abs(got - a["mean"]).max(), 4)

    def test_other_atlases_stay_in_the_manifest(self):
        with tempfile.TemporaryDirectory() as root:
            with open(os.path.join(root, "tree_leaves.json"), "w", encoding="ascii") as f:
                json.dump({"category": "tree", "size": 128, "atlases": [{"name": "old", "grid": 2, "mean_albedo": [1, 2, 3]}]}, f)
            m = sprays.write({"category": "tree", "size": 128, "atlases": [sheet(root)]}, root, root)
            self.assertEqual([a["name"] for a in m["atlases"]], ["old", "leafy"])
            self.assertTrue(os.path.isfile(os.path.join(root, "lo", "tree_leafy_nra.png")))


if __name__ == "__main__":
    unittest.main()
