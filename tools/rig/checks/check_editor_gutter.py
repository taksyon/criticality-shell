# tools/rig/checks/check_editor_gutter.py
"""The editor's line numbers (plugin/src/codegutter.h): smaller than the code
they stand beside, in a gutter that is narrower for it; and what a press on
one and a drag over more of them select"""

import os

RIG = {"group": "editor-gutter", "config": {"appearance": {"fontScale": 1.35}, "editor": {"restore": False}}}

GUTTER = "root.find(Procedures.pane, 'objectName', 'gutter')"
BUF = "Procedures.pane.buffer"


def check_numbers_are_smaller_than_the_code(rig):
    """The line numbers are set at four fifths of the code's size: their
    ink is lower, and the gutter narrower, than with numbers as large as
    the code."""
    path = os.path.join(rig.home, "lines.txt")
    with open(path, "w") as f:
        f.write("\n" * 200)

    def ink():
        """How many px high the numbers are, below the first line and its
        tint: the middle one of their heights."""
        x, y, w = rig.probe("(g => { const p = g.mapToItem(null, 0, 0); return [p.x, p.y, g.width]; })(%s)" % GUTTER)
        r = rig.wait_for(lambda: next((v for v in rig.windows() if v["title"].startswith("Procedures")), None), 10, what="the editor's window")["rect"]
        image = rig.image((round(r[0] + 2 + x), round(r[1] + y) + 40, round(w), 200))
        ground = sum(image.pixel(0, 0)[:3])
        heights, n = [], 0
        for j in range(image.height):
            if any(sum(image.pixel(i, j)[:3]) > ground + 60 for i in range(image.width)):
                n += 1
            elif n:
                heights.append(n)
                n = 0
        assert len(heights) >= 5, "no numbers seen: %s" % heights
        return sorted(heights)[len(heights) // 2]

    rig.ipc("editor", "open", path)
    try:
        rig.wait_probe("Procedures.pane !== null && Procedures.windowOpen && (%s?.width ?? 0) > 0" % GUTTER, True, 15)
        rig.settle(1)
        rig.shot("numbers")
        assert rig.probe(GUTTER + ".numberScale") == 0.8
        small, narrow = ink(), rig.probe(GUTTER + ".implicitWidth")
        rig.probe("(%s.numberScale = 1, true)" % GUTTER)
        rig.settle(0.5)
        large, wide = ink(), rig.probe(GUTTER + ".implicitWidth")
        assert small < large, "the numbers are %d px high, and %d at the code's size" % (small, large)
        assert narrow < wide, "the gutter is %s px wide, and %s at the code's size" % (narrow, wide)
    finally:
        rig.ipc("editor", "close")


def _open(rig, name, text):
    path = os.path.join(rig.home, name)
    with open(path, "w") as f:
        f.write(text)
    rig.ipc("editor", "open", path)
    rig.wait_probe("(Procedures.pane?.buffer?.name ?? '') === '%s' && Procedures.windowOpen && %s.doc.status === 'ready' && (%s?.width ?? 0) > 0" % (name, BUF, GUTTER), True, 15)

    def still():
        rects = []
        for _ in range(2):
            rig.settle(0.15)
            rects.append(next((w["rect"] for w in rig.windows() if w["title"].startswith("Procedures")), None))
        return rects[0] if rects[0] and rects[0] == rects[1] and rects[0][3] > 100 else None
    r = rig.wait_for(still, 10, what="the editor's window")

    def number(line):
        """Where a line's number is on the screen (lines from 1)."""
        x, y = rig.probe("(b => { const g = %s, c = b.edit.positionToRectangle(b.doc.lineSpan(%d).start), p = b.edit.mapToItem(null, 0, c.y + c.height / 2); return [g.mapToItem(null, g.width / 2, 0).x, p.y]; })(%s)" % (GUTTER, line - 1, BUF))
        return round(r[0] + x), round(r[1] + y)
    # (sway gives the window the keys at a click)
    rig.click(*number(1))
    rig.settle(0.3)
    return number


def _shut(rig):
    rig.probe("(p => { while (p.buffers.length > 0) p.closeBuffer(0, true); return true; })(Procedures.pane)")
    rig.ipc("editor", "close")
    rig.wait_probe("Procedures.windowOpen", False)


def _lines(rig, first, last, end, what):
    """Lines first to last are selected whole, with the line break after
    them, and the cursor is at the selection's `end`."""
    want = "".join("line %d here\n" % n for n in range(first, last + 1))
    got = "[%s.edit.selectedText, %s.edit.cursorPosition === %s.edit.selection%s]" % (BUF, BUF, BUF, end)
    rig.wait_for(lambda: rig.probe(got) == [want, True], 3, what="lines %d to %d %s (it is %r)" % (first, last, what, rig.probe(got)))


def check_a_drag_over_the_numbers_selects_whole_lines(rig):
    mark = rig.mark()
    number = _open(rig, "numbers.txt", "".join("line %d here\n" % n for n in range(1, 201)) + "last")
    try:
        rig.click(*number(3))
        _lines(rig, 3, 3, "End", "by a press on its number")
        rig.drag(number(3), number(6))
        _lines(rig, 3, 6, "End", "by a drag down")
        rig.shot("numbers-dragged")
        # up, and let go over the text
        x, y = number(4)
        rig.drag(number(8), (x + 300, y))
        _lines(rig, 4, 8, "Start", "by a drag up")
        # past the line it began on and back, one button down all the while
        rig.move(*number(10))
        rig.pointer.press()
        rig.pointer.glide(*number(14))
        _lines(rig, 10, 14, "End", "in the middle of a drag")
        rig.pointer.glide(*number(7))
        _lines(rig, 7, 10, "Start", "with the drag turned round")
        rig.pointer.glide(*number(11))
        rig.pointer.release()
        _lines(rig, 10, 11, "End", "with it turned round again")
        # let go: the pointer selects nothing more
        rig.move(*number(15))
        rig.settle(0.2)
        _lines(rig, 10, 11, "End", "once let go")

        # with Shift, added to what is selected, on either side of it (asked
        # of it: the rig's pointer holds no key down)
        rig.probe("(%s.holdLines(12, true), true)" % BUF)
        _lines(rig, 10, 13, "End", "with a line below added")
        rig.probe("(%s.holdLines(6, true), %s.pickLines(5), true)" % (BUF, BUF))
        _lines(rig, 6, 13, "Start", "with two above added")

        # past the foot: the text comes along, and past the top it goes back
        # (from a line in the view, up to one that was not)
        seen = rig.probe("%s.lineAt(%s.height) + 1" % (GUTTER, GUTTER))
        x, y = number(seen - 3)
        rig.move(x, y)
        rig.pointer.press()
        for k in range(12):
            rig.pointer.glide(x + k % 2, y + 150 + k)
        rig.pointer.release()
        far = rig.wait_for(lambda: rig.probe("(b => b.flick.contentY > 0 ? b.doc.lineColumn(b.edit.selectionEnd).line : 0)(%s)" % BUF), 3, what="the view following the drag past the foot")
        assert far > seen, "the drag went to line %d, and %d was in view" % (far, seen)
        _lines(rig, seen - 3, far, "End", "by a drag past the foot")
        top = rig.probe("%s.lineAt(0) + 1" % GUTTER)
        assert top > 3, "the view is at line %d" % top
        x, y = number(top + 3)
        rig.move(x, y)
        rig.pointer.press()
        for k in range(12):
            rig.pointer.glide(x + k % 2, y - 150 - k)
        rig.pointer.release()
        near = rig.wait_for(lambda: rig.probe("(b => { const l = b.doc.lineColumn(b.edit.selectionStart).line + 1; return l < %d ? l : 0; })(%s)" % (top, BUF)), 3, what="the view following the drag past the top")
        _lines(rig, near, top + 3, "Start", "by a drag past the top")

        # what is selected is what the keys act on; the last line has no break
        rig.probe("(%s.goTo(0, 0), true)" % BUF)
        rig.settle(0.3)
        rig.drag(number(2), number(4))
        rig.key("Delete")
        rig.wait_for(lambda: rig.probe(BUF + ".doc.text()").startswith("line 1 here\nline 5 here\n"), 3, what="lines 2 to 4 deleted whole")
        rig.probe("(b => (b.goTo(b.doc.lineCount - 1, 0), true))(%s)" % BUF)
        rig.settle(0.3)
        rig.click(*number(rig.probe(BUF + ".doc.lineCount")))
        rig.wait_probe(BUF + ".edit.selectedText", "last", 3)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_a_drag_over_the_numbers_is_vims_visual_line(rig):
    mark = rig.mark()
    rig.write_config({"editor": {"vim": True}})
    rig.wait_probe("Config.editor.vim", True, 5)
    number = _open(rig, "vim.txt", "".join("line %d here\n" % n for n in range(1, 13)))
    mode = BUF + ".vimState.mode"
    try:
        rig.wait_probe(BUF + ".vim !== null", True, 5)
        rig.drag(number(3), number(5))
        _lines(rig, 3, 5, "End", "by a drag down")
        rig.wait_probe(mode, "V-LINE", 3)
        # the cursor is on the line it was let go at, and j takes one more
        rig.key_until("j", lambda: rig.probe(BUF + ".vimState.pos") == rig.probe(BUF + ".doc.lineSpan(5).start"), what="j")
        _lines(rig, 3, 6, "End", "after j")
        rig.key("Escape")
        rig.wait_probe(mode, "NORMAL", 3)
        rig.drag(number(8), number(7))
        _lines(rig, 7, 8, "Start", "by a drag up")
        rig.key_until("d", lambda: "line 7" not in rig.probe(BUF + ".doc.text()"), what="d")
        assert rig.probe(BUF + ".doc.text()") == "".join("line %d here\n" % n for n in range(1, 13) if n not in (7, 8))
        rig.wait_probe(mode, "NORMAL", 3)
        rig.click(*number(2))
        rig.wait_probe(mode, "V-LINE", 3)
        rig.probe("(%s.holdLines(3, true), true)" % BUF)
        _lines(rig, 2, 4, "End", "with lines added")
        rig.key("Escape")
        rig.wait_probe(mode, "NORMAL", 3)
        # in insert mode the lines are only selected: typing goes over them
        rig.key_until("i", lambda: rig.probe(mode) == "INSERT", what="i")
        rig.drag(number(1), number(2))
        _lines(rig, 1, 2, "End", "in insert mode")
        rig.wait_probe(mode, "INSERT", 3)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.write_config({"editor": {"vim": False}})
        rig.wait_probe("Config.editor.vim", False, 5)
        _shut(rig)
