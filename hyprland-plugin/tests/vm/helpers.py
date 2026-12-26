# hyprland-plugin/tests/vm/helpers.py
# The first part of the test script of plugin-test.nix, which sets STRICT,
# SECTIONS, PLUGIN, SHAPES, OLD, SHELL_LUA, SOURCE and NONCE above it, puts
# pix.py on the path and joins the parts (this one, a file a section,
# main.py). It drives a Hyprland inside the test VM; `machine` is the NixOS
# test driver's. Here: the helpers every section uses, the boot, and the
# self-test of the pixel checks. README.md has how a section is added.
import base64
import datetime as dt
import json
import re
import shlex
import time
import traceback
from pathlib import Path

from PIL import Image
import math
import pix
import pix_selftest

OUT = Path(machine.out_dir)
RESULTS = []
CRASHES = []  # Hyprland died where nothing was meant to kill it
PROVOKED = []  # it died of something a case did to it on purpose, and the case accounted for it
INSTANCES = []  # every Hyprland started, by instance signature
DEAD = set()  # the ones of them death() has reported
SIG = None
WANT = set(s.strip() for s in SECTIONS.split(","))
_n = [0]


def log(msg):
    print(f"### {msg}", flush=True)


def rec(cid, ok, detail=""):
    st = {True: "PASS", False: "FAIL"}.get(ok, ok)
    RESULTS.append({"id": cid, "status": st, "detail": detail})
    print(f"CHECK {cid}: {st} -- {detail}", flush=True)
    return ok


def T(sec):
    return dt.timedelta(seconds=sec)


def tb():
    # the traceback of the exception being handled, each line of the joined
    # script given as its file's too
    def where(m):
        n = int(m.group(1))
        at = [(l, f) for l, f in PARTS if l < n]
        return m.group(0) + (f" ({at[-1][1]}:{n - at[-1][0]})" if at else "")
    return re.sub(r'File "<string>", line (\d+)', where, traceback.format_exc())


def alice(cmd, check=True, timeout=60):
    pre = f"export HYPRLAND_INSTANCE_SIGNATURE={SIG}; " if SIG else ""
    full = "su - alice -c " + shlex.quote(pre + cmd)
    if check:
        return machine.succeed(full, timeout=T(timeout))
    return machine.execute(full, timeout=T(timeout))


def lq(s):
    return json.dumps(s, ensure_ascii=False)


def lua(code):
    _n[0] += 1
    path = f"/tmp/q/c{_n[0]}.lua"
    b = base64.b64encode(code.encode()).decode()
    machine.succeed(f"echo {b} | base64 -d > {path}; chmod 644 {path}")
    status, out = alice(f"hev {path}", check=False)
    return out.strip()


def ST(call):
    return lua(f'local T = require("shapetest"); {call}')


def readq(name):
    return machine.succeed(f"cat /tmp/q/{name}")


def status():
    ST('T.status("/tmp/q/status.txt")')
    return readq("status.txt")


def get(sel):
    ST(f'T.get({lq(sel)}, "/tmp/q/get.txt")')
    res = {"spec": None, "why": None, "contours": []}
    for line in readq("get.txt").splitlines():
        if line.startswith("spec="):
            res["spec"] = line[5:]
        elif line.startswith("why="):
            res["why"] = line[4:]
        elif line.startswith("c="):
            v = [float(t) for t in line[2:].split(",")]
            res["contours"].append([(v[i], v[i + 1]) for i in range(0, len(v), 2)])
    return res


def setshape(sel, spec):
    ST(f'T.set({lq(sel)}, {lq(spec)}, "/tmp/q/set.txt")')
    lines = readq("set.txt").splitlines()
    return lines[0] == "true", (lines[1] if len(lines) > 1 else "")


def clearshape(sel):
    ST(f'T.clear({lq(sel)}, "/tmp/q/clear.txt")')
    return readq("clear.txt").strip() == "true"


def note(*paths):
    # what the Home Manager module writes for criticality.lua's setup():
    # the plugins' paths, as many values as there are
    text = "return " + ", ".join(lq(p) for p in paths) + "\n"
    b = base64.b64encode(text.encode()).decode()
    machine.succeed(f"echo {b} | base64 -d > /tmp/q/plugin-note.lua; chmod 644 /tmp/q/plugin-note.lua")


