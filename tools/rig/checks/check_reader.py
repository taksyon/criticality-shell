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
scheme's own. A README's inline HTML is laid out as it means, with local
pictures drawn (64 to a page, decoded at most 2048 a side: PictureBudget)
and nothing fetched (MarkdownHtml), and the package's
criticality-reader.desktop opens a file here through `crit-shell read`."""

import json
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


# A Markdown file written as a project's README is: inline HTML the
# reader takes as what it means (markdownhtml.h), and some it must not.
HTML = """<p align="center"><img src="pics/dot.png" alt="station logo" width="40"></p>

<h2 align="center">Reactor <i>manual</i></h2>

Rods<br>pumps, <b>scram</b>, <em>coolant</em>, <kbd>Ctrl</kbd>, x<sup>sq</sup>, H<sub>low</sub>, <a href="https://example.invalid/m">the handbook</a>, `<b>literal</b>`, <blink>odd</blink>.

<!-- operator note:

hidden -->

<img src="https://pictures.invalid/remote.png" alt="remote plant"> ![local](pics/dot.png) <img src="/dev/zero" alt="zero device"> <img src="pics/pipe.png" alt="a pipe">

<details>
<summary>Shift notes</summary>

Kept open.
</details>

<div align="right">signed off</div>

<img src="pics/wide.png" alt="a wide picture">

