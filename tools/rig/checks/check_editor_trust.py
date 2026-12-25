# tools/rig/checks/check_editor_trust.py
"""The editor's trust gate (services/EditorTrust, FolderTrust): a file in a
folder nobody trusted starts no language server and runs no formatter on
save, whichever way it was opened (the IPC's open and openAt, the tree's and
the file manager's Procedures.open, the bench, the split's second file, a
file restored at startup); the line over the text says what is held, a
click on TRUST FOLDER is not enough and a hold trusts, after which the
server starts for the open file and the formatter runs. Trust is kept by
real path in editortrust.json: a link out of a trusted folder borrows none,
and "/" and the home folder are never offered."""

import json
import os
import stat
import sys
import time

RIG = {"group": "editor-trust", "timeout": 240, "config": {"editor": {"restore": True, "vim": False}}}

PANE = "Procedures.pane"
BUF = PANE + ".buffer"
LINE = PANE + ".trustLine"

# a stand-in language server: it leaves a line in a marker file (its folder)
# as it starts, then answers initialize and shutdown and ignores the rest
SERVER = r'''#!%s
import json, os, sys
with open(sys.argv[1], "a") as f:
    f.write(os.getcwd() + "\n")
inp, out = sys.stdin.buffer, sys.stdout.buffer
def send(msg):
    body = json.dumps(msg).encode()
    out.write(b"Content-Length: %%d\r\n\r\n" %% len(body) + body)
    out.flush()
while True:
    length = None
    while True:
        line = inp.readline()
        if not line:
            sys.exit(0)
        line = line.strip()
        if not line:
            break
        if line.lower().startswith(b"content-length:"):
            length = int(line.split(b":")[1])
    msg = json.loads(inp.read(length))
    if msg.get("method") == "initialize":
        send({"jsonrpc": "2.0", "id": msg["id"], "result": {"capabilities": {"textDocumentSync": 1}, "serverInfo": {"name": "stand-in"}}})
    elif msg.get("method") == "shutdown":
        send({"jsonrpc": "2.0", "id": msg["id"], "result": None})
    elif msg.get("method") == "exit":
        sys.exit(0)
'''

# a stand-in formatter: a marker line, and the text back as it came
FORMATTER = r'''#!%s
import os, sys
with open(sys.argv[1], "a") as f:
    f.write(os.getcwd() + "\n")
sys.stdout.write(sys.stdin.read())
'''


def _script(rig, name, text):
    path = os.path.join(rig.dir, "stand-ins", name)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        f.write(text % sys.executable)
    os.chmod(path, os.stat(path).st_mode | stat.S_IXUSR)
    return path


def _crate(rig, *parts):
    top = os.path.join(rig.home, *parts)
    os.makedirs(os.path.join(top, "src"), exist_ok=True)
    with open(os.path.join(top, "Cargo.toml"), "w") as f:
        f.write('[package]\nname = "x"\nedition = "2021"\n')
    for n in ("main.rs", "lib.rs"):
        with open(os.path.join(top, "src", n), "w") as f:
            f.write("fn %s() {}\n" % n[:-3])
    return top


def _js(v):
    return json.dumps(v)


def _setup(rig):
    marks = os.path.join(rig.dir, "marks")
    os.makedirs(marks, exist_ok=True)
    srv_mark, fmt_mark = os.path.join(marks, "server"), os.path.join(marks, "formatter")
    for m in (srv_mark, fmt_mark):
        if os.path.exists(m):
            os.remove(m)
    server = "%s %s" % (_script(rig, "stand-in-server", SERVER), srv_mark)
    fmt = "%s %s" % (_script(rig, "stand-in-format", FORMATTER), fmt_mark)
    rig.write_config({"editor": {"lsp": True, "formatOnSave": True, "servers": {"rust": server}, "formatters": {"rust": fmt}}})
    rig.wait_probe("Config.editor.servers.rust ?? ''", server, 10)
    rig.wait_probe("Config.editor.formatters.rust ?? ''", fmt, 10)
    return srv_mark, fmt_mark


def _ran(mark):
    if not os.path.exists(mark):
        return []
    with open(mark) as f:
        return [l for l in f.read().split("\n") if l]


def _rect(rig):
    def read():
        found = [w["rect"] for w in rig.windows() if w["title"] == "Procedures"]
        return found[0] if found else None

    return rig.wait_for(read, 5, what="the editor's window")


def _open(rig, path):
    rig.ipc("editor", "open", path)
    rig.wait_probe("(%s?.doc.path ?? '') === %s" % (BUF, _js(path)), True, 10)


