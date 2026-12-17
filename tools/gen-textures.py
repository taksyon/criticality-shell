#!/usr/bin/env python3
"""Make assets/textures/metal.jpg, the plate the `metal` finish is cut from.

It is a photograph of metal, darkened to sit where a dark scheme's plates
do and otherwise left alone: its own colour, its streaks, its pitting. The
finish draws it as the frame's, the plates' and the keys' surface in place
of their flat colour (components/Wear).

The source is ambientCG's Metal059C (https://ambientcg.com/view?id=Metal059C,
CC0): unpack its 2K-PNG zip and name the directory.

    python3 tools/gen-textures.py <Metal059C dir>

Needs ImageMagick's `magick` on the PATH.
"""

import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "assets", "textures", "metal.jpg")

# The photograph is of pale metal (about 0.69 of white). Times this, it
# comes to the dark-grey scheme's plate; its pits and stains only get darker
# than that, so light legends keep their contrast all over it.
DARKEN = 0.30


def main():
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    found = [f for f in os.listdir(sys.argv[1]) if f.endswith("_Color.png")]
    if not found:
        raise SystemExit(f"no *_Color.png in {sys.argv[1]}")
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    subprocess.run(
        ["magick", os.path.join(sys.argv[1], found[0]), "-evaluate", "multiply", str(DARKEN),
         "-strip", "-sampling-factor", "4:4:4", "-quality", "92", OUT],
        check=True)
    print("wrote", os.path.relpath(OUT), os.path.getsize(OUT) // 1024, "KiB")


if __name__ == "__main__":
    main()
