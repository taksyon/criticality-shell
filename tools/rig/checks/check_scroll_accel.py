# tools/rig/checks/check_scroll_accel.py
"""Fast fingers move a list further than they travel (scroll.accel,
Scroll.boost, components/Coast.qml): slow ones move it as far as they go, a
fast stroke further, each flick that follows another the same way further
still, a pause starts again from the plain speed, and 0 turns it all off.
In the event log, with the coast off so that only the fingers move it."""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from check_files_going import _fingers  # noqa: E402
from check_notif_history import VIEW, _open_log  # noqa: E402

RIG = {"group": "scroll-accel", "timeout": 240,
       "config": {"notifications": {"history": 200}, "scroll": {"coast": False, "accel": 1}}}

# the same 450 px of the fingers, slowly (300 px/s) and fast (7500 px/s)
SLOW = [(0, 6)] * 75
FAST = [(0, 150)] * 3


def _accel(rig, a):
    rig.write_config({"scroll": {"coast": False, "accel": a}})
    rig.wait_probe("Config.scroll.accel", a)


def _top(rig):
    rig.probe("%s.positionViewAtBeginning()" % VIEW)
    x, y = rig.probe("(function(v) { const a = v.mapToItem(null, v.width / 2, v.height / 2); return [a.x, a.y]; })(%s)" % VIEW)
    rig.move(round(x), round(y))
    rig.settle(0.9)


def _went(rig, moves):
    """How far the list moved under one stroke."""
    was = rig.probe("%s.contentY" % VIEW)
    _fingers(rig, *moves)
    return rig.probe("%s.contentY" % VIEW) - was


def check_the_boost_by_numbers(rig):
    """Scroll.boost: 1 for slow fingers whatever came before, more for fast
    ones, more again for a flick in a row, and 1 with accel at 0."""
    _accel(rig, 1)
    b = lambda speed, streak: rig.probe("Scroll.boost(%s, %d)" % (speed, streak))  # noqa: E731
    assert b(300, 0) == 1 and b(600, 4) == 1, "slow fingers are boosted: %s, %s" % (b(300, 0), b(600, 4))
    assert abs(b(3600, 0) - 2.5) < 1e-6 and abs(b("Infinity", 0) - 2.5) < 1e-6, b(3600, 0)
    assert 1 < b(1500, 0) < b(2500, 0) < 2.5, "it does not rise with the speed"
    assert abs(b(3600, 2) - 5) < 1e-6 and b(3600, 9) == b(3600, 4), "flicks in a row: %s" % b(3600, 2)
    _accel(rig, 0)
    assert b(5000, 4) == 1, "accel 0 still boosts: %s" % b(5000, 4)
    _accel(rig, 1)


def check_fast_fingers_go_further(rig):
    """The same travel of the fingers, slow and fast, and flick on flick."""
    try:
        _open_log(rig, 120)
        _accel(rig, 1)
        _top(rig)
        slow = _went(rig, SLOW)
        assert 400 <= slow <= 500, "slow fingers moved the list %d px for their 450" % slow
        _top(rig)
        first = _went(rig, FAST)
        assert first >= slow * 1.4, "a fast stroke went %d px, a slow one %d" % (first, slow)
        # two more right after it: the third goes further than the first
        _went(rig, FAST)
        third = _went(rig, FAST)
        assert third >= first * 1.4, "the third flick of a row went %d px, the first %d" % (third, first)
        # after a pause it is a first flick again; so is one the other way
        rig.settle(1.0)
        again = _went(rig, FAST)
        assert again <= first * 1.2, "after a pause a flick went %d px, the first %d" % (again, first)
        back = -_went(rig, [(0, -150)] * 3)
        assert back <= first * 1.2, "a flick back went %d px, the first down %d" % (back, first)
        # off: fast is as slow
        _accel(rig, 0)
        _top(rig)
        plain = _went(rig, FAST)
        assert 400 <= plain <= 500, "with accel 0 a fast stroke went %d px for 450" % plain
    finally:
        _accel(rig, 1)
        rig.ipc("notifs", "close")
        rig.ipc("notifs", "clear")
