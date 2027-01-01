# tools/rig/checks/check_handover.py
"""The shift handover (services/Handover.qml, modules/handover/HandoverPlate.qml):
asked for over IPC, the plate says the work orders open, what is left on
the checklist and the alarms since the login before, and each line leads to
its place (the shift log's window, the checklist's plate, the
annunciator), by a press and by its number; any other key and DISMISS put
it away. It is off by default: a login brings nothing. With
handover.atLogin on it comes by itself at a new login (a shell that finds
no session file of its own Hyprland), once, never at a restart of the shell
inside that login, and not with nothing to hand over. At a large text size
its lines are read whole on the plate."""

import os

RIG = {"group": "handover", "timeout": 240, "config": {"bar": {"side": "top"}, "appearance": {"fontScale": 1.35}}}

P = "root.panel('handover', '')"
# what services/Login.qml keeps of the session
SESSION_FILE = "criticality-windows-session"

GRAB = "Array.from(root.frame('').data).find(o => o && o.windows !== undefined && o.active !== undefined && typeof o.cleared === 'function')"

# the plate's lines as they are drawn: [legend, says, detail, [x, y, w, h]]
LINES = """(function(p) { const out = []; (function w(i) { if (!i || i.visible === false) return;
    if (i.objectName === 'handoverLine') {
        const t = {}; (function f(k) { if (k.objectName && k.objectName.startsWith('handover') && k !== i) t[k.objectName] = k; for (const c of (k.children || [])) f(c); })(i);
        const a = i.mapToItem(null, 0, 0);
        out.push([t.handoverLegend.text, t.handoverSays.text, t.handoverDetail.text, [a.x, a.y, i.width, i.height], t.handoverSays.truncated || t.handoverLegend.truncated]);
        return;
    }
    for (const k of (i.children || [])) w(k);
})(p.hitbox); return out; })(%s)""" % P


def _out(rig, out=True):
    rig.wait_probe("Handover.out", out, 10)
    rig.wait_plate("handover", out)


def _open(rig):
    rig.ipc("handover", "open")
    _out(rig)
    return rig.at_rest(lambda: rig.probe(LINES), what="the plate out")


def _fill(rig):
    """Two orders (one urgent), three items (one ticked), an alarm, and
    nothing else: each check starts from these, whatever ran before it."""
    _empty(rig)
    assert rig.ipc("shiftlog", "wo", "handover: the first order of the check") == "work order hung"
    assert rig.ipc("shiftlog", "wo", "handover: an urgent one --urgent") == "work order hung"
    for text in ("try the plate", "try its lines", "a thing done"):
        assert rig.ipc("checklist", "add", text, "Handover") != ""
    assert rig.ipc("checklist", "tick", "a thing done").startswith("ticked")
    rig.ipc("alarms", "trip", "rigover", "RIG|HANDOVER", "tripped for the handover's check")
    rig.wait_probe("Alarms.history.some(h => h.key === 'rigover' && h.ev === 'trip')", True, 10)


def _empty(rig):
    rig.ipc("checklist", "clearAll")
    for which in ("the first order of the check", "an urgent one"):
        rig.ipc("shiftlog", "scrap", which)
    rig.ipc("alarms", "clear", "rigover")
    rig.ipc("alarms", "ack")
    rig.ipc("alarms", "reset")
    rig.wait_probe("[ShiftLog.openCount, Checklist.total, Alarms.standing + Alarms.unacked]", [0, 0, 0], 10)


def _login(rig, config=None):
    """The shell again as at a new login: no session file of its Hyprland."""
    rig.stop_shell("TERM")
    path = os.path.join(rig.run_dir, SESSION_FILE)
    if os.path.exists(path):
        os.remove(path)
    if config is not None:
        rig.write_config(config)
    rig.start_shell()
    assert rig.probe("Login.restarted") is False
    rig.wait_probe("Handover.loaded && ShiftLog.loaded && Checklist.loaded", True, 10)


