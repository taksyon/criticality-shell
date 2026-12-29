# tools/rig/checks/check_window_panel.py
"""The window panel's held key (modules/popouts/WindowPanel.qml): it kills
the process of another program's window, but a window of the shell's own
process is shut alone, through its app, with the shell still up."""

import json
import subprocess

RIG = {"group": "window_panel"}

SETTINGS = "Shell settings"


def hold(rig, address, label, detail, meanwhile=None):
    """The window panel out for the window `address`, saying `label` and
    `detail` on its held key; that key pressed until it goes off, with
    `meanwhile` done a moment after it went down."""
    rig.ctl("focus", address)
    rig.wait_probe("Hypr.activeToplevel?.address ?? null", address[2:])
    rig.probe("(Hyprland.refreshToplevels(), true)")
    # (one still out from the last would be put away by this)
    rig.ipc("bar", "close")
    rig.wait_probe("root.panel('popouts', '').reveal === 0", True, 5)
    rig.ipc("bar", "open", "window")
    rig.wait_probe("root.panel('popouts', '').reveal > 0.99", True, 5)
    at = rig.wait_for(lambda: rig.spot("text", label), 5, what="a key that says " + label)
    assert rig.wait_for(lambda: rig.spot("text", detail), 5, what="the key to say " + detail)
    rig.settle(0.3)
    rig.move(*at)
    rig.pointer.press()
    if meanwhile:
        rig.settle(0.2)
        meanwhile()
    rig.settle(rig.probe("Config.session.holdMs") / 1000 + 0.5)
    rig.pointer.release()


def _same_shell(rig, pid):
    """The very shell that was there, not one started again."""
    assert rig.shell.poll() is None, "the shell is gone"
    assert rig.probe("[Quickshell.processId, root.made.length]") == [pid, 1], "another shell has taken its place"


def _mark(rig):
    rig.probe("(root.made = [1], true)")
    return rig.probe("Quickshell.processId")


def check_its_own_window_shuts_alone(rig):
    """Held on the settings window, which is the shell's own process: the
    window goes, its app knows it is shut, and the shell goes on. The key
    says beforehand that this is all it does. A window of the shell's that
    is no app of the registry is asked to go, and nothing is killed."""
    mark = rig.mark()
    pid = _mark(rig)
    shut = []
    try:
        rig.ipc("settings", "open")
        rig.wait_for(lambda: [w for w in rig.windows() if w["title"] == SETTINGS], 15, what="the settings window")
        shut.append(rig.ctl("client", 1, "org.quickshell", SETTINGS, pid))
        hold(rig, shut[-1], "HOLD TO SHUT", "THIS WINDOW ONLY")
        rig.settle(0.5)
        _same_shell(rig, pid)
        rig.wait_probe("ShellState.settingsOpen", False, 5)
        rig.wait_for(lambda: not [w for w in rig.windows() if w["title"] == SETTINGS], 10, what="the settings window to go")
        rig.ctl("shut", shut[-1])

        shut.append(rig.ctl("client", 1, "org.quickshell", "File picker", pid))
        hold(rig, shut[-1], "HOLD TO SHUT", "THIS WINDOW ONLY")
        rig.wait_for(lambda: [e for e in json.loads(rig.ctl("evals")) if "window.close" in e and shut[-1] in e], 5, what="the picker's window asked to go")
        _same_shell(rig, pid)
    finally:
        for a in shut:
            rig.ctl("shut", a)
        rig.ipc("bar", "close")
        rig.ipc("settings", "close")
        rig.probe("(root.made = [], true)")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_a_hold_ends_with_its_window(rig):
    """Another window taking the focus under a held key drops the hold:
    what was to shut one of the shell's own windows never kills the next."""
    pid = _mark(rig)
    victim = subprocess.Popen(["sleep", "600"])
    mine = rig.ctl("client", 1, "org.quickshell", "File picker", pid)
    other = rig.ctl("client", 1, "plots", "Someone else", victim.pid)
    try:
        hold(rig, mine, "HOLD TO SHUT", "THIS WINDOW ONLY", lambda: rig.ctl("focus", other))
        rig.wait_probe("Hypr.activeToplevel?.address ?? null", other[2:])
        rig.settle(0.5)
        assert victim.poll() is None, "the hold went over to the next window's process"
        assert not [e for e in json.loads(rig.ctl("evals")) if "window.close" in e and (mine in e or other in e)], "a window was asked to go"
        _same_shell(rig, pid)
    finally:
        victim.kill()
        victim.wait()
        rig.ctl("shut", mine)
        rig.ctl("shut", other)
        rig.ipc("bar", "close")
        rig.probe("(root.made = [], true)")


def check_another_programs_is_killed(rig):
    """Held on another program's window, the key says so and its process
    gets SIGKILL."""
    pid = _mark(rig)
    victim = subprocess.Popen(["sleep", "600"])
    address = rig.ctl("client", 1, "plots", "Someone else", victim.pid)
    try:
        hold(rig, address, "HOLD TO KILL", "SIGKILL · PID %d" % victim.pid)
        rig.wait_for(lambda: victim.poll() is not None, 5, what="the program to go")
        assert victim.returncode == -9, victim.returncode
        _same_shell(rig, pid)
    finally:
        victim.kill()
        victim.wait()
        rig.ctl("shut", address)
        rig.ipc("bar", "close")
        rig.probe("(root.made = [], true)")
