# tools/rig/checks/check_last_call.py
"""A shell that is stopped writes what is waiting before it goes
(plugin/src/lastcall.h): what each window shows, the text typed in the
editor and the state files with a save on its way, by SIGTERM, SIGINT,
SIGHUP, Qt.quit() and `crit-shell kill`. It goes as fast as before with
every window open, a main thread that is stuck does not hold it, and
nothing that goes wrong on the way out counts as a crash or brings it up
again."""

import json
import os
import re
import signal
import subprocess
import time

from check_windows_back import BACK, FALLS, RIG as WINDOWS, _kept, _open, _pane, _scene, _text, _up, _write
from rig import RigError, no_core

RIG = dict(WINDOWS, group="last-call")

BUF = "Procedures.pane.buffer"
WROTE = re.compile(r"what was waiting was written in (\d+) ms")


def _copies(rig):
    """The texts of the editor's recovery copies."""
    top = rig.state_path("procedures")
    out = []
    for f in sorted(os.listdir(top)) if os.path.isdir(top) else []:
        with open(os.path.join(top, f)) as h:
            out.append(h.read().partition("\n")[2])
    return out


def _go(rig, way):
    """Have the shell go by that way; returns how long it took, in s."""
    pid = rig.shell_pid()
    from_ = time.monotonic()
    if way == "quit":
        rig.probe("Qt.callLater(Qt.quit)")
    elif way == "kill":
        # (Quickshell's own, by the pid of the rig's shell)
        subprocess.run([rig.wrapper, "kill", "--pid", str(pid)], env=rig.env(), stdin=subprocess.DEVNULL, capture_output=True, timeout=20, check=True)
    else:
        rig.stop_shell(way)
    rig.wait_for(lambda: rig.shell_pid() is None, 15, interval=0.01, what="the shell gone (%s)" % way)
    return time.monotonic() - from_


def _before(rig):
    """How the shell before this one ended, by the log."""
    return rig.probe("root.make('import QtQuick\\nimport Criticality\\nQtObject { property string end: Logger.previousEnd }').end")


def _log_since(rig, at):
    return rig.log_file()[at:]


def check_stopped_it_writes_what_waits(rig):
    """What was typed and changed that very moment is there after a stop, by
    each of the ways it can be told to: a window's search (kept 300 ms
    later by itself), an edit in the editor (its copy: two seconds), the
    editor's session (one) and a state file's save (here a minute). The
    log has the stop, by its signal where one ended it, and how long the
    writing took; the session after it finds no crash and no fall."""
    path = _write(os.path.join(rig.home, "back", "waits.txt"), "one\ntwo\nthree\n")
    # (Quickshell's own ways out take the windows down one after another, and
    # their bindings with them)
    with _scene(rig, allow=(r"Unable to assign \[undefined\] to bool",)):
        try:
            for n, way in enumerate(("TERM", "quit", "kill", "INT", "HUP")):
                _open(rig, "units")
                assert rig.ipc("editor", "open", path) == ""
                rig.wait_probe("(b => [b?.path, b?.doc.status])(Procedures.pane?.buffer)", [path, "ready"], 15)
                rig.probe("(root.stateFile('lastcall.json', { delay: 60000 }), 1)")
                # (whatever the opening had to write is written)
                rig.settle(2.6)
                at = len(rig.log_file())
                line = 1 + n % 2
                rig.probe("((p => p.takes(Object.assign(p.leaves(), { query: %s })))(%s), %s.edit.insert(0, %s), %s.goTo(%d, 0), root.stateFile('lastcall.json').save({ way: %s }), 1)" % (
                    json.dumps("q-" + way), _pane("units"), BUF, json.dumps(way + " "), BUF, line, json.dumps(way)))
                _go(rig, way)
                said = _log_since(rig, at)
                assert (_kept(rig, "units") or {}).get("pane", {}).get("query") == "q-" + way, (way, _kept(rig, "units"))
                assert any(t.startswith(way + " ") for t in _copies(rig)), (way, _copies(rig))
                assert [(f["path"], f["line"]) for f in rig.read_state("procedures.json", {}).get("files", [])] == [(path, line)], (way, rig.read_state("procedures.json"))
                assert rig.read_state("lastcall.json") == {"way": way}, (way, rig.read_state("lastcall.json"))
                assert _text(rig, FALLS) in ("0", None), _text(rig, FALLS)
                stops = re.findall(r"==== stop pid=\d+(?: signal=(\d+))?", said)
                num = {"TERM": "15", "INT": "2", "HUP": "1"}.get(way, "")
                assert stops == [num] and len(WROTE.findall(said)) == 1, (way, said[-1500:])
                rig.start_shell()
                _up(rig, ["units", "editor"])
                assert _before(rig) != "crashed"
                rig.wait_probe(BUF + "?.edit.text.split('\\n')[0].split(' ')[0]", way, 15)
                rig.wait_probe(_pane("units") + ".leaves().query", "q-" + way, 10)
        finally:
            if not rig.shell_pid():
                rig.start_shell()
            rig.probe("(root.dropStateFile('lastcall.json'), Procedures.pane && Procedures.pane.closeBuffer(0, true), 1)")


