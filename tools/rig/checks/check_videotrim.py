# tools/rig/checks/check_videotrim.py
"""TRIM VIDEO as a small editor (modules/tools/TrimWindow.qml, its deck and
TrimEdit.qml; plugin/src/videoplan.cpp and videoexport.cpp): spans cut out
of the middle, clips joined in their order, crop, speed, sound, size,
quality and a size in MB, each saved and the file judged: its length, its
streams and the colour of its frames. Then the names a save must not trip
over, what it never writes over, CANCEL and a failure cleaned up after, UNDO
and REDO, the preview going over the cuts and from clip to clip, the
window worked by pointer and keys, small and at large text, and the edit
back after a restart of the shell.

The test videos are made with ffmpeg in the rig's home: a second of each of
some colours, so the colour of a frame says which second of which clip it
is. The rig has no sound, so what is heard is the player's volume alone;
what is saved is measured."""

import json
import os
import re
import subprocess
import time

from check_soundtrim import _home, _media_tool, _sum, _users
from rig import RigError, on_rig

RIG = {"group": "videotrim", "timeout": 180, "split": 2}

TITLE = "Trim video"
PANE = "VideoTrim.pane"
EDIT = PANE + "?.edit"
DECK = PANE + "?.fileDeck"
RGB = {"red": (255, 0, 0), "lime": (0, 255, 0), "blue": (0, 0, 255), "yellow": (255, 255, 0), "cyan": (0, 255, 255),
       "magenta": (255, 0, 255), "white": (255, 255, 255), "black": (0, 0, 0)}


# ---- the test videos -----------------------------------------------------


def _ffmpeg(rig, *args):
    r = subprocess.run([_media_tool(rig, "ffmpeg"), "-v", "error", "-nostdin", "-y", *args], capture_output=True, text=True, timeout=90)
    assert r.returncode == 0, r.stderr[-800:]


def _dir(rig):
    d = os.path.join(_home(rig), "Videos", "rig-trims")
    os.makedirs(d, exist_ok=True)
    return d


def _video(rig, name, colours, size="320x240", rate="30", tone=440, sound_rate=44100, channels=2, codec=("-c:v", "libx264", "-preset", "ultrafast"), extra=()):
    """A second of each of `colours`, with a tone of `tone` Hz (0: with no
    sound at all). Returns its path."""
    path = os.path.join(_dir(rig), name)
    args = []
    for c in colours:
        args += ["-f", "lavfi", "-i", "color=%s:s=%s:r=%s:d=1" % (c, size, rate)]
    graph = "%sconcat=n=%d[v]" % ("".join("[%d]" % i for i in range(len(colours))), len(colours))
    if tone:
        args += ["-f", "lavfi", "-i", "sine=%d:d=%d:r=%d" % (tone, len(colours), sound_rate)]
    args += ["-filter_complex", graph, "-map", "[v]"]
    if tone:
        args += ["-map", "%d:a" % len(colours), "-ac", str(channels), "-c:a", "aac"]
    _ffmpeg(rig, *args, *codec, "-pix_fmt", "yuv420p", *extra, "file:" + path)
    return path


def _facts(rig, path):
    """{length, size, video: {...}, audio: {...} or None} of a file."""
    r = subprocess.run([_media_tool(rig, "ffprobe"), "-v", "error", "-count_frames", "-print_format", "json", "-show_streams", "-show_format", "file:" + path],
                       capture_output=True, text=True, timeout=60)
    assert r.returncode == 0, r.stderr
    d = json.loads(r.stdout)
    by = {s["codec_type"]: s for s in d["streams"]}
    return {"length": float(d["format"]["duration"]), "bytes": int(d["format"]["size"]), "video": by["video"], "audio": by.get("audio")}


def _colour(rig, path, at, where="iw/2:ih/2"):
    """The name of the colour of the frame `at` seconds, at a place in it."""
    r = subprocess.run([_media_tool(rig, "ffmpeg"), "-v", "error", "-nostdin", "-i", "file:" + path, "-ss", "%.4f" % at, "-frames:v", "1",
                        "-vf", "crop=8:8:%s:exact=1,scale=1:1" % where, "-f", "rawvideo", "-pix_fmt", "rgb24", "-"], capture_output=True, timeout=60)
    assert len(r.stdout) == 3, "no frame at %.2f s of %s: %s" % (at, path, r.stderr.decode()[-300:])
    return min(RGB, key=lambda n: sum((a - b) ** 2 for a, b in zip(RGB[n], r.stdout)))


def _colours(rig, path, times, where="iw/2:ih/2"):
    return [_colour(rig, path, t, where) for t in times]


def _loud(rig, path, start, length):
    """The loudest point of a stretch of the file's sound, in dB."""
    r = subprocess.run([_media_tool(rig, "ffmpeg"), "-v", "info", "-nostdin", "-i", "file:" + path, "-af",
                        "atrim=%g:%g,astats=measure_perchannel=none" % (start, start + length), "-vn", "-f", "null", "-"],
                       capture_output=True, text=True, timeout=60)
    m = re.findall(r"Peak level dB:\s*(-?[\d.]+|-inf)", r.stderr)
    assert m, r.stderr[-400:]
    return -200.0 if m[-1] == "-inf" else float(m[-1])


# ---- the window ----------------------------------------------------------


def _probe(rig, top, what):
    return rig.probe("(x => x ? (%s) : null)(%s)" % (what, top))


def _deck(rig, what):
    return _probe(rig, DECK, what)


def _edit(rig, what):
    return _probe(rig, EDIT, what)


def _do(rig, what, top=EDIT):
    """Something the edit (or the deck) does, `x`."""
    rig.probe("(x => { %s; return true; })(%s)" % (what, top))


def _shut(rig):
    try:
        rig.ipc("instruments", "close")
        if rig.probe("VideoTrim.busy"):
            rig.probe("(VideoTrim.cancel(), true)")
            rig.wait_probe("VideoTrim.busy", False, 10)
    except RigError:
        pass
    rig.wait_for(lambda: not [w for w in rig.windows() if w["title"] == TITLE], 15, what="the window to go")


def _clean(rig):
    for n in os.listdir(_dir(rig)):
        os.remove(os.path.join(_dir(rig), n))


def _rect(rig):
    """The window's place, once it holds still."""
    last = None
    for _ in range(30):
        now = [w["rect"] for w in rig.windows() if w["title"] == TITLE]
        if now and now[0] == last:
            return last
        last = now[0] if now else None
        time.sleep(0.15)
    return last


