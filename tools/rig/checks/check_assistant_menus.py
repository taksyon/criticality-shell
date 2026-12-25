# tools/rig/checks/check_assistant_menus.py
"""The assistant's bank menus (model, effort, permission mode, commands):
each rises from its key as a plate (components/PlateMenu.qml), above the
key and inside the pane, at the user's scale and text size, on the plate
and in the floated window; Up, Down and Enter pick a row, a click picks
one, and Escape puts the menu away and nothing else."""

import os

from rig import REPO

TEE = os.path.join(REPO, "tools", "rig", "checks", "assistant", "claude-tee")
SWAY = ['for_window [title="^Assistant$"] floating enable, border none']
RIG = {
    "size": (1800, 1125),
    "scale": 1.6,
    "config": {"assistant": {"command": TEE, "width": 540}, "appearance": {"fontScale": 1.2}},
    "sway_config": SWAY,
    "group": "assistant-menus",
    "timeout": 180,
}

PANE = '(Assistant.panes.find(p => p.place === "%s") ?? null)'
# the menu's plate and the pane, in the pane's space: [x, y, w, h] each,
# and the key it rose from
GEOMETRY = """(function(p, key) {
    const m = root.find(p, 'objectName', 'plateMenu');
    const k = root.find(p, 'objectName', key);
    if (!m || !m.visible || !m.parent.visible) return null;
    const a = m.mapToItem(p, 0, 0), b = k.mapToItem(p, 0, 0);
    return {menu: [a.x, a.y, m.width, m.height], key: [b.x, b.y, k.width, k.height], pane: [p.width, p.height]};
})(%s, %r)"""
STATE = "(function(p) { return {menu: p.menu, mode: p.talk.mode, effort: p.talk.effort, draft: p.draft(), shown: p.shown}; })(%s)"


def sway_window(rig):
    found = [w for w in rig.windows() if w["title"] == "Assistant"]
    return found[0] if found else None


def click_key(rig, place, name):
    at = rig.wait_for(lambda: rig.spot("objectName", name, top=PANE % place), 10, what="%s on the %s" % (name, place))
    x, y = at
    if place == "window":
        wx, wy = sway_window(rig)["rect"][:2]
        x, y = x + wx, y + wy
    rig.click(round(x), round(y))


def state(rig, place):
    return rig.probe(STATE % (PANE % place))


def fits(rig, place, key):
    g = rig.wait_for(lambda: rig.probe(GEOMETRY % (PANE % place, key)), 5, what="the %s menu on the %s" % (key, place))
    mx, my, mw, mh = g["menu"]
    kx, ky, kw, kh = g["key"]
    pw, ph = g["pane"]
    assert my + mh <= ky + 0.5, "the menu is not above its key: %r" % g
    assert mx >= -0.5 and my >= -0.5 and mx + mw <= pw + 0.5, "the menu is off the pane: %r" % g
    assert mw > 0 and mh > 0, g
    return g


def check_bank_menus_rise_from_their_keys(rig):
    rig.probe("Assistant.code.clear()")
    rig.ipc("assistant", "code")
    rig.wait_probe(PANE % "plate" + "?.tab ?? ''", "code", 10)
    rig.settle(0.8)
    try:
        for key in ("modelKey", "effortKey", "modeKey", "commandKey"):
            click_key(rig, "plate", key)
            fits(rig, "plate", key)
            rig.shot("menu-" + key)
            click_key(rig, "plate", key)
            rig.wait_for(lambda: state(rig, "plate")["menu"] == "", 5, what="the %s menu put away by its key" % key)
        # the keys: Down from the chosen mode and Enter take the next
        assert state(rig, "plate")["mode"] == "manual"
        click_key(rig, "plate", "modeKey")
        rig.wait_for(lambda: state(rig, "plate")["menu"] == "mode", 5, what="the mode menu")
        rig.settle(0.2)
        rig.key("Down")
        rig.key("Return")
        rig.wait_for(lambda: state(rig, "plate")["mode"] == "auto" and state(rig, "plate")["menu"] == "", 5, what="auto picked with the keys (%r)" % state(rig, "plate"))
        # Escape: the menu goes, the plate stays, nothing is picked
        click_key(rig, "plate", "effortKey")
        rig.wait_for(lambda: state(rig, "plate")["menu"] == "effort", 5, what="the effort menu")
        rig.settle(0.2)
        rig.key("Down")
        rig.key("Escape")
        rig.wait_for(lambda: state(rig, "plate")["menu"] == "", 5, what="the menu put away by Escape")
        s = state(rig, "plate")
        assert s["shown"] and s["effort"] == "", s
        # a click on a row: a command goes into the box
        click_key(rig, "plate", "commandKey")
        fits(rig, "plate", "commandKey")
        row = rig.wait_for(lambda: rig.spot("text", "/compact", top=PANE % "plate"), 5, what="the /compact row")
        rig.click(round(row[0]), round(row[1]))
        rig.wait_for(lambda: state(rig, "plate")["draft"] == "/compact ", 5, what="/compact in the box (%r)" % state(rig, "plate"))
    finally:
        rig.probe("(function(p) { if (p) { p.menu = ''; p.takeDraft(); p.talk.setMode('manual'); } })(%s)" % (PANE % "plate"))
        rig.ipc("assistant", "close")


def check_bank_menus_in_the_window(rig):
    rig.ipc("assistant-window", "code")
    rig.wait_probe("Assistant.windowOpen", True)
    rig.wait_for(lambda: sway_window(rig), 15, what="the assistant's window")
    rig.wait_for(lambda: (rig.probe(PANE % "window" + "?.shown") is True), 10, what="the window's pane")
    rig.settle(0.8)
    try:
        for key in ("modelKey", "modeKey", "commandKey"):
            click_key(rig, "window", key)
            fits(rig, "window", key)
            rig.shot("window-menu-" + key)
            rig.settle(0.2)
            rig.key("Escape")
            rig.wait_for(lambda: state(rig, "window")["menu"] == "", 5, what="the window's %s menu put away by Escape" % key)
            assert rig.probe("Assistant.windowOpen") is True and sway_window(rig), "Escape closed the window"
    finally:
        rig.ipc("assistant-window", "close")
        rig.wait_probe("Assistant.windowOpen", False)
