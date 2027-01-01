# tools/rig/checks/check_editor_edges.py
"""The edge of the editor's file tree dragged (EditorPane's splitter): the
edge is at the pointer at every step, the tabs beside it laid out once a
step, while no open file's text is laid out again (CodeBuffer.laidWidth)
until the edge is let go of, and then only the ones shown; a file behind
another tab is laid out when it is shown. The width is kept in the session
once, at the end. Counted, not timed: what made the drag slow is every
open file wrapped again, twice a step on the way to a wider tree. And how
wide it goes: in a narrow window as far as leaves the text its least, past
any share of the window, the width dragged kept for a wider window. A
width dragged where there was room is not lost in a narrow window: the tree
gives way there by itself, and what is dragged there is that window's own."""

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


BODY = "root.find(%s, 'objectName', 'editorBody')" % PANE
ROOM = "(b => [b.width, b.treeRoom, b.treeMost, b.textLeast, %s.treeWidth])(%s)" % (PANE, BODY)


def _sized(rig, w, h):
    """The editor's window at a size (or the least it has): its body's width."""
    rig.swaymsg('[title="^Procedures"] floating enable, resize set %d %d' % (w, h))
    last = []

    def rests():
        last.append(rig.probe(BODY + ".width"))
        # (the column: it is what comes to its width over a moment, and
        # the text beside it is narrow till it has)
        return len(last) > 1 and last[-1] == last[-2] and rig.probe("%s.parent.parent.width" % TREE) == rig.probe(BODY + ".treeRoom")
    rig.wait_for(rests, 10, what="the window at %dx%d" % (w, h))
    rig.settle(0.3)
    return last[-1]


def _pull(rig, by):
    """The tree's edge dragged `by` to the right and let go of."""
    x, y = _edge(rig)
    rig.move(x, y)
    rig.pointer.press()
    try:
        rig.settle(0.1)
        for i in range(1, 5):
            rig.pointer.glide(x + by * i / 4, y, steps=1)
        rig.settle(0.2)
    finally:
        rig.pointer.release()


def check_tree_edge_goes_as_wide_as_the_text_lets_it(rig):
    """In a narrow window (a tiled one) the tree's edge is dragged far
    past the middle: the tree takes all but the text's least, and no share
    of the window stops it. Narrower still the tree gives way; wider again
    it has the width it was dragged to."""
    mark = rig.mark()
    proj = os.path.join(rig.home, "wide")
    os.makedirs(proj, exist_ok=True)
    with open(os.path.join(proj, "one.txt"), "w") as out:
        out.write("a line\n" * 20)
    try:
        rig.ipc("editor", "open", proj)
        rig.wait_probe(PANE + " !== null && Procedures.windowOpen", True, 10)
        rig.ipc("editor", "open", os.path.join(proj, "one.txt"))
        rig.wait_probe("%s.buffer?.doc.status ?? ''" % PANE, "ready", 10)
        _sized(rig, 1000, 800)
        width, room, most, least, _ = rig.probe(ROOM)
        assert most > width * 0.5, "the window is not narrow enough to tell: the tree's most is %r of %r" % (most, width)
        x, y = _edge(rig)
        rig.move(x, y)
        rig.pointer.press()
        try:
            rig.settle(0.1)
            # (well past where the text has its least left)
            for i in range(1, 9):
                rig.pointer.glide(x + i * (width - room) / 8, y, steps=1)
            rig.wait_probe("%s.parent.width" % TREE, most, 5)
        finally:
            rig.pointer.release()
        width, room, most, least, kept = rig.probe(ROOM)
        assert room == most == kept, "dragged as far as it goes the tree is %r wide, its most %r, kept %r" % (room, most, kept)
        assert room > width * 0.45, "the tree stopped at %r of %r, a share of the window" % (room, width)
        text = rig.probe("%s.buffer.width" % PANE)
        assert text >= least - 1 and text <= least + 1, "the text beside it is %r wide, its least is %r" % (text, least)
        # narrower: the tree gives way, and what was dragged is kept
        _sized(rig, 820, 800)
        narrow = rig.probe(ROOM)
        assert narrow[0] < width, "the window did not narrow (%r, from %r)" % (narrow[0], width)
        assert narrow[1] == narrow[2] < kept and narrow[4] == kept, "narrowed: the tree %r, its most %r, kept %r (was %r)" % (narrow[1], narrow[2], narrow[4], kept)
        assert rig.probe("%s.buffer.width" % PANE) >= least - 1, "narrowed, the text has %r, less than its least" % rig.probe("%s.buffer.width" % PANE)
        # wide: as it was dragged
        _sized(rig, 1500, 800)
        wide = rig.probe(ROOM)
        assert wide[1] == kept and wide[2] > kept, "wide again the tree is %r, dragged to %r (its most %r)" % (wide[1], kept, wide[2])
        # a width from where there was room: a narrow window gives way by
        # itself, as far as leaves the text well over its least
        rig.probe("(p => { p.treeWidth = 500; p.treeWidthNarrow = 0; return true; })(%s)" % PANE)
        _sized(rig, 1500, 800)
        assert rig.probe(ROOM)[1] == 500, "with room for it the tree is %r wide, not the 500 set" % rig.probe(ROOM)[1]
        width = _sized(rig, 1000, 800)
        soft = rig.probe(BODY + ".treeSoft")
        room = rig.probe(ROOM)[1]
        assert soft < 500 and room == soft, "narrow, nothing dragged there: the tree is %r, by itself it gives way to %r" % (room, soft)
        assert rig.probe("%s.buffer.width" % PANE) > least + 100, "the tree gave way to %r and the text has only %r" % (room, rig.probe("%s.buffer.width" % PANE))
        # dragged there, it is that window's own width: the other is kept
        _pull(rig, -100)
        rig.wait_for(lambda: abs(rig.probe(ROOM)[1] - (soft - 100)) <= 1, 5, what="the tree 100 narrower than %r (%r)" % (soft, rig.probe(ROOM)))
        own = rig.probe(ROOM)[1]
        assert rig.probe(ROOM)[4] == 500, "a drag in the narrow window changed the width kept for a wide one to %r" % rig.probe(ROOM)[4]
        rig.wait_for(lambda: rig.read_state("procedures.json").get("treeWidthNarrow") == own, 5, what="the narrow window's width in the session's file")
        _sized(rig, 1500, 800)
        assert rig.probe(ROOM)[1] == 500, "wide again the tree is %r, not the 500 it had there" % rig.probe(ROOM)[1]
        _sized(rig, 1000, 800)
        assert rig.probe(ROOM)[1] == own, "narrow again the tree is %r, dragged to %r there" % (rig.probe(ROOM)[1], own)
        # wider there than it ever was: a wide window has that too
        _pull(rig, 240)
        rig.wait_for(lambda: abs(rig.probe(ROOM)[1] - (own + 240)) <= 1, 5, what="the tree 240 wider than %r (%r)" % (own, rig.probe(ROOM)))
        more = rig.probe(ROOM)
        assert more[1] > 500 and more[4] == more[1], "dragged past the width kept, that is %r and the tree %r" % (more[4], more[1])
        _sized(rig, 1500, 800)
        assert rig.probe(ROOM)[1] == more[1], "wide again the tree is %r, dragged to %r" % (rig.probe(ROOM)[1], more[1])
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("(p => { p.treeWidth = Tokens.t(280); p.treeWidthNarrow = 0; return true; })(%s)" % PANE)
        rig.ipc("editor", "close")
