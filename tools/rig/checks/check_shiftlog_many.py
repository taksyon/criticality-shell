# tools/rig/checks/check_shiftlog_many.py
"""The shift log with 300 work orders: what opening the window, a
keystroke in the orders' search and a change to one order cost (timed
with the probe, to the first frame after), and that the cards are a list
that makes only the ones near the view, a sought one far down coming
into view all the same."""

import statistics
import time

from rig import on_rig

RIG = {"group": "shiftlog-many", "timeout": 240,
       "sway_config": ['for_window [title="^Shift Log$"] floating enable, border none', "floating_maximum_size -1 x -1"]}

PANE = "ShiftLog.pane"
MANY = 300
PRIOS = ["low", "normal", "high", "urgent"]
# fewer cards made than this: the view and a window's height over and
# under it (lying down, four cards to a row)
FEW = MANY // 3
ABOUT = ["panels", "bar", "editor", "files", "", "sync", "lock"]
# the most each may take to the first frame after, in ms (and a probe's
# round trip over it, so a loaded machine does not fail them): well over
# what they take, well under what they took when every card was made
OPEN_MOST = 1000
KEY_MOST = 200
ONE_MOST = 200
# what the timed call ends with: the rows made then, not a moment after
# (the model makes them on a queued call), so the part done at once has
# the rebuild in it
SETTLE = "if (ShiftLog.pane) ShiftLog.pane.settle()"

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


def _trip(rig):
    """A probe's round trip, in ms (the middle of five)."""
    trips = []
    for _ in range(5):
        t = time.monotonic()
        rig.probe("1+1")
        trips.append((time.monotonic() - t) * 1000)
    return statistics.median(trips)


def _within(rig, what, most, measure):
    """measure()'s times, its frame under `most` ms and a round trip;
    over it, measured once more (a hiccup of the machine), and over
    again a failure."""
    limit = most + _trip(rig)
    t = measure()
    if t[2] > limit:
        t = measure()
    assert t[2] <= limit, "%s: %d ms to the first frame, over %d ms (%d and a round trip)" % (what, t[2], limit, most)
    return t


def _med(xs):
    return round(statistics.median(xs))


def _mean(xs):
    return round(statistics.mean(xs))


def _open(rig):
    rig.probe("(function(m) { m.arm(null); ShiftLog.show(''); %s; m.done = Date.now(); return true; })(%s)" % (SETTLE, TIMER))
    rig.wait_probe(PANE + " !== null", True, 20)
    t = _ms(rig)
    rig.ipc("shiftlog", "close")
    rig.wait_probe(PANE + " === null", True)
    return t


def _open_times(rig, runs):
    return [_within(rig, "open with %d orders" % MANY, OPEN_MOST, lambda: _open(rig)) for _ in range(runs)]


def _sized(rig, size):
    rig.probe("Windows.forget('shiftlog')")
    if size:
        rig.probe("(function(k) { k.openW = %d; k.openH = %d; return true; })(Windows.keeper('shiftlog'))" % size)


def _armed(rig, js):
    """Run `js` with the clock armed on the open window; its times."""
    rig.probe("(function(m) { m.arm(null); %s; %s; m.done = Date.now(); return true; })(%s)" % (js, SETTLE, TIMER))
    return _ms(rig)


def check_many_orders_times(rig):
    """Opening with 300 orders (the first time, then again), a keystroke
    in the search, a change to one order: what each takes, in ms (the
    part done at once, the rows made in it, and to the first frame
    after), each to the first frame under its bound."""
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
        was = ""
        for words in ("v", "va", "val", "valv", "valve", "valve 2", "valve 29", "valve 2", "valve", ""):
            def key(words=words, was=was):
                # (measured again: the words before put back first)
                if rig.probe("%s.text" % find) != was:
                    rig.probe("(function() { %s.text = %r; %s; return true; })()" % (find, was, SETTLE))
                    rig.settle(0.3)
                return _armed(rig, "%s.text = %r" % (find, words))
            keys.append(_within(rig, "a keystroke (%r)" % words, KEY_MOST, key))
            was = words
        rig.probe(PANE + ".search(false)")
        # a change to one order
        changes = []
        # (one of the cards on show: one out of sight changes no frame)
        titles = iter(range(100))
        for n in range(6):
            changes.append(_within(rig, "a change to one order", ONE_MOST, lambda n=n: _armed(
                rig, "ShiftLog.amend(ShiftLog.sortedOrders()[%d].id, {title: 'routine order changed %d'})" % (n % 3, next(titles)))))
        made = rig.probe(CARDS_JS)
        lines.append("keystroke mean %d/%d ms (most %d/%d), one order %d/%d ms, %d cards made" % (
            _mean([t[0] for t in keys]), _mean([t[2] for t in keys]), max(t[0] for t in keys), max(t[2] for t in keys),
            _med([t[0] for t in changes]), _med([t[2] for t in changes]), made))
    finally:
        rig.ipc("shiftlog", "close")
        rig.probe("Windows.forget('shiftlog')")
        rig.probe("ShiftLog.leaf = 'log'")
    return "; ".join(lines)


