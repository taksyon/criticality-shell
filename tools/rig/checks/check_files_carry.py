# tools/rig/checks/check_files_carry.py
"""Fuel handling's drags into a folder (modules/files/FilePane.qml): what is
pulled onto a folder's row, of its own directory or the other one, in the
list, the grid and a search's results, lights that folder and is moved into
it, and Ctrl+Z has it back; Ctrl as it is let go copies. A folder does not
take itself, one inside it or what is in it already, a file takes nothing,
a name taken asks. On the bare part of the other directory it is a copy
still, or a move with Shift. What is let go where it is taken sounds as a
short click of its own (files-drop), not as a panel's stroke."""

import json
import os
import shutil
import sys
import threading

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_sounds as sounds  # noqa: E402

RIG = {"group": "files-carry", "timeout": 240, "size": (1800, 1000)}

TITLE = "Fuel handling"
PANE = "Files.pane"
LEFT, RIGHT = PANE + ".panes[0]", PANE + ".panes[1]"


def _tree(rig):
    d = os.path.join(rig.home, "Documents", "carry")
    shutil.rmtree(d, ignore_errors=True)
    for sub in ("bin/inner", "box", "out"):
        os.makedirs(os.path.join(d, sub))
    for n in ("a.txt", "b.txt", "c.txt"):
        with open(os.path.join(d, n), "w") as f:
            f.write(n)
    return d


def _go(rig, pane, path, count):
    rig.probe("%s.go(%s, false, '')" % (pane, json.dumps(path)))
    rig.wait_probe("[%s.path, %s.count, %s.model.status]" % (pane, pane, pane), [path, count, "ready"], 5)


def _open(rig, right="out"):
    d = _tree(rig)
    rig.ipc("files", "open", d)
    rig.wait_probe(PANE + " !== null && Files.windowOpen", True, 8)
    rig.probe(PANE + ".panes.forEach(p => { p.grid = false; p.setChosen({}); })")
    _go(rig, LEFT, d, 6)
    _go(rig, RIGHT, os.path.join(d, right), 0)
    # (read once it is still: sway lists it at first without its title bar)
    rig.settle(1.0)
    rig.click(*_in(rig, LEFT, 0.5, 0.8))
    rig.wait_probe(PANE + ".activeSide", 0, 5)
    return d


def _shut(rig):
    rig.pointer.release()
    rig.ipc("files", "close")
    rig.wait_probe(PANE + " === null", True, 5)


def _in(rig, item, along, down):
    """A point of an item (a probe's expression) on the screen."""
    x, y = rig.probe("(i => { const p = i.mapToItem(null, i.width * %s, i.height * %s); return [p.x, p.y]; })(%s)" % (along, down, item))
    rect = [w["rect"] for w in rig.windows() if w["title"] == TITLE][0]
    return round(rect[0] + x), round(rect[1] + y)


def _row(rig, pane, path, along=0.4):
    item = "%s.view.itemAtIndex(%s.indexOfPath(%s))" % (pane, pane, json.dumps(path))
    rig.wait_probe(item + " !== null", True, 5)
    return _in(rig, item, along, 0.5)


def _into(rig, pane):
    return rig.probe("root.find(%s, 'objectName', 'filesDrops').into" % pane)


def _pull(rig, start, end, lights, pane):
    """Pressed and pulled there, not let go: what lights is `lights`."""
    rig.move(*start)
    rig.pointer.press()
    rig.pointer.glide(end[0], end[1], steps=14)
    # (the last movement is read, not only the one before)
    rig.move(end[0] + 1, end[1])
    rig.wait_probe(PANE + ".panes.some(p => p.dragOn)", True, 3)
    rig.wait_for(lambda: _into(rig, pane) == lights, 3, what="what is lit to be %r, not %r" % (lights, _into(rig, pane)))


def _let_go(rig):
    rig.pointer.release()
    rig.wait_probe(PANE + ".panes.some(p => p.dragOn)", False, 3)


