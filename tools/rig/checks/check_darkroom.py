# tools/rig/checks/check_darkroom.py
"""The screenshot preview's retouching desk (modules/shutter/Preview.qml,
and its Retouch item in the plugin): a style chosen with a mark picked up
is given to that mark.

A plain dark picture is held up (`screenshot open`), the desk brought
out with E, and a rectangle, a text and a line drawn with the pointer.
Picked up with the select tool, a swatch recolours the mark (also the
colour already in hand), one change for Ctrl+Z each, which Ctrl+Shift+Z
and Ctrl+Y put back; the mark stays picked up through it all and the
next mark is drawn in the colour too. A weight key does the same for a
mark's weight, and F or FILL flips the mark's own fill whatever fill is
in hand. Each undo, redo and restyle is pressed once and must be one
change (the desk's revision up by one), so a pick that made two would
show. With nothing picked up a swatch is only
the next mark's colour, and a blur, which has no colour, is left as it
is. The marks are seen in the pixels of the screen; the desk's own
state (picked up, revision, undo) through the probe."""

import json
import os
import random
import struct
import subprocess
import sys
import time
import zlib

from rig import RigError, on_rig

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_picker as picker  # noqa: E402

# (as a window: the checks of its shape and its size are about that; what
# it opens as unasked, the whole screen, is check_opens_fullscreen's)
RIG = {"group": "darkroom", "config": {"screenshot": {"fullscreen": False}}}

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


def _step(rig, key, predicate, what, again=True):
    """Press the key once: it must make exactly one change (the desk's
    revision up by one, as an undo, a redo or a restyle each do) and
    leave the picture as predicate() wants. With again, the key is
    pressed again only when the revision has not moved at all (a key
    wtype dropped), never to get past a wrong picture; not for a key
    that flips something (F), where a second press can hide a first that
    did nothing."""
    revision = rig.probe(DESK + ".revision")
    for attempt in range(3 if again else 1):
        rig.key(key)
        try:
            rig.wait_for(lambda: rig.probe(DESK + ".revision") != revision, 4, what="%s to make a change" % key)
            break
        except RigError:
            if attempt == 2 or not again:
                raise
    rig.wait_for(predicate, 5, what=what)
    rig.settle(0.2)
    moved = rig.probe(DESK + ".revision") - revision
    assert moved == 1, "%s: one %s made %d changes, not one" % (what, key, moved)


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
        _step(rig, "ctrl+z", lambda: desk.count(RECT, red) >= 300, "one Ctrl+Z to put the red back")
        assert desk.count(RECT, blue) <= 10
        assert rig.probe(DESK + ".selected") is True, "undo let the rectangle go"
        _step(rig, "ctrl+shift+z", lambda: desk.count(RECT, blue) >= 300, "Ctrl+Shift+Z to give the blue again")
        _step(rig, "ctrl+z", lambda: desk.count(RECT, red) >= 300, "Ctrl+Z again")
        _step(rig, "ctrl+y", lambda: desk.count(RECT, blue) >= 300, "Ctrl+Y to give the blue again")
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
        _step(rig, "ctrl+z", lambda: desk.count(text, green) >= 300, "one Ctrl+Z to put the green back, not the red")
        _step(rig, "ctrl+z", lambda: desk.count(text, blue) >= 300, "a second Ctrl+Z to the blue")
        _step(rig, "ctrl+z", lambda: desk.count(text, red) >= 300, "a third Ctrl+Z to the red")
        assert desk.count(RECT, blue) >= 300, "undoing the text's colours took the rectangle's"
        _step(rig, "ctrl+y", lambda: desk.count(text, blue) >= 300, "Ctrl+Y to the blue")
        rig.key("ctrl+y", "ctrl+y")
        rig.wait_for(lambda: desk.count(text, blue) >= 300 and not rig.probe(DESK + ".canRedo"), 5, what="redo to the end, the text blue")

        # a weight key: the text smaller, then back with Ctrl+Z
        heavy = desk.count(text, blue)
        assert _state(rig)["weight"] == 1
        desk.press("weight1")
        rig.wait_for(lambda: 0 < desk.count(text, blue) < heavy * 0.6, 5, what="the text set fine (%d px of it heavy)" % heavy)
        assert rig.probe(DESK + ".selected") is True
        _step(rig, "ctrl+z", lambda: desk.count(text, blue) >= heavy * 0.9, "one Ctrl+Z to the heavy text")

        # the rectangle heavier, and filled with F
        rig.click(*desk.at((RECT[0][0], 150)))
        rig.wait_for(lambda: _state(rig)["selected"] and desk.count(text, blue) >= heavy * 0.9, 5, what="the rectangle picked up")
        fine = desk.count(RECT, blue)
        desk.press("weight3")
        rig.wait_for(lambda: desk.count(RECT, blue) > fine * 2, 5, what="the rectangle heavy (%d px of it fine)" % fine)
        _step(rig, "ctrl+z", lambda: desk.count(RECT, blue) < fine * 1.3, "one Ctrl+Z to the fine rectangle")
        filled = 150 * 100 * 0.9
        _step(rig, "f", lambda: desk.count(RECT, blue) > filled, "F to fill the rectangle", again=False)
        assert _state(rig)["fill"] is True
        _step(rig, "ctrl+z", lambda: desk.count(RECT, blue) < fine * 1.3, "one Ctrl+Z to the outline")
        # F flips the mark's own fill, whatever fill is in hand: an outline
        # with the fill on in hand is filled by one F
        assert _state(rig)["fill"] is True
        _step(rig, "f", lambda: desk.count(RECT, blue) > filled, "one F to fill the outline (the fill in hand on)", again=False)
        assert _state(rig)["fill"] is True and rig.probe(DESK + ".selected") is True, _state(rig)
        # let it go, the fill in hand off: the rectangle stays filled
        rig.click(*desk.at((300, 40)))
        rig.wait_probe(DESK + ".selected", False)
        revision = _state(rig)["revision"]
        rig.key("f")
        rig.wait_probe(PREVIEW + ".fill", False)
        rig.settle(0.3)
        assert _state(rig)["revision"] == revision and desk.count(RECT, blue) > filled, "F with nothing picked up changed the rectangle"
        # picked up again: a filled one with the fill off in hand is
        # emptied by one F, and the tray's FILL key does as F does
        rig.click(*desk.at((175, 150)))
        rig.wait_probe(DESK + ".selected", True)
        _step(rig, "f", lambda: desk.count(RECT, blue) < fine * 1.3, "one F to empty the rectangle (the fill in hand off)", again=False)
        assert _state(rig)["fill"] is False, _state(rig)
        revision = _state(rig)["revision"]
        desk.press("fillKey")
        rig.wait_for(lambda: desk.count(RECT, blue) > filled, 5, what="the FILL key to fill the rectangle")
        assert _state(rig)["revision"] == revision + 1 and _state(rig)["fill"] is True, _state(rig)
        _step(rig, "ctrl+z", lambda: desk.count(RECT, blue) < fine * 1.3, "one Ctrl+Z to the outline again")
        # (let go, the fill in hand off again, and the outline picked up
        # for the wheel)
        rig.click(*desk.at((300, 40)))
        rig.wait_probe(DESK + ".selected", False)
        rig.key("f")
        rig.wait_probe(PREVIEW + ".fill", False)
        rig.click(*desk.at((RECT[0][0], 150)))
        rig.wait_probe(DESK + ".selected", True)
        assert desk.count(RECT, blue) < fine * 1.3

        # a drag round the wheel is many colours, and one change
        revision = _state(rig)["revision"]
        wheel = desk.key_at("inkWheel")
        rig.drag((wheel[0] - 35, wheel[1]), (wheel[0] + 35, wheel[1] - 10), steps=16)
        rig.wait_for(lambda: desk.count(RECT, blue) <= 10, 5, what="the rectangle in the wheel's colour")
        assert _state(rig)["revision"] > revision + 3, "the wheel gave too few colours to tell: %r" % (_state(rig),)
        assert rig.probe(DESK + ".tinting") is False, "the wheel let go, the desk is still tinting"
        _step(rig, "ctrl+z", lambda: desk.count(RECT, blue) >= 300, "one Ctrl+Z to the blue before the wheel")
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