def _held_line(rig, root):
    rig.wait_probe(LINE + ".shown", True, 10)
    assert rig.probe(LINE + ".info.root") == root, rig.probe(LINE + ".info")


def _save(rig):
    rig.probe(BUF + ".edit.insert(0, ' ')")
    rig.probe(PANE + ".save(%s)" % BUF)
    rig.wait_probe(BUF + ".doc.modified", False, 10)


def _close_all(rig):
    for _ in range(20):
        n = rig.probe("%s.buffers.length" % PANE)
        if not n:
            break
        rig.probe("%s.closeBuffer(0, true)" % PANE)
    rig.wait_probe("%s.buffers.length" % PANE, 0, 10)


def check_untrusted_folder_runs_nothing_until_held(rig):
    srv_mark, fmt_mark = _setup(rig)
    top = _crate(rig, "trust", "crate")
    main = os.path.join(top, "src", "main.rs")
    mark = rig.mark()
    rig.ipc("editor", "open", top)
    rig.wait_probe(PANE + " !== null && Procedures.windowOpen", True, 10)
    _open(rig, main)
    try:
        _held_line(rig, top)
        assert rig.probe(LINE + ".info.server") == "stand-in-server"
        assert rig.probe(BUF + ".assist.client") is None, "a client for an untrusted folder"
        assert rig.probe("Procedures.servers.statusFor('rust', %s).state" % _js(main)) == "held"
        # format on save: saved as it is, nothing run
        _save(rig)
        rig.settle(1.0)
        assert _ran(srv_mark) == [], "the server ran before its folder was trusted: %s" % _ran(srv_mark)
        assert _ran(fmt_mark) == [], "the formatter ran before its folder was trusted: %s" % _ran(fmt_mark)
        assert rig.probe("Procedures.servers.clientFor('rust', %s)" % _js(main)) is None

        # a click is not enough; a hold is
        rect = _rect(rig)
        at = rig.wait_for(lambda: rig.spot("text", "TRUST FOLDER", top=PANE), 10, what="TRUST FOLDER")
        rig.click(round(rect[0] + at[0]), round(rect[1] + at[1]))
        rig.settle(0.3)
        rig.click(round(rect[0] + at[0]), round(rect[1] + at[1]))
        rig.settle(0.5)
        assert rig.probe(LINE + ".shown") is True, "a click trusted the folder"
        assert rig.probe("EditorTrust.folders") == []
        hold = rig.probe("Config.session.holdMs") / 1000.0
        rig.pointer.move(round(rect[0] + at[0]), round(rect[1] + at[1]))
        rig.pointer.press()
        time.sleep(hold + 0.8)
        rig.pointer.release()
        rig.wait_probe(LINE + ".shown", False, 10)
        real = os.path.realpath(top)
        assert rig.probe("EditorTrust.folders") == [real]
        rig.wait_for(lambda: rig.read_state("editortrust.json", {}).get("folders") == [real], 5, what="editortrust.json")
        # the server starts for the file already open, and the formatter runs
        rig.wait_for(lambda: _ran(srv_mark) == [real], 10, what="the server to start in the trusted folder")
        rig.wait_probe("(%s.assist.client?.state ?? '')" % BUF, "ready", 10)
        _save(rig)
        rig.wait_for(lambda: _ran(fmt_mark) == [os.path.join(real, "src")], 10, what="the formatter to run")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _close_all(rig)


def check_links_borrow_no_trust(rig):
    srv_mark, fmt_mark = _setup(rig)
    trusted = _crate(rig, "trust", "linked")
    other = _crate(rig, "trust", "linked-evil")
    assert rig.probe("EditorTrust.trust(%s)" % _js(trusted)) is True
    # a link in the trusted folder to a file of another: held there
    link = os.path.join(trusted, "src", "escape.rs")
    if not os.path.lexists(link):
        os.symlink(os.path.join(other, "src", "main.rs"), link)
    # and a folder link in it to the other folder
    sub = os.path.join(trusted, "way")
    if not os.path.lexists(sub):
        os.symlink(other, sub)
    try:
        rig.ipc("editor", "open", trusted)
        rig.wait_probe(PANE + " !== null && Procedures.windowOpen", True, 10)
        for path in (link, os.path.join(sub, "src", "lib.rs")):
            _open(rig, path)
            _held_line(rig, os.path.realpath(other))
            _save(rig)
        rig.settle(1.0)
        # (the name linked-evil starts with the trusted one's: no string
        # prefix lets it through)
        assert _ran(srv_mark) == [] and _ran(fmt_mark) == [], (_ran(srv_mark), _ran(fmt_mark))
        # trust asked through a link is kept for where it leads
        alias = os.path.join(rig.home, "trust", "alias")
        if not os.path.lexists(alias):
            os.symlink(trusted, alias)
        assert rig.probe("EditorTrust.trust(%s)" % _js(alias)) is True
        assert os.path.realpath(alias) in rig.probe("EditorTrust.folders")
        assert alias not in rig.probe("EditorTrust.folders")
    finally:
        _close_all(rig)


