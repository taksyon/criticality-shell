#!/usr/bin/env python3
# services/playlists.py
"""The tape deck's playlists: what a music player offers, and playing one.
And, for Cider and applesauce, what MPRIS has no word for: the track's
place in your favourites and library, and autoplay.

    playlists.py list <bus name>        one JSON object on stdout
    playlists.py play <bus name> <id>
    playlists.py state <bus name>       {"ok", "favorite", "library", "autoplay"}
    playlists.py do <bus name> favorite|unfavorite|library|autoplay
                                        then the state again

Three ways in, tried in this order for the player named:

  cider   Cider's own local API (127.0.0.1:10767), for a player whose bus
          name says Cider. It wants an app token (Cider: Settings >
          Connectivity > Manage External Application Access), read from
          the file $CRITICALITY_CIDER_TOKEN names, else from Cider's own
          settings file, where it keeps the tokens made in it.
  broker  the cider-library-api broker (127.0.0.1:10800), where that is
          set up: it holds the token itself.
  mpris   org.mpris.MediaPlayer2.Playlists, the standard interface, for
          any player that has it (Strawberry, Rhythmbox, applesauce, ...),
          by busctl.

`state` and `do` go to the local API Cider has and applesauce has too, in
Cider's shapes (`speaks`): Cider's with the app token, applesauce's
(127.0.0.1, the port $CRITICALITY_APPLESAUCE_PORT names, 10767 without)
with none, since it asks for none. applesauce's playlists come the
standard way, which wants nothing set up.

`list` prints {"ok": true, "via": ..., "playlists": [{"id", "name"}]} or
{"ok": false, "reason": "UPPER CASE, FOR THE DECK"}. An id carries its way
in ("mpris:/org/...", "cider:p.abc"), and `play` takes it back.
"""
import json
import os
import subprocess
import sys
import urllib.error
import urllib.request

CIDER = "http://127.0.0.1:10767/api/v1"
BROKER = "http://127.0.0.1:10800"
PATH = "/org/mpris/MediaPlayer2"
IFACE = "org.mpris.MediaPlayer2.Playlists"


class Refused(Exception):
    pass


def speaks(bus):
    """Which player's local API (Cider's, in Cider's shapes) is behind this
    bus name: "cider", "applesauce", or "" for a player with none."""
    name = bus.lower()
    return "cider" if "cider" in name else "applesauce" if "applesauce" in name else ""


def api(who):
    """Where that player's API is, and the headers it wants: (base, headers)."""
    if who == "applesauce":
        port = os.environ.get("CRITICALITY_APPLESAUCE_PORT", "")
        return "http://127.0.0.1:%s/api/v1" % (port if port.isdigit() else "10767"), {}
    return CIDER, {"apptoken": token()}


def post(url, body, headers=None, timeout=6):
    req = urllib.request.Request(url, data=json.dumps(body).encode(), method="POST",
                                 headers={"Content-Type": "application/json", **(headers or {})})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            text = r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        raise Refused("HTTP %d %s" % (e.code, e.read().decode("utf-8", "replace")[:120]))
    except OSError as e:
        raise Refused("unreachable: %s" % e)
    try:
        return json.loads(text) if text.strip() else {}
    except ValueError:
        return {}


def token():
    """The app token: the file named, else the first one Cider itself holds
    (its own settings file lists the tokens made in it), so a token made in
    Cider is enough on its own. "" where there is none, which is also right
    for a Cider set not to ask for tokens."""
    path = os.path.expanduser(os.environ.get("CRITICALITY_CIDER_TOKEN", ""))
    try:
        with open(path) as f:
            tok = f.read().strip()
            if tok:
                return tok
    except OSError:
        pass
    base = os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config")
    try:
        with open(os.path.join(base, "sh.cider.genten", "spa-config.yml")) as f:
            listed = False
            for line in f:
                text = line.strip()
                if text.startswith("apiTokens:"):
                    listed = True
                elif listed and text.startswith("token:"):
                    return text.split(":", 1)[1].strip().strip("'\"")
                elif listed and line[:1] not in (" ", "\t", "-") and text:
                    break
    except OSError:
        pass
    return ""


def get(url, headers=None, timeout=4):
    req = urllib.request.Request(url, headers=headers or {})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return json.loads(r.read().decode("utf-8", "replace") or "{}")
    except urllib.error.HTTPError as e:
        raise Refused("HTTP %d" % e.code)
    except (OSError, ValueError) as e:
        raise Refused("unreachable: %s" % e)


def api_state(bus):
    who = speaks(bus)
    if not who:
        return {"ok": False}
    base, head = api(who)
    try:
        info = get(base + "/playback/now-playing", head).get("info") or {}
        auto = get(base + "/playback/autoplay", head).get("value")
    except Refused:
        return {"ok": False}
    return {"ok": True, "favorite": bool(info.get("inFavorites")), "library": bool(info.get("inLibrary")), "autoplay": bool(auto)}


