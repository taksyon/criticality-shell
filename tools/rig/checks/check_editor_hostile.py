# tools/rig/checks/check_editor_hostile.py
"""Files and servers that lie to the editor do not hang or kill the shell:
a link to /dev/null or /dev/zero and a FIFO are refused at once as no plain
file (the FIFO before any open that could block on it), a project whose
Cargo.toml is a FIFO opens without blocking, and a language server that
sends a giant Content-Length, or a header that never ends, is stopped with
a logged line while the shell goes on answering."""

import json
import os
import stat
import sys

RIG = {"group": "editor-hostile", "timeout": 120, "config": {"editor": {"restore": False, "vim": False}}}

PANE = "Procedures.pane"
BUF = PANE + ".buffer"

# a stand-in server that breaks the framing at once, as argv[1] says
SERVER = r'''#!%s
import sys, time
out = sys.stdout.buffer
if sys.argv[1] == "giant":
    out.write(b"Content-Length: 9223372036854775800\r\n\r\n{}")
else:
    out.write(b"Content-Length: 2\r\nX-Junk: " + b"a" * (4 * 1024 * 1024))
out.flush()
time.sleep(60)
'''


def _js(v):
    return json.dumps(v)


def _folder(rig, name):
    d = os.path.join(rig.home, "hostile", name)
    os.makedirs(d, exist_ok=True)
    return d


def _editor(rig, folder):
    rig.ipc("editor", "open", folder)
    rig.wait_probe(PANE + " !== null && Procedures.windowOpen", True, 10)


def _alive(rig):
    # (an IPC call has an answer in 30 s or raises: a hung shell fails here)
    assert rig.probe("1 + 1") == 2


def _refused(rig, path):
    rig.ipc("editor", "open", path)
    _alive(rig)
    assert rig.probe("%s.buffers.some(b => b.doc.path === %s)" % (PANE, _js(path))) is False, "%s was opened" % path
    # (the probe has no Criticality import: an object of its own asks)
    asker = 'root.make("import QtQuick\\nimport Criticality\\nQtObject { function r(p) { return CodeFiles.probe(p).reason } }")'
    assert rig.probe("%s.r(%s)" % (asker, _js(path))) == "special"


def check_device_links_are_refused(rig):
    d = _folder(rig, "devices")
    _editor(rig, d)
    mark = rig.mark()
    try:
        # /dev/null first: the old code opened it as an empty file, safely;
        # /dev/zero only once that is refused (read whole, it fills memory)
        for dev in ("/dev/null", "/dev/zero"):
            link = os.path.join(d, os.path.basename(dev) + ".txt")
            if not os.path.lexists(link):
                os.symlink(dev, link)
            _refused(rig, link)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("editor", "close")


def check_fifo_is_refused(rig):
    d = _folder(rig, "fifo")
    fifo = os.path.join(d, "pipe.txt")
    if not os.path.exists(fifo):
        os.mkfifo(fifo)
    link = os.path.join(d, "to-pipe.txt")
    if not os.path.lexists(link):
        os.symlink(fifo, link)
    _editor(rig, d)
    try:
        _refused(rig, fifo)
        _refused(rig, link)
    finally:
        rig.ipc("editor", "close")


def check_fifo_project_file_does_not_block(rig):
    d = _folder(rig, "fifo-crate")
    os.makedirs(os.path.join(d, "src"), exist_ok=True)
    manifest = os.path.join(d, "Cargo.toml")
    if not os.path.exists(manifest):
        os.mkfifo(manifest)
    main = os.path.join(d, "src", "main.rs")
    with open(main, "w") as f:
        f.write("fn main() {}\n")
    _editor(rig, d)
    try:
        rig.ipc("editor", "open", main)
        _alive(rig)
        rig.wait_probe("(%s?.doc.path ?? '') === %s" % (BUF, _js(main)), True, 10)
        # the root is looked for (it reads Cargo.toml for a workspace)
        assert rig.probe("Procedures.servers.rootFor('rust', %s)" % _js(main)) == os.path.realpath(d)
        _alive(rig)
    finally:
        rig.probe("%s.closeBuffer(0, true)" % PANE)
        rig.ipc("editor", "close")


def _server_breaks(rig, mode):
    script = os.path.join(rig.dir, "stand-ins", "framing-server")
    os.makedirs(os.path.dirname(script), exist_ok=True)
    with open(script, "w") as f:
        f.write(SERVER % sys.executable)
    os.chmod(script, os.stat(script).st_mode | stat.S_IXUSR)
    d = _folder(rig, "framing-" + mode)
    with open(os.path.join(d, "Cargo.toml"), "w") as f:
        f.write('[package]\nname = "x"\n')
    main = os.path.join(d, "main.rs")
    with open(main, "w") as f:
        f.write("fn main() {}\n")
    cmd = "%s %s" % (script, mode)
    rig.write_config({"editor": {"lsp": True, "servers": {"rust": cmd}, "formatters": {"rust": ""}}})
    rig.wait_probe("Config.editor.servers.rust ?? ''", cmd, 10)
    # (servers start only in a trusted folder: trusted first, as the user would)
    assert rig.probe("EditorTrust.trust(%s)" % _js(d)) is True
    _editor(rig, d)
    mark = rig.mark()
    try:
        rig.ipc("editor", "open", main)
        rig.wait_probe("(%s?.doc.path ?? '') === %s" % (BUF, _js(main)), True, 10)
        rig.wait_probe("Procedures.servers.statusFor('rust', %s).state" % _js(main), "failed", 15)
        _alive(rig)
        assert any("framing-server" in l and "stopped" in l for l in rig.log(since=mark).split("\n")), "no line logged"
    finally:
        rig.probe("%s.closeBuffer(0, true)" % PANE)
        rig.probe("Procedures.servers.restart('rust')")
        rig.write_config({"editor": {"servers": {}, "formatters": {}}})
        rig.ipc("editor", "close")


def check_giant_content_length_stops_the_server(rig):
    _server_breaks(rig, "giant")


def check_endless_header_stops_the_server(rig):
    _server_breaks(rig, "header")