def check_root_and_home_are_never_offered(rig):
    srv_mark, _ = _setup(rig)
    lone = os.path.join(rig.home, "lone.rs")
    with open(lone, "w") as f:
        f.write("fn lone() {}\n")
    try:
        rig.ipc("editor", "open", lone)
        rig.wait_probe("(%s?.doc.path ?? '') === %s" % (BUF, _js(lone)), True, 10)
        _held_line(rig, os.path.realpath(rig.home))
        assert rig.probe(LINE + ".info.offer") is False
        assert rig.spot("text", "TRUST FOLDER", top=PANE) is None, "TRUST offered for the home folder"
        for folder in ("/", rig.home, os.path.realpath(rig.home), rig.home + "/"):
            assert rig.probe("EditorTrust.trust(%s)" % _js(folder)) is False, folder
        assert rig.probe("Procedures.servers.trustFor('rust', '/nowhere.rs').offer") is False
        # NOT NOW puts the line away for the folder
        rig.probe("EditorTrust.notNow(%s)" % _js(os.path.realpath(rig.home)))
        rig.wait_probe(LINE + ".shown", False, 5)
        assert _ran(srv_mark) == []
    finally:
        rig.probe("EditorTrust.opened()")
        _close_all(rig)


def check_every_way_of_opening_is_held(rig):
    srv_mark, fmt_mark = _setup(rig)
    top = _crate(rig, "trust", "ways")
    main, lib = os.path.join(top, "src", "main.rs"), os.path.join(top, "src", "lib.rs")
    try:
        rig.ipc("editor", "open", top)
        rig.wait_probe(PANE + " !== null && Procedures.windowOpen", True, 10)
        # openAt
        rig.ipc("editor", "openAt", main, 1)
        rig.wait_probe("(%s?.doc.path ?? '') === %s" % (BUF, _js(main)), True, 10)
        _held_line(rig, top)
        # the tree and the file manager open through Procedures.open
        rig.probe("Procedures.open(%s, -1, 0)" % _js(lib))
        rig.wait_probe("(%s?.doc.path ?? '') === %s" % (BUF, _js(lib)), True, 10)
        _held_line(rig, top)
        # the split's second file
        rig.probe("%s.pickTab(%s.buffers.findIndex(b => b.doc.path === %s))" % (PANE, PANE, _js(main)))
        rig.wait_probe("(%s?.doc.path ?? '') === %s" % (BUF, _js(main)), True, 10)
        assert rig.probe("%s.splitWith('beside', '')" % PANE) in ("", None)
        rig.wait_probe(PANE + ".splitShown", True, 5)
        assert rig.probe("%s.twin.assist.client" % PANE) is None
        assert rig.probe("%s.buffers.every(b => b.assist.client === null)" % PANE) is True
        rig.probe(PANE + ".unsplit()")
        # the bench (the editor beside the assistant)
        rig.ipc("editor", "bench", main)
        rig.wait_probe("Procedures.seat !== null && Procedures.seat !== Procedures.windowSeat", True, 15)
        _held_line(rig, top)
        rig.ipc("editor", "bench", "")
        rig.wait_probe("Procedures.seat === null || Procedures.seat === Procedures.windowSeat", True, 15)
        rig.ipc("assistant", "close")
        rig.settle(1.0)
        assert _ran(srv_mark) == [], "a server ran for an untrusted folder: %s" % _ran(srv_mark)

        # restored at startup (editor.restore)
        rig.ipc("editor", "open", main)
        rig.wait_for(lambda: any(f.get("path") == main for f in (rig.read_state("procedures.json", {}) or {}).get("files", [])), 10, what="the session to be kept")
        rig.restart_shell()
        rig.ipc("editor", "open", "")
        rig.wait_probe(PANE + " !== null && %s.buffers.some(b => b.doc.path === %s)" % (PANE, _js(main)), True, 20)
        rig.wait_probe("%s.buffers.length > 0 && %s.buffers.every(b => b.assist.client === null)" % (PANE, PANE), True, 5)
        rig.settle(1.0)
        assert _ran(srv_mark) == [], "a restored file started a server: %s" % _ran(srv_mark)
        assert _ran(fmt_mark) == []
    finally:
        _close_all(rig)
        rig.ipc("editor", "close")
