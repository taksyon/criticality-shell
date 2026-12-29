# tools/rig/checks/check_field_menu.py
"""The menu on a text field (components/FieldMenu.qml, brought by its
VimField): a right click in one, or beside its text in the box round it,
brings up cut, copy, paste and select all; each does what it says, with the
field's own answer to an edit; the selection and the keyboard stay in the
field, so its keys drive the menu; Escape puts away the menu alone. On a
plate of the frame the menu takes its clicks and the plate stays. In the
assistant's box PASTE is its own (a picture becomes an attachment), and a
password can be pasted and not copied."""

import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_shiftlog as log  # noqa: E402
import check_assistant as chat  # noqa: E402

RIG = {"group": "field-menu", "timeout": 120, "config": {"windows": {"vimFields": False}, "launcher": {"showOnHover": True}}}


def _menu(top, field):
    f = "root.find(%s, 'objectName', '%s')" % (top, field)
    return "Array.from(%s.children).map(c => c.fieldMenu).find(m => m)" % f


def _up(rig, menu, want=True):
    rig.wait_probe("(%s)?.up ?? false" % menu, want, 4)


# the rows that can be taken, by what they say: their middles in the window
def _rows(rig, menu):
    return rig.probe("""(function(m) {
        const out = {};
        const p = Array.from(m.children).concat(Array.from(m.resources)).map(c => c.item).find(i => i && i.objectName === 'fieldMenuPlate');
        for (const r of p.contentItem.children)
            if (r.objectName === 'fieldMenuRow' && r.its.can) {
                const at = r.mapToItem(null, r.width / 2, r.height / 2);
                out[r.its.text] = [at.x, at.y];
            }
        return out;
    })(%s)""" % menu)


def _take(rig, menu, name, origin=(0, 0)):
    at = _rows(rig, menu)
    assert name in at, "%s cannot be taken: %s" % (name, sorted(at))
    rig.click(origin[0] + round(at[name][0]), origin[1] + round(at[name][1]))
    _up(rig, menu, False)


def check_the_menu_in_a_windows_fields(rig):
    """The new order's title (one line) and description (many): each row by
    the pointer, then by the keys."""
    mark = rig.mark()
    log._fresh(rig)
    try:
        win = log._open(rig)
        log._orders_tab(rig, win)
        origin = log._rect(rig)[:2]
        for name, words in (("orderEntry", "one two three"), ("orderDescription", "first line")):
            menu = _menu(log.PANE, name)
            text = "root.find(%s, 'objectName', '%s').text" % (log.PANE, name)
            chosen = "root.find(%s, 'objectName', '%s').selectedText" % (log.PANE, name)
            at = log._at(rig, win, name)
            rig.click(*at, button="right")
            _up(rig, menu)
            assert sorted(_rows(rig, menu)) == ["Paste"], "with nothing in it: %s" % sorted(_rows(rig, menu))
            # any other key puts the menu away and is typed
            rig.type(words)
            rig.wait_probe(text, words)
            _up(rig, menu, False)
            rig.click(*at, button="right")
            _up(rig, menu)
            _take(rig, menu, "Select all", origin)
            rig.wait_probe(chosen, words)
            # a right click on what is selected keeps it (the text begins
            # at the left)
            left = rig.probe("(f => { const r = f.positionToRectangle(2); const p = f.mapToItem(null, r.x, r.y + r.height / 2); return [p.x, p.y]; })(root.find(%s, 'objectName', '%s'))" % (log.PANE, name))
            spot = (origin[0] + round(left[0]), origin[1] + round(left[1]))
            rig.click(*spot, button="right")
            _up(rig, menu)
            assert rig.probe(chosen) == words, "the right click let go of the selection"
            _take(rig, menu, "Cut", origin)
            rig.wait_probe(text, "")
            rig.click(*at, button="right")
            _up(rig, menu)
            _take(rig, menu, "Paste", origin)
            rig.wait_probe(text, words)
            # by the keys: up on the menu key, Down to Select all, Enter
            rig.key("shift+F10")
            _up(rig, menu)
            rig.key("Down")
            rig.key("Return")
            rig.wait_probe(chosen, words)
            _up(rig, menu, False)
            # Escape: the menu, not the field's own
            rig.key("shift+F10")
            _up(rig, menu)
            rig.key("Escape")
            _up(rig, menu, False)
            assert rig.probe(text) == words and rig.probe(log.PANE + " !== null")
            # a press elsewhere puts it away
            rig.click(*spot, button="right")
            _up(rig, menu)
            rig.click(origin[0] + 5, origin[1] + 5)
            _up(rig, menu, False)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        log._shut(rig)


