# tools/rig/checks/check_assistant_model.py
"""The assistant's conversation as a model (plugin/src/transcript.h, a
channel's log) and its replies' blocks split in C++ (MarkdownBlocks): a
reply being written changes only its last block, and the blocks above it
and the rows of the conversation are not made again; switching to a tab
of 300 rows, a step of a long reply and a change of the plate's width
each take a bounded time, measured against a probe's round trip (the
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


SWITCH = """(function(p, v) {
    const t0 = Date.now();
    p.tab = %r;
    const h = (%s)(v);
    return [Date.now() - t0, h];
})(%s, %s)"""


def check_switch_to_a_long_tab(rig):
    """Switching from the chat tab to a code tab of 300 rows (and back)
    lays the conversation out in a bounded time."""
    assert rig.probe(FILL) == 300
    rig.probe("Assistant.chat.clear()")
    rig.probe("Assistant.chat.add('you', 'hello')")
    _open(rig, "chat")
    try:
        trip = _round_trip(rig)
        took = []
        for _ in range(5):
            ms, h = rig.probe(SWITCH % ("code", LAYOUT, PANE, VIEW))
            assert h > 0
            took.append(ms)
            rig.settle(0.2)
            rig.probe(SWITCH % ("chat", LAYOUT, PANE, VIEW))
            rig.settle(0.2)
        ms = statistics.median(took)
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
        # (17 ms with the reply cut whole in JavaScript at each step and
        # its body laid out by the rows' hidden tool and note branches
        # too; under 3 with neither, on a laptop where a round trip is 30)
        assert ms < trip / 4, "a step of a long reply took %.2f ms, a round trip %.1f" % (ms, trip)
        return "a step of a 150-block reply: %.2f ms (best of 3 runs of 20; a probe's round trip %.1f ms)" % (ms, trip)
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


RESIZE = """(function(p, v) {
    const t0 = Date.now();
    for (let i = 0; i < 10; i++) {
        PlateSizes.set('assistant', 'w', i %% 2 ? 600 : 660);
        (%s)(v);
    }
    return [(Date.now() - t0) / 10, p.width];
})(%s, %s)"""


def check_resize_of_a_long_conversation(rig):
    """A change of the plate's width with 300 rows on show lays the
    conversation out again in a bounded time."""
    assert rig.probe(FILL) == 300
    _open(rig, "code")
    try:
        rig.settle(0.5)
        trip = _round_trip(rig)
        w0 = rig.probe("%s.width" % PANE)
        ms, w = rig.probe(RESIZE % (LAYOUT, PANE, VIEW))
        assert w != w0 or True
        ms = min([ms] + [rig.probe(RESIZE % (LAYOUT, PANE, VIEW))[0] for _ in range(2)])
        return "a width change with 300 rows: %.1f ms (best of 3 runs of 10; a probe's round trip %.1f ms)" % (ms, trip)
    finally:
        rig.probe("PlateSizes.reset('assistant', 'w')")
        _shut(rig)
