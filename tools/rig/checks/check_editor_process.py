# tools/rig/checks/check_editor_process.py
"""The editor as a process of its own (editor.ownProcess on as the shell
starts; apps/editor, docs/dev/app-processes.md): every way to open a file
reaches it, the core makes no editor and writes none of its files, the
bench's keys open the window instead, and the process is started by the
shell alone. Its unsaved edits hold it: closed it is hidden, it is not
ended by windows.keepAlive or `app-host stop`, and killed it comes back with
the session and the recovery copies. A program in the vty holds it too, and
nothing started from it can pass for it. A crash of the shell leaves one
editor and no text lost. A name its tree's paste finds taken is asked about
in its window, and a file to open or a name to save under is asked of the
shell's file picker, whichever of the two ends first. The
trusted folders, the language servers (stopped for a drive going out), the clipboard of files and a rename
in the file manager work across the two. A check with the setting off holds
the editor to the core, and one measures both."""

import json
import os
import re
import signal
import subprocess
import sys
import threading
import time

from rig import REPO, Skip, netns_prefix, on_rig, static

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_app_process as ground  # noqa: E402
import check_drives_servers as drives  # noqa: E402
import check_editor_trust as trust  # noqa: E402
import check_picker as picker  # noqa: E402
import check_window_panel as panel  # noqa: E402

RIG = {"group": "editor_process", "timeout": 180, "config": {"editor": {"ownProcess": True, "openText": True}}}

KEEP = "AppProcesses.find('editor')"
PANE = "Procedures.pane"
BUF = PANE + ".buffer"
SESSION = "procedures.json"


def _windows(rig):
    return [w for w in rig.windows() if w["title"] == "Procedures"]


def _pid(rig):
    return rig.probe(KEEP + "?.pid ?? 0")


def _app(rig):
    return ground._attach(rig, "editor")


def _file(rig, name, text="one\ntwo\nthree\n"):
    path = os.path.join(rig.home, name)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        f.write(text)
    return path


def _up(rig, timeout=30):
    win = rig.wait_for(lambda: next(iter(_windows(rig)), None), timeout, what="the editor's window")
    rig.wait_probe(KEEP + ".up", True, timeout)
    app = _app(rig)
    app.wait_probe(PANE + " !== null && Procedures.paneReady", True, 15)
    return win, app


def _open(rig, path):
    """A file opened over IPC; the window and a Rig that reaches the app."""
    assert rig.ipc("editor", "open", path) == ""
    win, app = _up(rig)
    app.wait_probe("%s?.path ?? ''" % BUF, path, 15)
    return win, app


def _hide(rig):
    rig.ipc("editor", "close")
    rig.wait_for(lambda: not _windows(rig), 10, what="the window hidden")


def _end(rig):
    """Everything thrown away and the process ended, as if never opened."""
    rig.write_config({"windows": {"keepAlive": 60}, "editor": {"restore": True}})
    if _pid(rig):
        app = _app(rig)
        try:
            app.wait_probe(PANE + " !== null", True, 10)
            for _ in range(20):
                if not app.probe(PANE + ".buffers.length"):
                    break
                app.probe(PANE + ".closeBuffer(0, true)")
            app.probe("(Procedures.pane.vty.open = false)")
        finally:
            _hide(rig)
            rig.ipc("app-host", "kill", "editor")
            rig.wait_probe(KEEP + ".pid", 0)
    for name in (SESSION, "editortrust.json"):
        path = rig.state_path(name)
        if os.path.exists(path):
            os.remove(path)
    # (this shell has had no editor yet)
    rig.probe("(%s.ran = false, %s.deaths = [])" % (KEEP, KEEP))


def _copies(rig):
    """The texts of the recovery copies (under a line saying whose each is)."""
    top = rig.state_path("procedures")
    out = []
    for f in sorted(os.listdir(top)) if os.path.isdir(top) else []:
        with open(os.path.join(top, f)) as h:
            out.append(h.read().partition("\n")[2])
    return out


def _no_editor_in_the_core(rig):
    assert rig.probe("[Procedures.pane === null, Procedures.seat === null, Procedures.keep === null, Assistant.windowBench]") == [True, True, True, False]


# ---- its files have one writer -------------------------------------------------


@static
def check_app_keeps_only_the_editors_files():
    """The state files anything in the editor's process loads are the
    editor's (the session and the trusted folders) and the three it
    follows and only the core writes (the window zoom, the scheme, the
    repositories trusted in the git console): not what Fuel handling keeps,
    nor anything else."""
    names = set()
    for path, code in ground._reached(os.path.join(REPO, "apps", "editor")).items():
        with open(path) as f:
            text = ground._in_role(f.read())
        if os.path.basename(path) != "StateFile.qml":
            names |= set(re.findall(r'StateFile \{[^{}]*?\bname: "([^"]+)"', text))
    assert names == {SESSION, "editortrust.json", "zoom.json", "scheme.json", "gittrust.json"}, names
    for path, code in ground._reached(os.path.join(REPO, "apps", "editor")).items():
        assert "GitTrust.trust(" not in code, path


def check_only_the_shell_starts_it(rig):
    """`crit-shell app editor` by hand would be a second editor on the same
    session and recovery copies: it says so and ends, and writes nothing.
    Nor does the core write the session."""
    before = ground._stamps(rig)
    r = subprocess.run(netns_prefix() + [rig.wrapper, "app", "editor"], env=rig.env(), stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=20)
    assert r.returncode == 1 and "the shell's to start" in r.stdout, (r.returncode, r.stdout[-2000:])
    rig.probe("Procedures.remember({ root: '/', files: [] })")
    time.sleep(1.5)
    wrote = {p for p, s in ground._stamps(rig).items() if s != before.get(p) and ("procedures" in p or "editortrust" in p)}
    assert not wrote and not _windows(rig), wrote


# ---- the ways in ---------------------------------------------------------------


def check_every_way_in_opens_it_there(rig):
    """Over IPC (a file, a line, a folder), as the launcher's file search
    and Fuel handling open a file, from a link in a reply, and a second
    file: one window, the editor's process's; the core makes no editor.
    `editor unsaved` answers for it."""
    mark = rig.mark()
    files = [_file(rig, "ways/f%d.txt" % i) for i in range(6)]
    try:
        assert rig.ipc("editor", "open", rig.home) == ""
        win, app = _up(rig)
        assert win["pid"] == _pid(rig) != rig.shell_pid(), win
        app.wait_probe("Procedures.root", rig.home, 10)
        _open(rig, files[0])
        shown = lambda path: app.wait_probe("%s?.path ?? ''" % BUF, path, 15)  # noqa: E731
        assert rig.ipc("editor", "openAt", files[1], "3") == ""
        shown(files[1])
        app.wait_probe(BUF + ".line", 2, 10)
        # the launcher's file results; Fuel handling, a double click
        rig.probe("Finder.openFile(%s, false)" % json.dumps(files[2]))
        shown(files[2])
        rig.probe("Files.open(%s)" % json.dumps(files[3]))
        shown(files[3])
        # its EDIT key, on several; and a link in a reply, at a line, with
        # the window away
        rig.probe("(Procedures.show(''), Procedures.open(%s, -1, 0))" % json.dumps(files[4]))
        shown(files[4])
        _hide(rig)
        rig.probe("Procedures.reveal(%s, 2)" % json.dumps(files[5]))
        rig.wait_for(lambda: _windows(rig), 10, what="the window back for a link")
        shown(files[5])
        app.wait_probe(BUF + ".line", 1, 10)
        assert app.probe(PANE + ".buffers.map(b => b.path)") == files
        assert rig.ipc("editor", "open", "ways/f0.txt").startswith("Give the path")
        assert len(_windows(rig)) == 1
        _no_editor_in_the_core(rig)
        # typed into with no click: it had the keys as it was shown again;
        # and what the core says of it
        rig.type("zq")
        app.wait_probe(BUF + ".doc.modified", True, 10)
        rig.wait_for(lambda: rig.ipc("editor", "unsaved") == files[5], 10, what="the unsaved file named by the core")
        app.probe("%s.save(%s)" % (PANE, BUF))
        rig.wait_for(lambda: rig.ipc("editor", "unsaved") == "", 10, what="none unsaved")
        with open(files[5]) as f:
            assert "zq" in f.read()
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
        ground._app_log(rig, app)
        assert not app.log_errors(), app.log_errors()
    finally:
        _end(rig)


