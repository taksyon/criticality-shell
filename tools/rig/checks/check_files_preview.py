# tools/rig/checks/check_files_preview.py
"""Fuel handling's preview (modules/files/FilesPreview.qml): a picture
under the cursor shows at the foot of the places, read at the size shown
(a 4000x3000 picture is never decoded whole); a video shows a poster frame
made by ffmpeg into the cache dir; a text file shows none. Folded by its
head (files.preview) it reads nothing and makes no poster. A PDF shows its
first page drawn by pdftocairo into the cache dir and its page count, and
Alt+PgDown and Alt+PgUp turn its pages; a broken one and one locked by a
password say so in a line."""

import json
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import time
import zlib

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from check_pdf import make_pdf  # noqa: E402
from rig import Skip, in_rig, static  # noqa: E402

RIG = {"group": "files-preview", "timeout": 300}

PANE = "Files.pane"
HERE = PANE + ".here"
PV = PANE + ".preview"
# names a shell, ffmpeg's protocols or its patterns could misread
HOSTILE_NAMES = ("q'\"$(touch PWNED).mp4", "http:x.mp4", "-a%d.mp4")
IMG = "root.find(%s, 'objectName', 'filesPreviewImage')" % PANE
TITLE = "Fuel handling"


def _found(name):
    return "root.find(%s, 'objectName', %s)" % (PANE, json.dumps(name))


def _fault_line(rig):
    """The line the preview says a PDF's fault in, or None while it is not
    shown (root.find passes over what is hidden)."""
    return rig.probe("(f => f && f.visible ? f.text : null)(%s)" % _found("filesPreviewFault"))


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


def _png(path, w, h):
    """A small grey PNG, written by hand (no ffmpeg needed)."""
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)
    rows = b"".join(b"\0" + b"\x80" * (w * 3) for _ in range(h))
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b""))


def _png_size(path):
    with open(path, "rb") as f:
        head = f.read(24)
    assert head[:8] == b"\x89PNG\r\n\x1a\n", "%s is not a PNG" % path
    return struct.unpack(">II", head[16:24])


