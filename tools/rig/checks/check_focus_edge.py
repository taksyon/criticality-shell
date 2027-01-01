# tools/rig/checks/check_focus_edge.py
"""The light round the part that has the keys (components/FocusEdge) is a
line and never the window's outermost pixel: where the part's edge is the
window's own (the editor's text, in a window of its own, reaches its right
edge) the line stands one pixel in, and the last column is what the part is
made of. Hyprland, animating a window out of fullscreen, draws the last
column again across the room the window has not yet shrunk out of: a line
there was a flash of cyan as wide as that room. At each size of the window,
by where the line is and by the pixels; a part inside the window keeps its
line on its own edge. With the text split in two panes beside each other and
the keys in the right one, nothing else lit is there either: no pixel of the
window's last column is the light's colour (the bar on the pane with the
keys ends short of it, and so do the tabs)."""

import os

from rig import colour_of

RIG = {"group": "focus-edge", "timeout": 120, "config": {"appearance": {"fontScale": 1.35}, "editor": {"restore": False}}}

PANE = "Procedures.pane"
BUF = PANE + ".buffer"
TEXT = "root.find(%s, 'objectName', 'editorTextEdge')" % BUF
SIDE = "root.find(%s, 'objectName', 'editorSideEdge')" % PANE
# where the part ends and where its line does, in the window, its width, and
# how far in the line stands on each side
WHERE = """(e => {
    const l = root.find(e, 'objectName', 'focusEdgeLine');
    const a = e.mapToItem(null, 0, 0), b = e.mapToItem(null, e.width, e.height), c = l.mapToItem(null, l.width, l.height);
    return { on: e.on, left: a.x, right: b.x, line: c.x, window: e.windowWidth, ins: [e.inLeft, e.inTop, e.inRight, e.inBottom] };
})(%s)"""


def _rect(rig):
    def look():
        rects = []
        for _ in range(2):
            rig.settle(0.15)
            rects.append(next((w["rect"] for w in rig.windows() if w["title"].startswith("Procedures")), None))
        return rects[0] if rects[0] and rects[0] == rects[1] and rects[0][3] > 100 else None
    return rig.wait_for(look, 10, what="the editor's window")


def _near(a, b, by=60):
    return all(abs(x - y) <= by for x, y in zip(a, b))


def _looks(rig, what):
    """The text's line is one pixel in from the window's right edge, in
    where it is and in what is drawn."""
    r = _rect(rig)
    got = rig.wait_for(lambda: (lambda g: g if g["on"] and 0 <= r[2] - g["window"] <= 8 and g["ins"][2] > 0 else None)(rig.probe(WHERE % TEXT)), 5,
                       what="the text's line in from the window's edge, %s (%r in %r)" % (what, rig.probe(WHERE % TEXT), r))
    assert got["right"] >= got["window"] - 0.5, "the text does not reach the window's edge %s, so this tells nothing: %r" % (what, got)
    assert got["line"] <= got["window"] - 1 + 0.01, "the line is on the window's last pixel %s: %r" % (what, got)
    assert got["ins"][0] == 0 and got["ins"][1] == 0 and got["ins"][3] == 0, "the line stands in on a side that is not the window's %s: %r" % (what, got)
    tone = colour_of(rig.probe("String(Colours.displayCoolant)"))
    y = r[1] + rig.probe("(b => b.mapToItem(null, 0, b.height / 2).y)(%s)" % BUF)
    rig.settle(0.4)
    # (sway's rect has its border round the window, the same on both sides)
    end = r[0] + (r[2] - got["window"]) / 2 + got["window"]
    strip = rig.image((int(end) - 4, int(y), 4, 1))
    last, line = strip.pixel(3, 0), strip.pixel(2, 0)
    assert not _near(last, tone), "the window's last pixel is the light's colour %s: %r (the light is %r)" % (what, last, tone)
    assert _near(line, tone), "no line one pixel in from the window's edge %s: %r (the light is %r)" % (what, line, tone)


def _last_column(rig):
    """Every pixel of the window's last column, and of the third from it."""
    r = _rect(rig)
    w, h = rig.probe("[%s.windowWidth, %s.windowHeight]" % (TEXT, TEXT))
    # (sway's rect has its border round the window)
    end, top = r[0] + (r[2] - w) / 2 + w, r[1] + (r[3] - h) / 2
    strip = rig.image((int(end) - 3, int(top) + 1, 3, int(h) - 2))
    return [strip.pixel(2, y) for y in range(strip.height)], [strip.pixel(0, y) for y in range(strip.height)]


