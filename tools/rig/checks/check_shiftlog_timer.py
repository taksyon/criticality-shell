# tools/rig/checks/check_shiftlog_timer.py
"""A work order's timer (services/ShiftLog.qml, the card's timer key): a
press starts it and the key counts; starting another stops the first, and
a stop or clearing the tag adds its whole minutes to the order's time to
clear; the start stamp is in shiftlog.json, so a restart of the shell
leaves it running; nothing steps while the window is shut; `shiftlog
timer` does the same from a command line; a log from before timers loads
as it was and gains nothing; a merge keeps a timer a build without them
knows nothing of, and of two started on two machines the later runs on."""

import json
import time

import check_shiftlog as log

RIG = {"group": "shiftlog-timer", "timeout": 180}

PANE = log.PANE
CARD = "root.find(%s, 'objectName', 'card-%%s')" % PANE
MIN = 60000


def _order(rig, ident):
    return rig.probe("ShiftLog.orders.find(o => o.id === '%s')" % ident)


def _key(ident):
    return "root.find(%s, 'objectName', 'cardTimer')" % (CARD % ident)


def _in_file(rig, ident):
    return [o for o in (rig.read_state("shiftlog.json") or {}).get("orders", []) if o["id"] == ident][0]


def _start(rig, orders):
    made = log._fresh(rig, orders)
    rig.probe(log.FORGET)
    return made


def check_times_as_they_are_written(rig):
    """The times a time to clear is written as are read in minutes, words
    that are none are not, and minutes are added to either."""
    got = rig.probe("['', '40 min', '2 h', '1 h 30 min', '1h30', '1:05', '90', '1.5 h', '2 hours and 5 minutes', 'half a day', '3 days'].map(t => ShiftLog.minutesOf(t))")
    assert got == [0, 40, 120, 90, 90, 65, 90, 90, 125, -1, -1], got
    got = rig.probe("[['', 5], ['40 min', 25], ['1 h 50 min', 10], ['2 h', 0], ['half a day', 20], ['about half a working day', 20]].map(a => ShiftLog.plusTime(a[0], a[1]))")
    assert got == ["5 min", "1 h 5 min", "2 h", "2 h", "half a day + 20 min", "20 min"], got
    assert rig.probe("[0, 59999, 245000, 3845000].map(ms => ShiftLog.counter(ms))") == ["0:00", "0:59", "4:05", "1:04:05"]


def check_the_cards_key_starts_and_stops_it(rig):
    """The timer key of a hanging card starts its timer: the start stamp is
    on the order, in the file, and the key is the counter. The key of
    another card stops the first, whose minutes go on its time to clear,
    read at the card's foot. A press on a running one stops it, and under
    half a minute adds nothing."""
    _start(rig, [{"title": "Replace the fan", "spent": "40 min"}, {"title": "Oil the door"}])
    mark = rig.mark()
    win = log._open(rig, "open")
    try:
        assert rig.probe("[%s.running, %s.text, ShiftLog.timed]" % (_key("o0"), _key("o0"))) == [False, "", None]
        before = time.time() * 1000
        rig.click(*log._at(rig, win, "cardTimer", top=CARD % "o0"))
        rig.wait_probe(_key("o0") + ".running", True, 5)
        stamp = _order(rig, "o0")["timing"]
        assert before - 2000 <= stamp <= time.time() * 1000 + 2000, stamp
        rig.wait_for(lambda: _in_file(rig, "o0").get("timing") == stamp, 5, what="the start stamp in shiftlog.json")
        assert rig.probe("ShiftLog.timed.id") == "o0"
        # the key counts, by the stamp
        rig.wait_for(lambda: rig.probe(_key("o0") + ".text") in ("0:01", "0:02", "0:03"), 6, what="the counter stepping")
        # as if started 25 min 40 s ago: the other card's key stops it
        rig.probe("ShiftLog.changeOrder('o0', {timing: Date.now() - %d})" % (25 * MIN + 40000))
        rig.wait_for(lambda: rig.probe(_key("o0") + ".text").startswith("25:4"), 5, what="the counter at 25 minutes")
        rig.shot("shiftlog-timer-running")
        rig.click(*log._at(rig, win, "cardTimer", top=CARD % "o1"))
        rig.wait_probe("[ShiftLog.timed?.id ?? '', %s.running, %s.running]" % (_key("o0"), _key("o1")), ["o1", False, True], 5)
        first = _order(rig, "o0")
        assert [first["timing"], first["spent"]] == [0, "1 h 6 min"], first
        assert rig.probe("(t => [t.visible, t.text])(root.find(%s, 'objectName', 'cardSpent'))" % (CARD % "o0")) == [True, "SO FAR 1 H 6 MIN"]
        # its own key stops it; under half a minute adds nothing
        rig.click(*log._at(rig, win, "cardTimer", top=CARD % "o1"))
        rig.wait_probe("[ShiftLog.timed, %s.running]" % _key("o1"), [None, False], 5)
        second = _order(rig, "o1")
        assert second["timing"] == 0 and not second.get("spent"), second
        rig.wait_for(lambda: [_in_file(rig, i).get("timing") for i in ("o0", "o1")] == [0, 0], 5, what="both stopped in the file")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        log._shut(rig)
        log._fresh(rig)


