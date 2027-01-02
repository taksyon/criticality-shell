# tools/rig/fake_player.py
"""A stand-in media player (MPRIS) for the rig's session bus: a name under
org.mpris.MediaPlayer2, the root and Player interfaces' properties, a clock
that runs while it plays, and the transport calls. It speaks D-Bus itself,
over the bus's socket, since the rig's Python has no D-Bus module.

    fake_player.py NAME [IDENTITY]     (the bus from DBUS_SESSION_BUS_ADDRESS)

It is told what to be on its stdin, a JSON object a line, and answers each
with a line "ok" once the bus has been told:

    {"track": {"title": "T", "artist": "A", "album": "B", "length": 200,
               "url": "https://...", "text": "lyrics or LRC"}}
        another track, from its start (`url` and `text` may be left out:
        `text` is the metadata field xesam:asText)
    {"text": "lyrics"}     the same track's metadata again, now with them
                           (null takes them out)
    {"seek": 61.5}         the position, in seconds
    {"status": "Paused"}   or "Playing", "Stopped"
    {"rate": 2}
    {"playlists": ["Morning", "Night"]}
                           what org.mpris.MediaPlayer2.Playlists lists (one
                           played is a line "playlist <name>" in the file
                           $FAKE_PLAYER_LOG names)

A check starts it with the rig's environment (`Rig.env()`), and ends it by
closing its stdin."""

import json
import os
import socket
import struct
import sys
import threading
import time

ALIGN = {"y": 1, "b": 4, "n": 2, "q": 2, "i": 4, "u": 4, "x": 8, "t": 8, "d": 8, "s": 4, "o": 4, "g": 1, "a": 4, "(": 8, "{": 8, "v": 1}
FMT = {"y": "B", "b": "I", "n": "h", "q": "H", "i": "i", "u": "I", "x": "q", "t": "Q", "d": "d"}
ROOT = "org.mpris.MediaPlayer2"
PLAYER = "org.mpris.MediaPlayer2.Player"
LISTS = "org.mpris.MediaPlayer2.Playlists"
PROPS = "org.freedesktop.DBus.Properties"
PATH = "/org/mpris/MediaPlayer2"


def one(sig, i):
    """Where the single complete type that starts at sig[i] ends."""
    c = sig[i]
    if c == "a":
        return one(sig, i + 1)
    if c in "({":
        close = ")" if c == "(" else "}"
        i += 1
        while sig[i] != close:
            i = one(sig, i)
    return i + 1


def split(sig):
    out, i = [], 0
    while i < len(sig):
        j = one(sig, i)
        out.append(sig[i:j])
        i = j
    return out


def align(buf, n):
    buf.extend(b"\0" * (-len(buf) % n))


def put(buf, sig, v):
    """Marshal v as the single type sig. A variant is (signature, value)."""
    c = sig[0]
    if c in FMT:
        align(buf, ALIGN[c])
        buf.extend(struct.pack("<" + FMT[c], float(v) if c == "d" else int(v)))
    elif c in "so":
        b = v.encode()
        align(buf, 4)
        buf.extend(struct.pack("<I", len(b)) + b + b"\0")
    elif c == "g":
        b = v.encode()
        buf.extend(bytes([len(b)]) + b + b"\0")
    elif c == "v":
        put(buf, "g", v[0])
        put(buf, v[0], v[1])
    elif c == "a":
        el = sig[1:]
        align(buf, 4)
        at = len(buf)
        buf.extend(b"\0\0\0\0")
        align(buf, ALIGN[el[0]])
        start = len(buf)
        for item in (v.items() if el[0] == "{" else v):
            put(buf, el, item)
        struct.pack_into("<I", buf, at, len(buf) - start)
    else:
        align(buf, 8)
        for s, item in zip(split(sig[1:-1]), v):
            put(buf, s, item)


def get(data, pos, sig):
    """Unmarshal the single type sig at pos: (value, the position after)."""
    c = sig[0]
    if c in FMT:
        pos += -pos % ALIGN[c]
        v = struct.unpack_from("<" + FMT[c], data, pos)[0]
        return (bool(v) if c == "b" else v), pos + struct.calcsize(FMT[c])
    if c in "so":
        pos += -pos % 4
        n = struct.unpack_from("<I", data, pos)[0]
        return data[pos + 4:pos + 4 + n].decode(), pos + 4 + n + 1
    if c == "g":
        n = data[pos]
        return data[pos + 1:pos + 1 + n].decode(), pos + 1 + n + 1
    if c == "v":
        s, pos = get(data, pos, "g")
        v, pos = get(data, pos, s)
        return (s, v), pos
    if c == "a":
        el = sig[1:]
        pos += -pos % 4
        n = struct.unpack_from("<I", data, pos)[0]
        pos += 4
        pos += -pos % ALIGN[el[0]]
        end, out = pos + n, []
        while pos < end:
            v, pos = get(data, pos, el)
            out.append(v)
        return (dict(out) if el[0] == "{" else out), end
    pos += -pos % 8
    out = []
    for s in split(sig[1:-1]):
        v, pos = get(data, pos, s)
        out.append(v)
    return tuple(out), pos


