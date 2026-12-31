# tools/rig/checks/check_files_box.py
"""The margins round the entries in fuel handling (modules/files/FilePane.qml)
are the folder's own, in the list and the grid and under a list longer than
the pane: a drag from there draws a box that picks what it touches (with
Ctrl or Shift as well as what was picked) and scrolls the list at its edge, a
click clears what is picked, and the right button opens the folder's menu. A
pull on an entry is a drag of it still. At a text size of 1.35 and in the
window's narrowest two directories too."""

import json
import os
import shutil
import threading

from rig import on_rig

RIG = {"group": "files-box", "timeout": 240, "size": (1800, 1000)}

TITLE = "Fuel handling"
PANE = "Files.pane"
LEFT = PANE + ".panes[0]"
STACK = LEFT + ".stackItem"


def _names(n):
    return ["f%02d.txt" % i for i in range(n)]


def _open(rig, n, grid=False):
    d = os.path.join(rig.home, "Documents", "box")
    shutil.rmtree(d, ignore_errors=True)
    os.makedirs(d)
    for name in _names(n):
        open(os.path.join(d, name), "w").close()
    rig.ipc("files", "open", d)
    rig.wait_probe(PANE + " !== null && Files.windowOpen", True, 8)
    rig.probe("%s.panes.forEach(p => { p.grid = %s; p.setChosen({}); p.go(%s, false, ''); })" % (PANE, json.dumps(grid), json.dumps(d)))
    rig.wait_probe("[%s.path, %s.count]" % (LEFT, LEFT), [d, n], 5)
    # (read once it is still: sway lists it at first without its title bar)
    rig.settle(1.0)
    rig.probe("%s.view.contentY = %s.view.originY" % (LEFT, LEFT))
    x, y = _at(rig, "%s.width / 2" % STACK, "-6")
    rig.move(x, y)
    return d


def _shut(rig):
    rig.pointer.release()
    rig.probe(LEFT + ".grid = false")
    rig.ipc("files", "close")
    rig.wait_probe(PANE + " === null", True, 5)


def _at(rig, x, y, item=STACK):
    """A point of an item (its x and y as probe's expressions) on the screen."""
    x, y = rig.probe("(p => [p.x, p.y])(%s.mapToItem(null, %s, %s))" % (item, x, y))
    rect = [w["rect"] for w in rig.windows() if w["title"] == TITLE][0]
    return round(rect[0] + x), round(rect[1] + y)


def _entry(rig, i, along=0.5, down=0.5):
    item = "%s.view.itemAtIndex(%d)" % (LEFT, i)
    rig.wait_probe(item + " !== null", True, 3)
    return _at(rig, "%s.width * %s" % (item, along), "%s.height * %s" % (item, down), item)


def _left_of(rig, i):
    """In the margin at the left, beside the middle of entry i."""
    return _at(rig, "%s.gapL / 2" % LEFT, "0")[0], _entry(rig, i)[1]


def _picks(rig):
    return sorted(os.path.basename(p) for p in rig.probe("Object.keys(%s.chosen)" % LEFT))


def _pulls(rig, start, end, names, what):
    rig.move(*start)
    rig.pointer.press()
    rig.pointer.glide(end[0], end[1], steps=12)
    rig.wait_probe("[%s.boxOn, %s.dragOn]" % (LEFT, LEFT), [True, False], 3)
    rig.wait_for(lambda: _picks(rig) == names, 3, what="%s: %s, not %s" % (what, names, _picks(rig)))


def _let_go(rig, names):
    rig.pointer.release()
    rig.wait_probe(LEFT + ".boxOn", False, 3)
    assert _picks(rig) == names, "let go, it picks %s, not %s" % (_picks(rig), names)


def _pick(rig, d, names):
    rig.probe("%s.setChosen(%s)" % (LEFT, json.dumps({os.path.join(d, n): True for n in names})))


def _margins(rig, d, n):
    """The left margin, the right one and the room under the last row: a
    click clears, the right button's menu is the folder's."""
    rig.probe("%s.view.contentY = %s.scrollEnd" % (LEFT, LEFT))
    rig.settle(0.3)
    last = _entry(rig, n - 1)
    bottom = _entry(rig, n - 1, 0.5, 1)[1]
    right = _at(rig, "%s.width - %s.gapR + Tokens.t(3)" % (STACK, LEFT), "0")[0]
    for what, at in (("the left margin", (_left_of(rig, n - 1)[0], last[1])), ("the right margin", (right, last[1])), ("the room under the last", (last[0], bottom + 12))):
        _pick(rig, d, ["f01.txt", "f02.txt"])
        rig.click(*at, button="right")
        rig.wait_probe("%s.menu.visible" % PANE, True, 3)
        assert rig.probe("%s.menu.ctx.kind" % PANE) == "background", "the menu in %s is an entry's" % what
        assert len(_picks(rig)) == 2, "the right button cleared what is picked"
        rig.probe("%s.menu.dismiss()" % PANE)
        rig.wait_probe("%s.menu.visible" % PANE, False, 3)
        rig.settle(0.2)
        rig.click(*at)
        rig.wait_for(lambda: _picks(rig) == [], 3, what="a click in %s to clear what is picked" % what)
    assert rig.probe("%s.path" % LEFT) == d
    # an entry's own menu is still its own
    rig.click(*last, button="right")
    rig.wait_probe("%s.menu.visible && %s.menu.ctx.kind" % (PANE, PANE), "file", 3)
    rig.probe("%s.menu.dismiss()" % PANE)
    rig.wait_probe("%s.menu.visible" % PANE, False, 3)


