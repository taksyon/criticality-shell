# tools/rig/checks/check_brightness.py
"""The backlight (services/Brightness.qml): a change the shell asks for
(the keys' shortcuts, `brightness` over IPC, a rod) is marked as asked,
which is what brings the level panel out (modules/osd/Osd.qml); one from
outside (wluma, brightnessctl by hand) is not, so it moves the gauge
quietly. `brightness set` takes a level or a step (+5, -3). With no
backlight the monitors that take DDC/CI stand in, all of them together.

The rig keeps osd.brightness off (rig.SAFETY): the check of the monitors
turns it on for itself. brightnessctl and ddcutil are the rig's stand-ins
(tools/rig/stub.py), the monitors made up in the file they read."""

import json
import os
import time

from rig import Skip, on_rig

# the default rig: a check here takes a few seconds
RIG = {}


def _sets(rig, n):
    return [c["args"] for c in rig.stub_calls()[n:] if c["cmd"] == "brightnessctl" and "set" in c["args"]]


def _quiet(rig):
    """Back to no ask in hand (the hold runs out 1.5 s after the last)."""
    rig.wait_probe("Brightness.asked", False, 5)


def check_outside_change_is_not_asked(rig):
    """The brightness file moving on its own (wluma) leaves `asked` off;
    `brightness up`, `down` and `set` turn it on, and it goes off again."""
    if not rig.probe("Brightness.available"):
        raise Skip("no backlight in sight of the rig")
    mark = rig.mark()
    _quiet(rig)
    # as the file's reload sets it on an outside change
    rig.probe("Brightness.raw = Brightness.max * 0.5")
    time.sleep(0.3)
    assert rig.probe("Brightness.asked") is False, "an outside change counted as the shell's"
    for call in (("brightness", "up"), ("brightness", "down"), ("brightness", "set", "40")):
        _quiet(rig)
        rig.ipc(*call)
        rig.wait_probe("Brightness.asked", True, 3)
    _quiet(rig)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_set_takes_a_step(rig):
    """`brightness set +5` and `-10` step from where it is, `set 30` goes
    to 30 %, and nonsense changes nothing."""
    if not rig.probe("Brightness.available"):
        raise Skip("no backlight in sight of the rig")
    mark = rig.mark()
    rig.probe("Brightness.raw = Brightness.max * 0.5")
    n = len(rig.stub_calls())
    rig.ipc("brightness", "set", "+5")
    rig.wait_probe("Brightness.pending", -1, 3)
    rig.settle(0.3)
    assert _sets(rig, n)[-1:] and _sets(rig, n)[-1][-1] == "55%", _sets(rig, n)
    rig.probe("Brightness.raw = Brightness.max * 0.5")
    n = len(rig.stub_calls())
    rig.ipc("brightness", "set", "-10")
    rig.wait_probe("Brightness.pending", -1, 3)
    rig.settle(0.3)
    assert _sets(rig, n)[-1:] and _sets(rig, n)[-1][-1] == "40%", _sets(rig, n)
    n = len(rig.stub_calls())
    rig.ipc("brightness", "set", "30")
    rig.wait_probe("Brightness.pending", -1, 3)
    rig.settle(0.3)
    assert _sets(rig, n)[-1:] and _sets(rig, n)[-1][-1] == "30%", _sets(rig, n)
    n = len(rig.stub_calls())
    rig.ipc("brightness", "set", "lots")
    rig.settle(0.5)
    assert _sets(rig, n) == [], _sets(rig, n)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def _monitors(rig, screens, takes=0.4):
    with open(os.path.join(rig.dir, "ddcutil-monitors"), "w") as f:
        json.dump({"takes": takes, "screens": screens}, f)


def _told(rig, bus):
    """What the monitor on this bus was set to, in order."""
    try:
        with open(os.path.join(rig.dir, f"ddcutil-set-{bus}")) as f:
            return [int(line) for line in f]
    except OSError:
        return []


def _looked_at(rig, screens):
    """The rig with no backlight and these monitors, found."""
    _monitors(rig, screens)
    rig.probe("Brightness.devices = []")
    rig.wait_probe("Brightness.looked && !Brightness.backlit", True, 5)
    rig.wait_probe("Displays.ddcState !== 'probing'", True, 15)
    rig.probe("Displays.probeDdc()")
    rig.wait_probe("Displays.ddcState !== 'probing'", True, 15)
    if rig.probe("Displays.ddcState") == "denied":
        raise Skip("no access to the I2C buses here")
    want = {n: m["value"] for n, m in screens.items()}
    rig.wait_for(lambda: _shown(rig) == want, 5, what="the monitors at %s, not %s" % (want, _shown(rig)))


def _shown(rig):
    return dict(rig.probe("Object.keys(Displays.ddc).map(n => [n, Displays.ddc[n].value])"))