# ---- the card of keys --------------------------------------------------

# the texts on the card, in the order they are made, and where it is in
# the window; null with no card on show
CARD_JS = """(function (top) {
    const card = root.find(top, 'objectName', 'keysCard');
    if (!card)
        return null;
    const texts = [];
    const walk = i => {
        if (typeof i.text === 'string' && i.text !== '')
            texts.push(i.text);
        for (const k of (i.children || []))
            walk(k);
    };
    walk(card);
    const at = card.mapToItem(null, 0, 0);
    const chip = root.find(top, 'objectName', 'keysChip');
    const under = chip.mapToItem(null, chip.width, chip.height);
    return {texts: texts, box: [at.x, at.y, card.width, card.height], columns: root.find(card, 'objectName', 'keysGrid').columns, chip: [under.x, under.y]};
})(%s)""" % TOP

# is anything on show in the window printed with these words in it
PRINTED_JS = """(function (top, words) {
    const walk = i => {
        if (!i || i.visible === false)
            return false;
        if (typeof i.text === 'string' && i.text.includes(words))
            return true;
        for (const k of (i.children || []))
            if (walk(k))
                return true;
        return false;
    };
    return walk(top);
})(%s, %%s)""" % TOP


def _card(rig, win, want_columns, what):
    """The pointer onto the KEYS chip: the card comes up inside the
    window, with every key of the preview's list on it, in so many
    columns."""
    chip = rig.spot("objectName", "keysChip", top=TOP)
    assert chip, "no KEYS chip on the preview"
    rig.move(round(win["rect"][0] + chip[0]), round(win["rect"][1] + chip[1]))
    card = rig.wait_for(lambda: rig.probe(CARD_JS), 5, what="the card of keys, %s" % what)
    rig.settle(0.3)
    card = rig.probe(CARD_JS)
    want = rig.probe(PREVIEW + ".keyList.reduce((all, k) => all.concat([k.key, k.does]), [])")
    assert card["texts"] == want, (what, card["texts"], want)
    assert card["columns"] == want_columns, (what, card["columns"])
    x, y, w, h = card["box"]
    assert x >= 0 and y >= 0 and x + w <= win["rect"][2] and y + h <= win["rect"][3], "%s: the card is not inside the window: %s in %s" % (what, card["box"], win["rect"])
    # under the chip: its right edge at the chip's (unless it would leave
    # the window on the left), its top a little below
    right, bottom = card["chip"]
    assert abs(x + w - right) <= 1.5 or x <= 9, "%s: the card is not under the chip: %s, the chip's corner %s" % (what, card["box"], card["chip"])
    assert 2 <= y - bottom <= 14, "%s: the card is not under the chip: %s, the chip's corner %s" % (what, card["box"], card["chip"])
    return want


# the preview as it comes in a session: floating, at the size it asks for
# (tiled to the whole screen it is laid out again after it is made, which
# hides a card that does not follow its chip)
FLOATS = {"sway_config": ['for_window [title="^Exposure$"] floating enable, border none', "floating_maximum_size -1 x -1"]}


@on_rig(**FLOATS)
def check_keys_card(rig):
    """The preview prints no list of keys on its plate: the KEYS chip in
    its header brings one up on a card while the pointer is on it, the
    preview's own keys in one column, and with the desk out the desk's
    (a key for each tool, and the rest) in three; off the chip it goes."""
    path = os.path.join(rig.work_dir, "rig-darkroom-keys.png")
    _png(path, SIZE, GROUND)
    mark = rig.mark()
    try:
        rig.ipc("screenshot", "open", path)
        _window(rig)
        rig.wait_probe("%s !== null && %s.showing" % (DESK, PREVIEW), True, 10)
        rig.settle(0.8)
        win = _window(rig)
        title = rig.wait_for(lambda: rig.spot("text", "EXPOSURE", top=TOP), 10, what="the preview's title")
        rest = (round(win["rect"][0] + title[0]), round(win["rect"][1] + title[1]))
        rig.click(*rest)
        for words in ("ESC CLOSE", "COPY AND CLOSE"):
            assert rig.probe(PRINTED_JS % json.dumps(words)) is False, "the keys are still printed on the plate (%s)" % words
        assert rig.probe(CARD_JS) is None
        keys = _card(rig, win, 1, "the preview")
        assert keys[:8] == ["C", "COPY", "S", "SAVE", "⇧S", "SAVE AS", "E", "EDIT"] and keys[-2:] == ["ESC", "CLOSE"], keys
        rig.move(*rest)
        rig.wait_for(lambda: rig.probe(CARD_JS) is None, 5, what="the card to go")
        # the desk out: its keys
        rig.key_until("e", lambda: rig.probe(PREVIEW + ".editing") is True and rig.probe(DESK + ".tool") != "", what="the desk out")
        rig.settle(0.8)
        win = _window(rig)
        keys = _card(rig, win, 3, "the desk")
        tools = rig.probe(PREVIEW + ".tools.length")
        assert len(keys) == 2 * (tools + 18) and tools >= 15, (tools, len(keys))
        for pair in (["P", "PEN"], ["G", "MEASURE"], ["⇧G", "STICK RULER"], ["F11", "FULL SCREEN"], ["CTRL+Z", "UNDO"], ["E", "DONE"], ["+ −", "ZOOM"], ["CTRL+0", "FIT"]):
            assert any(keys[i:i + 2] == pair for i in range(0, len(keys), 2)), (pair, keys)
        assert rig.probe(PRINTED_JS % json.dumps("SHIFT STRAIGHT")) is False
        rig.move(*rest)
        rig.wait_for(lambda: rig.probe(CARD_JS) is None, 5, what="the card to go")
    finally:
        rig.ipc("screenshot", "close")
        if os.path.exists(path):
            os.remove(path)
    rig.wait_for(lambda: not [w for w in rig.windows() if w["title"] == TITLE], 15, what="the preview to go")
    time.sleep(0.3)
    errors = rig.log_errors(since=mark)
    assert not errors, "\n".join(errors[:12])


# ---- the zoom ----------------------------------------------------------

# a shot larger than the screen has room for, so it is shown fitted, well
# under its own size, and actual size is a zoom in
BIG = (2400, 1600)

VIEW_JS = "(function () { const v = %s.view; return {x: v.x, y: v.y, w: v.width, h: v.height, zoom: %s.zoom, actual: %s.actualZoom, width: %s.width, height: %s.height}; })()" % (DESK, DESK, DESK, DESK, DESK)


def _desk_box(rig, win):
    at = rig.probe("(function () { const p = %s.mapToItem(null, 0, 0); return [p.x, p.y]; })()" % DESK)
    return win["rect"][0] + at[0], win["rect"][1] + at[1]


def _press(rig, win, name):
    spot = rig.spot("objectName", name, top=TOP)
    assert spot, "no %s on show" % name
    rig.click(round(win["rect"][0] + spot[0]), round(win["rect"][1] + spot[1]))


