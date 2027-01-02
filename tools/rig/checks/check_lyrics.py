# tools/rig/checks/check_lyrics.py
"""The tape deck's lyrics (services/Lyrics.qml, LyricGlass under the cover
art in modules/dashboard/MediaPage.qml): LyricSheet reads plain text, LRC and
applesauce's JSON; lyrics set over IPC show and go with the track; a
player's own (xesam:asText, sent late too) follow the position and a seek;
the glass scrolls by hand and goes back; applesauce's address is asked once
a track, only with the deck in view; the setting takes it all away. The
player is tools/rig/fake_player.py on the rig's bus, applesauce's address a
small server in the shell's network namespace."""

import json
import os
import subprocess
import sys

RIG = {"group": "lyrics", "timeout": 240}

HERE = os.path.dirname(os.path.abspath(__file__))
GLASS = "root.find(null, 'objectName', 'deckLyrics')"
LIST = "root.find(null, 'objectName', 'lyricLines')"
NOTE = "root.find(null, 'objectName', 'lyricNote')"

# LyricSheet, which an expression of the probe's does not see
SHEET = """import QtQuick
import Criticality
QtObject {
    objectName: "sheet"
    function text(t) { return LyricSheet.fromText(t); }
    function sauce(t) { return LyricSheet.fromApplesauce(t); }
}"""

LRC = "\n".join(
    ["[ti:Rig song]", "[ar:The Rig]", "[00:00.00]Zero", "[00:02.00][00:08.00]Two and eight",
     "[00:04.00]Four is a line long enough to be folded over on the glass more than once",
     "[00:06.00]Six", "[00:10.00]"]
    + ["[01:%02d.00]Line at sixty and %d" % (n, n) for n in range(0, 60, 2)])
# in order of time: Zero, Two, Four, Six, Two again (8), a break (10), then 30 lines from 60 s
PLAIN = "\n".join("Plain line %d of the song" % n for n in range(40))

# applesauce's address: joins the shell's user and network namespaces (as
# check_netmon.py's helper, which says why each step), then answers every
# GET with what the file named holds (404 with no file) and writes a line
# to the other file for each
SERVER = r"""
import ctypes, fcntl, http.server, os, socket, struct, sys

libc = ctypes.CDLL(None, use_errno=True)
for ns, flag in (("user", 0x10000000), ("net", 0x40000000)):
    fd = os.open("/proc/%s/ns/%s" % (sys.argv[1], ns), os.O_RDONLY)
    if libc.setns(fd, flag) != 0:
        raise OSError(ctypes.get_errno(), "setns " + ns)
    os.close(fd)
ctl = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
flags = struct.unpack("16sH", fcntl.ioctl(ctl, 0x8913, struct.pack("16sH", b"lo", 0)))[1]
if not flags & 1:
    fcntl.ioctl(ctl, 0x8914, struct.pack("16sH", b"lo", flags | 1))
class CapHeader(ctypes.Structure):
    _fields_ = [("version", ctypes.c_uint32), ("pid", ctypes.c_int)]
class CapData(ctypes.Structure):
    _fields_ = [("effective", ctypes.c_uint32), ("permitted", ctypes.c_uint32), ("inheritable", ctypes.c_uint32)]
if libc.capset(ctypes.byref(CapHeader(0x20080522, 0)), (CapData * 2)()) != 0:
    raise OSError(ctypes.get_errno(), "capset")
libc.prctl(4, 1, 0, 0, 0)

class Answer(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        with open(sys.argv[3], "a") as f:
            f.write(self.path + "\n")
        try:
            with open(sys.argv[2], "rb") as f:
                body = f.read()
        except OSError:
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
    def log_message(self, *a):
        pass

srv = http.server.HTTPServer(("127.0.0.1", 0), Answer)
print(srv.server_address[1], flush=True)
srv.serve_forever()
"""