def _open_on(rig, *paths):
    """The window open on these videos, clip after clip."""
    rig.ipc("instruments", "trimfile", paths[0])
    rig.wait_for(lambda: [w for w in rig.windows() if w["title"] == TITLE], 20, what="the window")
    rig.wait_for(lambda: _edit(rig, "x.clips.map(c => c.path)") == [paths[0]], 20, what="the video read")
    for i, p in enumerate(paths[1:]):
        _do(rig, "x.add(%s, %d)" % (json.dumps(p), i))
    rig.wait_for(lambda: _edit(rig, "x.clips.map(c => c.path)") == list(paths), 20, what="the clips read")
    rig.wait_for(lambda: _deck(rig, "x.ready"), 10, what="the deck")


def _save(rig, over=False, timeout=60):
    """Saved, and VideoTrim's word on it: {source, path, over, why}."""
    assert _edit(rig, "x.canSave"), "nothing to save: %r" % _edit(rig, "[x.changed, x.plan, x.busy, x.trouble]")
    _do(rig, "VideoTrim.last = null; x.save(%s)%s" % (("true", "; x.save(true)") if over else ("false", "")), DECK)
    return rig.wait_for(lambda: rig.probe("VideoTrim.busy ? null : VideoTrim.last"), timeout, what="the save to end")


def _saved(rig, **kw):
    """Saved well: the file's path."""
    last = _save(rig, **kw)
    assert last["path"] and last["why"] == "", last
    return last["path"]


def _own(rig):
    """What lies in the videos' folder, dot files and all."""
    return sorted(os.listdir(_dir(rig)))


def _about(a, b, by):
    return abs(a - b) <= by


class _Scene:
    """Nothing open and nothing in the folder before and after, and no
    error line in between."""

    def __init__(self, rig, allow=()):
        self.rig, self.allow = rig, allow

    def __enter__(self):
        _shut(self.rig)
        _clean(self.rig)
        self.mark = self.rig.mark()

    def __exit__(self, kind, *_):
        try:
            _shut(self.rig)
            _clean(self.rig)
        except (RigError, OSError):
            if kind is None:
                raise
        if kind is None:
            time.sleep(0.3)
            lines = self.rig.log_errors(since=self.mark, allow=self.allow)
            assert not lines, "\n".join(lines[:12])


# ---- what is saved -------------------------------------------------------


def check_spans_are_cut_out_of_the_middle(rig):
    """Of red, green, blue, yellow, cyan and magenta the green and the
    yellow marked and cut: four seconds are left, in their order, sound and
    picture as long; the video itself is as it was and nothing else is left
    behind. What is marked and not yet cut goes too."""
    with _Scene(rig):
        path = _video(rig, "six.mp4", ["red", "lime", "blue", "yellow", "cyan", "magenta"])
        before = _sum(path)
        _open_on(rig, path)
        _do(rig, "x.change(0, {cuts: [[1000, 2000], [3000, 4000]]})")
        assert _edit(rig, "x.total") == 4000
        out = _saved(rig)
        assert out == os.path.join(_dir(rig), "six_edit.mp4"), out
        f = _facts(rig, out)
        assert f["video"]["nb_read_frames"] == "120" and _about(f["length"], 4, 0.05), f
        assert _about(float(f["audio"]["duration"]), 4, 0.05), f["audio"]
        want = ["red", "blue", "cyan", "magenta"]
        got = _colours(rig, out, [0.03, 0.95, 1.05, 1.95, 2.05, 2.95, 3.05, 3.9])
        assert got == [c for c in want for _ in (0, 1)], got
        # CUT, and then another span of what is closed up
        _do(rig, "x.cut(0); x.change(0, {cuts: [[500, 2500]]})")
        assert _edit(rig, "x.total") == 2000
        second = _saved(rig)
        assert second == os.path.join(_dir(rig), "six_edit2.mp4"), second
        got = _colours(rig, second, [0.45, 0.55, 0.95, 1.05, 1.9])
        assert got == ["red", "cyan", "cyan", "magenta", "magenta"], got
        assert _sum(path) == before, "the video itself changed"
        assert _own(rig) == ["six.mp4", "six_edit.mp4", "six_edit2.mp4"], _own(rig)


def check_only_the_ends_off_is_copied(rig):
    """With only the ends off the file is copied as it is, its codec with
    it (an old one here, which nothing would encode in again); with EXACT,
    or one thing more, it is encoded, and begins on the very frame."""
    with _Scene(rig):
        # a keyframe every second
        path = _video(rig, "old.mp4", ["red", "lime", "blue", "yellow"], codec=("-c:v", "mpeg4", "-q:v", "3", "-g", "30", "-bf", "0"))
        _open_on(rig, path)
        assert not _edit(rig, "x.canSave"), "there is something to save of a video as it is"
        _do(rig, "x.setIn(0, 1000); x.setEnd(0, 3000)")
        assert _edit(rig, "x.plan.copied") is True
        out = _saved(rig)
        assert out.endswith("/old_trim.mp4"), out
        f = _facts(rig, out)
        assert f["video"]["codec_name"] == "mpeg4", f["video"]["codec_name"]
        assert _about(f["length"], 2, 0.1), f["length"]
        assert _colours(rig, out, [0.5, 1.5]) == ["lime", "blue"]
        _do(rig, "x.setIn(0, 1500); x.setOut({exact: true})")
        assert _edit(rig, "x.plan.copied") is False
        out = _saved(rig)
        assert out.endswith("/old_trim2.mp4"), out
        f = _facts(rig, out)
        assert f["video"]["codec_name"] == "h264" and f["video"]["nb_read_frames"] == "45", f["video"]
        assert _colours(rig, out, [0.45, 0.55]) == ["lime", "blue"]


