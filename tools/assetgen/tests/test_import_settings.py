import os
import tempfile
import unittest

from tools.assetgen import import_settings

DEFAULTS = """[params]

compress/mode=0
compress/high_quality=false
compress/lossy_quality=0.7
mipmaps/generate=false
detect_3d/compress_to=1
"""


class ImportSettings(unittest.TestCase):
    def test_sets_compression_and_mipmaps_and_keeps_the_rest(self):
        new = import_settings.patched(DEFAULTS)
        self.assertIn("compress/mode=2\n", new)
        self.assertIn("compress/high_quality=true\n", new)
        self.assertIn("mipmaps/generate=true\n", new)
        self.assertIn("compress/lossy_quality=0.7\n", new)
        self.assertEqual(import_settings.patched(new), new)

    def test_refuses_a_file_without_the_settings(self):
        with self.assertRaises(ValueError):
            import_settings.patched("[params]\n")

    def test_changes_png_imports_below_a_folder_only(self):
        with tempfile.TemporaryDirectory() as root:
            os.makedirs(os.path.join(root, "a"))
            paths = [os.path.join(root, "a", n) for n in ("x.png.import", "y.glb.import")]
            for p in paths:
                with open(p, "w", encoding="utf-8") as f:
                    f.write(DEFAULTS)
            self.assertEqual(import_settings.main([root]), 0)
            texts = [open(p, encoding="utf-8").read() for p in paths]
            self.assertIn("compress/mode=2", texts[0])
            self.assertEqual(texts[1], DEFAULTS)


if __name__ == "__main__":
    unittest.main()
