# tools/rig/checks/check_soundtrim.py
"""The sound trimmer (modules/tools/SoundTrimWindow.qml and its deck): the
tool rack's key opens it, its list finds a sound file, the waveform is
read, the handles move by keys, SAVE writes a copy of the right length
and leaves the file alone, a name in the way is asked about, Escape
leaves the window open, and IPC opens it on a file.

The test sound is a tone made with ffmpeg in the rig's home: six seconds,
loud but for a quiet second from 2 s to 3 s. The rig has no sound, so
playing is checked by its state alone (the player runs, its position
goes on, it stops at the end handle)."""

import hashlib
import os
import re
import shutil
import subprocess
import time

from rig import RigError, Skip

RIG = {"group": "soundtrim"}

TITLE = "Trim sound"
OPEN = "Instruments.soundTrimOpen"
PANE = "Instruments.soundPane"
DECK = PANE + "?.fileDeck"
LENGTH = 6.0


# ---- helpers -----------------------------------------------------------


def _media_tool(rig, name):
    """ffmpeg or ffprobe: the shell's own (on its package's PATH), else
    one on PATH."""
    with open(os.path.join(rig.pkg, "libexec", "crit-shell")) as f:
        for d in re.findall(r"/nix/store/[^:'\"\s]*/bin", f.read()):
            if os.access(os.path.join(d, name), os.X_OK):
                return os.path.join(d, name)
    found = shutil.which(name)
    if not found:
        raise Skip("no %s, in the package or on PATH" % name)
    return found


def _home(rig):
    return rig.probe('Quickshell.env("HOME")')


def _tone(rig, name="tone.wav"):
    """The test sound in ~/Music/rig-tones of the rig's home, made once.
    Returns its path."""
    d = os.path.join(_home(rig), "Music", "rig-tones")
    os.makedirs(d, exist_ok=True)
    path = os.path.join(d, name)
    if not os.path.exists(path):
        subprocess.run([_media_tool(rig, "ffmpeg"), "-v", "error", "-nostdin", "-y", "-f", "lavfi", "-i", "sine=frequency=440:duration=%g" % LENGTH,
                        "-af", "volume=enable='between(t,2,3)':volume=0.05", "-ar", "44100", path], check=True, timeout=30)
    return path


def _clear(path):
    """The copies a save leaves beside `path`, gone."""
    stem, ext = os.path.splitext(path)
    for n in ["", "2", "3"]:
        p = "%s-trim%s%s" % (stem, n, ext)
        if os.path.exists(p):
            os.remove(p)


def _length(rig, path):
    out = subprocess.run([_media_tool(rig, "ffprobe"), "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", path],
                         capture_output=True, text=True, timeout=20)
    return float(out.stdout.strip())


def _peak(rig, path, start, length):
    """The loudest point of a stretch of the file, in dB."""
    out = subprocess.run([_media_tool(rig, "ffmpeg"), "-v", "info", "-nostdin", "-ss", str(start), "-t", str(length), "-i", path, "-af", "astats=measure_perchannel=none", "-f", "null", "-"],
                         capture_output=True, text=True, timeout=20)
    m = re.findall(r"Peak level dB:\s*(-?[\d.]+|-inf)", out.stderr)
    assert m, out.stderr[-400:]
    return float("-inf") if m[-1] == "-inf" else float(m[-1])


def _sum(path):
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def _window(rig):
    wins = rig.wait_for(lambda: [w for w in rig.windows() if w["title"] == TITLE], 20, what='the "%s" window' % TITLE)
    assert len(wins) == 1, wins
    assert wins[0]["pid"] == rig.shell_pid(), wins
    return wins[0]


def _gone(rig):
    rig.wait_for(lambda: not [w for w in rig.windows() if w["title"] == TITLE], 15, what="the window to go")
    rig.wait_probe(OPEN, False, 5)


def _shut(rig):
    try:
        rig.ipc("instruments", "close")
    except RigError:
        pass
    _gone(rig)


def _deck(rig, what):
    """A value of the deck, by an expression of `d`."""
    return rig.probe("(d => d ? (%s) : null)(%s)" % (what, DECK))


def _open_on(rig, path):
    """The window open on `path`, its waveform read."""
    rig.ipc("instruments", "soundtrimfile", path)
    win = _window(rig)
    rig.wait_probe("(%s)?.ready === true" % DECK, True, 20)
    return win