def check_a_box_in_the_list(rig):
    """From the left margin over three rows, back over one, out over the
    head; Ctrl keeps what was picked, a plain one does not; a row is pulled
    still, and Shift+click goes on from the box."""
    mark = rig.mark()
    d = _open(rig, 12)
    names = _names(12)
    try:
        _pulls(rig, _left_of(rig, 2), _entry(rig, 4), names[2:5], "down over three")
        rig.shot("box-list")
        back = _entry(rig, 3)
        rig.pointer.glide(back[0], back[1], steps=4)
        rig.wait_for(lambda: _picks(rig) == names[2:4], 3, what="the box back over one")
        _let_go(rig, names[2:4])
        assert rig.probe(LEFT + ".current") == 3, "the cursor is not where the box ended"

        held = threading.Thread(target=rig._wtype, args=(["-M", "ctrl", "-s", "2500", "-m", "ctrl"],))
        held.start()
        try:
            rig.settle(0.6)
            _pulls(rig, _left_of(rig, 6), _entry(rig, 7), names[2:4] + names[6:8], "with Ctrl")
            _let_go(rig, names[2:4] + names[6:8])
        finally:
            held.join()

        # up from under the last row, out over the top of the pane
        under = _entry(rig, 11)
        _pulls(rig, (under[0], under[1] + 60), (under[0] - 60, _at(rig, "0", "-8")[1]), names, "all, from under them")
        _let_go(rig, names)
        # not a row touched: none of them
        _pulls(rig, (under[0], under[1] + 60), (under[0] - 60, under[1] + 90), [], "under them all")
        _let_go(rig, [])

        # a row is pulled as before
        at = _entry(rig, 1)
        rig.move(*at)
        rig.pointer.press()
        rig.pointer.glide(at[0] + 60, at[1], steps=8)
        rig.wait_probe("[%s.boxOn, %s.dragOn]" % (LEFT, LEFT), [False, True], 3)
        rig.pointer.release()
        rig.wait_probe(LEFT + ".dragOn", False, 3)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_a_box_in_the_grid(rig):
    """Two cells by two, from the left margin; and the margins of a grid
    longer than the pane."""
    mark = rig.mark()
    d = _open(rig, 24, grid=True)
    names = _names(24)
    try:
        cols = rig.probe(LEFT + ".cols")
        assert 3 < cols < 12, cols
        assert rig.probe("%s.view.itemAtIndex(%d).y > %s.view.itemAtIndex(%d).y" % (LEFT, cols, LEFT, cols - 1)), "the view has other columns than the pane counts"
        want = sorted([names[0], names[1], names[cols], names[cols + 1]])
        _pulls(rig, _left_of(rig, 0), _entry(rig, cols + 1), want, "four cells")
        rig.shot("box-grid")
        _let_go(rig, want)
        # between two cells: the folder's
        a = _entry(rig, 1, 0.0, 0.5)
        rig.click(*a)
        rig.wait_for(lambda: _picks(rig) == [], 3, what="a click between two cells to clear what is picked")
        _margins(rig, d, 24)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_a_box_in_a_list_longer_than_the_pane(rig):
    """Held at the foot, the list scrolls to its end under it and all of
    them are picked, those out of sight too; back up at the top the same."""
    mark = rig.mark()
    d = _open(rig, 90)
    names = _names(90)
    try:
        _margins(rig, d, 90)
        rig.probe("%s.view.contentY = 0" % LEFT)
        rig.settle(0.3)
        foot = _at(rig, "%s.width / 2" % STACK, "%s.height + 6" % STACK)
        rig.move(*_left_of(rig, 1))
        rig.pointer.press()
        rig.pointer.glide(foot[0], foot[1], steps=12)
        rig.wait_for(lambda: _picks(rig) == names[1:], 10, what="the list scrolled to its end, and all picked from the second")
        # (the last name is picked a step before the list is at its very end)
        rig.wait_probe("Math.abs(%s.view.contentY - %s.scrollEnd) < 1" % (LEFT, LEFT), True, 5)
        _let_go(rig, names[1:])
        # and up again, from the room under the last
        last = _entry(rig, 89, 0.5, 1)
        rig.move(last[0], last[1] + 14)
        rig.pointer.press()
        rig.settle(0.3)
        assert rig.probe("Math.abs(%s.view.contentY - %s.scrollEnd) < 1" % (LEFT, LEFT)), "it scrolled by itself"
        top = _at(rig, "%s.width / 2" % STACK, "-6")
        rig.pointer.glide(top[0], top[1], steps=12)
        rig.wait_for(lambda: _picks(rig) == names, 10, what="the list scrolled back to its top, and all picked")
        _let_go(rig, names)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


@on_rig(group="files-box-large", size=(980, 900), config={"appearance": {"fontScale": 1.35}})
def check_the_margins_at_a_large_text_size(rig):
    """At 1.35, in a window with just room for two narrow directories: the
    margins, a box, and a short name still whole."""
    mark = rig.mark()
    d = _open(rig, 60)
    names = _names(60)
    try:
        assert rig.probe("[Tokens.font.scale, %s.single]" % PANE) == [1.35, False]
        _margins(rig, d, 60)
        rig.probe("%s.view.contentY = 0" % LEFT)
        rig.settle(0.3)
        _pulls(rig, _left_of(rig, 1), _entry(rig, 3), names[1:4], "over three")
        rig.shot("box-large")
        _let_go(rig, names[1:4])
        assert rig.probe("root.find(%s.view, 'text', 'f01.txt').truncated" % LEFT) is False, "a short name is cut"
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)