@on_rig(group="brightness-monitors")
def check_a_monitor_that_fails(rig):
    """A level the monitor does not take: the newer one waiting is still
    sent, and with none waiting the gauge goes back to where the monitor
    really stands. One known already that is silent as it is looked at is
    asked again."""
    awake = {"DP-1": {"bus": 11, "value": 60}}
    asleep = {"DP-1": {"bus": 11, "value": 60, "asleep": True}}
    _looked_at(rig, awake)
    told = len(_told(rig, 11))
    _monitors(rig, asleep, takes=1)
    rig.ipc("brightness", "set", "20")
    rig.wait_probe("Displays.ddcBusy('DP-1') && !('DP-1' in Displays.ddcPending)", True, 3)
    rig.ipc("brightness", "set", "40")
    time.sleep(0.3)
    # (the stand-in has read of its sleep only at the start of a call)
    _monitors(rig, awake, takes=0.1)
    rig.wait_for(lambda: _told(rig, 11)[told:] == [40], 6, what="the newer level sent after one that failed")
    rig.wait_probe("Displays.ddcBusy('DP-1')", False, 5)

    _monitors(rig, asleep, takes=0.5)
    rig.ipc("brightness", "set", "20")
    rig.wait_probe("Displays.ddc['DP-1'].value", 20, 3)
    rig.wait_probe("Displays.ddcBusy('DP-1') && !('DP-1' in Displays.ddcPending)", True, 3)
    time.sleep(0.2)
    _monitors(rig, awake)
    rig.wait_for(lambda: _shown(rig) == {"DP-1": 60}, 10, what="the level it really stands at")
    # one switched off at its own button: it doesn't even answer after it
    rig.wait_probe("Displays.ddcState", "ok", 10)
    _monitors(rig, asleep)
    rig.ipc("brightness", "set", "20")
    rig.wait_probe("Displays.ddc['DP-1'].value", 20, 3)
    rig.wait_for(lambda: _shown(rig) == {"DP-1": 60}, 10, what="the level it last stood at, with no answer")

    # known, silent, then back at another level
    rig.wait_probe("Displays.ddcState", "ok", 10)
    try:
        rig.probe("(Displays.monitors = [{ name: 'DP-1', description: 'made up', disabled: false }], true)")
        _monitors(rig, asleep)
        rig.probe("Displays.probeDdc()")
        rig.wait_probe("Displays.ddcState", "ok", 10)
        _monitors(rig, {"DP-1": {"bus": 11, "value": 25}})
        rig.wait_for(lambda: _shown(rig) == {"DP-1": 25}, 10, what="the level after it was asked again")
    finally:
        rig.probe("(Displays.monitors = [], true)")
        _monitors(rig, {})


@on_rig(group="brightness-monitors")
def check_a_level_set_while_the_monitors_are_read(rig):
    """The look at them takes seconds, one after another: a step made and
    done in that time is not put back by what was read before it."""
    _looked_at(rig, {"DP-1": {"bus": 12, "value": 60}, "DP-2": {"bus": 13, "value": 80}})
    _monitors(rig, {"DP-1": {"bus": 12, "value": 60}, "DP-2": {"bus": 13, "value": 80, "reads": 3}}, takes=0.1)
    rig.probe("Displays.probeDdc()")
    time.sleep(0.8)
    rig.ipc("brightness", "up")
    rig.wait_for(lambda: _told(rig, 12)[-1:] == [65] and _told(rig, 13)[-1:] == [85], 2, what="the step on both")
    assert rig.probe("Displays.ddcState") == "probing", "the step came after the look, so this shows nothing"
    rig.wait_probe("Displays.ddcState", "ok", 10)
    rig.settle(0.3)
    assert _shown(rig) == {"DP-1": 65, "DP-2": 85}, _shown(rig)


@on_rig(group="brightness-monitors")
def check_steps_of_monitors(rig):
    """`brightness set +5` moves each from where it is, as the key does; a
    monitor with few levels moves one of them at least; and with no gauge
    (osd.brightness off) the first key looks for the monitors."""
    try:
        _looked_at(rig, {"DP-1": {"bus": 14, "value": 30}, "DP-2": {"bus": 15, "value": 80}})
        rig.ipc("brightness", "set", "+5")
        rig.wait_for(lambda: _told(rig, 14) == [35] and _told(rig, 15) == [85], 5, what="+5 on each: %s %s" % (_told(rig, 14), _told(rig, 15)))
        rig.wait_probe("Displays.ddcNames.some(n => Displays.ddcBusy(n))", False, 5)
        rig.probe("(Displays.ddc = { 'DP-1': { bus: 14, value: 6, max: 10 } }, Displays.ddcNames = ['DP-1'], true)")
        for want in (5, 4, 3, 2, 1, 1):
            rig.ipc("brightness", "down")
            rig.wait_probe("Displays.ddc['DP-1'].value", want, 3)
        rig.ipc("brightness", "set", "1")
        rig.settle(0.3)
        assert rig.probe("Displays.ddc['DP-1'].value") == 1, "a monitor with few levels went quite off"
        rig.probe("(Displays.ddc = { 'DP-1': { bus: 14, value: 0, max: 10 } }, true)")
        rig.ipc("brightness", "down")
        rig.settle(0.3)
        assert rig.probe("Displays.ddc['DP-1'].value") == 0, "a step down made it brighter"
        rig.wait_probe("Displays.ddcBusy('DP-1')", False, 5)
        rig.probe("(Config.osd.brightness = false, Displays.ddc = {}, Displays.ddcNames = [], Displays.ddcState = '', true)")
        rig.ipc("brightness", "up")
        rig.wait_probe("Brightness.available", True, 10)
    finally:
        _monitors(rig, {})


