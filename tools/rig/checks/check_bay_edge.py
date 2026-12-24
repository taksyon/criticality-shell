# tools/rig/checks/check_bay_edge.py
"""A corner panel and the service bay on the same frame: the pointer run
along the side frame beside the control panel's plate into the bay's
stretch brings the rail out over the plate and leaves the plate out
(ContentWindow.bayBeside, Controls/Apparatus edgeHeld); off them both,
the panel goes as from its corner. The bar on top, so the control panel is
in the bottom right corner, beside the bay's stretch.

And the rail's own sounds: it sounds its stroke out and back, but not
back when a key picked is what put it away."""

RIG = {"group": "bay-edge", "config": {"bar": {"side": "top"}, "border": {"thickness": 8, "tools": "bay", "toolsDwell": 180}}}

BAY = ("(function walk(i) { if (!i) return null; if (i.edge !== undefined && i.bodyTop !== undefined && i.fingered !== undefined) return i;"
       " for (const k of (i.children || [])) { const f = walk(k); if (f) return f; } return null; })(root.frame('').contentItem)")
CONTROLS = "root.frame('').panels.controls"


def state(rig):
    """[control panel out, bay's rail out]"""
    return rig.probe("[%s.isOpen, %s.shown]" % (CONTROLS, BAY))


def check_bay_rail_leaves_the_control_panel(rig):
    w, h = rig.size
    rig.move(w - 30, h - 3)
    rig.wait_probe(CONTROLS + ".isOpen", True, 5)
    rig.settle(0.8)
    top, bottom = rig.probe("(function(c) { const y = c.y + c.hitbox.y; return [y, y + c.hitbox.height]; })(" + CONTROLS + ")")
    stretch = rig.probe("(function(b) { return [b.y + b.bodyTop, b.y + b.bodyTop + b.along]; })(" + BAY + ")")
    assert stretch[0] < bottom and stretch[1] > top, "the bay's stretch %r isn't beside the plate (%r..%r): the check proves nothing" % (stretch, top, bottom)
    # up the side frame, inside the plate's height, into the bay's stretch
    y = h - 20
    target = (max(top, stretch[0]) + min(bottom, stretch[1])) // 2
    while y > target:
        y = max(target, y - 40)
        rig.move(w - 4, y)
        rig.settle(0.1)
    rig.wait_probe(BAY + ".shown", True, 5)
    rig.settle(0.5)
    assert state(rig) == [True, True], "the rail out and the control panel kept: %r" % (state(rig),)
    rig.shot("rail-over-the-control-panel")
    # onto the rail: both stay
    rig.move(w - 50, target)
    rig.settle(0.6)
    assert state(rig) == [True, True], "on the rail: %r" % (state(rig),)
    # off both: the panel goes
    rig.move(w // 2, h // 2)
    rig.wait_probe(CONTROLS + ".isOpen", False, 5)


def check_edge_above_the_plate_lets_it_go(rig):
    """Up the side frame past the plate's top: the panel goes, as it did."""
    w, h = rig.size
    rig.move(w // 2, h // 2)
    rig.settle(0.8)
    rig.move(w - 30, h - 3)
    rig.wait_probe(CONTROLS + ".isOpen", True, 5)
    rig.settle(0.8)
    top = rig.probe("(function(c) { return c.y + c.hitbox.y; })(" + CONTROLS + ")")
    rig.move(w - 4, max(60, int(top) - 30))
    rig.wait_probe(CONTROLS + ".isOpen", False, 5)
    rig.move(w // 2, h // 2)


def _key_at(rig, tool):
    """Where on the screen the rail's key for `tool` is."""
    w, _ = rig.size
    y = rig.probe("(function(b) { return b.y + b.zoneY(b.tools.indexOf(%r)) + b.keyH / 2; })(%s)" % (tool, BAY))
    return (w - 50, round(y))


def check_key_picked_puts_the_rail_away_without_its_sound(rig):
    """The rail sounds as it comes out, and as it goes back when the
    pointer leaves it or it is closed; put away by a click on one of its
    keys it goes back without (the key and the tool's plate are heard)."""
    w, h = rig.size
    rig.move(w // 2, h // 2)
    rig.ipc("bay", "close")
    rig.wait_probe(BAY + ".shown", False, 5)
    tools = rig.probe(BAY + ".tools")
    assert "calc" in tools, "no CALC key on the rail (%r): the check proves nothing" % (tools,)
    try:
        # held out and closed: both strokes sound
        rig.ipc("bay", "open")
        rig.wait_probe(BAY + ".shown", True, 5)
        assert rig.probe(BAY + ".stroke") == "out"
        rig.ipc("bay", "close")
        rig.wait_probe(BAY + ".shown", False, 5)
        assert rig.probe(BAY + ".stroke") == "back", "closed, the rail went back without its sound"
        # hovered out, then the pointer away: it sounds going back
        x, y = _key_at(rig, "calc")
        rig.move(w - 4, y)
        rig.wait_probe(BAY + ".shown", True, 5)
        rig.settle(0.4)
        rig.move(x, y)
        rig.settle(0.4)
        assert rig.probe(BAY + ".shown") is True, "the rail left the pointer on its key"
        rig.move(w // 2, h // 2)
        rig.wait_probe(BAY + ".shown", False, 8)
        assert rig.probe(BAY + ".stroke") == "back", "left by the pointer, the rail went back without its sound"
        # a key clicked: the tool comes out, the rail goes back unheard
        rig.move(w - 4, y)
        rig.wait_probe(BAY + ".shown", True, 5)
        assert rig.probe(BAY + ".stroke") == "out"
        rig.settle(0.4)
        rig.click(x, y)
        rig.wait_probe(BAY + ".shown", False, 5)
        rig.wait_plate("calc")
        assert rig.probe(BAY + ".stroke") == "", "a key clicked, and the rail still sounded going back: %r" % rig.probe(BAY + ".stroke")
        assert rig.probe(BAY + ".quiet") is False
        # and the next time out and back it sounds as before
        rig.ipc("calc", "close")
        rig.wait_plate("calc", out=False)
        rig.move(w // 2, h // 2)
        rig.ipc("bay", "open")
        rig.wait_probe(BAY + ".shown", True, 5)
        rig.ipc("bay", "close")
        rig.wait_probe(BAY + ".shown", False, 5)
        assert rig.probe(BAY + ".stroke") == "back"
    finally:
        rig.ipc("calc", "close")
        rig.ipc("bay", "close")
        rig.move(w // 2, h // 2)
