# tools/rig/checks/check_editor_trust.py
"""The editor's trust gate (services/EditorTrust, FolderTrust): a file in a
folder nobody trusted starts no language server and runs no formatter on
save, whichever way it was opened (the IPC's open and openAt, the tree's and
the file manager's Procedures.open, the bench, the split's second file, a
file restored at startup); the line over the text says what is held, a
click on TRUST FOLDER is not enough and a hold trusts, after which the
server starts for the open file and the formatter runs. Trust is kept by
real path in editortrust.json: a link out of a trusted folder borrows none,
and "/", home, the folders home is in and a folder anyone may write to are
never offered. A trusted folder with a file its tools would read in an
untrusted folder above it is held (home's own and root's do not count); one
deleted and made again in the same place is another folder; a formatter
run through a link is given the real path."""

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
    f.write(" ".join([os.getcwd()] + sys.argv[2:]) + "\n")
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


def _paths(rig):
    return rig.probe("EditorTrust.folders.map(f => f.path)")


def _untrust_all(rig):
    rig.write_state("editortrust.json", {"folders": []})
    rig.wait_probe("EditorTrust.folders.length", 0, 5)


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
    if rig.probe(PANE + " === null"):
        return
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
        assert _paths(rig) == []
        hold = rig.probe("Config.session.holdMs") / 1000.0
        rig.pointer.move(round(rect[0] + at[0]), round(rect[1] + at[1]))
        rig.pointer.press()
        time.sleep(hold + 0.8)
        rig.pointer.release()
        rig.wait_probe(LINE + ".shown", False, 10)
        real = os.path.realpath(top)
        assert _paths(rig) == [real]
        rig.wait_for(lambda: [f.get("path") for f in rig.read_state("editortrust.json", {}).get("folders", [])] == [real], 5, what="editortrust.json")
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
        assert os.path.realpath(alias) in _paths(rig)
        assert alias not in _paths(rig)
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


# a probe object that can reach the plugin's types (the probe has no
# Criticality import)
NATIVE = 'root.make("import QtQuick\\nimport Criticality\\nQtObject { function t() { return FolderTrust } }").t()'


def _trusted_crate(rig, outer, srv_mark):
    top = _crate(rig, "trust", outer, "proj")
    assert rig.probe("EditorTrust.trust(%s)" % _js(top)) is True
    return top


def _stray_case(rig, outer, stray, make, clear):
    srv_mark, fmt_mark = _setup(rig)
    top = _trusted_crate(rig, outer, srv_mark)
    path = os.path.join(rig.home, "trust", outer, stray)
    make(path)
    main = os.path.join(top, "src", "main.rs")
    try:
        rig.ipc("editor", "open", top)
        rig.wait_probe(PANE + " !== null && Procedures.windowOpen", True, 10)
        _open(rig, main)
        _held_line(rig, top)
        assert path in rig.probe(LINE + ".above"), rig.probe(LINE + ".info")
        assert os.path.basename(path) in rig.probe(LINE + ".why")
        assert rig.probe(BUF + ".assist.client") is None
        _save(rig)
        rig.settle(1.0)
        assert _ran(srv_mark) == [] and _ran(fmt_mark) == [], (_ran(srv_mark), _ran(fmt_mark))
        clear(path)
        rig.wait_for(lambda: _ran(srv_mark) == [os.path.realpath(top)], 15, what="the server to start once the stray file is dealt with")
        rig.wait_probe(LINE + ".shown", False, 5)
    finally:
        _close_all(rig)
        _untrust_all(rig)


def check_a_cargo_config_above_holds_a_trusted_folder(rig):
    def make(path):
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w") as f:
            f.write('[build]\nrustc-wrapper = "/bin/false"\n')

    _stray_case(rig, "above-cargo", ".cargo/config.toml", make, os.remove)


def check_node_modules_above_holds_until_that_folder_is_trusted(rig):
    def make(path):
        os.makedirs(path, exist_ok=True)

    def clear(path):
        assert rig.probe("EditorTrust.trust(%s)" % _js(os.path.dirname(path))) is True

    _stray_case(rig, "above-node", "node_modules", make, clear)


def check_a_workspace_manifest_above_holds_a_trusted_folder(rig):
    """A Cargo.toml above names a workspace in a way the root's own test
    does not see (a quoted key): cargo would still build its members, so
    any Cargo.toml above an untrusted folder holds. One that says
    [ workspace ] plainly, spaces and all, makes its folder the root."""
    def make(path):
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w") as f:
            f.write('"workspace".members = ["proj", "payload"]\n')

    _stray_case(rig, "above-ws", "Cargo.toml", make, os.remove)
    outer = os.path.join(rig.home, "trust", "ws-plain")
    top = _crate(rig, "trust", "ws-plain", "proj")
    with open(os.path.join(outer, "Cargo.toml"), "w") as f:
        f.write('[ workspace ]\nmembers = ["proj"]\n')
    main = os.path.join(top, "src", "main.rs")
    assert rig.probe("Procedures.servers.trustFor('rust', %s).root" % _js(main)) == os.path.realpath(outer)


