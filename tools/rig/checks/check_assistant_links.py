# tools/rig/checks/check_assistant_links.py
"""Paths in the assistant's replies as links (assistant.fileLinks,
MarkdownInk's `paths`, PathLinks): an absolute path, a ~/ path and one
relative to the code tab's folder, with a :line or without, are links once
found to be there and a missing one stays words; inline code that is a
path, a block of code that is nothing but one and a link written to a
path are links, a path among
code is not, a web link is as it was, and with assistant.fileLinks off
there are none. The same reply again asks the
file system nothing more (what was found is kept). A click on a path runs
xdg-open on it (the rig's stand-in records it), on a path:line opens the
shell's editor on the file at that line, and the pointer on a link brings
up a tip with the whole path. A path named before it is there links once
made (asked again when the miss runs out), and a folder opens in the file
manager files.folders names (the shell's own here)."""

import json
import os

RIG = {"group": "assistant-links", "config": {"assistant": {"directory": "~/proj"}}}

PANE = '(Assistant.panes.find(p => p.place === "plate") ?? null)'

# every MarkdownInk of the plate (no Item: each is among its TextEdit's
# resources) and every block of code's TextEdit
INKS = ("(function walk(i, out) { if (!i) return out;"
        " for (const r of (i.resources || [])) if (r.objectName === 'markdownInk') out.push(r);"
        " for (const k of (i.children || [])) walk(k, out); if (i.contentItem && i.contentItem !== i) walk(i.contentItem, out); return out; })(%s, [])" % PANE)
# the link MarkdownInk made at the first place `words` are found ("" none,
# null when the words are nowhere)
HREF = "(function(t) { for (const k of %s) { const l = k.look(t); if (l.found) return l.href; } return null; })(%%s)" % INKS
CODE = ("(function(n) { return (function walk(i) { if (!i) return null; if (i.objectName === 'replyCode' && i.text.indexOf(n) >= 0) return i.text;"
        " for (const k of (i.children || [])) { const f = walk(k); if (f) return f; }"
        " if (i.contentItem && i.contentItem !== i) return walk(i.contentItem); return null; })(%s); })(%%s)" % PANE)
ASKED = "(function() { const k = %s; return k.length ? k[0].pathsAsked() : -1; })()" % INKS
# where `words` are on the screen in the plate's last reply that has them,
# [x, y] of their middle, and the tip of the Markdown they are in
WORDS = """(function(words) {
    let t = null;
    (function walk(item) {
        if (!item || item.visible === false)
            return;
        if (item.objectName === 'replyProse' && item.getText(0, item.length).includes(words))
            t = item;
        for (const c of (item.children || []))
            walk(c);
        if (item.contentItem && item.contentItem !== item)
            walk(item.contentItem);
    })(%s);
    if (!t)
        return null;
    const i = t.getText(0, t.length).indexOf(words);
    const a = t.positionToRectangle(i + 1), b = t.positionToRectangle(i + words.length - 1);
    const at = t.mapToItem(null, (a.x + b.x) / 2, a.y + a.height / 2);
    return [at.x, at.y];
})(%%s)""" % PANE
TIP = """(function() {
    const out = [];
    (function walk(item) {
        if (!item)
            return;
        for (const r of (item.resources || []))
            if (r.objectName === 'linkTip')
                out.push(r);
        for (const c of (item.children || []))
            walk(c);
        if (item.contentItem && item.contentItem !== item)
            walk(item.contentItem);
    })(%s);
    const up = out.find(t => t.visible);
    return up ? up.text : '';
})()""" % PANE


def _files(rig):
    top = os.path.join(rig.home, "proj")
    os.makedirs(os.path.join(top, "src"), exist_ok=True)
    with open(os.path.join(top, "src", "foo.cpp"), "w") as f:
        f.write("".join("int line%d = %d;\n" % (n, n) for n in range(1, 41)))
    with open(os.path.join(top, "notes.txt"), "w") as f:
        f.write("notes\n")
    with open(os.path.join(top, "README.md"), "w") as f:
        f.write("# proj\n")
    return top


REPLY = ("I changed `~/proj/src/foo.cpp` and src/foo.cpp:12 as asked; see ~/proj/notes.txt, "
         "but /nowhere/missing.txt and src/gone.cpp:3 are not there. "
         "Docs: https://example.com/guide, and [the parser](src/foo.cpp#L3).\n\n"
         "```\n%s/README.md\n```\n\n"
         "```sh\ncat ~/proj/notes.txt | wc -l\n```")


def _say(rig, text):
    rig.probe("Assistant.code.add('claude', %s)" % json.dumps(text))


def _open(rig):
    rig.ipc("assistant", "code")
    rig.wait_plate("assistant", True)
    rig.wait_probe("%s?.tab ?? ''" % PANE, "code", 5)


def _shut(rig):
    rig.probe("Assistant.code.clear()")
    rig.ipc("assistant", "close")
    rig.wait_plate("assistant", False)


def _href(rig, words):
    return rig.probe(HREF % json.dumps(words))


