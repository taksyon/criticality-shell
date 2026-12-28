# tools/rig/checks/check_editor_definition.py
"""The editor's way to a definition (EditorPane.jump, showPlaces,
noDefinition): F12, Ctrl+click and the text menu's row go where the language
server says, Alt+Left comes back; several places give a list to pick from; a
file outside a trusted folder opens and starts nothing; and with no server
to ask, the message says what is in the way"""

import json
import os
import sys
import threading
import time

RIG = {"group": "editor-definition", "timeout": 240, "config": {"editor": {"restore": False, "vim": False}}}

PANE = "Procedures.pane"
BUF = PANE + ".buffer"
LIST = PANE + ".places"

# a stand-in language server: a line in a file as it starts (its folder), and
# for a definition the answer given for the line asked about
SERVER = r'''
import json, os, sys
with open(sys.argv[1], "a") as f:
    f.write(os.getcwd() + "\n")
with open(sys.argv[2]) as f:
    answers = json.load(f)
inp, out = sys.stdin.buffer, sys.stdout.buffer
def send(msg):
    body = json.dumps(dict({"jsonrpc": "2.0"}, **msg)).encode()
    out.write(b"Content-Length: %d\r\n\r\n" % len(body) + body)
    out.flush()
while True:
    length = None
    while True:
        line = inp.readline()
        if not line:
            sys.exit(0)
        if not line.strip():
            break
        if line.lower().startswith(b"content-length:"):
            length = int(line.split(b":")[1])
    msg = json.loads(inp.read(length))
    method = msg.get("method")
    if method == "initialize":
        send({"id": msg["id"], "result": {"capabilities": {"textDocumentSync": 1, "definitionProvider": True}, "serverInfo": {"name": "stand-in"}}})
    elif method == "textDocument/definition":
        send({"id": msg["id"], "result": answers.get(str(msg["params"]["position"]["line"]))})
    elif method == "exit":
        sys.exit(0)
    elif "id" in msg:
        send({"id": msg["id"], "result": None})
'''

MAIN = "fn main() {\n    one();\n    several();\n    outside();\n    nothing();\n}\n"
LIB = "// lib\n\npub fn one() {}\n    pub fn several() {}\nimpl A { fn several(&self) {} }\n"


def _js(v):
    return json.dumps(v)


def _write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        f.write(text)
    return path


def _at(line, column):
    return {"start": {"line": line, "character": column}, "end": {"line": line, "character": column + 3}}


def _setup(rig, trust=True):
    """A trusted crate, another one that is not, main.rs open: the paths,
    and the file the server leaves its folder in."""
    top = os.path.join(rig.home, "defs", "crate")
    other = os.path.join(rig.home, "elsewhere", "dep")
    main = _write(os.path.join(top, "src", "main.rs"), MAIN)
    lib = _write(os.path.join(top, "src", "lib.rs"), LIB)
    dep = _write(os.path.join(other, "src", "dep.rs"), "\n// dep\npub fn outside() {}\n")
    for t in (top, other):
        _write(os.path.join(t, "Cargo.toml"), '[package]\nname = "x"\n')
    uri = lambda p: "file://" + p
    link = lambda p, l, c: {"targetUri": uri(p), "targetRange": _at(max(0, l - 1), 0), "targetSelectionRange": _at(l, c)}
    answers = {
        1: {"uri": uri(lib), "range": _at(2, 7)},
        # the same line twice, and a file that is gone
        2: [link(lib, 3, 11), link(lib, 3, 11), link(lib, 4, 12), link(dep, 2, 7), link(os.path.join(top, "gone.rs"), 1, 0)],
        3: [{"uri": uri(dep), "range": _at(2, 7)}],
        4: None,
    }
    folder = os.path.join(rig.dir, "definitions")
    script = _write(os.path.join(folder, "server.py"), SERVER)
    table = _write(os.path.join(folder, "answers.json"), json.dumps(answers))
    log = _write(os.path.join(folder, "log"), "")
    command = "%s %s %s %s" % (sys.executable, script, log, table)
    rig.write_state("editortrust.json", {"folders": []})
    rig.wait_probe("EditorTrust.folders.length", 0, 5)
    rig.write_config({"editor": {"lsp": True, "servers": {"rust": command}, "formatters": {"rust": ""}}})
    rig.wait_probe("Config.editor.servers.rust ?? ''", command, 10)
    if trust:
        assert rig.probe("EditorTrust.trust(%s)" % _js(top)) is True
    rig.ipc("editor", "open", main)
    rig.wait_probe("(%s?.path ?? '') === %s && Procedures.windowOpen" % (BUF, _js(main)), True, 15)
    if trust:
        rig.wait_probe(BUF + ".assist.connected", True, 15)
    return main, lib, dep, top, log