def check_clearing_a_tag_stops_its_timer(rig):
    """CLEAR TAG on a card whose timer runs stops it: its minutes are on
    the cleared order's time to clear, as `done` leaves them too; a
    cleared order's timer can't be started."""
    _start(rig, [{"title": "Replace the fan"}, {"title": "Oil the door", "spent": "half a day"}])
    win = log._open(rig, "open")
    try:
        assert rig.probe("ShiftLog.startTimer('o0')") is True
        rig.probe("ShiftLog.changeOrder('o0', {timing: Date.now() - %d})" % (61 * MIN))
        rig.click(*log._at(rig, win, "cardTag", top=CARD % "o0"))
        rig.wait_probe("ShiftLog.orders.find(o => o.id === 'o0').open", False, 5)
        got = _order(rig, "o0")
        assert [got["timing"], got["spent"]] == [0, "1 h 1 min"], got
        assert rig.probe("[ShiftLog.timed, ShiftLog.startTimer('o0')]") == [None, False]
        assert rig.probe("ShiftLog.startTimer('o1')") is True
        rig.probe("ShiftLog.changeOrder('o1', {timing: Date.now() - %d})" % (20 * MIN))
        assert rig.ipc("shiftlog", "done", "o1", "oiled") == "tag cleared: Oil the door"
        got = _order(rig, "o1")
        assert [got["open"], got["timing"], got["spent"], got["summary"]] == [False, 0, "half a day + 20 min", "oiled"], got
    finally:
        log._shut(rig)
        log._fresh(rig)


def check_it_runs_on_over_a_restart_and_steps_only_on_show(rig):
    """The timer is its start stamp in the file: after a restart of the
    shell the order is still timed from the same stamp, with no window
    (and so no card, key or clock of it) made; opened, the counter is at
    the time since the stamp and steps."""
    _start(rig, [{"title": "Replace the fan"}])
    try:
        assert rig.probe("ShiftLog.startTimer('o0')") is True
        rig.probe("ShiftLog.changeOrder('o0', {timing: Date.now() - %d})" % (3 * MIN))
        stamp = _order(rig, "o0")["timing"]
        rig.wait_for(lambda: _in_file(rig, "o0").get("timing") == stamp, 5, what="the stamp in the file")
        rig.restart_shell()
        rig.wait_probe("ShiftLog.loaded && ShiftLog.timed?.timing", stamp, 15)
        assert rig.probe(PANE) is None
        win = log._open(rig, "open")
        rig.wait_for(lambda: rig.probe(_key("o0") + ".text").startswith("3:0"), 6, what="the counter three minutes on")
        # (its clock, with the window up, then shut)
        clock = "root.find(%s, 'objectName', 'cardTimer')" % (CARD % "o0")
        a = rig.probe(clock + ".now")
        rig.wait_for(lambda: rig.probe(clock + ".now") > a, 4, what="the clock stepping on show")
        del win
    finally:
        log._shut(rig)
    try:
        assert rig.probe("[ShiftLog.windowOpen, ShiftLog.timed.timing]") == [False, stamp]
        assert rig.ipc("shiftlog", "timer", "", "").startswith("timing 3:"), rig.ipc("shiftlog", "timer", "", "")
    finally:
        log._fresh(rig)


