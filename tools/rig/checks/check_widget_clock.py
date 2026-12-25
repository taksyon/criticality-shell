# tools/rig/checks/check_widget_clock.py
"""MASTER CLOCK, the desk widget of the time and the date
(modules/widgets/MasterClock.qml).

It has its name on it and is drawn in its one outline in every state; it
tells the shell's clock's time in leaning digits, the hours in the middle
of the left shard and the minutes in the middle of the right one, with the
seconds, the date and the ISO week date; it counts to twelve with AM and
PM as the bar's clock does; the seconds' line grows down the fault's scale
and starts again with the minute; nothing but the digits and the colon is
red; under the lamp test every segment is lit; a click on the date opens
the shift calendar on the day the tab names, one on the seconds the timer,
and the rest of the glass is body; the pointer on the date names the
calendar's next entry and the wheel turns to the ones after it; unseen, it
reads and draws nothing, and seen it draws once a second; with the ambient
tick stopped a reading is shown at once; with the calendar or the timer
turned off its tab is bare body; on the hour the minutes tear once, inside
the outline; a clock with no time shows dashes; put away and out again it
reads the shell's clock afresh; and the type grows inside the outline."""

import os
import time

import widgets

RIG = dict(widgets.RIG)

KEY = "clock"
WIN = widgets.win(KEY)
# where the pictures of a failure are kept
SHOTS = os.path.join(os.environ.get("TMPDIR", "/tmp"), "crit-rig-widgets")
# a spot of bare desktop for the pointer to rest on, and one for the widget
REST = (1500, 900)
AT = (700, 300)

# the design's outline, in design px: the left shard with the date's tab
# under it, the bridge, the right shard with the seconds' tab on it
OUTLINE = [[50, 0], [241.5, 0], [215.5, 104], [231.5, 104], [248.5, 36], [290, 36], [297, 8], [417, 8], [410, 36], [440, 36],
           [390, 236], [198.5, 236], [224.5, 132], [208.5, 132], [191.5, 200], [150, 200], [143, 228], [23, 228], [30, 200], [0, 200]]
# the middle of each shard, and the slope they lean at
HOURS_AT, MINUTES_AT = (120.75, 100), (319.25, 136)
LEAN = 0.25

# The moment the checks give the clock: 21:47:36 on Thursday 29 February
# 2024, in ISO week 9. One of the past, so that its day is never the day a
# check is run on: what is shown is the clock's own day, not the shell's.
MOMENT = (2024, 2, 29, 21, 47, 36)
DAY = MOMENT[:3]
WEEK = "2024-W09-4"
# a day after it, for an entry of the calendar: Monday 4 March
LATER = (2024, 3, 4)
# what the glass shows, as the widget last read it
SHOWN = "[w.hours, w.minutes, w.seconds, w.meridiem, w.day, w.week, w.beat, w.testing]"
# of a word (`i`): it is whole, and no wider than the room it has
FITS = "i.contentWidth <= i.width + 0.5 && !i.truncated"
# the Tear over the minutes (out of sight between its runs, so the probe's
# own find passes it by)
TEAR = ("(function walk(i) { if (i.objectName === 'tear') return i; for (let n = 0; n < i.children.length; n++) { const f = walk(i.children[n]); if (f) return f; } "
        "return null; })(%s.contentItem)" % WIN)


def _moment(year, month, day, hour=0, minute=0, second=0):
    """A moment as the probe's JavaScript makes one (its months from 0)."""
    return "new Date(%d, %d, %d, %d, %d, %d)" % (year, month - 1, day, hour, minute, second)


def _shown(rig):
    return rig.probe("(function(w) { return %s; })(%s)" % (SHOWN, WIN))


def _words(rig, year, month, day, month_too=True):
    """A day as the tab writes it (THU 29 FEB), or the day of an entry (MON
    4), in the words of the shell's locale: in a rig, that of who runs it."""
    name, of = rig.probe("(d => [Qt.locale().dayName(d.getDay(), Locale.ShortFormat), Qt.locale().monthName(d.getMonth(), Locale.ShortFormat)])(%s)"
                         % _moment(year, month, day))
    return ("%s %02d %s" % (name, day, of) if month_too else "%s %d" % (name, day)).upper()


def _give(rig, *moment):
    """Give the clock a moment of the rig's own (from then on it reads the
    shell's clock no more): what the glass shows as the same call ends."""
    return rig.probe("(function(w) { w.now = %s; return %s; })(%s)" % (_moment(*moment), SHOWN, WIN))


def _entries(rig, *entries):
    """Give the clock the calendar's next entries: (title, time, (year,
    month, day)) each, "" for one that takes all day."""
    made = ", ".join("{ entry: { title: %r, time: %r }, date: %s }" % (title, time, _moment(*day)) for title, time, day in entries)
    rig.probe("(function(w) { w.upcoming = [%s]; return w.upcoming.length; })(%s)" % (made, WIN))


def _item(rig, name, expr):
    """An expression of the widget's item of that objectName, `i` in it."""
    return rig.probe("(function(i) { return %s; })(root.find(%s.contentItem, 'objectName', '%s'))" % (expr, WIN, name))


def _region(rig, name):
    """Where on the screen the widget's item of that objectName is."""
    x, y, w, h = _item(rig, name, "(p => [p.x, p.y, i.width, i.height])(i.mapToItem(null, 0, 0))")
    box = widgets.box(rig, KEY)
    return (round(box[0] + x), round(box[1] + y), round(w), round(h))


def _lit(p):
    """A px of a lit segment (Colours.displayAccent)."""
    return p[0] > 200 and p[1] < 110 and p[2] < 110


def _red(p):
    """A px that is red at all, lit or its glow."""
    return p[0] > 90 and p[1] < p[0] * 0.5 and p[2] < p[0] * 0.5


def _amber(p):
    """A px of the seconds' light (Colours.displayHazard)."""
    return p[0] > 180 and 105 < p[1] < 225 and p[2] < 130 and p[0] > p[1] + 30


