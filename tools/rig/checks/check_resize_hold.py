# tools/rig/checks/check_resize_hold.py
"""A heavy window being resized (windows.holdTextOnResize): the editor's
text keeps its width while a series of resizes comes in and is laid out
again once, a moment after they stop; with the setting off it is laid out
at every step. Prints how many times the text was laid out either way."""

import os
import time

RIG = {"group": "resize-hold", "timeout": 120}

PANE = "Procedures.pane"
BUF = PANE + ".buffer"
EDIT = BUF + ".edit"
FILE = "resize-hold.txt"
STEPS = 12


def _window(rig):
    found = [w["rect"] for w in rig.windows() if w["title"] == "Procedures"]
    return found[0] if found else None


def _drag(rig, start):
    """A drag on the window's edge as sway sends it: a step of width at a
    time. What the text's layout cost (reflows) and its width meanwhile."""
    before = rig.probe(BUF + ".reflows")
    held = []
    for i in range(STEPS):
        w = start[0] - 24 * (i + 1)
        rig.swaymsg('[title="^Procedures$"] resize set %d %d' % (w, start[1]))
        time.sleep(0.04)
        held.append(rig.probe(EDIT + ".width"))
    rig.wait_probe("Procedures.seat?.holdText ?? false", False, 5)
    rig.settle(0.5)
    return rig.probe(BUF + ".reflows") - before, held


def check_text_held_while_resizing(rig):
    """Off, every step of a drag lays the editor's wrapped text out again;
    on, none does until the size rests, then it is laid out once at the
    width the view came to."""
    path = os.path.join(rig.home, FILE)
    with open(path, "w") as f:
        f.write(("a long line that wraps across the editor's view " * 6 + "\n") * 400)
    try:
        rig.write_config({"editor": {"wrap": True}, "windows": {"holdTextOnResize": False}})
        rig.wait_probe("Config.windows.holdTextOnResize", False)
        rig.ipc("editor", "open", path)
        rig.wait_probe(PANE + " !== null && Procedures.windowOpen", True, 8)
        rig.wait_probe("(%s?.path ?? '').endsWith('%s')" % (BUF, FILE), True, 8)
        rig.wait_for(lambda: _window(rig), 5, what="the editor's window")
        # (floating, as a window you drag the edge of is)
        start = (1500, 900)
        rig.swaymsg('[title="^Procedures$"] floating enable')
        rig.swaymsg('[title="^Procedures$"] resize set %d %d' % start)
        rig.wait_for(lambda: all(abs(a - b) <= 1 for a, b in zip(_window(rig)[2:3], start)), 5,
                     what="the window floating at %r (%r)" % (start, rig.windows()))
        rig.settle(1.0)

        off, _ = _drag(rig, start)
        rig.swaymsg('[title="^Procedures$"] resize set %d %d' % start)
        rig.wait_probe("Procedures.seat?.holdText ?? false", False, 5)
        rig.settle(1.0)

        rig.write_config({"editor": {"wrap": True}, "windows": {"holdTextOnResize": True}})
        rig.wait_probe("Config.windows.holdTextOnResize", True)
        width = rig.probe(EDIT + ".width")
        on, held = _drag(rig, start)
        assert all(abs(w - width) < 1 for w in held), "the text's width moved during the drag: %r (from %r)" % (held, width)
        # once it rests, the text is at the narrower view's width
        now = rig.probe(EDIT + ".width")
        assert now < width - 100, "after the drag the text is still %r wide (was %r)" % (now, width)
        assert on <= 2, "held, the text was laid out %d times in %d steps" % (on, STEPS)
        assert off >= STEPS // 2, "not held, the text was laid out only %d times in %d steps: the drag did not reach it" % (off, STEPS)
        return "reflows in %d resize steps: %d held, %d not held" % (STEPS, on, off)
    finally:
        rig.write_config({})
        rig.ipc("editor", "close")
