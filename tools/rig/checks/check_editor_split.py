# tools/rig/checks/check_editor_split.py
"""The editor's split view: Ctrl+\\ puts the next tab beside the file with
the keys and Ctrl+Shift+\\ below it, typing goes to the focused pane only,
F6 and a click move the keys between the panes (the find bar and status
strip follow them), picking the other pane's tab moves the keys there,
and closing a pane's file leaves the other. With editor.vim, :vsplit FILE,
Ctrl+W l/h/w/o/c and :q work the panes as Vim's windows. One file in both
panes (Ctrl+\\ with one file open, :vsplit with none): typing in either
shows in the other, the cursors stay apart, undo walks one history from
either pane (a typed word one step, a Vim x, a Tab or a paste one each, as
in the file's own pane), Ctrl+S
writes the file once, closing either pane leaves the other with the file,
as it showed it, and the session brings the keys back to the pane that had
them."""

import ctypes
import os
import struct

RIG = {"group": "editor-split", "timeout": 150, "config": {"editor": {"vim": True, "restore": False}}}

PANE = "Procedures.pane"
BUF = PANE + ".buffer"
TWIN = PANE + ".twin"


def _rect(rig):
    def read():
        found = [w["rect"] for w in rig.windows() if w["title"] == "Procedures"]
        return found[0] if found else None

    return rig.wait_for(read, 5, what="the editor's window")


def _name(rig, what):
    return rig.probe("(%s?.name ?? '')" % what)


def _shown(rig, focused, other):
    rig.wait_for(lambda: rig.probe(PANE + ".splitShown") and _name(rig, BUF) == focused and _name(rig, TWIN) == other, 5, what="%s focused beside %s" % (focused, other))


