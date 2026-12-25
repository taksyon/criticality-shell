# tools/rig/checks/check_notif_history.py
"""The event log at length: with 600 notifications on record (its most,
notifications.history) adding one, opening the log with every one unread
and marking them read stay small steps, the counts the bar shows stay
those of the entries, and a card the log's list sets aside is hidden."""

import statistics
import time

from check_cpu import Work

RIG = {"group": "notif_history", "timeout": 300, "config": {"notifications": {"history": 600}}}

LIMIT = 600
# the most the main thread may do, in millions of instructions (where the
# counter can be had): with the record a JS array handed over whole, adding
# one at 600 took about 12, opening the log with 600 unread about 980
MOST_ADD = 5
MOST_OPEN = 250


class Meter:
    """The main thread's instructions (millions), or its time (ms) where
    the counter cannot be had."""

    def __init__(self, rig):
        self.pid = rig.shell_pid()
        self.work = Work(self.pid)
        self.counted = self.work.read() is not None
        self.unit = "M" if self.counted else "ms"

    def read(self):
        n = self.work.read()
        if n is not None:
            return n / 1e6
        with open("/proc/%d/task/%d/schedstat" % (self.pid, self.pid)) as f:
            return int(f.read().split()[0]) / 1e6


def _ten(rig):
    for _ in range(10):
        rig.notify("bench", "", timeout=500)


def _cost(meter, action, settle=0.8, runs=5, before=None, per=1):
    """What an action costs the main thread, over an idle window as long:
    the median of runs."""
    out = []
    for _ in range(runs):
        if before:
            before()
        time.sleep(0.3)
        a = meter.read()
        time.sleep(settle)
        idle = meter.read() - a
        a = meter.read()
        t = time.monotonic()
        action()
        time.sleep(max(0, settle - (time.monotonic() - t)))
        out.append((meter.read() - a - idle) / per)
    return statistics.median(out)


def _fill(rig, n):
    for i in range(n):
        rig.notify("bench %d" % i, "body %d" % i, timeout=500)


def _unread_all(rig):
    rig.ipc("notifs", "close")
    rig.wait_probe("Notifs.logOpen", False)
    rig.probe("Notifs.list.forEach(e => e.read = false)")


def check_history_cost(rig):
    """Adding one at 600 and opening the log with 600 unread are small steps."""
    meter = Meter(rig)
    rig.ipc("notifs", "clear")
    rig.ipc("notifs", "open")
    rig.wait_probe("Notifs.logOpen", True)
    try:
        a = meter.read()
        _fill(rig, LIMIT + 20)
        rig.wait_probe("Notifs.list.length", LIMIT, 30)
        fill = meter.read() - a
        add_open = _cost(meter, lambda: _ten(rig), settle=2.0, per=10)
        rig.ipc("notifs", "close")
        rig.wait_probe("Notifs.logOpen", False)
        add_shut = _cost(meter, lambda: _ten(rig), settle=2.0, per=10)
        opening = _cost(meter, lambda: rig.ipc("notifs", "open"), settle=1.2, before=lambda: _unread_all(rig))
        ms = []
        for _ in range(3):
            rig.probe("Notifs.list.forEach(e => e.read = false)")
            ms.append(rig.probe("(() => { const t = Date.now(); Notifs.markRead(); return Date.now() - t; })()"))
        clear = _cost(meter, lambda: rig.ipc("notifs", "clear"), runs=1)
        u = meter.unit
        line = "at %d: fill %d %.0f%s, add %.1f%s (log open) %.1f%s (shut), open all unread %.0f%s, markRead %d ms, clear %.0f%s" % (
            LIMIT, LIMIT + 20, fill, u, add_open, u, add_shut, u, opening, u, statistics.median(ms), clear, u)
        if meter.counted:
            assert add_open <= MOST_ADD, "adding one to an open log of %d: %s" % (LIMIT, line)
            assert opening <= MOST_OPEN, "opening the log with %d unread: %s" % (LIMIT, line)
        return line
    finally:
        rig.ipc("notifs", "close")
        rig.ipc("notifs", "clear")
        rig.wait_probe("Notifs.list.length", 0)


