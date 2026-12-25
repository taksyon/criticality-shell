# tools/rig/checks/check_reader.py
"""DOCUMENT CONTROL, the Markdown reader: `reader file <path>` opens its
window on the file, laid out by the shared Markdown renderer (a heading
read without its #, a fenced block on the glass); EDIT swaps in the plain
text, and SAVE writes what was typed back to the file. Headings and
strong words take their colours (assistant.markdown, MarkdownInk)."""

import os

RIG = {"group": "reader", "files": {"home/notes/plant.md": "# Reactor log\n\nCore **stable**.\n\n- rods in\n- pumps on\n\n```python\ndef scram(): return 'now'\n```\n"}}

PANE = "Reader.pane"
# the plain words of every paragraph the page laid out, and its code
WORDS = ("(function walk(i, name, out) { if (!i) return out; if (i.objectName === name && i.visible) out.push(i.getText(0, i.length));"
         " for (const k of (i.children || [])) walk(k, name, out); if (i.contentItem && i.contentItem !== i) walk(i.contentItem, name, out); return out; })(%s, %r, [])")


def _path(rig):
    return os.path.join(rig.home, "notes", "plant.md")


def check_reader_lays_the_file_out(rig):
    mark = rig.mark()
    try:
        rig.ipc("reader", "file", "~/notes/plant.md")
        rig.wait_probe("Reader.windowOpen", True)
        rig.wait_probe("Reader.path", _path(rig))
        rig.wait_for(lambda: "Reactor log" in rig.probe("Reader.text"), 10, what="the file read")
        prose = rig.wait_for(lambda: rig.probe(WORDS % (PANE, "replyProse")) or None, 10, what="the page laid out")
        assert prose[0] == "Reactor log", "the heading is not laid out as one: %r" % prose
        assert any("rods in" in p and "-" not in p for p in prose), "the list is not laid out: %r" % prose
        code = rig.probe(WORDS % (PANE, "replyCode"))
        assert code and "def scram()" in code[0], "the fenced block is not on the glass: %r" % code
        assert rig.probe("Reader.editing") is False
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("reader", "close")


def check_reader_edits_and_saves(rig):
    mark = rig.mark()
    try:
        rig.ipc("reader", "file", _path(rig))
        rig.wait_for(lambda: rig.probe("Reader.pane !== null"), 10, what="the pane")
        rig.wait_for(lambda: "Reactor log" in rig.probe("Reader.text"), 10, what="the file read")
        # EDIT: the plain text, # and all, in the box
        rig.probe(PANE + ".toggleEdit()")
        assert rig.probe("Reader.editing") is True
        box = "root.find(%s, 'objectName', 'readerBox')" % PANE
        rig.wait_for(lambda: rig.probe(box + ".text").startswith("# Reactor log"), 10, what="the plain text in the box")
        assert rig.probe("Reader.dirty") is False
        rig.probe(box + ".text = '# Reactor log\\n\\nCore **critical**.\\n'")
        rig.wait_probe("Reader.dirty", True)
        rig.probe("Reader.save()")
        rig.wait_probe("Reader.dirty", False)
        with open(_path(rig)) as f:
            assert f.read() == "# Reactor log\n\nCore **critical**.\n"
        # READ again: the saved page laid out
        rig.probe(PANE + ".toggleEdit()")
        prose = rig.wait_for(lambda: [p for p in rig.probe(WORDS % (PANE, "replyProse")) if "critical" in p] or None, 10, what="the saved page")
        assert "**" not in prose[0], prose
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("Reader.edit(false)")
        rig.ipc("reader", "close")


# the colour MarkdownInk set on the first place each of these is found
# (a MarkdownInk is no Item: it is among its TextEdit's resources)
INKS = ("(function walk(i, out) { if (!i) return out; for (const r of (i.resources || [])) if (r.objectName === 'markdownInk') out.push(r);"
        " for (const k of (i.children || [])) walk(k, out); if (i.contentItem && i.contentItem !== i) walk(i.contentItem, out); return out; })(%s, [])" % PANE)
COLOUR = "(function(t) { for (const k of %s) { const c = k.colourOf(t); if (c) return c; } return ''; })(%%r)" % INKS


def check_reader_colours_by_element(rig):
    mark = rig.mark()
    try:
        # (a file of its own: the check before saved over plant.md)
        page = os.path.join(rig.home, "notes", "inks.md")
        with open(page, "w") as f:
            f.write("# Reactor log\n\nCore **stable**.\n\n- rods in\n- pumps on\n")
        rig.ipc("reader", "file", page)
        rig.wait_for(lambda: rig.probe("Reader.pane !== null"), 10, what="the pane")
        # the scheme's own picks
        heading = rig.wait_for(lambda: rig.probe(COLOUR % "Reactor log") or None, 10, what="the heading's colour")
        assert heading == rig.probe("String(Colours.coolant)"), heading
        assert rig.probe(COLOUR % "stable") == rig.probe("String(Colours.bright)")
        assert rig.probe(COLOUR % "rods in") == "", "a list item's words should keep the body's ink"
        # set by name and by #rrggbb
        rig.probe("Config.assistant.markdown.heading1 = 'pink'")
        rig.probe("Config.assistant.markdown.strong = '#123456'")
        rig.wait_for(lambda: rig.probe(COLOUR % "Reactor log") == rig.probe("String(Colours.pink)") or None, 10, what="the heading in the colour set")
        rig.wait_probe(COLOUR % "stable", "#123456")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("Config.assistant.markdown.heading1 = ''")
        rig.probe("Config.assistant.markdown.strong = ''")
        rig.ipc("reader", "close")
