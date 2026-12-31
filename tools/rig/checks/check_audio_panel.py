# tools/rig/checks/check_audio_panel.py
"""The audio panel (modules/popouts/AudioPanel.qml): its SHELL SOUNDS
switch, and the plates of devices. A click on the switch turns the shell's
own sounds off, and another on again, by writing sounds.enabled to
shell.json with every other key as it was; on again, the lever is played
once the setting is back; the switch follows the file when it is changed
elsewhere. (The rig has no sound: that the lever is heard out before the
shell falls silent is not tested here.) The devices to pick from are on two
plates, brought out by the chevron under each level meter, one at a time,
each as tall as its own list and past the drawer on the side with the room,
whichever edge the bar is on; the devices are null ones of a PipeWire of the
rig's own. And a press on the panel is the panel's: the checklist lying
under it takes none of it."""

import json
import os
import re
import shutil
import subprocess
import sys

from rig import REPO, Skip, on_rig

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_deck_volume as deck  # noqa: E402
import check_plates as plates  # noqa: E402
import check_sounds as sounds  # noqa: E402

RIG = {"group": "audiopanel", "timeout": 120}

SWITCH = "root.find(null, 'objectName', 'shellSoundsSwitch')"
# how often the lever that says "on" has been played (services/Sounds.qml
# keeps what it played)
LEVERS = "Sounds.heard.filter(h => h.name === 'lever-on').reduce((n, h) => n + h.times, 0)"


def _click_switch(rig, want):
    """Click the switch until sounds.enabled is `want` (a click now and
    then does not arrive)."""
    for _ in range(3):
        # (a click that did arrive, with the setting slow to come back in,
        # must not be clicked back)
        if rig.probe("Config.sounds.enabled") is want:
            return
        at = rig.wait_for(lambda: rig.spot("objectName", "shellSoundsSwitch"), 10, what="the SHELL SOUNDS switch")
        rig.click(*at)
        try:
            rig.wait_probe("Config.sounds.enabled", want, 4)
            return
        except Exception:
            pass
    rig.wait_probe("Config.sounds.enabled", want, 1)


def _but_enabled(conf):
    """The file's settings with sounds.enabled left out."""
    rest = {k: (dict(v) if isinstance(v, dict) else v) for k, v in conf.items()}
    rest["sounds"].pop("enabled", None)
    return rest


def check_shell_sounds_switch(rig):
    """The switch is on while sounds.enabled is; clicked it writes false
    and the shell falls silent (Sounds.on), clicked again true; nothing
    else in shell.json changes; and it follows a change of the file."""
    mark = rig.mark()
    rig.write_config({"sounds": {"enabled": True, "volume": 0.5, "source": "shell"}})
    rig.wait_probe("Config.sounds.enabled", True, 15)
    before = rig.read_config()
    rig.ipc("bar", "open", "audio")
    rig.wait_plate("audio")
    try:
        rig.wait_probe(SWITCH + "?.checked", True, 10)
        assert rig.spot("text", "SHELL SOUNDS") is not None, "no SHELL SOUNDS row in the audio panel"
        assert rig.probe("Sounds.on") is True
        rig.wait_probe("Sounds.armed", True, 30)
        rig.settle(0.5)
        _click_switch(rig, False)
        assert rig.probe(SWITCH + "?.checked") is False
        assert rig.probe("Sounds.on") is False, "the shell is not silent"
        after = rig.read_config()
        assert after["sounds"]["enabled"] is False, after["sounds"]
        assert _but_enabled(after) == _but_enabled(before), "the write changed more than sounds.enabled"
        assert list(after) == list(before), "the file's sections changed order"
        assert rig.plates()["current"] == "audio", "the panel went away at the click"
        # on again: the click's own lever is silent (the shell still
        # is), so one is played as the setting comes back in, and only one
        levers = rig.probe(LEVERS)
        _click_switch(rig, True)
        rig.wait_probe(SWITCH + "?.checked", True, 5)
        assert rig.probe("Sounds.on") is True
        rig.wait_probe(LEVERS, levers + 1, 5)
        rig.settle(0.5)
        assert rig.probe(LEVERS) == levers + 1, "the lever was played more than once"
        # off and on again at once (off is written a moment late, and may
        # not be written at all): it ends on
        at = rig.spot("objectName", "shellSoundsSwitch")
        rig.click(*at)
        rig.click(*at)
        rig.settle(0.8)
        assert rig.probe("[Config.sounds.enabled, %s?.checked]" % SWITCH) == [True, True], "off and on at once left it off"
        assert rig.read_config() == before, "off and on again did not leave the file as it was"
        # changed elsewhere (the settings window, an editor): it follows,
        # and plays no lever of its own
        rig.write_config({"sounds": {"enabled": False}})
        rig.wait_probe(SWITCH + "?.checked", False, 15)
        levers = rig.probe(LEVERS)
        rig.write_config({"sounds": {"enabled": True}})
        rig.wait_probe(SWITCH + "?.checked", True, 15)
        rig.settle(0.5)
        assert rig.probe(LEVERS) == levers, "a change made elsewhere played the lever"
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.write_config({"sounds": {"enabled": True}})
        rig.ipc("bar", "close")


