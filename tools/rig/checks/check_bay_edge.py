# tools/rig/checks/check_bay_edge.py
"""A corner panel and the service bay on the same frame: the pointer run
along the side frame beside the control panel's plate into the bay's
stretch brings the rail out over the plate and leaves the plate out
(ContentWindow.bayBeside, Controls/Apparatus edgeHeld); off them both,
the panel goes as from its corner. The bar on top, so the control panel is
in the bottom right corner, beside the bay's stretch.

And the rail's own sounds: it sounds its stroke out and back, but not
back when a key picked is what put it away. And its legends, which are
read whole at any text size."""

import os

from rig import Skip

RIG = {"group": "bay-edge", "config": {"bar": {"side": "top"}, "border": {"thickness": 8, "tools": "bay", "toolsDwell": 180},
                                       # (at its full size the plate reaches up past the bay's stretch)
                                       "controls": {"scale": 1}}}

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


# lines of `libinput record`, as the touchpad's reader hands them on
TOUCH, TWO, PRESS = 330, 333, 272


def _pad(rig, code, value):
    rig.probe("(Touchpad.read('  - [  3, 141592,   1, %d,       %d] # EV_KEY'), true)" % (code, value))


def _key(rig, tool):
    """The middle of a key on the rail, on the screen."""
    return rig.probe("(b => { const p = b.mapToItem(null, b.frameEdge - b.out / 2, b.centreOf('%s')); return [p.x, p.y]; })(%s)" % (tool, BAY))


