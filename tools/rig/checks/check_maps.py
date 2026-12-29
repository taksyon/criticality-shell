# tools/rig/checks/check_maps.py
"""SITE SURVEY, the maps, on a tile server and a geocoder of the check's
own: the tiles asked for are those of the view and one ring round it, by
the app's own name and over two connections at most; what came is shown
from disk the next time, kept as long as the server says and asked for
with "has it changed" after; a drag, the wheel, the keys and a pinch move
the view as they should; a search goes out on Enter alone; places are
saved, renamed, taken off and put back; offline what was kept still shows,
and nothing is asked while the window is shut or unseen."""

import base64
import contextlib
import json
import math
import os
import struct
import subprocess
import sys
import time

from rig import tool

# (a network namespace of the shell's own: any port is free there)
PORT = 8765
RIG = {"group": "maps", "timeout": 180, "config": {"maps": {"tiles": "http://127.0.0.1:%d/{z}/{x}/{y}.png" % PORT}}}

TITLE = "Site survey"
PANE = "Maps.pane"
MAP = PANE + ".map"
AGENT = "desktop-map-viewer/1.0"
VIENNA = (48.2082, 16.3738)

# The server, in the shell's own network namespace (as check_netmon.py's
# helper gets there), where it brings the loopback up. What it does is in a
# file read at every request ({cache: the Cache-Control to send, status,
# delay, bad}), and each request is a line of another: what was asked, by
# whom, and how many connections were open.
SERVER = r"""
import ctypes, fcntl, json, os, socket, struct, sys, threading, time, urllib.parse, zlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

pid, port, manner, book = sys.argv[1], int(sys.argv[2]), sys.argv[3], sys.argv[4]
pictures = sys.argv[5] if len(sys.argv) > 5 else ""
libc = ctypes.CDLL(None, use_errno=True)
for ns, flag in (("user", 0x10000000), ("net", 0x40000000)):
    fd = os.open("/proc/%s/ns/%s" % (pid, ns), os.O_RDONLY)
    if libc.setns(fd, flag) != 0:
        raise OSError(ctypes.get_errno(), "setns " + ns)
ctl = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
flags = struct.unpack("16sH", fcntl.ioctl(ctl, 0x8913, struct.pack("16sH", b"lo", 0)))[1]
if not flags & 1:
    fcntl.ioctl(ctl, 0x8914, struct.pack("16sH", b"lo", flags | 1))

lock, open_now = threading.Lock(), [0]

def png(z, x, y):
    # a colour a tile, light as a map is, with a dark square in the middle
    ground = bytes((150 + x * 37 % 100, 150 + y * 53 % 100, 150 + z * 29 % 100))
    plain, mark = ground * 256, ground * 96 + b"\x10\x10\x10" * 64 + ground * 96
    raw = b"".join(b"\0" + (mark if 96 <= row < 160 else plain) for row in range(256))
    chunk = lambda kind, data: struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 256, 256, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b"")

PLACES = {"springfield": [
    {"name": "Springfield", "latitude": 39.8, "longitude": -89.64, "admin1": "Illinois", "country": "United States", "feature_code": "PPLA", "population": 116250},
    {"name": "Nowhere", "latitude": "39", "longitude": None},
    {"name": "Springfield", "latitude": 42.1, "longitude": -72.59, "admin1": "Massachusetts", "country": "United States", "feature_code": "PPLA2", "population": 155929}]}

class Desk(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def setup(self):
        with lock:
            open_now[0] += 1
        super().setup()
    def finish(self):
        with lock:
            open_now[0] -= 1
        try:
            super().finish()
        except OSError:
            pass
    def log_message(self, *a):
        pass
    def say(self, status, body=b"", kind="image/png", **more):
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        for k, v in more.items():
            self.send_header(k.replace("_", "-"), v)
        self.end_headers()
        if status != 304:
            self.wfile.write(body)
    def do_GET(self):
        with open(manner) as f:
            how = json.load(f)
        with lock:
            with open(book, "a") as f:
                f.write(json.dumps({"path": self.path, "agent": self.headers.get("User-Agent"), "tag": self.headers.get("If-None-Match"),
                                    "cookie": self.headers.get("Cookie"), "open": open_now[0], "at": time.time()}) + "\n")
        time.sleep(how.get("delay", 0))
        try:
            self.answer(how)
        except OSError:
            self.close_connection = True
    def answer(self, how):
        url = urllib.parse.urlparse(self.path)
        if url.path == "/v1/search":
            name = urllib.parse.parse_qs(url.query)["name"][0].lower()
            return self.say(200, json.dumps({"results": PLACES[name]} if name in PLACES else {}).encode(), "application/json")
        if how.get("status", 200) != 200:
            return self.say(how["status"])
        z, x, y = (int(n) for n in url.path[1:-4].split("/"))
        assert 0 <= x < 1 << z and 0 <= y < 1 << z
        tag = '"%d-%d-%d"' % (z, x, y)
        more = {"ETag": tag, "Set_Cookie": "who=you"}
        if how.get("cache"):
            more["Cache_Control"] = how["cache"]
        if self.headers.get("If-None-Match") == tag:
            return self.say(304, **more)
        body = png(z, x, y)
        if pictures:
            with open("%s/%d_%d.png" % (pictures, x % 3, y % 3), "rb") as f:
                body = f.read()
        self.say(200, b"no picture" if how.get("bad") else body, **more)

class Server(ThreadingHTTPServer):
    daemon_threads = True
    allow_reuse_address = True
    def handle_error(self, request, client_address):
        pass  # (a tile not wanted any more is hung up on)

server = Server(("127.0.0.1", port), Desk)
print("up", flush=True)
threading.Thread(target=server.serve_forever, daemon=True).start()
sys.stdin.read()
"""