def check_zoom(rig):
    """The desk zooms while marks are drawn: + about the pointer (the
    point of the shot under it stays under it), the plain wheel pans a
    shot zoomed in, a rectangle dragged out zoomed in is drawn where the
    pointer went (seen on the screen, then again fitted, where the view
    says it is in the shot), Ctrl+1 is actual size and Ctrl+0 the whole
    shot again; the 1:1 and whole-shot keys in the tray do the same (the zoom
    tool is check_darkroom_tools'). (Ctrl+wheel is the
    same zoomBy() as +: the rig's pointer cannot hold Ctrl.)"""
    path = os.path.join(rig.work_dir, "rig-darkroom-zoom.png")
    _png(path, BIG, GROUND)
    mark = rig.mark()
    try:
        rig.ipc("screenshot", "open", path)
        _window(rig)
        rig.wait_probe("%s !== null && %s.showing" % (DESK, PREVIEW), True, 10)
        rig.settle(0.8)
        win = _window(rig)
        title = rig.wait_for(lambda: rig.spot("text", "EXPOSURE", top=TOP), 10, what="the preview's title")
        rig.click(round(win["rect"][0] + title[0]), round(win["rect"][1] + title[1]))
        rig.key_until("e", lambda: rig.probe(PREVIEW + ".editing") is True and rig.probe(DESK + ".tool") != "", what="the desk out")
        rig.settle(0.8)
        rig.probe("%s.setInk(%s.palette[0])" % (PREVIEW, PREVIEW))
        # heavy, so the line is whole pixels wide fitted too
        rig.probe(PREVIEW + ".setWeight(3)")
        red = _palette(rig)[0]
        v = rig.probe(VIEW_JS)
        assert v["zoom"] == 1 and v["w"] == BIG[0] and v["actual"] > 1.5, v
        ox, oy = _desk_box(rig, win)
        scale = BIG[0] / v["width"]

        # + with the pointer on the desk: the shot point under it stays
        p = (v["width"] * 0.3, v["height"] * 0.4)
        rig.move(round(ox + p[0]), round(oy + p[1]))
        rig.wait_probe(DESK + ".pointerIn", True)
        rig.settle(0.2)
        under = (rig.probe(DESK + ".pointerAt.x") * scale, rig.probe(DESK + ".pointerAt.y") * scale)
        rig.key_until("plus", lambda: rig.probe(DESK + ".zoom") > 1.4, what="+ to zoom in")
        z = rig.probe(VIEW_JS)
        assert abs(z["zoom"] - 1.5) < 0.01, z
        px = rig.probe("%s.pointerAt.x" % DESK)
        py = rig.probe("%s.pointerAt.y" % DESK)
        now = (z["x"] + px * z["w"] / z["width"], z["y"] + py * z["h"] / z["height"])
        assert abs(now[0] - under[0]) < 4 and abs(now[1] - under[1]) < 4, "zoomed about %r, not the point under the pointer %r (%r)" % (now, under, z)
        rig.key("plus")
        z = rig.wait_for(lambda: (lambda v: v if v["zoom"] > 2.2 else None)(rig.probe(VIEW_JS)), 5, what="a second +")
        reading = rig.probe("(function () { const r = root.find(%s, 'objectName', 'zoomReading'); return r ? r.visible : null; })()" % TOP)
        assert reading is True, "no zoom reading on the shot while zoomed"

        # the plain wheel pans it
        rig.wheel(3)
        rig.wait_for(lambda: rig.probe(VIEW_JS)["y"] > z["y"] + 5, 5, what="the wheel to pan the shot down")
        z = rig.probe(VIEW_JS)

        # a rectangle dragged out, zoomed in: on the screen where the
        # pointer went
        rig.key("r")
        rig.wait_probe(DESK + ".tool", "rect")
        a = (z["width"] * 0.25, z["height"] * 0.3)
        b = (z["width"] * 0.6, z["height"] * 0.7)
        rig.drag((round(ox + a[0]), round(oy + a[1])), (round(ox + b[0]), round(oy + b[1])))
        side = ((round(ox + a[0]) - 6, round(oy + a[1]) + 10, 12, round(b[1] - a[1]) - 20))
        rig.wait_for(lambda: rig.image(side).count(red, 28) >= side[3] * 4, 5, what="the rectangle's left side under the pointer's path, zoomed in")
        pic_a = (z["x"] + a[0] * z["w"] / z["width"], z["y"] + a[1] * z["h"] / z["height"])
        pic_b = (z["x"] + b[0] * z["w"] / z["width"], z["y"] + b[1] * z["h"] / z["height"])

        # Ctrl+1: actual size; Ctrl+0: the whole shot, the rectangle where
        # the view put it
        rig.key("ctrl+1")
        rig.wait_for(lambda: abs(rig.probe(DESK + ".zoom") - rig.probe(DESK + ".actualZoom")) < 0.01, 5, what="Ctrl+1 to actual size")
        rig.key("ctrl+0")
        rig.wait_probe(DESK + ".zoom", 1)
        fa = (ox + pic_a[0] / scale, oy + pic_a[1] / scale)
        fb = (ox + pic_b[0] / scale, oy + pic_b[1] / scale)
        left = (round(fa[0]) - 4, round(fa[1]) + 6, 8, round(fb[1] - fa[1]) - 12)
        top = (round(fa[0]) + 6, round(fa[1]) - 4, round(fb[0] - fa[0]) - 12, 8)
        rig.wait_for(lambda: rig.image(left).count(red, 28) >= left[3], 5, what="the rectangle's left side, fitted, where it was drawn zoomed in")
        rig.wait_for(lambda: rig.image(top).count(red, 28) >= top[2], 5, what="the rectangle's top, fitted, where it was drawn zoomed in")

        # the tray's keys
        _press(rig, win, "zoomActual")
        rig.wait_for(lambda: rig.probe(DESK + ".zoom") > 1.4, 5, what="the 1:1 key")
        _press(rig, win, "zoomFit")
        rig.wait_probe(DESK + ".zoom", 1)
    finally:
        rig.probe(PREVIEW + ".weight = 1")
        rig.ipc("screenshot", "close")
        if os.path.exists(path):
            os.remove(path)
    rig.wait_for(lambda: not [w for w in rig.windows() if w["title"] == TITLE], 15, what="the preview to go")
    time.sleep(0.3)
    errors = rig.log_errors(since=mark)
    assert not errors, "\n".join(errors[:12])


MENU_UP_JS = "root.find(%s, 'text', 'Paste') !== null" % TOP


def check_pan_follows_the_hand(rig):
    """Zoomed in, a wheel's notch pans the shot 60 pixels of the desk and
    two fingers on a touchpad pan it as far as they move (not by the
    wheel angle Qt makes of them, which is twelve times that), down and
    across. Only the left button draws: the middle button drags the shot
    about with the text tool in hand and starts no text, and a right
    click on nothing with the pen brings up the mark menu and leaves no
    dot. With the desk put away the whole shot is on show again."""
    path = os.path.join(rig.work_dir, "rig-darkroom-pan.png")
    _png(path, BIG, GROUND)
    mark = rig.mark()
    try:
        rig.ipc("screenshot", "open", path)
        _window(rig)
        rig.wait_probe("%s !== null && %s.showing" % (DESK, PREVIEW), True, 10)
        rig.settle(0.8)
        win = _window(rig)
        title = rig.wait_for(lambda: rig.spot("text", "EXPOSURE", top=TOP), 10, what="the preview's title")
        rig.click(round(win["rect"][0] + title[0]), round(win["rect"][1] + title[1]))
        rig.key_until("e", lambda: rig.probe(PREVIEW + ".editing") is True and rig.probe(DESK + ".tool") != "", what="the desk out")
        rig.settle(0.8)
        v = rig.probe(VIEW_JS)
        ox, oy = _desk_box(rig, win)
        mid = (round(ox + v["width"] / 2), round(oy + v["height"] / 2))
        rig.move(*mid)
        rig.wait_probe(DESK + ".pointerIn", True)
        rig.key_until("plus", lambda: rig.probe(DESK + ".zoom") > 1.4, what="+ to zoom in")
        rig.key("plus")
        z = rig.wait_for(lambda: (lambda v: v if v["zoom"] > 2.2 else None)(rig.probe(VIEW_JS)), 5, what="a second +")
        # picture pixels to one pixel of the desk
        k = z["w"] / z["width"]

        def moved(by, what):
            want = (z["x"] + by[0] * k, z["y"] + by[1] * k)

            def there():
                v = rig.probe(VIEW_JS)
                assert abs(v["x"] - want[0]) < 3 and abs(v["y"] - want[1]) < 3, "the view is at (%.0f, %.0f), not (%.0f, %.0f)" % (v["x"], v["y"], want[0], want[1])
                return v

            return rig.wait_for(there, 5, what="%s to move the view by %r pixels of the desk" % (what, by))

        rig.wheel(1)
        z = moved((0, 60), "a notch of the wheel")
        rig.pointer.scroll(40)
        z = moved((0, 40), "two fingers down a touchpad, 40 pixels")
        rig.pointer.scroll(40, horizontal=True)
        z = moved((40, 0), "two fingers across a touchpad, 40 pixels")

        # the middle button with the text tool: the shot dragged, no text
        rig.key("t")
        rig.wait_probe(DESK + ".tool", "text")
        rig.drag((mid[0] + 60, mid[1] + 40), (mid[0] - 20, mid[1] - 10), button="middle")
        z = moved((80, 50), "a middle-button drag")
        assert rig.probe(DESK + ".typing") is False, "the middle button started a text"

        # a right click on nothing with the pen: the menu, and no dot
        rig.key("p")
        rig.wait_probe(DESK + ".tool", "pen")
        rig.click(mid[0], mid[1], button="right")
        rig.wait_probe(MENU_UP_JS, True)
        rig.key("Escape")
        rig.wait_probe(MENU_UP_JS, False)
        got = rig.probe("[%s.revision, %s.canUndo, %s.tool, %s.editing]" % (DESK, DESK, DESK, PREVIEW))
        assert got == [0, False, "pen", True], "a right click with the pen left a mark, or Esc on the menu did more than close it: %r" % (got,)

        # the desk away: the whole shot
        rig.key_until("e", lambda: rig.probe(PREVIEW + ".editing") is False, what="the desk away")
        rig.wait_probe(DESK + ".zoom", 1)
    finally:
        rig.ipc("screenshot", "close")
        if os.path.exists(path):
            os.remove(path)
    rig.wait_for(lambda: not [w for w in rig.windows() if w["title"] == TITLE], 15, what="the preview to go")
    time.sleep(0.3)
    errors = rig.log_errors(since=mark)
    assert not errors, "\n".join(errors[:12])