# ---- the plates of devices ---------------------------------------------

SINKS = [("out-a", "Built-in speakers"), ("out-b", "HDMI port"), ("out-c", "Headset")]
SOURCES = [("mic-a", "Built-in microphone"), ("mic-b", "Headset microphone")]
NODE = """  { factory = adapter args = { factory.name = support.null-audio-sink node.name = %s
      node.description = "%s" media.class = %s object.linger = true audio.position = [ FL FR ] } }
"""


def _middle(rig, key, value):
    at = rig.wait_for(lambda: rig.at_rest(lambda: rig.spot(key, value)), 10, what="%s on the panel" % value)
    return at[1]


def _on_show(rig, *texts):
    return [rig.spot("text", t) is not None for t in texts]


def _pipewire(rig):
    """The rig's own PipeWire with SINKS and SOURCES. Returns a way to run
    its tools."""
    for name in ("pipewire", "pw-metadata", "pw-cli"):
        if not shutil.which(name):
            raise Skip("no %s here" % name)
    nodes = "".join(NODE % (name, said, kind) for kind, all_ in (("Audio/Sink", SINKS), ("Audio/Source", SOURCES)) for name, said in all_)
    # (the deck's, with these in the place of its one sink)
    conf = re.sub(r"  \{ factory = adapter.*\} \}\n", lambda m: nodes, deck.CONF, flags=re.S)
    assert nodes in conf and "rigsink" not in conf, conf
    path = os.path.join(rig.dir, "pipewire.conf")
    with open(path, "w") as f:
        f.write(conf)
    server = rig.spawn([shutil.which("pipewire"), "-c", path], "pipewire")
    rig.wait_for(lambda: os.path.exists(os.path.join(rig.run_dir, "pipewire-0")), 10, what="the rig's PipeWire", proc=server)

    def said(*args):
        return subprocess.run([shutil.which(args[0]), *args[1:]], env=rig.env(), stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=10).stdout

    rig.wait_for(lambda: all(name in said("pw-cli", "ls", "Node") for name, _ in SINKS + SOURCES), 10, what="the null devices")
    return said


def _default(said, way, name):
    said("pw-metadata", "0", "default.audio." + way, json.dumps({"name": name}), "Spa:String:JSON")


def _devices(rig):
    """The shell with SINKS and SOURCES to pick from, the first of each in
    use (the rig's PipeWire is started once a rig). Returns the way to run
    its tools."""
    if not getattr(rig, "audio_said", None):
        rig.audio_said = _pipewire(rig)
    said = rig.audio_said
    _default(said, "sink", "out-a")
    _default(said, "source", "mic-a")
    if rig.probe("[Audio.ready, Audio.sinks.length, Audio.sources.length, !!Audio.source]") != [True, 3, 2, True]:
        rig.restart_shell()
    rig.wait_probe("[Audio.ready, Audio.sinks.length, Audio.sources.length, !!Audio.source]", [True, 3, 2, True], 15)
    return said


POPOUTS = sounds.WIN + ".panels.popouts"


def _on_screen(rig, item):
    """Where an item of the frame is on the screen: [x, y, w, h]."""
    return rig.probe("(b => (r => [Math.round(r.x), Math.round(r.y), Math.round(r.width), Math.round(r.height)])(b.mapToItem(null, 0, 0, b.width, b.height)))(%s)" % item)


def _tray(rig):
    """The box of the plate of devices that is out, once it is at rest."""
    box = rig.at_rest(lambda: _on_screen(rig, POPOUTS + ".overhangHitbox"))
    assert box[2] > 0 and box[3] > 0, "no tray out past the drawer: %r" % box
    return box