def check_off_by_default(rig):
    """A login with something to hand over, and the setting as it comes:
    no plate, and the timer that would bring it never started."""
    assert rig.probe("Config.handover.atLogin") is False
    _fill(rig)
    began = rig.probe("Handover.began")
    _login(rig)
    rig.settle(4)
    assert rig.probe("[Handover.out, Handover.cause]") == [False, ""], "a plate at login with handover.atLogin off"
    # the login before this one is where the alarms count from
    assert rig.probe("Handover.since") == began, (rig.probe("[Handover.since, Handover.began]"), began)
    assert rig.read_state("handover.json")["since"] == began


def check_asked_for_it_says_what_is_left(rig):
    _fill(rig)
    mark = rig.mark()
    lines = _open(rig)
    assert [l[0] for l in lines] == ["Work orders", "Checklist", "Annunciator"], lines
    assert lines[0][1] == "2 open, 1 urgent" and "an urgent one" in lines[0][2] and "the first order" in lines[0][2], lines[0]
    # (the urgent one first, as the shift log sorts them)
    assert lines[0][2].index("an urgent one") < lines[0][2].index("the first order"), lines[0]
    assert lines[1][1] == "2 left of 3" and lines[1][2] == "try the plate · try its lines", lines[1]
    assert lines[2][1].startswith("1 alarm since ") and "RIG HANDOVER" in lines[2][2], lines[2]
    assert rig.ipc("handover", "status").split("\n")[1] == "Checklist: 2 left of 3 (try the plate · try its lines)"
    # read whole, on the plate, on the screen
    box = rig.probe("(function(h) { const a = h.mapToItem(null, 0, 0); return [a.x, a.y, h.width, h.height]; })(%s.hitbox)" % P)
    W, H = rig.size
    assert box[0] >= 0 and box[1] >= 0 and box[0] + box[2] <= W and box[1] + box[3] <= H, "the plate is off the screen: %r" % (box,)
    for legend, says, detail, at, cut in lines:
        assert not cut, "%s is cut short at this text size" % legend
        assert at[0] >= box[0] and at[0] + at[2] <= box[0] + box[2] and at[1] >= box[1] and at[1] + at[3] <= box[1] + box[3], "%s is off its plate: %r in %r" % (legend, at, box)
    rig.shot("handover")
    # it follows what it says while it is out
    rig.ipc("checklist", "tick", "try the plate")
    rig.wait_for(lambda: rig.probe(LINES)[1][1] == "1 left of 3", 5, what="the checklist's line to follow")
    rig.ipc("checklist", "untick", "try the plate")
    rig.ipc("handover", "toggle")
    _out(rig, False)
    # (once it is in: it reads them on its way)
    rig.wait_for(lambda: rig.probe("[%s.reveal, %s.lines.length]" % (P, P)) == [0, 0], 5, what="the plate in, reading nothing")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_each_line_leads_to_its_place(rig):
    _fill(rig)
    # by a press: the checklist's plate, and this one away
    lines = _open(rig)
    x, y, w, h = lines[1][3]
    rig.click(int(x + w / 2), int(y + h / 2))
    _out(rig, False)
    rig.wait_plate("checklist", True)
    rig.ipc("checklist", "close")
    rig.wait_plate("checklist", False)
    # the annunciator, on the bar
    lines = _open(rig)
    x, y, w, h = lines[2][3]
    rig.click(int(x + w / 2), int(y + h / 2))
    _out(rig, False)
    rig.wait_probe("root.panel('popouts', '').current", "alarms", 5)
    rig.ipc("bar", "close")
    rig.wait_plate("popouts", False)
    # by its number: the shift log's window, on the work orders
    _open(rig)
    box = rig.probe("(function(h) { const a = h.mapToItem(null, 0, 0); return [a.x, a.y, h.width, h.height]; })(%s.hitbox)" % P)
    rig.click(int(box[0] + box[2] / 2), int(box[1] + 6))
    rig.settle(0.3)
    assert rig.probe("Handover.out") is True, "a press on the plate itself put it away"
    rig.key_until("1", lambda: rig.probe("Handover.out") is False, what="1 to lead to the work orders")
    rig.wait_probe("[ShiftLog.windowOpen, ShiftLog.leaf]", [True, "orders"], 10)
    rig.ipc("shiftlog", "close")
    rig.wait_probe("ShiftLog.windowOpen", False, 10)


