# tools/rig/checks/check_sound_own.py
"""A file of the user's own for one sound (sounds.own): made into a WAV
under the state directory by ffmpeg and played in place of the bundled
sound; a file that can't be read leaves the bundled one and says so; a
name given up goes back to the bundled sound and its WAV goes. One for
power-on is heard as the shell starts."""

import json
import os
import shutil

from rig import REPO

# A rig of its own: these checks rewrite sounds.own and leave WAVs made
RIG = {"group": "sound-own"}


def _set_own(rig, own):
    """sounds.own exactly this (write_config merges, so cannot take keys
    out)."""
    conf = rig.read_config()
    conf.setdefault("sounds", {})["own"] = own
    tmp = rig.config_path + ".tmp"
    with open(tmp, "w") as f:
        json.dump(conf, f, indent=4)
    os.replace(tmp, rig.config_path)


def check_own_file_stands_for_a_sound(rig):
    """bell.wav copied stands for toast-alarm once made; a missing file
    for ack is unreadable and ack stays bundled; emptied, both go back."""
    mark = rig.mark()
    src = os.path.join(rig.dir, "rig-own-bell.wav")
    shutil.copy(os.path.join(REPO, "assets", "sounds", "bell.wav"), src)
    made = os.path.join(rig.state_dir, "sounds-own", "toast-alarm.wav")
    try:
        assert rig.probe("Sounds.standing('toast-alarm')") == "bundled"
        _set_own(rig, {"toast-alarm": src, "ack": os.path.join(rig.dir, "no-such-sound.ogg")})
        rig.wait_probe("Sounds.standing('toast-alarm')", "own", 20)
        assert os.path.exists(made), made
        rig.wait_probe("Sounds.unreadable", ["ack"], 10)
        assert rig.probe("Sounds.standing('ack')") == "bundled"
        assert rig.probe("Sounds.pick('toast-alarm', 'x')") == "toast-alarm"
        # given up: the bundled sound again, and the WAV made for it gone
        _set_own(rig, {})
        rig.wait_probe("Sounds.standing('toast-alarm')", "bundled", 20)
        rig.wait_for(lambda: not os.path.exists(made), 10, what="the made WAV to go")
        rig.wait_probe("Sounds.unreadable", [], 10)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _set_own(rig, {})
        if os.path.exists(src):
            os.unlink(src)


def check_own_set_to_nothing_leaves_the_sounds(rig):
    """sounds.own written as null by hand (with the WAVs' board in use):
    every sound still has a board to play from, the bundled one."""
    mark = rig.mark()
    src = os.path.join(rig.dir, "rig-own-null.wav")
    shutil.copy(os.path.join(REPO, "assets", "sounds", "bell.wav"), src)
    try:
        _set_own(rig, {"toast-alarm": src})
        rig.wait_probe("Sounds.standing('toast-alarm')", "own", 20)
        _set_own(rig, None)
        rig.wait_probe("Config.sounds.own", None, 10)
        # (a probe that throws is an error at once here, not "not yet")
        assert rig.probe("[Sounds.standing('toast-alarm'), Sounds.pick('ack', 'x')]") == ["bundled", "ack"]
        _set_own(rig, {})
        rig.wait_probe("Config.sounds.own", {}, 10)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _set_own(rig, {})
        if os.path.exists(src):
            os.unlink(src)


def check_own_power_on_is_heard_at_the_start(rig):
    """A file of the user's own for power-on plays as the shell starts: the
    WAV made the last time stands before the converter has run again."""
    src = os.path.join(rig.dir, "rig-own-power.wav")
    shutil.copy(os.path.join(REPO, "assets", "sounds", "bell.wav"), src)
    try:
        assert rig.probe("Sounds.on"), "the rig's sounds are off: nothing to tell by"
        _set_own(rig, {"power-on": src})
        rig.wait_probe("Sounds.standing('power-on')", "own", 20)
        since = rig.probe("Date.now()")
        rig.restart_shell()
        # what the shell noted as it played power-on, this start
        last = "Sounds.heard.filter(h => h.name === 'power-on' && h.at > %d).map(h => h.own)" % since
        rig.wait_for(lambda: len(rig.probe(last)) > 0, 20, what="power-on to be noted")
        assert rig.probe(last) == [True], "power-on at the start was the bundled sound, not the user's file: %s" % rig.probe(last)
    finally:
        _set_own(rig, {})
        rig.wait_probe("Sounds.standing('power-on')", "bundled", 20)
        if os.path.exists(src):
            os.unlink(src)
