# tools/rig/checks/check_editor_split.py
"""The editor's split view: Ctrl+\\ puts the next tab beside the file with
the keys and Ctrl+Shift+\\ below it, typing goes to the focused pane only,
F6 and a click move the keys between the panes (the find bar and status
strip follow them), picking the other pane's tab moves the keys there,
and closing a pane's file leaves the other. With editor.vim, :vsplit FILE,
Ctrl+W l/h/w/o/c and :q work the panes as Vim's windows; with one file
open the split refuses, since one document cannot be shown twice."""

import os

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
    rig.key("ctrl+w")
    rig.key("l")
    _shown(rig, "b.txt", "c.txt")
    rig.key("ctrl+w")
    rig.key("w")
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

    # one file open: no split of it with itself
    rig.probe("%s.closeBuffer(%s.buffers.findIndex(b => b.name === 'c.txt'), true)" % (PANE, PANE))
    rig.wait_probe(PANE + ".buffers.length", 1, 3)
    rig.key("ctrl+backslash")
    rig.settle(0.5)
    assert not rig.probe(PANE + ".splitShown"), "one file split with itself"
    assert rig.probe(PANE + ".splitDir") == ""

    errs = rig.log_errors(since=mark)
    assert not errs, errs
    rig.ipc("editor", "close")
