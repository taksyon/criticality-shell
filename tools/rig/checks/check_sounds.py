# tools/rig/checks/check_sounds.py
"""Which sound each thing makes, one check to a family of them: the bar's
strokes, the frame folding away, the bar in the hand, a popout handed on, a
hold let go, the fuel map, the on-screen keyboard dragged, the SCRAM guard,
a new wallpaper, the lock's board on waking, and the small presses. A rig
has no sound, so what is read is the names that reach the sound boards
(Sounds.asked), with a folder of sounds that holds every name only a user
can supply. One action asks for one sound, and a loop is always stopped."""

import json
import os
import re
import shutil

from rig import REPO, on_rig

RIG = {"group": "sounds", "config": {"bar": {"side": "left", "persistent": True}, "osk": {"enabled": True}, "timer": {"enabled": True}}}

LOG = "root.made.find(o => o.objectName === 'soundLog')"
LISTENER = ("import QtQml\nimport qs.services\nConnections { objectName: 'soundLog'; target: Sounds; property var said: []\n"
            "function onAsked(what, name) { said.push(what + ' ' + name) } }")
WIN = "root.frame('')"


def _optional():
    with open(os.path.join(REPO, "services", "Sounds.qml"), encoding="utf-8") as f:
        return re.findall(r'"([a-z0-9-]+)"', re.search(r"property var optional: \[(.*?)\]", f.read()).group(1))


