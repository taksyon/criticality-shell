# tools/rig/checks/check_sound_own.py
"""A file of the user's own for one sound (sounds.own): made into a WAV
under the state directory by ffmpeg and played in place of the bundled
sound; a file that can't be read leaves the bundled one and says so; a
name given up goes back to the bundled sound and its WAV goes."""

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