class Bus:
    def __init__(self, address):
        where = dict(kv.split("=", 1) for kv in address.split(";")[0].split(":", 1)[1].split(","))
        self.s = socket.socket(socket.AF_UNIX)
        self.s.connect(where["path"])
        self.s.sendall(b"\0AUTH EXTERNAL " + str(os.getuid()).encode().hex().encode() + b"\r\n")
        line = b""
        while not line.endswith(b"\r\n"):
            line += self._exact(1)
        if not line.startswith(b"OK"):
            raise OSError("the bus refused: %r" % line)
        self.s.sendall(b"BEGIN\r\n")
        self.serial = 0
        self.lock = threading.Lock()

    def _exact(self, n):
        out = b""
        while len(out) < n:
            got = self.s.recv(n - len(out))
            if not got:
                raise EOFError("the bus went")
            out += got
        return out

    def send(self, kind, fields, sig="", args=()):
        """kind: 1 a call, 2 a reply, 3 an error, 4 a signal. fields: the
        header's, {code: (signature, value)}."""
        with self.lock:
            self.serial += 1
            body = bytearray()
            for s, v in zip(split(sig), args):
                put(body, s, v)
            fields = dict(fields)
            if sig:
                fields[8] = ("g", sig)
            head = bytearray(b"l" + bytes([kind, 0, 1]) + struct.pack("<II", len(body), self.serial))
            put(head, "a(yv)", list(fields.items()))
            align(head, 8)
            self.s.sendall(bytes(head) + bytes(body))
            return self.serial

    def read(self):
        """(kind, flags, serial, the header's fields by code, the arguments)"""
        head = self._exact(16)
        if head[:1] != b"l":
            raise OSError("a big-endian message: not read here")
        body_len, serial, fields_len = struct.unpack_from("<III", head, 4)
        start = 16 + fields_len + (-(16 + fields_len) % 8)
        data = head + self._exact(start - 16 + body_len)
        fields, _ = get(data, 12, "a(yv)")
        fields = {code: v[1] for code, v in fields}
        args, pos = [], start
        for s in split(fields.get(8, "")):
            v, pos = get(data, pos, s)
            args.append(v)
        return head[1], head[2], serial, fields, args

    def call(self, member, sig, *args):
        """A call to the bus itself, and its answer."""
        mine = self.send(1, {1: ("o", "/org/freedesktop/DBus"), 2: ("s", "org.freedesktop.DBus"), 3: ("s", member),
                             6: ("s", "org.freedesktop.DBus")}, sig, args)
        while True:
            kind, _, _, fields, got = self.read()
            if fields.get(5) == mine:
                if kind == 3:
                    raise OSError("%s: %s" % (member, fields.get(4)))
                return got


