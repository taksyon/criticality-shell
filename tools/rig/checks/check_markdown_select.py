# tools/rig/checks/check_markdown_select.py
"""One selection over all of a page of Markdown (components/Markdown.qml),
though each paragraph and each block of code is words of its own: in the
assistant's replies, in Document control and on the shift log's NOTES page.

Checked with a real pointer: a drag from a heading through a list to a
block of code and to the last paragraph, and back up; what Ctrl+C puts on
the clipboard, as plain text; a word by two clicks, a paragraph by three,
Shift and a click, Ctrl+A; the reply menu by the whole of it; a click in
the box, or beside the words, lets go of every part; a drag held under the
end of a long reply brings the rest of it into view; the wheel still
scrolls; and a reply being written keeps what is selected over the parts
that are done."""

import json
import os
import subprocess

from rig import tool

RIG = {"group": "markdown-select", "config": {"assistant": {"nameModel": ""}, "appearance": {"fontScale": 1.1}}, "timeout": 240}

PLATE = '(Assistant.panes.find(p => p.place === "plate") ?? null)'
SAID = PLATE + ".chosenWords()"
MENU = "(function(m) { return m ? [m.x, m.y, m.width, m.height] : null; })(root.find(%s, 'objectName', 'replyMenu'))" % PLATE

PAGE = "# The core today\n\nIt runs **hot** at the edge.\n\n- rods are in\n- pumps are on\n\n```sh\nls /core\ncat rods\n```\n\nCall me when it cools."
ALL = "The core today\n\nIt runs hot at the edge.\n\nrods are in\npumps are on\n\nls /core\ncat rods\n\nCall me when it cools."

# where `words` begin, or end, in the window: [x, y] at the middle of the line
EDGE = """(function(top, words, end) {
    let t = null;
    (function walk(i) {
        if (!i || i.visible === false || t)
            return;
        if ((i.objectName === 'replyProse' || i.objectName === 'replyCode') && i.getText(0, i.length).replace(/\\u00a0/g, ' ').includes(words))
            t = i;
        for (const k of (i.children || []))
            walk(k);
        if (i.contentItem && i.contentItem !== i)
            walk(i.contentItem);
    })(top);
    if (!t)
        return null;
    const at = t.positionToRectangle(t.getText(0, t.length).replace(/\\u00a0/g, ' ').indexOf(words) + (end ? words.length : 0));
    const p = t.mapToItem(null, at.x, at.y + at.height / 2);
    return [p.x, p.y];
})(%s, %s, %s)"""


def edge(rig, words, end=False, top=PLATE, off=(0, 0)):
    x, y = rig.wait_for(lambda: rig.probe(EDGE % (top, json.dumps(words), "true" if end else "false")), 10, what="%r laid out" % words)
    return round(off[0] + x), round(off[1] + y)


def pasted(rig):
    r = subprocess.run([tool("wl-paste"), "--no-newline"], env=rig.env(), stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                       stderr=subprocess.DEVNULL, text=True, timeout=5)
    return r.stdout if r.returncode == 0 else None


def copies(rig, want):
    rig.key("ctrl+c")
    rig.wait_for(lambda: pasted(rig) == want or None, 5, what="%r on the clipboard, which has %r" % (want, pasted(rig)))


def selected(rig, top=PLATE):
    """How many parts have words selected in them."""
    return rig.probe("(function walk(i) { if (!i || i.visible === false) return 0; let n = (i.objectName === 'replyProse' || i.objectName === 'replyCode') && i.selectedText !== '' ? 1 : 0;"
                     " for (const k of (i.children || [])) n += walk(k); if (i.contentItem && i.contentItem !== i && !Array.from(i.children).includes(i.contentItem)) n += walk(i.contentItem); return n; })(%s)" % top)


def _open(rig, *said):
    rig.wait_probe("Assistant.loaded", True, 20)
    rig.probe("Assistant.chat.clear()")
    for text in said:
        rig.probe("Assistant.chat.add('claude', %s)" % json.dumps(text))
    rig.ipc("assistant", "chat")
    rig.wait_probe("(function(p) { return p ? p.shown : null; })(%s)" % PLATE, True, 10)
    rig.wait_probe("Assistant.plateOut.settled ?? true", True, 5)
    rig.settle(0.5)