# (a rig of its own: they are found by themselves only once)
@on_rig(group="brightness-found")
def check_monitors_stand_in_for_a_backlight(rig):
    """Two monitors and no backlight: found by themselves with no tick or
    panel, then the rod's `set`, a step each from where it is, the panel
    out for it, one write at a time to each with the last one the level
    shown, the idle dimmer keeping off, and one that sleeps kept."""
    mark = rig.mark()
    _monitors(rig, {"DP-1": {"bus": 8, "value": 60}, "DP-2": {"bus": 9, "value": 80}})
    rig.settle(3)  # (the panel and the ticks are held off until 2.5 s after the start)
    rig.probe("Brightness.devices = []")
    rig.probe("Config.osd.brightness = true")
    rig.wait_probe("Displays.ddcState !== '' && Displays.ddcState !== 'probing'", True, 10)
    if rig.probe("Displays.ddcState") == "denied":
        raise Skip("no access to the I2C buses here")
    rig.wait_probe("Brightness.available", True, 5)
    assert abs(rig.probe("Brightness.value") - 0.7) < 0.001, rig.probe("Brightness.value")
    assert rig.probe("Brightness.asked") is False, "the first reading counted as asked for"
    assert not rig.plates()["levels"], "the first reading brought the panel out"

    # a step: each from where it is, and the panel comes out
    rig.ipc("brightness", "up")
    rig.wait_plate("levels", True)
    rig.wait_for(lambda: _told(rig, 8) == [65] and _told(rig, 9) == [85], what="a step to each monitor")

    # a rod dragged: many levels, few writes, the last one right on both
    for v in range(60, 19, -4):
        rig.probe(f"Brightness.set({v / 100})")
    rig.wait_for(lambda: _told(rig, 8)[-1] == 20 and _told(rig, 9)[-1] == 20, what="the last level on both")
    rig.settle(1)
    for bus in (8, 9):
        assert _told(rig, bus)[-1] == 20 and len(_told(rig, bus)) < 9, _told(rig, bus)
    assert abs(rig.probe("Brightness.value") - 0.2) < 0.001

    # never quite off
    rig.ipc("brightness", "set", "0")
    rig.wait_for(lambda: _told(rig, 8)[-1] == 1, what="the lowest level")

    # the idle dimmer is for backlights
    dims = "Idle.enabled && Idle.dimAt > 0 ? Idle.dims : 'not armed'"
    try:
        # (by the probe: a rig's config never arms the timeouts)
        rig.probe("(Config.idle.lock = Config.idle.screenOff = Config.idle.sleep = 0, Config.idle.dim = 3000, true)")
        rig.probe("(Config.idle.holdOnAudio = Config.idle.holdOnVideo = false, Config.idle.enabled = true)")
        rig.wait_probe("Idle.enabled && Idle.dimAt === 3000", True, 10)
        assert rig.probe(dims) is False, "the monitors would be dimmed"
        rig.probe("Brightness.devices = ['made-up']")
        rig.probe("(Brightness.max = 100, true)")
        assert rig.probe(dims) is True, "a backlight would not be"
    finally:
        rig.probe("Brightness.devices = []")
        rig.probe("Config.idle.enabled = false")
        rig.probe("(Brightness.max = Brightness.monitors.length > 0 ? 100 : 0, true)")

    # one asleep keeps its place; one unplugged goes
    _monitors(rig, {"DP-1": {"bus": 8, "value": 40}, "DP-2": {"bus": 9, "value": 1, "asleep": True}})
    rig.wait_probe("Displays.ddcBusy('DP-1') || Displays.ddcBusy('DP-2')", False, 5)
    rig.probe("Displays.probeDdc()")
    rig.wait_probe("Math.round(Displays.ddc['DP-1'].value)", 40, 10)
    assert rig.probe("Displays.ddcNames.join()") == "DP-1,DP-2"
    _monitors(rig, {"DP-1": {"bus": 8, "value": 40}})
    rig.wait_probe("Displays.ddcState", "ok", 10)
    rig.probe("Displays.probeDdc()")
    rig.wait_probe("Displays.ddcNames.join()", "DP-1", 10)
    _monitors(rig, {})
    rig.wait_probe("Displays.ddcState", "ok", 10)
    rig.probe("Displays.probeDdc()")
    rig.wait_probe("Brightness.available", False, 10)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
