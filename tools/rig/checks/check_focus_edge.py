# tools/rig/checks/check_focus_edge.py
"""The light round the part that has the keys (components/FocusEdge) is a
line and never the window's outermost pixel: where the part's edge is the
window's own (the editor's text, in a window of its own, reaches its right
edge) the line stands one pixel in, and the last column is what the part is
made of. Hyprland, animating a window out of fullscreen, draws the last
column again across the room the window has not yet shrunk out of: a line
there was a flash of cyan as wide as that room. At each size of the window,
by where the line is and by the pixels; a part inside the window keeps its
line on its own edge."""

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
