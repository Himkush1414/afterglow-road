import json
import os
import tempfile
import unittest

import numpy as np
from PIL import Image

from tools.assetgen import paint, photo

SIZE = 64


def source(root):
    """A small photo set lit from one side: one light and one dark half."""
    rng = np.random.default_rng(1)
    ramp = 1.0 + 0.5 * np.sin(np.arange(SIZE) * 2.0 * np.pi / SIZE)[None, :, None]
    rgb = np.clip(rng.random((SIZE, SIZE, 3)) * 0.4 * ramp + 0.1, 0, 1)
    save = lambda a, name: Image.fromarray((a * 255).astype(np.uint8)).save(os.path.join(root, name))
    save(rgb, "c.png")
    save(np.full((SIZE, SIZE, 3), (0.5, 0.5, 1.0)), "n.png")
    save(rng.random((SIZE, SIZE)), "r.png")
    save(rng.random((SIZE, SIZE)), "h.png")
    return {"name": "a", "colour": "c.png", "normal": "n.png", "rough": "r.png", "height": "h.png"}


class Photo(unittest.TestCase):
    def test_grades_to_the_wanted_mean_and_evens_out_the_light(self):
        with tempfile.TemporaryDirectory() as root:
            m = dict(source(root), mean=[90, 80, 60], flatten=1.0, flatten_px=96, roughness=[0.8, 0.9])
            ah, nra = photo.develop(m, SIZE, root)
            for got, want in zip(paint.mean_albedo(ah), m["mean"]):
                self.assertLessEqual(abs(got - want), 2)
            uneven = lambda img: float(np.ptp(img[..., :3].astype(float).mean(axis=(0, 2)).reshape(8, 8).mean(axis=1)))
            as_lit, _ = photo.develop(dict(m, flatten=0.0), SIZE, root)
            self.assertLess(uneven(ah), 0.4 * uneven(as_lit))
            self.assertGreaterEqual(nra[..., 2].min(), int(0.8 * 255) - 1)
            self.assertLessEqual(nra[..., 2].max(), int(0.9 * 255) + 1)
            self.assertTrue((nra[..., 3] == 255).all())  # no ao image: open

    def test_write_keeps_the_other_materials_of_the_manifest(self):
        with tempfile.TemporaryDirectory() as root:
            out = os.path.join(root, "out")
            os.makedirs(out)
            with open(os.path.join(out, "ground.json"), "w", encoding="ascii") as f:
                json.dump({"category": "ground", "size": SIZE, "materials": [{"name": "b", "mean_albedo": [1, 2, 3]}]}, f)
            preset = {"category": "ground", "size": SIZE, "materials": [source(root)]}
            manifest = photo.write(preset, root, out)
            self.assertEqual([m["name"] for m in manifest["materials"]], ["b", "a"])
            with Image.open(os.path.join(out, "lo", "ground_a_ah.png")) as im:
                self.assertEqual((im.size, im.mode), ((SIZE // 2, SIZE // 2), "RGBA"))

    def test_a_missing_source_is_an_error(self):
        with self.assertRaises(ValueError):
            photo.load("/nowhere/x.jpg", 8)


if __name__ == "__main__":
    unittest.main()
