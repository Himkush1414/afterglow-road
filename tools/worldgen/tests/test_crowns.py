"""Leaf colours over the land."""
import copy
import unittest

import numpy as np

from tools.worldgen import crowns, formats
from tools.worldgen.tests.sample import SAMPLE

RED, GOLD, GREEN, PINK = [200, 40, 30], [210, 160, 40], [90, 130, 40], [240, 170, 190]


def sketch(**change):
    sk = copy.deepcopy(SAMPLE)
    sk["crowns"] = {
        "cell_m": 8,
        "drifts": [[300, 1.0], [80, 0.3]],
        "palettes": {"land": [[RED, 5], [GOLD, 3], [GREEN, 2]], "place": [[PINK, 1]]},
        "base": "land",
        **change,
    }
    return sk


def share(img, colour):
    return (img[..., :3] == colour).all(axis=2).mean()


class CrownsTest(unittest.TestCase):
    def test_no_block_no_image(self):
        self.assertIsNone(crowns.rgba(SAMPLE, 11))

    def test_shares_of_the_land(self):
        img = crowns.rgba(sketch(), 11)
        self.assertEqual(img.shape, (256, 256, 4))
        for colour, want in ((RED, 0.5), (GOLD, 0.3), (GREEN, 0.2)):
            self.assertAlmostEqual(share(img, colour), want, delta=0.001)
        self.assertTrue((img[..., 3] == 255).all())

    def test_colours_lie_in_drifts_next_to_their_list_neighbours(self):
        img = crowns.rgba(sketch(), 11).astype(int)
        same = (img[:, 1:] == img[:, :-1]).all(axis=2).mean()
        self.assertGreater(same, 0.85)  # single texels at random: 0.38
        red, green = (img[..., :3] == RED).all(axis=2), (img[..., :3] == GREEN).all(axis=2)
        self.assertLess((red[:, 1:] & green[:, :-1]).mean(), 0.001)

    def test_mingle_strays_single_texels(self):
        plain, mixed = crowns.rgba(sketch(), 11), crowns.rgba(sketch(mingle=0.3), 11)
        changed = (plain != mixed).any(axis=2).mean()
        self.assertGreater(changed, 0.03)
        self.assertLess(changed, 0.3)

    def test_place_takes_over_tree_by_tree(self):
        place = {"palette": "place", "x": 1000, "z": 1000, "full_m": 200, "none_m": 600}
        img = crowns.rgba(sketch(places=[place]), 11)
        c = (np.arange(256) + 0.5) * 8
        r = np.hypot(c[None, :] - 1000, c[:, None] - 1000)
        pink = (img[..., :3] == PINK).all(axis=2)
        self.assertTrue(pink[r < 200].all())
        self.assertFalse(pink[r > 600].any())
        self.assertAlmostEqual(pink[(r > 380) & (r < 420)].mean(), 0.5, delta=0.08)

    def test_value_strength_and_repeat(self):
        a = crowns.rgba(sketch(value=0.2, strength=0.5), 11)
        self.assertTrue((a[..., 3] == 128).all())
        self.assertGreater(len(np.unique(a[..., 0])), 20)
        self.assertTrue((a == crowns.rgba(sketch(value=0.2, strength=0.5), 11)).all())
        self.assertFalse((a == crowns.rgba(sketch(value=0.2, strength=0.5), 12)).all())

    def test_far_ground_takes_the_crowns_where_trees_stand(self):
        ground = np.full((4, 4, 3), 100, dtype=np.uint8)
        colours = np.zeros((2, 2, 4), dtype=np.uint8)
        colours[0, 1] = [200, 40, 30, 255]
        cover = np.zeros((4, 4))
        cover[0, 2:] = 255, 51
        got = crowns.on_ground(ground, colours, cover, {"far": {"share": 1.0, "dark": 0.5}})
        self.assertEqual(got[0, 2].tolist(), [100, 20, 15])
        self.assertEqual(got[0, 3].tolist(), [100, 84, 83])
        self.assertEqual(got[2, 2].tolist(), [100, 100, 100])
        self.assertIs(crowns.on_ground(ground, colours, cover, {}), ground)

    def test_wrong_numbers_are_refused(self):
        with self.assertRaises(ValueError):
            crowns.rgba(sketch(places=[{"palette": "place", "x": 0, "z": 0, "full_m": 5, "none_m": 5}]), 11)
        with self.assertRaises(ValueError):
            crowns.rgba(sketch(palettes={"land": [[RED, 0]]}), 11)

    def test_format_size(self):
        sk = sketch()
        sk["derive"] = {"minmax_lods": [0, 2], "minmax_node_m": 64}
        self.assertEqual(formats.expected_sizes(sk)[0]["crowns.bin"], crowns.rgba(sk, 11).nbytes)
        del sk["crowns"]
        self.assertNotIn("crowns.bin", formats.expected_sizes(sk)[0])


if __name__ == "__main__":
    unittest.main()