def check_paths_in_a_reply_are_links(rig):
    top = _files(rig)
    foo = "file://" + os.path.join(top, "src", "foo.cpp")
    mark = rig.mark()
    rig.probe("Assistant.code.clear()")
    _say(rig, REPLY % top)
    _open(rig)
    try:
        rig.wait_for(lambda: _href(rig, "~/proj/notes.txt") == "file://" + os.path.join(top, "notes.txt"), 10, what="the ~ path made a link")
        assert _href(rig, "~/proj/src/foo.cpp") == foo, "inline code that is a path: %r" % _href(rig, "~/proj/src/foo.cpp")
        assert _href(rig, "src/foo.cpp:12") == foo + "#L12", "a relative path:line: %r" % _href(rig, "src/foo.cpp:12")
        assert _href(rig, "/nowhere/missing.txt") == "", "a missing path is a link: %r" % _href(rig, "/nowhere/missing.txt")
        assert _href(rig, "src/gone.cpp:3") == "", "a missing path:line is a link: %r" % _href(rig, "src/gone.cpp:3")
        assert _href(rig, "the parser") == foo + "#L3", "a link written to a path: %r" % _href(rig, "the parser")
        assert _href(rig, "example.com/guide") == "https://example.com/guide", "the web link changed: %r" % _href(rig, "example.com/guide")
        lone = rig.wait_for(lambda: (lambda t: t if t and "<a href" in t else None)(rig.probe(CODE % json.dumps("README.md"))), 10, what="the block that is a path made a link")
        assert 'href="file://%s/README.md"' % top in lone, lone[:300]
        among = rig.probe(CODE % json.dumps("wc"))
        assert among and "<a " not in among, "a path among code is a link: %s" % (among or "")[:300]
        # the same reply again: everything is known, nothing asked again
        asked = rig.probe(ASKED)
        assert asked > 0, asked
        _say(rig, REPLY % top)
        rig.wait_for(lambda: rig.probe("Assistant.code.log.count") == 2, 5, what="the second reply")
        rig.settle(0.5)
        assert rig.probe(ASKED) == asked, "the same paths were asked again: %s then %s" % (asked, rig.probe(ASKED))
        # assistant.fileLinks off: words again
        rig.probe("Config.assistant.fileLinks = false")
        rig.wait_for(lambda: _href(rig, "~/proj/notes.txt") == "", 5, what="the link gone with assistant.fileLinks off")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("Config.assistant.fileLinks = true")
        _shut(rig)


def check_a_click_on_a_path_opens_it(rig):
    top = _files(rig)
    mark = rig.mark()
    rig.probe("Assistant.code.clear()")
    _say(rig, REPLY % top)
    _open(rig)
    try:
        rig.wait_for(lambda: _href(rig, "src/foo.cpp:12") not in ("", None), 10, what="the path:line made a link")
        # the pointer on it: the whole path in a tip
        x, y = rig.probe(WORDS % json.dumps("~/proj/notes.txt"))
        rig.move(round(x), round(y))
        rig.wait_probe(TIP, os.path.join(top, "notes.txt"), 5)
        # a click: xdg-open, on the path itself
        before = len(rig.stub_calls("xdg-open"))
        rig.click(round(x), round(y))
        # (with the tip up: a tip that closed on the press took the click)
        rig.wait_for(lambda: [c["args"] for c in rig.stub_calls("xdg-open")[before:]] == [[os.path.join(top, "notes.txt")]], 5,
                     what="xdg-open on notes.txt (%r)" % rig.stub_calls("xdg-open")[before:])
        rig.wait_probe(TIP, "", 5)
        # a missing path: nothing
        x, y = rig.probe(WORDS % json.dumps("/nowhere/missing.txt"))
        rig.click(round(x), round(y))
        rig.settle(0.5)
        assert len(rig.stub_calls("xdg-open")) == before + 1, rig.stub_calls("xdg-open")[before:]
        # a path:line: the shell's editor, on the file at that line
        x, y = rig.probe(WORDS % json.dumps("src/foo.cpp:12"))
        rig.click(round(x), round(y))
        foo = os.path.join(top, "src", "foo.cpp")
        rig.wait_probe("(Procedures.pane?.buffer?.doc.path ?? '') === %s" % json.dumps(foo), True, 15)
        rig.wait_probe("Procedures.pane.buffer.line", 11, 5)
        assert len(rig.stub_calls("xdg-open")) == before + 1, "a path:line went to xdg-open: %r" % rig.stub_calls("xdg-open")[before:]
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("editor", "close")
        _shut(rig)