class Player:
    def __init__(self, bus, identity):
        self.bus = bus
        self.identity = identity
        self.status = "Stopped"
        self.rate = 1.0
        self.base = 0.0
        self.at = time.monotonic()
        self.meta = {}
        self.tracks = 0
        self.playlists = []
        self.state = threading.Lock()

    def position(self):
        return self.base + ((time.monotonic() - self.at) * self.rate if self.status == "Playing" else 0)

    def place(self, seconds):
        self.base = max(0.0, float(seconds))
        self.at = time.monotonic()

    def props(self, iface):
        if iface == ROOT:
            return {"Identity": ("s", self.identity), "DesktopEntry": ("s", self.identity.lower().replace(" ", "-")),
                    "CanQuit": ("b", False), "CanRaise": ("b", False), "HasTrackList": ("b", False),
                    "SupportedUriSchemes": ("as", []), "SupportedMimeTypes": ("as", [])}
        if iface == PLAYER:
            return {"PlaybackStatus": ("s", self.status), "Rate": ("d", self.rate), "Metadata": ("a{sv}", self.meta),
                    "Volume": ("d", 1.0), "Position": ("x", int(self.position() * 1e6)), "MinimumRate": ("d", 0.25),
                    "MaximumRate": ("d", 4.0), "CanGoNext": ("b", True), "CanGoPrevious": ("b", True),
                    "CanPlay": ("b", True), "CanPause": ("b", True), "CanSeek": ("b", True), "CanControl": ("b", True)}
        if iface == LISTS:
            return {"PlaylistCount": ("u", len(self.playlists)), "Orderings": ("as", ["Alphabetical"]),
                    "ActivePlaylist": ("(b(oss))", (False, ("/", "", "")))}
        return {}

    def changed(self, *names):
        all_ = self.props(PLAYER)
        self.bus.send(4, {1: ("o", PATH), 2: ("s", PROPS), 3: ("s", "PropertiesChanged")}, "sa{sv}as",
                      (PLAYER, {n: all_[n] for n in names}, []))

    def sought(self):
        self.bus.send(4, {1: ("o", PATH), 2: ("s", PLAYER), 3: ("s", "Seeked")}, "x", (int(self.position() * 1e6),))

    def set_status(self, status):
        self.place(self.position())
        self.status = status
        if status == "Stopped":
            self.place(0)
        self.changed("PlaybackStatus")

    # ---- what the check says ----------------------------------------------

    def told(self, order):
        with self.state:
            if "track" in order:
                t = order["track"]
                self.tracks += 1
                self.meta = {"mpris:trackid": ("o", "/rig/track/%d" % self.tracks),
                             "mpris:length": ("x", int(float(t.get("length", 200)) * 1e6)),
                             "xesam:title": ("s", t.get("title", "Rig track")),
                             "xesam:artist": ("as", [t.get("artist", "The Rig")]),
                             "xesam:album": ("s", t.get("album", "Checks"))}
                if t.get("url"):
                    self.meta["xesam:url"] = ("s", t["url"])
                if t.get("text") is not None:
                    self.meta["xesam:asText"] = ("s", t["text"])
                self.place(0)
                self.changed("Metadata")
                self.sought()
            if "text" in order:
                if order["text"] is None:
                    self.meta.pop("xesam:asText", None)
                else:
                    self.meta["xesam:asText"] = ("s", order["text"])
                self.changed("Metadata")
            if "playlists" in order:
                self.playlists = list(order["playlists"])
            if "status" in order:
                self.set_status(order["status"])
            if "rate" in order:
                self.place(self.position())
                self.rate = float(order["rate"])
                self.changed("Rate")
            if "seek" in order:
                self.place(order["seek"])
                self.sought()

    # ---- what the bus asks ------------------------------------------------

    def asked(self, fields, args):
        """The answer to a call: (signature, values), or the name of an error."""
        iface, member = fields.get(2, ""), fields.get(3, "")
        with self.state:
            if iface == PROPS and member == "GetAll":
                return "a{sv}", (self.props(args[0]),)
            if iface == PROPS and member == "Get":
                found = self.props(args[0]).get(args[1])
                return ("v", (found,)) if found else "org.freedesktop.DBus.Error.UnknownProperty"
            if iface == PROPS and member == "Set":
                if args[1] == "Rate":
                    self.place(self.position())
                    self.rate = float(args[2][1])
                    self.changed("Rate")
                return "", ()
            if iface == "org.freedesktop.DBus.Peer" and member == "Ping":
                return "", ()
            if iface == "org.freedesktop.DBus.Introspectable":
                return "s", ("<node><interface name=\"%s\"/><interface name=\"%s\"/></node>" % (ROOT, PLAYER),)
            if iface == LISTS and member == "GetPlaylists":
                return "a(oss)", ([("/rig/playlist/%d" % i, name, "") for i, name in enumerate(self.playlists)],)
            if iface == LISTS and member == "ActivatePlaylist":
                if os.environ.get("FAKE_PLAYER_LOG"):
                    with open(os.environ["FAKE_PLAYER_LOG"], "a") as f:
                        f.write("playlist %s\n" % self.playlists[int(args[0].rsplit("/", 1)[1])])
                return "", ()
            if iface == PLAYER or not iface:
                if member in ("Play", "Pause", "PlayPause", "Stop"):
                    self.set_status({"Play": "Playing", "Pause": "Paused", "Stop": "Stopped",
                                     "PlayPause": "Paused" if self.status == "Playing" else "Playing"}[member])
                    return "", ()
                if member in ("Seek", "SetPosition"):
                    self.place(self.position() + args[0] / 1e6 if member == "Seek" else args[1] / 1e6)
                    self.sought()
                    return "", ()
                if member in ("Next", "Previous"):
                    return "", ()
        return "org.freedesktop.DBus.Error.UnknownMethod"

    def serve(self):
        while True:
            kind, flags, serial, fields, args = self.bus.read()
            if kind != 1:
                continue
            answer = self.asked(fields, args)
            if flags & 1:
                continue
            back = {5: ("u", serial), 6: ("s", fields.get(7, ""))}
            if isinstance(answer, str):
                back[4] = ("s", answer)
                self.bus.send(3, back, "s", (fields.get(3, ""),))
            else:
                self.bus.send(2, back, answer[0], answer[1])


def main(argv):
    if len(argv) < 2:
        print(__doc__, file=sys.stderr)
        return 2
    bus = Bus(os.environ["DBUS_SESSION_BUS_ADDRESS"])
    bus.call("Hello", "")
    player = Player(bus, argv[2] if len(argv) > 2 else argv[1])
    # (4: not put in a queue behind another owner; 1: it is ours)
    if bus.call("RequestName", "su", ROOT + "." + argv[1], 4)[0] != 1:
        print("the name %s is taken" % argv[1], file=sys.stderr)
        return 1
    threading.Thread(target=player.serve, daemon=True).start()
    print("ok", flush=True)
    for line in sys.stdin:
        if line.strip():
            player.told(json.loads(line))
            print("ok", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
