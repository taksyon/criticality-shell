# tools/rig/checks/check_network.py
"""The network panel and Network settings on made-up networks: the key
field keeps its place, its text, its cursor and the keyboard through
rescans, and a saved network, in range or not, is found, changed and
forgotten, and a hidden one joined, the password never on a command line
nor in the file nmcli's profile editor remembers its lines in. The networks in range are
QML objects handed to the panel, as a rig has no NetworkManager; nmcli is a
stand-in with profiles of its own."""

import json
import os
import sys

RIG = {"group": "network", "size": (1800, 1125), "config": {"appearance": {"fontScale": 1.35}}}

HOME, CAFE, VPN = ("%d" % n * 8 + "-1111-4111-8111-111111111111" for n in (1, 2, 3))

# What the network window asks of nmcli, from a file of profiles. Every
# call's arguments go to nmcli.log; what comes in on stdin (the profile
# editor's lines) goes into the profile, and as with the real one into the
# editor's history in the cache directory.
NMCLI = r'''
import json, os, sys, time, uuid as ids
here = %r
args = sys.argv[1:]
with open(os.path.join(here, "nmcli.log"), "a") as f:
    f.write(json.dumps(args) + "\n")
store = os.path.join(here, "nmcli.json")
with open(store) as f:
    all = json.load(f)

def keep():
    with open(store + ".new", "w") as f:
        json.dump(all, f)
    os.replace(store + ".new", store)

def fits(key, value):
    return not key.endswith(".psk") or value == "" or 8 <= len(value) <= 63

if args == ["monitor"]:
    time.sleep(3600)
if "connection" not in args:
    if "general" in args:
        print("full:enabled")
    if "device" in args and "show" in args:
        print("GENERAL.DEVICE:wlan0\nGENERAL.TYPE:wifi\nGENERAL.HWADDR:02:00:00:00:00:01\nGENERAL.MTU:1500\nGENERAL.STATE:100 (connected)\nGENERAL.CONNECTION:Home\nIP4.ADDRESS[1]:192.168.1.20/24\nIP4.GATEWAY:192.168.1.1\nIP4.DNS[1]:192.168.1.1")
    sys.exit(0)
rest = args[args.index("connection") + 1:]
verb = rest[0]
if verb == "show" and "uuid" not in rest:
    fields = args[args.index("-f") + 1].split(",")
    of = {"NAME": "connection.id", "UUID": "connection.uuid", "TYPE": "connection.type", "AUTOCONNECT": "connection.autoconnect", "AUTOCONNECT-PRIORITY": "connection.autoconnect-priority", "TIMESTAMP": "connection.timestamp"}
    for p in all.values():
        up = p["connection.id"] == "Home"
        more = {"DEVICE": "wlan0" if up else "", "ACTIVE": "yes" if up else "no", "STATE": "activated" if up else ""}
        print(":".join((more[f] if f in more else p.get(of[f], "")).replace("\\", "\\\\").replace(":", "\\:") for f in fields))
    sys.exit(0)
if verb == "show" and rest.count("uuid") > 1:
    fields = args[args.index("-f") + 1].split(",")
    print("\n\n".join("\n".join(f + ":" + all[u][f] for f in fields if f in all[u]) for u in rest[2::2] if u in all))
    sys.exit(0)
fresh = verb == "edit" and rest[1:] == ["type", "wifi"]
uuid = str(ids.uuid4()) if fresh else rest[rest.index("uuid") + 1]
p = {"connection.uuid": uuid, "connection.type": "802-11-wireless", "connection.autoconnect": "yes"} if fresh else all.get(uuid)
if p is None:
    if "--complete-args" not in args:
        sys.stderr.write("Error: unknown connection '%%s'.\n" %% uuid)
    sys.exit(10)
if "--complete-args" in args:
    sys.exit(0)
if verb == "show":
    for k, v in p.items():
        print(k + ":" + ("<hidden>" if k.endswith(".psk") and v else v))
elif verb == "delete":
    del all[uuid]
    keep()
elif verb == "modify":
    pairs = rest[rest.index("uuid") + 2:]
    for k, v in zip(pairs[::2], pairs[1::2]):
        p[k] = v
    keep()
elif verb == "up":
    if "wrong" in p.get("802-11-wireless-security.psk", ""):
        sys.stderr.write("Error: Connection activation failed: Secrets were required, but not provided\nHint: use 'journalctl -xe' to get more details.\n")
        sys.exit(4)
elif verb == "edit":
    # as nmcli 1.58: `set KEY` asks for the value on the next line, an
    # empty one resets it, an error quotes the value it will not take,
    # `save` says how it went on stderr and the exit status is 0 whatever
    # happened. `save` asks about a new profile that connects by itself.
    lines = sys.stdin.read().split("\n")
    try:
        with open(os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"), "nmcli-history"), "a") as f:
            f.write("\n".join(lines))
    except OSError:
        sys.stderr.write("Warning: nmcli-history parse error: Not a directory\n")
    while lines:
        line = lines.pop(0).strip()
        if line.startswith("set "):
            key, value = line.split()[1], lines.pop(0)
            if fits(key, value) or p.get("802-11-wireless-security.key-mgmt") == "sae":
                p[key] = value
            else:
                sys.stderr.write("Error: failed to set '%%s' property: '%%s' is not valid\n" %% (key.split(".")[1], value))
        elif line == "save":
            if fresh and lines.pop(0) != "yes":
                continue
            all[uuid] = p
            keep()
            sys.stderr.write("Connection '%%s' (%%s) successfully %%s.\n" %% (p["connection.id"], uuid, "saved" if fresh else "updated"))
        elif line == "quit":
            break
'''