def check_unlike_clips_are_joined(rig):
    """Three clips of other sizes, rates and sounds, one with none at all,
    come out in the order they were put in: the first one's size and rate,
    the others whole on it with black bars, silence for the one without
    sound, and picture and sound as long as each other."""
    with _Scene(rig):
        a = _video(rig, "a.mp4", ["red", "lime"], size="320x240", rate="30")
        b = _video(rig, "b.mkv", ["blue", "yellow"], size="640x360", rate="25", tone=0)
        c = _video(rig, "c.mp4", ["cyan", "magenta"], size="120x200", rate="60000/1001", sound_rate=22050, channels=1)
        _open_on(rig, a, b, c)
        # (b first in the middle, then last)
        _do(rig, "x.move(1, 2)")
        assert [os.path.basename(p) for p in _edit(rig, "x.clips.map(c => c.path)")] == ["a.mp4", "c.mp4", "b.mkv"]
        assert "A clip of another shape has black bars" in _edit(rig, "x.plan.notes")
        out = _saved(rig)
        assert os.path.basename(out) == "a_edit.mp4", out
        f = _facts(rig, out)
        v = f["video"]
        assert (v["width"], v["height"], v["r_frame_rate"]) == (320, 240, "30/1"), v
        assert _about(int(v["nb_read_frames"]), 180, 1), v["nb_read_frames"]
        assert _about(float(f["audio"]["duration"]), 6, 0.06), f["audio"]["duration"]
        times = [0.5, 1.5, 2.5, 3.5, 4.5, 5.5]
        assert _colours(rig, out, times) == ["red", "lime", "cyan", "magenta", "blue", "yellow"], _colours(rig, out, times)
        # the tall one's bars are at its sides, the wide one's over and under
        assert _colour(rig, out, 2.5, "4:ih/2") == "black" and _colour(rig, out, 2.5, "iw/2:4") == "cyan"
        assert _colour(rig, out, 4.5, "4:ih/2") == "blue" and _colour(rig, out, 4.5, "iw/2:4") == "black"
        loud = [_loud(rig, out, t, 0.5) for t in (0.5, 2.5, 4.5)]
        assert loud[2] < -80, "the clip without sound is heard: %r" % loud
        fell = [_loud(rig, p, 0.5, 0.5) - now for p, now in ((a, loud[0]), (c, loud[1]))]
        assert max(map(abs, fell)) < 1, "the sounds came out at another level than they went in: %r dB" % fell


def check_a_first_clip_without_sound_is_joined(rig):
    """The sound of the second is there when the first has none."""
    with _Scene(rig):
        a = _video(rig, "mute.mp4", ["red"], tone=0)
        b = _video(rig, "loud.mp4", ["blue"])
        _open_on(rig, a, b)
        out = _saved(rig)
        assert _loud(rig, out, 0.1, 0.7) < -80 and _loud(rig, out, 1.2, 0.6) > -30
        assert _colours(rig, out, [0.5, 1.5]) == ["red", "blue"]


def check_crop_speed_and_sound_are_saved(rig):
    """A picture half red and half blue cropped to its right side is blue
    and half as wide; at twice the speed it lasts half as long, at a
    quarter four times; turned down 12 dB it is 12 dB fainter; and muted it
    has no sound, which alone is a copy."""
    with _Scene(rig):
        path = os.path.join(_dir(rig), "half.mp4")
        _ffmpeg(rig, "-f", "lavfi", "-i", "color=red:s=202x200:r=30:d=2", "-f", "lavfi", "-i", "color=blue:s=202x200:r=30:d=2",
                "-f", "lavfi", "-i", "sine=440:d=2", "-filter_complex", "[0][1]hstack[v]", "-map", "[v]", "-map", "2:a",
                "-c:v", "libx264", "-preset", "ultrafast", "-pix_fmt", "yuv420p", "-c:a", "aac", path)
        _open_on(rig, path)
        _do(rig, "x.change(0, {crop: {x: 0.5, y: 0.1, width: 0.5, height: 0.8}, speed: 2, level: -12})")
        out = _saved(rig)
        f = _facts(rig, out)
        assert (f["video"]["width"], f["video"]["height"]) == (202, 160), f["video"]
        assert f["video"]["nb_read_frames"] == "30" and _about(float(f["audio"]["duration"]), 1, 0.05), f
        assert _colours(rig, out, [0.5], "2:ih/2") + _colours(rig, out, [0.5], "iw-10:ih/2") == ["blue", "blue"]
        fall = _loud(rig, path, 0.3, 0.5) - _loud(rig, out, 0.3, 0.5)
        assert _about(fall, 12, 1), "turned down 12 dB it is %.1f dB fainter" % fall
        _do(rig, "x.reset(0); x.change(0, {speed: 0.25})")
        out = _saved(rig)
        f = _facts(rig, out)
        assert f["video"]["nb_read_frames"] == "240" and _about(float(f["audio"]["duration"]), 8, 0.06), f
        _do(rig, "x.reset(0); x.change(0, {mute: true})")
        assert _edit(rig, "x.plan.copied") is True
        out = _saved(rig)
        assert _facts(rig, out)["audio"] is None, "a muted video has a sound"
        # with something more to it, no sound either
        _do(rig, "x.change(0, {speed: 2})")
        assert _facts(rig, _saved(rig))["audio"] is None


def check_size_quality_and_megabytes(rig):
    """720p and 480p go by the shorter side and never make a video larger;
    a lower quality is a smaller file; and a size in MB is kept under."""
    with _Scene(rig):
        path = os.path.join(_dir(rig), "big.mp4")
        _ffmpeg(rig, "-f", "lavfi", "-i", "testsrc2=s=1280x720:r=30:d=6", "-f", "lavfi", "-i", "sine=440:d=6", "-vf", "noise=alls=20:allf=t",
                "-c:v", "libx264", "-preset", "ultrafast", "-crf", "20", "-pix_fmt", "yuv420p", "-c:a", "aac", path)
        _open_on(rig, path)
        _do(rig, "x.setOut({shorter: 1080})")
        assert _edit(rig, "[x.plan.width, x.plan.height]") == [1280, 720], "1080p made a 720p video larger"
        _do(rig, "x.setOut({shorter: 480})")
        high = _facts(rig, _saved(rig))
        assert (high["video"]["width"], high["video"]["height"]) == (854, 480), high["video"]
        _do(rig, "x.setOut({quality: 'low'})")
        low = _facts(rig, _saved(rig))
        assert low["bytes"] < high["bytes"] * 0.7, (low["bytes"], high["bytes"])
        _do(rig, "x.setOut({fit: true, megabytes: 1})")
        assert high["bytes"] > 1.2e6, "the video is too small to begin with: %d" % high["bytes"]
        fit = _facts(rig, _saved(rig))
        assert 0.6e6 < fit["bytes"] <= 1e6, "%d bytes for 1 MB" % fit["bytes"]
        assert _about(fit["length"], 6, 0.06) and fit["audio"] is not None
        # what can't be is said before it is tried
        _do(rig, "x.setOut({megabytes: 0.01})")
        assert "too little" in _edit(rig, "x.plan.why") and not _edit(rig, "x.canSave")
        assert rig.spot("text", _edit(rig, "x.plan.why").upper(), top=PANE), "the window does not say why it can't be saved"