def check_nothing_lit_is_the_windows_last_pixel_in_a_split(rig):
    mark = rig.mark()
    proj = os.path.join(rig.home, "edge-split")
    os.makedirs(proj, exist_ok=True)
    files = [os.path.join(proj, n) for n in ("a.txt", "b.txt")]
    for f in files:
        with open(f, "w") as out:
            out.write("a line\n" * 5)
    try:
        rig.ipc("editor", "open", proj)
        rig.wait_probe(PANE + " !== null && Procedures.windowOpen", True, 10)
        for f in files:
            rig.ipc("editor", "open", f)
            rig.wait_probe(BUF + "?.path ?? ''", f, 10)
        rig.swaymsg('[title="^Procedures"] floating enable, resize set 1300 800, move position 40 40')
        r = _rect(rig)
        x, y = rig.probe("(b => { const p = b.mapToItem(null, b.width * 0.75, b.height / 2); return [p.x, p.y]; })(%s)" % BUF)
        # (sway gives the window the keys at a click)
        rig.click(round(r[0] + x), round(r[1] + y))
        rig.settle(0.3)
        rig.click(round(r[0] + x), round(r[1] + y))
        rig.wait_probe(PANE + ".keysIn", "text", 5)
        rig.key_until("ctrl+backslash", lambda: rig.probe(PANE + ".splitShown"), 3, what="the split")
        rig.wait_probe("%s.splitDir === 'beside' && %s.x > %s.twin.x" % (PANE, BUF, PANE), True, 5)
        # the pointer into the left pane and back into the right one: that
        # one has the keys, and is lit
        right = rig.probe("%s.path" % BUF)
        for at in (0.25, 0.75):
            x, y = rig.probe("(g => { const p = g.mapToItem(null, g.width * %s, g.height / 2); return [p.x, p.y]; })(%s.parent)" % (at, BUF))
            rig.move(round(r[0] + x) - 5, round(r[1] + y))
            rig.move(round(r[0] + x), round(r[1] + y))
            rig.settle(0.3)
        rig.wait_probe("[%s.keysIn, %s.path, %s.x > %s.twin.x]" % (PANE, BUF, BUF, PANE), ["text", right, True], 5)
        rig.wait_probe("(e => !!e && e.on)(%s)" % TEXT, True, 5)
        got = rig.wait_for(lambda: (lambda g: g if g["on"] and g["ins"][2] > 0 else None)(rig.probe(WHERE % TEXT)), 5, what="the right pane lit, its line in from the window's edge")
        assert got["right"] >= got["window"] - 0.5, "the right pane does not reach the window's edge, so this tells nothing: %r" % got
        tabs = rig.probe("(s => s.mapToItem(null, s.width, 0).x)(root.find(%s, 'objectName', 'tabRow').parent.parent)" % PANE)
        assert tabs <= got["window"] - 1 + 0.01, "the tabs reach the window's last pixel: %r of %r" % (tabs, got["window"])
        rig.settle(0.5)
        tones = [colour_of(rig.probe("String(Colours.%s)" % n)) for n in ("coolant", "displayCoolant")]
        last, third = _last_column(rig)
        lit = [(y, p) for y, p in enumerate(last) if any(_near(p, t) for t in tones)]
        assert not lit, "%d pixels of the window's last column are the light's colour, the first at row %d: %r" % (len(lit), lit[0][0], lit[0][1])
        # (and the look is at the right place: the bar and the line are
        # there, two pixels in)
        bar = round(rig.probe("(b => b.mapToItem(null, 0, 1).y)(%s)" % BUF))
        assert any(_near(p, tones[0]) for p in third[max(0, bar - 3):bar + 3]), "no bar on the right pane two pixels in from the window's edge: %r" % third[max(0, bar - 3):bar + 3]
        rig.shot("focus-edge-split")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("editor", "close")
        rig.wait_probe("Procedures.windowOpen", False)


def check_the_line_is_never_the_windows_last_pixel(rig):
    mark = rig.mark()
    proj = os.path.join(rig.home, "edge")
    os.makedirs(proj, exist_ok=True)
    with open(os.path.join(proj, "a.txt"), "w") as f:
        f.write("a line\n" * 5)
    try:
        rig.ipc("editor", "open", proj)
        rig.wait_probe(PANE + " !== null && Procedures.windowOpen", True, 10)
        rig.ipc("editor", "open", os.path.join(proj, "a.txt"))
        rig.wait_probe(BUF + "?.doc.status ?? ''", "ready", 10)
        rig.swaymsg('[title="^Procedures"] floating enable, resize set 1300 800, move position 40 40')
        r = _rect(rig)
        x, y = rig.probe("(b => { const p = b.mapToItem(null, b.width / 2, b.height / 2); return [p.x, p.y]; })(%s)" % BUF)
        # (sway gives the window the keys at a click)
        rig.click(round(r[0] + x), round(r[1] + y))
        rig.settle(0.3)
        rig.click(round(r[0] + x), round(r[1] + y))
        rig.wait_probe(PANE + ".keysIn", "text", 5)
        _looks(rig, "as it opens")
        rig.shot("focus-edge-text")
        # smaller, as out of fullscreen into a tile, and larger again
        for w, h in ((900, 700), (1400, 820)):
            rig.swaymsg('[title="^Procedures"] resize set %d %d' % (w, h))
            rig.wait_for(lambda: abs(_rect(rig)[2] - w) <= 8, 10, what="the window %d wide" % w)
            _looks(rig, "at %dx%d" % (w, h))
        # a part inside the window: its line on its own edge
        r = _rect(rig)
        x, y = rig.probe("(t => { const p = t.mapToItem(null, t.width / 2, t.height * 0.8); return [p.x, p.y]; })(root.find(%s, 'objectName', 'editorTree'))" % PANE)
        rig.move(round(r[0] + x) - 5, round(r[1] + y))
        rig.move(round(r[0] + x), round(r[1] + y))
        rig.wait_probe(PANE + ".keysIn", "side", 5)
        side = rig.probe(WHERE % SIDE)
        assert side["on"] and side["ins"] == [0, 0, 0, 0] and side["line"] == side["right"], "the tree's line is not on its own edge: %r" % side
        assert side["left"] > 1 and side["right"] < side["window"] - 1, "the tree is at the window's edge: %r" % side
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("editor", "close")
        rig.wait_probe("Procedures.windowOpen", False)
