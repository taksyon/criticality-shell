# tools/rig/checks/check_shiftlog.py
"""The shift log: notes and their times, the free-form notes page, work
orders with a description that can be changed and scrapped while they
hang, the launcher's search of them, the day's notes in the calendar,
and a shot from the darkroom handed over with the log brought in front
of it."""

import json
import os
import subprocess
import time

from rig import RigError, Skip, on_rig, tool

RIG = {"group": "shiftlog", "timeout": 180, "split": 2}

PANE = "ShiftLog.pane"
# the launcher's command line (as in check_desktop.py)
LAUNCHER_LINE = (900, 728)
REST = (900, 400)


def _orders(rig):
    return rig.probe("ShiftLog.orders.map(o => ({id: o.id, title: o.title, description: o.description, priority: o.priority, open: o.open}))")


def _fresh(rig, orders=(), log=None):
    """The log as given, read by the shell, and the window shut."""
    rig.ipc("shiftlog", "close")
    rig.wait_probe("ShiftLog.loaded", True)
    # (the shell watches the file once there is one: its own first write
    # makes it)
    if rig.read_state("shiftlog.json") is None:
        rig.ipc("shiftlog", "add", "the first note")
        rig.wait_for(lambda: rig.read_state("shiftlog.json") is not None, what="the log's file")
    made = [dict({"id": "o%d" % i, "priority": "normal", "open": True, "created": 1797900000000 + i, "closed": 0, "shots": []}, **o)
            for i, o in enumerate(orders)]
    want = [len(made), len(log or {})]

    # (a change made while the shell is still taking up its watch again
    # after a write of its own is missed: written until it is seen)
    def taken():
        rig.write_state("shiftlog.json", {"log": log or {}, "orders": made})
        try:
            rig.wait_probe("[ShiftLog.orders.length, Object.keys(ShiftLog.log).length]", want, 1.5)
        except RigError:
            return False
        return True

    rig.wait_for(taken, 20, what="the shell to read the log's file")
    rig.probe("ShiftLog.leaf = 'log'")
    # (a picture's error line from an earlier check would go away on its
    # own timer in the middle of this one, and move the cards up)
    rig.probe("ShiftLog.shotError = ''")
    return made


def _still(rig, read, what, timeout=10, hold=0.25):
    """read() once it gives the same thing twice, `hold` seconds apart.
    A place read while something is still moving is wrong by the time it
    is clicked."""
    seen = [None]

    def same():
        now = read()
        if now is None:
            seen[0] = None
            return None
        was, seen[0] = seen[0], now
        if was != now:
            time.sleep(hold)
            return None
        return now

    return rig.wait_for(same, timeout, interval=0.05, what="%s to hold still" % what)


def _rect(rig):
    """The window's rect, once sway has settled it: a new window is first
    listed without its title bar (25 px higher, for about 50 ms), and a
    click placed by that lands on an item 25 px above the one meant (in
    the old layout, the picture key over the pencil and SCRAP)."""
    def read():
        found = [w["rect"] for w in rig.windows() if w["title"] == "Shift Log"]
        return found[0] if found else None

    return _still(rig, read, "the window")


