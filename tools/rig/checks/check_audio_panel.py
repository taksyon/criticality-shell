# tools/rig/checks/check_audio_panel.py
"""The audio panel (modules/popouts/AudioPanel.qml): its SHELL SOUNDS
switch, and the plates of devices. A click on the switch turns the shell's
own sounds off, and another on again, by writing sounds.enabled to
shell.json with every other key as it was; on again, the lever is played
once the setting is back; the switch follows the file when it is changed
elsewhere. (The rig has no sound: that the lever is heard out before the
shell falls silent is not tested here.) The devices to pick from are on two
plates, brought out by the chevron under each level meter, one at a time;
the devices are null ones of a PipeWire of the rig's own."""

import json
import os
import re
import shutil
import subprocess
import sys

from rig import Skip, on_rig

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_deck_volume as deck  # noqa: E402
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

        said = _pipewire(rig)
        _default(said, "sink", "out-a")
        _default(said, "source", "mic-a")
        rig.restart_shell()
        rig.wait_probe("[Audio.ready, Audio.sinks.length, Audio.sources.length, !!Audio.source]", [True, 3, 2, True], 15)
        sounds._ready(rig)
        mark = rig.mark()
        rig.ipc("bar", "open", "audio")
        rig.wait_plate("audio")
        out_y, in_y = _middle(rig, "objectName", "audioOutputs"), _middle(rig, "objectName", "audioInputs")
        order = [_middle(rig, "text", "OUTPUT"), out_y, _middle(rig, "text", "INPUT"), in_y, _middle(rig, "text", "SHELL SOUNDS")]
        assert order == sorted(order), "the chevrons are not each under its own channel: %r" % order
        assert not any(_on_show(rig, "OUTPUT DEVICE", "INPUT DEVICE", outs[1], ins[1])), "devices on show before they are asked for"
        popouts = sounds.WIN + ".panels.popouts"
        narrow = rig.probe(popouts + ".contentWidth")
        sounds._clear(rig)

        # the outputs
        rig.click(*rig.spot("objectName", "audioOutputs"))
        heading = _middle(rig, "text", "OUTPUT DEVICE")
        assert abs(heading - _middle(rig, "objectName", "audioOutputs")) <= 2, "the plate is not level with its chevron"
        assert all(_on_show(rig, *outs[1:])) and not any(_on_show(rig, "INPUT DEVICE", ins[1])), "not the outputs, and only those"
        sounds._expect(rig, ["tray-out"], "the outputs out")
        wide = rig.probe(popouts + ".contentWidth")
        assert wide > narrow + 200, (narrow, wide)

        # the inputs in their place, the drawer as wide all the while
        rig.click(*rig.spot("objectName", "audioInputs"))
        widths = [rig.probe(popouts + ".contentWidth") for _ in range(5)]
        heading = _middle(rig, "text", "INPUT DEVICE")
        assert abs(heading - _middle(rig, "objectName", "audioInputs")) <= 2, "the plate is not level with its chevron"
        rig.wait_for(lambda: not any(_on_show(rig, "OUTPUT DEVICE", outs[1])), 5, what="the outputs to go in")
        assert all(_on_show(rig, ins[1])), "not the inputs"
        assert set(widths) == {wide}, "the drawer's width changed from one plate to the other: %r" % widths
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