def _close(rig):
    for _ in range(6):
        if rig.probe("%s === null || %s.buffers.length === 0" % (PANE, PANE)):
            break
        rig.probe("%s.closeBuffer(0, true)" % PANE)
    rig.probe("Procedures.servers.restart('rust')")
    rig.ipc("editor", "close")


def _here(rig):
    return rig.probe("(b => [b.path, b.doc.lineColumn(b.edit.cursorPosition).line, b.doc.lineColumn(b.edit.cursorPosition).column])(%s)" % BUF)


def _wait_here(rig, path, line, column=None):
    rig.wait_for(lambda: (lambda h: h[0] == path and h[1] == line and column in (None, h[2]))(_here(rig)), 8, what="%s at line %d" % (os.path.basename(path), line + 1))


def _put(rig, line, column=6):
    rig.probe("(%s.focusText(), %s.edit.cursorPosition = %s.doc.positionOf(%d, %d), true)" % (BUF, BUF, BUF, line, column))
    rig.settle(0.2)


def _point(rig, line, column):
    """The screen point over a character of the text."""
    x, y = rig.probe("(b => { const r = b.edit.positionToRectangle(b.doc.positionOf(%d, %d)); const p = b.edit.mapToItem(null, r.x + 2, r.y + r.height / 2); return [p.x, p.y]; })(%s)" % (line, column, BUF))
    rect = rig.wait_for(lambda: next((w["rect"] for w in rig.windows() if w["title"].startswith("Procedures")), None), 5, what="the editor's window")
    return rect[0] + round(x), rect[1] + round(y)


def check_to_the_definition_and_back(rig):
    """F12 on a name opens the file it is defined in at its place, Alt+Left
    comes back to the call and Alt+Right goes there again; Ctrl+click does
    as F12, from where the pointer is; so do the menu's rows."""
    main, lib, _dep, _top, _log = _setup(rig)
    try:
        rig.settle(0.8)
        # (the window has the keyboard after a click in it)
        rig.click(*_point(rig, 1, 6))
        _put(rig, 1)
        rig.key("F12")
        _wait_here(rig, lib, 2, 7)
        rig.key("alt+Left")
        _wait_here(rig, main, 1, 6)
        rig.key("alt+Right")
        _wait_here(rig, lib, 2)
        rig.key("alt+Left")
        _wait_here(rig, main, 1)
        # a jump from here is a new way: nothing is ahead any more
        rig.key("F12")
        _wait_here(rig, lib, 2, 7)
        assert rig.probe(PANE + ".future.length") == 0, "a way gone back from is still ahead"
        rig.key("alt+Left")
        _wait_here(rig, main, 1)

        _put(rig, 4)
        held = threading.Thread(target=rig._wtype, args=(["-M", "ctrl", "-s", "1500", "-m", "ctrl"],))
        held.start()
        time.sleep(0.6)
        rig.click(*_point(rig, 1, 5))
        held.join()
        _wait_here(rig, lib, 2, 7)
        rig.key("alt+Left")
        _wait_here(rig, main, 1, 5)

        rows = "(m => { const out = []; for (let i = 0; i < m.count; i++) { const it = m.itemAt(i); if (it?.text) out.push([it.text, it.enabled]); } return out; })(%s.textMenu)" % PANE
        rig.click(*_point(rig, 1, 6), button="right")
        rig.wait_probe(PANE + ".textMenu.visible", True, 3)
        got = dict(rig.probe(rows))
        assert got.get("Go to the definition") is True, got
        assert "Back" in got, got
        rig.key("Escape")
        rig.wait_probe(PANE + ".textMenu.visible", False, 3)
        rig.probe("%s.textDo(%s, 'definition')" % (PANE, BUF))
        _wait_here(rig, lib, 2, 7)
        assert dict(rig.probe(rows)).get("Back") is True
    finally:
        _close(rig)