def _let_go_with(rig, mod, still=False):
    """Let go with a key held: `still`, with the pointer at rest since before
    it went down (the key itself is heard), else after a movement (which says
    what is held)."""
    key = {"shift": "Shift_L", "ctrl": "Control_L"}[mod]
    held = threading.Thread(target=rig._wtype, args=(["-P", key, "-s", "1500", "-p", key] if still else ["-M", mod, "-s", "1500", "-m", mod],))
    held.start()
    try:
        rig.settle(0.6)
        if not still:
            rig.move(rig.pointer.pos[0] + 2, rig.pointer.pos[1])
        _let_go(rig)
    finally:
        held.join()


def _there(rig, d, there, gone=()):
    """These names are under d, and those are not, and no job is running."""
    def settled():
        return (all(os.path.lexists(os.path.join(d, n)) for n in there) and not any(os.path.lexists(os.path.join(d, n)) for n in gone)
                and rig.probe("Files.busy") == "")
    rig.wait_for(settled, 5, what="%s there and %s gone: %s" % (list(there), list(gone), sorted(os.path.relpath(os.path.join(w, n), d) for w, ds, fs in os.walk(d) for n in ds + fs)))


def _undo(rig, d, there, gone):
    rig.wait_probe("Files.ops.undoWords !== ''", True, 3)
    rig.key_until("ctrl+z", lambda: rig.probe("Files.ops.undoWords") == "", what="Ctrl+Z")
    _there(rig, d, there, gone)


def _stays(rig, d):
    """Nothing came of it."""
    rig.settle(0.4)
    _there(rig, d, ("a.txt", "b.txt", "c.txt", "bin/inner", "box", "out"))
    assert rig.probe("[Files.ops.undoWords, Files.ops.log.length]") == ["", 0], "a job was run"


def check_onto_a_folder_of_the_same_pane(rig):
    """The list: a file, and a folder with a file picked beside it, moved
    into a folder and undone; first what must not be: onto itself, onto one
    of those picked, a file, the bare part."""
    mark = rig.mark()
    d = _open(rig)
    p = lambda n: os.path.join(d, n)  # noqa: E731
    try:
        for what, target in (("itself", p("bin")), ("a file", p("a.txt"))):
            _pull(rig, _row(rig, LEFT, p("bin")), _row(rig, LEFT, target, 0.45), "", LEFT)
            _let_go(rig)
            _stays(rig, d)
        _pull(rig, _row(rig, LEFT, p("a.txt")), _in(rig, LEFT, 0.5, 0.8), "", LEFT)
        _let_go(rig)
        _stays(rig, d)

        _pull(rig, _row(rig, LEFT, p("a.txt")), _row(rig, LEFT, p("box")), p("box"), LEFT)
        rig.shot("carry-list")
        _let_go(rig)
        _there(rig, d, ["box/a.txt"], ["a.txt"])
        rig.wait_probe(LEFT + ".count", 5, 3)
        _undo(rig, d, ["a.txt"], ["box/a.txt"])
        rig.wait_probe("[%s.count, %s.currentPath]" % (LEFT, LEFT), [6, p("a.txt")], 3)

        # what is picked, by one of them; one of them takes none of it
        rig.probe("%s.setChosen({%s: true, %s: true})" % (LEFT, json.dumps(p("bin")), json.dumps(p("c.txt"))))
        _pull(rig, _row(rig, LEFT, p("c.txt")), _row(rig, LEFT, p("bin")), "", LEFT)
        box = _row(rig, LEFT, p("box"))
        rig.pointer.glide(box[0], box[1], steps=6)
        rig.wait_for(lambda: _into(rig, LEFT) == p("box"), 3, what="the box lit")
        _let_go(rig)
        _there(rig, d, ["box/c.txt", "box/bin/inner"], ["c.txt", "bin"])
        _undo(rig, d, ["c.txt", "bin/inner"], ["box/c.txt", "box/bin"])
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_onto_a_folder_in_the_grid(rig):
    mark = rig.mark()
    d = _open(rig)
    try:
        rig.probe(LEFT + ".grid = true")
        rig.settle(0.4)
        box, b = os.path.join(d, "box"), os.path.join(d, "b.txt")
        _pull(rig, _row(rig, LEFT, b, 0.5), _row(rig, LEFT, box, 0.5), box, LEFT)
        rig.shot("carry-grid")
        _let_go(rig)
        _there(rig, d, ["box/b.txt"], ["b.txt"])
        _undo(rig, d, ["b.txt"], ["box/b.txt"])
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe(LEFT + ".grid = false")
        _shut(rig)


