# tools/rig/checks/check_editor_process.py
"""The editor as a process of its own (editor.ownProcess on as the shell
starts; apps/editor, docs/dev/app-processes.md): every way to open a file
reaches it, the core makes no editor and writes none of its files, the
bench's keys open the window instead, and the process is started by the
shell alone. Its unsaved edits hold it: closed it is hidden, it is not
ended by windows.keepAlive or `app-host stop`, and killed it comes back with
the session and the recovery copies. A program in the vty holds it too. The
trusted folders, the language servers, the clipboard of files and a rename
in the file manager work across the two. A check with the setting off holds
the editor to the core, and one measures both."""

import json
import os
import re
import signal
import subprocess
import sys
import time

from rig import REPO, netns_prefix, on_rig, static

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_app_process as ground  # noqa: E402
import check_editor_trust as trust  # noqa: E402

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
    editor's (the session and the trusted folders) and the two every app
    follows and only the core writes (the window zoom, the scheme): not what
    Fuel handling keeps, nor anything else."""
    names = set()
    for path, code in ground._reached(os.path.join(REPO, "apps", "editor")).items():
        with open(path) as f:
            text = ground._in_role(f.read())
        if os.path.basename(path) != "StateFile.qml":
            names |= set(re.findall(r'StateFile \{[^{}]*?\bname: "([^"]+)"', text))
    assert names == {SESSION, "editortrust.json", "zoom.json", "scheme.json"}, names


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
    EDITOR key on the assistant's plate and in its window open the editor's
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


def check_core_restart_keeps_the_edits(rig):
    """The shell restarted, the editor's process goes with it; opened again
    from the new one it has the session and the unsaved edit."""
    path = _file(rig, "restart.txt")
    try:
        _, app = _open(rig, path)
        app.probe(BUF + ".edit.insert(0, 'over ')")
        rig.wait_for(lambda: any(t.startswith("over one") for t in _copies(rig)), 10, what="a recovery copy")
        rig.wait_for(lambda: rig.read_state(SESSION, {}).get("files"), 10, what="the session")
        pid = _pid(rig)
        rig.restart_shell()
        rig.wait_for(lambda: not ground._alive(pid), 10, what="the old editor gone")
        assert rig.probe("[Procedures.apart, Procedures.windowOpen]") == [True, False]
        rig.ipc("editor", "toggle")
        _, app = _up(rig)
        app.wait_probe("[%s?.path, %s?.edit.text.split('\\n')[0], %s?.doc.recovered]" % (BUF, BUF, BUF), [path, "over one", True], 10)
    finally:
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
