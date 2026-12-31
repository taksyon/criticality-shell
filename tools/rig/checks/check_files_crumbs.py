# tools/rig/checks/check_files_crumbs.py
"""Fuel handling's drags onto the path (modules/files/PathBar.qml): what is
pulled out of a directory onto a folder of the path along its top, its own
directory's or the other one's, lights that crumb and is moved into that
folder (home, by the ~), and Ctrl+Z has it back; Ctrl as it is let go
copies. The crumb of the folder it is in already takes nothing, nor does
that of a folder carried or of one inside it. It sounds as any drop in the
file manager does (files-drop), and holds at a text size of 1.35."""

import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_files_carry as carry  # noqa: E402
import check_sounds as sounds  # noqa: E402

RIG = {"group": "files-crumbs", "timeout": 240, "size": (1800, 1000)}

PANE = carry.PANE
LEFT, RIGHT = carry.LEFT, carry.RIGHT


def _open(rig):
    """The left directory three folders down (bin/inner, with a file and a
    folder in it), the right one at the top of the tree."""
    d = carry._open(rig)
    inner = os.path.join(d, "bin", "inner")
    os.mkdir(os.path.join(inner, "sub"))
    with open(os.path.join(inner, "deep.txt"), "w") as f:
        f.write("deep")
    carry._go(rig, LEFT, inner, 2)
    carry._go(rig, RIGHT, d, 6)
    rig.settle(0.3)
    return d


def _drops(pane):
    return "root.find(%s, 'objectName', 'filesCrumbDrops')" % pane


def _crumb(rig, pane, path, along=0.5):
    item = "%s.crumbOf(%s)" % (_drops(pane), json.dumps(path))
    rig.wait_probe(item + " !== null", True, 5)
    return carry._in(rig, item, along, 0.5)


def _lit(rig, pane):
    """The folder of the path that is lit, and whether its crumb says so."""
    into, shown = rig.probe("(d => [d.into, d.into === '' ? false : d.crumbOf(d.into).isAimed])(%s)" % _drops(pane))
    assert shown == (into != ""), "the crumb of %r is not lit" % into
    return into


def _pull(rig, start, end, lights, pane):
    """Pressed and pulled onto the path, not let go: what lights is `lights`,
    and the ghost says where it would go."""
    rig.move(*start)
    rig.pointer.press()
    rig.pointer.glide(end[0], end[1], steps=14)
    rig.move(end[0] + 1, end[1])
    rig.wait_probe(PANE + ".panes.some(p => p.dragOn)", True, 3)
    rig.wait_for(lambda: _lit(rig, pane) == lights, 3, what="the crumb lit to be %r, not %r" % (lights, _lit(rig, pane)))


def _nothing(rig, jobs):
    rig.settle(0.4)
    assert rig.probe("Files.ops.log.length") == jobs, "a job was run"
    assert rig.probe("[%s.into, %s.into]" % (_drops(LEFT), _drops(RIGHT))) == ["", ""], "a crumb is still lit"


