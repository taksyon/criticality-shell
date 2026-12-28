# tools/rig/checks/check_files_vty.py
"""Open VTY here, in fuel handling's right-click menu: the docked terminal up
with its shell in the folder clicked, or in the folder shown when it was a
file or the bare part; one with a program running in it is left alone."""

import json
import os

RIG = {"group": "files-focus", "timeout": 240, "size": (1800, 1000)}

TITLE = "Fuel handling"
PANE = "Files.pane"
MENU = PANE + ".menu"
DOCK = "root.find(%s, 'objectName', 'trayTerm')" % PANE


def _spot(rig, item, along=0.5, down=0.5):
    x, y = rig.probe("(i => { const p = i.mapToItem(null, i.width * %s, i.height * %s); return [p.x, p.y]; })(%s)" % (along, down, item))
    rect = [w["rect"] for w in rig.windows() if w["title"] == TITLE][0]
    return round(rect[0] + x), round(rect[1] + y)


def _vty(rig, at, shot=""):
    """The menu at a point of the window, and Open VTY here taken from it."""
    rig.click(*at, button="right")
    rig.wait_probe(MENU + ".visible", True, 3)
    rig.settle(0.4)
    if shot:
        rig.shot(shot)
    rig.click(*_spot(rig, "root.find(%s.contentItem, 'text', 'Open VTY here')" % MENU))
    rig.wait_probe(MENU + ".visible", False, 3)


def _stands_in(rig, folder):
    """What is typed next goes to the shell, and it is in that folder."""
    rig.wait_probe(DOCK + "?.idle() ?? false", True, 8)
    rig.wait_probe(PANE + ".inDock", True, 3)
    rig.settle(1.0)
    out = os.path.join(rig.home, "vty-pwd")
    if os.path.exists(out):
        os.remove(out)
    rig.type("pwd > ~/vty-pwd", enter=True)
    rig.wait_for(lambda: os.path.exists(out) and open(out).read().strip() == folder, 5, what="the shell in " + folder)


def check_open_vty_here(rig):
    mark = rig.mark()
    d = os.path.join(rig.home, "Documents", "vty")
    sub = os.path.join(d, "it's a folder")
    os.makedirs(sub, exist_ok=True)
    open(os.path.join(d, "zed.txt"), "w").close()
    rig.ipc("files", "open", d)
    try:
        rig.wait_probe(PANE + " !== null && Files.windowOpen", True, 8)
        rig.probe("%s.panes[1].go(%s, false, '')" % (PANE, json.dumps(d)))
        rig.wait_probe(PANE + ".panes[1].count", 2, 5)
        rig.settle(1.0)
        right = PANE + ".panes[1]"
        row = lambda n: _spot(rig, "%s.view.itemAtIndex(%d)" % (right, n), 0.3)  # noqa: E731
        assert rig.probe(DOCK + " === null"), "a terminal up before it was asked for"

        # a folder: that folder, the terminal coming up in it
        _vty(rig, row(0), "files-vty-menu")
        _stands_in(rig, sub)
        rig.shot("files-vty-up")
        # up already: a file, and then the bare part, are the folder shown
        _vty(rig, row(1))
        _stands_in(rig, d)
        _vty(rig, row(0))
        _stands_in(rig, sub)
        _vty(rig, _spot(rig, right, 0.5, 0.8))
        _stands_in(rig, d)

        # a program in it: left alone, and said
        rig.type("cat > ~/vty-cat", enter=True)
        rig.wait_probe(DOCK + ".idle()", False, 5)
        _vty(rig, row(0))
        rig.wait_probe("Toasts.toasts.some(t => t.title === 'The VTY is busy')", True, 3)
        rig.settle(0.3)
        assert os.path.getsize(os.path.join(rig.home, "vty-cat")) == 0, "a cd was typed into the program"
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("files", "close")
        rig.wait_probe(PANE + " === null", True, 5)