# ---- a window smaller than the preview asks for ------------------------

# given a size, as tiling does: narrower and shorter than it asks for, and
# just tall enough for a tray (too short for one hung as far down the
# plate's side as it is in a window of the size asked for)
NARROW = {"sway_config": ['for_window [title="^Exposure$"] floating enable, resize set 900 760, border none', "floating_maximum_size -1 x -1"]}

# the trays' plates and the keys at their feet, as boxes in the window
TRAYS_JS = """(function (top) {
    const box = i => { const p = i.mapToItem(null, 0, 0); return [p.x, p.y, i.width, i.height]; };
    const clear = root.find(top, 'text', 'CLEAR');
    const fill = root.find(top, 'objectName', 'fillKey');
    return {clear: box(clear), fill: box(fill), tray: box(clear.parent.parent)};
})(%s)""" % TOP

# every key on the plate and the shot's frame, as boxes in the window
FIT_JS = """(function (top) {
    const box = i => { const p = i.mapToItem(null, 0, 0); return [p.x, p.y, i.width, i.height]; };
    // (by the CLOSE key, should the row have lost its name)
    const row = root.find(top, 'objectName', 'keyRow') || root.find(top, 'text', 'CLOSE').parent;
    const keys = [];
    for (const k of row.children)
        if (k.visible && k.width > 0)
            keys.push(box(k));
    const desk = %s;
    return {keys: keys, shot: box(desk), plate: box(desk.parent.parent)};
})(%s)""" % (DESK, TOP)


@on_rig(**NARROW)
def check_fits_a_small_window(rig):
    """Given a window smaller than it asks for (tiled), the preview fits
    it: the shot is scaled down and every key (COPY to CLOSE) is inside
    the window, wrapped onto a second row if need be; the plate too, and
    the trays when the desk comes out, down to their feet (CLEAR, FILL)
    in a window just as tall as a tray: they hang higher for it."""
    path = os.path.join(rig.work_dir, "rig-darkroom-small.png")
    _png(path, BIG, GROUND)
    mark = rig.mark()
    try:
        rig.ipc("screenshot", "open", path)
        _window(rig)
        rig.wait_probe("%s !== null && %s.showing" % (DESK, PREVIEW), True, 10)
        rig.wait_for(lambda: _window(rig)["rect"][2] <= 905, 10, what="the window given its small size")
        rig.settle(0.8)
        win = _window(rig)
        w, h = win["rect"][2], win["rect"][3]
        asked = rig.probe("[%s.parent.parent.askWidth, %s.parent.parent.width]" % (DESK, DESK))
        assert asked[0] is None or asked[0] > asked[1] + 100, "the plate asks for no more than it was given (%s): nothing to fit" % (asked,)
        got = rig.probe(FIT_JS)
        inside = lambda b: b[0] >= -0.5 and b[1] >= -0.5 and b[0] + b[2] <= w + 0.5 and b[1] + b[3] <= h + 0.5
        assert len(got["keys"]) >= 5, got
        for k in got["keys"]:
            assert inside(k), "a key is out of the window (%dx%d): %r" % (w, h, k)
        assert inside(got["shot"]), "the shot is out of the window (%dx%d): %r" % (w, h, got["shot"])
        assert inside(got["plate"]), "the plate is out of the window (%dx%d): %r" % (w, h, got["plate"])
        assert abs(got["shot"][2] / got["shot"][3] - BIG[0] / BIG[1]) < 0.02, "the shot is not scaled in proportion: %r" % (got["shot"],)
        # the desk out: its trays inside the window too
        title = rig.wait_for(lambda: rig.spot("text", "EXPOSURE", top=TOP), 10, what="the preview's title")
        rig.click(round(win["rect"][0] + title[0]), round(win["rect"][1] + title[1]))
        rig.key_until("e", lambda: rig.probe(PREVIEW + ".editing") is True, what="the desk out")
        rig.settle(0.8)
        for name in ("swatch0", "zoomActual", "fillKey"):
            spot = rig.spot("objectName", name, top=TOP)
            assert spot and 0 <= spot[0] <= w and 0 <= spot[1] <= h, "%s is out of the window: %r" % (name, spot)
        # and their feet: the window is as tall as a tray, so all of it
        trays = rig.probe(TRAYS_JS)
        assert trays["tray"][3] + 8 <= h, "the window (%d high) is no taller than a tray (%r): nothing to see" % (h, trays["tray"])
        for name in ("tray", "clear", "fill"):
            assert inside(trays[name]), "the tools' %s runs out of the window (%dx%d): %r" % (name, w, h, trays[name])
    finally:
        rig.ipc("screenshot", "close")
        if os.path.exists(path):
            os.remove(path)
    rig.wait_for(lambda: not [w for w in rig.windows() if w["title"] == TITLE], 15, what="the preview to go")
    time.sleep(0.3)
    errors = rig.log_errors(since=mark)
    assert not errors, "\n".join(errors[:12])


# ---- SAVE AS -----------------------------------------------------------


