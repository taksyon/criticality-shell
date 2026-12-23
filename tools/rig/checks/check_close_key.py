# tools/rig/checks/check_close_key.py
"""The close-window key's first step, `panels dismiss`: it puts away the
plates that are out, but a locked one stays out and doesn't count, so
with only locked plates out it says "none" and the key goes on to close
the window under the pointer (hypr/criticality.lua, the README's bind)."""

RIG = {"timeout": 120}


def panel(name):
    return "root.panel('%s', '')" % name


def _away(rig):
    """Everything put away, locked or not."""
    for call in (("calc", "close"), ("dashboard", "close"), ("bar", "close"), ("launcher", "close")):
        rig.ipc(*call)
    rig.wait_for(lambda: rig.ipc("panels", "dismiss") == "none", 10, what="nothing left out")


def _locked_stays(rig, opener, plate, lock, out):
    """Open a plate, lock it: `panels dismiss` says none and it stays."""
    _away(rig)
    rig.ipc(*opener)
    rig.wait_plate(plate)
    rig.settle(0.4)
    rig.probe(lock)
    assert rig.ipc("panels", "dismiss") == "none", "a locked %s counted as out" % plate
    rig.settle(0.3)
    assert rig.probe(out) is True, "the locked %s was put away" % plate


def check_locked_plates_stay(rig):
    """A locked calculator, bar panel and dashboard each stay out through
    `panels dismiss`, which says none."""
    try:
        _locked_stays(rig, ("calc", "open"), "calc", panel("calc") + ".locked = true", panel("calc") + ".isOpen")
        _locked_stays(rig, ("bar", "open", "clock"), "clock", panel("popouts") + ".setLocked(true)", panel("popouts") + ".current === 'clock'")
        _locked_stays(rig, ("dashboard", "open", "dashboard"), "dashboard", panel("dashboard") + ".setLocked(true)", panel("dashboard") + ".isOpen")
    finally:
        _away(rig)


def check_unlocked_goes_locked_stays(rig):
    """With a locked calculator out and the launcher over it, `panels
    dismiss` puts the launcher away (closed) and leaves the calculator;
    the next one says none."""
    try:
        _away(rig)
        rig.ipc("calc", "open")
        rig.wait_plate("calc")
        rig.probe(panel("calc") + ".locked = true")
        rig.ipc("launcher", "open")
        rig.wait_plate("launcher")
        assert rig.probe(panel("calc") + ".isOpen") is True, "the launcher put the locked calculator away"
        assert rig.ipc("panels", "dismiss") == "closed"
        rig.wait_plate("launcher", False)
        assert rig.probe(panel("calc") + ".isOpen") is True, "the locked calculator went with the launcher"
        assert rig.ipc("panels", "dismiss") == "none"
    finally:
        _away(rig)


def check_unlocked_still_goes(rig):
    """An unlocked plate is put away as before: the calculator out,
    `panels dismiss` says closed and it goes."""
    try:
        _away(rig)
        rig.ipc("calc", "open")
        rig.wait_plate("calc")
        assert rig.ipc("panels", "dismiss") == "closed"
        rig.wait_plate("calc", False)
    finally:
        _away(rig)
