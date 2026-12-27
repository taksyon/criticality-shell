# tools/rig/checks/check_editor_edges.py
"""The edge of the editor's file tree dragged (EditorPane's splitter): the
edge is at the pointer at every step, the tabs beside it laid out once a
step, while no open file's text is laid out again (CodeBuffer.laidWidth)
until the edge is let go of, and then only the ones shown; a file behind
another tab is laid out when it is shown. The width is kept in the session
once, at the end. Counted, not timed: what made the drag slow is every
open file wrapped again, twice a step on the way to a wider tree."""

import os
import time

RIG = {"group": "editor-edges", "timeout": 150, "config": {"editor": {"wrap": True}}}

PANE = "Procedures.pane"
TREE = "root.find(%s, 'objectName', 'editorTree')" % PANE
STATUS = "root.find(%s, 'objectName', 'editorStatus')" % PANE
STEPS = 8
STEP = 10


def _count(rig, name, item):
    """How often `item` changes width, from now on: an expression."""
    made = "root.made.find(o => o.objectName === 'edge-%s')" % name
    rig.probe("(t => { const c = %s ?? root.make('import QtQuick\\nConnections { objectName: \"edge-%s\"; property int changes: 0;"
              " function onWidthChanged() { changes++; } }'); c.target = t; c.changes = 0; return true; })(%s)" % (made, name, item))
    return made + ".changes"


def _edge(rig):
    """The middle of the tree's edge on the screen."""
    rect = rig.wait_for(lambda: [w["rect"] for w in rig.windows() if w["title"] == "Procedures"][0], 10, what="the editor's window")
    x, y = rig.probe("(t => { const p = t.parent.mapToItem(null, t.parent.width + 4, t.height / 2); return [p.x, p.y]; })(%s)" % TREE)
    return round(rect[0] + x), round(rect[1] + y)


def _kept(rig):
    return rig.probe("Procedures.keep?.treeWidth ?? null")


def _drag(rig, way, shown, behind):
    """The edge dragged a step at a time, wider (1) or narrower (-1)."""
    laid = "[%s.edit.width, %s.edit.width]" % (shown, behind)
    was = rig.probe(laid)
    width = rig.probe(TREE + ".width")
    kept = _kept(rig)
    here, there, tabs = _count(rig, "shown", shown + ".edit"), _count(rig, "behind", behind + ".edit"), _count(rig, "tabs", STATUS)
    counts = "[%s, %s, %s]" % (here, there, tabs)
    x, y = _edge(rig)
    rig.move(x, y)
    rig.pointer.press()
    try:
        rig.settle(0.1)
        for i in range(1, STEPS + 1):
            rig.pointer.glide(x + way * STEP * i, y, steps=1)
            rig.wait_probe(TREE + ".width", width + way * STEP * i, 5)
            assert rig.probe(laid) == was, "step %d laid the text out at %r (was %r)" % (i, rig.probe(laid), was)
        got = rig.probe(counts)
        assert got[:2] == [0, 0], "the open files were laid out %r times in %d steps" % (got[:2], STEPS)
        assert got[2] == STEPS, "what stands beside the edge was laid out %d times in %d steps" % (got[2], STEPS)
        # (longer than the session waits before it is written)
        time.sleep(0.8)
        assert _kept(rig) == kept, "the width was kept before the edge was let go of"
    finally:
        rig.pointer.release()
    rig.wait_probe("%s.edit.width === %s.flick.width" % (shown, shown), True, 5)
    now = rig.probe(laid)
    assert abs(now[0] - (was[0] - way * STEP * STEPS)) < 1, "let go of, the text is %r wide, from %r" % (now[0], was[0])
    assert now[1] == was[1], "a file not shown was laid out as the edge was let go of"
    assert rig.probe(counts)[:2] == [1, 0], "let go of, the files were laid out %r times" % rig.probe(counts)[:2]
    want = rig.probe(PANE + ".treeWidth")
    rig.wait_for(lambda: _kept(rig) == want, 5, what="the width kept in the session")
    rig.wait_for(lambda: rig.read_state("procedures.json")["treeWidth"] == want, 5, what="the width in the session's file")


def check_tree_edge_drag_holds_the_text(rig):
    """Two long files, one behind the other's tab: a drag of the edge each
    way, with the window's own hold (windows.holdTextOnResize) off and on;
    after each the file behind is shown, and is laid out then, once."""
    mark = rig.mark()
    proj = os.path.join(rig.home, "edges")
    os.makedirs(proj, exist_ok=True)
    files = [os.path.join(proj, n) for n in ("one.txt", "two.txt")]
    for f in files:
        with open(f, "w") as out:
            out.write(("a long line that wraps across the editor's view " * 6 + "\n") * 300)
    try:
        rig.ipc("editor", "open", proj)
        rig.wait_probe(PANE + " !== null && Procedures.windowOpen", True, 10)
        for f in files:
            rig.ipc("editor", "open", f)
            rig.wait_probe("%s.buffer?.path ?? ''" % PANE, f, 10)
        rig.settle(1)
        at = 1
        for hold in (False, True):
            rig.write_config({"editor": {"wrap": True}, "windows": {"holdTextOnResize": hold}})
            rig.wait_probe("Config.windows.holdTextOnResize", hold)
            rig.settle(0.5)
            for way in (1, -1):
                shown, behind = ["%s.buffers[%d]" % (PANE, i) for i in (at, 1 - at)]
                _drag(rig, way, shown, behind)
                rig.probe("(%s.pickTab(%d), true)" % (PANE, 1 - at))
                rig.wait_probe("%s.edit.width === %s.flick.width" % (behind, behind), True, 5)
                assert rig.probe("%s.edit.width === %s.edit.width" % (shown, behind)) is True
                n = rig.probe("root.made.find(o => o.objectName === 'edge-behind').changes")
                assert n == 1, "shown, the file behind was laid out %d times" % n
                at = 1 - at
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.write_config({})
        rig.ipc("editor", "close")
