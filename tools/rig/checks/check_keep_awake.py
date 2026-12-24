# tools/rig/checks/check_keep_awake.py
"""Keep awake (services/KeepAwake.qml) over a restart of the shell: what
is set is kept in keep-awake.json ({"minutes": N, "until": ms}, compact)
and is back when the shell starts again in the same login, with the
frame's idle inhibitor on: a number of minutes with the time it had
left, -1 until turned off. A timed one that ran out while the shell was
down comes back off, and so does anything in a new login (the session
file in $XDG_RUNTIME_DIR naming another Hyprland, as services/Login.qml
reads it); off stays off. A timed one running out writes the file. No
toast says so on a quiet restore. An `until` further off than its
minutes give is cut to them and written. One longer than the expiry
waits at a time runs out on time. While the file can't be read keep
awake still turns on and off (it is a side effect of the file, not
refused, and no toast says it was), and what was chosen is written once
the file reads again."""

import json
import os
import time

RIG = {"group": "keepawake"}

FILE = "keep-awake.json"
# what tells one login from the next (services/Login.qml)
SESSION_FILE = "criticality-windows-session"
# the frame's idle inhibitors, found among its children by what they have
INHIBITORS = ("Array.from(root.frame('').data).filter(o => o && String(o).includes('IdleInhibitor('))"
              ".map(o => [o.enabled, o.window === root.frame('')])")


def compact(data):
    """As JSON.stringify(data) writes it."""
    return json.dumps(data, separators=(",", ":"))


def text(rig):
    try:
        with open(rig.state_path(FILE)) as f:
            return f.read()
    except OSError:
        return None


def put(rig, data):
    """The file as the shell before would have left it (a str as it is)."""
    path = rig.state_path(FILE)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path + ".rig-put", "w") as f:
        f.write(data if isinstance(data, str) else compact(data))
    os.replace(path + ".rig-put", path)


def now_ms():
    return int(time.time() * 1000)


def inhibited(rig, want):
    """The frame's inhibitor is there, on the frame, and on or off."""
    rig.wait_probe(INHIBITORS, [[want, True]], 10)


def refusals(rig):
    """The toasts that say a change to the file was refused."""
    return rig.probe("Toasts.toasts.filter(t => t.title.endsWith('fix it first')).map(t => t.title)")


def no_toast(rig):
    toasts = rig.probe("Toasts.toasts.filter(t => t.title === 'Keep awake').map(t => t.text)")
    assert toasts == [], "a quiet restore raised a toast: %r" % toasts


def restarted(rig):
    """The shell started again in the same login."""
    rig.restart_shell("TERM")
    rig.wait_probe("KeepAwake.ready", True, 10)


def off(rig):
    rig.ipc("keepAwake", "off")
    rig.wait_probe("KeepAwake.minutes", 0)
    rig.wait_for(lambda: text(rig) == compact({"minutes": 0, "until": 0}), 5, what="the file off (%r)" % text(rig))


def check_timed_comes_back_with_its_time_left(rig):
    """set 60, the shell restarted: on, with the same `until` (about 60
    minutes left), the inhibitor on, and no toast."""
    try:
        before = now_ms()
        rig.ipc("keepAwake", "set", "60")
        rig.wait_probe("KeepAwake.minutes", 60)
        data = json.loads(rig.wait_for(lambda: text(rig), 5, what="the file written"))
        assert set(data) == {"minutes", "until"} and data["minutes"] == 60, data
        assert before + 3600000 <= data["until"] <= now_ms() + 3600000, data
        assert text(rig) == compact(data), "not compact: %r" % text(rig)
        inhibited(rig, True)
        restarted(rig)
        rig.wait_probe("KeepAwake.minutes", 60)
        assert rig.probe("KeepAwake.until") == data["until"], rig.probe("KeepAwake.until")
        left = data["until"] - now_ms()
        assert 3500000 < left <= 3600000, left
        assert rig.probe("KeepAwake.remaining(Date.now())") in ("1:00 LEFT", "59M LEFT"), rig.probe("KeepAwake.remaining(Date.now())")
        inhibited(rig, True)
        rig.settle(1.0)
        no_toast(rig)
        # the start wrote nothing
        assert text(rig) == compact(data), text(rig)
    finally:
        off(rig)


