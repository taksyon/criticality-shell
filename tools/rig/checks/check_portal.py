# tools/rig/checks/check_portal.py
"""The file chooser portal (services/FilePortal.qml, the plugin's
FileChooserPortal, helper/crit-portal.cpp) on the rig's private bus, called
as xdg-desktop-portal calls it: with files.portal on, an application's open
and save dialogs are the shell's picker, with its filters, choices, name and
folder, and what is picked goes back as the portal wants it; a request taken
back or an application gone takes the window; off, the name goes and the
relay passes the calls to another backend, until the shell takes it again.
xdg-desktop-portal itself is not run."""

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile

from rig import Skip, package, static, tool

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_picker as picker  # noqa: E402

RIG = {"group": "portal", "config": {"files": {"portal": True}}}

NAME = "org.freedesktop.impl.portal.desktop.criticality"
PATH = "/org/freedesktop/portal/desktop"
CHOOSER = "org.freedesktop.impl.portal.FileChooser"


def busctl():
    found = shutil.which("busctl")
    if not found:
        raise Skip("no busctl to call the portal with")
    return found


def ay(s):
    raw = os.fsencode(s) + b"\0"
    return [str(len(raw))] + [str(b) for b in raw]


# two filters, the second in force; a list of choices and a switch
FILTERS = ["a(sa(us))", "2", "Pictures", "2", "0", "*.[pP][nN][gG]", "1", "image/jpeg", "Notes", "1", "0", "*.txt"]
CURRENT = ["(sa(us))", "Notes", "1", "0", "*.txt"]
CHOICES = ["a(ssa(ss)s)", "2", "enc", "Encoding", "2", "u8", "UTF-8", "l1", "Latin 1", "l1", "ro", "Read only", "0", ""]


def call(rig, member, handle, options, app="", title="Pick it"):
    """The call, out: a busctl that waits for the answer."""
    argv = [busctl(), "--address=" + address(rig), "--timeout=120", "--json=short", "call", NAME, PATH, CHOOSER, member,
            "osssa{sv}", handle, app, "", title, str(len(options))]
    for key, value in options.items():
        argv += [key] + value
    return subprocess.Popen(argv, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)


def address(rig):
    return "unix:path=" + os.path.join(rig.run_dir, "bus")


def answered(proc):
    """(response, results), each result as (signature, value)."""
    out, err = proc.communicate(timeout=20)
    assert proc.returncode == 0, err
    got = json.loads(out)
    assert got["type"] == "ua{sv}", got
    return got["data"][0], {k: (v["type"], v["data"]) for k, v in got["data"][1].items()}


def handle(n):
    return PATH + "/request/1_42/rig%s" % n


def owner(rig, name=NAME):
    r = subprocess.run([busctl(), "--address=" + address(rig), "--json=short", "call", "org.freedesktop.DBus", "/org/freedesktop/DBus",
                        "org.freedesktop.DBus", "GetNameOwner", "s", name], capture_output=True, text=True, timeout=10)
    return json.loads(r.stdout)["data"][0] if r.returncode == 0 else ""


