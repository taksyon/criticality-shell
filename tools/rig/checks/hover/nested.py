#!/usr/bin/env python3
# tools/rig/checks/hover/nested.py
"""A stand-in for clangd, for the cards over the editor's hover card
(check_editor_hover.py): a project of two files, where each name is declared,
and what the server says of it.

    nested.py LOG

As clangd does, it answers only for a file that is open on it. Each thing it
is told or asked is a line in LOG: "open FILE", "close FILE", "again FILE"
(opened twice: a client's fault), "where FILE:LINE WORD" and
"what FILE:LINE WORD". What LOG.int holds is done when it is asked about
`int`: "hold" (no answer ever) or "die" (none, and it ends a while after).
"""

import json
import os
import re
import sys
import time
from urllib.parse import unquote

MAIN = """#include "core.h"

int main()
{
    Core core;
    make(core, 2);
    mix(1, 2);
}
"""
HEADER = """// Core and Pump are only words here
struct Pump {
    int rods;
};
namespace old {
struct Core { int bars; };
}
struct Core {
    Pump pump;
};
/* a Core gives a Pump */
Pump make(const Core &core, int many);
void mix(one::Kind a, two::Kind b);
struct Rod { int length; };
"""
FILES = {"main.cpp": MAIN, "core.h": HEADER}
# where a name is declared: the line of core.h that begins so
DECLARED = {"make": "Pump make", "mix": "void mix", "Core": "struct Core {\n", "Pump": "struct Pump"}
SAID = {
    "make": "### function `make`\n\nprovided by `\"core.h\"`\n\n---\n→ `Pump`\n\nParameters:\n\n- `const Core & core`\n- `int many`\n\n"
            "Takes the pump out, or `nullptr`; a `Rod` stays, `for` long.\n\n---\n```cpp\n// In shop\nPump make(const Core &core, int many)\n```",
    "mix": "### function `mix`\n\n---\n→ `void`\n\n---\n```cpp\nvoid mix(Kind, Kind)\n```",
    "Core": "### struct `Core`\n\n---\nWhat the rods go in.\n\n---\n```cpp\nstruct Core {\n  Pump pump;\n}\n```",
    "Pump": "### struct `Pump`\n\n---\nMoves the water.\n\n---\n```cpp\nstruct Pump {\n  int rods;\n}\n```",
    "Kind": "### enum `Kind`\n\n---\n```cpp\nenum class Kind\n```",
    "Rod": "### struct `Rod`\n\n---\n```cpp\nstruct Rod {}\n```",
}


def line_of(name):
    """The line of core.h a name is declared on, from 0."""
    return HEADER.count("\n", 0, HEADER.index(DECLARED[name]))


def main():
    inp, out = sys.stdin.buffer, sys.stdout.buffer
    docs = {}

    def send(msg):
        body = json.dumps(dict({"jsonrpc": "2.0"}, **msg)).encode()
        out.write(b"Content-Length: %d\r\n\r\n" % len(body) + body)
        out.flush()

    def log(what):
        with open(sys.argv[1], "a") as f:
            f.write(what + "\n")

    while True:
        length = None
        while True:
            line = inp.readline()
            if not line:
                return
            if not line.strip():
                break
            if line.lower().startswith(b"content-length:"):
                length = int(line.split(b":")[1])
        msg = json.loads(inp.read(length))
        method, params = msg.get("method"), msg.get("params") or {}
        uri = (params.get("textDocument") or {}).get("uri", "")
        name = os.path.basename(unquote(uri))
        if method == "initialize":
            send({"id": msg["id"], "result": {"capabilities": {"textDocumentSync": 1, "hoverProvider": True, "definitionProvider": True}, "serverInfo": {"name": "clangd"}}})
        elif method == "textDocument/didOpen":
            log(("again " if uri in docs else "open ") + name)
            docs[uri] = params["textDocument"]["text"]
        elif method == "textDocument/didClose":
            log("close " + name)
            docs.pop(uri, None)
        elif method in ("textDocument/hover", "textDocument/definition"):
            at = params["position"]
            text = docs.get(uri, "").split("\n")
            row = text[at["line"]] if at["line"] < len(text) else ""
            word = next((m.group() for m in re.finditer(r"\w+", row) if m.start() <= at["character"] <= m.end()), "")
            hover = method.endswith("hover")
            log("%s %s:%d %s" % ("what" if hover else "where", name, at["line"], word))
            result = None
            if hover and word == "int" and os.path.exists(sys.argv[1] + ".int"):
                with open(sys.argv[1] + ".int") as f:
                    if f.read() == "die":
                        time.sleep(1.5)
                        os._exit(3)
                continue
            if hover and word in SAID:
                result = {"contents": {"kind": "markdown", "value": SAID[word]}}
            elif not hover and word in DECLARED:
                n = line_of(word)
                start = HEADER.split("\n")[n].index(word)
                there = os.path.join(os.path.dirname(uri), "core.h")
                result = [{"uri": there, "range": {"start": {"line": n, "character": start}, "end": {"line": n, "character": start + len(word)}}}]
            send({"id": msg["id"], "result": result})
        elif method == "shutdown":
            send({"id": msg["id"], "result": None})
        elif method == "exit":
            return


if __name__ == "__main__":
    main()
