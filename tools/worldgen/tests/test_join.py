"""Joining worlds: the ground meets over the seam, everything has one owner."""
import copy
import json
import os
import tempfile
import unittest

import numpy as np
from PIL import Image

from tools.worldgen import files, join, placement, sample_world
from tools.worldgen.tests.sample import sketch

SIZE = 512.0
WEST = -464  # its corner: its last 48 m lie over the first part
RAISED = 9.0  # the second part lies this much higher


def part(folder, sk, raised, colour, dx):
    """The sample world with the files a full world has besides."""
    sample_world.write(folder)
    with open(os.path.join(folder, "meta.json"), encoding="utf-8") as f:
        meta = json.load(f)
    h = files.encode_height(sample_world.heights() + raised, sk)
    files.write(os.path.join(folder, "height.bin"), files.compress(h.tobytes()))
    texels = int(SIZE / 4)
    mask = np.full((texels, texels, 4), colour, dtype=np.uint8)
    files.write(os.path.join(folder, "mask.bin"), files.compress(mask.tobytes()))
    Image.new("RGB", (texels, texels), (colour,) * 3).save(os.path.join(folder, "macro.png"))
    doc = {"pois": [{"id": f"place_{dx}", "region": "r", "x": 250.0, "y": 0.0, "z": 250.0}]}
    for name, d in (("roads.json", {"ways": []}), ("pois.json", doc)):
        with open(os.path.join(folder, name), "w", encoding="utf-8") as f:
            json.dump(d, f)
    with open(os.path.join(folder, "water.json"), encoding="utf-8") as f:
        water = json.load(f)
    for w in water["lakes"] + water["rivers"]:
        w["id"] += str(dx)
    with open(os.path.join(folder, "water.json"), "w", encoding="utf-8") as f:
        json.dump(water, f)
    return meta


class JoinTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        at = lambda name: os.path.join(cls.tmp.name, name)  # noqa: E731
        sk = sketch()
        for key in ("pois", "buildings", "crowns"):
            sk.pop(key, None)
        sk.update(size_m=512, derive=dict(sk["derive"], **sample_world.SKETCH["derive"]))
        with open(at("sketch.json"), "w", encoding="utf-8") as f:
            json.dump(sk, f)
        cls.sk = sk
        part(at("east"), sk, 0.0, 40, 0)
        part(at("west"), sk, RAISED, 200, 1)
        cell = sk["outer"]["cell_m"]
        cls.plan = {
            "corner_m": -512,
            "size_m": 1024,
            "seam": {"fade_m": 16, "wander_m": 1.6, "per_m": 80},
            "outer": {"range": [-512 - 4 * cell, 512 + 4 * cell], "cells": int(1024 / cell) + 8, "far_m": 300, "height_scale": 0.05},
            "parts": [
                {"dir": at("east"), "sketch": at("sketch.json"), "at": [0, 0], "box": [11, 11, 512, 512]},
                {"dir": at("west"), "sketch": at("sketch.json"), "at": [WEST, 0], "box": [-453, 11, 35, 512]},
            ],
        }
        cls.errors = join.join(cls.plan, at("out"))
        cls.out = at("out")
        with open(at("out/meta.json"), encoding="utf-8") as f:
            cls.meta = json.load(f)

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def read(self, name, dtype, shape):
        with open(os.path.join(self.out, name), "rb") as f:
            return np.frombuffer(files.decompress(f.read()), dtype=dtype).reshape(shape)

    def json(self, name):
        with open(os.path.join(self.out, name), encoding="utf-8") as f:
            return json.load(f)

    def test_the_corner_and_the_ring_are_in_the_meta_file(self):
        self.assertEqual(self.errors, [])
        self.assertEqual((self.meta["corner_m"], self.meta["size_m"]), (-512, 1024))
        self.assertEqual(self.meta["origin_offset_m"], 0, "the engine's zero is the middle of the map")
        k = self.meta["outer_cells"] + 1
        ring = self.read("outer.bin", "<u2", (k, k)).astype(float)
        self.assertEqual(self.meta["outer_height_scale"], 0.05)
        ground = ring * 0.05 - self.meta["height_offset_m"]
        known = files.decode_height(self.read("height.bin", "<u2", (513, 513)), self.sk)
        self.assertLess(ground.max(), known.max() + 200.0, "the step is the one in the meta file")
        self.assertGreater(ground.max(), known.min())

    def test_the_boxes_over_the_ground_go_up_to_two_by_two(self):
        self.assertEqual([join.box_levels(s, 64) for s in (512, 1024, 12288, 16384)], [[0, 2], [0, 3], [0, 6], [0, 7]])
        boxes = self.read("minmax.bin", "<u2", (16**2 + 8**2 + 4**2 + 2**2, 2))
        codes = self.read("height.bin", "<u2", (513, 513))
        self.assertEqual((boxes[-4:, 0].min(), boxes[-4:, 1].max()), (codes.min(), codes.max()), "the last ones hold it all")

    def test_each_side_keeps_its_ground_and_the_seam_has_no_step(self):
        h = files.decode_height(self.read("height.bin", "<u2", (513, 513)), self.sk)
        own = sample_world.heights()
        row = 256 + 128  # map z 256, in the middle of both parts
        np.testing.assert_allclose(h[row, 256 + 30 :], own[128, 30:], atol=0.03)
        np.testing.assert_allclose(h[row, 24 + 20 : 24 + 230], own[128, 20:230] + RAISED, atol=0.03)
        fall = abs(own[128, 249] + RAISED - own[128, 17])
        self.assertLess(np.abs(np.diff(h[row, 200:330])).max(), fall / 3.0, "eased over the band")
        self.assertTrue(np.isfinite(h[:200]).all(), "the ring's land where no part is")

    def test_pictures_of_the_ground_go_over_into_one_another(self):
        mask = self.read("mask.bin", np.uint8, (256, 256, 4))[128 + 64, :, 0].astype(int)
        self.assertEqual((mask[100], mask[170]), (200, 40))
        self.assertTrue(np.all(np.diff(mask[30:]) <= 0))
        macro = np.asarray(Image.open(os.path.join(self.out, "macro.png")))
        self.assertEqual(macro.shape, (256, 256, 3))

    def test_trees_and_things_stand_where_they_stood(self):
        found = []
        for name in self.json("trees/index.json")["files"]:
            cx, cz = (int(v) for v in name[:-4].split("_"))
            with open(os.path.join(self.out, "trees", name), "rb") as f:
                r = placement.decode_chunk(files.decompress(f.read()))
            found += [(round(float(x) + cx * 128 - 512, 1), round(float(z) + cz * 128 - 512, 1)) for x, z in zip(r["x"] / 512, r["z"] / 512)]
        want = [(x + dx, z) for dx in (0, WEST) for x, z in ((64.5, 100.0), (200.2, 140.8))]
        self.assertTrue(set(want) <= set(found), found)
        rows = [r for n in self.json("regions/index.json")["files"] for r in self.json("regions/" + n)["objects"]["node"]["boulder"]]
        self.assertEqual(sorted(r[1] for r in rows), [WEST + 120.0, 120.0])
        self.assertEqual(len({r[0] for r in rows}), 2, "no id twice")
        west, east = sorted(rows, key=lambda r: r[1])
        self.assertAlmostEqual(west[2], east[2], delta=0.05, msg="as high over its own ground as before")
        self.assertLess(east[0], join.IDS_PER_PART, "the first part keeps its ids")

    def test_water_and_places_are_moved(self):
        water = self.json("water.json")
        self.assertEqual([w["id"] for w in water["lakes"]], ["pond0", "pond1"])
        self.assertAlmostEqual(water["lakes"][1]["polygon"][0][0] - water["lakes"][0]["polygon"][0][0], float(WEST))
        self.assertEqual({p["x"] for p in self.json("pois.json")["pois"]}, {250.0, WEST + 250.0})

    def test_a_seam_through_water_is_refused(self):
        plan = copy.deepcopy(self.plan)
        plan["parts"][1]["box"] = [-453, 11, WEST + 70, 512]
        self.assertTrue(any("seam" in e for e in join.join(plan, os.path.join(self.tmp.name, "none"))))
        self.assertFalse(os.path.exists(os.path.join(self.tmp.name, "none")))

    def test_a_box_needs_land_beyond_its_seams(self):
        plan = copy.deepcopy(self.plan)
        plan["parts"][1]["box"][2] = 45
        self.assertTrue(any("beyond its box" in e for e in join.join(plan, os.path.join(self.tmp.name, "none"))))


if __name__ == "__main__":
    unittest.main()

    def test_bare_land_gets_crags_and_the_parts_keep_theirs(self):
        parts = join.load(self.plan)
        plain = join.join_heights(parts, self.plan, 2.0)
        rough = join.join_heights(parts, dict(self.plan, bare={"rough_m": 8.0, "per_m": 60.0}), 2.0)
        np.testing.assert_array_equal(rough[256 + 30 : 500, 256 + 30 : 500], plain[256 + 30 : 500, 256 + 30 : 500])
        self.assertGreater(np.abs(rough[:200] - plain[:200]).max(), 0.2)

    def test_the_land_of_a_part_can_go_on_where_its_map_ends(self):
        parts = join.load(self.plan)
        near = join.shared_land(parts, self.plan, -512.0, 8)
        parts[1].land = [-512.0, -512.0, 35.0, 512.0]
        wide = join.shared_land(parts, self.plan, -512.0, 8)
        own = join.ring_heights(parts[1], -512.0, 8)
        self.assertLess(np.abs(wide - own)[0, 0], np.abs(near - own)[0, 0] + 1e-9)
        np.testing.assert_allclose(wide[0, 0], own[0, 0], atol=1e-6)