def check_preview_pdf_pages_and_faults(rig):
    """A three-page PDF shows its first page (a PNG in the cache dir, no
    larger than 1024 px a side) and PAGE 1/3 in the head; Alt+PgDown turns
    to page 2 and Alt+PgUp back to page 1 from the cache (the same file,
    not drawn again); a PDF cut short shows NOT A READABLE PDF,
    and one locked by a password LOCKED, in a line under the icon; a
    picture beside them still shows as before."""
    mark = rig.mark()
    home = rig.probe('Quickshell.env("HOME")')
    d = os.path.join(home, "Documents", "preview-pdf")
    os.makedirs(d, exist_ok=True)
    doc = make_pdf([(612, 792, ["First page"]), (842, 595, ["A landscape page"]), (612, 792, ["Third page"])])
    good, cut, locked, pic = (os.path.join(d, n) for n in ("three.pdf", "cut.pdf", "locked.pdf", "pic.png"))
    with open(good, "wb") as f:
        f.write(doc)
    with open(cut, "wb") as f:
        f.write(doc[: len(doc) // 3])
    # (a standard security handler whose check values match no password,
    # the empty one included: poppler asks for one and draws nothing)
    with open(locked, "wb") as f:
        f.write(doc.replace(b"/Root 1 0 R >>", b"/Root 1 0 R /Encrypt << /Filter /Standard /V 1 /R 2 /O <%s> /U <%s> /P -4 >> "
                            b"/ID [<00112233445566778899aabbccddeeff> <00112233445566778899aabbccddeeff>] >>" % (b"ab" * 32, b"cd" * 32)))
    _png(pic, 64, 48)
    rig.ipc("files", "open", d)
    rig.wait_probe(PANE + " !== null && Files.windowOpen", True, 8)
    cache = rig.probe(PV + ".cacheDir")
    try:
        # (a click in the directory, for the keys to go there)
        rect = rig.wait_for(lambda: [w["rect"] for w in rig.windows() if w["title"] == TITLE][0], 5, what="the window")
        rig.settle(1.0)
        rig.click(rect[0] + rect[2] // 2, rect[1] + rect[3] * 3 // 4)
        rig.settle(0.3)

        _on(rig, d, good)
        rig.wait_probe(PV + ".stage", "ready", 20)
        assert rig.probe(PV + ".pdfPages") == 3, rig.probe(PV + ".pdfPages")
        first = rig.probe(PV + ".pagePicture")
        assert first.startswith(cache + "/") and first.endswith(".png"), first
        w, h = _png_size(first)
        assert h > w and max(w, h) <= 1024, "page 1 drawn %dx%d" % (w, h)
        assert rig.probe(_found("filesPreviewTitle") + ".text").upper() == "PAGE 1/3"
        assert _fault_line(rig) is None
        # (the cache's name is fixed by the page: only the file itself
        # says it was not drawn again, a new one being renamed over it)
        first_ino = os.stat(first).st_ino

        rig.key_until("alt+Page_Down", lambda: rig.probe(PV + ".pdfPage") == 2, what="Alt+PgDown to turn to page 2")
        rig.wait_probe(PV + ".stage", "ready", 20)
        second = rig.probe(PV + ".pagePicture")
        w, h = _png_size(second)
        assert second != first and w > h, "page 2 (landscape) drawn %dx%d at %s" % (w, h, second)
        assert rig.probe(_found("filesPreviewTitle") + ".text").upper() == "PAGE 2/3"
        assert rig.probe(HERE + ".currentPath") == good, "Alt+PgDown moved the cursor"
        rig.key_until("alt+Page_Up", lambda: rig.probe(PV + ".pdfPage") == 1, what="Alt+PgUp back to page 1")
        rig.wait_probe(PV + ".stage", "ready", 20)
        assert rig.probe(PV + ".pagePicture") == first, rig.probe(PV + ".pagePicture")
        assert os.stat(first).st_ino == first_ino, "page 1 was drawn again, not taken from the cache"

        for path, said in ((cut, "Not a readable PDF"), (locked, "Locked: it needs a password")):
            _on(rig, d, path)
            rig.wait_probe(PV + ".stage", "fault", 20)
            assert _fault_line(rig) == said, _fault_line(rig)
            assert rig.probe(PV + ".shown") == "", "a picture shown for a PDF that cannot be read"

        # the picture beside them, as before
        _on(rig, d, pic)
        rig.wait_probe(PV + ".stage", "ready", 10)
        assert rig.probe(IMG + ".implicitWidth") > 0 and rig.probe(PV + ".shown").endswith("/pic.png")
        assert _fault_line(rig) is None
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("files", "close")


QML = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..", "modules", "files", "FilesPreview.qml")


def _page_script():
    """FilesPreview's pageScript as sh gets it (the template's \\ undone)."""
    with open(QML) as f:
        found = re.search(r"readonly property string pageScript: `(.*?)`", f.read(), re.S)
    assert found, "no pageScript in FilesPreview.qml"
    assert "${" not in found.group(1)
    return found.group(1).replace("\\\\", "\\")


@static
def check_page_maker_stopped_before_drawing_stops_no_other():
    """A TERM to the page maker after pdfinfo but before pdftocairo starts
    (here: while mktemp runs, so the trap is already set) ends it alone:
    the trap's kill must not get pdfinfo's status 0 (kill 0 would stop the
    whole process group, the shell's own), and nothing is drawn. Run with
    a fake pdfinfo, mktemp and pdftocairo, in a process group of its own
    with a sentinel sleep in it."""
    with tempfile.TemporaryDirectory() as scratch:
        bin_dir, cache, go = (os.path.join(scratch, n) for n in ("bin", "cache", "go"))
        os.makedirs(bin_dir)
        src = os.path.join(scratch, "doc.pdf")
        with open(src, "wb") as f:
            f.write(make_pdf([(612, 792, ["One"])]))
        fakes = {
            "pdfinfo": 'printf "Pages:          3\\n"',
            "pdftocairo": 'touch "%s/drawn"' % scratch,
            # what makes the dir also stops its caller, once the sentinel is in place
            "mktemp": 'while [ ! -e "%s" ]; do sleep 0.02; done\nmkdir "$2.made" && echo "$2.made"\nkill -TERM "$PAGE_PID"' % go,
        }
        for name, body in fakes.items():
            with open(os.path.join(bin_dir, name), "w") as f:
                f.write("#!/bin/sh\n" + body + "\n")
            os.chmod(os.path.join(bin_dir, name), 0o755)
        env = dict(os.environ, PATH=bin_dir + ":" + os.environ["PATH"])
        # $$ is kept through exec: the script runs as the group's leader
        maker = subprocess.Popen(["sh", "-c", 'PAGE_PID=$$; export PAGE_PID; exec sh -c "$0" sh "$@"', _page_script(), cache, src, "64", "1"],
                                 env=env, process_group=0, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        sentinel = subprocess.Popen(["sleep", "30"], process_group=maker.pid)
        try:
            open(go, "w").close()
            out, err = maker.communicate(timeout=10)
            time.sleep(0.2)
            assert sentinel.poll() is None, "the TERM's trap stopped a sibling in its process group (signal %s)" % sentinel.returncode
            assert maker.returncode == 143, "page maker exited %s: %r %r" % (maker.returncode, out, err)
            assert not os.path.exists(os.path.join(scratch, "drawn")), "pdftocairo ran after the TERM"
            assert not [n for n in os.listdir(cache) if n.startswith(".page.")], "the trap left its dir: %s" % os.listdir(cache)
        finally:
            for p in (sentinel, maker):
                if p.poll() is None:
                    p.kill()
                    p.wait()