def reads():
    # how often the config has been read so far, by any Hyprland of this run
    out = machine.execute("cat /tmp/q/reads 2>/dev/null | wc -l")[1].strip()
    return int(out or 0)


def settled(quiet=3.0, limit=20.0):
    # wait until the config has not been read again for `quiet` s: True, or
    # False when it is still being read after `limit` (a plugin unloaded and
    # loaded in turn reads it for ever)
    end, n, since = time.time() + limit, reads(), time.time()
    while time.time() < end:
        time.sleep(0.4)
        m = reads()
        if m != n:
            n, since = m, time.time()
        elif time.time() - since >= quiet:
            return True
    return False


def plugins():
    # the paths of the plugins this Hyprland has loaded and unloaded so far,
    # from its log, and the names `hyprctl plugin list` has now
    now = re.findall(r"^Plugin (\S+) by", alice("hyprctl plugin list", check=False)[1], re.M)
    said = [re.sub(r".*(Plugin \S+ (?:un)?loaded).*", r"\1", l) for l in hlog_since(0, r"\[PluginSystem\] Plugin [^ ]+ (un)?loaded")]
    return sorted(now), said


def config_errors():
    # what the last read of the config complained of, as it stands on
    # screen. Asked before any lua() after that read: an eval empties it
    return alice("hyprctl configerrors", check=False)[1].strip()


def reload():
    # the config read again and at rest: (at rest, its errors)
    alice("hyprctl reload", check=False)
    rest = settled()
    return rest, config_errors()


def notes():
    # Hyprland's own "started without start-hyprland" note is left out
    ST('T.notes("/tmp/q/notes.txt")')
    return [l for l in readq("notes.txt").splitlines() if l.strip() and "start-hyprland" not in l]


def dsp(expr):
    return lua(f"hl.dispatch({expr})")


def cfg(tbl):
    return lua(f"hl.config({tbl})")


def opt(name):
    return json.loads(alice(f"hyprctl -j getoption {name}"))


def clients():
    return json.loads(alice("hyprctl -j clients"))


def client(addr):
    for c in clients():
        if c["address"] == addr:
            return c
    return None


def box_of(addr):
    c = client(addr)
    return (c["at"][0], c["at"][1], c["size"][0], c["size"][1])


def active():
    try:
        j = json.loads(alice("hyprctl -j activewindow"))
    except Exception:
        return None
    return j.get("address") if isinstance(j, dict) else None


def monitor():
    return json.loads(alice("hyprctl -j monitors"))[0]


def alive():
    # the process is .Hyprland-wrapped: ask its socket instead
    if not SIG:
        return False
    st, _ = alice("timeout 5 hyprctl -j version", check=False, timeout=15)
    return st == 0


def hlog_path():
    return f"/tmp/hypr/{SIG}/hyprland.log"


def hlog_lines():
    return int(machine.succeed(f"wc -l < {hlog_path()}").strip())


def hlog_since(n, pattern):
    st, out = machine.execute(f"tail -n +{n + 1} {hlog_path()} | grep -a -E {shlex.quote(pattern)} || true")
    return [l for l in out.splitlines() if l.strip()]


def plugin_errs(since=0):
    # the plugins' own ERR and CRIT lines in this instance's log, from line `since` on
    return [l[-260:] for l in hlog_since(since, r"ERR|CRIT") if re.search(r"criticality-scram|crit_|hyprshapes", l)]


def plugin_errs_all():
    # the same in the log of every Hyprland this run started
    out = machine.execute("cat /tmp/hypr/*/hyprland.log 2>/dev/null | grep -a -E 'ERR|CRIT' | grep -a -E 'criticality-scram|crit_|hyprshapes' || true")[1]
    return [l for l in out.splitlines() if l.strip()]


def hypr_pid():
    return int(machine.succeed(f"head -n1 /tmp/hypr/{SIG}/hyprland.lock").strip())


def frames():
    # frames Hyprland has put on the screen since it started: one log line
    # each (AQ_TRACE=1 in the VM)
    out = machine.execute(f"grep -a -c 'drm: Committed a buffer' {hlog_path()}")[1].strip()
    return int(out.splitlines()[-1]) if out else 0