def check_bench_opens_the_window_instead(rig):
    """The bench can't show another process's editor: its IPC call and the
    editor's key on the assistant's plate and in its window open the editor's
    window, on the file if there is one, and nothing comes out beside the
    plate."""
    path = _file(rig, "bench.txt")
    try:
        assert rig.ipc("editor", "bench", path) == ""
        _, app = _up(rig)
        app.wait_probe("%s?.path ?? ''" % BUF, path, 15)
        assert rig.ipc("editor", "bench", "") == ""
        rig.wait_for(lambda: not _windows(rig), 10, what="the window away again")
        for place in ("plate", "window"):
            target = "assistant" if place == "plate" else "assistant-window"
            rig.ipc(target, "open" if place == "plate" else "chat")
            key = "root.find(Assistant.panes.find(p => p.place === '%s') ?? null, 'objectName', 'benchKey')" % place
            rig.wait_probe("%s?.visible ?? false" % key, True, 15)
            rig.probe("%s.clicked()" % key)
            rig.wait_for(lambda: _windows(rig), 10, what="the editor's window, from the %s's key" % place)
            _no_editor_in_the_core(rig)
            rig.ipc(target, "close")
            _hide(rig)
    finally:
        rig.ipc("assistant-window", "close")
        rig.ipc("assistant", "close")
        _end(rig)


# ---- nothing is lost -------------------------------------------------------------


def check_closed_it_is_hidden_with_all_in_it(rig):
    """Closed by its own window or over IPC, the process and the editor stay
    as they are (the file, its unsaved edit, its undo, the vty's shell) and
    are there when it opens again."""
    path = _file(rig, "hidden.txt")
    try:
        _, app = _open(rig, path)
        pid = _pid(rig)
        app.probe("(Procedures.pane.vty.open = true)")
        app.wait_probe("root.find(Procedures.pane, 'name', 'Terminal')?.running ?? false", True, 15)
        app.probe(BUF + ".edit.insert(0, 'new ')")
        rig.swaymsg("[pid=%d] kill" % pid)
        rig.wait_for(lambda: not _windows(rig), 10, what="the window gone")
        rig.wait_probe("Procedures.windowOpen", False)
        app.wait_probe("Procedures.seat === null && !Pulse.ticking && !Plant.monitor.running", True, 5)
        rig.ipc("editor", "toggle")
        assert rig.wait_for(lambda: _windows(rig), 10)[0]["pid"] == pid
        app.wait_probe("Procedures.seat !== null", True, 5)
        assert app.probe("[%s.edit.text.split('\\n')[0], %s.edit.canUndo, root.find(Procedures.pane, 'name', 'Terminal').running]" % (BUF, BUF)) == ["new one", True, True]
    finally:
        _end(rig)


def check_unsaved_edits_hold_it(rig):
    """With an unsaved edit it is not ended by windows.keepAlive (0: as the
    window closes) nor by `app-host stop`; saved, it ends, and opened again
    it has its files and the place in them, with editor.restore off too."""
    path, other = _file(rig, "held.txt"), _file(rig, "other.txt")
    try:
        _open(rig, other)
        _, app = _open(rig, path)
        pid = _pid(rig)
        app.probe("(%s.edit.insert(0, 'kept '), %s.goTo(2, 1))" % (BUF, BUF))
        rig.wait_probe(KEEP + ".unsaved", True)
        rig.write_config({"windows": {"keepAlive": 0}, "editor": {"restore": False}})
        app.wait_probe("[Config.windows.keepAlive, Config.editor.restore]", [0, False])
        rig.swaymsg("[pid=%d] kill" % pid)
        rig.wait_for(lambda: not _windows(rig), 10)
        time.sleep(1.5)
        assert "unsaved work" in rig.ipc("app-host", "stop", "editor")
        time.sleep(0.5)
        assert _pid(rig) == pid
        # (it ends as soon as that is written: the place is a word of its last)
        app.probe("(%s.goTo(1, 1), %s.save(%s))" % (BUF, PANE, BUF))
        rig.wait_probe(KEEP + ".pid", 0, 15)
        assert rig.probe("Procedures.windowOpen") is False
        with open(path) as f:
            assert f.read().startswith("kept one")
        kept = rig.read_state(SESSION, {})
        assert [f["path"] for f in kept["files"]] == [other, path] and kept["active"] == path, kept
        rig.ipc("editor", "open", "")
        _, app = _up(rig)
        assert _pid(rig) != pid
        app.wait_probe(PANE + ".buffers.map(b => b.path)", [other, path], 10)
        app.wait_probe("[%s.path, %s.line]" % (BUF, BUF), [path, 1], 10)
    finally:
        _end(rig)


def check_killed_it_comes_back_with_its_edits(rig):
    """Killed outright with the window open, it is started again by itself
    with its files, and the unsaved edit from the recovery copy; killed
    hidden, the same when it is next opened."""
    path = _file(rig, "killed.txt")
    try:
        _, app = _open(rig, path)
        app.probe(BUF + ".edit.insert(0, 'edit ')")
        rig.wait_for(lambda: any(t.startswith("edit one") for t in _copies(rig)), 10, what="a recovery copy")
        rig.wait_for(lambda: rig.read_state(SESSION, {}).get("files"), 10, what="the session")
        for hidden in (False, True):
            pid = _pid(rig)
            if hidden:
                _hide(rig)
            os.kill(pid, signal.SIGKILL)
            rig.wait_for(lambda: _pid(rig) != pid, 10)
            if hidden:
                assert rig.ipc("editor", "unsaved") == ""
                rig.ipc("editor", "open", "")
            rig.wait_for(lambda: _windows(rig) and _pid(rig) not in (0, pid), 20, what="the editor again")
            _, app = _up(rig)
            app.wait_probe("%s?.path ?? ''" % BUF, path, 10)
            app.wait_probe("[%s.edit.text.split('\\n')[0], %s.doc.recovered]" % (BUF, BUF), ["edit one", True], 10)
            rig.wait_for(lambda: rig.ipc("editor", "unsaved") == path, 10)
        with open(path) as f:
            assert f.read().startswith("one")
    finally:
        _end(rig)