<table>
<tr><th>Loop</th><td>primary</td></tr>
</table>
"""

# what MarkdownInk made of the first place each word is found, and the
# pictures drawn (INKS can meet a paragraph twice: once each)
LOOKS = ("(function(words) { const inks = [...new Set(%s)]; const out = {}; for (const w of words) for (const k of inks) { const l = k.look(w);"
         " if (l.found) { out[w] = l; break; } } out.pictures = inks.reduce((n, k) => n + k.pictures(), 0); return out; })(%%s)" % INKS)


# the logo as laid out, in the first paragraph: a picture alone on a
# centred line is given a no-break space, or Qt Quick draws it at the
# left (and QTextDocument.find reads a no-break space as a space)
LOGO = " \ufffc"

# each paragraph's laid out width, and the page's
WIDTHS = ("(function walk(i, out) { if (!i) return out; if (i.objectName === 'replyProse' && i.visible) out.push([i.contentWidth, i.width]);"
          " for (const k of (i.children || [])) walk(k, out); if (i.contentItem && i.contentItem !== i) walk(i.contentItem, out); return out; })(%s, [])")


def _png(path, w=40, h=20):
    """A small red PNG."""
    import struct
    import zlib
    raw = b"".join(b"\x00" + b"\xff\x00\x00" * w for _ in range(h))

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xffffffff)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))


def check_reader_takes_inline_html(rig):
    """The common inline HTML of a README laid out as it means (bold,
    italics, code, keys, super- and subscript, links, line breaks,
    headings and paragraphs aligned, details open with its summary, a
    table, comments hidden); a local picture drawn from beside the file,
    one on the web and one at a device or a pipe left as their alt text;
    an unknown tag and a tag in code shown as written."""
    mark = rig.mark()
    pics = os.path.join(rig.home, "notes", "pics")
    os.makedirs(pics, exist_ok=True)
    _png(os.path.join(pics, "dot.png"))
    _png(os.path.join(pics, "wide.png"), 4000, 10)
    pipe = os.path.join(pics, "pipe.png")
    if not os.path.exists(pipe):
        os.mkfifo(pipe)
    try:
        _open(rig, "readme.md", HTML)
        _laid(rig, "scram")
        words = "\n".join(rig.probe(WORDS % (PANE, "replyProse")))
        for gone in ("<p", "<img", "<h2", "<br", "<b>scram", "<details", "<summary", "<div", "<table", "<td", "operator note", "hidden -->", "station logo"):
            assert gone not in words, "%r is still on the page: %r" % (gone, words)
        for kept in ("<b>literal</b>", "<blink>odd</blink>", "remote plant", "zero device", "a pipe", "▾ Shift notes", "Kept open."):
            assert kept in words, "%r is not on the page: %r" % (kept, words)
        want = ["Reactor", "manual", "scram", "coolant", "Ctrl", "sq", "low", "the handbook", "<b>literal</b>", "remote plant",
                "Shift notes", "signed off", "Loop", "primary", "pumps", LOGO]
        got = rig.wait_for(lambda: (lambda o: o if all(w in o for w in want) else None)(rig.probe(LOOKS % json.dumps(want))), 10, what="every word laid out")
        expect = [
            ("Reactor", "heading", 2), ("Reactor", "align", "center"), ("manual", "italic", True),
            ("scram", "bold", True), ("coolant", "italic", True), ("Ctrl", "code", True),
            ("sq", "sup", True), ("low", "sub", True), ("the handbook", "href", "https://example.invalid/m"),
            ("<b>literal</b>", "code", True), ("<b>literal</b>", "bold", False),
            ("remote plant", "href", "https://pictures.invalid/remote.png"),
            ("Shift notes", "bold", True), ("signed off", "align", "right"),
            (LOGO, "align", "center"), ("Loop", "table", True), ("Loop", "bold", True), ("primary", "table", True), ("pumps", "table", False),
        ]
        wrong = ["%r: %s is %r, not %r" % (w, k, got[w].get(k), v) for w, k, v in expect if got[w].get(k) != v]
        assert not wrong, "\n".join(wrong)
        # the logo, the Markdown picture and the wide one, from pics/
        # beside the file; none wider than the page
        assert got["pictures"] == 3, "%d pictures drawn, not 3" % got["pictures"]
        wide = rig.probe(WIDTHS % PANE)
        assert wide and all(w <= page + 1 for w, page in wide), "a paragraph wider than the page: %r" % wide
        rig.shot("reader-html")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
        return "%d words looked at" % len(want)
    finally:
        _shut(rig)


def _grey(path, side):
    """A square grey PNG `side` pixels a side (small on disk)."""
    import struct
    import zlib
    raw = (b"\x00" + b"\x80" * side) * side

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xffffffff)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", side, side, 8, 0, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(raw, 1)) + chunk(b"IEND", b""))


def check_reader_html_keeps_code_and_bangs(rig):
    """A tag in inline code opens nothing (the paragraphs after it are
    their own), and a picture's extra `!` are kept, in code and out."""
    mark = rig.mark()
    pics = os.path.join(rig.home, "notes", "pics")
    os.makedirs(pics, exist_ok=True)
    _png(os.path.join(pics, "dot.png"))
    text = ("Use `<div>` here, and ``<p align=\"center\">`` too.\n\nNext **para**.\n\n"
            "Alarm!!![dot](pics/dot.png), `vec!!![1]`, \\!![dot](pics/dot.png).\n")
    try:
        _open(rig, "edges.md", text)
        _laid(rig, "Alarm")
        # (the walk can meet a paragraph twice)
        paras = list(dict.fromkeys(rig.probe(WORDS % (PANE, "replyProse"))))
        assert len(paras) == 3, "the paragraphs after a tag in code are run together: %r" % paras
        assert paras[0] == 'Use <div> here, and <p align="center"> too.', paras
        assert paras[1] == "Next para.", paras
        assert paras[2] == "Alarm!!\ufffc, vec!!![1], !\ufffc.", "a picture's bangs are not kept: %r" % paras[2]
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


# the page's picture budget, and every picture drawn and its size
BUDGET = ("(function() { const inks = [...new Set(%s)]; const b = inks.length ? inks[0].budget : null; let sizes = [];"
          " for (const k of inks) sizes = sizes.concat(k.pictureSizes()); return {inks: inks.length, budget: b ? [b.pictures, b.pixels, b.refused] : null,"
          " shared: inks.every(k => k.budget === b), drawn: inks.reduce((n, k) => n + k.pictures(), 0), sizes: sizes}; })()" % INKS)


