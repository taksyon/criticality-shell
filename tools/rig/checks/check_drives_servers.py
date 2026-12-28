# tools/rig/checks/check_drives_servers.py
"""A drive with a file open in the editor can be taken out (services/Drives,
Procedures.vacate, LanguagePool.vacate): the language server sitting in its
project's folder is stopped before UDisks is asked to unmount, for UNMOUNT
and for EJECT, one that heeds nothing is waited for until it is killed, and
none is started there meanwhile. A server of a project elsewhere runs on.
An unmount refused, or the drive mounted again, brings the server back for
the file still open. The same with the editor as a process of its own is in
check_editor_process.

The drive is a folder of the rig's home, and `busctl` a stand-in that does
as the kernel would: it refuses while any process sits in that folder, and
moves the folder aside (its inode kept, as a real one's is) when none does."""

import json
import os
import signal
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_editor_trust as trust  # noqa: E402

RIG = {"group": "drives-servers", "timeout": 120, "config": {"editor": {"restore": False, "vim": False}}}

BUF = trust.BUF
DEVICE = "/dev/rig1"

BUSCTL = r'''#!%s
import glob, json, os, sys
stick, out, log = sys.argv[1:4]
args = sys.argv[4:]
def say(*what):
    with open(log, "a") as f:
        f.write(json.dumps(what) + "\n")
def sitting():
    found = []
    for link in glob.glob("/proc/[0-9]*/cwd") + glob.glob("/proc/[0-9]*/fd/*"):
        try:
            at = os.readlink(link)
        except OSError:
            continue
        if at == stick or at.startswith(stick + "/"):
            found.append(int(link.split("/")[2]))
    return sorted(set(found))
if "Unmount" in args:
    held = sitting()
    say("Unmount", held)
    if held:
        sys.exit("Call failed: Error unmounting: target is busy")
    os.rename(stick, out)
elif "Mount" in args:
    say("Mount", [])
    os.rename(out, stick)
    print('s "%%s"' %% stick)
elif "PowerOff" in args:
    say("PowerOff", [])
else:
    sys.exit("Call failed: no system bus here")
'''

# a server that answers but heeds neither shutdown, exit nor SIGTERM
DEAF = trust.SERVER.replace("import json, os, sys\n", "import json, os, signal, sys, time\nsignal.signal(signal.SIGTERM, signal.SIG_IGN)\n", 1) \
    .replace("            sys.exit(0)\n", "            time.sleep(60)\n") \
    .replace('elif msg.get("method") == "shutdown":', 'elif msg.get("method") == "shutdown-not":') \
    .replace("        sys.exit(0)\n", "        pass\n")


def stick(rig):
    """The drive (its folder, with a trusted project) and the stand-in busctl:
    the project's folder, and what busctl was asked so far."""
    at = os.path.join(rig.home, "stick")
    out, log = at + ".out", os.path.join(rig.dir, "busctl.log")
    if os.path.exists(out):
        os.rename(out, at)
    if os.path.exists(log):
        os.remove(log)
    top = trust._crate(rig, "stick", "proj")
    real = trust._script(rig, "stand-in-busctl", BUSCTL)
    rig._script(os.path.join(rig.bin_dir, "busctl"), '#!/bin/sh\nexec "%s" "%s" "%s" "%s" "$@"\n' % (real, at, out, log))

    def asked():
        if not os.path.exists(log):
            return []
        with open(log) as f:
            return [json.loads(line) for line in f if line.strip()]

    volume = {"path": "/rig/vol", "device": DEVICE, "label": "STICK", "fsType": "ext4", "size": 1, "readOnly": False, "mountPoints": [at],
              "encrypted": False, "unlocked": False, "clear": "", "mountable": True, "used": 0, "total": 0}
    drive = {"path": "/rig/drive", "model": "Stick", "vendor": "", "bus": "usb", "size": 1, "removable": True, "ejectable": True,
             "canPowerOff": True, "volumes": [volume]}
    rig.probe("Drives.drives = %s" % json.dumps([drive]))
    return top, asked


def _in(folder):
    found = []
    for pid in filter(str.isdigit, os.listdir("/proc")):
        try:
            at = os.readlink("/proc/%s/cwd" % pid)
        except OSError:
            continue
        if at == folder or at.startswith(folder + "/"):
            found.append(int(pid))
    return found


def _served(rig, top, times, mark):
    rig.wait_for(lambda: trust._ran(mark).count(top) == times, 15, what="start %d of the server in %s" % (times, top))
    rig.wait_probe("(%s?.assist.client?.state ?? '')" % BUF, "ready", 10)