def _card_box(rig, id):
    """The card's box in the window, or None while it is not made."""
    return rig.probe("(function(c) { if (!c) return null; const p = c.mapToItem(null, 0, 0); return [p.x, p.y, c.width, c.height]; })"
                     "(root.find(%s, 'objectName', 'card-%s'))" % (PANE, id))


def _in_view(rig, id):
    box = _card_box(rig, id)
    high = rig.probe("ShiftLog.pane.height")
    return box is not None and box[1] >= -1 and box[1] + box[3] <= high + 1


def check_many_orders_make_few_cards(rig):
    """With 300 orders the cards are a list: only those near the view are
    made, standing up and lying down; the page's end shows the last card;
    a sought card far down comes into view (put on the TAGS tab, the
    search that hid it put away); the search finds what ShiftLog.search
    does, its tally saying how many."""
    _fresh(rig)
    try:
        for size in (None, (1700, 900)):
            _sized(rig, size)
            rig.ipc("shiftlog", "open")
            rig.wait_probe(PANE + " !== null", True, 20)
            rig.wait_for(lambda: rig.probe(CARDS_JS) > 0, what="the cards")
            made = rig.probe(CARDS_JS)
            assert made < FEW, "%d cards made for %d orders: the rack is not a list" % (made, MANY)
            assert len(rig.probe(PANE + ".shown()")) == MANY
            order = [o["id"] for o in rig.probe(PANE + ".shown()")]
            want = [o["id"] for o in rig.probe("ShiftLog.sortedOrders()")]
            assert order == want, "not sorted as on the rack: %s" % [(a, b) for a, b in zip(order, want) if a != b][:6]
            # the page's end: the oldest cleared card (standing up, the
            # last of all; lying down, the last of the low group)
            last = order[-1] if not rig.probe(PANE + ".grouped") else [o["id"] for o in rig.probe("ShiftLog.sortedOrders()") if o["priority"] == "low"][-1]
            rig.probe("root.find(%s, 'objectName', 'shiftPage').positionViewAtEnd()" % PANE)
            rig.wait_for(lambda: _in_view(rig, last), what="the last card at the page's end")
            assert rig.probe(CARDS_JS) < FEW
            # a card far down, sought from the top, with a search and the
            # OVERVIEW in the way
            rig.probe("(function(p) { p.contentY = p.originY; return true; })(root.find(%s, 'objectName', 'shiftPage'))" % PANE)
            far = order[len(order) * 3 // 4]
            assert not _in_view(rig, far)
            rig.probe(PANE + ".search(true)")
            rig.probe("root.find(%s, 'objectName', 'orderFind').text = 'pump'" % PANE)
            rig.probe(PANE + ".rackTab = 'overview'")
            rig.probe("ShiftLog.sought = %r" % far)
            rig.wait_for(lambda: _in_view(rig, far), what="the sought card in view")
            assert rig.probe(PANE + ".rackTab") == "tags" and rig.probe(PANE + ".searching") is False
            rig.probe("ShiftLog.sought = ''")
            rig.ipc("shiftlog", "close")
            rig.wait_probe(PANE + " === null", True)
        # the search: what ShiftLog.search finds, the tally and the cards
        _sized(rig, None)
        rig.ipc("shiftlog", "open")
        rig.wait_probe(PANE + " !== null", True, 20)
        rig.probe(PANE + ".search(true)")
        for words in ("valve", "valve 2", "m01", "door files"):
            rig.probe("root.find(%s, 'objectName', 'orderFind').text = %r" % (PANE, words))
            want = [o["id"] for o in rig.probe("ShiftLog.search(%r, true)" % words)]
            rig.wait_probe("%s.shown().map(o => o.id)" % PANE, want)
            rig.wait_probe("root.find(%s, 'objectName', 'orderTally').text" % PANE, "%d FOUND" % len(want))
            if want:
                rig.wait_for(lambda: _card_box(rig, want[0]) is not None, what="the first found card")
        rig.probe(PANE + ".search(false)")
    finally:
        rig.probe("ShiftLog.sought = ''")
        rig.ipc("shiftlog", "close")
        rig.probe("Windows.forget('shiftlog')")
        rig.probe("ShiftLog.leaf = 'log'")

