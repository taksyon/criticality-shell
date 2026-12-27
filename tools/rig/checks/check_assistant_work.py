# tools/rig/checks/check_assistant_work.py
"""Work the assistant's conversation does not do: a pane not shown (the
plate shut) makes no rows, and makes those in sight when it shows, read
from the end or where it was read; a reply's paragraphs that did not
change as it grows keep what was made of them; and each part of a reply
makes one branch, prose or code, not both."""

RIG = {"group": "assistant-work"}

# every item under the plate, shown or not
ALL = ("(function walk(i, out) { if (!i) return out; out.push(i);"
       " for (const k of (i.children || [])) walk(k, out);"
       " if (i.contentItem && i.contentItem !== i && !Array.prototype.includes.call(i.children || [], i.contentItem)) walk(i.contentItem, out);"
       " return out; })(root.panel('assistant', ''), [])")
COLUMN = "(%s.find(i => i.objectName === 'talkColumn'))" % ALL
# the rows the plate's pane made (the column's delegates)
ROWS = "(function(c) { return c ? Array.prototype.filter.call(c.children, d => d.visible && d.role !== undefined).length : -1; })(%s)" % COLUMN
# how many objects of that name are under the plate
NAMED = "(%s.filter(i => i.objectName === %%r).length)" % ALL
INKS = ("(function walk(i, out) { if (!i) return out; for (const r of (i.resources || [])) if (r.objectName === 'markdownInk') out.push(r);"
        " for (const k of (i.children || [])) walk(k, out); return out; })(root.panel('assistant', ''), []).length")
PANE = '(Assistant.panes.find(p => p.place === "plate") ?? null)'


VIEW = "(%s.find(i => i.objectName === 'talkView'))" % ALL
# where it is read: the row at the top of the view, how far down into it,
# and whether the view keeps to the end
PLACE = ("(function(v) { const ds = Array.from(v.contentItem.children).filter(d => d.visible && d.role !== undefined);"
         " const d = ds.find(d => d.y <= v.contentY + 0.5 && d.y + d.height > v.contentY + 0.5);"
         " return d ? [d.index, v.contentY - d.y, v.stick] : null; })(%s)" % VIEW)
# whether the view is at its end
AT_END = "(function(v) { return v.contentHeight <= v.height || Math.abs(v.contentY - (v.originY + v.contentHeight - v.height)) < 2; })(%s)" % VIEW