class _Player:
    """The stand-in player on the rig's bus, for a `with`."""

    def __init__(self, rig, name, identity):
        # what it was asked to play, a line each
        self.log = os.path.join(rig.dir, "player-%s.log" % name)
        self.p = subprocess.Popen([sys.executable, "-I", os.path.join(os.path.dirname(HERE), "fake_player.py"), name, identity],
                                  env=dict(rig.env(), FAKE_PLAYER_LOG=self.log), stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
        self._ok()

    def _ok(self):
        line = self.p.stdout.readline()
        assert line.strip() == "ok", "the stand-in player said %r (exit status %s)" % (line, self.p.poll())

    def tell(self, **order):
        self.p.stdin.write(json.dumps(order) + "\n")
        self.p.stdin.flush()
        self._ok()

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        self.p.stdin.close()
        try:
            self.p.wait(5)
        except subprocess.TimeoutExpired:
            self.p.kill()


def _deck(rig, name="rigdeck", identity="Rig Deck"):
    """A player with nothing on it yet, alone on the deck, with the deck
    away (the check before may only just have put it away)."""
    rig.wait_probe("[Players.list.length, Players.watched]", [0, False], 10)
    player = _Player(rig, name, identity)
    rig.wait_probe("String(Players.active?.identity ?? '')", identity, 10)
    return player


def _open(rig):
    rig.ipc("dashboard", "open", "media")
    rig.wait_probe("root.panel('dashboard', '').reveal", 1, 10)
    rig.wait_probe("Players.watched", True, 10)


def _track(rig, player, title, **more):
    """Another track, paused at its start, once the deck has it and has
    settled on where it starts."""
    player.tell(track=dict(title=title, **more), status="Paused")
    rig.wait_probe("String(Players.active?.trackTitle ?? '')", title, 10)
    rig.wait_probe("Players.timecode", True, 10)
    # (Players takes a moment to decide the track starts at 0 on its clock)
    rig.settle(1.5)


def _line(rig):
    """The line being sung, by its number and where its row lies on the
    glass: [number, its top from the glass's, its height, the glass's]."""
    return rig.probe("(l => { const it = l.itemAtIndex(Lyrics.current); return [Lyrics.current, it ? it.y - l.contentY : null, it ? it.height : null, l.height]; })(%s)" % LIST)


def _shot(rig, name):
    if os.environ.get("RIG_KEEP_SHOTS") == "1":
        rig.settle(0.5)
        rig.shot(name)


def check_sheet_reads_text_and_json(rig):
    """LyricSheet: plain text a line to a line; LRC with tags, several stamps
    to a line, an offset and word stamps; applesauce's answer with its
    syllables, and what is no answer at all."""
    rig.probe("(root.make(%s), true)" % json.dumps(SHEET))
    made = "root.made.find(m => m.objectName === 'sheet')"

    def text(t):
        return rig.probe("%s.text(%s)" % (made, json.dumps(t)))

    def sauce(t):
        return rig.probe("%s.sauce(%s)" % (made, json.dumps(t if isinstance(t, str) else json.dumps(t))))

    plain = text("\n\nFirst\r\nSecond  line \n\n\n[Chorus]\n<b>bold</b> & [00:aa]\n\n")
    assert plain["synced"] == "none", plain
    assert [l["text"] for l in plain["lines"]] == ["First", "Second line", "", "[Chorus]", "<b>bold</b> & [00:aa]"], plain
    assert all(l["start"] == -1 and l["words"] == [] and l["marks"] == [] for l in plain["lines"]), plain
    assert text("")["lines"] == [] and text("[ti:only a tag]")["lines"] == [{"start": -1, "end": -1, "text": "[ti:only a tag]", "part": "", "words": [], "marks": []}]

    lrc = text("[ti:Song]\n[ar: Someone]\n[00:12.50]Twelve and a half\n[00:02.00][01:02]Twice\n[00:05.123] \n[1:00:00.00]An hour in\nno stamp\n")
    assert lrc["synced"] == "line", lrc
    assert [(l["start"], l["text"]) for l in lrc["lines"]] == [(2, "Twice"), (5.123, ""), (12.5, "Twelve and a half"), (62, "Twice"),
                                                              (3600, "An hour in"), (3600, "no stamp")], lrc["lines"]
    assert [l["end"] for l in lrc["lines"]] == [5.123, 12.5, 62, 3600, 3600, -1], lrc["lines"]
    # a break at the end is dropped, and an offset brings the words forward
    late = text("[offset:500]\n[00:01.00]One\n[00:03.00]")
    assert [(l["start"], l["text"]) for l in late["lines"]] == [(0.5, "One")], late

    words = text("[00:10.00]<00:10.00>Some <00:10.50>thing <00:11.00>\n[00:12.00]plain")
    assert words["synced"] == "word", words
    first = words["lines"][0]
    assert first["text"] == "Some thing" and first["marks"] == [4, 10], first
    assert [(w["start"], w["end"], w["text"]) for w in first["words"]] == [(10, 10.5, "Some"), (10.5, 11, "thing")], first
    assert words["lines"][1]["words"] == []

    answer = {"id": "978572535", "status": "ok", "synced": "word", "lines": [
        {"start": 9.1, "end": 12.4, "part": "Verse", "text": "Something in the way (ooh)", "words": [
            {"start": 9.1, "end": 9.5, "text": "Some"}, {"start": 9.5, "end": 9.9, "text": "thing"}, {"start": 10, "end": 10.4, "text": "in"},
            {"start": 10.4, "end": 11, "text": "the"}, {"start": 11, "end": 12.4, "text": "way"}, {"start": 11.5, "end": 12, "text": "(ooh)"}]},
        {"start": 61.25, "end": 64, "part": "Chorus", "text": "Moves", "words": []},
        {"start": 70, "end": 71, "part": "Chorus", "text": "Out of step", "words": [{"start": 70, "end": 71, "text": "nowhere"}]}]}
    got = sauce(answer)
    assert got["synced"] == "word" and got["id"] == "978572535", got
    assert got["lines"][0]["marks"] == [4, 9, 12, 16, 20, 26] and got["lines"][0]["part"] == "Verse", got["lines"][0]
    assert got["lines"][0]["end"] == 12.4 and got["lines"][1]["start"] == 61.25, got
    # words the line does not hold: the line alone
    assert got["lines"][2]["words"] == [] and got["lines"][2]["marks"] == [], got["lines"][2]
    untimed = sauce({"id": 5, "status": "ok", "synced": "none", "lines": [{"start": None, "end": None, "part": "", "text": "Just words", "words": []}]})
    assert untimed["synced"] == "none" and untimed["lines"][0]["start"] == -1 and untimed["id"] == "5", untimed
    for nothing in ({"status": "error", "lines": answer["lines"]}, {"status": "ok", "lines": []}, "not json", "[1, 2]", ""):
        assert sauce(nothing)["lines"] == [], nothing


def check_no_lyrics_leaves_a_note(rig):
    """A track with no lyrics: the glass is under the cover, the width of
    it, with a dim note, and the deck is as high as with lyrics off."""
    with _deck(rig) as player:
        try:
            _open(rig)
            _track(rig, player, "Silent")
            rig.wait_probe("[Lyrics.state, Lyrics.source, Lyrics.waiting]", ["none", "", False], 10)
            rig.wait_probe("%s.text" % NOTE, "No lyrics from source", 5)
            high = rig.probe("root.panel('dashboard', '').height")
            art, glass = rig.probe("(g => { const a = g.parent.children[0]; const p = a.mapToItem(null, 0, 0), q = g.mapToItem(null, 0, 0); return [[p.x, p.y, a.width, a.height], [q.x, q.y, g.width, g.height]]; })(%s)" % GLASS)
            assert glass[0] == art[0] and glass[2] == art[2] and glass[1] > art[1] + art[3], (art, glass)
            assert glass[3] >= 60, glass
            _shot(rig, "lyrics-none")
            rig.write_config({"dashboard": {"media": {"lyrics": False}}})
            rig.wait_probe("Lyrics.wanted", False, 15)
            rig.wait_probe("%s === null" % GLASS, True, 5)
            assert rig.probe("root.panel('dashboard', '').height") == high
        finally:
            rig.write_config({"dashboard": {"media": {"lyrics": True}}})
            rig.wait_probe("Lyrics.wanted", True, 15)
            rig.ipc("dashboard", "close")


def check_lyrics_set_over_ipc(rig):
    """`lyrics set` with plain text: the whole of it on the glass, which a
    wheel and two fingers scroll; `status` says so; `clear` takes it away,
    and so does another track."""
    with _deck(rig) as player:
        try:
            _open(rig)
            _track(rig, player, "Pushed")
            mark = rig.mark()
            high = rig.probe("root.panel('dashboard', '').height")
            assert rig.ipc("lyrics", "set", PLAIN).strip() == "40 lines, untimed"
            rig.wait_probe("[Lyrics.state, Lyrics.source, Lyrics.synced, Lyrics.following, %s.count]" % LIST, ["ready", "ipc", "none", False, 40], 5)
            rig.wait_probe("%s === null" % NOTE, True, 5)
            assert rig.ipc("lyrics", "status").strip() == "ready, set over IPC, 40 lines, untimed"
            assert rig.probe("root.panel('dashboard', '').height") == high, "the deck changed height with lyrics on it"
            _shot(rig, "lyrics-plain")
            # by the wheel, then by two fingers
            x, y = rig.probe("root.spot(%s)" % GLASS)
            rig.move(round(x), round(y))
            assert rig.probe("%s.contentY - %s.originY" % (LIST, LIST)) == 0
            rig.wheel(2)
            rig.wait_probe("%s.contentY - %s.originY > 10" % (LIST, LIST), True, 5)
            was = rig.probe("%s.contentY" % LIST)
            rig.pointer.scroll(90)
            rig.wait_probe("%s.contentY > %s + 20" % (LIST, was), True, 5)
            # nothing is timed for a text with no times
            assert rig.probe("[Lyrics.waiting, Lyrics.current]") == [False, -1]
            rig.ipc("lyrics", "clear")
            rig.wait_probe("[Lyrics.state, Lyrics.source]", ["none", ""], 5)
            assert rig.ipc("lyrics", "set", " \n ").strip() == "no lines in that"
            rig.ipc("lyrics", "set", "One\nTwo")
            rig.wait_probe("Lyrics.lines.length", 2, 5)
            _track(rig, player, "The next one")
            rig.wait_probe("[Lyrics.state, Lyrics.source, Lyrics.pushed === null]", ["none", "", True], 5)
            assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
        finally:
            rig.ipc("dashboard", "close")


def check_lrc_follows_the_position(rig):
    """A player's own LRC, sent after the track as applesauce sends it: the
    line at the position is the lit one, a seek moves it and the sheet with
    it, playing moves it by the timer; scrolled by hand it is left alone,
    then goes back; the same text sent again changes nothing."""
    with _deck(rig) as player:
        try:
            _open(rig)
            _track(rig, player, "Timed")
            assert rig.probe("Lyrics.state") == "none"
            mark = rig.mark()
            player.tell(text=LRC)
            rig.wait_probe("[Lyrics.state, Lyrics.source, Lyrics.synced, Lyrics.following, Lyrics.lines.length]", ["ready", "player", "line", True, 36], 5)
            rig.wait_probe("Lyrics.current", 0, 5)
            assert rig.probe("Lyrics.lines.slice(0, 6).map(l => l.text)") == ["Zero", "Two and eight", "Four is a line long enough to be folded over on the glass more than once", "Six", "Two and eight", ""]
            # paused: nothing waits
            assert rig.probe("Lyrics.waiting") is False
            player.tell(seek=4.5)
            rig.wait_probe("Lyrics.current", 2, 5)
            # the long line is folded inside the glass, not cut
            wide = rig.probe("(l => { const it = l.itemAtIndex(2); const t = it.children[1]; return [t.lineCount, t.x + t.width <= l.width, t.truncated]; })(%s)" % LIST)
            assert wide[0] >= 2 and wide[1] is True and wide[2] is False, wide
            assert "at line 3: Four is" in rig.ipc("lyrics", "status")
            _shot(rig, "lyrics-timed-early")
            player.tell(seek=90.5)
            rig.wait_probe("Lyrics.current", 21, 5)

            def in_place():
                n, top, high, glass = _line(rig)
                return (n, top, high, glass) if top is not None and abs(top + high / 2 - glass * 0.4) < 3 else None
            rig.wait_for(in_place, 5, what="the line sung at its place on the glass: %s" % (_line(rig),))
            assert rig.probe("%s.contentY - %s.originY > 50" % (LIST, LIST)), "the sheet did not move with the seek"
            _shot(rig, "lyrics-timed")
            # the same lyrics again (another metadata change): the same sheet
            up = rig.probe("Lyrics.shown")
            player.tell(text=LRC)
            rig.settle(0.8)
            assert rig.probe("[Lyrics.shown, Lyrics.current]") == [up, 21]
            # by hand: left where it is put, then back to the singing
            x, y = rig.probe("root.spot(%s)" % GLASS)
            rig.move(round(x), round(y))
            was = rig.probe("%s.contentY" % LIST)
            rig.wheel(-3)
            rig.wait_probe("[%s.held, %s.contentY < %s - 20]" % (GLASS, LIST, was), [True, True], 5)
            player.tell(seek=92.5)
            rig.wait_probe("Lyrics.current", 22, 5)
            assert rig.probe("%s.contentY < %s - 20" % (LIST, was)), "a new line took the sheet out of the hand"
            rig.wait_probe("%s.held" % GLASS, False, 8)
            rig.wait_for(in_place, 5, what="the sheet back at the singing: %s" % (_line(rig),))
            # playing: the timer brings the next line (two seconds apart)
            player.tell(seek=93.5, status="Playing")
            rig.wait_probe("Lyrics.waiting", True, 5)
            rig.wait_probe("Lyrics.current >= 23", True, 6)
            player.tell(status="Paused")
            rig.wait_probe("Lyrics.waiting", False, 5)
            # the deck put away: nothing waits, though it plays
            player.tell(status="Playing")
            rig.wait_probe("Lyrics.waiting", True, 5)
            rig.ipc("dashboard", "close")
            rig.wait_probe("[Players.watched, Lyrics.waiting, Lyrics.following]", [False, False, False], 10)
            player.tell(status="Paused")
            assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
        finally:
            rig.ipc("dashboard", "close")


def check_lyrics_off_stops_the_work(rig):
    """dashboard.media.lyrics off with timed lyrics playing: the glass goes,
    the lines go, no timer is left, and `set` says why not."""
    with _deck(rig) as player:
        try:
            _open(rig)
            _track(rig, player, "Switched off", text=LRC)
            rig.wait_probe("Lyrics.state", "ready", 5)
            player.tell(status="Playing")
            rig.wait_probe("Lyrics.waiting", True, 5)
            rig.write_config({"dashboard": {"media": {"lyrics": False}}})
            rig.wait_probe("[Lyrics.wanted, Lyrics.waiting, Lyrics.state, Lyrics.lines.length, Lyrics.current]", [False, False, "none", 0, -1], 15)
            rig.wait_probe("%s === null" % GLASS, True, 5)
            assert rig.ipc("lyrics", "set", "One").strip().startswith("lyrics are off")
            assert rig.ipc("lyrics", "status").strip() == "off"
            rig.write_config({"dashboard": {"media": {"lyrics": True}}})
            rig.wait_probe("[Lyrics.state, Lyrics.source]", ["ready", "player"], 15)
            player.tell(status="Paused")
        finally:
            rig.write_config({"dashboard": {"media": {"lyrics": True}}})
            rig.wait_probe("Lyrics.wanted", True, 15)
            rig.ipc("dashboard", "close")


def _sauce(n, words=True):
    """applesauce's answer for song n: a line every two seconds, with a
    time for each word or without."""
    lines = []
    for i in range(30):
        start = i * 2.0
        parts = ["Song%d" % n, "line", "num", "ber", str(i)]
        text = "Song%d line number %d" % (n, i)
        lines.append({"start": start, "end": start + 1.8, "part": "Verse", "text": text,
                      "words": [{"start": start + k * 0.3, "end": start + k * 0.3 + 0.3, "text": w} for k, w in enumerate(parts)] if words else []})
    return json.dumps({"id": str(n), "status": "ok", "synced": "word" if words else "line", "lines": lines})


def check_applesauce_is_asked_once_a_track(rig):
    """With applesauce on the deck its address is asked for the track's
    lyrics: once, word by word on the glass; not again for the same track,
    nor for the player's own line-level text arriving after (which changes
    nothing); an answer for another song is not shown; an empty answer is
    asked for once more and then left; nothing is asked with the deck away."""
    body, hits = os.path.join(rig.dir, "sauce.json"), os.path.join(rig.dir, "sauce.hits")
    open(hits, "w").close()
    server = subprocess.Popen([sys.executable, "-I", "-c", SERVER, str(rig.shell_pid()), body, hits], stdout=subprocess.PIPE, text=True)

    def asked():
        # (the deck's keys ask the same port for other things)
        with open(hits) as f:
            return f.read().split().count("/api/v1/lyrics")

    def answer(text):
        tmp = body + ".new"
        with open(tmp, "w") as f:
            f.write(text)
        os.replace(tmp, body)

    try:
        port = int(server.stdout.readline())
        rig.write_config({"dashboard": {"media": {"applesaucePort": port}}})
        rig.wait_probe("Config.dashboard.media.applesaucePort", port, 15)
        with _deck(rig, "applesauce", "applesauce") as player:
            assert rig.probe("Lyrics.isApplesauce") is True
            # the deck away: a track comes and nothing is asked
            answer(_sauce(1))
            _track(rig, player, "Song one", url="https://music.example/song/1")
            assert asked() == 0 and rig.probe("Lyrics.state") == "none", (asked(), rig.probe("[Lyrics.state, Players.watched]"))
            mark = rig.mark()
            _open(rig)
            rig.wait_probe("[Lyrics.state, Lyrics.source, Lyrics.synced, Lyrics.lines.length]", ["ready", "applesauce", "word", 30], 10)
            assert asked() == 1
            player.tell(seek=20.7)
            # line 10 from 20.0: "Song1", "line" and "num" have begun (0, 0.3, 0.6)
            rig.wait_probe("[Lyrics.current, Lyrics.sung]", [10, 3], 5)
            shown = rig.probe("(l => { const t = l.itemAtIndex(10).children[1]; return [t.textFormat === 4, t.text]; })(%s)" % LIST)
            assert shown[0] is True and shown[1].endswith("Song1 line num</font>ber 10"), shown
            _shot(rig, "lyrics-words")
            # the player's own, line by line, a moment later: the richer stays
            up = rig.probe("Lyrics.shown")
            player.tell(text="\n".join("[00:%02d.00]Song1 line number %d" % (i * 2, i) for i in range(30)))
            rig.wait_probe("Lyrics.carried?.sheet?.lines.length", 30, 5)
            still = rig.probe("[Lyrics.source, Lyrics.shown, Lyrics.current, Lyrics.sung]")
            assert still == ["applesauce", up, 10, 3], still
            # playing: the words come by the timer
            player.tell(seek=22.0, status="Playing")
            rig.wait_probe("Lyrics.current === 11 && Lyrics.sung >= 4", True, 5)
            player.tell(status="Paused")
            assert asked() == 1
            # another song while applesauce still answers for the first
            _track(rig, player, "Song two", url="https://music.example/song/2", text="[00:00.00]From the player")
            rig.wait_probe("[Lyrics.state, Lyrics.source, Lyrics.synced]", ["ready", "player", "line"], 5)
            # asked twice (the second after a wait), then no more
            rig.wait_for(lambda: asked() == 3, 10, what="applesauce asked once more for the second song (asked %d times)" % asked())
            rig.wait_probe("Lyrics.asking", "", 5)
            rig.settle(1)
            assert asked() == 3 and rig.probe("[Lyrics.source, Lyrics.lines.length]") == ["player", 1]
            # a third, which applesauce has only at the second asking; then
            # the track's metadata again, and it is not asked again
            answer(_sauce(1))
            _track(rig, player, "Song three", url="https://music.example/song/3")
            answer(_sauce(3, words=False))
            rig.wait_probe("[Lyrics.source, Lyrics.synced, Lyrics.lines[0]?.text]", ["applesauce", "line", "Song3 line number 0"], 12)
            n = asked()
            player.tell(text=None)
            rig.settle(1)
            assert asked() == n, "the same track was asked after again"
            assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        server.kill()
        server.wait(5)
        rig.write_config({"dashboard": {"media": {"applesaucePort": 10767}}})
        rig.ipc("dashboard", "close")


def check_glass_at_the_text_sizes(rig):
    """At text sizes 1 and 1.35 the glass stays the cover's width under it,
    inside the deck's plate, the deck is no higher for it, and the line sung
    lies inside the glass."""
    with _deck(rig) as player:
        try:
            for scale in (1, 1.35):
                rig.write_config({"appearance": {"fontScale": scale}, "dashboard": {"media": {"lyrics": False}}})
                rig.wait_probe("[Config.appearance.fontScale, Lyrics.wanted]", [scale, False], 15)
                _open(rig)
                _track(rig, player, "Sized %s" % scale, text=LRC)
                rig.settle(0.6)
                without = rig.probe("root.panel('dashboard', '').height")
                rig.write_config({"dashboard": {"media": {"lyrics": True}}})
                rig.wait_probe("[Lyrics.state, Lyrics.current]", ["ready", 0], 15)
                player.tell(seek=76.5)
                rig.wait_probe("Lyrics.current", 14, 5)
                rig.settle(0.8)
                assert rig.probe("root.panel('dashboard', '').height") == without, "the deck is higher with lyrics at %s" % scale
                art, glass, plate = rig.probe("(g => { const a = g.parent.children[0], d = root.panel('dashboard', ''); const p = a.mapToItem(null, 0, 0), q = g.mapToItem(null, 0, 0), r = d.mapToItem(null, 0, 0); return [[p.x, p.y, a.width, a.height], [q.x, q.y, g.width, g.height], [r.x, r.y, d.width, d.height]]; })(%s)" % GLASS)
                assert glass[0] == art[0] and glass[2] == art[2], (scale, art, glass)
                assert glass[1] + glass[3] <= plate[1] + plate[3] and glass[3] >= 60, (scale, glass, plate)
                n, top, high, inside = _line(rig)
                assert top is not None and top >= -1 and top + high <= inside + 1, (scale, n, top, high, inside)
                _shot(rig, "lyrics-size-%s" % scale)
                rig.ipc("dashboard", "close")
                rig.wait_probe("Players.watched", False, 10)
        finally:
            rig.write_config({"appearance": {"fontScale": 1}, "dashboard": {"media": {"lyrics": True}}})
            rig.wait_probe("Config.appearance.fontScale", 1, 15)
            rig.ipc("dashboard", "close")
