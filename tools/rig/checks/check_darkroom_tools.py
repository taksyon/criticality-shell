# tools/rig/checks/check_darkroom_tools.py
"""The darkroom's tools (modules/shutter/Preview.qml and its Retouch item in
the plugin), those with no file of their own: what Delete takes off,
the signs on the line keys, the zoom, the pixel eraser, the picker's
lens, and a colour typed under the wheel."""

import colorsys
import json
import os
import struct
import sys
import zlib

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from rig import on_rig  # noqa: E402

import check_darkroom as dark  # noqa: E402
import check_darkroom_textbox as box  # noqa: E402

RIG = {"group": "darkroom_tools"}

DESK, PREVIEW, TOP = dark.DESK, dark.PREVIEW, dark.TOP


def check_delete_takes_off_what_is_picked_up(rig):
    """Delete with a mark picked up takes it off, whichever mark it is and
    whatever was pressed last (a swatch, a weight, the mark menu closed),
    and Ctrl+Z puts it back, picked up as it was."""
    mark = rig.mark()
    path, desk = box._open(rig)
    try:
        red, _, _, _, _, blue = dark._palette(rig)[:6]
        drag = lambda key, tool, a, b: (box._take(rig, key, tool), rig.drag(desk.at(a), desk.at(b)))  # noqa: E731
        drag("r", "rect", (60, 60), (160, 140))
        drag("l", "line", (220, 60), (360, 60))
        drag("h", "highlight", (420, 60), (540, 140))
        box._take(rig, "n", "marker")
        rig.click(*desk.at((80, 220)))
        box._draw(rig, desk, "pump rods", ((160, 200), (330, 240)))
        box._take(rig, "t", "text")
        rig.click(*desk.at((400, 220)))
        rig.wait_probe(DESK + ".typing", True)
        rig.type("SCRAM")
        box._done(rig)
        box._take(rig, "v", "select")
        whole = lambda: rig.image((round(desk.x) + 14, round(desk.y) + 14, 570, 370))  # noqa: E731
        marks = lambda p: max(abs(p[i] - dark.GROUND[i]) for i in range(3)) > 8  # noqa: E731
        spots = ((60, 100), (300, 60), (480, 100), (80, 220), (200, 215), (410, 220))
        for i, at in enumerate(spots):
            before = ("swatch", "menu", "weight")[i] if i < 3 else "nothing"
            rig.click(*desk.at((300, 330)))
            rig.wait_probe(DESK + ".selected", False)
            rig.settle(0.3)
            rig.click(*desk.at(at), button="right" if before == "menu" else "left")
            rig.wait_probe(DESK + ".selected", True)
            if before == "menu":
                rig.wait_probe(dark.MENU_UP_JS, True)
                rig.key_until("Escape", lambda: rig.probe(dark.MENU_UP_JS) is False, what="the menu away")
            elif before != "nothing":
                desk.press("swatch0" if before == "swatch" else "weight1")
            rig.settle(0.3)
            full = whole().count_if(marks)
            what = "the mark at %r (%s first)" % (at, before)
            dark._step(rig, "Delete", lambda: rig.probe(DESK + ".selected") is False and whole().count_if(marks) < full - 60, "Delete to take off " + what)
            for _ in range(2 if i == 0 else 1):
                dark._step(rig, "ctrl+z", lambda: abs(whole().count_if(marks) - full) <= 4, "Ctrl+Z to put back " + what)
                assert rig.probe(DESK + ".selected") is True, "put back, it is not picked up: " + what
                if i == 0:
                    dark._step(rig, "ctrl+y", lambda: rig.probe(DESK + ".selected") is False and whole().count_if(marks) < full - 60, "Ctrl+Y to take it off again")
            if i == 0:
                dark._step(rig, "ctrl+z", lambda: abs(whole().count_if(marks) - full) <= 4, "Ctrl+Z to put it back at the end")
    finally:
        box._end(rig, mark, path)


SIGN_JS = """(function (m) {
    if (!m)
        return null;
    const k = m.parent, r = m.mapToItem(k, 0, 0, m.width, m.height), g = m.mapToItem(null, 0, 0, m.width, m.height);
    return {box: [r.x, r.y, r.x + r.width, r.y + r.height], cap: [k.width, k.height], at: [g.x, g.y, g.width, g.height]};
})(root.find(%s, 'objectName', '%s'))"""


