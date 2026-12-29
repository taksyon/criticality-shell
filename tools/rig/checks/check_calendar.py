# tools/rig/checks/check_calendar.py
"""The shift calendar in its window (modules/planner): it opens from the
rack, the launcher and its IPC target, on the day it is asked for from
the dashboard's month, the bar clock's panel, the shift log and a
reminder; it opens at calendar.size of the screen and then at the size
you gave it; Escape backs out of its form and its subscribed calendars
and never shuts it; an entry made in it is saved, with its notes, its
files and as many reminders as it was given; turned off, it does not open. Its toggle and its Escape are in check_windows.py beside the
other windows', and how it follows you in check_desktop.py. The
dashboard's month and the clock panel's are redone only by the day."""

import json
import os
import re
import time

from rig import RigError

# a rig of this file's own, the window floated at the size it asks for
# (and sway holds no floating window to the screen's size)
TITLE = "Shift calendar"
RIG = {"group": "calendar", "timeout": 180,
       "sway_config": ['for_window [title="^%s$"] floating enable, border none' % TITLE, "floating_maximum_size -1 x -1"]}

STATE = "Agenda.windowOpen"
SEL = "Agenda.pane?.selKey ?? null"
# the launcher's command line (as in check_desktop.py)
LAUNCHER_LINE = (900, 728)
REST = (900, 400)


def _titled(rig, title=TITLE):
    return [w for w in rig.windows() if w["title"] == title]


def _up(rig):
    """The one calendar window, its flag set and its pane made."""
    wins = rig.wait_for(lambda: _titled(rig), 15, what='the "%s" window' % TITLE)
    assert len(wins) == 1, wins
    assert wins[0]["pid"] == rig.shell_pid(), wins
    rig.wait_probe(STATE, True, 5)
    rig.wait_probe("Agenda.pane !== null", True, 5)
    return wins[0]


def _shut(rig):
    rig.ipc("calendar", "close")
    rig.wait_for(lambda: not _titled(rig), 15, what="the calendar window to go")
    rig.wait_probe(STATE, False, 5)


def _empty(rig):
    """No window, no plate out."""
    rig.ipc("calendar", "close")
    rig.ipc("shiftlog", "close")
    n = 0
    while rig.ipc("panels", "dismiss") == "closed":
        n += 1
        assert n < 6, "panels dismiss keeps saying closed"
    rig.wait_for(lambda: rig.windows() == [], 15, what="no window to be left")
    rig.move(*REST)


def _a_day(rig):
    """A day of this month that is not today: (its number, its key)."""
    today = rig.probe("Agenda.todayKey")
    d = 10 if not today.endswith("-10") else 11
    return d, today[:8] + "%02d" % d


