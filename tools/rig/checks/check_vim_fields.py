# tools/rig/checks/check_vim_fields.py
"""Vim's basic keys in the shell's text fields (windows.vimFields,
components/VimField.qml and VimEdit.js): the key logic case by case in a
one-line TextInput and a TextEdit made for it, then typed for real into
the shift log's two kinds of box (a SetField and a TextEdit), an Escape
the assistant's box needs at once left to it, and nothing taken with the
setting off."""

import json
import os
import re
import sys

from rig import REPO, static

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

# ---- every field has them ----------------------------------------------------

# (file, the field's id): why it has no VimField. A text item that says
# `readOnly: true` is only read, and needs no line here. What is typed in no
# text item at all is not found, and has none either: the lock screen's and
# the authorisation plate's passkeys (modules/lock/Passkey.qml), the
# grapher's line of mathematics (MathField.qml, a structure, not a string),
# the calculator, the terminals.
NO_VIM = {
    ("modules/editor/CodeBuffer.qml", "edit"): "the text editor, with a far larger Vim of its own (VimKeys.js, editor.vim)",
    ("modules/popouts/DrivesPanel.qml", "phrase"): "a drive's passphrase",
    ("modules/popouts/NetworkPanel.qml", "keyInput"): "a network's key, also while it is shown",
}

ITEM = re.compile(r"\b(?:TextInput|TextEdit|TextField|TextArea)\s*\{")


def _code(text):
    """The QML with its comments and the insides of its strings blanked,
    every offset and line kept, so that braces and names in it count."""
    def blank(m):
        s = m.group(0)
        if s[0] == "/":
            return re.sub(r"[^\n]", " ", s)
        return s[0] + re.sub(r"[^\n]", " ", s[1:-1]) + s[-1]
    # (a regular expression goes first where one can stand: its quotes are
    # no string's)
    return re.sub(r"""(?<=[(,=:])\s*/(?![/*])(?:\\.|\[(?:\\.|[^\]\\\n])*\]|[^/\\\n\[])+/|//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|`(?:\\.|[^`\\])*`""",
                  lambda m: re.sub(r"[^\n]", " ", m.group(0)) if m.group(0).lstrip()[0] == "/" else blank(m), text, flags=re.S)


def _body(code, at):
    """What stands right in the item whose brace is at `at` (what is in the
    items in it left out), and each of those items: (its type, its body)."""
    own, inner, depth, i, start = [], [], 0, at, 0
    while i < len(code):
        c = code[i]
        if c == "{":
            depth += 1
            if depth == 2:
                start = i
        elif c == "}":
            depth -= 1
            if depth == 0:
                return "".join(own), inner
            if depth == 1:
                name = re.search(r"([\w.]+)\s*$", "".join(own[-80:]))
                inner.append((name.group(1) if name else "", code[start + 1:i]))
        elif depth == 1:
            own.append(c)
        i += 1
    raise AssertionError("a brace is never closed")


def _without_vim(text):
    """[(line, id, what is wrong)] for the fields of a QML file."""
    code = _code(text)
    out = []
    for m in ITEM.finditer(code):
        own, inner = _body(code, m.end() - 1)
        if re.search(r"^\s*readOnly:\s*true\s*$", own, re.M):
            continue
        fid = re.search(r"^\s*id:\s*(\w+)", own, re.M)
        vims = [re.search(r"^\s*id:\s*(\w+)", b, re.M) for t, b in inner if t == "VimField"]
        to = re.search(r"\bKeys\.forwardTo:\s*\[([^\]]*)\]", own)
        wrong = ""
        if not vims:
            wrong = "no VimField in it"
        elif not vims[0] or not to or vims[0].group(1) not in re.findall(r"\w+", to.group(1)):
            wrong = "its VimField is given no keys (Keys.forwardTo: [its id])"
        if wrong:
            out.append((text.count("\n", 0, m.start()) + 1, fid.group(1) if fid else "", wrong))
    # a SetField has its own: a use that forwards the keys elsewhere takes
    # them from it
    for m in re.finditer(r"\bSetField\s*\{", code):
        if "Keys.forwardTo" in _body(code, m.end() - 1)[0]:
            out.append((text.count("\n", 0, m.start()) + 1, "", "Keys.forwardTo here puts SetField's own aside"))
    return out


