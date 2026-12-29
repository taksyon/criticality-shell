# tools/rig/checks/check_editor_pictures.py
"""Pictures in the editor (modules/editor/PictureBuffer.qml): an image file
opens in a tab of its own, fitted, zoomed by its keys, read again when it
changes and struck out when it goes; an SVG is text that can be shown drawn;
and the text, its split and the session are as they were round it."""

import json
import os
import struct
import zlib

RIG = {"group": "editor-pictures", "timeout": 120, "config": {"editor": {"restore": False, "vim": False, "lsp": False}}}

PANE = "Procedures.pane"
PIC = PANE + ".term"
# (the window has none itself for a moment after each key the rig presses)
KEYS = "%s.keysLast === %s.screen" % (PANE, PIC)
SVG = '<svg xmlns="http://www.w3.org/2000/svg" width="40" height="20"><rect width="40" height="20" fill="#00ff00"/></svg>\n'


def _png(path, w, h, rgb):
    def part(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

    row = b"\0" + bytes(rgb) * w
    with open(path + ".part", "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + part(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + part(b"IDAT", zlib.compress(row * h)) + part(b"IEND", b""))
    os.replace(path + ".part", path)


def _file(rig, name, text=None):
    path = os.path.join(rig.home, "pics", name)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    if text is not None:
        with open(path, "w") as f:
            f.write(text)
    return path


def _open(rig, path):
    rig.ipc("editor", "open", path)
    rig.wait_probe("((%s.term ?? %s.buffer)?.path ?? '') === %s && Procedures.windowOpen" % (PANE, PANE, json.dumps(path)), True, 10)


def _middle(rig):
    """The colour in the middle of the picture, on the screen."""
    rect = next(w["rect"] for w in rig.windows() if w["title"] == "Procedures")
    x, y = rig.probe("root.spot(root.find(%s, 'objectName', 'editorPictureImage'))" % PIC)
    return rig.pixel(rect[0] + x, rect[1] + y)


def _near(got, want):
    return all(abs(a - b) < 12 for a, b in zip(got, want))


def _close(rig):
    rig.probe("(function(p) { p.unsplit(); p.terms.slice().forEach(t => t.close(true)); while (p.buffers.length > 0) p.closeBuffer(0, true); return 1; })(%s)" % PANE)
    rig.ipc("editor", "close")


def check_a_picture_opens_in_a_tab(rig):
    """A PNG is shown, not refused as no text: fitted and no larger than its
    pixels, 1, + and 0 zoom it, a new version of the file is read by itself,
    a name that is only like a picture's opens as the text it is, and closing
    it goes back to the file shown before."""
    try:
        note = _file(rig, "note.txt", "a note\n")
        fake = _file(rig, "fake.png", "only words\n")
        small, large = _file(rig, "small.png"), _file(rig, "large.png")
        _png(small, 60, 40, (255, 0, 0))
        _png(large, 6000, 3000, (0, 0, 255))
        _open(rig, note)
        _open(rig, fake)
        assert rig.probe("%s.terms.length" % PANE) == 0, "words shown as a picture"
        _open(rig, note)
        _open(rig, small)
        rig.wait_probe("[%s.kind, %s.natural.width, %s.natural.height, %s.shown]" % ((PIC,) * 4), ["picture", 60, 40, 1], 5)
        rig.wait_for(lambda: _near(_middle(rig), (255, 0, 0)), 5, what="the red picture on the glass")
        rig.shot("editor-picture-small")
        _open(rig, large)
        rig.wait_probe("%s.natural.width === 6000 && %s.shown < 0.5" % (PIC, PIC), True, 8)
        rig.wait_for(lambda: _near(_middle(rig), (0, 0, 255)), 5, what="the blue picture")
        rig.wait_probe(KEYS, True, 5)
        rig.key("1")
        rig.wait_probe("%s.shown === 1 && !%s.fitted" % (PIC, PIC), True, 3)
        rig.key("plus")
        rig.wait_probe("%s.shown" % PIC, 1.25, 3)
        rig.key("0")
        rig.wait_probe("%s.fitted && %s.shown < 0.5" % (PIC, PIC), True, 3)
        rig.shot("editor-picture-large")
        # written anew, and by a rename over it, as most programs do
        for w, rgb in ((80, (0, 255, 0)), (90, (255, 0, 255))):
            _png(large, w, 50, rgb)
            rig.wait_probe("%s.natural.width" % PIC, w, 8)
            rig.wait_for(lambda: _near(_middle(rig), rgb), 5, what="the new picture")
        os.unlink(large)
        rig.wait_probe("%s.missing" % PIC, True, 8)
        assert rig.probe("[%s.busy(), Procedures.unsaved]" % PANE) == [False, 0]
        rig.key("ctrl+w")
        rig.wait_probe(PIC + "?.name ?? ''", "small.png", 5)
        rig.wait_probe(KEYS, True, 5)
        rig.key("ctrl+w")
        rig.wait_probe("[%s.terms.length, %s.buffer?.name ?? '']" % (PANE, PANE), [0, "note.txt"], 5)
    finally:
        _close(rig)


def check_an_svg_is_text_and_drawn(rig):
    """An SVG opens as text; Ctrl+Shift+V shows it drawn, filling the page,
    and goes back."""
    try:
        path = _file(rig, "mark.svg", SVG)
        _open(rig, path)
        rig.wait_probe("%s.buffer?.name ?? ''" % PANE, "mark.svg", 5)
        rig.wait_probe(PANE + ".buffer.edit.activeFocus", True, 5)
        rig.key("ctrl+shift+v")
        rig.wait_probe("%s?.natural.width === 40 && %s.shown > 5 && %s.drawn.width > 200" % ((PIC,) * 3), True, 8)
        rig.wait_for(lambda: _near(_middle(rig), (0, 255, 0)), 5, what="the drawing")
        rig.shot("editor-picture-svg")
        rig.wait_probe(KEYS, True, 5)
        rig.key("plus")
        rig.wait_probe("%s.shown > %s.fitZoom * 1.2" % (PIC, PIC), True, 3)
        rig.key("ctrl+shift+v")
        rig.wait_probe("[%s === null, %s.buffer?.name ?? '']" % (PIC, PANE), [True, "mark.svg"], 5)
    finally:
        _close(rig)


def check_a_split_and_the_session_outlast_a_picture(rig):
    """A split is there again, both files and the keys where they were, after
    a picture was looked at; the session names the picture as one; and one
    renamed keeps its tab."""
    try:
        one, two, pic = _file(rig, "one.txt", "1\n"), _file(rig, "two.txt", "2\n"), _file(rig, "p.png")
        _png(pic, 30, 30, (255, 255, 0))
        _open(rig, one)
        _open(rig, two)
        rig.probe("(%s.splitWith('beside', %s), 1)" % (PANE, json.dumps(one)))
        state = "[%s.splitShown, %s.buffer?.name ?? '', %s.twin?.name ?? '', %s.twinFirst]" % ((PANE,) * 4)
        was = rig.wait_probe(state, lambda s: s[0] is True, 5) or rig.probe(state)
        for back in (0, 1):
            was = rig.probe(state)
            _open(rig, pic)
            assert rig.probe(PANE + ".splitShown") is False
            rig.probe("(%s.pickTab(%d), 1)" % (PANE, back))
            now = rig.probe(state)
            assert now[0] is True and sorted(now[1:3]) == sorted(was[1:3]), (back, was, now)
        _open(rig, pic)
        rig.wait_for(lambda: any(f.get("picture") is True and f["path"] == pic for f in rig.probe("Procedures.session()?.files ?? []")), 5, what="the picture in the session")
        new = os.path.join(os.path.dirname(pic), "q.png")
        os.rename(pic, new)
        rig.probe("(%s.follow(%s, %s), 1)" % (PANE, json.dumps(pic), json.dumps(new)))
        rig.wait_probe("[%s.name, %s.missing, %s.natural.width]" % ((PIC,) * 3), ["q.png", False, 30], 5)
        # as the next start does it
        rig.probe("(function(p) { const s = JSON.parse(JSON.stringify({files: [{path: %s, line: 0, column: 0}, {path: %s, line: -1, picture: true}], active: %s})); p.terms.slice().forEach(t => t.close(true)); while (p.buffers.length > 0) p.closeBuffer(0, true); p.restore(s); return 1; })(%s)" % (json.dumps(one), json.dumps(new), json.dumps(new), PANE))
        rig.wait_probe("[%s.buffers.length, %s?.name ?? '']" % (PANE, PIC), [1, "q.png"], 5)
    finally:
        _close(rig)


def check_the_pointer_moves_and_zooms_a_picture(rig):
    """A double click is between all of it and its own pixels, a drag moves
    it, and Ctrl with the wheel zooms it about the pointer."""
    try:
        path = _file(rig, "wide.png")
        _png(path, 6000, 3000, (0, 0, 255))
        _open(rig, path)
        rig.wait_probe("%s?.natural.width" % PIC, 6000, 8)
        rig.settle(0.5)
        rect = next(w["rect"] for w in rig.windows() if w["title"] == "Procedures")
        at = rig.probe("root.spot(root.find(%s, 'objectName', 'editorPictureImage'))" % PIC)
        x, y = rect[0] + at[0], rect[1] + at[1]
        rig.click(x, y)
        rig.click(x, y)
        rig.wait_probe("%s.shown" % PIC, 1, 3)
        where = "(i => [Math.round(i.parent.parent.contentX), Math.round(i.parent.parent.contentY)])(root.find(%s, 'objectName', 'editorPictureImage'))" % PIC
        was = rig.probe(where)
        assert was[0] > 500 and was[1] > 300, "1:1 is not about the middle: %r" % was
        rig.settle(0.6)
        rig.drag((x, y), (x - 200, y - 100))
        rig.settle(0.6)
        now = rig.probe(where)
        assert now[0] > was[0] + 100 and now[1] > was[1] + 40, (was, now)
        # (the rig cannot hold Ctrl for the pointer: the wheel itself is seen
        # to arrive, and the handler is given one with Ctrl)
        rig.wheel(-1)
        rig.wait_probe(where, lambda p: p[1] < now[1], 3)
        coast = "root.find(%s, 'objectName', 'editorPictureImage').parent.parent.children.find(c => c.mouseWheel)" % PIC
        turn = "%s.mouseWheel({modifiers: %s, angleDelta: {x: 0, y: 120}, x: 300, y: 200})"
        assert rig.probe(turn % (coast, "0")) is False and rig.probe(PIC + ".shown") == 1
        before = rig.probe(where)
        assert rig.probe(turn % (coast, "Qt.ControlModifier")) is True
        rig.wait_probe("%s.shown > 1.09" % PIC, True, 3)
        after = rig.probe(where)
        # what was under the pointer still is
        assert abs((before[0] + 300) * 1.1 - (after[0] + 300)) < 3 and abs((before[1] + 200) * 1.1 - (after[1] + 200)) < 3, (before, after)
        rig.settle(0.5)
        rig.click(x, y)
        rig.click(x, y)
        rig.wait_probe("%s.fitted" % PIC, True, 3)
    finally:
        _close(rig)
