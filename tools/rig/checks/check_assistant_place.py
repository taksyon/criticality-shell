# tools/rig/checks/check_assistant_place.py
"""The assistant's conversation keeps its place between the plate and the
window (TalkView `held`, Assistant.readings): the words at the top of the
one are at the top of the other, though each lays them out at its own
width, and a trip there and back ends on the very line it began on. So it
does while rows and words come in under it, for a place near the end that
the taller window has not enough under, for each tab by itself, and when
the plate is put away and the window opened by its own key. Read at its
end, it is at the end there too, and follows the reply. A scroll lets go
of the place: nothing pulls the view back after it. With both open, each
has its own: a window made another width stays where it was read, wherever
the plate was scrolled to since."""

import json

from check_assistant_links import PANE

RIG = {"group": "assistant-place", "timeout": 240}

WINDOW = '(Assistant.panes.find(p => p.place === "window") ?? null)'
FILL = r"""(function(c, name) {
    c.clear();
    for (let i = 0; i < 24; i++) {
        c.add('you', name + ' question ' + i + ': how does the loop in part ' + i + ' end, and what does it hand back to the one who asked for it, if anything?');
        c.add('claude', '## ' + name + ' part ' + i + '\n\nThe loop runs until **the queue is empty**, then hands back what it gathered. '
            + Array.from({length: 40}, (_, k) => 'w' + i + 'x' + k + ' and some words').join(', ') + '.\n\n'
            + '```python\ndef drain(queue):\n    out = []\n    return out\n```\n\n- it never blocks\n- it keeps the order\n\nThat is all of part ' + i + '.');
        c.add('tool', 'grep -n drain part' + i + '.py', 'Bash', 'ok');
    }
    return c.log.count;
})(Assistant.%s, %r)"""
# The line at the top of a pane's view: its row, the words of it, where it
# starts and ends in them (characters of its paragraph, itself numbered by
# the words before it in the row) and how far down into it the top is.
# (At the top itself, as TalkView `spot` has it: read a pixel lower, a scroll
# that ended on a line's last pixel was taken for the line after.)
TOP = """(function(p) {
    if (!p || !p.shown) return null;
    const v = p.view, at = v.contentY, i = v.indexAt(1, at + 0.5), row = v.itemAtIndex(i);
    if (!row) return null;
    const edits = [];
    (function walk(k) {
        if (!k || !k.visible) return;
        if (k.positionAt && k.positionToRectangle) edits.push(k);
        for (const c of (k.children || [])) walk(c);
        if (k.contentItem && k.contentItem !== k) walk(k.contentItem);
    })(row);
    let n = 0;
    for (const e of edits) {
        const y = e.mapFromItem(v.contentItem, 0, at).y;
        if (y < e.height) {
            const down = Math.max(0, y), from = e.positionAt(0, down), to = e.positionAt(e.width, down);
            return {row: i, edit: n, from: from, to: to, into: Math.round(y - e.positionToRectangle(from).y), words: e.getText(from, to)};
        }
        n++;
    }
    // (under its words: how far from its foot)
    return {row: i, edit: -1, from: 0, to: 0, into: Math.round(row.y + row.height - at), words: ''};
})(%s)"""
VIEW = "(function(v) { return {y: v.contentY - v.originY, end: Math.max(0, v.contentHeight - v.height), stick: v.stick, held: v.held !== null, width: v.columnWidth}; })(%s.view)"


def _top(rig, pane):
    return rig.probe(TOP % pane)


def _still(rig, pane):
    """The line at the top once it no longer changes."""
    last = [None, 0]

    def same():
        now = _top(rig, pane)
        last[1] = last[1] + 1 if now is not None and now == last[0] else 0
        last[0] = now
        return now if last[1] >= 4 else None
    return rig.wait_for(same, 10, what="the conversation still")


def _plate(rig, tab):
    rig.ipc("assistant", tab)
    rig.wait_plate("assistant", True)
    rig.wait_probe(PANE + "?.tab ?? ''", tab, 10)
    rig.wait_for(lambda: rig.probe(VIEW % PANE)["end"] > 2000 or None, 10, what="the conversation laid out")
    rig.settle(0.5)


def _scroll(rig, pane, notches, off=(0, 0)):
    """So many notches of the wheel, about 50 px each. (A place less than a
    window's height from the end can't be at the top of the window: from
    the end, forty on the plate are clear of that.)"""
    x, y = rig.probe("(function(v) { const a = v.mapToItem(null, v.width / 2, v.height / 2); return [a.x, a.y]; })(%s.view)" % pane)
    rig.move(round(off[0] + x), round(off[1] + y))
    for _ in range(abs(notches)):
        rig.wheel(1 if notches > 0 else -1)
        rig.settle(0.05)
    rig.settle(0.6)
    return _still(rig, pane)


def _corner(rig):
    return [w for w in rig.windows() if w["title"] == "Assistant"][0]["rect"][:2]