def _profile(uuid, name, kind, **more):
    p = {"connection.id": name, "connection.uuid": uuid, "connection.type": kind, "connection.autoconnect": "yes",
         "connection.autoconnect-priority": "0", "connection.metered": "unknown", "connection.timestamp": "1700000000"}
    if kind == "802-11-wireless":
        p.update({"802-11-wireless.ssid": name, "802-11-wireless.hidden": "no", "802-11-wireless.cloned-mac-address": "",
                  "802-11-wireless-security.key-mgmt": "wpa-psk", "802-11-wireless-security.psk": "the-old-one", "802-11-wireless-security.psk-flags": "0"})
    for v in ("ipv4", "ipv6"):
        p.update({v + ".method": "auto", v + ".dns": "", v + ".dns-search": "", v + ".addresses": "", v + ".gateway": "", v + ".ignore-auto-dns": "no"})
    p.update(more)
    return p


PANEL = "root.find(root.panel('popouts', ''), 'title', 'Network')"
FIELD = "root.find(%s, 'passwordCharacter', '•')" % PANEL


def _net(name, strength, security="Wpa2Psk", known=False):
    """A network as services/Network.qml has them, kept by its name."""
    return ("root.make(\"import QtQuick; import Quickshell.Networking; QtObject { property string name: '%s'; property real signalStrength: %s;"
            " property int security: WifiSecurityType.%s; property bool known: %s; property bool connected: false; property bool stateChanging: false;"
            " property var nmSettings: []; property string given: ''; property int forgets: 0; signal connectionFailed(int reason);"
            " function connect() {} function disconnect() {} function forget() { forgets++; known = false; }"
            " function connectWithPsk(psk) { given = psk; stateChanging = true; } }\")" % (name, strength, security, str(known).lower()))


def _scan(rig, *names):
    """What a scan leaves: a new list of these, in this order."""
    rig.probe("(() => { %s.nets = %s.map(n => root.made.slice().reverse().find(o => o.name === n)); return true; })()" % (PANEL, json.dumps(names)))


def _make(rig, name, strength, **more):
    rig.probe("(() => { %s; return true; })()" % _net(name, strength, **more))


def _set(rig, name, key, value):
    rig.probe("(() => { root.made.slice().reverse().find(o => o.name === '%s').%s = %s; return true; })()" % (name, key, json.dumps(value)))


def _names(rig):
    """The network rows, top to bottom."""
    return rig.probe("""(() => { const out = []; const walk = it => { if (!it || !it.visible) return;
        if (it.trailing !== undefined && it.detail !== undefined && /^(—|\\d+%%)$/.test(it.trailing)) out.push([it.mapToItem(null, 0, 0).y, it.text]);
        for (const c of it.children) walk(c); }; walk(%s); return out.sort((a, b) => a[0] - b[0]).map(r => r[1]); })()""" % PANEL)