def check_several_definitions_give_a_list(rig):
    """A name defined in several places: a list under it, each place once
    and with its line, no file that is gone; Escape puts it away, another
    key does too and is typed, Down and Enter go to the second, a click to
    the one clicked."""
    main, lib, dep, _top, _log = _setup(rig)
    try:
        rig.settle(0.8)
        rig.click(*_point(rig, 2, 6))
        _put(rig, 2)
        rig.key("F12")
        rig.wait_probe(LIST + ".visible", True, 5)
        rig.settle(0.3)
        rig.shot("places")
        got = rig.probe(LIST + ".items.map(i => [i.label, i.detail])")
        assert got == [
            ["src/lib.rs:4", "pub fn several() {}"],
            ["src/lib.rs:5", "impl A { fn several(&self) {} }"],
            ["~/elsewhere/dep/src/dep.rs:3", "pub fn outside() {}"],
        ], got
        assert _here(rig) == [main, 2, 6], "it went somewhere before one was picked"
        rig.key("Escape")
        rig.wait_probe(LIST + ".visible", False, 3)
        assert rig.probe("Procedures.windowOpen") is True

        rig.key("F12")
        rig.wait_probe(LIST + ".visible", True, 5)
        # (a key that does nothing here, as a lock key or a media key)
        rig.key("F24")
        rig.settle(0.2)
        assert rig.probe(LIST + ".visible") is True, "a key that does nothing put the list away"
        rig.key("x")
        rig.wait_probe(LIST + ".visible", False, 3)
        assert rig.probe(BUF + ".edit.text").split("\n")[2] == "    sexveral();", rig.probe(BUF + ".edit.text")
        rig.key("BackSpace")

        rig.key("F12")
        rig.wait_probe(LIST + ".visible", True, 5)
        rig.key("Down", "Return")
        _wait_here(rig, lib, 4, 12)
        assert rig.probe(BUF + ".edit.text") == LIB, "Enter went into the text"
        rig.key("alt+Left")
        _wait_here(rig, main, 2, 6)

        rig.key("F12")
        rig.wait_probe(LIST + ".visible", True, 5)
        rig.settle(0.3)
        x, y = rig.probe("(l => { const p = l.mapToItem(null, l.width / 2, l.rowHeight * 2.5); return [p.x, p.y]; })(%s)" % LIST)
        rect = next(w["rect"] for w in rig.windows() if w["title"].startswith("Procedures"))
        rig.click(rect[0] + round(x), rect[1] + round(y))
        _wait_here(rig, dep, 2, 7)
        assert rig.probe(LIST + ".visible") is False
    finally:
        _close(rig)


def check_with_the_vim_keys(rig):
    """With the Vim keys on: F12 and gd go to the definition, the list's
    keys are the list's and not Vim's, and Ctrl+O comes back."""
    main, lib, _dep, _top, _log = _setup(rig)
    try:
        rig.write_config({"editor": {"vim": True}})
        rig.wait_probe(BUF + ".vim !== null", True, 10)
        rig.settle(0.5)
        rig.click(*_point(rig, 1, 6))
        _put(rig, 1)
        rig.key("F12")
        _wait_here(rig, lib, 2, 7)
        rig.key("ctrl+o")
        _wait_here(rig, main, 1)
        rig.key("j")
        _wait_here(rig, main, 2)
        rig.key("g", "d")
        rig.wait_probe(LIST + ".visible", True, 5)
        rig.key("Down", "Return")
        _wait_here(rig, lib, 4, 12)
    finally:
        _close(rig)
        rig.write_config({"editor": {"vim": False}})


def check_outside_the_trusted_folder(rig):
    """A definition in a folder nobody trusted: the file opens at its place,
    the line over it says its server is held, and no server is started
    there."""
    main, _lib, dep, top, log = _setup(rig)
    try:
        rig.settle(0.8)
        rig.click(*_point(rig, 3, 6))
        _put(rig, 3)
        rig.key("F12")
        _wait_here(rig, dep, 2, 7)
        rig.settle(1.5)
        with open(log) as f:
            assert f.read().split() == [top], "a server was started for a file outside the trusted folder"
        assert rig.probe(BUF + ".assist.client") is None
        assert rig.probe("EditorTrust.folders.map(f => f.path)") == [os.path.realpath(top)]
        rig.wait_probe(PANE + ".trustLine.shown", True, 5)
        # and from there: what is in the way
        rig.probe("(Toasts.toasts = [])")
        rig.key("F12")
        rig.wait_probe("Toasts.toasts.map(t => t.message).join()", lambda m: "isn't trusted" in m, 5)
        rig.key("alt+Left")
        _wait_here(rig, main, 3, 6)
    finally:
        _close(rig)


def check_it_says_why_there_is_none(rig):
    """The message when nothing is found: nothing there, no server
    installed, servers off."""
    _setup(rig)
    try:
        said = "Toasts.toasts.map(t => t.message).join()"
        ask = "(Toasts.toasts = [], %s.assist.definition(%s.doc.positionOf(4, 6)), true)" % (BUF, BUF)
        rig.probe(ask)
        rig.wait_probe(said, "No definition found there", 5)
        rig.write_config({"editor": {"servers": {"rust": "no-such-server-here"}}})
        rig.wait_probe("Procedures.servers.statusFor('rust', %s.path).state" % BUF, "missing", 10)
        rig.probe(ask)
        rig.wait_probe(said, "no-such-server-here would know, but isn't installed", 5)
        rig.write_config({"editor": {"lsp": False}})
        rig.wait_probe("Config.editor.lsp", False, 10)
        rig.probe(ask)
        rig.wait_probe(said, lambda m: "they are off" in m, 5)
    finally:
        _close(rig)
        rig.write_config({"editor": {"lsp": True}})
