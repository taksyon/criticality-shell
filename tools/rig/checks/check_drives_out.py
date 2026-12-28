# tools/rig/checks/check_drives_out.py
"""A drive on its way out (services/DriveOut, the plugin's DriveHolders):
what only sits there idle is closed unasked, what could lose something is
asked about in the drives panel, and it goes on by itself once that is
over. A program is named, closed on the user's word and killed only on a
second; a copy under way is told from a program that only reads; a terminal
at its prompt is closed, one with something running in it is not; edits are
saved first; what was written is flushed before the unmount. With the editor
put away its servers leave the drive by themselves.

The drive and `busctl` are check_drives_servers's stand-ins."""

import json
import os
import signal
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_drives_servers as drives  # noqa: E402
import check_editor_trust as trust  # noqa: E402

RIG = {"group": "drives-out", "timeout": 120, "config": {"editor": {"restore": False, "vim": False}}}

OUT = "Object.values(Drives.outs)[0]"
GONE = [["Unmount", []], ["PowerOff", []]]

# a terminal: a shell on a pty of its own, both in the drive's folder. What
# is typed in it is the argument
PTY = """import os, pty, sys, time
pid, fd = pty.fork()
if pid == 0:
    os.execvp("bash", ["bash", "--posix", "-i"])
time.sleep(0.5)
os.write(fd, sys.argv[1].encode())
os.chdir("/")
try:
    while os.read(fd, 4096):
        pass
except OSError:
    pass
"""


def _start(rig, top, *argv):
    """A program in the drive's folder, a child of the shell's as busctl is
    (neither may look into another sandbox): its pid."""
    before = drives._in(top)
    rig.probe("Quickshell.execDetached({command: %s, workingDirectory: %s})" % (json.dumps(list(argv)), json.dumps(top)))
    return rig.wait_for(lambda: next((p for p in drives._in(top) if p not in before), None), 5, what="%s in the drive" % argv[0])


def _stage(rig, want, timeout=10):
    rig.wait_probe("(%s?.stage ?? '')" % OUT, want, timeout)


def _gone(rig, asked, timeout=10):
    rig.wait_for(lambda: len(asked()) >= 2, timeout, what="the drive unmounted and powered off")
    assert asked() == GONE, asked()
    rig.wait_probe("Object.keys(Drives.outs).length + Object.keys(Drives.busy).length", 0, 5)


def _end(rig, top):
    rig.ipc("drives", "cancel", drives.DEVICE)
    for at in (top, top.replace("/stick/", "/stick.out/")):
        for pid in drives._in(at):
            os.kill(pid, signal.SIGKILL)
    rig.ipc("bar", "close")
    rig.wait_probe("Object.keys(Drives.outs).length", 0, 10)


def check_it_goes_by_itself_once_a_program_is_done(rig):
    top, asked = drives.stick(rig)
    log = os.path.join(rig.dir, "sync.log")
    # (what is written to the drive is flushed before it is unmounted)
    rig._script(os.path.join(rig.bin_dir, "sync"), '#!/bin/sh\necho "$@" >> "%s"\nsleep 1\n' % log)
    try:
        _start(rig, top, "sleep", "6")
        rig.ipc("drives", "eject", drives.DEVICE)
        _stage(rig, "held")
        assert rig.probe(OUT + ".lines") == [{"name": "sleep", "does": "is in proj"}], rig.probe(OUT + ".lines")
        assert rig.probe(OUT + ".answer") == "CLOSE IT AND EJECT"
        assert "sleep is in proj" in rig.ipc("drives", "list")
        assert asked() == []
        _stage(rig, "writing")
        assert asked() == [], "unmounted before what was written had gone out"
        _gone(rig, asked)
        with open(log) as f:
            assert f.read().split() == ["-f", os.path.dirname(top)]
    finally:
        os.remove(os.path.join(rig.bin_dir, "sync"))
        _end(rig, top)


def check_a_program_is_closed_then_killed_on_the_users_word(rig):
    top, asked = drives.stick(rig)
    try:
        soft = _start(rig, top, "sleep", "60")
        # it heeds no SIGTERM, and is a script: named by its file
        path = os.path.join(rig.dir, "stand-ins", "deaf.py")
        with open(path, "w") as f:
            f.write("import signal, time\nsignal.signal(signal.SIGTERM, signal.SIG_IGN)\ntime.sleep(60)\n")
        deaf = _start(rig, top, sys.executable, path)
        rig.ipc("drives", "eject", drives.DEVICE)
        _stage(rig, "held")
        assert sorted(l["name"] for l in rig.probe(OUT + ".lines")) == ["deaf.py", "sleep"]
        assert rig.ipc("drives", "yes", drives.DEVICE).strip() == "close them and eject"
        rig.wait_for(lambda: soft not in drives._in(top), 3, what="the one that heeds it gone")
        rig.wait_probe("%s?.asks && %s.answer" % (OUT, OUT), "KILL IT AND EJECT", 10)
        assert deaf in drives._in(top) and asked() == []
        rig.ipc("drives", "yes", drives.DEVICE)
        _gone(rig, asked)
    finally:
        _end(rig, top)


