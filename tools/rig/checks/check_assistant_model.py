# tools/rig/checks/check_assistant_model.py
"""The assistant's conversation as models and a ListView: a channel's log
is a Transcript (plugin/src/transcript.h) and a reply's blocks are cut by
MarkdownBlocks, so a reply being written changes only its last block, and
the blocks above it and the conversation's rows are not made again; the
view (AssistantPane `talkView`) makes only the rows in sight and gives a
row scrolled away to the next, each showing its own row; Page Up and Page
Down, a row brought in and a growing reply followed at the end; a tool's
row laid out whole stays so for its own call alone; and the switch to a
tab of 300 rows, a step of a long reply and a change of the plate's
width each under a bound measured against a probe's round trip (the
three numbers are printed)."""

import statistics
import time

RIG = {"size": (1800, 1125), "group": "assistant-model", "timeout": 240}

PANE = '(Assistant.panes.find(p => p.place === "plate") ?? null)'
# the conversation's view, and a layout of it made now
VIEW = "(root.find(%s, 'objectName', 'talkView') ?? root.find(%s, 'objectName', 'talkColumn').parent.parent)" % (PANE, PANE)
LAYOUT = "(function(v) { if (v.forceLayout) v.forceLayout(); else root.find(%s, 'objectName', 'talkColumn').forceLayout(); return v.contentHeight; })" % PANE

# 300 rows on the first code tab: a question, a reply of Markdown
# (paragraphs, a list, code, a table), a tool's row, in turn
FILL = r"""(function(c) {
    c.clear();
    for (let i = 0; i < 100; i++) {
        c.add('you', 'Question ' + i + ': how does the loop in part ' + i + ' end, and what does it hand back?');
        c.add('claude', '## Part ' + i + '\n\nThe loop runs until **the queue is empty**, then hands back what it gathered. '
            + 'Each pass takes one item, looks at `item.state`, and either keeps it or drops it.\n\n'
            + '```python\ndef drain(queue):\n    out = []\n    while queue:\n        out.append(queue.pop())\n    return out\n```\n\n'
            + '- it never blocks\n- it keeps the order it was given\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\nThat is all there is to part ' + i + '.');
        c.add('tool', 'grep -n drain part' + i + '.py', 'Bash', 'ok');
    }
    return c.log.count;
})(Assistant.code)"""


def _round_trip(rig):
    times = []
    for _ in range(7):
        t0 = time.monotonic()
        rig.probe("0")
        times.append((time.monotonic() - t0) * 1000)
    return statistics.median(times)


def _open(rig, tab):
    rig.ipc("assistant", tab)
    rig.wait_plate("assistant", True)
    rig.wait_probe("%s.tab" % PANE, tab, 5)


def _shut(rig):
    rig.probe("Assistant.chat.clear()")
    rig.probe("Assistant.code.clear()")
    rig.ipc("assistant", "close")
    rig.wait_plate("assistant", False)


# the switch timed through the view's settling (settled(), left by the
# view to the next turn: Qt.callLater) and its jump to the end, laid out;
# at the end after it
SWITCH = """(function(p, v) {
    const t0 = Date.now();
    p.tab = %r;
    if (v.settling)
        v.settled();
    const h = (%s)(v);
    return [Date.now() - t0, h, v.atEnd()];
})(%s, %s)"""


def check_switch_to_a_long_tab(rig):
    """Switching from the chat tab to a code tab of 300 rows (and back)
    lays the conversation out and goes to its end in a bounded time."""
    assert rig.probe(FILL) == 300
    rig.probe("Assistant.chat.clear()")
    rig.probe("Assistant.chat.add('you', 'hello')")
    _open(rig, "chat")
    try:
        trip = _round_trip(rig)
        took = []
        for _ in range(5):
            ms, h, end = rig.probe(SWITCH % ("code", LAYOUT, PANE, VIEW))
            assert h > 0 and end, "after the switch: height %s, at the end %s" % (h, end)
            took.append(ms)
            rig.settle(0.2)
            rig.probe(SWITCH % ("chat", LAYOUT, PANE, VIEW))
            rig.settle(0.2)
        ms = statistics.median(took)
        # (700 ms with every row made and laid out at once; 26 to 29
        # with the rows in sight, the jump to the end counted, on a
        # laptop where a round trip is 33; 34 to 66 there later, by chance)
        assert ms < max(120, trip * 2), "the switch to a tab of 300 rows took %.1f ms, a round trip %.1f" % (ms, trip)
        return "switch to a tab of 300 rows: %.1f ms (median of 5; a probe's round trip %.1f ms)" % (ms, trip)
    finally:
        _shut(rig)