def _field(rig):
    """What is typed, where the cursor is, whether it has the focus, and
    its place on the screen."""
    return rig.probe("(f => f ? [f.text, f.cursorPosition, f.focus, Math.round(f.mapToItem(null, 0, 0).x), Math.round(f.mapToItem(null, 0, 0).y)] : null)(%s)" % FIELD)


def _rested(rig, place):
    """The plate has stopped: place() is the same twice over (the picture
    itself never stands still, with the panel's scanning)."""
    last = [None]

    def ok():
        was, last[0] = last[0], place()
        rig.settle(0.15)
        return was is not None and was == last[0]
    rig.wait_for(ok, 8, what="the panel to rest")


def _panel(rig):
    """The panel out with four networks in range, and the key field open
    under the third."""
    rig.ipc("bar", "open", "network")
    rig.wait_for(lambda: rig.probe("%s !== null" % PANEL) is True, 10, what="the network panel")
    for name, strength in (("Alpha", 0.9), ("Bravo", 0.7), ("Cafe Reactor", 0.5), ("Delta", 0.3)):
        _make(rig, name, strength)
    _scan(rig, "Alpha", "Bravo", "Cafe Reactor", "Delta")
    rig.wait_for(lambda: _names(rig) == ["Alpha", "Bravo", "Cafe Reactor", "Delta"], 5, what="the networks listed")
    _rested(rig, lambda: rig.spot("text", "Cafe Reactor", top=PANEL))
    rig.click(*rig.spot("text", "Cafe Reactor", top=PANEL))
    rig.wait_for(lambda: _field(rig) is not None, 5, what="the key field")
    _rested(rig, lambda: _field(rig))


def _away(rig):
    rig.ipc("bar", "close")
    rig.wait_probe("root.plates('').current", "", 5)
    rig.probe("(() => { for (const o of root.made) o.destroy(); root.made = []; return true; })()")


def check_key_survives_a_rescan(rig):
    """While a network's key is typed, scans change the list under it (the
    same networks again, one more, one fewer, another order, the network
    itself gone and back): the field stays where it is with its text, its
    cursor and the keyboard. Once it shuts, the list is as the scan has it."""
    _panel(rig)
    try:
        rig.type("sesame")
        rig.wait_for(lambda: _field(rig)[0] == "sesame", 5, what="the key typed")
        rig.key("Left", "Left")
        rig.wait_for(lambda: _field(rig)[1] == 4, 5, what="the cursor two back")
        at = _field(rig)
        rows = _names(rig)

        def same(what):
            rig.settle(0.4)
            now = _field(rig)
            assert now == at, "%s: the field was %r, is %r" % (what, at, now)
            assert _names(rig) == rows, "%s: the rows moved: %r" % (what, _names(rig))

        _scan(rig, "Alpha", "Bravo", "Cafe Reactor", "Delta")
        same("the same networks scanned again")
        _make(rig, "Echo", 0.95)
        _scan(rig, "Echo", "Alpha", "Bravo", "Cafe Reactor", "Delta")
        same("a new network")
        _set(rig, "Cafe Reactor", "signalStrength", 0.1)
        _set(rig, "Delta", "signalStrength", 0.99)
        same("another order by signal")
        _scan(rig, "Echo", "Cafe Reactor", "Delta")
        same("the networks above it gone")
        _scan(rig, "Echo", "Delta")
        same("the network itself gone")
        assert rig.spot("detail", "OUT OF RANGE", top=PANEL) is not None, "a network out of range does not say so"
        # (back as another object, as Quickshell makes it)
        _make(rig, "Cafe Reactor", 0.6)
        _scan(rig, "Echo", "Delta", "Cafe Reactor")
        same("the network back")
        # the keyboard is still its own: what is typed lands at the cursor
        rig.type("XY")
        rig.wait_for(lambda: _field(rig)[:2] == ["sesaXYme", 6], 5, what="typing after the scans to reach the field")
        rig.key_until("Return", lambda: rig.probe("root.made.slice().reverse().find(o => o.name === 'Cafe Reactor').given") == "sesaXYme", what="the key handed to the network in range now")
        # connected: the field shuts, and the rows are as the last scan
        _set(rig, "Cafe Reactor", "connected", True)
        rig.wait_for(lambda: _field(rig) is None, 5, what="the field shut")
        rig.wait_for(lambda: _names(rig) == ["Cafe Reactor", "Delta", "Echo"], 5, what="the rows by signal again")
    finally:
        _away(rig)


