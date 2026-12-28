# tools/rig/checks/check_soundtrim.py
"""The sound trimmer (modules/tools/SoundTrimWindow.qml and its deck): the
tool rack's key opens it, its list finds a sound file, the waveform is
read, the handles move by keys, SAVE writes a copy of the right length
and leaves the file alone, spans dragged between the handles are cut
out of it and skipped in play, a name in the way is asked about, Escape
leaves the window open, and IPC opens it on a file. Then what a review
found: a read left stops its ffmpeg, a cut or a fault of one file is not
said of another, the recordings' sound, a name with no ending, a folder
it can't write in, and a relative path.

The test sound is a tone made with ffmpeg in the rig's home: six seconds,
loud but for a quiet second from 2 s to 3 s. The volume slide is dragged
and its level read back out of what is saved. The rig has no sound, so
playing is checked by its state alone (the player runs, its position
goes on, it stops at the end handle, or goes round with LOOP lit, and
skips the spans cut out between the handles)."""

import hashlib
import json
import os
import re
import shlex
import shutil
import subprocess
import threading
import time

from rig import RigError, Skip, on_rig

RIG = {"group": "soundtrim"}

TITLE = "Trim sound"
OPEN = "Instruments.soundTrimOpen"
PANE = "Instruments.soundPane"
DECK = PANE + "?.fileDeck"
LENGTH = 6.0
ENTRY = "criticality-soundtrim.desktop"


# ---- helpers -----------------------------------------------------------


def _media_tool(rig, name):
    """ffmpeg or ffprobe as the shell finds it: on PATH, else the package's
    own, which its wrapper puts after PATH."""
    found = shutil.which(name, path=rig.env()["PATH"])
    if found:
        return found
    with open(os.path.join(rig.pkg, "libexec", "crit-shell")) as f:
        for d in re.findall(r"/nix/store/[^:'\"\s]*/bin", f.read()):
            if os.access(os.path.join(d, name), os.X_OK):
                return os.path.join(d, name)
    raise Skip("no %s, on PATH or in the package" % name)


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