def _keys(rig):
    """Give the window the keyboard (sway does on a click): a click on its
    header, where nothing is to be clicked."""
    x, y, w, _h = _titled(rig)[0]["rect"]
    rig.settle(0.6)
    rig.click(x + w // 2, y + 24)
    rig.settle(0.3)


def _errors(rig, mark):
    lines = rig.log_errors(since=mark)
    assert not lines, "%d error lines:\n%s" % (len(lines), "\n".join(lines[:12]))


def check_opens_from_the_rack_and_the_launcher(rig):
    """`tools run calendar` (what the rack's key does) and `:calendar` in
    the launcher open the window, on today; the rack's key is no plate."""
    _empty(rig)
    mark = rig.mark()
    today = rig.probe("Agenda.todayKey")
    assert rig.probe("ShellApps.find('calendar').plate") is False
    try:
        rig.ipc("tools", "run", "calendar")
        _up(rig)
        rig.wait_probe(SEL, today)
        assert not any(v is True for v in rig.plates().values()), rig.plates()
        _shut(rig)
        rig.ipc("launcher", "open")
        rig.wait_probe("ShellState.launcherOpen", True)
        rig.settle(0.8)
        rig.click(*LAUNCHER_LINE)
        rig.type(":calendar")
        rig.settle(0.3)
        assert rig.probe(STATE) is False
        rig.key("Return")
        _up(rig)
        rig.wait_probe("ShellState.launcherOpen", False)
        rig.wait_probe(SEL, today)
    finally:
        rig.ipc("launcher", "close")
        # (the launcher keeps a line put away: the next check starts on none)
        rig.probe("root.panel('launcher', '').forget()")
        _shut(rig)
    _errors(rig, mark)


def check_opens_on_the_day_it_is_asked_for(rig):
    """Asked for on a day, it opens on it; asked for on another while it
    is open, it goes there, still the one window; asked for with no day,
    it stays where it was, and shut and opened again it is on today. A
    reminder clicked (Agenda.point) opens it on its day with its entry
    lit."""
    _empty(rig)
    mark = rig.mark()
    today = rig.probe("Agenda.todayKey")
    try:
        rig.probe("Agenda.show('2027-03-14')")
        _up(rig)
        rig.wait_probe(SEL, "2027-03-14")
        assert rig.probe("[Agenda.pane.year, Agenda.pane.month]") == [2027, 2]
        rig.probe("Agenda.show('2027-04-02')")
        rig.wait_probe(SEL, "2027-04-02")
        rig.ipc("calendar", "open")
        rig.settle(0.5)
        assert rig.probe(SEL) == "2027-04-02"
        assert len(_titled(rig)) == 1 and len(rig.windows()) == 1, rig.windows()
        # not a day: as with none
        rig.probe("Agenda.show('2027-02-30')")
        rig.settle(0.3)
        assert rig.probe(SEL) == "2027-04-02"
        _shut(rig)
        rig.ipc("calendar", "open")
        _up(rig)
        rig.wait_probe(SEL, today)
        _shut(rig)
        rig.probe("Agenda.point('a-reminder', '2027-05-06')")
        _up(rig)
        rig.wait_probe(SEL, "2027-05-06")
        assert rig.probe("Agenda.pointed") == "a-reminder"
    finally:
        rig.probe("Agenda.pointed = ''")
        _shut(rig)
    _errors(rig, mark)


def _click_in(rig, top, key, value, what):
    at = rig.wait_for(lambda: rig.spot(key, value, top=top), 10, what=what)
    rig.settle(0.3)
    at = rig.spot(key, value, top=top)
    rig.click(round(at[0]), round(at[1]))


def check_month_panels_open_it_on_a_day(rig):
    """A day clicked on the dashboard's month, or on the bar clock's
    panel, opens the window on that day, and the key in their header on
    today; the plate it was opened from goes."""
    _empty(rig)
    mark = rig.mark()
    today = rig.probe("Agenda.todayKey")
    d, key = _a_day(rig)
    month = "root.find(null, 'objectName', 'dashMonth')"
    clock = "root.find(null, 'objectName', 'clockMonth')"
    try:
        rig.ipc("dashboard", "open", "dashboard")
        rig.wait_probe("ShellState.dashboardOpen", True)
        rig.settle(1.0)
        _click_in(rig, month, "text", str(d), "the day on the dashboard's month")
        _up(rig)
        rig.wait_probe(SEL, key)
        rig.wait_probe("ShellState.dashboardOpen", False)
        _shut(rig)
        rig.ipc("dashboard", "open", "dashboard")
        rig.wait_probe("ShellState.dashboardOpen", True)
        rig.settle(1.0)
        # (the key in the month panel's header: the grid's panel's)
        _click_in(rig, month + ".parent.parent", "icon", "open_in_full", "the month panel's key")
        _up(rig)
        rig.wait_probe(SEL, today)
        rig.wait_probe("ShellState.dashboardOpen", False)
        _shut(rig)
        rig.move(*REST)
        rig.ipc("bar", "open", "clock")
        rig.wait_for(lambda: rig.plates()["current"] == "clock", 10, what="the clock's panel")
        rig.settle(0.8)
        _click_in(rig, clock, "text", str(d), "the day on the clock's month")
        _up(rig)
        rig.wait_probe(SEL, key)
        rig.wait_for(lambda: rig.plates()["current"] == "", 10, what="the clock's panel to go")
        _shut(rig)
        rig.move(*REST)
        rig.ipc("bar", "open", "clock")
        rig.wait_for(lambda: rig.plates()["current"] == "clock", 10, what="the clock's panel")
        rig.settle(0.8)
        _click_in(rig, "root.panel('popouts', '')", "icon", "open_in_full", "the clock panel's key")
        _up(rig)
        rig.wait_probe(SEL, today)
        rig.wait_for(lambda: rig.plates()["current"] == "", 10, what="the clock's panel to go")
    finally:
        _shut(rig)
        rig.ipc("dashboard", "close")
        rig.ipc("bar", "close")
        rig.move(*REST)
    _errors(rig, mark)


def check_shift_log_opens_it_on_its_page(rig):
    """The shift log's CALENDAR key opens the calendar on the log's page."""
    _empty(rig)
    mark = rig.mark()
    try:
        rig.ipc("shiftlog", "day", "2027-01-05")
        log = rig.wait_for(lambda: _titled(rig, "Shift Log"), 15, what="the shift log")[0]
        rig.wait_probe("ShiftLog.pane !== null && ShiftLog.page === '2027-01-05'", True)
        rig.settle(0.8)
        log = _titled(rig, "Shift Log")[0]
        at = rig.wait_for(lambda: rig.spot("text", "CALENDAR", top="ShiftLog.pane"), 10, what="the CALENDAR key")
        rig.click(round(log["rect"][0] + at[0]), round(log["rect"][1] + at[1]))
        _up(rig)
        rig.wait_probe(SEL, "2027-01-05")
    finally:
        _shut(rig)
        rig.ipc("shiftlog", "close")
    rig.wait_for(lambda: not _titled(rig, "Shift Log"), 10, what="the shift log to go")
    _errors(rig, mark)


def _size_is(rig, want, what):
    return rig.wait_for(lambda: [tuple(w["rect"][2:]) for w in _titled(rig) if abs(w["rect"][2] - want[0]) <= 1 and abs(w["rect"][3] - want[1]) <= 1], 8,
                        what="the window to be %dx%d %s (it is %r)" % (want[0], want[1], what, [w["rect"] for w in _titled(rig)]))


def check_opens_at_calendar_size_and_keeps_yours(rig):
    """With no size kept it opens at calendar.size of the screen's area,
    in the screen's shape, and follows that setting; resized, it opens at
    your size from then on (kept in windows.json)."""
    _empty(rig)
    keeper = "Windows.keeper('calendar')"
    kept = "[%s.openW, %s.openH]" % (keeper, keeper)
    rig.probe("Windows.forget('calendar')")
    screen = rig.probe("[Quickshell.screens[0].width, Quickshell.screens[0].height]")
    rnd = lambda v: int(v + 0.5)
    was = rig.probe("Config.calendar.size")
    mark = rig.mark()
    try:
        for size in (was, 0.3):
            if size != was:
                rig.write_config({"calendar": {"size": size}})
                rig.wait_probe("Config.calendar.size", size, 10)
            part = max(0.2, min(0.9, size)) ** 0.5
            want = (rnd(screen[0] * part), rnd(screen[1] * part))
            rig.ipc("calendar", "open")
            assert _up(rig)["floating"], _titled(rig)
            first = _size_is(rig, want, "at calendar.size %s" % size)[0]
            rig.settle(0.5)
            _shut(rig)
            rig.settle(0.5)
            assert rig.probe(kept) == [0, 0], rig.probe(kept)
        give = (first[0] + 140, first[1] + 70)
        rig.ipc("calendar", "open")
        _up(rig)
        _size_is(rig, first, "as it comes up")
        # (for a moment the size it has is still the one it came up at)
        rig.settle(1.0)
        rig.swaymsg('[title="^%s$"] resize set %d %d' % (re.escape(TITLE), give[0], give[1]))
        _size_is(rig, give, "resized")
        rig.wait_probe(keeper + ".place?.w ?? 0", give[0], 5)
        _shut(rig)
        rig.wait_probe(kept, list(give), 5)
        rig.wait_for(lambda: (rig.read_state("windows.json") or {}).get("calendar") == list(give), what="the size in windows.json")
        rig.ipc("calendar", "open")
        _up(rig)
        _size_is(rig, give, "as it opens again")
    finally:
        _shut(rig)
        rig.write_config({"calendar": {"size": was}})
        rig.wait_probe("Config.calendar.size", was, 10)
        rig.probe("Windows.forget('calendar')")
    _errors(rig, mark)


def check_escape_backs_out_and_leaves_it(rig):
    """Escape puts away the entry form, and the subscribed calendars, as
    it did; with nothing of the kind left it does nothing, and the window
    stays open and on show."""
    _empty(rig)
    mark = rig.mark()
    try:
        rig.ipc("calendar", "open")
        _up(rig)
        _keys(rig)
        rig.key_until("n", lambda: rig.probe("Agenda.pane.editing") == "new", what="the form for a new entry")
        rig.key_until("Escape", lambda: rig.probe("Agenda.pane.editing") == "", what="the form put away")
        assert len(_titled(rig)) == 1 and rig.probe(STATE) is True
        rig.key_until("i", lambda: rig.probe("Agenda.pane.importing") is True, what="the subscribed calendars")
        rig.key_until("Escape", lambda: rig.probe("Agenda.pane.importing") is False, what="back to the day")
        for _ in range(2):
            rig.key("Escape")
            rig.settle(0.5)
            wins = _titled(rig)
            assert len(wins) == 1 and wins[0]["visible"], "Escape put the window away: %r" % (wins,)
            assert rig.probe(STATE) is True
        # its own keys still work after it
        rig.key_until("Right", lambda: rig.probe(SEL) != rig.probe("Agenda.todayKey"), what="the next day picked")
    finally:
        _shut(rig)
    _errors(rig, mark)


def check_an_entry_added_is_saved(rig):
    """An entry made in the window with its keys (N, a title, Tab, a time,
    Enter) is in the calendar and in calendar.json, on the day picked;
    struck in the window, it goes from both."""
    _empty(rig)
    rig.wait_probe("Agenda.loaded", True)
    mark = rig.mark()
    title = "Rig dentist"
    mine = "Agenda.entries.filter(e => e.title === %r).map(e => [e.date, e.time])" % title
    saved = lambda: [[e["date"], e["time"]] for e in (rig.read_state("calendar.json") or {}).get("entries", []) if e["title"] == title]
    try:
        rig.probe("Agenda.show('2027-06-09')")
        _up(rig)
        rig.wait_probe(SEL, "2027-06-09")
        _keys(rig)
        rig.key_until("n", lambda: rig.probe("Agenda.pane.editing") == "new", what="the form for a new entry")
        # (over anything a second N put in the title)
        rig.key("ctrl+a")
        rig.type(title)
        rig.key("Tab")
        rig.type("2:30 pm")
        rig.key("Return")
        rig.wait_probe(mine, [["2027-06-09", "14:30"]])
        rig.wait_for(lambda: saved() == [["2027-06-09", "14:30"]], 10, what="the entry in calendar.json")
        assert rig.probe("Agenda.pane.editing") == ""
        # shown on its day, and struck from it
        assert rig.probe("Agenda.pane.dayEntries.map(e => e.title)") == [title]
        rig.probe("Agenda.pane.strike(Agenda.pane.dayEntries[0].id)")
        rig.wait_probe(mine, [])
        rig.wait_for(lambda: saved() == [], 10, what="the entry gone from calendar.json")
    finally:
        try:
            rig.probe("Agenda.entries.filter(e => e.title === %r).forEach(e => Agenda.remove(e.id))" % title)
        except RigError:
            pass
        _shut(rig)
    _errors(rig, mark)


def check_several_reminders_on_an_entry(rig):
    """The form's reminder keys go on and off each by itself, and an entry
    keeps all that are lit; one kept with a single number, as before, reads
    as that one. Each reminder is sent as it falls due and once; of several
    that fell due while nobody was there, one word for the occurrence; one
    already gone as the entry was written says nothing while another is
    still to come."""
    _empty(rig)
    rig.wait_probe("Agenda.loaded", True)
    mark = rig.mark()
    title = "Rig outage"
    lit = lambda: rig.probe("Agenda.pane.remind")
    try:
        rig.probe("Agenda.show('2027-06-09')")
        _up(rig)
        rig.wait_probe(SEL, "2027-06-09")
        rig.probe("Agenda.pane.lastRemind = [10]")
        _keys(rig)
        rig.key_until("n", lambda: rig.probe("Agenda.pane.editing") == "new", what="the form for a new entry")
        rig.key("ctrl+a")
        rig.type(title)
        rig.settle(0.4)
        win = _titled(rig)[0]["rect"]
        for minutes, then in ((1440, [1440, 10]), (0, [1440, 10, 0]), (10, [1440, 0]), (0, [1440]), (60, [1440, 60])):
            at = rig.wait_for(lambda: rig.spot("objectName", "remind-%d" % minutes, top="Agenda.pane"), 5, what="the key for %d" % minutes)
            rig.click(round(win[0] + at[0]), round(win[1] + at[1]))
            rig.wait_for(lambda: lit() == then or None, 5, what="%r lit, not %r" % (then, lit()))
        assert rig.probe("root.find(Agenda.pane, 'objectName', 'remindSaid').text").replace("\u00a0", " ") == "Remind 1d ahead and 1h ahead"
        rig.shot("calendar-reminders")
        rig.probe("Agenda.pane.commit()")
        rig.wait_for(lambda: [e["remind"] for e in (rig.read_state("calendar.json") or {}).get("entries", []) if e["title"] == title] == [[1440, 60]] or None, 10,
                     what="both reminders in calendar.json")
        # as an entry was kept before, and what is no reminder there is
        assert rig.probe("[10, -1, 60, [60, 10, 60, 7, '0'], undefined, null, []].map(r => Agenda.clean({title: 'x', date: '2027-06-09', remind: r}).remind)") == [
            [10], [], [60], [60, 10], [], [], []]
        # what falls due: hours from the start (14:30 on the 9th), with the
        # reminders, when it was written and when the last one was sent
        said = """(function(remind, now, after, fired) {
            const at = h => new Date(2027, 5, 9, 14, 30).getTime() + h * 3600000;
            const e = Object.assign(Agenda.clean({title: 'x', date: '2027-06-09', time: '14:30', remind: remind}), {after: at(after), fired: fired === null ? 0 : at(fired)});
            const f = Agenda.fallen(e, at(now));
            return [f.say.map(s => (s.start - at(0)) / 3600000), f.fired === 0 ? null : Math.round((f.fired - at(0)) / 360000) / 10];
        })(%s, %s, %s, %s)"""
        ten = -0.2  # (ten minutes, to a tenth of an hour)
        for what, ask, want in (
                ("a day ahead", ([1440, 10], -24, -50, None), [[0], -24]),
                ("between the two", ([1440, 10], -5, -50, -24), [[], -24]),
                ("ten minutes ahead", ([1440, 10], -0.1, -50, -24), [[0], ten]),
                ("sent already", ([1440, 10], -0.05, -50, -1 / 6), [[], ten]),
                ("both missed", ([60, 10], 2, -50, None), [[0], ten]),
                ("long missed", ([60, 10], 14, -50, None), [[], ten]),
                ("written after the first", ([1440, 10], -5, -5, None), [[], -24]),
                ("written after the only one", ([60], -0.5, -0.5, None), [[0], -1]),
                ("written after it began", ([60, 10], 0.5, 0.4, None), [[], None]),
                ("none", ([], 0, -50, None), [[], None])):
            got = rig.probe(said % tuple(json.dumps(a) for a in ask))
            assert got == want, "%s: %r, not %r" % (what, got, want)
        # daily, at the moment today's starts and tomorrow's is a day off
        got = rig.probe("""(function(at) { const e = Object.assign(Agenda.clean({title: 'x', date: '2027-06-01', time: '14:30', repeat: 'daily', remind: [1440, 0]}), {after: 1, fired: at - 86400000});
            return Agenda.fallen(e, at).say.map(s => (s.start - at) / 3600000); })(new Date(2027, 5, 9, 14, 30).getTime())""")
        assert got == [0, 24], got
        # one given already is not given again as another is added, one gone
        # by (30 minutes from now, told of as it is written)
        soon = rig.probe("(function(d) { return [Agenda.key(d), Qt.formatTime(d, 'HH:mm')]; })(new Date(Date.now() + 1800000))")
        entry = rig.probe("Agenda.add({title: %r, date: '%s', time: '%s', remind: [60]})" % (title, soon[0], soon[1]))
        told = lambda: rig.ipc("log", "tail", "400").count("reminder: %s (" % title)
        rig.wait_for(lambda: told() == 1, 5, what="the reminder")
        assert rig.probe("Agenda.update('%s', {remind: [1440, 60]})" % entry) is True
        rig.settle(0.6)
        assert told() == 1, "told of %d times" % told()
        # moved, it is told of at its new time
        rig.probe("Agenda.update('%s', {date: Agenda.key(new Date(Date.now() + 1500000)), time: Qt.formatTime(new Date(Date.now() + 1500000), 'HH:mm')})" % entry)
        rig.wait_for(lambda: told() == 2, 5, what="the reminder of the time it was moved to")
    finally:
        rig.probe("Agenda.entries.filter(e => e.title === %r).forEach(e => Agenda.remove(e.id))" % title)
        _shut(rig)
    _errors(rig, mark)


def check_reminders_are_said_one_by_one(rig):
    """The line over the reminder keys says each one lit with its own
    "ahead", and so does the entry's row; none of it is cut off with every
    key lit, at text size 1 and at 1.35."""
    _empty(rig)
    rig.wait_probe("Agenda.loaded", True)
    mark = rig.mark()
    title = "Rig refuelling"
    every = "Remind 1d ahead, 1h ahead, 10 min ahead and on time"
    got = rig.probe("[[], [0], [10], [1440, 60], [1440, 60, 0], [1440, 60, 10, 0]].map(l => Agenda.leadsSaid(l).replace(/\\u00a0/g, ' '))")
    assert got == ["No reminder", "Remind on time", "Remind 10 min ahead", "Remind 1d ahead and 1h ahead",
                   "Remind 1d ahead, 1h ahead and on time", every], got
    # [its words, cut off, wider than its room, where its foot is in the
    # window, and where what comes under it begins]
    whole = """(function(t, under) { const at = i => i.mapToItem(null, 0, 0).y;
        return [t.text.replace(/\\u00a0/g, ' '), t.truncated, t.contentWidth > t.width + 0.5, t.contentHeight > t.height + 0.5, at(t) + t.height, under(t, at)]; })(%s, %s)"""
    try:
        rig.probe("Agenda.add({title: %r, date: '2027-06-09', time: '14:30', end: '15:45', repeat: 'monthly', remind: [0, 10, 60, 1440]})" % title)
        rig.probe("Agenda.show('2027-06-09')")
        _up(rig)
        rig.wait_probe(SEL, "2027-06-09")
        for scale in (1, 1.35):
            rig.write_config({"appearance": {"fontScale": scale}})
            rig.wait_probe("Config.appearance.fontScale", scale)
            rig.settle(0.5)
            entry = rig.probe(whole % ("root.find(Agenda.pane, 'objectName', 'entrySaid')", "(t, at) => at(t.parent) + t.parent.height"))
            assert entry[0].endswith(every) and entry[1:4] == [False, False, False] and entry[4] <= entry[5], (scale, entry)
            rig.probe("Agenda.pane.begin(Agenda.entries.find(e => e.title === %r).id)" % title)
            rig.wait_probe("Agenda.pane.remind.length", 4)
            rig.settle(0.3)
            said = rig.probe(whole % ("root.find(Agenda.pane, 'objectName', 'remindSaid')", "(t, at) => at(root.find(Agenda.pane, 'objectName', 'remind-0'))"))
            assert said[0] == every and said[1:4] == [False, False, False] and said[4] <= said[5], (scale, said)
            rig.shot("calendar-reminders-%s" % scale)
            rig.probe("Agenda.pane.cancel()")
    finally:
        rig.write_config({"appearance": {"fontScale": 1}})
        rig.probe("Agenda.entries.filter(e => e.title === %r).forEach(e => Agenda.remove(e.id))" % title)
        _shut(rig)
    _errors(rig, mark)


def check_notes_and_files_on_an_entry(rig):
    """An entry's notes key turns the side to its notes, kept as they are
    typed (lines and all, and as the window shuts), and its files: a copy
    of one picked, taken off with the entry into the trash. The list marks
    an entry that has either; the form's key saves a new entry and goes
    on to its notes. An entry from before there were any loads as it was,
    a repeating one has them each time, a subscribed one has no key."""
    _empty(rig)
    rig.wait_probe("Agenda.loaded", True)
    rig.probe("Agenda.add({title: 'x', date: '2027-01-01'})")
    rig.wait_for(lambda: rig.read_state("calendar.json") is not None, what="the calendar's file")
    ics = os.path.join(rig.home, "feed.ics")
    with open(ics, "w") as f:
        f.write("BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nUID:f1\r\nSUMMARY:From a feed\r\nDTSTART;VALUE=DATE:20270609\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n")
    paper = os.path.join(rig.home, "forms.pdf")
    with open(paper, "w") as f:
        f.write("%PDF-1.4 forms")
    old = [{"id": "e1", "title": "Dentist", "date": "2027-06-09", "time": "14:30", "repeat": "weekly", "remind": -1, "after": 0, "fired": 0},
           {"id": "e2", "title": "Plain", "date": "2027-06-09", "time": "", "repeat": "none", "remind": -1, "after": 0, "fired": 0,
            "files": ["../calendar.json"]}]

    def taken():
        rig.write_state("calendar.json", {"entries": old})
        try:
            rig.wait_probe("Agenda.entries.map(e => [e.id, e.notes, e.files])", [["e1", "", []], ["e2", "", []]], 1.5)
        except RigError:
            return False
        return True

    rig.wait_for(taken, 20, what="the shell to read the calendar's file")
    rig.write_config({"calendar": {"subscriptions": [{"name": "Feed", "url": ics}]}})
    mark = rig.mark()
    item = "root.find(Agenda.pane, 'objectName', '%s')"
    entry = lambda i: [e for e in rig.read_state("calendar.json")["entries"] if e["id"] == i][0]  # noqa: E731
    # what the list has of each entry: [title, a notes key, its LED alight]
    rows = r"""(function(top) {
        const out = [];
        const walk = i => { if (i.modelData?.title !== undefined && i.pointed !== undefined) {
                const key = root.find(i, 'objectName', 'entryNotes');
                out.push([i.modelData.title, !!key?.visible, !!key?.ledLit]);
            } else for (const k of i.children || []) walk(k); };
        walk(top);
        return out;
    })(Agenda.pane)"""

    def at(name):
        rig.wait_probe("%s?.visible ?? false" % (item % name), True, 5)
        rig.settle(0.3)
        x, y = rig.spot("objectName", name, top="Agenda.pane")
        wx, wy = _titled(rig)[0]["rect"][:2]
        return wx + x, wy + y

    try:
        rig.probe("Agenda.show('2027-06-09')")
        _up(rig)
        rig.wait_probe(rows, [["From a feed", False, False], ["Plain", True, False], ["Dentist", True, False]], 15)
        _keys(rig)
        rig.probe("Agenda.pane.openNotes('e1')")
        rig.click(*at("entryNotesIn"))
        rig.type("bring the forms")
        rig.key("Return")
        rig.type("ask about the crown")
        # (nothing pressed to keep them)
        rig.wait_for(lambda: entry("e1")["notes"] == "bring the forms\nask about the crown", 8, what="the notes in calendar.json")
        rig.click(*at("entryAttach"))
        rig.wait_probe("FilePicker.requests.map(r => [r.mode, r.title])", [["many", "Attach to: Dentist"]])
        rig.probe("FilePicker.requests[0].take([%s], false, [])" % json.dumps(paper))
        rig.wait_for(lambda: len(entry("e1")["files"]) == 1, what="the file on the entry")
        kept = rig.state_path("calendar-files/" + entry("e1")["files"][0])
        os.remove(paper)
        with open(kept) as f:
            assert f.read() == "%PDF-1.4 forms"
        rig.wait_probe("%s.count" % (item % "entryFiles"), 1)
        # (what brings it back with the window after a restart)
        assert rig.probe("(function(p) { const c = p.leaves(); p.endNotes(); const shut = p.noting; p.takes(c); return [shut, p.noting]; })(Agenda.pane)") == ["", "e1"]
        rig.click(*at("entryNotesDone"))
        # a week on it is the same entry
        for day in ("2027-06-09", "2027-06-16"):
            rig.probe("Agenda.show(%r)" % day)
            rig.wait_for(lambda: rig.probe(rows)[-1] == ["Dentist", True, True], what="the mark on " + day)
        # changed in the form, it keeps them
        rig.probe("(Agenda.pane.begin('e1'), Agenda.pane.commit(), 1)")
        assert entry("e1")["notes"].startswith("bring") and len(entry("e1")["files"]) == 1
        # a new entry, straight on to its notes, and the window shut on them
        _keys(rig)
        rig.key_until("n", lambda: rig.probe("Agenda.pane.editing") == "new", what="the form for a new entry")
        rig.key("ctrl+a")
        rig.type("Outage")
        rig.click(*at("formNotes"))
        rig.wait_probe("Agenda.pane.noted?.title ?? null", "Outage")
        rig.type("valve list")
        _shut(rig)
        rig.wait_for(lambda: [e["notes"] for e in rig.read_state("calendar.json")["entries"] if e["title"] == "Outage"] == ["valve list"],
                     what="the notes typed as the window shut")
        # as small as it goes, a row of files leaves the notes their half
        rig.probe("""(function(k) {
            const id = Agenda.entries.find(e => e.title === 'Outage').id;
            Agenda.update(id, {files: ['a/1.pdf', 'b/2.pdf', 'c/3.pdf', 'd/4.pdf', 'e/5.pdf']});
            k.openW = 1;
            k.openH = 1;
            return true;
        })(Windows.keeper('calendar'))""")
        rig.probe("Agenda.show('2027-06-09')")
        _up(rig)
        rig.probe("(Agenda.pane.openNotes(Agenda.entries.find(e => e.title === 'Outage').id), 1)")
        at("entryNotesIn")
        half = "(n => [n.parent.parent.parent.height, %s.height, n.font.pixelSize])(%s)" % (item % "entryFiles", item % "entryNotesIn")
        notes, files, px = rig.probe(half)
        assert notes >= files > px and notes > 2 * px, (notes, files, px)
        # deleted, its file goes to the trash
        rig.probe("Agenda.remove('e1')")
        trash = os.path.join(rig.dir, "data", "Trash", "files", "forms.pdf")
        rig.wait_for(lambda: os.path.exists(trash) and not os.path.exists(kept), what="its file in the trash")
    finally:
        rig.write_config({"calendar": {"subscriptions": []}})
        rig.probe("Agenda.entries.forEach(e => Agenda.remove(e.id))")
        _shut(rig)
    _errors(rig, mark)


def check_turned_off_it_does_not_open(rig):
    """calendar.enabled false: an open window shuts, there is no key on
    the rack, and its IPC and the callers open nothing; on again, it
    stays shut until it is asked for."""
    _empty(rig)
    mark = rig.mark()
    try:
        rig.ipc("calendar", "open")
        _up(rig)
        rig.write_config({"calendar": {"enabled": False}})
        rig.wait_for(lambda: not _titled(rig), 10, what="the window to shut")
        rig.wait_probe("Config.calendar.enabled", False, 10)
        assert "calendar" not in rig.probe("root.panel('apps', '').rack.available.map(a => a.key)")
        rig.ipc("calendar", "open")
        rig.ipc("calendar", "toggle")
        rig.ipc("tools", "run", "calendar")
        rig.probe("Agenda.show('2027-03-14')")
        rig.settle(1.0)
        assert rig.probe(STATE) is False and not _titled(rig), rig.windows()
        rig.write_config({"calendar": {"enabled": True}})
        rig.wait_probe("Config.calendar.enabled", True, 10)
        rig.settle(0.5)
        assert rig.probe(STATE) is False and not _titled(rig), rig.windows()
        rig.ipc("calendar", "toggle")
        _up(rig)
    finally:
        rig.write_config({"calendar": {"enabled": True}})
        _shut(rig)
    _errors(rig, mark)


# counts a month's changes of day (the first item of that objectName and
# the signals of it given); `n` read back through root.made
def _count_changes(rig, name, item, signals):
    qml = "import QtQuick\nQtObject {\n objectName: %s\n property int n: 0\n property var c: Connections {\n  target: root.find(null, 'objectName', %s)\n%s }\n}" % (
        json.dumps(name), json.dumps(item), "".join("  function %s() { n++; }\n" % s for s in signals))
    rig.probe("(function(){ root.make(%s); return true; })()" % json.dumps(qml))
    return "root.made.find(o => o.objectName === %s).n" % json.dumps(name)


def _month_still(rig, name, item, signals):
    """The month shown stands still between midnights: its day and the
    dates made from it change not once in a few seconds (it was redone
    every second off Time.now)."""
    rig.wait_probe("root.find(null, 'objectName', %s) !== null" % json.dumps(item), True, 10)
    n = _count_changes(rig, name, item, signals)
    time.sleep(3.5)
    got = rig.probe(n)
    assert got == 0, ("the month was redone %d times in 3.5 s" % got)


def check_dashboard_month_redone_only_by_the_day(rig):
    rig.ipc("dashboard", "open", "dashboard")
    try:
        rig.wait_plate("dashboard", True, 5)
        _month_still(rig, "dashCalCount", "dashCal", ["onTodayChanged", "onFirstChanged", "onDaysChanged"])
    finally:
        rig.ipc("dashboard", "close")
        rig.wait_plate("dashboard", False, 5)


def check_clock_month_redone_only_by_the_day(rig):
    rig.ipc("bar", "open", "clock")
    try:
        rig.wait_plate("clock", True, 5)
        _month_still(rig, "clockCalCount", "clockCal", ["onTodayChanged", "onShownChanged", "onMarksChanged"])
    finally:
        rig.ipc("bar", "close")
        rig.wait_for(lambda: rig.plates()["current"] == "", 10, what="the bar's panel to close")