def check_key_outlives_its_network(rig):
    """The network drops out for good while its key is tried: the field
    says so and can be typed in again (it stayed read only), and Enter
    with the network out of range keeps the key."""
    _panel(rig)
    try:
        rig.type("sesame-1", enter=True)
        rig.wait_for(lambda: rig.probe("%s.readOnly" % FIELD) is True, 5, what="the key being tried")
        rig.probe("(() => { const o = root.made.find(m => m.name === 'Cafe Reactor'); root.made = root.made.filter(m => m !== o); %s.nets = root.made.slice(); o.destroy(); return true; })()" % PANEL)
        rig.wait_for(lambda: rig.probe("%s.readOnly" % FIELD) is False, 5, what="the field free again")
        assert rig.spot("text", "SIGNAL LOST · TRY AGAIN", top=PANEL) is not None, "nothing says the signal was lost"
        rig.key_until("Return", lambda: rig.spot("text", "OUT OF RANGE · TRY AGAIN", top=PANEL) is not None, what="Enter out of range")
        assert _field(rig)[0] == "sesame-1", _field(rig)
        # a click on the row still shuts the field, and the row goes
        rig.click(*rig.spot("text", "Cafe Reactor", top=PANEL))
        rig.wait_for(lambda: _names(rig) == ["Alpha", "Bravo", "Delta"], 5, what="the row gone with the field")
    finally:
        _away(rig)


# ---- the saved networks ------------------------------------------------------

PANE = "Windows.keeper('network').window.shows"
PSK = "802-11-wireless-security.psk"


def _nmcli(rig, others=0):
    """The stand-in, with a network in use, one out of range whose password
    another program's agent kept, a VPN, and `others` more networks."""
    saved = {HOME: _profile(HOME, "Home", "802-11-wireless"),
             CAFE: _profile(CAFE, "Cafe Reactor", "802-11-wireless", **{PSK + "-flags": "1 (agent-owned)"}),
             VPN: _profile(VPN, "Office", "wireguard")}
    for n in range(others):
        uuid = "%08d-2222-4222-8222-222222222222" % n
        saved[uuid] = _profile(uuid, "Annex %02d" % n, "802-11-wireless")
    with open(os.path.join(rig.dir, "nmcli.json"), "w") as f:
        json.dump(saved, f)
    with open(os.path.join(rig.dir, "nmcli.log"), "w"):
        pass
    rig._script(os.path.join(rig.bin_dir, "nmcli"), "#!%s -I\n" % sys.executable + NMCLI % rig.dir)


def _saved(rig):
    with open(os.path.join(rig.dir, "nmcli.json")) as f:
        return json.load(f)


def _calls(rig):
    with open(os.path.join(rig.dir, "nmcli.log")) as f:
        return [json.loads(line) for line in f]


def _at(rig, key, value):
    """The middle of an item of the network window, on the screen."""
    at = rig.spot(key, value, top=PANE)
    win = next((w for w in rig.windows() if w["title"] == "Network settings"), None)
    return (at[0] + win["rect"][0], at[1] + win["rect"][1]) if at and win else None


def _press(rig, key, value):
    _rested(rig, lambda: _at(rig, key, value))
    rig.click(*_at(rig, key, value))


def _window(rig, pick=None):
    rig.ipc("network-window", "open")
    rig.wait_for(lambda: _at(rig, "text", "Cafe Reactor") is not None, 15, what="the saved networks listed")
    if pick:
        _press(rig, "text", pick)
        rig.wait_for(lambda: _at(rig, "objectName", "networkPassword") is not None, 5, what="the password's field")


def _shut(rig):
    rig.ipc("network-window", "close")
    rig.wait_probe("ShellState.networkWindowOpen", False, 5)
    os.remove(os.path.join(rig.bin_dir, "nmcli"))


def _nowhere(rig, word):
    """No call to nmcli had the word on its command line, its editor kept
    it in no history, and neither the shell's output nor its log has it."""
    assert not [c for c in _calls(rig) if any(word in a for a in c)], "the password is on a command line"
    for d in (os.path.join(rig.dir, "cache"), os.path.join(rig.home, ".cache")):
        kept = os.path.join(d, "nmcli-history")
        if os.path.exists(kept):
            with open(kept) as f:
                assert word not in f.read(), "the password is in nmcli's history"
    assert word not in rig.log() and word not in rig.log_file(), "the password is in a log"


