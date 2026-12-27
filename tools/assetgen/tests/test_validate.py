"""Tree model checks of the asset validator on hand-built binary glTF files."""
import json
import os
import struct
import tempfile
import unittest

import numpy as np
from PIL import Image

from tools.assetgen import glb, validate

BUDGETS = [100, 50, 20]
MATERIALS = ["bark", "leaves", "billboard", "cut", "ground_cover"]


def _write_glb(path, meshes, nodes=()):
    """meshes: [(name, [(material, triangles, has_colour)])]; nodes: names."""
    doc = {"asset": {"version": "2.0"}, "materials": [{"name": n} for n in MATERIALS], "meshes": [], "accessors": [], "nodes": [{"name": n} for n in nodes]}
    for name, prims in meshes:
        out = []
        for material, tris, colour in prims:
            acc = doc["accessors"]
            attrs = {"POSITION": len(acc)}
            acc.append({"count": 3, "type": "VEC3", "componentType": 5126, "min": [0, 0, 0], "max": [1, 1, 1]})
            if colour:
                attrs["COLOR_0"] = len(acc)
                acc.append({"count": 3, "type": "VEC4", "componentType": 5126})
            acc.append({"count": tris * 3, "type": "SCALAR", "componentType": 5125})
            out.append({"attributes": attrs, "indices": len(acc) - 1, "material": MATERIALS.index(material)})
        doc["meshes"].append({"name": name, "primitives": out})
    text = json.dumps(doc).encode()
    text += b" " * (-len(text) % 4)
    body = struct.pack("<II", len(text), 0x4E4F534A) + text
    with open(path, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, 12 + len(body)) + body)


