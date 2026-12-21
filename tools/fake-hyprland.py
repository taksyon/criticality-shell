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
    ./fake-hyprland.py ctl client 3 org.quickshell "Shell settings" PID
                                           (a window more; prints its address)
    ./fake-hyprland.py ctl where ADDRESS   (prints the window's workspace)

FAKE_HYPRLAND_LUA=1 makes it a Lua-config Hyprland (0.57+: `status` says so,
and Quickshell's Hyprland.usingLua is true), FAKE_HYPRLAND_LOG=FILE writes
every dispatch it is sent to FILE, a line each. Moving a window by address
(`hl.dsp.window.move({ window = "address:0x...", workspace = "3" })`, alone
or inside a `function() ... end`, or `movetoworkspace[silent] 3,address:0x...`)
is applied and announced.

It also answers `hyprctl`-style requests: symlink this file as `hyprctl` and
`hyprctl devices -j` prints the fake keyboard; `hyprctl --batch "dispatch a;
dispatch b"` sends them in order.

Any first argument but `serve` or `ctl` prints this and does nothing, and
`serve` refuses to start where a Hyprland already answers on the request
socket, so it can't cut the real session off when run from its environment.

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
LUA = os.environ.get("FAKE_HYPRLAND_LUA", "") not in ("", "0")
LOG = os.environ.get("FAKE_HYPRLAND_LOG", "")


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
        # pids of windows added over ctl, by their place in clients (1-based)
        self.pids = {}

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
                "floating": i in self.pids, "pseudo": False, "monitor": 0,
                "class": cls, "title": title, "initialClass": cls, "initialTitle": title,
                "pid": self.pids.get(i, 4000 + i), "xwayland": xw, "pinned": False,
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


def move_window(address, target):
    i = next((i for i in range(1, len(D.clients) + 1) if addr(i) == address), None)
    if not i:
        return
    t = target.strip().strip('"')
    if t.startswith("special:"):
        wid = D.special_id(t)
    elif t.lstrip("-").isdigit():
        wid = int(t)
    else:
        return
    _, cls, title, xw = D.clients[i - 1]
    D.clients[i - 1] = (wid, cls, title, xw)
    emit(f"movewindow>>{address[2:]},{D.ws_name(wid)}", f"movewindowv2>>{address[2:]},{wid},{D.ws_name(wid)}")


def dispatch(arg):
    if LOG:
        with open(LOG, "a") as f:
            f.write(arg + "\n")
    import re
    # a window moved by address, in the Lua form (also inside a function
    # that goes on to focus it) or the classic one
    m = re.search(r'hl\.dsp\.window\.move\(\{\s*window\s*=\s*"address:(0x[0-9a-f]+)",\s*workspace\s*=\s*"([^"]*)"', arg)
    if m:
        move_window(m.group(1), m.group(2))
        return
    m = re.match(r'movetoworkspace(?:silent)?\s+([^,]+),address:(0x[0-9a-f]+)', arg)
    if m:
        move_window(m.group(2), m.group(1))
        return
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
    # `hyprctl --batch "dispatch a; dispatch b"`: each in order
    if req.startswith("[[BATCH]]"):
        return "\n\n\n".join(answer(r) for r in req[len("[[BATCH]]"):].split(";") if r.strip())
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
        if cmd == "status" and LUA:
            return json.dumps({"configProvider": "lua"})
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
            elif what == "client":
                D.clients.append((int(args[1]), args[2], args[3], False))
                i = len(D.clients)
                if len(args) > 4:
                    D.pids[i] = int(args[4])
                emit(f"openwindow>>{addr(i)[2:]},{D.ws_name(int(args[1]))},{args[2]},{args[3]}")
                c.sendall(addr(i).encode())
                c.close()
                continue
            elif what == "where":
                i = next((i for i in range(1, len(D.clients) + 1) if addr(i) == args[1]), None)
                c.sendall(D.ws_name(D.clients[i - 1][0]).encode() if i else b"none")
                c.close()
                continue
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
        elif argv and argv[0] == "--batch":
            req = "[[BATCH]]" + " ".join(argv[1:])
        c = socket.socket(socket.AF_UNIX)
        c.connect(REQ)
        c.sendall(req.encode())
        print(c.recv(1 << 20).decode())
        return

    if mode == "ctl":
        c = socket.socket(socket.AF_UNIX)
        c.connect(CTL)
        c.sendall("\0".join(sys.argv[2:]).encode())
        print(c.recv(256).decode())
        return

    if mode != "serve":
        print(__doc__.strip(), file=sys.stderr)
        sys.exit(0 if mode in ("-h", "--help", "help") else 2)
    # never take over a Hyprland that is running: started from the real
    # session's environment, unlinking its sockets cuts off every new
    # hyprctl and Quickshell connection until it restarts
    if os.path.exists(REQ):
        probe = socket.socket(socket.AF_UNIX)
        try:
            probe.connect(REQ)
        except OSError:
            pass
        else:
            probe.close()
            sys.exit(f"{REQ} answers: a Hyprland (or another fake) is running there. "
                     "Run this with its own HYPRLAND_INSTANCE_SIGNATURE and XDG_RUNTIME_DIR.")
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