# one step of a reply being written: its body grown by a sentence, as
# the service's flush does it (log.setProperty), laid out at once
STEP = """(function(v) {
    const log = Assistant.chat.log;
    const t0 = Date.now();
    for (let i = 0; i < 20; i++) {
        log.setProperty(log.count - 1, 'body', log.get(log.count - 1).body + ' and then it goes on' + (i %% 5 === 4 ? '.\\n\\nA new paragraph' : ''));
        (%s)(v);
    }
    return (Date.now() - t0) / 20;
})(%s)"""
LONG = r"""(function() {
    let s = '';
    for (let i = 0; i < 150; i++)
        s += (i % 10 === 5 ? '```js\nconst x' + i + ' = ' + i + ';\nconsole.log(x' + i + ');\n```' : 'Paragraph ' + i + ' of a long reply, with **some** words and `code` in it, long enough to wrap once or twice across the plate.') + '\n\n';
    Assistant.chat.add('claude', s + 'The last one');
    return s.length;
})()"""


def check_streaming_step_on_a_long_reply(rig):
    """A step of a long reply (150 blocks, about 20 KB) being written
    costs a bounded time."""
    rig.probe("Assistant.chat.clear()")
    _open(rig, "chat")
    try:
        assert rig.probe(LONG) > 15000
        rig.settle(0.5)
        trip = _round_trip(rig)
        ms = min(rig.probe(STEP % (LAYOUT, VIEW)) for _ in range(3))
        # (on a machine full of rigs a step can cost four times what it does
        # alone: tried again while it does. What it guards against is slow
        # every time)
        for _ in range(12):
            if ms < trip / 4:
                break
            rig.settle(0.5)
            ms = min(ms, rig.probe(STEP % (LAYOUT, VIEW)))
        # (17 ms with the reply cut whole in JavaScript at each step and
        # its body laid out by the rows' hidden tool and note branches
        # too; under 3 with neither, on a laptop where a round trip is 30)
        assert ms < trip / 4, "a step of a long reply took %.2f ms, a round trip %.1f" % (ms, trip)
        return "a step of a 150-block reply: %.2f ms (the best of runs of 20; a probe's round trip %.1f ms)" % (ms, trip)
    finally:
        _shut(rig)


# every item under the plate shown (a view's pooled rows are hidden), and
# every MarkdownBlocks (no Item: among its Markdown's resources)
SHOWN = ("(function walk(i, out) { if (!i || !i.visible) return out; out.push(i);"
         " for (const k of (i.children || [])) walk(k, out);"
         " if (i.contentItem && i.contentItem !== i && !Array.prototype.includes.call(i.children || [], i.contentItem)) walk(i.contentItem, out);"
         " return out; })(root.panel('assistant', ''), [])")
BLOCKS = ("(function walk(i, out) { if (!i) return out; for (const r of (i.resources || [])) if (r.objectName === 'markdownBlocks') out.push(r);"
          " for (const k of (i.children || [])) walk(k, out);"
          " if (i.contentItem && i.contentItem !== i && !Array.prototype.includes.call(i.children || [], i.contentItem)) walk(i.contentItem, out);"
          " return out; })(root.panel('assistant', ''), [])")
TAIL = """(function() {
    const shown = () => %s;
    const blocks = (%s).find(b => b.count > 100);
    if (!blocks)
        return null;
    const reply = () => shown().find(i => i.role === 'claude');
    const prose = () => shown().filter(i => i.objectName === 'replyProse');
    const row = reply(), first = prose()[0], before = prose()[prose().length - 3];
    const log = Assistant.chat.log;
    let recut = 0, touched = 0;
    for (let i = 0; i < 20; i++) {
        log.setProperty(log.count - 1, 'body', log.get(log.count - 1).body + ' and then it goes on' + (i %% 5 === 4 ? '.\\n\\nA new paragraph' : ''));
        recut = Math.max(recut, blocks.recut);
        touched = Math.max(touched, blocks.touched);
    }
    const code = shown().filter(i => i.objectName === 'replyCode').length;
    return {row: reply() === row, first: prose()[0] === first, before: prose().includes(before), made: prose().length + code, blocks: blocks.count, recut: recut, touched: touched, length: log.get(log.count - 1).body.length};
})()""" % (SHOWN, BLOCKS)


