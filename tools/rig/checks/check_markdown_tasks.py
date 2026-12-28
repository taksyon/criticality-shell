# tools/rig/checks/check_markdown_tasks.py
"""The boxes of a Markdown task list (components/Markdown.qml), pressed with
a real pointer: in Document control the tick goes into the draft as one
letter, line ends kept, SAVE writes it and stops once at a file changed
elsewhere meanwhile; on the shift log's NOTES page it goes into the notes'
file; in a reply of the assistant's it is for the eye, and the reply is as
it was said. Which boxes a text has, and the text with one ticked, is
MarkdownTasks' (C++): none in a block of code, whatever fences it."""

import json
import os

RIG = {"group": "markdown-tasks", "config": {"assistant": {"nameModel": ""}, "appearance": {"fontScale": 1.35}}, "timeout": 240}

PLATE = '(Assistant.panes.find(p => p.place === "plate") ?? null)'

PAGE = """# Start-up

- [ ] rods in
- [x] pumps on
  - [ ] pump A, a longer line that is wrapped onto a second one where the page it is on is not a wide one
  - plain

```md
- [ ] not a box
```

1. [ ] turbine
2. [X] breaker
"""

# every box on show under an item, in order: [ticked, x, y] in its window
BOXES = """(function(top) {
    const out = [];
    (function walk(i) {
        if (!i || i.visible === false)
            return;
        if (i.objectName === 'taskBox') {
            const p = i.mapToItem(null, i.width / 2, i.height / 2);
            out.push([i.on, p.x, p.y]);
        }
        for (const k of (i.children || []))
            walk(k);
        if (i.contentItem && i.contentItem !== i && !Array.from(i.children).includes(i.contentItem))
            walk(i.contentItem);
    })(top);
    return out.sort((a, b) => a[2] - b[2]);
})(%s)"""

# (text, whether each box is ticked, what is said of it)
CASES = [
    ("- [ ] a\n- [x] b\n- c\n- [X] d", "-xx", "a plain list"),
    ("* [ ] a\n+ [x] b\n\n1. [ ] c\n2) [x] d", "-x-x", "every mark a list has"),
    ("- [ ] a\n  - [x] b\n    - c\n  - [ ] d\n> - [ ] e", "-x--", "lists in lists, and in a quote"),
    ("```\n- [ ] a\n\n- [ ] b\n```\n- [x] c\n\n~~~md\n- [ ] d\n\n- [ ] e\n~~~\n\n````\n```\n- [ ] f\n````\n- [ ] g", "x-", "none in a block of code"),
    ("- [ ] a\n\n```\n- [ ] b\n\n- [ ] c", "-", "nor in one not closed yet"),
    ("# h\r\n\r\n- [ ] a\r\n- [x] b\r\n\r\n```\r\n- [ ] no\r\n```\r\n\r\n- [ ] c\r\n", "-x-", "two letters at a line's end"),
    ("- \\[ ] a\n- [ ]b\n- [y] c\n- [ ]\n\nd [ ] e\n\n    - [ ] f", "", "what only looks like one"),
    ("- [x] a  \n  b\n- [ ] c", "x-", "a line broken by hand in an item"),
]


# MarkdownTasks, which an expression of the probe's does not see
TASKS = """import QtQuick
import Criticality
QtObject {
    objectName: "tasks"
    function of(t) { return MarkdownTasks.states(t); }
    function toggled(t, n, on) { return MarkdownTasks.toggled(t, n, on); }
}"""


def _window(rig, title):
    """Where its window is, once it stands still (a new one is listed a
    title bar high for a moment)."""
    def look():
        rects = []
        for _ in range(2):
            rig.settle(0.15)
            rects.append(next((w["rect"] for w in rig.windows() if title in w["title"].lower()), None))
        return rects[0][:2] if rects[0] and rects[0] == rects[1] and rects[0][3] > 100 else None
    return rig.wait_for(look, 10, what="the window %r" % title)