@static
def check_every_field_has_vim_keys():
    """Every text item of the tree that can be typed in has a VimField with
    the keys forwarded to it, or a line in NO_VIM that says why not and the
    right click's menu of its own (FieldMenu, which a VimField brings); and
    no line there is for a field that has gone or has one."""
    # the reading of a file, on made-up ones
    vim = "Keys.forwardTo: [v]\n VimField {\n id: v\n }\n"
    for text, bad in [("TextInput {\n id: a\n}", True), ("TextInput {\n id: a\n %s}" % vim, False),
                      ("T.TextField {\n %s}" % vim.replace("[v]", "[w]"), True), ("TextEdit {\n readOnly: true\n}", False),
                      ("TextEdit {\n readOnly: doc.readOnly\n}", True), ("// TextInput {\n", False),
                      ("TextInput {\n Item {\n %s }\n}" % vim, True),
                      ("TextInput {\n // VimField { id: v }\n Keys.forwardTo: [v]\n}", True),
                      ("SetField {\n Keys.forwardTo: [x]\n}", True)]:
        assert bool(_without_vim(text)) is bad, "read wrongly: %r" % text
    wrong, excused, some = [], set(), 0
    for top in ("apps", "components", "config", "modules", "services"):
        for d, _, fs in os.walk(os.path.join(REPO, top)):
            for f in sorted(fs):
                if not f.endswith(".qml"):
                    continue
                path = os.path.join(d, f)
                name = os.path.relpath(path, REPO)
                with open(path, encoding="utf-8") as fh:
                    text = fh.read()
                some += len(ITEM.findall(text))
                for line, fid, what in _without_vim(text):
                    if (name, fid) in NO_VIM:
                        excused.add((name, fid))
                    else:
                        wrong.append("%s:%d %s: %s" % (name, line, fid or "(no id)", what))
    assert some > 40, "only %d text items found" % some
    assert not wrong, "fields with no Vim keys (components/VimField.qml), and not in NO_VIM:\n  " + "\n  ".join(wrong)
    # the menu comes with the VimField: a field without has its own
    for name, fid in sorted(NO_VIM):
        if name == "modules/editor/CodeBuffer.qml":
            continue
        with open(os.path.join(REPO, name), encoding="utf-8") as fh:
            code = _code(fh.read())
        for m in ITEM.finditer(code):
            own, inner = _body(code, m.end() - 1)
            if re.search(r"^\s*id:\s*%s\s*$" % fid, own, re.M):
                assert any(t == "FieldMenu" for t, _ in inner), "%s: %s has neither a VimField nor a FieldMenu" % (name, fid)
    assert excused == set(NO_VIM), "NO_VIM names fields that need no line there: %s" % sorted(set(NO_VIM) - excused)
    return "%d text items, %d excused" % (some, len(excused))


# ---- the keys ----------------------------------------------------------------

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


# ---- a field of each kind ----------------------------------------------------

# the first field with Vim keys on show under a plate or a window's pane
def _first(top):
    return "root.find(%s, 'objectName', 'vimField')" % top


def _field(rig, top):
    """What a field holds, its mode and the tag over it, as one. (`focus`,
    not `activeFocus`: wtype's keyboard goes as it ends, and the window is
    without one for a moment.)"""
    return rig.probe("""(v => v && ({text: v.field.text, mode: v.mode, keys: v.field.focus,
        tag: Array.from(v.children).filter(c => c.objectName === 'vimTag' && c.visible).map(t => t.children[1].text)[0] ?? ''}))(%s)""" % _first(top))


