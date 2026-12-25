# tools/rig/checks/check_files_deck.py
"""Fuel handling's sample deck (modules/files/FilesDeck.qml): with a sound
under the cursor the foot of the places shows its name, PLAY and where it
is; PLAY plays it (or says why not) and STOP stops it; TRIM opens it in the
sound trimmer, and on a video in the trimmer. On any other file the deck is
away. The rig has no sound: what is checked is the player's state."""

import os
import struct
import wave

RIG = {"group": "files-deck", "timeout": 120}

PANE = "Files.pane"
HERE = PANE + ".here"
DECK = PANE + ".deck"
TITLE = "Fuel handling"


def _rect(rig):
    def read():
        found = [w["rect"] for w in rig.windows() if w["title"] == TITLE]
        return found[0] if found else None

    return rig.wait_for(read, 5, what="the file manager's window")


def _at(rig, value):
    at = rig.wait_for(lambda: rig.spot("objectName", value, top=PANE), 5, what=value)
    rect = _rect(rig)
    return (rect[0] + at[0], rect[1] + at[1])


def _fixtures(rig):
    """A two-second tone, a video's name and a text file in ~/Music/deck."""
    d = os.path.join(rig.home, "Music", "deck")
    os.makedirs(d, exist_ok=True)
    tone = os.path.join(d, "tone.wav")
    with wave.open(tone, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(8000)
        w.writeframes(b"".join(struct.pack("<h", (i % 40 - 20) * 600) for i in range(16000)))
    clip = os.path.join(d, "clip.mp4")
    open(clip, "wb").close()
    note = os.path.join(d, "notes.txt")
    with open(note, "w") as f:
        f.write("not a sound\n")
    return d, tone, clip, note


def _cursor_on(rig, d, path):
    rig.probe("%s.go(%s, false, %s)" % (HERE, _js(d), _js(path)))
    rig.wait_probe(HERE + ".currentPath", path, 8)


def _js(s):
    return "'" + s.replace("\\", "\\\\").replace("'", "\\'") + "'"


def check_deck_plays_and_trims(rig):
    """The deck follows the file under the cursor: none on a text file, a
    sound's name with PLAY on a .wav, TRIM alone on a video. PLAY plays
    (or the readout says why it can't), STOP stops; TRIM opens the sound
    trimmer on the sound and the trimmer on the video."""
    mark = rig.mark()
    d, tone, clip, note = _fixtures(rig)
    rig.ipc("files", "open", d)
    rig.wait_probe(PANE + " !== null && Files.windowOpen", True, 8)
    rect = _rect(rig)
    rig.settle(1.0)
    rig.click(rect[0] + rect[2] // 2, rect[1] + rect[3] * 3 // 4)
    rig.settle(0.3)
    try:
        _cursor_on(rig, d, note)
        assert rig.probe(DECK + ".visible") is False, "the deck shows on a text file"

        _cursor_on(rig, d, tone)
        rig.wait_probe(DECK + ".visible", True, 5)
        assert rig.probe(DECK + ".isSound") is True
        rig.wait_probe("!!%s.player" % DECK, True, 5)
        assert rig.probe(DECK + ".playing") is False, "it plays before PLAY"
        assert rig.probe("root.find(%s, 'objectName', 'filesDeckPlay').visible" % PANE) is True

        rig.click(*_at(rig, "filesDeckPlay"))
        rig.wait_for(lambda: rig.probe("%s.playing || %s.fault !== ''" % (DECK, DECK)), 8, what="PLAY to play or say why not")
        played = rig.probe(DECK + ".playing")
        if played:
            rig.wait_probe("%s.duration > 1500 && %s.position > 0" % (DECK, DECK), True, 8)
            assert rig.probe("root.find(%s, 'objectName', 'filesDeckTime').text" % PANE).endswith("/ 00:02.0")
            rig.click(*_at(rig, "filesDeckPlay"))
            rig.wait_probe(DECK + ".playing", False, 5)
        else:
            fault = rig.probe(DECK + ".fault")
            assert rig.probe("root.find(%s, 'objectName', 'filesDeckTime').text" % PANE) == fault

        rig.click(*_at(rig, "filesDeckTrim"))
        rig.wait_probe("Instruments.soundTrimOpen", True, 5)
        assert rig.probe("Instruments.soundTrimFile") == tone
        assert rig.probe(DECK + ".playing") is False, "TRIM left it playing"
        rig.probe("Instruments.closeSoundTrim()")
        rig.wait_probe("Instruments.soundTrimOpen", False, 5)

        _cursor_on(rig, d, clip)
        rig.wait_probe(DECK + ".isVideo", True, 5)
        assert rig.probe(DECK + ".visible") is True
        assert rig.probe("root.find(%s, 'objectName', 'filesDeckPlay') === null" % PANE), "PLAY on a video"
        assert rig.probe("!!%s.player" % DECK) is False, "a player is held for a video"
        rig.click(*_at(rig, "filesDeckTrim"))
        rig.wait_probe("Instruments.trimOpen", True, 5)
        assert rig.probe("Instruments.trimFile") == clip
        rig.probe("Instruments.closeTrim()")
        rig.wait_probe("Instruments.trimOpen", False, 5)
        # (the trimmer's own panel warns of a binding loop as it opens on
        # a file, however it is opened: not the deck's)
        allow = [r"TrimWindow\.qml\[\d+:\d+\]: Binding loop detected for property \"implicitWidth\""]
        assert not rig.log_errors(since=mark, allow=allow), rig.log_errors(since=mark, allow=allow)
        return "played" if played else "no sound in the rig: %s" % rig.probe(DECK + ".fault")
    finally:
        rig.probe("Instruments.closeSoundTrim()")
        rig.probe("Instruments.closeTrim()")
        rig.ipc("files", "close")