def check_turned_uneven_and_hdr_videos(rig):
    """A video turned by its label comes out upright, and is not turned a
    second time; one whose frames come unevenly comes out at a steady rate
    with each colour at its time, and the window says so; one in HDR comes
    out as SDR, and it says that too."""
    with _Scene(rig):
        flat = _video(rig, "flat.mp4", ["red", "lime"], size="320x180")
        turned = os.path.join(_dir(rig), "turned.mp4")
        _ffmpeg(rig, "-display_rotation", "90", "-i", flat, "-c", "copy", turned)
        os.remove(flat)
        _open_on(rig, turned)
        assert _edit(rig, "[x.plan.width, x.plan.height]") == [180, 320], _edit(rig, "x.plan")
        _do(rig, "x.setOut({quality: 'medium'})")
        f = _facts(rig, _saved(rig))["video"]
        assert (f["width"], f["height"]) == (180, 320) and not any("rotation" in s for s in f.get("side_data_list", [])), f

        # red for 1.5 s in 3 frames, then blue for 1.5 s in 45
        uneven = os.path.join(_dir(rig), "uneven.mp4")
        _ffmpeg(rig, "-f", "lavfi", "-i", "color=red:s=160x120:r=2:d=1.5,settb=1/1000", "-f", "lavfi", "-i", "color=blue:s=160x120:r=30:d=1.5,settb=1/1000",
                "-filter_complex", "[0][1]concat=n=2,settb=1/1000[v]", "-map", "[v]", "-fps_mode", "vfr", "-c:v", "libx264", "-preset", "ultrafast", "-pix_fmt", "yuv420p", "-video_track_timescale", "15360", uneven)
        _open_on(rig, uneven)
        assert _edit(rig, "x.facts[x.clips[0].path].variable") is True, _edit(rig, "x.facts[x.clips[0].path]")
        _do(rig, "x.change(0, {cuts: [[300, 1000]]})")
        assert any("uneven" in n for n in _edit(rig, "x.plan.notes")), _edit(rig, "x.plan.notes")
        out = _saved(rig)
        got = _colours(rig, out, [0.1, 0.7, 0.9, 2.1])
        assert got == ["red", "red", "blue", "blue"], got
        v = _facts(rig, out)["video"]
        assert v["r_frame_rate"] == v["avg_frame_rate"], v

        hdr = os.path.join(_dir(rig), "hdr.mp4")
        _ffmpeg(rig, "-f", "lavfi", "-i", "color=gray:s=320x240:r=30:d=1", "-c:v", "libx265", "-preset", "ultrafast", "-pix_fmt", "yuv420p10le", "-x265-params",
                "log-level=error:colorprim=bt2020:transfer=smpte2084:colormatrix=bt2020nc", "-color_primaries", "bt2020", "-color_trc", "smpte2084", "-colorspace", "bt2020nc", hdr)
        _open_on(rig, hdr)
        _do(rig, "x.change(0, {speed: 0.5})")
        assert "HDR comes out as SDR" in _edit(rig, "x.plan.notes")
        v = _facts(rig, _saved(rig))["video"]
        assert (v["color_transfer"], v["pix_fmt"], v["nb_read_frames"]) == ("bt709", "yuv420p", "60"), v
        # one that says it is HDR and nothing of its colours
        half = os.path.join(_dir(rig), "half-said.mp4")
        _ffmpeg(rig, "-f", "lavfi", "-i", "color=gray:s=320x240:r=30:d=1", "-c:v", "libx265", "-preset", "ultrafast", "-pix_fmt", "yuv420p10le", "-x265-params",
                "log-level=error:transfer=smpte2084", "-color_trc", "smpte2084", half)
        _open_on(rig, half)
        _do(rig, "x.change(0, {speed: 0.5})")
        v = _facts(rig, _saved(rig))["video"]
        assert (v["color_transfer"], v["pix_fmt"], v["nb_read_frames"]) == ("bt709", "yuv420p", "60"), v


def _still(rig):
    """A recording that is red from 0, has no frame between 1 and 41 s, and
    then is blue for 3."""
    path = os.path.join(_dir(rig), "still.mp4")
    _ffmpeg(rig, "-f", "lavfi", "-i", "color=red:s=160x120:r=30:d=1", "-f", "lavfi", "-i", "color=blue:s=160x120:r=30:d=3",
            "-filter_complex", "[0][1]concat=n=2,settb=1/1000,setpts='if(lt(N,30),PTS,PTS+40/TB)'[v]", "-map", "[v]", "-fps_mode", "vfr",
            "-c:v", "libx264", "-preset", "ultrafast", "-pix_fmt", "yuv420p", path)
    return path


def check_a_picture_that_stood_still_is_what_is_saved(rig):
    """A recording of a screen on which nothing moved has no frames for all
    that while (wf-recorder writes one only when something changes): cut in
    the middle of it, what stood there is saved, not what came after."""
    with _Scene(rig):
        path = _still(rig)
        _open_on(rig, path)
        _do(rig, "x.setOut({exact: true}); x.setIn(0, 30000); x.setEnd(0, 43000)")
        out = _saved(rig)
        got = _colours(rig, out, [0.1, 5, 10.8, 11.2, 12.8])
        assert got == ["red", "red", "red", "blue", "blue"], got
        assert _facts(rig, out)["video"]["nb_read_frames"] == "390"


def check_odd_names_and_nothing_written_over(rig):
    """A name with a leading dash, quotes, a colon, a % and a new line in
    it is read, played over and saved beside; what has a name already keeps
    it; and SAVE OVER puts the original in the trash."""
    with _Scene(rig):
        name = "-i 'q\" 50%d:x\nend.mp4"
        path = _video(rig, name, ["red", "blue", "lime"])
        taken = os.path.join(_dir(rig), name[:-4] + "_edit.mp4")
        with open(taken, "w") as f:
            f.write("mine")
        _open_on(rig, path)
        _do(rig, "x.change(0, {cuts: [[1000, 2000]]})")
        out = _saved(rig)
        assert out == os.path.join(_dir(rig), name[:-4] + "_edit2.mp4"), out
        assert _colours(rig, out, [0.5, 1.5]) == ["red", "lime"]
        with open(taken) as f:
            assert f.read() == "mine", "a file in the way was written over"
        before = _sum(path)
        assert _saved(rig, over=True) == path
        assert _colours(rig, path, [0.5, 1.5]) == ["red", "lime"], "the video is not the cut one"
        trash = os.path.join(rig.env()["XDG_DATA_HOME"], "Trash", "files")
        assert before in [_sum(os.path.join(trash, n)) for n in os.listdir(trash)], "the original is not in the trash"
        # the deck reads it afresh: two seconds, and nothing to undo into
        rig.wait_for(lambda: _edit(rig, "[Math.round(x.clips[0].length / 100), x.changed, x.canUndo]") == [20, False, False], 10, what="the cut video read again")
        assert len(_own(rig)) == 3, _own(rig)