def _to_window(rig):
    rig.probe(PANE + ".popRequested()")
    rig.wait_for(lambda: rig.probe(WINDOW + "?.shown ?? false") or None, 15, what="the window's pane")
    rig.wait_probe("Assistant.plateOut", None, 5)
    rig.wait_for(lambda: rig.probe(PANE) is None or None, 10, what="the plate away")
    return _still(rig, WINDOW)


def _to_plate(rig):
    rig.probe(WINDOW + ".popRequested()")
    rig.wait_probe("Assistant.windowOpen", False, 10)
    rig.wait_for(lambda: rig.probe(PANE + "?.shown ?? false") or None, 10, what="the plate's pane")
    return _still(rig, PANE)


def _same_words(a, b):
    """b, a line of another width, has the start of a in it."""
    assert (a["row"], a["edit"]) == (b["row"], b["edit"]), "row %s of the conversation at the top, then %s" % (a, b)
    assert b["from"] <= a["from"] <= max(b["to"], b["from"]), "%s at the top, then %s" % (a, b)
    assert abs(a["into"] - b["into"]) <= 2, "%s, then %s" % (a, b)


def _tidy(rig):
    rig.ipc("assistant-window", "close")
    rig.wait_probe("Assistant.windowOpen", False)
    rig.ipc("assistant", "close")
    rig.wait_probe("Assistant.panes.length", 0, 10)
    rig.probe("Assistant.chat.clear()")
    rig.probe("Assistant.code.clear()")


def check_the_same_words_there_and_back(rig):
    mark = rig.mark()
    rig.probe(FILL % ("code", "code"))
    try:
        _plate(rig, "code")
        for notches in (-45, -9, -5):
            was = _scroll(rig, PANE, notches)
            assert rig.probe(VIEW % PANE)["stick"] is False, rig.probe(VIEW % PANE)
            if notches == -45:
                rig.shot("place-plate")
            wide = rig.probe(VIEW % PANE)["width"]
            there = _to_window(rig)
            if notches == -45:
                rig.shot("place-window")
            assert abs(rig.probe(VIEW % WINDOW)["width"] - wide) > 40, "the window's column is as wide as the plate's: nothing to tell"
            _same_words(was, there)
            back = _to_plate(rig)
            assert back == was, "%s, and back %s" % (was, back)
            # and once more, with no scroll between: it does not creep
            _to_window(rig)
            back = _to_plate(rig)
            assert back == was, "%s, and after two trips %s" % (was, back)
        # scrolled in the window, that is the place the plate has
        _to_window(rig)
        was = _scroll(rig, WINDOW, 6, _corner(rig))
        _same_words(_to_plate(rig), was)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _tidy(rig)


def check_the_place_stays_as_a_reply_is_written(rig):
    mark = rig.mark()
    grow = "(function(c) { c.add('claude', 'More'); for (let i = 0; i < 3; i++) c.add('tool', 'ls ' + i, 'Bash', 'ok'); const n = c.add('claude', 'And'); c.log.setProperty(c.log.count - 1, 'body', Array(200).fill('so on').join(' ')); return n; })(Assistant.code)"
    rig.probe(FILL % ("code", "code"))
    try:
        _plate(rig, "code")
        was = _scroll(rig, PANE, -45)
        rig.probe("Qt.callLater(() => { %s; })" % grow)
        rig.probe(PANE + ".popRequested()")
        for _ in range(6):
            rig.probe(grow)
            rig.settle(0.1)
        rig.wait_for(lambda: rig.probe(WINDOW + "?.shown ?? false") or None, 15, what="the window's pane")
        there = _still(rig, WINDOW)
        _same_words(was, there)
        for _ in range(4):
            rig.probe(grow)
            rig.settle(0.1)
        assert _still(rig, WINDOW) == there, "the reply under it moved the place"
        assert _to_plate(rig) == was
        # at the end: at the end there, and with the reply
        rig.probe("(function(v) { v.stick = true; v.toEnd(); })(%s.view)" % PANE)
        rig.settle(0.3)
        _to_window(rig)
        for pane in (WINDOW, PANE):
            for _ in range(3):
                rig.probe(grow)
                rig.settle(0.2)
            v = rig.wait_for(lambda: (lambda v: v if v["stick"] and abs(v["y"] - v["end"]) < 2 else None)(rig.probe(VIEW % pane)), 5,
                             what="%s at the end: %s" % (pane, rig.probe(VIEW % pane)))
            assert v["held"] is False, v
            if pane is WINDOW:
                _to_plate(rig)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _tidy(rig)