def _open_on_stick(rig):
    mark, _ = trust._setup(rig)
    top, asked = stick(rig)
    assert rig.probe("EditorTrust.trust(%s)" % json.dumps(top)) is True
    trust._open(rig, os.path.join(top, "src", "main.rs"))
    _served(rig, top, 1, mark)
    assert len(_in(top)) == 1, "the server does not sit in its project"
    return top, asked, mark


def _done(rig):
    rig.probe("Procedures.readmit([%s])" % json.dumps(os.path.join(rig.home, "stick")))
    trust._close_all(rig)
    trust._untrust_all(rig)


def check_eject_stops_the_server_first(rig):
    top, asked, mark = _open_on_stick(rig)
    other = trust._crate(rig, "home-proj")
    try:
        # a project elsewhere, with a server of its own
        assert rig.probe("EditorTrust.trust(%s)" % json.dumps(other)) is True
        trust._open(rig, os.path.join(other, "src", "main.rs"))
        _served(rig, other, 1, mark)
        elsewhere = _in(other)
        rig.ipc("drives", "eject", DEVICE)
        rig.wait_for(lambda: len(asked()) == 2, 10, what="the drive unmounted and powered off")
        assert asked() == [["Unmount", []], ["PowerOff", []]], asked()
        assert _in(other) == elsewhere != [], "the other project's server was stopped too"
        rig.wait_probe("Object.keys(Drives.busy).length", 0, 5)
        # its file is open still, asks for no server and is not "held"
        trust._open(rig, os.path.join(other, "src", "lib.rs"))
        rig.settle(0.5)
        assert trust._ran(mark).count(top) == 1, "a server was started for a drive that is out"
        assert rig.probe("%s.buffers.some(b => b.doc.path.startsWith(%s))" % (trust.PANE, json.dumps(top))) is True
        assert rig.probe("Procedures.servers.trustFor('rust', %s).server" % json.dumps(top + "/src/main.rs")) == ""
    finally:
        _done(rig)


def check_refused_and_mounted_again_bring_it_back(rig):
    top, asked, mark = _open_on_stick(rig)
    server = _in(top)
    # (the shell's child, as busctl is: that may not look at a process of
    # another sandbox)
    rig.probe("Quickshell.execDetached({command: ['sleep', '60'], workingDirectory: %s})" % json.dumps(top))
    try:
        rig.wait_for(lambda: len(_in(top)) == 2, 5, what="the sleep in the project")
        sleep = next(p for p in _in(top) if p not in server)
        # something else sits there: asked about, left in, and the server is
        # back
        rig.ipc("drives", "unmount", DEVICE)
        rig.wait_probe("Object.values(Drives.outs)[0]?.stage ?? ''", "held", 10)
        rig.ipc("drives", "cancel", DEVICE)
        _served(rig, top, 2, mark)
        os.kill(sleep, signal.SIGKILL)
        rig.wait_for(lambda: sleep not in _in(top), 5, what="the sleep gone")
        rig.ipc("drives", "unmount", DEVICE)
        rig.wait_for(lambda: len(asked()) == 1, 10, what="the second unmount")
        assert asked() == [["Unmount", []]], asked()
        rig.wait_probe("Object.keys(Drives.busy).length", 0, 5)
        assert rig.probe(BUF + ".assist.client") is None
        # in again
        rig.ipc("drives", "mount", DEVICE)
        _served(rig, top, 3, mark)
    finally:
        for pid in _in(top):
            os.kill(pid, signal.SIGKILL)
        _done(rig)


def check_a_deaf_server_is_waited_for(rig):
    top, asked, _ = _open_on_stick(rig)
    try:
        mark = os.path.join(rig.dir, "marks", "deaf")
        if os.path.exists(mark):
            os.remove(mark)
        rig.write_config({"editor": {"servers": {"rust": "%s %s" % (trust._script(rig, "stand-in-deaf", DEAF), mark)}}})
        _served(rig, top, 1, mark)
        # (the one before it idles there still: it goes when told)
        rig.ipc("drives", "unmount", DEVICE)
        rig.settle(1.0)
        assert asked() == [], "the unmount did not wait for the server"
        rig.wait_for(lambda: len(asked()) == 1, 12, what="the unmount, once the server was killed")
        assert asked() == [["Unmount", []]], asked()
    finally:
        for pid in _in(top):
            os.kill(pid, signal.SIGKILL)
        _done(rig)


def check_a_refresh_during_a_read_is_not_lost(rig):
    """(a timer once had the property's name, and the second call threw)"""
    assert rig.probe("(() => { Drives.refresh(); Drives.refresh(); return Drives.again })()") is True
    rig.wait_probe("Drives.again", False, 10)
