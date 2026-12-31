# tools/rig/checks/check_bay_order.py
"""Which tools stand in the frame and in what order (border.toolsOrder,
border.toolsHidden, services/FrameTools.qml): the service bay's rail
follows the list, a name the shell does not know passed over and a tool
not named standing last; EDIT RAIL, out beside the rail on a right click,
takes a tool off it, puts it back, moves it and goes back to the shell's
own, each written to shell.json, and is read and clicked along a bar on
the right too; and with slots, a tool left out has none and the
calculator's, timer's and checklist's stand in the list's order."""

from rig import REPO  # noqa: F401  (the runner's path)

RIG = {"group": "bay-order", "config": {"border": {"thickness": 8, "tools": "bay", "toolsDwell": 180}}}

BAY = ("(function walk(i) { if (!i) return null; if (i.edge !== undefined && i.bodyTop !== undefined && i.fingered !== undefined) return i;"
       " for (const k of (i.children || [])) { const f = walk(k); if (f) return f; } return null; })(root.frame('').contentItem)")
ALL = ["log", "assistant", "levels", "calc", "timer", "checklist"]


def _list(rig, order, hidden):
    rig.write_config({"border": {"toolsOrder": order, "toolsHidden": hidden}})
    rig.wait_probe("[Array.from(Config.border.toolsOrder), Array.from(Config.border.toolsHidden)]", [order, hidden], 5)


def _saved(rig):
    b = rig.read_config()["border"]
    return b["toolsOrder"], b["toolsHidden"]


def _seen(rig, name):
    rig.wait_for(lambda: rig.spot("objectName", name), 5, what=name)
    return rig.at_rest(lambda: rig.spot("objectName", name))


def check_the_rail_follows_the_list(rig):
    """The rail's keys are the tools of border.toolsOrder, in its order: a
    name the shell does not know is passed over, one named twice counts
    once, a tool not named stands after those that are, and one in
    border.toolsHidden has no key."""
    try:
        assert rig.probe(BAY + ".tools") == ALL
        _list(rig, ["timer", "sextant", "log", "timer"], [])
        rig.wait_probe(BAY + ".tools", ["timer", "log", "assistant", "levels", "calc", "checklist"], 5)
        _list(rig, ["timer", "log"], ["calc", "sextant"])
        rig.wait_probe(BAY + ".tools", ["timer", "log", "assistant", "levels", "checklist"], 5)
        # the plate of a tool comes out level with its key, wherever that is
        centre = rig.probe("(b => [b.centreOf('timer'), b.zoneY(0) + b.keyH / 2])(%s)" % BAY)
        assert centre[0] == centre[1], centre
    finally:
        _list(rig, ALL, [])


