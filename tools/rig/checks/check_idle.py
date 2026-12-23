# tools/rig/checks/check_idle.py
"""The idle dimmer and wluma: wluma (automatic brightness), where it runs,
is stopped while the backlight is dimmed and started again after, so it
does not learn the dimming as a change of yours. The rig's shell has no
user manager, so the stand-in systemctl is told the unit runs
(active-units), and the dimming is asked for by hand: the rig keeps
idle.enabled false."""

import os

from rig import Skip

RIG = {}

UNIT = "wluma.service"


def _says_active(rig, on):
    path = os.path.join(rig.dir, "active-units")
    if on:
        with open(path, "w") as f:
            f.write(UNIT + "\n")
    elif os.path.exists(path):
        os.remove(path)


def _calls(rig, n, verb):
    # n counts the calls of every stand-in
    return [c["args"] for c in rig.stub_calls()[n:] if c["cmd"] == "systemctl" and verb in c["args"] and UNIT in c["args"]]


def _sets(rig, n):
    return [c["args"] for c in rig.stub_calls()[n:] if c["cmd"] == "brightnessctl" and "set" in c["args"]]


def _backlight(rig):
    if not rig.probe("Brightness.available"):
        raise Skip("no backlight in sight of the rig")
    # well above the dimmed level, so the dimmer has something to do
    rig.probe("Brightness.raw = Brightness.max * 0.6")
    rig.wait_probe("Brightness.value > Idle.dimTo", True, 5)


def check_dimmer_stops_wluma(rig):
    """Dimmed with wluma running: wluma is stopped first, then the backlight
    goes down; put back, the backlight first and wluma a moment after."""
    _backlight(rig)
    _says_active(rig, True)
    mark = rig.mark()
    try:
        n = len(rig.stub_calls())
        rig.probe("Idle.dim()")
        rig.wait_probe("Idle.wlumaPaused", True, 10)
        assert _calls(rig, n, "stop"), "wluma was not stopped"
        dimmed = rig.wait_for(lambda: _sets(rig, n), 5, what="the dimming")
        assert dimmed[-1][-1] == "%d%%" % round(rig.probe("Idle.dimTo") * 100), dimmed
        assert os.path.exists(rig.probe("Idle.wlumaMark")), "no file says the stop was the shell's"
        # stopped before the backlight went down
        log = rig.stub_calls()[n:]
        order = [i for i, c in enumerate(log) if (c["cmd"] == "systemctl" and "stop" in c["args"]) or (c["cmd"] == "brightnessctl" and "set" in c["args"])]
        assert log[order[0]]["cmd"] == "systemctl", log

        m = len(rig.stub_calls())
        rig.probe("Idle.undo()")
        rig.wait_for(lambda: _sets(rig, m), 5, what="the backlight put back")
        assert not _calls(rig, m, "start"), "wluma started at once, before the backlight was back"
        rig.wait_probe("Idle.wlumaPaused", False, 5)
        rig.wait_for(lambda: _calls(rig, m, "start"), 5, what="wluma started again")
        assert not os.path.exists(rig.probe("Idle.wlumaMark"))
    finally:
        _says_active(rig, False)
        if rig.probe("Idle.undim") >= 0:
            rig.probe("Idle.undo()")
    lines = rig.log_errors(since=mark)
    assert not lines, "\n".join(lines[:12])


def check_dimmer_leaves_wluma_alone_when_off(rig):
    """With no wluma running, the dimmer stops and starts nothing."""
    _backlight(rig)
    _says_active(rig, False)
    n = len(rig.stub_calls())
    rig.probe("Idle.dim()")
    rig.wait_for(lambda: _sets(rig, n), 5, what="the dimming")
    rig.probe("Idle.undo()")
    rig.settle(2.5)
    assert rig.probe("Idle.wlumaPaused") is False
    assert not _calls(rig, n, "stop") and not _calls(rig, n, "start"), rig.stub_calls()[n:]


def check_dimmer_input_during_the_stop(rig):
    """Input comes back before wluma is stopped: the backlight is not dimmed
    after all, and wluma is started again."""
    _backlight(rig)
    _says_active(rig, True)
    try:
        n = len(rig.stub_calls())
        # both at once: the stop is still on its way when the input comes
        rig.probe("(Idle.dim(), Idle.undo(), true)")
        rig.wait_for(lambda: _calls(rig, n, "start"), 8, what="wluma started again")
        assert rig.probe("Idle.wlumaPaused") is False
        dim = "%d%%" % round(rig.probe("Idle.dimTo") * 100)
        assert dim not in [a[-1] for a in _sets(rig, n)], _sets(rig, n)
    finally:
        _says_active(rig, False)


def check_wluma_started_after_a_shell_that_went_dimmed(rig):
    """A shell that goes while dimmed leaves wluma stopped and the file; the
    next shell starts it again."""
    mark_file = rig.probe("Idle.wlumaMark")
    os.makedirs(os.path.dirname(mark_file), exist_ok=True)
    open(mark_file, "w").close()
    n = len(rig.stub_calls())
    rig.restart_shell("KILL")
    rig.wait_for(lambda: _calls(rig, n, "start"), 15, what="wluma started by the new shell")
    assert not os.path.exists(mark_file)