def _open(rig, how="today"):
    # (on the log's page of today: opened with open, it is on WORK ORDERS,
    # the only tab with the cards; open on a window that is up leaves it on
    # its tab)
    rig.ipc("shiftlog", how)
    rig.wait_probe(PANE + " !== null", True)
    win = {"rect": _rect(rig)}
    # (sway gives a window the pointer's clicks after the first: one on
    # a quiet spot of the header)
    rig.settle(1.0)
    rect = _rect(rig)
    rig.click(rect[0] + rect[2] // 2, rect[1] + 40)
    rig.settle(0.3)
    return win


def _at(rig, win, name, top=PANE):
    """Where on the screen the item called `name` is: the window's rect
    and the item's place in it both read again, and both still."""
    at = _still(rig, lambda: rig.spot("objectName", name, top=top), name)
    rect = _rect(rig)
    win["rect"] = rect
    return (rect[0] + at[0], rect[1] + at[1])


def _orders_tab(rig, win):
    """The WORK ORDERS tab up, by its key, with the new order's title
    taking the keys."""
    rig.click(*_at(rig, win, "leaf-orders"))
    rig.wait_probe("ShiftLog.leaf", "orders")
    rig.wait_probe("root.find(%s, 'objectName', 'orderEntry').activeFocus" % PANE, True)


def _shut(rig):
    rig.ipc("shiftlog", "close")
    rig.wait_probe(PANE + " === null", True)
    rig.move(*REST)


def check_order_calls(rig):
    """describe, retitle, priority, search and scrap over IPC."""
    _fresh(rig, [{"title": "Replace the fan"}, {"title": "Oil the door"}])
    mark = rig.mark()
    assert "described" in rig.ipc("shiftlog", "describe", "o0", "the bearing is gone")
    assert "URGENT" in rig.ipc("shiftlog", "priority", "fan", "urgent")
    assert "retitled" in rig.ipc("shiftlog", "retitle", "o1", "Oil the hinge")
    assert "no such priority" in rig.ipc("shiftlog", "priority", "o1", "soonish")
    rig.wait_for(lambda: (rig.read_state("shiftlog.json") or {}).get("orders", [{}])[0].get("description") == "the bearing is gone", what="the file")
    got = {o["id"]: o for o in _orders(rig)}
    assert got["o0"]["priority"] == "urgent" and got["o0"]["description"] == "the bearing is gone", got
    assert got["o1"]["title"] == "Oil the hinge", got
    # the description is searched too, and every word must be there
    assert rig.ipc("shiftlog", "search", "bearing").split()[0] == "o0"
    assert rig.ipc("shiftlog", "search", "the").count("\n") == 1
    assert "no open work order" in rig.ipc("shiftlog", "search", "bearing hinge")
    assert "scrapped" in rig.ipc("shiftlog", "scrap", "o1")
    assert [o["id"] for o in _orders(rig)] == ["o0"]
    # a description in the file is kept through a read
    rig.wait_for(lambda: len((rig.read_state("shiftlog.json") or {}).get("orders", [])) == 1, what="the file")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_order_edit(rig):
    """The card's pencil opens it: title, description and priority change on Ctrl+Enter; Escape changes nothing."""
    _fresh(rig, [{"title": "Replace the fan"}])
    mark = rig.mark()
    try:
        win = _open(rig, "open")
        rig.click(*_at(rig, win, "cardEdit"))
        rig.wait_probe(PANE + ".changing", "o0")
        rig.settle(0.3)
        rig.key("ctrl+a")
        rig.type("Replace both fans")
        rig.wait_probe(PANE + ".draftTitle", "Replace both fans")
        rig.key("Tab")
        # (between two runs of wtype the window has no keyboard, so the
        # focus shows only in what the typing reaches)
        rig.settle(0.3)
        rig.type("left one rattles")
        rig.wait_probe(PANE + ".draftText", "left one rattles")
        rig.probe(PANE + ".draftPriority = 'high'")
        rig.key("ctrl+Return")
        rig.wait_probe(PANE + ".changing", "")
        assert _orders(rig) == [{"id": "o0", "title": "Replace both fans", "description": "left one rattles", "priority": "high", "open": True}], _orders(rig)
        # the description shows on the card
        assert rig.spot("text", "left one rattles", top=PANE) is not None
        # Escape: as it was
        rig.click(*_at(rig, win, "cardEdit"))
        rig.wait_probe(PANE + ".changing", "o0")
        rig.settle(0.3)
        rig.type("zzz")
        rig.key("Escape")
        rig.wait_probe(PANE + ".changing", "")
        assert _orders(rig)[0]["title"] == "Replace both fans"
        assert rig.probe("ShiftLog.windowOpen") is True
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_order_estimate(rig):
    """A card's time to complete: typed in the opened card (Tab after the
    description), saved with Enter, shown on the card, kept in the file,
    set and taken off over IPC, and cut to its longest."""
    _fresh(rig, [{"title": "Replace the fan"}])
    mark = rig.mark()
    try:
        win = _open(rig, "open")
        rig.click(*_at(rig, win, "cardEdit"))
        rig.wait_probe(PANE + ".changing", "o0")
        rig.settle(0.3)
        rig.key("Tab")
        rig.settle(0.3)
        rig.key("Tab")
        rig.settle(0.3)
        rig.type("2 h")
        rig.wait_probe(PANE + ".draftEstimate", "2 h")
        rig.key("Return")
        rig.wait_probe(PANE + ".changing", "")
        rig.wait_probe("ShiftLog.orders[0].estimate", "2 h")
        assert rig.spot("text", "TO COMPLETE 2 H", top=PANE) is not None
        on_disk = rig.wait_for(lambda: [o.get("estimate") for o in (rig.read_state("shiftlog.json") or {}).get("orders", [])] == ["2 h"], 5, what="the estimate in the file")
        assert on_disk
        # the title and description were left as they were
        assert _orders(rig)[0]["title"] == "Replace the fan", _orders(rig)
        # over IPC: set, cut to its longest, taken off
        assert rig.ipc("shiftlog", "estimate", "o0", "half a day") == "estimate half a day: Replace the fan"
        rig.wait_probe("ShiftLog.orders[0].estimate", "half a day")
        rig.ipc("shiftlog", "estimate", "o0", "x" * 40)
        rig.wait_probe("ShiftLog.orders[0].estimate.length", rig.probe("ShiftLog.estimateLength"))
        assert rig.ipc("shiftlog", "estimate", "o0", "") == "estimate taken off: Replace the fan"
        rig.wait_probe("ShiftLog.orders[0].estimate", "")
        rig.settle(0.3)
        assert rig.spot("objectName", "cardEstimate", top=PANE) is None
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_order_keys_take_their_whole_face(rig):
    """An open card's SAVE and CANCEL take a click anywhere on them, not
    only in the middle, and light up under the pointer all over: the
    card's other keys, put out of sight while it is open, lay over them
    and took the rest of the hover."""
    _fresh(rig, [{"title": "Replace the fan"}])
    mark = rig.mark()
    try:
        win = _open(rig, "open")
        # CANCEL near its foot
        rig.click(*_at(rig, win, "cardEdit"))
        rig.wait_probe(PANE + ".changing", "o0")
        rig.settle(0.3)
        rig.type("zzz")
        for key in ("cardSave", "cardCancel"):
            lit = "root.find(%s, 'objectName', '%s').hovered" % (PANE, key)
            x, y = _at(rig, win, key)
            for dx, dy in ((0, 0), (-20, -8), (20, 8), (0, -8), (0, 8)):
                rig.move(x + dx, y + dy)
                rig.settle(0.15)
                assert rig.probe(lit), "%s not lit at %+d,%+d" % (key, dx, dy)
        x, y = _at(rig, win, "cardCancel")
        rig.click(x - 20, y + 8)
        rig.wait_probe(PANE + ".changing", "", 3)
        assert _orders(rig)[0]["title"] == "Replace the fan", _orders(rig)
        # SAVE near its top
        rig.click(*_at(rig, win, "cardEdit"))
        rig.wait_probe(PANE + ".changing", "o0")
        rig.settle(0.3)
        rig.key("ctrl+a")
        rig.type("Replace both fans")
        rig.wait_probe(PANE + ".draftTitle", "Replace both fans")
        x, y = _at(rig, win, "cardSave")
        rig.click(x + 20, y - 8)
        rig.wait_probe(PANE + ".changing", "", 3)
        assert _orders(rig)[0]["title"] == "Replace both fans", _orders(rig)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_order_hung_with_description(rig):
    """The description box under the title box: Tab goes to it, Enter is a
    new line there, Ctrl+Enter hangs the order with both; with no title
    nothing is hung and the description waits; Enter in the title alone
    hangs one with none."""
    _fresh(rig)
    mark = rig.mark()
    desc = "root.find(%s, 'objectName', 'orderDescription')" % PANE
    entry = "root.find(%s, 'objectName', 'orderEntry')" % PANE
    try:
        win = _open(rig)
        _orders_tab(rig, win)
        rig.click(*_at(rig, win, "orderEntry"))
        rig.settle(0.3)
        rig.type("Replace the fan")
        rig.key("Tab")
        rig.settle(0.3)
        rig.type("the bearing is gone")
        rig.key("Return")
        rig.type("order a new one")
        rig.wait_probe(desc + ".text", "the bearing is gone\norder a new one")
        rig.key("ctrl+Return")
        rig.wait_probe("ShiftLog.orders.length", 1)
        got = _orders(rig)[0]
        assert (got["title"], got["description"], got["open"]) == ("Replace the fan", "the bearing is gone\norder a new one", True), got
        assert rig.probe("[%s.text, %s.text]" % (entry, desc)) == ["", ""], "the boxes kept what was hung"
        # no title: nothing hung, the description kept
        rig.click(*_at(rig, win, "orderDescription"))
        rig.settle(0.3)
        rig.type("no title yet")
        rig.key("ctrl+Return")
        rig.settle(0.5)
        assert rig.probe("ShiftLog.orders.length") == 1, _orders(rig)
        assert rig.probe(desc + ".text") == "no title yet"
        rig.probe(desc + ".text = ''")
        # Enter in the title alone: an order with no description
        rig.click(*_at(rig, win, "orderEntry"))
        rig.settle(0.3)
        rig.type("Oil the door", enter=True)
        rig.wait_probe("ShiftLog.orders.length", 2)
        assert [o["description"] for o in _orders(rig) if o["title"] == "Oil the door"] == [""], _orders(rig)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_priority_click_leaves_the_writing(rig):
    """A click on a priority key picks it and leaves the focus where it
    was: typing goes on in the title or the description of the order
    being written, and in the title of a card opened to change. (What is
    typed after the click landing in the box is the proof: a key that
    took the focus would swallow it.)"""
    _fresh(rig)
    mark = rig.mark()
    desc = "root.find(%s, 'objectName', 'orderDescription')" % PANE
    entry = "root.find(%s, 'objectName', 'orderEntry')" % PANE
    title = "root.find(%s, 'objectName', 'cardTitle')" % PANE
    try:
        win = _open(rig)
        _orders_tab(rig, win)
        rig.click(*_at(rig, win, "orderEntry"))
        rig.settle(0.3)
        rig.type("Replace")
        rig.click(*_at(rig, win, "prio-urgent"))
        rig.wait_probe(PANE + ".priority", "urgent")
        rig.type(" the fan")
        rig.wait_probe(entry + ".text", "Replace the fan")
        rig.key("Tab")
        rig.settle(0.3)
        rig.type("the bearing")
        rig.click(*_at(rig, win, "prio-low"))
        rig.wait_probe(PANE + ".priority", "low")
        rig.type(" is gone")
        rig.wait_probe(desc + ".text", "the bearing is gone")
        rig.key("ctrl+Return")
        rig.wait_probe("ShiftLog.orders.length", 1)
        got = _orders(rig)[0]
        assert (got["title"], got["description"], got["priority"]) == ("Replace the fan", "the bearing is gone", "low"), got
        # the same on the card, opened to change
        rig.click(*_at(rig, win, "cardEdit"))
        rig.wait_probe(PANE + ".changing", got["id"])
        rig.settle(0.3)
        rig.click(*_at(rig, win, "cardTitle"))
        rig.settle(0.3)
        rig.key("End")
        rig.type(" today")
        rig.click(*_at(rig, win, "cardPrio-high"))
        rig.wait_probe(PANE + ".draftPriority", "high")
        rig.type(" please")
        rig.wait_probe(title + ".text", "Replace the fan today please")
        rig.key("Return")
        rig.wait_probe(PANE + ".changing", "", 3)
        got = _orders(rig)[0]
        assert (got["title"], got["priority"]) == ("Replace the fan today please", "high"), got
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_order_scrap_held(rig):
    """A hanging card's SCRAP takes the order away when held, not on a click."""
    _fresh(rig, [{"title": "Hung by mistake"}, {"title": "Stays"}])
    try:
        win = _open(rig, "open")
        at = _at(rig, win, "cardScrap", top="root.find(%s, 'objectName', 'card-o0')" % PANE)
        rig.click(*at)
        rig.settle(0.5)
        assert len(_orders(rig)) == 2
        rig.move(*at)
        rig.pointer.press()
        try:
            rig.wait_probe("ShiftLog.orders.map(o => o.id)", ["o1"], 5)
        finally:
            rig.pointer.release()
    finally:
        _shut(rig)


def check_order_summary(rig):
    """A cleared order's summary: written as it is cleared (`done`), changed
    on a cleared order (`summary`), read with the time it hung (`report`);
    on the card its REPORT key opens a report with the time from hung to
    cleared and the summary, whose pencil writes it (Ctrl+Enter keeps it,
    Escape leaves it and the window)."""
    hung = 1797900000000
    _fresh(rig, [{"title": "Replace the fan", "created": hung}, {"title": "Oil the door"}])
    mark = rig.mark()
    try:
        assert rig.ipc("shiftlog", "done", "o0", "new bearing, fan quiet") == "tag cleared: Replace the fan"
        rig.wait_probe("ShiftLog.orders.find(o => o.id === 'o0').open", False)
        assert rig.probe("ShiftLog.orders.find(o => o.id === 'o0').summary") == "new bearing, fan quiet"
        # (the time it hung for is the order's own: closed set to 2 h 10 min on)
        rig.probe("ShiftLog.changeOrder('o0', {closed: %d})" % (hung + (2 * 60 + 10) * 60000))
        out = rig.ipc("shiftlog", "report", "o0")
        assert "hung for 2 h 10 min" in out and "time to clear -" in out and "took" not in out and out.endswith("new bearing, fan quiet"), out
        # cleared: no clearing again, but its summary can be written
        assert "no open work order" in rig.ipc("shiftlog", "done", "o0", "again")
        assert rig.ipc("shiftlog", "summary", "fan", "bearing replaced") == "summary written: Replace the fan"
        rig.wait_for(lambda: [o.get("summary") for o in (rig.read_state("shiftlog.json") or {}).get("orders", []) if o["id"] == "o0"] == ["bearing replaced"], 5, what="the summary in the file")
        assert "no summary" in rig.ipc("shiftlog", "report", "o1")
        win = _open(rig, "open")
        card = "root.find(%s, 'objectName', 'card-o0')" % PANE
        assert rig.probe("root.find(%s, 'objectName', 'cardReportBox')" % card) is None
        rig.click(*_at(rig, win, "cardReport", top=card))
        rig.wait_probe(PANE + ".reading", "o0")
        rig.wait_probe("root.find(%s, 'objectName', 'cardHungFor').text" % card, "HUNG FOR 2 H 10 MIN")
        assert rig.probe("root.find(%s, 'objectName', 'cardSummary').text" % card) == "bearing replaced"
        rig.click(*_at(rig, win, "cardSummaryEdit", top=card))
        rig.wait_probe(PANE + ".summing", "o0")
        rig.settle(0.3)
        rig.key("ctrl+a")
        rig.type("bearing and belt")
        rig.wait_probe(PANE + ".draftSummary", "bearing and belt")
        # another order changes under the writing (every card is made
        # again): what is typed next still goes on at the end
        rig.probe("ShiftLog.changeOrder('o1', {priority: 'high'})")
        rig.wait_probe("ShiftLog.orders.find(o => o.id === 'o1').priority", "high")
        rig.settle(0.3)
        rig.type(" replaced")
        rig.wait_probe(PANE + ".draftSummary", "bearing and belt replaced")
        rig.key("ctrl+Return")
        rig.wait_probe(PANE + ".summing", "")
        rig.wait_probe("ShiftLog.orders.find(o => o.id === 'o0').summary", "bearing and belt replaced")
        # Escape: as it was, and the window stays
        rig.click(*_at(rig, win, "cardSummaryEdit", top="root.find(%s, 'objectName', 'card-o0')" % PANE))
        rig.wait_probe(PANE + ".summing", "o0")
        rig.settle(0.3)
        rig.type("zzz")
        rig.key("Escape")
        rig.wait_probe(PANE + ".summing", "")
        assert rig.probe("ShiftLog.orders.find(o => o.id === 'o0').summary") == "bearing and belt replaced"
        # (still there to take a click: its key shuts the report)
        rig.click(*_at(rig, win, "cardReport", top="root.find(%s, 'objectName', 'card-o0')" % PANE))
        rig.wait_probe(PANE + ".reading", "")
        assert rig.probe("ShiftLog.windowOpen") is True
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe(PANE + " && (%s.reading = '')" % PANE)
        _shut(rig)


def check_order_time_to_clear(rig):
    """A cleared order's time to clear, how long the work took, apart from
    how long the tag hung: at the report's bottom right, a click writes it
    (Enter keeps it, Escape does not, leaving the line does, for another
    tab too, or by shutting the window), kept in the file, set and taken
    off over IPC and in what `report` prints."""
    hung = 1797900000000
    _fresh(rig, [{"title": "Replace the fan", "created": hung, "closed": hung + 7800000, "open": False, "summary": "new bearing"},
                 {"title": "Oil the door"}])
    mark = rig.mark()
    card = "root.find(%s, 'objectName', 'card-o0')" % PANE
    spent = "(ShiftLog.orders.find(o => o.id === 'o0').spent ?? '')"
    try:
        # an order from before there was one reads as none
        rig.wait_probe(spent, "")
        win = _open(rig, "open")
        rig.click(*_at(rig, win, "cardReport", top=card))
        rig.wait_probe(PANE + ".reading", "o0")
        rig.wait_probe("root.find(%s, 'objectName', 'cardSpent').text" % card, "NOT WRITTEN")
        got = _still(rig, lambda: rig.probe(BOXES_JS % (PANE, json.dumps(["cardReportBox", "cardSpentBox", "cardSummary", "cardHungFor"]), json.dumps("card-o0"))), "the report")
        box, at = got["cardReportBox"], got["cardSpentBox"]
        # its bottom right corner, under the summary
        assert at[1] >= _bottom(got["cardSummary"]) and 0 <= box[0] + box[2] - (at[0] + at[2]) <= 20 and 0 <= _bottom(box) - _bottom(at) <= 20, got
        rig.click(*_at(rig, win, "cardSpentBox", top=card))
        rig.wait_probe(PANE + ".timing", "o0")
        rig.settle(0.3)
        rig.type("40 min")
        rig.wait_probe(PANE + ".draftSpent", "40 min")
        # another order changes under the writing (the cards made again)
        rig.probe("ShiftLog.changeOrder('o1', {priority: 'high'})")
        rig.settle(0.3)
        rig.type("s")
        rig.wait_probe(PANE + ".draftSpent", "40 mins")
        rig.key("Return")
        rig.wait_probe(PANE + ".timing", "")
        rig.wait_probe(spent, "40 mins")
        rig.wait_probe("root.find(%s, 'objectName', 'cardSpent').text" % card, "40 MINS")
        rig.wait_for(lambda: [o.get("spent") for o in (rig.read_state("shiftlog.json") or {}).get("orders", []) if o["id"] == "o0"] == ["40 mins"], 5, what="the time to clear in the file")
        # the time it hung is as it was
        assert rig.probe("root.find(%s, 'objectName', 'cardHungFor').text" % card) == "HUNG FOR 2 H 10 MIN"
        _keep(rig, "shiftlog-time-to-clear")
        # Escape: as it was, and the window stays
        rig.click(*_at(rig, win, "cardSpentBox", top=card))
        rig.wait_probe(PANE + ".timing", "o0")
        rig.settle(0.3)
        rig.type("zzz")
        rig.wait_probe(PANE + ".draftSpent", "40 minszzz")
        rig.key("Escape")
        rig.wait_probe(PANE + ".timing", "")
        assert rig.probe(spent) == "40 mins" and rig.probe("ShiftLog.windowOpen") is True
        # left for something else in the window: kept
        rig.click(*_at(rig, win, "cardSpentBox", top=card))
        rig.wait_probe(PANE + ".timing", "o0")
        rig.settle(0.3)
        rig.key("ctrl+a")
        rig.type("1 h")
        rig.wait_probe(PANE + ".draftSpent", "1 h")
        rig.click(*_at(rig, win, "cardSummaryEdit", top=card))
        # (between two runs of wtype the window has no keyboard: it is seen
        # to be left as the next key comes)
        rig.settle(0.3)
        rig.type("x")
        rig.wait_probe(spent, "1 h")
        rig.wait_probe("[%s.timing, %s.summing]" % (PANE, PANE), ["", "o0"])
        rig.key("Escape")
        rig.wait_probe(PANE + ".summing", "")
        # left for another tab, by its key or over IPC, and the window then
        # shut, or for the shut window itself: kept (the card goes with its
        # tab, before its line can say it was left)
        for way, said in (("leaf-log", "2 h"), ("leaf-notes", "3 h"), ("today", "4 h"), ("rackTab-overview", "5 h"), ("", "6 h")):
            if rig.probe(PANE + " === null"):
                win = _open(rig, "open")
                rig.click(*_at(rig, win, "cardReport", top=card))
                rig.wait_probe(PANE + ".reading", "o0")
            rig.click(*_at(rig, win, "cardSpentBox", top=card))
            rig.wait_probe(PANE + ".timing", "o0")
            rig.settle(0.3)
            rig.key("ctrl+a")
            rig.type(said)
            rig.wait_probe(PANE + ".draftSpent", said)
            if way == "today":
                rig.ipc("shiftlog", way)
            elif way:
                rig.click(*_at(rig, win, way))
            if way:
                rig.wait_probe("ShiftLog.leaf !== 'orders' || %s.rackTab !== 'tags'" % PANE, True)
                # (the window with the keyboard, as in _open's click)
                rig.type("x")
            _shut(rig)
            rig.settle(0.3)
            assert rig.probe(spent) == said, "%s: %r typed, %r kept" % (way or "the window shut", said, rig.probe(spent))
        # over IPC: on a cleared order, cut to its longest, taken off
        assert rig.ipc("shiftlog", "spent", "fan", "half  a day") == "time to clear half a day: Replace the fan"
        out = rig.ipc("shiftlog", "report", "o0")
        assert "hung for 2 h 10 min\ntime to clear half a day\n" in out, out
        rig.ipc("shiftlog", "spent", "o0", "x" * 40)
        rig.wait_probe(spent + ".length", rig.probe("ShiftLog.estimateLength"))
        assert rig.ipc("shiftlog", "spent", "o0", "") == "time to clear taken off: Replace the fan"
        rig.wait_probe(spent, "")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe(PANE + " && (%s.reading = '')" % PANE)
        _shut(rig)


def check_overview_groups(rig):
    """The OVERVIEW tab after TAGS: the orders in groups by their titles'
    start before the ':' (OTHER for the rest), or by shiftlog.groups when
    it names some; a heading's click folds its group and opens it again;
    a line's click shows its card on TAGS."""
    _fresh(rig, [{"title": "panels: the clock drifts"}, {"title": "shift log: tag summary"},
                 {"title": "Panels: fan rattles", "open": False, "closed": 1797990000000}, {"title": "buy milk"}])
    mark = rig.mark()
    groups = PANE + ".overviewGroups().map(g => [g.name, g.orders.map(o => o.id).sort()])"
    try:
        win = _open(rig, "open")
        rig.click(*_at(rig, win, "rackTab-overview"))
        rig.wait_probe(PANE + ".rackTab", "overview")
        rig.wait_probe(groups, [["PANELS", ["o0", "o2"]], ["SHIFT LOG", ["o1"]], ["OTHER", ["o3"]]])
        assert rig.spot("objectName", "card-o0", top=PANE) is None
        # a line has the title without what its group says already
        line = "root.find(%s, 'objectName', 'overviewLine-o0')" % PANE
        assert rig.probe("root.find(%s, 'objectName', 'overviewTitle').text" % line) == "the clock drifts"
        group = "root.find(%s, 'objectName', 'overview-PANELS')" % PANE
        rig.click(*_at(rig, win, "overviewHead", top=group))
        rig.wait_probe("ShiftLog.folded['PANELS']", True)
        rig.wait_probe("root.find(%s, 'objectName', 'overviewLine-o0') === null" % PANE, True)
        rig.click(*_at(rig, win, "overviewHead", top=group))
        rig.wait_probe("ShiftLog.folded['PANELS']", False)
        # the groups the settings name, in their order
        rig.probe("Config.shiftlog.groups = ['shift log', 'panels']")
        rig.wait_probe(groups, [["SHIFT LOG", ["o1"]], ["PANELS", ["o0", "o2"]], ["OTHER", ["o3"]]])
        # as they may be typed: a colon after the name, capitals, one twice
        rig.probe("Config.shiftlog.groups = ['Shift log:', 'panels', 'PANELS']")
        rig.wait_probe(groups, [["SHIFT LOG", ["o1"]], ["PANELS", ["o0", "o2"]], ["OTHER", ["o3"]]])
        rig.probe("Config.shiftlog.groups = ['shift log']")
        rig.wait_probe(groups, [["SHIFT LOG", ["o1"]], ["OTHER", ["o0", "o2", "o3"]]])
        rig.click(*_at(rig, win, "overviewLine-o1"))
        rig.wait_probe(PANE + ".rackTab", "tags")
        rig.wait_for(lambda: rig.spot("objectName", "card-o1", top=PANE) is not None, what="the card on TAGS")
        # and again while that card is still lit (the id sought is the same)
        rig.click(*_at(rig, win, "rackTab-overview"))
        rig.wait_probe(PANE + ".rackTab", "overview")
        rig.click(*_at(rig, win, "overviewLine-o1"))
        rig.wait_probe(PANE + ".rackTab", "tags")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("Config.shiftlog.groups = []")
        rig.probe(PANE + " && (%s.rackTab = 'tags')" % PANE)
        _shut(rig)


def check_note_time_and_edit(rig):
    """A time at the front of the line is marked while it is one; the note is stamped with it; a click on a note changes it."""
    _fresh(rig)
    mark = rig.mark()
    try:
        win = _open(rig)
        line = "root.find(%s, 'objectName', 'logEntry')" % PANE
        stamp = "(function(f) { const m = root.find(f, 'objectName', 'timeMark'); return m ? m.text : null; })(%s)" % line
        rig.click(*_at(rig, win, "logEntry"))
        rig.settle(0.3)
        rig.type("6:40 no")
        rig.wait_probe(line + ".text", "6:40 no")
        assert rig.probe(stamp) is None
        rig.key("ctrl+a")
        rig.type("06:40 pump started")
        rig.wait_probe(stamp, "06:40")
        rig.key("Return")
        rig.wait_probe("[].concat(...Object.values(ShiftLog.log)).map(e => [e.at, e.text])", [["06:40", "pump started"]])
        # change it
        note = rig.probe("[].concat(...Object.values(ShiftLog.log))[0].id")
        # (the list may still be settling under the new row on a busy
        # machine: clicked until the note is open)
        def opened():
            rig.click(*_at(rig, win, "note-" + note))
            rig.settle(0.5)
            return rig.probe(PANE + ".editing") == note

        rig.wait_for(opened, 10, what="the note to open")
        rig.settle(0.3)
        rig.key("ctrl+a")
        rig.type("07:15 pump stopped", enter=True)
        rig.wait_probe("[].concat(...Object.values(ShiftLog.log)).map(e => [e.at, e.text])", [["07:15", "pump stopped"]])
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_notes_page(rig):
    """The notes leaf: rendered Markdown until its title bar's EDIT; what is
    typed then reaches its file, and the file changed from outside reaches
    the page; DONE or Escape renders it again."""
    _fresh(rig)
    rig.probe("ShiftLog.setNotes('')")
    mark = rig.mark()
    try:
        rig.ipc("shiftlog", "notes")
        win = _open(rig, "open")
        assert rig.probe("ShiftLog.leaf") == "notes"
        # read, not typed in, until EDIT
        assert rig.spot("objectName", "notesPad", top=PANE) is None
        rig.click(*_at(rig, win, "notesEdit"))
        rig.wait_probe(PANE + ".notesEditing", True)
        rig.click(*_at(rig, win, "notesPad"))
        rig.type("spare fuses are in the grey cabinet")
        rig.wait_for(lambda: rig.read_state("shiftlog-notes.txt") == "spare fuses are in the grey cabinet", what="the notes file")
        # (past the time the shell knows its own writes by)
        time.sleep(3.2)
        rig.write_state("shiftlog-notes.txt", "written elsewhere\n")
        rig.wait_probe("root.find(%s, 'objectName', 'notesPad').text" % PANE, "written elsewhere\n")
        # DONE: rendered as Markdown, a paragraph at a time and code on glass
        rig.click(*_at(rig, win, "notesEdit"))
        rig.wait_probe(PANE + ".notesEditing", False)
        time.sleep(3.2)
        rig.write_state("shiftlog-notes.txt", "# Fuses\n\nin the **grey** cabinet\n\n```sh\nls /fuses\n```\n" + "".join("\nrow %d\n" % i for i in range(40)))
        view = "root.find(%s, 'objectName', 'notesView')" % PANE
        rig.wait_probe("root.find(%s, 'objectName', 'replyCode') !== null" % view, True)
        prose = "root.find(%s, 'objectName', 'replyProse')" % view
        assert rig.probe(prose + ".textFormat") == rig.probe("TextEdit.MarkdownText")
        assert rig.probe(prose + ".getText(0, 100)") == "Fuses", rig.probe(prose + ".getText(0, 100)")
        assert rig.spot("objectName", "notesPad", top=PANE) is None
        # the editor's cursor, moved while it is out of sight (as the
        # window's width changing moves it), leaves the rendered page be:
        # it was scrolled past its end, blank
        assert rig.probe("(function(pad) { const t = Array.prototype.find.call(pad.contentItem.children, c => c.objectName === 'notesPad');"
                         " t.cursorPosition = t.length; return [pad.contentY, t.cursorRectangle.y > pad.height]; })"
                         "(root.find(%s, 'objectName', 'notesPage'))" % PANE) == [0, True]
        # Escape while editing ends the editing, and the window stays
        rig.click(*_at(rig, win, "notesEdit"))
        rig.wait_probe(PANE + ".notesEditing", True)
        # (the page's box, not the text's middle: scrolled to its end, a
        # long text's middle is off the top of the screen)
        rig.click(*_at(rig, win, "notesPage"))
        rig.key("Escape")
        rig.wait_probe(PANE + ".notesEditing", False)
        assert rig.probe("ShiftLog.windowOpen") is True
        # and back to the log
        rig.click(*_at(rig, win, "leaf-log"))
        rig.wait_probe("ShiftLog.leaf", "log")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("ShiftLog.leaf = 'log'")
        rig.probe(PANE + " && (%s.notesEditing = false)" % PANE)
        _shut(rig)


def check_notes_tab_is_spaces(rig):
    """In the notes being typed, Tab puts in spaces to the next stop of the
    editor's indent (editor.tabWidth) and the keys stay in the page;
    Shift+Tab takes an indent off; with several lines picked both do every
    one of them and they stay picked; a tab already in the text is kept."""
    _fresh(rig)
    rig.probe("ShiftLog.setNotes('')")
    mark = rig.mark()
    padq = "root.find(%s, 'objectName', 'notesPad')" % PANE
    try:
        rig.ipc("shiftlog", "notes")
        win = _open(rig, "open")
        rig.click(*_at(rig, win, "notesEdit"))
        rig.wait_probe(PANE + ".notesEditing", True)
        rig.click(*_at(rig, win, "notesPad"))
        assert rig.probe("Config.editor.tabWidth") == 4
        rig.type("ab")
        # (key_until: once in a while a key sent to a rig does not arrive)
        rig.key_until("Tab", lambda: rig.probe(padq + ".text") == "ab  ", what="Tab to put spaces in")
        rig.type("c")
        rig.wait_probe(padq + ".text", "ab  c")
        # (the "c" went in after it: the keys are still the page's)
        assert rig.probe(padq + ".focus") is True, "Tab took the keys out of the notes"
        rig.key_until("Tab", lambda: rig.probe(padq + ".text") == "ab  c   ", what="Tab to change the notes")
        rig.wait_for(lambda: rig.read_state("shiftlog-notes.txt") == "ab  c   ", what="the spaces in the notes file")
        # the cursor's line an indent out, however far along it the cursor is
        rig.probe("(function(t) { t.text = '      deep'; t.cursorPosition = t.length; return true; })(%s)" % padq)
        rig.key_until("shift+Tab", lambda: rig.probe("[%s.text, %s.cursorPosition]" % (padq, padq)) == ["  deep", 6], what="shift+Tab to change the notes")
        rig.key_until("shift+Tab", lambda: rig.probe(padq + ".text") == "deep", what="shift+Tab to change the notes")
        rig.key("shift+Tab")
        rig.settle(0.2)
        assert rig.probe("[%s.text, %s.focus]" % (padq, padq)) == ["deep", True]
        # several lines picked: each of them, an empty one left empty, a
        # tab in the text kept, and the lines still picked
        rig.probe("(function(t) { t.text = 'one\\n  two\\n\\n\\tthree\\nfour\\nlast'; t.select(0, t.text.indexOf('last')); return true; })(%s)" % padq)
        rig.key_until("Tab", lambda: rig.probe(padq + ".text") == "    one\n      two\n\n    \tthree\n    four\nlast", what="Tab to change the notes")
        assert rig.probe("%s.selectedText" % padq).replace("\u2029", "\n") == "one\n      two\n\n    \tthree\n    four\n", rig.probe("%s.selectedText" % padq)
        rig.key_until("shift+Tab", lambda: rig.probe(padq + ".text") == "one\n  two\n\n\tthree\nfour\nlast", what="shift+Tab to change the notes")
        rig.key_until("shift+Tab", lambda: rig.probe(padq + ".text") == "one\ntwo\n\nthree\nfour\nlast", what="shift+Tab to change the notes")
        assert rig.probe("%s.selectedText" % padq).replace("\u2029", "\n") == "one\ntwo\n\nthree\nfour\n", rig.probe("%s.selectedText" % padq)
        # a part of one line picked: spaces in its place
        rig.probe("(function(t) { t.text = 'a-b'; t.select(1, 2); return true; })(%s)" % padq)
        rig.key_until("Tab", lambda: rig.probe(padq + ".text") == "a   b", what="Tab to change the notes")
        # as many as the editor's indent
        rig.write_config({"editor": {"tabWidth": 2}})
        rig.wait_probe("Config.editor.tabWidth", 2, 10)
        rig.probe("(function(t) { t.text = ''; return true; })(%s)" % padq)
        rig.key_until("Tab", lambda: rig.probe(padq + ".text") == "  ", what="Tab at an indent of two")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.write_config({"editor": {"tabWidth": 4}})
        rig.probe("ShiftLog.leaf = 'log'")
        rig.probe(PANE + " && (%s.notesEditing = false)" % PANE)
        rig.probe("ShiftLog.setNotes('')")
        _shut(rig)


def check_day_opens_its_page(rig):
    """`shiftlog day <YYYY-MM-DD>` opens the window on that day's page, and
    `shiftlog show` does the same when it is called past Quickshell's own
    `ipc show`, as `ipc call -- shiftlog show <day>`."""
    _fresh(rig)
    mark = rig.mark()
    try:
        rig.ipc("shiftlog", "day", "2027-01-05")
        rig.wait_probe("ShiftLog.pane !== null && ShiftLog.page", "2027-01-05")
        # (rig.ipc puts its first argument straight after `call`)
        rig.ipc("--", "shiftlog", "show", "2027-01-06")
        rig.wait_probe("ShiftLog.page", "2027-01-06")
        # a day that is not one leaves the page where it is
        rig.ipc("shiftlog", "day", "soon")
        rig.settle(0.3)
        assert rig.probe("ShiftLog.page") == "2027-01-06"
        rig.ipc("shiftlog", "today")
        rig.wait_probe("ShiftLog.page === ShiftLog.todayKey()", True)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_launcher_search(rig):
    """`:wo --search` lists and shows, and hangs nothing."""
    _fresh(rig, [{"title": "Replace the fan"}, {"title": "Oil the door", "description": "the fan room's"}, {"title": "Paint", "open": False}])
    try:
        rig.ipc("launcher", "open")
        rig.wait_probe("ShellState.launcherOpen", True)
        rig.settle(0.8)
        rig.click(*LAUNCHER_LINE)
        # (over a line kept from the last time it was out)
        rig.key("ctrl+a")
        rig.type(":wo --search door")
        rig.settle(0.4)
        rig.key("Return")
        rig.wait_probe("ShiftLog.windowOpen", True)
        rig.wait_probe("ShellState.launcherOpen", False)
        assert rig.probe("ShiftLog.sought") == "o1"
        assert len(_orders(rig)) == 3
        # the light goes out by itself
        rig.wait_probe("ShiftLog.sought", "", 8)
        _shut(rig)
        # nothing found: Enter hangs nothing
        rig.ipc("launcher", "open")
        rig.wait_probe("ShellState.launcherOpen", True)
        rig.settle(0.8)
        rig.click(*LAUNCHER_LINE)
        # (over a line kept from the last time it was out)
        rig.key("ctrl+a")
        rig.type(":wo --search paint")
        rig.settle(0.4)
        rig.key("Return")
        rig.settle(0.5)
        assert len(_orders(rig)) == 3, _orders(rig)
        assert rig.probe("ShiftLog.windowOpen") is False
    finally:
        rig.ipc("launcher", "close")
        rig.wait_probe("ShellState.launcherOpen", False)
        _shut(rig)


def check_order_description_flag(rig):
    """`--desc` or `-d` in `:wo` and the IPC call: what follows is the
    description, what comes before the title, less the priority flag."""
    cases = [
        ("--urgent fan rattles -d only under load", ["fan rattles", "urgent", "only under load"]),
        ("fan rattles --priority --desc only under load", ["fan rattles", "high", "only under load"]),
        ("fan rattles -d only under load --low", ["fan rattles", "low", "only under load"]),
        ("!fan rattles -D", ["fan rattles", "high", ""]),
        ("set -dx in the script", ["set -dx in the script", "normal", ""]),
        ("-d no title", ["", "normal", "no title"]),
    ]
    for text, want in cases:
        got = rig.probe("(o => [o.title, o.priority, o.description])(ShiftLog.parseOrder(%s))" % json.dumps(text))
        assert got == want, (text, got)
    _fresh(rig, [])
    mark = rig.mark()
    try:
        assert "hung" in rig.ipc("shiftlog", "wo", "oil the door -d the top hinge squeaks --urgent")
        rig.wait_for(lambda: len(_orders(rig)) == 1, what="the order from the IPC call")
        o = _orders(rig)[0]
        assert (o["title"], o["priority"], o["description"]) == ("oil the door", "urgent", "the top hinge squeaks"), o
        rig.ipc("launcher", "open")
        rig.wait_probe("ShellState.launcherOpen", True)
        rig.settle(0.8)
        rig.click(*LAUNCHER_LINE)
        # (over a line kept from the last time it was out)
        rig.key("ctrl+a")
        rig.type(":wo --urgent fan rattles -d only under load")
        rig.settle(0.4)
        row = rig.probe("ShellState.launcherOpen") and rig.spot("text", "Hang this work order: URGENT · only under load")
        rig.key("Return")
        rig.wait_probe("ShellState.launcherOpen", False)
        rig.wait_for(lambda: len(_orders(rig)) == 2, what="the order from the launcher")
        o = _orders(rig)[0]
        assert (o["title"], o["priority"], o["description"]) == ("fan rattles", "urgent", "only under load"), o
        assert row is not None, "the launcher's row didn't show the description"
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("launcher", "close")
        rig.wait_probe("ShellState.launcherOpen", False)
        _shut(rig)


def check_order_search_key(rig):
    """The magnifying glass on the log narrows the rack as words are typed,
    cleared cards too, and Escape brings every card back."""
    _fresh(rig, [{"title": "Replace the fan"}, {"title": "Oil the door", "description": "the fan room's"}, {"title": "Paint the door", "open": False}])
    shown = PANE + ".shown().map(o => o.title).sort()"
    win = _open(rig)
    _orders_tab(rig, win)
    try:
        assert len(rig.probe(shown)) == 3
        assert rig.probe(PANE + ".searching") is False
        rig.click(*_at(rig, win, "orderSearch"))
        rig.wait_probe(PANE + ".searching", True)
        rig.settle(0.3)
        rig.click(*_at(rig, win, "orderFind"))
        rig.type("fan")
        rig.wait_probe(shown, ["Oil the door", "Replace the fan"])
        rig.type(" room")
        rig.wait_probe(shown, ["Oil the door"])
        rig.key("ctrl+a")
        rig.type("DOOR")
        rig.wait_probe(shown, ["Oil the door", "Paint the door"])
        rig.key("ctrl+a")
        rig.type("reactor")
        rig.wait_probe(shown, [])
        # nothing was hung or changed by it
        assert len(_orders(rig)) == 3
        rig.key("Escape")
        rig.wait_probe(PANE + ".searching", False)
        assert len(rig.probe(shown)) == 3
        assert rig.probe("ShiftLog.windowOpen") is True
    finally:
        _shut(rig)


def check_hang_key_and_search_line(rig):
    """The HANG key beside the title is dim with nothing to hang and lit
    once there is a title; a click hangs the order and leaves the cursor
    in the title. The search key is over it, in the heading's row, and
    its line comes out to the left of it, in that row, the heading
    saying how many were found."""
    _fresh(rig)
    hang = "root.find(%s, 'objectName', 'orderHang')" % PANE
    entry = "root.find(%s, 'objectName', 'orderEntry')" % PANE
    shown = PANE + ".shown().map(o => o.title).sort()"

    def away():
        return rig.spot("objectName", "orderFindSlot", top=PANE) is None

    def heading(text):
        tally = "root.find(%s, 'objectName', 'orderTally').text" % PANE
        rig.wait_probe(tally, text, 10)
    try:
        win = _open(rig)
        _orders_tab(rig, win)
        assert rig.probe(hang + ".enabled") is False
        assert rig.probe(hang + ".opacity") < 0.5
        # nothing is hung by the dim key
        rig.click(*_at(rig, win, "orderHang"))
        rig.settle(0.3)
        assert _orders(rig) == []
        rig.click(*_at(rig, win, "orderEntry"))
        rig.settle(0.3)
        rig.type("  ")
        rig.settle(0.2)
        assert rig.probe(hang + ".enabled") is False, "lit by spaces alone"
        rig.type("Replace the fan")
        rig.wait_probe(hang + ".enabled", True)
        assert rig.probe(hang + ".opacity") == 1
        # lit in the colour of the priority picked
        for prio in ("normal", "urgent"):
            rig.click(*_at(rig, win, "prio-" + prio))
            rig.wait_probe(PANE + ".priority", prio)
            assert rig.probe("String(%s.tone)" % hang) == rig.probe("String(%s.prioColour('%s'))" % (PANE, prio)), prio
        assert rig.probe("String(%s.prioColour('normal'))" % PANE) != rig.probe("String(%s.prioColour('urgent'))" % PANE)
        rig.click(*_at(rig, win, "orderHang"))
        rig.wait_probe("ShiftLog.orders.length", 1)
        got = _orders(rig)[0]
        assert (got["title"], got["priority"]) == ("Replace the fan", "urgent"), got
        rig.wait_probe(hang + ".enabled", False)
        # the cursor is in the title again: the next order is typed and
        # hung with Enter, then a third is begun
        rig.type("Oil the door")
        rig.wait_probe(entry + ".text", "Oil the door")
        rig.key("Return")
        rig.wait_probe("ShiftLog.orders.length", 2)
        rig.type("Paint it")
        rig.wait_probe(entry + ".text", "Paint it")
        # the keys' places: HANG after the title on its line, the search
        # key over it at the same right edge
        got = _still(rig, lambda: _boxes(rig, ["orderEntry", "orderHang", "orderSearch"]), "the keys")
        title, key, glass = got["orderEntry"], got["orderHang"], got["orderSearch"]
        assert abs(key[1] - title[1]) <= 1 and key[0] >= title[0] + title[2], got
        assert _bottom(glass) <= key[1], got
        assert abs((glass[0] + glass[2]) - (key[0] + key[2])) <= 1, got
        assert away(), "the search line is out before it is asked for"
        heading("")
        # the search line: in the key's row, to its left
        rig.click(*_at(rig, win, "orderSearch"))
        rig.wait_probe(PANE + ".searching", True)
        got = _still(rig, lambda: _boxes(rig, ["orderFindSlot", "orderSearch"]), "the search line")
        line, glass = got["orderFindSlot"], got["orderSearch"]
        assert line[2] > 100, got
        assert line[0] + line[2] <= glass[0] and abs(line[1] - glass[1]) <= 1, got
        assert len(rig.probe(shown)) == 2
        rig.type("fan")
        rig.wait_probe(shown, ["Replace the fan"])
        heading("1 FOUND")
        # the line stays where it is as the heading changes to the tally
        now = _boxes(rig, ["orderFindSlot"])["orderFindSlot"]
        assert all(abs(a - b) <= 1 for a, b in zip(now, line)), (now, line)
        rig.key("ctrl+a")
        rig.type("reactor")
        rig.wait_probe(shown, [])
        heading("0 FOUND")
        rig.key("Escape")
        rig.wait_probe(PANE + ".searching", False)
        rig.wait_for(away, 10, what="the search line put away")
        heading("")
        assert len(rig.probe(shown)) == 2
        # what was being written is still there
        assert rig.probe(entry + ".text") == "Paint it"
        assert rig.probe("ShiftLog.windowOpen") is True
    finally:
        _shut(rig)


# orders with ids as the shell makes them (13 of [0-9a-z]); the last one's
# starts with a word of the others' titles, to show that a short word is
# not taken for an id
BY_ID = [
    {"id": "my0h9b8zq05oj", "title": "Replace the fan"},
    {"id": "my0h9c1aa1234", "title": "Oil the door", "description": "the fan room's"},
    {"id": "my1k2l3m4n5pq", "title": "Paint the door", "open": False, "closed": 1797900500000},
    {"id": "fan0x9y8z7w6v", "title": "Check the pump"},
]


def _ids(out):
    return [line.split()[0] for line in out.splitlines() if line.strip()]


def check_order_search_by_id(rig):
    """shiftlog search finds an order by its whole id or by its first four
    characters or more, a cleared one too (marked so); a shorter word does
    not count as an id, plain words still find open orders only, and every
    word must hold. clear and the other calls take an id's start too."""
    _fresh(rig, BY_ID)
    mark = rig.mark()
    search = lambda *w: rig.ipc("shiftlog", "search", " ".join(w))
    assert _ids(search("my0h9b8zq05oj")) == ["my0h9b8zq05oj"], search("my0h9b8zq05oj")
    assert _ids(search("MY0H9B")) == ["my0h9b8zq05oj"], search("MY0H9B")
    assert sorted(_ids(search("my0h"))) == ["my0h9b8zq05oj", "my0h9c1aa1234"], search("my0h")
    # three characters are not an id's start: "fan" is a word of the text
    assert sorted(_ids(search("fan"))) == ["my0h9b8zq05oj", "my0h9c1aa1234"], search("fan")
    assert "no open work order" in search("my0"), search("my0")
    assert _ids(search("fan0")) == ["fan0x9y8z7w6v"], search("fan0")
    # an id's start and a word: both must hold
    assert sorted(_ids(search("my0h", "fan"))) == ["my0h9b8zq05oj", "my0h9c1aa1234"]
    assert _ids(search("my0h9c", "door")) == ["my0h9c1aa1234"]
    assert "no open work order" in search("my0h9b", "door")
    # a cleared order: found by its id, said to be cleared; words alone
    # stay on the open ones
    line = search("my1k2l3m4n5pq")
    assert _ids(line) == ["my1k2l3m4n5pq"] and "CLEARED" in line, line
    assert _ids(search("my1k")) == ["my1k2l3m4n5pq"]
    assert _ids(search("my1k", "paint")) == ["my1k2l3m4n5pq"]
    assert "no open work order" in search("paint")
    assert "no open work order" in search("my1k", "fan")
    # the calls that name an order take an id's start as well, if it is
    # only one open order's; a short word is still read as a title's
    assert "match" in rig.ipc("shiftlog", "priority", "my0h", "urgent")
    assert "no open work order" in rig.ipc("shiftlog", "clear", "my1k")
    assert "URGENT" in rig.ipc("shiftlog", "priority", "fan", "urgent")
    assert "retitled" in rig.ipc("shiftlog", "retitle", "my0h9c", "Oil the hinge")
    assert "cleared" in rig.ipc("shiftlog", "clear", "fan0x9")
    got = {o["id"]: o for o in _orders(rig)}
    assert got["my0h9b8zq05oj"]["priority"] == "urgent", got
    assert got["my0h9c1aa1234"]["title"] == "Oil the hinge" and got["my0h9c1aa1234"]["priority"] == "normal", got
    assert got["fan0x9y8z7w6v"]["open"] is False, got
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_order_title_before_id_start(rig):
    """An open order's whole title names it before the start of an id
    does, even a title that is the start of two open ids; a unique id
    start still names its order."""
    _fresh(rig, BY_ID[:2] + [{"id": "my2a000000000", "title": "my0h9"}])
    mark = rig.mark()
    assert "URGENT" in rig.ipc("shiftlog", "priority", "my0h9", "urgent")
    got = {o["id"]: o for o in _orders(rig)}
    assert got["my2a000000000"]["priority"] == "urgent", got
    assert got["my0h9b8zq05oj"]["priority"] == "normal" and got["my0h9c1aa1234"]["priority"] == "normal", got
    assert "cleared" in rig.ipc("shiftlog", "clear", "my0h9")
    got = {o["id"]: o for o in _orders(rig)}
    assert got["my2a000000000"]["open"] is False, got
    # with the titled one cleared, my0h9 is two open ids' start again
    assert "ids start the same" in rig.ipc("shiftlog", "clear", "my0h9")
    assert "cleared" in rig.ipc("shiftlog", "clear", "my0h9c")
    got = {o["id"]: o for o in _orders(rig)}
    assert got["my0h9c1aa1234"]["open"] is False and got["my0h9b8zq05oj"]["open"] is True, got
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_order_search_key_by_id(rig):
    """The log's search line finds cards by an id's start as well as by
    words, and an order the launcher asks for comes into view through a
    search that hid it."""
    _fresh(rig, BY_ID)
    shown = PANE + ".shown().map(o => o.id).sort()"
    win = _open(rig)
    _orders_tab(rig, win)
    mark = rig.mark()
    try:
        rig.click(*_at(rig, win, "orderSearch"))
        rig.wait_probe(PANE + ".searching", True)
        rig.settle(0.3)
        rig.click(*_at(rig, win, "orderFind"))
        rig.type("my0h")
        rig.wait_probe(shown, ["my0h9b8zq05oj", "my0h9c1aa1234"])
        rig.type(" door")
        rig.wait_probe(shown, ["my0h9c1aa1234"])
        rig.key("ctrl+a")
        rig.type("my1k2l3m4n5pq")
        rig.wait_probe(shown, ["my1k2l3m4n5pq"])
        rig.key("ctrl+a")
        rig.type("fan")
        rig.wait_probe(shown, ["my0h9b8zq05oj", "my0h9c1aa1234"])
        # the launcher's Enter on the cleared one: the search goes, the
        # card is there to be lit
        rig.probe("ShiftLog.seek('my1k2l3m4n5pq')")
        rig.wait_probe(PANE + ".searching", False)
        rig.wait_probe(PANE + ".shown().some(o => o.id === 'my1k2l3m4n5pq')", True)
        assert rig.probe("ShiftLog.sought") == "my1k2l3m4n5pq"
        assert len(_orders(rig)) == 4
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_launcher_search_by_id(rig):
    """`:wo --search` with an id's start lists that order, a cleared one
    marked CLEARED, and Enter brings it up lit."""
    _fresh(rig, BY_ID)
    try:
        for typed, want, row in (("my0h9b", "my0h9b8zq05oj", "Replace the fan"), ("my1k", "my1k2l3m4n5pq", "Paint the door")):
            rig.ipc("launcher", "open")
            rig.wait_probe("ShellState.launcherOpen", True)
            rig.settle(0.8)
            rig.click(*LAUNCHER_LINE)
            # (over a line kept from the last time it was out)
            rig.key("ctrl+a")
            rig.type(":wo --search " + typed)
            rig.wait_for(lambda: rig.spot("text", row), 5, what="the row for " + typed)
            # (Paint the door has no description: the detail is its state
            # and its priority)
            assert (rig.spot("text", "CLEARED · ROUTINE") is not None) == (want == "my1k2l3m4n5pq"), typed
            rig.key("Return")
            rig.wait_probe("ShiftLog.windowOpen", True)
            rig.wait_probe("ShellState.launcherOpen", False)
            assert rig.probe("ShiftLog.sought") == want
            _shut(rig)
        assert len(_orders(rig)) == 4
    finally:
        rig.ipc("launcher", "close")
        rig.wait_probe("ShellState.launcherOpen", False)
        _shut(rig)


def check_calendar_shows_the_days_notes(rig):
    """The shift calendar's window lists the picked day's log notes under
    its entries."""
    today = rig.probe("ShiftLog.todayKey()")
    _fresh(rig, log={today: [{"id": "n1", "at": "06:40", "text": "pump started"}]})
    try:
        rig.ipc("calendar", "open")
        rig.wait_probe("Agenda.pane !== null", True)
        rig.wait_for(lambda: rig.spot("text", "pump started", top="Agenda.pane"), 10, what="the note in the calendar")
        assert rig.spot("text", "SHIFT LOG", top="Agenda.pane") is not None
    finally:
        rig.ipc("calendar", "close")
        rig.wait_probe("Agenda.windowOpen", False)
        rig.move(*REST)


def check_order_id_copied(rig):
    """A card shows its order's id, and a click on it puts the id on the
    clipboard, to paste where the order is to be named."""
    _fresh(rig, [{"title": "Replace the fan"}, {"title": "Oil the door"}])
    try:
        paste = tool("wl-paste")
    except RigError as e:
        raise Skip(str(e))
    mark = rig.mark()
    win = _open(rig, "open")
    try:
        card = "root.find(%s, 'objectName', 'card-o1')" % PANE
        rig.wait_probe("root.find(%s, 'text', 'ID o1') !== null" % card, True)
        x, y = _at(rig, win, "cardId", top=card)
        rig.click(x, y)

        def pasted():
            r = subprocess.run([paste, "--no-newline"], env=rig.env(), stdin=subprocess.DEVNULL,
                               stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, timeout=5)
            return r.stdout if r.returncode == 0 and r.stdout == "o1" else None

        rig.wait_for(pasted, 4, what="the id on the clipboard")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


# ---- a card's layout ---------------------------------------------------------

# the window floated at the size it asks for, as on Hyprland (a tiled one
# would take the whole screen and hide what a narrower window wraps)
FLOAT = {"sway_config": ['for_window [title="^Shift Log$"] floating enable, border none', "floating_maximum_size -1 x -1"]}
PRIOS = ["low", "normal", "high", "urgent"]
LONG = {"title": "Replace the coolant pump bearing on loop two before the next shift change",
        "description": "The bearing is gone; it squeals above 40 percent load. Order a new one from stores and keep the old one for the vendor.",
        "priority": "high", "estimate": "2 h"}
CLEARED = {"title": "Paint the railing", "description": "the blue one", "priority": "low", "open": False, "closed": 1797900500000}

# where the items of a card are, by objectName, in the window: [x, y, w, h]
# (null for one not on show)
BOXES_JS = r"""(function(pane, names, cardName) {
    const box = i => {
        if (!i || !i.visible)
            return null;
        const p = i.mapToItem(null, 0, 0);
        return [Math.round(p.x), Math.round(p.y), Math.round(i.width), Math.round(i.height)];
    };
    const top = cardName ? root.find(pane, 'objectName', cardName) : pane;
    const out = {card: box(top)};
    for (const n of names)
        out[n] = box(root.find(top, 'objectName', n));
    return out;
})(%s, %s, %s)"""

# lit under the pointer: a button's `hovered`, or a MouseArea in it that
# has the pointer
LIT_JS = r"""(function(pane, cardName, key) {
    const i = root.find(cardName ? root.find(pane, 'objectName', cardName) : pane, 'objectName', key);
    if (!i)
        return null;
    if (i.hovered === true)
        return true;
    const walk = x => {
        if (x.containsMouse === true)
            return true;
        for (const c of x.children || [])
            if (walk(c))
                return true;
        return false;
    };
    return walk(i);
})(%s, %s, %s)"""

VIEW_TEXT = ["cardStatus", "cardHeading", "cardSays"]
VIEW_KEYS = ["cardTag", "cardShot", "cardAttach", "cardEdit", "cardScrap"]
EDIT_FIELDS = ["cardTitle", "cardDescriptionBox", "cardEstimateField"]
EDIT_KEYS = ["cardSave", "cardCancel"]


def _boxes(rig, names, card=None):
    return rig.probe(BOXES_JS % (PANE, json.dumps(names), json.dumps(card)))


def _bottom(b):
    return b[1] + b[3]


def _one_line(got, names, what):
    """The items all on one line: the same middle, one after another
    left to right without overlapping, inside the card."""
    boxes = [got[n] for n in names]
    assert all(boxes), "%s: not all on show: %s" % (what, got)
    mids = [b[1] + b[3] / 2 for b in boxes]
    assert max(mids) - min(mids) <= 1.5, "%s not on one line: %s" % (what, dict(zip(names, boxes)))
    for a, b in zip(boxes, boxes[1:]):
        assert a[0] + a[2] <= b[0], "%s overlap: %s" % (what, dict(zip(names, boxes)))
    card = got.get("card")
    if card:
        assert boxes[0][0] >= card[0] and boxes[-1][0] + boxes[-1][2] <= card[0] + card[2], "%s outside the card: %s %s" % (what, card, boxes)


def _below_above(got, above, row, what):
    """The row of keys under every item of `above` and over the ID line."""
    top = min(got[n][1] for n in row)
    bottom = max(_bottom(got[n]) for n in row)
    for n in above:
        if got.get(n):
            assert _bottom(got[n]) <= top, "%s: %s reaches below the keys (%s, keys from %s)" % (what, n, got[n], top)
    assert got["cardId"], "%s: no ID line: %s" % (what, got)
    assert bottom <= got["cardId"][1], "%s: the keys are not above the ID line: %s" % (what, got)


def _layout(rig, size, scale):
    """One window size and text scale: the open card's text and the
    cleared card's, their keys, the card opened to change, and the
    priorities of both, laid out as they should be."""
    what = "%s at text scale %s" % (size or "the default size", scale)
    rig.write_config({"appearance": {"fontScale": scale}})
    rig.wait_probe("Config.appearance.fontScale", scale, 15)
    # (the cleared one hung 23 h 59 min: about the longest its report says)
    _fresh(rig, [LONG, dict(CLEARED, closed=1797900000000 + (23 * 60 + 59) * 60000 + 5000)])
    rig.probe("Windows.forget('shiftlog')")
    if size:
        # (as if you had given it the size: Windows.seed gives none to a
        # window whose size is for the session, in the rig's first one)
        rig.probe("(function(k) { k.openW = %d; k.openH = %d; return true; })(Windows.keeper('shiftlog'))" % size)
    win = _open(rig)
    if size:
        # (raised to the window's least size where it is under it)
        least = _least(rig)
        want = (max(size[0], least[0]), max(size[1], least[1]))
        assert (win["rect"][2], win["rect"][3]) == want, (what, win["rect"], want)
    rig.settle(0.5)
    # the tabs: the log's shown, not the work orders' beside it or under
    # it; the work orders' then over the same place, the log gone
    sides = _boxes(rig, ["logSide", "logEntry", "orderEntry", "orderHang", "orderSearch"])
    assert sides["logEntry"] and not sides["orderEntry"], (what, sides)
    _orders_tab(rig, win)
    sides = _still(rig, lambda: _boxes(rig, ["logSide", "logEntry", "orderEntry", "orderHang", "orderSearch", "leaf-notes"]), "the work orders' tab")
    assert not sides["logEntry"] and sides["orderEntry"], (what, sides)
    side = sides["logSide"]
    assert sides["orderEntry"][0] == side[0] and _inside(sides["orderHang"], side), (what, sides)
    assert sides["orderHang"][0] + sides["orderHang"][2] >= side[0] + side[2] - 1, (what, sides)
    # (the search key at the right end of the tabs' row, after them)
    glass, notes = sides["orderSearch"], sides["leaf-notes"]
    assert glass[0] > notes[0] + notes[2] and abs((glass[1] + glass[3] / 2) - (notes[1] + notes[3] / 2)) <= 1.5, (what, sides)
    # the open card: its text across the card, its keys in a row under it
    got = _still(rig, lambda: _boxes(rig, VIEW_TEXT + VIEW_KEYS + ["cardKeys", "cardId", "cardEstimate"], "card-o0"), "the card")
    card = got["card"]
    for n in VIEW_TEXT:
        assert got[n] and got[n][2] >= 0.8 * card[2], "%s: %s spans %s of the card's %s" % (what, n, got[n], card)
    _one_line(got, VIEW_KEYS, what + ", the open card's keys")
    _below_above(got, VIEW_TEXT, VIEW_KEYS, what + ", the open card")
    assert got["cardEstimate"] and got["cardEstimate"][1] >= max(_bottom(got[n]) for n in VIEW_KEYS), (what, got)
    _keep(rig, "shiftlog-cards-%s-%s" % ("x".join(map(str, size)) if size else "default", scale))
    # the cleared card: HANG TAG, REPORT and its SCRAP
    cleared = ["cardTag", "cardReport", "cardScrap"]
    # (in view first: the cards are a list, made only near the view, and
    # under the least size the second is past that)
    rig.probe("ShiftLog.sought = 'o1'")
    rig.wait_for(lambda: _boxes(rig, [], "card-o1")["card"] is not None, what="the cleared card in view")
    rig.probe("ShiftLog.sought = ''")
    got = _still(rig, lambda: _boxes(rig, VIEW_TEXT + cleared + ["cardId"], "card-o1"), "the cleared card")
    _one_line(got, cleared, what + ", the cleared card's keys")
    _below_above(got, VIEW_TEXT, cleared, what + ", the cleared card")
    # its report: the heading, the time whole and the pencil, in that
    # order on one line of the readout
    rig.probe(PANE + ".readReport('o1')")
    rig.wait_probe(PANE + ".reading", "o1")
    head = ["cardReportName", "cardHungFor", "cardSummaryEdit"]
    got = _still(rig, lambda: _boxes(rig, head + ["cardReportBox"], "card-o1"), "the report")
    box = got["cardReportBox"]
    assert box and all(got[n] for n in head), (what, got)
    for a, b in zip(head, head[1:]):
        assert got[a][0] + got[a][2] <= got[b][0], "%s, the report: %s runs into %s: %s" % (what, a, b, got)
    assert got[head[0]][0] >= box[0] and got[head[-1]][0] + got[head[-1]][2] <= box[0] + box[2], (what, got)
    took = "root.find(root.find(%s, 'objectName', 'card-o1'), 'objectName', 'cardHungFor')" % PANE
    assert rig.probe("[%s.text, %s.width >= %s.implicitWidth - 0.5]" % (took, took, took)) == ["HUNG FOR 23 H 59 MIN", True], \
        "%s: the report's time is cut: %s" % (what, rig.probe("[%s.text, %s.width, %s.implicitWidth]" % (took, took, took)))
    foot = _still(rig, lambda: _boxes(rig, ["cardReportBox", "cardSpentBox"], "card-o1"), "the report's foot")
    assert foot["cardSpentBox"][0] >= box[0] and foot["cardSpentBox"][0] + foot["cardSpentBox"][2] <= box[0] + box[2], (what, foot)
    _keep(rig, "shiftlog-report-%s-%s" % ("x".join(map(str, size)) if size else "default", scale))
    rig.probe(PANE + ".readReport('o1')")
    rig.wait_probe(PANE + ".reading", "")
    # the priorities a new order is hung with
    got = _boxes(rig, ["prio-" + p for p in PRIOS])
    _one_line(got, ["prio-" + p for p in PRIOS], what + ", the priorities to hang with")
    # the card opened: its fields across it, SAVE and CANCEL in a row under them
    rig.probe(PANE + ".beginOrder(ShiftLog.orders.find(o => o.id === 'o0'))")
    rig.wait_probe(PANE + ".changing", "o0")
    prios = ["cardPrio-" + p for p in PRIOS]
    got = _still(rig, lambda: _boxes(rig, EDIT_FIELDS + prios + EDIT_KEYS + ["cardId"], "card-o0"), "the opened card")
    card = got["card"]
    for n in EDIT_FIELDS:
        assert got[n] and got[n][2] >= 0.8 * card[2], "%s, opened: %s spans %s of the card's %s" % (what, n, got[n], card)
    _one_line(got, prios, what + ", the opened card's priorities")
    _one_line(got, EDIT_KEYS, what + ", SAVE and CANCEL")
    _below_above(got, EDIT_FIELDS + prios, EDIT_KEYS, what + ", the opened card")
    assert rig.probe("root.find(%s, 'objectName', 'cardEstimateField').text" % PANE) == "2 h", "the estimate's field is empty"
    _keep(rig, "shiftlog-opened-%s-%s" % ("x".join(map(str, size)) if size else "default", scale))
    rig.probe(PANE + ".endOrder(false)")
    rig.wait_probe(PANE + ".changing", "")
    return win


# a window lying down but narrow, and one under the window's least size
# (raised to it)
NARROW = ((900, 600),)
TINY = (1, 1)


def _least(rig):
    """The window's least size, at the text scale."""
    return tuple(rig.probe("[Tokens.t(432), Tokens.t(380)]"))


def _keep(rig, name):
    """A picture to look at, kept in the run's shots dir with
    RIG_KEEP_SHOTS=1."""
    if os.environ.get("RIG_KEEP_SHOTS") == "1":
        rig.shot(name)


def _lit_all_over(rig, win, card, key):
    """The key lights up under the pointer near each of its corners and
    in its middle. `card` None: a key of the pane's own, not a card's."""
    got = _boxes(rig, [key], card)[key]
    assert got, (card, key)
    rect = _rect(rig)
    # (a key down the page, or one the page has gone past: into view first)
    by = _bottom(got) + 12 - rect[3] if _bottom(got) + 12 > rect[3] else min(0, got[1] - 12)
    if by:
        page = "root.find(%s, 'objectName', 'shiftPage')" % PANE
        rig.probe("(function(p) { p.contentY = Math.max(p.originY, Math.min(p.originY + p.contentHeight - p.height, p.contentY + (%d))); })(%s)" % (by, page))
        got = _still(rig, lambda: _boxes(rig, [key], card)[key], "the key in view")
        assert got[1] >= 0 and _bottom(got) <= rect[3], (card, key, got, rect)
    x0, y0 = rect[0] + got[0], rect[1] + got[1]
    w, h = got[2], got[3]
    lit = LIT_JS % (PANE, json.dumps(card), json.dumps(key))
    for fx, fy in ((0.5, 0.5), (0, 0), (1, 0), (0, 1), (1, 1)):
        x = x0 + 3 + fx * (w - 6)
        y = y0 + 3 + fy * (h - 6)
        rig.move(round(x), round(y))
        rig.wait_probe(lit, True, 2)


# the user's screen: 1800 x 1125 at a scale of 1.6
CLIP_RIG = dict(FLOAT, scale=1.6)


def check_tabs_one_at_a_time(rig):
    """Under the header three tabs, WORK ORDERS first, then LOG and
    NOTES, and one shown at a time: the work orders' boxes with the cards
    and TAGS and OVERVIEW under them on WORK ORDERS alone, the log's parts
    on LOG alone. Its tab gives the new order's title the keys,
    LOG the entry line's. A search left on another tab is put away, the
    cards whole again."""
    _fresh(rig, [{"title": "Replace the fan"}, {"title": "Oil the door"}])
    mark = rig.mark()
    shown = PANE + ".shown().length"
    try:
        win = _open(rig)
        tabs = _still(rig, lambda: _boxes(rig, ["leaf-orders", "leaf-log", "leaf-notes"]), "the tabs")
        _one_line(tabs, ["leaf-orders", "leaf-log", "leaf-notes"], "the tabs")
        parts = ["logSide", "logEntry", "dayGlance", "dayFeed", "orderEntry", "orderRack", "orderSearch", "rackTab-tags", "card-o0", "card-o1"]
        orders_only = ["orderEntry", "orderRack", "orderSearch", "rackTab-tags", "card-o0", "card-o1"]
        log_only = ["logEntry", "dayGlance", "dayFeed"]

        def shows(got, on, off):
            assert all(got[n] for n in on) and not any(got[n] for n in off), got

        log = _still(rig, lambda: _boxes(rig, parts), "the log's tab")
        shows(log, log_only, orders_only)
        _orders_tab(rig, win)
        orders = _still(rig, lambda: _boxes(rig, parts), "the work orders' tab")
        shows(orders, orders_only, log_only)
        assert orders["logSide"][:3] == log["logSide"][:3], (log, orders)
        assert orders["card-o1"][1] >= _bottom(orders["orderRack"]) - 1 and orders["orderRack"][1] >= _bottom(orders["logSide"]), orders
        assert orders["orderEntry"][1] >= _bottom(tabs["leaf-orders"]), (tabs, orders)
        rig.click(*_at(rig, win, "leaf-notes"))
        rig.wait_probe("ShiftLog.leaf", "notes")
        notes = _boxes(rig, parts)
        shows(notes, [], orders_only + log_only)
        # a search, then another tab: put away
        _orders_tab(rig, win)
        rig.click(*_at(rig, win, "orderSearch"))
        rig.wait_probe(PANE + ".searching", True)
        rig.type("fan")
        rig.wait_probe(shown, 1)
        rig.click(*_at(rig, win, "leaf-log"))
        rig.wait_probe("ShiftLog.leaf", "log")
        rig.wait_probe(PANE + ".searching", False)
        assert rig.probe(shown) == 2
        rig.wait_probe("root.find(%s, 'objectName', 'logEntry').activeFocus" % PANE, True)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("ShiftLog.leaf = 'log'")
        _shut(rig)


def check_opens_on_work_orders(rig):
    """The window opens on WORK ORDERS whatever tab it was left on (open,
    toggle); asked for a day (today, day) it opens on the LOG, for the
    notes on NOTES; open on a window that is up leaves it on its tab."""
    _fresh(rig)
    try:
        for how, want in ((("open",), "orders"), (("toggle",), "orders"), (("today",), "log"),
                          (("day", "2026-12-18"), "log"), (("notes",), "notes"), (("open",), "orders")):
            assert rig.probe("ShiftLog.windowOpen") is False
            rig.probe("ShiftLog.leaf = %r" % ("log" if want != "log" else "orders"))
            rig.ipc("shiftlog", *how)
            rig.wait_probe(PANE + " !== null", True)
            assert rig.probe("ShiftLog.leaf") == want, (how, rig.probe("ShiftLog.leaf"), want)
            if want == "orders":
                rig.wait_probe("root.find(%s, 'objectName', 'orderEntry') !== null" % PANE, True)
            if how[0] == "day":
                assert rig.probe("ShiftLog.page") == "2026-12-18"
            # up already: open leaves it where it is
            rig.probe("ShiftLog.leaf = 'log'")
            rig.ipc("shiftlog", "open")
            assert rig.probe("ShiftLog.leaf") == "log", how
            _shut(rig)
    finally:
        rig.probe("ShiftLog.leaf = 'log'")
        _shut(rig)


@on_rig(**CLIP_RIG)
def check_card_layout(rig):
    """A card's title, description and band span the card, its keys lie
    in one row under them and over the ID line, the same opened to change
    (its fields across, SAVE and CANCEL in the row), and the priorities
    (to hang with and on the opened card) on one line, and the WORK
    ORDERS tab over the log's place, never beside it: at the window's own
    size (a clipboard's), at 1130 x 810, at 900 x 600 and at the window's
    least size, at text scale 1 and 1.2, on a screen at a scale of 1.6."""
    mark = rig.mark()
    try:
        for size in (None, (1130, 810)) + NARROW + (TINY,):
            for scale in (1, 1.2):
                _layout(rig, size, scale)
                _shut(rig)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("shiftlog", "close")
        rig.write_config({"appearance": {"fontScale": 1}})
        rig.wait_probe("Config.appearance.fontScale", 1, 15)
        rig.probe("Windows.forget('shiftlog')")
        rig.move(*REST)


# ---- one page, and the cards in groups by urgency ---------------------------

# most pressing first, as the groups lie
GROUPS = ["urgent", "high", "normal", "low"]
PAGE = "root.find(%s, 'objectName', 'shiftPage')" % PANE
# o0 urgent; o1, o2 priority; o3 to o8 routine; o9 low; o10 low, cleared
RACK = ([{"title": "Urgent one", "priority": "urgent", "description": "what it says"},
         {"title": "High one", "priority": "high"}, {"title": "High two", "priority": "high"}]
        + [{"title": "Routine %d" % i} for i in range(6)]
        + [{"title": "Low one", "priority": "low"},
           {"title": "Low done", "priority": "low", "open": False, "closed": 1797900500000}])
IN_GROUP = {"urgent": [0], "high": [2, 1], "normal": [8, 7, 6, 5, 4, 3], "low": [9, 10]}
RACK_PARTS = ["shiftHeader", "logSide", "orderEntry", "orderRack"]


def _sized_open(rig, size, how="today"):
    rig.probe("Windows.forget('shiftlog')")
    if size:
        rig.probe("(function(k) { k.openW = %d; k.openH = %d; return true; })(Windows.keeper('shiftlog'))" % size)
    win = _open(rig, how)
    rig.settle(0.5)
    return win


def _rack(rig):
    names = RACK_PARTS + ["group-" + g for g in GROUPS] + ["card-o%d" % i for i in range(len(RACK))]
    return _still(rig, lambda: _boxes(rig, names), "the rack")


def _inside(inner, outer):
    # (to the pixel either way: each is rounded on its own)
    return (inner[0] >= outer[0] - 1 and inner[1] >= outer[1] - 1
            and inner[0] + inner[2] <= outer[0] + outer[2] + 1 and _bottom(inner) <= _bottom(outer) + 1)


def _groups_lie(rig, win, what):
    """Lying down: the groups one under another, the most pressing at
    the top, each the rack's whole width; a group's cards in rows under
    its heading, as many to a row as have room, left to right, newest
    first and a cleared one last, the cards of a row one height."""
    w = win["rect"][2]
    t40, t16, t350 = rig.probe("[Tokens.t(40), Tokens.t(16), Tokens.t(350)]")
    cols = max(1, (w - t40 + t16) // (t350 + t16))
    assert rig.probe(PANE + ".grouped") is True, what
    assert rig.probe(PANE + ".rackColumns") == cols, (what, cols)
    got = _rack(rig)
    rack = got["orderRack"]
    boxes = [got["group-" + g] for g in GROUPS]
    assert all(boxes), (what, got)
    for g, b in zip(GROUPS, boxes):
        assert b[0] == rack[0] and b[2] == rack[2], "%s: %s is not the rack's width: %s in %s" % (what, g, b, rack)
    for i in range(1, 4):
        a, b = boxes[i - 1], boxes[i]
        assert b[1] >= _bottom(a), "%s: %s is not under %s: %s %s" % (what, GROUPS[i], GROUPS[i - 1], a, b)
    wide = (rack[2] - t16 * (cols - 1)) // cols
    for g, ids in IN_GROUP.items():
        cards = [got["card-o%d" % i] for i in ids]
        assert all(cards), (what, g, got)
        # (a group is its heading and the rows under it, to the next one's)
        head = got["group-" + g]
        after = GROUPS.index(g) + 1
        below = got["group-" + GROUPS[after]] if after < len(GROUPS) else None
        for c in cards:
            assert c[1] >= _bottom(head) and (below is None or _bottom(c) <= below[1]), \
                "%s: a card of %s is outside its group: %s under %s, over %s" % (what, g, c, head, below)
            assert c[2] == wide, "%s: a card of %s is %s wide, not %s" % (what, g, c[2], wide)
        # in rows, left to right: the nth is in column n of row n over cols
        rows = [cards[i:i + cols] for i in range(0, len(cards), cols)]
        for n, row in enumerate(rows):
            assert len({c[1] for c in row}) == 1 and len({c[3] for c in row}) == 1, "%s: a row of %s is not level, or not one height: %s" % (what, g, row)
            assert [c[0] for c in row] == [rack[0] + k * (wide + t16) for k in range(len(row))], "%s: a row of %s is not left to right: %s" % (what, g, row)
            if n:
                assert row[0][1] >= _bottom(rows[n - 1][0]), "%s: a row of %s is not under the one before: %s" % (what, g, rows)
    return cols, got


# the changes Ctrl+Z could take back forgotten, as when they are too many
# back, or the shell ends
FORGET = "(s => { s.done = []; s.undone = []; s.sweep(); return true; })(ShiftLog.steps)"


def _trashed(rig):
    """What is in the rig's own trash, by name."""
    try:
        return sorted(os.listdir(os.path.join(rig.dir, "data", "Trash", "files")))
    except OSError:
        return []


@on_rig(**FLOAT)
def check_files_on_an_order(rig):
    """Any file onto an order, over IPC and from the card's paper clip: a
    copy, named as it was, that stays when the file goes; a picture among
    the pictures. Its row says its name and size, a click opens it, the
    mark at its end, held (not clicked), takes it off, into the trash once
    Ctrl+Z can't bring it back. A
    folder, nothing there and one over 100 MB are refused in words. What
    a file of orders names outside the folder is not taken."""
    mark = rig.mark()
    # (an order from before there were files has no key for them; one that
    # says it has, elsewhere)
    _fresh(rig, [{"title": "The pump"}, {"title": "The fan", "files": ["../shiftlog.json", "a1/../../x", "a1/..", "/etc/passwd", "a1b2/on the other laptop.txt"]}])
    assert rig.probe("ShiftLog.orders[0].files === undefined") is True
    assert rig.probe("ShiftLog.orders[1].files") == ["a1b2/on the other laptop.txt"]
    odd = "it's $(odd) & é.pdf"
    for name, what in ((odd, "%PDF-1.4 the report"), ("run.log", "it ran\n" * 300)):
        with open(os.path.join(rig.home, name), "w") as out:
            out.write(what)
    with open(os.path.join(rig.home, "disk.img"), "wb") as out:
        out.truncate(100000001)
    _png(os.path.join(rig.home, "shot.png"), 96, 64, (200, 120, 40))
    files = lambda: rig.probe("ShiftLog.orders[0].files ?? []")  # noqa: E731
    card = "root.find(%s, 'objectName', 'card-o0')" % PANE
    try:
        assert rig.ipc("shiftlog", "files", "o0") == "no files"
        assert rig.ipc("shiftlog", "attach", "o0", os.path.join(rig.home, "disk.img")).startswith("over 100 MB")
        assert rig.ipc("shiftlog", "attach", "o0", rig.home).startswith("not a file")
        assert rig.ipc("shiftlog", "attach", "o0", rig.home + "/none").startswith("no such file")
        assert rig.ipc("shiftlog", "attach", "o0", "run.log") == "give the file's full path"
        assert rig.ipc("shiftlog", "attach", "o0", os.path.join(rig.home, odd)) == "attaching to: The pump"
        rig.wait_for(lambda: len(files()) == 1, what="the file on the order")
        kept = rig.ipc("shiftlog", "files", "o0")
        assert kept == rig.state_path("shiftlog-files/" + files()[0]) and os.path.basename(kept) == odd, kept
        os.remove(os.path.join(rig.home, odd))
        with open(kept) as f:
            assert f.read() == "%PDF-1.4 the report"
        assert odd in rig.ipc("shiftlog", "report", "o0")
        rig.wait_for(lambda: rig.read_state("shiftlog.json")["orders"][0].get("files") == files(), what="the log's file")
        # the paper clip: two picked, one of them a picture
        win = _open(rig, "open")
        assert rig.probe("root.find(root.find(%s, 'objectName', 'card-o1'), 'objectName', 'enclosureSize').text" % PANE) == "MISSING"
        rig.click(*_at(rig, win, "cardAttach", top=card))
        rig.wait_probe("FilePicker.requests.map(r => [r.mode, r.title])", [["many", "Attach to: The pump"]])
        rig.probe("FilePicker.requests[0].take(%s, false, [])" % json.dumps([os.path.join(rig.home, n) for n in ("run.log", "shot.png")]))
        rig.wait_for(lambda: len(files()) == 2 and len(rig.probe("ShiftLog.orders[0].shots")) == 1, what="the two picked on the order")
        rows = "Array.from(%s.children).filter(r => r.file).map(r => [r.store.name(r.file), root.find(r, 'objectName', 'enclosureSize').text])" % (
            "root.find(%s, 'objectName', 'cardFiles')" % card)
        rig.wait_probe(rows, [[odd, "19 B"], ["run.log", "2.1 KB"]])
        _keep(rig, "shiftlog-files")
        # a click opens the copy
        rig.click(*_at(rig, win, "enclosureName", top=card))
        rig.wait_for(lambda: [c for c in rig.stub_calls("xdg-open") if c["args"] == [kept]], what="the copy opened")
        # the mark: a click leaves it, held it goes
        off = _at(rig, win, "enclosureOff", top=card)
        rig.click(*off)
        rig.settle(0.8)
        assert len(files()) == 2 and os.path.exists(kept)
        rig.pointer.press()
        try:
            rig.wait_for(lambda: [f.split("/", 1)[1] for f in files()] == ["run.log"], what="the file taken off")
        finally:
            rig.pointer.release()
        rig.settle(0.5)
        assert _trashed(rig) == [] and os.path.exists(kept), "gone while Ctrl+Z could bring it back"
        rig.probe(FORGET)
        rig.wait_for(lambda: _trashed(rig) == [odd], what="its copy in the trash")
        rig.wait_for(lambda: not os.path.exists(os.path.dirname(kept)), what="its folder gone")
        assert os.path.exists(os.path.join(rig.home, "run.log"))
        # scrapped, the order's names go to the archive, its files to the trash
        assert rig.ipc("shiftlog", "scrap", "o0") == "scrapped: The pump"
        rig.wait_for(lambda: "run.log" in _trashed(rig), what="the order's file in the trash")
        old = rig.wait_for(lambda: [o for o in rig.read_state("shiftlog-archive.json")["orders"] if o["id"] == "o0"][0], what="the order in the archive")
        assert [f.split("/", 1)[1] for f in old["files"]] == ["run.log"], old
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


# a description as an agent hands one in, a whole document (15 KB)
PAPER = "# Work order\n\nWhat it is for.\n\n" + "\n".join(
    "## Part %d\n\n%s\n\n- one\n- **two**\n" % (i, "The pump of the second loop runs over its rated speed. " * 4) for i in range(60)) + "\nTHE END OF IT"
NOTED = "It squeals:\nonly under load\n\n- at **2,000 rpm**\n- when cold\n\n```sh\npump --loop 2 \\\n  --slow\n```"


@on_rig(**FLOAT)
def check_description_laid_out_as_markdown(rig):
    """A card's description is Markdown laid out: a list, a block of code
    copied as written, a line break where one was typed. A document of
    15 KB shows its first lines, no more of it laid out, until SHOW ALL;
    SHOW LESS, pressed at its foot, leaves its card in view. The pencil
    opens the plain words."""
    mark = rig.mark()
    _fresh(rig, [{"title": "The paper", "description": PAPER, "priority": "high"}, {"title": "The noise", "description": NOTED},
                 {"title": "Says nothing"}])
    says = "root.find(root.find(%s, 'objectName', 'card-%%s'), 'objectName', 'cardSays')" % PANE
    words = r"""(function(top) {
        const out = [];
        const walk = i => { if (i.objectName === 'replyProse') out.push('p:' + i.getText(0, i.length).replace(/[\u2028\u2029]/g, '|')); if (i.objectName === 'replyCode') out.push('c:' + i.getText(0, i.length).replace(/[\u2028\u2029]/g, '|')); for (const k of i.children || []) walk(k); };
        walk(top);
        return out;
    })(%s)"""
    try:
        win = _open(rig, "open")
        got = rig.probe(words % (says % "o1"))
        assert got[0] == "p:It squeals:|only under load", got
        assert any(g.startswith("p:") and "2,000 rpm" in g and "**" not in g for g in got), got
        assert got[-1] == "c:pump --loop 2 \\|  --slow", got
        assert _boxes(rig, ["cardSaysBox", "cardHeading"], "card-o2")["cardSaysBox"] is None
        # the paper: cut, and only its start laid out
        box = _still(rig, lambda: _boxes(rig, ["cardSaysBox", "cardUnfold", "cardTag"], "card-o0"), "the paper's card")
        assert box["cardUnfold"] and box["cardSaysBox"][3] < 200 and box["cardUnfold"][1] >= _bottom(box["cardSaysBox"]), box
        assert box["cardTag"][1] >= _bottom(box["cardUnfold"]), box
        assert len("".join(rig.probe(words % (says % "o0")))) < 2500
        assert _boxes(rig, ["cardUnfold"], "card-o1")["cardUnfold"] is None
        rig.click(*_at(rig, win, "cardUnfold"))
        rig.wait_for(lambda: rig.probe(words % (says % "o0"))[-1] == "p:THE END OF IT", what="all of the paper")
        tall = _still(rig, lambda: _boxes(rig, ["cardSaysBox"], "card-o0"), "the paper open")["cardSaysBox"][3]
        assert tall > 3000, tall
        # shut again from its foot: its card is what is on show
        rig.probe("(function(p) { p.contentY = p.originY + %s.mapToItem(p.contentItem, 0, 0).y + %d - p.height / 2 - p.originY; return true; })(%s)" % (says % "o0", tall, PAGE))
        rig.click(*_at(rig, win, "cardUnfold"))
        rig.wait_for(lambda: _boxes(rig, ["cardSaysBox"], "card-o0")["cardSaysBox"][3] < 200, what="the paper shut")
        card = _still(rig, lambda: _boxes(rig, [], "card-o0")["card"], "its card")
        assert 0 <= card[1] < win["rect"][3], (card, win["rect"])
        # changed as the plain words it is
        rig.probe(PANE + ".beginOrder(ShiftLog.orders.find(o => o.id === 'o1'))")
        rig.wait_probe(PANE + ".changing", "o1")
        assert rig.probe("root.find(%s, 'objectName', 'cardDescription').text" % PANE) == NOTED
        rig.probe(PANE + ".endOrder(true)")
        assert rig.probe("ShiftLog.orders.find(o => o.id === 'o1').description") == NOTED
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_a_box_in_a_description_is_ticked(rig):
    """A box of a task list in a card's description, pressed, is written
    into the description, that letter and no more: with one in a block of
    code, which is none, and a heading before it, which a card lays out
    smaller than it is written."""
    said = "# Before the run\n- [x] rods in\n- [ ] feedwater\n\n```\n- [ ] not one\n```\n- [ ] turbine\n  tripped"
    _fresh(rig, [{"title": "The list", "description": said}])
    boxes = """(function(top) {
        const out = [];
        const walk = i => { if (i.objectName === 'taskBox' && i.visible) { const p = i.mapToItem(null, i.width / 2, i.height / 2); out.push([i.on, p.x, p.y]); } for (const k of i.children || []) walk(k); };
        walk(top);
        return out;
    })(root.find(%s, 'objectName', 'cardSays'))""" % PANE
    description = "ShiftLog.orders.find(o => o.id === 'o0').description"
    try:
        _open(rig, "open")
        got = _still(rig, lambda: rig.probe(boxes), "the boxes")
        assert [b[0] for b in got] == [True, False, False], got
        rect = _rect(rig)
        rig.click(round(rect[0] + got[2][1]), round(rect[1] + got[2][2]))
        rig.wait_probe(description, said.replace("[ ] turbine", "[x] turbine"), 5)
        rig.wait_for(lambda: [b[0] for b in rig.probe(boxes)] == [True, False, True], 5, what="the third box ticked")
        assert rig.probe(PANE + ".changing") == "", "the press opened the card to change"
    finally:
        _shut(rig)


@on_rig(**FLOAT)
def check_a_tag_is_headed_by_its_signal_words(rig):
    """A hanging tag's words go by its priority: DANGER on an urgent one
    alone, CAUTION on a priority one, REPAIR on a routine or a low one;
    a cleared one says CLEARED."""
    _fresh(rig, [{"title": p, "priority": p, "open": o, "closed": 0 if o else 1797900500000}
                 for p, o in (("urgent", True), ("high", True), ("normal", True), ("low", True), ("urgent", False))])
    try:
        _open(rig, "open")
        for i, want in enumerate(("DANGER · DO NOT OPERATE · URGENT", "CAUTION · DO NOT OPERATE · PRIORITY",
                                  "REPAIR · ROUTINE", "REPAIR · LOW", "CLEARED · URGENT")):
            rig.wait_probe("root.find(root.find(%s, 'objectName', 'card-o%d'), 'objectName', 'cardStatus')?.text" % (PANE, i), want, 5)
        _keep(rig, "tag-words")
    finally:
        _shut(rig)


@on_rig(**FLOAT)
def check_one_page_and_groups_by_urgency(rig):
    """The WORK ORDERS tab is one page: the header, the new order's boxes
    and the cards go up together under a mouse wheel, and a card that is
    sought comes into view, from the LOG tab too. The boxes keep one
    height whatever the window's. In
    a window lying down the cards hang in groups by urgency, one group
    under another, each a heading the page's width and its cards in rows
    under it (as many to a row as there is room for, a row's cards one
    height), each heading with how many hang there, a cleared card last
    in its group and not counted; standing up they are one to a row with
    no headings. A card's description is in the labels' grey, a shade under
    its title's."""
    mark = rig.mark()
    _fresh(rig, RACK)
    try:
        boxes_height = rig.probe("Tokens.t(248)")
        # ---- lying down, wide: four cards to a row
        win = _sized_open(rig, (1700, 760), "open")
        cols, got = _groups_lie(rig, win, "1700 x 760")
        assert cols == 4, cols
        tally = "root.find(root.find(%s, 'objectName', 'group-%%s'), 'objectName', 'groupTally').text" % PANE
        assert [rig.probe(tally % g) for g in GROUPS] == ["01", "02", "06", "01"]
        assert got["logSide"][3] == boxes_height, (got["logSide"], boxes_height)
        assert got["orderEntry"], got
        assert got["orderRack"][1] >= _bottom(got["logSide"]) and got["orderRack"][2] == got["logSide"][2], got
        says = "root.find(%s, 'objectName', 'cardSays').ink" % PANE
        assert rig.probe("Qt.colorEqual(%s, Colours.label) && !Qt.colorEqual(%s, Colours.text)" % (says, says)) is True
        _shut(rig)
        # ---- lying down, narrower: fewer cards to a row
        win = _sized_open(rig, (1130, 640), "open")
        cols, got = _groups_lie(rig, win, "1130 x 640")
        assert 1 < cols < 4, cols
        assert got["logSide"][3] == boxes_height, (got["logSide"], boxes_height)
        # one page: more of it than the window shows, and a wheel over a
        # card takes the header, the boxes and the card up as one
        high, shown = rig.probe("[%s.contentHeight, %s.height]" % (PAGE, PAGE))
        assert high > shown + 100, (high, shown)
        # (a list: its top is its origin, over 0 by the sheet's height)
        top = "(%s.contentY - %s.originY)" % (PAGE, PAGE)
        assert rig.probe(top) == 0
        rig.move(*_at(rig, win, "card-o0"))
        rig.wheel(2)
        rig.wait_for(lambda: rig.probe(top) > 0, 5, what="the page to scroll")
        after = _rack(rig)
        by = round(rig.probe(top))
        for n in ("shiftHeader", "logSide", "orderRack", "card-o0"):
            assert abs(got[n][1] - after[n][1] - by) <= 1, "%s did not go up with the page (%s): %s to %s" % (n, by, got[n], after[n])
        # a card that is sought comes into view (the oldest routine one,
        # at the foot of its group)
        rig.probe("%s.contentY = %s.originY" % (PAGE, PAGE))
        assert _bottom(_rack(rig)["card-o3"]) > shown, "the card is in view before it is sought"
        # (from another tab, which has no cards: WORK ORDERS comes up)
        rig.probe("ShiftLog.leaf = 'log'")
        rig.wait_for(lambda: _boxes(rig, ["card-o3"])["card-o3"] is None, 5, what="the cards to go with their tab")
        rig.probe("ShiftLog.sought = 'o3'")

        def in_view():
            c = _boxes(rig, ["card-o3"])["card-o3"]
            return c and c[1] >= 0 and _bottom(c) <= shown

        rig.wait_for(in_view, 5, what="the sought card to come into view")
        rig.probe("ShiftLog.sought = ''")
        _shut(rig)
        # ---- standing up: one to a row, in the search's order, no headings
        win = _sized_open(rig, (620, 900), "open")
        assert rig.probe(PANE + ".grouped") is False
        got = _rack(rig)
        assert got["logSide"][3] == boxes_height, (got["logSide"], boxes_height)
        assert got["orderEntry"], got
        assert not any(got["group-" + g] for g in GROUPS), got
        assert rig.spot("objectName", "groupHead", top=PANE) is None
        order = rig.probe(PANE + ".shown().map(o => o.id)")
        assert order == ["o0", "o2", "o1", "o8", "o7", "o6", "o5", "o4", "o3", "o9", "o10"], order
        cards = [got["card-" + i] for i in order]
        assert all(cards), got
        assert len({c[0] for c in cards}) == 1 and all(c[2] == got["orderRack"][2] for c in cards), cards
        gap = rig.probe("Tokens.t(8)")
        for a, b in zip(cards, cards[1:]):
            assert b[1] == _bottom(a) + gap, "the cards are not one under another, %s apart: %s" % (gap, cards)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("ShiftLog.sought = ''")
        rig.ipc("shiftlog", "close")
        rig.probe("Windows.forget('shiftlog')")
        rig.move(*REST)


def _day_log(rig):
    """Today's page and yesterday's as the checks of the strip have them:
    the time of day (ms) of today's and yesterday's start."""
    today = rig.probe("ShiftLog.todayKey()")
    before = rig.probe("ShiftLog.shift(ShiftLog.todayKey(), -1)")
    start = rig.probe("ShiftLog.day(%r).getTime()" % today)
    eve = rig.probe("ShiftLog.day(%r).getTime()" % before)
    return today, before, start, eve


HOUR = 3600000


@on_rig(**CLIP_RIG)
def check_log_and_notes_fill_the_window(rig):
    """On the LOG the entry line is right under the tabs, over the day's
    notes; under those the day's strip and the box with the journal,
    whose foot is the window's (less its margin), each the whole width
    standing up; lying down with room for two columns the strip and the
    box are beside the notes, each column down to the foot. The notes have
    the most room. NOTES fills the window from the tabs to the foot. No
    page to scroll in either; in the least window the log keeps its least
    heights and scrolls. At text scale 1 and 1.35."""
    _fresh(rig, [{"title": "Replace the fan"}])
    mark = rig.mark()
    names = ["leaf-log", "logEntry", "logBox", "dayGlance", "dayFeed", "logSide"]
    try:
        for scale in (1, 1.35):
            rig.write_config({"appearance": {"fontScale": scale}})
            rig.wait_probe("Config.appearance.fontScale", scale, 15)
            foot = rig.probe("Tokens.t(16)")
            for size in (None, (1300, 800), TINY):
                what = "%s at text scale %s" % (size or "the clipboard", scale)
                win = _sized_open(rig, size)
                wide, high = win["rect"][2:]
                got = _still(rig, lambda: _boxes(rig, names), "the log")
                assert all(got[n] for n in names), (what, got)
                entry, box, glance, feed = (got[n] for n in names[1:5])
                assert 0 <= entry[1] - _bottom(got["leaf-log"]) <= foot, (what, got)
                assert 0 <= box[1] - _bottom(entry) <= foot and box[0] == entry[0] and box[2] == entry[2], (what, got)
                assert feed[1] >= _bottom(glance) and feed[0] == glance[0] and feed[2] == glance[2], (what, got)
                over = rig.probe("%s.contentHeight - %s.height" % (PAGE, PAGE))
                if size == (1300, 800):
                    assert glance[0] >= box[0] + box[2] and abs(glance[1] - entry[1]) <= 1, (what, got)
                    assert abs(_bottom(box) - _bottom(feed)) <= 1, (what, got)
                else:
                    assert glance[1] >= _bottom(box) and box[2] == feed[2] == got["logSide"][2], (what, got)
                    assert box[3] >= feed[3], "%s: the notes have less room than the journal: %s" % (what, got)
                if size == TINY:
                    assert over > 0 and box[3] >= rig.probe("Tokens.t(120)") and feed[3] >= rig.probe("Tokens.t(100)"), (what, over, got)
                else:
                    assert abs(high - foot - _bottom(feed)) <= 1.5 and over <= 0.5, (what, over, high, got)
                _keep(rig, "shiftlog-log-%s-%s" % ("x".join(map(str, size)) if size else "default", scale))
                rig.click(*_at(rig, win, "leaf-notes"))
                rig.wait_probe("ShiftLog.leaf", "notes")
                got = _still(rig, lambda: _boxes(rig, ["leaf-notes", "logBox", "notesPage"]), "the notes")
                assert got["logBox"][2] == wide - 2 * rig.probe("Tokens.t(20)"), (what, wide, got)
                assert 0 <= got["logBox"][1] - _bottom(got["leaf-notes"]) <= foot, (what, got)
                assert _inside(got["notesPage"], got["logBox"]), (what, got)
                if size != TINY:
                    assert abs(high - foot - _bottom(got["logBox"])) <= 1.5, (what, high, got)
                _shut(rig)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("shiftlog", "close")
        rig.write_config({"appearance": {"fontScale": 1}})
        rig.wait_probe("Config.appearance.fontScale", 1, 15)
        rig.probe("Windows.forget('shiftlog')")
        rig.probe("ShiftLog.leaf = 'log'")
        rig.move(*REST)


@on_rig(**FLOAT)
def check_day_at_a_glance(rig):
    """The strip on the LOG has a mark for each note, order hung, order
    cleared and annunciator trip of the day on show, at its time, and none
    of another day's; the counts under it say how many of each. The mark
    under the pointer is named in the heading and lit. A press on a note's
    mark brings the note into view, lit; on an order's opens its card on
    WORK ORDERS, on a trip's the alarm history. The present time's line is on today alone, at the minute.
    Another day has its own marks, and its orders and trips as lines in
    the box, a click on an order's opening it."""
    today, before, start, eve = _day_log(rig)
    orders = [
        {"title": "Hung today", "created": start + 9 * HOUR},
        {"title": "Done today", "created": eve + 6 * HOUR, "open": False, "closed": start + 11 * HOUR},
        {"title": "Done before", "created": eve + 7 * HOUR, "open": False, "closed": eve + 20 * HOUR},
    ]
    # (more notes than the page shows at once, the sought one the last)
    log = {today: [{"id": "n%02d" % i, "at": "%02d:30" % i, "text": "note %d" % i} for i in range(24)],
           before: [{"id": "y0", "at": "06:00", "text": "<b>began</b>"}]}
    _fresh(rig, orders, log)
    was = rig.probe("Alarms.history")
    trips = [{"at": start + 15 * HOUR, "ev": "trip", "key": "units", "legend": "UNIT FAILED", "what": "", "detail": "a.service", "warn": False},
             {"at": start + 16 * HOUR, "ev": "ack", "key": "units", "legend": "UNIT FAILED", "what": "", "detail": "", "warn": False},
             {"at": eve + 15 * HOUR, "ev": "trip", "key": "load", "legend": "HIGH LOAD", "what": "", "detail": "", "warn": True}]
    rig.probe("(Alarms.history = %s, 1)" % json.dumps(trips))
    mark = rig.mark()
    glance = "root.find(%s, 'objectName', 'dayGlance')" % PANE
    seen = glance + ".events.map(e => [e.kind, e.at, e.id])"
    says = "root.find(%s, 'objectName', 'glanceSays').text" % PANE
    tally = lambda: [rig.probe("root.find(%s, 'objectName', 'tally-%s').text" % (PANE, k)) for k in ("entry", "hung", "cleared", "trip")]  # noqa: E731
    try:
        win = _sized_open(rig, (620, 900))
        got = rig.probe(seen)
        assert [e for e in got if e[0] != "entry"] == [["hung", "09:00", "o0"], ["cleared", "11:00", "o1"], ["trip", "15:00", "units"]], got
        assert len([e for e in got if e[0] == "entry"]) == 24, got
        assert tally() == ["24 ENTRIES", "1 HUNG", "1 CLEARED", "1 TRIP"], tally()
        # each at its time: the day's hours are even along the strip
        at = _boxes(rig, ["glanceStrip", "mark-hung-o0", "mark-cleared-o1", "mark-trip-units", "mark-entry-n00", "glanceNow"])
        middle = {n: b[0] + b[2] / 2 for n, b in at.items() if b and n != "card"}
        hour = (middle["mark-trip-units"] - middle["mark-hung-o0"]) / 6
        assert hour > 15 and abs(middle["mark-cleared-o1"] - middle["mark-hung-o0"] - 2 * hour) <= 1.5, middle
        assert abs(middle["mark-hung-o0"] - middle["mark-entry-n00"] - 8.5 * hour) <= 1.5, middle
        rows = [at[n][1] for n in ("mark-entry-n00", "mark-hung-o0", "mark-cleared-o1", "mark-trip-units")]
        assert rows == sorted(set(rows)), "the kinds are not each in a lane of its own: %s" % at
        now = rig.probe("Time.now.getHours() + Time.now.getMinutes() / 60")
        assert abs(middle["glanceNow"] - middle["mark-hung-o0"] - (now - 9) * hour) <= 2, (now, middle)
        # the pointer on one
        assert rig.probe(says) == "THE DAY AT A GLANCE"
        rig.move(*_at(rig, win, "mark-trip-units"))
        rig.wait_probe(says, "15:00  TRIP  UNIT FAILED: a.service")
        assert rig.probe("root.find(%s, 'objectName', 'mark-trip-units').lit" % PANE) is True
        # (pressed, a trip's opens the alarm history)
        rig.click(*_at(rig, win, "mark-trip-units"))
        rig.wait_probe("ShellState.alarmHistoryOpen", True)
        rig.ipc("alarm-history", "close")
        rig.wait_probe("ShellState.alarmHistoryOpen", False)
        rig.move(*REST)
        rig.wait_probe(says, "THE DAY AT A GLANCE")
        # a note's: into view, lit
        box = _boxes(rig, ["logBox"])["logBox"]
        last = lambda: _boxes(rig, ["note-n23"])["note-n23"]  # noqa: E731
        assert not last() or _bottom(last()) > _bottom(box), "the last note is in view already"
        rig.click(*_at(rig, win, "mark-entry-n23"))
        rig.wait_probe(PANE + ".litNote", "n23")
        rig.wait_for(lambda: last() and _inside(last(), box), 5, what="the note in view")
        rig.wait_probe(PANE + ".litNote", "", 6)
        # an order's: its card, on its tab
        rig.click(*_at(rig, win, "mark-cleared-o1"))
        rig.wait_probe("[ShiftLog.leaf, ShiftLog.sought]", ["orders", "o1"])
        rig.wait_for(lambda: _boxes(rig, ["card-o1"])["card-o1"], 5, what="the order's card")
        # shut while the card is still lit, the window opened for the day is
        # on the LOG, not turned to that card
        rig.ipc("shiftlog", "close")
        rig.wait_probe(PANE + " === null", True)
        win = _open(rig)
        assert rig.probe("[ShiftLog.leaf, ShiftLog.sought]") == ["log", ""]
        # the day before: its own, the journal's box its orders and trips
        rig.probe("(ShiftLog.leaf = 'log', ShiftLog.page = %r)" % before)
        rig.wait_probe(seen, [["entry", "06:00", "y0"], ["hung", "06:00", "o1"], ["hung", "07:00", "o2"], ["trip", "15:00", "load"], ["cleared", "20:00", "o2"]])
        assert tally() == ["1 ENTRY", "2 HUNG", "1 CLEARED", "1 TRIP"], tally()
        got = _still(rig, lambda: _boxes(rig, ["glanceNow", "feedLines", "feedWhole", "turn-hung-o1", "turn-hung-o2", "turn-trip-load", "turn-cleared-o2"]), "the day before")
        assert not got["glanceNow"] and not got["feedLines"] and not got["feedWhole"], got
        lines = [got[n] for n in ("turn-hung-o1", "turn-hung-o2", "turn-trip-load", "turn-cleared-o2")]
        assert all(lines) and [b[1] for b in lines] == sorted(b[1] for b in lines), got
        rig.click(*_at(rig, win, "turn-hung-o2"))
        rig.wait_probe("[ShiftLog.leaf, ShiftLog.sought]", ["orders", "o2"])
        # not worked out while another tab is up
        assert rig.probe(PANE + ".events.length") == 0
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("(Alarms.history = %s, ShiftLog.sought = '', ShiftLog.leaf = 'log', ShiftLog.page = ShiftLog.todayKey(), 1)" % json.dumps(was))
        rig.ipc("shiftlog", "close")
        rig.probe("Windows.forget('shiftlog')")
        rig.move(*REST)


# ---- its first size: a clipboard's ------------------------------------------

# a clipboard's board, 9 x 12.5 in: the shape of the window's first float
# in a login session, portrait
CLIPBOARD = 9 / 12.5
# the share of the height the bar and the frame leave that it takes
CLIPBOARD_HEIGHT = 0.88
KEEPER = "Windows.keeper('shiftlog')"
KEPT = "[%s.openW, %s.openH]" % (KEEPER, KEEPER)
# what tells one login session from the next (services/Windows.qml), and
# the files the shells of a session keep beside it
SESSION_FILE = "criticality-windows-session"
RUNTIME_FILES = (SESSION_FILE, "criticality-assistant-window", "criticality-assistant-plate")


def _clipboard(rig):
    """The size the window first floats at, as the shell works it out:
    CLIPBOARD_HEIGHT of what the bar and the frame leave of the screen's
    height (sway's workspace, which is the screen less their zones), the
    width in a clipboard's shape, the two held to that room in it. No
    lower than the window's least size."""
    room = rig.usable_area()[2:]
    h = max(int(room[1] * CLIPBOARD_HEIGHT + 0.5), _least(rig)[1])
    w = h * CLIPBOARD
    k = min(1.0, room[0] / w, room[1] / h)
    return (int(w * k + 0.5), int(h * k + 0.5))


def _sized(rig, want, what):
    """The window's size in sway once it is `want`, within a pixel (a
    scale of 1.6 may round a logical pixel)."""
    def read():
        found = [tuple(w["rect"][2:]) for w in rig.windows() if w["title"] == "Shift Log"]
        return found[0] if found and abs(found[0][0] - want[0]) <= 1 and abs(found[0][1] - want[1]) <= 1 else None

    return rig.wait_for(read, 15, what="the shift log at %r %s (it is %r)" % (
        tuple(want), what, [w["rect"] for w in rig.windows() if w["title"] == "Shift Log"]))


def _new_session(rig, sizes):
    """The shell started as a new login session starts it (a new
    $XDG_RUNTIME_DIR: no session file, and none of the files the shells
    before kept there), with these sizes in windows.json from the session
    before."""
    rig.stop_shell("TERM")
    rig.write_state("windows.json", sizes)
    for name in {*RUNTIME_FILES, *(f for f in os.listdir(rig.run_dir) if f.startswith("criticality-window"))}:
        try:
            os.remove(os.path.join(rig.run_dir, name))
        except FileNotFoundError:
            pass
    rig.start_shell()
    rig.wait_probe("Windows.begun", True, 10)


def _shut_window(rig):
    rig.ipc("shiftlog", "close")
    rig.wait_probe("ShiftLog.windowOpen", False)
    rig.wait_for(lambda: not [w for w in rig.windows() if w["title"] == "Shift Log"], 10, what="the window to go")


def _first_float(rig, what):
    """Opened with no size kept: at a clipboard's shape, in the room."""
    want = _clipboard(rig)
    room = rig.usable_area()[2:]
    assert want[0] <= room[0] and want[1] <= room[1], (want, room)
    assert abs(want[0] - CLIPBOARD * want[1]) <= 1, want
    rig.ipc("shiftlog", "open")
    rig.wait_probe("ShiftLog.windowOpen", True)
    got = _sized(rig, want, what)
    assert abs(got[0] - CLIPBOARD * got[1]) <= 1, "%s: %r is not a clipboard's shape" % (what, got)
    assert got[0] <= room[0] and got[1] <= room[1], "%s: %r is not in the room %r" % (what, got, room)
    return got


@on_rig(**CLIP_RIG)
def check_window_first_floats_at_a_clipboard(rig):
    """The first time in a login session the window floats (it opens
    floating), it is a clipboard's shape, 9 x 12.5, and most of the
    screen's height: whatever size the session before left for it in
    windows.json (the size the earlier builds kept too). From then on it
    opens at the size you last gave it, after a restart of the shell
    too; the next session, a clipboard again. Another app's size is kept
    from one session to the next. At text scale 1.2 it is the same
    shape, in the room the grown bar and frame leave."""
    storage = "[Windows.keeper('storage').openW, Windows.keeper('storage').openH]"
    file_ = lambda key: (rig.read_state("windows.json") or {}).get(key)
    mark = rig.mark()
    try:
        _fresh(rig)
        # the session before left a size for it (as the earlier builds
        # kept one), and one for the storage window
        _new_session(rig, {"shiftlog": [1130, 810], "storage": [900, 640]})
        mark = rig.mark()
        assert rig.probe("Windows.newSession") is True
        assert rig.probe(storage) == [900, 640], rig.probe(storage)
        assert rig.probe(KEPT) == [0, 0], "a new session took the size of the one before: %r" % (rig.probe(KEPT),)
        rig.wait_for(lambda: file_("shiftlog") is None and file_("storage") == [900, 640], 5,
                     what="windows.json without the shift log's size (%r)" % (rig.read_state("windows.json"),))
        first = _first_float(rig, "as it first floats")
        _keep(rig, "shiftlog-clipboard-1.6")
        # untouched, it keeps none
        rig.settle(1.2)
        _shut_window(rig)
        rig.settle(0.5)
        assert rig.probe(KEPT) == [0, 0], rig.probe(KEPT)
        # resized by you (once the size it came up at is settled): kept
        # as it closes, and opened at
        give = (first[0] + 260, first[1] - 120)
        rig.ipc("shiftlog", "open")
        rig.wait_probe("ShiftLog.windowOpen", True)
        _sized(rig, first, "as it opens again")
        rig.settle(1.0)
        rig.swaymsg('[title="^Shift Log$"] resize set %d %d' % give)
        _sized(rig, give, "resized")
        rig.wait_probe(KEEPER + ".place?.w ?? 0", give[0], 5)
        _shut_window(rig)
        rig.wait_probe(KEPT, list(give), 5)
        rig.wait_for(lambda: file_("shiftlog") == list(give), 5, what="the size in windows.json (%r)" % (rig.read_state("windows.json"),))
        rig.ipc("shiftlog", "open")
        rig.wait_probe("ShiftLog.windowOpen", True)
        _sized(rig, give, "opened again")
        _shut_window(rig)
        # the shell started again in the same session: the same size
        rig.restart_shell()
        rig.wait_probe(KEPT, list(give), 10)
        assert rig.probe("Windows.newSession") is False
        rig.ipc("shiftlog", "open")
        rig.wait_probe("ShiftLog.windowOpen", True)
        _sized(rig, give, "after a restart of the shell")
        _shut_window(rig)
        # the next session: a clipboard again, and the storage window's
        # size as it was
        _new_session(rig, {"shiftlog": list(give), "storage": [900, 640]})
        mark = rig.mark()
        assert rig.probe(KEPT) == [0, 0] and rig.probe(storage) == [900, 640], (rig.probe(KEPT), rig.probe(storage))
        _first_float(rig, "in the next session")
        _shut_window(rig)
        # at text scale 1.2 (the bar and the frame grown): the same shape
        rig.write_config({"appearance": {"fontScale": 1.2}})
        rig.wait_probe("Tokens.ui", 1.1, 15)
        _first_float(rig, "at text scale 1.2")
        _keep(rig, "shiftlog-clipboard-1.6-text-1.2")
        _shut_window(rig)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("shiftlog", "close")
        rig.write_config({"appearance": {"fontScale": 1}})
        rig.wait_probe("Config.appearance.fontScale", 1, 15)
        rig.probe("Windows.forget('')")


def check_window_size_holds_onto_the_first_build_that_floats_a_clipboard(rig):
    """The first shell of this build, started by a restart within a login
    session (no session file yet, but the assistant's kept files there),
    keeps the size you gave the shift log in windows.json: it is no new
    session. Only the next login floats a clipboard."""
    try:
        _fresh(rig)
        rig.stop_shell("TERM")
        rig.write_state("windows.json", {"shiftlog": [1130, 810]})
        os.remove(os.path.join(rig.run_dir, SESSION_FILE))
        with open(os.path.join(rig.run_dir, "criticality-assistant-window"), "w") as f:
            f.write("{}")
        rig.start_shell()
        rig.wait_probe("Windows.begun", True, 10)
        assert rig.probe("Windows.newSession") is False
        assert rig.probe(KEPT) == [1130, 810], rig.probe(KEPT)
        assert (rig.read_state("windows.json") or {}).get("shiftlog") == [1130, 810], rig.read_state("windows.json")
    finally:
        rig.probe("Windows.forget('shiftlog')")


@on_rig(size=(1440, 900), **FLOAT)
def check_window_first_size_fits_a_short_screen(short):
    """On a shorter screen it is still a clipboard's shape and most of the
    height the bar and the frame leave."""
    try:
        _fresh(short)
        short.probe("Windows.forget('')")
        _first_float(short, "on a 1440 x 900 screen")
        _shut_window(short)
    finally:
        short.ipc("shiftlog", "close")
        short.probe("Windows.forget('')")


@on_rig(size=(1366, 768), **FLOAT)
def check_window_first_size_fits_a_768_screen(low):
    """On a 1366 x 768 screen, a clipboard's shape at text scale 1. At
    1.2 a clipboard most of the height left would be narrower than the
    window's least width: it is that width, the board's height, and on
    the screen (the least height is short, so nothing raises it past
    the room)."""
    try:
        _fresh(low)
        low.probe("Windows.forget('')")
        _first_float(low, "on a 1366 x 768 screen")
        _shut_window(low)
        low.write_config({"appearance": {"fontScale": 1.2}})
        low.wait_probe("Config.appearance.fontScale", 1.2, 15)
        low.settle(0.5)
        room = low.usable_area()[2:]
        high = int(room[1] * CLIPBOARD_HEIGHT + 0.5)
        assert high * CLIPBOARD < _least(low)[0], (room, _least(low))
        low.ipc("shiftlog", "open")
        low.wait_probe("ShiftLog.windowOpen", True)
        got = _sized(low, (_least(low)[0], high), "on a 1366 x 768 screen at text scale 1.2")
        assert got[1] <= room[1], (got, room)
        _keep(low, "shiftlog-clipboard-1366x768-text-1.2")
        _shut_window(low)
    finally:
        low.ipc("shiftlog", "close")
        low.write_config({"appearance": {"fontScale": 1}})
        low.wait_probe("Config.appearance.fontScale", 1, 15)
        low.probe("Windows.forget('')")


@on_rig(size=(900, 1440), **FLOAT)
def check_window_first_size_fits_a_screen_on_end(tall):
    """On a screen stood on end, too narrow for a clipboard of most of its
    height, it is held to the width the bar and the frame leave, in a
    clipboard's shape."""
    try:
        _fresh(tall)
        tall.probe("Windows.forget('')")
        room = tall.usable_area()[2:]
        assert room[1] * CLIPBOARD_HEIGHT * CLIPBOARD > room[0], room
        got = _first_float(tall, "on a 900 x 1440 screen")
        assert abs(got[0] - room[0]) <= 1, (got, room)
        _shut_window(tall)
    finally:
        tall.ipc("shiftlog", "close")
        tall.probe("Windows.forget('')")


def _png(path, w, h, rgb):
    """A plain PNG of one colour, w x h (as in check_fuelmap.py)."""
    import struct
    import zlib

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)

    row = b"\x00" + bytes(rgb) * w
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(row * h, 9)) + chunk(b"IEND", b""))