def check_edit_rail(rig):
    """A right click on a key of the rail puts EDIT RAIL out beside it and
    holds the rail; a click on a tool's row takes it off the rail and a
    second puts it back where it was; an arrow moves it a place; DEFAULTS
    is the shell's own list; each is in shell.json. A second right click
    puts the page back and leaves the rail. Along a bar on the right the
    page is on the other side of the screen and its rows still take their
    clicks. At a large text size no row is cut short."""
    rig.ipc("bay", "close")
    try:
        rig.ipc("bay", "open")
        rig.wait_probe(BAY + ".reveal", 1, 5)
        assert rig.probe(BAY + ".editing") is False and rig.spot("objectName", "bayEdit-tool-calc") is None
        key = _seen(rig, "bayLegend")
        rig.click(key[0], key[1], button="right")
        rig.wait_probe(BAY + ".editReveal", 1, 5)
        assert rig.probe("[%s.shown, %s.held]" % (BAY, BAY)) == [True, True], "the right click put the rail away, or opened the tool"
        assert rig.probe("ShiftLog.windowOpen") is False, "the right click picked the key"
        rig.shot("bay-edit")

        # off the rail and back on, in its place
        rig.click(*_seen(rig, "bayEdit-tool-calc"))
        rig.wait_probe(BAY + ".tools", [t for t in ALL if t != "calc"], 5)
        rig.wait_for(lambda: _saved(rig) == (ALL, ["calc"]), 5, what="the tool left out in shell.json")
        assert rig.probe(BAY + ".editRows")[-1] == "calc", "a tool left out is not listed last"
        rig.click(*_seen(rig, "bayEdit-tool-calc"))
        rig.wait_probe(BAY + ".tools", ALL, 5)
        rig.wait_for(lambda: _saved(rig) == (ALL, []), 5, what="the tool back in shell.json")

        # a place down, then the shell's own
        moved = ["assistant", "log", "levels", "calc", "timer", "checklist"]
        rig.click(*_seen(rig, "bayEdit-down-log"))
        rig.wait_probe(BAY + ".tools", moved, 5)
        rig.wait_for(lambda: _saved(rig) == (moved, []), 5, what="the order in shell.json")
        assert rig.probe("root.find(null, 'objectName', 'bayEdit-defaults').enabled") is True
        rig.click(*_seen(rig, "bayEdit-defaults"))
        rig.wait_probe(BAY + ".tools", ALL, 5)
        rig.wait_for(lambda: _saved(rig) == (ALL, []), 5, what="the shell's own list in shell.json")
        assert rig.probe("root.find(null, 'objectName', 'bayEdit-defaults').enabled") is False
        assert rig.probe("[%s.shown, %s.editing]" % (BAY, BAY)) == [True, True], "the page went as it was used"

        # a second right click: the page back in, the rail still out
        key = _seen(rig, "bayLegend")
        rig.click(key[0], key[1], button="right")
        rig.wait_probe(BAY + ".editReveal", 0, 5)
        assert rig.probe(BAY + ".shown") is True
        assert rig.probe(BAY + ".editbox.width") == 0, "the page still takes clicks"
        rig.ipc("bay", "close")
        rig.wait_probe(BAY + ".shown", False, 5)

        # along a bar on the right, at a large text size: over IPC, read
        # whole, and clicked where it is drawn
        rig.write_config({"bar": {"side": "right"}, "appearance": {"fontScale": 1.35}})
        rig.wait_probe("[Config.bar.side, Config.appearance.fontScale]", ["right", 1.35], 5)
        rig.settle(1)
        rig.ipc("bay", "edit")
        rig.wait_probe(BAY + ".editReveal", 1, 5)
        rig.settle(0.4)
        rig.shot("bay-edit-right-large")
        row = _seen(rig, "bayEdit-tool-timer")
        assert row[0] < rig.size[0] // 2, "along a bar on the right the page is at %s" % (row,)
        cut = rig.probe("""(function(p) { const o = []; (function w(i) { if (!i || !i.visible) return;
            if (i.truncated === true) o.push(i.text);
            for (const k of (i.children || [])) w(k); })(p); return o; })(root.find(null, 'objectName', 'bayEdit-page'))""")
        assert cut == [], "cut short on the page: %s" % cut
        rig.click(*row)
        rig.wait_probe(BAY + ".tools", [t for t in ALL if t != "timer"], 5)
        rig.ipc("bay", "edit")
        rig.wait_probe(BAY + ".editReveal", 0, 5)
        assert rig.probe(BAY + ".shown") is True
    finally:
        rig.ipc("bay", "close")
        rig.write_config({"bar": {"side": "left"}, "appearance": {"fontScale": 1}})
        rig.wait_probe("[Config.bar.side, Config.appearance.fontScale]", ["left", 1], 5)
        _list(rig, ALL, [])
        rig.move(rig.size[0] // 2, rig.size[1] // 2)
        rig.settle(0.6)


def check_slots_follow_the_list(rig):
    """With a slot for each tool (border.tools "slots", and "dark"), one
    left out of the list has no slot and the others keep theirs; the
    calculator's, timer's and checklist's slots stand under the gauges in
    the list's order, closing up over one left out."""
    slot = lambda key: "root.panel('%s', '').handle" % key
    ys = lambda: rig.probe("[%s.y, %s.y, %s.y]" % (slot("calc"), slot("chrono"), slot("checklist")))
    on = lambda: rig.probe("[%s]" % ", ".join(slot(k) + ".on" for k in ("log", "assistant", "calc", "chrono", "checklist")))
    try:
        for mode in ("slots", "dark"):
            rig.write_config({"border": {"tools": mode}})
            rig.wait_probe("FrameTools.mode", mode, 5)
            _list(rig, ALL, [])
            rig.settle(0.3)
            assert on() == [True] * 5, (mode, on())
            first = ys()
            assert first[0] < first[1] < first[2], (mode, first)
            # the timer's before the calculator's
            _list(rig, ["log", "assistant", "levels", "timer", "calc", "checklist"], [])
            rig.wait_for(lambda: ys()[1] < ys()[0] < ys()[2], 5, what="the timer's slot over the calculator's (%s)" % mode)
            assert ys()[1] == first[0], "the first slot of the run moved: %s, was %s" % (ys(), first)
            # the calculator left out: no slot, and the run closes up
            _list(rig, ALL, ["calc", "assistant"])
            rig.wait_for(lambda: on() == [True, False, False, True, True], 5, what="no slot for a tool left out (%s)" % mode)
            rig.wait_for(lambda: ys()[1] == first[0] and ys()[2] == first[1], 5, what="the run closed up (%s)" % mode)
            if mode == "slots":
                rig.shot("slots-two-left-out")
        # it still opens by its own call
        rig.ipc("calc", "open")
        rig.wait_plate("calc", True)
        rig.ipc("calc", "close")
        rig.wait_plate("calc", False)
    finally:
        _list(rig, ALL, [])
        rig.write_config({"border": {"tools": "bay"}})
        rig.wait_probe("FrameTools.mode", "bay", 5)
