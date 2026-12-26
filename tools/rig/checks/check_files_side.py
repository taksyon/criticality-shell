# tools/rig/checks/check_files_side.py
"""The side bar of the file manager and of the file picker: its edge is
dragged to a width that is kept, held between limits, and a double click
puts it back."""

import json
import os

RIG = {"group": "files-side", "timeout": 150, "size": (1800, 1000)}

TITLE = "Fuel handling"
PANE = "Files.pane"
SIDE = PANE + ".placesView.width"


def _rect(rig, title=TITLE):
    def read():
        found = [w["rect"] for w in rig.windows() if w["title"] == title]
        return found[0] if found else None

    return rig.wait_for(read, 8, what="the window " + title)


def _at(rig, key, value, top=PANE, title=TITLE):
    at = rig.wait_for(lambda: rig.spot(key, value, top=top), 5, what=value)
    rect = _rect(rig, title)
    return (round(rect[0] + at[0]), round(rect[1] + at[1]))


def _open(rig, d=""):
    rig.ipc("files", "open", d or rig.home)
    rig.wait_probe(PANE + " !== null && Files.windowOpen", True, 8)
    rig.settle(1.0)
    rect = _rect(rig)
    rig.click(rect[0] + rect[2] // 2, rect[1] + rect[3] * 3 // 4)
    rig.settle(0.3)


def _shut(rig):
    rig.ipc("files", "close")
    rig.wait_probe(PANE + " === null", True, 5)


def _saved(rig):
    with open(os.path.join(rig.state_dir, "files.json")) as f:
        return json.load(f)


def _pull(rig, by, **where):
    x, y = _at(rig, "objectName", "filesSideEdge", **where)
    rig.drag((x, y), (x + by, y))


def _twice(rig, x, y):
    # (clear of the press the drag before it began with: two presses in
    # the time of a double click would be one already)
    rig.settle(0.6)
    rig.move(x, y)
    for _ in range(2):
        rig.pointer.click(hold=0.03)


def check_side_bar_is_dragged_and_kept(rig):
    """The edge pulled 110 px makes the places 110 px wider, and they are
    so when the window comes back; pulled far either way they stop at their
    limits, the panes with room left; a double click is the first width
    again."""
    mark = rig.mark()
    _open(rig)
    try:
        first = rig.probe(SIDE)
        _pull(rig, 110)
        rig.wait_probe("Math.abs(%s - %s) < 3" % (SIDE, first + 110), True, 3)
        wide = rig.probe(SIDE)
        rig.wait_for(lambda: abs(_saved(rig)["side"] - first - 112) < 4, 5, what="the width in files.json")
        # (a folder visited after does not lose it)
        rig.probe("%s.here.go('/tmp', false, '')" % PANE)
        rig.wait_for(lambda: "/tmp" in _saved(rig)["recent"], 5, what="the folder in files.json")
        assert _saved(rig)["side"] > first, _saved(rig)
        _shut(rig)
        _open(rig)
        assert abs(rig.probe(SIDE) - wide) < 1, "came back %s wide, not %s" % (rig.probe(SIDE), wide)
        _pull(rig, 1200)
        rig.wait_probe(SIDE + " <= Tokens.t(480) && %s > Tokens.t(400)" % SIDE, True, 3)
        assert rig.probe(PANE + ".panes.every(p => p.width >= Tokens.t(300))"), "a pane has no room left"
        _pull(rig, -1200)
        rig.wait_probe("Math.abs(%s - Tokens.t(140)) < 4" % SIDE, True, 3)
        _twice(rig, *_at(rig, "objectName", "filesSideEdge"))
        rig.wait_probe(SIDE, first, 3)
        rig.wait_for(lambda: _saved(rig)["side"] == 0, 5, what="the width gone from files.json")
        # as wide as it goes, in a window that has less room: it gives way
        _pull(rig, 1200)
        rig.wait_probe(SIDE + " > Tokens.t(400)", True, 3)
        rig.probe("(p => { p.anchors.fill = undefined; p.width = Tokens.t(1010); return 0; })(%s)" % PANE)
        rig.wait_probe(PANE + ".panes.every(p => p.width >= Tokens.t(290)) && !%s.slim" % PANE, True, 3)
        rig.probe("%s.width = Tokens.t(900)" % PANE)
        rig.wait_probe(SIDE + " < Tokens.t(50)", True, 3)
        assert rig.spot("objectName", "filesSideEdge", top=PANE) is None, "icons, and an edge to drag still"
        rig.probe("Files.keepSide(0)")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_picker_side_bar_too(rig):
    """The picker's is dragged as well, to a width of its own, there again
    at the next request."""
    mark = rig.mark()
    title = "File picker"
    top = "(Zoom.open['%s']?.zoomStage ?? null)" % title
    pane = "root.find(%s, 'objectName', 'pickerPane')" % top
    side = pane + ".win.here.x"
    try:
        for turn in (0, 1):
            ticket = rig.probe("FilePicker.ask({caller: 'rig-side', folder: %s}, a => 0)" % json.dumps(rig.home))
            rig.wait_probe("%s?.model.status ?? ''" % pane, "ready", 10)
            rig.settle(0.8)
            if turn == 0:
                first = rig.probe(side)
                _pull(rig, 80, top=top, title=title)
                rig.wait_probe("Math.abs(%s - %s) < 3" % (side, first + 80), True, 3)
            else:
                assert abs(rig.probe(side) - first - 80) < 3, "the width was not kept"
                assert rig.probe("Files.view.side ?? 0") == 0, "the file manager's moved with it"
            rig.probe("FilePicker.cancel(%d)" % ticket)
            rig.wait_for(lambda: not [w for w in rig.windows() if w["title"] == title], 8, what="the picker to go")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("FilePicker.requests.forEach(r => r.cancel())")