def check_save_as(rig):
    """SAVE AS (its key, or Shift+S) asks the file picker, at the
    screenshots' folder with a new shot's name; the shot is saved where it
    says, .png whatever ending is typed, and the header says where. The
    same name again is replaced only once REPLACE is pressed. Esc on the
    preview, or the key again, puts the picker away and leaves the preview;
    the preview shut takes the picker with it. With marks on the shot, it
    is not saved over the shot itself."""
    path = os.path.join(rig.work_dir, "rig-darkroom-as.png")
    _png(path, SIZE, GROUND)
    mark = rig.mark()

    def answer(name, folder=None):
        """The picker's name field filled, and its key pressed."""
        picker.up(rig)
        if folder:
            rig.probe("%s.go(%s)" % (picker.PANE, json.dumps(folder)))
            rig.wait_probe("%s.path" % picker.PANE, folder, 5)
        picker.press(rig, "pickerName")
        rig.key("ctrl+a")
        rig.type(name)
        rig.key("Return")

    def shift_s(why):
        rig.click(*rest)
        rig.key_until("shift+s", lambda: rig.probe(PREVIEW + ".asking") is True, what="Shift+S " + why)
        picker.up(rig)

    try:
        rig.ipc("screenshot", "open", path)
        _window(rig)
        rig.wait_probe("%s !== null && %s.showing" % (DESK, PREVIEW), True, 10)
        rig.settle(0.8)
        win = _window(rig)
        title = rig.wait_for(lambda: rig.spot("text", "EXPOSURE", top=TOP), 10, what="the preview's title")
        rest = (round(win["rect"][0] + title[0]), round(win["rect"][1] + title[1]))
        rig.click(*rest)
        _press(rig, win, "saveAsKey")
        rig.wait_probe(PREVIEW + ".asking", True)
        picker.up(rig)
        start = rig.probe(picker.PANE + ".path")
        assert start.startswith(rig.home), start
        chosen = os.path.join(start, "rig-chosen")
        os.makedirs(chosen, exist_ok=True)
        rig.probe("FilePicker.cancel(%s.asked)" % PREVIEW)
        rig.wait_probe(PREVIEW + ".asking", False)
        picker.gone(rig)
        assert rig.probe(PREVIEW + ".showing") is True

        win = _window(rig)
        shift_s("to ask")
        answer("my-shot", chosen)
        want = os.path.join(chosen, "my-shot.png")
        rig.wait_for(lambda: os.path.exists(want), 5, what="the shot saved as %s" % want)
        picker.gone(rig)
        assert rig.probe(PREVIEW + ".asking") is False
        assert rig.probe(PREVIEW + ".savedPath") == want, rig.probe(PREVIEW + ".savedPath")
        with open(want, "rb") as f:
            assert f.read(8) == b"\x89PNG\r\n\x1a\n"

        # another file's name: asked about, and replaced once told to; the
        # picker is back at the folder saved to last. Another ending typed
        # is not the one written
        other = os.path.join(chosen, "plain.jpg.png")
        with open(other, "w") as f:
            f.write("not a picture")
        shift_s("again")
        assert rig.probe(picker.PANE + ".path") == chosen, "not at the folder saved to last"
        answer("plain.jpg")
        rig.wait_probe(picker.item("pickerReplace") + " !== null", True, 5)
        with open(other) as f:
            assert f.read() == "not a picture", "replaced before it was said"
        picker.press(rig, "pickerReplace")
        picker.gone(rig)
        rig.wait_probe(PREVIEW + ".savedPath", other, 5)
        with open(other, "rb") as f:
            assert f.read(8) == b"\x89PNG\r\n\x1a\n"
        assert not os.path.exists(other[:-4]), "a PNG was written under the name plain.jpg"

        # Esc back on the preview: the picker goes, the preview stays
        shift_s("a third time")
        rig.click(*rest)
        rig.key_until("Escape", lambda: rig.probe(PREVIEW + ".asking") is False, what="Esc to put the picker away")
        picker.gone(rig)
        assert rig.probe(PREVIEW + ".showing") is True, "Esc closed the preview with the picker"

        # marks on it: never over the shot they are on, but anywhere else
        rig.click(*rest)
        rig.key_until("e", lambda: rig.probe(PREVIEW + ".editing") is True and rig.probe(DESK + ".tool") != "", what="the desk out")
        rig.settle(0.8)
        desk = Desk(rig)
        rig.key("r")
        rig.wait_probe(DESK + ".tool", "rect")
        rig.drag(desk.at(RECT[0]), desk.at(RECT[1]))
        rig.wait_probe(PREVIEW + ".edited", True, 5)
        with open(other, "rb") as f:
            before = f.read()
        rig.probe("%s.saveAs()" % PREVIEW)
        answer("plain.jpg")
        picker.press(rig, "pickerReplace")
        picker.gone(rig)
        assert rig.probe(PREVIEW + ".saveFault").startswith("THAT IS THE SHOT"), rig.probe(PREVIEW + ".saveFault")
        with open(other, "rb") as f:
            assert f.read() == before, "saved over the shot being marked"
        rig.probe("%s.saveAs()" % PREVIEW)
        answer("marked")
        rig.wait_probe(PREVIEW + ".savedPath", os.path.join(chosen, "marked.png"), 5)
        assert rig.probe(PREVIEW + ".saveFault") == "" and os.path.getsize(os.path.join(chosen, "marked.png")) > 0

        # shut with the picker out: both go
        shift_s("a last time")
        rig.ipc("screenshot", "close")
        picker.gone(rig)
    finally:
        rig.ipc("screenshot", "close")
        if os.path.exists(path):
            os.remove(path)
    rig.wait_for(lambda: not [w for w in rig.windows() if w["title"] == TITLE], 15, what="the preview to go")
    time.sleep(0.3)
    errors = rig.log_errors(since=mark)
    assert not errors, "\n".join(errors[:12])


def _marked(rig, path):
    """The shot at `path` held up with a rectangle on it, and a folder
    beside the screenshots' for what it is saved to."""
    rig.ipc("screenshot", "open", path)
    win = _window(rig)
    rig.wait_probe("%s !== null && %s.showing" % (DESK, PREVIEW), True, 10)
    rig.settle(0.8)
    title = rig.wait_for(lambda: rig.spot("text", "EXPOSURE", top=TOP), 10, what="the preview's title")
    rig.click(round(win["rect"][0] + title[0]), round(win["rect"][1] + title[1]))
    rig.key_until("e", lambda: rig.probe(PREVIEW + ".editing") is True and rig.probe(DESK + ".tool") != "", what="the desk out")
    rig.settle(0.8)
    rig.probe("%s.tool = 'rect'" % DESK)
    rig.probe("(d => { d.press(100, 100); d.drag(250, 200); d.release(250, 200); })(%s)" % DESK)
    rig.wait_probe(PREVIEW + ".edited", True, 5)
    folder = os.path.join(rig.work_dir, "rig-darkroom-kept")
    os.makedirs(folder, exist_ok=True)
    return folder


def _put_away(rig, path):
    rig.ipc("screenshot", "close")
    if os.path.exists(path):
        os.remove(path)
    rig.wait_for(lambda: not [w for w in rig.windows() if w["title"] == TITLE], 15, what="the preview to go")


# A small disk mounted in the shell's own mount namespace (rig.py's sandbox):
# only the shell sees it, and this file through /proc/PID/root
SMALL_DISK = r"""
import ctypes, os, sys
libc = ctypes.CDLL(None, use_errno=True)
fds = [(os.open("/proc/%s/ns/%s" % (sys.argv[1], ns), os.O_RDONLY), flag) for ns, flag in (("user", 0x10000000), ("mnt", 0x20000))]
for fd, flag in fds:
    if libc.setns(fd, flag) != 0:
        raise OSError(ctypes.get_errno(), "setns")
if libc.mount(b"tmpfs", sys.argv[2].encode(), b"tmpfs", 0, b"size=128k,mode=777") != 0:
    raise OSError(ctypes.get_errno(), "mount")
"""