def check_reader_holds_pictures_to_a_budget(rig):
    """A page draws at most 64 pictures and 8192 x 8192 pixels between
    all its paragraphs, each decoded at most 2048 a side; past that a
    picture is its alt text, so a file of 500 pictures lays out at once
    and the shell answers. A paragraph laid out again gives back what it
    took first, and room given back goes to the first refused."""
    import time
    mark = rig.mark()
    pics = os.path.join(rig.home, "notes", "pics")
    os.makedirs(pics, exist_ok=True)
    _png(os.path.join(pics, "dot.png"))
    _grey(os.path.join(pics, "big.png"), 4096)
    many = "".join("![dot %d](pics/dot.png) para %d\n\n" % (n, n) for n in range(300))
    many += " ".join('<img src="pics/dot.png" alt="img %d">' % n for n in range(200)) + "\n\nthe end\n"
    try:
        t = time.monotonic()
        _open(rig, "many.md", many)
        _laid(rig, "the end")
        took = time.monotonic() - t
        t = time.monotonic()
        rig.probe("1")
        answer = time.monotonic() - t
        got = rig.wait_for(lambda: (lambda b: b if b["drawn"] == 64 else None)(rig.probe(BUDGET)), 10, what="64 pictures drawn")
        assert got["shared"] and got["budget"][0] == 64, "the paragraphs do not share one budget: %r" % got
        words = "\n".join(rig.probe(WORDS % (PANE, "replyProse")))
        for kept in ("dot 64 para 64", "dot 299 para 299", "img 0", "img 199"):
            assert kept in words, "%r, a picture past the budget, is not its alt text" % kept
        assert "dot 63" not in words, "a picture in the budget is not drawn"
        assert took < 8 and answer < 1, "500 pictures took %.1f s to lay out, the shell %.1f s to answer" % (took, answer)

        # pixels: four of 4096 x 4096 fill the budget, the fifth is words
        _open(rig, "big.md", "".join("![big %d](pics/big.png)\n\n" % n for n in range(5)) + "the end\n")
        _laid(rig, "the end")
        got = rig.wait_for(lambda: (lambda b: b if b["drawn"] == 4 else None)(rig.probe(BUDGET)), 20, what="4 big pictures drawn")
        assert got["sizes"] == [[2048, 2048]] * 4, "the pictures are not decoded at 2048 a side: %r" % got["sizes"]
        assert got["budget"] == [5, 4 * 4096 * 4096, 1], got["budget"]
        assert "big 4" in "\n".join(rig.probe(WORDS % (PANE, "replyProse"))), "the fifth big picture is not its alt text"

        # the file changed on disk (laid out again in place): the room a
        # paragraph gives back goes to the first refused after it ...
        _open(rig, "many.md", many)
        rig.wait_for(lambda: rig.probe(BUDGET)["drawn"] == 64, 10, what="the many pictures again")
        _open(rig, "many.md", many.replace("![dot 0](pics/dot.png) ", "", 1))
        rig.wait_for(lambda: rig.probe(BUDGET)["drawn"] == 64, 10, what="64 pictures drawn once one went")
        words = "\n".join(rig.probe(WORDS % (PANE, "replyProse")))
        assert "dot 64" not in words and "dot 65 para 65" in words, "the room given back did not go to the next picture"
        # ... and what each paragraph drew is given back before any other
        # takes: 64 drawn one a paragraph, then all 64 in the first
        _open(rig, "many.md", "".join("![d%d](pics/dot.png)\n\n" % n for n in range(64)) + "the end\n")
        rig.wait_for(lambda: rig.probe(BUDGET)["budget"] == [64, 64 * 40 * 20, 0], 10, what="64 paragraphs of a picture")
        _open(rig, "many.md", " ".join("![f%d](pics/dot.png)" % n for n in range(64)) + "\n\nthe end\n")
        got = rig.wait_for(lambda: (lambda b: b if b["inks"] == 2 else None)(rig.probe(BUDGET)), 10, what="two paragraphs")
        assert got["drawn"] == 64 and got["budget"] == [64, 64 * 40 * 20, 0], "the first paragraph did not get the budget whole: %r" % got
        # ... and an earlier paragraph grown while nothing was refused yet
        # still comes first: 1 and 63 fill the budget, then the first is 2
        rest = " ".join("![b%d](pics/dot.png)" % n for n in range(63)) + "\n\nthe end\n"
        _open(rig, "many.md", "![a0](pics/dot.png)\n\n" + rest)
        rig.wait_for(lambda: (lambda b: b["inks"] == 3 and b["budget"] == [64, 64 * 40 * 20, 0])(rig.probe(BUDGET)), 10, what="1 and 63 pictures")
        _open(rig, "many.md", "![a0](pics/dot.png) ![a1](pics/dot.png)\n\n" + rest)
        rig.wait_for(lambda: rig.probe(BUDGET)["budget"] == [64, 64 * 40 * 20, 1], 10, what="one picture refused")
        words = "\n".join(rig.probe(WORDS % (PANE, "replyProse")))
        assert "a1" not in words and "b62" in words, "a later paragraph kept the room an earlier one grew into: %r" % words[:200]
        rig.shot("reader-budget")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
        return "500 pictures laid out in %.1f s" % took
    finally:
        _shut(rig)


