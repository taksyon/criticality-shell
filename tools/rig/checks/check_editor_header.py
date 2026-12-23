# tools/rig/checks/check_editor_header.py
"""The editor's header: the core and the menu key at the top left, the key
sliding the menu bar out (FILE, EDIT, VIEW, HELP), a menu dropping down
from it, its rows doing what the editor's keys do, and the keys back in
the editor once it goes. And the code's face: monospaced with a sans panel
font, or editor.font's, with the cursor where the face's metrics say."""

import json
import os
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
    again at a second press; the title stays at the right."""
    mark = rig.mark()
    _open(rig)
    try:
        assert rig.probe(PANE + ".menuOut") is False
        assert rig.spot("objectName", "editorMenuBar", top=PANE) is None, "the menu bar shows before the key is pressed"
        rig.click(*_at(rig, "editorMenuKey"))
        rig.wait_probe(PANE + ".menuOut", True, 3)
        rig.wait_for(lambda: rig.spot("objectName", "editorMenuBar", top=PANE), 3, what="the menu bar out")
        rig.wait_probe("root.find(%s, 'text', 'PROCEDURES') !== null" % PANE, True)
        rig.click(*_at(rig, "editorMenuKey"))
        rig.wait_probe(PANE + ".menuOut", False, 3)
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


def _measure(rig, family, text):
    """The width of `text` in `family` at the code's size, measured in the
    shell apart from the editor."""
    return rig.probe(
        "(function() { const m = Qt.createQmlObject('import QtQuick\\nFontMetrics {}', Procedures.pane); m.font.family = %s; m.font.pixelSize = %s.codePx; const w = m.advanceWidth(%s); m.destroy(); return w; })()"
        % (json.dumps(family), BUF, json.dumps(text))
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
        # zoomed, the metrics go with the size
        rig.probe("Procedures.zoomBy(4)")
        rig.wait_probe(BUF + ".codePx", rig.probe("Math.max(6, Math.round((Config.editor.fontSize + 4) * Tokens.font.scale))"), 3)
        went = _walk(rig, 6)
        step = rig.probe(BUF + ".charWidth")
        assert abs(went - 6 * step) < 1, "zoomed, six to the right the cursor is %r px along, the code's metrics say %r" % (went, 6 * step)
        rig.probe("Procedures.zoomBy(0)")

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
        rig.probe("Procedures.zoomBy(0)")
        rig.ipc("editor", "close")
        rig.write_config({"appearance": {"font": panel}, "editor": {"font": ""}})
        try:
            os.remove(path)
        except OSError:
            pass
