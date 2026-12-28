# tools/rig/checks/check_files_focus.py
"""Which part of fuel handling has the keys: a press anywhere in a directory
makes it the one they go to, and does what it does besides."""

import json
import os

RIG = {"group": "files-focus", "timeout": 240, "size": (1800, 1000)}

TITLE = "Fuel handling"
PANE = "Files.pane"
NAMES = ("ant.txt", "bee.txt", "cat.txt")


def _folder(rig):
    d = os.path.join(rig.home, "Documents", "focus")
    os.makedirs(os.path.join(d, "sub"), exist_ok=True)
    for n in NAMES:
        open(os.path.join(d, n), "w").close()
    return d


def _open(rig):
    """The window up, both panes on a folder of four."""
    d = _folder(rig)
    rig.ipc("files", "open", d)
    rig.wait_probe(PANE + " !== null && Files.windowOpen", True, 8)
    rig.probe("%s.panes.forEach(p => { p.go(%s, false, ''); p.setCurrent(0); })" % (PANE, json.dumps(d)))
    rig.wait_probe(PANE + ".panes.map(p => p.count)", [4, 4], 5)
    # (read once it is still: sway lists it at first without its title bar)
    rig.settle(1.0)
    rig.click(*_in(rig, 0, 0.5, 0.7))
    rig.wait_probe(PANE + ".activeSide", 0, 5)
    return d


def _shut(rig):
    rig.ipc("files", "close")
    rig.wait_probe(PANE + " === null", True, 5)


def _win(rig):
    return [w["rect"] for w in rig.windows() if w["title"] == TITLE][0]


def _spot(rig, item, along=0.5, down=0.5):
    """A point of an item (a probe's expression) on the screen."""
    x, y = rig.probe("(i => { const p = i.mapToItem(null, i.width * %s, i.height * %s); return [p.x, p.y]; })(%s)" % (along, down, item))
    rect = _win(rig)
    return round(rect[0] + x), round(rect[1] + y)


def _in(rig, side, along, down):
    return _spot(rig, "%s.panes[%d]" % (PANE, side), along, down)


def _keys_go(rig, side):
    """What is typed goes to that directory: End, and its cursor is on the
    last row (and the other's stays)."""
    rig.probe("%s.panes.forEach(p => p.setCurrent(0))" % PANE)
    rig.key("End")
    rig.wait_probe(PANE + ".panes.map(p => p.current)", [0, 3] if side else [3, 0], 3)
    assert rig.probe(PANE + ".activeSide") == side


def check_a_press_anywhere_gives_a_directory_the_keys(rig):
    """With the pointer resting in it and the keys moved on by Tab, a press
    on the edge over the path, on a column's head, at the foot and on the
    bare part under the rows gives them back; the head still sorts."""
    mark = rig.mark()
    _open(rig)
    try:
        right = PANE + ".panes[1]"
        size = "root.find(%s, 'key', 'size')" % right
        for what, at in (("the edge over the path", _in(rig, 1, 0.5, 0.004)), ("the foot", _in(rig, 1, 0.5, 0.99)),
                         ("the head of the sizes", _spot(rig, size)), ("under the rows", _in(rig, 1, 0.5, 0.8))):
            rig.move(*at)
            rig.settle(0.2)
            if rig.probe(PANE + ".activeSide") == 1:
                rig.key("Tab")
            rig.wait_probe(PANE + ".activeSide", 0, 3)
            _keys_go(rig, 0)
            rig.click(*at)
            rig.wait_for(lambda: rig.probe(PANE + ".activeSide") == 1, 3, what="the keys, after a press on " + what)
            _keys_go(rig, 1)
        assert rig.probe(right + ".sortBy") == "size", "the head no longer sorts"
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)
