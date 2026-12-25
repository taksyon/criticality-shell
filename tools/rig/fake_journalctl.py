# tools/rig/fake_journalctl.py
"""The rig's journalctl: a follow in JSON (`--follow --output=json`, the
journal window's) is answered from journal.jsonl beside this file, which a
check writes and appends to, and is followed as the file grows; every other
call goes on to the real journalctl, which only reads. Each follow is
written to journalctl.log, a JSON line each ({"pid": ..., "args": [...]}),
so a check can tell whether one still runs."""

import json
import os
import sys
import time

HERE = os.path.dirname(os.path.realpath(__file__))
FEED = os.path.join(HERE, "journal.jsonl")


def real(args):
    mine = os.path.realpath(os.path.join(HERE, "bin"))
    for d in os.environ.get("PATH", "").split(":"):
        path = os.path.join(d, "journalctl")
        if d and os.path.realpath(d) != mine and os.access(path, os.X_OK):
            os.execv(path, ["journalctl"] + args)
    return 127


def follow(args):
    with open(os.path.join(HERE, "journalctl.log"), "a") as log:
        log.write(json.dumps({"pid": os.getpid(), "args": args}) + "\n")
    after = next((a.split("=", 1)[1] for a in args if a.startswith("--after-cursor=")), None)
    at = 0
    skipping = after is not None
    while True:
        try:
            with open(FEED, "rb") as f:
                f.seek(at)
                chunk = f.read()
        except OSError:
            chunk = b""
        # whole lines only: a line half written is read next time
        end = chunk.rfind(b"\n") + 1
        for line in chunk[:end].splitlines():
            if skipping:
                # (as the real one: nothing up to the cursor and the
                # cursor's own line)
                try:
                    if json.loads(line).get("__CURSOR") == after:
                        skipping = False
                except ValueError:
                    pass
                continue
            sys.stdout.buffer.write(line + b"\n")
        sys.stdout.flush()
        at += end
        time.sleep(0.1)


def main():
    args = sys.argv[1:]
    if "--follow" in args and "--output=json" in args:
        return follow(args)
    return real(args)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (BrokenPipeError, KeyboardInterrupt):
        sys.exit(0)
