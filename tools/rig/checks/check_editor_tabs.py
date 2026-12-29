# tools/rig/checks/check_editor_tabs.py
"""The editor's tabs (modules/editor/TabStrip.qml): all one width whatever
their names, and with the pointer on the strip the × of the next tab comes
under it after each close, in the middle and at the end, with few tabs and
with more than fit; the widths go back as the pointer leaves. And the
window floating at its least size: the tab shown stays in sight, and the
text's scrollbar is on the window's right edge."""

import json
import os

RIG = {"group": "editor-tabs", "timeout": 180, "config": {"editor": {"restore": False}}}

PANE = "Procedures.pane"
NAMES = ["a.txt", "a_file_with_a_rather_long_name_indeed.txt", "b.md", "notes.txt", "x.py", "another_long_one_to_open.txt", "c.txt", "d.txt"]

# every tab in the window: [name, x, width, the ×'s middle x and y]
TABS = """(p => { const row = root.find(p, 'objectName', 'tabRow'); const out = [];
    for (let i = 0; i < p.buffers.length; i++) {
        const t = root.find(row, 'objectName', 'editorTab-' + i), s = t && root.find(t, 'objectName', 'editorTabShut');
        if (!s) return null;
        const at = t.mapToItem(null, 0, 0), mid = s.mapToItem(null, s.width / 2, s.height / 2);
        out.push([t.modelData.name, at.x, t.width, mid.x, mid.y]);
    }
    return out; })(%s)""" % PANE


def _rect(rig):
    def read():
        found = [w["rect"] for w in rig.windows() if w["title"] == "Procedures"]
        return found[0] if found else None
    return rig.wait_for(read, 10, what="the editor's window")