@on_rig(**FLOAT)
def check_card_keys_lit_all_over(rig):
    """At text scale 1.2 in a 1130 x 810 window, every key in a card's row
    (open, cleared, and opened to change), the priorities (to hang with
    and on the opened card) and the picture key while a shot is in hand
    light up under the pointer all over, and the time to complete,
    clicked, opens the card with it in its field."""
    mark = rig.mark()
    try:
        win = _layout(rig, (1130, 810), 1.2)
        for key in VIEW_KEYS:
            _lit_all_over(rig, win, "card-o0", key)
        for key in ("cardTag", "cardScrap"):
            _lit_all_over(rig, win, "card-o1", key)
        for p in PRIOS:
            _lit_all_over(rig, win, None, "prio-" + p)
        rig.click(*_at(rig, win, "cardEstimate", top="root.find(%s, 'objectName', 'card-o0')" % PANE))
        rig.wait_probe(PANE + ".changing", "o0")
        rig.settle(0.3)
        assert rig.probe("root.find(%s, 'objectName', 'cardEstimateField').text" % PANE) == "2 h"
        for key in EDIT_KEYS + ["cardPrio-" + p for p in PRIOS]:
            _lit_all_over(rig, win, "card-o0", key)
        x, y = _at(rig, win, "cardCancel")
        rig.click(x, y)
        rig.wait_probe(PANE + ".changing", "", 3)
        # a shot in hand: the picture key goes amber (ATTACH SHOT), still
        # lit all over, under the banner that names it
        shot = "shot-20261221-183000-4242.png"
        os.makedirs(rig.state_path("shiftlog-shots"), exist_ok=True)
        _png(rig.state_path("shiftlog-shots/" + shot), 96, 64, (200, 120, 40))
        rig.probe("ShiftLog.offer(%s)" % json.dumps(shot))
        rig.wait_probe("ShiftLog.offered", shot)
        card = "root.find(%s, 'objectName', 'card-o0')" % PANE
        rig.wait_probe("root.find(%s, 'objectName', 'cardShot').glyph" % card, "add_photo_alternate")
        rig.wait_probe("root.find(%s, 'text', \"SHOT IN HAND · ATTACH IT WITH A CARD'S AMBER KEY, OR HANG A NEW ORDER WITH IT\") !== null" % PANE, True)
        _still(rig, lambda: _boxes(rig, ["cardShot"], "card-o0")["cardShot"], "the picture key")
        _keep(rig, "shiftlog-shot-in-hand")
        _lit_all_over(rig, win, "card-o0", "cardShot")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("ShiftLog.dropOffered()")
        rig.ipc("shiftlog", "close")
        rig.write_config({"appearance": {"fontScale": 1}})
        rig.wait_probe("Config.appearance.fontScale", 1, 15)
        rig.probe("Windows.forget('shiftlog')")
        rig.move(*REST)


