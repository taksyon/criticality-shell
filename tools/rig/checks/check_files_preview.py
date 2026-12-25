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

from rig import Skip, in_rig

RIG = {"group": "files-preview", "timeout": 300}

PANE = "Files.pane"
HERE = PANE + ".here"
PV = PANE + ".preview"
# names a shell, ffmpeg's protocols or its patterns could misread
HOSTILE_NAMES = ("q'\"$(touch PWNED).mp4", "http:x.mp4", "-a%d.mp4")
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


def _ffmpegs(rig):
    """The ffmpeg processes of this rig."""
    found = []
    for name in os.listdir("/proc"):
        try:
            if name.isdigit() and in_rig(int(name), rig.run_dir):
                with open("/proc/%s/comm" % name) as f:
                    if f.read().strip() == "ffmpeg":
                        found.append(int(name))
        except OSError:
            pass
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
    # (the hostile ones, for the end: made before the window lists them)
    with open(os.path.join(d, "concat.mp4"), "w") as f:
        f.write("ffconcat version 1.0\nfile other.mp4\n")
    with open(os.path.join(d, "sdp.mp4"), "w") as f:
        f.write("v=0\no=- 0 0 IN IP4 192.0.2.1\ns=x\nc=IN IP4 192.0.2.1\nt=0 0\nm=video 5004 RTP/AVP 96\na=rtpmap:96 H264/90000\n")
    for name in HOSTILE_NAMES:
        shutil.copy(clip, os.path.join(d, name))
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
        rig.wait_for(lambda: _ffmpegs(rig), 5, interval=0.05, what="its ffmpeg under way")
        rig.probe(PV + ".fold()")
        rig.wait_probe("Config.files.preview", False, 5)
        # its ffmpeg ends with it
        rig.wait_for(lambda: not _ffmpegs(rig), 5, what="no ffmpeg left: %r" % _ffmpegs(rig))
        rig.probe(PV + ".fold()")
        rig.wait_probe("Config.files.preview", True, 5)
        rig.wait_probe(PV + ".stage", "ready", 30)
        # (the part file of the stopped one is the one made again)
        assert not [n for n in os.listdir(cache) if n.endswith(".part")], os.listdir(cache)
        assert oct(os.stat(cache).st_mode & 0o777) == "0o700", oct(os.stat(cache).st_mode)

        # hostile contents and names: an .mp4 that is a concat script
        # naming a video beside it, and one that is an SDP for an address,
        # get NO PICTURE (the old maker made the poster from the other
        # file); a name of quotes and $(...), one like a URL and one with
        # a dash and %d are each their own video
        for name in ("concat.mp4", "sdp.mp4"):
            _on(rig, d, os.path.join(d, name))
            rig.wait_probe(PV + ".stage", "fault", 30)
        for name in HOSTILE_NAMES:
            _on(rig, d, os.path.join(d, name))
            rig.wait_probe(PV + ".stage", "ready", 30)
        assert not os.path.exists(os.path.join(d, "PWNED"))

        # a link planted at a poster's name is replaced, never written through
        victim = os.path.join(home, "victim.txt")
        with open(victim, "w") as f:
            f.write("keep\n")
        mine = rig.probe(PV + ".poster")
        os.unlink(mine)
        os.symlink(victim, mine)
        _on(rig, d, clip)
        rig.wait_probe(PV + ".stage", "ready", 30)
        _on(rig, d, os.path.join(d, HOSTILE_NAMES[-1]))
        rig.wait_probe(PV + ".stage", "ready", 30)
        assert open(victim).read() == "keep\n" and not os.path.islink(mine), "the poster went through a link"
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        if rig.probe("Config.files.preview") is False:
            rig.probe(PV + ".fold()")
        rig.ipc("files", "close")