def _to_the_rail(rig):
    """The pointer run to the frame at the bay, until the rail is right out."""
    w, h = rig.size
    rig.move(w // 2, h // 2)
    rig.wait_probe(BAY + ".reveal", 0, 5)
    y = _key(rig, "assistant")[1]
    rig.move(w - 40, y)
    rig.move(w - 3, y)
    rig.wait_probe(BAY + ".reveal", 1, 5)
    rig.settle(0.2)


def check_a_finger_lifted_from_a_key_opens_it(rig):
    """On a touchpad, one stroke: the pointer to the frame, the rail out,
    on to a key, and the finger lifted there opens it. Lifted before it
    has moved on the rail, off it, after two fingers or a press of the pad
    it opens nothing; nor with border.toolsRelease off. The touchpad is
    read while the rail is out and at no other time."""
    calc = "root.frame('').plateItems.calc.isOpen"
    w, h = rig.size
    rig.move(w // 2, h // 2)
    rig.wait_probe(BAY + ".shown", False, 5)
    assert rig.probe("Config.border.toolsRelease") is False, "it is on by itself"
    rig.write_config({"border": {"toolsRelease": True}})
    rig.wait_probe("Config.border.toolsRelease", True, 5)
    assert rig.probe("Touchpad.active") is False, "the touchpad is read with the rail in"

    def nothing(why):
        rig.settle(0.3)
        assert rig.probe("[%s.shown, %s]" % (BAY, calc)) == [True, False], why

    _pad(rig, TOUCH, 1)
    _to_the_rail(rig)
    assert rig.probe("Touchpad.active") is True, "the touchpad is not read with the rail out"
    _pad(rig, TOUCH, 0)
    nothing("lifted as the rail came out")
    at = _key(rig, "calc")
    # a tap's own touch, without a move
    rig.move(*at)
    _pad(rig, TOUCH, 1)
    _pad(rig, TOUCH, 0)
    nothing("a touch that moved nothing")
    # two fingers, then a press of the pad
    for other in (TWO, PRESS):
        rig.move(at[0], at[1] - 60)
        _pad(rig, TOUCH, 1)
        _pad(rig, other, 1)
        rig.move(*at)
        _pad(rig, other, 0)
        _pad(rig, TOUCH, 0)
        nothing("a lift after code %d" % other)
    # turned off
    rig.write_config({"border": {"toolsRelease": False}})
    rig.wait_probe("Touchpad.active", False, 5)
    rig.write_config({"border": {"toolsRelease": True}})
    rig.wait_probe("Touchpad.active", True, 5)
    # the stroke: from the frame on to CALC, and lifted
    _to_the_rail(rig)
    _pad(rig, TOUCH, 1)
    rig.move(at[0] + 20, at[1] - 20)
    rig.move(*at)
    _pad(rig, TOUCH, 0)
    rig.wait_probe("[%s.shown, %s]" % (BAY, calc), [False, True], 5)
    rig.wait_probe("Touchpad.active", False, 5)
    rig.ipc("panels", "dismiss")
    rig.move(w // 2, h // 2)
    rig.wait_probe(calc, False, 5)
    rig.write_config({"border": {"toolsRelease": False}})


def check_the_whole_rail_is_keys(rig):
    """Between two keys, and between a key and the edge of the screen, the
    pointer is on a key: one is lit, whatever the height."""
    lit = "(b => { const all = []; (function walk(i) { if (i.tool !== undefined && i.level !== undefined) all.push(i); for (const k of (i.children || [])) walk(k); })(b); return all.filter(k => k.hovered).map(k => k.tool); })(%s)" % BAY
    _to_the_rail(rig)
    w = rig.size[0]
    top, bottom, out, tools = rig.probe("(b => [b.y + b.bodyTop, b.y + b.bodyTop + b.along, b.out, b.tools])(%s)" % BAY)
    for x in (w - 3, w - 11, w - out // 2):
        column = []
        y = top + 2
        while y < bottom - 1:
            rig.move(x, y)
            rig.settle(0.03)
            on = rig.probe(lit)
            assert len(on) == 1, "at %d, %d the pointer is on %r" % (x, y, on)
            if on[0] not in column:
                column.append(on[0])
            y += 7
        assert column == tools, (x, column)
    rig.move(w // 2, rig.size[1] // 2)
    rig.wait_probe(BAY + ".shown", False, 5)


def check_the_touchpad_is_asked_as_the_user(rig):
    """What listens is libinput record, on each touchpad there is (here the
    rig's stand-in for it: the real pad is never read), and a finger put
    down in what it prints is known."""
    tape = os.path.join(rig.dir, "libinput-record")
    with open(tape, "w") as f:
        f.write("events:\n  # Current time is 20:53:36\n  - evdev:\n"
                "    - [  3, 141592,   3,  57,    1420] # EV_ABS / ABS_MT_TRACKING_ID  1420\n"
                "    - [  3, 141592,   1, 330,       1] # EV_KEY / BTN_TOUCH  1\n"
                "    - [  3, 141592,   0,   0,       0] # ------------ SYN_REPORT (0) ---------- +0ms\n")
    rig.write_config({"border": {"toolsRelease": True}})
    rig.wait_probe("Config.border.toolsRelease", True, 5)
    try:
        _to_the_rail(rig)
        rig.settle(0.8)
        pads, down = rig.probe("[Touchpad.devices, Touchpad.down]")
        asked = [c["args"] for c in rig.stub_calls("libinput") if "record" in c["args"]]
    finally:
        os.remove(tape)
        rig.move(rig.size[0] // 2, rig.size[1] // 2)
        rig.write_config({"border": {"toolsRelease": False}})
    if not pads:
        raise Skip("no touchpad here that this user may read")
    for pad in pads:
        assert ["record", pad] in asked, (pads, asked)
    assert down is True, "a finger down in the recording, and the shell does not know"


def check_the_legends_are_read_whole(rig):
    """The keys are named LOG, ASSISTANT, LEVELS, CALC, TIMER and CHECKLIST,
    none cut short at the usual text size or a large one."""
    try:
        for scale in (1.0, 1.1, 1.35):
            rig.probe("Config.appearance.fontScale = %s" % scale)
            rig.ipc("bay", "open")
            rig.wait_probe(BAY + ".shown", True, 5)
            rig.settle(0.5)
            rig.shot("bay-legends-%s" % scale)
            got = rig.probe("""(function(b) { const o = []; (function w(i) { if (!i || !i.visible) return;
                if (i.objectName === 'bayLegend') o.push([i.text, i.truncated]);
                for (const k of (i.children || [])) w(k); })(b); return o; })(%s)""" % BAY)
            assert got == [[k, False] for k in ("LOG", "ASSISTANT", "LEVELS", "CALC", "TIMER", "CHECKLIST")], (scale, got)
            rig.ipc("bay", "close")
            rig.wait_probe(BAY + ".shown", False, 5)
    finally:
        rig.probe("Config.appearance.fontScale = 1.0")
        rig.ipc("bay", "close")