def check_nothing_goes_back_to_a_video_saved_over(rig):
    """While a video is saved over another is opened: UNDO then does not go
    back to the edit of the first, whose cuts were of the file that has
    gone to the trash."""
    with _Scene(rig):
        a, b = _video(rig, "a.mp4", ["red", "lime", "blue"], size="1280x720"), _video(rig, "b.mp4", ["cyan"])
        _open_on(rig, a)
        _do(rig, "x.change(0, {cuts: [[1000, 2000]], speed: 0.25})")
        _do(rig, "x.save(true); x.save(true)", DECK)
        assert rig.probe("VideoTrim.busy"), "the save is over already"
        rig.ipc("instruments", "trimfile", b)
        rig.wait_for(lambda: _edit(rig, "x.clips.map(c => c.path)") == [b], 10, what="the other video")
        last = rig.wait_for(lambda: rig.probe("VideoTrim.busy ? null : VideoTrim.last"), 60, what="the save to end")
        assert last["over"] is True and last["path"] == a, last
        _do(rig, "x.setIn(0, 200); x.undo(); x.undo(); x.undo()")
        assert _edit(rig, "x.clips.map(c => c.path)") == [b], "UNDO went back to cuts of a file that is another now"
        assert _edit(rig, "x.clips[0].inAt") == 0, "the other video's own step is not undone"


def check_a_file_that_is_no_video(rig):
    """One that can't be read is said, and changes nothing: the name over
    the window stays the edit's, and of several files let go to be opened
    the next is, not joined to the edit there was. What was said gives way
    to the next thing done."""
    with _Scene(rig):
        a, b = _video(rig, "a.mp4", ["red", "lime"]), _video(rig, "b.mp4", ["cyan"])
        bad = os.path.join(_dir(rig), "bad.mp4")
        with open(bad, "w") as f:
            f.write("no video")
        _open_on(rig, a)
        rig.ipc("instruments", "trimfile", bad)
        said = rig.wait_for(lambda: _edit(rig, "x.trouble"), 10, what="the bad file told of")
        assert said.startswith("bad.mp4: ") and rig.spot("text", said.upper(), top=PANE), said
        assert _edit(rig, "x.clips.map(c => c.path)") == [a] and rig.probe("VideoTrim.file") == a, rig.probe("VideoTrim.file")
        _do(rig, "x.setIn(0, 500)")
        assert _edit(rig, "x.trouble") == "", "the bad file is still told of after the next thing done"
        out = _saved(rig)
        told = "SAVED: " + os.path.basename(out).upper()
        assert rig.spot("text", told, top=PANE), "the window does not say %r but %r" % (told, _edit(rig, "x.trouble"))
        _do(rig, "x.addAll(%s, true)" % json.dumps([bad, b]))
        rig.wait_for(lambda: not _edit(rig, "x.busy"), 10, what="both read")
        assert _edit(rig, "x.clips.map(c => c.path)") == [b], _edit(rig, "x.clips.map(c => c.path)")
        assert _edit(rig, "x.trouble").startswith("bad.mp4: "), "nothing says one was left out"


def check_cancel_and_failure_leave_nothing(rig):
    """CANCEL stops ffmpeg and takes away what it had half made; so does a
    clip that has gone meanwhile, and ffmpeg's own reason is shown; and in
    a folder that can't be written in the save says so."""
    with _Scene(rig):
        path = os.path.join(_dir(rig), "slow.mp4")
        _ffmpeg(rig, "-f", "lavfi", "-i", "testsrc2=s=1920x1080:r=60:d=20", "-c:v", "libx264", "-preset", "ultrafast", "-pix_fmt", "yuv420p", path)
        _open_on(rig, path)
        # (in two passes, and four times as long: half a minute or more)
        _do(rig, "x.change(0, {speed: 0.25}); x.setOut({fit: true, megabytes: 40})")
        _do(rig, "x.save(false)", DECK)
        rig.wait_probe("VideoTrim.busy && VideoTrim.progress > 0", True, 20)
        assert len(_own(rig)) == 2 and [p for p in _users(path) if "ffmpeg" in p[1]], _own(rig)
        # (nothing of the edit moves under it)
        assert _deck(rig, "x.live") is False
        _press(rig, "CANCEL", lambda: not rig.probe("VideoTrim.busy"), "the save to stop")
        assert rig.probe("VideoTrim.last") == {"source": path, "path": "", "over": False, "why": ""}
        rig.wait_for(lambda: _own(rig) == ["slow.mp4"], 5, what="the half made file to go: %r" % _own(rig))
        rig.wait_for(lambda: not [p for p in _users(path) if "ffmpeg" in p[1]], 5, what="ffmpeg to stop")
        assert rig.spot("text", "CANCELLED · NOTHING WAS WRITTEN", top=PANE), "the window does not say it was cancelled"

        gone = _video(rig, "gone.mp4", ["red"])
        _do(rig, "x.reset(0); x.setOut({fit: false}); x.add(%s, 0)" % json.dumps(gone))
        rig.wait_for(lambda: _edit(rig, "x.clips.length") == 2, 10, what="the second clip")
        os.remove(gone)
        last = _save(rig)
        assert last["path"] == "" and "No such file" in last["why"], last
        assert _own(rig) == ["slow.mp4"], _own(rig)
        said = "NOT SAVED: " + last["why"].upper()
        assert rig.spot("text", said, top=PANE), "the window does not say %r" % said

        _do(rig, "x.undo()")
        _do(rig, "x.setIn(0, 5000)")
        os.chmod(_dir(rig), 0o500)
        try:
            last = _save(rig)
            assert last["path"] == "" and "write beside the video" in last["why"], last
        finally:
            os.chmod(_dir(rig), 0o700)
        assert _own(rig) == ["slow.mp4"], _own(rig)


def check_a_save_outlives_the_window_and_not_the_shell(rig):
    """A save goes on with the window shut and ends with its file; one under
    way as the shell stops is stopped with it, SAVE OVER too: the video is
    as it was, and neither what was half made nor ffmpeg is left."""
    with _Scene(rig):
        path = os.path.join(_dir(rig), "slow.mp4")
        _ffmpeg(rig, "-f", "lavfi", "-i", "testsrc2=s=1920x1080:r=60:d=12", "-c:v", "libx264", "-preset", "ultrafast", "-pix_fmt", "yuv420p", path)
        before = _sum(path)
        _open_on(rig, path)
        _do(rig, "x.change(0, {speed: 0.5})")
        _do(rig, "x.save(false)", DECK)
        rig.wait_probe("VideoTrim.busy && VideoTrim.progress > 0", True, 20)
        rig.ipc("instruments", "close")
        rig.wait_for(lambda: not [w for w in rig.windows() if w["title"] == TITLE], 10, what="the window to go")
        assert rig.probe("VideoTrim.busy"), "the save stopped with the window, or was over before it"
        rig.wait_probe("VideoTrim.busy", False, 60)
        assert _own(rig) == ["slow.mp4", "slow_edit.mp4"], _own(rig)
        assert _about(_facts(rig, os.path.join(_dir(rig), "slow_edit.mp4"))["length"], 24, 0.1)

        _open_on(rig, path)
        _do(rig, "x.change(0, {speed: 0.25}); x.setOut({fit: true, megabytes: 40})")
        _do(rig, "x.save(true); x.save(true)", DECK)
        rig.wait_probe("VideoTrim.busy && VideoTrim.progress > 0", True, 20)
        assert len(_own(rig)) == 3, _own(rig)
        rig.restart_shell()
        assert _own(rig) == ["slow.mp4", "slow_edit.mp4"] and _sum(path) == before, _own(rig)
        # (the strip's pictures are ffmpeg's too, one frame each)
        assert not [p for p in _users(path) if "-filter_complex" in p[1]], _users(path)