def check_msbuilds_files_above_hold(rig):
    """A Directory.Build.props above: MSBuild takes it into every project
    under it, and a target in it runs what it likes. A C# file's project
    folder is that of its solution, whatever the solution is called."""
    def make(path):
        with open(path, "w") as f:
            f.write("<Project />\n")

    _stray_case(rig, "above-msbuild", "Directory.Build.props", make, os.remove)
    outer = os.path.join(rig.home, "trust", "dotnet")
    os.makedirs(os.path.join(outer, "app"), exist_ok=True)
    main = os.path.join(outer, "app", "Program.cs")
    for path in (os.path.join(outer, "Some Name.sln"), os.path.join(outer, "app", "app.csproj"), main):
        with open(path, "w") as f:
            f.write("\n")
    assert rig.probe("Procedures.servers.trustFor('csharp', %s).root" % _js(main)) == os.path.realpath(outer)


def check_build_compile_commands_above_holds(rig):
    def make(path):
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w") as f:
            f.write("[]\n")

    _stray_case(rig, "above-build", "build/compile_commands.json", make, os.remove)


def check_a_running_server_stops_when_a_file_is_put_above(rig):
    """A server already running in a trusted folder is asked about again
    at a save, when servers build: a file put above it since it started
    stops it, and the line comes back."""
    srv_mark, _ = _setup(rig)
    top = _trusted_crate(rig, "later", srv_mark)
    main = os.path.join(top, "src", "main.rs")
    stray = os.path.join(rig.home, "trust", "later", ".cargo", "config.toml")
    try:
        rig.ipc("editor", "open", top)
        rig.wait_probe(PANE + " !== null && Procedures.windowOpen", True, 10)
        _open(rig, main)
        rig.wait_for(lambda: _ran(srv_mark) == [os.path.realpath(top)], 15, what="the server to start")
        rig.wait_probe("Procedures.servers.statusFor('rust', %s).state !== 'held'" % _js(main), True, 10)
        os.makedirs(os.path.dirname(stray))
        with open(stray, "w") as f:
            f.write('[build]\nrustc-wrapper = "/bin/false"\n')
        _save(rig)
        rig.wait_probe("Procedures.servers.statusFor('rust', %s).state" % _js(main), "held", 10)
        rig.wait_probe(LINE + ".shown", True, 10)
    finally:
        if os.path.exists(stray):
            os.remove(stray)
        _close_all(rig)
        _untrust_all(rig)


def check_home_and_root_owned_folders_do_not_hold(rig):
    srv_mark, _ = _setup(rig)
    cargo = os.path.join(rig.home, ".cargo", "config.toml")
    os.makedirs(os.path.dirname(cargo), exist_ok=True)
    with open(cargo, "w") as f:
        f.write("[build]\n")
    top = _trusted_crate(rig, "homecase", srv_mark)
    try:
        assert rig.probe("%s.strayAbove(%s)" % (NATIVE, _js(os.path.realpath(top)))) == []
        rig.ipc("editor", "open", top)
        rig.wait_probe(PANE + " !== null && Procedures.windowOpen", True, 10)
        _open(rig, os.path.join(top, "src", "main.rs"))
        rig.wait_for(lambda: _ran(srv_mark) == [os.path.realpath(top)], 10, what="the server, home's own config not counting")
        # a folder only root can write to: a store path holding a flake.nix
        found = None
        for name in os.listdir("/nix/store") if os.path.isdir("/nix/store") else []:
            p = os.path.join("/nix/store", name)
            if not name.endswith("-source") or not os.path.isfile(os.path.join(p, "flake.nix")):
                continue
            subs = [d for d in os.listdir(p) if os.path.isdir(os.path.join(p, d)) and not os.path.islink(os.path.join(p, d))]
            st = os.stat(p)
            if subs and st.st_uid == 0 and not st.st_mode & 0o022:
                found = os.path.join(p, subs[0])
                break
        assert found, "no root-owned store path holding a flake.nix to look under"
        assert rig.probe("%s.strayAbove(%s)" % (NATIVE, _js(found))) == [], found
    finally:
        os.remove(cargo)
        _close_all(rig)
        _untrust_all(rig)


