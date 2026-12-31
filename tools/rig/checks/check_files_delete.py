# tools/rig/checks/check_files_delete.py
"""Fuel handling's Shift+Delete (modules/files/DeletePrompt.qml): it deletes
for good only after a question over the window that names what would go and
how many, with CANCEL lit: Enter, Escape, N and the key again all leave the
file where it is, and nothing under the question takes a key or a press. Tab
and then Enter deletes, and so does the pointer on DELETE, one file or
several with a folder among them; none of it is in the trash after, and
there is nothing to undo. Delete is the trash's key: no question, and
Ctrl+Z has the file back. The question holds in the window at a text size
of 1.35."""

import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_files_carry as carry  # noqa: E402

RIG = {"group": "files-delete", "timeout": 240, "size": (1800, 1000)}

PANE = carry.PANE
LEFT = carry.LEFT
ASK = "root.find(%s, 'objectName', 'filesDeleteBox').parent" % PANE


def _part(name):
    return "root.find(%s, 'objectName', %s)" % (PANE, json.dumps(name))


def _pick(rig, d, *names):
    """These picked, the cursor on the first, and the keys in the pane."""
    rig.click(*carry._row(rig, LEFT, os.path.join(d, names[0])))
    if len(names) > 1:
        rig.probe("%s.setChosen({%s})" % (LEFT, ", ".join("%s: true" % json.dumps(os.path.join(d, n)) for n in names)))
    rig.wait_probe("%s.picked.length" % LEFT, len(names), 3)


def _ask(rig, d, *names):
    _pick(rig, d, *names)
    rig.key_until("shift+Delete", lambda: rig.probe(PANE + ".asking") == "delete", what="Shift+Delete to ask")
    rig.wait_probe(ASK + ".visible", True, 3)
    # CANCEL has the keys
    rig.wait_probe("[%s.focus, %s.focus]" % (_part("filesDeleteCancel"), _part("filesDeleteGo")), [True, False], 3)


def _unasked(rig):
    # (nothing that is not shown is found)
    rig.wait_probe("[%s.asking, !%s]" % (PANE, _part("filesDeleteBox")), ["", True], 3)


def _trashed(rig):
    """The names in the rig's trash."""
    out = []
    for top, _dirs, files in os.walk(rig.dir):
        if os.path.basename(top) == "files" and os.path.basename(os.path.dirname(top)).startswith(("Trash", ".Trash")):
            out += os.listdir(top)
    return sorted(out)


def check_delete_asks_and_cancel_is_lit(rig):
    """One file: the question names it; Enter, Escape, N and the key again,
    and a press on the row under the question, leave it; Tab and Enter
    delete it for good."""
    mark = rig.mark()
    d = carry._open(rig)
    a = os.path.join(d, "a.txt")
    try:
        jobs = rig.probe("Files.ops.log.length")
        for key in ("Return", "Escape", "n", "space"):
            _ask(rig, d, "a.txt")
            assert rig.probe(ASK + ".rows") == [{"name": "a.txt", "dir": False}], rig.probe(ASK + ".rows")
            assert rig.probe(_part("filesDeleteHead") + ".text") == "DELETE THIS FOR GOOD?"
            rig.wait_for(lambda: rig.probe(_part("filesDeleteSum") + ".text").endswith("1 item · 5 B"), 5, what="what it counts: %r" % rig.probe(_part("filesDeleteSum") + ".text"))
            rig.key(key)
            _unasked(rig)
            assert os.path.exists(a), "%s at the question deleted it" % key
        # Shift+Delete again and again, and a press on another row behind it
        _ask(rig, d, "a.txt")
        rig.shot("delete-asks")
        rig.key("shift+Delete")
        rig.key("shift+Delete")
        rig.click(*carry._in(rig, LEFT, 0.5, 0.95))
        rig.settle(0.3)
        assert rig.probe("[%s.asking, %s.picked]" % (PANE, LEFT)) == ["delete", [a]], "the question was got past, or the panes heard a press under it"
        assert os.path.exists(a)
        assert rig.probe("Files.ops.log.length") == jobs, "a job was run"
        # Tab goes round the two keys and never out to the panes; Enter on
        # DELETE
        both = "[%s.focus, %s.focus]" % (_part("filesDeleteCancel"), _part("filesDeleteGo"))
        for want in ([False, True], [True, False], [False, True]):
            rig.key("Tab")
            rig.wait_probe(both, want, 4)
        rig.key("Return")
        _unasked(rig)
        rig.wait_for(lambda: not os.path.exists(a), 5, what="a.txt deleted")
        rig.wait_probe("Files.busy", "", 5)
        assert _trashed(rig) == [], "in the trash: %s" % _trashed(rig)
        assert rig.probe("Files.ops.undoWords") == "", "a delete for good can be undone"
        rig.wait_probe(LEFT + ".count", 5, 3)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        if rig.probe(PANE + " !== null && " + PANE + ".asking !== ''"):
            rig.probe(PANE + ".unask()")
        carry._shut(rig)


