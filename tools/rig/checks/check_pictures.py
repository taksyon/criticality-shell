# tools/rig/checks/check_pictures.py
"""Radiography, the picture viewer (services/PictureViewer.qml,
modules/pictures): a picture opens fitted to the window with its size and
zoom in the header, the wheel zooms it about the pointer and a plain drag
moves it, its keys zoom it and step through the pictures of its folder, a
large one is decoded at no more than the screen until it is zoomed, a GIF
and an animated WebP play, a file that changes is read again, Fuel handling's Open with offers
it, it comes back after a restart of the shell on the picture it had,
files.pictureDefault makes it what pictures open in, and the package's
criticality-pictures.desktop opens a file here through `crit-shell
picture`."""

import json
import os
import shlex
import shutil
import struct
import subprocess
import zlib

from check_soundtrim import _default, _sum
from rig import Skip, on_rig

RIG = {"group": "pictures", "timeout": 150}

REPO = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..")
TITLE = "Radiography"
ENTRY = "criticality-pictures.desktop"
PANE = "PictureViewer.pane"
VIEW = "root.find(%s, 'objectName', 'pictureView')" % PANE
PIC = PANE + ".picture"
# the place of the picture under x, y of the view, as shares of its width
# and height
UNDER = "(function(p, v, s) { return [(v.contentX + %%f - s.x) / s.width, (v.contentY + %%f - s.y) / s.height]; })(%s, %s, root.find(%s, 'objectName', 'pictureSheet'))" % (PANE, VIEW, PANE)
RED, GREEN, BLUE = (255, 0, 0), (0, 255, 0), (0, 0, 255)