def check_history_counts(rig):
    """The record keeps its most, newest first, and the bar's counts follow
    the entries one by one."""
    rig.ipc("notifs", "close")
    rig.ipc("notifs", "clear")
    rig.wait_probe("Notifs.list.length", 0)
    counts = "[Notifs.unread, Notifs.alarm, Notifs.popups.length]"
    truth = ("[Notifs.list.filter(e => !e.read).length, Notifs.list.some(e => !e.read && e.critical),"
             " Math.min(Config.notifications.maxPopups, Notifs.list.filter(e => e.popup).length)]")
    try:
        rig.ipc("notifs", "open")
        rig.wait_probe("Notifs.logOpen", True)
        _fill(rig, LIMIT + 5)
        rig.wait_probe("Notifs.list.length", LIMIT, 30)
        # the oldest five went, the newest is on top
        assert rig.probe("[Notifs.list[0].summary, Notifs.list[%d].summary]" % (LIMIT - 1)) == ["bench %d" % (LIMIT + 4), "bench 5"]
        rig.ipc("notifs", "close")
        rig.wait_probe("Notifs.logOpen", False)
        assert rig.probe(counts) == [0, False, 0]
        # entries changed one at a time, from outside the record
        rig.probe("Notifs.list.filter((e, i) => i % 7 === 3).forEach(e => e.read = false)")
        rig.probe("Notifs.list[11].critical = true")
        rig.probe("Notifs.list[11].read = false")
        rig.probe("[2, 40, 300].forEach(i => Notifs.list[i].popup = true)")
        assert rig.probe(counts) == rig.probe(truth), (rig.probe(counts), rig.probe(truth))
        assert rig.probe(counts)[1] is True
        assert rig.probe("Notifs.popups.map(e => Notifs.list.indexOf(e))") == [2, 40, 300]
        # one dismissed from the middle, then the log opened: all read, none up
        rig.probe("Notifs.dismiss(Notifs.list[40])")
        assert rig.probe("Notifs.popups.map(e => Notifs.list.indexOf(e))") == [2, 299]
        assert rig.probe("Notifs.list.length") == LIMIT - 1
        rig.ipc("notifs", "open")
        rig.wait_probe(counts, [0, False, 0])
        assert rig.probe(truth) == [0, False, 0]
        # the log's cards: only those near the view are made, and one
        # handed on after a swipe sent its own away starts whole and in
        # place, showing its own entry
        view = "root.find(root.frame(''), 'model', Notifs.history)"
        rig.wait_for(lambda: rig.probe(view + " !== null"), 10, what="the log's list")
        made = ("(() => { const k = %s.contentItem.children.filter(c => c.entry !== undefined);"
                " return [k.length, k.filter(c => c.visible).length, k.filter(c => c.entry === null).length]; })()" % view)
        assert 0 < rig.probe(made)[1] < 40, rig.probe(made)
        rig.probe("(() => { const c = %s.itemAtIndex(0); c.swiping = true; c.gone = true; c.travel = c.width; Notifs.dismiss(c.entry); })()" % view)
        rig.wait_probe("Notifs.list.length", LIMIT - 2)
        time.sleep(1)
        whole = ("(() => { const v = %s; const out = []; for (let i = 0; i < Notifs.list.length; i++) { const c = v.itemAtIndex(i);"
                 " if (c && c.visible) out.push(c.entry === Notifs.list[i] && c.travel === 0 && !c.gone && c.x === 0); } return out; })()" % view)
        for where in ("positionViewAtEnd()", "positionViewAtBeginning()", "positionViewAtIndex(250, ListView.Center)"):
            rig.probe("%s.%s" % (view, where))
            time.sleep(0.3)
            seen = rig.probe(whole)
            assert seen and all(seen), (where, seen)
    finally:
        rig.ipc("notifs", "close")
        rig.ipc("notifs", "clear")
        rig.wait_probe("Notifs.list.length", 0)


VIEW = "root.find(root.frame(''), 'model', Notifs.history)"
# the log's cards on show: any whose entry is not where it is in the record
# (set aside by the list for handing on, or showing what has gone)
STRAYS = ("(() => { const v = %s; return v.contentItem.children.filter(c => c.entry !== undefined && c.visible)"
          ".filter(c => c.index < 0 || c.index >= Notifs.list.length || c.entry !== Notifs.list[c.index])"
          ".map(c => [c.index, c.entry ? c.entry.summary : null]); })()" % VIEW)


def _open_log(rig, n):
    rig.ipc("notifs", "close")
    rig.ipc("notifs", "clear")
    rig.wait_probe("Notifs.list.length", 0)
    rig.ipc("notifs", "open")
    rig.wait_probe("Notifs.logOpen", True)
    _fill(rig, n)
    rig.wait_probe("Notifs.list.length", n, 30)
    rig.wait_for(lambda: rig.probe(VIEW + " !== null"), 10, what="the log's list")


def check_log_pool(rig):
    """A card the log's list sets aside for handing on is hidden: with the
    record cut short, every card on show is a row of it."""
    try:
        _open_log(rig, 40)
        rig.probe("%s.positionViewAtIndex(20, ListView.Center)" % VIEW)
        time.sleep(0.3)
        rig.probe("%s.positionViewAtBeginning()" % VIEW)
        time.sleep(0.3)
        # all but the newest three go at once
        rig.probe("Notifs.list.slice(3).forEach(e => Notifs.dismiss(e))")
        rig.wait_probe("Notifs.list.length", 3)
        # (the cards slide away, then are set aside)
        time.sleep(1)
        assert rig.probe(STRAYS) == [], rig.probe(STRAYS)
        # nor does a search of what is on show find one
        assert rig.probe("root.find(%s, 'text', 'bench 10') === null" % VIEW)
        # and once their entries are destroyed
        time.sleep(1.2)
        assert rig.probe(STRAYS) == [], rig.probe(STRAYS)
    finally:
        rig.ipc("notifs", "close")
        rig.ipc("notifs", "clear")
        rig.wait_probe("Notifs.list.length", 0)


def check_quiet_log(rig):
    """Cards handed on as the log scrolls, one swiped away, the record cut
    short and cleared, the entries destroyed: the shell's output has no
    error lines."""
    try:
        _open_log(rig, 60)
        for where in ("positionViewAtEnd()", "positionViewAtIndex(30, ListView.Center)", "positionViewAtBeginning()"):
            rig.probe("%s.%s" % (VIEW, where))
            time.sleep(0.3)
        rig.probe("(() => { const c = %s.itemAtIndex(0); c.swiping = true; c.gone = true; c.travel = c.width; Notifs.dismiss(c.entry); })()" % VIEW)
        rig.wait_probe("Notifs.list.length", 59)
        rig.probe("Notifs.list.slice(5).forEach(e => Notifs.dismiss(e))")
        rig.wait_probe("Notifs.list.length", 5)
        rig.ipc("notifs", "clear")
        rig.wait_probe("Notifs.list.length", 0)
        _fill(rig, 3)
        rig.wait_probe("Notifs.list.length", 3)
    finally:
        rig.ipc("notifs", "close")
        rig.ipc("notifs", "clear")
        rig.wait_probe("Notifs.list.length", 0)
    # (an entry is destroyed a second after it leaves the record)
    time.sleep(1.5)
    errors = rig.log_errors()
    assert not errors, errors