def _open(rig, names):
    proj = os.path.join(rig.home, "tabs")
    os.makedirs(proj, exist_ok=True)
    for n in names:
        with open(os.path.join(proj, n), "w") as f:
            f.write(n + "\n")
    rig.ipc("editor", "open", proj)
    rig.wait_probe(PANE + " !== null && Procedures.windowOpen", True, 10)
    for n in names:
        rig.ipc("editor", "open", os.path.join(proj, n))
    rig.wait_probe(PANE + ".buffers.length", len(names), 15)
    rig.settle(1)
    rect = _rect(rig)
    # (sway gives the window the clicks after the first)
    rig.click(rect[0] + rect[2] * 2 // 3, rect[1] + rect[3] // 2)
    rig.settle(0.3)
    return _rect(rig)


def _shut(rig):
    rig.move(5, 5)
    rig.probe("(p => { while (p && p.buffers.length > 0) p.closeBuffer(0, true); return true; })(%s)" % PANE)
    rig.ipc("editor", "close")
    rig.wait_probe("Procedures.windowOpen", False, 10)


def _tabs(rig, count):
    return rig.wait_for(lambda: (lambda t: t if t and len(t) == count else None)(rig.probe(TABS)), 5, what="%d tabs" % count)


def _one_width(tabs, what):
    widths = {round(t[2], 2) for t in tabs}
    assert len(widths) == 1, "%s: the tabs are %s wide" % (what, sorted(widths))
    return widths.pop()


def _close_here(rig, at, count):
    """Click where the pointer is, over and over: each click closes a tab
    and brings the next one's × there. Returns the names closed."""
    gone = []
    for n in range(count, 0, -1):
        tabs = _tabs(rig, n)
        rig.settle(0.25)
        under = [t[0] for t in _tabs(rig, n) if abs(t[3] - at[0]) < 1.5 and abs(t[4] - at[1]) < 1.5]
        assert len(under) == 1, "with %d tabs, no × under the pointer at %s: %s" % (n, at, tabs)
        gone.append(under[0])
        rig.click()
        rig.wait_probe(PANE + ".buffers.length", n - 1, 5)
    return gone


def check_tabs_close_in_place(rig):
    """Eight files, short names and long: one width. The second tab's ×
    clicked eight times without moving the pointer closes all of them:
    the ones after it first, then those before it."""
    mark = rig.mark()
    try:
        rect = _open(rig, NAMES)
        tabs = _tabs(rig, len(NAMES))
        wide = _one_width(tabs, "eight tabs")
        if os.environ.get("RIG_KEEP_SHOTS") == "1":
            rig.shot("editor-tabs")
        at = (tabs[1][3], tabs[1][4])
        rig.move(round(rect[0] + at[0]) - 2, round(rect[1] + at[1]))
        rig.move(round(rect[0] + at[0]), round(rect[1] + at[1]))
        # five of them, then a look: the widths have held
        gone = []
        for n in range(8, 3, -1):
            under = [t[0] for t in _tabs(rig, n) if abs(t[3] - at[0]) < 1.5]
            assert len(under) == 1, (n, at, _tabs(rig, n))
            gone.append(under[0])
            rig.click()
            rig.wait_probe(PANE + ".buffers.length", n - 1, 5)
            rig.settle(0.25)
        assert gone == NAMES[1:6], gone
        assert _one_width(_tabs(rig, 3), "held") == wide
        if os.environ.get("RIG_KEEP_SHOTS") == "1":
            rig.shot("editor-tabs-held")
        # and to the end of them, then the one before
        assert _close_here(rig, at, 3) == NAMES[6:] + NAMES[:1]
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_a_new_tab_is_shown_before_it_is_laid_out(rig):
    """A tab opened past the edge is scrolled to by where it will be: the
    row places it with the next frame, and on a busy machine it was asked
    for before that, taken to be at the row's start, and never shown."""
    names = ["file_%02d.txt" % i for i in range(24)]
    mark = rig.mark()
    try:
        _open(rig, names)
        more = os.path.join(rig.home, "tabs", "more.txt")
        with open(more, "w") as f:
            f.write("more\n")
        row = "root.find(%s, 'objectName', 'tabRow')" % PANE
        # (all in one turn of the shell's loop: no frame comes between)
        at, end = rig.probe("((p, r) => { const f = r.parent.parent, s = f.parent; p.open(%s, 0, 0); s.show(24); return [f.contentX + f.width, 25 * (s.each + s.gap) - s.gap]; })(%s, %s)" % (json.dumps(more), PANE, row))
        assert abs(at - end) < 1, "the row is scrolled to %s, and the new tab ends at %s" % (at, end)
        rig.settle(0.5)
        last = _tabs(rig, 25)[-1]
        assert last[1] + last[2] <= _rect(rig)[2] + 1, last
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_tabs_past_the_edge(rig):
    """More tabs than fit: still one width, a scroll to the end of them,
    and the last one's × clicked closes them from the end backwards under
    a still pointer. The pointer gone, the row is back at its left edge
    and the tabs take the width there is."""
    names = ["file_%02d.txt" % i for i in range(24)]
    mark = rig.mark()
    try:
        rect = _open(rig, names)
        tabs = _tabs(rig, 24)
        narrow = _one_width(tabs, "24 tabs")
        # (the last opened is shown: scrolled to the end)
        last = tabs[-1]
        assert last[1] + last[2] <= rect[2] + 1 and tabs[0][1] < tabs[-1][1] - rect[2] / 2, (tabs[0], last, rect)
        if os.environ.get("RIG_KEEP_SHOTS") == "1":
            rig.shot("editor-tabs-many")
        at = (last[3], last[4])
        rig.move(round(rect[0] + at[0]) - 2, round(rect[1] + at[1]))
        rig.move(round(rect[0] + at[0]), round(rect[1] + at[1]))
        for n in range(24, 4, -1):
            under = [t[0] for t in _tabs(rig, n) if abs(t[3] - at[0]) < 1.5]
            assert under == [names[n - 1]], "with %d tabs: %s under the pointer" % (n, under)
            rig.click()
            rig.wait_probe(PANE + ".buffers.length", n - 1, 5)
            rig.settle(0.15)
        assert _one_width(_tabs(rig, 4), "held") == narrow
        rig.move(rect[0] + rect[2] // 2, rect[1] + rect[3] // 2)
        rig.wait_for(lambda: _tabs(rig, 4)[0][2] > narrow + 1, 5, what="the tabs to take the room there is")
        rig.settle(0.4)
        after = _tabs(rig, 4)
        _one_width(after, "let go")
        left = rig.probe("root.find(%s, 'objectName', 'tabRow').parent.mapToItem(null, 0, 0).x" % PANE)
        assert rig.probe("root.find(%s, 'objectName', 'tabRow').x" % PANE) == 0 and abs(after[0][1] - left) < 0.5, (after, left)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_a_small_window(rig):
    """The editor's window goes down to its least size, at the user's
    larger text too: the tab of the file shown is in sight in the strip,
    the text has room beside the tree, and its scrollbar, long enough to
    see in a long file, is on the window's right edge."""
    rig.write_config({"appearance": {"fontScale": 1.35}})
    rig.wait_probe("Config.appearance.fontScale", 1.35, 15)
    try:
        long = os.path.join(rig.home, "tabs", "long.txt")
        _open(rig, NAMES[:5])
        with open(long, "w") as f:
            f.write("a line\n" * 4000)
        rig.ipc("editor", "open", long)
        rig.wait_probe(PANE + ".buffers.length", 6, 10)
        for width in (1300, 480):
            w, h = rig.probe("[Tokens.t(480), Tokens.t(380)]") if width == 480 else (width, 800)
            # (asked for less than its least, it stops there)
            rig.swaymsg('[title="Procedures"] floating enable, resize set %d %d, move position 80 60' % (round(w), round(h) + 40))
            rig.wait_for(lambda: abs(_rect(rig)[2] - w) < 4, 5, what="the window %d wide (%s)" % (w, _rect(rig)))
            rig.settle(0.8)
            got = rig.probe("""(p => {
                const row = root.find(p, 'objectName', 'tabRow'), tab = root.find(row, 'objectName', 'editorTab-5');
                const at = i => { const a = i.mapToItem(null, 0, 0); return [a.x, a.x + i.width]; };
                const bar = root.find(p.buffer, 'objectName', 'codeBar');
                return {tab: at(tab), strip: at(row.parent.parent), bar: at(bar), thumb: bar.contentItem.height, text: p.buffer.width, win: p.width};
            })(%s)""" % PANE)
            assert got["tab"][0] >= got["strip"][0] - 1 and got["tab"][1] <= got["strip"][1] + 1, "the tab shown is out of sight: %s" % got
            assert 0 <= got["win"] - got["bar"][1] <= 3, "the scrollbar is off the window's edge: %s" % got
            assert got["thumb"] > 20, "the scrollbar cannot be seen: %s" % got
            assert got["text"] > got["win"] / 2, "the text is squeezed: %s" % got
    finally:
        rig.write_config({"appearance": {"fontScale": 1}})
        rig.wait_probe("Config.appearance.fontScale", 1, 15)
        _shut(rig)
