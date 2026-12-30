# tools/rig/checks/check_units.py
"""The units window's keys go with the pointer: over the list they are the
list's, lit along its edge, and the arrows step from the unit picked; over
the search line they are that line's. A click on a unit gives the list the
keys too, and a fresh read of the units picks nothing by itself. Checked
with a real pointer, and by what the keys reach."""

import contextlib
import json
import subprocess

from rig import tool

RIG = {"group": "units", "timeout": 120}

TOP = "(Zoom.open['units']?.zoomStage ?? null)"
LIST = "root.find(%s, 'objectName', 'unitsList')" % TOP
SEARCH = "root.find(%s, 'objectName', 'unitsSearch')" % TOP
EDGE = "root.find(%s, 'objectName', 'unitsListEdge')" % TOP
UNITS = [{"name": "rig-%s.service" % n, "description": "The rig's %s" % n, "load": "loaded", "active": "active", "sub": "running", "user": True}
         for n in ("alpha", "bravo", "charlie")]
# (the keys, the light)
# (the edge is not found while it is out: root.find passes over what is not on show)
STATE = "[%s.activeFocus, %s.activeFocus, %s?.on ?? false]" % (LIST, SEARCH, EDGE)


@contextlib.contextmanager
def _keyboard(rig):
    """A keyboard that stays: wtype's goes as it ends, and the window has no
    keys then, nor any light (check_editor_focus.py)."""
    p = subprocess.Popen([tool("wtype"), "-s", "110000"], env=rig.env(), stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        yield
    finally:
        p.terminate()
        p.wait()


def _rect(rig):
    title = rig.probe("Zoom.open['units'].title")

    def look():
        rects = []
        for _ in range(2):
            rig.settle(0.15)
            rects.append(next((w["rect"] for w in rig.windows() if w["title"] == title), None))
        return rects[0] if rects[0] and rects[0] == rects[1] and rects[0][3] > 100 else None
    return rig.wait_for(look, 10, what="the units window")


def _to(rig, item, at=(0.5, 0.5)):
    """The pointer into an item, and a little on, as a hand moves it."""
    x, y = rig.probe("(i => { const p = i.mapToItem(null, i.width * %s, i.height * %s); return [p.x, p.y]; })(%s)" % (at[0], at[1], item))
    rect = _rect(rig)
    x, y = round(rect[0] + x), round(rect[1] + y)
    rig.move(x - 5, y)
    rig.move(x, y)
    return x, y


def _units(rig):
    rig.probe("(() => { Units.units = %s; return true; })()" % json.dumps(UNITS))


def check_the_keys_go_with_the_pointer(rig):
    mark = rig.mark()
    picked = lambda: rig.probe("Units.picked")
    try:
        rig.ipc("units", "open")
        rig.wait_probe(TOP + " !== null", True, 15)
        # (the first read of the rig's own units, which there are none of)
        rig.settle(1.5)
        _units(rig)
        rig.wait_probe(LIST + ".count", 3, 5)
        with _keyboard(rig):
            # over the list: its keys and its light, and nothing picked by that
            _to(rig, LIST, (0.5, 0.8))
            rig.wait_probe(STATE, [True, False, True], 5)
            assert picked() == "", picked()
            # the arrows step from the unit picked
            rig.key_until("Down", lambda: picked() == "rig-alpha.service", what="the first unit picked")
            rig.key_until("Down", lambda: picked() == "rig-bravo.service", what="the second unit picked")
            # the units read again under the pointer: the pick stays
            _units(rig)
            rig.settle(0.4)
            assert picked() == "rig-bravo.service", picked()
            rig.key_until("Down", lambda: picked() == "rig-charlie.service", what="the third unit, from the second")
            # over the search line: the keys are its, the list's light is out
            _to(rig, SEARCH)
            rig.wait_probe(STATE, [False, True, False], 5)
            rig.type("bravo")
            rig.wait_probe(LIST + ".count", 1, 5)
            assert picked() == "rig-charlie.service", picked()
            # a click on a unit picks it and gives the list the keys
            rig.move(5, 5)
            x, y = _to(rig, LIST + ".contentItem.children.find(c => c.modelData !== undefined)")
            rig.wait_probe(STATE, [True, False, True], 5)
            _to(rig, SEARCH)
            rig.wait_probe(STATE, [False, True, False], 5)
            rig.move(5, 5)
            rig.click(x, y)
            rig.wait_for(lambda: picked() == "rig-bravo.service", 5, what="the unit clicked picked")
            rig.wait_probe(STATE, [True, False, True], 5)
            # Up from the first unit is the search line again
            rig.key_until("Up", lambda: rig.probe(STATE) == [False, True, False], what="the keys back in the search line")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.move(5, 5)
        rig.ipc("units", "close")
        rig.probe("(() => { Units.picked = ''; Units.units = []; return true; })()")