def check_reply_changes_only_its_tail(rig):
    """A long reply being written (150 blocks, steps as the service's
    flush makes them, every fifth a new paragraph): each step cuts again
    only the last part or two and changes at most two rows of its blocks;
    the conversation's row, the first paragraph and one near the end are
    the same objects after it, and no paragraph is made twice."""
    rig.probe("Assistant.chat.clear()")
    _open(rig, "chat")
    try:
        assert rig.probe(LONG) > 15000
        rig.wait_for(lambda: rig.probe("(%s).some(b => b.count > 100)" % BLOCKS) or None, 10, what="the reply cut into its blocks (MarkdownBlocks)")
        got = rig.probe(TAIL)
        assert got["row"] is True, "the reply's row was made again as it grew"
        assert got["first"] is True and got["before"] is True, "paragraphs that did not change were made again: %s" % got
        assert got["made"] == got["blocks"], "%d paragraphs and blocks of code made for %d: %s" % (got["made"], got["blocks"], got)
        assert got["recut"] < 1000, "a step cut %d letters of a %d-letter reply again" % (got["recut"], got["length"])
        assert got["touched"] <= 2, "a step changed %d of the reply's blocks" % got["touched"]
        return "cut again at most %d letters of %d, %d blocks changed a step" % (got["recut"], got["length"], got["touched"])
    finally:
        _shut(rig)


# Each row on show against the row of the log it says it is: its role and
# body, and a reply's Markdown its body. [rows looked at, mismatches]
OWN = """(function(v, log) {
    const out = [];
    let seen = 0;
    for (const d of Array.from(v.contentItem.children).filter(d => d.visible && d.role !== undefined)) {
        seen++;
        const r = log.get(d.index);
        const blocks = (function walk(i) { for (const x of (i.resources || [])) if (x.objectName === 'markdownBlocks') return x;
            for (const k of (i.children || [])) { const f = walk(k); if (f) return f; } return null; })(d);
        if (d.role !== r.role || d.body !== r.body || (r.role === 'claude' && blocks && !blocks.text.startsWith(r.body)))
            out.push([d.index, d.role, r.role, d.body.slice(0, 40), r.body.slice(0, 40)]);
    }
    return [seen, out];
})(%s, %%s)""" % VIEW
WALK = """(function(v, log) {
    let seen = 0;
    const bad = [];
    v.stick = false;
    for (let k = 0; k < v.count; k += 17) {
        v.positionViewAtIndex(k, ListView.Beginning);
        v.forceLayout();
        const got = (%s);
        seen += got[0];
        bad.push(...got[1]);
    }
    return [seen, bad.slice(0, 5)];
})(%s, %%s)""" % (OWN % "log", VIEW)