def cpu_ticks():
    # Hyprland's CPU time so far, user and system, 100 a second
    f = machine.succeed(f"cat /proc/{hypr_pid()}/stat").rsplit(")", 1)[1].split()
    return int(f[11]) + int(f[12])


def frames_in(sec):
    # (frames, CPU ticks) of the next `sec` seconds
    f0, c0 = frames(), cpu_ticks()
    time.sleep(sec)
    return frames() - f0, cpu_ticks() - c0


def wait_idle(idle=2, limit=14.0):
    # 1 s windows until one has no more than `idle` frames: the time the
    # first such window began (None: never within `limit`), and every
    # window's (frames, CPU ticks)
    t0, hist = time.time(), []
    while time.time() - t0 < limit:
        ts = time.time() - t0
        f, c = frames_in(1.0)
        hist.append((f, c))
        if f <= idle:
            return ts, hist
    return None, hist


def coredumps():
    # Hyprland's coredumps in the VM's journal so far
    out = machine.execute("coredumpctl list --no-pager 2>/dev/null | grep -c Hyprland || true")[1].strip()
    return int(out.splitlines()[-1]) if out else 0


START = {}  # how the last start_hypr() went


def start_hypr(config="/etc/rig.lua", loads=("criticality-scram", "hyprshapes")):
    # config: /etc/rig.lua, or another of plugin-test.nix's; loads: the
    # plugins it brings in, waited for (with no eval: config_errors())
    global SIG
    before = set(machine.succeed("ls /tmp/hypr 2>/dev/null || true").split())
    SIG = None
    machine.execute(f"su - alice -c 'Hyprland --config {config} >>/tmp/hyprland.out 2>&1 &' >/dev/null 2>&1")
    end = time.time() + 60
    while time.time() < end:
        new = [d for d in machine.succeed("ls -t /tmp/hypr 2>/dev/null || true").split() if d not in before]
        if new and machine.execute(f"test -S /tmp/hypr/{new[0]}/.socket.sock")[0] == 0:
            SIG = new[0]
            break
        time.sleep(0.5)
    if not SIG:
        raise Exception("Hyprland did not start")
    INSTANCES.append(SIG)
    machine.wait_until_succeeds(f"su - alice -c 'HYPRLAND_INSTANCE_SIGNATURE={SIG} hyprctl -j monitors' | jq -e 'length > 0'", timeout=30)
    for _ in range(40):
        if plugins()[0] == sorted(loads):
            break
        time.sleep(0.25)
    START["settled"] = settled()
    START["errors"] = config_errors()
    log(f"Hyprland up with {config}, instance {SIG}")


def stop_hypr():
    # Hyprland told to exit, as a session ends: True when it went (its
    # clients go with it)
    pid = hypr_pid()
    lua("hl.dispatch(hl.dsp.exit())")
    for _ in range(60):
        if machine.execute(f"kill -0 {pid} 2>/dev/null")[0] != 0:
            time.sleep(1.0)
            return True
        time.sleep(0.5)
    # it would not go: killed (no core from SIGKILL), and the caller told
    machine.execute(f"kill -9 {pid}; sleep 2")
    return False