@on_rig(size=(1600, 1000))
def check_devices_come_out_by_their_own_meter(rig):
    """With no devices there is no chevron. With some, each chevron stands
    under its own channel, and brings out a plate that names itself, level
    with it, with those devices on it; the other's takes its place, with
    one sound and the drawer's width as it was; a click picks a device; the
    chevron again puts it away. Inputs with none in use are still there to
    pick from."""
    outs, ins = [d for _, d in SINKS], [d for _, d in SOURCES]
    try:
        rig.ipc("bar", "open", "audio")
        rig.wait_plate("audio")
        rig.wait_for(lambda: rig.spot("text", "SHELL SOUNDS"), 10, what="the panel")
        assert rig.spot("objectName", "audioOutputs") is None and rig.spot("objectName", "audioInputs") is None, "a chevron with no devices behind it"
        rig.ipc("bar", "close")

        said = _devices(rig)
        sounds._ready(rig)
        mark = rig.mark()
        rig.ipc("bar", "open", "audio")
        rig.wait_plate("audio")
        out_y, in_y = _middle(rig, "objectName", "audioOutputs"), _middle(rig, "objectName", "audioInputs")
        order = [_middle(rig, "text", "OUTPUT"), out_y, _middle(rig, "text", "INPUT"), in_y, _middle(rig, "text", "SHELL SOUNDS")]
        assert order == sorted(order), "the chevrons are not each under its own channel: %r" % order
        assert not any(_on_show(rig, "OUTPUT DEVICE", "INPUT DEVICE", outs[1], ins[1])), "devices on show before they are asked for"
        popouts = POPOUTS
        narrow = rig.probe(popouts + ".contentWidth")
        panel = _on_screen(rig, popouts + ".hitbox")
        sounds._clear(rig)

        # the outputs
        rig.click(*rig.spot("objectName", "audioOutputs"))
        heading = _middle(rig, "text", "OUTPUT DEVICE")
        assert abs(heading - _middle(rig, "objectName", "audioOutputs")) <= 2, "the plate is not level with its chevron"
        assert all(_on_show(rig, *outs[1:])) and not any(_on_show(rig, "INPUT DEVICE", ins[1])), "not the outputs, and only those"
        sounds._expect(rig, ["tray-out"], "the outputs out")
        # a plate of its own past the drawer, which keeps its size: as tall
        # as its three devices, not as the panel
        outs_box = _tray(rig)
        assert rig.probe(popouts + ".contentWidth") == narrow, "the drawer grew for its plate of devices"
        assert _on_screen(rig, popouts + ".hitbox") == panel, "the drawer moved or grew for its plate of devices"
        assert outs_box[2] > 200, outs_box
        tall = rig.probe("root.find(null, 'objectName', 'outputPlate').height")
        assert abs(outs_box[3] - tall) <= 1, "the tray is not its plate's height: %r, the plate %r" % (outs_box, tall)
        assert outs_box[3] < panel[3] * 0.7, "the plate of devices is as tall as the panel: %r, the panel %r" % (outs_box, panel)
        rows = [_middle(rig, "text", name) for name in outs]
        assert outs_box[1] < min(rows) and max(rows) < outs_box[1] + outs_box[3], "the devices are not on their plate: %r in %r" % (rows, outs_box)
        # and solid: no press or wheel on it reaches what lies under it
        plates.lay_under(rig)
        came = plates.through(rig, outs_box, across=3, down=3)
        assert not came, "the plate of devices let through: %r" % came
        assert all(_on_show(rig, *outs[1:])), "the presses put the outputs away"
        sounds._clear(rig)

        # the inputs in their place, the drawer as wide all the while
        rig.click(*rig.spot("objectName", "audioInputs"))
        widths = [rig.probe(popouts + ".contentWidth") for _ in range(5)]
        heading = _middle(rig, "text", "INPUT DEVICE")
        ins_box = _tray(rig)
        assert ins_box[3] < outs_box[3], "two inputs on a plate as tall as the three outputs': %r, %r" % (ins_box, outs_box)
        assert abs(heading - _middle(rig, "objectName", "audioInputs")) <= 2, "the plate is not level with its chevron"
        rig.wait_for(lambda: not any(_on_show(rig, "OUTPUT DEVICE", outs[1])), 5, what="the outputs to go in")
        assert all(_on_show(rig, ins[1])), "not the inputs"
        assert set(widths) == {narrow}, "the drawer's width changed from one plate to the other: %r" % widths
        sounds._expect(rig, ["tray-out"], "the inputs in the outputs' place")

        # one picked: asked of PipeWire, and lit once it is the one in use
        # (the rig's has no session manager to follow the wish)
        rig.click(*rig.spot("text", ins[1]))
        rig.wait_for(lambda: "mic-b" in said("pw-metadata", "0", "default.configured.audio.source"), 5, what="the input asked for")
        _default(said, "source", "mic-b")
        rig.wait_probe("Audio.source?.name", "mic-b", 5)
        rig.wait_probe("root.find(null, 'objectName', 'inputPlate').visible", True, 2)

        # and away
        rig.settle(1.5)
        sounds._clear(rig)
        rig.click(*rig.spot("objectName", "audioInputs"))
        rig.wait_for(lambda: not any(_on_show(rig, "INPUT DEVICE", ins[0])), 5, what="the inputs to go in")
        sounds._expect(rig, ["tray-in"], "the inputs away")
        assert rig.probe(popouts + ".contentWidth") == narrow

        # none in use: no channel, the chevron and its plate as before
        said("pw-metadata", "-d", "0", "default.audio.source")
        rig.wait_probe("!!Audio.source", False, 5)
        rig.wait_for(lambda: rig.spot("text", "INPUT") is None, 5, what="the INPUT channel to go")
        rig.click(*rig.at_rest(lambda: rig.spot("objectName", "audioInputs")))
        rig.wait_for(lambda: all(_on_show(rig, "INPUT DEVICE", *ins)), 5, what="the inputs with none in use")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("bar", "close")


