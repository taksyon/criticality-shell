#!/usr/bin/env python3
# tools/gen-shaders.py
"""Compile the shell's fragment shaders, assets/shaders/*.frag, to the .qsb
files beside them that a ShaderEffect loads (Qt's qsb, from qtshadertools).

The .qsb files are committed: the package has no shader step, so nothing
at build or run time needs qsb. Run this after editing a .frag:
    tools/gen-shaders.py
qsb is taken from PATH, else from nixpkgs (nix shell), so it works on a
machine without Qt's shader tools installed.
"""
import glob
import os
import shutil
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# what a Qt 6 ShaderEffect can be drawn with: GL, GLES, Vulkan (SPIR-V,
# always), Direct3D and Metal
TARGETS = ["--glsl", "100 es,120,150", "--hlsl", "50", "--msl", "12"]


def qsb():
    found = shutil.which("qsb")
    if found:
        return [found]
    return ["nix", "--extra-experimental-features", "nix-command flakes", "shell", "nixpkgs#qt6.qtshadertools", "-c", "qsb"]


def main():
    frags = sorted(glob.glob(os.path.join(ROOT, "assets", "shaders", "*.frag")))
    for f in frags:
        subprocess.run(qsb() + TARGETS + ["-o", f + ".qsb", f], check=True)
        print("made", os.path.relpath(f + ".qsb", ROOT))
    return 0


if __name__ == "__main__":
    sys.exit(main())
