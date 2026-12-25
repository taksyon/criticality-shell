# tools/rig/checks/check_files_preview.py
"""Fuel handling's preview (modules/files/FilesPreview.qml): a picture
under the cursor shows at the foot of the places, read at the size shown
(a 4000x3000 picture is never decoded whole); a video shows a poster frame
made by ffmpeg into the cache dir; a text file shows none. Folded by its
head (files.preview) it reads nothing and makes no poster."""

import json
import os
import re
import shutil
import subprocess

from rig import Skip

RIG = {"group": "files-preview", "timeout": 300}

PANE = "Files.pane"
HERE = PANE + ".here"
PV = PANE + ".preview"
IMG = "root.find(%s, 'objectName', 'filesPreviewImage')" % PANE


def _ffmpeg(rig):
    with open(os.path.join(rig.pkg, "libexec", "crit-shell")) as f:
        for d in re.findall(r"/nix/store/[^:'\"\s]*/bin", f.read()):
            if os.access(os.path.join(d, "ffmpeg"), os.X_OK):
                return os.path.join(d, "ffmpeg")
    found = shutil.which("ffmpeg")
    if not found:
        raise Skip("no ffmpeg")
    return found


def _on(rig, d, path):
    rig.probe("%s.go(%s, false, %s)" % (HERE, json.dumps(d), json.dumps(path)))
    rig.wait_probe(HERE + ".currentPath", path, 8)


def check_preview_pictures_posters_and_folds(rig):
    mark = rig.mark()
    ff = _ffmpeg(rig)
    home = rig.probe('Quickshell.env("HOME")')
    d = os.path.join(home, "Pictures", "preview")
    os.makedirs(d, exist_ok=True)
    big, clip, clip2, note = (os.path.join(d, n) for n in ("big.png", "clip.mp4", "other.mp4", "notes.txt"))
    subprocess.run([ff, "-v", "error", "-nostdin", "-y", "-f", "lavfi", "-i", "testsrc=size=4000x3000:duration=1", "-frames:v", "1", big], check=True, timeout=60)
    for p in (clip, clip2):
        subprocess.run([ff, "-v", "error", "-nostdin", "-y", "-f", "lavfi", "-i", "testsrc2=size=320x180:duration=2:rate=10", "-pix_fmt", "yuv420p", p], check=True, timeout=60)
    with open(note, "w") as f:
        f.write("text\n")
    rig.ipc("files", "open", d)
    rig.wait_probe(PANE + " !== null && Files.windowOpen", True, 8)
    cache = rig.probe(PV + ".cacheDir")
    try:
        _on(rig, d, note)
        assert rig.probe(PV + ".visible") is False, "a preview on a text file"

        _on(rig, d, big)
        rig.wait_probe(PV + ".stage", "ready", 10)
        w = rig.probe(IMG + ".implicitWidth")
        assert 0 < w < 1500, "the picture was decoded at %s px wide, not at the size shown" % w

        _on(rig, d, clip)
        rig.wait_probe(PV + ".stage", "ready", 20)
        poster = rig.probe(PV + ".poster")
        assert poster.startswith(cache + "/") and os.path.getsize(poster) > 0, poster

        # folded: nothing read, no poster made for another video
        rig.probe(PV + ".fold()")
        rig.wait_probe("Config.files.preview", False, 5)
        assert rig.probe(PV + ".shown") == "", "folded, it still reads the picture"
        before = set(os.listdir(cache)) if os.path.isdir(cache) else set()
        _on(rig, d, clip2)
        rig.settle(2)
        assert set(os.listdir(cache)) == before, "a poster was made while folded"
        assert rig.probe(PV + ".stage") == ""
        rig.probe(PV + ".fold()")
        rig.wait_probe("Config.files.preview", True, 5)
        rig.wait_probe(PV + ".stage", "ready", 20)
        assert len(os.listdir(cache)) == len(before) + 1

        # folded while its poster is made: back open, it makes it again
        # (a stopped ffmpeg is not a fault)
        slow = os.path.join(d, "slow.mp4")
        subprocess.run([ff, "-v", "error", "-nostdin", "-y", "-f", "lavfi", "-i", "testsrc2=size=3840x2160:duration=8:rate=30", "-pix_fmt", "yuv420p", "-g", "240", slow], check=True, timeout=300)
        _on(rig, d, slow)
        assert rig.probe(PV + ".stage") == "making", "the poster was made before it could be folded"
        rig.probe(PV + ".fold()")
        rig.wait_probe("Config.files.preview", False, 5)
        rig.probe(PV + ".fold()")
        rig.wait_probe("Config.files.preview", True, 5)
        rig.wait_probe(PV + ".stage", "ready", 30)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        if rig.probe("Config.files.preview") is False:
            rig.probe(PV + ".fold()")
        rig.ipc("files", "close")