def check_list_is_searched(rig):
    """What is typed in the line over the list leaves only the names with
    it in them, as a folder of the file manager's does (the very matching:
    FileOps.named against the same names in a DirModel), and Enter opens
    the one picked; Escape brings the list back. Anything with a / in it
    is a path: the list stays whole and Enter opens it."""
    d = os.path.join(_home(rig), "Music", "rig-find")
    names = ["Alpha Drone.wav", "beta [drone] 100%.wav", "ÉTUDE.wav", "gamma.wav", "a.b.wav"]
    tone = _tone(rig)
    os.makedirs(d, exist_ok=True)
    for n in names:
        shutil.copy(tone, os.path.join(d, n))
    _shut(rig)
    mark = rig.mark()
    try:
        rig.ipc("instruments", "soundtrim")
        win = _window(rig)
        listed = PANE + ".fileList.%s.map(f => f.path).filter(p => p.startsWith(" + json.dumps(d + "/") + ")).map(p => p.split('/').pop()).sort()"
        rig.wait_for(lambda: rig.probe(listed % "files") == sorted(names), 15, what="the sounds in the list")
        everything = rig.probe(PANE + ".fileList.files.length")
        # the same words, asked of the file manager's folder
        folder = "(() => { const o = root.make('import QtQuick; import Criticality; DirModel {}'); o.path = %s; return true; })()" % json.dumps(d)
        rig.probe(folder)
        made = "root.made[root.made.length - 1]"
        rig.wait_probe(made + ".count", len(names), 10)
        x, y, w, _ = win["rect"]
        line = rig.wait_for(lambda: rig.spot("text", rig.probe(PANE + ".fileList.hint"), top=PANE), 5, what="the line")
        rig.click(round(x + w // 3), round(y + line[1]))
        for typed, want in (("drone", ["Alpha Drone.wav", "beta [drone] 100%.wav"]), ("é", ["ÉTUDE.wav"]), ("[DR", ["beta [drone] 100%.wav"]), ("a.b", ["a.b.wav"]), ("zzz", [])):
            rig.type(typed)
            rig.wait_for(lambda: rig.probe(PANE + ".fileList.typed") == typed, 5, what="%r typed" % typed)
            assert rig.probe(listed % "files") == want, (typed, rig.probe(listed % "files"))
            rig.probe("(%s.filter = %s, true)" % (made, json.dumps(typed)))
            rig.wait_probe(made + ".count", len(want), 5)
            if typed == "drone":
                assert rig.spot("text", "2 OF %d SOUND FILES" % everything, top=PANE), "the header does not count what is found"
                rig.shot("soundtrim-search")
            if typed == "zzz":
                assert rig.spot("text", "NONE HAS THAT IN ITS NAME", top=PANE), "an empty list says nothing"
                rig.key("Return")
                rig.settle(0.3)
                assert rig.probe("Instruments.soundTrimFile") == "", "Enter opened something with nothing found"
            rig.key("Escape")
            rig.wait_for(lambda: rig.probe(PANE + ".fileList.typed") == "", 5, what="Escape to empty the line")
        assert rig.probe(listed % "files") == sorted(names), "the list did not come back"
        # a path is no search
        rig.type("~/Music/rig-find/gam")
        rig.wait_for(lambda: rig.probe(PANE + ".fileList.typed").endswith("gam"), 5, what="a path typed")
        assert rig.probe(PANE + ".fileList.files.length") == everything, "a path narrowed the list"
        rig.key("Escape")
        # found, and opened with Enter
        rig.type("gamma")
        rig.wait_for(lambda: rig.probe(listed % "files") == ["gamma.wav"], 5, what="the one found")
        rig.key_until("Return", lambda: rig.probe("Instruments.soundTrimFile") == os.path.join(d, "gamma.wav"), what="the one found opened")
    finally:
        _shut(rig)
        shutil.rmtree(d, ignore_errors=True)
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


def _over(rig, name="over.wav"):
    """A copy of the tone in a folder of its own, ~/Music/rig-over (the
    folder emptied first). Returns its path."""
    d = os.path.join(_home(rig), "Music", "rig-over")
    shutil.rmtree(d, ignore_errors=True)
    os.makedirs(d)
    path = os.path.join(d, name)
    shutil.copyfile(_tone(rig), path)
    return path


def check_save_over_cuts_the_file_itself(rig):
    """SAVE OVER asks first and writes nothing; CANCEL (and Escape) put
    the question away; SAVE OVER IT cuts the file itself, with no copy
    and nothing left beside it, and the deck then shows what is left,
    its handles at the ends."""
    path = _over(rig)
    os.chmod(path, 0o640)
    before = _sum(path)
    _shut(rig)
    mark = rig.mark()
    try:
        win = _open_on(rig, path)
        rig.probe("%s.setOut(4500)" % DECK)
        rig.probe("%s.setIn(1250)" % DECK)
        _press(rig, "SAVE OVER", lambda: _deck(rig, "d.asking") is True, "the question")
        time.sleep(0.5)
        assert _sum(path) == before, "it was cut before it was asked about"
        assert rig.spot("text", "SAVE OVER", top=PANE) is None, "SAVE OVER is still out beside the question"
        _press(rig, "CANCEL", lambda: _deck(rig, "d.asking") is False, "the question put away")
        _press(rig, "SAVE OVER", lambda: _deck(rig, "d.asking") is True, "the question again")
        _click_in(rig, win)
        rig.key_until("Escape", lambda: _deck(rig, "d.asking") is False, timeout=10, what="Escape to put the question away")
        assert rig.probe(OPEN) is True, "Escape shut the window"
        assert _sum(path) == before, "it was cut though the question was put away"
        assert _deck(rig, "[d.inAt, d.outAt]") == [1250, 4500], "the handles moved"
        # a handle moved, or FADE, and the question (about the cut as it
        # was) is gone
        _press(rig, "SAVE OVER", lambda: _deck(rig, "d.asking") is True, "the question a third time")
        rig.probe("%s.setIn(1300)" % DECK)
        assert _deck(rig, "d.asking") is False, "the question outlived a handle moved"
        rig.probe("%s.setIn(1250)" % DECK)
        _press(rig, "SAVE OVER", lambda: _deck(rig, "d.asking") is True, "the question a fourth time")
        _press(rig, "FADE", lambda: _deck(rig, "d.fade") is True, "FADE on")
        assert _deck(rig, "d.asking") is False, "the question outlived FADE"
        _press(rig, "FADE", lambda: _deck(rig, "d.fade") is False, "FADE off")
        assert _sum(path) == before, "it was cut by a question that went away"
        _press(rig, "SAVE OVER", lambda: _deck(rig, "d.asking") is True, "the question a last time")
        _press(rig, "SAVE OVER IT", lambda: _deck(rig, "d.saved") == path, "the file saved over")
        assert abs(_length(rig, path) - 3.25) < 0.01, _length(rig, path)
        assert os.listdir(os.path.dirname(path)) == [os.path.basename(path)], os.listdir(os.path.dirname(path))
        assert os.stat(path).st_mode & 0o777 == 0o640, oct(os.stat(path).st_mode)
        # what is left of it, read again
        rig.wait_for(lambda: _deck(rig, "d.ready && Math.abs(d.total - 3250) < 15"), 20, what="the deck to read what is left")
        assert _deck(rig, "[d.inAt, d.outAt === d.total, d.trimmed, d.asking, d.fade]") == [0, True, False, False, False], _deck(rig, "[d.inAt, d.outAt, d.total, d.trimmed, d.asking, d.fade]")
        assert _deck(rig, "d.peaks.length") > 100, "no waveform of what is left"
        # and cut again, from what is left, with a fade this time: the
        # fade is in the file now, and off in the deck
        rig.probe("%s.setIn(1000)" % DECK)
        _deck(rig, "d.fade = true")
        rig.probe("%s.save('self')" % DECK)
        rig.wait_for(lambda: abs(_length(rig, path) - 2.25) < 0.01, 15, what="a second cut of it")
        rig.wait_for(lambda: _deck(rig, "d.ready && Math.abs(d.total - 2250) < 15"), 20, what="the deck to read it again")
        assert _deck(rig, "[d.fade, d.trimmed]") == [False, False], "the fade stayed on for the next cut"
        # (its first three quarters of a second are the tone's quiet part:
        # the fade is told from that, not from the loud part)
        assert _peak(rig, path, 0, 0.03) < _peak(rig, path, 0.6, 0.1) - 12, "the second cut does not fade in"
        # a read-only file is left as it is
        os.chmod(path, 0o440)
        kept = _sum(path)
        rig.probe("Toasts.dismissTitled('Sound not trimmed')")
        rig.probe("%s.setIn(500)" % DECK)
        rig.probe("%s.save('self')" % DECK)
        said = rig.wait_for(lambda: rig.probe("Toasts.toasts.filter(t => t.title === 'Sound not trimmed').map(t => t.message)"), 15, what="the toast")
        assert said == ["The file can't be written to"], said
        assert _sum(path) == kept, "a read-only file was cut"
        assert os.listdir(os.path.dirname(path)) == [os.path.basename(path)], os.listdir(os.path.dirname(path))
    finally:
        rig.probe("Toasts.dismissTitled('Sound not trimmed')")
        _shut(rig)
        shutil.rmtree(os.path.dirname(path), ignore_errors=True)
    _errors(rig, mark)


def check_save_over_cuts_what_a_link_points_at(rig):
    """Saved over through a link, the file the link points at is the one
    cut, and the link is still a link."""
    link = _over(rig, "link.wav")
    real = os.path.join(_home(rig), "Music", "rig-over-real", "real.wav")
    shutil.rmtree(os.path.dirname(real), ignore_errors=True)
    os.makedirs(os.path.dirname(real))
    os.replace(link, real)
    os.symlink("../rig-over-real/real.wav", link)
    _shut(rig)
    mark = rig.mark()
    try:
        _open_on(rig, link)
        rig.probe("%s.setIn(2000)" % DECK)
        rig.probe("%s.save('self')" % DECK)
        rig.wait_for(lambda: _deck(rig, "d.saved") == link, 15, what="the file saved over")
        assert os.path.islink(link) and os.path.realpath(link) == os.path.realpath(real), "the link was written over"
        assert abs(_length(rig, real) - 4.0) < 0.01, _length(rig, real)
        assert os.listdir(os.path.dirname(real)) == ["real.wav"], os.listdir(os.path.dirname(real))
        assert os.listdir(os.path.dirname(link)) == ["link.wav"], os.listdir(os.path.dirname(link))
        rig.wait_for(lambda: _deck(rig, "d.ready && Math.abs(d.total - 4000) < 15"), 20, what="the deck to read what is left")
    finally:
        _shut(rig)
        shutil.rmtree(os.path.dirname(link), ignore_errors=True)
        shutil.rmtree(os.path.dirname(real), ignore_errors=True)
    _errors(rig, mark)


def check_save_over_is_for_sound_files_only(rig):
    """A video has no SAVE OVER key (its sound is always a file of its
    own) and the deck asks for no cut over it; a video under a sound
    file's name, and a file with two tracks, are refused, say why and
    are as they were; a sound with a cover picture keeps it."""
    d = os.path.join(_home(rig), "Music", "rig-over")
    shutil.rmtree(d, ignore_errors=True)
    film = ["-f", "lavfi", "-i", "testsrc=duration=10:size=64x48:rate=10", "-f", "lavfi", "-i", "sine=frequency=330:duration=3", "-map", "0:v", "-map", "1:a", "-c:v", "mpeg4", "-c:a", "aac"]
    clip = _made(rig, os.path.join(_home(rig), "Music", "rig-video", "clip.mp4"), *film)
    guise = _made(rig, os.path.join(d, "film.m4a"), *film)
    two = _made(rig, os.path.join(d, "two.mka"), "-i", _tone(rig), "-i", _tone(rig), "-map", "0:a", "-map", "1:a", "-c:a", "flac")
    pic = _made(rig, os.path.join(d, "pic.png"), "-f", "lavfi", "-i", "testsrc=duration=1:size=64x48:rate=1", "-frames:v", "1")
    cover = _made(rig, os.path.join(d, "cover.flac"), "-i", _tone(rig), "-i", pic, "-map", "0:a", "-map", "1:v", "-c:a", "flac", "-c:v", "copy", "-disposition:v", "attached_pic")
    assert abs(_length(rig, cover) - LENGTH) < 0.01, _length(rig, cover)
    toast = "Toasts.toasts.filter(t => t.title === 'Sound not trimmed').map(t => t.message)"

    def streams(path):
        return subprocess.run([_media_tool(rig, "ffprobe"), "-v", "error", "-show_entries", "stream=codec_type:stream_disposition=attached_pic", "-of", "csv=p=0", path],
                              capture_output=True, text=True, timeout=20).stdout.split()

    assert streams(cover) == ["audio,0", "video,1"], streams(cover)
    _shut(rig)
    mark = rig.mark()
    try:
        rig.probe("Toasts.dismissTitled('Sound not trimmed')")
        before = _sum(clip)
        _open_on(rig, clip)
        rig.probe("%s.setIn(500)" % DECK)
        rig.wait_for(lambda: rig.spot("text", "SAVE", top=PANE), 10, what="the SAVE key")
        assert _deck(rig, "d.own") is False
        assert rig.spot("text", "SAVE OVER", top=PANE) is None, "a video has a SAVE OVER key"
        rig.probe("%s.save('self')" % DECK)
        assert rig.probe("Instruments.soundTrimBusy") is False, "the deck asked for a cut over a video"
        time.sleep(0.5)
        assert rig.probe(toast) == [], rig.probe(toast)
        assert _sum(clip) == before, "the video changed"
        for path, why in ((guise, "Only a sound file can be saved over"), (two, "It holds more than the one sound: SAVE writes a copy")):
            before = _sum(path)
            rig.probe("Toasts.dismissTitled('Sound not trimmed')")
            rig.probe("Instruments.openSoundTrim(%s)" % json.dumps(path))
            rig.wait_probe("(d => !!d && d.ready && d.file === %s)(%s)" % (json.dumps(path), DECK), True, 20)
            rig.probe("%s.setIn(500)" % DECK)
            assert _deck(rig, "d.own") is True
            rig.probe("%s.save('self')" % DECK)
            said = rig.wait_for(lambda: rig.probe(toast), 15, what="the toast for %s" % os.path.basename(path))
            assert said == [why], said
            rig.wait_probe("Instruments.soundTrimBusy", False, 10)
            assert _sum(path) == before, "%s changed" % path
            assert _deck(rig, "d.saved") == "", _deck(rig, "d.saved")
        rig.probe("Toasts.dismissTitled('Sound not trimmed')")
        rig.probe("Instruments.openSoundTrim(%s)" % json.dumps(cover))
        rig.wait_probe("(d => !!d && d.ready && d.file === %s)(%s)" % (json.dumps(cover), DECK), True, 20)
        rig.probe("%s.setIn(2000)" % DECK)
        rig.probe("%s.save('self')" % DECK)
        rig.wait_for(lambda: _deck(rig, "d.saved") == cover, 15, what="the sound with a cover saved over")
        assert abs(_length(rig, cover) - 4.0) < 0.01, _length(rig, cover)
        assert streams(cover) == ["audio,0", "video,1"], "the cover went: %s" % streams(cover)
        assert sorted(os.listdir(d)) == ["cover.flac", "film.m4a", "pic.png", "two.mka"], os.listdir(d)
        assert sorted(os.listdir(os.path.dirname(clip))) == ["clip.mp4"], os.listdir(os.path.dirname(clip))
    finally:
        rig.probe("Toasts.dismissTitled('Sound not trimmed')")
        _shut(rig)
        shutil.rmtree(d, ignore_errors=True)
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


def _positions(rig, seconds):
    """[playing, position] of the deck every 0.1 s for `seconds`."""
    seen = []
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        seen.append(_deck(rig, "[d.playing, d.at]"))
        time.sleep(0.1)
    return seen


# the deck's player (a Loader), and the MediaPlayer inside it
PLAYER = "Array.from(%s.children).find(c => c.item !== undefined && String(c.source).endsWith('SoundTrimPlayer.qml'))" % DECK
MEDIA = "(l => l?.item ? Array.from(l.item.resources).find(o => o.mediaStatus !== undefined) : null)(%s)" % PLAYER

# A seek that lands short of where it was put, as one in a compressed
# file may: each time the player jumps to within 60 ms of the start
# handle while it is at 1.5 s, it is put 0.4 s before it.
EARLY = """(m => { let last = m.position; m.positionChanged.connect(() => {
    const p = m.position, was = last; last = p;
    if (%s?.inAt === 1500 && Math.abs(p - 1500) <= 60 && Math.abs(p - was) > 300) m.position = 1100;
}); return true; })(%s)""" % (DECK, MEDIA)


def _click_strip(rig, ms, done, what):
    """Click the waveform at `ms` into the file, until `done()`."""
    expr = "(s => { const p = s.mapToItem(null, s.at(%d), s.height / 2); return [p.x, p.y]; })(root.find(%s, 'objectName', 'soundTrimStrip'))" % (ms, PANE)
    for _ in range(3):
        at = rig.probe(expr)
        x, y = _rect(rig)[:2]
        rig.click(round(x + at[0]), round(y + at[1]))
        try:
            return rig.wait_for(done, 3, what=what)
        except RigError:
            pass
    return rig.wait_for(done, 1, what=what)


def _wraps(seen):
    """How many times the position went back by more than a third of a
    second (a round of the loop)."""
    return sum(1 for (_, a), (_, b) in zip(seen, seen[1:]) if b < a - 300)


def check_loop_goes_round_and_follows_the_handles(rig):
    """LOOP lit (its key), PLAY goes round what is kept: it keeps playing
    past the end handle, back at the start one each time. A press on the
    strip or an arrow moves a handle and it plays on; a seek that lands
    short of the start handle does not send it round again. Moved while it
    loops, it follows the handles; at the very end of the file it goes
    round too; L puts it out, and then it stops at the end handle. Space
    stops a loop for good. Without the player LOOP is dark and L does
    nothing. By its state alone: the rig has no sound."""
    path = _tone(rig)
    _shut(rig)
    mark = rig.mark()
    try:
        win = _open_on(rig, path)
        if not _deck(rig, "d.canPlay"):
            raise Skip("no Qt Multimedia in the package: PLAY is not there")
        rig.probe("%s.setIn(1000)" % DECK)
        rig.probe("%s.setOut(2000)" % DECK)
        _click_in(rig, win)
        _press(rig, "LOOP", lambda: _deck(rig, "d.loop") is True, "LOOP lit")
        rig.key_until("space", lambda: _deck(rig, "d.playing") is True, what="it playing")
        # (1 s kept: in 3.5 s it goes round more than twice, and never
        # stops or strays outside the handles, give or take a position)
        seen = _positions(rig, 3.5)
        assert all(p for p, _ in seen), "the loop stopped: %r" % seen
        assert all(900 <= at <= 2500 for _, at in seen), "it played outside the handles: %r" % seen
        assert _wraps(seen) >= 2, "it went round %d times in 3.5 s: %r" % (_wraps(seen), seen)
        # a press on the strip while it loops brings the nearer handle
        # there and it plays on; so does an arrow moving that handle
        _click_strip(rig, 1800, lambda: _deck(rig, "d.held") == "out" and abs(_deck(rig, "d.outAt") - 1800) <= 60, "the end handle at the press")
        seen = _positions(rig, 1.5)
        assert all(p for p, _ in seen), "a press on the strip stopped the loop: %r" % seen
        out = _deck(rig, "d.outAt")
        rig.key_until("Right", lambda: _deck(rig, "d.outAt") == out + 100, what="the end handle a tenth on")
        seen = _positions(rig, 1.5)
        assert all(p for p, _ in seen), "an arrow stopped the loop: %r" % seen
        assert _wraps(seen) >= 1, "it did not go round after the arrow: %r" % seen
        # a seek that lands short of the start handle plays on from there,
        # and is not taken for a new round (that would seek again, and
        # again, and the loop would stand still)
        assert rig.probe(EARLY) is True, "the player is not there to be made to land early"
        rig.probe("%s.setOut(2300)" % DECK)
        rig.probe("%s.setIn(1500)" % DECK)
        seen = _positions(rig, 4)
        assert all(p for p, _ in seen), "the loop stopped when a seek landed early: %r" % seen
        assert any(at < 1400 for _, at in seen), "no seek landed early (the rig's fake did not take): %r" % seen
        assert max(at for _, at in seen) >= 2100, "a seek landed early and the loop stood still: %r" % seen
        assert _wraps(seen) >= 2, "it went round %d times with seeks landing early: %r" % (_wraps(seen), seen)
        # the handles moved on while it loops: it follows them
        rig.probe("%s.setOut(3800)" % DECK)
        rig.probe("%s.setIn(3000)" % DECK)
        rig.wait_for(lambda: 2900 <= _deck(rig, "d.at") <= 3800, 3, what="the loop at the moved handles")
        seen = _positions(rig, 2.5)
        assert all(p for p, _ in seen), "the loop stopped after the handles moved: %r" % seen
        assert all(2900 <= at <= 4300 for _, at in seen), "it played outside the moved handles: %r" % seen
        assert _wraps(seen) >= 2, "it went round %d times at the moved handles: %r" % (_wraps(seen), seen)
        # the end handle at the end of the file: round from there too
        rig.probe("%s.setOut(%d)" % (DECK, LENGTH * 1000))
        rig.probe("%s.setIn(5300)" % DECK)
        rig.wait_for(lambda: _deck(rig, "d.at") >= 5200, 3, what="the loop at the end of the file")
        seen = _positions(rig, 2.5)
        assert _wraps(seen) >= 2, "it went round %d times at the end of the file: %r" % (_wraps(seen), seen)
        assert _deck(rig, "d.playing") is True, "the loop stopped at the end of the file"
        # put out while it plays: on to the end handle, and it stops there
        rig.probe("%s.setIn(3000)" % DECK)
        rig.probe("%s.setOut(4000)" % DECK)
        rig.wait_for(lambda: 2900 <= _deck(rig, "d.at") <= 3800, 3, what="the loop back between 3 s and 4 s")
        rig.key_until("l", lambda: _deck(rig, "d.loop") is False, what="L to put LOOP out")
        rig.wait_for(lambda: _deck(rig, "d.playing") is False, 3, what="it to stop at the end handle, unlit")
        stopped = _deck(rig, "d.at")
        assert 3900 <= stopped <= 4500, "unlit, it stopped at %d, not at the end handle (4000)" % stopped
        # lit again, Space stops the loop and it stays stopped
        rig.key_until("l", lambda: _deck(rig, "d.loop") is True, what="L to light LOOP")
        rig.key_until("space", lambda: _deck(rig, "d.playing") is True, what="it looping again")
        rig.key_until("space", lambda: _deck(rig, "d.playing") is False, what="Space to stop the loop")
        time.sleep(1.5)
        assert _deck(rig, "d.playing") is False, "the loop started again by itself"
        # without the player there is no LOOP: its key is dark, and L does
        # nothing (F after it says the keys arrived)
        rig.key_until("l", lambda: _deck(rig, "d.loop") is False, what="L to put LOOP out")
        rig.probe("(%s).active = false" % PLAYER)
        rig.wait_for(lambda: _deck(rig, "d.canPlay") is False, 3, what="the player gone")
        assert rig.probe('root.find(%s, "text", "LOOP")?.enabled' % PANE) is False, "LOOP can be pressed with no player"
        fade = _deck(rig, "d.fade")
        rig.key("l", "f")
        rig.wait_for(lambda: _deck(rig, "d.fade") is (not fade), 3, what="F to turn FADE over")
        assert _deck(rig, "d.loop") is False, "L lit LOOP with no player"
    finally:
        try:
            rig.probe("(d => { if (d) { d.loop = false; d.fade = false; } })(%s)" % DECK)
            rig.probe("(l => { if (l) l.active = true; })(%s)" % PLAYER)
        except RigError:
            pass
        _shut(rig)
    _errors(rig, mark)


def _strip_point(rig, ms):
    """Where on the screen the waveform is at `ms` into the file."""
    expr = "(s => { const p = s.mapToItem(null, s.at(%d), s.height / 2); return [p.x, p.y]; })(root.find(%s, 'objectName', 'soundTrimStrip'))" % (ms, PANE)
    at = rig.probe(expr)
    x, y = _rect(rig)[:2]
    return round(x + at[0]), round(y + at[1])


def _drag_strip(rig, a, b, shift=False):
    """A drag along the waveform from `a` to `b` milliseconds, with Shift
    held through it when asked (a wtype run of its own holds it)."""
    start, end = _strip_point(rig, a), _strip_point(rig, b)
    if not shift:
        rig.drag(start, end)
        return
    held = threading.Thread(target=rig._wtype, args=(["-M", "shift", "-s", "1600", "-m", "shift"],))
    held.start()
    try:
        time.sleep(0.5)
        rig.drag(start, end)
    finally:
        held.join(10)


def _near(spans, want, by=60):
    """`spans` are `want`, each end within `by` milliseconds."""
    return spans is not None and len(spans) == len(want) and all(abs(a - c) <= by and abs(b - d) <= by for (a, b), (c, d) in zip(spans, want))


def check_spans_are_cut_out_on_save(rig):
    """A drag between the handles marks a span to cut out (struck through
    on the waveform), another drag puts one in its place, a Shift-drag
    adds one, C unmarks them and a click on one takes it back. SAVE joins
    what is left: the copy is as long as what is kept less the spans, and
    the quiet second, cut out, is not in it."""
    path = _tone(rig)
    _clear(path)
    out = os.path.splitext(path)[0] + "-trim.wav"
    _shut(rig)
    mark = rig.mark()
    try:
        win = _open_on(rig, path)
        rig.probe("%s.setIn(1000)" % DECK)
        rig.probe("%s.setOut(5500)" % DECK)
        _click_in(rig, win)
        spans = "d.spans"
        _drag_strip(rig, 4000, 4500)
        rig.wait_for(lambda: _near(_deck(rig, spans), [[4000, 4500]]), 5, what="a span from 4 s to 4.5 s")
        assert rig.spot("text", "MARKED", top=PANE), "no MARKED reading"
        # a plain drag puts its span in place of the others
        _drag_strip(rig, 1900, 3100)
        rig.wait_for(lambda: _near(_deck(rig, spans), [[1900, 3100]]), 5, what="the span in place of the first")
        # with Shift, it adds one
        _drag_strip(rig, 4000, 4500, shift=True)
        rig.wait_for(lambda: _near(_deck(rig, spans), [[1900, 3100], [4000, 4500]]), 5, what="a second span added with Shift")
        # a drag from inside what is kept stops at the handles
        _drag_strip(rig, 5000, 5900, shift=True)
        rig.wait_for(lambda: _near(_deck(rig, spans), [[1900, 3100], [4000, 4500], [5000, 5500]]), 5, what="a third span, up to the end handle")
        # a click on a span takes it back out of the cut
        x, y = _strip_point(rig, 5250)
        rig.click(x, y)
        rig.wait_for(lambda: _near(_deck(rig, spans), [[1900, 3100], [4000, 4500]]), 5, what="the third span taken back")
        assert _deck(rig, "[d.inAt, d.outAt]") == [1000, 5500], "a drag or click on a span moved a handle"
        # C clears them all
        _click_in(rig, win)
        rig.key_until("c", lambda: _deck(rig, spans) == [], what="C to unmark the spans")
        _drag_strip(rig, 1900, 3100)
        rig.wait_for(lambda: len(_deck(rig, spans)) == 1, 5, what="a span again")
        _drag_strip(rig, 4000, 4500, shift=True)
        rig.wait_for(lambda: _near(_deck(rig, spans), [[1900, 3100], [4000, 4500]]), 5, what="the two spans again")
        got = _deck(rig, spans)
        kept = 4500 - sum(b - a for a, b in got)
        assert _deck(rig, "d.keptLength") == kept, _deck(rig, "d.keptLength")
        _click_in(rig, win)
        rig.key_until("ctrl+s", lambda: os.path.exists(out), timeout=10, what="the copy written")
        rig.wait_for(lambda: _deck(rig, "d.saved") == out, 10, what="the deck to say it is saved")
        length = _length(rig, out)
        assert abs(length - kept / 1000) < 0.01, "the copy is %.3f s, not %.3f s (4.5 s kept less the spans %r)" % (length, kept / 1000, got)
        # (the quiet second, from 2 s to 3 s, lay inside the first span)
        loud = _peak(rig, out, 0, length)
        quietest = min(_peak(rig, out, t / 10, 0.1) for t in range(int(length * 10)))
        assert quietest > loud - 6, "a stretch of the copy is %.1f dB under the rest: the quiet second is still in it" % (loud - quietest)
    finally:
        try:
            rig.probe("(d => { if (d) d.cuts = []; })(%s)" % DECK)
        except RigError:
            pass
        _shut(rig)
        _clear(path)
    _errors(rig, mark)


def check_play_skips_the_spans(rig):
    """PLAY goes over a span cut out, and on to the end handle; a span up
    to the end handle ends it there, and one from the start handle is
    where it begins. With LOOP lit it goes round and still skips them; a
    span over all that is kept stops the loop, and PLAY then plays
    nothing."""
    path = _tone(rig)
    _shut(rig)
    mark = rig.mark()
    try:
        win = _open_on(rig, path)
        if not _deck(rig, "d.canPlay"):
            raise Skip("no Qt Multimedia in the package: PLAY is not there")
        rig.probe("%s.setIn(1000)" % DECK)
        rig.probe("%s.setOut(3500)" % DECK)
        _deck(rig, "d.cuts = [[1500, 2500]]")
        _click_in(rig, win)
        rig.key_until("space", lambda: _deck(rig, "d.playing") is True, what="it playing")
        seen = _positions(rig, 2.5)
        heard = [at for p, at in seen if p]
        assert not [at for at in heard if 1650 <= at <= 2400], "it played the span cut out: %r" % seen
        assert any(at < 1500 for at in heard) and any(at > 2500 for at in heard), "it did not play both sides of the span: %r" % seen
        assert seen[-1][0] is False, "it did not stop: %r" % seen
        assert 3400 <= _deck(rig, "d.at") <= 4000, "it stopped at %d, not at the end handle" % _deck(rig, "d.at")
        # a span up to the end handle ends it there; one from the start
        # handle is where it begins
        _deck(rig, "d.cuts = [[1000, 1600], [2800, 3500]]")
        rig.key_until("space", lambda: _deck(rig, "d.playing") is True, what="it playing again")
        seen = _positions(rig, 2)
        heard = [at for p, at in seen if p]
        assert heard and min(heard) >= 1550, "it played the span from the start handle: %r" % seen
        assert seen[-1][0] is False and max(heard) <= 3150, "it played on into the span to the end handle: %r" % seen
        # LOOP goes round, and skips the span every round
        _deck(rig, "d.cuts = [[1500, 2500]]")
        _press(rig, "LOOP", lambda: _deck(rig, "d.loop") is True, "LOOP lit")
        _click_in(rig, win)
        rig.key_until("space", lambda: _deck(rig, "d.playing") is True, what="it looping")
        # (1.5 s a round)
        seen = _positions(rig, 5)
        assert all(p for p, _ in seen), "the loop stopped: %r" % seen
        assert not [at for _, at in seen if 1650 <= at <= 2400], "the loop played the span cut out: %r" % seen
        assert _wraps(seen) >= 2, "it went round %d times in 5 s: %r" % (_wraps(seen), seen)
        # a span over all that is kept, while it loops: nothing is left to
        # play, so it stops (and does not run on past the end handle)
        _deck(rig, "d.cuts = [[900, 3600]]")
        seen = _positions(rig, 2.5)
        assert seen[-1][0] is False, "the loop played on with everything cut out: %r" % seen
        assert not [at for p, at in seen if p and at > 3700], "it played past the end handle with everything cut out: %r" % seen
        assert _deck(rig, "d.at") <= 3700, "it stopped at %d, past the end handle (3500)" % _deck(rig, "d.at")
        # and Space then plays nothing (L after it says the keys arrived)
        rig.key("space", "l")
        rig.wait_for(lambda: _deck(rig, "d.loop") is False, 3, what="L to put LOOP out")
        seen = _positions(rig, 1.5)
        assert not any(p for p, _ in seen), "Space played with everything cut out: %r" % seen
    finally:
        try:
            rig.probe("(d => { if (d) { d.loop = false; d.cuts = []; } })(%s)" % DECK)
        except RigError:
            pass
        _shut(rig)
    _errors(rig, mark)


def _stairs(rig):
    """Six seconds of tone, each 6 dB under the one before, so that a
    second says by its level which one of the file it is. Its path."""
    path = os.path.join(_home(rig), "Music", "rig-stairs", "stairs.wav")
    if not os.path.exists(path):
        os.makedirs(os.path.dirname(path), exist_ok=True)
        subprocess.run([_media_tool(rig, "ffmpeg"), "-v", "error", "-nostdin", "-y", "-f", "lavfi",
                        "-i", "aevalsrc=0.8*pow(0.5\\,floor(t))*sin(2*PI*440*t):s=44100:d=%g" % LENGTH, path], check=True, timeout=30)
    return path


def _seconds(rig, path, top, step=0.5):
    """Which second of the stairs each half second of `path` is."""
    n = round(_length(rig, path) / step)
    return [round((top - _peak(rig, path, i * step + 0.1, step - 0.2)) / 6.02) for i in range(n)]


def check_cut_closes_the_sound_up(rig):
    """CUT (the key, or Delete) takes the marked span out and closes the
    sound up, with a seam there and the clock and the waveform shorter;
    the file is not touched. Marks made after it, one over the seam too,
    are cut out of the right places of the file, which the copy shows.
    Ctrl+Z and Ctrl+Shift+Z go a cut at a time, the marks back with it,
    and RESET is one step that can be undone. CUT is dark with nothing
    marked, and with too little left."""
    path = _stairs(rig)
    _clear(path)
    out = os.path.splitext(path)[0] + "-trim.wav"
    before = _sum(path)
    top = _peak(rig, path, 0, 0.9)
    _shut(rig)
    mark = rig.mark()
    enabled = "root.find(%s, 'text', '%%s')?.enabled" % PANE
    try:
        win = _open_on(rig, path)
        _click_in(rig, win)
        whole = _deck(rig, "d.total")
        assert abs(whole - 6000) < 50, whole
        assert [rig.probe(enabled % k) for k in ("CUT", "UNMARK", "UNDO", "REDO")] == [False] * 4
        _drag_strip(rig, 1000, 2000)
        rig.wait_for(lambda: _near(_deck(rig, "d.spans"), [[1000, 2000]]), 5, what="a span over the second second")
        # (to the millisecond from here on)
        _deck(rig, "d.cuts = [[1000, 2000]]")
        _press(rig, "CUT", lambda: _deck(rig, "d.taken") == [[1000, 2000]], "the span cut out")
        assert _deck(rig, "[d.total, d.inAt, d.outAt, d.spans.length, d.keptLength]") == [whole - 1000, 0, whole - 1000, 0, whole - 1000]
        assert _deck(rig, "d.seams") == [1000]
        assert rig.probe("root.find(%s, 'objectName', 'soundTrimSeam')?.visible" % PANE) is True, "no seam drawn"
        assert rig.spot("text", "00:01.0", top=PANE), "CUT OUT does not read 00:01.0"
        assert _deck(rig, "[d.shown(1500), d.shown(3000), d.inFile(1000, false), d.inFile(1000, true), d.inFile(2500, false)]") == [1000, 2000, 2000, 1000, 3500]
        # what is drawn either side of the seam: the first second and the
        # third, a quarter as loud
        assert _deck(rig, "[d.loudest(600, 990) > 0.9, Math.abs(d.loudest(1010, 1900) - 0.25) < 0.03]") == [True, True]
        # drawn on the shorter sound, 2 s to 3 s is the file's fourth second
        _drag_strip(rig, 2000, 3000)
        rig.wait_for(lambda: _near(_deck(rig, "d.spans"), [[2000, 3000]]), 5, what="a span on the shorter sound")
        _deck(rig, "d.cuts = [[2000, 3000]]")
        _click_in(rig, win)
        rig.key_until("Delete", lambda: _deck(rig, "d.taken") == [[1000, 2000], [3000, 4000]], what="Delete to cut it out")
        # and one over the first seam, which is half a second either side
        _deck(rig, "d.cuts = [[500, 1500]]")
        rig.shot("soundtrim-cut-marked")
        rig.key_until("Delete", lambda: _deck(rig, "d.taken") == [[500, 2500], [3000, 4000]], what="the third cut, over the seam")
        assert _deck(rig, "[d.total, d.seams]") == [whole - 3000, [500, 1000]]
        rig.shot("soundtrim-cut")
        assert _sum(path) == before, "a cut changed the file"
        assert not os.path.exists(out), "a cut wrote a file"
        # SAVE, with one more span only marked: that is cut as well
        _deck(rig, "d.cuts = [[2500, 3000]]")
        rig.key_until("ctrl+s", lambda: os.path.exists(out), timeout=10, what="the copy written")
        rig.wait_for(lambda: _deck(rig, "d.saved") == out, 10, what="the deck to say it is saved")
        assert abs(_length(rig, out) - 2.5) < 0.05, _length(rig, out)
        assert _seconds(rig, out, top) == [0, 2, 4, 4, 5], "the copy is made of the seconds %r" % _seconds(rig, out, top)
        assert _sum(path) == before, "SAVE changed the file"
        # a cut at a time back, what it took marked again, and forward
        _deck(rig, "d.cuts = []")
        rig.key_until("ctrl+z", lambda: _deck(rig, "d.taken") == [[1000, 2000], [3000, 4000]], what="Ctrl+Z to undo a cut")
        assert _deck(rig, "[d.spans, d.outAt === d.total]") == [[[500, 1500]], True], _deck(rig, "d.spans")
        rig.key_until("ctrl+shift+z", lambda: _deck(rig, "d.taken") == [[500, 2500], [3000, 4000]], what="Ctrl+Shift+Z to do it again")
        assert _deck(rig, "d.spans") == []
        for want in ([[1000, 2000], [3000, 4000]], [[1000, 2000]], []):
            n = len(_deck(rig, "d.undos"))
            _press(rig, "UNDO", lambda: len(_deck(rig, "d.undos")) == n - 1, "UNDO to go a step back")
            assert _deck(rig, "d.taken") == want, _deck(rig, "d.taken")
        assert rig.probe(enabled % "UNDO") is False, "UNDO lit with nothing to undo"
        assert _deck(rig, "[d.total, d.outAt]") == [whole, whole]
        _press(rig, "REDO", lambda: _deck(rig, "d.taken") == [[1000, 2000]], "REDO")
        # RESET brings everything back, and is a step itself
        _press(rig, "RESET", lambda: _deck(rig, "d.taken") == [], "RESET")
        assert _deck(rig, "[d.total, d.inAt, d.outAt, d.spans.length]") == [whole, 0, whole, 0]
        _press(rig, "UNDO", lambda: _deck(rig, "d.taken") == [[1000, 2000]], "UNDO of RESET")
        # an end cut off with the handle on it is at the end again after
        # it is undone; and nearly everything can't be cut out
        _deck(rig, "d.cuts = [[4000, 5000]]")
        rig.key_until("Delete", lambda: _deck(rig, "[d.total, d.outAt, d.seams]") == [whole - 2000, whole - 2000, [1000]], what="the end cut off")
        rig.key_until("ctrl+z", lambda: _deck(rig, "[d.total, d.outAt]") == [whole - 1000, whole - 1000], what="the end back")
        _deck(rig, "d.cuts = [[0, d.total - 50]]")
        assert rig.probe(enabled % "CUT") is False, "CUT lit with 50 ms left"
    finally:
        _shut(rig)
        _clear(path)
    _errors(rig, mark)


def check_play_goes_over_a_cut(rig):
    """PLAY on a sound with a stretch cut out goes over it, and its clock
    is the shorter sound's: no jump in it, and it stops at its end. LOOP
    goes round the shorter sound, and a cut made while it plays does not
    stop it or send it back."""
    path = _tone(rig)
    _shut(rig)
    mark = rig.mark()
    try:
        win = _open_on(rig, path)
        if not _deck(rig, "d.canPlay"):
            raise Skip("no Qt Multimedia in the package: PLAY is not there")
        _deck(rig, "[d.cuts = [[1000, 4000]], d.cut(), d.setIn(500), d.setOut(1800)]")
        assert _deck(rig, "[d.inAt, d.outAt, d.fileIn, d.fileOut]") == [500, 1800, 500, 4800]
        media = MEDIA + "?.position"
        _click_in(rig, win)
        rig.key_until("space", lambda: _deck(rig, "d.playing") is True, what="it playing")
        seen, where = [], []
        end = time.monotonic() + 2.2
        while time.monotonic() < end:
            on, at, pos = rig.probe("(d => [d.playing, d.at, %s])(%s)" % (media, DECK))
            seen.append([on, at])
            if on:
                where.append(pos)
        assert not [p for p in where if 1200 <= p <= 3900], "it played what was cut out: %r" % where
        assert min(where) < 1000 and max(where) > 4000, "it did not play both sides: %r" % where
        assert not _wraps(seen) and max(at for _, at in seen) <= 2300, "its clock is not the shorter sound's: %r" % seen
        assert seen[-1][0] is False, "it did not stop at the end handle: %r" % seen
        # round and round, and a cut under it
        _deck(rig, "[d.loop = true, d.toggle()]")
        seen = _positions(rig, 3.5)
        assert all(p for p, _ in seen) and _wraps(seen) >= 1, "it did not go round: %r" % seen
        _deck(rig, "[d.cuts = [[600, 700]], d.cut()]")
        assert _deck(rig, "[d.taken.length, d.outAt]") == [2, 1700]
        seen = _positions(rig, 2.5)
        assert all(p for p, _ in seen) and _wraps(seen) >= 1, "a cut stopped the loop: %r" % seen
        assert all(400 <= at <= 2200 for _, at in seen), "it strayed after the cut: %r" % seen
    finally:
        try:
            rig.probe("(d => { if (d) { d.loop = false; d.stop(); } })(%s)" % DECK)
        except RigError:
            pass
        _shut(rig)
    _errors(rig, mark)


# The playhead's every place, [time, place] in ms, and the player's
# reports, kept in an object of the check's own (made anew by each WATCH).
WATCH = """(d => { const w = root.make("import QtQuick; QtObject { property var deck: null; property var places: []; property int reports: 0; readonly property Connections c: Connections { target: deck; function onHeadChanged(): void { places.push([Date.now(), deck.head]); } function onReportedChanged(): void { reports++; } } }"); w.deck = d; return true; })(%s)""" % DECK
WATCHED = "root.made[root.made.length - 1]"


def check_playhead_moves_at_every_frame(rig):
    """While it plays the line across the waveform moves at every frame of
    the screen, not at the player's reports alone: many small steps, never
    back, as fast as the sound, and it stays with the player. Stopped, on
    a deck nobody sees, or with nothing to play, nothing ticks."""
    path = _tone(rig)
    _shut(rig)
    mark = rig.mark()
    try:
        win = _open_on(rig, path)
        if not _deck(rig, "d.canPlay"):
            raise Skip("no Qt Multimedia in the package: PLAY is not there")
        assert _deck(rig, "d.gliding") is False, "it ticks before anything plays"
        _click_in(rig, win)
        assert rig.probe(WATCH) is True
        rig.key_until("space", lambda: _deck(rig, "d.playing") is True, what="it playing")
        assert _deck(rig, "d.gliding") is True, "it plays and the line does not run"
        time.sleep(2.5)
        steps, reports, head, at = rig.probe("(d => [%s.places, %s.reports, d.head, d.at])(%s)" % (WATCHED, WATCHED, DECK))
        assert abs(head - at) < 200, "the line is at %d, the sound at %d" % (head, at)
        # (the first half second, as the player gets going, left out)
        steps = [s for s in steps if s[0] > steps[0][0] + 500]
        took = steps[-1][0] - steps[0][0]
        rate = len(steps) * 1000 / took
        assert rate > 30 and len(steps) > reports * 2, "%d places in %d ms (%.0f a second), %d reports" % (len(steps), took, rate, reports)
        moves = [b[1] - a[1] for a, b in zip(steps, steps[1:])]
        assert min(moves) >= 0, "the line went back: %r" % min(moves)
        assert abs(sum(moves) / took - 1) < 0.12, "the line went %.0f ms in %d ms" % (sum(moves), took)
        # the line itself is where `head` says
        off = _deck(rig, "(s => root.find(s, 'objectName', 'soundTrimHead').x + 1 - s.at(d.head))(root.find(d, 'objectName', 'soundTrimStrip'))")
        assert abs(off) < 1, off
        # nobody sees it: no tick, and it plays on
        _deck(rig, "d.visible = false")
        assert _deck(rig, "[d.playing, d.gliding]") == [True, False], "it ticks unseen"
        _deck(rig, "d.visible = true")
        assert _deck(rig, "[d.gliding, Math.abs(d.head - d.at) < 250]") == [True, True], "seen again, the line is not with the sound"
        rig.key_until("space", lambda: _deck(rig, "d.playing") is False, what="Space to stop it")
        n = rig.probe(WATCHED + ".places.length")
        time.sleep(0.5)
        assert _deck(rig, "d.gliding") is False and rig.probe(WATCHED + ".places.length") == n, "it ticks after it stopped"
        # over a marked span it does not run into it: held at its start,
        # then on from its end
        _deck(rig, "[d.cuts = [[1000, 2000]], d.setOut(3000)]")
        rig.probe(WATCH)
        _deck(rig, "d.toggle()")
        time.sleep(1.8)
        seen = [h for _, h in rig.probe(WATCHED + ".places")]
        inside = [h for h in seen if 1040 < h < 1960]
        assert not inside, "the line ran into the span: %r" % inside
        assert max(seen) > 2100, "the line did not go on after the span: %r" % max(seen)
        _deck(rig, "d.stop()")
        return "%.0f places a second, %d reports in 2.5 s" % (rate, reports)
    finally:
        _shut(rig)
    _errors(rig, mark)


def _slide_point(rig, db):
    """Where on the screen the volume slide's cap is at `db`."""
    at = rig.probe("(s => { const p = s.mapToItem(null, s.width / 4, s.yOf(%g)); return [p.x, p.y]; })(root.find(%s, 'objectName', 'soundTrimLevel'))" % (db, PANE))
    x, y = _rect(rig)[:2]
    return round(x + at[0]), round(y + at[1])


def _kind(rig, path):
    """The codec, sample format and bit depth of the file's sound."""
    out = subprocess.run([_media_tool(rig, "ffprobe"), "-v", "error", "-select_streams", "a:0", "-show_entries", "stream=codec_name,sample_fmt,bits_per_raw_sample",
                          "-of", "default=nw=1:nk=1", path], capture_output=True, text=True, timeout=20)
    return out.stdout.split()


def _saved_at(rig, path, level, start=1250):
    """A copy of `path` from `start` ms, saved at `level` dB: its path."""
    stem, ext = os.path.splitext(path)
    out = stem + "-trim" + ext
    if os.path.exists(out):
        os.remove(out)
    _deck(rig, "[d.setIn(%d), d.setLevel(%g), d.saved = '', d.save('ask')]" % (start, level))
    rig.wait_for(lambda: _deck(rig, "d.saved") == out, 15, what="the copy at %g dB" % level)
    return out


def check_level_slide_turns_it_down(rig):
    """The slide beside the waveform: dragged, stepped by the wheel and by
    Up and Down, back at the top by a double click, 0 and RESET, and never
    over the sound's own level. The player is turned down with it at once,
    in the fade as well, the waveform sinks, and the readings say how far."""
    path = _tone(rig)
    _shut(rig)
    mark = rig.mark()
    try:
        win = _open_on(rig, path)
        assert _deck(rig, "[d.level, d.gain, d.changed]") == [0, 1, False]
        rig.drag(_slide_point(rig, 0), _slide_point(rig, -12))
        rig.wait_for(lambda: abs(_deck(rig, "d.level") + 12) < 0.6, 5, what="the slide dragged to -12 dB")
        assert _deck(rig, "[d.changed, d.trimmed, d.inAt, d.cuts.length]") == [True, False, 0, 0], "the drag moved more than the level"
        # the rail pressed brings the cap there, and the bottom is silence
        rig.click(*_slide_point(rig, -60))
        rig.wait_for(lambda: _deck(rig, "[d.level, d.gain]") == [-60, 0], 5, what="silence at the bottom")
        assert rig.spot("text", "SILENT", top=PANE), "LEVEL does not read SILENT"
        time.sleep(0.6)
        x, y = _slide_point(rig, -24)
        rig.click(x, y)
        rig.pointer.click(x, y)
        rig.wait_for(lambda: _deck(rig, "d.level") == 0, 5, what="a double click to put it back")
        # the wheel, a dB a notch
        rig.wheel(3)
        rig.wait_for(lambda: _deck(rig, "d.level") == -3, 5, what="three notches down")
        rig.wheel(-5)
        rig.wait_for(lambda: _deck(rig, "d.level") == 0, 5, what="the wheel up, held at the sound's own level")
        # the keys
        _click_in(rig, win)
        rig.key_until("Down", lambda: _deck(rig, "d.level") == -1, what="Down to take a dB off")
        rig.key("shift+Down", "Up")
        rig.wait_for(lambda: _deck(rig, "d.level") == -6, 5, what="Shift+Down and Up")
        assert rig.spot("text", "-6 dB · 50%", top=PANE), "LEVEL does not read -6 dB"
        assert _deck(rig, "d.inAt") == 0, "Down moved a handle"
        rig.shot("soundtrim-level")
        if _deck(rig, "d.canPlay"):
            volume = PLAYER + "?.item?.volume"
            assert abs(rig.probe(volume) - 0.501) < 0.01, "the player is at %r" % rig.probe(volume)
            _deck(rig, "d.toggle()")
            rig.wait_for(lambda: _deck(rig, "d.at > 300"), 10, what="it playing")
            assert abs(rig.probe(volume) - 0.501) < 0.01, "playing, the player is at %r" % rig.probe(volume)
            _deck(rig, "d.setLevel(-20)")
            assert abs(rig.probe(volume) - 0.1) < 0.001, "the player did not follow at once: %r" % rig.probe(volume)
            _deck(rig, "d.stop()")
        rig.key("0")
        rig.wait_for(lambda: _deck(rig, "d.level") == 0, 5, what="0 to put it back")
        _deck(rig, "d.setLevel(-9)")
        _press(rig, "RESET", lambda: _deck(rig, "d.level") == 0, "RESET to put it back")
    finally:
        _shut(rig)
    _errors(rig, mark)


def check_level_is_written(rig):
    """SAVE writes the sound at the slide's level, with a span cut out and
    with FADE too, at the depth the file has; silence is silent; at its
    own level the copy is the very one a cut made before the slide was
    there; and SAVE OVER writes it in the file itself, the slide then back
    at the top."""
    path = _tone(rig)
    _clear(path)
    before = _sum(path)
    ffmpeg = _media_tool(rig, "ffmpeg")
    flac = os.path.join(_home(rig), "Music", "rig-level", "tone.flac")
    os.makedirs(os.path.dirname(flac), exist_ok=True)
    subprocess.run([ffmpeg, "-v", "error", "-nostdin", "-y", "-i", path, "-sample_fmt", "s16", flac], check=True, timeout=30)
    _shut(rig)
    mark = rig.mark()
    try:
        _open_on(rig, path)
        own = _peak(rig, path, 4, 1)
        out = _saved_at(rig, path, 0)
        plain = os.path.join(_home(rig), "plain.wav")
        subprocess.run([ffmpeg, "-v", "error", "-nostdin", "-y", "-ss", "1.250", "-i", path, "-t", "4.750", "-map", "0:a:0", "-map_metadata", "0", "-c:a", "pcm_s16le", plain], check=True, timeout=30)
        assert _sum(out) == _sum(plain), "at its own level the copy is not the plain cut"
        out = _saved_at(rig, path, -12)
        assert abs(_peak(rig, out, 3, 1) - (own - 12)) < 0.1, (own, _peak(rig, out, 3, 1))
        assert abs(_length(rig, out) - 4.75) < 0.01, _length(rig, out)
        out = _saved_at(rig, path, -60)
        assert _peak(rig, out, 0, 4) < -90, "silence reads %r dB" % _peak(rig, out, 0, 4)
        _deck(rig, "[d.cuts = [[3000, 4000]], d.fade = true]")
        out = _saved_at(rig, path, -6)
        assert abs(_length(rig, out) - 3.75) < 0.01, _length(rig, out)
        assert abs(_peak(rig, out, 2.2, 0.6) - (own - 6)) < 0.1, "with a span and a fade: %r" % _peak(rig, out, 2.2, 0.6)
        assert _peak(rig, out, 3.72, 0.03) < own - 18, "no fade with the level"
        assert _sum(path) == before, "the tone changed"

        _open_on(rig, flac)
        assert _deck(rig, "d.level") == 0, "the last file's level went on to this one"
        out = _saved_at(rig, flac, -6, 0)
        assert _kind(rig, out) == _kind(rig, flac), (_kind(rig, out), _kind(rig, flac))
        _deck(rig, "[d.setLevel(-6), d.save('self')]")
        rig.wait_for(lambda: _deck(rig, "d.saved") == flac and _deck(rig, "d.ready"), 20, what="the file saved over")
        assert _deck(rig, "[d.level, d.changed]") == [0, False], _deck(rig, "[d.level, d.changed]")
        assert abs(_peak(rig, flac, 4, 1) - (own - 6)) < 0.1, _peak(rig, flac, 4, 1)
    finally:
        _shut(rig)
        _clear(path)
        shutil.rmtree(os.path.dirname(flac), ignore_errors=True)
    _errors(rig, mark)


@on_rig(config={"appearance": {"fontScale": 1.2}}, size=(1000, 700))
def check_level_slide_fits_a_small_window(rig):
    """On a small screen at text scale 1.2 the slide and its marks stand
    inside the window, clear of the waveform's end and of each other, and
    a press on the rail lands on the level drawn there."""
    path = _tone(rig)
    _shut(rig)
    mark = rig.mark()
    try:
        win = _open_on(rig, path)
        _click_in(rig, win)
        slide = "root.find(%s, 'objectName', 'soundTrimLevel')" % PANE
        right, wide, wave = rig.probe("(s => { const p = s.mapToItem(null, s.width, 0), w = s.parent.mapToItem(null, s.parent.width, 0); return [p.x, %s.width, p.x - s.width - w.x]; })(%s)" % (PANE, slide))
        assert right <= wide and wave > 4, "the slide ends at %r of %r, %r from the waveform" % (right, wide, wave)
        marks = rig.probe("(s => { const out = []; for (const c of s.children) if (c.modelData !== undefined) { const t = c.children[1], p = t.mapToItem(s, 0, 0); out.push([p.x + t.width, p.y, p.y + t.height]); } return [s.width, out]; })(%s)" % slide)
        assert len(marks[1]) == 6 and all(m[0] <= marks[0] + 0.5 for m in marks[1]), marks
        assert all(a[2] <= b[1] + 6 for a, b in zip(marks[1], marks[1][1:])), "marks over each other: %r" % marks
        rig.click(*_slide_point(rig, -12))
        rig.wait_for(lambda: abs(_deck(rig, "d.level") + 12) < 0.6, 5, what="the rail pressed at -12 dB")
        rig.shot("soundtrim-level-small")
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


# ---- what the review found ---------------------------------------------


def _made(rig, path, *args):
    """A test file made once by ffmpeg, with `args` (its inputs and
    options) before the path. Returns the path."""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    if not os.path.exists(path):
        subprocess.run([_media_tool(rig, "ffmpeg"), "-v", "error", "-nostdin", "-y"] + list(args) + [path], check=True, timeout=60)
    return path


def _long(rig):
    """Three hours of a hum as a small MP3 (ten minutes made, then
    joined end to end), so a read of it takes a good while. Kept out of
    ~/Music, so the list need not look at it."""
    d = os.path.join(_home(rig), "rig-long")
    path = os.path.join(d, "long.mp3")
    if os.path.exists(path):
        return path
    # (no header that gives a length: the file's is worked out from its
    # bit rate, and so is the whole three hours)
    part = _made(rig, os.path.join(d, "part.mp3"), "-f", "lavfi", "-i", "sine=frequency=220:duration=600:sample_rate=16000", "-ac", "1",
                 "-c:a", "libmp3lame", "-b:a", "32k", "-write_xing", "0", "-id3v2_version", "0")
    with open(part, "rb") as f:
        frames = f.read()
    with open(path + ".part", "wb") as f:
        for _ in range(18):
            f.write(frames)
    os.replace(path + ".part", path)
    return path


def _users(path):
    """The processes whose command line names `path` (read from /proc,
    nothing more)."""
    found = []
    for pid in os.listdir("/proc"):
        if not pid.isdigit():
            continue
        try:
            with open("/proc/%s/cmdline" % pid, "rb") as f:
                args = f.read().split(b"\0")
        except OSError:
            continue
        if path.encode() in args:
            found.append((int(pid), b" ".join(args[:3]).decode(errors="replace")))
    return found


def _ffmpegs(path):
    return [p for p in _users(path) if "ffmpeg" in p[1]]


def check_leaving_a_read_stops_its_ffmpeg(rig):
    """A waveform still being read when another file is opened, or when
    the window is shut, takes its ffmpeg with it: no long decode is left
    running on its own."""
    long, path = _long(rig), _tone(rig)
    _shut(rig)
    mark = rig.mark()
    try:
        rig.ipc("instruments", "soundtrimfile", long)
        _window(rig)
        rig.wait_for(lambda: _ffmpegs(long), 15, what="ffmpeg reading the long file")
        rig.ipc("instruments", "soundtrimfile", path)
        # (a read of it takes some seconds: left running, it is still there)
        rig.wait_for(lambda: not _ffmpegs(long), 1.5, what="the long file's ffmpeg to stop: %r" % _ffmpegs(long))
        rig.wait_probe("(%s)?.ready === true" % DECK, True, 20)
        assert abs(_deck(rig, "d.total") - LENGTH * 1000) < 50, "the tone's length is not the one read"
        # and shut while it reads
        rig.ipc("instruments", "soundtrimfile", long)
        rig.wait_for(lambda: _ffmpegs(long), 15, what="ffmpeg reading the long file again")
        rig.ipc("instruments", "close")
        rig.wait_for(lambda: not _ffmpegs(long), 1.5, what="the long file's ffmpeg to stop with the window: %r" % _ffmpegs(long))
        _gone(rig)
    finally:
        _shut(rig)
    _errors(rig, mark)


def check_a_cut_of_another_file_is_not_this_ones(rig):
    """A cut that ends while the window shows another file does not say
    SAVED there; while it is made, that file's line says another file is
    being saved."""
    long, path = _long(rig), _tone(rig)
    out = os.path.join(os.path.dirname(long), "long-trim.mp3")
    if os.path.exists(out):
        os.remove(out)
    _shut(rig)
    mark = rig.mark()
    try:
        _open_on(rig, path)
        # half an hour of the long file, encoded again: some seconds
        rig.probe("Instruments.cutSound(%r, 0, 1800, false, 'ask')" % long)
        rig.wait_probe("Instruments.soundTrimBusy", True, 5)
        rig.wait_for(lambda: rig.spot("text", "STILL SAVING A CUT OF LONG.MP3", top=PANE), 5, what="the line to say another file is being saved")
        assert rig.probe("Instruments.soundTrimBusy"), "the cut ended too soon to tell"
        rig.wait_probe("Instruments.soundTrimBusy", False, 60)
        assert os.path.exists(out), "the long file's cut was not written"
        time.sleep(0.3)
        assert _deck(rig, "d.saved") == "", "the tone's deck says it saved %r" % _deck(rig, "d.saved")
        assert not rig.spot("text", "SAVED: LONG-TRIM.MP3", top=PANE), "the tone's deck shows the long file's save"
    finally:
        _shut(rig)
        rig.wait_probe("Instruments.soundTrimBusy", False, 60)
        if os.path.exists(out):
            os.remove(out)
    _errors(rig, mark)


def check_a_fault_goes_with_its_file(rig):
    """Why one file could not be played is not said of the next one."""
    path = _tone(rig)
    bad = os.path.join(_home(rig), "rig-bad", "notaudio.mp3")
    os.makedirs(os.path.dirname(bad), exist_ok=True)
    with open(bad, "w") as f:
        f.write("this is not a sound\n" * 50)
    _shut(rig)
    mark = rig.mark()
    try:
        rig.ipc("instruments", "soundtrimfile", bad)
        _window(rig)
        rig.wait_for(lambda: _deck(rig, "d.canPlay") is not None, 10, what="the deck")
        if not _deck(rig, "d.canPlay"):
            raise Skip("no Qt Multimedia in the package: PLAY is not there")
        rig.wait_for(lambda: _deck(rig, "d.fault"), 15, what="the player to fault on a file that is not a sound")
        rig.wait_probe("(%s)?.note" % DECK, "There is no sound in it", 15)
        rig.ipc("instruments", "soundtrimfile", path)
        rig.wait_probe("(%s)?.ready === true" % DECK, True, 20)
        time.sleep(1)
        assert _deck(rig, "d.fault") == "", "the tone reads the other file's fault: %r" % _deck(rig, "d.fault")
    finally:
        _shut(rig)
    # (the player's own complaint about the file that is not a sound)
    time.sleep(0.4)
    lines = [l for l in rig.log_errors(since=mark) if "notaudio" not in l and "ffmpeg" not in l.lower()]
    assert not lines, "%d error lines:\n%s" % (len(lines), "\n".join(lines[:12]))


def check_a_videos_sound_is_cut_from_the_recordings(rig):
    """The list takes the screen recordings (videos) and only there; a
    video whose sound is shorter than its picture is read for as long as
    the sound; its cut is the sound alone, as <name>-trim.m4a."""
    _tone(rig)
    home = _home(rig)
    rec = os.path.join(home, "Videos", "Recordings", "Recording_rig.mp4")
    if rig.probe("Instruments.recordingDir"):
        raise Skip("recording.directory is set in the rig")
    clip = os.path.join(home, "Music", "rig-video", "clip.mp4")
    pic = ["-f", "lavfi", "-i", "testsrc=duration=10:size=64x48:rate=10", "-f", "lavfi", "-i", "sine=frequency=330:duration=3", "-map", "0:v", "-map", "1:a", "-c:v", "mpeg4", "-c:a", "aac"]
    _made(rig, rec, *pic)
    _made(rig, clip, *pic)
    out = os.path.join(os.path.dirname(rec), "Recording_rig-trim.m4a")
    if os.path.exists(out):
        os.remove(out)
    before = _sum(rec)
    _shut(rig)
    mark = rig.mark()
    try:
        rig.ipc("instruments", "soundtrim")
        _window(rig)
        names = PANE + "?.fileList?.files.map(f => f.path) ?? []"
        rig.wait_for(lambda: rec in rig.probe(names), 15, what="the recording in the list")
        assert clip not in rig.probe(names), "a video in ~/Music is listed"
        rig.probe("Instruments.openSoundTrim(%r)" % rec)
        rig.wait_probe("(%s)?.ready === true" % DECK, True, 20)
        total = _deck(rig, "d.total")
        assert abs(total - 3000) < 100, "the recording's sound reads %d ms, not 3000" % total
        rig.probe("%s.setIn(500)" % DECK)
        rig.probe("%s.save('ask')" % DECK)
        rig.wait_for(lambda: _deck(rig, "d.saved") == out, 20, what="the sound saved as %s" % out)
        assert abs(_length(rig, out) - 2.5) < 0.06, _length(rig, out)
        streams = subprocess.run([_media_tool(rig, "ffprobe"), "-v", "error", "-show_entries", "stream=codec_type", "-of", "csv=p=0", out], capture_output=True, text=True, timeout=20).stdout.split()
        assert streams == ["audio"], streams
        assert _sum(rec) == before, "the recording changed"
    finally:
        _shut(rig)
        if os.path.exists(out):
            os.remove(out)
    _errors(rig, mark)


def check_a_name_with_no_end_saves_as_its_kind(rig):
    """A WAV whose name has no ending is saved as <name>-trim.wav."""
    path = _tone(rig)
    take = os.path.join(_home(rig), "Music", "rig-noext", "take")
    os.makedirs(os.path.dirname(take), exist_ok=True)
    shutil.copyfile(path, take)
    out = take + "-trim.wav"
    if os.path.exists(out):
        os.remove(out)
    _shut(rig)
    mark = rig.mark()
    try:
        _open_on(rig, take)
        rig.probe("%s.setIn(1000)" % DECK)
        rig.probe("%s.save('ask')" % DECK)
        rig.wait_for(lambda: _deck(rig, "d.saved") == out, 15, what="the copy saved as take-trim.wav")
        assert abs(_length(rig, out) - 5.0) < 0.01, _length(rig, out)
        assert sorted(os.listdir(os.path.dirname(take))) == ["take", "take-trim.wav"], os.listdir(os.path.dirname(take))
    finally:
        _shut(rig)
    _errors(rig, mark)


def check_a_folder_it_cannot_write_says_so(rig):
    """In a folder it can't write in, SAVE writes nothing and says
    "Couldn't write beside the file"."""
    path = _tone(rig)
    d = os.path.join(_home(rig), "Music", "rig-ro")
    src = os.path.join(d, "t.wav")
    os.makedirs(d, exist_ok=True)
    os.chmod(d, 0o755)
    shutil.copyfile(path, src)
    os.chmod(d, 0o555)
    toast = "Toasts.toasts.filter(t => t.title === 'Sound not trimmed').map(t => t.message)"
    _shut(rig)
    mark = rig.mark()
    try:
        rig.probe("Toasts.dismissTitled('Sound not trimmed')")
        _open_on(rig, src)
        rig.probe("%s.setIn(1000)" % DECK)
        rig.probe("%s.save('ask')" % DECK)
        said = rig.wait_for(lambda: rig.probe(toast), 15, what="the toast")
        assert said == ["Couldn't write beside the file"], said
        assert os.listdir(d) == ["t.wav"], os.listdir(d)
    finally:
        os.chmod(d, 0o755)
        rig.probe("Toasts.dismissTitled('Sound not trimmed')")
        _shut(rig)
    _errors(rig, mark)


def check_a_relative_path_is_from_home(rig):
    """`soundtrimfile Music/...` (no / or ~) is taken from the home
    folder, not from wherever the shell was started."""
    path = _tone(rig)
    _shut(rig)
    mark = rig.mark()
    try:
        rig.ipc("instruments", "soundtrimfile", "Music/rig-tones/tone.wav")
        _window(rig)
        rig.wait_probe("Instruments.soundTrimFile", path, 5)
        rig.wait_probe("(%s)?.ready === true" % DECK, True, 20)
    finally:
        _shut(rig)
    _errors(rig, mark)


def check_it_opens_from_its_desktop_entry(rig):
    """The package's criticality-soundtrim.desktop is kept out of menus and
    names no kind of file (it would be a candidate for the default without
    being asked), and what its Exec runs opens a file from the folder it
    was called in: `crit-shell soundtrim`, the package's own wrapper
    pointed at the rig's shell. A second file takes the first one's place."""
    entry = os.path.join(rig.pkg, "share", "applications", ENTRY)
    with open(entry) as f:
        keys = dict(line.rstrip("\n").split("=", 1) for line in f if "=" in line and not line.startswith("#"))
    assert keys.get("Type") == "Application" and keys.get("NoDisplay") == "true", keys
    assert "MimeType" not in keys, keys["MimeType"]
    assert shlex.split(keys["Exec"]) == [os.path.join(rig.pkg, "bin", "crit-shell"), "soundtrim", "%f"], keys["Exec"]
    path, other = _tone(rig), _tone(rig, "tone two.wav")
    _shut(rig)
    mark = rig.mark()
    try:
        for cwd, arg, want in ((os.path.dirname(path), "tone.wav", path), (rig.home, other, other)):
            r = subprocess.run([rig.wrapper, "soundtrim", arg], cwd=cwd, env=rig.env(), stdin=subprocess.DEVNULL,
                               stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=30)
            assert r.returncode == 0, r.stdout
            rig.wait_probe("Instruments.soundTrimFile", want, 10)
            _window(rig)
            rig.wait_probe("(%s)?.ready === true" % DECK, True, 20)
    finally:
        _shut(rig)
        os.remove(other)
    _errors(rig, mark)


def _default(rig, kind):
    """What opens `kind`, as xdg-open and GLib find it: [the entry each
    says], fewer where a tool is missing."""
    env = dict(rig.env(), LC_ALL="C")
    said = []
    gio = shutil.which("gio", path=env["PATH"])
    if gio:
        out = subprocess.run([gio, "mime", kind], env=env, capture_output=True, text=True, timeout=20).stdout
        m = re.search(r"^Default application for .*: (\S+)$", out, re.M)
        said.append(m.group(1) if m else "")
    xdg = shutil.which("xdg-mime", path=env["PATH"])
    if xdg:
        said.append(subprocess.run([xdg, "query", "default", kind], env=env, capture_output=True, text=True, timeout=20).stdout.strip())
    return said


def check_it_can_be_the_default_for_sound_files(rig):
    """tools.soundTrimDefault, off by default, puts the trimmer first for
    every kind of sound in the desktop's own list of defaults, and off
    again takes it out: a list of the user's is byte for byte as it was,
    and one the shell made is gone. mimeapps.list, a link to a file nobody
    can write as Home Manager's is, is never touched, and what it says
    counts again. A list that can't be written is left alone and said so."""
    config = os.path.join(rig.dir, "config")
    listed, usual = os.path.join(config, "hyprland-mimeapps.list"), os.path.join(config, "mimeapps.list")
    kept = os.path.join(rig.dir, "kept-mimeapps.list")
    apps = os.path.join(rig.dir, "data", "applications")
    os.makedirs(apps, exist_ok=True)
    mark = rig.mark()

    def turn(on):
        rig.write_config({"tools": {"soundTrimDefault": on}})
        rig.wait_probe("Config.tools.soundTrimDefault", on, 10)

    def text():
        try:
            with open(listed) as f:
                return f.read()
        except FileNotFoundError:
            return None

    # (what a desktop entry runs has to be there for xdg-mime)
    shutil.copy(os.path.join(rig.pkg, "share", "applications", ENTRY), apps)
    with open(os.path.join(apps, "rigplayer.desktop"), "w") as f:
        f.write("[Desktop Entry]\nType=Application\nName=Rig player\nExec=/bin/sh %f\nMimeType=audio/mpeg;audio/x-wav;audio/flac;\n")
    with open(kept, "w") as f:
        f.write("[Default Applications]\naudio/mpeg=rigplayer.desktop\naudio/x-wav=rigplayer.desktop\naudio/flac=rigplayer.desktop\n")
    os.chmod(kept, 0o444)
    os.symlink(kept, usual)
    before = _sum(kept)
    try:
        assert rig.probe("Config.tools.soundTrimDefault") is False, "it is on by default"
        assert text() is None, "a list was written with the setting off"
        turn(True)
        got = rig.wait_for(text, 5, what="the desktop's list")
        lines = got.splitlines()
        assert lines[0] == "[Default Applications]" and len(lines) > 15, got
        for kind in ("audio/x-wav", "audio/mpeg", "audio/flac", "audio/x-vorbis+ogg", "audio/x-opus+ogg", "audio/mp4", "audio/aac", "audio/x-aiff"):
            assert "%s=%s;" % (kind, ENTRY) in lines, (kind, got)
        for kind in ("audio/mpeg", "audio/x-wav", "audio/flac"):
            assert all(a == ENTRY for a in _default(rig, kind)), (kind, _default(rig, kind))
        turn(False)
        rig.wait_for(lambda: text() is None, 5, what="the shell's own list gone")
        assert all(a == "rigplayer.desktop" for a in _default(rig, "audio/mpeg")), _default(rig, "audio/mpeg")
        # a list of the user's: theirs stays, before, after and in between
        mine = "# mine\n[Added Associations]\naudio/mpeg=a.desktop;\n\n[Default Applications]\ntext/plain=b.desktop\naudio/mpeg=c.desktop;d.desktop\n# more\n\n[Other]\naudio/flac=e.desktop\n"
        with open(listed, "w") as f:
            f.write(mine)
        turn(True)
        got = rig.wait_for(lambda: ENTRY in text() and text(), 5, what="the trimmer in the user's list")
        assert "audio/mpeg=%s;c.desktop;d.desktop\n" % ENTRY in got and "text/plain=b.desktop\n" in got, got
        assert got.startswith("# mine\n[Added Associations]\naudio/mpeg=a.desktop;\n") and got.endswith("[Other]\naudio/flac=e.desktop\n"), got
        turn(False)
        rig.wait_for(lambda: text() == mine, 5, what="the user's list as it was")
        assert _sum(kept) == before and os.path.islink(usual), "mimeapps.list was touched"
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
        # one nobody can write
        os.remove(listed)
        locked = os.path.join(rig.dir, "locked")
        os.makedirs(locked)
        with open(os.path.join(locked, "list"), "w") as f:
            f.write(mine)
        os.chmod(os.path.join(locked, "list"), 0o444)
        os.chmod(locked, 0o555)
        os.symlink(os.path.join(locked, "list"), listed)
        turn(True)
        rig.wait_for(lambda: "What sound files open in is as it was" in json.dumps(rig.probe("Toasts.toasts.map(t => t.title)")), 5, what="a toast that says so")
        assert text() == mine and os.path.islink(listed), "a list nobody can write was replaced"
        turn(False)
        assert text() == mine and os.path.islink(listed)
    finally:
        turn(False)
        if os.path.isdir(os.path.join(rig.dir, "locked")):
            os.chmod(os.path.join(rig.dir, "locked"), 0o755)
        for p in (listed, usual, kept, os.path.join(apps, ENTRY), os.path.join(apps, "rigplayer.desktop")):
            if os.path.lexists(p):
                os.remove(p)
