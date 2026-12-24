# tools/rig/checks/check_darkroom.py
"""The screenshot preview's retouching desk (modules/shutter/Preview.qml,
and its Retouch item in the plugin): a style chosen with a mark picked up
is given to that mark.

A plain dark picture is held up (`screenshot open`), the desk brought
out with E, and a rectangle, a text and a line drawn with the pointer.
Picked up with the select tool, a swatch recolours the mark (also the
colour already in hand), one change for Ctrl+Z each, which Ctrl+Shift+Z
and Ctrl+Y put back; the mark stays picked up through it all and the
next mark is drawn in the colour too. A weight key and F do the same
for a mark's weight and fill. With nothing picked up a swatch is only
the next mark's colour, and a blur, which has no colour, is left as it
is. The marks are seen in the pixels of the screen; the desk's own
state (picked up, revision, undo) through the probe."""

import os
import struct
import time
import zlib

RIG = {"group": "darkroom"}

TITLE = "Exposure"
PREVIEW = "root.shutter.preview"
DESK = PREVIEW + ".desk"
# the root item of the preview's window: what root.find() looks under
TOP = "(function () { let i = %s; while (i.parent) i = i.parent; return i; })()" % DESK

# the picture: this size and colour, shown at its own size (it is much
# smaller than the rig's screen)
SIZE = (600, 400)
GROUND = (32, 32, 32)

# where the marks go, in the picture's pixels
RECT = ((100, 100), (250, 200))
TEXT = (100, 300)
LINE = ((350, 100), (550, 100))
BLUR = ((350, 250), (500, 350))


# ---- helpers -----------------------------------------------------------


def _png(path, size, rgb):
    """A PNG of one colour, written by hand (no imaging library needed)."""
    w, h = size
    row = b"\0" + bytes(rgb) * w
    raw = zlib.compress(row * h)

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)

    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + chunk(b"IDAT", raw) + chunk(b"IEND", b""))


def _hex(c):
    c = c.lstrip("#")
    return tuple(int(c[i : i + 2], 16) for i in (0, 2, 4))


def _window(rig):
    wins = rig.wait_for(lambda: [w for w in rig.windows() if w["title"] == TITLE], 20, what="the preview's window")
    assert len(wins) == 1, wins
    return wins[0]


class Desk:
    """The desk on the screen: picture pixels to screen pixels, and the
    trays' keys."""

    def __init__(self, rig):
        self.rig = rig
        self.win = _window(rig)
        at = rig.probe("(function () { const p = %s.mapToItem(null, 0, 0); return [p.x, p.y, %s.width, %s.height]; })()" % (DESK, DESK, DESK))
        self.x = self.win["rect"][0] + at[0]
        self.y = self.win["rect"][1] + at[1]
        assert (round(at[2]), round(at[3])) == SIZE, "the picture is not shown at its own size: %r" % (at,)

    def at(self, p):
        return (round(self.x + p[0]), round(self.y + p[1]))

    def key_at(self, name):
        """The middle of a tray's key by its objectName, on the screen."""
        spot = self.rig.spot("objectName", name, top=TOP)
        assert spot, "no %s on show" % name
        return (round(self.win["rect"][0] + spot[0]), round(self.win["rect"][1] + spot[1]))

    def press(self, name):
        self.rig.click(*self.key_at(name))

    def count(self, box, colour, tolerance=28, pad=6):
        """How many pixels of the box (two corners in the picture's
        pixels) are of the colour."""
        (x0, y0), (x1, y1) = box
        region = (round(self.x + min(x0, x1) - pad), round(self.y + min(y0, y1) - pad), abs(x1 - x0) + pad * 2, abs(y1 - y0) + pad * 2)
        return self.rig.image(region).count(colour, tolerance)


def _state(rig):
    return rig.probe("({selected: %s.selected, revision: %s.revision, canUndo: %s.canUndo, canRedo: %s.canRedo, edited: %s.edited, ink: String(%s.ink), weight: %s.weight, fill: %s.fill, saved: %s.saved})"
                     % (DESK, DESK, DESK, DESK, DESK, PREVIEW, PREVIEW, PREVIEW, PREVIEW))


def _palette(rig):
    return [_hex(c) for c in rig.probe("%s.palette.map(c => String(c))" % PREVIEW)]


def _wait_colour(desk, box, colour, least, what):
    desk.rig.wait_for(lambda: desk.count(box, colour) >= least, 5, what=what)


def _wait_gone(desk, box, colour, what, most=10):
    desk.rig.wait_for(lambda: desk.count(box, colour) <= most, 5, what=what)


# ---- the check ---------------------------------------------------------


