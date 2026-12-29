# tools/rig/checks/check_shiftlog_undo.py
"""Ctrl+Z in the shift log (services/ShiftUndo.qml): a tag cleared, an
order changed, hung or scrapped, an entry of the log and the notes page
are taken back a step at a time, the last first, each shown as it is, and
Ctrl+Shift+Z makes them again; what a script did over IPC is no step, and
what has changed since is left as it is; typing in a box goes before an
older change; a scrapped order's files wait on the disk while it could come
back, and are gone after, a restart too; its pictures stay, and one taken
off is let go of only when it can't come back."""

import json
import os

import check_shiftlog as log

RIG = {"group": "shiftlog-undo", "timeout": 180}

PANE = log.PANE
NAMES = "ShiftLog.orders.map(o => o.title)"
CARD = "root.find(%s, 'objectName', 'card-%s')"
TOAST = "Toasts.toasts.filter(t => /ndone|edone/.test(t.title)).map(t => [t.title, t.message])"


def _start(rig, orders=(), entries=None):
    log._fresh(rig, orders, entries)
    rig.probe(log.FORGET)
    rig.probe("ShiftLog.leaf = 'orders'")


def _order(rig, which):
    return rig.probe("ShiftLog.orders.find(o => o.id === %s) ?? null" % json.dumps(which))


def _back(rig, back=True):
    """A step taken back (or made again) as the key does it, with no
    window up: what it said, and why not."""
    return rig.probe("(s => s ? [s.what, s.why] : null)(ShiftLog.steps.go(%s))" % ("true" if back else "false"))


def check_keys_take_a_change_back_and_make_it_again(rig):
    """On the window: CLEAR TAG clicked, Ctrl+Z hangs it again, lit, with a
    toast; Ctrl+Shift+Z clears it. With the keys on the title's box, typing
    there is taken back first only while it is what was done last. The
    other tab's change brings its tab up."""
    _start(rig, [{"title": "Replace the fan"}, {"title": "Oil the door"}])
    mark = rig.mark()
    try:
        win = log._open(rig, "open")
        box = "root.find(%s, 'objectName', 'orderEntry')" % PANE
        rig.wait_probe(box + ".activeFocus", True)
        # (nothing done yet: nothing happens)
        rig.key("ctrl+z")
        rig.settle(0.3)
        assert rig.probe(TOAST) == []

        rig.type("half a title")
        rig.wait_probe(box + ".text", "half a title")
        rig.settle(0.1)
        rig.click(*log._at(rig, win, "cardTag", top=CARD % (PANE, "o0")))
        rig.wait_probe("ShiftLog.orders.find(o => o.id === 'o0').open", False)
        # (the click took the keys to the card's key: from there, and from
        # the box again)
        assert rig.probe(box + ".activeFocus") is False
        rig.key("ctrl+z")
        rig.wait_probe("ShiftLog.orders.find(o => o.id === 'o0').open", True)
        rig.key("ctrl+shift+z")
        rig.wait_probe("ShiftLog.orders.find(o => o.id === 'o0').open", False)
        rig.click(*log._at(rig, win, "orderEntry"))
        rig.wait_probe(box + ".activeFocus", True)
        rig.key("ctrl+z")
        rig.wait_probe("ShiftLog.orders.find(o => o.id === 'o0').open", True)
        assert _order(rig, "o0")["closed"] == 0
        assert rig.probe(box + ".text") == "half a title", "the typing went, not the clearing"
        rig.wait_probe(TOAST, [["Undone", "tag cleared: Replace the fan"]])
        assert rig.probe("ShiftLog.sought") == "o0", "its card is not lit"
        rig.wait_for(lambda: rig.read_state("shiftlog.json")["orders"][0]["open"] is True, what="the log's file")
        # (now the typing is what is left)
        rig.key("ctrl+z")
        rig.wait_probe(box + ".text", "")
        rig.key("ctrl+shift+z")
        rig.wait_probe(box + ".text", "half a title")
        rig.key("ctrl+shift+z")
        rig.wait_probe("ShiftLog.orders.find(o => o.id === 'o0').open", False)
        rig.wait_probe(TOAST, [["Redone", "tag cleared: Replace the fan"]])

        # hung by Enter: the box is empty after, and Ctrl+Z takes the order back
        rig.key("Return")
        rig.wait_probe("ShiftLog.orders.length", 3)
        rig.wait_probe(box + ".text", "")
        rig.key("ctrl+z")
        rig.wait_probe(NAMES, ["Replace the fan", "Oil the door"])

        # an entry of the log struck out, and the key pressed on another tab
        rig.click(*log._at(rig, win, "leaf-log"))
        rig.wait_probe("ShiftLog.leaf", "log")
        rig.type("fuse gone")
        rig.key("Return")
        said = "ShiftLog.entries(ShiftLog.page).map(e => e.text)"
        rig.wait_probe(said, ["fuse gone"])
        rig.probe("ShiftLog.remove(ShiftLog.page, ShiftLog.entries(ShiftLog.page)[0].id)")
        rig.wait_probe(said, [])
        rig.click(*log._at(rig, win, "leaf-orders"))
        rig.wait_probe(box + ".activeFocus", True)
        rig.key("ctrl+z")
        rig.wait_probe(said, ["fuse gone"])
        rig.wait_probe("ShiftLog.leaf", "log")
        rig.wait_probe(PANE + ".litNote === ShiftLog.entries(ShiftLog.page)[0].id", True)
        # (the keys are on no box now: the page has them)
        rig.key("ctrl+z")
        rig.wait_probe(said, [])
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        log._shut(rig)


