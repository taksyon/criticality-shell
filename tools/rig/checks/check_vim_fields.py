# tools/rig/checks/check_vim_fields.py
"""Vim's basic keys in the shell's text fields (windows.vimFields,
components/VimField.qml and VimEdit.js): the key logic case by case in a
one-line TextInput and a TextEdit made for it, then typed for real into
the shift log's two kinds of box (a SetField and a TextEdit), an Escape
the assistant's box needs at once left to it, and nothing taken with the
setting off."""

import json
import os
import sys

# (the shift log's own helpers: its window opened, a box found)
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_shiftlog as log  # noqa: E402
import check_assistant as chat  # noqa: E402

RIG = {"group": "vimfields", "timeout": 180, "config": {"windows": {"vimFields": True}}}

# (start text, multiline, keys, the text after): the field starts in
# insert mode with the cursor at the end, as one just typed into
CASES = [
    ("one two three", False, "<Esc>0dw", "two three"),
    ("one two three", False, "<Esc>02dw", "three"),
    ("one two three", False, "<Esc>0d2w", "three"),
    ("one two three", False, "<Esc>0wcwTWO<Esc>", "one TWO three"),
    ("one two three", False, "<Esc>0wwd$", "one two "),
    ("one two three", False, "<Esc>d0", "e"),
    ("one two three", False, "<Esc>03x", " two three"),
    ("one two three", False, "<Esc>0ex", "on two three"),
    ("one two three", False, "<Esc>bbx", "one wo three"),
    ("one two three", False, "<Esc>0llx", "on two three"),
    ("one two three", False, "<Esc>0$hx", "one two thre"),
    ("one two three", False, "<Esc>0ddu", "one two three"),
    ("one two three", False, "<Esc>0dwdwuu<C-r>", "two three"),
    ("one two three", False, "<Esc>0ywP", "one one two three"),
    ("one two three", False, "<Esc>0ywwp", "one tone wo three"),
    ("one two three", False, "<Esc>0yy$p", "one two threeone two three"),
    ("one two three", False, "<Esc>0Iab <Esc>", "ab one two three"),
    ("one two three", False, "<Esc>0iX<Esc>", "Xone two three"),
    ("one two three", False, "<Esc>0aX<Esc>", "oXne two three"),
    ("one two three", False, "<Esc>0Az<Esc>", "one two threez"),
    ("one two three", False, "<Esc>0oz<Esc>", "one two threez"),
    ("one two three", False, "<Esc>0wvex", "one  three"),
    ("one two three", False, "<Esc>0wvey$p", "one two threetwo"),
    ("one two three", False, "<Esc>0ccnew<Esc>", "new"),
    ("one two three", False, "<Esc>0jkx", "ne two three"),
    ("a\nb\nc", True, "<Esc>ggdd", "b\nc"),
    ("a\nb\nc", True, "<Esc>ggjdd", "a\nc"),
    ("a\nb\nc", True, "<Esc>Gdd", "a\nb"),
    ("a\nb\nc", True, "<Esc>gg2dd", "c"),
    ("a\nb\nc", True, "<Esc>2Gdd", "a\nc"),
    ("a\nb\nc", True, "<Esc>ggdj", "c"),
    ("a\nb\nc", True, "<Esc>ggdG", ""),
    ("a\nb\nc", True, "<Esc>ggyyjp", "a\nb\na\nc"),
    ("a\nb\nc", True, "<Esc>ggyyGP", "a\nb\na\nc"),
    ("a\nb\nc", True, "<Esc>ggoX<Esc>", "a\nX\nb\nc"),
    ("a\nb\nc", True, "<Esc>GOX<Esc>", "a\nb\nX\nc"),
    ("a\nb\nc", True, "<Esc>ggjccZ<Esc>", "a\nZ\nc"),
    ("a\nb\nc", True, "<Esc>ggjccZ<Esc>u", "a\nb\nc"),
    ("a\nb\nc", True, "<Esc>ggVjd", "c"),
    ("ab cd\nef", True, "<Esc>ggwdw", "ab \nef"),
    ("ab cd\nef", True, "<Esc>gg$jx", "ab cd\ne"),
]

MADE = """import QtQuick
import qs.components
Item {
    property alias one: one
    property alias many: many
    property alias oneVim: oneVim
    property alias manyVim: manyVim
    TextInput { id: one; VimField { id: oneVim } }
    TextEdit { id: many; VimField { id: manyVim } }
}"""

RUN = """(function () {
    const made = root.make(%s);
    const out = [];
    for (const c of %s) {
        const f = c[1] ? made.many : made.one;
        const v = c[1] ? made.manyVim : made.oneVim;
        v.reset();
        f.text = c[0];
        f.cursorPosition = f.text.length;
        v.feedAll(c[2]);
        out.push(f.text);
    }
    made.destroy();
    return out;
})()"""