# ---- a shot onto a work order: the log over the darkroom ----------------

ACTIVE_WINDOW = "Hypr.activeToplevel?.address ?? null"


def _front_steps(address, lift):
    """What puts a window in front in the Lua syntax (Hypr.frontRequest):
    floated with `lift`, the keyboard, the top of the z order."""
    w = '"address:%s"' % address
    return (['hl.dispatch(hl.dsp.window.float({ window = %s, action = "enable" }))' % w] if lift else []) + [
        "hl.dispatch(hl.dsp.focus({ window = %s }))" % w,
        'hl.dispatch(hl.dsp.window.alter_zorder({ mode = "top", window = %s }))' % w]


def _front(address, lift):
    return "function() %s end" % "; ".join(_front_steps(address, lift))


def _bring(address, ws, lift):
    return 'function() hl.dispatch(hl.dsp.window.move({ window = "address:%s", workspace = "%s", follow = false })); %s end' % (
        address, ws, "; ".join(_front_steps(address, lift)))


def _sent(rig, since, count=1):
    """The dispatches after `since`, once there are `count` of them and
    no more are coming."""
    rig.wait_for(lambda: len(rig.dispatches(since)) >= count, 8, what="%d dispatch(es)" % count)
    rig.settle(0.4)
    return rig.dispatches(since)