def _plate_line(rig, name, text="one two"):
    """Typed into the line of a plate that is out: Escape goes to normal
    mode with the plate still out and the line as it was, the keys edit,
    and Escape again is the line's own."""
    top = "root.panel('%s', '')" % name
    rig.wait_for(lambda: (_field(rig, top) or {}).get("keys"), 10, what="the keys in the line of %s" % name)
    # (sway gives the frame the keyboard a moment after it asks, or as it
    # is clicked)
    rig.settle(0.8)
    rig.click(*rig.probe("root.spot(%s)" % _first(top)))
    rig.settle(0.2)
    rig.type(text)
    rig.wait_for(lambda: _field(rig, top)["text"] == text, 5, what="the words in the line of %s" % name)
    rig.key("Escape")
    rig.wait_for(lambda: _field(rig, top)["mode"] == "normal", 5, what="normal mode in %s" % name)
    rig.settle(0.3)
    got = _field(rig, top)
    assert got == {"text": text, "mode": "normal", "keys": True, "tag": "N" if name == "apps" else "NORMAL"}, (name, got)
    assert rig.plates()[name] is True, "%s went with the first Escape" % name
    rig.type("0dw")
    rig.wait_for(lambda: _field(rig, top)["text"] == text.split(" ", 1)[1], 5, what="dw in %s" % name)


def check_vim_keys_in_the_plates_lines(rig):
    """The launcher's line (its own Vim keys off), the apparatus rack's
    and the clipboard log's: the first Escape is Vim's, the next puts the
    plate away or clears the line, as it did."""
    rig.probe("root.panel('launcher', '').forget()")
    try:
        assert rig.probe("Config.launcher.vimKeys") is False
        rig.ipc("launcher", "open")
        rig.wait_plate("launcher")
        _plate_line(rig, "launcher")
        rig.key("Escape")
        rig.wait_plate("launcher", False, 5)
        # opened again it types at once
        rig.ipc("launcher", "open")
        rig.wait_plate("launcher")
        rig.wait_for(lambda: (_field(rig, "root.panel('launcher', '')") or {}).get("mode") == "insert", 5, what="insert mode, opened anew")
        # its own keys on, these stand aside (two would fight over Escape)
        rig.write_config({"launcher": {"vimKeys": True}})
        rig.wait_probe("Config.launcher.vimKeys", True)
        rig.key("Escape")
        rig.wait_probe("root.panel('launcher', '').vimNormal", True)
        assert _field(rig, "root.panel('launcher', '')")["mode"] == "insert"
        rig.ipc("launcher", "close")
        rig.wait_plate("launcher", False, 5)

        rig.ipc("apps", "open")
        rig.wait_plate("apps")
        _plate_line(rig, "apps")
        rig.key("Escape")
        rig.wait_plate("apps", False, 5)

        rig.ipc("tools", "clipboard")
        rig.wait_plate("tools")
        _plate_line(rig, "tools")
        rig.key("Escape")
        rig.wait_for(lambda: _field(rig, "root.panel('tools', '')")["text"] == "", 5, what="the line cleared")
        assert rig.plates()["tools"] is True
        rig.key("Escape")
        rig.wait_plate("tools", False, 5)
    finally:
        rig.write_config({"launcher": {"vimKeys": False}})
        rig.wait_probe("Config.launcher.vimKeys", False)
        for name in ("launcher", "apps", "tools"):
            rig.ipc(name, "close")
        rig.probe("root.panel('launcher', '').forget()")


def _place(rig, field):
    """[where the cursor is, or the letter it is on in normal mode; the
    length of the text]"""
    return rig.probe("(f => [f.selectionStart !== f.selectionEnd ? f.selectionStart : f.cursorPosition, f.text.length])(%s)" % field)