def _mark(rig, second):
    """The px in the middle of the scale's mark at that second."""
    return rig.pixel(*widgets.spot(rig, KEY, "objectName", "mark-%d" % second))


def _line_lit(rig, second):
    """Whether the seconds' line is lit at that second, one between two
    marks (a leaning hairline is spread over two px: the brightest counts)."""
    x, y = rig.probe("(p => [p.x, p.y])(%s.bank(%s))" % (WIN, second))
    box = widgets.box(rig, KEY)
    return rig.image((round(box[0] + x) - 2, round(box[1] + y) - 1, 5, 3)).count_if(lambda p: p[0] > 140 and p[0] > p[1] * 1.15 and p[1] > p[2] * 1.5) > 0


def _pane_lined(rig, tab):
    """Whether the line round a tab's pane is lit: a px of it where it
    closes across the tab's mouth, inside the shard."""
    p = rig.pixel(*widgets.design(rig, KEY, *{"date": (90, 194.5), "seconds": (350, 41.5)}[tab]))
    assert max(p) < 60 or min(p) > 100, "the line of the %s tab is neither lit nor dark: %s" % (tab, p)
    return min(p) > 100


def _in_its_outline(rig, what):
    """The shape is one the plugin would take, and the picture is the
    outline's: the wallpaper round it and none of it inside."""
    assert widgets.spec_problems(widgets.spec(rig, KEY)) == [], "%s: %s" % (what, widgets.spec_problems(widgets.spec(rig, KEY)))
    rig.wait_still(widgets.box(rig, KEY))
    wrong = widgets.picture_problems(rig, KEY, name=os.path.join(SHOTS, "wrong-clock-%s.png" % what.replace(" ", "-")))
    assert not wrong, "%s (picture in %s): %s" % (what, SHOTS, wrong[:6])


def _count(rig, signal, of=""):
    """A counter, made in the shell, of a signal of the widget's window (or
    of what `of` reaches from it), until _uncount: the probe of its count."""
    name = "clock-count-%d" % len(rig.probe("root.made.map(o => o.objectName)"))
    rig.probe("root.make('import QtQuick\\nimport qs.services\\nConnections { objectName: \"%s\"; property int count: 0; "
              "target: Widgets.window(\"%s\")%s ?? null; function on%s() { count += 1; } }').objectName" % (name, KEY, of, signal))
    return "root.made.find(o => o.objectName === '%s').count" % name


def _uncount(rig):
    rig.probe("(function(mine) { root.made = root.made.filter(o => !mine.includes(o)); mine.forEach(o => o.destroy()); return mine.length; })"
              "(root.made.filter(o => o.objectName.startsWith('clock-count-')))")


def _calendar(rig):
    return [w for w in rig.windows() if w["title"] == "Shift calendar"]