@on_rig(config={"appearance": {"fontScale": 1.1}})
def check_the_dashed_and_dotted_keys_tell_apart(rig):
    """The dashed line's key has one level line of three dashes, the
    dotted line's one of more, smaller dots, as seen on the screen (runs
    of lit pixels along the sign's middle), each inside its cap."""
    mark = rig.mark()
    path, _ = box._open(rig)
    try:
        win = dark._window(rig)
        runs = {}
        for name in ("dashedMark", "dottedMark"):
            sign = rig.wait_for(lambda: rig.probe(SIGN_JS % (TOP, name)), 5, what="the sign %s" % name)
            b, cap = sign["box"], sign["cap"]
            assert b[0] >= 4 and b[1] >= 4 and b[2] <= cap[0] - 4 and b[3] <= cap[1] - 4, (name, sign)
            x, y, w, h = sign["at"]
            assert w > h * 5, "%s is not a level line: %r" % (name, sign)
            strip = rig.image((round(win["rect"][0] + x) - 2, round(win["rect"][1] + y), round(w) + 4, max(1, round(h))))
            lit = [max(max(strip.pixel(i, j)) for j in range(strip.height)) > 110 for i in range(strip.width)]
            runs[name] = [len(r) for r in "".join("#" if i else " " for i in lit).split()]
        rig.shot("line-keys")
        dash, dot = runs["dashedMark"], runs["dottedMark"]
        assert len(dash) == 3 and min(dash) >= 3, runs
        assert len(dot) >= 5 and max(dot) < min(dash), runs
    finally:
        box._end(rig, mark, path)


def _big(rig, name):
    """A shot larger than the screen has room for, with the desk out: its
    path, the window, the view and the desk's corner on the screen."""
    path = os.path.join(rig.work_dir, name)
    dark._png(path, dark.BIG, dark.GROUND)
    rig.ipc("screenshot", "open", path)
    dark._window(rig)
    rig.wait_probe("%s !== null && %s.showing" % (DESK, PREVIEW), True, 10)
    rig.settle(0.8)
    win = dark._window(rig)
    title = rig.wait_for(lambda: rig.spot("text", "EXPOSURE", top=TOP), 10, what="the preview's title")
    rig.click(round(win["rect"][0] + title[0]), round(win["rect"][1] + title[1]))
    rig.key_until("e", lambda: rig.probe(PREVIEW + ".editing") is True and rig.probe(DESK + ".tool") != "", what="the desk out")
    rig.settle(0.8)
    return path, win, rig.probe(dark.VIEW_JS), dark._desk_box(rig, win)