def check_reused_rows_show_their_own_row(rig):
    """The view gives a row scrolled out of sight to the next that comes
    in: every row on show says its own role and words, through a
    conversation of 300 rows read from the top down, after it is cleared
    and said anew, and on another tab."""
    assert rig.probe(FILL) == 300
    _open(rig, "code")
    try:
        rig.settle(0.3)
        seen, bad = rig.probe(WALK % "Assistant.code.log")
        assert seen > 60 and not bad, "%d rows seen; rows on show with another row's words (index, role, its row's role, words): %s" % (seen, bad)
        # the same tab cleared and said anew, rows of other kinds at the
        # same numbers
        rig.probe("(function(c) { c.clear(); c.add('tool', 'ls', 'Bash', 'ok'); c.add('claude', 'second'); c.add('you', 'third'); })(Assistant.code)")
        rig.settle(0.3)
        seen, bad = rig.probe(OWN % "Assistant.code.log")
        assert seen == 3 and not bad, (seen, bad)
        # another tab, empty as it is gone to, its rows said there at the
        # numbers this one's had (a row made for this tab kept its words)
        rig.probe("Assistant.chat.clear()")
        rig.probe("%s.tab = 'chat'" % PANE)
        rig.settle(0.3)
        rig.probe("(function(c) { c.add('claude', 'first of chat'); c.add('note', 'a note'); c.add('claude', 'third of chat'); })(Assistant.chat)")
        rig.settle(0.3)
        seen, bad = rig.probe(OWN % "Assistant.chat.log")
        assert seen == 3 and not bad, (seen, bad)
        # and back, with rows there already
        rig.probe("%s.tab = 'code'" % PANE)
        rig.settle(0.3)
        seen, bad = rig.probe(OWN % "Assistant.code.log")
        assert seen == 3 and not bad, (seen, bad)
        # the plate shut on a long conversation, both emptied, and opened
        # on the other tab, a reply said there (each row it held let go
        # as it shut)
        assert rig.probe(FILL) == 300
        rig.settle(0.3)
        _shut(rig)
        _open(rig, "chat")
        rig.probe("Assistant.chat.add('claude', 'the first reply after')")
        rig.settle(0.3)
        seen, bad = rig.probe(OWN % "Assistant.chat.log")
        assert seen == 1 and not bad, (seen, bad)
    finally:
        _shut(rig)


# the view: where it is from its top, how far it can go, its height,
# whether it keeps to the end, and the row at its top and how far into it
WHERE = """(function(v) {
    const ds = Array.from(v.contentItem.children).filter(d => d.visible && d.role !== undefined);
    const d = ds.find(d => d.y <= v.contentY + 0.5 && d.y + d.height > v.contentY + 0.5);
    return {cy: v.contentY, y: v.contentY - v.originY, end: Math.max(0, v.contentHeight - v.height), h: v.height, stick: v.stick, top: d ? d.index : -1, into: d ? v.contentY - d.y : 0};
})(%s)""" % VIEW


def check_page_keys_and_a_row_brought_in(rig):
    """With 300 rows on show, Page Up goes up most of a view and lets go
    of the end, Page Down comes back to it and keeps to it again; a row a
    notification points to is brought to the top (bringIn), and one near
    the end brings the end."""
    assert rig.probe(FILL) == 300
    _open(rig, "code")
    try:
        rig.wait_for(lambda: rig.probe(WHERE)["stick"] or None, 5, what="the view at the end")
        at = rig.probe(WHERE)
        assert abs(at["y"] - at["end"]) < 1, at
        # (a click on the conversation gives the pane the keys)
        x, y = rig.probe("root.spot(%s)" % VIEW)
        rig.click(round(x), round(y))
        rig.settle(0.3)
        rig.key("Page_Up")
        up = rig.wait_for(lambda: (lambda w: w if not w["stick"] else None)(rig.probe(WHERE)), 5, what="Page Up to let go of the end")
        # (by where it is, not from its top: the height the view gives
        # rows it has not made is a guess, made good as they come)
        assert 0.6 * at["h"] < at["cy"] - up["cy"] < at["h"], "Page Up went from %s to %s" % (at, up)
        # (twice, it may be: the view has given up the end key's lane
        # since, so a page down is less than the page up was)
        for _ in range(2):
            rig.key("Page_Down")
            rig.settle(0.3)
        down = rig.wait_for(lambda: (lambda w: w if w["stick"] else None)(rig.probe(WHERE)), 5, what="Page Down back to the end")
        assert abs(down["y"] - down["end"]) < 1, down
        rig.probe("%s.bringIn(120)" % PANE)
        rig.settle(0.3)
        got = rig.probe(WHERE)
        assert got["top"] == 120 and abs(got["into"]) < 1 and not got["stick"], "row 120 brought in: %s" % got
        rig.probe("%s.bringIn(298)" % PANE)
        rig.settle(0.3)
        got = rig.probe(WHERE)
        assert got["stick"] and abs(got["y"] - got["end"]) < 1, "a row near the end brought in: %s" % got
    finally:
        _shut(rig)


