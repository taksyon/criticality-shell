# tools/rig/checks/check_editor_menu.py
"""The editor's text menu: a right click on selected text opens it with the
selection kept, its rows do what the editor's keys do (a cut takes the
text out), and a right click away from the selection moves the cursor
there first. A row that sends the keys somewhere (find) leaves them
there: what is typed next goes into the find field, not over the
selection."""

import json
import os

RIG = {"group": "editor-menu", "timeout": 120}

PANE = "Procedures.pane"
BUF = PANE + ".buffer"
EDIT = BUF + ".edit"
MENU = PANE + ".textMenu"
NAME = "menu-check.txt"
TEXT = "alpha beta gamma\nsecond line here\n"


def _rect(rig):
    def read():
        found = [w["rect"] for w in rig.windows() if w["title"] == "Procedures"]
        return found[0] if found else None

    return rig.wait_for(read, 5, what="the editor's window")


def _at(rig, pos):
    """The screen point over the middle of the character at pos."""
    x, y = rig.probe(
        "(function() { const e = %s; const r = e.positionToRectangle(%d); const p = e.mapToItem(null, r.x + 2, r.y + r.height / 2); return [p.x, p.y]; })()"
        % (EDIT, pos)
    )
    rect = _rect(rig)
    return (rect[0] + round(x), rect[1] + round(y))


def _menu_up(rig):
    return rig.probe("!!%s?.visible" % MENU)


def check_right_click_on_a_selection(rig):
    """beta picked, a right click on it: the menu comes up and beta is
    still picked; Cut (its first row) takes beta out of the text."""
    path = os.path.join(rig.home, NAME)
    with open(path, "w") as f:
        f.write(TEXT)
    mark = rig.mark()
    try:
        rig.ipc("editor", "open", path)
        rig.wait_probe(PANE + " !== null && Procedures.windowOpen", True, 8)
        rig.wait_probe("(%s?.path ?? '').endsWith(%s)" % (BUF, json.dumps(NAME)), True, 8)
        rig.settle(1.0)
        # (sway gives the window the clicks after the first)
        rig.click(*_at(rig, 30))
        rig.settle(0.3)
        rig.probe("%s.select(6, 10)" % EDIT)
        assert rig.probe(EDIT + ".selectedText") == "beta"
        rig.click(*_at(rig, 8), button="right")
        rig.wait_for(lambda: _menu_up(rig), 3, what="the text menu up")
        assert rig.probe(EDIT + ".selectedText") == "beta", "the right click lost the selection"
        rig.click(*rig.wait_for(lambda: _cut_spot(rig), 3, what="the Cut row"))
        rig.wait_probe(EDIT + ".text.indexOf('beta')", -1, 3)
        rig.wait_for(lambda: not _menu_up(rig), 3, what="the menu gone")

        # away from the selection: the cursor goes to the click
        rig.probe("%s.select(0, 5)" % EDIT)
        rig.click(*_at(rig, 20), button="right")
        rig.wait_for(lambda: _menu_up(rig), 3, what="the text menu up again")
        assert rig.probe(EDIT + ".selectionStart === %s.selectionEnd" % EDIT), "the selection stayed after a click away from it"
        assert abs(rig.probe(EDIT + ".cursorPosition") - 20) <= 1, rig.probe(EDIT + ".cursorPosition")
        rig.key_until("Escape", lambda: not _menu_up(rig), 3, what="the menu gone at Escape")
        assert rig.probe("Procedures.windowOpen"), "Escape closed the editor"
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("%s.buffer.doc.save()" % PANE)
        rig.ipc("editor", "close")


def _cut_spot(rig):
    return _row_spot(rig, "Cut")


def _row_spot(rig, text):
    at = rig.probe(
        "(function() { const m = %s; for (let i = 0; i < m.count; i++) { const it = m.itemAt(i); if (it && it.text === %s) return root.spot(it); } return null; })()"
        % (MENU, json.dumps(text))
    )
    if not at:
        return None
    rect = _rect(rig)
    return (rect[0] + round(at[0]), rect[1] + round(at[1]))


def check_find_row_keeps_the_keys(rig):
    """gamma picked, Find it in the file from the menu: the find bar comes
    with gamma in it, and what is typed next lands in its field. (The
    menu's going used to give the keys back to the text, where typing
    went over the selection.)"""
    path = os.path.join(rig.home, "menu-keys.txt")
    with open(path, "w") as f:
        f.write(TEXT)
    mark = rig.mark()
    try:
        rig.ipc("editor", "open", path)
        rig.wait_probe(PANE + " !== null && Procedures.windowOpen", True, 8)
        rig.wait_probe("(%s?.path ?? '').endsWith('menu-keys.txt')" % BUF, True, 8)
        rig.settle(1.0)
        rig.click(*_at(rig, 30))
        rig.settle(0.3)
        rig.probe("%s.select(11, 16)" % EDIT)
        assert rig.probe(EDIT + ".selectedText") == "gamma"
        rig.click(*_at(rig, 13), button="right")
        rig.wait_for(lambda: _menu_up(rig), 3, what="the text menu up")
        rig.click(*rig.wait_for(lambda: _row_spot(rig, "Find it in the file"), 3, what="the Find row"))
        rig.wait_for(lambda: not _menu_up(rig), 3, what="the menu gone")
        rig.wait_probe(PANE + ".finder.mode", "find", 3)
        rig.wait_probe("!!root.find(%s.finder, 'text', 'gamma')" % PANE, True, 3)
        # (the keys are where the menu's going leaves them, a moment after it)
        rig.settle(0.4)
        rig.type("zq")
        rig.wait_for(
            lambda: rig.probe("!!root.find(%s.finder, 'text', 'zq')" % PANE) or rig.probe(EDIT + ".text.indexOf('zq')") >= 0,
            3,
            what="zq typed somewhere",
        )
        assert rig.probe(EDIT + ".text") == TEXT, "typing after the menu's Find row went into the text: %r" % rig.probe(EDIT + ".text")
        assert rig.probe("!!root.find(%s.finder, 'text', 'zq')" % PANE), "the find field did not take the keys"
        rig.probe(PANE + ".finder.close()")
        rig.wait_probe(PANE + ".finder.mode", "", 3)

        # by the keys the menu goes before its row is taken, not after: the
        # Menu key, then r (Replace, the only row that starts with it)
        rig.settle(0.3)
        rig.key_until("Menu", lambda: _menu_up(rig), 3, what="the text menu at the Menu key")
        rig.key("r")
        rig.wait_probe(PANE + ".finder.mode", "replace", 3)
        rig.wait_for(lambda: not _menu_up(rig), 3, what="the menu gone")
        rig.settle(0.4)
        rig.type("kq")
        rig.wait_for(
            lambda: rig.probe("!!root.find(%s.finder, 'text', 'kq')" % PANE) or rig.probe(EDIT + ".text.indexOf('kq')") >= 0,
            3,
            what="kq typed somewhere",
        )
        assert rig.probe(EDIT + ".text") == TEXT, "typing after Replace taken by its key went into the text: %r" % rig.probe(EDIT + ".text")
        assert rig.probe("!!root.find(%s.finder, 'text', 'kq')" % PANE), "the find field did not take the keys after Replace"
        rig.probe(PANE + ".finder.close()")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("editor", "close")