def check_a_place_near_the_end(rig):
    """The taller window shows the end with the place above it: no key back
    down to an end that is there; the plate has the place again."""
    mark = rig.mark()
    rig.probe(FILL % ("code", "code"))
    try:
        _plate(rig, "code")
        # (less than a notch of the wheel)
        rig.probe("(function(v) { v.stick = false; v.contentY -= 60; })(%s.view)" % PANE)
        was = _still(rig, PANE)
        _to_window(rig)
        v = rig.probe(VIEW % WINDOW)
        assert abs(v["y"] - v["end"]) < 2 and v["held"], v
        assert rig.probe("root.find(%s, 'objectName', 'endKey')?.visible ?? false" % WINDOW) is False, "END over the end"
        assert _to_plate(rig) == was
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _tidy(rig)


def check_each_tab_has_its_place(rig):
    """And by the window's own key, with the plate put away before."""
    mark = rig.mark()
    rig.probe(FILL % ("code", "code"))
    rig.probe(FILL % ("chat", "chat"))
    try:
        _plate(rig, "chat")
        chat = _scroll(rig, PANE, -45)
        rig.ipc("assistant", "code")
        _plate(rig, "code")
        code = _scroll(rig, PANE, -52)
        _same_words(code, _to_window(rig))
        assert _to_plate(rig) == code
        rig.ipc("assistant", "close")
        rig.wait_probe("Assistant.panes.length", 0, 10)
        rig.ipc("assistant-window", "chat")
        rig.wait_probe(WINDOW + "?.tab ?? ''", "chat", 15)
        _same_words(chat, _still(rig, WINDOW))
        rig.ipc("assistant-window", "close")
        rig.wait_probe("Assistant.panes.length", 0, 10)
        rig.ipc("assistant", "code")
        rig.wait_probe(PANE + "?.tab ?? ''", "code", 15)
        assert _still(rig, PANE) == code
        # a conversation begun afresh is at its end
        rig.ipc("assistant", "close")
        rig.wait_probe("Assistant.panes.length", 0, 10)
        rig.probe(FILL % ("code", "other"))
        rig.probe("Assistant.code.log.setProperty(%d, 'at', 5)" % code["row"])
        rig.ipc("assistant", "code")
        rig.wait_for(lambda: (lambda v: v if v["stick"] and v["end"] > 2000 and abs(v["y"] - v["end"]) < 2 else None)(rig.probe(VIEW % PANE)), 10,
                     what="the new conversation at its end")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _tidy(rig)


def check_a_scroll_lets_go_of_the_place(rig):
    mark = rig.mark()
    rig.probe(FILL % ("code", "code"))
    try:
        _plate(rig, "code")
        _scroll(rig, PANE, -45)
        _to_window(rig)
        assert rig.probe(VIEW % WINDOW)["held"] is True, rig.probe(VIEW % WINDOW)
        was = _scroll(rig, WINDOW, -4, _corner(rig))
        assert rig.probe(VIEW % WINDOW)["held"] is False, rig.probe(VIEW % WINDOW)
        rig.probe("Assistant.code.add('claude', 'More of it')")
        rig.settle(0.5)
        assert _still(rig, WINDOW) == was, "pulled back from %s" % json.dumps(was)
        # PageUp in the box is a scroll too
        _to_plate(rig)
        x, y = rig.probe("(function(e) { const a = e.mapToItem(null, e.width / 2, 8); return [a.x, a.y]; })(%s.entry)" % PANE)
        rig.click(round(x), round(y))
        before = _still(rig, PANE)
        rig.key_until("Page_Up", lambda: _top(rig, PANE) != before or None, what="a page up")
        was = _still(rig, PANE)
        rig.probe("Assistant.code.add('claude', 'And more')")
        rig.settle(0.5)
        assert _still(rig, PANE) == was
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _tidy(rig)


def check_each_pane_keeps_its_own_place(rig):
    """The plate and the window both open on a tab, the plate scrolled last:
    the window made narrower and wider again stays where it was read."""
    mark = rig.mark()
    rig.probe(FILL % ("code", "code"))
    try:
        rig.ipc("assistant-window", "code")
        rig.wait_for(lambda: rig.probe(WINDOW + "?.shown ?? false") or None, 15, what="the window's pane")
        rig.swaymsg('[title="^Assistant$"] floating enable, resize set 900 900, move position 20 60')
        _plate(rig, "code")
        rig.wait_for(lambda: abs(rig.probe(WINDOW + ".width") - 900) < 60 or None, 5, what="the window 900 px wide")
        was = _scroll(rig, WINDOW, -30, _corner(rig))
        plate = _scroll(rig, PANE, -80)
        assert plate["row"] < was["row"] - 1, "the plate is where the window is: nothing to tell: %s, %s" % (was, plate)
        for w in (700, 560, 900):
            rig.swaymsg('[title="^Assistant$"] resize set %d 900' % w)
            rig.wait_for(lambda: abs(rig.probe(WINDOW + ".width") - w) < 60 or None, 5, what="the window %d px wide" % w)
            rig.settle(0.6)
            _same_words(was, _still(rig, WINDOW))
        assert _still(rig, PANE) == plate
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _tidy(rig)