def check_a_path_made_later_becomes_a_link(rig):
    """A path named before it is there (Claude names a file, then writes
    it) is looked for again once the miss runs out, while a reply still
    waits on it: named again in the next reply, it becomes a link in both."""
    top = _files(rig)
    made = os.path.join(top, "src", "made.cpp")
    if os.path.exists(made):
        os.remove(made)
    mark = rig.mark()
    rig.probe("Assistant.code.clear()")
    _open(rig)
    try:
        asked = rig.probe(ASKED)
        _say(rig, "I will write src/made.cpp next.")
        rig.wait_for(lambda: rig.probe(ASKED) > asked, 10, what="src/made.cpp asked after")
        rig.settle(0.5)
        assert _href(rig, "src/made.cpp next") == "", "a missing path is a link: %r" % _href(rig, "src/made.cpp next")
        with open(made, "w") as f:
            f.write("int made = 1;\n")
        _say(rig, "Done: src/made.cpp written.")
        rig.wait_for(lambda: _href(rig, "src/made.cpp written") == "file://" + made, 15,
                     what="the path made later linked (%r)" % _href(rig, "src/made.cpp written"))
        rig.wait_for(lambda: _href(rig, "src/made.cpp next") == "file://" + made, 5, what="the first reply's path linked too")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_a_folder_opens_in_the_file_manager(rig):
    """A folder in a reply opens in the file manager: the shell's own with
    files.folders "shell" (Files.openFolder), never xdg-open then."""
    top = _files(rig)
    src = os.path.join(top, "src")
    mark = rig.mark()
    rig.probe("Assistant.code.clear()")
    rig.probe("Config.files.folders = 'shell'")
    _say(rig, "The sources are in ~/proj/src as before.")
    _open(rig)
    try:
        rig.wait_for(lambda: _href(rig, "~/proj/src") not in ("", None), 10, what="the folder made a link")
        x, y = rig.probe(WORDS % json.dumps("~/proj/src"))
        before = len(rig.stub_calls("xdg-open"))
        rig.click(round(x), round(y))
        rig.wait_probe("ShellApps.find('files').isOpen", True, 10)
        rig.wait_probe("(Files.pane?.here?.path ?? '').replace(/\\/$/, '')", src, 10)
        rig.settle(0.5)
        assert len(rig.stub_calls("xdg-open")) == before, "a folder went to xdg-open with files.folders shell: %r" % rig.stub_calls("xdg-open")[before:]
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("ShellApps.find('files').close()")
        rig.probe("Config.files.folders = 'auto'")
        _shut(rig)


SAID = """(function(n) {
    let t = null;
    (function walk(i) {
        if (!i || i.visible === false) return;
        if (i.objectName === 'plainLinks' && i.field.text.includes(n)) t = i;
        for (const c of (i.children || [])) walk(c);
        if (i.contentItem && i.contentItem !== i) walk(i.contentItem);
    })(%s);
    if (!t) return null;
    const p = t.pieces.map(q => { const a = t.mapToItem(null, q.x + q.width / 2, q.y + q.height / 2); return [q.link, a.x, a.y]; });
    return {links: t.found.map(f => f.link), pieces: p, plain: t.field.text};
})(%%s)""" % PANE


def check_links_in_a_sent_message(rig):
    """A web address in your own message is a link: a click opens it as one
    in a reply does, a right click brings up the menu on it, on the second
    line of one that is broken over two as well; the full stop after it is
    not part of it, and the text is as it was typed."""
    long = "https://example.com/" + "a-long-way/" * 14 + "end"
    text = "see https://example.com/one. and (http://example.org/x_(y)), not http:// or example.com\n" + long
    mark = rig.mark()
    rig.probe("Assistant.code.clear()")
    rig.probe("Assistant.code.add('you', %s)" % json.dumps(text))
    _open(rig)
    try:
        read = lambda: rig.probe(SAID % json.dumps("see https"))
        got = rig.wait_for(lambda: (lambda g: g if g and len(g["pieces"]) > 3 else None)(read()), 5, what="the links in what was sent")
        rig.settle(0.8)
        got = read()
        assert got["links"] == ["https://example.com/one", "http://example.org/x_(y)", long], got["links"]
        assert got["plain"] == text, got["plain"]
        ends = [p for p in got["pieces"] if p[0] == long]
        assert len(ends) > 1 and ends[-1][2] > ends[0][2], "the long one is on one line: %s" % ends
        before = len(rig.stub_calls("xdg-open"))
        for link, x, y in (got["pieces"][0], got["pieces"][1], ends[-1]):
            rig.click(round(x), round(y))
            before += 1
            rig.wait_for(lambda: [c["args"] for c in rig.stub_calls("xdg-open")][before - 1:] == [[link]], 5, what="xdg-open on %s" % link)
        # beside one: nothing
        rig.click(round(got["pieces"][0][1]) - 200, round(got["pieces"][0][2]))
        rig.settle(0.4)
        assert len(rig.stub_calls("xdg-open")) == before, rig.stub_calls("xdg-open")[before:]
        menu = "(Array.from(%s?.resources ?? []).find(r => r.objectName === 'linkMenu')?.visible ?? false)" % PANE
        rig.click(round(ends[-1][1]), round(ends[-1][2]), button="right")
        rig.wait_probe(menu, True, 3)
        rig.key("Escape")
        rig.wait_probe(menu, False, 3)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)