def check_the_notes_page_is_taken_back(rig):
    """The page's typing from EDIT to DONE is one step, a box ticked
    another; what another program wrote meanwhile is not taken back."""
    _start(rig)
    rig.probe("ShiftLog.setNotes('- [ ] fuses')")
    mark = rig.mark()
    try:
        rig.ipc("shiftlog", "notes")
        win = log._open(rig, "open")
        rig.click(*log._at(rig, win, "notesEdit"))
        rig.wait_probe(PANE + ".notesEditing", True)
        rig.key("ctrl+End")
        rig.type(" and wire")
        rig.wait_probe("ShiftLog.notes", "- [ ] fuses and wire")
        # typed: the page's own
        rig.key("Escape")
        rig.wait_probe(PANE + ".notesEditing", False)
        rig.probe("ShiftLog.tickNotes(ShiftLog.notes.replace('[ ]', '[x]'))")
        rig.key("ctrl+z")
        rig.wait_probe("ShiftLog.notes", "- [ ] fuses and wire")
        rig.key("ctrl+z")
        rig.wait_probe("ShiftLog.notes", "- [ ] fuses")
        rig.key("ctrl+shift+z")
        rig.wait_probe("ShiftLog.notes", "- [ ] fuses and wire")
        rig.wait_for(lambda: rig.read_state("shiftlog-notes.txt") == "- [ ] fuses and wire", what="the notes file")
        rig.settle(0.5)
        rig.write_state("shiftlog-notes.txt", "written elsewhere")
        rig.wait_probe("ShiftLog.notes", "written elsewhere")
        assert _back(rig) == ["the notes page changed", "changed since, so it stays as it is"]
        assert rig.probe("ShiftLog.notes") == "written elsewhere"
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("ShiftLog.leaf = 'orders'")
        log._shut(rig)