def check_the_held_key_kills_it_and_not_the_shell(rig):
    """The window panel's HOLD TO KILL on its window: its process goes and
    is not started again, the shell goes on and knows the editor is shut,
    and opened again it has its unsaved edit."""
    path = _file(rig, "held.txt")
    core = rig.probe("Quickshell.processId")
    address = None
    try:
        _, app = _open(rig, path)
        app.probe(BUF + ".edit.insert(0, 'edit ')")
        rig.wait_for(lambda: any(t.startswith("edit one") for t in _copies(rig)), 10, what="a recovery copy")
        rig.wait_for(lambda: rig.read_state(SESSION, {}).get("files"), 10, what="the session")
        pid = _pid(rig)
        address = rig.ctl("client", 1, "org.quickshell", "Procedures", pid)
        panel.hold(rig, address, "HOLD TO KILL", "SIGKILL · PID %d" % pid)
        rig.wait_probe(KEEP + ".pid", 0, 10)
        rig.settle(1.5)
        assert [_pid(rig), _windows(rig)] == [0, []], "killed, it came back"
        assert rig.probe("[Quickshell.processId, Procedures.windowOpen]") == [core, False]
        rig.ipc("editor", "open", "")
        _, app = _up(rig)
        app.wait_probe("[%s?.path ?? '', %s?.edit?.text?.split('\\n')[0] ?? '']" % (BUF, BUF), [path, "edit one"], 10)
    finally:
        if address:
            rig.ctl("shut", address)
        rig.ipc("bar", "close")
        _end(rig)


def check_core_restart_keeps_the_edits(rig):
    """The shell restarted, the editor's process goes with it; its window was
    open, so the new shell starts it again by itself, with the session and
    the unsaved edit as it was and no question about it. Hidden meanwhile,
    it is not started, and opened from a new shell it asks."""
    path = _file(rig, "restart.txt")
    try:
        _, app = _open(rig, path)
        app.probe(BUF + ".edit.insert(0, 'over ')")
        rig.wait_for(lambda: any(t.startswith("over one") for t in _copies(rig)), 10, what="a recovery copy")
        rig.wait_for(lambda: rig.read_state(SESSION, {}).get("files"), 10, what="the session")
        pid = _pid(rig)
        rig.restart_shell()
        rig.wait_for(lambda: not ground._alive(pid), 10, what="the old editor gone")
        shown = "[%s?.path, %s?.edit.text.split('\\n')[0], %s?.doc.recovered]" % (BUF, BUF, BUF)
        _, app = _up(rig)
        assert rig.probe("Procedures.apart") is True
        app.wait_probe(shown, [path, "over one", False], 10)
        _hide(rig)
        rig.restart_shell()
        rig.settle(1.5)
        assert rig.probe("[Procedures.windowOpen, %s.pid]" % KEEP) == [False, 0]
        rig.ipc("editor", "toggle")
        _, app = _up(rig)
        app.wait_probe(shown, [path, "over one", True], 10)
    finally:
        _end(rig)


def check_ended_it_writes_what_waits(rig):
    """However it is ended, it writes the recovery copy of an edit made that
    moment (by itself the copy comes two seconds later) and the session, the
    cursor where it was just put: the core stopped, killed or quitting, and
    `app-host kill`."""
    path = _file(rig, "waits.txt")
    try:
        for n, way in enumerate(("TERM", "KILL", "quit", "app-host")):
            _, app = _open(rig, path)
            app.wait_probe("%s?.doc.status ?? ''" % BUF, "ready", 10)
            pid = _pid(rig)
            # (each time another line than the time before)
            line = 1 + n % 2
            app.probe("(%s.edit.insert(0, '%s '), %s.goTo(%d, 0))" % (BUF, way, BUF, line))
            if way == "app-host":
                rig.ipc("app-host", "kill", "editor")
            elif way == "quit":
                # (what `crit-shell kill` does, by the rig's own pid)
                rig.probe("Qt.callLater(Qt.quit)")
                rig.wait_for(lambda: rig.shell_pid() is None, 15, what="the shell gone")
            else:
                rig.stop_shell(way)
            rig.wait_for(lambda: not ground._alive(pid), 10, what="the editor gone (%s)" % way)
            if way != "app-host":
                rig.start_shell()
            assert any(t.startswith(way + " ") for t in _copies(rig)), (way, _copies(rig))
            kept = rig.read_state(SESSION, {})
            assert [(f["path"], f["line"]) for f in kept.get("files", [])] == [(path, line)], (way, line, kept)
        # (its window was open: it is started again, for _end to clear)
        _up(rig)
    finally:
        _end(rig)


def check_core_crash_leaves_one_editor(rig):
    """The shell crashes and Quickshell relaunches it in the same process:
    the editor of the crashed one ends, what was typed that moment in its
    recovery copy, and the next one is started only when it has gone, a
    held-up one too; a file opened then goes to the new one."""
    path, later = _file(rig, "crash.txt"), _file(rig, "later.txt")
    try:
        for held in (False, True):
            for _ in range(4):
                _, app = _open(rig, path)
                app.wait_probe("%s?.doc.status ?? ''" % BUF, "ready", 10)
                old = _pid(rig)
                if held:
                    # (its main thread can't end it: its own watch would, and
                    # stopped, only the new core can)
                    os.kill(old, signal.SIGSTOP)
                # (typed at the last moment: the wait for the shell's age is
                # in _crash)
                else:
                    app.probe("(t => { t.interval = 200; t.repeat = true; t.triggered.connect(() => %s.edit.insert(0, 'z')); t.start(); })(root.make('import QtQuick\\nTimer { }'))" % BUF)
                same = ground._crash(rig)
                if same:
                    rig.ipc("editor", "open", later)
                    while not rig.probe(KEEP + ".pid"):
                        assert len(_windows(rig)) <= 1
                        time.sleep(0.02)
                    assert not ground._alive(old), "a second editor started beside the crashed shell's"
                elif held:
                    # (nobody is left to end what we stopped)
                    os.kill(old, signal.SIGCONT)
                rig.wait_for(lambda: not ground._alive(old), 10, what="the old editor gone")
                if same:
                    break
            else:
                raise Skip("Quickshell did not relaunch the shell in four crashes")
            _, app = _up(rig)
            assert [w["pid"] for w in _windows(rig)] == [_pid(rig)] != [old]
            app.wait_probe("%s?.path ?? ''" % BUF, later, 15)
            if not held:
                (copy,) = [t for t in _copies(rig) if t.startswith("zzzz")]
                _open(rig, path)
                app.wait_probe("%s.edit.text" % BUF, copy, 10)
                app.probe("%s.save(%s)" % (PANE, BUF))
    finally:
        _end(rig)