def check_onto_the_other_pane(rig):
    """A folder of it: moved, or copied with Ctrl. Its bare part: copied, or
    moved with Shift. A folder pulled onto one inside it: nothing."""
    mark = rig.mark()
    d = _open(rig)
    p = lambda n: os.path.join(d, n)  # noqa: E731
    try:
        bare = _in(rig, RIGHT, 0.5, 0.8)
        _pull(rig, _row(rig, LEFT, p("a.txt")), bare, "", RIGHT)
        _let_go(rig)
        _there(rig, d, ["a.txt", "out/a.txt"])
        _pull(rig, _row(rig, LEFT, p("b.txt")), bare, "", RIGHT)
        _let_go_with(rig, "shift")
        _there(rig, d, ["out/b.txt"], ["b.txt"])
        _undo(rig, d, ["b.txt"], ["out/b.txt"])
        _pull(rig, _row(rig, LEFT, p("c.txt")), bare, "", RIGHT)
        _let_go_with(rig, "shift", still=True)
        _there(rig, d, ["out/c.txt"], ["c.txt"])
        _undo(rig, d, ["c.txt"], ["out/c.txt"])

        # the other pane on the same folder
        os.unlink(p("out/a.txt"))
        _go(rig, RIGHT, d, 6)
        rig.settle(0.3)
        _pull(rig, _row(rig, LEFT, p("a.txt")), _row(rig, RIGHT, p("box")), p("box"), RIGHT)
        _let_go_with(rig, "ctrl")
        _there(rig, d, ["a.txt", "box/a.txt"])
        # a name taken there: asked, and Escape leaves both
        _pull(rig, _row(rig, LEFT, p("a.txt")), _row(rig, RIGHT, p("box")), p("box"), RIGHT)
        _let_go(rig)
        rig.wait_probe("Files.ops.question.id !== undefined", True, 5)
        rig.key_until("Escape", lambda: rig.probe("Files.ops.question.id === undefined"), what="Escape at the question")
        _there(rig, d, ["a.txt", "box/a.txt"])
        _pull(rig, _row(rig, LEFT, p("b.txt")), _row(rig, RIGHT, p("box")), p("box"), RIGHT)
        _let_go(rig)
        _there(rig, d, ["box/b.txt"], ["b.txt"])
        _undo(rig, d, ["b.txt"], ["box/b.txt"])

        # inside what is carried
        _go(rig, RIGHT, p("bin"), 1)
        rig.settle(0.3)
        jobs = rig.probe("Files.ops.log.length")
        _pull(rig, _row(rig, LEFT, p("bin")), _row(rig, RIGHT, p("bin/inner")), "", RIGHT)
        _let_go(rig)
        rig.settle(0.4)
        assert rig.probe("Files.ops.log.length") == jobs, "a folder was sent into one of its own"
        # and what is in it already is not moved there (which would cost the undo)
        _go(rig, RIGHT, os.path.dirname(d), len([n for n in os.listdir(os.path.dirname(d)) if not n.startswith(".")]))
        rig.settle(0.3)
        _pull(rig, _row(rig, LEFT, p("b.txt")), _row(rig, RIGHT, d), "", RIGHT)
        _let_go(rig)
        rig.settle(0.4)
        assert rig.probe("Files.ops.log.length") == jobs, "a file was moved to where it is"
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_among_what_a_search_found(rig):
    """A result onto a folder found: moved, and shown where it is now."""
    mark = rig.mark()
    d = _open(rig)
    p = lambda n: os.path.join(d, n)  # noqa: E731
    try:
        rig.probe("(p => { p.startSearch(true); p.search = 'b'; })(%s)" % LEFT)
        # b.txt, bin, box
        rig.wait_probe("[%s.count, %s.searching]" % (LEFT, LEFT), [3, False], 5)
        rig.settle(0.3)
        _pull(rig, _row(rig, LEFT, p("b.txt")), _row(rig, LEFT, p("box")), p("box"), LEFT)
        _let_go(rig)
        _there(rig, d, ["box/b.txt"], ["b.txt"])
        rig.wait_probe("%s.indexOfPath(%s) >= 0" % (LEFT, json.dumps(p("box/b.txt"))), True, 3)
        _undo(rig, d, ["b.txt"], ["box/b.txt"])
        rig.wait_probe("%s.indexOfPath(%s) >= 0" % (LEFT, json.dumps(p("b.txt"))), True, 3)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe(LEFT + ".endSearch()")
        _shut(rig)