def check_a_stop_is_quick(rig):
    """With every window that comes back open, the shell is gone well inside
    the three seconds a restart waits for it (hypr/restart.sh); what is
    written takes a small part of that."""
    with _scene(rig):
        _open(rig, *BACK)
        _up(rig, BACK, 40)
        rig.settle(3)
        at = len(rig.log_file())
        took = _go(rig, "TERM")
        wrote = [int(ms) for ms in WROTE.findall(_log_since(rig, at))]
        print("gone in %.0f ms, %s ms of it writing, %d windows" % (took * 1000, wrote, len(BACK)))
        rig.start_shell()
        _up(rig, BACK, 40)
        assert len(wrote) == 1 and wrote[0] < 700, wrote
        assert took < 1.5, "gone after %.2f s" % took


def check_a_stuck_shell_still_goes(rig):
    """A main thread that answers nothing does not keep the shell up: told
    to go it is gone in under the three seconds, by the signal, and the log
    has the stop, and that nothing could be written."""
    with _scene(rig, allow=(r"the main thread",)):
        rig.settle(1)
        at = len(rig.log_file())
        rig.probe("(t => { t.triggered.connect(() => { for (;;) ; }); t.start(); })(root.make('import QtQuick\\nTimer { interval: 100 }'))")
        time.sleep(0.6)
        from_ = time.monotonic()
        status = rig.stop_shell("TERM", timeout=10)
        took = time.monotonic() - from_
        said = _log_since(rig, at)
        rig.start_shell()
        assert status == -signal.SIGTERM, "ended with %s" % status
        assert 1.2 < took < 2.9, "gone after %.2f s" % took
        assert re.search(r"==== stop pid=\d+ signal=15", said) and "the main thread did not answer in" in said, said[-1500:]


def check_a_crash_on_the_way_out_is_no_crash(rig):
    """The shell crashes as it writes what is waiting: it was told to go, so
    it goes. Quickshell starts no other in its place, the windows' falls
    are not counted up, and the next one's log finds a stop before it."""
    with _scene(rig):
        _open(rig, "units")
        # (younger than ten seconds Quickshell leaves a crashed one down
        # anyway)
        rig.settle(12)
        assert _text(rig, FALLS) in ("0", "1", None)
        rig.probe("(root.make('import QtQuick\\nimport Criticality\\nConnections { target: LastCall; function onClosing(): void { const t = Date.now(); while (Date.now() - t < 1500); } }'), 1)")
        rig.settle(0.3)
        mark, at = rig.mark(), len(rig.log_file())
        pid = rig.shell_pid()
        os.kill(pid, signal.SIGTERM)
        rig.wait_for(lambda: "==== stop" in _log_since(rig, at), 5, interval=0.01, what="the stop in the log")
        time.sleep(0.3)
        with no_core(pid):
            os.kill(pid, signal.SIGSEGV)
            try:
                rig.wait_for(lambda: rig.shell_pid() is None, 8, what="the shell gone")
            except RigError:
                raise AssertionError("the shell is up again:\n" + rig.log(mark)[-1500:])
        rig.settle(1)
        assert rig.shell_pid() is None and "has been restarted" not in rig.log(mark), rig.log(mark)[-1500:]
        assert _text(rig, FALLS) in ("0", None), _text(rig, FALLS)
        rig.start_shell()
        _up(rig, ["units"])
        assert _before(rig) != "crashed"