def check_it_says_its_name(rig):
    """Out, the widget has its name on its body, and its one piece is the
    design's outline: a shape the plugin would take, with nothing drawn
    outside it and no desktop showing through it, whatever it shows (the
    time, twelve hours, the lamp test, no time, an entry of the calendar)."""
    mark = rig.mark()
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        legend = rig.probe(WIN + ".legend")
        assert legend == "MASTER CLOCK", legend
        assert widgets.spot(rig, KEY, "text", legend), "%r is not on the widget" % legend
        assert rig.probe(WIN + ".pieces.map(p => p.points)") == [OUTLINE], "the outline is not the design's"
        assert rig.probe("[%s.designWidth, %s.designHeight]" % (WIN, WIN)) == [440, 236]
        spec = widgets.spec(rig, KEY)
        _give(rig, *MOMENT)
        _in_its_outline(rig, "the time")
        rig.probe(WIN + ".twentyFour = false")
        _in_its_outline(rig, "twelve hours")
        rig.probe(WIN + ".lampTest = true")
        _in_its_outline(rig, "the lamp test")
        rig.probe(WIN + ".lampTest = false")
        rig.probe(WIN + ".now = new Date(NaN)")
        _in_its_outline(rig, "no time")
        _give(rig, *MOMENT)
        _entries(rig, ("Refuelling outage, the whole of the east hall", "09:30", LATER))
        rig.move(*widgets.spot(rig, KEY, "objectName", "dateKey"))
        rig.wait_probe(WIN + ".named !== null", True, 5)
        _in_its_outline(rig, "an entry named")
        assert widgets.spec(rig, KEY) == spec, "the outline changed with what the clock shows"
        rig.move(*REST)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_it_tells_the_time(rig):
    """It reads the shell's clock. Given a moment, the hours, the minutes
    and the seconds are those of it, in digits that lean as the fault does,
    the hours in the middle of the left shard and the minutes in the middle
    of the right one; the date is on its tab and the ISO week date at the
    foot (its year its Thursday's); more is lit for 08:08 than for 11:11."""
    mark = rig.mark()
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        # as it comes out it shows the shell's own time
        rig.wait_for(lambda: rig.probe("(function(w) { return [w.hours, w.minutes, w.day]; })(%s)" % WIN)
                     == rig.probe("[Time.hours, Time.minutes, Time.format('ddd dd MMM').toUpperCase()]"), 5, what="the shell's time on the clock")
        assert rig.probe(WIN + ".twentyFour") is True
        day = _words(rig, *DAY)
        assert _give(rig, *MOMENT) == ["21", "47", "36", "", day, WEEK, 36, False], "%s, on %s" % (_shown(rig), day)
        assert [widgets.read(rig, KEY, n) for n in ("hours", "minutes", "seconds", "date", "week")] == ["21", "47", "36", day, WEEK]
        assert widgets.read(rig, KEY, "meridiem") == "SEC", "the seconds' legend is %r" % widgets.read(rig, KEY, "meridiem")
        assert _give(rig, 2027, 1, 1, 0, 5, 9)[:6] == ["00", "05", "09", "", _words(rig, 2027, 1, 1), "2026-W53-5"], _shown(rig)
        for date, week in (((2026, 12, 25), "2026-W52-5"), ((2026, 1, 1), "2026-W01-4"), ((2024, 12, 30), "2025-W01-1"), ((2021, 1, 3), "2020-W53-7"), ((2026, 3, 29), "2026-W13-7")):
            assert _give(rig, *date)[5] == week, "%s is %s, not %s" % (date, _shown(rig)[5], week)
        # the digits lean as the fault does, in the middle of their shards
        unit, unit_y = rig.probe("[%s.unit, %s.unitY]" % (WIN, WIN))
        for name, (x, y) in (("hours", HOURS_AT), ("minutes", MINUTES_AT)):
            assert _item(rig, name, "i.skew") == LEAN == rig.probe(WIN + ".lean"), "the %s lean at %s" % (name, _item(rig, name, "i.skew"))
            cx, cy = _item(rig, name, "(p => [p.x, p.y])(i.mapToItem(null, i.width / 2, i.height / 2))")
            assert abs(cx - x * unit) <= 1 and abs(cy - y * unit_y) <= 1, "the %s stand at %s, %s: the middle of their shard is %s, %s" % (name, cx, cy, x * unit, y * unit_y)
        # drawn: red on the shards, amber on the seconds' tab
        _give(rig, *DAY, 11, 11, 11)
        rig.wait_still(widgets.box(rig, KEY))
        ones = [rig.image(_region(rig, n)).count_if(_lit) for n in ("hours", "minutes")]
        assert rig.image(_region(rig, "seconds")).count_if(_amber) > 20, "the seconds are not lit"
        _give(rig, *DAY, 8, 8, 8)
        rig.wait_still(widgets.box(rig, KEY))
        eights = [rig.image(_region(rig, n)).count_if(_lit) for n in ("hours", "minutes")]
        assert min(ones) > 800 and all(e > o * 2.2 for e, o in zip(eights, ones)), "lit px for 11:11 %s, for 08:08 %s" % (ones, eights)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_it_counts_to_twelve(rig):
    """With the bar's clock set to twelve hours the widget counts so too:
    the hours of the shell's own clock, 12 at midnight and at noon, and AM
    or PM lit where the seconds' legend stood, which is back at 24."""
    mark = rig.mark()
    hazard = "Qt.colorEqual(i.color, Colours.displayHazard)"
    try:
        with widgets.out(rig, KEY, at=AT):
            rig.move(*REST)
            rig.write_config({"bar": {"clock": {"twentyFourHour": False}}})
            rig.wait_probe(WIN + ".twentyFour", False, 10)
            rig.wait_for(lambda: rig.probe("(function(w) { return [w.hours, w.meridiem]; })(%s)" % WIN) == rig.probe("[Time.hours, Time.amPm]"), 5,
                         what="the shell's twelve hours on the clock")
            for (hour, minute), want in (((21, 47), ("09", "PM")), ((0, 5), ("12", "AM")), ((12, 0), ("12", "PM")), ((9, 30), ("09", "AM"))):
                shown = _give(rig, *DAY, hour, minute, 36)
                assert (shown[0], shown[3]) == want and shown[1] == "%02d" % minute, "%02d:%02d is shown as %s" % (hour, minute, shown)
                assert widgets.read(rig, KEY, "meridiem") == want[1] and widgets.read(rig, KEY, "hours") == want[0]
            # (a word's colour is eased to: components/Txt.qml)
            rig.wait_for(lambda: _item(rig, "meridiem", hazard), 5, what="AM and PM lit amber")
            rig.wait_still(widgets.box(rig, KEY))
            assert rig.image(_region(rig, "meridiem")).count_if(_amber) > 8, "no amber where AM stands"
            assert widgets.read(rig, KEY, "seconds") == "36", "with AM and PM on the tab the seconds are gone"
            # an entry's time is written as the clock counts, closed up to fit
            late = rig.probe("Agenda.showTime('22:15')").upper()
            _entries(rig, ("Shift handover", "22:15", (2024, 3, 13)))
            rig.move(*widgets.spot(rig, KEY, "objectName", "dateKey"))
            rig.wait_for(lambda: widgets.read(rig, KEY, "date") == _words(rig, 2024, 3, 13, month_too=False) + " " + late, 5, what="the entry's time")
            assert late != "22:15" and _item(rig, "date", FITS) is True, "%s does not fit the tab" % widgets.read(rig, KEY, "date")
            assert _item(rig, "date", "i.fontInfo.pixelSize") == rig.probe("Tokens.font.tiny"), "the entry's day is set smaller, with room for it closed up"
            rig.move(*REST)
            rig.write_config({"bar": {"clock": {"twentyFourHour": True}}})
            rig.wait_probe(WIN + ".twentyFour", True, 10)
            assert _shown(rig)[:4] == ["09", "30", "36", ""], _shown(rig)
            assert widgets.read(rig, KEY, "meridiem") == "SEC"
            rig.wait_for(lambda: not _item(rig, "meridiem", hazard), 5, what="the seconds' legend in its own colour again")
    finally:
        rig.write_config({"bar": {"clock": {"twentyFourHour": True}}})
        rig.move(*REST)
    rig.wait_probe("Time.twentyFour", True, 10)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_the_seconds_line_grows_down_the_fault(rig):
    """The seconds' line has grown by the share of the minute gone: nothing
    at :00, to the scale's mark of a second once that second is reached
    and no further, and it starts again with the next minute. A mark is
    lit from its second on."""
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        assert _give(rig, *DAY, 21, 47, 0)[6] == 0
        rig.wait_still(widgets.box(rig, KEY))
        assert widgets.read(rig, KEY, "sweep", "grown") is None, "at :00 the line is drawn"
        assert not [s for s in range(5, 60, 5) if _amber(_mark(rig, s))], "at :00 a mark is lit"
        assert not _line_lit(rig, 2.5), "at :00 the bank is lit"
        for second in (14, 15, 36, 59):
            assert _give(rig, *DAY, 21, 47, second)[6] == second
            assert abs(_item(rig, "sweep", "i.grown") - second / 60.0) < 1e-9, "at :%02d the line has grown by %s" % (second, _item(rig, "sweep", "i.grown"))
            # its foot is level with where that second is on the scale
            foot = _item(rig, "sweep", "[i.foot.x, i.foot.y]")
            want = rig.probe("(p => [p.x, p.y])(%s.bank(%d))" % (WIN, second))
            assert max(abs(a - b) for a, b in zip(foot, want)) < 1e-6, "at :%02d the line ends at %s, the scale has that second at %s" % (second, foot, want)
            rig.wait_still(widgets.box(rig, KEY))
            lit = [s for s in range(5, 60, 5) if _amber(_mark(rig, s))]
            assert lit == [s for s in range(5, 60, 5) if s <= second], "at :%02d the marks lit are %s" % (second, lit)
            # drawn: lit above its foot, dark below it
            assert _line_lit(rig, 2.5) and _line_lit(rig, second - 2.5), "at :%02d the line is not lit down to its foot" % second
            assert second > 55 or not _line_lit(rig, second + 2.5), "at :%02d the line is lit past its foot" % second
        # the scale runs down the bank: lower and, by the lean, further left
        at = [rig.probe("(p => [p.x, p.y])(%s.bank(%d))" % (WIN, s)) for s in (0, 30, 60)]
        assert at[0][1] < at[1][1] < at[2][1] and abs((at[0][0] - at[2][0]) / (at[2][1] - at[0][1]) - LEAN) < 0.01, at
        assert _give(rig, *DAY, 21, 48, 0)[6] == 0
        assert widgets.read(rig, KEY, "sweep", "grown") is None, "the line did not start again with the minute"