def check_saved_network_takes_a_password(rig):
    """A saved network out of range is picked from the list and given a new
    password and no connecting by itself: both are in its profile after
    APPLY, the password on no command line and in no log. One NetworkManager
    refuses is reported without being shown, and changes nothing."""
    _nmcli(rig)
    try:
        _window(rig, pick="Cafe Reactor")
        _press(rig, "objectName", "networkPassword")
        rig.type(" new key 4471")
        rig.wait_probe("%s.edits['%s']" % (PANE, PSK), " new key 4471", 5)
        assert rig.probe("root.find(%s, 'objectName', 'networkPassword').displayText" % PANE) != " new key 4471", "the password is shown"
        rig.probe("(%s.edit('connection.autoconnect', 'no'), 1)" % PANE)
        _press(rig, "text", "APPLY")
        rig.wait_for(lambda: _saved(rig)[CAFE][PSK] == " new key 4471", 8, what="the password in the profile")
        now = _saved(rig)[CAFE]
        assert now["connection.autoconnect"] == "no", now
        assert now[PSK + "-flags"] == "0", "left to an agent the shell has not: %r" % now[PSK + "-flags"]
        assert rig.probe("root.find(%s, 'objectName', 'networkPassword').text" % PANE) == "", "the field still holds the password"
        _nowhere(rig, "4471")
        # (seven letters: too short for WPA)
        _press(rig, "objectName", "networkPassword")
        rig.type("tiny-47")
        rig.wait_probe("%s.edits['%s']" % (PANE, PSK), "tiny-47", 5)
        _press(rig, "text", "APPLY")
        rig.wait_for(lambda: any("Cafe Reactor" in t for t in rig.probe("Toasts.toasts.map(t => t.title)")), 8, what="the refusal told")
        told = rig.probe("Toasts.toasts.map(t => t.message)")
        assert told == ["failed to set 'psk' property: '•••' is not valid"], told
        assert _saved(rig)[CAFE][PSK] == " new key 4471"
        _nowhere(rig, "tiny-47")
    finally:
        rig.probe("(Toasts.toasts = [], 1)")
        _shut(rig)


def _join(rig, ssid, key=""):
    """HIDDEN NETWORK, a name, a key, JOIN: the calls to nmcli that change
    something, once the last of them has come."""
    before = len(_calls(rig))
    _press(rig, "text", "HIDDEN NETWORK")
    for hint, text in (("Network name (SSID)", ssid), ("Key (blank if open)", key)):
        _press(rig, "hint", hint)
        if text:
            rig.type(text)
        rig.wait_probe("root.find(%s, 'hint', '%s').text" % (PANE, hint), text, 5)
    _press(rig, "text", "JOIN")

    def made():
        return [c for c in _calls(rig)[before:] if any(v in c for v in ("edit", "modify", "up", "delete", "connect"))]

    rig.wait_for(lambda: made() and made()[-1][1] in ("up", "delete", "wifi"), 8, what="the joining")
    rig.settle(0.5)
    return made()