def death(where):
    # None while Hyprland lives. Once it is dead, what the VM has on it:
    # the frames of the stack systemd-coredump logged (the crashing thread's)
    # and of Hyprland's own crash report, the signal, and whether any of
    # those frames is in the plugin (None: no stack to be had). A death is
    # given once. Nothing is recorded here: crash_check() counts it as a
    # crash, provoked() as one a case meant to cause.
    if not SIG or SIG in DEAD or alive():
        return None
    DEAD.add(SIG)
    log(f"HYPRLAND DIED at {where}")
    pid = hypr_pid()
    for _ in range(120):  # the core is written before the process is gone
        if machine.execute(f"kill -0 {pid} 2>/dev/null")[0] != 0:
            break
        time.sleep(0.5)
    info = ""
    for _ in range(90):  # and systemd-coredump reads the stack out of it after that
        st, info = machine.execute(f"coredumpctl info --no-pager {pid} 2>&1 | grep -a -v 'without build-id' | head -n 600")
        if "Signal:" in info:
            break
        time.sleep(1.0)
    report = machine.execute(f"cat /tmp/hyprland/hyprlandCrashReport{pid}.txt 2>/dev/null")[1]
    machine.execute(f"mkdir -p /tmp/crash; cp -r /tmp/hypr/{SIG} /tmp/crash/ 2>/dev/null; cp /tmp/hyprland/*rash* /tmp/crash/ 2>/dev/null; true")
    print(machine.execute("coredumpctl list --no-pager 2>&1")[1])
    print(info)
    print(report[:12000])
    core, on = [], False
    for l in info.splitlines():  # the crashing thread's stack is the first one
        if "Stack trace of thread" in l:
            if on:
                break
            on = True
        elif on and re.search(r"#\d+ ", l):
            core.append(" ".join(l.split()))
    rep, tail = [], []
    if "Backtrace:" in report:
        body = report.split("Backtrace:", 1)[1].split("Log tail:", 1)
        rep = [" ".join(l.split()) for l in body[0].splitlines() if re.match(r"\s*#\d+ \|", l)]
        if len(body) > 1:
            tail = [l for l in body[1].splitlines() if l.strip() and "TRACE" not in l][-6:]
    sig = re.search(r"Signal: *(\d+ *\(\w+\))", info) or re.search(r"received signal (\d+ *\(\w+\))", report)
    stack = core + rep
    return {
        "where": where,
        "pid": pid,
        "signal": sig.group(1) if sig else None,
        "core": core,
        "report": rep,
        "log_tail": tail,
        "in_plugin": any("criticality-scram" in l or "hyprshapes" in l for l in stack) if stack else None,
        "info": "\n".join(info.splitlines()[:120]),
    }


def stack_text(ev, n=14):
    # the evidence of death() as one line for a check's detail: the signal,
    # then the stack's first frames with the addresses left out
    if not ev:
        return "alive"
    short = lambda l: re.sub(r"0x[0-9a-f]+ ?", "", re.sub(r"/nix/store/[a-z0-9]{32}-", "", l))
    fr = ev["core"] or ev["report"]
    src = "systemd-coredump's stack" if ev["core"] else "Hyprland's crash report" if ev["report"] else "no stack to be had"
    return (f"signal {ev['signal'] or '?'}; a frame of the plugin's on the crashing stack: {ev['in_plugin']}; {src}: " + " <- ".join(short(l) for l in fr[:n])
            + (f" ... ({len(fr)} frames)" if len(fr) > n else "") + f"; the end of Hyprland's log: {[l[-160:] for l in ev['log_tail'][-3:]]}")


def provoked(ev, why):
    # a death a case brought about on purpose and has judged (ev from
    # death()): counted apart from the crashes, and the end's coredump
    # check expects its coredump
    PROVOKED.append({"where": ev["where"], "why": why, "signal": ev["signal"], "stack": ev["core"] or ev["report"]})
    log(f"provoked on purpose at {ev['where']}: {why}")


def crashed(ev):
    # a death that is a crash (ev from death()): in the summary's count
    CRASHES.append({"where": ev["where"], "coredump": ev["info"], "report": ev["report"]})
    rec(f"crash:{ev['where']}", False, "Hyprland died: " + stack_text(ev))


def crash_check(where):
    ev = death(where)
    if not ev:
        return False
    crashed(ev)
    return True


def ensure_up(where):
    crash_check(where)
    if not alive():
        start_hypr()


def wait_client(cls, before, timeout=30, title=None):
    end = time.time() + timeout
    while time.time() < end:
        for c in clients():
            if c["address"] not in before and c["class"] == cls and (title is None or c["title"] == title) and c["mapped"]:
                return c["address"]
        time.sleep(0.25)
    raise Exception(f"no new {cls} window")


def spawn(cmd, cls, title=None):
    before = {c["address"] for c in clients()}
    dsp(f"hl.dsp.exec_cmd({lq(cmd)})")
    addr = wait_client(cls, before, title=title)
    time.sleep(0.6)
    return addr


FOOT = "foot -e sh -c 'printf \"\\033[?25l\"; exec sleep 100000'"


def close_all():
    # every window closed, and a client that does not go killed: for a
    # section that wants the screen to itself (the windows other sections
    # keep in S are gone after it)
    for c in clients():
        dsp(f'hl.dsp.window.close({{ window = "address:{c["address"]}" }})')
    for _ in range(20):
        if not clients():
            break
        time.sleep(0.25)
    for c in clients():
        machine.execute(f"kill -9 {c['pid']}")
    machine.execute("pkill -f 'quickshell -p' || true")
    time.sleep(1.0)
    return len(clients())