def check_the_red_is_the_digits_alone(rig):
    """Whatever is red on the glass is a digit's or the colon's: the edge,
    the names, the seconds, their scale and the date have none of it,
    under the lamp test either."""
    with widgets.out(rig, KEY, at=AT) as box:
        rig.move(*REST)
        _give(rig, *MOMENT)
        unit_y = rig.probe(WIN + ".unitY")
        hours, minutes = ((r[0] - box[0], r[1] - box[1], r[2], r[3]) for r in (_region(rig, "hours"), _region(rig, "minutes")))
        # (the colon is on the bridge, between the two)
        bridge = (hours[0] + hours[2], round(104 * unit_y), minutes[0] - hours[0] - hours[2], round(28 * unit_y))
        for test in ("false", "true"):
            rig.probe("%s.lampTest = %s" % (WIN, test))
            img = rig.wait_still(box)
            reds = [img.crop(*r).count_if(_red) for r in (hours, minutes, bridge)]
            assert min(reds[:2]) > 800 and reds[2] > 40, "the digits and the colon are not red: %s px" % reds
            assert img.count_if(_red) == sum(reds), "%d px are red that are no digit's and not the colon's" % (img.count_if(_red) - sum(reds))


def check_lamp_test_lights_every_segment(rig):
    """While the annunciator's lamp test is held the clock reads 88 88 and
    88 seconds, the seconds' line is whole and every mark of its scale is
    lit; let go, it tells the time again."""
    mark = rig.mark()
    try:
        with widgets.out(rig, KEY, at=AT):
            rig.move(*REST)
            _give(rig, *DAY, 11, 11, 11)
            rig.wait_still(widgets.box(rig, KEY))
            before = rig.image(_region(rig, "hours")).count_if(_lit)
            rig.probe("Alarms.lampTest = true")
            rig.wait_probe(WIN + ".testing", True, 5)
            assert [widgets.read(rig, KEY, n) for n in ("hours", "minutes", "seconds")] == ["88", "88", "88"]
            assert _item(rig, "sweep", "i.grown") == 1
            rig.wait_still(widgets.box(rig, KEY))
            assert all(_amber(_mark(rig, s)) for s in range(5, 60, 5)), "a mark of the scale is dark under the lamp test"
            assert _line_lit(rig, 57.5), "the seconds' line is not whole under the lamp test"
            assert rig.image(_region(rig, "hours")).count_if(_lit) > before * 2.2, "the hours are not all lit"
            # (what it read is kept under the test, and shown after it)
            assert _shown(rig)[:3] == ["11", "11", "11"]
            rig.probe("Alarms.lampTest = false")
            rig.wait_probe(WIN + ".testing", False, 5)
            assert [widgets.read(rig, KEY, n) for n in ("hours", "minutes", "seconds")] == ["11", "11", "11"]
            assert abs(_item(rig, "sweep", "i.grown") - 11 / 60.0) < 1e-9
    finally:
        rig.probe("Alarms.lampTest = false")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_the_date_opens_the_calendar(rig):
    """A click on the date's tab opens the shift calendar on the day the
    tab shows: the clock's own day, or the day of the entry it names under
    the pointer. Under the pointer the tab's pane is lined."""
    mark = rig.mark()
    try:
        with widgets.out(rig, KEY, at=AT):
            rig.move(*REST)
            _give(rig, *MOMENT)
            _entries(rig)
            rig.wait_still(widgets.box(rig, KEY))
            assert not _pane_lined(rig, "date"), "the date's pane is lined with no pointer on it"
            key = widgets.spot(rig, KEY, "objectName", "dateKey")
            rig.move(*key)
            rig.wait_for(lambda: _pane_lined(rig, "date"), 5, what="the date's pane lined under the pointer")
            rig.click(*key)
            rig.wait_for(lambda: _calendar(rig), 15, what="the calendar's window")
            rig.wait_probe("Agenda.pane?.selKey ?? null", "%04d-%02d-%02d" % DAY, 10)
            rig.ipc("calendar", "close")
            rig.wait_for(lambda: not _calendar(rig), 10, what="the calendar's window gone")
            # an entry named: its day
            rig.move(*REST)
            _entries(rig, ("Turbine hall walkdown", "09:30", LATER))
            rig.move(*key)
            rig.wait_probe(WIN + ".named !== null", True, 5)
            rig.click(*key)
            rig.wait_for(lambda: _calendar(rig), 15, what="the calendar's window again")
            rig.wait_probe("Agenda.pane?.selKey ?? null", "%04d-%02d-%02d" % LATER, 10)
    finally:
        rig.ipc("calendar", "close")
        rig.move(*REST)
    rig.wait_for(lambda: not _calendar(rig), 10, what="the calendar's window gone")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_the_seconds_open_the_timer(rig):
    """A click on the seconds' tab brings the timer's plate out, on the
    timer. Under the pointer the tab's pane is lined."""
    mark = rig.mark()
    try:
        with widgets.out(rig, KEY, at=AT):
            rig.move(*REST)
            rig.wait_still(widgets.box(rig, KEY))
            assert not _pane_lined(rig, "seconds"), "the seconds' pane is lined with no pointer on it"
            assert rig.plates()["chrono"] is False
            key = widgets.spot(rig, KEY, "objectName", "secondsKey")
            rig.move(*key)
            rig.wait_for(lambda: _pane_lined(rig, "seconds"), 5, what="the seconds' pane lined under the pointer")
            rig.click(*key)
            rig.wait_plate("chrono")
            assert rig.probe("root.panel('chrono', '').mode") == "timer", "the plate came out on %s" % rig.probe("root.panel('chrono', '').mode")
    finally:
        rig.ipc("timer", "close")
        rig.move(*REST)
    rig.wait_plate("chrono", out=False)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_the_rest_of_the_glass_is_body(rig):
    """The two tabs are the only keys, and each key lies inside its tab: a
    click on the digits, the bridge, a name, or the corner of a tab beside
    its key is a tap on the body, which is what the widget is dragged by,
    and opens nothing."""
    with widgets.out(rig, KEY, at=AT) as box:
        rig.move(*REST)
        _give(rig, *MOMENT)
        piece = widgets.outline(rig, KEY)[0]
        for name in ("secondsKey", "dateKey"):
            x, y, w, h = _item(rig, name, "(p => [p.x, p.y, i.width, i.height])(i.mapToItem(null, 0, 0))")
            off = [(cx, cy) for cx in (x + 0.5, x + w - 0.5) for cy in (y + 0.5, y + h - 0.5) if not widgets.inside(piece, cx, cy)]
            assert not off, "%s reaches off the glass at %s" % (name, off)
        taps = _count(rig, "Tapped")
        try:
            # the digits, the colon, the names, and each tab's corner beside its key
            for n, at in enumerate((HOURS_AT, MINUTES_AT, (220, 118), (100, 20), (330, 216), (294, 33), (146, 203))):
                rig.click(*widgets.design(rig, KEY, *at))
                rig.wait_probe(taps, n + 1, 5)
        finally:
            _uncount(rig)
        rig.settle(0.5)
        assert not _calendar(rig) and rig.plates()["chrono"] is False, "a click on the body opened something"
        assert widgets.box(rig, KEY) == box, "a click moved the widget"
        rig.move(*REST)


