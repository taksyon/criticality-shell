# tools/rig/checks/check_live_core.py
"""The live wallpaper (modules/background/Core.qml): the coolant's place
is added up a tick at a time, so a new memory figure moves no streak and
only changes how fast they go on; it steps appearance.ambientFps times
a second whatever the load, on a tick of its own; held, it moves
nothing, and the pause is not made up for when it ends; and nothing in
it animates between ticks."""

import json
import os
import re
import time

from rig import REPO, static

RIG = {"group": "livecore", "timeout": 120, "config": {"wallpaper": {"enabled": True, "live": True}, "appearance": {"ambientFps": 20}}}

CORE = "root.liveCore()"
# every streak's place, top to bottom of the tree (hidden ones too)
PLACES = """(function(c){ const out = [];
 (function walk(i){ if (i.objectName === 'coolant') out.push(i.y);
  const k = i.children || []; for (let n = 0; n < k.length; n++) walk(k[n]); })(c);
 return out; })"""
# counts the wallpaper's steps (its clock goes on at every one)
COUNTER = """import QtQuick
QtObject {
    objectName: "liveTicks"
    property int n: 0
    property var c: Connections {
        target: root.liveCore()
        function onClockChanged() { n++; }
    }
}"""


def _core(rig):
    rig.wait_probe(CORE + " !== null", True, 15)
    rig.wait_probe(CORE + ".flow > 0", True, 10)


def _rate(rig, seconds=1.0):
    """How fast the coolant goes: sides of the core a second of the
    wallpaper's own clock."""
    a = rig.probe("[%s.flow, %s.clock]" % (CORE, CORE))
    time.sleep(seconds)
    b = rig.probe("[%s.flow, %s.clock]" % (CORE, CORE))
    assert b[1] > a[1], "the wallpaper's clock stood still"
    return (b[0] - a[0]) / (b[1] - a[1])


def check_memory_figure_moves_no_streak(rig):
    """A new memory figure leaves every streak where it is; they go on
    from there at the new speed."""
    _core(rig)
    got = rig.probe("(function(){ const c = %s, at = %s; c.mem = 0.2; const a = at(c); c.mem = 0.9; const b = at(c);"
                    " c.mem = 0.2; return [a, b, at(c)]; })()" % (CORE, PLACES))
    assert len(got[0]) == 12, got
    assert got[0] == got[1] == got[2], "the streaks moved with the memory figure: %s" % (got,)
    rig.probe("%s.mem = 0.9" % CORE)
    quick = _rate(rig)
    assert abs(quick - (0.03 + 0.12 * 0.9)) < 0.01, quick
    rig.probe("%s.mem = 0.1" % CORE)
    slow = _rate(rig)
    assert abs(slow - (0.03 + 0.12 * 0.1)) < 0.01, slow
    # and they do move
    a = rig.probe("%s(%s)" % (PLACES, CORE))
    time.sleep(0.5)
    assert rig.probe("%s(%s)" % (PLACES, CORE)) != a


def check_steps_at_the_ambient_rate_and_holds(rig):
    """On show, the wallpaper steps ambientFps times a second whatever
    the load; held, it moves nothing, and goes on from where it was."""
    _core(rig)
    assert rig.probe("[Config.appearance.ambientFps, %s.ticking]" % CORE) == [20, True]
    rig.probe("(function(){ root.make(%s); return true; })()" % json.dumps(COUNTER))
    ticks = "root.made.find(o => o.objectName === 'liveTicks').n"
    state = "[%s.flow, %s.glow, %s.mix, %s(%s), %s.clock]" % (CORE, CORE, CORE, PLACES, CORE, CORE)
    try:
        a = rig.probe("[%s, %s.clock]" % (ticks, CORE))
        time.sleep(2.0)
        b = rig.probe("[%s, %s.clock]" % (ticks, CORE))
        per = (b[0] - a[0]) / (b[1] - a[1])
        assert 15 <= per <= 21, "steps a second: %s" % per
        # held (as locked, the screens off, under a fullscreen window)
        rig.probe("%s.mem = 0.9" % CORE)
        rig.probe("%s.running = false" % CORE)
        rig.wait_probe("%s.ticking" % CORE, False)
        still = rig.probe(state)
        t0 = time.monotonic()
        time.sleep(1.2)
        assert rig.probe(state) == still, still
        # on again: it goes on from where it was, the pause not made up
        rig.probe("%s.running = true" % CORE)
        rig.wait_probe("%s.flow > %r" % (CORE, still[0]), True, 5)
        time.sleep(0.3)
        now = rig.probe("[%s.flow, %s.clock]" % (CORE, CORE))
        held = time.monotonic() - t0
        rate = 0.03 + 0.12 * 0.9
        # its clock has not counted the pause, and the flow went with it
        assert now[1] - still[4] < held - 1.0, ("the clock counted the pause", still[4], now, held)
        assert abs((now[0] - still[0]) - rate * (now[1] - still[4])) < 1e-6, ("the flow and the clock disagree", still, now)
    finally:
        rig.probe("%s.running = true" % CORE)


@static
def check_nothing_animates_between_ticks():
    """No Behavior and no animation in the wallpaper: one would run at the
    display's rate and have the screen-sized window drawn at every frame."""
    with open(os.path.join(REPO, "modules/background/Core.qml")) as f:
        code = "\n".join(line for line in f.read().split("\n") if not line.strip().startswith("//"))
    found = re.findall(r"\b(Behavior|\w*Animation|Anim|CAnim|Glide)\b\s*(?:on\s+\w+\s*)?\{", code)
    assert not found, found