def check_the_zoom_tool(rig):
    """One zoom key, a tool: with it in hand (the key, or Z) a click on the
    shot zooms in and leaves the point clicked where it is, a right click
    zooms out and brings up no mark menu, and a drag moves the shot as far
    as the hand and is no click. None of them leaves a mark."""
    mark = rig.mark()
    path, win, v, (ox, oy) = _big(rig, "rig-darkroom-zoomtool.png")
    try:
        assert not rig.spot("objectName", "zoomIn", top=TOP) and not rig.spot("objectName", "zoomOut", top=TOP), "the two zoom keys are still there"
        dark._press(rig, win, "zoomTool")
        rig.wait_probe(DESK + ".tool", "zoom")
        at = (round(v["width"] * 0.3), round(v["height"] * 0.4))
        spot = (round(ox) + at[0], round(oy) + at[1])
        under = lambda z: (z["x"] + at[0] * z["w"] / z["width"], z["y"] + at[1] * z["h"] / z["height"])  # noqa: E731
        want = under(v)
        for zoom in (1.5, 2.25):
            rig.click(*spot)
            rig.wait_for(lambda: abs(rig.probe(DESK + ".zoom") - zoom) < 0.01, 5, what="a click to zoom in to %s" % zoom)
            got = under(rig.probe(dark.VIEW_JS))
            assert abs(got[0] - want[0]) < 4 and abs(got[1] - want[1]) < 4, "the point clicked moved: %r, not %r" % (got, want)
            rig.settle(0.5)
        z = rig.probe(dark.VIEW_JS)
        k = z["w"] / z["width"]
        rig.drag(spot, (spot[0] - 90, spot[1] - 50))
        moved = rig.wait_for(lambda: (lambda n: n if abs(n["x"] - z["x"] - 90 * k) < 3 and abs(n["y"] - z["y"] - 50 * k) < 3 else None)(rig.probe(dark.VIEW_JS)), 5, what="a drag to move the shot with the hand")
        assert abs(moved["zoom"] - 2.25) < 0.01, "the drag zoomed as well: %r" % (moved,)
        for zoom in (1.5, 1, 1):
            rig.click(*spot, button="right")
            rig.wait_for(lambda: abs(rig.probe(DESK + ".zoom") - zoom) < 0.01, 5, what="a right click to zoom out to %s" % zoom)
            rig.settle(0.3)
        assert rig.probe(dark.MENU_UP_JS) is False, "the right click brought up the mark menu"
        got = rig.probe("[%s.revision, %s.edited, %s.canUndo, %s.tool]" % (DESK, DESK, DESK, PREVIEW))
        assert got == [0, False, False, "zoom"], "the zoom tool left a mark, or was put down: %r" % (got,)
        # by its key, from another tool
        box._take(rig, "p", "pen")
        box._take(rig, "z", "zoom")
        rig.shot("zoom-tool")
    finally:
        box._end(rig, mark, path)