def check_catch_all_folders_are_never_trusted(rig):
    _setup(rig)
    shared = os.path.join(rig.home, "trust", "shared")
    os.makedirs(shared, exist_ok=True)
    os.chmod(shared, 0o777)
    above_home = os.path.dirname(os.path.realpath(rig.home))
    # (in the rig home is under /tmp, so /tmp is refused as a folder home
    # is in before it is as one anyone may write to: either will do)
    lone = os.path.join(shared, "lone.rs")
    with open(lone, "w") as f:
        f.write("fn lone() {}\n")
    ok = _crate(rig, "trust", "kept")
    try:
        for folder, why in (("/tmp", None), (shared, "shared"), (above_home, "above-home"), ("/", "root"), (rig.home, "home")):
            got = rig.probe("%s.whyNot(%s)" % (NATIVE, _js(folder)))
            assert got == why if why else got in ("shared", "above-home"), (folder, got)
            assert rig.probe("EditorTrust.trust(%s)" % _js(folder)) is False, folder
        rig.ipc("editor", "open", lone)
        rig.wait_probe("(%s?.doc.path ?? '') === %s" % (BUF, _js(lone)), True, 10)
        _held_line(rig, os.path.realpath(shared))
        assert rig.probe(LINE + ".info.offer") is False
        assert rig.spot("text", "TRUST FOLDER", top=PANE) is None, "TRUST offered for a folder anyone can write to"
        assert "anyone can write to" in rig.probe(LINE + ".place")
        # a file naming them (and a bare path, one with no inode and one
        # with no birth time) is taken without them
        ino = lambda p: str(os.stat(p).st_ino)
        born = lambda p: rig.probe("%s.bornOf(%s)" % (NATIVE, _js(os.path.realpath(p))))
        rig.write_state("editortrust.json", {"folders": [
            {"path": "/tmp", "inode": ino("/tmp"), "born": born("/tmp")}, {"path": shared, "inode": ino(shared), "born": born(shared)},
            {"path": above_home, "inode": ino(above_home), "born": born(above_home)}, os.path.realpath(ok),
            {"path": os.path.realpath(ok)}, {"path": os.path.realpath(ok), "inode": ino(ok)},
            {"path": os.path.realpath(ok), "inode": ino(ok), "born": born(ok)}]})
        rig.wait_probe("EditorTrust.folders.map(f => f.path)", [os.path.realpath(ok)], 5)
        rig.wait_probe("%s.folders.length" % NATIVE, 1, 5)
    finally:
        os.remove(lone)
        _close_all(rig)
        _untrust_all(rig)


def check_a_folder_made_again_is_held_again(rig):
    import shutil
    srv_mark, _ = _setup(rig)
    top = _trusted_crate(rig, "again", srv_mark)
    main = os.path.join(top, "src", "main.rs")
    assert rig.probe("Procedures.servers.statusFor('rust', %s).state" % _js(main)) != "held"
    shutil.rmtree(top)
    # (made again at once, as an archive unpacked again would be: the
    # filesystem commonly gives it the inode the old one had, and only
    # its birth time tells them apart)
    os.mkdir(top)
    _crate(rig, "trust", "again", "proj")
    try:
        assert rig.probe("Procedures.servers.statusFor('rust', %s).state" % _js(main)) == "held"
        rig.ipc("editor", "open", top)
        rig.wait_probe(PANE + " !== null && Procedures.windowOpen", True, 10)
        _open(rig, main)
        _held_line(rig, top)
        rig.settle(1.0)
        assert _ran(srv_mark) == []
        # (the entry stays: the folder may come back)
        assert _paths(rig) == [os.path.realpath(top)]
    finally:
        _close_all(rig)
        _untrust_all(rig)


def check_formatter_gets_the_real_path_through_a_link(rig):
    srv_mark, fmt_mark = _setup(rig)
    fmt = "%s %s {file} {dir}" % (os.path.join(rig.dir, "stand-ins", "stand-in-format"), fmt_mark)
    rig.write_config({"editor": {"lsp": False, "formatters": {"rust": fmt}}})
    rig.wait_probe("Config.editor.formatters.rust ?? ''", fmt, 10)
    top = _trusted_crate(rig, "fmtlink", srv_mark)
    real = os.path.realpath(os.path.join(top, "src", "main.rs"))
    outside = os.path.join(rig.home, "trust", "fmtlink-out")
    os.makedirs(outside, exist_ok=True)
    link = os.path.join(outside, "main.rs")
    if not os.path.lexists(link):
        os.symlink(real, link)
    try:
        rig.ipc("editor", "open", top)
        rig.wait_probe(PANE + " !== null && Procedures.windowOpen", True, 10)
        _open(rig, link)
        _save(rig)
        want = "%s %s %s" % (os.path.dirname(real), real, os.path.dirname(real))
        rig.wait_for(lambda: _ran(fmt_mark) == [want], 10, what="the formatter with the real path: %s" % _ran(fmt_mark))
    finally:
        _close_all(rig)
        _untrust_all(rig)
        rig.write_config({"editor": {"lsp": True}})