def check_every_change_is_a_step(rig):
    """Each kind of change to an order and to the log, taken back one after
    another to where it all began, and made again to where it was."""
    _start(rig, [{"title": "Replace the fan", "description": "it squeals", "priority": "high", "created": 1797900000000},
                 {"title": "Paint it", "open": False, "closed": 1797900500000, "summary": "blue"}],
           {"2026-12-20": [{"id": "n1", "at": "06:40", "text": "pump on"}, {"id": "n2", "at": "06:40", "text": "pump off"}]})
    mark = rig.mark()
    state = "[ShiftLog.log, ShiftLog.orders.map(o => Object.assign({}, o, {changed: 0}))]"
    steps = [("ShiftLog.setOpen('o0', false)", "tag cleared: Replace the fan"),
             ("ShiftLog.setSummary('o0', 'new bearing')", "summary changed: Replace the fan"),
             ("ShiftLog.setSpent('o0', '40 min')", "time to clear changed: Replace the fan"),
             ("ShiftLog.setOpen('o1', true)", "tag hung again: Paint it"),
             ("ShiftLog.amend('o1', {priority: 'urgent'})", "priority changed: Paint it"),
             ("ShiftLog.amend('o1', {title: 'Paint it red', description: 'all of it'})", "work order changed: Paint it"),
             ("ShiftLog.addOrder('Oil the door', 'low', 'the hinge')", "work order hung: Oil the door"),
             ("ShiftLog.removeOrder('o0')", "work order scrapped: Replace the fan"),
             ("ShiftLog.edit('2026-12-20', 'n1', 'pump started', '07:10')", "entry changed: pump started"),
             ("ShiftLog.remove('2026-12-20', 'n2')", "entry taken out: pump off"),
             ("ShiftLog.add('" + "x" * 200 + "', '2026-12-20', '05:00')", "entry written: " + "x" * 79 + "…")]
    seen = [rig.probe(state)]
    for change, _ in steps:
        rig.probe("(%s, 1)" % change)
        seen.append(rig.probe(state))
        assert seen[-1] != seen[-2], change
    # (saved with nothing different: no step)
    rig.probe("(ShiftLog.edit('2026-12-20', 'n1', 'pump started', '07:10'), 1)")
    assert rig.probe("ShiftLog.steps.done.length") == len(steps)
    for i in range(len(steps) - 1, -1, -1):
        assert _back(rig) == [steps[i][1], ""], steps[i]
        assert rig.probe(state) == seen[i], (steps[i], rig.probe(state), seen[i])
    assert _back(rig) is None
    assert rig.probe("ShiftLog.scrapped.map(g => g.id).includes('o0')") is False
    for i, (_, says) in enumerate(steps):
        assert _back(rig, False) == [says, ""], says
        assert rig.probe(state) == seen[i + 1], (says, rig.probe(state), seen[i + 1])
    assert _back(rig, False) is None
    # a change after one was taken back: that is not made again
    _back(rig)
    rig.probe("ShiftLog.setSpent('o1', '1 h')")
    assert rig.probe("ShiftLog.steps.canRedo") is False
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_only_what_the_hand_did(rig):
    """Orders hung, cleared and changed over IPC are no steps; a change
    whose order a script has changed since is not taken back over it."""
    _start(rig, [{"title": "Replace the fan"}, {"title": "Oil the door"}])
    mark = rig.mark()
    try:
        # the hand: two; between and after them, a script
        rig.probe("ShiftLog.amend('o0', {title: 'Replace both fans'})")
        rig.probe("ShiftLog.amend('o1', {priority: 'low'})")
        for call in (("wo", "Hung by a script"), ("add", "said by a script"), ("done", "o1", "oiled"), ("spent", "o1", "5 min"),
                     ("summary", "o1", "oiled well"), ("retitle", "o0", "Replace all fans"), ("describe", "o0", "three"),
                     ("estimate", "o0", "2 h"), ("priority", "o0", "urgent"), ("scrap", "Hung by a script")):
            rig.ipc("shiftlog", *call)
        assert rig.probe("ShiftLog.steps.done.length") == 2, rig.probe("ShiftLog.steps.done")
        # another part of the same order: taken back, the script's stay
        assert _back(rig) == ["priority changed: Oil the door", ""]
        door = _order(rig, "o1")
        assert (door["priority"], door["open"], door["summary"]) == ("normal", False, "oiled well"), door
        # the same part: left, and said on the window
        log._open(rig, "open")
        rig.key("ctrl+z")
        rig.wait_probe(TOAST, [["Not undone", "title changed: Replace the fan (changed since, so it stays as it is)"]])
        assert _order(rig, "o0")["title"] == "Replace all fans"
        assert rig.probe("[ShiftLog.steps.canUndo, ShiftLog.steps.canRedo]") == [False, True]
        # a file put on over IPC, once it is copied
        with open(os.path.join(rig.home, "run.log"), "w") as f:
            f.write("it ran\n")
        log._png(os.path.join(rig.home, "shot.png"), 96, 64, (200, 120, 40))
        for name in ("run.log", "shot.png"):
            rig.ipc("shiftlog", "attach", "o0", os.path.join(rig.home, name))
        rig.wait_probe("(o => [o.files.length, o.shots.length])(ShiftLog.orders.find(o => o.id === 'o0'))", [1, 1])
        assert rig.probe("ShiftLog.steps.canUndo") is False, rig.probe("ShiftLog.steps.done")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        log._shut(rig)