def check_a_copy_is_told_and_cancel_leaves_it(rig):
    top, asked = drives.stick(rig)
    try:
        pid = _start(rig, top, "sh", "-c", "exec 3>big.iso; exec sleep 60")
        rig.wait_for(lambda: os.path.exists(os.path.join(top, "big.iso")), 3, what="the file")
        rig.ipc("drives", "unmount", drives.DEVICE)
        _stage(rig, "held")
        assert rig.probe(OUT + ".heading") == "STILL BEING WRITTEN TO"
        assert rig.probe(OUT + ".answer") == "STOP IT AND UNMOUNT"
        assert rig.probe(OUT + ".lines") == [{"name": "sleep", "does": "is writing big.iso"}], rig.probe(OUT + ".lines")
        rig.ipc("drives", "cancel", drives.DEVICE)
        rig.wait_probe("Object.keys(Drives.outs).length + Object.keys(Drives.busy).length", 0, 5)
        assert asked() == [] and pid in drives._in(top), "cancelled, yet something was done"
    finally:
        _end(rig, top)


def check_an_idle_terminal_is_closed_a_busy_one_is_not(rig):
    top, asked = drives.stick(rig)
    try:
        _start(rig, top, sys.executable, "-c", PTY, "")
        rig.settle(1.0)
        assert len(drives._in(top)) == 1, "the shell alone should sit there"
        rig.ipc("drives", "eject", drives.DEVICE)
        _gone(rig, asked)

        top, asked = drives.stick(rig)
        _start(rig, top, sys.executable, "-c", PTY, "sleep 60\n")
        rig.wait_for(lambda: len(drives._in(top)) == 2, 5, what="the sleep in the terminal")
        rig.settle(0.7)
        rig.ipc("drives", "eject", drives.DEVICE)
        _stage(rig, "held")
        # the program is named, the shell that waits for it is not
        assert [l["name"] for l in rig.probe(OUT + ".lines")] == ["sleep"]
        assert len(drives._in(top)) == 2 and asked() == [], "a terminal in use was closed unasked"
        # the program ended, the shell is idle: closed, and out it goes
        rig.ipc("drives", "yes", drives.DEVICE)
        _gone(rig, asked)
    finally:
        _end(rig, top)


def check_edits_are_saved_first(rig):
    top, asked = drives.stick(rig)
    path = os.path.join(top, "notes.txt")
    with open(path, "w") as f:
        f.write("one\n")
    try:
        trust._open(rig, path)
        rig.probe(trust.BUF + ".edit.insert(0, 'zero ')")
        rig.wait_probe("Procedures.openFiles.some(f => f.modified)", True, 5)
        rig.ipc("drives", "eject", drives.DEVICE)
        _stage(rig, "unsaved")
        assert rig.probe(OUT + ".lines.map(l => l.name)") == ["notes.txt"]
        rig.settle(0.5)
        assert asked() == []
        assert rig.ipc("drives", "yes", drives.DEVICE).strip() == "save and eject"
        _gone(rig, asked)
        with open(path.replace("/stick/", "/stick.out/")) as f:
            assert f.read() == "zero one\n"
    finally:
        _end(rig, top)
        trust._close_all(rig)


def check_the_panel_asks_and_its_key_answers(rig):
    top, asked = drives.stick(rig)
    try:
        _start(rig, top, "sleep", "60")
        # (by the file manager's key: the panel comes out by itself)
        rig.probe("Drives.eject(Drives.drives[0])")
        _stage(rig, "held")
        rig.wait_for(lambda: rig.spot("objectName", "driveYes"), 5, what="the panel with its question")
        rig.settle(1.0)
        rig.shot("drives-held")
        rig.click(*rig.spot("objectName", "driveYes"))
        _gone(rig, asked)
    finally:
        _end(rig, top)


def check_the_editor_put_away_leaves_the_drive(rig):
    top, asked, mark = drives._open_on_stick(rig)
    try:
        rig.probe(trust.PANE + ".vty.open = true")
        rig.wait_for(lambda: len(drives._in(top)) == 2, 10, what="the server and the vty's shell there")
        rig.ipc("editor", "close")
        rig.wait_for(lambda: drives._in(top) == [], 12, what="both gone with the editor closed")
        assert rig.probe(trust.PANE + ".buffers.length") == 1, "its file was closed"
        rig.ipc("editor", "open", "")
        drives._served(rig, top, 2, mark)
    finally:
        _end(rig, top)
        drives._done(rig)