def _striped(path, size):
    """A picture no two columns or rows of which are alike side by side:
    what is under a mark can be told from anything else."""
    w, h = size

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)

    rows = b"".join(b"\0" + bytes(v for x in range(w) for v in (20 + x * 7 % 60, 20 + y * 11 % 60, 40 + (x // 3 + y // 5) % 2 * 60)) for y in range(h))
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b""))


RING_JS = """(function (r) {
    if (!r)
        return null;
    const p = r.mapToItem(%s, r.width / 2, r.height / 2);
    return [p.x, p.y, r.width];
})(root.find(%s, 'objectName', 'rubRing'))""" % (DESK, TOP)


def check_the_pixel_eraser(rig):
    """A stroke of the pixel eraser takes out of a line, a blur and a text
    what it passes over and nothing else: the shot is there as it was, the
    rest of the mark still drawn, and Ctrl+Z brings it back a stroke at a
    time. Where nothing is drawn (the bare shot, inside an outline) it is
    no change. The hole goes with the mark when that is moved (a text typed
    on again is whole), a mark rubbed out whole is gone, and the ring round the pointer is as wide as
    the stroke and keeps to the pointer while it is dragged."""
    mark = rig.mark()
    path = os.path.join(rig.work_dir, "rig-darkroom-rub.png")
    _striped(path, dark.SIZE)
    _, desk = box._open(rig, os.path.basename(path), make=False)
    try:
        red = dark._palette(rig)[0]
        part = lambda x, y, w, h: rig.image((round(desk.x) + x, round(desk.y) + y, w, h))  # noqa: E731
        bare = part(14, 14, 570, 370)
        same = lambda x, y, w, h: part(x, y, w, h).diff(bare.crop(x - 14, y - 14, w, h), 2)  # noqa: E731
        away = lambda: (rig.move(*desk.at((300, 440))), rig.settle(0.2))  # noqa: E731

        def rub(a, b):
            rig.drag(desk.at(a), desk.at(b))
            away()

        # a heavy line, a blur, a rectangle's outline, a text
        rig.probe(PREVIEW + ".weight = 3")
        box._take(rig, "l", "line")
        rig.drag(desk.at((60, 60)), desk.at((360, 60)))
        box._take(rig, "b", "blur")
        rig.drag(desk.at((420, 40)), desk.at((560, 140)))
        rig.probe(PREVIEW + ".weight = 2")
        box._take(rig, "r", "rect")
        rig.drag(desk.at((60, 120)), desk.at((200, 220)))
        away()
        drawn = part(14, 14, 570, 370)
        revision = rig.probe(DESK + ".revision")

        box._take(rig, "shift+p", "pixeleraser")
        # nothing drawn there: no change to undo
        rub((300, 180), (380, 240))
        rub((100, 150), (160, 190))
        assert rig.probe(DESK + ".revision") == revision, "rubbing where nothing is drawn made a change"
        assert part(14, 14, 570, 370).diff(drawn, 2) == 0, "rubbing where nothing is drawn changed the picture"

        # through the line: the shot is back there, the line either side
        rub((200, 30), (200, 90))
        rig.wait_for(lambda: same(194, 40, 12, 40) == 0, 5, what="the shot as it was where the line was rubbed out")
        assert rig.probe(DESK + ".revision") == revision + 1, rig.probe(DESK + ".revision")
        assert part(80, 57, 100, 6).count(red, 28) == 600 and part(220, 57, 100, 6).count(red, 28) == 600, "more of the line went than was rubbed"
        # a part of the blur, and of the outline in the same stroke
        rub((480, 90), (520, 90))
        rig.wait_for(lambda: same(480, 84, 40, 12) == 0, 5, what="the shot under the blur, unblurred")
        assert same(430, 110, 100, 20) > 1000, "the rest of the blur went"
        # two strokes, two undos
        rig.shot("pixel-eraser")
        dark._step(rig, "ctrl+z", lambda: same(480, 84, 40, 12) > 300, "one Ctrl+Z to blur it again")
        assert same(194, 40, 12, 40) == 0, "one undo took both strokes back"
        dark._step(rig, "ctrl+z", lambda: part(14, 14, 570, 370).diff(drawn, 2) == 0, "a second Ctrl+Z to the whole line")
        dark._step(rig, "ctrl+y", lambda: same(194, 40, 12, 40) == 0, "Ctrl+Y to rub it out again")

        # the line moved: its hole with it; and what is under a hole is
        # reached through it
        box._take(rig, "v", "select")
        rig.click(*desk.at((200, 60)))
        rig.settle(0.3)
        assert rig.probe(DESK + ".selected") is False, "the line was picked up by its hole"
        rig.settle(0.4)
        rig.drag(desk.at((100, 60)), desk.at((130, 90)))
        rig.wait_for(lambda: part(110, 87, 100, 6).count(red, 28) == 600, 5, what="the line moved")
        rig.click(*desk.at((300, 300)))
        away()
        assert same(224, 80, 12, 20) == 0 and same(194, 50, 12, 20) == 0, "the hole did not go with the line"

        # a number rubbed out whole is gone; undone, it is there again
        box._take(rig, "n", "marker")
        rig.click(*desk.at((300, 200)))
        number = lambda: rig.probe("(function (d) { const on = d.pickUp(300, 200); return on; })(%s)" % DESK)  # noqa: E731
        rig.wait_for(number, 5, what="the number")
        # (the tool first: a weight goes to a mark picked up)
        box._take(rig, "shift+p", "pixeleraser")
        rig.probe(PREVIEW + ".weight = 3")
        rub((280, 200), (320, 200))
        rig.wait_for(lambda: same(270, 170, 60, 60) == 0, 5, what="the number rubbed out")
        assert number() is False, "nothing of the number shows, and it is still there to pick up"
        dark._step(rig, "ctrl+z", number, "Ctrl+Z to bring the number back")

        # a text rubbed through, and typed on again: whole
        box._take(rig, "t", "text")
        rig.click(*desk.at((60, 320)))
        rig.wait_probe(DESK + ".typing", True)
        box._type(rig, "SCRAM", "SCRAM")
        box._done(rig)
        letters = lambda: part(50, 290, 200, 60).count(red, 28)  # noqa: E731
        away()
        full = letters()
        box._take(rig, "shift+p", "pixeleraser")
        rub((115, 290), (115, 350))
        rig.wait_for(lambda: 0 < letters() < full * 0.9, 5, what="a part of the text rubbed out (%d of %d)" % (letters(), full))
        box._take(rig, "t", "text")
        rig.click(*desk.at((68, 320)))
        rig.wait_probe(DESK + ".typing", True)
        box._type(rig, "S", "SCRAMS")
        box._done(rig)
        away()
        rig.wait_for(lambda: letters() > full * 1.02, 5, what="the text whole once it is typed on")
        box._take(rig, "shift+p", "pixeleraser")

        # the ring: the stroke's width, at the pointer, also in a drag
        rig.move(*desk.at((400, 300)))
        ring = rig.wait_for(lambda: rig.probe(RING_JS), 5, what="the ring")
        assert abs(ring[0] - 400) <= 1.5 and abs(ring[1] - 300) <= 1.5 and abs(ring[2] - 38) < 1, ring
        rig.pointer.press("left")
        rig.move(*desk.at((440, 320)))
        ring = rig.wait_for(lambda: (lambda r: r if r and abs(r[0] - 440) <= 1.5 else None)(rig.probe(RING_JS)), 5, what="the ring to follow a drag")
        assert abs(ring[1] - 320) <= 1.5, ring
        rig.shot("rub-ring")
        rig.pointer.release("left")
    finally:
        box._end(rig, mark, path)


LENS_JS = """(function (l) {
    if (!l || !l.visible)
        return null;
    const p = l.mapToItem(%s, l.width / 2, l.height / 2), g = l.mapToItem(null, l.width / 2, l.height / 2);
    return {at: [p.x, p.y], middle: [g.x, g.y], side: l.width, cell: l.cell, colour: String(l.colour), reading: root.find(l, 'objectName', 'pickReading').text};
})(root.find(%s, 'objectName', 'pickLens'))""" % (DESK, TOP)


def _under(n):
    """The striped picture's colour at a pixel."""
    x, y = n
    return (20 + x * 7 % 60, 20 + y * 11 % 60, 40 + (x // 3 + y // 5) % 2 * 60)


@on_rig(config={"appearance": {"fontScale": 1.1}})
def check_the_picker_has_a_lens(rig):
    """The colour picker taken up with the pointer on the shot has a lens
    round it: the shot's own pixels in squares, the one under the pointer
    in the middle, its colour in figures, which is the one a click takes.
    It keeps to the pointer, in a drag and at the shot's corner, and is
    gone with the pointer off the shot and once a colour is picked."""
    mark = rig.mark()
    path = os.path.join(rig.work_dir, "rig-darkroom-lens.png")
    _striped(path, dark.SIZE)
    _, desk = box._open(rig, os.path.basename(path), make=False)
    try:
        lens = lambda: rig.probe(LENS_JS)  # noqa: E731
        hexed = lambda c: "#%02x%02x%02x" % c  # noqa: E731

        def shows(p, what):
            """The lens about the pixel p of the shot: its colour, and
            the pixels round it as they are in the shot."""
            now = rig.wait_for(lambda: (lambda n: n if n and abs(n["at"][0] - p[0]) <= 1.5 and abs(n["at"][1] - p[1]) <= 1.5 else None)(lens()), 5, what="the lens at %s" % what)
            at = rig.probe("[%s.pointer.x, %s.pointer.y]" % (DESK, DESK))
            px = (int(at[0]), int(at[1]))
            assert now["colour"] == hexed(_under(px)) and now["reading"] == hexed(_under(px)).upper(), (what, px, now, hexed(_under(px)))
            cell = now["cell"]
            assert cell >= 6, now
            rig.settle(0.3)
            win = dark._window(rig)
            mid = (win["rect"][0] + now["middle"][0], win["rect"][1] + now["middle"][1])
            # (three pixels off the middle: clear of its box)
            for dx, dy in ((0, 0), (3, 0), (-3, 0), (0, -3), (3, 3), (-4, -3)):
                n = (px[0] + dx, px[1] + dy)
                want = _under(n) if 0 <= n[0] < dark.SIZE[0] and 0 <= n[1] < dark.SIZE[1] else (10, 10, 10)
                got = rig.pixel(int(mid[0] + dx * cell), int(mid[1] + dy * cell))
                assert max(abs(a - b) for a, b in zip(got, want)) <= 3, "%s: the pixel %r of the shot is %r in the lens, not %r" % (what, n, got, want)
            return px

        assert lens() is None, "a lens with the pen in hand"
        rig.move(*desk.at((300, 200)))
        box._take(rig, "i", "picker")
        shows((300, 200), "the pointer, not moved since the picker was taken up")
        rig.shot("pick-lens")
        rig.move(*desk.at((301, 200)))
        shows((301, 200), "the next pixel")
        rig.move(*desk.at((596, 2)))
        shows((596, 2), "the shot's corner")
        rig.shot("pick-lens-corner")
        # off the shot, and back
        rig.move(*desk.at((300, 440)))
        rig.wait_for(lambda: lens() is None, 5, what="the lens to go with the pointer")
        rig.move(*desk.at((100, 100)))
        shows((100, 100), "the pointer back")
        # a drag, and what is let go on is taken
        rig.pointer.press("left")
        rig.move(*desk.at((220, 150)))
        px = shows((220, 150), "the pointer in a drag")
        rig.pointer.release("left")
        rig.wait_probe(PREVIEW + ".tool", "pen")
        assert rig.probe("String(%s.ink)" % PREVIEW) == hexed(_under(px)), "the lens showed one colour and another was taken"
        rig.wait_for(lambda: lens() is None, 5, what="the lens to go with the picker")
    finally:
        box._end(rig, mark, path)


# ---- a colour typed ----------------------------------------------------

INK = "String(%s.ink)" % PREVIEW
FIELD = "root.find(%s, 'objectName', 'inkField')" % TOP
FIELD_STATE = "(f => [f.text, f.wrong])(%s)" % FIELD

# what is typed, and the colour it is ("" for what is none)
TYPED = [
    ("#1A2b3c", "#1a2b3c"),
    ("40c0ff", "#40c0ff"),
    ("#0f8", "#00ff88"),
    ("12, 200, 7", "#0cc807"),
    ("12 200 7", "#0cc807"),
    ("12,200,7", "#0cc807"),
    (" rgb(255, 71, 76) ", "#ff474c"),
    ("rgb (0 0 0)", "#000000"),
    ("", ""),
    ("#12345", ""),
    ("#1a2b3cff", ""),
    ("red", ""),
    ("255", ""),
    ("256, 0, 0", ""),
    ("1, 2, 3, 4", ""),
    ("1, 2", ""),
    ("rgb(1, 2, 3", ""),
    ("rgb(#0f8)", ""),
    ("#ggg", ""),
]


def _fill_in(rig, desk, words, want, enter=True):
    """A click into the field, which takes all of it, and the words typed
    over what was there, with Enter or without, until the field says
    `want`: its text, and whether that is marked as wrong. (A key can be
    lost on the way: then again. The rig's keyboard is gone from the window
    after each run of keys, which leaves the field as another window
    coming to the front does: what was typed is taken by then, Enter or
    not.)"""
    for attempt in range(3):
        if attempt == 0:
            desk.press("inkField")
        else:
            rig.probe(FIELD + ".selectAll()")
        rig.wait_probe("(f => f.focus && f.selectedText === f.text)(%s)" % FIELD, True, 5)
        rig.type(words, enter=enter)
        try:
            rig.wait_probe(FIELD_STATE, want, 3)
            return
        except Exception:
            if attempt == 2:
                raise


def _ink_typed(rig, desk):
    """The whole of check_a_colour_is_typed but the opening and the end."""
    red, _, _, green, _, blue = dark._palette(rig)[:6]
    hexed = lambda c: "#%02x%02x%02x" % c  # noqa: E731
    state = lambda: dark._state(rig)  # noqa: E731
    assert rig.probe(FIELD_STATE) == [hexed(red), False], rig.probe(FIELD_STATE)
    got = [[t, rig.probe("%s.readInk(%s)" % (PREVIEW, json.dumps(t)))] for t, _ in TYPED]
    assert got == [list(t) for t in TYPED], [(g, w) for g, w in zip(got, TYPED) if g != list(w)]

    # it follows what is in hand, as hex or as RGB
    desk.press("swatch5")
    rig.wait_probe(FIELD + ".text", hexed(blue), 5)
    desk.press("inkAsrgb")
    rig.wait_probe(FIELD + ".text", "%d,%d,%d" % blue, 5)
    rig.wait_for(lambda: (rig.read_state("inks.json") or {}).get("writtenAs") == "rgb", 5, what="RGB kept for the next time")

    # a rectangle picked up takes what is typed, as one change; the keys
    # are the desk's again after
    rig.probe("%s.setInk(%s.palette[0])" % (PREVIEW, PREVIEW))
    box._take(rig, "r", "rect")
    rig.drag(desk.at(dark.RECT[0]), desk.at(dark.RECT[1]))
    dark._wait_colour(desk, dark.RECT, red, 300, "a red rectangle")
    box._take(rig, "v", "select")
    rig.click(*desk.at((dark.RECT[0][0], 150)))
    rig.wait_probe(DESK + ".selected", True)
    before = state()
    typed = (18, 171, 52)
    _fill_in(rig, desk, "#12AB34", ["18,171,52", False])
    dark._wait_colour(desk, dark.RECT, typed, 300, "the rectangle in the colour typed")
    after = state()
    assert after["ink"] == "#12ab34" and after["selected"] and after["revision"] == before["revision"] + 1, (before, after)
    assert rig.probe(FIELD + ".focus") is False, "Enter left the keys in the field"
    wheel = rig.probe("(p => [p.hue, p.sat, p.val])(%s)" % PREVIEW)
    want = colorsys.rgb_to_hsv(*(v / 255 for v in typed))
    assert all(abs(a - b) < 0.01 for a, b in zip(wheel, want)), "the wheel is not turned to it: %r, not %r" % (wheel, want)
    dark._step(rig, "ctrl+z", lambda: desk.count(dark.RECT, red) >= 300, "one Ctrl+Z to the red")

    # letters that are the desk's keys, typed in the field, are only typed;
    # what is no colour is said to be none, and changes nothing
    before, tool = state(), rig.probe(PREVIEW + ".tool")
    _fill_in(rig, desk, "wrpfec12", ["wrpfec12", True])
    assert rig.probe(FIELD + ".focus") is True, "the field let go of what it could not read"
    after = state()
    assert after == before and rig.probe(PREVIEW + ".tool") == tool, (before, after)
    assert rig.probe("[%s.editing, %s.showing, %s.copied]" % (PREVIEW, PREVIEW, PREVIEW)) == [True, True, False], "Enter in the field did what it does on the desk"

    # Escape gives it up, and leaves the desk out; so does the next letter
    # go to the desk
    rig.key("Escape")
    rig.wait_probe(FIELD_STATE, ["%d,%d,%d" % dark._hex(before["ink"]), False], 5)
    assert rig.probe("[%s.editing, %s.showing]" % (PREVIEW, PREVIEW)) == [True, True], "Escape in the field put the desk away"
    box._take(rig, "p", "pen")

    # left without an Enter it is taken too; a press on the desk is the
    # desk's, and so are the keys after
    box._take(rig, "l", "line")
    revision = state()["revision"]
    _fill_in(rig, desk, "0 200 250", ["0,200,250", False], enter=False)
    assert rig.probe(FIELD + ".focus") is True
    rig.drag(desk.at(dark.LINE[0]), desk.at(dark.LINE[1]))
    dark._wait_colour(desk, dark.LINE, (0, 200, 250), 200, "a line in the colour typed")
    assert state()["ink"] == "#00c8fa" and state()["revision"] == revision + 1, state()
    assert rig.probe(FIELD + ".focus") is False, "a press on the desk left the keys in the field"
    # and left with no colour in it: as it was, until one is taken
    _fill_in(rig, desk, "zz", ["zz", True], enter=False)
    desk.press("weight1")
    rig.wait_probe(FIELD_STATE, ["zz", True], 5)
    assert state()["ink"] == "#00c8fa", state()
    rig.probe("%s.setInk('#00c8fa')" % PREVIEW)
    rig.wait_probe(FIELD_STATE, ["0,200,250", False], 5)

    # the field's own menu is part of the window's shape, or its rows
    # could not be pressed where it stands past the tray
    rig.click(*desk.key_at("inkField"), button="right")
    twin = rig.wait_for(lambda: rig.probe("(t => t.width > 100 ? [t.x, t.y, t.width, t.height] : null)(root.find(%s, 'objectName', 'fieldMenuHit'))" % TOP), 5, what="the menu in the window's shape")
    menu = rig.probe("(m => [m.x, m.y, m.width, m.height])(%s.menuBox)" % (PREVIEW + ".window"))
    assert twin[0] <= menu[0] and twin[1] <= menu[1] and twin[0] + twin[2] >= menu[0] + menu[2] and twin[1] + twin[3] >= menu[1] + menu[3], (twin, menu)
    rig.key("Escape")
    rig.wait_probe(PREVIEW + ".window.menuBox.width", 0, 5)
    rig.key_until("Escape", lambda: rig.probe(FIELD + ".focus") is False or rig.probe(PREVIEW + ".editing") is False, what="the field left")
    assert rig.probe(PREVIEW + ".editing") is True


def check_a_colour_is_typed(rig):
    """The field under the wheel shows the colour in hand, as hex or RGB,
    and takes either: Enter, or the field left, gives it to the mark picked
    up as one change and turns the wheel to it. What is no colour is said
    to be wrong and changes nothing; Escape gives it up with the desk still
    out; the desk's letters are only letters there, and its keys again
    after."""
    mark = rig.mark()
    path, desk = box._open(rig)
    try:
        _ink_typed(rig, desk)
    finally:
        rig.probe("%s.writeInkAs?.('hex')" % PREVIEW)
        box._end(rig, mark, path)


@on_rig(config={"windows": {"vimFields": True}})
def check_a_colour_is_typed_with_vims_keys(rig):
    """With windows.vimFields on, the first Escape is Vim's and the second
    gives the field up, the desk still out; come back to, the field types
    at once, not in normal mode."""
    mark = rig.mark()
    path, desk = box._open(rig)
    try:
        desk.press("inkField")
        rig.wait_probe(FIELD + ".focus", True, 5)
        rig.key_until("Escape", lambda: rig.probe(FIELD + ".vim.mode") == "normal", what="Vim's normal mode")
        rig.key_until("Escape", lambda: rig.probe(FIELD + ".focus") is False, what="the field given up")
        assert rig.probe(PREVIEW + ".editing") is True, "the desk went with the field"
        _fill_in(rig, desk, "#0f8", ["#00ff88", False])
        assert rig.probe(INK) == "#00ff88"
    finally:
        box._end(rig, mark, path)


@on_rig(config={"appearance": {"fontScale": 1.35}}, size=(1440, 900))
def check_the_typed_colour_fits_large_text(rig):
    """At text size 1.35 on a small screen the whole of the inks' tray is
    in the window, and the widest colour fits the field."""
    mark = rig.mark()
    path = os.path.join(rig.work_dir, "rig-darkroom-ink.png")
    dark._png(path, dark.SIZE, dark.GROUND)
    try:
        rig.ipc("screenshot", "open", path)
        dark._window(rig)
        rig.wait_probe("%s !== null && %s.showing" % (DESK, PREVIEW), True, 10)
        rig.probe("[%s.setEditing(true), %s.writeInkAs('rgb'), %s.setInk('#ffffff')]" % (PREVIEW, PREVIEW, PREVIEW))
        rig.wait_probe(PREVIEW + ".window.trayOut", 1, 5)
        rig.settle(0.5)
        if os.environ.get("RIG_KEEP_SHOTS") == "1":
            rig.shot("darkroom-ink")
        text, needs, has = rig.probe("(f => [f.text, f.contentWidth + f.leftPadding + f.rightPadding, f.width])(%s)" % FIELD)
        assert text == "255,255,255" and needs <= has, "%r needs %d px of the field's %d" % (text, needs, has)
        trays = rig.probe(dark.TRAYS_JS)
        high = rig.probe(PREVIEW + ".window.height")
        for name in ("tray", "clear", "fill"):
            assert trays[name][1] >= 0 and trays[name][1] + trays[name][3] <= high, "the %s runs out of the window (%d high): %r" % (name, high, trays[name])
    finally:
        rig.probe("%s.writeInkAs?.('hex')" % PREVIEW)
        box._end(rig, mark, path)