def check_hidden_network_password_is_out_of_sight(rig):
    """HIDDEN NETWORK's key is on no command line, in no history and in no
    log. A new network gets a profile, which goes again if it will not come
    up; one saved before keeps its own, with the new key; an open one is
    nmcli's to join; a key only WPA3 takes makes a WPA3 profile."""
    _nmcli(rig)

    def named(ssid):
        return [p for p in _saved(rig).values() if p.get("802-11-wireless.ssid") == ssid]

    try:
        _window(rig)
        odd = "-the \"back\" room's"
        calls = _join(rig, odd, " good key 4471")
        _nowhere(rig, "4471")
        assert len(named(odd)) == 1, _saved(rig)
        p = named(odd)[0]
        assert (p["connection.id"], p["802-11-wireless.hidden"], p["802-11-wireless-security.key-mgmt"], p[PSK]) == (odd, "yes", "wpa-psk", " good key 4471"), p
        assert calls[-1] == ["connection", "up", "uuid", p["connection.uuid"]], calls
        assert rig.probe("Toasts.toasts.length") == 0

        calls = _join(rig, "Attic", "wrong key 58")
        assert calls[-1][1] == "delete" and not named("Attic"), calls
        told = rig.probe("Toasts.toasts.map(t => [t.title, t.message])")
        assert told == [["Couldn't join Attic", "Connection activation failed: Secrets were required, but not provided"]], told
        _nowhere(rig, "wrong key 58")

        calls = _join(rig, "Cafe Reactor", "a new key 62")
        assert len(named("Cafe Reactor")) == 1, "a second profile for a network saved before"
        assert _saved(rig)[CAFE][PSK] == "a new key 62" and _saved(rig)[CAFE][PSK + "-flags"] == "0", _saved(rig)[CAFE]
        assert calls[-1] == ["connection", "up", "uuid", CAFE], calls
        calls = _join(rig, "Cafe Reactor", "wrong key 63")
        assert calls[-1][1] == "up" and CAFE in _saved(rig), "a network saved before is gone with a mistyped key"
        _nowhere(rig, "key 6")

        _join(rig, "Bunker", "tiny-47")
        assert named("Bunker")[0]["802-11-wireless-security.key-mgmt"] == "sae", named("Bunker")
        _nowhere(rig, "tiny-47")

        assert _join(rig, odd) == [["device", "wifi", "connect", odd, "hidden", "yes"]]
    finally:
        rig.probe("(Toasts.toasts = [], 1)")
        _shut(rig)


def check_saved_network_is_forgotten(rig):
    """FORGET asks once more before a saved network goes."""
    _nmcli(rig)
    try:
        _window(rig, pick="Cafe Reactor")
        _press(rig, "text", "FORGET")
        rig.wait_for(lambda: _at(rig, "text", "AGAIN TO FORGET") is not None, 3, what="the question")
        rig.settle(0.5)
        assert CAFE in _saved(rig), "gone at the first press"
        rig.click(*_at(rig, "text", "AGAIN TO FORGET"))
        rig.wait_for(lambda: CAFE not in _saved(rig), 5, what="the profile gone")
        rig.wait_for(lambda: _at(rig, "text", "Cafe Reactor") is None, 8, what="its line gone")
        assert _at(rig, "text", "Home") is not None
    finally:
        _shut(rig)


def check_panel_leads_to_the_saved_network(rig):
    """In the panel a saved network has a key at its end, one never joined
    has none; it opens the window on that network's profile, its line in
    view in a list longer than its room."""
    _nmcli(rig, others=14)
    # (after the Annexes by name, so that it is past the fold)
    saved = _saved(rig)
    saved[CAFE]["connection.id"] = "Zirconium"
    with open(os.path.join(rig.dir, "nmcli.json"), "w") as f:
        json.dump(saved, f)
    rig.ipc("bar", "open", "network")
    rig.wait_for(lambda: rig.probe("%s !== null" % PANEL) is True, 10, what="the network panel")
    try:
        _make(rig, "Strange", 0.9)
        _scan(rig, "Strange")
        rig.wait_for(lambda: _names(rig) == ["Strange"], 5, what="the network listed")
        assert rig.spot("objectName", "networkEdit", top=PANEL) is None, "a network never joined has a key to its settings"
        _make(rig, "Zirconium", 0.5, known=True)
        _set(rig, "Zirconium", "nmSettings", [{"uuid": CAFE}])
        _scan(rig, "Strange", "Zirconium")
        _rested(rig, lambda: rig.spot("objectName", "networkEdit", top=PANEL))
        rig.click(*rig.spot("objectName", "networkEdit", top=PANEL))
        rig.wait_probe("root.plates('').current", "", 5)
        rig.wait_probe("%s.picked" % PANE, CAFE, 10)
        rig.wait_for(lambda: _at(rig, "objectName", "networkPassword") is not None, 10, what="the profile's settings")
        line = ("(l => { let f = l; while (f && f.contentY === undefined) f = f.parent; const y = l.mapToItem(f, 0, 0).y;"
                " return f.contentHeight > f.height && y >= 0 && y + l.height <= f.height; })(root.find(%s, 'text', 'Zirconium'))" % PANE)
        rig.wait_for(lambda: rig.probe(line) is True, 5, what="its line in view")
    finally:
        _away(rig)
        _shut(rig)