def check_a_paste_is_an_edit(rig):
    """What the menu puts in or takes out is the user's own edit: a field
    that listens for textEdited hears of it, as from the keys."""
    got = rig.probe("""(function() {
        const f = root.make(%s);
        f.box.text = 'abc';
        f.box.selectAll();
        const m = f.vim.fieldMenu;
        m.rows[0].run();
        const cut = [f.box.text, f.heard];
        m.rows[2].run();
        const out = [cut, [f.box.text, f.heard]];
        f.box.echoMode = TextInput.Password;
        f.box.selectAll();
        out.push(m.rows.filter(r => r.can).map(r => r.text));
        f.destroy();
        return out;
    })()""" % json.dumps("""import QtQuick
import qs.components
Item { property alias box: box; property alias vim: vim; property int heard: 0
    TextInput { id: box; onTextEdited: parent.heard++; VimField { id: vim } } }"""))
    assert got[0] == ["", 1], "cut: %s" % got
    assert got[1][1] in (1, 2) and (got[1][0] == "abc") == (got[1][1] == 2), "paste: %s" % got
    assert got[2] == ["Paste", "Select all"], "a password: %s" % got


def check_the_menu_on_a_plate(rig):
    """The launcher brought by the pointer: a right click beside its line
    brings the menu, the plate stays though the pointer goes to the menu,
    the menu takes the click, and Escape puts away the menu, then the
    plate."""
    top = "root.panel('launcher', '')"
    menu = _menu(top, "launcherLine")
    text = "root.find(%s, 'objectName', 'launcherLine').text" % top
    w, h = rig.size
    mark = rig.mark()
    rig.probe(top + ".forget()")
    try:
        rig.move(round(rig.probe(top + ".slotCentre")), h - 2)
        rig.wait_plate("launcher")
        rig.wait_probe(top + ".reveal === 1", True, 5)
        rig.settle(0.4)
        assert rig.probe(top + ".pinned") is False
        x, y = rig.probe("root.spot(root.find(%s, 'objectName', 'launcherLine'))" % top)
        rig.click(x, y, button="right")
        _up(rig, menu)
        box = rig.probe("(b => [b.x, b.y, b.width, b.height])(root.frame('').menuBox)")
        assert box[2] > 50 and box[3] > 50, "the frame was not told of the menu: %s" % box
        # off the plate altogether: it stays, and so does the menu
        rig.settle(1.5)
        assert rig.plates()["launcher"] is True
        rig.key("Escape")
        _up(rig, menu, False)
        assert rig.probe("root.frame('').menuBox.width") == 0
        assert rig.plates()["launcher"] is True, "the first Escape took the plate"
        rig.type("abc")
        rig.wait_probe(text, "abc")
        rig.click(x, y, button="right")
        _up(rig, menu)
        _take(rig, menu, "Select all")
        rig.click(round(rig.probe("(f => f.mapToItem(null, 5, 0).x)(root.find(%s, 'objectName', 'launcherLine'))" % top)), y, button="right")
        _up(rig, menu)
        _take(rig, menu, "Cut")
        rig.wait_probe(text, "")
        rig.click(x, y, button="right")
        _up(rig, menu)
        _take(rig, menu, "Paste")
        rig.wait_probe(text, "abc")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("launcher", "close")
        rig.move(w // 2, h // 3)
        rig.probe(top + ".forget()")


def check_the_menu_in_the_assistants_box(rig):
    """PASTE there is the box's own Ctrl+V: words come back into it, and
    the talk is asked for what the clipboard holds."""
    plate = chat.PANE % "plate"
    menu = "(e => Array.from(e.children).map(c => c.fieldMenu).find(m => m))(%s.entry)" % plate
    with chat.scene(rig):
        rig.ipc("assistant", "open")
        chat.wait_pane(rig, "plate")
        rig.settle(0.6)
        chat.keyboard_to(rig, "plate")
        chat.typed(rig, "plate", "abc")
        x, y = rig.probe("root.spot(%s.entry)" % plate)
        rig.click(x, y, button="right")
        _up(rig, menu)
        _take(rig, menu, "Select all")
        rig.wait_probe(plate + ".entry.selectedText", "abc")
        rig.key("shift+F10")
        _up(rig, menu)
        rig.key("Return")
        rig.wait_probe(plate + ".entry.text", "")
        rig.click(x, y, button="right")
        _up(rig, menu)
        _take(rig, menu, "Paste")
        rig.wait_probe(plate + ".entry.text", "abc", 5)
        assert rig.plates()["assistant"] is True