def check_portal_opens(rig):
    """OpenFile: the picker says who asks, lists by the filter in force
    and shows the choices; the files marked go back as URIs, with the filter
    and the choices as the portal has them. One file, and folders."""
    mark = rig.mark()
    d = picker.folder(rig)
    odd = os.path.join(d, "a #1 é.txt")
    with open(odd, "w") as f:
        f.write("x")
    rig.wait_probe("FilePortal.serving", True, 10)
    p = call(rig, "OpenFile", handle(1), {
        "accept_label": ["s", "_Take"], "multiple": ["b", "true"], "current_folder": ["ay"] + ay(d),
        "filters": FILTERS, "current_filter": CURRENT, "choices": CHOICES,
    }, app="org.example.Rig")
    picker.up(rig)
    assert rig.probe(picker.PANE + ".path") == d
    assert sorted(picker.names(rig)) == ["a #1 é.txt", "note.txt", "other", "sub"], picker.names(rig)
    req = rig.probe("(r => [r.title, r.accept, r.about, r.mode, r.caller, r.filters.length])(FilePicker.requests[0])")
    assert req == ["Pick it", "Take", "Asked for by org.example.Rig", "many", "portal:org.example.Rig", 2], req
    rig.click(*picker.row(rig, os.path.join(d, "note.txt")))
    rig.key("ctrl+a")
    rig.shot("portal-choices")
    rig.wait_probe(picker.item("pickerSummary") + ".text", "2 files", 5)
    picker.press(rig, "pickerAccept")
    code, got = answered(p)
    assert code == 0, got
    assert got["uris"][0] == "as" and sorted(got["uris"][1]) == ["file://%s/a%%20%%231%%20%%C3%%A9.txt" % d, "file://%s/note.txt" % d], got
    assert got["choices"] == ("a(ss)", [["enc", "l1"], ["ro", "false"]]), got
    assert got["current_filter"] == ("(sa(us))", ["Notes", [[0, "*.txt"]]]), got
    assert got["writable"] == ("b", True), got
    picker.gone(rig)

    # one: no filter asked for, none in the answer
    p = call(rig, "OpenFile", handle(2), {"current_folder": ["ay"] + ay(d)})
    picker.up(rig)
    assert rig.probe("FilePicker.requests[0].about") == "Asked for by an application"
    rig.click(*picker.row(rig, os.path.join(d, "a.png")))
    rig.key("Return")
    code, got = answered(p)
    assert code == 0 and got["uris"][1] == ["file://%s/a.png" % d] and "current_filter" not in got, got
    # folders
    p = call(rig, "OpenFile", handle(3), {"directory": ["b", "true"], "current_folder": ["ay"] + ay(d)})
    picker.up(rig)
    assert sorted(picker.names(rig)) == ["other", "sub"]
    rig.click(*picker.row(rig, os.path.join(d, "sub")))
    picker.press(rig, "pickerAccept")
    code, got = answered(p)
    assert code == 0 and got["uris"][1] == ["file://%s/sub" % d], got
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_portal_saves(rig):
    """SaveFile comes up at the folder with the name given (a path in the
    name is not followed) and asks before a file there is replaced;
    current_file gives both; SaveFiles asks for a folder and numbers a name
    that is there."""
    mark = rig.mark()
    d = picker.folder(rig)
    rig.wait_probe("FilePortal.serving", True, 10)
    p = call(rig, "SaveFile", handle(4), {"current_folder": ["ay"] + ay(d), "current_name": ["s", "../../note.txt"]})
    picker.up(rig)
    assert rig.probe(picker.item("pickerName") + ".text") == "note.txt"
    assert rig.probe(picker.PANE + ".path") == d
    picker.press(rig, "pickerAccept")
    rig.wait_probe(picker.item("pickerReplace") + " !== null", True, 5)
    assert p.poll() is None, "answered with the question still up"
    picker.press(rig, "pickerReplace")
    code, got = answered(p)
    assert code == 0 and got["uris"][1] == ["file://%s/note.txt" % d] and "writable" not in got, got
    with open(os.path.join(d, "note.txt")) as f:
        assert f.read() == "words\n", "the picker wrote the file itself"

    p = call(rig, "SaveFile", handle(5), {"current_file": ["ay"] + ay(os.path.join(d, "a.png"))})
    picker.up(rig)
    assert [rig.probe(picker.PANE + ".path"), rig.probe(picker.item("pickerName") + ".text")] == [d, "a.png"]
    picker.press(rig, "pickerCancel")
    assert answered(p) == (1, {})

    p = call(rig, "SaveFiles", handle(6), {"current_folder": ["ay"] + ay(d), "files": ["aay", "3"] + ay("note.txt") + ay("new.txt") + ay("new.txt")})
    picker.up(rig)
    assert "note.txt, new.txt" in rig.probe("FilePicker.requests[0].about")
    rig.key("ctrl+Return")
    code, got = answered(p)
    assert code == 0 and got["uris"][1] == ["file://%s/%s" % (d, n) for n in ("note%20(1).txt", "new.txt", "new%20(1).txt")], got
    picker.gone(rig)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_portal_lets_go(rig):
    """Close takes the window and answers with a cancel; a caller that goes
    takes its window too, and another's stands; a call that is not as the
    portal makes them is refused."""
    mark = rig.mark()
    d = picker.folder(rig)
    rig.wait_probe("FilePortal.serving", True, 10)
    p = call(rig, "OpenFile", handle(7), {"current_folder": ["ay"] + ay(d)})
    picker.up(rig)
    subprocess.run([busctl(), "--address=" + address(rig), "call", NAME, handle(7), "org.freedesktop.impl.portal.Request", "Close"], check=True, timeout=10)
    assert answered(p) == (1, {})
    picker.gone(rig)

    stays = call(rig, "OpenFile", handle(8), {"current_folder": ["ay"] + ay(d)})
    picker.up(rig)
    goes = call(rig, "OpenFile", handle(9), {"current_folder": ["ay"] + ay(d)})
    rig.wait_for(lambda: len(picker.rects(rig)) == 2, 10, what="a window for each")
    goes.kill()
    goes.communicate()
    rig.wait_for(lambda: len(picker.rects(rig)) == 1, 10, what="the window of the caller that went")
    assert stays.poll() is None
    rig.probe("FilePicker.requests[0].cancel()")
    assert answered(stays) == (1, {})

    # options of other types than the portal's are passed over
    p = call(rig, "OpenFile", handle(10), {"filters": ["s", "*"], "choices": ["as", "1", "x"], "current_folder": ["s", d], "multiple": ["s", "true"]})
    picker.up(rig)
    assert rig.probe("(r => [r.filters.length, r.choices.length, r.mode])(FilePicker.requests[0])") == [0, 0, "open"]
    picker.press(rig, "pickerCancel")
    assert answered(p)[0] == 1
    r = subprocess.run([busctl(), "--address=" + address(rig), "call", NAME, PATH, CHOOSER, "OpenFile", "s", "x"], capture_output=True, text=True, timeout=10)
    assert r.returncode != 0 and "osssa{sv}" in r.stderr, r.stderr
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_portal_relay_stands_in(rig):
    """files.portal off: the shell lets the name go, and answers what it
    has out. The relay then passes a call on whole to another backend (one
    of the shell's own, standing in for GTK's) and its answer and a Close
    likewise. On again, the shell has the name and the relay ends, but not
    before the call it has out is answered."""
    d = picker.folder(rig)
    helper = os.path.join(rig.pkg, "libexec", "crit-portal")
    rig.wait_probe("FilePortal.serving", True, 10)
    shell = owner(rig)
    # (the relay does not take it from a shell that has it)
    assert rig.spawn([helper], "relay-early").wait(10) == 0
    assert owner(rig) == shell
    p = call(rig, "OpenFile", handle(11), {"current_folder": ["ay"] + ay(d)})
    picker.up(rig)
    try:
        rig.write_config({"files": {"portal": False}})
        assert answered(p)[0] == 2
        picker.gone(rig)
        rig.wait_for(lambda: owner(rig) == "", 5, what="the name to be let go")

        rig.probe("root.make('import QtQuick; import Criticality; FileChooserPortal { desktop: \"gtk\"; enabled: true; property var got: []; property var shut: [];"
                  " onAsked: (h, c, w) => got = got.concat([[h, c, w]]); onClosed: h => shut = shut.concat([h]) }') && 0")
        gtk = "root.made[root.made.length - 1]"
        rig.wait_probe(gtk + ".serving", True, 5)
        relay = rig.spawn([helper], "relay")
        rig.wait_for(lambda: owner(rig) != "", 10, what="the relay to have the name")
        assert owner(rig) not in (shell, owner(rig, NAME.replace("criticality", "gtk"))) and relay.poll() is None
        p = call(rig, "OpenFile", handle(12), {"multiple": ["b", "true"], "current_folder": ["ay"] + ay(d), "filters": FILTERS, "current_filter": CURRENT, "choices": CHOICES}, app="org.example.Rig")
        rig.wait_probe(gtk + ".got.length", 1, 10)
        h, member, what = rig.probe(gtk + ".got[0]")
        assert [h, member, what["app"], what["title"], what["mode"], what["folder"]] == [handle(12), "OpenFile", "org.example.Rig", "Pick it", "many", d], what
        assert [f["kinds"] for f in what["filters"]] == [["*.[pP][nN][gG]", "image/jpeg"], ["*.txt"]] and what["filter"] == 1 and len(what["choices"]) == 2, what
        rig.probe("%s.answer(%s, { ok: true, paths: [%s], filter: { tag: 0 }, choices: [['enc', 'u8']] })" % (gtk, json.dumps(h), json.dumps(os.path.join(d, "a.png"))))
        code, got = answered(p)
        assert code == 0 and got["uris"][1] == ["file://%s/a.png" % d] and got["choices"] == ("a(ss)", [["enc", "u8"]]), got
        assert got["current_filter"][1][0] == "Pictures", got
        assert picker.rects(rig) == [], "the shell's picker came up with files.portal off"

        # taken back, through the relay
        p = call(rig, "SaveFile", handle(13), {})
        rig.wait_probe(gtk + ".got.length", 2, 10)
        subprocess.run([busctl(), "--address=" + address(rig), "call", NAME, handle(13), "org.freedesktop.impl.portal.Request", "Close"], check=True, timeout=10)
        assert answered(p)[0] == 1
        assert rig.probe(gtk + ".shut") == [handle(13)]
        # the application gone
        p = call(rig, "OpenFile", handle(14), {})
        rig.wait_probe(gtk + ".got.length", 3, 10)
        p.kill()
        p.communicate()
        rig.wait_probe(gtk + ".shut.length", 2, 5)

        # the shell back, with a call out at the relay
        p = call(rig, "OpenFile", handle(15), {})
        rig.wait_probe(gtk + ".got.length", 4, 10)
        rig.write_config({"files": {"portal": True}})
        rig.wait_probe("FilePortal.serving", True, 10)
        assert relay.poll() is None, "the relay went with a call out (%r)" % relay.poll()
        rig.probe("%s.answer(%s, { ok: true, paths: ['/x'] })" % (gtk, json.dumps(handle(15))))
        code, got = answered(p)
        assert code == 0 and got["uris"][1] == ["file:///x"], got
        assert relay.wait(10) == 0
        rig.probe(gtk + ".enabled = false")
    finally:
        rig.write_config({"files": {"portal": True}})