def check_save_over_on_a_full_disk(rig):
    """A shot with marks saved over a file on a disk too small for it: it
    says it could not, and the file that was there is whole still, with
    nothing half made beside it."""
    path = os.path.join(rig.work_dir, "rig-darkroom-noise.png")
    w, h = SIZE
    noise = random.Random(7)
    # (noise: it takes hundreds of kB however well it is packed)
    raw = zlib.compress(b"".join(b"\0" + noise.randbytes(w * 3) for _ in range(h)))

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)

    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + chunk(b"IDAT", raw) + chunk(b"IEND", b""))
    try:
        folder = _marked(rig, path)
        small = os.path.join(folder, "small")
        os.makedirs(small, exist_ok=True)
        pid = rig.probe("Quickshell.processId")
        made = subprocess.run([sys.executable, "-I", "-c", SMALL_DISK, str(pid), small], capture_output=True, text=True, timeout=20)
        assert made.returncode == 0, made.stderr
        seen = "/proc/%d/root%s" % (pid, small)
        old = os.path.join(small, "old.png")
        before = b"the picture that was there\n" * 1500
        with open(os.path.join(seen, "old.png"), "wb") as f:
            f.write(before)
        assert os.statvfs(seen).f_blocks * os.statvfs(seen).f_frsize == 128 * 1024, "the small disk is not there"
        rig.probe("%s.saveTo(%s, true)" % (PREVIEW, json.dumps(old)))
        assert rig.probe(PREVIEW + ".saveFault").startswith("COULDN'T SAVE TO"), rig.probe(PREVIEW + ".saveFault")
        with open(os.path.join(seen, "old.png"), "rb") as f:
            assert f.read() == before, "the save that failed took the old file with it"
        assert os.listdir(seen) == ["old.png"], os.listdir(seen)
    finally:
        _put_away(rig, path)


def check_save_over_only_when_told(rig):
    """A shot with marks is not saved over a file that is there unless
    `replace` is said, and with it said it is."""
    path = os.path.join(rig.work_dir, "rig-darkroom-told.png")
    _png(path, SIZE, GROUND)
    try:
        there = os.path.join(_marked(rig, path), "there.png")
        with open(there, "w") as f:
            f.write("somebody's")
        rig.probe("%s.saveTo(%s, false)" % (PREVIEW, json.dumps(there)))
        with open(there, "rb") as f:
            assert f.read() == b"somebody's", "replaced without being told to"
        assert rig.probe(PREVIEW + ".saveFault").startswith("COULDN'T SAVE TO"), rig.probe(PREVIEW + ".saveFault")
        rig.probe("%s.saveTo(%s, true)" % (PREVIEW, json.dumps(there)))
        assert rig.probe(PREVIEW + ".saveFault") == "" and rig.probe(PREVIEW + ".savedPath") == there
        with open(there, "rb") as f:
            assert f.read(8) == b"\x89PNG\r\n\x1a\n"
    finally:
        _put_away(rig, path)


def check_save_over_the_shot_by_a_link(rig):
    """The shot being marked is not saved over through a linked folder
    either, nor through a link to it."""
    path = os.path.join(rig.work_dir, "rig-darkroom-linked.png")
    _png(path, SIZE, GROUND)
    with open(path, "rb") as f:
        before = f.read()
    try:
        folder = _marked(rig, path)
        for name, target, to in (("dir", rig.work_dir, "dir/" + os.path.basename(path)), ("one.png", path, "one.png")):
            link = os.path.join(folder, name)
            if not os.path.islink(link):
                os.symlink(target, link)
            rig.probe("%s.saveTo(%s, true)" % (PREVIEW, json.dumps(os.path.join(folder, to))))
            with open(path, "rb") as f:
                assert f.read() == before, "saved over the shot being marked, through " + to
            assert rig.probe(PREVIEW + ".saveFault").startswith("THAT IS THE SHOT"), rig.probe(PREVIEW + ".saveFault")
    finally:
        _put_away(rig, path)


# ---- the mark menu -----------------------------------------------------


# the mark menu's popup and its twin in the window's shape, as boxes in
# the window (the twin has no size while the menu is away)
MENU_SHAPE_JS = """(function (top) {
    const twin = root.find(top, 'objectName', 'menuHit');
    let i = root.find(top, 'text', 'Duplicate');
    while (i && String(i).indexOf('PopupItem') < 0)
        i = i.parent;
    const at = i ? i.mapToItem(null, 0, 0) : null;
    return {menu: i ? [at.x, at.y, i.width, i.height] : null, twin: twin ? [twin.x, twin.y, twin.width, twin.height] : null};
})(%s)""" % TOP


def _menu_row(rig, win, text):
    """Click the mark menu's row with this text (the menu must be open)."""
    spot = rig.wait_for(lambda: rig.spot("text", text, top=TOP), 5, what="the mark menu's %s row" % text)
    rig.click(round(win["rect"][0] + spot[0]), round(win["rect"][1] + spot[1]))


def check_mark_menu(rig):
    """A right click on a mark opens the mark menu on it (the select tool
    taken up, the mark picked up): DUPLICATE puts a copy beside it, COPY
    and then PASTE on a right click elsewhere puts one there, STRAIGHTEN
    makes a rough loop drawn with the pen an ellipse (offered only for a
    pen stroke a shape can be made of: not for a zigzag), DELETE takes
    the mark off; each one change for undo. While it is up the menu has
    its twin in the window's shape."""
    path = os.path.join(rig.work_dir, "rig-darkroom-menu.png")
    _png(path, SIZE, GROUND)
    mark = rig.mark()
    try:
        rig.ipc("screenshot", "open", path)
        _window(rig)
        rig.wait_probe("%s !== null && %s.showing" % (DESK, PREVIEW), True, 10)
        rig.settle(0.8)
        win = _window(rig)
        title = rig.wait_for(lambda: rig.spot("text", "EXPOSURE", top=TOP), 10, what="the preview's title")
        rig.click(round(win["rect"][0] + title[0]), round(win["rect"][1] + title[1]))
        rig.key_until("e", lambda: rig.probe(PREVIEW + ".editing") is True and rig.probe(DESK + ".tool") != "", what="the desk out")
        rig.settle(0.8)
        desk = Desk(rig)
        rig.probe("%s.setInk(%s.palette[0])" % (PREVIEW, PREVIEW))
        rig.probe(PREVIEW + ".weight = 2")
        red = _palette(rig)[0]
        rig.key("r")
        rig.wait_probe(DESK + ".tool", "rect")
        box = ((60, 60), (160, 140))
        rig.drag(desk.at(box[0]), desk.at(box[1]))
        _wait_colour(desk, box, red, 200, "a red rectangle")

        # a right click on it, the rect tool in hand: the menu, the mark
        # picked up with the select tool
        rig.click(*desk.at((60, 100)), button="right")
        rig.wait_probe(DESK + ".selected", True)
        assert rig.probe(DESK + ".tool") == "select"
        # the menu is part of the window's shape while it is up (it opens
        # at the pointer and can run past the plate and the trays, where
        # the window takes no click and, shaped, is not drawn)
        rig.wait_for(lambda: rig.spot("text", "Duplicate", top=TOP), 5, what="the mark menu")
        shape = rig.wait_for(lambda: (lambda g: g if g["twin"] and g["twin"][2] > 0 else None)(rig.probe(MENU_SHAPE_JS)), 5, what="the mark menu's twin in the window's shape")
        m, t = shape["menu"], shape["twin"]
        assert t[0] <= m[0] and t[1] <= m[1] and t[0] + t[2] >= m[0] + m[2] and t[1] + t[3] >= m[1] + m[3] and t[2] <= m[2] + 4 and t[3] <= m[3] + 4, "the shape's twin of the mark menu is not where the menu is: %r" % (shape,)
        revision = rig.probe(DESK + ".revision")
        _menu_row(rig, win, "Duplicate")
        right = ((170, 90), (182, 150))
        rig.wait_for(lambda: desk.count(right, red, pad=0) >= 60, 5, what="a copy of the rectangle beside it")
        assert rig.probe(DESK + ".revision") == revision + 1
        rig.wait_for(lambda: rig.probe(MENU_SHAPE_JS)["twin"][2] == 0, 5, what="the menu's twin to go with the menu")

        # COPY, then PASTE where a right click on nothing was
        rig.click(*desk.at((76, 116)), button="right")
        _menu_row(rig, win, "Copy")
        rig.settle(0.3)
        rig.click(*desk.at((450, 300)), button="right")
        rig.wait_probe(DESK + ".selected", False)
        _menu_row(rig, win, "Paste")
        pasted = ((400, 260), (500, 340))
        _wait_colour(desk, pasted, red, 200, "the rectangle pasted round the right click")
        assert rig.probe(DESK + ".selected") is True

        # DELETE: the pasted one off
        revision = rig.probe(DESK + ".revision")
        rig.click(*desk.at((400, 300)), button="right")
        _menu_row(rig, win, "Delete")
        _wait_gone(desk, pasted, red, "the pasted rectangle deleted")
        assert rig.probe(DESK + ".revision") == revision + 1

        # a rough loop with the pen (drawn by the desk's own press, drag
        # and release, so it is the same each time): STRAIGHTEN makes it an
        # ellipse, and the menu offers it no more
        import math
        pts = [(300 + (60 + (5 if i % 3 == 0 else -4)) * math.cos(i * 2 * math.pi / 48), 130 + (40 + (4 if i % 4 == 0 else -3)) * math.sin(i * 2 * math.pi / 48)) for i in range(49)]
        rig.key("p")
        rig.wait_probe(DESK + ".tool", "pen")
        script = "(function (d) { d.press(%f, %f); %s d.release(%f, %f); return true; })(%s)" % (
            pts[0][0], pts[0][1], " ".join("d.drag(%f, %f);" % p for p in pts[1:]), pts[-1][0], pts[-1][1], DESK)
        rig.probe(script)
        rig.settle(0.3)
        before = rig.image((round(desk.x + 230), round(desk.y + 80), 140, 100))
        rig.click(*desk.at((360, 130)), button="right")
        rig.wait_probe(DESK + ".selected", True)
        assert rig.probe(DESK + ".canStraighten()") is True
        revision = rig.probe(DESK + ".revision")
        _menu_row(rig, win, "Straighten")
        rig.wait_probe(DESK + ".revision", revision + 1)
        assert rig.probe(DESK + ".canStraighten()") is False, "the loop is still a pen stroke"
        rig.settle(0.3)
        after = rig.image((round(desk.x + 230), round(desk.y + 80), 140, 100))
        assert before.diff(after) > 0, "straightened, the loop looks the same"

        # a zigzag, which is no shape: STRAIGHTEN is not offered for it
        zig = [(100 + 5 * i, 270 + 15 * (i % 8 if i % 8 <= 4 else 8 - i % 8)) for i in range(33)]
        rig.key("p")
        rig.wait_probe(DESK + ".tool", "pen")
        rig.probe("(function (d) { d.press(%f, %f); %s d.release(%f, %f); return true; })(%s)" % (
            zig[0][0], zig[0][1], " ".join("d.drag(%f, %f);" % p for p in zig[1:]), zig[-1][0], zig[-1][1], DESK))
        revision = rig.probe(DESK + ".revision")
        rig.click(*desk.at(zig[4]), button="right")
        rig.wait_probe(DESK + ".selected", True)
        rig.wait_for(lambda: rig.spot("text", "Straighten", top=TOP), 5, what="the mark menu on the zigzag")
        offered = rig.probe("[%s.canStraighten(), root.find(%s, 'text', 'Straighten').enabled]" % (DESK, TOP))
        assert offered == [False, False], "STRAIGHTEN is offered for a zigzag it can make nothing of (canStraighten, the row): %r" % (offered,)
        rig.key("Escape")
        rig.wait_probe(MENU_UP_JS, False)
        assert rig.probe(DESK + ".revision") == revision
    finally:
        rig.probe(PREVIEW + ".weight = 1")
        rig.ipc("screenshot", "close")
        if os.path.exists(path):
            os.remove(path)
    rig.wait_for(lambda: not [w for w in rig.windows() if w["title"] == TITLE], 15, what="the preview to go")
    time.sleep(0.3)
    errors = rig.log_errors(since=mark)
    assert not errors, "\n".join(errors[:12])


