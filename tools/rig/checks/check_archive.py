# tools/rig/checks/check_archive.py
"""The archive (modules/tools/ArchiveWindow.qml) as a picture viewer: it
lists every picture under ~/Pictures of the rig's home, subfolders too and
hidden ones left out, with the screenshots as a view of their own and a
folder to narrow to; it sorts by date, name and size, the lit key turning
the order round; thumbnails are decoded small; the light table holds one
picture up fitted (decoded no larger than shown) or at 1:1, Right and Left
go through them, Escape puts the table away and leaves the window; and the
DARKROOM key takes a picture to the screenshot preview. The pictures are
made by the check in the rig's own home."""

import os
import re
import struct
import time
import zlib

RIG = {"group": "archive"}

TITLE = "Capture archive"
WIN = "Instruments.archiveView"

# name: (folder under ~/Pictures, size in pixels, age in hours)
PICTURES = {
    "beta.png": ("", (900, 600), 3),
    "alpha.png": ("Trips/Coast", (1600, 1200), 1),
    "gamma.png": ("Trips", (300, 200), 5),
    "shot-1.png": ("Screenshots", (640, 400), 2),
    "secret.png": (".hidden", (200, 200), 0),
}


def _png(path, size, rgb):
    """A PNG of one colour, written by hand (no imaging library needed);
    noise rows make the bigger ones bigger on disk too."""
    w, h = size
    rows = b"".join(b"\0" + bytes(v for x in range(w) for v in ((x * 7 + y * 13 + rgb[0]) & 255, rgb[1], rgb[2])) for y in range(h))
    raw = zlib.compress(rows, 1)

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)

    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + chunk(b"IDAT", raw) + chunk(b"IEND", b""))


def _make(rig):
    home = rig.probe('Quickshell.env("HOME")')
    now = time.time()
    for name, (folder, size, age) in PICTURES.items():
        d = os.path.join(home, "Pictures", folder)
        os.makedirs(d, exist_ok=True)
        path = os.path.join(d, name)
        _png(path, size, (40 + age * 30, 90, 160))
        os.utime(path, (now - age * 3600, now - age * 3600))
    return os.path.join(home, "Pictures")


def _names(rig):
    return rig.probe(WIN + ".shown.map(f => f.name)")


def _open(rig):
    rig.ipc("instruments", "archive")
    rig.wait_for(lambda: [w for w in rig.windows() if w["title"] == TITLE], 20, what="the archive's window")
    rig.wait_probe(WIN + "?.items.length ?? 0", 4, 15)


def check_archive_lists_sorts_and_views(rig):
    pics = _make(rig)
    mark = rig.mark()
    try:
        _open(rig)
        # every picture, subfolders too, the hidden folder left out; newest first
        assert _names(rig) == ["alpha.png", "shot-1.png", "beta.png", "gamma.png"], _names(rig)
        dirs = rig.probe(WIN + ".folders.map(f => f.v)")
        assert dirs == ["", "Screenshots", "Trips", "Trips/Coast"], dirs
        # the screenshots as a view of their own
        rig.probe(WIN + ".filter = 'shots'")
        assert _names(rig) == ["shot-1.png"], _names(rig)
        rig.probe(WIN + ".filter = 'all'")
        # a folder
        rig.probe(WIN + ".folder = 'Trips'")
        assert _names(rig) == ["gamma.png"], _names(rig)
        rig.probe(WIN + ".folder = ''")
        # the sorts: name A to Z, then Z to A; size largest first; date again
        rig.probe(WIN + ".sortOn('name')")
        assert _names(rig) == ["alpha.png", "beta.png", "gamma.png", "shot-1.png"], _names(rig)
        rig.probe(WIN + ".sortOn('name')")
        assert _names(rig) == ["shot-1.png", "gamma.png", "beta.png", "alpha.png"], _names(rig)
        rig.probe(WIN + ".sortOn('size')")
        sizes = rig.probe(WIN + ".shown.map(f => f.size)")
        assert sizes == sorted(sizes, reverse=True) and _names(rig)[0] == "alpha.png", (sizes, _names(rig))
        rig.probe(WIN + ".sortOn('date')")
        assert _names(rig)[0] == "alpha.png", _names(rig)

        # the light table: the first picture, fitted, decoded no larger than shown
        rig.probe(WIN + ".view(0)")
        assert rig.probe(WIN + ".viewing") is True
        fitted = "root.find(%s.contentItem, 'objectName', 'archiveFitted')" % WIN
        rig.wait_probe(fitted + ".status === 1", True, 10)
        w, h, pw = rig.probe("[%s.implicitWidth, %s.implicitHeight, %s.width * %s.dpr]" % (fitted, fitted, fitted, WIN))
        assert w <= pw + 1 and abs(w / h - 4 / 3) < 0.02, (w, h, pw)
        # 1:1: the whole picture
        rig.probe(WIN + ".actual = true")
        full = "root.find(%s.contentItem, 'objectName', 'archiveFull')" % WIN
        rig.wait_probe("[%s.implicitWidth, %s.implicitHeight]" % (full, full), [1600, 1200], 10)
        rig.shot("archive-table")

        # keys: Right steps on, Escape puts the table away, the window stays
        x, y, ww, wh = [w for w in rig.windows() if w["title"] == TITLE][0]["rect"]
        rig.click(x + ww // 2, y + wh // 3)
        rig.settle(0.3)
        rig.key_until("Right", lambda: rig.probe(WIN + ".picked") == 1, what="the next picture")
        assert rig.probe(WIN + ".pick.name + ' ' + " + WIN + ".actual") == "shot-1.png false"
        rig.key_until("Escape", lambda: rig.probe(WIN + ".viewing") is False, what="the table put away")
        time.sleep(0.5)
        assert [w for w in rig.windows() if w["title"] == TITLE], "Escape closed the archive"
        assert rig.probe("Instruments.archiveOpen") is True

        # DARKROOM: the picture goes to the preview, left where it is
        rig.probe(WIN + ".picked = 0")
        rig.probe("ShellState.darkroomRequested(%s.pick.path)" % WIN)
        rig.wait_probe("root.shutter.preview.path", os.path.join(pics, "Trips", "Coast", "alpha.png"), 15)
        rig.ipc("screenshot", "close")
        assert os.path.exists(os.path.join(pics, "Trips", "Coast", "alpha.png"))
    finally:
        rig.ipc("screenshot", "close")
        rig.ipc("instruments", "close")
    # (Panel's implicitWidth loop is check_windows' BUG_PANEL_LOOP, known
    # in every window of the tool rack)
    errors = [line for line in rig.log_errors(since=mark) if not re.search(r'QML Panel at .*Binding loop detected for property "implicitWidth"', line)]
    assert not errors, errors