def check_reader_opens_from_its_desktop_entry(rig):
    """The package's criticality-reader.desktop says it opens Markdown,
    and its Exec, run as a file manager runs it (a path from where it was
    called), opens the file in the running shell's reader: through
    `crit-shell read`, with the package's own wrapper pointed at the rig's
    shell."""
    import shlex
    import subprocess
    mark = rig.mark()
    entry = os.path.join(rig.pkg, "share", "applications", "criticality-reader.desktop")
    assert os.path.exists(entry), "the package installs no %s" % entry
    keys = {}
    with open(entry) as f:
        for line in f:
            if "=" in line and not line.startswith("#"):
                k, v = line.rstrip("\n").split("=", 1)
                keys[k] = v
    assert keys.get("Type") == "Application" and keys.get("NoDisplay") == "true", keys
    assert {"text/markdown", "text/x-markdown"} <= set(keys.get("MimeType", "").split(";")), keys.get("MimeType")
    argv = shlex.split(keys["Exec"])
    outer = os.path.join(rig.pkg, "bin", "crit-shell")
    assert argv[:2] == [outer, "read"] and argv[2:] == ["%f"], "Exec is %r" % keys["Exec"]
    # the package's crit-shell, its Quickshell the rig's (which runs the
    # rig's copy of the shell)
    with open(outer) as f:
        text = f.read()
    inner = os.path.join(rig.pkg, "libexec", "crit-shell")
    assert inner in text, outer
    here = os.path.join(rig.dir, "crit-shell-outer")
    with open(here, "w") as f:
        f.write(text.replace(inner, rig.wrapper))
    os.chmod(here, 0o755)
    try:
        with open(_path(rig, "other.md"), "w") as f:
            f.write("# Other plant\n")
        for cwd, arg, want in ((rig.home, "notes/other.md", _path(rig, "other.md")),
                               (os.path.join(rig.home, "notes"), _path(rig), _path(rig))):
            r = subprocess.run([here, "read", arg], cwd=cwd, env=rig.env(), stdin=subprocess.DEVNULL,
                               stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=30)
            assert r.returncode == 0, r.stdout
            rig.wait_probe("Reader.windowOpen", True)
            rig.wait_probe("Reader.path", want)
            rig.wait_probe("Reader.read", True)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)