def _boxes(rig, top, want):
    """The boxes on show, once they are ticked as `want` says ("-x")."""
    def look():
        found = rig.probe(BOXES % top)
        return found if "".join("x" if b[0] else "-" for b in found) == want else None
    return rig.wait_for(look, 5, what="the boxes %s on the page, which has %s" % (want, "".join("x" if b[0] else "-" for b in rig.probe(BOXES % top))))


def _press(rig, box, off=(0, 0)):
    rig.click(round(off[0] + box[1]), round(off[1] + box[2]))


def _read(path):
    with open(path, newline="") as f:
        return f.read()


def check_boxes_are_what_the_page_shows(rig):
    rig.probe("(root.make(%s), true)" % json.dumps(TASKS))
    made = "root.made.find(m => m.objectName === 'tasks')"
    for text, want, what in CASES:
        got = "".join("x" if on else "-" for on in rig.probe("%s.of(%s)" % (made, json.dumps(text))))
        assert got == want, "%s: %r, not %r" % (what, got, want)
        for n, c in enumerate(want):
            new = rig.probe("%s.toggled(%s, %d, %s)" % (made, json.dumps(text), n, "false" if c == "x" else "true"))
            changed = [i for i in range(len(text)) if new[i] != text[i]]
            assert len(new) == len(text) and len(changed) == 1, "%s: box %d changed %r" % (what, n, changed)
            assert new[changed[0]] == (" " if c == "x" else "x") and text[changed[0] - 1] == "[", (what, n, new)
        assert rig.probe("%s.toggled(%s, %d, true)" % (made, json.dumps(text), len(want))) == text, what


def check_a_box_pressed_in_the_reader(rig):
    mark = rig.mark()
    path = os.path.join(rig.home, "start-up.md")
    was = PAGE.replace("\n", "\r\n")
    with open(path, "w", newline="") as f:
        f.write(was)
    try:
        rig.ipc("reader", "file", path)
        rig.wait_for(lambda: rig.probe("Reader.pane !== null"), 10, what="the reader")
        off = _window(rig, "document control")
        boxes = _boxes(rig, "Reader.pane", "-x--x")
        rig.shot("markdown-tasks-reader")
        _press(rig, boxes[2], off)
        boxes = _boxes(rig, "Reader.pane", "-xx-x")
        now = was.replace("[ ] pump A", "[x] pump A")
        assert rig.probe("Reader.draft") == now, rig.probe("Reader.draft")
        assert rig.probe("Reader.dirty") is True and _read(path) == was, "written without SAVE"
        _press(rig, boxes[4], off)
        _boxes(rig, "Reader.pane", "-xx--")
        now = now.replace("[X]", "[ ]")
        # (the keys are the pane's after a press)
        rig.key("ctrl+s")
        rig.wait_probe("Reader.dirty", False, 5)
        assert _read(path) == now, _read(path)
        # changed elsewhere with a tick not saved: SAVE stops once
        _press(rig, _boxes(rig, "Reader.pane", "-xx--")[0], off)
        _boxes(rig, "Reader.pane", "xxx--")
        with open(path, "w", newline="") as f:
            f.write("- [ ] theirs\n")
        rig.wait_probe("Reader.overtaken", True, 5)
        rig.probe("Reader.save()")
        rig.settle(0.3)
        assert _read(path) == "- [ ] theirs\n", "SAVE wrote over a change made elsewhere"
        rig.wait_for(lambda: "SAVE AGAIN" in rig.probe("root.find(Reader.pane, 'objectName', 'readerStatus').text"), 5, what="the header saying so")
        rig.probe("Reader.save()")
        rig.wait_probe("Reader.dirty", False, 5)
        assert _read(path) == now.replace("[ ] rods", "[x] rods"), _read(path)
        assert rig.probe("Reader.overtaken || Reader.warned") is False
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("Reader.revert()")
        rig.ipc("reader", "close")
        rig.wait_for(lambda: rig.probe("Reader.pane === null"), 10, what="the reader shut")


