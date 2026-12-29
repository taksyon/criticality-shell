# tools/rig/checks/check_editor_markdown.py
"""A Markdown file laid out in the editor in place of its text (MarkdownPage
over CodeBuffer, Ctrl+Shift+V, the key at the end of the tabs, the VIEW
menu): what is typed and not only what is saved, with the keys to scroll it,
its task boxes ticked in the text, and back to the text for what goes by it.
Beside its own text in a split it follows the typing."""

import json
import os

RIG = {"group": "editor-markdown", "timeout": 120, "config": {"editor": {"restore": False, "vim": False, "lsp": False}}}

PANE = "Procedures.pane"
BUF = PANE + ".buffer"
TEXT = "# Pump log\n\nThe **rods** are in, see [the plan](plan.md).\n\n- [ ] prime it\n- [x] vent it\n\n" + "".join("Line %d of the log.\n\n" % n for n in range(60))
SEEN = "(function(b) { if (!b?.sheet) return null; const o = []; (function w(i) { if (!i.visible) return; if (i.getText && i.length > 0) o.push(i.getText(0, i.length)); for (const k of (i.children || [])) w(k); })(b.sheet); return o.join('\\n'); })(%s)"


# where the keys are, or come back to: the window has none itself for a
# moment after each key the rig presses
KEYS = "%s.keysLast === %%s" % PANE


def _rect(rig):
    return rig.wait_for(lambda: next((w["rect"] for w in rig.windows() if w["title"] == "Procedures"), None), 5, what="the editor's window")


def _at(rig, name):
    at = rig.wait_for(lambda: rig.spot("objectName", name, top=PANE), 5, what=name)
    rect = _rect(rig)
    return (rect[0] + at[0], rect[1] + at[1])


