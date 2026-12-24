# tools/rig/checks/check_dashboard.py
"""The dashboard's core (modules/dashboard/OverviewPage.qml) turns while
it is on screen and is held still, its animation stopped, while it is
not: before the dashboard first comes down, on another page, once the
dashboard goes back up and with the screens off.

It turns there with appearance.animateCore off (the bar's core still),
as the rig has it: dashboard.spinCore is its own key."""

import time

# a rig of its own, so the first check meets a dashboard never opened
RIG = {"group": "dashboard", "config": {"appearance": {"animateCore": False}}}

# the CoreView under the dashboard plate holding the FrameAnimation named
# "coreSpin" (components/CoreView.qml): whether it runs and the dial's
# angle. Walked by hand, as the probe's find skips what is hidden.
CORE = """(function () {
    function walk(o) {
        if (!o)
            return null;
        const d = o.data || [];
        for (let i = 0; i < d.length; i++)
            if (d[i] && d[i].objectName === "coreSpin")
                return {running: d[i].running, angle: o.dialAngle};
        const kids = o.children || [];
        for (let i = 0; i < kids.length; i++) {
            const f = walk(kids[i]);
            if (f)
                return f;
        }
        return null;
    }
    return walk(root.panel("dashboard", ""));
})()"""


def _core(rig):
    core = rig.probe(CORE)
    assert core is not None, "no coreSpin animation under the dashboard"
    return core


def _still(rig, what):
    """Its animation stopped, and the dial where it was a while later."""
    rig.wait_for(lambda: _core(rig)["running"] is False, 5, what="the core stopped " + what)
    a = _core(rig)["angle"]
    time.sleep(0.6)
    b = _core(rig)
    assert b["running"] is False, (what, b)
    assert b["angle"] == a, ("the core turned " + what, a, b["angle"])


def _turning(rig, what):
    rig.wait_for(lambda: _core(rig)["running"] is True, 5, what="the core running " + what)
    a = _core(rig)["angle"]
    time.sleep(0.6)
    b = _core(rig)
    assert b["running"] is True, (what, b)
    assert b["angle"] != a, ("the core did not turn " + what, a)


def check_core_still_before_opening(rig):
    """Before the dashboard has ever come down its core does not run."""
    assert rig.probe("ShellState.dashboardOpen") is False
    _still(rig, "before the dashboard first opens")


def check_core_turns_only_on_screen(rig):
    """Down on its first page the core turns; on another page, and once
    the dashboard is back up, it stops."""
    mark = rig.mark()
    try:
        rig.ipc("dashboard", "open", "dashboard")
        rig.wait_plate("dashboard", True, 5)
        _turning(rig, "with the dashboard out on its first page")
        rig.ipc("dashboard", "open", "media")
        rig.wait_probe("ShellState.dashboardTab", 1, 5)
        _still(rig, "on the media page")
        rig.ipc("dashboard", "open", "dashboard")
        rig.wait_probe("ShellState.dashboardTab", 0, 5)
        _turning(rig, "back on the first page")
        rig.ipc("dashboard", "close")
        # stopped as it goes back up, not only once it is stowed
        rig.wait_for(lambda: _core(rig)["running"] is False, 1, what="the core stopped as the dashboard lifts")
        rig.wait_plate("dashboard", False, 5)
        rig.wait_probe("ShellState.dashboardOpen", False, 5)
        _still(rig, "with the dashboard stowed")
    finally:
        rig.ipc("dashboard", "close")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_core_still_with_screens_off(rig):
    """With the screens off (Idle.screensOff) the core stops, and turns
    again once they are back on."""
    try:
        rig.ipc("dashboard", "open", "dashboard")
        rig.wait_plate("dashboard", True, 5)
        _turning(rig, "with the dashboard out")
        rig.probe("Idle.screensOff = true")
        _still(rig, "with the screens off")
        rig.probe("Idle.screensOff = false")
        _turning(rig, "with the screens on again")
    finally:
        rig.probe("Idle.screensOff = false")
        rig.ipc("dashboard", "close")


def check_core_still_when_turned_off(rig):
    """dashboard.spinCore false holds it still on its first page."""
    try:
        rig.write_config({"dashboard": {"spinCore": False}})
        rig.wait_probe("Config.dashboard.spinCore", False, 5)
        rig.ipc("dashboard", "open", "dashboard")
        rig.wait_plate("dashboard", True, 5)
        _still(rig, "with dashboard.spinCore off")
    finally:
        rig.ipc("dashboard", "close")
        rig.write_config({"dashboard": {"spinCore": True}})
        rig.wait_probe("Config.dashboard.spinCore", True, 5)