def check_what_it_starts_is_no_editor(rig):
    """The vty and a program started from the tree have nothing in their
    environment of what the editor's process is, and `crit-shell app editor`
    typed there says it is the shell's to start and ends: the window, and
    the core's line to it, stay the one editor's."""
    path = _file(rig, "own.txt")
    outs = [os.path.join(rig.dir, n) for n in ("vty-env", "vty-said", "away-env", "away-said")]
    try:
        _, app = _open(rig, path)
        pid = _pid(rig)
        app.probe("(Procedures.pane.vty.open = true)")
        app.wait_probe("root.find(Procedures.pane, 'name', 'Terminal')?.running ?? false", True, 15)
        app.wait_probe("Procedures.pane.busy()", False, 15)
        x, y, w, h = _windows(rig)[0]["rect"]
        rig.click(x + w // 2, y + h - 100)
        rig.settle(0.5)
        script = os.path.join(rig.dir, "try.sh")
        with open(script, "w") as f:
            f.write('env > "$1"\n"%s" app editor > "$2.part" 2>&1\necho "ended $?" >> "$2.part"\nmv "$2.part" "$2"\n' % rig.wrapper)
        rig.type("sh %s %s %s" % (script, outs[0], outs[1]), enter=True)
        rig.write_config({"launcher": {"terminal": ["sh", script, outs[2], outs[3]]}})
        app.wait_probe("Config.launcher.terminal.length", 4)
        app.probe("Files.terminal(%s)" % json.dumps(rig.home))
        for env, said in (outs[:2], outs[2:]):
            rig.wait_for(lambda: os.path.exists(said), 30, what=said)
            with open(env) as f:
                names = {line.partition("=")[0] for line in f}
            assert "PATH" in names and not names & {"CRITICALITY_CORE", "CRITICALITY_GIVEN", "CRITICALITY_ROLE", "CRITICALITY_APP", "QS_DISABLE_CRASH_HANDLER"}, (env, names)
            with open(said) as f:
                text = f.read()
            assert "the shell's to start" in text and text.endswith("ended 1\n"), (said, text[-2000:])
        assert [w["pid"] for w in _windows(rig)] == [pid] == [_pid(rig)]
        _hide(rig)
        assert ground._alive(pid)
    finally:
        rig.write_config({"launcher": {"terminal": []}})
        _end(rig)


def check_a_program_in_the_vty_holds_it(rig):
    """Hidden past windows.keepAlive with a program running in the vty, it
    stays till that is done (it looks again every ten seconds)."""
    path = _file(rig, "vty.txt")
    try:
        _, app = _open(rig, path)
        pid = _pid(rig)
        app.probe("(Procedures.pane.vty.open = true)")
        app.wait_probe("root.find(Procedures.pane, 'name', 'Terminal')?.running ?? false", True, 15)
        app.wait_probe("Procedures.pane.busy()", False, 15)
        x, y, w, h = _windows(rig)[0]["rect"]
        rig.click(x + w // 2, y + h - 100)
        rig.settle(0.5)
        rig.type("sleep 6", enter=True)
        app.wait_probe("Procedures.pane.busy()", True, 10)
        rig.write_config({"windows": {"keepAlive": 0}})
        app.wait_probe("Config.windows.keepAlive", 0)
        _hide(rig)
        time.sleep(2)
        assert _pid(rig) == pid, "ended with a program running in the vty"
        rig.wait_probe(KEEP + ".pid", 0, 25)
    finally:
        _end(rig)


# ---- the tree's jobs ---------------------------------------------------------------


def check_a_name_taken_is_asked_about_there(rig):
    """A paste in the tree onto a name that is taken asks in the editor's
    window; the answer lets it and the job behind it go. Asked over somebody
    typing, the keys answer only once they have rested. The line under the
    tree cancels a job, and undoes one; a failure is not said to be in a job
    list the editor has not got."""
    src, taken = _file(rig, "clash/a/x.txt", "AAA\n"), _file(rig, "clash/b/x.txt", "BBB\n")
    top, there = os.path.dirname(os.path.dirname(src)), os.path.dirname(taken)
    asks = "root.find(Procedures.pane, 'objectName', 'editorClash')?.item"
    strip = "root.find(Procedures.pane, 'objectName', 'editorJobs')"

    def text(p):
        with open(p) as f:
            return f.read()

    def paste():
        app.probe("(Files.copy([%s], false), Files.paste(%s))" % (json.dumps(src), json.dumps(there)))
        app.wait_probe("%s?.open ?? false" % asks, True, 10)

    try:
        _, app = _open(rig, taken)
        rig.ipc("editor", "open", top)
        app.wait_probe("Procedures.root", top, 10)
        # from the tree: B, keep both, and the folder made behind it
        app.probe("Procedures.pane.showTree()")
        app.probe("Procedures.pane.focusSide()")
        paste()
        app.probe("Files.mkdir(%s, 'behind')" % json.dumps(there))
        app.wait_probe("Files.ops.pending", 1, 10)
        assert rig.probe("Files.ops.question.id === undefined") is True
        rig.settle(0.3)
        rig.key("b")
        rig.wait_for(lambda: os.path.isdir(os.path.join(there, "behind")), 10, what="the job behind it")
        assert text(os.path.join(there, "x (2).txt")) == "AAA\n" and text(taken) == "BBB\n"
        app.wait_probe("Files.busy", "", 10)
        # over typing: R is a letter of a word, then an answer
        app.probe("Procedures.pane.focusEditor()")
        paste()
        rig.type("rrr")
        time.sleep(0.3)
        assert app.probe("%s.open" % asks) is True and text(taken) == "BBB\n", "a word typed answered it"
        time.sleep(1)
        rig.key("r")
        rig.wait_for(lambda: text(taken) == "AAA\n", 10, what="replaced")
        # the line under the tree: cancelled there
        paste()
        app.wait_probe("%s?.busy ?? false" % strip, True, 5)
        app.probe("root.find(%s, 'objectName', 'editorJobKey').clicked()" % strip)
        app.wait_probe("[Files.busy, %s?.open ?? false]" % asks, ["", False], 10)
        # and undone
        app.probe("Files.rename(%s, 'y.txt')" % json.dumps(src))
        moved = os.path.join(os.path.dirname(src), "y.txt")
        rig.wait_for(lambda: os.path.exists(moved), 10, what="renamed")
        app.wait_probe("%s?.shown && !%s.busy" % (strip, strip), True, 10)
        app.probe("root.find(%s, 'objectName', 'editorJobKey').clicked()" % strip)
        rig.wait_for(lambda: os.path.exists(src) and not os.path.exists(moved), 10, what="the rename undone")
        # two that can't be copied
        rig.probe("(Toasts.toasts = [])")
        app.probe("Files.transfer(['/nonexistent/1', '/nonexistent/2'], %s, false)" % json.dumps(there))
        rig.wait_probe("Toasts.toasts.map(t => t.message).join()", lambda m: "and 1 more" in m and "job list" not in m, 10)
        assert rig.probe("%s === null" % strip.replace("Procedures.pane", "(Procedures.pane ?? null)")) is True
    finally:
        rig.probe("(Toasts.toasts = [])")
        app.probe("Files.copy([], false)")
        _end(rig)


def _clash(rig, folder):
    """The editor on b/x.txt with its folder the tree's, a/x.txt to be pasted
    over it: the app, the taken path, what reads it, what pastes, and the
    prompt as an expression."""
    src, taken = _file(rig, folder + "/a/x.txt", "AAA\n"), _file(rig, folder + "/b/x.txt", "BBB\n")
    asks = "root.find(Procedures.pane, 'objectName', 'editorClash')?.item"
    _, app = _open(rig, taken)
    rig.ipc("editor", "open", os.path.dirname(taken))
    app.wait_probe("Procedures.root", os.path.dirname(taken), 10)

    def text():
        with open(taken) as f:
            return f.read()

    def paste():
        app.probe("(Files.copy([%s], false), Files.paste(%s))" % (json.dumps(src), json.dumps(os.path.dirname(taken))))
        app.wait_probe("%s?.open ?? false" % asks, True, 10)

    return app, taken, text, paste, asks


def check_a_path_typed_answers_no_clash(rig):
    """A name taken is asked about while a folder is typed in the field over
    the tree: the letters answer nothing, REPLACE's R least of all, and once
    it is answered the field is back with what was typed, and the keys."""
    field = "root.find(Procedures.pane, 'objectName', 'treePath')"
    app = None
    try:
        app, taken, text, paste, asks = _clash(rig, "typed")
        app.probe("Procedures.pane.showTree()")
        # (all in one run of keys: between two the window has no keyboard,
        # and the field goes as it loses the focus)
        typing = threading.Thread(target=rig._wtype, args=(["-M", "ctrl", "-s", "25", "-k", "l", "-s", "25", "-m", "ctrl", "-s", "300", "-d", "60", "r" * 60],))
        typing.start()
        try:
            app.wait_probe("%s?.text ?? ''" % field, lambda t: t.startswith("rr"), 5)
            paste()
        finally:
            typing.join()
        assert app.probe("%s.open" % asks) is True and text() == "BBB\n", "a path being typed answered it"
        time.sleep(1)
        typing = threading.Thread(target=rig._wtype, args=(["-k", "s", "-s", "600", "q", "-s", "2500"],))
        typing.start()
        try:
            app.wait_probe("%s?.text ?? ''" % field, lambda t: re.fullmatch("r{2,59}q", t), 5)
        finally:
            typing.join()
        assert app.probe("%s.open" % asks) is False and text() == "BBB\n"
    finally:
        if app:
            app.probe("Files.copy([], false)")
        _end(rig)


def check_a_clash_gives_the_keys_back(rig):
    """The keys go back to what had them: the text, after a name taken was
    asked about and after the tree's job line was clicked, the keys in the
    text, so a Delete then is the text's and not the tree's, which would
    trash the file; and the tree, when it was the tree."""
    tree = "root.find(Procedures.pane, 'objectName', 'editorTree')"
    strip = "root.find(Procedures.pane, 'objectName', 'editorJobs')"
    app = None
    try:
        app, taken, text, paste, asks = _clash(rig, "back")

        def skip():
            time.sleep(1)
            rig.key("s")
            app.wait_probe("%s?.open ?? false" % asks, False, 10)

        def deleted(want, after):
            rig.key("Delete")
            app.wait_probe(BUF + ".edit.text", want, 5)
            assert os.path.exists(taken), "Delete after %s trashed the open file" % after

        # (the tree lights the file open: what its Delete would take)
        app.wait_probe("%s.rows[%s.current]?.path ?? ''" % (tree, tree), taken, 10)
        app.probe("(%s.goTo(0, 0), Procedures.pane.focusEditor())" % BUF)
        rig.type("z")
        app.wait_probe(BUF + ".edit.text", "zBBB\n", 5)
        paste()
        skip()
        deleted("zBB\n", "the prompt")
        # the job line: UNDO, clicked
        side = _file(rig, "back/side.txt")
        moved = os.path.join(os.path.dirname(side), "moved.txt")
        app.probe("Files.rename(%s, 'moved.txt')" % json.dumps(side))
        rig.wait_for(lambda: os.path.exists(moved), 10, what="renamed")
        app.wait_probe("%s?.shown && !%s.busy" % (strip, strip), True, 10)
        rig.settle(0.5)
        x, y = app.spot("objectName", "editorJobKey", top=strip)
        wx, wy = _windows(rig)[0]["rect"][:2]
        # (the pointer coming into the column gives it the keys; sent back to
        # the text, they are the text's while it stays in there)
        rig.move(wx + x - 3, wy + y)
        rig.settle(0.1)
        rig.move(wx + x, wy + y)
        app.wait_probe("Procedures.pane.keysIn", "side", 5)
        app.probe("(Procedures.pane.focusEditor(), 1)")
        app.wait_probe("Procedures.pane.keysIn", "text", 5)
        rig.click(wx + x, wy + y)
        rig.wait_for(lambda: os.path.exists(side) and not os.path.exists(moved), 10, what="the rename undone")
        deleted("zB\n", "the job line")
        # and from the tree, to the tree
        _file(rig, "back/b/y.txt")
        app.wait_probe("%s.rows.length" % tree, 2, 10)
        app.probe("(%s.setCurrent(0), Procedures.pane.showTree())" % tree)
        rig.key("Down")
        app.wait_probe("%s.current" % tree, 1, 5)
        paste()
        skip()
        rig.key("Up")
        app.wait_probe("%s.current" % tree, 0, 5)
        assert text() == "BBB\n"
    finally:
        if app:
            app.probe("Files.copy([], false)")
        _end(rig)


def check_names_taken_are_answered_in_a_row(rig):
    """Three names of one paste are taken, asked about over the text: the
    first question has its rest, and the two behind it take their answer at
    once, though the text had the keys back in between. None of the letters
    lands in the text."""
    app = None
    try:
        app, taken, text, _, asks = _clash(rig, "row")
        there = os.path.dirname(taken)
        names = ["1.txt", "2.txt", "3.txt"]
        for n in names:
            _file(rig, "row/b/" + n, "BBB\n")
        srcs = [_file(rig, "row/a/" + n, "AAA\n") for n in names]
        app.probe("Procedures.pane.focusEditor()")
        app.probe("(Files.copy(%s, false), Files.paste(%s))" % (json.dumps(srcs), json.dumps(there)))
        app.wait_probe("%s?.open ?? false" % asks, True, 10)
        time.sleep(1)
        # (one run of keys: the window has the keyboard all through it)
        rig._wtype(["-k", "b", "-s", "300", "-k", "b", "-s", "300", "-k", "b", "-s", "300"])
        app.wait_probe("[%s.open, Files.busy]" % asks, [False, ""], 5)
        assert sorted(os.listdir(there)) == ["1 (2).txt", "1.txt", "2 (2).txt", "2.txt", "3 (2).txt", "3.txt", "x.txt"]
        assert app.probe(BUF + ".edit.text") == "BBB\n"
    finally:
        if app:
            app.probe("Files.copy([], false)")
        _end(rig)


# ---- what the two share -----------------------------------------------------------


def check_files_cut_and_renamed_reach_it(rig):
    """The clipboard of files is one: cut in Fuel handling it is the tree's
    to paste, and pasted there it is gone from both. A file open in the
    editor and renamed in Fuel handling is followed, its edit with it."""
    path, cut = _file(rig, "share/open.txt"), _file(rig, "share/cut.txt")
    dest = os.path.join(rig.home, "share", "dest")
    os.makedirs(dest, exist_ok=True)
    try:
        rig.probe("Files.copy([%s], true)" % json.dumps(cut))
        _, app = _open(rig, path)
        app.wait_probe("Files.clip", {"paths": [cut], "cut": True}, 10)
        app.probe("Files.paste(%s)" % json.dumps(dest))
        rig.wait_for(lambda: os.path.exists(os.path.join(dest, "cut.txt")) and not os.path.exists(cut), 10, what="the file moved")
        rig.wait_probe("Files.clip.paths", [], 10)
        app.probe("Files.copy([%s], false)" % json.dumps(path))
        rig.wait_probe("Files.clip.paths", [path], 10)
        rig.probe("Files.copy([], false)")
        app.wait_probe("Files.clip.paths", [], 10)
        app.probe(BUF + ".edit.insert(0, 'moved ')")
        rig.wait_probe("Procedures.openFiles.map(f => f.path)", [path], 10)
        rig.probe("Files.rename(%s, 'renamed.txt')" % json.dumps(path))
        app.wait_probe(BUF + ".path", os.path.join(rig.home, "share", "renamed.txt"), 10)
        assert app.probe("[%s.doc.modified, %s.edit.text.slice(0, 9)]" % (BUF, BUF)) == [True, "moved one"]
        # (the core's own: what Fuel handling keeps is not the app's to write)
        assert app.probe("typeof Files.remember") == "undefined"
    finally:
        rig.probe("Files.copy([], false)")
        _end(rig)


def check_the_core_shows_a_file_of_the_trees(rig):
    """Show in the file manager, on the tree's menu: the editor's process has
    no Fuel handling, so the core is asked, and brings it up on the file's
    folder."""
    path = _file(rig, "shown/here.txt")
    try:
        _, app = _open(rig, path)
        rig.write_config({"files": {"folders": "shell"}})
        app.wait_probe("Config.files.folders", "shell", 5)
        mark = rig.mark()
        app.probe("(%s.showOutside(%s, false), true)" % (PANE, json.dumps(path)))
        rig.wait_probe("Files.windowOpen", True, 10)
        rig.wait_probe("Files.pane?.here.path", os.path.dirname(path), 10)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("files", "close")
        rig.write_config({"files": {"folders": "auto"}})
        _end(rig)


def check_a_held_repository_is_trusted_in_the_core(rig):
    """The git tab, in the editor's process: a repository with a hook is
    held there, its key opens the core's git console on it, and once it is
    trusted there the tab reads it."""
    path = _file(rig, "hooked/here.txt")
    top = os.path.dirname(path)
    env = {"PATH": os.environ.get("PATH", ""), "HOME": top, "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1"}
    subprocess.run(["git", "init", "-q", "-b", "main", top], env=env, check=True)
    hook = os.path.join(top, ".git", "hooks", "pre-commit")
    os.makedirs(os.path.dirname(hook), exist_ok=True)
    with open(hook, "w") as f:
        f.write("#!/bin/sh\nexit 0\n")
    os.chmod(hook, 0o755)
    work = PANE + ".gitPanel.work"
    try:
        _, app = _open(rig, path)
        mark = rig.mark()
        app.probe("(%s.showGit(), true)" % PANE)
        app.wait_probe(work + ".held", True, 20)
        assert app.probe(work + ".heldItems") == ["hook pre-commit"]
        app.probe("(Procedures.showGit(%s.top), true)" % work)
        rig.wait_probe("GitConsole.open && GitConsole.held && GitConsole.repo === %s" % json.dumps(top), True, 20)
        rig.probe("(GitConsole.trustHeld(), true)")
        app.wait_probe("%s.held === false && %s.files.map(f => f.path).join()" % (work, work), "here.txt", 20)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("gitconsole", "close")
        _end(rig)


def check_a_long_message_arrives(rig):
    """The clipboard of files at its longest (some thousands of paths) goes
    across whole, both ways, with what is said after it in its turn, and so
    does one of any length on the way there."""
    longest = ("(() => { const paths = []; const clip = { paths: paths, cut: false };"
               " while (Procedures.fits(clip)) for (let i = 0; i < 20; i++) paths.push('/tmp/%s/a long name ' + paths.length);"
               " paths.length -= 20; Files.clip = clip; return paths.length; })()")
    try:
        _, app = _open(rig, _file(rig, "far.txt"))
        n = rig.probe(longest % "there")
        assert n > 1000, n
        app.wait_probe("Files.clip.paths.length", n, 10)
        there = app.probe("[Files.clip.paths.length, Files.clip.paths[%d]]" % (n - 1))
        assert there == [n, "/tmp/there/a long name %d" % (n - 1)], there
        n = app.probe(longest % "back")
        rig.wait_probe("[Files.clip.paths.length, Files.clip.paths[0]]", [n, "/tmp/back/a long name 0"], 10)
        for size in (11900, 12100, 24000, 45000, 70000, 110000):
            rig.probe("Procedures.tell('clip', { paths: ['x'.repeat(%d)], cut: false })" % size)
            app.wait_probe("Files.clip.paths.map(p => p.length)", [size], 10)
        # a piece said again, and one of a message left off half way
        app.probe("Files.clip = { paths: [], cut: false }")
        said = app.probe("(q => { return ['+1.1.0.2+abc', '+1.1.0.2+abc', '+1.1.1.2+def', '+1.1.1.2+def', '+1.2.0.2+gone', '+1.3.0.1+new', 'plain'].map(p => q.joined(p)); })"
                         "(root.make('import qs.services; IpcQueue { to: [] }'))")
        assert said == ["", "", "abcdef", "", "", "new", "plain"], said
    finally:
        rig.probe("Files.copy([], false)")
        _end(rig)


def check_ctrl_plus_there_is_kept(rig):
    """Ctrl+plus in the editor's own process makes all of it larger, by
    its window's zoom, and the core, which keeps the zooms, writes it."""
    try:
        _, app = _open(rig, _file(rig, "larger.txt"))
        app.probe("(Procedures.pane.focusEditor(), true)")
        rig.key_until(["ctrl+equal"], lambda: app.probe("Zoom.factor('editor')") > 1, what="Ctrl+plus to the editor's zoom")
        z = app.probe("Zoom.factor('editor')")
        assert abs(app.probe("Procedures.pane.mapToItem(null, 0, 0, 100, 100).width") - 100 * z) < 0.5
        rig.wait_for(lambda: rig.read_state("zoom.json") == {"editor": z}, 5, what="the core to keep the zoom")
        rig.wait_probe("Zoom.factor('editor')", z, 5)
    finally:
        rig.write_state("zoom.json", {})
        _end(rig)


# ---- the file picker is the core's ----------------------------------------------


def _asker(app):
    """Something in the editor's process that asks for files: the answers it
    got, each also a line of the process's log. As an expression."""
    app.probe("root.make('import QtQuick; import qs.services; QtObject { property var got: [];"
              " function ask(w) { w.owner = this; const n = got.length;"
              " const t = FilePicker.ask(w, a => { got = got.concat([a]); console.warn(\\'asker told \\' + a.ok); });"
              " return got.length === n ? t : -1; } }') && 0")
    return "root.made[%d]" % app.probe("root.made.length - 1")


def check_picks_a_file_with_the_cores_picker(rig):
    """Ctrl+Shift+S and Ctrl+Shift+O in the editor's window bring the
    shell's own file picker up, in the folder of the file: what is typed or
    taken there is saved or opened in the editor, a cancel changes nothing,
    and a file open in another tab is not saved over."""
    mark = rig.mark()
    d = picker.folder(rig)
    note, other, second = (os.path.join(d, n) for n in ("note.txt", "other.txt", "second.txt"))
    with open(other, "w") as f:
        f.write("other\n")
    try:
        win, app = _open(rig, note)
        app.wait_probe("%s?.doc.status ?? ''" % BUF, "ready", 10)
        # what is opened here is on the editor's list in the picker
        rig.wait_probe("FilePicker.recentFiles('editor')[0] ?? ''", note, 5)
        x, y = app.probe("(e => { const p = e.mapToItem(null, 30, 10); return [p.x, p.y]; })(%s.edit)" % BUF)
        focus = lambda: rig.click(round(win["rect"][0] + x), round(win["rect"][1] + y))  # noqa: E731

        focus()
        rig.key_until("ctrl+shift+s", lambda: rig.probe("FilePicker.open"), what="Save as")
        picker.up(rig)
        assert [w["pid"] for w in rig.windows() if w["title"] == picker.TITLE] == [rig.shell_pid()]
        assert rig.probe(picker.PANE + ".path") == d and rig.probe(picker.item("pickerName") + ".text") == "note.txt"
        rig.probe("FilePicker.requests[0].cancel()")
        picker.gone(rig)
        app.wait_probe("FilePicker.open", False, 5)
        assert app.probe(BUF + ".path") == note and not os.path.exists(second)

        focus()
        rig.key_until("ctrl+shift+s", lambda: rig.probe("FilePicker.open"), what="Save as")
        picker.up(rig)
        picker.press(rig, "pickerName")
        rig.key("ctrl+a")
        rig.type("second")
        rig.key("Return")
        picker.gone(rig)
        app.wait_probe(BUF + ".path", second, 8)
        with open(second) as f:
            assert f.read() == "words\n"

        focus()
        rig.key_until("ctrl+shift+o", lambda: rig.probe("FilePicker.open"), what="Open files")
        picker.up(rig)
        assert rig.probe("FilePicker.requests[0].mode") == "many"
        rig.probe("FilePicker.requests[0].take(%s, false, [])" % json.dumps([note, other]))
        picker.gone(rig)
        app.wait_probe(PANE + ".buffers.map(b => b.path)", [second, note, other], 8)

        app.probe("%s.saveAs(%s.buffers[0])" % (PANE, PANE))
        picker.up(rig)
        rig.probe("FilePicker.requests[0].take([%s], true, [])" % json.dumps(other))
        picker.gone(rig)
        app.wait_probe("FilePicker.open", False, 5)
        rig.wait_probe("Toasts.toasts.some(t => t.title === \"Can't save as other.txt\")", True, 8)
        with open(other) as f:
            assert f.read() == "other\n"
        assert app.probe(PANE + ".buffers[0].path") == second
        # the picker's memory is one: the same folder in the shell's own
        assert rig.probe("FilePicker.lastFolder('editor')") == d
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
        ground._app_log(rig, app)
        assert not app.log_errors(), app.log_errors()
    finally:
        rig.probe("Toasts.dismissTitled(\"Can't save as other.txt\")")
        _end(rig)


def check_every_pick_is_answered_once(rig):
    """The same asker again takes the place of its first question, two
    askers have a window each, one that is gone takes its window along, and
    a message sent twice makes one picker. A question the core did not take
    is a cancel, and so is an answer too long to send, said in a toast; one
    that would only be too long when it is sent again is one from the start."""
    try:
        _, app = _open(rig, _file(rig, "asks.txt"))
        a, b = _asker(app), _asker(app)
        out = "FilePicker.requests.map(r => r.title)"
        assert app.probe("%s.ask({ caller: 'rig', title: 'first' })" % a) > 0
        rig.wait_probe(out, ["first"], 8)
        app.probe("%s.ask({ caller: 'rig', title: 'again', kinds: ['txt'] })" % a)
        rig.wait_probe(out, ["again"], 8)
        app.wait_probe("%s.got.map(x => x.ok)" % a, [False], 5)
        # both in one turn: neither is lost
        app.probe("%s.ask({ caller: 'rig', title: 'other' })" % b)
        rig.wait_probe(out, ["again", "other"], 8)
        rig.wait_for(lambda: len(picker.rects(rig)) == 2, 10, what="a window each")
        rig.probe("FilePicker.requests.find(r => r.title === 'other').take(['/tmp/x.txt'], true, [])")
        app.wait_probe("%s.got" % b, [{"ok": True, "path": "/tmp/x.txt", "paths": ["/tmp/x.txt"], "replace": True, "filter": None, "choices": []}], 8)
        rig.probe("FilePicker.requests[0].take(['/tmp/y.txt'], false, [])")
        app.wait_probe("%s.got.map(x => [x.ok, x.path, x.filter?.kinds ?? null])" % a, [[False, "", None], [True, "/tmp/y.txt", ["*.txt"]]], 8)

        # sent twice, as when its answer is late
        rig.probe("[1, 2].forEach(() => %s.pick(900, { title: 'twice' }))" % KEEP)
        assert rig.probe(out) == ["twice"]
        rig.probe("(%s.unpick(900), %s.lastPick = 0)" % (KEEP, KEEP))
        assert rig.probe(out) == [] and rig.probe("Object.keys(%s.picks).length" % KEEP) == 0

        app.probe("%s.ask({ caller: 'rig', title: 'long', mode: 'many' })" % b)
        rig.wait_probe(out, ["long"], 8)
        rig.probe("FilePicker.requests[0].take(Array.from({ length: 5000 }, (_, i) => '/tmp/a/long/way/down/' + i), false, [])")
        app.wait_probe("%s.got.map(x => x.ok)" % b, [True, False], 8)
        rig.wait_probe("Toasts.toasts.some(t => t.title === 'Too many files at once')", True, 5)

        # one that just fits but for the mark of being sent again, given up
        # on once
        app.probe("%s.ask({ caller: 'rig', title: 'edge', mode: 'many' })" % b)
        rig.wait_probe(out, ["edge"], 8)
        # (the name is in it twice: as path and in paths)
        size = "%s.line.wordOf({ what: 'picked', data: { ticket: %s, answer: { ok: true, path: '', paths: [''], replace: false, filter: null, choices: [] } } }).length" % (KEEP, app.probe("FilePicker.lastTicket"))
        name = rig.probe("Math.floor((%s.line.longest - %s) / 2)" % (KEEP, size))
        rig.probe("(k => { k.up = false; FilePicker.requests[0].take(['x'.repeat(%d)], false, []); const m = k.line.waiting[0];"
                  " k.line.drop(() => true); k.up = true; k.line.refused(m, ''); })(%s)" % (name, KEEP))
        app.wait_probe("%s.got.map(x => x.ok)" % b, [True, False, False], 8)

        # the core never took the question (its main thread held)
        app.probe("(t => CoreLink.refused('pick', { ticket: t }))(%s.ask({ caller: 'rig', title: 'unheard' }))" % b)
        app.wait_probe("%s.got.map(x => x.ok)" % b, [True, False, False, False], 8)
        app.wait_probe("FilePicker.open", False, 5)

        app.probe("%s.ask({ caller: 'rig', title: 'orphan' })" % b)
        rig.wait_probe(out, ["orphan"], 8)
        app.probe("%s.destroy()" % b)
        rig.wait_probe(out, [], 8)
        app.wait_probe("FilePicker.open", False, 5)
        assert app.probe("%s.got.length" % a) == 2
    finally:
        rig.probe("Toasts.dismissTitled('Too many files at once')")
        rig.probe("Toasts.dismissTitled('Procedures does not answer')")
        _end(rig)


def check_a_pick_outlives_the_window_not_the_process(rig):
    """With a picker out for it the editor hidden is not ended by
    windows.keepAlive, and is told what was picked. Killed, its picker goes;
    and as the shell itself is killed, whoever asked is told it is
    cancelled before the editor ends."""
    path, other = _file(rig, "stay.txt"), _file(rig, "picked.txt")
    try:
        rig.write_config({"windows": {"keepAlive": 0}})
        _, app = _open(rig, path)
        pid = _pid(rig)
        app.wait_probe("Config.windows.keepAlive", 0)
        app.probe(PANE + ".pickOpen(false)")
        picker.up(rig)
        _hide(rig)
        time.sleep(1.5)
        assert _pid(rig) == pid and rig.probe("FilePicker.open"), "ended with a picker out"
        # (or it ends within ten seconds of the answer, as it should)
        rig.write_config({"windows": {"keepAlive": 60}})
        app.wait_probe("Config.windows.keepAlive", 60)
        rig.probe("FilePicker.requests[0].take([%s], false, [])" % json.dumps(other))
        app.wait_probe(PANE + ".buffers.map(b => b.path)", [path, other], 8)

        rig.ipc("editor", "open", "")
        rig.wait_for(lambda: _windows(rig), 10)
        app.probe(PANE + ".pickOpen(false)")
        picker.up(rig)
        os.kill(pid, signal.SIGKILL)
        picker.gone(rig)
        rig.wait_for(lambda: _pid(rig) not in (0, pid), 10, what="the editor again")
        _, app = _up(rig)

        # (and it can ask again: its tickets start afresh)
        asker, pid = _asker(app), _pid(rig)
        app.probe("%s.ask({ caller: 'rig' })" % asker)
        picker.up(rig)
        # (its log goes by the process: read while the process is there)
        log = subprocess.Popen([app.wrapper, "log", "--follow"], env=rig.env(), stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        time.sleep(1)
        rig.stop_shell("KILL")
        rig.wait_for(lambda: not ground._alive(pid), 10, what="the editor gone")
        said, _ = log.communicate(timeout=15)
        assert "asker told false" in said, said[-2000:]
        rig.start_shell()
    finally:
        if rig.shell_pid() is None:
            rig.start_shell()
        _end(rig)


def check_trust_and_servers_are_its_own(rig):
    """A folder nobody trusted runs nothing; trusted in the editor's
    process, its language server is that process's child, the folder is kept
    for the next one, and the core starts none."""
    srv_mark, _ = trust._setup(rig)
    top = trust._crate(rig, "own", "crate")
    try:
        _, app = _open(rig, os.path.join(top, "src", "main.rs"))
        pid = _pid(rig)
        app.wait_probe(trust.LINE + ".shown", True, 10)
        time.sleep(0.7)
        assert trust._ran(srv_mark) == [], "a server ran before its folder was trusted"
        assert app.probe("EditorTrust.trust(%s)" % json.dumps(top)) is True
        rig.wait_for(lambda: trust._ran(srv_mark) == [top], 10, what="the server started")
        server = [p for p in ground._children(pid) if "stand-in-server" in open("/proc/%d/cmdline" % p).read()]
        assert len(server) == 1, ground._children(pid)
        kept = rig.wait_for(lambda: rig.read_state("editortrust.json"), 10, what="the folder kept")
        assert [f["path"] for f in kept["folders"]] == [top], kept
        assert rig.probe("Procedures.servers.clients.length") == 0
        # killed, it takes its server along
        _hide(rig)
        os.kill(pid, signal.SIGKILL)
        rig.wait_for(lambda: not ground._alive(server[0]), 10, what="the server gone with the editor")
        # kept: the next one starts it with no question
        _, app = _open(rig, os.path.join(top, "src", "lib.rs"))
        rig.wait_for(lambda: len(trust._ran(srv_mark)) == 2, 10, what="the server again")
        assert app.probe(trust.LINE + ".shown") is False
    finally:
        rig.write_config({"editor": {"servers": {}, "formatters": {}, "formatOnSave": False}})
        _end(rig)


def check_a_drive_is_let_go_by_it(rig):
    """The core's Drives asks the editor's process to stop its servers on a
    drive, waits for its word, and unmounts."""
    srv_mark, _ = trust._setup(rig)
    top, asked = drives.stick(rig)
    try:
        _, app = _open(rig, os.path.join(top, "src", "main.rs"))
        assert app.probe("EditorTrust.trust(%s)" % json.dumps(top)) is True
        rig.wait_for(lambda: trust._ran(srv_mark) == [top], 10, what="the server started")
        app.wait_probe(BUF + ".assist.client?.state ?? ''", "ready", 10)
        rig.ipc("drives", "eject", drives.DEVICE)
        rig.wait_for(lambda: len(asked()) == 2, 6, what="the drive unmounted and powered off")
        assert asked() == [["Unmount", []], ["PowerOff", []]], asked()
        rig.wait_probe("Object.keys(Drives.busy).length", 0, 5)
        rig.ipc("drives", "mount", drives.DEVICE)
        rig.wait_for(lambda: trust._ran(srv_mark) == [top, top], 10, what="the server again")
    finally:
        rig.write_config({"editor": {"servers": {}, "formatters": {}, "formatOnSave": False}})
        _end(rig)


# ---- off, and the measure -----------------------------------------------------------


@on_rig(group="editor_process_off", config={"editor": {"ownProcess": False}})
def check_off_the_editor_is_the_cores(rig):
    """By default the editor is the core's own: no process, its window the
    core's; the setting turned on waits for the next start of the shell."""
    assert rig.read_config()["editor"]["ownProcess"] is False
    path = _file(rig, "off.txt")
    rig.write_config({"editor": {"ownProcess": True}})
    rig.wait_probe("Config.editor.ownProcess", True)
    assert rig.probe("[Procedures.apart, %s === null]" % KEEP) == [False, True]
    assert rig.ipc("app-host", "status") == "no app runs as a process of its own"
    rig.ipc("editor", "open", path)
    assert rig.wait_for(lambda: _windows(rig), 20)[0]["pid"] == rig.shell_pid()
    rig.wait_probe("%s?.path ?? ''" % BUF, path, 10)
    rig.ipc("editor", "close")
    rig.wait_for(lambda: not _windows(rig), 10)
    rig.restart_shell()
    assert rig.probe("[Procedures.apart, %s !== null]" % KEEP) == [True, True]


@on_rig(group="editor_process_off", config={"editor": {"ownProcess": False}})
def check_editor_memory_and_start(rig):
    """Measures, for the docs: the editor in the core against its own
    process, from the IPC call to its window with the file in it, the first
    time and hidden and shown again, and the memory. Fails only when a
    window never comes."""
    path = _file(rig, "measure.py", "import os\n" * 300)

    def opened():
        t0 = time.monotonic()
        rig.ipc("editor", "open", path)
        rig.wait_for(lambda: _windows(rig), 30, interval=0.01, what="the window")
        return time.monotonic() - t0

    said = []
    for own in (False, True):
        rig.write_config({"editor": {"ownProcess": own}})
        rig.restart_shell()
        core = rig.shell_pid()
        time.sleep(3)
        idle = ground._memory(core)
        first = opened()
        time.sleep(3)
        beside = ground._memory(core)
        mine = ground._memory(_pid(rig)) if own else (0, 0)
        again = []
        for _ in range(3):
            _hide(rig)
            time.sleep(0.3)
            again.append(opened())
        _hide(rig)
        said.append("%s: window %.2f s first, %s s again, core %+d MB RSS %+d MB PSS%s"
                    % ("own process" if own else "in the core", first, "/".join("%.2f" % t for t in again), beside[0] - idle[0], beside[1] - idle[1],
                       ", the app %d MB RSS %d MB PSS" % mine if own else ""))
    return "; ".join(said)
