# tools/rig/checks/check_darkroom_tools.py
"""The darkroom's tools (modules/shutter/Preview.qml and its Retouch item in
the plugin), those with no file of their own: what Delete takes off."""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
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
