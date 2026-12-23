# tools/rig/checks/check_shiftlog.py
"""The shift log: notes and their times, the free-form notes page, work
orders with a description that can be changed and scrapped while they
hang, the launcher's search of them, and the day's notes in the calendar."""

import json
import subprocess
import time

from rig import RigError, Skip, tool

RIG = {"group": "shiftlog", "timeout": 180}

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
    click placed by that lands on the key above the one meant (PASTE SHOT
    over the pencil and SCRAP)."""
    def read():
        found = [w["rect"] for w in rig.windows() if w["title"] == "Shift Log"]
        return found[0] if found else None

    return _still(rig, read, "the window")


def _open(rig):
    rig.ipc("shiftlog", "open")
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
        win = _open(rig)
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
        win = _open(rig)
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
        win = _open(rig)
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


def check_order_scrap_held(rig):
    """A hanging card's SCRAP takes the order away when held, not on a click."""
    _fresh(rig, [{"title": "Hung by mistake"}, {"title": "Stays"}])
    try:
        win = _open(rig)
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
    """The notes leaf: what is typed reaches its file, and the file changed from outside reaches the page."""
    _fresh(rig)
    rig.probe("ShiftLog.setNotes('')")
    mark = rig.mark()
    try:
        rig.ipc("shiftlog", "notes")
        win = _open(rig)
        assert rig.probe("ShiftLog.leaf") == "notes"
        rig.click(*_at(rig, win, "notesPad"))
        rig.type("spare fuses are in the grey cabinet")
        rig.wait_for(lambda: rig.read_state("shiftlog-notes.txt") == "spare fuses are in the grey cabinet", what="the notes file")
        # (past the time the shell knows its own writes by)
        time.sleep(3.2)
        rig.write_state("shiftlog-notes.txt", "written elsewhere\n")
        rig.wait_probe("root.find(%s, 'objectName', 'notesPad').text" % PANE, "written elsewhere\n")
        # and back to the log
        rig.click(*_at(rig, win, "leaf-log"))
        rig.wait_probe("ShiftLog.leaf", "log")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("ShiftLog.leaf = 'log'")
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
    shown = PANE + ".cards.map(o => o.title).sort()"
    win = _open(rig)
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
    win = _open(rig)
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
