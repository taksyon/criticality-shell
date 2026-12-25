# tools/rig/checks/check_editor_hostile.py
"""Files that lie to the editor do not hang or kill the shell:
a link to /dev/null or /dev/zero and a FIFO are refused at once as no plain
file (the FIFO before any open that could block on it), and a project whose
Cargo.toml is a FIFO opens without blocking."""

import json
import os

RIG = {"group": "editor-hostile", "timeout": 120, "config": {"editor": {"restore": False, "vim": False}}}

PANE = "Procedures.pane"
BUF = PANE + ".buffer"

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