# ---- the outline Hyprland is sent (windows.shapes.darkroomBorder) ------

WIN = PREVIEW + ".window"
# the boxes of the window's input region: the plate's and the trays'
BOXES_JS = WIN + ".outlineParts.boxes.map(h => [h.x, h.y, h.width, h.height])"
PLATE_JS = "(function () { const p = %s.outlineParts.plate; return [p.x, p.y, p.width, p.height]; })()" % WIN


def _points(spec):
    assert spec.startswith("poly:") and "|" not in spec, spec
    return [tuple(float(v) for v in p.split()) for p in spec[len("poly:"):].split(",")]


def check_outline(rig):
    """The darkroom's outline for the plugin is one polygon on the plates'
    own edges: the plate alone with its two cut corners while the desk is
    in; with it out, the trays too, out to the far edges of their boxes
    and never past the window's input region."""
    path = os.path.join(rig.work_dir, "rig-darkroom-outline.png")
    _png(path, SIZE, GROUND)
    mark = rig.mark()
    try:
        rig.ipc("screenshot", "open", path)
        _window(rig)
        rig.wait_probe("%s !== null && %s.showing && %s !== null" % (DESK, PREVIEW, WIN), True, 10)
        rig.settle(0.8)
        x, y, w, h = rig.probe(PLATE_JS)
        cut = rig.probe(WIN + ".outlineParts.face.tl")
        assert cut > 0, cut
        # the desk in: the plate, its top left and bottom right corners cut
        pts = _points(rig.probe(WIN + ".outlineSpec()"))
        want = [(x, y + cut), (x + cut, y), (x + w, y), (x + w, y + h - cut), (x + w - cut, y + h), (x, y + h)]
        assert len(pts) == 6 and all(abs(a - b) < 0.02 for p, q in zip(pts, want) for a, b in zip(p, q)), (pts, want)
        # the desk out: the trays' edges, gussets, cuts and notches
        win = _window(rig)
        title = rig.wait_for(lambda: rig.spot("text", "EXPOSURE", top=TOP), 10, what="the preview's title")
        rig.click(round(win["rect"][0] + title[0]), round(win["rect"][1] + title[1]))
        rig.key_until("e", lambda: rig.probe(PREVIEW + ".editing") is True and rig.probe(DESK + ".tool") != "", what="the desk out")
        rig.wait_probe(WIN + ".trayOut", 1, 5)
        pts = _points(rig.probe(WIN + ".outlineSpec()"))
        boxes = rig.probe(BOXES_JS)
        tool, ink = boxes[1], boxes[2]
        assert len(pts) > 20, pts
        # (the boxes stand a pixel round each plate)
        assert abs(min(p[0] for p in pts) - (tool[0] + 1)) < 0.02, (pts, tool)
        assert abs(max(p[0] for p in pts) - (ink[0] + ink[2] - 1)) < 0.02, (pts, ink)
        inside = lambda p: any(b[0] <= p[0] <= b[0] + b[2] and b[1] <= p[1] <= b[1] + b[3] for b in boxes)
        assert all(inside(p) for p in pts), [p for p in pts if not inside(p)]
        # each tray meets the plate's side along a gusset, not its box's corner
        left = [p for p in pts if p[0] == x]
        assert len(left) == 4, left
        assert not any(p[1] in (tool[1] + 1, tool[1] + tool[3] - 1) for p in left), (left, tool)
        # off (the rig has no plugin): nothing sent
        assert rig.probe(WIN + ".outlined") is False
        assert rig.probe(WIN + ".outlineSent") == ""
    finally:
        rig.ipc("screenshot", "close")
        if os.path.exists(path):
            os.remove(path)
    rig.wait_for(lambda: not [w for w in rig.windows() if w["title"] == TITLE], 15, what="the preview to go")
    time.sleep(0.3)
    errors = rig.log_errors(since=mark)
    assert not errors, "\n".join(errors[:12])


# ---- the whole screen --------------------------------------------------

# floats when it is a window, so that it takes the size it asks for
FULL = {"group": "darkroom-full", "config": {"screenshot": {"fullscreen": True}},
        "sway_config": ['for_window [title="^Exposure$"] floating enable, border none']}
CHIP = "root.find(%s, 'objectName', 'fullChip')" % TOP