def check_the_pointer_on_the_date_names_the_next_entry(rig):
    """While the pointer is on the date's tab the tab says when the
    calendar's next entry is (TODAY for one of the clock's own day, the
    time of one that has a time), lit amber, with the entry's title over
    it; off the tab the date is back. With no entry the date stays."""
    amber = "Qt.colorEqual(i.color, Colours.displayHazard)"
    at = lambda t: rig.probe("Agenda.showTime('%s')" % t).upper()
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        _give(rig, *MOMENT)
        key = widgets.spot(rig, KEY, "objectName", "dateKey")
        day = _words(rig, *DAY)
        # (the day the check is run on is not the clock's: no TODAY for it)
        ours = tuple(int(n) for n in rig.probe("Agenda.todayKey").split("-"))
        for entry, when in ((("Turbine hall walkdown", "09:30", LATER), _words(rig, *LATER, month_too=False) + " " + at("09:30")),
                            (("Shift handover", "22:15", DAY), "TODAY " + at("22:15")),
                            (("Refuelling outage", "", (2024, 3, 11)), _words(rig, 2024, 3, 11, month_too=False)),
                            (("Fuel delivery", "", ours), _words(rig, *ours, month_too=False))):
            _entries(rig, entry)
            assert widgets.read(rig, KEY, "date") == day and widgets.read(rig, KEY, "next") is None, "an entry is named with no pointer on the tab"
            rig.move(*key)
            rig.wait_for(lambda: widgets.read(rig, KEY, "date") == when, 5, what="the tab saying %s" % when)
            assert widgets.read(rig, KEY, "next") == entry[0], "over the tab is %r, not the entry's title" % widgets.read(rig, KEY, "next")
            # (a word's colour is eased to: components/Txt.qml)
            rig.wait_for(lambda: _item(rig, "date", amber), 5, what="the entry's day lit amber")
            # (the words fit the tab, and the title its room)
            assert _item(rig, "date", FITS) is True and _item(rig, "next", FITS) is True, "the entry does not fit its room"
            rig.move(*REST)
            rig.wait_for(lambda: widgets.read(rig, KEY, "date") == day, 5, what="the date back on its tab")
            assert widgets.read(rig, KEY, "next") is None
            rig.wait_for(lambda: not _item(rig, "date", amber), 5, what="the date in its own colour again")
        # a title too long for its room is cut short, not drawn past it
        _entries(rig, ("Refuelling outage, the whole of the east hall and the fuel pool", "", LATER))
        rig.move(*key)
        rig.wait_probe(WIN + ".named !== null", True, 5)
        assert _item(rig, "next", "[i.truncated, i.contentWidth <= i.width + 0.5]") == [True, True]
        # nothing in the calendar: the date stays
        rig.move(*REST)
        _entries(rig)
        rig.move(*key)
        rig.settle(0.4)
        assert rig.probe(WIN + ".named") is None and widgets.read(rig, KEY, "date") == day and widgets.read(rig, KEY, "next") is None
        # an entry with no day is none: the date stays, and nothing throws
        mark = rig.mark()
        rig.probe("%s.upcoming = [{ entry: { title: 'x' } }]" % WIN)
        rig.settle(0.4)
        assert widgets.read(rig, KEY, "date") == day and not rig.log_errors(since=mark), rig.log_errors(since=mark)
        rig.move(*REST)