def check_a_growing_reply_is_followed(rig):
    """At the end of 300 rows, a reply that grows by paragraphs past the
    height of the view keeps the view at its end, step by step; read from
    higher up, it does not pull the view down."""
    assert rig.probe(FILL) == 300
    _open(rig, "code")
    try:
        rig.wait_for(lambda: rig.probe(WHERE)["stick"] or None, 5, what="the view at the end")
        rig.probe("Assistant.code.add('claude', 'The start of it.')")
        off = []
        for i in range(12):
            rig.probe("(function(l) { l.setProperty(l.count - 1, 'body', l.get(l.count - 1).body + '\\n\\nParagraph %d of the reply, which goes on for a line or two across the plate as it is written.'); })(Assistant.code.log)" % i)
            rig.settle(0.15)
            w = rig.probe(WHERE)
            if not w["stick"] or abs(w["y"] - w["end"]) >= 1:
                off.append((i, w))
        assert not off, "the view left the end as the reply grew: %s" % off[:3]
        rig.probe("%s.bringIn(150)" % PANE)
        rig.settle(0.3)
        was = rig.probe(WHERE)
        rig.probe("(function(l) { l.setProperty(l.count - 1, 'body', l.get(l.count - 1).body + '\\n\\nOne more.'); })(Assistant.code.log)")
        rig.settle(0.3)
        now = rig.probe(WHERE)
        assert now["top"] == was["top"] and abs(now["into"] - was["into"]) < 1 and not now["stick"], "read from %s, the reply took it to %s" % (was, now)
    finally:
        _shut(rig)


# whether the row at index 1 of the view is a tool's row laid out whole
WHOLE = "(function(v) { v.forceLayout(); const d = v.itemAtIndex(1); const t = d ? root.find(d, 'objectName', 'toolRow') : null; return t ? t.whole : null; })(%s)" % VIEW
TOOL = ("(function(c) { c.add('you', %r); c.add('tool', 'find / -name ' + 'part'.repeat(60) + ' -print', 'Bash', 'ok'); })(Assistant.chat)")


def check_a_row_laid_out_whole_is_its_own_call(rig):
    """A tool's row laid out whole (the key at its end) stays so for that
    call alone: in the next conversation on the tab, the tool's row at the
    same place comes in folded to its two lines."""
    rig.probe("Assistant.chat.clear()")
    rig.probe(TOOL % "the first")
    _open(rig, "chat")
    try:
        rig.settle(0.3)
        assert rig.probe(WHOLE) is False
        rig.probe("%s.toggleWhole(%s.itemAtIndex(1).callKey)" % (PANE, VIEW))
        assert rig.probe(WHOLE) is True
        # a new conversation, its tool's row at the same place
        rig.probe("Assistant.chat.clear()")
        rig.settle(0.1)
        rig.probe(TOOL % "the next")
        rig.settle(0.3)
        assert rig.probe(WHOLE) is False, "the next conversation's tool row came in laid out whole"
    finally:
        _shut(rig)


RESIZE = """(function(p, v) {
    const t0 = Date.now(), widths = [];
    for (let i = 0; i < 10; i++) {
        PlateSizes.set('assistant', 'w', i %% 2 ? 600 : 660);
        (%s)(v);
        widths.push(p.width);
    }
    return [(Date.now() - t0) / 10, new Set(widths).size];
})(%s, %s)"""


def check_resize_of_a_long_conversation(rig):
    """A change of the plate's width with 300 rows on show lays the
    conversation out again in a bounded time."""
    assert rig.probe(FILL) == 300
    _open(rig, "code")
    try:
        rig.settle(0.5)
        trip = _round_trip(rig)
        ms, w = rig.probe(RESIZE % (LAYOUT, PANE, VIEW))
        ms = min([ms] + [rig.probe(RESIZE % (LAYOUT, PANE, VIEW))[0] for _ in range(2)])
        assert w == 2, "the plate's width did not change"
        # (80 ms with all 300 rows laid out again; about 2 with those in
        # sight, on a laptop where a round trip is 30)
        assert ms < trip / 2, "a width change with 300 rows took %.1f ms, a round trip %.1f" % (ms, trip)
        return "a width change with 300 rows: %.1f ms (best of 3 runs of 10; a probe's round trip %.1f ms)" % (ms, trip)
    finally:
        rig.probe("PlateSizes.reset('assistant', 'w')")
        _shut(rig)
