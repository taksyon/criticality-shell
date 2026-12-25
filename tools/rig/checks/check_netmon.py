# tools/rig/checks/check_netmon.py
"""Effluent, the network monitor: the C++ reader (NetSockets) sees the
sockets a helper opens in the shell's network namespace, with their owner
and growing byte counts, and /proc/net/dev; a picked socket that closes
stays on show as it last was, marked CLOSED, and can still be trusted."""

import json
import os
import subprocess
import sys

RIG = {"group": "netmon", "timeout": 120}

TITLE = "Effluent monitor"
PANE = "NetMon.pane"
# a socket no reading will find: documentation addresses at both ends
FAKE = "tcp|192.0.2.1:40000|203.0.113.7:443"
HOST = "r:203.0.113.7"

# The helper that owns the sockets. The shell runs in a network namespace of
# its own (rig.py's sandbox), which sees no socket of this process's: the
# helper joins the shell's user and network namespaces first (setns, which a
# process with one thread may do, and the namespaces' owner has the right
# to), brings the loopback up there if it is down, and opens a TCP listener
# with one connection to it, a UDP socket, and a TCP listener on ::1 where
# IPv6 is on. It prints what it opened as JSON, then sends as many bytes as
# each line on its stdin says over the connection, and answers "ok" once the
# far end has read them all, and goes on EOF. (The loopback stays up: the
# helper gave up the right to take it down again before the shell could see
# its sockets, and a loopback alone reaches nothing outside.)
HELPER = r"""
import ctypes, fcntl, json, os, socket, struct, sys

libc = ctypes.CDLL(None, use_errno=True)
for ns, flag in (("user", 0x10000000), ("net", 0x40000000)):
    fd = os.open("/proc/%s/ns/%s" % (sys.argv[1], ns), os.O_RDONLY)
    if libc.setns(fd, flag) != 0:
        raise OSError(ctypes.get_errno(), "setns " + ns)
    os.close(fd)

SIOCGIFFLAGS, SIOCSIFFLAGS, IFF_UP = 0x8913, 0x8914, 1
ctl = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
flags = struct.unpack("16sH", fcntl.ioctl(ctl, SIOCGIFFLAGS, struct.pack("16sH", b"lo", 0)))[1]
if not flags & IFF_UP:
    fcntl.ioctl(ctl, SIOCSIFFLAGS, struct.pack("16sH", b"lo", flags | IFF_UP))

# Joining gave this process every capability in the shell's namespace: a
# process holding more than the shell does is closed to it (its fds are
# not ours to read, as with a setuid program), so they all go, and the
# process is made dumpable again (taking them had made it not)
class CapHeader(ctypes.Structure):
    _fields_ = [("version", ctypes.c_uint32), ("pid", ctypes.c_int)]
class CapData(ctypes.Structure):
    _fields_ = [("effective", ctypes.c_uint32), ("permitted", ctypes.c_uint32), ("inheritable", ctypes.c_uint32)]
if libc.capset(ctypes.byref(CapHeader(0x20080522, 0)), (CapData * 2)()) != 0:
    raise OSError(ctypes.get_errno(), "capset")
PR_SET_DUMPABLE = 4
libc.prctl(PR_SET_DUMPABLE, 1, 0, 0, 0)

srv = socket.socket()
srv.bind(("127.0.0.1", 0))
srv.listen()
port = srv.getsockname()[1]
cli = socket.create_connection(("127.0.0.1", port))
conn, _ = srv.accept()
udp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
udp.bind(("127.0.0.1", 0))
six = 0
try:
    s6 = socket.socket(socket.AF_INET6)
    s6.bind(("::1", 0))
    s6.listen()
    six = s6.getsockname()[1]
except OSError:
    pass
print(json.dumps({"pid": os.getpid(), "port": port, "cport": cli.getsockname()[1], "udp": udp.getsockname()[1], "six": six}), flush=True)
for line in sys.stdin:
    n = int(line)
    cli.sendall(b"x" * n)
    got = 0
    while got < n:
        got += len(conn.recv(1 << 16))
    print("ok", flush=True)
"""