def check_the_wheel_turns_to_later_entries(rig):
    """With the pointer on the date's tab the wheel turns down to the
    entry after the one named, and up again, and stops at the first and
    at the last; off the tab and on it again the next entry is named."""
    entries = (("Shift handover", "22:15", DAY), ("Turbine hall walkdown", "09:30", LATER), ("Refuelling outage", "", (2024, 3, 11)))
    named = lambda: widgets.read(rig, KEY, "next")
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        _give(rig, *MOMENT)
        _entries(rig, *entries)
        key = widgets.spot(rig, KEY, "objectName", "dateKey")
        rig.move(*key)
        rig.wait_for(lambda: named() == entries[0][0], 5, what="the next entry named")
        for turn, want in ((1, 1), (1, 2), (1, 2), (-1, 1), (-1, 0), (-1, 0), (2, 2)):
            rig.wheel(turn)
            rig.wait_for(lambda: named() == entries[want][0], 5, what="%s named after the wheel turned %+d" % (entries[want][0], turn))
            assert rig.probe(WIN + ".ahead") == want, "the wheel turned past the %s entry" % ("last" if want else "first")
        assert widgets.read(rig, KEY, "date") == _words(rig, 2024, 3, 11, month_too=False)
        rig.move(*REST)
        rig.wait_for(lambda: named() is None, 5, what="the date back")
        rig.move(*key)
        rig.wait_for(lambda: named() == entries[0][0], 5, what="the next entry named again")
        rig.move(*REST)


def check_unseen_it_reads_nothing(rig):
    """While a fullscreen window covers its screen the clock is not live:
    a new moment, a change to twelve hours and a lamp test change nothing
    on it. Seen again it shows them at once."""
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        shown = _give(rig, *MOMENT)
        try:
            rig.ctl("fullscreen", 1)
            rig.wait_probe(WIN + ".live", False, 5)
            assert _give(rig, 2024, 3, 1, 9, 5, 7) == shown, "a reading was taken unseen: %s" % _shown(rig)
            rig.probe(WIN + ".twentyFour = false")
            rig.probe(WIN + ".lampTest = true")
            rig.settle(0.6)
            assert _shown(rig) == shown, "a reading was taken unseen: %s" % _shown(rig)
            assert [widgets.read(rig, KEY, n) for n in ("hours", "minutes", "seconds", "date")] == ["21", "47", "36", _words(rig, *DAY)]
        finally:
            rig.ctl("fullscreen", 0)
        rig.wait_probe(WIN + ".live", True, 5)
        seen = ["09", "05", "07", "AM", _words(rig, 2024, 3, 1), "2024-W09-5", 7, True]
        rig.wait_for(lambda: _shown(rig) == seen, 5, what="the last reading shown once it is seen again")
        rig.probe(WIN + ".lampTest = false")
        rig.wait_probe(WIN + ".testing", False, 5)


def check_one_redraw_a_second_and_none_unseen(rig):
    """Left to itself the clock's window draws one frame as each second
    goes by and none between, with the pointer resting on a tab too;
    under a fullscreen window it draws none at all, though the shell's
    clock goes on; seen again it draws the moment it is seen at."""
    def drawn(seconds):
        a, t = rig.probe(frames), time.monotonic()
        rig.settle(seconds)
        return rig.probe(frames) - a, time.monotonic() - t

    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        # (the frames of the window Qt draws, which the shell's own holds)
        frames = _count(rig, "FrameSwapped", "?.contentItem.Window.window")
        try:
            rig.settle(1.2)
            n, took = drawn(4)
            assert abs(n - took) <= 1.5, "%d frames in %.1f s of a clock left to itself" % (n, took)
            rig.move(*widgets.spot(rig, KEY, "objectName", "dateKey"))
            rig.settle(1.2)
            n, took = drawn(3)
            assert abs(n - took) <= 1.5, "%d frames in %.1f s with the pointer on the date" % (n, took)
            rig.move(*REST)
            rig.ctl("fullscreen", 1)
            rig.wait_probe(WIN + ".live", False, 5)
            rig.settle(0.6)
            n, took = drawn(2.5)
            assert n == 0, "%d frames in %.1f s of a clock that is not seen" % (n, took)
            was = rig.probe(frames)
            rig.ctl("fullscreen", 0)
            rig.wait_probe(WIN + ".live", True, 5)
            rig.wait_for(lambda: rig.probe(frames) > was, 3, what="a frame as it is seen again")
            rig.wait_for(lambda: rig.probe(WIN + ".seconds") == rig.probe("Time.seconds"), 3, what="the shell's second on it")
        finally:
            rig.ctl("fullscreen", 0)
            rig.move(*REST)
            _uncount(rig)


def check_with_the_tick_stopped_a_reading_is_shown_at_once(rig):
    """The clock steps with the shell's clock and eases nothing on the
    ambient tick: with that tick stopped (appearance.ambientFps 0) a new
    moment is on the glass, the seconds' line with it, as the call that
    gave it ends."""
    fps = rig.read_config()["appearance"]["ambientFps"]
    assert fps > 0 and rig.probe("Pulse.running") is True, "the ambient tick is stopped to begin with"
    try:
        with widgets.out(rig, KEY, at=AT):
            rig.move(*REST)
            _give(rig, *MOMENT)
            rig.write_config({"appearance": {"ambientFps": 0}})
            rig.wait_probe("Pulse.running", False, 10)
            assert rig.probe(WIN + ".live") is True
            shown = _give(rig, *DAY, 21, 48, 12)
            assert shown[:3] == ["21", "48", "12"] and shown[6] == 12, "with no tick a reading is not shown at once: %s" % shown
            assert [widgets.read(rig, KEY, n) for n in ("minutes", "seconds")] == ["48", "12"] and abs(_item(rig, "sweep", "i.grown") - 0.2) < 1e-9
    finally:
        rig.write_config({"appearance": {"ambientFps": fps}})
    rig.wait_probe("Pulse.running", True, 10)


