# tools/rig/checks/check_assistant_scroll.py
"""Scrolling a long conversation of a Claude Code tab, tool calls most of
it and rows of every height, with focus mode off and on: no row moves under
the view as it goes (each is put in its place at the height it has, not at
the one the row it was before had), so a scroll up goes up; the mark at the
side keeps its length and goes one way, from the very top to the very end;
a tool's row is given no more of a long command than it shows, and nothing
of it while it is folded away; and what fills the view folded away leaves
other words on show, never none."""

from rig import static

RIG = {
    "size": (1800, 1125),
    "config": {"assistant": {"width": 540, "margin": 24, "measure": 760, "messageFont": "Noto Sans", "messageFontSize": 14,
                             "commandFontSize": 12, "focus": False}, "appearance": {"fontScale": 1.1}},
    "group": "assistant-scroll",
    "timeout": 180,
}

PANE = '(Assistant.panes.find(p => p.place === "plate") ?? null)'
VIEW = "root.find(%s, 'objectName', 'talkView')" % PANE

# 300 rows, in fifteens of twenty: a message, four replies (a line, and
# some paragraphs and a list), fifteen calls with and without a word on
# what they are for, of a few characters, a few hundred or ten thousand
FILL = r"""(function(c) {
    c.clear();
    const line = i => 'grep -n "part ' + i + '" src/loop' + i + '.py | sed -e "s/a/b/" && echo done ' + i + '; ';
    for (let i = 0; i < 15; i++) {
        c.add('you', 'Question ' + i + ': how does the loop in part ' + i + ' end, and what does it hand back?');
        for (let j = 0; j < 4; j++) {
            c.add('claude', 'The loop of part ' + i + '.' + j + ' runs until **the queue is empty**. '
                + (j === 3 ? 'Each pass takes one item, looks at `item.state`, and either keeps it or drops it.\n\n- it never blocks\n- it keeps the order\n\n'.repeat(1 + i % 4) + 'That is all.' : ''));
            for (let k = 0; k < (j === 0 ? 3 : 4); k++)
                c.add('tool', k === 0 ? 'src/a.py' : line(i).repeat(j === 1 && k === 1 ? 160 : k * 2), k === 0 ? 'Edit' : 'Bash', 'ok', 'call-' + i + '-' + j + '-' + k, -1,
                    k === 2 ? 'Look at the loop of part ' + i : k === 3 ? 'Count what is left in the queue of part ' + i + ' after it has run, and say which of the items were dropped on the way' : '');
        }
    }
    return c.log.count;
})(Assistant.code)"""