def check_onto_a_folder_of_the_path(rig):
    """Out of bin/inner: onto its own crumb nothing; onto the tree's, moved
    there and undone; onto the ~, home; with Ctrl, a copy."""
    mark = rig.mark()
    before = rig.read_config().get("sounds")
    d = _open(rig)
    inner = os.path.join(d, "bin", "inner")
    deep = os.path.join(inner, "deep.txt")
    try:
        sounds._ready(rig)
        jobs = rig.probe("Files.ops.log.length")
        # where it is already
        _pull(rig, carry._row(rig, LEFT, deep), _crumb(rig, LEFT, inner), "", LEFT)
        carry._let_go(rig)
        _nothing(rig, jobs)
        sounds._expect(rig, [], "let go on the folder it is in", 0.3)

        _pull(rig, carry._row(rig, LEFT, deep), _crumb(rig, LEFT, d), d, LEFT)
        assert rig.probe(PANE + ".panes.some(p => p.dragOn)") is True
        rig.shot("crumb-lit")
        sounds._clear(rig)
        carry._let_go(rig)
        carry._there(rig, d, ["deep.txt"], ["bin/inner/deep.txt"])
        sounds._expect(rig, ["files-drop"], "let go on a folder of the path", 0.5)
        assert _lit(rig, LEFT) == "", "the crumb stays lit"
        rig.wait_probe(LEFT + ".count", 1, 3)
        carry._undo(rig, d, ["bin/inner/deep.txt"], ["deep.txt"])
        rig.wait_probe(LEFT + ".count", 2, 3)

        # the order's own case: up to the ~
        _pull(rig, carry._row(rig, LEFT, deep), _crumb(rig, LEFT, rig.home), rig.home, LEFT)
        carry._let_go(rig)
        rig.wait_for(lambda: os.path.exists(os.path.join(rig.home, "deep.txt")) and not os.path.exists(deep), 5, what="deep.txt in home")
        carry._undo(rig, d, ["bin/inner/deep.txt"], [])
        assert not os.path.exists(os.path.join(rig.home, "deep.txt")), "the undo left it in home"
        rig.wait_probe(LEFT + ".count", 2, 3)

        # Ctrl: a copy. A folder with a file, picked together
        sub = os.path.join(inner, "sub")
        rig.probe("%s.setChosen({%s: true, %s: true})" % (LEFT, json.dumps(deep), json.dumps(sub)))
        _pull(rig, carry._row(rig, LEFT, deep), _crumb(rig, LEFT, os.path.join(d, "bin")), os.path.join(d, "bin"), LEFT)
        carry._let_go_with(rig, "ctrl")
        carry._there(rig, d, ["bin/deep.txt", "bin/sub", "bin/inner/deep.txt", "bin/inner/sub"])
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        carry._shut(rig)
        if before is not None:
            rig.write_config({"sounds": before})


def check_from_the_other_directory(rig):
    """Out of the right directory onto the left one's path: a folder onto
    its own crumb or one inside it, and a file onto the folder it is in:
    nothing; a file onto a folder further down: moved."""
    mark = rig.mark()
    d = _open(rig)
    p = lambda n: os.path.join(d, n)  # noqa: E731
    try:
        jobs = rig.probe("Files.ops.log.length")
        for what, start, crumb in (("a folder onto itself", p("bin"), p("bin")), ("a folder onto one inside it", p("bin"), p("bin/inner")),
                                   ("a file onto the folder it is in", p("a.txt"), d)):
            _pull(rig, carry._row(rig, RIGHT, start), _crumb(rig, LEFT, crumb), "", LEFT)
            carry._let_go(rig)
            _nothing(rig, jobs)
        _pull(rig, carry._row(rig, RIGHT, p("a.txt")), _crumb(rig, LEFT, p("bin/inner")), p("bin/inner"), LEFT)
        carry._let_go(rig)
        carry._there(rig, d, ["bin/inner/a.txt"], ["a.txt"])
        rig.wait_probe("[%s.count, %s.count]" % (LEFT, RIGHT), [3, 5], 3)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        carry._shut(rig)


def check_at_a_large_text_size(rig):
    """At 1.35 the crumbs are wider and the bar is not: the crumb under the
    pointer is still the one that lights and takes it."""
    mark = rig.mark()
    rig.write_config({"appearance": {"fontScale": 1.35}})
    rig.wait_probe("Tokens.font.scale", 1.35, 15)
    d = None
    try:
        d = _open(rig)
        deep = os.path.join(d, "bin", "inner", "deep.txt")
        _pull(rig, carry._row(rig, LEFT, deep), _crumb(rig, LEFT, os.path.join(d, "bin")), os.path.join(d, "bin"), LEFT)
        # along the path with it still held: each crumb in its turn
        for crumb in (os.path.dirname(d), d):
            at = _crumb(rig, LEFT, crumb)
            rig.pointer.glide(at[0], at[1], steps=6)
            rig.wait_for(lambda: _lit(rig, LEFT) == crumb, 3, what="the crumb of %s lit" % crumb)
        rig.shot("crumb-lit-135")
        carry._let_go(rig)
        carry._there(rig, d, ["deep.txt"], ["bin/inner/deep.txt"])
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        if d is not None:
            carry._shut(rig)
        rig.write_config({"appearance": {"fontScale": 1}})
        rig.wait_probe("Tokens.font.scale", 1, 15)
