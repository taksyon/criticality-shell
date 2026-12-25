# tools/rig/checks/check_reader.py
"""DOCUMENT CONTROL, the Markdown reader: `reader file <path>` opens its
window on the file, laid out by the shared Markdown renderer (a heading
read without its #, a fenced block on the glass); EDIT swaps in the plain
text, READ lays out what was typed, and SAVE writes it to the file. What
was typed and not saved is kept through READ, the window shut and another
file asked for, until SAVE or REVERT; Ctrl+E, Ctrl+S and the path line
work from the keyboard, and Fuel handling's Open with opens a Markdown
file here. Headings and strong words take their colours
(assistant.markdown, MarkdownInk), and a colour given badly is the
scheme's own."""

import os

PLANT = "# Reactor log\n\nCore **stable**.\n\n- rods in\n- pumps on\n\n```python\ndef scram(): return 'now'\n```\n"
RIG = {"group": "reader", "files": {"home/notes/plant.md": PLANT, "home/notes/other.md": "# Other plant\n"}}

PANE = "Reader.pane"
BOX = "root.find(%s, 'objectName', 'readerBox')" % PANE
# the plain words of every paragraph the page laid out, and its code
WORDS = ("(function walk(i, name, out) { if (!i) return out; if (i.objectName === name && i.visible) out.push(i.getText(0, i.length));"
         " for (const k of (i.children || [])) walk(k, name, out); if (i.contentItem && i.contentItem !== i) walk(i.contentItem, name, out); return out; })(%s, %r, [])")


def _path(rig, name="plant.md"):
    return os.path.join(rig.home, "notes", name)


def _open(rig, name="plant.md", text=None):
    """The window up on a file of the scratch home, read (written first
    when `text` is given: the checks before may have saved over it)."""
    if text is not None:
        with open(_path(rig, name), "w") as f:
            f.write(text)
    rig.ipc("reader", "file", _path(rig, name))
    rig.wait_for(lambda: rig.probe("Reader.pane !== null"), 10, what="the pane")
    rig.wait_probe("Reader.path", _path(rig, name))
    rig.wait_probe("Reader.read", True)
    if text is not None:
        rig.wait_probe("Reader.text", text)


def _shut(rig):
    """Put the reader back as a check found it: nothing typed, reading, shut."""
    rig.probe("Reader.revert()")
    rig.probe("Reader.edit(false)")
    rig.ipc("reader", "close")
    rig.wait_for(lambda: rig.probe("Reader.pane === null"), 10, what="the window shut")


def _laid(rig, word):
    """The paragraphs on the page, once one of them has `word`."""
    return rig.wait_for(lambda: [p for p in rig.probe(WORDS % (PANE, "replyProse")) if word in p] or None, 10, what="%r laid out" % word)


def _at(rig, name):
    """Where on the screen the middle of a named item of the window is."""
    win = rig.wait_for(lambda: [w for w in rig.windows() if w["title"] == "Document control"][0], 10, what="the window")
    spot = rig.wait_for(lambda: rig.spot("objectName", name, top=PANE), 10, what=name)
    return round(win["rect"][0] + spot[0]), round(win["rect"][1] + spot[1])