# A flick kept at its fastest, up for `n` frames and down again, through
# the shell's own Coast; at each step where the rows in sight are in the
# content (one seen before that is elsewhere now has moved), which is at the
# top, where the view stands, and the mark. (A step is each time the view
# says it moved, which is more than once a frame: `frames`.)
SCROLL = """(function(v, n) {
    const mark = root.find(%s, 'objectName', 'talkMark');
    const b = Assistant.readings.bench = {moved: [], top: [], at: [], tall: [], y: [], turn: 0, seen: {}, dir: -1, togo: n, on: true};
    const c = v.coast;
    v.letGo(); v.stick = false;
    const go = () => {
        if (!b.on) return;
        const seen = {}, i0 = v.indexAt(1, v.contentY + 1), i1 = v.indexAt(1, v.contentY + v.height - 2);
        for (let i = i0; i >= 0 && i <= i1; i++) {
            const it = v.itemAtIndex(i);
            if (!it) continue;
            seen[i] = it.y;
            if (b.seen[i] !== undefined && Math.abs(b.seen[i] - it.y) > 0.5) b.moved.push([b.top.length, i, Math.round(it.y - b.seen[i])]);
        }
        b.seen = seen;
        b.top.push(i0); b.at.push(mark.y); b.tall.push(mark.height); b.y.push(v.contentY);
        // (round again near an end too: the flick goes by the clock, so the
        // slower the frames the further `n` of them take it; or at the end
        // itself, which a long frame's step goes to from further off than
        // that, and where the row at the foot is the end mark, no row)
        const over = v.originY + Math.max(0, v.contentHeight - v.height);
        if (--b.togo <= 0 || (b.dir < 0 ? i0 <= 3 || v.contentY <= v.originY + 0.5 : i1 >= v.count - 4 || v.contentY >= over - 0.5)) {
            if (b.dir > 0) { b.on = false; c.stop(); v.contentYChanged.disconnect(go); return; }
            b.dir = 1; b.togo = Math.round(n * 0.7); b.turn = b.top.length;
        }
        c.vy = b.dir * 5000;
        // (the step that took the view to an end is the coast's last: it
        // stops once the step is done, after this, whatever speed it was
        // given here. Set going again then.)
        Qt.callLater(kick);
    };
    const kick = () => { if (b.on && c.vy === 0) { c.active = v; c.vy = b.dir * 5000; } };
    v.contentYChanged.connect(go);
    c.active = v;
    c.vy = -5000;
})(%s, %%d)""" % (PANE, VIEW)
# the mark with the view at one end or the other: where it begins and ends,
# as shares of its box
ENDS = """(function(v, top) {
    v.letGo(); v.stick = false;
    if (top) v.positionViewAtBeginning(); else v.positionViewAtEnd();
    v.forceLayout();
    const m = root.find(%s, 'objectName', 'talkMark');
    return [m.y / m.parent.height, (m.y + m.height) / m.parent.height];
})(%s, %%s)""" % (PANE, VIEW)
# how much each tool's row in the view is given to lay out: the most any
# has, and the most one folded away has
GIVEN = """(function(v) {
    let most = 0, folded = 0, rows = 0;
    for (const it of v.contentItem.children) {
        if (it.role !== 'tool' || it.pooled) continue;
        rows++;
        const walk = i => { let n = typeof i.text === 'string' ? i.text.length : 0; for (const k of i.children) n = Math.max(n, walk(k)); return n; };
        let tool = null;
        const find = i => { if (i.objectName === 'toolRow') tool = i; for (const k of i.children) if (!tool) find(k); };
        find(it);
        const n = walk(tool);
        if (it.single) most = Math.max(most, n); else folded = Math.max(folded, n);
    }
    return {most: most, folded: folded, rows: rows};
})(%s)""" % VIEW


def frames(b):
    """The steps of a scroll that are a frame's last, on the way up and on
    the way down: what was drawn.

    The view says it moved more than once a frame: as the coast puts it
    somewhere, at a fraction of a pixel, and again as the Flickable under it
    sets it on a whole pixel (its `fixup`, run as the rows are laid out:
    the nearest one within a quarter, so by less than a pixel either way).
    Set back a twelfth of a pixel on the way up, over the line between two
    rows, the row at the top was one further down than a step before: once
    in 150 frames or so, with no row moved and nothing of it drawn. So a
    step with another less than a pixel from it right after is passed
    over; a frame of this flick is 80 px or more from the one before, and
    a view that jumps back does it by a row. (The frame it turned round in
    is the last of the way up, whichever of its steps said so.)"""
    y = b["y"]
    drawn = [k for k in range(len(y)) if k + 1 == len(y) or abs(y[k + 1] - y[k]) >= 1]
    turned = min(k for k in drawn if k >= b["turn"] - 1)
    return [k for k in drawn if k <= turned], [k for k in drawn if k > turned]


