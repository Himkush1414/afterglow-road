"""Line icons from hand-made flat views."""
import os
import tempfile
import unittest

import numpy as np
from PIL import Image

from tools.assetgen import icon_lines

A, B, C = (200, 100, 50), (40, 80, 160), (10, 200, 10)


def _view(speck=None, loose=None):
    """64 px view: square A (raw 16..47) holding square B (24..39)."""
    img = np.zeros((64, 64, 4), np.uint8)
    img[16:48, 16:48] = A + (255,)
    img[24:40, 24:40] = B + (255,)
    if speck:
        y, x = speck
        img[y : y + 2, x : x + 2] = C + (255,)
    if loose:
        y, x = loose
        img[y : y + 2, x : x + 2] = C + (255,)
    return img


class IconLinesTest(unittest.TestCase):
    def test_outline_and_inner_boundary_drawn_interiors_empty(self):
        icon = icon_lines.line_icon(_view(), 32, 2)
        a = icon[..., 3]
        self.assertGreater(a[8, 16], 200)  # outer edge (raw row 16)
        self.assertGreater(a[12, 16], 200)  # A/B edge (raw row 24)
        self.assertEqual(a[10, 16], 0)  # inside A, between the lines
        self.assertEqual(a[16, 16], 0)  # middle of B
        self.assertEqual(a[0, 0], 0)  # background
        self.assertEqual(a[16, 2], 0)

    def test_one_stroke_width_everywhere(self):
        a = icon_lines.line_icon(_view(), 32, 2)[..., 3] / 255.0
        self.assertAlmostEqual(a[4:11, 16].sum(), 2.0, delta=0.5)  # across the outline
        self.assertAlmostEqual(a[11:14, 16].sum(), 2.0, delta=0.5)  # across the inner edge

    def test_small_regions_are_cleaned(self):
        kept = icon_lines.line_icon(_view(speck=(43, 19)), 32, 1, min_area=0)[..., 3]
        self.assertGreater(kept[21, 10], 0)  # a 2 x 2 speck draws a ring without cleaning
        clean = icon_lines.line_icon(_view(speck=(43, 19)), 32, 1, min_area=10)[..., 3]
        self.assertEqual(clean[21, 10], 0)
        loose = icon_lines.line_icon(_view(loose=(4, 4)), 32, 1, min_area=10)[..., 3]
        self.assertEqual(loose[2, 2], 0)  # a loose speck vanishes into the background

    def test_speck_takes_the_neighbour_it_touches_most(self):
        lab = icon_lines.labels(_view(speck=(43, 19)))
        merged = icon_lines.merge_small(lab, 10)
        self.assertEqual(merged[43, 19], lab[30, 18])  # colour A, not background
        self.assertEqual(int((merged != lab).sum()), 4)

    def test_colour_and_size(self):
        icon = icon_lines.line_icon(_view(), 16, 1, colour=(1, 2, 3))
        self.assertEqual(icon.shape, (16, 16, 4))
        self.assertTrue((icon[icon[..., 3] > 0][:, :3] == (1, 2, 3)).all())
        with self.assertRaises(ValueError):
            icon_lines.line_icon(_view(), 24, 1)

    def test_files_are_deterministic(self):
        with tempfile.TemporaryDirectory() as d:
            raw = os.path.join(d, "raw")
            os.makedirs(raw)
            Image.fromarray(_view(speck=(43, 19)), "RGBA").save(os.path.join(raw, "item_a.png"))
            outs = []
            for run in ("one", "two"):
                out = os.path.join(d, run)
                icon_lines.main(["--raw", raw, "--out", out, "--size", "32", "--stroke", "1.5", "--min-area", "10"])
                with open(os.path.join(out, "item_a.png"), "rb") as f:
                    outs.append(f.read())
            self.assertEqual(outs[0], outs[1])


if __name__ == "__main__":
    unittest.main()