class Server:
    def __init__(self, rig, pictures=""):
        self.manner = os.path.join(rig.work_dir, "maps-manner.json")
        self.book = os.path.join(rig.work_dir, "maps-book.jsonl")
        self.set()
        self.clear()
        self.proc = subprocess.Popen([sys.executable, "-I", "-c", SERVER, str(rig.shell_pid()), str(PORT), self.manner, self.book] + ([pictures] if pictures else []),
                                     stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
        assert self.proc.stdout.readline().strip() == "up", "the tile server did not start"

    def set(self, **how):
        with open(self.manner + ".new", "w") as f:
            json.dump(how, f)
        os.replace(self.manner + ".new", self.manner)

    def clear(self):
        open(self.book, "w").close()

    def asked(self):
        with open(self.book) as f:
            return [json.loads(line) for line in f]

    def tiles(self):
        return [tuple(int(n) for n in a["path"][1:-4].split("/")) for a in self.asked() if a["path"].endswith(".png")]

    def stop(self):
        if self.proc.poll() is None:
            self.proc.stdin.close()
            self.proc.wait(10)


@contextlib.contextmanager
def _server(rig, **how):
    server = Server(rig)
    server.set(**how)
    try:
        yield server
    finally:
        server.stop()


def _named(name):
    return "root.find(%s, 'objectName', '%s')" % (PANE, name)


def _open(rig):
    rig.ipc("maps", "open")
    rig.wait_probe("%s?.begun ?? false" % PANE, True, 10)
    rig.probe("(Maps.geocoder = 'http://127.0.0.1:%d/v1/search', 1)" % PORT)


def _shut(rig):
    rig.ipc("maps", "close")
    rig.wait_for(lambda: rig.probe(PANE + " === null"), 10, what="the window shut")


def _show(rig, lat, lon, zoom):
    rig.probe("(%s.show(%r, %r, %r), 1)" % (MAP, lat, lon, zoom))


def _view(rig):
    return rig.probe("(m => [m.latitude, m.longitude, m.zoom])(%s)" % MAP)


def _all_here(rig, server, timeout=20):
    """Every tile in view has come, and nothing more is on its way."""
    rig.wait_probe("(m => [m.missing, m.trouble])(%s)" % MAP, [0, ""], timeout)
    was = [-1]

    def quiet():
        n = len(server.asked())
        same = n == was[0]
        was[0] = n
        return same and rig.probe(MAP + ".missing") == 0
    rig.wait_for(quiet, timeout, interval=0.6, what="the tiles all here")


def _forget(rig):
    """Another, empty disk cache and an empty list of places."""
    import shutil
    shutil.rmtree(os.path.join(rig.dir, "cache", "criticality", "maps"), ignore_errors=True)


def _at(rig, x, y):
    """Where on the screen a point of the map is."""
    win = rig.wait_for(lambda: [w for w in rig.windows() if w["title"] == TITLE][0], 10, what="the window")
    p = rig.probe("(p => [p.x, p.y])(%s.mapToItem(null, %r, %r))" % (MAP, x, y))
    # (sway's border of 2 px, left of what the window draws)
    return round(win["rect"][0] + 2 + p[0]), round(win["rect"][1] + p[1])


def _keys_to_the_map(rig):
    """The pointer in over the map's edge: the keys come with it."""
    rig.move(*_at(rig, -100, 300))
    rig.move(*_at(rig, -110, 310))
    rig.move(*_at(rig, 300, 300))
    rig.move(*_at(rig, 310, 310))
    rig.wait_probe(_named("mapsDesk") + ".focus", True, 5)


def _still_window(rig):
    was = [None]

    def same():
        now = [w["rect"] for w in rig.windows() if w["title"] == TITLE]
        ok = now and now == was[0]
        was[0] = now
        return ok
    rig.wait_for(same, 10, interval=0.25, what="the window to hold still")


def _tiles_of(lat, lon, zoom, width, height, ring):
    """The tiles a view of that size has in it, and so many rings more."""
    z = round(zoom)
    n = 1 << z
    side = 256 * 2 ** (zoom - z)
    cx = (lon / 360 + 0.5) * n
    s = math.sin(math.radians(lat))
    cy = (0.5 - math.log((1 + s) / (1 - s)) / (4 * math.pi)) * n
    left, right = math.floor(cx - width / 2 / side), math.floor(cx + width / 2 / side)
    top, bottom = math.floor(cy - height / 2 / side), math.floor(cy + height / 2 / side)
    return {(z, x % n, y) for x in range(left - ring, right + ring + 1) for y in range(max(0, top - ring), min(n - 1, bottom + ring) + 1)}


def _near(a, b, by=1e-4):
    return all(abs(p - q) <= by for p, q in zip(a, b)) and len(a) == len(b)


def check_the_tiles_of_the_view(rig):
    """Those in view first, then one ring round them, each once, by the
    app's own name, with no cookie, over two connections at most."""
    mark = rig.mark()
    _forget(rig)
    with _server(rig, cache="max-age=86400", delay=0.03) as server:
        try:
            _open(rig)
            _all_here(rig, server)
            for zoom in (12, 5.3):
                server.clear()
                _show(rig, *VIENNA, zoom)
                _all_here(rig, server)
                asked = server.tiles()
                w, h = rig.probe("[%s.width, %s.height]" % (MAP, MAP))
                inside, ring = (_tiles_of(*VIENNA, zoom, w, h, n) for n in (0, 1))
                assert set(asked) == ring, "at %s: too many %s, missing %s" % (zoom, sorted(set(asked) - ring), sorted(ring - set(asked)))
                assert len(asked) == len(set(asked)), "asked for twice"
                # (over two connections the last of the view and the first of
                # the ring are on their way at once, and may come in swapped)
                assert inside <= set(asked[:len(inside) + 1]), "the ring was asked for before the view"
            for a in server.asked():
                assert a["agent"] == AGENT and a["cookie"] is None, a
            assert max(a["open"] for a in server.asked()) == 2, "connections: %s" % sorted({a["open"] for a in server.asked()})
            # the licence is on show, and leads to its page
            rig.wait_probe(_named("mapsCredit") + ".visible", True)
            assert "OpenStreetMap" in rig.probe(_named("mapsCredit") + ".text")
            assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
        finally:
            _shut(rig)


def check_what_the_view_left_is_dropped(rig):
    """Gone elsewhere before they came, a view's tiles are not asked for
    any more, but for the two on the wire."""
    _forget(rig)
    with _server(rig, cache="max-age=86400") as server:
        try:
            _open(rig)
            _show(rig, *VIENNA, 12)
            _all_here(rig, server)
            server.set(cache="max-age=86400", delay=0.5)
            server.clear()
            _show(rig, 10, 20, 12)
            rig.wait_for(lambda: len(server.tiles()) >= 2, 10, what="the first two asked for")
            _show(rig, -10, 100, 12)
            server.set(cache="max-age=86400", delay=0.02)
            _all_here(rig, server)
            w, h = rig.probe("[%s.width, %s.height]" % (MAP, MAP))
            first = [t for t in server.tiles() if t in _tiles_of(10, 20, 12, w, h, 1)]
            assert 2 <= len(first) <= 4, "%d tiles of the view left behind were asked for" % len(first)
            # through six levels at once: none of those on the way
            server.clear()
            rig.probe("(%s.glass.step(-6, %s.glass.aim), 1)" % (PANE, PANE))
            rig.wait_probe(MAP + ".zoom", 6)
            _all_here(rig, server)
            levels = {t[0] for t in server.tiles()}
            assert levels == {6}, "levels asked for on the way out: %s" % sorted(levels)
        finally:
            _shut(rig)


def _kept(rig):
    """{(z, x, y): until when it is good, s since the epoch}"""
    out = {}
    top = os.path.join(rig.dir, "cache", "criticality", "maps")
    for d, _dirs, files in os.walk(top):
        for name in files:
            with open(os.path.join(d, name), "rb") as f:
                magic, until = struct.unpack(">Iq", f.read(12))
            assert magic == 0x43544C31
            z, x = d.split("/")[-2:]
            out[(int(z), int(x), int(name.split(".")[0]))] = until
    return out


def check_the_disk_has_them_the_second_time(rig):
    """Opened again the view is where it was and nothing is asked for; a
    server that says nothing has its tiles kept seven days; what is past
    its time is asked for with its tag, and shown meanwhile; a kept file
    that is garbage is fetched anew; and over the limit the oldest go."""
    mark = rig.mark()
    _forget(rig)
    with _server(rig) as server:
        try:
            _open(rig)
            _show(rig, *VIENNA, 13)
            _all_here(rig, server)
            w, h = rig.probe("[%s.width, %s.height]" % (MAP, MAP))
            view = _tiles_of(*VIENNA, 13, w, h, 1)
            rig.wait_for(lambda: view <= set(_kept(rig)), 5, what="all of the view on the disk")
            kept = _kept(rig)
            week = 7 * 24 * 3600
            assert all(abs(until - time.time() - week) < 120 for until in kept.values()), "kept for %s s" % {round(u - time.time()) for u in kept.values()}
            top = os.path.join(rig.dir, "cache", "criticality", "maps")
            assert os.stat(top).st_mode & 0o77 == 0, "others can read where you looked"
            _shut(rig)
            server.clear()
            _open(rig)
            assert _near(_view(rig), [*VIENNA, 13]), _view(rig)
            _all_here(rig, server)
            assert server.asked() == [], "asked again for what the disk has: %d" % len(server.asked())

            # past its time
            server.set(cache="max-age=0")
            _show(rig, 40, 20, 13)
            _all_here(rig, server)
            _shut(rig)
            server.clear()
            server.set(cache="max-age=50000", delay=0.05)
            _open(rig)
            _all_here(rig, server)
            asked = server.asked()
            assert asked and all(a["tag"] == '"%s"' % a["path"][1:-4].replace("/", "-") for a in asked), asked[:3]
            soon = {t: u for t, u in _kept(rig).items() if t in server.tiles()}
            assert soon and all(49000 < u - time.time() < 50100 for u in soon.values()), "not kept for longer after a 304"
            _shut(rig)

            # garbage on the disk
            middle = next(iter(_tiles_of(40, 20, 13, 1, 1, 0)))
            folder = next(d for d in os.listdir(top))
            with open(os.path.join(top, folder, *map(str, middle)) + ".tile", "wb") as f:
                f.write(b"no tile")
            server.clear()
            _open(rig)
            _all_here(rig, server)
            assert server.tiles() == [middle], server.tiles()

            # a limit of 60 kB
            before = len(_kept(rig))
            size = lambda: sum(os.path.getsize(os.path.join(d, n)) for d, _x, files in os.walk(top) for n in files)  # noqa: E731
            assert size() > 60 * 1024, size()
            rig.probe("(%s.keep = 60 / 1024, 1)" % MAP)
            rig.wait_for(lambda: size() <= 60 * 1024, 10, what="the disk's share cut down")
            assert 0 < len(_kept(rig)) < before
            rig.probe("(%s.keep = 0, 1)" % MAP)
            assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
        finally:
            _shut(rig)


def check_a_hand_on_the_map(rig):
    """A drag takes the ground along under the pointer; a notch of the
    wheel goes a level nearer about the pointer; two fingers move the map;
    the keys move and zoom it; a pinch zooms the map, and the window is
    not magnified; and the scale's bar is as long as it says."""
    mark = rig.mark()
    place = lambda x, y: rig.probe("(p => [p.y, p.x])(%s.placeAt(%r, %r))" % (MAP, x, y))  # noqa: E731
    with _server(rig, cache="max-age=86400") as server:
        rig.write_config({"scroll": {"coast": False}})
        try:
            _open(rig)
            _still_window(rig)
            _show(rig, *VIENNA, 12)
            _all_here(rig, server)
            w, h = rig.probe("[%s.width, %s.height]" % (MAP, MAP))
            a, b = (round(w / 2), round(h / 2)), (round(w / 2) - 140, round(h / 2) + 90)
            held = place(*a)
            rig.drag(_at(rig, *a), _at(rig, *b))
            rig.wait_for(lambda: _near(place(*b), held, 0.0008), 5, what="the ground under the hand (%s, %s)" % (held, place(*b)))
            here = _view(rig)
            assert abs(here[1] - VIENNA[1] - 140 * 360 / (256 * 4096)) < 0.0005, here

            # the wheel, about the pointer
            rig.move(*_at(rig, *b))
            under = place(*b)
            for turn, zoom in ((-1, 13), (-1, 14), (1, 13)):
                rig.wheel(turn)
                rig.wait_probe(MAP + ".zoom", zoom)
                assert _near(place(*b), under, 0.0005), (under, place(*b))
            text = rig.probe(_named("mapsPointer") + ".text").split(", ")
            assert _near([float(t) for t in text], under, 0.0005), (text, under)

            # two fingers
            was = _view(rig)
            rig.pointer.scroll(60)
            rig.wait_for(lambda: _view(rig)[0] < was[0], 5, what="the map moved by two fingers")
            assert _view(rig)[2] == 13

            # the keys (the pointer's coming in gave them)
            rig.wait_probe(_named("mapsDesk") + ".activeFocus", True, 5)
            for key, at, way in (("Right", 1, 1), ("h", 1, -1), ("Up", 0, 1), ("j", 0, -1)):
                was = _view(rig)
                rig.key(key)
                rig.wait_for(lambda: (_view(rig)[at] - was[at]) * way > 0, 5, what="%s to move the map" % key)
                assert abs(_view(rig)[1 - at] - was[1 - at]) < 1e-9, key
            rig.key("plus")
            rig.wait_probe(MAP + ".zoom", 14)
            rig.key("minus")
            rig.wait_probe(MAP + ".zoom", 13)

            # a pinch (there is no touchpad here: the handler is given one)
            rig.probe("(%s.glass.pinch.zoomed(1.5, Qt.point(%r, %r)), 1)" % (PANE, w / 2, h / 2))
            assert abs(_view(rig)[2] - 13 - math.log2(1.5)) < 1e-6, _view(rig)
            assert rig.probe("Windows.keeper('maps').window.pinch.enabled") is False, "a pinch can magnify the maps' window"
            assert rig.probe("%s.glass.pinch.parent === %s" % (PANE, MAP)), "the pinch is not the map's own"

            # the scale: its bar against the ground it lies on
            said, bar, per = rig.probe("[%s.metres, %s.width, %s.metresPerPixel]" % (_named("mapsScale"), _named("mapsScaleBar"), MAP))
            assert abs(bar * per - said) < 1e-6 * said and str(said)[0] in "125", (said, bar, per)
            lat = math.radians(_view(rig)[0])
            assert abs(per - 40075016.686 * math.cos(lat) / 256 / 2 ** _view(rig)[2]) < 0.01, per

            # never past the poles, and round the world sideways
            _show(rig, 89, 179.99, 3)
            rig.probe("(%s.pan(-300, 9000), 1)" % MAP)
            lat, lon, zoom = _view(rig)
            assert -180 <= lon < -100 and place(0, 0)[0] < 85.06 and place(w / 2, 0)[0] > 85, (lat, lon, place(w / 2, 0))
            assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
        finally:
            rig.write_config({"scroll": {"coast": True}})
            _shut(rig)


def check_let_go_it_coasts(rig):
    """A map thrown goes on a little and comes to rest."""
    with _server(rig, cache="max-age=86400"):
        try:
            _open(rig)
            _still_window(rig)
            _show(rig, *VIENNA, 12)
            # (let go of on the move: held still first, it stays)
            rig.move(*_at(rig, 400, 200))
            rig.pointer.press()
            rig.pointer.glide(*_at(rig, 200, 200), steps=10)
            rig.pointer.release()
            rig.settle(0.3)
            rig.wait_probe("(g => [g.vx, g.vy])(%s.glass)" % PANE, [0, 0], 8)
            gone = (_view(rig)[1] - VIENNA[1]) * 256 * 4096 / 360
            assert gone > 215, "it stopped dead at %d px" % gone
        finally:
            _shut(rig)


def check_search_and_saved_places(rig):
    """A name is looked up on Enter, once, and not a key before; Enter
    again goes to the first hit, with a mark. The mark is saved, renamed,
    taken off and put back, and the file holds what the list shows, with
    what the shell does not know in it left alone. Coordinates go nowhere
    but to the place."""
    mark = rig.mark()
    on_disk = lambda: rig.read_state("maps.json") or {}  # noqa: E731
    whole = lambda: on_disk().get("places", [])  # noqa: E731
    names = lambda: [p.get("name") if isinstance(p, dict) else p for p in whole()]  # noqa: E731
    with _server(rig, cache="max-age=86400") as server:
        try:
            # (there once before: a file that is not is not watched)
            rig.probe("(Maps.keepView(1, 2, 3), Maps.flush(), 1)")
            rig.write_state("maps.json", {"note": "mine", "places": [{"name": "Old one", "lat": 1.5, "lon": 2.5, "zoom": 9, "since": 1986}, "scribble"]})
            rig.wait_probe("Maps.list.map(p => p.name)", ["Old one"], 5)
            _open(rig)
            _still_window(rig)
            rig.click(*_at(rig, 300, 300))
            rig.wait_probe(_named("mapsDesk") + ".activeFocus", True, 5)
            _all_here(rig, server)
            server.clear()
            rig.key("slash")
            # (`focus`: the keyboard itself goes with each run of the typing)
            rig.wait_probe(_named("mapsSearch") + ".focus", True, 5)
            rig.type("springfield")
            rig.wait_probe(_named("mapsSearch") + ".text", "springfield")
            rig.settle(0.8)
            assert server.asked() == [], "asked as it was typed: %s" % server.asked()
            rig.key("Return")
            rig.wait_probe("Maps.hits.map(h => h.detail)", ["Illinois, United States", "Massachusetts, United States"])
            searches = [a["path"] for a in server.asked() if "search" in a["path"]]
            assert len(searches) == 1 and searches[0].endswith("name=springfield"), searches
            rig.shot("maps-search")
            rig.wait_probe(_named("mapsFound") + ".focus", True, 5)
            rig.key("j")
            rig.key("Return")
            rig.wait_for(lambda: _near(_view(rig), [42.1, -72.59, 12], 1e-6), 5, what="the map at the second")
            assert rig.probe("[Maps.mark.name, %s.visible]" % _named("mapsMark")) == ["Springfield", True]
            spot = rig.probe("(p => [p.x, p.y])(%s)" % _named("mapsMark"))
            size = rig.probe("[%s.width, %s.height]" % (MAP, MAP))
            assert _near(spot, [n / 2 for n in size], 1), (spot, size)

            # saved, and named at once
            rig.key("s")
            rig.wait_for(lambda: names() == ["Old one", "scribble", "Springfield"], 5, what="the place in the file")
            rig.wait_probe(_named("mapsName") + "?.focus ?? false", True, 5)
            rig.type("Relief station")
            rig.key("Return")
            rig.wait_for(lambda: names()[2] == "Relief station", 5, what="the new name in the file")
            assert _near([whole()[2]["lat"], whole()[2]["lon"]], [42.1, -72.59], 1e-6) and whole()[0]["since"] == 1986 and on_disk()["note"] == "mine", on_disk()

            # taken off, and put back where it was
            rig.wait_probe("(l => [l.focus, l.currentIndex])(%s)" % _named("mapsSaved"), [True, 1], 5)
            rig.key("k")
            rig.key("Delete")
            rig.wait_for(lambda: whole()[0] == "scribble" and len(whole()) == 2, 5, what="the first off the list")
            back = rig.probe("(k => { const p = k.mapToItem(null, k.width / 2, k.height / 2); return [k.visible, p.x, p.y]; })(%s)" % _named("mapsPutBack"))
            win = [w for w in rig.windows() if w["title"] == TITLE][0]["rect"]
            assert back[0] is True
            rig.click(round(win[0] + back[1]), round(win[1] + back[2]))
            rig.wait_for(lambda: len(whole()) == 3 and whole()[0].get("since") == 1986, 5, what="the first put back")

            # coordinates: nobody is asked
            server.clear()
            rig.key("slash")
            rig.wait_probe(_named("mapsSearch") + ".focus", True, 5)
            rig.key("ctrl+a")
            rig.type("-33.9, 151.2")
            rig.key("Return")
            rig.wait_for(lambda: _near(_view(rig)[:2], [-33.9, 151.2], 1e-6), 5, what="the map at the coordinates")
            assert not [a for a in server.asked() if "search" in a["path"]]
            # nothing by the name, and the geocoder gone
            rig.probe("(Maps.find('atlantis'), 1)")
            rig.wait_probe("Maps.said", "NOTHING BY THAT NAME")

            # out of the window
            rig.probe("(Maps.setMark(51.5, -0.125, ''), 1)")
            rig.probe("(%s.map.show(51.5, -0.125, 12), 1)" % PANE)
            _keys_to_the_map(rig)
            rig.key("y")
            rig.key("o")
            paste = lambda: subprocess.run([tool("wl-paste"), "--no-newline"], env=rig.env(), stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=5).stdout  # noqa: E731
            rig.wait_for(lambda: paste() == "51.50000, -0.12500", 5, what="the coordinates copied")
            rig.wait_for(lambda: [c for c in rig.stub_calls("xdg-open") if c["args"] == ["https://www.openstreetmap.org/?mlat=51.50000&mlon=-0.12500#map=12/51.50000/-0.12500"]], 5, what="the place opened")
            # Escape takes the mark off, and leaves the window
            rig.key("Escape")
            rig.wait_probe("[Maps.mark, Maps.windowOpen]", [None, True])
            assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
        finally:
            _shut(rig)
            rig.probe("(Maps.clear(), Maps.mark = null, Maps.places = [], Maps.keep(), 1)")


def check_home_is_where_the_weather_is_for(rig):
    """Home goes to the weather's coordinates, or looks its place name up;
    with neither known its key is out."""
    with _server(rig, cache="max-age=86400") as server:
        try:
            _open(rig)
            rig.write_config({"dashboard": {"weather": {"location": ""}}})
            rig.wait_probe("[Maps.homeKnown, %s.enabled]" % _named("mapsHome"), [False, False])
            rig.write_config({"dashboard": {"weather": {"location": "51.5, -0.12"}}})
            rig.wait_probe("Maps.homeKnown", True)
            server.clear()
            rig.probe("(Maps.goHome(), 1)")
            assert _near(_view(rig), [51.5, -0.12, 12], 1e-6), _view(rig)
            rig.write_config({"dashboard": {"weather": {"location": "Springfield"}}})
            rig.wait_probe("[Maps.homeKnown, Maps.home]", [True, None])
            assert not [a for a in server.asked() if "search" in a["path"]], "looked up before Home was asked for"
            rig.probe("(Maps.goHome(), 1)")
            rig.wait_for(lambda: _near(_view(rig), [39.8, -89.64, 12], 1e-6), 5, what="the map at home")
        finally:
            rig.write_config({"dashboard": {"weather": {"location": ""}}})
            _shut(rig)


def check_offline_and_out_of_sight(rig):
    """With no server what was kept is shown, and a line says so; the
    server back, the rest comes. A server that refuses is said to and left
    alone. Unseen or shut, nothing is asked for."""
    mark = rig.mark()
    _forget(rig)
    says = lambda: rig.probe("(t => t && t.visible ? root.find(t, 'objectName', 'mapsTroubleText').text : '')(%s)" % _named("mapsTrouble"))  # noqa: E731
    with _server(rig, cache="max-age=86400") as server:
        _open(rig)
        _show(rig, *VIENNA, 12)
        _all_here(rig, server)
        _shut(rig)
    try:
        _open(rig)
        rig.wait_probe(MAP + ".missing", 0, 10)
        _show(rig, 10, 20, 12)
        rig.wait_for(lambda: says().startswith("Offline"), 10, what="the line that says so")
        assert rig.probe(MAP + ".missing") > 0
        # (drawn from what there is: the kept ones again)
        _show(rig, *VIENNA, 12)
        rig.wait_probe(MAP + ".missing", 0, 10)
        _show(rig, 10, 20, 12)
        rig.shot("maps-offline")
        with _server(rig, cache="max-age=86400") as server:
            _all_here(rig, server, 40)
            assert says() == ""

            # unseen
            rig.probe("Idle.screensOff = true")
            try:
                rig.wait_probe(MAP + ".live", False)
                server.clear()
                _show(rig, -20, 30, 12)
                rig.settle(1.5)
                assert server.asked() == [], "asked with the screens off"
            finally:
                rig.probe("Idle.screensOff = false")
            _all_here(rig, server)
            assert server.tiles(), "nothing asked for once it was seen again"

            # refused: once or twice, not a tile at a time
            server.set(status=429)
            server.clear()
            _show(rig, 0, 60, 12)
            rig.wait_for(lambda: "429" in says(), 10, what="the refusal on show")
            rig.settle(1.5)
            assert len(server.asked()) <= 3, "%d requests to a server that refuses" % len(server.asked())

            _shut(rig)
            server.clear()
            rig.settle(1)
            assert server.asked() == [], "asked with the window shut"
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_in_the_schemes_colours_or_its_own(rig):
    """The tiles are dark, on the scheme's ground, and in their own colours
    with the key; the pick is kept."""
    with _server(rig, cache="max-age=86400") as server:
        try:
            _open(rig)
            _still_window(rig)
            _show(rig, *VIENNA, 12)
            _all_here(rig, server)
            box = (*_at(rig, 60, 60), 300, 200)
            bright = lambda: sum(rig.image(box).mean()) / 3  # noqa: E731
            rig.wait_for(lambda: bright() < 110, 5, what="a dark map (%s)" % bright())
            rig.probe("(%s.click(), 1)" % _named("mapsPlain"))
            rig.wait_for(lambda: bright() > 150, 5, what="the map's own colours (%s)" % bright())
            assert rig.read_state("maps.json")["plain"] is True
            rig.probe("(%s.click(), 1)" % _named("mapsPlain"))
            rig.wait_for(lambda: bright() < 110, 5, what="the scheme's colours again")
            # an address that is none is said to be
            rig.probe("(%s.source = 'http://127.0.0.1/tiles', 1)" % MAP)
            rig.wait_probe(MAP + ".trouble", "address")
        finally:
            _shut(rig)
