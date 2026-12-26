# hypr/tests/watch.py
"""watch.py boxes|screen|film OUT: until /tmp/q/stop is there.

boxes   every change of any window's box as Hyprland has it, a line of JSON
        for each: [time, {address: {title, pid, at, size, ...}}]
screen  the screen over and over (grim): a line for each picture that is
        neither as the first one (OUT.png) nor as the last, with when it was
        taken, how many px differ from the first and where; each kind of
        difference is kept as OUT.N.png
film    the screen over and over, for a shell whose bar and clock may change:
        how each window's part of the first picture looks in each later one, a
        line for each: [time, picture, {title: share of its px that differ}].
        (The boxes are the first picture's, less the border; a part another
        window is over counts for that one alone.) A picture that is new is
        kept, as OUT.N.png.
"""
import glob
import json
import os
import socket
import subprocess
import sys
import time

what, out = sys.argv[1:]


def ask(cmd):
    s = socket.socket(socket.AF_UNIX)
    s.connect(glob.glob("/tmp/hypr/*/.socket.sock")[0])
    s.sendall(cmd)
    b = b""
    while d := s.recv(65536):
        b += d
    return b


def boxes(f):
    last = None
    while not os.path.exists("/tmp/q/stop"):
        now = {
            c["address"]: {k: c[k] for k in ("title", "pid", "at", "size", "floating", "pinned", "fullscreen", "hidden")}
            | {"grouped": len(c["grouped"]), "workspace": c["workspace"]["name"]}
            for c in json.loads(ask(b"j/clients"))
            if c["mapped"]
        }
        if now != last:
            f.write(json.dumps([round(time.time(), 3), now]) + "\n")
            f.flush()
            last = now
        time.sleep(0.003)


def screen(f):
    import io

    import numpy as np
    from PIL import Image

    def diff(a, b):
        d = np.abs(a.astype(np.int16) - b).max(axis=2)
        ys, xs = np.nonzero(d > 5)
        # (the blur is never quite the same twice)
        if len(ys) < 5:
            return None
        return int(len(ys)), int(d.max()), [int(xs.min()), int(ys.min()), int(xs.max()), int(ys.max())]

    first, a, kinds, rows, n = None, None, {}, [], 0
    while not os.path.exists("/tmp/q/stop"):
        t = round(time.time(), 3)
        raw = subprocess.run(["grim", "-t", "ppm", "-"], capture_output=True).stdout
        if not raw:
            continue
        n += 1
        a = np.asarray(Image.open(io.BytesIO(raw)))
        if first is None:
            first = a
            continue
        if d := diff(a, first):
            kinds.setdefault(str(d), a)
            rows.append([t, round(time.time(), 3), d])
    Image.fromarray(first).save(f"{out}.png")
    # what is there in the end is as good as what was there at first
    fine = {k for k, p in kinds.items() if not diff(p, a)}
    for i, k in enumerate(k for k in kinds if k not in fine):
        if i < 12:
            Image.fromarray(kinds[k]).save(f"{out}.{i}.png")
        kinds[k] = f"{out}.{i}.png"
    for t0, t1, d in rows:
        if str(d) not in fine:
            f.write(json.dumps({"t": t0, "to": t1, "px": d[0], "max": d[1], "box": d[2], "png": kinds[str(d)]}) + "\n")
    f.write(json.dumps({"pictures": n, "end": diff(a, first)}) + "\n")


def film(f):
    import io

    import numpy as np
    from PIL import Image

    def take():
        raw = subprocess.run(["grim", "-t", "ppm", "-"], capture_output=True).stdout
        return np.asarray(Image.open(io.BytesIO(raw))).astype(np.int16) if raw else None

    scale = json.loads(ask(b"j/monitors"))[0]["scale"]
    shown = {m["activeWorkspace"]["id"] for m in json.loads(ask(b"j/monitors"))}
    on = [c for c in json.loads(ask(b"j/clients")) if c["mapped"] and not c["hidden"] and (c["workspace"]["id"] in shown or c["pinned"])]
    first = take()
    owner = np.zeros(first.shape[:2], np.int16)
    # (tiles first, then the floating ones from the lowest up)
    on.sort(key=lambda c: c["floating"])
    for i, c in enumerate(on, 1):
        x, y, w, h = (round(v * scale) for v in c["at"] + c["size"])
        owner[max(0, y - 2) : y + h + 2, max(0, x - 2) : x + w + 2] = -1
        owner[max(0, y + 2) : y + h - 2, max(0, x + 2) : x + w - 2] = i
    Image.fromarray(first.astype(np.uint8)).save(f"{out}.0.png")
    kept, n, last = 0, 0, first
    while not os.path.exists("/tmp/q/stop"):
        t = round(time.time(), 3)
        now = take()
        if now is None:
            continue
        n += 1
        off = np.abs(now - first).max(axis=2) > 24
        part = {c["title"]: round(float(off[owner == i].mean()), 4) for i, c in enumerate(on, 1) if (owner == i).any()}
        name = None
        if (np.abs(now - last).max(axis=2) > 24).mean() > 0.002 and kept < 40:
            kept += 1
            name = f"{out}.{kept}.png"
            Image.fromarray(now.astype(np.uint8)).save(name)
            last = now
        f.write(json.dumps([t, name, part]) + "\n")
        f.flush()
        time.sleep(0.05)


with open(out, "w") as f:
    {"boxes": boxes, "screen": screen, "film": film}[what](f)
