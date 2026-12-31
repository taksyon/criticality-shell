# tools/rig/checks/check_month_swipe.py
"""Two fingers across the touchpad over a calendar's month
(components/SwipeStep.qml): to the left is the next month, to the right the
one before, one month a swipe however long it runs; too short, or a scroll
up and down that wanders, it is none and is passed on to the wheel; a mouse's
sideways wheel is none. On the bar clock's panel
(modules/popouts/CalendarPanel.qml) at the usual text size and a large one,
and in the calendar's window (modules/planner/PlannerPane.qml)."""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from check_files_going import _fingers  # noqa: E402

TITLE = "Shift calendar"
RIG = {"group": "month-swipe", "timeout": 180,
       "sway_config": ['for_window [title="^%s$"] floating enable, border none' % TITLE, "floating_maximum_size -1 x -1"]}

REST = (900, 400)
CAL = "root.find(null, 'objectName', 'clockCal')"
MONTH = CAL + ".monthOffset"
PANE = "Agenda.pane"
# the month the window shows, counted in months
SHOWN = "(%s.year * 12 + %s.month)" % (PANE, PANE)


def _swipes(rig, read, what, swipe):
    """The pointer is over the month: every kind of stroke, and what the
    month (read() gives it as a number) makes of it."""
    def stays(was, why):
        rig.settle(0.3)
        assert read() == was, "%s: %s moved the month by %d" % (what, why, read() - was)

    start = read()
    _fingers(rig, *[(-8, 0)] * 5)
    stays(start, "a short swipe")
    rig.wheel(-6, horizontal=True)
    stays(start, "a mouse's sideways wheel")
    # to the left: the next month, as the fingers are still down
    _fingers(rig, *[(-12, 1)] * 12, lift=False)
    rig.wait_for(lambda: read() == start + 1, 5, what="%s: the next month under a swipe to the left (it is %+d)" % (what, read() - start))
    # and no more of them however far they go on
    _fingers(rig, *[(-20, 0)] * 30)
    stays(start + 1, "the rest of a long swipe")
    # to the right: the one before, twice over
    _fingers(rig, *[(12, 0)] * 12)
    rig.wait_for(lambda: read() == start, 5, what="%s: the month before under a swipe to the right" % what)
    _fingers(rig, *[(20, 0)] * 40)
    rig.wait_for(lambda: read() == start - 1, 5, what="%s: the month before again" % what)
    stays(start - 1, "a long swipe to the right")
    # up and down is passed on, wander as it may, and is none even if it
    # turns sideways. (What the month's own wheel handler then makes of it
    # is not seen here: a WheelHandler left as it comes hears no virtual
    # pointer.)
    _fingers(rig, *[(5, 14)] * 6, lift=False)
    assert rig.probe(swipe + ".owns") == -1, "%s: a scroll down was kept from the wheel (owns %r)" % (what, rig.probe(swipe + ".owns"))
    _fingers(rig, *[(20, 0)] * 12)
    stays(start - 1, "a scroll down that turns sideways")


def check_clock_panel_month_by_a_swipe(rig):
    """The bar clock's panel, at the usual text size and at 1.35."""
    mark = rig.mark()
    try:
        for scale in (1, 1.35):
            rig.write_config({"appearance": {"fontScale": scale}})
            rig.wait_probe("Config.appearance.fontScale", scale, 15)
            rig.move(*REST)
            rig.ipc("bar", "open", "clock")
            rig.wait_for(lambda: rig.plates()["current"] == "clock", 10, what="the clock's panel")
            at = rig.at_rest(lambda: rig.spot("objectName", "clockMonth"), what="the clock panel's month")
            assert at, "no month on the clock's panel"
            rig.move(round(at[0]), round(at[1]))
            rig.settle(0.3)
            assert rig.plates()["current"] == "clock", "the panel went as the pointer came to its month"
            _swipes(rig, lambda: rig.probe(MONTH), "the clock's panel at %s" % scale, "root.find(null, 'objectName', 'clockSwipe')")
            if scale != 1:
                rig.shot("month-swipe-clock")
            rig.ipc("bar", "close")
            rig.wait_for(lambda: rig.plates()["current"] == "", 10, what="the clock's panel to go")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("bar", "close")
        rig.write_config({"appearance": {"fontScale": 1}})
        rig.wait_probe("Config.appearance.fontScale", 1, 15)
        rig.move(*REST)


def check_calendar_window_month_by_a_swipe(rig):
    """The calendar's window: the same, and the picked day goes with it."""
    mark = rig.mark()
    rig.ipc("calendar", "open")
    try:
        rect = rig.wait_for(lambda: [w["rect"] for w in rig.windows() if w["title"] == TITLE], 15, what="the calendar's window")[0]
        rig.wait_probe(PANE + " !== null", True, 5)
        top = "root.find(%s, 'objectName', 'plannerSwipe')" % PANE
        at = rig.at_rest(lambda: rig.probe("root.spot(%s)" % top), what="the window's month")
        assert at, "nothing over the window's month to take a swipe"
        rect = [w["rect"] for w in rig.windows() if w["title"] == TITLE][0]
        rig.move(round(rect[0] + at[0]), round(rect[1] + at[1]))
        rig.settle(0.3)
        _swipes(rig, lambda: rig.probe(SHOWN), "the calendar's window", top)
        # the day picked is one of the month shown
        assert rig.probe("%s.sel.getFullYear() * 12 + %s.sel.getMonth() === %s" % (PANE, PANE, SHOWN)) is True, "the picked day stayed in another month"
        # a day is still clicked through what takes the swipe
        day = "root.find(%s, 'objectName', 'plannerSwipe').parent" % PANE
        spot = rig.spot("text", "15", top=day)
        assert spot, "no 15th on the month"
        rig.click(round(rect[0] + spot[0]), round(rect[1] + spot[1]))
        rig.wait_for(lambda: rig.probe(PANE + ".sel.getDate()") == 15, 5, what="a click on a day to pick it")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("calendar", "close")
        rig.wait_for(lambda: not [w for w in rig.windows() if w["title"] == TITLE], 15, what="the calendar window to go")
        rig.move(*REST)
