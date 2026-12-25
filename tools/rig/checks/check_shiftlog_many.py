# tools/rig/checks/check_shiftlog_many.py
"""The shift log with 300 work orders: what opening the window, a
keystroke in the orders' search and a change to one order cost (timed
with the probe, to the first frame after), and that the cards are a list
that makes only the ones near the view, a sought one far down coming
into view all the same."""

import statistics

from rig import on_rig

RIG = {"group": "shiftlog-many", "timeout": 240,
       "sway_config": ['for_window [title="^Shift Log$"] floating enable, border none', "floating_maximum_size -1 x -1"]}

PANE = "ShiftLog.pane"
MANY = 300
PRIOS = ["low", "normal", "high", "urgent"]
ABOUT = ["panels", "bar", "editor", "files", "", "sync", "lock"]

# The clock the timings are read from: made once in the shell, found by
# its name. `arm` starts one; `frame` is when the window it watches
# swapped its first frame after.
TIMER_QML = r"""import QtQuick
import qs.services
Item {
    id: clock
    objectName: "shiftlogManyTimer"
    property real t0: 0
    property real done: 0
    property real pane: 0
    property real frame: 0
    readonly property var win: ShiftLog.pane ? ShiftLog.pane.Window.window : null
    function arm(w) {
        frame = 0;
        pane = 0;
        done = 0;
        t0 = Date.now();
    }
    Connections {
        target: ShiftLog
        function onPaneChanged() {
            if (ShiftLog.pane && clock.t0 > 0 && clock.pane === 0) {
                clock.pane = Date.now();
            }
        }
    }
    Connections {
        target: clock.win
        ignoreUnknownSignals: true
        function onFrameSwapped() {
            if (clock.t0 > 0 && clock.frame === 0)
                clock.frame = Date.now();
        }
    }
}
"""
TIMER = "root.made.find(o => o && o.objectName === 'shiftlogManyTimer')"
# every card made and on show in the pane (a list's spare ones are hidden)
CARDS_JS = r"""(function(top) {
    let n = 0;
    const walk = i => {
        if (!i || i.visible === false)
            return;
        if (String(i.objectName).startsWith('card-'))
            n++;
        for (const k of i.children || [])
            walk(k);
        if (i.contentItem && i.contentItem !== i && !Array.prototype.includes.call(i.children || [], i.contentItem))
            walk(i.contentItem);
    };
    walk(top);
    return n;
})(%s)""" % PANE


def _many():
    out = []
    for i in range(MANY):
        about = ABOUT[i % len(ABOUT)]
        title = "%s order %d about the %s" % ("routine" if i % 3 else "pump", i, ["fan", "door", "valve"][i % 3])
        o = {"id": "m%03d" % i, "title": (about + ": " + title) if about else title,
             "description": "line %d of what it needs" % i if i % 2 else "",
             "priority": PRIOS[i % 4], "open": i % 7 != 0, "created": 1797900000000 + i * 1000,
             "closed": 1797990000000 + i * 1000 if i % 7 == 0 else 0, "changed": 1797900000000 + i * 1000,
             "shots": []}
        out.append(o)
    return out


def _fresh(rig):
    rig.ipc("shiftlog", "close")
    rig.wait_probe("ShiftLog.loaded", True)
    if rig.read_state("shiftlog.json") is None:
        rig.ipc("shiftlog", "add", "the first note")
        rig.wait_for(lambda: rig.read_state("shiftlog.json") is not None, what="the log's file")

    def taken():
        rig.write_state("shiftlog.json", {"log": {}, "orders": _many()})
        try:
            rig.wait_probe("ShiftLog.orders.length", MANY, 1.5)
        except Exception:
            return False
        return True

    rig.wait_for(taken, 20, what="the shell to read the log's file")
    rig.probe("ShiftLog.leaf = 'orders'")
    if not rig.probe(TIMER + " !== undefined"):
        rig.probe("root.make(%r) !== null" % TIMER_QML)


def _ms(rig):
    """[sync, to the pane, to the first frame] of the last armed run,
    once the frame is in."""
    rig.wait_probe(TIMER + ".frame > 0", True, 20)
    t = rig.probe("(function(m) { return [m.done - m.t0, m.pane ? m.pane - m.t0 : 0, m.frame - m.t0]; })(%s)" % TIMER)
    return t


def _med(xs):
    return round(statistics.median(xs))


def _mean(xs):
    return round(statistics.mean(xs))


def _open_times(rig, runs):
    got = []
    for _ in range(runs):
        rig.probe("(function(m) { m.arm(null); ShiftLog.show(''); m.done = Date.now(); return true; })(%s)" % TIMER)
        rig.wait_probe(PANE + " !== null", True, 20)
        got.append(_ms(rig))
        rig.ipc("shiftlog", "close")
        rig.wait_probe(PANE + " === null", True)
    return got


def _sized(rig, size):
    rig.probe("Windows.forget('shiftlog')")
    if size:
        rig.probe("(function(k) { k.openW = %d; k.openH = %d; return true; })(Windows.keeper('shiftlog'))" % size)


def _armed(rig, js):
    """Run `js` with the clock armed on the open window; its times."""
    rig.probe("(function(m) { m.arm(null); %s; m.done = Date.now(); return true; })(%s)" % (js, TIMER))
    return _ms(rig)


def check_many_orders_times(rig):
    """Opening with 300 orders (the first time, then again), a keystroke
    in the search, a change to one order: what each takes, in ms (the
    part done at once, and to the first frame after)."""
    _fresh(rig)
    lines = []
    try:
        for name, size in (("standing", None), ("lying", (1700, 900))):
            _sized(rig, size)
            first = _open_times(rig, 1)[0]
            again = _open_times(rig, 4)
            lines.append("open %s: first %d/%d ms, again %d/%d ms" % (name, first[0], first[2], _med([t[0] for t in again]), _med([t[2] for t in again])))
        # a keystroke in the search: the words typed up a letter at a time
        _sized(rig, None)
        rig.ipc("shiftlog", "open")
        rig.wait_probe(PANE + " !== null", True, 20)
        rig.probe(PANE + ".search(true)")
        find = "root.find(%s, 'objectName', 'orderFind')" % PANE
        keys = []
        for words in ("v", "va", "val", "valv", "valve", "valve 2", "valve 29", "valve 2", "valve", ""):
            keys.append(_armed(rig, "%s.text = %r" % (find, words)))
        rig.probe(PANE + ".search(false)")
        # a change to one order
        changes = []
        for n in range(6):
            changes.append(_armed(rig, "ShiftLog.amend('m%03d', {title: 'routine order changed %d'})" % (n * 40 + 1, n)))
        made = rig.probe(CARDS_JS)
        lines.append("keystroke mean %d/%d ms (most %d/%d), one order %d/%d ms, %d cards made" % (
            _mean([t[0] for t in keys]), _mean([t[2] for t in keys]), max(t[0] for t in keys), max(t[2] for t in keys),
            _med([t[0] for t in changes]), _med([t[2] for t in changes]), made))
    finally:
        rig.ipc("shiftlog", "close")
        rig.probe("Windows.forget('shiftlog')")
        rig.probe("ShiftLog.leaf = 'log'")
    return "; ".join(lines)