@static
def check_portal_started_by_dbus():
    """The package's D-Bus service file starts the relay for a call to the
    name, on a bus of its own with nothing else on it; with no other
    backend the call is refused at once, and says why. The .portal file
    names the same service, for no desktop that exists."""
    pkg = package()
    with open(os.path.join(pkg, "share", "xdg-desktop-portal", "portals", "criticality.portal")) as f:
        portal = f.read()
    assert re.search(r"^DBusName=%s$" % re.escape(NAME), portal, re.M) and re.search(r"^UseIn=criticality;$", portal, re.M), portal
    services = os.path.join(pkg, "share", "dbus-1", "services")
    with tempfile.TemporaryDirectory(prefix="crit-portal-") as d:
        conf = os.path.join(d, "bus.conf")
        with open(conf, "w") as f:
            f.write('<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" '
                    '"http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">\n<busconfig><type>session</type>'
                    "<listen>unix:path=%s/bus</listen><servicedir>%s</servicedir>"
                    '<policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>' % (d, services))
        env = {k: v for k, v in os.environ.items() if k in ("PATH", "LANG")}
        env.update(HOME=d, XDG_RUNTIME_DIR=d, DBUS_SESSION_BUS_ADDRESS="unix:path=%s/bus" % d)
        bus = subprocess.Popen([tool("dbus-daemon"), "--config-file=" + conf, "--nofork"], env=env, stderr=subprocess.DEVNULL)
        try:
            for _ in range(100):
                if os.path.exists(os.path.join(d, "bus")):
                    break
                try:
                    bus.wait(0.05)
                except subprocess.TimeoutExpired:
                    pass
            r = subprocess.run([busctl(), "--address=unix:path=%s/bus" % d, "--timeout=20", "call", NAME, PATH, CHOOSER, "OpenFile", "osssa{sv}", handle(1), "", "", "t", "0"],
                               env=env, capture_output=True, text=True, timeout=30)
            assert r.returncode != 0 and "no other file chooser portal" in r.stderr, (r.stdout, r.stderr)
        finally:
            # (the relay goes with its bus)
            bus.terminate()
            bus.wait(10)