def check_vim_keys_case_by_case(rig):
    """Every case in a one-line field or a box of lines, as typed."""
    got = rig.probe(RUN % (json.dumps(MADE), json.dumps(CASES)))
    wrong = ["%r %r: %r, not %r" % (c[0], c[2], g, c[3]) for c, g in zip(CASES, got) if g != c[3]]
    assert not wrong, "\n".join(wrong)
    return "%d cases" % len(CASES)


def _vim(field):
    return "root.find(root.find(%s, 'objectName', '%s'), 'objectName', 'vimField')" % (log.PANE, field)


def _text(field):
    return "root.find(%s, 'objectName', '%s').text" % (log.PANE, field)


def check_vim_keys_typed_into_the_shift_log(rig):
    """The new order's title (a SetField) and description (a TextEdit):
    Escape goes to normal mode and shows it, the keys edit, Escape again
    is the field's own and leaves the window open, Tab still moves on."""
    log._fresh(rig)
    try:
        win = log._open(rig)
        log._orders_tab(rig, win)
        rig.click(*log._at(rig, win, "orderEntry"))
        rig.settle(0.3)
        rig.type("one two three")
        rig.wait_probe(_text("orderEntry"), "one two three")
        rig.key("Escape")
        rig.wait_probe(_vim("orderEntry") + ".mode", "normal")
        assert rig.probe("root.find(%s, 'objectName', 'vimTag').visible" % log.PANE) is True, "no mode shown"
        rig.type("0dw")
        rig.wait_probe(_text("orderEntry"), "two three")
        rig.type("A")
        rig.wait_probe(_vim("orderEntry") + ".mode", "insert")
        rig.type(" four")
        rig.key("Escape")
        rig.wait_probe(_text("orderEntry"), "two three four")
        rig.type("bcwFIVE")
        rig.key("Escape")
        rig.wait_probe(_text("orderEntry"), "two three FIVE")
        rig.type("u")
        rig.wait_probe(_text("orderEntry"), "two three four")
        # a second Escape is the field's: nothing typed is lost, the
        # window stays
        rig.key("Escape")
        rig.settle(0.3)
        assert rig.probe(log.PANE + " !== null") is True, "Escape closed the window"
        assert rig.probe(_text("orderEntry")) == "two three four"
        # Tab, in normal mode, still goes on to the description
        rig.key("Tab")
        rig.settle(0.3)
        rig.type("first line")
        rig.key("Return")
        rig.type("second line")
        rig.wait_probe(_text("orderDescription"), "first line\nsecond line")
        rig.key("Escape")
        rig.wait_probe(_vim("orderDescription") + ".mode", "normal")
        rig.type("ggdd")
        rig.wait_probe(_text("orderDescription"), "second line")
        rig.type("p")
        rig.wait_probe(_text("orderDescription"), "second line\nfirst line")
        rig.type("gg2xwD")
        rig.wait_probe(_text("orderDescription"), "cond \nfirst line")
        rig.type("vjd")
        # (j keeps the column: the selection runs to the t of first)
        rig.wait_probe(_text("orderDescription"), "cond line")
    finally:
        log._shut(rig)


def check_vim_leaves_the_assistant_its_urgent_escape(rig):
    """The assistant's box with the keys on: an Escape that puts a sheet
    away is the box's own the first time, with the box still in insert
    mode; with nothing to answer, Escape goes to normal mode and what was
    typed stays (the box's own Escape would have cleared it)."""
    plate = chat.PANE % "plate"
    draft = lambda: chat.pane(rig, "plate")["draft"]
    with chat.scene(rig):
        rig.ipc("assistant", "open")
        chat.wait_pane(rig, "plate")
        rig.settle(0.6)
        chat.keyboard_to(rig, "plate")
        chat.typed(rig, "plate", "abc")
        rig.key("ctrl+h")
        rig.wait_probe(plate + ".sheet", "history")
        rig.key("Escape")
        rig.wait_probe(plate + ".sheet", "")
        # still insert mode: a letter is typed, not taken as a Vim key
        chat.typed(rig, "plate", "x")
        rig.key("Escape")
        rig.settle(0.3)
        assert draft() == "abcx", "Escape cleared the box: %r" % draft()
        # normal mode: x takes the letter under the cursor
        rig.type("x")
        rig.wait_for(lambda: draft() == "abc", 5, what="x, in normal mode, to take a letter")


def check_vim_keys_off_take_nothing(rig):
    """With the setting off a field is as it was: Escape takes nothing
    and the letters after it are typed."""
    rig.write_config({"windows": {"vimFields": False}})
    log._fresh(rig)
    try:
        rig.wait_probe("Config.windows.vimFields", False)
        win = log._open(rig)
        log._orders_tab(rig, win)
        rig.click(*log._at(rig, win, "orderEntry"))
        rig.settle(0.3)
        rig.type("abc")
        rig.key("Escape")
        rig.type("dd")
        rig.wait_probe(_text("orderEntry"), "abcdd")
        assert rig.probe(_vim("orderEntry") + ".mode") == "insert"
    finally:
        log._shut(rig)
        rig.write_config({"windows": {"vimFields": True}})
        rig.wait_probe("Config.windows.vimFields", True)
