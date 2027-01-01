# tools/rig/checks/check_editor_header.py
"""The editor's header: the menu key at the top left, the key
sliding the menu bar out (FILE, EDIT, VIEW, HELP), a menu dropping down
from it, its rows doing what the editor's keys do, and the keys back in
the editor once it goes. And the code's face: monospaced with a sans panel
font, or editor.font's, with the cursor where the face's metrics say, and
the same face in the hover card's code, Vim's block cursor and command
line, the completions and a Vim tab."""

import json
import os
import shutil
import subprocess

from rig import Skip

RIG = {"group": "editor-header", "timeout": 120}

PANE = "Procedures.pane"
BAR = "root.find(%s, 'objectName', 'editorMenuBar')" % PANE


def _rect(rig):
    def read():
        found = [w["rect"] for w in rig.windows() if w["title"] == "Procedures"]
        return found[0] if found else None

    return rig.wait_for(read, 5, what="the editor's window")


def _at(rig, name):
    at = rig.wait_for(lambda: rig.spot("objectName", name, top=PANE), 5, what=name)
    rect = _rect(rig)
    return (rect[0] + at[0], rect[1] + at[1])


def _open(rig):
    rig.ipc("editor", "open", rig.home)
    rig.wait_probe(PANE + " !== null && Procedures.windowOpen", True, 8)
    rect = _rect(rig)
    # (sway gives the window the clicks after the first: one on a quiet
    # spot of the body)
    rig.settle(1.0)
    rig.click(rect[0] + rect[2] // 2, rect[1] + rect[3] // 2)
    rig.settle(0.3)


def _menu_shown(rig, i):
    # (the bar is unloaded once it has gone in, and its menus with it)
    return rig.probe("!!%s?.menuAt(%d)?.visible" % (BAR, i))


def check_menu_key_slides_the_bar_out(rig):
    """The menu bar is in until the menu key is pressed, out after, and in
    again at a second press; the name beside the key gives way to the bar
    and is back after."""
    mark = rig.mark()
    _open(rig)
    try:
        assert rig.probe(PANE + ".menuOut") is False
        assert rig.spot("objectName", "editorMenuBar", top=PANE) is None, "the menu bar shows before the key is pressed"
        # with no file open the status strip is gone
        if rig.probe("%s.buffer === null && %s.term === null" % (PANE, PANE)):
            assert rig.probe("root.find(%s, 'objectName', 'editorStatus') === null" % PANE), "the status strip shows with no file open"
        rig.click(*_at(rig, "editorMenuKey"))
        rig.wait_probe(PANE + ".menuOut", True, 3)
        rig.wait_for(lambda: rig.spot("objectName", "editorMenuBar", top=PANE), 3, what="the menu bar out")
        rig.wait_probe("root.find(%s, 'text', 'PROCEDURES') === null" % PANE, True)
        rig.click(*_at(rig, "editorMenuKey"))
        rig.wait_probe(PANE + ".menuOut", False, 3)
        rig.wait_probe("root.find(%s, 'text', 'PROCEDURES') !== null" % PANE, True)
        # nothing unsaved: no line and no lamp at the right
        assert rig.probe("[root.find(%s, 'objectName', 'paneLine')?.text ?? '', root.find(%s, 'objectName', 'paneLamp') === null]" % (PANE, PANE)) == ["", True], "the header says something with nothing unsaved"
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("editor", "close")


def check_menu_row_takes_and_gives_the_keys_back(rig):
    """A click on VIEW drops its menu; Down and Enter take its first row
    (the file tree), which goes away, the menu with the bar; Ctrl+B then
    works in the editor, so the keys came back to it."""
    mark = rig.mark()
    _open(rig)
    try:
        rig.click(*_at(rig, "editorMenuKey"))
        rig.wait_probe(PANE + ".menuOut", True, 3)
        rig.settle(0.5)
        tree = rig.probe(PANE + ".treeShown")
        view = rig.wait_for(lambda: rig.spot("text", "View", top=BAR), 3, what="VIEW")
        rect = _rect(rig)
        rig.click(rect[0] + view[0], rect[1] + view[1])
        rig.wait_for(lambda: _menu_shown(rig, 2), 3, what="the VIEW menu down")
        rig.key("Down")
        rig.key("Return")
        rig.wait_probe(PANE + ".treeShown", not tree, 3)
        rig.wait_probe(PANE + ".menuOut", False, 3)
        assert not _menu_shown(rig, 2)
        rig.settle(0.3)
        rig.key("ctrl+b")
        rig.wait_probe(PANE + ".treeShown", tree, 3)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("editor", "close")


def check_the_tree_folds_away(rig):
    """The key at the end of the side's tabs puts the file tree away and
    the code has its room; one at the head of the file tabs brings it
    back, and is there only then. With nothing open the keys do not stay
    in the tree that is away (Delete there trashes a file)."""
    mark = rig.mark()
    with open(os.path.join(rig.home, "fold.txt"), "w") as f:
        f.write("one line\n")
    _open(rig)
    try:
        rig.ipc("editor", "open", os.path.join(rig.home, "fold.txt"))
        rig.wait_probe("%s.buffer !== null" % PANE, True, 5)
        rig.settle(0.5)
        wide = lambda: rig.probe("%s.buffer.edit.mapToItem(null, 0, 0).x" % PANE)
        assert rig.probe(PANE + ".treeShown") is True
        x = wide()
        assert rig.spot("objectName", "editorSideOut", top=PANE) is None, "a key to bring out a tree that is out"
        rig.shot("editor-side-out")
        rig.click(*_at(rig, "editorSideFold"))
        rig.wait_probe(PANE + ".treeShown", False, 3)
        rig.wait_for(lambda: wide() < x - 100 or None, 3, what="the code to take the tree's room")
        rig.settle(0.4)
        rig.shot("editor-side-folded")
        rig.click(*_at(rig, "editorSideOut"))
        rig.wait_probe(PANE + ".treeShown", True, 3)
        rig.wait_for(lambda: abs(wide() - x) < 1 or None, 3, what="the code back in its place")
        # the key clear of the tabs beside it at the narrowest
        was = rig.probe(PANE + ".treeWidth")
        rig.probe("(%s.treeWidth = 1, 1)" % PANE)
        rig.settle(0.6)
        a, b = (rig.probe("(function(i) { return [i.mapToItem(null, 0, 0).x, i.mapToItem(null, i.width, 0).x]; })(root.find(%s, 'objectName', '%s'))" % (PANE, n)) for n in ("editorSide-git", "editorSideFold"))
        rig.probe("(%s.treeWidth = %r, 1)" % (PANE, was))
        assert a[1] <= b[0], "the last tab ends at %.0f, the key to fold begins at %.0f" % (a[1], b[0])
        rig.settle(0.5)
        rig.probe("(function(p) { while (p.buffers.length > 0) p.closeBuffer(0, true); p.focusSide(); return 1; })(%s)" % PANE)
        rig.wait_probe(PANE + ".keysIn", "side", 3)
        rig.key("ctrl+b")
        rig.wait_probe(PANE + ".treeShown", False, 3)
        rig.settle(0.4)
        assert rig.probe(PANE + ".keysIn") != "side", "the keys stayed in the tree that is away"
        rig.key("ctrl+b")
        rig.wait_probe("[%s.treeShown, %s.keysIn]" % (PANE, PANE), [True, "side"], 3)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("editor", "close")


# ---- the code's face ---------------------------------------------------------

BUF = "Procedures.pane.buffer"
EDIT = BUF + ".edit"
FONT_FILE = "font-check.txt"
# a run of narrow letters, then wide ones: in a monospaced face the two
# runs take the same room
FONT_LINE = "iiiiWWWW"


def _gap(rig, a, b):
    """How far apart the layout puts positions a and b of the text, in px."""
    return rig.probe("%s.positionToRectangle(%d).x - %s.positionToRectangle(%d).x" % (EDIT, b, EDIT, a))


def _walk(rig, steps):
    """The cursor to the line's start, then `steps` to the right by the
    keys; how far it went from the line's start, in px."""
    rig.probe(BUF + ".focusText()")
    rig.key("ctrl+Home")
    rig.wait_probe(EDIT + ".cursorPosition", 0, 3)
    for _ in range(steps):
        rig.key("Right")
    rig.wait_probe(EDIT + ".cursorPosition", steps, 3)
    return rig.probe("%s.cursorRectangle.x - %s.positionToRectangle(0).x" % (EDIT, EDIT))


def _measure(rig, family, text, px=BUF + ".codePx"):
    """The width of `text` in `family` at the code's size (or the size the
    expression px gives), measured in the shell apart from the editor."""
    return rig.probe(
        "(function() { const m = Qt.createQmlObject('import QtQuick\\nFontMetrics {}', Procedures.pane); m.font.family = %s; m.font.pixelSize = %s; const w = m.advanceWidth(%s); m.destroy(); return w; })()"
        % (json.dumps(family), px, json.dumps(text))
    )


def check_code_face(rig):
    """With a sans panel font and editor.font empty the code is still in a
    monospaced face (an "i" takes the room of a "W"); editor.font names
    the face it is in; and either way the cursor walked along a line lands
    where the code's own metrics say (the tabs, the block cursor and the
    scroll margins go by them), and the find and replace fields are in the
    same face."""
    have = subprocess.run(["fc-list", ":", "family"], stdout=subprocess.PIPE, text=True).stdout.splitlines()
    for family in ("DejaVu Sans", "DejaVu Serif"):
        if family not in have:
            raise Skip("no %s here" % family)
    path = os.path.join(rig.home, FONT_FILE)
    with open(path, "w") as f:
        f.write(FONT_LINE + "\n")
    panel = rig.probe("Config.appearance.font")
    mark = rig.mark()
    try:
        rig.write_config({"appearance": {"font": "DejaVu Sans"}, "editor": {"font": ""}})
        rig.wait_probe("Config.appearance.font", "DejaVu Sans")
        rig.ipc("editor", "open", path)
        rig.wait_probe(PANE + " !== null && Procedures.windowOpen", True, 8)
        rig.wait_probe("(%s?.path ?? '').endsWith(%s)" % (BUF, json.dumps(FONT_FILE)), True, 8)
        rig.wait_probe(EDIT + ".text", FONT_LINE + "\n", 5)
        assert rig.probe("root.find(%s, 'objectName', 'editorStatus') !== null" % PANE), "no status strip with a file open"
        family = rig.probe(EDIT + ".font.family")
        assert family != "DejaVu Sans", "the code is in the sans panel font"
        narrow, wide = _gap(rig, 0, 4), _gap(rig, 4, 8)
        assert narrow > 0 and abs(narrow - wide) < 0.5, "four i's take %r px and four W's %r: the code's face is not monospaced (%r)" % (narrow, wide, family)
        tabs = rig.probe("[%s.tabStopDistance, %s.doc.tabWidth]" % (EDIT, BUF))
        assert abs(tabs[0] - tabs[1] * narrow / 4) < 0.5, "a tab stop is %r px, %d characters take %r" % (tabs[0], tabs[1], tabs[1] * narrow / 4)
        went = _walk(rig, 6)
        step = rig.probe(BUF + ".charWidth")
        assert abs(went - 6 * step) < 1, "six to the right the cursor is %r px along, the code's metrics say %r" % (went, 6 * step)
        assert rig.probe("Procedures.face") == family
        # the find and replace fields hold code too
        rig.probe(PANE + ".find('replace')")
        field = "root.find(%s, 'hint', %s)?.font.family" % (PANE, "%s")
        rig.wait_probe(field % "'Find'", family, 3)
        assert rig.probe(field % "'Replace with'") == family
        rig.key("Escape")
        rig.wait_probe("root.find(%s, 'hint', 'Find') === null" % PANE, True, 3)
        assert rig.probe("Procedures.windowOpen") is True, "Escape closed the window"
        # larger, the metrics go with the size
        size = rig.probe("Config.editor.fontSize")
        rig.write_config({"editor": {"fontSize": size + 4}})
        rig.wait_probe(BUF + ".codePx", rig.probe("Math.max(6, Math.round(%d * Tokens.font.scale))" % (size + 4)), 5)
        went = _walk(rig, 6)
        step = rig.probe(BUF + ".charWidth")
        assert abs(went - 6 * step) < 1, "larger, six to the right the cursor is %r px along, the code's metrics say %r" % (went, 6 * step)
        rig.write_config({"editor": {"fontSize": size}})
        rig.wait_probe("Config.editor.fontSize", size, 5)

        rig.write_config({"editor": {"font": "DejaVu Serif"}})
        rig.wait_probe(EDIT + ".font.family", "DejaVu Serif", 5)
        assert rig.probe("Procedures.face") == "DejaVu Serif"
        narrow, wide = _gap(rig, 0, 4), _gap(rig, 4, 8)
        assert wide - narrow > 4, "four i's take %r px and four W's %r: DejaVu Serif isn't the face drawn" % (narrow, wide)
        went = _walk(rig, 6)
        want = _measure(rig, "DejaVu Serif", FONT_LINE[:6])
        assert abs(went - want) < 1, "six to the right the cursor is %r px along, DejaVu Serif says %r" % (went, want)
        space = _measure(rig, "DejaVu Serif", " ")
        assert abs(rig.probe(BUF + ".charWidth") - space) < 0.01, "the code's metrics aren't DejaVu Serif's"
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("editor", "close")
        rig.write_config({"appearance": {"font": panel}, "editor": {"font": "", "fontSize": 13}})
        try:
            os.remove(path)
        except OSError:
            pass


def _find(top, name):
    return "root.find(%s, 'objectName', %s)" % (top, json.dumps(name))


def _hover(rig, text, markdown, part):
    """The hover card put up with `text` (Markdown or not); its part
    named `part` ("word" for Markdown, "wordCode" for code):
    [its family, its text as laid out, what it would take on one line]."""
    rig.probe("%s.closeHover()" % PANE)
    rig.probe("%s.present(%s, 0, %s)" % (PANE, BUF, json.dumps({"text": text, "markdown": markdown})))
    return rig.wait_for(
        lambda: rig.probe("(function() { const w = %s; return w && w.visible && w.wide > 0 ? [w.font.family, w.written ?? w.getText(0, w.length), w.wide] : null; })()" % _find(PANE, part)),
        3,
        what="the hover card's " + part,
    )


def check_code_face_around(rig):
    """editor.font reaches all the editor shows code in, not the text
    alone: the hover card's code (a fenced block, inline code, a word sent
    as plain text) where a sans panel font and Qt's own fixed font would
    otherwise be; Vim's block cursor as wide as the character it is on in
    a proportional face; the Vim command line and its caret; the
    completions; and an nvim or Vim tab when Vim is here."""
    have = subprocess.run(["fc-list", ":", "family"], stdout=subprocess.PIPE, text=True).stdout.splitlines()
    for family in ("DejaVu Sans", "DejaVu Serif"):
        if family not in have:
            raise Skip("no %s here" % family)
    face = "DejaVu Serif"
    small = "Tokens.font.small"
    path = os.path.join(rig.home, FONT_FILE)
    other = os.path.join(rig.home, "font-check-vim.txt")
    for p in (path, other):
        with open(p, "w") as f:
            f.write(FONT_LINE + "\n")
    panel = rig.probe("Config.appearance.font")
    mark = rig.mark()
    try:
        rig.write_config({"appearance": {"font": "DejaVu Sans"}, "editor": {"font": "", "vim": False}})
        rig.wait_probe("Config.appearance.font", "DejaVu Sans")
        rig.ipc("editor", "open", path)
        rig.wait_probe(PANE + " !== null && Procedures.windowOpen", True, 8)
        rig.wait_probe("(%s?.path ?? '').endsWith(%s)" % (BUF, json.dumps(FONT_FILE)), True, 8)
        rig.wait_probe(EDIT + ".text", FONT_LINE + "\n", 5)
        mono = rig.probe("Procedures.face")
        # editor.font empty: a word sent as plain text is in the code's
        # monospaced face, not the sans panel font
        narrow = _hover(rig, "iiiiiiii", False, "wordCode")
        wide = _hover(rig, "WWWWWWWW", False, "wordCode")
        assert narrow[0] == mono, "a plain-text hover is in %r, the code in %r" % (narrow[0], mono)
        # (a laid-out word's width takes in the W's overhang: about a px)
        assert abs(narrow[2] - wide[2]) < 1.5, "in a plain-text hover eight i's take %r px and eight W's %r: not the code's monospaced face" % (narrow[2], wide[2])

        rig.write_config({"editor": {"font": face, "vim": True}})
        rig.wait_probe(EDIT + ".font.family", face, 5)
        rig.wait_probe(BUF + ".vim !== null", True, 5)

        # the hover card: a fenced block, inline code, a plain-text word
        for text, markdown, part, what in (
            ("Doc\n\n```c\niiiiiiii\n```", True, "wordCode", "a fenced block"),
            ("`iiiiiiii`", True, "word", "inline code"),
            ("iiiiiiii", False, "wordCode", "a plain-text word"),
        ):
            got = _hover(rig, text, markdown, part)
            want = _measure(rig, face, "iiiiiiii", small)
            assert abs(got[2] - want) < 1.5, "in the hover card %s takes %r px, %s says %r (%r)" % (what, got[2], face, want, got[1])
            if part == "wordCode":
                assert got[0] == face, "in the hover card %s is in %r" % (what, got[0])
        rig.probe("%s.closeHover()" % PANE)

        # Vim's block cursor on a W: as wide as the W is laid out
        rig.probe(BUF + ".focusText()")
        rig.key("0")
        rig.wait_probe(BUF + ".vimState.pos", 0, 3)
        for _ in range(5):
            rig.key("l")
        rig.wait_probe(BUF + ".vimState.pos", 5, 3)
        block = rig.wait_for(lambda: rig.probe("(function() { const b = %s; return b && b.visible ? b.width : null; })()" % _find(PANE, "vimBlock")), 3, what="Vim's block cursor")
        letter = _gap(rig, 5, 6)
        assert abs(block - letter) < 0.5, "Vim's block cursor on a W is %r px wide, the W %r" % (block, letter)

        # the command line: in the face, its caret where the face says
        rig.key("colon")
        rig.wait_probe("%s.vimState.line?.type ?? ''" % BUF, ":", 3)
        rig.type("iiWW")
        rig.wait_probe("%s.vimState.line?.text ?? ''" % BUF, "iiWW", 3)
        assert rig.probe(_find(PANE, "vimLineText") + ".font.family") == face
        at = rig.probe(_find(PANE, "vimLineCaret") + ".at")
        want = _measure(rig, face, ":iiWW", small)
        assert abs(at - want) < 1, "the command line's caret is %r px along, %s says %r" % (at, face, want)
        rig.key("Escape")
        rig.wait_probe("%s.vimState.line === null" % BUF, True, 3)
        assert rig.probe("Procedures.windowOpen") is True, "Escape closed the window"

        # the completions (at the line's start, so that none is narrowed out)
        rig.key("0")
        rig.wait_probe(EDIT + ".cursorPosition", 0, 3)
        rig.probe("%s.showCompletions(%s, 0, [{label: 'iiiiiiii', detail: 'WWWW', kind: 3}], false)" % (PANE, BUF))
        label = rig.wait_for(lambda: rig.probe("(function() { const l = %s; return l ? [l.font.family, l.implicitWidth] : null; })()" % _find(PANE, "completionLabel")), 3, what="a completion")
        assert label[0] == face, "a completion is in %r" % label[0]
        want = _measure(rig, face, "iiiiiiii", small)
        assert abs(label[1] - want) < 1.5, "a completion takes %r px, %s says %r" % (label[1], face, want)
        rig.probe(PANE + ".closeCompletion()")

        # a Vim tab (editor.engine), when Vim is here
        if shutil.which("vim"):
            rig.write_config({"editor": {"engine": "vim"}})
            rig.wait_probe("Config.editor.engine", "vim", 5)
            rig.ipc("editor", "open", other)
            rig.wait_probe(PANE + ".terms.length", 1, 5)
            term = "%s.terms[0]" % PANE
            assert rig.probe(_find(term, "engineTerm") + ".font.family") == face
            rig.wait_probe(term + ".running", True, 5)
            rig.settle(0.5)
            rig.probe("%s.close(false)" % term)
            rig.wait_probe(PANE + ".terms.length", 0, 8)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("%s?.closeHover()" % PANE)
        rig.probe("%s?.closeCompletion()" % PANE)
        rig.write_config({"editor": {"engine": "builtin"}})
        rig.probe("(%s?.terms ?? []).forEach(t => t.close(true))" % PANE)
        rig.ipc("editor", "close")
        rig.write_config({"appearance": {"font": panel}, "editor": {"font": "", "vim": False, "engine": "builtin"}})
        for p in (path, other):
            try:
                os.remove(p)
            except OSError:
                pass