def check_until_off_comes_back_on(rig):
    """set -1, the shell restarted: still on, until turned off."""
    try:
        rig.ipc("keepAwake", "set", "-1")
        rig.wait_for(lambda: text(rig) == compact({"minutes": -1, "until": 0}), 5, what="the file at -1 (%r)" % text(rig))
        restarted(rig)
        rig.wait_probe("KeepAwake.minutes", -1)
        inhibited(rig, True)
        assert rig.probe("KeepAwake.remaining(Date.now())") == "UNTIL OFF"
        rig.settle(1.5)
        assert rig.probe("KeepAwake.minutes") == -1
        no_toast(rig)
    finally:
        off(rig)
    inhibited(rig, False)


def check_off_stays_off(rig):
    """Off, the shell restarted: off, the inhibitor off, the file as it was."""
    rig.ipc("keepAwake", "set", "30")
    rig.wait_probe("KeepAwake.minutes", 30)
    off(rig)
    restarted(rig)
    rig.settle(0.5)
    assert rig.probe("KeepAwake.minutes") == 0
    inhibited(rig, False)
    assert text(rig) == compact({"minutes": 0, "until": 0}), text(rig)


def check_timed_that_ran_out_while_down_comes_back_off(rig):
    """A timed one whose `until` passed while the shell was down: off,
    and the file says so."""
    rig.stop_shell("TERM")
    put(rig, {"minutes": 30, "until": now_ms() - 60000})
    rig.start_shell()
    rig.wait_for(lambda: text(rig) == compact({"minutes": 0, "until": 0}), 10, what="the file off (%r)" % text(rig))
    assert rig.probe("KeepAwake.minutes") == 0
    inhibited(rig, False)
    no_toast(rig)


def check_timed_runs_out_after_a_restart(rig):
    """One with a few seconds left comes back on, runs out, and the file
    is written off."""
    rig.stop_shell("TERM")
    put(rig, {"minutes": 1, "until": now_ms() + 6000})
    rig.start_shell()
    rig.wait_probe("KeepAwake.minutes", 1, 5)
    inhibited(rig, True)
    rig.wait_probe("KeepAwake.minutes", 0, 15)
    inhibited(rig, False)
    rig.wait_for(lambda: text(rig) == compact({"minutes": 0, "until": 0}), 5, what="the file off (%r)" % text(rig))


def check_new_login_comes_back_off(rig):
    """-1 left by a shell of another login (the session file names
    another Hyprland): off, and the file says so, so a restart after
    that is off too. The session file names this one from then on."""
    rig.ipc("keepAwake", "set", "-1")
    rig.wait_for(lambda: text(rig) == compact({"minutes": -1, "until": 0}), 5, what="the file at -1 (%r)" % text(rig))
    rig.stop_shell("TERM")
    with open(os.path.join(rig.run_dir, SESSION_FILE), "w") as f:
        f.write("another-hyprland-instance\n")
    rig.start_shell()
    rig.wait_for(lambda: text(rig) == compact({"minutes": 0, "until": 0}), 10, what="the file off (%r)" % text(rig))
    assert rig.probe("KeepAwake.minutes") == 0
    assert rig.probe("Login.restarted") is False
    inhibited(rig, False)
    with open(os.path.join(rig.run_dir, SESSION_FILE)) as f:
        assert f.read().strip() == "fake"
    # a timed one from another login too, and no session file at all (a
    # fresh $XDG_RUNTIME_DIR)
    rig.stop_shell("TERM")
    put(rig, {"minutes": 240, "until": now_ms() + 3600000})
    os.remove(os.path.join(rig.run_dir, SESSION_FILE))
    rig.start_shell()
    rig.wait_for(lambda: text(rig) == compact({"minutes": 0, "until": 0}), 10, what="the file off (%r)" % text(rig))
    assert rig.probe("KeepAwake.minutes") == 0
    restarted(rig)
    assert rig.probe("Login.restarted") is True
    rig.settle(0.5)
    assert rig.probe("KeepAwake.minutes") == 0