def check_escape_leaves_the_cursor_where_it_was(rig):
    """Escape with the cursor in the middle of what is typed: it goes one
    to the left, as Vim's does, and not to the end of the text; at the
    start it stays. In the launcher's line with its own Vim keys and with
    every field's, the apparatus rack's, the clipboard log's, and the
    shift log's two kinds of box."""
    line = "root.find(root.panel('launcher', ''), 'objectName', 'launcherLine')"

    def goes(field, normal, insert):
        rig.settle(0.3)
        rig.type("one two three")
        rig.wait_for(lambda: _place(rig, field)[1] == 13, 5, what="the words typed")
        for at, want in ((5, 4), (0, 0), (13, 12)):
            rig.probe("(%s.cursorPosition = %d, true)" % (field, at))
            rig.key("Escape")
            rig.wait_for(lambda: rig.probe(normal), 5, what="normal mode")
            rig.settle(0.2)
            assert _place(rig, field) == [want, 13], "%s: Escape at %d went to %s" % (field, at, _place(rig, field))
            rig.type("i")
            rig.wait_for(lambda: rig.probe(insert), 5, what="insert mode")
            assert _place(rig, field) == [want, 13], "%s: i at %d went to %s" % (field, want, _place(rig, field))

    def plate(name, own=False):
        top = "root.panel('%s', '')" % name
        field = line if name == "launcher" else _first(top) + ".field"
        rig.wait_for(lambda: rig.probe(field + ".focus"), 10, what="the keys in the line of " + name)
        rig.settle(0.8)
        rig.click(*rig.probe("root.spot(%s)" % field))
        if own:
            goes(field, top + ".vimNormal", "!%s.vimNormal" % top)
        else:
            goes(field, _first(top) + ".mode === 'normal'", _first(top) + ".mode === 'insert'")

    rig.probe("root.panel('launcher', '').forget()")
    log._fresh(rig)
    try:
        for own in (True, False):
            rig.write_config({"launcher": {"vimKeys": own}})
            rig.wait_probe("Config.launcher.vimKeys", own)
            rig.ipc("launcher", "open")
            rig.wait_plate("launcher")
            plate("launcher", own)
            rig.probe("root.panel('launcher', '').forget()")
            rig.ipc("launcher", "close")
            rig.wait_plate("launcher", False, 5)
        for call, name in ((("apps", "open"), "apps"), (("tools", "clipboard"), "tools")):
            rig.ipc(*call)
            rig.wait_plate(name)
            plate(name)
            rig.ipc(name, "close")
            rig.wait_plate(name, False, 5)
        win = log._open(rig)
        log._orders_tab(rig, win)
        for name in ("orderEntry", "orderDescription"):
            rig.click(*log._at(rig, win, name))
            goes("root.find(%s, 'objectName', '%s')" % (log.PANE, name), _vim(name) + ".mode === 'normal'", _vim(name) + ".mode === 'insert'")
    finally:
        rig.write_config({"launcher": {"vimKeys": False}})
        rig.wait_probe("Config.launcher.vimKeys", False)
        for name in ("launcher", "apps", "tools"):
            rig.ipc(name, "close")
        rig.probe("root.panel('launcher', '').forget()")
        log._shut(rig)