def check_the_timer_from_a_command_line(rig):
    """`shiftlog timer <which> start` starts an open order's timer and
    says which it stopped; `stop` adds the minutes and says the time to
    clear; "" says how it stands; "" for the order is the one running;
    `report` has a running timer's count."""
    _start(rig, [{"title": "Replace the fan"}, {"title": "Oil the door", "spent": "10 min"}, {"title": "Done long ago", "open": False, "closed": 1797900500000}])
    try:
        assert rig.ipc("shiftlog", "timer", "", "") == "no timer runs"
        assert rig.ipc("shiftlog", "timer", "", "start") == "which work order? give its id or its title"
        assert rig.ipc("shiftlog", "timer", "fan", "") == "no timer on: Replace the fan"
        assert rig.ipc("shiftlog", "timer", "fan", "go").startswith("no such thing to do: go")
        assert rig.ipc("shiftlog", "timer", "fan", "start") == "timer started: Replace the fan"
        assert rig.ipc("shiftlog", "timer", "fan", "start").startswith("timing 0:0")
        assert "no open work order" in rig.ipc("shiftlog", "timer", "long ago", "start")
        rig.probe("ShiftLog.changeOrder('o0', {timing: Date.now() - %d})" % (12 * MIN))
        assert rig.ipc("shiftlog", "timer", "", "").startswith("timing 12:0") and rig.ipc("shiftlog", "timer", "", "").endswith(": Replace the fan")
        assert "\ntiming  12:0" in rig.ipc("shiftlog", "report", "o0")
        assert rig.ipc("shiftlog", "timer", "o1", "start") == "timer started: Oil the door\ntimer stopped: Replace the fan, time to clear 12 min"
        rig.probe("ShiftLog.changeOrder('o1', {timing: Date.now() - %d})" % (50 * MIN + 31000))
        assert rig.ipc("shiftlog", "timer", "", "stop") == "timer stopped: Oil the door, time to clear 1 h 1 min"
        assert rig.ipc("shiftlog", "timer", "o1", "stop") == "no timer on: Oil the door"
        assert "timing" not in rig.ipc("shiftlog", "report", "o1")
        assert rig.probe("ShiftLog.orders.map(o => [o.timing ?? null, o.spent ?? null])") == [[0, "12 min"], [0, "1 h 1 min"], [None, None]]
    finally:
        log._fresh(rig)


def check_a_log_from_before_timers_is_as_it_was(rig):
    """Orders written by a build with no timers have no `timing`, and get
    none by being read or by a change to something else; one that names a
    timer keeps it through such a change."""
    _start(rig, [{"title": "From before", "spent": "40 min"}, {"title": "Timed", "timing": 1797900000000}])
    try:
        assert rig.probe("ShiftLog.orders.map(o => o.timing ?? null)") == [None, 1797900000000]
        assert rig.ipc("shiftlog", "describe", "o0", "now with words") == "described: From before"
        rig.wait_for(lambda: _in_file(rig, "o0").get("description") == "now with words", 5, what="the change in the file")
        assert "timing" not in _in_file(rig, "o0") and _in_file(rig, "o1")["timing"] == 1797900000000
    finally:
        log._fresh(rig)


def check_a_merge_keeps_and_settles_timers(rig):
    """The merge that carries orders between machines: a version from a
    build without timers (no `timing` at all) that wins by its time does
    not stop the timer this machine knows of, and one that says it
    stopped (0) does. Two timers started on two machines: the one started
    later runs on, the other is stopped as that one started and its
    minutes kept; a timer on an order cleared elsewhere stops as it was
    cleared."""
    _start(rig, [])
    try:
        base = {"title": "T", "description": "", "priority": "normal", "estimate": "", "spent": "", "open": True, "created": 5, "closed": 0, "summary": "", "shots": [], "files": []}
        merged = rig.probe("""(function(base) {
            const mine = Object.assign({}, base, {id: 'a', changed: 10, timing: 777});
            const old = Object.assign({}, base, {id: 'a', changed: 20, title: 'T2'});
            const stop = Object.assign({}, base, {id: 'a', changed: 30, timing: 0});
            const one = ShiftLog.mergeOrders({orders: ShiftLog.cleanOrders([mine]), scrapped: []}, {orders: ShiftLog.cleanOrders([old]), scrapped: []}).orders[0];
            const two = ShiftLog.mergeOrders({orders: ShiftLog.cleanOrders([mine]), scrapped: []}, {orders: ShiftLog.cleanOrders([stop]), scrapped: []}).orders[0];
            return [one.title, one.timing, two.timing];
        })(%s)""" % json.dumps(base))
        assert merged == ["T2", 777, 0], merged
        # two running, as a merge leaves them, and one on a cleared order
        now = int(time.time() * 1000)
        _start(rig, [{"title": "Started first", "timing": now - 50 * MIN, "spent": "10 min"},
                     {"title": "Started last", "timing": now - 20 * MIN},
                     {"title": "Cleared elsewhere", "timing": now - 90 * MIN, "open": False, "closed": now - 60 * MIN}])
        rig.wait_probe("ShiftLog.timersAwry", False, 10)
        got = rig.probe("ShiftLog.orders.map(o => [o.timing, o.spent ?? ''])")
        assert got == [[0, "40 min"], [now - 20 * MIN, ""], [0, "30 min"]], got
        assert rig.probe("ShiftLog.timed.id") == "o1"
        rig.wait_for(lambda: [_in_file(rig, i).get("timing") for i in ("o0", "o1", "o2")] == [0, now - 20 * MIN, 0], 5, what="the settled timers in the file")
    finally:
        log._fresh(rig)