def check_until_too_far_off_is_cut_and_written(rig):
    """An `until` further off than its minutes give (the clock put back
    while the shell was down) comes back as no more than its minutes from
    now, and that is written, so a restart after it doesn't give them all
    again."""
    rig.stop_shell("TERM")
    put(rig, {"minutes": 60, "until": now_ms() + 10 * 3600000})
    started = now_ms()
    rig.start_shell()
    try:
        rig.wait_probe("KeepAwake.minutes", 60, 10)

        def cut():
            data = json.loads(text(rig) or "null")
            return data if data and data["until"] < started + 2 * 3600000 else None

        data = rig.wait_for(cut, 10, what="the cut until written (%r)" % text(rig))
        assert data["minutes"] == 60, data
        assert started + 3600000 <= data["until"] <= now_ms() + 3600000, data
        assert rig.probe("KeepAwake.until") == data["until"], rig.probe("KeepAwake.until")
        inhibited(rig, True)
        no_toast(rig)
        rig.settle(1.0)
        restarted(rig)
        rig.wait_probe("KeepAwake.minutes", 60)
        assert rig.probe("KeepAwake.until") == data["until"], "given its minutes again: %r" % rig.probe("KeepAwake.until")
        assert text(rig) == compact(data), text(rig)
    finally:
        off(rig)


def check_longer_than_one_wait_runs_out_on_time(rig):
    """One longer than the expiry waits at a time (a day: a Timer's
    interval is a 32-bit number of ms) is looked at again after a wait and
    runs out when its time is up, not a whole wait late. The check makes
    the wait 3 s and the keep awake 4 s: off at 4 s, not 6."""
    try:
        rig.ipc("keepAwake", "set", "1500")
        rig.wait_probe("KeepAwake.minutes", 1500)
        assert rig.probe("KeepAwake.remaining(Date.now())") in ("25:00 LEFT", "24:59 LEFT"), rig.probe("KeepAwake.remaining(Date.now())")
        assert json.loads(text(rig))["minutes"] == 1500, text(rig)
        rig.probe("KeepAwake.longest = 3000")
        start = time.monotonic()
        rig.probe("KeepAwake.apply(1, Date.now() + 4000)")
        rig.settle(3.5)
        assert rig.probe("KeepAwake.minutes") == 1, "ran out before its time"
        rig.wait_probe("KeepAwake.minutes", 0, 5.5 - (time.monotonic() - start))
        took = time.monotonic() - start
        assert took < 5.5, took
        rig.wait_for(lambda: text(rig) == compact({"minutes": 0, "until": 0}), 5, what="the file off (%r)" % text(rig))
    finally:
        rig.probe("KeepAwake.longest = 86400000")
        off(rig)


def check_unreadable_file_still_keeps_awake(rig):
    """keep-awake.json garbled: keep awake starts off, still turns on and
    off (in memory; the file is left as it is), and once the file reads
    again what was chosen is written."""
    garbled = '{"minutes": -1, "until'
    rig.stop_shell("TERM")
    put(rig, garbled)
    rig.start_shell()
    rig.wait_probe("KeepAwake.ready", True, 10)
    rig.settle(0.5)
    assert rig.probe("KeepAwake.minutes") == 0
    try:
        said = rig.ipc("keepAwake", "set", "60")
        assert "can't be read" not in said, said
        rig.wait_probe("KeepAwake.minutes", 60)
        inhibited(rig, True)
        rig.settle(1.0)
        assert text(rig) == garbled, "written over while it couldn't be read: %r" % text(rig)
        # (made, so no toast says it was refused)
        assert refusals(rig) == [], refusals(rig)
        rig.ipc("keepAwake", "set", "-1")
        rig.wait_probe("KeepAwake.minutes", -1)
        # mended: the choice made meanwhile is written
        put(rig, "{}")
        rig.wait_for(lambda: text(rig) == compact({"minutes": -1, "until": 0}), 10, what="the choice written (%r)" % text(rig))
        assert rig.probe("KeepAwake.minutes") == -1
        inhibited(rig, True)
        # garbled under the running shell: the change is made all the same
        rig.probe("Toasts.toasts = []")
        put(rig, garbled)
        rig.ipc("keepAwake", "set", "60")
        rig.wait_probe("KeepAwake.minutes", 60)
        rig.settle(1.0)
        assert text(rig) == garbled, "written over while it couldn't be read: %r" % text(rig)
        assert refusals(rig) == [], refusals(rig)
        assert rig.probe("KeepAwake.owed") is True
    finally:
        # (mended, if the check stopped before it was)
        if text(rig) == garbled:
            put(rig, {"minutes": 0, "until": 0})
            rig.settle(0.5)
        off(rig)
        rig.probe("Toasts.toasts = []")
