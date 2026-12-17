#!/usr/bin/env python3
"""Make the worn-metal overlays in assets/textures from photographed metal.

The `metal` finish (Colours.finish) lays one of these over a plate's own
colour, so a scheme keeps its palette and its contrast and only gains the
wear: each is the photograph's light and dark, with its colour and its
average brightness taken out. A pixel lighter than the average is white, a
darker one black, and the alpha says by how much; drawn over any colour it
lightens and darkens it as the metal's surface would.

The sources are ambientCG's (https://ambientcg.com, CC0): unpack a set's
2K-PNG zip into a directory and name the directories here.

    python3 tools/gen-textures.py <Metal046B dir> <Metal027 dir> <Metal059C dir> <Metal043B dir>

  plate   Metal046B  mottled dark steel with scuffs: panels and plates
  frame   Metal027   a fine even tooth: the frame, the bar, the drawers
  cap     Metal059C  streaked, pitted: key caps
  scored  Metal043B  scored all over: small plates, cards

Needs numpy, and ImageMagick's `magick` on the PATH.
"""

import os
import subprocess
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "assets", "textures")
SIZE = 1024

# name: (source set, how much one standard deviation lightens or darkens,
# the most any pixel does, and a blur in px that takes the tooth off)
KINDS = {
    "plate": ("Metal046B", 0.055, 0.22, 0),
    "frame": ("Metal027", 0.035, 0.16, 0),
    "cap": ("Metal059C", 0.050, 0.30, 0),
    "scored": ("Metal043B", 0.040, 0.20, 0),
}


def grey(path):
    raw = subprocess.run(
        ["magick", path, "-colorspace", "Gray", "-resize", f"{SIZE}x{SIZE}", "-depth", "16", "gray:-"],
        check=True, capture_output=True).stdout
    return np.frombuffer(raw, dtype="<u2").astype(np.float64).reshape(SIZE, SIZE) / 65535


def main():
    dirs = sys.argv[1:]
    os.makedirs(OUT, exist_ok=True)
    for name, (source, per_sd, most, _) in KINDS.items():
        found = [os.path.join(d, f) for d in dirs for f in os.listdir(d) if f.startswith(source) and f.endswith("_Color.png")]
        if not found:
            raise SystemExit(f"{name}: no {source}*_Color.png in {dirs}")
        lum = grey(found[0])
        z = (lum - lum.mean()) / lum.std()
        alpha = np.clip(np.abs(z) * per_sd, 0, most)
        rgba = np.zeros((SIZE, SIZE, 4), dtype=np.uint8)
        rgba[..., :3] = np.where(z > 0, 255, 0)[..., None]
        rgba[..., 3] = np.round(alpha * 255)
        path = os.path.join(OUT, f"{name}.png")
        subprocess.run(
            ["magick", "-size", f"{SIZE}x{SIZE}", "-depth", "8", "rgba:-", "-define", "png:compression-level=9", path],
            input=rgba.tobytes(), check=True)
        print("wrote", os.path.relpath(path), os.path.getsize(path) // 1024, "KiB")


if __name__ == "__main__":
    main()
