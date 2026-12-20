#!/usr/bin/env python3
# tools/fake-hyprland.py
"""A stand-in for Hyprland's IPC, for previewing the bar without Hyprland.

It serves the two sockets Quickshell's Hyprland module talks to
($XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/.socket.sock for
requests, .socket2.sock for events) with a small, scripted desktop:
monitors, workspaces and windows. Dispatches the bar sends (switch
workspace, toggle a special workspace) are applied and announced as events,
so clicking and scrolling the workspace column works.

    HYPRLAND_INSTANCE_SIGNATURE=fake ./fake-hyprland.py serve &
    HYPRLAND_INSTANCE_SIGNATURE=fake qs -p .

Drive it from another shell:

    ./fake-hyprland.py ctl workspace 3
    ./fake-hyprland.py ctl special scratch      (or: special off)
    ./fake-hyprland.py ctl urgent 4
    ./fake-hyprland.py ctl title "new title"
    ./fake-hyprland.py ctl fullscreen 1
    ./fake-hyprland.py ctl submap MODE     (reset: no submap)

It also answers `hyprctl`-style requests: symlink this file as `hyprctl` and
`hyprctl devices -j` prints the fake keyboard.

Only the standard library; Linux only (Unix sockets).
"""

import json
import os
import socket
import sys
import threading

SIG = os.environ.get("HYPRLAND_INSTANCE_SIGNATURE", "fake")
RUNTIME = os.environ.get("XDG_RUNTIME_DIR", "/tmp")
DIR = os.path.join(RUNTIME, "hypr", SIG)
REQ = os.path.join(DIR, ".socket.sock")
EVT = os.path.join(DIR, ".socket2.sock")
CTL = os.path.join(DIR, ".fake-ctl.sock")
MON = "HEADLESS-1"


def addr(n):
    return f"0x5a5a0000{n:04x}"


class Desktop:
    def __init__(self):
        self.lock = threading.Lock()
        self.active = 2
        self.special = ""  # e.g. "special:scratch"
        # special workspaces by id; a new name gets the next id down
        self.special_ids = {-99: "special:special", -98: "special:scratch", -97: "special:sysmon"}
        self.fullscreen = False
        self.urgent = set()
        # id -> list of (class, title)
        self.clients = [
            (1, "firefox", "Criticality boot theme · GitHub — Mozilla Firefox", False),
            (2, "foot", "nvim ~/.config/quickshell/criticality/modules/bar/Bar.qml", False),
            (2, "foot", "btop", False),
            (3, "code", "criticality-color-theme.json — Visual Studio Code", False),
            (5, "vesktop", "#reactor-ops — Vesktop", True),
            (-98, "spotify", "Spotify Premium", False),
            (-99, "foot", "scratchpad", False),
            (-97, "foot", "btop", False),
        ]
        self.focus_addr = 1

    # --- JSON views ---------------------------------------------------
    def ws_name(self, wid):
        return self.special_ids.get(wid, str(wid))

    def special_id(self, full):
        for wid, name in self.special_ids.items():
            if name == full:
                return wid
        wid = min(self.special_ids) - 1
        self.special_ids[wid] = full
        return wid

    def workspace_ids(self):
        ids = {c[0] for c in self.clients} | {self.active}
        if self.special:
            ids.add(self.special_id(self.special))
        return sorted(ids, key=lambda i: (i < 0, i))

    def monitors(self):
        sp = {"id": self.special_id(self.special), "name": self.special} if self.special else {"id": 0, "name": ""}
        return [{
            "id": 0, "name": MON, "description": "Fake Headless Output", "make": "fake",
            "model": "headless", "serial": "", "width": 2000, "height": 1250,
            "refreshRate": 60.0, "x": 0, "y": 0,
            "activeWorkspace": {"id": self.active, "name": self.ws_name(self.active)},
            "specialWorkspace": sp, "reserved": [0, 0, 0, 0], "scale": 1.0,
            "transform": 0, "focused": True, "dpmsStatus": True, "vrr": False,
            "disabled": False,
        }]

    def workspaces(self):
        out = []
        for wid in self.workspace_ids():
            wins = [c for c in self.clients if c[0] == wid]
            out.append({
                "id": wid, "name": self.ws_name(wid), "monitor": MON, "monitorID": 0,
                "windows": len(wins),
                "hasfullscreen": self.fullscreen and wid == self.active,
                "lastwindow": addr(1), "lastwindowtitle": wins[0][2] if wins else "",
                "ispersistent": False,
            })
        return out

    def clients_json(self):
        out = []
        for i, (wid, cls, title, xw) in enumerate(self.clients, 1):
            out.append({
                "address": addr(i), "mapped": True, "hidden": False,
                "at": [60, 20], "size": [1200, 800],
                "workspace": {"id": wid, "name": self.ws_name(wid)},
                "floating": False, "pseudo": False, "monitor": 0,
                "class": cls, "title": title, "initialClass": cls, "initialTitle": title,
                "pid": 4000 + i, "xwayland": xw, "pinned": False,
                "fullscreen": 2 if (self.fullscreen and wid == self.active) else 0,
                "fullscreenClient": 0, "grouped": [], "tags": [], "swallowing": "0x0",
                "focusHistoryID": 0 if i == self.focus_addr else i,
            })
        return out

    def devices(self):
        return {"mice": [], "keyboards": [{
            "address": "0x1", "name": "at-translated-set-2-keyboard", "rules": "",
            "model": "", "layout": "us", "variant": "", "options": "",
            "active_keymap": "English (US)", "capsLock": False, "numLock": False,
            "main": True}], "tablets": [], "touch": [], "switches": []}