def check_split_two_files(rig):
    proj = os.path.join(rig.home, "split")
    os.makedirs(proj, exist_ok=True)
    for n in ("a.txt", "b.txt", "c.txt"):
        with open(os.path.join(proj, n), "w") as f:
            f.write("%s first\nsecond line\n" % n[0])
    mark = rig.mark()
    rig.ipc("editor", "open", proj)
    rig.wait_probe(PANE + " !== null && Procedures.windowOpen", True, 8)
    for n in ("a.txt", "b.txt", "c.txt"):
        rig.ipc("editor", "open", os.path.join(proj, n))
    rig.wait_probe(BUF + "?.name ?? ''", "c.txt", 5)
    rig.wait_probe(BUF + ".vim !== null", True, 5)
    rect = _rect(rig)
    rig.settle(1.0)
    # (sway gives the window the clicks after the first)
    rig.click(rect[0] + rect[2] * 2 // 3, rect[1] + rect[3] // 2)
    rig.settle(0.3)
    rig.click(rect[0] + rect[2] * 2 // 3, rect[1] + rect[3] // 2)
    rig.settle(0.3)

    # Ctrl+\: c.txt (last tab) stays left, the one before it comes in at
    # the right with the keys
    rig.key_until("ctrl+backslash", lambda: rig.probe(PANE + ".splitShown"), 3, what="the split")
    _shown(rig, "b.txt", "c.txt")
    assert rig.probe(PANE + ".splitDir") == "beside"
    assert rig.probe("%s.x > %s.x + %s.width" % (BUF, TWIN, TWIN)), "the focused pane should be right of the other"
    assert rig.probe(PANE + ".finder.buffer === " + BUF), "find should follow the focused pane"

    # typing goes to the focused file only
    rig.key("I")
    rig.type("ZZQ")
    rig.key("Escape")
    rig.wait_for(lambda: rig.probe(BUF + ".doc.text().startsWith('ZZQ')"), 3, what="typed into b.txt")
    assert not rig.probe(TWIN + ".doc.text().includes('ZZQ')"), "the other pane took the typing"

    # F6: the keys to c.txt, and Ctrl+W l back
    rig.key("F6")
    _shown(rig, "c.txt", "b.txt")
    # (the second key again if it was lost: the first is still waiting)
    rig.key("ctrl+w")
    rig.key_until("l", lambda: _name(rig, BUF) == "b.txt", what="Ctrl+W l")
    _shown(rig, "b.txt", "c.txt")
    rig.key("ctrl+w")
    rig.key_until("w", lambda: _name(rig, BUF) == "c.txt", what="Ctrl+W w")
    _shown(rig, "c.txt", "b.txt")

    # a click in the other pane gives it the keys
    at = rig.probe("root.spot(%s.edit)" % TWIN)
    rig.click(rect[0] + round(at[0]) + 40, rect[1] + round(at[1]) + 10)
    _shown(rig, "b.txt", "c.txt")

    # picking the other pane's tab moves the keys there, not the file
    rig.probe(PANE + ".pickTab(2)")
    _shown(rig, "c.txt", "b.txt")
    # and a third file goes into the focused pane
    rig.probe(PANE + ".pickTab(0)")
    _shown(rig, "a.txt", "b.txt")

    # Ctrl+Shift+\ turns it below; Ctrl+W o leaves one pane
    rig.key("ctrl+shift+backslash")
    rig.wait_probe(PANE + ".splitDir", "below", 3)
    assert rig.probe("%s.y !== %s.y" % (BUF, TWIN))
    rig.key("ctrl+w")
    rig.key("o")
    rig.wait_probe(PANE + ".splitShown", False, 3)
    assert _name(rig, BUF) == "a.txt"
    assert rig.probe("%s.width === %s.parent.width" % (BUF, BUF))

    # :vsplit FILE, then :q closes the pane and keeps the file open
    rig.type(":vsplit c.txt")
    rig.key("Return")
    _shown(rig, "c.txt", "a.txt")
    rig.type(":q")
    rig.key("Return")
    rig.wait_probe(PANE + ".splitShown", False, 3)
    assert _name(rig, BUF) == "a.txt"
    assert rig.probe(PANE + ".buffers.length") == 3

    # closing the focused pane's file: the other pane's stays, with the keys
    rig.key_until("ctrl+backslash", lambda: rig.probe(PANE + ".splitShown"), 3, what="the split again")
    _shown(rig, "b.txt", "a.txt")
    rig.probe("%s.closeBuffer(%s.current, true)" % (PANE, PANE))
    rig.wait_probe(PANE + ".splitShown", False, 3)
    assert _name(rig, BUF) == "a.txt"

    # one file open: the split shows it twice, and Ctrl+\\ again ends it
    rig.probe("%s.closeBuffer(%s.buffers.findIndex(b => b.name === 'c.txt'), true)" % (PANE, PANE))
    rig.wait_probe(PANE + ".buffers.length", 1, 3)
    rig.key_until("ctrl+backslash", lambda: rig.probe(PANE + ".splitShown"), 3, what="one file split with itself")
    assert rig.probe("%s.original === %s && %s === %s.buffers[0]" % (BUF, TWIN, TWIN, PANE)), "the split should be a second view of a.txt"
    rig.key("ctrl+backslash")
    rig.wait_probe(PANE + ".splitShown", False, 3)
    assert rig.probe(PANE + ".view === null && %s === %s.buffers[0]" % (BUF, PANE))

    errs = rig.log_errors(since=mark)
    assert not errs, errs
    rig.ipc("editor", "close")


class _Writes:
    """Counts the times a file is written, from the kernel's word on it
    (inotify): closed after writing, or a new copy renamed over it (a
    QSaveFile), whoever wrote it."""

    IN_CLOSE_WRITE = 0x08
    IN_MOVED_TO = 0x80

    def __init__(self, path):
        self.name = os.fsencode(os.path.basename(path))
        self.libc = ctypes.CDLL(None, use_errno=True)
        self.fd = self.libc.inotify_init1(os.O_NONBLOCK | os.O_CLOEXEC)
        assert self.fd >= 0, os.strerror(ctypes.get_errno())
        wd = self.libc.inotify_add_watch(self.fd, os.fsencode(os.path.dirname(path)), self.IN_CLOSE_WRITE | self.IN_MOVED_TO)
        assert wd >= 0, os.strerror(ctypes.get_errno())
        self.n = 0

    def count(self):
        while True:
            try:
                data = os.read(self.fd, 65536)
            except BlockingIOError:
                return self.n
            at = 0
            while at < len(data):
                _wd, _mask, _cookie, length = struct.unpack_from("iIII", data, at)
                at += 16
                if data[at : at + length].rstrip(b"\0") == self.name:
                    self.n += 1
                at += length

    def close(self):
        os.close(self.fd)


def _text(rig, what):
    return rig.probe(what + ".doc.text()")


def _same_text(rig):
    """Both views' text, once they say the same."""
    def read():
        a, b = _text(rig, BUF), _text(rig, TWIN)
        assert a == b, (a, b)
        return a

    return rig.wait_for(read, 3, what="both panes showing the same text")


def _undo_alike(rig, act, undo, what):
    """`act` done in the second view, then in the file's own pane: `undo`
    pressed until it is all taken back walks the same texts back to where it
    began in both, a press a step. (Not undoSteps() itself: in the file's
    own pane Qt counts the cursor moves an edit block puts on the stack,
    which no press stops at.)"""
    clean = _same_text(rig)
    seen = {}
    for here in (True, False):
        if rig.probe(PANE + ".viewHere") != here:
            rig.key("F6")
            rig.wait_probe(PANE + ".viewHere", here, 3)
        where = "the second view" if here else "the file's own pane"
        steps = rig.probe(BUF + ".doc.undoSteps()")
        act()
        rig.wait_for(lambda: _text(rig, TWIN) != clean, 3, what="%s in the other pane" % what)
        rig.settle(0.3)
        n = rig.probe(BUF + ".doc.undoSteps()") - steps
        texts = [_same_text(rig)]
        while texts[-1] != clean and len(texts) <= 10:
            rig.key(undo)
            rig.wait_for(lambda: _text(rig, TWIN) != texts[-1], 3, what="%s: undo %d in %s, after %r" % (what, len(texts), where, texts))
            rig.settle(0.2)
            texts.append(_same_text(rig))
        assert texts[-1] == clean, "%s undone in %s: %r" % (what, where, texts)
        seen[here] = (texts, n)
    assert seen[True][0] == seen[False][0], "%s, a text an undo: the file's own pane %r (undoSteps %d), the second view %r (undoSteps %d)" % (what, *seen[False], *seen[True])


def check_split_one_file(rig):
    proj = os.path.join(rig.home, "same")
    os.makedirs(proj, exist_ok=True)
    path = os.path.join(proj, "one.txt")
    with open(path, "w") as f:
        f.write("alpha\nbeta\ngamma\n")
    mark = rig.mark()
    rig.ipc("editor", "open", proj)
    rig.wait_probe(PANE + " !== null && Procedures.windowOpen", True, 8)
    rig.ipc("editor", "open", path)
    rig.wait_probe(BUF + "?.name ?? ''", "one.txt", 5)
    # (only this file open: Ctrl+\\ shows it twice)
    rig.probe("%s.buffers.filter(b => b.name !== 'one.txt').forEach(b => %s.closeBuffer(%s.buffers.indexOf(b), true))" % (PANE, PANE, PANE))
    rig.wait_probe(PANE + ".buffers.length", 1, 3)
    rig.wait_probe(BUF + ".vim !== null", True, 5)
    rect = _rect(rig)
    rig.settle(1.0)
    rig.click(rect[0] + rect[2] * 2 // 3, rect[1] + rect[3] // 2)
    rig.settle(0.3)
    rig.click(rect[0] + rect[2] * 2 // 3, rect[1] + rect[3] // 2)
    rig.settle(0.3)

    # the file in both panes: the keys in a second view of it, at the right
    rig.key_until("ctrl+backslash", lambda: rig.probe(PANE + ".splitShown"), 3, what="the file in both panes")
    assert rig.probe("%s.original === %s && %s === %s.buffers[0] && %s.viewHere" % (BUF, TWIN, TWIN, PANE, PANE)), "a second view of one.txt"
    assert rig.probe("%s.x > %s.x + %s.width" % (BUF, TWIN, TWIN)), "the new view should be right of the first"
    assert rig.probe(PANE + ".buffers.length") == 1, "a second view is not a tab"
    assert _same_text(rig) == "alpha\nbeta\ngamma\n"

    # each its own cursor: down two lines here, the other stays at the top
    rig.key("j")
    rig.key("j")
    rig.wait_probe(BUF + ".line", 2, 3)
    assert rig.probe(TWIN + ".line") == 0

    # typed here, shown there; the other pane's cursor where it was
    # (typed: a key name alone is the lower case)
    rig.type("I")
    rig.type("XYZ")
    rig.key("Escape")
    rig.wait_for(lambda: "XYZgamma" in _text(rig, TWIN), 3, what="the typing in the other pane")
    _same_text(rig)
    assert rig.probe(TWIN + ".edit.cursorPosition") == 0, "the other pane's cursor moved"
    assert rig.probe("%s.dirty && %s.dirty" % (BUF, TWIN))

    # F6: the keys to the file's own view; typed there, shown in the second
    rig.key("F6")
    rig.wait_probe(PANE + ".viewHere", False, 3)
    assert rig.probe("%s === %s.buffers[0] && %s.original === %s" % (BUF, PANE, TWIN, BUF))
    rig.type("A")
    rig.type("QQ")
    rig.key("Escape")
    rig.wait_for(lambda: _text(rig, TWIN).startswith("alphaQQ\n"), 3, what="the typing in the second view")
    assert rig.probe(TWIN + ".line") == 2, "the second view's cursor left its line"

    # one history: undo here takes the last change (made here), undo in the
    # other pane the one before it (made there), redo brings it back
    rig.key("u")
    rig.wait_for(lambda: not _text(rig, TWIN).startswith("alphaQQ"), 3, what="QQ undone")
    assert "XYZgamma" in _same_text(rig)
    rig.key("F6")
    rig.wait_probe(PANE + ".viewHere", True, 3)
    rig.key("u")
    rig.wait_for(lambda: _text(rig, TWIN) == "alpha\nbeta\ngamma\n", 3, what="XYZ undone from the second view")
    _same_text(rig)
    rig.wait_probe("%s.dirty || %s.dirty" % (BUF, TWIN), False, 3)
    rig.key("ctrl+r")
    rig.wait_for(lambda: "XYZgamma" in _text(rig, TWIN), 3, what="XYZ redone from the second view")
    assert _same_text(rig) == "alpha\nbeta\nXYZgamma\n"
    assert rig.probe("%s.edit.cursorPosition !== %s.edit.cursorPosition" % (BUF, TWIN)), "the cursors should be apart"

    # Ctrl+S from the second view: the file written, once (counted on the
    # file itself, so a write by either view shows)
    writes = _Writes(path)
    try:
        rig.key("ctrl+s")
        rig.wait_for(lambda: open(path).read() == "alpha\nbeta\nXYZgamma\n", 3, what="one.txt written")
        rig.wait_probe("%s.dirty || %s.dirty" % (BUF, TWIN), False, 3)
        rig.settle(0.5)
        assert writes.count() == 1, "one.txt was written %d times" % writes.count()
    finally:
        writes.close()

    # :q in the second view: its pane goes, the file stays in the other,
    # its cursor where it was there
    rig.type(":q")
    rig.key("Return")
    rig.wait_probe(PANE + ".splitShown", False, 3)
    assert rig.probe("%s.view === null && %s === %s.buffers[0]" % (PANE, BUF, PANE))
    assert rig.probe(PANE + ".buffers.length") == 1
    assert rig.probe(BUF + ".line") == 0
    assert _text(rig, BUF) == "alpha\nbeta\nXYZgamma\n"

    # :vsplit with no file: both panes again; the keys to the file's own
    # view, down to the last line, then its tab closed (Ctrl+W, the tab's
    # cross): that pane goes, and the second view's look stays, now the
    # file's own
    rig.type(":vsplit")
    rig.key("Return")
    rig.wait_probe(PANE + ".view !== null && " + PANE + ".splitShown", True, 3)
    rig.key("F6")
    rig.wait_probe(PANE + ".viewHere", False, 3)
    rig.type("G")
    rig.wait_for(lambda: rig.probe(BUF + ".line") >= 2, 3, what="the last line")
    rig.probe("%s.closeTab(%s.current)" % (PANE, PANE))
    rig.wait_probe(PANE + ".splitShown", False, 3)
    assert rig.probe("%s.view === null && %s.buffers.length === 1" % (PANE, PANE))
    rig.wait_probe(BUF + ".line", 0, 3)
    assert not rig.probe(BUF + ".dirty")

    # without Vim's keys: Ctrl+Z and Ctrl+Shift+Z in the second view step
    # through the one history (its own stack is kept empty)
    try:
        rig.write_config({"editor": {"vim": False}})
        rig.wait_probe(BUF + ".vim === null", True, 5)
        rig.key_until("ctrl+backslash", lambda: rig.probe(PANE + ".view !== null"), 3, what="the file in both panes, without Vim")
        rig.probe(BUF + ".edit.cursorPosition = 0")
        rig.type("W")
        rig.wait_for(lambda: _text(rig, TWIN).startswith("Walpha"), 3, what="W in the other pane")
        rig.key("ctrl+z")
        rig.wait_for(lambda: _text(rig, TWIN).startswith("alpha"), 3, what="Ctrl+Z from the second view")
        assert _same_text(rig) == "alpha\nbeta\nXYZgamma\n"
        rig.key("ctrl+shift+z")
        rig.wait_for(lambda: _text(rig, TWIN).startswith("Walpha"), 3, what="Ctrl+Shift+Z from the second view")
        rig.key("ctrl+z")
        rig.wait_probe("%s.dirty || %s.dirty" % (BUF, TWIN), False, 3)

        # a word typed in either pane is one step, and one Ctrl+Z takes it
        # all, as Qt merges a run of typing in the file's own pane
        clean = _same_text(rig)
        for here in (True, False):
            if rig.probe(PANE + ".viewHere") != here:
                rig.key("F6")
                rig.wait_probe(PANE + ".viewHere", here, 3)
            steps = rig.probe(BUF + ".doc.undoSteps()")
            rig.probe(BUF + ".edit.cursorPosition = 0")
            rig.type("word")
            rig.wait_for(lambda: _text(rig, TWIN).startswith("wordalpha"), 3, what="the word in the other pane")
            assert rig.probe(BUF + ".doc.undoSteps()") == steps + 1, "a word typed %s is %d undo steps" % ("in the second view" if here else "in the file's own pane", rig.probe(BUF + ".doc.undoSteps()") - steps)
            rig.key("ctrl+z")
            rig.wait_for(lambda: not _text(rig, TWIN).startswith("word"), 3, what="Ctrl+Z")
            rig.settle(0.3)
            assert _same_text(rig) == clean, "one Ctrl+Z %s left %r" % ("in the second view" if here else "in the file's own pane", _text(rig, BUF))

        # what the buffer does through CodeDocument's own edit blocks is a
        # step each from either pane: Tab (indent) after typing, twice, and
        # a paste over a selection
        def tabs():
            rig.probe(BUF + ".edit.cursorPosition = 0")
            rig.type("ab")
            rig.key("Tab")
            rig.key("Tab")

        _undo_alike(rig, tabs, "ctrl+z", "ab Tab Tab")

        def paste():
            rig.probe(BUF + ".edit.select(0, 5)")
            rig.probe("(() => { %s.pasteTo = %s; %s.pasted('pq'); })()" % (PANE, BUF, PANE))

        _undo_alike(rig, paste, "ctrl+z", "a paste over a selection")

        # the session keeps which pane had the keys: here the file's own,
        # at the left, which a restore gives back (not the second view)
        assert not rig.probe(PANE + ".viewHere")
        rig.wait_probe("Procedures.keep?.split?.viewKeys === false && Procedures.keep.split.otherFirst === false", True, 5)
        rig.probe("(() => { const s = JSON.parse(JSON.stringify(Procedures.keep)); %s.unsplit(); %s.restore(s); })()" % (PANE, PANE))
        rig.wait_probe(PANE + ".view !== null && " + PANE + ".splitShown", True, 3)
        assert rig.probe("!%s.viewHere && %s === %s.buffers[0] && %s.original === %s" % (PANE, BUF, PANE, TWIN, BUF)), "the keys came back in the second view"
        assert rig.probe("%s.x + %s.width < %s.x" % (BUF, BUF, TWIN)), "the file's own pane should be at the left again"
        rig.wait_probe(BUF + ".edit.activeFocus", True, 3)
        rig.key("ctrl+backslash")
        rig.wait_probe(PANE + ".view === null && !" + PANE + ".splitShown", True, 3)
    finally:
        rig.write_config({"editor": {"vim": True}})
    rig.wait_probe(BUF + ".vim !== null", True, 5)

    # Vim's x twice is two steps from either pane (each x one of
    # replaceRange's edit blocks), and u takes back one character
    rig.key_until("ctrl+backslash", lambda: rig.probe(PANE + ".view !== null"), 3, what="the file in both panes, with Vim")

    def xx():
        rig.type("gg0")
        rig.type("xx")

    _undo_alike(rig, xx, "u", "Vim's x x")
    rig.key("ctrl+backslash")
    rig.wait_probe(PANE + ".view === null && !" + PANE + ".splitShown", True, 3)

    errs = rig.log_errors(since=mark)
    assert not errs, errs
    rig.ipc("editor", "close")