def check_a_box_leaves_a_long_page_where_it_is(rig):
    """The page is laid out again from the paragraph that changed: what is
    read stays under the pointer."""
    mark = rig.mark()
    path = os.path.join(rig.home, "long.md")
    with open(path, "w") as f:
        f.write("".join("## Part %d\n\nSome words.\n\n- [ ] one of %d\n- [ ] two\n\n" % (i, i) for i in range(40)))
    page = "root.find(Reader.pane, 'objectName', 'readerPage')"
    try:
        rig.ipc("reader", "file", path)
        rig.wait_for(lambda: rig.probe("Reader.pane !== null"), 10, what="the reader")
        off = _window(rig, "document control")
        rig.wait_for(lambda: len(rig.probe(BOXES % "Reader.pane")) == 80 or None, 10, what="80 boxes")
        rig.probe("(%s.scroller.contentY = 2000, true)" % page)
        rig.settle(0.3)
        top = rig.probe("%s.scroller.mapToItem(null, 0, 0).y" % page)
        n, box = next((n, b) for n, b in enumerate(rig.probe(BOXES % "Reader.pane")) if b[2] > top + 200)
        _press(rig, box, off)
        rig.wait_for(lambda: rig.probe(BOXES % "Reader.pane")[n][0], 5, what="box %d ticked" % n)
        rig.settle(0.3)
        assert abs(rig.probe("%s.scroller.contentY" % page) - 2000) < 1, rig.probe("%s.scroller.contentY" % page)
        assert abs(rig.probe(BOXES % "Reader.pane")[n][2] - box[2]) < 1
        want = "one of %d" % (n // 2) if n % 2 == 0 else "two"
        assert "- [x] " + want in rig.probe("Reader.draft") and rig.probe("Reader.draft").count("[x]") == 1
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("Reader.revert()")
        rig.ipc("reader", "close")
        rig.wait_for(lambda: rig.probe("Reader.pane === null"), 10, what="the reader shut")


def check_a_box_pressed_in_the_notes(rig):
    mark = rig.mark()
    path = os.path.join(rig.state_dir, "shiftlog-notes.txt")
    try:
        rig.probe("ShiftLog.setNotes(%s)" % json.dumps(PAGE))
        rig.ipc("shiftlog", "notes")
        rig.wait_for(lambda: rig.probe("ShiftLog.windowOpen"), 10, what="the shift log")
        off = _window(rig, "shift")
        boxes = _boxes(rig, "ShiftLog.pane", "-x--x")
        _press(rig, boxes[3], off)
        _boxes(rig, "ShiftLog.pane", "-x-xx")
        rig.shot("markdown-tasks-notes")
        rig.wait_for(lambda: _read(path) == PAGE.replace("[ ] turbine", "[x] turbine"), 5, what="the notes' file written")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("(ShiftLog.setNotes(''), ShiftLog.leaf = 'log', true)")
        rig.ipc("shiftlog", "close")


def check_a_box_in_a_reply_is_for_the_eye(rig):
    """Ticked here, and still so with the plate shut and out again; the
    reply is as Claude wrote it."""
    mark = rig.mark()
    try:
        rig.wait_probe("Assistant.loaded", True, 20)
        rig.probe("Assistant.chat.clear()")
        rig.probe("Assistant.chat.add('claude', %s)" % json.dumps(PAGE))
        rig.ipc("assistant", "chat")
        rig.wait_probe("(function(p) { return p ? p.shown : null; })(%s)" % PLATE, True, 10)
        rig.wait_probe("Assistant.plateOut.settled ?? true", True, 5)
        rig.settle(0.5)
        _press(rig, _boxes(rig, PLATE, "-x--x")[0])
        _press(rig, _boxes(rig, PLATE, "xx--x")[1])
        _boxes(rig, PLATE, "x---x")
        rig.shot("markdown-tasks-reply")
        assert rig.probe("Assistant.chat.log.get(0).body") == PAGE, "the reply was written into"
        rig.ipc("assistant", "close")
        rig.wait_probe("Assistant.plateOut === null", True)
        rig.ipc("assistant", "chat")
        rig.wait_probe("(function(p) { return p ? p.shown : null; })(%s)" % PLATE, True, 10)
        _boxes(rig, PLATE, "x---x")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        if rig.probe("Assistant.plateOut !== null"):
            rig.ipc("assistant", "close")
            rig.wait_probe("Assistant.plateOut === null", True)
        rig.probe("Assistant.chat.clear()")
