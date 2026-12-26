#!/usr/bin/env python3
# tools/rig/checks/hover/server.py
"""A stand-in language server for check_editor_hover.py: it gives back what
the real one said of each word (answers.json, recorded by record.py).

    server.py LANGUAGE LOG [--slow SECONDS] [--busy SECONDS] [--hold SECONDS]

--slow: that long before it answers initialize (jdtls's start). --busy:
that long after it, it says it is reading the project and answers null, as
rust-analyzer does. --hold: that long before each hover is answered, with
the rest going on meanwhile. Each hover it is asked is a line in LOG: the word and
the answer's kind ("said", "null").
"""

import argparse
import json
import os
import sys
import threading
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import record  # noqa: E402

args = argparse.ArgumentParser()
args.add_argument("lang")
args.add_argument("log")
args.add_argument("--slow", type=float, default=0)
args.add_argument("--busy", type=float, default=0)
args.add_argument("--hold", type=float, default=0)
args = args.parse_args()

with open(record.ANSWERS) as f:
    known = json.load(f)[args.lang]
sample = record.SAMPLES[args.lang][1]
# where each word asked about is in the sample
places = {}
for name in known["words"]:
    at = record.place(sample, name)
    places[name] = (sample.count("\n", 0, at), at - (sample.rfind("\n", 0, at) + 1), len(name.partition("@")[0]))

inp, out = sys.stdin.buffer, sys.stdout.buffer
lock = threading.Lock()


def send(msg):
    body = json.dumps(dict({"jsonrpc": "2.0"}, **msg)).encode()
    with lock:
        out.write(b"Content-Length: %d\r\n\r\n" % len(body) + body)
        out.flush()


def progress(kind, **more):
    send({"method": "$/progress", "params": {"token": "reading", "value": dict({"kind": kind}, **more)}})


ready = None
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
        time.sleep(args.slow)
        ready = time.time() + args.busy
        name = known["server"].split()[0]
        send({"id": msg["id"], "result": {"capabilities": {"textDocumentSync": 1, "hoverProvider": True}, "serverInfo": {"name": name}}})
        if args.busy:
            progress("begin", title="Indexing", percentage=40)
            threading.Timer(args.busy, progress, ["end"]).start()
    elif method == "textDocument/hover":
        p = msg["params"]["position"]
        result, asked = None, "%d:%d" % (p["line"], p["character"])
        for name, (line_, start, size) in places.items():
            if p["line"] == line_ and start <= p["character"] <= start + size:
                result, asked = known["words"][name], name
        if time.time() < ready:
            result = None
        with open(args.log, "a") as f:
            f.write("%s %s\n" % (asked, "said" if result else "null"))
        answer = {"id": msg["id"], "result": result}
        if args.hold:
            held = threading.Timer(args.hold, send, [answer])
            held.daemon = True
            held.start()
        else:
            send(answer)
    elif method == "shutdown":
        send({"id": msg["id"], "result": None})
    elif method == "exit":
        sys.exit(0)