def _rect(rig):
    """The window's place, once it holds still: sway first lists a new
    window without its title bar, 25 px higher, for a moment."""
    last = None
    for _ in range(20):
        now = [w for w in rig.windows() if w["title"] == TITLE][0]["rect"]
        if now == last:
            return now
        last = now
        time.sleep(0.15)
    return last


def _click_in(rig, win):
    """A click on a quiet spot of the window, the hint line along the
    bottom, so that it has the keys (sway gives them on a click)."""
    x, y, w, h = _rect(rig)
    rig.click(x + w * 3 // 4, y + h - 30)
    rig.settle(0.3)


def _press(rig, text, done, what):
    """Click the key of the window that reads `text`, until `done()`
    (a click now and then does not arrive)."""
    for _ in range(3):
        at = rig.wait_for(lambda: rig.spot("text", text, top=PANE), 10, what="%r in the window" % text)
        x, y = _rect(rig)[:2]
        rig.click(round(x + at[0]), round(y + at[1]))
        try:
            return rig.wait_for(done, 3, what=what)
        except RigError:
            pass
    return rig.wait_for(done, 1, what=what)


def _errors(rig, mark):
    time.sleep(0.4)
    lines = rig.log_errors(since=mark)
    assert not lines, "%d error lines:\n%s" % (len(lines), "\n".join(lines[:12]))


# ---- checks ------------------------------------------------------------


def check_rack_key_opens_it(rig):
    """TRIM SOUND on the tool rack, clicked, puts the rack away and opens
    the window on its list."""
    _shut(rig)
    mark = rig.mark()
    try:
        rig.ipc("tools", "open")
        rig.wait_plate("tools", True, 10)
        rig.settle(0.6)
        at = rig.wait_for(lambda: rig.spot("text", "TRIM SOUND"), 10, what="the TRIM SOUND key")
        rig.click(round(at[0]), round(at[1]))
        _window(rig)
        rig.wait_probe(OPEN, True, 5)
        assert rig.probe("Instruments.soundTrimFile") == ""
        rig.wait_plate("tools", False, 10)
        assert rig.probe("(%s)?.fileList?.visible === true" % PANE), "the list is not on show"
    finally:
        rig.ipc("tools", "close")
        _shut(rig)
    _errors(rig, mark)


def check_list_finds_a_sound_file(rig):
    """The list holds the tone made in ~/Music, and Enter on it opens it."""
    path = _tone(rig)
    _shut(rig)
    mark = rig.mark()
    try:
        rig.ipc("instruments", "soundtrim")
        win = _window(rig)
        names = PANE + "?.fileList?.files.map(f => f.path) ?? []"
        found = rig.wait_for(lambda: path in rig.probe(names), 15, what="the tone in the list")
        assert found
        # what Enter opens is the one picked: pick the tone
        rig.probe("%s.fileList.picked = %s.fileList.files.findIndex(f => f.path === %r)" % (PANE, PANE, path))
        x, y, w, h = win["rect"]
        # (the line to type a path in, which has the keys)
        line = rig.wait_for(lambda: rig.spot("text", rig.probe(PANE + ".fileList.hint"), top=PANE), 5, what="the path line")
        rig.click(round(x + w // 2), round(y + line[1]))
        rig.settle(0.3)
        rig.key_until("Return", lambda: rig.probe("Instruments.soundTrimFile") == path, what="the tone opened")
    finally:
        _shut(rig)
    _errors(rig, mark)


def check_waveform_is_read(rig):
    """Opened on the tone, the deck reads its length and its peaks: loud
    but for the quiet second."""
    path = _tone(rig)
    _shut(rig)
    mark = rig.mark()
    try:
        _open_on(rig, path)
        total, peaks, note = _deck(rig, "[d.total, d.peaks, d.note]")
        assert note == "", note
        assert abs(total - LENGTH * 1000) < 50, total
        assert len(peaks) >= 200, len(peaks)
        n = len(peaks)
        loud = peaks[int(n * 0.1):int(n * 0.3)] + peaks[int(n * 0.55):int(n * 0.9)]
        quiet = peaks[int(n * 2.1 / 6):int(n * 2.9 / 6)]
        assert min(loud) > 0.8, "a loud stretch reads %.2f" % min(loud)
        assert max(quiet) < 0.2, "the quiet second reads %.2f" % max(quiet)
        assert _deck(rig, "[d.inAt, d.outAt]") == [0, total]
    finally:
        _shut(rig)
    _errors(rig, mark)


def check_handles_move_by_keys(rig):
    """The arrows move the lit handle a tenth of a second, with Shift a
    second; Tab lights the other one."""
    path = _tone(rig)
    _shut(rig)
    mark = rig.mark()
    try:
        win = _open_on(rig, path)
        _click_in(rig, win)
        assert _deck(rig, "d.held") == "in"
        rig.key_until("Right", lambda: _deck(rig, "d.inAt") == 100, what="the start a tenth on")
        rig.key("Right", "Right")
        rig.wait_for(lambda: _deck(rig, "d.inAt") == 300, 5, what="the start at 0.3 s")
        rig.key("shift+Right")
        rig.wait_for(lambda: _deck(rig, "d.inAt") == 1300, 5, what="the start at 1.3 s")
        rig.key("Tab")
        rig.wait_for(lambda: _deck(rig, "d.held") == "out", 5, what="the end handle lit")
        rig.key("Left")
        rig.wait_for(lambda: _deck(rig, "d.outAt") == 5900, 5, what="the end at 5.9 s")
        rig.key("shift+Left")
        rig.wait_for(lambda: _deck(rig, "d.outAt") == 4900, 5, what="the end at 4.9 s")
        assert _deck(rig, "d.inAt") == 1300, "the start moved with the end"
        # the times shown
        assert rig.spot("text", "00:01.3", top=PANE), "START does not read 00:01.3"
        assert rig.spot("text", "00:04.9", top=PANE), "END does not read 00:04.9"
        assert rig.spot("text", "00:03.6", top=PANE), "KEPT does not read 00:03.6"
    finally:
        _shut(rig)
    _errors(rig, mark)


def check_save_writes_a_trimmed_copy(rig):
    """SAVE (Ctrl+S) writes <name>-trim.wav beside the tone, as long as
    what was kept, and the tone itself is as it was."""
    path = _tone(rig)
    _clear(path)
    before = _sum(path)
    out = os.path.splitext(path)[0] + "-trim.wav"
    _shut(rig)
    mark = rig.mark()
    try:
        win = _open_on(rig, path)
        rig.probe("%s.setOut(4500)" % DECK)
        rig.probe("%s.setIn(1250)" % DECK)
        _click_in(rig, win)
        rig.key_until("ctrl+s", lambda: os.path.exists(out), timeout=10, what="the copy written")
        rig.wait_for(lambda: _deck(rig, "d.saved") == out, 10, what="the deck to say it is saved")
        assert abs(_length(rig, out) - 3.25) < 0.01, _length(rig, out)
        assert _sum(path) == before, "the tone changed"
        assert abs(_length(rig, path) - LENGTH) < 0.01
        # nothing left behind but the copy
        assert sorted(os.listdir(os.path.dirname(path))) == sorted([os.path.basename(path), os.path.basename(out)]), os.listdir(os.path.dirname(path))
    finally:
        _shut(rig)
        _clear(path)
    _errors(rig, mark)


def check_fade_fades_the_ends(rig):
    """With FADE the copy begins and ends quiet, and is as long."""
    path = _tone(rig)
    _clear(path)
    out = os.path.splitext(path)[0] + "-trim.wav"
    _shut(rig)
    mark = rig.mark()
    try:
        _open_on(rig, path)
        rig.probe("%s.setIn(3500)" % DECK)
        _press(rig, "FADE", lambda: _deck(rig, "d.fade") is True, "FADE on")
        rig.probe("%s.save('ask')" % DECK)
        rig.wait_for(lambda: _deck(rig, "d.saved") == out, 15, what="the copy saved")
        assert abs(_length(rig, out) - 2.5) < 0.01, _length(rig, out)
        assert _peak(rig, out, 0, 0.03) < _peak(rig, out, 1, 0.3) - 12, "it does not fade in"
        assert _peak(rig, out, 2.47, 0.03) < _peak(rig, out, 1, 0.3) - 12, "it does not fade out"
    finally:
        _shut(rig)
        _clear(path)
    _errors(rig, mark)


def check_a_name_in_the_way_is_asked_about(rig):
    """With a <name>-trim.wav there already SAVE writes nothing and asks;
    KEEP BOTH writes <name>-trim2.wav, and REPLACE IT the copy in the
    other's place."""
    path = _tone(rig)
    _clear(path)
    stem = os.path.splitext(path)[0]
    there, second = stem + "-trim.wav", stem + "-trim2.wav"
    with open(there, "w") as f:
        f.write("keep me\n")
    _shut(rig)
    mark = rig.mark()
    try:
        _open_on(rig, path)
        rig.probe("%s.setIn(2000)" % DECK)
        rig.probe("%s.save('ask')" % DECK)
        rig.wait_for(lambda: _deck(rig, "d.clash") == there, 10, what="the question")
        time.sleep(0.5)
        with open(there) as f:
            assert f.read() == "keep me\n", "the file in the way was written over"
        assert not os.path.exists(second)
        _press(rig, "KEEP BOTH", lambda: _deck(rig, "d.saved") == second, "the second copy")
        assert abs(_length(rig, second) - 4.0) < 0.01
        with open(there) as f:
            assert f.read() == "keep me\n", "KEEP BOTH wrote over the file in the way"
        rig.probe("%s.save('ask')" % DECK)
        rig.wait_for(lambda: _deck(rig, "d.clash") == there, 10, what="the question again")
        _press(rig, "REPLACE IT", lambda: _deck(rig, "d.saved") == there, "the copy in its place")
        assert abs(_length(rig, there) - 4.0) < 0.01
        assert not os.path.exists(stem + "-trim3.wav")
    finally:
        _shut(rig)
        _clear(path)
    _errors(rig, mark)


def check_play_and_escape_leave_it_open(rig):
    """Space plays what is kept from the start handle (by its state: the
    rig has no sound) and it stops at the end handle; Escape stops it, and
    neither Escape nor a second one puts the window away."""
    path = _tone(rig)
    _shut(rig)
    mark = rig.mark()
    try:
        win = _open_on(rig, path)
        if not _deck(rig, "d.canPlay"):
            raise Skip("no Qt Multimedia in the package: PLAY is not there")
        rig.probe("%s.setIn(1000)" % DECK)
        rig.probe("%s.setOut(1800)" % DECK)
        _click_in(rig, win)
        rig.key_until("space", lambda: _deck(rig, "d.playing") is True, what="it playing")
        at = rig.wait_for(lambda: _deck(rig, "d.at"), 5, what="a position")
        assert 900 <= at <= 1800, "it plays from %d, not the start handle" % at
        # (0.8 s kept, and 4 s more of the file after the end handle)
        rig.wait_for(lambda: _deck(rig, "d.playing") is False, 3, what="it to stop at the end handle")
        stopped = _deck(rig, "d.at")
        assert 1700 <= stopped <= 2300, "it stopped at %d, not at the end handle (1800)" % stopped
        rig.probe("%s.setOut(5000)" % DECK)
        rig.key_until("space", lambda: _deck(rig, "d.playing") is True, what="it playing again")
        rig.key_until("Escape", lambda: _deck(rig, "d.playing") is False, what="Escape to stop it")
        for _ in range(2):
            rig.key("Escape")
            rig.settle(0.5)
            wins = [w for w in rig.windows() if w["title"] == TITLE]
            assert len(wins) == 1 and wins[0]["visible"], "Escape put the window away: %r" % wins
            assert rig.probe(OPEN) is True
    finally:
        _shut(rig)
    _errors(rig, mark)


def check_ipc_opens_it_on_a_file(rig):
    """`instruments soundtrimfile <path>` opens the window on that file (a
    path under ~ too); `instruments soundtrim` puts it away, and brings
    it back on its list; `instruments close` shuts it."""
    path = _tone(rig)
    _shut(rig)
    mark = rig.mark()
    try:
        rig.ipc("instruments", "soundtrimfile", "~/Music/rig-tones/tone.wav")
        _window(rig)
        rig.wait_probe("Instruments.soundTrimFile", path, 5)
        rig.wait_probe("(%s)?.ready === true" % DECK, True, 20)
        rig.ipc("instruments", "soundtrim")
        _gone(rig)
        rig.ipc("instruments", "soundtrim")
        _window(rig)
        rig.wait_probe("Instruments.soundTrimFile", "", 5)
        rig.ipc("instruments", "close")
        _gone(rig)
    finally:
        _shut(rig)
    _errors(rig, mark)