def check_several_by_the_pointer_and_the_trash_by_its_own_key(rig):
    """Two files and a folder with one inside: named and counted, and gone
    at a press on DELETE (not in its first moment). Delete: to the
    trash with no question, and back with Ctrl+Z."""
    mark = rig.mark()
    d = carry._open(rig)
    p = lambda n: os.path.join(d, n)  # noqa: E731
    try:
        with open(p("bin/inner/deep.txt"), "w") as f:
            f.write("deep")
        _ask(rig, d, "b.txt", "bin", "c.txt")
        rows = rig.probe(ASK + ".rows")
        assert sorted((r["name"], r["dir"]) for r in rows) == [("b.txt", False), ("bin", True), ("c.txt", False)], rows
        assert rig.probe(_part("filesDeleteHead") + ".text") == "DELETE THESE 3 FOR GOOD?"
        # b.txt, c.txt, bin, bin/inner, bin/inner/deep.txt
        rig.wait_for(lambda: " 5 items · 14 B" in rig.probe(_part("filesDeleteSum") + ".text"), 5, what="what it counts: %r" % rig.probe(_part("filesDeleteSum") + ".text"))
        rig.wait_probe(ASK + ".armed", True, 3)
        rig.click(*carry._in(rig, _part("filesDeleteGo"), 0.5, 0.5))
        _unasked(rig)
        carry._there(rig, d, ["a.txt", "box", "out"], ["b.txt", "c.txt", "bin"])
        assert _trashed(rig) == [], "in the trash: %s" % _trashed(rig)

        # the trash: its own key, nothing asked
        _pick(rig, d, "a.txt")
        # (once: a second would take the row the cursor went on to)
        rig.key("Delete")
        rig.wait_for(lambda: not os.path.exists(p("a.txt")), 5, what="Delete to trash it")
        assert rig.probe(PANE + ".asking") == "", "the trash asked"
        rig.wait_for(lambda: _trashed(rig) == ["a.txt"], 5, what="a.txt in the trash, not %s" % _trashed(rig))
        carry._undo(rig, d, ["a.txt"], [])
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        if rig.probe(PANE + " !== null && " + PANE + ".asking !== ''"):
            rig.probe(PANE + ".unask()")
        carry._shut(rig)


def check_the_question_at_a_large_text_size(rig):
    """At 1.35, eight things picked: six named and the rest counted, the box
    inside the window and both keys inside the box, side by side."""
    mark = rig.mark()
    rig.write_config({"appearance": {"fontScale": 1.35}})
    rig.wait_probe("Tokens.font.scale", 1.35, 15)
    d = None
    try:
        d = carry._open(rig)
        names = ["a.txt", "b.txt", "c.txt", "bin", "box", "out"]
        for n in ("d-with-a-name-a-good-deal-longer-than-the-others-have-so-that-it-is-cut-short-in-the-middle.txt", "e.txt"):
            with open(os.path.join(d, n), "w") as f:
                f.write(n)
            names.append(n)
        rig.wait_probe(LEFT + ".count", 8, 5)
        _ask(rig, d, *names)
        rig.settle(0.3)
        rig.shot("delete-asks-135")
        assert rig.probe(_part("filesDeleteHead") + ".text") == "DELETE THESE 8 FOR GOOD?"
        rect = lambda item: rig.probe("(i => { const p = i.mapToItem(null, 0, 0); return [p.x, p.y, p.x + i.width, p.y + i.height]; })(%s)" % item)  # noqa: E731
        win = rig.probe("[%s.width, %s.height]" % (PANE, PANE))
        box, go, cancel = rect(_part("filesDeleteBox")), rect(_part("filesDeleteGo")), rect(_part("filesDeleteCancel"))
        assert box[0] >= 0 and box[1] >= 0 and box[2] <= win[0] + 1 and box[3] <= win[1] + 1, "the box %s runs out of the window %s" % (box, win)
        for key in (go, cancel):
            assert key[0] >= box[0] and key[1] >= box[1] and key[2] <= box[2] and key[3] <= box[3], "a key %s runs out of the box %s" % (key, box)
        assert go[2] < cancel[0], "the keys run into each other: %s, %s" % (go, cancel)
        rig.key("Escape")
        _unasked(rig)
        carry._there(rig, d, names)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        if d is not None:
            if rig.probe(PANE + " !== null && " + PANE + ".asking !== ''"):
                rig.probe(PANE + ".unask()")
            carry._shut(rig)
        rig.write_config({"appearance": {"fontScale": 1}})
        rig.wait_probe("Tokens.font.scale", 1, 15)