# ---- the edit and its preview --------------------------------------------


def check_every_change_is_undone_and_redone(rig):
    """Each thing done is one step: UNDO goes back through all of them to
    the video as it was opened, REDO forward to the very same edit."""
    with _Scene(rig):
        a, b = _video(rig, "a.mp4", ["red", "lime", "blue"]), _video(rig, "b.mp4", ["cyan"])
        _open_on(rig, a)
        assert not _edit(rig, "x.canUndo"), "a video just opened has a step to undo"
        states = [_edit(rig, "x.state")]
        for what in ("x.change(0, {cuts: [[500, 1000]]})", "x.cut(0)", "x.setIn(0, 200)", "x.setEnd(0, 2000)", "x.change(0, {speed: 1.5})", "x.change(0, {level: -6})",
                     "x.change(0, {mute: true})", "x.change(0, {crop: {x: 0, y: 0, width: 0.5, height: 1}})", "x.setOut({shorter: 720})", "x.add(%s, 0)" % json.dumps(b),
                     "x.move(0, 1)", "x.remove(0)", "x.reset(0)"):
            _do(rig, what)
            rig.wait_for(lambda: not _edit(rig, "x.busy") and _edit(rig, "x.state") != states[-1], 10, what=what)
            states.append(_edit(rig, "x.state"))
        assert _edit(rig, "x.undos.length") == len(states) - 1, "%d steps for %d changes" % (_edit(rig, "x.undos.length"), len(states) - 1)
        for was in reversed(states[:-1]):
            _do(rig, "x.undo()")
            assert _edit(rig, "x.state") == was
        assert not _edit(rig, "x.canUndo")
        for now in states[1:]:
            _do(rig, "x.redo()")
            assert _edit(rig, "x.state") == now
        assert not _edit(rig, "x.canRedo")
        # a drag is one step, however far it went; and nothing moved is none
        n = _edit(rig, "x.undos.length")
        _do(rig, "x.hold(); for (let i = 1; i < 30; i++) x.setIn(0, i * 10); x.letGo()")
        _do(rig, "x.hold(); x.letGo()")
        assert _edit(rig, "x.undos.length") == n + 1


def check_the_preview_plays_what_comes_out(rig):
    """PLAY goes over the cut, on into the next clip at its speed and its
    level and with its crop, and round to the start again; it shows the
    colours that are saved."""
    with _Scene(rig):
        a, b = _video(rig, "a.mp4", ["red", "lime", "blue"]), _video(rig, "b.mp4", ["cyan", "magenta"])
        _open_on(rig, a, b)
        _do(rig, "x.change(0, {cuts: [[1000, 2000]]})")
        _do(rig, "x.change(1, {speed: 2, level: -20, crop: {x: 0.5, y: 0, width: 0.5, height: 1}})")
        _do(rig, "x.go(0)", DECK)
        rig.wait_for(lambda: _deck(rig, "x.screen.shown && x.at === 0"), 15, what="the first frame")
        at = _deck(rig, "(p => [p.x, p.y])(x.screen.mapToItem(null, x.screen.width / 2, x.screen.height / 2))")
        x, y = _rect(rig)[:2]
        _do(rig, "x.toggle()", DECK)
        seen, pictures, when = [], [], []
        # (twice round: 6 s and a little)
        rounds, end = 0, time.monotonic() + 15
        while time.monotonic() < end and rounds < 2:
            seen.append(_deck(rig, "[x.index, Math.round(x.at), x.screen.rate, x.screen.volume, x.playing]"))
            pictures.append(rig.pixel(x + at[0], y + at[1]))
            when.append(time.monotonic())
            if len(seen) > 1 and seen[-2][0] == 1 and seen[-1][0] == 0:
                rounds += 1
        assert all(s[4] for s in seen), "it stopped by itself"
        # (a report or two late on this machine, but never far into the cut)
        inside = [s for s in seen if s[0] == 0 and 1120 < s[1] < 1980]
        assert not inside, "it played what is cut: %r" % inside
        assert [s for s in seen if s[0] == 0 and s[1] >= 2000], "it never came out of the cut: %r" % seen
        second = [s for s in seen if s[0] == 1]
        assert second and all(s[2] == 2 and _about(s[3], 0.1, 0.001) for s in second), "the second clip's speed or level: %r" % second
        assert all(s[2] == 1 and s[3] == 1 for s in seen if s[0] == 0), seen
        assert rounds == 2, "it did not come round: %r" % seen[-5:]
        named = [min(RGB, key=lambda n: sum((p - q) ** 2 for p, q in zip(RGB[n], c))) for c in pictures]
        told = [(c, s[0], s[1], round(t - when[0], 2)) for c, s, t in zip(named, seen, when)]
        # (a glimpse of it is a timer late on a loaded machine: played, it
        # would be a second each round)
        assert named.count("lime") <= 4, "the cut green was shown: %r" % told
        kept = [k for k in told if k[0] not in ("black", "lime")]
        order = ["red", "blue", "cyan", "magenta"]
        assert {k[0] for k in kept} == set(order), told
        for one, two in zip(kept, kept[1:]):
            step = (order.index(two[0]) - order.index(one[0])) % 4
            # (half a second of magenta can go by between two looks)
            assert step in (0, 1) or two[3] - one[3] > 0.4, "%r after %r: %r" % (two, one, told)
        _do(rig, "x.toggle()", DECK)
        assert _deck(rig, "x.playing") is False
        # a change leaves the picture where it stood
        _do(rig, "x.look(x.edit.clips[0].id, 2500)", DECK)
        _do(rig, "x.change(0, {speed: 1.5})")
        time.sleep(0.8)
        assert _about(_deck(rig, "x.at"), 2500, 40) and _deck(rig, "x.screen.shown"), _deck(rig, "[x.at, x.screen.shown]")