def check_style_to_picked_mark(rig):
    """A swatch, a weight and the fill go to the mark picked up, as one
    undo each; with none picked up only to the next mark."""
    path = os.path.join(rig.work_dir, "rig-darkroom.png")
    _png(path, SIZE, GROUND)
    mark = rig.mark()
    try:
        rig.ipc("screenshot", "open", path)
        _window(rig)
        rig.wait_probe("%s !== null && %s.showing" % (DESK, PREVIEW), True, 10)
        rig.settle(0.8)
        win = _window(rig)
        # the window's keyboard, then the desk out
        title = rig.wait_for(lambda: rig.spot("text", "EXPOSURE", top=TOP), 10, what="the preview's title")
        rig.click(round(win["rect"][0] + title[0]), round(win["rect"][1] + title[1]))
        rig.key_until("e", lambda: rig.probe(PREVIEW + ".editing") is True and rig.probe(DESK + ".tool") != "", what="the desk out")
        rig.settle(0.8)
        desk = Desk(rig)
        red, _, _, green, _, blue = _palette(rig)[:6]
        rig.probe("%s.setInk(%s.palette[0])" % (PREVIEW, PREVIEW))
        assert _state(rig)["weight"] == 1 and not _state(rig)["fill"], _state(rig)

        # a rectangle and a heavy text, in red
        rig.key("r")
        rig.wait_probe(DESK + ".tool", "rect")
        rig.drag(desk.at(RECT[0]), desk.at(RECT[1]))
        _wait_colour(desk, RECT, red, 300, "a red rectangle")
        rig.key("bracketright", "bracketright")
        rig.wait_probe(PREVIEW + ".weight", 3)
        rig.key("t")
        rig.wait_probe(DESK + ".tool", "text")
        rig.click(*desk.at(TEXT))
        rig.wait_probe(DESK + ".typing", True)
        rig.type("HELLO")
        rig.key("Return")
        rig.wait_probe(DESK + ".typing", False)
        text = ((TEXT[0], TEXT[1] - 22), (TEXT[0] + 130, TEXT[1] + 22))
        _wait_colour(desk, text, red, 300, "a red text")
        rig.key("bracketleft", "bracketleft")
        rig.wait_probe(PREVIEW + ".weight", 1)

        # nothing picked up: a swatch is the next mark's colour alone
        before = _state(rig)
        assert not before["selected"], before
        desk.press("swatch3")
        rig.wait_probe("String(%s.ink)" % PREVIEW, "#%02x%02x%02x" % green)
        rig.settle(0.3)
        assert desk.count(RECT, red) >= 300 and desk.count(text, red) >= 300, "a swatch with nothing picked up recoloured a mark"
        assert _state(rig)["revision"] == before["revision"], (before, _state(rig))
        rig.key("l")
        rig.wait_probe(DESK + ".tool", "line")
        rig.drag(desk.at(LINE[0]), desk.at(LINE[1]))
        _wait_colour(desk, LINE, green, 200, "the next mark, a line, in green")

        # the rectangle picked up and given blue: one change, kept picked up
        rig.key("v")
        rig.wait_probe(DESK + ".tool", "select")
        rig.click(*desk.at((RECT[0][0], 150)))
        rig.wait_probe(DESK + ".selected", True)
        rig.probe(PREVIEW + ".save()")
        rig.wait_probe(PREVIEW + ".saved", True)
        before = _state(rig)
        desk.press("swatch5")
        _wait_colour(desk, RECT, blue, 300, "the rectangle in blue")
        _wait_gone(desk, RECT, red, "the rectangle's red")
        after = _state(rig)
        assert after["selected"] and after["canUndo"] and after["edited"], after
        assert after["revision"] > before["revision"], (before, after)
        assert not after["saved"], "the shot as saved is still taken for the recoloured one: %r" % (after,)
        assert desk.count(text, red) >= 300, "the text changed with the rectangle"

        # Ctrl+Z puts the red back, Ctrl+Shift+Z the blue, then Ctrl+Y
        rig.key_until("ctrl+z", lambda: desk.count(RECT, red) >= 300, what="Ctrl+Z to put the red back")
        assert desk.count(RECT, blue) <= 10
        assert rig.probe(DESK + ".selected") is True, "undo let the rectangle go"
        rig.key_until("ctrl+shift+z", lambda: desk.count(RECT, blue) >= 300, what="Ctrl+Shift+Z to give the blue again")
        rig.key_until("ctrl+z", lambda: desk.count(RECT, red) >= 300, what="Ctrl+Z again")
        rig.key_until("ctrl+y", lambda: desk.count(RECT, blue) >= 300, what="Ctrl+Y to give the blue again")
        assert rig.probe(DESK + ".selected") is True, "redo let the rectangle go"

        # the text picked up and given the colour already in hand (blue)
        rig.click(*desk.at((TEXT[0] + 20, TEXT[1])))
        rig.wait_for(lambda: _state(rig)["selected"] and desk.count(text, red) >= 300, 5, what="the text picked up")
        assert _state(rig)["ink"] == "#%02x%02x%02x" % blue, _state(rig)
        revision = _state(rig)["revision"]
        desk.press("swatch5")
        _wait_colour(desk, text, blue, 300, "the text in blue (the colour in hand already)")
        assert _state(rig)["revision"] > revision
        # two swatches, two changes
        desk.press("swatch3")
        _wait_colour(desk, text, green, 300, "the text in green")
        desk.press("swatch5")
        _wait_colour(desk, text, blue, 300, "the text in blue again")
        rig.key_until("ctrl+z", lambda: desk.count(text, green) >= 300, what="one Ctrl+Z to put the green back, not the red")
        rig.key_until("ctrl+z", lambda: desk.count(text, blue) >= 300, what="a second Ctrl+Z to the blue")
        rig.key_until("ctrl+z", lambda: desk.count(text, red) >= 300, what="a third Ctrl+Z to the red")
        assert desk.count(RECT, blue) >= 300, "undoing the text's colours took the rectangle's"
        rig.key_until("ctrl+y", lambda: desk.count(text, blue) >= 300, what="Ctrl+Y to the blue")
        rig.key("ctrl+y", "ctrl+y")
        rig.wait_for(lambda: desk.count(text, blue) >= 300 and not rig.probe(DESK + ".canRedo"), 5, what="redo to the end, the text blue")

        # a weight key: the text smaller, then back with Ctrl+Z
        heavy = desk.count(text, blue)
        assert _state(rig)["weight"] == 1
        desk.press("weight1")
        rig.wait_for(lambda: 0 < desk.count(text, blue) < heavy * 0.6, 5, what="the text set fine (%d px of it heavy)" % heavy)
        assert rig.probe(DESK + ".selected") is True
        rig.key_until("ctrl+z", lambda: desk.count(text, blue) >= heavy * 0.9, what="Ctrl+Z to the heavy text")

        # the rectangle heavier, and filled with F
        rig.click(*desk.at((RECT[0][0], 150)))
        rig.wait_for(lambda: _state(rig)["selected"] and desk.count(text, blue) >= heavy * 0.9, 5, what="the rectangle picked up")
        fine = desk.count(RECT, blue)
        desk.press("weight3")
        rig.wait_for(lambda: desk.count(RECT, blue) > fine * 2, 5, what="the rectangle heavy (%d px of it fine)" % fine)
        rig.key_until("ctrl+z", lambda: desk.count(RECT, blue) < fine * 1.3, what="Ctrl+Z to the fine rectangle")
        rig.key("f")
        rig.wait_probe(PREVIEW + ".fill", True)
        rig.wait_for(lambda: desk.count(RECT, blue) > 150 * 100 * 0.9, 5, what="the rectangle filled")
        rig.key_until("ctrl+z", lambda: desk.count(RECT, blue) < fine * 1.3, what="Ctrl+Z to the outline")
        rig.key("f")
        rig.wait_probe(PREVIEW + ".fill", False)
        rig.settle(0.3)
        assert desk.count(RECT, blue) < fine * 1.3, "F off filled what Ctrl+Z had emptied"

        # a drag round the wheel is many colours, and one change
        revision = _state(rig)["revision"]
        wheel = desk.key_at("inkWheel")
        rig.drag((wheel[0] - 35, wheel[1]), (wheel[0] + 35, wheel[1] - 10), steps=16)
        rig.wait_for(lambda: desk.count(RECT, blue) <= 10, 5, what="the rectangle in the wheel's colour")
        assert _state(rig)["revision"] > revision + 3, "the wheel gave too few colours to tell: %r" % (_state(rig),)
        assert rig.probe(DESK + ".tinting") is False, "the wheel let go, the desk is still tinting"
        rig.key_until("ctrl+z", lambda: desk.count(RECT, blue) >= 300, what="one Ctrl+Z to the blue before the wheel")
        assert rig.probe(DESK + ".selected") is True

        # a blur picked up: no colour to give it, no change to undo
        rig.key("b")
        rig.wait_probe(DESK + ".tool", "blur")
        rig.drag(desk.at(BLUR[0]), desk.at(BLUR[1]))
        rig.key("v")
        rig.wait_probe(DESK + ".tool", "select")
        rig.click(*desk.at((420, 300)))
        rig.wait_probe(DESK + ".selected", True)
        before = _state(rig)
        desk.press("swatch3")
        rig.wait_probe("String(%s.ink)" % PREVIEW, "#%02x%02x%02x" % green)
        rig.settle(0.3)
        assert _state(rig)["revision"] == before["revision"], (before, _state(rig))
        assert desk.count(BLUR, green) <= 10

        # the next mark takes the colour in hand
        rig.key("l")
        rig.wait_probe(DESK + ".tool", "line")
        under = ((350, 380), (550, 380))
        rig.drag(desk.at(under[0]), desk.at(under[1]))
        _wait_colour(desk, under, green, 200, "the next line in green")
        assert desk.count(RECT, blue) >= 300 and desk.count(text, blue) >= 300
    finally:
        rig.ipc("screenshot", "close")
        if os.path.exists(path):
            os.remove(path)
    rig.wait_for(lambda: not [w for w in rig.windows() if w["title"] == TITLE], 15, what="the preview to go")
    time.sleep(0.3)
    errors = rig.log_errors(since=mark)
    assert not errors, "\n".join(errors[:12])