def _open(rig, name, text):
    path = os.path.join(rig.home, "md", name)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    if text is not None:
        with open(path, "w") as f:
            f.write(text)
    rig.ipc("editor", "open", path)
    rig.wait_probe("(%s?.path ?? '') === %s && Procedures.windowOpen" % (BUF, json.dumps(path)), True, 10)
    rig.settle(1.0)
    rect = _rect(rig)
    rig.click(rect[0] + rect[2] - 60, rect[1] + rect[3] // 2)
    rig.wait_probe(BUF + ".edit.activeFocus", True, 5)
    return path


def _close(rig):
    rig.probe("(function(p) { p.unsplit(); while (p.buffers.length > 0) p.closeBuffer(0, true); return 1; })(%s)" % PANE)
    rig.ipc("editor", "close")


def check_a_markdown_file_is_laid_out(rig):
    """The key at the end of the tabs, there for Markdown alone, and
    Ctrl+Shift+V change the text for its page and back, as far down as it
    was; the page has the keys: they scroll it, and a letter goes nowhere.
    Escape, find and a line gone to show the text."""
    mark = rig.mark()
    try:
        _open(rig, "plain.txt", "# not one\n")
        assert rig.spot("objectName", "editorRender", top=PANE) is None, "a key to lay out a plain text file"
        rig.key("ctrl+shift+v")
        rig.settle(0.3)
        assert rig.probe(BUF + ".paged") is False
        _open(rig, "log.md", TEXT)
        rig.shot("editor-md-text")
        rig.click(*_at(rig, "editorRender"))
        seen = rig.wait_for(lambda: rig.probe(SEEN % BUF), 5, what="the page")
        assert "Pump log" in seen and "# Pump log" not in seen and "The rods are in, see the plan." in seen, seen[:200]
        assert rig.probe(BUF + ".edit.visible") is False, "the text under its page"
        rig.settle(0.4)
        rig.shot("editor-md-page")
        assert rig.probe(KEYS % (BUF + ".sheet")) is True
        view = BUF + ".sheet.view.contentY"
        for key, test in (("Page_Down", lambda y: y > 200), ("Home", lambda y: y == 0), ("Down", lambda y: y > 0), ("End", lambda y: y > 400)):
            rig.key(key)
            rig.wait_probe(view, test, 4)
        rig.type("zzz")
        rig.settle(0.3)
        assert rig.probe(BUF + ".edit.text") == TEXT and rig.probe(BUF + ".dirty") is False, "typed into the text unseen"
        rig.key("ctrl+shift+v")
        rig.wait_probe("[%s.paged, %s, %s.sheet]" % (BUF, KEYS % (BUF + ".edit"), BUF), [False, True, None], 5)
        rig.wait_probe("%s.flick.contentY > 300" % BUF, True, 3)
        # what goes by the text shows it
        for act in (lambda: rig.key("Escape"), lambda: rig.key("ctrl+f"), lambda: rig.probe("(%s.goTo(8, 0), 1)" % BUF)):
            rig.probe("%s.toggleRendered()" % PANE)
            rig.wait_probe(BUF + ".sheet !== null", True, 3)
            rig.settle(0.3)
            act()
            rig.wait_probe(BUF + ".paged", False, 5)
        # find keeps the keys: what is looked for is not typed in the text
        rig.key("Escape")
        rig.settle(0.3)
        rig.key("ctrl+shift+v")
        rig.wait_probe(BUF + ".sheet !== null", True, 3)
        rig.settle(0.3)
        rig.key("ctrl+f")
        rig.settle(0.4)
        rig.type("rods")
        rig.settle(0.4)
        assert rig.probe("%s.finder.mode" % PANE) == "find"
        assert rig.probe(BUF + ".edit.text") == TEXT, "looked for, and typed into the text"
        # and goes as the page comes over what it goes by
        rig.probe("%s.toggleRendered()" % PANE)
        rig.wait_probe("[%s.finder.mode, %s]" % (PANE, KEYS % (BUF + ".sheet")), ["", True], 4)
        # a place gone back to is in the text
        there = json.dumps({"path": rig.probe(BUF + ".path"), "pos": 40})
        rig.probe("(%s.goPlace(%s), 1)" % (PANE, there))
        rig.wait_probe("[%s.paged, %s.edit.cursorPosition]" % (BUF, BUF), [False, 40], 4)
        # and from the menu
        rig.click(*_at(rig, "editorMenuKey"))
        rig.wait_probe(PANE + ".menuOut", True, 3)
        rig.settle(0.5)
        bar = "root.find(%s, 'objectName', 'editorMenuBar')" % PANE
        rect, at = _rect(rig), rig.wait_for(lambda: rig.spot("text", "View", top=bar), 3, what="VIEW")
        rig.click(rect[0] + at[0], rect[1] + at[1])
        rig.wait_probe("!!%s?.menuAt(2)?.visible" % bar, True, 3)
        at = rig.wait_for(lambda: rig.spot("text", "Markdown laid out", top="%s.menuAt(2)" % bar), 3, what="its row")
        rig.shot("editor-md-menu")
        rig.click(rect[0] + at[0], rect[1] + at[1])
        rig.wait_probe(BUF + ".paged", True, 3)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _close(rig)


def check_a_box_is_ticked_in_the_text(rig):
    """A task's box pressed on the page is ticked in the text, unsaved, as
    one step that Ctrl+Z takes back."""
    mark = rig.mark()
    try:
        path = _open(rig, "tasks.md", TEXT)
        rig.key("ctrl+shift+v")
        rig.wait_probe(BUF + ".sheet !== null", True, 5)
        rig.settle(0.4)
        rig.probe("root.find(%s.sheet, 'objectName', 'editorPage').tick(0, true)" % BUF)
        ticked = TEXT.replace("- [ ] prime", "- [x] prime")
        rig.wait_probe(BUF + ".edit.text === " + json.dumps(ticked), True, 5)
        assert rig.probe(BUF + ".dirty") is True and rig.probe(BUF + ".paged") is True
        with open(path) as f:
            assert f.read() == TEXT, "written unasked"
        rig.key("ctrl+shift+v")
        rig.wait_probe(KEYS % (BUF + ".edit"), True, 5)
        rig.key("ctrl+z")
        rig.wait_probe(BUF + ".edit.text === " + json.dumps(TEXT), True, 5)
        # a file that is only read keeps its text, and its box
        rig.probe("%s.closeBuffer(0, true)" % PANE)
        os.chmod(path, 0o444)
        _open(rig, "tasks.md", None)
        assert rig.probe(BUF + ".edit.readOnly") is True
        rig.key("ctrl+shift+v")
        rig.wait_probe(BUF + ".sheet !== null", True, 5)
        rig.settle(0.4)
        rig.probe("root.find(%s.sheet, 'objectName', 'editorPage').tick(0, true)" % BUF)
        rig.settle(0.4)
        assert rig.probe(BUF + ".edit.text") == TEXT and rig.probe(BUF + ".dirty") is False, "a box ticked in a file only read"
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _close(rig)


def check_the_page_follows_the_typing_beside_it(rig):
    """One file in both panes, one of them its page: what is typed in the
    text is on the page a moment later, and the page is kept where it is.
    One of them closed, the other is as it was, its page as far down."""
    mark = rig.mark()
    try:
        _open(rig, "both.md", TEXT)
        rig.key("ctrl+shift+v")
        rig.wait_probe(BUF + ".sheet !== null", True, 5)
        rig.probe("%s.splitSame('beside', false)" % PANE)
        rig.wait_probe("%s.splitShown && !!%s.view" % (PANE, PANE), True, 5)
        rig.settle(0.6)
        panes = "[%s.view, %s.buffers[0]]" % (PANE, PANE)
        text, page = ("%s.find(b => %sb.paged)" % (panes, n) for n in ("!", ""))
        assert rig.probe("%s.map(b => b.paged)" % panes).count(True) == 1, "both, or none, laid out"
        rig.probe("(%s.focusText(), 1)" % text)
        rig.wait_probe(KEYS % (text + ".edit"), True, 5)
        rig.key("ctrl+Home")
        rig.type("Night shift ")
        rig.wait_for(lambda: "Night shift # Pump log" in (rig.probe(SEEN % page) or "") or None, 5, what="what was typed, on the page")
        rig.shot("editor-md-split")
        assert rig.probe(KEYS % (text + ".edit")) is True, "the page took the keys"
        # the text's pane closed, then (split again) the page's
        far = 400
        rig.probe("(function(b) { b.sheet.view.contentY = %d; return 1; })(%s)" % (far, page))
        assert rig.probe("%s.paged" % BUF) is False
        rig.probe("%s.closePane()" % PANE)
        rig.wait_probe("[%s.splitShown, %s.paged]" % (PANE, BUF), [False, True], 4)
        rig.wait_probe("%s.sheet?.view.contentY ?? 0" % BUF, lambda y: abs(y - far) < 30, 4)
        rig.probe("%s.splitSame('beside', false)" % PANE)
        rig.wait_probe("%s.splitShown && !!%s.view" % (PANE, PANE), True, 5)
        rig.settle(0.6)
        rig.probe("(%s.focusText(), 1)" % page)
        rig.wait_probe("%s.paged" % BUF, True, 4)
        rig.probe("%s.closePane()" % PANE)
        rig.wait_probe("[%s.splitShown, %s.paged]" % (PANE, BUF), [False, False], 4)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _close(rig)