def check_the_preview_cuts_a_picture_that_stands_still(rig):
    """Where a recording has no frames the player reports no place, and the
    preview still leaves each stretch when it is over, instead of playing
    on through what is cut to the next frame there is."""
    with _Scene(rig):
        path = _still(rig)
        _open_on(rig, path)
        # a second and a half three times, all with no frame of its own
        _do(rig, "x.setIn(0, 5000); x.setEnd(0, 21500); x.change(0, {cuts: [[6500, 10000], [11500, 20000]]})")
        assert _edit(rig, "x.pieces.map(p => [p.from, p.to])") == [[5000, 6500], [10000, 11500], [20000, 21500]]
        _do(rig, "x.go(0)", DECK)
        rig.wait_for(lambda: _deck(rig, "x.screen.shown && x.at === 5000"), 15, what="the first frame")
        _do(rig, "x.toggle()", DECK)
        turns, began = [(0, time.monotonic())], time.monotonic()
        while time.monotonic() - began < 12 and len(turns) < 6:
            now = _deck(rig, "x.screen.piece")
            if now != turns[-1][0]:
                turns.append((now, time.monotonic()))
        assert [t[0] for t in turns] == [0, 1, 2, 0, 1, 2], "it played on through what is cut: %r" % [(p, round(t - began, 1)) for p, t in turns]
        # (the first has the start of the player in it)
        lasted = [b[1] - a[1] for a, b in zip(turns[1:], turns[2:])]
        assert all(1.2 < n < 2.1 for n in lasted), "a stretch of 1.5 s lasted %r" % lasted


# ---- by hand -------------------------------------------------------------


def _press(rig, text, done, what, key="text"):
    """Click what reads `text` in the window, until `done()`."""
    for _ in range(3):
        at = rig.wait_for(lambda: rig.spot(key, text, top=PANE), 10, what="%r in the window" % text)
        x, y = _rect(rig)[:2]
        rig.click(round(x + at[0]), round(y + at[1]))
        try:
            return rig.wait_for(done, 3, what=what)
        except RigError:
            pass
    return rig.wait_for(done, 1, what=what)


def _strip(rig, ms):
    at = rig.probe("(s => { const p = s.mapToItem(null, s.at(%d), s.height / 2); return [p.x, p.y]; })(root.find(%s, 'objectName', 'trimStrip'))" % (ms, PANE))
    x, y = _rect(rig)[:2]
    return round(x + at[0]), round(y + at[1])


def _blocks(rig):
    """The middle of each clip on the rail, in the rail's order."""
    x, y = _rect(rig)[:2]
    out = []
    for i in range(_edit(rig, "x.clips.length")):
        p = rig.probe("(b => { const p = b.mapToItem(null, b.width / 2, b.height / 2); return [p.x, p.y]; })(root.find(%s, 'place', %d))" % (PANE, i))
        out.append((round(x + p[0]), round(y + p[1])))
    return out


def check_it_is_worked_by_pointer_and_keys(rig):
    """The whole of it by hand: a span dragged on the strip and CUT, a
    handle dragged, ADD CLIP from the list, the new clip dragged to the
    front, a speed and a crop chosen, the level keyed down, Ctrl+Z and
    Ctrl+Shift+Z, a size in MB typed, and Ctrl+S; the file has it all."""
    with _Scene(rig):
        a, b = _video(rig, "a.mp4", ["red", "lime", "blue", "yellow"]), _video(rig, "b.mp4", ["cyan", "magenta"])
        _open_on(rig, a)
        clip = "x.edit.clips[x.index]"
        rig.drag(_strip(rig, 1000), _strip(rig, 2000))
        rig.wait_for(lambda: len(_deck(rig, clip + ".cuts")) == 1, 5, what="a span marked")
        got = _deck(rig, clip + ".cuts")[0]
        assert _about(got[0], 1000, 30) and _about(got[1], 2000, 30), got
        _press(rig, "CUT", lambda: _deck(rig, clip + ".taken.length") == 1, "the span cut")
        assert _deck(rig, "x.total") < 3100
        # the end handle, half a second in
        rig.drag(_strip(rig, _deck(rig, "x.total")), _strip(rig, 2500))
        rig.wait_for(lambda: _about(_deck(rig, clip + ".outAt"), 2500, 30), 5, what="the end dragged: %r" % _deck(rig, clip + ".outAt"))
        rig.key_until("ctrl+z", lambda: _deck(rig, clip + ".outAt") > 2900, what="Ctrl+Z to put the end back")
        rig.key_until("ctrl+shift+z", lambda: _deck(rig, clip + ".outAt") < 2600, what="Ctrl+Shift+Z to take it off again")
        # one more, from the list
        _press(rig, "ADD CLIP", lambda: rig.probe(PANE + ".fileList.visible"), "the list")
        rig.wait_for(lambda: b in rig.probe(PANE + ".fileList.files.map(f => f.path)"), 10, what="the second video in the list")
        rig.type("b.mp4")
        rig.wait_for(lambda: rig.probe(PANE + ".fileList.files.length") == 1, 5, what="the one found")
        rig.key_until("Return", lambda: _edit(rig, "x.clips.length") == 2, what="the clip added")
        rig.wait_for(lambda: _deck(rig, "x.index") == 1 and _deck(rig, "x.visible"), 5, what="the deck on the new clip")
        time.sleep(0.6)
        one, two = _blocks(rig)
        rig.drag(two, (one[0] - 40, one[1]))
        rig.wait_for(lambda: _edit(rig, "x.clips.map(c => c.path)") == [b, a], 5, what="the clip dragged to the front")
        # (the keys are the window's: they work on the clip in front)
        _press(rig, "×2", lambda: _edit(rig, "x.clips[0].speed") == 2, "the speed chosen")
        rig.key_until("Down", lambda: _edit(rig, "x.clips[0].level") == -1, what="a dB down")
        _press(rig, "CROP", lambda: _deck(rig, "x.cropping"), "the crop out")
        time.sleep(0.6)
        _press(rig, "1:1", lambda: _edit(rig, "x.clips[0].crop") is not None, "a square crop")
        crop = _edit(rig, "x.clips[0].crop")
        assert _about(crop["width"], 0.75, 0.001) and crop["height"] == 1, crop
        # dragged by its middle to the left edge
        box = rig.spot("objectName", "trimCropBox", top=PANE)
        x, y = _rect(rig)[:2]
        rig.drag((round(x + box[0]), round(y + box[1])), (round(x + box[0] - 200), round(y + box[1])))
        rig.wait_for(lambda: _edit(rig, "x.clips[0].crop.x") == 0, 5, what="the crop moved to the left")
        rig.key_until("Escape", lambda: not _deck(rig, "x.cropping"), what="Escape to end the crop")
        _press(rig, "FIT IN", lambda: _edit(rig, "x.out.fit"), "a size in MB")
        time.sleep(0.6)
        field = rig.spot("objectName", "trimMegabytes", top=PANE)
        rig.click(round(x + field[0]), round(y + field[1]))
        rig.key("ctrl+a")
        rig.type("0.2", enter=True)
        rig.wait_for(lambda: _edit(rig, "x.out.megabytes") == 0.2, 5, what="0.2 MB typed")
        rig.key_until("ctrl+s", lambda: rig.probe("VideoTrim.busy || VideoTrim.last !== null"), what="Ctrl+S to save")
        last = rig.wait_for(lambda: rig.probe("VideoTrim.busy ? null : VideoTrim.last"), 60, what="the save")
        assert last["path"].endswith("/b_edit.mp4"), last
        f = _facts(rig, last["path"])
        assert (f["video"]["width"], f["video"]["height"]) == (240, 240) and f["bytes"] <= 200000, f
        want = _edit(rig, "x.total") / 1000
        assert _about(f["length"], want, 0.06) and _about(want, 3.5, 0.1), (f["length"], want)
        got = _colours(rig, last["path"], [0.25, 0.75, 1.5, 2.5, 3.3])
        assert got == ["cyan", "magenta", "red", "blue", "yellow"], got
        # Escape does not close it, with nothing left to end
        rig.key("Escape")
        time.sleep(0.4)
        assert [w for w in rig.windows() if w["title"] == TITLE], "Escape closed the window"