def _ready(rig):
    """A folder with every optional sound in it, and the log listening."""
    folder = os.path.join(rig.dir, "own-board")
    if not os.path.isdir(folder):
        os.makedirs(folder)
        for name in _optional():
            shutil.copy(os.path.join(REPO, "assets", "sounds", "tick.wav"), os.path.join(folder, name + ".wav"))
    if rig.read_config().get("sounds", {}).get("directory") != folder:
        rig.write_config({"sounds": {"enabled": True, "volume": 0.5, "source": "shell", "directory": folder}})
    rig.wait_probe("Sounds.standing('bar-out')", "directory", 10)
    rig.wait_probe("Sounds.armed", True, 30)
    if not rig.probe("!!" + LOG):
        rig.probe("(() => { root.make(%s); return true; })()" % json.dumps(LISTENER))
    w, h = rig.size
    rig.move(w // 2, h // 2)
    rig.settle(0.6)
    _clear(rig)


def _clear(rig):
    rig.probe("(() => { %s.said = []; return true; })()" % LOG)


def _said(rig, stops=False):
    """What was asked for since the last _clear: the names played (and
    looped, as "loop x"); with `stops`, those stopped too."""
    all_ = rig.probe(LOG + ".said")
    # (the core's panel counts the radiation as it comes, and may warn of it)
    return [s[5:] if s.startswith("play ") else s for s in all_ if (stops or not s.startswith("stop ")) and not s.startswith(("play geiger-", "play rad-"))]


def _expect(rig, want, what, wait=0.8):
    rig.settle(wait)
    got = _said(rig)
    assert got == want, "%s: %r sounded, not %r" % (what, got, want)
    _clear(rig)


def check_bar_strokes(rig):
    """A bar tucked into the frame sounds coming out for the pointer and
    going back; brought out by a panel, only the panel sounds."""
    _ready(rig)
    w, h = rig.size
    rig.write_config({"bar": {"persistent": False}})
    try:
        rig.wait_probe(WIN + ".barOpen", False, 10)
        rig.settle(0.8)
        _clear(rig)
        # (the empty stretch above the lamps, where no item opens a panel)
        gap = rig.probe("(b => (b.pocketFrom + b.pocketTo) / 2)(root.find(%s.contentItem, 'pocketRun', %s.pocketRun) ?? { pocketFrom: 0, pocketTo: %d })" % (WIN, WIN, h))
        rig.move(1, gap)
        rig.wait_probe(WIN + ".barOpen", True, 5)
        _expect(rig, ["bar-out"], "the bar out for the pointer")
        rig.move(w // 2, h // 2)
        rig.wait_probe(WIN + ".barOpen", False, 5)
        _expect(rig, ["bar-in"], "the bar back in")
        rig.ipc("bar", "open", "clock")
        rig.wait_plate("clock")
        _expect(rig, ["glitch"], "a panel that brought the bar out")
        rig.ipc("bar", "close")
        rig.wait_probe(WIN + ".barOpen", False, 5)
        _expect(rig, ["drawer-in"], "the panel gone, and the bar with it")
    finally:
        rig.write_config({"bar": {"persistent": True}})
        rig.wait_probe(WIN + ".barOpen", True, 10)


def check_frame_strokes(rig):
    """A window going fullscreen: the frame's one sound, whatever plates go
    with it; back again, the other. A switch to a workspace with one there
    has the frame's and not its detent as well."""
    _ready(rig)
    rig.ipc("controls", "open")
    rig.wait_plate("controls")
    rig.ipc("dashboard", "open", "")
    rig.wait_plate("dashboard")
    rig.settle(1)
    _clear(rig)
    try:
        rig.ctl("fullscreen", 1)
        rig.wait_probe(WIN + ".fullscreen", True, 5)
        _expect(rig, ["frame-in"], "a window fullscreen, two plates out")
        assert rig.probe(WIN + ".panels.controls.isOpen") is False
        rig.ctl("fullscreen", 0)
        rig.wait_probe(WIN + ".fullscreen", False, 5)
        _expect(rig, ["frame-out"], "the window back")
        rig.ctl("workspace", 3)
        rig.wait_probe("Hypr.focusedWorkspace.id", 3, 5)
        _expect(rig, ["tick"], "a plain change of workspace")
    finally:
        rig.ctl("fullscreen", 0)
        rig.ctl("workspace", 2)
        rig.wait_probe(WIN + ".fullscreen", False, 5)


def _lift_bar(rig):
    w, h = rig.size
    y = rig.probe("Tokens.s(6)")
    rig.move(10, h // 2)
    rig.settle(0.6)
    _clear(rig)
    rig.pointer.press()
    rig.pointer.glide(w // 5, h // 2 + y, steps=12)
    rig.wait_probe(WIN + ".barLifted", True, 5)
    # (the ghost is made little by little as the bar is held)
    rig.settle(1.5)


def check_bar_in_the_hand(rig):
    """The bar carried hums while it is held, turning to lie along another
    edge sounds once, and let go it seats; taken from the hand by a window
    going fullscreen, or by the session locking, the hum stops too."""
    _ready(rig)
    w, h = rig.size
    hum = "%s.said.filter(s => s.endsWith('bar-carry'))" % LOG
    try:
        _lift_bar(rig)
        assert _said(rig) == ["loop bar-carry"], "lifted: %r" % _said(rig)
        rig.pointer.glide(w // 2, h // 5, steps=12)
        rig.wait_probe(WIN + ".barTarget", "top", 5)
        rig.settle(0.6)
        assert _said(rig) == ["loop bar-carry", "bar-swing"], "turned: %r" % _said(rig)
        rig.pointer.glide(w // 2, h // 2 + 40, steps=8)
        rig.pointer.release()
        rig.wait_probe(WIN + ".barLifted", False, 5)
        assert rig.probe(hum) == ["loop bar-carry", "stop bar-carry"], rig.probe(hum)
        got = _said(rig)
        assert got[2:] == ["drop"], "let go: %r" % got
        _lift_bar(rig)
        assert rig.probe(hum)[-1] == "loop bar-carry", rig.probe(hum)
        rig.ctl("fullscreen", 1)
        rig.wait_probe(WIN + ".fullscreen", True, 5)
        rig.wait_probe(hum + ".pop()", "stop bar-carry", 5)
        rig.pointer.release()
        _expect(rig, ["loop bar-carry", "frame-in"], "taken by a fullscreen window")
    finally:
        rig.pointer.release()
        rig.ctl("fullscreen", 0)
        rig.wait_probe(WIN + ".fullscreen", False, 5)
        rig.settle(0.8)


def check_popout_handed_on(rig):
    """A popout sliding to another bar item, one giving way to another
    where it stands, and a click that keeps one a hover brought out."""
    _ready(rig)
    pop = WIN + ".panels.popouts"
    try:
        rig.ipc("bar", "open", "core")
        rig.wait_plate("core")
        rig.settle(0.8)
        _expect(rig, ["glitch"], "a popout out", 0)
        rig.ipc("bar", "open", "clock")
        rig.wait_plate("clock")
        _expect(rig, ["popout-move"], "along the bar to another item")
        rig.probe("(() => { %s.swap('audio'); return true; })()" % pop)
        _expect(rig, ["popout-swap"], "another panel in its place")
        # handed on faster than anyone works a bar: one journey, one sound
        rig.probe("(() => { const p = %s, a = p.anchorItem; const o = root.find(null, 'popoutName', 'core');"
                  " p.anchorItem = o; Qt.callLater(() => p.anchorItem = a); return true; })()" % pop)
        assert len(_said(rig)) <= 1, _said(rig)
        rig.settle(0.8)
        _clear(rig)
        rig.probe("(() => { const p = %s; p.close(true); return true; })()" % pop)
        _expect(rig, ["drawer-in"], "put away")
        x, y = rig.spot("popoutName", "core")
        rig.move(x, y)
        rig.wait_plate("core")
        _expect(rig, ["glitch"], "out for the pointer")
        rig.click(x, y)
        rig.wait_probe(pop + ".pinned", True, 5)
        _expect(rig, ["tick"], "and kept by a click")
    finally:
        rig.ipc("bar", "close")


def check_hold_let_go(rig):
    """A hold let go early drains; one that goes through has its own sound
    and no drain, though the button is let go after it; a click drains
    nothing."""
    _ready(rig)
    rig.probe("(() => { root.make(%s); return true; })()" % json.dumps(
        "import QtQuick\nimport qs.components\nHoldButton { objectName: 'heldKey'; holdMs: 600 }"))
    key = "root.made.find(o => o.objectName === 'heldKey')"
    rig.probe("(() => { %s.press(); return true; })()" % key)
    rig.settle(0.25)
    rig.probe("(() => { %s.release(); return true; })()" % key)
    _expect(rig, ["hold-charge", "hold-drain"], "let go half way", 0.4)
    rig.probe("(() => { const k = %s; k.press(); k.release(); return true; })()" % key)
    _expect(rig, ["hold-charge"], "a click", 0.4)
    rig.probe("(() => { %s.press(); return true; })()" % key)
    rig.settle(0.75)
    rig.probe("(() => { %s.release(); return true; })()" % key)
    _expect(rig, ["hold-charge", "hold-fire"], "held through", 0.4)


def check_scram_guard(rig):
    """The guard lifting and dropping speaks for its panel, by a click on
    the plate or another way out; the hold on its button drains."""
    _ready(rig)
    x, y = rig.spot("popoutName", "session")
    rig.click(x, y)
    rig.wait_plate("session")
    _expect(rig, ["scram-guard-open"], "the guard up")
    rig.pointer.move(x, y)
    rig.pointer.press()
    rig.settle(0.4)
    rig.pointer.release()
    _expect(rig, ["hold-charge", "hold-drain"], "its button let go")
    rig.ipc("bar", "close")
    _expect(rig, ["scram-guard-close"], "the guard down")


def check_fuel_map(rig):
    """Out, in, and out again when it is asked back on its way in."""
    _ready(rig)
    rig.ipc("fuelmap", "open")
    rig.wait_probe("FuelMap.open", True, 5)
    _expect(rig, ["map-out"], "the map out")
    rig.probe("(() => { FuelMap.close(); return true; })()")
    rig.probe("(() => { FuelMap.show(); return true; })()")
    got = rig.wait_for(lambda: len(_said(rig)) > 1 and _said(rig), 5, what="the map to come back out")
    assert got == ["map-in", "map-out"], got
    rig.settle(0.8)
    _clear(rig)
    rig.ipc("fuelmap", "close")
    rig.wait_probe("FuelMap.open", False, 5)
    _expect(rig, ["map-in"], "the map in")


def check_keyboard_dragged(rig):
    """The on-screen keyboard slides under its header's drag, and stops
    with the hand or as it is put away under it."""
    _ready(rig)
    top = "Osk.window.contentItem"
    try:
        rig.ipc("osk", "open")
        rig.wait_probe("Osk.shown && Osk.window.visible", True, 5)
        _expect(rig, ["glitch"], "the keyboard up")
        x, y = rig.spot("text", "Manual input", top)
        rig.move(x, y)
        rig.pointer.press()
        rig.pointer.glide(x + 60, y - 120, steps=10)
        rig.wait_probe(LOG + ".said", ["loop osk-drag"], 5)
        rig.pointer.release()
        rig.wait_probe(LOG + ".said", ["loop osk-drag", "stop osk-drag"], 5)
        rig.settle(0.3)
        _clear(rig)
        x, y = rig.spot("text", "Manual input", top)
        rig.move(x, y)
        rig.pointer.press()
        rig.pointer.glide(x - 60, y + 40, steps=10)
        rig.wait_probe(LOG + ".said", ["loop osk-drag"], 5)
        rig.ipc("osk", "close")
        rig.settle(0.5)
        assert _said(rig, True).count("stop osk-drag") == 1, _said(rig, True)
        _expect(rig, ["loop osk-drag", "drawer-in"], "put away under the hand", 0)
    finally:
        rig.pointer.release()
        rig.ipc("osk", "close")


def check_new_wallpaper(rig):
    """A wallpaper hung sounds once as it fades in; the same again, not."""
    _ready(rig)
    rig.ipc("wallpaper", "colour", "#203040")
    _expect(rig, ["wallpaper-set"], "a new colour")
    rig.ipc("wallpaper", "colour", "#203040")
    _expect(rig, [], "the same one")
    rig.ipc("wallpaper", "colour", "#304050")
    _expect(rig, ["wallpaper-set"], "another")


def check_small_presses(rig):
    """The lamps' right clicks, a tool rack's key and a menu's row: what
    was pressed and moved with no sound."""
    _ready(rig)
    was = rig.probe("Notifs.silenced")
    x, y = rig.spot("icon", "notifications_off" if was else "notifications")
    rig.click(x, y, button="right")
    rig.wait_probe("Notifs.silenced", not was, 5)
    rig.settle(0.4)
    want = "lever-on" if was else "lever-off"
    assert want in _said(rig), "the lamp's switch: %r" % _said(rig)
    rig.click(x, y, button="right")
    rig.wait_probe("Notifs.silenced", was, 5)
    w, h = rig.size
    rig.move(w // 2, h // 2)
    rig.settle(0.8)
    rig.ipc("tools", "toggle")
    rig.wait_plate("tools")
    rig.settle(0.6)
    _clear(rig)
    try:
        at = rig.spot("text", "CLIPBOARD") or rig.spot("text", "Clipboard")
        rig.click(*at)
        rig.wait_probe(WIN + ".panels.tools.page", "clipboard", 5)
        _expect(rig, ["key-down", "key-up"], "a key of the tool rack", 0.4)
    finally:
        rig.ipc("tools", "toggle")
    rig.probe("(() => { root.make(%s); return true; })()" % json.dumps(
        "import QtQuick\nimport qs.components\nPlateMenu { objectName: 'someMenu'; visible: false; items: [{ label: 'one' }] }"))
    rig.settle(0.6)
    _clear(rig)
    rig.probe("(() => { root.made.find(o => o.objectName === 'someMenu').take(0); return true; })()")
    _expect(rig, ["key-down"], "a menu's row", 0.2)


def check_without_the_users_sounds(rig):
    """With no folder of the user's own, what has a name of its own there
    is heard as a bundled sound, and nothing is left looping."""
    _ready(rig)
    folder = rig.read_config()["sounds"]["directory"]
    rig.write_config({"sounds": {"directory": ""}})
    try:
        rig.wait_probe("Sounds.standing('bar-out')", "bundled", 10)
        rig.ipc("fuelmap", "open")
        rig.wait_probe("FuelMap.open", True, 5)
        _expect(rig, ["panel-out"], "the map out")
        rig.ipc("fuelmap", "close")
        rig.wait_probe("FuelMap.open", False, 5)
        _expect(rig, ["panel-in"], "the map in")
        rig.probe("(() => { Sounds.carry('osk-drag', 1); Sounds.putDown('osk-drag'); return true; })()")
        _expect(rig, ["lift", "drop"], "a thing carried", 0)
        rig.probe("(() => { Sounds.play(''); Sounds.lead(''); return true; })()")
        _expect(rig, [], "no name", 0)
        assert rig.probe("Sounds.strokesQuietUntil < Date.now()"), "nothing was heard, and the strokes are hushed"
    finally:
        rig.write_config({"sounds": {"directory": folder}})


@on_rig(group="sounds-lock", config={"lock": {"fingerprint": False, "face": False}})
def check_board_wakes(rig):
    """The lock's board coming back up on the shut doors as the machine
    wakes. (A locked rig: no key is ever sent to it.)"""
    _ready(rig)
    rig.ipc("lock", "lock")
    rig.wait_for(lambda: rig.ipc("lock", "isLocked") == "true", 10, what="the lock")
    _expect(rig, ["door-close"], "the doors", 1.5)
    rig.probe("(() => { root.lock.item.sleeping = true; return true; })()")
    rig.settle(0.5)
    _clear(rig)
    rig.probe("(() => { root.lock.item.sleeping = false; return true; })()")
    _expect(rig, ["board-wake"], "awake again", 0.5)
