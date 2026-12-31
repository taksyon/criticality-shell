# tools/rig/checks/check_sounds.py
"""Which sound each thing makes, one check to a family of them: the bar's
strokes, the frame folding away, the bar in the hand, a popout handed on, a
hold let go, the fuel map, the on-screen keyboard dragged, the SCRAM guard,
a new wallpaper, the lock's board on waking, and the small presses of the
frame, the launcher and the app windows. A rig has no sound, so what is
read is the names that reach the sound boards (Sounds.asked), with a folder
of sounds that holds every name only a user can supply. One action asks for
one sound, and a loop is always stopped."""

import json
import os
import re
import shutil
import sys
import threading
import wave

from rig import REPO, on_rig

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_picker as picker  # noqa: E402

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


def _at(rig, x, y, wait=1):
    """The pointer brought to rest there, and what it set off on its way
    (a panel out for the hover) over and forgotten."""
    rig.move(x, y)
    rig.settle(wait)
    _clear(rig)


def check_small_presses(rig):
    """The lamps' right clicks, a tool rack's key, a menu's row and a notice
    swiped away: what was pressed and moved with no sound. Each has one
    sound and no other, whatever it brings with it: the bell's lever
    speaks for the toast that says the notifications are held."""
    _ready(rig)
    w, h = rig.size
    was = rig.probe("Notifs.silenced")
    _at(rig, *rig.spot("icon", "notifications_off" if was else "notifications"))
    for now in (not was, was):
        rig.click(button="right")
        rig.wait_probe("Notifs.silenced", now, 5)
        rig.wait_probe("Toasts.toasts.some(t => t.title === '%s')" % ("Silenced" if now else "Notifications on"), True, 5)
        _expect(rig, ["lever-off" if now else "lever-on"], "the bell lamp's switch", 0.4)
    # (two lamps, so that the panel under the pointer stays for the other)
    for key in ("rigged", "spare"):
        rig.ipc("lamps", "set", key, "bolt", "ok", "a lamp of a script's")
    try:
        _at(rig, *rig.at_rest(lambda: rig.spot("icon", "bolt"), what="the script's lamp"))
        rig.click(button="right")
        rig.wait_probe("Lamps.lamps.length", 1, 5)
        _expect(rig, ["dismiss"], "a script's lamp put out", 0.4)
    finally:
        rig.ipc("lamps", "clear", "rigged")
        rig.ipc("lamps", "clear", "spare")
    rig.notify("Swiped", "away")
    rig.wait_probe("Notifs.list.length > 0", True, 5)
    rig.ipc("bar", "open", "notifs")
    rig.wait_plate("notifs")
    rig.settle(0.6)
    try:
        _at(rig, *rig.wait_for(lambda: rig.spot("text", "Swiped", top=WIN + ".panels.popouts"), 5, what="the notice"))
        rig.wheel(-12, horizontal=True)
        rig.wait_probe("Notifs.list.length", 0, 5)
        _expect(rig, ["dismiss"], "a notice swiped away", 0.4)
    finally:
        rig.ipc("bar", "close")
    rig.move(w // 2, h // 2)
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
        # (not toggled: on a page of its own that is the way back to the rack)
        rig.ipc("tools", "close")
    rig.probe("(() => { root.make(%s); return true; })()" % json.dumps(
        "import QtQuick\nimport qs.components\nPlateMenu { objectName: 'someMenu'; visible: false; items: [{ label: 'one' }] }"))
    rig.settle(0.6)
    _clear(rig)
    rig.probe("(() => { root.made.find(o => o.objectName === 'someMenu').take(0); return true; })()")
    _expect(rig, ["key-down"], "a menu's row", 0.2)


def check_launcher_presses(rig):
    """The launcher's own: a command's row, the colour wheel taken hold of,
    a user name copied (its toast says nothing of its own over the row's
    click), the plate's edge taken hold of, and the slot clicked to keep a
    launcher that a hover brought up."""
    _ready(rig)
    w, h = rig.size
    top = WIN + ".panels.launcher"
    try:
        rig.ipc("launcher", "command", ":")
        rig.wait_plate("launcher")
        rig.settle(0.8)
        _at(rig, *rig.wait_for(lambda: rig.spot("text", ":scheme", top=top) or rig.spot("text", "scheme", top=top), 5, what="a command's row"), wait=0.4)
        rig.click()
        rig.wait_for(lambda: rig.spot("text", "COLOUR SCHEMES", top=top), 5, what="the schemes")
        _expect(rig, ["key-down"], "a command's row", 0.4)
        rig.ipc("launcher", "command", ":wallpaper colour")
        x, y = rig.wait_for(lambda: rig.spot("interactive", True, top=top), 5, what="the colour wheel")
        _at(rig, x + 40, y, 0.5)
        rig.click()
        _expect(rig, ["tick"], "the colour wheel", 0.4)
        # the rig has no password manager: one entry, as if read from one
        # (a user name is copied without asking it)
        rig.ipc("launcher", "command", ":pass")
        rig.probe("(() => { Vault.manager = 'pass'; Vault.probed = Vault.loaded = true;"
                  " Vault.entries = [{ id: 'a', name: 'an entry', user: 'somebody', folder: '' }]; return true; })()")
        rig.click(*rig.wait_for(lambda: rig.spot("objectName", "launcherLine", top=top), 5, what="the launcher's line"))
        rig.settle(0.4)
        _clear(rig)
        rig.key("shift+Return")
        rig.wait_probe("Toasts.toasts.some(t => t.title === 'User name copied')", True, 5)
        _expect(rig, ["key-down", "launcher-in"], "a user name copied, and the launcher away")
        _at(rig, w // 2, h - 2, 0.4)
        rig.probe("(() => { %s.peek(); return true; })()" % top)
        rig.wait_plate("launcher")
        _expect(rig, ["launcher-out"], "up on a hover")
        rig.click()
        rig.wait_probe(top + ".pinned", True, 5)
        _expect(rig, ["tick"], "kept up by a click", 0.4)
        grip = rig.probe("(g => (p => [p.x, p.y])(g.mapToItem(null, g.width - 2, g.height / 2)))"
                         "(Array.from(%s.children).find(c => c.entry !== undefined && c.plate === %s))" % (top, top))
        _at(rig, *grip, wait=0.4)
        rig.pointer.press()
        rig.pointer.release()
        _expect(rig, ["tick"], "the plate's edge taken hold of", 0.4)
    finally:
        rig.pointer.release()
        rig.ipc("launcher", "close")
        rig.probe("(() => { Vault.manager = ''; Vault.probed = false; return true; })()")
        rig.move(w // 2, h // 2)


def _rect(rig, title):
    return rig.wait_for(lambda: [w["rect"] for w in rig.windows() if w["title"] == title][0], 10, what="the window " + title)


def _spot(rig, title, key, value, top):
    """The middle of something in an app's window, on the screen."""
    at = rig.wait_for(lambda: rig.spot(key, value, top=top), 5, what=str(value))
    x, y = _rect(rig, title)[:2]
    return x + at[0], y + at[1]


def _held_ctrl(rig, act):
    held = threading.Thread(target=rig._wtype, args=(["-M", "ctrl", "-s", "600", "-m", "ctrl"],))
    held.start()
    rig.settle(0.3)
    act()
    held.join()


def _folder(rig):
    """A few files to press on: ~/pressed."""
    d = os.path.join(rig.home, "pressed")
    os.makedirs(os.path.join(d, "within"), exist_ok=True)
    for name, middle in (("one.txt", ""), ("two.txt", "b\n")):
        with open(os.path.join(d, name), "w") as f:
            f.write("a\n" * 200 + middle + "a\n" * 200)
    with wave.open(os.path.join(d, "tone.wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(8000)
        w.writeframes(bytes(2 * 8000 * 20))
    return d


def check_files_presses(rig):
    """Fuel handling: a click on a row is not heard, plain or with Ctrl; what
    it opens is, once it did open: a folder and a file by a double click, a
    folder from the path. A folder that can't be read is not. And the sample
    deck's tape."""
    _ready(rig)
    d = _folder(rig)
    pane, title = "Files.pane", "Fuel handling"
    try:
        rig.ipc("files", "open", d)
        rig.wait_probe(pane + " !== null && Files.windowOpen", True, 8)
        rig.settle(0.7)
        two = _spot(rig, title, "text", "two.txt", pane + ".here")
        rig.click(*two)
        _expect(rig, [], "a file's row", 0.5)
        _held_ctrl(rig, lambda: rig.click(*two))
        assert rig.probe(pane + ".here.nChosen") == 1, "Ctrl and a click did not mark the row"
        _expect(rig, [], "the row under the cursor marked", 0.4)
        tone = _spot(rig, title, "text", "tone.wav", pane + ".here")
        rig.click(*tone)
        rig.wait_probe(pane + ".deck.duration > 0", True, 8)
        _expect(rig, [], "a sound's row", 0.4)
        # the tape: over the deck's keys, under the file's name
        x, y = _rect(rig, title)[:2]
        at = rig.probe("(t => (p => [p.x, p.y])(t.mapToItem(null, t.width / 2, t.height / 2)))"
                       "(Array.from(%s.deck.children).find(c => c.visible && Math.abs(c.height - Tokens.t(10)) < 1 && c.width > c.height * 4))" % pane)
        rig.click(x + at[0], y + at[1])
        _expect(rig, ["tape-seek"], "the tape", 0.4)
        within = _spot(rig, title, "text", "within", pane + ".here")
        rig.click(*within)
        rig.click(*within)
        rig.wait_probe(pane + ".here.path", os.path.join(d, "within"), 5)
        _expect(rig, ["open-folder"], "a folder opened by a double click")
        rig.probe(pane + ".here.go(%s, false, '')" % json.dumps(d))
        _expect(rig, [], "a folder nobody clicked")
        rig.click(*_spot(rig, title, "text", "~", pane + ".here"))
        rig.wait_probe(pane + ".here.path", rig.home, 5)
        _expect(rig, ["open-folder"], "a folder of the path")
        rig.probe(pane + ".here.go(%s, false, '')" % json.dumps(d))
        rig.wait_probe(pane + ".here.model.status", "ready", 5)
        rig.settle(0.5)
        two = _spot(rig, title, "text", "two.txt", pane + ".here")
        rig.click(*two)
        rig.click(*two)
        rig.wait_for(lambda: rig.stub_calls("xdg-open"), 5, what="the file handed over")
        _expect(rig, ["open-file"], "a file opened by a double click")
        os.chmod(os.path.join(d, "within"), 0)
        within = _spot(rig, title, "text", "within", pane + ".here")
        rig.click(*within)
        rig.click(*within)
        rig.wait_probe(pane + ".here.model.status", "denied", 5)
        _expect(rig, [], "a folder that can't be read")
    finally:
        os.chmod(os.path.join(d, "within"), 0o755)
        rig.ipc("files", "close")


def check_picker_presses(rig):
    """The file picker on the file manager's rows: a click that marks a row
    is not heard; a double click is, once the folder is on show or the file
    handed over; the key that takes a file has its own click and no more."""
    _ready(rig)
    d = picker.folder(rig)
    asker = picker.Asker(rig)
    asker.ask(caller="pressed", folder=d)
    _clear(rig)
    here = rig.probe(picker.PANE + ".currentPath")
    assert here and rig.probe(picker.PANE + ".nChosen") == 0, here
    at = picker.row(rig, here)
    rig.click(*at)
    assert rig.probe(picker.PANE + ".chosen") == {here: True}
    _expect(rig, [], "the row under the cursor marked", 0.5)
    rig.click(*picker.row(rig, os.path.join(d, "note.txt")))
    _expect(rig, [], "another row", 0.5)
    picker.press(rig, "pickerAccept")
    assert asker.answer(1)["path"] == os.path.join(d, "note.txt")
    _expect(rig, ["key-down"], "the key that takes it")
    asker.ask(caller="pressed", folder=d)
    _clear(rig)
    at = picker.row(rig, os.path.join(d, "sub"))
    rig.click(*at)
    rig.click(*at)
    rig.wait_probe(picker.PANE + ".path", os.path.join(d, "sub"), 5)
    _expect(rig, ["open-folder"], "a folder opened by a double click")
    rig.probe(picker.PANE + ".goBack()")
    rig.wait_probe(picker.PANE + ".path", d, 5)
    rig.settle(0.5)
    _clear(rig)
    at = picker.row(rig, os.path.join(d, "note.txt"))
    rig.click(*at)
    rig.click(*at)
    assert asker.answer(2)["path"] == os.path.join(d, "note.txt")
    _expect(rig, ["open-file"], "a file taken by a double click")


def check_editor_presses(rig):
    """The editor's file tree: a row, the row marked with Ctrl, a file
    opened by a double click on the row, the splitter beside it, and the
    tree brought back by its keys (there already, they say nothing)."""
    _ready(rig)
    d = _folder(rig)
    pane, title = "Procedures.pane", "Procedures"
    tree = "root.find(%s, 'singleClick', false)" % pane
    try:
        rig.ipc("editor", "open", os.path.join(d, "one.txt"))
        rig.wait_probe("%s !== null && !!%s.buffer" % (pane, pane), True, 10)
        _rect(rig, title)
        rig.settle(0.7)
        two = _spot(rig, title, "text", "two.txt", pane)
        _clear(rig)
        rig.click(*two)
        _expect(rig, ["tick"], "a row of the tree", 0.5)
        _held_ctrl(rig, lambda: rig.click(*two))
        _expect(rig, ["tick"], "the row under the cursor marked", 0.5)
        rig.click(*two)
        rig.click(*two)
        rig.wait_probe(pane + ".buffer.path", os.path.join(d, "two.txt"), 5)
        _expect(rig, ["tick"], "a file opened from the tree", 0.5)
        x, y = _rect(rig, title)[:2]
        at = rig.probe("(t => (p => [p.x, p.y])(t.mapToItem(null, t.width + Tokens.t(5), t.height / 2)))(%s)" % tree)
        rig.click(x + at[0], y + at[1])
        _expect(rig, ["tick"], "the splitter taken hold of", 0.4)
        rig.key("ctrl+shift+e")
        _expect(rig, [], "the tree's keys, the tree there", 0.4)
        rig.probe("(() => { %s.treeShown = false; return true; })()" % pane)
        _expect(rig, ["tree-in"], "the tree put away", 0.4)
        rig.key("ctrl+shift+e")
        rig.wait_probe(pane + ".treeShown", True, 5)
        _expect(rig, ["tree-out"], "the tree back by its keys", 0.4)
        for want in ("tree-in", "tree-out"):
            rig.probe("(%s.toggleTree(), true)" % pane)
            _expect(rig, [want], "the tree's column", 0.4)
        for want in ("open-folder", "tick"):
            rig.probe("(%s.toggleDir(%s), true)" % (tree, json.dumps(os.path.join(d, "within"))))
            _expect(rig, [want], "a folder unfolded and folded", 0.3)
        for want in ("faults-out", "faults-in"):
            rig.probe("(p => { p.faultsShown = !p.faultsShown; return true; })(%s)" % pane)
            _expect(rig, [want], "the list of faults", 0.4)
        for want in ("dock-out", "dock-in"):
            rig.probe("(%s.toggleVty(), true)" % pane)
            _expect(rig, [want], "the terminal at the foot", 0.6)
        # the last session coming back is nobody's doing
        rig.probe("(p => { p.restored = false; p.toggleTree(); p.toggleVty(); p.toggleVty(); p.toggleTree(); p.restored = true; return true; })(%s)" % pane)
        _expect(rig, [], "a session coming back", 0.5)
    finally:
        rig.ipc("editor", "close")


def check_windows_presses(rig):
    """A press each in three more windows: the strip of changes beside a
    diff, a double click on the grapher's paper, which puts it back as it
    was, and the wheel over the calendar's month."""
    _ready(rig)
    d = _folder(rig)
    try:
        rig.ipc("diff", "open", os.path.join(d, "one.txt"), os.path.join(d, "two.txt"))
        rig.wait_probe("ChannelCheck.model.status", "ready", 10)
        x, y = _rect(rig, "Channel check")[:2]
        rig.settle(0.7)
        _clear(rig)
        at = rig.probe("(s => (p => [p.x, p.y])(s.mapToItem(null, s.width / 2, s.height / 2)))"
                       "((v => Array.from(v.parent.children).find(c => c !== v && c.height === v.height && c.width < 40 && c.x > v.x))"
                       "(root.find(Windows.keeper('diff').window.contentItem, 'objectName', 'diffRows')))")
        rig.click(x + at[0], y + at[1])
        _expect(rig, ["tick"], "the strip beside a diff", 0.4)
    finally:
        rig.ipc("diff", "close")
    try:
        rig.ipc("grapher", "open")
        paper = _spot(rig, "Graphing calculator", "objectName", "plotPaper", "Windows.keeper('grapher').window.contentItem")
        rig.settle(0.7)
        _clear(rig)
        rig.click(*paper)
        rig.click(*paper)
        _expect(rig, ["reset"], "the grapher's paper put back", 0.4)
    finally:
        rig.ipc("grapher", "close")
    try:
        rig.ipc("calendar", "open")
        rig.wait_probe("Agenda.pane !== null", True, 10)
        day = _spot(rig, "Shift calendar", "text", "15", "Agenda.pane")
        rig.settle(0.7)
        # (Qt takes a virtual pointer's wheel for no mouse's: let it in)
        rig.probe("(() => { const seek = i => { for (const o of [...i.resources, ...i.children]) { if (o.owed !== undefined && o.acceptedDevices !== undefined) return o;"
                  " const f = o.children ? seek(o) : null; if (f) return f; } return null; }; seek(Agenda.pane).acceptedDevices = PointerDevice.AllDevices; return true; })()")
        month = rig.probe("Agenda.pane.month")
        rig.move(*day)
        _clear(rig)
        rig.wheel(1)
        rig.wait_probe("Agenda.pane.month !== %d" % month, True, 5)
        _expect(rig, ["tick"], "a month on by the wheel", 0.4)
    finally:
        rig.ipc("calendar", "close")


def check_chips(rig):
    """A chip (components/ChipKey.qml) has the hand and lights its rim
    under the pointer, and a press on it plays its one sound and does its
    work: a priority in the journal (a tick), a repository in the git
    console (a tab, as it goes somewhere)."""
    _ready(rig)
    chip = "root.find(%s, 'text', %s)"
    try:
        rig.ipc("journal", "open")
        rig.wait_probe("Journal.pane !== null", True, 10)
        name = rig.probe("Journal.pane.names[3]")
        it = chip % ("Journal.pane", json.dumps(name))
        at = _spot(rig, "Sequence of events", "text", name, "Journal.pane")
        rig.probe("(() => { Journal.lines.priority = 6; return true; })()")
        rig.settle(0.7)
        rest = rig.probe("[%s.hovered, String(%s.borderColor)]" % (it, it))
        assert rest[0] is False and rig.probe(it + ".on") is True, rest
        rig.move(*at)
        rig.wait_probe(it + ".hovered", True, 5)
        assert rig.probe("String(%s.borderColor)" % it) != rest[1], "nothing lit under the pointer: %s" % rest
        assert rig.probe("%s.cursorShape === Qt.PointingHandCursor" % it), "no hand over a chip"
        _clear(rig)
        rig.click(*at)
        rig.wait_probe("Journal.lines.priority", 3, 5)
        _expect(rig, ["tick"], "a priority in the journal", 0.4)
        assert rig.probe("[3, 4].map(i => root.find(Journal.pane, 'text', Journal.pane.names[i]).on)") == [True, False]
    finally:
        rig.ipc("journal", "close")
    try:
        rig.ipc("gitconsole", "open", rig.home)
        rig.wait_probe("GitConsole.pane !== null", True, 10)
        rig.probe("(() => { GitConsole.recent = ['/nowhere/turbine']; return true; })()")
        at = _spot(rig, "Configuration control", "text", "turbine", "GitConsole.pane")
        rig.settle(0.7)
        rig.move(*at)
        _clear(rig)
        rig.click(*at)
        _expect(rig, ["tab"], "a repository in the git console", 0.4)
    finally:
        rig.probe("(() => { GitConsole.recent = []; return true; })()")
        rig.ipc("gitconsole", "close")


def check_trays_and_sheets(rig):
    """What folds out of a plate or comes up over a window is heard going
    out and back, once: the calculator's f(x) keys, an alarm's report
    (another one in its place is a tick), the dashboard's terminal (as its
    tray goes, not as the plate does), the rack turned from its grid to its
    list, the shift log's archive, and the shutter put away with nothing
    taken. (The audio panel's devices: check_audio_panel.py.)"""
    _ready(rig)
    plate = WIN + ".panels."
    try:
        rig.ipc("calc", "open")
        rig.wait_plate("calc")
        rig.settle(0.5)
        _clear(rig)
        for want in ("bank-out", "bank-in"):
            rig.probe("(c => { c.extended = !c.extended; return true; })(%scalc)" % plate)
            _expect(rig, [want], "the f(x) keys", 0.4)
    finally:
        rig.ipc("calc", "close")
        rig.wait_plate("calc", out=False)
    try:
        rig.ipc("apps", "open")
        rig.wait_plate("apps")
        rig.settle(0.5)
        was = rig.probe("RackState.view")
        for view in (("grid", "list") if was == "list" else ("list", "grid")):
            _clear(rig)
            rig.probe("RackState.setView('%s')" % view)
            _expect(rig, ["rack-" + view], "the rack turned to its " + view, 0.4)
    finally:
        rig.ipc("apps", "close")
        rig.wait_plate("apps", out=False)
    try:
        rig.ipc("bar", "open", "alarms")
        rig.wait_plate("alarms")
        rig.settle(0.6)
        _clear(rig)
        for to, want in (("Alarms.tiles[0]", "tray-out"), ("Alarms.tiles[1]", "tick"), ("null", "tray-in")):
            rig.probe("(p => { p.selected = %s; return true; })(root.find(%spopouts, 'reporting', %s))" % (to, plate, "false" if want == "tray-out" else "true"))
            _expect(rig, [want], "an alarm's report, %s" % to, 0.4)
    finally:
        rig.ipc("bar", "close")
    rig.settle(0.8)
    _clear(rig)
    dash = plate + "dashboard"
    try:
        rig.probe("(%s.openTerm(), true)" % dash)
        assert _said(rig) == ["drop"], "the terminal's tray is heard before it goes: %s" % _said(rig)
        rig.wait_probe(dash + ".trayShown > 0", True, 5)
        _expect(rig, ["drop", "tray-out"], "the terminal down with the plate", 0.5)
        rig.probe("(%s.closeTerm(), true)" % dash)
        _expect(rig, ["tray-in"], "the terminal's tray back", 0.5)
    finally:
        rig.ipc("dashboard", "close")
    rig.settle(0.8)
    _clear(rig)
    try:
        rig.ipc("shiftlog", "archive")
        rig.wait_probe("ShiftArchive.up", True, 5)
        _expect(rig, ["archive-out"], "the archive over the log")
        rig.ipc("shiftlog", "archive")
        _expect(rig, [], "the archive, up already", 0.3)
    finally:
        rig.probe("(() => { ShiftArchive.up = false; return true; })()")
        rig.ipc("shiftlog", "close")
    rig.settle(0.5)
    _clear(rig)
    for _ in range(2):
        rig.probe("(root.shutter.toggle('preview', ''), true)")
        rig.settle(0.4)
    _expect(rig, ["freeze", "dismiss"], "the shutter put away by its own shortcut", 0.2)


def check_settings_panels_run(rig):
    """The settings window's side panels run out and back on a servo: heard
    once for the two of them, and not as the window opens or closes."""
    _ready(rig)
    win = "Windows.keeper('settings').window"
    key = "root.find(%s.contentItem, 'objectName', 'settingsPanelsKey')" % win
    trays = "['settingsTabTray', 'settingsInfoTray'].map(n => root.find(%s.contentItem, 'objectName', n).slid)" % win
    try:
        rig.ipc("settings", "open")
        rig.wait_probe("!!(%s && %s)" % (win, key), True, 15)
        rig.wait_probe(win + ".backingWindowVisible", True, 10)
        rig.settle(0.7)
        assert not [s for s in _said(rig) if s.startswith("settings-panels-")], "a panel heard as the window opened: %s" % _said(rig)
        for want, out in (("settings-panels-out", 1), ("settings-panels-in", 0)):
            _clear(rig)
            rig.probe("(%s.clicked(), true)" % key)
            rig.wait_probe(trays, [out, out], 5)
            _expect(rig, [want], "both panels, %s" % want, 0.3)
    finally:
        rig.ipc("settings", "close")
    rig.settle(0.5)
    assert not [s for s in _said(rig) if s.startswith("settings-panels-")], "a panel heard as the window closed: %s" % _said(rig)


def check_the_checklists_discrepancy_box(rig):
    """The box a discrepancy is written in on the checklist is heard once
    as it slides out under its item and once as it goes, whether it kept
    anything or not."""
    _ready(rig)
    plate = "root.panel('checklist', '')"
    rig.ipc("checklist", "clearAll")
    ident = rig.ipc("checklist", "add", "heard", "")
    try:
        rig.ipc("checklist", "open")
        rig.wait_probe(plate + ".reveal >= 1", True)
        rig.settle(0.5)
        _clear(rig)
        rig.probe("(%s.beginNote('%s'), true)" % (plate, ident))
        _expect(rig, ["checklist-note-out"], "the box out", 0.5)
        rig.probe("(p => (p.noteDraft = 'kept', p.endNote(true), true))(%s)" % plate)
        _expect(rig, ["checklist-note-in"], "the box away, kept", 0.5)
        assert rig.probe("Checklist.items[0].discrepancy") == "kept"
        rig.probe("(%s.beginNote('%s'), true)" % (plate, ident))
        _expect(rig, ["checklist-note-out"], "the box out again", 0.5)
        rig.probe("(%s.endNote(false), true)" % plate)
        _expect(rig, ["checklist-note-in"], "the box away, nothing kept", 0.5)
    finally:
        rig.ipc("checklist", "clearAll")
        rig.ipc("checklist", "close")
        rig.wait_probe(plate + ".reveal === 0", True)
        rig.settle(0.5)
        _clear(rig)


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
    # locked again while the doors open: they are heard shutting
    rig.probe("(l => { l.unsealing = true; l.seal(); return true; })(root.lock.item)")
    rig.settle(0.3)
    assert _said(rig, stops=True) == ["stop door-open", "door-close"], _said(rig, stops=True)