D = Desktop()
listeners = []
listeners_lock = threading.Lock()


def emit(*events):
    data = "".join(e + "\n" for e in events).encode()
    with listeners_lock:
        for c in listeners[:]:
            try:
                c.sendall(data)
            except OSError:
                listeners.remove(c)


def focus_first_window(wid):
    for i, c in enumerate(D.clients, 1):
        if c[0] == wid:
            D.focus_addr = i
            emit(f"activewindow>>{c[1]},{c[2]}", f"activewindowv2>>{addr(i)[2:]}")
            return
    D.focus_addr = 0
    emit("activewindow>>,", "activewindowv2>>")


def go_workspace(target):
    ids = D.workspace_ids()
    cur = D.active
    t = str(target).strip().strip('"')
    if t[:1] in "re" and t[1:2] in "+-":
        step = int(t[1:])
        if t[0] == "e":
            pos = [i for i in ids if i > 0]
            n = pos.index(cur) if cur in pos else 0
            new = pos[(n + step) % len(pos)]
        else:
            new = max(1, cur + step)
    elif t.lstrip("-").isdigit():
        new = int(t)
    else:
        return
    if new == cur:
        return
    created = new not in ids
    D.active = new
    if created:
        emit(f"createworkspace>>{new}", f"createworkspacev2>>{new},{new}")
    emit(f"workspace>>{new}", f"workspacev2>>{new},{new}", f"focusedmon>>{MON},{new}")
    focus_first_window(new)


def toggle_special(name):
    name = name.strip().strip('"') or "special"
    full = "special:" + name.replace("special:", "")
    if D.special == full:
        D.special = ""
        emit(f"activespecial>>,{MON}", f"activespecialv2>>,,{MON}")
    else:
        new = full not in D.special_ids.values()
        D.special = full
        wid = D.special_id(full)
        # Hyprland announces a new workspace before showing it
        if new:
            emit(f"createworkspace>>{full}", f"createworkspacev2>>{wid},{full}")
        emit(f"activespecial>>{full},{MON}", f"activespecialv2>>{wid},{full},{MON}")


def dispatch(arg):
    # classic syntax ("workspace 3") and the Lua form ("hl.dsp.focus({ workspace = "3" })")
    if arg.startswith("hl.dsp.focus"):
        import re
        m = re.search(r'workspace\s*=\s*"([^"]*)"', arg)
        if m:
            go_workspace(m.group(1))
        return
    if arg.startswith("hl.dsp.workspace.toggle_special"):
        import re
        m = re.search(r'\("([^"]*)"\)', arg)
        toggle_special(m.group(1) if m else "special")
        return
    if arg.startswith("hl.dsp.submap"):
        import re
        m = re.search(r'\("([^"]*)"\)', arg)
        D.submap = "" if not m or m.group(1) == "reset" else m.group(1)
        emit(f"submap>>{D.submap}")
        return
    cmd, _, rest = arg.partition(" ")
    if cmd == "workspace":
        go_workspace(rest)
    elif cmd == "togglespecialworkspace":
        toggle_special(rest)


