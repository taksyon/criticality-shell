# tools/rig/checks/check_editor_menu.py
"""The editor's text menu: a right click on selected text opens it with the
selection kept, its rows do what the editor's keys do (a cut takes the
text out), and a right click away from the selection moves the cursor
there first."""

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
        rig.key("Escape")
        rig.wait_for(lambda: not _menu_up(rig), 3, what="the menu gone at Escape")
        assert rig.probe("Procedures.windowOpen"), "Escape closed the editor"
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("%s.buffer.doc.save()" % PANE)
        rig.ipc("editor", "close")


def _cut_spot(rig):
    at = rig.probe(
        "(function() { const m = %s; for (let i = 0; i < m.count; i++) { const it = m.itemAt(i); if (it && it.text === 'Cut') return root.spot(it); } return null; })()"
        % MENU
    )
    if not at:
        return None
    rect = _rect(rig)
    return (rect[0] + round(at[0]), rect[1] + round(at[1]))
