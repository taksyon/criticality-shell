# tools/rig/checks/check_darkroom_tools.py
"""The darkroom's tools (modules/shutter/Preview.qml and its Retouch item in
the plugin), those with no file of their own: what Delete takes off, and
the signs on the line keys."""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from rig import on_rig  # noqa: E402

import check_darkroom as dark  # noqa: E402
import check_darkroom_textbox as box  # noqa: E402

RIG = {"group": "darkroom_tools"}

DESK, PREVIEW, TOP = dark.DESK, dark.PREVIEW, dark.TOP


def check_delete_takes_off_what_is_picked_up(rig):
    """Delete with a mark picked up takes it off, whichever mark it is and
    whatever was pressed last (a swatch, a weight, the mark menu closed),
    and Ctrl+Z puts it back, picked up as it was."""
    mark = rig.mark()
    path, desk = box._open(rig)
    try:
        red, _, _, _, _, blue = dark._palette(rig)[:6]
        drag = lambda key, tool, a, b: (box._take(rig, key, tool), rig.drag(desk.at(a), desk.at(b)))  # noqa: E731
        drag("r", "rect", (60, 60), (160, 140))
        drag("l", "line", (220, 60), (360, 60))
        drag("h", "highlight", (420, 60), (540, 140))
        box._take(rig, "n", "marker")
        rig.click(*desk.at((80, 220)))
        box._draw(rig, desk, "pump rods", ((160, 200), (330, 240)))
        box._take(rig, "t", "text")
        rig.click(*desk.at((400, 220)))
        rig.wait_probe(DESK + ".typing", True)
        rig.type("SCRAM")
        box._done(rig)
        box._take(rig, "v", "select")
        whole = lambda: rig.image((round(desk.x) + 14, round(desk.y) + 14, 570, 370))  # noqa: E731
        marks = lambda p: max(abs(p[i] - dark.GROUND[i]) for i in range(3)) > 8  # noqa: E731
        spots = ((60, 100), (300, 60), (480, 100), (80, 220), (200, 215), (410, 220))
        for i, at in enumerate(spots):
            before = ("swatch", "menu", "weight")[i] if i < 3 else "nothing"
            rig.click(*desk.at((300, 330)))
            rig.wait_probe(DESK + ".selected", False)
            rig.settle(0.3)
            rig.click(*desk.at(at), button="right" if before == "menu" else "left")
            rig.wait_probe(DESK + ".selected", True)
            if before == "menu":
                rig.wait_probe(dark.MENU_UP_JS, True)
                rig.key_until("Escape", lambda: rig.probe(dark.MENU_UP_JS) is False, what="the menu away")
            elif before != "nothing":
                desk.press("swatch0" if before == "swatch" else "weight1")
            rig.settle(0.3)
            full = whole().count_if(marks)
            what = "the mark at %r (%s first)" % (at, before)
            dark._step(rig, "Delete", lambda: rig.probe(DESK + ".selected") is False and whole().count_if(marks) < full - 60, "Delete to take off " + what)
            for _ in range(2 if i == 0 else 1):
                dark._step(rig, "ctrl+z", lambda: abs(whole().count_if(marks) - full) <= 4, "Ctrl+Z to put back " + what)
                assert rig.probe(DESK + ".selected") is True, "put back, it is not picked up: " + what
                if i == 0:
                    dark._step(rig, "ctrl+y", lambda: rig.probe(DESK + ".selected") is False and whole().count_if(marks) < full - 60, "Ctrl+Y to take it off again")
            if i == 0:
                dark._step(rig, "ctrl+z", lambda: abs(whole().count_if(marks) - full) <= 4, "Ctrl+Z to put it back at the end")
    finally:
        box._end(rig, mark, path)


SIGN_JS = """(function (m) {
    if (!m)
        return null;
    const k = m.parent, r = m.mapToItem(k, 0, 0, m.width, m.height), g = m.mapToItem(null, 0, 0, m.width, m.height);
    return {box: [r.x, r.y, r.x + r.width, r.y + r.height], cap: [k.width, k.height], at: [g.x, g.y, g.width, g.height]};
})(root.find(%s, 'objectName', '%s'))"""


@on_rig(config={"appearance": {"fontScale": 1.1}})
def check_the_dashed_and_dotted_keys_tell_apart(rig):
    """The dashed line's key has one level line of three dashes, the
    dotted line's one of more, smaller dots, as seen on the screen (runs
    of lit pixels along the sign's middle), each inside its cap."""
    mark = rig.mark()
    path, _ = box._open(rig)
    try:
        win = dark._window(rig)
        runs = {}
        for name in ("dashedMark", "dottedMark"):
            sign = rig.wait_for(lambda: rig.probe(SIGN_JS % (TOP, name)), 5, what="the sign %s" % name)
            b, cap = sign["box"], sign["cap"]
            assert b[0] >= 4 and b[1] >= 4 and b[2] <= cap[0] - 4 and b[3] <= cap[1] - 4, (name, sign)
            x, y, w, h = sign["at"]
            assert w > h * 5, "%s is not a level line: %r" % (name, sign)
            strip = rig.image((round(win["rect"][0] + x) - 2, round(win["rect"][1] + y), round(w) + 4, max(1, round(h))))
            lit = [max(max(strip.pixel(i, j)) for j in range(strip.height)) > 110 for i in range(strip.width)]
            runs[name] = [len(r) for r in "".join("#" if i else " " for i in lit).split()]
        rig.shot("line-keys")
        dash, dot = runs["dashedMark"], runs["dottedMark"]
        assert len(dash) == 3 and min(dash) >= 3, runs
        assert len(dot) >= 5 and max(dot) < min(dash), runs
    finally:
        box._end(rig, mark, path)
