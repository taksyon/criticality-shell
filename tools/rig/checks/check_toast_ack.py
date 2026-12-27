# tools/rig/checks/check_toast_ack.py
"""The ACK key on an annunciator window's toast: it acknowledges that window
alone, with the board's bookkeeping, and sends the toast away; it goes when
the window is acknowledged some other way; no other toast has one."""

import json

RIG = {"group": "toast-ack", "config": {"sounds": {"horn": -1}}}

# (the title and what it stands in: its column, then the plate)
PLATE = "root.find(null, 'text', %s)?.parent.parent ?? null"
TOASTS = "Toasts.toasts.map(t => t.title)"
UNACKED = "Alarms.tiles.filter(t => t.latched && !t.acked).map(t => t.key)"


def _key(rig, title):
    """Where the ACK key of the toast of that title is, or None."""
    return rig.probe("(() => { const p = %s; return p ? root.spot(root.find(p, 'objectName', 'toastAck')) : null; })()" % (PLATE % json.dumps(title)))


def _still_key(rig, title):
    """The same once the plate has come up and stands."""
    last = [None]

    def stands():
        at, was = _key(rig, title), last[0]
        last[0] = at
        return at if at and at == was else None

    return rig.wait_for(stands, 8, interval=0.2, what="the ACK key on the toast " + title)