def check_a_long_list_scrolls_under_a_drag(rig):
    """Held at the foot of a list longer than the pane, it scrolls to the
    folder further down; a pull that only starts there does not."""
    mark = rig.mark()
    d = _open(rig)
    try:
        for i in range(60):
            os.mkdir(os.path.join(d, "f%02d" % i))
        rig.wait_probe(LEFT + ".count", 66, 5)
        rig.settle(0.3)
        stack = LEFT + ".stackItem"
        _pull(rig, _row(rig, LEFT, os.path.join(d, "bin")), _in(rig, stack, 0.4, 0.5), _into_at(rig, d, stack), LEFT)
        rig.settle(0.3)
        assert rig.probe(LEFT + ".view.contentY") == 0, "it scrolled away from the edge"
        foot = _in(rig, stack, 0.4, 0.985)
        rig.pointer.glide(foot[0], foot[1], steps=8)
        rig.wait_probe("%s.view.contentY > 200" % LEFT, True, 5)
        rig.wait_probe("Math.abs(%s.view.contentY - %s.scrollEnd) < 1" % (LEFT, LEFT), True, 8)
        # what is under it now is what is lit, though it has not moved
        rig.wait_for(lambda: _into(rig, LEFT) == "" or os.path.dirname(_into(rig, LEFT)) == d, 2, what="the row it is over")
        bare = _in(rig, LEFT, 0.5, 0.01)
        rig.pointer.glide(bare[0], bare[1], steps=8)
        _let_go(rig)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_a_drop_is_a_click(rig):
    """Let go on a folder, and on the bare part of the other directory: the
    file manager's own short sound each time, once; let go where nothing
    takes it: none."""
    before = rig.read_config().get("sounds")
    d = _open(rig)
    p = lambda n: os.path.join(d, n)  # noqa: E731
    try:
        sounds._ready(rig)
        _pull(rig, _row(rig, LEFT, p("a.txt")), _row(rig, LEFT, p("box")), p("box"), LEFT)
        sounds._clear(rig)
        _let_go(rig)
        _there(rig, d, ["box/a.txt"], ["a.txt"])
        sounds._expect(rig, ["files-drop"], "let go on a folder", 0.5)
        _pull(rig, _row(rig, LEFT, p("b.txt")), _in(rig, RIGHT, 0.5, 0.8), "", RIGHT)
        sounds._clear(rig)
        _let_go(rig)
        _there(rig, d, ["b.txt", "out/b.txt"])
        sounds._expect(rig, ["files-drop"], "let go on the other directory", 0.5)
        _pull(rig, _row(rig, LEFT, p("c.txt")), _in(rig, LEFT, 0.5, 0.8), "", LEFT)
        sounds._clear(rig)
        _let_go(rig)
        sounds._expect(rig, [], "let go where nothing takes it", 0.5)
    finally:
        _shut(rig)
        if before is not None:
            rig.write_config({"sounds": before})


def _into_at(rig, d, stack):
    """The folder in the middle of the pane."""
    return rig.probe("(p => p.rowAt(p.indexAtPoint(p.stackItem.width * 0.4, p.stackItem.height * 0.5)).path)(%s)" % LEFT)