def answer(req):
    req = req.strip()
    with D.lock:
        if req.startswith("dispatch "):
            dispatch(req[len("dispatch "):])
            return "ok"
        flags, _, cmd = req.rpartition("/")
        cmd = cmd.strip()
        table = {
            "monitors": D.monitors, "workspaces": D.workspaces, "clients": D.clients_json,
            "devices": D.devices,
            "activeworkspace": lambda: next(w for w in D.workspaces() if w["id"] == D.active),
        }
        if cmd == "submap":
            return (getattr(D, "submap", "") or "default") + "\n"
        if cmd in table:
            return json.dumps(table[cmd]())
        return "unknown request"


def serve_requests():
    s = socket.socket(socket.AF_UNIX)
    s.bind(REQ)
    s.listen(16)
    while True:
        c, _ = s.accept()
        try:
            c.settimeout(2)
            req = c.recv(65536).decode(errors="replace")
            c.sendall(answer(req).encode())
        except OSError:
            pass
        finally:
            c.close()


def serve_events():
    s = socket.socket(socket.AF_UNIX)
    s.bind(EVT)
    s.listen(16)
    while True:
        c, _ = s.accept()
        with listeners_lock:
            listeners.append(c)
        # tell a newcomer which window has focus (Quickshell only learns
        # the active window from events)
        with D.lock:
            if D.focus_addr:
                try:
                    c.sendall(f"activewindowv2>>{addr(D.focus_addr)[2:]}\n".encode())
                except OSError:
                    pass


def serve_control():
    s = socket.socket(socket.AF_UNIX)
    s.bind(CTL)
    s.listen(4)
    while True:
        c, _ = s.accept()
        args = c.recv(4096).decode().split("\0")
        with D.lock:
            what = args[0]
            if what == "workspace":
                go_workspace(args[1])
            elif what == "special":
                if args[1] == "off":
                    if D.special:
                        toggle_special(D.special)
                else:
                    if D.special != "special:" + args[1]:
                        toggle_special(args[1])
            elif what == "urgent":
                wid = int(args[1])
                i = next((i for i, cl in enumerate(D.clients, 1) if cl[0] == wid), None)
                if i:
                    emit(f"urgent>>{addr(i)[2:]}")
            elif what == "title" and D.focus_addr:
                i = D.focus_addr
                wid, cls, _, xw = D.clients[i - 1]
                D.clients[i - 1] = (wid, cls, args[1], xw)
                emit(f"windowtitle>>{addr(i)[2:]}", f"windowtitlev2>>{addr(i)[2:]},{args[1]}")
            elif what == "fullscreen":
                D.fullscreen = args[1] == "1"
                emit(f"fullscreen>>{args[1]}")
            elif what == "submap":
                D.submap = "" if args[1] in ("reset", "default") else args[1]
                emit(f"submap>>{D.submap}")
            elif what == "layout":
                emit(f"activelayout>>at-translated-set-2-keyboard,{args[1]}")
        c.sendall(b"ok")
        c.close()


def main():
    mode = sys.argv[1] if len(sys.argv) > 1 else "serve"
    prog = os.path.basename(sys.argv[0])

    if prog == "hyprctl":
        # minimal hyprctl: "hyprctl devices -j", "hyprctl dispatch workspace 3"
        argv = [a for a in sys.argv[1:] if a != "-j"]
        req = ("j/" if "-j" in sys.argv else "") + " ".join(argv)
        if argv and argv[0] == "dispatch":
            req = " ".join(argv)
        c = socket.socket(socket.AF_UNIX)
        c.connect(REQ)
        c.sendall(req.encode())
        print(c.recv(1 << 20).decode())
        return

    if mode == "ctl":
        c = socket.socket(socket.AF_UNIX)
        c.connect(CTL)
        c.sendall("\0".join(sys.argv[2:]).encode())
        print(c.recv(16).decode())
        return

    os.makedirs(DIR, exist_ok=True)
    for p in (REQ, EVT, CTL):
        if os.path.exists(p):
            os.unlink(p)
    threads = [threading.Thread(target=f, daemon=True) for f in (serve_requests, serve_events, serve_control)]
    for t in threads:
        t.start()
    print(f"fake hyprland on {DIR}", flush=True)
    # the initial focus, once a client has had time to connect
    threading.Timer(1.5, lambda: focus_first_window(D.active)).start()
    threading.Event().wait()


if __name__ == "__main__":
    main()
