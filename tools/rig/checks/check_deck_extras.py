# tools/rig/checks/check_deck_extras.py
"""The tape deck's keys for what MPRIS has no word for (services/Players.qml,
services/playlists.py): with applesauce on the deck the favourite, library
and autoplay keys are there, show what its local API says and change it,
with no token sent; its playlists come by the standard MPRIS interface and
one is played; a player with no such API has none of the keys. The player is
check_lyrics.py's stand-in, applesauce's API a small server in the shell's
network namespace that keeps the three things and writes what it was asked."""

import json
import os
import shutil
import subprocess
import sys

from check_lyrics import _deck, _open, _track

RIG = {"group": "deckextras", "timeout": 180}

# (the namespaces, as check_lyrics.py's server and check_netmon.py's helper)
SERVER = r"""
import ctypes, fcntl, http.server, json, os, socket, struct, sys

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

state = {"favorite": False, "library": False, "autoplay": False}

class Answer(http.server.BaseHTTPRequestHandler):
    def note(self, body):
        with open(sys.argv[2], "a") as f:
            f.write(json.dumps([self.command, self.path, body, "apptoken" in self.headers]) + "\n")
    def say(self, what):
        body = json.dumps(what).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
    def do_GET(self):
        self.note(None)
        if self.path == "/api/v1/playback/now-playing":
            self.say({"status": "ok", "info": {"name": "Rig", "inFavorites": state["favorite"], "inLibrary": state["library"]}})
        elif self.path == "/api/v1/playback/autoplay":
            self.say({"status": "ok", "value": state["autoplay"]})
        else:
            self.send_error(404)
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers.get("Content-Length") or 0)) or b"{}")
        self.note(body)
        if self.path == "/api/v1/playback/set-rating":
            state["favorite"] = body.get("rating") == 1
        elif self.path == "/api/v1/playback/add-to-library":
            state["library"] = True
        elif self.path == "/api/v1/playback/toggle-autoplay":
            state["autoplay"] = not state["autoplay"]
        else:
            self.send_error(404)
            return
        self.say({"status": "ok"})
    def log_message(self, *a):
        pass

srv = http.server.HTTPServer(("127.0.0.1", 0), Answer)
print(srv.server_address[1], flush=True)
srv.serve_forever()
"""


def _key(icon):
    return "root.find(root.panel('dashboard', ''), 'icon', '%s')" % icon


def _press(rig, icon):
    x, y = rig.probe("root.spot(%s)" % _key(icon))
    rig.click(round(x), round(y))


def check_a_plain_player_has_no_such_keys(rig):
    """A player whose bus name is neither Cider's nor applesauce's: no
    extras are read and the three keys are not on the deck."""
    with _deck(rig) as player:
        try:
            _open(rig)
            _track(rig, player, "Plain")
            assert rig.probe("[Players.hasApi, Players.extras]") == [False, None]
            assert rig.probe("[%s === null, %s === null, %s === null]" % (_key("favorite"), _key("library_add"), _key("all_inclusive"))) == [True, True, True]
        finally:
            rig.ipc("dashboard", "close")


def check_applesauce_has_the_keys(rig):
    """applesauce on the deck: the keys show what its API says, each press
    reaches it and the lamp follows, and no request carries a token."""
    asked = os.path.join(rig.dir, "extras.asked")
    open(asked, "w").close()
    server = subprocess.Popen([sys.executable, "-I", "-c", SERVER, str(rig.shell_pid()), asked], stdout=subprocess.PIPE, text=True)

    def calls():
        with open(asked) as f:
            return [json.loads(line) for line in f if line.strip()]

    try:
        port = int(server.stdout.readline())
        rig.write_config({"dashboard": {"media": {"applesaucePort": port}}})
        rig.wait_probe("Config.dashboard.media.applesaucePort", port, 15)
        with _deck(rig, "applesauce", "applesauce") as player:
            _track(rig, player, "Sauce")
            # the deck away: nothing is asked
            assert rig.probe("[Players.hasApi, Players.extras]") == [True, None] and calls() == []
            mark = rig.mark()
            _open(rig)
            rig.wait_probe("[Players.extras?.favorite, Players.extras?.library, Players.extras?.autoplay]", [False, False, False], 10)
            rig.wait_probe("[%s.lit, %s.lit, %s.lit]" % (_key("favorite"), _key("library_add"), _key("all_inclusive")), [False, False, False], 5)
            rig.settle(0.6)
            _press(rig, "favorite")
            rig.wait_for(lambda: ["POST", "/api/v1/playback/set-rating", {"rating": 1}, False] in calls(), 10, what="the heart reaching applesauce: %s" % calls()[-3:])
            rig.wait_probe("[Players.extras?.favorite, %s.lit]" % _key("favorite"), [True, True], 10)
            _press(rig, "library_add")
            rig.wait_probe("[Players.extras?.library, %s !== null]" % _key("library_add_check"), [True, True], 10)
            _press(rig, "all_inclusive")
            rig.wait_probe("[Players.extras?.autoplay, %s.lit]" % _key("all_inclusive"), [True, True], 10)
            # the answers, not only the lamps lit at the press: read again
            # (pressed one on the heels of another: each still gets there)
            rig.wait_for(lambda: [c[1].rsplit("/", 1)[1] for c in calls() if c[0] == "POST"] == ["set-rating", "add-to-library", "toggle-autoplay"], 10,
                         what="the three presses at applesauce, in order: %s" % [c[:2] for c in calls() if c[0] == "POST"])
            rig.wait_probe("Players.extraNext.length", 0, 5)
            rig.settle(1.2)
            rig.probe("(Players.readExtras(''), true)")
            rig.settle(1.2)
            assert rig.probe("[Players.extras.favorite, Players.extras.library, Players.extras.autoplay]") == [True, True, True]
            _press(rig, "favorite")
            rig.wait_for(lambda: ["POST", "/api/v1/playback/set-rating", {"rating": 0}, False] in calls(), 10, what="the heart taken back: %s" % calls()[-3:])
            rig.wait_probe("Players.extras?.favorite", False, 10)
            assert not any(c[3] for c in calls()), "a token was sent to applesauce: %s" % [c for c in calls() if c[3]]
            assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        server.kill()
        server.wait(5)
        rig.write_config({"dashboard": {"media": {"applesaucePort": 10767}}})
        rig.ipc("dashboard", "close")


def check_applesauce_lists_its_playlists(rig):
    """Its playlists come by org.mpris.MediaPlayer2.Playlists, with nothing
    said about a token, and one asked for by name is played."""
    from rig import Skip
    if not shutil.which("busctl"):
        raise Skip("no busctl here")
    with _deck(rig, "applesauce", "applesauce") as player:
        player.tell(playlists=["Morning", "Night shift"])
        _track(rig, player, "Listed")

        def listed():
            got = rig.ipc("media", "playlists").strip()
            assert got.split("\n") == ["Morning", "Night shift"], got
            return True
        rig.wait_for(listed, 15, what="applesauce's playlists: %r, %r" % (rig.probe("Players.playlists"), rig.probe("Players.playlistsNote")))
        assert rig.ipc("media", "playlist", "night").strip() == "playing Night shift"

        def played():
            with open(player.log) as f:
                return "playlist Night shift" in f.read().split("\n")
        rig.wait_for(played, 10, what="the playlist played")