def check_shut_plate_makes_no_rows(rig):
    rig.probe("Assistant.chat.clear()")
    try:
        for i in range(30):
            rig.probe("Assistant.chat.add('claude', 'paragraph %d\\n\\nmore %d')" % (i, i))
        rig.settle(0.5)
        assert rig.probe(ROWS) == 0, "the shut plate made %s rows of a conversation no one sees" % rig.probe(ROWS)
        rig.ipc("assistant", "chat")
        rig.wait_plate("assistant", True)
        # (the rows in sight: the view makes no more than it shows)
        rig.wait_for(lambda: 0 < rig.probe(ROWS) < 30 or None, 10, what="the rows made as the plate shows")
        # read from the end, as on opening
        rig.settle(0.5)
        assert rig.probe(AT_END) is True, "the plate opened at %s, not at the end" % rig.probe(PLACE)
        # read from the middle, shut and opened again: where it was read,
        # and not following the end (the rows go as it hides, and the
        # view with them: its place is kept and put back)
        h, vh = rig.probe("(function(v) { return [v.contentHeight, v.height]; })(%s)" % VIEW)
        assert h > vh * 2, "the conversation is too short to read from its middle (%s over %s)" % (h, vh)
        rig.probe("(function(v) { v.stick = false; v.positionViewAtIndex(12, ListView.Beginning); v.contentY += 7; })(%s)" % VIEW)
        rig.settle(0.3)
        mid = rig.probe(PLACE)
        assert mid[0] == 12 and abs(mid[1] - 7) < 1 and mid[2] is False, mid
        for _ in range(2):
            rig.ipc("assistant", "close")
            rig.wait_plate("assistant", False)
            rig.wait_for(lambda: rig.probe(ROWS) == 0 or None, 10, what="the rows let go")
            rig.ipc("assistant", "chat")
            rig.wait_plate("assistant", True)
            rig.wait_for(lambda: rig.probe(ROWS) > 0 or None, 10, what="the rows made again")
            rig.settle(0.5)
            at = rig.probe(PLACE)
            assert at[0] == mid[0] and abs(at[1] - mid[1]) < 2 and at[2] is False, "read from %s, opened again at %s" % (mid, at)
        # a reply that comes while it is read from the middle does not pull it down
        rig.probe("Assistant.chat.add('claude', 'one more\\n\\nat the end')")
        rig.settle(0.5)
        at = rig.probe(PLACE)
        assert at[0] == mid[0] and abs(at[1] - mid[1]) < 2, "read from %s, a reply took it to %s" % (mid, at)
        # back at the end, shut and opened: at the end again, and following it
        rig.probe("%s.toEnd()" % VIEW)
        rig.probe("(function(v) { v.stick = true; })(%s)" % VIEW)
        rig.ipc("assistant", "close")
        rig.wait_plate("assistant", False)
        rig.probe("Assistant.chat.add('claude', 'said while shut')")
        rig.ipc("assistant", "chat")
        rig.wait_plate("assistant", True)
        rig.wait_for(lambda: rig.probe(ROWS) > 0 or None, 10, what="the rows made again")
        rig.settle(0.5)
        assert rig.probe(AT_END) is True, "opened at %s, not at the end" % rig.probe(PLACE)
        last = rig.probe("Array.from(%s.contentItem.children).some(d => d.visible && d.index === 31)" % VIEW)
        assert last is True, "the row said while shut is not in sight"
    finally:
        rig.probe("Assistant.chat.clear()")
        rig.ipc("assistant", "close")
        rig.wait_plate("assistant", False)


def check_unchanged_paragraph_is_kept(rig):
    rig.probe("Assistant.chat.clear()")
    rig.ipc("assistant", "chat")
    rig.wait_plate("assistant", True)
    try:
        rig.probe("Assistant.chat.add('claude', 'first words\\n\\nsecond')")
        rig.wait_for(lambda: rig.probe(NAMED % "replyProse") == 2 or None, 10, what="the reply laid out")
        # in one go: the paragraph that did not change is the same object
        # after the last one grew (a fresh list made every one again)
        same = rig.probe("""(function() {
            const first = () => %s.find(i => i.objectName === 'replyProse' && i.getText(0, i.length).indexOf('first words') >= 0);
            const was = first();
            const log = Assistant.chat.log;
            log.setProperty(log.count - 1, 'body', 'first words\\n\\nsecond and third');
            return was !== undefined && was === first();
        })()""" % ALL)
        assert same is True, "the paragraph that did not change was made again as the reply grew"
    finally:
        rig.probe("Assistant.chat.clear()")
        rig.ipc("assistant", "close")
        rig.wait_plate("assistant", False)


def check_each_part_makes_one_branch(rig):
    rig.probe("Assistant.chat.clear()")
    rig.ipc("assistant", "chat")
    rig.wait_plate("assistant", True)
    try:
        rig.probe("Assistant.chat.add('claude', 'words\\n\\n```python\\nx = 1\\n```')")
        rig.wait_for(lambda: rig.probe(NAMED % "replyCode") >= 1 or None, 10, what="the code laid out")
        got = (rig.probe(NAMED % "replyProse"), rig.probe(NAMED % "replyCode"), rig.probe(INKS))
        assert got == (1, 1, 1), "one paragraph and one block made (prose, code, inks) %s, not (1, 1, 1)" % (got,)
    finally:
        rig.probe("Assistant.chat.clear()")
        rig.ipc("assistant", "close")
        rig.wait_plate("assistant", False)