def _overlaps(rig):
    """The deck's parts from top to bottom, each {top, bottom, left, right}
    in the window's px, and the window's own size."""
    return _deck(rig, """(() => {
        const of = i => { const p = i.mapToItem(null, 0, 0); return [Math.round(p.x), Math.round(p.y), Math.round(p.x + i.width), Math.round(p.y + i.height)]; };
        const at = n => root.find(x, 'objectName', n);
        return [of(at('trimLevel')), of(at('trimClip')), of(at('trimStrip')), of(at('trimSays'))];
    })()""")


@on_rig(config={"appearance": {"fontScale": 1.35}})
def check_it_fits_at_its_least_size_and_large_text(rig):
    """At text 1.35 and its minimum size, with three clips, a crop under
    way and a size in MB, the picture, the rail, the strip and the bench
    lie one under another inside the window, the bench scrolling to its
    last line."""
    _fits(rig, "videotrim-small-large-text")


def check_it_fits_at_its_least_size(rig):
    """The same at text 1, where the least size is the smallest there is."""
    _fits(rig, "videotrim-small")


def _fits(rig, name):
    with _Scene(rig):
        clips = [_video(rig, "a clip with a rather long name %d.mp4" % i, ["red", "blue"]) for i in range(3)]
        _open_on(rig, *clips)
        w, h = rig.probe("[Math.round(Tokens.t(760)), Math.round(Tokens.t(380))]")
        resize = '[title="%s"] floating enable, resize set width %d px height %d px'
        rig.swaymsg(resize % (TITLE, w, h))
        # (sway counts its title bar in)
        rig.swaymsg(resize % (TITLE, w, h + h - _rect(rig)[3]))
        _do(rig, "x.setOut({fit: true})")
        _do(rig, "x.crop(); x.shape('9:16')", DECK)
        time.sleep(1.2)
        rig.shot(name)
        wide, high = _rect(rig)[2:]
        assert _about(wide, w, 4) and _about(high, h, 4), (wide, high, w, h)
        level, rail, strip, says = _overlaps(rig)
        order = [level[3], rail[1], rail[3], strip[1], strip[3]]
        assert order == sorted(order) and strip[3] < high, "the parts lie over each other: %r in %r" % ([level, rail, strip], (wide, high))
        assert level[3] - level[1] >= rig.probe("Tokens.s(94)"), "the picture is %d high" % (level[3] - level[1])
        for part in (level, rail, strip, says):
            assert part[0] >= 0 and part[2] <= wide, "a part goes over the side: %r of %d" % (part, wide)
        x, y = _rect(rig)[:2]
        rig.move(x + wide // 3, y + high - 60)
        for _ in range(12):
            rig.wheel(3)
        time.sleep(0.6)
        says = _overlaps(rig)[3]
        # (in the smallest the keys' line under it fills the bench by itself,
        # and it has gone up out of sight)
        assert says[3] <= high, "the last lines can't be scrolled to: %r of %d" % (says, high)


# ---- over a restart ------------------------------------------------------


def check_an_unfinished_edit_comes_back(rig):
    """The clips, what is done to each, how it is to be saved, the clip in
    front and the place in it are there after a restart of the shell; a
    clip whose file has gone meanwhile is left out, and the window says so.
    """
    with _Scene(rig):
        a, b = _video(rig, "a.mp4", ["red", "lime", "blue"]), _video(rig, "b.mp4", ["cyan", "magenta"])
        _open_on(rig, a, b)
        _do(rig, "x.change(0, {cuts: [[1000, 1500]]}); x.cut(0); x.change(0, {speed: 2, level: -6, crop: {x: 0.25, y: 0, width: 0.5, height: 1}})")
        _do(rig, "x.setOut({shorter: 480, quality: 'low'})")
        _do(rig, "x.look(x.edit.clips[1].id, 1200)", DECK)
        strip = "x.clips.map(c => Object.assign({}, c, {id: 0}))"
        was = _edit(rig, "[%s, x.out]" % strip)
        rig.wait_for(lambda: "speed" in json.dumps(json.load(open(os.path.join(rig.run_dir, "criticality-window-trim")))), 10, what="the edit kept")
        rig.restart_shell()
        rig.wait_for(lambda: _edit(rig, "x.clips.length") == 2, 25, what="the edit back")
        assert _edit(rig, "[%s, x.out]" % strip) == was, _edit(rig, "[%s, x.out]" % strip)
        rig.wait_for(lambda: _deck(rig, "[x.index, Math.round(x.at / 100)]") == [1, 12], 10, what="the place it stood at: %r" % _deck(rig, "[x.index, x.at]"))
        os.remove(b)
        rig.restart_shell()
        rig.wait_for(lambda: _edit(rig, "x.clips.map(c => c.path)") == [a], 25, what="the edit back with the clip that is left")
        said = _edit(rig, "x.trouble")
        assert "its file is gone" in said and rig.spot("text", said.upper(), top=PANE), said
