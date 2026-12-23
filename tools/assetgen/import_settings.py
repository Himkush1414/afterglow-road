"""Import settings of material textures, for surfaces seen in 3D:

  python -m tools.assetgen.import_settings <folder or image.png>...

The engine writes <image>.import with its defaults when it first sees an
image: uncompressed and without mipmaps, which is right for the interface but
not for a surface. Distant leaves and ground then shimmer, and each one takes
four times the video memory it needs. This sets, for every PNG below the
given folders that has such a file, block compression in the high-quality
format and mipmaps; run the import again afterwards. A file that is already
right is left untouched.
"""
import os
import re
import sys

WANT = {
    "compress/mode": "2",
    "compress/high_quality": "true",
    "mipmaps/generate": "true",
    "detect_3d/compress_to": "0",
}


def patched(text):
    """The .import text with the wanted settings."""
    for key, value in WANT.items():
        text, n = re.subn(rf"(?m)^{re.escape(key)}=.*$", f"{key}={value}", text)
        if n != 1:
            raise ValueError(f"expected one {key} line, found {n}")
    return text


def files(paths):
    for path in paths:
        if os.path.isfile(path):
            yield path + ".import"
            continue
        for folder, _, names in sorted(os.walk(path)):
            for name in sorted(names):
                if name.endswith(".png.import"):
                    yield os.path.join(folder, name)


def main(argv):
    if not argv:
        print(__doc__, file=sys.stderr)
        return 2
    changed = 0
    for path in files(argv):
        with open(path, encoding="utf-8") as f:
            old = f.read()
        new = patched(old)
        if new != old:
            with open(path, "w", encoding="utf-8", newline="\n") as f:
                f.write(new)
            changed += 1
    print(f"import settings: {changed} file(s) changed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