def check_vim_keys_leave_a_form_open(rig):
    """The calendar's form: Escape in its title is Vim's and the form
    stays with what was typed; again, and the form goes as it did."""
    form = "Agenda.pane.editing"
    rig.ipc("tools", "run", "calendar")
    try:
        rig.wait_probe("Agenda.pane !== null", True, 10)
        rig.settle(0.8)
        x, y, w, _h = [v["rect"] for v in rig.windows()][0]
        rig.click(x + w // 2, y + 24)
        rig.settle(0.3)
        rig.key_until("n", lambda: rig.probe(form) == "new", what="the form for a new entry")
        rig.wait_for(lambda: _field(rig, "Agenda.pane")["keys"], 5, what="the keys in the title")
        rig.type("oil the door")
        rig.key("Escape")
        rig.wait_for(lambda: _field(rig, "Agenda.pane")["mode"] == "normal", 5, what="normal mode")
        rig.settle(0.3)
        assert rig.probe(form) == "new", "the first Escape put the form away"
        rig.type("bbcwshut")
        rig.wait_for(lambda: _field(rig, "Agenda.pane")["text"] == "oil shut door", 5, what="cw in the title")
        rig.key("Escape")
        rig.wait_for(lambda: _field(rig, "Agenda.pane")["mode"] == "normal", 5, what="normal mode again")
        # another entry clicked with the form still up: it types at once,
        # and u has nothing of the last one's to bring back
        rig.probe("(Agenda.pane.begin(''), true)")
        got = _field(rig, "Agenda.pane")
        assert (got["text"], got["mode"]) == ("", "insert"), got
        rig.type("lamp")
        rig.key("Escape")
        rig.wait_for(lambda: _field(rig, "Agenda.pane")["mode"] == "normal", 5, what="normal mode in the next entry")
        rig.type("uu")
        rig.settle(0.3)
        assert _field(rig, "Agenda.pane")["text"] == "", _field(rig, "Agenda.pane")
        rig.key("Escape")
        rig.wait_probe(form, "")
    finally:
        rig.probe("(Agenda.pane && Agenda.pane.cancel(), true)")
        rig.probe("(Agenda.windowOpen = false, true)")


CONTROLS = """import QtQuick
import qs.config
import qs.components
import qs.modules.settings
Rectangle {
    id: made
    property real number: 12
    property var word: "alpha"
    property var list: ["first row", "second row"]
    property alias spin: spin
    property alias combo: combo
    property alias rows: rows
    property alias line: line
    property alias secret: secret
    property alias shown: shown
    z: 1000
    width: Tokens.t(400)
    height: Tokens.t(300)
    color: "black"
    Column {
        x: Tokens.t(20)
        y: Tokens.t(20)
        spacing: Tokens.t(10)
        SetSpin { id: spin; objectName: "madeSpin"; number: made.number; max: 9999; onPicked: n => made.number = n }
        SetCombo { id: combo; objectName: "madeCombo"; free: true; options: ["alpha", "alphabet", "beta"]; value: made.word; onPicked: v => made.word = v }
        ListEditor { id: rows; objectName: "madeRows"; items: made.list; onPicked: l => made.list = l }
        SetField { id: line; objectName: "madeLine"; scratch: true }
        SetField { id: secret; objectName: "madeSecret"; scratch: true; echoMode: TextInput.Password }
        TextInput { id: shown; objectName: "madeShown"; readOnly: true; text: "read"; color: "white"
            Keys.forwardTo: [shownVim]
            VimField { id: shownVim }
        }
    }
}"""


def check_vim_keys_in_the_form_controls(rig):
    """The number box, the box with a list (typed in), a row of a list
    editor: the keys edit, an edit is set as one typed is, and Escape does
    not put it back the first time. A password and a text that is only read
    take none."""
    log._fresh(rig)
    made = "root.made[root.made.length - 1]"
    ctl = made + ".%s"
    try:
        win = log._open(rig)
        rig.probe("(m => { m.parent = %s; return true; })(root.make(%s))" % (log.PANE, json.dumps(CONTROLS)))
        rig.settle(0.3)

        # the keys to another field and back: Vim's cursor is on the letter
        # it was on, not on the next (a field that loses them lets go of its
        # selection, with its cursor at the end of it). Before anything is
        # typed: wtype's keyboard goes with it, and with none the window
        # moves its focus with no word to the fields
        got = rig.probe("""((m, v) => {
            const f = v.field, out = [];
            f.forceActiveFocus();
            f.text = "abc";
            v.feedAll("<Esc>0");
            out.push(f.activeFocus);
            m.secret.forceActiveFocus();
            out.push(f.activeFocus);
            f.forceActiveFocus();
            v.feedAll("x");
            return [...out, f.text];
        })(%s, %s)""" % (made, _first(ctl % "line")))
        assert got == [True, False, "bc"], "[keys, keys gone, x after them] is %s" % got

        def into(name, dx=0):
            at = log._at(rig, win, name)
            rig.click(at[0] + dx, at[1])
            rig.wait_for(lambda: _field(rig, ctl % name[4:].lower())["keys"], 5, what="the keys in " + name)

        # the number: small, so one letter tells the mode; at the left, off
        # the digits
        into("madeSpin")
        rig.key("End")
        rig.type("34")
        rig.key("Escape")
        rig.wait_for(lambda: _field(rig, ctl % "spin")["mode"] == "normal", 5, what="normal mode in the number")
        got = _field(rig, ctl % "spin")
        assert got == {"text": "1234", "mode": "normal", "keys": True, "tag": "N"}, got
        assert rig.probe("(v => root.find(v, 'objectName', 'vimTag').x)(%s)" % _first(ctl % "spin")) == 0
        rig.type("0x")
        rig.wait_for(lambda: _field(rig, ctl % "spin")["text"] == "234", 5, what="x in the number")
        rig.key("Return")
        rig.wait_probe(made + ".number", 234)

        # the box with a list: what is taken out stays out (the box fills
        # in the rest of a word it knows as one types)
        into("madeCombo", -20)
        rig.key("End")
        rig.key("Escape")
        rig.wait_for(lambda: _field(rig, ctl % "combo")["mode"] == "normal", 5, what="normal mode in the box")
        rig.type("x")
        rig.wait_for(lambda: _field(rig, ctl % "combo")["text"] == "alph", 5, what="x in the box")
        rig.type("ccgamma")
        rig.wait_for(lambda: _field(rig, ctl % "combo")["text"] == "gamma", 5, what="cc in the box")
        rig.key("Return")
        rig.wait_probe(made + ".word", "gamma")

        # a row of a list
        rows = _first(ctl % "rows")
        at = rig.probe("root.spot(%s)" % rows)
        rig.click(win["rect"][0] + at[0], win["rect"][1] + at[1])
        rig.wait_for(lambda: _field(rig, ctl % "rows")["keys"], 5, what="the keys in the row")
        rig.key("Escape")
        rig.wait_for(lambda: _field(rig, ctl % "rows")["mode"] == "normal", 5, what="normal mode in the row")
        assert _field(rig, ctl % "rows")["text"] == "first row"
        rig.type("0dw")
        rig.key("Return")
        rig.wait_probe(made + ".list", ["row", "second row"])

        # a password: typed as ever, Escape or not
        into("madeSecret")
        rig.type("abc")
        rig.key("Escape")
        rig.type("dd")
        rig.wait_probe(ctl % "secret" + ".text", "abcdd")
        assert _field(rig, ctl % "secret")["mode"] == "insert"
        assert rig.probe(_first(made + ".shown") + ".on") is False
    finally:
        rig.probe("(root.made.length && %s.destroy(), root.made = root.made.slice(0, -1), true)" % made)
        log._shut(rig)


KEPT = """import QtQuick
import qs.config
import qs.components
import qs.modules.settings
Rectangle {
    id: made
    property real whole: 12
    property real part: 1.5
    property var word: "Alpha"
    property var list: [30, 10]
    // everything a control asked to have set
    property var asked: []
    // each text a field shows, and whether it had the keys then
    property var seen: []
    function watch(field) {
        seen = [];
        asked = [];
        field.textChanged.connect(() => made.seen.push([field.text, field.activeFocus]));
    }
    property alias spin: spin
    property alias real: real
    property alias combo: combo
    property alias rows: rows
    z: 1000
    width: Tokens.t(400)
    height: Tokens.t(300)
    color: "black"
    Column {
        x: Tokens.t(20)
        y: Tokens.t(20)
        spacing: Tokens.t(10)
        SetSpin { id: spin; number: made.whole; min: 5; max: 20; onPicked: n => { made.asked.push(n); made.whole = n; } }
        SetSpin { id: real; number: made.part; min: -5; max: 1500; decimals: 2; onPicked: n => { made.asked.push(n); made.part = n; } }
        SetCombo { id: combo; free: true; options: ["Alpha", "beta"]; value: made.word; onPicked: v => { made.asked.push(v); if (v !== "gamma") made.word = v; } }
        ListEditor { id: rows; numeric: true; min: 5; max: 50; items: made.list; onPicked: l => { made.asked.push(l); made.list = l; } }
    }
}"""


def check_a_form_control_shows_the_value_it_has(rig):
    """What is no number sets nothing in a number box (cleared, a lone
    minus sign, 1,234), whether Enter is pressed or the box is left, and
    what is out of range sets the nearest there is; the box then shows the
    value it has, as do a row of a list of numbers and a box with a list
    whose word was not taken."""
    log._fresh(rig)
    made = "root.made[root.made.length - 1]"
    try:
        win = log._open(rig)
        rig.probe("(m => { m.parent = %s; return true; })(root.make(%s))" % (log.PANE, json.dumps(KEPT)))
        rig.settle(0.3)

        def field(name):
            return _field(rig, "%s.%s" % (made, name))

        names = {"-": "minus", ".": "period", ",": "comma"}

        def typed(name, prop, text, left, value, shown, asked, by=("ctrl+a", "BackSpace")):
            """All of the box taken out and `text` typed, then Enter or the
            box left: the value, the box's text, and what it asked to have
            set. In one run of keys: the window has no keyboard as wtype
            ends, which is the box left, by the whole window."""
            top = _first("%s.%s" % (made, name))
            what = "%s, %r typed and %s" % (name, text, "the box left" if left else "Enter")
            at = rig.probe("root.spot(%s)" % top)
            rig.click(win["rect"][0] + at[0], win["rect"][1] + at[1])
            rig.wait_for(lambda: field(name)["keys"], 5, what="the keys in " + name)
            rig.probe("(%s.watch(%s.field), true)" % (made, top))
            rig.key(*by, *[names.get(c, c) for c in text], *([] if left else ["Return"]))
            rig.settle(0.3)
            seen = rig.probe(made + ".seen")
            assert [text, True] in seen, "%s: the box had only %s" % (what, seen)
            got = rig.probe("[%s.%s, %s.field.text, %s.asked]" % (made, prop, _first("%s.%s" % (made, name)), made))
            assert got == [value, shown, asked], "%s: [value, shown, set] is %s, not %s" % (what, got, [value, shown, asked])
            # (put right by Enter itself, not by the keyboard going after it)
            assert left or [shown, True] in seen[seen.index([text, True]):], "%s: the box had %s" % (what, seen)

        for left in (True, False):
            # nothing in it: 12 stays, not 0 nor the least there may be
            typed("spin", "whole", "", left, 12, "12", [])
            # over the most and under the least, first from another value,
            # then with the value there already
            typed("spin", "whole", "55", left, 20, "20", [20])
            typed("spin", "whole", "55", left, 20, "20", [])
            typed("spin", "whole", "2", left, 5, "5", [5])
            typed("spin", "whole", "2", left, 5, "5", [])
            typed("spin", "whole", "012", left, 12, "12", [12])
            typed("spin", "whole", "012", left, 12, "12", [])
            typed("real", "part", "", left, 1.5, "1.50", [])
            typed("real", "part", "-", left, 1.5, "1.50", [])
            typed("real", "part", ".", left, 1.5, "1.50", [])
            typed("real", "part", "-2.25", left, -2.25, "-2.25", [-2.25])
            typed("real", "part", "-9", left, -5, "-5.00", [-5])
            typed("real", "part", ".5", left, 0.5, "0.50", [0.5])
            typed("real", "part", "1.5", left, 1.5, "1.50", [1.5])
            typed("real", "part", "1.5", left, 1.5, "1.50", [])
            # the box with a list: the word it has in other letters, and
            # one that is not taken
            typed("combo", "word", "alpha", left, "Alpha", "Alpha", [])
            typed("combo", "word", "gamma", left, "Alpha", "Alpha", ["gamma"])

        # 1,234 is no number here, and not 1
        typed("real", "part", "1,234", True, 1.5, "1.50", [])
        # Vim's dd clears it as well
        typed("spin", "whole", "", True, 12, "12", [], by=("Escape", "d", "d"))

        # the first row of the list of numbers, left
        typed("rows", "list", "", True, [30, 10], "30", [])
        typed("rows", "list", "99", True, [30, 10], "30", [])
        typed("rows", "list", "030", True, [30, 10], "30", [])
        typed("rows", "list", "40", True, [40, 10], "40", [[40, 10]])
        # and what the ADD key would add: a minus sign is none
        rig.probe("(m => { m.asked = []; m.rows.add('-'); m.rows.add('7'); return true; })(%s)" % made)
        assert rig.probe(made + ".list") == [40, 10, 7]
    finally:
        rig.probe("(root.made.length && %s.destroy(), root.made = root.made.slice(0, -1), true)" % made)
        log._shut(rig)


def check_vim_leaves_the_switcher_its_escape_while_held(rig):
    """Opened to be typed in, the switcher's line has the keys and the
    first Escape stays in it; held on Alt+Tab, Escape leaves at once."""
    rig.ipc("switcher", "open")
    try:
        rig.wait_probe("ShellState.switcherOpen", True)
        rig.settle(1.0)
        rig.type("zz")
        rig.key("Escape")
        rig.settle(0.4)
        assert rig.probe("ShellState.switcherOpen") is True, "the first Escape shut the switcher"
        rig.key("Escape")
        rig.wait_probe("ShellState.switcherOpen", False)
        rig.probe("(ShellState.switcher(1, true), true)")
        rig.wait_probe("ShellState.switcherOpen", True)
        rig.settle(1.0)
        rig.key("Escape")
        rig.wait_probe("ShellState.switcherOpen", False)
    finally:
        rig.ipc("switcher", "close")
