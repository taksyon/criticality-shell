# tools/rig/checks/check_netmon.py
"""Effluent, the network monitor: a picked socket that closes stays on
show as it last was, marked CLOSED, and can still be trusted."""

import json

RIG = {"group": "netmon", "timeout": 120}

TITLE = "Effluent monitor"
PANE = "NetMon.pane"
# a socket no reading will find: documentation addresses at both ends
FAKE = "tcp|192.0.2.1:40000|203.0.113.7:443"
HOST = "r:203.0.113.7"


def check_a_closed_connection_stays_on_show(rig):
    """A socket picked in the window that is gone at the next reading is
    not let go of: its details stay as they last were, under CLOSED, and
    TRUST HOST still takes. Picking nothing else, it stays; picked away
    from, it goes."""
    mark = rig.mark()
    rig.ipc("netmon", "open")
    rig.wait_probe("NetMon.windowOpen", True)
    rig.wait_probe(PANE + " !== null", True)
    rig.wait_probe("NetMon.readAt > 0", True, 20)
    shows = "[%s.picked ? %s.picked.id : null, %s.pickedGone, root.find(%s, 'objectName', 'pickedGone') !== null, (root.find(%s, 'objectName', 'pickedName') || {}).text]" % ((PANE,) * 5)
    try:
        assert rig.probe(shows) == [None, False, False, "NOTHING PICKED"], rig.probe(shows)
        # one of the rig's own, in the list until the next reading: picked,
        # it is a live one like any other
        live = rig.probe("""(function() {
            const c = {id: %s, proto: "tcp", state: "ESTAB", lip: "192.0.2.1", lport: 40000, rip: "203.0.113.7", rport: 443,
                       scope: "net", name: "rigprog", pid: 0, rate: 0, marks: []};
            NetMon.conns = NetMon.conns.concat([c]);
            NetMon.picked = c.id;
            return %s;
        })()""" % (json.dumps(FAKE), shows))
        assert live == [FAKE, False, False, "rigprog"], live
        # the next reading has no such socket: kept, and said to be closed
        rig.wait_probe("NetMon.conns.some(c => c.id === %s)" % json.dumps(FAKE), False, 20)
        rig.wait_probe(shows, [FAKE, True, True, "rigprog"])
        # and through the reading after that
        read = rig.probe("NetMon.readAt")
        rig.wait_for(lambda: rig.probe("NetMon.readAt") > read, 20, what="another reading")
        assert rig.probe(shows) == [FAKE, True, True, "rigprog"], rig.probe(shows)
        # its keys still work: the host is trusted from the plate
        win = [w for w in rig.windows() if w["title"] == TITLE]
        assert len(win) == 1, win
        key = rig.spot("text", "TRUST HOST", top=PANE)
        assert key, "no TRUST HOST key for a closed socket"
        assert rig.probe("!!NetMon.known[%s]" % json.dumps(HOST)) is False
        rig.click(round(win[0]["rect"][0] + key[0]), round(win[0]["rect"][1] + key[1]))
        rig.wait_probe("!!NetMon.known[%s]" % json.dumps(HOST), True)
        # picked away from, it is let go
        rig.probe("NetMon.picked = ''")
        assert rig.probe(shows) == [None, False, False, "NOTHING PICKED"], rig.probe(shows)
    finally:
        rig.probe("(NetMon.picked = '', NetMon.untrust(%s), true)" % json.dumps(HOST))
        rig.ipc("netmon", "close")
        rig.move(900, 500)
    rig.wait_probe("NetMon.windowOpen", False)
    rig.wait_probe(PANE, None)
    errors = rig.log_errors(since=mark)
    assert not errors, "\n".join(errors[:12])