def _helper(shell_pid):
    p = subprocess.Popen([sys.executable, "-I", "-c", HELPER, str(shell_pid)], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
    line = p.stdout.readline()
    if not line:
        p.wait(10)
        raise AssertionError("the socket helper did not start (exit status %s)" % p.returncode)
    return p, json.loads(line)


def _send(helper, n):
    helper.stdin.write("%d\n" % n)
    helper.stdin.flush()
    assert helper.stdout.readline().strip() == "ok"


def _read(rig):
    """One read of the reader itself, waited for: its result. (With the
    window shut no other read is going, so this one is the one waited for.)"""
    assert rig.probe("NetMon.live") is False
    rig.probe("(NetMon.reader.read(), true)")
    rig.wait_probe("NetMon.reader.busy", False)
    return rig.probe("NetMon.reader.result")


def check_the_reader_sees_its_own_sockets(rig):
    """The reader, called straight with the window shut, finds the
    helper's TCP listener, both ends of its connection (owned by the
    helper, named as the kernel names it), its UDP socket and its IPv6
    listener, with the connection's byte counts growing once data is sent,
    the loopback's counters in /proc/net/dev, and the shell's own pid. Then
    the window open: the same sockets in its connections and ports, the
    connection with a rate, the shell's pid kept from signals."""
    mark = rig.mark()
    rig.wait_probe("NetMon.reader !== undefined && NetMon.reader !== null", True)
    first = _read(rig)
    shell = first["shellPid"]
    assert shell == rig.shell_pid(), (shell, rig.shell_pid())
    assert first["error"] == "", first["error"]
    helper, h = _helper(shell)
    try:
        with open("/proc/%d/comm" % h["pid"]) as f:
            comm = f.read().strip()

        def socks():
            r = _read(rig)
            assert r["error"] == "", r["error"]
            mine = [s for s in r["socks"] if s["pid"] == h["pid"]]
            return r, mine

        def all_four():
            r, mine = socks()
            assert len(mine) >= 4, [s for s in r["socks"] if h["port"] in (s["lport"], s["rport"]) or s["lport"] == h["udp"]]
            return r, mine

        def find(mine, **want):
            got = [s for s in mine if all(s[k] == v for k, v in want.items())]
            assert len(got) == 1, (want, mine)
            return got[0]

        r, mine = rig.wait_for(all_four, 10, what="the helper's sockets")
        lst = find(mine, proto="tcp", state="LISTEN", lip="127.0.0.1", lport=h["port"])
        out = find(mine, proto="tcp", state="ESTAB", lip="127.0.0.1", lport=h["cport"], rip="127.0.0.1", rport=h["port"])
        inn = find(mine, proto="tcp", state="ESTAB", lport=h["port"], rport=h["cport"])
        udp = find(mine, proto="udp", state="UNCONN", lip="127.0.0.1", lport=h["udp"])
        assert udp["bytes"] == -1 and udp["rport"] == 0, udp
        if h["six"]:
            find(mine, proto="tcp", state="LISTEN", lip="::1", lport=h["six"])
        for s in (lst, out, inn, udp):
            assert s["name"] == comm and s["inode"] > 0, (s, comm)
        assert out["bytes"] >= 0 and inn["bytes"] >= 0, (out, inn)
        lo = [d for d in r["dev"] if d["name"] == "lo"]
        assert len(lo) == 1, r["dev"]
        with open("/proc/%d/net/dev" % shell) as f:
            names = sorted(l.split(":")[0].strip() for l in f.read().splitlines()[2:] if ":" in l)
        assert sorted(d["name"] for d in r["dev"]) == names, (r["dev"], names)

        # 100 KB one way: the sender's bytes_acked and the receiver's
        # bytes_received both grow by it, and so does the loopback. The far
        # end has read it all once _send returns, but the last ACK may be
        # delayed, so the sender's count is waited for
        _send(helper, 100000)

        def grown():
            r2, mine2 = socks()
            out2 = find(mine2, proto="tcp", state="ESTAB", lport=h["cport"])
            inn2 = find(mine2, proto="tcp", state="ESTAB", lport=h["port"], rport=h["cport"])
            assert out2["bytes"] >= out["bytes"] + 100000, (out, out2)
            assert inn2["bytes"] >= inn["bytes"] + 100000, (inn, inn2)
            lo2 = [d for d in r2["dev"] if d["name"] == "lo"][0]
            assert lo2["rx"] >= lo[0]["rx"] + 100000, (lo, lo2)
            return True

        rig.wait_for(grown, 5, what="the byte counts to grow by 100 KB")

        # the window: the same sockets read through NetMon, with a rate
        rig.ipc("netmon", "open")
        rig.wait_probe("NetMon.windowOpen", True)
        rig.wait_probe("NetMon.readAt > 0", True, 20)
        cid = "tcp|127.0.0.1:%d|127.0.0.1:%d" % (h["cport"], h["port"])
        conn = "NetMon.conns.find(c => c.id === %s)" % json.dumps(cid)
        rig.wait_probe("(c => c ? [c.pid, c.name, c.state, c.scope] : null)(%s)" % conn, [h["pid"], comm, "ESTAB", "loop"], 20)
        port = "NetMon.ports.find(p => p.id === %s)" % json.dumps("tcp|127.0.0.1|%d|%d" % (h["port"], h["pid"]))
        assert rig.probe("(p => p ? [p.name, p.wide] : null)(%s)" % port) == [comm, False]
        assert rig.probe("NetMon.ports.some(p => p.proto === 'udp' && p.lport === %d && p.pid === %d)" % (h["udp"], h["pid"])) is True

        def rate():
            _send(helper, 65536)
            return rig.probe("(%s || {}).rate > 0" % conn) is True or None
        rig.wait_for(rate, 20, what="a rate on the helper's connection")
        assert rig.probe("NetMon.shellPid") == shell
        # a table the kernel wouldn't give is said under the list (made up
        # here, and taken back at the next read)
        # (find sees only what is shown: null while hidden)
        line = "(e => e ? e.text : null)(root.find(%s, 'objectName', 'readError'))" % PANE
        assert rig.probe(line) is None, rig.probe(line)
        assert rig.probe("(NetMon.readError = 'UDP unread (test)', %s)" % line) == "UNREAD · UDP unread (test)"
        rig.wait_probe(line, None)
        assert rig.probe("NetMon.canSignal(%d)" % shell) is False
        assert rig.probe("NetMon.canSignal(%d)" % h["pid"]) is True
    finally:
        helper.stdin.close()
        helper.wait(10)
        rig.ipc("netmon", "close")
    rig.wait_probe("NetMon.windowOpen", False)
    rig.wait_probe(PANE, None)
    errors = rig.log_errors(since=mark)
    assert not errors, "\n".join(errors[:12])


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
