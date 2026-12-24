# tools/rig/checks/check_audio_panel.py
"""The audio panel's SHELL SOUNDS switch (modules/popouts/AudioPanel.qml):
a click turns the shell's own sounds off, and another on again, by
writing sounds.enabled to shell.json with every other key as it was; on
again, the lever is played once the setting is back; the switch follows
the file when it is changed elsewhere. (The rig has no sound: that the
lever is heard out before the shell falls silent is not tested here.)"""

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
