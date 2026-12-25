# tools/rig/checks/check_untrusted_text.py
"""Text the shell did not write (a model's reply, a Markdown file, a
notification's body, a language server's hover) is never taken as HTML
and never makes the shell fetch a picture: components/Markdown.qml with
MarkdownInk, services/Notifs.qml bodyText, modules/editor/HoverCard.qml.
Each case here is a way round a pattern that was once the guard."""

import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_editor_header as editor  # noqa: E402

RIG = {"group": "untrusted", "timeout": 180}

U = "http://pictures.invalid/"
IMG = '<img src="%sh.png">' % U

# Markdown that must lay out with no picture in the document. `html`: the
# tag's letters are shown as letters.
MARKDOWN = [
    ("a picture", "one ![p](%sa.png) two" % U, False),
    ("a picture by reference", "[r]: %sb.png\n![p][r]" % U, False),
    ("two marks", "one !![p](%sc.png) two" % U, False),
    ("three marks", "one !!![p](%sd.png) two" % U, False),
    ("a picture in a link", "[![p](%se.png)](%sf)" % (U, U), False),
    ("a picture in a picture", "![a ![b](%sg.png) c](%sh.png)" % (U, U), False),
    ("escaped ticks round a picture", "one \\`![p](%si.png)\\` two" % U, False),
    ("an open fence in a line", "one ``` ![p](%sj.png)" % U, False),
    ("a picture in a heading", "# ![p](%sk.png)" % U, False),
    ("a picture in a list", "- one\n- ![p](%sl.png)" % U, False),
    ("a picture in a quote", "> ![p](%sm.png)" % U, False),
    ("a picture in a table", "| a | b |\n|---|---|\n| ![p](%sn.png) | z |" % U, False),
    ("a picture with a pointed address", "![p](<%so.png>)" % U, False),
    ("a picture after code that looks like one", "`vec![1]` and ![p](%sp.png)" % U, False),
    ("html", "one %s two" % IMG, True),
    ("escaped ticks round html", "one \\`%s\\` two" % IMG, True),
    ("an open fence before html", "one ``` %s" % IMG, True),
    ("a fence run over a list", "one ```\n- item %s\n```" % IMG, True),
    ("html in a table's code", "| a | b |\n|---|---|\n| `x | %s | y` | z |" % IMG, True),
    ("html in a heading", "# %s" % IMG, True),
    ("html in a quote", "> %s" % IMG, True),
    ("an html block", "<div>\n%s\n</div>" % IMG, True),
    ("an svg", '<svg><image href="%sq.png"/></svg>' % U, False),
    ("a style", "<style>@import url(%sr.css);</style>" % U, False),
    ("an object", '<object data="%ss.png"></object>' % U, False),
]

# (the words, what is shown): what is not a picture is left as typed
KEPT = [
    ("code `vec![1, 2]` and `a<b>c` here", "code vec![1, 2] and a<b>c here"),
    ("1 < 2 and <b>not bold</b>", "1 < 2 and <b>not bold</b>"),
    ("**strong** and [a link](https://example.invalid/x)", "strong and a link"),
]

MADE = """import QtQuick
import qs.components
Item {
    property alias md: md
    width: 600
    height: 400
    Markdown { id: md; width: 600 }
}"""

LOOK = """(function() {
    const made = root.make(%s);
    const out = [];
    for (const text of %s) {
        made.md.text = text;
        let pictures = 0, shown = [], inks = 0;
        const walk = it => {
            if (it.objectName === "replyProse" && it.visible) {
                shown.push(it.getText(0, it.length));
                for (const r of it.resources)
                    if (r.objectName === "markdownInk") {
                        inks++;
                        pictures += r.pictures();
                    }
            }
            const kids = it.children || [];
            for (let i = 0; i < kids.length; i++)
                walk(kids[i]);
        };
        walk(made.md);
        out.push([pictures, shown.join("\\n"), inks]);
    }
    made.destroy();
    return out;
})()"""


