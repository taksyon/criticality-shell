# tools/rig/checks/check_brightness.py
"""The backlight (services/Brightness.qml): a change the shell asks for
(the keys' shortcuts, `brightness` over IPC, a rod) is marked as asked,
which is what brings the level panel out (modules/osd/Osd.qml); one from
outside (wluma, brightnessctl by hand) is not, so it moves the gauge
quietly. `brightness set` takes a level or a step (+5, -3).

The rig keeps osd.brightness off (rig.SAFETY), so the panel itself is not
seen here; brightnessctl is the rig's stand-in (tools/rig/stub.py)."""

import time

from rig import Skip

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
