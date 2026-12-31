# tools/rig/checks/check_editor_session.py
"""The editor's last session as it comes back (EditorPane.restore and fill):
a tab for every file at once and the window with them, the texts read in
after it, so the key that brings the editor out is not held for as long as
the files take to read, colour and lay out; then every file is there in its
order, the one that was shown is shown, each cursor on its line, and the
session's file still names them all. A file of the session asked for at a
line as the editor starts is shown at that line, not at the one it was
left on; and a tab picked before its turn has its text at once."""

import os
import time

RIG = {"group": "editor-session", "timeout": 180, "config": {"editor": {"vim": False}}}

PANE = "Procedures.pane"
NAMES = ["one.py", "two.py", "three.py", "four.py"]
# long enough that reading them in is what takes the time
LINES = 1000


def _files(rig):
    proj = os.path.join(rig.home, "session")
    os.makedirs(proj, exist_ok=True)
    for n in NAMES:
        with open(os.path.join(proj, n), "w") as f:
            for i in range(LINES):
                f.write("def %s_%d(a, b):  # line %d\n    return \"%s\" + str(a * %d + b)\n" % (n[:-3], i, i, n, i))
    return proj


def _session(rig, proj, shown):
    # (written while no shell runs: one going writes its own session last)
    rig.stop_shell()
    rig.write_state("procedures.json", {
        "root": proj, "rootChosen": True, "workspace": "",
        "files": [{"path": os.path.join(proj, n), "line": 100 * (i + 1), "column": 4, "fresh": False} for i, n in enumerate(NAMES)],
        "active": os.path.join(proj, shown), "split": None, "tree": True, "vty": False, "hinted": []})
    rig.start_shell()


def _back(rig):
    rig.wait_probe("%s !== null && %s.restored" % (PANE, PANE), True, 30)
    return rig.probe("%s.buffers.map(b => [b.path.split('/').pop(), b.doc.status, b.line, b.late === null])" % PANE)


def _shut(rig):
    rig.ipc("editor", "close")
    rig.wait_probe("Procedures.windowOpen", False, 10)


def check_the_window_does_not_wait_for_the_texts(rig):
    proj = _files(rig)
    _session(rig, proj, "two.py")
    try:
        start = time.monotonic()
        rig.ipc("editor", "toggle")
        called = time.monotonic() - start
        got = _back(rig)
        whole = time.monotonic() - start
        assert got == [[n, "ready", 100 * (i + 1), True] for i, n in enumerate(NAMES)], "the session's files came back as %r" % got
        assert rig.probe("[%s.buffer.path.split('/').pop(), %s.current, %s.filling]" % (PANE, PANE, PANE)) == ["two.py", 1, 0]
        assert rig.probe("%s.buffers.every(b => b.edit.length > %d)" % (PANE, LINES * 40)), "a file came back without its text"
        # the call that brings the editor out is back long before the texts
        # are in (it once returned after all of them)
        assert called < whole / 2, "bringing the editor out took %.0f ms of the %.0f ms the files took to come" % (called * 1e3, whole * 1e3)
        # (longer than the session waits before it is written)
        time.sleep(1.5)
        kept = [os.path.basename(f["path"]) for f in rig.read_state("procedures.json")["files"]]
        assert kept == NAMES, "the session kept afterwards names %r" % kept
        return "the editor asked for in %.0f ms, its four files in after %.0f ms" % (called * 1e3, whole * 1e3)
    finally:
        _shut(rig)


def check_a_late_file_asked_for_at_a_line(rig):
    proj = _files(rig)
    _session(rig, proj, "one.py")
    try:
        rig.ipc("editor", "openAt", os.path.join(proj, "three.py"), "7")
        got = _back(rig)
        assert [g[:2] for g in got] == [[n, "ready"] for n in NAMES], "the session's files came back as %r" % got
        rig.wait_probe("[%s.buffer.path.split('/').pop(), %s.buffer.line]" % (PANE, PANE), ["three.py", 6], 10)
        # the others where they were left
        assert [g[2] for g in got if g[0] != "three.py"] == [100, 200, 400], "the other files' lines: %r" % got
    finally:
        _shut(rig)


def check_a_tab_picked_before_its_turn(rig):
    proj = _files(rig)
    _session(rig, proj, "one.py")
    try:
        rig.ipc("editor", "toggle")
        # the last tab, at once: its text is read in as it is shown (or,
        # before the first frame, as the file shown)
        late = rig.probe("(p => { const late = p.buffers[3].late !== null; p.select(3); return late; })(%s)" % PANE)
        got = _back(rig)
        assert got == [[n, "ready", 100 * (i + 1), True] for i, n in enumerate(NAMES)], "the session's files came back as %r" % got
        assert rig.probe("[%s.buffer.path.split('/').pop(), %s.current]" % (PANE, PANE)) == ["four.py", 3]
        return "picked %s its text was in" % ("before" if late else "after")
    finally:
        _shut(rig)