def check_turned_off_its_tabs_are_bare_body(rig):
    """With the calendar turned off the clock names no entry (though the
    calendar has one) and a click on the date opens nothing: the tab is
    body like the rest, unlit under the pointer, and the click a tap on it.
    The same for the seconds' tab with the timer off. On again, keys again."""
    mark = rig.mark()
    title = "Rig clock entry"
    try:
        with widgets.out(rig, KEY, at=AT):
            rig.move(*REST)
            taps = _count(rig, "Tapped")
            date = widgets.spot(rig, KEY, "objectName", "dateKey")
            seconds = widgets.spot(rig, KEY, "objectName", "secondsKey")
            # (an entry of the calendar's own: the clock reads it there)
            assert rig.probe("Agenda.add({ title: %r, date: Agenda.todayKey, time: '', remind: -1 }) !== ''" % title) is True
            rig.wait_for(lambda: title in rig.probe(WIN + ".upcoming.map(u => u.entry.title)"), 5, what="the calendar's entry read by the clock")
            rig.write_config({"calendar": {"enabled": False}, "timer": {"enabled": False}})
            rig.wait_probe("[Config.calendar.enabled, Config.timer.enabled]", [False, False], 10)
            assert rig.probe(WIN + ".upcoming") == [], "with the calendar off the clock still reads its entries"
            rig.click(*date)
            rig.wait_probe(taps, 1, 5)
            rig.click(*seconds)
            rig.wait_probe(taps, 2, 5)
            rig.settle(0.5)
            assert not _calendar(rig) and rig.plates()["chrono"] is False, "a tab opened what is turned off"
            for tab, key in (("date", date), ("seconds", seconds)):
                rig.move(*key)
                rig.settle(0.4)
                assert not _pane_lined(rig, tab), "the pane of the %s tab is lined though its key is turned off" % tab
            assert rig.probe(WIN + ".named") is None and widgets.read(rig, KEY, "next") is None
            # on again: keys, and no taps
            rig.move(*REST)
            rig.write_config({"calendar": {"enabled": True}, "timer": {"enabled": True}})
            rig.wait_probe("[Config.calendar.enabled, Config.timer.enabled]", [True, True], 10)
            rig.wait_for(lambda: title in rig.probe(WIN + ".upcoming.map(u => u.entry.title)"), 5, what="the calendar's entry read again")
            rig.click(*seconds)
            rig.wait_plate("chrono")
            rig.ipc("timer", "close")
            rig.wait_plate("chrono", out=False)
            rig.click(*date)
            rig.wait_for(lambda: _calendar(rig), 15, what="the calendar's window")
            assert rig.probe(taps) == 2, "a click on a tab that is a key was a tap on the body"
    finally:
        rig.write_config({"calendar": {"enabled": True}, "timer": {"enabled": True}})
        rig.probe("Agenda.entries.filter(e => e.title === %r).forEach(e => Agenda.remove(e.id))" % title)
        _uncount(rig)
        rig.ipc("calendar", "close")
        rig.ipc("timer", "close")
        rig.move(*REST)
    rig.wait_for(lambda: not _calendar(rig), 10, what="the calendar's window gone")
    rig.wait_for(lambda: not [e for e in (rig.read_state("calendar.json", {}) or {}).get("entries", []) if e["title"] == title], 5, what="the rig's entry gone from calendar.json")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_the_hour_tears_the_minutes(rig):
    """As the clock goes from :59 to :00 the minutes' glass tears once;
    not at any other minute, not unseen, and not with animations off.
    While it tears nothing is drawn outside the outline."""
    mark = rig.mark()
    runs = lambda: rig.probe(TEAR + ".runs")
    speed = rig.read_config()["appearance"]["animationSpeed"]
    assert speed > 0
    try:
        with widgets.out(rig, KEY, at=AT):
            rig.move(*REST)
            _give(rig, *DAY, 21, 47, 59)
            n = runs()
            _give(rig, *DAY, 21, 48, 0)
            _give(rig, *DAY, 21, 59, 58)
            _give(rig, *DAY, 21, 59, 59)
            assert runs() == n, "the minutes tore at a minute that is no hour's turn"
            _give(rig, *DAY, 22, 0, 0)
            assert runs() == n + 1, "on the hour the minutes tore %d times" % (runs() - n)
            # what tears is the minutes' block, which lies inside the shard whole
            assert rig.probe("%s.target === root.find(%s.contentItem, 'objectName', 'minutes').parent" % (TEAR, WIN)) is True
            x, y, w, h = rig.probe("(function(i) { const p = i.mapToItem(null, 0, 0); return [p.x, p.y, i.width, i.height]; })(%s.target)" % TEAR)
            piece = widgets.outline(rig, KEY)[0]
            off = [(cx, cy) for cx in (x + 0.5, x + w - 0.5) for cy in (y + 0.5, y + h - 0.5) if not widgets.inside(piece, cx, cy)]
            assert not off, "the block that tears reaches off the glass at %s" % off
            rig.wait_probe(TEAR + ".active", False, 5)
            _give(rig, *DAY, 22, 0, 1)
            assert runs() == n + 1, "the minutes tore again a second past the hour"
            # unseen: nothing, and none owed when it is seen again
            _give(rig, *DAY, 22, 59, 59)
            try:
                rig.ctl("fullscreen", 1)
                rig.wait_probe(WIN + ".live", False, 5)
                _give(rig, *DAY, 23, 0, 0)
                rig.settle(0.3)
                assert runs() == n + 1, "the minutes tore unseen"
            finally:
                rig.ctl("fullscreen", 0)
            rig.wait_probe(WIN + ".live", True, 5)
            rig.wait_probe(WIN + ".hours", "23", 5)
            assert runs() == n + 1, "seen again, the minutes tore for an hour that turned unseen"
            # animations off
            rig.write_config({"appearance": {"animationSpeed": 0}})
            rig.wait_probe("Tokens.anim.speed", 0, 10)
            _give(rig, *DAY, 23, 59, 59)
            _give(rig, 2024, 3, 1, 0, 0, 0)
            assert runs() == n + 1, "the minutes tore with animations off"
            rig.write_config({"appearance": {"animationSpeed": speed}})
            rig.wait_probe("Tokens.anim.speed > 0", True, 10)
            # a long tear, looked at while it runs
            rig.probe(TEAR + ".run(240)")
            for _ in range(3):
                assert rig.probe(TEAR + ".active") is True, "the tear was over before it was looked at"
                wrong = widgets.picture_problems(rig, KEY, name=os.path.join(SHOTS, "wrong-clock-tear.png"))
                assert not wrong, "torn (picture in %s): %s" % (SHOTS, wrong[:6])
            rig.probe(TEAR + ".clear()")
            assert rig.probe(TEAR + ".active") is False
    finally:
        rig.write_config({"appearance": {"animationSpeed": speed}})
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_a_clock_with_no_time_shows_dashes(rig):
    """Given a moment that is none, the clock shows dashes for the hours,
    the minutes, the seconds and the date, no week date and no seconds'
    line; given a moment again, that."""
    mark = rig.mark()
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        _give(rig, *MOMENT)
        rig.probe(WIN + ".now = new Date(NaN)")
        assert _shown(rig) == ["--", "--", "--", "", "--- -- ---", "", 0, False], _shown(rig)
        assert [widgets.read(rig, KEY, n) for n in ("hours", "minutes", "seconds", "date", "week")] == ["--", "--", "--", "--- -- ---", ""]
        assert widgets.read(rig, KEY, "meridiem") == "SEC"
        assert widgets.read(rig, KEY, "sweep", "grown") is None
        rig.wait_still(widgets.box(rig, KEY))
        assert not [s for s in range(5, 60, 5) if _amber(_mark(rig, s))], "a mark is lit on a clock with no time"
        assert _give(rig, *MOMENT)[:3] == ["21", "47", "36"]
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_put_away_and_out_again_it_reads_the_clock_afresh(rig):
    """The clock keeps nothing for itself. Put away and out again it shows
    the shell's own time as it is made, not the moment it was given before,
    counts as the bar's clock does, and goes on with the shell's seconds."""
    mark = rig.mark()
    ours = lambda: rig.probe("[Time.hours, Time.minutes, Time.format('ddd dd MMM').toUpperCase()]")
    with widgets.out(rig, KEY, at=AT):
        _give(rig, 2031, 2, 3, 4, 5, 6)
        rig.probe(WIN + ".twentyFour = false")
        rig.wait_probe(WIN + ".meridiem", "AM", 5)
    assert rig.probe("Widgets.state('clock')") == {}, "the clock keeps %s" % rig.probe("Widgets.state('clock')")
    assert "clock" not in (rig.read_state("widgets.json", {}) or {}).get("state", {})
    assert rig.ipc("widgets", "open", KEY) == KEY + " out"
    try:
        # (asked before its window is on the screen: it comes on with it)
        before = ours()
        first = rig.wait_for(lambda: rig.probe("(function(w) { return w ? [w.hours, w.minutes, w.day] : null; })(%s)" % WIN), 10, what="the window made")
        assert first in (before, ours()), "as it is made the clock shows %s, the shell's time is %s" % (first, ours())
        rig.wait_for(lambda: widgets.box(rig, KEY), 15, what="the clock's window")
        rig.wait_for(lambda: rig.probe("(function(w) { return [w.hours, w.minutes, w.day]; })(%s)" % WIN) == ours(), 5, what="the shell's time on the clock")
        assert rig.probe("(function(w) { return [w.twentyFour, w.meridiem]; })(%s)" % WIN) == [True, ""]
        # and it goes with the shell's clock: a second later, another second
        was = rig.probe(WIN + ".seconds")
        rig.wait_for(lambda: rig.probe(WIN + ".seconds") != was, 5, what="the seconds going")
    finally:
        widgets.put_away(rig, KEY)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_the_type_grows_inside_the_outline(rig):
    """At a text scale of 1.1, where the type grows and the glass does
    not, every word is still inside the outline and the date still fits
    its tab, twelve hours and an entry named included."""
    mark = rig.mark()
    scale = rig.read_config()["appearance"]["fontScale"]
    size = rig.probe("Tokens.font.tiny")
    try:
        with widgets.out(rig, KEY, at=AT) as box:
            rig.move(*REST)
            _give(rig, *MOMENT)
            rig.write_config({"appearance": {"fontScale": 1.1}, "bar": {"clock": {"twentyFourHour": False}}})
            rig.wait_for(lambda: rig.probe("Tokens.font.tiny") > size, 10, what="the type grown")
            assert rig.probe("Tokens.ui") == 1 and widgets.box(rig, KEY) == box, "the glass grew with the type"
            rig.wait_probe(WIN + ".meridiem", "PM", 10)
            _in_its_outline(rig, "larger type")
            # (the longest an entry's day and time are: set smaller here)
            _entries(rig, ("Turbine hall walkdown", "22:15", (2024, 3, 13)))
            rig.move(*widgets.spot(rig, KEY, "objectName", "dateKey"))
            rig.wait_probe(WIN + ".named !== null", True, 5)
            _in_its_outline(rig, "larger type and an entry named")
            assert _item(rig, "date", FITS) is True, "%s does not fit its tab" % widgets.read(rig, KEY, "date")
            assert _item(rig, "date", "i.fontInfo.pixelSize") < rig.probe("Tokens.font.tiny"), "%s fits its tab at full size" % widgets.read(rig, KEY, "date")
            rig.move(*REST)
            rig.wait_probe(WIN + ".named", None, 5)
            assert _item(rig, "date", FITS) is True, "the date does not fit its tab"
            # the week date starts clear of its shard's edge (203.5 px across there)
            left = _item(rig, "week", "i.mapToItem(null, 0, 0).x")
            assert left > 212 * rig.probe(WIN + ".unit"), "the week date starts at %s, on its shard's edge" % left
    finally:
        rig.write_config({"appearance": {"fontScale": scale}, "bar": {"clock": {"twentyFourHour": True}}})
        rig.move(*REST)
    rig.wait_probe("[Tokens.font.tiny, Time.twentyFour]", [size, True], 10)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