@static
def check_a_step_set_on_its_pixel_is_no_step_back():
    """`frames` on made-up steps: the view set back a fraction on the way
    up is passed over, in the frame it turned in too, and a view that went
    back a row is not."""
    # (two steps a frame: put at a fraction, then set on its pixel, once
    # back over the line between rows 7 and 8)
    y = [900.4, 900, 799.92, 800, 700.3, 700, 620.6, 621, 700, 700, 800, 800]
    top = [9, 9, 7, 8, 6, 6, 5, 5, 6, 6, 8, 8]
    assert top[:7] != sorted(top[:7], reverse=True)
    rose, fell = frames({"y": y, "top": top, "turn": 7})
    assert (rose, fell) == ([1, 3, 5, 7], [9, 11]), (rose, fell)
    assert [top[k] for k in rose] == [9, 8, 6, 5] and [top[k] for k in fell] == [6, 8]
    # (and a row's height back, in a frame of its own)
    rose, fell = frames({"y": [900, 900, 800, 800, 844, 844, 700, 700, 800, 800], "top": [9, 9, 7, 7, 8, 8, 6, 6, 7, 7], "turn": 8})
    up = [[9, 9, 7, 7, 8, 8, 6, 6, 7, 7][k] for k in rose]
    assert up == [9, 7, 8, 6] and up != sorted(up, reverse=True), up


def opened(rig, focus):
    assert rig.probe(FILL) == 300
    rig.write_config({"assistant": {"focus": focus}})
    rig.wait_probe("Config.assistant.focus", focus, 5)
    rig.ipc("assistant", "code")
    rig.wait_plate("assistant", True)
    rig.wait_probe("%s.count" % VIEW, 300, 10)
    rig.settle(0.8)


def shut(rig):
    rig.probe("Assistant.code.clear()")
    rig.ipc("assistant", "close")
    rig.wait_plate("assistant", False)


def scrolls(rig, focus):
    opened(rig, focus)
    try:
        rig.probe(SCROLL % 150)
        # (over, or come to a stop at an end it should not have reached yet)
        was = -1
        while True:
            rig.settle(0.7)
            b = rig.probe("Assistant.readings.bench")
            if not b["on"] or len(b["top"]) == was:
                break
            was = len(b["top"])
        assert not b["moved"], "rows moved under the view, %d times: [frame, row, px] %r" % (len(b["moved"]), b["moved"][:12])
        assert not b["on"], "the scroll stopped after %d frames, at row %d" % (len(b["top"]), b["top"][-1])
        rose, fell = frames(b)
        up, down = [b["top"][k] for k in rose], [b["top"][k] for k in fell]
        # (the view itself goes one way too, whatever row is at its top)
        back = [(k, b["top"][k], b["y"][j], b["y"][k]) for way in (rose, fell) for j, k in zip(way, way[1:]) if (b["y"][k] > b["y"][j]) == (way is rose)]
        assert not back, "the view went back the way it came at [step, row, from, to] %r" % back[:12]
        assert up == sorted(up, reverse=True) and up[0] - up[-1] > 30, "scrolled up, the row at the top went %r" % up
        assert down == sorted(down) and down[-1] - down[0] > 30, "scrolled down, the row at the top went %r" % down
        assert max(b["tall"]) - min(b["tall"]) < 0.5, "the mark's length went from %.1f to %.1f" % (min(b["tall"]), max(b["tall"]))
        at = [b["at"][k] for k in rose]
        back = [(rose[i + 1], b["top"][rose[i + 1]], round(x, 2), round(y, 2)) for i, (x, y) in enumerate(zip(at, at[1:])) if y > x + 0.5]
        assert not back and at[0] - at[-1] > 20, "scrolled up from %.0f to %.0f, the mark went back down at [step, row, from, to] %r" % (at[0], at[-1], back)
        top, end = rig.probe(ENDS % "true"), rig.probe(ENDS % "false")
        assert abs(top[0]) < 0.002 and top[1] < 0.5, "at the top the mark is at %r" % top
        assert abs(end[1] - 1) < 0.002 and end[0] > 0.5, "at the end the mark is at %r" % end
        return "%d rows up in %d frames" % (up[0] - up[-1], len(up))
    finally:
        rig.probe("(function(v) { v.coast.stop(); Assistant.readings.bench = undefined; })(%s)" % VIEW)
        shut(rig)


