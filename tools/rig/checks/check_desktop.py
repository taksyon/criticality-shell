# tools/rig/checks/check_desktop.py
"""The desktop side, against the fake Hyprland: what Hyprland announces
shows up in the shell's state, the bar's workspace cells send the right
dispatch (Lua and classic), a window that follows you is brought, focused
and closed, the launcher runs what is typed, a notification pops up and
is logged, and a script's alarm window goes through its stages."""

import json
import os

from rig import REPO, on_rig

# A rig of this file's own (`group`). As on every rig, the windows of the
# annunciator's board that read the real machine (the journal, the load,
# the disks) are switched off (ALARM_BOARD in rig.py): only a script's
# window can trip, so "first out" and the counts are the same on every
# run. check_classic_syntax asks for a second, classic-syntax rig.
RIG = {"group": "desktop", "timeout": 240}

# The bar on the left edge of the default rig: the hexagon of workspace n
CELL_X = 26
# the launcher's command line (a click there gives it the keyboard and
# starts nothing, whatever the list under it holds)
LAUNCHER_LINE = (900, 728)
# where a notification pops up, top right
POPUP_BOX = (1400, 20, 380, 85)
# away from the bar and every panel
REST = (900, 400)

SETTINGS = "Shell settings"
ACTIVE = "Hyprland.focusedWorkspace?.id ?? null"
SPECIAL = "Hypr.specialWorkspaceFor(Hyprland.focusedMonitor)?.name ?? null"
# the fake desktop's second window, the first of workspace 2
NVIM = "5a5a00000002"


def _cell(n):
    return (CELL_X, 39 + 35 * (n - 1))


def _focus(rig, ws):
    """The dispatch that goes to a workspace, in the rig's syntax."""
    return 'hl.dsp.focus({ workspace = "%s" })' % ws if rig.lua else "workspace %s" % ws


def _special(rig, name):
    return 'hl.dsp.workspace.toggle_special("%s")' % name if rig.lua else "togglespecialworkspace %s" % name


def _focus_window(rig, address):
    return 'hl.dsp.focus({ window = "address:%s" })' % address if rig.lua else "focuswindow address:%s" % address


def _front_steps(rig, address):
    """The keyboard and the top of the z order (Hypr.frontRequest, no lift)."""
    if rig.lua:
        w = '"address:%s"' % address
        return ["hl.dispatch(hl.dsp.focus({ window = %s }))" % w, 'hl.dispatch(hl.dsp.window.alter_zorder({ mode = "top", window = %s }))' % w]
    return ["focuswindow address:%s" % address, "alterzorder top,address:%s" % address]


def _front(rig, address):
    """The dispatches that put a window here in front of you."""
    steps = _front_steps(rig, address)
    return ["function() %s end" % "; ".join(steps)] if rig.lua else steps


def _go(rig, ws):
    """Workspace `ws` in front, and no special workspace over it."""
    rig.ctl("special", "off")
    rig.ctl("workspace", ws)
    rig.wait_probe(ACTIVE, ws)
    rig.wait_probe(SPECIAL, None)


def _sent(rig, since, count=1):
    """The dispatches after `since`, once there are `count` of them and
    no more are coming."""
    rig.wait_for(lambda: len(rig.dispatches(since)) >= count, 8, what="%d dispatch(es)" % count)
    rig.settle(0.4)
    return rig.dispatches(since)


def _none_sent(rig, since):
    rig.settle(0.7)
    assert rig.dispatches(since) == [], rig.dispatches(since)


# ---- what Hyprland announces ---------------------------------------


def check_workspace_change(rig):
    """A workspace switch moves the focused workspace and the active window."""
    _go(rig, 1)
    try:
        rig.ctl("workspace", 2)
        rig.wait_probe(ACTIVE, 2)
        rig.wait_probe("Hyprland.focusedMonitor.activeWorkspace.id", 2)
        rig.wait_probe("Hypr.activeToplevel?.address ?? null", NVIM)
        assert rig.probe("Hypr.activeClass()") == "foot"
        assert rig.probe("Hypr.activeToplevel.workspace.id") == 2
        # an empty workspace has no active window (Hyprland would still
        # name the last one)
        rig.ctl("workspace", 4)
        rig.wait_probe(ACTIVE, 4)
        rig.wait_probe("Hypr.activeToplevel === null", True)
        assert rig.probe("Hypr.activeClass()") == ""
        assert rig.probe("Hypr.workspaceById(4)?.toplevels.values.length") == 0
    finally:
        _go(rig, 1)


def check_special_workspace(rig):
    """A special workspace opened and closed is the one in front of you."""
    _go(rig, 2)
    try:
        assert rig.probe("Hypr.hereWorkspace()?.name") == "2"
        rig.ctl("special", "scratch")
        rig.wait_probe(SPECIAL, "special:scratch")
        assert rig.probe("Hypr.isSpecial(Hypr.specialWorkspaceFor(Hyprland.focusedMonitor))") is True
        assert rig.probe("Hypr.hereWorkspace()?.name") == "special:scratch"
        # the workspace under it is still the monitor's own
        assert rig.probe(ACTIVE) == 2
        # the bar's special cells: bar.workspaces.specialOrder first, other
        # names by name, then a spare with the first free s<n>
        cells = rig.probe("Hypr.specialsFor('scratch', Hypr.specialWorkspaceFor(Hyprland.focusedMonitor)).map(e => [e.name, e.spare])")
        assert cells == [["special", False], ["scratch", False], ["sysmon", False], ["s1", True]], cells
        rig.ctl("special", "off")
        rig.wait_probe(SPECIAL, None)
        assert rig.probe("Hypr.hereWorkspace()?.name") == "2"
    finally:
        _go(rig, 1)


def check_urgent(rig):
    """An urgent window marks its workspace until you go there."""
    urgent = "Hyprland.workspaces.values.filter(w => w.urgent).map(w => w.id)"
    _go(rig, 1)
    try:
        assert rig.probe(urgent) == [], rig.probe(urgent)
        rig.ctl("urgent", 5)
        rig.wait_probe(urgent, [5])
        # going somewhere else does not answer it
        rig.ctl("workspace", 2)
        rig.wait_probe(ACTIVE, 2)
        rig.settle(0.4)
        assert rig.probe(urgent) == [5], rig.probe(urgent)
        rig.ctl("workspace", 5)
        rig.wait_probe(urgent, [])
    finally:
        _go(rig, 1)


def check_fullscreen(rig):
    """Fullscreen shows on the workspace and on the windows that have it."""
    full = "Hyprland.toplevels.values.filter(t => t.lastIpcObject.fullscreen > 0).map(t => t.address).sort()"
    _go(rig, 2)
    try:
        assert rig.probe("Hypr.workspaceById(2).hasFullscreen") is False
        rig.ctl("fullscreen", 1)
        rig.wait_probe("Hypr.workspaceById(2).hasFullscreen", True)
        # (the fake Hyprland has two windows on workspace 2)
        rig.wait_probe(full, ["5a5a00000002", "5a5a00000003"])
        assert rig.probe("Hypr.workspaceById(1).hasFullscreen") is False
        # one window alone
        rig.ctl("fullscreen", 1, "0x5a5a00000003")
        rig.wait_probe(full, ["5a5a00000003"])
        rig.ctl("fullscreen", 0)
        rig.wait_probe("Hypr.workspaceById(2).hasFullscreen", False)
        rig.wait_probe(full, [])
    finally:
        rig.ctl("fullscreen", 0)
        _go(rig, 1)


def check_submap(rig):
    """A submap is named while it is on, and leaveSubmap() dispatches a reset."""
    try:
        assert rig.probe("Hypr.submap") == ""
        rig.ctl("submap", "resize")
        rig.wait_probe("Hypr.submap", "resize")
        n = len(rig.dispatches())
        rig.probe("Hypr.leaveSubmap()")
        assert _sent(rig, n) == ['hl.dsp.submap("reset")' if rig.lua else "submap reset"]
        # (the fake Hyprland follows the Lua form of it only)
        if rig.lua:
            rig.wait_probe("Hypr.submap", "")
        # Hyprland says "default" for none
        rig.ctl("submap", "default")
        rig.wait_probe("Hypr.submap", "")
    finally:
        rig.ctl("submap", "reset")


def check_title(rig):
    """A window's new title reaches the active window."""
    title = "Hypr.activeToplevel?.title ?? null"
    _go(rig, 1)
    rig.ctl("workspace", 2)
    rig.wait_probe("Hypr.activeToplevel?.address ?? null", NVIM)
    old = rig.wait_probe(title, lambda t: bool(t))
    try:
        rig.ctl("title", "rig desk: a new title")
        rig.wait_probe(title, "rig desk: a new title")
        # the same window, and still on its workspace
        assert rig.probe("Hypr.activeToplevel.address") == NVIM
        assert rig.probe(ACTIVE) == 2
    finally:
        rig.ctl("title", old)
        rig.wait_probe(title, old)
        _go(rig, 1)


# ---- the bar's workspace cells -----------------------------------------


def _cells_clicked(rig):
    _go(rig, 1)
    try:
        n = len(rig.dispatches())
        rig.click(*_cell(5))
        assert _sent(rig, n) == [_focus(rig, 5)], rig.dispatches(n)
        # the fake Hyprland goes there, and the shell follows
        rig.wait_probe(ACTIVE, 5)
        # the cell of the workspace in front does nothing
        n = len(rig.dispatches())
        rig.click(*_cell(5))
        _none_sent(rig, n)
        # with a special workspace open, an ordinary cell puts it away
        # first, then goes
        rig.ctl("special", "scratch")
        rig.wait_probe(SPECIAL, "special:scratch")
        n = len(rig.dispatches())
        rig.click(*_cell(3))
        assert _sent(rig, n, 2) == [_special(rig, "scratch"), _focus(rig, 3)], rig.dispatches(n)
        rig.wait_probe(SPECIAL, None)
        rig.wait_probe(ACTIVE, 3)
        # and the cell of the workspace under the special one closes it.
        # (The shell also asks for workspace 3 again, as that cell does
        # not count as the active one while a special is open; whether
        # it should is left open here, so both are let through.)
        rig.ctl("special", "sysmon")
        rig.wait_probe(SPECIAL, "special:sysmon")
        n = len(rig.dispatches())
        rig.click(*_cell(3))
        sent = _sent(rig, n)
        assert sent in ([_special(rig, "sysmon")], [_special(rig, "sysmon"), _focus(rig, 3)]), sent
        rig.wait_probe(SPECIAL, None)
        assert rig.probe(ACTIVE) == 3
    finally:
        rig.move(*REST)
        _go(rig, 1)


def _cells_scrolled(rig):
    _go(rig, 2)
    try:
        rig.move(*_cell(4))
        # a wheel notch is one workspace: down is the next
        n = len(rig.dispatches())
        rig.wheel(1)
        assert _sent(rig, n) == [_focus(rig, "r+1")], rig.dispatches(n)
        rig.wait_probe(ACTIVE, 3)
        n = len(rig.dispatches())
        rig.wheel(-1)
        assert _sent(rig, n) == [_focus(rig, "r-1")], rig.dispatches(n)
        rig.wait_probe(ACTIVE, 2)
        # a touchpad swipe is one workspace too, however long it runs
        n = len(rig.dispatches())
        rig.pointer.scroll(90)
        assert _sent(rig, n) == [_focus(rig, "r+1")], rig.dispatches(n)
        rig.wait_probe(ACTIVE, 3)
        # with a special workspace open the wheel walks the special ones
        # (special, scratch, sysmon): down is the next in the list
        rig.ctl("special", "scratch")
        rig.wait_probe(SPECIAL, "special:scratch")
        rig.settle(0.5)
        n = len(rig.dispatches())
        rig.wheel(1)
        assert _sent(rig, n) == [_special(rig, "sysmon")], rig.dispatches(n)
        rig.wait_probe(SPECIAL, "special:sysmon")
        n = len(rig.dispatches())
        rig.wheel(-2)
        assert _sent(rig, n, 2) == [_special(rig, "scratch"), _special(rig, "special")], rig.dispatches(n)
        rig.wait_probe(SPECIAL, "special:special")
        assert rig.probe(ACTIVE) == 3
    finally:
        rig.move(*REST)
        _go(rig, 1)


def check_cell_click(rig):
    """A click on a workspace cell dispatches a focus, and closes a special one."""
    _cells_clicked(rig)


def check_cell_scroll(rig):
    """The wheel and a swipe over the cells step one workspace, or one special."""
    _cells_scrolled(rig)


def check_scroll_settings(rig):
    """bar.scroll.workspaces off stops the wheel; showEmpty off steps by open ones."""
    _go(rig, 2)
    try:
        rig.move(*_cell(1))
        rig.write_config({"bar": {"scroll": {"workspaces": False}}})
        rig.wait_probe("Config.bar.scroll.workspaces", False)
        n = len(rig.dispatches())
        rig.wheel(1)
        _none_sent(rig, n)
        # only the workspaces with windows have cells: the wheel goes to
        # the next of those ("e+1"), not the next number
        rig.write_config({"bar": {"scroll": {"workspaces": True}, "workspaces": {"showEmpty": False}}})
        rig.wait_probe("Config.bar.scroll.workspaces && !Config.bar.workspaces.showEmpty", True)
        rig.settle(0.6)
        rig.move(*_cell(1))
        n = len(rig.dispatches())
        rig.wheel(1)
        assert _sent(rig, n) == [_focus(rig, "e+1")], rig.dispatches(n)
    finally:
        rig.write_config({"bar": {"scroll": {"workspaces": True}, "workspaces": {"showEmpty": True}}})
        rig.wait_probe("Config.bar.scroll.workspaces && Config.bar.workspaces.showEmpty", True)
        rig.move(*REST)
        _go(rig, 1)


def check_corner_scroll(rig):
    """In the corner of the screen by the workspaces the wheel changes
    workspace, on every edge the bar can stand on, and over the core
    beside them; not past the cells, nor with something else in the
    corner. Up a side the workspaces are the first thing on the bar and
    the core stands under them."""
    bar = "root.find(null, 'objectName', 'barMenuArea').parent"
    first = rig.read_config()["bar"]["entries"]
    w, h = rig.size
    _go(rig, 2)

    def turns(x, y, why):
        rig.move(x, y)
        rig.settle(0.2)
        n = len(rig.dispatches())
        rig.wheel(1)
        assert _sent(rig, n) == [_focus(rig, "r+1")], (why, rig.dispatches(n))
        rig.settle(0.3)

    def still(x, y, why):
        rig.move(x, y)
        rig.settle(0.2)
        n = len(rig.dispatches())
        rig.wheel(1)
        _none_sent(rig, n)

    def stand(side, entries):
        rig.write_config({"bar": {"side": side, "entries": entries}})
        rig.wait_probe("Config.bar.side + Config.bar.entries.join()", side + ",".join(entries))
        rig.settle(1)

    try:
        for side, x, y in (("left", 0, 0), ("right", w - 1, 0), ("top", 0, 0), ("bottom", 0, h - 1)):
            for entries in (first, ["launcher", "workspaces"] + first[2:] + ["logo"]):
                stand(side, entries)
                if side in ("left", "right"):
                    assert rig.probe(bar + ".shown.slice(0, 2)") == ["workspaces", "logo"], (side, entries, rig.probe(bar + ".shown"))
                turns(x, y, "the corner, bar %s, %s" % (side, entries))
            rig.shot("corner-" + side)
        # along the top as it comes, the core is in the corner: over it too
        stand("top", first)
        assert rig.probe(bar + ".shown.slice(0, 2)") == ["logo", "workspaces"]
        turns(*rig.probe("root.spot(root.find(%s, 'popoutName', 'core'))" % bar), "over the core")
        far = rig.probe("(c => c.mapToItem(null, c.width, 0).x)(root.find(null, 'objectName', 'barCorner'))")
        still(far + 12, 4, "past the cells")
        # something else in the corner: nothing to turn
        stand("top", ["clock"] + first[:-2])
        still(0, 0, "the clock in the corner")
    finally:
        rig.write_config({"bar": {"side": "left", "entries": first}})
        rig.wait_probe("Config.bar.side", "left")
        rig.move(*REST)
        _go(rig, 1)