def _shut(rig):
    rig.probe("(function(p) { if (p) p.entry.clear(); })(%s)" % PLATE)
    if rig.probe("Assistant.plateOut !== null"):
        rig.ipc("assistant", "close")
        rig.wait_probe("Assistant.plateOut === null", True)
    rig.probe("Assistant.chat.clear()")


def check_a_selection_runs_over_the_parts_of_a_reply(rig):
    """From inside the heading to inside the code, to the last paragraph,
    and up from there; copied as plain text, quoted by the reply menu, and
    let go of whole."""
    mark = rig.mark()
    try:
        _open(rig, "Another reply.", PAGE)
        rig.drag(edge(rig, "core today"), edge(rig, "cat", True))
        rig.wait_probe(SAID, ALL[len("The "):ALL.index(" rods\n\nCall")], 5)
        assert selected(rig) == 4, selected(rig)
        rig.wait_for(lambda: rig.probe(MENU), 5, what="the reply menu")
        rig.shot("markdown-select-reply")
        copies(rig, "core today\n\nIt runs hot at the edge.\n\nrods are in\npumps are on\n\nls /core\ncat")
        # up, from the last paragraph into the list
        rig.drag(edge(rig, "it cools"), edge(rig, "on"))
        rig.wait_probe(SAID, "on\n\nls /core\ncat rods\n\nCall me when ", 5)
        # a click beside any words selected lets go of all of it, and the
        # keys go back to the box
        rig.click(*edge(rig, "hot"))
        rig.wait_probe(SAID, "", 5)
        assert selected(rig) == 0, selected(rig)
        rig.wait_probe(PLATE + ".typing", True, 5)
        # quoted, whole
        rig.drag(edge(rig, "hot"), edge(rig, "rods are", True))
        rig.wait_for(lambda: rig.probe(MENU), 5, what="the reply menu")
        rig.click(*rig.wait_for(lambda: rig.probe("root.spot(root.find(%s, 'objectName', 'replyKey'))" % PLATE), 5, what="its REPLY key"))
        rig.wait_probe(PLATE + ".entry.text", "> hot at the edge.\n>\n> rods are\n\n", 5)
        assert selected(rig) == 0, selected(rig)
        # the box clicked: a selection over several parts goes, all of it
        rig.drag(edge(rig, "hot"), edge(rig, "rods are", True))
        rig.wait_probe(SAID, "hot at the edge.\n\nrods are", 5)
        rig.click(*rig.probe("root.spot(%s.entry)" % PLATE))
        rig.wait_probe(SAID, "", 5)
        assert selected(rig) == 0, selected(rig)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_clicks_and_keys_select(rig):
    """Two clicks take a word, and a drag from them goes by words; three a
    paragraph; Shift and a click goes on from there; Ctrl+A the whole reply and no other."""
    mark = rig.mark()
    try:
        _open(rig, "Another reply.", PAGE)
        x, y = edge(rig, "hot")
        at = (x + 6, y)
        rig.click(*at)
        rig.click(*at)
        rig.wait_probe(SAID, "hot", 5)
        rig.click(*at)
        rig.wait_probe(SAID, "It runs hot at the edge.", 5)
        rig.key("ctrl+a")
        rig.wait_probe(SAID, ALL, 5)
        copies(rig, ALL)
        rig.settle(0.7)
        # by words, into another part
        rig.click(*at)
        rig.pointer.press()
        x, y = edge(rig, "pumps")
        rig.pointer.glide(x + 6, y)
        rig.pointer.release()
        rig.wait_probe(SAID, "hot at the edge.\n\nrods are in\npumps", 5)
        # Shift and a click: on from where it was begun (the reply menu is
        # over the lines above)
        rig.settle(0.7)
        x, y = edge(rig, "ls /core")
        held = subprocess.Popen([tool("wtype"), "-M", "shift", "-s", "1200", "-m", "shift"], env=rig.env())
        rig.settle(0.4)
        rig.click(x + 4, y)
        held.wait(5)
        rig.wait_probe(SAID, "hot at the edge.\n\nrods are in\npumps are on\n\nls", 5)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_a_drag_past_the_end_brings_the_rest(rig):
    """A long reply read at its top: a drag held under the conversation
    scrolls the rest of it in and selects on, to its end and no further; the
    wheel over the words scrolls as it does without."""
    mark = rig.mark()
    paras = ["Paragraph %d of a long reply, with a few more words." % i for i in range(60)]
    try:
        _open(rig, "\n\n".join(paras), "The reply after it.")
        view = PLATE + ".view"
        rig.probe("%s.bring(0)" % view)
        rig.settle(0.3)
        start = edge(rig, "Paragraph 1 of")
        box = rig.probe("(function(v) { const p = v.mapToItem(null, 0, 0); return [p.x, p.y, v.width, v.height]; })(%s)" % view)
        rig.pointer.move(*start)
        rig.pointer.press()
        rig.pointer.glide(start[0] + 60, round(box[1] + box[3] + 40))
        rig.wait_for(lambda: rig.probe(SAID).endswith(paras[-1]), 30, what="the end of the reply selected")
        rig.settle(0.3)
        rest = rig.probe(view + ".contentY")
        rig.settle(0.3)
        assert rig.probe(view + ".contentY") == rest, "still scrolling with the reply at its end"
        rig.pointer.release()
        assert rig.probe(SAID) == "\n\n".join(paras[1:]), rig.probe(SAID)[:200]
        rig.move(round(box[0] + box[2] / 2), round(box[1] + box[3] / 2))
        rig.wheel(-4)
        rig.wait_for(lambda: rig.probe(view + ".contentY") < rest - 20, 5, what="the wheel over the words")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_a_reply_written_on_keeps_the_selection(rig):
    """What is selected over parts that are done stays while the last of the
    reply is written."""
    mark = rig.mark()
    try:
        _open(rig, PAGE)
        rig.drag(edge(rig, "core today"), edge(rig, "pumps", True))
        want = "core today\n\nIt runs hot at the edge.\n\nrods are in\npumps"
        rig.wait_probe(SAID, want, 5)
        for more in (" Or", " Or before.", " Or before.\n\nThat is all."):
            rig.probe("Assistant.chat.log.setProperty(0, 'body', %s)" % json.dumps(PAGE + more))
            rig.settle(0.2)
            assert rig.probe(SAID) == want, rig.probe(SAID)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def _window(rig, title):
    """The corner of that window, once it holds still."""
    def still():
        a = [w["rect"] for w in rig.windows() if w["title"] == title]
        rig.settle(0.3)
        return a[0] if a and a == [w["rect"] for w in rig.windows() if w["title"] == title] else None
    return rig.wait_for(still, 10, what="the %s window" % title)[:2]