def api_do(bus, what):
    who = speaks(bus)
    if not who:
        return {"ok": False}
    base, head = api(who)
    path, body = {
        "favorite": ("/playback/set-rating", {"rating": 1}),
        "unfavorite": ("/playback/set-rating", {"rating": 0}),
        "library": ("/playback/add-to-library", {}),
        "autoplay": ("/playback/toggle-autoplay", {}),
    }[what]
    try:
        post(base + path, body, head)
    except Refused:
        return {"ok": False}
    # the player's own record of the track takes a moment to follow
    import time
    time.sleep(0.8)
    return api_state(bus)


def cider_list(tok):
    out, path = [], "/v1/me/library/playlists?limit=100"
    for _ in range(20):
        got = post(CIDER + "/amapi/run-v3", {"path": path}, {"apptoken": tok})
        # Cider wraps Apple's answer in "data"; Apple's own list is "data" too
        body = got.get("data", got) if isinstance(got.get("data"), dict) else got
        for p in body.get("data") or []:
            name = (p.get("attributes") or {}).get("name")
            if p.get("id") and name:
                out.append({"id": "cider:" + p["id"], "name": name})
        path = body.get("next")
        if not path:
            break
    return out


def broker_list():
    got = post(BROKER + "/rpc", {"op": "playlist.list", "args": {"all": True}}, timeout=20)
    if not got.get("ok"):
        raise Refused(str((got.get("error") or {}).get("code") or (got.get("error") or {}).get("message") or "refused"))
    return [{"id": "broker:" + p["id"], "name": p["name"]} for p in got["result"].get("playlists", []) if p.get("id") and p.get("name")]


def busctl(*args):
    r = subprocess.run(["busctl", "--user", "--json=short", *args], capture_output=True, text=True, timeout=8)
    if r.returncode != 0:
        raise Refused(r.stderr.strip()[:160] or "busctl failed")
    return json.loads(r.stdout) if r.stdout.strip() else {}


def mpris_list(bus):
    count = busctl("get-property", bus, PATH, IFACE, "PlaylistCount").get("data", 0)
    got = busctl("call", bus, PATH, IFACE, "GetPlaylists", "uusb", "0", str(max(1, min(500, int(count) or 500))), "Alphabetical", "false")
    rows = (got.get("data") or [[]])[0]
    return [{"id": "mpris:" + r[0], "name": r[1]} for r in rows if r and r[1]]


def listing(bus):
    reason = ""
    # (applesauce's come the standard way below: nothing to set up)
    if speaks(bus) == "cider":
        tok = token()
        try:
            return {"ok": True, "via": "cider", "playlists": cider_list(tok)}
        except Refused as e:
            refused = "403" in str(e) or "401" in str(e)
            reason = ("CIDER REFUSED THE TOKEN" if tok else "CIDER WANTS AN APP TOKEN") if refused else "CIDER'S API: " + str(e).upper()[:60]
        try:
            return {"ok": True, "via": "broker", "playlists": broker_list()}
        except Refused:
            pass
    try:
        return {"ok": True, "via": "mpris", "playlists": mpris_list(bus)}
    except (Refused, ValueError, subprocess.TimeoutExpired):
        return {"ok": False, "reason": reason or "THIS SOURCE LISTS NO PLAYLISTS"}


def play(bus, ident):
    via, _, key = ident.partition(":")
    if via == "mpris":
        busctl("call", bus, PATH, IFACE, "ActivatePlaylist", "o", key)
        return
    base, headers = (CIDER, {"apptoken": token()}) if via == "cider" else (BROKER + "/cider/v1", {})
    last = None
    # a library playlist by its address first; then by type, as the docs
    # play a song
    for path, body in (("/playback/play-item-href", {"href": "/v1/me/library/playlists/" + key}),
                       ("/playback/play-item", {"type": "library-playlists", "id": key}),
                       ("/playback/play-item", {"type": "playlists", "id": key})):
        try:
            post(base + path, body, headers)
            return
        except Refused as e:
            last = e
    raise last


def main(argv):
    if len(argv) >= 3 and argv[1] == "list":
        print(json.dumps(listing(argv[2])))
        return 0
    if len(argv) >= 4 and argv[1] == "play":
        try:
            play(argv[2], argv[3])
        except (Refused, ValueError, subprocess.TimeoutExpired) as e:
            print(json.dumps({"ok": False, "reason": str(e)[:160]}))
            return 1
        print(json.dumps({"ok": True}))
        return 0
    if len(argv) >= 3 and argv[1] == "state":
        print(json.dumps(api_state(argv[2])))
        return 0
    if len(argv) >= 4 and argv[1] == "do" and argv[3] in ("favorite", "unfavorite", "library", "autoplay"):
        print(json.dumps(api_do(argv[2], argv[3])))
        return 0
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