# ---- by the side with the room -----------------------------------------

def _entries_at_first():
    """bar.entries as it is with nothing said."""
    with open(os.path.join(REPO, "assets", "shell.default.json")) as f:
        return json.load(f)["bar"]["entries"]


# The lamps at each end of a bar that lies along the top or bottom: the
# audio lamp in the screen's right half, and in its left.
LAMPS_LAST = ["logo", "workspaces", "spacer", "status"]
LAMPS_FIRST = ["status", "spacer", "workspaces", "logo"]


@on_rig(size=(1600, 1000))
def check_devices_leave_by_the_side_with_room(rig):
    """On each edge the bar can be on, the plate of devices comes out past
    the drawer on the side away from the screen's edge, whole and on the
    screen, and both chevrons stand on that side of the panel: to the right
    off a bar down the left and off the left half of one along the top or
    bottom, to the left off a bar down the right and off the right half."""
    _devices(rig)
    was = rig.read_config().get("bar", {})
    mark = rig.mark()
    width = rig.size[0]
    try:
        for side, entries, left in (("left", None, False), ("right", None, True), ("top", LAMPS_LAST, True), ("top", LAMPS_FIRST, False),
                                    ("bottom", LAMPS_LAST, True), ("bottom", LAMPS_FIRST, False)):
            what = "bar %s%s" % (side, "" if entries is None else ", lamps %s" % ("last" if entries is LAMPS_LAST else "first"))
            rig.ipc("bar", "close")
            rig.write_config({"bar": {"side": side, "entries": entries or LAMPS_LAST}})
            rig.wait_probe("Config.bar.side", side, 10)
            rig.settle(0.6)
            rig.ipc("bar", "open", "audio")
            rig.wait_plate("audio")
            rig.wait_probe(POPOUTS + ".trayLeft", left, 5)
            panel = rig.at_rest(lambda: _on_screen(rig, POPOUTS + ".hitbox"))
            middle = panel[0] + panel[2] / 2
            for name in ("audioOutputs", "audioInputs"):
                x = rig.at_rest(lambda: rig.spot("objectName", name))[0]
                assert (x < middle) is left, "%s: the %s chevron is on the wrong side of the panel (%r, the panel %r)" % (what, name, x, panel)
            rig.click(*rig.spot("objectName", "audioOutputs"))
            box = _tray(rig)
            # (along the top or bottom the drawer's box has a gusset past
            # each end of its plate)
            slack = 3 + (0 if entries is None else rig.probe(POPOUTS + ".rounding"))
            if left:
                assert abs(box[0] + box[2] - panel[0]) <= slack, "%s: the plate is not at the drawer's left edge: %r, the drawer %r" % (what, box, panel)
            else:
                assert abs(box[0] - (panel[0] + panel[2])) <= slack, "%s: the plate is not at the drawer's right edge: %r, the drawer %r" % (what, box, panel)
            assert box[0] >= 0 and box[0] + box[2] <= width, "%s: the plate runs off the screen: %r" % (what, box)
            assert box[2] > 200 and box[3] < panel[3] * 0.7, "%s: %r, the panel %r" % (what, box, panel)
            at = rig.spot("text", "OUTPUT DEVICE")
            assert at and box[0] < at[0] < box[0] + box[2] and box[1] < at[1] < box[1] + box[3], "%s: the heading is not on the plate: %r, %r" % (what, at, box)
            # (a device can be picked there: the tray takes the pointer)
            rig.click(*rig.spot("text", SINKS[1][1]))
            rig.wait_for(lambda: "out-b" in rig.audio_said("pw-metadata", "0", "default.configured.audio.sink"), 5, what="%s: the output asked for" % what)
            rig.audio_said("pw-metadata", "-d", "0", "default.configured.audio.sink")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("bar", "close")
        rig.write_config({"bar": {"side": was.get("side", "left"), "entries": was.get("entries", _entries_at_first())}})