def check_the_reader_and_the_notes_have_it(rig):
    """The same in Document control and on the shift log's NOTES page."""
    mark = rig.mark()
    path = os.path.join(rig.home, "page.md")
    with open(path, "w") as f:
        f.write(PAGE)
    want = "core today\n\nIt runs hot at the edge.\n\nrods are in\npumps are on\n\nls /core\ncat"
    try:
        rig.ipc("reader", "file", path)
        rig.wait_for(lambda: rig.probe("Reader.pane !== null"), 10, what="the reader")
        off = _window(rig, "Document control")
        rig.drag(edge(rig, "core today", top="Reader.pane", off=off), edge(rig, "cat", True, top="Reader.pane", off=off))
        rig.wait_for(lambda: selected(rig, "Reader.pane") == 4 or None, 5, what="four parts of the page selected")
        rig.shot("markdown-select-reader")
        copies(rig, want)
        rig.click(*edge(rig, "hot", top="Reader.pane", off=off))
        rig.wait_for(lambda: selected(rig, "Reader.pane") == 0, 5, what="let go of")
        rig.ipc("reader", "close")
        rig.wait_for(lambda: rig.probe("Reader.pane === null"), 10, what="the reader shut")
        rig.probe("ShiftLog.setNotes(%s)" % json.dumps(PAGE.replace("Call me", "Ring me")))
        rig.ipc("shiftlog", "notes")
        rig.wait_for(lambda: rig.probe("ShiftLog.windowOpen"), 10, what="the shift log")
        title = rig.wait_for(lambda: next((w["title"] for w in rig.windows() if "shift" in w["title"].lower()), None), 10, what="its window")
        off = _window(rig, title)
        page = "ShiftLog.pane"
        rig.drag(edge(rig, "core today", top=page, off=off), edge(rig, "Ring", True, top=page, off=off))
        rig.wait_for(lambda: selected(rig, page) == 5 or None, 5, what="five parts of the notes selected")
        copies(rig, want + " rods\n\nRing")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("reader", "close")
        rig.probe("(ShiftLog.setNotes(''), ShiftLog.leaf = 'log', true)")
        rig.ipc("shiftlog", "close")