def check_a_scrap_taken_back_has_its_pictures(rig):
    """An order with a picture and a file, scrapped: both stay on the disk
    and Ctrl+Z has the order back with them, newer than its scrap, so that
    a sync keeps it. Scrapped by a script, or no longer to be taken back,
    the file goes and the picture stays with the archive's words; a restart
    clears away what was waiting. A picture taken off is let go of once it
    can't be taken back."""
    shot = rig.state_path("shiftlog-shots/shot-a.png")
    paper = rig.state_path("shiftlog-files/a1/report.pdf")
    loose = "shiftlog-loose.json"

    def put():
        for p in (shot, paper):
            os.makedirs(os.path.dirname(p), exist_ok=True)
        log._png(shot, 96, 64, (200, 120, 40))
        with open(paper, "w") as f:
            f.write("%PDF-1.4")
        _start(rig, [{"title": "Replace the fan", "shots": ["shot-a.png"], "files": ["a1/report.pdf"]}, {"title": "Stays"}])

    # (a WebP a moment after)
    there = lambda: [os.path.exists(shot) or os.path.exists(shot[:-4] + ".webp"), os.path.exists(paper)]  # noqa: E731
    going = lambda: list(rig.probe("ShiftLog.pictures.going"))  # noqa: E731
    put()
    mark = rig.mark()
    assert rig.probe("ShiftLog.removeOrder('o0')") is True
    rig.wait_for(lambda: (rig.read_state(loose) or {}).get("loose") == ["files/a1/report.pdf"], what="the file's name kept")
    rig.settle(0.5)
    assert there() == [True, True], "gone with the scrap: %s" % there()
    gone = rig.probe("ShiftLog.scrapped.find(g => g.id === 'o0').at")
    assert _back(rig) == ["work order scrapped: Replace the fan", ""]
    fan = _order(rig, "o0")
    assert fan["shots"] == ["shot-a.png"] and fan["files"] == ["a1/report.pdf"] and fan["changed"] > gone, fan
    # (a sync that has carried the scrap to the other machine and back)
    kept = rig.probe("ShiftLog.mergeOrders({orders: ShiftLog.orders, scrapped: ShiftLog.scrapped}, {orders: [], scrapped: [{id: 'o0', at: %d}]}).orders.map(o => o.id)" % gone)
    assert "o0" in kept, kept
    rig.wait_for(lambda: rig.read_state(loose)["loose"] == [], what="nothing waiting")

    # a picture taken off: the same
    rig.probe("ShiftLog.removeShot('o0', 'shot-a.png')")
    rig.settle(0.3)
    assert there()[0]
    assert _back(rig) == ["picture taken off: Replace the fan", ""]
    assert _order(rig, "o0")["shots"] == ["shot-a.png"]
    # (and once it can't be taken back)
    rig.probe("ShiftLog.removeShot('o0', 'shot-a.png')")
    rig.settle(0.3)
    assert going() == []
    rig.probe(log.FORGET)
    rig.wait_for(lambda: going() == ["shot-a.png"], what="the picture let go of")
    rig.probe("ShiftLog.addShot('o0', 'shot-a.png')")
    rig.wait_for(lambda: going() == [], what="a picture on an order again kept")
    assert there()[0]

    # too many changes since: it can't come back, and its file goes
    rig.probe("ShiftLog.removeOrder('o0')")
    rig.probe("(() => { for (let i = 0; i < 49; i++) ShiftLog.setSpent('o1', i + ' min'); return 1; })()")
    rig.settle(0.3)
    assert there() == [True, True]
    rig.probe("ShiftLog.setSpent('o1', '1 h')")
    rig.wait_for(lambda: there() == [True, False], what="the file gone")
    assert rig.probe("ShiftLog.steps.done.length") == 50

    # a script's scrap: at once
    put()
    rig.ipc("shiftlog", "scrap", "o0")
    rig.wait_for(lambda: there() == [True, False], what="a script's scrap to take the file")
    assert going() == []

    # the shell ends with them waiting: gone at its next start, and not
    # what an order has
    put()
    rig.probe("ShiftLog.removeOrder('o0')")
    rig.wait_for(lambda: len((rig.read_state(loose) or {}).get("loose", [])) == 1, what="the file's name kept")
    rig.wait_for(lambda: len(rig.read_state("shiftlog.json")["orders"]) == 1, what="the log's file")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    rig.stop_shell()
    assert there() == [True, True]
    held = rig.read_state("shiftlog.json")
    held["orders"][0]["shots"] = ["shot-a.png"]
    rig.write_state("shiftlog.json", held)
    rig.start_shell()
    rig.wait_probe("ShiftLog.loaded", True, 20)
    rig.wait_for(lambda: there() == [True, False], what="the file gone, the picture an order has kept")
    rig.wait_for(lambda: rig.read_state(loose)["loose"] == [], what="nothing waiting")