# ---- a press on the panel is the panel's --------------------------------

# counts the hands the checklist's plate feels (SlotDrawer's `touched`)
HANDS = """import QtQuick
Connections {
    objectName: "checklistHands"
    property int felt: 0
    function onTouched() { felt++; }
}"""
FELT = "root.made.filter(m => m.objectName === 'checklistHands').map(m => m.felt)[0]"


@on_rig(size=(1600, 1000))
def check_a_press_on_the_panel_is_not_the_checklists(rig):
    """The checklist out along the right frame and the audio panel out
    over it, off a bar along the bottom: a press on the panel's bare parts
    (its words, its rim) where the checklist lies under it is not felt by
    the checklist, ticks no line of it and leaves both out."""
    was = rig.read_config().get("bar", {})
    mark = rig.mark()
    try:
        rig.write_config({"bar": {"side": "bottom", "entries": LAMPS_LAST}})
        rig.wait_probe("Config.bar.side", "bottom", 10)
        rig.ipc("checklist", "clearAll")
        for n in range(10):
            rig.ipc("checklist", "add", "a thing to try, number %d" % n, "")
        rig.ipc("checklist", "open")
        rig.wait_plate("checklist")
        under = rig.at_rest(lambda: _on_screen(rig, plates._plate("checklist") + ".hitbox"))
        if not rig.probe("root.made.some(m => m.objectName === 'checklistHands')"):
            rig.probe("(m => { m.target = %s; return true; })(root.make(%s))" % (plates._plate("checklist"), json.dumps(HANDS)))
        # (the catcher does feel a hand: a press on the checklist itself)
        rig.click(under[0] + under[2] // 2, under[1] + 8)
        rig.wait_for(lambda: rig.probe(FELT) >= 1, 5, what="the checklist to feel a press on it")
        rig.ipc("bar", "open", "audio")
        rig.wait_plate("audio")
        panel = rig.at_rest(lambda: _on_screen(rig, POPOUTS + ".hitbox"))
        assert rig.probe("Stacking.order.slice(-1)[0]") == "popouts", rig.probe("Stacking.order")
        felt, lines = rig.probe(FELT), rig.ipc("checklist", "list")

        def over(x, y):
            return under[0] < x < under[0] + under[2] and under[1] < y < under[1] + under[3]

        # the panel's words and its rim, where the checklist is under them
        spots = [rig.spot("text", t) for t in ("AUDIO", "PIPEWIRE", "SHELL SOUNDS", "OUTPUT", "Keys, drawers, toasts")]
        spots += [(panel[0] + panel[2] - 5, panel[1] + panel[3] * k // 6) for k in range(1, 6)]
        spots = [(round(s[0]), round(s[1])) for s in spots if s and over(*s)]
        assert len(spots) >= 3, "the panel does not lie over the checklist: the panel %r, the checklist %r" % (panel, under)
        for at in spots:
            rig.click(*at)
        rig.settle(0.4)
        assert rig.probe(FELT) == felt, "the checklist felt %d of %d presses on the panel over it" % (rig.probe(FELT) - felt, len(spots))
        assert rig.ipc("checklist", "list") == lines, "a press on the panel changed the checklist"
        got = rig.plates()
        assert got["current"] == "audio" and got["checklist"] is True, got
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("bar", "close")
        rig.ipc("checklist", "close")
        rig.ipc("checklist", "clearAll")
        rig.write_config({"bar": {"side": was.get("side", "left"), "entries": was.get("entries", _entries_at_first())}})