def _quiet(rig):
    """The pointer off the toasts, none up, nothing on the board."""
    w, h = rig.size
    rig.move(w // 2, h // 2)
    rig.wait_probe("Sounds.armed", True, 30)
    for key in json.loads(rig.probe("JSON.stringify(Object.keys(Alarms.scripted))")):
        rig.ipc("alarms", "clear", key)
    rig.ipc("alarms", "ack")
    rig.ipc("alarms", "reset")
    rig.ipc("toast", "clear")
    rig.wait_probe("[Toasts.toasts.length, Alarms.unacked, Sounds.hornOn]", [0, 0, False], 10)


def check_it_acknowledges_its_own_window(rig):
    """Two red and an amber: each key answers for its own, and the horn stops
    with the last red one."""
    _quiet(rig)
    rig.ipc("alarms", "trip", "one", "PUMP|ONE", "the first")
    rig.wait_probe(TOASTS, ["PUMP ONE"], 5)
    rig.ipc("alarms", "trip", "two", "PUMP|TWO", "the second")
    rig.wait_probe(TOASTS, ["PUMP ONE", "PUMP TWO"], 5)
    rig.ipc("alarms", "warn", "three", "PUMP|THREE", "the third")
    rig.wait_probe(TOASTS, ["PUMP ONE", "PUMP TWO", "PUMP THREE"], 5)
    assert rig.probe("Sounds.hornOn") is True

    turns = "Alarms.history.filter(e => e.ev === 'ack').map(e => e.key)"
    before = len(rig.probe(turns))
    for title, left, up, horn in (
            ("PUMP TWO", ["one", "three"], ["PUMP ONE", "PUMP THREE"], True),
            ("PUMP ONE", ["three"], ["PUMP THREE"], False),
            ("PUMP THREE", [], [], False)):
        rig.click(*_still_key(rig, title))
        rig.wait_probe(TOASTS, up, 5)
        got = rig.probe("[%s, Sounds.hornOn]" % UNACKED)
        assert got == [left, horn], (title, got)
        # (the click was the key's, not the plate's, which opens the board)
        assert rig.plates()["popouts"] is False, rig.plates()
    assert rig.probe(turns)[before:] == ["two", "one", "three"]
    # written down, for a restart
    rig.wait_for(lambda: {"one", "two", "three"} <= set(rig.read_state("alarms.json")), 5, what="the three in alarms.json")


def check_the_key_goes_with_the_alarm(rig):
    """Acknowledged on the board: the key goes and the toast is left with no
    more than an ordinary stay. The spare taken by another script since does
    not bring the key back."""
    _quiet(rig)
    rig.ipc("alarms", "trip", "gone", "VALVE|STUCK", "it was")
    _still_key(rig, "VALVE STUCK")
    assert rig.probe("Toasts.toasts[0].remaining > Config.toasts.timeout * 2") is True
    rig.ipc("alarms", "ack")
    rig.wait_probe("Toasts.toasts.map(t => [t.title, t.canAck, t.remaining <= Config.toasts.timeout * 2])", [["VALVE STUCK", False, True]], 5)
    assert _key(rig, "VALVE STUCK") is None
    rig.ipc("alarms", "clear", "gone")
    rig.ipc("alarms", "reset")
    rig.ipc("alarms", "trip", "next", "VALVE|LEAKS", "another")
    _still_key(rig, "VALVE LEAKS")
    assert rig.probe("Toasts.toasts.map(t => [t.title, t.canAck])") == [["VALVE STUCK", False], ["VALVE LEAKS", True]]


def check_the_plate_still_opens_the_board(rig):
    """A click beside the key brings the board out and acknowledges
    nothing."""
    _quiet(rig)
    rig.ipc("alarms", "trip", "beside", "DOOR|OPEN", "not acknowledged")
    _still_key(rig, "DOOR OPEN")
    rig.click(*rig.spot("text", "DOOR OPEN"))
    rig.wait_plate("alarms")
    assert rig.probe("[%s, %s]" % (TOASTS, UNACKED)) == [[], ["beside"]]
    rig.ipc("bar", "close")
    rig.wait_plate("alarms", False)


def check_it_is_held_under_the_pointer(rig):
    """The rod stands while the pointer is on the key, and runs again once
    it is off."""
    _quiet(rig)
    rig.ipc("alarms", "warn", "held", "TANK|LOW", "a warning")
    at = _still_key(rig, "TANK LOW")
    rig.move(*at)
    rig.wait_probe("Toasts.toasts[0].held", True, 5)
    left = rig.probe("Toasts.toasts[0].remaining")
    rig.settle(1)
    assert rig.probe("Toasts.toasts[0].remaining") == left
    w, h = rig.size
    rig.move(w // 2, h // 2)
    rig.wait_probe("Toasts.toasts[0].remaining < %r" % left, True, 5)


def check_other_toasts_have_none(rig):
    """A script's toast, red or amber, is put away by a click and no more."""
    _quiet(rig)
    for level in ("error", "warn"):
        rig.ipc("toast", "post", "Plain " + level, "nothing to acknowledge", "info", level)
        rig.wait_for(lambda: rig.spot("text", "Plain " + level), 5, what="the toast")
        assert _key(rig, "Plain " + level) is None
    assert rig.probe("Toasts.toasts.map(t => t.timeout === Config.toasts.timeout * (t.level === 'error' ? 2 : 1))") == [True, True]
    _quiet(rig)


def check_two_at_once_each_have_one(rig):
    """Two windows tripping in the same turn: a toast with its key and a line
    in the history for each."""
    _quiet(rig)
    before = rig.probe("Alarms.history.filter(e => e.ev === 'trip').length")
    rig.probe("[Alarms.scriptTrip('left', 'LOOP|LEFT', 'one', false), Alarms.scriptTrip('right', 'LOOP|RIGHT', 'two', false)]")
    rig.wait_probe("Toasts.toasts.map(t => [t.title, t.canAck])", [["LOOP LEFT", True], ["LOOP RIGHT", True]], 5)
    assert rig.probe("Alarms.history.filter(e => e.ev === 'trip').length") == before + 2


def check_plain_toasts_leave_it_up(rig):
    """More toasts than there is room for: the plain ones make way, and one
    still to be acknowledged goes only for want of any other."""
    _quiet(rig)
    rig.ipc("alarms", "trip", "stays", "ROD|STUCK", "still to be answered")
    rig.wait_probe("Toasts.toasts.map(t => t.canAck)", [True], 5)
    for n in range(5):
        rig.ipc("toast", "post", "Plain %d" % n, "", "info", "info")
    assert rig.probe(TOASTS) == ["ROD STUCK", "Plain 2", "Plain 3", "Plain 4"]
    # all with a key: the oldest goes, and the new one is seen
    _quiet(rig)
    for n in range(4):
        rig.ipc("alarms", "trip", "k%d" % n, "ROD|%d" % n, "")
        rig.wait_probe("Toasts.toasts.filter(t => t.canAck).length", n + 1, 5)
    rig.ipc("toast", "post", "Plain", "", "info", "info")
    assert rig.probe(TOASTS) == ["ROD 1", "ROD 2", "ROD 3", "Plain"]
    _quiet(rig)
