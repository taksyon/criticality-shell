# tools/rig/checks/check_network.py
"""The network panel on made-up networks: the key field keeps its place,
its text, its cursor and the keyboard through rescans. The networks in
range are QML objects handed to the panel, as a rig has no NetworkManager."""

import json

RIG = {"group": "network", "size": (1800, 1125), "config": {"appearance": {"fontScale": 1.35}}}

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
