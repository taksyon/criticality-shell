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
    ./fake-hyprland.py ctl urgent 4        (a workspace's first window; or: urgent ADDRESS)
    ./fake-hyprland.py ctl title "new title"
    ./fake-hyprland.py ctl fullscreen 1    (0: none; 1 ADDRESS: that window alone)
    ./fake-hyprland.py ctl submap MODE     (reset: no submap)
    ./fake-hyprland.py ctl client 3 org.quickshell "Shell settings" PID [tiled] [new]
                                           (a window more, on top; prints its
                                           address; `new`: it takes the
                                           keyboard, as a new window does)
    ./fake-hyprland.py ctl shut ADDRESS    (the window closed: listed no more)
    ./fake-hyprland.py ctl where ADDRESS   (prints the window's workspace)
    ./fake-hyprland.py ctl place ADDRESS X Y [W H]
                                           (a floating window dragged there)
    ./fake-hyprland.py ctl float ADDRESS on | off | toggle
    ./fake-hyprland.py ctl pin ADDRESS on | off | toggle
    ./fake-hyprland.py ctl focus ADDRESS   (the window clicked: raised too)
    ./fake-hyprland.py ctl stack           (the windows on view as Hyprland
                                           draws them, the front one last,
                                           as JSON)
    ./fake-hyprland.py ctl rule            (the shell's coming-back rule, the
                                           last made, all of them by app,
                                           and every eval that named one,
                                           as JSON)
    ./fake-hyprland.py ctl evals           (every `hyprctl eval` the shell
                                           sent, made or refused, as JSON)
    ./fake-hyprland.py ctl asked           (how often each list was asked
                                           for, as JSON: {"clients": 12})
    ./fake-hyprland.py ctl evaldelay SECONDS  (the eval that makes them is
                                           done that much later; 0 to stop)
    ./fake-hyprland.py ctl group ADDRESS on | off | into | outof
                                           (the window grouped or not, and
                                           Hyprland's event for it:
                                           togglegroup, or moveintogroup /
                                           moveoutofgroup)
    ./fake-hyprland.py ctl shapes on [SECONDS] | off
                                           (the shell's question whether the
                                           hyprshapes plugin is there answered "ok",
                                           that many seconds late; off: refused)

FAKE_HYPRLAND_LUA=1 makes it a Lua-config Hyprland (0.57+: `status` says so,
and Quickshell's Hyprland.usingLua is true), FAKE_HYPRLAND_LOG=FILE writes
every dispatch it is sent to FILE, a line each, and FAKE_HYPRLAND_MONITOR=NAME
names its one monitor (HEADLESS-1). What a dispatch does to a
window named by address is applied and announced, each step in order when
there are several inside a `function() ... end`: to a workspace
(`hl.dsp.window.move({ window = "address:0x...", workspace = "3" })`, or
`movetoworkspace[silent] 3,address:0x...`), to a place or a size while it
floats (`window.move` with `x` and `y`, `window.resize`, or
`movewindowpixel` / `resizewindowpixel exact`), floated or tiled
(`window.float` with an `action`, or `setfloating` / `settiled` /
`togglefloating`), pinned (`window.pin`, or `pin`) and given the keyboard
(`hl.dsp.focus({ window = ... })`, or `focuswindow`: its workspace comes to
the front) and raised (`window.alter_zorder` with a `mode`, or `alterzorder
top|bottom`; `window.bring_to_top()` and `bringactivetotop` raise the
focused one). A window added over ctl floats (unless `tiled`); `clients`
gives each its place, size, floating and pin, the lowest in the z order
first, as Hyprland does.

With one window fullscreen (`ctl fullscreen 1 ADDRESS`) `clients` says of
each whether it is allowed over it (`allowedOverFullscreen`), as Hyprland
does: one that floats as it opens or is brought to the top, until it is sent
to the bottom or the fullscreen changes.

The z order is Hyprland 0.57's: one list of windows, a new one on top of
it, and raised by `alter_zorder`, by being floated and by a click (`ctl
focus`), never by a focus dispatch (Hyprland's Actions::focus gives the
keyboard and leaves the order). `ctl stack` draws it as Hyprland's
renderer does (IHyprRenderer::renderWorkspaceWindows): the workspace in
front, the tiled windows first (the focused one last of them), then the
floating ones in z order; then the special workspace open over it, the
same way; pinned windows last.

`hyprctl eval` is refused ("unknown request") but for the rules the shell
makes over it to put its windows back as they map, after a restart
(Hypr.comeBackRule, kept in the Lua global `criticalityComeBack` by app),
and only with FAKE_HYPRLAND_LUA: an `hl.window_rule({ match = { class,
title }, workspace, tile, float, pin, move, no_initial_focus })` is a rule,
and `set_enabled(false)` turns an app's off, or all of them in a loop over
`pairs`. A window added over ctl that a rule matches (class and
title in full, while it is on) comes up as the rule says: on its
workspace (as Hyprland does, not where it names the one in front of
you, which is the special one where one is open), tiled or floating, at
its place (on the one 2000x1250 monitor at 0,0), pinned, and `new` without
the keyboard where the rule says so. `ctl evaldelay`
makes the eval that makes rules slow: they are made, and answered, only
that many seconds later, while the fake answers all else meanwhile.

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
MON = os.environ.get("FAKE_HYPRLAND_MONITOR") or "HEADLESS-1"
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
        # the one window that is fullscreen (its place in clients), or 0
        # for every window on the active workspace
        self.fullscreen_only = 0
        # the windows allowed over it (their places in clients): each that
        # floats as it opens or is brought to the top, till it is sent to
        # the bottom or the fullscreen changes
        self.over = set()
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
        # the z order, bottom first: places in clients (1-based)
        self.stack = list(range(1, len(self.clients) + 1))
        # pids of windows added over ctl, by their place in clients (1-based)
        self.pids = {}
        # where each window is, by the same: see place()
        self.places = {}
        # the windows in a group, by the same (ctl group)
        self.grouped = set()
        # the plugin's shapes answered as there (ctl shapes), and how late
        self.shapes = False
        self.shapes_delay = 0.0
        # the shell's coming-back rules, by app ({key, enabled, class,
        # title, workspace, floating, at, pinned, unfocused}), the last
        # made, or None, and every eval that named one, in order
        self.rules = {}
        self.rule = None
        self.evals = []
        # every eval it was sent, taken or refused, in order (ctl evals):
        # what the shell told Hyprland, where the fake does not act on it
        self.said = []
        # how often each of the lists (hyprctl clients ...) was asked for
        self.asked = {}
        # seconds the eval that makes that rule waits before it is done
        # (ctl evaldelay); with ctl evalhold, it waits until ctl evalgo
        # (a minute at most) as well
        self.eval_delay = 0.0
        self.eval_go = threading.Event()
        self.eval_go.set()

    def place(self, i):
        """Window i's {at, size, floating, pinned}; one added over ctl floats."""
        return self.places.setdefault(i, {
            "at": [60, 20], "size": [1200, 800], "floating": i in self.pids, "pinned": False})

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
        ids = {self.clients[i - 1][0] for i in self.stack} | {self.active}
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
            wins = [c for i, c in enumerate(self.clients, 1) if c[0] == wid and i in self.stack]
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
        # (Hyprland lists them in its z order, the lowest first)
        for i in self.stack:
            wid, cls, title, xw = self.clients[i - 1]
            at = self.place(i)
            out.append({
                "address": addr(i), "mapped": True, "hidden": False,
                "at": at["at"], "size": at["size"],
                "workspace": {"id": wid, "name": self.ws_name(wid)},
                "floating": at["floating"], "pseudo": False, "monitor": 0,
                "class": cls, "title": title, "initialClass": cls, "initialTitle": title,
                "pid": self.pids.get(i, 4000 + i), "xwayland": xw, "pinned": at["pinned"],
                "fullscreen": 2 if (self.fullscreen and wid == self.active
                                    and self.fullscreen_only in (0, i)) else 0,
                "allowedOverFullscreen": i in self.over,
                "fullscreenClient": 0, "grouped": [addr(i)] if i in self.grouped else [], "tags": [], "swallowing": "0x0",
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
        if c[0] == wid and i in D.stack:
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


def window_index(address):
    return next((i for i in D.stack if addr(i) == address), None)


def switched(now, action):
    """A toggle action ("enable"/"on", "disable"/"off", else a toggle) on `now`."""
    return True if action in ("enable", "on") else False if action in ("disable", "off") else not now


def raise_window(i, top=True):
    """Window i to the top (or the bottom) of the z order."""
    if i in D.stack:
        D.stack.remove(i)
        if top:
            D.stack.append(i)
            D.over.add(i)
        else:
            D.stack.insert(0, i)
            D.over.discard(i)


def drawn():
    """The windows on view, in the order Hyprland draws them: the front one last."""
    def on(wid):
        ws = [i for i in D.stack if D.clients[i - 1][0] == wid and not D.place(i)["pinned"]]
        tiled = [i for i in ws if not D.place(i)["floating"]]
        # (the focused tile is drawn last of the tiles)
        tiled.sort(key=lambda i: i == D.focus_addr)
        return tiled + [i for i in ws if D.place(i)["floating"]]
    out = on(D.active)
    if D.special:
        out += on(D.special_id(D.special))
    return out + [i for i in D.stack if D.place(i)["pinned"]]


def float_window(address, action):
    i = window_index(address)
    if not i:
        return
    at = D.place(i)
    floating = switched(at["floating"], action)
    if floating == at["floating"]:
        return
    at["floating"] = floating
    # (Hyprland raises a window it floats)
    if floating:
        raise_window(i)
    emit(f"changefloatingmode>>{address[2:]},{int(floating)}")
    # (a window among the tiles is not pinned)
    if not floating and at["pinned"]:
        at["pinned"] = False
        emit(f"pin>>{address[2:]},0")


def pin_window(address, action):
    i = window_index(address)
    # (only a floating window can be)
    if not i or not D.place(i)["floating"]:
        return
    at = D.place(i)
    pinned = switched(at["pinned"], action)
    if pinned != at["pinned"]:
        at["pinned"] = pinned
        emit(f"pin>>{address[2:]},{int(pinned)}")


def put_window(address, at=None, size=None):
    """Move or size a floating window (Hyprland announces neither)."""
    i = window_index(address)
    if not i or not D.place(i)["floating"]:
        return False
    if at:
        D.place(i)["at"] = [int(at[0]), int(at[1])]
    if size:
        D.place(i)["size"] = [int(size[0]), int(size[1])]
    return True


def focus_window(address):
    """The keyboard to a window; one on a workspace out of view brings it up."""
    i = window_index(address)
    if not i:
        return
    wid, cls, title, _ = D.clients[i - 1]
    if wid < 0:
        if D.special != D.ws_name(wid):
            toggle_special(D.ws_name(wid))
    elif wid != D.active:
        new = wid not in D.workspace_ids()
        D.active = wid
        if new:
            emit(f"createworkspace>>{wid}", f"createworkspacev2>>{wid},{wid}")
        emit(f"workspace>>{wid}", f"workspacev2>>{wid},{wid}", f"focusedmon>>{MON},{wid}")
    D.focus_addr = i
    emit(f"activewindow>>{cls},{title}", f"activewindowv2>>{address[2:]}")


def move_window(address, target):
    i = window_index(address)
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
    # what is done to a window named by address, in the Lua form: every
    # step in order (a function may move it, place it and go on to focus it)
    steps = re.findall(r'hl\.dsp\.(?:window\.)?(move|resize|float|pin|focus|alter_zorder|bring_to_top)\((?:\{(.*?)\})?\)', arg)
    if steps:
        def field(body, key):
            m = re.search(r'\b' + key + r'\s*=\s*(?:"([^"]*)"|(-?\d+(?:\.\d+)?))', body)
            return None if not m else m.group(1) if m.group(1) is not None else float(m.group(2))
        for what, body in steps:
            window = field(body, "window")
            if what == "focus" and window is None:
                if isinstance(field(body, "workspace"), str):
                    go_workspace(field(body, "workspace"))
                continue
            if what in ("alter_zorder", "bring_to_top") and window is None:
                # (the focused window)
                raise_window(D.focus_addr, what == "bring_to_top" or field(body, "mode") == "top")
                continue
            if not isinstance(window, str) or not window.startswith("address:"):
                continue
            a = window[len("address:"):]
            x, y = field(body, "x"), field(body, "y")
            there = [x, y] if isinstance(x, float) and isinstance(y, float) else None
            if what == "move":
                if isinstance(field(body, "workspace"), str):
                    move_window(a, field(body, "workspace"))
                put_window(a, at=there)
            elif what == "resize":
                put_window(a, size=there)
            elif what == "float":
                float_window(a, field(body, "action"))
            elif what == "pin":
                pin_window(a, field(body, "action"))
            elif what == "focus":
                focus_window(a)
            elif what == "alter_zorder" and field(body, "mode") in ("top", "bottom"):
                raise_window(window_index(a), field(body, "mode") == "top")
        return
    # the same in the classic one
    m = re.match(r'movetoworkspace(?:silent)?\s+([^,]+),address:(0x[0-9a-f]+)', arg)
    if m:
        move_window(m.group(2), m.group(1))
        return
    m = re.match(r'alterzorder\s+(top|bottom)(?:\s*,\s*address:(0x[0-9a-f]+))?', arg)
    if m:
        raise_window(window_index(m.group(2)) if m.group(2) else D.focus_addr, m.group(1) == "top")
        return
    if arg.strip() == "bringactivetotop":
        raise_window(D.focus_addr)
        return
    m = re.match(r'(movewindowpixel|resizewindowpixel)\s+exact\s+(-?\d+)\s+(-?\d+),address:(0x[0-9a-f]+)', arg)
    if m:
        there = [int(m.group(2)), int(m.group(3))]
        put_window(m.group(4), **({"at": there} if m.group(1) == "movewindowpixel" else {"size": there}))
        return
    m = re.match(r'(setfloating|settiled|togglefloating|pin|focuswindow)\s+address:(0x[0-9a-f]+)', arg)
    if m:
        if m.group(1) == "focuswindow":
            focus_window(m.group(2))
        elif m.group(1) == "pin":
            pin_window(m.group(2), "toggle")
        else:
            float_window(m.group(2), {"setfloating": "on", "settiled": "off"}.get(m.group(1), "toggle"))
        return
    # (hl.dsp.focus({ workspace = "3" }) was a step above)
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


def lua_string(body, key):
    """The Lua string `key = "..."` in body, unescaped, or None."""
    import re
    m = re.search(r'\b' + key + r'\s*=\s*"((?:[^"\\]|\\.)*)"', body)
    return None if not m else re.sub(r'\\(.)', r'\1', m.group(1))


def come_back_eval(text):
    """The shell's coming-back rules: turned off and made, in the order the
    text has them (it may have several apps' in one go)."""
    import re
    D.evals.append(text)
    off = re.compile(r'\["(\w+)"\]:set_enabled\(false\)')
    made = re.compile(r'\["(\w+)"\]\s*=\s*hl\.window_rule\(\{(.*?)\}\)(?=;| end|\s*$)')
    # (all of them: the loop over `pairs`)
    every = re.compile(r'in pairs\(_G\.criticalityComeBack\)')
    found = [(m.start(), what, m) for what, e in (("off", off), ("made", made), ("every", every)) for m in e.finditer(text)]
    since = 0
    for at, what, m in sorted(found, key=lambda f: f[0]):
        if what == "every":
            for rule in D.rules.values():
                rule["enabled"] = False
        elif what == "off":
            if m.group(1) in D.rules:
                D.rules[m.group(1)]["enabled"] = False
        else:
            D.rule = D.rules[m.group(1)] = come_back_rule(m.group(1), m.group(2), text[since:at])
            since = m.end()
    return "ok"


def come_back_rule(key, body, before):
    """The rule those effects make; `before` works out its `here`."""
    import re
    match = re.search(r'match\s*=\s*\{(.*?)\}', body)
    rule = {"key": key, "enabled": True,
            "class": lua_string(match.group(1), "class") if match else None,
            "title": lua_string(match.group(1), "title") if match else None,
            "workspace": lua_string(body, "workspace"), "floating": None, "at": None,
            "pinned": bool(re.search(r'\bpin\s*=\s*true', body)),
            "unfocused": bool(re.search(r'\bno_initial_focus\s*=\s*true', body))}
    if re.search(r'\btile\s*=\s*true', body):
        rule["floating"] = False
    elif re.search(r'\bfloat\s*=\s*true', body):
        rule["floating"] = True
    # move = here, where here is the place less the monitor's corner, if
    # the middle of the window is on the monitor (the fake's one)
    mid = re.search(r'get_monitor_at\((-?[\d.]+),\s*(-?[\d.]+)\)', before)
    at = re.search(r'here\s*=\s*\{\s*(-?\d+)\s*-\s*m\.x,\s*(-?\d+)\s*-\s*m\.y\s*\}', before)
    if re.search(r'\bmove\s*=\s*here\b', body) and mid and at:
        cx, cy = float(mid.group(1)), float(mid.group(2))
        if 0 <= cx < 2000 and 0 <= cy < 1250:
            rule["at"] = [int(at.group(1)), int(at.group(2))]
    return rule


def come_back(i, cls, title):
    """A window just added: as the coming-back rule says, if one matches.
    Whether it may take the keyboard."""
    import re

    def matches(r):
        try:
            return bool(r["enabled"] and r["class"] and re.fullmatch(r["class"], cls) and r["title"] and re.fullmatch(r["title"], title))
        except re.error:
            return False
    r = next((r for r in D.rules.values() if matches(r)), None)
    if not r:
        return True
    at = D.place(i)
    ws = (r["workspace"] or "").replace(" silent", "").strip()
    if ws:
        wid = D.special_id(ws) if ws.startswith("special:") else int(ws) if ws.lstrip("-").isdigit() else None
        # (as Hyprland does, a rule's workspace is let be where it names
        # the one the window maps on: the special one open, or else the
        # active one)
        front = D.special_id(D.special) if D.special else D.active
        if wid is not None and wid != front:
            D.clients[i - 1] = (wid,) + D.clients[i - 1][1:]
    if r["floating"] is not None:
        at["floating"] = r["floating"]
    if r["at"] and at["floating"]:
        at["at"] = list(r["at"])
    if r["pinned"] and at["floating"]:
        at["pinned"] = True
    return not r["unfocused"]


def is_come_back_rule(req):
    """An eval that makes the shell's coming-back rules (not one that only
    turns them off)."""
    return LUA and req.startswith("eval ") and "criticalityComeBack" in req and "hl.window_rule(" in req


def is_shape_probe(req):
    """The shell's question whether hyprshapes is there (Hypr.shapeProbe)."""
    return req.startswith("eval ") and 'error("no shape")' in req


def answer_late(c, req, delay):
    """The rules' eval answered `delay` seconds late, as a slow hyprctl
    would be: they are only made then."""
    import time
    try:
        time.sleep(delay)
        D.eval_go.wait(60)
        c.sendall(answer(req).encode())
    except OSError:
        pass
    finally:
        c.close()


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
        if req.startswith("eval "):
            D.said.append(req[len("eval "):])
        if D.shapes and is_shape_probe(req):
            return "ok"
        if req.startswith("eval ") and LUA and "criticalityComeBack" in req:
            try:
                return come_back_eval(req[len("eval "):])
            except (ValueError, AttributeError) as e:
                return "error: %s" % e
        if cmd == "status" and LUA:
            return json.dumps({"configProvider": "lua"})
        if cmd in table:
            D.asked[cmd] = D.asked.get(cmd, 0) + 1
            return json.dumps(table[cmd]())
        return "unknown request"


def serve_requests():
    s = socket.socket(socket.AF_UNIX)
    s.bind(REQ)
    s.listen(16)
    while True:
        c, _ = s.accept()
        late = False
        try:
            c.settimeout(2)
            req = c.recv(65536).decode(errors="replace")
            delay = D.eval_delay
            probe = D.shapes and is_shape_probe(req.strip())
            if probe:
                delay = D.shapes_delay
            if delay > 0 and (probe or is_come_back_rule(req.strip())):
                late = True
                threading.Thread(target=answer_late, args=(c, req, delay), daemon=True).start()
            else:
                c.sendall(answer(req).encode())
        except OSError:
            pass
        finally:
            if not late:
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
                # (a window by its address, or the first on a workspace)
                if args[1].startswith("0x"):
                    i = window_index(args[1])
                else:
                    i = next((i for i, cl in enumerate(D.clients, 1) if cl[0] == int(args[1])), None)
                if i:
                    emit(f"urgent>>{addr(i)[2:]}")
            elif what == "title" and D.focus_addr:
                i = D.focus_addr
                wid, cls, _, xw = D.clients[i - 1]
                D.clients[i - 1] = (wid, cls, args[1], xw)
                emit(f"windowtitle>>{addr(i)[2:]}", f"windowtitlev2>>{addr(i)[2:]},{args[1]}")
            elif what == "fullscreen":
                D.fullscreen = args[1] == "1"
                D.fullscreen_only = (window_index(args[2]) or 0) if len(args) > 2 else 0
                D.over.clear()
                emit(f"fullscreen>>{args[1]}")
            elif what == "submap":
                D.submap = "" if args[1] in ("reset", "default") else args[1]
                emit(f"submap>>{D.submap}")
            elif what == "layout":
                emit(f"activelayout>>at-translated-set-2-keyboard,{args[1]}")
            elif what == "client":
                D.clients.append((int(args[1]), args[2], args[3], False))
                i = len(D.clients)
                D.stack.append(i)
                if len(args) > 4:
                    D.pids[i] = int(args[4])
                if "tiled" in args[5:]:
                    D.place(i)["floating"] = False
                takes = come_back(i, args[2], args[3])
                if D.place(i)["floating"]:
                    D.over.add(i)
                emit(f"openwindow>>{addr(i)[2:]},{D.ws_name(D.clients[i - 1][0])},{args[2]},{args[3]}")
                # (Hyprland gives a new window the keyboard where it is in view)
                if "new" in args[5:] and takes and D.clients[i - 1][0] in (D.active, D.special_id(D.special) if D.special else 0):
                    D.focus_addr = i
                    emit(f"activewindow>>{args[2]},{args[3]}", f"activewindowv2>>{addr(i)[2:]}")
                c.sendall(addr(i).encode())
                c.close()
                continue
            elif what == "shut":
                i = window_index(args[1])
                if i:
                    # (its number is not given out again)
                    D.stack.remove(i)
                    emit(f"closewindow>>{args[1][2:]}")
                    if D.focus_addr == i:
                        focus_first_window(D.active)
            elif what == "where":
                i = window_index(args[1])
                c.sendall(D.ws_name(D.clients[i - 1][0]).encode() if i else b"none")
                c.close()
                continue
            elif what == "place":
                n = [int(a) for a in args[2:6]]
                if not put_window(args[1], at=n[0:2], size=n[2:4] if len(n) == 4 else None):
                    c.sendall(b"not a floating window")
                    c.close()
                    continue
            elif what == "float":
                float_window(args[1], args[2])
            elif what == "pin":
                pin_window(args[1], args[2])
            elif what == "focus":
                # (a click raises the window too)
                focus_window(args[1])
                if window_index(args[1]):
                    raise_window(window_index(args[1]))
            elif what == "stack":
                c.sendall(json.dumps([addr(i) for i in drawn()]).encode())
                c.close()
                continue
            elif what == "evaldelay":
                D.eval_delay = float(args[1])
            elif what == "evalhold":
                D.eval_go.clear()
            elif what == "evalgo":
                D.eval_go.set()
            elif what == "rule":
                c.sendall(json.dumps({"rule": D.rule, "rules": D.rules, "evals": D.evals}).encode())
                c.close()
                continue
            elif what == "group":
                i = window_index(args[1])
                if i:
                    (D.grouped.add if args[2] in ("on", "into") else D.grouped.discard)(i)
                    if args[2] in ("on", "off"):
                        emit(f"togglegroup>>{int(args[2] == 'on')},{args[1][2:]}")
                    else:
                        emit(f"move{args[2]}group>>{args[1][2:]}")
            elif what == "shapes":
                D.shapes = args[1] == "on"
                D.shapes_delay = float(args[2]) if len(args) > 2 else 0.0
            elif what == "asked":
                c.sendall(json.dumps(D.asked).encode())
                c.close()
                continue
            elif what == "evals":
                c.sendall(json.dumps(D.said).encode())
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
        out = b""
        while True:
            part = c.recv(1 << 16)
            if not part:
                break
            out += part
        print(out.decode())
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