# ---- a window that follows you ---------------------------------------


def check_bar_menu(rig):
    """A right click on the bar where no entry takes one (its spacer)
    opens the bar's menu by the pointer; a second one puts it away; its
    BAR SETTINGS row opens the settings window on the Bar tab and shuts
    the menu."""
    pop = "root.panel('popouts', '')"
    rig.ipc("settings", "close")
    rig.wait_probe("ShellState.settingsOpen", False)
    rig.ipc("bar", "close")
    rig.wait_probe(pop + ".current", "")
    try:
        spacer = "root.find(null, 'objectName', 'barMenuArea').parent.spacerItem"
        at = rig.probe("root.spot(%s)" % spacer)
        assert at, "the bar has no spacer to click on"
        # two places on the spacer, a good way apart along the bar (it
        # stands up the left side here): the menu comes out by each
        reach = rig.probe(spacer + ".height")
        assert reach >= 200, "the spacer is too short to tell two clicks apart: %s" % reach
        rows = []
        for y in (at[1] - reach // 3, at[1] + reach // 3):
            rig.click(at[0], y, button="right")
            rig.wait_probe(pop + ".current", "barmenu")
            rig.wait_for(lambda: rig.spot("objectName", "barMenu-settings"), 5, what="the menu's row")
            rig.settle(0.8)
            rows.append(rig.spot("objectName", "barMenu-settings"))
            assert rig.probe(pop + ".lockable") is False
            # a second right click puts it away
            rig.click(at[0], y, button="right")
            rig.wait_probe(pop + ".current", "")
            rig.settle(0.6)
        moved = rows[1][1] - rows[0][1]
        want = 2 * (reach // 3)
        assert abs(moved - want) <= 4, "the menu does not follow the pointer: its row at %s and %s, the clicks %s apart" % (rows[0], rows[1], want)
        assert abs(rows[0][1] - (at[1] - reach // 3)) < 60, "the menu is not by the pointer: %s, clicked at y %s" % (rows[0], at[1] - reach // 3)
        rig.click(at[0], at[1], button="right")
        rig.wait_probe(pop + ".current", "barmenu")
        rig.settle(0.6)
        rig.click(*rig.spot("objectName", "barMenu-settings"))
        rig.wait_probe("ShellState.settingsOpen", True)
        rig.wait_probe("Zoom.open['settings']?.shows?.here?.id ?? ''", "bar", 10)
        rig.wait_probe(pop + ".current", "")
    finally:
        rig.ipc("bar", "close")
        rig.ipc("settings", "close")
        rig.wait_probe("ShellState.settingsOpen", False)


def _bar_edit(rig):
    """The bar's menu opened on its spacer and turned to EDIT BAR."""
    pop = "root.panel('popouts', '')"
    at = rig.probe("root.spot(root.find(null, 'objectName', 'barMenuArea').parent.spacerItem)")
    rig.click(at[0], at[1], button="right")
    rig.wait_probe(pop + ".current", "barmenu")
    rig.click(*_seen(rig, "barMenu-edit"))
    _seen(rig, "barEdit-track")


def _seen(rig, name):
    rig.wait_for(lambda: rig.spot("objectName", name), 5, what=name)
    return rig.at_rest(lambda: rig.spot("objectName", name))


def _bar_saved(rig, key):
    at = rig.read_config()["bar"]
    for part in key.split("."):
        at = at[part]
    return at


def _bar_back(rig, first):
    rig.ipc("bar", "close")
    rig.write_config({"bar": dict(first, screens={})})
    rig.wait_probe("Config.bar.side + Config.bar.width + Config.bar.entries.join() + Object.keys(Config.bar.screens).length", first["side"] + str(first["width"]) + ",".join(first["entries"]) + "0")
    rig.move(*REST)
    rig.settle(1)


def check_bar_edit(rig):
    """The menu's EDIT BAR row turns the plate to its second page and does
    not shut it. On its BAR leaf: the track sets the bar's width, taken
    only once the hand is off it (the plate moves with the bar's edge);
    the plus key a px more, a moment later; the cells' keys, a clock chip
    and a switch are written; the header's key goes back to the rows; a
    side chip moves the bar and shuts the plate. Every change is in
    shell.json."""
    pop = "root.panel('popouts', '')"
    first = rig.read_config()["bar"]
    rig.ipc("bar", "close")
    rig.wait_probe(pop + ".current", "")
    spot = lambda name: _seen(rig, name)
    saved = lambda key: _bar_saved(rig, key)
    try:
        _bar_edit(rig)
        assert rig.probe(pop + ".current") == "barmenu", "EDIT BAR shut the menu"
        assert rig.spot("objectName", "barMenu-settings") is None, "the rows are still up under the page"
        rig.shot("bar-edit")
        page = "root.find(null, 'objectName', 'barEdit-page')"
        # at a large text size every leaf still fits its plate
        rig.write_config({"appearance": {"fontScale": 1.35}})
        rig.wait_probe("Config.appearance.fontScale", 1.35)
        for leaf in ("entries", "lamps", "tray", "bar"):
            rig.click(*spot("barEdit-leaf-" + leaf))
            rig.wait_probe(page + ".leaf", leaf)
            rig.settle(0.6)
            rig.shot("bar-edit-large-" + leaf)
            fits = rig.probe("(p => [p.implicitWidth, p.width])(%s)" % page)
            assert fits[0] <= fits[1] + 1, "the %s leaf wants %s px of its %s" % (leaf, fits[0], fits[1])
        rig.write_config({"appearance": {"fontScale": 1}})
        rig.wait_probe("Config.appearance.fontScale", 1)
        rig.settle(0.8)

        # the track: nothing moves until the hand lets go
        was = rig.probe("Config.bar.width")
        x, y = spot("barEdit-track")
        reach = rig.probe("root.find(null, 'objectName', 'barEdit-track').width")
        rig.drag((x - reach // 2 + 2, y), (x + reach // 4, y))
        rig.wait_for(lambda: rig.probe("Config.bar.width") != was, 5, what="the bar's new width")
        wide = rig.probe("Config.bar.width")
        assert 120 <= wide <= 140, "three quarters along the track is %s px" % wide
        rig.wait_for(lambda: saved("width") == wide, 5, what="the width in shell.json")
        rig.settle(0.8)
        # the plus key: a px, once the presses have stopped
        at = spot("barEdit-more")
        rig.click(*at)
        rig.click(*at)
        assert rig.probe("Config.bar.width") == wide, "the bar followed the key at once"
        rig.wait_probe("Config.bar.width", wide + 2, 5)
        rig.wait_for(lambda: saved("width") == wide + 2, 5, what="the width in shell.json")
        rig.settle(0.8)
        rig.shot("bar-edit-wide")

        # the cells, a chip and two switches
        cells = first["workspaces"]["shown"]
        rig.click(*spot("barEdit-cells-less"))
        rig.wait_probe("Config.bar.workspaces.shown", cells - 1)
        rig.wait_for(lambda: saved("workspaces.shown") == cells - 1, 5, what="the cells in shell.json")
        rig.click(*spot("barEdit-showEmpty"))
        rig.wait_probe("Config.bar.workspaces.showEmpty", not first["workspaces"]["showEmpty"])
        rig.click(*spot("barEdit-clock-showSeconds"))
        rig.wait_probe("Config.bar.clock.showSeconds", not first["clock"]["showSeconds"])
        rig.wait_for(lambda: saved("clock.showSeconds") != first["clock"]["showSeconds"], 5, what="the seconds in shell.json")
        rig.click(*spot("barEdit-clickToOpen"))
        rig.wait_probe("Config.bar.clickToOpen", not first["clickToOpen"])
        rig.wait_for(lambda: saved("clickToOpen") != first["clickToOpen"], 5, what="the switch in shell.json")

        # the screens with a bar: never the last one off; a second comes
        # off and back (one screen here: the row is not shown)
        only = rig.probe(page + ".screens")
        assert len(only) == 1 and rig.spot("objectName", "barEdit-screen-" + only[0]) is None, only
        rig.probe(page + ".setBarred('%s', false)" % only[0])
        assert rig.probe("Config.bar.excludedScreens.length") == 0, "the only bar there is was taken away"
        rig.probe(page + ".setBarred('DP-9', false)")
        rig.wait_for(lambda: saved("excludedScreens") == ["DP-9"], 5, what="the screen in shell.json")
        rig.probe(page + ".setBarred('DP-9', true)")
        rig.wait_for(lambda: saved("excludedScreens") == [], 5, what="the screen out of shell.json")

        # back to the rows by the header's key
        rig.probe("(m => m.actionRequested())(root.find(null, 'objectName', 'barMenu-panel'))")
        spot("barMenu-settings")
        assert rig.spot("objectName", "barEdit-track") is None, "the page is still up over the rows"
        assert rig.probe("BarLayout.editing") == "", "the bar still thinks it is being edited"

        # a side chip: the bar goes there, the plate shuts
        rig.click(*spot("barMenu-edit"))
        rig.click(*spot("barEdit-side-top"))
        rig.wait_probe("Config.bar.side", "top")
        rig.wait_probe(pop + ".current", "")
        rig.wait_for(lambda: saved("side") == "top", 5, what="the side in shell.json")
        rig.settle(1)
        _bar_edit(rig)
        rig.shot("bar-edit-top")
    finally:
        _bar_back(rig, first)


def check_bar_edit_leaves(rig):
    """EDIT BAR's other leaves. ENTRIES: an entry is taken off the bar and
    put back (last), and moved a place by its arrow; OWN LIST gives this
    screen a list of its own (bar.screens), which is the one changed from
    then on while bar.entries stands, and dropped again the bar shows
    bar.entries. LAMPS: a lamp off and on. TRAY: a name left out that
    nothing answers to is listed, and a click drops it."""
    pop = "root.panel('popouts', '')"
    bar = "root.find(null, 'objectName', 'barMenuArea').parent"
    first = rig.read_config()["bar"]
    rig.ipc("bar", "close")
    rig.wait_probe(pop + ".current", "")
    spot = lambda name: _seen(rig, name)
    saved = lambda key: _bar_saved(rig, key)
    try:
        rig.write_config({"bar": {"tray": {"hidden": ["no-such-applet"]}}})
        rig.wait_probe("Config.bar.tray.hidden.length", 1)
        _bar_edit(rig)
        page = "root.find(null, 'objectName', 'barEdit-page')"
        screen = rig.probe(page + ".screen")
        assert screen, "the page does not know its screen"
        assert rig.probe("BarLayout.editing") == screen
        rig.click(*spot("barEdit-leaf-entries"))
        rig.wait_probe(page + ".leaf", "entries")

        # an entry off and on again (it comes back last), and up a place
        rig.click(*spot("barEdit-entry-clock"))
        rig.wait_for(lambda: "clock" not in rig.probe("Config.bar.entries"), 5, what="the clock off the bar")
        assert "clock" not in saved("entries")
        assert "clock" not in rig.probe(bar + ".shown")
        rig.settle(0.3)
        rig.click(*spot("barEdit-entry-clock"))
        rig.wait_for(lambda: rig.probe("Config.bar.entries")[-1] == "clock", 5, what="the clock back, last")
        rig.settle(0.3)
        before = rig.probe("Config.bar.entries")
        rig.click(*spot("barEdit-up-clock"))
        want = before[:-2] + ["clock", before[-2]]
        rig.wait_for(lambda: rig.probe("Config.bar.entries") == want, 5, what="the clock a place up")
        rig.wait_for(lambda: saved("entries") == want, 5, what="the order in shell.json")
        rig.shot("bar-edit-entries")

        # a list of this screen's own: begun as a copy, then the one changed
        rig.click(*spot("barEdit-own"))
        rig.wait_for(lambda: saved("screens") == {screen: {"entries": want}}, 5, what="the screen's own list in shell.json")
        rig.settle(0.3)
        rig.click(*spot("barEdit-entry-tray"))
        mine = [e for e in want if e != "tray"]
        rig.wait_for(lambda: saved("screens") == {screen: {"entries": mine}}, 5, what="the tray off this screen's list")
        assert saved("entries") == want, "everyone's list changed with this screen's"
        rig.wait_for(lambda: "tray" not in rig.probe(bar + ".listed"), 5, what="the bar on its own list")
        # another screen would still show everyone's
        assert rig.probe("BarLayout.entries('DP-9')") == want
        rig.click(*spot("barEdit-own"))
        rig.wait_for(lambda: saved("screens") == {}, 5, what="the own list dropped")
        rig.wait_for(lambda: rig.probe(bar + ".listed") == want, 5, what="the bar on everyone's list again")

        # a lamp off and on
        rig.click(*spot("barEdit-leaf-lamps"))
        rig.click(*spot("barEdit-lamp-notifications"))
        rig.wait_probe("Config.bar.status.notifications", not first["status"]["notifications"])
        rig.wait_for(lambda: saved("status.notifications") != first["status"]["notifications"], 5, what="the lamp in shell.json")
        rig.shot("bar-edit-lamps")
        rig.click(*spot("barEdit-lamp-notifications"))
        rig.wait_probe("Config.bar.status.notifications", first["status"]["notifications"])

        # a name left out that nothing in the tray answers to
        rig.click(*spot("barEdit-leaf-tray"))
        rig.shot("bar-edit-tray")
        rig.click(*spot("barEdit-tray-no-such-applet"))
        rig.wait_for(lambda: saved("tray.hidden") == [], 5, what="the name out of shell.json")
        # what is in the tray: left out by its id, put back by whatever hides it
        row = page + ".trayToggle({name: 'Blueman', here: true, on: true})"
        rig.probe(row)
        rig.wait_for(lambda: saved("tray.hidden") == ["blueman"], 5, what="an item's name in shell.json")
    finally:
        rig.write_config({"bar": {"tray": {"hidden": first["tray"]["hidden"]}}})
        _bar_back(rig, first)


def check_bar_edit_steps_back(rig):
    """EDIT BAR's three keys under every leaf. UNDO takes the last change
    back, and Ctrl+Z the one before it, each out of shell.json too; a drag
    along the track is one step, not one for every px. RESET puts the bar
    back as it was when the page opened, DEFAULTS makes it the shell's
    own, and UNDO takes either back whole. A step back to another edge
    shuts the plate as a side chip does, and the page opened again still
    has its steps. With nothing to take back the keys are dark."""
    pop = "root.panel('popouts', '')"
    first = rig.read_config()["bar"]
    rig.ipc("bar", "close")
    rig.wait_probe(pop + ".current", "")
    spot = lambda name: _seen(rig, name)
    saved = lambda key: _bar_saved(rig, key)
    can = lambda name: rig.probe("root.find(null, 'objectName', 'barEdit-%s').can" % name)
    steps = lambda: rig.probe("BarLayout.steps.length")
    try:
        # not the shell's own as the page opens: the status lamp is off
        rig.write_config({"bar": {"status": {"bluetooth": False}}})
        rig.wait_probe("Config.bar.status.bluetooth", False)
        _bar_edit(rig)
        assert steps() == 0 and not can("undo") and not can("reset"), "something to take back on a page just opened"
        assert can("defaults"), "DEFAULTS is dark on a bar that is not the shell's own"

        # two changes; the key takes the second back, Ctrl+Z the first
        cells, empty = first["workspaces"]["shown"], first["workspaces"]["showEmpty"]
        rig.click(*spot("barEdit-cells-less"))
        rig.wait_probe("Config.bar.workspaces.shown", cells - 1)
        rig.click(*spot("barEdit-showEmpty"))
        rig.wait_probe("Config.bar.workspaces.showEmpty", not empty)
        assert steps() == 2 and can("undo") and can("reset")
        rig.click(*spot("barEdit-undo"))
        rig.wait_probe("Config.bar.workspaces.showEmpty", empty)
        rig.wait_for(lambda: saved("workspaces.showEmpty") == empty, 5, what="the switch back in shell.json")
        assert rig.probe("Config.bar.workspaces.shown") == cells - 1, "UNDO took more than the last change"
        rig.key_until("ctrl+z", lambda: rig.probe("Config.bar.workspaces.shown") == cells, what="Ctrl+Z on the page")
        rig.wait_for(lambda: saved("workspaces.shown") == cells, 5, what="the cells back in shell.json")
        assert steps() == 0 and not can("undo") and not can("reset")

        # a drag along the track is one step
        was = rig.probe("Config.bar.width")
        x, y = spot("barEdit-track")
        reach = rig.probe("root.find(null, 'objectName', 'barEdit-track').width")
        rig.drag((x - reach // 2 + 2, y), (x + reach // 4, y))
        rig.wait_for(lambda: rig.probe("Config.bar.width") != was, 5, what="the bar's new width")
        assert steps() == 1, "a drag of the track made %s steps" % steps()
        rig.settle(0.8)

        # an entry off, a lamp on: RESET puts all three back in one go
        rig.click(*spot("barEdit-leaf-entries"))
        rig.click(*spot("barEdit-entry-clock"))
        rig.wait_for(lambda: "clock" not in rig.probe("Config.bar.entries"), 5, what="the clock off the bar")
        rig.click(*spot("barEdit-leaf-lamps"))
        rig.click(*spot("barEdit-lamp-bluetooth"))
        rig.wait_probe("Config.bar.status.bluetooth", True)
        rig.shot("bar-edit-steps")
        changed = rig.probe("[Config.bar.width, Config.bar.entries.join(), Config.bar.status.bluetooth]")
        rig.click(*spot("barEdit-reset"))
        rig.wait_for(lambda: rig.probe("[Config.bar.width, Config.bar.entries.join(), Config.bar.status.bluetooth]") == [was, ",".join(first["entries"]), False], 5, what="the bar as the page opened")
        rig.wait_for(lambda: (saved("width"), saved("entries"), saved("status.bluetooth")) == (was, first["entries"], False), 5, what="the reset in shell.json")
        assert not can("reset") and steps() == 4
        rig.settle(0.8)
        # and UNDO the reset, whole
        rig.click(*spot("barEdit-undo"))
        rig.wait_for(lambda: rig.probe("[Config.bar.width, Config.bar.entries.join(), Config.bar.status.bluetooth]") == changed, 5, what="the reset taken back")
        rig.settle(0.8)

        # DEFAULTS: the shell's own bar, the lamp the page opened without
        # lit again; UNDO takes it back
        with open(os.path.join(REPO, "assets", "shell.default.json")) as f:
            own = json.load(f)["bar"]
        rig.click(*spot("barEdit-defaults"))
        rig.wait_for(lambda: rig.probe("[Config.bar.width, Config.bar.entries.join(), Config.bar.status.bluetooth]") == [own["width"], ",".join(own["entries"]), True], 5, what="the shell's own bar")
        rig.wait_for(lambda: (saved("width"), saved("entries")) == (own["width"], own["entries"]), 5, what="the defaults in shell.json")
        assert not can("defaults") and can("reset") and can("undo")
        rig.settle(0.8)
        rig.click(*spot("barEdit-undo"))
        rig.wait_for(lambda: rig.probe("[Config.bar.width, Config.bar.entries.join(), Config.bar.status.bluetooth]") == changed, 5, what="the defaults taken back")
        rig.settle(0.8)

        # a move to another edge shuts the plate; opened again the page
        # has its steps still, and a step back to the first edge shuts it
        rig.click(*spot("barEdit-leaf-bar"))
        rig.click(*spot("barEdit-side-top"))
        rig.wait_probe("Config.bar.side", "top")
        rig.wait_probe(pop + ".current", "")
        rig.settle(1)
        had = steps()
        assert had == 4, had
        _bar_edit(rig)
        assert steps() == had, "the steps went with the plate: %s" % steps()
        rig.click(*spot("barEdit-undo"))
        rig.wait_probe("Config.bar.side", first["side"])
        rig.wait_probe(pop + ".current", "")
        rig.wait_for(lambda: saved("side") == first["side"], 5, what="the side back in shell.json")
        rig.settle(1)
        _bar_edit(rig)
        rig.click(*spot("barEdit-reset"))
        rig.wait_for(lambda: rig.probe("[Config.bar.width, Config.bar.entries.join(), Config.bar.status.bluetooth]") == [was, ",".join(first["entries"]), False], 5, what="the bar as the page first opened")

        # put away and opened afresh: a new sitting
        rig.ipc("bar", "close")
        rig.wait_probe(pop + ".current", "")
        # (the page goes with the plate once that is in: a menu asked for
        # before then would still be turned to it)
        rig.wait_probe("BarLayout.editing", "")
        _bar_edit(rig)
        assert steps() == 0 and not can("undo") and not can("reset")
    finally:
        rig.write_config({"bar": {"status": {"bluetooth": first["status"]["bluetooth"]}}})
        _bar_back(rig, first)


def check_bar_profiles(rig):
    """The bar's profiles (bar.profiles). On EDIT BAR's PROFILES leaf the
    bar as it stands is saved under a name typed there; changed since, the
    profile in force reads CHANGED; a click on a saved one puts it back on
    the bar in one step, which UNDO takes back; its keys rename it, remove
    it and tie it to the screens connected. A profile that names outputs
    is put on when the set of outputs changes to one that holds them all,
    the one naming the most first, and not while the set stays as it was
    (one picked by hand stands); one written by hand with a single key
    changes that key alone. `bar profile` picks one over IPC. With no
    outputs named nothing switches by itself."""
    pop = "root.panel('popouts', '')"
    first = rig.read_config()["bar"]
    rig.ipc("bar", "close")
    rig.wait_probe(pop + ".current", "")
    spot = lambda name: _seen(rig, name)
    saved = lambda key: _bar_saved(rig, key)
    page = "root.find(null, 'objectName', 'barEdit-page')"
    entries = lambda: rig.probe("Config.bar.entries")
    try:
        _bar_edit(rig)
        assert rig.probe(page + ".profile") == "" and rig.probe("BarLayout.profileNames") == []
        rig.click(*spot("barEdit-leaf-profiles"))
        rig.wait_probe(page + ".leaf", "profiles")

        # the bar as it stands, saved under a name typed
        rig.click(*spot("barEdit-profile-name"))
        rig.type("docked", enter=True)
        rig.wait_for(lambda: saved("profile") == "docked", 5, what="the profile in force in shell.json")
        kept = saved("profiles")["docked"]
        assert sorted(kept) == ["entries", "height", "persistent", "screens", "side", "status", "width"], sorted(kept)
        assert (kept["side"], kept["width"], kept["entries"], kept["status"]) == (first["side"], first["width"], first["entries"], first["status"]), kept
        spot("barEdit-profile-docked")
        assert rig.probe(page + ".strayed") is False

        # the bar changed: the profile says so; saved as another
        rig.click(*spot("barEdit-leaf-entries"))
        rig.click(*spot("barEdit-entry-clock"))
        rig.wait_for(lambda: "clock" not in entries(), 5, what="the clock off the bar")
        rig.wait_probe(page + ".strayed", True)
        rig.click(*spot("barEdit-leaf-profiles"))
        rig.click(*spot("barEdit-profile-name"))
        rig.type("travel")
        rig.click(*spot("barEdit-profile-go"))
        rig.wait_for(lambda: saved("profile") == "travel", 5, what="the second profile in shell.json")
        assert "clock" not in saved("profiles")["travel"]["entries"] and "clock" in saved("profiles")["docked"]["entries"]
        rig.settle(0.4)
        rig.shot("bar-edit-profiles")
        # at a large text size the leaf still fits its plate
        rig.write_config({"appearance": {"fontScale": 1.35}})
        rig.wait_probe("Config.appearance.fontScale", 1.35)
        rig.settle(0.6)
        rig.shot("bar-edit-large-profiles")
        fits = rig.probe("(p => [p.implicitWidth, p.width])(%s)" % page)
        assert fits[0] <= fits[1] + 1, "the profiles leaf wants %s px of its %s" % (fits[0], fits[1])
        rig.write_config({"appearance": {"fontScale": 1}})
        rig.wait_probe("Config.appearance.fontScale", 1)
        rig.settle(0.8)

        # a click puts one on the bar, in one step that UNDO takes back
        had = rig.probe("BarLayout.steps.length")
        rig.click(*spot("barEdit-profile-docked"))
        rig.wait_for(lambda: "clock" in entries() and rig.probe("Config.bar.profile") == "docked", 5, what="docked on the bar")
        rig.wait_for(lambda: saved("entries") == first["entries"] and saved("profile") == "docked", 5, what="docked in shell.json")
        assert rig.probe("BarLayout.steps.length") == had + 1
        rig.click(*spot("barEdit-undo"))
        rig.wait_for(lambda: "clock" not in entries() and rig.probe("Config.bar.profile") == "travel", 5, what="the profile taken back")

        # tied to the screens connected: put on as the set comes to hold
        # them, not while it stays as it is
        here = rig.probe("BarLayout.outputs")
        assert len(here) == 1 and here[0]["name"], here
        rig.click(*spot("barEdit-profile-outputs-docked"))
        rig.wait_for(lambda: saved("profiles")["docked"].get("outputs") == [here[0]["id"]], 5, what="the outputs in shell.json")
        assert rig.probe("BarLayout.profileFor(BarLayout.outputs)") == "docked"
        assert rig.probe("BarLayout.judge(BarLayout.outputs)") == "", "a profile put on with no screen come or gone"
        assert rig.probe("Config.bar.profile") == "travel"
        other = "[{ name: 'DP-9', id: 'Some Maker 27Q 1234' }]"
        assert rig.probe("BarLayout.judge(%s)" % other) == "", "a profile for outputs that are not there"
        assert rig.probe("BarLayout.judge(BarLayout.outputs)") == "docked"
        rig.wait_for(lambda: "clock" in entries() and saved("profile") == "docked", 5, what="docked put on for its screens")
        # (the same set again: the one in force, nothing done)
        assert rig.probe("BarLayout.judge(%s)" % other) == ""
        rig.ipc("bar", "close")
        rig.wait_probe(pop + ".current", "")

        # one written by hand: a single key and two outputs, named by
        # connector and by what the monitor is, in any case. It names more
        # than docked, so it is the one for both screens; only its key goes
        both = "BarLayout.outputs.concat(%s)" % other
        rig.probe("BarLayout.putAll({ profiles: Object.assign({}, BarLayout.profiles, { wide: { outputs: ['%s', 'some maker 27q 1234'], width: 88 } }) }, '', false)" % here[0]["name"])
        rig.wait_for(lambda: "wide" in saved("profiles"), 5, what="the hand-written profile")
        assert rig.probe("BarLayout.judge(%s)" % both) == "wide"
        rig.wait_probe("Config.bar.width", 88)
        assert "clock" in entries() and rig.probe("Config.bar.side") == first["side"]
        assert rig.probe("BarLayout.judge(BarLayout.outputs)") == "docked"
        rig.wait_for(lambda: saved("width") == first["width"], 5, what="docked's width back")

        # over IPC
        assert rig.ipc("bar", "profile", "travel").strip() == "ok"
        rig.wait_for(lambda: "clock" not in entries() and saved("profile") == "travel", 5, what="travel by IPC")
        assert rig.ipc("bar", "profile", "nowhere").startswith("no profile nowhere")
        listed = rig.ipc("bar", "profiles").splitlines()
        assert [l[:2] + l[2:].split("\t")[0] for l in listed] == ["  docked", "* travel", "  wide"], listed

        # renamed (a name taken is refused) and removed, from the page
        _bar_edit(rig)
        rig.click(*spot("barEdit-leaf-profiles"))
        rig.click(*spot("barEdit-profile-rename-travel"))
        rig.wait_probe(page + ".renaming", "travel")
        assert rig.probe(page + ".nameGiven('docked')") is False and "already" in rig.probe(page + ".said")
        assert rig.probe(page + ".nameGiven('train')") is True
        rig.wait_for(lambda: sorted(saved("profiles")) == ["docked", "train", "wide"] and saved("profile") == "train", 5, what="the new name in shell.json")
        rig.click(*spot("barEdit-profile-remove-train"))
        rig.wait_for(lambda: sorted(saved("profiles")) == ["docked", "wide"] and saved("profile") == "", 5, what="the profile out of shell.json")
        rig.click(*spot("barEdit-profile-outputs-docked"))
        rig.wait_for(lambda: "outputs" not in saved("profiles")["docked"], 5, what="docked's outputs dropped")
        rig.click(*spot("barEdit-profile-remove-wide"))
        rig.wait_for(lambda: sorted(saved("profiles")) == ["docked"], 5, what="wide out of shell.json")
        # no outputs named anywhere: nothing switches by itself
        assert rig.probe("BarLayout.judge(%s)" % both) == ""
        assert rig.probe("BarLayout.judge(BarLayout.outputs)") == ""
    finally:
        rig.write_config({"appearance": {"fontScale": 1}})
        rig.ipc("bar", "close")
        rig.probe("BarLayout.putAll({ profiles: {}, profile: '' }, '', false)")
        rig.wait_probe("BarLayout.profileNames.length", 0)
        rig.probe("BarLayout.judge(BarLayout.outputs)")
        _bar_back(rig, first)


def check_bar_entries_dragged(rig):
    """While EDIT BAR is up every entry on the bar wears an outline and
    is dragged along the bar: the clock taken above the status lamps is
    written before them, a line marking the place on the way; a press
    without a drag changes nothing and opens no panel; with the page put
    away the outlines are gone and the entries take their clicks again.
    Along the top the same, sideways."""
    pop = "root.panel('popouts', '')"
    bar = "root.find(null, 'objectName', 'barMenuArea').parent"
    first = rig.read_config()["bar"]
    rig.ipc("bar", "close")
    rig.wait_probe(pop + ".current", "")
    spot = lambda name: _seen(rig, name)
    try:
        assert rig.spot("objectName", "barHold-clock") is None, "outlines with no page up"
        for side in ("left", "top"):
            rig.write_config({"bar": {"side": side, "entries": first["entries"]}})
            rig.wait_probe("Config.bar.side + Config.bar.entries.join()", side + ",".join(first["entries"]))
            rig.settle(1)
            _bar_edit(rig)
            was = rig.probe(bar + ".shown")
            clock, status = spot("barHold-clock"), spot("barHold-status")
            # a press and no more: nothing moves, and no panel in the page's place
            rig.click(*clock)
            rig.settle(0.4)
            assert rig.probe(pop + ".current") == "barmenu", "a click on an entry took the page away"
            assert rig.probe(bar + ".shown") == was
            # the clock to just before the status lamps
            length = rig.probe("(r => [r.width, r.height])(root.find(null, 'objectName', 'barHold-status'))")
            to = (status[0] - length[0] // 2 + 2, status[1]) if side == "top" else (status[0], status[1] - length[1] // 2 + 2)
            rig.drag(clock, to)
            want = [e for e in was if e != "clock"]
            want.insert(want.index("status"), "clock")
            rig.wait_for(lambda: rig.probe(bar + ".shown") == want, 5, what="the clock before the lamps, bar %s" % side)
            # (as written: up a side the core is drawn under the workspaces
            # it is written before, and stays written so)
            kept = [e for e in first["entries"] if e != "clock"]
            kept.insert(kept.index("status"), "clock")
            rig.wait_for(lambda: _bar_saved(rig, "entries") == kept, 5, what="the order in shell.json, bar %s" % side)
            rig.settle(0.5)
            rig.shot("bar-drag-" + side)
            rig.ipc("bar", "close")
            rig.wait_probe(pop + ".current", "")
            rig.wait_probe("BarLayout.editing", "")
            assert rig.spot("objectName", "barHold-clock") is None, "outlines left on the bar"
    finally:
        _bar_back(rig, first)


def check_summon_plan(rig):
    """Hypr.summonPlan and bringRequest answer as their comments say."""
    plan = "Hypr.summonPlan(%s, %s, %s, %s)"
    one, three, special = "{ name: '1' }", "{ name: '3' }", "{ name: 'special:scratch' }"
    table = [
        # open, toggle, at, here: the plan
        ("false", "false", "null", one, "open"),
        ("false", "true", three, one, "open"),
        ("true", "false", three, one, "bring"),
        ("true", "true", three, one, "bring"),
        ("true", "true", one, special, "bring"),
        ("true", "false", one, one, "focus"),
        ("true", "true", one, one, "close"),
        # where Hyprland can't say, a toggle closes and a plain ask focuses
        ("true", "true", "null", one, "close"),
        ("true", "false", "null", one, "focus"),
        ("true", "true", three, "null", "close"),
    ]
    for is_open, toggle, at, here, want in table:
        got = rig.probe(plan % (is_open, toggle, at, here))
        assert got == want, (is_open, toggle, at, here, got, want)
    # Lua: one function, a silent move, then the keyboard and the top of
    # the z order (Hyprland 0.57's focus does not raise); a recentre
    # before them when the monitor changes
    w = 'window = "address:0xabc"'
    move = 'hl.dispatch(hl.dsp.window.move({ %s, workspace = "%%s", follow = false })); ' % w
    lift = 'hl.dispatch(hl.dsp.window.float({ %s, action = "enable" })); ' % w
    center = "hl.dispatch(hl.dsp.window.center({ %s })); " % w
    front = 'hl.dispatch(hl.dsp.focus({ %s })); hl.dispatch(hl.dsp.window.alter_zorder({ mode = "top", %s }))' % (w, w)
    lua = rig.probe("Hypr.bringRequest('abc', { name: '3', id: 3 }, false, true, false)")
    assert lua == "function() " + move % "3" + front + " end", lua
    lua = rig.probe("Hypr.bringRequest('0xabc', { name: 'special:x', id: -5 }, true, true, false)")
    assert lua == "function() " + move % "special:x" + center + front + " end", lua
    # lifted (the shift log over the darkroom): floated first, then recentred
    lua = rig.probe("Hypr.bringRequest('0xabc', { name: '3', id: 3 }, true, true, true)")
    assert lua == "function() " + move % "3" + lift + center + front + " end", lua
    # here already: the keyboard and the top, floated first if lifted
    lua = rig.probe("Hypr.frontRequest('abc', false, true)")
    assert lua == "function() " + front + " end", lua
    lua = rig.probe("Hypr.frontRequest('0xabc', true, true)")
    assert lua == "function() " + lift + front + " end", lua
    # classic: the same steps as one batch line, the recentre last
    a = "address:0xabc"
    old_front = "dispatch focuswindow %s; dispatch alterzorder top,%s" % (a, a)
    old = rig.probe("Hypr.bringRequest('0xabc', { name: '3', id: 3 }, true, false, false)")
    assert old == "dispatch movetoworkspacesilent 3,%s; %s; dispatch centerwindow" % (a, old_front), old
    old = rig.probe("Hypr.bringRequest('0xabc', { name: '3', id: 3 }, false, false, true)")
    assert old == "dispatch movetoworkspacesilent 3,%s; dispatch setfloating %s; %s" % (a, a, old_front), old
    # a named workspace (no positive id) goes by its name
    old = rig.probe("Hypr.bringRequest('0xabc', { name: 'mail', id: -1337 }, false, false, false)")
    assert old == "dispatch movetoworkspacesilent name:mail,%s; %s" % (a, old_front), old
    old = rig.probe("Hypr.frontRequest('abc', true, false)")
    assert old == "dispatch setfloating %s; %s" % (a, old_front), old


def check_settings_held_for_lua_are_sent_at_start(rig):
    """What services/Hypr.qml sends over `hyprctl eval` only to a Hyprland
    that reads Lua (the blur rule, the plugin's focus and palm
    options, hyprshapes', the SCRAM's) goes out as the shell starts, with no setting
    changed and no config read again. Hyprland.usingLua is not yet true as
    Hypr.qml is made, so these waited for a first reload and a login kept
    Hyprland's own."""
    marks = ("criticalityBlur", "crit_focus", "crit_palm", "plugin = { hyprshapes", "crit_scram")

    def missing(since):
        said = json.loads(rig.ctl("evals"))[since:]
        return [m for m in marks if not any(m in x for x in said)]

    since = len(json.loads(rig.ctl("evals")))
    rig.restart_shell()
    rig.wait_for(lambda: not missing(since), 15, what="the evals held for Lua, sent as the shell starts")


def check_shell_windows_tile(rig):
    """windows.tile: the shell's windows take a tile by default, and float
    with it off. Hyprland is told by rules made over `hyprctl eval` (the
    fake does not run them: the text is held here, and that it was sent),
    as the shell starts and again as the setting changes, and the windows
    open as it changes are tiled or floated to match, but the ones that
    always float (the darkroom, the file picker, the settings)."""
    def said(since=0):
        """The layout evals among those the fake was sent after `since`."""
        return [x for x in json.loads(rig.ctl("evals"))[since:] if "criticalityTiles" in x]

    def sent_evals():
        return len(json.loads(rig.ctl("evals")))

    lua = rig.probe("Hypr.layoutLua")
    shell = 'class = "^(org\\\\.quickshell)$"'
    assert rig.probe("Config.windows.tile") is True
    tiles = '_G.criticalityTiles = _G.criticalityTiles or hl.window_rule({ match = { %s }, tile = true }); ' % shell
    darkroom = ('_G.criticalityDarkroomFloats = _G.criticalityDarkroomFloats or hl.window_rule({ match = { %s, title = "^(Exposure)$" }, '
                'float = true, center = true }); '
                '_G.criticalityPickerFloats = _G.criticalityPickerFloats or hl.window_rule({ match = { %s, title = "^(File picker( [0-9]+)?)$" }, '
                'float = true, center = true }); '
                '_G.criticalitySettingsFloats = _G.criticalitySettingsFloats or hl.window_rule({ match = { %s, title = "^(Shell settings)$" }, '
                'float = true, center = true }); '
                # (the stand-ins of a restart have the last word)
                'if _G.criticalityStandIns then _G.criticalityStandIns.expect() end' % (shell, shell, shell))
    on = tiles + "_G.criticalityTiles:set_enabled(%s); if _G.criticalityFloats then _G.criticalityFloats:set_enabled(%s) end; " + darkroom
    assert lua == on % ("true", "false"), lua
    # Hyprland has been told since the shell started: nothing before this
    # changed the setting or read the config again (Hyprland.usingLua is
    # not yet true as Hypr.qml is made, so an eval that waits for it is
    # never sent then)
    rig.wait_for(lambda: lua in said(), 10, what="the layout rule, sent as the shell started")
    # with hyprland.conf, the same as one dispatch
    assert rig.probe("Hypr.relayRequest('abc', true, false)") == "settiled address:0xabc"
    assert rig.probe("Hypr.relayRequest('0xabc', false, false)") == "setfloating address:0xabc"
    _go(rig, 1)
    title = "Spent fuel pool"
    rig.ipc("storage", "open", "")
    rig.wait_probe("Storage.open", True)
    rig.ipc("settings", "open")
    rig.wait_probe("ShellState.settingsOpen", True)
    address = settings = None
    try:
        address = _client(rig, title, 1)
        # (listed floating and never told: every "nothing sent" and "one
        # dispatch" below is said of it too)
        settings = _settings_client(rig, 1)
        rig.ctl("float", settings, "on")
        floating = "Hypr.shellToplevel('%s')?.lastIpcObject?.floating ?? null" % title
        a = 'window = "address:%s"' % address
        # (the fake lists a new window floating: Hyprland would have tiled it)
        rig.ctl("float", address, "on")
        rig.probe("Hyprland.refreshToplevels()")
        rig.wait_probe(floating, True)
        # off: floated already, so nothing is sent for it
        n = len(rig.dispatches())
        e = sent_evals()
        rig.probe("Config.windows.tile = false")
        assert rig.probe("Hypr.layoutLua") == on % ("false", "true")
        rig.wait_for(lambda: said(e) == [on % ("false", "true")], 10, what="the rule switched over")
        _none_sent(rig, n)
        # on again: the window open now is tiled
        n = len(rig.dispatches())
        e = sent_evals()
        rig.probe("Config.windows.tile = true")
        rig.wait_for(lambda: said(e) == [on % ("true", "false")], 10, what="the rule switched back")
        want = ['hl.dsp.window.float({ %s, action = "disable" })' % a] if rig.lua else ["settiled address:%s" % address]
        assert _sent(rig, n) == want, rig.dispatches(n)
        rig.probe("Hyprland.refreshToplevels()")
        rig.wait_probe(floating, False)
        # and off again: floated
        n = len(rig.dispatches())
        rig.probe("Config.windows.tile = false")
        want = ['hl.dsp.window.float({ %s, action = "enable" })' % a] if rig.lua else ["setfloating address:%s" % address]
        assert _sent(rig, n) == want, rig.dispatches(n)
        rig.probe("Hyprland.refreshToplevels()")
        rig.wait_probe(floating, True)
    finally:
        rig.probe("Config.windows.tile = true")
        rig.ipc("storage", "close")
        rig.ipc("settings", "close")
        rig.wait_probe("ShellState.settingsOpen", False)
        rig.wait_probe("Storage.open", False)
        if address:
            # (the checks after this open the same window: not this one's)
            _retire(rig, address, title)
            _park(rig, address, 5)
        if settings:
            _park(rig, settings, 5)
        rig.probe("Windows.forget('')")
        _go(rig, 1)


def _settings_client(rig, ws):
    """The settings window as the fake Hyprland lists it."""
    assert rig.probe("ShellState.settingsTitle") == SETTINGS
    return _client(rig, SETTINGS, ws)


def _client(rig, title, ws):
    """A window of the shell's as the fake Hyprland lists it, on workspace
    `ws`: its address. The fake has no way to take a window away, so one
    left by an earlier run is used again."""
    pid = rig.probe("Quickshell.processId")
    rig.wait_for(lambda: [w for w in rig.windows() if w["title"] == title], 15, what='the window "%s"' % title)
    mine = [c for c in json.loads(rig.hyprctl("clients", "-j")) if c["title"] == title and c["pid"] == pid]
    address = mine[0]["address"] if mine else rig.ctl("client", ws, "org.quickshell", title, pid)
    _park(rig, address, ws)
    known = "Hypr.shellToplevel(%s)" % json.dumps(title)
    rig.wait_probe(known + "?.workspace?.name ?? null", str(ws))
    assert rig.probe(known + ".address") == address[2:]
    return address


def _park(rig, address, ws):
    """Put a window of the fake Hyprland on a workspace, behind the shell's back."""
    if rig.lua:
        rig.hyprctl("dispatch", 'hl.dsp.window.move({ window = "address:%s", workspace = "%s" })' % (address, ws))
    else:
        rig.hyprctl("dispatch", "movetoworkspacesilent %s,address:%s" % (ws, address))
    assert rig.ctl("where", address) == str(ws)


def _follow_me(rig):
    here = "Hypr.shellToplevel(ShellState.settingsTitle)?.workspace?.name ?? null"
    address = None
    _go(rig, 3)
    rig.ipc("settings", "close")
    rig.wait_probe("ShellState.settingsOpen", False)
    try:
        # not open: asking opens it, and nothing is dispatched
        n = len(rig.dispatches())
        rig.ipc("settings", "toggle")
        rig.wait_probe("ShellState.settingsOpen", True)
        address = _settings_client(rig, 3)
        n = len(rig.dispatches())
        # open on the workspace in front: `open` puts it in front, with the keyboard
        rig.ipc("settings", "open")
        want = _front(rig, address)
        assert _sent(rig, n, len(want)) == want, rig.dispatches(n)
        assert rig.probe("ShellState.settingsOpen") is True
        # open on another workspace: its key (toggle) brings it here, and
        # does not close it
        _go(rig, 1)
        n = len(rig.dispatches())
        rig.ipc("settings", "toggle")
        want = _bring(rig, address, 1)
        assert _sent(rig, n, len(want)) == want, rig.dispatches(n)
        assert rig.ctl("where", address) == "1"
        rig.wait_probe(here, "1")
        rig.wait_probe("Hypr.activeToplevel?.address ?? null", address[2:])
        assert rig.probe("ShellState.settingsOpen") is True
        assert rig.probe(ACTIVE) == 1
        # with a special workspace open, that is where it comes
        rig.ctl("special", "scratch")
        rig.wait_probe(SPECIAL, "special:scratch")
        n = len(rig.dispatches())
        rig.ipc("settings", "open")
        sent = _sent(rig, n, 1 if rig.lua else 3)
        assert 'workspace = "special:scratch", follow = false' in sent[0] if rig.lua else sent[0] == "movetoworkspacesilent special:scratch,address:%s" % address, sent
        assert rig.ctl("where", address) == "special:scratch"
        rig.wait_probe(here, "special:scratch")
        # here already: a second press of its key closes it, with no dispatch
        n = len(rig.dispatches())
        rig.ipc("settings", "toggle")
        rig.wait_probe("ShellState.settingsOpen", False)
        rig.wait_for(lambda: not [w for w in rig.windows() if w["title"] == SETTINGS], 10, what="the settings window to go")
        _none_sent(rig, n)
    finally:
        rig.ipc("settings", "close")
        rig.wait_probe("ShellState.settingsOpen", False)
        if address:
            # out of the way, on a workspace that has a window already
            _park(rig, address, 5)
        # (shut with a stand-in listed, the fake Hyprland's size for the
        # stand-in was kept as one you gave)
        rig.probe("Windows.forget('')")
        _go(rig, 1)


def check_follow_me(rig):
    """The settings window is brought from another workspace, focused here, then closed."""
    _follow_me(rig)


def _opens_there(rig):
    state = "ShellState.settingsOpen"
    under_pointer = "Object.values(Hypr.framesUnder).some(on => on)"
    bar = (6, 400)
    away = (rig.size[0] // 2, rig.size[1] // 2)

    def opened(under, want, what, press=None):
        """The settings opened, its window listed by Hyprland on workspace
        `under`: it ends up on `want`. `press`: the special workspace goes
        first, as by a config's click beside its windows, and the window is
        asked for that many ms later (by the shell's clock: this one's calls
        may take longer than a click)."""
        _go(rig, 1)
        rig.ctl("special", "scratch")
        rig.wait_probe(SPECIAL, "special:scratch")
        if press is None:
            rig.ipc("settings", "open")
        else:
            rig.ctl("special", "off")
            rig.wait_probe(SPECIAL, None)
            rig.probe("(p => { if (p) p.at = Date.now() - %d; Windows.summon('settings', false); return 0; })(Hypr.pressedAway)" % press)
        rig.wait_probe(state, True)
        address = rig.ctl("client", under, "org.quickshell", SETTINGS, rig.probe("Quickshell.processId"))
        try:
            if want == "special:scratch":
                rig.wait_for(lambda: rig.ctl("where", address) == want, 5, what="%s: on %s" % (what, want))
                rig.wait_probe(SPECIAL, want)
                rig.wait_probe("Hypr.activeToplevel?.address ?? null", address[2:])
            else:
                rig.settle(0.6)
                assert rig.ctl("where", address) == want, "%s: on %s, not %s" % (what, rig.ctl("where", address), want)
        finally:
            rig.ipc("settings", "close")
            rig.wait_probe(state, False)
            rig.ctl("shut", address)
            rig.ctl("special", "off")
            rig.wait_probe(SPECIAL, None)

    try:
        rig.move(*away)
        rig.settle(0.3)
        # (a stand-in left by another check would be taken for the new one)
        for c in json.loads(rig.hyprctl("clients", "-j")):
            if c["title"] == SETTINGS:
                rig.ctl("shut", c["address"])
        opened(1, "special:scratch", "come up under the special workspace in view")
        opened(5, "5", "a rule of the user's sent it elsewhere")
        assert not rig.probe(under_pointer)
        opened(1, "1", "the special workspace put away before", press=100)
        rig.move(*bar)
        rig.wait_probe(under_pointer, True)
        opened(1, "special:scratch", "the special workspace put away by the press on the panel", press=100)
        opened(1, "1", "the special workspace put away from the panel a while ago", press=900)
    finally:
        rig.move(*away)
        rig.ipc("settings", "close")
        rig.probe("Windows.forget('')")
        _go(rig, 1)


def check_opens_on_the_special_workspace(rig):
    """A window of the shell's opened with a special workspace in front goes
    on it, where it came up on the one under it, and so does one opened
    from a panel the press on which put the special one away; one sent
    elsewhere by a rule, or asked for a while after the special one went,
    stays."""
    _opens_there(rig)


def _stand_in(rig, title, ws):
    """One of the shell's windows as the fake Hyprland would list it, on
    workspace `ws` (sway's windows are not the fake's): its address."""
    pid = rig.probe("Quickshell.processId")
    address = rig.ctl("client", ws, "org.quickshell", title, pid)
    rig.wait_probe("Hypr.shellToplevel(%s)?.workspace?.name ?? null" % json.dumps(title), str(ws))
    return address


def _retire(rig, address, title):
    """The fake cannot take a window away: a stand-in is given another
    title, so the shell no longer takes it for its own."""
    rig.ctl("focus", address)
    rig.ctl("title", "was " + title)
    rig.wait_for(lambda: not [c for c in json.loads(rig.hyprctl("clients", "-j")) if c["address"] == address and c["title"] == title], what="the stand-in renamed")
    rig.settle(0.3)


def _bring(rig, address, ws):
    if rig.lua:
        return [('function() hl.dispatch(hl.dsp.window.move({ window = "address:%s", workspace = "%s", follow = false })); %s end')
                % (address, ws, "; ".join(_front_steps(rig, address)))]
    return ["movetoworkspacesilent %s,address:%s" % (ws, address)] + _front_steps(rig, address)


def _follows(rig, title, state, open_, toggle, close, grabs=False):
    """A window of an app follows you: `open_` and `toggle` are IPC calls
    that ask for it and toggle it. One that `grabs` takes the keyboard
    once Hyprland lists it (it may be opened from a plate that holds it)."""
    address = None
    _go(rig, 3)
    rig.ipc(*close)
    rig.wait_probe(state, False)
    try:
        # not open: asking opens it, and nothing is dispatched
        n = len(rig.dispatches())
        rig.ipc(*open_)
        rig.wait_probe(state, True)
        rig.wait_for(lambda: [w for w in rig.windows() if w["title"] == title], 15, what="the window")
        _none_sent(rig, n)
        address = _stand_in(rig, title, 3)
        if grabs:
            assert _sent(rig, n) == [_focus_window(rig, address)], rig.dispatches(n)
        # open on the workspace in front: asked for, it comes to the front
        # with the keyboard
        n = len(rig.dispatches())
        rig.ipc(*open_)
        want = _front(rig, address)
        assert _sent(rig, n, len(want)) == want, rig.dispatches(n)
        assert rig.probe(state) is True
        # open on another workspace: asked for, it comes here
        _go(rig, 1)
        n = len(rig.dispatches())
        rig.ipc(*open_)
        want = _bring(rig, address, 1)
        assert _sent(rig, n, len(want)) == want, rig.dispatches(n)
        assert rig.ctl("where", address) == "1"
        assert rig.probe(state) is True
        # and so does its toggle, which does not close it from elsewhere
        _park(rig, address, 3)
        rig.wait_probe("Hypr.shellToplevel(%s)?.workspace?.name ?? null" % json.dumps(title), "3")
        n = len(rig.dispatches())
        rig.ipc(*toggle)
        assert _sent(rig, n, len(want)) == want, rig.dispatches(n)
        assert rig.ctl("where", address) == "1"
        rig.wait_probe("Hypr.shellToplevel(%s)?.workspace?.name ?? null" % json.dumps(title), "1")
        assert rig.probe(state) is True
        assert rig.probe(ACTIVE) == 1
        # here already: the toggle closes it, with no dispatch
        n = len(rig.dispatches())
        rig.ipc(*toggle)
        rig.wait_probe(state, False)
        rig.wait_for(lambda: not [w for w in rig.windows() if w["title"] == title], 10, what="the window to go")
        _none_sent(rig, n)
    finally:
        rig.ipc(*close)
        rig.wait_probe(state, False)
        if address:
            _retire(rig, address, title)
        # (shut with a stand-in listed, the fake Hyprland's size for the
        # stand-in was kept as one you gave)
        rig.probe("Windows.forget('')")
        _go(rig, 1)


def check_any_window_follows(rig):
    """Every window of an app follows you as the settings window does:
    asked for from another workspace it is brought there, here it gets
    the keyboard, and its toggle closes it only once it is here. By an
    app's plain IPC target, by the tool rack's `run`, and by the targets
    the services have of their own. The calendar's also takes the
    keyboard as Hyprland first lists it (`grabs`)."""
    mark = rig.mark()
    _follows(rig, "Spent fuel pool", "Storage.open", ("storage", "open", ""), ("storage", "toggle"), ("storage", "close"))
    _follows(rig, "Processes", "Processes.windowOpen", ("processes", "open"), ("processes", "toggle"), ("processes", "close"))
    _follows(rig, "Shift Log", "ShiftLog.windowOpen", ("shiftlog", "open"), ("shiftlog", "toggle"), ("shiftlog", "close"))
    _follows(rig, "Plant room", "ShellState.plantRoomOpen", ("plant-room", "open"), ("plant-room", "toggle"), ("plant-room", "close"))
    _follows(rig, "Alarm history", "ShellState.alarmHistoryOpen", ("tools", "run", "alarms"), ("alarm-history", "toggle"), ("alarm-history", "close"))
    _follows(rig, "Shift calendar", "Agenda.windowOpen", ("calendar", "open"), ("calendar", "toggle"), ("calendar", "close"), grabs=True)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_window_size_is_hyprlands_word(rig):
    """Where Hyprland lists the window, the size kept for it is the one
    Hyprland last said it floats at: not the screen's while it is
    fullscreen there, and not the window's own latest, which may be that
    of a tile it was put among a moment before it was shut."""
    title, keeper = "Spent fuel pool", "Windows.keeper('storage')"
    floats = "[%s.place?.fw ?? 0, %s.place?.fh ?? 0]" % (keeper, keeper)
    listed = "[%s.toplevel?.lastIpcObject?.size?.[0] ?? 0, %s.toplevel?.lastIpcObject?.fullscreen ?? -1]" % (keeper, keeper)
    address = None
    _go(rig, 1)
    rig.ipc("storage", "close")
    rig.wait_probe("Storage.open", False)
    rig.probe("Windows.forget('')")
    mark = rig.mark()
    try:
        rig.ipc("storage", "open", "")
        rig.wait_probe("Storage.open", True)
        rig.wait_for(lambda: [w for w in rig.windows() if w["title"] == title], 15, what="the window")
        rig.settle(1.0)
        address = _stand_in(rig, title, 1)
        rig.wait_probe(floats, [1200, 800], 10)
        # fullscreen on Hyprland: it has the monitor's size, floating still
        rig.ctl("fullscreen", 1, address)
        rig.ctl("place", address, 0, 0, 2000, 1250)
        rig.probe("Hyprland.refreshToplevels()")
        rig.wait_probe(listed, [2000, 2], 10)
        rig.settle(0.4)
        assert rig.probe(floats) == [1200, 800], rig.probe(keeper + ".place")
        rig.ctl("fullscreen", 0)
        rig.ctl("place", address, 60, 20, 1200, 800)
        rig.probe("Hyprland.refreshToplevels()")
        rig.wait_probe(listed, [1200, 0], 10)
        # the window says a new size (a tile's) and is shut before
        # Hyprland has been asked how it stands
        got = rig.probe("(function(k) { k.sized(701, 503); ShellApps.find('storage').close(); return [k.openW, k.openH]; })(%s)" % keeper)
        assert got == [1200, 800], got
    finally:
        rig.ctl("fullscreen", 0)
        rig.ipc("storage", "close")
        rig.wait_probe("Storage.open", False)
        if address:
            _retire(rig, address, title)
        rig.probe("Windows.forget('')")
        _go(rig, 1)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_grapher_takes_the_keyboard(rig):
    """The grapher's window takes the keyboard as Hyprland first lists it
    (its entry says `grabs`), once, and only the shell's own window of
    that title; one that has the keyboard already is left alone."""
    title = "Graphing calculator"
    mine = "Windows.keeper('grapher').toplevel?.address ?? null"
    shown = lambda: [w for w in rig.windows() if w["title"] == title]
    stand_ins = []
    _go(rig, 1)
    rig.ipc("grapher", "close")
    rig.wait_probe("ShellState.grapherOpen", False)
    mark = rig.mark()
    try:
        # another program's window of that title: not the shell's, not touched
        other = rig.ctl("client", 1, "plots", title, 4999)
        stand_ins.append(other)
        rig.wait_for(lambda: [c for c in json.loads(rig.hyprctl("clients", "-j")) if c["address"] == other], what="the other window")
        rig.settle(0.5)
        n = len(rig.dispatches())
        rig.ipc("grapher", "open")
        rig.wait_for(shown, 15, what="the grapher")
        _none_sent(rig, n)
        assert rig.probe(mine) is None
        # the shell's own comes up while another window has the keyboard
        address = rig.ctl("client", 1, "org.quickshell", title, rig.probe("Quickshell.processId"))
        stand_ins.append(address)
        assert _sent(rig, n) == [_focus_window(rig, address)], rig.dispatches(n)
        rig.wait_probe(mine, address[2:])
        # once: asked of Hyprland again, nothing more is sent
        n = len(rig.dispatches())
        rig.probe("Hyprland.refreshToplevels()")
        _none_sent(rig, n)
        rig.ipc("grapher", "close")
        rig.wait_probe("ShellState.grapherOpen", False)
        for a in stand_ins:
            _retire(rig, a, title)
        del stand_ins[:]
        _go(rig, 1)
        # one that has the keyboard as its title comes (late) is left alone
        rig.ipc("grapher", "open")
        rig.wait_for(shown, 15, what="the grapher")
        address = rig.ctl("client", 1, "org.quickshell", "untitled", rig.probe("Quickshell.processId"))
        stand_ins.append(address)
        rig.ctl("focus", address)
        rig.wait_probe("Hypr.activeToplevel?.address ?? null", address[2:])
        n = len(rig.dispatches())
        rig.ctl("title", title)
        rig.wait_probe(mine, address[2:])
        _none_sent(rig, n)
    finally:
        rig.ipc("grapher", "close")
        rig.wait_probe("ShellState.grapherOpen", False)
        for a in stand_ins:
            rig.ctl("focus", a)
            rig.ctl("title", "was a grapher")
        _go(rig, 1)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_focus_window(rig):
    """Hypr.focusWindow goes to a window wherever it is, with or without 0x."""
    _go(rig, 1)
    try:
        n = len(rig.dispatches())
        rig.probe("Hypr.focusWindow('5a5a00000004')")
        assert _sent(rig, n) == [_focus_window(rig, "0x5a5a00000004")], rig.dispatches(n)
        # its workspace comes to the front, and it is the active window
        rig.wait_probe(ACTIVE, 3)
        rig.wait_probe("Hypr.activeToplevel?.address ?? null", "5a5a00000004")
        n = len(rig.dispatches())
        rig.probe("Hypr.focusWindow('0x5a5a00000001')")
        assert _sent(rig, n) == [_focus_window(rig, "0x5a5a00000001")], rig.dispatches(n)
        rig.wait_probe(ACTIVE, 1)
    finally:
        _go(rig, 1)


@on_rig(lua=False)
def check_classic_syntax(old):
    """On a Hyprland without the Lua config, the same clicks send classic dispatches."""
    assert old.lua is False and old.probe("Hyprland.usingLua") is False
    mark = old.mark()
    _cells_clicked(old)
    _cells_scrolled(old)
    _follow_me(old)
    _opens_there(old)
    check_focus_window(old)
    check_submap(old)
    # nothing in the Lua form got out
    assert not [d for d in old.dispatches() if "hl." in d], old.dispatches()
    assert not old.log_errors(since=mark), old.log_errors(since=mark)


# ---- the launcher ----------------------------------------------------


def _launcher(rig, text):
    """Open the launcher, give it the keyboard and type."""
    rig.ipc("launcher", "open")
    rig.wait_probe("ShellState.launcherOpen", True)
    # (it slides out of the frame)
    rig.settle(0.8)
    rig.click(*LAUNCHER_LINE)
    # (over a line kept from the last time it was out)
    rig.key("ctrl+a")
    rig.type(text)
    rig.settle(0.3)


def _launcher_away(rig):
    """Put the launcher away, and its line with it: the next check opens
    it on an empty line, as if nothing had been typed before."""
    rig.ipc("launcher", "close")
    rig.wait_probe("ShellState.launcherOpen", False)
    rig.probe("root.panel('launcher', '').forget()")
    rig.move(*REST)


def check_launcher_command(rig):
    """A typed `:settings` and Enter runs that command; a sum is copied on Enter."""
    rig.ipc("settings", "close")
    rig.ipc("toast", "clear")
    try:
        _launcher(rig, ":settings")
        assert rig.probe("ShellState.settingsOpen") is False
        rig.key("Return")
        rig.wait_probe("ShellState.settingsOpen", True)
        rig.wait_probe("ShellState.launcherOpen", False)
        rig.ipc("settings", "close")
        rig.wait_probe("ShellState.settingsOpen", False)
        # a sum: Enter copies the answer and says so
        _launcher(rig, "6*7")
        assert rig.probe("Toasts.toasts.length") == 0
        rig.key("Return")
        rig.wait_probe("Toasts.toasts.map(t => [t.title, t.message])", [["Copied", "42"]])
        rig.wait_probe("ShellState.launcherOpen", False)
        # Escape puts it away and runs nothing
        _launcher(rig, ":settings")
        rig.key("Escape")
        rig.wait_probe("ShellState.launcherOpen", False)
        rig.settle(0.5)
        assert rig.probe("ShellState.settingsOpen") is False
    finally:
        rig.ipc("settings", "close")
        rig.ipc("toast", "clear")
        _launcher_away(rig)


def _launcher_back(rig, how="open"):
    """Bring the launcher out over IPC (`open` or `toggle`), and give it the
    keyboard by a click on its title, which leaves the line as it is."""
    rig.ipc("launcher", how)
    rig.wait_probe("ShellState.launcherOpen", True)
    rig.settle(0.8)
    title = lambda: rig.spot("text", "LAUNCH CONTROL") or rig.spot("text", "COMMAND LINE") or rig.spot("text", "WALLPAPER BANK")
    rig.click(*rig.wait_for(title, 5, what="the launcher's title"))
    rig.settle(0.2)


def check_launcher_remembers_the_line(rig):
    """What was on the line when the launcher went away (Escape, its toggle,
    `launcher close`) is there again, selected, when it comes back, with its
    results, on its tab and in its mode: typing replaces it and Enter works
    on it at once. Something copied from it, or a program launched, starts
    the next one fresh; `launcher command` puts its line in place of a kept
    one, on PROGRAMS."""
    L = "root.panel('launcher', '')"
    apps = os.path.join(rig.dir, "data", "applications")
    desk = os.path.join(apps, "rigline.desktop")
    ran = os.path.join(rig.work_dir, "rigline-ran")
    ids = "Apps.entries.map(e => e.id).filter(i => i === 'rigline')"
    line = "(l => [l.text, l.selectedText])(root.find(%s, 'objectName', 'launcherLine'))" % L
    first = L + ".results.get(0)?.title ?? null"
    rig.ipc("toast", "clear")
    try:
        # put away by Escape: back, selected, its sum the first row
        _launcher(rig, "6*7")
        rig.key("Escape")
        rig.wait_probe("ShellState.launcherOpen", False)
        _launcher_back(rig)
        rig.wait_probe(line, ["6*7", "6*7"])
        assert rig.probe(first) == "= 42", rig.probe(first)
        assert rig.probe(L + ".marked") is True
        # the first key typed replaces it
        rig.type("9*9")
        rig.wait_probe(line, ["9*9", ""])
        rig.wait_probe(first, "= 81")
        # put away and brought back by its toggle, the same
        rig.ipc("launcher", "toggle")
        rig.wait_probe("ShellState.launcherOpen", False)
        _launcher_back(rig, "toggle")
        rig.wait_probe(line, ["9*9", "9*9"])
        # Enter copies its answer straight away, and uses the line up
        rig.key("Return")
        rig.wait_probe("Toasts.toasts.map(t => [t.title, t.message])", [["Copied", "81"]])
        rig.wait_probe("ShellState.launcherOpen", False)
        _launcher_back(rig)
        rig.wait_probe(line, ["", ""])
        # the APPARATUS tab comes back with its line
        if rig.probe(L + ".hasRack"):
            rig.key("ctrl+Tab")
            rig.wait_probe(L + ".tab", "apparatus")
            rig.type("set")
            rig.ipc("launcher", "close")
            rig.wait_probe("ShellState.launcherOpen", False)
            _launcher_back(rig)
            rig.wait_probe(line, ["set", "set"])
            assert rig.probe(L + ".racking") is True
        # and a command line comes back a command, on whichever tab
        rig.type(":sch")
        rig.wait_probe(L + ".commanding", True)
        rig.ipc("launcher", "close")
        rig.wait_probe("ShellState.launcherOpen", False)
        _launcher_back(rig)
        rig.wait_probe(line, [":sch", ":sch"])
        assert rig.probe(L + ".commanding") is True
        # `launcher command` over a line kept on APPARATUS: its own line,
        # on PROGRAMS (it brings no APPARATUS line back)
        rig.ipc("launcher", "close")
        rig.wait_probe("ShellState.launcherOpen", False)
        rig.ipc("launcher", "command", "wallpaper")
        rig.wait_probe("ShellState.launcherOpen", True)
        rig.wait_probe(line, [":wallpaper ", ""])
        assert rig.probe(L + ".tab") == "programs", rig.probe(L + ".tab")
        # a program launched from it uses the line up too
        # (touch, and a file in the rig's own scratch dir: nothing leaves it)
        if os.path.exists(ran):
            os.unlink(ran)
        with open(desk, "w") as f:
            f.write("[Desktop Entry]\nType=Application\nName=Rigline\nExec=touch %s\n" % ran)
        rig.wait_probe(ids, ["rigline"], 20)
        rig.ipc("launcher", "close")
        rig.wait_probe("ShellState.launcherOpen", False)
        _launcher_back(rig)
        rig.type("rigline")
        rig.wait_probe(L + ".results.get(0)?.key ?? null", "app:rigline")
        rig.key("Return")
        rig.wait_for(lambda: os.path.exists(ran), 15, what="the program's command to run")
        rig.wait_probe("ShellState.launcherOpen", False)
        _launcher_back(rig)
        rig.wait_probe(line, ["", ""])
    finally:
        for p in (desk, ran):
            if os.path.exists(p):
                os.unlink(p)
        rig.ipc("toast", "clear")
        _launcher_away(rig)
    rig.wait_probe(ids, [], 20)


def check_launcher_app(rig):
    """A typed query picks one of two programs, and Enter runs its command."""
    apps = os.path.join(rig.dir, "data", "applications")
    ran = {n: os.path.join(rig.work_dir, "rigdesk-" + n) for n in ("alpha", "beta")}
    ids = "Apps.entries.map(e => e.id).filter(i => i.startsWith('rigdesk-')).sort()"
    # (the rig makes the folder before the shell starts: Quickshell only
    # watches the folders that were there then)
    assert os.path.isdir(apps), apps
    try:
        for name, path in ran.items():
            if os.path.exists(path):
                os.unlink(path)
            # (touch, and a file in the rig's own scratch dir: nothing leaves it)
            with open(os.path.join(apps, "rigdesk-%s.desktop" % name), "w") as f:
                f.write("[Desktop Entry]\nType=Application\nName=Rigdesk %s\nExec=touch %s\n" % (name.title(), path))
        rig.wait_probe(ids, ["rigdesk-alpha", "rigdesk-beta"], 20)
        # every word has to match: both for "rigdesk", one for "rigdesk beta"
        assert sorted(rig.probe("Apps.query('rigdesk').map(e => e.name)")) == ["Rigdesk Alpha", "Rigdesk Beta"]
        assert rig.probe("Apps.query('rigdesk beta').map(e => e.name)") == ["Rigdesk Beta"]
        assert rig.probe("Apps.query('rigdesk gamma').length") == 0
        before = rig.probe("[Apps.counts['rigdesk-alpha'] ?? 0, Apps.counts['rigdesk-beta'] ?? 0]")
        _launcher(rig, "rigdesk beta")
        rig.key("Return")
        rig.wait_for(lambda: os.path.exists(ran["beta"]), 15, what="the program's command to run")
        rig.wait_probe("ShellState.launcherOpen", False)
        rig.settle(0.5)
        assert not os.path.exists(ran["alpha"]), "the other program ran too"
        # and the launch is counted, here and in launcher.json
        assert rig.probe("[Apps.counts['rigdesk-alpha'] ?? 0, Apps.counts['rigdesk-beta'] ?? 0]") == [before[0], before[1] + 1]
        rig.wait_for(lambda: rig.read_state("launcher.json", {}).get("rigdesk-beta") == before[1] + 1, 10, what="launcher.json")
    finally:
        for name, path in ran.items():
            for p in (path, os.path.join(apps, "rigdesk-%s.desktop" % name)):
                if os.path.exists(p):
                    os.unlink(p)
        _launcher_away(rig)
    rig.wait_probe(ids, [], 20)


def check_launch_from_a_key_counts(rig):
    """An app started outside the launcher (Hyprland's app keys tell the
    shell with `launcher launched <command>`) counts toward "most used" as a
    launch from the launcher does, without the shell running anything: by
    desktop id, by its command line with a full path, by the program's
    name; a command no installed app runs counts for none."""
    apps = os.path.join(rig.dir, "data", "applications")
    ids = "Apps.entries.map(e => e.id).filter(i => i.startsWith('rigkey-')).sort()"
    entries = {"alpha": "rigkeyprog-a", "beta": "rigkeyprog-b --flag"}
    try:
        for name, cmd in entries.items():
            with open(os.path.join(apps, "rigkey-%s.desktop" % name), "w") as f:
                f.write("[Desktop Entry]\nType=Application\nName=Rigkey %s\nExec=%s\n" % (name.title(), cmd))
        rig.wait_probe(ids, ["rigkey-alpha", "rigkey-beta"], 20)
        count = "[Apps.counts['rigkey-alpha'] ?? 0, Apps.counts['rigkey-beta'] ?? 0]"
        before = rig.probe(count)
        assert rig.ipc("launcher", "launched", "rigkey-alpha") == "rigkey-alpha"
        assert rig.ipc("launcher", "launched", "/usr/bin/rigkeyprog-b --flag") == "rigkey-beta"
        assert rig.ipc("launcher", "launched", "rigkeyprog-b") == "rigkey-beta"
        assert rig.ipc("launcher", "launched", "no-such-rigkey-program") == ""
        assert rig.probe(count) == [before[0] + 1, before[1] + 2]
        rig.wait_for(lambda: rig.read_state("launcher.json", {}).get("rigkey-beta") == before[1] + 2, 10, what="launcher.json")
        # the more used first, with nothing typed
        order = rig.probe("Apps.query('').map(e => e.id).filter(i => i.startsWith('rigkey-'))")
        assert order == ["rigkey-beta", "rigkey-alpha"], order
    finally:
        for name in entries:
            p = os.path.join(apps, "rigkey-%s.desktop" % name)
            if os.path.exists(p):
                os.unlink(p)
    rig.wait_probe(ids, [], 20)


# ---- notifications -----------------------------------------------------


def _notify(rig, summary, body, urgency=None, timeout=20000):
    """Send a notification on the rig's own bus (and no other): its id."""
    return rig.notify(summary, body, urgency=urgency, timeout=timeout, app="rigdesk")


def check_notification(rig):
    """A notification on the rig's bus pops up, and stays in the event log."""
    rows = "Notifs.list.map(e => [e.summary, e.body, e.appName, e.popup, e.read, e.critical])"
    rig.ipc("notifs", "close")
    rig.ipc("notifs", "clear")
    rig.wait_probe("Notifs.list.length", 0)
    rig.move(*REST)
    assert rig.probe("Notifs.serving && !Notifs.silenced && !Notifs.logOpen") is True
    try:
        empty = rig.image(POPUP_BOX)
        assert _notify(rig, "Rig summary", "Rig body") > 0
        rig.wait_probe(rows, [["Rig summary", "Rig body", "rigdesk", True, False, False]])
        assert rig.probe("[Notifs.unread, Notifs.alarm, Notifs.popups.length]") == [1, False, 1]
        # the time it asked for, not notifications.timeout
        assert rig.probe("Notifs.list[0].timeout") == 20000
        # and it is drawn, top right
        rig.wait_for(lambda: rig.image(POPUP_BOX).diff(empty, 24) > 1500, 8, what="the popup on screen")
        # a critical one: the bar's lamp flashes for it
        _notify(rig, "Rig critical", "", urgency=2)
        rig.wait_probe("Notifs.list.length", 2)
        assert rig.probe(rows)[0] == ["Rig critical", "", "rigdesk", True, False, True]
        assert rig.probe("[Notifs.unread, Notifs.alarm, Notifs.popups.length]") == [2, True, 2]
        # the log opened: nothing pops up any more, all of it is read, and
        # both are still in it, newest first
        rig.ipc("notifs", "open")
        rig.wait_probe("Notifs.logOpen", True)
        rig.wait_probe("[Notifs.unread, Notifs.alarm, Notifs.popups.length]", [0, False, 0])
        assert [r[0] for r in rig.probe(rows)] == ["Rig critical", "Rig summary"]
        # one that arrives while the log is open goes straight in, read
        _notify(rig, "Rig third", "")
        rig.wait_probe("Notifs.list.length", 3)
        assert rig.probe(rows)[0] == ["Rig third", "", "rigdesk", False, True, False]
        rig.ipc("notifs", "close")
        rig.wait_probe("Notifs.logOpen", False)
        rig.ipc("notifs", "clear")
        rig.wait_probe("Notifs.list.length", 0)
    finally:
        rig.ipc("notifs", "close")
        rig.ipc("notifs", "clear")


def check_notifications_silenced(rig):
    """Silenced, a notification is only logged; a critical one still pops up."""
    rows = "Notifs.list.map(e => [e.summary, e.popup, e.critical])"
    rig.ipc("notifs", "close")
    rig.ipc("notifs", "clear")
    rig.ipc("toast", "clear")
    assert rig.probe("Notifs.silenced") is False
    # (the shell says nothing about its own state for its first seconds)
    rig.wait_probe("Toasts.armed", True, 15)
    try:
        rig.ipc("notifs", "silence")
        rig.wait_probe("Notifs.silenced", True)
        # a toast says so, and it is kept for the next start
        rig.wait_probe("Toasts.toasts.map(t => [t.title, t.level])", [["Silenced", "info"]])
        rig.wait_for(lambda: rig.read_state("notifications.json", {}).get("silenced") is True, 10, what="notifications.json")
        _notify(rig, "Rig quiet", "")
        rig.wait_probe(rows, [["Rig quiet", False, False]])
        assert rig.probe("[Notifs.unread, Notifs.popups.length]") == [1, 0]
        _notify(rig, "Rig loud", "", urgency=2)
        rig.wait_probe(rows, [["Rig loud", True, True], ["Rig quiet", False, False]])
        assert rig.probe("Notifs.popups.map(e => e.summary)") == ["Rig loud"]
    finally:
        if rig.probe("Notifs.silenced"):
            rig.ipc("notifs", "silence")
        rig.wait_probe("Notifs.silenced", False)
        rig.ipc("notifs", "clear")
        rig.ipc("toast", "clear")
    rig.wait_for(lambda: rig.read_state("notifications.json", {}).get("silenced") is False, 10, what="notifications.json")


# ---- the annunciator -----------------------------------------------------


def check_load_alarm_per_core(rig):
    """alarms.loadPerCore moves NEUTRON FLUX SUSTAINED HI's trip point: at
    4 times the core count nothing this machine does trips it, at 0.1
    (the least it takes) a load of a tenth of the cores does."""
    load = "Alarms.tiles.find(t => t.key === 'load').active"
    rig.wait_probe("Plant.monitor.coreCount > 0", True, 10)
    try:
        rig.write_config({"alarms": {"loadPerCore": 4}})
        rig.wait_probe("Config.alarms.loadPerCore", 4, 5)
        assert rig.probe(load) is False, rig.probe("[Plant.monitor.load5, Plant.monitor.coreCount]")
        rig.write_config({"alarms": {"loadPerCore": 0.01}})
        rig.wait_probe("Config.alarms.loadPerCore", 0.01, 5)
        busy = rig.probe("Plant.monitor.load5 >= Plant.monitor.coreCount * 0.1")
        assert rig.probe(load) is busy, rig.probe("[Plant.monitor.load5, Plant.monitor.coreCount]")
    finally:
        rig.write_config({"alarms": {"loadPerCore": 1}})
        rig.wait_probe("Config.alarms.loadPerCore", 1, 5)


def check_alarm_window(rig):
    """A script's alarm trips, is acknowledged, clears and is reset, and all of it is on record."""
    stage = "Alarms.aux.filter(t => t.key === 'rigdesk').map(t => t.stage)"
    counts = "[Alarms.unacked, Alarms.standing, Alarms.cleared, Alarms.severe]"
    # a quiet board to start from: nothing of the machine's own can trip
    rig.ipc("alarms", "clear", "rigdesk")
    rig.ipc("alarms", "ack")
    rig.ipc("alarms", "reset")
    rig.ipc("toast", "clear")
    assert rig.probe("Alarms.tiles.filter(t => t.latched).map(t => t.key)") == []
    assert rig.probe(counts) == [0, 0, 0, False]
    first = len(rig.probe("Alarms.history"))
    try:
        # a board window is not a script's to trip, and a key is one word
        assert rig.ipc("alarms", "trip", "outlet", "X", "y") == "outlet is one of the board's own windows"
        assert rig.ipc("alarms", "trip", "two words", "X", "y").startswith("a key is a word")
        assert rig.ipc("alarms", "clear", "rigdesk") == "no script window rigdesk"
        assert rig.probe(stage) == []

        assert rig.ipc("alarms", "trip", "rigdesk", "RIG|DESK", "raised by a check") == "tripped rigdesk"
        # flashing fast: the first out on a quiet board
        rig.wait_probe(stage, [1])
        assert rig.probe(counts) == [1, 1, 0, True]
        assert rig.probe("Alarms.aux[0].legend") == "RIG\nDESK"
        # a toast says what
        rig.wait_probe("Toasts.toasts.map(t => [t.title, t.message, t.level])",
                       [["RIG DESK", "Tripped by a script (rigdesk) · raised by a check", "error"]])
        line = [l for l in rig.ipc("alarms", "list").splitlines() if l.startswith("rigdesk")]
        assert len(line) == 1 and line[0].split()[1:4] == ["ALARM", "(first", "out)"] and line[0].endswith("raised by a check"), line
        # kept for a restart of the shell
        rig.wait_for(lambda: rig.read_state("scripts.json", {}).get("rigdesk", {}).get("text") == "raised by a check", 10, what="scripts.json")

        # ACK: steady while the cause stands
        assert rig.ipc("alarms", "ack") == "1 acknowledged"
        rig.wait_probe(stage, [3])
        assert rig.probe(counts) == [0, 1, 0, False]
        # RESET does nothing for a standing alarm
        assert rig.ipc("alarms", "reset") == "0 reset"
        assert rig.probe(stage) == [3]
        # the cause clears: dimmed, waiting
        assert rig.ipc("alarms", "clear", "rigdesk") == "cleared rigdesk"
        rig.wait_probe(stage, [4])
        assert rig.probe(counts) == [0, 0, 1, False]
        # RESET puts it out and frees the window
        assert rig.ipc("alarms", "reset") == "1 reset"
        rig.wait_probe(stage, [])
        assert rig.probe(counts) == [0, 0, 0, False]
        assert rig.probe("Alarms.aux.map(t => t.key)") == [""] * 6
        rig.wait_for(lambda: "rigdesk" not in rig.read_state("scripts.json", {}), 10, what="scripts.json")

        # every turn was written down, in order
        turns = rig.probe("Alarms.history.slice(%d).filter(e => e.key === 'rigdesk').map(e => [e.ev, e.first, e.detail])" % first)
        assert turns == [["trip", True, "raised by a check"], ["ack", False, "raised by a check"],
                         ["clear", False, "raised by a check"], ["reset", False, "raised by a check"]], turns
        text = rig.ipc("alarms", "history", "4").splitlines()
        assert [l.split()[2] for l in text] == ["FIRST", "ACK", "CLEAR", "RESET"], text

        # `warn` is the amber kind: a warning toast, and not a full alarm
        rig.ipc("toast", "clear")
        assert rig.ipc("alarms", "warn", "rigdesk", "RIG|WARN", "only a look") == "tripped rigdesk (warning)"
        rig.wait_probe(stage, [1])
        assert rig.probe(counts) == [1, 1, 0, False]
        rig.wait_probe("Toasts.toasts.map(t => [t.title, t.level])", [["RIG WARN", "warn"]])
    finally:
        rig.ipc("alarms", "clear", "rigdesk")
        rig.ipc("alarms", "ack")
        rig.ipc("alarms", "reset")
        rig.ipc("toast", "clear")
    assert rig.probe("Alarms.tiles.filter(t => t.latched).map(t => t.key)") == []


def check_launcher_sort(rig):
    """With nothing typed the programs stand in the order picked: the most
    used first, the last used, A to Z or Z to A. It is set over IPC, by the
    key in the launcher's header and by Ctrl+S, kept in
    launcher-order.json, and a typed line is ranked as ever."""
    apps = os.path.join(rig.dir, "data", "applications")
    names = ("alpha", "beta", "gamma")
    ids = "Apps.entries.map(e => e.id).filter(i => i.startsWith('rigsort-')).sort()"
    listed = "Apps.query('').map(e => e.id).filter(i => i.startsWith('rigsort-')).map(i => i.slice(8))"
    shown = ("root.panel('launcher', '').results.list().filter(r => r.kind === 'app' && r.entry.id.startsWith('rigsort-'))"
             ".map(r => r.entry.id.slice(8))")
    try:
        for name in names:
            with open(os.path.join(apps, "rigsort-%s.desktop" % name), "w") as f:
                f.write("[Desktop Entry]\nType=Application\nName=Rigsort %s\nExec=rigsortprog-%s\n" % (name.title(), name))
        rig.wait_probe(ids, ["rigsort-" + n for n in names], 20)
        assert rig.ipc("launcher", "sort", "used") == "ok"
        # beta twice, then gamma once: gamma is the last used, beta the most
        for name in ("beta", "beta", "gamma"):
            assert rig.ipc("launcher", "launched", "rigsort-" + name) == "rigsort-" + name
            rig.settle(0.05)
        assert rig.probe(listed) == ["beta", "gamma", "alpha"], rig.probe(listed)
        for order, want in (("recent", ["gamma", "beta", "alpha"]), ("az", ["alpha", "beta", "gamma"]),
                            ("za", ["gamma", "beta", "alpha"]), ("used", ["beta", "gamma", "alpha"])):
            assert rig.ipc("launcher", "sort", order) == "ok"
            assert rig.probe(listed) == want, (order, rig.probe(listed))
            rig.wait_for(lambda: rig.read_state("launcher-order.json", {}).get("sort") == order, 10, what="launcher-order.json")
        assert rig.read_state("launcher-order.json", {})["last"]["rigsort-gamma"] > 0
        assert rig.ipc("launcher", "sort", "sideways").startswith("unknown order: used | recent | az | za")
        assert rig.probe("Apps.sort") == "used"
        # typed, the best match and the most used lead, whatever the order
        assert rig.ipc("launcher", "sort", "za") == "ok"
        assert rig.probe("Apps.query('rigsort').map(e => e.id)[0]") == "rigsort-beta"
        assert rig.ipc("launcher", "sort", "used") == "ok"
        # the key in the header steps round, and the list on show follows
        rig.ipc("launcher", "open")
        rig.wait_probe("ShellState.launcherOpen", True)
        rig.settle(0.8)
        assert rig.probe(shown) == ["beta", "gamma", "alpha"], rig.probe(shown)
        rig.click(*rig.wait_for(lambda: rig.spot("objectName", "launcherSort"), 5, what="the sort key"))
        rig.wait_probe("Apps.sort", "recent")
        rig.wait_probe(shown, ["gamma", "beta", "alpha"])
        # and Ctrl+S, with the line holding the keyboard
        rig.click(*LAUNCHER_LINE)
        rig.key("ctrl+s")
        rig.wait_probe("Apps.sort", "az")
        rig.wait_probe(shown, ["alpha", "beta", "gamma"])
        # on the other tab and among the commands there is no such key
        rig.type(":")
        rig.settle(0.3)
        assert rig.spot("objectName", "launcherSort") is None
        rig.key("ctrl+s")
        rig.settle(0.3)
        assert rig.probe("Apps.sort") == "az"
    finally:
        rig.ipc("launcher", "sort", "used")
        for name in names:
            p = os.path.join(apps, "rigsort-%s.desktop" % name)
            if os.path.exists(p):
                os.unlink(p)
        _launcher_away(rig)
    rig.wait_probe(ids, [], 20)


def check_launcher_mark(rig):
    """A launcher opened with the pointer elsewhere marks no row until
    something is typed or the keys move it; the pointer on the plate marks."""
    mark = "root.panel('launcher', '').marked"
    try:
        rig.move(*REST)
        rig.ipc("launcher", "open")
        rig.wait_probe("ShellState.launcherOpen", True)
        rig.settle(0.8)
        assert rig.probe(mark) is False
        # the pointer on the plate: the row is marked, and not once it has left
        rig.move(*LAUNCHER_LINE)
        rig.wait_probe(mark, True)
        rig.move(*REST)
        rig.wait_probe(mark, False)
        # an arrow key marks it, and it stays marked
        rig.click(*LAUNCHER_LINE)
        rig.key("Down")
        rig.move(*REST)
        rig.settle(0.3)
        assert rig.probe(mark) is True
        # opened again, nothing is marked; typing marks
        _launcher_away(rig)
        rig.ipc("launcher", "open")
        rig.wait_probe("ShellState.launcherOpen", True)
        rig.settle(0.8)
        assert rig.probe(mark) is False
        rig.click(*LAUNCHER_LINE)
        rig.type("a")
        rig.move(*REST)
        rig.wait_probe(mark, True)
    finally:
        _launcher_away(rig)


def _corner_panel_keeps(rig, name):
    """A corner's plate, out by the pointer in its corner, stays out while
    the pointer goes along the screen's edge beside it, and goes once the
    pointer is past its end or off it."""
    plate = "root.panel('%s', '')" % name
    w, h = rig.size
    geo = rig.probe("(p => ({top: p.fromTop, right: p.atRight, t: p.thickness, hover: p.trigger.width > 0}))(%s)" % plate)
    assert geo["hover"], "%s has no hot corner in the rig" % name
    x0 = w - 1 if geo["right"] else 0
    y0 = 0 if geo["top"] else h - 1
    sx = -1 if geo["right"] else 1
    sy = 1 if geo["top"] else -1
    out = plate + ".isOpen"
    try:
        rig.move(*REST)
        rig.wait_probe(out, False)
        rig.move(x0 + sx * 3, y0 + sy * 3)
        rig.wait_probe(out, True)
        rig.settle(0.8)
        size = rig.probe("[%s.bodyWidth, %s.bodyHeight]" % (plate, plate))
        # along the edge it came out of, in steps, to well inside its width
        far = int(geo["t"] + size[0] * 0.8)
        for d in range(20, far, 40):
            rig.move(x0 + sx * d, y0)
            rig.settle(0.12)
        rig.settle(0.8)
        assert rig.probe(out) is True, "%s went with the pointer on the edge beside it" % name
        # and down the side frame beside it
        rig.move(x0, y0)
        far = int(geo["t"] + size[1] * 0.8)
        for d in range(20, far, 40):
            rig.move(x0, y0 + sy * d)
            rig.settle(0.12)
        rig.settle(0.8)
        assert rig.probe(out) is True, "%s went with the pointer on the side edge beside it" % name
        # past its end along the edge, it goes
        rig.move(x0 + sx * int(geo["t"] + size[0] + 200), y0)
        rig.wait_probe(out, False)
    finally:
        rig.move(*REST)
        rig.ipc(name, "close")


def check_control_panel_edge(rig):
    """The control panel stays out while the pointer runs along the screen's edge beside it."""
    _corner_panel_keeps(rig, "controls")


def check_apparatus_edge(rig):
    """The apparatus rack stays out while the pointer runs along the screen's edge beside it."""
    _corner_panel_keeps(rig, "apps")


def check_keep_awake_until_off(rig):
    """keepAwake -1 (until off) stays on: it used to go off a second later."""
    try:
        rig.ipc("keepAwake", "set", "-1")
        rig.wait_probe("KeepAwake.minutes", -1)
        rig.settle(2.5)
        assert rig.probe("KeepAwake.minutes") == -1
        rig.ipc("keepAwake", "set", "1")
        rig.settle(1.5)
        assert rig.probe("KeepAwake.minutes") == 1
    finally:
        rig.ipc("keepAwake", "off")
    rig.wait_probe("KeepAwake.minutes", 0)


def check_toast_opens_what_it_came_from(rig):
    """A toast that says where it came from carries an arrow, and a left
    click on it opens that before it goes: the annunciator panel for an
    alarm's, the app for an app's. A right click only puts it away, and a
    toast of no place has no arrow and opens nothing."""
    pop = "root.panel('popouts', '')"
    titles = "Toasts.toasts.map(t => t.title)"

    def up(title):
        rig.wait_probe(titles, [title])
        rig.wait_for(lambda: rig.spot("text", title), 5, what="the toast %s" % title)
        # (it rises out of the frame's edge: wait for it to stand)
        rig.settle(0.6)
        return rig.spot("text", title)

    rig.ipc("alarms", "clear", "rigtoast")
    rig.ipc("alarms", "ack")
    rig.ipc("alarms", "reset")
    rig.ipc("toast", "clear")
    rig.ipc("bar", "close")
    rig.ipc("alarm-history", "close")
    rig.wait_probe(pop + ".current", "")
    try:
        # of no place: no arrow, and a click only puts it away
        rig.ipc("toast", "post", "Rig plain", "nowhere to go", "info", "info")
        at = up("Rig plain")
        assert rig.spot("objectName", "toastGoes") is None, "an arrow on a toast that opens nothing"
        rig.click(*at)
        rig.wait_probe(titles, [])
        rig.settle(0.4)
        assert rig.probe(pop + ".current") == "" and rig.probe("ShellState.alarmHistoryOpen") is False

        # an alarm's: the annunciator panel
        assert rig.ipc("alarms", "trip", "rigtoast", "RIG|TOAST", "raised by a check") == "tripped rigtoast"
        at = up("RIG TOAST")
        assert rig.spot("objectName", "toastGoes"), "no arrow on the alarm's toast"
        rig.click(*at)
        rig.wait_probe(pop + ".current", "alarms")
        rig.wait_probe(titles, [])
        # out and pinned already, it stays out: the click is no toggle
        assert rig.probe(pop + ".pinned") is True
        rig.probe('Toasts.show("Rig panel", "from the annunciator", "info", "info", 0, "panel:alarms") !== null')
        rig.click(*up("Rig panel"))
        rig.wait_probe(titles, [])
        rig.settle(0.5)
        assert rig.probe("[%s.current, %s.pinned]" % (pop, pop)) == ["alarms", True], "the toast's click put its panel away"
        rig.ipc("bar", "close")
        rig.wait_probe(pop + ".current", "")

        # a tool of the rack with no window of its own is run as the rack
        # runs it: the timer's plate comes out
        rig.probe('Toasts.show("Rig timer", "from the timer", "timer", "info", 0, "app:timer") !== null')
        rig.click(*up("Rig timer"))
        rig.wait_plate("chrono")
        rig.ipc("timer", "close")
        rig.wait_plate("chrono", out=False)

        # an app's: a right click puts it away and opens nothing
        assert rig.probe('Toasts.show("Rig app", "from the alarm history", "info", "info", 0, "app:alarms") !== null') is True
        at = up("Rig app")
        assert rig.spot("objectName", "toastGoes"), "no arrow on the app's toast"
        rig.click(*at, button="right")
        rig.wait_probe(titles, [])
        rig.settle(0.4)
        assert rig.probe("ShellState.alarmHistoryOpen") is False
        # and a left one opens the app
        rig.probe('Toasts.show("Rig app", "from the alarm history", "info", "info", 0, "app:alarms") !== null')
        rig.click(*up("Rig app"))
        rig.wait_probe("ShellState.alarmHistoryOpen", True)
        rig.wait_probe(titles, [])
        # a place that is not one opens nothing, and breaks nothing
        rig.probe('Toasts.go("app:nosuch"), Toasts.go("nowhere"), Toasts.go("")')
    finally:
        rig.ipc("alarm-history", "close")
        rig.ipc("timer", "close")
        rig.ipc("alarms", "clear", "rigtoast")
        rig.ipc("alarms", "ack")
        rig.ipc("alarms", "reset")
        rig.ipc("toast", "clear")
        rig.ipc("bar", "close")
        rig.move(900, 500)
    rig.wait_probe("ShellState.alarmHistoryOpen", False)
    assert rig.probe("Alarms.tiles.filter(t => t.latched).map(t => t.key)") == []


def _pocket_closes(rig, names, lying):
    """Each panel named, out and back: the pocket shut under one that
    hangs across its mouth and open under one clear of it, and open again
    after. `lying`: the bar lies along the top, with the window's legend
    in the pocket, which must stay as it is through all of it, and the
    pocket shuts for the window's panel only (another too wide for its
    side draws the mouth's end in: check_panels_keep_beside_the_pocket)."""
    win = "root.frame('')"
    pop = "root.panel('popouts', '')"
    bar = "root.find(null, 'objectName', 'barMenuArea').parent"
    legend = "(function(l) { return l ? [l.opacity, Math.abs(l.height - %s.pocketDepth) < 0.6] : null; })(root.find(%s, 'objectName', 'pocketLegend'))" % (bar, bar)
    rig.ipc("bar", "close")
    rig.wait_probe(pop + ".current", "")
    assert rig.probe(win + ".pocketed") is True, "the rig's bar has no pocket"
    rig.wait_probe(win + ".pocketShut", 0)
    if lying:
        assert rig.probe(legend) == [1, True], "no legend of the window in the pocket: %s" % rig.probe(legend)
    seen = set()
    try:
        for name in names:
            rig.ipc("bar", "open", name)
            rig.wait_probe(pop + ".current", name)
            rig.wait_probe(pop + ".reveal", 1)
            rig.settle(0.5)
            # where the plate lies along the bar, by its own box, and the
            # pocket's mouth
            box, along, mouth = rig.probe("""(function(p, b) {
                const h = p.hitbox, at = h.mapToItem(null, 0, 0);
                return [p.horizontal ? [at.x, at.x + h.width] : [at.y, at.y + h.height], [p.alongFrom, p.alongTo], [b.pocketFrom, b.pocketTo]];
            })(%s, %s)""" % (pop, bar))
            assert abs(box[0] - along[0]) <= 2 and abs(box[1] - along[1]) <= 2, "%s: the plate lies at %s, and says %s" % (name, box, along)
            on = box[1] > mouth[0] and box[0] < mouth[1]
            seen.add(on)
            assert name != "window" or on, "the window's panel does not hang across the pocket: %s, %s" % (box, mouth)
            assert rig.probe(win + ".panelOnPocket") is on, (name, box, mouth)
            shuts = on and (not lying or name == "window")
            assert rig.probe(win + ".panelShuts") is shuts, (name, box, mouth)
            rig.wait_probe(win + ".pocketShut", 1 if shuts else 0)
            # the frame cuts no pocket under it
            assert rig.probe("%s.pocketReach * (1 - %s.pocketShut) > 0.5" % (win, win)) is not shuts
            if lying:
                assert rig.probe(legend) == [1, True], "the window's legend went with the pocket under %s: %s" % (name, rig.probe(legend))
            rig.ipc("bar", "close")
            rig.wait_probe(pop + ".current", "")
            rig.wait_probe(win + ".pocketShut", 0)
    finally:
        rig.ipc("bar", "close")
    # (along the top the lamps' panels keep to their side of the mouth)
    assert True in seen and (lying or False in seen), "no panel hangs clear of the pocket here, or none across it: %s" % seen


def check_panel_closes_the_pocket_over(rig):
    """A panel of the bar that hangs across the mouth of the bar's pocket
    has the pocket close over while it is out, so it hangs from a straight
    edge and not over a gap. A panel clear of the mouth leaves the pocket
    open, and the pocket opens again when the panel has gone."""
    _pocket_closes(rig, ("window", "notifs", "channels", "drives"), False)


@on_rig(config={"bar": {"side": "top"}})
def check_panel_leaves_the_legend_in_the_pocket(rig):
    """Under a bar along the top, where the window's legend hangs in the
    pocket: the pocket closes over under a panel across its mouth, and
    the legend stays as it was, neither faded nor squeezed (only a drawer
    coming out fades it)."""
    _pocket_closes(rig, ("window", "notifs", "clock"), True)
    assert not rig.log_errors(), rig.log_errors()


# the core at the far end, past the clock: at the head, where it stands by
# default, its panel is wider than all there is before the pocket
CORE_LAST = ["workspaces", "activeWindow", "spacer", "tray", "status", "clock", "power", "logo"]


def _beside(rig, side):
    """With as many lamps on the bar as a laptop has, every lamp's panel
    lies between the pocket and the screen's corner, the pocket as it was;
    with few, the annunciator is too wide for that and the mouth's end
    draws in to its plate, the rest of the pocket and its legend staying."""
    win = "root.frame('')"
    pop = "root.panel('popouts', '')"
    bar = "root.find(null, 'objectName', 'barMenuArea').parent"
    lamps = ["beside%d" % i for i in range(13)]
    # the bar's pocket, the mouth the frame cuts, the plate along the bar,
    # and how the pocket and the legend in it stand
    look = """(function(w, p, b) {
        const l = root.find(b, 'objectName', 'pocketLegend');
        const f = root.find(w.contentItem, "pocketRun", w.pocketRun);
        const h = p.hitbox, at = h.mapToItem(null, 0, 0);
        return { bar: [b.pocketFrom, b.pocketTo], cut: [f.pocketFrom, f.pocketTo], plate: [at.x, at.x + h.width], shut: w.pocketShut, legend: [l.opacity, l.x, l.width], width: w.width };
    })(%s, %s, %s)""" % (win, pop, bar)

    def out(name):
        rig.ipc("bar", "open", name)
        rig.wait_probe(pop + ".current", name)
        rig.wait_probe(pop + ".reveal", 1)
        rig.settle(0.5)
        return rig.probe(look)

    def away():
        rig.ipc("bar", "close")
        rig.wait_probe(pop + ".current", "")
        rig.wait_probe(pop + ".reveal", 0)

    rig.wait_probe("Config.bar.side", side)
    rig.wait_probe(win + ".pocketed", True)
    # (the updates lamp is on the bar once the system was asked what it is)
    rig.wait_probe("Updates.checking", False)
    rig.settle(0.5)
    few = rig.probe(bar + ".pocketTo")
    try:
        for lamp in lamps:
            rig.ipc("lamps", "set", lamp, "star", "info", "for the rig")
        rig.wait_for(lambda: rig.probe(bar + ".pocketTo") < few - 100, what="the lamps to take their room")
        rig.settle(0.5)
        rest = rig.probe(look)
        assert rest["cut"] == rest["bar"], "the frame cuts another pocket at rest: %r" % rest
        for name in ("alarms", "notifs", "updates", "clock", "core", "session"):
            got = out(name)
            assert got["bar"] == rest["bar"] and got["cut"] == rest["bar"] and got["shut"] == 0, "%s changed the pocket: %r, at rest %r" % (name, got, rest)
            assert got["legend"] == rest["legend"], "%s moved the window's legend: %r, at rest %r" % (name, got, rest)
            assert got["plate"][0] >= rest["bar"][1] - 1 and got["plate"][1] <= got["width"], "%s is not between the pocket and the corner: %r" % (name, got)
            away()
        for lamp in lamps:
            rig.ipc("lamps", "clear", lamp)
        rig.wait_probe(bar + ".pocketTo", few)
        rig.settle(0.5)
        rest = rig.probe(look)
        got = out("alarms")
        assert got["plate"][0] < rest["bar"][1] - 20, "the annunciator fits here, so this shows nothing: %r" % got
        assert got["shut"] == 0 and got["legend"] == rest["legend"] and got["cut"][0] == rest["bar"][0], "the wide panel closed the pocket: %r, at rest %r" % (got, rest)
        assert abs(got["cut"][1] - got["plate"][0]) <= 1, "the mouth does not end at the plate: %r" % got
        away()
        assert rig.probe(look)["cut"] == rest["bar"], "the mouth did not open out again"
    finally:
        for lamp in lamps:
            rig.ipc("lamps", "clear", lamp)
        rig.ipc("bar", "close")
    assert not rig.log_errors(), rig.log_errors()


@on_rig(config={"bar": {"side": "top", "entries": CORE_LAST}})
def check_panels_keep_beside_the_pocket(rig):
    """Under a top bar the lamps' panels keep between the pocket and the
    corner, and leave the pocket its shape."""
    _beside(rig, "top")


@on_rig(config={"bar": {"side": "bottom", "entries": CORE_LAST}})
def check_panels_keep_beside_a_bottom_bars_pocket(rig):
    """The same over a bottom bar."""
    _beside(rig, "bottom")


def check_quiet_log(rig):
    """After all of the above the shell's output has no error lines."""
    assert os.path.isfile(os.path.join(REPO, "tools", "fake-hyprland.py"))
    errors = rig.log_errors()
    assert not errors, errors


def check_an_instrument_follows(rig):
    """The tool rack's instruments that are windows come to you as the
    apps do: one open on another workspace is brought here by its key, on
    either rack, with what it holds. (Their keys only opened them: one
    out elsewhere stayed there.)"""
    for key, flag, title in (("scratch", "scratchOpen", "Scratch pad"), ("soundtrim", "soundTrimOpen", "Trim sound")):
        address = None
        _go(rig, 3)
        rig.ipc("instruments", "close")
        try:
            n = len(rig.dispatches())
            rig.ipc("tools", "run", key)
            rig.wait_probe("Instruments." + flag, True)
            _none_sent(rig, n)
            address = _stand_in(rig, title, 3)
            _go(rig, 1)
            n = len(rig.dispatches())
            rig.ipc("tools", "run", key)
            want = _bring(rig, address, 1)
            assert _sent(rig, n, len(want)) == want, (key, rig.dispatches(n))
            assert rig.ctl("where", address) == "1"
            # here already: to the front, with the keyboard
            n = len(rig.dispatches())
            rig.ipc("tools", "run", key)
            want = _front(rig, address)
            assert _sent(rig, n, len(want)) == want, (key, rig.dispatches(n))
            assert rig.probe("Instruments." + flag) is True
        finally:
            rig.ipc("instruments", "close")
            rig.wait_probe("Instruments." + flag, False)
            if address:
                _retire(rig, address, title)
            _go(rig, 1)