def check_no_row_moves_under_a_scroll(rig):
    return scrolls(rig, False)


def check_no_row_moves_under_a_scroll_in_focus_mode(rig):
    return scrolls(rig, True)


def check_a_long_command_is_laid_out_only_as_far_as_it_shows(rig):
    for focus in (False, True):
        opened(rig, focus)
        try:
            most, folded, rows = 0, 0, 0
            for i in range(0, 300, 6):
                g = rig.probe("(function(v) { v.letGo(); v.stick = false; v.positionViewAtIndex(%d, ListView.Beginning); v.forceLayout(); return %s; })(%s)" % (i, GIVEN, VIEW))
                most, folded, rows = max(most, g["most"]), max(folded, g["folded"]), rows + g["rows"]
            assert rows > 100, rows
            # (its name is all it has)
            assert folded < 20, "a call folded away is given %d characters to lay out" % folded
            assert most < 1200, "a call is given %d characters to lay out for two lines" % most
            if not focus:
                assert most > 100, most
        finally:
            shut(rig)


# twelve questions and replies, then one that forty calls were made for;
# the calls are in one stretch, whose heading is row 25
CALLS = """(function(c) {
    c.clear();
    for (let i = 0; i < 12; i++) {
        c.add('you', 'Question ' + i + ' and what it is about. '.repeat(8));
        c.add('claude', 'Part ' + i + ' runs until the queue is empty. '.repeat(14));
    }
    c.add('you', 'Do the long one');
    for (let k = 0; k < 40; k++)
        c.add('tool', 'grep -n part src/loop.py | sed -e s/a/b/', 'Bash', 'ok', 'q' + k, -1, 'Look at part ' + k);
    return c.log.count;
})(Assistant.code)"""
# how much of the view has rows on it, of 1
SHOWS = """(function(v) {
    let on = 0;
    for (const it of v.contentItem.children) {
        if (it.role === undefined || it.pooled !== false || !it.visible)
            continue;
        on += Math.max(0, Math.min(v.contentY + v.height, it.y + it.height) - Math.max(v.contentY, it.y));
    }
    return on / v.height;
})(%s)""" % VIEW


def check_what_fills_the_view_folded_away_leaves_words(rig):
    """A stretch of calls longer than the view, opened and gone to the end
    of, folds, or goes from the conversation: with the view at the end, let
    go of it, or under fingers not yet lifted, there are words on show
    after. (All the rows made were of no height then, and the view stood
    with the end mark at its top and nothing else, until a reply came.)"""
    opened(rig, True)
    mark = rig.mark()
    try:
        none = []
        for state, then in (("at the end", ""), ("let go of the end", "v.stick = false;"),
                            ("fingers not lifted", "v.coast.active = v; v.coast.samples = [{t: Date.now(), x: 0, y: -2}];")):
            for how, away in (("folded", "p.opened = ({});"), ("gone", "Assistant.code.log.remove(26, 38);")):
                assert rig.probe(CALLS) == 65
                rig.settle(0.4)
                rig.probe("(function(p, v) { p.opened = {[p.stretchKey(25)]: true}; v.held = null; v.stick = true; v.toEnd(); return 1; })(%s, %s)" % (PANE, VIEW))
                rig.settle(0.6)
                assert rig.probe("%s.indexAt(1, %s.contentY + 1)" % (VIEW, VIEW)) > 26, "the calls do not fill the view"
                rig.probe("(function(p, v) { %s %s return 1; })(%s, %s)" % (then, away, PANE, VIEW))
                rig.settle(0.7)
                on = rig.probe(SHOWS)
                if on < 0.35:
                    none.append("%s, %s: %.2f" % (state, how, on))
                    rig.shot("scroll-none-%d" % len(none))
                rig.probe("(function(v) { v.coast.samples = []; v.coast.active = null; return 1; })(%s)" % VIEW)
        assert not none, "of the view, rows are on: %s" % "; ".join(none)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        shut(rig)