@on_rig(**FULL)
def check_opens_fullscreen(rig):
    """Opened as it comes (screenshot.fullscreen on by default) the preview
    is the whole screen: one solid rectangle, no part of it clear to see or
    to click through, the shot as large as fits between the trays. F11 and
    the header's key make it a window of the size it asks for, shaped as
    its plates again, and back; the desk comes out inside the screen; the
    file picker and the shift log get a window to stand in front of, the
    picker's gone, the screen again. With the setting off it opens as a
    window."""
    assert rig.probe("Config.defaultOf('screenshot.fullscreen')") is True
    path = os.path.join(rig.work_dir, "rig-darkroom-full.png")
    # a shot of the whole screen, corner to corner
    screen = rig.probe("[Quickshell.screens[0].width, Quickshell.screens[0].height]")
    _png(path, tuple(screen), (200, 60, 200))
    mark = rig.mark()
    fills = lambda: _window(rig)["rect"] == (0, 0, screen[0], screen[1])
    clear = "[%s.shaped, %s.mask !== null, String(%s.color).length > 7]" % (WIN, WIN, WIN)
    inside = lambda b: b[0] >= -0.5 and b[1] >= -0.5 and b[0] + b[2] <= screen[0] + 0.5 and b[1] + b[3] <= screen[1] + 0.5
    keep = lambda name: rig.shot(name) if os.environ.get("RIG_KEEP_SHOTS") == "1" else None
    try:
        rig.ipc("screenshot", "open", path)
        rig.wait_probe("%s !== null && %s.showing" % (DESK, PREVIEW), True, 10)
        rig.wait_for(fills, 10, what="the preview to fill the screen: %s" % (_window(rig),))
        rig.wait_probe(PREVIEW + ".full", True, 5)
        rig.settle(0.8)
        # solid, and no hole in it
        assert rig.probe(clear) == [False, False, False], rig.probe(clear)
        # its corners are its own ground, not the desktop or a cut corner
        ground = _hex(rig.probe("String(Qt.rgba(Colours.crust.r, Colours.crust.g, Colours.crust.b, 1))"))
        for x, y in ((0, 0), (screen[0] - 6, 0), (0, screen[1] - 6), (screen[0] - 6, screen[1] - 6)):
            n = rig.image((x, y, 6, 6)).count(ground, 6)
            assert n >= 34, "the corner at %d, %d is not the window's: %d of 36" % (x, y, n)
        got = rig.probe(FIT_JS)
        shot = got["shot"]
        assert inside(got["plate"]) and inside(shot) and all(inside(k) for k in got["keys"]), got
        assert shot[2] > 0.7 * screen[0], "the shot is small on the whole screen: %s" % shot
        keep("darkroom-full")
        # the desk out: the trays inside the screen, the shot the same size
        rig.click(screen[0] // 2, 30)
        rig.key_until("e", lambda: rig.probe(PREVIEW + ".editing") is True, what="the desk out")
        rig.wait_probe(WIN + ".trayOut", 1, 5)
        rig.settle(0.4)
        got = rig.probe(FIT_JS)
        trays = rig.probe(TRAYS_JS)
        assert got["shot"][2:] == shot[2:], "the shot is scaled again for the trays: %s, was %s" % (got["shot"], shot)
        assert inside(trays["tray"]) and inside(trays["fill"]) and inside(got["plate"]), (trays, got)
        assert trays["tray"][0] + trays["tray"][2] <= got["shot"][0] and trays["fill"][0] >= got["shot"][0] + got["shot"][2], (trays, got)
        keep("darkroom-full-desk")
        rig.key_until("e", lambda: rig.probe(PREVIEW + ".editing") is False, what="the desk in")

        # F11: a window, shaped; the header's key: the screen again
        rig.key("F11")
        rig.wait_probe(PREVIEW + ".full", False, 5)
        rig.wait_for(lambda: _window(rig)["rect"][2] < screen[0], 5, what="the preview as a window")
        rig.settle(0.6)
        assert rig.probe(clear) == [True, True, True], rig.probe(clear)
        asked = rig.probe("[%s.implicitWidth, %s.implicitHeight]" % (WIN, WIN))
        assert list(_window(rig)["rect"][2:]) == asked, (_window(rig), asked)
        keep("darkroom-window")
        x, y = _window(rig)["rect"][:2]
        at = rig.probe("root.spot(%s)" % CHIP)
        rig.click(round(x + at[0]), round(y + at[1]))
        rig.wait_for(fills, 5, what="the screen again by the header's key")
        rig.settle(0.5)

        # SAVE AS: a window while the picker is out, then the screen again
        rig.click(screen[0] // 2, 30)
        rig.key_until("shift+s", lambda: rig.probe(PREVIEW + ".asking") is True, what="SAVE AS")
        picker.up(rig)
        rig.wait_probe(PREVIEW + ".full", False, 5)
        rig.probe("(FilePicker.cancel(%s.asked), true)" % PREVIEW)
        picker.gone(rig)
        rig.wait_for(fills, 5, what="the screen again, the picker gone")
        rig.settle(0.5)

        # WORK ORDER: a window, the log up with the shot in hand
        rig.probe("(%s.toOrder(), true)" % PREVIEW)
        rig.wait_probe("[%s.full, ShiftLog.offered !== '']" % PREVIEW, [False, True], 5)
        rig.wait_probe("ShiftLog.windowOpen", True, 5)
        rig.probe("(ShiftLog.dropOffered(), true)")
        rig.ipc("shiftlog", "close")
        rig.ipc("screenshot", "close")
        rig.wait_for(lambda: not [w for w in rig.windows() if w["title"] == TITLE], 15, what="the preview to go")

        # off: a window from the start
        rig.write_config({"screenshot": {"fullscreen": False}})
        rig.wait_probe("Config.screenshot.fullscreen", False)
        rig.ipc("screenshot", "open", path)
        rig.wait_probe("%s !== null && %s.showing" % (DESK, PREVIEW), True, 10)
        rig.settle(0.8)
        assert rig.probe(PREVIEW + ".full") is False and _window(rig)["rect"][2] < screen[0], _window(rig)
    finally:
        rig.ipc("shiftlog", "close")
        rig.ipc("screenshot", "close")
        rig.write_config({"screenshot": {"fullscreen": True}})
        if os.path.exists(path):
            os.remove(path)
    rig.wait_for(lambda: not [w for w in rig.windows() if w["title"] == TITLE], 15, what="the preview to go")
    time.sleep(0.3)
    errors = rig.log_errors(since=mark)
    assert not errors, "\n".join(errors[:12])


@on_rig(**FULL)
def check_shutter_covers_the_fullscreen_preview(rig):
    """The shutter's crosshair over a preview that fills the screen: it is
    on the layer above fullscreen windows, so a click on a key of the
    preview is the shutter's while it is up, and the preview's again after,
    left as it was. (The picture it draws can't be had here: the rig has no
    render device for the frozen copy.)"""
    path = os.path.join(rig.work_dir, "rig-darkroom-under.png")
    _png(path, SIZE, GROUND)
    try:
        rig.ipc("screenshot", "open", path)
        rig.wait_probe(PREVIEW + ".full", True, 10)
        rig.settle(0.6)
        at = rig.probe("root.spot(%s)" % CHIP)
        rig.ipc("screenshot", "freeze")
        rig.wait_probe("root.shutter.armed", True, 5)
        rig.settle(0.8)
        rig.click(*at)
        rig.settle(0.6)
        assert rig.probe("[%s.showing, %s.full]" % (PREVIEW, PREVIEW)) == [True, True], "the click went to the preview, through the shutter"
        rig.probe("(root.shutter.disarm(), true)")
        rig.settle(0.6)
        rig.move(at[0] - 300, at[1] + 200)
        rig.click(*at)
        rig.wait_probe(PREVIEW + ".full", False, 5)
    finally:
        rig.ipc("screenshot", "close")
        if os.path.exists(path):
            os.remove(path)
