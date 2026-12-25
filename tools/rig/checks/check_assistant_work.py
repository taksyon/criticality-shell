# tools/rig/checks/check_assistant_work.py
"""Work the assistant's conversation does not do: a pane not shown (the
plate shut) makes no rows, and makes
them when it shows, read from the end; a reply's paragraphs that did not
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
ROWS = "(function(c) { return c ? Array.prototype.filter.call(c.children, d => d.role !== undefined).length : -1; })(%s)" % COLUMN
# how many objects of that name are under the plate
NAMED = "(%s.filter(i => i.objectName === %%r).length)" % ALL
INKS = ("(function walk(i, out) { if (!i) return out; for (const r of (i.resources || [])) if (r.objectName === 'markdownInk') out.push(r);"
        " for (const k of (i.children || [])) walk(k, out); return out; })(root.panel('assistant', ''), []).length")
PANE = '(Assistant.panes.find(p => p.place === "plate") ?? null)'


def check_shut_plate_makes_no_rows(rig):
    rig.probe("Assistant.chat.clear()")
    try:
        for i in range(30):
            rig.probe("Assistant.chat.add('claude', 'paragraph %d\\n\\nmore %d')" % (i, i))
        rig.settle(0.5)
        assert rig.probe(ROWS) == 0, "the shut plate made %s rows of a conversation no one sees" % rig.probe(ROWS)
        rig.ipc("assistant", "chat")
        rig.wait_plate("assistant", True)
        rig.wait_for(lambda: rig.probe(ROWS) == 30 or None, 10, what="the rows made as the plate shows")
        # read from the end, as on opening
        rig.settle(0.5)
        y, h, vh = rig.probe("(function(v) { return [v.contentY, v.contentHeight, v.height]; })(%s.parent.parent)" % COLUMN)
        assert h <= vh or abs(y - (h - vh)) < 2, "the plate opened at %s of %s (view %s), not at the end" % (y, h, vh)
        # read from the middle, shut and opened again: where it was read,
        # and not following the end (the rows go as it hides, and the
        # view with them: its place is kept and put back)
        view = "(%s.parent.parent)" % COLUMN
        assert h > vh * 2, "the conversation is too short to read from its middle (%s over %s)" % (h, vh)
        rig.probe("(function(v) { v.contentY = Math.round(v.contentHeight / 3); })(%s)" % view)
        rig.settle(0.3)
        mid = rig.probe("%s.contentY" % view)
        assert rig.probe("%s.stick" % view) is False
        for _ in range(2):
            rig.ipc("assistant", "close")
            rig.wait_plate("assistant", False)
            rig.wait_for(lambda: rig.probe(ROWS) == 0 or None, 10, what="the rows let go")
            rig.ipc("assistant", "chat")
            rig.wait_plate("assistant", True)
            rig.wait_for(lambda: rig.probe(ROWS) == 30 or None, 10, what="the rows made again")
            rig.settle(0.5)
            y, stick = rig.probe("(function(v) { return [v.contentY, v.stick]; })(%s)" % view)
            assert abs(y - mid) < 2 and stick is False, "read from %s, opened again at %s (following the end: %s)" % (mid, y, stick)
        # a reply that comes while it is read from the middle does not pull it down
        rig.probe("Assistant.chat.add('claude', 'one more\\n\\nat the end')")
        rig.settle(0.5)
        assert abs(rig.probe("%s.contentY" % view) - mid) < 2
        # back at the end, shut and opened: at the end again, and following it
        rig.probe("%s.toEnd()" % view)
        rig.probe("(function(v) { v.stick = true; })(%s)" % view)
        rig.ipc("assistant", "close")
        rig.wait_plate("assistant", False)
        rig.probe("Assistant.chat.add('claude', 'said while shut')")
        rig.ipc("assistant", "chat")
        rig.wait_plate("assistant", True)
        rig.wait_for(lambda: rig.probe(ROWS) == 32 or None, 10, what="the rows made again")
        rig.settle(0.5)
        y, h, vh = rig.probe("(function(v) { return [v.contentY, v.contentHeight, v.height]; })(%s)" % view)
        assert abs(y - (h - vh)) < 2, "opened at %s of %s (view %s), not at the end" % (y, h, vh)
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