def check_a_key_or_dismiss_puts_it_away(rig):
    _open(rig)
    box = rig.probe("(function(h) { const a = h.mapToItem(null, 0, 0); return [a.x, a.y, h.width, h.height]; })(%s.hitbox)" % P)
    rig.click(int(box[0] + box[2] / 2), int(box[1] + 6))
    rig.key_until("space", lambda: rig.probe("Handover.out") is False, what="a key to put it away")
    _out(rig, False)
    assert rig.probe("[ShiftLog.windowOpen, root.panel('checklist', '').isOpen]") == [False, False], "a key that dismisses led somewhere"
    _open(rig)
    x, y = rig.at_rest(lambda: rig.spot("objectName", "handoverDismiss", top=P + ".hitbox"), what="DISMISS")
    rig.click(int(x), int(y))
    _out(rig, False)


def check_the_lock_key_keeps_it_out(rig):
    """The lock key in the header: locked, a click elsewhere and a key
    leave the plate out and only take the keyboard from it; DISMISS puts
    it away, and it comes back unlocked."""
    _open(rig)
    try:
        x, y = rig.at_rest(lambda: rig.spot("objectName", "handoverLock", top=P + ".hitbox"), what="the lock key")
        rig.click(int(x), int(y))
        rig.wait_probe(P + ".locked", True, 5)
        # (a click elsewhere is the focus grab cleared: sway has no such
        # grab, so it is emitted by hand, as check_plates does)
        rig.probe(GRAB + ".cleared()")
        rig.wait_probe("root.frame('').wantsKeyboard", False, 5)
        rig.settle(0.6)
        assert rig.probe("[Handover.out, %s.locked]" % P) == [True, True], "a click elsewhere put a locked plate away"
        rig.ipc("panels", "dismiss")
        rig.settle(0.6)
        assert rig.probe("Handover.out") is True, "the close-window key put a locked plate away"
        # a press on it: the keyboard again, and a key only gives it up
        box = rig.probe("(function(h) { const a = h.mapToItem(null, 0, 0); return [a.x, a.y, h.width, h.height]; })(%s.hitbox)" % P)
        rig.click(int(box[0] + box[2] / 2), int(box[1] + 6))
        rig.wait_probe("root.frame('').wantsKeyboard", True, 5)
        rig.key_until("space", lambda: rig.probe("root.frame('').wantsKeyboard") is False, what="a key to take the keyboard from it")
        rig.settle(0.6)
        assert rig.probe("Handover.out") is True, "a key put a locked plate away"
        rig.shot("locked")
        x, y = rig.at_rest(lambda: rig.spot("objectName", "handoverDismiss", top=P + ".hitbox"), what="DISMISS")
        rig.click(int(x), int(y))
        _out(rig, False)
        _open(rig)
        assert rig.probe(P + ".locked") is False, "it came back locked"
    finally:
        rig.ipc("handover", "close")
        _out(rig, False)


def check_at_login_once(rig):
    """With the setting on: at a new login, by itself; not at a restart of
    the shell inside it; and not with nothing to hand over."""
    try:
        _fill(rig)
        _login(rig, {"handover": {"atLogin": True}})
        _out(rig)
        assert rig.probe("Handover.cause") == "login"
        lines = rig.at_rest(lambda: rig.probe(LINES), what="the plate out")
        assert lines[0][1] == "2 open, 1 urgent" and lines[1][1] == "2 left of 3", lines
        rig.shot("handover-at-login")
        rig.ipc("handover", "close")
        _out(rig, False)
        # the shell restarted inside the login: nothing
        rig.restart_shell()
        assert rig.probe("Login.restarted") is True
        rig.wait_probe("Handover.loaded && ShiftLog.loaded && Checklist.loaded", True, 10)
        rig.settle(4)
        assert rig.probe("[Handover.out, Handover.cause]") == [False, ""], "the plate came at a restart of the shell"
        # another login with nothing left: nothing
        _empty(rig)
        _login(rig)
        _login(rig)
        rig.settle(4)
        assert rig.probe("Handover.anything()") is False, rig.ipc("handover", "status")
        assert rig.probe("[Handover.out, Handover.cause]") == [False, ""], "the plate came with nothing to hand over"
    finally:
        rig.write_config({"handover": {"atLogin": False}})
        _empty(rig)