def _good(stem, leaves=True):
    tiers = [(f"{stem}_t{k}", [("bark", b // 4, True)] + ([("leaves", b // 2, True)] if leaves else [])) for k, b in enumerate(BUDGETS)]
    return tiers + [(f"{stem}_t3", [("billboard", 2, True)])]


def _manifest(models_dir, cells):
    def entry(k, c):
        return {"cell": c, "side_m": 1.0, "bottom_m": 0.0, "bark_set": "a", "leaf_set": None if "snag" in k else "a"}

    with open(os.path.join(models_dir, "tree_models.json"), "w") as f:
        json.dump({"grid": 2, "fill": 0.9, "models": {k: entry(k, c) for k, c in cells.items()}}, f)
    hi = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(models_dir))), validate.TEXTURE_DIR, "hi")
    os.makedirs(hi, exist_ok=True)
    for name in ("tree_a_bark_ah.png", "tree_a_bark_nra.png", "tree_a_leaves_ca.png", "tree_a_leaves_nra.png"):
        open(os.path.join(hi, name), "wb").close()


def _atlas(content, filled, normal_differs=False, size=16, grid=2):
    """Billboard atlas files with a covered pixel in each cell of `filled`."""
    img = np.zeros((size, size, 4), np.uint8)
    n = size // grid
    for c in filled:
        img[(c // grid) * n + 2, (c % grid) * n + 2] = (40, 80, 30, 255)
    normal = img.copy()
    if normal_differs:
        normal[0, 0, 3] = 255
    for d, k in (("hi", 1), ("lo", 2)):
        os.makedirs(os.path.join(content, validate.TEXTURE_DIR, d), exist_ok=True)
        for kind, a in (("ca", img), ("n", normal)):
            Image.fromarray(a[::k, ::k].copy(), "RGBA").save(os.path.join(content, validate.TEXTURE_DIR, d, f"tree_billboards_{kind}.png"))


class ValidateTreesTest(unittest.TestCase):
    def _content(self, d, variants=2):
        os.makedirs(os.path.join(d, "assetgen"))
        os.makedirs(os.path.join(d, "data"))
        os.makedirs(os.path.join(d, validate.MODEL_DIR))
        with open(os.path.join(d, "assetgen", "trees.json"), "w") as f:
            json.dump({
                "category": "tree", "budgets": {"mature": BUDGETS, "dead": BUDGETS},
                "species": {"a": {"crown": {}}, "bare": {}},
                "models": [{"id": "a_mature", "seed": 1}, {"id": "snag", "seed": 1}],
            }, f)
        with open(os.path.join(d, "data", "trees.json"), "w") as f:
            json.dump({"trees": [
                {"id": "a_mature", "species": "a", "size": "mature", "variants": variants},
                {"id": "snag", "species": "bare", "size": "dead", "variants": 1},
            ]}, f)
        return os.path.join(d, validate.MODEL_DIR)

    def test_complete_models_pass(self):
        with tempfile.TemporaryDirectory() as d:
            models = self._content(d)
            for n in (1, 2):
                _write_glb(os.path.join(models, f"tree_a_mature_{n}.glb"), _good(f"tree_a_mature_{n}"))
            _write_glb(os.path.join(models, "tree_snag_1.glb"), _good("tree_snag_1", leaves=False))
            _manifest(models, {"tree_a_mature_1": 0, "tree_a_mature_2": 1, "tree_snag_1": 2})
            _atlas(d, [0, 1, 2])
            self.assertEqual(validate.check_trees(d), [])
            _atlas(d, [0, 2])
            self.assertEqual(validate.check_trees(d), ["tree_a_mature_2: billboard cell 1 is empty"])
            m = glb.meshes(os.path.join(models, "tree_a_mature_1.glb"))
            self.assertEqual(m["tree_a_mature_1_t0"]["triangles"], 75)

    def test_each_fault_is_reported(self):
        with tempfile.TemporaryDirectory() as d:
            models = self._content(d, variants=3)
            bad = _good("tree_a_mature_1")
            bad[0] = ("tree_a_mature_1_t0", [("bark", 60, True), ("leaves", 60, True)])  # over budget
            bad[1] = ("tree_a_mature_1_t1", [("bark", 5, True), ("leaves", 5, False)])  # no colours
            del bad[2]  # no _t2
            bad[-1] = ("tree_a_mature_1_t3", [("billboard", 4, True)])  # not a quad
            _write_glb(os.path.join(models, "tree_a_mature_1.glb"), bad)
            one = [("tree_a_mature_2_t0", [("bark", 5, True)])] + _good("tree_a_mature_2")[1:]  # one surface
            _write_glb(os.path.join(models, "tree_a_mature_2.glb"), one)
            _write_glb(os.path.join(models, "tree_snag_1.glb"), _good("tree_snag_1"))  # leaves on a leafless species
            _manifest(models, {"tree_a_mature_1": 0, "tree_a_mature_2": 0, "tree_snag_1": 9})  # shared, outside
            _atlas(d, [0], normal_differs=True)
            errors = validate.check_trees(d)
            for fragment in ("differ in coverage", "cell 0 also used by tree_a_mature_1", "cell 9 outside the 2 x 2", "_t3: 4 triangles", "120 triangles (budget 100)", "_t1 leaves: no RGBA", "no _t2 mesh", "tree_a_mature_3.glb: missing", "surfaces ['bark'], expected ['bark', 'leaves']", "snag_1_t0: surfaces ['bark', 'leaves'], expected ['bark']"):
                self.assertTrue(any(fragment in e for e in errors), (fragment, errors))
            self.assertEqual(len(errors), 12, errors)

    def test_texture_sets_are_checked(self):
        with tempfile.TemporaryDirectory() as d:
            models = self._content(d, variants=1)
            _write_glb(os.path.join(models, "tree_a_mature_1.glb"), _good("tree_a_mature_1"))
            _write_glb(os.path.join(models, "tree_snag_1.glb"), _good("tree_snag_1", leaves=False))
            _manifest(models, {"tree_a_mature_1": 0, "tree_snag_1": 1})
            _atlas(d, [0, 1])
            os.remove(os.path.join(d, validate.TEXTURE_DIR, "hi", "tree_a_leaves_nra.png"))
            self.assertEqual(validate.check_trees(d), ["tree_a_mature_1: texture tree_a_leaves_nra.png missing"])

    def test_missing_atlas_is_reported(self):
        with tempfile.TemporaryDirectory() as d:
            models = self._content(d, variants=1)
            _write_glb(os.path.join(models, "tree_a_mature_1.glb"), _good("tree_a_mature_1"))
            _write_glb(os.path.join(models, "tree_snag_1.glb"), _good("tree_snag_1", leaves=False))
            _manifest(models, {"tree_a_mature_1": 0, "tree_snag_1": 1})
            errors = validate.check_trees(d)
            self.assertEqual(len(errors), 4, errors)
            self.assertTrue(all("missing" in e for e in errors), errors)



class StumpTest(unittest.TestCase):
    def _content(self, d):
        os.makedirs(os.path.join(d, "assetgen"))
        os.makedirs(os.path.join(d, validate.STUMP_DIR))
        with open(os.path.join(d, "assetgen", "stumps.json"), "w") as f:
            json.dump({"category": "stump", "meshes": [
                {"name": "stump", "variants": 2, "max_tris": 300},
                {"name": "cap", "variants": 1, "max_tris": 300},
            ]}, f)
        return os.path.join(d, validate.STUMP_DIR)

    def test_no_preset_no_check(self):
        with tempfile.TemporaryDirectory() as d:
            self.assertEqual(validate.check_stumps(d), [])

    def test_complete_stumps_pass_and_faults_are_reported(self):
        with tempfile.TemporaryDirectory() as d:
            models = self._content(d)
            for name in ("stump_stump_1", "stump_stump_2", "stump_cap_1"):
                _write_glb(os.path.join(models, name + ".glb"), [(name, [("bark", 60, False), ("cut", 16, False)])])
            self.assertEqual(validate.check_stumps(d), [])
            _write_glb(os.path.join(models, "stump_stump_1.glb"), [("stump_stump_1", [("bark", 290, False), ("cut", 16, False)])])
            _write_glb(os.path.join(models, "stump_cap_1.glb"), [("stump_cap_1", [("bark", 40, False)])])
            os.remove(os.path.join(models, "stump_stump_2.glb"))
            errors = validate.check_stumps(d)
            for fragment in ("306 triangles (budget 300)", "stump_stump_2.glb: missing", "stump_cap_1 stump_cap_1: surfaces ['bark'], expected ['bark', 'cut']"):
                self.assertTrue(any(fragment in e for e in errors), (fragment, errors))
            self.assertEqual(len(errors), 3, errors)

class ItemTest(unittest.TestCase):
    def _content(self, d):
        os.makedirs(os.path.join(d, "assetgen"))
        os.makedirs(os.path.join(d, "data"))
        os.makedirs(os.path.join(d, validate.ITEM_DIR))
        with open(os.path.join(d, "assetgen", "items.json"), "w") as f:
            json.dump({"category": "item", "budgets": {"resource": 200, "tool": 800}, "items": [{"id": i} for i in ("a", "b", "c")]}, f)
        with open(os.path.join(d, "data", "items.json"), "w") as f:
            json.dump({"items": [
                {"id": "a", "category": "resource", "hold": "1h"},
                {"id": "b", "category": "tool", "hold": "2h"},
                {"id": "c", "category": "resource", "hold": "carry"},
            ]}, f)
        return os.path.join(d, validate.ITEM_DIR)

    def test_no_preset_no_check(self):
        with tempfile.TemporaryDirectory() as d:
            self.assertEqual(validate.check_items(d), [])

    def test_complete_items_pass_and_faults_are_reported(self):
        with tempfile.TemporaryDirectory() as d:
            models = self._content(d)
            _write_glb(os.path.join(models, "item_a_1.glb"), [("a", [("bark", 150, True), ("cut", 50, True)])], ["grip_r", "a"])
            _write_glb(os.path.join(models, "item_b_1.glb"), [("b", [("bark", 800, True)])], ["grip_l", "grip_r", "b"])
            _write_glb(os.path.join(models, "item_c_1.glb"), [("c", [("bark", 10, True)])], ["grip_r", "c"])
            self.assertEqual(validate.check_items(d), [])
            _write_glb(os.path.join(models, "item_a_1.glb"), [("a", [("bark", 150, True), ("cut", 51, False)])], ["a"])
            _write_glb(os.path.join(models, "item_b_1.glb"), [("b", [("bark", 100, True)])], ["grip_r", "b"])
            os.remove(os.path.join(models, "item_c_1.glb"))
            errors = validate.check_items(d)
            for fragment in ("item_a_1.glb: 201 triangles (budget 200)", "item_a_1.glb a: a surface without vertex colour",
                             "item_a_1.glb: no grip_r marker", "item_b_1.glb: no grip_l marker", "item_c_1.glb: missing"):
                self.assertTrue(any(fragment in e for e in errors), (fragment, errors))
            self.assertEqual(len(errors), 5, errors)

    def test_every_shape_of_an_item_is_checked(self):
        with tempfile.TemporaryDirectory() as d:
            models = self._content(d)
            preset = {"category": "item", "budgets": {"resource": 200, "tool": 800}, "items": [{"id": "a", "variants": 3}, {"id": "b"}, {"id": "c"}]}
            with open(os.path.join(d, "assetgen", "items.json"), "w") as f:
                json.dump(preset, f)
            for name, tris in (("a_1", 10), ("a_2", 201), ("b_1", 10), ("c_1", 10)):
                _write_glb(os.path.join(models, f"item_{name}.glb"), [("m", [("bark", tris, True)])], ["grip_r", "grip_l"])
            errors = validate.check_items(d)
            self.assertEqual([e.split(": ")[-1] for e in errors], ["201 triangles (budget 200)", "missing"])

    def test_an_item_may_have_a_budget_of_its_own(self):
        with tempfile.TemporaryDirectory() as d:
            models = self._content(d)
            preset = {"category": "item", "budgets": {"resource": 200, "tool": 800}, "items": [{"id": "a", "budget": 300}, {"id": "b"}, {"id": "c"}]}
            with open(os.path.join(d, "assetgen", "items.json"), "w") as f:
                json.dump(preset, f)
            for name, tris in (("a_1", 301), ("b_1", 10), ("c_1", 201)):
                _write_glb(os.path.join(models, f"item_{name}.glb"), [("m", [("bark", tris, True)])], ["grip_r", "grip_l"])
            errors = validate.check_items(d)
            self.assertEqual([e.split(": ")[-1] for e in errors], ["301 triangles (budget 300)", "201 triangles (budget 200)"])

    def test_preset_gaps_are_reported(self):
        with tempfile.TemporaryDirectory() as d:
            models = self._content(d)
            with open(os.path.join(d, "assetgen", "items.json"), "w") as f:
                json.dump({"category": "item", "budgets": {"resource": 200}, "items": [{"id": "a"}, {"id": "b"}]}, f)
            for i in "ab":
                _write_glb(os.path.join(models, f"item_{i}_1.glb"), [(i, [("bark", 10, True)])], ["grip_r", "grip_l"])
            errors = validate.check_items(d)
            self.assertEqual(errors, ["b: no budget for category 'tool'", "c: no entry in the item preset"])

    def test_icons_are_checked_when_the_preset_gives_a_size(self):
        from PIL import Image

        with tempfile.TemporaryDirectory() as d:
            models = self._content(d)
            for i, markers in (("a", ["grip_r"]), ("b", ["grip_r", "grip_l"]), ("c", ["grip_r"])):
                _write_glb(os.path.join(models, f"item_{i}_1.glb"), [(i, [("bark", 10, True)])], markers)
            self.assertEqual(validate.check_items(d), [])  # no icon_size: icons not checked
            preset_path = os.path.join(d, "assetgen", "items.json")
            with open(preset_path) as f:
                preset = json.load(f)
            preset["icon_size"] = 8
            with open(preset_path, "w") as f:
                json.dump(preset, f)
            icons = os.path.join(d, validate.ICON_DIR)
            os.makedirs(icons)
            for i in "abc":
                Image.new("RGBA", (8, 8)).save(os.path.join(icons, f"item_{i}.png"))
            self.assertEqual(validate.check_items(d), [])
            Image.new("RGBA", (16, 8)).save(os.path.join(icons, "item_a.png"))
            Image.new("RGB", (8, 8)).save(os.path.join(icons, "item_b.png"))
            os.remove(os.path.join(icons, "item_c.png"))
            errors = validate.check_items(d)
            for fragment in ("item_a.png: RGBA (16, 8), want RGBA 8 px", "item_b.png: RGB (8, 8), want RGBA 8 px", "item_c.png: missing"):
                self.assertTrue(any(fragment in e for e in errors), (fragment, errors))
            self.assertEqual(len(errors), 3, errors)


class GroundCoverTest(unittest.TestCase):
    def _content(self, d):
        os.makedirs(os.path.join(d, "assetgen"))
        models = os.path.join(d, validate.COVER_MODEL_DIR)
        textures = os.path.join(d, validate.COVER_TEXTURE_DIR)
        os.makedirs(models)
        for sub in ("hi", "lo"):
            os.makedirs(os.path.join(textures, sub))
            for kind in ("ca", "nra"):
                open(os.path.join(textures, sub, f"cover_{kind}.png"), "wb").close()
        with open(os.path.join(textures, "cover.json"), "w") as f:
            json.dump({"cells": [{"name": "tuft"}, {"name": "mat"}]}, f)
        lods = {"hi": {}, "lo": {}}
        budget = {"hi": 60, "lo": 24}
        with open(os.path.join(d, "assetgen", "ground_cover_meshes.json"), "w") as f:
            json.dump({"category": "cover", "meshes": [
                {"name": "tuft", "cell": "tuft", "lods": lods, "max_tris": budget},
                {"name": "mat", "cell": "mat", "lods": lods, "max_tris": budget},
            ]}, f)
        for name in ("tuft", "mat"):
            for lod, tris in (("hi", 24), ("lo", 12)):
                _write_glb(os.path.join(models, f"cover_{name}_{lod}.glb"), [(name, [("ground_cover", tris, True)])])
        return models, textures

    def test_no_preset_no_check(self):
        with tempfile.TemporaryDirectory() as d:
            self.assertEqual(validate.check_ground_cover(d), [])

    def test_complete_set_passes_and_faults_are_reported(self):
        with tempfile.TemporaryDirectory() as d:
            models, textures = self._content(d)
            self.assertEqual(validate.check_ground_cover(d), [])
            _write_glb(os.path.join(models, "cover_tuft_lo.glb"), [("tuft", [("ground_cover", 30, True)])])
            _write_glb(os.path.join(models, "cover_mat_hi.glb"), [("mat", [("bark", 8, False)])])
            os.remove(os.path.join(models, "cover_mat_lo.glb"))
            os.remove(os.path.join(textures, "lo", "cover_nra.png"))
            errors = validate.check_ground_cover(d)
            for fragment in (
                "cover_tuft_lo.glb: 30 triangles (budget 24)",
                "cover_mat_hi.glb mat: surfaces ['bark'], expected ['ground_cover']",
                "cover_mat_hi.glb mat: no vertex colour",
                "cover_mat_lo.glb: missing",
                "cover_nra.png: missing",
            ):
                self.assertTrue(any(fragment in e for e in errors), (fragment, errors))
            self.assertEqual(len(errors), 5, errors)


if __name__ == "__main__":
    unittest.main()


class CharacterTest(unittest.TestCase):
    def test_no_preset_no_check(self):
        with tempfile.TemporaryDirectory() as d:
            self.assertEqual(validate.check_character(d), [])

    def test_every_body_of_the_preset_needs_a_file(self):
        with tempfile.TemporaryDirectory() as d:
            os.makedirs(os.path.join(d, "assetgen"))
            with open(os.path.join(d, "assetgen", "character.json"), "w", encoding="utf-8") as f:
                json.dump({"bodies": {"a": {}, "b": {}}}, f)
            models = os.path.join(d, validate.CHARACTER_DIR)
            os.makedirs(models)
            open(os.path.join(models, "a.glb"), "wb").close()
            errors = validate.check_character(d)
            self.assertEqual(len(errors), 1)
            self.assertIn("b.glb", errors[0])

    def test_skin_textures_and_tones_are_checked(self):
        with tempfile.TemporaryDirectory() as d:
            os.makedirs(os.path.join(d, "assetgen"))
            with open(os.path.join(d, "assetgen", "character.json"), "w", encoding="utf-8") as f:
                json.dump({"bodies": {}, "skin": {"size": 8}}, f)
            os.makedirs(os.path.join(d, "data"))
            with open(os.path.join(d, "data", "customization.json"), "w", encoding="utf-8") as f:
                json.dump({"skin_tones": ["#112233", "#12"]}, f)
            tex = os.path.join(d, validate.SKIN_DIR)
            os.makedirs(tex)
            Image.new("RGB", (4, 4)).save(os.path.join(tex, "skin_albedo.png"))
            errors = validate.check_character(d)
            self.assertEqual(len(errors), 3, errors)  # wrong size, missing nra, bad tone
