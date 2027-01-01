# services/picture-facts.py
"""What services/PictureViewer.qml asks of a picture before it is drawn:
its size in its own pixels and whether it moves, read from the file's head
alone (Pillow; nothing is decoded), and the names of the pictures in its
folder, in the order a file manager lists them.

    picture-facts.py FILE SUFFIX...

One line of JSON: path, gone (no such file, or no plain file), bytes, w and
h (0 when the head could not be read: an SVG, a kind Pillow does not know,
no Pillow), moving, names. The sizes are as the picture is shown: one its
camera turned on its side is turned back."""

import json
import os
import re
import stat
import sys


def natural(name):
    return [int(p) if p.isdigit() else p.casefold() for p in re.split(r"(\d+)", name)]


def head(path):
    try:
        from PIL import Image

        # (only the head is read: a picture too large to decode is still
        # one whose size can be said)
        Image.MAX_IMAGE_PIXELS = None
        with Image.open(path) as im:
            w, h = im.size
            moving = bool(getattr(im, "is_animated", False))
            try:
                turned = im.getexif().get(0x0112, 1) in (5, 6, 7, 8)
            except Exception:
                turned = False
            return (h, w, moving) if turned else (w, h, moving)
    except Exception:
        return 0, 0, False


def main():
    path, suffixes = sys.argv[1], tuple("." + s.lower() for s in sys.argv[2:])
    out = {"path": path, "gone": True, "bytes": 0, "w": 0, "h": 0, "moving": False, "names": []}
    try:
        st = os.stat(path)
        if stat.S_ISREG(st.st_mode):
            out["gone"] = False
            out["bytes"] = st.st_size
            out["w"], out["h"], out["moving"] = head(path)
    except OSError:
        pass
    try:
        with os.scandir(os.path.dirname(path) or "/") as entries:
            names = [e.name for e in entries if e.name.lower().endswith(suffixes) and not e.name.startswith(".") and e.is_file()]
        # (a name that is not UTF-8 can't be said in JSON: left out)
        names = [n for n in names if n.isprintable() and n.encode("utf-8", "ignore").decode() == n]
        out["names"] = sorted(names, key=natural)[:20000]
    except OSError:
        pass
    json.dump(out, sys.stdout)


main()
