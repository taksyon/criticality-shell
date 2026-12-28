# tools/rig/checks/check_assistant_bezel.py
"""The assistant's plate and the editor's bench beside it have a steel bezel
round them, as the settings' tablet has, edged in the plate's own accent:
lighter than the plate inside it, clear of what is on the plate, and the
bench's runs under the plate's edge with no gap, out and on the way. The
pictures (in the results dir's shots/) are each side of the bar and a
light scheme."""

import re

from check_windows import BUG_SEAT_LOOP

CONFIG = {"appearance": {"fontScale": 1.1}, "editor": {"bench": True}}
RIG = {
    "group": "assistant-bezel",
    "config": CONFIG,
    "timeout": 200,
}

# the plate (AssistantPlate) and the bench, by what only they have
PLATE = "(function() { let i = Assistant.panes.find(p => p.place === 'plate') ?? null; while (i && i.frameEdge === undefined) i = i.parent; return i; })()"
BENCH = """(function() { let r = null; (function w(i) { if (!i || r) return; if (i.soundDue !== undefined && i.stroke !== undefined) r = i;
    for (const k of (i.children || [])) w(k); })(%s.Window.window.contentItem); return r; })()""" % PLATE


def _laid(rig):
    return rig.probe("""(function(p, b) { const at = (i, x, y) => { const q = i.mapToItem(null, x, y); return [q.x, q.y]; };
        const pane = Assistant.panes.find(o => o.place === 'plate');
        const a = at(pane, 0, 0), z = at(pane, pane.width, pane.height);
        return {free: at(p, p.freeX, 0)[0], frame: at(p, p.frameEdge, 0)[0],
                top: at(p, 0, p.plateY + p.gusset)[1], bottom: at(p, 0, p.plateY + p.gusset + p.bodyHeight)[1],
                bezel: p.bezel, pane: [Math.min(a[0], z[0]), a[1], Math.max(a[0], z[0]), z[1]],
                bench: {left: Math.min(at(b.hitbox, 0, 0)[0], at(b.hitbox, b.hitbox.width, 0)[0]), right: Math.max(at(b.hitbox, 0, 0)[0], at(b.hitbox, b.hitbox.width, 0)[0]), top: at(b.hitbox, 0, b.assistant.gusset)[1], height: b.benchH}}; })(%s, %s)""".replace("p.freeX", "p.frameEdge - p.bodyWidth") % (PLATE, BENCH))


def _set(rig, side="left", transparency=0.0):
    """The bar on a side (the plate comes out of the other), and the
    plates' transparency."""
    rig.write_config({**CONFIG, "bar": {"side": side}, "appearance": {"fontScale": 1.1, "transparency": transparency}})
    rig.wait_probe("[Config.bar.side, Config.appearance.transparency]", [side, transparency], 15)
    rig.settle(0.8)


def _scheme(rig, name, light):
    rig.probe("Colours.setScheme(%s)" % name)
    rig.wait_probe("Colours.isLight", light, 5)
    rig.settle(0.8)


def _bezelled(rig, at, what):
    """The steel at the plate's free edge and along its foot, lighter than
    the plate inside it, and nothing of the pane on it."""
    inward = 1 if at["frame"] > at["free"] else -1
    b = at["bezel"]
    y = at["top"] + (at["bottom"] - at["top"]) * 0.6
    img = rig.image()
    line = lambda x, y: sum(img.pixel(x, y))
    steel, inside = line(at["free"] + inward * b / 2, y), line(at["free"] + inward * (b + 4), y)
    assert steel >= inside + 15, "%s: no bezel at the free edge: %d beside %d" % (what, steel, inside)
    mid = (at["free"] + at["frame"]) / 2
    for name, on, off in (("head", at["top"] + b / 2, at["top"] + b + 4), ("foot", at["bottom"] - b / 2, at["bottom"] - b - 4)):
        assert line(mid, on) >= line(mid, off) + 10, "%s: no bezel along the %s: %d beside %d" % (what, name, line(mid, on), line(mid, off))
    x0, y0, x1, y1 = at["pane"]
    gaps = {"free edge": (x0 - at["free"]) if inward > 0 else (at["free"] - x1), "head": y0 - at["top"], "foot": at["bottom"] - y1}
    assert all(g >= b + 4 for g in gaps.values()), "%s: the pane is on the bezel (%s wide): %r" % (what, b, gaps)


def _joined(rig, at, what):
    """The bench's bezel goes right up to the plate's edge."""
    n = at["bench"]
    y = round(n["top"] + at["bezel"] / 2)
    img = rig.image()
    # (from past its cut corner to the plate, whichever way round)
    way = 1 if at["frame"] > at["free"] else -1
    outer, free = n["left"] if way > 0 else n["right"], at["free"]
    clear = sum(img.pixel(outer - way * 6, y))
    run = [sum(img.pixel(outer + way * i, y)) for i in range(30, int(abs(free - outer)) - 40, 7)]
    assert len(run) > 20 and min(run) >= clear + 25, "%s: the bezel stops short: %r beside %d" % (what, run, clear)
    # and is under the plate's own edge, not beside it
    under = (n["right"] - free) if way > 0 else (free - n["left"])
    assert under >= 2, "%s: %.1f px between the bench and the plate" % (what, -under)


def check_the_plate_and_the_bench_are_bezelled(rig):
    mark = rig.mark()
    try:
        for side in ("left", "right"):
            _set(rig, side)
            rig.ipc("assistant", "code")
            rig.wait_probe("(%s)?.reveal ?? 0" % PLATE, 1, 10)
            rig.ipc("editor", "bench", "")
            rig.wait_probe("(%s).reveal" % BENCH, 1, 10)
            rig.settle(0.6)
            rig.shot("bezel-out-bar-" + side)
            at = _laid(rig)
            _bezelled(rig, at, "bar " + side)
            _joined(rig, at, "out, bar " + side)
            # held half way (its own binding is put back by the shell going)
            rig.probe("(function(b) { const was = b.out; b.reveal = 0.5; return was; })(%s)" % BENCH)
            rig.wait_probe("(%s).reveal" % BENCH, 0.5, 10)
            rig.settle(0.3)
            rig.shot("bezel-half-bar-" + side)
            _joined(rig, _laid(rig), "half way, bar " + side)
            rig.probe("(function(b) { b.reveal = Qt.binding(() => b.out ? 1 : 0); return true; })(%s)" % BENCH)
            if side == "left":
                rig.wait_probe("(%s).reveal" % BENCH, 1, 10)
                _scheme(rig, "'light'", True)
                rig.shot("bezel-light")
                _scheme(rig, "Colours.configured", False)
                _set(rig, side, 0.4)
                rig.shot("bezel-transparent")
            rig.ipc("assistant", "close")
            rig.wait_probe("Assistant.panes.length", 0, 10)
        errors = [e for e in rig.log_errors(since=mark) if not re.search(BUG_SEAT_LOOP[0], e)]
        assert not errors, errors
    finally:
        rig.probe("Colours.setScheme(Colours.configured)")
        _set(rig)
        rig.ipc("assistant", "close")