def make_png(path, w, h, rgb, right=None):
    """A PNG of one colour, or of two: `right` is its right half's."""
    def part(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

    row = b"\0" + bytes(rgb) * (w - w // 2 if right else w) + bytes(right or ()) * (w // 2 if right else 0)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path + ".part", "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + part(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + part(b"IDAT", zlib.compress(row * h)) + part(b"IEND", b""))
    os.replace(path + ".part", path)
    return path


def make_bmp(path, w, h, rgb):
    row = bytes(reversed(rgb)) * w
    row += b"\0" * (-len(row) % 4)
    with open(path, "wb") as f:
        f.write(b"BM" + struct.pack("<IHHI", 54 + len(row) * h, 0, 0, 54) + struct.pack("<IiiHHIIiiII", 40, w, h, 1, 24, 0, len(row) * h, 2835, 2835, 0, 0) + row * h)
    return path


def make_gif(path, w, h, frames, delay=5):
    """A GIF that plays: one frame of each colour, `delay` hundredths of a
    second apart, for ever. (Every pixel's code after a clear code, so the
    codes stay three bits wide and no table is kept.)"""
    table = b"".join(bytes(c) for c in frames) + b"\0\0\0" * (4 - len(frames))
    out = b"GIF89a" + struct.pack("<HHBBB", w, h, 0xF1, 0, 0) + table + b"\x21\xff\x0bNETSCAPE2.0\x03\x01\x00\x00\x00"
    for i in range(len(frames)):
        bits, n = 0, 0
        data = bytearray()
        for code in [4, i] * (w * h) + [5]:
            bits |= code << n
            n += 3
            while n >= 8:
                data.append(bits & 255)
                bits >>= 8
                n -= 8
        if n:
            data.append(bits & 255)
        out += b"\x21\xf9\x04\x00" + struct.pack("<H", delay) + b"\x00\x00" + b"\x2c" + struct.pack("<HHHHB", 0, 0, w, h, 0) + b"\x02"
        for at in range(0, len(data), 255):
            out += bytes([len(data[at:at + 255])]) + bytes(data[at:at + 255])
        out += b"\x00"
    with open(path, "wb") as f:
        f.write(out + b"\x3b")
    return path


def _dir(rig, name="pics"):
    d = os.path.join(rig.home, name)
    os.makedirs(d, exist_ok=True)
    return d


def _rect(rig):
    def read():
        found = [w["rect"] for w in rig.windows() if w["title"] == TITLE]
        return found[0] if found else None

    return rig.wait_for(read, 10, what="the viewer's window")


def _view(rig):
    """The view on the screen: x, y, width, height."""
    rect = _rect(rig)
    x, y, w, h = rig.probe("(function(v) { const a = v.mapToItem(null, 0, 0); return [a.x, a.y, v.width, v.height]; })(%s)" % VIEW)
    return rect[0] + x, rect[1] + y, w, h


def _open(rig, path, natural=None):
    """`path` up, on the glass and read; the window has the keys."""
    fresh = not rig.probe("PictureViewer.open")
    rig.ipc("pictures", "open", path)
    rig.wait_probe("PictureViewer.open && %s !== null && PictureViewer.shown === %s" % (PANE, json.dumps(path)), True, 15)
    if natural:
        rig.wait_probe("[%s.natural.width, %s.natural.height, %s.arrivedPath]" % (PANE, PANE, PANE), [natural[0], natural[1], path], 15)
    if fresh:
        # (sway gives a window the keys once it was clicked: the glass)
        rig.settle(1.0)
        x, y, w, h = _view(rig)
        rig.click(int(x + w / 2), int(y + h - 6))
        # (only now: the window has no keys for a while after each key
        # the rig presses, though the next one reaches it)
        rig.wait_probe("root.find(%s, 'objectName', 'pictureKeys').activeFocus" % PANE, True, 5)


def _shut(rig):
    rig.ipc("pictures", "close")
    rig.wait_probe("PictureViewer.open", False, 5)


def _near(got, want):
    return all(abs(a - b) < 12 for a, b in zip(got, want))


def _middle(rig):
    x, y, w, h = _view(rig)
    return rig.pixel(int(x + w / 2), int(y + h / 2))


def check_a_picture_opens_fitted(rig):
    """A small picture is shown at its own size and a large one fitted to
    the glass, each drawn and not only said to be; the header has the
    plant's name, the file, its size in pixels and the zoom; Escape leaves
    the window up; and a file that is no picture says so."""
    d = _dir(rig)
    small = make_png(d + "/small.png", 60, 40, RED)
    large = make_png(d + "/large.png", 3000, 1500, BLUE)
    fake = d + "/words.png"
    with open(fake, "w") as f:
        f.write("only words\n")
    mark = rig.mark()
    try:
        _open(rig, small, (60, 40))
        rig.wait_probe("[%s.fitted, %s.shown]" % (PANE, PANE), [True, 1], 5)
        rig.wait_for(lambda: _near(_middle(rig), RED), 8, what="the red picture on the glass")
        _open(rig, large, (3000, 1500))
        rig.wait_probe("%s.fitted && %s.shown < 1" % (PANE, PANE), True, 5)
        rig.wait_for(lambda: _near(_middle(rig), BLUE), 8, what="the blue picture on the glass")
        # fitted: all of it in the view, and as large as the view lets it be
        x, y, w, h = _view(rig)
        sw, sh = rig.probe("(s => [s.width, s.height])(root.find(%s, 'objectName', 'pictureSheet'))" % PANE)
        assert sw <= w + 0.5 and sh <= h + 0.5 and (abs(sw - w) < 1.5 or abs(sh - h) < 1.5), ((sw, sh), (w, h))
        head = rig.probe("['paneName', 'paneContext', 'paneLine'].map(n => root.find(%s, 'objectName', n)?.text ?? '')" % PANE)
        assert head[0] == "RADIOGRAPHY" and head[1].endswith("pics/large.png"), head
        percent = "%d%%" % round(rig.probe(PANE + ".shown") * 100)
        assert "3000 × 1500" in head[2] and percent in head[2], head
        assert rig.probe("root.find(%s, 'objectName', 'paneLamp') === null" % PANE), "the header's lamp is lit over a picture that is well"
        rig.shot("pictures-fitted")
        rig.key("Escape")
        rig.settle(0.4)
        assert rig.probe("PictureViewer.open") and _rect(rig), "Escape shut the viewer"
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
        # (Qt says so in the log as well: its words, not the shell's)
        _open(rig, fake)
        rig.wait_probe("root.find(%s, 'objectName', 'pictureSays')?.text ?? ''" % PANE, "THIS PICTURE CAN'T BE READ", 8)
        rig.wait_probe("root.find(%s, 'objectName', 'paneLine')?.text ?? ''" % PANE, "CAN'T BE READ", 5)
    finally:
        _shut(rig)


def check_the_wheel_zooms_at_the_pointer(rig):
    """With nothing held, the wheel turned up makes the fitted picture
    larger and turned down smaller; and with room round it to move in,
    the place under the pointer stays under it both ways. (Fitted, it
    can't: the picture stops at the edge of the glass.)"""
    path = make_png(_dir(rig) + "/wheel.png", 2400, 1600, RED, BLUE)
    try:
        _open(rig, path, (2400, 1600))
        x, y, w, h = _view(rig)
        # (off the middle: about the middle every zoom keeps its place)
        sx, sy = w * 0.7, h * 0.35
        rig.move(int(x + sx), int(y + sy))
        rig.settle(0.3)
        fit = rig.probe(PANE + ".shown")
        rig.wheel(-1)
        rig.wait_probe("!%s.fitted && Math.abs(%s.shown / %f - 1.15) < 0.01" % (PANE, PANE, fit), True, 5)
        rig.wheel(1)
        rig.wait_probe("Math.abs(%s.shown / %f - 1) < 0.01" % (PANE, fit), True, 5)
        # at its own size, somewhere in the middle of it
        rig.probe("(%s.zoomTo(1), ((v) => { v.contentX = (v.contentWidth - v.width) / 2; v.contentY = (v.contentHeight - v.height) / 2; })(%s), 1)" % (PANE, VIEW))
        under = UNDER % (sx, sy)
        at = rig.probe(under)
        for _ in range(3):
            rig.wheel(-1)
        rig.wait_probe("Math.abs(%s.shown - 1.15 * 1.15 * 1.15) < 0.01" % PANE, True, 5)
        rig.settle(0.3)
        after = rig.probe(under)
        assert abs(after[0] - at[0]) < 0.002 and abs(after[1] - at[1]) < 0.002, "the place under the pointer moved: %r, then %r" % (at, after)
        rig.wheel(2)
        rig.wait_probe("Math.abs(%s.shown - 1.15) < 0.01" % PANE, True, 5)
        rig.settle(0.3)
        back = rig.probe(under)
        assert abs(back[0] - at[0]) < 0.002 and abs(back[1] - at[1]) < 0.002, "turned back, the place under the pointer moved: %r, then %r" % (at, back)
    finally:
        _shut(rig)


def check_a_drag_moves_it(rig):
    """Zoomed in, a press and a drag on the picture move it by as far as
    the pointer went, with no key held and no mode turned on; and the
    picture under the pointer is the other half of it after."""
    path = make_png(_dir(rig) + "/drag.png", 2400, 1600, RED, BLUE)
    try:
        _open(rig, path, (2400, 1600))
        rig.key("1")
        rig.wait_probe("[%s.fitted, %s.shown]" % (PANE, PANE), [False, 1], 5)
        rig.probe("((v) => { v.contentX = 0; v.contentY = 0; return 1; })(%s)" % VIEW)
        x, y, w, h = _view(rig)
        assert rig.probe("%s.contentWidth - %s.width" % (VIEW, VIEW)) > 300, "the picture at its own size is no wider than the view"
        rig.wait_for(lambda: _near(_middle(rig), RED), 8, what="its left half under the middle")
        start, end = (int(x + w / 2 + 150), int(y + h / 2 + 60)), (int(x + w / 2 - 150), int(y + h / 2 - 60))
        rig.drag(start, end, steps=20)
        # (it may coast on a little after the release)
        rig.wait_probe("%s.contentX >= 250 && %s.contentY >= 90 && !%s.moving" % (VIEW, VIEW, VIEW), True, 8)
        assert rig.probe("[%s.fitted, %s.shown]" % (PANE, PANE)) == [False, 1], "the drag changed the zoom"
        # to its far corner and on: it stops at its edge
        for _ in range(8):
            rig.drag(start, end, steps=8)
        rig.wait_probe("!%s.moving" % VIEW, True, 8)
        ends = rig.probe("(v => [v.contentX - (v.contentWidth - v.width), v.contentY - (v.contentHeight - v.height)])(%s)" % VIEW)
        assert abs(ends[0]) < 1 and abs(ends[1]) < 1, ends
        rig.wait_for(lambda: _near(_middle(rig), BLUE), 8, what="its right half under the middle")
        rig.shot("pictures-dragged")
    finally:
        _shut(rig)


def check_its_keys_zoom_and_fit(rig):
    """1 shows it pixel for pixel, + and - go a quarter up and down, 0 fits
    it again, and a double click goes between fitted and its own size."""
    path = make_png(_dir(rig) + "/keys.png", 2400, 1600, GREEN)
    try:
        _open(rig, path, (2400, 1600))
        fit = rig.probe(PANE + ".shown")
        rig.key("1")
        rig.wait_probe("[%s.fitted, %s.shown]" % (PANE, PANE), [False, 1], 5)
        rig.key("plus")
        rig.wait_probe(PANE + ".shown", 1.25, 5)
        rig.key("minus")
        rig.key("minus")
        rig.wait_probe("Math.abs(%s.shown - 0.8) < 0.001" % PANE, True, 5)
        rig.key("0")
        rig.wait_probe("[%s.fitted, %s.shown]" % (PANE, PANE), [True, fit], 5)
        x, y, w, h = _view(rig)
        rig.click(int(x + w / 2), int(y + h / 2))
        rig.click(int(x + w / 2), int(y + h / 2))
        rig.wait_probe("[%s.fitted, %s.shown]" % (PANE, PANE), [False, 1], 5)
        rig.settle(0.6)
        rig.click(int(x + w / 2), int(y + h / 2))
        rig.click(int(x + w / 2), int(y + h / 2))
        rig.wait_probe(PANE + ".fitted", True, 5)
    finally:
        _shut(rig)


def check_the_keys_step_through_the_folder(rig):
    """The pictures of the folder are listed by name as a file manager
    sorts them (2 before 10), with what is no picture left out; Right and
    Page Down go to the next, Left and Page Up to the one before, End and
    Home to the ends, where it stops; each comes up fitted; the header
    counts them; and the IPC's next and previous do the same."""
    d = _dir(rig, "roll")
    names = ["shot 2.png", "shot 10.png", "Shot 1.bmp", "z.gif", "mark.svg"]
    make_png(d + "/shot 2.png", 80, 60, RED)
    make_png(d + "/shot 10.png", 2400, 1600, BLUE)
    make_bmp(d + "/Shot 1.bmp", 50, 30, GREEN)
    make_gif(d + "/z.gif", 16, 16, [RED, BLUE])
    with open(d + "/mark.svg", "w") as f:
        f.write('<svg xmlns="http://www.w3.org/2000/svg" width="40" height="20"><rect width="40" height="20" fill="#00ff00"/></svg>\n')
    for other in ("notes.txt", ".hidden.png"):
        with open(os.path.join(d, other), "w") as f:
            f.write("not one\n")
    os.makedirs(d + "/folder.png", exist_ok=True)
    order = ["mark.svg", "Shot 1.bmp", "shot 2.png", "shot 10.png", "z.gif"]
    assert sorted(order) == sorted(names)

    def at(name):
        return "[PictureViewer.name, %s.arrivedPath, %s.fitted]" % (PANE, PANE), [name, os.path.join(d, name), True]

    mark = rig.mark()
    try:
        _open(rig, d + "/shot 2.png", (80, 60))
        rig.wait_probe("PictureViewer.names", order, 5)
        assert rig.probe("root.find(%s, 'objectName', 'paneLine').text" % PANE).endswith("3 OF 5"), rig.probe("root.find(%s, 'objectName', 'paneLine').text" % PANE)
        rig.key("plus")
        rig.wait_probe(PANE + ".fitted", False, 5)
        rig.key("Right")
        rig.wait_probe(*at("shot 10.png"), 10)
        rig.wait_for(lambda: _near(_middle(rig), BLUE), 8, what="the next picture drawn")
        rig.key("Left")
        rig.wait_probe(*at("shot 2.png"), 10)
        rig.key("Prior")
        rig.wait_probe(*at("Shot 1.bmp"), 10)
        rig.wait_for(lambda: _near(_middle(rig), GREEN), 8, what="the BMP drawn")
        rig.key("Next")
        rig.wait_probe(*at("shot 2.png"), 10)
        rig.key("End")
        rig.wait_probe(*at("z.gif"), 10)
        rig.key("Right")
        rig.settle(0.5)
        assert rig.probe("PictureViewer.name") == "z.gif", "it went on past the last"
        rig.key("Home")
        rig.wait_probe(*at("mark.svg"), 10)
        # an SVG fills the glass, drawn at the size it is seen at
        rig.wait_probe("%s.shown > 5 && %s.drawn.width > 200" % (PANE, PANE), True, 8)
        rig.wait_for(lambda: _near(_middle(rig), GREEN), 8, what="the drawing")
        rig.key("Left")
        rig.settle(0.5)
        assert rig.probe("PictureViewer.name") == "mark.svg", "it went on before the first"
        rig.ipc("pictures", "next")
        rig.wait_probe(*at("Shot 1.bmp"), 10)
        rig.ipc("pictures", "previous")
        rig.wait_probe(*at("mark.svg"), 10)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_a_gif_plays(rig):
    """A GIF of two frames is shown moving, frame after frame, and stands
    still again once another picture takes its place."""
    d = _dir(rig, "film")
    gif = make_gif(d + "/blink.gif", 16, 16, [RED, BLUE], delay=10)
    png = make_png(d + "/still.png", 60, 40, GREEN)
    try:
        _open(rig, gif, (16, 16))
        rig.wait_probe("[%s.moving, %s.frameCount, %s.playing]" % (PANE, PIC, PIC), [True, 2, True], 8)
        seen = set()
        rig.wait_for(lambda: seen.add(rig.probe(PIC + ".currentFrame")) or len(seen) == 2, 8, interval=0.03, what="both of its frames")
        _open(rig, png, (60, 40))
        rig.wait_probe("[%s.moving, %s.playing === undefined]" % (PANE, PIC), [False, True], 8)
    finally:
        _shut(rig)


def check_a_jpeg_and_a_webp_open(rig):
    """Pictures made by the shell's own Python (Pillow): a JPEG its camera
    turned on its side comes up turned back, its size said as it is seen; a
    WebP is drawn; and an animated WebP plays."""
    python = rig.probe("Quickshell.env('CRITICALITY_PYTHON') || ''")
    d = _dir(rig, "kinds")
    script = ("import sys\nfrom PIL import Image\nd = sys.argv[1]\n"
              "im = Image.new('RGB', (1200, 800), (255, 0, 0))\nex = Image.Exif()\nex[0x0112] = 6\nim.save(d + '/turned.jpg', quality=95, exif=ex)\n"
              "Image.new('RGB', (640, 480), (0, 0, 255)).save(d + '/plate.webp', lossless=True)\n"
              "a, b = Image.new('RGB', (32, 32), (255, 0, 0)), Image.new('RGB', (32, 32), (0, 255, 0))\n"
              "a.save(d + '/blink.webp', save_all=True, append_images=[b], duration=100, loop=0, lossless=True)\n")
    made = subprocess.run([python, "-I", "-c", script, d], capture_output=True, text=True, timeout=60) if python else None
    if made is None or made.returncode != 0:
        raise Skip("no Pillow for this rig's shell to make the pictures with: %s" % (made.stderr.strip()[-200:] if made else "no CRITICALITY_PYTHON"))
    mark = rig.mark()
    try:
        _open(rig, d + "/turned.jpg", (800, 1200))
        rig.wait_probe("(i => i.implicitWidth < i.implicitHeight)(%s)" % PIC, True, 8)
        rig.wait_for(lambda: _near(_middle(rig), RED), 8, what="the JPEG drawn")
        assert "800 × 1200" in rig.probe("root.find(%s, 'objectName', 'paneLine').text" % PANE)
        _open(rig, d + "/plate.webp", (640, 480))
        rig.wait_for(lambda: _near(_middle(rig), BLUE), 8, what="the WebP drawn")
        _open(rig, d + "/blink.webp", (32, 32))
        rig.wait_probe("[%s.moving, %s.frameCount, %s.playing]" % (PANE, PIC, PIC), [True, 2, True], 8)
        seen = set()
        rig.wait_for(lambda: seen.add(rig.probe(PIC + ".currentFrame")) or len(seen) == 2, 8, interval=0.03, what="both of its frames")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_a_large_picture_is_decoded_small_until_zoomed(rig):
    """A picture larger than the screen is decoded off the GUI thread at
    no more than the screen's long side, its own size still said in the
    header; zoomed past what that holds, it is decoded whole, and stays so
    when fitted again. One no larger than the screen is decoded as it is."""
    d = _dir(rig, "big")
    path = make_png(d + "/plate.png", 6000, 3000, BLUE, RED)
    small = make_png(d + "/small.png", 300, 200, RED)
    try:
        _open(rig, small, (300, 200))
        assert rig.probe("[%s.bounded, %s.implicitWidth, %s.asynchronous]" % (PANE, PIC, PIC)) == [False, 300, True]
        _open(rig, path, (6000, 3000))
        bound = rig.probe(PANE + ".bound")
        assert 1024 <= bound < 6000, bound
        if not rig.probe("PictureViewer.natural.width"):
            # (this shell's Python has no Pillow: nothing is known of a
            # picture before it is decoded, and it is decoded whole)
            rig.wait_probe(PIC + ".implicitWidth", 6000, 10)
            raise Skip("no Pillow for this rig's shell: no picture's head is read")
        rig.wait_probe("[%s.bounded, %s.implicitWidth, %s.implicitHeight, %s.asynchronous]" % (PANE, PIC, PIC, PIC), [True, bound, round(bound / 2), True], 10)
        assert "6000 × 3000" in rig.probe("root.find(%s, 'objectName', 'paneLine').text" % PANE)
        # larger, but still no more than it holds: the same picture
        rig.probe("(%s.zoomTo(%s.held * 0.9), 1)" % (PANE, PANE))
        rig.settle(0.5)
        assert rig.probe("[%s.whole, %s.implicitWidth]" % (PANE, PIC)) == [False, bound]
        rig.key("1")
        rig.wait_probe("[%s.whole, %s.implicitWidth, %s.implicitHeight, %s.shown]" % (PANE, PIC, PIC, PANE), [True, 6000, 3000, 1], 15)
        rig.key("0")
        rig.settle(0.5)
        assert rig.probe("[%s.fitted, %s.implicitWidth, %s.natural.width]" % (PANE, PIC, PANE)) == [True, 6000, 6000]
        rig.wait_for(lambda: _near(_middle(rig), BLUE) or _near(_middle(rig), RED), 8, what="the picture still drawn")
    finally:
        _shut(rig)


def check_a_step_never_asks_for_the_picture_before_again(rig):
    """Going from one picture to the next, the decoder is asked for the
    new one only once all of it is known: a still picture is never handed
    to the part that plays (which decodes on the GUI thread), and a large
    one is never asked for whole on the way to or from a small one."""
    d = _dir(rig, "asks")
    big = make_png(d + "/1 plate.png", 6000, 3000, BLUE, RED)
    gif = make_gif(d + "/2 clip.gif", 16, 16, [RED, BLUE])
    small = make_png(d + "/3 small.png", 300, 200, GREEN)
    asked = PANE + ".asked"

    def clear():
        rig.probe("(%s = [], 1)" % asked)

    def went(path, natural):
        rig.wait_probe("[%s.natural.width, %s.natural.height, %s.arrivedPath]" % (PANE, PANE, PANE), [natural[0], natural[1], path], 15)
        rig.settle(0.3)
        got = [a.split("#")[0].split(" ", 2) for a in rig.probe(asked)]
        return [(kind, int(box), name.rsplit("/", 1)[1].replace("%20", " ")) for kind, box, name in got]

    try:
        _open(rig, big, (6000, 3000))
        headed = bool(rig.probe("PictureViewer.natural.width"))
        bound = rig.probe(PANE + ".bound") if headed else 0
        # a still one to one that plays: the film is given the film alone
        clear()
        rig.key("Right")
        assert went(gif, (16, 16)) == [("film", 0, "2 clip.gif")], rig.probe(asked)
        # and back: the still one, in its box, once
        clear()
        rig.key("Left")
        assert went(big, (6000, 3000)) == [("still", bound, "1 plate.png")], rig.probe(asked)
        if not headed:
            raise Skip("no Pillow for this rig's shell: no picture is decoded in a box")
        # a large one to a small one: the large one is not asked for again
        clear()
        rig.ipc("pictures", "open", small)
        got = went(small, (300, 200))
        assert got and all(name == "3 small.png" for _, _, name in got) and got[-1] == ("still", 0, "3 small.png"), got
        # and a small one to a large one: the large one only ever in its box
        clear()
        rig.ipc("pictures", "open", big)
        got = went(big, (6000, 3000))
        assert got[-1] == ("still", bound, "1 plate.png") and ("still", 0, "1 plate.png") not in got, got
        assert rig.probe("[%s.bounded, %s.implicitWidth]" % (PANE, PIC)) == [True, bound]
    finally:
        _shut(rig)


def check_a_changed_file_is_read_again(rig):
    """Written anew (by a rename over it, as most programs do), the picture
    on the glass is the new one with its new size; deleted, the glass and
    the header say it is gone; and shut and opened again with no path, the
    viewer is on the picture it had."""
    d = _dir(rig, "live")
    path = make_png(d + "/live.png", 300, 200, RED)
    try:
        _open(rig, path, (300, 200))
        rig.wait_for(lambda: _near(_middle(rig), RED), 8, what="the first picture")
        make_png(path, 200, 300, GREEN)
        rig.wait_probe("[%s.natural.width, %s.natural.height]" % (PANE, PANE), [200, 300], 10)
        rig.wait_for(lambda: _near(_middle(rig), GREEN), 8, what="the new picture")
        _shut(rig)
        rig.ipc("pictures", "open", "")
        rig.wait_probe("PictureViewer.open && %s !== null" % PANE, True, 10)
        rig.wait_probe("[PictureViewer.shown, %s.natural.width]" % PANE, [path, 200], 10)
        os.unlink(path)
        rig.wait_probe("root.find(%s, 'objectName', 'pictureSays')?.text ?? ''" % PANE, "GONE FROM DISK", 10)
        rig.wait_probe("root.find(%s, 'objectName', 'paneLine')?.text ?? ''" % PANE, "GONE FROM DISK", 5)
    finally:
        _shut(rig)


def check_the_menus_do_what_the_keys_do(rig):
    """The menu key slides FILE and VIEW out; VIEW's Pixel for pixel zooms
    as 1 does, the bar goes back in and the keys are the picture's again."""
    path = make_png(_dir(rig) + "/menu.png", 2400, 1600, RED)
    try:
        _open(rig, path, (2400, 1600))
        rect = _rect(rig)
        bar = "root.find(%s, 'objectName', 'pictureMenuBar')" % PANE
        assert rig.probe(PANE + ".menuOut") is False
        at = rig.spot("objectName", "pictureMenuKey", top=PANE)
        rig.click(int(rect[0] + at[0]), int(rect[1] + at[1]))
        rig.wait_probe("%s.menuOut && %s !== null" % (PANE, bar), True, 5)
        assert rig.probe("[%s.count, %s.menuAt(0).title, %s.menuAt(1).title]" % (bar, bar, bar)) == [2, "File", "View"]
        view = rig.wait_for(lambda: rig.spot("text", "View", top=PANE), 5, what="VIEW on the bar")
        rig.at_rest(lambda: rig.spot("text", "View", top=PANE))
        view = rig.spot("text", "View", top=PANE)
        rig.click(int(rect[0] + view[0]), int(rect[1] + view[1]))
        rig.wait_probe("%s.menuAt(1).visible" % bar, True, 5)
        rig.probe("((m) => { for (let i = 0; i < m.count; i++) if (m.actionAt(i)?.text === 'Pixel for pixel') { m.take(i); return 1; } throw new Error('no such row'); })(%s.menuAt(1))" % bar)
        rig.wait_probe("[%s.fitted, %s.shown, %s.menuOut]" % (PANE, PANE, PANE), [False, 1, False], 5)
        rig.wait_probe("root.find(%s, 'objectName', 'pictureKeys').activeFocus" % PANE, True, 5)
        rig.key("0")
        rig.wait_probe(PANE + ".fitted", True, 5)
    finally:
        _shut(rig)


def check_open_with_offers_it(rig):
    """Fuel handling's Open with lists Radiography for a picture, and Enter
    on it opens the file here; a text file has no such row."""
    d = _dir(rig, "with")
    path = make_png(d + "/plate.png", 120, 80, RED)
    other = d + "/plain.txt"
    with open(other, "w") as f:
        f.write("plain\n")
    row = "Radiography (the shell's picture viewer)"
    mark = rig.mark()
    try:
        rig.ipc("files", "open", d)
        rig.wait_probe("Files.pane !== null && Files.windowOpen", True, 8)
        win = rig.wait_for(lambda: [w for w in rig.windows() if w["title"] == "Fuel handling"][0], 10, what="the file manager's window")
        rig.settle(1.0)
        rig.click(win["rect"][0] + win["rect"][2] // 2, win["rect"][1] + win["rect"][3] * 3 // 4)
        rig.probe("Files.pane.openWith(%r)" % other)
        rig.wait_for(lambda: rig.spot("text", "OPEN PLAIN.TXT WITH", top="Files.pane"), 10, what="Open with on a text file")
        assert rig.spot("text", row, top="Files.pane") is None, "Radiography is offered for a file that is no picture"
        rig.key("Escape")
        rig.probe("Files.pane.openWith(%r)" % path)
        rig.wait_for(lambda: rig.spot("text", "OPEN PLATE.PNG WITH", top="Files.pane"), 10, what="Open with")
        rig.wait_for(lambda: rig.spot("text", row, top="Files.pane"), 10, what="Radiography's row")
        rig.type("radiography")
        rig.wait_for(lambda: rig.probe("root.find(Files.pane, 'text', %r) === null" % "Procedures (the shell's editor)"), 10, what="the list narrowed")
        rig.key("Return")
        rig.wait_probe("[PictureViewer.open, PictureViewer.shown]", [True, path], 10)
        _rect(rig)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("files", "close")
        _shut(rig)


def check_it_can_be_the_default_for_pictures(rig):
    """files.pictureDefault, off by default, puts the viewer first for the
    kinds of picture Qt reads here in the desktop's own list of defaults,
    and off again takes it out: a list of the user's is as it was but for
    that, and one the shell made is gone. mimeapps.list, a link to a file
    nobody can write as Home Manager's is, is never touched, and what it
    says counts again. The sound trimmer's lines, in the same list, stay
    while the viewer's come and go."""
    config = os.path.join(rig.dir, "config")
    listed, usual = os.path.join(config, "hyprland-mimeapps.list"), os.path.join(config, "mimeapps.list")
    kept = os.path.join(rig.dir, "kept-mimeapps.list")
    apps = os.path.join(rig.dir, "data", "applications")
    os.makedirs(apps, exist_ok=True)
    mark = rig.mark()

    def turn(on, section="files", key="pictureDefault"):
        rig.write_config({section: {key: on}})
        rig.wait_probe("Config.%s.%s" % (section, key), on, 10)

    def text():
        try:
            with open(listed) as f:
                return f.read()
        except FileNotFoundError:
            return None

    # (what a desktop entry runs has to be there for xdg-mime)
    shutil.copy(os.path.join(REPO, "packaging", ENTRY), apps)
    with open(os.path.join(apps, "rigviewer.desktop"), "w") as f:
        f.write("[Desktop Entry]\nType=Application\nName=Rig viewer\nExec=/bin/sh %f\nMimeType=image/png;image/jpeg;\n")
    with open(kept, "w") as f:
        f.write("[Default Applications]\nimage/png=rigviewer.desktop\nimage/jpeg=rigviewer.desktop\n")
    os.chmod(kept, 0o444)
    os.symlink(kept, usual)
    before = _sum(kept)
    try:
        assert rig.probe("Config.files.pictureDefault") is False, "it is on by default"
        assert text() is None, "a list was written with the setting off"
        turn(True)
        got = rig.wait_for(text, 8, what="the desktop's list")
        lines = got.splitlines()
        assert lines[0] == "[Default Applications]", got
        for kind in ("image/png", "image/jpeg", "image/gif", "image/bmp"):
            assert "%s=%s;" % (kind, ENTRY) in lines, (kind, got)
        # the kinds that need a plugin: only with it
        plugins = rig.probe("PictureViewer.plugins")
        for word, kind in (("svg", "image/svg+xml"), ("webp", "image/webp"), ("avif", "image/avif"), ("tiff", "image/tiff")):
            assert (("%s=%s;" % (kind, ENTRY)) in lines) == any(word in p for p in plugins), (kind, plugins, got)
        assert not any(l.startswith(("audio/", "video/", "application/", "text/")) for l in lines), got
        for kind in ("image/png", "image/jpeg"):
            assert all(a == ENTRY for a in _default(rig, kind)), (kind, _default(rig, kind))
        turn(False)
        rig.wait_for(lambda: text() is None, 5, what="the shell's own list gone")
        assert all(a == "rigviewer.desktop" for a in _default(rig, "image/png")), _default(rig, "image/png")
        # a list of the user's: theirs stays, before, after and in between
        mine = "# mine\n[Default Applications]\ntext/plain=b.desktop\nimage/png=c.desktop;d.desktop\n\n[Other]\nimage/gif=e.desktop\n"
        with open(listed, "w") as f:
            f.write(mine)
        turn(True)
        got = rig.wait_for(lambda: ENTRY in text() and text(), 5, what="the viewer in the user's list")
        assert "image/png=%s;c.desktop;d.desktop\n" % ENTRY in got and "text/plain=b.desktop\n" in got and got.endswith("[Other]\nimage/gif=e.desktop\n"), got
        # the trimmer's beside it, in and out, and the viewer's stay
        turn(True, "tools", "soundTrimDefault")
        both = rig.wait_for(lambda: "criticality-soundtrim.desktop" in text() and text(), 5, what="the trimmer in the list too")
        assert "image/png=%s;c.desktop;d.desktop\n" % ENTRY in both and "audio/mpeg=criticality-soundtrim.desktop;" in both, both
        turn(False, "tools", "soundTrimDefault")
        rig.wait_for(lambda: text() == got, 5, what="the list with the viewer's lines alone")
        turn(False)
        rig.wait_for(lambda: text() == mine, 5, what="the user's list as it was")
        assert _sum(kept) == before and os.path.islink(usual), "mimeapps.list was touched"
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        turn(False, "tools", "soundTrimDefault")
        turn(False)
        for p in (listed, usual, kept, os.path.join(apps, ENTRY), os.path.join(apps, "rigviewer.desktop")):
            if os.path.lexists(p):
                os.remove(p)


def check_it_opens_from_its_desktop_entry(rig):
    """The package's criticality-pictures.desktop is kept out of menus and
    names no kind of file (it would be a candidate for the default without
    being asked), and what its Exec runs opens a file from the folder it
    was called in: `crit-shell picture`, the package's own wrapper pointed
    at the rig's shell. A second file takes the first one's place."""
    entry = os.path.join(rig.pkg, "share", "applications", ENTRY)
    with open(entry) as f:
        keys = dict(line.rstrip("\n").split("=", 1) for line in f if "=" in line and not line.startswith("#"))
    assert keys.get("Type") == "Application" and keys.get("NoDisplay") == "true", keys
    assert "MimeType" not in keys, keys["MimeType"]
    assert shlex.split(keys["Exec"]) == [os.path.join(rig.pkg, "bin", "crit-shell"), "picture", "%f"], keys["Exec"]
    d = _dir(rig, "entry")
    path, other = make_png(d + "/plate.png", 60, 40, RED), make_png(d + "/plate two.png", 50, 30, BLUE)
    mark = rig.mark()
    try:
        for cwd, arg, want in ((d, "plate.png", path), (rig.home, other, other)):
            r = subprocess.run([rig.wrapper, "picture", arg], cwd=cwd, env=rig.env(), stdin=subprocess.DEVNULL,
                               stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=30)
            assert r.returncode == 0, r.stdout
            rig.wait_probe("[PictureViewer.open, PictureViewer.shown]", [True, want], 10)
            _rect(rig)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


@on_rig(group="pictures-back")
def check_it_comes_back_on_its_picture(rig):
    """After a restart of the shell, and after a kill, the viewer is up
    again on the picture it had, zoomed as it was; one that was fitted
    comes back fitted; and a picture gone meanwhile is not opened."""
    d = _dir(rig, "back")
    path = make_png(d + "/plate.png", 800, 600, BLUE)
    try:
        for sig in ("TERM", "KILL"):
            rig.ipc("pictures", "open", path)
            rig.wait_probe("%s?.arrivedPath ?? ''" % PANE, path, 15)
            _rect(rig)
            rig.probe("(%s.zoomTo(1.5), 1)" % PANE)
            rig.wait_probe("(x => [x.fitted, x.zoom])(%s.leaves())" % PANE, [False, 1.5], 5)
            rig.settle(1.5)
            rig.restart_shell(sig)
            rig.wait_probe("PictureViewer.open && (%s?.arrivedPath ?? '') === %s" % (PANE, json.dumps(path)), True, 40)
            rig.wait_probe("(x => [x.fitted, x.zoom, x.wanted])(%s)" % PANE, [False, 1.5, None], 10)
            _rect(rig)
            rig.wait_for(lambda: _near(_middle(rig), BLUE), 8, what="the picture drawn again")
            rig.probe("(%s.fit(), 1)" % PANE)
            rig.wait_probe("%s.leaves().fitted" % PANE, True, 5)
            rig.settle(1.5)
            rig.restart_shell("TERM")
            rig.wait_probe("PictureViewer.open && (%s?.arrivedPath ?? '') === %s" % (PANE, json.dumps(path)), True, 40)
            rig.wait_probe("[%s.fitted, %s.wanted]" % (PANE, PANE), [True, None], 10)
        os.unlink(path)
        rig.settle(0.8)
        rig.restart_shell("TERM")
        rig.wait_probe("PictureViewer.open && %s !== null" % PANE, True, 40)
        rig.settle(1.0)
        assert rig.probe("[PictureViewer.path, PictureViewer.shown]") == ["", ""], rig.probe("[PictureViewer.path, PictureViewer.shown]")
        assert rig.probe("root.find(%s, 'objectName', 'pictureSays')?.text" % PANE) == "NO PICTURE ON THE GLASS"
    finally:
        _shut(rig)


@on_rig(group="pictures-back")
def check_a_start_leaves_the_default_as_it_is(rig):
    """With files.pictureDefault on, a shell that starts finds the viewer
    in the desktop's list of defaults and leaves the list alone: it is
    not taken out and put back (the kinds it opens are known only a
    moment after the start), so the file is the very one it was."""
    listed = os.path.join(rig.dir, "config", "hyprland-mimeapps.list")

    def turn(on):
        rig.write_config({"files": {"pictureDefault": on}})
        rig.wait_probe("Config.files.pictureDefault", on, 10)

    def state():
        try:
            st = os.stat(listed)
            with open(listed) as f:
                return st.st_ino, st.st_mtime_ns, f.read()
        except FileNotFoundError:
            return None

    try:
        turn(True)
        rig.wait_for(lambda: state() and ENTRY in state()[2], 8, what="the desktop's list")
        rig.settle(0.5)
        was = state()
        for sig in ("TERM", "KILL"):
            rig.restart_shell(sig)
            rig.wait_probe("Config.files.pictureDefault && PictureViewer.plugins !== null", True, 40)
            rig.settle(1.5)
            assert state() == was, (sig, state(), was)
        turn(False)
        rig.wait_for(lambda: state() is None, 5, what="the shell's own list gone")
    finally:
        turn(False)
        if os.path.lexists(listed):
            os.remove(listed)
