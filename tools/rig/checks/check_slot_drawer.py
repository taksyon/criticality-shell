# tools/rig/checks/check_slot_drawer.py
"""The drawer the calculator and the chronometer share (components/SlotDrawer.qml):
its slot, the keys that go on from it to the tool, the lock, a hand on the
plate, and where the plate and what is on it are halfway out: of the side,
of the top and in the top's corner. (Moving along the edge, the place
kept over a restart and the sounds: check_plates.py, check_sounds.py.)"""

import contextlib
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from check_plates import GRAB  # noqa: E402

RIG = {"group": "slot-drawer", "config": {"timer": {"enabled": True, "ring": 60}, "calculator": {"enabled": True}}}

# key: its IPC target, and a word in its header
DRAWERS = {"calc": ("calc", "CALCULATOR"), "chrono": ("timer", "TIMER")}


def _p(key):
    return "root.panel('%s', '')" % key


def _box(rig, key):
    """The plate on the screen, gussets and all: [x, y, w, h]."""
    return rig.probe("(b => (r => [r.x, r.y, r.width, r.height])(b.mapToItem(null, 0, 0, b.width, b.height)))(%s.hitbox)" % _p(key))


def _aside(rig):
    rig.move(rig.size[0] // 2, rig.size[1] // 2)


@contextlib.contextmanager
def _out(rig, key):
    rig.ipc(DRAWERS[key][0], "open")
    rig.wait_probe(_p(key) + ".reveal >= 1", True)
    try:
        yield
    finally:
        rig.ipc(DRAWERS[key][0], "close")
        rig.wait_probe(_p(key) + ".reveal === 0", True)


def _bare(rig, key):
    """A point of the plate with no key on it: its margin by the header."""
    x, y, w, _ = _box(rig, key)
    return x + w / 2, y + rig.probe(_p(key) + ".gusset") + 5


def check_the_slot_the_keys_and_the_lock(rig):
    """A click on its slot brings each out, and what is keyed reaches the
    tool; the first Escape clears it, the next puts it away. Locked, a click elsewhere leaves it out without the keyboard,
    and a press on the plate gives it back."""
    for key in DRAWERS:
        p = _p(key)
        rig.click(*rig.probe("root.spot(%s.handle)" % p))
        rig.wait_probe(p + ".reveal >= 1", True)
        # (sway gives the frame the keyboard at a click only)
        rig.click(*_bare(rig, key))
        _aside(rig)
        assert rig.probe(p + ".handle.lit") is True, "%s is out and its slot is not lit" % key
        rig.type("12")
        rig.wait_probe(p + ".entry", "12", 5)
        rig.key("Escape")
        rig.wait_probe("[%s.entry, %s.isOpen]" % (p, p), ["", True], 5)
        rig.click(*rig.spot("icon", "lock_open", top=p))
        rig.wait_probe(p + ".locked", True, 5)
        # (a click elsewhere: sway has no focus grab for one to end)
        rig.probe(GRAB + ".cleared()")
        rig.wait_probe("[%s.isOpen, %s.wantsKeyboard]" % (p, p), [True, False], 5)
        rig.click(*_bare(rig, key))
        rig.wait_probe(p + ".wantsKeyboard", True, 5)
        rig.type("45")
        rig.wait_probe(p + ".entry", "45", 5)
        rig.key("Escape")
        rig.wait_probe(p + ".entry", "", 5)
        rig.click(*rig.spot("icon", "lock", top=p))
        rig.wait_probe(p + ".locked", False, 5)
        _aside(rig)
        rig.key("Escape")
        rig.wait_probe(p + ".reveal === 0", True)


def check_a_hand_on_the_plate_stops_the_bell(rig):
    """The timer gone off flashes its slot, and a press on the plate, or
    taking hold of it to move it, stops the bell."""
    p = _p("chrono")
    light = "[Chrono.ringing, %s.handle.flashing]" % p
    with _out(rig, "chrono"):
        x, y, w, h = _box(rig, "chrono")
        hold = (x + w - 4, y + h - rig.probe(p + ".gusset") + 2)
        for what, at in (("a press on it", _bare(rig, "chrono")), ("taking hold of it", hold)):
            rig.probe("(Chrono.ringing = true)")
            rig.wait_probe(light, [True, True], 5)
            rig.click(*at)
            rig.wait_for(lambda: rig.probe(light) == [False, False], 5, what="%s to stop the bell" % what)
        _aside(rig)


def check_halfway_out(rig):
    """Halfway out of the side, of the top and in the top's left corner,
    half of the plate is in sight, what is on it has come as far as the
    plate has, and the corner's plate is joined to the left frame and
    braced into it, its body no wider."""
    try:
        for key, (_, word) in DRAWERS.items():
            p = _p(key)
            for where in ("side", "top", "corner"):
                rig.probe("(%s.atTop = %s, true)" % (_p("calc"), "false" if where == "side" else "true"))
                if where != "side":
                    # (beside a bar on the left their own place is the corner)
                    rig.probe("(PlateSizes.put('%s', 'x', %s), true)" % (key, 0 if where == "corner" else 0.5))
                with _out(rig, key):
                    rig.settle(0.3)
                    thick, gusset, wide, high, cornered = rig.probe("[%s.thickness, %s.gusset, %s.bodyWidth, %s.bodyHeight, %s.inCorner]" % (p, p, p, p, p))
                    assert cornered is (where == "corner"), "%s out of the %s: in the corner %s" % (key, where, cornered)
                    word_at = rig.spot("text", word, top=p)
                    rig.probe("(%s.reveal = 0.5)" % p)
                    rig.settle(0.2)
                    x, y, w, h = _box(rig, key)
                    now = rig.spot("text", word, top=p)
                    way = (round(now[0] - word_at[0]), round(now[1] - word_at[1]))
                    if where == "side":
                        want, far = (wide / 2 + 1, high + gusset * 2), (wide / 2, 0)
                    else:
                        sides = 1 if where == "corner" else 2
                        want, far = (wide + gusset * sides + (2 - sides), (high + (2 - sides) * gusset + 2) / 2), (0, -high / 2)
                    assert abs(w - want[0]) <= 1 and abs(h - want[1]) <= 1, "%s out of the %s: %s in sight, not %s" % (key, where, (w, h), want)
                    assert abs(way[0] - far[0]) <= 1 and abs(way[1] - far[1]) <= 1, "%s out of the %s: its header went %s, not %s" % (key, where, way, far)
                    if where == "corner":
                        assert x == thick - 1, "%s in the corner starts at %s, the frame's edge is at %s" % (key, x, thick)
                    rig.probe("(%s.reveal = 1)" % p)
    finally:
        rig.probe("(%s.atTop = false, ['calc', 'chrono'].forEach(k => PlateSizes.reset(k, 'x')), true)" % _p("calc"))