def _drawn(rig):
    """The fake Hyprland's windows on view as Hyprland draws them: the one
    in front last."""
    return json.loads(rig.ctl("stack"))


def _client(rig, address):
    return next(c for c in json.loads(rig.hyprctl("clients", "-j")) if c["address"] == address)


def _park(rig, address, ws, floating=True):
    """A window of the fake Hyprland put on a workspace, floating or tiled,
    behind the shell's back, and the shell sure of it."""
    rig.hyprctl("dispatch", 'hl.dsp.window.move({ window = "address:%s", workspace = "%s" })' % (address, ws))
    rig.ctl("float", address, "on" if floating else "off")
    assert rig.ctl("where", address) == str(ws)
    rig.probe("Hyprland.refreshToplevels()")
    rig.wait_probe('[Hypr.shellToplevel("Shift Log")?.workspace?.name ?? null, Hypr.shellToplevel("Shift Log")?.lastIpcObject?.floating ?? null]', [str(ws), floating])


def check_work_order_comes_over_the_preview(rig):
    """WORK ORDER (Shift+W, the key's own) in the darkroom hands the shot
    to the shift log, which comes up on the orders in front of the
    darkroom with the keyboard, wherever it was: shut (a new window of
    the shell's comes up a tile, windows.tile, and so under the darkroom:
    it is floated and put in front once Hyprland lists it), open here
    under the darkroom (Hyprland 0.57's focus dispatch leaves the z order
    as it is: it is raised as well), tiled here (floated: Hyprland draws
    every tile under every floating window), on another workspace, tiled
    there, on a special workspace. The darkroom stays open. A plain ask
    for a tiled log (`shiftlog open`) raises it but leaves it tiled, so
    under the darkroom. The fake Hyprland has one monitor: bringing from
    another one (a recentre) is in check_desktop.check_summon_plan."""
    pid = rig.probe("Quickshell.processId")
    _fresh(rig)
    rig.ctl("special", "off")
    rig.ctl("workspace", 1)
    rig.wait_probe("Hyprland.focusedWorkspace?.id ?? null", 1)
    picture = rig.shot("work-order-preview")
    mark = rig.mark()
    stand_ins = []
    try:
        rig.ipc("screenshot", "open", picture)
        rig.wait_for(lambda: [w for w in rig.windows() if w["title"] == "Exposure"], 15, what="the darkroom")
        # the darkroom as Hyprland lists it: floating, on top
        exposure = rig.ctl("client", 1, "org.quickshell", "Exposure", pid)
        stand_ins.append((exposure, "Exposure"))
        rig.wait_probe('Hypr.shellToplevel("Exposure")?.address ?? null', exposure[2:])

        def order():
            """The darkroom clicked (the keyboard, and on top), then Shift+W:
            the count of dispatches before."""
            rig.swaymsg('[title="^Exposure$"] focus')
            rig.ctl("focus", exposure)
            rig.wait_probe(ACTIVE_WINDOW, exposure[2:])
            assert _drawn(rig)[-1] == exposure, _drawn(rig)
            n = len(rig.dispatches())
            offered = rig.probe("ShiftLog.offered")
            rig.key("shift+w")
            rig.wait_probe("ShiftLog.offered !== '' && ShiftLog.offered !== %s" % json.dumps(offered), True)
            return n

        def in_front(address):
            rig.wait_probe(ACTIVE_WINDOW, address[2:])
            assert _drawn(rig)[-1] == address, ("not in front", _drawn(rig))
            assert _client(rig, address)["floating"] is True, _client(rig, address)
            assert rig.probe("[ShiftLog.windowOpen, ShiftLog.side]") == [True, "orders"]
            assert [w for w in rig.windows() if w["title"] == "Exposure"], "the darkroom went"

        # shut: it opens on the orders, the shot in hand. The shell's
        # windows tile (windows.tile; the fake has no rules, so the window
        # is added tiled, as the rule maps it), and a tile is under the
        # darkroom: floated and put in front once Hyprland lists it
        n = order()
        rig.wait_probe("ShiftLog.windowOpen", True)
        assert rig.probe("ShiftLog.side") == "orders"
        rig.wait_for(lambda: [w for w in rig.windows() if w["title"] == "Shift Log"], 15, what="the shift log")
        log = rig.ctl("client", 1, "org.quickshell", "Shift Log", pid, "tiled")
        stand_ins.append((log, "Shift Log"))
        rig.wait_probe('Hypr.shellToplevel("Shift Log")?.address ?? null', log[2:])
        sent = _sent(rig, n)
        in_front(log)
        assert sent == [_front(log, True)], sent

        # open here, floating, under the darkroom: raised over it
        n = order()
        sent = _sent(rig, n)
        in_front(log)
        assert sent == [_front(log, True)], sent

        # tiled here: floated, which raises it
        _park(rig, log, 1, floating=False)
        n = order()
        sent = _sent(rig, n)
        in_front(log)
        assert sent == [_front(log, True)], sent

        # on another workspace, floating and then tiled: brought here
        for floating in (True, False):
            _park(rig, log, 3, floating)
            n = order()
            sent = _sent(rig, n)
            assert rig.ctl("where", log) == "1"
            in_front(log)
            assert sent == [_bring(log, 1, True)], sent

        # on a special workspace that is shut: brought here too
        _park(rig, log, "special:scratch")
        n = order()
        sent = _sent(rig, n)
        assert rig.ctl("where", log) == "1"
        in_front(log)
        assert sent == [_bring(log, 1, True)], sent

        # a plain ask for it, tiled here: the keyboard and the top of the z
        # order, but not floated, so still under the darkroom
        _park(rig, log, 1, floating=False)
        rig.ctl("focus", exposure)
        n = len(rig.dispatches())
        rig.ipc("shiftlog", "open")
        assert _sent(rig, n) == [_front(log, False)], rig.dispatches(n)
        rig.wait_probe(ACTIVE_WINDOW, log[2:])
        assert _client(rig, log)["floating"] is False
        assert _drawn(rig)[-1] == exposure, _drawn(rig)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("ShiftLog.dropOffered()")
        rig.ipc("screenshot", "close")
        rig.ipc("shiftlog", "close")
        rig.wait_probe("ShiftLog.windowOpen", False)
        # (the fake cannot take a window away: each is put out of the way
        # and given another title, so the shell no longer takes it for its own)
        for address, title in stand_ins:
            rig.hyprctl("dispatch", 'hl.dsp.window.move({ window = "address:%s", workspace = "5" })' % address)
            rig.ctl("focus", address)
            rig.ctl("title", "was " + title)
        rig.wait_probe('Hypr.shellToplevel("Shift Log") === null && Hypr.shellToplevel("Exposure") === null', True)
        rig.probe("Windows.forget('')")
        rig.ctl("workspace", 1)
        rig.move(*REST)
        if os.path.exists(picture):
            os.remove(picture)