def check_reader_lays_the_file_out(rig):
    mark = rig.mark()
    try:
        with open(_path(rig), "w") as f:
            f.write(PLANT)
        # (~ is the home folder)
        rig.ipc("reader", "file", "~/notes/plant.md")
        rig.wait_probe("Reader.windowOpen", True)
        rig.wait_probe("Reader.path", _path(rig))
        rig.wait_probe("Reader.text", PLANT)
        prose = rig.wait_for(lambda: rig.probe(WORDS % (PANE, "replyProse")) or None, 10, what="the page laid out")
        assert prose[0] == "Reactor log", "the heading is not laid out as one: %r" % prose
        assert any("rods in" in p and "-" not in p for p in prose), "the list is not laid out: %r" % prose
        code = rig.wait_for(lambda: rig.probe(WORDS % (PANE, "replyCode")) or None, 10, what="the code on the glass")
        assert "def scram()" in code[0], "the fenced block is not on the glass: %r" % code
        assert rig.probe("Reader.editing") is False
        status = rig.probe("root.find(%s, 'objectName', 'readerStatus').text" % PANE)
        assert status.endswith("ON FILE"), status
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_reader_edits_and_saves(rig):
    mark = rig.mark()
    try:
        _open(rig, text=PLANT)
        # EDIT: the plain text, # and all, in the box
        rig.probe(PANE + ".toggleEdit()")
        rig.wait_probe("Reader.editing", True)
        rig.wait_for(lambda: rig.probe(BOX + ".text") == PLANT, 10, what="the plain text in the box")
        assert rig.probe("Reader.dirty") is False, "filling the box counted as typing"
        rig.probe(BOX + ".text = '# Reactor log\\n\\nCore **critical**.\\n'")
        rig.wait_probe("Reader.dirty", True)
        rig.probe("Reader.save()")
        rig.wait_probe("Reader.dirty", False)
        with open(_path(rig)) as f:
            assert f.read() == "# Reactor log\n\nCore **critical**.\n"
        # READ again: the saved page laid out
        rig.probe(PANE + ".toggleEdit()")
        prose = _laid(rig, "critical")
        assert "**" not in prose[0], prose
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_reader_keeps_what_was_typed(rig):
    """Typing that is not saved is on the page under READ, in the box
    again under EDIT, and in a new window after the old one was shut;
    another file is not opened over it; REVERT is what drops it."""
    mark = rig.mark()
    typed = "# Typed here\n\nnot saved yet\n"
    try:
        _open(rig, text=PLANT)
        rig.probe(PANE + ".toggleEdit()")
        rig.wait_for(lambda: rig.probe(BOX + ".text") == PLANT, 10, what="the plain text in the box")
        rig.probe(BOX + ".text = %r" % typed)
        rig.wait_probe("Reader.dirty", True)
        # READ lays out what was typed, and it is still unsaved
        rig.probe(PANE + ".toggleEdit()")
        rig.wait_probe("Reader.editing", False)
        _laid(rig, "Typed here")
        assert rig.probe("Reader.dirty") is True, "READ dropped what was typed"
        rig.wait_for(lambda: rig.probe("root.find(%s, 'objectName', 'readerStatus').text" % PANE).endswith("UNSAVED"), 10, what="UNSAVED on the header")
        # EDIT: it is in the box as it was left
        rig.probe(PANE + ".toggleEdit()")
        rig.wait_for(lambda: rig.probe(BOX + ".text") == typed, 10, what="the typing back in the box")
        # the window shut in edit mode and opened: the box of the new one has it
        rig.ipc("reader", "close")
        rig.wait_for(lambda: rig.probe("Reader.pane === null"), 10, what="the window shut")
        rig.ipc("reader", "open")
        rig.wait_for(lambda: rig.probe("Reader.pane !== null"), 10, what="the pane again")
        rig.wait_for(lambda: rig.probe(BOX + ".text") == typed, 10, what="the typing in the new window's box")
        assert rig.probe("Reader.draft") == typed and rig.probe("Reader.dirty") is True
        # another file asked for: not opened, and the header says why
        rig.ipc("reader", "file", _path(rig, "other.md"))
        rig.wait_probe("Reader.refused", _path(rig, "other.md"))
        assert rig.probe("Reader.path") == _path(rig) and rig.probe("Reader.draft") == typed
        rig.wait_for(lambda: "SAVE OR REVERT" in rig.probe("root.find(%s, 'objectName', 'readerStatus').text" % PANE), 10, what="the header saying why")
        with open(_path(rig)) as f:
            assert f.read() == PLANT, "the file was written without SAVE"
        # REVERT: the file's text again, in the box too, and the other file opens
        rig.probe(PANE + ".revert()")
        rig.wait_probe("Reader.dirty", False)
        rig.wait_for(lambda: rig.probe(BOX + ".text") == PLANT, 10, what="the file's text back in the box")
        assert rig.probe("Reader.refused") == ""
        rig.ipc("reader", "file", _path(rig, "other.md"))
        rig.wait_probe("Reader.path", _path(rig, "other.md"))
        rig.wait_probe("Reader.editing", False)
        _laid(rig, "Other plant")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_reader_by_the_keys(rig):
    """Ctrl+E and Ctrl+S from the page and from the box, typing into the
    box, and the path line: Enter opens what is typed there (a path from
    home), a click elsewhere does not."""
    mark = rig.mark()
    try:
        _open(rig, text=PLANT)
        _laid(rig, "Reactor log")
        rig.click(*_at(rig, "readerPage"))
        rig.key("ctrl+e")
        rig.wait_probe("Reader.editing", True)
        rig.wait_for(lambda: rig.probe(BOX + ".text") == PLANT, 10, what="the plain text in the box")
        rig.type("zz ")
        rig.wait_for(lambda: "zz " in rig.probe("Reader.draft") and rig.probe("Reader.dirty"), 10, what="what was typed in the draft")
        rig.key("ctrl+s")
        rig.wait_probe("Reader.dirty", False)
        with open(_path(rig)) as f:
            saved = f.read()
        assert "zz " in saved and "def scram()" in saved, saved
        # back to READ from the box, and to EDIT from the page: the keys
        # follow what is on show
        rig.key("ctrl+e")
        rig.wait_probe("Reader.editing", False)
        _laid(rig, "zz")
        rig.key("ctrl+e")
        rig.wait_probe("Reader.editing", True)
        rig.key("ctrl+e")
        rig.wait_probe("Reader.editing", False)
        # the path line: half a path and a click on the page opens nothing
        field = "root.find(%s, 'objectName', 'readerPath')" % PANE
        rig.click(*_at(rig, "readerPath"))
        rig.key("ctrl+a")
        rig.type("notes/oth")
        rig.wait_probe(field + ".text", "notes/oth")
        rig.click(*_at(rig, "readerPage"))
        # (Ctrl+E reaching the pane says the click is done with)
        rig.key("ctrl+e")
        rig.wait_probe("Reader.editing", True)
        assert rig.probe("Reader.path") == _path(rig), "a click elsewhere opened the half-typed path"
        rig.key("ctrl+e")
        rig.wait_probe("Reader.editing", False)
        # the rest of it and Enter: opened, from home
        rig.click(*_at(rig, "readerPath"))
        rig.key("ctrl+a")
        rig.type("notes/other.md", enter=True)
        rig.wait_probe("Reader.path", _path(rig, "other.md"))
        _laid(rig, "Other plant")
        rig.wait_probe(field + ".text", _path(rig, "other.md"))
        # a file that is not there says so, and is not made until SAVE
        rig.probe("Reader.show('notes/none.md')")
        rig.wait_probe("Reader.missing", True)
        rig.wait_for(lambda: rig.probe("root.find(%s, 'objectName', 'readerStatus').text" % PANE).endswith("NEW FILE"), 10, what="NEW FILE on the header")
        assert not os.path.exists(_path(rig, "none.md"))
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_reader_from_open_with(rig):
    """Fuel handling's Open with lists Document control for a Markdown
    file, and Enter on it opens the file here."""
    mark = rig.mark()
    try:
        with open(_path(rig), "w") as f:
            f.write(PLANT)
        rig.ipc("files", "open", os.path.join(rig.home, "notes"))
        rig.wait_probe("Files.pane !== null && Files.windowOpen", True, 8)
        win = rig.wait_for(lambda: [w for w in rig.windows() if w["title"] == "Fuel handling"][0], 10, what="the file manager's window")
        # (sway gives a window the keys once it was clicked: a quiet spot)
        rig.settle(1.0)
        rig.click(win["rect"][0] + win["rect"][2] // 2, win["rect"][1] + win["rect"][3] * 3 // 4)
        rig.probe("Files.pane.openWith(%r)" % _path(rig))
        row = "Document control (the shell's Markdown reader)"
        rig.wait_for(lambda: rig.spot("text", "OPEN PLANT.MD WITH", top="Files.pane"), 10, what="Open with")
        rig.wait_for(lambda: rig.spot("text", row, top="Files.pane"), 10, what="Document control's row")
        # narrowed to it, it is the lit row: Enter opens the file in the reader
        rig.type("document control")
        rig.wait_for(lambda: rig.probe("root.find(Files.pane, 'text', %r) === null" % "Procedures (the shell's editor)"), 10, what="the list narrowed")
        rig.key("Return")
        rig.wait_probe("Reader.path", _path(rig))
        rig.wait_probe("Reader.windowOpen", True)
        rig.wait_for(lambda: rig.probe("Reader.pane !== null"), 10, what="the pane")
        _laid(rig, "Reactor log")
        assert rig.spot("text", "OPEN PLANT.MD WITH", top="Files.pane") is None, "Open with stayed up"
        # a file that is not Markdown has no such row
        other = os.path.join(rig.home, "notes", "plain.txt")
        with open(other, "w") as f:
            f.write("plain\n")
        rig.probe("Files.pane.openWith(%r)" % other)
        rig.wait_for(lambda: rig.spot("text", "OPEN PLAIN.TXT WITH", top="Files.pane"), 10, what="Open with on a text file")
        assert rig.spot("text", row, top="Files.pane") is None, "Document control is offered for a file that is not Markdown"
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("files", "close")
        _shut(rig)


# the colour MarkdownInk set on the first place each of these is found
# (a MarkdownInk is no Item: it is among its TextEdit's resources)
INKS = ("(function walk(i, out) { if (!i) return out; for (const r of (i.resources || [])) if (r.objectName === 'markdownInk') out.push(r);"
        " for (const k of (i.children || [])) walk(k, out); if (i.contentItem && i.contentItem !== i) walk(i.contentItem, out); return out; })(%s, [])" % PANE)
COLOUR = "(function(t) { for (const k of %s) { const c = k.colourOf(t); if (c) return c; } return ''; })(%%r)" % INKS


def check_reader_colours_by_element(rig):
    mark = rig.mark()

    def ink(words, want, what):
        want = rig.probe("String(Colours.%s)" % want) if not want.startswith("#") and want else want
        rig.wait_for(lambda: rig.probe(COLOUR % words) == want, 10, what="%s (%r wanted)" % (what, want))

    try:
        _open(rig, "inks.md", "# Reactor log\n\nCore **stable**.\n\n- rods in\n- pumps on\n")
        # the scheme's own picks
        ink("Reactor log", "coolant", "the heading in the scheme's pick")
        ink("stable", "bright", "the strong word in the scheme's pick")
        ink("rods in", "", "a list item's words in the body's ink")
        # set by name and by #rrggbb
        rig.probe("Config.assistant.markdown.heading1 = 'pink'")
        rig.probe("Config.assistant.markdown.strong = '#123456'")
        ink("Reactor log", "pink", "the heading in the colour named")
        ink("stable", "#123456", "the strong word in the colour given")
        # what is no colour (half typed, or another word of Colours) is
        # the scheme's own pick, not black
        rig.probe("Config.assistant.markdown.heading1 = '#12'")
        ink("Reactor log", "coolant", "the heading with half a colour set")
        rig.probe("Config.assistant.markdown.strong = 'isLight'")
        ink("stable", "bright", "the strong word with a word that is no colour set")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("Config.assistant.markdown.heading1 = ''")
        rig.probe("Config.assistant.markdown.strong = ''")
        _shut(rig)