def check_markdown_takes_no_html_and_fetches_no_picture(rig):
    """Every way round the old pattern lays out with no picture in the
    document and no tag taken as a tag; what only looks like a picture
    (code) is left as typed."""
    texts = [m[1] for m in MARKDOWN] + [k[0] for k in KEPT]
    got = rig.probe(LOOK % (json.dumps(MADE), json.dumps(texts)))
    wrong = []
    for (name, text, html), (pictures, shown, inks) in zip(MARKDOWN, got):
        if inks < 1:
            wrong.append("%s: nothing laid out" % name)
        if pictures:
            wrong.append("%s: %d picture(s) in the document of %r" % (name, pictures, text))
        if "￼" in shown:
            wrong.append("%s: an object in the words %r" % (name, shown))
        if html and "<img" not in shown:
            wrong.append("%s: the tag was taken as a tag, the words are %r" % (name, shown))
    for (text, want), (pictures, shown, inks) in zip(KEPT, got[len(MARKDOWN):]):
        if shown != want or pictures:
            wrong.append("%r is shown as %r, not %r" % (text, shown, want))
    assert not wrong, "\n".join(wrong)
    return "%d texts" % len(texts)


BODIES = [
    ('<im<img>g src="%sa.png">' % U, None),
    ('<img src="%sb.png">' % U, None),
    ('<IMG SRC="%sc.png">' % U, None),
    ('<img src="%sd.png"' % U, None),
    ('<\x85img src="%se.png">' % U, None),
    ('<a href="https://example.invalid/" onclick="x"><img src="%sf.png"></a>' % U, None),
    ('<table><tr><td><img src="%sg.png"></td></tr></table>' % U, None),
    ("<b>bold</b> <i>it</i> <u>un</u><br/>line", "<b>bold</b> <i>it</i> <u>un</u><br>line"),
    ('<a href="https://example.invalid/x?a=1">link</a>', '<a href="https://example.invalid/x?a=1">link</a>'),
    ("<A HREF='https://example.invalid/'>link</A>", '<a href="https://example.invalid/">link</a>'),
    ("1 < 2 & 3 > 2", "1 &lt; 2 & 3 > 2"),
    ("&lt;b>said as letters", "&lt;b>said as letters"),
    ("\x01b>not a mark", "b>not a mark"),
]
ALLOWED = re.compile(r'</?(?:b|i|u|s|em|strong)>|<br>|<a href="[^"<>]*">|</a>')


def check_notification_body_keeps_only_plain_marks(rig):
    """A notification's body: bold, italic, underline, a break and a link
    come through; every other `<` is spelt out, so no picture is fetched
    whichever way the tag is written."""
    got = rig.probe("%s.map(b => Notifs.bodyText(b))" % json.dumps([b[0] for b in BODIES]))
    wrong = []
    for (body, want), out in zip(BODIES, got):
        if "<" in ALLOWED.sub("", out):
            wrong.append("%r came out as %r: a mark not among the plain ones" % (body, out))
        if want is not None and out != want:
            wrong.append("%r came out as %r, not %r" % (body, out, want))
    assert not wrong, "\n".join(wrong)
    return "%d bodies" % len(BODIES)


def check_hover_card_fetches_no_picture(rig):
    """The editor's hover card (a language server's words, which come from
    the code's own comments): no picture and no tag of theirs in what is
    laid out."""
    path = os.path.join(rig.home, "untrusted-hover.txt")
    with open(path, "w") as f:
        f.write("word\n")
    try:
        rig.ipc("editor", "open", path)
        rig.wait_probe(editor.PANE + " !== null && Procedures.windowOpen", True, 8)
        rig.wait_probe("(%s?.path ?? '').endsWith('untrusted-hover.txt')" % editor.BUF, True, 8)
        for text in ("see !![p](%sa.png) here" % U, "see !!![p](%sb.png) here" % U, "see ![p](%sc.png) here" % U, "see %s here" % IMG):
            laid = editor._hover(rig, text, True, "word")[1]
            assert "![" not in laid, "%r is laid out as %r: a picture" % (text, laid)
            assert "<img" not in laid, "%r is laid out as %r: a tag" % (text, laid)
    finally:
        rig.probe("%s.closeHover()" % editor.PANE)
        rig.ipc("editor", "close")
        try:
            os.remove(path)
        except OSError:
            pass