def wev(name):
    return f"stdbuf -oL wev > /tmp/{name}.log 2>&1"


def place(addr, x, y, w, h):
    sel = f"address:{addr}"
    dsp(f"hl.dsp.window.resize({{ x = {w}, y = {h}, window = {lq(sel)} }})")
    dsp(f"hl.dsp.window.move({{ x = {x}, y = {y}, window = {lq(sel)} }})")
    time.sleep(0.4)


def nudge(addr):
    # a move there and back: damages the window's whole area (box and
    # decorations), so the next frames show what the plugin draws now
    b = box_of(addr)
    sel = lq(f"address:{addr}")
    dsp(f"hl.dsp.window.move({{ x = {b[0] + 1}, y = {b[1]}, window = {sel} }})")
    time.sleep(0.15)
    dsp(f"hl.dsp.window.move({{ x = {b[0]}, y = {b[1]}, window = {sel} }})")
    time.sleep(0.2)


def focus(addr):
    dsp(f"hl.dsp.focus({{ window = {lq('address:' + addr)} }})")
    # focus doesn't raise a floating window in 0.57.2: raise it too
    dsp(f"hl.dsp.window.alter_zorder({{ mode = 'top', window = {lq('address:' + addr)} }})")
    time.sleep(0.3)


def cursor(x, y, jiggle=True):
    dsp(f"hl.dsp.cursor.move({{ x = {x}, y = {y} }})")
    if jiggle:
        # a real motion event through libinput (flat accel): there and back
        alice("ydotool mousemove -x 1 -y 0; ydotool mousemove -x -1 -y 0")
    time.sleep(0.3)


def park():
    m = monitor()
    cursor(m["width"] / m["scale"] - 2, m["height"] / m["scale"] - 2, jiggle=False)


def fname(name):
    return name.replace(".", "_")


def shot(name, settle=0.5):
    time.sleep(settle)
    machine.screenshot(fname(name) + ".png")
    return Image.open(OUT / f"{fname(name)}.png").convert("RGB")


def crop(img, name, box, scale, pad=24):
    x, y, w, h = box
    X0, Y0 = int(x * scale) - pad, int(y * scale) - pad
    X1, Y1 = int((x + w) * scale) + pad, int((y + h) * scale) + pad
    c = img.crop((max(0, X0), max(0, Y0), min(img.size[0], X1), min(img.size[1], Y1)))
    c.save(OUT / "crops" / f"{fname(name)}.png")
    # a corner zoomed x6 (top left) for looking at pixel by pixel
    z = img.crop((max(0, X0), max(0, Y0), max(0, X0) + 60, max(0, Y0) + 60)).resize((360, 360), Image.NEAREST)
    z.save(OUT / "crops" / f"{fname(name)}-tl-x6.png")


def wev_count(name, pattern):
    st, out = machine.execute(f"grep -a -c -E {shlex.quote(pattern)} /tmp/{name}.log || true")
    try:
        return int(out.strip().splitlines()[-1])
    except Exception:
        return 0


def wev_tail(name, n=6):
    return machine.execute(f"tail -n {n} /tmp/{name}.log")[1]


def set_scale(scale):
    if abs(monitor()["scale"] - scale) > 1e-3:
        lua(f'hl.monitor({{ output = "", mode = "preferred", position = "auto", scale = "{scale}" }})')
        time.sleep(2.0)
    return monitor()["scale"]


(OUT / "crops").mkdir(exist_ok=True)


# ---------------------------------------------------------------- boot
machine.wait_for_unit("multi-user.target")
machine.wait_for_unit("ydotoold.service")
machine.succeed("mkdir -p /tmp/q && chmod 777 /tmp/q")
note(PLUGIN, SHAPES)
start_hypr()

S = {}  # shared state between sections


# ---------------------------------------------------------------- 0. the checks themselves
def sec_selftest():
    log("section 0: the pixel checks on synthetic pictures")
    (OUT / "selftest").mkdir(exist_ok=True)
    for name, ok, detail in pix_selftest.run(OUT / "selftest"):
        rec(f"0.selftest.{name}", ok, detail[:1500])
